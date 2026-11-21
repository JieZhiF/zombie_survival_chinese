-- ============================================================================
-- sv_zs_utilities.lua — DEbot v2 Shared ZS Utility Facade
-- Delegates to WorldCache, FlowField, ClassTraits, Director, and NavGraph
-- while preserving 100% backwards compatibility for all D3bot.ZS.* functions.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.ZS = D3bot.ZS or {}
D3bot.ZS.SmartSpawn = D3bot.ZS.SmartSpawn or {}
if D3bot.ZS.SmartSpawn.Enabled == nil then D3bot.ZS.SmartSpawn.Enabled = true end
if D3bot.ZS.SmartSpawn.Debug == nil then D3bot.ZS.SmartSpawn.Debug = false end
D3bot.ZS.SmartSpawn.NestChance = D3bot.ZS.SmartSpawn.NestChance or 0.5
D3bot.ZS.SmartSpawn.SpawnPointChance = D3bot.ZS.SmartSpawn.SpawnPointChance or 0.5

local function getWC()
	return D3bot.WorldCache
end

local function getDir()
	return D3bot.Director
end

local function getCT()
	return D3bot.ClassTraits
end

local function getNav()
	return D3bot.NavGraph
end

---Check if a human player is a valid target (alive, not spectating, not flagged).
---@param pl GPlayer
---@return boolean
function D3bot.ZS.IsValidHumanTarget(pl)
	if not IsValid(pl) then return false end
	if not pl:Alive() then return false end
	if pl:GetObserverMode() ~= OBS_MODE_NONE then return false end
	if pl:IsFlagSet(FL_NOTARGET) then return false end
	return true
end

---Check if a creeper nest belongs to bot (supports GetNestOwner, SteamID64, and UniqueID).
---@param nest GEntity
---@param bot GPlayer
---@return boolean
function D3bot.ZS.IsNestOwnedBy(nest, bot)
	local dir = getDir()
	if dir and dir.IsNestOwnedBy then
		return dir.IsNestOwnedBy(nest, bot)
	end
	if not IsValid(nest) or not IsValid(bot) then return false end
	if nest.GetNestOwner and nest:GetNestOwner() == bot then return true end
	if nest.OwnerUID ~= nil then
		if bot.SteamID64 and nest.OwnerUID == bot:SteamID64() then return true end
		if bot.UniqueID and nest.OwnerUID == bot:UniqueID() then return true end
	end
	return false
end

---Safe wrapper for sigil corruption check.
---@param sigil GEntity
---@return boolean corrupted
---@return boolean exists
function D3bot.ZS.IsSigilCorrupted(sigil)
	if not IsValid(sigil) then return false, false end
	if sigil.GetSigilCorrupted then
		return sigil:GetSigilCorrupted() == true, true
	end
	return false, true
end

---Check if sigils exist in this gamemode.
---@return boolean
function D3bot.ZS.SigilsExist()
	local wc = getWC()
	if wc then return #wc.GetSigils(false) > 0 end
	return #ents.FindByClass("prop_obj_sigil") > 0
end

---Check if any sigil is corrupted (green).
---@return boolean
function D3bot.ZS.AnySigilCorrupted()
	local wc = getWC()
	local sigils = wc and wc.GetSigils(false) or ents.FindByClass("prop_obj_sigil")
	for i = 1, #sigils do
		local corrupted = D3bot.ZS.IsSigilCorrupted(sigils[i])
		if corrupted then return true end
	end
	return false
end

---Get the closest valid human to a position.
---@param pos GVector
---@return GPlayer|nil
---@return number
function D3bot.ZS.GetClosestHuman(pos)
	local closestHuman = nil
	local closestDistSqr = math.huge
	local wc = getWC()
	local humans = wc and wc.GetHumans() or team.GetPlayers(TEAM_HUMAN)
	for i = 1, #humans do
		local pl = humans[i]
		if D3bot.ZS.IsValidHumanTarget(pl) then
			local d2 = pl:GetPos():DistToSqr(pos)
			if d2 < closestDistSqr then
				closestDistSqr = d2
				closestHuman = pl
			end
		end
	end
	if closestHuman then
		return closestHuman, math.sqrt(closestDistSqr)
	end
	return nil, math.huge
end

