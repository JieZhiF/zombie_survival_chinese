-- ============================================================================
-- 28_welement_preview.lua — 商店与初始商店第三人称 WElements 武器预览单测
-- 覆盖：WElements / WElementsFromView 解析、ShowWorldModel 隐藏与兜底回退、
--       骨骼缺失逐级回退、联合包围盒与居中旋转枢轴、ClientsideModel 释放、
--       以及 parsenal.lua（商店 / 初始商店）详情查看器分支切换。
--
-- 运行：
--     luajit tools/gmod-test/pure/28_welement_preview.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local ROOT = here .. "/../../.."

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

local function near(a, b, eps)
	return math.abs(a - b) <= (eps or 1e-5)
end

-- ---- 轻量级 GMod 向量/角度/矩阵/渲染/VGUI 桩 ----
local vec_mt, ang_mt, mat_mt

local function makeVec(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vec_mt)
end

local function makeAng(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, ang_mt)
end

local function makeMat()
	return setmetatable({ tx = 0, ty = 0, tz = 0, ap = 0, ay = 0, ar = 0, sx = 1, sy = 1, sz = 1 }, mat_mt)
end

local function rotVecYaw(v, yawDeg)
	local rad = math.rad(yawDeg or 0)
	local c, s = math.cos(rad), math.sin(rad)
	return makeVec(v.x * c - v.y * s, v.x * s + v.y * c, v.z)
end

vec_mt = {
	__index = {
		Distance = function(self, other)
			local dx, dy, dz = self.x - other.x, self.y - other.y, self.z - other.z
			return math.sqrt(dx * dx + dy * dy + dz * dz)
		end,
		Rotate = function(self, ang)
			local r = rotVecYaw(self, ang.y)
			self.x, self.y, self.z = r.x, r.y, r.z
		end,
	},
	__add = function(a, b) return makeVec(a.x + b.x, a.y + b.y, a.z + b.z) end,
	__sub = function(a, b) return makeVec(a.x - b.x, a.y - b.y, a.z - b.z) end,
	__unm = function(a) return makeVec(-a.x, -a.y, -a.z) end,
	__mul = function(a, b)
		if type(a) == "number" then return makeVec(a * b.x, a * b.y, a * b.z) end
		if type(b) == "number" then return makeVec(a.x * b, a.y * b, a.z * b) end
		return makeVec(a.x * b.x, a.y * b.y, a.z * b.z)
	end,
}

ang_mt = {
	__index = {
		Forward = function(self) return rotVecYaw(makeVec(1, 0, 0), self.y) end,
		Right = function(self) return rotVecYaw(makeVec(0, -1, 0), self.y) end,
		Up = function(self) return makeVec(0, 0, 1) end,
		RotateAroundAxis = function(self, axis, deg)
			if axis and math.abs(axis.z) > 0.9 then
				self.y = self.y + deg
			elseif axis and math.abs(axis.y) > 0.9 then
				self.p = self.p + deg
			else
				self.r = self.r + deg
			end
		end,
	}
}

mat_mt = {
	__index = {
		Identity = function(self) self.sx, self.sy, self.sz = 1, 1, 1 end,
		Scale = function(self, v) self.sx, self.sy, self.sz = v.x, v.y, v.z end,
		GetTranslation = function(self) return makeVec(self.tx, self.ty, self.tz) end,
		GetAngles = function(self) return makeAng(self.ap, self.ay, self.ar) end,
	}
}

function Vector(x, y, z) return makeVec(x, y, z) end
function Angle(p, y, r) return makeAng(p, y, r) end
function Matrix() return makeMat() end
function Color(r, g, b, a) return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 } end
color_white = Color(255, 255, 255, 255)
COLOR_WHITE = color_white
COLOR_GRAY = Color(180, 180, 180, 255)
BOX_TOP = 0
BOX_FRONT = 1
RENDER_GROUP_OPAQUE_ENTITY = 7
RENDERGROUP_OTHER = 13

function isvector(v) return type(v) == "table" and getmetatable(v) == vec_mt end
function isangle(v) return type(v) == "table" and getmetatable(v) == ang_mt end

