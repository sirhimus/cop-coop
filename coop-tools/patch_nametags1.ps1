# patch_nametags1.ps1 -- NICKS above the heads of the other players (with a faint nick behind a wall, size by distance) + the tab "Cooperative" in the options window.
# Part 1 (ENGINE, needs a REBUILD of xrGame.dll, label nametags1): Actor_Flags.h, Actor.cpp (flag + function coop_render_nametags), console_commands.cpp (variable coop_nametags),
#          FreeMP\game_cl_freemp.cpp (the call in OnRender). Backups: <file>.bak_nametags1
# Part 2 (GAME FILES in the fork, no rebuild): scripts\coop_options.script, configs\ui\coop_options.xml, configs\mod_system_coop_fonts.ltx, configs\mod_script_zz_coop_options.ltx
#          and the texts coop_opt_* in zz_pf_coop_messages.xml (rus, eng). Backups: <file>.bak_nametags1 (when the file was there).
# Idempotent: a second run says [ALREADY]. -DryRun: only checks and shows what would be done. ASCII only (the Russian texts are inside as base64 of UTF-8).
param(
    [string]$Fork = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
    [string]$Src  = 'B:\dev\cop-engine\engine\src\xrGame',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$lat = [System.Text.Encoding]::GetEncoding(28591)    # Latin-1: every byte is kept as it is
$nl  = "`r`n"
$t   = "`t"
$pending = [ordered]@{}   # path -> new text (Latin-1 view of the bytes)
$problems = 0

function Read-Lat([string]$p) { return [System.IO.File]::ReadAllText($p, $lat) }
function Count-Of([string]$txt, [string]$s) { return ([regex]::Matches($txt, [regex]::Escape($s))).Count }
function Edit-Once([string]$txt, [string]$old, [string]$new, [string]$tag) {
    $n = Count-Of $txt $old
    if ($n -ne 1) { throw "FAIL $tag : matches=$n (need exactly 1)" }
    Write-Host "  ok: $tag : matches=1"
    return $txt.Replace($old, $new)
}

# ---------------------------------------------------------------- the C++ function (Actor.cpp)
$cpp = @'
// COOP: nicktags1. A NICK above the head of every OTHER player. Called from game_cl_freemp::OnRender (every machine with a screen; the host is a client too).
// Switch: console variable coop_nametags (on/off, default on, saved in user.ltx; the tab "Cooperative" of the options window). Solo never calls it.
//  * Straight line of sight (no LEVEL geometry between the camera and the head): the nick is opaque. Behind a wall or the ground: faint (COOP_NICK_ALPHA_HIDDEN),
//    the change is smooth. Only the level is tested (rqtStatic): a car, a monster or another player do not hide a nick.
//  * Size: 100% up to COOP_NICK_FULL_DIST, 50% at COOP_NICK_MAX_DIST. The fonts are bitmaps of a fixed size, so the size goes by 4 steps (fonts coop_nick_100/80/65/50
//    of configs\mod_system_coop_fonts.ltx; when the file is not installed, the font arial_14 is used for every step).
//  * Farther than COOP_NICK_MAX_DIST there is no nick (it fades out over the last COOP_NICK_FADE metres).
static const float COOP_NICK_FULL_DIST		= 10.f;
static const float COOP_NICK_MAX_DIST		= 50.f;
static const float COOP_NICK_FADE			= 5.f;
static const float COOP_NICK_ALPHA_HIDDEN	= 0.40f;
static const float COOP_NICK_LIFT			= 0.35f; // metres above the head bone

static CGameFont* coop_nick_font(int step)
{
	static LPCSTR names[4] = { "coop_nick_100", "coop_nick_80", "coop_nick_65", "coop_nick_50" };
	LPCSTR name = names[step];
	if (!pSettings->section_exist(name))
		name = ARIAL14_FONT_NAME;
	return UI().Font().GetFont(name);
}

void coop_render_nametags()
{
	if (!psActorFlags.test(AF_COOP_NAMETAGS))
		return;
	if (!Level().game || !CurrentGameUI() || !CurrentGameUI()->GameIndicatorsShown())
		return;
	if (!psHUD_Flags.is(HUD_DRAW | HUD_DRAW_RT))
		return;

	game_cl_GameState& G = Game();
	static xr_map<u16, float> s_alpha; // smooth opacity of the nick of each player (by game id)
	const float dt = _min(Device.fTimeDelta, 0.1f);
	const Fvector cam = Device.vCameraPosition;

	for (auto it = G.players.begin(); it != G.players.end(); ++it)
	{
		game_PlayerState* ps = it->second;
		if (!ps || ps == G.local_player || ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD))
			continue;

		CObject* obj = Level().Objects.net_Find(ps->GameID);
		CActor* actor = obj ? obj->cast_actor() : nullptr;
		if (!actor || !actor->g_Alive() || !actor->Visual())
			continue;
		if (obj == Level().CurrentViewEntity()) // we look through his eyes
			continue;

		LPCSTR nick = ps->getName();
		if (!nick || !nick[0])
			continue;

		// The point above the head (the head bone, else a fixed height).
		Fvector head;
		IKinematics* K = PKinematics(actor->Visual());
		const u16 bone = K ? K->LL_BoneID("bip01_head") : BI_NONE;
		if (K && bone != BI_NONE)
		{
			K->CalculateBones();
			Fmatrix M;
			M.mul(actor->XFORM(), K->LL_GetBoneInstance(bone).mTransform);
			head = M.c;
		}
		else
		{
			head = actor->Position();
			head.y += 1.7f;
		}
		head.y += COOP_NICK_LIFT;

		const float dist = cam.distance_to(head);
		if (dist < 0.5f || dist > COOP_NICK_MAX_DIST)
			continue;

		Fvector4 v;
		Device.mFullTransform.transform(v, head);
		if (v.z < 0.f || v.w < 0.f || v.x < -1.f || v.x > 1.f || v.y < -1.f || v.y > 1.f)
			continue;

		// Line of sight: only the level (rqtStatic); stop 0.3 m before the head.
		Fvector dir;
		dir.sub(head, cam);
		dir.mul(1.f / dist);
		collide::rq_result R;
		const bool hidden = Level().ObjectSpace.RayPick(cam, dir, dist - 0.3f, collide::rqtStatic, R, nullptr) != FALSE;

		const float target = hidden ? COOP_NICK_ALPHA_HIDDEN : 1.f;
		xr_map<u16, float>::iterator ai = s_alpha.find(ps->GameID);
		if (ai == s_alpha.end())
			ai = s_alpha.insert(std::make_pair(ps->GameID, target)).first;
		ai->second += (target - ai->second) * _min(1.f, dt * 10.f);

		float alpha = ai->second;
		if (dist > COOP_NICK_MAX_DIST - COOP_NICK_FADE)
			alpha *= (COOP_NICK_MAX_DIST - dist) / COOP_NICK_FADE;
		if (alpha < 0.02f)
			continue;

		// Size: 100% .. 50% (four fonts).
		float t = (dist - COOP_NICK_FULL_DIST) / (COOP_NICK_MAX_DIST - COOP_NICK_FULL_DIST);
		t = _min(_max(t, 0.f), 1.f);
		const float scale = 1.f - 0.5f * t;
		const int step = scale > 0.90f ? 0 : (scale > 0.725f ? 1 : (scale > 0.575f ? 2 : 3));

		CGameFont* font = coop_nick_font(step);
		if (!font)
			continue;

		const float x = (1.f + v.x) / 2.f * Device.TargetWidth;
		const float y = (1.f - v.y) / 2.f * Device.TargetHeight - font->GetHeight();
		const u32 a8 = (u32)iFloor(_min(_max(alpha, 0.f), 1.f) * 255.f);

		font->SetAligment(CGameFont::alCenter);
		font->SetColor(color_argb((u32)iFloor(a8 * 0.85f), 0, 0, 0)); // shadow
		font->Out(x + 1.f, y + 1.f, "%s", nick);
		font->SetColor(color_argb(a8, 236, 228, 196)); // warm light colour
		font->Out(x, y, "%s", nick);
	}

	if (s_alpha.size() > 64)
		s_alpha.clear();
}
'@
$cpp = ($cpp -replace "`r?`n", $nl).TrimEnd() + $nl

