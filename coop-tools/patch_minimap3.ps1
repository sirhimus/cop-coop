# patch_minimap3.ps1 -- fixes after the minimap2 test:
#  (1) NPC dots (enemy / corpse) on the HOST mini-map: the dot was destroyed at once because the player has no A-Life entity (map_location.cpp)
#  (2) a grey dot of a dead PLAYER at once, in real time (Pda.cpp)
#  (3) "Talk" hint on enemies for a pure client (Actor.cpp + helper in map_location.cpp)
#  (4) assert add_offline_impl (alife_trader_abstract.cpp): the missing child is skipped and logged (M101)
#  (5) icon "above" of a player: the piece of the neighbour picture is cut off (configs\ui\mod_map_spots_16_coop.xml, game file, no rebuild needed for this one)
#  (6) the TEMPORARY diagnostics "COOP-MM" of patch_minimap2 are REMOVED (map_location.cpp, actor_communication.cpp)
# Engine part needs a REBUILD of xrGame.dll (label minimap3). Backups: <file>.bak_minimap3. Idempotent: a second run says [ALREADY]. -DryRun: only checks. ASCII only.
param(
    [string]$Fork  = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
    [string]$Src   = 'B:\dev\cop-engine\engine\src\xrGame',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$lat = [System.Text.Encoding]::GetEncoding(28591)    # Latin-1: every byte is kept as it is
$pending = [ordered]@{}   # path -> new text (Latin-1 view of the bytes)
$problems = 0

function Read-Lat([string]$p) { return [System.IO.File]::ReadAllText($p, $lat) }
function Count-Of([string]$txt, [string]$s) { return ([regex]::Matches($txt, [regex]::Escape($s))).Count }
function Eol([string]$txt) { if ($txt.Contains("`r`n")) { return "`r`n" } else { return "`n" } }
function Blk([string]$s, [string]$eol) { return ($s.Replace('<T>', "`t") -replace "`r?`n", $eol) }
function Edit-Once([string]$txt, [string]$old, [string]$new, [string]$tag) {
    $n = Count-Of $txt $old
    if ($n -ne 1) { throw "FAIL $tag : matches=$n (need exactly 1)" }
    Write-Host "  ok: $tag : matches=1"
    return $txt.Replace($old, $new)
}

# ---------------------------------------------------------------- C++ pieces (<T> = one tab)
$b_diag_mm = @'
// COOP: minimap2 DIAG (temporary, removed before the commit): one line in the log per change of the state of a relation dot on the mini-map
<T>{
<T><T>static xr_map<u16, u32> coop_mm_last;
<T><T>CObject* coop_o = Level().Objects.net_Find(m_objectID);
<T><T>CObject* coop_a = Level().Objects.net_Find(m_pInvOwnerActorID);
<T><T>const int coop_dy = (coop_o && coop_a) ? int((coop_o->Position().y - coop_a->Position().y) * 10.f) : 9999;
<T><T>const u32 coop_se = m_owner_se_object ? (1u | (m_owner_se_object->m_flags.test(CSE_ALifeObject::flVisibleForMap) ? 2u : 0u) | (m_owner_se_object->m_bOnline ? 4u : 0u)) : 0u;
<T><T>const bool coop_dead = strcmp(m_curr_spot_name.c_str(), "deadbody_location") == 0;
<T><T>const u32 coop_key = (u32(m_last_relation) & 7u) | (IsVisible() ? 8u : 0u) | (m_b_minimap_visible ? 16u : 0u) | (coop_se << 5) | (coop_o ? 256u : 0u) | (coop_dead ? 512u : 0u) | (abs(coop_dy) < 30 ? 1024u : 0u);
<T><T>u32& coop_prev = coop_mm_last[m_objectID];
<T><T>if (coop_prev != coop_key)
<T><T>{
<T><T><T>coop_prev = coop_key;
<T><T><T>Msg("COOP-MM id=%u spot=%s rel=%d vis=%d mini=%d se=%u obj=%d dy10=%d", (u32)m_objectID, m_curr_spot_name.c_str(), (int)m_last_relation, (int)IsVisible(), (int)m_b_minimap_visible, coop_se, (int)(coop_o != nullptr), coop_dy);
<T><T>}
<T>}
'@
$b_diag_contact = @'
// COOP: minimap2 DIAG (temporary, removed before the commit): a contact came into the radius of the PDA
<T>if (coop)
<T><T>Msg("COOP-MM contact id=%u name=%s alive=%d", (u32)pInvOwner->object_id(), pInvOwner->Name(), (int)b_alive);
'@
$b_update = @'
// COOP: minimap3. In coop the viewer of the dot is a multiplayer actor and he has NO A-Life entity. On the host the NPC have one, so the A-Life branch below always
<T>// failed (pAct == nullptr -> return false) and the dot of every NPC was destroyed at once. For such a viewer the relation is taken from the inventory owners (as on the client).
<T>const bool coop_viewer_without_alife = m_owner_se_object && !IsGameTypeSingle() && !ai().alife().objects().object(m_pInvOwnerActorID, true);
<T>if(m_owner_se_object && !coop_viewer_without_alife)
'@
$b_helper = @'
// COOP: minimap3. Is this NPC an enemy of the local player? Used by CActor for the "Talk" hint on a pure client (the flag "talk enabled" is set by scripts on the host
// only; a client has the default "enabled" and showed the hint on enemies).
bool coop_client_enemy_npc(CInventoryOwner* npc, CInventoryOwner* actor)
{
<T>if (IsGameTypeSingle() || OnServer() || !npc || !actor)
<T><T>return false;
<T>const ALife::ERelationType coop_rel = RELATION_REGISTRY().GetRelationType(npc, actor);
<T>return coop_rel == ALife::eRelationTypeEnemy || coop_rel == ALife::eRelationTypeWorstEnemy;
}
'@
$b_pda_inc = @'
#include "map_manager.h" // COOP: minimap3
'@
$b_pda = @'
<T><T>// COOP: minimap3. A player who dies while he is in the radius of the PDA gets the grey dot of a corpse at once. The PDA reports only NEW contacts: the live
<T><T>// player was skipped as a contact, and when he dies nothing new comes into the radius. NewPdaContact is idempotent here (called only when the dot is not there yet).
<T><T>if (!IsGameTypeSingle() && IsGameTypeSingleCompatible())
<T><T>{
<T><T><T>CInventoryOwner* coop_owner = H_Parent()->cast_inventory_owner();
<T><T><T>for (xr_vector<CObject*>::iterator coop_it = feel_touch.begin(); coop_owner && coop_it != feel_touch.end(); ++coop_it)
<T><T><T>{
<T><T><T><T>CActor* coop_dead = smart_cast<CActor*>(*coop_it);
<T><T><T><T>if (!coop_dead || coop_dead->getDestroy() || coop_dead->g_Alive())
<T><T><T><T><T>continue;
<T><T><T><T>if (!Level().MapManager().HasMapLocation("deadbody_location", coop_dead->ID()))
<T><T><T><T><T>coop_owner->NewPdaContact(coop_dead);
<T><T><T>}
<T><T>}
'@
$b_talk_decl = @'
bool coop_client_enemy_npc(CInventoryOwner* npc, CInventoryOwner* actor); // COOP: minimap3 (defined in map_location.cpp)
'@
$b_talk_tail = @'
 && !coop_client_enemy_npc(m_pPersonWeLookingAt, this)) // COOP: minimap3. No "Talk" hint on an enemy for a pure client (talk flags are set by scripts on the host only)
