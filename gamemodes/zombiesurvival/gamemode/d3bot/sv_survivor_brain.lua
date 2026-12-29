--[[
    幸存者（人类）机器人 IAUS + HTN 决策脑入口（子模块装载器）

    游戏内位置：开启 `d3bot_survivors_enabled 1` 且人类阵营存在 Bot 时自动运行
    文件位置：
        本文件    d3bot/sv_survivor_brain.lua                    按固定顺序装载 survivor_brain/* 子模块
        关联      d3bot/survivor_brain/01_roles_htn.lua          常量、工具识别、角色分工、轻量 HTN
                  d3bot/survivor_brain/02_support.lua            威胁评分、倒地救援/自救、医疗与维修
                  d3bot/survivor_brain/03_economy.lua            补给箱、点数商店、重构升级与 Worth 配装
                  d3bot/survivor_brain/04_tactics.lua            空间安全、闪避、手雷、防线分散与撤退
                  d3bot/survivor_brain/05_think.lua              IAUS 意图评分与 SB.EvaluateThink 入口
                  其余见 docs/ai/index.md
    常改：
        子模块加载链    SUBMODULES    装载器区，L32
    区域：
        1 命名空间初始化  2 双环境（GMod/纯 Lua）子模块装载
]]

D3bot.SurvivorBrain = D3bot.SurvivorBrain or {}

---@return string|nil
local function detectBaseDir()
	if not (debug and debug.getinfo) then return nil end
	local info = debug.getinfo(1, "S")
	local src = info and info.source or ""
	if src:sub(1, 1) == "@" then
		src = src:sub(2)
	end
	return src:match("^(.*)[/\\]")
end

local SUBMODULES = {
	"01_roles_htn.lua",
	"02_support.lua",
	"03_economy.lua",
	"04_tactics.lua",
	"05_think.lua",
}

local baseDir = (not include) and detectBaseDir() or nil

for i = 1, #SUBMODULES do
	local name = SUBMODULES[i]
	if include then
		-- GMod include() 相对当前文件所在目录（d3bot/）解析，不可再拼 d3bot/ 前缀
		include("survivor_brain/" .. name)
	elseif baseDir and dofile then
		dofile(baseDir .. "/survivor_brain/" .. name)
	else
		error("sv_survivor_brain: 无法定位子模块加载器 (" .. name .. ")")
	end
end
