-- ============================================================================
-- sv_debugmenu.lua — 调试菜单服务端（!debugmenu 聊天指令 / 权限 / 状态同步）
-- ============================================================================
-- [作用]
--   1. 注册访问权限 ConVar zs_debugmenu_access。
--   2. 监听聊天框指令：!debugmenu / /debugmenu → 校验权限后让该玩家打开调试菜单。
--   3. 调试菜单的网络协议：
--        C→S DEBUGMENU  MODE_REQUEST  : 请求全部服务端调试项当前值
--        C→S DEBUGMENU  MODE_SET      : 设置某个【注册表白名单内】的服务端 ConVar
--        C→S DEBUGMENU  MODE_ACTION   : 执行某个【注册表白名单内】的服务端诊断命令
--        S→C STATE      MODE_SNAPSHOT : 全量快照（并可顺带打开面板）
--        S→C STATE      MODE_SET      : 单项更新（广播给所有已打开菜单的管理员）
--   4. 提供 zs_profiler_viz 服务端诊断命令（可视化导航节点）。
--
-- [安全]
--   客户端只能改注册表（sh_debugregistry.lua）里登记的 server 端条目，
--   取值经 ZS_DEBUG.ClampValue 规整；未登记的名字一律拒绝。
-- ============================================================================

if not SERVER then return end

local MODE_REQUEST = 1
local MODE_SET = 2
local MODE_ACTION = 3

local STATE_SNAPSHOT = 1
local STATE_SET = 2

-- ============================================================================
-- 访问权限 ConVar
--   0 = 仅管理员（默认）  1 = 所有人  2 = 仅超级管理员
-- ============================================================================
CreateConVar("zs_debugmenu_access", "0", FCVAR_ARCHIVE,
	"谁可以打开调试菜单：0=仅管理员 1=所有人 2=仅超级管理员")

-- ============================================================================
-- GM:CanUseDebugMenu(pl) — 判断玩家是否有权打开调试菜单
-- ============================================================================
function GM:CanUseDebugMenu(pl)
	if not IsValid(pl) then return false end

	local cvar = GetConVar("zs_debugmenu_access")
	local access = cvar and cvar:GetInt() or ZS_DEBUG.ACCESS_ADMIN

	if access == ZS_DEBUG.ACCESS_EVERYONE then
		return true
	end

	-- 使用 gamemode 回调，便于服务器通过 PlayerIsAdmin 覆盖管理员判定
	if access == ZS_DEBUG.ACCESS_SUPERADMIN then
		return pl:IsSuperAdmin()
	end

	return gamemode.Call("PlayerIsAdmin", pl) == true or pl:IsAdmin()
end

-- ============================================================================
-- 发送全量快照：服务端所有已注册调试项 + 当前取值
-- 参数：
--   pl     — 目标玩家
--   bOpen  — 是否顺带通知客户端立刻打开面板
-- ============================================================================
local function SendDebugSnapshot(pl, bOpen)
	if not IsValid(pl) then return end

	local options = ZS_DEBUG.ServerOptions
	local cvarCount = 0

	-- 先数一遍真正的 ConVar 项（action 项不需要同步值）
	for _, opt in ipairs(options) do
		if opt.kind ~= "action" and opt.cvar then
			cvarCount = cvarCount + 1
		end
	end

	net.Start(NET_MSG.DEBUGMENU_STATE)
		net.WriteUInt(STATE_SNAPSHOT, 4)
		net.WriteUInt(cvarCount, 16)
		net.WriteBit(bOpen and true or false)

		for _, opt in ipairs(options) do
			if opt.kind ~= "action" and opt.cvar then
				local value = ZS_DEBUG.ReadValue(opt) or opt.default or ""
				net.WriteString(opt.cvar)
				net.WriteString(value)
			end
		end
	net.Send(pl)
end

