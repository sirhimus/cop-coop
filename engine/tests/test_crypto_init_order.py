from pathlib import Path

XRGAME = Path(__file__).resolve().parent.parent / "src" / "xrGame"


def test_game_cl_base_calls_xr_crypto_init_before_cd_manager():
    text = (XRGAME / "game_cl_base.cpp").read_text(encoding="utf-8", errors="ignore")
    assert "crypto::xr_crypto_init();" in text
    ctor = text.split("game_cl_GameState::~game_cl_GameState()", 1)[0]
    assert "crypto::xr_crypto_init();" in ctor


def test_configs_dumper_has_no_dead_warmup_sign():
    text = (XRGAME / "configs_dumper.cpp").read_text(encoding="utf-8", errors="ignore")
    assert "sign_random_init" not in text
