-- ============================================================================
-- sv_utility_brain.lua — DEbot Utility AI (IAUS) + Lightweight HTN Runner
-- Phase 1 Decision Architecture:
--   1. Data-driven IAUS response curves & compensated utility scoring
--   2. Automatic archetype profile derivation for all 75+ ZS classes via ClassTraits
--   3. 6 continuous tactical intents with Inertia + Momentum (eliminates FSM deadlocks)
--   4. Lightweight declarative HTN task executor for multi-step tactics
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll(). Zero per-tick closures.
-- ============================================================================

D3bot.UtilityBrain = D3bot.UtilityBrain or {}
local UB = D3bot.UtilityBrain

local mathMin = math.min
local mathMax = math.max
local mathExp = math.exp
local mathAbs = math.abs

--------------------------------------------------------------------------------
-- 1. IAUS Response Curves & Compensated Product (Dave Mark / Kevin Dill)
--------------------------------------------------------------------------------
UB.Curves = {}
local C = UB.Curves

local function clamp01(x)
	if x <= 0 then return 0 end
	if x >= 1 then return 1 end
	return x
end
C.Clamp01 = clamp01

function C.Linear(x, slope, offset)
	return clamp01((x * (slope or 1)) + (offset or 0))
end

function C.Quadratic(x, exp, invert)
	local v = clamp01(x) ^ (exp or 2)
	return invert and (1 - v) or v
end

function C.Logistic(x, k, midpoint)
	local steep = k or 8
	local mid = midpoint or 0.5
	return clamp01(1 / (1 + mathExp(-steep * (x - mid))))
end

function C.Inverse(x, halfPoint)
	local hp = halfPoint or 500
	if x <= 0 then return 1 end
	return clamp01(1 / (1 + x / hp))
end

---Dave Mark's IAUS compensation factor so multi-consideration actions are not unfairly crushed.
---Any zero or negative factor vetoes the entire action immediately.
---@param factors table Array of [0, 1] scores
---@param count number|nil
---@return number
function C.CompensatedProduct(factors, count)
	local n = count or #factors
	if n <= 0 then return 0 end
	local prod = 1
	for i = 1, n do
		local f = factors[i]
		if not f or f <= 0 then
			return 0
		end
		if f > 1 then f = 1 end
		prod = prod * f
	end
	if n == 1 then return prod end
	local modFactor = 1 - (1 / n)
	local makeUpValue = (1 - prod) * modFactor
	return clamp01(prod + (makeUpValue * prod))
end

--------------------------------------------------------------------------------
-- 2. Data-Driven Archetype Profiles (Auto-Derived for All 75+ Classes)
--------------------------------------------------------------------------------
UB._ProfileCache = {}
UB._ClassOverrides = UB._ClassOverrides or {}

local ARCHETYPE_DEFAULTS = {
	boss = {
		role = "boss",
		huntBias = 1.15,
		breachBias = 1.12,
		flankBias = 0.25,
		objectiveBias = 0.15,
		ambushBias = 0.0,
		retreatBias = 0.0,
		threatSensitivity = 0.20,
	},
	breacher = {
		role = "breacher",
		huntBias = 1.00,
		breachBias = 1.25,
		flankBias = 0.60,
		objectiveBias = 0.95,
		ambushBias = 0.65,
		retreatBias = 0.15,
		threatSensitivity = 0.45,
	},
	flanker = {
		role = "flanker",
		huntBias = 1.10,
		breachBias = 0.72,
		flankBias = 1.28,
		objectiveBias = 0.90,
		ambushBias = 1.15,
		retreatBias = 0.75,
		threatSensitivity = 1.15,
	},
	ranged = {
		role = "ranged",
		huntBias = 1.00,
		breachBias = 0.88,
		flankBias = 1.05,
		objectiveBias = 1.12,
		ambushBias = 0.82,
		retreatBias = 0.70,
		threatSensitivity = 0.90,
	},
	standard = {
		role = "standard",
		huntBias = 1.00,
		breachBias = 1.00,
		flankBias = 0.85,
		objectiveBias = 0.92,
		ambushBias = 0.90,
		retreatBias = 0.40,
		threatSensitivity = 0.75,
	},
}

