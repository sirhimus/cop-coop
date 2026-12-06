#include "StdAfx.h"
#include "pch_script.h"
#include "alife_space.h"
#include "Car.h"
#include "CarWeapon.h"
#include "script_game_object.h"
float coop_service_fuel_for(CCar* car, u16 actor_id, u16 item_id, float request, bool drain); // COOP: fuel1 (CarService.cpp)

using namespace luabind;

#pragma optimize("s",on)
void CCar::script_register(lua_State *L)
{
	module(L)
	[
		class_<CCar,bases<CGameObject,CHolderCustom> >("CCar")
			.enum_("wpn_action")
				[
					value("eWpnDesiredDir",							int(CCarWeapon::eWpnDesiredDir)),
					value("eWpnDesiredPos",							int(CCarWeapon::eWpnDesiredPos)),
					value("eWpnActivate",							int(CCarWeapon::eWpnActivate)),
					value("eWpnFire",								int(CCarWeapon::eWpnFire)),
					value("eWpnAutoFire",							int(CCarWeapon::eWpnAutoFire)),
					value("eWpnToDefaultDir",						int(CCarWeapon::eWpnToDefaultDir))
				]
		.def("Action",			&CCar::Action)
//		.def("SetParam",		(void (CCar::*)(int,Fvector2)) &CCar::SetParam)
		.def("SetParam",		(void (CCar::*)(int,Fvector)) &CCar::SetParam)
		.def("CanHit",			&CCar::WpnCanHit)
		.def("FireDirDiff",		&CCar::FireDirDiff)
		.def("IsObjectVisible",	&CCar::isObjectVisible)
		.def("HasWeapon",		&CCar::HasWeapon)
		.def("weapon_mode_active", &CCar::IsWeaponMode)
		// COP_ENGINE_PATCH: COP-ENG-206 - no ammunition mutation exposed to scripts.
		.def("weapon_inventory_ammo", &CCar::WeaponInventoryAmmo)
		// COP_ENGINE_PATCH: COP-ENG-205 - read-only operator context for native QA/scripts.
		.def("weapon_external_view_active", &CCar::IsWeaponExternalView)
		// COP_ENGINE_PATCH: COP-ENG-289 - query the holder's actual camera.
		.def("is_first_person_camera", &CCar::HUDView)
		.def("CurrentVel",		&CCar::CurrentVel)
		// COP_ENGINE_PATCH: COP-ENG-240 - explicit, validated car-only transaction.
		.def("travel_route_begin", &CCar::TravelRouteBegin)
		.def("travel_route_step", &CCar::TravelRouteStep)
		.def("travel_route_cancel", &CCar::TravelRouteCancel)
		.def("travel_probe", &CCar::TravelProbe)
		.def("travel_move", &CCar::TravelMove)
        // COP_ENGINE_PATCH: COP-ENG-295 - token-scoped input and read-only navigation queries.
        .def("autodrive_begin", &CCar::AutodriveBegin)
        .def("autodrive_input", &CCar::AutodriveInput)
        .def("autodrive_stop", &CCar::AutodriveStop)
        .def("autodrive_geometry", &CCar::AutodriveGeometry)
        .def("autodrive_probe", &CCar::AutodriveProbe)
        .def("autodrive_escape_probe", &CCar::AutodriveEscapeProbe)
        .def("autodrive_drive_probe", &CCar::AutodriveDriveProbe)
        .property("headlights_on", &CCar::HeadlightsOn)
		// COP_ENGINE_PATCH: COP-ENG-197 - native door interaction for scripts/QA.
		.def("switch_door", &CCar::DoorUse)
		.def("door_state", &CCar::DoorState) // COP_ENGINE_PATCH: COP-ENG-297
		.def("prepare_autodrive_doors", &CCar::PrepareAutodriveDoors)
		.def("toggle_parked_panel", &CCar::ToggleParkedPanel)
		// COP_ENGINE_PATCH: COP-ENG-094 - GPS reads ignition without polling physics or inventory.
		.def_readonly("engine_running", &CCar::b_engine_on)
		.def("service_enabled", &CCar::UsesServiceProfile)
		.def("coop_is_passenger", &CCar::CoopIsPassengerMe) // COOP: fix1 (B3) - the start tip of the service addon must not appear for a passenger
		.def("service_hood_ready", &CCar::ServiceHoodReady)
		.def("service_has_module", &CCar::ServiceHasModule)
		.def("service_condition", &CCar::ServiceCondition)
		.def("coop_service_mirror", &CCar::CoopServiceMirror) // COOP: svc1 (S1) - the host's state of the car for the service window of a client
		.def("coop_service_apply_for", &CCar::CoopServiceApplyFor) // COOP: svc2 (S1 step 2) - the host does the repair of a client
		.def("coop_service_fuel_for", &coop_service_fuel_for) // COOP: fuel1 - the host does the fuel transfer of a client
		.def("service_camera_target", &CCar::ServiceCameraTarget)
		.def("service_apply", &CCar::ServiceApply)
		.def("service_apply_travel_wear", &CCar::ServiceApplyTravelWear)
		.def("service_transfer_fuel", &CCar::ServiceTransferFuel)
		.def("GetfHealth",		&CCar::GetfHealth)
		.def("SetfHealth",		&CCar::SetfHealth)
		.def("SetExplodeTime",	&CCar::SetExplodeTime)
		.def("ExplodeTime",		&CCar::ExplodeTime)
		.def("CarExplode",		&CCar::CarExplode)
			
		// FX: [AIW]
		.def("add_fuel",			&CCar::AddFuel)
		// COP_ENGINE_PATCH: COP-ENG-061 - safe, profile-gated canister API.
		.def("fuel_system_enabled",	&CCar::FuelSystemEnabled)
		.def("fuel_refuel_distance",	&CCar::FuelRefuelDistance)
		.def("can_refuel_canister",	&CCar::CanRefuelCanister)
		.def("try_refuel_canister",	&CCar::TryRefuelCanister)
		.def_readwrite("fuel",		&CCar::m_fuel)
		.def_readwrite("fuel_tank",	&CCar::m_fuel_tank)

		.def(constructor<>())
	];
}
