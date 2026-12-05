#include "stdafx.h"
#include "game_sv_freemp.h"
#include "Level.h"

#include "alife_simulator.h"
#include "alife_object_registry.h"
#include "alife_graph_registry.h"
#include "alife_time_manager.h"
#include "ai_space.h" // COOP
#include "../../xrScripts/script_engine.h" // COOP: world tick calls a Lua function
#include "../../xrEngine/IGame_Persistent.h" // COOP: weather effect heartbeat

#include "restriction_space.h"
#include "../xrServerEntities/clsid_game.h"
#include "../../xrNetServer/SQLConnect.h"
#include "../Actor.h"
#include "../ActorCondition.h"
#include <actor_mp_client.h>
#include <Inventory.h>
#include <Weapon.h>
#include <WeaponMagazined.h>
#include "../Car.h"

game_sv_freemp::game_sv_freemp()
	:pure_relcase(&game_sv_freemp::net_Relcase)
{
	m_type = eGameIDFreeMP;

#ifdef IXR_MP_SQL
	GSQLConnector = new DBService;
	GSQLConnector->Connect();
	GSQLConnector->Test();

	map_items.clear();
	map_items = GSQLConnector->LoadGame("game_items");
	map_quest.clear();
	map_quest = GSQLConnector->LoadGame("game_quests");
#endif
}

game_sv_freemp::~game_sv_freemp()
{
#ifdef IXR_MP_SQL
	xr_delete(GSQLConnector);
#endif
}

CSE_Abstract* game_sv_freemp::SpawnItemToActor(u16 actorId, LPCSTR name, float condition, u32 ammo_rounds) // COOP (furnpick1): returns the spawned server entity
{
	if (!name) return nullptr;

	if (!pSettings->section_exist(name))
	{
		Msg("! [coop] start kit: section '%s' does not exist, skipped", name);
		return nullptr;
	}

	CSE_Abstract* E = spawn_begin(name);
	E->ID_Parent = actorId;
	E->s_flags.assign(M_SPAWN_OBJECT_LOCAL);	// flags

	CSE_ALifeItemWeapon* pWeapon = smart_cast<CSE_ALifeItemWeapon*>(E);
	if (pWeapon)
	{
		u16 ammo_magsize = pWeapon->get_ammo_magsize();
		pWeapon->a_elapsed = ammo_magsize;
	}

	CSE_ALifeItemPDA* pPda = smart_cast<CSE_ALifeItemPDA*>(E);
	if (pPda)
	{
		pPda->m_original_owner = actorId;
	}

	if (condition >= 0.f)
	{
		CSE_ALifeInventoryItem* pInv = smart_cast<CSE_ALifeInventoryItem*>(E);
		if (pInv) pInv->m_fCondition = condition;
	}

	if (ammo_rounds > 0)
	{
		CSE_ALifeItemAmmo* pAmmo = smart_cast<CSE_ALifeItemAmmo*>(E);
		if (pAmmo) pAmmo->a_elapsed = (u16)ammo_rounds;
	}

	return spawn_end(E, m_server->GetServerClient()->ID);
}

void game_sv_freemp::AddMoneyToPlayer(game_PlayerState* ps, s32 amount)
{
	if (!ps) return;

	Msg("- Add money to player: [%u]%s, %d amount", ps->GameID, ps->getName(), amount);

	s64 total_money = ps->money_for_round;
	total_money += amount;

	if (total_money < 0)
		total_money = 0;

	if (total_money > std::numeric_limits<s32>().max())
	{
		Msg("! The limit of the maximum amount of money has been exceeded.");
		total_money = std::numeric_limits<s32>().max() - 1;
	}

	ps->money_for_round = s32(total_money);
	signal_Syncronize();
}

void game_sv_freemp::OnTransferMoney(NET_Packet& P, ClientID const& clientID)
{
	ClientID to;
	s32 money;

	P.r_clientID(to);
	P.r_s32(money);

	Msg("* Try to transfer money from %u to %u. Amount: %d", clientID.value(), to.value(), money);

	game_PlayerState* ps_from = get_id(clientID);
	if (!ps_from)
	{
		Msg("! Can't find player state with id=%u", clientID.value());
		return;
	}

	game_PlayerState* ps_to = get_id(to);
	if (!ps_to)
	{
		Msg("! Can't find player state with id=%u", to.value());
		return;
	}

	if (money <= 0 || ps_from->money_for_round < money) return;

	AddMoneyToPlayer(ps_from, -money);
	AddMoneyToPlayer(ps_to, money);
}

void game_sv_freemp::on_death(CSE_Abstract* e_dest, CSE_Abstract* e_src)
{
	inherited::on_death(e_dest, e_src);

	if (!ai().get_alife())
		return;

	alife().on_death(e_dest, e_src);
}