local function copyProfile(base, overrides)
	local p = {}
	for k, v in pairs(base) do
		p[k] = v
	end
	if overrides then
		for k, v in pairs(overrides) do
			p[k] = v
		end
	end
	return p
end

---Register a declarative Utility AI curve override for a specific zombie class name.
---@param className string
---@param overrides table
function UB.RegisterClassOverride(className, overrides)
	if not isstring(className) or not istable(overrides) then return end
	UB._ClassOverrides[string.lower(className)] = overrides
	UB._ProfileCache = {}
end

---Clear cached class profiles (called on round restart or ClassTraits refresh).
function UB.ResetProfileCache()
	UB._ProfileCache = {}
end

---Derive or retrieve cached Utility profile for a bot's current zombie class.
---@param botOrClassInfo any
---@return table profile
function UB.GetProfile(botOrClassInfo)
	local info = nil
	local cacheKey = nil
	if istable(botOrClassInfo) and botOrClassInfo.Traits then
		info = botOrClassInfo
		cacheKey = info.Index or info.Name
	elseif IsValid(botOrClassInfo) then
		local ct = D3bot.ClassTraits
		if ct and ct.GetBotClassInfo then
			info = ct.GetBotClassInfo(botOrClassInfo)
		end
		cacheKey = (info and (info.Index or info.Name)) or (botOrClassInfo.GetZombieClass and botOrClassInfo:GetZombieClass())
	end

	if cacheKey ~= nil and UB._ProfileCache[cacheKey] then
		return UB._ProfileCache[cacheKey]
	end

	local base = ARCHETYPE_DEFAULTS.standard
	if info then
		local traits = info.Traits or {}
		if info.Boss then
			base = ARCHETYPE_DEFAULTS.boss
		elseif info.RangedProfile ~= nil or traits.ranged_flesh or traits.poison_spit or traits.pukepus_vomit then
			base = ARCHETYPE_DEFAULTS.ranged
		elseif traits.pounce or traits.climb or (info.Speed and info.Speed >= 210)
			or ((info.ChaseWeight or 0) >= (info.BarricadeWeight or 0) * 1.15) then
			base = ARCHETYPE_DEFAULTS.flanker
		elseif (info.BarricadeWeight or 0) >= (info.ChaseWeight or 0) * 1.15
			or (info.Health and info.Health >= 550) or traits.charger_charge then
			base = ARCHETYPE_DEFAULTS.breacher
		end
	end

	local override = info and info.Name and UB._ClassOverrides[string.lower(info.Name)] or nil
	local profile = copyProfile(base, override)
	if cacheKey ~= nil then
		UB._ProfileCache[cacheKey] = profile
	end
	return profile
end

--------------------------------------------------------------------------------
-- 3. Tactical Intent Scoring with Inertia & Momentum
--------------------------------------------------------------------------------
UB.INERTIA_BONUS = 0.12
UB.MOMENTUM_MAX_BONUS = 0.08
UB.MOMENTUM_WINDOW = 3.5

-- Reusable scratch arrays for zero-allocation evaluation
local scratchFactors = { 0, 0, 0, 0, 0 }
local scratchScores = {}

