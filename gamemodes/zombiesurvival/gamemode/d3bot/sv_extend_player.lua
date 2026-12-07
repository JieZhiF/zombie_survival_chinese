-- ============================================================================
-- sv_extend_player.lua — DEbot Player Metatable Extensions
-- Unified on D3bot.NavGraph (zero duplicated SourceNav overrides), nil-safe
-- link lookups, local trace tables with per-tick cached player filter,
-- unified baby-bot detection, and ClassTraits-backed D3bot_RerollClass.
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

local meta = FindMetaTable("Player")

local function getNav()
	return D3bot.NavGraph
end

local function getCachedPlayers()
	if D3bot.WorldCache and D3bot.WorldCache.GetPlayers then
		return D3bot.WorldCache.GetPlayers()
	end
	return player.GetAll()
end

---Returns true if this bot is a boss-spawned baby zombie (Gore Child / Shadow Child).
---@return boolean
function meta:D3bot_IsBabyBot()
	return (self.D3bot_BabyBot == true) or (self.IsBabyBot == true) or (self.D3bot_BabyOwner ~= nil)
end

---Get attack position for the target entity.
---@param fraction number|nil 0: feet, 1: head (default 0.75)
---@param target GEntity|nil
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNil(fraction, target)
	local mem = self.D3bot_Mem
	local tgt = target or (mem and mem.TgtOrNil)
	if not tgt or not IsValid(tgt) then return nil end
	return tgt:IsPlayer() and LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) or tgt:WorldSpaceCenter()
end

---Linearly extrapolated future attack position.
---@param fraction number|nil
---@param t number
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNilFuture(fraction, t)
	local mem = self.D3bot_Mem
	local tgt = mem and mem.TgtOrNil
	if not tgt or not IsValid(tgt) then return nil end
	if tgt:IsPlayer() then
		return LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) + tgt:GetVelocity() * (t or 0)
	end
	return tgt:WorldSpaceCenter()
end

---Linearly extrapolated future attack position using physics velocity when available.
---@param fraction number|nil
---@param t number
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNilFuturePlatforms(fraction, t)
	local mem = self.D3bot_Mem
	local tgt = mem and mem.TgtOrNil
	if not tgt or not IsValid(tgt) then return nil end
	local phys = tgt:GetPhysicsObject()
	if not IsValid(phys) then
		return self:D3bot_GetAttackPosOrNilFuture(fraction, t)
	end
	if tgt:IsPlayer() then
		return LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) + phys:GetVelocity() * (t or 0)
	end
	return tgt:WorldSpaceCenter()
end

function meta:D3bot_IsLookingAt(targetPos, conditionCos)
	return self:GetAimVector():Dot((targetPos - self:EyePos()):GetNormalized()) > (conditionCos or 0.95)
end

