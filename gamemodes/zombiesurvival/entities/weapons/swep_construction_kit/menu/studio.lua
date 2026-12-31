--[[
    SCK 工作台

    游戏内位置：管理员装备 SWEP Construction Kit 后打开；导入武器、编辑挂件与 TPIK
    文件位置：
        本文件    entities/weapons/swep_construction_kit/menu/studio.lua  停靠布局、视口、导入与 TPIK 面板
        关联      gamemode/sck/sh_sck_studio.lua                          解析、合并、预设文本
                  entities/weapons/swep_construction_kit/client.lua       OpenMenu 默认进入本工作台
                  gamemode/sck/cl_util.lua                                保存时带上 TPIK 姿态
    常改：
        主题            ZSSCKStudioUI.Theme            颜色、间距、字号
        快捷键          PANEL:OnKeyCodePressed
    区域：
        1 主题与控件   2 数据应用   3 视口
        4 层级与检查器 5 导入浏览器 6 TPIK 面板
        7 窗口与快捷键
]]

ZSSCKStudioUI = ZSSCKStudioUI or {}

-- 中性灰编辑器主题。强调色只有一处，圆角保持很小。
ZSSCKStudioUI.Theme = {
	bg = Color(24, 25, 28, 255),
	panel = Color(32, 34, 38, 255),
	panelAlt = Color(38, 40, 45, 255),
	header = Color(28, 30, 34, 255),
	line = Color(52, 55, 62, 255),
	text = Color(220, 222, 226, 255),
	muted = Color(148, 152, 160, 255),
	accent = Color(76, 141, 196, 255),
	accentDim = Color(76, 141, 196, 48),
	hover = Color(46, 49, 55, 255),
	pressed = Color(40, 43, 48, 255),
	selected = Color(42, 58, 74, 255),
	disabled = Color(110, 114, 120, 255),
	field = Color(22, 23, 26, 255),
	danger = Color(176, 92, 84, 255),
	left = 268,
	right = 336,
	bottom = 196,
	top = 40,
	status = 22,
	pad = 8,
	row = 24,
	radius = 2,
	anim = 0.12,
}

local Theme = ZSSCKStudioUI.Theme
local COL_BG = Theme.bg
local COL_PANEL = Theme.panel
local COL_LINE = Theme.line
local COL_TEXT = Theme.text
local COL_MUTED = Theme.muted
local COL_ACCENT = Theme.accent

local FONT_TITLE = "ZSSCKStudioTitle"
local FONT_BODY = "ZSSCKStudioBody"
local FONT_SMALL = "ZSSCKStudioSmall"
local FONT_HEAD = "ZSSCKStudioHead"

local function ensure_fonts()
	local family = (ZSFont and ZSFont.Family and ZSFont.Family.HARMONY) or "HarmonyOS Sans SC"
	local function mk(name, size, weight)
		surface.CreateFont(name, {
			font = family,
			size = size,
			weight = weight,
			extended = true,
			antialias = true,
		})
	end
	mk(FONT_TITLE, 15, 600)
	mk(FONT_HEAD, 13, 600)
	mk(FONT_BODY, 14, 500)
	mk(FONT_SMALL, 12, 400)
end

local function T(key, fallback)
	if translate and translate.Get then
		local text = translate.Get(key)
		if text and text ~= key then
			return text
		end
	end
	return fallback or key
end

local function lerp_color(a, b, t)
	return Color(
		Lerp(t, a.r, b.r),
		Lerp(t, a.g, b.g),
		Lerp(t, a.b, b.b),
		Lerp(t, a.a or 255, b.a or 255)
	)
end

local function paint_panel(_, w, h)
	surface.SetDrawColor(Theme.panel)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(Theme.line)
	surface.DrawLine(0, 0, 0, h)
	surface.DrawLine(w - 1, 0, w - 1, h)
end

local function header(parent, text)
	local bar = vgui.Create("DPanel", parent)
	bar:Dock(TOP)
	bar:SetTall(28)
	bar.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.header)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(Theme.line)
		surface.DrawLine(0, h - 1, w, h - 1)
		draw.SimpleText(text, FONT_HEAD, Theme.pad, h * 0.5, Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	return bar
end

local function style_label(lab, font, color)
	lab:SetFont(font or FONT_BODY)
	lab:SetTextColor(color or Theme.text)
end

local function style_entry(entry)
	entry:SetFont(FONT_BODY)
	entry:SetTextColor(Theme.text)
	entry:SetCursorColor(Theme.text)
	entry:SetHighlightColor(Theme.accent)
	entry:SetDrawLanguageID(false)
	entry.Paint = function(self, w, h)
		surface.SetDrawColor(Theme.field)
		surface.DrawRect(0, 0, w, h)
		local focus = self:HasFocus()
		surface.SetDrawColor(focus and Theme.accent or Theme.line)
		surface.DrawOutlinedRect(0, 0, w, h)
		self:DrawTextEntryText(Theme.text, Theme.accent, Theme.text)
	end
end

local function style_scroll(panel)
	local bar = panel.GetVBar and panel:GetVBar()
	if not IsValid(bar) then
		return
	end
	bar:SetWide(8)
	bar.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.header)
		surface.DrawRect(0, 0, w, h)
	end
	bar.btnUp.Paint = function() end
	bar.btnDown.Paint = function() end
	bar.btnGrip.Paint = function(self, w, h)
		surface.SetDrawColor(self:IsHovered() and Theme.muted or Theme.line)
		surface.DrawRect(2, 0, w - 4, h)
	end
end

local function button(parent, text, click)
	local btn = vgui.Create("DButton", parent)
	btn:SetText("")
	btn:SetFont(FONT_BODY)
	btn.Label = text
	btn.HoverFrac = 0
	btn.Paint = function(self, w, h)
		local disabled = not self:IsEnabled()
		local base = Theme.panelAlt
		if self.Active then
			base = Theme.selected
		end
		local col = lerp_color(base, Theme.hover, self.HoverFrac or 0)
		if self:IsDown() and not disabled then
			col = Theme.pressed
		end
		surface.SetDrawColor(col)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(self.Active and Theme.accent or Theme.line)
		surface.DrawOutlinedRect(0, 0, w, h)
		if self.Icon then
			surface.SetMaterial(self.Icon)
			surface.SetDrawColor(255, 255, 255, disabled and 90 or 230)
			surface.DrawTexturedRect(6, math.floor((h - 16) * 0.5), 16, 16)
		end
		local tx = self.Icon and 26 or w * 0.5
		local align = self.Icon and TEXT_ALIGN_LEFT or TEXT_ALIGN_CENTER
		draw.SimpleText(self.Label or "", FONT_SMALL, tx, h * 0.5, disabled and Theme.disabled or Theme.text, align, TEXT_ALIGN_CENTER)
	end
	btn.Think = function(self)
		local target = (self:IsHovered() and self:IsEnabled()) and 1 or 0
		local cur = self.HoverFrac or 0
		if math.abs(cur - target) < 0.01 then
			self.HoverFrac = target
			return
		end
		self.HoverFrac = Lerp(math.min(1, FrameTime() / Theme.anim), cur, target)
	end
	btn.DoClick = click
	return btn
