# patch_ordernet3.ps1 -- coop_net.script: the handler of the native tasks of a client (step 5a). host -> clients: ordtasks.
# The handler calls lz_orders.coop_on_tasks (the edit 15 of apply_coop_patch.ps1 adds it). File: gamedata/scripts/coop_net.script (ours). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_ordernet3
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'ordtasks') -ne 0) { throw "patch already applied? (ordtasks is in the file)" }
    $a1 = 'register("ordmsg", function(payload) lz_orders.coop_on_message(payload) end)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '-- host -> clients: the native tasks of one player (the client makes them itself); the player key is inside the payload',
        'register("ordtasks", function(payload) lz_orders.coop_on_tasks(payload) end)'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal) + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_ordernet3') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_ordernet3.ps1 (backup bak_ordernet3)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
