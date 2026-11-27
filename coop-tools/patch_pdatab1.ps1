# patch_pdatab1.ps1 -- client fatal when a PDA tab of the new-mechanics addon is opened ("Orders" tab).
# The engine (CUIPdaWnd::SetActiveSubdialog) calls the Lua functor lz_new_mechanics_pda.set_active_subdialog. On a coop client the script raises an error
# (lz_orders needs the A-Life, which a client does not have); the nonfatal error handler swallows it, the functor returns NO value and the engine reads a null
# pointer (minidump: SetActiveSubdialog -> proxy_functor_caller, read at 0x8). Guard: a script error becomes "no page" (nil), which the engine already handles.
# Script: gamedata/scripts/coop_actor.script (ours, in the fork). ASCII only. Nothing is written unless both anchors match exactly once. Backup .bak_pdatab1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'coop_guard_pda_tabs') -ne 0) { throw "patch already applied?" }
    $a1 = '-- COOP: surge fix. xr_sound.stop_sound_looped indexes'
    $a2 = '    coop_guard_watch() -- COOP: watch after reconnect'
    foreach ($a in @($a1, $a2)) { $c = CountOf $s $a; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a) } }
    $block = @(
        '-- COOP: PDA tabs of the new-mechanics addon. The engine calls lz_new_mechanics_pda.set_active_subdialog (a Lua functor) when a PDA tab is opened. On a coop client the',
        '-- script can raise an error (the orders tab needs the A-Life); the nonfatal handler swallows it, the functor returns no value and the engine reads a null pointer (fatal).',
        '-- A script error becomes "no page" (nil), which the engine handles.',
        'local pdatab_done, pdatab_err = false, 0',
        'local function coop_guard_pda_tabs()',
        '    if pdatab_done then return end',
        '    local ok, err = pcall(function()',
        '        local orig = lz_new_mechanics_pda.set_active_subdialog',
        '        if type(orig) ~= "function" then error("no set_active_subdialog") end',
        '        lz_new_mechanics_pda.set_active_subdialog = function(section)',
        '            local ok2, res = pcall(orig, section)',
        '            if ok2 then return res end',
        '            pdatab_err = pdatab_err + 1',
        '            if pdatab_err <= 3 then coop_log("[coop] PDA tab " .. tostring(section) .. " failed (no page shown): " .. tostring(res)) end',
        '            return nil',
        '        end',
        '        pdatab_done = true',
        '    end)',
        '    if not ok then coop_log("[coop] PDA tab guard not installed: " .. tostring(err)) end',
        'end',
        ''
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $s = $s.Insert($i1, $block + $nl)
    $i2 = $s.IndexOf($a2, [System.StringComparison]::Ordinal)
    $e = $s.IndexOf("`n", $i2); if ($e -lt 0) { $e = $s.Length - 1 }
    $s = $s.Insert($e + 1, '    coop_guard_pda_tabs() -- COOP: PDA tab errors must not crash the client' + $nl)
    Copy-Item $lua ($lua + '.bak_pdatab1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: PDA tab guard added (backup coop_actor.script.bak_pdatab1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