# ---------------------------------------------------------------- Part 1: engine
Write-Host '--- Part 1: engine sources ---'
foreach ($rel in @('Actor_Flags.h', 'Actor.cpp', 'console_commands.cpp', 'FreeMP\game_cl_freemp.cpp')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Src $rel))) { throw "STOP: file not found: $(Join-Path $Src $rel)" }
}

# 1. Actor_Flags.h: the flag
$f = Join-Path $Src 'Actor_Flags.h'
$txt = Read-Lat $f
if ($txt.Contains('AF_COOP_NAMETAGS')) { Write-Host '[ALREADY] Actor_Flags.h' }
else {
    $old = $t + 'AF_HIT_SLOWMO' + $t + $t + $t + $t + '= (1 << 15),'
    $new = $old + $nl + $t + 'AF_COOP_NAMETAGS' + $t + $t + $t + '= (1 << 16), // COOP: nicktags1 (console: coop_nametags)'
    $pending[$f] = Edit-Once $txt $old $new 'Actor_Flags.h: AF_COOP_NAMETAGS'
    Write-Host '[WILL]    Actor_Flags.h'
}

# 2. Actor.cpp: on by default + the function
$f = Join-Path $Src 'Actor.cpp'
$txt = Read-Lat $f
$has1 = $txt.Contains('AF_COOP_NAMETAGS')
$has2 = $txt.Contains('void coop_render_nametags()')
if ($has1 -and $has2) { Write-Host '[ALREADY] Actor.cpp' }
elseif ($has1 -or $has2) { throw 'STOP: Actor.cpp is HALF patched (nicktags1); restore Actor.cpp.bak_nametags1 and run again' }
else {
    $txt = Edit-Once $txt 'AF_DISPLAY_VOICE_ICON| AF_HIT_SLOWMO };' 'AF_DISPLAY_VOICE_ICON| AF_HIT_SLOWMO| AF_COOP_NAMETAGS /* COOP: nicktags1, on by default */ };' 'Actor.cpp: default flags'
    $anchor = 'void CActor::SetPhPosition(const Fmatrix &transform)'
    $txt = Edit-Once $txt $anchor ($cpp + $nl + $anchor) 'Actor.cpp: function coop_render_nametags'
    $pending[$f] = $txt
    Write-Host '[WILL]    Actor.cpp'
}

