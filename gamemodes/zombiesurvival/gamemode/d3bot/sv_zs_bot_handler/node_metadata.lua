-- ============================================================================
-- node_metadata.lua — DEbot NavNode / Link Tactical Metadata
-- Unified on D3bot.NavGraph (no duplicated bottom-of-file SourceNav overrides).
-- Fixes #v.PlayerFactorByTeam == 0 (always 0 for hash tables) -> next(...) == nil.
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.NodeMetadata = D3bot.NodeMetadata or {}
D3bot.LinkMetadata = D3bot.LinkMetadata or {}

local nodeMetadata = D3bot.NodeMetadata
local linkMetadata = D3bot.LinkMetadata

local function getNodeMetaTable(node)
	if not node then return nil end
	local nav = D3bot.NavGraph
	if nav and nav.IsSourceNav and nav.IsSourceNav() and nav.GetNodeMeta then
		return nav.GetNodeMeta(node)
	end
	local meta = nodeMetadata[node]
	if not meta then
		meta = {}
		nodeMetadata[node] = meta
	end
	return meta
end

local function getLinkMetaTable(link)
	if not link then return nil end
	local nav = D3bot.NavGraph
	if nav and nav.IsSourceNav and nav.IsSourceNav() and nav.GetLinkMeta then
		return nav.GetLinkMeta(link)
	end
	local meta = linkMetadata[link]
	if not meta then
		meta = {}
		linkMetadata[link] = meta
	end
	return meta
end

---Read-only lookup helper for node metadata across both D3botNav and SourceNav.
---@param node any
---@return table|nil
function D3bot.GetNodeMetadata(node)
	if not node then return nil end
	local nav = D3bot.NavGraph
	if nav and nav.IsSourceNav and nav.IsSourceNav() and nav.GetNodeMeta then
		return nav.GetNodeMeta(node)
	end
	return nodeMetadata[node]
end

---Read-only lookup helper for link metadata across both D3botNav and SourceNav.
---@param link any
---@return table|nil
function D3bot.GetLinkMetadata(link)
	if not link then return nil end
	local nav = D3bot.NavGraph
	if nav and nav.IsSourceNav and nav.IsSourceNav() and nav.GetLinkMeta then
		return nav.GetLinkMeta(link)
	end
	return linkMetadata[link]
end

hook.Add("PreRestartRound", (D3bot.BotHooksId or "D3bot") .. "MetadataReset", function()
	D3bot.NodeMetadata = {}
	D3bot.LinkMetadata = {}
	nodeMetadata = D3bot.NodeMetadata
	linkMetadata = D3bot.LinkMetadata
end)

local nextNodeMetadataReduce = 0
local nextNodeMetadataIncrease = 0

local DEFAULT_LINK_DEATH_COST_CAP = 1200

D3bot.Influence = D3bot.Influence or {}
local INF = D3bot.Influence

local ZERO_INFLUENCE = {
	death = 0,
	fireThreat = 0,
	undeadDensity = 0,
	barricadePressure = 0,
	humanPresence = 0,
}

---Apply one exponential decay step to node heatmaps, Modular Influence Maps, and link ZombieDeathCost.
function D3bot.DecayMetadataOnce()
	for nodeKey, v in pairs(nodeMetadata) do
		if v.ZombieDeathFactor then
			v.ZombieDeathFactor = v.ZombieDeathFactor * 0.85
			if v.ZombieDeathFactor <= 0.1 then
				v.ZombieDeathFactor = nil
			end
		end
		if v.FireThreat then
			v.FireThreat = v.FireThreat * 0.82
			if v.FireThreat <= 0.05 then
				v.FireThreat = nil
			end
		end
		if v.UndeadDensity then
			v.UndeadDensity = v.UndeadDensity * 0.72
			if v.UndeadDensity <= 0.05 then
				v.UndeadDensity = nil
			end
		end
		if v.BarricadePressure then
			v.BarricadePressure = v.BarricadePressure * 0.85
			if v.BarricadePressure <= 0.05 then
				v.BarricadePressure = nil
			end
		end
		if v.PlayerFactorByTeam then
			for teamId, factor in pairs(v.PlayerFactorByTeam) do
				local nextFactor = factor * 0.85
				if nextFactor <= 0.1 then
					v.PlayerFactorByTeam[teamId] = nil
				else
					v.PlayerFactorByTeam[teamId] = nextFactor
				end
			end
			-- Hash table keyed by team IDs: must use next(), never #table
			if next(v.PlayerFactorByTeam) == nil then
				v.PlayerFactorByTeam = nil
			end
		end
		if next(v) == nil then
			nodeMetadata[nodeKey] = nil
		end
	end

	for linkKey, v in pairs(linkMetadata) do
		if v.ZombieDeathCost then
			local decayed = v.ZombieDeathCost * 0.85
			if decayed < 15 then
				v.ZombieDeathCost = nil
			else
				v.ZombieDeathCost = decayed
			end
		end
		if next(v) == nil then
			linkMetadata[linkKey] = nil
		end
	end