function LocalToWorld(lpos, lang, wpos, wang)
	local r = rotVecYaw(lpos, wang.y)
	return makeVec(wpos.x + r.x, wpos.y + r.y, wpos.z + r.z), makeAng(lang.p, wang.y + lang.y, lang.r)
end

function IsValid(obj)
	return type(obj) == "table" and obj._valid == true
end

function RealTime() return 0 end
function CurTime() return 0 end
function BetterScreenScale() return 1 end

local existingFiles = {
	["models/weapons/w_smg.mdl"] = true,
	["models/htfovichi/invpistol.mdl"] = true,
	["models/props/part_a.mdl"] = true,
	["models/props/part_b.mdl"] = true,
	["models/props/axe.mdl"] = true,
}

local modelBounds = {
	["models/weapons/w_smg.mdl"] = { makeVec(-5, -2, -3), makeVec(15, 2, 5) },
	["models/htfovichi/invpistol.mdl"] = { makeVec(-1, -1, -1), makeVec(1, 1, 1) },
	["models/props/part_a.mdl"] = { makeVec(-2, -2, -2), makeVec(10, 2, 2) },
	["models/props/part_b.mdl"] = { makeVec(-1, -1, -1), makeVec(4, 1, 1) },
	["models/props/axe.mdl"] = { makeVec(-2, -1, -8), makeVec(2, 1, 8) },
}

local modelBones = {
	["models/weapons/w_smg.mdl"] = {
		["ValveBiped.Bip01_R_Hand"] = { pos = makeVec(2, 0, 0), ang = makeAng(0, 0, 0) },
	},
	["models/htfovichi/invpistol.mdl"] = {
		["ValveBiped.Bip01_R_Hand"] = { pos = makeVec(0, 0, 0), ang = makeAng(0, 0, 0) },
	},
	["models/props/axe.mdl"] = {},
}

file = {
	Exists = function(path, _) return existingFiles[path] == true end,
}

local activeModels = {}
local drawCalls = {}