function meta:D3bot_CanPounceToPos(pos)
	if not pos then return nil end

	local weapon = self:GetActiveWeapon()
	if not IsValid(weapon) then return nil end

	local maxLegDmg = (GAMEMODE and GAMEMODE.MaxLegDamage) or 20
	local legFactor = maxLegDmg > 0 and (1 - 0.5 * ((self.GetLegDamage and self:GetLegDamage() or 0) / maxLegDmg)) or 1
	local initVel = legFactor * (weapon.PounceVelocity or 400)

	local selfPos = self:GetPos()
	local trajectories = D3bot.GetTrajectories(initVel, selfPos, pos, 8)
	local resultTrajectories = {}
	for i = 1, #trajectories do
		local trajectory = trajectories[i]
		local lastPoint = nil
		local hit = false
		for j = 1, #trajectory.points do
			local point = trajectory.points[j]
			if lastPoint then
				local tr = util.TraceEntity({
					start = point,
					endpos = lastPoint,
					mask = CONTENTS_SOLID + CONTENTS_GRATE + CONTENTS_MOVEABLE + CONTENTS_PLAYERCLIP,
				}, self)
				if tr.Hit and pos:DistToSqr(tr.HitPos) > 16 * 16 then
					hit = true
					break
				end
			end
			lastPoint = point
		end
		if not hit then
			resultTrajectories[#resultTrajectories + 1] = trajectory
		end
	end
	if #resultTrajectories == 0 then return nil end
	return resultTrajectories
end

function meta:D3bot_CanSeeTargetCached(fraction, target)
	local mem = self.D3bot_Mem
	if not mem then return false end
	local now = CurTime()
	local cache = mem.CanSeeTargetCache
	if not cache or cache.ValidUntil < now then
		local res = self:D3bot_CanSeeTarget(fraction, target)
		if not cache then
			cache = {}
			mem.CanSeeTargetCache = cache
		end
		cache.ValidUntil = now + 0.25 + math.random() * 0.1
		cache.Result = res
	end
	return cache.Result
end

---Visibility hull trace using a local trace table and cached per-tick player filter
---(never mutates shared D3bot.BotSeeTr).
function meta:D3bot_CanSeeTarget(fraction, target)
	local attackPos = self:D3bot_GetAttackPosOrNil(fraction, target)
	if not attackPos then return false end

	local mem = self.D3bot_Mem
	if mem and mem.TgtNodeOrNil and mem.NodeOrNil ~= mem.TgtNodeOrNil then
		local nav = getNav()
		local tgtParams = nav and nav.GetNodeParams(mem.TgtNodeOrNil)
			or (mem.TgtNodeOrNil.Params)
		if tgtParams and tgtParams.See == "Disabled" then
			return false
		end
	end

	local baseTr = D3bot.BotSeeTr
	local trData = {
		start = self:EyePos(),
		endpos = attackPos,
		mins = baseTr and baseTr.mins or Vector(-15, -15, -15),
		maxs = baseTr and baseTr.maxs or Vector(15, 15, 15),
		mask = baseTr and baseTr.mask or MASK_PLAYERSOLID,
		filter = getCachedPlayers(),
	}
	return not util.TraceHull(trData).Hit
end

function meta:D3bot_AngsRotateTo(angle, lerpFactor)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.Angs = LerpAngle(lerpFactor, mem.Angs, angle)
end

function meta:D3bot_GetOffshoot(offshootFactor)
	local mem = self.D3bot_Mem
	if not mem then return angle_zero end
	local factor = offshootFactor or 1
	if factor == 1 then return mem.AngsOffshoot end
	if factor == 0 then return angle_zero end
	return mem.AngsOffshoot * factor
end

local function isBarricadeOrBreakableTarget(ent, wc)
	if not IsValid(ent) then return false end
	if ent:GetClass() == "prop_creepernest" then
		return true
	end
	if wc and wc.IsBarricadeEntity(ent) then
		return true
	end
	if ent.D3bot_IsBarricade and ent:D3bot_IsBarricade() then
		return true
	end
	if D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent) then
		return true
	end
	return false
end

