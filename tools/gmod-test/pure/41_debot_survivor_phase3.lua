--[[
    幸存者机器人三期纯逻辑回归测试

    游戏内位置：无头本地单测，执行 `luajit tools/gmod-test/pure/41_debot_survivor_phase3.lua`
    文件位置：
        本文件    tools/gmod-test/pure/41_debot_survivor_phase3.lua  经济、重构台、配装、自救、清巢、瞄准与防线断言
        关联      gamemodes/zombiesurvival/gamemode/d3bot/sv_survivor_brain.lua  被测决策脑
                  gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/basics.lua  被测瞄准与枪线原语
                  gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  被测处理器
    常改：
        测试桩构造      makeWeapon / makeBot    测试桩区，L214
        三期断言分段    SHOP3 / REMANTLE / AIM3 断言区，L309
    区域：
        1 GLua 最小桩环境  2 商店与消耗品断言  3 重构台与初始配装断言
        4 倒地自救与清巢断言  5 瞄准/枪线/切枪断言  6 防线分散与智能风筝断言
]]

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot"

local failures = 0
local passes = 0
---@param cond boolean
---@param name string
local function check(cond, name)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. "\n")
	else
		passes = passes + 1
		print("PASS  " .. name)
	end
end

SERVER = true
CLIENT = false
TEAM_UNDEAD = 3
TEAM_SURVIVOR = 4
TEAM_HUMAN = 4
OBS_MODE_NONE = 0
MASK_SHOT_HULL = 1
MASK_SOLID = 2
ITEMCAT_GUNS = 1
ITEMCAT_TOOLS = 2
ITEMCAT_DEPLOYABLES = 3
ITEMCAT_OTHER = 4
ITEMCAT_AMMO = 5

local curTime = 200.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Rand(a, b) return (a + b) * 0.5 end

local vecMeta = {}
vecMeta.__index = vecMeta
function vecMeta:DistToSqr(other)
	local dx = self.x - other.x
	local dy = self.y - other.y
	local dz = self.z - other.z
	return dx * dx + dy * dy + dz * dz
end
function vecMeta:Distance(other)
	return math.sqrt(self:DistToSqr(other))
end
function vecMeta:Length2DSqr()
	return self.x * self.x + self.y * self.y
end
function vecMeta:LengthSqr()
	return self.x * self.x + self.y * self.y + self.z * self.z
end
function vecMeta:Normalize()
	local l = math.sqrt(self:LengthSqr())
	if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
end
function vecMeta:Angle()
	local yaw = math.deg(math.atan2(self.y, self.x))
	local horiz = math.sqrt(self.x * self.x + self.y * self.y)
	local pitch = -math.deg(math.atan2(self.z, horiz))
	return Angle(pitch, yaw, 0)
end
function vecMeta.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vecMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vecMeta.__mul(a, s) return Vector(a.x * s, a.y * s, a.z * s) end

function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vecMeta)
end
function Angle(p, y, r)
	return { p = p or 0, y = y or 0, r = r or 0 }
end
angle_zero = Angle(0, 0, 0)
function LerpVector(t, a, b)
	return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