---Pure deterministic evaluation of all 6 tactical intents for a bot context snapshot.
---Returns bestIntent, bestScore, scoresTable.
---@param ctx table
---@param profile table
---@param prevIntent string|nil
---@param prevIntentAge number|nil Seconds spent in prevIntent
---@return string bestIntent
---@return number bestScore
---@return table scores
function UB.EvaluateIntents(ctx, profile, prevIntent, prevIntentAge)
	profile = profile or ARCHETYPE_DEFAULTS.standard

	local humanDist = ctx.nearestHumanDist or 1200
	local hpFrac = clamp01(ctx.hpFrac or 1)
	local hasBarricades = ctx.hasBarricades == true
	local activeBarricadeLock = ctx.activeBarricadeLock == true
	local hasObjectives = ctx.hasObjectives == true
	local objSplitNorm = clamp01((ctx.objectiveSplitPct or 25) / 80)
	local fireThreat = clamp01(ctx.fireThreat or 0)
	local undeadDensity = clamp01(ctx.undeadDensity or 0)
	local barricadePressure = clamp01(ctx.barricadePressure or 0)
	local deathHeat = clamp01(ctx.deathHeat or 0)
	local isRescuingNearby = ctx.isRescuingNearby == true
	local waveActive = ctx.waveActive ~= false
	local waveCountdownReady = ctx.waveCountdownReady == true
	local recentlyHurt = ctx.recentlyHurt == true
	local visibleHumanClose = ctx.visibleHumanClose == true
	local ambushExhausted = ctx.ambushExhausted == true
	local ambushElapsed = ctx.ambushElapsed or 0
	local ambushMaxSec = ctx.ambushMaxSec or 12
	local isStandardMap = ctx.isStandardMap ~= false

	-- 1) hunt_human: primary aggressive pursuit, boosted by proximity & rescuing humans
	scratchFactors[1] = C.Inverse(humanDist, 700) * 0.65 + 0.35
	scratchFactors[2] = isRescuingNearby and 1.0 or 0.72
	scratchFactors[3] = activeBarricadeLock and 0.68 or 0.95
	local huntScore = C.CompensatedProduct(scratchFactors, 3) * profile.huntBias

	-- 2) breach_barricade: focused siege when locked on barricade or pressing active defense
	local breachMult = ctx.banditBreachMult or 1.0
	if breachMult < 0.75 then breachMult = 0.75 elseif breachMult > 1.35 then breachMult = 1.35 end
	local breachScore = 0
	if hasBarricades or activeBarricadeLock then
		scratchFactors[1] = activeBarricadeLock and 0.96 or (0.35 + barricadePressure * 0.55)
		scratchFactors[2] = C.Inverse(humanDist, 900) * 0.5 + 0.5
		scratchFactors[3] = 0.55 + hpFrac * 0.45
		breachScore = C.CompensatedProduct(scratchFactors, 3) * profile.breachBias * breachMult
	end

	-- 3) flank_route: route around killboxes when fire threat, death heat, or choke congestion is high
	local flankMult = ctx.banditFlankMult or 1.0
	if flankMult < 0.75 then flankMult = 0.75 elseif flankMult > 1.35 then flankMult = 1.35 end
	local flankScore = 0
	local congestion = clamp01(fireThreat * 0.55 + deathHeat * 0.35 + undeadDensity * 0.45)
	if congestion >= 0.25 and not activeBarricadeLock and humanDist > 160 then
		scratchFactors[1] = C.Logistic(congestion, 7, 0.45)
		scratchFactors[2] = clamp01(profile.threatSensitivity)
		scratchFactors[3] = C.Linear(humanDist / 1200, 0.7, 0.3)
		flankScore = C.CompensatedProduct(scratchFactors, 3) * profile.flankBias * flankMult
	end

	-- 4) attack_objective: pressure uncorrupted sigils / turrets / crates
	local objScore = 0
	if hasObjectives and objSplitNorm > 0 and not visibleHumanClose then
		scratchFactors[1] = 0.30 + objSplitNorm * 0.70
		scratchFactors[2] = (humanDist > 420) and 0.92 or 0.45
		scratchFactors[3] = 0.65 + barricadePressure * 0.35
		objScore = C.CompensatedProduct(scratchFactors, 3) * profile.objectiveBias
	end

	-- 5) ambush_choke: smooth utility with strict hard vetoes (zero deadlocks!)
	local ambushScore = 0
	local ambushVetoed = (not isStandardMap)
		or (not waveActive)
		or (not hasBarricades)
		or (not waveCountdownReady and prevIntent ~= "ambush_choke")
		or recentlyHurt
		or visibleHumanClose
		or activeBarricadeLock
		or (humanDist <= 350)
		or (ambushExhausted and prevIntent ~= "ambush_choke")
		or (prevIntent == "ambush_choke" and ambushElapsed > ambushMaxSec)
		or (profile.ambushBias <= 0)
	if not ambushVetoed then
		local remainFrac = clamp01(1 - (ambushElapsed / mathMax(1, ambushMaxSec)))
		scratchFactors[1] = 0.60 + remainFrac * 0.40
		scratchFactors[2] = C.Linear(hpFrac, 0.6, 0.4)
		scratchFactors[3] = C.Linear(humanDist / 900, 0.45, 0.55)
		ambushScore = C.CompensatedProduct(scratchFactors, 3) * profile.ambushBias * 1.18
	end

	-- 6) retreat_regroup: brief tactical disengage for wounded flankers/ranged under extreme fire
	local retreatScore = 0
	if profile.retreatBias > 0 and hpFrac < 0.42 and fireThreat >= 0.65 and humanDist > 140 and not activeBarricadeLock then
		scratchFactors[1] = C.Quadratic(1 - hpFrac, 1.5, false)
		scratchFactors[2] = C.Logistic(fireThreat, 8, 0.65)
		scratchFactors[3] = clamp01(profile.threatSensitivity)
		retreatScore = C.CompensatedProduct(scratchFactors, 3) * profile.retreatBias
	end

	scratchScores.hunt_human = huntScore
	scratchScores.breach_barricade = breachScore
	scratchScores.flank_route = flankScore
	scratchScores.attack_objective = objScore
	scratchScores.ambush_choke = ambushScore
	scratchScores.retreat_regroup = retreatScore

	-- Apply Inertia + decaying Momentum to current intent ONLY when not vetoed (raw > 0)
	if prevIntent and scratchScores[prevIntent] and scratchScores[prevIntent] > 0 then
		local age = mathMax(0, prevIntentAge or 0)
		local momentum = UB.MOMENTUM_MAX_BONUS * clamp01(1 - (age / UB.MOMENTUM_WINDOW))
		scratchScores[prevIntent] = scratchScores[prevIntent] + UB.INERTIA_BONUS + momentum
	end

	local bestIntent = "hunt_human"
	local bestScore = -1
	local order = { "hunt_human", "breach_barricade", "flank_route", "attack_objective", "ambush_choke", "retreat_regroup" }
	for i = 1, #order do
		local name = order[i]
		local sc = scratchScores[name] or 0
		if sc > bestScore then
			bestScore = sc
			bestIntent = name
		end
	end

	return bestIntent, bestScore, scratchScores
