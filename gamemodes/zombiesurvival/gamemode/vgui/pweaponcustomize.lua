--[[
    ARC9 风格武器配件改造面板

    游戏内位置：靠近武器重组机按 E 打开重组界面 ->「武器改造」标签页
    文件位置：
        本文件    gamemode/vgui/pweaponcustomize.lua  ARC9 风格 3D 视口、悬浮槽位节点、底部配件栏
        关联      gamemode/vgui/premantle.lua         重组机主窗口，创建并挂载本面板
                  gamemode/vgui/dmodelpanelex.lua     底层 WElements 渲染与包围盒计算
                  gamemode/sh_weapon_customize.lua    槽位/配件数据与状态解析
                  gamemode/sv_weapon_customize.lua    接收 NET_MSG.WEAPON_CUSTOMIZE 鉴权同步
    常改：
        主题配色        COL_BG / COL_HI               L35
        3D 交互视角     OrbitYaw / ResetCamera        L245 / L274
        卡片与底栏尺寸  cardW / cardH                 L1446
    区域：
        1 常量与字体   2 ARC9 矢量图标   3 3D 交互视口   4 改造主面板与底栏
]]

local math = math
local pairs = pairs
local ipairs = ipairs
local surface = surface
local draw = draw
local render = render
local cam = cam
local vgui = vgui
local input = input
local gui = gui
local IsValid = IsValid

-- ============================================================================
-- 1 常量与字体
-- ============================================================================

local COL_BG = Color(44, 52, 64, 255)
local COL_BG_STAGE = Color(78, 90, 108, 125)
local COL_BG_VIGNETTE = Color(18, 22, 29, 175)
local COL_GRID = Color(210, 226, 245, 14)
local COL_GRID_MAJOR = Color(210, 226, 245, 28)
local MAT_GRAD_DOWN = Material("gui/gradient_down")
local MAT_GRAD_UP = Material("gui/gradient_up")
local COL_PANEL_BG = Color(18, 22, 29, 236)
local COL_CARD_BG = Color(26, 31, 40, 238)
local COL_CARD_EMPTY = Color(18, 22, 28, 210)
local COL_FG = Color(240, 244, 248, 255)
local COL_MUTED = Color(145, 155, 170, 220)
local COL_HI = Color(255, 175, 45, 255)
local COL_HI_BG = Color(255, 175, 45, 36)
local COL_SHADOW = Color(10, 12, 16, 235)
local COL_PRO = Color(110, 225, 145, 255)
local COL_PRO_BG = Color(20, 46, 34, 215)
local COL_CON = Color(245, 115, 115, 255)
local COL_BORDER_DIM = Color(70, 80, 96, 170)

local FONT_TITLE = "ZSCust_Title"
local FONT_SUB = "ZSCust_Sub"
local FONT_TAB = "ZSCust_Tab"
local FONT_CARD = "ZSCust_Card"
local FONT_SMALL = "ZSCust_Small"
local FONT_TINY = "ZSCust_Tiny"

local lastFontScale = nil

local function ensureCustFonts(scale)
	if lastFontScale and math.abs(lastFontScale - scale) < 0.01 then return end
	lastFontScale = scale

	local fontFamily = (ZSFont and ZSFont.Family and ZSFont.Family.HARMONY) or "HarmonyOS Sans SC"
	local function mk(name, sz, weight)
		surface.CreateFont(name, {
			font = fontFamily,
			size = math.max(11, math.Round(sz * scale)),
			weight = weight or 500,
			extended = true,
			antialias = true,
		})
	end

	mk(FONT_TITLE, 24, 700)
	mk(FONT_SUB, 14, 500)
	mk(FONT_TAB, 14, 700)
	mk(FONT_CARD, 13, 600)
	mk(FONT_SMALL, 13, 500)
	mk(FONT_TINY, 12, 400)
end

local function resolveLabel(key, fallback)
	if key and translate and translate.Get then
		local txt = translate.Get(key)
		if txt and txt ~= "" and txt ~= key then
			return txt
		end
	end
	return fallback or key or ""
end

local function drawCutTabPoly(w, h, cut, mode)
	draw.NoTexture()
	if mode == "left" then
		surface.DrawPoly({
			{ x = 0, y = h },
			{ x = 0, y = cut },
			{ x = cut, y = 0 },
			{ x = w, y = 0 },
			{ x = w, y = h },
		})
	elseif mode == "right" then
		surface.DrawPoly({
			{ x = 0, y = h },
			{ x = 0, y = 0 },
			{ x = w - cut, y = 0 },
			{ x = w, y = cut },
			{ x = w, y = h },
		})
	else
		surface.DrawPoly({
			{ x = 0, y = h },
			{ x = 0, y = cut },
			{ x = cut, y = 0 },
			{ x = w - cut, y = 0 },
			{ x = w, y = cut },
			{ x = w, y = h },
		})
	end
end

local function drawCornerBrackets(x, y, w, h, len, col)
	surface.SetDrawColor(col)
	-- 左上
	surface.DrawLine(x, y, x + len, y)
	surface.DrawLine(x, y, x, y + len)
	-- 右上
	surface.DrawLine(x + w - len, y, x + w, y)
	surface.DrawLine(x + w - 1, y, x + w - 1, y + len)
	-- 左下
	surface.DrawLine(x, y + h - 1, x + len, y + h - 1)
	surface.DrawLine(x, y + h - len, x, y + h)
	-- 右下
	surface.DrawLine(x + w - len, y + h - 1, x + w, y + h - 1)
	surface.DrawLine(x + w - 1, y + h - len, x + w - 1, y + h)
end

-- ============================================================================
-- 2 ARC9 矢量图标（纯绘制，不依赖外部材质贴图）
-- ============================================================================

local function drawCircleOutline(cx, cy, r, segs, col)
	surface.SetDrawColor(col)
	local step = (math.pi * 2) / segs
	local px, py = cx + r, cy
	for i = 1, segs do
		local a = i * step
		local nx = cx + math.cos(a) * r
		local ny = cy + math.sin(a) * r
		surface.DrawLine(px, py, nx, ny)
		px, py = nx, ny
	end
end

local function drawSlotGlyph(kind, cx, cy, sz, col)
	surface.SetDrawColor(col)
	local r = sz * 0.34

	if kind == "none" or kind == "empty" then
		local arm = sz * 0.24
		surface.DrawRect(cx - arm, cy - 1, arm * 2, 2)
		surface.DrawRect(cx - 1, cy - arm, 2, arm * 2)
	elseif kind == "back" then
		local arm = sz * 0.25
		surface.DrawLine(cx - arm, cy, cx + arm, cy)
		surface.DrawLine(cx - arm, cy, cx - arm * 0.25, cy - arm * 0.65)
		surface.DrawLine(cx - arm, cy, cx - arm * 0.25, cy + arm * 0.65)
	elseif kind == "optic" or kind == "optic_holo" or kind == "optic_scope" or kind == "optic_iron" then
		drawCircleOutline(cx, cy, r, 16, col)
		if kind == "optic_scope" then
			surface.DrawLine(cx - r * 1.25, cy, cx - r * 0.4, cy)
			surface.DrawLine(cx + r * 0.4, cy, cx + r * 1.25, cy)
			surface.DrawLine(cx, cy - r * 1.25, cx, cy - r * 0.4)
			surface.DrawLine(cx, cy + r * 0.4, cx, cy + r * 1.25)
		elseif kind == "optic_iron" then
			surface.DrawRect(cx - r * 0.85, cy + r * 0.35, r * 1.7, 2)
			surface.DrawRect(cx - 1, cy - r * 0.5, 2, r * 0.9)
		else
			surface.DrawRect(cx - 1.5, cy - 1.5, 3, 3)
			surface.DrawRect(cx - r * 0.65, cy + r * 0.75, r * 1.3, 2)
		end
	elseif kind == "muzzle" or kind == "muzzle_silencer" or kind == "muzzle_brake" then
		local bw = sz * 0.58
		local bh = sz * 0.24
		surface.DrawOutlinedRect(cx - bw * 0.5, cy - bh * 0.5, bw, bh, 1.5)
		if kind == "muzzle_brake" then
			surface.DrawRect(cx - bw * 0.2, cy - bh * 0.5, 2, bh)
			surface.DrawRect(cx + bw * 0.15, cy - bh * 0.5, 2, bh)
		else
			surface.DrawRect(cx - bw * 0.5 - 3, cy - 2, 3, 4)
		end
	elseif kind == "foregrip" then
		surface.DrawOutlinedRect(cx - r * 0.85, cy - r * 0.75, r * 1.7, r * 0.35, 1.5)
		surface.DrawOutlinedRect(cx - r * 0.28, cy - r * 0.4, r * 0.56, r * 1.25, 1.5)
	elseif kind == "handguard" then
		local bw = sz * 0.62
		local bh = sz * 0.28
		surface.DrawOutlinedRect(cx - bw * 0.5, cy - bh * 0.5, bw, bh, 1.5)
		for i = -1, 1 do
			surface.DrawRect(cx + i * bw * 0.25 - 1, cy - bh * 0.5 - 3, 2, 3)
		end
	elseif kind == "stock" then
		local x1, y1 = cx - r, cy - r * 0.3
		local x2, y2 = cx + r, cy - r * 0.55
		local x3, y3 = cx + r, cy + r * 0.75
		local x4, y4 = cx - r, cy + r * 0.2
		surface.DrawLine(x1, y1, x2, y2)
		surface.DrawLine(x2, y2, x3, y3)
		surface.DrawLine(x3, y3, x4, y4)
		surface.DrawLine(x4, y4, x1, y1)
	elseif kind == "tactical" then
		surface.DrawOutlinedRect(cx - r * 0.9, cy - r * 0.35, r * 1.0, r * 0.7, 1.5)
		surface.DrawLine(cx + r * 0.1, cy, cx + r * 1.15, cy)
		surface.DrawRect(cx + r * 0.95, cy - 1.5, 3, 3)
	elseif kind == "magazine" then
		surface.DrawOutlinedRect(cx - r * 0.42, cy - r * 0.85, r * 0.84, r * 1.45, 1.5)
		surface.DrawRect(cx - r * 0.5, cy + r * 0.55, r * 1.0, 2.5)
	else
		drawCircleOutline(cx, cy, r * 0.65, 12, col)
	end
