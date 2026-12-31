--[[
    SCK 工作台

    游戏内位置：管理员装备 SWEP Construction Kit 后打开；导入武器、编辑挂件与 TPIK
    文件位置：
        本文件    entities/weapons/swep_construction_kit/menu/studio.lua  停靠布局、视口、导入与 TPIK 面板
        关联      gamemode/sck/sh_sck_studio.lua                          解析、合并、预设文本
                  entities/weapons/swep_construction_kit/client.lua       OpenMenu 默认进入本工作台
                  gamemode/sck/cl_util.lua                                保存时带上 TPIK 姿态
    常改：
        停靠尺寸        LEFT_W / RIGHT_W / BOTTOM_H    布局常量
        快捷键          PANEL:OnKeyCodePressed
    区域：
        1 主题与文案   2 数据应用   3 视口
        4 层级与检查器 5 导入浏览器 6 TPIK 面板
        7 窗口与快捷键
]]

ZSSCKStudioUI = ZSSCKStudioUI or {}

local COL_BG = Color(28, 30, 34, 255)
local COL_PANEL = Color(36, 39, 45, 255)
local COL_PANEL2 = Color(44, 48, 56, 255)
local COL_LINE = Color(62, 68, 78, 255)
local COL_TEXT = Color(226, 230, 236, 255)
local COL_MUTED = Color(150, 158, 170, 255)
local COL_ACCENT = Color(86, 156, 214, 255)
local COL_HI = Color(232, 168, 72, 255)

local LEFT_W = 250
local RIGHT_W = 320
local BOTTOM_H = 168
local TOP_H = 34

local function T(key, fallback)
	if translate and translate.Get then
		local text = translate.Get(key)
		if text and text ~= key then
			return text
		end
	end
	return fallback or key
end

local function paint_panel(_, w, h)
	surface.SetDrawColor(COL_PANEL)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(COL_LINE)
	surface.DrawOutlinedRect(0, 0, w, h)
end

local function label(parent, text)
	local lab = vgui.Create("DLabel", parent)
	lab:SetText(text)
	lab:SetTextColor(COL_TEXT)
	lab:Dock(TOP)
	lab:DockMargin(6, 4, 6, 2)
	return lab
end