// Coop prototype: the single-player spawn data (level.spawn) references NPC profiles and
// A-Life logic that the MP server cannot resolve (e.g. unknown character profile -> fatal error).
// Intentionally empty: only players are spawned, at the respawn points from level.game.
void game_sv_freemp::sls_default()
{
	// Coop prototype: load world objects from the single-player level.spawn.
	// NPCs, stalkers, smart terrains, space restrictors and the SP actor are skipped
	// (they need profiles/A-Life that MP does not have). Object type is decided from the config section only.
	// Note: the round start (game_sv_mp::OnRoundStart) runs SLS_Clear + SLS_Default again, so the world is re-spawned on every call.

	string_path fn_spawn;
	if (!FS.exist(fn_spawn, "$level$", "level.spawn"))
	{
		Msg("! [coop] level.spawn not found, nothing to spawn");
		return;
	}

	extern int g_coop_skip_level_zones; // COOP: console variable coop_skip_level_zones (console_commands.cpp)
	extern int g_coop_alife_switch; // COOP: skipping level.spawn zones is only safe when the A-Life switch manages the registry copies
	auto wanted_class = [](LPCSTR c) -> bool
	{
		static const char* exact[] = { "O_CLMBL", "O_BRKBL", "O_DSTR_S", "O_PHYS_S", "SO_HLAMP", "Z_CFIRE" };
		for (auto e : exact)
			if (0 == xr_strcmp(c, e)) return true;
		return 0 == strncmp(c, "ZS_", 3);
	};

	IReader* SP = FS.r_open(fn_spawn);
	NET_Packet P;
	u32 S_id = 0;
	u32 spawned = 0, skipped = 0;
	std::map<std::string, u32> spawned_stat;
	for (IReader* S = SP->open_chunk_iterator(S_id); S; S = SP->open_chunk_iterator(S_id, S))
	{
		P.B.count = S->length();
		S->r(P.B.data, P.B.count);

		u16 ID;
		P.r_begin(ID);
		R_ASSERT(M_SPAWN == ID);

		string64 s_name;
		P.r_stringZ(s_name);

		const bool has_section = pSettings->section_exist(s_name);
		LPCSTR cls = (has_section && pSettings->line_exist(s_name, "class")) ? pSettings->r_string(s_name, "class") : "";
		const bool is_item = has_section && pSettings->line_exist(s_name, "inv_weight");
		// COOP: with A-Life running the simulator already creates its own copies of the ladders (O_CLMBL) from alife.spawn;
		// two overlapping copies break climbing, so skip the level.spawn ones.
		if (ai().get_alife() && (0 == xr_strcmp(cls, "O_CLMBL") || 0 == xr_strcmp(cls, "O_BRKBL") || 0 == xr_strcmp(cls, "SO_HLAMP") || 0 == xr_strcmp(cls, "Z_CFIRE") || (g_coop_skip_level_zones && g_coop_alife_switch && 0 == strncmp(cls, "ZS_", 3)))) { ++skipped; continue; } // COOP: verified duplicates (counts 896/119/32/22 match A-Life copies)
		if (!(is_item || wanted_class(cls)))
		{
			++skipped;
			continue;
		}

		P.r_begin(ID); // rewind: Process_spawn reads the packet from the start

		ClientID clientID;
		clientID.set(0);
		m_server->m_bSkipGameTypeCheck = true;
		CSE_Abstract* E = m_server->Process_spawn(P, clientID);
		m_server->m_bSkipGameTypeCheck = false;
		if (E) { ++spawned; ++spawned_stat[cls]; } else ++skipped;
	}
	FS.r_close(SP);
	for (const auto& kv : spawned_stat)
		Msg("* [coop] spawned class %s: %u", kv.first.c_str(), kv.second);
	Msg("* [coop] level.spawn: spawned %u objects, skipped %u", spawned, skipped);
}

void game_sv_freemp::Create(shared_str& options)
{
	inherited::Create(options);
	R_ASSERT2(rpoints[0].size(), "rpoints for players not found");

	switch_Phase(GAME_PHASE_PENDING);

	::Random.seed(GetTickCount());
	m_CorpseList.clear();
}

// COOP: spawn point choice. The stock choice is random and does not look at who stands there: two players on one point end up
// inside each other and the physics throws one of them far up. Points with a living player within COOP_RP_CLEAR_RADIUS are skipped
// (if every point is taken, the one farthest from any player is used), and a chosen point is held for a few seconds so two
// spawns in the same moment (the first body may not exist yet) do not pick the same point.
void game_sv_freemp::assign_RP(CSE_Abstract* E, game_PlayerState* ps_who)
{
	CSE_ALifeCreatureActor* coop_pa = smart_cast<CSE_ALifeCreatureActor*>(E);
	if (!coop_pa)
	{
		inherited::assign_RP(E, ps_who); // spectators and everything else: as before
		return;
	}
	const u32 coop_team = coop_pa->g_team();
	if (coop_team >= TEAM_COUNT || rpoints[coop_team].empty())
	{
		inherited::assign_RP(E, ps_who);
		return;
	}
	constexpr float COOP_RP_CLEAR_RADIUS = 2.0f;
	constexpr u32   COOP_RP_HOLD_MS = 4000;

	xr_vector<RPoint>& coop_rp = rpoints[coop_team];
	xr_vector<float> coop_mind(coop_rp.size(), flt_max);
	u32 coop_players = 0;
	struct coop_rp_scan
	{
		xr_vector<RPoint>* rp;
		xr_vector<float>* mind;
		game_PlayerState* self;
		u32* players;
		void operator()(IClient* client)
		{
			xrClientData* cl = static_cast<xrClientData*>(client);
			game_PlayerState* ps = cl->ps;
			if (!ps || ps == self || ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD))
				return;
			CActor* a = smart_cast<CActor*>(Level().Objects.net_Find(ps->GameID));
			if (!a || !a->g_Alive())
				return;
			++(*players);
			for (u32 i = 0; i < rp->size(); ++i)
			{
				const float d = (*rp)[i].P.distance_to(a->Position());
				if (d < (*mind)[i])
					(*mind)[i] = d;
			}
		}
	} coop_scan{ &coop_rp, &coop_mind, ps_who, &coop_players };
	m_server->ForEachClientDo(coop_scan);

	const u32 coop_now = Level().timeServer();
	xr_vector<u32> coop_free;
	for (u32 i = 0; i < coop_rp.size(); ++i)
		if (coop_mind[i] > COOP_RP_CLEAR_RADIUS && coop_rp[i].TimeToUnfreeze <= coop_now)
			coop_free.push_back(i);

	u32 coop_pick = 0;
	if (!coop_free.empty())
		coop_pick = coop_free[::Random.randI((int)coop_free.size())];
	else
		for (u32 i = 1; i < coop_rp.size(); ++i) // every point is taken or held: the one farthest from any living player
			if (coop_mind[i] > coop_mind[coop_pick])
				coop_pick = i;

	coop_rp[coop_pick].TimeToUnfreeze = coop_now + COOP_RP_HOLD_MS;
	E->o_Position.set(coop_rp[coop_pick].P);
	E->o_Angle.set(coop_rp[coop_pick].A);
}

