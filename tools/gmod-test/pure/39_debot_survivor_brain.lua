-- ============================================================================
-- 39_debot_survivor_brain.lua — 幸存者（人类）机器人 IAUS + HTN 决策脑纯逻辑回归
-- 覆盖：
--   1. 动态小队角色分配（单人/双人有防线/三人以上/工具优先/粘性/关闭开关）
--   2. IAUS 意图评分（撤离 > 风筝 > 救人 > 自奶 > 奶队友 > 修路障 > 补给 > 守点 + 惯性）
--   3. 协同倒地救援（1 人拉人 + 队友掩护 + 残血/贴脸安全中止 + 抢救者切换释放旧锁）
--   4. 真实经济商店决策（本职工具 > 缺弹 > 升级枪械，绝不乱买部署物）
--   5. 保守工兵维修识别（修受损路障与部署物，遵守 4 秒受击冷却）
--   6. 医疗目标选择（自奶阈值、队友低血优先、真人轻度加权、无电池跳过）
--   7. 空间安全（毒气排斥、队友错位、路障内侧安全位）与速度提前量
--
-- 运行：luajit tools/gmod-test/pure/39_debot_survivor_brain.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot"

local failures = 0
local passes = 0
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
ITEMCAT_GUNS = 1
ITEMCAT_TOOLS = 2
ITEMCAT_DEPLOYABLES = 3

local curTime = 100.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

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
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vecMeta)
end

hook = { Add = function() end }
game = {
	GetAmmoName = function(id)
		if id == 1 then return "pistol" end
		if id == 2 then return "smg1" end
		return nil
	end,
}

GAMEMODE = {
	Wave = 2,
	GetWave = function(self) return self.Wave end,
	IsClassicMode = function() return false end,
	HasItemStocks = function() return true end,
	Items = {},
}

D3bot = {
	BotHooksId = "D3bot",
	WorldCache = {
		_cades = {},
		_deps = {},
		GetBarricades = function() return D3bot.WorldCache._cades end,
		GetDeployables = function() return D3bot.WorldCache._deps end,
		GetHumans = function() return {} end,
		GetGasSpawners = function() return {} end,
	},
}

dofile(D3DIR .. "/sv_utility_brain.lua")
dofile(D3DIR .. "/sv_survivor_brain.lua")

local SB = D3bot.SurvivorBrain