local function button(parent, text, click)
	local btn = vgui.Create("DButton", parent)
	btn:SetText(text)
	btn:SetTextColor(COL_TEXT)
	btn.Paint = function(self, w, h)
		surface.SetDrawColor(self:IsHovered() and COL_PANEL2 or COL_PANEL)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(COL_LINE)
		surface.DrawOutlinedRect(0, 0, w, h)
	end
	btn.DoClick = click
	return btn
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
	surface.SetDrawColor(22, 24, 28, 255)
	surface.DrawRect(0, 0, w, h)
	-- 地面网格，方便判断比例
	surface.SetDrawColor(48, 54, 62, 255)
	for i = 0, 16 do
		local x = i * (w / 16)
		surface.DrawLine(x, h * 0.62, w * 0.5 + (x - w * 0.5) * 0.15, h)
	end
	DModelPanel.Paint(self, w, h)
	surface.SetDrawColor(COL_LINE)
	surface.DrawOutlinedRect(0, 0, w, h)
	draw.SimpleText(self.ModeLabel or "", "DermaDefault", 8, 8, COL_MUTED, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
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
	top:SetTall(TOP_H)
	top.Paint = function(_, w, h)
		surface.SetDrawColor(COL_PANEL)
		surface.DrawRect(0, 0, w, h)
	end

	local title = vgui.Create("DLabel", top)
	title:SetText(T("sck_studio_title", "SCK 工作台"))
	title:SetTextColor(COL_HI)
	title:Dock(LEFT)
	title:DockMargin(10, 8, 12, 0)
	title:SizeToContents()

	local function add_top(text, fn)
		local btn = button(top, text, fn)
		btn:Dock(LEFT)
		btn:DockMargin(4, 5, 0, 5)
		btn:SetWide(86)
		return btn
	end

	-- 主体
	local body = vgui.Create("DPanel", frame)
	body:Dock(FILL)
	body.Paint = function() end

	local left = vgui.Create("DPanel", body)
	left:Dock(LEFT)
	left:SetWide(LEFT_W)
	left.Paint = paint_panel

	local right = vgui.Create("DPanel", body)
	right:Dock(RIGHT)
	right:SetWide(RIGHT_W)
	right.Paint = paint_panel

	local bottom = vgui.Create("DPanel", frame)
	bottom:Dock(BOTTOM)
	bottom:SetTall(BOTTOM_H)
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
	label(left, T("sck_studio_hierarchy", "层级"))
	local search = vgui.Create("DTextEntry", left)
	search:Dock(TOP)
	search:DockMargin(6, 2, 6, 4)
	search:SetPlaceholderText(T("sck_studio_search", "搜索元素"))

	local tree = vgui.Create("DTree", left)
	tree:Dock(FILL)
	tree:DockMargin(4, 0, 4, 4)

	-- 右侧检查器
	local sheet = vgui.Create("DPropertySheet", right)
	sheet:Dock(FILL)
	sheet:DockMargin(4, 4, 4, 4)

	local insp = vgui.Create("DScrollPanel", sheet)
	local tpik = vgui.Create("DScrollPanel", sheet)
	sheet:AddSheet(T("sck_studio_inspector", "检查器"), insp)
	sheet:AddSheet(T("sck_studio_tpik", "TPIK"), tpik)

	local insp_body = vgui.Create("DPanel", insp)
	insp_body:Dock(TOP)
	insp_body:SetTall(520)
	insp_body.Paint = function() end

	-- 底部资源 / 导入
	label(bottom, T("sck_studio_assets", "武器与资源"))
	local filter = vgui.Create("DTextEntry", bottom)
	filter:Dock(TOP)
	filter:DockMargin(6, 0, 6, 4)
	filter:SetPlaceholderText(T("sck_studio_filter", "过滤 weapon_zs_m4"))

	local list = vgui.Create("DListView", bottom)
	list:Dock(FILL)
	list:DockMargin(6, 0, 6, 4)
	list:AddColumn(T("sck_studio_col_file", "文件"))
	list:AddColumn(T("sck_studio_col_kind", "来源"))
	list:SetMultiSelect(false)

	local rows = scan_weapons()
	local function refill(query)
		list:Clear()
		query = string.lower(query or "")
		for _, row in ipairs(rows) do
			if query == "" or string.find(string.lower(row.class), query, 1, true) or string.find(string.lower(row.path), query, 1, true) then
				local line = list:AddLine(row.path, row.kind == "zs" and T("sck_studio_kind_zs", "本模式") or T("sck_studio_kind_other", "第三方"))
				line.Class = row.class
			end
		end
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
		row:SetTall(22)
		row:DockMargin(6, 2, 6, 0)
		row.Paint = function() end
		local lab = vgui.Create("DLabel", row)
		lab:SetText(name)
		lab:SetTextColor(COL_MUTED)
		lab:Dock(LEFT)
		lab:SetWide(54)
		local entry = vgui.Create("DTextEntry", row)
		entry:Dock(FILL)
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
	model_btn:DockMargin(6, 8, 6, 2)
	model_btn:SetTall(22)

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
	mat_btn:DockMargin(6, 2, 6, 2)
	mat_btn:SetTall(22)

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
		row:SetTall(22)
		row:DockMargin(6, 2, 6, 0)
		row.Paint = function() end
		local lab = vgui.Create("DLabel", row)
		lab:SetText(name)
		lab:SetTextColor(COL_MUTED)
		lab:Dock(LEFT)
		lab:SetWide(78)
		local entry = vgui.Create("DTextEntry", row)
		entry:Dock(FILL)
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
	state_box:DockMargin(6, 6, 6, 4)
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
	hold:DockMargin(6, 2, 6, 4)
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
	bone_box:DockMargin(6, 6, 6, 2)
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
	helper:DockMargin(6, 6, 6, 2)
	helper:SetText(T("sck_studio_helpers", "修正腕部/尺骨辅助骨"))
	helper:SetTextColor(COL_TEXT)
	helper:SetChecked(true)
	helper.OnChange = function(_, val)
		pose().fixHelpers = val and true or false
	end

	local function tpik_button(text, fn)
		local btn = button(tpik, text, fn)
		btn:Dock(TOP)
		btn:DockMargin(6, 3, 6, 0)
		btn:SetTall(22)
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
		Derma_StringRequest(T("sck_studio_import_share", "导入分享串"), T("sck_studio_share_hint", "粘贴 ZSTPIK1 分享串"), "", function(text)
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
		end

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
	add_top("VM", function()
		view.Mode = "vm"
		refresh_all(false)
	end)
	add_top("WM", function()
		view.Mode = "wm"
		refresh_all(false)
	end)
	add_top("TPIK", function()
		view.Mode = "tpik"
		refresh_all(false)
	end)
	add_top(T("sck_studio_move", "移动"), function()
		view.Gizmo = "move"
	end)
	add_top(T("sck_studio_rotate", "旋转"), function()
		view.Gizmo = "rotate"
	end)
	add_top(T("sck_studio_scale", "缩放"), function()
		view.Gizmo = "scale"
	end)
	add_top(T("sck_studio_bones", "骨骼"), function()
		view.ShowBones = not view.ShowBones
	end)
	add_top(T("sck_studio_undo", "撤销"), function()
		local snap, ok = ZSSCKStudio.Undo(undo, snapshot(wep))
		if ok then
			apply_snapshot(wep, snap)
			refresh_all(true)
		end
	end)
	add_top(T("sck_studio_redo", "重做"), function()
		local snap, ok = ZSSCKStudio.Redo(undo, snapshot(wep))
		if ok then
			apply_snapshot(wep, snap)
			refresh_all(true)
		end
	end)
	add_top(T("sck_studio_import", "导入"), function()
		do_import(list.SelectedClass)
	end)
	add_top(T("sck_studio_save", "保存"), function()
		SaveAsSCKFile(wep._importClass or "studio", wep, nil, true)
		file.CreateDir("swep_construction_kit/tpik")
		file.Write("swep_construction_kit/tpik/autosave.txt", ZSSCKStudio.EncodePoseShare(pose()))
		note(T("sck_studio_saved", "已保存"))
	end)
	add_top(T("sck_studio_classic", "经典面板"), function()
		frame:SetVisible(false)
		wep.UseClassicMenu = true
		wep:OpenClassicMenu()
		wep.UseClassicMenu = false
	end)
	add_top(T("sck_studio_close", "关闭"), function()
		close_frame()
	end)

	local status_bar = vgui.Create("DLabel", frame)
	status_bar:Dock(BOTTOM)
	status_bar:SetTall(20)
	status_bar:DockMargin(8, 0, 8, 0)
	status_bar:SetTextColor(COL_MUTED)
	status_bar:SetText(status)
	frame.Status = status_bar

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