'@
$b_guard = @'
// COOP: m101. A saved child is not in the A-Life registry any more (seen on the host after a death + respawn of the player): skip it and say so, instead of the assert.
<T><T>if (!child)
<T><T>{
<T><T><T>Msg("! COOP: add_offline_impl: child [%u] of [%s][%u] is not in the A-Life registry, skipped (M101)", (u32)saved_children[i], object->name_replace(), (u32)object->ID);
<T><T><T>continue;
<T><T>}
'@

# ---------------------------------------------------------------- Part 1: engine
Write-Host '--- Part 1: engine sources ---'
foreach ($rel in @('map_location.cpp', 'actor_communication.cpp', 'Pda.cpp', 'Actor.cpp', 'alife_trader_abstract.cpp')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Src $rel))) { throw "STOP: file not found: $(Join-Path $Src $rel)" }
}

# 1. map_location.cpp: diagnostics out, host NPC dots, helper for the talk hint
$f = Join-Path $Src 'map_location.cpp'
$txt = Read-Lat $f
$has3 = $txt.Contains('COOP: minimap3')
$hasdiag = $txt.Contains('COOP-MM id=')
if ($has3 -and -not $hasdiag) { Write-Host '[ALREADY] map_location.cpp' }
elseif ($has3 -or -not $hasdiag) { throw 'STOP: map_location.cpp is in an unexpected state (half patched?); restore map_location.cpp.bak_minimap3 or send me the file state' }
else {
    $eol = Eol $txt
    $old = 'if(IsVisible() && m_b_minimap_visible)'
    $txt = Edit-Once $txt ((Blk $b_diag_mm $eol) + $eol + "`t" + $old) $old 'map_location.cpp: diagnostics removed'
    $txt = Edit-Once $txt 'if(m_owner_se_object)' (Blk $b_update $eol) 'map_location.cpp: host NPC dots'
    $old = 'void CMapLocation::HighlightSpot(bool state, const Fcolor& color)'
    $txt = Edit-Once $txt $old ((Blk $b_helper $eol) + $eol + $eol + $old) 'map_location.cpp: helper (talk hint)'
    $pending[$f] = $txt
    Write-Host '[WILL]    map_location.cpp'
}

