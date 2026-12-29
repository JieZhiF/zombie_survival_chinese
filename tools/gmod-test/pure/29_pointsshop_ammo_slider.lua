-- ============================================================================
-- 29_pointsshop_ammo_slider.lua — 商店 Worth 化与弹药滑动条按量换算购买单测
-- 覆盖：取消十倍/五倍固定包、GM:GetAmmoItemPurchaseInfo 单发比例换算与防刷护栏、
--       zs_pointsshopbuy 服务端点数/废料按数目扣费、parsenal.lua 卡片滑动条
--       拖动更新与查看器弹药滑动条双向同步。
--
-- 运行：
--     luajit tools/gmod-test/pure/29_pointsshop_ammo_slider.lua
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

-- ---- 最小 GMod 运行时桩 ----
math.Clamp = math.Clamp or function(val, low, high)
	if val < low then return low end
	if val > high then return high end
	return val
end
math.Round = math.Round or function(val, idp)
	local mult = 10 ^ (idp or 0)
	return math.floor(val * mult + 0.5) / mult
end

function Color(r, g, b, a) return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 } end
color_white = Color(255, 255, 255, 255)
COLOR_WHITE = color_white
COLOR_GRAY = Color(180, 180, 180, 255)
COLOR_RED = Color(255, 40, 40, 255)
COLOR_GREEN = Color(40, 255, 40, 255)
COLOR_YELLOW = Color(255, 255, 0, 255)
BOX_TOP = 0
BOX_FRONT = 1
TEXT_ALIGN_LEFT = 0
TEXT_ALIGN_CENTER = 1
TEXT_ALIGN_RIGHT = 2
HUD_PRINTTALK = 3
TEAM_HUMAN = 4
MOUSE_LEFT = 107