// player connect #1
void game_sv_freemp::OnPlayerConnect(ClientID id_who)
{
	inherited::OnPlayerConnect(id_who);

	xrClientData* xrCData = m_server->ID_to_client(id_who);
	game_PlayerState* ps_who = get_id(id_who);

	if (!xrCData->flags.bReconnect)
	{
		ps_who->clear();
		ps_who->team = 0;
		ps_who->skin = -1;
	};
	ps_who->setFlag(GAME_PLAYER_FLAG_SPECTATOR);

	ps_who->resetFlag(GAME_PLAYER_FLAG_SKIP);

	if (g_dedicated_server && (xrCData == m_server->GetServerClient()))
	{
		ps_who->setFlag(GAME_PLAYER_FLAG_SKIP);
		return;
	}
}

// player connect #2
void game_sv_freemp::OnPlayerConnectFinished(ClientID id_who)
{
	xrClientData* xrCData = m_server->ID_to_client(id_who);
	SpawnPlayer(id_who, "spectator");

	if (xrCData)
	{
		R_ASSERT2(xrCData->ps, "Player state not created yet");
		NET_Packet					P;
		GenerateGameMessage(P);
		P.w_u32(GAME_EVENT_PLAYER_CONNECTED);
		P.w_clientID(id_who);
		xrCData->ps->team = 0;
		xrCData->ps->setFlag(GAME_PLAYER_FLAG_SPECTATOR);
		xrCData->ps->setFlag(GAME_PLAYER_FLAG_READY);
		xrCData->ps->net_Export(P, TRUE);
		u_EventSend(P);
		xrCData->net_Ready = TRUE;
	};
}

void game_sv_freemp::SetSkin(CSE_Abstract* E, u16 Team, u16 ID)
{
	if (!E) return;
	//-------------------------------------------
	CSE_Visual* pV = smart_cast<CSE_Visual*>(E);
	if (!pV) return;
	//-------------------------------------------
	string256 SkinName = {};

	if (pSettings->section_exist("mp_skins_path") && pSettings->line_exist("mp_skins_path", "skin_path"))
	{
		xr_strcpy(SkinName, pSettings->r_string("mp_skins_path", "skin_path"));
	}

	//загружены ли скины для этой комманды
//	if (SkinID != -1) ID = u16(SkinID);

	if (!TeamList.empty() &&
		TeamList.size() > Team &&
		!TeamList[Team].aSkins.empty())
	{
		//загружено ли достаточно скинов для этой комманды
		if (TeamList[Team].aSkins.size() > ID)
		{
			xr_strcat(SkinName, TeamList[Team].aSkins[ID].c_str());
		}
		else
			xr_strcat(SkinName, TeamList[Team].aSkins[0].c_str());
	}
	else
	{
		//скины для такой комманды не загружены
		switch (Team)
		{
		case 0:
			xr_strcat(SkinName, "stalker_hood_multiplayer");
			break;
		case 1:
			xr_strcat(SkinName, "soldat_beret");
			break;
		case 2:
			xr_strcat(SkinName, "stalker_black_mask");
			break;
		default:
			R_ASSERT2(0, "Unknown Team");
			break;
		};
	};

	xr_strcat(SkinName, ".ogf");
	Msg("* Skin - %s", SkinName);
	int len = xr_strlen(SkinName);
	R_ASSERT2(len < 64, "Skin Name is too LONG!!!");
	pV->set_visual(SkinName);
	//-------------------------------------------
}

void game_sv_freemp::OnPlayerReady(ClientID id_who)
{
	switch (Phase())
	{
	case GAME_PHASE_INPROGRESS:
	{
		xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(id_who);
		game_PlayerState* ps = get_id(id_who);
		if (ps->IsSkip())					break;

		if (!(ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD)))	break;

		xrClientData* xrSCData = (xrClientData*)m_server->GetServerClient();

		CSE_Abstract* pOwner = xrCData->owner;
		RespawnPlayer(id_who, false);
		pOwner = xrCData->owner;

	} break;

	default:
		break;
	};
}