local function makeWeapon(cls, clip, maxClip, ammoType, extra)
	local w = {
		_valid = true,
		_cls = cls,
		_clip = clip or 0,
		_maxClip = maxClip or 0,
		_ammoType = ammoType or -1,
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

local function makeBot(id, pos, hp, maxHp, weps, ammoMap, isBot)
	local b = {
		_valid = true,
		_id = id,
		_pos = pos or Vector(0, 0, 0),
		_hp = hp or 100,
		_maxHp = maxHp or 100,
		_weps = weps or {},
		_ammo = ammoMap or {},
		_isBot = isBot ~= false,
		D3bot_Mem = { Volatile = {} },
	}
	function b:EntIndex() return self._id end
	function b:GetPos() return self._pos end
	function b:Alive() return self._hp > 0 end
	function b:Health() return self._hp end
	function b:GetMaxHealth() return self._maxHp end
	function b:Team() return TEAM_SURVIVOR end
	function b:IsBot() return self._isBot end
	function b:GetWeapons() return self._weps end
	function b:GetAmmoCount(t) return self._ammo[t] or 0 end
	function b:HasWeapon(cls)
		for i = 1, #self._weps do
			if self._weps[i]:GetClass() == cls then return true end
		end
		return false
	end
	return b
end

-- ============================================================================
-- 1. Dynamic Squad Role Assignment
-- ============================================================================
do
	local b1 = makeBot(1, Vector(0, 0, 0), 100, 100, {})
	local b2 = makeBot(2, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_hammer") })
	local b3 = makeBot(3, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_medicalkit", 30, 30, 3) })
	local b4 = makeBot(4, Vector(0, 0, 0), 100, 100, {})

	local r1 = SB.AssignRoles({ b1 }, nil, true, true)
	check(r1[1] == SB.ROLES.ASSAULT, "ROLE-1 单人小队默认为 assault")

	local r2_noDef = SB.AssignRoles({ b1, b4 }, nil, false, true)
	check(r2_noDef[1] == SB.ROLES.ASSAULT and r2_noDef[4] == SB.ROLES.ASSAULT,
		"ROLE-2 双人且无防线时均为 assault")

	local r2_def = SB.AssignRoles({ b1, b2 }, nil, true, true)
	check(r2_def[2] == SB.ROLES.ENGINEER and r2_def[1] == SB.ROLES.ASSAULT,
		"ROLE-3 双人且有防线时优先将带锤 Bot 分配为 engineer")

	local r4 = SB.AssignRoles({ b1, b2, b3, b4 }, nil, true, true)
	check(r4[2] == SB.ROLES.ENGINEER and r4[3] == SB.ROLES.MEDIC and r4[1] == SB.ROLES.ASSAULT and r4[4] == SB.ROLES.ASSAULT,
		"ROLE-4 四人小队自适应分配 1 工兵 + 1 医疗 + 2 输出")

	local rOff = SB.AssignRoles({ b1, b2, b3 }, nil, true, false)
	check(rOff[1] == SB.ROLES.ASSAULT and rOff[2] == SB.ROLES.ASSAULT and rOff[3] == SB.ROLES.ASSAULT,
		"ROLE-5 关闭分工开关时全员回退 assault")
end

-- ============================================================================
-- 2. IAUS Intent Scoring
-- ============================================================================
do
	local i1 = SB.EvaluateIntents({ escapeOpen = true, dangerousEnemies = 2, nearestEnemyDist = 150, hpFrac = 0.4 })
	check(i1 == "extract_escape", "INTENT-1 逃生门开启时优先撤离")

	local i2 = SB.EvaluateIntents({ dangerousEnemies = 1, nearestEnemyDist = 140, hpFrac = 0.8, hasRescueTask = true })
	check(i2 == "kite_retreat", "INTENT-2 贴脸威胁时优先风筝撤退")

	local i3 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasRescueTask = true, rescueDist = 260, role = "medic" })
	check(i3 == "rescue_downed", "INTENT-3 安全条件下优先救援倒地队友")

	local i4 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.4, canSelfHeal = true })
	check(i4 == "self_heal", "INTENT-4 无贴脸威胁且残血带包时优先自奶")

	local i5 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasHealAllyTarget = true, healAllyHpFrac = 0.4, healAllyDist = 220, role = "medic" })
	check(i5 == "heal_ally", "INTENT-5 医疗兵安全时优先奶残血队友")

	local i6 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasRepairTarget = true, repairDamageFrac = 0.5, repairDist = 200, role = "engineer" })
	check(i6 == "repair_defense", "INTENT-6 工兵安全时优先维修受损防线")

	local i6b = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasRepairTarget = true, repairDamageFrac = 0.08, repairDist = 120, role = "engineer", waveActive = false, hasSupplyTarget = true, canShopUpgrade = true, supplyDist = 200 })
	check(i6b == "repair_defense", "INTENT-6B 回合休息期间即使只差 8% 血量也继续修满，不被逛商店打断")

	local i6c = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasRepairTarget = true, repairDamageFrac = 0.15, repairDist = 150, role = "assault", waveActive = false })
	check(i6c == "repair_defense", "INTENT-6C 回合休息期间带锤输出兵也会把受损防线修满")

	local i7 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.9, hasSupplyTarget = true, needsAmmo = true, supplyDist = 300 })
	check(i7 == "resupply_shop", "INTENT-7 缺弹且有补给箱时优先补给")

	local i8 = SB.EvaluateIntents({ dangerousEnemies = 0, hpFrac = 0.95 })
	check(i8 == "hold_defense", "INTENT-8 平稳状态下默认 hold_defense")
end

