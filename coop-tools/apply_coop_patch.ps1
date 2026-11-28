# apply_coop_patch.ps1
# Applies the NON-ENGINE coop edits to a Chronicles of Pripyat IX-Ray install.
# It contains no files of the mod itself: it only finds lines and edits them.
# ASCII only. Safe to re-run: edits that are already applied are detected and skipped.
# All edits are planned first; if any check fails, NOTHING is written.
#
# Edits:
#   1-3  Esc menu like solo (no startup artwork, 3 hover zones, no duplicate EXIT button)
#   4    F1 item spawner works in a FreeMP session (actor lookup, host-only spawn via
#        the engine command coop_spawn_inv, no alife():create / pstor calls in coop)
#   5    pf_copyright_music.script: no main-menu music in the in-game Esc menu of a coop session
#   6    dynamic_callbacks.lua: each script callback runs under pcall on a client (wristwatch works)
#   7    ui_main_menu.script: coop_solo_alife() so the coop host with A-Life keeps the Exit button
#   8    main menu: COOP button above EXIT (opens the connection window; its files come with the pack)
#   9    pf_dynamic_stashes.script: stashes materialise/discover around EVERY player, map marks and tips go to the clients, box search by a client
#   10   lz_nm_equipment.script: helmet animation waits out the start-kit batch in coop
#   11   lz_new_mechanics.script: a client without alife() runs only the helmet step of the update chain
#   12   se_zones.script: anomaly zones go online/offline by the distance to the nearest living player (engine alife():coop_player_distance_sqr), not to the solo hero
#   13   lz_orders.script (the active copy in zzzzzzzzz_lz-nlc-art-cooking-dev): PERSONAL ORDERS. The board stays one for the world, the accepted orders and the payments
#        are per player (key = player nick); the host runs the actions of a client; a client shows the board the host sends (coop_net handlers: ordreq, ordacc, ordsnap*, ordmsg)
#   14   lz_orders.script: a client delivers an order at a dropbox by the use key (coop_net handler ordput); the host takes the items from the inventory of that client
#        and pays that client after the delay; no host autosave for a delivery of a client; a log line in coop_lua.log
#   15   lz_orders.script: the native task of an accepted order on a client (the host describes it, the client makes it) and the tip of a dropbox on a client
#        (coop_net handler ordtasks; coop_actor.script calls lz_orders.coop_client_update)
#   16   lz_orders.script: the map mark of a dropbox on a client by the coordinates of the point (the engine functions level.map_add_user_spot, map_remove_user_spot,
#        map_has_user_spot in xrGame.dll; with an older DLL there are no marks and nothing breaks). Additive: one block at the end of the file.
#   17   lz_orders.script: that mark is made per order and BOUND TO THE TASK (as on the host); replaces the block of edit 16. Needs GameTask.cpp of the engine (patch_taskmark1).
#   18   lz_nm_beacons.script (the active copy in zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps): SHARED RADIO BEACONS, step 1: the list of the host is the list of all players (a client sees it in the
#        Direction Finder tab and on the map, renames and destroys a beacon through the host; coop_net handlers bcnlist, bcnmsg, bcnreq, bcnren, bcndel; coop_actor.script calls lz_nm_beacons.coop_client_update).
#        Additive: one block at the end of the file.
#   19   ~pf-travel/pf_travel.script: a client gets a message instead of a script error when it asks for a beacon journey (the group journey is a later step)
#   (13-15 patch one file in a chain; a file already at edit 14 or later is recognised, see Plan-LiteralChain)
#
# Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat" -DryRun
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat"
# -DryRun only reports what would change.
# Backups: <file>.bak_coop (created once, the first original is never overwritten).

param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)   # Latin-1: byte-for-byte, files are not all UTF-8

if (-not (Test-Path -LiteralPath $GameDir)) {
    Write-Host "STOP: game folder not found: $GameDir"
    exit 1
}

$addon   = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu'
$menuScr = Join-Path $addon 'scripts\ui_main_menu.script'
$xml1    = Join-Path $addon 'configs\ui\ui_mm_main.xml'
$xml2    = Join-Path $addon 'configs\ui\ui_mm_main_16.xml'

$pending  = @{}      # file path -> new text (already includes all planned edits for that file)
$problems = 0

function Get-CurrentText([string]$file) {
    if ($pending.ContainsKey($file)) { return $pending[$file] }
    return $enc.GetString([System.IO.File]::ReadAllBytes($file))
}

# Edit by regex: exactly $expected matches required (default 1).
# $marker = text that exists only after our edit (then the edit is reported as ALREADY).
function Plan-Regex([string]$file, [string]$label, [string]$marker, [string]$re, [string]$rep, [int]$expected = 1) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) {
        Write-Host "[ALREADY] $label"
        return
    }
    $n = [regex]::Matches($text, $re).Count
    if ($n -ne $expected) {
        Write-Host "[STOP]    $label : pattern matched $n times (expected $expected)"
        $script:problems++
        return
    }
    $pending[$file] = [regex]::Replace($text, $re, $rep)
    Write-Host "[WILL]    $label"
}

# Edit by exact text: exactly $expected occurrences required. $marker = text that exists only after the edit.
# Texts are given with LF; the file is edited as it is (the Lua files here use LF).
function Plan-Literal([string]$file, [string]$label, [string]$marker, [string]$old, [string]$new, [int]$expected = 1) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) {
        Write-Host "[ALREADY] $label"
        return
    }
    $n = 0
    $pos = 0
    while (($pos = $text.IndexOf($old, $pos, [System.StringComparison]::Ordinal)) -ge 0) { $n++; $pos += $old.Length }
    if ($n -ne $expected) {
        Write-Host "[STOP]    $label : text found $n times (expected $expected)"
        $script:problems++
        return
    }
    $pending[$file] = $text.Replace($old, $new)
    Write-Host "[WILL]    $label"
}

# Several candidate files (addon copies of the same Cord script). The FIRST one is the active copy and must match exactly;
# the others are patched only when they match (an older copy that differs is skipped, it is overridden by the active one anyway).
function Plan-LiteralOpt([string]$file, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if (-not (Test-Path -LiteralPath $file)) { return }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) { Write-Host "[ALREADY] $label (copy: $file)"; return }
    $n = 0
    $pos = 0
    while (($pos = $text.IndexOf($old, $pos, [System.StringComparison]::Ordinal)) -ge 0) { $n++; $pos += $old.Length }
    if ($n -eq 0) { Write-Host "[SKIP]    $label (copy differs, not patched: $file)"; return }
    if ($n -ne 1) { Write-Host "[STOP]    $label : text found $n times in $file"; $script:problems++; return }
    $pending[$file] = $text.Replace($old, $new)
    Write-Host "[WILL]    $label (copy: $file)"
}
function Plan-LiteralMulti([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    Plan-Literal $files[0] $label $marker $old $new
    for ($i = 1; $i -lt $files.Count; $i++) { Plan-LiteralOpt $files[$i] $label $marker $old $new }
}

# Edit 3: remove the btn_quit line inside the menu_main_mm block (and only there).
# No XML comment is added inside the block: the engine reads nodes by index.
function Plan-XmlQuit([string]$file, [string]$label) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text    = Get-CurrentText $file
    $blockRe = [regex]::new('<menu_main_mm\b.*?</menu_main_mm>', 'Singleline')
    $lineRe  = [regex]::new('[ \t]*<btn name="btn_quit"[^>]*/>[ \t]*\r?\n')
    $blocks  = $blockRe.Matches($text)
    if ($blocks.Count -ne 1) {
        Write-Host "[STOP]    $label : menu_main_mm blocks = $($blocks.Count) (expected 1)"
        $script:problems++
        return
    }
    $lines = $lineRe.Matches($blocks[0].Value)
    if ($lines.Count -eq 0) {
        Write-Host "[ALREADY] $label"
        return
    }
    if ($lines.Count -ne 1) {
        Write-Host "[STOP]    $label : btn_quit lines in block = $($lines.Count) (expected 1)"
        $script:problems++
        return
    }
    $newBlock = $lineRe.Replace($blocks[0].Value, '')
    $pending[$file] = $text.Replace($blocks[0].Value, $newBlock)
    Write-Host "[WILL]    $label"
}

# ---- Edit 1: no startup artwork behind the Esc menu when a level is loaded ----
Plan-Regex $menuScr 'ui_main_menu.script: no startup artwork in a loaded session' `
    'COOP: no startup artwork' `
    '([ \t]*)(if alife\(\) == nil)( then\s*xml:InitStatic\("startup_background", self\))' `
    ('${1}-- COOP: no startup artwork when a level is loaded (coop session)' + "`r`n" + '${1}${2} and not (level.present and level.present())${3}')

# ---- Edit 2: one hover zone less in a loaded session (Esc menu has 3 buttons) ----
Plan-Regex $menuScr 'ui_main_menu.script: 3 hover zones in a loaded session' `
    'COOP: one hover zone less' `
    '([ \t]*)for index = 1, 4( do\s*\r?\n\s*local hit = xml:InitStatic\("main_hover_hit_")' `
    ('${1}-- COOP: one hover zone less when a level is loaded (coop Esc menu has 3 buttons)' + "`r`n" + '${1}for index = 1, ((level.present and level.present()) and 3 or 4)${2}')

# ---- Edit 3: remove the duplicate EXIT button from the in-game menu list ----
Plan-XmlQuit $xml1 'ui_mm_main.xml: no btn_quit in menu_main_mm'
Plan-XmlQuit $xml2 'ui_mm_main_16.xml: no btn_quit in menu_main_mm'

# ---- Edit 5: no main-menu music in the in-game Esc menu of a coop session ----
# pf_copyright_music treats "no alife()" as "main menu"; coop has a level but no alife.
$musicScr = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzzzz_pf-yanov-radio\scripts\pf_copyright_music.script'
Plan-Regex $musicScr 'pf_copyright_music.script: no menu music when a level is loaded' `
    'COOP: no menu music in the in-game Esc menu' `
    'if state\.menu_active and alife\(\) == nil then start_menu_music\(\) end' `
    'if state.menu_active and alife() == nil and not level.present() then start_menu_music() end -- COOP: no menu music in the in-game Esc menu (coop has a level, but no alife)'
Plan-Regex $musicScr 'pf_copyright_music.script: in-game Esc menu in a loaded session' `
    'COOP: in-game Esc menu in coop' `
    'if alife\(\) ~= nil then' `
    'if alife() ~= nil or level.present() then -- COOP: in-game Esc menu in coop (no alife, level is loaded)'