# 2. actor_communication.cpp: diagnostics out
$f = Join-Path $Src 'actor_communication.cpp'
$txt = Read-Lat $f
if (-not $txt.Contains('COOP-MM contact')) { Write-Host '[ALREADY] actor_communication.cpp' }
else {
    $eol = Eol $txt
    $old = 'Level().MapManager().AddRelationLocation'
    $pending[$f] = Edit-Once $txt ((Blk $b_diag_contact $eol) + $eol + "`t" + $old) $old 'actor_communication.cpp: diagnostics removed'
    Write-Host '[WILL]    actor_communication.cpp'
}

# 3. Pda.cpp: a dead player gets the grey dot at once
$f = Join-Path $Src 'Pda.cpp'
$txt = Read-Lat $f
if ($txt.Contains('COOP: minimap3')) { Write-Host '[ALREADY] Pda.cpp' }
else {
    $eol = Eol $txt
    $txt = Edit-Once $txt '#include "Actor.h"' ('#include "Actor.h"' + $eol + $b_pda_inc) 'Pda.cpp: include'
    $old = 'feel_touch_update(Position(),m_fRadius);'
    $txt = Edit-Once $txt $old ($old + $eol + (Blk $b_pda $eol)) 'Pda.cpp: corpse dot of a player'
    $pending[$f] = $txt
    Write-Host '[WILL]    Pda.cpp'
}

# 4. Actor.cpp: no "Talk" hint on enemies for a pure client
$f = Join-Path $Src 'Actor.cpp'
$txt = Read-Lat $f
if ($txt.Contains('coop_client_enemy_npc')) { Write-Host '[ALREADY] Actor.cpp' }
else {
    $eol = Eol $txt
    $txt = Edit-Once $txt '#include "Actor.h"' ('#include "Actor.h"' + $eol + $b_talk_decl) 'Actor.cpp: declaration'
    $old = 'm_pPersonWeLookingAt->IsTalkEnabled() && !pEntityAlive->cast_actor())'
    $txt = Edit-Once $txt $old ($old.Substring(0, $old.Length - 1) + $b_talk_tail) 'Actor.cpp: talk hint'
    $pending[$f] = $txt
    Write-Host '[WILL]    Actor.cpp'
}

