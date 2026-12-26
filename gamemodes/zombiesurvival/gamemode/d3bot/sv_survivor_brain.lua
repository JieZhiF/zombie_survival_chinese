-- ============================================================================
-- sv_survivor_brain.lua — DEbot Survivor (Human) Utility AI (IAUS) + HTN Brain
-- Mirrors sv_utility_brain.lua architecture for TEAM_SURVIVOR / TEAM_REDEEMER:
--   1. Reuses D3bot.UtilityBrain.Curves (IAUS compensated product + inertia)
--   2. Adaptive dynamic squad roles: assault / medic / engineer
--   3. Real ZS economy (prop_arsenalcrate via zs_pointsshopbuy + prop_resupplybox)
--      with ConVar fallback (d3bot_survivor_real_economy = 0) for stress testing
--   4. Cooperative downed rescue (1 rescuer + squad cover + safe abort)
--   5. Conservative engineer (repair-only, never nails new props over player cades)
--   6. Practical medic (Primary heal ally, Secondary self-heal)
--   7. Threat-scored target selection, gas avoidance, ally line-of-fire spacing,
--      and safe inner-side barricade positioning
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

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
---@param botPos GVector
---@param enemy GPlayer
---@param dist number
---@param canShoot boolean
---@param downedAllyPos GVector|nil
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

--------------------------------------------------------------------------------
-- 6. Medic & Conservative Engineer Target Finders
--------------------------------------------------------------------------------

---Find injured teammate to heal with medical kit (never steals when ammo == 0).
function SB.FindHealTarget(bot, medkit, humans)
	if not IsValid(bot) or not IsValid(medkit) then return nil, false end
	if getMedkitAmmo(bot, medkit) <= 0 then return nil, false end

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

---Find damaged existing barricade (hammer) or deployable (wrench).
---CONSERVATIVE ENGINEER: repair-only, NEVER nails new props over player bases!
function SB.FindRepairTarget(bot)
	if not IsValid(bot) then return nil, nil end
	local wc = D3bot.WorldCache
	if not wc then return nil, nil end

	local botPos = bot:GetPos()
	local now = CurTime and CurTime() or 0
	local maxDistSqr = SB.REPAIR_SEARCH_DIST * SB.REPAIR_SEARCH_DIST

	local bestEnt, bestTool, bestScore = nil, nil, -1

	-- 1. Damaged nailed barricades (requires hammer)
	local hammer = SB.GetHammer(bot)
	if IsValid(hammer) then
		local cades = wc.GetBarricades and wc.GetBarricades() or {}
		for i = 1, #cades do
			local cade = cades[i]
			if IsValid(cade) and cade.GetBarricadeHealth and cade.GetMaxBarricadeHealth and cade.GetBarricadeRepairs then
				local cur = cade:GetBarricadeHealth() or 0
				local maxH = cade:GetMaxBarricadeHealth() or 0
				local rep = cade:GetBarricadeRepairs() or 0
				if maxH > 0 and cur > 0 and cur < maxH and rep > 0.01 then
					local d2 = botPos:DistToSqr(cade:GetPos())
					if d2 <= maxDistSqr then
						local dmgFrac = 1 - (cur / maxH)
						local score = dmgFrac * 100 - mathSqrt(d2) * 0.04 + 10
						if score > bestScore then
							bestScore = score
							bestEnt = cade
							bestTool = hammer
						end
					end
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
			if IsValid(dep) and dep.GetObjectHealth and dep.GetMaxObjectHealth then
				local cur = dep:GetObjectHealth() or 0
				local maxH = dep:GetMaxObjectHealth() or 0
				local recentlyDamaged = dep.m_LastDamaged and (now < dep.m_LastDamaged + 4)
				if maxH > 0 and cur > 0 and cur < maxH and not recentlyDamaged then
					local d2 = botPos:DistToSqr(dep:GetPos())
					if d2 <= maxDistSqr then
						local dmgFrac = 1 - (cur / maxH)
						local score = dmgFrac * 100 - mathSqrt(d2) * 0.04
						if score > bestScore then
							bestScore = score
							bestEnt = dep
							bestTool = wrench
						end
					end
				end
			end
		end
	end

	return bestEnt, bestTool
end

--------------------------------------------------------------------------------
-- 7. Real ZS Economy: Resupply Box & Arsenal Crate Points Shop
--------------------------------------------------------------------------------

local function findNearestDeployableOfClass(pos, className, maxDist)
	local wc = D3bot.WorldCache
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local best, bestDistSqr = nil, (maxDist or SB.SUPPLY_SEARCH_DIST) ^ 2
	for i = 1, #deps do
		local ent = deps[i]
		if IsValid(ent) and ent:GetClass() == className then
			local d2 = pos:DistToSqr(ent:GetPos())
			if d2 < bestDistSqr then
				bestDistSqr = d2
				best = ent
			end
		end
	end
	return best, bestDistSqr
end

function SB.FindResupplyBox(bot)
	if not IsValid(bot) then return nil, math.huge end
	local gm = GAMEMODE
	if gm and gm.GetWave and gm:GetWave() <= 0 then return nil, math.huge end
	return findNearestDeployableOfClass(bot:GetPos(), "prop_resupplybox", SB.SUPPLY_SEARCH_DIST)
