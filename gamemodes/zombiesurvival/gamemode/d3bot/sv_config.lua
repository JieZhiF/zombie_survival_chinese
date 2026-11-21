-- ============================================================================
-- sv_config.lua — DEbot v2 Server Configuration & ConVar Runtime Sync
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

D3bot.ZombiesPerPlayer = 0.3					-- Number of bot zombies per player.
D3bot.ZombiesPerPlayerMax = 2.0					-- Limits amount of zombies to this zombie/player ratio. (Not including ZombiesCountAddition)
D3bot.ZombiesPerPlayerWave = 0.20				-- Number of additional bot zombies every wave for every player on the server.
D3bot.ZombiesPerMinute = 0						-- Number of additional bot zombies every minute.
D3bot.ZombiesPerWave = 0.4						-- Number of additional bot zombies every wave.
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

--------------------------------------------------------------------------------
-- ConVar-backed runtime config synchronization
--------------------------------------------------------------------------------
if CreateConVar and cvars and cvars.AddChangeCallback then
	local cvarFlags = bit.bor(FCVAR_ARCHIVE, FCVAR_NOTIFY)

	local cvEnabled = CreateConVar("d3bot_enabled", "1", cvarFlags, "启用或停用 DEbot v2 机器人 AI 运行时主循环与人口调度")
	local cvSurvivors = CreateConVar("d3bot_survivors_enabled", D3bot.SurvivorsEnabled and "1" or "0", cvarFlags, "允许生成并接管幸存者（人类阵营）机器人")
	local cvSmartSpawn = CreateConVar("d3bot_smartspawn", D3bot.SmartSpawnEnabled and "1" or "0", cvarFlags, "启用基于 FlowField 距离场的僵尸智能选点重生")
	local cvDebugAI = CreateConVar("d3bot_debug_ai", D3bot.DebugAI and "1" or "0", FCVAR_ARCHIVE, "在服务端控制台输出 DEbot v2 详细 AI 诊断日志")
	local cvZombiesMod = CreateConVar("d3bot_zombies_mod", tostring(D3bot.ZombiesCountAddition or 0), cvarFlags, "在基础僵尸数量公式上额外增减的僵尸机器人数量修正")
	local cvSchedulerBudget = CreateConVar("d3bot_scheduler_budget_ms", "1.5", FCVAR_ARCHIVE, "D3bot.Scheduler 时间片协程每帧最大 CPU 预算（毫秒）")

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
		if D3bot.Scheduler then
			D3bot.Scheduler.MaxBudgetMs = math.Clamp(cvSchedulerBudget:GetFloat(), 0.2, 10.0)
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

	-- Apply initial ConVar values once sv_utilities.lua has also loaded.
	if hook and hook.Add then
		hook.Add("InitPostEntity", "D3bot_SyncConfigInit", function()
			syncFromConVars()
		end)
	end
end
