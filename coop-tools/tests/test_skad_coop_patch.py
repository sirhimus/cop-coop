import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
COOP_TALK = ROOT / "scripts" / "coop_talk.script"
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
