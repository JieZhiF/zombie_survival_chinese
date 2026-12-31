-- ============================================================================
-- cl_ui.lua — DEbot NavMesh Editor Docked Sidebar & Shared Dark UI Kit
-- Matches ZSC pdebugmenu.lua aesthetic (HarmonyOS Sans SC + Consolas).
-- Reliable client Think key polling for C (hold) & G (toggle) so mouse focus
-- works in OBS_MODE_ROAMING and base-derived Zombie Survival without freezing WASD.
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

if not CLIENT then return end

D3bot = D3bot or {}
D3bot.NavUI = D3bot.NavUI or {}
local NavUI = D3bot.NavUI

local function getScale()
	if istable(GAMEMODE) and GAMEMODE.InterfaceSize and type(BetterScreenScale) == "function" then
		return BetterScreenScale() or 1
	end
	if ScrH then
		return math.max(ScrH() / 1080, 0.75)
	end
	return 1
end

local function UI(n)
	return math.floor(n * getScale() + 0.5)
end
NavUI.UI = UI

-- ============================================================================
-- Shared Font Family (HarmonyOS Sans SC + Consolas)
-- ============================================================================
NavUI.Fonts = {
	Title = "DEbot_NavTitle",
	Section = "DEbot_NavSection",
	Body = "DEbot_NavBody",
	Small = "DEbot_NavSmall",
	Mono = "DEbot_NavMono",
}

local function createNavEditorFonts()
	if not surface or not surface.CreateFont then return end
	local s = getScale()
	surface.CreateFont("DEbot_NavTitle", { font = "HarmonyOS Sans SC", size = math.max(17, math.floor(s * 21)), weight = 700, extended = true, antialias = true })
	surface.CreateFont("DEbot_NavSection", { font = "HarmonyOS Sans SC", size = math.max(15, math.floor(s * 17)), weight = 600, extended = true, antialias = true })
	surface.CreateFont("DEbot_NavBody", { font = "HarmonyOS Sans SC", size = math.max(14, math.floor(s * 16)), weight = 400, extended = true, antialias = true })
	surface.CreateFont("DEbot_NavSmall", { font = "HarmonyOS Sans SC", size = math.max(13, math.floor(s * 15)), weight = 400, extended = true, antialias = true })
	surface.CreateFont("DEbot_NavMono", { font = "Consolas", size = math.max(13, math.floor(s * 14.5)), weight = 400, extended = false, antialias = true })
end

createNavEditorFonts()
hook.Add("Initialize", "D3bot_NavEditor_Fonts", createNavEditorFonts)
hook.Add("OnScreenSizeChanged", "D3bot_NavEditor_Fonts", createNavEditorFonts)

-- ============================================================================
-- Dark Slate Palette (aligned with ZSC pdebugmenu.lua)
-- ============================================================================
NavUI.Col = {
	bg = Color(22, 25, 31, 244),
	bgUnfocused = Color(22, 25, 31, 206),
	header = Color(29, 33, 41, 252),
	surface = Color(30, 34, 42, 245),
	card = Color(39, 44, 54, 245),
	cardHover = Color(51, 58, 71, 250),
	cardDown = Color(32, 36, 44, 250),
	cardActive = Color(42, 68, 98, 250),
	border = Color(62, 69, 82, 220),
	borderFocus = Color(86, 156, 214, 245),
	accent = Color(86, 156, 214),
	accentSoft = Color(48, 88, 128),
	text = Color(234, 238, 245),
	dim = Color(156, 165, 180),
	faint = Color(142, 152, 168),
	placeholder = Color(186, 198, 218),
	hintBg = Color(34, 41, 52, 235),
	hintText = Color(248, 220, 138),
	success = Color(98, 198, 126),
	successBg = Color(38, 92, 62),
	warn = Color(236, 190, 82),
	danger = Color(226, 96, 96),
	dangerBg = Color(122, 46, 50),
}
local C = NavUI.Col

-- ============================================================================
-- Reusable Dark Widgets
-- ============================================================================
function NavUI.MakeSection(parent, text)
	local lbl = vgui.Create("DLabel", parent)
	lbl:Dock(TOP)
	lbl:SetTall(UI(26))
	lbl:DockMargin(UI(8), UI(8), UI(8), UI(2))
	lbl:SetFont(NavUI.Fonts.Section)
	lbl:SetText(text)
	lbl:SetTextColor(C.accent)
	return lbl
end

