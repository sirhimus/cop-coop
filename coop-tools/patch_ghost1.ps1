# patch_ghost1.ps1 -- ROOT-CAUSE FIX for the solo hero "Neizvestny" (id 0): in coop he must NOT go online.
# Online he is a CActor: a body at the south spawn, a third map mark, the solo binder. Offline he stays in the A-Life registry (alife():actor() stays valid).
# Engine: alife_dynamic_object.cpp (try_switch_online hook), game_sv_freemp.cpp (coop_alife_ghost_blocked), game_sv_mp.cpp (latch), console_commands.cpp (coop_ghost_online).
# Lua: coop_actor.script (managers loop always runs when the hero is offline + one-time init that used to sit in the hero's net_spawn).
# ASCII only. Nothing is written unless EVERY anchor matches exactly once. Backups .bak_ghost1 next to each file.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$src = 'B:\dev\cop-engine\engine\src\xrGame'
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
$luaHashExpected = 'DC443BC45597242CCAEB3AAEEA034F20D0854A3F46F80AE2ED2A38C64D08C6CA'

function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
function LoadF($p) { return $enc.GetString([System.IO.File]::ReadAllBytes($p)) }
function LineStart($s, $idx) { $i = $s.LastIndexOf("`n", $idx); if ($i -lt 0) { return 0 } else { return $i + 1 } }
function LineEndPos($s, $idx) { $i = $s.IndexOf("`n", $idx); if ($i -lt 0) { return $s.Length } else { return $i + 1 } }
function EolAt($s, $idx) { $e = $s.IndexOf("`n", $idx); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { return "`r`n" } else { return "`n" } }
function Once($s, $anchor) {
    $c = CountOf $s $anchor
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $anchor) }
    return $s.IndexOf($anchor, [System.StringComparison]::Ordinal)
}
# one-line text inserted BEFORE the line that holds position $i, same indentation as that line
function InsBeforeAt($s, $i, $text) {
    $ls = LineStart $s $i
    $indent = ''; $k = $ls
    while ($k -lt $s.Length -and ($s[$k] -eq "`t" -or $s[$k] -eq ' ')) { $indent += $s[$k]; $k++ }
    $eol = EolAt $s $i
    return $s.Insert($ls, $indent + $text + $eol)
}
# multi-line block (LF text, ends with LF) inserted AFTER the line that holds the anchor, skipping $skip further lines
function InsAfter($s, $anchor, $skip, $block) {
    $i = Once $s $anchor
    $eol = EolAt $s $i
    $pos = LineEndPos $s $i
    for ($n = 0; $n -lt $skip; $n++) { $pos = LineEndPos $s $pos }
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" } # here-strings have no trailing newline
    return $s.Insert($pos, $blk.Replace("`n", $eol))
}

