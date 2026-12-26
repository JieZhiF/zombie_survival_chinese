-- ============================================================================
-- handle.lua — DEbot Bot Handler Registry & Lifecycle Hooks
-- Fixes:
--   1. handlerLookup[team] cache-wiping bug (use `or {}`) + nil-check ZombieClasses
--   2. Namespaces D3bot.FindHandler & D3bot.GetPlayerHandler (no global leak!)
--   3. Loads handlers via D3bot.LuaSearchRoot for embedded + standalone dual-boot
--   4. Clears D3bot_BabyBot cleanly on baby death
--   5. Guards ZSDowned & IsFrozenFull() in StartCommand
--   6. Delegates SmartSpawn & Flesh Creeper checks to Director/WorldCache/ClassTraits
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers = D3bot.Handlers or {}

-- Load all handler modules using D3bot.LuaSearchRoot (works in standalone AND embedded ZS mode).
-- GMod resolves include() relative to handle.lua's directory, so "handlers/<file>" works in both modes.
local searchRoot = D3bot.LuaSearchRoot or "d3bot/"
local handlerFiles = file.Find(searchRoot .. "sv_zs_bot_handler/handlers/*.lua", "LUA") or {}
if #handlerFiles == 0 then
	handlerFiles = file.Find("gamemodes/" .. searchRoot .. "sv_zs_bot_handler/handlers/*.lua", "LUA") or {}
end
table.sort(handlerFiles)
for i = 1, #handlerFiles do
	include("handlers/" .. handlerFiles[i])
end

local handlerLookup = {}

---Look up the handler for a given (zombieClassIndex, team) pair with caching.
---@param zombieClass number|nil
---@param teamId number
---@return table|nil
function D3bot.FindHandler(zombieClass, teamId)
	if teamId == nil then return nil end
	local cacheKey = zombieClass or -1
	local byTeam = handlerLookup[teamId]
	if byTeam and byTeam[cacheKey] ~= nil then
		return byTeam[cacheKey] or nil
	end

	local gm = GAMEMODE
	local clsTable = (gm and gm.ZombieClasses and zombieClass) and gm.ZombieClasses[zombieClass] or nil
	local clsName = (clsTable and clsTable.Name) or ""

	for _, fallback in ipairs({ false, true }) do
		for _, handler in pairs(D3bot.Handlers) do
			if handler.Fallback == fallback and handler.SelectorFunction and handler.SelectorFunction(clsName, teamId) then
				handlerLookup[teamId] = handlerLookup[teamId] or {}
				handlerLookup[teamId][cacheKey] = handler
				return handler
			end
		end
	end

	handlerLookup[teamId] = handlerLookup[teamId] or {}
	handlerLookup[teamId][cacheKey] = false
	return nil
end

---Clear handler lookup cache (useful after hot-reload or class registry refresh).
function D3bot.ResetHandlerCache()
	handlerLookup = {}
end

---Returns the cached handler for a player's current life.
---Automatically detects mid-life zombie class transforms (e.g. Zombie -> Torso/Legs, Slingshot -> Torso)
---and refreshes hull/height/handler/path immediately.
---@param pl GPlayer
---@return table|nil
function D3bot.GetPlayerHandler(pl)
	if not IsValid(pl) then return nil end
	local zClass = pl.GetZombieClass and pl:GetZombieClass() or nil
	local teamId = pl:Team()

	if pl.D3bot_LastZombieClass ~= zClass or pl.D3bot_LastTeamId ~= teamId then
		local wasInitialized = (pl.D3bot_LastZombieClass ~= nil)
		pl.D3bot_LastZombieClass = zClass
		pl.D3bot_LastTeamId = teamId
		pl.D3bot_HandlerCache = nil
		if wasInitialized and pl.D3bot_Mem then
			if pl.D3bot_RefreshClassMetrics then
				pl:D3bot_RefreshClassMetrics()
			end
			pl.D3bot_Mem.ForceRecomputePath = true
		end
	end

	local cached = pl.D3bot_HandlerCache
	if cached ~= nil then
		return cached or nil
	end
	cached = D3bot.FindHandler(zClass, teamId) or false
	pl.D3bot_HandlerCache = cached
	return cached or nil
end

local function isBotIncapacitated(pl)
	if ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(pl) then
		return true
	end
	if pl.IsFrozenFull and pl:IsFrozenFull() then
		return true
	end
	return false
end

hook.Add("StartCommand", (D3bot.BotHooksId or "D3bot") .. "_StartCommand", function(pl, cmd)
	if not D3bot.IsEnabledCached or not pl.D3bot_Mem then return end

	if isBotIncapacitated(pl) then
		cmd:ClearButtons()
		cmd:ClearMovement()
		return
	end

	local handler = D3bot.GetPlayerHandler(pl)
	if handler and handler.UpdateBotCmdFunction then
		handler.UpdateBotCmdFunction(pl, cmd)
	end
end)

