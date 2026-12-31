function GM:ForceDermaSkin()
	return "zombiesurvival"
end

local SKIN = {}

SKIN.PrintName = "Zombie Survival Derma Skin"
SKIN.Author = "William \"JetBoom\" Moodhe"
SKIN.DermaVersion = 1

SKIN.bg_color = Color(50, 50, 50, 255)
SKIN.bg_color_sleep = Color(40, 40, 40, 255)
SKIN.bg_color_dark = Color(30, 30, 30, 255)
SKIN.bg_color_bright = Color(80, 80, 80, 255)

SKIN.Colors = {}
SKIN.Colors.Panel = {}
SKIN.Colors.Panel.Normal = Color(50, 50, 50, 120)

function SKIN:PaintPanel(panel, w, h)
	if not panel.m_bBackground then return end

	surface.SetDrawColor(self.Colors.Panel.Normal)
	surface.DrawRect(0, 0, w, h)
end

--SKIN.tooltip = Color(190, 190, 190, 230)

-- 统一深色控件与高对比度文字色板（消除继承 Default 皮肤造成的白底/灰字）
local col_text_light = Color(246, 248, 252, 255)
local col_text_muted = Color(196, 202, 212, 255)
local col_text_dim = Color(165, 172, 184, 255)
local col_frame_bg = Color(34, 38, 44, 244)
local col_frame_bar = Color(24, 27, 32, 255)
local col_panel_bg = Color(42, 46, 53, 235)
local col_cat_bg = Color(48, 52, 60, 255)
local col_cat_hdr = Color(38, 42, 50, 255)
local col_cat_hdr_hover = Color(62, 68, 80, 255)
local col_input_bg = Color(26, 30, 36, 255)
local col_input_focus = Color(102, 162, 232, 255)
local col_border = Color(80, 86, 96, 255)
local col_row_alt = Color(34, 38, 44, 255)
local col_hover = Color(66, 72, 84, 255)
local col_selected = Color(56, 104, 162, 255)

local color_frame_background = Color(0, 0, 0, 220)
SKIN.color_frame_background = color_frame_background
SKIN.color_frame_border = col_border

SKIN.colTextEntryBG = col_input_bg
SKIN.colTextEntryBorder = col_border
SKIN.colTextEntryText = col_text_light
SKIN.colTextEntryTextHighlight = col_selected
SKIN.colTextEntryTextCursor = col_text_light
SKIN.colTextEntryTextPlaceholder = col_text_muted

SKIN.colPropertySheet = col_panel_bg
SKIN.colTab = col_panel_bg
SKIN.colTabInactive = col_frame_bar
SKIN.colTabShadow = Color(18, 20, 24, 255)
SKIN.colTabText = col_text_light
SKIN.colTabTextInactive = col_text_muted

function SKIN:PaintPropertySheet(panel, w, h)
	local ActiveTab = panel:GetActiveTab()
	local Offset = ActiveTab and math.max(0, ActiveTab:GetTall() - 4) or 0

	draw.RoundedBox(4, 0, Offset, w, h - Offset, self.colPropertySheet)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, Offset, w, h - Offset, 1)
end

function SKIN:PaintTab(panel, w, h)
	if panel:GetPropertySheet():GetActiveTab() == panel then
		return self:PaintActiveTab(panel, w, h)
	end

	draw.RoundedBoxEx(4, 0, 0, w, h, self.colTabInactive, true, true, false, false)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintActiveTab(panel, w, h)
	draw.RoundedBoxEx(4, 0, 0, w, h, self.colTab, true, true, false, false)
	surface.SetDrawColor(col_input_focus)
	surface.DrawRect(0, 0, w, 2)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

--[[SKIN.color_textentry_background = Color(40, 40, 40, 255)
SKIN.color_textentry_border = Color(70, 90, 70, 255)]]

