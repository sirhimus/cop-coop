# patch_ordernet2.ps1 -- coop_net.script: the handler of the delivery of a client (step 3).
# client -> host: ordput (the use key at a dropbox). The handler calls lz_orders.coop_on_deliver (the edit 14 of apply_coop_patch.ps1 adds it to lz_orders.script).
# File: gamedata/scripts/coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_ordernet2
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'ordput') -ne 0) { throw "patch already applied? (ordput is in the file)" }
    $a1 = 'register_client("ordacc", function(actor_id, payload) lz_orders.coop_on_accept(actor_id, payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '-- client -> host: the use key at a dropbox (payload = the object id of the box the client looks at); the host delivers the order of that player',
        'register_client("ordput", function(actor_id, payload) lz_orders.coop_on_deliver(actor_id, payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal) + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_ordernet2') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: ordput handler added to coop_net.script (backup coop_net.script.bak_ordernet2)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
