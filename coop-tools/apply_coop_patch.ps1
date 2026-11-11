# apply_coop_patch.ps1
# Applies the NON-ENGINE coop edits to a Chronicles of Pripyat IX-Ray install.
# It contains no files of the mod itself: it only finds lines and edits them.
# ASCII only. Safe to re-run: edits that are already applied are detected and skipped.
# All edits are planned first; if any check fails, NOTHING is written.
#
# Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat" -DryRun
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat"
# -DryRun only reports what would change.
# Backups: <file>.bak_coop (created once, the first original is never overwritten).

param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)   # Latin-1: byte-for-byte, files are not all UTF-8

if (-not (Test-Path -LiteralPath $GameDir)) {
    Write-Host "STOP: game folder not found: $GameDir"
    exit 1
}

$addon   = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu'
$menuScr = Join-Path $addon 'scripts\ui_main_menu.script'
$xml1    = Join-Path $addon 'configs\ui\ui_mm_main.xml'
$xml2    = Join-Path $addon 'configs\ui\ui_mm_main_16.xml'

$pending  = @{}      # file path -> new text (already includes all planned edits for that file)
$problems = 0

function Get-CurrentText([string]$file) {
    if ($pending.ContainsKey($file)) { return $pending[$file] }
    return $enc.GetString([System.IO.File]::ReadAllBytes($file))
}

# Edit by regex: exactly one match required. $marker = text that exists only after our edit.
function Plan-Regex([string]$file, [string]$label, [string]$marker, [string]$re, [string]$rep) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) {
        Write-Host "[ALREADY] $label"
        return
    }
    $n = [regex]::Matches($text, $re).Count
    if ($n -ne 1) {
        Write-Host "[STOP]    $label : pattern matched $n times (expected 1)"
        $script:problems++
        return
    }
    $pending[$file] = [regex]::Replace($text, $re, $rep)
    Write-Host "[WILL]    $label"
}

# Edit 3: remove the btn_quit line inside the menu_main_mm block (and only there).
# No XML comment is added inside the block: the engine reads nodes by index.
function Plan-XmlQuit([string]$file, [string]$label) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text    = Get-CurrentText $file
    $blockRe = [regex]::new('<menu_main_mm\b.*?</menu_main_mm>', 'Singleline')
    $lineRe  = [regex]::new('[ \t]*<btn name="btn_quit"[^>]*/>[ \t]*\r?\n')
    $blocks  = $blockRe.Matches($text)
    if ($blocks.Count -ne 1) {
        Write-Host "[STOP]    $label : menu_main_mm blocks = $($blocks.Count) (expected 1)"
        $script:problems++
        return
    }
    $lines = $lineRe.Matches($blocks[0].Value)
    if ($lines.Count -eq 0) {
        Write-Host "[ALREADY] $label"
        return
    }
    if ($lines.Count -ne 1) {
        Write-Host "[STOP]    $label : btn_quit lines in block = $($lines.Count) (expected 1)"
        $script:problems++
        return
    }
    $newBlock = $lineRe.Replace($blocks[0].Value, '')
    $pending[$file] = $text.Replace($blocks[0].Value, $newBlock)
    Write-Host "[WILL]    $label"
}

# ---- Edit 1: no startup artwork behind the Esc menu when a level is loaded ----
Plan-Regex $menuScr 'ui_main_menu.script: no startup artwork in a loaded session' `
    'COOP: no startup artwork' `
    '([ \t]*)(if alife\(\) == nil)( then\s*xml:InitStatic\("startup_background", self\))' `
    ('${1}-- COOP: no startup artwork when a level is loaded (coop session)' + "`r`n" + '${1}${2} and not (level.present and level.present())${3}')

# ---- Edit 2: one hover zone less in a loaded session (Esc menu has 3 buttons) ----
Plan-Regex $menuScr 'ui_main_menu.script: 3 hover zones in a loaded session' `
    'COOP: one hover zone less' `
    '([ \t]*)for index = 1, 4( do\s*\r?\n\s*local hit = xml:InitStatic\("main_hover_hit_")' `
    ('${1}-- COOP: one hover zone less when a level is loaded (coop Esc menu has 3 buttons)' + "`r`n" + '${1}for index = 1, ((level.present and level.present()) and 3 or 4)${2}')

# ---- Edit 3: remove the duplicate EXIT button from the in-game menu list ----
Plan-XmlQuit $xml1 'ui_mm_main.xml: no btn_quit in menu_main_mm'
Plan-XmlQuit $xml2 'ui_mm_main_16.xml: no btn_quit in menu_main_mm'

Write-Host ''
if ($problems -gt 0) {
    Write-Host "NOTHING CHANGED: $problems problem(s) above. Wrong mod version or files already edited by hand?"
    exit 1
}
if ($pending.Count -eq 0) {
    Write-Host 'Nothing to do: every edit is already applied.'
    exit 0
}
if ($DryRun) {
    Write-Host "DRY RUN: $($pending.Count) file(s) would be changed, nothing written."
    exit 0
}

foreach ($f in @($pending.Keys)) {
    $bak = "$f.bak_coop"
    if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $f -Destination $bak }
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($pending[$f]))
    Write-Host "[DONE]    $f"
}
Write-Host ''
Write-Host "DONE: $($pending.Count) file(s) patched. Backups: *.bak_coop next to each file."
exit 0
