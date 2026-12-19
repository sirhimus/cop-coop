#include "stdafx.h"
#include "game_sv_freemp.h"
#include "Level.h"
#include "trade.h"
#include "actor_mp_client.h"
#include <Inventory.h>       // COOP: talk11
#include <InventoryOwner.h>  // COOP: talk11
#include <inventory_item.h>  // COOP: talk11
#include <entity_alive.h>    // COOP: talk11

// COOP: talk11 (trade1) -- the trade of a player (the host or a client) with an NPC. The window of the player sends ONE packet (what he sells / buys and the price
// he saw), the host does the deal. What is different from the old handler:
//  1) the host computes the price itself: the same CTrade::GetItemPrice that the window uses, with the actor of the player as the partner. The price of the
//     client is only a hint and goes to the log when it differs
//  2) the items are MOVED between the owners with the events of the engine (GE_TRADE_SELL / GE_TRADE_BUY, as CTrade::TransferItem does in the single player),
//     not destroyed and spawned again by the section name: the condition, the ammo, the addons and the upgrades stay
//  3) every item is counted: the old buy branch kept "section -> count" and the next item of the same section overwrote the count (a stack of 3 gave 1 item),
//     and it destroyed the same id several times. Now each id is checked (it exists, the seller holds it, it is not met twice) and moved once
//  4) a player trades only with his own actor and only with a living NPC that trades (not with another player)
// Wire format (unchanged, it is written by CUIActorMenu::TransferItemsMp):
//  u8 isSelling (the PLAYER sells to the NPC), u16 NPC id, u16 actor id, s32 price of the client,
//  then for isSelling: u32 count + count * (u16 item id, float condition); otherwise: u32 count + count * (u16 item id, u16 count of this id = 1)
namespace
{
	// the engine way to hand an item to another owner (see CTrade::TransferItem): the old owner rejects it, the new one takes it
	void coop_trade_move(CGameObject* from, CGameObject* to, u16 item_id)
	{
		NET_Packet P;
		CGameObject::u_EventGen(P, GE_TRADE_SELL, from->ID());
		P.w_u16(item_id);
		CGameObject::u_EventSend(P);

		CGameObject::u_EventGen(P, GE_TRADE_BUY, to->ID());
		P.w_u16(item_id);
		CGameObject::u_EventSend(P);
	}

	struct SCoopDeal
	{
		CInventoryItem*	item;
		u32				price;
	};
}