end

---Record localized human gunfire / damage threat at `pos` with 1-hop 0.5x neighbor diffusion.
---@param pos GVector
---@param intensity number|nil default 0.35
function INF.RecordFireThreat(pos, intensity)
	if not pos then return end
	local nav = D3bot.NavGraph
	local node = nil
	if nav and nav.GetNearestNode then
		node = nav.GetNearestNode(pos)
	elseif D3bot.GetLiveMapNavMesh then
		local lm = D3bot.GetLiveMapNavMesh()
		node = lm and lm:GetNearestNodeOrNil(pos)
	end
	if not node then return end

	local delta = math.Clamp(tonumber(intensity) or 0.35, 0.05, 1.0)
	local meta = getNodeMetaTable(node)
	if meta then
		nodeMetadata[node] = meta
		meta.FireThreat = math.Clamp((meta.FireThreat or 0) + delta, 0, 1)
	end

	-- 1-hop diffusion (0.5x falloff) so flanking queries sense adjacent killboxes smoothly
	if nav and nav.ForEachNeighbor then
		local spread = delta * 0.5
		nav.ForEachNeighbor(node, function(neighbor)
			if neighbor then
				local nMeta = getNodeMetaTable(neighbor)
				if nMeta then
					nodeMetadata[neighbor] = nMeta
					nMeta.FireThreat = math.Clamp((nMeta.FireThreat or 0) + spread, 0, 1)
				end
			end
		end)
	end
end

---Sample all modular influence layers at a nav node (zero-alloc when empty or when `out` scratch table is provided).
---@param node any
---@param out table|nil
---@return table snapshot { death, fireThreat, undeadDensity, barricadePressure, humanPresence }
function INF.SampleNode(node, out)
	local meta = node and D3bot.GetNodeMetadata(node) or nil
	if not meta then
		if out then
			out.death = 0
			out.fireThreat = 0
			out.undeadDensity = 0
			out.barricadePressure = 0
			out.humanPresence = 0
			return out
		end
		return ZERO_INFLUENCE
	end
	local t = out or {}
	t.death = meta.ZombieDeathFactor or 0
	t.fireThreat = meta.FireThreat or 0
	t.undeadDensity = meta.UndeadDensity or 0
	t.barricadePressure = meta.BarricadePressure or 0
	t.humanPresence = (meta.PlayerFactorByTeam and meta.PlayerFactorByTeam[TEAM_HUMAN or TEAM_SURVIVOR or 4]) or 0
	return t
end

---Sample modular influence layers at world `pos`.
---@param pos GVector
---@param out table|nil
---@return table snapshot
function INF.SamplePos(pos, out)
	if not pos then return INF.SampleNode(nil, out) end
	local nav = D3bot.NavGraph
	local node = nil
	if nav and nav.GetNearestNode then
		node = nav.GetNearestNode(pos)
	elseif D3bot.GetLiveMapNavMesh then
		local lm = D3bot.GetLiveMapNavMesh()
		node = lm and lm:GetNearestNodeOrNil(pos)
	end
	return INF.SampleNode(node, out)
end

