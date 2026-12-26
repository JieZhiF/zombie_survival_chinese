-- ============================================================================
-- undead_fleshcreeper.lua — DEbot Clean Modular Flesh Creeper Handler
-- Complete rewrite replacing the legacy 3,279-line monolith (~500 lines).
-- Key improvements:
--   1. ZERO continue keywords, ZERO ents.GetAll(), pure Lua 5.1 / LuaJIT.
--   2. Full D3bot.NavGraph support (works on BOTH D3botNav and SourceNav).
--   3. Time-sliced build-position search via D3bot.Scheduler + FlowField + WorldCache.
--   4. Exact ZS nest validation (util.SkewedDistance(..., 1.5), 3x3 flat floor,
--      4-corner PointContents, and wep:CanBuildNestAt when present).
--   5. Fixed GetNestOwner / SteamID64 / UniqueID ownership via Director.IsNestOwnedBy.
--   6. Working STATE_BACKING_OFF (computes & walks to a retreat spot away from attacker).
--   7. Clean leader/follower sync via D3bot.Director + mem.Volatile.
--   8. Nest repair, relocation (corrupted sigil / too-far), & ClassTraits switching.
-- ============================================================================

D3bot.Handlers.Undead_Fleshcreeper = D3bot.Handlers.Undead_Fleshcreeper or {}
local HANDLER = D3bot.Handlers.Undead_Fleshcreeper

HANDLER.Fallback = false
HANDLER.MaxFleshCreeperBots = 2
HANDLER.NestsRequired = 2
HANDLER.BarricadeAvoidDistance = 150
HANDLER.GasAvoidDistance = 500
HANDLER.MinNestDistance = 200
HANDLER.NestCorruptedSigilDistance = 1500
HANDLER.BuildTimeout = 25
HANDLER.MoveTimeout = 30
HANDLER.DestroyTimeout = 20
HANDLER.BackoffDuration = 3.5

-- Explicit FSM states
local STATE_IDLE = 1
local STATE_SEARCHING = 2
local STATE_MOVING_TO_BUILD = 3
local STATE_BUILDING = 4
local STATE_REPAIRING_NEST = 5
local STATE_DESTROYING_NEST = 6
local STATE_BACKING_OFF = 7
local STATE_FOLLOWING_LEADER = 8
local STATE_ATTACKING = 9

-- Map FSM states onto tracert's UtilityIntent / UtilityScore / HTNPlan fields (zero alloc per tick)
local STATE_TRACER_META = {
	[STATE_IDLE]             = { intent = "idle_nest",          score = 0.50, plan = { name = "creeper_fsm", step = "idle" } },
	[STATE_SEARCHING]        = { intent = "search_nest_spot",   score = 0.80, plan = { name = "build_nest", step = "search_spot" } },
	[STATE_MOVING_TO_BUILD]  = { intent = "move_to_nest",       score = 0.90, plan = { name = "build_nest", step = "move_to_spot" } },
	[STATE_BUILDING]         = { intent = "build_nest",         score = 1.00, plan = { name = "build_nest", step = "building" } },
	[STATE_REPAIRING_NEST]   = { intent = "repair_nest",        score = 1.00, plan = { name = "maintain_nest", step = "repairing" } },
	[STATE_DESTROYING_NEST]  = { intent = "relocate_nest",      score = 0.95, plan = { name = "maintain_nest", step = "destroy_old" } },
	[STATE_BACKING_OFF]      = { intent = "retreat_nest",       score = 0.95, plan = { name = "survival", step = "backoff" } },
	[STATE_FOLLOWING_LEADER] = { intent = "follow_leader_nest", score = 0.85, plan = { name = "build_nest", step = "follow_leader" } },
	[STATE_ATTACKING]        = { intent = "hunt_human",         score = 0.60, plan = nil },
}

local function syncTracerIntent(mem, vol)
	if not mem or not vol then return end
	local state = vol.FleshcreeperState or STATE_IDLE
	local meta = STATE_TRACER_META[state] or STATE_TRACER_META[STATE_IDLE]
	if mem.UtilityIntent ~= meta.intent or mem.HTNPlan ~= meta.plan then
		mem.UtilityIntent = meta.intent
		mem.UtilityScore = meta.score
		mem.UtilityIntentSince = CurTime()
		mem.HTNPlan = meta.plan
	end
end

--------------------------------------------------------------------------------
-- ZS-Exact Nest Placement Validation
--------------------------------------------------------------------------------

local function skewedDist(a, b)
	if util and util.SkewedDistance then
		return util.SkewedDistance(a, b, 1.5)
	end
	local dx = a.x - b.x
	local dy = a.y - b.y
	local dz = (a.z - b.z) * 1.5
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local CORNER_OFFSETS = {
	Vector(17, 17, 0),
	Vector(-17, -17, 0),
	Vector(17, 17, 64),
	Vector(-17, -17, 64),
}

