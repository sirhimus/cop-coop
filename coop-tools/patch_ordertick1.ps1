# patch_ordertick1.ps1 -- coop_actor.script: the local actor update calls lz_orders.coop_client_update on a client (step 5a: tasks and the dropbox tip).
# File: gamedata/scripts/coop_actor.script (ours, in the fork). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_ordertick1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ((CountOf $s 'coop_client_update') -ne 0) { throw "patch already applied? (coop_client_update is in the file)" }
    $a1 = '    coop_surge_damage_tick(self.object:id()) -- COOP: surge damage for remote players (3b-1)'
    $c = CountOf $s $a1; if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a1) }
    $block = @(
        '    if alife() == nil then -- COOP: orders on a client: the native tasks from the host and the tip of a dropbox (lz_orders.coop_client_update has its own throttle)',
        '        local ook, oerr = pcall(function() if lz_orders and lz_orders.coop_client_update then lz_orders.coop_client_update() end end)',
        '        if not ook and not self.orders_err_logged then',
        '            self.orders_err_logged = true',
        '            coop_log("[coop] orders client update error: " .. tostring(oerr))',
        '        end',
        '    end'
    ) -join $nl
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal) + $a1.Length
    $s = $s.Insert($i1, $nl + $block)
    Copy-Item $lua ($lua + '.bak_ordertick1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: patched patch_ordertick1.ps1 (backup bak_ordertick1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
