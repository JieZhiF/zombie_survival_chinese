-- ============================================================================
-- sv_bandit_director.lua — DEbot Online Contextual Bandit Macro Director
-- Phase 2 Zero-Training Adaptive Strategy Layer:
--   - Zero human telemetry: observes only server-side match combat deltas
--   - Discrete 4-bucket tactical context (barricades, human spread, wave)
--   - Discounted UCB1 across 5 hard-clamped macro strategy arms
--   - Per-map JSON persistence under garrysmod/data/d3bot/bandit/<map>.json
--   - Instant neutral fallback when disabled, idle, or on corrupted JSON
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.BanditDirector = D3bot.BanditDirector or {}
local BD = D3bot.BanditDirector

local mathMax = math.max
local mathMin = math.min
local mathSqrt = math.sqrt
local mathLog = math.log

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

BD.EVAL_INTERVAL = 25.0
BD.DISCOUNT_GAMMA = 0.96
BD.EXPLORATION_C = 0.85
BD.SAVE_DIR = "d3bot/bandit"

-- Hard safety clamps so online adaptation can never produce degenerate bot behavior
BD.CLAMP_OBJ_MIN = 0
BD.CLAMP_OBJ_MAX = 80
BD.CLAMP_MULT_MIN = 0.75
BD.CLAMP_MULT_MAX = 1.35

BD.ARMS = {
	{
		id = "balanced",
		rerollBias = "auto",
		objectiveSplitOffset = 0,
		flankMult = 1.0,
		breachMult = 1.0,
	},
	{
		id = "siege_breach",
		rerollBias = "barricade",
		objectiveSplitOffset = -5,
		flankMult = 0.85,
		breachMult = 1.25,
	},
	{
		id = "flank_harass",
		rerollBias = "chase",
		objectiveSplitOffset = 5,
		flankMult = 1.28,
		breachMult = 0.90,
	},
	{
		id = "objective_split",
		rerollBias = "balanced",
		objectiveSplitOffset = 15,
		flankMult = 1.05,
		breachMult = 0.95,
	},
	{
		id = "overwhelm_rush",
		rerollBias = "chase",
		objectiveSplitOffset = -10,
		flankMult = 0.95,
		breachMult = 1.10,
	},
}

BD.ARM_BY_ID = {}
for i = 1, #BD.ARMS do
	BD.ARM_BY_ID[BD.ARMS[i].id] = BD.ARMS[i]
end

local NEUTRAL_ARM = BD.ARM_BY_ID.balanced

BD.BUCKETS = {
	"open_roam",
	"fortress_light",
	"fortress_heavy",
	"late_wave_siege",
}

local function makeEmptyBucketState()
	local arms = {}
	for i = 1, #BD.ARMS do
		arms[BD.ARMS[i].id] = { pulls = 0, rewardSum = 0 }
	end
	return {
		totalPulls = 0,
		arms = arms,
	}
end

local function makeFreshStats()
	local stats = {}
	for i = 1, #BD.BUCKETS do
		stats[BD.BUCKETS[i]] = makeEmptyBucketState()
	end
	return stats
end

BD._Stats = BD._Stats or makeFreshStats()
BD._ActiveBucket = BD._ActiveBucket or "open_roam"
BD._ActiveArmId = BD._ActiveArmId or "balanced"
BD._LastReward = BD._LastReward or 0
BD._LastEvalTime = BD._LastEvalTime or 0
BD._EpochDirty = false
BD._LoadedMap = nil

BD._Metrics = BD._Metrics or {
	humanDamage = 0,
	barricadeDamage = 0,
	barricadeBreaks = 0,
	humanKills = 0,
	zombieDeaths = 0,
}

---Reset epoch combat counters to zero.
function BD.ResetEpochMetrics()
	local m = BD._Metrics
	m.humanDamage = 0
	m.barricadeDamage = 0
	m.barricadeBreaks = 0
	m.humanKills = 0
	m.zombieDeaths = 0
end

---Reset all learned arm statistics to neutral defaults.
function BD.ResetStats()
	BD._Stats = makeFreshStats()
	BD._ActiveBucket = "open_roam"
	BD._ActiveArmId = "balanced"
	BD._LastReward = 0
	BD._EpochDirty = false
	BD.ResetEpochMetrics()
end

---Returns true when BanditDirector is enabled in runtime config.
---@return boolean
function BD.IsEnabled()
	return D3bot.UseBanditDirector ~= false
end