end

--------------------------------------------------------------------------------
-- 4. Lightweight HTN (Hierarchical Task Network) Compound Task Runner
--------------------------------------------------------------------------------
UB.HTN = {}
local HTN = UB.HTN

HTN.Plans = {
	ambush_strike = {
		steps = { "acquire_spot", "move_to_spot", "hold_watch", "spring_assault" },
		maxDuration = 14.0,
	},
	flank_assault = {
		steps = { "route_flank", "commit_push" },
		maxDuration = 10.0,
	},
	breach_assault = {
		steps = { "engage_barricade", "breakthrough_chase" },
		maxDuration = 12.0,
	},
	regroup_flank = {
		steps = { "disengage_choke", "reenter_flank" },
		maxDuration = 5.0,
	},
}

---Start or replace the active HTN plan on `mem`.
---@param mem table
---@param planName string
---@param now number
---@return table|nil plan
function HTN.Start(mem, planName, now)
	local def = HTN.Plans[planName]
	if not def or not mem then return nil end
	local plan = mem.HTNPlan
	if not plan then
		plan = {}
		mem.HTNPlan = plan
	end
	plan.name = planName
	plan.stepIndex = 1
	plan.step = def.steps[1]
	plan.startedAt = now
	plan.stepStartedAt = now
	plan.maxDuration = def.maxDuration
	return plan
end

