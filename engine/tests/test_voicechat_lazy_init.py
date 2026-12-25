from pathlib import Path

VOICECHAT_CPP = Path(__file__).resolve().parent.parent / "src" / "xrGame" / "VoiceChat.cpp"


def test_voicechat_ctor_does_not_open_capture_eagerly():
    text = VOICECHAT_CPP.read_text(encoding="utf-8", errors="ignore")
    ctor = text.split("CVoiceChat::~CVoiceChat()", 1)[0]
    assert "CreateRecorder();" not in ctor
    assert "new CVoiceSender()" in ctor


def test_voicechat_recorder_methods_are_lazy_and_null_safe():
    text = VOICECHAT_CPP.read_text(encoding="utf-8", errors="ignore")
    assert "if (!m_pRecorder && !CreateRecorder())" in text
    assert "if (m_pRecorder)" in text
    assert "return m_pRecorder && m_pRecorder->IsStarted();" in text