end

-- ============================================================================
-- 3 3D 交互视口（扩展 DModelPanelEx，支持拖拽旋转/平移/缩放与 3D 槽位投影）
-- ============================================================================

local VIEWPORT = {}

AccessorFunc(VIEWPORT, "m_bInspectMode", "InspectMode", FORCE_BOOL)
AccessorFunc(VIEWPORT, "m_bAutoRotate", "AutoRotate", FORCE_BOOL)
AccessorFunc(VIEWPORT, "m_bBrightLight", "BrightLight", FORCE_BOOL)

function VIEWPORT:Init()
	local base = vgui.GetControlTable("DModelPanelEx")
	if base and base.Init then
		base.Init(self)
	end

	self.BaseAlignAng = Angle(0, 0, 0)
	self.OrbitYaw = 0
	self.OrbitPitch = 0
	self.OrbitRoll = 0
	self.TargetYaw = 0
	self.TargetPitch = 0
	self.TargetRoll = 0
	self.PanX = 0
	self.PanY = 0
	self.DefaultPanX = 0
	self.DefaultPanY = 0
	self.TargetPanX = 0
	self.TargetPanY = 0
	self.ZoomMult = 1.0
	self.TargetZoomMult = 1.0
	self.BaseDist = 42
	self.m_bUserMovedCam = false

	self.CustSlots = {}
	self.SlotSelectedMap = {}
	self.HoveredSlotId = nil
	self.ActiveSlotId = nil
	self.m_bInspectMode = false
	self.m_bAutoRotate = false
	self.m_bBrightLight = false

	self:SetFOV(45)
	self:SetMouseInputEnabled(true)
end

function VIEWPORT:ResetCamera()
	self.TargetYaw = 0
	self.TargetPitch = 0
	self.TargetRoll = 0
	self.TargetPanX = self.DefaultPanX or 0
	self.TargetPanY = self.DefaultPanY or 0
	self.TargetZoomMult = 1.0
	self.m_bUserMovedCam = false
end

local function getElemWorldTransform(self, elemName)
	if not self.WElements then return nil, nil, nil end
	local elem = self.WElements[elemName]
	if not elem then return nil, nil, nil end

	local pos, ang = self:GetWElementBoneOrientation(self.Entity, self.WElements, elem)
	if not pos or not ang then return nil, nil, nil end

	local epos = elem.pos
	if epos then
		pos = pos + ang:Forward() * epos.x + ang:Right() * epos.y + ang:Up() * epos.z
	end
	local eang = elem.angle
	if eang then
		ang:RotateAroundAxis(ang:Up(), eang.y)
		ang:RotateAroundAxis(ang:Right(), eang.p)
		ang:RotateAroundAxis(ang:Forward(), eang.r)
	end
	return pos, ang, elem
end

local function getElemVisualCenter(self, elemName)
	local pos, ang, elem = getElemWorldTransform(self, elemName)
	if not pos then return nil end

	if elem and IsValid(elem.modelEnt) then
		local mins, maxs = elem.modelEnt:GetRenderBounds()
		if mins and maxs then
			local sz = elem.size
			local lc = (mins + maxs) * 0.5
			if sz then
				lc = Vector(lc.x * sz.x, lc.y * sz.y, lc.z * sz.z)
			end
			local wpos = LocalToWorld(lc, angle_zero, pos, ang)
			return wpos
		end
	end

	return pos
end

local function expandAlignedBox(mins, maxs, pos, ang, sizeVec, alignAng, centerOffset, acc)
	if not mins or not maxs then return end

	local sx = sizeVec and sizeVec.x or 1
	local sy = sizeVec and sizeVec.y or 1
	local sz = sizeVec and sizeVec.z or 1
	local xs = { mins.x * sx, maxs.x * sx }
	local ys = { mins.y * sy, maxs.y * sy }
	local zs = { mins.z * sz, maxs.z * sz }

	for ix = 1, 2 do
		for iy = 1, 2 do
			for iz = 1, 2 do
				local wp = LocalToWorld(Vector(xs[ix], ys[iy], zs[iz]), angle_zero, pos, ang)
				if centerOffset then
					wp = wp - centerOffset
				end
				local ap = LocalToWorld(wp, angle_zero, vector_origin, alignAng)
				if ap.x < acc.minX then acc.minX = ap.x end
				if ap.x > acc.maxX then acc.maxX = ap.x end
				if ap.z < acc.minZ then acc.minZ = ap.z end
				if ap.z > acc.maxZ then acc.maxZ = ap.z end
				acc.any = true
			end
		end
	end
end

local function updateBaseFraming(self, w, h)
	local aspect = (w and h and w > 32 and h > 32) and (w / h) or 1.46
	local fovDeg = self.fFOV or 45
	local halfTanX = math.tan(math.rad(fovDeg) * 0.5)
	local halfTanY = halfTanX / aspect

	local spanW = self.AlignedSpanW or 30
	local spanH = self.AlignedSpanH or 10

	-- ARC9 风格填充比例：枪长占视口宽度 ~68%，高度占上方可视区 ~48%
	local distW = (spanW * 0.5) / (0.68 * halfTanX)
	local distH = (spanH * 0.5) / (0.48 * halfTanY)
	self.BaseDist = math.Clamp(math.max(distW, distH), 10, 140)
	self.DefaultPanX = self.AlignedCenterX or 0
	local visHalfH = self.BaseDist * halfTanY
	self.DefaultPanY = (self.AlignedCenterZ or 0) - visHalfH * 0.14
end

