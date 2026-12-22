-- ============================================================================
-- sv_navgraph.lua — Unified INavGraph Polymorphic Adapter
-- Abstracts D3bot custom NavMesh (`D3botNav`) and Valve Source NavMesh (`SourceNav`)
-- behind a single polymorphic interface (`D3bot.NavGraph`).
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.NavGraph = D3bot.NavGraph or {}
local NavGraph = D3bot.NavGraph

local EMPTY_PARAMS = {}

local function isSourceNavNode(node)
	if not node then return false end
	if istable(node) and node.Type == "node" then return false end
	return node.GetCenter ~= nil or node.GetID ~= nil
end

---Returns whether the active navigation backend is Valve's SourceNav.
---@return boolean
function NavGraph.IsSourceNav()
	return not not D3bot.UsingSourceNav
end

---Returns whether the optional native Phase 3 Recast/Detour backend (`gmsv_zsnav`) is active and ready.
---@return boolean
function NavGraph.IsRecastReady()
	return D3bot.RecastNav ~= nil and D3bot.RecastNav.IsActive ~= nil and D3bot.RecastNav.IsActive() == true
end

---Direct 3D position-to-position path query backed by native Recast/Detour when available.
---Returns `(nodes, isPartial)`, or `(nil, false)` to seamlessly fall back to D3botNav/SourceNav.
---@param startPos GVector
---@param endPos GVector
---@param maxPoints number|nil
---@return table|nil
---@return boolean
function NavGraph.FindPosPath(startPos, endPos, maxPoints)
	if not NavGraph.IsRecastReady() then return nil, false end
	return D3bot.RecastNav.FindPathNodes(startPos, endPos, maxPoints)
end

---Returns the world position Vector of `node`.
---@param node any
---@return GVector|nil
function NavGraph.GetNodePos(node)
	if not node then return nil end
	if istable(node) and node.Pos then
		return node.Pos
	end
	if node.GetCenter then
		return node:GetCenter()
	end
	return nil
end

---Returns the metadata table of `node` (always containing a `Params` table).
---@param node any
---@return table
function NavGraph.GetNodeMeta(node)
	if not node then return { Params = EMPTY_PARAMS } end
	if istable(node) and node.Params then
		return node
	end
	if node.GetMetaData then
		local meta = node:GetMetaData()
		if meta then
			meta.Params = meta.Params or {}
			return meta
		end
	end
	return { Params = EMPTY_PARAMS }
end

---Returns the parameter table of `node` (never nil).
---@param node any
---@return table
function NavGraph.GetNodeParams(node)
	if not node then return EMPTY_PARAMS end
	if istable(node) and node.Params then
		return node.Params
	end
	if node.GetMetaData then
		local meta = node:GetMetaData()
		if meta and meta.Params then
			return meta.Params
		end
	end
	return EMPTY_PARAMS
end

---Returns the link object connecting `nodeA` and `nodeB`, or nil if none.
---@param nodeA any
---@param nodeB any
---@return any|nil
function NavGraph.GetLink(nodeA, nodeB)
	if not nodeA or not nodeB then return nil end
	if istable(nodeA) and nodeA.LinkByLinkedNode then
		return nodeA.LinkByLinkedNode[nodeB]
	end
	if nodeA.SharesLink then
		local link = nodeA:SharesLink(nodeB)
		return link or nil
	end
	return nil
end

---Returns the metadata table of `link` (always containing a `Params` table).
---@param link any
---@return table
function NavGraph.GetLinkMeta(link)
	if not link then return { Params = EMPTY_PARAMS } end
	if istable(link) and link.Params then
		return link
	end
	if link.GetMetaData then
		local meta = link:GetMetaData()
		if meta then
			meta.Params = meta.Params or {}
			return meta
		end
	end
	return { Params = EMPTY_PARAMS }
end

---Returns the parameter table of `link` (never nil).
---@param link any
---@return table
function NavGraph.GetLinkParams(link)
	if not link then return EMPTY_PARAMS end
	if istable(link) and link.Params then
		return link.Params
	end
	if link.GetMetaData then
		local meta = link:GetMetaData()
		if meta and meta.Params then
			return meta.Params
		end
	end
	return EMPTY_PARAMS