---Find humans near a specific position, sorted by distance.
---@param pos GVector
---@param maxDist number|nil
---@return table[]
function D3bot.ZS.FindHumansNearPosition(pos, maxDist)
	maxDist = maxDist or 2000
	local maxDistSqr = maxDist * maxDist
	local result = {}
	local wc = getWC()
	local humans = wc and wc.GetHumans() or team.GetPlayers(TEAM_HUMAN)
	for i = 1, #humans do
		local ply = humans[i]
		if D3bot.ZS.IsValidHumanTarget(ply) then
			local d2 = pos:DistToSqr(ply:GetPos())
			if d2 < maxDistSqr then
				result[#result + 1] = { ply = ply, distSqr = d2 }
			end
		end
	end
	table.sort(result, function(a, b) return a.distSqr < b.distSqr end)
	return result
end

---Get the Flesh Creeper class index.
---@return number|nil
function D3bot.ZS.GetFleshCreeperIndex()
	local ct = getCT()
	if ct and ct.GetFleshCreeperIndex then
		return ct.GetFleshCreeperIndex()
	end
	if GAMEMODE and GAMEMODE.ZombieClasses then
		for _, cls in pairs(GAMEMODE.ZombieClasses) do
			if type(cls) == "table" and cls.Name == "Flesh Creeper" then
				return cls.Index
			end
		end
	end
	return nil
end

---Get all unlocked regular zombie classes for the current wave (NO bosses).
---@return table[]
function D3bot.ZS.GetUnlockedZombieClasses()
	local ct = getCT()
	if ct and ct.GetUnlockedRegularClasses then
		return ct.GetUnlockedRegularClasses(false)
	end
	return {}
end

---Get zombie spawn point positions.
---@return GVector[]
function D3bot.ZS.GetZombieSpawnPoints()
	local out = {}
	local wc = getWC()
	local spawns = wc and wc.GetZombieSpawns() or {}
	for i = 1, #spawns do
		local ent = spawns[i]
		if IsValid(ent) then
			out[#out + 1] = ent:GetPos()
		end
	end
	return out
end

---Find all cached barricades within maxDistance of pos, sorted by distance.
---@param pos GVector
---@param maxDistance number|nil
---@return table[]
function D3bot.ZS.FindBarricadesNearPosition(pos, maxDistance)
	maxDistance = maxDistance or 1000
	local maxDistSqr = maxDistance * maxDistance
	local out = {}
	local wc = getWC()
	local barricades = wc and wc.GetBarricades() or {}
	for i = 1, #barricades do
		local ent = barricades[i]
		if IsValid(ent) then
			local entPos = ent:GetPos()
			local d2 = entPos:DistToSqr(pos)
			if d2 < maxDistSqr then
				out[#out + 1] = { ent = ent, pos = entPos, dist = math.sqrt(d2) }
			end
		end
	end
	table.sort(out, function(a, b) return a.dist < b.dist end)
	return out
end

---Find the nearest barricade to pos within maxDistance.
---@param pos GVector
---@param maxDistance number|nil
---@return GEntity|nil
---@return number
function D3bot.ZS.FindNearestBarricade(pos, maxDistance)
	local wc = getWC()
	if wc then
		return wc.FindNearestBarricade(pos, maxDistance or 1000)
	end
	return nil, math.huge
end

---Check if path between two positions is blocked by a barricade.
---@param startPos GVector
---@param endPos GVector
---@return GEntity|nil
---@return GVector|nil
function D3bot.ZS.IsPathBlockedByBarricade(startPos, endPos)
	local wc = getWC()
	local players = wc and wc.GetPlayers() or player.GetAll()

	local tr = util.TraceLine({
		start = startPos + Vector(0, 0, 40),
		endpos = endPos + Vector(0, 0, 40),
		filter = players,
		mask = MASK_SOLID,
	})
	if tr.Hit and IsValid(tr.Entity) and wc and wc.IsBarricadeEntity(tr.Entity) then
		return tr.Entity, tr.HitPos
	end

	local hullTr = util.TraceHull({
		start = startPos + Vector(0, 0, 36),
		endpos = endPos + Vector(0, 0, 36),
		mins = Vector(-16, -16, -32),
		maxs = Vector(16, 16, 32),
		filter = players,
		mask = MASK_SOLID,
	})
	if hullTr.Hit and IsValid(hullTr.Entity) and wc and wc.IsBarricadeEntity(hullTr.Entity) then
		return hullTr.Entity, hullTr.HitPos
	end

	return nil, nil
end

---Check if position is near any barricade.
---@param pos GVector
---@param distance number
---@return boolean
function D3bot.ZS.IsNearBarricade(pos, distance)
	local wc = getWC()
	if wc then return wc.IsNearBarricade(pos, distance) end
	return false
end

---Check if position is near an unnailed physics prop.
---@param pos GVector
---@param distance number
---@return boolean
function D3bot.ZS.IsNearUnnailedProp(pos, distance)
	local wc = getWC()
	if wc then return wc.IsNearUnnailedProp(pos, distance) end
	return false
end

---Check if position is near zombie spawn points.
---@param pos GVector
---@param distance number|nil
---@return boolean
function D3bot.ZS.IsNearZombieSpawn(pos, distance)
	distance = distance or 500
	local distSqr = distance * distance
	local wc = getWC()
	local spawns = wc and wc.GetZombieSpawns() or {}
	for i = 1, #spawns do
		local ent = spawns[i]
		if IsValid(ent) and ent:GetPos():DistToSqr(pos) < distSqr then
			return true
		end
	end
	return false
end

---Check if position is near active gas spawners.
---@param pos GVector
---@param distance number|nil
---@return boolean
function D3bot.ZS.IsNearGas(pos, distance)
	distance = distance or 300
	local distSqr = distance * distance
	local wc = getWC()
	local gases = wc and wc.GetGasSpawners() or {}
	for i = 1, #gases do
		local ent = gases[i]
		if IsValid(ent) and ent:GetPos():DistToSqr(pos) < distSqr then
			return true
		end
	end
	return false
end

---Check if position is hidden from nearby humans by world geometry.
---@param pos GVector
---@param checkDist number|nil
---@return boolean
function D3bot.ZS.IsHiddenFromHumans(pos, checkDist)
	checkDist = checkDist or 1500
	local checkDistSqr = checkDist * checkDist
	local traceHeight = Vector(0, 0, 40)
	local wc = getWC()
	local humans = wc and wc.GetHumans() or team.GetPlayers(TEAM_HUMAN)

	for i = 1, #humans do
		local pl = humans[i]
		if D3bot.ZS.IsValidHumanTarget(pl) then
			local humanPos = pl:GetPos()
			if humanPos:DistToSqr(pos) < checkDistSqr then
				local tr = util.TraceLine({
					start = humanPos + Vector(0, 0, 64),
					endpos = pos + traceHeight,
					mask = MASK_SOLID_BRUSHONLY,
				})
				if not tr.Hit or tr.Fraction > 0.95 then
					return false
				end
			end
		end
	end
	return true
end

---Count all built nests globally.
---@return integer
function D3bot.ZS.CountAllBuiltNests()
	local wc = getWC()
	if wc then return #wc.GetNests(true) end
	return 0
end

---Count bot's own built nests (uses fixed ownership matching).
---@param bot GPlayer
---@return integer
function D3bot.ZS.CountOwnBuiltNests(bot)
	local wc = getWC()
	local nests = wc and wc.GetNests(true) or {}
	local count = 0
	for i = 1, #nests do
		if D3bot.ZS.IsNestOwnedBy(nests[i], bot) then
			count = count + 1
		end
	end
	return count
end

---Find the nearest built nest to pos.
---@param pos GVector
---@return GEntity|nil
---@return number
function D3bot.ZS.FindNearestBuiltNest(pos)
	local wc = getWC()
	if wc then return wc.FindNearestNest(pos, true) end
	return nil, math.huge
end

---Find uncorrupted (blue) sigils, optionally sorted by distance to pos.
---@param pos GVector|nil
---@return table[]
function D3bot.ZS.FindUncorruptedSigils(pos)
	local out = {}
	local wc = getWC()
	local sigils = wc and wc.GetSigils(true) or {}
	for i = 1, #sigils do
		local sigil = sigils[i]
		if IsValid(sigil) then
			local d2 = pos and pos:DistToSqr(sigil:GetPos()) or 0
			out[#out + 1] = { sigil = sigil, distSqr = d2 }
		end
	end
	if pos then
		table.sort(out, function(a, b) return a.distSqr < b.distSqr end)
	end
	return out
end

---Find the nearest sigil (corrupted or not) to pos.
---@param pos GVector
---@return GEntity|nil
---@return number
function D3bot.ZS.FindNearestSigil(pos)
	local wc = getWC()
	if wc then return wc.FindNearestSigil(pos, false) end
	return nil, math.huge
end

---Check if a prop should be ignored (unnailed clutter props).
---@param ent GEntity
---@return boolean
function D3bot.ZS.IsIgnorableProp(ent)
	if not IsValid(ent) then return false end
	local wc = getWC()
	if wc and wc.IsBarricadeEntity(ent) then return false end
	local cls = ent:GetClass()
	if cls == "prop_physics" or cls == "prop_physics_multiplayer" then
		return true
	end
	return false
end

---Check if pos lies close to a direct walking corridor between humans/spawns and sigils.
---@param pos GVector
---@param pathWidth number|nil
---@return boolean
function D3bot.ZS.IsNearHumanPath(pos, pathWidth)
	pathWidth = pathWidth or 200
	local wc = getWC()
	local humans = wc and wc.GetHumans() or {}
	local hSpawns = wc and wc.GetHumanSpawns() or {}
	local sigils = wc and wc.GetSigils(false) or {}

	local humanPositions = {}
	for i = 1, #humans do
		if IsValid(humans[i]) then
			humanPositions[#humanPositions + 1] = humans[i]:GetPos()
		end
	end
	for i = 1, #hSpawns do
		if IsValid(hSpawns[i]) then
			humanPositions[#humanPositions + 1] = hSpawns[i]:GetPos()
		end
	end
	if #humanPositions < 2 then return false end

	local function isNearSegment(a, b)
		local dir = b - a
		local len = dir:Length()
		if len < 100 then return false end
		dir = dir / len
		local proj = (pos - a):Dot(dir)
		if proj > 0 and proj < len then
			local projected = a + dir * proj
			if pos:Distance(projected) < pathWidth and math.abs(pos.z - projected.z) < 100 then
				return true
			end
		end
		return false
	end

	if #sigils > 0 then
		for i = 1, #sigils do
			local sigil = sigils[i]
			if IsValid(sigil) then
				local sPos = sigil:GetPos()
				for j = 1, #humanPositions do
					if isNearSegment(humanPositions[j], sPos) then
						return true
					end
				end
			end
		end
	else
		local limit = math.min(#humanPositions, 12)
		for i = 1, limit - 1 do
			for j = i + 1, limit do
				if isNearSegment(humanPositions[i], humanPositions[j]) then
					return true
				end
			end
		end
	end
	return false
end

---Count current alive Flesh Creeper bots.
---@return integer
function D3bot.ZS.CountFleshCreeperBots()
	local dir = getDir()
	if dir and dir.GetFleshCreeperBots then
		return #dir.GetFleshCreeperBots()
	end
	return 0
end

---Check if another bot may become Flesh Creeper.
---@param maxFleshCreepers number|nil
---@return boolean
function D3bot.ZS.CanBecomeFleshCreeper(maxFleshCreepers)
	local limit = maxFleshCreepers or 2
	local fcHandler = D3bot.Handlers and D3bot.Handlers.Undead_Fleshcreeper
	if not maxFleshCreepers and fcHandler and fcHandler.MaxFleshCreeperBots then
		limit = fcHandler.MaxFleshCreeperBots
	end
	return D3bot.ZS.CountFleshCreeperBots() < limit
end

---Check if bot owns any nest (built or unbuilt).
---@param bot GPlayer
---@return boolean
function D3bot.ZS.HasAnyNests(bot)
	local wc = getWC()
	local nests = wc and wc.GetNests(false) or {}
	for i = 1, #nests do
		if D3bot.ZS.IsNestOwnedBy(nests[i], bot) then
			return true
		end
	end
	return false
end

---Calculate walkable navmesh path distance between startPos and endPos.
---Works seamlessly with BOTH D3botNav and SourceNav via D3bot.NavGraph.
---@param startPos GVector
---@param endPos GVector
---@param abilities table|nil
---@return number|nil
function D3bot.ZS.GetPathDistance(startPos, endPos, abilities)
	if not startPos or not endPos then return nil end

	local nav = getNav()
	if nav and nav.GetNearestNode and nav.FindPath then
		local startNode = nav.GetNearestNode(startPos)
		local endNode = nav.GetNearestNode(endPos)
		if not startNode or not endNode then return nil end
		if startNode == endNode then
			return startPos:Distance(endPos)
		end

		abilities = abilities or { Walk = true, Jump = 70, Height = 36, Width = 32, Crab = false }
		local path = nav.FindPath(startNode, endNode, nil, nil, abilities)
		if not path or #path < 2 then return nil end

		local totalDist = startPos:Distance(nav.GetNodePos(path[1]))
		for i = 1, #path - 1 do
			totalDist = totalDist + nav.GetNodePos(path[i]):Distance(nav.GetNodePos(path[i + 1]))
		end
		totalDist = totalDist + nav.GetNodePos(path[#path]):Distance(endPos)
		return totalDist
	end

	-- Legacy fallback if NavGraph not yet loaded
	local mapNavMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if not mapNavMesh then return nil end
	local startNode = mapNavMesh:GetNearestNodeOrNil(startPos)
	local endNode = mapNavMesh:GetNearestNodeOrNil(endPos)
	if not startNode or not endNode then return nil end
	if startNode == endNode then return startPos:Distance(endPos) end
	local path = D3bot.GetBestMeshPathOrNil(startNode, endNode, nil, nil, abilities or { Walk = true, Jump = 70, Height = 36, Width = 32 })
	if not path or #path < 2 then return nil end
	local totalDist = startPos:Distance(path[1].Pos)
	for i = 1, #path - 1 do
		totalDist = totalDist + path[i].Pos:Distance(path[i + 1].Pos)
	end
	return totalDist + path[#path].Pos:Distance(endPos)
end

---Find the spawn point from a list closest to humans (O(S) via FlowField with Euclidean fallback).
---@param spawnPoints table
---@param humans table
---@return GEntity|nil
---@return number
function D3bot.ZS.FindBestSpawnByPathDistance(spawnPoints, humans)
	local dir = getDir()
	local bestSpawn = nil
	local bestDist = math.huge
	for i = 1, #spawnPoints do
		local spawn = spawnPoints[i]
		if IsValid(spawn) then
			local dist = dir and dir.EstimateSpawnDist(spawn:GetPos(), "humans", humans or {}) or math.huge
			if dist < bestDist then
				bestDist = dist
				bestSpawn = spawn
			end
		end
	end
	return bestSpawn, bestDist
end

---Get any corrupted (green) sigil entity.
---@return GEntity|nil
function D3bot.ZS.GetCorruptedSigil()
	local wc = getWC()
	local sigils = wc and wc.GetSigils(false) or {}
	for i = 1, #sigils do
		local sigil = sigils[i]
		if IsValid(sigil) and D3bot.ZS.IsSigilCorrupted(sigil) then
			return sigil
		end
	end
	return nil
end

---Check if any uncorrupted (blue) sigil exists.
---@return boolean
function D3bot.ZS.HasUncorruptedSigil()
	local wc = getWC()
	if wc then return #wc.GetSigils(true) > 0 end
	return false
end

---Check if any humans are near a specific sigil.
---@param sigil GEntity
---@param distance number|nil
---@return boolean
function D3bot.ZS.AreHumansNearSigil(sigil, distance)
	if not IsValid(sigil) then return false end
	distance = distance or 2000
	local distSqr = distance * distance
	local sigilPos = sigil:GetPos()
	local wc = getWC()
	local humans = wc and wc.GetHumans() or {}
	for i = 1, #humans do
		local pl = humans[i]
		if IsValid(pl) and pl:GetPos():DistToSqr(sigilPos) < distSqr then
			return true
		end
	end
	return false
end

---Check if any humans are near any blue (uncorrupted) sigil.
---@param distance number|nil
---@return boolean
function D3bot.ZS.AreHumansNearAnyBlueSigil(distance)
	local wc = getWC()
	local sigils = wc and wc.GetSigils(true) or {}
	for i = 1, #sigils do
		if D3bot.ZS.AreHumansNearSigil(sigils[i], distance) then
			return true
		end
	end
	return false
end

---Check if pos is too close to any nest (using ZS's SkewedDistance 1.5 when available).
---@param pos GVector
---@param minDist number|nil
---@return boolean
---@return GEntity|nil
function D3bot.ZS.IsTooCloseToNest(pos, minDist)
	minDist = minDist or (GAMEMODE and GAMEMODE.CreeperNestDistBuildNest) or 192
	local wc = getWC()
	local nests = wc and wc.GetNests(false) or {}
	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) then
			local nestPos = nest:GetPos()
			local dist = (util and util.SkewedDistance) and util.SkewedDistance(nestPos, pos, 1.5)
				or math.sqrt((pos.x - nestPos.x) ^ 2 + (pos.y - nestPos.y) ^ 2)
			if dist <= minDist then
				return true, nest
			end
		end
	end
	return false, nil
end

---Check if a position has a clear, flat world floor suitable for nest placement.
---@param pos GVector
---@return boolean
---@return GVector|nil
function D3bot.ZS.HasClearFloor(pos)
	local trDown = util.TraceLine({
		start = pos + Vector(0, 0, 50),
		endpos = pos - Vector(0, 0, 50),
		mask = MASK_SOLID_BRUSHONLY,
	})
	if not trDown.Hit or not trDown.HitWorld or trDown.HitSky then
		return false, nil
	end
	if trDown.HitNormal.z < 0.75 then
		return false, nil
	end
	local groundPos = trDown.HitPos + Vector(0, 0, 4)
	local hullTrace = util.TraceHull({
		start = groundPos,
		endpos = groundPos,
		mins = Vector(-20, -20, 0),
		maxs = Vector(20, 20, 40),
		mask = MASK_PLAYERSOLID,
	})
	if hullTrace.Hit and (hullTrace.HitWorld or (IsValid(hullTrace.Entity) and not hullTrace.Entity:IsPlayer())) then
		return false, nil
	end
	return true, groundPos
end

---Get closest built nest near a corrupted sigil.
---@param corruptedSigil GEntity
---@param maxDistance number|nil
---@return GEntity|nil
function D3bot.ZS.GetNestNearCorruptedSigil(corruptedSigil, maxDistance)
	if not IsValid(corruptedSigil) then return nil end
	maxDistance = maxDistance or 1500
	local maxDistSqr = maxDistance * maxDistance
	local sigilPos = corruptedSigil:GetPos()
	local closestNest = nil
	local closestDistSqr = maxDistSqr
	local wc = getWC()
	local nests = wc and wc.GetNests(true) or {}
	for i = 1, #nests do
		local ent = nests[i]
		if IsValid(ent) then
			local d2 = ent:GetPos():DistToSqr(sigilPos)
			if d2 < closestDistSqr then
				closestDistSqr = d2
				closestNest = ent
			end
		end
	end
	return closestNest
end

---Get any built nest.
---@return GEntity|nil
function D3bot.ZS.GetAnyBuiltNest()
	local wc = getWC()
	local nests = wc and wc.GetNests(true) or {}
	return nests[1]
end

---Find humans near a green sigil or isolated from all sigils.
---@param sigilDistance number|nil
---@return GPlayer|nil
---@return string|nil
function D3bot.ZS.FindHumansNearGreenOrIsolated(sigilDistance)
	sigilDistance = sigilDistance or 2000
	local distSqr = sigilDistance * sigilDistance
	local wc = getWC()
	local sigils = wc and wc.GetSigils(false) or {}
	local humans = wc and wc.GetHumans() or {}

	for i = 1, #humans do
		local pl = humans[i]
		if IsValid(pl) then
			local plPos = pl:GetPos()
			local nearAny = false
			local nearGreen = false
			for j = 1, #sigils do
				local sigil = sigils[j]
				if IsValid(sigil) and plPos:DistToSqr(sigil:GetPos()) < distSqr then
					nearAny = true
					if D3bot.ZS.IsSigilCorrupted(sigil) then
						nearGreen = true
					end
				end
			end
			if nearGreen then
				return pl, "green_sigil"
			elseif not nearAny then
				return pl, "isolated"
			end
		end
	end
	return nil, nil
end

---Find a human not covered by any built nest within nestCoverageDistance.
---@param nestCoverageDistance number|nil
---@return GPlayer|nil
---@return string|nil
function D3bot.ZS.FindHumanNotCoveredByNest(nestCoverageDistance)
	nestCoverageDistance = nestCoverageDistance or 2000
	local covDistSqr = nestCoverageDistance * nestCoverageDistance
	local wc = getWC()
	local nests = wc and wc.GetNests(true) or {}
	if #nests == 0 then return nil, nil end

	local sigils = wc and wc.GetSigils(false) or {}
	local humans = wc and wc.GetHumans() or {}
	local sigilDistSqr = 2000 * 2000

	for i = 1, #humans do
		local pl = humans[i]
		if IsValid(pl) then
			local plPos = pl:GetPos()
			local covered = false
			for j = 1, #nests do
				if IsValid(nests[j]) and plPos:DistToSqr(nests[j]:GetPos()) < covDistSqr then
					covered = true
					break
				end
			end
			if not covered then
				local nearGreen = false
				local nearBlue = false
				for j = 1, #sigils do
					local sigil = sigils[j]
					if IsValid(sigil) and plPos:DistToSqr(sigil:GetPos()) < sigilDistSqr then
						if D3bot.ZS.IsSigilCorrupted(sigil) then
							nearGreen = true
						else
							nearBlue = true
						end
					end
				end
				if nearGreen then
					return pl, "green_sigil"
				elseif not nearBlue then
					return pl, "isolated"
				else
					return pl, "blue_uncovered"
				end
			end
		end
	end
	return nil, nil
end

--------------------------------------------------------------------------------
-- SmartSpawn Compatibility Wrappers (delegating to WorldCache & Director)
--------------------------------------------------------------------------------

function D3bot.ZS.GetActiveNests()
	local out = {}
	local wc = getWC()
	local nests = wc and wc.GetNests(true) or {}
	for i = 1, #nests do
		local ent = nests[i]
		if IsValid(ent) then
			out[#out + 1] = { entity = ent, pos = ent:GetPos(), type = "nest" }
		end
	end
	return out
end

function D3bot.ZS.GetZombieSpawnEntities()
	local out = {}
	local wc = getWC()
	local spawns = wc and wc.GetZombieSpawns() or {}
	for i = 1, #spawns do
		local ent = spawns[i]
		if IsValid(ent) then
			out[#out + 1] = { entity = ent, pos = ent:GetPos(), type = "spawn_point" }
		end
	end
	return out
end

function D3bot.ZS.GetZombieGasSpawners()
	local out = {}
	local wc = getWC()
	local gases = wc and wc.GetGasSpawners() or {}
	for i = 1, #gases do
		local ent = gases[i]
		if IsValid(ent) then
			local radius = ent.GetRadius and ent:GetRadius() or 400
			out[#out + 1] = { entity = ent, pos = ent:GetPos(), type = "gas", radius = radius }
		end
	end
	return out
end

function D3bot.ZS.GetGasSpawnerPositions()
	local out = {}
	local gasSpawners = D3bot.ZS.GetZombieGasSpawners()
	for i = 1, #gasSpawners do
		out[#out + 1] = { pos = gasSpawners[i].pos, radius = gasSpawners[i].radius or 400 }
	end
	return out
end

function D3bot.ZS.IsWithinGasCoverage(pos, gasPositions)
	for i = 1, #gasPositions do
		local gas = gasPositions[i]
		local dist = pos:Distance(gas.pos)
		if dist <= (gas.radius or 400) then
			return true, dist
		end
	end
	return false, nil
end

function D3bot.ZS.CalculateGasCoverageScore(pos, gasPositions, humans)
	if not gasPositions or #gasPositions == 0 then return 0 end
	local isInGas = D3bot.ZS.IsWithinGasCoverage(pos, gasPositions)
	if isInGas then return -100 end

	local score = 0
	local nearestGasDist = math.huge
	for i = 1, #gasPositions do
		local dist = pos:Distance(gasPositions[i].pos)
		if dist < nearestGasDist then
			nearestGasDist = dist
		end
	end

	if nearestGasDist >= 500 and nearestGasDist <= 1200 then
		score = score + 75 + math.max(0, 50 - math.abs(nearestGasDist - 800) / 10)
	elseif nearestGasDist > 1200 and nearestGasDist <= 2000 then
		score = score + 25
	elseif nearestGasDist < 500 then
		score = score - 50
	end

	if humans then
		for i = 1, #humans do
			local hData = humans[i]
			local hPos = hData.pos or (IsValid(hData) and hData:GetPos())
			if hPos and not D3bot.ZS.IsWithinGasCoverage(hPos, gasPositions) then
				local distToNest = pos:Distance(hPos)
				if distToNest >= 420 and distToNest <= 1500 then
					score = score + 30
				end
			end
		end
	end

	return score
end

function D3bot.ZS.GetBossSpawnPoints()
	local out = {}
	local wc = getWC()
	local spawns = wc and wc.GetBossSpawns() or {}
	for i = 1, #spawns do
		local ent = spawns[i]
		if IsValid(ent) then
			out[#out + 1] = { entity = ent, pos = ent:GetPos(), type = "boss_spawn" }
		end
	end
	return out
end

function D3bot.ZS.IsBossClass(zombieClassName)
	local ct = getCT()
	if ct and ct.IsBoss then
		return ct.IsBoss(zombieClassName)
	end
	return false
end

---Select optimal spawn point (delegates to O(1) FlowField-backed Director.SelectSmartSpawn).
function D3bot.ZS.SelectSmartSpawn(zombieClass, isBoss, targetBehavior)
	local dir = getDir()
	if dir and dir.SelectSmartSpawn then
		return dir.SelectSmartSpawn(zombieClass, isBoss, targetBehavior)
	end
	return nil, nil, nil, nil
end

--------------------------------------------------------------------------------
-- Admin ConCommands (fixed d3bot_smartspawn_list missing helper & nil fields)
--------------------------------------------------------------------------------

if concommand and concommand.Add then
	concommand.Add("d3bot_smartspawn_test", function(ply)
		if IsValid(ply) and not ply:IsAdmin() then return end
		local entity, pos, spawnType, pathDist = D3bot.ZS.SelectSmartSpawn()
		if pos then
			print("[SmartSpawn TEST] Selected:", spawnType, "at", pos, "dist:", pathDist and math.floor(pathDist) or "N/A")
		else
			print("[SmartSpawn TEST] No valid spawn found")
		end
	end)

	concommand.Add("d3bot_smartspawn_list", function(ply)
		if IsValid(ply) and not ply:IsAdmin() then return end
		local wc = getWC()
		local dir = getDir()
		local humans = wc and wc.GetHumans() or {}

		local function printCategory(title, items)
			print("=== " .. title .. " ===")
			for i = 1, #items do
				local item = items[i]
				local dist = dir and dir.EstimateSpawnDist(item.pos, "humans", humans) or math.huge
				local distStr = (dist and dist < math.huge) and tostring(math.floor(dist)) or "N/A"
				print(string.format("  %d. %s - dist: %s", i, tostring(item.pos), distStr))
			end
		end

		local nests = D3bot.ZS.GetActiveNests()
		local spawns = D3bot.ZS.GetZombieSpawnEntities()
		local gas = D3bot.ZS.GetZombieGasSpawners()
		local bossSpawns = D3bot.ZS.GetBossSpawnPoints()

		printCategory("ZOMBIE NESTS", nests)
		printCategory("ZOMBIE SPAWN POINTS", spawns)
		printCategory("ZOMBIE GAS SPAWNERS", gas)
		printCategory("BOSS SPAWN POINTS", bossSpawns)
		print("=== SUMMARY ===")
		print(string.format("Nests: %d | Spawn Points: %d | Gas: %d | Boss Spawns: %d", #nests, #spawns, #gas, #bossSpawns))
		print("Mode: FlowField O(1) shortest distance (Boss: dedicated boss spawns)")
	end)

	concommand.Add("d3bot_smartspawn_debug", function(ply, _, args)
		if IsValid(ply) and not ply:IsAdmin() then return end
		if args and args[1] then
			D3bot.ZS.SmartSpawn.Debug = tobool(args[1])
		else
			D3bot.ZS.SmartSpawn.Debug = not D3bot.ZS.SmartSpawn.Debug
		end
		print("[SmartSpawn] Debug:", D3bot.ZS.SmartSpawn.Debug and "ENABLED" or "DISABLED")
	end)
end
