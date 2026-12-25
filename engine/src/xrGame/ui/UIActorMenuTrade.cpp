//#include "stdafx.h"
#include "stdafx.h"
#include "pch_script.h"
#include "UIActorMenu.h"
#include "../../xrUI/Widgets/UI3tButton.h"
#include "UIDragDropListEx.h"
#include "UIDragDropReferenceList.h"
#include "UICharacterInfo.h"
#include "../../xrUI/Widgets/UIFrameLineWnd.h"
#include "UICellItem.h"
#include "UIInventoryUtilities.h"
#include "UICellItemFactory.h"

#include "../InventoryOwner.h"
#include "../Inventory.h"
#include "../trade.h"
#include "../Entity.h"
#include "../Actor.h"
#include "../Weapon.h"
#include "../trade_parameters.h"
#include "../inventory_item_object.h"
#include "../../xrEngine/string_table.h"
#include "../ai/monsters/basemonster/base_monster.h"
#include "../ai_space.h"
#include "../../xrScripts/script_engine.h"
#include "UIGameSP.h"
#include "UITalkWnd.h"
#include "Car.h"
#include "../Level.h" // COOP: swap5
#include "../../xrUI/Widgets/UIBtnHint.h" // COOP: swap5
// COOP: bunkB1-inc -- the global UI lock of HUDManager.cpp: the UI is drawn by the main thread under it, while the net thread (Lua handlers of coop_swap) runs the CoopSwap* functions below
extern xrCriticalSection ui_lock;

// -------------------------------------------------

void CUIActorMenu::InitTradeMode()
{
	m_pInventoryBagList->Show		(false);
	m_PartnerCharacterInfo->Show	(true);
	m_PartnerMoney->Show			(true);
	if (m_pQuickSlot)
		m_pQuickSlot->Show				(true);

	m_pTradeActorBagList->Show		(true);
	m_pTradeActorList->Show			(true);
	m_pTradePartnerBagList->Show	(true);
	m_pTradePartnerList->Show		(true);

	m_RightDelimiter->Show			(true);
	m_LeftDelimiter->Show			(true);
	m_LeftBackground->Show			(true);

	m_PartnerBottomInfo->Show		(true);
	m_PartnerWeight->Show			(true);
    if (m_trade_button)
        m_trade_button->Show(!m_coop_swap || m_trade_button == m_coop_btn); // COOP: swap6 (btn)
    if (m_trade_buy_button)
        m_trade_buy_button->Show(!m_coop_swap); // COOP: swap5
    if (m_trade_sell_button)
        m_trade_sell_button->Show(!m_coop_swap || m_trade_sell_button == m_coop_btn); // COOP: swap6 (sell)

	m_coop_trade_resync_left = 0; // COOP: talk12
	VERIFY							( m_pPartnerInvOwner );
	if (!m_coop_swap) // COOP: swap5: another player is not a trader
		m_pPartnerInvOwner->StartTrading();
	else if (m_coop_btn)
		{ m_coop_btn_saved = m_coop_btn->GetText(); m_coop_hint_saved = m_coop_btn->m_hint_text; m_coop_stat_hint_saved = m_coop_btn->m_stat_hint_text; m_coop_btn->m_hint_text = g_pStringTable->translate("coop_sw_swap_hint"); m_coop_btn->m_stat_hint_text = ""; } // COOP: swap6 (save)

	InitInventoryContents			( m_pTradeActorBagList );
	InitPartnerInventoryContents	();

	if (!m_coop_swap) // COOP: swap5: the exchange has no CTrade (no prices)
	{
		m_actor_trade					= m_pActorInvOwner->GetTrade();
		m_partner_trade					= m_pPartnerInvOwner->GetTrade();
		VERIFY							( m_actor_trade );
		VERIFY							( m_partner_trade );
		m_actor_trade->StartTradeEx		( m_pPartnerInvOwner );
		m_partner_trade->StartTradeEx	( m_pActorInvOwner );
	}

	UpdatePrices();
}
bool is_item_in_list(CUIDragDropListEx* pList, PIItem item)
{
	for(u16 i=0;i<pList->ItemsCount();i++)
	{
		CUICellItem* cell_item = pList->GetItemIdx(i);
		for(u16 k=0;k<cell_item->ChildsCount();k++)
		{
			CUICellItem* inv_cell_item = cell_item->Child(k);
			if((PIItem)inv_cell_item->m_pData==item)
				return true;
		}
		if((PIItem)cell_item->m_pData==item)
			return true;
	}
	return false;
}

