# patch_furnpose1.ps1 -- ENGINE source patch (label furnpose1): set_editor_transform may also run on a pure client (H4, furniture edit sync).
# Problem: R-edit of placed furniture moves only the host; the host announces the new place (Lua, coop_furn.script) and the client has to move its local copy.
# Until now set_editor_transform refused to run without A-Life (ai().get_alife() == nullptr on a client) and always wrote the server record.
# Change (script_game_object.cpp, 2 places): in a non-single game a client without A-Life moves only its local copy (shell, XFORM, spatial);
# the server record is touched only when it exists (host). Solo and host behave exactly as before.
# ASCII only, CRLF kept, every anchor must match exactly once, backup script_game_object.cpp.bak_furnpose1 next to the file.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\script_game_object.cpp'
$marker = 'COOP (furnpose1)'
function Count-Of($text, $needle) { return ([regex]::Matches($text, [regex]::Escape($needle))).Count }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $t = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ($t.Contains($marker)) {
        Write-Host "[ALREADY] furnpose1 is already in the sources, nothing to do" -ForegroundColor Yellow
        return
    }
    $nl = "`r`n"

    $old1 = @(
        '        !(obj.SpatialComponent->spatial.type & STYPE_FURNITURE) || !ai().get_alife())',
        '        return false;',
        '    CSE_ALifeDynamicObject* server = ai().alife().objects().object(obj.ID(), true);',
        '    if (!server || server->ID_Parent != u16(-1)) return false;',
        '    if (CInventoryBox* box = obj.cast_inventory_box())',
        '        if (!box->IsEmpty() || !server->children.empty()) return false;'
    ) -join $nl
    $new1 = @(
        '        !(obj.SpatialComponent->spatial.type & STYPE_FURNITURE) ||',
        '        (!ai().get_alife() && IsGameTypeSingle())) // COOP (furnpose1): a pure client of a co-op game has no A-Life, it moves only its local copy',
        '        return false;',
        '    CSE_ALifeDynamicObject* server = nullptr; // COOP (furnpose1): null on a client (the server record belongs to the host)',
        '    if (ai().get_alife())',
        '    {',
        '        server = ai().alife().objects().object(obj.ID(), true);',
        '        if (!server || server->ID_Parent != u16(-1)) return false;',
        '    }',
        '    if (CInventoryBox* box = obj.cast_inventory_box())',
        '        if (!box->IsEmpty() || (server && !server->children.empty())) return false;'
    ) -join $nl

    $old2 = @(
        '    server->o_Position.set(position);',
        '    server->o_Angle.set(rotation);',
        '    return true;'
    ) -join $nl
    $new2 = @(
        '    if (server) // COOP (furnpose1): the server record exists only on the host',
        '    {',
        '        server->o_Position.set(position);',
        '        server->o_Angle.set(rotation);',
        '    }',
        '    return true;'
    ) -join $nl

    foreach ($p in @(@('condition and server lookup', $old1), @('server record write', $old2))) {
        $c = Count-Of $t $p[1]
        if ($c -ne 1) { throw "anchor '$($p[0])' matched $c times (must be exactly 1)" }
    }

    Copy-Item $f ($f + '.bak_furnpose1') -Force
    $t = $t.Replace($old1, $new1).Replace($old2, $new2)
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($t))

    $r = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    $n = Count-Of $r $marker
    if ($n -ne 3) { throw "check failed: marker count $n (expected 3)" }
    Write-Host "[OK] furnpose1 applied: script_game_object.cpp (set_editor_transform: client branch, server record only on the host)" -ForegroundColor Green
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