---Refresh BarricadePressure layer from WorldCache barricades (throttled; O(#barricades)).
function INF.RefreshBarricadePressure()
	local wc = D3bot.WorldCache
	local barricades = wc and wc.GetBarricades and wc.GetBarricades()
	if not barricades or #barricades == 0 then return end
	local nav = D3bot.NavGraph
	local liveMesh = (not (nav and nav.GetNearestNode)) and D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh() or nil
	if not (nav and nav.GetNearestNode) and not liveMesh then return end

	local limit = math.min(#barricades, 48)
	for i = 1, limit do
		local ent = barricades[i]
		if IsValid(ent) and ent.GetPos then
			local pos = ent:GetPos()
			local node
			if nav and nav.GetNearestNode then
				node = nav.GetNearestNode(pos)
			elseif liveMesh then
				node = liveMesh:GetNearestNodeOrNil(pos)
			end
			if node then
				local meta = getNodeMetaTable(node)
				if meta then
					nodeMetadata[node] = meta
					meta.BarricadePressure = math.Clamp((meta.BarricadePressure or 0) + 0.25, 0, 1)
				end
			end
		end
	end
end

---Combined tactical flank path cost for Utility AI flankers:
---avoids high-lethality links, active human fire killboxes, and overcrowded zombie bottlenecks.
---@param node any
---@param linkedNode any
---@param link any
---@return number extraCost
function INF.GetFlankCost(node, linkedNode, link)
	local cost = 0
	if link then
		local lMeta = D3bot.GetLinkMetadata(link)
		if lMeta and lMeta.ZombieDeathCost then
			cost = cost + lMeta.ZombieDeathCost
		end
	end
	local nMeta = linkedNode and D3bot.GetNodeMetadata(linkedNode) or nil
	if nMeta then
		if nMeta.FireThreat then
			cost = cost + nMeta.FireThreat * 420
		end
		if nMeta.UndeadDensity then
			cost = cost + nMeta.UndeadDensity * 220
		end
	end
	return cost
end

local nextBarricadeInfluence = 0

hook.Add("Think", (D3bot.BotHooksId or "D3bot") .. "NodeMetadataThink", function()
	-- Active regardless of D3bot.SurvivorsEnabled so zombie death heatmaps decay & refresh cleanly!
	if D3bot.IsEnabledCached == false then return end
	local now = CurTime()

	-- Decay metadata values over time (every 5s)
	if nextNodeMetadataReduce < now then
		nextNodeMetadataReduce = now + 5
		D3bot.DecayMetadataOnce()
	end

	-- Refresh barricade pressure map every 2.5s
	if nextBarricadeInfluence < now then
		nextBarricadeInfluence = now + 2.5
		INF.RefreshBarricadePressure()
	end

	-- Sample player presence & zombie congestion density into node metadata every 1s via unified D3bot.NavGraph
	if nextNodeMetadataIncrease < now then
		nextNodeMetadataIncrease = now + 1
		local nav = D3bot.NavGraph
		local players = D3bot.WorldCache and D3bot.WorldCache.GetPlayers() or player.GetAll()
		local living = D3bot.RemoveObsDeadTgts and D3bot.RemoveObsDeadTgts(players) or players

		for i = 1, #living do
			local ply = living[i]
			if IsValid(ply) and ply:Alive() then
				local node
				if nav and nav.GetNearestNode then
					node = nav.GetNearestNode(ply:GetPos())
				elseif D3bot.GetLiveMapNavMesh then
					local lm = D3bot.GetLiveMapNavMesh()
					node = lm and lm:GetNearestNodeOrNil(ply:GetPos())
				end
				if node then
					local meta = getNodeMetaTable(node)
					if meta then
						-- Also mirror into nodeMetadata so decay loop processes SourceNav entries too
						nodeMetadata[node] = meta
						meta.PlayerFactorByTeam = meta.PlayerFactorByTeam or {}
						local teamId = ply:Team()
						local inc = (1 / 15) * (ply.D3bot_Mem and 0.25 or 1)
						meta.PlayerFactorByTeam[teamId] = math.Clamp((meta.PlayerFactorByTeam[teamId] or 0) + inc, 0, 1)
						if teamId == TEAM_UNDEAD then
							meta.UndeadDensity = math.Clamp((meta.UndeadDensity or 0) + 0.18, 0, 1)
						end
					end
				end
			end
		end
	end
end)

function D3bot.LinkMetadata_ZombieDeath(link, raiseCost)
	local meta = getLinkMetaTable(link)
	if not meta then return end
	-- Mirror into linkMetadata so DecayMetadataOnce decays both D3botNav and SourceNav entries
	linkMetadata[link] = meta
	local cap = D3bot.LinkDeathCostCap or DEFAULT_LINK_DEATH_COST_CAP
	meta.ZombieDeathCost = math.min((meta.ZombieDeathCost or 0) + (raiseCost or 0), cap)
end

function D3bot.NodeMetadata_ZombieDeath(node)
	local meta = getNodeMetaTable(node)
	if not meta then return end
	nodeMetadata[node] = meta
	meta.ZombieDeathFactor = math.Clamp((meta.ZombieDeathFactor or 0) + 0.1, 0, 1)
end