# 5. alife_trader_abstract.cpp: the assert on a missing child (M101)
$f = Join-Path $Src 'alife_trader_abstract.cpp'
$txt = Read-Lat $f
if ($txt.Contains('COOP: m101')) { Write-Host '[ALREADY] alife_trader_abstract.cpp' }
else {
    $eol = Eol $txt
    $old = 'R_ASSERT' + "`t`t`t`t" + '(child);'
    $pending[$f] = Edit-Once $txt $old (Blk $b_guard $eol) 'alife_trader_abstract.cpp: missing child'
    Write-Host '[WILL]    alife_trader_abstract.cpp'
}

# ---------------------------------------------------------------- Part 2: game file in the fork
Write-Host '--- Part 2: game file in the fork ---'
if (-not (Test-Path -LiteralPath $Fork)) { throw "STOP: the fork folder is not found: $Fork" }

function Plan-GameFile([string]$rel, [string]$text) {
    $p = Join-Path $Fork $rel
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { Write-Host "[MISSING] folder not found: $dir" -ForegroundColor Red; $script:problems++; return }
    $text = ($text -replace "`r?`n", "`n").TrimEnd() + "`n"
    if (Test-Path -LiteralPath $p) {
        if ((Read-Lat $p) -ceq $text) { Write-Host "[ALREADY] $rel"; return }
        $script:pending[$p] = $text
        Write-Host "[WILL]    $rel (the file is there with another text: replaced, backup .bak_minimap3)"
        return
    }
    $script:pending[$p] = $text
    Write-Host "[WILL]    $rel (new file)"
}

$s_spots = @'
<map_spots override="add">
    <coop_player_location hint="disable_hint"><mini_map spot="coop_player_mini_spot"/></coop_player_location>
    <coop_player_mini_spot width="13" height="15" stretch="1" alignment="c">
        <texture r="90" g="210" b="255">ui_mini_af_spot</texture>
        <texture_below r="90" g="210" b="255">ui_mini_af_spot_below</texture_below>
        <texture_above r="90" g="210" b="255" x="757" y="849" width="13" height="13">ui\ui_common</texture_above>
    </coop_player_mini_spot>
</map_spots>
'@
Plan-GameFile 'gamedata\configs\ui\mod_map_spots_16_coop.xml' $s_spots

# ---------------------------------------------------------------- write
Write-Host ''
if ($problems -gt 0) { Write-Host "STOP: $problems problem(s), nothing was written." -ForegroundColor Red; exit 1 }
if ($pending.Count -eq 0) { Write-Host 'Nothing to do (everything is already in place).' -ForegroundColor Green; exit 0 }
if ($DryRun) { Write-Host "DRY RUN: $($pending.Count) file(s) would be written. Nothing was changed." -ForegroundColor Yellow; exit 0 }
foreach ($p in $pending.Keys) {
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination "$p.bak_minimap3" -Force }
    [System.IO.File]::WriteAllText($p, $pending[$p], $lat)
    Write-Host "written: $p"
}

# ---------------------------------------------------------------- check
$bad = 0
function Need([string]$p, [string]$s, [int]$n) {
    $c = Count-Of (Read-Lat $p) $s
    if ($c -ne $n) { Write-Host "CHECK FAILED: '$s' x$c in $p (need $n)" -ForegroundColor Red; $script:bad++ }
}
Need (Join-Path $Src 'map_location.cpp') 'COOP-MM' 0
Need (Join-Path $Src 'map_location.cpp') 'coop_viewer_without_alife' 2
Need (Join-Path $Src 'map_location.cpp') 'coop_client_enemy_npc' 1
Need (Join-Path $Src 'actor_communication.cpp') 'COOP-MM' 0
Need (Join-Path $Src 'Pda.cpp') 'coop_dead->g_Alive()' 1
Need (Join-Path $Src 'Actor.cpp') 'coop_client_enemy_npc' 2
Need (Join-Path $Src 'alife_trader_abstract.cpp') 'COOP: m101' 1
Need (Join-Path $Fork 'gamedata\configs\ui\mod_map_spots_16_coop.xml') 'y="849"' 1
if ($bad -gt 0) { Write-Host "CHECK FAILED ($bad). Do not rebuild; send me the lines above." -ForegroundColor Red; exit 1 }
Write-Host 'DONE: sources patched (label minimap3) and the game file written. Now rebuild xrGame.dll (block from the chat).' -ForegroundColor Green
