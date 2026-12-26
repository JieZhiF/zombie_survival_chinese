--[[
    幸存者（人类）机器人 IAUS + HTN 决策脑

    游戏内位置：开启 `d3bot_survivors_enabled 1` 且人类阵营存在 Bot 时自动运行
    文件位置：
        本文件    d3bot/sv_survivor_brain.lua               角色分工、IAUS 意图、经济/升级、救援与战术反射
        关联      d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  每帧按键/武器/防线交互执行层
                  d3bot/sv_zs_bot_handler/basics.lua        通用移动、骨骼瞄准与友军枪线避让原语
                  d3bot/sv_zs_worldcache.lua                路障/巢穴/部署物/印记/逃脱门缓存（只读）
                  其余见 docs/ai/index.md
    常改：
        角色常量        SB.ROLES                   常量区，L82
        小队角色分配    SB.AssignRoles             角色分配区，L211
        商店购买策略    SB.ChooseShopPurchase      真实经济区，L1030
        IAUS 意图评分   SB.EvaluateIntents         意图评分区，L2049
        Think 决策入口  SB.EvaluateThink           运行时入口区，L2186
    区域：
        1 常量与工具识别    2 小队动态分工    3 HTN 计划      4 威胁目标评分
        5 倒地救援与自救    6 医疗与工兵维修  7 经济与初始配装  8 空间安全与战术反射
        9 IAUS 意图评分    10 运行时入口
]]

D3bot.SurvivorBrain = D3bot.SurvivorBrain or {}
local SB = D3bot.SurvivorBrain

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

---Advance the active HTN plan only when its name matches `planName` and its current step
---matches (or, when `invertMatch == true`, differs from) `stepName`.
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
-- 4. Threat-Scored Target Selection
--------------------------------------------------------------------------------

---Score an enemy target for practical survivor prioritization.
---Higher score = higher priority.
---@param botPos Vector
---@param enemy Player
---@param dist number
---@param canShoot boolean
---@param downedAllyPos Vector|nil
---@return number score
function SB.ScoreEnemyTarget(botPos, enemy, dist, canShoot, downedAllyPos)
	local score = 100 / (1 + mathMax(0, dist) / 380)

	if canShoot then
		score = score + 55
	else
		score = score * 0.35
	end

	-- Urgent close threat
	if dist <= 260 then
		score = score + 90
	elseif dist <= 450 then
		score = score + 30
	end

	-- Low-HP finish bonus
	local hp = enemy.Health and enemy:Health() or 100
	local maxHp = enemy.GetMaxHealth and enemy:GetMaxHealth() or 100
	if maxHp > 0 and hp > 0 then
		local frac = hp / maxHp
		if frac < 0.35 then
			score = score + 28
		end
	end

	-- Threatening a downed teammate being rescued
	if downedAllyPos and enemy.GetPos then
		local ed2 = enemy:GetPos():DistToSqr(downedAllyPos)
		if ed2 <= 280 * 280 then
			score = score + 55
		end
	end

	-- High-priority zombie archetypes (Boss, ranged spitter, pouncer)
	local ct = D3bot.ClassTraits
	if ct and ct.GetBotClassInfo then
		local info = ct.GetBotClassInfo(enemy)
		if info then
			if info.Boss then
				score = score + 35
			elseif info.Traits and (info.Traits.poison_spit or info.Traits.pounce or info.Traits.pukepus_vomit) then
				score = score + 25
			end
		end
	elseif enemy.GetZombieClassTable then
		local zcls = enemy:GetZombieClassTable()
		if zcls and zcls.Boss then
			score = score + 35
		end
	end

	return score
end

--------------------------------------------------------------------------------
-- 5. Cooperative Downed Rescue (1 rescuer + squad cover + safe abort)
--------------------------------------------------------------------------------

---Evaluate whether `bot` should rescue a downed teammate or provide cover fire.
---Returns: role ("rescue" | "cover" | "none"), downedTarget
function SB.EvaluateRescue(bot, dangerousCount, hpFrac, downedHumans, survBots, handler)
	if not IsValid(bot) or not downedHumans or #downedHumans == 0 then
		return "none", nil
	end

	-- Safety gate: never commit to reviving when critically wounded or swarmed at point blank
	local botPos = bot:GetPos()
	local myKey = botKey(bot)

	-- Clear stale claims
	for dk, rescuer in pairs(SB._RescueClaims) do
		if not IsValid(rescuer) or (rescuer.Alive and not rescuer:Alive()) then
			SB._RescueClaims[dk] = nil
		end
	end

	local dir = D3bot.Director
	local bestRescue = nil
	local bestCover = nil
	local bestRescueDistSqr = SB.RESCUE_SEARCH_DIST * SB.RESCUE_SEARCH_DIST
	local bestCoverDistSqr = 700 * 700

	for i = 1, #downedHumans do
		local downed = downedHumans[i]
		if IsValid(downed) and downed ~= bot then
			local dPos = (dir and dir.GetDownedPos and dir.GetDownedPos(downed)) or downed:GetPos()
			local d2 = botPos:DistToSqr(dPos)
			local dk = botKey(downed)

			local existingRescuer = (ZSDowned and ZSDowned.GetRescuer and ZSDowned.GetRescuer(downed)) or SB._RescueClaims[dk]
			if IsValid(existingRescuer) and existingRescuer ~= bot then
				-- Someone else is already rescuing this ally -> offer cover fire if nearby
				if d2 <= bestCoverDistSqr then
					bestCoverDistSqr = d2
					bestCover = downed
				end
			elseif d2 <= bestRescueDistSqr then
				-- Eligible if healthy enough and not swarmed point-blank
				if hpFrac >= SB.RESCUE_ABORT_HP_FRAC and (dangerousCount or 0) == 0 then
					-- Deterministic election among nearby healthy survivor bots:
					-- Medic preferred, otherwise closest bot
					local isBetter = true
					if survBots and #survBots > 1 then
						local myRole = SB.GetBotRole(bot)
						local myScore = d2 * (myRole == SB.ROLES.MEDIC and 0.65 or 1.0)
						for j = 1, #survBots do
							local other = survBots[j]
							if other ~= bot and IsValid(other) and other.Alive and other:Alive() then
								local oHp = other.Health and other:Health() or 100
								local oMax = other.GetMaxHealth and other:GetMaxHealth() or 100
								if oMax > 0 and (oHp / oMax) >= SB.RESCUE_ABORT_HP_FRAC then
									local oD2 = other:GetPos():DistToSqr(dPos)
									local oRole = SB.GetBotRole(other)
									local oScore = oD2 * (oRole == SB.ROLES.MEDIC and 0.65 or 1.0)
									if oScore < myScore * 0.90 then
										isBetter = false
										break
									end
								end
							end
						end
					end

					if isBetter then
						bestRescueDistSqr = d2
						bestRescue = downed
						SB._RescueClaims[dk] = bot
					elseif d2 <= bestCoverDistSqr then
						bestCoverDistSqr = d2
						bestCover = downed
					end
				elseif d2 <= bestCoverDistSqr then
					-- Too wounded or immediate danger: fight/cover instead of dying mid-revive
					bestCoverDistSqr = d2
					bestCover = downed
				end
			end
		end
	end

	if IsValid(bestRescue) then
		local bestKey = botKey(bestRescue)
		for dk, rescuer in pairs(SB._RescueClaims) do
			if rescuer == bot and dk ~= bestKey then
				SB._RescueClaims[dk] = nil
			end
		end
		return "rescue", bestRescue
	end

	-- Release any stale claim held by this bot
	for dk, rescuer in pairs(SB._RescueClaims) do
		if rescuer == bot then
			SB._RescueClaims[dk] = nil
		end
	end

	if IsValid(bestCover) then
		return "cover", bestCover
	end
	return "none", nil
end

---Decide whether a downed survivor bot holding `ZSSelfRevives > 0` should self-revive now.
---Triggers when no ally is actively reviving the bot AND either:
---  - downed bleed-out HP is critical (<= 35%), or
---  - no healthy living teammate is within 650u to rescue and immediate threats <= 1.
---@param bot Player
---@param downedHpFrac number
---@param hasActiveRescuer boolean
---@param nearbyHealthyAllies integer
---@param nearbyDangerEnemies integer
---@return boolean
function SB.ShouldSelfRevive(bot, downedHpFrac, hasActiveRescuer, nearbyHealthyAllies, nearbyDangerEnemies)
	if not IsValid(bot) then return false end
	if (bot.ZSSelfRevives or 0) <= 0 then return false end
	if hasActiveRescuer then return false end
	local frac = clamp01(downedHpFrac or 1)
	if frac <= 0.35 then
		return true
	end
	if (nearbyHealthyAllies or 0) <= 0 and (nearbyDangerEnemies or 0) <= 1 then
		return true
	end
	return false
end

---Attempt a legitimate PvE downed self-revive (`ZSDowned.SelfRevive`) for a downed human bot.
---@param bot Player
---@param now number|nil
---@return boolean revived
function SB.TryBotSelfRevive(bot, now)
	if not IsValid(bot) then return false end
	if not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot) and ZSDowned.SelfRevive) then
		return false
	end
	if (bot.ZSSelfRevives or 0) <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	local mem = bot.D3bot_Mem
	if mem and (mem._NextSelfReviveCheck or 0) > now then
		return false
	end
	if mem then
		mem._NextSelfReviveCheck = now + 0.6
	end

	local rescuer = ZSDowned.GetRescuer and ZSDowned.GetRescuer(bot) or nil
	local hasRescuer = IsValid(rescuer)
	local dHp = ZSDowned.GetHealth and ZSDowned.GetHealth(bot) or 0
	local dMax = ZSDowned.GetHealthMax and ZSDowned.GetHealthMax(bot) or 1
	local hpFrac = (dMax > 0) and (dHp / dMax) or 1

	local botPos = (ZSDowned.GetDownedPos and ZSDowned.GetDownedPos(bot)) or bot:GetPos()
	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans and wc.GetHumans() or {}
	local nearbyAllies = 0
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and h ~= bot and h.Alive and h:Alive()
			and not (ZSDowned.IsDowned and ZSDowned.IsDowned(h)) then
			local hMax = h.GetMaxHealth and h:GetMaxHealth() or 100
			local hHp = h.Health and h:Health() or hMax
			if hMax > 0 and (hHp / hMax) >= SB.RESCUE_ABORT_HP_FRAC
				and botPos:DistToSqr(h:GetPos()) <= 650 * 650 then
				nearbyAllies = nearbyAllies + 1
			end
		end
	end

	local undead = wc and wc.GetUndead and wc.GetUndead() or {}
	local nearbyDanger = 0
	for i = 1, #undead do
		local z = undead[i]
		if IsValid(z) and z.Alive and z:Alive()
			and botPos:DistToSqr(z:GetPos()) <= 200 * 200 then
			nearbyDanger = nearbyDanger + 1
		end
	end

	if SB.ShouldSelfRevive(bot, hpFrac, hasRescuer, nearbyAllies, nearbyDanger) then
		ZSDowned.SelfRevive(bot)
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- 6. Medic & Conservative Engineer Target Finders
--------------------------------------------------------------------------------

---Check whether a medkit has battery AND is off ZS recharge cooldown (`GetNextCharge` / `NextMedKitUse`).
---@param bot Player
---@param medkit Entity
---@param now number|nil
---@return boolean
function SB.IsMedkitReady(bot, medkit, now)
	if not IsValid(bot) or not IsValid(medkit) then return false end
	if getMedkitAmmo(bot, medkit) <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	if medkit.GetNextCharge and (medkit:GetNextCharge() or 0) > now then
		return false
	end
	if (bot.NextMedKitUse or 0) > now then
		return false
	end
	return true
