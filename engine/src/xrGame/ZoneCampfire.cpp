#include "StdAfx.h"
#include "ZoneCampfire.h"
#include "../xrParticles/stdafx.h"
#include "../xrParticles/ParticlesObject.h"
#include "GamePersistent.h"
#include "../xrEngine/LightAnimLibrary.h"
/*
CZoneCampfire* g_zone = nullptr;
void turn_zone()
{
	if(!g_zone) return;
	if(g_zone->is_on())
		g_zone->turn_off_script();
	else
		g_zone->turn_on_script();
}
*/
CZoneCampfire::CZoneCampfire()
:m_pDisabledParticles(nullptr),m_pEnablingParticles(nullptr),m_turned_on(true),m_turn_time(0)
{
//.	g_zone = this;
}

CZoneCampfire::~CZoneCampfire()
{
	Particles::Details::Destroy	(m_pDisabledParticles);
	Particles::Details::Destroy	(m_pEnablingParticles);
	m_disabled_sound.destroy	();
}

void CZoneCampfire::Load(LPCSTR section)
{
	inherited::Load(section);
}

void CZoneCampfire::GoEnabledState()
{
	inherited::GoEnabledState();
	
	if(m_pDisabledParticles)
	{
		m_pDisabledParticles->Stop	(FALSE);
		Particles::Details::Destroy	(m_pDisabledParticles);
	}

	m_disabled_sound.stop		();
	m_disabled_sound.destroy	();

	LPCSTR str						= pSettings->r_string(cNameSect(),"enabling_particles");
	m_pEnablingParticles			= Particles::Details::Create(str,FALSE);
	m_pEnablingParticles->UpdateParent(XFORM(),zero_vel);
	m_pEnablingParticles->Play		(false);
}

void CZoneCampfire::GoDisabledState()
{
	inherited::GoDisabledState		();

	R_ASSERT						(nullptr==m_pDisabledParticles);
	LPCSTR str						= pSettings->r_string(cNameSect(),"disabled_particles");
	m_pDisabledParticles			= Particles::Details::Create(str,FALSE);
	m_pDisabledParticles->UpdateParent	(XFORM(),zero_vel);
	m_pDisabledParticles->Play			(false);
	
	
	str = pSettings->r_string		(cNameSect(),"disabled_sound");
	m_disabled_sound.create			(str, st_Effect,sg_SourceType);
	m_disabled_sound.play_at_pos	(0, Position(), true);
}

#define OVL_TIME 3000
// COOP: fire1 -- a client learns about the host's fire from GE_ZONE_STATE_CHANGE, which lit and doused it at once
bool CZoneCampfire::coop_client_fire() const
{
	return !OnServer() && 0 == strncmp(cNameSect().c_str(), "pf_hf", 5);
}

// the particles and sounds of GoEnabledState / GoDisabledState without sending the event again
void CZoneCampfire::coop_effects(bool on)
{
	if (on)
	{
		if (m_pDisabledParticles)
		{
			m_pDisabledParticles->Stop(FALSE);
			Particles::Details::Destroy(m_pDisabledParticles);
		}
		m_disabled_sound.stop();
		m_disabled_sound.destroy();
		if (m_pEnablingParticles)
		{
			m_pEnablingParticles->Stop(FALSE);
			Particles::Details::Destroy(m_pEnablingParticles);
		}
		m_pEnablingParticles = Particles::Details::Create(pSettings->r_string(cNameSect(), "enabling_particles"), FALSE);
		m_pEnablingParticles->UpdateParent(XFORM(), zero_vel);
		m_pEnablingParticles->Play(false);
	}
	else if (!m_pDisabledParticles)
	{
		m_pDisabledParticles = Particles::Details::Create(pSettings->r_string(cNameSect(), "disabled_particles"), FALSE);
		m_pDisabledParticles->UpdateParent(XFORM(), zero_vel);
		m_pDisabledParticles->Play(false);
		m_disabled_sound.create(pSettings->r_string(cNameSect(), "disabled_sound"), st_Effect, sg_SourceType);
		m_disabled_sound.play_at_pos(0, Position(), true);
	}
}

