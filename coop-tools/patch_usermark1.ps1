# patch_usermark1.ps1 -- engine functions for scripts: a map mark BY COORDINATES (step 5b of the personal orders: the mark of a dropbox on a client).
# Why: the host marks the box OBJECT (level.map_add_object_spot_ser). A client has no A-Life; a mark bound to an object is actual there only while the object
# is online (CMapLocation::Update: net_Find), so a far dropbox gets no mark. CMapManager::AddUserLocation (a mark with a position, no object) already exists
# and already works on a pure client (patch_mapmark1: local id range); it was only not exported to the scripts.
# Adds to level_script.cpp: coop_map_add_user_spot(spot_type, level_name, x, y, z, text) -> id (65535 = failed), coop_map_remove_user_spot(spot_type, id),
# coop_map_has_user_spot(spot_type, id) -> bool; they are registered in the level module as map_add_user_spot / map_remove_user_spot / map_has_user_spot.
# Engine: xrGame/level_script.cpp. ASCII only. Nothing is written unless BOTH anchors match exactly once. The end of line is taken from the anchor line
# (the file has mixed CRLF/LF). Backup .bak_usermark1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\level_script.cpp'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
function EolAt($t, $i) { $e = $t.IndexOf("`n", $i); if ($e -gt 0 -and $t[$e - 1] -eq "`r") { return "`r`n" }; return "`n" }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ((CountOf $s 'COOP: a map mark by coordinates') -ne 0) { throw "patch already applied? (COOP: a map mark by coordinates is in the file)" }
    $a1 = 'CMapManager* get_map_manager()'
    $a2 = 'map_has_object_spot),'
    $c1 = CountOf $s $a1; if ($c1 -ne 1) { throw ("anchor matches=" + $c1 + " (need 1): " + $a1) }
    $c2 = CountOf $s $a2; if ($c2 -ne 1) { throw ("anchor matches=" + $c2 + " (need 1): " + $a2) }

    # 1) the three def lines after the line that has the second anchor (it is the later one in the file)
    $i2 = $s.IndexOf($a2, [System.StringComparison]::Ordinal)
    $eol2 = EolAt $s $i2
    $e2 = $s.IndexOf("`n", $i2)
    if ($e2 -lt 0) { throw "no end of line after the anchor: $a2" }
    $defs = @(
        ("`t`t" + 'def("map_add_user_spot",' + "`t`t`t`t" + 'coop_map_add_user_spot),   // COOP: a map mark by coordinates (a client has no A-Life)'),
        ("`t`t" + 'def("map_remove_user_spot",' + "`t`t`t" + 'coop_map_remove_user_spot),'),
        ("`t`t" + 'def("map_has_user_spot",' + "`t`t`t`t" + 'coop_map_has_user_spot),')
    ) -join $eol2
    $s = $s.Substring(0, $e2 + 1) + $defs + $eol2 + $s.Substring($e2 + 1)

    # 2) the three functions before get_map_manager
    $i1 = $s.IndexOf($a1, [System.StringComparison]::Ordinal)
    $eol1 = EolAt $s $i1
    $block = @(
        '// COOP: a map mark by coordinates (no object needed). A pure client has no A-Life, a mark bound to an object is actual there only while the object',
        '// is online, so lz_orders puts the mark of a far dropbox by its coordinates. The id comes from AddUserLocation (a local high range on a client).',
        'u16 coop_map_add_user_spot(LPCSTR spot_type, LPCSTR level_name, float x, float y, float z, LPCSTR text)',
        '{',
        "`tFvector position;",
        "`tposition.set(x, y, z);",
        "`tCMapLocation* ml = Level().MapManager().AddUserLocation(spot_type, level_name, position);",
        "`tif (!ml)",
        "`t`treturn u16(-1);",
        "`tif (text && xr_strlen(text))",
        "`t`tml->SetHint(text);",
        "`treturn ml->ObjectID();",
        '}',
        '',
        'void coop_map_remove_user_spot(LPCSTR spot_type, u16 id)',
        '{',
        "`tLevel().MapManager().RemoveMapLocation(spot_type, id);",
        '}',
        '',
        'bool coop_map_has_user_spot(LPCSTR spot_type, u16 id)',
        '{',
        "`treturn Level().MapManager().HasMapLocation(spot_type, id);",
        '}'
    ) -join $eol1
    $s = $s.Substring(0, $i1) + $block + $eol1 + $eol1 + $s.Substring($i1)

    Copy-Item $f ($f + '.bak_usermark1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: level.map_add_user_spot / map_remove_user_spot / map_has_user_spot added (backup level_script.cpp.bak_usermark1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
