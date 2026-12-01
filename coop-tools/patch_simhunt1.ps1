# patch_simhunt1.ps1 -- squads that hunt the player (mercenaries, many monsters) work in coop for ANY number of players
#  (1) NEW game file gamedata\scripts\coop_sim.script (ours, host only): the hero target of the A-Life is evaluated with the NEAREST ALIVE PLAYER of each squad
#  (2) coop_actor.script: coop_host_tick calls coop_sim.ensure() while the solo hero is offline (coop host only; solo never reaches it)
#  (3) make_coop_pack.ps1: coop_sim.script goes into the pack
# Lua only: NO rebuild of xrGame.dll. Backups: <file>.bak_simhunt1. Idempotent: a second run says [ALREADY]. -DryRun: only checks. ASCII
param(
    [string]$Fork  = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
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
function Edit-Once([string]$txt, [string]$old, [string]$new, [string]$tag) {
    $n = Count-Of $txt $old
    if ($n -ne 1) { throw "FAIL $tag : matches=$n (need exactly 1)" }
    Write-Host "  ok: $tag : matches=1"
    return $txt.Replace($old, $new)
}

if (-not (Test-Path -LiteralPath $Fork))  { throw "STOP: the fork folder is not found: $Fork" }
if (-not (Test-Path -LiteralPath $Tools)) { throw "STOP: the tools folder is not found: $Tools" }

# ---------------------------------------------------------------- (1) the new game file
$s_sim = @'
-- coop_sim.script
-- COOP: sim-hunters. HOST ONLY. Solo logic is not touched: nothing here runs unless coop_actor.coop_host_tick calls ensure()
-- while the solo hero (id 0) is OFFLINE (that is the coop host case only).
--
-- PROBLEM (verified with coop_npcdiag, 2026-12-01): in coop the A-Life "hero" (se_actor, id 0) is an offline ghost far away
-- (pos 109,2,-1527 gv=0). Squads that hunt the player (killer = mercenaries, many monsters) take the hero as a simulation target:
-- killer.actor.prec = graph distance(squad, hero) <= 150  -> always false in coop -> prior 0 -> nobody ever hunts a player.
--
-- FIX: the hero as a TARGET is evaluated with the position of the NEAREST ALIVE PLAYER (per squad, any number of players).
-- We only wrap the hero's target methods and sim_squad_scripted:get_current_task; every other object and every other
-- call path keeps the stock behaviour. Methods are wrapped, never rewritten.

local installed = false
local ctx_squad = nil        -- squad whose evaluation is running right now (nil = outside of a squad evaluation)
local o_get_location, o_target_precondition, o_evaluate_prior, o_am_i_reached, o_get_alife_task, o_get_current_task
local stats = { prec = 0, prior = 0, loc = 0, task = 0, reached = 0, noplayer = 0, badloc = 0 }
local logged_squad = {}
local logged_count = 0
local badloc_logged = false

local function clog(msg)
    pcall(function()
        local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
        if f then f:write("[coop-sim] " .. tostring(msg) .. "\n") f:close() end
    end)
end

-- nearest alive player to the squad: returns position, level vertex, game vertex, game object (or nil)
local function player_loc(squad)
    local ok, list = pcall(function() return coop_actor.players() end)
    if not ok or list == nil then return nil end
    local best, bd = nil, math.huge
    local spos = squad.position
    for id, o in pairs(list) do
        local okp, alive = pcall(function() return o:alive() end)
        if okp and alive then
            local okd, d = pcall(function() return spos:distance_to_sqr(o:position()) end)
            if okd and d < bd then best, bd = o, d end
        end
    end
    if best == nil then
        stats.noplayer = stats.noplayer + 1
        return nil
    end
    local okl, pos, lv, gv = pcall(function() return best:position(), best:level_vertex_id(), best:game_vertex_id() end)
    if okl and pos ~= nil and (lv == nil or lv >= 4294967295) then
        local okv, v = pcall(function() return level.vertex_id(pos) end)
        if okv and v ~= nil then lv = v end
    end
    if not okl or pos == nil or gv == nil or gv >= 65535 or lv == nil or lv >= 4294967295 then
        stats.badloc = stats.badloc + 1
        if not badloc_logged then
            badloc_logged = true
            clog("player location invalid: id=" .. tostring(best:id()) .. " gv=" .. tostring(gv) .. " lv=" .. tostring(lv) .. " (falling back to the stock hero)")
        end
        return nil
    end
    return pos, lv, gv, best
end

local function any_alive()
    local ok, list = pcall(function() return coop_actor.players() end)
    if not ok or list == nil then return false end
    for id, o in pairs(list) do
        local okp, alive = pcall(function() return o:alive() end)
        if okp and alive then return true end
    end
    return false
end

-- run f(...) with ctx_squad = squad, restore the previous value afterwards (calls can nest)
local function with_ctx(squad, f, ...)
    local prev = ctx_squad
    ctx_squad = squad
    local ok, a, b, c = pcall(f, ...)
    ctx_squad = prev
    if not ok then error(a, 0) end
    return a, b, c
end

function ensure()
    if installed then return end
    if alife() == nil or db.actor == nil then return end
    if level.object_by_id(0) ~= nil then return end    -- the solo hero is online: this is NOT the coop host, do nothing
    local cls = se_actor.se_actor
    local scls = sim_squad_scripted.sim_squad_scripted
    if cls == nil or scls == nil then
        installed = true
        clog("install failed: se_actor.se_actor=" .. tostring(cls) .. " sim_squad_scripted.sim_squad_scripted=" .. tostring(scls))
        return
    end
    o_get_location = cls.get_location
    o_target_precondition = cls.target_precondition
    o_evaluate_prior = cls.evaluate_prior
    o_am_i_reached = cls.am_i_reached
    o_get_alife_task = cls.get_alife_task
    o_get_current_task = scls.get_current_task

    cls.get_location = function(self)
        if ctx_squad ~= nil then
            local pos, lv, gv = player_loc(ctx_squad)
            if pos ~= nil then
                stats.loc = stats.loc + 1
                return pos, lv, gv
            end
        end
        return o_get_location(self)
    end
    cls.target_precondition = function(self, squad)
        stats.prec = stats.prec + 1
        return with_ctx(squad, o_target_precondition, self, squad)
    end
    cls.evaluate_prior = function(self, squad)
        stats.prior = stats.prior + 1
        return with_ctx(squad, o_evaluate_prior, self, squad)
    end
    -- stock: reached = the actor object is dead (level.object_by_id(0) is nil for the ghost -> false forever).
    -- coop: the hunt is over only when NO player is alive.
    cls.am_i_reached = function(self, squad)
        stats.reached = stats.reached + 1
        return not any_alive()
    end
    -- the engine moves a hunting squad to the game/level vertex given here
    cls.get_alife_task = function(self)
        if ctx_squad ~= nil then
            local pos, lv, gv, who = player_loc(ctx_squad)
            if gv ~= nil then
                stats.task = stats.task + 1
                if logged_count < 40 and not logged_squad[ctx_squad.id] then
                    logged_squad[ctx_squad.id] = true
                    logged_count = logged_count + 1
                    clog(string.format("squad %s heads for player %s (gv=%s)", tostring(ctx_squad.id), tostring(who:id()), tostring(gv)))
                end
                return CALifeSmartTerrainTask(gv, lv)
            end
        end
        return o_get_alife_task(self)
    end
    scls.get_current_task = function(self)
        return with_ctx(self, o_get_current_task, self)
    end

    installed = true
    clog("installed: hero target is evaluated with the nearest alive player")
end

-- run_string coop_sim.stats_dump()  -> counters and the players the host sees, written to coop_lua.log
function stats_dump()
    clog(string.format("stats: installed=%s prec=%d prior=%d loc=%d task=%d reached=%d noplayer=%d badloc=%d",
        tostring(installed), stats.prec, stats.prior, stats.loc, stats.task, stats.reached, stats.noplayer, stats.badloc))
    pcall(function()
        for id, o in pairs(coop_actor.players()) do
            local p = o:position()
            clog(string.format("player id=%s alive=%s pos=%.0f,%.0f,%.0f lv=%s gv=%s", tostring(id), tostring(o:alive()), p.x, p.y, p.z,
                tostring(o:level_vertex_id()), tostring(o:game_vertex_id())))
        end
    end)
end
'@
$f_sim = Join-Path $Fork 'gamedata\scripts\coop_sim.script'
if (-not (Test-Path -LiteralPath (Split-Path -Parent $f_sim))) { throw "STOP: scripts folder not found: $f_sim" }
$s_sim = ($s_sim -replace "`r?`n", "`n").TrimEnd() + "`n"
if ((Test-Path -LiteralPath $f_sim) -and ((Read-Lat $f_sim) -ceq $s_sim)) { Write-Host '[ALREADY] coop_sim.script' }
else { $pending[$f_sim] = $s_sim; Write-Host '[WILL]    coop_sim.script (new file or replaced, backup .bak_simhunt1)' }

# ---------------------------------------------------------------- (2) coop_actor.script: the call
$f = Join-Path $Fork 'gamedata\scripts\coop_actor.script'
$txt = Read-Lat $f
if ($txt.Contains('coop_sim.ensure')) { Write-Host '[ALREADY] coop_actor.script' }
else {
    $eol = Eol $txt
    $old = '    pcall(function() hero_online = (level.object_by_id(0) ~= nil) end)'
    $new = $old + $eol + '    if not hero_online then pcall(function() coop_sim.ensure() end) end -- COOP: sim hunters: the hero target follows the nearest alive player (host only, hero offline)'
    $pending[$f] = Edit-Once $txt $old $new 'coop_actor.script: call of coop_sim.ensure'
    Write-Host '[WILL]    coop_actor.script'
}

# ---------------------------------------------------------------- (3) the pack list
$f = Join-Path $Tools 'make_coop_pack.ps1'
$txt = Read-Lat $f
if ($txt.Contains('coop_sim.script')) { Write-Host '[ALREADY] make_coop_pack.ps1' }
else {
    $eol = Eol $txt
    $old = "    'gamedata\scripts\coop_options.script',"
    $new = $old + $eol + "    'gamedata\scripts\coop_sim.script',"
    $pending[$f] = Edit-Once $txt $old $new 'make_coop_pack.ps1: pack list'
    Write-Host '[WILL]    make_coop_pack.ps1'
}

# ---------------------------------------------------------------- write
Write-Host ''
if ($problems -gt 0) { Write-Host "STOP: $problems problem(s), nothing was written." -ForegroundColor Red; exit 1 }
if ($pending.Count -eq 0) { Write-Host 'Nothing to do (everything is already in place).' -ForegroundColor Green; exit 0 }
if ($DryRun) { Write-Host "DRY RUN: $($pending.Count) file(s) would be written. Nothing was changed." -ForegroundColor Yellow; exit 0 }
foreach ($p in $pending.Keys) {
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination "$p.bak_simhunt1" -Force }
    [System.IO.File]::WriteAllText($p, $pending[$p], $lat)
    Write-Host "written: $p"
}

# ---------------------------------------------------------------- check
$bad = 0
function Need([string]$p, [string]$s, [int]$n) {
    $c = Count-Of (Read-Lat $p) $s
    if ($c -ne $n) { Write-Host "CHECK FAILED: '$s' x$c in $p (need $n)" -ForegroundColor Red; $script:bad++ }
}
Need (Join-Path $Fork 'gamedata\scripts\coop_sim.script') 'installed: hero target is evaluated' 1
Need (Join-Path $Fork 'gamedata\scripts\coop_actor.script') 'coop_sim.ensure' 1
Need (Join-Path $Tools 'make_coop_pack.ps1') 'coop_sim.script' 1
if ($bad -gt 0) { Write-Host "CHECK FAILED ($bad). Send me the lines above." -ForegroundColor Red; exit 1 }
Write-Host 'DONE: coop_sim.script is installed (label simhunt1). No rebuild needed: start the game as host.' -ForegroundColor Green