local matCorner = Material("zombiesurvival/circlegradient")
local matUpEdge = Material("gui/gradient_up")
local matDownEdge = Material("gui/gradient_down")
local matRightEdge = Material("gui/gradient")
function PaintGenericFrame(panel, x, y, wid, hei, edgesize)
	edgesize = edgesize or math.ceil(math.min(hei * 0.1, math.min(16, wid * 0.1)))
	local hedgesize = edgesize * 0.5
	DisableClipping(true)
	surface.DrawRect(x, y, wid, hei)
	surface.SetMaterial(matUpEdge)
	surface.DrawTexturedRect(x, y - edgesize, wid, edgesize)
	surface.SetMaterial(matDownEdge)
	surface.DrawTexturedRect(x, y + hei, wid, edgesize)
	surface.SetMaterial(matRightEdge)
	surface.DrawTexturedRect(wid, y, edgesize, hei)
	surface.DrawTexturedRectRotated(x + hedgesize * -1, y + hei * 0.5, edgesize, hei, 180)
	surface.SetMaterial(matCorner)
	surface.DrawTexturedRect(x - edgesize, y - edgesize, edgesize, edgesize)
	surface.DrawTexturedRectRotated(x + wid + hedgesize, y - hedgesize, edgesize, edgesize, 270)
	surface.DrawTexturedRectRotated(x + wid + hedgesize, y + hei + hedgesize, edgesize, edgesize, 180)
	surface.DrawTexturedRectRotated(x - hedgesize, y + hei + hedgesize, edgesize, edgesize, 90)
	DisableClipping(false)
end

function SKIN:PaintFrame(panel, w, h)
	if panel.ColorOverride then
		surface.SetDrawColor(panel.ColorOverride)
		PaintGenericFrame(panel, 0, 0, w, h)
		return
	end

	draw.RoundedBox(4, 0, 0, w, h, col_frame_bg)
	surface.SetDrawColor(col_frame_bar)
	surface.DrawRect(0, 0, w, 24)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

--[[function SKIN:DrawBorder(x, y, w, h, border)
	surface.SetDrawColor(border)
	surface.DrawOutlinedRect(x, y, w, h)
	surface.SetDrawColor(border.r * 0.75, border.g * 0.75, border.b * 0.5, border.a)
	surface.DrawOutlinedRect(x + 1, y + 1, w - 2, h - 2)
	surface.SetDrawColor(border.r * 0.5, border.g * 0.5, border.b * 0.5, border.a)
	surface.DrawOutlinedRect(x + 2, y + 2, w - 4, h - 4)
end

function SKIN:PaintTooltip(panel)
	local w, h = panel:GetSize()

	DisableClipping(true)

	self:DrawGenericBackground(0, 0, w, h, self.tooltip)
	panel:DrawArrow(0, 0)

	DisableClipping(false)
end

function SKIN:PaintButton(panel)
	local w, h = panel:GetSize()

	if panel.m_bBackground then
		local col = self.control_color
		if panel:GetDisabled() then
			col = self.control_color_dark
		elseif panel.Depressed then
			col = self.control_color_active
		elseif panel.Hovered then
			col = self.control_color_highlight
		end

		draw.RoundedBox(8, 0, 0, w, h, col)
	end
end]]

SKIN.Colours = {}

SKIN.Colours.Window = {}
SKIN.Colours.Window.TitleActive			= col_text_light
SKIN.Colours.Window.TitleInactive		= col_text_muted

SKIN.Colours.Button = {}
SKIN.Colours.Button.Normal				= col_text_light
SKIN.Colours.Button.Hover				= Color(255, 255, 255, 255)
SKIN.Colours.Button.Down				= Color(255, 255, 255, 255)
SKIN.Colours.Button.Disabled			= col_text_dim

SKIN.Colours.Tab = {}
SKIN.Colours.Tab.Active = {}
SKIN.Colours.Tab.Active.Normal			= col_text_light
SKIN.Colours.Tab.Active.Hover			= Color(255, 255, 255, 255)
SKIN.Colours.Tab.Active.Down			= Color(255, 255, 255, 255)
SKIN.Colours.Tab.Active.Disabled		= col_text_dim

SKIN.Colours.Tab.Inactive = {}
SKIN.Colours.Tab.Inactive.Normal		= col_text_muted
SKIN.Colours.Tab.Inactive.Hover			= col_text_light
SKIN.Colours.Tab.Inactive.Down			= col_text_light
SKIN.Colours.Tab.Inactive.Disabled		= col_text_dim

SKIN.Colours.Label = {}
SKIN.Colours.Label.Default				= col_text_light
SKIN.Colours.Label.Bright				= Color(255, 255, 255, 255)
SKIN.Colours.Label.Dark					= Color(224, 228, 236, 255)
SKIN.Colours.Label.Highlight			= col_input_focus

