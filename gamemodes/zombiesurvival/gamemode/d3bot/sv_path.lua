local mathMax = math.max
local mathHuge = math.huge
local mathFloor = math.floor
local vectorMeta = FindMetaTable("Vector")
local Distance = vectorMeta and vectorMeta.Distance or function(a, b)
	local dx = (a.x or 0) - (b.x or 0)
	local dy = (a.y or 0) - (b.y or 0)
	local dz = (a.z or 0) - (b.z or 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Cache of IsNavMeshNodeBlocked results, keyed by node identity (weak key so removed
-- nodes are collected). Entries expire after NODE_BLOCKED_TTL to reflect entity changes.
local NodeBlockedCache = setmetatable({}, { __mode = "k" })
local NODE_BLOCKED_TTL = 0.5

local DEFAULT_ABILITIES = {
	Walk = true,
	Pounce = false,
	Climb = false,
	Crab = false,
	Jump = 70,
	Height = 36,
	Width = 32,
}

-- Process-local. Shared by every bot. Not serialized. Cleared only by map change or restart.
D3bot.BlacklistedLinks = D3bot.BlacklistedLinks or {}
D3bot.BlacklistedAdjacencies = D3bot.BlacklistedAdjacencies or {}

local function getCurrentWave()
	if GAMEMODE and GAMEMODE.GetWave then
		return GAMEMODE:GetWave() or 0
	end
	return 0
end

local function reverseArrayInPlace(arr)
	local n = #arr
	local half = mathFloor(n * 0.5)
	for i = 1, half do
		local j = n - i + 1
		arr[i], arr[j] = arr[j], arr[i]
	end
	return arr
end

local function reconstructNodePath(endNode, entranceByNode)
	local path = { endNode }
	local curr = endNode
	while true do
		curr = entranceByNode[curr]
		if not curr then break end
		path[#path + 1] = curr
	end
	return reverseArrayInPlace(path)
end

local function reconstructValveAreaPath(endArea, cameFrom)
	local path = { endArea }
	local currentId = endArea:GetID()
	while cameFrom[currentId] do
		currentId = cameFrom[currentId]
		if not currentId then break end
		local prevArea = navmesh.GetNavAreaByID(currentId)
		if not prevArea then break end
		path[#path + 1] = prevArea
	end
	return reverseArrayInPlace(path)
end

---Blacklists the d3bot link a bot is traversing. No-op without a link.
---@param link any
function D3bot.BlacklistLink(link)
	if not link then return end
	D3bot.BlacklistedLinks[link] = true
	if D3bot.FlowField and D3bot.FlowField.Invalidate then
		D3bot.FlowField.Invalidate()
	end
end

---Blacklists the SourceNav adjacency from the current area to the next area.
---@param area any
---@param nextArea any
function D3bot.BlacklistAdjacency(area, nextArea)
	if not area or not nextArea or not area.GetID or not nextArea.GetID then return end
	local fromId = area:GetID()
	D3bot.BlacklistedAdjacencies[fromId] = D3bot.BlacklistedAdjacencies[fromId] or {}
	D3bot.BlacklistedAdjacencies[fromId][nextArea:GetID()] = true
	if D3bot.FlowField and D3bot.FlowField.Invalidate then
		D3bot.FlowField.Invalidate()
	end
end

---Returns whether a SourceNav adjacency is blacklisted for this process.
---@param area any
---@param nextArea any
---@return boolean
function D3bot.IsAdjacencyBlacklisted(area, nextArea)
	if not area or not nextArea or not area.GetID or not nextArea.GetID then return false end
	local fromSet = D3bot.BlacklistedAdjacencies[area:GetID()]
	return fromSet and fromSet[nextArea:GetID()] or false
end

---Returns whether the node is blocked for the given wave, cached for a short TTL.
---@param node any
---@param wave number
---@return boolean
local function isNodeBlocked(node, wave)
	local params = node and node.Params
	if not params then return false end
	if not (params.Condition or params.BlockEntity or params.BlockBeforeWave or params.BlockAfterWave) then
		return false
	end
	local now = CurTime and CurTime() or 0
	local entry = NodeBlockedCache[node]
	if entry and entry.Wave == wave and entry.Expiry >= now then
		return entry.Blocked
	end
	local blocked = D3bot.IsNavMeshNodeBlocked(params, node.Pos, wave)
	NodeBlockedCache[node] = { Blocked = blocked, Wave = wave, Expiry = now + NODE_BLOCKED_TTL }
	return blocked
end

D3bot.IsNodeBlockedCached = isNodeBlocked

---Returns the best path (or nil if there is no possible path) between startNode and endNode.
---@param startNode any
---@param endNode any
---@param pathCostFunction function|nil
---@param heuristicCostFunction function|nil
---@param abilities table|nil
---@return any|nil
function D3bot.GetBestMeshPathOrNil(startNode, endNode, pathCostFunction, heuristicCostFunction, abilities)
	if not startNode or not endNode then return nil end
	abilities = abilities or DEFAULT_ABILITIES

	local a_Walk = abilities.Walk
	local a_Pounce = abilities.Pounce
	local a_Climb = abilities.Climb
	local a_Crab = abilities.Crab
	local a_Jump = abilities.Jump or DEFAULT_ABILITIES.Jump
	local a_Height = abilities.Height or DEFAULT_ABILITIES.Height
	local wave = getCurrentWave()

	local minimalTotalPathCostByNode = { [startNode] = Distance(startNode.Pos, endNode.Pos) }
	local minimalPathCostByNode = { [startNode] = 0 }
	local entranceByNode = {}

	local evaluationNodeQueue = D3bot.NewSortedQueue(function(nodeA, nodeB)
		return (minimalTotalPathCostByNode[nodeA] or mathHuge) > (minimalTotalPathCostByNode[nodeB] or mathHuge)
	end)
	evaluationNodeQueue:Enqueue(startNode)

	while true do
		local node = evaluationNodeQueue:Dequeue()
		if not node then return nil end

		if node == endNode then
			return reconstructNodePath(node, entranceByNode)
		end

		local nodeCost = minimalPathCostByNode[node]
		for linkedNode, link in pairs(node.LinkByLinkedNode) do
			local linkedNodeParams = linkedNode.Params
			local linkParams = link.Params

			local linkZDiff = link.CachedZDiff
			if not linkZDiff then
				local n1 = link.Nodes[1]
				local n2 = link.Nodes[2]
				linkZDiff = (n2.PosZ or n2.Pos.z) - (n1.PosZ or n1.Pos.z)
				link.CachedZDiff = linkZDiff
			end

			local forwards = link.Nodes[1] == node

			local able = true
			if not a_Walk and linkParams.Walking == "Needed" then able = false end
			if not a_Pounce and linkParams.Pouncing == "Needed" then able = false end
			if not a_Crab and linkParams.CrabPouncing == "Needed" then able = false end
			if not a_Climb and linkedNodeParams.Climbing == "Needed" then able = false end
			if linkParams.Jumping == "Needed" and a_Jump < linkZDiff * (forwards and 1 or -1) then able = false end
			if linkedNodeParams.MaxHeight and linkedNodeParams.MaxHeight < a_Height then able = false end

			local blockedForward = (linkParams.Direction == "Forward" and not forwards)
			local blockedBackward = (linkParams.Direction == "Backward" and forwards)
			local blacklisted = D3bot.BlacklistedLinks[link]

			if able and not blockedForward and not blockedBackward and not blacklisted and not isNodeBlocked(linkedNode, wave) then
				local linkDist = link.CachedDist
				if not linkDist then
					linkDist = Distance(node.Pos, linkedNode.Pos)
					link.CachedDist = linkDist
				end
				local stepCost = linkDist
					+ (linkedNodeParams.Cost or 0)
					+ (linkParams.Cost or 0)
					+ (pathCostFunction and pathCostFunction(node, linkedNode, link) or 0)
				local linkedNodePathCost = nodeCost + mathMax(stepCost, 0)
				if linkedNodePathCost < (minimalPathCostByNode[linkedNode] or mathHuge) then
					entranceByNode[linkedNode] = node
					minimalPathCostByNode[linkedNode] = linkedNodePathCost
					local heuristic = (heuristicCostFunction and heuristicCostFunction(linkedNode) or 0)
					minimalTotalPathCostByNode[linkedNode] = linkedNodePathCost + heuristic + Distance(linkedNode.Pos, endNode.Pos)
					-- Indexed Binary Min-Heap: Enqueue sifts up/down in O(log N) if already queued.
					evaluationNodeQueue:Enqueue(linkedNode)
				end
			end
		end
	end
end

function D3bot.GetBestValveMeshPathOrNil(startArea, endArea, pathCostFunction, heuristicCostFunction, abilities)
	if not IsValid(startArea) or not IsValid(endArea) then return nil end
	abilities = abilities or DEFAULT_ABILITIES

	local cameFrom = {}

	startArea:ClearSearchLists()
	startArea:AddToOpenList()
	startArea:SetCostSoFar(0)

	while not startArea:IsOpenListEmpty() do
		local current = startArea:PopOpenList()
		if not current then return nil end

		if current == endArea then
			return reconstructValveAreaPath(current, cameFrom)
		end
		current:AddToClosedList()

		local currentCenter = current:GetCenter()
		local currentCost = current:GetCostSoFar()

		for _, linkedArea in pairs(current:GetAdjacentAreas()) do
			local linkedAreaData = linkedArea.GetMetaData and linkedArea:GetMetaData() or { Params = {} }
			local linkedParams = linkedAreaData.Params or {}
			local link = current.SharesLink and current:SharesLink(linkedArea) or nil
			local linkData = (link and link.GetMetaData and link:GetMetaData()) or { Params = {} }
			local linkParams = linkData.Params or {}

			local blocked = false
			if linkedParams.Condition == "Unblocked" or linkedParams.Condition == "Blocked" then
				local center = linkedArea:GetCenter()
				local entities = ents.FindInBox(center + D3bot.NodeBlocking.mins, center + D3bot.NodeBlocking.maxs)
				for _, ent in ipairs(entities) do
					if D3bot.NodeBlocking.classes[ent:GetClass()] then
						blocked = true
						break
					end
				end
				if linkedParams.Condition == "Blocked" then
					blocked = not blocked
				end
			end

			local able = true
			if linkParams.Walking == "Needed" and not abilities.Walk then able = false end
			if linkParams.Pouncing == "Needed" and not abilities.Pounce then able = false end
			if linkedParams.Climbing == "Needed" and not abilities.Climb then able = false end

			local blacklisted = D3bot.IsAdjacencyBlacklisted(current, linkedArea)

			if able and not blocked and not blacklisted then
				local linkedCenter = linkedArea:GetCenter()
				local extraAreaCost = (linkedParams.Cost and currentCost / 4) or 0
				local extraLinkCost = (linkParams.Cost and currentCost / 4) or 0
				local customCost = (pathCostFunction and pathCostFunction(current, linkedArea, link)) or 0
				local newCostSoFar = currentCost + mathMax(Distance(currentCenter, linkedCenter) + extraAreaCost + extraLinkCost + customCost, 0)

				if not (linkedArea:IsOpen() or linkedArea:IsClosed()) or linkedArea:GetCostSoFar() > newCostSoFar then
					cameFrom[linkedArea:GetID()] = current:GetID()
					linkedArea:SetCostSoFar(newCostSoFar)
					local heuristic = (heuristicCostFunction and heuristicCostFunction(linkedArea) or 0)
					linkedArea:SetTotalCost(newCostSoFar + heuristic + Distance(linkedCenter, endArea:GetCenter()))
					if linkedArea:IsClosed() then
						linkedArea:RemoveFromClosedList()
					end
					if linkedArea:IsOpen() then
						linkedArea:UpdateOnOpenList()
					else
						linkedArea:AddToOpenList()
					end
				end
			end
		end
	end

	return nil
end

function D3bot.GetEscapeMeshPathOrNil(startNode, iterations, pathCostFunction, heuristicCostFunction, abilities)
	if not startNode then return nil end
	abilities = abilities or DEFAULT_ABILITIES
	iterations = iterations or 50

	local a_Walk = abilities.Walk
	local a_Pounce = abilities.Pounce
	local a_Climb = abilities.Climb
	local a_Crab = abilities.Crab
	local a_Jump = abilities.Jump or DEFAULT_ABILITIES.Jump
	local a_Height = abilities.Height or DEFAULT_ABILITIES.Height
	local wave = getCurrentWave()

	local startHeuristic = (heuristicCostFunction and heuristicCostFunction(startNode) or 0)
	local minimalTotalPathCostByNode = { [startNode] = startHeuristic }
	local minimalPathCostByNode = { [startNode] = 0 }

	local entranceByNode = {}
	local bestNode, bestNodeCost = startNode, startHeuristic

	local evaluationNodeQueue = D3bot.NewSortedQueue(function(nodeA, nodeB)
		return (minimalTotalPathCostByNode[nodeA] or mathHuge) > (minimalTotalPathCostByNode[nodeB] or mathHuge)
	end)
	evaluationNodeQueue:Enqueue(startNode)

	while true do
		local node = evaluationNodeQueue:Dequeue()
		iterations = iterations - 1
		if iterations <= 0 or not node then
			if not bestNode then return nil end
			return reconstructNodePath(bestNode, entranceByNode)
		end

		local nodeCost = minimalPathCostByNode[node]
		for linkedNode, link in pairs(node.LinkByLinkedNode) do
			local linkedNodeParams = linkedNode.Params
			local linkParams = link.Params

			local linkZDiff = link.CachedZDiff
			if not linkZDiff then
				local n1 = link.Nodes[1]
				local n2 = link.Nodes[2]
				linkZDiff = (n2.PosZ or n2.Pos.z) - (n1.PosZ or n1.Pos.z)
				link.CachedZDiff = linkZDiff
			end

			local forwards = link.Nodes[1] == node

			local able = true
			if not a_Walk and linkParams.Walking == "Needed" then able = false end
			if not a_Pounce and linkParams.Pouncing == "Needed" then able = false end
			if not a_Crab and linkParams.CrabPouncing == "Needed" then able = false end
			if not a_Climb and linkedNodeParams.Climbing == "Needed" then able = false end
			if linkParams.Jumping == "Needed" and a_Jump < linkZDiff * (forwards and 1 or -1) then able = false end
			if linkedNodeParams.MaxHeight and linkedNodeParams.MaxHeight < a_Height then able = false end

			local blockedForward = (linkParams.Direction == "Forward" and not forwards)
			local blockedBackward = (linkParams.Direction == "Backward" and forwards)
			local blacklisted = D3bot.BlacklistedLinks[link]

			if able and not blockedForward and not blockedBackward and not blacklisted and not isNodeBlocked(linkedNode, wave) then
				local linkDist = link.CachedDist
				if not linkDist then
					linkDist = Distance(node.Pos, linkedNode.Pos)
					link.CachedDist = linkDist
				end
				local stepCost = linkDist
					+ (linkedNodeParams.Cost or 0)
					+ (linkParams.Cost or 0)
					+ (pathCostFunction and pathCostFunction(node, linkedNode, link) or 0)
				local linkedNodePathCost = nodeCost + mathMax(stepCost, 0)
				if linkedNodePathCost < (minimalPathCostByNode[linkedNode] or mathHuge) then
					entranceByNode[linkedNode] = node
					minimalPathCostByNode[linkedNode] = linkedNodePathCost
					local heuristic = (heuristicCostFunction and heuristicCostFunction(linkedNode) or 0)
					local totalCost = linkedNodePathCost + heuristic
					minimalTotalPathCostByNode[linkedNode] = totalCost
					if bestNodeCost >= totalCost then
						bestNodeCost = totalCost
						bestNode = linkedNode
					end
					evaluationNodeQueue:Enqueue(linkedNode)
				end
			end
		end
	end
end

function D3bot.GetEscapeValveMeshPathOrNil(startArea, iterations, pathCostFunction, heuristicCostFunction, abilities)
	if not IsValid(startArea) then return nil end
	abilities = abilities or DEFAULT_ABILITIES
	iterations = iterations or 50

	local cameFrom = {}

	startArea:ClearSearchLists()
	startArea:AddToOpenList()
	startArea:SetCostSoFar(0)

	local startHeuristic = (heuristicCostFunction and heuristicCostFunction(startArea) or 0)
	local bestArea, bestAreaCost = startArea, startHeuristic

	while not startArea:IsOpenListEmpty() do
		local current = startArea:PopOpenList()
		iterations = iterations - 1
		if iterations <= 0 or not current then
			if not bestArea then return nil end
			return reconstructValveAreaPath(bestArea, cameFrom)
		end
		current:AddToClosedList()

		local currentCenter = current:GetCenter()
		local currentCost = current:GetCostSoFar()

		for _, linkedArea in pairs(current:GetAdjacentAreas()) do
			local linkedAreaData = linkedArea.GetMetaData and linkedArea:GetMetaData() or { Params = {} }
			local linkedParams = linkedAreaData.Params or {}
			local link = current.SharesLink and current:SharesLink(linkedArea) or nil
			local linkData = (link and link.GetMetaData and link:GetMetaData()) or { Params = {} }
			local linkParams = linkData.Params or {}

			local blocked = false
			if linkedParams.Condition == "Unblocked" or linkedParams.Condition == "Blocked" then
				local center = linkedArea:GetCenter()
				local entities = ents.FindInBox(center + D3bot.NodeBlocking.mins, center + D3bot.NodeBlocking.maxs)
				for _, ent in ipairs(entities) do
					if D3bot.NodeBlocking.classes[ent:GetClass()] then
						blocked = true
						break
					end
				end
				if linkedParams.Condition == "Blocked" then
					blocked = not blocked
				end
			end

			local able = true
			if linkParams.Walking == "Needed" and not abilities.Walk then able = false end
			if linkParams.Pouncing == "Needed" and not abilities.Pounce then able = false end
			if linkedParams.Climbing == "Needed" and not abilities.Climb then able = false end

			local blacklisted = D3bot.IsAdjacencyBlacklisted(current, linkedArea)

			if able and not blocked and not blacklisted then
				local linkedCenter = linkedArea:GetCenter()
				local extraAreaCost = (linkedParams.Cost and currentCost / 4) or 0
				local extraLinkCost = (linkParams.Cost and currentCost / 4) or 0
				local customCost = (pathCostFunction and pathCostFunction(current, linkedArea, link)) or 0
				local newCostSoFar = currentCost + mathMax(Distance(currentCenter, linkedCenter) + extraAreaCost + extraLinkCost + customCost, 0)

				if not (linkedArea:IsOpen() or linkedArea:IsClosed()) or linkedArea:GetCostSoFar() > newCostSoFar then
					cameFrom[linkedArea:GetID()] = current:GetID()
					linkedArea:SetCostSoFar(newCostSoFar)
					local heuristic = (heuristicCostFunction and heuristicCostFunction(linkedArea) or 0)
					local totalCost = newCostSoFar + heuristic
					linkedArea:SetTotalCost(totalCost)
					if linkedArea:IsClosed() then
						linkedArea:RemoveFromClosedList()
					end
					if linkedArea:IsOpen() then
						linkedArea:UpdateOnOpenList()
					else
						linkedArea:AddToOpenList()
					end
					if bestAreaCost >= totalCost then
						bestAreaCost = totalCost
						bestArea = linkedArea
					end
				end
			end
		end
	end

	if bestArea then
		return reconstructValveAreaPath(bestArea, cameFrom)
	end
	return nil
end
