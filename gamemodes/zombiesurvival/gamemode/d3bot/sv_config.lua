-- ============================================================================
-- sv_config.lua — DEbot Server Configuration & ConVar Runtime Sync
-- Preserves all D3bot.* config fields while exposing runtime ConVars.
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.BotSeeTr = {
	mins = Vector(-15, -15, -15),
	maxs = Vector(15, 15, 15),
	mask = MASK_PLAYERSOLID
}

D3bot.ValveNav = true						-- Enable the use of auto-generated nav-meshes ("SourceNav").
D3bot.ValveNavOverride = false				-- When true: Prefer auto-generated nav-meshes ("SourceNav") over manually created nav-meshes ("D3botNav").

-- Fixed typo "prop_resupply" -> "prop_resupplybox" and expanded ZS deployables list.
D3bot.NodeDamageEnts = {
	"prop_*turret",
	"prop_arsenalcrate",
	"prop_resupplybox",
	"prop_zapper*",
	"prop_repairfield",
	"prop_medicfield",
	"prop_remantler",
	"prop_ffemitter",
}

D3bot.LinkDeathCostRaise = 300
D3bot.BotConsideringDeathCostAntichance = 3
D3bot.BotAngLerpFactor = 0.125					-- Linear interpolation factor between the current viewing angle and target viewing angle.
D3bot.BotAttackAngLerpFactor = 0.125			-- See above, but for attacking.
D3bot.BotAimAngLerpFactor = 0.5					-- See above, but for aiming with guns.
D3bot.BotAimPosVelocityOffshoot = 0.4			-- Offshoot for position prediction of moving targets in seconds.
D3bot.BotJumpAntichance = 25
D3bot.BotDuckAntichance = 25
D3bot.FaceTargetOffshootFactor = 0.2			-- Factor that reduces the offshoot when the target is within attack range.

D3bot.ZombiesPerPlayer = 0.45					-- Number of bot zombies per player (1.5x).
D3bot.ZombiesPerPlayerMax = 3.0					-- Limits amount of zombies to this zombie/player ratio. (Not including ZombiesCountAddition)
D3bot.ZombiesPerPlayerWave = 0.30				-- Number of additional bot zombies every wave for every player on the server.
D3bot.ZombiesPerMinute = 0						-- Number of additional bot zombies every minute.
D3bot.ZombiesPerWave = 0.6						-- Number of additional bot zombies every wave.
D3bot.ZombiesCountAddition = 0					-- Number of additional bot zombies.
D3bot.SurvivorsPerPlayer = 1					-- Survivor bots per total player (non bot) amount. They will only spawn pre round.
D3bot.SurvivorCountAddition = 1					-- BotMod for survivor bots.

-- Survivor (human) bots are enabled/disabled via D3bot.SurvivorsEnabled or d3bot_survivors_enabled ConVar.
D3bot.SurvivorsEnabled = false					-- If true, survivor bots are allowed to exist by spawning pre-round or redeeming.

D3bot.IsSelfRedeemEnabled = true				-- Enable or disable the !human command.
D3bot.SelfRedeemWaveMax = 1						-- The maximum wave a player can use !human.
D3bot.StartBonus = nil							-- Number of additional points players get at the start of a round.

D3bot.DisableBotCrows = true					-- Disable crows from being controlled by the bot.

-- Name file to use for bot names (loaded from names/<BotNameFile>.lua).
D3bot.BotNameFile = "fng_usernames"

D3bot.UseConsoleBots = false					-- If true, bots are spawned via console command "bot".

D3bot.DisableNodeDamage = false					-- Prevents players taking damage from any "DMGPerSecond" parameter.
D3bot.NodeDamageInterval = 1					-- Time in seconds between taking damage from any "DMGPerSecond" parameter.

D3bot.BotUpdateDelay = 1						-- Delay in seconds on how long it takes for a bot to update.

D3bot.BotKickReason = "I did my job. :)"

-- Runtime diagnostics & AI toggles
D3bot.DebugAI = false
D3bot.SmartSpawnEnabled = true

