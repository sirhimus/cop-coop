#pragma once
#include "game_cl_mp.h"
#include "VoiceChat.h"

class CUIGameFMP;

class game_cl_freemp :public game_cl_mp
{
private:
	typedef game_cl_mp inherited;
	CUIGameFMP* m_game_ui;
	CVoiceChat* m_pVoiceChat = nullptr;
	bool m_coop_weather_received = false; // COOP: the first weather message after joining is applied at once

public:
	game_cl_freemp();
	virtual	~game_cl_freemp();


	virtual CUIGameCustom* createGameUI();
	virtual void SetGameUI(CUIGameCustom*);

	virtual	void net_import_state(NET_Packet& P);
	virtual	void net_import_update(NET_Packet& P);

	virtual void shedule_Update(u32 dt);
	virtual void TranslateGameMessage(u32 msg, NET_Packet& P);

	virtual	bool OnKeyboardPress(int key);
	virtual void OnConnected();

	virtual bool OnKeyboardRelease(int key) override;

	virtual LPCSTR GetGameScore(string32& score_dest);
	virtual void OnRender() override;
	virtual void OnVoiceMessage(NET_Packet* P) override;
	// COOP: on the host the clock is the A-Life clock (as game_cl_Single); remote clients keep the clock received from the host
	virtual ALife::_TIME_ID GetStartGameTime() override;
	virtual ALife::_TIME_ID GetGameTime() override;
	virtual float GetGameTimeFactor() override;
	virtual void SetGameTimeFactor(const float fTimeFactor) override;
	virtual ALife::_TIME_ID GetEnvironmentGameTime() override;
	virtual float GetEnvironmentGameTimeFactor() override;
	virtual void SetEnvironmentGameTimeFactor(const float fTimeFactor) override;
};

bool IsGameTypeSingleCompatible();