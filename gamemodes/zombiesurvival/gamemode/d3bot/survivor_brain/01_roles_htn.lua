--[[
    幸存者决策脑子模块 01：常量、工具识别、动态分工与轻量 HTN

    游戏内位置：由 `d3bot/sv_survivor_brain.lua` 按固定顺序装载
    文件位置：
        本文件    d3bot/survivor_brain/01_roles_htn.lua  常量、工具识别、小队角色分配、HTN 计划
        关联      d3bot/sv_survivor_brain.lua            门面与子模块装载器
                  d3bot/survivor_brain/02_support.lua    威胁评分、救援/自救与医疗/维修
                  d3bot/survivor_brain/05_think.lua      IAUS 意图与运行时 Think 入口
    常改：
        角色常量        SB.ROLES          常量区，L78
        小队角色分配    SB.AssignRoles    角色分配区，L207
        HTN 计划定义    HTN.Plans         HTN 区，L342
    区域：
        1 曲线与内部共享工具  2 常量与工具识别  3 小队动态分工  4 轻量 HTN 计划
]]

D3bot.SurvivorBrain = D3bot.SurvivorBrain or {}
local SB = D3bot.SurvivorBrain
SB._Internal = SB._Internal or {}

local mathMin = math.min
local mathMax = math.max
local mathSqrt = math.sqrt
local mathFloor = math.floor

-- Local fallback curves in case pure-logic tests load this file without sv_utility_brain.lua
local function clamp01(x)
	if x <= 0 then return 0 end
	if x >= 1 then return 1 end
	return x
end

local function getCurves()
	local ub = D3bot.UtilityBrain
	if ub and ub.Curves then
		return ub.Curves
	end
	return {
		Clamp01 = clamp01,
		Linear = function(x, slope, offset)
			return clamp01((x * (slope or 1)) + (offset or 0))
		end,
		Quadratic = function(x, exp, invert)
			local v = clamp01(x) ^ (exp or 2)
			return invert and (1 - v) or v
		end,
		Logistic = function(x, k, midpoint)
			local steep = k or 8
			local mid = midpoint or 0.5
			return clamp01(1 / (1 + math.exp(-steep * (x - mid))))
		end,
		Inverse = function(x, halfPoint)
			local hp = halfPoint or 500
			if x <= 0 then return 1 end
			return clamp01(1 / (1 + x / hp))
		end,
		CompensatedProduct = function(factors, count)
			local n = count or #factors
			if n <= 0 then return 0 end
			local prod = 1
			for i = 1, n do
				local f = factors[i]
				if not f or f <= 0 then return 0 end
				if f > 1 then f = 1 end
				prod = prod * f
			end
			if n == 1 then return prod end
			local modFactor = 1 - (1 / n)
			return clamp01(prod + ((1 - prod) * modFactor * prod))
		end,
	}
end

--------------------------------------------------------------------------------
-- 1. Constants & Tool Identification
--------------------------------------------------------------------------------
SB.ROLES = {
	ASSAULT = "assault",
	MEDIC = "medic",
	ENGINEER = "engineer",
}

SB.INERTIA_BONUS = 0.12
SB.MOMENTUM_MAX_BONUS = 0.08
SB.MOMENTUM_WINDOW = 3.0

SB.RESCUE_ABORT_HP_FRAC = 0.30
SB.RESCUE_DANGER_DIST = 220
SB.RESCUE_SEARCH_DIST = 950
SB.SELF_HEAL_THRESHOLD = 0.65
SB.ALLY_HEAL_THRESHOLD = 0.85
SB.ALLY_HEAL_SEARCH_DIST = 900
SB.REPAIR_SEARCH_DIST = 1100
SB.SUPPLY_SEARCH_DIST = 1400
SB.GAS_AVOID_RADIUS = 220

local HAMMER_CLASSES = {
	weapon_zs_hammer = true,
	weapon_zs_hammer_sp = true,
	weapon_zs_electrohammer = true,
}

local MEDKIT_CLASSES = {
	weapon_zs_medicalkit = true,
	weapon_zs_healingray = true,
}

local WRENCH_CLASSES = {
	weapon_zs_wrench = true,
}

local STARTER_WEAPONS = {
	weapon_zs_peashooter = true,
	weapon_zs_owens = true,
	weapon_zs_battleaxe = true,
	weapon_zs_fists = true,
	weapon_zs_hands = true,
	weapon_zs_swissarmyknife = true,
}

local function findWeaponOfSet(bot, classSet)
	if not IsValid(bot) or not bot.GetWeapons then return nil end
	local list = bot:GetWeapons()
	if not list then return nil end
	for i = 1, #list do
		local w = list[i]
		if IsValid(w) then
			local cls = w:GetClass()
			if classSet[cls] then
				return w
			end
		end
	end
	return nil
end

function SB.GetMedkit(bot)
	return findWeaponOfSet(bot, MEDKIT_CLASSES)
end

function SB.GetHammer(bot)
	return findWeaponOfSet(bot, HAMMER_CLASSES)
end

