# patch_task1.ps1 -- COOP: client fatal 2026-11-25 22:26 when the host quit (CGameTaskManager::UpdateTasks -> SetTaskState -> CGameTask::ChangeStateCallback -> Actor()->callback).
# Actor() is null while the level is being torn down; the client now has a task (hide_from_surge), so a task state change can hit that moment. ASCII only.
# Edits GameTask.cpp only; backup .bak_task1; the edit must match exactly once, otherwise nothing is written.
$ErrorActionPreference = 'Stop'
$f = 'B:\dev\cop-engine\engine\src\xrGame\GameTask.cpp'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
$rx = [regex]'(?m)^([ \t]*)Actor\(\)->callback\(GameObject::eTaskStateChange\)\(this, GetTaskState\(\) \);'
$n = $rx.Matches($s).Count
if ($n -ne 1) { Write-Host "FAIL: matches=$n (need 1). Nothing written." -ForegroundColor Red; return }
$nl = if ($s.Contains("`r`n")) { "`r`n" } else { "`n" }
$s = $rx.Replace($s, ('${1}if (!Actor()) return; // COOP: no actor while the level is torn down (client fatal when the host quits)' + $nl + '${1}Actor()->callback(GameObject::eTaskStateChange)(this, GetTaskState() );'))
Copy-Item $f "$f.bak_task1" -Force
[System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
Write-Host "OK: GameTask.cpp patched (backup .bak_task1)" -ForegroundColor Green
