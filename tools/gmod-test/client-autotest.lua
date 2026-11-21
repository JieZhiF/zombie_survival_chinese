-- ============================================================================
-- zz_ai_visual.lua — L3 客户端自动化：连入 → 打开调试菜单 → 截图 → 写完成标记
-- ============================================================================
-- [部署位置 —— 不是 autorun]
--   Windows 侧：<GarrysMod>\garrysmod\data\zz_ai_visual.lua
--   源文件在仓库 tools/gmod-test/client-autotest.lua，由 visual-check.sh 复制过去。
--
-- [怎么被执行 —— 服务端注入，不是客户端自启]
--   2026-09-20 实测：客户端 `lua/autorun/client/` 里的文件**不会被枚举也不会被执行**
--   （3 个位置 × 4 次冷启动，sv_allowcslua 0/1、带/不带 -allowcslua 均如此）。
--   客户端内部自问自答的证据：
--       file.Read("autorun/client/zz_probe_root.lua","LUA") → 成功（LEN=444）
--       file.Exists(同一路径,"LUA")                        → false
--       file.Find("autorun/client/*.lua","LUA")            → 只有随游戏发行的 6 个文件
--   即「可读但不可枚举」。所以本文件**不能**靠 autorun 启动。
--
--   实际生效的通道（visual-check.sh 使用）：
--     ① WSL 把本文件写进客户端 data/ 目录；
--     ② RCON → `lua_run player.GetHumans()[1]:SendLua(...)` 注入一段引导代码：
--          CompileString(file.Read("zz_ai_visual.lua") or "","zz_ai_visual")()
--     ③ 本文件在客户端 Lua 状态里执行，靠文件末尾的兜底 timer 自行 Arm()。
--   该通道实测在 sv_allowcslua=0（生产默认）下同样可用，无需放宽服务端安全设置。
--   （RCON 单条命令有长度上限，所以长脚本必须走「先落盘 + 短引导」，不能直接整段塞进 lua_run。）
--
-- [为什么客户端"自跑固定流程"]
--   TASK 文档 §5.4(c)：客户端与 WSL 之间最简单的同步就是让客户端自跑固定流程，
--   WSL 只负责注入与取图，不搞双向通信。所以这里全程本地 timer 链，
--   每一步都往 garrysmod/data/ 写一行进度日志，WSL 侧读 data 目录即可判断进度。
--
-- [输出]
--   data/zs_ai_visual_log.txt  每步一行进度（带 SysTime）—— 注意是 .txt，见下方扩展名坑
--   data/zs_ai_shot_done.txt   完成标记（内容为 SysTime），WSL 轮询它「发生变化」
-- ============================================================================

-- ============================================================================
-- 配置（可用 convar 覆盖，便于人工调参）
-- ============================================================================
local cv_enable = CreateClientConVar("zs_aiv_enable", "1", true, false,
	"1 = 启用客户端视觉自动化")
local cv_wait = CreateClientConVar("zs_aiv_wait", "6", true, false,
	"连上地图后等多久再开菜单（秒）")
local cv_settle = CreateClientConVar("zs_aiv_settle", "2.5", true, false,
	"菜单打开后等多久再截图（秒），等 Derma 布局稳定")
local cv_shot = CreateClientConVar("zs_aiv_shot", "1", true, false,
	"1 = 自己调引擎截图命令（截图主要由 WSL 侧 PowerShell 负责）")
local cv_quit = CreateClientConVar("zs_aiv_quit", "0", true, false,
	"1 = 截完图后退出游戏（无人值守时用）")
local cv_open_menu = CreateClientConVar("zs_aiv_menu", "1", true, false,
	"1 = 自动打开 !debugmenu 面板")

-- ============================================================================
-- 进度日志：写进 garrysmod/data/，WSL 侧可直接读
-- ============================================================================
-- 进度日志文件名。
-- ⚠ 必须用 .txt：客户端 file.Write/file.Append 对扩展名有白名单，
--   实测 `zt1.txt` / `zt3.txt` / `zt4.dat` 成功，而 `zt2.log`、`zt6.log`
--   和**不带扩展名**的 `zt5` 全部静默失败（不报错，文件就是不出现）。
--   这条坑直接导致上一版的 zs_ai_visual.log 一直不存在、看起来像"脚本没跑"。
local LOG_FILE = "zs_ai_visual_log.txt"
local DONE_FILE = "zs_ai_shot_done.txt"

