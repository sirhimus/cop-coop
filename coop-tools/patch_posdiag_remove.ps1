# patch_posdiag_remove.ps1 -- removes the TEMP diagnostic block "COOP-DIAG TEMP (PDA map lag)" from coop_actor.script (the lag was fixed in pdalag1).
# ASCII only. Nothing is written unless the marker matches exactly once and the block end is found. Backup .bak_posdiag_rm
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $text = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $lines = [System.Collections.Generic.List[string]]($text -split "`r?`n", -1)
    $hits = @(); for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i].Contains('COOP-DIAG TEMP (PDA map lag)')) { $hits += $i } }
    if ($hits.Count -ne 1) { throw ("marker matches=" + $hits.Count + " (need 1)") }
    $start = $hits[0]
    if ($lines[$start + 1].Trim() -ne 'pcall(function()') { throw "unexpected block start" }
    $end = -1
    for ($j = $start + 2; $j -lt [Math]::Min($lines.Count, $start + 40); $j++) { if ($lines[$j] -eq '        end)') { $end = $j; break } }
    if ($end -lt 0) { throw "block end not found" }
    if ($lines[$end + 1].Trim() -notlike 'local v = level.get_view_entity()*') { throw "unexpected line after the block" }
    $lines.RemoveRange($start, $end - $start + 1)
    Copy-Item $lua ($lua + '.bak_posdiag_rm') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes(($lines -join $nl)))
    Write-Host ("OK: diagnostic block removed (" + ($end - $start + 1) + " lines, backup .bak_posdiag_rm)") -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
