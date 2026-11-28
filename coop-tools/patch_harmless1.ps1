# patch_harmless1.ps1 -- ENGINE source patch (label harmless1): (1) takes back the pause experiment pausetest1 (the pause of the host stops its whole network, so the journey window cannot use it);
# (2) adds level.coop_set_harmless(actor_id, bool): the HOST can stop an actor (any player, itself too) from losing health while the journey window of the group beacon journey is open.
# Why it works: CEntityCondition::CanBeHarmed() = OnServer() && m_bCanBeHarmed, so health is lost only on the host, and the host's copy of the actor is the one that counts.
# A respawn makes a fresh actor object, the flag starts as "can be harmed" again. Files: GamePersistent.cpp (restore only), level_script.cpp.
# ASCII only, CRLF kept, every anchor must match exactly once, backups .bak_harmless1 next to the files (taken after the restore).
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$gp = 'B:\dev\cop-engine\engine\src\xrGame\GamePersistent.cpp'
$ls = 'B:\dev\cop-engine\engine\src\xrGame\level_script.cpp'
function Count-Of($text, $needle) { return ([regex]::Matches($text, [regex]::Escape($needle))).Count }
try {
    foreach ($f in @($gp, $ls)) { if (-not (Test-Path $f)) { throw "missing file: $f" } }
    $a = $enc.GetString([System.IO.File]::ReadAllBytes($gp))
    $b = $enc.GetString([System.IO.File]::ReadAllBytes($ls))
    if ($b.Contains('coop_set_harmless')) { Write-Host "[ALREADY] harmless1 is in level_script.cpp, nothing to do" -ForegroundColor Yellow; return }

    # 1. take back pausetest1: restore both files from the backups of that patch
    $restoreGp = $a.Contains('g_coop_pause_allowed')
    $restoreLs = $b.Contains('g_coop_pause_allowed')
    if ($restoreGp) {
        $bak = $gp + '.bak_pausetest1'
        if (-not (Test-Path $bak)) { throw "missing backup: $bak" }
        $a = $enc.GetString([System.IO.File]::ReadAllBytes($bak))
        if ($a.Contains('g_coop_pause_allowed')) { throw "the backup of GamePersistent.cpp is not the clean file" }
    }
    if ($restoreLs) {
        $bak = $ls + '.bak_pausetest1'
        if (-not (Test-Path $bak)) { throw "missing backup: $bak" }
        $b = $enc.GetString([System.IO.File]::ReadAllBytes($bak))
        if ($b.Contains('g_coop_pause_allowed')) { throw "the backup of level_script.cpp is not the clean file" }
    }

    # 2. level_script.cpp: the function, then its registration
    $old2 = "// COOP: host. Called when a client's message arrives (game_sv_freemp.cpp)`r`n"
    $fn = @(
        "// COOP: host only. Stops an actor (any player, the host too) from losing health (hits, bleeding, radiation, ...) while the journey window of the group beacon journey is open.",
        "// CEntityCondition::CanBeHarmed() is OnServer() && flag, so only the host's copy of the actor counts. A respawn makes a fresh actor, its flag starts as 'can be harmed'.",
        "static void coop_set_harmless(int id, bool on)",
        "{",
        "`tif (IsGameTypeSingle() || !OnServer() || id < 0 || id > 65535)",
        "`t`treturn;",
        "`tif (CActor* coop_a = smart_cast<CActor*>(Level().Objects.net_Find(static_cast<u16>(id))))",
        "`t`tcoop_a->conditions().SetCanBeHarmedState(!on);",
        "}",
        ""
    ) -join "`r`n"
    $new2 = $fn + "`r`n" + $old2
    $old3 = "`t`tdef(`"coop_send_host`",`t`t`t`t`tcoop_send_host), // COOP`r`n"
    $new3 = $old3 + "`t`tdef(`"coop_set_harmless`",`t`t`t`t`tcoop_set_harmless), // COOP`r`n"
    $n2 = Count-Of $b $old2
    $n3 = Count-Of $b $old3
    if ($n2 -ne 1) { throw "level_script.cpp function anchor matches: $n2 (need exactly 1)" }
    if ($n3 -ne 1) { throw "level_script.cpp def anchor matches: $n3 (need exactly 1)" }
    $b2 = $b.Replace($old2, $new2).Replace($old3, $new3)

    Copy-Item $gp ($gp + '.bak_harmless1') -Force
    Copy-Item $ls ($ls + '.bak_harmless1') -Force
    [System.IO.File]::WriteAllBytes($gp, $enc.GetBytes($a))
    [System.IO.File]::WriteAllBytes($ls, $enc.GetBytes($b2))
    Write-Host "OK: harmless1 applied (pausetest1 taken back; backups *.bak_harmless1). Now rebuild the engine." -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