void game_sv_freemp::RespawnPlayer(ClientID id_who, bool NoSpectator)
{
	inherited::RespawnPlayer(id_who, NoSpectator);

	xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(id_who);
	if (!xrCData) return;

	game_PlayerState* ps = xrCData->ps;
	if (!ps) return;

	CSE_ALifeCreatureActor* pA = smart_cast<CSE_ALifeCreatureActor*>(xrCData->owner);
	if (!pA) return;


	string_path fname = {};
	FS.update_path(fname, "$game_config$", "mp\\fmp_respawn_items.ltx");
	CInifile Ini(fname, TRUE);

	if (!Ini.section_exist("spawn"))
	{
		SpawnItemToActor(pA->ID, "mp_players_rukzak");
		SpawnItemToActor(pA->ID, "device_pda");

		return;
	}

	const char* N = nullptr;
	const char* V = nullptr;

	for (u32 k = 0; Ini.r_line("spawn", k, &N, &V); k++)
	{
		u32 Value = 1;
		float cond = -1.f;

		if (V && xr_strlen(V))
		{
			string64 buf;
			Value = atoi(_GetItem(V, 0, buf));
			if (_GetItemCount(V) > 1)
			{
				string64 buf2;
				cond = (float)atof(_GetItem(V, 1, buf2)) / 100.f;
			}
		}

		if (!pSettings->section_exist(N))
		{
			Msg("! [coop] start kit: section '%s' does not exist, skipped", N);
			continue;
		}

		if (pSettings->line_exist(N, "box_size"))
		{
			// ammo: Value = total rounds, split into boxes
			u32 box = pSettings->r_u32(N, "box_size");
			u32 left = Value;
			while (left > 0 && box > 0)
			{
				u32 n = left < box ? left : box;
				SpawnItemToActor(pA->ID, N, -1.f, n);
				left -= n;
			}
			continue;
		}

		for (u32 Iter = 0; Iter < Value; Iter++)
		{
			SpawnItemToActor(pA->ID, N, cond, 0);
		}
	}
}

void game_sv_freemp::OnDetach(u16 eid_who, u16 eid_what)
{
	CSE_ActorMP* e_who = smart_cast<CSE_ActorMP*>(m_server->ID_to_entity(eid_who));
	if (!e_who)
		return;

	CSE_Abstract* e_entity = m_server->ID_to_entity(eid_what);
	if (!e_entity)
		return;

	// drop players bag
	if (!e_who->g_Alive())
	{
		if (e_entity->m_tClassID == CLSID_OBJECT_PLAYERS_BAG)
		{
			OnDetachPlayersBag(e_who, e_entity);
		}
	}
}

// player disconnect
void game_sv_freemp::OnPlayerDisconnect(ClientID id_who, LPSTR Name, u16 GameID)
{
	CActorMP* actor = smart_cast<CActorMP*>(Level().Objects.net_Find(GameID));
	if (!actor) return;

#ifdef IXR_MP_SQL

	if (actor)
	{
		int cur_user_id = GSQLConnector->GetUserIdByName(actor->Name());
		if (cur_user_id > 0)
		{
			GSQLConnector->DeleteInventory(cur_user_id);
			for (PIItem _item : actor->inventory().m_all)
			{
				auto item = _item->cast_game_object();
				if (actor->is_alive()) {

					u64 state = 0;

					if (item->cNameSect() == "device_pda")
						continue;
					if (item->cNameSect() == "bolt")
						continue;
					if (item->cNameSect() == "mp_players_rukzak")
						continue;
					if (item->cNameSect() == "mp_wpn_binoc")
						continue;
					if (item->cNameSect() == "wpn_binoc")
						continue;

					CWeaponMagazined* wpn = smart_cast<CWeaponMagazined*>(item);

					if (wpn != nullptr && wpn->WpnCanShoot())
					{
						DBService::ItemDBState dbState = {};
						dbState.Condition = wpn->GetCondition() * 100;
						dbState.AmmoType = wpn->GetAmmoType();
						dbState.AmmoCount = wpn->GetAmmoElapsed();
						if (wpn->IsScopeAttached() && wpn->get_ScopeStatus() != ALife::eAddonPermanent && wpn->get_ScopeStatus() != ALife::eAddonDisabled)
							dbState.AddonScopeID = map_items[wpn->GetScopeName().c_str()];
						if (wpn->IsSilencerAttached() && wpn->get_SilencerStatus() != ALife::eAddonPermanent && wpn->get_SilencerStatus() != ALife::eAddonDisabled)
							dbState.AddonSilenceID = map_items[wpn->GetSilencerName().c_str()];
						if(wpn->IsGrenadeLauncherAttached() && wpn->get_GrenadeLauncherStatus() != ALife::eAddonPermanent && wpn->get_GrenadeLauncherStatus() != ALife::eAddonDisabled)
							dbState.AddonLauncherID = map_items[wpn->GetGrenadeLauncherName().c_str()];
						state = dbState.dummy;
					}

					GSQLConnector->SaveInventory(cur_user_id, map_items[item->cNameSect().c_str()], state);
				}
			}
			actor->inventory().Clear();
			DBService::UserDBProperty g = 
			{
				cur_user_id,
				actor->conditions().GetHealth(),
				actor->conditions().GetPower(),
				actor->conditions().GetRadiation(),
				actor->conditions().GetPsy(),
				actor->conditions().GetSleepiness(),
				actor->conditions().GetSatiety(),
				actor->conditions().GetThirst(), 
				actor->conditions().BleedingSpeed(), 
				(int)actor->get_money(),
				actor->Community(),
				actor->Position()
			};

			GSQLConnector->UpdateInsertProperty(g);
		}
		else
		{
			Msg("! SOSI DJOPU - %s", actor->Name());
		}
	}
#endif

	if (actor->g_Alive())
	{
		CSE_Abstract* e_entity = server().game->get_entity_from_eid(actor->ID());
		// COOP: a REMOTE player's actor is destroyed the normal way (children first, broadcast to all clients).
// The silent entity_Destroy left a ghost body on the host and orphaned items (assert on host exit).
if (e_entity && id_who != m_server->GetServerClient()->ID)
{
    xrClientData* coop_srv_cl = (xrClientData*)m_server->GetServerClient();
    xr_vector<u16> coop_todo;
    coop_todo.push_back(e_entity->ID);
    for (size_t coop_i = 0; coop_i < coop_todo.size(); ++coop_i)
    {
        CSE_Abstract* coop_e = get_entity_from_eid(coop_todo[coop_i]);
        if (!coop_e) continue;
        for (u32 coop_c = 0; coop_c < coop_e->children.size(); ++coop_c)
            coop_todo.push_back(coop_e->children[coop_c]);
        if (coop_e->owner && coop_e->owner->owner == coop_e && coop_e->owner != coop_srv_cl)
            coop_e->owner->owner = nullptr;
        coop_e->owner = coop_srv_cl;
    }
    NET_Packet coop_P;
    coop_P.w_begin(M_EVENT);
    coop_P.w_u32(Device.dwTimeGlobal - 2 * NET_Latency);
    coop_P.w_u16(GE_DESTROY);
    coop_P.w_u16(e_entity->ID);
    m_server->Process_event_destroy(coop_P, coop_srv_cl->ID, 0, e_entity->ID, nullptr);
}
else
    Level().Server->entity_Destroy(e_entity);
		inherited::OnPlayerDisconnect(id_who, Name, GameID);
	}
        else
        {
                // COOP: player quit while dead - let the normal timer remove the body (before this nothing ran and the corpse stayed forever)
                AllowDeadBodyRemove(id_who, GameID);
        }
}