function SB.GetWrench(bot)
	return findWeaponOfSet(bot, WRENCH_CLASSES)
end

local function isToolOrNonCombat(cls)
	if not cls then return true end
	cls = string.lower(cls)
	return cls == "weapon_zs_fists" or cls == "weapon_zs_hands"
		or HAMMER_CLASSES[cls] == true
		or MEDKIT_CLASSES[cls] == true
		or WRENCH_CLASSES[cls] == true
		or string.find(cls, "medkit", 1, true) ~= nil
		or string.find(cls, "medical", 1, true) ~= nil
		or string.find(cls, "repair", 1, true) ~= nil
		or string.find(cls, "deploy", 1, true) ~= nil
		or string.find(cls, "grenade", 1, true) ~= nil
		or string.find(cls, "mine", 1, true) ~= nil
		or string.find(cls, "turret", 1, true) ~= nil
		or string.find(cls, "arsenal", 1, true) ~= nil
		or string.find(cls, "resupply", 1, true) ~= nil
end
SB.IsToolOrNonCombat = isToolOrNonCombat

local function getMedkitAmmo(bot, medkit)
	if not IsValid(bot) or not IsValid(medkit) then return 0 end
	if medkit.GetCombinedPrimaryAmmo then
		local ok, amt = pcall(medkit.GetCombinedPrimaryAmmo, medkit)
		if ok and type(amt) == "number" then return amt end
	end
	local clip = medkit.Clip1 and medkit:Clip1() or 0
	local ammoType = medkit.GetPrimaryAmmoType and medkit:GetPrimaryAmmoType() or -1
	local reserve = (ammoType and ammoType >= 0 and bot.GetAmmoCount) and (bot:GetAmmoCount(ammoType) or 0) or 0
	return mathMax(0, clip) + mathMax(0, reserve)
end
SB.GetMedkitAmmo = getMedkitAmmo

--------------------------------------------------------------------------------
-- 2. Adaptive Dynamic Squad Role Allocator
--------------------------------------------------------------------------------
SB._RolesByBot = {}          -- [botEntIndexOrRef] = role string
SB._LastRoleAssignAt = -1
SB._RescueClaims = {}        -- [downedKey] = rescuerBot

local function botKey(bot)
	if not bot then return nil end
	if bot.EntIndex then return bot:EntIndex() end
	return bot
end

