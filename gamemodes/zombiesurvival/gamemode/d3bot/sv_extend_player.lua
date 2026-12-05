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
	if not mem.CanSeeTargetCache or mem.CanSeeTargetCache.ValidUntil < now then
		mem.CanSeeTargetCache = {
			ValidUntil = now + 0.9 + math.random() * 0.2,
			Result = self:D3bot_CanSeeTarget(fraction, target),
		}
	end
	return mem.CanSeeTargetCache.Result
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

	local traceData = {
		filter = self,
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

	local bestEnt, bestPos, bestDistSqr = nil, nil, math.huge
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
				if d2 < bestDistSqr then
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

	-- Compact forward hull fallback to catch thin planks / diagonal slats
	local hullTr = util.TraceHull({
		start = lowStart,
		endpos = lowStart + fwd * reach,
		mins = Vector(-12, -12, -8),
		maxs = Vector(12, 12, 28),
		filter = self,
		mask = MASK_SOLID,
		ignoreworld = true,
	})
	if hullTr.Hit and IsValid(hullTr.Entity) and isBarricadeOrBreakableTarget(hullTr.Entity, wc) then
		if hullTr.Entity:GetClass() == "prop_creepernest" then
			return hullTr.Entity, hullTr.HitPos
		end
		return hullTr.Entity, hullTr.HitPos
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

function meta:D3bot_ShouldRecomputePath()
	local mem = self.D3bot_Mem
	if not mem then return false end
	if mem.ForceRecomputePath then return true end
	if not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) and not mem.NodeOrNil then
		return true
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
	if mem.TgtOrNil and mem.PathTarget ~= mem.TgtOrNil then return true end

	local endPos = mem.PathEndPos or self:D3bot_CurrentPathEndPos()
	local targetPos = (IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or mem.PosTgtOrNil
	if endPos and targetPos and endPos:DistToSqr(targetPos) > 400 * 400 then
		return true
	end
	return false
end

---Recompute path to target using unified D3bot.NavGraph (works on BOTH D3botNav and SourceNav).
function meta:D3bot_UpdatePath(pathCostFunction, heuristicCostFunction)
	local mem = self.D3bot_Mem
	if not mem then return end
	if not IsValid(mem.TgtOrNil) and not mem.PosTgtOrNil and not mem.NodeTgtOrNil then return end

	local nav = getNav()
	local startNode, tgtNode
	if nav and nav.GetNearestNode then
		startNode = nav.GetNearestNode(self:GetPos())
		tgtNode = mem.NodeTgtOrNil or nav.GetNearestNode(IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos() or mem.PosTgtOrNil)
	else
		local mapNavMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
		if not mapNavMesh then return end
		startNode = mapNavMesh:GetNearestNodeOrNil(self:GetPos())
		tgtNode = mem.NodeTgtOrNil or mapNavMesh:GetNearestNodeOrNil(IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos() or mem.PosTgtOrNil)
	end

	mem.TgtNodeOrNil = tgtNode
	if not startNode or not tgtNode then return end

	local abilities = {
		Walk = true,
		Jump = mem.CrouchJumpHeight or 70,
		Height = mem.CrouchHeight or 36,
		Width = mem.HullWidth or 32,
		Crab = mem.IsCrab == true,
	}
	local weapon = self:GetActiveWeapon()
	if IsValid(weapon) then
		if weapon.PounceVelocity then abilities.Pounce = true end
		if weapon.GetClimbing then abilities.Climb = true end
	end

	local path
	if nav and nav.FindPath then
		path = nav.FindPath(startNode, tgtNode, pathCostFunction, heuristicCostFunction, abilities)
	else
		path = D3bot.GetBestMeshPathOrNil(startNode, tgtNode, pathCostFunction, heuristicCostFunction, abilities)
	end

	mem.ForceRecomputePath = nil
	if not path then
		mem.NodeOrNil, mem.NextNodeOrNil, mem.RemainingNodes, mem.PathEndPos = nil, nil, {}, nil
		return
	end
	self:D3bot_SetPath(path, true)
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