---Classify current macro server state into one of 4 discrete context buckets.
---Zero player identity / trajectory data is inspected or stored.
---@param snapshot table { barricadeCount, humanSpread, wave }
---@return string bucket
function BD.ClassifyContext(snapshot)
	local cadeCount = (snapshot and snapshot.barricadeCount) or 0
	local spread = (snapshot and snapshot.humanSpread) or 600
	local wave = (snapshot and snapshot.wave) or 1

	if wave >= 4 and cadeCount >= 4 then
		return "late_wave_siege"
	end
	if cadeCount >= 6 or (cadeCount >= 3 and spread <= 420) then
		return "fortress_heavy"
	end
	if cadeCount >= 2 then
		return "fortress_light"
	end
	return "open_roam"
end

---Compute bounded [0, 1] scalar reward from server-side epoch combat deltas.
---@param metrics table { humanDamage, barricadeDamage, barricadeBreaks, humanKills, zombieDeaths }
---@return number reward
---@return boolean hasSignal
function BD.ComputeReward(metrics)
	if not istable(metrics) then return 0, false end
	local hDmg = mathMax(0, tonumber(metrics.humanDamage) or 0)
	local bDmg = mathMax(0, tonumber(metrics.barricadeDamage) or 0)
	local bBrk = mathMax(0, tonumber(metrics.barricadeBreaks) or 0)
	local hKill = mathMax(0, tonumber(metrics.humanKills) or 0)
	local zDeath = mathMax(0, tonumber(metrics.zombieDeaths) or 0)

	local totalActivity = hDmg + bDmg + bBrk + hKill + zDeath
	if totalActivity <= 0 then
		return 0, false
	end

	local pressure = (hDmg / 250.0) + (bDmg / 400.0) + (bBrk * 0.45) + (hKill * 1.20)
	local cost = 1.0 + (zDeath * 0.25)
	local ratio = pressure / cost
	local reward = clamp(ratio / (1.0 + ratio), 0.0, 1.0)
	return reward, true
end

local function ensureBucket(bucket)
	local st = BD._Stats[bucket]
	if not st then
		st = makeEmptyBucketState()
		BD._Stats[bucket] = st
	end
	return st
end

---Record a bounded reward for `(bucket, armId)` using Discounted UCB1 decay.
---@param bucket string
---@param armId string
---@param reward number
---@return boolean ok
function BD.RecordReward(bucket, armId, reward)
	if not bucket or not BD.ARM_BY_ID[armId] then return false end
	local r = clamp(tonumber(reward) or 0, 0.0, 1.0)
	local st = ensureBucket(bucket)
	local gamma = BD.DISCOUNT_GAMMA

	local total = 0
	for i = 1, #BD.ARMS do
		local id = BD.ARMS[i].id
		local entry = st.arms[id]
		if not entry then
			entry = { pulls = 0, rewardSum = 0 }
			st.arms[id] = entry
		end
		entry.pulls = entry.pulls * gamma
		entry.rewardSum = entry.rewardSum * gamma
		if id == armId then
			entry.pulls = entry.pulls + 1.0
			entry.rewardSum = entry.rewardSum + r
		end
		total = total + entry.pulls
	end
	st.totalPulls = total
	BD._LastReward = r
	BD._EpochDirty = true
	return true
end

---Select the highest-UCB1 arm for `bucket` (explores any untried arm first).
---@param bucket string
---@return table arm
function BD.SelectArm(bucket)
	local st = ensureBucket(bucket or "open_roam")
	local totalPulls = mathMax(1.0, st.totalPulls or 0)
	local logTotal = mathLog(totalPulls)
	local c = BD.EXPLORATION_C

	local bestArm = NEUTRAL_ARM
	local bestScore = -math.huge

	for i = 1, #BD.ARMS do
		local arm = BD.ARMS[i]
		local entry = st.arms[arm.id]
		local pulls = entry and entry.pulls or 0
		if pulls < 0.5 then
			return arm
		end
		local mean = (entry.rewardSum or 0) / pulls
		local bonus = c * mathSqrt(mathMax(0, logTotal) / pulls)
		local ucb = mean + bonus
		if ucb > bestScore then
			bestScore = ucb
			bestArm = arm
		end
	end

	return bestArm
end

---Return the currently active arm (instant neutral fallback when disabled).
---@return table arm
function BD.GetActiveArm()
	if not BD.IsEnabled() then
		return NEUTRAL_ARM
	end
	return BD.ARM_BY_ID[BD._ActiveArmId] or NEUTRAL_ARM
end