---Validate candidate position against ZS's exact nest rules (weapon_zs_fleshcreeper/init.lua).
---@param bot GPlayer
---@param pos GVector
---@return boolean valid
---@return GVector|nil groundPos
local function canBuildNestAtPos(bot, pos)
	if not pos then return false, nil end

	-- If ZS fork exposes shared weapon validation helper, honor it first
	local wep = IsValid(bot) and bot:GetActiveWeapon() or nil
	if IsValid(wep) and wep.CanBuildNestAt then
		local ok, allowed = pcall(wep.CanBuildNestAt, wep, pos)
		if ok and allowed == false then
			return false, nil
		end
	end

	local gm = GAMEMODE
	local minHumanDist = (gm and gm.CreeperNestDistBuild) or 420
	local minZSpawnDist = (gm and gm.CreeperNestDistBuildZSpawn) or 256
	local minNestDist = (gm and gm.CreeperNestDistBuildNest) or 192
	local wc = D3bot.WorldCache

	-- 1. Check 3x3 flat world floor directly beneath pos
	local centerTr = util.TraceLine({
		start = pos + Vector(0, 0, 32),
		endpos = pos - Vector(0, 0, 48),
		mask = MASK_SOLID_BRUSHONLY,
	})
	if not centerTr.Hit or not centerTr.HitWorld or centerTr.HitSky or centerTr.HitNormal.z < 0.75 then
		return false, nil
	end
	local hitPos = centerTr.HitPos
	local baseZ = centerTr.HitNormal.z

	for x = -20, 20, 20 do
		for y = -20, 20, 20 do
			if x ~= 0 or y ~= 0 then
				local s = hitPos + Vector(x, y, 28)
				local tr = util.TraceLine({
					start = s,
					endpos = s - Vector(0, 0, 48),
					mask = MASK_SOLID_BRUSHONLY,
				})
				if not tr.Hit or not tr.HitWorld or tr.HitSky or math.abs(tr.HitNormal.z - baseZ) >= 0.2 then
					return false, nil
				end
			end
		end
	end

	-- 2. Check 4 clearance corners (matches ZS weapon_zs_fleshcreeper)
	for i = 1, #CORNER_OFFSETS do
		if bit.band(util.PointContents(hitPos + CORNER_OFFSETS[i]), CONTENTS_SOLID) == CONTENTS_SOLID then
			return false, nil
		end
	end

	-- 3. Distance from zombie spawns (SkewedDistance 1.5)
	local zSpawns = wc and wc.GetZombieSpawns() or {}
	for i = 1, #zSpawns do
		local ent = zSpawns[i]
		if IsValid(ent) and skewedDist(ent:GetPos(), hitPos) < minZSpawnDist then
			return false, nil
		end
	end

	-- 4. Distance from existing nests (SkewedDistance 1.5)
	local nests = wc and wc.GetNests(false) or {}
	for i = 1, #nests do
		local ent = nests[i]
		if IsValid(ent) and skewedDist(ent:GetPos(), hitPos) <= minNestDist then
			return false, nil
		end
	end

	-- 5. Distance from uncorrupted sigils (SkewedDistance 1.5)
	local blueSigils = wc and wc.GetSigils(true) or {}
	for i = 1, #blueSigils do
		local ent = blueSigils[i]
		if IsValid(ent) and skewedDist(ent:GetPos(), hitPos) <= minNestDist then
			return false, nil
		end
	end

	-- 6. Distance from living humans (SkewedDistance 1.5)
	local humans = wc and wc.GetHumans() or {}
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and skewedDist(h:GetPos(), hitPos) <= minHumanDist then
			return false, nil
		end
	end

	-- 7. Avoid placing directly in front of nailed barricades
	if wc and wc.IsNearBarricade(hitPos, HANDLER.BarricadeAvoidDistance) then
		return false, nil
	end

	return true, hitPos
end

--------------------------------------------------------------------------------
-- Blacklist & Time-Sliced Build Position Search (Scheduler + FlowField)
--------------------------------------------------------------------------------

local function isBlacklisted(vol, pos)
	local bl = vol.BlacklistedSpots
	if not bl then return false end
	local now = CurTime()
	for i = #bl, 1, -1 do
		local entry = bl[i]
		if now > entry.expires then
			table.remove(bl, i)
		elseif entry.pos:DistToSqr(pos) < 120 * 120 then
			return true
		end
	end
	return false
end

local function blacklistSpot(vol, pos)
	if not pos then return end
	vol.BlacklistedSpots = vol.BlacklistedSpots or {}
	vol.BlacklistedSpots[#vol.BlacklistedSpots + 1] = {
		pos = pos,
		expires = CurTime() + 60,
	}