function NavUI.MakeButton(parent, text, opts, onClick)
	opts = opts or {}
	local btn = vgui.Create("DButton", parent)
	btn:SetText("")
	btn._label = text or ""
	btn._bg = opts.bg or C.card
	btn._accentBar = opts.accentBar
	btn._activeFn = opts.activeFn
	btn._disabledFn = opts.disabledFn
	btn._font = opts.font or NavUI.Fonts.Small
	btn._alignLeft = opts.alignLeft == true
	btn.SetLabelText = function(self, t) self._label = t or "" end
	btn.Paint = function(self, w, h)
		local disabled = self._disabledFn and self._disabledFn() or false
		local active = (not disabled) and self._activeFn and self._activeFn() or false
		local bg = active and C.cardActive or self._bg
		if disabled then
			bg = Color(30, 34, 42, 190)
		elseif self:IsDown() then
			bg = C.cardDown
		elseif self:IsHovered() then
			bg = active and Color(50, 82, 118, 252) or Color(math.min(bg.r + 16, 255), math.min(bg.g + 16, 255), math.min(bg.b + 16, 255), 250)
		end
		draw.RoundedBox(4, 0, 0, w, h, bg)
		if self._accentBar then
			draw.RoundedBoxEx(4, 0, 0, UI(3), h, disabled and C.faint or self._accentBar, true, false, true, false)
		elseif active then
			draw.RoundedBoxEx(4, 0, 0, UI(3), h, C.accent, true, false, true, false)
		end
		local borderCol = active and C.accent or C.border
		surface.SetDrawColor(borderCol.r, borderCol.g, borderCol.b, disabled and 90 or 180)
		surface.DrawOutlinedRect(0, 0, w, h, 1)

		local txtCol = disabled and C.faint or C.text
		if self._alignLeft then
			local pad = self._accentBar and UI(9) or UI(8)
			draw.SimpleText(self._label, self._font, pad, h * 0.5, txtCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		else
			draw.SimpleText(self._label, self._font, w * 0.5, h * 0.5, txtCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
	end
	btn.DoClick = function(self)
		if self._disabledFn and self._disabledFn() then return end
		if onClick then onClick(self) end
	end
	return btn
end

function NavUI.MakeCheckRow(parent, label, convarName, desc)
	local row = vgui.Create("DButton", parent)
	row:Dock(TOP)
	row:SetTall(desc and UI(46) or UI(32))
	row:DockMargin(UI(8), UI(2), UI(8), UI(2))
	row:SetText("")
	row.Paint = function(self, w, h)
		local cv = convarName and GetConVar(convarName)
		local checked = cv and cv:GetBool() or false
		local bg = self:IsHovered() and C.cardHover or C.card
		draw.RoundedBox(4, 0, 0, w, h, bg)

		-- Toggle pill on the right
		local pillW, pillH = UI(38), UI(20)
		local px = w - pillW - UI(8)
		local py = math.floor((h - pillH) * 0.5)
		draw.RoundedBox(math.floor(pillH * 0.5), px, py, pillW, pillH, checked and C.success or Color(64, 70, 82))
		local knobSz = pillH - UI(4)
		local kx = checked and (px + pillW - knobSz - UI(2)) or (px + UI(2))
		draw.RoundedBox(math.floor(knobSz * 0.5), kx, py + UI(2), knobSz, knobSz, Color(245, 248, 252))

		if desc then
			draw.SimpleText(label, NavUI.Fonts.Body, UI(10), UI(14), C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			draw.SimpleText(desc, NavUI.Fonts.Small, UI(10), UI(33), C.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		else
			draw.SimpleText(label, NavUI.Fonts.Body, UI(10), h * 0.5, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end
	row.DoClick = function()
		local cv = convarName and GetConVar(convarName)
		if cv then
			RunConsoleCommand(convarName, cv:GetBool() and "0" or "1")
		end
	end
	return row
end

function NavUI.MakeSegmented(parent, items, getActiveVal, onSelect)
	local bar = vgui.Create("DPanel", parent)
	bar:Dock(TOP)
	bar:SetTall(UI(32))
	bar:DockMargin(UI(8), UI(2), UI(8), UI(4))
	bar.Paint = function(_, w, h)
		draw.RoundedBox(4, 0, 0, w, h, C.surface)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 180)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	local btns = {}
	for i, it in ipairs(items) do
		local b = vgui.Create("DButton", bar)
		b:SetText("")
		b.Paint = function(self, w, h)
			local isAct = getActiveVal() == it.val
			if isAct then
				draw.RoundedBox(3, 1, 1, w - 2, h - 2, C.accentSoft)
				surface.SetDrawColor(C.accent.r, C.accent.g, C.accent.b, 255)
				surface.DrawRect(UI(4), h - UI(2), w - UI(8), UI(2))
			elseif self:IsHovered() then
				draw.RoundedBox(3, 1, 1, w - 2, h - 2, C.cardHover)
			end
			draw.SimpleText(it.label, NavUI.Fonts.Small, w * 0.5, h * 0.5, isAct and C.text or C.dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
		b.DoClick = function()
			if onSelect then onSelect(it.val) end
		end
		btns[i] = b
	end
	bar.PerformLayout = function(_, w, h)
		local bw = w / #btns
		for i = 1, #btns do
			btns[i]:SetPos(math.floor((i - 1) * bw), 0)
			btns[i]:SetSize(math.ceil(bw), h)
		end
	end
	return bar
end

function NavUI.StyleComboBox(cb)
	cb:SetFont(NavUI.Fonts.Small)
	cb:SetTextColor(C.text)
	cb.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and C.cardHover or C.card)
		local bCol = self:IsMenuOpen() and C.accent or C.border
		surface.SetDrawColor(bCol.r, bCol.g, bCol.b, 210)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	local oldOpenMenu = cb.OpenMenu
	cb.OpenMenu = function(self, pControlOpener)
		if oldOpenMenu then oldOpenMenu(self, pControlOpener) end
		local menu = self.Menu
		if not IsValid(menu) then return end
		menu.Paint = function(_, w, h)
			draw.RoundedBox(5, 0, 0, w, h, Color(25, 29, 37, 252))
			surface.SetDrawColor(C.borderFocus.r, C.borderFocus.g, C.borderFocus.b, 220)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
		end
		local canvas = menu.GetCanvas and menu:GetCanvas()
		local children = IsValid(canvas) and canvas:GetChildren() or menu:GetChildren()
		for _, opt in ipairs(children) do
			if IsValid(opt) and opt.SetFont then
				opt:SetFont(NavUI.Fonts.Small)
				opt:SetTextColor(C.text)
				opt:SetTall(UI(28))
				opt.Paint = function(selfOpt, w, h)
					if selfOpt:IsHovered() then
						draw.RoundedBox(3, 2, 1, w - 4, h - 2, C.cardActive)
						draw.RoundedBoxEx(3, 2, 1, UI(3), h - 2, C.accent, true, false, true, false)
					end
				end
			end
		end
		menu:InvalidateLayout(true)
		menu:MoveToFront()
	end
	return cb
end

function NavUI.StyleTextEntry(entry)
	entry:SetFont(NavUI.Fonts.Mono)
	entry:SetTextColor(C.text)
	entry:SetCursorColor(C.accent)
	entry:SetHighlightColor(C.accentSoft)
	entry:SetPlaceholderColor(C.placeholder)
	entry.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(20, 23, 29, 250))
		local bCol = self:HasFocus() and C.accent or C.border
		surface.SetDrawColor(bCol.r, bCol.g, bCol.b, 220)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		self:DrawTextEntryText(C.text, C.accentSoft, C.accent)
		if self:GetValue() == "" and self.GetPlaceholderText and self:GetPlaceholderText() then
			draw.SimpleText(self:GetPlaceholderText(), NavUI.Fonts.Small, UI(6), h * 0.5, C.placeholder, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end
	NavUI.AttachTextEntryKeyboardGuard(entry)
	return entry
end

-- Only enable panel keyboard capture while a text entry is actively focused,
-- so players can click buttons/tabs while STILL flying with WASD!
function NavUI.AttachTextEntryKeyboardGuard(entry)
	local oldFocus = entry.OnGetFocus
	entry.OnGetFocus = function(self)
		if IsValid(D3bot.MeshingWindow) then
			D3bot.MeshingWindow:SetKeyboardInputEnabled(true)
		end
		if oldFocus then oldFocus(self) end
	end
	local oldBlur = entry.OnLoseFocus
	entry.OnLoseFocus = function(self)
		if IsValid(D3bot.MeshingWindow) then
			D3bot.MeshingWindow:SetKeyboardInputEnabled(false)
		end
		if oldBlur then oldBlur(self) end
	end
end

-- ============================================================================
-- Language Detection & Concise Bilingual Parameter Glosses
-- Chinese clients: concise bilingual ("Direction · 单向通行");
-- English clients (gmod_language = en*): pure English ONLY, zero Chinese.
-- ============================================================================
function NavUI.IsChinese(forceZh)
	if forceZh ~= nil then return not not forceZh end
	local cvar = GetConVar and GetConVar("gmod_language")
	local lang = cvar and cvar:GetString() or "zh-CN"
	return not string.match(lang or "", "^en")
end

NavUI.ParamLabels = {
	Jump = "节点跳跃",
	JumpTo = "途经跳跃",
	Duck = "节点蹲伏",
	DuckTo = "途经蹲伏",
	Wall = "遇墙行为",
	See = "视野检测",
	Aim = "节点朝向",
	AimTo = "途经朝向",
	Cost = "额外代价",
	Condition = "通行条件",
	BlockEntity = "阻断实体",
	BlockRadius = "阻断半径",
	BlockBeforeWave = "该波前封锁",
	BlockAfterWave = "该波后封锁",
	Direction = "单向通行",
	Walking = "需行走",
	Pouncing = "需扑击",
	CrabPouncing = "需蟹扑",
	Climbing = "需攀爬",
	Jumping = "需跳跃",
	Path = "路径类型",
	Ladder = "梯子行为",
	MaxHeight = "最大高度",
	MaxWidth = "最大宽度",
	DMGPerSecond = "区域秒伤",
	BotMod = "触发增减僵尸",
	Volume = "修正体积",
	VolumeZMin = "体积底高",
	VolumeZMax = "体积顶高",
}

NavUI.ParamValueLabels = {
	Disabled = "禁止",
	Always = "总是",
	Close = "靠近时",
	Suicide = "自杀",
	Retarget = "重寻路",
	Straight = "直视",
	Unblocked = "无遮挡",
	Blocked = "封锁",
	MapUnblocked = "无笔刷遮挡",
	Forward = "正向",
	Backward = "反向",
	Needed = "必需",
	Ladder = "梯子",
	NoDismount = "禁中途下梯",
	BlockAll = "全禁入",
	NoJump = "禁自动跳",
	PreferCrouch = "优先蹲伏",
	AmbushHint = "伏击推荐点",
}

NavUI.MapParamLabels = {
	BotMod = "僵尸数修正",
	ZPP = "每玩家基数",
	ZPPM = "每玩家上限",
	ZPPW = "每玩家每波增量",
	ZPM = "每分钟增量",
	ZPW = "每波基础增量",
	SPP = "每玩家幸存者比",
	SCA = "幸存者Bot增减",
}

NavUI.ParamInputHints = {
	Cost = { zh = "数字，寻路额外代价（正数提高绕行权重，如 500）", en = "Number, extra path cost (e.g. 500)" },
	BlockEntity = { zh = "实体类名（如 func_door / prop_dynamic）", en = "Entity class name (e.g. func_door)" },
	BlockRadius = { zh = "正数，阻断实体检测半径（单位 u，如 64）", en = "Positive number, check radius in units (e.g. 64)" },
	BlockBeforeWave = { zh = "整数波次，该波之前封锁（如 3）", en = "Integer wave, blocked before this wave (e.g. 3)" },
	BlockAfterWave = { zh = "整数波次，该波之后封锁（如 4）", en = "Integer wave, blocked after this wave (e.g. 4)" },
	MaxHeight = { zh = "正数，最大通道净高（单位 u，蹲伏通道填 40）", en = "Positive number, max ceiling height in units (e.g. 40)" },
	MaxWidth = { zh = "正数，最大通道净宽（单位 u，大体型 Boss 绕行判定，如 48）", en = "Positive number, max corridor width in units (e.g. 48)" },
	DMGPerSecond = { zh = "正数，区域每秒伤害（如 10）", en = "Positive number, damage per second (e.g. 10)" },
	BotMod = { zh = "数字，前面 ± 表示增减僵尸数（如 +2 / -1）", en = "Number with +/- to add or remove zombies (e.g. +2 / -1)" },
	VolumeZMin = { zh = "数字，修正体积生效的最低 Z 坐标（默认节点 Z-16）", en = "Number, volume min Z world coordinate (default node Z-16)" },
	VolumeZMax = { zh = "数字，修正体积生效的最高 Z 坐标（默认节点 Z+96）", en = "Number, volume max Z world coordinate (default node Z+96)" },
}

NavUI.MapParamInputHints = {
	BotMod = { zh = "整数，前面 ± 表示增减地图僵尸数（如 +4 / -2）", en = "Integer with +/- to adjust zombie count (e.g. +4 / -2)" },
	ZPP = { zh = "数字，每名玩家基础僵尸数（如 1.2）", en = "Number, base zombies per human player (e.g. 1.2)" },
	ZPPM = { zh = "数字，每名玩家僵尸上限（如 4）", en = "Number, max zombies per human player (e.g. 4)" },
	ZPPW = { zh = "数字，每名玩家每波增量（如 0.25）", en = "Number, extra zombies per player per wave (e.g. 0.25)" },
	ZPM = { zh = "数字，每分钟新增僵尸数（如 0.5）", en = "Number, extra zombies per minute (e.g. 0.5)" },
	ZPW = { zh = "数字，每波固定新增僵尸数（如 1）", en = "Number, flat extra zombies per wave (e.g. 1)" },
	SPP = { zh = "数字，每名玩家幸存者 Bot 比例（如 0.5）", en = "Number, survivor bots per human player (e.g. 0.5)" },
	SCA = { zh = "整数，前面 ± 表示增减幸存者 Bot（如 +2 / -1）", en = "Integer with +/- to adjust survivor bots (e.g. +2 / -1)" },
}

function NavUI.IsEnumParam(key)
	local candidates = D3bot.Params and D3bot.Params.Correct and D3bot.Params.Correct[key]
	return candidates ~= nil and #candidates > 0
end

function NavUI.GetParamInputHint(key, forceZh)
	local entry = NavUI.ParamInputHints[key]
	if entry then
		return NavUI.IsChinese(forceZh) and entry.zh or entry.en
	end
	return NavUI.IsChinese(forceZh) and "输入参数值（留空点清除则删除）" or "Enter value (empty + Clear to unset)"
end

function NavUI.GetMapParamInputHint(key, forceZh)
	local entry = NavUI.MapParamInputHints[key]
	if entry then
		return NavUI.IsChinese(forceZh) and entry.zh or entry.en
	end
	return NavUI.IsChinese(forceZh) and "输入数值（留空点清除恢复默认）" or "Enter numeric value (empty + Clear to reset)"
end

function NavUI.FormatParamKey(key, forceZh)
	key = tostring(key or "")
	if not NavUI.IsChinese(forceZh) then return key end
	local zh = NavUI.ParamLabels[key]
	return zh and (key .. " · " .. zh) or key
end

function NavUI.FormatParamValue(key, val, forceZh)
	val = tostring(val or "")
	if not NavUI.IsChinese(forceZh) then return val end
	local zh = NavUI.ParamValueLabels[val]
	return zh and (val .. " · " .. zh) or val
end

function NavUI.FormatMapParamKey(key, forceZh)
	key = tostring(key or "")
	if not NavUI.IsChinese(forceZh) then return key end
	local zh = NavUI.MapParamLabels[key]
	return zh and (key .. " · " .. zh) or key
end

function NavUI.FormatParamRow(key, val, forceZh)
	key = tostring(key or "")
	val = tostring(val or "")
	if not NavUI.IsChinese(forceZh) then
		return key .. " = " .. val
	end
	local zhK = NavUI.ParamLabels[key]
	local zhV = NavUI.ParamValueLabels[val]
	if zhK and zhV then
		return string.format("%s = %s  (%s · %s)", key, val, zhK, zhV)
	elseif zhK then
		return string.format("%s = %s  (%s)", key, val, zhK)
	end
	return key .. " = " .. val
end

-- ============================================================================
-- Two-Mode State Machine:
--   Compact Mode (简洁模式): No sidebar, pure 3D editing + top-left HUD, R cycles 1-8 tools.
--   Advanced Mode (高级模式): Docked right sidebar open & always clickable (WASD still moves!), R cycles sidebar tabs.
--   G toggles Compact <-> Advanced. Esc closes Advanced back to Compact.
-- ============================================================================
local panelFocused = false
local clickerOwnedByEditor = false
local wasDownG = false
local wasDownF7 = false
local wasDownR = false
local wasDownEsc = false
local lastToggleKeyAt = -1
local lastCycleTabAt = -1

function D3bot.IsAdvancedNavEditorOpen()
	return IsValid(D3bot.MeshingWindow)
end

function D3bot.IsMeshingPanelFocused()
	return panelFocused and IsValid(D3bot.MeshingWindow)
end

function D3bot.SetMeshingPanelFocus(enabled)
	enabled = not not enabled
	if not IsValid(D3bot.MeshingWindow) then
		panelFocused = false
		if clickerOwnedByEditor and gui and gui.EnableScreenClicker then
			gui.EnableScreenClicker(false)
			clickerOwnedByEditor = false
		end
		return
	end
	panelFocused = enabled
	if enabled then
		D3bot.MeshingWindow:MakePopup()
		D3bot.MeshingWindow:SetMouseInputEnabled(true)
		D3bot.MeshingWindow:SetKeyboardInputEnabled(false)
		D3bot.MeshingWindow:MoveToFront()
	else
		D3bot.MeshingWindow:SetMouseInputEnabled(false)
		D3bot.MeshingWindow:SetKeyboardInputEnabled(false)
	end
	if gui and gui.EnableScreenClicker then
		gui.EnableScreenClicker(enabled)
		clickerOwnedByEditor = enabled
	end
end

function D3bot.ToggleNavEditorMode()
	if IsValid(D3bot.MeshingWindow) then
		D3bot.MeshingWindow:Remove()
		D3bot.MeshingWindow = nil
		return false
	end
	D3bot.OpenMeshingWindow()
	return true
end

function D3bot.CycleAdvancedNavEditorTab()
	if IsValid(D3bot.MeshingWindow) and D3bot.MeshingWindow.CycleNextTab then
		D3bot.MeshingWindow:CycleNextTab()
	end
end

local function isUserTypingText()
	local pl = LocalPlayer and LocalPlayer()
	if IsValid(pl) and pl.IsTyping and pl:IsTyping() then return true end
	local kb = vgui and vgui.GetKeyboardFocus and vgui.GetKeyboardFocus()
	if IsValid(kb) then
		if kb.IsVisible and not kb:IsVisible() then return false end
		local cls = kb.GetClassName and kb:GetClassName() or ""
		if cls == "TextEntry" then return true end
	end
	return false
end

local function toggleNavEditorByKey()
	local now = RealTime and RealTime() or CurTime()
	if now - lastToggleKeyAt < 0.25 then return end
	lastToggleKeyAt = now
	D3bot.ToggleNavEditorMode()
end

local function cycleTabByKey()
	local now = RealTime and RealTime() or CurTime()
	if now - lastCycleTabAt < 0.2 then return end
	lastCycleTabAt = now
	D3bot.CycleAdvancedNavEditorTab()
end

-- Remove legacy hooks if hot-reloaded
hook.Remove("OnContextMenuOpen", "D3bot_NavMeshUI_ContextOpen")
hook.Remove("OnContextMenuClose", "D3bot_NavMeshUI_ContextClose")
hook.Remove("PlayerButtonDown", "D3bot_NavMeshUI_ToggleFocusG")

-- Event-driven listener alongside Think polling: covers Chinese IME & rapid single-frame taps.
-- F7 is also bound as an IME-safe fallback because Windows Pinyin IME can swallow KEY_G (VK_PROCESSKEY).
hook.Add("PlayerButtonDown", "D3bot_NavMeshUI_ToggleAdvanced", function(pl, key)
	if IsFirstTimePredicted and not IsFirstTimePredicted() then return end
	if IsValid(LocalPlayer and LocalPlayer()) and pl ~= LocalPlayer() then return end
	local st = D3bot.NavEditorState
	local inEdit = st and st.subType == "edit"
	local winValid = IsValid(D3bot.MeshingWindow)
	if not inEdit and not winValid then return end
	if gui and gui.IsGameUIVisible and gui.IsGameUIVisible() then return end
	if isUserTypingText() then return end

	if key == KEY_G or key == KEY_F7 then
		toggleNavEditorByKey()
	elseif key == KEY_ESCAPE and winValid then
		D3bot.MeshingWindow:Remove()
		D3bot.MeshingWindow = nil
	elseif key == KEY_R and winValid then
		cycleTabByKey()
	end
end)

hook.Add("Think", "D3bot_NavMeshUI_InputPoll", function()
	local st = D3bot.NavEditorState
	local inEdit = st and st.subType == "edit"
	local winValid = IsValid(D3bot.MeshingWindow)

	if not winValid then
		if clickerOwnedByEditor and gui and gui.EnableScreenClicker then
			gui.EnableScreenClicker(false)
			clickerOwnedByEditor = false
		end
		panelFocused = false
	end

	if not inEdit and not winValid then
		wasDownG = false
		wasDownF7 = false
		wasDownR = false
		wasDownEsc = false
		return
	end

	if gui and gui.IsGameUIVisible and gui.IsGameUIVisible() then return end

	local typing = isUserTypingText()
	local downG = input and input.IsKeyDown and input.IsKeyDown(KEY_G) or false
	local downF7 = input and input.IsKeyDown and input.IsKeyDown(KEY_F7) or false
	local downR = input and input.IsKeyDown and input.IsKeyDown(KEY_R) or false
	local downEsc = input and input.IsKeyDown and input.IsKeyDown(KEY_ESCAPE) or false

	if not typing then
		if (downG and not wasDownG) or (downF7 and not wasDownF7) then
			toggleNavEditorByKey()
		elseif downEsc and not wasDownEsc and winValid then
			D3bot.MeshingWindow:Remove()
			D3bot.MeshingWindow = nil
		elseif downR and not wasDownR and winValid then
			cycleTabByKey()
		end
	end

	wasDownG = downG
	wasDownF7 = downF7
	wasDownR = downR
	wasDownEsc = downEsc
end)

-- ============================================================================
-- Main Docked Sidebar Window
-- ============================================================================
function D3bot.OpenMeshingWindow()
	if IsValid(D3bot.MeshingWindow) then
		D3bot.MeshingWindow:Remove()
		D3bot.MeshingWindow = nil
	end
	panelFocused = false

	local dFrame = vgui.Create("DFrame")
	dFrame:SetCookieName("d3bot_meshingwindow_v4")
	local defaultW = UI(440)
	local defaultH = math.min(ScrH() - UI(110), UI(800))
	local frameWidth = math.Clamp(dFrame:GetCookieNumber("width", defaultW), UI(390), math.floor(ScrW() * 0.58))
	local frameHeight = math.Clamp(dFrame:GetCookieNumber("height", defaultH), UI(420), ScrH() - UI(40))
	local frameX = dFrame:GetCookieNumber("x", ScrW() - frameWidth - UI(16))
	local frameY = dFrame:GetCookieNumber("y", UI(72))
	frameX = math.Clamp(frameX, UI(8), math.max(UI(8), ScrW() - frameWidth - UI(8)))
	frameY = math.Clamp(frameY, UI(8), math.max(UI(8), ScrH() - UI(60)))

	dFrame:SetPos(frameX, frameY)
	dFrame:SetSize(frameWidth, frameHeight)
	dFrame:SetTitle("")
	dFrame:SetSizable(true)
	dFrame:SetDraggable(true)
	dFrame:ShowCloseButton(false)
	dFrame:DockPadding(0, 0, 0, 0)
	-- Register as a real VGUI2 popup immediately so future SetMouseInputEnabled(true) always receives clicks!
	dFrame:MakePopup()
	dFrame:SetKeyboardInputEnabled(false)
	dFrame._expandedHeight = frameHeight
	dFrame._collapsed = false

	dFrame.Paint = function(self, w, h)
		draw.RoundedBox(6, 0, 0, w, h, panelFocused and C.bg or C.bgUnfocused)
		local bCol = panelFocused and C.borderFocus or C.border
		surface.SetDrawColor(bCol.r, bCol.g, bCol.b, panelFocused and 255 or 175)
		surface.DrawOutlinedRect(0, 0, w, h, panelFocused and 2 or 1)
	end
	D3bot.MeshingWindow = dFrame

	local function storeBounds()
		if not IsValid(dFrame) then return end
		local x, y, width, height = dFrame:GetBounds()
		dFrame:SetCookie("x", tostring(x))
		dFrame:SetCookie("y", tostring(y))
		dFrame:SetCookie("width", tostring(width))
		if not dFrame._collapsed then
			dFrame:SetCookie("height", tostring(height))
		end
	end
	local oldOnRemove = dFrame.OnRemove
	dFrame.OnRemove = function(self)
		storeBounds()
		panelFocused = false
		if clickerOwnedByEditor and gui and gui.EnableScreenClicker then
			gui.EnableScreenClicker(false)
			clickerOwnedByEditor = false
		end
		if D3bot.SendNavMeshEditorCmd then
			D3bot.SendNavMeshEditorCmd("set_ui_mode", "compact")
		end
		if oldOnRemove then oldOnRemove(self) end
	end

	-- Custom Header Bar (draggable title area + Focus toggle + Collapse + Close)
	local header = vgui.Create("DPanel", dFrame)
	header:Dock(TOP)
	header:SetTall(UI(38))
	header.Paint = function(_, w, h)
		draw.RoundedBoxEx(6, 0, 0, w, h, C.header, true, true, false, false)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 150)
		surface.DrawRect(0, h - 1, w, 1)
		draw.SimpleText("DEbot 路径编辑器", NavUI.Fonts.Title, UI(10), h * 0.5, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	header.OnMousePressed = function(self, code)
		if code == MOUSE_LEFT then dFrame:OnMousePressed(code) end
	end
	header.OnMouseReleased = function(self, code)
		dFrame:OnMouseReleased(code)
	end

	local closeBtn = NavUI.MakeButton(header, "×", { bg = C.dangerBg, font = NavUI.Fonts.Title }, function()
		dFrame:Remove()
	end)
	closeBtn:Dock(RIGHT)
	closeBtn:SetWide(UI(30))
	closeBtn:DockMargin(UI(3), UI(4), UI(6), UI(4))

	local collapseBtn
	local bodyContainer
	collapseBtn = NavUI.MakeButton(header, "收起", { bg = C.card, font = NavUI.Fonts.Small }, function()
		dFrame._collapsed = not dFrame._collapsed
		if dFrame._collapsed then
			dFrame._expandedHeight = dFrame:GetTall()
			if IsValid(bodyContainer) then bodyContainer:SetVisible(false) end
			dFrame:SetTall(UI(38))
			dFrame:SetSizable(false)
			collapseBtn:SetLabelText("展开")
		else
			if IsValid(bodyContainer) then bodyContainer:SetVisible(true) end
			dFrame:SetTall(math.max(dFrame._expandedHeight or UI(560), UI(400)))
			dFrame:SetSizable(true)
			collapseBtn:SetLabelText("收起")
		end
	end)
	collapseBtn:Dock(RIGHT)
	collapseBtn:SetWide(UI(50))
	collapseBtn:DockMargin(UI(3), UI(4), 0, UI(4))

	local focusBtn = NavUI.MakeButton(header, "简洁模式 (G)", { bg = C.accentSoft, font = NavUI.Fonts.Small }, function()
		dFrame:Remove()
	end)
	focusBtn:Dock(RIGHT)
	focusBtn:SetWide(UI(112))
	focusBtn:DockMargin(UI(3), UI(4), 0, UI(4))

	bodyContainer = vgui.Create("DPanel", dFrame)
	bodyContainer:Dock(FILL)
	bodyContainer.Paint = function() end

	-- Status + Compact Action Toolbar
	local topBar = vgui.Create("DPanel", bodyContainer)
	topBar:Dock(TOP)
	topBar:SetTall(UI(98))
	topBar:DockMargin(UI(6), UI(6), UI(6), UI(4))
	topBar.Paint = function(_, w, h)
		draw.RoundedBox(5, 0, 0, w, h, C.surface)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 140)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local statusLbl = vgui.Create("DLabel", topBar)
	statusLbl:Dock(TOP)
	statusLbl:SetTall(UI(26))
	statusLbl:DockMargin(UI(8), UI(4), UI(8), UI(2))
	statusLbl:SetFont(NavUI.Fonts.Small)
	statusLbl:SetTextColor(C.success)
	statusLbl:SetText("已同步 Live")

	local row1 = vgui.Create("DPanel", topBar)
	row1:Dock(TOP)
	row1:SetTall(UI(28))
	row1:DockMargin(UI(6), 0, UI(6), UI(4))
	row1.Paint = function() end

	local row2 = vgui.Create("DPanel", topBar)
	row2:Dock(TOP)
	row2:SetTall(UI(28))
	row2:DockMargin(UI(6), 0, UI(6), UI(4))
	row2.Paint = function() end

	local btnUndo = NavUI.MakeButton(row1, "撤销 (0)", {
		bg = C.card,
		disabledFn = function() return (D3bot.NavEditorState and D3bot.NavEditorState.undoCount or 0) == 0 end,
	}, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("undo") end
	end)
	local btnRedo = NavUI.MakeButton(row1, "重做 (0)", {
		bg = C.card,
		disabledFn = function() return (D3bot.NavEditorState and D3bot.NavEditorState.redoCount or 0) == 0 end,
	}, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("redo") end
	end)
	local btnSave = NavUI.MakeButton(row1, "保存草稿", { bg = C.successBg }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("save") end
	end)
	local btnPub = NavUI.MakeButton(row1, "发布 Live", { bg = C.accentSoft }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("publish") end
	end)

	local btnCam = NavUI.MakeButton(row2, "视角: 漫游(假死)", { bg = C.card }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("set_camera", "toggle") end
	end)
	local btnReload = NavUI.MakeButton(row2, "重载磁盘", { bg = C.card }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("reload") end
	end)
	local btnClearSel = NavUI.MakeButton(row2, "清选 (0)", { bg = C.card }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("clear_selection") end
	end)
	local btnExit = NavUI.MakeButton(row2, "退出编辑", { bg = C.dangerBg }, function()
		RunConsoleCommand("d3bot_nav_edit", "off")
	end)

	local function layoutRowButtons(row, btns)
		row.PerformLayout = function(_, w, h)
			local gap = UI(4)
			local bw = math.floor((w - gap * (#btns - 1)) / #btns)
			for i = 1, #btns do
				btns[i]:SetPos((i - 1) * (bw + gap), 0)
				btns[i]:SetSize(bw, h)
			end
		end
	end
	layoutRowButtons(row1, { btnUndo, btnRedo, btnSave, btnPub })
	layoutRowButtons(row2, { btnCam, btnReload, btnClearSel, btnExit })

	local nextRefresh = 0
	topBar.Think = function()
		local now = CurTime()
		if now < nextRefresh then return end
		nextRefresh = now + 0.15
		local st = D3bot.NavEditorState
		if not st then return end
		if st.dirty then
			statusLbl:SetText(string.format("● 草稿未保存  |  Draft %d/%d · Live %d/%d", st.draftNodes or 0, st.draftLinks or 0, st.liveNodes or 0, st.liveLinks or 0))
			statusLbl:SetTextColor(C.warn)
		elseif st.unpublished then
			statusLbl:SetText(string.format("● 已保存 · 未发布  |  Draft %d/%d · Live %d/%d", st.draftNodes or 0, st.draftLinks or 0, st.liveNodes or 0, st.liveLinks or 0))
			statusLbl:SetTextColor(C.accent)
		else
			statusLbl:SetText(string.format("● 已同步 Live  |  节点 %d · 连线 %d", st.draftNodes or 0, st.draftLinks or 0))
			statusLbl:SetTextColor(C.success)
		end
		btnUndo:SetLabelText("撤销 (" .. tostring(st.undoCount or 0) .. ")")
		btnRedo:SetLabelText("重做 (" .. tostring(st.redoCount or 0) .. ")")
		btnCam:SetLabelText(st.cameraMode == "roam" and "视角: 漫游(假死)" or "视角: 实体")
		btnClearSel:SetLabelText("清选 (" .. tostring(#(st.selectedIds or {})) .. ")")
	end

	-- Custom Dark Segmented Tab Bar (replaces ugly native DPropertySheet)
	local tabDefs = {
		{ id = "main", label = "编辑", class = "D3bot_MeshingMain" },
		{ id = "inspector", label = "属性", class = "D3bot_MeshingInspector" },
		{ id = "view", label = "显示", class = "D3bot_MeshingView" },
		{ id = "validate", label = "质检", class = "D3bot_MeshingValidate" },
		{ id = "map", label = "地图", class = "D3bot_MeshingMapParams" },
	}
	local activeTabId = "main"
	local tabPanels = {}

	local tabBar = vgui.Create("DPanel", bodyContainer)
	tabBar:Dock(TOP)
	tabBar:SetTall(UI(34))
	tabBar:DockMargin(UI(6), 0, UI(6), UI(4))
	tabBar.Paint = function(_, w, h)
		draw.RoundedBox(5, 0, 0, w, h, C.surface)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 140)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local contentHost = vgui.Create("DPanel", bodyContainer)
	contentHost:Dock(FILL)
	contentHost:DockMargin(UI(6), 0, UI(6), UI(6))
	contentHost.Paint = function(_, w, h)
		draw.RoundedBox(5, 0, 0, w, h, C.surface)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 130)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local function switchTab(tabId)
		activeTabId = tabId
		for id, pnl in pairs(tabPanels) do
			if IsValid(pnl) then
				pnl:SetVisible(id == tabId)
			end
		end
	end

	dFrame.CycleNextTab = function()
		local curIdx = 1
		for i = 1, #tabDefs do
			if tabDefs[i].id == activeTabId then curIdx = i break end
		end
		local nextIdx = (curIdx % #tabDefs) + 1
		switchTab(tabDefs[nextIdx].id)
	end

	local tabBtns = {}
	for i, td in ipairs(tabDefs) do
		local pnl = vgui.Create(td.class, contentHost)
		pnl:Dock(FILL)
		pnl:SetVisible(td.id == activeTabId)
		tabPanels[td.id] = pnl

		local tb = vgui.Create("DButton", tabBar)
		tb:SetText("")
		tb.Paint = function(self, w, h)
			local isAct = (activeTabId == td.id)
			if isAct then
				draw.RoundedBox(4, 1, 1, w - 2, h - 2, C.cardActive)
				surface.SetDrawColor(C.accent.r, C.accent.g, C.accent.b, 255)
				surface.DrawRect(UI(6), h - UI(2), w - UI(12), UI(2))
			elseif self:IsHovered() then
				draw.RoundedBox(4, 1, 1, w - 2, h - 2, C.cardHover)
			end
			draw.SimpleText(td.label, NavUI.Fonts.Section, w * 0.5, h * 0.5, isAct and C.text or C.dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
		tb.DoClick = function()
			switchTab(td.id)
		end
		tabBtns[i] = tb
	end
	tabBar.PerformLayout = function(_, w, h)
		local bw = w / #tabBtns
		for i = 1, #tabBtns do
			tabBtns[i]:SetPos(math.floor((i - 1) * bw), 0)
			tabBtns[i]:SetSize(math.ceil(bw), h)
		end
	end

	D3bot.SetMeshingPanelFocus(true)
	if D3bot.SendNavMeshEditorCmd then
		D3bot.SendNavMeshEditorCmd("set_ui_mode", "advanced")
	end
end

concommand.Add("d3bot_meshing_menu", function()
	toggleNavEditorByKey()
end)