end

local function set_icon(btn, path)
	btn.Icon = Material(path)
end

local function style_combo(box)
	box:SetFont(FONT_BODY)
	box:SetTextColor(Theme.text)
	box.Paint = function(self, w, h)
		surface.SetDrawColor(Theme.field)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(self:IsHovered() and Theme.accent or Theme.line)
		surface.DrawOutlinedRect(0, 0, w, h)
	end
end

local function style_sheet(sheet)
	sheet.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.panel)
		surface.DrawRect(0, 0, w, h)
	end
	sheet.OnActiveTabChanged = function(_, _, new)
		if IsValid(new) and IsValid(new.Tab) then
			new.Tab:SetFont(FONT_HEAD)
		end
	end
	for _, item in pairs(sheet.Items or {}) do
		if IsValid(item.Tab) then
			item.Tab:SetFont(FONT_HEAD)
			item.Tab:SetTextColor(Theme.text)
			item.Tab.Paint = function(self, w, h)
				local active = sheet:GetActiveTab() == self
				surface.SetDrawColor(active and Theme.panelAlt or Theme.header)
				surface.DrawRect(0, 0, w, h)
				if active then
					surface.SetDrawColor(Theme.accent)
					surface.DrawRect(0, h - 2, w, 2)
				end
			end
		end
	end
end

local function style_list_line(line, selected)
	line.Paint = function(self, w, h)
		local on = selected and selected() or self:IsSelected()
		if on then
			surface.SetDrawColor(Theme.selected)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(Theme.accent)
			surface.DrawRect(0, 0, 2, h)
		elseif self:IsHovered() then
			surface.SetDrawColor(Theme.hover)
			surface.DrawRect(0, 0, w, h)
		end
	end
	for _, col in pairs(line.Columns or {}) do
		if col.SetFont then
			col:SetFont(FONT_BODY)
		end
		if col.SetTextColor then
			col:SetTextColor(Theme.text)
		end
	end
end

local function style_tree_node(node, is_selected)
	if not IsValid(node) then
		return
	end
	node.Paint = function(self, w, h)
		if is_selected(self) then
			surface.SetDrawColor(Theme.selected)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(Theme.accent)
			surface.DrawRect(0, 0, 2, h)
		elseif self:IsHovered() then
			surface.SetDrawColor(Theme.hover)
			surface.DrawRect(0, 0, w, h)
		end
	end
	if node.Label then
		node.Label:SetFont(FONT_BODY)
		node.Label:SetTextColor(Theme.text)
	end
	for _, child in pairs(node:GetChildNodes() or {}) do
		style_tree_node(child, is_selected)
	end
end

local function style_dialog(pnl)
	if not IsValid(pnl) then
		return
	end
	pnl.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.panel)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(Theme.line)
		surface.DrawOutlinedRect(0, 0, w, h)
		surface.SetDrawColor(Theme.header)
		surface.DrawRect(0, 0, w, 28)
	end
end

-- ============================================================================
-- 2 数据应用
-- ============================================================================

local function snapshot(wep)
	return {
		v_models = ZSSCKStudio.Copy(wep.v_models or {}),
		w_models = ZSSCKStudio.Copy(wep.w_models or {}),
		v_bonemods = ZSSCKStudio.Copy(wep.v_bonemods or {}),
		pose = ZSSCKStudio.Copy(wep.ZSTPIKPose or ZSSCKStudio.DefaultPose()),
		ViewModel = wep.ViewModel,
		CurWorldModel = wep.CurWorldModel,
		HoldType = wep.HoldType,
	}
end

local function clear_model_ents(tbl)
	for _, elem in pairs(tbl or {}) do
		if IsValid(elem.modelEnt) then
			elem.modelEnt:Remove()
			elem.modelEnt = nil
		end
	end
end

local function apply_snapshot(wep, snap)
	clear_model_ents(wep.v_models)
	clear_model_ents(wep.w_models)
	wep.v_models = ZSSCKStudio.NormalizeElements(snap.v_models)
	wep.w_models = ZSSCKStudio.NormalizeElements(snap.w_models)
	wep.v_bonemods = ZSSCKStudio.Copy(snap.v_bonemods or {})
	wep.ZSTPIKPose = ZSSCKStudio.NormalizePose(snap.pose)
	wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(wep.ZSTPIKPose)
	if snap.ViewModel then
		wep.ViewModel = snap.ViewModel
	end
	if snap.CurWorldModel then
		wep.CurWorldModel = snap.CurWorldModel
	end
	if snap.HoldType then
		wep.HoldType = snap.HoldType
	end
end

local function read_lua(path)
	return file.Read(path, "LUA")
end