---Return clamped effective ObjectiveSplitPct combining base ConVar + Bandit offset.
---@param basePct number|nil
---@return number
function BD.GetEffectiveObjectiveSplitPct(basePct)
	local base = tonumber(basePct)
	if base == nil then
		base = tonumber(D3bot.ObjectiveSplitPct) or 25
	end
	if not BD.IsEnabled() then
		return clamp(base, BD.CLAMP_OBJ_MIN, BD.CLAMP_OBJ_MAX)
	end
	local arm = BD.GetActiveArm()
	local offset = tonumber(arm.objectiveSplitOffset) or 0
	return clamp(base + offset, BD.CLAMP_OBJ_MIN, BD.CLAMP_OBJ_MAX)
end

---Return clamped UtilityBrain `(flankMult, breachMult)` multipliers.
---@return number flankMult
---@return number breachMult
function BD.GetUtilityMultipliers()
	if not BD.IsEnabled() then
		return 1.0, 1.0
	end
	local arm = BD.GetActiveArm()
	local flank = clamp(tonumber(arm.flankMult) or 1.0, BD.CLAMP_MULT_MIN, BD.CLAMP_MULT_MAX)
	local breach = clamp(tonumber(arm.breachMult) or 1.0, BD.CLAMP_MULT_MIN, BD.CLAMP_MULT_MAX)
	return flank, breach
end

---Return active reroll bias ("auto" | "barricade" | "chase" | "balanced").
---@return string
function BD.GetRerollBias()
	if not BD.IsEnabled() then
		return "auto"
	end
	local arm = BD.GetActiveArm()
	return arm.rerollBias or "auto"
end

--------------------------------------------------------------------------------
-- Live World Snapshot & Epoch Step
--------------------------------------------------------------------------------

---Gather live server-side world context snapshot (zero ents.GetAll()).
---@return table snapshot
function BD.SampleWorldContext()
	local wc = D3bot.WorldCache
	local gm = GAMEMODE
	local barricades = wc and wc.GetBarricades and wc.GetBarricades() or nil
	local humans = wc and wc.GetHumans and wc.GetHumans() or nil
	local humanCount = humans and #humans or 0

	local spread = 600
	if humanCount >= 2 then
		local cx, cy, cz = 0, 0, 0
		local validCount = 0
		for i = 1, humanCount do
			local h = humans[i]
			if IsValid(h) and h.GetPos then
				local p = h:GetPos()
				cx = cx + p.x
				cy = cy + p.y
				cz = cz + p.z
				validCount = validCount + 1
			end
		end
		if validCount >= 2 then
			cx = cx / validCount
			cy = cy / validCount
			cz = cz / validCount
			local distSum = 0
			for i = 1, humanCount do
				local h = humans[i]
				if IsValid(h) and h.GetPos then
					local p = h:GetPos()
					local dx, dy, dz = p.x - cx, p.y - cy, p.z - cz
					distSum = distSum + mathSqrt(dx * dx + dy * dy + dz * dz)
				end
			end
			spread = distSum / validCount
		end
	elseif humanCount == 1 then
		spread = 0
	end

	return {
		barricadeCount = barricades and #barricades or 0,
		humanCount = humanCount,
		humanSpread = spread,
		wave = (gm and gm.GetWave and gm:GetWave()) or 1,
		waveActive = not (gm and gm.GetWaveActive and not gm:GetWaveActive()),
	}
end

---Execute one Bandit Director epoch transition:
---1. Score previous active arm using combat deltas (skipped if idle)
---2. Re-classify live context bucket
---3. Select next active arm via Discounted UCB1
---@param snapshotOverride table|nil Optional snapshot for deterministic testing
---@return table activeArm
function BD.StepEpoch(snapshotOverride)
	if not BD.IsEnabled() then
		BD._ActiveArmId = "balanced"
		BD.ResetEpochMetrics()
		return NEUTRAL_ARM
	end

	local snap = snapshotOverride or BD.SampleWorldContext()
	local reward, hasSignal = BD.ComputeReward(BD._Metrics)
	if hasSignal and BD._ActiveBucket and BD._ActiveArmId then
		BD.RecordReward(BD._ActiveBucket, BD._ActiveArmId, reward)
	end
	BD.ResetEpochMetrics()

	local nextBucket = BD.ClassifyContext(snap)
	BD._ActiveBucket = nextBucket
	local nextArm = BD.SelectArm(nextBucket)
	BD._ActiveArmId = nextArm.id
	return nextArm
end

--------------------------------------------------------------------------------
-- Per-Map JSON Persistence (garrysmod/data/d3bot/bandit/<map>.json)
--------------------------------------------------------------------------------

