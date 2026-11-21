-- ============================================================================
-- zz_ai_test.lua — ZS 无头逻辑测试 harness（L2）
-- ============================================================================
-- [安装位置] <srcds>/garrysmod/addons/zz_ai_testharness/
--              lua/gamemodes/zombiesurvival/gamemode/zz_ai_test.lua   ← 本文件
--              lua/autorun/server/zz_ai_test_boot.lua                 ← 参数引导
--              tests/*.lua                                            ← 测试用例
--            源文件在仓库 tools/gmod-test/harness/，由 install-testharness.sh 同步。
--
-- [为什么是独立 addon] 不污染被测对象 zombie_survival_change；删掉目录即完全失效。
--
-- [位置踩坑记录 —— 这一条花了好几次启动才试出来]
--   * 放在 lua/autorun/server/ ：执行时机【早于】gamemode 切换，
--     那时 GAMEMODE 还是 sandbox，包 GAMEMODE.Initialize 永远等不到调用。
--   * 放在 lua/zombiesurvival/gamemode/ ：file.Find 能看到，但引擎不会 include。
--   * 正确位置是 lua/gamemodes/zombiesurvival/gamemode/（**gamemodes 复数**）：
--     实测 file.Find("zombiesurvival/gamemode/*.lua") 返回 70 个文件，
--     而 file.Find("gamemodes/zombiesurvival/gamemode/*.lua") 返回 1 个（本文件），
--     且本文件确实被引擎执行。
--   即：addon 的 `lua/` 会被挂成 LUA 搜索路径根，gamemode 的"扩展文件"约定
--   放在 <root>/gamemodes/<gamemodename>/gamemode/ 下。
--
-- [触发时机踩坑记录]
--   * hook.Add("InitPostEntity")  ：纯专用服务器（无玩家）**永不触发** → 测试不跑。
--   * 包 GAMEMODE.Initialize      ：在 gamemode 文件夹里加载时为时已晚（引擎已调用）。
--   * 正确做法：hook.Add("Initialize", ...)。gamemode 的 GM:Initialize 是
--     hook "Initialize" 的一个监听器；本文件在 init.lua 之后加载，
--     所以我们的监听器排在它后面，天然"等 gamemode 初始化完"。
--     再加 Think 兜底（覆盖热重载等 Initialize 已跑过的场景）。
--
-- [参数来源] 由 zz_ai_test_boot.lua 写入的 lua/zz_ai_test_config.lua（最可靠），
--   其次命令行 / ConVar（实测 srcds 里 GetCommandLine() 返回空串，多半读不到）。
--
-- [机器可读输出协议]（run-headless.sh 依赖）
--   [ZS-TEST] BEGIN / PASS / FAIL / SKIP / SUMMARY / DONE
--   另有 DRIFT-ADDED / DRIFT-REMOVED 用于坑 1 的漂移报告。
-- ============================================================================

if not SERVER then return end

print("[ZS-TEST] HARNESS-LOADED v1.0")

ZS_TEST = ZS_TEST or {}
ZS_TEST.Version = "1.0"

-- ============================================================================
-- 参数：优先级 配置文件 > 命令行 > ConVar > 默认值
-- ============================================================================
local BOOT = (type(ZS_TEST_BOOT) == "table") and ZS_TEST_BOOT or {}

local CFG = {}
do
	-- 优先复用 boot 已解析的结果；boot 没跑（热重载）时自己按 lua/ 根读。
	-- 同样不能用 include：其路径相对本文件目录，读不到 lua/zz_ai_test_config.lua。
	if istable(BOOT.FromFile) and next(BOOT.FromFile) ~= nil then
		CFG = BOOT.FromFile
	else
		local ok, cfg = pcall(function()
			local src = file.Read("zz_ai_test_config.lua", "LUA")
			if not src or src == "" then error("config not found") end
			local fn = CompileString(src, "zz_ai_test_config.lua")
			if not fn then error("config compile failed") end
			return fn()
		end)
		if ok and istable(cfg) then CFG = cfg end
	end
end

ZS_TEST.Config = CFG

-- [安全默认值 —— 曾经出过事故]
--   quit 的默认值原先是 "1"，而 gt_kill_test_server 会删掉生成的配置文件；
--   于是「读不到配置文件」+「没人显式传参」时，跑一次 zs_test_now 就会
--   把服务器 quit 掉 —— 实测把用户正在跑的生产服关掉了（2026-09-19 23:00）。
--   所以：quit 默认一律 0。只有显式传 quit=1（配置文件或命令行）才允许自动退出。
local DEFAULTS = { run = "0", quit = "0", delay = "6", ["filter"] = "" }

local function RawParam(name)
	local v = CFG[name]
	if v ~= nil then return tostring(v) end

	v = BOOT.Cmdline and BOOT.Cmdline[name]
	if v ~= nil then return tostring(v) end

	local cv = BOOT.ConVars and BOOT.ConVars[name]
	if cv then return cv:GetString() end

	return DEFAULTS[name]
end

local function ParamFlag(name)
	local v = RawParam(name)
	if v == nil then return false end
	if v == "" then return true end
	local n = tonumber(v)
	if n then return n ~= 0 end
	local lv = string.lower(v)
	return lv == "true" or lv == "1" or lv == "yes" or lv == "on"
end

local function ParamValue(name, fallback)
	local v = RawParam(name)
	if v ~= nil and v ~= "" then return v end
	return fallback
end

-- ============================================================================
-- 【坑 1 的根治手段】启动瞬间的 AddCSLuaFile 注册快照
-- ============================================================================
-- 原理：本文件在 gamemode init.lua 之后加载，但仍在引擎调用 GM:Initialize 之前。
-- 此刻读 init.lua 的磁盘内容、扫出所有 AddCSLuaFile("x") 目标并存档。
--
-- 测试开跑时再扫一次磁盘：
--   * 磁盘新增了 AddCSLuaFile("y") 而快照里没有 → y 是启动后注册的，
--     客户端必然报 "Couldn't include file 'y' - File not found or is empty"；
--   * 快照里有而磁盘没有了 → 服务器仍会尝试下发，客户端同样报错。
--
-- 这把「只有真实客户端连上才暴露」的问题，变成了服务端**可判定**的结论。
-- ============================================================================

local function DetectPrefix()
	if ZS_TEST.FolderPrefix then return ZS_TEST.FolderPrefix end

	local gm = GM or GAMEMODE
	local folder = (istable(gm) and gm.FolderName) or "zombiesurvival"

	for _, prefix in ipairs({ "gamemodes/" .. folder, folder }) do
		if file.Exists(prefix .. "/gamemode/init.lua", "LUA") then
			ZS_TEST.FolderPrefix = prefix
			return prefix
		end
	end

	return "gamemodes/" .. folder
end

ZS_TEST.DetectPrefix = DetectPrefix

local function ScanRegistered()
	local content = file.Read(DetectPrefix() .. "/gamemode/init.lua", "LUA")
	if not content then return nil, "读不到 init.lua" end

	local set = {}
	for path in content:gmatch('AddCSLuaFile%s*%(%s*"([^"]+)"%s*%)') do
		set[path:gsub("\\", "/")] = true
	end
	return set
end

ZS_TEST.ScanRegistered = ScanRegistered

ZS_TEST.BootRegistered = nil
ZS_TEST.BootRegisteredCount = nil
do
	local set, err = ScanRegistered()
	if set then
		ZS_TEST.BootRegistered = set
		local n = 0
		for _ in pairs(set) do n = n + 1 end
		ZS_TEST.BootRegisteredCount = n
	else
		ZS_TEST.BootSnapshotError = err
	end
end

-- ============================================================================
-- 输出
-- ============================================================================
-- 结果同时汇聚到内存，最后整份写进 garrysmod/data/zs_test_report.txt。
-- [为什么] RCON 单次响应有长度上限，44 条断言会被截断（实测只收到前 28 条 PASS）。
-- 走文件既完整又便于 WSL 侧直接读。
local REPORT_LINES = {}

local function Emit(line)
	REPORT_LINES[#REPORT_LINES + 1] = line
	print(line)
	MsgC(color_white, line, "\n")
end

local function WriteReport()
	-- 保留上一轮，便于对比
	local prev = file.Read("zs_test_report.txt", "DATA")
	if prev and #prev > 0 then
		file.Write("zs_test_report.prev.txt", prev)
	end

	file.Write("zs_test_report.txt", table.concat(REPORT_LINES, "\n") .. "\n")

	-- 机器可读摘要，给 shell 用
	local summary = "unknown"
	for i = #REPORT_LINES, 1, -1 do
		local m = string.match(REPORT_LINES[i], "SUMMARY (.+)$")
		if m then summary = m break end
	end

	local gm = GM or GAMEMODE
	file.Write("zs_test_summary.txt", string.format(
		"gamemode=%s\nmap=%s\n%s\nlines=%d\n",
		istable(gm) and tostring(gm.FolderName or gm.Name or "?") or "?",
		tostring(game.GetMap()), summary, #REPORT_LINES))
end

-- 暴露给测试文件用（测试文件是独立 chunk，拿不到本文件的 local）
ZS_TEST.Emit = Emit

local function EmitResult(status, name, detail)
	if detail ~= nil and detail ~= "" then
		Emit(string.format("[ZS-TEST] %s %s :: %s", status, name, tostring(detail)))
	else
		Emit(string.format("[ZS-TEST] %s %s", status, name))
	end
end

-- ============================================================================
-- 注册 API
-- ============================================================================
local RESULTS = {}
local REGISTRY = {}

ZS_TEST.register = function(name, fn)
	assert(type(name) == "string", "ZS_TEST.register: name 必须是字符串")
	assert(type(fn) == "function", "ZS_TEST.register: fn 必须是函数")
	REGISTRY[#REGISTRY + 1] = { name = name, fn = fn }
end

ZS_TEST.check = function(cond, okDetail, failDetail)
	if cond then return true, okDetail end
	return false, failDetail
end

local function SafeCall(fn)
	local ok, a, b = pcall(fn)
	if not ok then return false, "抛异常: " .. tostring(a) end
	if type(a) == "boolean" then return a, b end
	if a == nil then return true, b end
	return not not a, b
end

-- ============================================================================
-- 测试文件发现 —— 读壳侧生成的清单
-- ============================================================================
-- [为什么改由壳侧发现]
--   实测 GLua 的 file.Read 无法读取 gamemode 的子目录：
--       file.Read("gamemodes/zombiesurvival/gamemode/zz_ai_test.lua","LUA")  → OK
--       file.Read("gamemodes/zombiesurvival/gamemode/tests/xx.luatest","LUA")→ nil
--   未被引擎挂载过的目录，GLua 侧既枚举不到也读不到。
--   所以由 tools/gmod-test/gen-test-manifest.sh 在壳侧（真实文件系统）扫描并
--   生成 lua/zz_ai_test_manifest.lua；本文件只 include 那个清单。
--
--   副作用是好的：改测试套件只需重跑 gen-test-manifest.sh + 一次 zs_test_now，
--   **不需要重启服务器**。
--
-- [为什么测试文件是 .luatest 而不是 .lua]
--   gamemode 的扩展文件约定会扫 `gamemodes/<name>/gamemode/*.lua`。
--   若测试文件用 .lua 会被引擎自动执行一次（那时 ZS_TEST 还不存在）→ 重复注册。
--   用 .luatest 即避开引擎扫描，由我们 CompileString 精确控制加载时机。
-- ============================================================================
local MANIFEST_FILE = "zz_ai_test_manifest.lua"

local function LoadManifest()
	local ok, manifest = pcall(include, MANIFEST_FILE)

	if not ok or not istable(manifest) then
		Emit(string.format("[ZS-TEST] 读不到测试清单 %s（先跑 tools/gmod-test/gen-test-manifest.sh）", MANIFEST_FILE))
		return nil
	end

	return manifest
end

local function LoadTestFiles()
	local manifest = LoadManifest()
	if not manifest then return 0 end

	local tests = manifest.tests
	if not istable(tests) or #tests == 0 then
		Emit("[ZS-TEST] 清单里没有测试项")
		return 0
	end

	local n, failed = 0, 0

	-- 清单已排序；这里再按 name 排一次保证顺序稳定
	table.sort(tests, function(a, b) return tostring(a.name) < tostring(b.name) end)

	for _, entry in ipairs(tests) do
		local path = tostring(entry.path or "")
		local src = file.Read(path, "LUA")

		if not src then
			failed = failed + 1
			RESULTS[#RESULTS + 1] = {
				name = "<读取测试文件 " .. tostring(entry.name) .. ">",
				ok = false,
				detail = "file.Read 返回 nil: " .. path,
			}
			Emit(string.format("[ZS-TEST] FAIL <读取 %s> :: file.Read 返回 nil", path))
		else
			-- CompileString 是 GLua 的 string→function（GLua 没有 loadstring）。
			-- 第二参数当 chunkname，报错能指回真实文件。
			local chunk, err = CompileString(src, path)

			if not chunk then
				failed = failed + 1
				RESULTS[#RESULTS + 1] = {
					name = "<编译测试文件 " .. tostring(entry.name) .. ">",
					ok = false,
					detail = tostring(err),
				}
				Emit(string.format("[ZS-TEST] FAIL <编译 %s> :: %s", tostring(entry.name), tostring(err)))
			else
				local ran, runErr = pcall(chunk)
				if ran then
					n = n + 1
				else
					failed = failed + 1
					RESULTS[#RESULTS + 1] = {
						name = "<执行测试文件 " .. tostring(entry.name) .. ">",
						ok = false,
						detail = tostring(runErr),
					}
					Emit(string.format("[ZS-TEST] FAIL <执行 %s> :: %s", tostring(entry.name), tostring(runErr)))
				end
			end
		end
	end

	Emit(string.format("[ZS-TEST] 测试文件: %d 个成功 / %d 个失败（清单 %s，生成于 %s）",
		n, failed, MANIFEST_FILE, tostring(manifest.generated)))
	return n
end

-- ============================================================================
-- 主执行流程
-- ============================================================================
local function RunAll()
	local filter = ParamValue("filter", "")
	local gm = GM or GAMEMODE

	local gmName = "?"
	if istable(gm) then
		gmName = tostring(gm.Name or gm.FolderName or "?")
	end

	Emit(string.format("[ZS-TEST] BEGIN version=%s gamemode=%s map=%s filecount=%d bootregs=%s",
		ZS_TEST.Version, gmName, tostring(game.GetMap and game.GetMap() or "?"), #REGISTRY,
		tostring(ZS_TEST.BootRegisteredCount or "?")))

	local total, failed, skipped, passed = 0, 0, 0, 0

	for _, entry in ipairs(REGISTRY) do
		if filter == "" or string.find(entry.name, filter, 1, true) then
			total = total + 1
			local ok, detail = SafeCall(entry.fn)

			if not ok and detail == "SKIP" then
				skipped = skipped + 1
				EmitResult("SKIP", entry.name, nil)
			elseif ok then
				passed = passed + 1
				EmitResult("PASS", entry.name, nil)
			else
				failed = failed + 1
				EmitResult("FAIL", entry.name, detail)
			end
		end
	end

	Emit(string.format("[ZS-TEST] SUMMARY total=%d passed=%d failed=%d skipped=%d",
		total, passed, failed, skipped))
	Emit("[ZS-TEST] DONE")

	-- 收尾一致性复查：磁盘注册集合 vs 启动快照（坑 1）
	local now, err = ScanRegistered()
	if now then
		local added, removed = {}, {}
		for path in pairs(now) do
			if not (ZS_TEST.BootRegistered or {})[path] then added[#added + 1] = path end
		end
		for path in pairs(ZS_TEST.BootRegistered or {}) do
			if not now[path] then removed[#removed + 1] = path end
		end

		table.sort(added)
		table.sort(removed)

		if #added > 0 then Emit("[ZS-TEST] DRIFT-ADDED " .. table.concat(added, ",")) end
		if #removed > 0 then Emit("[ZS-TEST] DRIFT-REMOVED " .. table.concat(removed, ",")) end
	else
		Emit("[ZS-TEST] DRIFT-CHECK-FAILED " .. tostring(err))
	end

	WriteReport()
	Emit("[ZS-TEST] REPORT-WRITTEN data/zs_test_report.txt")

	-- 自动退出需要「显式」授权：配置文件里写了 quit，或命令行/ConVar 明确给了 1。
	-- 不做任何隐式推断，避免误关正在使用的服务器。
	local quitAuthorized = (CFG.quit ~= nil) or (BOOT.Cmdline and BOOT.Cmdline.zs_test_quit ~= nil)

	if quitAuthorized and ParamFlag("quit") then
		Emit("[ZS-TEST] QUIT-AUTHORIZED 服务器将在 2 秒后退出（配置里显式要求）")
		timer.Simple(2, function()
			Emit("[ZS-TEST] QUIT")
			RunConsoleCommand("quit")
		end)
	else
		Emit("[ZS-TEST] 保持服务器运行（未显式授权自动退出）")
	end
end

-- ============================================================================
-- 触发
-- ============================================================================
local STARTED = false

local function StartSuite(reason)
	if STARTED then return end
	STARTED = true

	local delay = math.max(0, tonumber(ParamValue("delay", "6")) or 6)
	local quitAfter = ParamFlag("quit")

	Emit(string.format("[ZS-TEST] ARMED (via %s) 将在 %.1f 秒后开跑（quit=%s）",
		tostring(reason), delay, tostring(quitAfter)))

	timer.Simple(delay, function()
		Emit("[ZS-TEST] READY")
		local n = LoadTestFiles()
		Emit(string.format("[ZS-TEST] 已加载 %d 个测试文件，注册 %d 条测试", n, #REGISTRY))
		RunAll()
	end)
end

ZS_TEST.StartSuite = StartSuite
ZS_TEST.RunAll = RunAll

-- 主入口：hook "Initialize"。
-- gamemode 的 GM:Initialize 也是 hook "Initialize" 的监听器；本文件在 init.lua
-- 之后加载，所以我们的监听器排在它后面 → 天然等它初始化完。
if ParamFlag("run") then
	hook.Add("Initialize", "ZZ_AITest_Main", function()
		StartSuite("hook:Initialize")
	end)

	-- 兜底：Initialize 已经跑过的场景（热重载 / 手动加载）
	hook.Add("Think", "ZZ_AITest_Fallback", function()
		if STARTED then
			hook.Remove("Think", "ZZ_AITest_Fallback")
			return
		end
		if not game.GetMap or game.GetMap() == "" then return end
		StartSuite("Think-fallback")
	end)
else
	Emit("[ZS-TEST] harness 已加载但未启用（zs_test_run=0）；可用控制台 zs_test_now 手动触发")
end

-- ============================================================================
-- 手动触发：控制台 `zs_test_now`
-- ============================================================================
concommand.Add("zs_test_now", function(sender)
	if IsValid(sender) then return end
	REGISTRY = {}
	RESULTS = {}
	REPORT_LINES = {}
	Emit("[ZS-TEST] READY")
	local n = LoadTestFiles()
	Emit(string.format("[ZS-TEST] 手动触发：加载 %d 个测试文件，注册 %d 条测试", n, #REGISTRY))
	RunAll()
end)
