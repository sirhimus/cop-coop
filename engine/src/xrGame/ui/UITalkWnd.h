#pragma once

#include "../../xrUI/Widgets/UIDialogWnd.h"
#include "../../xrUI/Widgets/UIStatic.h"
#include "../../xrUI/Widgets/UIButton.h"
#include "../../xrUI/Widgets/UIEditBox.h"
//#include "UIListWnd.h"
#include "../../xrUI/Widgets/UIFrameWindow.h"


#include "../PhraseDialogDefs.h"

class CActor;
class CInventoryOwner;
class CPhraseDialogManager;
class CUITalkDialogWnd;
//class CUITradeWnd;
///////////////////////////////////////
//
///////////////////////////////////////

class CUITalkWnd: public CUIDialogWnd
{
private:
	typedef CUIDialogWnd inherited;
	ref_sound			m_sound;
	void				PlaySnd					(LPCSTR text);
	void				StopSnd					();

public:
						CUITalkWnd();
	virtual				~CUITalkWnd();

	IC		bool		playing_sound			()		 { return !!m_sound._feedback(); }
	IC	CInventoryOwner*OthersInvOwner			() const { return m_pOthersInvOwner;	 };

			void		InitTalkWnd				();

	virtual bool		StopAnyMove				(){return true;}
	virtual void		SendMessage				(CUIWindow* pWnd, s16 msg, void* pData = NULL);

	virtual void		Draw					();
	virtual void		Update					();
		
	virtual void		Show					(bool status);
	
	void				Stop					();					//deffered
	void				StopTalk				();

	void				UpdateQuestions			();
	void				NeedUpdateQuestions		();
	//инициализации начального диалога собеседника
	void				InitOthersStartDialog	();
	virtual bool		OnKeyboardAction				(int dik, EUIMessages keyboard_action);
	void				SwitchToTrade			();
	void				SwitchToUpgrade			();
	void				AddIconedMessage		(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name);

	virtual CUIWindow* ui_cast_window() { return this; }

protected:
	//диалог
	void				InitTalkDialog			();
	void				AskQuestion				();

	void				SayPhrase				(const shared_str& phrase_id);

	// Функции добавления строк в листы вопросов и ответов
public:
	void				AddQuestion				(const shared_str& text, const shared_str& id, int number, SPhraseInfo phInfo);
	void				AddAnswer				(const shared_str& text, LPCSTR SpeakerName);
	bool				b_disable_break;
	// COOP: talk2 -- the mirror of the talk window of the host on a client: the same window, no choices, the lines come from Lua (coop_talk_line)
	bool				m_coop_mirror;
	u16					m_coop_host_id;
	bool				m_coop_remote;	// COOP: talk4 -- the mirror window of a CLIENT that talks to an ordinary NPC: the choices are live, the logic runs on the host
	bool				m_coop_wait;	// COOP: talk4 -- a click has been sent, the host has not answered yet
	u32					m_coop_wait_t;
	void				CoopRemoteLine			(bool i_am, LPCSTR raw_text);	// COOP: talk4
	void				CoopRemoteClearQuestions();
	void				CoopRemoteAddQuestion	(LPCSTR raw_text, LPCSTR id, int number, LPCSTR icon, bool icon_ltx, bool finalizer);
	void				CoopRemoteQuestionsDone	();
	void				CoopRemoteAsk			();
	void				CoopMirrorLine			(LPCSTR speaker, LPCSTR text, bool i_am);
	void				CoopMirrorIconed		(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name); // COOP: talk3
	float				CoopFovScale			(); // COOP: talk3 (0 = no scaling)
	CUITalkDialogWnd*	UITalkDialogWnd;
protected:

	CActor*				m_pActor;
	CInventoryOwner*	m_pOurInvOwner;
	CInventoryOwner*	m_pOthersInvOwner;
	
	CPhraseDialogManager* m_pOurDialogManager;
	CPhraseDialogManager* m_pOthersDialogManager;

	bool				m_bNeedToUpdateQuestions;

	//текущий диалог, если NULL, то переходим в режим выбора темы
	DIALOG_SHARED_PTR	m_pCurrentDialog;
	bool				TopicMode				();
	void				ToTopicMode				();

private:
	Fvector4 m_TalkDof = {};
	float m_talkFovScale;
};