-- Navigation recovery & tactical target-splitting defaults
D3bot.FlowFieldInterval = 1.0					-- Base FlowField refresh interval in seconds (0.3-5.0; seed changes trigger faster at 0.5s).
D3bot.LinkBlacklistTTL = 25						-- Seconds before a blacklisted nav edge expires automatically.
D3bot.StuckSuicideEnabled = true				-- Allow regular zombies to suicide & respawn after prolonged majorStuck.
D3bot.StuckSuicideSec = 15						-- Seconds of prolonged majorStuck before fallback recovery triggers.
D3bot.ObjectiveSplitPct = 25					-- Percentage of zombie rerolls targeting deployables/sigils instead of humans.
D3bot.UseUtilityBrain = true					-- Phase 1: Enable IAUS Utility AI + lightweight HTN tactical brain.
D3bot.UseContextSteering = true					-- Phase 1: Enable 8-slot Context Steering local obstacle/crowd avoidance.
D3bot.UseBanditDirector = true					-- Phase 2: Enable online Discounted-UCB1 Contextual Bandit macro strategy director.
D3bot.UseRecastNav = true						-- Phase 3: Enable optional native gmsv_zsnav Recast/Detour 3D nav backend (auto-fallback if absent).
D3bot.RecastSyncBarricades = true				-- Phase 3: Sync nailed ZS barricades to DetourTileCache as dynamic OBB obstacles.
D3bot.UseSurvivorBrain = true					-- Survivor: Enable IAUS Utility + HTN brain for human bots.
D3bot.SurvivorRealEconomy = true				-- Survivor: Use real ZS ammo/points shop/resupply boxes (false = infinite ammo stress-test fallback).
D3bot.SurvivorRoles = true						-- Survivor: Enable adaptive squad roles (assault / medic / engineer).
D3bot.SurvivorTactics = true					-- Survivor Phase 2: Dodge projectiles/pouncers, scoped snipers, shotgun spacing, grenades, sigil escape.

