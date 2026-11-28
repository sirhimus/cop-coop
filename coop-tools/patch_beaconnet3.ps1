# patch_beaconnet3.ps1 -- coop_net.script: handlers of the shared radio beacons, step 3 (the GROUP journey).
# host -> clients: bcntp (prepare: "can you go?"), bcntg (go: the landings), bcnmsgn (a text of the game with a number); client -> host: bcntrip (start a journey), bcnrdy (my answer).
# The handlers call lz_nm_beacons (the edit 22 of apply_coop_patch.ps1 adds them). Run it after patch_beaconnet2.ps1.
# File: gamedata\scripts\coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_beaconnet3
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'bcntrip') -ne 0) { throw "patch already applied? (bcntrip is in the file)" }
    $a1 = 'register_client("bcncancel", function(actor_id, payload) lz_nm_beacons.coop_on_cancel(actor_id, payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1; run patch_beaconnet2.ps1 first): " + $a1) }
    $block = @(
        '-- shared radio beacons, step 3: the group journey (the host asks every player "can you go?", then sends the landings; every player moves itself)',
        'register("bcnmsgn", function(payload) lz_nm_beacons.coop_on_message_n(payload) end)',
        'register("bcntp", function(payload) lz_nm_beacons.coop_on_trip_prepare(payload) end)',
        'register("bcntg", function(payload) lz_nm_beacons.coop_on_trip_go(payload) end)',
        'register_client("bcntrip", function(actor_id, payload) lz_nm_beacons.coop_on_travel_request(actor_id, payload) end)',
        'register_client("bcnrdy", function(actor_id, payload) lz_nm_beacons.coop_on_trip_ready(actor_id, payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $i1 + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_beaconnet3') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_beaconnet3.ps1 (backup bak_beaconnet3)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