void game_sv_freemp::OnPlayerKillPlayer(game_PlayerState* ps_killer, game_PlayerState* ps_killed, KILL_TYPE KillType, SPECIAL_KILL_TYPE SpecialKillType, CSE_Abstract* pWeaponA)
{
	if (ps_killed)
	{
		ps_killed->setFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD);
		ps_killed->DeathTime = Device.dwTimeGlobal;
	}
	signal_Syncronize();
}

void game_sv_freemp::OnPlayerRepairItem(NET_Packet& P, ClientID const& clientID)
{
	game_PlayerState* ps = get_id(clientID);
	if (!ps) return;
	u16 itemId = P.r_u16();
	s32 cost = P.r_s32();
	PIItem item = smart_cast<CInventoryItem*>(Level().Objects.net_Find(itemId));
	if (!item) return;
	if (ps->money_for_round < cost) return;
	AddMoneyToPlayer(ps, -cost);
	NET_Packet NP;
	CGameObject::u_EventGen(NP, GE_REPAIR_ITEM, itemId);
	CGameObject::u_EventSend(NP);
	GenerateGameMessage(NP);
	NP.w_u32(GAME_EVENT_MP_REPAIR_SUCCESS);
	NP.w_u16(itemId);
	m_server->SendTo(clientID, NP);
}

// COOP: defined in level_script.cpp (calls coop_net.on_client_message of the host's Lua)
void coop_deliver_client_lua_message(u16 actor_id, LPCSTR msg);

