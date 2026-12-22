-- ============================================================================
-- sv_zs_director.lua — DEbot Tactical Director Blackboard
-- Coordinates:
--   1. O(1) FlowField-backed SmartSpawn selection (eliminates O(S*H) A* storm)
--   2. Flesh Creeper leader/follower election & shared build state
--   3. Nest repair & relocation interrupt detection
--   4. Staggered barricade ambush scheduling (wave countdown <= 10s,
--      time-sliced hiding-spot search via D3bot.Scheduler, zero ents.GetAll)
--   5. Downed-human awareness via ZSDowned
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.Director = D3bot.Director or {}
local DIR = D3bot.Director

DIR.AmbushCountdown = 10          -- Seconds before wave end to trigger barricade ambush
DIR.AmbushStaggerWindow = 4.0     -- Spread ambush triggers across bots over this many seconds
DIR.AmbushBarricadeAvoidDist = 300
DIR.NestRepairThreshold = 0.85    -- Repair built nest if HP < 85% max
DIR.NestRelocateMaxDist = 2400    -- Built nest farther than this from humans is relocation candidate

-- Blackboard state (reset on round restart)
DIR._CreeperLeader = nil
DIR._CreeperLeaderState = nil
DIR._AmbushSlots = {}             -- [entIndex] = { readyAt, spot, searching, wave }
DIR._AmbushWave = -1

local function getWorldCache()
	return D3bot.WorldCache
end

local function getFlowField()
	return D3bot.FlowField
end

local function getNavGraph()
	return D3bot.NavGraph
end

--------------------------------------------------------------------------------
-- 1. Downed Human Awareness (ZSDowned integration)
--------------------------------------------------------------------------------

---Returns true if the player is currently downed (PvE ZSDowned module).
---@param pl GPlayer
---@return boolean
function DIR.IsDowned(pl)
	if not IsValid(pl) then return false end
	if ZSDowned and ZSDowned.IsDowned then
		return ZSDowned.IsDowned(pl) == true
	end
	return false
end

---Get anchor position of a downed human (falls back to pl:GetPos()).
---@param pl GPlayer
---@return GVector|nil
function DIR.GetDownedPos(pl)
	if not IsValid(pl) then return nil end
	if ZSDowned and ZSDowned.GetDownedPos then
		local pos = ZSDowned.GetDownedPos(pl)
		if pos then return pos end
	end
	return pl:GetPos()
end

---Returns true if the player is currently reviving a downed teammate.
---Server-side ZSDowned stores the target on `pl.ZSRescuing` (GetRescuing is client-only).
---@param pl GPlayer
---@return boolean
function DIR.IsRescuing(pl)
	if not IsValid(pl) then return false end
	if pl.ZSRescuing ~= nil and IsValid(pl.ZSRescuing) then
		return true
	end
	if ZSDowned and ZSDowned.GetRescuing then
		local target = ZSDowned.GetRescuing(pl)
		if IsValid(target) then
			return true
		end
	end
	return false
end

