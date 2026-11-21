-- ============================================================================
-- D3bot 寻路核心性能回归基准
--
-- 用途：对寻路核心函数做可重复的基准测量，固化为 baseline，后续运行与
--       baseline 对比并判定 PASS / IMPROVED / REGRESSION，从而量化优化收益。
--
-- 用法（服务器控制台 / superadmin 玩家）：
--   d3bot_benchmark        运行全部可用 case 并与 baseline 对比
--   d3bot_benchmark_save   运行并把当前结果固化为新 baseline
--
-- 实现要点：
--   - 测量阶段使用固定种子（Benchmark.Seed）+ 确定性 PRNG，场景可重复。
--   - 每个 case 先用独立 rng 预热（让 LuaJIT 编译、填充链路缓存），再用
--     重新播种的 rng 做测量，保证测量场景与预热无关、跨运行一致。
--   - 统计 min / mean / median / max，以 median 为主要指标抗噪声。
--   - baseline 按地图存储于 data/d3bot/benchmark/<map>.txt。
-- ============================================================================

D3bot.Benchmark = D3bot.Benchmark or {}
local Benchmark = D3bot.Benchmark

Benchmark.Seed = 1337
Benchmark.RegressionThreshold = 1.20  -- median 超过 baseline 20% 判定为回归
Benchmark.ImprovementThreshold = 0.80 -- median 低于 baseline 20% 判定为改善
Benchmark.Rounds = 3                  -- 每个 case 的测量轮数（合并样本，排除时间噪声）

local BASELINE_DIR = "d3bot/benchmark"

local ABILITIES_WALK_JUMP = { Walk = true, Jump = 250, Height = 72 }
local ABILITIES_WALK = { Walk = true }

---返回一个确定性的伪随机数生成器（Park-Miller LCG），返回 (0, 1) 内的浮点数。
---@param seed number
---@return function
local function newSeededRng(seed)
	local state = (seed or 1337) % 2147483647
	if state == 0 then state = 1 end
	return function()
		state = state * 16807 % 2147483647
		return state / 2147483647
	end
end

---计算样本统计量。samples 会被排序（升序）。
---@param samples table
---@return table
local function statistics(samples)
	table.sort(samples)
	local count = #samples
	if count == 0 then return { Min = 0, Mean = 0, Median = 0, Max = 0, Count = 0 } end

	local sum = 0
	for _, v in ipairs(samples) do sum = sum + v end

	local middle = (count + 1) / 2
	local median = (samples[math.floor(middle)] + samples[math.ceil(middle)]) / 2

	return { Min = samples[1], Mean = sum / count, Median = median, Max = samples[count], Count = count }
end

---D3botNav 自定义网格是否就绪。
---@return boolean
local function d3botNavReady()
	return D3bot.GetLiveMapNavMesh and table.Count(D3bot.GetLiveMapNavMesh().NodeById) > 0
end

---被测函数是否依赖 gamemode（GetBestMeshPathOrNil / GetEscapeMeshPathOrNil 内部调用 GAMEMODE:GetWave）。
---@return boolean
local function gamemodeReady()
	return GAMEMODE and GAMEMODE.GetWave ~= nil
end

---SourceNav（Valve 生成的原生网格）是否就绪。
---@return boolean
local function sourceNavReady()
	return D3bot.UsingSourceNav and navmesh.IsLoaded and navmesh.IsLoaded()
end

