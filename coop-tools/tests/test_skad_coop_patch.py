import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
COOP_TALK = ROOT / "scripts" / "coop_talk.script"
COOP_NET = ROOT / "scripts" / "coop_net.script"
APPLY_PATCH = ROOT / "apply_coop_patch.ps1"

EXPECTED_STORY_PROFILES = {
    "pf_guide",
    "pf_bunker_guard_01",
    "pf_skad_skull",
    "pf_skad_starokon",
    "pf_skad_kotov",
    "pf_skad_kurenkov",
    "pf_skad_papazoglo",
    "pf_skad_medvedev",
    "pf_skad_ryleev",
    "pf_skad_vakutagin",
    "pf_skad_gunko",
    "pf_skad_sokolov",
    "pf_skad_kabanov",
    "pf_skad_field_gunko",
    "pf_skad_field_ryleev",
    "pf_skad_aboba",
    "pf_skad_biba",
    "pf_skad_boba",
    "pf_skad_zulus",
    "pf_skad_zulus_field",
    "pf_skad_zulus_home",
    "pf_skad_past_kurenkov",
    "pf_skad_past_private",
    "pf_skad_walk_sergeant",
    "pf_skad_walk_wolf",
    "pf_skad_walk_petruha",
    "pf_skad_under_medvedev",
    "pf_skad_under_papazoglo",
}

EXPECTED_MARKERS = [
    "-- COOP: skad2 orders_resident",
    "-- COOP: skad2 patrol_obj",
    "-- COOP: skad2 patrol_sync",
    "-- COOP: skad2 romka_sync",
    "-- COOP: skad2 tower_pick",
    "-- COOP: skad2 tower_ambush",
    "-- COOP: skad2 tower_reward",
    "-- COOP: skad2 walk_pay",
    "-- COOP: skad2 front_stand",
    "-- COOP: skad2 indoor_torch",
    "-- COOP: skad2 prepare_all",
    "-- COOP: skad2 near_all",
    "-- COOP: skad2 keep_near_all",
    "-- COOP: skad2 bandits_needed",
    "-- COOP: skad2 check_leave_all",
    "-- COOP: skad2 lz_nm_server_object",
    "-- COOP: skad2 orders_novikov_host",
]

EXPECTED_SKAD3_MARKERS = [
    "-- COOP: skad3 wh_unlock",
    "-- COOP: skad3 wh_curtain",
    "-- COOP: skad3 wh_skip",
    "-- COOP: skad3 wh_tp",
    "-- COOP: skad3 wh_play",
    "-- COOP: skad3 wh_shade",
    "-- COOP: skad3 wh_sub",
    "-- COOP: skad3 wh_echo",
    "-- COOP: skad3 wh_blast",
    "-- COOP: skad3 wh_rcpt",
    "-- COOP: skad3 form_fade",
    "-- COOP: skad3 form_tp",
    "-- COOP: skad3 under_tp",
    "-- COOP: skad3 front_fade",
    "-- COOP: skad3 front_tp",
    "-- COOP: skad3 march_fade",
    "-- COOP: skad3 march_tp",
    "-- COOP: skad3 rescue_fade",
    "-- COOP: skad3 rescue_tp",
    "-- COOP: skad3 friend_fade",
    "-- COOP: skad3 friend_tp",
    "-- COOP: skad3 past_fade",
    "-- COOP: skad3 past_tp",
    "-- COOP: skad3 walk_fade",
    "-- COOP: skad3 walk_tp",
]


def test_coop_talk_story_profiles_include_skad_cast_only():
    text = COOP_TALK.read_text(encoding="utf-8")
    m = re.search(r"local STORY_PROFILES\s*=\s*\{(.*?)\}", text, re.S)
    assert m, "STORY_PROFILES table not found in coop_talk.script"
    body = m.group(1)
    found = set(re.findall(r"\b(pf_[a-z0-9_]+)\s*=\s*true", body))
    assert found == EXPECTED_STORY_PROFILES, f"Missing: {EXPECTED_STORY_PROFILES - found}, Extra: {found - EXPECTED_STORY_PROFILES}"
    assert "pf_skad_boroda" not in found
    assert "pf_skad_noah" not in found


def test_apply_coop_patch_contains_skad2_markers():
    text = APPLY_PATCH.read_text(encoding="utf-8")
    missing = [marker for marker in EXPECTED_MARKERS if marker not in text]
    assert not missing, f"Missing skad2 markers: {missing}"