# ---- Edit 4: F1 item spawner in a FreeMP session ----
$spw     = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzz_pf-f1-item-spawner\scripts'
$catalog = Join-Path $spw 'pf_f1_item_catalog.script'
$actExpr = '(db.actor or level.get_view_entity())'

# 4a: F1 key and OnButton_load_spawn must not require db.actor (it is empty in coop)
Plan-Regex $menuScr 'ui_main_menu.script: F1 key without db.actor' `
    'DIK_F1 and (db.actor or level.get_view_entity())' `
    'DIK_F1 and db\.actor\b' `
    'DIK_F1 and (db.actor or level.get_view_entity())'
Plan-Regex $menuScr 'ui_main_menu.script: OnButton_load_spawn without db.actor' `
    'if not (db.actor or level.get_view_entity()) or not pf_stash_qa or' `
    'if not db\.actor or not pf_stash_qa or' `
    'if not (db.actor or level.get_view_entity()) or not pf_stash_qa or'

# 4b: the spawner scripts take the local actor from level.get_view_entity() when db.actor is empty
$spwCounts = [ordered]@{
    'pf_f1_item_catalog.script'   = 2
    'pf_f1_npc_catalog.script'    = 1
    'pf_f1_npc_spawner.script'    = 1
    'pf_f1_world_tools.script'    = 5
    'ui_pf_f1_item_spawner.script' = 4
}
foreach ($name in $spwCounts.Keys) {
    Plan-Regex (Join-Path $spw $name) "$name : db.actor -> local actor" `
        'db.actor or level.get_view_entity()' `
        'db\.actor\b' `
        $actExpr `
        $spwCounts[$name]
}

# 4c: item catalog: no A-Life in coop. Host spawns through the engine command, clients cannot.
$repInv = '-- COOP: in coop (even with A-Life) host spawns via console command, clients cannot' + "`r`n" +
    '                if not IsGameTypeSingle() or alife() == nil then' + "`r`n" +
    '                        if not OnServer() then return nil, "pf_f1_status_create_failed" end' + "`r`n" +
    '                        get_console():execute("coop_spawn_inv " .. section .. " 1")' + "`r`n" +
    '                        object = { id = 0 }' + "`r`n" +
    '                else' + "`r`n" +
    '                        object = alife():create(section, actor:position(), actor:level_vertex_id(), actor:game_vertex_id(), actor:id())' + "`r`n" +
    '                end'
Plan-Regex $catalog 'pf_f1_item_catalog.script: spawn into inventory through coop_spawn_inv' `
    'coop_spawn_inv' `
    'object = alife\(\):create\(\s*section, actor:position\(\), actor:level_vertex_id\(\),\s*actor:game_vertex_id\(\), actor:id\(\)\)' `
    $repInv
# 4d: files patched by an older version of this script: with A-Life the coop host must spawn through the command too
Plan-Regex $catalog 'pf_f1_item_catalog.script: coop host with A-Life spawns through coop_spawn_inv' `
    'in coop (even with A-Life) host spawns' `
    '-- COOP: FreeMP has no A-Life: host spawns via console command, clients cannot(\r?\n\s*)if alife\(\) == nil then' `
    '-- COOP: in coop (even with A-Life) host spawns via console command, clients cannot$1if not IsGameTypeSingle() or alife() == nil then'

$repWorld = 'if alife() == nil then return nil, "pf_f1_status_world_invalid" end -- COOP' + "`r`n" +
    '                object = alife():create(section, position, level_vertex_id, actor:game_vertex_id())'
Plan-Regex $catalog 'pf_f1_item_catalog.script: spawn into the world is refused in coop' `
    'object = alife():create(section, position, level_vertex_id, actor:game_vertex_id())' `
    'object = alife\(\):create\(\s*section, position, level_vertex_id, actor:game_vertex_id\(\)\)' `
    $repWorld

$repVeh = 'if alife() == nil then return nil, "pf_f1_status_world_invalid" end -- COOP' + "`r`n" +
    '        local object = alife():create(item.section, position, level_vertex_id, actor:game_vertex_id())'
Plan-Regex $catalog 'pf_f1_item_catalog.script: vehicle spawn is refused in coop' `
    'local object = alife():create(item.section, position, level_vertex_id, actor:game_vertex_id())' `
    'local object = alife\(\):create\(\s*item\.section, position, level_vertex_id, actor:game_vertex_id\(\)\)' `
    $repVeh

Plan-Regex $catalog 'pf_f1_item_catalog.script: no pstor_store without A-Life' `
    'if alife() ~= nil then xr_logic.pstor_store' `
    'xr_logic\.pstor_store\(actor, "pf_spawner_used", true\)' `
    'if alife() ~= nil then xr_logic.pstor_store(actor, "pf_spawner_used", true) end -- COOP' `
    2

# ---- Edit 6: dynamic_callbacks.lua: one failing callback must not cancel the rest on a client ----
# On a clean client (no alife()) solo scripts fail inside the callback loop; the loop had no pcall,
# so later callbacks (e.g. the wristwatch update) never ran. On the host nothing changes.
$cbFile = Join-Path $GameDir 'gamedata\scripts\ixray_system\dynamic_callbacks.lua'
$cbOldA = @'
function SendScriptCallback(name,...)
	if (intercepts[name]) then
		for func_or_userdata,v in pairs(intercepts[name]) do
			if (type(func_or_userdata) == "function") then
'@
$cbOldA = $cbOldA.Replace("`r`n", "`n")
$cbNewA = @'
-- COOP: on a clean client (no A-Life) many solo scripts fail. The callbacks live in a hash table (pairs() order is arbitrary),
-- so ONE failing callback used to cancel every callback after it (e.g. the wristwatch never updated on the client).
-- Here each callback runs under pcall on a client, the first error of each callback goes to coop_lua.log. The host is unchanged.
local coop_cb_logged = {}
local function coop_cb_error(name, key, err)
	if coop_cb_logged[key] then return end
	coop_cb_logged[key] = true
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write("[coop-cb] callback '" .. tostring(name) .. "' error (further identical errors are not logged): " .. tostring(err) .. "\n") f:close() end
	end)
end
local function coop_cb_call(name, key, ...)
	local ok, err
	if (type(key) == "function") then
		ok, err = pcall(key, ...)
	elseif (key[name]) then
		ok, err = pcall(key[name], key, ...)
	else
		return
	end
	if not ok then coop_cb_error(name, key, err) end
end

function SendScriptCallback(name,...)
	local coop_ok, coop_srv = pcall(OnServer) -- COOP: no level yet = not a client
	local coop_safe = coop_ok and coop_srv == false -- COOP: remote client
	if (intercepts[name]) then
		for func_or_userdata,v in pairs(intercepts[name]) do
			if coop_safe then
				coop_cb_call(name, func_or_userdata, ...)
			elseif (type(func_or_userdata) == "function") then
'@
$cbNewA = $cbNewA.Replace("`r`n", "`n")
$cbOldB = @'
				func(...)
'@
$cbOldB = $cbOldB.Replace("`r`n", "`n")
$cbNewB = @'
				if coop_safe then coop_cb_call(name, func, ...) else func(...) end -- COOP
'@
$cbNewB = $cbNewB.Replace("`r`n", "`n")
Plan-Literal $cbFile 'dynamic_callbacks.lua: callbacks under pcall on a client' `
    'local coop_cb_logged = {}' $cbOldA $cbNewA
Plan-Literal $cbFile 'dynamic_callbacks.lua: timed updates under pcall on a client' `
    'coop_cb_call(name, func, ...)' $cbOldB $cbNewB

