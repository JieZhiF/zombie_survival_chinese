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

---Apply one exponential decay step (x0.85) to both node heatmaps and link ZombieDeathCost.
function D3bot.DecayMetadataOnce()
	for nodeKey, v in pairs(nodeMetadata) do
		if v.ZombieDeathFactor then
			v.ZombieDeathFactor = v.ZombieDeathFactor * 0.85
			if v.ZombieDeathFactor <= 0.1 then
				v.ZombieDeathFactor = nil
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

hook.Add("Think", (D3bot.BotHooksId or "D3bot") .. "NodeMetadataThink", function()
	-- Active regardless of D3bot.SurvivorsEnabled so zombie death heatmaps decay & refresh cleanly!
	if D3bot.IsEnabledCached == false then return end
	local now = CurTime()

	-- Decay metadata values over time (every 5s)
	if nextNodeMetadataReduce < now then
		nextNodeMetadataReduce = now + 5
		D3bot.DecayMetadataOnce()
	end

	-- Sample player presence into node metadata every 1s via unified D3bot.NavGraph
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
					node = D3bot.GetLiveMapNavMesh():GetNearestNodeOrNil(ply:GetPos())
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
