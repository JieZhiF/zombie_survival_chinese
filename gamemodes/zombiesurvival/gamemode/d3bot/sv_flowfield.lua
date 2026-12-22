-- ============================================================================
-- sv_flowfield.lua — Multi-Source Reverse Dijkstra Distance Field
-- Computes exact graph distances from ALL navmesh nodes to:
--   1. The nearest living human survivor (`GetDistToHuman`, `GetNearestHumanNode`)
--   2. The nearest uncorrupted sigil (`GetDistToSigil`)
-- Refreshes every ~2.0s via `D3bot.Scheduler` (or synchronous fallback).
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

local mathHuge = math.huge
local mathMax = math.max
local mathSqrt = math.sqrt

D3bot.FlowField = D3bot.FlowField or {}
local FlowField = D3bot.FlowField

local DEFAULT_REFRESH_INTERVAL = 1.0
local SEED_POLL_INTERVAL = 0.35
local MIN_SEED_CHANGE_REBUILD_INTERVAL = 0.5
local SCHEDULER_KEY = "D3bot_FlowField_Rebuild"

-- Active published snapshot (read in O(1) by Director, SmartSpawn, FleshCreeper, etc.)
local humanDistByNode = {}
local nearestHumanNodeByNode = {}
local nextHopHumanByNode = {}
local nextHopSourceNodeByKey = {}
local sigilDistByNode = {}

local lastRebuildTime = -1
local lastBuildDurationMs = 0
local lastHumanSeedCount = 0
local lastSigilSeedCount = 0
local lastVisitedNodes = 0
local lastSeedSignature = nil
local lastSeedPollTime = -1
local invalidateGen = 0
local isDirty = true
local scratchH = {}
local scratchS = {}

local function getRefreshInterval()
	local v = tonumber(D3bot.FlowFieldInterval)
	if not v or v <= 0 then return DEFAULT_REFRESH_INTERVAL end
	if v < 0.3 then return 0.3 end
	if v > 5.0 then return 5.0 end
	return v
end

local function vecDist(posA, posB)
	if not posA or not posB then return 0 end
	if posA.Distance then
		return posA:Distance(posB)
	end
	local dx = (posA.x or 0) - (posB.x or 0)
	local dy = (posA.y or 0) - (posB.y or 0)
	local dz = (posA.z or 0) - (posB.z or 0)
	return mathSqrt(dx * dx + dy * dy + dz * dz)
end

local function isVectorLike(v)
	if not v then return false end
	local t = type(v)
	if t == "Vector" then return true end
	if t == "table" and v.x ~= nil and v.y ~= nil and v.z ~= nil and not v.Type and not v.LinkByLinkedNode then
		return true
	end
	return false
end

local function resolveNode(posOrNode)
	if not posOrNode then return nil end
	if isVectorLike(posOrNode) then
		if D3bot.NavGraph and D3bot.NavGraph.GetNearestNode then
			return D3bot.NavGraph.GetNearestNode(posOrNode)
		end
		local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
		if liveMesh and liveMesh.GetNearestNodeOrNil then
			return liveMesh:GetNearestNodeOrNil(posOrNode)
		end
		return nil
	end
	return posOrNode
end

local function getCurrentWave()
	if GAMEMODE and GAMEMODE.GetWave then
		return GAMEMODE:GetWave() or 0
	end
	return 0
end

local function nodeKey(node)
	if not node then return nil end
	if D3bot.NavGraph and D3bot.NavGraph.GetNodeKey then
		return D3bot.NavGraph.GetNodeKey(node)
	end
	if not istable(node) and node.GetID then
		return node:GetID()
	end
	return node
end

local SEED_POS_CACHE_DIST_SQR = 16 * 16

local function resolveCachedEntitySeedNode(ent, pos, liveMesh)
	if not pos then return nil end
	local cachedNode = ent._FFSeedNode
	local cachedPos = ent._FFSeedPos
	if cachedNode and ent._FFSeedMesh == liveMesh and cachedPos and vecDist(pos, cachedPos) <= 16 then
		return cachedNode
	end
	local node = resolveNode(pos)
	ent._FFSeedNode = node
	ent._FFSeedPos = Vector and Vector(pos.x or 0, pos.y or 0, pos.z or 0) or { x = pos.x or 0, y = pos.y or 0, z = pos.z or 0 }
	ent._FFSeedMesh = liveMesh
	return node
