local mathAbs = math.abs
local mathAtan = math.atan
local mathAtan2 = math.atan2
local mathCos = math.cos
local mathSin = math.sin
local mathSqrt = math.sqrt
local mathMax = math.max

function D3bot.GetTrajectories2DParams(g, initVel, distZ, distRad)
	local trajectories = {}
	if not g or g <= 0 or not initVel or initVel <= 0 then
		return trajectories
	end

	-- Guard vertical / near-zero horizontal distance against division by zero.
	if mathAbs(distRad) < 1e-4 then
		if distZ > 0 then
			local radixZ = initVel * initVel - 2 * g * distZ
			if radixZ < 0 then return trajectories end
			local sqrtR = mathSqrt(radixZ)
			local pitch = math.pi * 0.5
			local t1 = (initVel - sqrtR) / g
			if t1 >= 0 then
				trajectories[#trajectories + 1] = { g = g, initVel = initVel, pitch = pitch, t1 = t1 }
			end
			if radixZ > 0 then
				local t2 = (initVel + sqrtR) / g
				if t2 >= 0 then
					trajectories[#trajectories + 1] = { g = g, initVel = initVel, pitch = pitch, t1 = t2 }
				end
			end
		else
			local pitch = -math.pi * 0.5
			local radixZ = initVel * initVel - 2 * g * distZ
			local t1 = (-initVel + mathSqrt(mathMax(radixZ, 0))) / g
			trajectories[#trajectories + 1] = { g = g, initVel = initVel, pitch = pitch, t1 = mathMax(t1, 0) }
		end
		return trajectories
	end

	local vel2 = initVel * initVel
	local vel4 = vel2 * vel2
	local radix = vel4 - g * (g * distRad * distRad + 2 * distZ * vel2)
	if radix < 0 then return trajectories end

	local sqrtRadix = mathSqrt(radix)
	local denom = g * distRad

	local pitch1 = mathAtan((vel2 - sqrtRadix) / denom)
	local cos1 = mathCos(pitch1)
	local t1 = mathAbs(cos1) > 1e-6 and (distRad / (initVel * cos1)) or 0
	trajectories[#trajectories + 1] = { g = g, initVel = initVel, pitch = pitch1, t1 = t1 }

	if radix > 0 then
		local pitch2 = mathAtan((vel2 + sqrtRadix) / denom)
		local cos2 = mathCos(pitch2)
		local t2 = mathAbs(cos2) > 1e-6 and (distRad / (initVel * cos2)) or 0
		trajectories[#trajectories + 1] = { g = g, initVel = initVel, pitch = pitch2, t1 = t2 }
	end

	return trajectories
end

---Calculates player jump heights based on the Source SDK 2013 gamemovement.cpp logic.
---@param jumpPower number The initial jump velocity.
---@param gravAcceleration number The gravitational acceleration.
---@param isCrouching boolean When true, we will jump while crouching.
---@return number height The resulting jump height in source units.
function D3bot.CalculateJumpHeight(jumpPower, gravAcceleration, isCrouching)
	local tickInterval = (engine and engine.TickInterval and engine.TickInterval()) or 0.015
	if tickInterval <= 0 then tickInterval = 0.015 end
	local tickRate = 1 / tickInterval
	local integratedAcceleration = mathAbs(gravAcceleration / tickRate)

	local vel, height = -integratedAcceleration / 2, 0
	if isCrouching then
		vel = jumpPower
	else
		vel = vel + jumpPower
	end
	vel = vel - integratedAcceleration / 2

	if vel > 10000 then return 0 end
	if integratedAcceleration <= 0 then return 0 end

	while vel > 0 do
		height = height + vel / tickRate
		vel = vel - integratedAcceleration
	end

	return height
end

function D3bot.GetTrajectory2DPoints(trajectory, segments)
	segments = (segments and segments > 0) and segments or 1
	local points = {}
	local cosPitch, sinPitch = mathCos(trajectory.pitch), mathSin(trajectory.pitch)
	local vel = trajectory.initVel
	local halfG = trajectory.g / 2
	local t1 = trajectory.t1
	for i = 0, segments, 1 do
		local t = t1 * i / segments
		points[i + 1] = Vector(cosPitch * vel * t, 0, sinPitch * vel * t - halfG * t * t)
	end
	trajectory.points = points

	return trajectory
end

function D3bot.GetTrajectories(initVel, r0, r1, segments)
	local g = 600
	if physenv and physenv.GetGravity then
		local gravVec = physenv.GetGravity()
		if gravVec and gravVec.z and gravVec.z ~= 0 then
			g = mathAbs(gravVec.z)
		end
	end

	local dx = r1.x - r0.x
	local dy = r1.y - r0.y
	local distZ = r1.z - r0.z
	local distRad = mathSqrt(dx * dx + dy * dy)
	local yaw = mathAtan2(dy, dx)

	local yawCos, yawSin = mathCos(yaw), mathSin(yaw)
	local r0X, r0Y, r0Z = r0.x, r0.y, r0.z

	local trajectories = D3bot.GetTrajectories2DParams(g, initVel, distZ, distRad)
	for _, trajectory in ipairs(trajectories) do
		trajectory.yaw = yaw
		D3bot.GetTrajectory2DPoints(trajectory, segments)
		for _, point in ipairs(trajectory.points) do
			local x = point.x
			point.x = x * yawCos + r0X
			point.y = x * yawSin + r0Y
			point.z = point.z + r0Z
		end
	end

	return trajectories
end

-- Remove spectating, meshing and dead players without Query wrapper allocations.
function D3bot.RemoveObsDeadTgts(tgts)
	local result = {}
	if not tgts then return result end
	local obsNone = OBS_MODE_NONE or 0
	local flNoTarget = FL_NOTARGET or 65536
	for _, v in ipairs(tgts) do
		if IsValid(v)
			and v:GetObserverMode() == obsNone
			and not v:IsFlagSet(flNoTarget)
			and v:Alive() then
			result[#result + 1] = v
		end
	end
	return result
end

D3bot.NodeBlocking = {
	mins = Vector(-1, -1, -1),
	maxs = Vector(1, 1, 1),
	classes = {
		func_breakable = true,
		prop_physics = true,
		prop_dynamic = true,
		prop_door_rotating = true,
		func_door = true,
		func_physbox = true,
		func_physbox_multiplayer = true,
		func_movelinear = true,
	},
}

D3bot.NodeBlockingMap = {
	mins = Vector(-1, -1, -1),
	maxs = Vector(1, 1, 1),
	classes = {
		func_breakable = true,
		prop_dynamic = true,
		prop_door_rotating = true,
		func_door = true,
		func_movelinear = true,
	},
}

---@param nodeParams table
---@param nodePos GVector
---@param wave number
---@return boolean
function D3bot.IsNavMeshNodeBlocked(nodeParams, nodePos, wave)
	if not nodeParams then return false end
	local nodeBlocking = D3bot.NodeBlocking
	local nodeBlockingMap = D3bot.NodeBlockingMap
	if not nodeBlocking or not nodeBlockingMap then return false end

	if nodeParams.Condition == "Unblocked" then
		local foundEnts = ents.FindInBox(nodePos + nodeBlocking.mins, nodePos + nodeBlocking.maxs)
		for _, ent in ipairs(foundEnts) do
			if nodeBlocking.classes[ent:GetClass()] then return true end
		end
	elseif nodeParams.Condition == "Blocked" then
		local foundEnts = ents.FindInBox(nodePos + nodeBlocking.mins, nodePos + nodeBlocking.maxs)
		local found = false
		for _, ent in ipairs(foundEnts) do
			if nodeBlocking.classes[ent:GetClass()] then
				found = true
				break
			end
		end
		if not found then return true end
	elseif nodeParams.Condition == "MapUnblocked" then
		local foundEnts = ents.FindInBox(nodePos + nodeBlockingMap.mins, nodePos + nodeBlockingMap.maxs)
		for _, ent in ipairs(foundEnts) do
			if nodeBlockingMap.classes[ent:GetClass()] then return true end
		end
	end

	if nodeParams.BlockEntity then
		local blockRadius = tonumber(nodeParams.BlockRadius)
		if blockRadius then
			for _, ent in ipairs(ents.FindInSphere(nodePos, blockRadius)) do
				if ent:GetClass() == nodeParams.BlockEntity then
					return true
				end
			end
		end
	end

	local beforeWave = tonumber(nodeParams.BlockBeforeWave)
	if beforeWave and wave and wave < beforeWave then
		return true
	end
	local afterWave = tonumber(nodeParams.BlockAfterWave)
	if afterWave and wave and wave > afterWave then
		return true
	end

	return false
end

---Calculates a breadth-first falloff on the given nodes using a true FIFO queue and visited set.
---@param startNode D3NavmeshNode|nil
---@param iterations integer
---@param startValue number
---@param falloff number
---@param nodes table<D3NavmeshNode, number>|nil
---@return table<D3NavmeshNode, number>
function D3bot.NeighbourNodeFalloff(startNode, iterations, startValue, falloff, nodes)
	nodes = nodes or {}
	if not startNode then return nodes end

	iterations = iterations or 0
	startValue = startValue or 0
	falloff = falloff or 0.5

	local visited = { [startNode] = true }
	local queueNodes = { startNode }
	local queueVals = { startValue }
	local head, tail = 1, 1

	nodes[startNode] = (nodes[startNode] or 0) + startValue

	while head <= tail and iterations > 0 do
		local node = queueNodes[head]
		local val = queueVals[head]
		head = head + 1
		iterations = iterations - 1

		local nextVal = val * falloff
		local linkMap = node.LinkByLinkedNode
		if linkMap then
			for linkedNode in pairs(linkMap) do
				if not visited[linkedNode] then
					visited[linkedNode] = true
					nodes[linkedNode] = (nodes[linkedNode] or 0) + nextVal
					tail = tail + 1
					queueNodes[tail] = linkedNode
					queueVals[tail] = nextVal
				end
			end
		elseif D3bot.NavGraph and D3bot.NavGraph.GetNeighbors then
			for _, edge in ipairs(D3bot.NavGraph.GetNeighbors(node)) do
				local linkedNode = edge.node
				if linkedNode and not visited[linkedNode] then
					visited[linkedNode] = true
					nodes[linkedNode] = (nodes[linkedNode] or 0) + nextVal
					tail = tail + 1
					queueNodes[tail] = linkedNode
					queueVals[tail] = nextVal
				end
			end
		end
	end

	return nodes
end

local cachedBots = nil
local cachedBotsTick = -1

---Returns all players controlled by D3bot, memoized per CurTime() tick.
---@return GPlayer[]
function D3bot.GetBots()
	local now = CurTime and CurTime() or -1
	if cachedBots and now >= 0 and cachedBotsTick == now then
		local valid = true
		for i = 1, #cachedBots do
			local b = cachedBots[i]
			if not IsValid(b) or not b.D3bot_Mem then
				valid = false
				break
			end
		end
		if valid then
			return cachedBots
		end
	end

	local bots = {}
	for _, v in ipairs(player.GetAll()) do
		if IsValid(v) and v.D3bot_Mem then
			bots[#bots + 1] = v
		end
	end
	cachedBots = bots
	cachedBotsTick = now
	return bots
end

function D3bot.InvalidateBotCache()
	cachedBots = nil
	cachedBotsTick = -1
end