end

---Returns a stable table key for `node` (node table itself for D3botNav, numeric Area ID for SourceNav).
---Avoids GMod CNavArea userdata wrapper identity mismatches across lookups.
---@param node any
---@return any
function NavGraph.GetNodeKey(node)
	if not node then return nil end
	if isSourceNavNode(node) and node.GetID then
		return node:GetID()
	end
	return node
end

---Returns a stable directed edge key string for `(nodeA, nodeB)` across both D3botNav and SourceNav.
---@param nodeA any
---@param nodeB any
---@return string|nil
function NavGraph.GetEdgeKey(nodeA, nodeB)
	if not nodeA or not nodeB then return nil end
	local kA = (isSourceNavNode(nodeA) and nodeA.GetID and nodeA:GetID())
		or (istable(nodeA) and (nodeA.Id or nodeA.ID))
		or tostring(nodeA)
	local kB = (isSourceNavNode(nodeB) and nodeB.GetID and nodeB:GetID())
		or (istable(nodeB) and (nodeB.Id or nodeB.ID))
		or tostring(nodeB)
	return tostring(kA) .. ">" .. tostring(kB)
end

---Iterates outgoing neighbors of `node` without allocating intermediate arrays.
---@param node any
---@param fn function function(neighborNode, linkOrNil)
function NavGraph.ForEachNeighbor(node, fn)
	if not node or not fn then return end
	if istable(node) and node.LinkByLinkedNode then
		for linkedNode, link in pairs(node.LinkByLinkedNode) do
			fn(linkedNode, link)
		end
		return
	end
	if node.GetAdjacentAreas then
		local adj = node:GetAdjacentAreas()
		if adj then
			for _, adjArea in pairs(adj) do
				local link = node.SharesLink and node:SharesLink(adjArea) or nil
				fn(adjArea, link)
			end
		end
	end
end

---Iterates incoming predecessor neighbors of `node` (for reverse Dijkstra / FlowField).
---On SourceNav, prefers `GetIncomingConnections()` so one-way ledges relax accurately.
---@param node any
---@param fn function function(prevNode, linkOrNil)
function NavGraph.ForEachIncoming(node, fn)
	if not node or not fn then return end
	if istable(node) and node.LinkByLinkedNode then
		for linkedNode, link in pairs(node.LinkByLinkedNode) do
			fn(linkedNode, link)
		end
		return
	end
	local incoming = node.GetIncomingConnections and node:GetIncomingConnections() or nil
	if incoming then
		for _, prevArea in pairs(incoming) do
			local link = prevArea.SharesLink and prevArea:SharesLink(node) or nil
			fn(prevArea, link)
		end
		return
	end
	if node.GetAdjacentAreas then
		local adj = node:GetAdjacentAreas()
		if adj then
			for _, adjArea in pairs(adj) do
				local link = adjArea.SharesLink and adjArea:SharesLink(node) or nil
				fn(adjArea, link)
			end
		end
	end
end