void CUIActorMenu::InitPartnerInventoryContents()
{
	m_pTradePartnerBagList->ClearAll( true );

	TIItemContainer					items_list;
	if (m_coop_swap) // COOP: swap5: the real backpack of the other player (no trader scripts for a player)
	{
		for (PIItem pi : m_pPartnerInvOwner->inventory().m_ruck)
			if (pi) // COOP: swap8: between players every item can be given (CanTrade is a rule of the traders)
				items_list.push_back(pi);
		PIItem gren = m_pPartnerInvOwner->inventory().ItemFromSlot(GRENADE_SLOT); // COOP: swap7: a grenade of the grenade slot is shown among the backpack items (as in my own window)
		if (gren) // COOP: swap8
			items_list.push_back(gren);
	}
	else
		m_pPartnerInvOwner->inventory().AddAvailableItems(items_list, true);
	std::sort						(items_list.begin(), items_list.end(),InventoryUtilities::GreaterRoomInRuck);

	TIItemContainer::iterator itb = items_list.begin();
	TIItemContainer::iterator ite = items_list.end();
	for( ; itb != ite; ++itb ) 
	{
		if(!is_item_in_list(m_pTradePartnerList, *itb) && (!m_coop_swap || CoopSwapAllowed(*itb))) // COOP: swap5
		{
			CUICellItem* itm			= create_cell_item( *itb );
			m_pTradePartnerBagList->SetItem( itm );
		}
	}
	m_trade_partner_inventory_state = m_pPartnerInvOwner->inventory().ModifyFrame();
}

void CUIActorMenu::ColorizeItem(CUICellItem* itm, bool colorize)
{
	if( colorize )
	{
		itm->SetTextureColor( color_rgba(255,100,100,255) );
	}
	else
	{
		itm->SetTextureColor( color_rgba(255,255,255,255) );
	}
}

void CUIActorMenu::DeInitTradeMode()
{
	if ( m_actor_trade && !m_coop_swap ) // COOP: swap5
	{
		m_actor_trade->StopTrade();
	}
	if ( m_partner_trade && !m_coop_swap ) // COOP: swap5
	{
		m_partner_trade->StopTrade();
	}
	if ( m_pPartnerInvOwner && !m_coop_swap ) // COOP: swap5
	{
		m_pPartnerInvOwner->StopTrading();
	}

	m_pInventoryBagList->Show		(true);
	m_PartnerCharacterInfo->Show	(false);
	m_PartnerMoney->Show			(false);

	m_pTradeActorBagList->Show		(false);
	m_pTradeActorList->Show			(false);
	m_pTradePartnerBagList->Show	(false);
	m_pTradePartnerList->Show		(false);
	
	m_RightDelimiter->Show			(false);
	m_LeftDelimiter->Show			(false);
	m_LeftBackground->Show			(false);

	m_PartnerBottomInfo->Show		(false);
	m_PartnerWeight->Show			(false);
	if (m_trade_button)
		m_trade_button->Show(false);
	if (m_trade_buy_button)
		m_trade_buy_button->Show(false);
	if (m_trade_sell_button)
		m_trade_sell_button->Show(false);

	if (m_coop_swap) // COOP: swap5: the exchange window is closed (Esc, the other player left, ...): Lua ends the session
	{
		m_coop_swap = false;
		if (m_coop_btn && !m_coop_btn_saved.empty())
			m_coop_btn->SetText(m_coop_btn_saved.c_str());
		if (m_coop_btn) { m_coop_btn->m_hint_text = m_coop_hint_saved; m_coop_btn->m_stat_hint_text = m_coop_stat_hint_saved; } // COOP: swap6 (restore)
		m_coop_btn = nullptr; // COOP: swap6
		luabind::functor<void> closed;
		if (ai().script_engine().functor("coop_swap.ui_closed", closed))
			closed();
	}

	if (!CurrentGameUI())
		return;

	if (CurrentGameUI()->TalkMenu->IsShown())
	{
		CurrentGameUI()->TalkMenu->NeedUpdateQuestions();
	}
}

bool CUIActorMenu::ToActorTrade(CUICellItem* itm, bool b_use_cursor_pos)
{
	PIItem	iitem						= (PIItem)itm->m_pData;
	if ( !CanMoveToPartner( iitem ) )
	{
		return false;
	}

//	if(m_pActorInvOwner->inventory().CanPutInRuck(iitem))
	{
		CUIDragDropListEx*	old_owner		= itm->OwnerList();
		CUIDragDropListEx*	new_owner		= nullptr;
		EDDListType			old_owner_type	= GetListType(old_owner);
		if(old_owner_type==iQuickSlot)
			return false;

		if(b_use_cursor_pos)
		{
			new_owner						= CUIDragDropListEx::m_drag_item->BackList();
			VERIFY							(new_owner==m_pTradeActorList);
		}else
			new_owner						= m_pTradeActorList;

		if (IsGameTypeSingle())
		{
			bool result = (old_owner_type != iActorBag) ? m_pActorInvOwner->inventory().Ruck(iitem) : true;
            VERIFY(result);
		}

		CUICellItem* i						= old_owner->RemoveItem(itm, (old_owner==new_owner) );
		
		if(b_use_cursor_pos)
			new_owner->SetItem				(i,old_owner->GetDragItemPosition());
		else
			new_owner->SetItem				(i);
		
		// Pavel: Если мы переносим предмет из слота в окно торговли
        // то необходимо переместить его по факту в рюкзак
		if ( old_owner_type != iActorBag )
		{
			SendEvent_Item2Ruck				(iitem, m_pActorInvOwner->object_id());
		}
		return true;
	}
}

