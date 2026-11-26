# patch_cls1.ps1 -- ROOT-CAUSE FIX: the CLIENT never runs _g.start_game_callback (the alife simulator ctor calls it, only the host has one),
# so _g.script's monster_classes / stalker_classes / weapon_classes / artefact_classes stay empty on the client. IsMonster() is then always false and
# pf_winter_tracks.add_creature falls through to object:cast_Monster(), which crashes inside luabind (CCustomMonster is not a luabind class) on a monster.
# Fix: on the client run ONLY the table-building head of start_game_callback in a sandbox env; its first side-effect call (printf) is replaced by an abort.
# ASCII only, LF. Backup .bak_cls1.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$scr = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
$anchor1 = "function coop_actor_binder:become_local()`n"
$anchor2 = "    coop_weather_start() -- COOP: M40`n"
$fn = @'
-- COOP: the CLIENT never runs _g.start_game_callback (the alife simulator constructor calls it, so only the host runs it). Its first part fills the local tables
-- monster_classes / stalker_classes / weapon_classes / artefact_classes of _g.script (IsMonster, IsStalker, isWeapon, isArtefact), which stayed EMPTY on the client.
-- Result: IsMonster() was false for every monster and winter's add_creature fell through to object:cast_Monster(), which crashes in luabind on a monster
-- (CCustomMonster is not a luabind class) and kills the local actor binder. Here we run only that table-filling head in a sandbox: the first side-effect
-- call of the function after the tables is printf, which we replace by an abort. Writes to globals (aa, squad_community_by_behaviour) go to the sandbox, not to _G.
local class_tables_done = false
local function coop_init_class_tables()
    if class_tables_done or alife() ~= nil then return end
    class_tables_done = true
    local f = _G.start_game_callback
    if type(f) ~= "function" then coop_log("[coop] class tables: _g.start_game_callback not found"); return end
    local env = setmetatable({}, { __index = _G })
    env.printf = function() error("coop_cls_done", 0) end
    local old_env = getfenv(f)
    setfenv(f, env)
    local ok, err = pcall(f)
    setfenv(f, old_env)
    local mon, stk = false, false
    pcall(function() mon = IsMonster(nil, clsid.controller_s) == true; stk = IsStalker(nil, clsid.script_stalker) == true end)
    coop_log("[coop] client class tables: head ran=" .. tostring(not ok and err == "coop_cls_done") .. " monster=" .. tostring(mon) .. " stalker=" .. tostring(stk) .. (ok and "" or (err == "coop_cls_done" and "" or (" err=" .. tostring(err)))))
end
'@
$call = "    pcall(coop_init_class_tables) -- COOP: client class tables`n"
$s = $enc.GetString([System.IO.File]::ReadAllBytes($scr))
function Count($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
$c1 = Count $s $anchor1; $c2 = Count $s $anchor2; $c3 = Count $s 'coop_init_class_tables'
if ($c1 -ne 1 -or $c2 -ne 1 -or $c3 -ne 0) { Write-Host ("FAIL: anchors become_local={0} weather={1} already={2} (need 1,1,0). Nothing written." -f $c1,$c2,$c3) -ForegroundColor Red; return }
Write-Host "ok: anchors matches=1/1"
$fn = $fn.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
$s = $s.Replace($anchor1, $fn + $anchor1)
$s = $s.Replace($anchor2, $call + $anchor2)
Copy-Item $scr ($scr + '.bak_cls1') -Force
[System.IO.File]::WriteAllBytes($scr, $enc.GetBytes($s))
Write-Host "OK: client class tables init added (backup .bak_cls1)" -ForegroundColor Green