# 3. console_commands.cpp: the variable
$f = Join-Path $Src 'console_commands.cpp'
$txt = Read-Lat $f
if ($txt.Contains('"coop_nametags"')) { Write-Host '[ALREADY] console_commands.cpp' }
else {
    $old = $t + 'CMD3(CCC_Mask, "g_hit_slowmo", &psActorFlags, AF_HIT_SLOWMO);'
    $new = $old + $nl + $t + 'CMD3(CCC_Mask, "coop_nametags", &psActorFlags, AF_COOP_NAMETAGS); // COOP: nicktags1'
    $pending[$f] = Edit-Once $txt $old $new 'console_commands.cpp: coop_nametags'
    Write-Host '[WILL]    console_commands.cpp'
}

# 4. game_cl_freemp.cpp: the call
$f = Join-Path $Src 'FreeMP\game_cl_freemp.cpp'
$txt = Read-Lat $f
if ($txt.Contains('coop_render_nametags')) { Write-Host '[ALREADY] game_cl_freemp.cpp' }
else {
    $old = ('void game_cl_freemp::OnRender()', '{', ($t + 'inherited::OnRender();')) -join $nl
    $new = ('// COOP: nicktags1. Nicks above the heads of the other players (function in Actor.cpp).', 'void coop_render_nametags();', '', 'void game_cl_freemp::OnRender()', '{', ($t + 'inherited::OnRender();'), '', ($t + 'coop_render_nametags(); // COOP: nicktags1')) -join $nl
    $pending[$f] = Edit-Once $txt $old $new 'game_cl_freemp.cpp: the call in OnRender'
    Write-Host '[WILL]    game_cl_freemp.cpp'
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
        Write-Host "[WILL]    $rel (the file is there with another text: replaced, backup .bak_nametags1)"
        return
    }
    $script:pending[$p] = $text
    Write-Host "[WILL]    $rel (new file)"
}
function Plan-Strings([string]$rel, [string]$b64) {
    $p = Join-Path $Fork $rel
    if (-not (Test-Path -LiteralPath $p)) { Write-Host "[MISSING] $rel" -ForegroundColor Red; $script:problems++; return }
    $txt = Read-Lat $p
    if ($txt.Contains('coop_opt_tab')) { Write-Host "[ALREADY] $rel"; return }
    if ((Count-Of $txt '</string_table>') -ne 1) { Write-Host "[STOP]    $rel : </string_table> found $(Count-Of $txt '</string_table>') times (need 1)" -ForegroundColor Red; $script:problems++; return }
    $eol = if ($txt.Contains("`r`n")) { "`r`n" } else { "`n" }
    $ins = $lat.GetString([Convert]::FromBase64String($b64))     # UTF-8 bytes, seen as Latin-1
    $ins = ($ins -replace "`r?`n", $eol)
    $script:pending[$p] = $txt.Replace('</string_table>', $ins + $eol + '</string_table>')
    Write-Host "[WILL]    $rel (texts coop_opt_*)"
}

