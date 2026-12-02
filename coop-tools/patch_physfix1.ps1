# patch_physfix1.ps1 -- ENGINE source patch (label physfix1): initialise m_u8NumItems of server entities (physic objects and inventory items).
# Found with physdiag1: for every furniture object the FIRST physics state a client imports (inside the spawn packet) is (0,0,0),
# the host imports the very same zero state of its own entity. Real states arrive later from the normal updates.
# Cause (code reading, to be confirmed by the test): CSE_ALifeObjectPhysic and CSE_ALifeInventoryItem never set m_u8NumItems in their
# constructors, so a fresh entity holds random heap garbage. When it is not 0, UPDATE_Write puts the default (zero) State into the spawn packet
# and CPhysicObject::net_Spawn applies it: the object lands at (0,0,0) on every client. Whether it happens depends on the garbage, hence "sometimes".
# Change: m_u8NumItems = 0 in both constructors ("no physics state yet"); it is filled by UPDATE_Read from the real exports as before.
# Files: xrServerEntities\xrServer_Objects_ALife.cpp, xrServerEntities\xrServer_Objects_ALife_Items.cpp
# ASCII only, CRLF kept, every anchor must match exactly once, backups *.bak_physfix1 next to the files. Nothing is written unless both anchors are fine.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$dir = 'B:\dev\cop-engine\engine\src\xrServerEntities'
$marker = 'COOP (physfix1)'
function Count-Of($text, $needle) { return ([regex]::Matches($text, [regex]::Escape($needle))).Count }
try {
    $jobs = @(
        @{ File = (Join-Path $dir 'xrServer_Objects_ALife.cpp');       Rx = '(?m)^\tmass\s+= 10\.f;';    What = 'CSE_ALifeObjectPhysic constructor' },
        @{ File = (Join-Path $dir 'xrServer_Objects_ALife_Items.cpp'); Rx = '(?m)^\tfreezed\s+= false;'; What = 'CSE_ALifeInventoryItem constructor' }
    )
    $nl = "`r`n"
    $line = "`tm_u8NumItems`t`t`t`t= 0; // $($marker): was never initialised, garbage made the spawn packet carry a zero physics state (object at 0,0,0 on clients)"
    $plan = @()
    foreach ($j in $jobs) {
        if (-not (Test-Path $j.File)) { throw "missing file: $($j.File)" }
        $t = $enc.GetString([System.IO.File]::ReadAllBytes($j.File))
        if ($t.Contains($marker)) { Write-Host "[ALREADY] $($j.What): physfix1 is already there" -ForegroundColor Yellow; continue }
        $m = [regex]::Match($t, $j.Rx)
        if (-not $m.Success) { throw "anchor not found: $($j.What)" }
        $c = Count-Of $t $m.Value
        if ($c -ne 1) { throw "anchor '$($j.What)' matched $c times (must be exactly 1)" }
        $plan += @{ File = $j.File; Text = $t; Anchor = $m.Value; What = $j.What }
    }
    if ($plan.Count -eq 0) { return }
    foreach ($p in $plan) {
        Copy-Item $p.File ($p.File + '.bak_physfix1') -Force
        $new = $p.Text.Replace($p.Anchor, $p.Anchor + $nl + $line)
        [System.IO.File]::WriteAllBytes($p.File, $enc.GetBytes($new))
        $r = $enc.GetString([System.IO.File]::ReadAllBytes($p.File))
        $n = Count-Of $r $marker
        if ($n -ne 1) { throw "check failed in $($p.File): marker count $n (expected 1)" }
        Write-Host "[OK] physfix1 applied: $($p.What)" -ForegroundColor Green
    }
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
