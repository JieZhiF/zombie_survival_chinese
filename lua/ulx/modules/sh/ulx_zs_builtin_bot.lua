--[[
    ZSC 内置机器人 ULX 模块入口（独立文件名，零 VFS 冲突）

    游戏内位置：服务器加载 ULX 时自动扫描 lua/ulx/modules/sh/，注册 !human 及 !bot 系列指令
    文件位置：
        本文件    lua/ulx/modules/sh/ulx_zs_builtin_bot.lua                        Addon 根级 ULX 转发入口（不覆盖外部 ulx_d3bot_module.lua）
        关联      gamemodes/zombiesurvival/gamemode/d3bot/ulx_d3bot_module.lua     内置机器人 ULX 指令实现
                  gamemodes/zombiesurvival/gamemode/sh_d3bot_bridge.lua            内置机器人总开关（zs_builtin_bot）与启动桥接
    常改：
        内置开关        cvBuiltinBot             守卫与开关区，L23
        加载入口        LoadBuiltinULXModule     转发装载区，L50
    区域：
        1 开关与外部让位守卫   2 转发装载
]]

-- ============================================================================
-- 1. 开关与外部让位守卫
-- ============================================================================
if SERVER then
	AddCSLuaFile()
end

local cvBuiltinBot = CreateConVar(
	"zs_builtin_bot",
	"1",
	bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED),
	"启用 ZSC 内置机器人（0 = 禁用内置以使用外部机器人插件；修改后切换地图生效）"
)

-- 禁用内置机器人、或已检测到外部 D3bot/DEbot ULX 模块时自动让位
if not cvBuiltinBot:GetBool() then
	return
end
if D3bot and D3bot._ULXLoaded then
	return
end
if file.Exists("ulx/modules/sh/ulx_d3bot_module.lua", "LUA") then
	return
end

-- ============================================================================
-- 2. 转发装载
-- ============================================================================
local CANDIDATE_PATHS = {
	"zombiesurvival/gamemode/d3bot/ulx_d3bot_module.lua",
	"gamemodes/zombiesurvival/gamemode/d3bot/ulx_d3bot_module.lua",
}

---@return boolean
local function LoadBuiltinULXModule()
	for _, relPath in ipairs(CANDIDATE_PATHS) do
		if file.Exists(relPath, "LUA") then
			if SERVER then
				AddCSLuaFile(relPath)
			end
			include(relPath)
			return true
		end
	end
	return false
end

LoadBuiltinULXModule()