bool CUIActorMenu::ToPartnerTrade(CUICellItem* itm, bool b_use_cursor_pos)
{
	//Перенос в список для покупки.
	PIItem iitem						= (PIItem)itm->m_pData;
	SInvItemPlace	pl;
	pl.type		= eItemPlaceRuck;
	if ( !m_pPartnerInvOwner->AllowItemToTrade( iitem, pl ) )
	{
		///R_ASSERT2( 0, make_string( "Partner can`t cell item (%s)", iitem->NameItem() ) );
		Msg( "! Partner can`t cell item (%s)", iitem->NameItem() );
		return false;
	}

	CUIDragDropListEx*	old_owner		= itm->OwnerList();
	CUIDragDropListEx*	new_owner		= nullptr;
	
	if(b_use_cursor_pos)
	{
		new_owner						= CUIDragDropListEx::m_drag_item->BackList();
		VERIFY							(new_owner==m_pTradePartnerList);
	}else
		new_owner						= m_pTradePartnerList;


	CUICellItem* i = nullptr;
	i = old_owner->RemoveItem(itm, (old_owner == new_owner));
	
	if(b_use_cursor_pos)
		new_owner->SetItem				(i,old_owner->GetDragItemPosition());
	else
		new_owner->SetItem				(i);

	UpdatePrices();
	return true;
}

bool CUIActorMenu::ToPartnerTradeBag(CUICellItem* itm, bool b_use_cursor_pos)
{
	// Перенос назад в список предметов NPC
	CUIDragDropListEx* old_owner = itm->OwnerList();
	CUIDragDropListEx* new_owner = NULL;

	if (b_use_cursor_pos)
	{
		new_owner = CUIDragDropListEx::m_drag_item->BackList();
		VERIFY(new_owner == m_pTradePartnerBagList);
	}
	else
		new_owner = m_pTradePartnerBagList;
	CUICellItem* i = old_owner->RemoveItem(itm, (old_owner == new_owner));
	if (b_use_cursor_pos)
		new_owner->SetItem(i, old_owner->GetDragItemPosition());
	else
		new_owner->SetItem(i);

	return true;
}

float CUIActorMenu::CalcItemsWeight(CUIDragDropListEx* pList)
{
	float res = 0.0f;

	for( u32 i = 0; i < pList->ItemsCount(); ++i )
	{
		CUICellItem* itm	= pList->GetItemIdx(i);
		PIItem	iitem		= (PIItem)itm->m_pData;
		res					+= iitem->Weight();
		for( u32 j = 0; j < itm->ChildsCount(); ++j )
		{
			PIItem	jitem	= (PIItem)itm->Child(j)->m_pData;
			res				+= jitem->Weight();
		}
	}
	return res;
}

u32 CUIActorMenu::CalcItemsPrice(CUIDragDropListEx* pList, CTrade* pTrade, bool bBuying)
{
	u32 res = 0;
	for( u32 i = 0; i < pList->ItemsCount(); ++i )
	{
		CUICellItem* itm	= pList->GetItemIdx(i);
		PIItem iitem		= (PIItem)itm->m_pData;
		res					+= pTrade->GetItemPrice(iitem, bBuying);
		for( u32 j = 0; j < itm->ChildsCount(); ++j )
		{
			PIItem jitem	= (PIItem)itm->Child(j)->m_pData;
			res				+= pTrade->GetItemPrice(jitem, bBuying);
		}
	}

	return res;
}

bool CUIActorMenu::CanMoveToPartner(PIItem pItem)
{
	if (m_coop_swap) // COOP: swap5: the rules of the exchange are in Lua (coop_swap.ui_allowed)
		return CoopSwapAllowed(pItem); // COOP: swap8
	if(!pItem->CanTrade())
		return false;

	if ( !m_pPartnerInvOwner->trade_parameters().enabled(
		CTradeParameters::action_buy(0), pItem->object().cNameSect() ) )
	{
		return false;
	}

	if(pItem->GetCondition()<m_pPartnerInvOwner->trade_parameters().buy_item_condition_factor)
		return false;

	float r1				= CalcItemsWeight( m_pTradeActorList );		// actor
	float r2				= CalcItemsWeight( m_pTradePartnerList );	// partner
	float itmWeight			 = pItem->Weight();
	float partner_inv_weight = m_pPartnerInvOwner->inventory().CalcTotalWeight();
	float partner_max_weight = m_pPartnerInvOwner->MaxCarryWeight();

	if ( partner_inv_weight - r2 + r1 + itmWeight > partner_max_weight )
	{
		return false;
	}

	if (m_isCanMoveToPartner)
	{
		luabind::functor<bool> funct;
		R_ASSERT2(ai().script_engine().functor(m_onCanMoveToPartner, funct), "failed to get OnCanMoveToPartner functor");
		
		if (funct(m_pPartnerInvOwner->cast_game_object()->lua_game_object(), pItem->object().lua_game_object(), r1, r2, itmWeight, partner_inv_weight, partner_max_weight) == false)
			return false;
	}

	return true;
}

