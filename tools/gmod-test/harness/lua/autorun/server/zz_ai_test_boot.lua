-- ============================================================================
-- zz_ai_test_boot.lua — harness 引导（引擎启动最早期执行）
-- ============================================================================
-- [位置] <addon>/lua/autorun/server/zz_ai_test_boot.lua
--        lua/autorun/server 在引擎启动最早期执行，**早于 gamemode 切换**。
--        正因为它太早，真正跑测试的 harness 不能放这里（见 zz_ai_test.lua 头部说明）。
--        本文件的职责只有一件：把启动参数确定下来。
--
-- [为什么需要单独引导参数 —— 实测结论]
--   * `GetCommandLine()` 在 srcds 的 Lua 里返回**空串**（实测 raw=""）。
--   * `GetConVar("command_line")` 同样拿不到 `+` 参数。
--   * CreateConVar 的默认值会**盖掉**命令行传进来的值。
--
--   所以最可靠的传递方式是「生成一个 Lua 配置文件」：
--     lua/zz_ai_test_config.lua   ← 由 tools/gmod-test/lib.sh 在启动前生成
--   本文件把三种来源按优先级合并好，放进 ZS_TEST_BOOT 供 harness 使用：
--     1) 生成的配置文件（最可靠，推荐）
--     2) 命令行 `+key value`（能读到就用）
--     3) ConVar（这里注册，作为最后兜底）
-- ============================================================================

if not SERVER then return end

ZS_TEST_BOOT = ZS_TEST_BOOT or {}
ZS_TEST_BOOT.BootAt = os.time()

-- ---------------------------------------------------------------------------
-- 来源 1：生成的配置文件
-- ---------------------------------------------------------------------------
local CONFIG_FILE = "zz_ai_test_config.lua"
local FromFile = {}
do
	-- 不能用 include(CONFIG_FILE)：include 的路径相对于**调用它的文件**，
	-- 本文件在 lua/autorun/server/ 下，会去找 lua/autorun/server/zz_ai_test_config.lua，
	-- 而生成脚本写的是 lua/zz_ai_test_config.lua —— 结果静默读不到（2026-11-02 实测）。
	-- file.Read 的 "LUA" 路径以 lua/ 为根，CompileString 再执行，路径不受本文件位置影响。
	local ok, cfg = pcall(function()
		local src = file.Read(CONFIG_FILE, "LUA")
		if not src or src == "" then error("config not found") end
		local fn = CompileString(src, CONFIG_FILE)
		if not fn then error("config compile failed") end
		return fn()
	end)
	if ok and istable(cfg) then
		FromFile = cfg
	end
end
ZS_TEST_BOOT.FromFile = FromFile
ZS_TEST_BOOT.ConfigFileLoaded = next(FromFile) ~= nil

-- ---------------------------------------------------------------------------
-- 来源 2：命令行 `+key value`
-- ---------------------------------------------------------------------------
local function ParseCommandLine()
	local raw = ""

	local sources = {
		function() return GetCommandLine and GetCommandLine() end,
		function()
			local cv = GetConVar and GetConVar("command_line")
			return cv and cv:GetString()
		end,
		function() return rawget(_G, "COMMAND_LINE") end,
	}

	for _, get in ipairs(sources) do
		local ok, val = pcall(get)
		if ok and type(val) == "string" and val ~= "" then
			raw = val
			break
		end
	end

	local out = {}
	local tokens = {}
	for tok in string.gmatch(raw, "%S+") do tokens[#tokens + 1] = tok end

	local i = 1
	while i <= #tokens do
		local key = string.match(tokens[i], "^%+(.+)$")
		if key and key ~= "" then
			local nxt = tokens[i + 1]
			if nxt and string.sub(nxt, 1, 1) ~= "+" then
				out[key] = nxt
				i = i + 2
			else
				out[key] = ""
				i = i + 1
			end
		else
			i = i + 1
		end
	end

	return out, raw
end

local CLI, RAW = ParseCommandLine()
ZS_TEST_BOOT.Cmdline = CLI
ZS_TEST_BOOT.RawCmdline = RAW
ZS_TEST_BOOT.HasCmdline = (RAW ~= "")

-- ---------------------------------------------------------------------------
-- 来源 3：ConVar 兜底（这里注册的 ConVar 即权威定义，harness 不再重复 CreateConVar）
-- ---------------------------------------------------------------------------
ZS_TEST_BOOT.ConVars = {
	run    = CreateConVar("zs_test_run",      "0", FCVAR_NONE, "1 = 自动运行 ZS 无头测试套件"),
	quit   = CreateConVar("zs_test_quit",     "1", FCVAR_NONE, "1 = 测试跑完后自动退出服务器"),
	delay  = CreateConVar("zs_test_delay",    "6", FCVAR_NONE, "测试开始前等待的秒数"),
	filter = CreateConVar("zs_test_gmfilter", "",  FCVAR_NONE, "只运行名字包含该子串的测试"),
}

print(string.format("[ZS-TEST] BOOT-LOADED config_file=%s cmdline=%s raw=%q",
	tostring(ZS_TEST_BOOT.ConfigFileLoaded), tostring(ZS_TEST_BOOT.HasCmdline), tostring(RAW)))
