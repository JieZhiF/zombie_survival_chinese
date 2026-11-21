--[[
    ZSC 内置机器人启动桥接器（单模内置 + 外部机器人切换开关）

    游戏内位置：游戏模式加载时由 shared.lua 的 loader.LoadDir(".") 自动装载；无独立界面
    文件位置：
        本文件    gamemode/sh_d3bot_bridge.lua                     内置机器人开关（zs_builtin_bot）、单模启动与场景基准命令适配
        关联      gamemode/d3bot/sh_boot.lua                       内置机器人单模启动入口
                  gamemode/sh_debugregistry.lua                    调试菜单注册表（登记机器人 ConVar 与场景基准命令）
                  gamemode/sv_nailsave.lua                         地图防线存取（提供 LoadSavedBarricadeForScenario 供场景基准复用）
                  lua/ulx/modules/sh/ulx_zs_builtin_bot.lua        内置机器人 ULX 命令入口（独立文件名，不覆盖外部插件）
    常改：
        内置开关        cvBuiltinBot             开关与外部让位区，L22
        启动入口        BootBuiltinBot           装载执行区，L41
        基准命令别名    RegisterScenarioAliases  场景基准适配区，L77
    区域：
        1 开关与外部让位   2 单模启动   3 场景基准与防线适配
]]

-- ============================================================================
-- 1. 开关与外部让位
-- ============================================================================
local cvBuiltinBot = CreateConVar(
	"zs_builtin_bot",
	"1",
	bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED),
	"启用 ZSC 内置机器人（0 = 禁用内置以使用外部机器人插件；修改后切换地图生效）"
)

local gm = GM or GAMEMODE
local gmFolder = (gm and gm.FolderName) or "zombiesurvival"

---@return boolean
local function isExternalBotPresent()
	return D3bot ~= nil and (D3bot._Loaded == true or D3bot.MapNavMeshNetworkStr ~= nil)
end

-- ============================================================================
-- 2. 单模启动
-- ============================================================================
---@return table|nil
local function BootBuiltinBot()
	if not cvBuiltinBot:GetBool() then
		if SERVER then
			MsgN("[ZSC] 内置机器人已禁用 (zs_builtin_bot = 0)，等待外部机器人接管。")
		end
		return nil
	end

	-- 外部 addon 的 lua/autorun/d3bot.lua 会先于 gamemode 加载；若外部已装载则自动让位
	if isExternalBotPresent() then
		if SERVER then
			MsgN("[ZSC] 检测到外部 D3bot/DEbot 已加载，ZSC 内置机器人自动让位。")
		end
		return D3bot
	end

	if SERVER then
		AddCSLuaFile("d3bot/sh_boot.lua")
	elseif not file.Exists(gmFolder .. "/gamemode/d3bot/sh_boot.lua", "LUA") then
		return nil
	end

	local boot = include("d3bot/sh_boot.lua")
	if type(boot) ~= "function" then
		return nil
	end

	return boot()
end

BootBuiltinBot()

-- ============================================================================
-- 3. 场景基准与防线适配
-- ============================================================================
---@return nil
local function RegisterScenarioAliases()
	if not SERVER then return end
	if not (D3bot and D3bot.ScenarioBench) then return end

	-- 调试菜单（!debugmenu）白名单校验要求 opt.command 为合法无空格 ConCommand 且在 concommand.GetTable() 中存在；
	-- 注册带下划线档位后缀的快捷命令（d3bot_scenario_run_low/medium/high），使 pl:ConCommand() 与白名单自检双通。
	if concommand and concommand.Add then
		local tiers = { "low", "medium", "high" }
		for _, tier in ipairs(tiers) do
			concommand.Add("d3bot_scenario_run_" .. tier, function(ply, _, args)
				if IsValid(ply) and not ply:IsSuperAdmin() then return end
				D3bot.ScenarioBench.Run(ply, tier, args and args[1], args and args[2], args and args[3])
			end)
		end
	end

	-- 优先复用 sv_nailsave.lua 的 LoadSavedBarricadeForScenario，同步 nailSaveLoaded 状态防重复生成防线
	local origLoadBarricade = D3bot.ScenarioBench.LoadSavedBarricade
	D3bot.ScenarioBench.LoadSavedBarricade = function(ply)
		if GAMEMODE and GAMEMODE.LoadSavedBarricadeForScenario then
			local count, anchorPos = GAMEMODE:LoadSavedBarricadeForScenario(game.GetMap())
			if count and count > 0 then
				return count, anchorPos
			end
		end
		if origLoadBarricade then
			return origLoadBarricade(ply)
		end
		return 0, nil
	end
end

RegisterScenarioAliases()