void CUIActorMenu::UpdateActor()
{
	if ( IsGameTypeSingle() )
	{
		string64 buf;
		xr_sprintf( buf, "%d RU", m_pActorInvOwner->get_money() );
		m_ActorMoney->SetText( buf );
	}
	else
	{
		UpdateActorMoneyMP();
	}
	
	if (CActor* actor = m_pActorInvOwner->cast_actor())
	{
		if (CWeapon* wp = actor->inventory().ActiveItem() ? actor->inventory().ActiveItem()->cast_weapon() : nullptr)
		{
			wp->ForceUpdateAmmo();
		}
	}

	InventoryUtilities::UpdateWeightStr( *m_ActorWeight, *m_ActorWeightMax, m_pActorInvOwner );
	
	m_ActorWeight->AdjustWidthToText();
	m_ActorWeightMax->AdjustWidthToText();
	m_ActorBottomInfo->AdjustWidthToText();

	Fvector2 pos = m_ActorWeight->GetWndPos();
	pos.x = m_ActorWeightMax->GetWndPos().x - m_ActorWeight->GetWndSize().x - 5.0f;
	m_ActorWeight->SetWndPos( pos );
	pos.x = pos.x - m_ActorBottomInfo->GetWndSize().x - 5.0f;
	m_ActorBottomInfo->SetWndPos( pos );
}

void CUIActorMenu::UpdatePartnerBag()
{
	string64 buf;

	CBaseMonster* monster = m_pPartnerInvOwner != nullptr ? m_pPartnerInvOwner->cast_base_monster() : nullptr;
	CCar* pCar = m_pPartnerInvOwner != nullptr ? m_pPartnerInvOwner->cast_car() : nullptr;

	if (pCar != nullptr || monster != nullptr || m_pPartnerInvOwner->use_simplified_visual())
	{
		m_PartnerWeight->SetText( "" );
	}
	else if ( m_pPartnerInvOwner->InfinitiveMoney() ) 
	{
		m_PartnerMoney->SetText( "∞ RU" );
	}
	else
	{
		xr_sprintf( buf, "%d RU", m_pPartnerInvOwner->get_money() );
		m_PartnerMoney->SetText( buf );
	}	

	LPCSTR kg_str = g_pStringTable->translate( "st_kg" ).c_str();
	float total	= CalcItemsWeight( m_pTradePartnerBagList );
	xr_sprintf( buf, "%.1f %s", total, kg_str );
	m_PartnerWeight->SetText( buf );
	m_PartnerWeight->AdjustWidthToText();

	Fvector2 pos = m_PartnerWeight->GetWndPos();
	pos.x = m_PartnerWeight_end_x - m_PartnerWeight->GetWndSize().x - 5.0f;
	m_PartnerWeight->SetWndPos( pos );
	pos.x = pos.x - m_PartnerBottomInfo->GetWndSize().x - 5.0f;
	m_PartnerBottomInfo->SetWndPos( pos );
}

