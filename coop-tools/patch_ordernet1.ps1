# patch_ordernet1.ps1 -- coop_net.script: the handlers of the personal orders (step 2).
# host -> clients: ordsnapa/ordsnapb (the board of a player) and ordmsg (a text); client -> host: ordreq (the orders tab was opened) and ordacc (a slot was taken).
# The handlers call lz_orders.coop_on_* (the edit 13 of apply_coop_patch.ps1 adds them to lz_orders.script).
# File: gamedata/scripts/coop_net.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_ordernet1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_net.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'personal orders (lz_orders)') -ne 0) { throw "patch already applied?" }
    $a1 = '-- ---- news tips (e.g. "stash discovered") shown on every client ----'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '-- ---- personal orders (lz_orders): the board of a client comes from the host, "accept" runs on the host ----',
        '-- host -> clients: a snapshot of the board (two parts) and a text for one player; the player key is inside the payload, every client reads only its own',
        'register("ordsnapa", function(payload) lz_orders.coop_on_snapshot("a", payload) end)',
        'register("ordsnapb", function(payload) lz_orders.coop_on_snapshot("b", payload) end)',
        'register("ordmsg", function(payload) lz_orders.coop_on_message(payload) end)',
        '-- client -> host: the orders tab was opened / a slot was taken (the host finds the player by the actor id)',
        'register_client("ordreq", function(actor_id, payload) lz_orders.coop_on_request(actor_id) end)',
        'register_client("ordacc", function(actor_id, payload) lz_orders.coop_on_accept(actor_id, payload) end)',
        ''
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $s = $s.Insert($i1, $block + $nl)
    Copy-Item $lua ($lua + '.bak_ordernet1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: order handlers added to coop_net.script (backup coop_net.script.bak_ordernet1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
