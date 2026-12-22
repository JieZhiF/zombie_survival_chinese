-- ============================================================================
-- pdebugmenu.lua — 调试菜单面板（!debugmenu / zs_debugmenu）
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 字体与配色
-- [位置] CreateDebugFonts() / 文件顶部 COL_* 常量
-- [作用] 面板专用中文字体与深色配色，避免与游戏 HUD 字体耦合
-- [常改] 字号、配色常量
--
-- [区域] WrapUtf8
-- [位置] 文件中部
-- [作用] UTF-8 感知折行（CJK 逐字断行、拉丁按词断行）。
--        Derma 的 SetAutoStretchVertical 对多行文本不可靠，
--        所以在构建行之前先自己量出描述区高度，行高才精确。
-- [常改] 一般无需改动
--
-- [区域] BuildRow
-- [位置] 单个调试项卡片
-- [作用] 按 kind 生成控件：bool→勾选框、int/float→滑条、int+enum→下拉、action→执行按钮；
--        下方固定显示描述文本、端标记、ConVar 名（点击复制）与来源文件
-- [常改] HEADER_H / META_H / ROW_GAP 间距
--
-- [区域] MakepDebugMenu
-- [位置] 面板入口（!debugmenu 由服务端鉴权后下发快照再调用）
-- [作用] 左侧分类列表 + 顶部搜索/筛选 + 右侧调试项列表 + 底部工具栏
-- [常改] 窗口尺寸、分类来源（ZS_DEBUG.Categories）
-- ============================================================================

if not CLIENT then return end

-- ============================================================================
-- 字体：优先使用随包 HarmonyOS Sans SC（覆盖 CJK），ConVar 名用等宽字体
-- ============================================================================
local FONT_TITLE = "ZS_DebugTitle"
local FONT_NAME = "ZS_DebugName"
local FONT_DESC = "ZS_DebugDesc"
local FONT_META = "ZS_DebugMeta"

local function CreateDebugFonts()
	-- 字体按 BetterScreenScale 缩放；装载期 InterfaceSize 可能还没就绪，退回 1（Initialize 会再建一次）。
	-- ⚠ 这里不能裸读 GAMEMODE：客户端 include 本文件时 GAMEMODE 可能还是 nil
	--   （2026-11-02 L3 实测：attempt to index global 'GAMEMODE'，整份文件中断，
	--     MakepDebugMenu 因此从未定义）。GAMEMODE 就绪后 Initialize 钩子会再建一次。
	local scale = 1
	if istable(GAMEMODE) and GAMEMODE.InterfaceSize and type(BetterScreenScale) == "function" then
		scale = BetterScreenScale() or 1
	end

	surface.CreateFont(FONT_TITLE, { font = "HarmonyOS Sans SC", size = math.max(12, scale * 20), weight = 700, extended = true, antialias = true })
	surface.CreateFont(FONT_NAME, { font = "HarmonyOS Sans SC", size = math.max(11, scale * 17), weight = 600, extended = true, antialias = true })
	surface.CreateFont(FONT_DESC, { font = "HarmonyOS Sans SC", size = math.max(10, scale * 15), weight = 400, extended = true, antialias = true })
	surface.CreateFont(FONT_META, { font = "Consolas", size = math.max(9, scale * 13), weight = 400, extended = false, antialias = true })
end

CreateDebugFonts()
hook.Add("Initialize", "ZS_DebugMenu_Fonts", CreateDebugFonts)
hook.Add("OnScreenSizeChanged", "ZS_DebugMenu_Fonts", CreateDebugFonts)

-- ============================================================================
-- 配色
-- ============================================================================
local COL_BG = Color(28, 30, 35, 250)
local COL_SIDE = Color(34, 37, 42)
local COL_ROW = Color(43, 46, 52)
local COL_ROW_HOVER = Color(56, 60, 68)
local COL_BORDER = Color(68, 73, 82)
local COL_TEXT = Color(232, 234, 238)
local COL_DIM = Color(148, 155, 166)
local COL_FAINT = Color(110, 116, 126)
local COL_ACCENT = Color(86, 156, 214)
local COL_ON = Color(118, 199, 118)
local COL_WARN = Color(232, 190, 96)
local COL_DANGER = Color(232, 122, 122)

