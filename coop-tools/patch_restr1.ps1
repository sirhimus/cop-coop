# patch_restr1.ps1 -- COOP: host crash 2026-11-25 (CAI_Stalker::shedule_Update -> CItemManager::useful -> CRestrictedObject::accessible -> CSpaceRestrictionManager::restriction).
# In Release VERIFY() is empty, so restriction(id) dereferenced m_clients->end() when an NPC had no restriction record.
# This patch makes missing records harmless (callers already treat a null pointer as "no restriction"). ASCII only.
# Edits space_restriction_manager.cpp only; backup .bak_restr1; every edit must match exactly once, otherwise nothing is written.
$ErrorActionPreference = 'Stop'
$f = 'B:\dev\cop-engine\engine\src\xrGame\space_restriction_manager.cpp'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
$nl = "`r`n"
$edits = @(
  @{ name = 'restriction(id)';
     rx = 'VERIFY\s*\(m_clients->end\(\) != I\);\s*return\s*\(\(\*I\)\.second\.m_restriction\);';
     new = ('if (m_clients->end() == I) { // COOP: no restriction record for this id (host crash 2026-11-25); callers treat null as no restriction' + $nl +
            "`t`tstatic int s_coop_restr_missing = 0; // COOP-DIAG TEMP" + $nl +
            "`t`tif (s_coop_restr_missing++ < 8) Msg(`"! [coop] restriction(): no record for id=%u`", (u32)id); // COOP-DIAG TEMP" + $nl +
            "`t`treturn CRestrictionPtr(); // COOP:" + $nl +
            "`t}" + $nl +
            "`tVERIFY							(m_clients->end() != I);" + $nl +
            "`treturn							((*I).second.m_restriction);") },
  @{ name = 'unrestrict';
     rx = 'VERIFY\s*\(I != m_clients->end\(\)\);\s*m_clients->erase\s*\(I\);';
     new = ('if (I == m_clients->end()) return; // COOP: erase(end()) is undefined in Release' + $nl +
            "`tVERIFY										(I != m_clients->end());" + $nl +
            "`tm_clients->erase							(I);") },
  @{ name = 'accessible_nearest';
     rx = 'VERIFY\s*\(client_restriction\);\s*return\s*\(client_restriction->accessible_nearest\(position,result\)\);';
     new = ('if (!client_restriction) return u32(-1); // COOP: no record -> invalid vertex instead of null dereference' + $nl +
            "`tVERIFY						(client_restriction);" + $nl +
            "`treturn						(client_restriction->accessible_nearest(position,result));") }
)
foreach ($e in $edits) {
  $n = ([regex]::Matches($s, $e.rx)).Count
  Write-Host ("{0}: matches={1}" -f $e.name, $n)
  if ($n -ne 1) { throw "STOP: edit '$($e.name)' matched $n times, nothing written" }
}
Copy-Item $f "$f.bak_restr1" -Force
foreach ($e in $edits) { $s = [regex]::Replace($s, $e.rx, $e.new.Replace('$','$$')) }
[System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
Write-Host "OK: space_restriction_manager.cpp patched (backup .bak_restr1). Now rebuild:" -ForegroundColor Green
Write-Host @'
cd B:\dev\cop-engine\engine
$fork  = "B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray"
$rel   = "B:\dev\cop-engine\engine\build\x64\Server-Windows\bin\Release"
$label = "restr1"
Copy-Item "$fork\bin\xrGame.dll" "B:\dev\coop-backups\xrGame.dll.bak_$label" -Force
cmake --build --preset Server-x64-Windows-Release --target xrGame --parallel 4 2>&1 | Tee-Object -Variable buildLog | Out-Null
if ($LASTEXITCODE -eq 0 -and (Test-Path "$rel\xrGame.dll")) {
  Copy-Item "$rel\xrGame.dll" "$fork\bin\xrGame.dll" -Force
  Copy-Item "$rel\xrGame.pdb" "$fork\bin\xrGame.pdb" -Force
  $h1 = (Get-FileHash "$rel\xrGame.dll").Hash; $h2 = (Get-FileHash "$fork\bin\xrGame.dll").Hash
  if ($h1 -eq $h2) { Write-Host "DONE: $($h1.Substring(0,16))" -ForegroundColor Green } else { Write-Host "COPY MISMATCH (game running?)" -ForegroundColor Red }
} else { Write-Host "BUILD FAILED" -ForegroundColor Red; $buildLog | Select-String "error" | Select-Object -Last 10 }
'@