---Advance active HTN plan to the next step; returns new step name or nil when completed.
---@param mem table
---@param now number
---@return string|nil nextStep
function HTN.Advance(mem, now)
	local plan = mem and mem.HTNPlan
	if not plan or not plan.name then return nil end
	local def = HTN.Plans[plan.name]
	if not def then
		mem.HTNPlan = nil
		return nil
	end
	local nextIdx = (plan.stepIndex or 1) + 1
	if nextIdx > #def.steps then
		mem.HTNPlan = nil
		return nil
	end
	plan.stepIndex = nextIdx
	plan.step = def.steps[nextIdx]
	plan.stepStartedAt = now
	return plan.step
end

---Abort active HTN plan cleanly.
---@param mem table
function HTN.Abort(mem)
	if mem then
		mem.HTNPlan = nil
	end
end

---Check if active HTN plan exceeded its safety maxDuration.
---@param mem table
---@param now number
---@return boolean expired
function HTN.IsExpired(mem, now)
	local plan = mem and mem.HTNPlan
	if not plan or not plan.startedAt then return false end
	return (now - plan.startedAt) > (plan.maxDuration or 12.0)
end

--------------------------------------------------------------------------------
-- 5. Runtime Think Integration (Called by Undead_Fallback.ThinkFunction)
--------------------------------------------------------------------------------
local scratchInf = {}
local scratchCtx = {}

