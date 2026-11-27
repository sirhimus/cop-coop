# patch_world2.ps1 -- fix the host fatal at start: level.add_pp_effector / level.remove_pp_effector dereference Actor() without a check.
# The world tick now starts the weather manager BEFORE the host has a player actor; WeatherManager:reset() calls level.remove_pp_effector(999),
# Actor() is nullptr -> native access violation (pcall in Lua cannot catch it). Engine fix: both functions do nothing when there is no actor yet.
# Engine: xrGame/level_script.cpp. ASCII only. Nothing is written unless EVERY anchor matches exactly once. Backup .bak_world2
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$fLs = 'B:\dev\cop-engine\engine\src\xrGame\level_script.cpp'

function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
function LineEndPos($s, $idx) { $i = $s.IndexOf("`n", $idx); if ($i -lt 0) { return $s.Length } else { return $i + 1 } }
function EolAt($s, $idx) { $e = $s.IndexOf("`n", $idx); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { return "`r`n" } else { return "`n" } }
function Once($s, $anchor) {
    $c = CountOf $s $anchor
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $anchor) }
    return $s.IndexOf($anchor, [System.StringComparison]::Ordinal)
}
function InsAfterLineAt($s, $i, $block) {
    $eol = EolAt $s $i
    $pos = LineEndPos $s $i
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" }
    return $s.Insert($pos, $blk.Replace("`n", $eol))
}
function GuardAfterBrace($s, $sig, $guard) {
    $iSig = Once $s $sig
    $iBr = $s.IndexOf('{', $iSig, [System.StringComparison]::Ordinal)
    if ($iBr -lt 0 -or ($iBr - $iSig) -gt ($sig.Length + 6)) { throw ("opening brace not found right after: " + $sig) }
    return InsAfterLineAt $s $iBr $guard
}

try {
    if (-not (Test-Path $fLs)) { throw "missing file: $fLs" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($fLs))
    if ((CountOf $s 'COOP: no actor yet (host before spawn)') -ne 0) { throw "patch already applied?" }
    $s = GuardAfterBrace $s 'void add_pp_effector(LPCSTR fn, int id, bool cyclic)' "`tif (!Actor()) return; // COOP: no actor yet (host before spawn): the world tick starts the weather manager without a player"
    $s = GuardAfterBrace $s 'void remove_pp_effector(int id)' "`tif (!Actor()) return; // COOP: no actor yet (host before spawn): the world tick starts the weather manager without a player"
    Copy-Item $fLs ($fLs + '.bak_world2') -Force
    [System.IO.File]::WriteAllBytes($fLs, $enc.GetBytes($s))
    Write-Host "OK: pp-effector guards added (backup level_script.cpp.bak_world2)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