void CUIActorMenu::UpdatePrices()
{
	LPCSTR kg_str = g_pStringTable->translate( "st_kg" ).c_str();

	UpdateActor();
	UpdatePartnerBag();
	u32 actor_price = 0, partner_price = 0; // COOP: swap5: no prices in the exchange
	if (!m_coop_swap)
	{
		actor_price   = CalcItemsPrice( m_pTradeActorList,   m_partner_trade, true  );
		partner_price = CalcItemsPrice( m_pTradePartnerList, m_partner_trade, false );
	}

	string64 buf;
	xr_sprintf( buf, "%d RU", actor_price );		m_ActorTradePrice->SetText( buf );	m_ActorTradePrice->AdjustWidthToText();
	xr_sprintf( buf, "%d RU", partner_price );	m_PartnerTradePrice->SetText( buf );	m_PartnerTradePrice->AdjustWidthToText();
	if (m_coop_swap) // COOP: swap5: the "price" fields show the confirmations (Lua), the other player's money comes from his state
	{
		m_ActorTradePrice->SetText(m_coop_text_me.c_str());			m_ActorTradePrice->AdjustWidthToText();
		m_PartnerTradePrice->SetText(m_coop_text_partner.c_str());	m_PartnerTradePrice->AdjustWidthToText();
		if (!m_coop_money_partner.empty())
			m_PartnerMoney->SetText(m_coop_money_partner.c_str());
	}

	float actor_weight   = CalcItemsWeight( m_pTradeActorList );
	float partner_weight = CalcItemsWeight( m_pTradePartnerList );

	xr_sprintf( buf, "(%.1f %s)", actor_weight, kg_str );	m_ActorTradeWeightMax->SetText( buf );
	xr_sprintf( buf, "(%.1f %s)", partner_weight, kg_str );	m_PartnerTradeWeightMax->SetText( buf );

	Fvector2 pos = m_ActorTradePrice->GetWndPos();
	pos.x = m_ActorTradeWeightMax->GetWndPos().x - m_ActorTradePrice->GetWndSize().x - 5.0f;
	m_ActorTradePrice->SetWndPos( pos );
//	pos.x = pos.x - m_ActorTradeCaption->GetWndSize().x - 5.0f;
//	m_ActorTradeCaption->SetWndPos( pos );

	pos = m_PartnerTradePrice->GetWndPos();
	pos.x = m_PartnerTradeWeightMax->GetWndPos().x - m_PartnerTradePrice->GetWndSize().x - 5.0f;
	m_PartnerTradePrice->SetWndPos( pos );
//	pos.x = pos.x - m_PartnerTradeCaption->GetWndSize().x - 5.0f;
//	m_PartnerTradeCaption->SetWndPos( pos );
}

void CUIActorMenu::OnBtnPerformTrade(CUIWindow* w, void* d)
{
	if (m_coop_swap) // COOP: swap5: the button confirms the exchange (Lua)
	{
		luabind::functor<void> swap_fn;
		if (ai().script_engine().functor("coop_swap.ui_swap", swap_fn))
			swap_fn();
		return;
	}
	if (m_pTradeActorList->ItemsCount() == 0 && m_pTradePartnerList->ItemsCount() == 0)
	{
		return;
	}

	int actor_money = (int)m_pActorInvOwner->get_money();
	int partner_money = (int)m_pPartnerInvOwner->get_money();
	int actor_price = (int)CalcItemsPrice(m_pTradeActorList, m_partner_trade, true);
	int partner_price = (int)CalcItemsPrice(m_pTradePartnerList, m_partner_trade, false);

	int delta_price = actor_price - partner_price;
	actor_money += delta_price;
	partner_money -= delta_price;

	if ((actor_money >= 0) && (partner_money >= 0) && (actor_price >= 0 || partner_price > 0))
	{
		m_partner_trade->OnPerformTrade(partner_price, actor_price);

		TransferItems(m_pTradeActorList, m_pTradePartnerBagList, m_partner_trade, true);
		TransferItems(m_pTradePartnerList, m_pTradeActorBagList, m_partner_trade, false);
	}
	else
	{
		if (actor_money < 0)
		{
			CallMessageBoxOK("not_enough_money_actor");
		}
		else if (partner_money < 0)
		{
			CallMessageBoxOK("not_enough_money_partner");
		}
		else
		{
			CallMessageBoxOK("trade_dont_make");
		}
	}
	SetCurrentItem(nullptr);

	UpdateItemsPlace();
}

void CUIActorMenu::OnBtnPerformTradeBuy(CUIWindow* w, void* d)
{
	if(m_pTradePartnerList->ItemsCount()==0) 
	{
		return;
	}

	int actor_money    = (int)m_pActorInvOwner->get_money();
	int partner_money  = (int)m_pPartnerInvOwner->get_money();
	int actor_price    = 0;//(int)CalcItemsPrice( m_pTradeActorList,   m_partner_trade, true  );
	int partner_price  = (int)CalcItemsPrice( m_pTradePartnerList, m_partner_trade, false );

	int delta_price    = actor_price - partner_price;
	actor_money        += delta_price;
	partner_money      -= delta_price;

	if ( ( actor_money >= 0 ) /*&& ( partner_money >= 0 )*/ && ( actor_price >= 0 || partner_price > 0 ) )
	{
		m_partner_trade->OnPerformTrade( partner_price, actor_price );

//		TransferItems( m_pTradeActorList,   m_pTradePartnerBagList, m_partner_trade, true );
		TransferItems( m_pTradePartnerList,	m_pTradeActorBagList,	m_partner_trade, false );
	}
	else
	{
		if ( actor_money < 0 )
		{
			CallMessageBoxOK( "not_enough_money_actor" );
		}
		//else if ( partner_money < 0 )
		//{
		//	CallMessageBoxOK( "not_enough_money_partner" );
		//}
		else
		{
			CallMessageBoxOK( "trade_dont_make" );
		}
	}
	SetCurrentItem					( nullptr );

	UpdateItemsPlace				();
}

