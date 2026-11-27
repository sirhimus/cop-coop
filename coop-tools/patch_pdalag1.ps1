# patch_pdalag1.ps1 -- the host's mark lagged on the CLIENT's PDA. Cause (stock IX-Ray code, xrServer.cpp SendUpdatePacketsToAll):
# the server sends position updates of player actors by distance to the receiving player: up to 200 m 30/s, 200-300 m 10/s, farther 1 per second.
# The host never receives these packets (he is the server), so the client's mark on the host's PDA was always smooth.
# Fix: player actors (CSE_ActorMP) are always sent at full rate. Players are few, the packets are small.
# ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_pdalag1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\xrServer.cpp'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ((CountOf $s 'COOP: players are always sent at full rate') -ne 0) { throw "patch already applied?" }
    $a = 'else if (smart_cast<CSE_ActorMP*>(entity))'
    $c = CountOf $s $a
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $a) }
    $iA = $s.IndexOf($a, [System.StringComparison]::Ordinal)
    $old = 'bool NeedUpdate = distance <= distance_200;'
    $iO = $s.IndexOf($old, $iA, [System.StringComparison]::Ordinal)
    if ($iO -lt 0 -or ($iO - $iA) -gt 300) { throw "NeedUpdate line not found right after the ACTORS branch" }
    $new = 'bool NeedUpdate = true; /* COOP: players are always sent at full rate (stock: 10/s beyond 200 m, 1/s beyond 300 m = host mark lagged on the client PDA) */'
    $s = $s.Remove($iO, $old.Length).Insert($iO, $new)
    Copy-Item $f ($f + '.bak_pdalag1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: player actors are sent at full rate (backup xrServer.cpp.bak_pdalag1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
