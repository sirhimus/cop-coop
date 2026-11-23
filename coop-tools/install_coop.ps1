# install_coop.ps1
# Copies our coop files (folder "game" next to this script) into a Chronicles of Pripyat install
# and applies the non-engine edits (apply_coop_patch.ps1). ASCII only.
# COOP: install into the game folder the launcher installed (the launcher must already be updated to the current version); start the game through the launcher.
#   powershell -ExecutionPolicy Bypass -File install_coop.ps1 -GameDir "C:\Games\CoP COOP"
# Order: 1) dry run of the edits (nothing written), 2) copy files (originals saved as *.bak_coop_pack),
#        3) apply the edits, 4) print SHA256 (first 16 chars) of the installed files and compare with the pack. If step 1 fails, nothing is copied.

param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    # COOP: also build the A-Life level spawn (copy of gamedata\spawns\all.spawn, about 100 MB). Off by default.
    [switch]$WithALife
)

$ErrorActionPreference = 'Stop'
$GameDir = $GameDir.Trim().Trim('"').TrimEnd('\')
$here  = $PSScriptRoot
$src   = Join-Path $here 'game'
$patch = Join-Path $here 'apply_coop_patch.ps1'

if (-not (Test-Path -LiteralPath (Join-Path $GameDir 'bin\xrEngine.exe'))) {
    Write-Host "STOP: bin\xrEngine.exe not found in: $GameDir" -ForegroundColor Red
    Write-Host "Give the game folder that contains the 'bin' and 'gamedata' folders."
    exit 1
}
if (-not (Test-Path -LiteralPath $src) -or -not (Test-Path -LiteralPath $patch)) {
    Write-Host "STOP: folder 'game' or apply_coop_patch.ps1 not found next to this script." -ForegroundColor Red
    exit 1
}
if (Get-Process -Name xrEngine -ErrorAction SilentlyContinue) {
    Write-Host "STOP: the game is running. Close it and run this again." -ForegroundColor Red
    exit 1
}

Write-Host "Step 1/4: checking that the edits fit this mod version (nothing is written)..."
& powershell -NoProfile -ExecutionPolicy Bypass -File $patch -GameDir $GameDir -DryRun
if ($LASTEXITCODE -ne 0) {
    Write-Host "STOP: the edits do not fit this install. Nothing was copied." -ForegroundColor Red
    exit 1
}

Write-Host "Step 2/4: copying our files..."
$files = Get-ChildItem -LiteralPath $src -Recurse -File
foreach ($f in $files) {
    $rel = $f.FullName.Substring($src.Length).TrimStart('\')
    $dst = Join-Path $GameDir $rel
    New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
    if ((Test-Path -LiteralPath $dst) -and -not (Test-Path -LiteralPath "$dst.bak_coop_pack")) {
        Copy-Item -LiteralPath $dst -Destination "$dst.bak_coop_pack"
    }
    Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    Write-Host "  copied: $rel"
}

if ($WithALife) {
    $all = Join-Path $GameDir 'gamedata\spawns\all.spawn'
    $al  = Join-Path $GameDir 'gamedata\levels\pripyat_full\alife.spawn'
    if (-not (Test-Path -LiteralPath $all)) {
        Write-Host "STOP: $all not found (start the game once from the launcher first)." -ForegroundColor Red
        exit 1
    }
    Copy-Item -LiteralPath $all -Destination $al -Force
    Write-Host "  A-Life: created gamedata\levels\pripyat_full\alife.spawn"
}

Write-Host "Step 3/4: applying the menu and F1 edits..."
& powershell -NoProfile -ExecutionPolicy Bypass -File $patch -GameDir $GameDir
if ($LASTEXITCODE -ne 0) {
    Write-Host "STOP: applying the edits failed (files were already copied; originals are *.bak_coop_pack)." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Step 4/4: checksums of the installed files (compare with FILES.txt)..."
$bad = 0
foreach ($f in $files) {
    $rel = $f.FullName.Substring($src.Length).TrimStart('\')
    $dst = Join-Path $GameDir $rel
    if (-not (Test-Path -LiteralPath $dst)) {
        Write-Host ("  MISSING          {0}" -f $rel) -ForegroundColor Red
        $bad++
        continue
    }
    $hi = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
    $hp = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
    $st = if ($hi -eq $hp) { 'OK' } else { 'DIFFERS' }
    $line = '  {0}  {1,12}  {2}  {3}' -f $hi.Substring(0, 16), (Get-Item -LiteralPath $dst).Length, $rel, $st
    if ($st -eq 'OK') { Write-Host $line } else { Write-Host $line -ForegroundColor Red; $bad++ }
}
if ($bad -gt 0) {
    Write-Host "WARNING: $bad file(s) differ from the pack or are missing." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "DONE. Start the game through the LAUNCHER (do not press the launcher hash check button, it would wipe the coop files)." -ForegroundColor Green # COOP:
exit 0