function Vector(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
function IsValid(obj) return type(obj) == "table" and obj._valid == true end
function RealTime() return 0 end
function CurTime() return 0 end
function ScrW() return 1920 end
function ScrH() return 1080 end
function BetterScreenScale() return 1 end
function CreateMaterial(name, shader, params) return { _name = name } end
function CreateClientConVar(_, val)
	local num = tonumber(val) or 0
	return {
		GetBool = function() return num ~= 0 end,
		GetInt = function() return math.floor(num) end,
		GetFloat = function() return num end,
		GetString = function() return tostring(val or "") end,
	}
end
CreateConVar = CreateClientConVar
function RegisterClientConVar() end
cvars = { AddChangeCallback = function() end }
table.ToAssoc = function(tbl)
	local res = {}
	for _, v in ipairs(tbl) do res[v] = true end
	return res
end

local hookHandlers = {}
hook = {
	Add = function(ev, name, fn)
		hookHandlers[ev] = hookHandlers[ev] or {}
		hookHandlers[ev][name] = fn
	end,
	Remove = function(ev, name)
		if hookHandlers[ev] then hookHandlers[ev][name] = nil end
	end,
	Run = function(ev, ...)
		if hookHandlers[ev] then
			for _, fn in pairs(hookHandlers[ev]) do fn(...) end
		end
	end,
}
timer = { Simple = function() end }

local translations = {
	arsenal_ammo_entry = "%s x %d",
	ammo_type_pistol = "手枪弹药",
	ammo_type_shotgun = "霰弹枪弹药",
	ammo_type_smg = "冲锋枪弹药",
	ammo_type_rifle = "步枪弹药",
	ammo_type_bolts = "弩箭",
	ammo_type_assault = "突击步枪弹药",
	ammo_type_pulse = "脉冲弹药",
	ammo_type_explosive = "爆炸物",
	ammo_type_chemical = "化学试剂",
	ammo_type_scrap = "废料",
	ammo_type_medpower = "医疗包能量",
	ammo_type_nail = "钉子",
	arsenal_Points = " 点数",
	arsenal_Scrap = " 零件",
	arsenal_Purchase = "购买",
	arsenal_Ammo = "弹药",
	arsenal_PointsShopTitle = "点数商店",
	arsenal_PointsShopSubtitle = "副标题",
	arsenal_WorthMenu = "Worth",
	arsenal_PointsToSpend = "可用点数: ",
	Option_AlwaysQuickBuy = "快速购买",
	arsenal_itemcat_Guns = "枪械",
	arsenal_itemcat_Ammo = "弹药",
	arsenal_itemcat_Melee = "近战",
	arsenal_itemcat_Tools = "工具",
	arsenal_itemcat_Deployables = "可部署物",
	arsenal_itemcat_Trinkets = "饰品",
	arsenal_itemcat_Other = "其他",
}
translate = {
	Get = function(k) return translations[k] or k end,
	Format = function(k, ...) return string.format(translations[k] or k, ...) end,
	ClientGet = function(_, k) return translations[k] or k end,
	ClientFormat = function(_, k, ...) return string.format(translations[k] or k, ...) end,
}

GM = {
	WeaponStatBarVals = {},
	SpeedToText = {},
	AmmoNames = { ["ar2"] = "突击步枪弹药", ["pistol"] = "手枪弹药" },
	AmmoIcons = { ["ar2"] = "ammo_ar2", ["pistol"] = "ammo_pistol" },
	ItemCategoryIcons = {},
	ZSInventoryItemData = {},
	Skills = {},
	ArsenalCrateCommission = 0,
	LockItemTiers = false,
	IsClassicMode = function() return false end,
	HasItemStocks = function() return true end,
	AddItemStocks = function() end,
	GetItemStocks = function() return 5 end,
	SendUISound = function() end,
	PointsToScrap = function(_, points) return points / (70 / 32) end,
	ScrapToPoints = function(_, scrap) return scrap * (70 / 32) end,
	StatTracking = { IncreaseElementKV = function() end },
	GetWave = function() return 1 end,
	GetNumberOfWaves = function() return 6 end,
	GetWaveActive = function() return true end,
	GetWaveStart = function() return 0 end,
	GetWaveEnd = function() return 100 end,
}
GAMEMODE = GM
gamemode = { Call = function() return true end }

function FindItem(id)
	return GAMEMODE.Items[id]
end

local hmIds = {
	"HM_MOSTZOMBIESKILLED", "HM_MOSTDAMAGETOUNDEAD", "HM_MOSTHEADSHOTS", "HM_PACIFIST",
	"HM_MOSTHELPFUL", "HM_LASTHUMAN", "HM_OUTLANDER", "HM_GOODDOCTOR", "HM_HANDYMAN",
	"HM_SCARECROW", "HM_MOSTBRAINSEATEN", "HM_MOSTDAMAGETOHUMANS", "HM_LASTBITE",
	"HM_USEFULTOOPPOSITE", "HM_STUPID", "HM_SALESMAN", "HM_WAREHOUSE", "HM_DEFENCEDMG",
	"HM_STRENGTHDMG", "HM_BARRICADEDESTROYER", "HM_NESTDESTROYER", "HM_NESTMASTER",
}
for i, k in ipairs(hmIds) do _G[k] = i end
player_manager = { AllValidModels = function() return {} end }
table.HasValue = function(t, val)
	for _, v in pairs(t) do if v == val then return true end end
	return false
end
FCVAR_REPLICATED = 1
FCVAR_ARCHIVE = 2
FCVAR_NOTIFY = 4
function Sound(s) return s end

GM.AmmoToPurchaseNames = {
	["pistol"] = "pistolammo",
	["buckshot"] = "shotgunammo",
	["smg1"] = "smgammo",
	["ar2"] = "assaultrifleammo",
	["357"] = "rifleammo",
	["pulse"] = "pulseammo",
	["XBowBolt"] = "crossbowammo",
	["impactmine"] = "impactmine",
	["chemical"] = "chemical",
}

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/sh_options.lua")
if hookHandlers.Initialize and hookHandlers.Initialize.LoadAmmoItems then
	hookHandlers.Initialize.LoadAmmoItems()
end

-- 1) 取消十倍/五倍弹药，保留 12 类基础弹药并附带滑动条元数据
local expectedBase = {
	"ps_pistolammo", "ps_shotgunammo", "ps_smgammo", "ps_rifleammo",
	"ps_crossbowammo", "ps_assaultrifleammo", "ps_pulseammo", "ps_impactmine",
	"ps_chemical", "ps_scrap", "ps_25mkit", "ps_nail",
}
local bannedBulk = {
	"ps_pistolammo_x10", "ps_shotgunammo_x10", "ps_smgammo_x10", "ps_rifleammo_x10",
	"ps_crossbowammo_x10", "ps_assaultrifleammo_x10", "ps_pulseammo_x10", "ps_impactmine_x10",
	"ps_chemical_x10", "ps_scrap_x5", "ps_nail_x5", "ps_25mkit_x10",
}

local allBulkRemoved = true
for _, sig in ipairs(bannedBulk) do
	if FindItem(sig) then
		allBulkRemoved = false
		break
	end