$s_script = @'
-- COOP: the tab "Cooperative" of the options window (main menu). Settings of the co-op mod that every player sets for himself.
-- Nothing of Cord's is edited: the options window class is wrapped the same way the add-ons "watch" and "winter" do it (own tab button under the last tab, own page,
-- own handling of the buttons "Accept", "Cancel", "Default" while this tab is open).
-- Settings (console variables of xrGame.dll, saved in user.ltx by cfg_save):
--   coop_nametags   on/off   nicks above the heads of the other players (default on)
-- The script is loaded LAST of the add-on scripts (configs\mod_script_zz_coop_options.ltx), so the tabs of the add-ons are in their places already.
local installed = false
local tab_id = "coop"
local cmd_nametags = "coop_nametags"

local function nametags_on()
	return get_console():get_bool(cmd_nametags) == true
end

class "coop_page" (CUIWindow)
function coop_page:__init(xml) super()
	self:SetAutoDelete(true)
	xml:InitStatic("nametags:label", self)
	self.nametags = xml:InitCheck("nametags:check", self)
	xml:InitStatic("hint", self)
end
function coop_page:__finalize() end
function coop_page:SetValues(on_nametags)
	self.nametags:SetCheck(on_nametags == true)
end
function coop_page:GetNametags()
	return self.nametags:GetCheck() == true
end

local function close_dialog(self)
	self.owner:ShowDialog(true)
	self:HideDialog()
	self.owner:Show(true)
end

-- The place of the new tab button: under the lowest tab button that is there (own tabs of the add-ons included).
local function next_tab_position(self)
	local base = self.tab:GetWndPos()
	local y = base.y + self.tab:GetTabsCount() * 42
	local extra = { self.st_watch_tab, self.winter_tab }
	for i = 1, 2 do
		local t = extra[i]
		if t then
			local p = t:GetWndPos()
			if p.y + 42 > y then y = p.y + 42 end
		end
	end
	return vector2():set(base.x, y)