local function sanitizeMapName(mapName)
	local name = tostring(mapName or (game and game.GetMap and game.GetMap()) or "unknown")
	name = string.lower(name)
	name = string.gsub(name, "[^%w_%-]", "_")
	if name == "" then name = "unknown" end
	return name
end

function BD.GetSavePath(mapName)
	return BD.SAVE_DIR .. "/" .. sanitizeMapName(mapName) .. ".json"
end

---Serialize current per-map bandit stats into a validated plain table.
---@return table
function BD.ExportState(mapName)
	local outBuckets = {}
	for i = 1, #BD.BUCKETS do
		local bName = BD.BUCKETS[i]
		local bState = BD._Stats[bName]
		if bState then
			local armsOut = {}
			for j = 1, #BD.ARMS do
				local aId = BD.ARMS[j].id
				local entry = bState.arms and bState.arms[aId]
				armsOut[aId] = {
					pulls = entry and clamp(tonumber(entry.pulls) or 0, 0, 10000) or 0,
					rewardSum = entry and clamp(tonumber(entry.rewardSum) or 0, 0, 10000) or 0,
				}
			end
			outBuckets[bName] = {
				totalPulls = clamp(tonumber(bState.totalPulls) or 0, 0, 100000),
				arms = armsOut,
			}
		end
	end
	return {
		version = 1,
		map = sanitizeMapName(mapName),
		buckets = outBuckets,
	}
end

---Import and strictly validate a decoded state table; falls back cleanly on any schema error.
---@param data any
---@return boolean ok
function BD.ImportState(data)
	if not istable(data) or data.version ~= 1 or not istable(data.buckets) then
		return false
	end

	local nextStats = makeFreshStats()
	for i = 1, #BD.BUCKETS do
		local bName = BD.BUCKETS[i]
		local srcBucket = data.buckets[bName]
		if istable(srcBucket) and istable(srcBucket.arms) then
			local dstBucket = nextStats[bName]
			local total = 0
			for j = 1, #BD.ARMS do
				local aId = BD.ARMS[j].id
				local srcArm = srcBucket.arms[aId]
				if istable(srcArm) then
					local pulls = tonumber(srcArm.pulls)
					local rSum = tonumber(srcArm.rewardSum)
					if pulls and pulls >= 0 and pulls == pulls and rSum and rSum >= 0 and rSum == rSum then
						pulls = clamp(pulls, 0, 10000)
						rSum = clamp(rSum, 0, pulls)
						dstBucket.arms[aId].pulls = pulls
						dstBucket.arms[aId].rewardSum = rSum
						total = total + pulls
					end
				end
			end
			dstBucket.totalPulls = total
		end
	end

	BD._Stats = nextStats
	BD._EpochDirty = false
	return true
end

---Persist learned per-map stats to `garrysmod/data/d3bot/bandit/<map>.json`.
---@param mapName string|nil
---@return boolean saved
function BD.SaveMapStats(mapName)
	if not (file and file.Write and util and util.TableToJSON) then
		return false
	end
	if file.CreateDir then
		file.CreateDir("d3bot")
		file.CreateDir(BD.SAVE_DIR)
	end
	local path = BD.GetSavePath(mapName)
	local payload = BD.ExportState(mapName)
	local encoded = util.TableToJSON(payload, false)
	if not isstring(encoded) or encoded == "" then
		return false
	end
	file.Write(path, encoded)
	BD._EpochDirty = false
	return true
end

---Load learned per-map stats from `garrysmod/data/d3bot/bandit/<map>.json` with safe fallback.
---@param mapName string|nil
---@return boolean loaded
function BD.LoadMapStats(mapName)
	local normMap = sanitizeMapName(mapName)
	BD._LoadedMap = normMap
	if not (file and file.Read and util and util.JSONToTable) then
		return false
	end
	local path = BD.GetSavePath(normMap)
	local raw = file.Read(path, "DATA")
	if not isstring(raw) or raw == "" then
		return false
	end
	local ok, decoded = pcall(util.JSONToTable, raw)
	if not ok or not BD.ImportState(decoded) then
		BD.ResetStats()
		return false
	end
	return true
end