---Pure deterministic dynamic role assignment for a list of survivor bots.
---Rules:
---  - rolesEnabled == false -> everyone "assault"
---  - #bots == 1 -> "assault" (can still rescue & self-heal)
---  - #bots >= 2 and hasDefenseObjects -> 1 "engineer" (prefer hammer/wrench owner, then sticky)
---  - #bots >= 3 -> 1 "medic" (prefer medkit owner, then sticky)
---  - remaining -> "assault"
---@param bots table Array of survivor bot players
---@param prevRoles table|nil Map[key] = previous role
---@param hasDefenseObjects boolean
---@param rolesEnabled boolean|nil
---@return table rolesMap Map[key] = role
function SB.AssignRoles(bots, prevRoles, hasDefenseObjects, rolesEnabled)
	local out = {}
	if not bots or #bots == 0 then return out end

	if rolesEnabled == false or #bots == 1 then
		for i = 1, #bots do
			local k = botKey(bots[i])
			if k ~= nil then out[k] = SB.ROLES.ASSAULT end
		end
		return out
	end

	-- Stable deterministic order by key
	local sorted = {}
	for i = 1, #bots do
		if IsValid(bots[i]) then
			sorted[#sorted + 1] = bots[i]
		end
	end
	table.sort(sorted, function(a, b)
		local ka, kb = botKey(a), botKey(b)
		if type(ka) == "number" and type(kb) == "number" then
			return ka < kb
		end
		return tostring(ka) < tostring(kb)
	end)

	local used = {}
	local n = #sorted
	for i = 1, n do
		out[botKey(sorted[i])] = SB.ROLES.ASSAULT
	end

	-- Assign 1 Engineer when n >= 2 and barricades/deployables exist
	if n >= 2 and hasDefenseObjects then
		local chosen = nil
		-- Priority 1: bot already carrying hammer/wrench
		for i = 1, n do
			local b = sorted[i]
			if SB.GetHammer(b) or SB.GetWrench(b) then
				chosen = b
				break
			end
		end
		-- Priority 2: keep previous engineer if still valid
		if not chosen and prevRoles then
			for i = 1, n do
				local b = sorted[i]
				if prevRoles[botKey(b)] == SB.ROLES.ENGINEER then
					chosen = b
					break
				end
			end
		end
		-- Priority 3: first available bot
		if not chosen then
			chosen = sorted[1]
		end
		if chosen then
			local ck = botKey(chosen)
			out[ck] = SB.ROLES.ENGINEER
			used[ck] = true
		end
	end

	-- Assign 1 Medic when n >= 3
	if n >= 3 then
		local chosen = nil
		for i = 1, n do
			local b = sorted[i]
			local k = botKey(b)
			if not used[k] and SB.GetMedkit(b) then
				chosen = b
				break
			end
		end
		if not chosen and prevRoles then
			for i = 1, n do
				local b = sorted[i]
				local k = botKey(b)
				if not used[k] and prevRoles[k] == SB.ROLES.MEDIC then
					chosen = b
					break
				end
			end
		end
		if not chosen then
			for i = 1, n do
				local b = sorted[i]
				local k = botKey(b)
				if not used[k] then
					chosen = b
					break
				end
			end
		end
		if chosen then
			local ck = botKey(chosen)
			out[ck] = SB.ROLES.MEDIC
			used[ck] = true
		end
	end

	return out
end

---Refresh cached squad roles periodically (~0.5 Hz).
function SB.GetBotRole(bot, now)
	if not IsValid(bot) then return SB.ROLES.ASSAULT end
	if D3bot.SurvivorRoles == false then return SB.ROLES.ASSAULT end
	now = now or (CurTime and CurTime() or 0)
	if (now - (SB._LastRoleAssignAt or -10)) >= 1.0 then
		SB._LastRoleAssignAt = now
		local wc = D3bot.WorldCache
		local humans = wc and wc.GetHumans and wc.GetHumans() or (player and player.GetAll and player.GetAll() or {})
		local survBots = {}
		for i = 1, #humans do
			local pl = humans[i]
			if IsValid(pl) and pl.D3bot_Mem and pl.Alive and pl:Alive()
				and (pl:Team() == TEAM_SURVIVOR or (TEAM_REDEEMER and pl:Team() == TEAM_REDEEMER)) then
				survBots[#survBots + 1] = pl
			end
		end
		local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
		local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
		local hasDefense = (#cades > 0) or (#deps > 0)
		SB._RolesByBot = SB.AssignRoles(survBots, SB._RolesByBot, hasDefense, D3bot.SurvivorRoles ~= false)
	end
	return SB._RolesByBot[botKey(bot)] or SB.ROLES.ASSAULT
end

--------------------------------------------------------------------------------
-- 3. Lightweight HTN Plans (same contract as D3bot.UtilityBrain.HTN)
--------------------------------------------------------------------------------
SB.HTN = {}
local HTN = SB.HTN

HTN.Plans = {
	rescue_and_cover = {
		steps = { "clear_threat", "move_to_downed", "hold_revive" },
		maxDuration = 12.0,
	},
	medic_triage = {
		steps = { "approach_ally", "apply_heal" },
		maxDuration = 10.0,
	},
	engineer_repair = {
		steps = { "approach_object", "apply_repair" },
		maxDuration = 10.0,
	},
	supply_run = {
		steps = { "approach_station", "interact_station" },
		maxDuration = 12.0,
	},
	kite_and_fire = {
		steps = { "retreat_safe", "regroup_hold" },
		maxDuration = 6.0,
	},
}

function HTN.Start(mem, planName, now)
	local def = HTN.Plans[planName]
	if not def or not mem then return nil end
	local plan = mem.SurvHTNPlan
	if not plan then
		plan = {}
		mem.SurvHTNPlan = plan
	end
	plan.name = planName
	plan.stepIndex = 1
	plan.step = def.steps[1]
	plan.startedAt = now
	plan.stepStartedAt = now
	plan.maxDuration = def.maxDuration
	return plan
end

function HTN.Advance(mem, now)
	local plan = mem and mem.SurvHTNPlan
	if not plan or not plan.name then return nil end
	local def = HTN.Plans[plan.name]
	if not def then
		mem.SurvHTNPlan = nil
		return nil
	end
	local nextIdx = (plan.stepIndex or 1) + 1
	if nextIdx > #def.steps then
		mem.SurvHTNPlan = nil
		return nil
	end
	plan.stepIndex = nextIdx
	plan.step = def.steps[nextIdx]
	plan.stepStartedAt = now
	return plan.step
end

---仅当当前 HTN 计划匹配 `planName` 且步骤匹配 `stepName`（`invertMatch == true` 时取反）时推进。
---@param mem table|nil
---@param planName string
---@param stepName string
---@param now number
---@param invertMatch boolean|nil
---@return string|nil
function HTN.AdvanceIfStep(mem, planName, stepName, now, invertMatch)
	local plan = mem and mem.SurvHTNPlan
	if not plan or plan.name ~= planName then return nil end
	local matched = invertMatch and (plan.step ~= stepName) or (plan.step == stepName)
	if not matched then return nil end
	return HTN.Advance(mem, now)
end

function HTN.Abort(mem)
	if mem then mem.SurvHTNPlan = nil end
end

function HTN.IsExpired(mem, now)
	local plan = mem and mem.SurvHTNPlan
	if not plan or not plan.startedAt then return false end
	return (now - plan.startedAt) > (plan.maxDuration or 10.0)
end

--------------------------------------------------------------------------------

SB._Internal.clamp01 = clamp01
SB._Internal.getCurves = getCurves
SB._Internal.STARTER_WEAPONS = STARTER_WEAPONS
SB._Internal.botKey = botKey