-- ============================================================================
-- 3. Cooperative Rescue Election & Safe Abort
-- ============================================================================
do
	SB.ResetState()
	local downed = makeBot(99, Vector(200, 0, 0), 0, 100, {})
	downed._hp = 10 -- alive in ZSDowned context
	local botNear = makeBot(11, Vector(100, 0, 0), 90, 100, {})
	local botFar = makeBot(12, Vector(500, 0, 0), 90, 100, {})
	local botHurt = makeBot(13, Vector(110, 0, 0), 20, 100, {})

	local mode1, tgt1 = SB.EvaluateRescue(botNear, 0, 0.9, { downed }, { botNear, botFar }, nil)
	check(mode1 == "rescue" and tgt1 == downed, "RESCUE-1 最近健康队友当选唯一救援者")

	local mode2, tgt2 = SB.EvaluateRescue(botFar, 0, 0.9, { downed }, { botNear, botFar }, nil)
	check(mode2 == "cover" and tgt2 == downed, "RESCUE-2 其他附近队友自动转为掩护火力")

	local mode3 = SB.EvaluateRescue(botHurt, 0, 0.2, { downed }, { botHurt }, nil)
	check(mode3 ~= "rescue", "RESCUE-3 血量危急（<30%）时拒绝强行拉人")

	local mode4 = SB.EvaluateRescue(botNear, 1, 0.9, { downed }, { botNear }, nil)
	check(mode4 == "cover", "RESCUE-4 有贴脸威胁时中止拉人改为掩护反击")
	check(SB._RescueClaims[99] == nil, "RESCUE-5 中止救援后释放旧救援锁")
end