---Format compact human-readable status summary.
---@return string
function BD.DebugStatus()
	local arm = BD.GetActiveArm()
	local st = BD._Stats[BD._ActiveBucket]
	local pulls = (st and st.arms and st.arms[arm.id] and st.arms[arm.id].pulls) or 0
	return string.format(
		"[BanditDirector] enabled=%s bucket=%s arm=%s (pulls=%.1f lastR=%.2f) objSplit=%d%% flank=%.2fx breach=%.2fx reroll=%s",
		tostring(BD.IsEnabled()),
		tostring(BD._ActiveBucket),
		tostring(arm.id),
		pulls,
		BD._LastReward or 0,
		BD.GetEffectiveObjectiveSplitPct(),
		arm.flankMult or 1.0,
		arm.breachMult or 1.0,
		tostring(arm.rerollBias or "auto")
	)
end

--------------------------------------------------------------------------------
-- Server Hooks (Combat Metric Accumulation + 25s Epoch Loop + Persistence)
--------------------------------------------------------------------------------
if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_BanditDirector_"

	hook.Add("InitPostEntity", hookPrefix .. "Load", function()
		BD.LoadMapStats()
	end)

	hook.Add("PreRestartRound", hookPrefix .. "RoundSave", function()
		if BD._EpochDirty then
			BD.SaveMapStats()
		end
		BD.ResetEpochMetrics()
		BD._LastEvalTime = 0
	end)

	hook.Add("ShutDown", hookPrefix .. "ShutDownSave", function()
		if BD._EpochDirty then
			BD.SaveMapStats()
		end
	end)

	hook.Add("EntityTakeDamage", hookPrefix .. "Damage", function(ent, dmg)
		if D3bot.IsEnabledCached == false or not BD.IsEnabled() then return end
		if not IsValid(ent) or not dmg or not dmg.GetAttacker then return end
		local attacker = dmg:GetAttacker()
		if not IsValid(attacker) or not attacker:IsPlayer() or attacker:Team() ~= TEAM_UNDEAD then return end
		local amount = dmg.GetDamage and dmg:GetDamage() or 0
		if amount <= 0 then return end

		if ent:IsPlayer() and ent:Team() == (TEAM_HUMAN or TEAM_SURVIVOR) then
			BD._Metrics.humanDamage = BD._Metrics.humanDamage + amount
		else
			local wc = D3bot.WorldCache
			if (wc and wc.IsBarricadeEntity and wc.IsBarricadeEntity(ent))
				or (wc and wc.IsDeployable and wc.IsDeployable(ent)) then
				BD._Metrics.barricadeDamage = BD._Metrics.barricadeDamage + amount
			end
		end
	end)

	hook.Add("PropBroken", hookPrefix .. "PropBroken", function()
		if D3bot.IsEnabledCached == false or not BD.IsEnabled() then return end
		BD._Metrics.barricadeBreaks = BD._Metrics.barricadeBreaks + 1
	end)

	hook.Add("PlayerDeath", hookPrefix .. "Death", function(victim)
		if D3bot.IsEnabledCached == false or not BD.IsEnabled() then return end
		if not IsValid(victim) or not victim.Team then return end
		local t = victim:Team()
		if t == (TEAM_HUMAN or TEAM_SURVIVOR) then
			BD._Metrics.humanKills = BD._Metrics.humanKills + 1
		elseif t == TEAM_UNDEAD then
			BD._Metrics.zombieDeaths = BD._Metrics.zombieDeaths + 1
		end
	end)

	hook.Add("Think", hookPrefix .. "EpochThink", function()
		if D3bot.IsEnabledCached == false then return end
		local now = CurTime()
		if BD._LastEvalTime == 0 then
			BD._LastEvalTime = now + BD.EVAL_INTERVAL
			return
		end
		if now < BD._LastEvalTime then return end
		BD._LastEvalTime = now + BD.EVAL_INTERVAL

		local snap = BD.SampleWorldContext()
		if snap.waveActive and snap.humanCount > 0 then
			BD.StepEpoch(snap)
		else
			BD.ResetEpochMetrics()
		end
	end)
end

if concommand and concommand.Add then
	local function reply(pl, msg)
		print(msg)
		if IsValid(pl) and pl.PrintMessage then
			pl:PrintMessage(HUD_PRINTCONSOLE, msg .. "\n")
		end
	end

	concommand.Add("d3bot_bandit_status", function(pl)
		if IsValid(pl) and not pl:IsAdmin() then return end
		reply(pl, BD.DebugStatus())
	end)

	concommand.Add("d3bot_bandit_reset", function(pl)
		if IsValid(pl) and not pl:IsAdmin() then return end
		BD.ResetStats()
		BD.SaveMapStats()
		reply(pl, "[BanditDirector] Stats reset to neutral defaults.")
	end)
end