SKIN.Colours.Tree = {}
SKIN.Colours.Tree.Lines					= col_border
SKIN.Colours.Tree.Normal				= col_text_light
SKIN.Colours.Tree.Hover					= Color(255, 255, 255, 255)
SKIN.Colours.Tree.Selected				= Color(255, 255, 255, 255)

SKIN.Colours.Properties = {}
SKIN.Colours.Properties.Line_Normal			= col_input_bg
SKIN.Colours.Properties.Line_Selected		= col_selected
SKIN.Colours.Properties.Line_Hover			= col_hover
SKIN.Colours.Properties.Title				= col_text_light
SKIN.Colours.Properties.Column_Normal		= col_cat_hdr
SKIN.Colours.Properties.Column_Selected		= col_selected
SKIN.Colours.Properties.Column_Hover		= col_hover
SKIN.Colours.Properties.Border				= col_border
SKIN.Colours.Properties.Label_Normal		= col_text_light
SKIN.Colours.Properties.Label_Selected		= Color(255, 255, 255, 255)
SKIN.Colours.Properties.Label_Hover			= Color(255, 255, 255, 255)

SKIN.Colours.Category = {}
SKIN.Colours.Category.Header				= col_text_light
SKIN.Colours.Category.Header_Closed			= col_text_muted
SKIN.Colours.Category.Line = {}
SKIN.Colours.Category.Line.Text				= col_text_light
SKIN.Colours.Category.Line.Text_Hover		= Color(255, 255, 255, 255)
SKIN.Colours.Category.Line.Text_Selected	= Color(255, 255, 255, 255)
SKIN.Colours.Category.Line.Button			= col_cat_bg
SKIN.Colours.Category.Line.Button_Hover		= col_hover
SKIN.Colours.Category.Line.Button_Selected	= col_selected
SKIN.Colours.Category.LineAlt = {}
SKIN.Colours.Category.LineAlt.Text				= col_text_light
SKIN.Colours.Category.LineAlt.Text_Hover		= Color(255, 255, 255, 255)
SKIN.Colours.Category.LineAlt.Text_Selected		= Color(255, 255, 255, 255)
SKIN.Colours.Category.LineAlt.Button			= col_row_alt
SKIN.Colours.Category.LineAlt.Button_Hover		= col_hover
SKIN.Colours.Category.LineAlt.Button_Selected	= col_selected

SKIN.Colours.TooltipText	= col_text_light

