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
$repInv = '-- COOP: FreeMP has no A-Life: host spawns via console command, clients cannot' + "`r`n" +
    '                if alife() == nil then' + "`r`n" +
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