---Returns an array of `{ node = neighborNode, link = linkOrNil }` for `node`.
---@param node any
---@return table
function NavGraph.GetNeighbors(node)
	local neighbors = {}
	NavGraph.ForEachNeighbor(node, function(neighborNode, link)
		neighbors[#neighbors + 1] = { node = neighborNode, link = link }
	end)
	return neighbors
end

---Returns the nearest node/area to `pos` in the active navmesh (with thin-wall brush verification on both D3botNav and SourceNav).
---@param pos GVector
---@return any|nil
function NavGraph.GetNearestNode(pos)
	if not pos then return nil end
	if NavGraph.IsSourceNav() then
		if not (navmesh and navmesh.GetNearestNavArea) then return nil end
		local area = navmesh.GetNearestNavArea(pos)
		if not area or not D3bot.IsBrushWallBetween then
			return area
		end
		local pt = (area.GetClosestPointOnArea and area:GetClosestPointOnArea(pos)) or (area.GetCenter and area:GetCenter())
		if not pt then return area end
		local blocked, startSolid = D3bot.IsBrushWallBetween(pos.x, pos.y, pos.z, pt.x, pt.y, pt.z)
		if not blocked or startSolid then
			return area
		end
		if navmesh.Find then
			local nearby = navmesh.Find(pos, 768, 128, 128) or {}
			local bestArea = nil
			local bestDistSqr = math.huge
			for i = 1, #nearby do
				local cand = nearby[i]
				if cand and cand ~= area then
					local cpt = (cand.GetClosestPointOnArea and cand:GetClosestPointOnArea(pos)) or (cand.GetCenter and cand:GetCenter())
					if cpt then
						local d2 = pos:DistToSqr(cpt)
						if d2 < bestDistSqr then
							local cBlocked = D3bot.IsBrushWallBetween(pos.x, pos.y, pos.z, cpt.x, cpt.y, cpt.z)
							if not cBlocked then
								bestDistSqr = d2
								bestArea = cand
							end
						end
					end
				end
			end
			if bestArea then
				return bestArea
			end
		end
		return area
	end
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if not liveMesh or not liveMesh.GetNearestNodeOrNil then return nil end
	return liveMesh:GetNearestNodeOrNil(pos)
end

---Returns whether `pos` lies inside `node`'s area/bounds (with optional vertical/horizontal margin).
---@param node any
---@param pos GVector
---@param margin number|nil
---@return boolean
function NavGraph.ContainsPos(node, pos, margin)
	if not node or not pos then return false end
	if istable(node) and node.GetContains then
		return node:GetContains(pos, margin)
	end
	if node.Contains then
		if not node:Contains(pos) then return false end
		if margin ~= nil then
			local cp = (node.GetClosestPointOnArea and node:GetClosestPointOnArea(pos))
				or (node.GetCenter and node:GetCenter())
			if cp and math.abs(pos.z - cp.z) > margin then
				return false
			end
		end
		return true
	end
	return false
end

---Returns the closest point on `node`'s area to `pos`.
---@param node any
---@param pos GVector
---@return GVector|nil
function NavGraph.GetClosestPoint(node, pos)
	if not node then return pos end
	if not pos then return NavGraph.GetNodePos(node) end
	if istable(node) and node.GetClosestPointOnArea then
		return node:GetClosestPointOnArea(pos)
	end
	if node.GetClosestPointOnArea then
		return node:GetClosestPointOnArea(pos)
	end
	return NavGraph.GetNodePos(node)
end

---Returns whether `node` is currently blocked for `wave`.
---@param node any
---@param wave number|nil
---@return boolean
function NavGraph.IsNodeBlocked(node, wave)
	if not node then return false end
	local params = NavGraph.GetNodeParams(node)
	if params and params.Volume == "BlockAll" then
		return true
	end
	wave = wave or ((GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0)

	if D3bot.IsNodeBlockedCached then
		return D3bot.IsNodeBlockedCached(node, wave)
	end

	local pos = NavGraph.GetNodePos(node)
	if not pos then return false end
	return D3bot.IsNavMeshNodeBlocked(params, pos, wave)
end

---Queries unified Sunrust-style Volume flags + SourceNav area attributes at `pos`.
---Returns nil when no special volume/zone flags apply (zero-alloc fast path).
---@param pos GVector
---@param out table|nil Optional scratch table to reuse
---@return table|nil flags { BlockAll?, NoJump?, PreferCrouch?, AmbushHint?, Stairs?, Cliff? }
function NavGraph.GetVolumeFlagsAt(pos, out)
	if not pos then return nil end
	local result = nil
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if liveMesh and liveMesh.GetVolumeFlagsAt then
		result = liveMesh:GetVolumeFlagsAt(pos, out)
	end

	if NavGraph.IsSourceNav() and navmesh and navmesh.GetNearestNavArea then
		local area = navmesh.GetNearestNavArea(pos)
		if area and area.HasAttributes then
			local noJump = area:HasAttributes(NAV_MESH_NO_JUMP or 8)
			local crouch = area:HasAttributes(NAV_MESH_CROUCH or 1)
			local stairs = area:HasAttributes(NAV_MESH_STAIRS or 4096)
			local cliff = area:HasAttributes(NAV_MESH_CLIFF or 32768)
			if noJump or crouch or stairs or cliff then
				if not result then
					result = out or {}
					if out then
						for k in pairs(out) do out[k] = nil end
					end
				end
				if noJump then result.NoJump = true end
				if crouch then result.PreferCrouch = true end
				if stairs then result.Stairs = true end
				if cliff then result.Cliff = true end
			end
		end
	end
	return result
end

---Blacklists traversal from `nodeA` to `nodeB` (or the link between them).
---@param nodeA any
---@param nodeB any
function NavGraph.BlacklistEdge(nodeA, nodeB)
	if not nodeA then return end
	-- Support passing a D3bot link directly as first argument if nodeB is nil.
	if not nodeB and istable(nodeA) and nodeA.Type == "link" then
		D3bot.BlacklistLink(nodeA)
		return
	end
	if not nodeB then return end
	if isSourceNavNode(nodeA) or isSourceNavNode(nodeB) then
		D3bot.BlacklistAdjacency(nodeA, nodeB)
	else
		local link = NavGraph.GetLink(nodeA, nodeB)
		if link then
			D3bot.BlacklistLink(link)
		end
	end
end

---Returns whether traversal from `nodeA` to `nodeB` is blacklisted.
---@param nodeA any
---@param nodeB any
---@return boolean
function NavGraph.IsEdgeBlacklisted(nodeA, nodeB)
	if not nodeA then return false end
	if not nodeB and istable(nodeA) and nodeA.Type == "link" then
		if D3bot.IsLinkBlacklisted then
			return D3bot.IsLinkBlacklisted(nodeA)
		end
		return not not (D3bot.BlacklistedLinks and D3bot.BlacklistedLinks[nodeA])
	end
	if not nodeB then return false end
	if isSourceNavNode(nodeA) or isSourceNavNode(nodeB) then
		return D3bot.IsAdjacencyBlacklisted(nodeA, nodeB)
	end
	local link = NavGraph.GetLink(nodeA, nodeB)
	if not link then return false end
	if D3bot.IsLinkBlacklisted then
		return D3bot.IsLinkBlacklisted(link)
	end
	return not not (D3bot.BlacklistedLinks and D3bot.BlacklistedLinks[link])
end

---Finds the best path between `startNode` and `endNode` on the active navmesh.
---@param startNode any
---@param endNode any
---@param pathCostFunc function|nil
---@param heuristicFunc function|nil
---@param abilities table|nil
---@return table|nil
function NavGraph.FindPath(startNode, endNode, pathCostFunc, heuristicFunc, abilities)
	if not startNode or not endNode then return nil end
	if NavGraph.IsSourceNav() or isSourceNavNode(startNode) then
		return D3bot.GetBestValveMeshPathOrNil(startNode, endNode, pathCostFunc, heuristicFunc, abilities)
	end
	return D3bot.GetBestMeshPathOrNil(startNode, endNode, pathCostFunc, heuristicFunc, abilities)
end

---Finds an escape path starting from `startNode` on the active navmesh.
---@param startNode any
---@param maxIterations number|nil
---@param pathCostFunc function|nil
---@param heuristicFunc function|nil
---@param abilities table|nil
---@return table|nil
function NavGraph.FindEscapePath(startNode, maxIterations, pathCostFunc, heuristicFunc, abilities)
	if not startNode then return nil end
	if NavGraph.IsSourceNav() or isSourceNavNode(startNode) then
		return D3bot.GetEscapeValveMeshPathOrNil(startNode, maxIterations, pathCostFunc, heuristicFunc, abilities)
	end
	return D3bot.GetEscapeMeshPathOrNil(startNode, maxIterations, pathCostFunc, heuristicFunc, abilities)
end

---Returns a table or map of all nodes in the active navmesh.
---@return table
function NavGraph.GetAllNodes()
	if NavGraph.IsSourceNav() then
		if navmesh and navmesh.GetAllNavAreas then
			return navmesh.GetAllNavAreas()
		end
		return {}
	end
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if not liveMesh or not liveMesh.NodeById then return {} end
	return liveMesh.NodeById
end