hook = { Add = function() end }
game = {
	GetAmmoName = function(id)
		if id == 1 then return "pistol" end
		if id == 2 then return "smg1" end
		return nil
	end,
}
util = {
	TraceLine = function() return { Hit = false, Entity = nil } end,
}
player = {
	GetAll = function() return {} end,
}
local ranCommands = {}
concommand = {
	Run = function(pl, cmd, args)
		ranCommands[#ranCommands + 1] = { pl = pl, cmd = cmd, args = args }
	end,
}

ZSDowned = {
	Limit = 3,
	IsDowned = function(pl) return pl and pl._downed == true end,
	GetRescuer = function(pl) return pl and pl._rescuer or nil end,
	GetHealth = function(pl) return pl and pl._downHp or 0 end,
	GetHealthMax = function(pl) return pl and pl._downMaxHp or 50 end,
	GetDownedPos = function(pl) return pl:GetPos() end,
	SelfRevive = function(pl)
		pl.ZSSelfRevives = (pl.ZSSelfRevives or 1) - 1
		pl._downed = false
		pl._selfRevived = true
	end,
}

GAMEMODE = {
	Wave = 1,
	WaveActive = true,
	StartingWorth = 250,
	GetWave = function(self) return self.Wave end,
	GetWaveActive = function(self) return self.WaveActive end,
	IsClassicMode = function() return false end,
	HasItemStocks = function() return true end,
	GetWeaponClassOfQuality = function(_, base, tier)
		return base .. "_q" .. tostring(tier)
	end,
	StartLoadouts = {
		{ "pshtr", "3pcp" },
		{ "curativei", "medkit", "90mkit" },
		{ "junkpack", "12nails", "crphmr" },
		{ "minelayer", "4mines" },
	},
	Items = {},
}

local startingItems = {
	pshtr = { SWEP = "weapon_zs_peashooter" },
	["3pcp"] = { Callback = function(pl) pl._ammo.pistol = (pl._ammo.pistol or 0) + 60 end },
	curativei = { SWEP = "weapon_zs_peashooter" },
	medkit = { SWEP = "weapon_zs_medicalkit" },
	["90mkit"] = { Callback = function(pl) pl._ammo.battery = (pl._ammo.battery or 0) + 90 end },
	junkpack = { SWEP = "weapon_zs_peashooter" },
	["12nails"] = { Callback = function(pl) pl._ammo.gaussenergy = (pl._ammo.gaussenergy or 0) + 12 end },
	crphmr = { SWEP = "weapon_zs_hammer" },
}
function FindStartingItem(id) return startingItems[id] end

weapons = {
	_reg = {
		weapon_zs_smg = { QualityTier = nil, Primary = { Damage = 16, Delay = 0.09, Automatic = true }, ConeMax = 5 },
		weapon_zs_smg_q1 = { QualityTier = 1, BaseQuality = "weapon_zs_smg", Primary = { Damage = 18, Delay = 0.09, Automatic = true } },
		weapon_zs_smg_q3 = { QualityTier = 3, BaseQuality = "weapon_zs_smg", Primary = { Damage = 22, Delay = 0.09, Automatic = true } },
		weapon_zs_peashooter = { Primary = { Damage = 14, Delay = 0.22, Automatic = false }, ConeMax = 3 },
		weapon_zs_swissarmyknife = { IsMelee = true, MeleeDamage = 30, MeleeReach = 65, Primary = { Delay = 0.5 } },
	},
	Get = function(cls) return weapons._reg[cls] end,
	GetStored = function(cls) return weapons._reg[cls] end,
}

D3bot = {
	BotHooksId = "D3bot",
	BotAimAngLerpFactor = 0.5,
	Handlers = {},
	WorldCache = {
		_cades = {},
		_deps = {},
		_humans = {},
		_undead = {},
		_nests = {},
		GetBarricades = function() return D3bot.WorldCache._cades end,
		GetDeployables = function() return D3bot.WorldCache._deps end,
		GetHumans = function() return D3bot.WorldCache._humans end,
		GetUndead = function() return D3bot.WorldCache._undead end,
		GetNests = function() return D3bot.WorldCache._nests end,
		GetPlayers = function() return {} end,
		GetGasSpawners = function() return {} end,
	},
}

dofile(D3DIR .. "/sv_utility_brain.lua")
dofile(D3DIR .. "/sv_survivor_brain.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/survivor_fallback.lua")

local SB = D3bot.SurvivorBrain
local BASICS = D3bot.Basics
local HANDLER = D3bot.Handlers.Survivor_Fallback

---@param cls string
---@param clip number|nil
---@param maxClip number|nil
---@param ammoType number|nil
---@param extra table|nil
---@return table
local function makeWeapon(cls, clip, maxClip, ammoType, extra)
	local w = {
		_valid = true,
		_cls = cls,
		ClassName = cls,
		_clip = clip or 0,
		_maxClip = maxClip or 0,
		_ammoType = ammoType or -1,
		Primary = { Automatic = true, Damage = 16, Delay = 0.1 },
	}
	if extra then
		for k, v in pairs(extra) do w[k] = v end
	end
	function w:GetClass() return self._cls end
	function w:Clip1() return self._clip end
	function w:GetMaxClip1() return self._maxClip end
	function w:GetPrimaryAmmoType() return self._ammoType end
	return w
end

---@param id integer
---@param pos Vector|nil
---@param hp number|nil
---@param maxHp number|nil
---@param weps table|nil
---@param ammoMap table|nil
---@param extra table|nil
---@return table
local function makeBot(id, pos, hp, maxHp, weps, ammoMap, extra)
	local b = {
		_valid = true,
		_id = id,
		_pos = pos or Vector(0, 0, 0),
		_hp = hp or 100,
		_maxHp = maxHp or 100,
		_weps = weps or {},
		_ammo = ammoMap or {},
		_activeWep = weps and weps[1] or nil,
		_team = TEAM_SURVIVOR,
		_isBot = true,
		D3bot_Mem = { Volatile = {}, Angs = Angle(0, 0, 0) },
	}
	if extra then
		for k, v in pairs(extra) do b[k] = v end
	end
	function b:EntIndex() return self._id end
	function b:SteamID64() return "90071996842377216" end
	function b:IsPlayer() return true end
	function b:IsBot() return self._isBot end
	function b:GetPos() return self._pos end
	function b:EyePos() return Vector(self._pos.x, self._pos.y, self._pos.z + (self._eyeZ or 64)) end
	function b:GetShootPos() return self:EyePos() end
	function b:WorldSpaceCenter() return Vector(self._pos.x, self._pos.y, self._pos.z + ((self._eyeZ or 64) * 0.5)) end
	function b:Alive() return self._hp > 0 end
	function b:Health() return self._hp end
	function b:GetMaxHealth() return self._maxHp end
	function b:Team() return self._team end
	function b:GetObserverMode() return OBS_MODE_NONE end
	function b:GetWeapons() return self._weps end
	function b:GetActiveWeapon() return self._activeWep end
	function b:SelectWeapon(cls)
		self._selectedWeapon = cls
		for i = 1, #self._weps do
			if self._weps[i]:GetClass() == cls then
				self._activeWep = self._weps[i]
				break
			end
		end
	end
	function b:GetAmmoCount(t) return self._ammo[t] or 0 end
	function b:HasWeapon(cls)
		for i = 1, #self._weps do
			if self._weps[i]:GetClass() == cls then return true end
		end
		return false
	end
	function b:Give(cls)
		local w = makeWeapon(cls, 15, 15, 1)
		self._weps[#self._weps + 1] = w
		return w
	end
	function b:StripWeapon(cls)
		for i = #self._weps, 1, -1 do
			if self._weps[i]:GetClass() == cls then
				table.remove(self._weps, i)
			end
		end
	end
	function b:NearRemantler() return self._nearRemantler == true end
	function b:D3bot_AngsRotateTo(ang) self.D3bot_Mem.Angs = ang end
	function b:D3bot_IsLookingAt() return true end
	return b
end

-- ============================================================================
-- 1. Shop Scoring Fix & Tactical Consumables (Self-Revive / Grenade)
-- ============================================================================
do
	-- Bug fix regression: previously 0.68 * 0.72 = 0.489 < hold_defense(0.52) even during wave break!
	local intentBreak, scBreak = SB.EvaluateIntents({
		dangerousEnemies = 0, hpFrac = 1.0, waveActive = false,
		hasSupplyTarget = true, canShopUpgrade = true, supplyDist = 420,
	}, "hold_defense", 4.0)
	check(intentBreak == "resupply_shop" and scBreak > 0.64,
		"SHOP3-1 波间休息且可购物时 resupply_shop 明确胜过带惯性的 hold_defense")

	local intentTool = SB.EvaluateIntents({
		dangerousEnemies = 0, hpFrac = 1.0, waveActive = true, nearestEnemyDist = 500,
		hasSupplyTarget = true, canShopUpgrade = true, needsRoleTool = true, supplyDist = 350,
	}, "hold_defense", 4.0)
	check(intentTool == "resupply_shop",
		"SHOP3-2 缺本职核心工具时 resupply_shop 胜过带惯性的 hold_defense")

	local shopItems = {
		ps_smg = { Signature = "ps_smg", PointShop = true, Category = ITEMCAT_GUNS, SWEP = "weapon_zs_smg", Price = 45, Tier = 1 },
		ps_selfrevive = { Signature = "ps_selfrevive", PointShop = true, Category = ITEMCAT_OTHER, Price = 40 },
		ps_grenade = { Signature = "ps_grenade", PointShop = true, Category = ITEMCAT_OTHER, SWEP = "weapon_zs_grenade", Price = 35 },
	}
	local armedBot = makeBot(1, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_smg", 30, 30, 2) }, { [2] = 120 })
	local pickRevive = SB.ChooseShopPurchase(armedBot, SB.ROLES.ASSAULT, 70, 2, true, false, shopItems, true)
	check(pickRevive == "ps_selfrevive", "SHOP3-3 已有非初始主武器且点数宽裕时优先补购 ps_selfrevive")

	armedBot.ZSSelfRevives = 1
	local pickNade = SB.ChooseShopPurchase(armedBot, SB.ROLES.ASSAULT, 90, 2, true, false, shopItems, true)
	check(pickNade == "ps_grenade", "SHOP3-4 已有自救道具且点数>=85、无手雷时选购 ps_grenade")
end

-- ============================================================================
-- 2. Remantler Weapon Upgrade
-- ============================================================================
do
	local rem1 = { _valid = true, _pos = Vector(200, 0, 0), GetClass = function() return "prop_remantler" end, GetPos = function(s) return s._pos end }
	D3bot.WorldCache._deps = { rem1 }
	local swapMock = {
		IsUpgradable = function(wtbl) return (wtbl.QualityTier or 0) < 3 end,
		GetUpgradeCharge = function(_, tier) return tier * 20 end,
	}

	local smg = makeWeapon("weapon_zs_smg", 30, 30, 2)
	local bRich = makeBot(10, Vector(0, 0, 0), 100, 100, { smg }, { scrap = 35 }, { _nearRemantler = true })
	local remEnt, remWep = SB.FindUpgradeTarget(bRich, {}, {}, swapMock)
	check(remEnt == rem1 and remWep == smg, "REMANTLE-1 废料足够且存在安全重构台时选中待升级主武器")

	local bPoor = makeBot(11, Vector(0, 0, 0), 100, 100, { smg }, { scrap = 10 })
	local remNil = SB.FindUpgradeTarget(bPoor, {}, {}, swapMock)
	check(remNil == nil, "REMANTLE-2 废料不足时不发起重构台寻路")

	local maxedWep = makeWeapon("weapon_zs_smg_q3", 30, 30, 2, { QualityTier = 3 })
	local bMaxed = makeBot(12, Vector(0, 0, 0), 100, 100, { maxedWep }, { scrap = 100 })
	check(SB.FindUpgradeTarget(bMaxed, {}, {}, swapMock) == nil, "REMANTLE-2B 已达3档满级武器不再重复升级")

	ranCommands = {}
	local okUpg = SB.TryRemantleUpgrade(bRich, smg)
	check(okUpg and #ranCommands == 1 and ranCommands[1].cmd == "zs_upgrade",
		"REMANTLE-3 靠近重构台时合法切枪并执行 zs_upgrade")
	D3bot.WorldCache._deps = {}
end

-- ============================================================================
-- 3. Per-Bot Worth Starting Loadout (Shared SteamID64 Fix)
-- ============================================================================
do
	local medLoadout = SB.ChooseInitialBotLoadout(SB.ROLES.MEDIC, GAMEMODE.StartLoadouts, true, function() return 1 end)
	check(medLoadout and medLoadout[2] == "medkit", "WORTH-1A 医疗兵优先选带医疗包的原生初始配装")

	local engLoadout = SB.ChooseInitialBotLoadout(SB.ROLES.ENGINEER, GAMEMODE.StartLoadouts, true, function() return 1 end)
	check(engLoadout and engLoadout[3] == "crphmr", "WORTH-1B 工兵有防线时优先选带锤子的原生初始配装")

	local assLoadout = SB.ChooseInitialBotLoadout(SB.ROLES.ASSAULT, GAMEMODE.StartLoadouts, true, function() return 1 end)
	check(assLoadout and assLoadout[1] == "pshtr", "WORTH-1C 输出兵选标准枪械组合并跳过地雷包")

	local botA = makeBot(21, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_fists", 0, 0, -1) })
	local botB = makeBot(22, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_fists", 0, 0, -1) })
	local gA = SB.EnsureBotStartingLoadout(botA, SB.ROLES.MEDIC)
	local gB = SB.EnsureBotStartingLoadout(botB, SB.ROLES.ASSAULT)
	check(gA and gB and botA:HasWeapon("weapon_zs_medicalkit") and botB:HasWeapon("weapon_zs_peashooter"),
		"WORTH-2 两只共享相同 SteamID64 的 Bot 均独立获得合法初始装备，不互相屏蔽")

	local preArmed = makeBot(23, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_smg", 30, 30, 2) })
	check(SB.EnsureBotStartingLoadout(preArmed, SB.ROLES.ASSAULT) == false and #preArmed._weps == 1,
		"WORTH-2B 已有战斗武器（如场景压测发装）时不重复覆盖配装")
end

-- ============================================================================
-- 4. PvE Downed Self-Revive
-- ============================================================================
do
	local db = makeBot(30, Vector(0, 0, 0), 0, 100, {}, {}, { _downed = true, ZSSelfRevives = 0 })
	check(SB.ShouldSelfRevive(db, 0.2, false, 0, 0) == false, "SELFREV-1 无自救次数时绝不触发")

	db.ZSSelfRevives = 1
	check(SB.ShouldSelfRevive(db, 0.2, true, 1, 0) == false, "SELFREV-1B 已有队友正在救援时不浪费自救")
	check(SB.ShouldSelfRevive(db, 0.30, false, 2, 2) == true, "SELFREV-2 虚血<=35% 濒死且无人拉时立刻自救")
	check(SB.ShouldSelfRevive(db, 0.80, false, 0, 1) == true, "SELFREV-3 附近无健康队友且威胁<=1时主动自救")
	check(SB.ShouldSelfRevive(db, 0.80, false, 0, 3) == false, "SELFREV-3B 虚血充裕且被多只僵尸贴脸围殴时暂缓自救")

	db._downHp, db._downMaxHp = 10, 50
	D3bot.WorldCache._humans = {}
	D3bot.WorldCache._undead = {}
	local revived = SB.TryBotSelfRevive(db, curTime + 1.0)
	check(revived and db._selfRevived == true and db.ZSSelfRevives == 0,
		"SELFREV-4 TryBotSelfRevive 合法调用 ZSDowned.SelfRevive 并消耗 1 次自救")
end

-- ============================================================================
-- 5. Flesh Creeper Nest Destruction
-- ============================================================================
do
	local shooter = makeBot(40, Vector(0, 0, 0), 100, 100, {})
	local builtNest = {
		_valid = true, _pos = Vector(300, 0, 0), Destroyed = false,
		GetClass = function() return "prop_creepernest" end,
		GetPos = function(s) return s._pos end,
		WorldSpaceCenter = function(s) return s._pos end,
		GetNestHealth = function() return 120 end,
		GetNestMaxHealth = function() return 200 end,
		GetNestBuilt = function() return true end,
	}
	local unbuiltNest = {
		_valid = true, _pos = Vector(250, 0, 0), Destroyed = false,
		GetClass = function() return "prop_creepernest" end,
		GetPos = function(s) return s._pos end,
		WorldSpaceCenter = function(s) return s._pos end,
		GetNestHealth = function() return 180 end,
		GetNestMaxHealth = function() return 200 end,
		GetNestBuilt = function() return false end,
	}
	local deadNest = {
		_valid = true, _pos = Vector(100, 0, 0), Destroyed = true,
		GetClass = function() return "prop_creepernest" end,
		GetPos = function(s) return s._pos end,
		GetNestHealth = function() return 0 end,
	}

	local picked = SB.FindVisibleCreeperNest(shooter, { deadNest, unbuiltNest, builtNest }, function() return true end, 850)
	check(picked == builtNest, "NEST-1 跳过已毁巢穴并优先摧毁已建成受损血肉巢穴")
	check(HANDLER.IsEnemy(shooter, builtNest) == true and HANDLER.IsEnemy(shooter, deadNest) == false,
		"NEST-2 Survivor_Fallback.IsEnemy 正确识别存活巢穴并过滤已毁巢穴")
end

-- ============================================================================
-- 6. Bone/Low-Profile Aiming, Friendly LOF Avoidance & Secondary Switch
-- ============================================================================
do
	local shooter = makeBot(50, Vector(0, 0, 0), 100, 100, {})
	local crab = makeBot(51, Vector(200, 0, 0), 50, 50, {}, {}, { _team = TEAM_UNDEAD, _eyeZ = 20 })
	local crabAim = BASICS.ComputeAimTargetPos(shooter, crab, nil, shooter.D3bot_Mem)
	check(math.abs(crabAim.z - 10) < 1.0, "AIM3-1 矮小目标（猎头蟹/爬行者）瞄准 WorldSpaceCenter，不打高")

	local zombie = makeBot(52, Vector(400, 0, 0), 100, 100, {}, {}, {
		_team = TEAM_UNDEAD, _eyeZ = 64,
		LookupBone = function(_, name) return name == "ValveBiped.Bip01_Head1" and 6 or -1 end,
		GetBonePosition = function(_, idx) return idx == 6 and Vector(400, 0, 62) or Vector(0, 0, 0) end,
	})
	local sniper = makeWeapon("weapon_zs_hunter", 5, 5, 1, { Scoped = true })
	local headAim = BASICS.ComputeAimTargetPos(shooter, zombie, sniper, shooter.D3bot_Mem)
	check(math.abs(headAim.z - 60) < 0.5, "AIM3-2 开镜狙/精准步枪优先瞄准头部骨骼（微下偏稳中头部）")

	local allyBlocking = makeBot(53, Vector(90, 6, 0), 100, 100, {})
	local allySide = makeBot(54, Vector(90, 90, 0), 100, 100, {})
	local blocked, sx, sy = BASICS.CheckFriendlyFireLine(shooter, shooter:EyePos(), Vector(400, 0, 60), { shooter, allyBlocking })
	check(blocked == true and sy < -0.5, "AIM3-3A 友军位于枪线正前方偏左时拦截开火并向右(远离友军)侧移")

	local notBlocked = BASICS.CheckFriendlyFireLine(shooter, shooter:EyePos(), Vector(400, 0, 60), { shooter, allySide })
	check(notBlocked == false, "AIM3-3B 友军位于侧方安全距离外时不误拦枪线")

	-- Close-range tactical reload abort
	local rifle = makeWeapon("weapon_zs_smg", 5, 30, 2, { Primary = { Automatic = true, Damage = 16, Delay = 0.1 } })
	local cqcShooter = makeBot(55, Vector(0, 0, 0), 100, 100, { rifle }, { [2] = 60 })
	local closeZ = makeBot(56, Vector(150, 0, 0), 100, 100, {}, {}, { _team = TEAM_UNDEAD, _eyeZ = 64 })
	D3bot.WorldCache._humans = { cqcShooter }
	local okShoot, shootActs = BASICS.AimAndShoot(cqcShooter, closeZ, 800, { allowTacticalReload = true })
	check(okShoot and shootActs.Attack == true and not shootActs.Reload,
		"AIM3-4 僵尸突进至 260u 内且弹匣仍有子弹时中止战术换弹直接开火反击")

	-- Secondary loaded gun switch before falling back to melee
	local emptyPrimary = makeWeapon("weapon_zs_smg", 0, 30, 2, { Primary = { Damage = 24, Delay = 0.08, Automatic = true } })
	local loadedSecondary = makeWeapon("weapon_zs_peashooter", 12, 12, 1, { Primary = { Damage = 14, Delay = 0.22, Automatic = false } })
	local knife = makeWeapon("weapon_zs_swissarmyknife", 0, 0, -1, { IsMelee = true, MeleeDamage = 30, MeleeReach = 65 })
	local switchBot = makeBot(57, Vector(0, 0, 0), 100, 100, { emptyPrimary, loadedSecondary, knife }, { [1] = 30, [2] = 60 })
	switchBot.D3bot_Mem.AttackTgtOrNil = makeBot(58, Vector(180, 0, 0), 100, 100, {}, {}, { _team = TEAM_UNDEAD })
	switchBot.D3bot_Mem.nextHeldWeaponUpdate = 0
	switchBot.D3bot_Mem.nextUpdateSurroundingPlayers = curTime + 10
	switchBot.D3bot_Mem.nextUpdateOffshoot = curTime + 10
	switchBot.D3bot_ShouldRecomputePath = function() return false end
	HANDLER.ThinkFunction(switchBot)
	check(switchBot._selectedWeapon == "weapon_zs_peashooter",
		"WEP3-1 主武器弹匣打空且 260u 内遇敌时优先切换满弹副武器而非小刀")
end

-- ============================================================================
-- 7. Multi-Barricade Distribution, Critical Repair Priority & Safe Retreat
-- ============================================================================
do
	local cadeA = {
		_valid = true, _pos = Vector(100, 0, 0),
		GetPos = function(s) return s._pos end,
		NearestPoint = function(s) return s._pos end,
		GetBarricadeHealth = function() return 400 end,
		GetMaxBarricadeHealth = function() return 400 end,
		GetBarricadeRepairs = function() return 100 end,
	}
	local cadeB = {
		_valid = true, _pos = Vector(260, 220, 0),
		GetPos = function(s) return s._pos end,
		NearestPoint = function(s) return s._pos end,
		GetBarricadeHealth = function() return 400 end,
		GetMaxBarricadeHealth = function() return 400 end,
		GetBarricadeRepairs = function() return 100 end,
	}
	local me = makeBot(60, Vector(0, 0, 0), 100, 100, {})
	local a1 = makeBot(61, Vector(110, 10, 0), 100, 100, {})
	local a2 = makeBot(62, Vector(90, -20, 0), 100, 100, {})
	local a3 = makeBot(63, Vector(120, 0, 0), 100, 100, {})
	local pickedCade = SB.PickDefenseBarricade(me, me:GetPos(), { cadeA, cadeB }, { me, a1, a2, a3 }, {}, 6000, nil)
	check(pickedCade == cadeB, "DEF3-1 路障 A 已聚集 3 名队友时，新 Bot 自动分散驻守空位路障 B")

	-- Critical barricade repair (<15% HP) beats closer 50% HP barricade
	local cadeMid = {
		_valid = true, _pos = Vector(120, 0, 0),
		GetPos = function(s) return s._pos end,
		NearestPoint = function(s) return s._pos end,
		GetBarricadeHealth = function() return 200 end,
		GetMaxBarricadeHealth = function() return 400 end,
		GetBarricadeRepairs = function() return 200 end,
	}
	local cadeCrit = {
		_valid = true, _pos = Vector(360, 0, 0),
		GetPos = function(s) return s._pos end,
		NearestPoint = function(s) return s._pos end,
		GetBarricadeHealth = function() return 40 end,
		GetMaxBarricadeHealth = function() return 400 end,
		GetBarricadeRepairs = function() return 360 end,
	}
	D3bot.WorldCache._cades = { cadeMid, cadeCrit }
	local eng = makeBot(64, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_hammer") })
	local repEnt = SB.FindRepairTarget(eng)
	check(repEnt == cadeCrit, "DEF3-2 濒危路障（10% 血量）优先于更近但半血路障获得工兵抢修")

	-- Safe Recast-friendly retreat point away from zombie cluster & gas
	local zFront = makeBot(65, Vector(120, 0, 0), 100, 100, {}, {}, { _team = TEAM_UNDEAD })
	local gas = { _valid = true, GetPos = function() return Vector(-260, -10, 0) end }
	local retreatPt = SB.ComputeSafeRetreatPoint(Vector(0, 0, 0), { zFront }, Vector(-400, 200, 0), { gas }, 320)
	check(retreatPt ~= nil and retreatPt.x < -150 and retreatPt.y > 20,
		"KITE3-1 智能撤退点背离僵尸、偏向友方防线锚点并自动绕开毒气云")
end

print(string.format("\n41_debot_survivor_phase3: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
