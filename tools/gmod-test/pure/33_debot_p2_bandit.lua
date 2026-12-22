-- ============================================================================
-- 33_debot_p2_bandit.lua — DEbot Phase 2 在线 Contextual Bandit 导演纯逻辑回归测试
-- 覆盖：
--   1. P2-CTX: 4 档宏观局势分桶（open_roam / fortress_light / fortress_heavy / late_wave_siege）
--   2. P2-REW: 无真人遥测的局内战斗奖励计算（空窗期跳过、高破防>白给、严格 [0,1] 有界）
--   3. P2-UCB: Discounted UCB1 收敛与局势翻转后的在线快速切换
--   4. P2-SAFE: 硬限幅保护（ObjectiveSplitPct 0-80%、Utility 倍率 0.75-1.35x）与关闭瞬间回退
--   5. P2-WIRE: ChooseRerollMode / UtilityBrain 集成联动与 0 路障防呆
--   6. P2-JSON: 按地图 JSON 持久化往返与损坏 JSON 兜底回退
--
-- 运行：luajit tools/gmod-test/pure/33_debot_p2_bandit.lua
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
TEAM_HUMAN = 4
TEAM_SURVIVOR = 4
OBS_MODE_NONE = 0
FL_NOTARGET = 65536
MOVETYPE_WALK = 2
MASK_SOLID = 33570827
MASK_PLAYERSOLID = 33636363

local curTime = 100.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local VecMT = {}
VecMT.__index = VecMT
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT) end
function VecMT:DistToSqr(b) local dx, dy, dz = self.x - b.x, self.y - b.y, self.z - b.z return dx * dx + dy * dy + dz * dz end
function VecMT:Distance(b) return math.sqrt(self:DistToSqr(b)) end

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	if name == "Vector" then return VecMT end
	return {}
end

