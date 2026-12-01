# patch_minimap2.ps1 -- (1) ICON of the other live players on the mini-map (arrows when above / below), (2) smooth size of the nicks (11 fonts, 1 px per step),
# (3) TEMPORARY DIAGNOSTICS of the NPC dots on the mini-map (lines "COOP-MM" in the log; removed in the next step).
# Part 1 (ENGINE, needs a REBUILD of xrGame.dll, label minimap2): Actor_Network.cpp (icon is added when a player spawns), Actor.cpp (icon removed on death + nick size steps),
#          map_location.cpp and actor_communication.cpp (diagnostic lines). Backups: <file>.bak_minimap2
# Part 2 (GAME FILES in the fork, no rebuild): configs\ui\mod_map_spots_16_coop.xml (new), configs\mod_system_coop_fonts.ltx (replaced). Backups: <file>.bak_minimap2
# Part 3 (TOOLS): coop-tools\make_coop_pack.ps1 gets the new xml file in its list. Backup: .bak_minimap2
# Idempotent: a second run says [ALREADY]. -DryRun: only checks and shows what would be done. ASCII only.
param(
    [string]$Fork  = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
    [string]$Src   = 'B:\dev\cop-engine\engine\src\xrGame',
    [string]$Tools = 'B:\dev\cop-engine\coop-tools',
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
$b_spawn = @'
<T><T><T>// COOP: minimap2. Every OTHER live player gets an icon on the mini-map (arrows when he is above / below you). The local player is the centre of the mini-map himself.
<T><T><T>// The spot type is in configs\ui\mod_map_spots_16_coop.xml; without that file nothing is added (an unknown spot type would be a fatal error).
<T><T><T>static const bool coop_player_spot_installed = !!FS.exist("$game_config$", "ui\\mod_map_spots_16_coop.xml");
<T><T><T>if (!IsGameTypeSingle() && this != g_actor && coop_player_spot_installed)
<T><T><T><T>Level().MapManager().AddMapLocation("coop_player_location", ID());
'@
$b_die = @'
<T><T>Level().MapManager().RemoveMapLocation("coop_player_location", ID()); // COOP: minimap2
'@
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

# ---------------------------------------------------------------- Part 1: engine
Write-Host '--- Part 1: engine sources ---'
foreach ($rel in @('Actor_Network.cpp', 'Actor.cpp', 'map_location.cpp', 'actor_communication.cpp')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Src $rel))) { throw "STOP: file not found: $(Join-Path $Src $rel)" }
}

# 1. Actor_Network.cpp: the icon is added when another live player spawns
$f = Join-Path $Src 'Actor_Network.cpp'
$txt = Read-Lat $f
if ($txt.Contains('coop_player_location')) { Write-Host '[ALREADY] Actor_Network.cpp' }
else {
    $eol = Eol $txt
    $old = 'Level().MapManager().AddMapLocation("actor_location_p",ID());'
    $pending[$f] = Edit-Once $txt $old ($old + $eol + (Blk $b_spawn $eol)) 'Actor_Network.cpp: icon of a player'
    Write-Host '[WILL]    Actor_Network.cpp'
}

# 2. Actor.cpp: the icon is removed on death + the nick size by 1 px steps
$f = Join-Path $Src 'Actor.cpp'
$txt = Read-Lat $f
$has1 = $txt.Contains('coop_player_location')
$has2 = $txt.Contains('coop_nick_s%d')
if ($has1 -and $has2) { Write-Host '[ALREADY] Actor.cpp' }
elseif ($has1 -or $has2) { throw 'STOP: Actor.cpp is HALF patched (minimap2); restore Actor.cpp.bak_minimap2 and run again' }
else {
    $eol = Eol $txt
    $old = 'Level().MapManager().RemoveMapLocation("actor_location_p", ID());'
    $txt = Edit-Once $txt $old ($old + $eol + (Blk $b_die $eol)) 'Actor.cpp: icon removed on death'
    $old = 'static LPCSTR names[4] = { "coop_nick_100", "coop_nick_80", "coop_nick_65", "coop_nick_50" };'
    $new = 'string32 coop_nick_name; xr_sprintf(coop_nick_name, "coop_nick_s%d", 20 - step); // COOP: nametags2 (11 fonts, 20 .. 10 px, 1 px per step)'
    $txt = Edit-Once $txt $old $new 'Actor.cpp: font name'
    $txt = Edit-Once $txt 'LPCSTR name = names[step];' 'LPCSTR name = coop_nick_name;' 'Actor.cpp: font name 2'
    $old = 'const int step = scale > 0.90f ? 0 : (scale > 0.725f ? 1 : (scale > 0.575f ? 2 : 3));'
    $new = 'const int step = _min(_max(iFloor((1.f - scale) * 20.f + 0.5f), 0), 10); // COOP: nametags2: scale 1.0 .. 0.5 -> step 0 .. 10'
    $txt = Edit-Once $txt $old $new 'Actor.cpp: step'
    $txt = Edit-Once $txt '// Size: 100% .. 50% (four fonts).' '// Size: 100% .. 50% (eleven fonts, 20 .. 10 px).' 'Actor.cpp: comment'
    $pending[$f] = $txt
    Write-Host '[WILL]    Actor.cpp'
}