BOOL CZoneCampfire::net_Spawn(CSE_Abstract* DC)
{
	if (!inherited::net_Spawn(DC))
		return FALSE;
	if (coop_client_fire()) // dark until the host says it burns
	{
		m_turned_on = false;
		m_turn_time = 0;
		inherited::StopIdleParticles(true);
	}
	return TRUE;
}

void CZoneCampfire::OnStateSwitch(EZoneState new_state)
{
	if (coop_client_fire())
	{
		const bool on = new_state != eZoneStateDisabled;
		if (on != m_turned_on && psDeviceFlags.test(rsR2 | rsR4))
		{
			m_turn_time = Device.dwTimeGlobal + OVL_TIME;
			m_turned_on = on;
			coop_effects(on);
		}
	}
	inherited::OnStateSwitch(new_state);
}

void CZoneCampfire::turn_on_script()
{
	if( psDeviceFlags.test(rsR2|rsR4) )
	{
		m_turn_time				= Device.dwTimeGlobal+OVL_TIME;
		m_turned_on				= true;
		if (coop_client_fire()) // COOP: fire2 -- a client must not send the state to the server: it doused the host's fire at once
			coop_effects		(true);
		else
			GoEnabledState		();
	}
}

void CZoneCampfire::turn_off_script()
{
	if( psDeviceFlags.test(rsR2|rsR4) )
	{
		m_turn_time				= Device.dwTimeGlobal+OVL_TIME;
		m_turned_on				= false;
		if (coop_client_fire()) // COOP: fire2
			coop_effects		(false);
		else
			GoDisabledState		();
	}
}

bool CZoneCampfire::is_on()
{
	return m_turned_on;
}

void CZoneCampfire::shedule_Update(u32	dt)
{
	if (!IsEnabled() && m_turn_time)
	{
		UpdateWorkload	(dt);
	}

	if(m_pIdleParticles)
	{
		Fvector vel;
		vel.mul(GamePersistent().Environment().wind_blast_direction,GamePersistent().Environment().wind_strength_factor);
		m_pIdleParticles->UpdateParent(XFORM(),vel);
	}
	inherited::shedule_Update(dt);
}


void CZoneCampfire::PlayIdleParticles(bool bIdleLight)
{
	if(m_turn_time==0 || m_turn_time-Device.dwTimeGlobal<(OVL_TIME-2000))
	{
		inherited::PlayIdleParticles(bIdleLight);
		if(m_pEnablingParticles)
		{
			m_pEnablingParticles->Stop	(FALSE);
			Particles::Details::Destroy	(m_pEnablingParticles);
		}
	}
}

void CZoneCampfire::StopIdleParticles(bool bIdleLight)
{
	if(m_turn_time==0 || m_turn_time-Device.dwTimeGlobal<(OVL_TIME-500))
		inherited::StopIdleParticles(bIdleLight);
}

BOOL CZoneCampfire::AlwaysTheCrow()
{
	if(m_turn_time)
		return TRUE;
	else
		return inherited::AlwaysTheCrow();
}

void CZoneCampfire::UpdateWorkload(u32 dt)
{
	inherited::UpdateWorkload(dt);
	if(m_turn_time>Device.dwTimeGlobal)
	{
		float k = float(m_turn_time-Device.dwTimeGlobal)/float(OVL_TIME);

		if(m_turned_on)
		{
			k = 1.0f-k;
			PlayIdleParticles	(true);
			StartIdleLight		();
		}else
		{
			StopIdleParticles	(false);
		}

		if(m_pIdleLight && m_pIdleLight->get_active())
		{
			VERIFY(m_pIdleLAnim);
			int frame = 0;
			u32 clr		= m_pIdleLAnim->CalculateBGR(Device.fTimeGlobal,frame);
			Fcolor		fclr;
			fclr.set	(	((float)color_get_B(clr)/255.f)*k,
							((float)color_get_G(clr)/255.f)*k,
							((float)color_get_R(clr)/255.f)*k,
							1.f);
			
			float range = m_fIdleLightRange + 0.25f*::Random.randF(-1.f,1.f);
			range	*= k;

			m_pIdleLight->set_range	(range);
			m_pIdleLight->set_color	(fclr);
		}


	}else
	if(m_turn_time)
	{
		m_turn_time = 0;
		if(m_turned_on)
		{
			PlayIdleParticles(true);
		}else
		{
			StopIdleParticles(true);
		}
	}
}