end

function install()
	if installed then return end
	local options = ui_mm_opt_main.options_dialog

	local init = options.InitControls
	function options:InitControls(...)
		init(self, ...)
		local xml = CScriptXmlInit()
		xml:ParseFile("coop_options.xml")
		self.dlg_coop = coop_page(xml)
		self.dialog:AttachChild(self.dlg_coop)
		self.dlg_coop:SetWndPos(self.dlg_gameplay:GetWndPos())
		self.dlg_coop:SetWndSize(vector2():set(self.dlg_gameplay:GetWidth(), self.dlg_gameplay:GetHeight()))
		self.dlg_coop:Show(false)
		self.coop_tab = xml:InitTab("coop_tab", self.dialog)
		self.coop_tab:SetWndPos(next_tab_position(self))
		self:Register(self.coop_tab, "coop_tab")
		self:AddCallback("coop_tab", ui_events.TAB_CHANGED, function()
			if self.coop_tab:GetActiveId() == tab_id then self.tab:SetActiveTab(tab_id) end
		end, self)
		self.dlg_coop:SetValues(nametags_on())
	end

	local changed = options.OnTabChange
	function options:OnTabChange(...)
		changed(self, ...)
		if not self.dlg_coop then return end
		local selected = self.tab:GetActiveId() == tab_id
		self.dlg_coop:Show(selected)
		if selected then
			self.btn_default_footer:Show(true)
		else
			self.coop_tab:SetActiveTab("")
		end
	end

	local values = options.SetCurrentValues
	function options:SetCurrentValues(...)
		values(self, ...)
		if self.dlg_coop then self.dlg_coop:SetValues(nametags_on()) end
	end

	local reset = options.OnBtnKeybDefault
	function options:OnBtnKeybDefault(...)
		if self.tab:GetActiveId() ~= tab_id then return reset(self, ...) end
		self.dlg_coop:SetValues(true)
	end

	local accept = options.OnBtnAccept
	function options:OnBtnAccept(...)
		if self.tab:GetActiveId() ~= tab_id then return accept(self, ...) end
		local console = get_console()
		console:execute(cmd_nametags .. (self.dlg_coop:GetNametags() and " 1" or " 0"))
		console:execute("cfg_save")
		close_dialog(self)
	end

	local cancel = options.OnBtnCancel
	function options:OnBtnCancel(...)
		if self.tab:GetActiveId() ~= tab_id then return cancel(self, ...) end
		self.dlg_coop:SetValues(nametags_on())
		close_dialog(self)
	end

	installed = true
end

function on_game_start()
	install()
end

on_game_start()
'@
$s_xml = @'
<?xml version="1.0" encoding="windows-1251"?>
<!-- COOP: the tab "Cooperative" of the options window (coop_options.script). The look is the same as the tabs of the add-ons "watch" and "winter". -->
<w>
  <coop_tab x="0" y="0" width="123" height="34">
    <button x="0" y="0" width="123" height="34" id="coop" stretch="1">
      <texture>pf_fa_tab</texture>
      <text font="ui_font_pf_fa_menu" align="l" vert_align="c" r="190" g="184" b="169" x="12">coop_opt_tab</text>
      <text_color><e r="190" g="184" b="169"/><h r="210" g="203" b="187"/><t r="181" g="121" b="30"/><d r="91" g="88" b="80"/></text_color>
    </button>
  </coop_tab>
  <nametags>
    <label x="16" y="2" width="372" height="30"><text font="letterica16" r="190" g="184" b="169" vert_align="c">coop_opt_nametags</text></label>
    <check x="397" y="3" width="20" height="27" stretch="1"><texture>pf_fa_checkbox</texture></check>
  </nametags>
  <hint x="16" y="44" width="420" height="96"><text font="letterica16" r="145" g="141" b="132" complex_mode="1">coop_opt_nametags_hint</text></hint>