void game_sv_freemp::OnEvent(NET_Packet& P, u16 type, u32 time, ClientID sender)
{
	switch (type)
	{
	case GAME_EVENT_PLAYER_KILL:
	{
		u16 ID = P.r_u16();
		xrClientData* l_pC = (xrClientData*)get_client(ID);
		if (l_pC)
		{
			KillPlayer(l_pC->ID, l_pC->ps->GameID);
		}

		break;
	}
	case GAME_EVENT_TRANSFER_MONEY:
	{
		OnTransferMoney(P, sender);
		break;
	}
	case GAME_EVENT_MP_TRADE:
	{
		OnPlayerTrade(P, sender);
		break;
	}
	case GAME_EVENT_MP_CAR_INPUT:
	{
		u16 CarID = P.r_u16();
		u8 KeyEvent = P.r_u8();
		bool IsHold = !!P.r_u8();

		if (CCar* CarPtr = smart_cast<CCar*>(Level().Objects.net_Find(CarID)))
		{
			if (CarPtr->CoopIsPassengerMe()) // COOP: camfix1 - the key of the remote driver (sent by CCar::OnKeyboardPress of his machine) must not act as a key of the host passenger (camera, gun, fire)
			{
			}
			else if (IsHold)
			{
				CarPtr->OnKeyboardPress(KeyEvent);
			}
			else
			{
				CarPtr->OnKeyboardRelease(KeyEvent);
			}
		}

		break;
	}
	case GAME_EVENT_MP_REPAIR:
	{
		OnPlayerRepairItem(P, sender);
		break;
	}
	case COOP_GAME_EVENT_CAR_DOOR: // COOP: a client uses a door of a car it does not drive; the host operates it
	{
		const u16 coop_car_id = P.r_u16();
		const u16 coop_door_bone = P.r_u16();
		const u8 coop_door_cmd = P.r_elapsed() ? P.r_u8() : u8(0); // COOP: door command (0 use, 1 open, 2 close)
		if (CCar* coop_car = smart_cast<CCar*>(Level().Objects.net_Find(coop_car_id)))
			coop_car->CoopDoorCmd(coop_door_bone, coop_door_cmd);
		break;
	}
	case COOP_GAME_EVENT_COVER: // COOP: a client reports whether it stands in a surge shelter
	{
		const u8 covered = P.r_u8();
		if (xrClientData* coop_cd = (xrClientData*)m_server->ID_to_client(sender))
		{
			if (coop_cd->ps)
			{
				SCoopCover coop_rec;
				coop_rec.covered = covered;
				coop_rec.time = Device.dwTimeGlobal;
				m_coop_cover[coop_cd->ps->GameID] = coop_rec;
			}
		}
		break;
	}
	case COOP_GAME_EVENT_LUAC: // COOP: a text message of a client's Lua
	{
		xr_string coop_msg;
		P.r_stringZ(coop_msg);
		if (xrClientData* coop_cd = (xrClientData*)m_server->ID_to_client(sender))
		{
			if (coop_cd->ps)
				coop_deliver_client_lua_message(coop_cd->ps->GameID, coop_msg.c_str());
		}
		break;
	}
	case GAME_EVENT_MP_ACTOR_SPAWN:
	{
#ifdef IXR_MP_SQL
		game_PlayerState* ps = nullptr;
		if (xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(sender))
		{
			ps = xrCData->ps;
		}

		if (!ps) return;

		CActorMP* actor = smart_cast<CActorMP*>(Level().Objects.net_Find(ps->GameID));
		if (!actor) return;

		GSQLConnector->PushTask
		(
			[actor, ps, this]()
			{
				int cur_user_id = GSQLConnector->GetUserIdByName(ps->getName());

				if (cur_user_id <= 0)
				{
					return;
				}

				DBService::UserDBProperty res_data = GSQLConnector->SelectProperty(cur_user_id);
				if (res_data.health > 0)
				{
					actor->conditions().ChangeHealth(res_data.health);
					actor->conditions().ChangePower(res_data.stamina);
					actor->conditions().ChangeRadiation(res_data.radiation);
					actor->conditions().ChangePsyHealth(res_data.psy);
					actor->conditions().ChangeSleepiness(res_data.sleepiness);
					actor->conditions().ChangeSatiety(res_data.hunger);
					actor->conditions().ChangeThirst(res_data.thirst);
					actor->conditions().ChangeBleeding(res_data.wounds);
					ps->money_for_round = res_data.money;
					ps->team = res_data.community;

					xr_vector<int> items = GSQLConnector->LoadInventory(cur_user_id);
					for (int itm : items)
					{
						auto it = std::find_if(map_items.begin(), map_items.end(), [itm](const auto& pair)
						{
							return pair.second == itm;
						});

						xrCriticalSectionGuard guard(SpawnGuard);
						DoSpawnList[actor->ID()].push_back((*it).first.c_str());
					}
					actor->SetActorPosition(res_data.position);
					signal_Syncronize();
				}
			}
		);
#endif
		break;
	}
	default: inherited::OnEvent(P, type, time, sender);
	}
}

void game_sv_freemp::Update()
{
	inherited::Update();
	// COOP: world tick. The solo hero used to drive the world managers (weather, stash manager, surge...) from the first second of the server. He stays offline
	// now (coop_ghost_online 0), so the host's server loop calls coop_actor.coop_world_tick about 10 times a second, with or without a player actor.
	{
		extern int g_coop_ghost_latched;
		static u32 s_coop_world_next = 0;
		if (!g_coop_ghost_latched && Phase() == GAME_PHASE_INPROGRESS && ai().get_alife() && Device.dwTimeGlobal >= s_coop_world_next)
		{
			s_coop_world_next = Device.dwTimeGlobal + 100;
			luabind::functor<void> coop_world_tick;
			if (ai().script_engine().functor("coop_actor.coop_world_tick", coop_world_tick))
				coop_world_tick();
		}
	}

	if (Phase() != GAME_PHASE_INPROGRESS)
	{
		OnRoundStart();
	}

	xrCriticalSectionGuard guard(SpawnGuard);
	for (auto& [ID, Items] : DoSpawnList)
	{
		for (shared_str ItemName : Items)
		{
			SpawnItemToActor(ID, *ItemName);
		}
	}

	DoSpawnList.clear();
	// COOP: weather heartbeat: re-send the current weather so a player who joined later (or missed a change) catches up
	if (m_coop_weather_name.size() && Device.dwTimeGlobal >= m_coop_weather_next)
	{
		const shared_str coop_w = m_coop_weather_name;
		CoopSyncWeather(coop_w.c_str(), false);
	}
	// COOP: weather effect heartbeat: while the effect runs on the host, tell the clients the remaining time (late joiners, lost message)
	if (m_coop_wfx_name.size() && Device.dwTimeGlobal >= m_coop_wfx_next)
	{
		if (g_pGamePersistent && g_pGamePersistent->Environment().IsWFXPlaying())
			CoopSyncWfx(1, m_coop_wfx_name.c_str(), g_pGamePersistent->Environment().wfx_time);
		else
			m_coop_wfx_name = "";
	}
        // COOP: destroy the empty players bags queued by OnDetachPlayersBag (not inside OnDetach itself)
        if (!m_coop_bags_to_destroy.empty())
        {
                xr_vector<u16> coop_bags;
                coop_bags.swap(m_coop_bags_to_destroy);
                for (u16 coop_bag_id : coop_bags)
                {
                        if (CSE_Abstract* coop_bag = get_entity_from_eid(coop_bag_id))
                                DestroyGameItem(coop_bag);
                }
        }
}

BOOL game_sv_freemp::OnTouch(u16 eid_who, u16 eid_what, BOOL bForced)
{
	CSE_ActorMP* e_who = smart_cast<CSE_ActorMP*>(m_server->ID_to_entity(eid_who));
	if (!e_who)
		return TRUE;

	CSE_Abstract* e_entity = m_server->ID_to_entity(eid_what);
	if (!e_entity)
		return FALSE;

	// pick up players bag
	if (e_entity->m_tClassID == CLSID_OBJECT_PLAYERS_BAG)
	{
		return OnTouchPlayersBag(e_who, e_entity);
	}

	return TRUE;
}