-- ============================================================================
-- 4. Real Economy Shop Decisions (No Deployables!)
-- ============================================================================
do
	local items = {
		medkit = { Signature = "medkit", PointShop = true, Category = ITEMCAT_TOOLS, Price = 15, SWEP = "weapon_zs_medicalkit" },
		crphmr = { Signature = "crphmr", PointShop = true, Category = ITEMCAT_TOOLS, Price = 25, SWEP = "weapon_zs_hammer" },
		wrench = { Signature = "wrench", PointShop = true, Category = ITEMCAT_TOOLS, Price = 20, SWEP = "weapon_zs_wrench" },
		ps_pistol = { Signature = "ps_pistol", PointShop = true, Category = 9, Price = 10 },
		smg = { Signature = "smg", PointShop = true, Category = ITEMCAT_GUNS, Price = 40, Tier = 1, SWEP = "weapon_zs_smg" },
		turret = { Signature = "turret", PointShop = true, Category = ITEMCAT_DEPLOYABLES, Price = 50, Tier = 1, SWEP = "weapon_zs_gunturret" },
	}
	GAMEMODE.Items = items

	local medBot = makeBot(21, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_peashooter", 12, 12, 1) }, { [1] = 36 })
	check(SB.ChooseShopPurchase(medBot, "medic", 20, 1, true, false, items) == "medkit",
		"SHOP-1 医疗兵缺医疗包且点数足够时优先买 medkit")

	local engBot = makeBot(22, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_peashooter", 12, 12, 1) }, { [1] = 36 })
	check(SB.ChooseShopPurchase(engBot, "engineer", 30, 1, true, true, items) == "crphmr",
		"SHOP-2 工兵有路障缺锤子时优先买 crphmr")
	check(SB.ChooseShopPurchase(engBot, "engineer", 25, 1, false, true, items) == "wrench",
		"SHOP-3 工兵无路障但有部署物时优先买 wrench")

	local dryBot = makeBot(23, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_peashooter", 4, 12, 1) }, { [1] = 6 })
	check(SB.ChooseShopPurchase(dryBot, "assault", 50, 1, false, false, items) == "ps_pistol",
		"SHOP-4 输出兵缺弹时优先补弹而非乱花钱")

	local richBot = makeBot(24, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_peashooter", 12, 12, 1) }, { [1] = 48 })
	local pick = SB.ChooseShopPurchase(richBot, "assault", 120, 1, false, false, items)
	check(pick == "smg", "SHOP-5 初期只有初始手枪时优先升级主武器，绝不买部署物炮塔")

	-- Real ZS sh_options.lua contracts: Worth starter items (PointShop=nil) vs PointShop ("ps_*") + AmmoType
	local realItems = {
		medkit = { Signature = "medkit", WorthShop = true, Category = ITEMCAT_TOOLS, Price = 40, SWEP = "weapon_zs_medicalkit" },
		ps_medkit = { Signature = "ps_medkit", PointShop = true, Category = ITEMCAT_TOOLS, Price = 15, SWEP = "weapon_zs_medicalkit" },
		crphmr = { Signature = "crphmr", WorthShop = true, Category = ITEMCAT_TOOLS, Price = 40, SWEP = "weapon_zs_hammer" },
		ps_crphmr = { Signature = "ps_crphmr", PointShop = true, Category = ITEMCAT_TOOLS, Price = 25, SWEP = "weapon_zs_hammer" },
		ps_pistolammo = { Signature = "ps_pistolammo", PointShop = true, Category = 2, Price = 5, AmmoType = "pistol", AmmoAmount = 20 },
		ps_25mkit = { Signature = "ps_25mkit", PointShop = true, Category = 2, Price = 8, AmmoType = "Battery", AmmoAmount = 30 },
		ps_skillgun = { Signature = "ps_skillgun", PointShop = true, Category = ITEMCAT_GUNS, Price = 100, Tier = 1, SkillRequirement = 999, SWEP = "weapon_zs_special" },
		ps_t2gun = { Signature = "ps_t2gun", PointShop = true, Category = ITEMCAT_GUNS, Price = 60, Tier = 2, SWEP = "weapon_zs_t2" },
	}
	check(SB.ChooseShopPurchase(medBot, "medic", 20, 1, true, false, realItems) == "ps_medkit",
		"SHOP-6 医疗兵买真实点数商店签名 ps_medkit（绝不误选 Worth 初始项）")
	check(SB.ChooseShopPurchase(engBot, "engineer", 30, 1, true, false, realItems) == "ps_crphmr",
		"SHOP-7 工兵买真实点数商店签名 ps_crphmr")
	check(SB.ChooseShopPurchase(dryBot, "assault", 30, 1, false, false, realItems) == "ps_pistolammo",
		"SHOP-8 弹药按 AmmoType 精确匹配 ps_pistolammo")

	local lowBatMed = makeBot(25, Vector(0, 0, 0), 100, 100, {
		makeWeapon("weapon_zs_peashooter", 12, 12, 1),
		makeWeapon("weapon_zs_medicalkit", 5, 30, 3),
	}, { [1] = 48, [3] = 0 })
	check(SB.ChooseShopPurchase(lowBatMed, "medic", 15, 1, false, false, realItems) == "ps_25mkit",
		"SHOP-9 医疗兵电池告急时按 AmmoType=Battery 买 ps_25mkit")

	check(SB.ChooseShopPurchase(richBot, "assault", 120, 1, false, false, realItems, true) == nil,
		"SHOP-10 过滤未解锁技能武器(SkillRequirement)与波中未解锁高阶武器(Tier=2)")
	check(SB.ChooseShopPurchase(richBot, "assault", 120, 1, false, false, realItems, false) == "ps_t2gun",
		"SHOP-11 回合休息期间按 ZS 规则(wave+1)正确解锁 Tier 2 武器")

	GAMEMODE.LockItemTiers = false
	check(SB.ChooseShopPurchase(richBot, "assault", 120, 1, false, false, realItems, true) == "ps_t2gun",
		"SHOP-14 关闭 LockItemTiers 时按 ZS 原生规则豁免 Tier 锁定")
	GAMEMODE.LockItemTiers = true

	-- Station selection: Arsenal Crate & Uncorrupted Sigil evaluated strictly by distance + safety (never by type)
	local crateFar = { _valid = true, GetClass = function() return "prop_arsenalcrate" end, GetPos = function() return Vector(500, 0, 0) end }
	local sigilNear = { _valid = true, GetClass = function() return "prop_obj_sigil" end, GetPos = function() return Vector(180, 0, 0) end }
	D3bot.WorldCache._deps = { crateFar }
	D3bot.WorldCache.GetSigils = function() return { sigilNear } end
	local shopper = makeBot(26, Vector(0, 0, 0), 100, 100, {})
	local st1 = SB.FindShopStation(shopper, {}, {})
	check(st1 == sigilNear, "SHOP-12 购买站点按距离与安全度统一择优：近处安全印记胜过远处军火箱")

	local zombieAtSigil = { _valid = true, GetPos = function() return Vector(200, 0, 0) end }
	local st2 = SB.FindShopStation(shopper, { zombieAtSigil }, {})
	check(st2 == crateFar, "SHOP-13 近处印记被僵尸包围时自动改选远处安全军火箱")

	-- Resupply cooldown gate
	local rbox = { _valid = true, GetClass = function() return "prop_resupplybox" end, GetPos = function() return Vector(120, 0, 0) end }
	D3bot.WorldCache._deps = { rbox }
	GAMEMODE.Wave = 2
	shopper.NextResupplyUse = curTime + 120
	check(SB.CanUseResupplyBox(shopper, curTime) == false and SB.FindResupplyBox(shopper) == nil,
		"RESUPPLY-1 补给箱冷却中(NextResupplyUse)拒绝寻路罚站")
	shopper.NextResupplyUse = curTime - 1
	check(SB.CanUseResupplyBox(shopper, curTime) == true and SB.FindResupplyBox(shopper) == rbox,
		"RESUPPLY-2 补给箱冷却结束后正常选中最近安全补给箱")
end

-- ============================================================================
-- 5. Conservative Engineer Repair Target Finder
-- ============================================================================
do
	local damagedCade = {
		_valid = true,
		GetPos = function() return Vector(100, 0, 0) end,
		GetBarricadeHealth = function() return 100 end,
		GetMaxBarricadeHealth = function() return 300 end,
		GetBarricadeRepairs = function() return 150 end,
	}
	local fullCade = {
		_valid = true,
		GetPos = function() return Vector(40, 0, 0) end,
		GetBarricadeHealth = function() return 300 end,
		GetMaxBarricadeHealth = function() return 300 end,
		GetBarricadeRepairs = function() return 150 end,
	}
	local recentDep = {
		_valid = true,
		m_LastDamaged = curTime - 1.0, -- damaged 1s ago -> ZS 4s wrench cooldown
		GetPos = function() return Vector(50, 0, 0) end,
		GetObjectHealth = function() return 50 end,
		GetMaxObjectHealth = function() return 200 end,
	}
	local readyDep = {
		_valid = true,
		m_LastDamaged = curTime - 6.0,
		GetPos = function() return Vector(150, 0, 0) end,
		GetObjectHealth = function() return 80 end,
		GetMaxObjectHealth = function() return 200 end,
	}
	D3bot.WorldCache._cades = { fullCade, damagedCade }
	D3bot.WorldCache._deps = { recentDep, readyDep }

	local engHammer = makeBot(31, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_hammer") })
	local tgtC, toolC = SB.FindRepairTarget(engHammer)
	check(tgtC == damagedCade and toolC:GetClass() == "weapon_zs_hammer",
		"ENG-1 仅选择受损且可修的现有路障（跳过满血路障）")

	local engWrench = makeBot(32, Vector(0, 0, 0), 100, 100, { makeWeapon("weapon_zs_wrench") })
	local tgtD, toolD = SB.FindRepairTarget(engWrench)
	check(tgtD == readyDep and toolD:GetClass() == "weapon_zs_wrench",
		"ENG-2 扳手遵守 4 秒受击冷却，仅修已过冷却的部署物")

	engHammer.D3bot_Mem.Volatile.UnreachableRepair = { [damagedCade] = curTime + 10 }
	local tgtBlocked = SB.FindRepairTarget(engHammer)
	check(tgtBlocked == nil, "ENG-3 跳过处于不可达临时黑名单中的路障，防止死循环")
end

-- ============================================================================
-- 6. Medic Heal Target Finder
-- ============================================================================
do
	local medkit = makeWeapon("weapon_zs_medicalkit", 30, 30, 3)
	medkit.GetCombinedPrimaryAmmo = function() return 30 end
	local emptyKit = makeWeapon("weapon_zs_medicalkit", 0, 30, 3)
	emptyKit.GetCombinedPrimaryAmmo = function() return 0 end

	local hurtMed = makeBot(41, Vector(0, 0, 0), 50, 100, { medkit })
	local tSelf, isSelf = SB.FindHealTarget(hurtMed, medkit, { hurtMed })
	check(tSelf == hurtMed and isSelf == true, "MEDIC-1 医疗兵自身<=65%血优先自奶")

	local fullMed = makeBot(42, Vector(0, 0, 0), 100, 100, { medkit })
	local lowBot = makeBot(43, Vector(120, 0, 0), 60, 100, {}, {}, true)
	local lowReal = makeBot(44, Vector(120, 0, 0), 60, 100, {}, {}, false)
	local tAlly, isSelf2 = SB.FindHealTarget(fullMed, medkit, { fullMed, lowBot, lowReal })
	check(tAlly == lowReal and isSelf2 == false, "MEDIC-2 同等血量距离下轻微优先治疗真人玩家")

	local dryMed = makeBot(45, Vector(0, 0, 0), 50, 100, { emptyKit })
	local tDry = SB.FindHealTarget(dryMed, emptyKit, { dryMed, lowReal })
	check(tDry == nil, "MEDIC-3 医疗包电池为空时不发起无效治疗")

	local cdKit = makeWeapon("weapon_zs_medicalkit", 30, 30, 3)
	cdKit.GetCombinedPrimaryAmmo = function() return 30 end
	cdKit.GetNextCharge = function() return curTime + 8.0 end
	local cdMed = makeBot(46, Vector(0, 0, 0), 50, 100, { cdKit })
	check(SB.IsMedkitReady(cdMed, cdKit, curTime) == false and SB.FindHealTarget(cdMed, cdKit, { cdMed, lowReal }) == nil,
		"MEDIC-4 医疗包充能冷却中不锁死医疗意图，自动切回战斗")
end

-- ============================================================================
-- 7. Spatial Safety (Gas Avoidance, Ally Spread, Inner Barricade Anchor)
-- ============================================================================
do
	local gas = { { _valid = true, GetPos = function() return Vector(0, 0, 0) end } }
	local gox, goy = SB.ComputeGasAvoidanceOffset(Vector(100, 0, 0), gas, 220)
	check(gox > 0 and math.abs(goy) < 0.01, "SPACE-1 毒气排斥向量指向远离毒气方向")

	local me = makeBot(51, Vector(0, 0, 0), 100, 100, {})
	local crowd = makeBot(52, Vector(25, 0, 0), 100, 100, {})
	local sox = SB.ComputeAllySpreadOffset(me, { me, crowd })
	check(sox < 0, "SPACE-2 队友过近时产生反向错位偏移避免叠站挡枪线")

	local safeSpot = SB.ComputeSafeBarricadeSpot(Vector(100, 0, 0), Vector(300, 0, 0), 110)
	check(safeSpot.x < 0, "SPACE-3 防线站位选在路障背离僵尸的内侧安全位")

	-- HTN plan lifecycle (Start -> Advance -> finish -> IsExpired -> Abort)
	local htnMem = {}
	local p = SB.HTN.Start(htnMem, "engineer_repair", curTime)
	check(p ~= nil and p.step == "approach_object", "HTN-1 启动 engineer_repair 进入首步 approach_object")
	local step2 = SB.HTN.Advance(htnMem, curTime + 1)
	check(step2 == "apply_repair" and htnMem.SurvHTNPlan.step == "apply_repair",
		"HTN-2 HTN.Advance 正确推进至 apply_repair")
	local stepDone = SB.HTN.Advance(htnMem, curTime + 2)
	check(stepDone == nil and htnMem.SurvHTNPlan == nil, "HTN-3 末步完成后自动清空 HTN 计划")
end

print(string.format("\n39_debot_survivor_brain: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