# ---- Edit 7: ui_main_menu.script: coop host has alife() too, the menu must treat it as non-solo ----
# Without it the host with A-Life loses the "Exit" button (the menu thinks it is a solo game).
Plan-Literal $menuScr 'ui_main_menu.script: coop_solo_alife() helper' `
    'local function coop_solo_alife()' `
    "class `"main_menu`" (CUIScriptWnd)`n" `
    ("-- COOP: true only in a real solo A-Life game. The coop host has alife() too, but the menu must behave as in the non-solo case.`nlocal function coop_solo_alife()`n`treturn alife() ~= nil and IsGameTypeSingle()`nend`n`nclass `"main_menu`" (CUIScriptWnd)`n")
Plan-Literal $menuScr 'ui_main_menu.script: use_instant_main_hover' `
    'use_instant_main_hover = not coop_solo_alife()' `
    'use_instant_main_hover = alife() == nil' `
    'use_instant_main_hover = not coop_solo_alife()'
Plan-Literal $menuScr 'ui_main_menu.script: shniaga_node' `
    'shniaga_node			= not coop_solo_alife() and' `
    'shniaga_node			= alife() == nil and' `
    'shniaga_node			= not coop_solo_alife() and'
Plan-Literal $menuScr 'ui_main_menu.script: main_quit' `
    'if not coop_solo_alife() and xml:NodeExist("main_quit", 0) then' `
    'if alife() == nil and xml:NodeExist("main_quit", 0) then' `
    'if not coop_solo_alife() and xml:NodeExist("main_quit", 0) then'
Plan-Literal $menuScr 'ui_main_menu.script: condition at line ~297' `
    'if ( not coop_solo_alife()) then' `
    'if ( alife() == nil) then' `
    'if ( not coop_solo_alife()) then'
Plan-Literal $menuScr 'ui_main_menu.script: condition at line ~399' `
    'if (coop_solo_alife()) then' `
    'if (alife() ~= nil) then' `
    'if (coop_solo_alife()) then'

# ---- Edit 8: main menu button COOP above EXIT (the connection window ui_coop_menu.script, ui_mm_coop*.xml and the strings come with the pack) ----
$coopXmlOld = '    <main_quit x="0" y="530" width="360" height="54" stretch="1">'
$coopXmlNew = @'
    <!-- COOP: coop menu button above EXIT -->
    <main_coop x="0" y="470" width="360" height="54" stretch="1">
        <texture>pf_fa_transparent</texture>
        <text x="76" y="0" width="260" height="54" font="ui_font_pf_fa_menu" align="l" vert_align="c">pf_fa_coop</text>
        <text_color>
            <e r="214" g="210" b="199"/>
            <h r="214" g="210" b="199"/>
            <t r="197" g="138" b="50"/>
            <d r="110" g="108" b="101"/>
        </text_color>
    </main_coop>

    <main_quit x="0" y="530" width="360" height="54" stretch="1">
'@
$coopXmlNew = $coopXmlNew.Replace("`r`n", "`n").TrimEnd("`n")
Plan-Literal $xml1 'ui_mm_main.xml: COOP button' '<main_coop ' $coopXmlOld $coopXmlNew
Plan-Literal $xml2 'ui_mm_main_16.xml: COOP button' '<main_coop ' $coopXmlOld $coopXmlNew

Plan-Literal $menuScr 'ui_main_menu.script: COOP button control' `
    'self.main_coop = xml:Init3tButton' `
    "`t`tself:Register(self.main_quit, `"btn_quit`")`n`tend`n" `
    ("`t`tself:Register(self.main_quit, `"btn_quit`")`n`tend`n`n`t-- COOP: coop menu button above EXIT, only in the startup main menu (no level loaded)`n`tif not coop_solo_alife() and not (level.present and level.present()) and xml:NodeExist(`"main_coop`", 0) then`n`t`tself.main_coop = xml:Init3tButton(`"main_coop`", self)`n`t`tself:Register(self.main_coop, `"btn_coop`")`n`tend`n")
Plan-Literal $menuScr 'ui_main_menu.script: COOP button hover' `
    'self.main_coop:IsCursorOverWindow()' `
    "`tfor index, hit in ipairs(self.main_hover_hits) do`n`t`tif hit:IsCursorOverWindow() then`n" `
    ("`t-- COOP: hover for the coop button (same selector as EXIT)`n`tif self.main_coop ~= nil and self.main_coop:IsCursorOverWindow() then`n`t`tlocal position = self.main_hover_selector:GetWndPos()`n`t`tposition.y = 470`n`t`tself.main_hover_selector:SetWndPos(position)`n`t`tself.main_hover_selector:Show(true)`n`t`treturn`n`tend`n`n`tfor index, hit in ipairs(self.main_hover_hits) do`n`t`tif hit:IsCursorOverWindow() then`n")
Plan-Literal $menuScr 'ui_main_menu.script: COOP button callback' `
    'self.OnButton_coop_clicked,' `
    "`tself:AddCallback(`"btn_quit_to_mm`"," `
    ("`tself:AddCallback(`"btn_coop`",`t`tui_events.BUTTON_CLICKED,`t`t`t`tself.OnButton_coop_clicked,`t`t`tself) -- COOP`n`tself:AddCallback(`"btn_quit_to_mm`",")
Plan-Literal $menuScr 'ui_main_menu.script: COOP window handler' `
    'function main_menu:OnButton_coop_clicked()' `
    "function main_menu:OnButton_load_clicked()`n" `
    ("-- COOP: coop connection window (ui_coop_menu.script)`nfunction main_menu:OnButton_coop_clicked()`n`tif self.coop_dlg == nil then`n`t`tself.coop_dlg = ui_coop_menu.coop_dialog()`n`t`tself.coop_dlg.owner = self`n`tend`n`tself.coop_dlg:Refresh()`n`tself.coop_dlg:ShowDialog(true)`n`tself:HideDialog()`n`tself:Show(false)`nend`n`nfunction main_menu:OnButton_load_clicked()`n")

# ---- Edits 9-11: Cord scripts that carry coop changes (stashes for every player, helmet quiet window, client update chain) ----
# The first path of each list is the ACTIVE copy (the addon that sorts last): it must match exactly. Other copies are patched when they match, else skipped.

$files9 = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzz_lz-nlc-art-cooking-dev\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
			impl.position_distance_sqr(actor_position, slot.point) > DEMATERIALIZE_DISTANCE_SQR) then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			impl.coop_min_distance_sqr(actor_position, slot.point) > DEMATERIALIZE_DISTANCE_SQR) then -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 1/16 (orig. line 1968)' $n $o $n
$o = @'
function remember_actor_item(item)
	local server_item = item and alife():object(item:id(), true) or nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function remember_actor_item(item)
	if alife() == nil then return end -- COOP: client has no A-Life (the solo hero's item callback fires there on disconnect)
	local server_item = item and alife():object(item:id(), true) or nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 2/16 (orig. line 3146)' $n $o $n
$o = @'
	if actor_position and impl.position_distance_sqr(actor_position, point) <= MATERIALIZE_DISTANCE_SQR then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if actor_position and impl.coop_min_distance_sqr(actor_position, point) <= MATERIALIZE_DISTANCE_SQR then -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 3/16 (orig. line 3932)' $n $o $n
$o = @'
		impl.position_distance_sqr(actor_position, slot.point) >=
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		impl.coop_min_distance_sqr(actor_position, slot.point) >=
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 4/16 (orig. line 4351)' $n $o $n
$o = @'
	local count = 0
	if check_discovery then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local count = 0
	local coop_seen = {}
	if check_discovery then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 5/16 (orig. line 4361)' $n $o $n
$o = @'
	if check_discovery then
		-- Reuse the manager's existing spatial index. At the current maximum
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if check_discovery then
		for _, actor_position in ipairs(impl.coop_positions or { actor_position }) do -- COOP: every player
		-- Reuse the manager's existing spatial index. At the current maximum
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 6/16 (orig. line 4362)' $n $o $n
$o = @'
								count = count + 1
								work[count] = index
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
								if not coop_seen[index] then
									coop_seen[index] = true
									count = count + 1
									work[count] = index
								end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 7/16 (orig. line 4380)' $n $o $n
$o = @'
			end
		end
	end
	if check_markers then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			end
		end
		end -- COOP: players
	end
	if check_markers then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 8/16 (orig. line 4388)' $n $o $n
$o = @'
	if not check_markers and actor_position.x == state.discovery_x and
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not check_markers and not impl.coop_multi and actor_position.x == state.discovery_x and
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 9/16 (orig. line 4415)' $n $o $n
$o = @'
	end
	if discovered_any then news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil) end
	return actor_position
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
	return actor_position
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 10/16 (orig. line 4435)' $n $o $n
$o = @'
function on_inventory_box_open(box)
	if not SYSTEM_ENABLED then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function on_inventory_box_open(box)
	-- COOP: a client has no A-Life; the host runs the search for it (coop_net.script, "boxopen")
	if alife() == nil then
		if box and coop_net and coop_net.send_host then coop_net.send_host("boxopen", tostring(box:id())) end
		return false
	end
	if not SYSTEM_ENABLED then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 11/16 (orig. line 5687)' $n $o $n
$o = @'
	local point_distance_sqr = impl.position_distance_sqr(actor_position, slot.point)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local point_distance_sqr = impl.coop_min_distance_sqr(actor_position, slot.point) -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 12/16 (orig. line 5856)' $n $o $n
$o = @'
end

function update()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
end

