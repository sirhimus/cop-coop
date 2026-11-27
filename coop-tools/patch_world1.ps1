# patch_world1.ps1 -- WORLD TICK: the world managers (weather, stash manager, solo managers) must live without a player actor.
# The solo hero used to drive them from the first second; he is offline now, so the HOST SERVER LOOP (game_sv_freemp::Update) calls the Lua function
# coop_actor.coop_world_tick about 10 times a second (only while the hero is offline, i.e. coop_ghost_online 0).
# Engine: game_sv_freemp.cpp. Lua: coop_actor.script (new global coop_world_tick; the binder stops duplicating weather and host tick once the engine tick is seen).
# ASCII only. Nothing is written unless EVERY anchor matches exactly once. Backups .bak_world1.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$fFmp = 'B:\dev\cop-engine\engine\src\xrGame\FreeMP\game_sv_freemp.cpp'
$lua  = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'

function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
function LoadF($p) { return $enc.GetString([System.IO.File]::ReadAllBytes($p)) }
function LineEndPos($s, $idx) { $i = $s.IndexOf("`n", $idx); if ($i -lt 0) { return $s.Length } else { return $i + 1 } }
function EolAt($s, $idx) { $e = $s.IndexOf("`n", $idx); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { return "`r`n" } else { return "`n" } }
function Once($s, $anchor) {
    $c = CountOf $s $anchor
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $anchor) }
    return $s.IndexOf($anchor, [System.StringComparison]::Ordinal)
}
# block (LF text) inserted AFTER the line holding position $i
function InsAfterLineAt($s, $i, $block) {
    $eol = EolAt $s $i
    $pos = LineEndPos $s $i
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" } # here-strings have no trailing newline
    return $s.Insert($pos, $blk.Replace("`n", $eol))
}
function ReplaceOnce($s, $old, $new) {
    $c = CountOf $s $old
    if ($c -ne 1) { throw ("replace anchor matches=" + $c + " (need 1): " + $old.Substring(0, [Math]::Min(70, $old.Length))) }
    return $s.Replace($old, $new)
}

try {
    foreach ($f in @($fFmp, $lua)) { if (-not (Test-Path $f)) { throw "missing file: $f" } }
    $sFmp = LoadF $fFmp; $sLua = LoadF $lua
    if ((CountOf $sFmp 'coop_world_tick') -ne 0 -or (CountOf $sLua 'coop_world_tick') -ne 0) { throw "patch already applied?" }

    # ---------------- game_sv_freemp.cpp ----------------
    $iInc = Once $sFmp '#include "ai_space.h" // COOP'
    $sFmp = InsAfterLineAt $sFmp $iInc '#include "../../xrScripts/script_engine.h" // COOP: world tick calls a Lua function'
    $iUpd = Once $sFmp 'void game_sv_freemp::Update()'
    $iInh = $sFmp.IndexOf('inherited::Update();', $iUpd, [System.StringComparison]::Ordinal)
    if ($iInh -lt 0 -or ($iInh - $iUpd) -gt 200) { throw "inherited::Update() not found right after game_sv_freemp::Update()" }
    $sFmp = InsAfterLineAt $sFmp $iInh @'
	// COOP: world tick. The solo hero used to drive the world managers (weather, stash manager, surge...) from the first second of the server. He stays offline
	// now (coop_ghost_online 0), so the host's server loop calls coop_actor.coop_world_tick about 10 times a second, with or without a player actor.
	{
		extern int g_coop_ghost_latched;
		static u32 s_coop_world_next = 0;
		if (!g_coop_ghost_latched && Phase() == GAME_PHASE_INPROGRESS && ai().get_alife() && Device.dwTimeGlobal >= s_coop_world_next)
		{
			s_coop_world_next = Device.dwTimeGlobal + 100;
			luabind::functor<void> coop_world_tick;
			if (ai().script_engine().functor("coop_actor.coop_world_tick", coop_world_tick))
				coop_world_tick();
		}
	}
'@

    # ---------------- coop_actor.script (LF) ----------------
    # (1) weather start may run with no player actor: a few spaced attempts, then it waits for the host actor
    $old1 = "local weather_ready, weather_err_logged = false, false`nlocal function coop_weather_start()`n    if not OnServer() or weather_ready then return end`n"
    $new1 = @'
local weather_ready, weather_err_logged = false, false
local weather_tries, weather_try_t = 0, 0 -- COOP: world tick without a player actor: a few spaced attempts, then wait for the host actor (db.actor)
local function coop_weather_start()
    if not OnServer() or weather_ready then return end
    if db.actor == nil then
        local nowt = time_global()
        if weather_tries >= 5 or nowt < weather_try_t then return end
        weather_tries = weather_tries + 1
        weather_try_t = nowt + 1000
    end
'@
    $new1 = $new1.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    $sLua = ReplaceOnce $sLua $old1 $new1

    # (2) the global world tick, right before the stash callbacks of the binder
    $old2 = "function coop_actor_binder:coop_box_take_host(box, item)`n"
    $new2 = @'
-- COOP: called by the engine (game_sv_freemp::Update) about 10 times a second on the HOST, with or without a player actor (the solo hero, who used to
-- run the world, is offline). Weather and the host tick live here; the binder skips them once this tick has been seen (rollback: coop_ghost_online 1).
local world_tick_seen, world_err_logged = false, false
function coop_world_tick()
    if not world_tick_seen then coop_log("[coop] world tick active (engine driven)") end
    world_tick_seen = true
    local ok, err = pcall(function()
        if alife() == nil then return end
        local lok, nm = pcall(level.name)
        if not lok or nm == nil or nm == "" then return end
        coop_weather_start()
        coop_weather_tick()
        coop_host_tick()
    end)
    if not ok and not world_err_logged then
        world_err_logged = true
        coop_log("[coop] world tick error: " .. tostring(err))
    end
end

'@
    $new2 = $new2.Replace("`r`n", "`n").TrimEnd("`n") + "`n`n" + $old2
    $sLua = ReplaceOnce $sLua $old2 $new2

    # (3) the binder no longer duplicates what the engine tick does
    $sLua = ReplaceOnce $sLua "    coop_weather_tick() -- COOP: M40`n" "    if not world_tick_seen then coop_weather_tick() end -- COOP: M40 (the engine world tick does it when active)`n"
    $sLua = ReplaceOnce $sLua "    if alife() ~= nil then coop_host_tick() end -- COOP: host driver (stashes)`n" "    if alife() ~= nil and not world_tick_seen then coop_host_tick() end -- COOP: host driver (stashes); the engine world tick runs it when active`n"

    Write-Host "ok: all anchors matched exactly once" -ForegroundColor Green

    foreach ($pair in @(@($fFmp, $sFmp), @($lua, $sLua))) {
        Copy-Item $pair[0] ($pair[0] + '.bak_world1') -Force
        [System.IO.File]::WriteAllBytes($pair[0], $enc.GetBytes($pair[1]))
    }
    Write-Host "OK: world tick added (backups .bak_world1). Now rebuild with the block from the chat." -ForegroundColor Green
}
catch {
    Write-Host ("FAIL: " + $_.Exception.Message + "  -- nothing was written") -ForegroundColor Red
}