end

---Schedule a time-sliced search for an optimal nest build spot using NavGraph + FlowField + WorldCache.
local function startBuildSpotSearch(bot, mem)
	local vol = mem.Volatile
	local sched = D3bot.Scheduler
	local key = "fc_build_" .. tostring(bot:EntIndex())
	if sched and sched.IsRunning(key) then
		return
	end

	vol.SearchRunning = true
	vol.FleshcreeperState = STATE_SEARCHING
	local botPos = bot:GetPos()

	local function searchJob()
		if not IsValid(bot) or not bot:Alive() then return nil end

		local wc = D3bot.WorldCache
		local nav = D3bot.NavGraph
		local ff = D3bot.FlowField
		local humans = wc and wc.GetHumans() or {}
		if #humans == 0 then return nil end

		local gasPositions = D3bot.ZS.GetGasSpawnerPositions()
		local humanData = {}
		for i = 1, #humans do
			if IsValid(humans[i]) then
				humanData[#humanData + 1] = { pos = humans[i]:GetPos() }
			end
		end

		-- Collect candidate positions from NavGraph around nearest humans & bot (BFS bounded to 60 nodes)
		local candidates = {}
		local visited = {}
		if nav and nav.GetNearestNode and nav.GetNeighbors then
			local keyFn = nav.GetNodeKey or function(x) return x end
			local seeds = {}
			for i = 1, math.min(3, #humans) do
				local n = nav.GetNearestNode(humans[i]:GetPos())
				local nKey = n and keyFn(n)
				if n and nKey ~= nil and not visited[nKey] then
					visited[nKey] = true
					seeds[#seeds + 1] = n
				end
			end
			local botNode = nav.GetNearestNode(botPos)
			local botKey = botNode and keyFn(botNode)
			if botNode and botKey ~= nil and not visited[botKey] then
				visited[botKey] = true
				seeds[#seeds + 1] = botNode
			end

			local qHead = 1
			while qHead <= #seeds and #candidates < 60 do
				local cur = seeds[qHead]
				qHead = qHead + 1
				local curPos = nav.GetNodePos(cur)
				if curPos then
					local dHuman = (ff and ff.GetDistToHuman and ff.GetDistToHuman(cur)) or nil
					if not dHuman or dHuman >= math.huge then
						local _, d = D3bot.ZS.GetClosestHuman(curPos)
						dHuman = d
					end
					if dHuman >= 440 and dHuman <= 1400 then
						candidates[#candidates + 1] = { pos = curPos, distHuman = dHuman }
					end
				end

				local neighbors = nav.GetNeighbors(cur)
				if neighbors then
					for i = 1, #neighbors do
						local entry = neighbors[i]
						local nxt = entry and entry.node or entry
						local nxtKey = nxt and keyFn(nxt)
						if nxt and nxtKey ~= nil and not visited[nxtKey] and #seeds < 120 then
							visited[nxtKey] = true
							seeds[#seeds + 1] = nxt
						end
					end
				end

				if sched then sched.YieldIfOverBudget() end
			end
		end

		-- Fallback radial sampling around closest human if navmesh yielded few candidates
		if #candidates < 6 then
			local anchor = humans[1]:GetPos()
			for angle = 0, 330, 30 do
				local rad = math.rad(angle)
				local dirVec = Vector(math.cos(rad), math.sin(rad), 0)
				for _, r in ipairs({ 500, 750, 1000 }) do
					candidates[#candidates + 1] = { pos = anchor + dirVec * r, distHuman = r }
				end
			end
		end

		-- Score validated candidates
		local bestPos = nil
		local bestScore = -math.huge

		for i = 1, #candidates do
			if not IsValid(bot) or not bot:Alive() then return nil end
			local cand = candidates[i]
			if not isBlacklisted(vol, cand.pos) then
				local ok, groundPos = canBuildNestAtPos(bot, cand.pos)
				if ok and groundPos then
					local score = 0
					-- Prefer sweet spot 480-900 units from humans
					local d = cand.distHuman or 700
					if d >= 480 and d <= 900 then
						score = score + 120 - math.abs(d - 650) * 0.12
					elseif d > 900 and d <= 1300 then
						score = score + 50 - (d - 900) * 0.08
					else
						score = score + 10
					end

					-- Bonus if hidden from humans by world geometry
					if D3bot.ZS.IsHiddenFromHumans(groundPos, 1400) then
						score = score + 90
					end

					-- Complementary gas coverage score
					if #gasPositions > 0 then
						score = score + D3bot.ZS.CalculateGasCoverageScore(groundPos, gasPositions, humanData) * 0.5
					end

					-- Slight preference for closer to bot so we reach it quickly
					local distToBot = botPos:Distance(groundPos)
					score = score - distToBot * 0.03

					-- Penalize direct human traffic corridors
					if D3bot.ZS.IsNearHumanPath(groundPos, 180) then
						score = score - 45
					end

					if score > bestScore then
						bestScore = score
						bestPos = groundPos
					end
				end
			end
			if sched then sched.YieldIfOverBudget() end
		end

		return bestPos
	end

	local function onComplete(ok, foundPos)
		if not IsValid(bot) or not bot.D3bot_Mem then return end
		local v = bot.D3bot_Mem.Volatile
		v.SearchRunning = false
		if ok and foundPos then
			v.BuildPosition = foundPos
			v.MoveStartTime = CurTime()
			v.BuildFailedAttempts = 0
			v.FleshcreeperState = STATE_MOVING_TO_BUILD
			bot:D3bot_SetPosTgtOrNil(foundPos, 32)
			bot:D3bot_UpdatePath(nil, nil)

			if D3bot.Director and D3bot.Director.IsCreeperLeader(bot) then
				D3bot.Director.SetCreeperLeaderState({
					Leader = bot,
					BuildPos = foundPos,
					Nest = nil,
					UpdatedAt = CurTime(),
				})
			end
		else
			v.NextSearchTime = CurTime() + 3.0
			v.FleshcreeperState = STATE_ATTACKING
		end
	end

	if sched then
		sched.Run(key, searchJob, 5, onComplete)
	else
		local found = searchJob()
		onComplete(true, found)
	end
end

--------------------------------------------------------------------------------
-- Helper: Own Unbuilt Nest Lookup & Post-Build Class Switch
--------------------------------------------------------------------------------

local function findOwnUnbuiltNest(bot)
	local wc = D3bot.WorldCache
	local nests = wc and wc.GetNests(false) or {}
	local botPos = bot:GetPos()
	local best = nil
	local bestDistSqr = math.huge
	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) and (not nest.GetNestBuilt or not nest:GetNestBuilt()) then
			if D3bot.ZS.IsNestOwnedBy(nest, bot) then
				local d2 = botPos:DistToSqr(nest:GetPos())
				if d2 < bestDistSqr then
					bestDistSqr = d2
					best = nest
				end
			end
		end
	end
	return best
end

local function selectPostBuildClass(bot)
	-- 90% switch to a weighted combat class, 10% stay Flesh Creeper
	if math.random(100) <= 10 then return end
	local ct = D3bot.ClassTraits
	if not ct then return end

	local wc = D3bot.WorldCache
	local hasBarricades = wc and (#wc.GetBarricades() > 0)
	local mode = hasBarricades and "barricade" or "chase"
	local chosen = ct.PickWeightedClass(mode, true)
	if chosen and chosen.Index then
		bot.DeathClass = chosen.Index
	end
end

--------------------------------------------------------------------------------
-- Handler Interface
--------------------------------------------------------------------------------

---Checks whether `bot` is allowed by ZS engine rules to destroy `nest` (prop_creepernest/init.lua:71 768u owner protection).
local function canDestroyNest(bot, nest, vol, now)
	if not IsValid(nest) then return false end
	if vol and vol.SkipDestroyNests and (vol.SkipDestroyNests[nest] or 0) > now then
		return false
	end
	if nest.GetNestOwner then
		local owner = nest:GetNestOwner()
		if IsValid(owner) and owner ~= bot and owner:IsPlayer() and owner:Team() == TEAM_UNDEAD and owner:Alive() then
			local cls = owner.GetZombieClassTable and owner:GetZombieClassTable() or nil
			if cls and cls.Name == "Flesh Creeper" and owner:GetPos():DistToSqr(nest:GetPos()) <= 589824 then
				return false
			end
		end
	end
	return true
end
HANDLER.CanDestroyNest = canDestroyNest

function HANDLER.SelectorFunction(zombieClassName, teamId)
	return teamId == TEAM_UNDEAD and zombieClassName == "Flesh Creeper"
end

function HANDLER.UpdateBotCmdFunction(bot, cmd)
	cmd:ClearButtons()
	cmd:ClearMovement()

	if (bot.KnockedDown and IsValid(bot.KnockedDown))
		or (bot.Revive and type(bot.Revive) ~= "function" and IsValid(bot.Revive)) then
		return
	end

	if not bot:Alive() then
		cmd:SetButtons(IN_ATTACK)
		return
	end

	local mem = bot.D3bot_Mem
	if not mem then return end
	local vol = mem.Volatile
	syncTracerIntent(mem, vol)
	local state = vol.FleshcreeperState or STATE_IDLE
	local botPos = bot:GetPos()
	local now = CurTime()

	bot:D3bot_UpdatePathProgress()
	D3bot.Basics.SuicideOrRetarget(bot)

	local actions = {}
	local forwardSpeed, sideSpeed, upSpeed, aimAngle
	local result, minorStuck, majorStuck, facesHindrance
	local moveDir = nil

	-- STATE: BUILDING or REPAIRING_NEST — approach within 28u (matching weapon_zs_fleshcreeper/init.lua 32u trace!)
	if state == STATE_BUILDING or state == STATE_REPAIRING_NEST then
		local targetEnt = (state == STATE_REPAIRING_NEST) and vol.RepairNest or vol.ActiveNest
		local targetPos = IsValid(targetEnt) and targetEnt:GetPos() or vol.BuildPosition

		if targetPos then
			local dist2DSqr = (botPos.x - targetPos.x) ^ 2 + (botPos.y - targetPos.y) ^ 2
			local distZ = math.abs(botPos.z - targetPos.z)
			if dist2DSqr > 28 * 28 or distZ > 48 then
				-- Follow NavMesh when far, walk directly up to <= 28u when close
				local walkGoal = targetPos
				if dist2DSqr > 96 * 96 and mem.NextNodeOrNil then
					walkGoal = D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or targetPos
				end
				moveDir = walkGoal - botPos
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.Walk(bot, walkGoal, nil, true, 12)
			else
				-- In build/repair range (<= 28u): face nest horizontally so 32u forward trace hits it reliably
				local lookTarget = Vector(targetPos.x, targetPos.y, bot:WorldSpaceCenter().z)
				local lookVec = lookTarget - bot:EyePos()
				if lookVec:Length2DSqr() < 1 then
					lookVec = bot:GetForward()
				end
				aimAngle = lookVec:Angle()
				bot:D3bot_AngsRotateTo(aimAngle, 0.7)
				aimAngle = mem.Angs
				forwardSpeed = 0
				sideSpeed = 0
				actions.Attack2 = true
			end
		end

	-- STATE: DESTROYING_NEST — walk to obsolete nest and primary-attack it
	elseif state == STATE_DESTROYING_NEST and IsValid(vol.NestToDestroy) then
		local nestPos = vol.NestToDestroy:GetPos()
		if botPos:DistToSqr(nestPos) > 64 * 64 then
			moveDir = (mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or nestPos) - botPos
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
				D3bot.Basics.WalkAttackAuto(bot)
		else
			aimAngle = ((nestPos + Vector(0, 0, 12)) - bot:EyePos()):Angle()
			bot:D3bot_AngsRotateTo(aimAngle, 0.5)
			aimAngle = mem.Angs
			forwardSpeed = 0
			sideSpeed = 0
			actions.Attack = true
		end

	-- STATE: BACKING_OFF — retreat via NavMesh path (never straight-line wall slamming!)
	elseif state == STATE_BACKING_OFF and vol.BackoffPos then
		local retreatGoal = (mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil)) or vol.BackoffPos
		moveDir = retreatGoal - botPos
		result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
			D3bot.Basics.Walk(bot, retreatGoal, nil, false, 32)
		if result then
			actions.Attack = false
		end

	-- STATE: MOVING_TO_BUILD / FOLLOWING_LEADER / ATTACKING / SEARCHING
	else
		moveDir = (mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or mem.PosTgtOrNil)
		if moveDir then moveDir = moveDir - botPos end
		result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
			D3bot.Basics.WalkAttackAuto(bot)
		if not result then return end
	end

	actions = actions or {}

	-- Use IN_RELOAD leap (350 u/s, vel.z >= 0.55) when escaping, climbing ledges, or traversing open ground
	local wep = bot:GetActiveWeapon()
	local isBuildingOrHolding = (state == STATE_BUILDING or state == STATE_REPAIRING_NEST) and actions.Attack2
	if not isBuildingOrHolding and IsValid(wep) and bot:IsOnGround()
		and not (wep.IsPouncing and wep:IsPouncing())
		and not (wep.GetHoldingRightClick and wep:GetHoldingRightClick())
		and (vol.NextCreeperLeap or 0) <= now then
		local nextNodePos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or nil
		local wantsLeap = false
		if state == STATE_BACKING_OFF and not facesHindrance then
			wantsLeap = true
		elseif nextNodePos then
			local dz = nextNodePos.z - botPos.z
			local d2 = (nextNodePos.x - botPos.x) ^ 2 + (nextNodePos.y - botPos.y) ^ 2
			if (dz > 28 and dz <= 120 and d2 <= 220 * 220) or (dz >= -16 and d2 >= 260 * 260 and not facesHindrance) then
				wantsLeap = true
			end
		end
		if wantsLeap then
			actions.Reload = true
			actions.Attack = false
			vol.NextCreeperLeap = now + 3.5
		end
	end

	-- Active barricade scanning when blocked during movement (CADE-04)
	if not isBuildingOrHolding and D3bot.Basics.ScanBarricadeOnHindrance then
		D3bot.Basics.ScanBarricadeOnHindrance(bot, mem, facesHindrance == true, moveDir)
	end

	-- Unified staged stuck recovery (skip while intentionally stationary building/repairing a nest)
	if D3bot.Basics.UpdateStuckRecovery then
		D3bot.Basics.UpdateStuckRecovery(bot, mem, actions, facesHindrance == true, majorStuck == true, {
			skipStuck = isBuildingOrHolding == true,
			isBoss = false,
			isBaby = false,
			onRetarget = function(b)
				if state == STATE_MOVING_TO_BUILD or state == STATE_BUILDING then
					blacklistSpot(vol, vol.BuildPosition)
					vol.BuildPosition = nil
					vol.ActiveNest = nil
					vol.FleshcreeperState = STATE_IDLE
				elseif state == STATE_DESTROYING_NEST then
					vol.NestToDestroy = nil
					vol.DestroyStartTime = nil
					vol.FleshcreeperState = STATE_IDLE
				else
					HANDLER.RerollTarget(b)
				end
			end,
		})
	end

	local buttons = D3bot.Basics.ActionsToButtons(actions)

	if aimAngle then
		bot:SetEyeAngles(aimAngle)
		cmd:SetViewAngles(aimAngle)
	end
	if forwardSpeed then cmd:SetForwardMove(forwardSpeed) end
	if sideSpeed then cmd:SetSideMove(sideSpeed) end
	if upSpeed then cmd:SetUpMove(upSpeed) end
	cmd:SetButtons(buttons)
end

function HANDLER.ThinkFunction(bot)
	local mem = bot.D3bot_Mem
	if not mem or not bot:Alive() then return end
	local vol = mem.Volatile
	syncTracerIntent(mem, vol)
	local now = CurTime()
	local botPos = bot:GetPos()
	local dir = D3bot.Director

	-- Throttle FSM decisions to ~4Hz
	if (vol.NextFSMThink or 0) > now then return end
	vol.NextFSMThink = now + 0.25

	local state = vol.FleshcreeperState or STATE_IDLE
	local builtCount = D3bot.ZS.CountAllBuiltNests()
	local isLeader = dir and dir.IsCreeperLeader(bot)

	-- 1. Active Backoff state (retreat away from attacker until safe or duration expires)
	if state == STATE_BACKING_OFF then
		local doneTime = (vol.BackoffUntil or 0) <= now
		local reached = vol.BackoffPos and botPos:DistToSqr(vol.BackoffPos) <= 65 * 65
		if doneTime or reached or not vol.BackoffPos then
			vol.BackoffPos = nil
			vol.BackoffUntil = nil
			vol.FleshcreeperState = STATE_IDLE
		else
			if bot:D3bot_ShouldRecomputePath() then
				bot:D3bot_SetPosTgtOrNil(vol.BackoffPos, 32)
				bot:D3bot_UpdatePath(nil, nil)
			end
			return
		end
	end

	-- 2. Interrupt: Repair a damaged built nest (highest priority when not backing off)
	if state ~= STATE_BUILDING and state ~= STATE_DESTROYING_NEST and dir then
		local damagedNest = dir.GetNestNeedingRepair(botPos)
		if IsValid(damagedNest) then
			vol.RepairNest = damagedNest
			vol.FleshcreeperState = STATE_REPAIRING_NEST
			bot:D3bot_SetTgtOrNil(damagedNest, true, 32)
			if bot:D3bot_ShouldRecomputePath() then
				bot:D3bot_UpdatePath(nil, nil)
			end
			return
		elseif state == STATE_REPAIRING_NEST then
			vol.RepairNest = nil
			vol.FleshcreeperState = STATE_IDLE
		end
	end

	-- 3. Interrupt: Destroy obsolete nest (near corrupted sigil or too far from humans)
	if state ~= STATE_BUILDING and state ~= STATE_DESTROYING_NEST and dir and builtCount >= HANDLER.NestsRequired then
		if (vol.NextRelocationCheck or 0) <= now then
			vol.NextRelocationCheck = now + 4.0
			local relocateNest = dir.GetNestRelocationCandidate()
			if IsValid(relocateNest) and canDestroyNest(bot, relocateNest, vol, now) then
				vol.NestToDestroy = relocateNest
				vol.DestroyStartTime = now
				vol.FleshcreeperState = STATE_DESTROYING_NEST
				bot:D3bot_SetTgtOrNil(relocateNest, false, 32)
				bot:D3bot_UpdatePath(nil, nil)
				return
			end
		end
	end

	if state == STATE_DESTROYING_NEST then
		local timedOut = vol.DestroyStartTime and (now - vol.DestroyStartTime > (HANDLER.DestroyTimeout or 20))
		if not IsValid(vol.NestToDestroy) or timedOut or not canDestroyNest(bot, vol.NestToDestroy, vol, now) then
			if IsValid(vol.NestToDestroy) then
				vol.SkipDestroyNests = vol.SkipDestroyNests or {}
				vol.SkipDestroyNests[vol.NestToDestroy] = now + 30
			end
			vol.NestToDestroy = nil
			vol.DestroyStartTime = nil
			vol.FleshcreeperState = STATE_IDLE
		else
			if bot:D3bot_ShouldRecomputePath() then
				bot:D3bot_SetTgtOrNil(vol.NestToDestroy, false, 32)
				bot:D3bot_UpdatePath(nil, nil)
			end
			return
		end
	end

	-- 4. Building state: finish unbuilt nest or verify creation
	if state == STATE_BUILDING then
		local nest = IsValid(vol.ActiveNest) and vol.ActiveNest or findOwnUnbuiltNest(bot)
		if IsValid(nest) then
			vol.ActiveNest = nest
			if isLeader and dir then
				dir.SetCreeperLeaderState({
					Leader = bot,
					BuildPos = nest:GetPos(),
					Nest = nest,
					UpdatedAt = now,
				})
			end
			if nest.GetNestBuilt and nest:GetNestBuilt() then
				-- Nest finished!
				vol.ActiveNest = nil
				vol.BuildPosition = nil
				vol.BuildStartTime = nil
				vol.FleshcreeperState = STATE_IDLE
				if D3bot.WorldCache then D3bot.WorldCache.Invalidate("nests") end
				if D3bot.ZS.CountAllBuiltNests() >= HANDLER.NestsRequired then
					selectPostBuildClass(bot)
				end
				return
			end
		end

		-- Timeout if unable to spawn/complete nest at this spot
		if vol.BuildStartTime and (now - vol.BuildStartTime > HANDLER.BuildTimeout) then
			blacklistSpot(vol, vol.BuildPosition)
			vol.BuildPosition = nil
			vol.ActiveNest = nil
			vol.BuildStartTime = nil
			vol.FleshcreeperState = STATE_IDLE
		end
		return
	end

	-- 5. Moving to build position
	if state == STATE_MOVING_TO_BUILD then
		local buildPos = vol.BuildPosition
		if not buildPos then
			vol.FleshcreeperState = STATE_IDLE
			return
		end

		if botPos:DistToSqr(buildPos) <= 64 * 64 then
			-- Re-verify spot is still legal on arrival
			local ok = canBuildNestAtPos(bot, buildPos)
			if ok then
				vol.FleshcreeperState = STATE_BUILDING
				vol.BuildStartTime = now
				return
			else
				blacklistSpot(vol, buildPos)
				vol.BuildPosition = nil
				vol.FleshcreeperState = STATE_IDLE
				return
			end
		end

		-- Timeout if unable to reach spot
		if vol.MoveStartTime and (now - vol.MoveStartTime > HANDLER.MoveTimeout) then
			blacklistSpot(vol, buildPos)
			vol.BuildPosition = nil
			vol.MoveStartTime = nil
			vol.FleshcreeperState = STATE_IDLE
			return
		end

		if bot:D3bot_ShouldRecomputePath() then
			bot:D3bot_SetPosTgtOrNil(buildPos, 32)
			bot:D3bot_UpdatePath(nil, nil)
		end
		return
	end

	-- 6. Follower coordination: help build leader's active nest if one exists
	if not isLeader and builtCount < HANDLER.NestsRequired and dir then
		local lState = dir.GetCreeperLeaderState()
		if lState and IsValid(lState.Leader) and (now - (lState.UpdatedAt or 0) < 15) then
			if IsValid(lState.Nest) and (not lState.Nest.GetNestBuilt or not lState.Nest:GetNestBuilt()) then
				vol.ActiveNest = lState.Nest
				vol.BuildPosition = lState.Nest:GetPos()
				vol.FleshcreeperState = STATE_BUILDING
				vol.BuildStartTime = vol.BuildStartTime or now
				return
			elseif lState.BuildPos then
				vol.BuildPosition = lState.BuildPos
				vol.FleshcreeperState = STATE_FOLLOWING_LEADER
				if bot:D3bot_ShouldRecomputePath() then
					bot:D3bot_SetPosTgtOrNil(lState.BuildPos, 64)
					bot:D3bot_UpdatePath(nil, nil)
				end
				return
			end
		end
	end

	-- 7. Need more nests -> start time-sliced search via Scheduler
	if builtCount < HANDLER.NestsRequired then
		if not vol.SearchRunning and (vol.NextSearchTime or 0) <= now then
			startBuildSpotSearch(bot, mem)
		end
		return
	end

	-- 8. Quota met (2+ built nests) -> attack humans/sigils like regular zombie & queue class switch
	vol.FleshcreeperState = STATE_ATTACKING
	if not bot.DeathClass then
		selectPostBuildClass(bot)
	end

	if not mem.nextUpdateOffshoot or mem.nextUpdateOffshoot <= now then
		mem.nextUpdateOffshoot = now + 0.5 + math.random() * 0.3
		if bot.D3bot_UpdateAngsOffshoot then
			bot:D3bot_UpdateAngsOffshoot(45)
		end
	end

	local fallback = D3bot.Handlers.Undead_Fallback
	if not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
		HANDLER.RerollTarget(bot)
	end
	if bot:D3bot_ShouldRecomputePath() then
		bot:D3bot_UpdatePath(nil, nil, true)
	end
	if fallback and not mem.TgtOrNil then
		fallback.RerollTarget(bot)
	end
end

---Retreat cleanly away from attacker when damaged while searching/moving/building!
function HANDLER.OnTakeDamageFunction(bot, dmg)
	local mem = bot.D3bot_Mem
	if not mem or not bot:Alive() then return end
	local vol = mem.Volatile
	local attacker = dmg:GetAttacker()

	if not IsValid(attacker) or attacker == bot then return end
	if attacker:IsPlayer() and attacker:Team() == TEAM_UNDEAD then return end

	local state = vol.FleshcreeperState or STATE_IDLE
	if state == STATE_MOVING_TO_BUILD or state == STATE_BUILDING or state == STATE_SEARCHING or state == STATE_IDLE then
		local botPos = bot:GetPos()
		local away = botPos - attacker:GetPos()
		away.z = 0
		if away:Length2DSqr() < 1 then
			away = Vector(math.Rand(-1, 1), math.Rand(-1, 1), 0)
		end
		away:Normalize()

		-- Pick a reachable retreat position 350 units away along NavGraph if possible
		local rawRetreat = botPos + away * 350
		local nav = D3bot.NavGraph
		local retreatNode = nav and nav.GetNearestNode and nav.GetNearestNode(rawRetreat) or nil
		local retreatPos = (retreatNode and nav.GetNodePos(retreatNode)) or rawRetreat

		vol.BackoffPos = retreatPos
		vol.BackoffUntil = CurTime() + HANDLER.BackoffDuration
		vol.FleshcreeperState = STATE_BACKING_OFF
		vol.BuildStartTime = nil
		syncTracerIntent(mem, vol)
		bot:D3bot_SetPosTgtOrNil(retreatPos, 32)
		bot:D3bot_UpdatePath(nil, nil)
	end
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local wc = D3bot.WorldCache
	local cls = IsValid(ent) and ent:GetClass() or ""
	if IsValid(ent) and ((wc and wc.IsBarricadeEntity(ent))
		or (ent.D3bot_IsBarricade and ent:D3bot_IsBarricade())
		or (D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent))
		or cls == "func_breakable" or cls == "func_breakable_surf"
		or cls == "func_physbox" or cls == "func_physbox_multiplayer") then
		mem.BarricadeAttackEntity = ent
		mem.BarricadeAttackPos = dmg:GetDamagePosition()
		mem.BarricadeLockUntil = CurTime() + 3.0
	end
end

function HANDLER.OnDeathFunction(bot)
	if D3bot.Scheduler then
		D3bot.Scheduler.Cancel("fc_build_" .. tostring(bot:EntIndex()))
	end
	if D3bot.Director and D3bot.Director.IsCreeperLeader(bot) then
		D3bot.Director.SetCreeperLeaderState(nil)
	end
	-- Keep Flesh Creeper only if nests are still needed; otherwise switch via ClassTraits
	if D3bot.ZS.CountAllBuiltNests() >= HANDLER.NestsRequired then
		selectPostBuildClass(bot)
	end
	HANDLER.RerollTarget(bot)
end

function HANDLER.CanBeTgt(bot, target)
	if not IsValid(target) then return false end
	if target:GetClass() == "prop_creepernest" then
		local vol = bot.D3bot_Mem and bot.D3bot_Mem.Volatile
		if vol and (vol.NestToDestroy == target or vol.RepairNest == target) then
			return true
		end
		return false
	end
	local fallback = D3bot.Handlers.Undead_Fallback
	if fallback and fallback.CanBeTgt then
		return fallback.CanBeTgt(bot, target)
	end
	return target:IsPlayer() and target:Team() ~= TEAM_UNDEAD and target:Alive()
end

function HANDLER.RerollTarget(bot)
	local fallback = D3bot.Handlers.Undead_Fallback
	if fallback and fallback.RerollTarget then
		fallback.RerollTarget(bot)
	end
end