--------------------------------------------------------------------------------
-- ConVar-backed runtime config synchronization
--------------------------------------------------------------------------------
if CreateConVar and cvars and cvars.AddChangeCallback then
	local cvarFlags = bit.bor(FCVAR_ARCHIVE, FCVAR_NOTIFY)

	local cvEnabled = CreateConVar("d3bot_enabled", "1", cvarFlags, "启用或停用 DEbot 机器人 AI 运行时主循环与人口调度")
	local cvSurvivors = CreateConVar("d3bot_survivors_enabled", D3bot.SurvivorsEnabled and "1" or "0", cvarFlags, "允许生成并接管幸存者（人类阵营）机器人")
	local cvSmartSpawn = CreateConVar("d3bot_smartspawn", D3bot.SmartSpawnEnabled and "1" or "0", cvarFlags, "启用基于 FlowField 距离场的僵尸智能选点重生")
	local cvDebugAI = CreateConVar("d3bot_debug_ai", D3bot.DebugAI and "1" or "0", FCVAR_ARCHIVE, "在服务端控制台输出 DEbot 详细 AI 诊断日志")
	local cvZombiesMod = CreateConVar("d3bot_zombies_mod", tostring(D3bot.ZombiesCountAddition or 0), cvarFlags, "在基础僵尸数量公式上额外增减的僵尸机器人数量修正")
	local cvSchedulerBudget = CreateConVar("d3bot_scheduler_budget_ms", "1.5", FCVAR_ARCHIVE, "D3bot.Scheduler 时间片协程每帧最大 CPU 预算（毫秒）")
	local cvFlowFieldInterval = CreateConVar("d3bot_flowfield_interval", string.format("%.1f", D3bot.FlowFieldInterval or 1.0), cvarFlags, "FlowField 流场基础刷新周期（秒，0.3-5.0；人类跨节点移动时最快 0.5s 触发）")
	local cvBlacklistTTL = CreateConVar("d3bot_blacklist_ttl", tostring(D3bot.LinkBlacklistTTL or 25), cvarFlags, "黑名单导航边自动解封的过期时间（秒，5-300）")
	local cvStuckSuicide = CreateConVar("d3bot_stuck_suicide", D3bot.StuckSuicideEnabled and "1" or "0", cvarFlags, "允许普通僵尸在长时间严重卡死脱困失败后自动自杀重刷")
	local cvStuckSuicideSec = CreateConVar("d3bot_stuck_suicide_sec", tostring(D3bot.StuckSuicideSec or 15), cvarFlags, "僵尸严重卡死触发自杀重刷或 Boss 拉回的基础超时秒数（5-120）")
	local cvObjectiveSplitPct = CreateConVar("d3bot_objective_split_pct", tostring(D3bot.ObjectiveSplitPct or 25), cvarFlags, "僵尸目标重选时分流拆毁关键部署物与未腐化符印的权重占比（0-80%）")
	local cvUtilityBrain = CreateConVar("d3bot_utility_brain", D3bot.UseUtilityBrain and "1" or "0", cvarFlags, "启用 Phase 1 Utility AI (IAUS) + 轻量 HTN 战术决策脑")
	local cvContextSteering = CreateConVar("d3bot_context_steering", D3bot.UseContextSteering and "1" or "0", cvarFlags, "启用 Phase 1 8 槽位 Context Steering 局部避障与群体分流")
	local cvBanditDirector = CreateConVar("d3bot_bandit_director", D3bot.UseBanditDirector and "1" or "0", cvarFlags, "启用 Phase 2 在线 Contextual Bandit 宏观战术自适应导演（零真人遥测）")
	local cvRecastNav = CreateConVar("d3bot_recast_nav", D3bot.UseRecastNav and "1" or "0", cvarFlags, "启用 Phase 3 原生 64 位 gmsv_zsnav Recast/Detour 3D 导航引擎（缺失时自动无感降级）")
	local cvRecastBarricades = CreateConVar("d3bot_recast_barricades", D3bot.RecastSyncBarricades and "1" or "0", cvarFlags, "将玩家搭建的路障动态同步为 DetourTileCache OBB 障碍物")
	local cvSurvivorBrain = CreateConVar("d3bot_survivor_brain", D3bot.UseSurvivorBrain and "1" or "0", cvarFlags, "启用幸存者（人类）机器人 IAUS Utility + HTN 决策脑")
	local cvSurvivorRealEconomy = CreateConVar("d3bot_survivor_real_economy", D3bot.SurvivorRealEconomy and "1" or "0", cvarFlags, "幸存者机器人启用真实 ZS 弹药、商店购买与补给箱规则（0 为压测无限弹药兜底）")
	local cvSurvivorRoles = CreateConVar("d3bot_survivor_roles", D3bot.SurvivorRoles and "1" or "0", cvarFlags, "幸存者机器人启用动态小队分工（输出 / 医疗 / 保守工兵）")
	local cvSurvivorTactics = CreateConVar("d3bot_survivor_tactics", D3bot.SurvivorTactics and "1" or "0", cvarFlags, "幸存者机器人启用二期战术反射（躲投射物/飞蟹/冲锋、狙击开镜、霰弹控距、聚群投雷、印记逃生）")
	local cvNameFile = CreateConVar("d3bot_name_file", "", FCVAR_ARCHIVE, "可选：覆盖 D3bot.BotNameFile 的名字表文件名（留空则沿用 sv_config.lua 默认值）")

	local function syncFromConVars()
		D3bot.ConfigEnabled = cvEnabled:GetBool()
		if D3bot.IsEnabled then
			D3bot.IsEnabledCached = D3bot.ConfigEnabled and D3bot.IsEnabled() or false
		end
		D3bot.SurvivorsEnabled = cvSurvivors:GetBool()
		D3bot.SmartSpawnEnabled = cvSmartSpawn:GetBool()
		if D3bot.ZS and D3bot.ZS.SmartSpawn then
			D3bot.ZS.SmartSpawn.Enabled = D3bot.SmartSpawnEnabled
		end
		D3bot.DebugAI = cvDebugAI:GetBool()
		D3bot.ZombiesCountAddition = cvZombiesMod:GetInt()
		D3bot.FlowFieldInterval = math.Clamp(cvFlowFieldInterval:GetFloat(), 0.3, 5.0)
		D3bot.LinkBlacklistTTL = math.Clamp(cvBlacklistTTL:GetInt(), 5, 300)
		D3bot.StuckSuicideEnabled = cvStuckSuicide:GetBool()
		D3bot.StuckSuicideSec = math.Clamp(cvStuckSuicideSec:GetInt(), 5, 120)
		D3bot.ObjectiveSplitPct = math.Clamp(cvObjectiveSplitPct:GetInt(), 0, 80)
		D3bot.UseUtilityBrain = cvUtilityBrain:GetBool()
		D3bot.UseContextSteering = cvContextSteering:GetBool()
		D3bot.UseBanditDirector = cvBanditDirector:GetBool()
		D3bot.UseRecastNav = cvRecastNav:GetBool()
		D3bot.RecastSyncBarricades = cvRecastBarricades:GetBool()
		D3bot.UseSurvivorBrain = cvSurvivorBrain:GetBool()
		D3bot.SurvivorRealEconomy = cvSurvivorRealEconomy:GetBool()
		D3bot.SurvivorRoles = cvSurvivorRoles:GetBool()
		D3bot.SurvivorTactics = cvSurvivorTactics:GetBool()
		if D3bot.Scheduler then
			D3bot.Scheduler.MaxBudgetMs = math.Clamp(cvSchedulerBudget:GetFloat(), 0.2, 10.0)
		end
		if D3bot.LoadNameFile then
			local overrideName = cvNameFile:GetString()
			local targetName = (overrideName ~= "") and overrideName or D3bot.BotNameFile
			if targetName ~= D3bot.LoadedNameFile then
				D3bot.LoadNameFile(targetName)
			end
		end
	end

	D3bot.SyncConfigFromConVars = syncFromConVars

	cvars.AddChangeCallback("d3bot_enabled", function(_, _, newVal)
		D3bot.ConfigEnabled = tobool(newVal)
		if D3bot.IsEnabled then
			D3bot.IsEnabledCached = D3bot.ConfigEnabled and D3bot.IsEnabled() or false
		else
			D3bot.IsEnabledCached = D3bot.ConfigEnabled
		end
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_survivors_enabled", function(_, _, newVal)
		D3bot.SurvivorsEnabled = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_smartspawn", function(_, _, newVal)
		local enabled = tobool(newVal)
		D3bot.SmartSpawnEnabled = enabled
		if D3bot.ZS and D3bot.ZS.SmartSpawn then
			D3bot.ZS.SmartSpawn.Enabled = enabled
		end
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_debug_ai", function(_, _, newVal)
		D3bot.DebugAI = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_zombies_mod", function(_, _, newVal)
		D3bot.ZombiesCountAddition = tonumber(newVal) or 0
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_scheduler_budget_ms", function(_, _, newVal)
		if D3bot.Scheduler then
			D3bot.Scheduler.MaxBudgetMs = math.Clamp(tonumber(newVal) or 1.5, 0.2, 10.0)
		end
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_flowfield_interval", function(_, _, newVal)
		D3bot.FlowFieldInterval = math.Clamp(tonumber(newVal) or 1.0, 0.3, 5.0)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_blacklist_ttl", function(_, _, newVal)
		D3bot.LinkBlacklistTTL = math.Clamp(tonumber(newVal) or 25, 5, 300)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_stuck_suicide", function(_, _, newVal)
		D3bot.StuckSuicideEnabled = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_stuck_suicide_sec", function(_, _, newVal)
		D3bot.StuckSuicideSec = math.Clamp(tonumber(newVal) or 15, 5, 120)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_objective_split_pct", function(_, _, newVal)
		D3bot.ObjectiveSplitPct = math.Clamp(tonumber(newVal) or 25, 0, 80)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_utility_brain", function(_, _, newVal)
		D3bot.UseUtilityBrain = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_context_steering", function(_, _, newVal)
		D3bot.UseContextSteering = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_bandit_director", function(_, _, newVal)
		D3bot.UseBanditDirector = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_recast_nav", function(_, _, newVal)
		D3bot.UseRecastNav = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_recast_barricades", function(_, _, newVal)
		D3bot.RecastSyncBarricades = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_survivor_brain", function(_, _, newVal)
		D3bot.UseSurvivorBrain = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_survivor_real_economy", function(_, _, newVal)
		D3bot.SurvivorRealEconomy = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_survivor_roles", function(_, _, newVal)
		D3bot.SurvivorRoles = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_survivor_tactics", function(_, _, newVal)
		D3bot.SurvivorTactics = tobool(newVal)
	end, "D3bot_ConfigSync")

	cvars.AddChangeCallback("d3bot_name_file", function(_, _, newVal)
		if D3bot.LoadNameFile then
			local targetName = (newVal and newVal ~= "") and newVal or D3bot.BotNameFile
			if targetName ~= D3bot.LoadedNameFile then
				D3bot.LoadNameFile(targetName)
			end
		end
	end, "D3bot_ConfigSync")

	-- Apply initial ConVar values once sv_utilities.lua has also loaded.
	if hook and hook.Add then
		hook.Add("InitPostEntity", "D3bot_SyncConfigInit", function()
			syncFromConVars()
		end)
	end
end