local function Log(fmt, ...)
	local line = string.format("[%s] %s", tostring(math.floor(SysTime() * 1000) / 1000),
		select("#", ...) > 0 and string.format(fmt, ...) or fmt)

	file.Append(LOG_FILE, line .. "\n")
	print("[ZS-AIV] " .. line)
end

local function MarkDone(reason)
	file.Write(DONE_FILE, string.format("%s %s\n", tostring(SysTime()), tostring(reason)))
	Log("DONE 标记已写出（%s）", tostring(reason))
end

-- ============================================================================
-- 断言：[CHECK] PASS|FAIL|WARN —— 机器可读，不再只靠人眼看截图
-- ============================================================================
-- [为什么要有]
--   旧的 L3 只保证「截图文件出现了」，菜单没打开、面板尺寸为 0、中文丢了
--   全都照样退 0 —— 对 AI 来说这是假通过。现在每个关键事实都在客户端侧断言，
--   由 visual-check.sh 解析 [CHECK] 行，fail>0 直接判该层失败。
--
-- [判据的取舍]
--   * 面板按 name 查找而不是 class：调试菜单 name=DEXRoundedFrame、
--     class=LuaEditablePanel（实测），按 class 比会恒为 0（假失败）。
--   * 服务端快照只记 WARN：只有 zs_debugmenu_access=1 时才会同步，
--     生产默认 0；WARN 不参与失败判定，避免把权限设置问题算成 UI 坏了。
--   * 中文用 UTF-8 首字节区间 [\228-\233] 粗判，不引第三方库。
local checkPass, checkFail, checkWarn = 0, 0, 0
local observed = { options = -1, categories = -1, zh = 0, panel = 0, synced = 0 }
local debugFrame = nil

local function HasCJK(str)
	return type(str) == "string" and str:find("[\228-\233]") ~= nil
end

local function Check(name, ok, detail, warnOnly)
	local line = string.format("%s :: %s", tostring(name), tostring(detail or ""))
	if ok then
		checkPass = checkPass + 1
		Log("[CHECK] PASS %s", line)
	elseif warnOnly then
		checkWarn = checkWarn + 1
		Log("[CHECK] WARN %s", line)
	else
		checkFail = checkFail + 1
		Log("[CHECK] FAIL %s", line)
	end
end

local function FindDebugFrame()
	for _, pnl in ipairs(vgui.GetAll() or {}) do
		if IsValid(pnl) and pnl.GetName and pnl:GetName() == "DEXRoundedFrame" then
			return pnl
		end
	end
end

local function EmitResult()
	local total = checkPass + checkFail + checkWarn
	Log("[CHECK] SUMMARY pass=%d fail=%d warn=%d total=%d", checkPass, checkFail, checkWarn, total)
	-- 单行机器结果：visual-check.sh 用 grep 取这一行（字段顺序即协议，勿改）
	Log("ZS_AIV_RESULT ok=%d pass=%d fail=%d warn=%d options=%d categories=%d zh=%d panel=%d synced=%d",
		checkFail == 0 and 1 or 0, checkPass, checkFail, checkWarn,
		observed.options, observed.categories, observed.zh, observed.panel, observed.synced)
	return total
end

-- ============================================================================
-- 状态
-- ============================================================================
local armed = false
local stepIndex = 0
local stepAt = 0        -- 累计时间游标：让各步按声明顺序先后执行

-- Step(name, delay, fn) 里的 delay 是「相对上一步」的间隔。
-- ⚠ 不能直接 timer.Simple(delay, ...)：那是相对"现在"的绝对延迟，
--   会让所有步骤并行、按 delay 大小排序执行 —— 实测出现过
--   step5 → step2 → step3 → step6(写完成标记) → step4 → step1 的乱序，
--   完成标记在第 1.5 秒就写出，而"等布局稳定"要到第 2.5 秒才跑。
local function Step(name, delay, fn)
	stepIndex = stepIndex + 1
	local tag = string.format("step%d(%s)", stepIndex, name)

	stepAt = stepAt + delay
	timer.Simple(stepAt, function()
		Log("%s 开始", tag)
		local ok, err = pcall(fn)
		if not ok then
			Log("%s 出错: %s", tag, tostring(err))
			Check(tag .. "/exec", false, tostring(err))
		else
			Log("%s 完成", tag)
		end
	end)
