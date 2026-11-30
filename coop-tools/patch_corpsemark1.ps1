# patch_corpsemark1.ps1 -- engine (xrGame.dll): the CORPSE of a player must not get a live-player mark on the PDA map when it is spawned on a client that joins late.
# FACT (code): CActor::net_Spawn puts "actor_location" and "actor_location_p" on EVERY spawned actor; CActor::Die removes them, but Die never runs for an actor
# that is spawned already dead (a corpse that stays in the world while a client leaves and joins again). Solo is not changed (IsGameTypeSingle()).
# Needs a REBUILD of xrGame.dll (4.1 of the manifest, label corpsemark1). ASCII only. Backup: Actor_Network.cpp.bak_corpsemark1
$ErrorActionPreference = 'Stop'
$f = "B:\dev\cop-engine\engine\src\xrGame\Actor_Network.cpp"
$enc = [System.Text.Encoding]::GetEncoding(28591)
$txt = [System.IO.File]::ReadAllText($f, $enc)
if ($txt.Contains('corpsemark1')) { throw "already applied (corpsemark1 is in the file)" }
if ($txt.Contains("`n") -and -not $txt.Contains("`r`n")) { throw "file has LF only, this patch expects CRLF" }

function Edit-Once($txt, $old, $new, $tag) {
    $n = ([regex]::Matches($txt, [regex]::Escape($old))).Count
    if ($n -ne 1) { throw "FAIL $tag : matches=$n (need 1)" }
    Write-Host "ok: $tag : matches=1"
    return $txt.Replace($old, $new)
}

$nl = "`r`n"
$t  = "`t"
$old1 = (
 ($t+$t+'Level().MapManager().AddMapLocation("actor_location",ID());'),
 ($t+$t+'Level().MapManager().AddMapLocation("actor_location_p",ID());')
) -join $nl
$new1 = (
 ($t+$t+'// COOP: corpsemark1. A player corpse that is spawned on a client (a late join) is already dead: CActor::Die never runs for it,'),
 ($t+$t+'// so it kept the mark of a LIVE player on the PDA map. Solo is not changed.'),
 ($t+$t+'if (IsGameTypeSingle() || g_Alive())'),
 ($t+$t+'{'),
 ($t+$t+$t+'Level().MapManager().AddMapLocation("actor_location",ID());'),
 ($t+$t+$t+'Level().MapManager().AddMapLocation("actor_location_p",ID());'),
 ($t+$t+'}')
) -join $nl

$txt = Edit-Once $txt $old1 $new1 'marks of a spawned actor'
Copy-Item $f "$f.bak_corpsemark1" -Force
[System.IO.File]::WriteAllText($f, $txt, $enc)
$chk = [System.IO.File]::ReadAllText($f, $enc)
$c1 = ([regex]::Matches($chk, [regex]::Escape('corpsemark1'))).Count
$c2 = ([regex]::Matches($chk, [regex]::Escape('AddMapLocation("actor_location",ID());'))).Count
if ($c1 -ne 1 -or $c2 -ne 1) { Write-Host "CHECK FAILED: corpsemark1=$c1 AddMapLocation=$c2 (need 1 and 1)" -ForegroundColor Red }
else { Write-Host "DONE: Actor_Network.cpp patched. Now rebuild xrGame.dll (label corpsemark1). Backup: Actor_Network.cpp.bak_corpsemark1" -ForegroundColor Green }
