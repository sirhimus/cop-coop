# patch_orders1.ps1 -- ORDERS step 1 (G4): TEMPORARY dev switch "COOP-TEMP-GUIDE".
# lz_orders creates its delivery dropboxes only when the info portion pf_guide_dialog_done exists (in solo the guide's first dialog gives it).
# The coop has no dialog system yet, so for the development of orders this switch gives the info to the A-Life entity 0 (has_alife_info reads it).
# SAFE BY DEFAULT: nothing happens unless the file userdata\logs\coop_dev_guide_info.txt exists. Every start with the file writes
# "[coop] DEV: pf_guide_dialog_done forced" to coop_lua.log. REMOVE this block when the real guide dialog (M55/C3) exists (worklist G4 stays open until then).
# Lua only (coop_actor.script in the fork). ASCII only. Nothing is written unless every anchor matches exactly once. Backup .bak_orders1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
function FindOne($lines, $pred, $what) {
    $hits = @(); for ($i = 0; $i -lt $lines.Count; $i++) { if (& $pred $lines[$i]) { $hits += $i } }
    if ($hits.Count -ne 1) { throw ($what + ": matches=" + $hits.Count + " (need 1)") }
    return $hits[0]
}
$block = @'
-- COOP-TEMP-GUIDE (TEMPORARY, worklist G4): lets the orders system (lz_orders) be developed before the guide dialog exists.
-- lz_orders creates its dropboxes only when pf_guide_dialog_done exists (in solo the guide's first dialog gives it).
-- ONLY if the switch file userdata\logs\coop_dev_guide_info.txt exists, entity 0 (has_alife_info reads it) gets that info once per run. No file = nothing happens.
local dev_guide_done = false
local function coop_dev_guide_switch()
    if dev_guide_done or alife() == nil then return end
    dev_guide_done = true
    local f = io.open(getFS():update_path("$logs$", "coop_dev_guide_info.txt"), "r")
    if not f then return end
    f:close()
    if not has_alife_info("pf_guide_dialog_done") then alife():give_info(0, "pf_guide_dialog_done") end
    coop_log("[coop] DEV: pf_guide_dialog_done forced (switch file coop_dev_guide_info.txt)")
end

'@
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $text = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($text.Contains("`r`n")) { $nl = "`r`n" }
    if ($text.Contains('COOP-TEMP-GUIDE')) { throw "patch already applied?" }
    $lines = [System.Collections.Generic.List[string]]($text -split "`r?`n", -1)
    # (b) the call at the top of coop_host_tick (bottom first)
    $iCall = FindOne $lines { param($l) $l -eq '    pcall(pf_dynamic_stashes.update)' } 'host tick first line'
    $lines.Insert($iCall + 1, '    pcall(coop_dev_guide_switch) -- COOP-TEMP-GUIDE: dev switch (off unless the switch file exists)')
    # (a) the function, before the comment block of coop_host_tick
    $iCm = FindOne $lines { param($l) $l.StartsWith('-- COOP: the solo hero (id 0) no longer goes online (engine: coop_alife_ghost_blocked)') } 'comment block of coop_host_tick'
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" }
    $blkLines = $blk.Split("`n"); $blkList = New-Object System.Collections.Generic.List[string]
    for ($k = 0; $k -lt $blkLines.Length - 1; $k++) { $blkList.Add($blkLines[$k]) }
    $blkList.Add('')
    $lines.InsertRange($iCm, $blkList)
    Copy-Item $lua ($lua + '.bak_orders1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes(($lines -join $nl)))
    Write-Host "OK: dev switch added (off by default; backup .bak_orders1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