end
check(allBulkRemoved, "已取消所有 _x10 / _x5 固定倍包弹药项")

local allBaseReady = true
for _, sig in ipairs(expectedBase) do
	local it = FindItem(sig)
	if not it or not it.AmmoAmount or it.MaxPurchaseAmount ~= it.AmmoAmount * 20 then
		allBaseReady = false
		break
	end
end
check(allBaseReady, "12 种基础弹药项均含 AmmoAmount 与 MaxPurchaseAmount=20x 元数据")

-- 2) GM:GetAmmoItemPurchaseInfo 单发价格换算、单调性与畸形参数防刷校验
local pistolItem = FindItem("ps_pistolammo")
local q1, c1, n1 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 20, 1, false)
check(q1 == 20 and c1 == 5 and n1 == "手枪弹药 x 20", "默认数量 20 发手枪弹药 = 5 点数")

local q2, c2, n2 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 100, 1, false)
check(q2 == 100 and c2 == 25 and n2 == "手枪弹药 x 100", "拖动至 100 发手枪弹药换算 = 25 点数")

local q3, c3 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 1, 1, false)
check(q3 == 1 and c3 == 1, "单发 1 颗手枪弹药向上取整 >= 1 点数，防零点白嫖")

local q4, c4 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 40, 0.9, false)
check(q4 == 40 and c4 == 9, "应用 ArsenalDiscount 0.9 折扣后 40 发手枪弹药 = 9 点数")

local mkitItem = FindItem("ps_25mkit")
local q5, c5 = GAMEMODE:GetAmmoItemPurchaseInfo(mkitItem, 60, 1, true)
check(q5 == 60 and c5 == math.ceil(GAMEMODE:PointsToScrap(16)), "废料模式 60 点医疗能量正确按 PointsToScrap(16) 向上取整")

local monotonic = true
local prevCost = 0
for amt = 1, pistolItem.MaxPurchaseAmount do
	local _, cc = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, amt, 1, false)
	if cc < prevCost or cc < 1 then
		monotonic = false
		break
	end
	prevCost = cc
end
check(monotonic, "1..400 全区间价格严格单调非减且 >= 1")

local qBad1, cBad1 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 0/0, 1, false)
local qBad2, cBad2 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, 99999, 1, false)
local qBad3, cBad3 = GAMEMODE:GetAmmoItemPurchaseInfo(pistolItem, -50, 1, false)
check(qBad1 == 20 and cBad1 == 5 and qBad2 == 400 and cBad2 == 100 and qBad3 == 1 and cBad3 == 1,
	"NaN / 超上限 / 负数请求均被安全钳制到合法区间 [1, 400]")

-- 3) 服务端 zs_pointsshopbuy 按自定义子弹数目扣费与发弹
local concommands = {}
concommand = {
	Add = function(name, fn) concommands[name] = fn end,
}
NET_MSG = { UI_SOUND = "ui_sound", COMMISSION = "commission" }
net = { Start = function() end, WriteUInt = function() end, WriteEntity = function() end, WriteFloat = function() end, Send = function() end }

do
	local prevServer = SERVER
	SERVER = true
	dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/sv_input_guard.lua")
	SERVER = prevServer
end
dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/sv_concommands.lua")
check(type(concommands.zs_pointsshopbuy) == "function", "已加载 zs_pointsshopbuy 服务端指令")