</w>
'@
$s_fonts = @'
; COOP: fonts of the nicks above the heads of the other players (coop_render_nametags in Actor.cpp). Fonts are bitmaps of a fixed size,
; so the size of a nick goes by four steps: 100%, 80%, 65%, 50% of 20 px. If this file is not installed, the game uses the font arial_14 for every step.
[coop_nick_100]:font_condensed
size = 20
letter_spacing = 0.3

[coop_nick_80]:font_condensed
size = 16
letter_spacing = 0.25

[coop_nick_65]:font_condensed
size = 13
letter_spacing = 0.2

[coop_nick_50]:font_condensed
size = 10
letter_spacing = 0.1
'@
$s_ltx = @'
![common]
>script = coop_options
'@
Plan-GameFile 'gamedata\scripts\coop_options.script' $s_script
Plan-GameFile 'gamedata\configs\ui\coop_options.xml' $s_xml
Plan-GameFile 'gamedata\configs\mod_system_coop_fonts.ltx' $s_fonts
Plan-GameFile 'gamedata\configs\mod_script_zz_coop_options.ltx' $s_ltx
$b64_rus = 'ICA8IS0tIENPT1A6IHRoZSB0YWIgIkNvb3BlcmF0aXZlIiBvZiB0aGUgb3B0aW9ucyB3aW5kb3cgYW5kIHRoZSBuaWNrcyBvZiB0aGUgcGxheWVycyAocGF0Y2hfbmFtZXRhZ3MxLnBzMSkgLS0+CiAgPHN0cmluZyBpZD0iY29vcF9vcHRfdGFiIj4KICAgIDx0ZXh0PtCa0J7QntCf0JXQoNCQ0KLQmNCSPC90ZXh0PgogIDwvc3RyaW5nPgogIDxzdHJpbmcgaWQ9ImNvb3Bfb3B0X25hbWV0YWdzIj4KICAgIDx0ZXh0PtCf0L7QutCw0LfRi9Cy0LDRgtGMINC90LjQutC4INC40LPRgNC+0LrQvtCyPC90ZXh0PgogIDwvc3RyaW5nPgogIDxzdHJpbmcgaWQ9ImNvb3Bfb3B0X25hbWV0YWdzX2hpbnQiPgogICAgPHRleHQ+0J3QuNC6INC90LDQtCDQs9C+0LvQvtCy0L7QuSDQtNGA0YPQs9C40YUg0LjQs9GA0L7QutC+0LI6INCyINC/0YDRj9C80L7QuSDQstC40LTQuNC80L7RgdGC0Lgg0YfRkdGC0LrQuNC5LCDQt9CwINGB0YLQtdC90L7QuSDQuNC70Lgg0YDQtdC70YzQtdGE0L7QvCDQsdC70LXQtNC90LXQtSwg0YEg0YDQsNGB0YHRgtC+0Y/QvdC40LXQvCDRgdGC0LDQvdC+0LLQuNGC0YHRjyDQvNC10L3RjNGI0LUsINC00LDQu9GM0YjQtSA1MCDQvCDQvdC1INC/0L7QutCw0LfRi9Cy0LDQtdGC0YHRjy4g0J3QsNGB0YLRgNC+0LnQutCwINC00LXQudGB0YLQstGD0LXRgiDRgtC+0LvRjNC60L4g0YMg0LLQsNGBLjwvdGV4dD4KICA8L3N0cmluZz4='
$b64_eng = 'ICA8IS0tIENPT1A6IHRoZSB0YWIgIkNvb3BlcmF0aXZlIiBvZiB0aGUgb3B0aW9ucyB3aW5kb3cgYW5kIHRoZSBuaWNrcyBvZiB0aGUgcGxheWVycyAocGF0Y2hfbmFtZXRhZ3MxLnBzMSkgLS0+CiAgPHN0cmluZyBpZD0iY29vcF9vcHRfdGFiIj4KICAgIDx0ZXh0PkNPT1BFUkFUSVZFPC90ZXh0PgogIDwvc3RyaW5nPgogIDxzdHJpbmcgaWQ9ImNvb3Bfb3B0X25hbWV0YWdzIj4KICAgIDx0ZXh0PlNob3cgcGxheWVyIG5pY2tuYW1lczwvdGV4dD4KICA8L3N0cmluZz4KICA8c3RyaW5nIGlkPSJjb29wX29wdF9uYW1ldGFnc19oaW50Ij4KICAgIDx0ZXh0Pk5pY2tuYW1lIGFib3ZlIHRoZSBoZWFkcyBvZiBvdGhlciBwbGF5ZXJzOiBzaGFycCBpbiBhIGRpcmVjdCBsaW5lIG9mIHNpZ2h0LCBmYWludGVyIGJlaGluZCBhIHdhbGwgb3IgdGVycmFpbiwgc21hbGxlciB3aXRoIGRpc3RhbmNlLCBoaWRkZW4gYmV5b25kIDUwIG0uIFRoaXMgc2V0dGluZyBhZmZlY3RzIG9ubHkgeW91ciBvd24gZ2FtZS48L3RleHQ+CiAgPC9zdHJpbmc+'
Plan-Strings 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu\configs\text\rus\zz_pf_coop_messages.xml' $b64_rus
Plan-Strings 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu\configs\text\eng\zz_pf_coop_messages.xml' $b64_eng

