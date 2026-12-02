# patch_furnpose2.ps1 -- ENGINE source patch (label furnpose2): a hand move (R-edit) of furniture on a client is not undone any more.
# Cause (confirmed by the client log of physdiag1): on a client CPhysicObject::UpdateCL calls Interpolate(), which every frame forces the physics
# shell to the FRONT state of the queue of states received from the host, while the object processing is active. An object that received only ONE
# state (e.g. id 6656: one "import" line, no "Deactivating" line) keeps a queue of size 1 and stays active for good, so the move done by
# set_editor_transform is overwritten on the next frame. Objects with 2+ states finish the interpolation, get deactivated and keep the move.
# Change: new CPhysicObject::coop_drop_net_states() clears the queue and stops the processing (a new state from the host would activate the object
# again in net_Import as usual). The client branch of script_game_object.cpp::set_editor_transform calls it after the move.
# Files: xrGame\PhysicObject.h, xrGame\PhysicObject.cpp, xrGame\script_game_object.cpp
# The script ALSO removes the temporary physdiag1 diagnostics: if PhysicObject.cpp still contains them it is first restored from
# PhysicObject.cpp.bak_physdiag1 (checked: the backup is the clean file and the current file differs from it only by those two blocks).
# It adds ONE temporary diagnostic line (marker COOP-DIAG TEMP furnpose2) that logs "[coop-ph] drop_net_states id=.. queue=.. activated=.." on the client.
# Remove it before the commit with:  & B:\dev\cop-engine\coop-tools\patch_furnpose2.ps1 -RemoveDiag
# ASCII only, CRLF kept, every anchor must match exactly once, backups *.bak_furnpose2 next to the files. Nothing is written unless all anchors are fine.
param([switch]$RemoveDiag)
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$dir = 'B:\dev\cop-engine\engine\src\xrGame'
$hFile = Join-Path $dir 'PhysicObject.h'
$cFile = Join-Path $dir 'PhysicObject.cpp'
$sFile = Join-Path $dir 'script_game_object.cpp'
$marker = 'COOP (furnpose2)'
$diagMarker = 'COOP-DIAG TEMP furnpose2'
$nl = "`r`n"
function Read-Text($path) { return $enc.GetString([System.IO.File]::ReadAllBytes($path)) }
function Write-Text($path, $text) { [System.IO.File]::WriteAllBytes($path, $enc.GetBytes($text)) }
function Count-Of($text, $needle) { return ([regex]::Matches($text, [regex]::Escape($needle))).Count }
function Find-Anchor($text, $rx, $what) {
    $m = [regex]::Match($text, $rx)
    if (-not $m.Success) { throw "anchor not found: $what" }
    $anchor = $m.Value
    $c = Count-Of $text $anchor
    if ($c -ne 1) { throw "anchor '$what' matched $c times (must be exactly 1)" }
    return $anchor
}
try {
    foreach ($f in @($hFile, $cFile, $sFile)) { if (-not (Test-Path $f)) { throw "missing file: $f" } }

    if ($RemoveDiag) {
        $ct = Read-Text $cFile
        $rx = '(?m)^\t[^\r\n]*' + [regex]::Escape($diagMarker) + '\r\n'
        $mm = [regex]::Matches($ct, $rx)
        if ($mm.Count -eq 0) { Write-Host '[ALREADY] no furnpose2 diagnostic line in PhysicObject.cpp' -ForegroundColor Yellow; return }
        if ($mm.Count -ne 1) { throw "diagnostic line matched $($mm.Count) times (must be exactly 1)" }
        Copy-Item $cFile ($cFile + '.bak_furnpose2_nodiag') -Force
        Write-Text $cFile ([regex]::Replace($ct, $rx, ''))
        $r = Read-Text $cFile
        $n = Count-Of $r $diagMarker
        if ($n -ne 0) { throw "check failed: diagnostic marker count $n (expected 0)" }
        $n2 = Count-Of $r $marker
        if ($n2 -ne 1) { throw "check failed: furnpose2 marker count $n2 (expected 1)" }
        Write-Host '[OK] furnpose2 diagnostic line removed from PhysicObject.cpp' -ForegroundColor Green
        return
    }

    # --- read everything and decide what to do; nothing is written until all anchors are verified ---
    $ct = Read-Text $cFile
    $ht = Read-Text $hFile
    $st = Read-Text $sFile
    $restore = $false
    $bakDiag = $cFile + '.bak_physdiag1'
    if ($ct.Contains('COOP-DIAG TEMP physdiag1')) {
        if (-not (Test-Path $bakDiag)) { throw 'PhysicObject.cpp has physdiag1 diagnostics but PhysicObject.cpp.bak_physdiag1 is missing' }
        $bt = Read-Text $bakDiag
        if ($bt.Contains('physdiag1')) { throw 'PhysicObject.cpp.bak_physdiag1 itself contains physdiag1, refusing to restore from it' }
        $ct = $bt
        $restore = $true
    }
    $plan = @()

    # 1. PhysicObject.h: declaration
    if ($ht.Contains($marker)) { Write-Host '[ALREADY] PhysicObject.h' -ForegroundColor Yellow }
    else {
        $a = Find-Anchor $ht '(?m)^\tvirtual[ \t]+void[ \t]+Interpolate\(\);' 'PhysicObject.h Interpolate declaration'
        $decl = $nl + "`t`t`t`tvoid`t`t`t`t`t`t`tcoop_drop_net_states`t`t`t`t();`t// $($marker): a client moved this object by hand, forget the stale host states so Interpolate() cannot pull it back"
        $plan += @{ File = $hFile; New = $ht.Replace($a, $a + $decl); Expect = 1; What = 'PhysicObject.h (declaration)' }
    }

    # 2. PhysicObject.cpp: definition (put right before interpolate_states)
    if ($ct.Contains($marker)) { Write-Host '[ALREADY] PhysicObject.cpp' -ForegroundColor Yellow }
    else {
        $a = Find-Anchor $ct '(?m)^float CPhysicObject::interpolate_states\(' 'PhysicObject.cpp interpolate_states definition'
        $body = @(
            "// $($marker): a client moved this object by hand (script set_editor_transform).",
            '// Interpolate() pulls a physic object to the last state received from the host on every UpdateCL while',
            '// its processing is active. An object that got only ONE state keeps a queue of size 1 and stays active',
            '// for good, so the hand move was undone on the next frame. Forget the old states and stop the processing;',
            '// a new state from the host (if any) activates the object again in net_Import as usual.',
            'void CPhysicObject::coop_drop_net_states()',
            '{',
            "`tif (m_net_updateData && !m_net_updateData->NET_IItem.empty()) Msg(`"* [coop-ph] drop_net_states id=%d queue=%d activated=%d`", int(ID()), int(m_net_updateData->NET_IItem.size()), m_activated ? 1 : 0); // $diagMarker",
            "`tif (m_net_updateData)",
            "`t`tm_net_updateData->NET_IItem.clear();",
            "`tif (m_activated)",
            "`t{",
            "`t`tprocessing_deactivate();",
            "`t`tm_activated = false;",
            "`t}",
            '}',
            ''
        ) -join $nl
        $plan += @{ File = $cFile; New = $ct.Replace($a, $body + $nl + $a); Expect = 1; What = 'PhysicObject.cpp (coop_drop_net_states)'; Restore = $restore }
    }

    # 3. script_game_object.cpp: include + call at the end of set_editor_transform
    if ($st.Contains($marker)) { Write-Host '[ALREADY] script_game_object.cpp' -ForegroundColor Yellow }
    else {
        $aInc = Find-Anchor $st '(?m)^#include "InventoryBox\.h"' 'script_game_object.cpp InventoryBox include'
        $aCall = Find-Anchor $st '(?m)^    obj\.spatial_move\(\);\r\n    if \(server\) // COOP \(furnpose1\)' 'script_game_object.cpp end of set_editor_transform'
        $prefix = '    obj.spatial_move();' + $nl
        if (-not $aCall.StartsWith($prefix)) { throw 'internal: call anchor prefix mismatch' }
        $rest = $aCall.Substring($prefix.Length)
        $callLines = @(
            "    if (!server) // $($marker): client - forget the stale host physics states of this object, or Interpolate() pulls it back to the old place",
            '    {',
            '        if (CPhysicObject* coop_phys = obj.cast_physics_object())',
            '            coop_phys->coop_drop_net_states();',
            '    }'
        ) -join $nl
        $new = $st.Replace($aInc, $aInc + $nl + '#include "PhysicObject.h" // ' + $marker)
        $new = $new.Replace($aCall, $prefix + $callLines + $nl + $rest)
        $plan += @{ File = $sFile; New = $new; Expect = 2; What = 'script_game_object.cpp (include + call)' }
    }

    if ($plan.Count -eq 0) { Write-Host 'furnpose2 is already fully applied, nothing to do.' -ForegroundColor Yellow; return }

    # --- write ---
    foreach ($p in $plan) {
        if ($p.Restore) { Copy-Item $bakDiag ($p.File + '.bak_furnpose2') -Force }
        else { Copy-Item $p.File ($p.File + '.bak_furnpose2') -Force }
        Write-Text $p.File $p.New
        $r = Read-Text $p.File
        $n = Count-Of $r $marker
        if ($n -ne $p.Expect) { throw "check failed in $($p.File): marker count $n (expected $($p.Expect))" }
        Write-Host "[OK] furnpose2 applied: $($p.What)" -ForegroundColor Green
    }
    $final = Read-Text $cFile
    if ($final.Contains('physdiag1')) { throw 'check failed: PhysicObject.cpp still contains physdiag1' }
    if ($restore) { Write-Host '[OK] temporary physdiag1 diagnostics are gone from PhysicObject.cpp' -ForegroundColor Green }
    Write-Host 'Next step: B:\dev\coop-out\build_xrgame.ps1 -Label furnpose2' -ForegroundColor Cyan
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
