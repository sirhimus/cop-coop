# patch_cut_ghost_remove.ps1 -- removes the old experiment coop_try_cut_ghost (flag file coop_cut_ghost.txt) from coop_actor.script.
# The solo hero is kept offline by the engine now (coop_ghost_online 0); the experiment is obsolete (and its "release" mode left a dangling alife():actor()).
# Also removes the helper variable ghost_loop_stopped (only that experiment set it). ASCII only. Nothing is written unless every anchor matches exactly once.
# Backup .bak_cutghost_rm
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
function FindOne($lines, $pred, $what) {
    $hits = @(); for ($i = 0; $i -lt $lines.Count; $i++) { if (& $pred $lines[$i]) { $hits += $i } }
    if ($hits.Count -ne 1) { throw ($what + ": matches=" + $hits.Count + " (need 1)") }
    return $hits[0]
}
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $text = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $lines = [System.Collections.Generic.List[string]]($text -split "`r?`n", -1)

    # (a) the call in coop_host_tick (bottom first, so earlier indices stay valid)
    $iCall = FindOne $lines { param($l) $l -eq '    if ghost_loop_stopped or (not hero_online and host_init_done) then coop_solo_managers_tick() end' } 'managers tick line'
    if ($lines[$iCall + 1] -ne '    local ok, err = pcall(coop_try_cut_ghost)') { throw "unexpected line after the managers tick line" }
    if ($lines[$iCall + 2] -ne '    if not ok then coop_log("[coop] cut ghost error: " .. tostring(err)) end') { throw "unexpected second line after the managers tick line" }
    $lines.RemoveRange($iCall, 3)
    $lines.Insert($iCall, '    if not hero_online and host_init_done then coop_solo_managers_tick() end')

    # (b) the function itself
    $iFn = FindOne $lines { param($l) $l -eq 'local function coop_try_cut_ghost()' } 'function start'
    $iEnd = -1
    for ($j = $iFn + 1; $j -lt [Math]::Min($lines.Count, $iFn + 80); $j++) { if ($lines[$j] -eq 'end') { $iEnd = $j; break } }
    if ($iEnd -lt 0) { throw "function end not found" }
    $cnt = $iEnd - $iFn + 1
    if ($iEnd + 1 -lt $lines.Count -and $lines[$iEnd + 1].Trim() -eq '') { $cnt++ }
    $lines.RemoveRange($iFn, $cnt)

    # (c) the two variables and the (2) comment
    $iV1 = FindOne $lines { param($l) $l.StartsWith('local ghost_cut_done, ghost_cut_t0 = false, nil') } 'ghost_cut vars'
    $lines.RemoveAt($iV1)
    $iV2 = FindOne $lines { param($l) $l.StartsWith('local ghost_loop_stopped = false') } 'ghost_loop_stopped'
    $lines.RemoveAt($iV2)
    $iC = FindOne $lines { param($l) $l.StartsWith('-- (2) Experiment: if userdata\logs\coop_cut_ghost.txt exists') } 'experiment comment'
    $lines.RemoveAt($iC)

    $newText = ($lines -join $nl)
    foreach ($bad in @('coop_try_cut_ghost', 'ghost_cut_done', 'ghost_loop_stopped', 'coop_cut_ghost')) {
        if ($newText.Contains($bad)) { throw ("leftover reference: " + $bad) }
    }
    Copy-Item $lua ($lua + '.bak_cutghost_rm') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($newText))
    Write-Host ("OK: experiment removed (function " + $cnt + " lines, backup .bak_cutghost_rm)") -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
