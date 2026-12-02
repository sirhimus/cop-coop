#pragma once

#include "game_sv_mp.h"
#include "../../xrEngine/pure_relcase.h"

class game_sv_freemp :
	public game_sv_mp, 
	private pure_relcase
{
	using inherited = game_sv_mp;
	xr_hash_map<xr_string, int> map_quest;
	xr_hash_map<xr_string, int> map_items;
public:
	game_sv_freemp();
	virtual							~game_sv_freemp();

	virtual		void				Create(shared_str& options);
	// COOP: a new player never spawns on top of a living one (two bodies in one spot throw one of them into the sky)
	virtual		void				assign_RP(CSE_Abstract* E, game_PlayerState* ps_who);


	virtual		bool				UseSKin() const { return false; }

	// Coop prototype: do not load the single-player level.spawn into the MP server
	virtual		bool				custom_sls_default() { return true; }
	virtual		void				sls_default();
	bool						m_coop_level_spawned = false;
	virtual		void				SetSkin(CSE_Abstract* E, u16 Team, u16 ID);

	virtual		LPCSTR				type_name() const { return "freemp"; };
	void							net_Relcase(CObject* O) {};

	void									AddMoneyToPlayer(game_PlayerState* ps, s32 amount);
	CSE_Abstract* SpawnItemToActor(u16 actorId, LPCSTR name, float condition = -1.f, u32 ammo_rounds = 0); // COOP (furnpick1): returns the spawned server entity (null if nothing was spawned)
	virtual		void				on_death(CSE_Abstract* e_dest, CSE_Abstract* e_src);
	virtual		void				OnTransferMoney(NET_Packet& P, ClientID const& clientID);

	virtual		void				OnPlayerReady(ClientID id_who);
	virtual		void				OnPlayerConnect(ClientID id_who);
	virtual		void				OnPlayerConnectFinished(ClientID id_who);
	virtual		void				OnPlayerDisconnect(ClientID id_who, LPSTR Name, u16 GameID);
	virtual		void				OnPlayerKillPlayer(game_PlayerState* ps_killer, game_PlayerState* ps_killed, KILL_TYPE KillType, SPECIAL_KILL_TYPE SpecialKillType, CSE_Abstract* pWeaponA);
	virtual		void				OnPlayerRepairItem(NET_Packet& P, ClientID const& clientID);
	virtual		void				OnEvent(NET_Packet& tNetPacket, u16 type, u32 time, ClientID sender);
	// COOP: register items created inside an online box in the A-Life registry (as game_sv_Single::OnCreate does)
	virtual		void				OnCreate(u16 id_who);
	// COOP: weather sync. Lua level.set_weather() on the host is mirrored to every client with a game message
	static constexpr u32			COOP_GAME_EVENT_WEATHER = 0x434F5001u;
	void							CoopSyncWeather(LPCSTR name, bool forced);
	// COOP: weather effects (surge): action 0 = start, 1 = start from time, 2 = stop
	static constexpr u32			COOP_GAME_EVENT_WFX = 0x434F5002u;
	void							CoopSyncWfx(u8 action, LPCSTR name, float time);
	// COOP: generic host -> clients text channel for Lua (stashes, map marks, ...): level.coop_broadcast(str) on the host, coop_net.on_message(str) on every client
	static constexpr u32			COOP_GAME_EVENT_LUA = 0x434F5003u;
	void							CoopSendLua(LPCSTR msg);
	// COOP: surge shelter state reported by every client (inside GE_GAME_EVENT; the u16 type is above the engine's own values)
	static constexpr u16			COOP_GAME_EVENT_COVER = 0xC003;
	// COOP: a client uses a door of a car it does not drive; the host operates it (u16 car id, u16 door bone id)
	static constexpr u16			COOP_GAME_EVENT_CAR_DOOR = 0xC005; // + u8 cmd (0 use, 1 open, 2 close)
	// COOP: the host forwards a door command to the client that drives the car (game message: u16 actor id of the driver, u16 car id, u16 door bone, u8 cmd)
	static constexpr u32			COOP_GAME_EVENT_CAR_DOOR_FWD = 0x434F5004u;
	void							CoopSendCarDoor(u16 actorId, u16 carId, u16 bone, u8 cmd);
	// COOP: generic client -> host text channel for Lua: level.coop_send_host(str) on a client, coop_net.on_client_message(actor id, str) on the host
	static constexpr u16			COOP_GAME_EVENT_LUAC = 0xC004;
	int								CoopGetCover(u16 actorId); // -1 = unknown or stale, 0 = exposed, 1 = in a shelter
	// COOP: one clock for the coop world = the A-Life clock (as game_sv_Single does); clients get it in net_Export_GameTime
	using inherited::SetGameTimeFactor;
	using inherited::SetEnvironmentGameTimeFactor;
	virtual		ALife::_TIME_ID		GetStartGameTime();
	virtual		ALife::_TIME_ID		GetGameTime();
	virtual		float				GetGameTimeFactor();
	virtual		void				SetGameTimeFactor(const float fTimeFactor);
	virtual		ALife::_TIME_ID		GetEnvironmentGameTime();
	virtual		float				GetEnvironmentGameTimeFactor();
	virtual		void				SetEnvironmentGameTimeFactor(const float fTimeFactor);

	virtual		void				Update();

	virtual		void				RespawnPlayer(ClientID id_who, bool NoSpectator);
	virtual		BOOL                OnTouch(u16 eid_who, u16 eid_what, BOOL bForced = false);
	virtual		void				OnDetach(u16 eid_who, u16 eid_what);
	virtual		void				OnPlayerTrade(NET_Packet& P, ClientID const& clientID);

	// drop items after death
	virtual		void				FillDeathActorRejectItems(CSE_ActorMP* actor, xr_vector<CSE_Abstract*>& to_reject);
	BOOL			 	            OnTouchPlayersBag(CSE_ActorMP* actor, CSE_Abstract* item);
	void			             	OnDetachPlayersBag(CSE_ActorMP* actor, CSE_Abstract* item);

private:
	xr_hash_map<u64, xr_vector<shared_str>> DoSpawnList;
	xrCriticalSection SpawnGuard;
        xr_vector<u16> m_coop_bags_to_destroy; // COOP: empty players bags dropped on death, destroyed in Update()
	shared_str m_coop_weather_name; // COOP: last weather set by the host script (re-sent now and then)
	u32 m_coop_weather_next = 0;
	shared_str m_coop_wfx_name; // COOP: weather effect running on the host (re-sent now and then for late joiners)
	u32 m_coop_wfx_next = 0;
	struct SCoopCover { u8 covered; u32 time; }; // COOP: last shelter report of every player actor
	xr_hash_map<u16, SCoopCover> m_coop_cover;
};