end

---Find injured teammate to heal with medical kit (never steals when ammo == 0 or on cooldown).
function SB.FindHealTarget(bot, medkit, humans)
	if not IsValid(bot) or not IsValid(medkit) then return nil, false end
	if not SB.IsMedkitReady(bot, medkit) then return nil, false end

	local maxHp = bot.GetMaxHealth and bot:GetMaxHealth() or 100
	local hp = bot.Health and bot:Health() or maxHp
	local selfFrac = (maxHp > 0) and (hp / maxHp) or 1
	local canSelfHeal = true
	if hook and hook.Call and gamemode and gamemode.Call then
		local allowed = gamemode.Call("PlayerCanBeHealed", bot)
		if allowed == false then canSelfHeal = false end
	end

	-- Self-heal if significantly injured
	if canSelfHeal and selfFrac <= SB.SELF_HEAL_THRESHOLD then
		return bot, true
	end

	if not humans or #humans == 0 then return nil, false end
	local botPos = bot:GetPos()
	local bestAlly, bestScore = nil, -1
	local maxDistSqr = SB.ALLY_HEAL_SEARCH_DIST * SB.ALLY_HEAL_SEARCH_DIST

	for i = 1, #humans do
		local ally = humans[i]
		if IsValid(ally) and ally ~= bot and ally.Alive and ally:Alive()
			and not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(ally)) then
			local aMax = ally.GetMaxHealth and ally:GetMaxHealth() or 100
			local aHp = ally.Health and ally:Health() or aMax
			if aMax > 0 and aHp < aMax then
				local aFrac = aHp / aMax
				if aFrac <= SB.ALLY_HEAL_THRESHOLD then
					local d2 = botPos:DistToSqr(ally:GetPos())
					if d2 <= maxDistSqr then
						local allowed = true
						if gamemode and gamemode.Call then
							local ok = gamemode.Call("PlayerCanBeHealed", ally)
							if ok == false then allowed = false end
						end
						if allowed then
							local score = (1 - aFrac) * 100 - mathSqrt(d2) * 0.04
							-- Slight priority for real human players
							if ally.IsBot and not ally:IsBot() then
								score = score + 18
							end
							if score > bestScore then
								bestScore = score
								bestAlly = ally
							end
						end
					end
				end
			end
		end
	end

	return bestAlly, false
end

local function scoreRepairCandidate(botPos, ent, cur, maxH, bonus, maxDistSqr, now, unreach)
	if not IsValid(ent) then return nil end
	if unreach and (unreach[ent] or 0) > now then return nil end
	if maxH <= 0 or cur <= 0 or cur >= maxH then return nil end
	local nearPt = ent.NearestPoint and ent:NearestPoint(botPos) or ent:GetPos()
	local d2 = botPos:DistToSqr(nearPt)
	if d2 > maxDistSqr then return nil end
	local hpFrac = cur / maxH
	local dmgFrac = 1 - hpFrac
	local criticalBonus = 0
	if hpFrac < 0.15 then
		criticalBonus = 65
	elseif hpFrac < 0.35 then
		criticalBonus = 35
	end
	return dmgFrac * 100 + criticalBonus - mathSqrt(d2) * 0.04 + bonus
end

---Find damaged existing barricade (hammer) or deployable (wrench).
---CONSERVATIVE ENGINEER: repair-only, NEVER nails new props over player bases!
---@param bot Player
---@return Entity|nil ent
---@return Entity|nil tool
function SB.FindRepairTarget(bot)
	if not IsValid(bot) then return nil, nil end
	local wc = D3bot.WorldCache
	if not wc then return nil, nil end

	local botPos = bot:GetPos()
	local now = CurTime and CurTime() or 0
	local maxDistSqr = SB.REPAIR_SEARCH_DIST * SB.REPAIR_SEARCH_DIST
	local mem = bot.D3bot_Mem
	local unreach = mem and mem.Volatile and mem.Volatile.UnreachableRepair or nil

	local bestEnt, bestTool, bestScore = nil, nil, -1

	-- 1. Damaged nailed barricades (requires hammer)
	local hammer = SB.GetHammer(bot)
	if IsValid(hammer) then
		local cades = wc.GetBarricades and wc.GetBarricades() or {}
		for i = 1, #cades do
			local cade = cades[i]
			if IsValid(cade) and cade.GetBarricadeHealth and cade.GetMaxBarricadeHealth and cade.GetBarricadeRepairs
				and (cade:GetBarricadeRepairs() or 0) > 0.01 then
				local score = scoreRepairCandidate(
					botPos, cade, cade:GetBarricadeHealth() or 0, cade:GetMaxBarricadeHealth() or 0,
					10, maxDistSqr, now, unreach
				)
				if score and score > bestScore then
					bestScore = score
					bestEnt = cade
					bestTool = hammer
				end
			end
		end
	end

	-- 2. Damaged deployables (requires wrench, respects ZS 4s post-damage cooldown)
	local wrench = SB.GetWrench(bot)
	if IsValid(wrench) then
		local deps = wc.GetDeployables and wc.GetDeployables() or {}
		for i = 1, #deps do
			local dep = deps[i]
			if IsValid(dep) and dep.GetObjectHealth and dep.GetMaxObjectHealth
				and not (dep.m_LastDamaged and (now < dep.m_LastDamaged + 4)) then
				local score = scoreRepairCandidate(
					botPos, dep, dep:GetObjectHealth() or 0, dep:GetMaxObjectHealth() or 0,
					0, maxDistSqr, now, unreach
				)
				if score and score > bestScore then
					bestScore = score
					bestEnt = dep
					bestTool = wrench
				end
			end
		end
	end

	return bestEnt, bestTool
end

--------------------------------------------------------------------------------
-- 7. Real ZS Economy: Resupply Box & Arsenal Crate / Sigil Points Shop
--------------------------------------------------------------------------------

---Check whether `bot` is eligible to use a resupply box right now (respects ZS cooldown & Stowage).
---@param bot Player
---@param now number|nil
---@return boolean
function SB.CanUseResupplyBox(bot, now)
	if not IsValid(bot) then return false end
	local gm = GAMEMODE
	if gm and gm.GetWave and gm:GetWave() <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	local stowage = SKILL_STOWAGE and bot.IsSkillActive and bot:IsSkillActive(SKILL_STOWAGE)
	if stowage then
		return (bot.StowageCaches or 0) > 0
	end
	return now >= (bot.NextResupplyUse or 0)
end

---Score a candidate supply/shop station strictly by distance and safety (enemy proximity & gas),
---never by entity type. Lower cost is better; returns math.huge if out of maxDist.
---@param botPos Vector
---@param stationPos Vector
---@param maxDist number|nil
---@param enemies table|nil
---@param gasList table|nil
---@return number cost
---@return number distSqr
function SB.ScoreSupplyStationCost(botPos, stationPos, maxDist, enemies, gasList)
	if not botPos or not stationPos then return math.huge, math.huge end
	local d2 = botPos:DistToSqr(stationPos)
	local limit = maxDist or SB.SUPPLY_SEARCH_DIST
	if d2 > limit * limit then return math.huge, d2 end
	local cost = mathSqrt(d2)

	-- Penalize stations near zombies so bots never walk into an ambush to shop/resupply
	if enemies and #enemies > 0 then
		local dangerR2 = 420 * 420
		for i = 1, #enemies do
			local e = enemies[i]
			if IsValid(e) and e.GetPos then
				local ed2 = stationPos:DistToSqr(e:GetPos())
				if ed2 < dangerR2 then
					local ed = mathSqrt(ed2)
					cost = cost + (1 - ed / 420) * 950
				end
			end
		end
	end

	-- Penalize stations enveloped in poison gas
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(stationPos, gasList, SB.GAS_AVOID_RADIUS)
		if (gox * gox + goy * goy) > 100 then
			cost = cost + mathSqrt(gox * gox + goy * goy) * 6.0
		end
	end

	return cost, d2
end

---Find the best resupply box ranked strictly by distance and safety.
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@return Entity|nil ent
---@return number distSqr
function SB.FindResupplyBox(bot, enemies, gasList)
	if not SB.CanUseResupplyBox(bot) then return nil, math.huge end
	local wc = D3bot.WorldCache
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local botPos = bot:GetPos()
	local best, bestCost, bestDistSqr = nil, math.huge, math.huge
	for i = 1, #deps do
		local ent = deps[i]
		if IsValid(ent) and ent:GetClass() == "prop_resupplybox" then
			local cost, d2 = SB.ScoreSupplyStationCost(botPos, ent:GetPos(), SB.SUPPLY_SEARCH_DIST, enemies, gasList)
			if cost < bestCost then
				bestCost = cost
				bestDistSqr = d2
				best = ent
			end
		end
	end
	return best, bestDistSqr
end

---Find the best valid Points Shop station (both `prop_arsenalcrate` AND uncorrupted `prop_obj_sigil`,
---matching native ZS `meta:NearArsenalCrate()`), chosen purely by distance and safety.
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@return Entity|nil ent
---@return number distSqr
function SB.FindShopStation(bot, enemies, gasList)
	if not IsValid(bot) then return nil, math.huge end
	local wc = D3bot.WorldCache
	local botPos = bot:GetPos()
	local best, bestCost, bestDistSqr = nil, math.huge, math.huge

	local function consider(ent)
		if not IsValid(ent) then return end
		local cost, d2 = SB.ScoreSupplyStationCost(botPos, ent:GetPos(), SB.SUPPLY_SEARCH_DIST, enemies, gasList)
		if cost < bestCost then
			bestCost = cost
			bestDistSqr = d2
			best = ent
		end
	end

	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	for i = 1, #deps do
		local ent = deps[i]
		if IsValid(ent) and ent:GetClass() == "prop_arsenalcrate" then
			consider(ent)
		end
	end

	local sigils = wc and wc.GetSigils and wc.GetSigils(true) or {}
	for i = 1, #sigils do
		consider(sigils[i])
	end

	return best, bestDistSqr
end

-- Backwards-compatible alias
SB.FindArsenalCrate = SB.FindShopStation

---Estimate whether bot needs ammo from a resupply box or points shop.
function SB.NeedsAmmoSupply(bot)
	if not IsValid(bot) or not bot.GetWeapons then return false, nil end
	local weps = bot:GetWeapons()
	local anyRanged = false
	local bestNeedWeapon = nil
	local lowestRatio = math.huge

	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) and not isToolOrNonCombat(w:GetClass()) then
			local maxClip = w.GetMaxClip1 and w:GetMaxClip1() or 0
			local ammoType = w.GetPrimaryAmmoType and w:GetPrimaryAmmoType() or -1
			if maxClip > 0 and ammoType and ammoType >= 0 then
				anyRanged = true
				local clip = mathMax(0, w.Clip1 and w:Clip1() or 0)
				local reserve = mathMax(0, bot.GetAmmoCount and bot:GetAmmoCount(ammoType) or 0)
				local ratio = (clip + reserve) / maxClip
				if ratio < lowestRatio then
					lowestRatio = ratio
					bestNeedWeapon = w
				end
			end
		end
	end

	if anyRanged and lowestRatio <= 2.2 then
		return true, bestNeedWeapon
	end
	return false, bestNeedWeapon
end

