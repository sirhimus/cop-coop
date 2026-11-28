# patch_beaconhitdiag1.ps1 -- TEMPORARY DIAGNOSTICS (COOP-DIAG TEMP): one line in coop_lua.log for every call of handle_binder_hit (the hit callback of a placed radio beacon).
# Question: does the engine call the hit callback of the beacon at all in coop (host and client)? No line after shooting = the callback is never called.
# File: ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script (the active copy, in the fork). ASCII only. Backup .bak_beaconhitdiag1.
# Removed by patch_beaconhitdiag_remove.ps1 BEFORE the commit and before the pack for friends.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script'
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ($s.Contains('COOP-DIAG TEMP begin')) { throw "diagnostics already in the file" }
    if (-not $s.Contains('impl.coop_base_handle_hit = handle_binder_hit')) { throw "edit 20 is not applied (run apply_coop_patch.ps1 first)" }
    $block = @(
        '-- COOP-DIAG TEMP begin',
        'impl.coop_diag_handle_hit = handle_binder_hit',
        'function handle_binder_hit(binder, object, amount, who)',
        '	pcall(function()',
        '		impl.coop_beacon_log(string.format("[coop-beacons] DIAG hit: host=%s amount=%s who=%s section=%s clsid=%s", tostring(alife() ~= nil), tostring(amount), tostring(who and who:name()), tostring(object and object:section()), tostring(object and object:clsid())))',
        '	end)',
        '	return impl.coop_diag_handle_hit(binder, object, amount, who)',
        'end',
        '-- COOP-DIAG TEMP end'
    ) -join $nl
    if (-not $s.EndsWith($nl)) { $s = $s + $nl }
    $s = $s + $nl + $block + $nl
    Copy-Item $lua ($lua + '.bak_beaconhitdiag1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: diagnostics added (backup bak_beaconhitdiag1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
