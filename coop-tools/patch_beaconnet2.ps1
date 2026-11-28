# patch_beaconnet2.ps1 -- coop_net.script: handlers of the shared radio beacons, step 2 (a client places a beacon, the name dialog, texts for one player).
# host -> clients: bcnname, bcnto; client -> host: bcnput, bcnok, bcncancel. The handlers call lz_nm_beacons (the edit 20 of apply_coop_patch.ps1 adds them). Run it after patch_beaconnet1.ps1.
# File: gamedata\scripts\coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_beaconnet2
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'bcnput') -ne 0) { throw "patch already applied? (bcnput is in the file)" }
    $a1 = 'register_client("bcndel", function(actor_id, payload) lz_nm_beacons.coop_on_destroy(actor_id, payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1; run patch_beaconnet1.ps1 first): " + $a1) }
    $block = @(
        '-- shared radio beacons, step 2: a client places a beacon (the host creates it and asks the client for the name), a text for ONE player',
        'register("bcnname", function(payload) lz_nm_beacons.coop_on_name_request(payload) end)',
        'register("bcnto", function(payload) lz_nm_beacons.coop_on_message_to(payload) end)',
        'register_client("bcnput", function(actor_id, payload) lz_nm_beacons.coop_on_place(actor_id, payload) end)',
        'register_client("bcnok", function(actor_id, payload) lz_nm_beacons.coop_on_confirm(actor_id, payload) end)',
        'register_client("bcncancel", function(actor_id, payload) lz_nm_beacons.coop_on_cancel(actor_id, payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $i1 + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_beaconnet2') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_beaconnet2.ps1 (backup bak_beaconnet2)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