local function computeBaseAlign(self)
	self.BaseAlignAng = Angle(0, 0, 0)
	if not IsValid(self.Entity) then return end

	self.Entity:SetPos(vector_origin)
	self.Entity:SetAngles(angle_zero)
	if self.Entity.InvalidateBoneCache then self.Entity:InvalidateBoneCache() end
	if self.Entity.SetupBones then self.Entity:SetupBones() end

	local F, U_raw
	local hints = ZSWeaponCustomize and ZSWeaponCustomize.GetAlignHints(self.TargetWepTable or self.TargetClass)
	if hints and self.WElements then
		if hints.axisElem then
			local _, sAng = getElemWorldTransform(self, hints.axisElem)
			if sAng then
				F = -sAng:Up()
				U_raw = -sAng:Right()
			end
		else
			local pFront = getElemWorldTransform(self, hints.front)
			local pBack = getElemWorldTransform(self, hints.back)
			local pTop = getElemWorldTransform(self, hints.top)
			local pBot = getElemWorldTransform(self, hints.bottom)
			if pFront and pBack and pFront:DistToSqr(pBack) > 0.01 then
				F = (pFront - pBack):GetNormalized()
			end
			if pTop and pBot and pTop:DistToSqr(pBot) > 0.01 then
				U_raw = (pTop - pBot):GetNormalized()
			end
		end
	end

	-- 通用兜底：无显式对齐信息时尝试读取 stvol / barrel 轴向
	if (not F or not U_raw) and self.WElements then
		local rootName = self.WElements["stvol"] and "stvol" or (self.WElements["barrel"] and "barrel")
		if rootName then
			local _, sAng = getElemWorldTransform(self, rootName)
			if sAng then
				F = F or (-sAng:Up())
				U_raw = U_raw or (-sAng:Right())
			end
		end
	end

	if F and U_raw then
		local U = U_raw - F * U_raw:Dot(F)
		if U:LengthSqr() > 1e-6 then
			U:Normalize()
			local gunAng = F:Angle()
			local rollDeg = math.deg(math.atan2(U:Dot(gunAng:Right()), U:Dot(gunAng:Up())))
			gunAng:RotateAroundAxis(gunAng:Forward(), rollDeg)
			local _, alignAng = WorldToLocal(vector_origin, angle_zero, vector_origin, gunAng)
			self.BaseAlignAng = alignAng
		end
	end

	-- 直接在摆正后的坐标系统计紧致包围跨度（避免未摆正 AABB 斜角虚胖）
	local centerOffset = (self.CenterPivot and self.PreviewCenterOffset) or nil
	local acc = { minX = math.huge, maxX = -math.huge, minZ = math.huge, maxZ = -math.huge, any = false }

	if self.ShowBaseModel ~= false then
		local bmins, bmaxs = self.Entity:GetRenderBounds()
		expandAlignedBox(bmins, bmaxs, vector_origin, angle_zero, nil, self.BaseAlignAng, centerOffset, acc)
	end

	if self.WElements then
		for name, elem in pairs(self.WElements) do
			if elem and not elem.hide and elem.active ~= false and elem.type == "Model" and IsValid(elem.modelEnt) then
				local mdl = string.lower(elem.model or "")
				local ename = string.lower(tostring(name))
				if not string.find(mdl, "lbeam", 1, true) and not string.find(ename, "beam", 1, true) then
					local pos, ang = getElemWorldTransform(self, name)
					if pos and ang then
						local emins, emaxs = elem.modelEnt:GetRenderBounds()
						expandAlignedBox(emins, emaxs, pos, ang, elem.size, self.BaseAlignAng, centerOffset, acc)
					end
				end
			end
		end
	end

	if not acc.any then
		local mins, maxs = self:GetPreviewBounds()
		expandAlignedBox(mins, maxs, vector_origin, angle_zero, nil, self.BaseAlignAng, nil, acc)
	end

	if acc.any then
		self.AlignedSpanW = math.max(acc.maxX - acc.minX, 6)
		self.AlignedSpanH = math.max(acc.maxZ - acc.minZ, 3)
		self.AlignedCenterX = (acc.minX + acc.maxX) * 0.5
		self.AlignedCenterZ = (acc.minZ + acc.maxZ) * 0.5
		local pw, ph = self:GetSize()
		updateBaseFraming(self, pw, ph)
	end
end

function VIEWPORT:PerformLayout(w, h)
	if self.LastLayoutW == w and self.LastLayoutH == h then return end
	self.LastLayoutW = w
	self.LastLayoutH = h
	if IsValid(self.Entity) and self.AlignedSpanW then
		updateBaseFraming(self, w, h)
		if not self.m_bUserMovedCam then
			self:ResetCamera()
			self.PanX = self.TargetPanX
			self.PanY = self.TargetPanY
			self.ZoomMult = self.TargetZoomMult
		end
	end
end

---同步视口当前武器模型与槽位数据（不重置已有相机角）
---@param wep Entity|nil
---@param wtbl table|nil
---@param slots table
---@param stateTbl table
function VIEWPORT:LoadWeapon(wep, wtbl, slots, stateTbl)
	self.CustSlots = slots or {}
	self.TargetClass = wtbl and wtbl.ClassName or (IsValid(wep) and wep:GetClass()) or nil
	self.TargetWepTable = wtbl

	if not wtbl then
		self:SetModel("")
		self.SlotSelectedMap = {}
		self.BaseAlignAng = Angle(0, 0, 0)
		return
	end

	self:SetWeaponModel(wtbl)

	self:ApplyState(stateTbl)
	self:ComputePreviewBounds()
	computeBaseAlign(self)

	self:ResetCamera()
	self.OrbitYaw = self.TargetYaw
	self.OrbitPitch = self.TargetPitch
	self.OrbitRoll = self.TargetRoll
	self.PanX = self.TargetPanX
	self.PanY = self.TargetPanY
	self.ZoomMult = self.TargetZoomMult
end

