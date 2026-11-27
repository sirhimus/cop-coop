# patch_mapmark1.ps1 -- client fatal when a PDA map mark is added (double click on the map -> "New mark" -> Add mark / Add GPS coordinates).
# Cause: CMapManager::AddUserLocation calls Level().Server->PerformIDgen(0xffff); a pure client has no Server (nullptr) -> access violation
# (minidump: CUIPdaSpot::OnApply -> OnAdd -> CMapManager::AddUserLocation -> PerformIDgen, read at 0x220cb8). Fix: on a client without Server the id of a
# user mark is taken from a local counter in the high range (0xFFFE downwards); the host and solo are unchanged.
# Engine: xrGame/map_manager.cpp. ASCII only. Nothing is written unless the anchor matches exactly once. Backup .bak_mapmark1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\map_manager.cpp'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ((CountOf $s 'COOP: a pure client has no Server') -ne 0) { throw "patch already applied?" }
    $old = 'u16 _id = Level().Server->PerformIDgen(0xffff);'
    $c = CountOf $s $old
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $old) }
    $i = $s.IndexOf($old, [System.StringComparison]::Ordinal)
    $eol = "`n"; $e = $s.IndexOf("`n", $i); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { $eol = "`r`n" }
    $new = @(
        'u16 _id; // COOP: a pure client has no Server (nullptr -> fatal on adding a PDA mark): its local marks take ids from a local high range',
        "`tif (Level().Server)",
        "`t`t_id = Level().Server->PerformIDgen(0xffff);",
        "`telse",
        "`t{",
        "`t`tstatic u16 coop_local_mark_id = 0xFFFE;",
        "`t`t_id = coop_local_mark_id;",
        "`t`tcoop_local_mark_id = (coop_local_mark_id > 0xF000) ? u16(coop_local_mark_id - 1) : u16(0xFFFE);",
        "`t}"
    ) -join $eol
    $s = $s.Substring(0, $i) + $new + $s.Substring($i + $old.Length)
    Copy-Item $f ($f + '.bak_mapmark1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: AddUserLocation works without a Server (backup map_manager.cpp.bak_mapmark1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