-- ============================================================================
-- 广播单项更新给所有有权限使用调试菜单的真人玩家（避免向全服/DEbot 广播）
-- 参数：cvar — 变动的 ConVar 名；value — 新值字符串
-- ============================================================================
local function BroadcastDebugValue(cvar, value)
	local recipients = {}
	for _, ply in ipairs(player.GetHumans()) do
		if IsValid(ply) and gamemode.Call("CanUseDebugMenu", ply) then
			recipients[#recipients + 1] = ply
		end
	end
	if #recipients == 0 then return end

	net.Start(NET_MSG.DEBUGMENU_STATE)
		net.WriteUInt(STATE_SET, 4)
		net.WriteString(cvar)
		net.WriteString(tostring(value))
	net.Send(recipients)
end

-- ============================================================================
-- 网络接收：客户端请求
-- ============================================================================
net.Receive(NET_MSG.DEBUGMENU, function(len, pl)
	if not IsValid(pl) then return end

	-- 所有请求都要过权限校验，防止普通玩家绕过聊天指令直接发包
	if not gamemode.Call("CanUseDebugMenu", pl) then return end

	local now = CurTime()
	if (pl._NextDebugMenuNet or 0) > now then return end
	pl._NextDebugMenuNet = now + 0.1

	local mode = net.ReadUInt(4)

	if mode == MODE_REQUEST then
		SendDebugSnapshot(pl, false)
		return
	end

	if mode == MODE_SET then
		local cvarName = net.ReadString()
		local value = net.ReadString()

		local opt = ZS_DEBUG.ServerCvarWhitelist[cvarName]
		if not opt then return end

		-- 请求被拒绝时把权威值回发给该玩家，避免客户端界面停留在未生效的取值上
		local function RejectAndResync()
			local cvar = GetConVar(cvarName)
			if not cvar then return end

			net.Start(NET_MSG.DEBUGMENU_STATE)
				net.WriteUInt(STATE_SET, 4)
				net.WriteString(cvarName)
				net.WriteString(cvar:GetString())
			net.Send(pl)
		end

		local safe = ZS_DEBUG.ClampValue(opt, value)
		if not safe then
			RejectAndResync()
			return
		end

		-- 风险项（含“访问权限”自身）一律要求超级管理员，避免普通管理员误改锁死
		if opt.danger and not pl:IsSuperAdmin() then
			pl:ChatPrint(ZS_DEBUG.TextFor(pl, {
				zh = "[调试菜单] 该项有风险，需要超级管理员权限。",
				en = "[DebugMenu] This option is risky and requires superadmin.",
			}))
			RejectAndResync()
			return
		end

		local cvar = GetConVar(cvarName)
		if not cvar then
			RejectAndResync()
			return
		end

		cvar:SetString(safe)

		-- 让所有开着菜单的人看到同步后的值
		BroadcastDebugValue(cvarName, safe)

		print(string.format("[ZS DebugMenu] %s 将 %s 设为 %s", pl:Name(), cvarName, safe))
		return
	end

	if mode == MODE_ACTION then
		local cmdName = net.ReadString()

		local opt = ZS_DEBUG.ServerCommandWhitelist[cmdName]
		if not opt then return end

		-- 部分诊断命令本身要求更高权限（如节点可视化会生成实体）
		if opt.danger and not pl:IsSuperAdmin() then
			pl:ChatPrint(ZS_DEBUG.TextFor(pl, {
				zh = "[调试菜单] 该命令需要超级管理员权限。",
				en = "[DebugMenu] This command requires superadmin.",
			}))
			return
		end

		print(string.format("[ZS DebugMenu] %s 执行诊断命令 %s", pl:Name(), cmdName))
		pl:ConCommand(cmdName)
		return
	end
end)

-- ============================================================================
-- 聊天指令：!debugmenu / /debugmenu
-- 权限通过后通知客户端打开调试菜单（客户端 cl_debugmenu.lua 负责打开面板）
-- ============================================================================
hook.Add("PlayerSay", "ZS_DebugMenu_Command", function(pl, text)
	if not IsValid(pl) then return end

	local cmd = string.lower(string.Trim(text or ""))

	if cmd ~= "!debugmenu" and cmd ~= "/debugmenu" and cmd ~= "!debug" and cmd ~= "/debug" then
		return
	end

	if not gamemode.Call("CanUseDebugMenu", pl) then
		pl:ChatPrint(ZS_DEBUG.TextFor(pl, {
			zh = "[调试菜单] 你没有权限打开调试菜单。",
			en = "[DebugMenu] You are not allowed to open the debug menu.",
		}))
		-- 吞掉这条消息，避免指令出现在公共聊天里
		return ""
	end

	-- 先推一份服务端取值，再让客户端打开面板，保证打开时数据已是最新
	SendDebugSnapshot(pl, true)

	-- 返回空串：指令不进入公共聊天
	return ""
end)

-- ============================================================================
-- 服务端诊断命令：zs_profiler_viz
-- 在地图上可视化所有已学习到的导航节点（红色 Breen 模型，无碰撞）
-- ============================================================================
concommand.Add("zs_profiler_viz", function(sender, command, arguments)
	-- 允许控制台（sender 为 nil/世界）与超管执行
	if IsValid(sender) and not sender:IsSuperAdmin() then return end

	local gm = GM or GAMEMODE
	if not gm or not gm.DebugProfiler then
		print("[ZS DebugMenu] 当前 gamemode 未提供 DebugProfiler()")
		return
	end

	if not gm.ProfilerNodes then
		print("[ZS DebugMenu] 节点表尚未建立（ProfilerNodes 为 nil），当前地图可能未启用寻路学习")
		return
	end

	gm:DebugProfiler()

	local count = #gm.ProfilerNodes
	print(string.format("[ZS DebugMenu] 已可视化 %d 个导航节点（红色 Breen 模型，重开地图才会清除）", count))

	if IsValid(sender) then
		sender:ChatPrint(ZS_DEBUG.TextFor(sender, {
			zh = string.format("[调试菜单] 已可视化 %d 个导航节点，重开地图后清除。", count),
			en = string.format("[DebugMenu] Visualized %d nav nodes; reload the map to clear them.", count),
		}))
	end
end)

-- ============================================================================
-- 控制台命令：zs_debugmenu_access_set <0|1|2>
-- 方便没有超管权限时从服务器控制台直接调整访问权限
-- ============================================================================
concommand.Add("zs_debugmenu_access_set", function(sender, command, arguments)
	if IsValid(sender) then return end

	local value = math.Clamp(tonumber(arguments and arguments[1]) or 0, 0, 2)
	RunConsoleCommand("zs_debugmenu_access", tostring(value))
	print("[ZS DebugMenu] zs_debugmenu_access = " .. value)
end)
