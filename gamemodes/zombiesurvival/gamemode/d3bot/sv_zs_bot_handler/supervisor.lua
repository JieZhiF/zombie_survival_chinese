-- ============================================================================
-- supervisor.lua — DEbot Bot Population & Node Trigger Supervisor
-- Fixes:
--   1. PreviouslyDied SteamID64 + UniqueID sync + explicit pl.D3bot_SpawnTeam
--      (removes recursive GAMEMODE:PlayerInitialSpawn(pl) inside hook!)
--   2. Single composite sort comparator (non-boss first, lowest frags first,
--      never kick protected bots with pl.D3bot_Protected)
--   3. Fixed unreachable over-cap kick loop (iterates botsByTeam)
--   4. Resets D3bot.NodeZombiesCountAddition when no human stands on BotMod node
--   5. Supports D3bot.ScenarioOverrideCounts for load-tiered scenario benchmarks
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

local roundStartTime = CurTime()

hook.Add("PreRestartRound", (D3bot.BotHooksId or "D3bot") .. "PreRestartRoundSupervisor", function()
	roundStartTime = CurTime()
	D3bot.NodeZombiesCountAddition = nil
end)

---Compute desired bot counts for undead and survivor teams plus total slot cap.
---@return integer zombiesCount
---@return integer survivorsCount
---@return integer allowedTotal
function D3bot.GetDesiredBotCount()
	local allowedTotal = math.max(1, game.MaxPlayers() - 2)

	-- Scenario benchmark override (supports 0-human automated AI vs AI runs)
	local override = D3bot.ScenarioOverrideCounts
	if type(override) == "table" then
		local allowedBots = math.max(0, allowedTotal - #player.GetHumans())
		local zWant = math.Clamp(math.floor(override.zombies or 0), 0, allowedBots)
		local sWant = math.Clamp(math.floor(override.survivors or 0), 0, math.max(0, allowedBots - zWant))
		return zWant, sWant, allowedTotal
	end

	local gm = GAMEMODE
	local wave = math.max(1, (gm and gm.GetWave and gm:GetWave()) or 1)
	local minutes = (CurTime() - roundStartTime) / 60
	local humanCount = #player.GetHumans()
	local allowedBots = math.max(0, allowedTotal - humanCount)

	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	local mapParams = (liveMesh and liveMesh.Params) or {}

	local zombieFormula = ((mapParams.ZPP or D3bot.ZombiesPerPlayer) + (mapParams.ZPPW or D3bot.ZombiesPerPlayerWave) * wave) * humanCount
		+ (mapParams.ZPM or D3bot.ZombiesPerMinute) * minutes
		+ (mapParams.ZPW or D3bot.ZombiesPerWave) * wave

	local zombiesCount = math.Clamp(
		math.ceil(math.min(zombieFormula, (mapParams.ZPPM or D3bot.ZombiesPerPlayerMax) * humanCount)
			+ (D3bot.ZombiesCountAddition or 0)
			+ (mapParams.BotMod or 0)
			+ (D3bot.NodeZombiesCountAddition or 0)),
		0,
		allowedBots
	)

	local survivorFormula = (mapParams.SPP or D3bot.SurvivorsPerPlayer) * humanCount
	local survivorsCount = math.Clamp(
		math.ceil(survivorFormula + (D3bot.SurvivorCountAddition or 0) + (mapParams.SCA or 0)),
		0,
		math.max(allowedBots - zombiesCount, 0)
	)

	local disableSurvivors = gm and (gm.ZombieEscape or gm.ObjectiveMap)
	return zombiesCount, disableSurvivors and 0 or survivorsCount, allowedTotal
end

local spawnAsTeam = nil

---Set intended team before calling player.CreateNextBot so PlayerInitialSpawn / AutoAssignTeam
---assigns the exact team on frame 0 without triggering a next-frame KillSilent() race.
---@param teamId number|nil
function D3bot.SetNextSpawnTeam(teamId)
	spawnAsTeam = teamId
end

hook.Add("PlayerInitialSpawn", (D3bot.BotHooksId or "D3bot") .. "_InitialSpawn", function(pl)
	if not IsValid(pl) then return end

	if D3bot.UseConsoleBots and D3bot.IsEnabledCached and pl:IsBot() then
		pl:D3bot_InitializeOrReset()
	end

	-- Apply intended spawn team cleanly without recursing into GAMEMODE:PlayerInitialSpawn!
	local desiredTeam = spawnAsTeam or pl.D3bot_SpawnTeam
	if not desiredTeam then return end

	pl.D3bot_SpawnTeam = desiredTeam
	local gm = GAMEMODE
	local sid64 = pl.SteamID64 and pl:SteamID64() or nil
	local uid = pl.UniqueID and pl:UniqueID() or nil

	if gm and gm.PreviouslyDied then
		if desiredTeam == TEAM_UNDEAD then
			local now = CurTime()
			if sid64 then gm.PreviouslyDied[sid64] = now end
			if uid then gm.PreviouslyDied[uid] = now end
		elseif desiredTeam == TEAM_SURVIVOR then
			if sid64 then gm.PreviouslyDied[sid64] = nil end
			if uid then gm.PreviouslyDied[uid] = nil end
		end
	end

	-- Enforce team assignment on next frame so ZS AutoAssignTeam has completed
	timer.Simple(0, function()
		if not IsValid(pl) or not pl.D3bot_SpawnTeam then return end
		local targetTeam = pl.D3bot_SpawnTeam
		pl.D3bot_SpawnTeam = nil
		if pl:Team() ~= targetTeam then
			pl:SetTeam(targetTeam)
			if targetTeam == TEAM_SURVIVOR then
				pl:Spawn()
			elseif targetTeam == TEAM_UNDEAD then
				if pl.KillSilent then
					pl:KillSilent()
				end
			end
		end
	end)
end)

---Composite comparator for kick/rebalance order:
---Non-boss before boss; within same boss tier, lowest frags first.
local function botKickSort(a, b)
	local aCls = a.GetZombieClassTable and a:GetZombieClassTable()
	local bCls = b.GetZombieClassTable and b:GetZombieClassTable()
	local aBoss = (aCls and aCls.Boss) and 1 or 0
	local bBoss = (bCls and bCls.Boss) and 1 or 0
	if aBoss ~= bBoss then
		return aBoss < bBoss
	end
	return (a:Frags() or 0) < (b:Frags() or 0)
end

---Pop the first kickable (non-protected, non-baby) bot from a sorted list.
local function popKickableBot(list)
	if not list then return nil end
	for i = 1, #list do
		local bot = list[i]
		if IsValid(bot) and not bot.D3bot_Protected and not (bot.D3bot_IsBabyBot and bot:D3bot_IsBabyBot()) then
			table.remove(list, i)
			return bot
		end
	end
	return nil
end

function D3bot.MaintainBotRoles()
	local hasOverride = type(D3bot.ScenarioOverrideCounts) == "table"
	if not hasOverride and #player.GetHumans() == 0 then return end

	-- When ScenarioBench is active, sv_scenario_bench.lua exclusively owns bot spawning,
	-- team balancing, and respawning. Never kill/convert/kick scenario bots here (prevents
	-- the 1s kill->respawn tug-of-war when a real human player is also connected).
	if hasOverride then
		local bots = player.GetBots()
		for i = 1, #bots do
			local bot = bots[i]
			if IsValid(bot) and bot.GetBarricadeGhosting and bot:GetBarricadeGhosting()
				and bot:Team() == TEAM_UNDEAD and bot:Alive() then
				bot:SetBarricadeGhosting(false)
			end
		end
		return
	end

	local desiredCountByTeam = {}
	local allowedTotal
	desiredCountByTeam[TEAM_UNDEAD], desiredCountByTeam[TEAM_SURVIVOR], allowedTotal = D3bot.GetDesiredBotCount()

	local bots = player.GetBots()
	local botsByTeam = {}
	for i = 1, #bots do
		local bot = bots[i]
		if IsValid(bot) then
			local teamId = bot:Team()
			botsByTeam[teamId] = botsByTeam[teamId] or {}
			botsByTeam[teamId][#botsByTeam[teamId] + 1] = bot

			-- Fix undead bots stuck in barricade ghosting mode (issue #99)
			if bot.GetBarricadeGhosting and bot:GetBarricadeGhosting() and teamId == TEAM_UNDEAD and bot:Alive() then
				bot:SetBarricadeGhosting(false)
			end
		end
	end

	local players = player.GetAll()
	local playersByTeam = {}
	for i = 1, #players do
		local pl = players[i]
		if IsValid(pl) then
			local teamId = pl:Team()
			playersByTeam[teamId] = playersByTeam[teamId] or {}
			playersByTeam[teamId][#playersByTeam[teamId] + 1] = pl
		end
	end

	-- Single composite sort per team (non-boss first, lowest frags first)
	for _, list in pairs(botsByTeam) do
		table.sort(list, botKickSort)
	end

	-- Unless scenario override is active, stop managing survivor bots after wave 0 (except ZE/Obj)
	local gm = GAMEMODE
	if not hasOverride and gm and gm.GetWave and gm:GetWave() > 0 and not gm.ZombieEscape and not gm.ObjectiveMap then
		desiredCountByTeam[TEAM_SURVIVOR] = nil
	end

	if not D3bot.SurvivorsEnabled then
		desiredCountByTeam[TEAM_SURVIVOR] = 0
	end

	-- Convert excess survivor bots to undead when undead needs more bots
	if desiredCountByTeam[TEAM_SURVIVOR] and desiredCountByTeam[TEAM_UNDEAD] then
		local survTotal = #(playersByTeam[TEAM_SURVIVOR] or {})
		local zombTotal = #(playersByTeam[TEAM_UNDEAD] or {})
		if survTotal > desiredCountByTeam[TEAM_SURVIVOR] and zombTotal < desiredCountByTeam[TEAM_UNDEAD] and botsByTeam[TEAM_SURVIVOR] then
			local bot = popKickableBot(botsByTeam[TEAM_SURVIVOR])
			if bot then
				bot:StripWeapons()
				bot:Kill()
				return
			end
		end
	end

	-- Spawn bots for under-populated managed teams
	if player.GetCount() < allowedTotal then
		for teamId, desiredCount in pairs(desiredCountByTeam) do
			if #(playersByTeam[teamId] or {}) < desiredCount then
				spawnAsTeam = teamId
				if D3bot.UseConsoleBots then
					RunConsoleCommand("bot")
				else
					local bot = player.CreateNextBot(D3bot.GetUsername())
					if IsValid(bot) then
						bot.D3bot_SpawnTeam = teamId
						bot:D3bot_InitializeOrReset()
					end
				end
				spawnAsTeam = nil
				return
			end
		end
	end

	-- Kick excess bots from managed teams
	for teamId, desiredCount in pairs(desiredCountByTeam) do
		if #(playersByTeam[teamId] or {}) > desiredCount and botsByTeam[teamId] then
			local bot = popKickableBot(botsByTeam[teamId])
			if bot then
				bot:StripWeapons()
				bot:Kick(D3bot.BotKickReason)
				return
			end
		end
	end

	-- Kick bots from non-managed teams when server exceeds allowedTotal (fixed loop over botsByTeam!)
	if player.GetCount() > allowedTotal then
		for teamId, teamBots in pairs(botsByTeam) do
			if not desiredCountByTeam[teamId] and #teamBots > 0 then
				local bot = popKickableBot(teamBots)
				if bot then
					bot:StripWeapons()
					bot:Kick(D3bot.BotKickReason)
					return
				end
			end
		end
	end
end

local NextNodeDamage = 0
local NextMaintainBotRoles = 0

function D3bot.SupervisorThinkFunction()
	local now = CurTime()
	if NextMaintainBotRoles < now then
		NextMaintainBotRoles = now + (D3bot.BotUpdateDelay or 1)
		D3bot.MaintainBotRoles()
	end
	if NextNodeDamage < now then
		NextNodeDamage = now + (D3bot.NodeDamageInterval or 1)
		D3bot.DoNodeTrigger()
	end
end

function D3bot.DoNodeTrigger()
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if not liveMesh then return end

	local wc = D3bot.WorldCache
	local players = wc and wc.GetPlayers() or player.GetAll()
	local living = D3bot.RemoveObsDeadTgts and D3bot.RemoveObsDeadTgts(players) or players

	local targets = {}
	for i = 1, #living do
		local pl = living[i]
		if IsValid(pl) and pl:Team() ~= TEAM_UNDEAD then
			targets[#targets + 1] = pl
		end
	end

	local deployables = wc and wc.GetDeployables() or (D3bot.GetEntsOfClss and D3bot.GetEntsOfClss(D3bot.NodeDamageEnts) or {})
	for i = 1, #deployables do
		local ent = deployables[i]
		if IsValid(ent) then
			targets[#targets + 1] = ent
		end
	end

	local foundBotMod = nil
	local dmgInterval = D3bot.NodeDamageInterval or 1

	for i = 1, #targets do
		local ent = targets[i]
		local nodeOrNil = liveMesh:GetNearestNodeOrNil(ent:GetPos())
		if nodeOrNil and nodeOrNil.Params then
			local dps = nodeOrNil.Params.DMGPerSecond
			if not D3bot.DisableNodeDamage and type(dps) == "number" and dps > 0 then
				ent:TakeDamage(dps * dmgInterval, game.GetWorld(), game.GetWorld())
			end
			if ent:IsPlayer() and not ent.D3bot_Mem and nodeOrNil.Params.BotMod then
				foundBotMod = nodeOrNil.Params.BotMod
			end
		end
	end

	-- Reset NodeZombiesCountAddition when no human stands on a BotMod node
	D3bot.NodeZombiesCountAddition = foundBotMod
end