---实时切换预览 WElements 的 active 状态（悬停预览/点击切换共用，不跳视角）
---@param stateTbl table|nil
function VIEWPORT:ApplyState(stateTbl)
	self.SlotSelectedMap = ZSWeaponCustomize.ResolveSelectedOptions(self.CustSlots, stateTbl)

	if not self.WElements then return end
	local changed = ZSWeaponCustomize.ApplyToPreviewElements(self.TargetWepTable or self.TargetClass, self.WElements, stateTbl)
	if not changed then return end

	-- 增量创建新开启的 ClientsideModel，销毁被关闭的 ClientsideModel
	for _, elem in pairs(self.WElements) do
		if elem.active == false then
			if elem.type == "Model" and IsValid(elem.modelEnt) then
				elem.modelEnt:Remove()
				elem.modelEnt = nil
				elem.createdModel = nil
			end
		elseif elem.type == "Model" and not IsValid(elem.modelEnt) then
			if elem.model and elem.model ~= "" and string.find(elem.model, ".mdl", 1, true) and file.Exists(elem.model, "GAME") then
				local ent = ClientsideModel(elem.model, RENDER_GROUP_OPAQUE_ENTITY or RENDERGROUP_OTHER)
				if IsValid(ent) then
					ent:SetNoDraw(true)
					elem.modelEnt = ent
					elem.createdModel = elem.model
				end
			end
		end
	end

	-- 补全渲染顺序表（确保首次 active=false 未纳入的部件在开启后也能绘制）
	local order = {}
	local keys = {}
	for k in pairs(self.WElements) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for _, k in ipairs(keys) do
		local v = self.WElements[k]
		if v and not v.hide and v.active ~= false then
			if v.type == "Model" then
				table.insert(order, 1, k)
			elseif v.type == "Sprite" then
				order[#order + 1] = k
			end
		end
	end
	self.wRenderOrder = order
end

function VIEWPORT:LayoutEntity(ent)
	local ft = math.min(RealFrameTime(), 0.05)

	if self.m_bAutoRotate and not self.DragMode then
		self.TargetYaw = self.TargetYaw + ft * 24
	end

	local lerpRate = math.Clamp(ft * 15, 0, 1)
	self.OrbitYaw = Lerp(lerpRate, self.OrbitYaw, self.TargetYaw)
	self.OrbitPitch = Lerp(lerpRate, self.OrbitPitch, self.TargetPitch)
	self.OrbitRoll = Lerp(lerpRate, self.OrbitRoll, self.TargetRoll)
	self.PanX = Lerp(lerpRate, self.PanX, self.TargetPanX)
	self.PanY = Lerp(lerpRate, self.PanY, self.TargetPanY)
	self.ZoomMult = Lerp(lerpRate, self.ZoomMult, self.TargetZoomMult)

	-- ARC9 风格屏幕轴向旋转：先摆正水平侧视图，再叠加 竖轴偏航(+Z) → 横轴俯仰(+X) → 景深滚转(+Y)
	local base = self.BaseAlignAng or angle_zero
	local ang = Angle(base.p, base.y, base.r)
	ang:RotateAroundAxis(Vector(0, 0, 1), self.OrbitYaw)
	ang:RotateAroundAxis(Vector(1, 0, 0), self.OrbitPitch)
	ang:RotateAroundAxis(Vector(0, 1, 0), self.OrbitRoll)
	ent:SetAngles(ang)

	if self.CenterPivot and self.PreviewCenterOffset then
		local c = self.PreviewCenterOffset
		local offset = Vector(c.x, c.y, c.z)
		offset:Rotate(ang)
		ent:SetPos(-offset)
	else
		ent:SetPos(Vector(0, 0, 0))
	end
end

local function findSlotWorldPos(self, slot, idx, total)
	if self.WElements then
		-- 优先取当前槽位已装备配件的真实包围盒中心均值，贴合实际模型部件
		local opt = self.SlotSelectedMap and self.SlotSelectedMap[slot.id]
		if opt and opt.elements and #opt.elements > 0 then
			local sum = Vector(0, 0, 0)
			local cnt = 0
			for _, elemName in ipairs(opt.elements) do
				local elem = self.WElements[elemName]
				if elem and elem.active ~= false then
					local wp = getElemVisualCenter(self, elemName)
					if wp then
						sum:Add(wp)
						cnt = cnt + 1
					end
				end
			end
			if cnt > 0 then
				return sum / cnt
			end
		end

		if slot.anchorElem then
			for _, elemName in ipairs(slot.anchorElem) do
				local wp = getElemVisualCenter(self, elemName)
				if wp then
					return wp
				end
			end
		end
	end

	-- 回退：无对应 WElements 挂件的武器按水平分布定位在模型中心附近
	local spread = (idx - (total + 1) * 0.5) * 6
	return Vector(spread, 0, 2)
end

-- 精确 3D→面板局部坐标透视投影（与 cam.Start aspect=w/h 参数严格一致，避开 ToScreen 子视口偏移）
local function projectToPanel(worldPos, camPos, camAng, fovDeg, w, h)
	local rel = worldPos - camPos
	local depth = rel:Dot(camAng:Forward())
	if depth <= 0.1 then return 0, 0, false end

	local aspect = w / math.max(h, 1)
	local halfTanX = math.tan(math.rad(fovDeg) * 0.5)
	local halfTanY = halfTanX / aspect

	local xNdc = rel:Dot(camAng:Right()) / (depth * halfTanX)
	local yNdc = rel:Dot(camAng:Up()) / (depth * halfTanY)

	return (xNdc * 0.5 + 0.5) * w, (-yNdc * 0.5 + 0.5) * h, true
end

local function updateRemantlerDragLock(dragging)
	if GAMEMODE and GAMEMODE.RemantlerInterface and GAMEMODE.RemantlerInterface:IsValid() then
		GAMEMODE.RemantlerInterface.m_CustDragging = dragging
	end
end

function VIEWPORT:Think()
	if not self.DragMode then
		if self:IsHovered() and input.IsKeyDown(KEY_R) then
			self:ResetCamera()
		end
		return
	end

	local btn = (self.DragMode == "pan" and MOUSE_LEFT) or (self.DragMode == "roll" and MOUSE_MIDDLE) or MOUSE_RIGHT
	if not input.IsMouseDown(btn) then
		self.DragMode = nil
		self:MouseCapture(false)
		updateRemantlerDragLock(false)
		return
	end

	local mx, my = gui.MousePos()
	local dx = mx - (self.LastDragX or mx)
	local dy = my - (self.LastDragY or my)
	self.LastDragX = mx
	self.LastDragY = my

	local scale = math.max(BetterScreenScale(), 0.5)
	if self.DragMode == "orbit" then
		self.TargetYaw = self.TargetYaw + (dx / scale) * 0.68
		self.TargetPitch = math.Clamp(self.TargetPitch + (dy / scale) * 0.52, -85, 85)
	elseif self.DragMode == "roll" then
		self.TargetRoll = self.TargetRoll + (dx / scale) * 0.62
	else
		local panScale = (self.BaseDist or 42) * self.ZoomMult * 0.0022
		self.TargetPanX = math.Clamp(self.TargetPanX - dx * panScale, -48, 48)
		self.TargetPanY = math.Clamp(self.TargetPanY + dy * panScale, -36, 36)
	end
end

function VIEWPORT:OnMouseWheeled(delta)
	self.TargetZoomMult = math.Clamp(self.TargetZoomMult - delta * 0.1, 0.35, 2.2)
	self.m_bUserMovedCam = true
	return true
end

function VIEWPORT:OnMousePressed(mc)
	if mc == MOUSE_LEFT and self.HoveredSlotId then
		if self.OnSlotClicked then
			self.OnSlotClicked(self.HoveredSlotId, false)
		end
		return
	elseif mc == MOUSE_RIGHT and self.HoveredSlotId then
		if self.OnSlotClicked then
			self.OnSlotClicked(self.HoveredSlotId, true)
		end
		return
	end

	if mc == MOUSE_LEFT then
		self.DragMode = "pan"
	elseif mc == MOUSE_RIGHT then
		self.DragMode = "orbit"
	elseif mc == MOUSE_MIDDLE then
		self.DragMode = "roll"
	else
		return
	end

	self.m_bUserMovedCam = true
	self.LastDragX, self.LastDragY = gui.MousePos()
	self:MouseCapture(true)
	updateRemantlerDragLock(true)
end

function VIEWPORT:OnMouseReleased()
	if self.DragMode then
		self.DragMode = nil
		self:MouseCapture(false)
		updateRemantlerDragLock(false)
	end
end

function VIEWPORT:OnRemove()
	self:MouseCapture(false)
	updateRemantlerDragLock(false)
	self:ClearWElements()
	if IsValid(self.Entity) then
		self.Entity:Remove()
		self.Entity = nil
	end
end

function VIEWPORT:Paint(w, h)
	local scale = BetterScreenScale()
	ensureCustFonts(scale)

	-- 背景：高对比度军械工作台（实底不透明 + 中央聚光带 + 上下暗角 + 分级蓝图网格）
	surface.SetDrawColor(COL_BG)
	surface.DrawRect(0, 0, w, h)

	local padBottomStage = self.BottomOcclusionH or (115 * scale)
	local stageMidY = (h - padBottomStage * 0.65) * 0.5
	local glowHalfH = math.max(80 * scale, h * 0.34)
	surface.SetDrawColor(COL_BG_STAGE)
	surface.SetMaterial(MAT_GRAD_UP)
	surface.DrawTexturedRect(0, stageMidY - glowHalfH, w, glowHalfH)
	surface.SetMaterial(MAT_GRAD_DOWN)
	surface.DrawTexturedRect(0, stageMidY, w, glowHalfH)

	surface.SetDrawColor(COL_BG_VIGNETTE)
	surface.SetMaterial(MAT_GRAD_DOWN)
	surface.DrawTexturedRect(0, 0, w, math.Round(110 * scale))
	surface.SetMaterial(MAT_GRAD_UP)
	surface.DrawTexturedRect(0, h - math.Round(160 * scale), w, math.Round(160 * scale))

	local step = math.max(24, math.Round(40 * scale))
	local idx = 0
	for gx = step, w - 1, step do
		idx = idx + 1
		surface.SetDrawColor((idx % 4 == 0) and COL_GRID_MAJOR or COL_GRID)
		surface.DrawLine(gx, 0, gx, h)
	end
	idx = 0
	for gy = step, h - 1, step do
		idx = idx + 1
		surface.SetDrawColor((idx % 4 == 0) and COL_GRID_MAJOR or COL_GRID)
		surface.DrawLine(0, gy, w, gy)
	end

	if not IsValid(self.Entity) then
		draw.SimpleText(resolveLabel("cust_no_weapon"), FONT_SUB, w * 0.5, h * 0.45, COL_MUTED, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		return
	end

	-- 3D 渲染阶段
	self:LayoutEntity(self.Entity)

	local dist = (self.BaseDist or 42) * self.ZoomMult
	local lookAt = Vector(self.PanX, 0, self.PanY)
	local camPos = Vector(0, -dist, 0) + lookAt
	local camAng = (lookAt - camPos):Angle()
	local sx, sy = self:LocalToScreen(0, 0)
	local fovDeg = self.fFOV or 45

	cam.Start({
		type = "3D",
		origin = camPos,
		angles = camAng,
		fov = fovDeg,
		aspect = w / math.max(h, 1),
		x = sx,
		y = sy,
		w = w,
		h = h,
		znear = 3,
		zfar = self.FarZ or 4096,
	})
		render.SuppressEngineLighting(true)
		if self.m_bBrightLight then
			render.ResetModelLighting(0.84, 0.86, 0.90)
			render.SetModelLighting(BOX_TOP, 1.35, 1.35, 1.40)
			render.SetModelLighting(BOX_FRONT, 1.20, 1.20, 1.25)
			render.SetModelLighting(BOX_BOTTOM, 0.80, 0.82, 0.86)
			render.SetModelLighting(BOX_LEFT, 0.95, 1.00, 1.08)
			render.SetModelLighting(BOX_RIGHT, 1.05, 0.96, 0.88)
		else
			render.ResetModelLighting(0.56, 0.59, 0.64)
			render.SetModelLighting(BOX_TOP, 1.12, 1.15, 1.22)
			render.SetModelLighting(BOX_FRONT, 0.95, 0.96, 1.00)
			render.SetModelLighting(BOX_BOTTOM, 0.52, 0.56, 0.62)
			render.SetModelLighting(BOX_LEFT, 0.76, 0.82, 0.94)
			render.SetModelLighting(BOX_RIGHT, 0.88, 0.78, 0.68)
		end

		self:DrawModel()

		-- 用同一 camPos/camAng/fov/aspect 计算槽位锚点在面板内的精确 2D 坐标
		local totalSlots = #self.CustSlots
		for i, slot in ipairs(self.CustSlots) do
			local wp = findSlotWorldPos(self, slot, i, totalSlots)
			if wp then
				local lx, ly, vis = projectToPanel(wp, camPos, camAng, fovDeg, w, h)
				slot._projX = lx
				slot._projY = ly
				slot._projVis = vis
			else
				slot._projVis = false
			end
		end

		render.SuppressEngineLighting(false)
	cam.End3D()

	-- 无槽位提示（仍允许旋转检视模型）
	if #self.CustSlots == 0 then
		draw.SimpleText(resolveLabel("cust_no_slots"), FONT_SMALL, w * 0.5, h * 0.72, COL_MUTED, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		return
	end

	-- 检视模式下隐藏 3D 槽位标点
	if self.m_bInspectMode then
		self.HoveredSlotId = nil
		return
	end

	-- 计算绘制坐标并做轻度防重叠推离
	local boxSize = math.Round(30 * scale)
	local half = boxSize * 0.5
	local padBottom = self.BottomOcclusionH or (115 * scale)
	local minSep = boxSize + 4 * scale

	for _, slot in ipairs(self.CustSlots) do
		if slot._projVis and slot._projX and slot._projY then
			slot._drawX = math.Clamp(slot._projX, half + 8 * scale, w - half - 8 * scale)
			slot._drawY = math.Clamp(slot._projY, 54 * scale, h - padBottom - half - 8 * scale)
		else
			slot._drawX = nil
			slot._drawY = nil
		end
	end

	for _ = 1, 2 do
		for i = 1, #self.CustSlots do
			local a = self.CustSlots[i]
			if a._drawX then
				for j = i + 1, #self.CustSlots do
					local b = self.CustSlots[j]
					if b._drawX then
						local dx = b._drawX - a._drawX
						local dy = b._drawY - a._drawY
						local dist2 = dx * dx + dy * dy
						if dist2 < minSep * minSep then
							local dist = math.sqrt(dist2)
							local nx, ny
							if dist < 0.01 then
								nx, ny = 0, 1
							else
								nx, ny = dx / dist, dy / dist
							end
							local push = (minSep - dist) * 0.5
							a._drawX = math.Clamp(a._drawX - nx * push, half + 8 * scale, w - half - 8 * scale)
							a._drawY = math.Clamp(a._drawY - ny * push, 54 * scale, h - padBottom - half - 8 * scale)
							b._drawX = math.Clamp(b._drawX + nx * push, half + 8 * scale, w - half - 8 * scale)
							b._drawY = math.Clamp(b._drawY + ny * push, 54 * scale, h - padBottom - half - 8 * scale)
						end
					end
				end
			end
		end
	end

	-- 2D 槽位节点命中测试与绘制
	local lmx, lmy = self:CursorPos()
	local isCursorIn = self:IsHovered() and not self.DragMode

	local bestSlot = nil
	local bestDist = math.huge
	if isCursorIn and lmy < h - padBottom then
		for _, slot in ipairs(self.CustSlots) do
			if slot._drawX and slot._drawY then
				local dx = lmx - slot._drawX
				local dy = lmy - slot._drawY
				if math.abs(dx) <= half + 4 * scale and math.abs(dy) <= half + 4 * scale then
					local d2 = dx * dx + dy * dy
					if d2 < bestDist then
						bestDist = d2
						bestSlot = slot
					end
				end
			end
		end
	end

	self.HoveredSlotId = bestSlot and bestSlot.id or nil
	self:SetCursor(self.HoveredSlotId and "hand" or (self.DragMode and "sizeall" or "arrow"))

	for _, slot in ipairs(self.CustSlots) do
		if slot._drawX and slot._drawY then
			local px = slot._drawX
			local py = slot._drawY
			local opt = self.SlotSelectedMap[slot.id]
			local isEmpty = not opt or opt.id == "none" or opt.id == "off"
			local isHov = self.HoveredSlotId == slot.id or self.ExternalHoveredSlotId == slot.id
			local isActive = self.ActiveSlotId == slot.id

			local borderCol = (isHov or isActive) and COL_HI or (isEmpty and COL_BORDER_DIM or COL_FG)
			local bgCol = (isHov or isActive) and Color(32, 26, 16, 225) or Color(16, 20, 27, 200)

			-- 若标记被防重叠微调推离原锚点，画一条细引导线指回部件锚点
			if slot._projX and slot._projY then
				local ax = math.Clamp(slot._projX, 4, w - 4)
				local ay = math.Clamp(slot._projY, 4, h - padBottom)
				if (ax - px) * (ax - px) + (ay - py) * (ay - py) > (half * 0.7) ^ 2 then
					surface.SetDrawColor(borderCol.r, borderCol.g, borderCol.b, 140)
					surface.DrawLine(px, py, ax, ay)
					surface.DrawRect(ax - 2, ay - 2, 4, 4)
				end
			end

			surface.SetDrawColor(bgCol)
			surface.DrawRect(px - half, py - half, boxSize, boxSize)

			drawCornerBrackets(px - half, py - half, boxSize, boxSize, math.max(5, math.Round(7 * scale)), borderCol)

			local glyphKind = isEmpty and "none" or (opt and opt.icon or slot.icon)
			drawSlotGlyph(glyphKind, px, py, boxSize * 0.88, (isHov or isActive) and COL_HI or (isEmpty and COL_MUTED or COL_FG))

			if isHov or isActive then
				local slotName = slot.nameKey and resolveLabel(slot.nameKey, slot.displayName) or (slot.displayName or slot.id)
				local optName = opt and resolveLabel(opt.nameKey, opt.id) or ""
				local tagText = optName ~= "" and (slotName .. ": " .. optName) or slotName
				surface.SetFont(FONT_TINY)
				local tw, th = surface.GetTextSize(tagText)
				local pw = tw + 12 * scale
				local ph = th + 6 * scale
				local tx = math.Clamp(px - pw * 0.5, 8 * scale, w - pw - 8 * scale)
				local ty = py + half + 4 * scale

				surface.SetDrawColor(COL_SHADOW)
				surface.DrawRect(tx, ty, pw, ph)
				surface.SetDrawColor(COL_HI)
				surface.DrawRect(tx, ty + ph - 2, pw, 2)
				draw.SimpleText(tagText, FONT_TINY, tx + pw * 0.5, ty + ph * 0.5 - 1, COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			end
		end
	end
end

local viewportRegistered = false
local function ensureViewportRegistered()
	if viewportRegistered then return end
	viewportRegistered = true
	vgui.Register("ZSWeaponCustViewport", VIEWPORT, "DModelPanelEx")
end

-- ============================================================================
-- 4 改造主面板与底栏（ARC9 布局：顶栏名牌 + 3D 视口 + 可展开底部配件栏）
-- ============================================================================

local PANEL = {}

local function createTopButton(parent, text, isToggle, scale)
	local btn = vgui.Create("DButton", parent)
	btn:SetText("")
	btn.m_Label = text
	btn.m_IsToggle = isToggle
	btn.m_Active = false

	surface.SetFont(FONT_TINY)
	local tw = surface.GetTextSize(text)
	btn:SetSize(tw + 18 * scale, 24 * scale)

	btn.Paint = function(me, w, h)
		local hov = me:IsHovered()
		local active = me.m_IsToggle and me.m_Active
		surface.SetDrawColor(active and COL_HI_BG or COL_PANEL_BG)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor((hov or active) and COL_HI or COL_BORDER_DIM)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		if active then
			surface.SetDrawColor(COL_HI)
			surface.DrawRect(0, h - 2, w, 2)
		end
		draw.SimpleText(me.m_Label, FONT_TINY, w * 0.5, h * 0.5, (hov or active) and COL_HI or COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	return btn
end

local function createCardButton(parent, scale, cardW, cardH)
	local btn = vgui.Create("DButton", parent)
	btn:SetText("")
	btn:SetSize(cardW, cardH)
	btn.m_Title = ""
	btn.m_Sub = ""
	btn.m_Icon = "none"
	btn.m_Installed = false
	btn.m_Empty = false
	btn.m_OverrideHov = false

	btn.Paint = function(me, w, h)
		local hov = me:IsHovered() or me.m_OverrideHov
		local labelH = math.Round(24 * scale)
		local sq = h - labelH
		local bgCol = me.m_Empty and COL_CARD_EMPTY or COL_CARD_BG
		local accent = COL_FG

		if me.m_Installed then
			accent = COL_HI
		elseif hov then
			accent = COL_HI
		elseif me.m_Empty then
			accent = COL_MUTED
		end

		-- 主体块
		surface.SetDrawColor(bgCol)
		surface.DrawRect(0, 0, w, sq)

		-- 边框与底部高光条
		surface.SetDrawColor(me.m_Installed and COL_HI or (hov and COL_HI or COL_BORDER_DIM))
		surface.DrawOutlinedRect(0, 0, w, sq, 1)

		-- 底部标签栏
		surface.SetDrawColor(me.m_Installed and Color(40, 30, 14, 240) or COL_SHADOW)
		surface.DrawRect(0, sq, w, labelH)
		surface.SetDrawColor(me.m_Installed and COL_HI or (hov and COL_HI or COL_BORDER_DIM))
		surface.DrawRect(0, h - 2, w, 2)

		-- 图标
		local iconY = me.m_Sub ~= "" and (sq * 0.38) or (sq * 0.48)
		drawSlotGlyph(me.m_Icon, w * 0.5, iconY, math.min(w, sq) * 0.68, accent)

		-- 右上角已装备标识
		if me.m_Installed then
			local bsz = math.Round(6 * scale)
			draw.NoTexture()
			surface.SetDrawColor(COL_HI)
			surface.DrawPoly({
				{ x = w - bsz * 1.7, y = 0 },
				{ x = w, y = 0 },
				{ x = w, y = bsz * 1.7 },
			})
		end

		-- 卡片内子标签（槽位模式下显示当前配件名）
		if me.m_Sub ~= "" then
			draw.SimpleText(me.m_Sub, FONT_TINY, w * 0.5, sq - 9 * scale, me.m_Empty and COL_MUTED or COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end

		draw.SimpleText(me.m_Title, FONT_TINY, w * 0.5, sq + labelH * 0.5 - 1, (me.m_Installed or hov) and COL_HI or COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end

	return btn
end

function PANEL:Init()
	ensureViewportRegistered()

	local scale = BetterScreenScale()
	ensureCustFonts(scale)

	self.CurrentSlots = {}
	self.CurrentState = {}
	self.ActiveSlotId = nil
	self.BottomMode = 0 -- 0=槽位总览, 1=配件选择
	self.InspectMode = false
	self.HoveredOpt = nil
	self.HoveredSlot = nil

	-- 3D 视口铺满底层
	local viewport = vgui.Create("ZSWeaponCustViewport", self)
	viewport:Dock(FILL)
	viewport.OnSlotClicked = function(slotId, isRight)
		if isRight then
			self:ResetSlotToDefault(slotId)
		else
			self:SelectSlot(slotId)
		end
	end
	self.Viewport = viewport

	-- 顶部名牌（武器名称与类副标题）
	local nameplate = vgui.Create("Panel", self)
	nameplate:SetMouseInputEnabled(false)
	nameplate.Paint = function(_, w, h)
		local title = self.WeaponTitle or resolveLabel("cust_no_weapon")
		local sub = self.WeaponSub or ""

		draw.SimpleText(title, FONT_TITLE, w * 0.5 + 1, 5 * scale, COL_SHADOW, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
		draw.SimpleText(title, FONT_TITLE, w * 0.5, 4 * scale, COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
		if sub ~= "" then
			draw.SimpleText(sub, FONT_SUB, w * 0.5 + 1, 31 * scale, COL_SHADOW, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
			draw.SimpleText(sub, FONT_SUB, w * 0.5, 30 * scale, COL_MUTED, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
			surface.SetFont(FONT_SUB)
			local sw = math.max(surface.GetTextSize(sub), 120 * scale)
			surface.SetDrawColor(COL_HI)
			surface.DrawRect(w * 0.5 - sw * 0.5, 48 * scale, sw, 2)
		end
	end
	self.Nameplate = nameplate

	-- 左上工具按钮（复位视角 / 自动旋转 / 强光照明）
	local topLeft = vgui.Create("Panel", self)

	local btnResetCam = createTopButton(topLeft, resolveLabel("cust_btn_reset_cam"), false, scale)
	btnResetCam.DoClick = function()
		surface.PlaySound("buttons/button14.wav")
		self.Viewport:ResetCamera()
	end

	local btnAutoRot = createTopButton(topLeft, resolveLabel("cust_btn_autorotate"), true, scale)
	btnAutoRot.DoClick = function(me)
		surface.PlaySound("buttons/button14.wav")
		me.m_Active = not me.m_Active
		self.Viewport:SetAutoRotate(me.m_Active)
	end

	local btnLight = createTopButton(topLeft, resolveLabel("cust_btn_light"), true, scale)
	btnLight.DoClick = function(me)
		surface.PlaySound("buttons/button14.wav")
		me.m_Active = not me.m_Active
		self.Viewport:SetBrightLight(me.m_Active)
	end

	self.TopLeftBtns = { btnResetCam, btnAutoRot, btnLight }
	self.TopLeft = topLeft

	-- 右上工具按钮（恢复默认）
	local topRight = vgui.Create("Panel", self)
	local btnResetAll = createTopButton(topRight, resolveLabel("cust_btn_reset_all"), false, scale)
	btnResetAll.DoClick = function()
		self:ResetAllAttachments()
	end
	self.BtnResetAll = btnResetAll
	self.TopRight = topRight

	-- 底部 ARC9 面板容器
	local lower = vgui.Create("Panel", self)
	lower.Paint = function(_, w, h)
		local tabH = math.Round(22 * scale)
		local cut = math.Round(6 * scale)
		if self.InspectMode then return end

		-- 底栏主体背景
		surface.SetDrawColor(COL_PANEL_BG)
		surface.DrawRect(0, tabH, w, h - tabH)

		-- 扩展模式下绘制详情/属性分区背景
		if self.BottomMode == 1 then
			local cardsH = self.CardRowH or math.Round(90 * scale)
			local infoY = tabH + cardsH
			local infoH = h - infoY
			surface.SetDrawColor(COL_SHADOW)
			surface.DrawRect(0, infoY, w * 0.56, infoH)
			surface.SetDrawColor(COL_BORDER_DIM)
			surface.DrawRect(0, infoY, w, 1)

			surface.SetDrawColor(COL_PRO_BG)
			surface.DrawRect(w * 0.56 + 2 * scale, infoY + 1, w * 0.44 - 2 * scale, infoH - 1)
			surface.SetDrawColor(COL_PRO)
			surface.DrawRect(w * 0.56 + 2 * scale, infoY + 1, w * 0.44 - 2 * scale, 2)
		end

		-- ARC9 标志性底部橙色高光边线
		surface.SetDrawColor(COL_HI)
		surface.DrawRect(cut, h - 2, w - cut * 2, 2)
	end
	self.LowerPanel = lower

	-- 底栏页签：配件改装 / 检视模式
	local tabCust = vgui.Create("DButton", lower)
	tabCust:SetText("")
	tabCust.Paint = function(me, w, h)
		local active = not self.InspectMode
		local hov = me:IsHovered()
		surface.SetDrawColor(active and COL_HI or COL_PANEL_BG)
		drawCutTabPoly(w, h, math.Round(5 * scale), "left")
		surface.SetDrawColor((active or hov) and COL_HI or COL_BORDER_DIM)
		surface.DrawRect(0, h - 2, w, 2)
		draw.SimpleText(resolveLabel("cust_tab_customize"), FONT_TAB, w * 0.5, h * 0.5 - 1, active and COL_SHADOW or COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	tabCust.DoClick = function()
		surface.PlaySound("buttons/button14.wav")
		self.InspectMode = false
		self.Viewport:SetInspectMode(false)
		self:RebuildBottomBar()
	end
	self.TabCust = tabCust

	local tabInspect = vgui.Create("DButton", lower)
	tabInspect:SetText("")
	tabInspect.Paint = function(me, w, h)
		local active = self.InspectMode
		local hov = me:IsHovered()
		surface.SetDrawColor(active and COL_HI or COL_PANEL_BG)
		drawCutTabPoly(w, h, math.Round(5 * scale), "both")
		surface.SetDrawColor((active or hov) and COL_HI or COL_BORDER_DIM)
		surface.DrawRect(0, h - 2, w, 2)
		draw.SimpleText(resolveLabel("cust_tab_inspect"), FONT_TAB, w * 0.5, h * 0.5 - 1, active and COL_SHADOW or COL_FG, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	tabInspect.DoClick = function()
		surface.PlaySound("buttons/button14.wav")
		self.InspectMode = not self.InspectMode
		self.Viewport:SetInspectMode(self.InspectMode)
		self:RebuildBottomBar()
	end
	self.TabInspect = tabInspect

	-- 卡片滚动画布
	local cardRow = vgui.Create("Panel", lower)
	self.CardRow = cardRow

	-- 底部详情文字面板（仅 Mode 1 显示）
	local infoBar = vgui.Create("Panel", lower)
	infoBar.Paint = function(_, w, h)
		if self.BottomMode ~= 1 or self.InspectMode then return end
		local opt = self.HoveredOpt or self:GetActiveSlotOption()
		if not opt then return end

		local title = resolveLabel(opt.nameKey, opt.id)
		local desc = resolveLabel(opt.descKey, "")

		draw.SimpleText(title, FONT_CARD, 10 * scale, 8 * scale, COL_FG, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		draw.DrawText(desc, FONT_TINY, 10 * scale, 26 * scale, COL_MUTED, TEXT_ALIGN_LEFT)

		-- 右侧状态与正负属性标签（双列排版）
		local rx = w * 0.56 + 12 * scale
		local ry = 8 * scale
		local equippedOpt = self:GetActiveSlotOption()
		local isEq = equippedOpt and equippedOpt.id == opt.id
		local statusTxt = isEq and resolveLabel("cust_state_equipped") or resolveLabel("cust_state_click_equip")
		draw.SimpleText(statusTxt, FONT_CARD, rx, ry, isEq and COL_HI or COL_PRO, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		ry = ry + 18 * scale

		local badges = ZSWeaponCustomize.FormatOptionStats(opt, resolveLabel)
		if opt.magnification and opt.magnification > 1 then
			badges[#badges + 1] = {
				text = string.format(resolveLabel("cust_stat_magnification"), tostring(opt.magnification)),
				isPro = true,
			}
		end
		if opt.silenced == true then
			badges[#badges + 1] = { text = resolveLabel("cust_stat_silenced"), isPro = true }
		elseif opt.silenced == false and opt.unsilencedSound then
			badges[#badges + 1] = { text = resolveLabel("cust_stat_unsilenced"), isPro = false }
		end

		if #badges == 0 then
			draw.SimpleText(resolveLabel("cust_stat_neutral"), FONT_TINY, rx, ry, COL_MUTED, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		else
			local colW = (w * 0.44 - 22 * scale) * 0.5
			local maxRows = 3
			for i, b in ipairs(badges) do
				if i > maxRows * 2 then break end
				local colIdx = math.floor((i - 1) / maxRows)
				local rowIdx = (i - 1) % maxRows
				local tx = rx + colIdx * colW
				local ty = ry + rowIdx * 16 * scale
				draw.SimpleText(b.text, FONT_TINY, tx, ty, b.isPro and COL_PRO or COL_CON, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
			end
		end
	end
	self.InfoBar = infoBar

	-- 最底部操作提示条
	local hints = vgui.Create("Panel", self)
	hints:SetMouseInputEnabled(false)
	hints.Paint = function(_, w, h)
		draw.SimpleText(resolveLabel("cust_hints"), FONT_TINY, w * 0.5, h * 0.5, COL_MUTED, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	self.HintsBar = hints
end

function PANEL:GetActiveSlot()
	for _, slot in ipairs(self.CurrentSlots) do
		if slot.id == self.ActiveSlotId then
			return slot
		end
	end
	return nil
end

function PANEL:GetActiveSlotOption()
	local slot = self:GetActiveSlot()
	if not slot then return nil end
	local selected = ZSWeaponCustomize.ResolveSelectedOptions(self.CurrentSlots, self.CurrentState)
	return selected[slot.id]
end

function PANEL:SelectSlot(slotId)
	surface.PlaySound("buttons/button14.wav")
	self.InspectMode = false
	self.Viewport:SetInspectMode(false)
	self.ActiveSlotId = slotId
	self.Viewport.ActiveSlotId = slotId
	self.BottomMode = 1
	self.HoveredOpt = nil
	self:RebuildBottomBar()
end

function PANEL:SendCustomization(slotId, optionId, resetAll)
	net.Start(NET_MSG.WEAPON_CUSTOMIZE)
		net.WriteBool(resetAll and true or false)
		net.WriteString(slotId or "")
		net.WriteString(optionId or "")
	net.SendToServer()
end

function PANEL:EquipOption(slotId, optionId)
	if not IsValid(self.TargetWeapon) then return end
	if not ZSWeaponCustomize.ValidateChoice(self.TargetWeapon, slotId, optionId) then return end

	surface.PlaySound("weapons/smg1/switch_single.wav")

	self.CurrentState[slotId] = optionId
	self.HoveredOpt = nil
	self.Viewport:ApplyState(self.CurrentState)
	ZSWeaponCustomize.ApplyToWeapon(self.TargetWeapon, self.CurrentState)
	if ZSWeaponCustomize.SaveClientPreset then
		ZSWeaponCustomize.SaveClientPreset(self.TargetWeapon, self.CurrentState)
	end

	self:SendCustomization(slotId, optionId, false)
	self:RebuildBottomBar()
end

function PANEL:ResetSlotToDefault(slotId)
	for _, slot in ipairs(self.CurrentSlots) do
		if slot.id == slotId then
			local defOpt = slot.options[1]
			for _, opt in ipairs(slot.options) do
				if opt.default then
					defOpt = opt
					break
				end
			end
			if defOpt then
				self:EquipOption(slotId, defOpt.id)
			end
			return
		end
	end
end

function PANEL:ResetAllAttachments()
	if not IsValid(self.TargetWeapon) or #self.CurrentSlots == 0 then return end
	surface.PlaySound("buttons/button14.wav")

	self.CurrentState = {}
	self.HoveredOpt = nil
	self.Viewport:ApplyState(self.CurrentState)
	ZSWeaponCustomize.ApplyToWeapon(self.TargetWeapon, self.CurrentState)
	if ZSWeaponCustomize.SaveClientPreset then
		ZSWeaponCustomize.SaveClientPreset(self.TargetWeapon, self.CurrentState)
	end
	self:SendCustomization("", "", true)
	self:RebuildBottomBar()
end

function PANEL:RefreshTarget()
	local wep = IsValid(MySelf) and MySelf:GetActiveWeapon() or nil
	if not IsValid(wep) then
		self.TargetWeapon = nil
		self.WeaponTitle = resolveLabel("cust_no_weapon")
		self.WeaponSub = ""
		self.CurrentSlots = {}
		self.CurrentState = {}
		self.Viewport:LoadWeapon(nil, nil, {}, {})
		self:RebuildBottomBar()
		return
	end

	local cls = wep:GetClass()
	local wtbl = weapons.Get(cls) or wep:GetTable()
	self.TargetWeapon = wep
	self.WeaponTitle = wtbl and wtbl.PrintName or cls
	self.WeaponSub = cls
	self.CurrentSlots = ZSWeaponCustomize.GetSlots(wep)

	local serverRaw = wep:GetNWString("ZS_CustState", "")
	if serverRaw ~= "" then
		self.CurrentState = ZSWeaponCustomize.Deserialize(serverRaw)
		if ZSWeaponCustomize.SaveClientPreset then
			ZSWeaponCustomize.SaveClientPreset(wep, self.CurrentState)
		end
	else
		local saved = ZSWeaponCustomize.LoadClientPreset and ZSWeaponCustomize.LoadClientPreset(wep) or {}
		local validSaved = {}
		for k, v in pairs(saved) do
			if ZSWeaponCustomize.ValidateChoice(wep, k, v) then
				validSaved[k] = v
			end
		end
		self.CurrentState = validSaved
		if next(validSaved) ~= nil then
			ZSWeaponCustomize.ApplyToWeapon(wep, validSaved)
			self:SendCustomization("__batch__", ZSWeaponCustomize.Serialize(validSaved), false)
		end
	end

	self.ActiveSlotId = nil
	self.BottomMode = 0
	self.HoveredOpt = nil
	self.Viewport.ActiveSlotId = nil

	self.Viewport:LoadWeapon(wep, wtbl, self.CurrentSlots, self.CurrentState)
	self:RebuildBottomBar()
end

function PANEL:RebuildBottomBar()
	if not IsValid(self.CardRow) then return end
	self.CardRow:Clear()
	self.Viewport.ExternalHoveredSlotId = nil

	local scale = BetterScreenScale()
	local cardW = math.Round(96 * scale)
	local cardH = math.Round(84 * scale)

	self:InvalidateLayout(true)

	if self.InspectMode or #self.CurrentSlots == 0 then
		self.CardRow:SetVisible(false)
		self.InfoBar:SetVisible(false)
		self.Viewport.BottomOcclusionH = 38 * scale
		return
	end

	self.CardRow:SetVisible(true)
	self.InfoBar:SetVisible(self.BottomMode == 1)

	local cw, ch = self.CardRow:GetSize()
	local scroller = vgui.Create("DHorizontalScroller", self.CardRow)
	scroller:SetOverlap(-4 * scale)

	local startX = 6 * scale
	if self.BottomMode == 1 then
		-- 左侧固定返回按钮
		local backBtn = createCardButton(self.CardRow, scale, cardW, cardH)
		backBtn:SetPos(startX, 2 * scale)
		backBtn.m_Title = resolveLabel("cust_btn_back")
		backBtn.m_Icon = "back"
		backBtn.m_Empty = true
		backBtn.DoClick = function()
			surface.PlaySound("buttons/button14.wav")
			self.BottomMode = 0
			self.ActiveSlotId = nil
			self.HoveredOpt = nil
			self.Viewport.ActiveSlotId = nil
			self.Viewport:ApplyState(self.CurrentState)
			self:RebuildBottomBar()
		end
		startX = startX + cardW + 8 * scale
	end

	scroller:SetPos(startX, 2 * scale)
	scroller:SetSize(math.max(100, cw - startX - 6 * scale), ch - 4 * scale)

	local selected = ZSWeaponCustomize.ResolveSelectedOptions(self.CurrentSlots, self.CurrentState)

	if self.BottomMode == 0 then
		for _, slot in ipairs(self.CurrentSlots) do
			local opt = selected[slot.id]
			local isEmpty = not opt or opt.id == "none" or opt.id == "off"
			local card = createCardButton(scroller, scale, cardW, cardH)
			card.m_Title = slot.nameKey and resolveLabel(slot.nameKey, slot.displayName) or (slot.displayName or slot.id)
			card.m_Sub = opt and resolveLabel(opt.nameKey, opt.id) or ""
			card.m_Icon = isEmpty and "none" or (opt and opt.icon or slot.icon)
			card.m_Installed = not isEmpty
			card.m_Empty = isEmpty
			card.DoClick = function()
				self:SelectSlot(slot.id)
			end
			card.DoRightClick = function()
				self:ResetSlotToDefault(slot.id)
			end
			card.OnCursorEntered = function()
				self.Viewport.ExternalHoveredSlotId = slot.id
			end
			card.OnCursorExited = function()
				if self.Viewport.ExternalHoveredSlotId == slot.id then
					self.Viewport.ExternalHoveredSlotId = nil
				end
			end
			scroller:AddPanel(card)
		end
	else
		local slot = self:GetActiveSlot()
		if slot then
			local eqOpt = selected[slot.id]
			for _, opt in ipairs(slot.options) do
				local isEq = eqOpt and eqOpt.id == opt.id
				local isEmpty = opt.id == "none" or opt.id == "off"
				local card = createCardButton(scroller, scale, cardW, cardH)
				card.m_Title = resolveLabel(opt.nameKey, opt.id)
				card.m_Icon = opt.icon or slot.icon
				card.m_Installed = isEq
				card.m_Empty = isEmpty and not isEq
				card.DoClick = function()
					self:EquipOption(slot.id, opt.id)
				end
				card.OnCursorEntered = function()
					self.HoveredOpt = opt
					local previewState = table.Copy(self.CurrentState)
					previewState[slot.id] = opt.id
					self.Viewport:ApplyState(previewState)
				end
				card.OnCursorExited = function()
					if self.HoveredOpt == opt then
						self.HoveredOpt = nil
						self.Viewport:ApplyState(self.CurrentState)
					end
				end
				scroller:AddPanel(card)
			end
		end
	end

	self.Viewport.BottomOcclusionH = self.LowerPanel:GetTall() + 24 * scale
end

function PANEL:PerformLayout(w, h)
	local scale = BetterScreenScale()
	ensureCustFonts(scale)

	local pad = math.Round(12 * scale)
	local hintsH = math.Round(18 * scale)

	self.Nameplate:SetSize(w, math.Round(54 * scale))
	self.Nameplate:SetPos(0, math.Round(6 * scale))

	-- 左上工具按钮布局
	local lx = 0
	for _, btn in ipairs(self.TopLeftBtns) do
		btn:SetPos(lx, 0)
		lx = lx + btn:GetWide() + math.Round(6 * scale)
	end
	self.TopLeft:SetPos(pad, pad)
	self.TopLeft:SetSize(lx, math.Round(26 * scale))

	-- 右上恢复默认按钮
	self.BtnResetAll:SetPos(0, 0)
	self.TopRight:SetSize(self.BtnResetAll:GetWide(), self.BtnResetAll:GetTall())
	self.TopRight:SetPos(w - pad - self.TopRight:GetWide(), pad)

	-- 底栏尺寸（Mode 1 展开包含 InfoBar）
	local tabH = math.Round(22 * scale)
	local cardRowH = math.Round(90 * scale)
	self.CardRowH = cardRowH
	local infoH = (self.BottomMode == 1 and not self.InspectMode) and math.Round(82 * scale) or 0
	local lowerH = self.InspectMode and tabH or (tabH + cardRowH + infoH)
	local lowerW = w - pad * 2

	self.LowerPanel:SetSize(lowerW, lowerH)
	self.LowerPanel:SetPos(pad, h - hintsH - lowerH - math.Round(4 * scale))

	local tabW = math.Round(108 * scale)
	self.TabCust:SetSize(tabW, tabH)
	self.TabCust:SetPos(0, 0)
	self.TabInspect:SetSize(tabW, tabH)
	self.TabInspect:SetPos(lowerW - tabW, 0)

	self.CardRow:SetPos(0, tabH)
	self.CardRow:SetSize(lowerW, cardRowH)

	self.InfoBar:SetPos(0, tabH + cardRowH)
	self.InfoBar:SetSize(lowerW, infoH)

	self.HintsBar:SetSize(w, hintsH)
	self.HintsBar:SetPos(0, h - hintsH)
end

vgui.Register("ZSWeaponCustomizePanel", PANEL, "Panel")