-- Minimal JSON encoder/decoder matching GMod util.TableToJSON / util.JSONToTable for tests
local function encodeJson(val)
	local t = type(val)
	if t == "number" then
		if val ~= val then return "null" end
		return string.format("%.6g", val)
	elseif t == "boolean" then
		return val and "true" or "false"
	elseif t == "string" then
		return string.format("%q", val)
	elseif t == "table" then
		local parts = {}
		local keys = {}
		for k in pairs(val) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for i = 1, #keys do
			local k = keys[i]
			parts[#parts + 1] = string.format("%q:%s", tostring(k), encodeJson(val[k]))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return "null"
end

local function decodeJson(str)
	if type(str) ~= "string" then return nil end
	local pos = 1
	local len = #str
	local function skipWs()
		while pos <= len do
			local c = str:sub(pos, pos)
			if c == " " or c == "\t" or c == "\n" or c == "\r" then pos = pos + 1 else break end
		end
	end
	local parseVal
	local function parseStr()
		pos = pos + 1
		local out = {}
		while pos <= len do
			local c = str:sub(pos, pos)
			if c == '"' then pos = pos + 1; return table.concat(out) end
			if c == "\\" then
				pos = pos + 1
				out[#out + 1] = str:sub(pos, pos)
			else
				out[#out + 1] = c
			end
			pos = pos + 1
		end
		error("unterminated string")
	end
	local function parseObj()
		pos = pos + 1
		local obj = {}
		skipWs()
		if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
		while pos <= len do
			skipWs()
			if str:sub(pos, pos) ~= '"' then error("expected string key") end
			local k = parseStr()
			skipWs()
			if str:sub(pos, pos) ~= ":" then error("expected colon") end
			pos = pos + 1
			obj[k] = parseVal()
			skipWs()
			local c = str:sub(pos, pos)
			if c == "}" then pos = pos + 1; return obj end
			if c ~= "," then error("expected comma or }") end
			pos = pos + 1
		end
		error("unterminated object")
	end
	parseVal = function()
		skipWs()
		local c = str:sub(pos, pos)
		if c == "{" then return parseObj()
		elseif c == '"' then return parseStr()
		elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
		elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
		elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
		else
			local s, e = str:find("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
			if not s then error("bad token at " .. pos) end
			pos = e + 1
			return tonumber(str:sub(s, e))
		end
	end
	local ok, res = pcall(parseVal)
	if not ok then return nil end
	return res
end

local vfs = {}
file = {
	CreateDir = function() end,
	Write = function(path, content) vfs[path] = content end,
	Read = function(path) return vfs[path] end,
}
util = {
	TableToJSON = encodeJson,
	JSONToTable = decodeJson,
}
game = {
	GetMap = function() return "zs_obj_vertigo_v2" end,
}
hook = { Add = function() end }
concommand = { Add = function() end }
player = { GetAll = function() return {} end, GetBots = function() return {} end }
team = { GetPlayers = function() return {} end }
physenv = { GetGravity = function() return Vector(0, 0, -600) end }
GAMEMODE = {
	Wave = 2,
	WaveActive = true,
	GetWave = function(self) return self.Wave end,
	GetWaveActive = function(self) return self.WaveActive end,
}

D3bot = {
	UseBanditDirector = true,
	UseUtilityBrain = true,
	ObjectiveSplitPct = 25,
	WorldCache = {
		_Barricades = {},
		_Humans = {},
		GetBarricades = function() return D3bot.WorldCache._Barricades end,
		GetHumans = function() return D3bot.WorldCache._Humans end,
		IsBarricadeEntity = function(e) return e and e._barricade == true end,
		IsDeployable = function(e) return e and e._deployable == true end,
	},
}

dofile(D3DIR .. "/sv_extend_player.lua")
dofile(D3DIR .. "/sv_utility_brain.lua")
dofile(D3DIR .. "/sv_bandit_director.lua")

local BD = D3bot.BanditDirector

-- ============================================================================
-- 1. P2-CTX: Context Classification
-- ============================================================================
check(BD.ClassifyContext({ barricadeCount = 0, humanSpread = 500, wave = 1 }) == "open_roam",
	"P2-CTX.1 0 路障判定为 open_roam")
check(BD.ClassifyContext({ barricadeCount = 2, humanSpread = 600, wave = 2 }) == "fortress_light",
	"P2-CTX.2 少量路障判定为 fortress_light")
check(BD.ClassifyContext({ barricadeCount = 4, humanSpread = 300, wave = 2 }) == "fortress_heavy",
	"P2-CTX.3 高聚团+多路障判定为 fortress_heavy")
check(BD.ClassifyContext({ barricadeCount = 5, humanSpread = 350, wave = 5 }) == "late_wave_siege",
	"P2-CTX.4 波次>=4 且强防线判定为 late_wave_siege")

-- ============================================================================
-- 2. P2-REW: Combat Reward Signal
-- ============================================================================
do
	local rIdle, hasIdle = BD.ComputeReward({ humanDamage = 0, barricadeDamage = 0, barricadeBreaks = 0, humanKills = 0, zombieDeaths = 0 })
	check(rIdle == 0 and hasIdle == false, "P2-REW.1 无交战空窗期返回 hasSignal=false，避免污染统计")

	local rFeed, hasFeed = BD.ComputeReward({ humanDamage = 20, barricadeDamage = 0, barricadeBreaks = 0, humanKills = 0, zombieDeaths = 12 })
	local rBreak, hasBreak = BD.ComputeReward({ humanDamage = 450, barricadeDamage = 800, barricadeBreaks = 3, humanKills = 2, zombieDeaths = 4 })
	check(hasFeed and hasBreak and rBreak > 0.7 and rFeed < 0.1 and rBreak <= 1.0 and rFeed >= 0.0,
		"P2-REW.2 强破防奖励明显高于僵尸白给且严格有界 [0, 1]")
end

-- ============================================================================
-- 3. P2-UCB: Discounted UCB1 Convergence & Regime Shift Adaptation
-- ============================================================================
do
	BD.ResetStats()
	local snap = { barricadeCount = 6, humanSpread = 280, wave = 2 } -- fortress_heavy
	local picksLate = {}

	-- Phase A: flank_harass yields high reward (0.90), others low (0.15)
	for ep = 1, 30 do
		local arm = BD.StepEpoch(snap)
		local r = (arm.id == "flank_harass") and 0.90 or 0.15
		BD.RecordReward("fortress_heavy", arm.id, r)
		if ep > 15 then
			picksLate[arm.id] = (picksLate[arm.id] or 0) + 1
		end
	end
	check((picksLate.flank_harass or 0) >= 10,
		"P2-UCB.1 Discounted UCB1 在高收益臂 flank_harass 上稳定收敛（后 15 轮选中=" .. tostring(picksLate.flank_harass or 0) .. "）")

	-- Phase B: Defense changes -> siege_breach becomes optimal (0.94), flank_harass collapses (0.08)
	local picksShift = {}
	for ep = 1, 45 do
		local arm = BD.StepEpoch(snap)
		local r = (arm.id == "siege_breach") and 0.94 or 0.08
		BD.RecordReward("fortress_heavy", arm.id, r)
		if ep > 25 then
			picksShift[arm.id] = (picksShift[arm.id] or 0) + 1
		end
	end
	check((picksShift.siege_breach or 0) >= 12,
		"P2-UCB.2 防线局势翻转后，遗忘因子驱动策略平滑切换至 siege_breach（后 20 轮选中=" .. tostring(picksShift.siege_breach or 0) .. "）")
end

-- ============================================================================
-- 4. P2-SAFE: Safety Clamping & Instant Disable Fallback
-- ============================================================================
do
	BD._ActiveArmId = "objective_split" -- offset +15
	check(BD.GetEffectiveObjectiveSplitPct(75) == 80, "P2-SAFE.1 ObjectiveSplitPct 上限硬夹紧至 80%")

	BD._ActiveArmId = "overwhelm_rush" -- offset -10
	check(BD.GetEffectiveObjectiveSplitPct(5) == 0, "P2-SAFE.2 ObjectiveSplitPct 下限硬夹紧至 0%")

	D3bot.UseBanditDirector = false
	local fm, bm = BD.GetUtilityMultipliers()
	check(BD.GetActiveArm().id == "balanced" and fm == 1.0 and bm == 1.0 and BD.GetRerollBias() == "auto" and BD.GetEffectiveObjectiveSplitPct(25) == 25,
		"P2-SAFE.3 d3bot_bandit_director=0 时瞬间无损回退中性默认值")
	D3bot.UseBanditDirector = true
end

-- ============================================================================
-- 5. P2-WIRE: Integration with ChooseRerollMode & UtilityBrain
-- ============================================================================
do
	local dummyBot = setmetatable({ _valid = true, D3bot_Mem = {} }, PlayerMeta)

	-- siege_breach bias with barricades present -> picks barricade when rand=0.2
	BD._ActiveArmId = "siege_breach"
	D3bot.WorldCache._Barricades = { { _valid = true, _barricade = true } }
	check(D3bot.ChooseRerollMode(dummyBot, function() return 0.2 end) == "barricade",
		"P2-WIRE.1 siege_breach 在存在路障时引导 ChooseRerollMode 偏向 barricade")

	-- siege_breach bias with ZERO barricades -> refuses to waste spawns on barricade mode
	D3bot.WorldCache._Barricades = {}
	check(D3bot.ChooseRerollMode(dummyBot, function() return 0.2 end) == "chase",
		"P2-WIRE.2 地图 0 路障时 ChooseRerollMode 自动忽略 barricade 偏置防止盲目选拆障怪")

	-- UtilityBrain receives & clamps Bandit multipliers
	local baseCtx = {
		nearestHumanDist = 550,
		hpFrac = 0.85,
		hasBarricades = true,
		activeBarricadeLock = false,
		hasObjectives = false,
		fireThreat = 0.65,
		undeadDensity = 0.60,
		deathHeat = 0.40,
		barricadePressure = 0.65,
		waveActive = true,
		banditFlankMult = 1.0,
		banditBreachMult = 1.0,
	}
	local _, _, scBase = D3bot.UtilityBrain.EvaluateIntents(baseCtx, nil, nil, 0)
	local baseFlank, baseBreach = scBase.flank_route, scBase.breach_barricade

	baseCtx.banditFlankMult = 9.9 -- extreme input must clamp to 1.35
	baseCtx.banditBreachMult = 0.01 -- extreme input must clamp to 0.75
	local _, _, scClamped = D3bot.UtilityBrain.EvaluateIntents(baseCtx, nil, nil, 0)
	check(math.abs(scClamped.flank_route - baseFlank * 1.35) < 1e-4 and math.abs(scClamped.breach_barricade - baseBreach * 0.75) < 1e-4,
		"P2-WIRE.3 UtilityBrain 正确应用 Bandit 倍率并将越界倍率硬限幅在 [0.75, 1.35]")
end

-- ============================================================================
-- 6. P2-JSON: Persistence Round-Trip & Corrupted JSON Fallback
-- ============================================================================
do
	BD.ResetStats()
	BD.RecordReward("late_wave_siege", "siege_breach", 0.88)
	BD.RecordReward("late_wave_siege", "siege_breach", 0.84)
	local saved = BD.SaveMapStats("zs_test_map")
	local expectedPulls = BD._Stats.late_wave_siege.arms.siege_breach.pulls
	local expectedSum = BD._Stats.late_wave_siege.arms.siege_breach.rewardSum

	BD.ResetStats()
	check(BD._Stats.late_wave_siege.arms.siege_breach.pulls == 0, "P2-JSON.1 ResetStats 清空内存统计")

	local loaded = BD.LoadMapStats("zs_test_map")
	local restoredPulls = BD._Stats.late_wave_siege.arms.siege_breach.pulls
	local restoredSum = BD._Stats.late_wave_siege.arms.siege_breach.rewardSum
	check(saved and loaded and math.abs(restoredPulls - expectedPulls) < 1e-4 and math.abs(restoredSum - expectedSum) < 1e-4,
		"P2-JSON.2 SaveMapStats -> LoadMapStats 精确往返保留每图学习状态")

	-- Corrupted JSON falls back cleanly to fresh defaults without error
	file.Write(BD.GetSavePath("zs_corrupt_map"), "{bad json!!!")
	local okCorrupt = BD.LoadMapStats("zs_corrupt_map")
	check(okCorrupt == false and BD._Stats.late_wave_siege.arms.siege_breach.pulls == 0 and BD.GetActiveArm().id == "balanced",
		"P2-JSON.3 损坏 JSON 自动安全回退至中性默认状态且不抛错")
end

print(string.format("\n33_debot_p2_bandit: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