end

-- ============================================================================
-- 收集一份"菜单应该长什么样"的期望值，写进日志便于人工核对
-- ============================================================================
local function DumpExpectations()
	local out = {}

	out[#out + 1] = string.format("GAMEMODE=%s", tostring(GAMEMODE and (GAMEMODE.Name or GAMEMODE.FolderName)))
	out[#out + 1] = string.format("map=%s", tostring(game.GetMap()))
	out[#out + 1] = string.format("ScrW=%d ScrH=%d", ScrW(), ScrH())
	out[#out + 1] = string.format("MakepDebugMenu=%s", tostring(type(MakepDebugMenu)))
	out[#out + 1] = string.format("ZS_DEBUG=%s", tostring(istable(ZS_DEBUG)))

	if istable(ZS_DEBUG) then
		out[#out + 1] = string.format("ZS_DEBUG.Version=%s Options=%d Categories=%d",
			tostring(ZS_DEBUG.Version),
			istable(ZS_DEBUG.Options) and #ZS_DEBUG.Options or -1,
			istable(ZS_DEBUG.Categories) and #ZS_DEBUG.Categories or -1)
		out[#out + 1] = string.format("ServerSynced=%s ServerValues=%d",
			tostring(ZS_DEBUG.ServerSynced),
			istable(ZS_DEBUG.ServerValues) and (function()
				local n = 0
				for _ in pairs(ZS_DEBUG.ServerValues) do n = n + 1 end
				return n
			end)() or -1)

		-- 中文可用性：取第一个选项的中文名与描述，确认不是空串
		local first = istable(ZS_DEBUG.Options) and ZS_DEBUG.Options[1]
		if first then
			out[#out + 1] = string.format("first.opt id=%s name.zh=%s",
				tostring(first.id),
				istable(first.name) and tostring(first.name.zh) or "<nil>")
		end
	end

	return table.concat(out, " | ")
end

-- ============================================================================
-- 主流程
-- ============================================================================
local function Arm()
	if armed then return end
	armed = true

	if not cv_enable:GetBool() then
		Log("已禁用（zs_aiv_enable=0）")
		return
	end

	-- 覆盖式写入（等价于清空）：顺带保证文件一定存在且非空 ——
	-- 实测 file.Write(name, "") 在客户端不会真的建出文件。
	stepAt = 0
	checkPass, checkFail, checkWarn = 0, 0, 0
	observed = { options = -1, categories = -1, zh = 0, panel = 0, synced = 0 }
	debugFrame = nil
	file.Write(LOG_FILE, string.format("[%s] ===== 本次运行开始 =====\n",
		tostring(math.floor(SysTime() * 1000) / 1000)))

	-- 清掉上一轮的完成标记，避免 WSL 侧读到陈旧标记。
	-- ⚠ 客户端**没有** file.Remove（实测报 "attempt to call field 'Remove' (a nil value)"），
	-- 存在的是 file.Delete。这里再做一次能力探测，兼容不同构建。
	if file.Delete then file.Delete(DONE_FILE) end

	local wait = cv_wait:GetFloat()
	Log("ARMED 将在 %.1f 秒后开始（ScrW=%d ScrH=%d）", wait, ScrW(), ScrH())

	-- ---------------------------------------------------------------- 步骤 1
	Step("就绪检查", wait, function()
		if not IsValid(LocalPlayer()) then error("LocalPlayer 无效") end
		if not istable(GAMEMODE) then error("GAMEMODE 无效") end

		Log("玩家=%s 团队=%s", LocalPlayer():Nick(), tostring(LocalPlayer():Team()))
		Log("环境: %s", DumpExpectations())

		local gmName = tostring(GAMEMODE.Name or GAMEMODE.FolderName or "")
		Check("gamemode/loaded", gmName ~= "", gmName)
		Check("map/loaded", game.GetMap() ~= "", tostring(game.GetMap()))

		local hasRegistry = istable(ZS_DEBUG)
		Check("debug/registry", hasRegistry, "ZS_DEBUG=" .. tostring(hasRegistry))

		if hasRegistry then
			observed.options = istable(ZS_DEBUG.Options) and #ZS_DEBUG.Options or -1
			observed.categories = istable(ZS_DEBUG.Categories) and #ZS_DEBUG.Categories or -1
			Check("debug/options", observed.options > 0, "options=" .. tostring(observed.options))
			Check("debug/categories", observed.categories > 0, "categories=" .. tostring(observed.categories))

			local first = istable(ZS_DEBUG.Options) and ZS_DEBUG.Options[1]
			local zhName = first and istable(first.name) and tostring(first.name.zh or "") or ""
			local zhDesc = first and istable(first.desc) and tostring(first.desc.zh or "") or ""
			Check("text/zh-option", HasCJK(zhName) and HasCJK(zhDesc),
				"name=" .. zhName .. " desc.len=" .. tostring(#zhDesc))

			-- 分类中文名：整张分类表都要有可读中文，避免只有第一条是中文
			-- 直接读 name.zh，不能用 CategoryName()：那个函数按客户端语言取值，
			-- 英文客户端会返回英文名，会把「中文是否齐备」判成失败（假失败）。
			local catsZh = 0
			for _, cat in ipairs(ZS_DEBUG.Categories or {}) do
				if HasCJK(istable(cat.name) and cat.name.zh or "") then catsZh = catsZh + 1 end
			end
			observed.zh = catsZh
			Check("text/zh-categories", catsZh == observed.categories,
				string.format("%d/%d 个分类有中文名", catsZh, observed.categories))
		end
	end)

	-- ---------------------------------------------------------------- 步骤 2
	Step("请求服务端状态", 1.0, function()
		local canRequest = istable(ZS_DEBUG) and type(ZS_DEBUG.RequestServerState) == "function"
		Check("debug/request-state", canRequest,
			"type=" .. type(ZS_DEBUG and ZS_DEBUG.RequestServerState))

		if canRequest then
			ZS_DEBUG.RequestServerState()
			Log("已请求服务端调试项快照")
		end
	end)

	-- ---------------------------------------------------------------- 步骤 3
	local openStep = cv_open_menu:GetBool() and 1.0 or 0.05
	Step("打开调试菜单", openStep, function()
		if not cv_open_menu:GetBool() then
			Log("跳过（zs_aiv_menu=0）")
			return
		end

		local canOpen = type(MakepDebugMenu) == "function"
		Check("menu/entrypoint", canOpen,
			"type(MakepDebugMenu)=" .. type(MakepDebugMenu))
		if not canOpen then
			Log("MakepDebugMenu 未定义 —— 客户端 cl_debugmenu.lua / vgui/pdebugmenu.lua 可能没下发成功")
			return
		end

		local frame = MakepDebugMenu()
		-- 已经开过时 MakepDebugMenu 可能返回 nil；按 name 找回既有面板
		if not IsValid(frame) then frame = FindDebugFrame() end
		debugFrame = IsValid(frame) and frame or nil
		observed.panel = IsValid(debugFrame) and 1 or 0
		Check("menu/panel", IsValid(debugFrame), tostring(frame))

		if IsValid(debugFrame) then
			local w, h = debugFrame:GetWide(), debugFrame:GetTall()
			Log("面板已创建: %s 尺寸 %dx%d 可见=%s",
				tostring(debugFrame), w, h, tostring(debugFrame:IsVisible()))
			Check("menu/visible", debugFrame:IsVisible() == true, tostring(debugFrame:IsVisible()))
			Check("menu/size", w >= 400 and h >= 300, string.format("%dx%d", w, h))
		end
	end)

	-- ---------------------------------------------------------------- 步骤 4
	Step("等布局稳定", cv_settle:GetFloat(), function()
		-- 调试菜单面板的 **name** 是 DEXRoundedFrame，而 **class** 是 LuaEditablePanel
		-- （实测日志：Panel: [name:DEXRoundedFrame][class:LuaEditablePanel]）。
		-- 只按 class 比会恒为 0，看起来像"面板没建出来"，属于假失败。
		local frames, byName = 0, 0
		for _, pnl in ipairs(vgui.GetAll() or {}) do
			if IsValid(pnl) then
				local cls = pnl.GetClassName and pnl:GetClassName() or ""
				local nm = pnl.GetName and pnl:GetName() or ""
				if cls == "DEXRoundedFrame" then frames = frames + 1 end
				if nm == "DEXRoundedFrame" then byName = byName + 1 end
			end
		end
		Log("DEXRoundedFrame：按 class=%d 按 name=%d（调试菜单是其中之一）", frames, byName)

		-- 布局稳定后仍在、仍可见，才算「面板真的显示出来了」
		Check("menu/persisted", IsValid(debugFrame) and debugFrame:IsVisible() == true,
			IsValid(debugFrame) and tostring(debugFrame:IsVisible()) or "面板已失效")

		-- 服务端快照：只有 zs_debugmenu_access 放开时才会同步，故只记 WARN
		local synced = istable(ZS_DEBUG) and ZS_DEBUG.ServerSynced == true
		observed.synced = synced and 1 or 0
		Check("debug/server-synced", synced,
			"access 未放开时属正常；visual-check.sh 会设 zs_debugmenu_access=1", true)
	end)

	-- ---------------------------------------------------------------- 步骤 5
	Step("引擎截图", 0.5, function()
		if not cv_shot:GetBool() then
			Log("跳过引擎截图（zs_aiv_shot=0），由 WSL 侧 PowerShell 负责")
			return
		end

		-- 引擎截图命令：GMod 里 jpeg 输出 JPEG（read_image 可读），
		-- screenshot 输出 TGA（read_image 读不了）。所以优先 jpeg。
		RunConsoleCommand("jpeg")
		Log("已发出 jpeg 命令（产物在 garrysmod/screenshots/）")
	end)

	-- ---------------------------------------------------------------- 步骤 6
	Step("写完成标记", 1.5, function()
		local total = EmitResult()
		Log("断言汇总：共 %d 条（pass=%d fail=%d warn=%d）", total, checkPass, checkFail, checkWarn)
		MarkDone("client-side sequence finished")
	end)

	-- ---------------------------------------------------------------- 步骤 7
	if cv_quit:GetBool() then
		Step("退出游戏", 2.0, function()
			RunConsoleCommand("quit")
		end)
	end
end

-- ============================================================================
-- 触发点
-- ============================================================================
hook.Add("InitPostEntity", "ZZ_AIV_Main", function()
	Arm()
end)

-- 兜底触发：本文件是「客户端连入之后」由服务端 SendLua 注入执行的，
-- InitPostEntity 那时早就过去了，所以**真正生效的触发点就是这里**。
--
-- 用重复 timer 而不是一次性 timer：注入时客户端可能还在进图，
-- LocalPlayer() 一开始是无效的，一次性的 timer 会永远错过触发（实测踩到：
-- 服务端 status 已报 1 humans，但此时注入时机刚过，客户端尚未就绪）。
--
-- 就绪判据分强弱两档：
--   强：LocalPlayer 有效 + 地图名非空 + 队伍已分配（Team() ~= 0，即不再是 TEAM_CONNECTING）
--   弱：30 秒后仍等不到强判据，就放宽继续，避免因为「这局没 spawn / 一直是旁观」
--       而永远不开菜单。
--   注意**不要**用 LocalPlayer():Alive() 当判据：实测玩家在一局里会死，
--   死了以后 Alive() 恒为 false，会让强判据永远不成立（Zombie Survival 尤其如此）。
--   也**不要**用 game.IsLoading —— 本客户端构建里这个函数不存在（实测 type 为 nil）。
local readyDeadline = SysTime() + 30

timer.Create("ZZ_AIV_WaitReady", 0.5, 0, function()
	if armed then
		timer.Remove("ZZ_AIV_WaitReady")
		return
	end

	local lp = LocalPlayer()
	local hasBase = IsValid(lp) and game.GetMap() ~= ""
	local hard = hasBase and lp:Team() ~= 0
	local soft = hasBase and SysTime() > readyDeadline

	if hard or soft then
		-- 先 Arm() 再 Log：Arm() 会 file.Write 覆写整个进度日志，
		-- 写在它前面的行会被抹掉（实测"客户端就绪"那行就是这样丢的）。
		Arm()
		Log("客户端就绪（地图=%s 强判据=%s 队伍=%s），开始流程",
			tostring(game.GetMap()), tostring(hard), tostring(lp:Team()))
		timer.Remove("ZZ_AIV_WaitReady")
	end
end)

-- 手动触发：控制台 zs_aiv_now
concommand.Add("zs_aiv_now", function()
	armed = false
	Arm()
end)
