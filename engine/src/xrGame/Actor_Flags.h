#pragma once

enum
{
	AF_GODMODE					= (1 << 0),
	AF_NO_CLIP					= (1 << 1),
	AF_UNLIMITEDAMMO			= (1 << 3),
	AF_RUN_BACKWARD				= (1 << 4),
	AF_AUTOPICKUP				= (1 << 5),
	AF_DYNAMIC_MUSIC			= (1 << 7),
	AF_DISABLE_CONDITION_TEST	= (1 << 8),
	AF_IMPORTANT_SAVE			= (1 << 9),
	AF_CROUCH_TOGGLE			= (1 << 10),
	AF_RIGHT_SHOULDER			= (1 << 11),
	AF_DISPLAY_VOICE_ICON		= (1 << 12),
	AF_INFINITEFIRE				= (1 << 13),
	AF_INFINITEDURABILITY		= (1 << 14),
	AF_HIT_SLOWMO				= (1 << 15),
	AF_COOP_NAMETAGS			= (1 << 16), // COOP: nicktags1 (console: coop_nametags)
	AF_COOP_CAR_FOV				= (1 << 17), // COOP: seats6 (console: coop_car_fov) - the field of view is locked at 60 degrees in a vehicle
};

extern Flags32	psActorFlags;
extern BOOL		GodMode	();	