-- COOP: positions of all coop players (the host's own actor included). Stashes are materialised, discovered and retired around EVERY player,
-- not only around the host. impl.coop_positions is refreshed at the start of every update().
function impl.coop_refresh_positions()
	local list = {}
	pcall(function()
		local reg = coop_actor and coop_actor.players and coop_actor.players() or nil
		if reg then
			for _, o in pairs(reg) do
				local alive = true
				pcall(function() alive = o:alive() end)
				if alive then list[#list + 1] = o:position() end
			end
		end
	end)
	if #list == 0 and db.actor then list[1] = db.actor:position() end
	impl.coop_positions = list
	impl.coop_multi = #list > 1
end

-- COOP: squared distance from a point to the nearest coop player (falls back to the given actor position)
function impl.coop_min_distance_sqr(actor_position, point)
	local best = impl.position_distance_sqr(actor_position, point)
	local list = impl.coop_positions
	if list then
		for i = 1, #list do
			local d = impl.position_distance_sqr(list[i], point)
			if d < best then best = d end
		end
	end
	return best
end

-- COOP: replicate the discovered-stash map marks to the clients (host only; channel: coop_net.script).
-- The full list is sent when it changes and every 20 s (late join). Format: "<box id>,<tier letter>,<eye 0/1>;" per stash.
function impl.coop_sync_markers(now)
	if now < (impl.coop_next_sync or 0) then return end
	impl.coop_next_sync = now + 300 -- COOP: was 2000, faster marks for clients
	local parts, count = {}, 0
	for _, slot in ipairs(slots) do
		if count < 450 and slot.id and slot.state and slot.state.discovered and
			not slot.state.depleted and tier_data[slot.tier] and impl.marker_box(slot) then
			count = count + 1
			parts[count] = slot.id .. "," .. string.sub(slot.tier, 1, 1) .. "," ..
				(slot.state.item_taken == true and "1" or "0") .. ";"
		end
	end
	local payload = table.concat(parts)
	if payload ~= impl.coop_last_payload or now >= (impl.coop_next_full or 0) then
		impl.coop_last_payload = payload
		impl.coop_next_full = now + 20000
		coop_net.send("stash", payload)
	end
end

function update()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 13/16 (orig. line 5900)' $n $o $n
$o = @'
	local now = time_global()
	local actor_position = nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local now = time_global()
	impl.coop_refresh_positions() -- COOP: all players
	local actor_position = nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 14/16 (orig. line 5903)' $n $o $n
$o = @'
	impl.update_stash_markers(now, actor_position)
	local current_physical = impl.retire_far_undiscovered(actor_position)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	impl.update_stash_markers(now, actor_position)
	pcall(impl.coop_sync_markers, now) -- COOP: marks for the coop clients
	local current_physical = impl.retire_far_undiscovered(actor_position)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 15/16 (orig. line 5929)' $n $o $n
$o = @'
	end
	if discovered_any then news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil) end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 16/16 (orig. line 5946)' $n $o $n

$files10 = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzz_lz-nlc-art-cooking-dev\scripts\lz_nm_equipment.script'),(Join-Path $GameDir 'ixr_addons\zz_lz-new-mechanics\scripts\lz_nm_equipment.script'))
$o = @'
	local current_section = helmet and helmet:section() or nil
	if not state.helmet_slot_initialized then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local current_section = helmet and helmet:section() or nil
	-- COOP: helmfix. In coop the start kit arrives in a batch after the actor spawns, so the helmet slot flaps for a moment and the
	-- unequip/equip pair played in a random order. For every new actor object (a respawn is a new object) follow the slot silently
	-- for a few seconds and play animations only for real changes after that. Solo is untouched.
	if _G.IsGameTypeSingle ~= nil and IsGameTypeSingle() == false then
		local coop_now = time_global()
		local coop_aid = db.actor:id()
		if state.coop_helm_actor_id ~= coop_aid then
			state.coop_helm_actor_id = coop_aid
			state.coop_helm_quiet_until = coop_now + 10000
			state.pending_helmet_animation = nil
			state.pending_helmet_animation_next = nil
		end
		if coop_now < (state.coop_helm_quiet_until or 0) then
			state.helmet_slot_initialized = true
			state.helmet_slot_id = current_id
			state.helmet_slot_section = current_section
			return
		end
	end
	if not state.helmet_slot_initialized then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files10 'lz_nm_equipment.script (helmet): hunk 1/1 (orig. line 1530)' $n $o $n

$files11 = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-anomaly-scanner\scripts\lz_new_mechanics.script'),(Join-Path $GameDir 'ixr_addons\zzzzzzzzz_lz-nlc-art-cooking-dev\scripts\lz_new_mechanics.script'),(Join-Path $GameDir 'ixr_addons\zz_lz-new-mechanics\scripts\lz_new_mechanics.script'))
$o = @'
	lz_nm_world.update_sleep()
	if lz_orders and lz_orders.update then lz_orders.update() end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	lz_nm_world.update_sleep()
	-- COOP: helmfix. A coop client has no alife(): lz_orders.update and update_cleanup walk the server objects and threw on every
	-- tick, which aborted the whole chain (the helmet animation never ran). On the client run only the local helmet step.
	if alife() == nil then
		lz_nm_equipment.update_headgear_slot()
		return
	end
	if lz_orders and lz_orders.update then lz_orders.update() end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files11 'lz_new_mechanics.script (client chain): hunk 1/1 (orig. line 343)' $n $o $n

$files12 = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzzz_pf-procedural-anomalies-test\scripts\se_zones.script'))
$o = @'
local function pf_actor_distance_sqr(zone)
	local simulator = alife()
	local actor = simulator and simulator:actor()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: in coop alife():actor() is the unmoving solo hero (a ghost at the spawn point), so only the zones around the spawn ever came online.
-- The engine function alife():coop_player_distance_sqr(pos) returns the squared distance to the NEAREST LIVING PLAYER (to the hero in single player
-- or when coop_alife_switch is 0). pf_coop_dist_state: nil = not probed yet, true/false = the engine has / has not that function.
local pf_coop_dist_state = nil
local function pf_actor_distance_sqr(zone)
	local simulator = alife()
	if simulator and pf_coop_dist_state ~= false then -- COOP
		local ok, d = pcall(function() return simulator:coop_player_distance_sqr(zone.position) end)
		if ok and type(d) == "number" then
			pf_coop_dist_state = true
			return d
		end
		if pf_coop_dist_state == nil then pf_coop_dist_state = false end
	end
	local actor = simulator and simulator:actor()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files12 'se_zones.script (zones by the distance to the nearest player): hunk 1/1 (orig. line 100)' $n $o $n

# COOP: edits 13 and 14 are CHAINED: edit 14 inserts lines inside the text that edit 13 added (registry, find_next_state_check, equipped_ids,
# collect_eligible_items, end block), so on a file that is already at edit 14 or later the markers of edit 13 no longer match and the edit would be
# planned a second time (STOP / a doubled block). The file state is checked once below: when the end block of edit 14 is there, edits 13 and 14 are skipped.
# Edit 15 only adds text, its markers stay valid, so it needs no such check.
function Plan-LiteralChain([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if ($script:ordersAt14) { return }
    Plan-LiteralMulti $files $label $marker $old $new
}

# COOP: edit 17 REPLACES the block that edit 16 added, so on a file that already has edit 17 the hunk of edit 16 must be skipped (its marker is gone and it would insert the block again).
function Plan-LiteralChain17([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if ($script:ordersAt17) { return }
    Plan-LiteralMulti $files $label $marker $old $new
}

# Edit 13: personal orders (lz_orders). Only the ACTIVE copy of the script is patched (the later addon name wins; the client error lz_orders:1350 lands in it).
$files13 = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzz_lz-nlc-art-cooking-dev\scripts\lz_orders.script'))
$script:ordersAt14 = $false
$ordersFile = $files13[0]
if (Test-Path -LiteralPath $ordersFile) {
    if ((Get-CurrentText $ordersFile).Contains('function coop_on_deliver(actor_id, payload)')) {
        $script:ordersAt14 = $true
        Write-Host '[ALREADY] lz_orders.script (personal orders + delivery + payment of a client): edits 13 and 14 are in place'
    }
}
$script:ordersAt17 = $false
if (Test-Path -LiteralPath $ordersFile) {
    if ((Get-CurrentText $ordersFile).Contains('-- COOP: personal orders, step 5b. CLIENT: the map mark of an order is bound to its task')) { $script:ordersAt17 = $true }
}
$o = @'
	points_spawned_for_session = false
}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	points_spawned_for_session = false
}

-- COOP: personal orders. The board (slots, schedule, next_refresh, order_counter) is ONE for the whole world: the host generates and refreshes it.
-- The accepted orders (active) and the delivered orders waiting for the payment (pending) belong to a player. The file-local lists active/pending
-- stay the lists of the "current player", so the solo logic below is unchanged; coop_players keeps the lists of every player by the player key.
-- The host acts for a client with impl.coop_run_as(key, actor, fn) (the end of this file): the lists are switched and coop_remote_key is set, so the
-- effects that belong to a machine (messages, tasks, map marks) go to that player instead of the host.
local coop_players = {}
local coop_host_key = nil
local coop_remote_key = nil   -- the player the host is acting for, nil = the host itself
local coop_remote_actor = nil -- that player actor object (host side)

-- COOP: the player key is the name of the player actor object (the engine names the actor object after the player nick).
function impl.coop_key_of(obj)
	if not obj then return nil end
	local ok, name = pcall(function() return obj:name() end)
	if ok and name and name ~= "" then return name end
	return nil
end

-- COOP: called when the host lists are loaded (the end of initialize_state): they become the lists of the host player.
function impl.coop_register_host()
	coop_host_key = impl.coop_key_of(db.actor) or "host"
	coop_players = {}
	coop_players[coop_host_key] = { active = active, pending = pending }
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
end

-- COOP: calls fn(order) for the orders of EVERY player (world level checks: busy clients, used templates, the next deadline).
function impl.coop_for_each(kind, fn)
	local seen = false
	for _, lists in pairs(coop_players) do
		seen = true
		for _, order in ipairs(lists[kind]) do fn(order) end
	end
	if not seen then
		-- the registry is empty while the state is being loaded: the current lists are the only ones
		local current = (kind == "active") and active or pending
		for _, order in ipairs(current) do fn(order) end
	end
end

-- COOP: the lists of the host player (the save file holds these, whoever is the current player)
function impl.coop_host_lists()
	local lists = coop_host_key and coop_players[coop_host_key] or nil
	if lists then return lists.active, lists.pending end
	return active, pending
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 1/24 (registry block (after the impl table))' $n $o $n
$o = @'
	schedule, next_refresh, slots, active, pending = {}, {}, {}, {}, {}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	schedule, next_refresh, slots, active, pending = {}, {}, {}, {}, {}
	coop_players, coop_host_key = {}, nil -- COOP: the registry is rebuilt at the end of initialize_state
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 2/24 (initialize_state: reset the registry)' $n $o $n
$o = @'
	state_loaded = true
	save_state()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	state_loaded = true
	impl.coop_register_host() -- COOP: personal orders, the loaded lists are the host lists
	save_state()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 3/24 (initialize_state: register the host lists)' $n $o $n
$o = @'
	local active_parts = {}
	for _, order in ipairs(active) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local host_active, host_pending = impl.coop_host_lists() -- COOP: the save file holds the host lists, whoever is the current player
	local active_parts = {}
	for _, order in ipairs(host_active) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 4/24 (save_state: host active list)' $n $o $n
$o = @'
	local pending_parts = {}
	for _, order in ipairs(pending) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local pending_parts = {}
	for _, order in ipairs(host_pending) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 5/24 (save_state: host pending list)' $n $o $n
$o = @'
	for index = 1, SLOT_COUNT do mark(slots[index]) end
	for _, order in ipairs(active) do mark(order.template_id) end
	return used
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	for index = 1, SLOT_COUNT do mark(slots[index]) end
	impl.coop_for_each("active", function(order) mark(order.template_id) end) -- COOP: the orders of every player
	return used
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 6/24 (used_templates: orders of every player)' $n $o $n
$o = @'
	for _, order in ipairs(active) do mark(order.template_id) end
	for _, order in ipairs(pending) do mark(order.template_id) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	-- COOP: the orders of every player
	impl.coop_for_each("active", function(order) mark(order.template_id) end)
	impl.coop_for_each("pending", function(order) mark(order.template_id) end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 7/24 (used_clients: orders of every player)' $n $o $n
$o = @'
	for _, order in ipairs(active) do
		if order.deadline_at and (not result or order.deadline_at < result) then result = order.deadline_at end
	end
	for _, order in ipairs(pending) do
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
		local available_at = order.delivered_at + DROP_POINT_COOLDOWN
		if available_at > now and (not result or available_at < result) then result = available_at end
	end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	-- COOP: the deadlines and the payment times of every player
	impl.coop_for_each("active", function(order)
		if order.deadline_at and (not result or order.deadline_at < result) then result = order.deadline_at end
	end)
	impl.coop_for_each("pending", function(order)
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
		local available_at = order.delivered_at + DROP_POINT_COOLDOWN
		if available_at > now and (not result or available_at < result) then result = available_at end
	end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 8/24 (find_next_state_check: every player)' $n $o $n
$o = @'
local function message(id_or_text)
	if db.actor and news_manager and news_manager.send_tip then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function message(id_or_text)
	if coop_remote_key then -- COOP: the text goes to the player the host is acting for
		impl.coop_tell(coop_remote_key, id_or_text)
		return
	end
	if db.actor and news_manager and news_manager.send_tip then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 9/24 (message: to the player the host acts for)' $n $o $n
$o = @'
function impl.give_native_task(order)
	if not db.actor then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.give_native_task(order)
	if not db.actor then return end
	if coop_remote_key then return end -- COOP: the task of a client is made on the client machine
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 10/24 (give_native_task: not for a client)' $n $o $n
$o = @'
function impl.finish_native_task(order, state)
	if not db.actor then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.finish_native_task(order, state)
	if not db.actor then return end
	if coop_remote_key then return end -- COOP: the task of a client is made on the client machine
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 11/24 (finish_native_task: not for a client)' $n $o $n
$o = @'
local function refresh_point_markers()
	for point_id, _ in pairs(drop_points) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function refresh_point_markers()
	if coop_remote_key then return end -- COOP: the map marks of a client are made on the client machine
	for point_id, _ in pairs(drop_points) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 12/24 (refresh_point_markers: not for a client)' $n $o $n
$o = @'
	if #points == 0 or not db.actor then return nil end
	local actor_position = db.actor:position()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if #points == 0 or not db.actor then return nil end
	local actor_position = (coop_remote_actor or db.actor):position() -- COOP: the nearest dropbox to the player who accepts
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 13/24 (choose_drop_point: nearest to the player who accepts)' $n $o $n
$o = @'
	local result = {}
	if not db.actor then return result end
	for slot = 1, 16 do
		local item = db.actor:item_in_slot(slot)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
	if not owner then return result end
	for slot = 1, 16 do
		local item = owner:item_in_slot(slot)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 14/24 (equipped_ids: inventory of the player)' $n $o $n
$o = @'
	local result = {}
	if not db.actor then return result end
	local equipped = equipped_ids()
	local function collect(_, item)
		if not item or equipped[item:id()] or db.actor:is_on_belt(item) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
	if not owner then return result end
	local equipped = equipped_ids()
	local function collect(_, item)
		if not item or equipped[item:id()] or owner:is_on_belt(item) then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 15/24 (collect_eligible_items: inventory of the player (1/2))' $n $o $n
$o = @'
	db.actor:iterate_inventory(collect, db.actor)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	owner:iterate_inventory(collect, owner)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 16/24 (collect_eligible_items: inventory of the player (2/2))' $n $o $n
$o = @'
function accept_order(slot_index)
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function accept_order(slot_index)
	if alife() == nil then return impl.coop_client_accept(slot_index) end -- COOP: a coop client asks the host
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 17/24 (accept_order: a client asks the host)' $n $o $n
$o = @'
		utf8_text(order_title(entry)), utf8_text(point_name(order.point_id))
	))
	refresh_ui()
	return true
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		utf8_text(order_title(entry)), utf8_text(point_name(order.point_id))
	))
	refresh_ui()
	impl.coop_push_all() -- COOP: the taken slot disappears on every client board
	return true
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 18/24 (accept_order: the board changed for every player)' $n $o $n
$o = @'
		if impl.fail_expired(now) then changed = true end
		if impl.pay_due_orders(now) then changed = true end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if impl.fail_expired(now) then changed = true end
		if impl.coop_maintain_remote(now) then changed = true end -- COOP: the same for the clients
		if impl.pay_due_orders(now) then changed = true end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 19/24 (update: orders of the clients expire)' $n $o $n