-- ============================================================================
-- 布局常量
-- ============================================================================
local ROW_GAP = 6
local HEADER_H = 28
local META_H = 18
local ROW_PAD = 10
local SIDE_W = 190
local TITLE_H = 40
local TOOLBAR_H = 34

-- ============================================================================
-- 文案（中英双语，跟随客户端语言）
-- ============================================================================
local T = ZS_DEBUG.Text

local L = {
	title         = { zh = "ZS 调试菜单", en = "ZS Debug Menu" },
	category      = { zh = "分类", en = "Category" },
	all           = { zh = "全部", en = "All" },
	search        = { zh = "搜索名称 / 变量 / 描述…", en = "Search name / cvar / description…" },
	onlyEnabled   = { zh = "只看已开启", en = "Enabled only" },
	refresh       = { zh = "刷新服务端", en = "Refresh server" },
	resetPage     = { zh = "恢复默认值", en = "Reset defaults" },
	export        = { zh = "导出到控制台", en = "Dump to console" },
	close         = { zh = "关闭", en = "Close" },
	run           = { zh = "执行", en = "Run" },
	copied        = { zh = "已复制到剪贴板", en = "Copied to clipboard" },
	syncing       = { zh = "正在同步服务端数据…", en = "Syncing server data…" },
	client        = { zh = "客户端", en = "Client" },
	server        = { zh = "服务端", en = "Server" },
	empty         = { zh = "没有符合条件的调试项。", en = "No debug options match the current filter." },
	status        = { zh = "注册 %d 项 · 显示 %d 项 · 已开启 %d 项", en = "%d registered · %d shown · %d enabled" },
	dangerTip     = { zh = "慎改", en = "Risky" },
	resetDone     = { zh = "已恢复默认值", en = "Reset to defaults" },
}