local function scan_weapons()
	local rows = {}
	local seen = {}

	local function add(class, path, kind)
		if not class or seen[class] then
			return
		end
		seen[class] = true
		rows[#rows + 1] = { class = class, path = path or class, kind = kind or "zs" }
	end

	local files = file.Find("weapons/weapon_zs_*.lua", "LUA") or {}
	for _, name in ipairs(files) do
		add(ZSSCKStudio.ClassFromFileName(name), "weapons/" .. name, "zs")
	end

	local _, dirs = file.Find("weapons/*", "LUA")
	for _, dir in ipairs(dirs or {}) do
		if string.StartWith(dir, "weapon_zs_") then
			add(dir, "weapons/" .. dir .. "/", "zs")
		end
	end

	if weapons and weapons.GetList then
		for _, wep in ipairs(weapons.GetList()) do
			local class = wep.ClassName or wep.Class
			if class and not seen[class] then
				add(class, class, string.StartWith(class, "weapon_zs_") and "zs" or "other")
			end
		end
	end

	table.sort(rows, function(a, b)
		return a.class < b.class
	end)
	return rows
end

local function import_class(class)
	local stored = weapons and weapons.GetStored and weapons.GetStored(class)
	if stored and (stored.VElements or stored.WElements or stored.WElementsFromView or stored.ViewModel) then
		local data = ZSSCKStudio.ImportFromStored(class, stored)
		if data and data.supported then
			data.source = "stored"
			return data
		end
	end

	local data = ZSSCKStudio.ImportFromSources(class, read_lua)
	data.source = "file"
	return data
end

local function apply_import(wep, data, mode)
	local current = {
		v_models = wep.v_models,
		w_models = wep.w_models,
		v_bonemods = wep.v_bonemods,
		ViewModel = wep.ViewModel,
		CurWorldModel = wep.CurWorldModel,
		HoldType = wep.HoldType,
		ViewModelFOV = wep.ViewModelFOV,
		ViewModelFlip = wep.ViewModelFlip,
		UseHands = wep.UseHands,
		ShowViewModel = wep.ShowViewModel,
		ShowWorldModel = wep.ShowWorldModel,
		IronSightsPos = wep.IronSightsPos,
		IronSightsAng = wep.IronSightsAng,
		WorldModelOffset = wep.WorldModelOffset,
		ZSTPIKPose = wep.ZSTPIKPose,
	}
	local preset = ZSSCKStudio.BuildPreset(data, current, mode)
	clear_model_ents(wep.v_models)
	clear_model_ents(wep.w_models)
	wep.v_models = preset.v_models
	wep.w_models = preset.w_models
	wep.v_bonemods = preset.v_bonemods
	wep.ViewModel = preset.ViewModel or wep.ViewModel
	wep.CurWorldModel = preset.CurWorldModel or wep.CurWorldModel
	wep.HoldType = preset.HoldType or wep.HoldType
	wep.ViewModelFOV = preset.ViewModelFOV or wep.ViewModelFOV
	wep.ViewModelFlip = preset.ViewModelFlip
	wep.UseHands = preset.UseHands
	wep.ShowViewModel = preset.ShowViewModel
	wep.ShowWorldModel = preset.ShowWorldModel
	wep.IronSightsPos = preset.IronSightsPos
	wep.IronSightsAng = preset.IronSightsAng
	wep.ZSTPIKPose = preset.ZSTPIKPose
	wep.WorldModelOffset = preset.WorldModelOffset or ZSSCKStudio.PoseToWorldModelOffset(preset.ZSTPIKPose)
	wep.TPIKParentToSpine4 = preset.ZSTPIKPose and preset.ZSTPIKPose.parentSpine or wep.TPIKParentToSpine4

	if preset.ViewModel then
		RunConsoleCommand("swepck_viewmodel", string.gsub(preset.ViewModel, "%.mdl", ""))
	end
	if preset.CurWorldModel then
		RunConsoleCommand("swepck_worldmodel", string.gsub(preset.CurWorldModel, "%.mdl", ""))
	end
	if preset.HoldType then
		RunConsoleCommand("swepck_setholdtype", preset.HoldType)
	end
	if preset.ViewModelFOV then
		RunConsoleCommand("swepck_viewmodelfov", tostring(preset.ViewModelFOV))
	end
end

-- ============================================================================
-- 3 视口
-- ============================================================================

local VIEW = {}

function VIEW:Init()
	self:SetModel("models/player/kleiner.mdl")
	self.Yaw = 35
	self.Pitch = 12
	self.Dist = 78
	self.Pan = Vector(0, 0, 36)
	self.Mode = "tpik"
	self.ShowBones = false
	self.Gizmo = "move"
	self.Snap = 0
	self:SetFOV(42)
	self:SetAnimated(true)
end

function VIEW:LayoutEntity(ent)
	if self.Mode == "vm" then
		ent:SetAngles(Angle(0, 90, 0))
	else
		ent:SetAngles(Angle(0, self.Yaw, 0))
	end
	self:RunAnimation()
	local look = self.Pan
	local radp = math.rad(self.Pitch)
	local rady = math.rad(self.Yaw + 90)
	local campos = look + Vector(math.cos(rady) * math.cos(radp), math.sin(rady) * math.cos(radp), math.sin(radp)) * self.Dist
	self:SetLookAt(look)
	self:SetCamPos(campos)
end

function VIEW:OnMousePressed(code)
	self.Drag = code
	self.LastX, self.LastY = gui.MousePos()
	self:MouseCapture(true)
end

function VIEW:OnMouseReleased()
	self.Drag = nil
	self:MouseCapture(false)
end

function VIEW:OnCursorMoved(x, y)
	if not self.Drag then
		return
	end
	local mx, my = gui.MousePos()
	local dx, dy = mx - (self.LastX or mx), my - (self.LastY or my)
	self.LastX, self.LastY = mx, my
	if self.Drag == MOUSE_RIGHT or input.IsShiftDown() then
		self.Pan = self.Pan + Vector(0, -dx * 0.04, dy * 0.04)
	elseif self.Gizmo ~= "none" and self.Drag == MOUSE_LEFT and self.Selected then
		self:NudgeSelected(dx, dy)
	else
		self.Yaw = self.Yaw + dx * 0.4
		self.Pitch = math.Clamp(self.Pitch + dy * 0.3, -80, 80)
	end
end

function VIEW:OnMouseWheeled(delta)
	self.Dist = math.Clamp(self.Dist - delta * 6, 18, 220)
end

function VIEW:NudgeSelected(dx, dy)
	local wep = self.Weapon
	if not IsValid(wep) or not self.Selected then
		return
	end
	local realm = self.Realm or "v"
	local tbl = realm == "w" and wep.w_models or wep.v_models
	local elem = tbl and tbl[self.Selected]
	if not elem then
		return
	end
	local step = self.Snap > 0 and self.Snap or 0.05
	if self.Gizmo == "rotate" then
		elem.angle = elem.angle or Angle(0, 0, 0)
		elem.angle.y = elem.angle.y + dx * step * 4
		elem.angle.p = elem.angle.p + dy * step * 4
	elseif self.Gizmo == "scale" then
		elem.size = elem.size or Vector(1, 1, 1)
		local s = 1 + (-dy) * step * 0.2
		elem.size = elem.size * s
	else
		elem.pos = elem.pos or Vector(0, 0, 0)
		elem.pos.x = elem.pos.x + dx * step
		elem.pos.z = elem.pos.z - dy * step
	end
	if self.OnEdited then
		self.OnEdited()
	end
end

function VIEW:DrawWorldElements()
	local wep = self.Weapon
	local ent = self.Entity
	if not IsValid(wep) or not IsValid(ent) or self.Mode == "vm" then
		return
	end
	for _, elem in pairs(wep.w_models or {}) do
		if elem.type == "Model" and elem.model and elem.model ~= "" then
			if not IsValid(elem._studioEnt) or elem._studioModel ~= elem.model then
				if IsValid(elem._studioEnt) then
					elem._studioEnt:Remove()
				end
				elem._studioEnt = ClientsideModel(elem.model, RENDERGROUP_OPAQUE)
				elem._studioModel = elem.model
				if IsValid(elem._studioEnt) then
					elem._studioEnt:SetNoDraw(true)
				end
			end
			local mdl = elem._studioEnt
			if IsValid(mdl) then
				local bone = ent:LookupBone(elem.bone or "ValveBiped.Bip01_R_Hand")
				local matrix = bone and ent:GetBoneMatrix(bone)
				if matrix then
					local pos, ang = LocalToWorld(elem.pos or vector_origin, elem.angle or angle_zero, matrix:GetTranslation(), matrix:GetAngles())
					mdl:SetPos(pos)
					mdl:SetAngles(ang)
					local size = elem.size or Vector(1, 1, 1)
					local mat = Matrix()
					mat:Scale(size)
					mdl:EnableMatrix("RenderMultiply", mat)
					if elem.material and elem.material ~= "" then
						mdl:SetMaterial(elem.material)
					end
					mdl:DrawModel()
				end
			end
		end
	end
end

function VIEW:PostDrawModel(ent)
	self:DrawWorldElements()
	if not self.ShowBones or not IsValid(ent) then
		return
	end
	ent:SetupBones()
	for i = 0, ent:GetBoneCount() - 1 do
		local parent = ent:GetBoneParent(i)
		local m1 = ent:GetBoneMatrix(i)
		local m0 = parent and parent >= 0 and ent:GetBoneMatrix(parent)
		if m1 and m0 then
			render.DrawLine(m0:GetTranslation(), m1:GetTranslation(), COL_ACCENT, true)
		end
	end
end

function VIEW:Paint(w, h)
	surface.SetDrawColor(Theme.bg)
	surface.DrawRect(0, 0, w, h)
	-- 地面网格，方便判断比例
	surface.SetDrawColor(Theme.line)
	for i = 0, 16 do
		local x = i * (w / 16)
		surface.DrawLine(x, h * 0.62, w * 0.5 + (x - w * 0.5) * 0.15, h)
	end
	DModelPanel.Paint(self, w, h)
	surface.SetDrawColor(self.Selected and Theme.accent or Theme.line)
	surface.DrawOutlinedRect(0, 0, w, h)
	draw.SimpleText(self.ModeLabel or "", FONT_SMALL, Theme.pad, Theme.pad, Theme.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	if self.Selected then
		draw.SimpleText(self.Selected, FONT_BODY, Theme.pad, h - Theme.pad, Theme.accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
	end
end

function VIEW:OnRemove()
	local wep = self.Weapon
	if not IsValid(wep) then
		return
	end
	for _, elem in pairs(wep.w_models or {}) do
		if IsValid(elem._studioEnt) then
			elem._studioEnt:Remove()
			elem._studioEnt = nil
		end
	end
end

vgui.Register("ZSSCKStudioView", VIEW, "DModelPanel")

-- ============================================================================
-- 7 窗口与快捷键
-- ============================================================================

local frame

local function close_frame()
	if IsValid(frame) then
		frame:Remove()
	end
	frame = nil
end

function ZSSCKStudioUI.Close()
	close_frame()
end

function ZSSCKStudioUI.Open(wep, preset)
	if not IsValid(wep) then
		return
	end
	if preset then
		apply_snapshot(wep, {
			v_models = preset.v_models,
			w_models = preset.w_models,
			v_bonemods = preset.v_bonemods,
			pose = preset.ZSTPIKPose,
			ViewModel = preset.ViewModel,
			CurWorldModel = preset.CurWorldModel,
			HoldType = preset.HoldType,
		})
	end
	if not wep.ZSTPIKPose then
		wep.ZSTPIKPose = ZSSCKStudio.NormalizePose(nil, { WorldModelOffset = wep.WorldModelOffset, TPIKParentToSpine4 = wep.TPIKParentToSpine4 })
	end
	if not wep.v_models then
		wep.v_models = {}
	end
	if not wep.w_models then
		wep.w_models = {}
	end

	close_frame()
	ensure_fonts()

	local undo = ZSSCKStudio.NewUndo()
	local selected, realm = nil, "v"
	local status = T("sck_studio_ready", "就绪")

	frame = vgui.Create("DFrame")
	frame:SetSize(ScrW(), ScrH())
	frame:SetPos(0, 0)
	frame:SetTitle("")
	frame:ShowCloseButton(false)
	frame:SetDraggable(false)
	frame:MakePopup()
	frame:SetKeyboardInputEnabled(true)
	frame.Paint = function(_, w, h)
		surface.SetDrawColor(COL_BG)
		surface.DrawRect(0, 0, w, h)
	end

	local function note(text)
		status = text
		if IsValid(frame) and IsValid(frame.Status) then
			frame.Status:SetText(text)
		end
	end

	local function push_undo()
		ZSSCKStudio.PushUndo(undo, snapshot(wep))
	end

	local refresh_all

	-- 顶栏
	local top = vgui.Create("DPanel", frame)
	top:Dock(TOP)
	top:SetTall(Theme.top)
	top.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.header)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(Theme.line)
		surface.DrawLine(0, h - 1, w, h - 1)
	end

	local title = vgui.Create("DLabel", top)
	title:SetText(T("sck_studio_title", "SCK 工作台"))
	style_label(title, FONT_TITLE, Theme.text)
	title:Dock(LEFT)
	title:DockMargin(12, 10, 12, 0)
	title:SizeToContents()

	local function add_top(text, fn, tip, icon)
		local btn = button(top, text, fn)
		btn:Dock(LEFT)
		btn:DockMargin(4, 8, 0, 8)
		local chars = 0
		for _ in string.gmatch(text, "[%z\1-\127\194-\244][\128-\191]*") do
			chars = chars + 1
		end
		btn:SetWide(math.max(48, chars * 13 + (icon and 28 or 16)))
		if tip then
			btn:SetTooltip(tip)
		end
		if icon then
			set_icon(btn, icon)
		end
		return btn
	end

	-- 主体
	local body = vgui.Create("DPanel", frame)
	body:Dock(FILL)
	body.Paint = function() end

	local left = vgui.Create("DPanel", body)
	left:Dock(LEFT)
	left:SetWide(Theme.left)
	left.Paint = paint_panel

	local right = vgui.Create("DPanel", body)
	right:Dock(RIGHT)
	right:SetWide(Theme.right)
	right.Paint = paint_panel

	local bottom = vgui.Create("DPanel", frame)
	bottom:Dock(BOTTOM)
	bottom:SetTall(Theme.bottom)
	bottom.Paint = paint_panel

	local view = vgui.Create("ZSSCKStudioView", body)
	view:Dock(FILL)
	view.Weapon = wep
	view.OnEdited = function()
		if refresh_all then
			refresh_all(false)
		end
	end

	-- 左侧层级
	header(left, T("sck_studio_hierarchy", "层级"))
	local search = vgui.Create("DTextEntry", left)
	search:Dock(TOP)
	search:SetTall(Theme.row)
	search:DockMargin(Theme.pad, 6, Theme.pad, 6)
	search:SetPlaceholderText(T("sck_studio_search", "搜索元素"))
	style_entry(search)

	local empty_tree = vgui.Create("DLabel", left)
	empty_tree:Dock(TOP)
	empty_tree:SetTall(22)
	empty_tree:DockMargin(Theme.pad, 0, Theme.pad, 4)
	style_label(empty_tree, FONT_SMALL, Theme.muted)
	empty_tree:SetText(T("sck_studio_empty_tree", "还没有挂件。导入武器，或在经典面板里添加。"))
	empty_tree:SetVisible(false)

	local tree = vgui.Create("DTree", left)
	tree:Dock(FILL)
	tree:DockMargin(4, 0, 4, 4)
	tree.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.panel)
		surface.DrawRect(0, 0, w, h)
	end

	-- 右侧检查器
	local sheet = vgui.Create("DPropertySheet", right)
	sheet:Dock(FILL)
	sheet:DockMargin(4, 4, 4, 4)
	style_sheet(sheet)
	style_scroll(insp)
	style_scroll(tpik)

	local insp = vgui.Create("DScrollPanel", sheet)
	local tpik = vgui.Create("DScrollPanel", sheet)
	sheet:AddSheet(T("sck_studio_inspector", "检查器"), insp)
	sheet:AddSheet(T("sck_studio_tpik", "TPIK"), tpik)

	local insp_body = vgui.Create("DPanel", insp)
	insp_body:Dock(TOP)
	insp_body:SetTall(520)
	insp_body.Paint = function() end

	-- 底部资源 / 导入
	local asset_head = header(bottom, T("sck_studio_assets", "武器与资源"))
	local collapse = button(asset_head, T("sck_studio_collapse", "收起"), function() end)
	collapse:Dock(RIGHT)
	collapse:SetWide(56)
	collapse:DockMargin(0, 4, 8, 4)
	local bottom_open = true
	collapse.DoClick = function()
		bottom_open = not bottom_open
		collapse.Label = bottom_open and T("sck_studio_collapse", "收起") or T("sck_studio_expand", "展开")
	end
	bottom.Think = function(self)
		local target = bottom_open and Theme.bottom or 28
		local cur = self:GetTall()
		if math.abs(cur - target) < 0.5 then
			self:SetTall(target)
			return
		end
		self:SetTall(Lerp(math.min(1, FrameTime() / Theme.anim), cur, target))
	end

	local filter = vgui.Create("DTextEntry", bottom)
	filter:Dock(TOP)
	filter:SetTall(Theme.row)
	filter:DockMargin(Theme.pad, 6, Theme.pad, 6)
	filter:SetPlaceholderText(T("sck_studio_filter", "过滤 weapon_zs_m4"))
	style_entry(filter)

	local list = vgui.Create("DListView", bottom)
	list:Dock(FILL)
	list:DockMargin(Theme.pad, 0, Theme.pad, 6)
	list:AddColumn(T("sck_studio_col_file", "文件"))
	list:AddColumn(T("sck_studio_col_kind", "来源"))
	list:SetMultiSelect(false)
	list:SetDataHeight(22)
	list.Paint = function(_, w, h)
		surface.SetDrawColor(Theme.field)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(Theme.line)
		surface.DrawOutlinedRect(0, 0, w, h)
	end

	local empty_list = vgui.Create("DLabel", bottom)
	empty_list:Dock(BOTTOM)
	empty_list:SetTall(20)
	style_label(empty_list, FONT_SMALL, Theme.muted)
	empty_list:SetText(T("sck_studio_empty_list", "没有匹配的武器文件"))
	empty_list:SetVisible(false)

	local rows = scan_weapons()
	local function refill(query)
		list:Clear()
		query = string.lower(query or "")
		local shown = 0
		for _, row in ipairs(rows) do
			if query == "" or string.find(string.lower(row.class), query, 1, true) or string.find(string.lower(row.path), query, 1, true) then
				local line = list:AddLine(row.path, row.kind == "zs" and T("sck_studio_kind_zs", "本模式") or T("sck_studio_kind_other", "第三方"))
				line.Class = row.class
				style_list_line(line)
				shown = shown + 1
			end
		end
		empty_list:SetVisible(shown == 0)
	end
	refill("")
	filter.OnChange = function(self)
		refill(self:GetValue())
	end

	local import_mode = "replace"

	local function do_import(class)
		if not class then
			note(T("sck_studio_pick_weapon", "请先选择一个武器文件"))
			return
		end
		local data = import_class(class)
		if not data or not data.supported then
			note(T("sck_studio_unsupported", "无法导入：没有可用的模型或挂件数据"))
			return
		end
		push_undo()
		wep._importClass = class
		apply_import(wep, data, import_mode)
		local nv, nw = table.Count(wep.v_models), table.Count(wep.w_models)
		note(string.format(T("sck_studio_imported", "已导入 %s：视模 %d，世界模 %d"), class, nv, nw))
		if data.warnings and #data.warnings > 0 then
			note(status .. " · " .. T("sck_studio_import_warn", "部分字段不是字面量，已跳过"))
		end
		refresh_all(true)
	end

	list.OnRowSelected = function(_, _, line)
		list.SelectedClass = line.Class
	end
	list.DoDoubleClick = function(_, _, line)
		do_import(line.Class)
	end
	list.OnRowRightClick = function(_, _, line)
		local menu = DermaMenu()
		style_dialog(menu)
		menu:AddOption(T("sck_studio_replace", "替换导入"), function()
			import_mode = "replace"
			do_import(line.Class)
		end)
		menu:AddOption(T("sck_studio_merge", "合并导入"), function()
			import_mode = "merge"
			do_import(line.Class)
		end)
		menu:Open()
	end

	-- 检查器字段
	local fields = {}
	local function add_field(name, getter, setter)
		local row = vgui.Create("DPanel", insp_body)
		row:Dock(TOP)
		row:SetTall(Theme.row)
		row:DockMargin(Theme.pad, 4, Theme.pad, 0)
		row.Paint = function() end
		local lab = vgui.Create("DLabel", row)
		lab:SetText(name)
		style_label(lab, FONT_SMALL, Theme.muted)
		lab:Dock(LEFT)
		lab:SetWide(56)
		local entry = vgui.Create("DTextEntry", row)
		entry:Dock(FILL)
		style_entry(entry)
		entry.OnEnter = function(self)
			push_undo()
			setter(self:GetValue())
			refresh_all(false)
		end
		fields[#fields + 1] = { entry = entry, getter = getter }
	end

	local function selected_elem()
		local tbl = realm == "w" and wep.w_models or wep.v_models
		return tbl and selected and tbl[selected]
	end

	add_field("pos.x", function()
		local e = selected_elem()
		return e and e.pos and e.pos.x or 0
	end, function(v)
		local e = selected_elem()
		if e then e.pos.x = tonumber(v) or e.pos.x end
	end)
	add_field("pos.y", function()
		local e = selected_elem()
		return e and e.pos and e.pos.y or 0
	end, function(v)
		local e = selected_elem()
		if e then e.pos.y = tonumber(v) or e.pos.y end
	end)
	add_field("pos.z", function()
		local e = selected_elem()
		return e and e.pos and e.pos.z or 0
	end, function(v)
		local e = selected_elem()
		if e then e.pos.z = tonumber(v) or e.pos.z end
	end)
	add_field("ang.p", function()
		local e = selected_elem()
		return e and e.angle and e.angle.p or 0
	end, function(v)
		local e = selected_elem()
		if e then e.angle.p = tonumber(v) or e.angle.p end
	end)
	add_field("ang.y", function()
		local e = selected_elem()
		return e and e.angle and e.angle.y or 0
	end, function(v)
		local e = selected_elem()
		if e then e.angle.y = tonumber(v) or e.angle.y end
	end)
	add_field("ang.r", function()
		local e = selected_elem()
		return e and e.angle and e.angle.r or 0
	end, function(v)
		local e = selected_elem()
		if e then e.angle.r = tonumber(v) or e.angle.r end
	end)
	add_field("size", function()
		local e = selected_elem()
		return e and e.size and e.size.x or 1
	end, function(v)
		local e = selected_elem()
		local n = tonumber(v)
		if e and n then e.size = Vector(n, n, n) end
	end)

	local model_btn = button(insp_body, T("sck_studio_pick_model", "选择模型"), function()
		local e = selected_elem()
		if not e then
			return
		end
		wep:OpenModelBrowser(e.model, function(val)
			push_undo()
			e.model = val
			refresh_all(false)
		end)
	end)
	model_btn:Dock(TOP)
	model_btn:DockMargin(Theme.pad, 8, Theme.pad, 4)
	model_btn:SetTall(Theme.row)
	set_icon(model_btn, "icon16/brick.png")
	model_btn:SetTooltip(T("sck_studio_pick_model", "选择模型"))

	local mat_btn = button(insp_body, T("sck_studio_pick_material", "选择材质"), function()
		local e = selected_elem()
		if not e then
			return
		end
		wep:OpenMaterialBrowser(e.material, function(val)
			push_undo()
			e.material = val
			refresh_all(false)
		end)
	end)
	mat_btn:Dock(TOP)
	mat_btn:DockMargin(Theme.pad, 2, Theme.pad, 4)
	mat_btn:SetTall(Theme.row)
	set_icon(mat_btn, "icon16/picture.png")
	mat_btn:SetTooltip(T("sck_studio_pick_material", "选择材质"))

	-- TPIK 面板
	local pose_state = "idle"
	local bone_target = "ValveBiped.Bip01_Spine2"
	local tpik_fields = {}

	local function pose()
		wep.ZSTPIKPose = ZSSCKStudio.NormalizePose(wep.ZSTPIKPose)
		return wep.ZSTPIKPose
	end

	local function add_tpik_field(parent, name, getter, setter)
		local row = vgui.Create("DPanel", parent)
		row:Dock(TOP)
		row:SetTall(Theme.row)
		row:DockMargin(Theme.pad, 4, Theme.pad, 0)
		row.Paint = function() end
		local lab = vgui.Create("DLabel", row)
		lab:SetText(name)
		style_label(lab, FONT_SMALL, Theme.muted)
		lab:Dock(LEFT)
		lab:SetWide(72)
		local entry = vgui.Create("DTextEntry", row)
		entry:Dock(FILL)
		style_entry(entry)
		entry.OnEnter = function(self)
			push_undo()
			setter(tonumber(self:GetValue()) or 0)
			wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(pose())
			refresh_all(false)
		end
		tpik_fields[#tpik_fields + 1] = { entry = entry, getter = getter }
	end

	local state_box = vgui.Create("DComboBox", tpik)
	state_box:Dock(TOP)
	state_box:DockMargin(Theme.pad, 8, Theme.pad, 4)
	state_box:SetTall(Theme.row)
	style_combo(state_box)
	state_box:AddChoice(T("sck_studio_state_idle", "待机"), "idle")
	state_box:AddChoice(T("sck_studio_state_sight", "开镜"), "ironsights")
	state_box:AddChoice(T("sck_studio_state_reload", "换弹"), "reload")
	state_box:ChooseOptionID(1)
	state_box.OnSelect = function(_, _, _, data)
		pose_state = data or "idle"
		refresh_all(false)
	end

	local hold = vgui.Create("DComboBox", tpik)
	hold:Dock(TOP)
	hold:DockMargin(Theme.pad, 4, Theme.pad, 4)
	hold:SetTall(Theme.row)
	style_combo(hold)
	hold:SetValue(T("sck_studio_holdtype", "持枪姿势覆盖"))
	for _, ht in ipairs(wep.HoldTypes or { "ar2", "smg", "pistol", "shotgun", "rpg", "melee2" }) do
		hold:AddChoice(ht)
	end
	hold.OnSelect = function(_, _, value)
		push_undo()
		pose().holdtype = value
		wep.HoldType = value
		RunConsoleCommand("swepck_setholdtype", value)
	end

	for _, axis in ipairs({ "x", "y", "z" }) do
		add_tpik_field(tpik, "pos." .. axis, function()
			return pose().states[pose_state].pos[axis]
		end, function(v)
			pose().states[pose_state].pos[axis] = v
		end)
	end
	for _, axis in ipairs({ "p", "y", "r" }) do
		add_tpik_field(tpik, "ang." .. axis, function()
			return pose().states[pose_state].ang[axis]
		end, function(v)
			pose().states[pose_state].ang[axis] = v
		end)
	end
	add_tpik_field(tpik, "smooth", function()
		return pose().smoothing
	end, function(v)
		pose().smoothing = math.Clamp(v, 0, 0.95)
	end)
	add_tpik_field(tpik, "scale", function()
		return pose().scale
	end, function(v)
		pose().scale = v
	end)

	local bone_box = vgui.Create("DComboBox", tpik)
	bone_box:Dock(TOP)
	bone_box:DockMargin(Theme.pad, 8, Theme.pad, 4)
	bone_box:SetTall(Theme.row)
	style_combo(bone_box)
	for _, bone in ipairs({
		"ValveBiped.Bip01_Spine2",
		"ValveBiped.Bip01_Neck1",
		"ValveBiped.Bip01_Head1",
		"ValveBiped.Bip01_R_Hand",
		"ValveBiped.Bip01_L_Hand",
	}) do
		bone_box:AddChoice(bone)
	end
	bone_box:ChooseOptionID(1)
	bone_box.OnSelect = function(_, _, value)
		bone_target = value
		refresh_all(false)
	end

	local function bone_mod()
		local st = pose().states[pose_state]
		st.bones[bone_target] = st.bones[bone_target] or { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0) }
		return st.bones[bone_target]
	end
	add_tpik_field(tpik, "bone.p", function()
		return bone_mod().ang.p
	end, function(v)
		bone_mod().ang.p = v
	end)
	add_tpik_field(tpik, "bone.y", function()
		return bone_mod().ang.y
	end, function(v)
		bone_mod().ang.y = v
	end)

	local helper = vgui.Create("DCheckBoxLabel", tpik)
	helper:Dock(TOP)
	helper:DockMargin(Theme.pad, 8, Theme.pad, 4)
	helper:SetText(T("sck_studio_helpers", "修正腕部/尺骨辅助骨"))
	helper:SetFont(FONT_SMALL)
	helper:SetTextColor(Theme.text)
	helper:SetChecked(true)
	helper.OnChange = function(_, val)
		pose().fixHelpers = val and true or false
	end

	local function tpik_button(text, fn)
		local btn = button(tpik, text, fn)
		btn:Dock(TOP)
		btn:DockMargin(Theme.pad, 4, Theme.pad, 0)
		btn:SetTall(Theme.row)
	end

	tpik_button(T("sck_studio_copy", "复制姿态"), function()
		ZSSCKStudioUI.ClipPose = ZSSCKStudio.Copy(pose())
		note(T("sck_studio_copied", "已复制 TPIK 姿态"))
	end)
	tpik_button(T("sck_studio_paste", "粘贴姿态"), function()
		if not ZSSCKStudioUI.ClipPose then
			note(T("sck_studio_clip_empty", "剪贴板是空的"))
			return
		end
		push_undo()
		wep.ZSTPIKPose = ZSSCKStudio.NormalizePose(ZSSCKStudioUI.ClipPose)
		wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(wep.ZSTPIKPose)
		refresh_all(false)
	end)
	tpik_button(T("sck_studio_reset", "重置姿态"), function()
		push_undo()
		wep.ZSTPIKPose = ZSSCKStudio.DefaultPose()
		wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(wep.ZSTPIKPose)
		refresh_all(false)
	end)
	tpik_button(T("sck_studio_share", "复制分享串"), function()
		SetClipboardText(ZSSCKStudio.EncodePoseShare(pose()))
		note(T("sck_studio_shared", "分享串已复制"))
	end)
	tpik_button(T("sck_studio_import_share", "从剪贴板导入分享串"), function()
		-- 客户端不能直接读系统剪贴板全文，改为弹出输入框
		local dlg = Derma_StringRequest(T("sck_studio_import_share", "导入分享串"), T("sck_studio_share_hint", "粘贴 ZSTPIK1 分享串"), "", function(text)
			local decoded, err = ZSSCKStudio.DecodePoseShare(text)
			if not decoded then
				note(T("sck_studio_share_bad", "分享串无效") .. " " .. tostring(err))
				return
			end
			push_undo()
			wep.ZSTPIKPose = decoded
			wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(decoded)
			refresh_all(false)
		end)
		style_dialog(dlg)
	end)
	tpik_button(T("sck_studio_save_preset", "保存 TPIK 预设"), function()
		file.CreateDir("swep_construction_kit/tpik")
		file.Write("swep_construction_kit/tpik/" .. (wep._importClass or "pose") .. ".txt", ZSSCKStudio.EncodePoseShare(pose()))
		note(T("sck_studio_preset_saved", "TPIK 预设已保存"))
	end)
	tpik_button(T("sck_studio_export_lua", "导出 TPIK Lua"), function()
		SetClipboardText(ZSSCKStudio.ExportPoseLua(pose()))
		note(T("sck_studio_exported", "Lua 已复制到剪贴板"))
	end)

	refresh_all = function(rebuild_tree)
		view.Selected = selected
		view.Realm = realm
		view.ModeLabel = (view.Mode == "vm" and "VM" or view.Mode == "wm" and "WM" or "TPIK")
			.. "  " .. (view.Gizmo or "move")
		if view.Mode == "vm" and wep.ViewModel then
			view:SetModel(wep.ViewModel)
		elseif view.Mode == "wm" and wep.CurWorldModel then
			view:SetModel(wep.CurWorldModel)
		else
			local ply = LocalPlayer()
			view:SetModel(IsValid(ply) and ply:GetModel() or "models/player/kleiner.mdl")
		end

		if rebuild_tree then
			tree:Clear()
			local query = string.lower(search:GetValue() or "")
			local function add_group(title_text, tbl, which)
				local root = tree:AddNode(title_text)
				for name, _ in SortedPairs(tbl or {}) do
					if query == "" or string.find(string.lower(name), query, 1, true) then
						local node = root:AddNode(name)
						node.ElemName = name
						node.Realm = which
					end
				end
				root:SetExpanded(true)
			end
			add_group(T("sck_studio_velements", "视模挂件"), wep.v_models, "v")
			add_group(T("sck_studio_welements", "世界模挂件"), wep.w_models, "w")
			local root = tree.RootNode or tree
			style_tree_node(root, function(node)
				return node.ElemName and node.ElemName == selected and (node.Realm or "v") == realm
			end)
		end
		local empty = (not next(wep.v_models or {})) and (not next(wep.w_models or {}))
		empty_tree:SetVisible(empty and true or false)

		for _, field in ipairs(fields) do
			if not field.entry:HasFocus() then
				field.entry:SetText(tostring(field.getter()))
			end
		end
		for _, field in ipairs(tpik_fields) do
			if not field.entry:HasFocus() then
				field.entry:SetText(tostring(field.getter()))
			end
		end
	end

	tree.OnNodeSelected = function(_, node)
		if node.ElemName then
			selected = node.ElemName
			realm = node.Realm or "v"
			wep.selectedElement = selected
			refresh_all(false)
		end
	end
	search.OnChange = function()
		refresh_all(true)
	end

	-- 顶栏按钮（依赖 refresh）
	local btn_vm = add_top("VM", function()
		view.Mode = "vm"
		refresh_all(false)
	end, "1")
	local btn_wm = add_top("WM", function()
		view.Mode = "wm"
		refresh_all(false)
	end, "2")
	local btn_tpik = add_top("TPIK", function()
		view.Mode = "tpik"
		refresh_all(false)
	end, "3")
	local btn_move = add_top(T("sck_studio_move", "移动"), function()
		view.Gizmo = "move"
		refresh_all(false)
	end)
	local btn_rot = add_top(T("sck_studio_rotate", "旋转"), function()
		view.Gizmo = "rotate"
		refresh_all(false)
	end)
	local btn_scale = add_top(T("sck_studio_scale", "缩放"), function()
		view.Gizmo = "scale"
		refresh_all(false)
	end)
	local btn_bones = add_top(T("sck_studio_bones", "骨骼"), function()
		view.ShowBones = not view.ShowBones
		refresh_all(false)
	end, nil, "icon16/chart_organisation.png")
	add_top(T("sck_studio_undo", "撤销"), function()
		local snap, ok = ZSSCKStudio.Undo(undo, snapshot(wep))
		if ok then
			apply_snapshot(wep, snap)
			refresh_all(true)
		end
	end, "Ctrl+Z", "icon16/arrow_undo.png")
	add_top(T("sck_studio_redo", "重做"), function()
		local snap, ok = ZSSCKStudio.Redo(undo, snapshot(wep))
		if ok then
			apply_snapshot(wep, snap)
			refresh_all(true)
		end
	end, "Ctrl+Y", "icon16/arrow_redo.png")
	add_top(T("sck_studio_import", "导入"), function()
		do_import(list.SelectedClass)
	end, "Enter", "icon16/folder_go.png")
	add_top(T("sck_studio_save", "保存"), function()
		SaveAsSCKFile(wep._importClass or "studio", wep, nil, true)
		file.CreateDir("swep_construction_kit/tpik")
		file.Write("swep_construction_kit/tpik/autosave.txt", ZSSCKStudio.EncodePoseShare(pose()))
		note(T("sck_studio_saved", "已保存"))
	end, "Ctrl+S", "icon16/disk.png")
	add_top(T("sck_studio_classic", "经典面板"), function()
		frame:SetVisible(false)
		wep.UseClassicMenu = true
		wep:OpenClassicMenu()
		wep.UseClassicMenu = false
	end, nil, "icon16/application_view_tile.png")
	add_top(T("sck_studio_close", "关闭"), function()
		close_frame()
	end, "Esc")

	local status_bar = vgui.Create("DLabel", frame)
	status_bar:Dock(BOTTOM)
	status_bar:SetTall(Theme.status)
	status_bar:DockMargin(Theme.pad, 0, Theme.pad, 0)
	style_label(status_bar, FONT_SMALL, Theme.muted)
	status_bar:SetText(status)
	frame.Status = status_bar

	local old_refresh = refresh_all
	refresh_all = function(rebuild_tree)
		old_refresh(rebuild_tree)
		btn_vm.Active = view.Mode == "vm"
		btn_wm.Active = view.Mode == "wm"
		btn_tpik.Active = view.Mode == "tpik"
		btn_move.Active = view.Gizmo == "move"
		btn_rot.Active = view.Gizmo == "rotate"
		btn_scale.Active = view.Gizmo == "scale"
		btn_bones.Active = view.ShowBones and true or false
	end

	frame.OnKeyCodePressed = function(_, key)
		if key == KEY_ESCAPE then
			close_frame()
		elseif key == KEY_ENTER then
			do_import(list.SelectedClass)
		elseif key == KEY_Z and input.IsControlDown() then
			local snap, ok = ZSSCKStudio.Undo(undo, snapshot(wep))
			if ok then apply_snapshot(wep, snap) refresh_all(true) end
		elseif key == KEY_Y and input.IsControlDown() then
			local snap, ok = ZSSCKStudio.Redo(undo, snapshot(wep))
			if ok then apply_snapshot(wep, snap) refresh_all(true) end
		elseif key == KEY_S and input.IsControlDown() then
			SaveAsSCKFile(wep._importClass or "studio", wep, nil, true)
			note(T("sck_studio_saved", "已保存"))
		elseif key == KEY_D and input.IsControlDown() and selected then
			local tbl = realm == "w" and wep.w_models or wep.v_models
			if tbl[selected] then
				push_undo()
				local copy = ZSSCKStudio.Copy(tbl[selected])
				copy.modelEnt = nil
				tbl[selected .. "_copy"] = copy
				refresh_all(true)
			end
		elseif key == KEY_C and input.IsControlDown() and selected then
			local tbl = realm == "w" and wep.w_models or wep.v_models
			ZSSCKStudioUI.ClipElem = ZSSCKStudio.Copy(tbl[selected])
		elseif key == KEY_V and input.IsControlDown() and ZSSCKStudioUI.ClipElem then
			push_undo()
			local tbl = realm == "w" and wep.w_models or wep.v_models
			local copy = ZSSCKStudio.Copy(ZSSCKStudioUI.ClipElem)
			copy.modelEnt = nil
			tbl[(selected or "element") .. "_paste"] = copy
			refresh_all(true)
		elseif key == KEY_DELETE and selected then
			push_undo()
			local tbl = realm == "w" and wep.w_models or wep.v_models
			tbl[selected] = nil
			selected = nil
			refresh_all(true)
		elseif key == KEY_F then
			view.Dist = 64
			view.Pan = Vector(0, 0, 36)
		elseif key == KEY_1 then
			view.Mode = "vm" refresh_all(false)
		elseif key == KEY_2 then
			view.Mode = "wm" refresh_all(false)
		elseif key == KEY_3 then
			view.Mode = "tpik" refresh_all(false)
		end
	end

	-- 编辑停顿后自动保存 TPIK，不弹窗
	frame.Think = function()
		frame.NextAuto = frame.NextAuto or (CurTime() + 8)
		if CurTime() >= frame.NextAuto then
			frame.NextAuto = CurTime() + 8
			file.CreateDir("swep_construction_kit")
			file.CreateDir("swep_construction_kit/tpik")
			file.Write("swep_construction_kit/tpik/autosave.txt", ZSSCKStudio.EncodePoseShare(pose()))
		end
	end

	refresh_all(true)
end