void CUIActorMenu::OnBtnPerformTradeSell(CUIWindow* w, void* d)
{
	if (m_coop_swap) { OnBtnPerformTrade(w, d); return; } // COOP: swap6 (sell click)
	if (m_pTradeActorList->ItemsCount() == 0)
	{
		return;
	}

	int actor_money = (int)m_pActorInvOwner->get_money();
	int partner_money = (int)m_pPartnerInvOwner->get_money();
	int actor_price = (int)CalcItemsPrice(m_pTradeActorList, m_partner_trade, true);
	int partner_price = 0;
	bool partner_infinivite_money = m_pPartnerInvOwner->InfinitiveMoney();

	int delta_price = actor_price - partner_price;
	actor_money += delta_price;
	partner_money -= delta_price;

	if (actor_money >= 0 && (partner_infinivite_money || partner_money >= 0) && (actor_price >= 0 || partner_price > 0))
	{
		m_partner_trade->OnPerformTrade(partner_price, actor_price);

		TransferItems(m_pTradeActorList, m_pTradePartnerBagList, m_partner_trade, true);
	}
	else
	{
		if (!partner_infinivite_money && partner_money <= 0)
		{
			CallMessageBoxOK("not_enough_money_partner");
		}
		else
		{
			CallMessageBoxOK("trade_dont_make");
		}
	}

	SetCurrentItem(nullptr);

	UpdateItemsPlace();
}

void CUIActorMenu::TransferItems( CUIDragDropListEx* pSellList, CUIDragDropListEx* pBuyList, CTrade* pTrade, bool bBuying )
{
	if (!IsGameTypeSingle())
	{
		TransferItemsMp(pSellList, pBuyList, pTrade, bBuying);
		return;
	}

	while ( pSellList->ItemsCount() )
	{
		CUICellItem* cell_item = pSellList->RemoveItem( pSellList->GetItemIdx(0), false );
		PIItem item = (PIItem)cell_item->m_pData;
		pTrade->TransferItem( item, bBuying );
		
		if ( bBuying )
		{
			SInvItemPlace	pl;
			pl.type		= eItemPlaceRuck;
			if ( pTrade->pThis.inv_owner->CInventoryOwner::AllowItemToTrade( item, pl ) )
			{
				pBuyList->SetItem( cell_item );
			}
		}
		else
		{
			pBuyList->SetItem( cell_item );
		}
	}
	pTrade->pThis.inv_owner->set_money(    pTrade->pThis.inv_owner->get_money(),    true );
	pTrade->pPartner.inv_owner->set_money( pTrade->pPartner.inv_owner->get_money(), true );
}

void CUIActorMenu::TransferItemsMp(CUIDragDropListEx* pSellList, CUIDragDropListEx* pBuyList, CTrade* pTrade, bool bBuying)
{
	if (pSellList->ItemsCount() == 0)
		return;

	CGameObject* pPlayer = pTrade->pPartner.inv_owner ? pTrade->pPartner.inv_owner->cast_game_object() : nullptr;
	R_ASSERT(!!pPlayer->cast_actor());

	NET_Packet P;
	pPlayer->u_EventGen(P, GE_GAME_EVENT, pPlayer->ID());
	P.w_u16(GAME_EVENT_MP_TRADE);
	P.w_u8(bBuying);								// Set as buying
	P.w_u16(pTrade->pThis.inv_owner->object_id());	// NPC ID
	P.w_u16(pPlayer->ID());							// Actor ID

	u32 totalPrice = 0;
	if (bBuying)
	{
		// Sell to NPC
		xr_vector<PIItem> items_to_destroy;
		while (pSellList->ItemsCount())
		{
			CUICellItem* cell_item = pSellList->GetItemIdx(0);
			PIItem item = (PIItem)cell_item->m_pData;
			items_to_destroy.push_back(item);
			totalPrice += pTrade->GetItemPrice(item, bBuying);
			cell_item = pSellList->RemoveItem(cell_item, false);
			delete_data(cell_item);
			cell_item = nullptr;
		}

		// Check to max for signed value
		R_ASSERT(totalPrice < INT32_MAX);

		P.w_s32(static_cast<s32>(totalPrice));	// Total price
		P.w_u32(items_to_destroy.size());		// Items count

		for (PIItem Itm : items_to_destroy)
		{
			P.w_u16(Itm->object_id());		// Item ID
			P.w_float(Itm->GetCondition());	// Item condition (for correct price calculation)
		}
	}
	else
	{
		// Buy from NPC
		xr_map<u16, u16> sellMap;
		while (pSellList->ItemsCount())
		{
			CUICellItem* cell_item = pSellList->GetItemIdx(0);
			PIItem item = (PIItem)cell_item->m_pData;
			sellMap[item->object_id()] += 1;
			totalPrice += pTrade->GetItemPrice(item, bBuying);
			cell_item = pSellList->RemoveItem(cell_item, false);
			delete_data(cell_item);
			cell_item = nullptr;
		}
		// Check to max for signed value
		R_ASSERT(totalPrice < INT32_MAX);
		P.w_s32(static_cast<s32>(totalPrice)); // Total price
		P.w_u32(sellMap.size());				// Map Size

		for (auto&[ID, Count] : sellMap)
		{
			P.w_u16(ID);  // Item ID
			P.w_u16(Count); // Count
		}
	}

	pPlayer->u_EventSend(P);
	CoopTradeArmResync(); // COOP: talk12 -- a client rebuilds the lists after the host has answered (it may have refused the deal)
}