// COOP: with A-Life active, an item created by script (alife():create) inside an online inventory box goes through
// Process_spawn and is NOT put into the A-Life object registry in coop (game_sv_mp has no OnCreate). Scripts then
// cannot find it by alife():object(id) (stash notes/photo cards were duplicated every tick). Register only such
// parented items, like game_sv_Single::OnCreate does for boxes and traders.
void game_sv_freemp::OnCreate(u16 id_who)
{
	if (!ai().get_alife())
		return;

	CSE_Abstract* e_who = get_entity_from_eid(id_who);
	if (!e_who || !e_who->m_bALifeControl || e_who->ID_Parent == 0xffff)
		return;

	CSE_ALifeObject* alife_object = smart_cast<CSE_ALifeObject*>(e_who);
	if (!alife_object)
		return;

	CSE_ALifeDynamicObject* parent = ai().alife().objects().object(alife_object->ID_Parent, true);
	if (!parent || !smart_cast<CSE_ALifeInventoryBox*>(parent))
		return;

	// already known to the registry (registered by the A-Life itself)
	if (ai().alife().objects().object(alife_object->ID, true))
		return;

	alife_object->m_bOnline = true;
	alife().create(alife_object);
}

// COOP: name of the weather cycle that owns a keyframe descriptor (the pair of keyframes can come from two different cycles)
static bool coop_find_env_owner(CEnvironment& env, CEnvDescriptor* d, shared_str& owner)
{
	for (auto& kv : env.WeatherCycles)
		for (CEnvDescriptor* x : kv.second)
			if (x == d)
			{
				owner = kv.first;
				return true;
			}
	return false;
}

// COOP: send the host's current weather to all clients (and remember it for the periodic re-send)
void game_sv_freemp::CoopSyncWeather(LPCSTR name, bool forced)
{
	if (!name || !name[0])
		return;
	m_coop_weather_name = name;
	m_coop_weather_next = Device.dwTimeGlobal + 20000;
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_WEATHER);
	P.w_stringZ(name);
	P.w_u8(forced ? 1 : 0);
	// COOP: the exact pair of keyframes the host is blending now (two clients that cross the hour boundary at different moments
	// would otherwise pick different "next" keyframes). Not sent while a weather effect (surge) is playing.
	shared_str coop_w0, coop_w1;
	bool coop_has_pair = false;
	CEnvironment* coop_env = g_pGamePersistent ? &g_pGamePersistent->Environment() : nullptr;
	if (coop_env && !coop_env->bWFX && coop_env->Current[0] && coop_env->Current[1])
		coop_has_pair = coop_find_env_owner(*coop_env, coop_env->Current[0], coop_w0) && coop_find_env_owner(*coop_env, coop_env->Current[1], coop_w1);
	P.w_u8(coop_has_pair ? 1 : 0);
	if (coop_has_pair)
	{
		P.w_stringZ(coop_w0.c_str());
		P.w_stringZ(coop_env->Current[0]->m_identifier.c_str());
		P.w_stringZ(coop_w1.c_str());
		P.w_stringZ(coop_env->Current[1]->m_identifier.c_str());
	}
	u_EventSend(P);
}

// COOP: send a weather effect (surge) of the host to all clients
void game_sv_freemp::CoopSyncWfx(u8 action, LPCSTR name, float time)
{
	if (action == 2)
		m_coop_wfx_name = "";
	else if (name && name[0])
		m_coop_wfx_name = name;
	else
		return;
	m_coop_wfx_next = Device.dwTimeGlobal + 20000;
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_WFX);
	P.w_u8(action);
	P.w_stringZ(name ? name : "");
	P.w_float(time);
	u_EventSend(P);
}

// COOP: send a text message of the host's Lua to every client (they hand it to coop_net.on_message)
void game_sv_freemp::CoopSendLua(LPCSTR msg)
{
	if (!msg || !msg[0])
		return;
	if (xr_strlen(msg) > 7000)
	{
		Msg("! [coop-net] message too long (%u), dropped", (u32)xr_strlen(msg));
		return;
	}
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_LUA);
	P.w_stringZ(msg);
	u_EventSend(P);
}

// COOP: the host forwards a door command to the client that drives the car (every client gets it, only the driver acts)
void game_sv_freemp::CoopSendCarDoor(u16 actorId, u16 carId, u16 bone, u8 cmd)
{
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_CAR_DOOR_FWD);
	P.w_u16(actorId);
	P.w_u16(carId);
	P.w_u16(bone);
	P.w_u8(cmd);
	u_EventSend(P);
}

// COOP: shelter state of a player as last reported by its client (stale after 4 s -> unknown)
int game_sv_freemp::CoopGetCover(u16 actorId)
{
	auto it = m_coop_cover.find(actorId);
	if (it == m_coop_cover.end())
		return -1;
	if (Device.dwTimeGlobal - it->second.time > 4000)
		return -1;
	return it->second.covered ? 1 : 0;
}

// COOP: single clock for the coop world = A-Life clock (same as game_sv_Single). Without A-Life: the plain MP clock.
static inline bool coop_alife_clock() { return ai().get_alife() && ai().alife().initialized(); }

ALife::_TIME_ID game_sv_freemp::GetStartGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().start_game_time() : inherited::GetStartGameTime();
}