void game_sv_freemp::OnPlayerTrade(NET_Packet& P, ClientID const& clientID)
{
	game_PlayerState* ps = get_id(clientID);
	if (!ps) return;
	const bool isSelling = P.r_u8() != 0; // true: the PLAYER sells to the NPC
	const u16 traderID = P.r_u16();
	const u16 playerID = P.r_u16();
	const s32 clientTotal = P.r_s32();

	// COOP: talk11 -- a player trades only for his own actor
	if (playerID != ps->GameID)
	{
		Msg("! COOP trade: %s sent a trade for the actor [%u], his own actor is [%u] - ignored", ps->getName(), (u32)playerID, (u32)ps->GameID);
		return;
	}

	CActor* pActor = smart_cast<CActor*>(Level().Objects.net_Find(playerID));
	if (!pActor || !pActor->g_Alive())
		return;

	CObject* pTraderObj = Level().Objects.net_Find(traderID);
	CInventoryOwner* pTrader = smart_cast<CInventoryOwner*>(pTraderObj);
	CEntityAlive* pTraderAlive = smart_cast<CEntityAlive*>(pTraderObj);
	CGameObject* pTraderGO = smart_cast<CGameObject*>(pTraderObj);
	if (!pTrader || !pTraderAlive || !pTraderGO || smart_cast<CActor*>(pTraderObj))
	{
		Msg("! COOP trade: %s: object [%u] is not an NPC that can trade - ignored", ps->getName(), (u32)traderID);
		return;
	}
	if (!pTraderAlive->g_Alive() || !pTrader->IsTradeEnabled())
	{
		Msg("! COOP trade: %s: NPC %s is dead or does not trade - ignored", ps->getName(), pTrader->Name());
		return;
	}
	if (pActor->Position().distance_to(pTraderGO->Position()) > 20.f)
	{
		Msg("! COOP trade: %s: NPC %s is too far from the player - ignored", ps->getName(), pTrader->Name());
		return;
	}

	CTrade* pTrade = pTrader->GetTrade();
	if (!pTrade)
		return;

	// the ids of the items of the packet
	xr_vector<u16> ids;
	if (isSelling)
	{
		const u32 count = P.r_u32();
		if (count > 2048 || count * 6 > P.r_elapsed())
		{
			Msg("! COOP trade: %s: bad packet (sell, count=%u) - ignored", ps->getName(), count);
			return;
		}
		ids.reserve(count);
		for (u32 i = 0; i != count; ++i)
		{
			const u16 itemId = P.r_u16();
			float itemCondition = 0.f;
			P.r_float(itemCondition); // not used: the host reads the real condition of the item
			ids.push_back(itemId);
		}
	}
	else
	{
		const u32 count = P.r_u32();
		if (count > 2048 || count * 4 > P.r_elapsed())
		{
			Msg("! COOP trade: %s: bad packet (buy, count=%u) - ignored", ps->getName(), count);
			return;
		}
		ids.reserve(count);
		for (u32 i = 0; i != count; ++i)
		{
			const u16 itemId = P.r_u16();
			const u16 itemCount = P.r_u16();
			if (itemCount != 1)
				Msg("! COOP trade: %s: item [%u] came with the count %u (one item per id is expected), counted as 1", ps->getName(), (u32)itemId, (u32)itemCount);
			ids.push_back(itemId);
		}
	}

	// the price is computed with the actor of the player as the partner of the NPC: set it for a moment, then give the old state of the NPC back
	// (the host himself may have the window of this NPC open at this moment)
	const u16 ownerID = isSelling ? playerID : traderID; // who holds the items now
	xr_vector<SCoopDeal> deals;
	xr_vector<u16> seen;
	s64 hostTotal = 0;

	const bool wasTrading = pTrade->IsInTradeState();
	const auto prevPartner = pTrade->pPartner;
	pTrade->StartTradeEx(pActor);
	const bool partnerOk = (pTrade->GetPartner() == static_cast<CInventoryOwner*>(pActor));
	if (partnerOk)
	{
		for (const u16 itemId : ids)
		{
			if (std::find(seen.begin(), seen.end(), itemId) != seen.end())
				continue; // the same item twice
			seen.push_back(itemId);

			CInventoryItem* pItem = smart_cast<CInventoryItem*>(Level().Objects.net_Find(itemId));
			if (!pItem)
			{
				Msg("! COOP trade: item id=%u not found, skipped", (u32)itemId);
				continue;
			}
			CObject* pHolder = pItem->object().H_Parent();
			if (pItem->object().getDestroy() || !pHolder || pHolder->ID() != ownerID)
			{
				Msg("! COOP trade: item id=%u (%s) is not held by the seller [%u], skipped", (u32)itemId, pItem->object().cNameSect().c_str(), (u32)ownerID);
				continue;
			}
			const u32 price = pTrade->GetItemPrice(pItem, isSelling);
			if (!price)
			{
				Msg("! COOP trade: NPC %s does not trade item %s, skipped", pTrader->Name(), pItem->object().cNameSect().c_str());
				continue;
			}
			SCoopDeal deal;
			deal.item = pItem;
			deal.price = price;
			deals.push_back(deal);
			hostTotal += price;
		}
	}
	if (!wasTrading)
		pTrade->StopTrade();
	pTrade->pPartner = prevPartner;

	if (!partnerOk)
	{
		Msg("! COOP trade: %s: the NPC %s could not take the actor as a partner - ignored", ps->getName(), pTrader->Name());
		return;
	}
	if (deals.empty())
		return;

	const s32 total = (hostTotal > 1000000000) ? 1000000000 : (s32)hostTotal;
	if (total != clientTotal)
		Msg("- COOP trade: price of the host %d, the window of %s said %d (the host price is used)", total, ps->getName(), clientTotal);

	// the money
	if (isSelling)
	{
		if (!pTrader->InfinitiveMoney() && (s64)pTrader->get_money() < (s64)total)
		{
			Msg("! COOP trade: NPC %s does not have enough money (%u < %d)", pTrader->Name(), pTrader->get_money(), total);
			return;
		}
	}
	else
	{
		if (ps->money_for_round < total)
		{
			Msg("! Cheater? Buy items. Player name: %s; money: %d total price: %d", ps->getName(), ps->money_for_round, total);
			return;
		}
	}

	// the deal: the items change the owner (the state of each item stays), then the money
	CGameObject* pActorGO = static_cast<CGameObject*>(pActor);
	CGameObject* from = isSelling ? pActorGO : pTraderGO;
	CGameObject* to = isSelling ? pTraderGO : pActorGO;
	for (const SCoopDeal& deal : deals)
		coop_trade_move(from, to, deal.item->object_id());

	// COOP: talk12 -- the money of the NPC goes through set_money exactly as in solo (CTrade::TransferItem always calls it): an NPC with infinite money keeps max(old, new),
	// so it GAINS the money of a purchase and does not lose the money of a sale (before, its money never changed).
	if (isSelling)
	{
		AddMoneyToPlayer(ps, total);
		const u32 coop_cur = pTrader->get_money();
		pTrader->set_money(coop_cur >= (u32)total ? coop_cur - (u32)total : 0, true);
	}
	else
	{
		AddMoneyToPlayer(ps, -total);
		const u32 coop_cur = pTrader->get_money();
		pTrader->set_money(((s64)coop_cur + (s64)total > 4000000000LL) ? 4000000000u : coop_cur + (u32)total, true);
	}

	Msg("- COOP trade: %s %s %u item(s) %s [%u]%s for %d", ps->getName(), isSelling ? "sold" : "bought", (u32)deals.size(), isSelling ? "to" : "from", (u32)traderID, pTrader->Name(), total);
	signal_Syncronize();
}