//Alundaio: Donate current item while in trade menu
void CUIActorMenu::DonateCurrentItem(CUICellItem* cell_item)
{
	if (!m_partner_trade || !m_pTradePartnerList)
		return;

	CUIDragDropListEx* invlist = GetListByType(iActorBag);
	if (!invlist->IsOwner(cell_item))
		return;

	PIItem item = (PIItem)cell_item->m_pData;
	if (!item)
		return;

	//Alundaio: 
	luabind::functor<bool> funct;

	R_ASSERT2(
		ai().script_engine().functor(m_onDonateCurrentItem, funct),
		make_string<const char*>("Failed to get functor <onDonateCurrentItem>, item = %s", item->m_section_id.c_str())
	);

	funct(m_pPartnerInvOwner->cast_game_object()->lua_game_object(), item->object().lua_game_object());
	//-Alundaio

	CUICellItem* itm = invlist->RemoveItem(cell_item, false);

	m_partner_trade->TransferItem(item, true, true);

	m_pTradePartnerList->SetItem(itm);

	SetCurrentItem(NULL);
	UpdateItemsPlace();
}
//-Alundaio

// ====================================================================================================================================================
// COOP: swap5 -- the gear exchange of two players in the engine window. This window in the trade mode shows my backpack and the REAL backpack of the other
// player, two offer lists, no prices. The session (the invitation, the offers, the confirmations, the transfer on the host) is Lua: coop_swap.script.
// This window only (1) shows items, (2) tells Lua which items I put into my offer (CoopSwapNotifyOffer), (3) shows what Lua says about the other player
// (CoopSwapView). Nothing is sent to the server from here: the items change hands only when the host executes the swap.
bool FindItemInList(CUIDragDropListEx* lst, PIItem pItem, CUICellItem*& ci_res); // UIActorMenuInventory.cpp
bool RemoveItemFromList(CUIDragDropListEx* lst, PIItem pItem); // UIActorMenuInventory.cpp

static void coop_swap_list_items(CUIDragDropListEx* lst, xr_vector<PIItem>& out)
{
	if (!lst)
		return;
	for (u32 i = 0; i < lst->ItemsCount(); ++i)
	{
		CUICellItem* cell = lst->GetItemIdx(i);
		if (!cell)
			continue;
		if (cell->m_pData)
			out.push_back((PIItem)cell->m_pData);
		for (u32 k = 0; k < cell->ChildsCount(); ++k)
		{
			CUICellItem* ch = cell->Child(k);
			if (ch && ch->m_pData)
				out.push_back((PIItem)ch->m_pData);
		}
	}
}

static void coop_swap_parse_ids(LPCSTR s, xr_vector<u16>& out)
{
	out.clear();
	if (!s)
		return;
	u32 v = 0;
	bool have = false;
	for (const char* p = s;; ++p)
	{
		if (*p >= '0' && *p <= '9')
		{
			v = v * 10 + (u32)(*p - '0');
			if (v > 65535)
				v = 65535;
			have = true;
		}
		else
		{
			if (have)
				out.push_back((u16)v);
			v = 0;
			have = false;
			if (!*p)
				break;
		}
	}
}

// may this item be exchanged? (Lua knows: not the knife / bolt / torch / binoculars, the other player's items only from his backpack)
bool CUIActorMenu::CoopSwapAllowed(PIItem item)
{
	if (!item)
		return false;
	CGameObject* go = item->cast_game_object();
	if (!go)
		return false;
	luabind::functor<bool> allowed;
	if (!ai().script_engine().functor("coop_swap.ui_allowed", allowed))
		return true;
	return allowed(go->lua_game_object());
}

// tell Lua which items are in my offer now (a list of ids)
void CUIActorMenu::CoopSwapNotifyOffer()
{
	if (!m_coop_swap || !m_pTradeActorList)
		return;
	xr_vector<PIItem> items;
	coop_swap_list_items(m_pTradeActorList, items);
	xr_string ids;
	for (PIItem it : items)
	{
		if (!ids.empty())
			ids += ',';
		string16 buf;
		xr_sprintf(buf, "%u", (u32)it->object_id());
		ids += buf;
	}
	luabind::functor<void> offer_fn;
	if (ai().script_engine().functor("coop_swap.ui_offer", offer_fn))
		offer_fn(ids.c_str());
}

