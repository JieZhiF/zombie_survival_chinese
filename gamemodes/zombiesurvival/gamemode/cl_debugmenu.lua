-- ============================================================================
-- cl_debugmenu.lua — 调试菜单客户端（网络接收 / 取值读写 / 控制台命令）
-- ============================================================================
-- [作用]
--   1. 注册 zs_debugmenu 控制台命令（!debugmenu 聊天指令由服务端转发到此处打开面板）。
--   2. 接收服务端同步来的调试项取值，缓存到 ZS_DEBUG.ServerValues。
--   3. 提供统一读写入口：
--        ZS_DEBUG.SetClientValue(opt, value)  — 直接写客户端 ConVar
--        ZS_DEBUG.SetServerValue(opt, value)  — 发包请求服务端改写（服务端白名单校验）
--        ZS_DEBUG.RunOption(opt)              — 执行诊断命令（按 realm 自动选择本地/发包）
--        ZS_DEBUG.GetCurrentValue(opt)        — 取当前值（客户端项读 ConVar，服务端项读快照）
--   4. 提供 zs_debug_dump 控制台命令：把整张注册表连同当前取值打印到控制台。
--
-- [数据流]
--   聊天框 !debugmenu → 服务端鉴权 → 下发快照(STATE_SNAPSHOT) → 客户端打开面板 pDebugMenu
-- ============================================================================

if not CLIENT then return end

-- 与服务端 sv_debugmenu.lua 保持一致的协议常量
local MODE_REQUEST = 1
local MODE_SET = 2
local MODE_ACTION = 3

local STATE_SNAPSHOT = 1
local STATE_SET = 2

-- 服务端调试项的取值缓存：cvarName -> value(string)
ZS_DEBUG.ServerValues = ZS_DEBUG.ServerValues or {}

-- 服务端快照是否已经收到过（用于界面提示“同步中”）
ZS_DEBUG.ServerSynced = ZS_DEBUG.ServerSynced or false

-- ============================================================================
-- ZS_DEBUG.GetCurrentValue(opt) — 取选项当前值的字符串形式
-- 客户端项直接读 ConVar；服务端项读服务端同步过来的快照。
-- 返回 nil 表示尚未注册 / 尚未同步。
-- ============================================================================
function ZS_DEBUG.GetCurrentValue(opt)
	if not opt then return nil end

	if opt.realm == "server" then
		if not opt.cvar then return nil end
		return ZS_DEBUG.ServerValues[opt.cvar]
	end

	return ZS_DEBUG.ReadValue(opt)
end

-- ============================================================================
-- ZS_DEBUG.SetClientValue(opt, value) — 写入客户端 ConVar
-- ConVar 尚未创建时退回 RunConsoleCommand（例如对应模块还没加载）
-- ============================================================================
function ZS_DEBUG.SetClientValue(opt, value)
	if not opt or not opt.cvar then return end

	local safe = ZS_DEBUG.ClampValue(opt, value)
	if not safe then return end

	local cvar = GetConVar(opt.cvar)
	if cvar then
		cvar:SetString(safe)
	else
		RunConsoleCommand(opt.cvar, safe)
	end
end

-- ============================================================================
-- ZS_DEBUG.SetServerValue(opt, value) — 请求服务端改写其 ConVar
-- 服务端会再做一次白名单与取值校验，客户端这里的规整只是提前过滤非法输入。
-- ============================================================================
function ZS_DEBUG.SetServerValue(opt, value)
	if not opt or not opt.cvar then return end

	local safe = ZS_DEBUG.ClampValue(opt, value)
	if not safe then return end

	net.Start(NET_MSG.DEBUGMENU)
		net.WriteUInt(MODE_SET, 4)
		net.WriteString(opt.cvar)
		net.WriteString(safe)
	net.SendToServer()
end

-- ============================================================================
-- ZS_DEBUG.RequestServerState() — 请求一份服务端调试项全量快照
-- ============================================================================
function ZS_DEBUG.RequestServerState()
	net.Start(NET_MSG.DEBUGMENU)
		net.WriteUInt(MODE_REQUEST, 4)
	net.SendToServer()