end

function SB.FindArsenalCrate(bot)
	if not IsValid(bot) then return nil, math.huge end
	return findNearestDeployableOfClass(bot:GetPos(), "prop_arsenalcrate", SB.SUPPLY_SEARCH_DIST)
end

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

---Pure shop decision function: returns itemId or nil.
---NEVER purchases deployables (turrets/arsenal crates/resupply boxes) to avoid blocking human bases.
---@param bot GPlayer
---@param role string
---@param points number
---@param wave number
---@param hasDefenseCades boolean
---@param hasDeployables boolean
---@param itemsTable table|nil Override GAMEMODE.Items for unit tests
---@return string|nil itemId
function SB.ChooseShopPurchase(bot, role, points, wave, hasDefenseCades, hasDeployables, itemsTable)
	points = points or 0
	if points < 10 then return nil end
	wave = mathMax(1, wave or 1)
	local gm = GAMEMODE
	local discount = (bot and bot.ArsenalDiscount) or 1
	local classic = gm and gm.IsClassicMode and gm:IsClassicMode() or false
	local items = itemsTable or (gm and gm.Items)

	local function canAfford(id, rawPrice)
		if not rawPrice then return false end
		local cost = mathFloor(rawPrice * discount)
		if points < cost then return false end
		if gm and gm.HasItemStocks and not gm:HasItemStocks(id) then return false end
		return true
	end

	local function lookup(id)
		if itemsTable and itemsTable[id] then return itemsTable[id] end
		if FindItem then
			local it = FindItem(id)
			if it then return it end
		end
		if items then
			for i = 1, #items do
				local it = items[i]
				if it and (it.Signature == id or it.ID == id) then
					return it
				end
			end
		end
		return nil
	end

	-- 1. Role tool if missing
	if role == SB.ROLES.MEDIC and not SB.GetMedkit(bot) then
		local it = lookup("medkit")
		if it and canAfford("medkit", it.Price or 15) then
			return "medkit"
		end
	elseif role == SB.ROLES.ENGINEER and not classic then
		if hasDefenseCades and not SB.GetHammer(bot) then
			local it = lookup("crphmr")
			if it and canAfford("crphmr", it.Price or 25) then
				return "crphmr"
			end
		elseif hasDeployables and not SB.GetWrench(bot) then
			local it = lookup("wrench")
			if it and canAfford("wrench", it.Price or 20) then
				return "wrench"
			end
		end
	end

	-- 2. Primary weapon ammo if running low
	local needsAmmo, lowWep = SB.NeedsAmmoSupply(bot)
	if needsAmmo and IsValid(lowWep) then
		local ammoId = lowWep.GetPrimaryAmmoType and lowWep:GetPrimaryAmmoType() or -1
		local ammoName = (ammoId and ammoId >= 0 and game and game.GetAmmoName) and game.GetAmmoName(ammoId) or nil
		if ammoName and ammoName ~= "" then
			local shopId = "ps_" .. string.lower(ammoName)
			local it = lookup(shopId)
			if it and it.PointShop and canAfford(shopId, it.Price or 10) then
				return shopId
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
			for _, it in pairs(items) do
				if type(it) == "table" and it.PointShop and it.Category == ITEMCAT_GUNS
					and it.SWEP and not (classic and it.NoClassicMode)
					and (not it.Tier or it.Tier <= wave)
					and not (bot.HasWeapon and bot:HasWeapon(it.SWEP)) then
					local id = it.Signature or it.ID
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
---@return GVector|nil aimPos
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

	-- 7. resupply_shop (real economy ammo top-up or shop visit)
	local supplyScore = 0
	if ctx.hasSupplyTarget and dangerCount == 0 then
		local urgency = ctx.needsAmmo and 0.92 or (ctx.canShopUpgrade and 0.68 or 0)
		if urgency > 0 then
			scratchFactors[1] = urgency
			scratchFactors[2] = C.Inverse(ctx.supplyDist or 400, 700) * 0.5 + 0.5
			supplyScore = C.CompensatedProduct(scratchFactors, 2) * (ctx.needsAmmo and 0.92 or 0.72)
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

	local humans = wc and wc.GetHumans and wc.GetHumans() or {}
	local survBots = {}
	local realHumans = {}
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and h.Alive and h:Alive() then
			if h.D3bot_Mem then
				survBots[#survBots + 1] = h
			else
				realHumans[#realHumans + 1] = h
			end
		end
	end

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
		end
	end
	if IsValid(bestEnemy) then
		mem.AttackTgtOrNil = bestEnemy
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

	-- Economy & resupply evaluation
	local supplyTarget, supplyType, supplyDist = nil, nil, math.huge
	local needsAmmo = false
	local canShopUpgrade = false
	if D3bot.SurvivorRealEconomy ~= false then
		needsAmmo = SB.NeedsAmmoSupply(bot)
		local points = (bot.GetPoints and bot:GetPoints()) or 0
		if needsAmmo then
			local rBox, rD2 = SB.FindResupplyBox(bot)
			if IsValid(rBox) then
				supplyTarget = rBox
				supplyType = "resupply"
				supplyDist = mathSqrt(rD2)
			end
		end
		if not IsValid(supplyTarget) and (needsAmmo or points >= 20)
			and (not gm or not gm.Call or gamemode.Call("PlayerCanPurchase", bot) ~= false) then
			local aCrate, aD2 = SB.FindArsenalCrate(bot)
			if IsValid(aCrate) then
				-- Check if there is actually something worthwhile to buy
				local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
				local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
				local wave = (gm and gm.GetWave and gm:GetWave()) or 1
				local wantedItem = SB.ChooseShopPurchase(bot, role, points, wave, #cades > 0, #deps > 0)
				if wantedItem then
					supplyTarget = aCrate
					supplyType = "arsenal"
					supplyDist = mathSqrt(aD2)
					canShopUpgrade = true
				end
			end
		end
	end

	-- Opportunistic shop buy if already standing next to an arsenal crate
	if D3bot.SurvivorRealEconomy ~= false and (vol.NextShopTry or 0) <= now then
		vol.NextShopTry = now + 2.0
		if SB.TryShopPurchase(bot, role) then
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
	vol.GrenadeTarget = nil
	vol.GrenadeWeapon = nil
	vol.EscapeSigil = nil
	vol.DodgeX, vol.DodgeY, vol.DodgeUrgency = 0, 0, 0

	-- Phase 2 Tactical Reflexes: dodge vector, cluster grenade check, sigil escape teleport
	if D3bot.SurvivorTactics ~= false then
		local gasList = wc and wc.GetGasSpawners and wc.GetGasSpawners() or {}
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
			local escapeDoors = ents.FindByClass("prop_obj_exit")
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
		bot:D3bot_SetPosTgtOrNil(repairTarget:GetPos(), 58)
	elseif intent == "resupply_shop" and IsValid(supplyTarget) then
		vol.SupplyTarget = supplyTarget
		vol.SupplyType = supplyType
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "supply_run" then
			HTN.Start(mem, "supply_run", now)
		end
		bot:D3bot_SetPosTgtOrNil(supplyTarget:GetPos(), 52)
	elseif intent == "kite_retreat" then
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "kite_and_fire" then
			HTN.Start(mem, "kite_and_fire", now)
		end
		if (not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.6) and nav and nav.GetNearestNode then
			mem.lastEscapePath = now
			local startNode = nav.GetNearestNode(botPos)
			if startNode then
				local escapePath = handler.FindEscapePath(bot, startNode, state.closerEnemies)
				if escapePath then
					mem.holdPathTime = now + 2.0
					bot:D3bot_SetPath(escapePath, false)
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

		local gasList = wc and wc.GetGasSpawners and wc.GetGasSpawners() or {}
		local gox, goy = SB.ComputeGasAvoidanceOffset(botPos, gasList, SB.GAS_AVOID_RADIUS)
		local sox, soy = SB.ComputeAllySpreadOffset(bot, humans)
		local inGasHazard = (gox * gox + goy * goy) > 400

		if inGasHazard and (mem.nextReposition or 0) < now then
			mem.nextReposition = now + 1.2
			bot:D3bot_SetPosTgtOrNil(Vector(botPos.x + gox + sox * 0.5, botPos.y + goy + soy * 0.5, botPos.z), 36)
			mem.holdPathTime = now + 2.0
		elseif not mem.NextNodeOrNil and ((mem.nextHumanPath or 0) < now or bot:WaterLevel() == 3) then
			local wave = (gm and gm.GetWave and gm:GetWave()) or 0
			mem.nextHumanPath = now + ((wave <= 1) and (2.2 + math.random() * 1.5) or (4.5 + math.random() * 4.0))
			local defended = false

			-- Priority A: Best-scored safe inner side of nearest barricade (wide 6000u search for large ZS maps)
			if wc then
				local zSpawns = wc.GetZombieSpawns and wc.GetZombieSpawns() or {}
				local nearestCade = wc.FindNearestBarricade(botPos, 6000)
				if IsValid(nearestCade) then
					local cp = nearestCade:GetPos()
					local anchor = SB.ComputeSafeBarricadeSpot(cp, nearestEnemyPos, 110)
					if anchor and D3bot.SurvivorTactics ~= false then
						-- Evaluate a small 3-point arc behind the barricade (center, left flank, right flank)
						local dx, dy = anchor.x - cp.x, anchor.y - cp.y
						local candidates = {
							anchor,
							Vector(anchor.x - dy * 0.65, anchor.y + dx * 0.65, anchor.z),
							Vector(anchor.x + dy * 0.65, anchor.y - dx * 0.65, anchor.z),
						}
						local bestCand, bestCandScore = anchor, -math.huge
						for ci = 1, #candidates do
							local c = candidates[ci]
							local sc = SB.ScoreDefenseSpot(c, cp, nearestEnemyPos, gasList, zSpawns, true)
							if sc > bestCandScore then
								bestCandScore = sc
								bestCand = c
							end
						end
						anchor = bestCand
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