$o = @'
	if changed or refresh_due then refresh_ui() end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if changed or refresh_due then refresh_ui() end
	if changed then impl.coop_push_all() end -- COOP: every client sees the new board
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 20/24 (update: push the new board to the clients)' $n $o $n
$o = @'
function get_board_state()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_board_state()
	if alife() == nil then return impl.coop_client_state() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 21/24 (get_board_state: client)' $n $o $n
$o = @'
function get_available_orders()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_available_orders()
	if alife() == nil then return impl.coop_client_avail() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 22/24 (get_available_orders: client)' $n $o $n
$o = @'
function get_accepted_orders()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_accepted_orders()
	if alife() == nil then return impl.coop_client_accepted() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 23/24 (get_accepted_orders: client)' $n $o $n
$o = @'
class "lz_nm_order_dropbox_binder" (object_binder)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: personal orders, step 2. HOST: a client asks for its board (coop_on_request) or takes a slot (coop_on_accept); the host does it with the
-- lists of that player and sends the result back through coop_net (the handlers are registered in coop_net.script). CLIENT: the getters above return
-- the last snapshot of the host; "accept" is a request to the host. A snapshot is two messages (ordsnapa: the board, ordsnapb: the accepted orders)
-- addressed by the player key; every client reads only its own. The texts are made on the host (the host language).
local COOP_GS, COOP_RS, COOP_US = "\29", "\30", "\31"
local COOP_AVAIL_FIELDS = { "slot", "title", "descr", "items", "deadline", "reward", "can_accept" }
local COOP_ACCEPTED_FIELDS = { "id", "title", "descr", "items", "deadline", "reward", "status", "sort_time", "pending" }
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
local COOP_BOOL_FIELDS = { can_accept = true, pending = true }
local COOP_ASK_AGAIN_MS = 30000

local function coop_enc_records(list, fields)
	local records = {}
	for _, row in ipairs(list or {}) do
		local cells = {}
		for i, name in ipairs(fields) do
			local value = row[name]
			if value == nil then value = "" end
			cells[i] = (string.gsub(tostring(value), "[\29\30\31]", " "))
		end
		table.insert(records, table.concat(cells, COOP_US))
	end
	return table.concat(records, COOP_RS)
end

local function coop_dec_records(text, fields)
	local list = {}
	if not text or text == "" then return list end
	for _, record in ipairs(split(text, COOP_RS)) do
		local cells = split(record, COOP_US)
		local row = {}
		for i, name in ipairs(fields) do
			local value = cells[i] or ""
			if COOP_NUMBER_FIELDS[name] then
				value = tonumber(value) or 0
			elseif COOP_BOOL_FIELDS[name] then
				value = (value == "true")
			end
			row[name] = value
		end
		table.insert(list, row)
	end
	return list
end

-- HOST: runs fn as the player `key` (its lists, its inventory, effects to it). The host lists and the shared board are not touched.
function impl.coop_run_as(key, actor_obj, fn)
	initialize_state()
	if not state_loaded or not key or key == coop_host_key then return false end
	local lists = coop_players[key]
	if not lists then
		lists = { active = {}, pending = {} }
		coop_players[key] = lists
	end
	local saved_active, saved_pending = active, pending
	local saved_key, saved_actor = coop_remote_key, coop_remote_actor
	active, pending = lists.active, lists.pending
	coop_remote_key, coop_remote_actor = key, actor_obj
	local ok, err = pcall(fn)
	active, pending = saved_active, saved_pending
	coop_remote_key, coop_remote_actor = saved_key, saved_actor
	if not ok then
		printf("! [coop-orders] action for [%s] failed: %s", tostring(key), tostring(err))
		return false
	end
	return true
end

-- HOST: remember the actor object id of the player (it changes at every respawn; the key does not)
function impl.coop_track(key, actor_obj)
	local lists = coop_players[key]
	if not lists then
		lists = { active = {}, pending = {} }
		coop_players[key] = lists
	end
	if actor_obj then lists.actor_id = actor_obj:id() end
end

-- HOST: a text for the player (shown by its machine)
function impl.coop_tell(key, text)
	pcall(function() coop_net.send("ordmsg", tostring(key) .. COOP_GS .. tostring(text)) end)
end

-- HOST: the board and the accepted orders of the player, as the PDA of that player would read them
function impl.coop_send_snapshot(key, actor_obj)
	local out = {}
	local done = impl.coop_run_as(key, actor_obj, function()
		out.state = get_board_state()
		out.avail = get_available_orders()
		out.accepted = get_accepted_orders()
	end)
	if not done or not out.state then return end
	local head = tostring(key) .. COOP_GS
	local part_a = head .. tostring(out.state.active) .. "," .. tostring(out.state.limit) .. "," .. (out.state.point_ready and "1" or "0")
		.. COOP_GS .. coop_enc_records(out.avail, COOP_AVAIL_FIELDS)
	local part_b = head .. coop_enc_records(out.accepted, COOP_ACCEPTED_FIELDS)
	pcall(function()
		coop_net.send("ordsnapa", part_a)
		coop_net.send("ordsnapb", part_b)
	end)
end

-- HOST: every known client gets its snapshot (the board changed)
function impl.coop_push_all()
	local keys = {}
	for key, _ in pairs(coop_players) do
		if key ~= coop_host_key then table.insert(keys, key) end
	end
	for _, key in ipairs(keys) do
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_send_snapshot(key, obj)
	end
end

-- HOST: the orders of the clients expire like the orders of the host (the payment of the clients is a later step)
function impl.coop_maintain_remote(now)
	local changed = false
	local keys = {}
	for key, _ in pairs(coop_players) do
		if key ~= coop_host_key then table.insert(keys, key) end
	end
	for _, key in ipairs(keys) do
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
		end)
	end
	return changed
end

-- HOST: called from coop_net when a client opens its orders tab
function coop_on_request(actor_id)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	impl.coop_send_snapshot(key, obj)
end

-- HOST: called from coop_net when a client takes a slot of the board
function coop_on_accept(actor_id, payload)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	local slot = tonumber(payload)
	local accepted = false
	impl.coop_run_as(key, obj, function() accepted = accept_order(slot) end)
	if not accepted then impl.coop_send_snapshot(key, obj) end -- a refused request: show the real board
end

-- CLIENT: the last snapshot of the host
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false }

function impl.coop_client_ask()
	if coop_cli.refreshing then return end
	local now = time_global()
	if coop_cli.asked_at and now - coop_cli.asked_at < COOP_ASK_AGAIN_MS then return end
	coop_cli.asked_at = now
	pcall(function() coop_net.send_host("ordreq", "") end)
end

function impl.coop_client_state()
	impl.coop_client_ask()
	return coop_cli.state or { active = 0, limit = ACTIVE_LIMIT, point_ready = false }
end

function impl.coop_client_avail()
	impl.coop_client_ask()
	return coop_cli.avail
end

function impl.coop_client_accepted()
	impl.coop_client_ask()
	return coop_cli.accepted
end

function impl.coop_client_accept(slot_index)
	local slot = tonumber(slot_index)
	if not slot then return false end
	pcall(function() coop_net.send_host("ordacc", tostring(slot)) end)
	return true
end

-- CLIENT: called from coop_net (part "a" = the board, "b" = the accepted orders)
function coop_on_snapshot(part, payload)
	if alife() ~= nil or not db.actor then return end
	local key, body = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	if part == "a" then
		local head, list = string.match(body, "^([^\29]*)\29(.*)$")
		local active_s, limit_s, ready_s = string.match(head or "", "^(%d+),(%d+),(%d)$")
		coop_cli.state = {
			active = tonumber(active_s) or 0,
			limit = tonumber(limit_s) or ACTIVE_LIMIT,
			point_ready = (ready_s == "1")
		}
		coop_cli.avail = coop_dec_records(list, COOP_AVAIL_FIELDS)
	else
		coop_cli.accepted = coop_dec_records(body, COOP_ACCEPTED_FIELDS)
	end
	coop_cli.refreshing = true
	pcall(refresh_ui)
	coop_cli.refreshing = false
end

-- CLIENT: a text of the host for this player
function coop_on_message(payload)
	if alife() ~= nil or not db.actor then return end
	local key, text = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	if news_manager and news_manager.send_tip then
		news_manager.send_tip(db.actor, text, nil, nil, nil, nil)
	end
end

