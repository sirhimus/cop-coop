# patch_beaconweardiag_remove_laptop.ps1 -- removes the block "COOP-DIAG TEMP begin ... end" added by patch_beaconweardiag1(_laptop).ps1 from lz_nm_beacons.script (nothing else is touched). The game folder is a parameter.
# ASCII only. Backup .bak_beaconweardiag_remove.
param([Parameter(Mandatory = $true)][string]$GameDir)
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$GameDir = $GameDir.Trim().Trim('"').TrimEnd('\')
$lua = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script'
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    $b = '-- COOP-DIAG TEMP begin'
    $e = '-- COOP-DIAG TEMP end'
    $i = $s.IndexOf($b, [System.StringComparison]::Ordinal)
    $j = $s.IndexOf($e, [System.StringComparison]::Ordinal)
    if ($i -lt 0 -or $j -lt 0 -or $j -lt $i) { throw "no diagnostics block in the file (nothing to remove)" }
    if ($s.IndexOf($b, $i + 1, [System.StringComparison]::Ordinal) -ge 0) { throw "more than one block, remove by hand" }
    $j = $j + $e.Length
    if ($s.Substring($j).StartsWith($nl)) { $j = $j + $nl.Length }
    if ($i -ge $nl.Length -and $s.Substring($i - $nl.Length, $nl.Length) -eq $nl) { $i = $i - $nl.Length }
    $s = $s.Remove($i, $j - $i)
    Copy-Item $lua ($lua + '.bak_beaconweardiag_remove') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: diagnostics removed (backup bak_beaconweardiag_remove)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