end

local function collectHumanSeedNodes()
	local seeds = {}
	local seen = {}
	local teamHuman = TEAM_HUMAN or 3
	local obsNone = OBS_MODE_NONE or 0
	local flNoTarget = FL_NOTARGET or 65536
	local liveMesh = (D3bot.UsingSourceNav and "SourceNav") or (D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()) or true

	local humans = (team and team.GetPlayers and team.GetPlayers(teamHuman)) or (player and player.GetAll and player.GetAll()) or {}
	for _, ply in ipairs(humans) do
		if IsValid(ply)
			and (not ply.Team or ply:Team() == teamHuman)
			and (not ply.Alive or ply:Alive())
			and (not ply.GetObserverMode or ply:GetObserverMode() == obsNone)
			and (not ply.IsFlagSet or not ply:IsFlagSet(flNoTarget)) then
			local pos = ply.GetPos and ply:GetPos()
			local node = resolveCachedEntitySeedNode(ply, pos, liveMesh)
			local key = nodeKey(node)
			if key ~= nil and not seen[key] then
				seen[key] = true
				seeds[#seeds + 1] = node
			end
		end
	end
	return seeds
end

local function collectSigilSeedNodes()
	local seeds = {}
	local seen = {}
	local liveMesh = (D3bot.UsingSourceNav and "SourceNav") or (D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()) or true

	local sigils
	if D3bot.WorldCache and D3bot.WorldCache.GetSigils then
		sigils = D3bot.WorldCache.GetSigils(true)
	elseif ents and ents.FindByClass then
		sigils = ents.FindByClass("prop_obj_sigil")
	else
		sigils = {}
	end

	for _, sigil in ipairs(sigils or {}) do
		if IsValid(sigil) then
			local corrupted = sigil.GetSigilCorrupted and sigil:GetSigilCorrupted() or false
			local healthOk = (not sigil.GetSigilHealthBase) or (sigil:GetSigilHealthBase() > 0)
			if not corrupted and healthOk then
				local pos = sigil.GetPos and sigil:GetPos()
				local node = resolveCachedEntitySeedNode(sigil, pos, liveMesh)
				local key = nodeKey(node)
				if key ~= nil and not seen[key] then
					seen[key] = true
					seeds[#seeds + 1] = node
				end
			end
		end
	end
	return seeds
end

---Checks whether a standard walking bot can traverse FROM `fromNode` TO `toNode` across `link`
---(used when relaxing backwards from `toNode` -> `fromNode` in Reverse Dijkstra).
---Enforces the same capability/height/wall restrictions as A* so FlowField never routes walkers into climb/pounce/high walls.
local function canTraverseForward(fromNode, toNode, link, wave)
	local navGraph = D3bot.NavGraph
	if navGraph then
		if navGraph.IsEdgeBlacklisted(fromNode, toNode) then return false end
		if navGraph.IsNodeBlocked(fromNode, wave) or navGraph.IsNodeBlocked(toNode, wave) then return false end
	end

	local toParams = (istable(toNode) and toNode.Params) or (navGraph and navGraph.GetNodeParams and navGraph.GetNodeParams(toNode))
	if toParams then
		if toParams.Volume == "BlockAll" then return false end
		if toParams.Climbing == "Needed" then return false end
		local maxH = tonumber(toParams.MaxHeight)
		if maxH and maxH < 36 then return false end
		local maxW = tonumber(toParams.MaxWidth)
		if maxW and maxW < 32 then return false end
	end

	local linkParams = (istable(link) and link.Params) or (link and navGraph and navGraph.GetLinkParams and navGraph.GetLinkParams(link))
	if linkParams then
		if linkParams.Pouncing == "Needed" or linkParams.CrabPouncing == "Needed" or linkParams.Climbing == "Needed" then
			return false
		end
		local linkMaxW = tonumber(linkParams.MaxWidth)
		if linkMaxW and linkMaxW < 32 then return false end
		if istable(link) and link.Nodes then
			local dir = linkParams.Direction
			if dir == "Forward" and link.Nodes[1] ~= fromNode then
				return false
			end
			if dir == "Backward" and link.Nodes[2] ~= fromNode then
				return false
			end
		elseif linkParams.Direction == "Backward" then
			return false
		end
		if linkParams.Jumping == "Needed" then
			local fromPos = (istable(fromNode) and fromNode.Pos) or (navGraph and navGraph.GetNodePos and navGraph.GetNodePos(fromNode))
			local toPos = (istable(toNode) and toNode.Pos) or (navGraph and navGraph.GetNodePos and navGraph.GetNodePos(toNode))
			if fromPos and toPos and ((toPos.z or 0) - (fromPos.z or 0)) > 70 then
				return false
			end
		end
		if istable(link) and D3bot.IsLinkBlacklisted and D3bot.IsLinkBlacklisted(link) then
			return false
		end
	end

	local isLadderEdge = linkParams and linkParams.Path == "Ladder"
	if not isLadderEdge then
		local fromPos = (istable(fromNode) and fromNode.Pos) or (navGraph and navGraph.GetNodePos and navGraph.GetNodePos(fromNode))
		local toPos = (istable(toNode) and toNode.Pos) or (navGraph and navGraph.GetNodePos and navGraph.GetNodePos(toNode))
		if fromPos and toPos and ((toPos.z or 0) - (fromPos.z or 0)) > 70 then
			return false
		end
	end

	return true
end

local function getStepCost(fromNode, toNode, link)
	if istable(link) and link.Type == "link" and istable(fromNode) and fromNode.Pos and istable(toNode) and toNode.Pos then
		local edgeDist = link.CachedDist
		if not edgeDist then
			edgeDist = vecDist(fromNode.Pos, toNode.Pos)
			link.CachedDist = edgeDist
		end
		local dz = (toNode.Pos.z or 0) - (fromNode.Pos.z or 0)
		local isLadder = link.Params and link.Params.Path == "Ladder"
		local climbPenalty = (not isLadder and dz > 18) and (dz * 0.5) or 0
		local extra = (tonumber(toNode.Params and toNode.Params.Cost) or 0)
			+ (tonumber(link.Params and link.Params.Cost) or 0)
			+ climbPenalty
		return mathMax(edgeDist + extra, 1)
	end

	local navGraph = D3bot.NavGraph
	local posA = navGraph and navGraph.GetNodePos(fromNode)
	local posB = navGraph and navGraph.GetNodePos(toNode)
	local toParams = navGraph and navGraph.GetNodeParams and navGraph.GetNodeParams(toNode)
	local linkParams = link and navGraph and navGraph.GetLinkParams and navGraph.GetLinkParams(link)
	local dz = (posA and posB) and ((posB.z or 0) - (posA.z or 0)) or 0
	local isLadder = linkParams and linkParams.Path == "Ladder"
	local climbPenalty = (not isLadder and dz > 18) and (dz * 0.5) or 0
	local extra = (tonumber(toParams and toParams.Cost) or 0)
		+ (tonumber(linkParams and linkParams.Cost) or 0)
		+ climbPenalty
	return mathMax(vecDist(posA, posB) + extra, 1)
end

local function extractNumericSeedId(node)
	if not node then return nil end
	if istable(node) then
		return tonumber(node.Id or node.ID)
	end
	if node.GetID then
		return tonumber(node:GetID())
	end
	return nil
end

---Computes a deterministic integer rolling hash over sorted human & sigil node IDs
---reusing module-level scratch arrays (zero per-poll table/string allocations in game).
local function buildSeedSignature(humanSeeds, sigilSeeds)
	for i = #scratchH, 1, -1 do scratchH[i] = nil end
	for i = #scratchS, 1, -1 do scratchS[i] = nil end

	local allNumeric = true
	for i = 1, #humanSeeds do
		local id = extractNumericSeedId(humanSeeds[i])
		if id == nil then
			allNumeric = false
			break
		end
		scratchH[i] = id
	end
	if allNumeric then
		for i = 1, #sigilSeeds do
			local id = extractNumericSeedId(sigilSeeds[i])
			if id == nil then
				allNumeric = false
				break
			end
			scratchS[i] = id
		end
	end

	if allNumeric then
		if #scratchH > 1 then table.sort(scratchH) end
		if #scratchS > 1 then table.sort(scratchS) end
		local h = 5381 + #scratchH * 33 + #scratchS * 65599
		for i = 1, #scratchH do
			h = (h * 131 + scratchH[i] + 17) % 9007199254740991
		end
		h = (h * 257 + 97) % 9007199254740991
		for i = 1, #scratchS do
			h = (h * 131 + scratchS[i] + 29) % 9007199254740991
		end
		return h
	end

	-- Fallback for unit-test mock nodes without numeric IDs
	local hKeys, sKeys = {}, {}
	for i = 1, #humanSeeds do
		local k = nodeKey(humanSeeds[i])
		if k ~= nil then hKeys[#hKeys + 1] = tostring(k) end
	end
	table.sort(hKeys)
	for i = 1, #sigilSeeds do
		local k = nodeKey(sigilSeeds[i])
		if k ~= nil then sKeys[#sKeys + 1] = tostring(k) end
	end
	table.sort(sKeys)
	return table.concat(hKeys, ",") .. "|" .. table.concat(sKeys, ",")
end

---Runs one multi-source reverse Dijkstra pass over the navgraph.
---When `allowYield` is true and running inside a coroutine with `D3bot.Scheduler`,
---cooperatively yields when over the frame budget.
local function runReverseDijkstra(humanSeeds, sigilSeeds, allowYield, startGen, precomputedSig)
	local startSys = SysTime and SysTime() or os.clock()
	local wave = getCurrentWave()
	local scheduler = allowYield and D3bot.Scheduler
	local canYield = scheduler and scheduler.YieldIfOverBudget and coroutine.running() ~= nil

	local newHumanDist = {}
	local newNearestHuman = {}
	local newNextHopHuman = {}
	local newNextHopSource = {}
	local newSigilDist = {}

	-- Combined queue entry sharing a single pass:
	-- Indexed Min-Heap keyed by stable nodeKey (`node` for D3botNav, `GetID()` for SourceNav)
	-- lets us relax both human and sigil distance labels in ONE reverse Dijkstra pass!
	local minKeyByNode = {}
	local nodeByKey = {}
	local queue = D3bot.NewSortedQueue(function(keyA, keyB)
		return (minKeyByNode[keyA] or mathHuge) > (minKeyByNode[keyB] or mathHuge)
	end)

	for i = 1, #humanSeeds do
		local seed = humanSeeds[i]
		local key = nodeKey(seed)
		if key ~= nil then
			nodeByKey[key] = seed
			newHumanDist[key] = 0
			newNearestHuman[key] = seed
			minKeyByNode[key] = 0
			queue:Enqueue(key)
		end
	end

	for i = 1, #sigilSeeds do
		local seed = sigilSeeds[i]
		local key = nodeKey(seed)
		if key ~= nil then
			nodeByKey[key] = seed
			newSigilDist[key] = 0
			minKeyByNode[key] = 0
			queue:Enqueue(key)
		end
	end

	local visitedCount = 0
	local navGraph = D3bot.NavGraph

	local function relaxEdge(prevNode, curr, link, currHumanDist, currHumanRoot, currSigilDist)
		if not prevNode or not canTraverseForward(prevNode, curr, link, wave) then return end
		local prevKey = nodeKey(prevNode)
		if prevKey == nil then return end
		local stepCost = getStepCost(prevNode, curr, link)
		local updated = false

		if currHumanDist < mathHuge then
			local candHuman = currHumanDist + stepCost
			if candHuman < (newHumanDist[prevKey] or mathHuge) then
				newHumanDist[prevKey] = candHuman
				newNearestHuman[prevKey] = currHumanRoot
				newNextHopHuman[prevKey] = curr
				newNextHopSource[prevKey] = prevNode
				updated = true
			end
		end

		if currSigilDist < mathHuge then
			local candSigil = currSigilDist + stepCost
			if candSigil < (newSigilDist[prevKey] or mathHuge) then
				newSigilDist[prevKey] = candSigil
				updated = true
			end
		end

		if updated then
			nodeByKey[prevKey] = prevNode
			local bestH = newHumanDist[prevKey] or mathHuge
			local bestS = newSigilDist[prevKey] or mathHuge
			minKeyByNode[prevKey] = bestH < bestS and bestH or bestS
			queue:Enqueue(prevKey)
		end
	end

	local activeCurr, activeHumanDist, activeHumanRoot, activeSigilDist
	local function onIncomingEdge(prevNode, link)
		relaxEdge(prevNode, activeCurr, link, activeHumanDist, activeHumanRoot, activeSigilDist)
	end

	while true do
		local currKey = queue:Dequeue()
		if currKey == nil then break end
		local curr = nodeByKey[currKey]
		if curr then
			visitedCount = visitedCount + 1
			local currHumanDist = newHumanDist[currKey] or mathHuge
			local currHumanRoot = newNearestHuman[currKey]
			local currSigilDist = newSigilDist[currKey] or mathHuge

			if istable(curr) and curr.LinkByLinkedNode then
				for prevNode, link in pairs(curr.LinkByLinkedNode) do
					relaxEdge(prevNode, curr, link, currHumanDist, currHumanRoot, currSigilDist)
				end
			elseif navGraph and navGraph.ForEachIncoming then
				activeCurr = curr
				activeHumanDist = currHumanDist
				activeHumanRoot = currHumanRoot
				activeSigilDist = currSigilDist
				navGraph.ForEachIncoming(curr, onIncomingEdge)
			elseif navGraph and navGraph.GetNeighbors then
				for _, edge in ipairs(navGraph.GetNeighbors(curr)) do
					relaxEdge(edge.node, curr, edge.link, currHumanDist, currHumanRoot, currSigilDist)
				end
			end

			if canYield and (visitedCount % 32) == 0 then
				scheduler.YieldIfOverBudget()
			end
		end
	end

	-- Publish completed snapshot atomically.
	humanDistByNode = newHumanDist
	nearestHumanNodeByNode = newNearestHuman
	nextHopHumanByNode = newNextHopHuman
	nextHopSourceNodeByKey = newNextHopSource
	sigilDistByNode = newSigilDist

	local endSys = SysTime and SysTime() or os.clock()
	lastRebuildTime = CurTime and CurTime() or 0
	lastBuildDurationMs = (endSys - startSys) * 1000
	lastHumanSeedCount = #humanSeeds
	lastSigilSeedCount = #sigilSeeds
	lastVisitedNodes = visitedCount
	if startGen == nil or startGen == invalidateGen then
		lastSeedSignature = precomputedSig ~= nil and precomputedSig or buildSeedSignature(humanSeeds, sigilSeeds)
		isDirty = false
	end
end

---Synchronously rebuilds the FlowField right now.
---@param humanSeedsOverride table|nil
---@param sigilSeedsOverride table|nil
---@param precomputedSig any
function FlowField.RebuildNow(humanSeedsOverride, sigilSeedsOverride, precomputedSig)
	if D3bot.Scheduler and D3bot.Scheduler.Cancel then
		D3bot.Scheduler.Cancel(SCHEDULER_KEY)
	end
	local gen = invalidateGen
	local humanSeeds = humanSeedsOverride or collectHumanSeedNodes()
	local sigilSeeds = sigilSeedsOverride or collectSigilSeedNodes()
	runReverseDijkstra(humanSeeds, sigilSeeds, false, gen, precomputedSig)
end

---Marks the FlowField dirty and cancels any in-flight stale rebuild coroutine.
function FlowField.Invalidate()
	isDirty = true
	invalidateGen = invalidateGen + 1
	lastSeedPollTime = -1
	if D3bot.Scheduler and D3bot.Scheduler.Cancel then
		D3bot.Scheduler.Cancel(SCHEDULER_KEY)
	end
end

local function ensureFresh(requireImmediate)
	local now = CurTime and CurTime() or 0
	local interval = getRefreshInterval()
	local age = (lastRebuildTime < 0) and mathHuge or (now - lastRebuildTime)
	local needsRefresh = isDirty or lastRebuildTime < 0
	local cachedHSeeds, cachedSSeeds, cachedSig

	if not needsRefresh then
		local minChangeAge = interval < MIN_SEED_CHANGE_REBUILD_INTERVAL and interval or MIN_SEED_CHANGE_REBUILD_INTERVAL
		if age >= interval * 2.5 then
			-- Static hold: refresh lazily at 2.5x interval to pick up dynamic block/door changes
			needsRefresh = true
		elseif age >= minChangeAge and (lastSeedPollTime < 0 or (now - lastSeedPollTime) >= SEED_POLL_INTERVAL) then
			lastSeedPollTime = now
			cachedHSeeds = collectHumanSeedNodes()
			cachedSSeeds = collectSigilSeedNodes()
			cachedSig = buildSeedSignature(cachedHSeeds, cachedSSeeds)
			if cachedSig ~= lastSeedSignature then
				needsRefresh = true
			end
		end
	end
	if not needsRefresh then return end

	if requireImmediate and lastRebuildTime < 0 then
		FlowField.RebuildNow(cachedHSeeds, cachedSSeeds, cachedSig)
		return
	end

	if D3bot.Scheduler and D3bot.Scheduler.Run then
		if not (D3bot.Scheduler.IsRunning and D3bot.Scheduler.IsRunning(SCHEDULER_KEY)) then
			local startGen = invalidateGen
			local hSeeds, sSeeds, sig = cachedHSeeds, cachedSSeeds, cachedSig
			D3bot.Scheduler.Run(SCHEDULER_KEY, function()
				hSeeds = hSeeds or collectHumanSeedNodes()
				sSeeds = sSeeds or collectSigilSeedNodes()
				runReverseDijkstra(hSeeds, sSeeds, true, startGen, sig)
			end)
		end
	else
		FlowField.RebuildNow(cachedHSeeds, cachedSSeeds, cachedSig)
	end
end

---Returns the exact graph distance from `posOrNode` to the nearest living human,
---or `math.huge` if unreachable / no humans exist.
---@param posOrNode any
---@return number
function FlowField.GetDistToHuman(posOrNode)
	if not posOrNode then return mathHuge end
	ensureFresh(true)
	local node = resolveNode(posOrNode)
	local key = nodeKey(node)
	if key == nil then return mathHuge end
	local dist = humanDistByNode[key]
	if not dist then return mathHuge end
	if isVectorLike(posOrNode) then
		local nodePos = D3bot.NavGraph and D3bot.NavGraph.GetNodePos(node) or node.Pos
		if nodePos then
			dist = dist + vecDist(posOrNode, nodePos)
		end
	end
	return dist
end

---Returns the exact graph distance from `posOrNode` to the nearest uncorrupted sigil,
---or `math.huge` if unreachable / no uncorrupted sigils exist.
---@param posOrNode any
---@return number
function FlowField.GetDistToSigil(posOrNode)
	if not posOrNode then return mathHuge end
	ensureFresh(true)
	local node = resolveNode(posOrNode)
	local key = nodeKey(node)
	if key == nil then return mathHuge end
	local dist = sigilDistByNode[key]
	if not dist then return mathHuge end
	if isVectorLike(posOrNode) then
		local nodePos = D3bot.NavGraph and D3bot.NavGraph.GetNodePos(node) or node.Pos
		if nodePos then
			dist = dist + vecDist(posOrNode, nodePos)
		end
	end
	return dist
end

---Returns the navmesh node of the nearest reachable living human from `posOrNode`, or nil.
---@param posOrNode any
---@return any|nil
function FlowField.GetNearestHumanNode(posOrNode)
	if not posOrNode then return nil end
	ensureFresh(true)
	local node = resolveNode(posOrNode)
	local key = nodeKey(node)
	if key == nil then return nil end
	return nearestHumanNodeByNode[key]
end

---Returns the immediate downhill next-hop node toward the nearest living human from `posOrNode`, or nil.
---@param posOrNode any
---@return any|nil
function FlowField.GetNextHopToHuman(posOrNode)
	if not posOrNode then return nil end
	ensureFresh(true)
	local node = resolveNode(posOrNode)
	local key = nodeKey(node)
	if key == nil then return nil end
	return nextHopHumanByNode[key]
end

---Returns true if at least one FlowField snapshot has been built.
---@return boolean
function FlowField.IsReady()
	return lastRebuildTime >= 0
end

---Extracts a downhill node path `{ startNode, hop1, ... }` toward the nearest living human
---from an already-built FlowField snapshot without blocking or running A*.
---If `expectedTargetNode` is provided, only succeeds when the FlowField leads to that same target node.
---@param startNode any
---@param maxSteps number|nil
---@param expectedTargetNode any|nil
---@return table|nil
function FlowField.ExtractPathToHuman(startNode, maxSteps, expectedTargetNode)
	if not startNode or lastRebuildTime < 0 then return nil end
	local startKey = nodeKey(startNode)
	if startKey == nil then return nil end

	local dist = humanDistByNode[startKey]
	if not dist then return nil end

	if expectedTargetNode ~= nil then
		local expectedKey = nodeKey(expectedTargetNode)
		local rootNode = nearestHumanNodeByNode[startKey]
		local rootKey = nodeKey(rootNode)
		if expectedKey == nil or rootKey ~= expectedKey then
			return nil
		end
	end

	local path = { startNode }
	if dist == 0 then
		return path
	end

	local limit = maxSteps or 64
	local visited = { [startKey] = true }
	local currKey = startKey
	for _ = 1, limit do
		local nextNode = nextHopHumanByNode[currKey]
		if not nextNode then break end
		local nextKey = nodeKey(nextNode)
		if nextKey == nil or visited[nextKey] then break end
		visited[nextKey] = true
		path[#path + 1] = nextNode
		currKey = nextKey
		if (humanDistByNode[currKey] or mathHuge) == 0 then
			break
		end
	end

	if #path < 2 then return nil end
	return path
end

---Returns up to `maxCount` D3botNav flow arrows `{ fromId, toId }` for Live debug visualization.
---@param maxCount number|nil
---@return table
function FlowField.GetDebugArrows(maxCount)
	local limit = mathMax(tonumber(maxCount) or 256, 0)
	local arrows = {}
	if limit == 0 then return arrows end
	for key, nextNode in pairs(nextHopHumanByNode) do
		local srcNode = nextHopSourceNodeByKey[key]
		local fromId = srcNode and tonumber(srcNode.Id)
		local toId = nextNode and tonumber(nextNode.Id)
		if fromId and toId and fromId ~= toId then
			arrows[#arrows + 1] = { fromId = fromId, toId = toId }
			if #arrows >= limit then break end
		end
	end
	return arrows
end

---Returns diagnostic statistics for the most recent FlowField build.
---@return table
function FlowField.GetStats()
	return {
		lastRebuildTime = lastRebuildTime,
		lastBuildDurationMs = lastBuildDurationMs,
		humanSeeds = lastHumanSeedCount,
		sigilSeeds = lastSigilSeedCount,
		visitedNodes = lastVisitedNodes,
		isDirty = isDirty,
	}
end

if timer and timer.Create then
	timer.Create("D3bot_FlowField_Periodic", SEED_POLL_INTERVAL, 0, function()
		if not D3bot.IsEnabledCached then return end
		ensureFresh(false)
	end)
end

if hook and hook.Add then
	hook.Add("PreRestartRound", "D3bot_FlowField_Reset", function()
		FlowField.Invalidate()
	end)
end
