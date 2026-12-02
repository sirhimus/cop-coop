# patch_furn_lua1.ps1 -- LUA part of furnpose1 (furniture edit sync, H4). No rebuild needed. ASCII only. Game closed.
# Copies coop_furn.script (lies next to this file, or in .\scripts) into <GameDir>\gamedata\scripts and adds ONE call
# to coop_actor.script (marked COOP). Backup of coop_actor.script goes to BackupDir.
# Run on the host PC (defaults) and on the laptop:  -GameDir "<game folder>"
param(
    [string]$GameDir = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
    [string]$BackupDir = ''
)
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
try {
    $scripts = Join-Path $GameDir 'gamedata\scripts'
    $target = Join-Path $scripts 'coop_actor.script'
    if (-not (Test-Path $target)) { throw "coop_actor.script not found: $target" }
    $srcFile = Join-Path $PSScriptRoot 'coop_furn.script'
    if (-not (Test-Path $srcFile)) { $srcFile = Join-Path $PSScriptRoot 'scripts\coop_furn.script' }
    if (-not (Test-Path $srcFile)) { throw "coop_furn.script not found next to this script" }
    if ($BackupDir -eq '') {
        if (Test-Path 'B:\dev') { $BackupDir = 'B:\dev\coop-backups' } else { $BackupDir = Join-Path $env:USERPROFILE 'coop-backups' }
    }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null

    $t = $enc.GetString([System.IO.File]::ReadAllBytes($target))
    $anchor = 'coop_client_surge_tick() -- COOP: surge effects on the client (3a)'
    $call = 'pcall(function() coop_furn.tick() end) -- COOP: H4 furniture edit sync (furnpose1)'
    $nl = "`n"
    if ($t.Contains("`r`n")) { $nl = "`r`n" }

    if ($t.Contains('coop_furn.tick()')) {
        Write-Host "[ALREADY] coop_actor.script already calls coop_furn.tick()" -ForegroundColor Yellow
    }
    else {
        $c = ([regex]::Matches($t, [regex]::Escape($anchor))).Count
        if ($c -ne 1) { throw "anchor matched $c times (must be exactly 1): $anchor" }
        Copy-Item $target (Join-Path $BackupDir 'coop_actor.script.bak_furn1') -Force
        $t = $t.Replace($anchor, $anchor + $nl + '    ' + $call)
        [System.IO.File]::WriteAllBytes($target, $enc.GetBytes($t))
        $r = $enc.GetString([System.IO.File]::ReadAllBytes($target))
        $n = ([regex]::Matches($r, [regex]::Escape('coop_furn.tick()'))).Count
        if ($n -ne 1) { throw "check failed: coop_furn.tick() count $n (expected 1)" }
        Write-Host "[OK] coop_actor.script: one call added (backup in $BackupDir)" -ForegroundColor Green
    }

    Copy-Item $srcFile (Join-Path $scripts 'coop_furn.script') -Force
    Write-Host "[OK] coop_furn.script copied to $scripts" -ForegroundColor Green
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