def test_coop_talk_exposes_is_remote_actor():
    text = COOP_TALK.read_text(encoding="utf-8")
    assert "function is_remote_actor()" in text, "is_remote_actor() missing in coop_talk.script"
    assert "local saved_rt_client = rt_active_client" in text, "rt_active_client not saved in as_player"
    assert "rt_active_client = saved_rt_client" in text, "rt_active_client not restored in as_player"


def test_coop_net_exposes_skad_phase2a_helpers_and_handlers():
    text = COOP_NET.read_text(encoding="utf-8")
    for token in (
        "function skad_tp_all(",
        "function skad_fade(",
        "function skad_wh(",
        'register("skadtp",',
        'register("skadfade",',
        'register("skadwh",',
    ):
        assert token in text, f"Missing {token} in coop_net.script"


def test_apply_coop_patch_contains_skad3_markers():
    text = APPLY_PATCH.read_text(encoding="utf-8")
    missing = [marker for marker in EXPECTED_SKAD3_MARKERS if marker not in text]
    assert not missing, f"Missing skad3 markers: {missing}"


def test_skad3_polish_guards():
    net = COOP_NET.read_text(encoding="utf-8")
    assert "if not (nx and ny and nz) then return end" in net
    assert "if wh.locked then return end" in net
    assert "if wh.skip_guard == nil then" in net
    patch = APPLY_PATCH.read_text(encoding="utf-8")
    assert "rt.sub_hidden=false" in patch
    assert "if not rt.sub_hidden then" in patch
    skip_idx = patch.index('-- COOP: skad3 wh_skip')
    jump_idx = patch.index('level.change_game_time(0,15,0)', skip_idx - 200)
    assert skip_idx < jump_idx


EXPECTED_SKAD4_MARKERS = [
    "-- COOP: skad4 comms_vstop",
    "-- COOP: skad4 comms_voice",
    "-- COOP: skad4 comms_n",
    "-- COOP: skad4 score_clear",
    "-- COOP: skad4 score_enter",
    "-- COOP: skad4 score_gain",
    "-- COOP: skad4 room_blow",
    "-- COOP: skad4 room_door_tip",
    "-- COOP: skad4 room_client_use",
    "-- COOP: skad4 radio_req",
    "-- COOP: skad4 radio_client_idle",
    "-- COOP: skad4 radio_client_use",
    "-- COOP: skad4 kit_pay_reward",
    "-- COOP: skad4 kit_camp_reward",
    "-- COOP: skad4 sweep_finish_reward",
    "-- COOP: skad4 sweep_claim_cash",
    "-- COOP: skad4 sweep_claim_item",
    "-- COOP: skad4 romka_reward",
    "-- COOP: skad4 tower_reward",
    "-- COOP: skad4 walk_reward",
    "-- COOP: skad4 orders_medusa",
    "-- COOP: skad4 finders_reward",
    "-- COOP: skad4 patrol_reward",
]


def test_coop_net_exposes_skad_phase2b_helpers_and_handlers():
    text = COOP_NET.read_text(encoding="utf-8")
    for token in (
        "function skad_fx(",
        "function skad_room(",
        "function skad_radio(",
        "function skad_reward_money(",
        "function skad_reward_item(",
        "function skad_reward_ammo(",
        'register("skadfx",',
        'register("skadroom",',
        'register("skadradio",',
        'register_client("skadroom_use",',
        'register_client("skadradio_use",',
        'register_client("skadradio_req",',
    ):
        assert token in text, f"Missing {token} in coop_net.script"


def test_apply_coop_patch_contains_skad4_markers():
    text = APPLY_PATCH.read_text(encoding="utf-8")
    missing = [marker for marker in EXPECTED_SKAD4_MARKERS if marker not in text]
    assert not missing, f"Missing skad4 markers: {missing}"


def test_skad4_review_fixes():
    net = COOP_NET.read_text(encoding="utf-8")
    assert 'distance_to(obj:position()) > 8' in net
    assert net.count('distance_to(obj:position()) > 8') >= 2
    assert 'ini:line_exist(section, "box_size")' in net
    assert 'if not pl:alive() then return end' in net
    patch = APPLY_PATCH.read_text(encoding="utf-8")
    for token in (
        "-- COOP: skad4 radio_local_binders",
        "-- COOP: skad4 radio_bcast_track",
        "-- COOP: skad4 radio_bcast_silence",
        "-- COOP: skad4 radio_bcast_off",
        "-- COOP: skad4 room_client_update",
        'b.phase = "off"',
        'b.phase = "track"',
        'b.phase = "silence"',
        "coop_net.skad_room_state",
        "moving=binder",
    ):
        assert token in patch, f"Missing {token} in apply_coop_patch.ps1"
