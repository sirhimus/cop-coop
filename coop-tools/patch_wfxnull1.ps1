# patch_wfxnull1.ps1 -- fix the host fatal in CEnvironment::SetWeatherFX (access violation, read at address 0) when the surge starts.
# Cause (hypothesis, null Current[] is the most likely read): Environment().Current[0/1] are null between Invalidate() and the next frame; the host world tick
# (surge_manager:start -> level.set_weather_fx) can run in that gap. Fix in xrGame (no new DLL): before set_weather_fx / start_weather_fx_from_time select the envs
# when they are null; if the weather is still not ready, skip the effect and log one line.
# Engine: xrGame/level_script.cpp. ASCII only. Nothing is written unless EVERY anchor matches exactly once. Backup .bak_wfxnull1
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
function InsBeforeAt($s, $i, $block) {
    $eol = EolAt $s $i
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" }
    return $s.Insert($i, $blk.Replace("`n", $eol))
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
    if ((CountOf $s 'coop_wfx_env_ready') -ne 0) { throw "patch already applied?" }
    $sigA = 'bool set_weather_fx' + "`t" + '(LPCSTR weather_name)'
    $sigB = 'bool start_weather_fx_from_time' + "`t" + '(LPCSTR weather_name, float time)'
    $guard = "`tif (!coop_wfx_env_ready()) { Msg(`"! [coop] weather effect skipped: environment not ready`"); return false; } // COOP: see coop_wfx_env_ready"
    $s = GuardAfterBrace $s $sigA $guard
    $s = GuardAfterBrace $s $sigB $guard
    $helper = @(
        '// COOP: Environment().Current[] is null between CEnvironment::Invalidate() (forced weather, a client time rewind) and the next frame. The host world tick',
        '// (surge_manager:start -> set_weather_fx) can run in that gap -> null read in CEnvironment::SetWeatherFX (host fatal). Select the envs now; if the weather',
        '// is still not ready, the caller skips the effect.',
        'static bool coop_wfx_env_ready()',
        '{',
        "`tCEnvironment& e = g_pGamePersistent->Environment();",
        "`tif (e.bWFX) return true; // SetWeatherFX returns false by itself",
        "`tif (!e.Current[0] || !e.Current[1]) e.SelectEnvs(e.GetGameTime());",
        "`treturn e.Current[0] && e.Current[1] && e.CurrentWeather;",
        '}',
        ''
    ) -join "`n"
    $s = InsBeforeAt $s (Once $s $sigA) $helper
    Copy-Item $fLs ($fLs + '.bak_wfxnull1') -Force
    [System.IO.File]::WriteAllBytes($fLs, $enc.GetBytes($s))
    Write-Host "OK: set_weather_fx / start_weather_fx_from_time guarded (backup level_script.cpp.bak_wfxnull1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