-- 输入框统一深色底板与亮白文字（覆盖 Default 皮肤的白底）
function SKIN:PaintTextEntry(panel, w, h)
	if panel.GetPaintBackground and panel:GetPaintBackground() then
		draw.RoundedBox(2, 0, 0, w, h, panel:GetDisabled() and Color(32, 36, 42, 200) or col_input_bg)
		surface.SetDrawColor(panel:HasFocus() and col_input_focus or col_border)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local txt = panel:GetText()
	if (not txt or txt == "") and panel.GetPlaceholderText and panel:GetPlaceholderText() then
		local ph = panel:GetPlaceholderText()
		local phCol = (panel.GetPlaceholderColor and panel:GetPlaceholderColor()) or col_text_muted
		draw.SimpleText(ph, panel:GetFont(), 4, h * 0.5, phCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	else
		panel:DrawTextEntryText(
			panel:GetTextColor() or col_text_light,
			panel.GetHighlightColor and panel:GetHighlightColor() or col_selected,
			panel.GetCursorColor and panel:GetCursorColor() or col_text_light
		)
	end
end

function SKIN:PaintCheckBox(panel, w, h)
	draw.RoundedBox(2, 0, 0, w, h, col_input_bg)
	surface.SetDrawColor(panel.Hovered and col_input_focus or col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
	if panel:GetChecked() then
		draw.RoundedBox(2, 3, 3, w - 6, h - 6, col_input_focus)
	end
end

function SKIN:PaintListView(panel, w, h)
	surface.SetDrawColor(col_input_bg)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintListViewLine(panel, w, h)
	if panel:IsLineSelected() then
		surface.SetDrawColor(col_selected)
	elseif panel.Hovered then
		surface.SetDrawColor(col_hover)
	elseif panel.m_bAlt then
		surface.SetDrawColor(col_row_alt)
	else
		surface.SetDrawColor(col_input_bg)
	end
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintTree(panel, w, h)
	surface.SetDrawColor(col_input_bg)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintTreeNodeButton(panel, w, h)
	local rx = 38
	local rw = math.max(0, w - rx)
	if panel.m_bSelected then
		surface.SetDrawColor(col_selected)
		surface.DrawRect(rx, 0, rw, h)
	elseif panel.Hovered then
		surface.SetDrawColor(col_hover)
		surface.DrawRect(rx, 0, rw, h)
	end
end

function SKIN:PaintCollapsibleCategory(panel, w, h)
	draw.RoundedBox(3, 0, 0, w, h, col_cat_bg)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintCategoryHeader(panel, w, h)
	surface.SetDrawColor(panel.Hovered and col_cat_hdr_hover or col_cat_hdr)
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintCategoryList(panel, w, h)
	surface.SetDrawColor(col_panel_bg)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintVScrollBar(panel, w, h)
	surface.SetDrawColor(col_input_bg)
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintScrollBarGrip(panel, w, h)
	local col = panel.Depressed and col_input_focus or (panel.Hovered and col_hover or col_border)
	draw.RoundedBox(2, 2, 0, w - 4, h, col)
end

local function draw_tri(x, y, size, dir, color)
	draw.NoTexture()
	surface.SetDrawColor(color)
	if dir == "up" then
		surface.DrawPoly({
			{ x = x, y = y - size },
			{ x = x + size, y = y + size * 0.6 },
			{ x = x - size, y = y + size * 0.6 }
		})
	else
		surface.DrawPoly({
			{ x = x - size, y = y - size * 0.6 },
			{ x = x + size, y = y - size * 0.6 },
			{ x = x, y = y + size }
		})
	end
end

function SKIN:PaintButtonUp(panel, w, h)
	surface.SetDrawColor(panel.Hovered and col_hover or col_cat_hdr)
	surface.DrawRect(0, 0, w, h)
	draw_tri(w * 0.5, h * 0.5, 3, "up", col_text_light)
end

function SKIN:PaintButtonDown(panel, w, h)
	surface.SetDrawColor(panel.Hovered and col_hover or col_cat_hdr)
	surface.DrawRect(0, 0, w, h)
	draw_tri(w * 0.5, h * 0.5, 3, "down", col_text_light)
end

function SKIN:PaintNumberUp(panel, w, h)
	surface.SetDrawColor(panel.Hovered and col_hover or col_cat_hdr)
	surface.DrawRect(0, 0, w, h)
	draw_tri(w * 0.5, h * 0.5, 2.5, "up", col_text_light)
end

function SKIN:PaintNumberDown(panel, w, h)
	surface.SetDrawColor(panel.Hovered and col_hover or col_cat_hdr)
	surface.DrawRect(0, 0, w, h)
	draw_tri(w * 0.5, h * 0.5, 2.5, "down", col_text_light)
end

function SKIN:PaintTooltip(panel, w, h)
	draw.RoundedBox(3, 0, 0, w, h, Color(24, 28, 34, 248))
	surface.SetDrawColor(col_border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

function SKIN:PaintSliderKnob(panel, w, h)
	local col = panel.Depressed and col_input_focus or (panel.Hovered and col_text_light or Color(190, 200, 214, 255))
	draw.RoundedBox(4, 1, 1, w - 2, h - 2, col)
end

function SKIN:PaintSelection(panel, w, h)
	surface.SetDrawColor(56, 104, 162, 120)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(col_input_focus)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

local texZoom = Material("vgui/zoom")

-- 移植自钉锤武器(xdebarricade)的按钮界面：
-- 悬停/选中平滑提亮、点击扫光动画、zoom 纹理、选中时绿色内框
function SKIN:PaintButton(panel, w, h)
	if not panel.m_bBackground then return end

	if panel:GetDisabled() then
		surface.SetDrawColor(Color(5, 5, 5, 90))
		surface.DrawRect(0, 0, w, h)
		return
	end

	panel.N_Lerp = panel.N_Lerp or 0
	panel.N_Clicked = panel.N_Clicked or 0

	local sel = panel:GetToggle() or panel:IsSelected() or panel.Depressed
	panel.N_Lerp = Lerp(math.min(1, FrameTime() * 20), panel.N_Lerp, (panel.Hovered or sel) and 1 or 0)
	local ler = panel.N_Lerp

	-- 按下瞬间记录点击时间，用于扫光动画
	if panel.Depressed and not panel.N_Depressed then
		panel.N_Clicked = SysTime() + 0.2
	end
	panel.N_Depressed = panel.Depressed

	-- 背景：暗绿底，悬停/选中提亮
	surface.SetDrawColor(Color(55 + (sel and 0 or ler * 100), 55 + ler * 155, 55, 55))
	surface.DrawRect(0, 0, w, h)

	-- 点击扫光：从中心向两侧展开
	if panel.N_Clicked > SysTime() then
		local cli = math.Clamp((panel.N_Clicked - SysTime()) / 0.2, 0, 1)
		surface.SetDrawColor(Color(255 - (sel and ler * 255 or 0), 255, 255 - ler * 255, cli * 255))
		surface.DrawRect(w / 2, 0, w / 2 * (1 - cli) + 1, h)
		surface.DrawRect(w / 2 - w / 2 * (1 - cli) + 1, 0, w / 2 * (1 - cli), h)
	end
	
	-- zoom 纹理叠加（旋转 0/180）
	surface.SetDrawColor(255, 255, 255, 55 + ler * 55)
	surface.SetMaterial(texZoom)
	surface.DrawTexturedRectRotated(w / 2, h / 2, w, h, 0)
	surface.DrawTexturedRectRotated(w / 2, h / 2, w, h, 180)
	
	-- 边框：内框（仅选中时显示绿色，随 ler 淡入）
	if sel then
		surface.SetDrawColor(0, 255, 0, ler * 255)
		surface.DrawOutlinedRect(0, 0, w, h, 2)
	end
end

function SKIN:PaintComboDownArrowClassSel(panel, w, h)
	local y = math.sin(UnPredictedCurTime() * 3) * 5 * (w/15) - 1

	if panel.ComboBox:GetDisabled() then
		return self.tex.Input.ComboBox.Button.Disabled(0, 0, w, h)
	end

	if panel.ComboBox.Depressed or panel.ComboBox:IsMenuOpen() then
		return self.tex.Input.Slider.H.Down(0, y, w, h)
	end

	if panel.ComboBox.Hovered then
		return self.tex.Input.Slider.H.Hover(0, y, w, h)
	end

	self.tex.Input.Slider.H.Normal(0, y, w, h)
end

-- ============================================================================
-- ComboBox样式 - 深色背景 + 亮白文字
-- ============================================================================
function SKIN:PaintComboBox(panel, w, h)
	local bgColor = col_input_bg
	local textColor = col_text_light
	local borderColor = col_border
	if panel:GetDisabled() then
		bgColor = Color(32, 36, 42, 180)
		textColor = col_text_dim
	elseif panel.Hovered or panel:IsMenuOpen() then
		bgColor = col_hover
		borderColor = col_input_focus
		textColor = Color(255, 255, 255, 255)
	end

	draw.RoundedBox(3, 0, 0, w, h, bgColor)
	surface.SetDrawColor(borderColor)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
	panel:SetTextColor(textColor)
end


function SKIN:PaintComboBoxDownArrow(panel, w, h)
	-- 定义三角形的大小和颜色
	local size = 4 -- 三角形边长的一半
	local color = Color(200, 200, 200, 255)

	-- 鼠标悬停或下拉菜单打开时,箭头更亮
	if (panel.ComboBox.Hovered or panel.ComboBox:IsMenuOpen()) then
		color = Color(255, 255, 255, 255)
	end

	-- 计算三角形的三个顶点坐标,使其居中
	local x, y = w / 2, h / 2
	local vertices = {
		{ x = x - size, y = y - size / 2 },
		{ x = x + size, y = y - size / 2 },
		{ x = x,        y = y + size / 2 }
	}

	-- 绘制向下的三角形箭头
	draw.NoTexture()
	surface.SetDrawColor(color)
	surface.DrawPoly(vertices)
end

function SKIN:PaintComboBoxMenu(panel, w, h)
    -- 绘制透明黑色背景
    draw.RoundedBox(4, 0, 0, w, h, Color(30, 30, 35, 220))
    
    -- 绘制边框
    surface.SetDrawColor(100, 100, 100, 255)
    surface.DrawOutlinedRect(0, 0, w, h)
end

function SKIN:PaintMenu(panel, w, h)
    -- 绘制透明黑色背景
    draw.RoundedBox(4, 0, 0, w, h, Color(30, 30, 35, 220))
    
    -- 绘制边框
    surface.SetDrawColor(100, 100, 100, 255)
    surface.DrawOutlinedRect(0, 0, w, h)
end

derma.DefineSkin("zombiesurvival", "The default Derma skin for Zombie Survival", SKIN, "Default")