// every frame while the window is open: Lua does its session work (distance, the state exchange, closing), then the lists follow the real inventories
void CUIActorMenu::CoopSwapTick()
{
	luabind::functor<void> tick_fn;
	if (ai().script_engine().functor("coop_swap.ui_tick", tick_fn))
		tick_fn();
	if (!m_coop_swap || !m_pPartnerInvOwner || m_currMenuMode != mmTrade) // Lua may have closed the window
		return;
	CoopTradeResync();
	if (m_pPartnerInvOwner->inventory().ModifyFrame() != m_trade_partner_inventory_state)
		InitPartnerInventoryContents();
}

bool CUIActorMenu::CoopSwapOpen(CInventoryOwner* partner)
{
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // COOP: bunkB1-open
	if (IsGameTypeSingle() || !partner || IsShown() || !Actor())
		return false;
	CInventoryOwner* me = smart_cast<CInventoryOwner*>(Actor());
	if (!me || me == partner)
		return false;
	m_coop_swap = true;
	m_coop_text_me.clear();
	m_coop_text_partner.clear();
	m_coop_btn = m_trade_sell_button ? m_trade_sell_button : m_trade_button; // COOP: swap6 (choose)
	m_coop_money_partner.clear();
	SetActor(me);
	SetPartner(partner);
	SetMenuMode(mmTrade);
	ShowDialog(true);
	if (!IsShown())
	{
		m_coop_swap = false;
		return false;
	}
	return true;
}

void CUIActorMenu::CoopSwapClose()
{
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // COOP: bunkB1-close
	if (!m_coop_swap || !IsShown())
		return;
	g_btnHint->Discard();
	HideDialog();
}

// Lua says what the other player offers, the confirmation texts and the text of the button
void CUIActorMenu::CoopSwapView(LPCSTR partner_ids, LPCSTR text_me, LPCSTR text_partner, LPCSTR money_partner, LPCSTR button_text)
{
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // COOP: bunkB1-view
	if (!m_coop_swap || !IsShown() || m_currMenuMode != mmTrade || !m_pPartnerInvOwner || !m_pTradePartnerList || !m_pTradePartnerBagList)
		return;
	xr_vector<u16> wanted;
	coop_swap_parse_ids(partner_ids, wanted);

	// what is no more offered goes back to his backpack
	xr_vector<PIItem> now;
	coop_swap_list_items(m_pTradePartnerList, now);
	for (PIItem it : now)
	{
		if (std::find(wanted.begin(), wanted.end(), (u16)it->object_id()) != wanted.end())
			continue;
		if (RemoveItemFromList(m_pTradePartnerList, it) && it->parent_id() == m_pPartnerInvOwner->object_id())
			m_pTradePartnerBagList->SetItem(create_cell_item(it));
	}
	// what is offered now
	for (u16 id : wanted)
	{
		CObject* o = Level().Objects.net_Find(id);
		CInventoryItem* ii = (o && !o->getDestroy()) ? smart_cast<CInventoryItem*>(o) : nullptr;
		if (!ii || ii->parent_id() != m_pPartnerInvOwner->object_id())
			continue;
		CUICellItem* found = nullptr;
		if (FindItemInList(m_pTradePartnerList, ii, found))
			continue;
		RemoveItemFromList(m_pTradePartnerBagList, ii);
		m_pTradePartnerList->SetItem(create_cell_item(ii));
	}

	m_coop_text_me = text_me ? text_me : "";
	m_coop_text_partner = text_partner ? text_partner : "";
	m_coop_money_partner = money_partner ? money_partner : "";
	if (m_coop_btn && button_text && *button_text)
		m_coop_btn->SetText(button_text);
	UpdatePrices();
}

// the swap is done (or the offers are void): both offers are cleared, the lists are rebuilt from the real inventories (twice: the ownership events come a bit later)
void CUIActorMenu::CoopSwapClear()
{
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // COOP: bunkB1-clear (the crash: the net thread deleted the cells while the main thread drew them)
	if (!m_coop_swap || !IsShown() || m_currMenuMode != mmTrade || !m_pActorInvOwner || !m_pPartnerInvOwner)
		return;
	m_coop_trade_resync_at = Device.dwTimeGlobal + 700;
	m_coop_trade_resync_end = Device.dwTimeGlobal + 8000;
	m_coop_trade_resync_left = 2;
	if (CUIDragDropListEx::m_drag_item)
		return; // the resync waits until the item is dropped, but the offers must be empty by then
	m_pTradeActorList->ClearAll(true);
	m_pTradePartnerList->ClearAll(true);
	InitInventoryContents(m_pTradeActorBagList);
	InitPartnerInventoryContents();
	UpdatePrices();
}