# ---------------------------------------------------------------- write
Write-Host ''
if ($problems -gt 0) { Write-Host "STOP: $problems problem(s), nothing was written." -ForegroundColor Red; exit 1 }
if ($pending.Count -eq 0) { Write-Host 'Nothing to do (everything is already in place).' -ForegroundColor Green; exit 0 }
if ($DryRun) { Write-Host "DRY RUN: $($pending.Count) file(s) would be written. Nothing was changed." -ForegroundColor Yellow; exit 0 }
foreach ($p in $pending.Keys) {
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination "$p.bak_nametags1" -Force }
    [System.IO.File]::WriteAllText($p, $pending[$p], $lat)
    Write-Host "written: $p"
}

# ---------------------------------------------------------------- check
$bad = 0
function Need([string]$p, [string]$s, [int]$n) {
    $c = Count-Of (Read-Lat $p) $s
    if ($c -ne $n) { Write-Host "CHECK FAILED: '$s' x$c in $p (need $n)" -ForegroundColor Red; $script:bad++ }
}
Need (Join-Path $Src 'Actor_Flags.h') 'AF_COOP_NAMETAGS' 1
Need (Join-Path $Src 'Actor.cpp') 'void coop_render_nametags()' 1
Need (Join-Path $Src 'Actor.cpp') 'AF_COOP_NAMETAGS' 2
Need (Join-Path $Src 'console_commands.cpp') '"coop_nametags"' 1
Need (Join-Path $Src 'FreeMP\game_cl_freemp.cpp') 'coop_render_nametags' 2
Need (Join-Path $Fork 'gamedata\scripts\coop_options.script') 'function install()' 1
Need (Join-Path $Fork 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu\configs\text\rus\zz_pf_coop_messages.xml') 'id="coop_opt_tab"' 1
Need (Join-Path $Fork 'ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu\configs\text\eng\zz_pf_coop_messages.xml') 'id="coop_opt_tab"' 1
if ($bad -gt 0) { Write-Host "CHECK FAILED ($bad). Do not rebuild; send me the lines above." -ForegroundColor Red; exit 1 }
Write-Host 'DONE: sources patched (label nametags1) and game files written. Now rebuild xrGame.dll (block from the chat).' -ForegroundColor Green