try {
    # ---------------- read everything first ----------------
    $fCons = Join-Path $src 'console_commands.cpp'
    $fAdo  = Join-Path $src 'alife_dynamic_object.cpp'
    $fFmp  = Join-Path $src 'FreeMP\game_sv_freemp.cpp'
    $fMp   = Join-Path $src 'game_sv_mp.cpp'
    foreach ($f in @($fCons, $fAdo, $fFmp, $fMp, $lua)) { if (-not (Test-Path $f)) { throw "missing file: $f" } }
    $hLua = (Get-FileHash $lua -Algorithm SHA256).Hash
    if ($hLua -ne $luaHashExpected) { throw "coop_actor.script hash is $hLua, expected the clean2 version $luaHashExpected" }
    $sCons = LoadF $fCons; $sAdo = LoadF $fAdo; $sFmp = LoadF $fFmp; $sMp = LoadF $fMp; $sLua = LoadF $lua
    if ((CountOf $sCons 'coop_ghost_online') -ne 0 -or (CountOf $sAdo 'coop_alife_ghost_blocked') -ne 0 -or (CountOf $sFmp 'coop_alife_ghost_blocked') -ne 0 -or (CountOf $sLua 'host_init_done') -ne 0) { throw "patch already applied?" }

    # ---------------- console_commands.cpp ----------------
    $sCons = InsAfter $sCons 'int g_AI_inactive_time = 0;' 0 @'
// COOP: coop_ghost_online 1 = the solo hero ("Neizvestny", id 0) goes online as in the solo game (EMERGENCY ROLLBACK only). 0 (default) = he stays OFFLINE in the A-Life registry: no body, no map mark.
int g_coop_ghost_online = 0;
int g_coop_ghost_latched = 0; // COOP: coop_ghost_online latched when the A-Life simulator is created (game_sv_mp.cpp); changing the variable later has no effect
'@
    $iC = Once $sCons 'CMD4(CCC_Integer, "coop_alife_switch"'
    $sCons = InsBeforeAt $sCons $iC 'CMD4(CCC_Integer, "coop_ghost_online", &g_coop_ghost_online, 0, 1); // COOP: 1 = solo hero goes online (rollback), read once when the server is created'

    # ---------------- alife_dynamic_object.cpp ----------------
    $iI = Once $sAdo '#include "xrServer_Objects_ALife.h"'
    $sAdo = InsBeforeAt $sAdo $iI 'bool coop_alife_ghost_blocked(const CSE_ALifeDynamicObject* obj); // COOP: the solo hero never goes online in coop (game_sv_freemp.cpp)'
    $iF = Once $sAdo 'void CSE_ALifeDynamicObject::try_switch_online'
    $iG = Once $sAdo 'void CSE_ALifeDynamicObject::try_switch_offline'
    $iH = $sAdo.IndexOf('if (!can_switch_online()) {', $iF, [System.StringComparison]::Ordinal)
    if ($iH -lt 0 -or $iH -gt $iG) { throw "hook position not found inside try_switch_online" }
    $sAdo = InsBeforeAt $sAdo $iH 'if (coop_alife_ghost_blocked(this)) { on_failed_switch_online(); return; } // COOP: the solo hero stays offline in coop (coop_ghost_online 0)'

    # ---------------- game_sv_freemp.cpp ----------------
    $sFmp = InsAfter $sFmp 'return g_coop_alife_switch && !IsGameTypeSingle() && smart_cast<const CSE_ALifeCreatureActor*>(obj) != nullptr;' 1 @'

// COOP: the solo hero (section "actor") is the only CSE_ALifeCreatureActor in the A-Life registry (players are not registered there). In coop he must not go online:
// as a CActor he would have a body at the south spawn, a third map mark and the solo binder. Offline he stays in the registry, so alife():actor() stays valid.
// coop_ghost_online 1 (latched when the server is created, game_sv_mp.cpp) restores the old behaviour.
extern int g_coop_ghost_latched;
bool coop_alife_ghost_blocked(const CSE_ALifeDynamicObject* obj)
{
	if (IsGameTypeSingle() || g_coop_ghost_latched)
		return false;
	const CSE_ALifeCreatureActor* a = smart_cast<const CSE_ALifeCreatureActor*>(obj);
	if (!a || 0 != xr_strcmp(*a->s_name, "actor"))
		return false;
	static bool s_logged = false;
	if (!s_logged) { s_logged = true; Msg("[coop] solo hero (id %d) is kept offline (coop_ghost_online 0)", (int)a->ID); }
	return true;
}
'@

    # ---------------- game_sv_mp.cpp ----------------
    $iM = Once $sMp 'm_alife_simulator = new CALifeSimulator(&server(), &options);'
    $sMp = InsBeforeAt $sMp $iM '{ extern int g_coop_ghost_online, g_coop_ghost_latched; g_coop_ghost_latched = g_coop_ghost_online; } // COOP: latch coop_ghost_online BEFORE the simulator exists (its constructor may switch objects online)'

    # ---------------- coop_actor.script (LF) ----------------
    $oldLua = "local function coop_host_tick()`n    pcall(pf_dynamic_stashes.update)`n    if ghost_loop_stopped then coop_solo_managers_tick() end`n"
    $newLua = @'
-- COOP: the solo hero (id 0) no longer goes online (engine: coop_alife_ghost_blocked), so his binder does not run any more. What it did:
--  (a) the solo managers loop: coop_solo_managers_tick (runs here whenever the hero is NOT online);
--  (b) in net_spawn: xr_s.on_game_load(), death_manager.init_drop_settings() (called from nowhere else), and in the first update the info portions
--      global_dialogs / level_changer_icons (has_alife_info reads the A-Life entity 0, so they are given to entity 0 through alife():give_info).
local host_init_done = false
local function coop_host_tick()
    pcall(pf_dynamic_stashes.update)
    local hero_online = true -- if the check fails we assume the hero is online (his own loop runs, ours must not)
    pcall(function() hero_online = (level.object_by_id(0) ~= nil) end)
    if not hero_online and not host_init_done and db.actor ~= nil then
        host_init_done = true
        solo_step("xr_s_on_game_load", function() xr_s.on_game_load() end)
        solo_step("init_drop_settings", function() death_manager.init_drop_settings() end)
        solo_step("hero_infos", function()
            local a = alife()
            if not has_alife_info("global_dialogs") then a:give_info(0, "global_dialogs") end
            if not has_alife_info("level_changer_icons") then a:give_info(0, "level_changer_icons") end
        end)
        coop_log("[coop] solo hero is offline: host init done")
    end
    if ghost_loop_stopped or (not hero_online and host_init_done) then coop_solo_managers_tick() end
'@
    $newLua = $newLua.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    if ((CountOf $sLua $oldLua) -ne 1) { throw "Lua anchor coop_host_tick matches=$(CountOf $sLua $oldLua) (need 1)" }
    $sLua = $sLua.Replace($oldLua, $newLua)

    Write-Host "ok: all anchors matched exactly once" -ForegroundColor Green

    # ---------------- write (backups first) ----------------
    foreach ($pair in @(@($fCons, $sCons), @($fAdo, $sAdo), @($fFmp, $sFmp), @($fMp, $sMp), @($lua, $sLua))) {
        Copy-Item $pair[0] ($pair[0] + '.bak_ghost1') -Force
        [System.IO.File]::WriteAllBytes($pair[0], $enc.GetBytes($pair[1]))
    }
    Write-Host "OK: solo hero stays offline (backups .bak_ghost1). Now rebuild with the block from the chat." -ForegroundColor Green
}
catch {
    Write-Host ("FAIL: " + $_.Exception.Message + "  -- nothing was written") -ForegroundColor Red
}
