# patch_taskmark1.ps1 -- a task binds an EXISTING user-defined map mark (step 5b of the personal orders: the mark of an order on a client is bound to its task).
# Why: CGameTask::CreateMapLocation always makes a NEW mark by (type, object id) with AddMapLocation. A client has no object for a far dropbox, so such a mark
# is never actual there. lz_orders makes a user-defined mark by the coordinates (level.map_add_user_spot, patch_usermark1) and gives its id and type to the task
# (CGameTask:change_map_location). With this patch the task takes that mark when it exists, is user-defined and belongs to no task; otherwise nothing changes
# (the host and solo always go the old way: their marks are object marks, not user-defined).
# Engine: xrGame/GameTask.cpp (CGameTask::CreateMapLocation). ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_taskmark1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\GameTask.cpp'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ((CountOf $s 'COOP: a task binds an existing user-defined mark') -ne 0) { throw "patch already applied? (COOP: a task binds an existing user-defined mark is in the file)" }
    $old = 'm_linked_map_location = Level().MapManager().AddMapLocation(m_map_location, m_map_object_id);'
    $c = CountOf $s $old
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $old) }
    $i = $s.IndexOf($old, [System.StringComparison]::Ordinal)
    $eol = "`n"; $e = $s.IndexOf("`n", $i); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { $eol = "`r`n" }
    $new = @(
        '{ // COOP: a task binds an existing user-defined mark (a client has no object for the mark of a far dropbox; lz_orders makes the mark by coordinates)',
        "`t`t`tCMapLocation* coop_mark = Level().MapManager().GetMapLocation(m_map_location, m_map_object_id);",
        "`t`t`tif (coop_mark && coop_mark->IsUserDefined() && !coop_mark->m_owner_task_id.size())",
        "`t`t`t`tm_linked_map_location = coop_mark;",
        "`t`t`telse",
        "`t`t`t`tm_linked_map_location = Level().MapManager().AddMapLocation(m_map_location, m_map_object_id);",
        "`t`t}"
    ) -join $eol
    $s = $s.Substring(0, $i) + $new + $s.Substring($i + $old.Length)
    Copy-Item $f ($f + '.bak_taskmark1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: CGameTask::CreateMapLocation binds an existing user-defined mark (backup GameTask.cpp.bak_taskmark1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