---Evaluate Utility AI + step active HTN plan for an undead bot.
---Returns true when UtilityBrain handled ambush/flank/tactical state cleanly.
---@param bot GPlayer
---@param handler table Undead_Fallback handler
---@return boolean handled
function UB.EvaluateThink(bot, handler)
	local mem = bot and bot.D3bot_Mem
	if not mem then return false end
	local vol = mem.Volatile
	if not vol then return false end

	local now = CurTime()
	local prevIntent = mem.UtilityIntent
	local interval = (prevIntent == "ambush_choke" or vol.BehaviorState == "ambush") and 0.1 or 0.25
	if (vol.NextUtilityEval or 0) > now then
		return true
	end
	vol.NextUtilityEval = now + interval

	local gm = GAMEMODE
	local wc = D3bot.WorldCache
	local dir = D3bot.Director
	local botPos = bot:GetPos()
	local currentWave = (gm and gm.GetWave and gm:GetWave()) or 0

	if vol.AmbushWave and currentWave ~= vol.AmbushWave then
		vol.AmbushTriggered = nil
		vol.AmbushWave = nil
	end

	-- Sample Modular Influence Maps at bot's current nav node (zero-alloc scratch)
	local inf = scratchInf
	if D3bot.Influence and D3bot.Influence.SampleNode then
		D3bot.Influence.SampleNode(mem.NodeOrNil, inf)
	else
		inf.death, inf.fireThreat, inf.undeadDensity, inf.barricadePressure, inf.humanPresence = 0, 0, 0, 0, 0
	end

	local nearestHuman, nearestDist = nil, math.huge
	if D3bot.ZS and D3bot.ZS.GetClosestHuman then
		nearestHuman, nearestDist = D3bot.ZS.GetClosestHuman(botPos)
	end
	nearestDist = nearestDist or 2000

	local barricades = wc and wc.GetBarricades and wc.GetBarricades()
	local hasBarricades = barricades ~= nil and #barricades > 0
	local sigils = wc and wc.GetSigils and wc.GetSigils(true)
	local deps = wc and wc.GetDeployables and wc.GetDeployables()
	local hasObjectives = (sigils and #sigils > 0) or (deps and #deps > 0)
	local activeBarricadeLock = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now
	local recentlyHurt = vol.LastDamagedAt ~= nil and (now - vol.LastDamagedAt < 4.0)
	local waveActive = not (gm and gm.GetWaveActive and not gm:GetWaveActive())
	local isStandardMap = gm ~= nil and not gm.ZombieEscape and not gm.ObjectiveMap

	local visibleHumanClose = false
	if IsValid(nearestHuman) and nearestDist <= 450 then
		if nearestDist <= 220 then
			visibleHumanClose = true
		elseif bot.D3bot_CanSeeTarget and bot:D3bot_CanSeeTarget(nil, nearestHuman) then
			visibleHumanClose = true
		end
	end

	local isRescuingNearby = false
	if IsValid(nearestHuman) and nearestDist <= 800 and dir and dir.IsRescuing and dir.IsRescuing(nearestHuman) then
		isRescuingNearby = true
	end

	local waveCountdownReady = false
	if isStandardMap and dir and dir.ShouldStartAmbush and not vol.AmbushTriggered then
		waveCountdownReady = dir.ShouldStartAmbush(bot) == true
	end

	local maxHp = (bot.GetMaxHealth and bot:GetMaxHealth()) or 200
	local hp = (bot.Health and bot:Health()) or maxHp
	local hpFrac = (maxHp > 0) and clamp01(hp / maxHp) or 1

	local bd = D3bot.BanditDirector
	local effObjSplit = (bd and bd.GetEffectiveObjectiveSplitPct) and bd.GetEffectiveObjectiveSplitPct(D3bot.ObjectiveSplitPct) or (D3bot.ObjectiveSplitPct or 25)
	local bFlank, bBreach = 1.0, 1.0
	if bd and bd.GetUtilityMultipliers then
		bFlank, bBreach = bd.GetUtilityMultipliers()
	end

	local ctx = scratchCtx
	ctx.nearestHumanDist = nearestDist
	ctx.hpFrac = hpFrac
	ctx.hasBarricades = hasBarricades
	ctx.activeBarricadeLock = activeBarricadeLock
	ctx.hasObjectives = hasObjectives
	ctx.objectiveSplitPct = effObjSplit
	ctx.banditFlankMult = bFlank
	ctx.banditBreachMult = bBreach
	ctx.fireThreat = inf.fireThreat or 0
	ctx.undeadDensity = inf.undeadDensity or 0
	ctx.barricadePressure = inf.barricadePressure or 0
	ctx.deathHeat = inf.death or 0
	ctx.isRescuingNearby = isRescuingNearby
	ctx.waveActive = waveActive
	ctx.waveCountdownReady = waveCountdownReady
	ctx.recentlyHurt = recentlyHurt
	ctx.visibleHumanClose = visibleHumanClose
	ctx.ambushExhausted = vol.AmbushTriggered == true
	ctx.ambushElapsed = vol.AmbushStartTime and (now - vol.AmbushStartTime) or 0
	ctx.ambushMaxSec = (handler and handler.BarricadeAmbushTimeout) or 12
	ctx.isStandardMap = isStandardMap

	local profile = UB.GetProfile(bot)
	local prevAge = mem.UtilityIntentSince and (now - mem.UtilityIntentSince) or 0
	local intent, score = UB.EvaluateIntents(ctx, profile, prevIntent, prevAge)

	local intentChanged = (intent ~= prevIntent)
	if intentChanged then
		mem.UtilityIntent = intent
		mem.UtilityIntentSince = now
	end
	mem.UtilityScore = score

	-- Cleanly exit ambush if intent moved away from ambush_choke
	if vol.BehaviorState == "ambush" and intent ~= "ambush_choke" then
		vol.BehaviorState = "normal"
		vol.AmbushPosition = nil
		vol.AmbushStartTime = nil
		if dir and dir.ClearAmbush then
			dir.ClearAmbush(bot)
		end
		if mem.PosTgtOrNil then
			mem.PosTgtOrNil = nil
			mem.PosTgtProximity = nil
		end
		if mem.HTNPlan and mem.HTNPlan.name == "ambush_strike" then
			HTN.Abort(mem)
		end
		if handler and handler.RerollTarget then
			handler.RerollTarget(bot)
		end
		mem.ForceRecomputePath = true
	end

	-- Execute active intent + lightweight HTN step progression
	if intent == "ambush_choke" then
		if vol.BehaviorState ~= "ambush" then
			vol.AmbushTriggered = true
			vol.AmbushWave = currentWave
			vol.BehaviorState = "ambush"
			vol.AmbushStartTime = now
			vol.AmbushPosition = nil
			HTN.Start(mem, "ambush_strike", now)
			if dir and dir.RequestAmbushSpot then
				dir.RequestAmbushSpot(bot)
			end
		end

		local plan = mem.HTNPlan
		if not plan or plan.name ~= "ambush_strike" then
			plan = HTN.Start(mem, "ambush_strike", now)
		end

		if not vol.AmbushPosition then
			local spot = dir and dir.GetAmbushSpot and dir.GetAmbushSpot(bot) or nil
			if spot then
				vol.AmbushPosition = spot
				bot:D3bot_SetPosTgtOrNil(spot, 45)
				mem.ForceRecomputePath = true
				if plan and plan.step == "acquire_spot" then
					HTN.Advance(mem, now)
				end
			elseif vol.AmbushStartTime and (now - vol.AmbushStartTime > 4.0) then
				-- Spot search failed for 4s: abort cleanly
				vol.BehaviorState = "normal"
				vol.AmbushPosition = nil
				vol.AmbushStartTime = nil
				mem.UtilityIntent = "hunt_human"
				mem.UtilityIntentSince = now
				HTN.Abort(mem)
				if dir and dir.ClearAmbush then dir.ClearAmbush(bot) end
				if handler and handler.RerollTarget then handler.RerollTarget(bot) end
				mem.ForceRecomputePath = true
			elseif dir and dir.RequestAmbushSpot then
				dir.RequestAmbushSpot(bot)
			end
		else
			if mem.PosTgtOrNil ~= vol.AmbushPosition then
				bot:D3bot_SetPosTgtOrNil(vol.AmbushPosition, 45)
				mem.ForceRecomputePath = true
			end
			if plan and plan.step == "move_to_spot" then
				local dx = vol.AmbushPosition.x - botPos.x
				local dy = vol.AmbushPosition.y - botPos.y
				local dz = vol.AmbushPosition.z - botPos.z
				if (dx * dx + dy * dy) <= 55 * 55 and mathAbs(dz) <= 48 then
					HTN.Advance(mem, now) -- move_to_spot -> hold_watch
				end
			end
		end
	elseif intent == "flank_route" or intent == "retreat_regroup" then
		mem.UtilityFlankActive = true
		local planName = (intent == "retreat_regroup") and "regroup_flank" or "flank_assault"
		if intentChanged or not mem.HTNPlan or mem.HTNPlan.name ~= planName or HTN.IsExpired(mem, now) then
			HTN.Start(mem, planName, now)
			mem.ForceRecomputePath = true
		elseif mem.HTNPlan.step == "route_flank" and nearestDist <= 340 then
			HTN.Advance(mem, now) -- route_flank -> commit_push
			mem.UtilityFlankActive = false
		end
	elseif intent == "breach_barricade" then
		mem.UtilityFlankActive = false
		if intentChanged or not mem.HTNPlan or mem.HTNPlan.name ~= "breach_assault" then
			HTN.Start(mem, "breach_assault", now)
		elseif mem.HTNPlan.step == "engage_barricade" and not activeBarricadeLock and nearestDist <= 280 then
			HTN.Advance(mem, now)
		end
	elseif intent == "attack_objective" then
		mem.UtilityFlankActive = false
		if intentChanged and handler and handler.RerollTarget then
			local curTgt = mem.TgtOrNil
			if not IsValid(curTgt) or (curTgt.IsPlayer and curTgt:IsPlayer()) then
				-- Bias toward an objective entity when transitioning into attack_objective
				local prevSplit = D3bot.ObjectiveSplitPct
				D3bot.ObjectiveSplitPct = 80
				handler.RerollTarget(bot)
				D3bot.ObjectiveSplitPct = prevSplit
				mem.ForceRecomputePath = true
			end
		end
	else
		-- hunt_human
		mem.UtilityFlankActive = false
		if mem.HTNPlan and HTN.IsExpired(mem, now) then
			HTN.Abort(mem)
		end
	end

	return true
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_UtilityBrain_"
	hook.Add("PreRestartRound", hookPrefix .. "Reset", function()
		UB.ResetProfileCache()
	end)
end
