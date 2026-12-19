////////////////////////////////////////////////////////////////////////////
//	Module 		: trade_parameters.h
//	Created 	: 13.01.2006
//  Modified 	: 13.01.2006
//	Author		: Dmitriy Iassenev
//	Description : trade parameters class
////////////////////////////////////////////////////////////////////////////

#pragma once

#include "trade_action_parameters.h"

class CTradeParameters {
public:
	struct _buy_parameters		{};
	typedef _buy_parameters*	action_buy;

public:
	struct _sell_parameters		{};
	typedef _sell_parameters*	action_sell;

public:
	struct _show_parameters		{};
	typedef _show_parameters*	action_show;

public:
	float                       buy_item_condition_factor = 0.7f; // COOP: talk12 -- it was never initialised (garbage on a client proxy); 0.7 = the default of trade_manager.script
	// COOP: talk12 -- the host remembers WHERE the tables of this NPC come from (ltx path relative to $game_config$ + section) and its discounts;
	// a client proxy runs no xr_logic, so it rebuilds the very same tables from this (level.coop_trade_apply). Empty = the default tables.
	shared_str                  coop_buy_file, coop_buy_section, coop_sell_file, coop_sell_section;
	float                       coop_buy_discount = 1.f, coop_sell_discount = 1.f;

private:
	static CTradeParameters		*m_instance;

private:
	CTradeActionParameters		m_buy;
	CTradeActionParameters		m_sell;
	CTradeBoolParameters		m_show;

private:
	IC	const CTradeActionParameters	&action			(action_buy) const;
	IC	const CTradeActionParameters	&action			(action_sell) const;
	IC	const CTradeBoolParameters		&action			(action_show) const;
	IC	CTradeActionParameters			&action			(action_buy);
	IC	CTradeActionParameters			&action			(action_sell);
	IC	CTradeBoolParameters			&action			(action_show);

public:
	IC									CTradeParameters(const shared_str &section = "trade");
	IC	void							clear			();

public:
	IC	static CTradeParameters			&instance		();
	IC	static void						clean			();

public:
	template <typename _action_type>
	IC	bool							enabled			(_action_type type, const shared_str &section) const;

	template <typename _action_type>
	IC	const CTradeFactors				&factors		(_action_type type, const shared_str &section) const;

	template <typename _action_type>
	IC	void							process			(_action_type type, CInifile &ini_file, const shared_str &section);
		void							process			(action_show, CInifile &ini_file, const shared_str &section);

	template <typename _action_type>
	IC	void							default_factors	(_action_type type, const CTradeFactors &trade_factors);
};

IC	CTradeParameters	&default_trade_parameters		();

#include "trade_parameters_inline.h"