---从 D3botNav 网格采样一个随机节点（键已排序，保证确定性）。
---@param keys table
---@param rng function
---@return any
local function sampleNodeFromKeys(keys, rng)
	return D3bot.GetLiveMapNavMesh().NodeById[keys[math.floor(rng() * #keys) + 1]]
end

local CASES = {
	{
		Name = "GetNearestNodeOrNil",
		Available = d3botNavReady,
		WarmupIterations = 100,
		Iterations = 1000,
		Rounds = 1,
		Prepare = function(rng, iterations)
			local scenes = {}
			for i = 1, iterations do
				scenes[i] = Vector((rng() - 0.5) * 10000, (rng() - 0.5) * 10000, (rng() - 0.5) * 10000)
			end
			return scenes
		end,
		Run = function(scene)
			D3bot.GetLiveMapNavMesh():GetNearestNodeOrNil(scene)
		end
	},
	{
		Name = "GetBestMeshPathOrNil",
		Available = function() return d3botNavReady() and gamemodeReady() end,
		WarmupIterations = 10,
		Iterations = 60,
		Prepare = function(rng, iterations)
			local keys = table.GetKeys(D3bot.GetLiveMapNavMesh().NodeById)
			table.sort(keys)
			local scenes = {}
			for i = 1, iterations do
				scenes[i] = { sampleNodeFromKeys(keys, rng), sampleNodeFromKeys(keys, rng) }
			end
			return scenes
		end,
		Run = function(scene)
			D3bot.GetBestMeshPathOrNil(scene[1], scene[2], nil, nil, ABILITIES_WALK_JUMP)
		end
	},
	{
		Name = "GetBestValveMeshPathOrNil",
		Available = sourceNavReady,
		WarmupIterations = 10,
		Iterations = 60,
		Prepare = function(rng, iterations)
			local areas = navmesh.GetAllNavAreas()
			local scenes = {}
			for i = 1, iterations do
				scenes[i] = { areas[math.floor(rng() * #areas) + 1], areas[math.floor(rng() * #areas) + 1] }
			end
			return scenes
		end,
		Run = function(scene)
			D3bot.GetBestValveMeshPathOrNil(scene[1], scene[2], nil, nil, ABILITIES_WALK_JUMP)
		end
	},
	{
		Name = "GetEscapeMeshPathOrNil",
		Available = function() return d3botNavReady() and gamemodeReady() end,
		WarmupIterations = 10,
		Iterations = 60,
		Prepare = function(rng, iterations)
			local keys = table.GetKeys(D3bot.GetLiveMapNavMesh().NodeById)
			table.sort(keys)
			local scenes = {}
			for i = 1, iterations do
				scenes[i] = { sampleNodeFromKeys(keys, rng), 400 }
			end
			return scenes
		end,
		Run = function(scene)
			D3bot.GetEscapeMeshPathOrNil(scene[1], scene[2], nil, nil, ABILITIES_WALK)
		end
	},
	{
		Name = "NewSortedQueue",
		Available = function() return true end,
		WarmupIterations = 10,
		Iterations = 20,
		Rounds = 15,
		Prepare = function(rng, iterations)
			local scenes = {}
			for i = 1, iterations do
				local nodes = {}
				local costs = {}
				for j = 1, 500 do
					nodes[j] = {}
					costs[nodes[j]] = rng() * 1000
				end
				scenes[i] = { Nodes = nodes, Costs = costs }
			end
			return scenes
		end,
		Run = function(scene)
			local queue = D3bot.NewSortedQueue(function(a, b)
				return scene.Costs[a] > scene.Costs[b]
			end)
			for _, node in ipairs(scene.Nodes) do queue:Enqueue(node) end
			while queue:Dequeue() do end
		end
	}
}

---运行单个 case，返回统计表；不可用返回 nil。
---@param case table
---@return table|nil stats
local function runCase(case)
	if case.Available and not case.Available() then return nil end

	local rng = newSeededRng(Benchmark.Seed)
	local scenes = case.Prepare and case.Prepare(rng, case.Iterations) or {}
	local sceneCount = #scenes
	if sceneCount == 0 then return nil end

	collectgarbage("collect")
	local warmup = case.WarmupIterations or 0
	for i = 1, warmup do
		case.Run(scenes[(i - 1) % sceneCount + 1])
	end

	local rounds = case.Rounds or Benchmark.Rounds or 1
	local samples = {}
	local sampleIndex = 0
	for r = 1, rounds do
		collectgarbage("collect")
		for i = 1, case.Iterations do
			local startTime = SysTime()
			case.Run(scenes[(i - 1) % sceneCount + 1])
			sampleIndex = sampleIndex + 1
			samples[sampleIndex] = SysTime() - startTime
		end
	end

	return statistics(samples)
end

---@param seconds number
---@return string
local function formatMs(seconds)
	return string.format("%.3f ms", seconds * 1000)
end

---返回当前地图、当前 navmesh 的 baseline 路径。
---@param navmeshType string
---@return string
local function baselinePath(navmeshType)
	return BASELINE_DIR .. "/" .. game.GetMap() .. "_" .. navmeshType .. ".txt"
end

---读取当前地图、当前 navmesh 的 baseline，不存在返回 nil。
---@param navmeshType string
---@return table|nil
local function loadBaseline(navmeshType)
	local path = baselinePath(navmeshType)
	if not file.Exists(path, "DATA") then return nil end
	return util.JSONToTable(file.Read(path, "DATA") or "")
end

---迁就旧布局：早期的 baseline 存成单文件 <map>.txt，且与 navmesh 绑定。
---只有当它记录的 navmesh 与当前一致时才可用，否则两种网格不可比较。
---@param navmeshType string
---@return table|nil
local function loadLegacyBaseline(navmeshType)
	local legacyPath = BASELINE_DIR .. "/" .. game.GetMap() .. ".txt"
	if not file.Exists(legacyPath, "DATA") then return nil end
	local legacy = util.JSONToTable(file.Read(legacyPath, "DATA") or "")
	if legacy and legacy.Navmesh == navmeshType then return legacy end
	return nil
end

---把结果固化为当前地图、当前 navmesh 的 baseline。
---@param results table
---@param navmeshType string
local function saveBaseline(results, navmeshType)
	file.CreateDir(BASELINE_DIR)
	local payload = {
		Map = game.GetMap(),
		Navmesh = navmeshType,
		Timestamp = os.date("%Y-%m-%d %H:%M:%S"),
		Cases = results
	}
	file.Write(baselinePath(navmeshType), util.TableToJSON(payload, true))
end

---按名字对比当前统计与 baseline，返回判定与比值。
---@param baselineCase table|nil
---@param stats table
---@return string verdict
---@return number|nil ratio
local function compareToBaseline(baselineCase, stats)
	if not baselineCase or not baselineCase.Median then return "NO_BASELINE", nil end
	local ratio = stats.Median / baselineCase.Median
	if ratio >= Benchmark.RegressionThreshold then return "REGRESSION", ratio end
	if ratio <= Benchmark.ImprovementThreshold then return "IMPROVED", ratio end
	return "PASS", ratio
end

---把结果输出给服务器控制台以及（若存在）发起玩家。
---@param ply GPlayer|nil
---@param line string
local function emit(ply, line)
	print(line)
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTTALK, line) end
end

---执行全部 case，可选固化 baseline。
---@param ply GPlayer|nil
---@param saveAsBaseline boolean
local function runBenchmark(ply, saveAsBaseline)
	local navmeshType = D3bot.UsingSourceNav and "SourceNav" or "D3botNav"
	local nodeCount = D3bot.GetLiveMapNavMesh and table.Count(D3bot.GetLiveMapNavMesh().NodeById) or 0

	emit(ply, "")
	emit(ply, string.format("D3bot benchmark | map=%s navmesh=%s nodes=%d seed=%d",
		game.GetMap(), navmeshType, nodeCount, Benchmark.Seed))
	emit(ply, string.rep("-", 80))

	-- Baseline is keyed by (map, navmesh): the two navmesh systems are not comparable with each other.
	local baseline = loadBaseline(navmeshType)
	if not baseline then baseline = loadLegacyBaseline(navmeshType) end
	local baselineCases = baseline and baseline.Cases or {}
	local results = {}

	for _, case in ipairs(CASES) do
		if case.Available and not case.Available() then
			emit(ply, string.format("%-28s %s", case.Name, "[SKIPPED: not available for current navmesh]"))
		else
			local stats = runCase(case)
			results[case.Name] = { Mean = stats.Mean, Median = stats.Median, Count = stats.Count }

			local verdict, ratio = compareToBaseline(baselineCases[case.Name], stats)
			local line = string.format("%-28s median=%s mean=%s min=%s max=%s (n=%d)",
				case.Name, formatMs(stats.Median), formatMs(stats.Mean), formatMs(stats.Min), formatMs(stats.Max), stats.Count)

			if ratio then
				line = line .. string.format(" | baseline=%s delta=%+.1f%% [%s]",
					formatMs(baselineCases[case.Name].Median), (ratio - 1) * 100, verdict)
			else
				line = line .. " | (no baseline for this navmesh)"
			end
			emit(ply, line)
		end
	end

	emit(ply, string.rep("-", 80))

	if saveAsBaseline then
		saveBaseline(results, navmeshType)
		emit(ply, "Saved as new baseline for map " .. game.GetMap() .. " and navmesh " .. navmeshType .. ".")
	else
		if not baseline then
			emit(ply, "No baseline for this map & navmesh yet. Run d3bot_benchmark_save to create one.")
		else
			emit(ply, string.format("Compared against baseline from %s (navmesh=%s).",
				baseline.Timestamp, baseline.Navmesh))
		end
	end
	emit(ply, "")
end

concommand.Add("d3bot_benchmark", function(ply, cmd, args, argStr)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end
	runBenchmark(ply, false)
end)

concommand.Add("d3bot_benchmark_save", function(ply, cmd, args, argStr)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end
	runBenchmark(ply, true)
end)