---Finds a nearby nailed barricade (or blocking door/nest) via deterministic fan & hull probes.
function meta:D3bot_FindBarricadeEntity(samples)
	local weapon = self:GetActiveWeapon()
	local reach = math.max((IsValid(weapon) and weapon.MeleeReach) or 65, 55) + 18
	local shootPos = self:GetShootPos()
	local footPos = self:GetPos()
	local lowStart = Vector(footPos.x, footPos.y, footPos.z + 24)
	local aimAng = self:EyeAngles()
	local fwd = aimAng:Forward()
	local wc = D3bot.WorldCache

	local playersFilter = getCachedPlayers()
	local traceData = {
		filter = #playersFilter > 0 and playersFilter or self,
		mask = MASK_SOLID,
		collisiongroup = COLLISION_GROUP_DEBRIS_TRIGGER,
		ignoreworld = true,
	}

	-- Deterministic probe directions: straight (eye & waist), horizontal fan (+/-25 deg), pitch (+/-20 deg)
	local probes = {
		{ start = shootPos, dir = fwd },
		{ start = lowStart, dir = fwd },
		{ start = shootPos, dir = Angle(aimAng.p, aimAng.y + 25, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p, aimAng.y - 25, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p - 20, aimAng.y, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p + 20, aimAng.y, 0):Forward() },
	}

	local isDoorFn = D3bot.Basics and D3bot.Basics.IsDoorEntity
	local bestEnt, bestPos, bestDistSqr = nil, nil, math.huge
	local bestDoorEnt, bestDoorPos, bestDoorDistSqr = nil, nil, math.huge
	local nestEnt, nestPos = nil, nil

	for i = 1, #probes do
		local p = probes[i]
		traceData.start = p.start
		traceData.endpos = p.start + p.dir * reach
		local tr = util.TraceLine(traceData)
		local trEnt = tr.Entity
		if tr.Hit and IsValid(trEnt) and isBarricadeOrBreakableTarget(trEnt, wc) then
			if trEnt:GetClass() == "prop_creepernest" then
				nestEnt = nestEnt or trEnt
				nestPos = nestPos or tr.HitPos
			else
				local d2 = p.start:DistToSqr(tr.HitPos)
				local isUnnailedDoor = isDoorFn and isDoorFn(trEnt)
					and not ((trEnt.IsNailed and trEnt:IsNailed()) or (trEnt.GetNumNails and trEnt:GetNumNails() > 0))
				if isUnnailedDoor then
					if d2 < bestDoorDistSqr then
						bestDoorDistSqr = d2
						bestDoorEnt = trEnt
						bestDoorPos = tr.HitPos
					end
				elseif d2 < bestDistSqr then
					bestDistSqr = d2
					bestEnt = trEnt
					bestPos = tr.HitPos
				end
			end
		end
	end

	if bestEnt then
		return bestEnt, bestPos
	end

	-- 若前方命中了未上钉的门，先穿透该门探测门后是否被真实路障顶住（优先打门后障碍物而非打门）
	if IsValid(bestDoorEnt) then
		local throughFilter = {}
		for i = 1, #playersFilter do
			throughFilter[i] = playersFilter[i]
		end
		if #throughFilter == 0 then throughFilter[1] = self end
		throughFilter[#throughFilter + 1] = bestDoorEnt

		local behindTr = util.TraceHull({
			start = lowStart,
			endpos = lowStart + fwd * (reach + 24),
			mins = Vector(-12, -12, -8),
			maxs = Vector(12, 12, 28),
			filter = throughFilter,
			mask = MASK_SOLID,
			ignoreworld = true,
		})
		local bEnt = behindTr.Entity
		if behindTr.Hit and IsValid(bEnt) and bEnt:GetClass() ~= "prop_creepernest"
			and not (isDoorFn and isDoorFn(bEnt)) and isBarricadeOrBreakableTarget(bEnt, wc) then
			return bEnt, behindTr.HitPos
		end
	end

	-- Compact forward hull fallback to catch thin planks / diagonal slats
	local hullTr = util.TraceHull({
		start = lowStart,
		endpos = lowStart + fwd * reach,
		mins = Vector(-12, -12, -8),
		maxs = Vector(12, 12, 28),
		filter = #playersFilter > 0 and playersFilter or self,
		mask = MASK_SOLID,
		ignoreworld = true,
	})
	if hullTr.Hit and IsValid(hullTr.Entity) and isBarricadeOrBreakableTarget(hullTr.Entity, wc) then
		local hEnt = hullTr.Entity
		local isUnnailedDoor = isDoorFn and isDoorFn(hEnt)
			and not ((hEnt.IsNailed and hEnt:IsNailed()) or (hEnt.GetNumNails and hEnt:GetNumNails() > 0))
		if not isUnnailedDoor then
			return hEnt, hullTr.HitPos
		elseif not bestDoorEnt then
			bestDoorEnt, bestDoorPos = hEnt, hullTr.HitPos
		end
	end

	if IsValid(bestDoorEnt) then
		return bestDoorEnt, bestDoorPos
	end

	if nestEnt then
		return nestEnt, nestPos
	end

	return nil, nil
end

---Reroll next-life zombie class using D3bot.ClassTraits (supports all 81 ZS + extrazombie classes).
---@param classesOrMode table|string|nil Optional legacy class list, or mode ("balanced"|"barricade"|"chase"), or nil
function meta:D3bot_RerollClass(classesOrMode)
	local gm = GAMEMODE
	if not gm or not gm.GetWaveActive or not gm:GetWaveActive() then return end
	if gm.ZombieEscape or gm.PantsMode or (gm.IsClassicMode and gm:IsClassicMode()) or (gm.IsBabyMode and gm:IsBabyMode()) then
		return
	end

	-- Never reroll baby bots (Gore Child / Shadow Child spawned by bosses)
	if self:D3bot_IsBabyBot() then return end

	local fcCanJoin = D3bot.ZS and D3bot.ZS.CanBecomeFleshCreeper and D3bot.ZS.CanBecomeFleshCreeper()
	local excludeFC = not fcCanJoin

	local ct = D3bot.ClassTraits
	if ct and ct.PickWeightedClass then
		local mode = type(classesOrMode) == "string" and classesOrMode or "balanced"
		local chosen = ct.PickWeightedClass(mode, excludeFC)
		if chosen and chosen.Index then
			self.DeathClass = chosen.Index
			return
		end
	end

	-- Fallback if ClassTraits unavailable and a legacy list was passed
	if type(classesOrMode) == "table" and gm.ZombieClasses then
		local pool = {}
		local wave = gm:GetWave()
		for i = 1, #classesOrMode do
			local cls = gm.ZombieClasses[classesOrMode[i]]
			if cls and not cls.Locked and not cls.Boss and not cls.Hidden and not cls.Disabled then
				if (cls.Unlocked or (cls.Wave or 0) <= wave) then
					if not (excludeFC and cls.Name == "Flesh Creeper") then
						pool[#pool + 1] = cls
					end
				end
			end
		end
		local picked = (#pool > 0) and pool[math.random(#pool)] or gm.ZombieClasses[gm.DefaultZombieClass]
		if picked and picked.Index then
			self.DeathClass = picked.Index
		end
	end
end

function meta:D3bot_ResetTgt()
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = nil
	mem.NodeOrNil = nil
	mem.NextNodeOrNil = nil
	mem.RemainingNodes = {}
end

function meta:D3bot_SetTgtOrNil(target, dontAttack, proximity)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = target, dontAttack, proximity
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = nil
end

function meta:D3bot_SetPosTgtOrNil(targetPos, proximity)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = targetPos, proximity
	mem.NodeTgtOrNil = nil
end

function meta:D3bot_SetNodeTgtOrNil(targetNode)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = targetNode
end

function meta:D3bot_InitializeOrReset()
	self.D3bot_Mem = self.D3bot_Mem or {}
	local mem = self.D3bot_Mem

	-- Reset all handler-specific volatile state on spawn/reset
	mem.Volatile = {}

	local considerPathLethality = math.random(1, D3bot.BotConsideringDeathCostAntichance or 3) == 1

	mem.TgtOrNil = nil
	mem.PosTgtOrNil = nil
	mem.NodeTgtOrNil = nil
	mem.TgtNodeOrNil = nil
	mem.NodeOrNil = nil
	mem.NextNodeOrNil = nil
	mem.RemainingNodes = {}
	mem.ConsidersPathLethality = considerPathLethality
	mem.Angs = angle_zero
	mem.AngsOffshoot = angle_zero
	mem.CanSeeTargetCache = nil

	mem.DontAttackTgt = nil
	mem.TgtProximity = nil
	mem.PosTgtProximity = nil
	mem.NextCheckStuck = nil
	mem.MajorStuckCounter = nil

	mem.IsCrab = false
	mem.Height = 72
	mem.CrouchHeight = 36
	mem.HullWidth = 32
	mem.JumpHeight = 30
	mem.JumpCrouchHeight = 68
	mem.CrouchJumpHeight = 70
	mem.IsOnLadder = false

	timer.Simple(0, function()
		if not IsValid(self) or not self.D3bot_Mem then return end
		local m = self.D3bot_Mem

		local weapon = self:GetActiveWeapon()
		local isCrab = false
		if IsValid(weapon) then
			isCrab = (weapon.HitRecovery ~= nil or weapon.SpitWindUp ~= nil)
		end
		if not isCrab and D3bot.ClassTraits then
			isCrab = D3bot.ClassTraits.HasTrait(self, "crab")
		end
		m.IsCrab = isCrab

		local myClass = self.GetZombieClassTable and self:GetZombieClassTable() or {}
		local scale = self:GetModelScale() or 1
		m.Height = ((myClass.Hull and myClass.Hull[2] and myClass.Hull[2].z) or 72) * scale
		m.CrouchHeight = ((myClass.HullDuck and myClass.HullDuck[2] and myClass.HullDuck[2].z) or 36) * scale

		local _, hullMaxs = self:GetHull()
		local hullHalfX = hullMaxs and math.abs(hullMaxs.x) or 16
		local hullHalfY = hullMaxs and math.abs(hullMaxs.y) or 16
		m.HullWidth = math.max(hullHalfX, hullHalfY) * 2

		local gravVec = physenv and physenv.GetGravity and physenv.GetGravity()
		local gravZ = gravVec and gravVec.z or -600
		local entGrav = self:GetGravity()
		local g = gravZ * ((entGrav and entGrav ~= 0) and entGrav or 1)
		local jumpPower = (myClass and myClass.JumpPower) or DEFAULT_JUMP_POWER or 200

		if D3bot.CalculateJumpHeight then
			m.JumpHeight = D3bot.CalculateJumpHeight(jumpPower, g, false)
			m.JumpCrouchHeight = m.JumpHeight + (m.Height - m.CrouchHeight)
			m.CrouchJumpHeight = D3bot.CalculateJumpHeight(jumpPower, g, true) + (m.Height - m.CrouchHeight)
		end
	end)
end

function meta:D3bot_Deinitialize()
	self.D3bot_Mem = nil
end

---Update random aim offshoot, safely checking node & link params via D3bot.NavGraph.
function meta:D3bot_UpdateAngsOffshoot(angOffshoot)
	local mem = self.D3bot_Mem
	if not mem then return end
	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil

	local nav = getNav()
	local nodeParams = (nav and nodeOrNil) and nav.GetNodeParams(nodeOrNil) or (nodeOrNil and nodeOrNil.Params)
	local nextParams = (nav and nextNodeOrNil) and nav.GetNodeParams(nextNodeOrNil) or (nextNodeOrNil and nextNodeOrNil.Params)
	local linkParams = nil
	if nodeOrNil and nextNodeOrNil then
		if nav then
			local link = nav.GetLink(nextNodeOrNil, nodeOrNil)
			linkParams = link and nav.GetLinkParams(link) or nil
		elseif nextNodeOrNil.LinkByLinkedNode then
			local link = nextNodeOrNil.LinkByLinkedNode[nodeOrNil]
			linkParams = link and link.Params or nil
		end
	end

	if (nodeParams and nodeParams.Aim == "Straight")
		or (nextParams and nextParams.AimTo == "Straight")
		or (linkParams and (linkParams.CrabPouncing == "Needed" or linkParams.Path == "Ladder"))
		or (self.GetMoveType and MOVETYPE_LADDER ~= nil and self:GetMoveType() == MOVETYPE_LADDER) then
		mem.AngsOffshoot = angle_zero
		return
	end

	mem.AngsOffshoot = Angle(math.random(-angOffshoot, angOffshoot), math.random(-angOffshoot, angOffshoot), 0)
end

function meta:D3bot_SetPath(path, noReset)
	if not noReset then self:D3bot_ResetTgt() end
	local mem = self.D3bot_Mem
	if not mem or not path then return end
	if mem.NextNodeOrNil and mem.NextNodeOrNil == path[1] then
		table.insert(path, 1, mem.NodeOrNil)
	end
	mem.NodeOrNil = table.remove(path, 1)
	mem.NextNodeOrNil = table.remove(path, 1)
	mem.RemainingNodes = path
	mem.PathEndPos = self:D3bot_CurrentPathEndPos()
	mem.PathTarget = mem.TgtOrNil
end

function meta:D3bot_CurrentPathEndPos()
	local mem = self.D3bot_Mem
	if not mem then return nil end
	local endNode = (mem.RemainingNodes and mem.RemainingNodes[#mem.RemainingNodes]) or mem.NextNodeOrNil or mem.NodeOrNil
	if not endNode then return nil end
	local nav = getNav()
	if nav and nav.GetNodePos then
		return nav.GetNodePos(endNode)
	end
	if endNode.GetCenter then return endNode:GetCenter() end
	return endNode.Pos
end

local astarBudgetTick = -1
local astarBudgetUsed = 0
local NEAREST_NODE_CACHE_TTL = 0.25
local NEAREST_NODE_MOVE_DIST_SQR = 20 * 20

local function consumeAStarBudget()
	local tick = (engine and engine.TickCount and engine.TickCount()) or math.floor((CurTime and CurTime() or 0) * 66)
	if tick ~= astarBudgetTick then
		astarBudgetTick = tick
		astarBudgetUsed = 0
	end
	local limit = D3bot.MaxAStarPerTick or 3
	if astarBudgetUsed >= limit then
		return false
	end
	astarBudgetUsed = astarBudgetUsed + 1
	return true
end

local function getCachedNearestNode(holder, pos, nav, mapNavMesh, bypassCache)
	local now = CurTime and CurTime() or 0
	local meshRef = mapNavMesh or (D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()) or true
	if not bypassCache and holder and holder._D3botCachedNode and holder._D3botCachedNodeMesh == meshRef
		and now < (holder._D3botCachedNodeExpire or 0)
		and holder._D3botCachedNodePos and holder._D3botCachedNodePos:DistToSqr(pos) <= NEAREST_NODE_MOVE_DIST_SQR then
		return holder._D3botCachedNode
	end

	local node
	if nav and nav.GetNearestNode then
		node = nav.GetNearestNode(pos)
	elseif mapNavMesh then
		node = mapNavMesh:GetNearestNodeOrNil(pos)
	end

	if holder and node then
		holder._D3botCachedNode = node
		holder._D3botCachedNodeMesh = meshRef
		holder._D3botCachedNodePos = pos
		holder._D3botCachedNodeExpire = now + NEAREST_NODE_CACHE_TTL
	end
	return node
end

function meta:D3bot_ShouldRecomputePath()
	local mem = self.D3bot_Mem
	if not mem then return false end
	if mem.ForceRecomputePath then return true end
	local hasNextWaypoint = mem.NextNodeOrNil ~= nil or (mem.RemainingNodes and mem.RemainingNodes[1] ~= nil)
	if not hasNextWaypoint and not mem.NodeOrNil then
		return true
	end
	if mem.TgtOrNil and mem.PathTarget ~= mem.TgtOrNil then return true end

	local now = CurTime and CurTime() or 0
	if now < (mem.NextPathRecompute or 0) then
		return false
	end

	local handler = D3bot.GetPlayerHandler and D3bot.GetPlayerHandler(self)
		or (D3bot.FindHandler and D3bot.FindHandler(self:GetZombieClass(), self:Team()))
	local targetLegal = true
	if mem.TgtOrNil then
		targetLegal = (handler and handler.CanBeTgt and handler.CanBeTgt(self, mem.TgtOrNil)) or IsValid(mem.TgtOrNil)
	elseif not mem.PosTgtOrNil and not mem.NodeTgtOrNil then
		targetLegal = false
	end
	if not targetLegal then return true end

	-- 路径已走到尽头但视线被墙/转角挡住：立刻重算绕墙路径，避免 WalkAttackAuto 直线撞墙
	local canSee = self:D3bot_CanSeeTargetCached()
	if not hasNextWaypoint and not canSee then
		return true
	end

	local endPos = mem.PathEndPos or self:D3bot_CurrentPathEndPos()
	local targetPos = (IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or mem.PosTgtOrNil
	if endPos and targetPos then
		local maxDriftSqr = canSee and (400 * 400) or (140 * 140)
		if endPos:DistToSqr(targetPos) > maxDriftSqr then
			return true
		end
	end
	return false
end

---Recompute path to target using unified D3bot.NavGraph (works on BOTH D3botNav and SourceNav).
---Uses FlowField downhill path when eligible (O(hops), zero A* cost), and enforces per-tick A* budget when `respectBudget` is true.
function meta:D3bot_UpdatePath(pathCostFunction, heuristicCostFunction, respectBudget)
	local mem = self.D3bot_Mem
	if not mem then return end
	if not IsValid(mem.TgtOrNil) and not mem.PosTgtOrNil and not mem.NodeTgtOrNil then return end

	local nav = getNav()
	local mapNavMesh = (not (nav and nav.GetNearestNode)) and D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh() or nil
	if not (nav and nav.GetNearestNode) and not mapNavMesh then return end

	local bypassCache = mem.ForceRecomputePath == true
	local startNode = getCachedNearestNode(mem, self:GetPos(), nav, mapNavMesh, bypassCache)
	local tgtNode = mem.NodeTgtOrNil
	if not tgtNode then
		if IsValid(mem.TgtOrNil) then
			tgtNode = getCachedNearestNode(mem.TgtOrNil, mem.TgtOrNil:GetPos(), nav, mapNavMesh, bypassCache)
		elseif mem.PosTgtOrNil then
			tgtNode = getCachedNearestNode(nil, mem.PosTgtOrNil, nav, mapNavMesh, true)
		end
	end

	mem.TgtNodeOrNil = tgtNode
	if not startNode or not tgtNode then return end

	local abilities = mem._PathAbilities
	if not abilities then
		abilities = {}
		mem._PathAbilities = abilities
	end
	abilities.Walk = true
	abilities.Jump = mem.CrouchJumpHeight or 70
	abilities.Height = mem.CrouchHeight or 36
	abilities.Width = mem.HullWidth or 32
	abilities.Crab = mem.IsCrab == true
	abilities.Pounce = nil
	abilities.Climb = nil

	local weapon = self:GetActiveWeapon()
	if IsValid(weapon) then
		if weapon.PounceVelocity then abilities.Pounce = true end
		if weapon.GetClimbing then abilities.Climb = true end
	end

	local path = nil
	-- Fast path: standard walking undead chasing a human can follow the precomputed FlowField directly (O(hops), no A*)
	local flowField = D3bot.FlowField
	if flowField and flowField.ExtractPathToHuman and flowField.IsReady and flowField.IsReady()
		and not pathCostFunction and not heuristicCostFunction
		and not abilities.Crab and not abilities.Pounce and not abilities.Climb
		and IsValid(mem.TgtOrNil) and mem.TgtOrNil:IsPlayer() and mem.TgtOrNil:Team() == TEAM_HUMAN then
		path = flowField.ExtractPathToHuman(startNode, 64, tgtNode)
	end

	if not path then
		if respectBudget and not consumeAStarBudget() then
			return "deferred"
		end
		if nav and nav.FindPath then
			path = nav.FindPath(startNode, tgtNode, pathCostFunction, heuristicCostFunction, abilities)
		else
			path = D3bot.GetBestMeshPathOrNil(startNode, tgtNode, pathCostFunction, heuristicCostFunction, abilities)
		end
	end

	local now = CurTime and CurTime() or 0
	mem.ForceRecomputePath = nil
	if not path then
		mem.NodeOrNil, mem.NextNodeOrNil, mem.RemainingNodes, mem.PathEndPos = nil, nil, {}, nil
		return false
	end
	mem.NextPathRecompute = now + 0.6 + math.random() * 0.4
	self:D3bot_SetPath(path, true)
	return true
end

---Advance path progress along D3bot.NavGraph (works on BOTH D3botNav and SourceNav).
function meta:D3bot_UpdatePathProgress()
	local mem = self.D3bot_Mem
	if not mem then return end
	local nav = getNav()
	local pos = self:GetPos()
	local onLadder = self.GetMoveType and MOVETYPE_LADDER ~= nil and self:GetMoveType() == MOVETYPE_LADDER

	while mem.NextNodeOrNil do
		local nextNode = mem.NextNodeOrNil
		local curNode = mem.NodeOrNil
		local isVerticalTransition = onLadder == true

		if not isVerticalTransition and curNode then
			local linkParams = nil
			if nav and nav.GetLink and nav.GetLinkParams then
				local link = nav.GetLink(nextNode, curNode) or nav.GetLink(curNode, nextNode)
				linkParams = link and nav.GetLinkParams(link) or nil
			elseif curNode.LinkByLinkedNode then
				local link = curNode.LinkByLinkedNode[nextNode]
				linkParams = link and link.Params or nil
			end
			if linkParams and linkParams.Path == "Ladder" then
				isVerticalTransition = true
			else
				local curPos = (nav and nav.GetNodePos and nav.GetNodePos(curNode)) or curNode.Pos
				local nextPos = (nav and nav.GetNodePos and nav.GetNodePos(nextNode)) or nextNode.Pos
				if curPos and nextPos and math.abs(nextPos.z - curPos.z) > 48 then
					isVerticalTransition = true
				end
			end
		end

		local verticalLimit = isVerticalTransition and 24 or 100
		local inside
		if nav and nav.ContainsPos then
			inside = nav.ContainsPos(nextNode, pos, verticalLimit)
		elseif nextNode.GetContains then
			inside = nextNode:GetContains(pos, verticalLimit)
		else
			inside = false
		end

		-- Prevent advancing through a thin solid brush wall into a node on the other side
		if inside and D3bot.IsBrushWallBetween and not (nav and nav.IsSourceNav and nav.IsSourceNav()) then
			local closestPt = (nav and nav.GetClosestPoint and nav.GetClosestPoint(nextNode, pos))
				or (nextNode.GetClosestPointOnArea and nextNode:GetClosestPointOnArea(pos))
				or nextNode.Pos
			if closestPt then
				local wallBlocked, startSolid = D3bot.IsBrushWallBetween(pos.x, pos.y, pos.z, closestPt.x, closestPt.y, closestPt.z)
				if wallBlocked and not startSolid then
					inside = false
				end
			end
		end

		if inside then
			mem.NodeOrNil = nextNode
			mem.NextNodeOrNil = table.remove(mem.RemainingNodes, 1)
		else
			break
		end
	end
end

function meta:D3bot_StorePos()
	self.D3bot_PosList = self.D3bot_PosList or {}
	local posList = self.D3bot_PosList
	table.insert(posList, 1, self:GetPos())
	while #posList > 30 do
		table.remove(posList)
	end
end

---Returns if and how a bot may be stuck (minorStuck, majorStuck).
function meta:D3bot_CheckStuck()
	local mem = self.D3bot_Mem
	if not mem then return false, false end
	local now = CurTime()
	if not mem.NextCheckStuck or mem.NextCheckStuck < now then
		mem.NextCheckStuck = now + 0.9 + math.random() * 0.2
	else
		return false, false
	end

	local posList = self.D3bot_PosList
	if not posList then return false, false end

	local pos_1, pos_2, pos_10 = posList[1], posList[2], posList[10]
	local minorStuck = (pos_1 ~= nil and pos_2 ~= nil and pos_1:DistToSqr(pos_2) < 1)
	local preMajorStuck = (pos_1 ~= nil and pos_10 ~= nil and pos_1:DistToSqr(pos_10) < 300 * 300)
	local majorStuck = false

	if preMajorStuck and (not self.D3bot_LastDamage or self.D3bot_LastDamage < now - 5) then
		mem.MajorStuckCounter = (mem.MajorStuckCounter or 0) + 1
		if mem.MajorStuckCounter > 15 then
			majorStuck = true
			mem.MajorStuckCounter = nil
		end
	else
		mem.MajorStuckCounter = nil
	end

	return minorStuck, majorStuck
end