function ClientsideModel(mdl, _)
	if not mdl or mdl == "" then return nil end
	local obj = {
		_valid = true,
		_model = mdl,
		_pos = makeVec(0, 0, 0),
		_ang = makeAng(0, 0, 0),
		_mat = "",
		_skin = 0,
		_bgs = {},
		Remove = function(self)
			self._valid = false
			activeModels[self] = nil
		end,
		SetNoDraw = function() end,
		LookupSequence = function() return -1 end,
		ResetSequence = function() end,
		SetPos = function(self, p) self._pos = p end,
		GetPos = function(self) return self._pos end,
		SetAngles = function(self, a) self._ang = a end,
		GetAngles = function(self) return self._ang end,
		SetMaterial = function(self, m) self._mat = m end,
		GetMaterial = function(self) return self._mat end,
		SetSkin = function(self, s) self._skin = s end,
		GetSkin = function(self) return self._skin end,
		SetBodygroup = function(self, k, v) self._bgs[k] = v end,
		GetBodygroup = function(self, k) return self._bgs[k] or 0 end,
		EnableMatrix = function(self, _, m) self._scaleMat = m end,
		InvalidateBoneCache = function() end,
		SetupBones = function() end,
		LookupBone = function(self, name)
			local bm = modelBones[self._model]
			if bm and bm[name] then return name end
			return nil
		end,
		GetBoneMatrix = function(self, bone)
			local bm = modelBones[self._model]
			if not bm or not bm[bone] then return nil end
			local mat = makeMat()
			local b = bm[bone]
			local wpos = self._pos + rotVecYaw(b.pos, self._ang.y)
			mat.tx, mat.ty, mat.tz = wpos.x, wpos.y, wpos.z
			mat.ap, mat.ay, mat.ar = b.ang.p, self._ang.y + b.ang.y, b.ang.r
			return mat
		end,
		LookupAttachment = function() return 0 end,
		GetRenderBounds = function(self)
			local b = modelBounds[self._model]
			return b[1], b[2]
		end,
		DrawModel = function(self)
			drawCalls[#drawCalls + 1] = self._model
		end,
	}
	activeModels[obj] = true
	return obj
end

surface = {
	GetScissorRect = function() return false, 0, 0, 0, 0 end,
}

render = {
	ClearDepth = function() end,
	SetScissorRect = function() end,
	SetColorModulation = function() end,
	SetBlend = function() end,
	SetMaterial = function() end,
	DrawSprite = function() end,
}

local registeredPanels = {}

local function makePanelStub(cls)
	local def = registeredPanels[cls]
	local p = {
		_valid = true,
		_visible = true,
		_alpha = 255,
		_col = color_white,
		_children = {},
		SetVisible = function(self, b) self._visible = b end,
		IsVisible = function(self) return self._visible end,
		SetPos = function(self, x, y) self._x, self._y = x, y end,
		GetPos = function(self) return self._x or 0, self._y or 0 end,
		SetSize = function(self, w, h) self._w, self._h = w, h end,
		GetSize = function(self) return self._w or 100, self._h or 100 end,
		SetWide = function(self, w) self._w = w end,
		GetWide = function(self) return self._w or 100 end,
		SetTall = function(self, h) self._h = h end,
		GetTall = function(self) return self._h or 100 end,
		Dock = function() end,
		AlignTop = function() end,
		AlignRight = function() end,
		CenterHorizontal = function() end,
		MoveBelow = function() end,
		MoveRightOf = function() end,
		SetBackgroundColor = function() end,
		SetPaintBackground = function() end,
		SetFont = function() end,
		SetText = function() end,
		SetTextColor = function() end,
		SetWrap = function() end,
		SetMultiline = function() end,
		SetAutoStretchVertical = function() end,
		SetContentAlignment = function() end,
		SetTextInset = function() end,
		SetZPos = function() end,
		SetImage = function() end,
		SetImageColor = function() end,
		SizeToContents = function() end,
		SetWidth = function(self, w) self._w = w end,
		Center = function() end,
		SetItemID = function() end,
		SetAlpha = function(self, a) self._alpha = a end,
		SetTooltip = function() end,
		SetMouseInputEnabled = function() end,
		SetDirectionalLight = function() end,
		PerformLayout = function() end,
		GetColor = function(self) return self._col end,
		GetAlpha = function(self) return self._alpha end,
		SetCamPos = function(self, v) self._camPos = v end,
		SetLookAt = function(self, v) self._lookAt = v end,
		PreDrawModel = function() return true end,
		PostDrawModel = function() end,
		RunAnimation = function() end,
		Remove = function(self)
			self._valid = false
			if self.OnRemove then self:OnRemove() end
		end,
	}
	if def then
		for k, v in pairs(def) do
			p[k] = v
		end
	end
	return p
end

vgui = {
	Register = function(name, tbl, base)
		registeredPanels[name] = tbl
	end,
	Create = function(cls, parent)
		local p = makePanelStub(cls)
		if parent and parent._children then
			parent._children[#parent._children + 1] = p
		end
		return p
	end,
}

function EasyLabel(parent)
	return makePanelStub("DLabel")
end

-- 加载 ZSKit（sh_elements.lua）与 DModelPanelEx
SWEP = {}
dofile(ROOT .. "/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_elements.lua")
dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/vgui/dmodelpanelex.lua")

check(type(registeredPanels.DModelPanelEx) == "table", "DModelPanelEx 已注册")

-- 1) 直接 WElements 且 ShowWorldModel = false（隐藏底模 + 联合包围盒 + 居中枢轴）
local panel = vgui.Create("DModelPanelEx")
local srcWep = {
	WorldModel = "models/htfovichi/invpistol.mdl",
	ShowWorldModel = false,
	WElements = {
		["main"] = {
			type = "Model",
			model = "models/props/part_a.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "",
			pos = makeVec(20, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			color = Color(200, 100, 50, 255),
			material = "metal2",
			skin = 1,
		},
		["child"] = {
			type = "Model",
			model = "models/props/part_b.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "main",
			pos = makeVec(10, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(-1, 1, 1), -- 负缩放护栏
			color = Color(255, 255, 255, 255),
			material = "",
			skin = 0,
		},
		["hidden"] = {
			type = "Model",
			model = "models/props/part_b.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "",
			pos = makeVec(100, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			active = false,
		},
	},
}

panel:SetWeaponModel(srcWep, makeVec(1.15, 0.75, 0.5))
check(panel.ShowBaseModel == false, "ShowWorldModel=false 时隐藏占位底模")
check(panel.WElements["main"].modelEnt ~= nil, "主挂件 ClientsideModel 已创建")
check(panel.WElements["child"].modelEnt ~= nil, "子挂件 ClientsideModel 已创建")
check(panel.WElements["hidden"].modelEnt == nil, "active=false 挂件跳过建模")
check(srcWep.WElements["main"].modelEnt == nil, "不污染原始 SWEP.WElements 表")
check(panel.WElements["main"].modelEnt:GetMaterial() == "metal2", "挂件材质同步成功")
check(panel.WElements["main"].modelEnt:GetSkin() == 1, "挂件皮肤同步成功")

local bmins, bmaxs = panel:GetPreviewBounds()
check(bmins ~= nil and bmaxs ~= nil, "联合包围盒已计算")
check(bmins.x < bmaxs.x and bmins.y < bmaxs.y and bmins.z < bmaxs.z, "含负缩放时包围盒 mins < maxs 仍成立")
check(near(panel._lookAt.x, 0) and near(panel._lookAt.y, 0) and near(panel._lookAt.z, 0), "CenterPivot 将 LookAt 置为视觉中心 (0,0,0)")
check(panel._camPos:Distance(makeVec(0, 0, 0)) > 15, "相机距离按联合包围盒推远（不再对 tiny invpistol 贴脸）")

drawCalls = {}
panel:LayoutEntity(panel.Entity)
panel:DrawModel()
check(#drawCalls == 2, "ShowWorldModel=false 时仅绘制 2 个可见 WElement 模型，不绘制 invpistol 底模")

-- 2) WElementsFromView 派生优先级（即使存在 inherited 空 WElements = {}）
local m4Wep = {
	WorldModel = "models/htfovichi/invpistol.mdl",
	ShowWorldModel = false,
	WElements = {},
	VElements = {
		["body"] = {
			type = "Model",
			model = "models/props/part_a.mdl",
			bone = "v_weapon.m4_Parent",
			rel = "",
			pos = makeVec(0, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			color = Color(255, 255, 255, 255),
			material = "",
			skin = 0,
		},
		["v_only"] = {
			type = "Model",
			model = "models/props/part_b.mdl",
			bone = "v_weapon.m4_Parent",
			rel = "",
			pos = makeVec(0, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			color = Color(255, 255, 255, 255),
		},
	},
	WElementsFromView = {
		Bone = "ValveBiped.Bip01_R_Hand",
		Skip = { ["v_only"] = true },
		["body"] = { pos = makeVec(12, 0, -4) },
	},
}
panel:SetWeaponModel(m4Wep)
check(panel.WElements ~= nil and panel.WElements["body"] ~= nil, "存在空 WElements={} 时仍正确从 WElementsFromView 派生")
check(panel.WElements["v_only"] == nil, "WElementsFromView.Skip 排除仅视模元素")
check(panel.WElements["body"].bone == "ValveBiped.Bip01_R_Hand", "WElementsFromView.Bone 统一目标骨生效")
check(near(panel.WElements["body"].pos.x, 12), "WElementsFromView 逐元位置覆盖生效")

-- 3) 缺失骨骼（道具底模 / 双持左手骨）回退与 ShowWorldModel=false 全部失效兜底
local axeWep = {
	WorldModel = "models/props/axe.mdl",
	ShowWorldModel = false,
	WElements = {
		["base"] = {
			type = "Model",
			model = "models/props/axe.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "",
			pos = makeVec(3, 1, -4),
			angle = makeAng(0, 0, 90),
			size = makeVec(1, 1, 1),
			color = Color(255, 255, 255, 255),
		},
		["left"] = {
			type = "Model",
			model = "models/props/part_b.mdl",
			bone = "ValveBiped.Bip01_L_Hand",
			rel = "",
			pos = makeVec(5, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			color = Color(255, 255, 255, 255),
		},
	},
}
panel:SetWeaponModel(axeWep)
local posR = panel:GetWElementBoneOrientation(panel.Entity, panel.WElements, panel.WElements["base"])
local posL = panel:GetWElementBoneOrientation(panel.Entity, panel.WElements, panel.WElements["left"])
check(posR ~= nil and posL ~= nil, "底模无 R_Hand/L_Hand 骨骼时回退到实体原点坐标不丢失部件")

local missingMdlWep = {
	WorldModel = "models/props/axe.mdl",
	ShowWorldModel = false,
	WElements = {
		["bad"] = {
			type = "Model",
			model = "models/does_not_exist.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "",
			pos = makeVec(0, 0, 0),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
		},
	},
}
panel:SetWeaponModel(missingMdlWep)
check(panel.ShowBaseModel == true, "ShowWorldModel=false 且无有效挂件模型时回退显示底模")

-- 4) ShowWorldModel=true 时底模 + 挂件一起绘制，销毁时全部释放 ClientsideModel
local smgWep = {
	WorldModel = "models/weapons/w_smg.mdl",
	WElements = {
		["scope"] = {
			type = "Model",
			model = "models/props/part_b.mdl",
			bone = "ValveBiped.Bip01_R_Hand",
			rel = "",
			pos = makeVec(5, 0, 3),
			angle = makeAng(0, 0, 0),
			size = makeVec(1, 1, 1),
			color = Color(255, 255, 255, 255),
		},
	},
}
panel:SetWeaponModel(smgWep)
drawCalls = {}
panel:DrawModel()
check(#drawCalls == 2 and drawCalls[1] == "models/weapons/w_smg.mdl" and drawCalls[2] == "models/props/part_b.mdl",
	"ShowWorldModel 默认 true 时先画底模再画 WElements")

panel:Remove()
local remaining = 0
for _ in pairs(activeModels) do remaining = remaining + 1 end
check(remaining == 0, "面板 Remove 后零残留 ClientsideModel")

-- 5) parsenal.lua（商店 + 初始商店查看器分支集成）
GM = {
	ZSInventoryItemData = {
		["comp_wire"] = { PrintName = "Wire", Description = "Craft part" },
	},
	AmmoNames = {},
	WeaponStatBarVals = {},
	SpeedToText = {},
	HasPurchaseableAmmo = function() return false end,
}
GAMEMODE = GM
hook = { Add = function() end }
timer = { Simple = function() end }
killicon = {
	Get = function(name)
		if name == "weapon_zs_craftables" or name == "default" then
			return { "zombiesurvival/killicons/craft", color_white }
		end
		return nil
	end,
}
local function nop() end
surface.CreateFont = nop
surface.SetFont = nop
surface.GetTextSize = function() return 10, 10 end
translate = { Get = function(k) return k end }
ITEMCAT_GUNS = 1
ITEMCAT_TRINKETS = 6
ITEMCAT_AMMO = 2

function CreateMaterial(name, shader, params)
	return { _name = name, _shader = shader, _params = params }
end

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/vgui/parsenal.lua")

-- 模拟 MENU_WORTH（传入 style）创建同时含 IconDisplay 与 ModelPanel 的查看器
local worthViewer = makePanelStub("DPanel")
worthViewer:SetSize(320, 600)
worthViewer.m_Title = makePanelStub("DLabel")
worthViewer.m_Desc = makePanelStub("DLabel")
worthViewer.m_AmmoType = makePanelStub("DLabel")
worthViewer.m_AmmoIcon = makePanelStub("DImage")
GM:CreateItemViewerGenericElems(worthViewer, {
	titleFont = "ZSHUDFontTiny",
	titleColor = COLOR_WHITE,
	iconW = 0.96,
	iconH = 300,
	iconGap = 12,
	statRowH = 24,
	barTall = 8,
	separator = false,
})
check(worthViewer.IconDisplay ~= nil and worthViewer.ModelPanel ~= nil, "MENU_WORTH 查看器同时拥有 IconDisplay 与 ModelPanel")

-- 悬停武器：显示 3D ModelPanel（含 WElements），隐藏 IconDisplay
GM:SupplyItemViewerDetail(worthViewer, {
	PrintName = "M4",
	Description = "Rifle",
	WorldModel = m4Wep.WorldModel,
	ShowWorldModel = m4Wep.ShowWorldModel,
	VElements = m4Wep.VElements,
	WElementsFromView = m4Wep.WElementsFromView,
}, { Category = ITEMCAT_GUNS, SWEP = "weapon_zs_m4" })
check(worthViewer.ModelPanel:IsVisible() == true and worthViewer.IconDisplay:IsVisible() == false,
	"初始商店查看武器时启用 3D ModelPanel 并隐藏 2D IconDisplay")
check(worthViewer.ModelPanel.WElements ~= nil and worthViewer.ModelPanel.WElements["body"] ~= nil,
	"初始商店查看器成功挂载 WElements 模型")

-- 悬停合成材料：清理 ModelPanel 并切回 IconDisplay
GM:SupplyItemViewerDetail(worthViewer, GM.ZSInventoryItemData["comp_wire"], { Category = ITEMCAT_TRINKETS, SWEP = "comp_wire" })
check(worthViewer.ModelPanel:IsVisible() == false and worthViewer.IconDisplay:IsVisible() == true,
	"初始商店查看非武器材料时隐藏 ModelPanel 并切回 IconDisplay")
check(worthViewer.ModelPanel.Entity == nil and worthViewer.ModelPanel.WElements == nil,
	"切回 IconDisplay 时释放先前的武器与挂件模型")

-- 切回 IconDisplay 后释放先前模型
worthViewer.ModelPanel:Remove()
local leftover = 0
for _ in pairs(activeModels) do leftover = leftover + 1 end
check(leftover == 0, "切离武器预览并销毁后无残留 ClientsideModel")

-- 6) MENU_POINTSHOP（无 style）且购买卡片不创建 3D 模型预览
local shopViewer = makePanelStub("DPanel")
shopViewer:SetSize(320, 600)
shopViewer.m_Title = makePanelStub("DLabel")
shopViewer.m_Desc = makePanelStub("DLabel")
shopViewer.m_AmmoType = makePanelStub("DLabel")
shopViewer.m_AmmoIcon = makePanelStub("DImage")
GM:CreateItemViewerGenericElems(shopViewer, nil)
check(shopViewer.IconDisplay == nil and shopViewer.ModelPanel ~= nil, "MENU_POINTSHOP 查看器仅使用 3D ModelPanel")

GM:SupplyItemViewerDetail(shopViewer, m4Wep, { Category = ITEMCAT_GUNS, SWEP = "weapon_zs_m4" })
check(shopViewer.m_VBG:IsVisible() == true and shopViewer.ModelPanel.WElements ~= nil,
	"积分商店查看器成功渲染 WElementsFromView 第三人称模型")

check(GM.AttachItemModelPreview == nil, "已移除购买卡片 3D 模型预览入口")

local createdModelPanels = 0
local origVguiCreate = vgui.Create
vgui.Create = function(cls, parent)
	if cls == "DModelPanel" or cls == "DModelPanelEx" then
		createdModelPanels = createdModelPanels + 1
	end
	return origVguiCreate(cls, parent)
end

local dummyList = { AddItem = function() end }
GM.PointsToScrap = function(_, p) return p end
MySelf = { HasInventoryItem = function() return false end }
GAMEMODE.Skills = {}
GM:AddShopItem(dummyList, 1, {
	Signature = "test_m4",
	Name = "M4",
	Category = ITEMCAT_GUNS,
	Price = 100,
	SWEP = "weapon_zs_m4",
	Model = "models/htfovichi/invpistol.mdl",
})
vgui.Create = origVguiCreate
check(createdModelPanels == 0, "AddShopItem 购买卡片无 killicon 时也不创建 3D 模型预览")

shopViewer.ModelPanel:Remove()
local finalLeftover = 0
for _ in pairs(activeModels) do finalLeftover = finalLeftover + 1 end
check(finalLeftover == 0, "全部查看器销毁后零残留 ClientsideModel")

if failures > 0 then
	print(string.format("[FAIL] 共 %d 项失败", failures))
	os.exit(1)
end
print("[OK] 全部 WElements 武器预览单测通过")