class "lz_nm_order_dropbox_binder" (object_binder)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 24/24 (end block: coop_run_as, snapshots, handlers)' $n $o $n

# Edit 14: delivery at a dropbox and the payment for a client (the same active copy of lz_orders as edit 13; it applies after it, in memory, on a fresh install too).
$files14 = $files13
$o = @'
local coop_remote_actor = nil -- that player actor object (host side)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local coop_remote_actor = nil -- that player actor object (host side)
local coop_remote_box = nil   -- COOP: the dropbox (object id) the client looked at when it pressed the use key (host side, only while its delivery runs)
local COOP_DELIVER_DISTANCE_SQR = 36 -- COOP: a client may deliver at most (USE_DISTANCE + 3) meters from the box (the host checks it by itself)

-- COOP: a line in userdata\logs\coop_lua.log (the printf of this script does not reach any log file)
function impl.coop_log(text)
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write(tostring(text) .. "\n") f:close() end
	end)
end

-- COOP: whose inventory the order logic reads: the actor object the host acts for, or the host actor. A remote player without an actor object
-- (dead, away) gives nil, so the inventory of the host is never used for a client.
function impl.coop_owner()
	if coop_remote_key then return coop_remote_actor end
	return db.actor
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 1/12 (registry: coop_remote_box, coop_log, coop_owner)' $n $o $n
$o = @'
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
	impl.coop_log("[coop-orders] host player key = " .. tostring(coop_host_key))
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 2/12 (host key line to coop_lua.log)' $n $o $n
$o = @'
local function equipped_ids()
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function equipped_ids()
	local result = {}
	local owner = impl.coop_owner() -- COOP: the inventory of the player the host acts for (never the host inventory for a client)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 3/12 (equipped_ids owner)' $n $o $n
$o = @'
local function collect_eligible_items()
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function collect_eligible_items()
	local result = {}
	local owner = impl.coop_owner() -- COOP: the inventory of the player the host acts for (never the host inventory for a client)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 4/12 (collect_eligible_items owner)' $n $o $n
$o = @'
		if now >= order.payment_at then
			local entry = template_for(order.template_id)
			if entry then
				local reward = impl.order_reward(order, entry)
				db.actor:give_money(reward)
				if game_stats and game_stats.money_quest_update then game_stats.money_quest_update(reward) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if now >= order.payment_at and coop_remote_key and not coop_remote_actor then
			-- COOP: the player is dead or away: the payment waits for a living actor, the next try is in 30 game seconds
			order.payment_retry_at = now + 30
		elseif now >= order.payment_at then
			local entry = template_for(order.template_id)
			if entry then
				local reward = impl.order_reward(order, entry)
				local payee = coop_remote_actor or db.actor -- COOP: the money goes to the player who delivered (the engine GiveMoney pays a client actor on the host)
				payee:give_money(reward)
				if not coop_remote_key and game_stats and game_stats.money_quest_update then game_stats.money_quest_update(reward) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 5/12 (pay_due_orders: pay the player who delivered)' $n $o $n
$o = @'
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local pay_at = order.payment_retry_at or order.payment_at -- COOP: an unpaid order of an absent player is checked every 30 game seconds, not every update
		if pay_at and (not result or pay_at < result) then result = pay_at end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 6/12 (find_next_state_check: payment_retry_at)' $n $o $n
$o = @'
	xr_effects.scenario_autosave(db.actor, nil, {"st_save_lz_order_completed"})
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not coop_remote_key then -- COOP: no autosave of the host for the delivery of a client
		xr_effects.scenario_autosave(db.actor, nil, {"st_save_lz_order_completed"})
	end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 7/12 (deliver_order: no host autosave for a client)' $n $o $n
$o = @'
local function dropbox_at_crosshair()
	if not db.actor or level.get_target_dist() > USE_DISTANCE then return nil end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function dropbox_at_crosshair()
	if coop_remote_key then -- COOP: the host acts for a client: the box is the one the client looked at (its id came with the request); the host checks it
		local owner = coop_remote_actor
		if not owner or not coop_remote_box then return nil end
		for point_id, _ in pairs(drop_points) do
			local point = point_object(point_id, false)
			if point and point.id == coop_remote_box then
				if point.position then
					local at = owner:position()
					local dx = at.x - point.position.x
					local dy = at.y - point.position.y
					local dz = at.z - point.position.z
					if dx * dx + dy * dy + dz * dz > COOP_DELIVER_DISTANCE_SQR then return nil end
				end
				local box_id = coop_remote_box
				return { id = function() return box_id end }
			end
		end
		return nil
	end
	if not db.actor or level.get_target_dist() > USE_DISTANCE then return nil end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 8/12 (dropbox_at_crosshair: remote branch)' $n $o $n
$o = @'
function try_deliver_at_dropbox()
	initialize_state()
	local box = dropbox_at_crosshair()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function try_deliver_at_dropbox()
	if alife() == nil then return impl.coop_client_deliver() end -- COOP: a coop client asks the host to deliver
	initialize_state()
	local box = dropbox_at_crosshair()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 9/12 (try_deliver_at_dropbox: client branch)' $n $o $n
$o = @'
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_send_snapshot(key, obj)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local obj = impl.coop_actor_of(key) -- COOP: the living actor object of the player (nil when dead or away)
		impl.coop_send_snapshot(key, obj)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 10/12 (coop_push_all: coop_actor_of)' $n $o $n
$o = @'
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
		end)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local obj = impl.coop_actor_of(key) -- COOP: the living actor object of the player (nil when dead or away)
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
			if impl.pay_due_orders(now) then changed = true end -- COOP: the payment of the delivered orders of a client
		end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 11/12 (coop_maintain_remote: payment)' $n $o $n
$o = @'
class "lz_nm_order_dropbox_binder" (object_binder)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
function impl.coop_actor_of(key)
	local found = nil
	pcall(function() found = level.object(key) end)
	if found and impl.coop_key_of(found) == key and found:alive() then return found end
	local lists = coop_players[key]
	local tracked = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
	if tracked and impl.coop_key_of(tracked) == key and tracked:alive() then return tracked end
	return nil
end

-- CLIENT: is this game object a dropbox of the orders (the section, or the place of one of the points)
function impl.coop_is_dropbox_object(object)
	if object:section() == "lz_nm_order_dropbox" then return true end
	local at = object:position()
	for _, point in pairs(drop_points) do
		if point.position then
			local dx = at.x - point.position[1]
			local dy = at.y - point.position[2]
			local dz = at.z - point.position[3]
			if dx * dx + dy * dy + dz * dz <= 4 then return true end
		end
	end
	return false
end

-- CLIENT: the use key at a dropbox: the host checks the items, takes them from the inventory of this player and pays later
local COOP_DELIVER_AGAIN_MS = 700
local coop_deliver_sent_at = nil
function impl.coop_client_deliver()
	if not db.actor then return false end
	local ok, box = pcall(function()
		if level.get_target_dist() > USE_DISTANCE then return nil end
		local object = level.get_target_obj()
		if object and impl.coop_is_dropbox_object(object) then return object end
		return nil
	end)
	if not ok or not box then return false end
	local now = time_global()
	if coop_deliver_sent_at and now - coop_deliver_sent_at < COOP_DELIVER_AGAIN_MS then return true end
	coop_deliver_sent_at = now
	pcall(function() coop_net.send_host("ordput", tostring(box:id())) end)
	return true
end

-- HOST: called from coop_net when a client pressed the use key at a dropbox (payload = the object id of the box)
function coop_on_deliver(actor_id, payload)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	local box_id = tonumber(payload)
	if not box_id then return end
	local before = #coop_players[key].pending
	local handled = false
	coop_remote_box = box_id
	impl.coop_run_as(key, obj, function() handled = try_deliver_at_dropbox() end)
	coop_remote_box = nil
	local after = #coop_players[key].pending
	impl.coop_log(string.format("[coop-orders] deliver key=%s box=%s handled=%s pending %d -> %d", tostring(key), tostring(box_id), tostring(handled), before, after))
	if after ~= before then
		impl.coop_push_all() -- the dropbox is on cooldown now: every board changes
	else
		impl.coop_send_snapshot(key, obj) -- the progress of the items changed for this player
	end
end

class "lz_nm_order_dropbox_binder" (object_binder)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 12/12 (end block: coop_actor_of, client delivery, coop_on_deliver)' $n $o $n

# Edit 15: the tasks and the dropbox tip of a client (the same active copy of lz_orders; it applies after edit 14).
$files15 = $files13
$o = @'
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local COOP_TASK_FIELDS = { "id", "title", "descr", "point" } -- COOP: the native task of an order; the client makes the task itself (the task manager is per machine)
local COOP_TASKS_MAX_BYTES = 6800
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 1/5 (task record fields)' $n $o $n
$o = @'
		out.accepted = get_accepted_orders()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		out.accepted = get_accepted_orders()
		out.tasks = impl.coop_task_records()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 2/5 (snapshot: collect the tasks)' $n $o $n
$o = @'
		coop_net.send("ordsnapb", part_b)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		coop_net.send("ordsnapb", part_b)
		if out.tasks then coop_net.send("ordtasks", impl.coop_tasks_payload(head, out.tasks)) end -- COOP: after the parts above: the client already knows which orders are delivered
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 3/5 (snapshot: send the tasks)' $n $o $n
$o = @'
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false }
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false, task_records = nil, tasks = {}, task_sync_at = nil, tick_at = nil }
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 4/5 (client state: tasks)' $n $o $n
$o = @'
-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- HOST: the native tasks of the player (read in the context of that player, see coop_run_as). The text is made on the host.
function impl.coop_task_records()
	local list = {}
	for _, order in ipairs(active) do
		local entry = template_for(order.template_id)
		if entry then
			table.insert(list, { id = order.id, title = order_title(entry), descr = task_description(order), point = order.point_id })
		end
	end
	return list
end

-- HOST: the message of the tasks (the player key + the records). Too long for the channel: the titles only.
function impl.coop_tasks_payload(head, list)
	local payload = head .. coop_enc_records(list, COOP_TASK_FIELDS)
	if #payload > COOP_TASKS_MAX_BYTES then
		for _, row in ipairs(list) do row.descr = "" end
		payload = head .. coop_enc_records(list, COOP_TASK_FIELDS)
	end
	return payload
end

-- CLIENT: which point of the orders a game object stands on (by its place), nil if none
function impl.coop_point_of_object(object)
	local at = object:position()
	for point_id, point in pairs(drop_points) do
		if point.position then
			local dx = at.x - point.position[1]
			local dy = at.y - point.position[2]
			local dz = at.z - point.position[3]
			if dx * dx + dy * dy + dz * dz <= 4 then return point_id end
		end
	end
	return nil
