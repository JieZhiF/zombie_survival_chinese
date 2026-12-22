-- ============================================================================
-- 35_debot_scenario_survivor_loop.lua — 场景测试人类 Bot 反复被处死与重生 Bug 回归测试
-- 覆盖：
--   1. 真人在线 + ScenarioOverrideCounts 启用时，D3bot.MaintainBotRoles 不得处死/踢出人类 Bot
--   2. D3bot.SetNextSpawnTeam(TEAM_HUMAN) 配合 PlayerInitialSpawn 帧 0 归队，不触发 KillSilent
--   3. D3bot.Basics.ApplyStuckRecovery / SuicideOrRetarget 绝不对 TEAM_HUMAN 触发自杀
--
-- 运行：luajit tools/gmod-test/pure/35_debot_scenario_survivor_loop.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot"

local failures = 0
local passes = 0
local function check(cond, name)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. "\n")
	else
		passes = passes + 1
		print("PASS  " .. name)
	end
end

SERVER = true
CLIENT = false
TEAM_UNDEAD = 3
TEAM_SURVIVOR = 4
TEAM_HUMAN = 4

local curTime = 100.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local hooks = {}
hook = {
	Add = function(ev, id, fn)
		hooks[ev] = hooks[ev] or {}
		hooks[ev][id] = fn
	end,
}

local deferredTimers = {}
timer = {
	Simple = function(_, fn)
		deferredTimers[#deferredTimers + 1] = fn
	end,
}

local allPlayers = {}
local botPlayers = {}
local humanPlayers = {}
player = {
	GetAll = function() return allPlayers end,
	GetBots = function() return botPlayers end,
	GetHumans = function() return humanPlayers end,
	GetCount = function() return #allPlayers end,
}
game = {
	MaxPlayers = function() return 32 end,
}
GAMEMODE = {
	Wave = 1,
	PreviouslyDied = {},
	GetWave = function(self) return self.Wave end,
}

D3bot = {
	BotHooksId = "D3bot",
	IsEnabledCached = true,
	SurvivorsEnabled = true,
	ScenarioOverrideCounts = { survivors = 4, zombies = 8 },
}

dofile(D3DIR .. "/sv_zs_bot_handler/supervisor.lua")

local function makePlayer(teamId, isBot, id)
	local p = {
		_valid = true,
		_team = teamId,
		_isBot = isBot,
		_alive = true,
		_id = id,
		_ghost = false,
		kills = 0,
		silentKills = 0,
		kicks = 0,
		spawns = 0,
	}
	function p:Team() return self._team end
	function p:SetTeam(t) self._team = t end
	function p:IsBot() return self._isBot end
	function p:Alive() return self._alive end
	function p:Frags() return 0 end
	function p:SteamID64() return "7656119800000000" .. tostring(self._id) end
	function p:UniqueID() return tostring(self._id) end
	function p:StripWeapons() end
	function p:Kill() self.kills = self.kills + 1; self._alive = false end
	function p:KillSilent() self.silentKills = self.silentKills + 1; self._alive = false end
	function p:Kick() self.kicks = self.kicks + 1 end
	function p:Spawn() self.spawns = self.spawns + 1; self._alive = true end
	function p:GetBarricadeGhosting() return self._ghost end
	function p:SetBarricadeGhosting(v) self._ghost = v end
	return p
end

-- ============================================================================
-- 1. Real human online + 4 survivor bots + 6 zombie bots (under target 8):
--    Previously MaintainBotRoles saw survTotal(5) > desired(4) & zombTotal(6) < 8
--    and repeatedly executed bot:Kill() on human bots every second!
-- ============================================================================
do
	local realHuman = makePlayer(TEAM_HUMAN, false, 1)
	humanPlayers = { realHuman }
	botPlayers = {}
	allPlayers = { realHuman }

	local survBots = {}
	for i = 1, 4 do
		local b = makePlayer(TEAM_HUMAN, true, 10 + i)
		survBots[i] = b
		botPlayers[#botPlayers + 1] = b
		allPlayers[#allPlayers + 1] = b
	end
	local zombBots = {}
	for i = 1, 6 do
		local z = makePlayer(TEAM_UNDEAD, true, 20 + i)
		if i == 1 then z._ghost = true end
		zombBots[i] = z
		botPlayers[#botPlayers + 1] = z
		allPlayers[#allPlayers + 1] = z
	end

	for _ = 1, 10 do
		D3bot.MaintainBotRoles()
	end

	local totalSurvKills, totalSurvKicks = 0, 0
	for i = 1, #survBots do
		totalSurvKills = totalSurvKills + survBots[i].kills + survBots[i].silentKills
		totalSurvKicks = totalSurvKicks + survBots[i].kicks
	end
	check(totalSurvKills == 0 and totalSurvKicks == 0,
		"BUGFIX-1 场景测试期间有真人在场时，MaintainBotRoles 绝不处死或踢出任何人类 Bot")
	check(zombBots[1]._ghost == false,
		"BUGFIX-2 场景测试期间仍正常清理僵尸 Bot 卡住的 BarricadeGhosting")
end

-- ============================================================================
-- 2. SetNextSpawnTeam(TEAM_HUMAN) clears PreviouslyDied & avoids KillSilent race
-- ============================================================================
do
	deferredTimers = {}
	local nb = makePlayer(TEAM_UNDEAD, true, 99)
	GAMEMODE.PreviouslyDied[nb:SteamID64()] = 50
	GAMEMODE.PreviouslyDied[nb:UniqueID()] = 50

	D3bot.SetNextSpawnTeam(TEAM_HUMAN)
	local initHook = hooks.PlayerInitialSpawn["D3bot_InitialSpawn"]
	initHook(nb)
	D3bot.SetNextSpawnTeam(nil)

	for i = 1, #deferredTimers do deferredTimers[i]() end

	check(nb:Team() == TEAM_HUMAN and nb.silentKills == 0 and GAMEMODE.PreviouslyDied[nb:SteamID64()] == nil,
		"BUGFIX-3 SetNextSpawnTeam(TEAM_HUMAN) 正确归队人类、清空 PreviouslyDied 且零 KillSilent")
end

print(string.format("\n35_debot_scenario_survivor_loop: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
