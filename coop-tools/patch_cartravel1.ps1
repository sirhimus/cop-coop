# patch_cartravel1.ps1 -- ENGINE source patch (label cartravel1), worklist G3 (group journey by car), step 2.
# File: engine\src\xrGame\CarTravel.cpp. Two one-line changes, SOLO BEHAVIOUR IS NOT CHANGED:
#  1. CCar::TravelPose: the gate "!IsGameTypeSingle()" is removed. It switched off travel_probe (the landing search) and travel_move (the jump) in every multiplayer game.
#  2. CCar::TravelRouteBegin: "requires_pause" is demanded only in single player. In coop the world cannot be paused (the pause of the host stops its whole network);
#     the route search runs a few frames in the live world. The guard of CCar::TravelRouteStep stays: if the car moves more than 2 m the search is cancelled.
# Everything else (IsMyCar = the DRIVER of this machine, OwnerActor, the nav file checks) stays, so only the machine of the driver runs the route, the probe and the move.
# ASCII only, the line endings (CRLF) are kept, every anchor must match exactly once, backup CarTravel.cpp.bak_cartravel1 next to the file.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$file = 'B:\dev\cop-engine\engine\src\xrGame\CarTravel.cpp'
function Count-Of($text, $needle) { return ([regex]::Matches($text, [regex]::Escape($needle))).Count }
try {
    if (-not (Test-Path $file)) { throw "missing file: $file" }
    $t = $enc.GetString([System.IO.File]::ReadAllBytes($file))
    if ($t.Contains('COOP (cartravel1)')) { Write-Host "[ALREADY] cartravel1 is in CarTravel.cpp, nothing to do" -ForegroundColor Yellow; return }

    $a1 = 'if(!IsGameTypeSingle()||!m_pPhysicsShell||!g_Alive()||!_valid(floor)||!_valid(yaw))return false;'
    $n1 = 'if(!m_pPhysicsShell||!g_Alive()||!_valid(floor)||!_valid(yaw))return false; // COOP (cartravel1): the "single player only" gate is removed, the callers are the journey scripts of the driver'
    $a2 = 'if(!Device.Paused())return status("invalid_vehicle","requires_pause");'
    $n2 = 'if(!Device.Paused()&&IsGameTypeSingle())return status("invalid_vehicle","requires_pause"); // COOP (cartravel1): in coop the world is never paused, the route search runs in the live world'

    foreach ($p in @(@('TravelPose gate', $a1), @('requires_pause', $a2))) {
        $c = Count-Of $t $p[1]
        if ($c -ne 1) { throw "anchor '$($p[0])' matched $c times (must be exactly 1)" }
    }
    Copy-Item $file ($file + '.bak_cartravel1') -Force
    $t = $t.Replace($a1, $n1).Replace($a2, $n2)
    [System.IO.File]::WriteAllBytes($file, $enc.GetBytes($t))
    Write-Host "[OK] cartravel1 applied to CarTravel.cpp (2 edits), backup CarTravel.cpp.bak_cartravel1" -ForegroundColor Green
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
