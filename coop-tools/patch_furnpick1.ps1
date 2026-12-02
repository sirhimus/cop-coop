# patch_furnpick1.ps1 -- ENGINE source patch (label furnpick1): picking up furniture (F hold) works for a player of a co-op game.
# Found in the host engine log: "! invalid parent id [3236] specified" (3236 = "Sirhimus [3236] respawned as actor"). Kord's pf_hf_furniture.pickup does
# alife():create(<item section>, pos, lv, gv, actor:id()); CALifeSimulator__spawn_item2 looks the parent up in the A-Life object registry, but players
# of a co-op (FreeMP) game are server entities that are NOT in that registry, so nothing was created and the pickup failed.
# Change: when the parent is not in the registry but is a player entity of a FreeMP game, the item is given through the game server the same way the
# start kit is given (game_sv_freemp::SpawnItemToActor, now returns the spawned entity). The item is then registered in the A-Life registry like an item
# the player took from the ground, because the script reads it back right away with alife():object(id) (state of the furniture is copied to it).
# It works for ANY player id (host or client), so the same path will serve client pickups later (the host performs them).
# Files: xrGame\FreeMP\game_sv_freemp.h, xrGame\FreeMP\game_sv_freemp.cpp, xrGame\alife_simulator_script.cpp (spawn_item2, spawn_item3, spawn_ammo).
# (Build error C2662 found at the first try: ai().alife() is const, register_object needs ai().get_alife().)
# One temporary diagnostic line (marker COOP-DIAG TEMP furnpick1): "[coop-pick] item N (section) given to player P and registered".
# Remove it before the commit:  powershell -NoProfile -ExecutionPolicy Bypass -File B:\dev\cop-engine\coop-tools\patch_furnpick1.ps1 -RemoveDiag
# ASCII only, CRLF kept, every anchor must match exactly once, backups *.bak_furnpick1 next to the files. Nothing is written unless all anchors are fine.
param([switch]$RemoveDiag)
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$dir = 'B:\dev\cop-engine\engine\src\xrGame'
$hFile = Join-Path $dir 'FreeMP\game_sv_freemp.h'
$cFile = Join-Path $dir 'FreeMP\game_sv_freemp.cpp'
$sFile = Join-Path $dir 'alife_simulator_script.cpp'
$marker = 'COOP (furnpick1)'
$diagMarker = 'COOP-DIAG TEMP furnpick1'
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
        $st = Read-Text $sFile
        $rx = '(?m)^\t+Msg\([^\r\n]*' + [regex]::Escape($diagMarker) + '\r\n'
        $mm = [regex]::Matches($st, $rx)
        if ($mm.Count -eq 0) { Write-Host '[ALREADY] no furnpick1 diagnostic line in alife_simulator_script.cpp' -ForegroundColor Yellow; return }
        if ($mm.Count -ne 1) { throw "diagnostic line matched $($mm.Count) times (must be exactly 1)" }
        Copy-Item $sFile ($sFile + '.bak_furnpick1_nodiag') -Force
        Write-Text $sFile ([regex]::Replace($st, $rx, ''))
        $r = Read-Text $sFile
        $n = Count-Of $r $diagMarker
        if ($n -ne 0) { throw "check failed: diagnostic marker count $n (expected 0)" }
        $n2 = Count-Of $r $marker
        if ($n2 -ne 5) { throw "check failed: furnpick1 marker count $n2 (expected 5)" }
        Write-Host '[OK] furnpick1 diagnostic line removed from alife_simulator_script.cpp' -ForegroundColor Green
        return
    }

    # --- read everything and verify all anchors; nothing is written until all are fine ---
    $ht = Read-Text $hFile
    $ct = Read-Text $cFile
    $st = Read-Text $sFile
    $plan = @()

    # 1. game_sv_freemp.h: SpawnItemToActor returns the entity
    if ($ht.Contains($marker)) { Write-Host '[ALREADY] game_sv_freemp.h' -ForegroundColor Yellow }
    else {
        $a = Find-Anchor $ht '(?m)^\tvoid SpawnItemToActor\(u16 actorId, LPCSTR name, float condition = -1\.f, u32 ammo_rounds = 0\);' 'game_sv_freemp.h SpawnItemToActor declaration'
        $decl = "`tCSE_Abstract* SpawnItemToActor(u16 actorId, LPCSTR name, float condition = -1.f, u32 ammo_rounds = 0); // $($marker): returns the spawned server entity (null if nothing was spawned)"
        $plan += @{ File = $hFile; New = $ht.Replace($a, $decl); Expect = 1; What = 'game_sv_freemp.h (declaration)' }
    }

    # 2. game_sv_freemp.cpp: SpawnItemToActor returns the entity
    if ($ct.Contains($marker)) { Write-Host '[ALREADY] game_sv_freemp.cpp' -ForegroundColor Yellow }
    else {
        $a1 = Find-Anchor $ct '(?m)^void game_sv_freemp::SpawnItemToActor\(u16 actorId, LPCSTR name, float condition, u32 ammo_rounds\)' 'game_sv_freemp.cpp SpawnItemToActor signature'
        $a2 = Find-Anchor $ct '(?m)^\tif \(!name\) return;' 'game_sv_freemp.cpp name check'
        $a3 = Find-Anchor $ct "(?m)^\t\tMsg\(`"! \[coop\] start kit: section '%s' does not exist, skipped`", name\);\r\n\t\treturn;" 'game_sv_freemp.cpp missing section branch'
        $a4 = Find-Anchor $ct '(?m)^\tspawn_end\(E, m_server->GetServerClient\(\)->ID\);' 'game_sv_freemp.cpp spawn_end call'
        $n1 = 'CSE_Abstract* game_sv_freemp::SpawnItemToActor(u16 actorId, LPCSTR name, float condition, u32 ammo_rounds) // ' + $marker + ': returns the spawned server entity'
        $n2 = "`tif (!name) return nullptr;"
        $n3 = $a3.Substring(0, $a3.Length - 'return;'.Length) + 'return nullptr;'
        $n4 = "`treturn spawn_end(E, m_server->GetServerClient()->ID);"
        $new = $ct.Replace($a1, $n1).Replace($a2, $n2).Replace($a3, $n3).Replace($a4, $n4)
        $plan += @{ File = $cFile; New = $new; Expect = 1; What = 'game_sv_freemp.cpp (SpawnItemToActor returns the entity)' }
    }

    # 3. alife_simulator_script.cpp: include, helper, three call sites
    if ($st.Contains($marker)) { Write-Host '[ALREADY] alife_simulator_script.cpp' -ForegroundColor Yellow }
    else {
        $aInc = Find-Anchor $st '(?m)^#include "Level\.h"' 'alife_simulator_script.cpp Level.h include'
        $aFun = Find-Anchor $st '(?m)^CSE_Abstract \*CALifeSimulator__spawn_item2\t\t\(' 'alife_simulator_script.cpp spawn_item2 definition'
        $aM2  = Find-Anchor $st '(?m)^\t\tMsg\t+\("! invalid parent id \[%d\] specified",id_parent\);' 'alife_simulator_script.cpp spawn_item2 message'
        $aM3  = Find-Anchor $st '(?m)^\t\tMsg\("! invalid parent id \[%d\] specified", id_parent\);' 'alife_simulator_script.cpp spawn_item3 message'
        $aMA  = Find-Anchor $st '(?m)^\t\t\tMsg\t+\("! invalid parent id \[%d\] specified",id_parent\);' 'alife_simulator_script.cpp spawn_ammo message'
        $helper = @(
            "// $($marker): players of a co-op (FreeMP) game are server entities that are NOT in the A-Life object registry, so",
            '// alife():create(section, pos, lv, gv, player_id) printed "invalid parent id" and created nothing (pickup of furniture failed).',
            '// Give the item to the player through the game server, the way the start kit is given, and register it in the A-Life registry',
            '// like an item taken from the ground: scripts read it back at once with alife():object(id).',
            'static CSE_Abstract* coop_spawn_to_mp_actor(LPCSTR section, const Fvector& position, u32 level_vertex_id, GameGraph::_GRAPH_ID game_vertex_id, ALife::_OBJECT_ID id_parent, u32 ammo_rounds)',
            '{',
            "`tif (IsGameTypeSingle() || !Level().Server || !Level().Server->game)",
            "`t`treturn nullptr;",
            "`tgame_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game);",
            "`tif (!coop_srv)",
            "`t`treturn nullptr;",
            "`tif (!smart_cast<CSE_ALifeCreatureActor*>(Level().Server->ID_to_entity(id_parent)))",
            "`t`treturn nullptr;",
            "`tCSE_Abstract* item = coop_srv->SpawnItemToActor(id_parent, section, -1.f, ammo_rounds);",
            "`tif (!item)",
            "`t`treturn nullptr;",
            "`tCSE_ALifeDynamicObject* dynamic_item = smart_cast<CSE_ALifeDynamicObject*>(item);",
            "`tif (dynamic_item && dynamic_item->can_save() && !ai().alife().objects().object(dynamic_item->ID, true))",
            "`t{",
            "`t`tdynamic_item->m_bOnline = true;",
            "`t`tdynamic_item->m_tGraphID = game_vertex_id;",
            "`t`tdynamic_item->m_tNodeID = level_vertex_id;",
            "`t`tdynamic_item->o_Position = position;",
            "`t`tconst u16 coop_parent = dynamic_item->ID_Parent;",
            "`t`tdynamic_item->ID_Parent = 0xffff;`t// register_object walks the parent chain and the player is not in the registry",
            "`t`tai().get_alife()->register_object(dynamic_item, true); // the const alife() accessor cannot be used here",
            "`t`tdynamic_item->m_bALifeControl = true;",
            "`t`tdynamic_item->ID_Parent = coop_parent;",
            "`t`tMsg(`"* [coop-pick] item %d (%s) given to player %d and registered`", int(dynamic_item->ID), section, int(id_parent)); // $diagMarker",
            "`t}",
            "`treturn item;",
            '}',
            ''
        ) -join $nl
        $call2 = "`t`t// $($marker): a co-op player is not in the A-Life registry, give the item through the game server" + $nl +
                 "`t`tif (CSE_Abstract* coop_item = coop_spawn_to_mp_actor(section, position, level_vertex_id, game_vertex_id, id_parent, 0))" + $nl +
                 "`t`t`treturn coop_item;" + $nl
        $callA = "`t`t`t// $($marker): a co-op player is not in the A-Life registry, give the item through the game server" + $nl +
                 "`t`t`tif (CSE_Abstract* coop_item = coop_spawn_to_mp_actor(section, position, level_vertex_id, game_vertex_id, id_parent, u32(ammo_to_spawn)))" + $nl +
                 "`t`t`t`treturn coop_item;" + $nl
        $new = $st.Replace($aInc, $aInc + $nl + '#include "FreeMP/game_sv_freemp.h" // ' + $marker)
        $new = $new.Replace($aFun, $helper + $nl + $aFun)
        $new = $new.Replace($aM2, $call2 + $aM2)
        $new = $new.Replace($aM3, $call2 + $aM3)
        $new = $new.Replace($aMA, $callA + $aMA)
        $plan += @{ File = $sFile; New = $new; Expect = 5; What = 'alife_simulator_script.cpp (include, helper, 3 call sites)' }
    }

    if ($plan.Count -eq 0) { Write-Host 'furnpick1 is already fully applied, nothing to do.' -ForegroundColor Yellow; return }

    # --- write ---
    foreach ($p in $plan) {
        Copy-Item $p.File ($p.File + '.bak_furnpick1') -Force
        Write-Text $p.File $p.New
        $r = Read-Text $p.File
        $n = Count-Of $r $marker
        if ($n -ne $p.Expect) { throw "check failed in $($p.File): marker count $n (expected $($p.Expect))" }
        Write-Host "[OK] furnpick1 applied: $($p.What)" -ForegroundColor Green
    }
    Write-Host 'Next step: B:\dev\coop-out\build_xrgame.ps1 -Label furnpick1' -ForegroundColor Cyan
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
