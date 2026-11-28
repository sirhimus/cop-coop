# patch_beacontick1.ps1 -- coop_actor.script: the local actor update calls lz_nm_beacons.coop_client_update on a client (shared radio beacons, step 1: the list of the host and the map marks).
# File: gamedata\scripts\coop_actor.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_beacontick1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'lz_nm_beacons.coop_client_update') -ne 0) { throw "patch already applied? (lz_nm_beacons.coop_client_update is in the file)" }
    $a1 = '    -- COOP: re-apply the watch visibility to the HUD of this session (needs the new actor to exist; retry until it is accepted)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '    if alife() == nil then -- COOP: shared radio beacons on a client: the list of the host, the map marks (lz_nm_beacons.coop_client_update has its own throttle)',
        '        local bok, berr = pcall(function() if lz_nm_beacons and lz_nm_beacons.coop_client_update then lz_nm_beacons.coop_client_update() end end)',
        '        if not bok and not self.beacons_err_logged then',
        '            self.beacons_err_logged = true',
        '            coop_log("[coop] beacons client update error: " .. tostring(berr))',
        '        end',
        '    end'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $s = $s.Insert($i1, $block + $nl)
    Copy-Item $lua ($lua + '.bak_beacontick1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_beacontick1.ps1 (backup bak_beacontick1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