---Pure shop decision function: returns PointShop item signature or nil.
---Strictly enforces PointShop=true (`ps_*` prefix per sh_options.lua), SkillRequirement,
---NoClassicMode, NoZombieEscape, Tier unlock (including wave-break wave+1), and NEVER
---purchases deployables (turrets/arsenal crates/resupply boxes).
---@param bot Player
---@param role string
---@param points number
---@param wave number
---@param hasDefenseCades boolean
---@param hasDeployables boolean
---@param itemsTable table|nil Override GAMEMODE.Items for unit tests
---@param waveActive boolean|nil Optional override for GAMEMODE:GetWaveActive()
---@return string|nil itemId
function SB.ChooseShopPurchase(bot, role, points, wave, hasDefenseCades, hasDeployables, itemsTable, waveActive)
	points = points or 0
	if points < 5 then return nil end
	wave = mathMax(1, wave or 1)
	local gm = GAMEMODE
	local discount = (bot and bot.ArsenalDiscount) or 1
	local classic = gm and gm.IsClassicMode and gm:IsClassicMode() or false
	local zEscape = gm and gm.ZombieEscape == true or false
	local isWaveActive = waveActive
	if isWaveActive == nil then
		isWaveActive = (not gm or not gm.GetWaveActive) and true or (gm:GetWaveActive() == true)
	end
	local effectiveWave = wave + (isWaveActive and 0 or 1)
	local items = itemsTable or (gm and gm.Items)

	-- Match sv_concommands.lua:99 Tier lock exemptions (LockItemTiers/ObjectiveMap/ZombieEscape/Classic/custom wave count)
	local lockTiers = (not gm)
		or (gm.LockItemTiers ~= false
			and not gm.ObjectiveMap
			and not zEscape
			and not classic
			and (not gm.GetNumberOfWaves or not gm.NumberOfWaves or gm:GetNumberOfWaves() == gm.NumberOfWaves))

	local function isItemAllowed(it)
		if type(it) ~= "table" or not it.PointShop then return false end
		if classic and it.NoClassicMode then return false end
		if zEscape and it.NoZombieEscape then return false end
		if it.SkillRequirement and not (bot and bot.IsSkillActive and bot:IsSkillActive(it.SkillRequirement)) then
			return false
		end
		if it.Tier and lockTiers and it.Tier > effectiveWave then
			return false
		end
		return true
	end

	local function canAfford(id, it, fallbackPrice)
		if not isItemAllowed(it) then return false end
		local rawPrice = it.Price or fallbackPrice
		if not rawPrice then return false end
		local cost = it.AmmoAmount and mathMax(1, math.ceil(rawPrice * discount)) or mathFloor(rawPrice * discount)
		if points < cost then return false end
		if gm and gm.HasItemStocks and not gm:HasItemStocks(id) then return false end
		return true
	end

	local function findById(id)
		if itemsTable and itemsTable[id] then return itemsTable[id] end
		if FindItem then
			local it = FindItem(id)
			if it then return it end
		end
		if items then
			for _, it in pairs(items) do
				if type(it) == "table" and (it.Signature == id or it.ID == id) then
					return it
				end
			end
		end
		return nil
	end

	-- GM:AddPointShopItem auto-prefixes "ps_" (sh_options.lua:182). Prefer "ps_<sig>" with PointShop=true,
	-- and only fall back to raw <sig> if it ALSO has PointShop=true (never Worth-only starter items!).
	local function lookupPointShop(baseSig)
		local psId = (string.sub(baseSig, 1, 3) == "ps_") and baseSig or ("ps_" .. baseSig)
		local it = findById(psId)
		if it and it.PointShop then
			return it.Signature or it.ID or psId, it
		end
		local raw = findById(baseSig)
		if raw and raw.PointShop then
			return raw.Signature or raw.ID or baseSig, raw
		end
		return nil, nil
	end

	local function findAmmoItem(ammoName)
		if not ammoName or ammoName == "" then return nil, nil end
		local lowerAmmo = string.lower(ammoName)
		-- Exact match against real ZS PointShop ammo items (Category == ITEMCAT_AMMO + item.AmmoType)
		if items then
			for k, it in pairs(items) do
				if type(it) == "table" and it.PointShop
					and (not ITEMCAT_AMMO or it.Category == ITEMCAT_AMMO)
					and it.AmmoType
					and string.lower(tostring(it.AmmoType)) == lowerAmmo then
					local sig = it.Signature or it.ID or (type(k) == "string" and k or nil)
					if sig then return sig, it end
				end
			end
		end
		return lookupPointShop(lowerAmmo)
	end

	-- 1. Role tool if missing
	if role == SB.ROLES.MEDIC and not SB.GetMedkit(bot) then
		local id, it = lookupPointShop("medkit")
		if id and canAfford(id, it, 15) then
			return id
		end
	elseif role == SB.ROLES.ENGINEER and not classic then
		if hasDefenseCades and not SB.GetHammer(bot) then
			local id, it = lookupPointShop("crphmr")
			if id and canAfford(id, it, 25) then
				return id
			end
		elseif hasDeployables and not SB.GetWrench(bot) then
			local id, it = lookupPointShop("wrench")
			if id and canAfford(id, it, 20) then
				return id
			end
		end
	end

	-- 1b. Medic battery top-up when carrying a medkit with critically low battery
	if role == SB.ROLES.MEDIC then
		local mk = SB.GetMedkit(bot)
		if IsValid(mk) and getMedkitAmmo(bot, mk) < 15 then
			local id, it = findAmmoItem("Battery")
			if id and canAfford(id, it, 8) then
				return id
			end
		end
	end

	-- 2. Primary weapon ammo if running low
	local needsAmmo, lowWep = SB.NeedsAmmoSupply(bot)
	if needsAmmo and IsValid(lowWep) then
		local ammoId = lowWep.GetPrimaryAmmoType and lowWep:GetPrimaryAmmoType() or -1
		local ammoName = (ammoId and ammoId >= 0 and game and game.GetAmmoName) and game.GetAmmoName(ammoId) or nil
		if ammoName and ammoName ~= "" then
			local id, it = findAmmoItem(ammoName)
			if id and canAfford(id, it, 5) then
				return id
			end
		end
	end

	-- 3. Weapon upgrade (only guns, never deployables) when bot can afford a meaningfully stronger tier gun
	if items then
		local hasNonStarter = false
		local weps = bot.GetWeapons and bot:GetWeapons() or {}
		for i = 1, #weps do
			local w = weps[i]
			if IsValid(w) then
				local cls = w:GetClass()
				if not isToolOrNonCombat(cls) and not STARTER_WEAPONS[cls] then
					hasNonStarter = true
					break
				end
			end
		end

		local wantUpgrade = (not hasNonStarter) or (points >= 90)
		if wantUpgrade then
			local bestId, bestPrice = nil, -1
			for k, it in pairs(items) do
				if isItemAllowed(it) and it.Category == ITEMCAT_GUNS
					and it.SWEP and not (bot.HasWeapon and bot:HasWeapon(it.SWEP)) then
					local id = it.Signature or it.ID or (type(k) == "string" and k or nil)
					local cost = mathFloor((it.Price or 9999) * discount)
					if id and cost > bestPrice and cost <= points
						and (not gm or not gm.HasItemStocks or gm:HasItemStocks(id)) then
						bestPrice = cost
						bestId = id
					end
				end
			end
			if bestId then
				return bestId
			end
		end

		-- 4. Secondary tactical consumables once the bot already owns a primary gun:
		--    (a) PvE self-revive kit (1 per bot when ZSDowned is enabled)
		--    (b) Frag grenade for Phase 2 cluster throws when points are plentiful
		if hasNonStarter and not classic and not zEscape then
			if ZSDowned and (ZSDowned.Limit or 0) > 0 and (bot.ZSSelfRevives or 0) <= 0 then
				local minReserve = (isWaveActive == false) and 45 or 65
				if points >= minReserve then
					local id, it = lookupPointShop("selfrevive")
					if id and canAfford(id, it, 40) then
						return id
					end
				end
			end
			if points >= 85 and not SB.FindReadyGrenade(bot) then
				local id, it = lookupPointShop("grenade")
				if id and canAfford(id, it, 35) then
					return id
				end
			end
		end
	end

	return nil
end

---Attempt a real ZS points-shop purchase near an arsenal crate (respects ALL ZS checks).
function SB.TryShopPurchase(bot, role)
	if D3bot.SurvivorRealEconomy == false then return false end
	if not IsValid(bot) then return false end
	if not (bot.NearArsenalCrate and bot:NearArsenalCrate()) then return false end
	if gamemode and gamemode.Call and gamemode.Call("PlayerCanPurchase", bot) == false then return false end

	local wc = D3bot.WorldCache
	local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local wave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 1
	local points = (bot.GetPoints and bot:GetPoints()) or 0

	local itemId = SB.ChooseShopPurchase(bot, role, points, wave, #cades > 0, #deps > 0)
	if not itemId then return false end

	if concommand and concommand.Run then
		concommand.Run(bot, "zs_pointsshopbuy", { tostring(itemId) })
		return true
	end
	bot:ConCommand("zs_pointsshopbuy " .. tostring(itemId))
	return true
end

---Find an upgradable primary weapon and the safest nearby `prop_remantler` when the bot
---has enough real `scrap` ammo (never cheats scrap or burns points without scrap).
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@param swapApi table|nil Optional ZSWeaponSwap override for pure tests
---@return Entity|nil remantler
---@return Entity|nil weapon
---@return number distSqr
function SB.FindUpgradeTarget(bot, enemies, gasList, swapApi)
	if not IsValid(bot) or not bot.GetWeapons or not bot.GetAmmoCount then
		return nil, nil, math.huge
	end
	local scrap = bot:GetAmmoCount("scrap") or 0
	if scrap <= 0 then return nil, nil, math.huge end

	local swap = swapApi or ZSWeaponSwap
	local gm = GAMEMODE
	local weps = bot:GetWeapons()
	local bestWep, bestTier, bestCharge = nil, 99, math.huge

	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) then
			local cls = w:GetClass()
			if not isToolOrNonCombat(cls) and not STARTER_WEAPONS[cls] then
				local wtbl = (weapons and weapons.Get and weapons.Get(cls)) or w
				local maxClip = w.GetMaxClip1 and w:GetMaxClip1() or 0
				if maxClip > 0 and wtbl then
					local curTier = tonumber(wtbl.QualityTier) or 0
					local desiredTier = curTier + 1
					local upgradable = true
					if swap and swap.IsUpgradable then
						upgradable = swap.IsUpgradable(wtbl) == true
					else
						upgradable = curTier < 3
					end
					if upgradable then
						local charge = (swap and swap.GetUpgradeCharge) and swap.GetUpgradeCharge(wtbl, desiredTier) or 30
						if charge and charge > 0 and scrap >= charge then
							local alreadyOwned = false
							if gm and gm.GetWeaponClassOfQuality then
								local baseCls = (not wtbl.QualityTier) and cls or wtbl.BaseQuality
								local upgCls = gm:GetWeaponClassOfQuality(baseCls, desiredTier, wtbl.Branch)
								if upgCls and bot.HasWeapon and bot:HasWeapon(upgCls) then
									alreadyOwned = true
								elseif weapons and weapons.Get and upgCls and not weapons.Get(upgCls) then
									alreadyOwned = true
								end
							end
							if not alreadyOwned and (curTier < bestTier or (curTier == bestTier and charge < bestCharge)) then
								bestTier = curTier
								bestCharge = charge
								bestWep = w
							end
						end
					end
				end
			end
		end
	end

	if not IsValid(bestWep) then return nil, nil, math.huge end

	local wc = D3bot.WorldCache
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local botPos = bot:GetPos()
	local bestRem, bestCost, bestDistSqr = nil, math.huge, math.huge
	for i = 1, #deps do
		local ent = deps[i]
		if IsValid(ent) and ent:GetClass() == "prop_remantler" then
			local cost, d2 = SB.ScoreSupplyStationCost(botPos, ent:GetPos(), 1200, enemies, gasList)
			if cost < bestCost then
				bestCost = cost
				bestDistSqr = d2
				bestRem = ent
			end
		end
	end

	if not IsValid(bestRem) then return nil, nil, math.huge end
	return bestRem, bestWep, bestDistSqr