ALife::_TIME_ID game_sv_freemp::GetGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetGameTime();
}

float game_sv_freemp::GetGameTimeFactor()
{
	return coop_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetGameTimeFactor();
}

void game_sv_freemp::SetGameTimeFactor(const float fTimeFactor)
{
	if (coop_alife_clock())
		ai().get_alife()->time_manager().set_time_factor(fTimeFactor); // COOP: non-const accessor
	else
		inherited::SetGameTimeFactor(fTimeFactor);
}

ALife::_TIME_ID game_sv_freemp::GetEnvironmentGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetEnvironmentGameTime();
}

float game_sv_freemp::GetEnvironmentGameTimeFactor()
{
	return coop_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetEnvironmentGameTimeFactor();
}

void game_sv_freemp::SetEnvironmentGameTimeFactor(const float fTimeFactor)
{
	if (coop_alife_clock())
		ai().get_alife()->time_manager().set_time_factor(fTimeFactor); // COOP: non-const accessor
	else
		inherited::SetEnvironmentGameTimeFactor(fTimeFactor);
}

// COOP: A-Life online/offline switch (console variable coop_alife_switch 1). Distance used by the switch code (alife_dynamic_object.cpp,
// alife_group_abstract.cpp, alife_online_offline_group.cpp): in single player it is the distance to the solo hero (unchanged);
// in coop it is the distance to the NEAREST LIVING PLAYER (host or any client), so an object stays online while any player is close.
// The player list is rebuilt at most 5 times a second. With no living player the solo hero is used (as before).
extern int   g_coop_alife_switch;
extern float g_coop_alife_distance;
float coop_alife_distance(const Fvector& pos)
{
	CALifeSimulator* sim = ai().get_alife();
	if (!sim)
		return 0.f;
	const Fvector hero_pos = sim->graph().actor()->o_Position;
	if (IsGameTypeSingle() || !g_coop_alife_switch || !g_pGameLevel || !Level().Server)
		return hero_pos.distance_to(pos);

	static xr_vector<Fvector> s_players;
	static u32 s_next = 0;
	const u32 now = Device.dwTimeGlobal;
	if (now >= s_next)
	{
		s_next = now + 200;
		xr_vector<Fvector> scanned; // COOP: a scan with nobody alive must NOT replace the last known positions (death/respawn would switch the whole world)
		struct coop_alife_scan
		{
			xr_vector<Fvector>* out;
			void operator()(IClient* client)
			{
				xrClientData* cl = static_cast<xrClientData*>(client);
				CSE_ALifeCreatureActor* a = cl ? smart_cast<CSE_ALifeCreatureActor*>(cl->owner) : nullptr;
				if (a && a->g_Alive())
				{
					// COOP: while a player sits in a car the server-side actor position is stale (the car is exported instead).
					Fvector coop_pos = a->o_Position;
					CObject* coop_obj = Level().Objects.net_Find(a->ID);
					CActor* coop_actor = coop_obj ? smart_cast<CActor*>(coop_obj) : nullptr;
					CHolderCustom* coop_holder = coop_actor ? coop_actor->Holder() : nullptr;
					CCar* coop_car = coop_holder ? coop_holder->cast_car() : nullptr;
					if (coop_car)
						coop_pos = coop_car->Position();
					out->push_back(coop_pos);
				}
			}
		} coop_scan{ &scanned };
		Level().Server->ForEachClientDo(coop_scan);
		if (!scanned.empty())
			s_players.swap(scanned);
		// online radius = coop_alife_distance; the engine keeps its own factor (online = switch * (1 - factor))
		const float ratio = sim->online_distance() / sim->switch_distance();
		if (ratio > 0.1f)
		{
			const float want = g_coop_alife_distance / ratio;
			if (_abs(sim->switch_distance() - want) > 0.5f)
				sim->set_switch_distance(want);
		}
	}
	float best = flt_max;
	for (u32 i = 0; i < s_players.size(); ++i)
		best = _min(best, s_players[i].distance_to(pos));
	return s_players.empty() ? hero_pos.distance_to(pos) : best;
}

// COOP: with coop_alife_switch 1 the actor of a player is never switched offline by the A-Life (alife_dynamic_object.cpp try_switch_offline)
bool coop_alife_keep_online(const CSE_ALifeDynamicObject* obj)
{
	return g_coop_alife_switch && !IsGameTypeSingle() && smart_cast<const CSE_ALifeCreatureActor*>(obj) != nullptr;
}

// COOP: the solo hero (section "actor") is the only CSE_ALifeCreatureActor in the A-Life registry (players are not registered there). In coop he must not go online:
// as a CActor he would have a body at the south spawn, a third map mark and the solo binder. Offline he stays in the registry, so alife():actor() stays valid.
// coop_ghost_online 1 (latched when the server is created, game_sv_mp.cpp) restores the old behaviour.
extern int g_coop_ghost_latched;
bool coop_alife_ghost_blocked(const CSE_ALifeDynamicObject* obj)
{
	if (IsGameTypeSingle() || g_coop_ghost_latched)
		return false;
	const CSE_ALifeCreatureActor* a = smart_cast<const CSE_ALifeCreatureActor*>(obj);
	if (!a || 0 != xr_strcmp(*a->s_name, "actor"))
		return false;
	static bool s_logged = false;
	if (!s_logged) { s_logged = true; Msg("[coop] solo hero (id %d) is kept offline (coop_ghost_online 0)", (int)a->ID); }
	return true;
}