end

-- ============================================================================
-- ZS_DEBUG.RunOption(opt) — 执行诊断命令（kind == "action"）
-- ============================================================================
function ZS_DEBUG.RunOption(opt)
	if not opt or opt.kind ~= "action" or not opt.command then return end

	if opt.realm == "server" then
		net.Start(NET_MSG.DEBUGMENU)
			net.WriteUInt(MODE_ACTION, 4)
			net.WriteString(opt.command)
		net.SendToServer()
	else
		RunConsoleCommand(opt.command)
	end
end

-- ============================================================================
-- 网络接收：服务端下发调试项取值
-- ============================================================================
net.Receive(NET_MSG.DEBUGMENU_STATE, function()
	local mode = net.ReadUInt(4)

	if mode == STATE_SNAPSHOT then
		local count = net.ReadUInt(16)
		local bOpen = net.ReadBit() == 1

		ZS_DEBUG.ServerValues = {}

		for _ = 1, count do
			local cvarName = net.ReadString()
			local value = net.ReadString()
			ZS_DEBUG.ServerValues[cvarName] = value
		end

		ZS_DEBUG.ServerSynced = true

		-- 通知已打开的菜单刷新数值（不影响滚动位置）
		hook.Run("ZS_DebugMenu_StateUpdated")

		if bOpen then
			MakepDebugMenu()
		end

		return
	end

	if mode == STATE_SET then
		local cvarName = net.ReadString()
		local value = net.ReadString()

		ZS_DEBUG.ServerValues[cvarName] = value

		hook.Run("ZS_DebugMenu_StateUpdated")
		return
	end
end)

-- ============================================================================
-- 控制台命令：zs_debugmenu — 直接打开调试菜单（不经过聊天指令）
-- ============================================================================
concommand.Add("zs_debugmenu", function()
	ZS_DEBUG.RequestServerState()
	MakepDebugMenu()
end)

-- ============================================================================
-- 控制台命令：zs_debug_dump — 把整张调试注册表连同当前取值打印到控制台
-- 便于复现问题时把状态复制给别人，或写入反馈报告。
-- ============================================================================
concommand.Add("zs_debug_dump", function()
	local lines = {}

	lines[#lines + 1] = "==================== ZS 调试状态总览 ===================="
	lines[#lines + 1] = string.format("注册表版本: %s   条目: %d（客户端 %d / 服务端 %d）",
		tostring(ZS_DEBUG.Version), #ZS_DEBUG.Options,
		#ZS_DEBUG.ClientOptions, #ZS_DEBUG.ServerOptions)

	local lastCategory

	for _, opt in ipairs(ZS_DEBUG.Options) do
		-- 按分类分节输出，方便阅读
		if opt.category ~= lastCategory then
			lastCategory = opt.category
			lines[#lines + 1] = ""
			lines[#lines + 1] = string.format("---- [%s] ----", ZS_DEBUG.CategoryName(opt.category))
		end

		if opt.kind == "action" then
			lines[#lines + 1] = string.format("  %-9s %-24s 命令: %s",
				opt.realm == "server" and "(服务端)" or "(客户端)",
				ZS_DEBUG.Text(opt.name), tostring(opt.command))
		else
			local value = ZS_DEBUG.GetCurrentValue(opt)
			lines[#lines + 1] = string.format("  %-9s %-24s %s = %s",
				opt.realm == "server" and "(服务端)" or "(客户端)",
				ZS_DEBUG.Text(opt.name), tostring(opt.cvar),
				value ~= nil and value or "未同步/未注册")
		end
	end

	lines[#lines + 1] = ""
	lines[#lines + 1] = "==================== 状态总览结束 ===================="

	print(table.concat(lines, "\n"))

	-- 顺便把服务端那一半也刷成最新的，方便紧接着再执行一次
	ZS_DEBUG.RequestServerState()
end)