---Choose SmartSpawn objective behavior ("attack_sigil" vs "attack_humans") honoring D3bot.ObjectiveSplitPct.
---@param isBoss boolean
---@param randFn function|nil
---@return string
function D3bot.PickSpawnBehavior(isBoss, randFn)
	if isBoss then return "attack_humans" end
	local wc = D3bot.WorldCache
	local sigils = wc and wc.GetSigils and wc.GetSigils(true) or nil
	if not sigils or #sigils == 0 then
		return "attack_humans"
	end
	local bd = D3bot.BanditDirector
	local splitPct = (bd and bd.GetEffectiveObjectiveSplitPct) and bd.GetEffectiveObjectiveSplitPct(D3bot.ObjectiveSplitPct) or D3bot.ObjectiveSplitPct
	if splitPct == nil then splitPct = 25 end
	splitPct = math.Clamp(tonumber(splitPct) or 25, 0, 80)
	local r = (randFn or math.random)() * 100
	return (r < splitPct) and "attack_sigil" or "attack_humans"
end

local NextSupervisorTick = 0
local NextStorePos = 0

hook.Add("Think", (D3bot.BotHooksId or "D3bot") .. "_supervisor", function()
	if not D3bot.IsEnabledCached then return end

	local now = CurTime()
	local gm = GAMEMODE
	local bots = D3bot.GetBots and D3bot.GetBots() or player.GetBots()

	for i = 1, #bots do
		local bot = bots[i]
		if IsValid(bot) and bot.D3bot_Mem then
			if not D3bot.UseConsoleBots and bot:Team() == TEAM_UNDEAD and bot.OldAlive and not bot:OldAlive() then
				-- Skip respawn logic if the player is downed (waiting for revive in ZSDowned)
				if not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot)) then
					local inSpectatorMode = bot:GetObserverMode() ~= OBS_MODE_NONE
					local respawnDelayPassed = (not bot.D3bot_RespawnDelayUntil) or (bot.D3bot_RespawnDelayUntil <= now)
					local canSpawn = inSpectatorMode
						and gm and gm.GetWaveActive and gm:GetWaveActive()
						and (not bot.StartSpectating or bot.StartSpectating <= now)
						and not (gm.RoundEnded or bot.Revive or bot.NextSpawnTime)
						and respawnDelayPassed

					if canSpawn then
						bot.D3bot_RespawnDelayUntil = nil

						if bot.DeathClass ~= nil then
							bot:SetZombieClass(bot.DeathClass)
							bot.DeathClass = nil
							bot.D3bot_HandlerCache = nil
						end

						local zombieClass = nil
						local isBoss = false
						local zTable = bot.GetZombieClassTable and bot:GetZombieClassTable() or nil
						if zTable then
							zombieClass = zTable.Name
							isBoss = zTable.Boss == true
						end

						local targetBehavior = D3bot.PickSpawnBehavior(isBoss)
						local spawnEntity, spawnPos = D3bot.ZS.SelectSmartSpawn(zombieClass, isBoss, targetBehavior)

						if IsValid(spawnEntity) and spawnPos then
							bot.ForceDynamicSpawn = spawnEntity
							bot.ForceSpawnAngles = Angle(0, math.random(0, 360), 0)
							bot.NestSpawnBehavior = isBoss and nil or targetBehavior
							bot:UnSpectateAndSpawn()
						else
							bot.ForceDynamicSpawn = nil
							bot.ForceSpawnAngles = nil
							bot.NestSpawnBehavior = nil
							if bot.RefreshDynamicSpawnPoint then
								bot:RefreshDynamicSpawnPoint()
							end
							bot:UnSpectateAndSpawn()
						end
					else
						gamemode.Call("PlayerDeathThink", bot)
					end
				end
			end

			-- Legitimate PvE downed self-revive for human bots carrying ZSSelfRevives
			if bot:Team() == TEAM_SURVIVOR and ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot) then
				if D3bot.SurvivorBrain and D3bot.SurvivorBrain.TryBotSelfRevive then
					D3bot.SurvivorBrain.TryBotSelfRevive(bot, now)
				end
			end

			local handler = D3bot.GetPlayerHandler(bot)
			if handler and handler.ThinkFunction then
				handler.ThinkFunction(bot)
			end
		end
	end

	-- Supervisor tick
	if NextSupervisorTick < now then
		NextSupervisorTick = now + 0.05 + math.random() * 0.1
		if D3bot.SupervisorThinkFunction then
			D3bot.SupervisorThinkFunction()
		end
	end

	-- Store position history for all players (stuck detection & tactical classification)
	if NextStorePos < now then
		NextStorePos = now + 0.9 + math.random() * 0.2
		local players = D3bot.WorldCache and D3bot.WorldCache.GetPlayers() or player.GetAll()
		for i = 1, #players do
			local ply = players[i]
			if IsValid(ply) and ply.D3bot_StorePos then
				ply:D3bot_StorePos()
			end
		end
	end