-- ============================================================================
-- WrapUtf8(text, font, maxWidth)
-- 把文本按最大宽度折行。UTF-8 感知：ASCII 字母数字累积成词，其余（含 CJK）逐字断行。
-- 返回：折行后的文本（含 \n）、行数、单行行高
-- ============================================================================
local function WrapUtf8(text, font, maxWidth)
	surface.SetFont(font)

	local _, lineHeight = surface.GetTextSize("A")
	if not lineHeight or lineHeight <= 0 then lineHeight = 16 end

	local lines = {}
	local line = ""
	local lineWidth = 0
	local pending = ""

	-- 把累积中的拉丁词拼到当前行（必要时换行）
	local function FlushWord()
		if pending == "" then return end

		local w = surface.GetTextSize(pending)

		if lineWidth > 0 and lineWidth + w > maxWidth then
			lines[#lines + 1] = line
			line = pending
			lineWidth = w
		else
			line = line .. pending
			lineWidth = lineWidth + w
		end

		pending = ""
	end

	local i, n = 1, #text

	while i <= n do
		local b = string.byte(text, i)

		-- 按 UTF-8 首字节判断该字符占几个字节
		local charLen = 1
		if b >= 0xF0 then
			charLen = 4
		elseif b >= 0xE0 then
			charLen = 3
		elseif b >= 0xC0 then
			charLen = 2
		end

		local ch = string.sub(text, i, i + charLen - 1)
		i = i + charLen

		if ch == "\n" then
			-- 显式换行：结词并换行
			FlushWord()
			lines[#lines + 1] = line
			line, lineWidth = "", 0
		elseif b < 0x80 and string.match(ch, "[%w]") then
			-- 拉丁字母/数字：先累积成词，避免把单词从中间切断
			pending = pending .. ch
		else
			FlushWord()

			local w = surface.GetTextSize(ch)

			if lineWidth > 0 and lineWidth + w > maxWidth then
				lines[#lines + 1] = line
				line, lineWidth = "", 0
			end

			line = line .. ch
			lineWidth = lineWidth + w
		end
	end

	FlushWord()
	lines[#lines + 1] = line

	return table.concat(lines, "\n"), #lines, lineHeight
end

-- ============================================================================
-- MatchesFilter(opt, category, keyword, onlyEnabled)
-- 关键词同时匹配中英文名、描述、ConVar 名、命令名、来源文件与 ID。
-- ============================================================================
local function MatchesFilter(opt, category, keyword, onlyEnabled)
	if category and category ~= "all" and opt.category ~= category then
		return false
	end

	if onlyEnabled then
		if opt.kind == "action" then
			return false
		end

		local value = ZS_DEBUG.GetCurrentValue(opt)

		if opt.kind == "bool" then
			if value ~= "1" then return false end
		else
			local num = tonumber(value or "")
			if num == nil or num == tonumber(opt.default or "0") then return false end
		end
	end

	if keyword and keyword ~= "" then
		local haystack = table.concat({
			opt.name and opt.name.zh or "",
			opt.name and opt.name.en or "",
			opt.desc and opt.desc.zh or "",
			opt.desc and opt.desc.en or "",
			opt.cvar or "",
			opt.command or "",
			opt.source or "",
			opt.id or "",
		}, "\n"):lower()

		if not string.find(haystack, keyword, 1, true) then
			return false
		end
	end

	return true
end

-- ============================================================================
-- 当前面板里所有“值控件”的刷新闭包
-- ============================================================================
local Rows = {}

-- ============================================================================
-- BuildRow — 构建单个调试项卡片，返回该卡片占用的高度
-- ============================================================================
local function BuildRow(canvas, opt, width, y)
	local scale = BetterScreenScale()
	local row = vgui.Create("DPanel", canvas)
	row:SetPos(0, y)
	row:SetWide(width)
	row:SetTall((HEADER_H + 2) * scale)

	local descText = T(opt.desc)
	local wrapped, lineCount, lineHeight = WrapUtf8(descText, FONT_DESC, width - 24 * scale)
	local descHeight = lineCount * lineHeight

	local height = (HEADER_H + 2 + 6 + META_H + ROW_PAD) * scale + descHeight
	row:SetTall(height)

	row.Paint = function(self, w, h)
		draw.RoundedBox(4 * scale, 0, 0, w, h, self:IsHovered() and COL_ROW_HOVER or COL_ROW)

		-- 左侧 3px 竖条：区分客户端(蓝) / 服务端(黄) / 命令(绿)
		local barColor = COL_ACCENT
		if opt.kind == "action" then
			barColor = COL_ON
		elseif opt.realm == "server" then
			barColor = COL_WARN
		end

		surface.SetDrawColor(barColor)
		surface.DrawRect(0, 4 * scale, 3 * scale, h - 8 * scale)

		-- 危险项在右上角加一个红底标记
		if opt.danger then
			surface.SetFont(FONT_META)
			local tw = surface.GetTextSize(T(L.dangerTip))
			surface.SetDrawColor(COL_DANGER)
			surface.DrawRect(w - tw - 26 * scale, 6 * scale, tw + 18 * scale, 16 * scale)
			draw.SimpleText(T(L.dangerTip), FONT_META, w - 17 * scale, 14 * scale, Color(30, 30, 30), TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		end
	end

	-- ------------------------------------------------------------------
	-- 标题行：左侧控件 + 名称
	-- ------------------------------------------------------------------
	local controlX = 12 * scale
	local nameX = controlX
	local updateValue

	if opt.kind == "bool" then
		local checkbox = vgui.Create("DCheckBox", row)
		checkbox:SetPos(controlX, (HEADER_H * scale - 16 * scale) / 2)
		checkbox:SetSize(16 * scale, 16 * scale)
		checkbox:SetValue(ZS_DEBUG.GetCurrentValue(opt) == "1" and 1 or 0)

		local bInternal = false
		checkbox.OnChange = function(self, bVal)
			if bInternal then return end

			if opt.realm == "server" then
				ZS_DEBUG.SetServerValue(opt, bVal and "1" or "0")
			else
				ZS_DEBUG.SetClientValue(opt, bVal and "1" or "0")
			end
		end

		updateValue = function()
			local v = ZS_DEBUG.GetCurrentValue(opt)
			bInternal = true
			checkbox:SetValue(v == "1" and 1 or 0)
			bInternal = false
		end

		nameX = controlX + 24 * scale

	elseif opt.kind == "int" and opt.enum then
		local combo = vgui.Create("DComboBox", row)
		combo:SetPos(controlX, 3 * scale)
		combo:SetSize(150 * scale, 22 * scale)

		local current = tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or (opt.min or 0)

		for i = (opt.min or 0), (opt.max or 0) do
			local entry = opt.enum[i]
			combo:AddChoice(entry and T(entry) or tostring(i), i, i == current)
		end

		local bInternal = false
		combo.OnSelect = function(self, index, value, data)
			if bInternal then return end

			local num = tonumber(data)
			if num == nil then return end

			if opt.realm == "server" then
				ZS_DEBUG.SetServerValue(opt, tostring(num))
			else
				ZS_DEBUG.SetClientValue(opt, tostring(num))
			end
		end

		updateValue = function()
			local v = tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or (opt.min or 0)
			local entry = opt.enum[v]

			bInternal = true
			combo:SetValue(entry and T(entry) or tostring(v))
			bInternal = false
		end

		nameX = controlX + 160 * scale

	elseif opt.kind == "int" then
		local slider = vgui.Create("DNumSlider", row)
		slider:SetPos(controlX - 14 * scale, -2 * scale)
		slider:SetSize(220 * scale, 30 * scale)
		slider:SetText("")
		slider:SetMin(opt.min or 0)
		slider:SetMax(opt.max or 10)
		slider:SetDecimals(0)
		slider:SetValue(tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or 0)

		local bInternal = false
		slider.OnValueChanged = function(self, val)
			if bInternal then return end

			local num = math.floor((tonumber(val) or 0) + 0.5)

			if opt.realm == "server" then
				ZS_DEBUG.SetServerValue(opt, tostring(num))
			else
				ZS_DEBUG.SetClientValue(opt, tostring(num))
			end
		end

		updateValue = function()
			local v = tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or 0
			bInternal = true
			slider:SetValue(v)
			bInternal = false
		end

		nameX = controlX + 216 * scale

	elseif opt.kind == "float" then
		local dec = math.max(0, math.floor(tonumber(opt.decimals) or 1))
		local fmt = "%." .. tostring(dec) .. "f"
		local slider = vgui.Create("DNumSlider", row)
		slider:SetPos(controlX - 14 * scale, -2 * scale)
		slider:SetSize(220 * scale, 30 * scale)
		slider:SetText("")
		slider:SetMin(opt.min or 0)
		slider:SetMax(opt.max or 5)
		slider:SetDecimals(dec)
		slider:SetValue(tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or 0)

		local bInternal = false
		slider.OnValueChanged = function(self, val)
			if bInternal then return end

			local num = tonumber(val) or 0
			if opt.min then num = math.max(num, opt.min) end
			if opt.max then num = math.min(num, opt.max) end
			local formatted = string.format(fmt, num)

			if opt.realm == "server" then
				ZS_DEBUG.SetServerValue(opt, formatted)
			else
				ZS_DEBUG.SetClientValue(opt, formatted)
			end
		end

		updateValue = function()
			local v = tonumber(ZS_DEBUG.GetCurrentValue(opt) or opt.default) or 0
			bInternal = true
			slider:SetValue(v)
			bInternal = false
		end

		nameX = controlX + 216 * scale

	else
		-- action：一个执行按钮
		local btn = vgui.Create("DButton", row)
		btn:SetPos(controlX, 3 * scale)
		btn:SetSize(70 * scale, 22 * scale)
		btn:SetText(T(L.run))
		btn:SetTextColor(COL_TEXT)
		btn.DoClick = function()
			ZS_DEBUG.RunOption(opt)
			if opt.closeMenu and IsValid(pDebugMenu) then
				pDebugMenu:Close()
			end
		end

		nameX = controlX + 80 * scale
	end

	local name = vgui.Create("DLabel", row)
	name:SetFont(FONT_NAME)
	name:SetTextColor(COL_TEXT)
	name:SetPos(nameX, 4 * scale)
	name:SetText(T(opt.name))
	name:SizeToContents()
	name:SetMouseInputEnabled(false)

	-- ------------------------------------------------------------------
	-- 描述文本（已按宽度预先折行，高度精确可控）
	-- ------------------------------------------------------------------
	local desc = vgui.Create("DLabel", row)
	desc:SetFont(FONT_DESC)
	desc:SetTextColor(COL_DIM)
	desc:SetPos(12 * scale, (HEADER_H + 2) * scale)
	desc:SetSize(width - 24 * scale, descHeight)
	desc:SetText(wrapped)
	desc:SetWrap(false)
	desc:SetMouseInputEnabled(false)

	-- ------------------------------------------------------------------
	-- 底部信息行：端标记 / ConVar 名（可点击复制）/ 来源文件
	-- ------------------------------------------------------------------
	local metaY = (HEADER_H + 2 + 6) * scale + descHeight

	local realmText, realmColor
	if opt.realm == "server" then
		realmText, realmColor = T(L.server), COL_WARN
	else
		realmText, realmColor = T(L.client), COL_ACCENT
	end

	local realmLabel = vgui.Create("DLabel", row)
	realmLabel:SetFont(FONT_META)
	realmLabel:SetTextColor(realmColor)
	realmLabel:SetPos(12 * scale, metaY)
	realmLabel:SetText("[" .. realmText .. "]")
	realmLabel:SizeToContents()
	realmLabel:SetMouseInputEnabled(false)

	local identifier
	if opt.kind == "action" then
		identifier = "cmd: " .. tostring(opt.command)
	else
		identifier = tostring(opt.cvar)
	end

	local idLabel = vgui.Create("DLabel", row)
	idLabel:SetFont(FONT_META)
	idLabel:SetTextColor(COL_ON)
	idLabel:SetPos(12 * scale + realmLabel:GetWide() + 8 * scale, metaY)
	idLabel:SetText(identifier)
	idLabel:SizeToContents()
	idLabel:SetMouseInputEnabled(true)

	-- 点击变量名复制到剪贴板，方便直接去控制台手动调
	idLabel.OnMousePressed = function(self, code)
		if code ~= MOUSE_LEFT then return end

		SetClipboardText(identifier)
		chat.AddText(COL_ACCENT, "[ZS Debug] " .. T(L.copied) .. ": ", COL_TEXT, identifier)
	end

	-- 客户端项若其 ConVar 尚未注册（对应模块还没加载），在来源后标注出来，
	-- 避免玩家以为开关坏了
	local sourceText = tostring(opt.source or "")
	local missingCvar = opt.kind ~= "action" and opt.realm == "client" and not GetConVar(opt.cvar)

	if missingCvar then
		sourceText = sourceText .. "  ·  " .. T(L.notRegistered)
	end

	local sourceLabel = vgui.Create("DLabel", row)
	sourceLabel:SetFont(FONT_META)
	sourceLabel:SetTextColor(missingCvar and COL_DANGER or COL_FAINT)
	sourceLabel:SetPos(12 * scale + realmLabel:GetWide() + 8 * scale + idLabel:GetWide() + 14 * scale, metaY)
	sourceLabel:SetText(sourceText)
	sourceLabel:SizeToContents()
	sourceLabel:SetMouseInputEnabled(false)

	Rows[#Rows + 1] = { opt = opt, update = updateValue }

	return height
end

-- ============================================================================
-- MakepDebugMenu — 创建（或重新聚焦）调试菜单主窗口
-- ============================================================================
function MakepDebugMenu()
	if IsValid(pDebugMenu) then
		-- 已经存在：重新显示并只刷新数值，保留滚动位置
		if not pDebugMenu:IsVisible() then
			pDebugMenu:SetVisible(true)
			pDebugMenu:MakePopup()
		end

		pDebugMenu:RefreshValues()
		return pDebugMenu
	end

	CreateDebugFonts()

	local scale = BetterScreenScale and BetterScreenScale() or 1

	local wide = math.min(math.floor(980 * scale), ScrW() - 60 * scale)
	local tall = math.min(math.floor(690 * scale), ScrH() - 60 * scale)

	-- 新窗口统一使用 DEX 圆角框架（vgui/dexroundedframe.lua）
	local frame = vgui.Create("DEXRoundedFrame")
	pDebugMenu = frame

	frame:SetSize(wide, tall)
	frame:Center()
	frame:SetBorderRadius(6 * scale)
	frame:SetColor(COL_BG)
	frame:SetTitle("")
	frame:SetDraggable(true)
	frame:MakePopup()

	-- 自带标题与自定义关闭按钮，屏蔽 DEX 框架的标题/关闭图标
	if frame.lblTitle then frame.lblTitle:SetVisible(false) end
	if frame.CloseButton then frame.CloseButton:SetVisible(false) end

	frame.State = {
		category = "all",
		search = "",
		onlyEnabled = false,
	}

	-- ------------------------------------------------------------------
	-- 顶部标题栏
	-- ------------------------------------------------------------------
	local titleBar = vgui.Create("DPanel", frame)
	titleBar:SetPos(0, 0)
	titleBar:SetSize(wide, TITLE_H * scale)
	titleBar.Paint = function(self, w, h)
		draw.RoundedBoxEx(6 * scale, 0, 0, w, h, COL_SIDE, true, true, false, false)
		surface.SetDrawColor(COL_BORDER)
		surface.DrawRect(0, h - math.max(1, scale), w, math.max(1, scale))
	end

	local title = vgui.Create("DLabel", titleBar)
	title:SetFont(FONT_TITLE)
	title:SetTextColor(COL_TEXT)
	title:SetPos(14 * scale, 10 * scale)
	title:SetText(T(L.title))
	title:SizeToContents()

	local version = vgui.Create("DLabel", titleBar)
	version:SetFont(FONT_META)
	version:SetTextColor(COL_DIM)
	version:SetPos(14 * scale + title:GetWide() + 10 * scale, 17 * scale)
	version:SetText("v" .. tostring(ZS_DEBUG.Version))
	version:SizeToContents()

	local closeBtn = vgui.Create("DButton", titleBar)
	closeBtn:SetPos(wide - 66 * scale, 9 * scale)
	closeBtn:SetSize(54 * scale, 24 * scale)
	closeBtn:SetText(T(L.close))
	closeBtn:SetTextColor(COL_TEXT)
	closeBtn.DoClick = function() frame:Close() end

	-- ------------------------------------------------------------------
	-- 左侧分类列表
	-- ------------------------------------------------------------------
	local side = vgui.Create("DPanel", frame)
	side:SetPos(0, TITLE_H * scale)
	side:SetSize(SIDE_W * scale, tall - (TITLE_H + TOOLBAR_H) * scale)
	side.Paint = function(self, w, h)
		draw.RoundedBoxEx(0, 0, 0, w, h, COL_SIDE, false, false, false, true)
		surface.SetDrawColor(COL_BORDER)
		surface.DrawRect(w - math.max(1, scale), 0, math.max(1, scale), h)
	end

	local catList = vgui.Create("DListView", side)
	catList:Dock(FILL)
	catList:DockMargin(6 * scale, 8 * scale, 6 * scale, 8 * scale)
	catList:AddColumn(T(L.category))
	catList:SetDataHeight(26 * scale)
	catList:SetMultiSelect(false)

	local allLine = catList:AddLine(T(L.all))
	allLine.CategoryID = "all"

	for _, cat in ipairs(ZS_DEBUG.Categories) do
		local line = catList:AddLine(T(cat.name))
		line.CategoryID = cat.id
	end

	-- ------------------------------------------------------------------
	-- 右侧区域：顶部筛选条 + 下方滚动列表
	-- ------------------------------------------------------------------
	local right = vgui.Create("DPanel", frame)
	right:SetPos(SIDE_W * scale, TITLE_H * scale)
	right:SetSize(wide - SIDE_W * scale, tall - (TITLE_H + TOOLBAR_H) * scale)
	right.Paint = function() end

	-- 筛选条（绝对定位，先建；不参与 Dock 排布，避免抢占滚动区空间）
	local filterPanel = vgui.Create("DPanel", right)
	filterPanel:SetPos(8 * scale, 6 * scale)
	filterPanel:SetSize(right:GetWide() - 16 * scale, 26 * scale)
	filterPanel.Paint = function() end

	-- 滚动列表：留出顶部 36px 给筛选条
	local scroll = vgui.Create("DScrollPanel", right)
	scroll:Dock(FILL)
	scroll:DockMargin(8 * scale, 36 * scale, 8 * scale, 8 * scale)

	local canvas = scroll:GetCanvas()

	local searchEntry = vgui.Create("DTextEntry", filterPanel)
	searchEntry:SetPos(0, 1 * scale)
	searchEntry:SetSize(280 * scale, 24 * scale)
	searchEntry:SetPlaceholderText(T(L.search))
	searchEntry:SetUpdateOnType(true)

	local searchTimer
	searchEntry.OnValueChange = function(self, value)
		frame.State.search = string.lower(string.Trim(value or ""))

		if searchTimer then
			timer.Remove(searchTimer)
		end

		-- 轻微防抖，避免每敲一个字就整表重建
		searchTimer = "ZS_DebugMenu_Search"
		timer.Create(searchTimer, 0.2, 1, function()
			if IsValid(frame) then frame:Rebuild() end
		end)
	end

	-- 只用 DCheckBox + DLabel 组合，避免依赖 DCheckBoxLabel 的可选接口
	local onlyEnabledBox = vgui.Create("DCheckBox", filterPanel)
	onlyEnabledBox:SetPos(294 * scale, 5 * scale)
	onlyEnabledBox:SetSize(16 * scale, 16 * scale)
	onlyEnabledBox.OnChange = function(self, bVal)
		frame.State.onlyEnabled = bVal and true or false
		frame:Rebuild()
	end

	local onlyEnabledLabel = vgui.Create("DLabel", filterPanel)
	onlyEnabledLabel:SetFont(FONT_DESC)
	onlyEnabledLabel:SetTextColor(COL_DIM)
	onlyEnabledLabel:SetPos(315 * scale, 5 * scale)
	onlyEnabledLabel:SetText(T(L.onlyEnabled))
	onlyEnabledLabel:SizeToContents()
	onlyEnabledLabel:SetMouseInputEnabled(false)

	-- ------------------------------------------------------------------
	-- 底部工具条
	-- ------------------------------------------------------------------
	local toolbar = vgui.Create("DPanel", frame)
	toolbar:SetPos(SIDE_W * scale, tall - TOOLBAR_H * scale)
	toolbar:SetSize(wide - SIDE_W * scale, TOOLBAR_H * scale)
	toolbar.Paint = function(self, w, h)
		draw.RoundedBoxEx(0, 0, 0, w, h, COL_SIDE, false, false, true, false)
		surface.SetDrawColor(COL_BORDER)
		surface.DrawRect(0, 0, w, math.max(1, scale))
	end

	local status = vgui.Create("DLabel", toolbar)
	status:SetFont(FONT_META)
	status:SetTextColor(COL_DIM)
	status:SetPos(12 * scale, 11 * scale)
	status:SetText("")
	status:SizeToContents()

	local btnRefresh = vgui.Create("DButton", toolbar)
	btnRefresh:SetSize(112 * scale, 22 * scale)
	btnRefresh:SetText(T(L.refresh))
	btnRefresh:SetTextColor(COL_TEXT)
	btnRefresh.DoClick = function()
		ZS_DEBUG.ServerSynced = false
		ZS_DEBUG.RequestServerState()
		frame:RefreshValues()
		chat.AddText(COL_ACCENT, "[ZS Debug] " .. T(L.syncing))
	end

	local btnExport = vgui.Create("DButton", toolbar)
	btnExport:SetSize(112 * scale, 22 * scale)
	btnExport:SetText(T(L.export))
	btnExport:SetTextColor(COL_TEXT)
	btnExport.DoClick = function()
		RunConsoleCommand("zs_debug_dump")
	end

	local btnReset = vgui.Create("DButton", toolbar)
	btnReset:SetSize(112 * scale, 22 * scale)
	btnReset:SetText(T(L.resetPage))
	btnReset:SetTextColor(COL_TEXT)
	btnReset.DoClick = function()
		frame:ResetVisibleToDefault()
	end

	local function LayoutToolbar()
		local w = toolbar:GetWide()
		local bw, gap, edge = 112 * scale, 6 * scale, 10 * scale
		btnRefresh:SetPos(w - bw - edge, 6 * scale)
		btnExport:SetPos(w - bw - edge - bw - gap, 6 * scale)
		btnReset:SetPos(w - bw - edge - bw - gap - bw - gap, 6 * scale)
	end

	LayoutToolbar()

	-- ------------------------------------------------------------------
	-- 面板方法
	-- ------------------------------------------------------------------
	local function UpdateStatus(shown)
		local text = string.format(T(L.status), #ZS_DEBUG.Options, shown, frame:CountEnabled())

		-- 服务端取值尚未回来时给个提示，避免误以为服务端开关读不到
		if not ZS_DEBUG.ServerSynced then
			text = text .. "  ·  " .. T(L.syncing)
		end

		status:SetText(text)
		status:SizeToContents()
	end

	-- 统计当前“处于非默认状态”的开关数量（用于状态栏）
	function frame:CountEnabled()
		local count = 0

		for _, opt in ipairs(ZS_DEBUG.Options) do
			if opt.kind == "bool" then
				if ZS_DEBUG.GetCurrentValue(opt) == "1" then count = count + 1 end
			elseif opt.kind == "int" then
				local v = tonumber(ZS_DEBUG.GetCurrentValue(opt) or "")
				if v and v ~= tonumber(opt.default or "0") then count = count + 1 end
			end
		end

		return count
	end

	-- 只刷新各行控件取值，不重建列表（不丢滚动位置）
	function frame:RefreshValues()
		for _, entry in ipairs(Rows) do
			if entry.update then entry.update() end
		end

		UpdateStatus(#Rows)
	end

	-- 把当前筛选条件下可见的项恢复为注册表里登记的默认值
	function frame:ResetVisibleToDefault()
		for _, opt in ipairs(ZS_DEBUG.Options) do
			if opt.kind ~= "action" and MatchesFilter(opt, frame.State.category, frame.State.search, false) then
				local def = tostring(opt.default or "0")

				if opt.realm == "server" then
					ZS_DEBUG.SetServerValue(opt, def)
					ZS_DEBUG.ServerValues[opt.cvar] = def
				else
					ZS_DEBUG.SetClientValue(opt, def)
				end
			end
		end

		frame:RefreshValues()
		chat.AddText(COL_ACCENT, "[ZS Debug] " .. T(L.resetDone))
	end

	-- 按当前分类 + 关键词 + 筛选条件重建右侧列表
	function frame:Rebuild()
		Rows = {}

		-- 清空旧卡片（不用 Panel:Clear，逐个子控件移除更稳妥）
		if IsValid(canvas) then
			for _, child in ipairs(canvas:GetChildren()) do
				child:Remove()
			end
		end

		-- 减去左右 DockMargin(8+8) 与滚动条宽度，得到卡片实际可用宽度
		local listW = math.max(right:GetWide() - (16 + 24) * scale, 260 * scale)

		local y = 0
		local shown = 0

		for _, opt in ipairs(ZS_DEBUG.Options) do
			if MatchesFilter(opt, frame.State.category, frame.State.search, frame.State.onlyEnabled) then
				y = y + BuildRow(canvas, opt, listW, y) + ROW_GAP * scale
				shown = shown + 1
			end
		end

		if shown == 0 then
			local empty = vgui.Create("DLabel", canvas)
			empty:SetFont(FONT_DESC)
			empty:SetTextColor(COL_DIM)
			empty:SetPos(12 * scale, 12 * scale)
			empty:SetText(T(L.empty))
			empty:SizeToContents()
			y = 40 * scale
		end

		canvas:SetTall(math.max(y, 1))
		UpdateStatus(shown)
	end

	catList.OnRowSelected = function(self, index, line)
		frame.State.category = line.CategoryID or "all"
		frame:Rebuild()
	end

	-- 窗口尺寸变化：重排主要区块并重建列表（防抖，避免拖动时反复重建）
	local resizeTimer
	frame.OnSizeChanged = function(self, w, h)
		if resizeTimer then timer.Remove(resizeTimer) end

		resizeTimer = "ZS_DebugMenu_Resize"
		timer.Create(resizeTimer, 0.15, 1, function()
			if not IsValid(frame) then return end

			-- 重新取一次缩放：窗口可能是在旧分辨率下开的
			local s = BetterScreenScale()

			titleBar:SetSize(w, TITLE_H * s)
			side:SetTall(h - (TITLE_H + TOOLBAR_H) * s)
			right:SetSize(w - SIDE_W * s, h - (TITLE_H + TOOLBAR_H) * s)
			filterPanel:SetSize(right:GetWide() - 16 * s, 26 * s)
			toolbar:SetPos(SIDE_W * s, h - TOOLBAR_H * s)
			toolbar:SetSize(w - SIDE_W * s, TOOLBAR_H * s)
			closeBtn:SetPos(w - 66 * s, 9 * s)

			LayoutToolbar()
			frame:Rebuild()
		end)
	end

	-- 关闭即销毁，避免残留不可见窗口
	frame.OnClose = function(self)
		self:Remove()
	end

	frame.OnRemove = function()
		hook.Remove("ZS_DebugMenu_StateUpdated", "ZS_DebugMenu_Panel")

		if searchTimer then timer.Remove(searchTimer) end
		if resizeTimer then timer.Remove(resizeTimer) end

		pDebugMenu = nil
	end

	-- 服务端下发新取值时刷新控件（保留滚动位置）
	hook.Add("ZS_DebugMenu_StateUpdated", "ZS_DebugMenu_Panel", function()
		if IsValid(frame) then
			frame:RefreshValues()
		end
	end)

	-- 初始构建：默认选中“全部”，并主动拉一次服务端取值
	if catList.SelectFirstItem then
		catList:SelectFirstItem()
	end

	frame:Rebuild()
	ZS_DEBUG.RequestServerState()

	return frame
end
