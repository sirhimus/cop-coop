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