end)

hook.Add("EntityTakeDamage", (D3bot.BotHooksId or "D3bot") .. "TakeDamage", function(ent, dmg)
	if not D3bot.IsEnabledCached then return end

	if IsValid(ent) and ent:IsPlayer() and ent.D3bot_Mem then
		local handler = D3bot.GetPlayerHandler(ent)
		if handler and handler.OnTakeDamageFunction then
			handler.OnTakeDamageFunction(ent, dmg)
		end
	end

	local attacker = dmg:GetAttacker()
	if IsValid(attacker) and attacker ~= ent and attacker:IsPlayer() and attacker.D3bot_Mem then
		local handler = D3bot.GetPlayerHandler(attacker)
		if handler and handler.OnDoDamageFunction then
			handler.OnDoDamageFunction(attacker, ent, dmg)
		end
		attacker.D3bot_LastDamage = CurTime()
	end
end)

hook.Add("PlayerDeath", (D3bot.BotHooksId or "D3bot") .. "PlayerDeath", function(pl, inflictor, attacker)
	if not IsValid(pl) then return end

	if D3bot.IsEnabledCached and pl.D3bot_Mem then
		local handler = D3bot.GetPlayerHandler(pl)
		if handler and handler.OnDeathFunction then
			handler.OnDeathFunction(pl)
		end

		-- Natural-death Flesh Creeper promotion (only when < 2 built nests & FC limit not reached)
		if pl:Team() == TEAM_UNDEAD and not pl.DeathClass and not (pl.D3bot_IsBabyBot and pl:D3bot_IsBabyBot()) then
			local gm = GAMEMODE
			local clsTable = (gm and gm.ZombieClasses) and gm.ZombieClasses[pl:GetZombieClass()] or nil
			local currentClassName = clsTable and clsTable.Name or ""
			local isSuicide = (attacker == pl) or (not IsValid(attacker))

			if currentClassName ~= "Flesh Creeper" and not isSuicide then
				local nestCount = D3bot.ZS.CountAllBuiltNests()
				if nestCount < 2 and D3bot.ZS.CanBecomeFleshCreeper() and math.random() < 0.80 then
					local fcIndex = D3bot.ZS.GetFleshCreeperIndex()
					if fcIndex then
						pl.DeathClass = fcIndex
					end
				end
			end
		end

		-- Record link lethality using unified D3bot.NavGraph
		local mem = pl.D3bot_Mem
		local nodeOrNil = mem and mem.NodeOrNil
		local nextNodeOrNil = mem and mem.NextNodeOrNil
		if nodeOrNil and nextNodeOrNil then
			local nav = D3bot.NavGraph
			local link = nav and nav.GetLink(nodeOrNil, nextNodeOrNil) or nil
			if link then
				D3bot.LinkMetadata_ZombieDeath(link, D3bot.LinkDeathCostRaise)
			end
		end
	end

	-- Clean baby bot death handling
	if pl.D3bot_IsBabyBot and pl:D3bot_IsBabyBot() then
		if IsValid(pl.D3bot_BabyOwner) then
			local owner = pl.D3bot_BabyOwner
			owner.D3bot_BabyCount = math.max(0, (owner.D3bot_BabyCount or 1) - 1)
		end
		pl.D3bot_BabyOwner = nil
		pl.D3bot_BabyBot = nil
		pl.IsBabyBot = nil

		if pl:IsBot() then
			timer.Simple(0.1, function()
				if IsValid(pl) then
					pl:Kick("Baby zombie died")
				end
			end)
		end
	end
end)

local hadBonusByPl = {}

hook.Add("PlayerSpawn", (D3bot.BotHooksId or "D3bot") .. "PlayerSpawn", function(pl)
	if not D3bot.IsEnabledCached or not IsValid(pl) then return end
	if pl.D3bot_Mem then
		pl:D3bot_InitializeOrReset()
	end
	pl.D3bot_HandlerCache = nil
	if D3bot.StartBonus and D3bot.StartBonus > 0 and pl:Team() == TEAM_SURVIVOR then
		local hadBonus = hadBonusByPl[pl]
		hadBonusByPl[pl] = true
		if pl.SetPoints then
			pl:SetPoints(hadBonus and 0 or D3bot.StartBonus)
		end
	end
end)

hook.Add("PreRestartRound", (D3bot.BotHooksId or "D3bot") .. "PreRestartRound", function()
	hadBonusByPl = {}
	handlerLookup = {}
	if player and player.GetBots then
		local bots = player.GetBots()
		for i = 1, #bots do
			if IsValid(bots[i]) then
				bots[i].D3bot_WorthCheckedOut = nil
			end
		end
	end
end)