# 3. map_location.cpp: DIAGNOSTICS of the relation dots (temporary)
$f = Join-Path $Src 'map_location.cpp'
$txt = Read-Lat $f
if ($txt.Contains('COOP-MM id=')) { Write-Host '[ALREADY] map_location.cpp' }
else {
    $eol = Eol $txt
    $old = 'if(IsVisible() && m_b_minimap_visible)'
    $pending[$f] = Edit-Once $txt $old ((Blk $b_diag_mm $eol) + $eol + "`t" + $old) 'map_location.cpp: diagnostics'
    Write-Host '[WILL]    map_location.cpp'
}

# 4. actor_communication.cpp: DIAGNOSTICS of the contacts (temporary)
$f = Join-Path $Src 'actor_communication.cpp'
$txt = Read-Lat $f
if ($txt.Contains('COOP-MM contact')) { Write-Host '[ALREADY] actor_communication.cpp' }
else {
    $eol = Eol $txt
    $old = 'Level().MapManager().AddRelationLocation'
    $pending[$f] = Edit-Once $txt $old ((Blk $b_diag_contact $eol) + $eol + "`t" + $old) 'actor_communication.cpp: diagnostics'
    Write-Host '[WILL]    actor_communication.cpp'
}

# ---------------------------------------------------------------- Part 2: game files
Write-Host '--- Part 2: game files in the fork ---'
if (-not (Test-Path -LiteralPath $Fork)) { throw "STOP: the fork folder is not found: $Fork" }

function Plan-GameFile([string]$rel, [string]$text) {
    $p = Join-Path $Fork $rel
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { Write-Host "[MISSING] folder not found: $dir" -ForegroundColor Red; $script:problems++; return }
    $text = ($text -replace "`r?`n", "`n").TrimEnd() + "`n"
    if (Test-Path -LiteralPath $p) {
        if ((Read-Lat $p) -ceq $text) { Write-Host "[ALREADY] $rel"; return }
        $script:pending[$p] = $text
        Write-Host "[WILL]    $rel (the file is there with another text: replaced, backup .bak_minimap2)"
        return
    }
    $script:pending[$p] = $text
    Write-Host "[WILL]    $rel (new file)"
}

$s_spots = @'
<?xml version="1.0" encoding="utf-8"?>
<!-- COOP: minimap2. Icon of another LIVE player on the mini-map (the arrows show when he is above / below you). Added by patch_minimap2.ps1.
     Texture ui_mini_af_spot (+ _above / _below) is from ui_common; the tint r g b below is the colour of the icon. -->
<map_spots override="add">
    <coop_player_location hint="disable_hint">
        <mini_map spot="coop_player_mini_spot"/>
    </coop_player_location>
    <coop_player_mini_spot width="13" height="15" stretch="1" alignment="c">
        <texture r="90" g="210" b="255">ui_mini_af_spot</texture>
        <texture_below r="90" g="210" b="255">ui_mini_af_spot_below</texture_below>
        <texture_above r="90" g="210" b="255">ui_mini_af_spot_above</texture_above>
    </coop_player_mini_spot>
</map_spots>
'@
$s_fonts = @'
; COOP: fonts of the nicks above the heads of the other players (coop_render_nametags in Actor.cpp). Fonts are bitmaps of a fixed size,
; so the size of a nick goes by 1 px steps: 11 fonts, 20 px (100%) .. 10 px (50%). (nametags2; before it were 4 steps.)
; If this file is not installed, the game uses the font arial_14 for every step.

[coop_nick_s20]:font_condensed
size = 20
letter_spacing = 0.3

[coop_nick_s19]:font_condensed
size = 19
letter_spacing = 0.28

