# patch_timejump1.ps1 -- ENGINE source patch (label timejump1): level.change_game_time works in a coop session (on the host).
# Why: in coop Level().Server->game is game_sv_freemp, not game_sv_Single, so the solo code of change_game_time did nothing and the beacon journey did not move the clock.
# What: one block before the solo code: in coop the host moves the A-Life clock (the coop world clock, exported to all clients with every update) and the environment time.
# File: B:\dev\cop-engine\engine\src\xrGame\level_script.cpp. ASCII only, CRLF kept, exactly one anchor match required, backup .bak_timejump1 next to the file.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$src = 'B:\dev\cop-engine\engine\src\xrGame\level_script.cpp'
try {
    if (-not (Test-Path $src)) { throw "missing file: $src" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($src))
    if ($s.Contains('COOP: time jump')) { Write-Host "[ALREADY] timejump1 is in the file, nothing to do" -ForegroundColor Yellow; return }
    $old = "`tgame_sv_Single`t*tpGame = smart_cast<game_sv_Single *>(Level().Server->game);`r`n"
    $count = ([regex]::Matches($s, [regex]::Escape($old))).Count
    if ($count -ne 1) { throw "anchor matches: $count (need exactly 1)" }
    $block = @(
        "`t// COOP: time jump. In a coop session Level().Server->game is not game_sv_Single, so the solo code below did nothing and",
        "`t// level.change_game_time (the beacon journey) did not move the clock. The coop world clock is the A-Life clock (game_sv_freemp::GetGameTime),",
        "`t// the server exports it to the clients with every update. Only the host has A-Life; a client has no Level().Server and must not touch it.",
        "`tif (!IsGameTypeSingle())",
        "`t{",
        "`t`tif (OnServer() && Level().Server && ai().get_alife() && ai().alife().initialized())",
        "`t`t{",
        "`t`t`tu32 coop_value = days*86400+hours*3600+mins*60;",
        "`t`t`tg_pGamePersistent->Environment().ChangeGameTime(static_cast<float>(coop_value));",
        "`t`t`tai().get_alife()->time_manager().change_game_time(coop_value*1000);",
        "`t`t}",
        "`t`treturn;",
        "`t}"
    ) -join "`r`n"
    $new = $block + "`r`n" + $old
    $s2 = $s.Replace($old, $new)
    Copy-Item $src ($src + '.bak_timejump1') -Force
    [System.IO.File]::WriteAllBytes($src, $enc.GetBytes($s2))
    Write-Host "OK: timejump1 applied (backup level_script.cpp.bak_timejump1). Now rebuild the engine." -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
