# migrate_coop_menu138.ps1
# Moves the files of the coop menu into their own addon folder ixr_addons\zzzz_coop (with addon.init).
# Why: since dev.132 the launcher deletes the old Cord addon folder zzzzzzzzzzzzzzzzzz_pf-field-archive-menu together with its addon.init,
#      and the engine loads an addon folder only when it has addon.init (xrCore\xrAddons.cpp), so the COOP button would stop working.
# ASCII only. Only copies: nothing is deleted, a different file in the new folder is never overwritten.
#   powershell -ExecutionPolicy Bypass -File migrate_coop_menu138.ps1 -GameDir "<game folder>" -DryRun
#   powershell -ExecutionPolicy Bypass -File migrate_coop_menu138.ps1 -GameDir "<game folder>"
# -From: another folder with the same layout as the old addon folder (default: the old addon folder inside the game folder).
param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [string]$From = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $GameDir)) {
    Write-Host "STOP: game folder not found: $GameDir"
    exit 1
}

$old = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu'
if ($From -ne '') { $old = $From }
$new = Join-Path $GameDir 'ixr_addons\zzzz_coop'

$files = @(
    'scripts\ui_coop_menu.script',
    'configs\ui\ui_mm_coop.xml',
    'configs\ui\ui_mm_coop_16.xml',
    'configs\text\rus\zz_pf_coop_menu.xml',
    'configs\text\eng\zz_pf_coop_menu.xml',
    'configs\text\rus\zz_pf_coop_messages.xml',
    'configs\text\eng\zz_pf_coop_messages.xml'
)

$problems = 0
$todo = @()
foreach ($r in $files) {
    $src = Join-Path $old $r
    $dst = Join-Path $new $r
    if (-not (Test-Path -LiteralPath $src)) {
        if (Test-Path -LiteralPath $dst) {
            Write-Host "[HAVE]    $r (already in the new folder, no source)"
            continue
        }
        Write-Host "[MISSING] $r : $src"
        $problems++
        continue
    }
    if (Test-Path -LiteralPath $dst) {
        $hs = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
        $hd = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
        if ($hs -eq $hd) {
            Write-Host "[ALREADY] $r"
            continue
        }
        Write-Host "[STOP]    $r : the new folder has a DIFFERENT file (not overwritten)"
        $problems++
        continue
    }
    Write-Host "[WILL]    $r"
    $todo += $r
}

$init = Join-Path $new 'addon.init'
$needInit = -not (Test-Path -LiteralPath $init)
if ($needInit) { Write-Host '[WILL]    addon.init' } else { Write-Host '[ALREADY] addon.init' }

Write-Host ''
if ($problems -gt 0) {
    Write-Host "NOTHING CHANGED: $problems problem(s) above."
    exit 1
}
if (($todo.Count -eq 0) -and (-not $needInit)) {
    Write-Host 'Nothing to do.'
    exit 0
}
if ($DryRun) {
    Write-Host 'DRY RUN: nothing written.'
    exit 0
}

foreach ($r in $todo) {
    $dst = Join-Path $new $r
    New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $old $r) -Destination $dst
    Write-Host "[DONE]    $r"
}
if ($needInit) {
    New-Item -ItemType Directory -Path $new -Force | Out-Null
    Set-Content -LiteralPath $init -Value 'name: Chronicles of Pripyat - Co-op menu' -Encoding ASCII
    Write-Host '[DONE]    addon.init'
}
Write-Host 'DONE. The old addon folder is left as it is (without addon.init it is not loaded, so it is harmless).'
exit 0
