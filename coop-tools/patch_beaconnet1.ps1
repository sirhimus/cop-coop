# patch_beaconnet1.ps1 -- coop_net.script: handlers of the shared radio beacons (step 1). host -> clients: bcnlist, bcnmsg; client -> host: bcnreq, bcnren, bcndel. The handlers call lz_nm_beacons (the edit 18 of apply_coop_patch.ps1 adds them).
# File: gamedata\scripts\coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_beaconnet1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'bcnlist') -ne 0) { throw "patch already applied? (bcnlist is in the file)" }
    $a1 = 'register_client("ordput", function(actor_id, payload) lz_orders.coop_on_deliver(actor_id, payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '-- ---- shared radio beacons (lz_nm_beacons): the list comes from the host; a client asks for the list and asks the host to rename or destroy a beacon ----',
        'register("bcnlist", function(payload) lz_nm_beacons.coop_on_list(payload) end)',
        'register("bcnmsg", function(payload) lz_nm_beacons.coop_on_message(payload) end)',
        'register_client("bcnreq", function(actor_id, payload) lz_nm_beacons.coop_on_list_request(actor_id) end)',
        'register_client("bcnren", function(actor_id, payload) lz_nm_beacons.coop_on_rename(actor_id, payload) end)',
        'register_client("bcndel", function(actor_id, payload) lz_nm_beacons.coop_on_destroy(actor_id, payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $i1 + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_beaconnet1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_beaconnet1.ps1 (backup bak_beaconnet1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