local function makePlayer(pts, scrap)
	local pl = {
		_valid = true,
		_points = pts or 0,
		_ammo = { scrap = scrap or 0 },
		_msgs = {},
		IsValid = function(self) return self._valid end,
		IsPlayer = function() return true end,
		IsBot = function() return false end,
		IsConnected = function() return true end,
		IsValidLivingHuman = function() return true end,
		IsSkillActive = function() return false end,
		NearArsenalCrate = function() return true end,
		NearRemantler = function() return true end,
		NearestArsenalCrateOwnedByOther = function() return nil end,
		NearestRemantler = function() return nil end,
		GetPoints = function(self) return self._points end,
		TakePoints = function(self, n) self._points = self._points - n end,
		GetAmmoCount = function(self, t) return self._ammo[t] or 0 end,
		RemoveAmmo = function(self, n, t) self._ammo[t] = (self._ammo[t] or 0) - n end,
		GiveAmmo = function(self, n, t) self._ammo[t] = (self._ammo[t] or 0) + n end,
		CenterNotify = function() end,
		PrintTranslatedMessage = function(self, _, key, name, cost)
			self._msgs[#self._msgs + 1] = { key = key, name = name, cost = cost }
		end,
	}
	return pl
end

local p1 = makePlayer(100, 0)
concommands.zs_pointsshopbuy(p1, "zs_pointsshopbuy", { "ps_pistolammo", "points", "100" })
check(p1:GetAmmoCount("pistol") == 100 and p1:GetPoints() == 75 and p1._msgs[1].name == "手枪弹药 x 100" and p1._msgs[1].cost == 25,
	"服务端点数购买 100 发手枪弹药正确扣除 25 点数并提示新数量")

local p2 = makePlayer(0, 20)
concommands.zs_pointsshopbuy(p2, "zs_pointsshopbuy", { "ps_25mkit", "scrap", "60" })
local expectedScrapCost = math.ceil(GAMEMODE:PointsToScrap(16))
check(p2:GetAmmoCount("Battery") == 60 and p2:GetAmmoCount("scrap") == 20 - expectedScrapCost,
	"服务端废料购买 60 点医疗能量正确按比例扣废料")

local p3 = makePlayer(50, 0)
concommands.zs_pointsshopbuy(p3, "zs_pointsshopbuy", { "ps_smgammo" })
check(p3:GetAmmoCount("smg1") == 45 and p3:GetPoints() == 45,
	"缺省数目兼容：单参数调用默认按基础包 45 发扣 5 点数")

local p4 = makePlayer(10, 0)
concommands.zs_pointsshopbuy(p4, "zs_pointsshopbuy", { "ps_pistolammo", "points", "100" })
check(p4:GetAmmoCount("pistol") == 0 and p4:GetPoints() == 10,
	"点数不足购买指定数目弹药时拦截扣费与发弹")

-- 4) parsenal.lua 卡片滑动条、价格/文案实时刷新、查看器同步与 Worth 布局集成
local sentCommands = {}
function RunConsoleCommand(...)
	sentCommands[#sentCommands + 1] = { ... }
end

surface = {
	CreateFont = function() end,
	SetFont = function() end,
	GetTextSize = function(txt) return #(txt or "") * 6, 14 end,
	SetDrawColor = function() end,
	DrawRect = function() end,
	DrawTexturedRect = function() end,
}
draw = {
	RoundedBox = function() end,
	RoundedBoxEx = function() end,
	SimpleText = function() end,
}
killicon = {
	Get = function() return { "icon16/bullet.png", color_white } end,
}
render = { GetLightColor = function() return Vector(1, 1, 1) end }

local function makePanelStub(cls)
	local p
	p = {
		_valid = true,
		_cls = cls,
		_visible = true,
		_text = "",
		_col = color_white,
		_w = 120,
		_h = 30,
		_x = 0,
		_y = 0,
		_min = 0,
		_max = 100,
		_val = 0,
		_children = {},
		IsValid = function(self) return self._valid end,
		SetVisible = function(self, b) self._visible = b end,
		IsVisible = function(self) return self._visible end,
		SetPos = function(self, x, y) self._x, self._y = x, y end,
		GetPos = function(self) return self._x, self._y end,
		SetSize = function(self, w, h) self._w, self._h = w, h end,
		GetSize = function(self) return self._w, self._h end,
		SetWide = function(self, w) self._w = w end,
		GetWide = function(self) return self._w end,
		SetTall = function(self, h) self._h = h end,
		GetTall = function(self) return self._h end,
		SetWidth = function(self, w) self._w = w end,
		SetText = function(self, t) self._text = t or "" end,
		GetText = function(self) return self._text end,
		SetTextColor = function(self, c) self._col = c end,
		GetTextColor = function(self) return self._col end,
		SetFont = function() end,
		SetWrap = function() end,
		SetMultiline = function() end,
		SetAutoStretchVertical = function() end,
		SetContentAlignment = function() end,
		SetTextInset = function() end,
		SetZPos = function() end,
		SetAlpha = function() end,
		SetTooltip = function() end,
		SetMouseInputEnabled = function() end,
		SetKeyboardInputEnabled = function() end,
		SetPaintBackground = function() end,
		SetBackgroundColor = function() end,
		SetDirectionalLight = function() end,
		SetImage = function() end,
		SetImageColor = function() end,
		SetItemID = function() end,
		SetModel = function() end,
		SetWeaponModel = function() end,
		AutoCam = function() end,
		Center = function() end,
		CenterHorizontal = function() end,
		MoveBelow = function() end,
		MoveRightOf = function() end,
		AlignRight = function() end,
		AlignTop = function() end,
		AlignBottom = function() end,
		Dock = function() end,
		SizeToContents = function(self) self._w = math.max(20, #self._text * 6) end,
		PerformLayout = function() end,
		InvalidateLayout = function() end,
		GetParent = function(self) return self._parent end,
		GetChildren = function(self) return self._children end,
		Remove = function(self) self._valid = false end,
		-- DNumSlider 模拟方法
		SetMin = function(self, m) self._min = m end,
		SetMax = function(self, m) self._max = m end,
		SetDecimals = function() end,
		SetDefaultValue = function(self, d) self._default = d end,
		SetValue = function(self, v)
			self._val = math.Clamp(tonumber(v) or 0, self._min, self._max)
			if self.OnValueChanged then self:OnValueChanged(self._val) end
		end,
		GetValue = function(self) return self._val end,
	}
	if cls == "DNumSlider" then
		p.Label = makePanelStub("DLabel")
		p.TextArea = makePanelStub("DTextEntry")
		p.Slider = makePanelStub("DSlider")
		p.Slider.Knob = makePanelStub("DButton")
	end
	return p
end

local createdModels = 0
vgui = {
	Register = function() end,
	Create = function(cls, parent)
		if cls == "DModelPanel" or cls == "DModelPanelEx" then
			createdModels = createdModels + 1
		end
		local p = makePanelStub(cls)
		if parent and parent._children then
			p._parent = parent
			parent._children[#parent._children + 1] = p
		end
		return p
	end,
}
function EasyLabel(parent, txt)
	local lbl = makePanelStub("DLabel")
	lbl:SetText(txt or "")
	if parent and parent._children then
		lbl._parent = parent
		parent._children[#parent._children + 1] = lbl
	end
	return lbl
end
function EasyButton() return makePanelStub("DButton") end

MySelf = makePlayer(10, 0)
MySelf.HasInventoryItem = function() return false end
MySelf.ArsenalDiscount = 1

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/vgui/parsenal.lua")

-- 创建模拟商店框架与查看器（Worth 同款 MENU_POINTSHOP）
local shopFrame = makePanelStub("DFrame")
shopFrame:SetSize(1280, 900)
local topspace = makePanelStub("DPanel")
topspace:SetSize(1260, 44)
topspace:SetPos(8, 8)
local bottomspace = makePanelStub("DPanel")
bottomspace:SetSize(1260, 24)
bottomspace:SetPos(8, 860)
local propSheet = makePanelStub("DPropertySheet")
propSheet:SetSize(840, 800)

GM:CreateItemInfoViewer(shopFrame, propSheet, topspace, bottomspace, MENU_POINTSHOP, 384, 30)
local viewer = shopFrame.Viewer
check(viewer.IconDisplay ~= nil and viewer.ModelPanel ~= nil and viewer.m_AmmoSlider ~= nil and type(viewer.Paint) == "function",
	"MENU_POINTSHOP 查看器启用 Worth 样式、3D/2D 双容器与底部弹药滑动条")

local grid = makePanelStub("DGrid")
grid.GetColWide = function() return 410 end
grid.AddItem = function(self, item)
	item._parent = self
	self._children[#self._children + 1] = item
end

GAMEMODE.ArsenalInterface = { _valid = true, IsValid = function() return true end, Viewer = viewer }
GAMEMODE.ArsenalAmmoCards = {}

-- 测试弹药购买卡片滑动条 + 价格换算 + 买不起变红 + 点击购入
createdModels = 0
local pistolCard = GM:AddShopItem(grid, 101, FindItem("ps_pistolammo"))
check(createdModels == 0, "弹药卡片不创建任何 3D 模型预览")
check(pistolCard.AmmoSlider ~= nil and pistolCard.PurchaseAmount == 20, "弹药卡片内嵌滑动条且默认数量为 20")
check(pistolCard.NameLabel:GetText() == "手枪弹药 x 20" and pistolCard.PriceLabel:GetText() == "5 点数",
	"弹药卡片初始显示 20 发 / 5 点数")
check(pistolCard.NameLabel:GetTextColor() == COLOR_WHITE, "10 点数足以买 20 发（5 点数），卡片文字为白色")

-- 玩家只有 10 点数，将滑动条拖到 100 发（需要 25 点数）
pistolCard.AmmoSlider:SetValue(100)
check(pistolCard.PurchaseAmount == 100, "滑动条拖动后更新 PurchaseAmount 为 100")
check(pistolCard.NameLabel:GetText() == "手枪弹药 x 100" and pistolCard.PriceLabel:GetText() == "25 点数",
	"滑动条拖动到 100 后购买卡片同步更新为 手枪弹药 x 100 / 25 点数")
check(pistolCard.NameLabel:GetTextColor() == COLOR_RED and pistolCard.PriceLabel:GetTextColor() == COLOR_RED and pistolCard.AmmoSlider.m_CantAfford == true,
	"超出可用点数时卡片名称、价格变红并标记滑动条买不起")

-- 拖满 20 倍上限（400 发 = 100 点数）
pistolCard.AmmoSlider:SetValue(400)
check(pistolCard.PurchaseAmount == 400 and pistolCard.PriceLabel:GetText() == "100 点数",
	"滑动条支持拉满 20 倍上限（400 发 / 100 点数）")

pistolCard.AmmoSlider:SetValue(40)
check(pistolCard.PriceLabel:GetText() == "10 点数" and pistolCard.NameLabel:GetTextColor() == COLOR_WHITE,
	"拖回 40 发（10 点数 <= 可用 10 点数）时卡片恢复白色可买状态")

sentCommands = {}
pistolCard:DoClick()
check(#sentCommands == 1 and sentCommands[1][1] == "zs_pointsshopbuy" and sentCommands[1][2] == "ps_pistolammo"
	and sentCommands[1][3] == "points" and sentCommands[1][4] == "40",
	"点击弹药卡片按滑动条选定数目 40 发送购买指令")

-- 测试拆解台（废料模式）弹药卡片滑动条
local scrapAmmoCard = GM:AddShopItem(grid, 102, FindItem("ps_25mkit"), false, true)
scrapAmmoCard.AmmoSlider:SetValue(60)
check(scrapAmmoCard.PriceLabel:GetText() == expectedScrapCost .. " 零件" and scrapAmmoCard.NameLabel:GetText() == "医疗包能量 x 60",
	"废料商店弹药卡片拖动滑动条实时换算为零件价格")

sentCommands = {}
scrapAmmoCard:DoClick()
check(#sentCommands == 1 and sentCommands[1][2] == "ps_25mkit" and sentCommands[1][3] == "scrap" and sentCommands[1][4] == "60",
	"点击废料弹药卡片发送 scrap 与数目 60")

-- 测试步枪卡片选中后查看器弹药滑动条初始化与双向同步卡片
local arCard = GM:AddShopItem(grid, 103, FindItem("ps_assaultrifleammo"))
weapons = {
	Get = function(cls)
		if cls == "weapon_zs_m4" then
			return { PrintName = "M4", Description = "AR", WorldModel = "models/w_m4.mdl", Primary = { Ammo = "ar2" } }
		end
	end,
}
GAMEMODE.AlwaysQuickBuy = false
local gunShopItem = { Signature = "ps_m4", Category = ITEMCAT_GUNS, Price = 150, Worth = 150, SWEP = "weapon_zs_m4" }
local gunCard = GM:AddShopItem(grid, 104, gunShopItem)
MySelf._points = 200
gunCard:DoClick()
check(viewer.m_AmmoSlider:IsVisible() == true and viewer.m_AmmoL:GetText() == "弹药 x45" and viewer.m_AmmoPrice:GetText() == "5 点数",
	"选中步枪后查看器显示实际弹药价格（5 点数而非旧硬编码 9 点数）与滑动条")

viewer.m_AmmoSlider:SetValue(90)
check(viewer.m_AmmoL:GetText() == "弹药 x90" and viewer.m_AmmoPrice:GetText() == "10 点数",
	"拖动查看器弹药滑动条至 90 后查看器文案与价格同步更新为 10 点数")
check(arCard.PurchaseAmount == 90 and arCard.NameLabel:GetText() == "突击步枪弹药 x 90" and arCard.PriceLabel:GetText() == "10 点数",
	"查看器滑动条改动双向同步更新弹药Tab中的购买卡片")

sentCommands = {}
viewer.m_AmmoB:DoClick()
check(#sentCommands == 1 and sentCommands[1][2] == "ps_assaultrifleammo" and sentCommands[1][3] == "points" and sentCommands[1][4] == "90",
	"点击查看器弹药按钮按 90 发发送购买指令")

if failures > 0 then
	print(string.format("[FAIL] 共 %d 项失败", failures))
	os.exit(1)
end
print("[OK] 全部商店 Worth 化与弹药滑动条单测通过")