[coop_nick_s18]:font_condensed
size = 18
letter_spacing = 0.26

[coop_nick_s17]:font_condensed
size = 17
letter_spacing = 0.24

[coop_nick_s16]:font_condensed
size = 16
letter_spacing = 0.22

[coop_nick_s15]:font_condensed
size = 15
letter_spacing = 0.2

[coop_nick_s14]:font_condensed
size = 14
letter_spacing = 0.18

[coop_nick_s13]:font_condensed
size = 13
letter_spacing = 0.16

[coop_nick_s12]:font_condensed
size = 12
letter_spacing = 0.14

[coop_nick_s11]:font_condensed
size = 11
letter_spacing = 0.12

[coop_nick_s10]:font_condensed
size = 10
letter_spacing = 0.1
'@
Plan-GameFile 'gamedata\configs\ui\mod_map_spots_16_coop.xml' $s_spots
Plan-GameFile 'gamedata\configs\mod_system_coop_fonts.ltx' $s_fonts

# ---------------------------------------------------------------- Part 3: the pack list
Write-Host '--- Part 3: coop-tools\make_coop_pack.ps1 ---'
$f = Join-Path $Tools 'make_coop_pack.ps1'
if (-not (Test-Path -LiteralPath $f)) { throw "STOP: file not found: $f" }
$txt = Read-Lat $f
if ($txt.Contains('mod_map_spots_16_coop.xml')) { Write-Host '[ALREADY] make_coop_pack.ps1' }
else {
    $eol = Eol $txt
    $q = [string][char]39
    $old = '    ' + $q + 'gamedata\configs\mod_script_zz_coop_options.ltx' + $q + ','
    $new = $old + $eol + '    # COOP: icon of the other players on the mini-map (patch_minimap2.ps1)' + $eol + '    ' + $q + 'gamedata\configs\ui\mod_map_spots_16_coop.xml' + $q + ','
    $pending[$f] = Edit-Once $txt $old $new 'make_coop_pack.ps1: the list'
    Write-Host '[WILL]    make_coop_pack.ps1'
}

# ---------------------------------------------------------------- write
Write-Host ''
if ($problems -gt 0) { Write-Host "STOP: $problems problem(s), nothing was written." -ForegroundColor Red; exit 1 }
if ($pending.Count -eq 0) { Write-Host 'Nothing to do (everything is already in place).' -ForegroundColor Green; exit 0 }
if ($DryRun) { Write-Host "DRY RUN: $($pending.Count) file(s) would be written. Nothing was changed." -ForegroundColor Yellow; exit 0 }
foreach ($p in $pending.Keys) {
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination "$p.bak_minimap2" -Force }
    [System.IO.File]::WriteAllText($p, $pending[$p], $lat)
    Write-Host "written: $p"
}

# ---------------------------------------------------------------- check
$bad = 0
function Need([string]$p, [string]$s, [int]$n) {
    $c = Count-Of (Read-Lat $p) $s
    if ($c -ne $n) { Write-Host "CHECK FAILED: '$s' x$c in $p (need $n)" -ForegroundColor Red; $script:bad++ }
}
Need (Join-Path $Src 'Actor_Network.cpp') 'coop_player_location' 1
Need (Join-Path $Src 'Actor.cpp') 'coop_player_location' 1
Need (Join-Path $Src 'Actor.cpp') 'coop_nick_s%d' 1
Need (Join-Path $Src 'Actor.cpp') 'names[step]' 0
Need (Join-Path $Src 'map_location.cpp') 'COOP-MM id=' 1
Need (Join-Path $Src 'actor_communication.cpp') 'COOP-MM contact' 1
Need (Join-Path $Fork 'gamedata\configs\ui\mod_map_spots_16_coop.xml') 'ui_mini_af_spot_above' 1
Need (Join-Path $Fork 'gamedata\configs\mod_system_coop_fonts.ltx') '[coop_nick_s20]' 1
Need (Join-Path $Fork 'gamedata\configs\mod_system_coop_fonts.ltx') '[coop_nick_s10]' 1
Need (Join-Path $Tools 'make_coop_pack.ps1') 'mod_map_spots_16_coop.xml' 1
if ($bad -gt 0) { Write-Host "CHECK FAILED ($bad). Do not rebuild; send me the lines above." -ForegroundColor Red; exit 1 }
Write-Host 'DONE: sources patched (label minimap2) and game files written. Now rebuild xrGame.dll (block from the chat).' -ForegroundColor Green