end

---Execute a legitimate `zs_upgrade` at a nearby `prop_remantler`.
---@param bot Player
---@param targetWep Entity|nil
---@return boolean
function SB.TryRemantleUpgrade(bot, targetWep)
	if D3bot.SurvivorRealEconomy == false then return false end
	if not IsValid(bot) then return false end
	if not (bot.NearRemantler and bot:NearRemantler()) then return false end
	if IsValid(targetWep) and bot.GetActiveWeapon and bot:GetActiveWeapon() ~= targetWep and bot.SelectWeapon then
		bot:SelectWeapon(targetWep:GetClass())
	end
	if concommand and concommand.Run then
		concommand.Run(bot, "zs_upgrade", {})
		return true
	end
	bot:ConCommand("zs_upgrade")
	return true
end

---Pick a legitimate native `GM.StartLoadouts` entry matching the bot's squad role.
---Solves the GMod shared-SteamID64() collision in `GAMEMODE.CheckedOut` where bots #2..N
---receive no Worth starting equipment and spawn unarmed.
---@param role string
---@param startLoadouts table|nil
---@param hasDefenseObjects boolean
---@param randIndexFn function|nil
---@return table|nil loadout
function SB.ChooseInitialBotLoadout(role, startLoadouts, hasDefenseObjects, randIndexFn)
	if not startLoadouts or #startLoadouts == 0 then return nil end

	local function loadoutContains(list, needle)
		for i = 1, #list do
			if list[i] == needle then return true end
		end
		return false
	end

	if role == SB.ROLES.MEDIC then
		for i = 1, #startLoadouts do
			if loadoutContains(startLoadouts[i], "medkit") then
				return startLoadouts[i]
			end
		end
	elseif role == SB.ROLES.ENGINEER and hasDefenseObjects then
		for i = 1, #startLoadouts do
			if loadoutContains(startLoadouts[i], "crphmr") then
				return startLoadouts[i]
			end
		end
	end

	-- Assault (or fallback): prefer standard gun loadouts (skip deployable/minelayer/hammer-only packs)
	local gunLoadouts = {}
	for i = 1, #startLoadouts do
		local entry = startLoadouts[i]
		if not loadoutContains(entry, "minelayer") and not loadoutContains(entry, "crphmr") and not loadoutContains(entry, "medkit") then
			gunLoadouts[#gunLoadouts + 1] = entry
		end
	end
	local pool = (#gunLoadouts > 0) and gunLoadouts or startLoadouts
	local idx = randIndexFn and randIndexFn(#pool) or math.random(#pool)
	idx = mathMax(1, mathMin(#pool, idx))
	return pool[idx]
end

---Ensure a newly spawned human bot receives legitimate Worth starting gear once per round
---(isolated per-bot via `bot.D3bot_WorthCheckedOut`, never clobbering other bots' shared SteamID64).
---@param bot Player
---@param role string|nil
---@return boolean granted
function SB.EnsureBotStartingLoadout(bot, role)
	if not IsValid(bot) or (bot.IsBot and not bot:IsBot()) then return false end
	if bot.D3bot_WorthCheckedOut then return false end
	local gm = GAMEMODE
	if not gm or gm.ZombieEscape or gm.StartingLoadout or gm.OverrideStartingWorth then
		bot.D3bot_WorthCheckedOut = true
		return false
	end
	if (gm.StartingWorth or 0) <= 0 or (gm.GetWave and gm:GetWave() >= 2) then
		bot.D3bot_WorthCheckedOut = true
		return false
	end

	-- Already equipped with a real combat weapon (e.g. scenario bench or previous checkout)
	local weps = bot.GetWeapons and bot:GetWeapons() or {}
	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) then
			local cls = w:GetClass()
			if not isToolOrNonCombat(cls) and cls ~= "weapon_zs_swissarmyknife" then
				bot.D3bot_WorthCheckedOut = true
				return false
			end
		end
	end

	local startLoadouts = gm.StartLoadouts
	if not startLoadouts or #startLoadouts == 0 or not FindStartingItem then
		return false
	end
	local wc = D3bot.WorldCache
	local hasDef = wc and ((wc.GetBarricades and #(wc.GetBarricades() or {}) > 0)
		or (wc.GetDeployables and #(wc.GetDeployables() or {}) > 0)) or false
	local loadout = SB.ChooseInitialBotLoadout(role or SB.GetBotRole(bot), startLoadouts, hasDef)
	if not loadout then return false end

	bot.D3bot_WorthCheckedOut = true
	local grantedAny = false
	for i = 1, #loadout do
		local tab = FindStartingItem(loadout[i])
		if tab then
			if tab.Callback then
				tab.Callback(bot)
				grantedAny = true
			elseif tab.SWEP then
				if bot.AddInventoryItem and bot:AddInventoryItem(tab.SWEP) then
					grantedAny = true
				else
					if bot.StripWeapon then bot:StripWeapon(tab.SWEP) end
					if bot.Give then bot:Give(tab.SWEP) end
					grantedAny = true
				end
			end
		end
	end
	if grantedAny and gamemode and gamemode.Call then
		gamemode.Call("RemoveDuplicateAmmo", bot)
	end
	return grantedAny
end

--------------------------------------------------------------------------------
-- 8. Spatial Safety, Barricade Inner-Side Anchor & Ally Spacing
--------------------------------------------------------------------------------

---Compute a small repulsive vector away from active gas clouds / poison hazards.
function SB.ComputeGasAvoidanceOffset(pos, gasList, radius)
	local r = radius or SB.GAS_AVOID_RADIUS
	local rSqr = r * r
	local ox, oy = 0, 0
	if not pos or not gasList or #gasList == 0 then
		return ox, oy
	end
	for i = 1, #gasList do
		local g = gasList[i]
		if IsValid(g) then
			local gp = g:GetPos()
			local dx = pos.x - gp.x
			local dy = pos.y - gp.y
			local d2 = dx * dx + dy * dy
			if d2 > 1 and d2 < rSqr then
				local d = mathSqrt(d2)
				local w = (1 - d / r) * 140
				ox = ox + (dx / d) * w
				oy = oy + (dy / d) * w
			end
		end
	end
	return ox, oy
end

---Compute gentle lateral separation so bots don't stack behind one doorway blocking gunfire.
function SB.ComputeAllySpreadOffset(bot, humans)
	local ox, oy = 0, 0
	if not IsValid(bot) or not humans or #humans <= 1 then
		return ox, oy
	end
	local bp = bot:GetPos()
	local minR, maxR = 36, 92
	local maxRSqr = maxR * maxR
	for i = 1, #humans do
		local other = humans[i]
		if other ~= bot and IsValid(other) and other.Alive and other:Alive() then
			local op = other:GetPos()
			local dx = bp.x - op.x
			local dy = bp.y - op.y
			local dz = bp.z - op.z
			if dz > -48 and dz < 48 then
				local d2 = dx * dx + dy * dy
				if d2 > 1 and d2 < maxRSqr then
					local d = mathSqrt(d2)
					local strength = (d < minR) and 85 or ((1 - d / maxR) * 55)
					ox = ox + (dx / d) * strength
					oy = oy + (dy / d) * strength
				end
			end
		end
	end
	return ox, oy
end

---Pick an inner/safe anchor point behind a barricade away from the nearest zombie threat.
function SB.ComputeSafeBarricadeSpot(cadePos, enemyPosOrNil, offsetDist)
	local dist = offsetDist or 110
	if not cadePos then return nil end
	if not enemyPosOrNil then
		return Vector(cadePos.x, cadePos.y, cadePos.z)
	end
	local dx = cadePos.x - enemyPosOrNil.x
	local dy = cadePos.y - enemyPosOrNil.y
	local len = mathSqrt(dx * dx + dy * dy)
	if len < 1 then
		return Vector(cadePos.x, cadePos.y, cadePos.z)
	end
	return Vector(cadePos.x + (dx / len) * dist, cadePos.y + (dy / len) * dist, cadePos.z)
end

--------------------------------------------------------------------------------
-- 8b. Phase 2: Weapon Mastery, Projectile/Pouncer Dodge & Sigil Escape
--------------------------------------------------------------------------------

---True when weapon is a scoped sniper rifle (`SWEP.Scoped = true`).
function SB.IsScopedSniper(wep, sweptable)
	if not IsValid(wep) then return false end
	if wep.Scoped == true then return true end
	if sweptable and sweptable.Scoped == true then return true end
	return false
end

---True when weapon is a multi-pellet shotgun (`NumShots >= 4`).
function SB.IsShotgun(wep, sweptable)
	if not IsValid(wep) then return false end
	local primary = (sweptable and sweptable.Primary) or wep.Primary or {}
	local numShots = tonumber(primary.NumShots) or 0
	return numShots >= 4
end

---Apply Phase 2 weapon-distance suitability multiplier (shotgun CQC bonus, sniper mid/long bonus).
function SB.GetWeaponRangeMultiplier(wep, sweptable, targetDist)
	local dist = targetDist or 400
	if SB.IsShotgun(wep, sweptable) then
		if dist <= 320 then return 1.38 end
		if dist <= 520 then return 1.05 end
		return 0.48
	end
	if SB.IsScopedSniper(wep, sweptable) then
		if dist >= 480 then return 1.32 end
		if dist <= 220 then return 0.55 end
		return 1.0
	end
	return 1.0
end

---Check if weapon is a usable thrown grenade (`weapon_zs_basethrown` base) with ammo remaining.
function SB.FindReadyGrenade(bot)
	if not IsValid(bot) or not bot.GetWeapons then return nil end
	local list = bot:GetWeapons()
	if not list then return nil end
	local now = CurTime and CurTime() or 0
	for i = 1, #list do
		local w = list[i]
		if IsValid(w) then
			local base = string.lower(tostring(w.Base or ""))
			if string.find(base, "basethrown", 1, true) then
				local ammoType = w.GetPrimaryAmmoType and w:GetPrimaryAmmoType() or -1
				local clip = mathMax(0, w.Clip1 and w:Clip1() or 0)
				local reserve = (ammoType and ammoType >= 0 and bot.GetAmmoCount) and mathMax(0, bot:GetAmmoCount(ammoType) or 0) or 0
				local ready = (not w.GetNextPrimaryFire) or ((w:GetNextPrimaryFire() or 0) <= now)
				if (clip + reserve) > 0 and ready then
					return w
				end
			end
		end
	end
	return nil
end

---Find a zombie cluster suitable for throwing a grenade (>= minCluster enemies within clusterRadius,
---centroid within [minDist, maxDist] so bot never blows itself up).
---@return Vector|nil aimPos
---@return integer clusterCount
function SB.FindGrenadeClusterTarget(botPos, enemies, minCluster, minDist, maxDist, clusterRadius)
	if not botPos or not enemies or #enemies < (minCluster or 3) then
		return nil, 0
	end
	local req = minCluster or 3
	local minD2 = (minDist or 240) ^ 2
	local maxD2 = (maxDist or 720) ^ 2
	local rad2 = (clusterRadius or 165) ^ 2

	local bestCount = 0
	local bestPos = nil

	for i = 1, #enemies do
		local e = enemies[i]
		if IsValid(e) then
			local ep = e:GetPos()
			local d2 = botPos:DistToSqr(ep)
			if d2 >= minD2 and d2 <= maxD2 then
				local cx, cy, cz, count = 0, 0, 0, 0
				for j = 1, #enemies do
					local o = enemies[j]
					if IsValid(o) then
						local op = o:GetPos()
						if ep:DistToSqr(op) <= rad2 then
							cx = cx + op.x
							cy = cy + op.y
							cz = cz + op.z
							count = count + 1
						end
					end
				end
				if count >= req and count > bestCount then
					bestCount = count
					-- Aim slightly above cluster centroid for parabolic lob
					bestPos = Vector(cx / count, cy / count, (cz / count) + 36)
				end
			end
		end
	end

	if bestPos then
		return bestPos, bestCount
	end
	return nil, 0
end

---Compute a lateral dodge unit vector (dx, dy) and urgency [0, 1] against incoming zombie
---projectiles, pouncing headcrabs/fast zombies, or charging chargers.
---@return number dodgeX
---@return number dodgeY
---@return number urgency
function SB.ComputeDodgeVector(bot, projectiles, enemies, gasList)
	if not IsValid(bot) then return 0, 0, 0 end
	local bp = bot:GetPos()
	local bestX, bestY, bestUrg = 0, 0, 0

	local function considerThreat(tx, ty, vx, vy, maxDist, maxTti, hitRadius)
		local speedSqr = vx * vx + vy * vy
		if speedSqr < 140 * 140 then return end
		local rx, ry = bp.x - tx, bp.y - ty
		local distSqr = rx * rx + ry * ry
		if distSqr > maxDist * maxDist or distSqr < 1 then return end
		local tti = (rx * vx + ry * vy) / speedSqr
		if tti <= 0 or tti > maxTti then return end
		-- Closest point of approach distance
		local cx = rx - vx * tti
		local cy = ry - vy * tti
		local cpaSqr = cx * cx + cy * cy
		if cpaSqr > hitRadius * hitRadius then return end

		local speed = mathSqrt(speedSqr)
		local dirX, dirY = vx / speed, vy / speed
		-- Perpendicular candidates: (-dirY, dirX) and (dirY, -dirX)
		local lx, ly = -dirY, dirX
		local rdx, rdy = dirY, -dirX
		-- Pick side aligned away from trajectory (or away from gas clouds)
		local dotSide = cx * lx + cy * ly
		local pickX, pickY = (dotSide >= 0) and lx or rdx, (dotSide >= 0) and ly or rdy
		if gasList and #gasList > 0 then
			local lPos = Vector(bp.x + lx * 80, bp.y + ly * 80, bp.z)
			local rPos = Vector(bp.x + rdx * 80, bp.y + rdy * 80, bp.z)
			local lgx, lgy = SB.ComputeGasAvoidanceOffset(lPos, gasList, SB.GAS_AVOID_RADIUS)
			local rgx, rgy = SB.ComputeGasAvoidanceOffset(rPos, gasList, SB.GAS_AVOID_RADIUS)
			local lPen = lgx * lgx + lgy * lgy
			local rPen = rgx * rgx + rgy * rgy
			if math.abs(lPen - rPen) > 400 then
				if lPen < rPen then
					pickX, pickY = lx, ly
				else
					pickX, pickY = rdx, rdy
				end
			end
		end
		local urg = clamp01(1 - (tti / maxTti)) * 0.7 + 0.3
		if urg > bestUrg then
			bestUrg = urg
			bestX, bestY = pickX, pickY
		end
	end

	-- 1. Incoming zombie projectiles (poison spit, ghoul flesh, bile, etc.)
	if projectiles then
		for i = 1, #projectiles do
			local p = projectiles[i]
			if IsValid(p) and p.GetPos and p.GetVelocity then
				local pp = p:GetPos()
				local pv = p:GetVelocity()
				if math.abs(pp.z - (bp.z + 36)) <= 96 then
					considerThreat(pp.x, pp.y, pv.x or 0, pv.y or 0, 560, 0.80, 68)
				end
			end
		end
	end

	-- 2. Incoming pouncing / charging zombies
	if enemies then
		local ct = D3bot.ClassTraits
		for i = 1, #enemies do
			local e = enemies[i]
			if IsValid(e) and e.GetPos and e.GetVelocity then
				local ev = e:GetVelocity()
				local hSpdSqr = (ev.x or 0) * (ev.x or 0) + (ev.y or 0) * (ev.y or 0)
				if hSpdSqr >= 280 * 280 then
					local isThreatMover = false
					if (ev.z or 0) > 65 then
						isThreatMover = true -- Airborne pounce
					elseif ct and ct.HasTrait then
						isThreatMover = ct.HasTrait(e, "charger_charge") or ct.HasTrait(e, "pounce")
					end
					if isThreatMover then
						local ep = e:GetPos()
						considerThreat(ep.x, ep.y, ev.x or 0, ev.y or 0, 360, 0.65, 62)
					end
				end
			end
		end
	end

	return bestX, bestY, bestUrg
end

---Check if bot can initiate a legitimate ZS sigil escape teleport (`prop_obj_sigil:Use`).
---Requires: >= 2 uncorrupted sigils, bot within 120u of one, and surrounded (>=2 close enemies)
---or low HP (<0.45) with immediate pressure. Returns { fromSigil, targetSigil } or nil.
function SB.FindEscapeSigil(bot, enemies, dangerousCount, hpFrac, sigils)
	if not IsValid(bot) or not sigils or #sigils < 2 then return nil end
	if not ((dangerousCount or 0) >= 2 or (hpFrac <= 0.45 and (dangerousCount or 0) >= 1)) then
		return nil
	end

	local bp = bot:GetPos()
	local fromSigil = nil
	local fromDistSqr = 120 * 120
	for i = 1, #sigils do
		local s = sigils[i]
		if IsValid(s) then
			local d2 = bp:DistToSqr(s:GetPos())
			if d2 <= fromDistSqr then
				fromDistSqr = d2
				fromSigil = s
			end
		end
	end
	if not IsValid(fromSigil) then return nil end

	local bestTarget, bestMinEnemyDistSqr = nil, -1
	for i = 1, #sigils do
		local s = sigils[i]
		if IsValid(s) and s ~= fromSigil then
			local sp = s:GetPos()
			local minED2 = math.huge
			if enemies and #enemies > 0 then
				for j = 1, #enemies do
					local e = enemies[j]
					if IsValid(e) then
						local d2 = sp:DistToSqr(e:GetPos())
						if d2 < minED2 then minED2 = d2 end
					end
				end
			end
			if minED2 > bestMinEnemyDistSqr then
				bestMinEnemyDistSqr = minED2
				bestTarget = s
			end
		end
	end

	if IsValid(bestTarget) then
		return { fromSigil = fromSigil, targetSigil = bestTarget }
	end
	return nil
end

---Score a candidate defense anchor position (prefers inner cade side, high ground,
---clear LOS, far from gas & zombie spawns).
function SB.ScoreDefenseSpot(pos, cadePos, nearestEnemyPos, gasList, zombieSpawns, hasLOS)
	if not pos then return -math.huge end
	local score = 0

	if hasLOS then
		score = score + 35
	end

	-- Slight high-ground preference relative to enemy or barricade
	if nearestEnemyPos then
		local dz = pos.z - nearestEnemyPos.z
		score = score + math.Clamp(dz * 0.15, -20, 30)
	end

	-- Penalize spots near gas clouds
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(pos, gasList, SB.GAS_AVOID_RADIUS)
		score = score - mathSqrt(gox * gox + goy * goy) * 0.6
	end

	-- Penalize standing right on top of zombie spawn points
	if zombieSpawns and #zombieSpawns > 0 then
		local minD2 = math.huge
		for i = 1, #zombieSpawns do
			local sp = zombieSpawns[i]
			if IsValid(sp) then
				local d2 = pos:DistToSqr(sp:GetPos())
				if d2 < minD2 then minD2 = d2 end
			end
		end
		if minD2 < 450 * 450 then
			score = score - (1 - mathSqrt(minD2) / 450) * 65
		end
	end

	-- Reward staying on the safe inner side of the barricade (away from enemy)
	if cadePos and nearestEnemyPos then
		local toEnemyX, toEnemyY = nearestEnemyPos.x - cadePos.x, nearestEnemyPos.y - cadePos.y
		local toSpotX, toSpotY = pos.x - cadePos.x, pos.y - cadePos.y
		local dot = toEnemyX * toSpotX + toEnemyY * toSpotY
		if dot < 0 then
			score = score + 28
		else
			score = score - 22
		end
	end

	return score
end

---Find a visible enemy Flesh Creeper nest (`prop_creepernest`) within range to destroy
---when no immediate zombie threat is pressuring the survivor.
---@param bot Player
---@param nests table|nil
---@param canShootFn function|nil
---@param maxDist number|nil
---@return Entity|nil nest
function SB.FindVisibleCreeperNest(bot, nests, canShootFn, maxDist)
	if not IsValid(bot) or not nests or #nests == 0 then return nil end
	local bp = bot:GetPos()
	local limit = maxDist or 850
	local limitSqr = limit * limit
	local bestNest, bestScore = nil, -math.huge

	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) and not nest.Destroyed then
			local hp = (nest.GetNestHealth and nest:GetNestHealth()) or 1
			if hp > 0 then
				local d2 = bp:DistToSqr(nest:GetPos())
				if d2 <= limitSqr then
					local visible = (not canShootFn) or canShootFn(bot, nest)
					if visible then
						local built = nest.GetNestBuilt and nest:GetNestBuilt() == true
						local maxHp = (nest.GetNestMaxHealth and nest:GetNestMaxHealth()) or mathMax(hp, 1)
						local lowHpBonus = (maxHp > 0) and ((1 - clamp01(hp / maxHp)) * 25) or 0
						local score = (built and 60 or 40) + lowHpBonus - mathSqrt(d2) * 0.05
						if score > bestScore then
							bestScore = score
							bestNest = nest
						end
					end
				end
			end
		end
	end
	return bestNest
end

---Distribute multiple survivor bots across a multi-barricade defense line instead of stacking
---everyone behind the single closest prop. Balances distance, enemy pressure, barricade damage,
---ally crowding penalty, and slight stickiness to the bot's current assigned barricade.
---@param bot Player
---@param botPos Vector
---@param barricades table|nil
---@param humans table|nil
---@param enemies table|nil
---@param maxDist number|nil
---@param prevCade Entity|nil
---@return Entity|nil cade
function SB.PickDefenseBarricade(bot, botPos, barricades, humans, enemies, maxDist, prevCade)
	if not botPos or not barricades or #barricades == 0 then return nil end
	local limit = maxDist or 6000
	local limitSqr = limit * limit
	local bestCade, bestScore = nil, -math.huge

	for i = 1, #barricades do
		local cade = barricades[i]
		if IsValid(cade) and cade.GetPos then
			local cp = cade:GetPos()
			local d2 = botPos:DistToSqr(cp)
			if d2 <= limitSqr then
				local dist = mathSqrt(d2)
				local score = 120 - dist * 0.045

				-- Sticky bonus to prevent oscillation between two equidistant cades
				if prevCade == cade then
					score = score + 14
				end

				-- Threat / damage bonus: draw defenders toward active breach points
				if cade.GetBarricadeHealth and cade.GetMaxBarricadeHealth then
					local mx = cade:GetMaxBarricadeHealth() or 0
					local cur = cade:GetBarricadeHealth() or 0
					if mx > 0 and cur > 0 and cur < mx then
						score = score + (1 - cur / mx) * 35
					end
				end
				if enemies and #enemies > 0 then
					local nearestED2 = math.huge
					for j = 1, #enemies do
						local e = enemies[j]
						if IsValid(e) and e.GetPos then
							local ed2 = cp:DistToSqr(e:GetPos())
							if ed2 < nearestED2 then nearestED2 = ed2 end
						end
					end
					if nearestED2 < 650 * 650 then
						score = score + (1 - mathSqrt(nearestED2) / 650) * 38
					end
				end

				-- Crowding penalty: spread teammates across distinct defense points (>140u apart)
				if humans and #humans > 1 then
					local crowdCount = 0
					for j = 1, #humans do
						local h = humans[j]
						if h ~= bot and IsValid(h) and h.Alive and h:Alive() and h.GetPos then
							if h:GetPos():DistToSqr(cp) <= 185 * 185 then
								crowdCount = crowdCount + 1
							end
						end
					end
					score = score - crowdCount * 28
				end

				if score > bestScore then
					bestScore = score
					bestCade = cade
				end
			end
		end
	end

	return bestCade
end

---Compute a safe Recast-friendly retreat anchor when kiting zombies (away from threat cluster,
---biased toward friendly defense/sigil/allies and away from gas hazards).
---@param botPos Vector
---@param enemies table|nil
---@param safeAnchorPos Vector|nil Optional friendly barricade/sigil/ally centroid
---@param gasList table|nil
---@param retreatDist number|nil
---@return Vector|nil retreatPos
function SB.ComputeSafeRetreatPoint(botPos, enemies, safeAnchorPos, gasList, retreatDist)
	if not botPos or not enemies or #enemies == 0 then return nil end
	local dist = retreatDist or 340
	local awayX, awayY = 0, 0
	for i = 1, #enemies do
		local e = enemies[i]
		if IsValid(e) and e.GetPos then
			local ep = e:GetPos()
			local dx, dy = botPos.x - ep.x, botPos.y - ep.y
			local d = mathSqrt(dx * dx + dy * dy)
			if d > 1 then
				local w = 1 / (1 + d / 220)
				awayX = awayX + (dx / d) * w
				awayY = awayY + (dy / d) * w
			end
		end
	end
	local len = mathSqrt(awayX * awayX + awayY * awayY)
	if len < 0.01 then return nil end
	awayX, awayY = awayX / len, awayY / len

	-- Blend gently toward friendly anchor (barricade/sigil/allies) so kiting doesn't isolate the bot
	if safeAnchorPos then
		local ax, ay = safeAnchorPos.x - botPos.x, safeAnchorPos.y - botPos.y
		local alen = mathSqrt(ax * ax + ay * ay)
		if alen > 60 then
			ax, ay = ax / alen, ay / alen
			-- Only blend if anchor is not directly behind the charging zombies
			if (ax * awayX + ay * awayY) > -0.35 then
				awayX = awayX * 0.70 + ax * 0.30
				awayY = awayY * 0.70 + ay * 0.30
				local nlen = mathSqrt(awayX * awayX + awayY * awayY)
				if nlen > 0.01 then
					awayX, awayY = awayX / nlen, awayY / nlen
				end
			end
		end
	end

	local cand = Vector(botPos.x + awayX * dist, botPos.y + awayY * dist, botPos.z)
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(cand, gasList, SB.GAS_AVOID_RADIUS)
		cand.x = cand.x + gox
		cand.y = cand.y + goy
	end
	return cand
end

--------------------------------------------------------------------------------
-- 9. IAUS Tactical Intent Scoring (8 Survivor Intents)
--------------------------------------------------------------------------------
local scratchFactors = { 0, 0, 0, 0 }
local scratchScores = {}
local INTENT_ORDER = {
	"extract_escape",
	"kite_retreat",
	"rescue_downed",
	"self_heal",
	"heal_ally",
	"repair_defense",
	"resupply_shop",
	"hold_defense",
}

---Pure deterministic evaluation of survivor tactical intents.
---@param ctx table
---@param prevIntent string|nil
---@param prevIntentAge number|nil
---@return string bestIntent
---@return number bestScore
---@return table scores
function SB.EvaluateIntents(ctx, prevIntent, prevIntentAge)
	local C = getCurves()
	local hpFrac = clamp01(ctx.hpFrac or 1)
	local dangerCount = ctx.dangerousEnemies or 0
	local nearestEnemyDist = ctx.nearestEnemyDist or 2000
	local role = ctx.role or SB.ROLES.ASSAULT

	-- 1. extract_escape
	local extractScore = ctx.escapeOpen and 1.35 or 0

	-- 2. kite_retreat (immediate melee pressure)
	local kiteScore = 0
	if dangerCount > 0 then
		scratchFactors[1] = C.Inverse(nearestEnemyDist, 180)
		scratchFactors[2] = 0.72 + clamp01(dangerCount / 3) * 0.28
		scratchFactors[3] = 0.75 + (1 - hpFrac) * 0.25
		kiteScore = C.CompensatedProduct(scratchFactors, 3) * 1.18
	end

	-- 3. rescue_downed (only when elected rescuer & safe enough)
	local rescueScore = 0
	if ctx.hasRescueTask and dangerCount == 0 and hpFrac >= SB.RESCUE_ABORT_HP_FRAC then
		scratchFactors[1] = C.Inverse(ctx.rescueDist or 400, 450) * 0.5 + 0.5
		scratchFactors[2] = hpFrac * 0.45 + 0.55
		scratchFactors[3] = (role == SB.ROLES.MEDIC) and 1.0 or 0.88
		rescueScore = C.CompensatedProduct(scratchFactors, 3) * 1.06
	end

	-- 4. self_heal
	local selfHealScore = 0
	if ctx.canSelfHeal and hpFrac <= SB.SELF_HEAL_THRESHOLD then
		scratchFactors[1] = C.Quadratic(1 - hpFrac, 1.35, false)
		scratchFactors[2] = (dangerCount == 0) and 0.96 or 0.65
		selfHealScore = C.CompensatedProduct(scratchFactors, 2) * 1.04
	end

	-- 5. heal_ally (medic role preferred, non-medic with medkit still helps when calm)
	local healAllyScore = 0
	if ctx.hasHealAllyTarget and dangerCount == 0 then
		local allyHpFrac = clamp01(ctx.healAllyHpFrac or 0.5)
		scratchFactors[1] = C.Quadratic(1 - allyHpFrac, 1.2, false)
		scratchFactors[2] = C.Inverse(ctx.healAllyDist or 300, 500) * 0.5 + 0.5
		scratchFactors[3] = (role == SB.ROLES.MEDIC) and 1.0 or 0.65
		healAllyScore = C.CompensatedProduct(scratchFactors, 3) * 0.96
	end

	-- 6. repair_defense (conservative engineer — finish repairing to 100%, don't quit halfway!)
	local repairScore = 0
	if ctx.hasRepairTarget and dangerCount == 0 then
		local dmgFrac = clamp01(ctx.repairDamageFrac or 0.4)
		local calmBreak = (ctx.waveActive == false) or (nearestEnemyDist > 700)
		local baseUrgency = (role == SB.ROLES.ENGINEER or calmBreak) and (0.80 + dmgFrac * 0.20) or (0.55 + dmgFrac * 0.45)
		scratchFactors[1] = baseUrgency
		scratchFactors[2] = C.Inverse(ctx.repairDist or 400, 700) * 0.45 + 0.55
		scratchFactors[3] = (role == SB.ROLES.ENGINEER) and 1.0 or (calmBreak and 0.90 or 0.62)
		repairScore = C.CompensatedProduct(scratchFactors, 3) * (calmBreak and 0.98 or 0.92)
	end

	-- 7. resupply_shop (real economy ammo top-up, shop visit, or remantler weapon upgrade)
	local supplyScore = 0
	if ctx.hasSupplyTarget and dangerCount == 0 then
		local calmBreak = (ctx.waveActive == false) or (nearestEnemyDist > 650)
		local urgency, weight = 0, 0
		if ctx.needsAmmo then
			urgency = 0.92
			weight = 0.92
		elseif ctx.canShopUpgrade then
			if calmBreak or ctx.needsRoleTool then
				urgency = 0.86
				weight = 0.82
			else
				urgency = 0.76
				weight = 0.78
			end
		elseif ctx.canRemantleUpgrade and calmBreak then
			urgency = 0.82
			weight = 0.79
		end
		if urgency > 0 then
			scratchFactors[1] = urgency
			scratchFactors[2] = C.Inverse(ctx.supplyDist or 400, 700) * 0.5 + 0.5
			supplyScore = C.CompensatedProduct(scratchFactors, 2) * weight
		end
	end

	-- 8. hold_defense (baseline)
	local holdScore = 0.52

	scratchScores.extract_escape = extractScore
	scratchScores.kite_retreat = kiteScore
	scratchScores.rescue_downed = rescueScore
	scratchScores.self_heal = selfHealScore
	scratchScores.heal_ally = healAllyScore
	scratchScores.repair_defense = repairScore
	scratchScores.resupply_shop = supplyScore
	scratchScores.hold_defense = holdScore

	-- Inertia + decaying momentum when previous intent is still legal
	if prevIntent and scratchScores[prevIntent] and scratchScores[prevIntent] > 0 then
		local age = mathMax(0, prevIntentAge or 0)
		local momentum = SB.MOMENTUM_MAX_BONUS * clamp01(1 - (age / SB.MOMENTUM_WINDOW))
		scratchScores[prevIntent] = scratchScores[prevIntent] + SB.INERTIA_BONUS + momentum
	end

	local bestIntent = "hold_defense"
	local bestScore = -1
	for i = 1, #INTENT_ORDER do
		local name = INTENT_ORDER[i]
		local sc = scratchScores[name] or 0
		if sc > bestScore then
			bestScore = sc
			bestIntent = name
		end
	end

	return bestIntent, bestScore, scratchScores
end

--------------------------------------------------------------------------------
-- 10. Runtime Think Entry (called from Survivor_Fallback.ThinkFunction)
--------------------------------------------------------------------------------
local scratchCtx = {}
local scratchSurvBots = {}
local scratchRealHumans = {}
local scratchCandidates = {}
local scratchLosTrace = { mask = MASK_SOLID_BRUSHONLY }

local function clearTail(tbl, newLen)
	for i = newLen + 1, #tbl do
		tbl[i] = nil
	end
end

---Run one tactical decision update for a survivor bot.
---Populates `mem.Volatile` fields (`SurvIntent`, `SurvRole`, `RescueTarget`, `HealTarget`,
---`SelfHeal`, `RepairTarget`, `RepairTool`, `SupplyTarget`, `SupplyType`, `CoverTarget`)
---and updates path/target goals.
function SB.EvaluateThink(bot, handler, state)
	local mem = bot.D3bot_Mem
	if not mem then return false end
	local vol = mem.Volatile
	if not vol then return false end

	local now = CurTime()
	local botPos = bot:GetPos()
	local wc = D3bot.WorldCache
	local nav = D3bot.NavGraph
	local gm = GAMEMODE

	local role = SB.GetBotRole(bot, now)
	vol.SurvRole = role

	-- Ensure bots spawning pre-round / wave 1 receive legitimate Worth starting gear
	-- (per-bot isolated flag avoids GMod's shared-SteamID64 CheckedOut collision).
	if not bot.D3bot_WorthCheckedOut and D3bot.SurvivorRealEconomy ~= false then
		SB.EnsureBotStartingLoadout(bot, role)
	end

	local humans = wc and wc.GetHumans and wc.GetHumans() or {}
	local survBots = scratchSurvBots
	local realHumans = scratchRealHumans
	local sbCount, rhCount = 0, 0
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and h.Alive and h:Alive() then
			if h.D3bot_Mem then
				sbCount = sbCount + 1
				survBots[sbCount] = h
			else
				rhCount = rhCount + 1
				realHumans[rhCount] = h
			end
		end
	end
	clearTail(survBots, sbCount)
	clearTail(realHumans, rhCount)

	local maxHp = bot.GetMaxHealth and bot:GetMaxHealth() or 100
	local hp = bot.Health and bot:Health() or maxHp
	local hpFrac = (maxHp > 0) and clamp01(hp / maxHp) or 1

	-- Downed rescue election (cooperative: 1 rescuer + squad cover)
	local downedHumans = (D3bot.Director and D3bot.Director.GetDownedHumans and D3bot.Director.GetDownedHumans()) or {}
	local rescueMode, rescuePl = SB.EvaluateRescue(bot, #state.dangerousEnemies, hpFrac, downedHumans, survBots, handler)
	vol.CoverTarget = (rescueMode == "cover") and rescuePl or nil
	local coverPos = nil
	if IsValid(vol.CoverTarget) then
		coverPos = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(vol.CoverTarget)) or vol.CoverTarget:GetPos()
	end

	-- Threat-scored target selection (replaces naive closest-enemy pick)
	local bestEnemy, bestScore = nil, -1
	local nearestEnemyDist = math.huge
	local nearestEnemyPos = nil
	local bestEnemyCanShoot = false
	for i = 1, #state.closeEnemies do
		local v = state.closeEnemies[i]
		local d = botPos:Distance(v:GetPos())
		if d < nearestEnemyDist then
			nearestEnemyDist = d
			nearestEnemyPos = v:GetPos()
		end
		local canShoot = handler.CanShootTarget(bot, v)
		local sc = SB.ScoreEnemyTarget(botPos, v, d, canShoot, coverPos)
		if sc > bestScore then
			bestScore = sc
			bestEnemy = v
			bestEnemyCanShoot = canShoot
		end
	end
	if IsValid(bestEnemy) then
		if (not bestEnemyCanShoot) and #state.dangerousEnemies == 0 and nearestEnemyDist > 450 and wc and wc.GetNests then
			local nests = wc.GetNests(false)
			local targetNest = SB.FindVisibleCreeperNest(bot, nests, handler.CanShootTarget, 550)
			if IsValid(targetNest) then
				mem.AttackTgtOrNil = targetNest
			else
				mem.AttackTgtOrNil = bestEnemy
			end
		else
			mem.AttackTgtOrNil = bestEnemy
		end
	elseif #state.dangerousEnemies == 0 and wc and wc.GetNests then
		-- Opportunistic Flesh Creeper nest destruction when no immediate zombie is shootable
		local nests = wc.GetNests(false)
		local targetNest = SB.FindVisibleCreeperNest(bot, nests, handler.CanShootTarget, 850)
		if IsValid(targetNest) then
			mem.AttackTgtOrNil = targetNest
		end
	end

	-- Medic evaluation
	local medkit = SB.GetMedkit(bot)
	local healTarget, isSelfHeal = nil, false
	if IsValid(medkit) then
		healTarget, isSelfHeal = SB.FindHealTarget(bot, medkit, humans)
	end

	-- Conservative engineer evaluation (repair-only)
	local repairTarget, repairTool = nil, nil
	if role == SB.ROLES.ENGINEER or (SB.GetHammer(bot) or SB.GetWrench(bot)) then
		repairTarget, repairTool = SB.FindRepairTarget(bot)
	end

	-- Economy & resupply evaluation (distance + safety across resupply boxes, arsenal crates, sigils, remantlers)
	-- Pass full `state.enemies` (not 1200u-capped `closeEnemies`) so zombies at 1200-1820u near a 1400u station are scored!
	local gasList = wc and wc.GetGasSpawners and wc.GetGasSpawners() or {}
	local supplyTarget, supplyType, supplyDist = nil, nil, math.huge
	local upgradeWeapon = nil
	local needsAmmo = false
	local canShopUpgrade = false
	local canRemantleUpgrade = false
	local needsRoleTool = false
	if D3bot.SurvivorRealEconomy ~= false then
		needsAmmo = SB.NeedsAmmoSupply(bot)
		local points = (bot.GetPoints and bot:GetPoints()) or 0
		if needsAmmo then
			local rBox, rD2 = SB.FindResupplyBox(bot, state.enemies, gasList)
			if IsValid(rBox) then
				supplyTarget = rBox
				supplyType = "resupply"
				supplyDist = mathSqrt(rD2)
			end
		end
		if not IsValid(supplyTarget) and (needsAmmo or points >= 5)
			and (not gm or not gm.Call or gamemode.Call("PlayerCanPurchase", bot) ~= false) then
			local aStation, aD2 = SB.FindShopStation(bot, state.enemies, gasList)
			if IsValid(aStation) then
				-- Check if there is actually something worthwhile to buy
				local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
				local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
				local wave = (gm and gm.GetWave and gm:GetWave()) or 1
				local wantedItem = SB.ChooseShopPurchase(bot, role, points, wave, #cades > 0, #deps > 0)
				if wantedItem then
					supplyTarget = aStation
					supplyType = "arsenal"
					supplyDist = mathSqrt(aD2)
					canShopUpgrade = true
					if wantedItem == "ps_medkit" or wantedItem == "ps_crphmr" or wantedItem == "ps_wrench" then
						needsRoleTool = true
					end
				end
			end
		end
		-- Remantler weapon upgrade when holding enough real scrap and a safe remantler is nearby
		if not IsValid(supplyTarget) and #state.dangerousEnemies == 0 then
			local remEnt, remWep, remD2 = SB.FindUpgradeTarget(bot, state.enemies, gasList)
			if IsValid(remEnt) and IsValid(remWep) then
				supplyTarget = remEnt
				supplyType = "remantler"
				supplyDist = mathSqrt(remD2)
				upgradeWeapon = remWep
				canRemantleUpgrade = true
			end
		end
	end

	-- Opportunistic shop buy / remantle if already standing next to a station
	if D3bot.SurvivorRealEconomy ~= false and (vol.NextShopTry or 0) <= now then
		vol.NextShopTry = now + 2.0
		if SB.TryShopPurchase(bot, role) then
			vol.NextShopTry = now + 4.0
		elseif IsValid(upgradeWeapon) and bot.NearRemantler and bot:NearRemantler() and SB.TryRemantleUpgrade(bot, upgradeWeapon) then
			vol.NextShopTry = now + 4.0
		end
	end

	local escapeOpen = state.escapeOpen == true
	local rescueDist = 9999
	if rescueMode == "rescue" and IsValid(rescuePl) then
		local rp = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(rescuePl)) or rescuePl:GetPos()
		rescueDist = botPos:Distance(rp)
	end

	local healAllyHpFrac, healAllyDist = 1, 9999
	if IsValid(healTarget) and not isSelfHeal then
		local aMax = healTarget.GetMaxHealth and healTarget:GetMaxHealth() or 100
		healAllyHpFrac = (aMax > 0) and clamp01((healTarget.Health and healTarget:Health() or aMax) / aMax) or 1
		healAllyDist = botPos:Distance(healTarget:GetPos())
	end

	local repairDmgFrac, repairDist = 0, 9999
	if IsValid(repairTarget) then
		if repairTarget.GetBarricadeHealth and repairTarget.GetMaxBarricadeHealth then
			local mx = repairTarget:GetMaxBarricadeHealth() or 1
			repairDmgFrac = 1 - clamp01((repairTarget:GetBarricadeHealth() or 0) / mx)
		elseif repairTarget.GetObjectHealth and repairTarget.GetMaxObjectHealth then
			local mx = repairTarget:GetMaxObjectHealth() or 1
			repairDmgFrac = 1 - clamp01((repairTarget:GetObjectHealth() or 0) / mx)
		end
		repairDist = botPos:Distance(repairTarget:GetPos())
	end

	-- Evaluate IAUS Utility intent
	local ctx = scratchCtx
	ctx.hpFrac = hpFrac
	ctx.dangerousEnemies = #state.dangerousEnemies
	ctx.nearestEnemyDist = nearestEnemyDist
	ctx.role = role
	ctx.escapeOpen = escapeOpen
	ctx.hasRescueTask = (rescueMode == "rescue" and IsValid(rescuePl))
	ctx.rescueDist = rescueDist
	ctx.canSelfHeal = isSelfHeal and IsValid(medkit)
	ctx.hasHealAllyTarget = (IsValid(healTarget) and not isSelfHeal)
	ctx.healAllyHpFrac = healAllyHpFrac
	ctx.healAllyDist = healAllyDist
	ctx.hasRepairTarget = IsValid(repairTarget) and IsValid(repairTool)
	ctx.repairDamageFrac = repairDmgFrac
	ctx.repairDist = repairDist
	ctx.hasSupplyTarget = IsValid(supplyTarget)
	ctx.supplyDist = supplyDist
	ctx.needsAmmo = needsAmmo
	ctx.canShopUpgrade = canShopUpgrade
	ctx.canRemantleUpgrade = canRemantleUpgrade
	ctx.needsRoleTool = needsRoleTool
	ctx.waveActive = (not gm or not gm.GetWaveActive) and true or (gm:GetWaveActive() == true)

	local prevIntent = mem.SurvIntent
	local prevAge = mem.SurvIntentSince and (now - mem.SurvIntentSince) or 0
	local intent, score = SB.EvaluateIntents(ctx, prevIntent, prevAge)
	local intentChanged = (intent ~= prevIntent)
	if intentChanged then
		mem.SurvIntent = intent
		mem.SurvIntentSince = now
	end
	mem.SurvIntentScore = score

	-- Clear volatile action targets before setting active intent state
	vol.RescueTarget = nil
	vol.HealTarget = nil
	vol.SelfHeal = false
	vol.RepairTarget = nil
	vol.RepairTool = nil
	vol.SupplyTarget = nil
	vol.SupplyType = nil
	vol.UpgradeWeapon = nil
	vol.GrenadeTarget = nil
	vol.GrenadeWeapon = nil
	vol.EscapeSigil = nil
	vol.DodgeX, vol.DodgeY, vol.DodgeUrgency = 0, 0, 0

	-- Phase 2 Tactical Reflexes: dodge vector, cluster grenade check, sigil escape teleport
	if D3bot.SurvivorTactics ~= false then
		local projectiles = wc and wc.GetZombieProjectiles and wc.GetZombieProjectiles() or {}
		vol.DodgeX, vol.DodgeY, vol.DodgeUrgency = SB.ComputeDodgeVector(bot, projectiles, state.closerEnemies, gasList)

		-- Emergency sigil escape teleport (legitimate prop_obj_sigil:Use, zero cheating)
		if (vol.NextSigilEscapeTry or 0) <= now then
			local sigils = wc and wc.GetSigils and wc.GetSigils(true) or {}
			local esc = SB.FindEscapeSigil(bot, state.closerEnemies, #state.dangerousEnemies, hpFrac, sigils)
			if esc then
				vol.EscapeSigil = esc
				vol.NextSigilEscapeTry = now + 2.5
			end
		end

		-- Opportunistic cluster grenade throw (when not busy rescuing/healing/repairing)
		if not vol.EscapeSigil and #state.dangerousEnemies == 0 and (vol.NextGrenadeCheck or 0) <= now
			and (intent == "hold_defense" or intent == "kite_retreat") then
			vol.NextGrenadeCheck = now + 1.2
			local nade = SB.FindReadyGrenade(bot)
			if IsValid(nade) then
				local clusterPos, cnt = SB.FindGrenadeClusterTarget(botPos, state.closeEnemies, 3, 240, 720, 165)
				if clusterPos and cnt >= 3 then
					vol.GrenadeTarget = clusterPos
					vol.GrenadeWeapon = nade
					vol.NextGrenadeCheck = now + 4.0
				end
			end
		end
	end

	if intent == "extract_escape" then
		HTN.Abort(mem)
		if not mem.nextEscapeUpdate or mem.nextEscapeUpdate < now then
			mem.nextEscapeUpdate = now + 3.0 + math.random() * 1.5
			local escapeDoors = (wc and wc.GetEscapeDoors and wc.GetEscapeDoors()) or ents.FindByClass("prop_obj_exit")
			local closestDoor, bestDistSqr = nil, math.huge
			for i = 1, #escapeDoors do
				local door = escapeDoors[i]
				if IsValid(door) then
					local d2 = door:GetPos():DistToSqr(botPos)
					if d2 < bestDistSqr then
						bestDistSqr = d2
						closestDoor = door
					end
				end
			end
			if IsValid(closestDoor) then
				bot:D3bot_SetTgtOrNil(closestDoor, true, 16)
			end
		end
	elseif intent == "rescue_downed" and IsValid(rescuePl) then
		vol.RescueTarget = rescuePl
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "rescue_and_cover" then
			HTN.Start(mem, "rescue_and_cover", now)
		end
		if mem.SurvHTNPlan and mem.SurvHTNPlan.step == "clear_threat" and #state.dangerousEnemies == 0 then
			HTN.Advance(mem, now) -- clear_threat -> move_to_downed
		end
		local rPos = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(rescuePl)) or rescuePl:GetPos()
		bot:D3bot_SetPosTgtOrNil(rPos, 40)
	elseif intent == "self_heal" and IsValid(medkit) then
		vol.SelfHeal = true
		vol.HealTarget = bot
		if #state.dangerousEnemies > 0 and (not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.5) and nav and nav.GetNearestNode then
			mem.lastEscapePath = now
			local startNode = nav.GetNearestNode(botPos)
			if startNode then
				local esc = handler.FindEscapePath(bot, startNode, state.closerEnemies)
				if esc then
					mem.holdPathTime = now + 2.0
					bot:D3bot_SetPath(esc, false)
				end
			end
		end
	elseif intent == "heal_ally" and IsValid(healTarget) and IsValid(medkit) then
		vol.HealTarget = healTarget
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "medic_triage" then
			HTN.Start(mem, "medic_triage", now)
		end
		bot:D3bot_SetPosTgtOrNil(healTarget:GetPos(), 32)
	elseif intent == "repair_defense" and IsValid(repairTarget) and IsValid(repairTool) then
		vol.RepairTarget = repairTarget
		vol.RepairTool = repairTool
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "engineer_repair" then
			HTN.Start(mem, "engineer_repair", now)
		end
		local repPos = (repairTarget.NearestPoint and repairTarget:NearestPoint(botPos)) or repairTarget:GetPos()
		bot:D3bot_SetPosTgtOrNil(repPos, 44)
	elseif intent == "resupply_shop" and IsValid(supplyTarget) then
		vol.SupplyTarget = supplyTarget
		vol.SupplyType = supplyType
		vol.UpgradeWeapon = (supplyType == "remantler") and upgradeWeapon or nil
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "supply_run" then
			HTN.Start(mem, "supply_run", now)
		end
		bot:D3bot_SetPosTgtOrNil(supplyTarget:GetPos(), 52)
	elseif intent == "kite_retreat" then
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "kite_and_fire" then
			HTN.Start(mem, "kite_and_fire", now)
		end
		if mem.SurvHTNPlan and mem.SurvHTNPlan.step == "retreat_safe" and nearestEnemyDist > 300 then
			HTN.Advance(mem, now) -- retreat_safe -> regroup_hold
		end
		if not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.5 then
			mem.lastEscapePath = now
			local usedPath = false
			if nav and nav.GetNearestNode then
				local startNode = nav.GetNearestNode(botPos)
				if startNode then
					local escapePath = handler.FindEscapePath(bot, startNode, state.closerEnemies)
					if escapePath then
						mem.holdPathTime = now + 2.0
						bot:D3bot_SetPath(escapePath, false)
						usedPath = true
					end
				end
			end
			-- Fallback for Recast-only maps or dead-ends: kite toward a safe anchor away from threats
			if not usedPath then
				local safeAnchor = nil
				if wc then
					local cade = wc.FindNearestBarricade and wc.FindNearestBarricade(botPos, 1800) or nil
					if IsValid(cade) then
						safeAnchor = cade:GetPos()
					else
						local sig = wc.FindNearestSigil and wc.FindNearestSigil(botPos, true) or nil
						if IsValid(sig) then safeAnchor = sig:GetPos() end
					end
				end
				local retreatPt = SB.ComputeSafeRetreatPoint(botPos, state.closerEnemies, safeAnchor, gasList, 340)
				if retreatPt then
					mem.holdPathTime = now + 1.8
					bot:D3bot_SetPosTgtOrNil(retreatPt, 36)
				end
			end
		end
	else
		-- hold_defense: push to front-line barricades / real humans / sigils first!
		-- IMPORTANT: NEVER let ally spread (sox, soy) short-circuit front-line movement —
		-- otherwise bots spawned together at spawn jitter 36u forever and never advance.
		if mem.SurvHTNPlan and HTN.IsExpired(mem, now) then
			HTN.Abort(mem)
		end
		if not mem.holdPathTime or mem.holdPathTime < now then
			bot:D3bot_ResetTgt()
		end

		local gox, goy = SB.ComputeGasAvoidanceOffset(botPos, gasList, SB.GAS_AVOID_RADIUS)
		local sox, soy = SB.ComputeAllySpreadOffset(bot, humans)
		local inGasHazard = (gox * gox + goy * goy) > 400

		if inGasHazard and (mem.nextReposition or 0) < now then
			mem.nextReposition = now + 1.2
			bot:D3bot_SetPosTgtOrNil(Vector(botPos.x + gox + sox * 0.5, botPos.y + goy + soy * 0.5, botPos.z), 36)
			mem.holdPathTime = now + 2.0
		elseif IsValid(vol.CoverTarget) and coverPos and botPos:DistToSqr(coverPos) > 260 * 260
			and (mem.nextCoverMove or 0) < now then
			-- Cooperative cover positioning: move closer to downed teammate being rescued to screen zombies
			mem.nextCoverMove = now + 1.8
			bot:D3bot_SetPosTgtOrNil(Vector(coverPos.x + sox * 0.8, coverPos.y + soy * 0.8, coverPos.z), 170)
			mem.holdPathTime = now + 3.0
		elseif not mem.NextNodeOrNil and ((mem.nextHumanPath or 0) < now or bot:WaterLevel() == 3) then
			local wave = (gm and gm.GetWave and gm:GetWave()) or 0
			mem.nextHumanPath = now + ((wave <= 1) and (2.2 + math.random() * 1.5) or (4.5 + math.random() * 4.0))
			local defended = false

			-- Priority A: Multi-barricade distributed defense (avoids stacking all bots on 1 prop)
			if wc then
				local zSpawns = wc.GetZombieSpawns and wc.GetZombieSpawns() or {}
				local cades = wc.GetBarricades and wc.GetBarricades() or nil
				local chosenCade = (cades and #cades > 0)
					and SB.PickDefenseBarricade(bot, botPos, cades, humans, state.enemies, 6000, vol.DefenseCade)
					or (wc.FindNearestBarricade and wc.FindNearestBarricade(botPos, 6000) or nil)
				if IsValid(chosenCade) then
					vol.DefenseCade = chosenCade
					local cp = chosenCade:GetPos()
					local anchor = SB.ComputeSafeBarricadeSpot(cp, nearestEnemyPos, 110)
					if anchor and D3bot.SurvivorTactics ~= false then
						-- Evaluate a small 3-point arc behind the barricade with real wall-clip & LOS checks
						local dx, dy = anchor.x - cp.x, anchor.y - cp.y
						scratchCandidates[1] = anchor
						scratchCandidates[2] = Vector(anchor.x - dy * 0.65, anchor.y + dx * 0.65, anchor.z)
						scratchCandidates[3] = Vector(anchor.x + dy * 0.65, anchor.y - dx * 0.65, anchor.z)
						local bestCand, bestCandScore = nil, -math.huge
						local losStart = Vector(cp.x, cp.y, cp.z + 36)
						local candEye = Vector(0, 0, 0)
						scratchLosTrace.start = losStart
						scratchLosTrace.endpos = candEye
						scratchLosTrace.mask = MASK_SOLID_BRUSHONLY
						for ci = 1, 3 do
							local c = scratchCandidates[ci]
							local hasLOS = true
							local skipSolid = false
							if util and util.TraceLine then
								candEye.x, candEye.y, candEye.z = c.x, c.y, c.z + 36
								local tr = util.TraceLine(scratchLosTrace)
								if tr.AllSolid or tr.StartSolid then
									-- Candidate lies inside solid brush geometry: reject it
									skipSolid = true
								elseif tr.Hit then
									hasLOS = false
									if tr.HitPos then
										-- Pull candidate back out of wall geometry along the trace normal
										c = Vector(
											tr.HitPos.x + (tr.HitNormal and tr.HitNormal.x * 24 or 0),
											tr.HitPos.y + (tr.HitNormal and tr.HitNormal.y * 24 or 0),
											c.z
										)
									end
								end
							end
							if not skipSolid then
								local sc = SB.ScoreDefenseSpot(c, cp, nearestEnemyPos, gasList, zSpawns, hasLOS)
								if sc > bestCandScore then
									bestCandScore = sc
									bestCand = c
								end
							end
						end
						anchor = bestCand or anchor
					end
					if anchor and botPos:DistToSqr(anchor) > 160 * 160 then
						bot:D3bot_SetPosTgtOrNil(Vector(anchor.x + sox * 0.6, anchor.y + soy * 0.6, anchor.z), 90)
						mem.holdPathTime = now + 8
						defended = true
					end
				end
			end

			-- Priority B: Companion follow real human players immediately (especially at round start / before cades exist)
			if not defended and #realHumans > 0 then
				local closestH, bestD2 = nil, math.huge
				for i = 1, #realHumans do
					local h = realHumans[i]
					local d2 = botPos:DistToSqr(h:GetPos())
					if d2 < bestD2 then
						bestD2 = d2
						closestH = h
					end
				end
				if IsValid(closestH) and bestD2 > 220 * 220 then
					local hpPos = closestH:GetPos()
					bot:D3bot_SetPosTgtOrNil(Vector(hpPos.x + sox * 0.8, hpPos.y + soy * 0.8, hpPos.z), 120)
					mem.holdPathTime = now + 6
					defended = true
				end
			end

			-- Priority C: Uncorrupted sigil
			if not defended and wc then
				local nearestSigil, sigilDistSqr = wc.FindNearestSigil(botPos, true)
				if IsValid(nearestSigil) and sigilDistSqr > 280 * 280 then
					local sp = nearestSigil:GetPos()
					bot:D3bot_SetPosTgtOrNil(Vector(sp.x + sox * 0.5, sp.y + soy * 0.5, sp.z), 150)
					mem.holdPathTime = now + 8
					defended = true
				end
			end

			-- Priority D: Survivor-populated nav nodes
			if not defended and nav and nav.GetNearestNode then
				local startNode = nav.GetNearestNode(botPos)
				if startNode then
					local path = handler.FindPathToHuman(startNode)
					if path then
						mem.holdPathTime = now + 10
						bot:D3bot_SetPath(path, false)
					end
				end
			end

			-- Priority E: Only apply gentle spread nudge when already settled at the front line
			if not defended and (sox * sox + soy * soy) > 1600 and (mem.nextReposition or 0) < now then
				mem.nextReposition = now + 2.5
				bot:D3bot_SetPosTgtOrNil(Vector(botPos.x + sox, botPos.y + soy, botPos.z), 36)
				mem.holdPathTime = now + 2.0
			end
		end
	end

	return true
end

function SB.ResetState()
	SB._RolesByBot = {}
	SB._LastRoleAssignAt = -1
	SB._RescueClaims = {}
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_SurvivorBrain_"
	hook.Add("PreRestartRound", hookPrefix .. "Reset", function()
		SB.ResetState()
	end)
end