end

-- CLIENT: make, keep and close the native tasks of this player as the host described them (same task data as the solo give_native_task, without the map location:
-- the marker of a dropbox needs the box object, which a client has only near it)
function impl.coop_client_sync_tasks()
	local records = coop_cli.task_records
	if not records or not db.actor then return end
	local want = {}
	for _, rec in ipairs(records) do
		want[rec.id] = true
		if not db.actor:get_task(rec.id, true) then
			local game_task = CGameTask()
			game_task:set_id(rec.id)
			game_task:set_type(task.additional)
			game_task:set_title(rec.title)
			game_task:set_description(rec.descr)
			game_task:set_priority(1)
			game_task:set_icon_name("ui_pda2_mtask_overlay")
			db.actor:give_task(game_task, 0, false, 0)
		end
		coop_cli.tasks[rec.id] = true
	end
	-- an order that is no more active: delivered (it waits for the payment in the accepted list) = completed, otherwise it expired = failed
	local delivered = {}
	for _, row in ipairs(coop_cli.accepted or {}) do
		if row.pending then delivered[row.id] = true end
	end
	for id, _ in pairs(coop_cli.tasks) do
		if not want[id] then
			if db.actor:get_task(id, true) then
				db.actor:set_task_state(delivered[id] and task.completed or task.fail, id)
			end
			coop_cli.tasks[id] = nil
		end
	end
end

-- CLIENT: the tip of the dropbox in the crosshair: "use" if this player has an order for this point, else "no orders" (the host sets this tip on its own box objects)
function impl.coop_client_tip()
	if level.get_target_dist() > 6.0 then return end
	local object = level.get_target_obj()
	if not object or object:section() ~= "lz_nm_order_dropbox" then return end
	local point_id = impl.coop_point_of_object(object)
	if not point_id then return end
	local has_order = false
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point == point_id then has_order = true break end
	end
	object:set_tip_text(translate(has_order and "lz_order_dropbox_use" or "lz_order_dropbox_empty"))
end

-- CLIENT: called from coop_net when the host sent the tasks of this player
function coop_on_tasks(payload)
	if alife() ~= nil or not db.actor then return end
	local key, body = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	coop_cli.task_records = coop_dec_records(body, COOP_TASK_FIELDS)
	local ok, err = pcall(impl.coop_client_sync_tasks)
	if not ok then impl.coop_log("[coop-orders] client tasks failed: " .. tostring(err)) end
end

-- CLIENT: called every update of the local actor (coop_actor.script); throttled here
local COOP_CLIENT_TICK_MS = 250
local COOP_TASK_SYNC_MS = 2000
function coop_client_update()
	if alife() ~= nil or not db.actor then return end
	local now = time_global()
	if coop_cli.tick_at and now - coop_cli.tick_at < COOP_CLIENT_TICK_MS then return end
	coop_cli.tick_at = now
	if not coop_cli.task_records then impl.coop_client_ask() end -- the first answer fills the tasks even if the PDA is never opened
	if not coop_cli.task_sync_at or now - coop_cli.task_sync_at >= COOP_TASK_SYNC_MS then
		coop_cli.task_sync_at = now
		local ok, err = pcall(impl.coop_client_sync_tasks)
		if not ok and not coop_cli.sync_err then
			coop_cli.sync_err = true
			impl.coop_log("[coop-orders] client task sync failed: " .. tostring(err))
		end
	end
	local ok, err = pcall(impl.coop_client_tip)
	if not ok and not coop_cli.tip_err then
		coop_cli.tip_err = true
		impl.coop_log("[coop-orders] client dropbox tip failed: " .. tostring(err))
	end
end

-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 5/5 (end block: tasks and tip of a client)' $n $o $n

