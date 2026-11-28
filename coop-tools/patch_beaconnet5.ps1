# patch_beaconnet5.ps1 -- coop_net.script: handler of the shared radio beacons, step 3c (the wear of the equipment of a client).
# client -> host: bcnwear (the new conditions of the weapons/outfit/helmet after a journey). The handler calls lz_nm_beacons.coop_on_wear (the edit 25 of apply_coop_patch.ps1 adds it). Run it after patch_beaconnet4.ps1.
# File: gamedata\scripts\coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_beaconnet5
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'bcnwear') -ne 0) { throw "patch already applied? (bcnwear is in the file)" }
    $a1 = 'register("bcncd", function(payload) lz_nm_beacons.coop_on_cooldown(payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1; run patch_beaconnet4.ps1 first): " + $a1) }
    $block = @(
        '-- shared radio beacons, step 3c: a client tells the host the new condition of its equipment after a journey',
        'register_client("bcnwear", function(actor_id, payload) lz_nm_beacons.coop_on_wear(actor_id, payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $i1 + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_beaconnet5') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_beaconnet5.ps1 (backup bak_beaconnet5)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