---Get all currently downed human players.
---@return table
function DIR.GetDownedHumans()
	local downed = {}
	if not ZSDowned or not ZSDowned.IsDowned then return downed end
	local teamId = TEAM_HUMAN or TEAM_SURVIVOR
	local list = teamId and team.GetPlayers(teamId) or player.GetAll()
	for i = 1, #list do
		local pl = list[i]
		if IsValid(pl) and ZSDowned.IsDowned(pl) then
			downed[#downed + 1] = pl
		end
	end
	return downed
end

--------------------------------------------------------------------------------
-- 2. Nest Ownership Helper (fixes OwnerUID SteamID64 vs UniqueID mismatch)
--------------------------------------------------------------------------------

---Returns true if the creeper nest is owned by bot.
---@param nest GEntity
---@param bot GPlayer
---@return boolean
function DIR.IsNestOwnedBy(nest, bot)
	if not IsValid(nest) or not IsValid(bot) then return false end
	if nest.GetNestOwner then
		local owner = nest:GetNestOwner()
		if IsValid(owner) and owner == bot then
			return true
		end
	end
	local ownerUid = nest.OwnerUID
	if ownerUid ~= nil then
		local sid64 = bot.SteamID64 and bot:SteamID64() or nil
		if sid64 and ownerUid == sid64 then
			return true
		end
		local uid = bot.UniqueID and bot:UniqueID() or nil
		if uid and ownerUid == uid then
			return true
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- 3. O(1) FlowField-Backed SmartSpawn Selection
--------------------------------------------------------------------------------

local function hasSpawnHeadroom(pos, spawnEnt)
	local tr = util.TraceHull({
		start = pos + Vector(0, 0, 1),
		endpos = pos + Vector(0, 0, 72),
		mins = Vector(-16, -16, 0),
		maxs = Vector(16, 16, 0),
		filter = spawnEnt,
		mask = MASK_PLAYERSOLID,
	})
	return not tr.Hit
end

local function euclideanMinDist(pos, targets)
	local best = math.huge
	for i = 1, #targets do
		local t = targets[i]
		if IsValid(t) then
			local d = pos:Distance(t:GetPos())
			if d < best then
				best = d
			end
		end
	end
	return best
end

---Compute spawn distance to target using O(1) FlowField lookup with Euclidean fallback.
---@param pos GVector
---@param targetType string "humans" | "sigil"
---@param fallbackTargets table
---@return number
function DIR.EstimateSpawnDist(pos, targetType, fallbackTargets)
	local ff = getFlowField()
	if ff then
		local dist
		if targetType == "sigil" and ff.GetDistToSigil then
			dist = ff.GetDistToSigil(pos)
		elseif ff.GetDistToHuman then
			dist = ff.GetDistToHuman(pos)
		end
		if dist and dist < math.huge then
			return dist
		end
	end

	local euclid = euclideanMinDist(pos, fallbackTargets)
	if euclid < math.huge then
		return euclid * 1.15
	end
	return math.huge
end

---Select optimal spawn point for a zombie bot in O(S log S) with ZERO synchronous A*.
---@param zombieClass string|number|nil
---@param isBoss boolean|nil
---@param targetBehavior string|nil "attack_humans" | "attack_sigil"
---@return GEntity|nil spawnEntity
---@return GVector|nil spawnPos
---@return string|nil spawnType
---@return number|nil pathDist
function DIR.SelectSmartSpawn(zombieClass, isBoss, targetBehavior)
	if D3bot.SmartSpawnEnabled == false then
		return nil, nil, nil, nil
	end
	if D3bot.ZS and D3bot.ZS.SmartSpawn and D3bot.ZS.SmartSpawn.Enabled == false then
		return nil, nil, nil, nil
	end

	local wc = getWorldCache()
	if not wc then return nil, nil, nil, nil end

	local bossMode = isBoss == true
	if not bossMode and zombieClass and D3bot.ClassTraits then
		bossMode = D3bot.ClassTraits.IsBoss(zombieClass)
	end

	-- Bosses: pick randomly from dedicated boss spawns, falling back to regular spawns + gas.
	if bossMode then
		local bossSpawns = wc.GetBossSpawns()
		if #bossSpawns > 0 then
			local ent = bossSpawns[math.random(#bossSpawns)]
			if IsValid(ent) then
				return ent, ent:GetPos(), "boss_spawn", nil
			end
		end

		local fallbackPool = {}
		local zSpawns = wc.GetZombieSpawns()
		for i = 1, #zSpawns do
			local ent = zSpawns[i]
			if IsValid(ent) then
				fallbackPool[#fallbackPool + 1] = { entity = ent, pos = ent:GetPos(), type = "spawn_point" }
			end
		end
		local gasSpawns = wc.GetGasSpawners()
		for i = 1, #gasSpawns do
			local ent = gasSpawns[i]
			if IsValid(ent) then
				fallbackPool[#fallbackPool + 1] = { entity = ent, pos = ent:GetPos(), type = "gas" }
			end
		end
		if #fallbackPool > 0 then
			local chosen = fallbackPool[math.random(#fallbackPool)]
			return chosen.entity, chosen.pos, chosen.type, nil
		end
		return nil, nil, nil, nil
	end

	-- Regular zombies: choose target type (humans vs sigils)
	local humans = wc.GetHumans()
	local sigils = wc.GetSigils(true)
	local targetType = "humans"
	local fallbackTargets = humans

	if targetBehavior == "attack_sigil" and #sigils > 0 then
		targetType = "sigil"
		fallbackTargets = sigils
	elseif #humans == 0 and #sigils > 0 then
		targetType = "sigil"
		fallbackTargets = sigils
	elseif #humans == 0 and #sigils == 0 then
		return nil, nil, nil, nil
	end

	-- Collect all spawn candidates from WorldCache (ZERO ents.FindByClass here)
	local candidates = {}

	local nests = wc.GetNests(true)
	for i = 1, #nests do
		local ent = nests[i]
		if IsValid(ent) then
			local pos = ent:GetPos()
			candidates[#candidates + 1] = {
				entity = ent,
				pos = pos,
				type = "nest",
				dist = DIR.EstimateSpawnDist(pos, targetType, fallbackTargets),
			}
		end
	end

	local zSpawns = wc.GetZombieSpawns()
	for i = 1, #zSpawns do
		local ent = zSpawns[i]
		if IsValid(ent) then
			local pos = ent:GetPos()
			candidates[#candidates + 1] = {
				entity = ent,
				pos = pos,
				type = "spawn_point",
				dist = DIR.EstimateSpawnDist(pos, targetType, fallbackTargets),
			}
		end
	end

	local gasSpawns = wc.GetGasSpawners()
	for i = 1, #gasSpawns do
		local ent = gasSpawns[i]
		if IsValid(ent) then
			local pos = ent:GetPos()
			candidates[#candidates + 1] = {
				entity = ent,
				pos = pos,
				type = "gas",
				dist = DIR.EstimateSpawnDist(pos, targetType, fallbackTargets),
			}
		end
	end

	if #candidates == 0 then
		return nil, nil, nil, nil
	end

	table.sort(candidates, function(a, b)
		return a.dist < b.dist
	end)

	-- Collect up to Top-3 headroom-clear candidates within reasonable distance of the closest spawn
	-- and weighted-random pick among them so zombie waves naturally flank from multiple angles!
	local maxChecks = math.min(#candidates, 8)
	local validTop = {}
	local bestValidDist = nil
	for i = 1, maxChecks do
		local cand = candidates[i]
		if cand.dist < math.huge and hasSpawnHeadroom(cand.pos, cand.entity) then
			if not bestValidDist then
				bestValidDist = cand.dist
				validTop[1] = cand
			elseif cand.dist <= bestValidDist * 1.45 + 350 then
				validTop[#validTop + 1] = cand
				if #validTop >= 3 then break end
			end
		end
	end

	if #validTop == 1 then
		local c = validTop[1]
		return c.entity, c.pos, c.type, c.dist
	elseif #validTop > 1 then
		local totalW = 0
		local weights = {}
		for i = 1, #validTop do
			local w = 1 / (1 + math.max(0, validTop[i].dist) / 450)
			weights[i] = w
			totalW = totalW + w
		end
		local roll = math.random() * totalW
		local acc = 0
		for i = 1, #validTop do
			acc = acc + weights[i]
			if roll <= acc then
				local c = validTop[i]
				return c.entity, c.pos, c.type, c.dist
			end
		end
		local c = validTop[1]
		return c.entity, c.pos, c.type, c.dist
	end

	-- Final fallback: return closest candidate even if tight
	local best = candidates[1]
	return best.entity, best.pos, best.type, best.dist
end

--------------------------------------------------------------------------------
-- 4. Flesh Creeper Leader/Follower Coordination & Nest Interrupts
--------------------------------------------------------------------------------

---Get all alive Flesh Creeper bots.
---@return table
function DIR.GetFleshCreeperBots()
	local result = {}
	local bots = D3bot.GetBots and D3bot.GetBots() or player.GetBots()
	for i = 1, #bots do
		local bot = bots[i]
		if IsValid(bot) and bot:Alive() and bot:Team() == TEAM_UNDEAD then
			local isFC = false
			if D3bot.ClassTraits then
				isFC = D3bot.ClassTraits.HasTrait(bot, "flesh_creeper")
			elseif bot.GetZombieClassTable then
				local ct = bot:GetZombieClassTable()
				isFC = ct and ct.Name == "Flesh Creeper"
			end
			if isFC then
				result[#result + 1] = bot
			end
		end
	end
	return result
end

---Get or elect the lead Flesh Creeper bot.
---@return GPlayer|nil
function DIR.GetCreeperLeader()
	local leader = DIR._CreeperLeader
	if IsValid(leader) and leader:Alive() and leader:Team() == TEAM_UNDEAD then
		local stillFC = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait(leader, "flesh_creeper")
			or (leader.GetZombieClassTable and leader:GetZombieClassTable() and leader:GetZombieClassTable().Name == "Flesh Creeper")
		if stillFC then
			return leader
		end
	end

	local creepers = DIR.GetFleshCreeperBots()
	if #creepers == 0 then
		DIR._CreeperLeader = nil
		DIR._CreeperLeaderState = nil
		return nil
	end

	-- Prefer creeper with lowest EntIndex for deterministic leader election
	table.sort(creepers, function(a, b)
		return a:EntIndex() < b:EntIndex()
	end)
	DIR._CreeperLeader = creepers[1]
	return DIR._CreeperLeader
end

---@param bot GPlayer
---@return boolean
function DIR.IsCreeperLeader(bot)
	if not IsValid(bot) then return false end
	return DIR.GetCreeperLeader() == bot
end

---Update shared leader state on the blackboard (build position, active nest, mode).
---@param state table|nil
function DIR.SetCreeperLeaderState(state)
	DIR._CreeperLeaderState = state
end

---Read shared leader state from the blackboard.
---@return table|nil
function DIR.GetCreeperLeaderState()
	return DIR._CreeperLeaderState
end

---Find the closest damaged built nest needing repair.
---@param fromPos GVector
---@return GEntity|nil
function DIR.GetNestNeedingRepair(fromPos)
	local wc = getWorldCache()
	if not wc then return nil end
	local nests = wc.GetNests(true)
	local bestNest = nil
	local bestDistSqr = math.huge

	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) and nest.GetNestHealth and nest.GetNestMaxHealth then
			local maxHp = nest:GetNestMaxHealth() or 100
			if maxHp > 0 and nest:GetNestHealth() < maxHp * DIR.NestRepairThreshold then
				local d2 = fromPos and fromPos:DistToSqr(nest:GetPos()) or 0
				if d2 < bestDistSqr then
					bestDistSqr = d2
					bestNest = nest
				end
			end
		end
	end
	return bestNest
end

---Find a built nest that should be relocated (too far from humans or near a corrupted sigil).
---@return GEntity|nil nest
---@return string|nil reason ("corrupted_sigil" | "too_far")
function DIR.GetNestRelocationCandidate()
	local wc = getWorldCache()
	if not wc then return nil, nil end
	local nests = wc.GetNests(true)
	if #nests == 0 then return nil, nil end

	-- Priority 1: Built nest near a corrupted (green) sigil when humans moved away
	local allSigils = wc.GetSigils(false)
	for i = 1, #allSigils do
		local sigil = allSigils[i]
		if IsValid(sigil) and sigil.GetSigilCorrupted and sigil:GetSigilCorrupted() then
			local sigilPos = sigil:GetPos()
			for j = 1, #nests do
				local nest = nests[j]
				if IsValid(nest) and nest:GetPos():DistToSqr(sigilPos) < (1500 * 1500) then
					return nest, "corrupted_sigil"
				end
			end
		end
	end

	-- Priority 2: Built nest far from all humans (FlowField distance or Euclidean fallback)
	local humans = wc.GetHumans()
	if #humans == 0 then return nil, nil end

	local worstNest = nil
	local worstDist = DIR.NestRelocateMaxDist
	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) then
			local dist = DIR.EstimateSpawnDist(nest:GetPos(), "humans", humans)
			if dist > worstDist then
				worstDist = dist
				worstNest = nest
			end
		end
	end

	if worstNest then
		return worstNest, "too_far"
	end
	return nil, nil
end

--------------------------------------------------------------------------------
-- 5. Staggered Barricade Ambush Scheduling (Wave Countdown <= 10s)
--------------------------------------------------------------------------------

---Seconds remaining in the current wave (math.huge if inactive or infinite).
---@return number
function DIR.GetWaveTimeRemaining()
	local gm = GAMEMODE
	if not gm or not gm.GetWaveActive or not gm:GetWaveActive() then
		return math.huge
	end
	if not gm.GetWaveEnd then return math.huge end
	local waveEnd = gm:GetWaveEnd()
	if not waveEnd or waveEnd <= 0 then return math.huge end
	return waveEnd - CurTime()
end

---Returns true if the wave is in the ambush countdown window AND this bot's staggered slot has opened.
---@param bot GPlayer
---@return boolean
function DIR.ShouldStartAmbush(bot)
	if not IsValid(bot) then return false end
	local gm = GAMEMODE
	if not gm or gm.ZombieEscape or gm.ObjectiveMap then return false end

	-- 仅在地图上确实存在活跃路障/防线时启用防线伏击，避免空旷图僵尸无故蹲地
	local wc = getWorldCache()
	local barricades = wc and wc.GetBarricades and wc.GetBarricades()
	if not barricades or #barricades == 0 then
		return false
	end

	local timeLeft = DIR.GetWaveTimeRemaining()
	if timeLeft <= 0 or timeLeft > DIR.AmbushCountdown then
		return false
	end

	local wave = gm.GetWave and gm:GetWave() or 0
	if DIR._AmbushWave ~= wave then
		DIR._AmbushWave = wave
		DIR._AmbushSlots = {}
	end

	local idx = bot:EntIndex()
	local slot = DIR._AmbushSlots[idx]
	if not slot then
		-- Deterministically stagger across bots over AmbushStaggerWindow seconds so bots don't spike the same tick
		local offset = ((idx * 0.37) % DIR.AmbushStaggerWindow)
		slot = {
			readyAt = CurTime() + offset,
			spot = nil,
			searching = false,
			wave = wave,
		}
		DIR._AmbushSlots[idx] = slot
	end

	return CurTime() >= slot.readyAt
end

---Retrieve a found ambush hiding spot for this bot, if ready.
---@param bot GPlayer
---@return GVector|nil spot
function DIR.GetAmbushSpot(bot)
	if not IsValid(bot) then return nil end
	local slot = DIR._AmbushSlots[bot:EntIndex()]
	return slot and slot.spot or nil
end

---Clear ambush tracking state for a bot.
---@param bot GPlayer
function DIR.ClearAmbush(bot)
	if not IsValid(bot) then return end
	local idx = bot:EntIndex()
	DIR._AmbushSlots[idx] = nil
	if D3bot.Scheduler then
		D3bot.Scheduler.Cancel("ambush_" .. tostring(idx))
	end
end

---Schedule a time-sliced hiding-spot search via D3bot.Scheduler (zero ents.GetAll()).
---@param bot GPlayer
---@return boolean scheduled
function DIR.RequestAmbushSpot(bot)
	if not IsValid(bot) then return false end
	local idx = bot:EntIndex()
	local slot = DIR._AmbushSlots[idx]
	if not slot then
		slot = { readyAt = 0, spot = nil, searching = false, wave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0 }
		DIR._AmbushSlots[idx] = slot
	end
	if slot.spot or slot.searching then
		return false
	end

	local sched = D3bot.Scheduler
	local key = "ambush_" .. tostring(idx)
	if sched and sched.IsRunning(key) then
		return false
	end

	slot.searching = true
	local botPos = bot:GetPos()

	local function searchCoroutine()
		local wc = getWorldCache()
		local nav = getNavGraph()
		local humans = wc and wc.GetHumans() or {}
		if #humans == 0 then
			return nil
		end

		local humanPositions = {}
		for i = 1, #humans do
			if IsValid(humans[i]) then
				humanPositions[#humanPositions + 1] = humans[i]:GetPos()
			end
		end
		if #humanPositions == 0 then return nil end

		-- Gather candidate positions from NavGraph neighbors or radial ground samples
		local candidates = {}
		if nav and nav.GetNearestNode then
			local startNode = nav.GetNearestNode(botPos)
			if startNode then
				local keyFn = nav.GetNodeKey or function(x) return x end
				local wave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0
				local visited = { [keyFn(startNode)] = true }
				local queue = { startNode }
				local qHead = 1
				while qHead <= #queue and #candidates < 24 do
					local cur = queue[qHead]
					qHead = qHead + 1
					local neighbors = nav.GetNeighbors(cur)
					if neighbors then
						for i = 1, #neighbors do
							local entry = neighbors[i]
							local n = entry and entry.node or entry
							local link = entry and entry.link
							local nKey = n and keyFn(n)
							if n and nKey ~= nil and not visited[nKey] then
								local passable = true
								if nav.IsEdgeBlacklisted and nav.IsEdgeBlacklisted(cur, n) then
									passable = false
								elseif nav.IsNodeBlocked and nav.IsNodeBlocked(n, wave) then
									passable = false
								end
								if passable then
									local nParams = nav.GetNodeParams and nav.GetNodeParams(n)
									if nParams and nParams.Climbing == "Needed" then
										passable = false
									end
									local lParams = link and nav.GetLinkParams and nav.GetLinkParams(link)
									if lParams then
										if lParams.Climbing == "Needed" or lParams.Pouncing == "Needed" or lParams.CrabPouncing == "Needed" then
											passable = false
										elseif istable(link) and link.Nodes then
											if (lParams.Direction == "Forward" and link.Nodes[1] ~= cur)
												or (lParams.Direction == "Backward" and link.Nodes[2] ~= cur) then
												passable = false
											end
										elseif lParams.Direction == "Backward" then
											passable = false
										end
									end
								end
								if passable then
									visited[nKey] = true
									local nPos = nav.GetNodePos(n)
									if nPos and nPos:DistToSqr(botPos) <= 750 * 750 then
										candidates[#candidates + 1] = nPos
										queue[#queue + 1] = n
									end
								end
							end
						end
					end
					if sched then sched.YieldIfOverBudget() end
				end
			end
		end

		-- Fallback: 12 radial ground samples if navmesh gave too few candidates
		if #candidates < 4 then
			for angle = 0, 330, 30 do
				local rad = math.rad(angle)
				local dir = Vector(math.cos(rad), math.sin(rad), 0)
				local testPos = botPos + dir * 350
				local gTr = util.TraceLine({
					start = testPos + Vector(0, 0, 80),
					endpos = testPos - Vector(0, 0, 160),
					mask = MASK_SOLID_BRUSHONLY,
				})
				if gTr.Hit and not gTr.HitSky then
					candidates[#candidates + 1] = gTr.HitPos
				end
				if sched then sched.YieldIfOverBudget() end
			end
		end

		local bestSpot = nil
		local bestScore = -math.huge
		local avoidDist = DIR.AmbushBarricadeAvoidDist

		local volScratch = {}
		for i = 1, #candidates do
			local pos = candidates[i]
			-- Must be away from barricades (via WorldCache, O(barricades), zero ents.GetAll)
			if not wc or not wc.IsNearBarricade(pos, avoidDist) then
				local score = 0
				local hiddenBehindWall = false
				local sameFloorRelevant = false

				-- Sunrust-style AmbushHint Volume gives strong bonus; BlockAll Volume vetoes spot
				local vFlags = (nav and nav.GetVolumeFlagsAt) and nav.GetVolumeFlagsAt(pos, volScratch) or nil
				if vFlags and vFlags.BlockAll then
					score = -math.huge
				elseif vFlags and vFlags.AmbushHint then
					score = score + 140
				end

				for j = 1, #humanPositions do
					local hPos = humanPositions[j]
					local zGap = math.abs(pos.z - hPos.z)
					if zGap <= 160 then
						sameFloorRelevant = true
					end
					local wallTr = util.TraceLine({
						start = pos + Vector(0, 0, 36),
						endpos = hPos + Vector(0, 0, 36),
						mask = MASK_SOLID_BRUSHONLY,
					})
					if wallTr.Hit then
						score = score + 100
						hiddenBehindWall = true
					else
						score = score - 200
					end

					local dist = pos:Distance(hPos)
					if dist >= 220 and dist <= 650 and zGap <= 160 then
						score = score + 35
					elseif dist < 220 then
						score = score - 60
					elseif zGap > 160 then
						score = score - 120
					end
				end

				if hiddenBehindWall and sameFloorRelevant and score > bestScore then
					-- 校验头顶至少有蹲伏净空（+48u），避免钻进低矮缝隙卡死
					local headTr = util.TraceLine({
						start = pos + Vector(0, 0, 8),
						endpos = pos + Vector(0, 0, 48),
						mask = MASK_SOLID_BRUSHONLY,
					})
					if not headTr.Hit then
						-- Verify direct path from bot does not cross a barricade
						local pathTr = util.TraceLine({
							start = botPos + Vector(0, 0, 36),
							endpos = pos + Vector(0, 0, 36),
							filter = wc and wc.GetPlayers() or nil,
							mask = MASK_SOLID,
						})
						local blockedByBarricade = pathTr.Hit and IsValid(pathTr.Entity) and wc and wc.IsBarricadeEntity(pathTr.Entity)
						if not blockedByBarricade then
							bestScore = score
							bestSpot = pos
						end
					end
				end
			end

			if sched then sched.YieldIfOverBudget() end
		end

		return bestSpot
	end

	if sched then
		return sched.Run(key, searchCoroutine, -5, function(ok, foundSpot)
			local curSlot = DIR._AmbushSlots[idx]
			if curSlot then
				curSlot.searching = false
				if ok and foundSpot then
					curSlot.spot = foundSpot
				end
			end
		end)
	else
		local foundSpot = searchCoroutine()
		slot.searching = false
		slot.spot = foundSpot
		return true
	end
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_Director_"
	hook.Add("PreRestartRound", hookPrefix .. "Reset", function()
		DIR._CreeperLeader = nil
		DIR._CreeperLeaderState = nil
		DIR._AmbushSlots = {}
		DIR._AmbushWave = -1
	end)
end