# Edit 16: the map mark of a dropbox on a client (by the coordinates of the point; needs the engine functions level.map_add_user_spot/map_remove_user_spot/map_has_user_spot).
# ADDITIVE: one hunk at the very end of lz_orders.script, nothing of the text of edits 13-15 is changed (their markers stay valid).
$files16 = $files13
$o = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of a dropbox that has orders of this player. The host marks the box OBJECT (refresh_point_markers);
-- a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox would get no mark. The client puts
-- the mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot; with an xrGame.dll
-- that has no such functions there are no marks and everything else works as before).
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local counts = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point and rec.point ~= "" then counts[rec.point] = (counts[rec.point] or 0) + 1 end
	end
	local here = level.name()
	for point_id, count in pairs(counts) do
		local mark = marks[point_id]
		if mark and (mark.count ~= count or not level.map_has_user_spot(ORDER_SPOT, mark.id)) then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
			mark = nil
		end
		local point = drop_points[point_id]
		if not mark and point and point.position and point.level == here then
			local hint = string.format(translate("lz_order_map_hint"), count, point_name(point_id))
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], hint)
			if spot_id and spot_id ~= 65535 then marks[point_id] = { id = spot_id, count = count } end
		end
	end
	for point_id, mark in pairs(marks) do
		if not counts[point_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain17 $files16 'lz_orders.script (map mark of a client): hunk 1/1 (end block: the map mark of a dropbox on a client (at the end of the file))' $n $o $n

# Edit 17: the map mark of an order on a client is bound to its TASK (the way the host has it in solo). It REPLACES the block of edit 16 (old = that whole block);
# needs the engine change in GameTask.cpp (a task binds an existing user-defined mark) on top of the functions of edit 16.
$files17 = $files13
$o = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of a dropbox that has orders of this player. The host marks the box OBJECT (refresh_point_markers);
-- a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox would get no mark. The client puts
-- the mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot; with an xrGame.dll
-- that has no such functions there are no marks and everything else works as before).
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local counts = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point and rec.point ~= "" then counts[rec.point] = (counts[rec.point] or 0) + 1 end
	end
	local here = level.name()
	for point_id, count in pairs(counts) do
		local mark = marks[point_id]
		if mark and (mark.count ~= count or not level.map_has_user_spot(ORDER_SPOT, mark.id)) then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
			mark = nil
		end
		local point = drop_points[point_id]
		if not mark and point and point.position and point.level == here then
			local hint = string.format(translate("lz_order_map_hint"), count, point_name(point_id))
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], hint)
			if spot_id and spot_id ~= 65535 then marks[point_id] = { id = spot_id, count = count } end
		end
	end
	for point_id, mark in pairs(marks) do
		if not counts[point_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of an order is bound to its task (the way it is on the host in solo: the mark opens the text of the task).
-- The host marks the box OBJECT; a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox
-- would get no mark. The client makes a mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot /
-- map_has_user_spot) and binds its task to it (CGameTask:change_map_location; the engine binds a task to an existing user-defined mark of the same
-- type and id). With an xrGame.dll that has no such functions there are no marks and everything else works as before.
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local here = level.name()
	local want = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		want[rec.id] = true
		local mark = marks[rec.id]
		if mark and not level.map_has_user_spot(ORDER_SPOT, mark.id) then
			marks[rec.id] = nil
			mark = nil
		end
		local point = drop_points[rec.point]
		local game_task = db.actor:get_task(rec.id, true)
		if not mark and game_task and point and point.position and point.level == here then
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], "")
			if spot_id and spot_id ~= 65535 then
				marks[rec.id] = { id = spot_id }
				game_task:change_map_location(ORDER_SPOT, spot_id)
			end
		end
	end
	for order_id, mark in pairs(marks) do
		if not want[order_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[order_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files17 'lz_orders.script (map mark bound to the task): hunk 1/1 (end block: the mark of an order bound to its task (replaces the block of edit 16))' $n $o $n

# Edit 18: SHARED RADIO BEACONS, step 1 (lz_nm_beacons.script, the active copy in zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps). The list of the host is the list of all players: the host sends it
# (coop_net tag bcnlist), a client shows it in the Direction Finder tab, puts the map marks by the coordinates and asks the host to rename or destroy a beacon.
# ADDITIVE: one block at the very end of the file, nothing of the text of the mod is changed (the functions are wrapped).
$filesBeacons = @((Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script'))
$o = @'
		core.message(knife_hits >= 2 and "lz_nm_beacon_deactivated" or
			"lz_nm_beacon_destroyed")
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		core.message(knife_hits >= 2 and "lz_nm_beacon_deactivated" or
			"lz_nm_beacon_destroyed")
	end
end

-- COOP: shared radio beacons, step 1 (the list, the map marks, rename and destroy by a client). The beacon list is the list of the HOST hero (it is in the save of the
-- host); in a coop session it is the list of ALL players. The host sends it to the clients (coop_net tag bcnlist); a client shows it in the Direction Finder tab,
-- puts the map marks by the COORDINATES (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot: a client has no A-Life, so a mark
-- bound to a far object would never be actual there) and asks the host to rename or destroy a beacon (bcnren, bcndel). Additive: the functions above are wrapped, nothing
-- of the text above is changed; no new file-level locals (the state lives in impl). Without coop_net everything works as before.
function impl.coop_beacon_log(text)
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write(tostring(text) .. "\n") f:close() end
	end)
end

function impl.coop_beacon_tip(text)
	if db.actor and news_manager and news_manager.send_tip then
		news_manager.send_tip(db.actor, text, nil, nil, nil, nil)
	end
end

-- HOST: the list as one text: id, name, x, y, z of every beacon that exists (fields \29, records \30; the names have no control characters)
function impl.coop_list_payload()
	if not db.actor then return nil end
	local out = {}
	for _, id in ipairs(impl.ensure_beacon_ids_discovered()) do
		local object = alife():object(id, true)
		if object then
			local p = object.position
			table.insert(out, string.format("%d\29%s\29%.2f\29%.2f\29%.2f", id, get_beacon_name(id), p.x, p.y, p.z))
		end
	end
	return table.concat(out, "\30")
end

-- HOST: called every update with the other marker work (see update_marker below). The list goes to the clients when it changed, when a client asked
-- and every 15 seconds (a client that came later has nothing otherwise).
function impl.coop_host_tick(now)
	local host = impl.coop_host
	if not host then
		host = { sent_at = 0, next_at = 0 }
		impl.coop_host = host
	end
	if now < host.next_at then return end
	host.next_at = now + 1000
	local payload = impl.coop_list_payload()
	if payload == nil then return end
	if host.force or payload ~= host.last or now - host.sent_at >= 15000 then
		host.force = nil
		host.last = payload
		host.sent_at = now
		coop_net.send("bcnlist", payload)
	end
end

function impl.coop_host_resend()
	local host = impl.coop_host
	if host then
		host.force = true
		host.next_at = 0
	end
end

impl.coop_base_update_marker = update_marker
function update_marker(now)
	if alife() == nil then return end
	impl.coop_base_update_marker(now)
	local ok, err = pcall(impl.coop_host_tick, now)
	if not ok and not impl.coop_host_err then
		impl.coop_host_err = true
		impl.coop_beacon_log("[coop-beacons] host tick failed: " .. tostring(err))
	end
end

-- HOST: coop_net handlers (a client asks for the list / renames / destroys a beacon)
function coop_on_list_request(actor_id)
	if alife() == nil or not db.actor then return end
	impl.coop_host_resend()
end

function coop_on_rename(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local id_s, name = string.match(payload or "", "^(%d+)\29(.*)$")
	local id = tonumber(id_s)
	if not id or not impl.has_beacon_id(id) or not alife():object(id, true) then return end
	set_beacon_name(id, name)
	impl.coop_host_resend()
end

function coop_on_destroy(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local id = tonumber(payload)
	if not id or not impl.has_beacon_id(id) then return end
	destroy_beacon_confirmed(id)
	impl.coop_host_resend()
end

-- A beacon was destroyed on the host (by the host or by a client): every client gets the same message
impl.coop_base_destroy = destroy_beacon_confirmed
function destroy_beacon_confirmed(id)
	if alife() == nil then
		-- CLIENT: the host destroys it (rename and destroy run where the A-Life is)
		pcall(function() coop_net.send_host("bcndel", tostring(tonumber(id) or "")) end)
		return true
	end
	local done = impl.coop_base_destroy(id)
	if done then
		pcall(function() coop_net.send("bcnmsg", "lz_nm_beacon_destroy_complete") end)
		impl.coop_host_resend()
	end
	return done
end

-- CLIENT: the state of this machine
function impl.coop_cli()
	local cli = impl.coop_client
	if not cli then
		cli = { list = {}, marks = {}, raw = nil, loaded = false }
		impl.coop_client = cli
	end
	return cli
end

-- CLIENT: called from coop_net with the list of the host
function coop_on_list(payload)
	if alife() ~= nil or not db.actor then return end
	payload = payload or ""
	local cli = impl.coop_cli()
	cli.loaded = true
	if cli.raw == payload then return end
	cli.raw = payload
	local list = {}
	for rec in string.gmatch(payload .. "\30", "([^\30]*)\30") do
		local id_s, name, x, y, z = string.match(rec, "^(%d+)\29([^\29]*)\29(%-?[%d%.]+)\29(%-?[%d%.]+)\29(%-?[%d%.]+)$")
		if id_s then
			table.insert(list, { id = tonumber(id_s), name = name, x = tonumber(x), y = tonumber(y), z = tonumber(z) })
		end
	end
	cli.list = list
	cli.sync_at = nil -- the marks are made by the next tick
	if lz_new_mechanics_pda and lz_new_mechanics_pda.refresh_beacon_ui then pcall(lz_new_mechanics_pda.refresh_beacon_ui) end
end

-- CLIENT: a text of the host (the id of a string of the game; it is translated here, in the language of this player)
function coop_on_message(payload)
	if alife() ~= nil or not db.actor then return end
	if payload and payload ~= "" then core.message(payload) end
end

-- CLIENT: the beacons as the tab wants them (the distance and the cost from the position of this player)
function impl.coop_client_beacons()
	local result = {}
	if not db.actor then return result end
	local position = db.actor:position()
	for _, b in ipairs(impl.coop_cli().list) do
		local dx, dy, dz = b.x - position.x, b.y - position.y, b.z - position.z
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		local hours, damage = impl.travel_cost(distance)
		local ok, adjusted = pcall(impl.belt_adjusted_travel_damage, damage)
		if not ok then adjusted = damage end
		table.insert(result, {
			id = b.id,
			name = b.name,
			distance = math.floor(distance + 0.5),
			hours = hours,
			damage = math.floor(adjusted * 10000 + 0.5) / 100,
			same_level = true
		})
	end
	return result
end

impl.coop_base_get_beacons = get_beacons
function get_beacons()
	if alife() ~= nil then return impl.coop_base_get_beacons() end
	return impl.coop_client_beacons()
end

impl.coop_base_get_name = get_beacon_name
function get_beacon_name(id)
	if alife() ~= nil then return impl.coop_base_get_name(id) end
	id = tonumber(id)
	for _, b in ipairs(impl.coop_cli().list) do
		if b.id == id then return b.name end
	end
	return game.translate_string("lz_nm_beacon_name")
end

impl.coop_base_set_name = set_beacon_name
function set_beacon_name(id, name)
	if alife() ~= nil then return impl.coop_base_set_name(id, name) end
	id = tonumber(id)
	name = impl.normalize_beacon_name(name)
	if not id or not name then return false end
	pcall(function() coop_net.send_host("bcnren", tostring(id) .. "\29" .. name) end)
	-- the tab shows the new name at once; the host confirms it with the next list
	for _, b in ipairs(impl.coop_cli().list) do
		if b.id == id then b.name = name end
	end
	return true
end

impl.coop_base_show_on_map = show_beacon_on_map
function show_beacon_on_map(id)
	if alife() ~= nil then return impl.coop_base_show_on_map(id) end
	local mark = impl.coop_cli().marks[tonumber(id)]
	if not mark then return false end
	local pda_menu = ActorMenu and ActorMenu.get_pda_menu and ActorMenu.get_pda_menu() or nil
	if not pda_menu or not pda_menu.FocusMapSpot then return false end
	return pda_menu:FocusMapSpot(mark.id, BEACON_SPOT)
end

-- CLIENT: placing a beacon from the inventory of a client is the next step; until then a clear message instead of a script error
impl.coop_base_place_beacon = place_beacon
function place_beacon(item)
	if alife() ~= nil then return impl.coop_base_place_beacon(item) end
	impl.coop_beacon_tip("Co-op: a client cannot place a radio beacon yet.")
	return false
end

-- CLIENT: one map mark per beacon, by the coordinates, with the same hint as on the host (name, distance, time, wear). A new hint = a new mark (as on the host).
function impl.coop_client_sync_marks()
	local cli = impl.coop_cli()
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local position = db.actor:position()
	local here = level.name()
	local want = {}
	for _, b in ipairs(cli.list) do
		want[b.id] = true
		local dx, dy, dz = b.x - position.x, b.y - position.y, b.z - position.z
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		local hours, damage = impl.travel_cost(distance)
		local ok, adjusted = pcall(impl.belt_adjusted_travel_damage, damage)
		if not ok then adjusted = damage end
		local hint = string.format(
			game.translate_string("lz_nm_beacon_map_hint"),
			beacon_name_for_utf8(b.name), math.floor(distance + 0.5),
			format_beacon_travel_time(hours), math.floor(adjusted * 10000 + 0.5) / 100
		)
		local mark = cli.marks[b.id]
		if mark and not level.map_has_user_spot(BEACON_SPOT, mark.id) then
			cli.marks[b.id] = nil
			mark = nil
		end
		if mark and mark.hint ~= hint then
			level.map_remove_user_spot(BEACON_SPOT, mark.id)
			cli.marks[b.id] = nil
			mark = nil
		end
		if not mark then
			local spot_id = level.map_add_user_spot(BEACON_SPOT, here, b.x, b.y, b.z, hint)
			if spot_id and spot_id ~= 65535 then cli.marks[b.id] = { id = spot_id, hint = hint } end
		end
	end
	for beacon_id, mark in pairs(cli.marks) do
		if not want[beacon_id] then
			level.map_remove_user_spot(BEACON_SPOT, mark.id)
			cli.marks[beacon_id] = nil
		end
	end
end

-- CLIENT: called from coop_actor.script every frame of the local actor
function coop_client_update()
	if alife() ~= nil or not db.actor then return end
	local cli = impl.coop_cli()
	local now = time_global()
	-- the beacon marks follow the Locations filter of the map as on the host (the function has its own 100 ms throttle)
	if impl.sync_beacon_location_filter then pcall(impl.sync_beacon_location_filter, now) end
	if cli.tick_at and now - cli.tick_at < 500 then return end
	cli.tick_at = now
	if not cli.loaded and (not cli.asked_at or now - cli.asked_at >= 3000) then
		cli.asked_at = now
		pcall(function() coop_net.send_host("bcnreq", "") end)
	end
	if not cli.sync_at or now - cli.sync_at >= 2000 then
		cli.sync_at = now
		local ok, err = pcall(impl.coop_client_sync_marks)
		if not ok and not cli.sync_err then
			cli.sync_err = true
			impl.coop_beacon_log("[coop-beacons] client marks failed: " .. tostring(err))
		end
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 1): hunk 1/1 (end block: list, marks, rename, destroy)' $n $o $n

# Edit 19: ~pf-travel/pf_travel.script: the journey of a beacon on a client (no A-Life) gives a clear message instead of a script error (the group journey is a later step).
$filesTravel = @((Join-Path $GameDir 'ixr_addons\~pf-travel\scripts\pf_travel.script'))
$o = @'
function begin(id)
    if state.trip or not db.actor or not db.actor:alive() or impl.overloaded() then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function begin(id)
    -- COOP: a client has no A-Life: the beacon journey of a group is built on the host (a later step). Until then a clear message instead of a script error.
    if alife() == nil then
        if db.actor and news_manager and news_manager.send_tip then
            news_manager.send_tip(db.actor, "Co-op: the beacon journey is not ready yet.", nil, nil, nil, nil)
        end
        return false
    end
    if state.trip or not db.actor or not db.actor:alive() or impl.overloaded() then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (beacon journey on a client): hunk 1/1 (begin: guard)' $n $o $n

Write-Host ''
if ($problems -gt 0) {
    Write-Host "NOTHING CHANGED: $problems problem(s) above. Wrong mod version or files already edited by hand?"
    exit 1
}
if ($pending.Count -eq 0) {
    Write-Host 'Nothing to do: every edit is already applied.'
    exit 0
}
if ($DryRun) {
    Write-Host "DRY RUN: $($pending.Count) file(s) would be changed, nothing written."
    exit 0
}

foreach ($f in @($pending.Keys)) {
    $bak = "$f.bak_coop"
    if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $f -Destination $bak }
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($pending[$f]))
    Write-Host "[DONE]    $f"
}
Write-Host ''
Write-Host "DONE: $($pending.Count) file(s) patched. Backups: *.bak_coop next to each file."
exit 0
