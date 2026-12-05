-- ============================================================================
-- sv_navmesh_validate.lua — DEbot NavMesh Topology/Geometry Validator & Auto-Fix
-- Pure Lua 5.1 / LuaJIT compliant (injectable traceFn & spawnSeeds for L0 tests).
-- ============================================================================

D3bot.NavValidator = D3bot.NavValidator or {}
local Validator = D3bot.NavValidator

local COORD_PARAMS = {
	X = true,
	Y = true,
	Z = true,
	AreaXMin = true,
	AreaXMax = true,
	AreaYMin = true,
	AreaYMax = true,
}

local SPAWN_CLASSES = {
	"info_player_human",
	"info_player_start",
	"info_player_counterterrorist",
	"info_player_undead",
	"info_player_zombie",
	"info_player_terrorist",
	"info_player_undead_boss",
	"info_player_zombie_boss",
}

local MAX_FLOAT_DIST = 48
local MAX_FLAT_LINK_DIST = 650
local MAX_UNMARKED_STEP_UP = 64

local SEVERITY_RANK = {
	error = 1,
	warn = 2,
	info = 3,
}

local function canTraverseDirected(fromNode, toNode, link)
	if not link or not link.Nodes then return false end
	local p = link.Params
	if p and p.Condition == "Blocked" then return false end
	local dir = p and p.Direction
	if dir == nil or dir == "" then return true end
	if dir == "Forward" then
		return link.Nodes[1] == fromNode and link.Nodes[2] == toNode
	elseif dir == "Backward" then
		return link.Nodes[2] == fromNode and link.Nodes[1] == toNode
	end
	return true
end

local function isValidEnumValue(allowedList, val)
	if not allowedList or #allowedList == 0 then return true end
	for i = 1, #allowedList do
		if allowedList[i] == val then return true end
	end
	return false
end

local function collectSpawnSeedNodes(navMesh, spawnSeedsOverride)
	local seeds = {}
	local seen = {}
	if spawnSeedsOverride then
		for i = 1, #spawnSeedsOverride do
			local entry = spawnSeedsOverride[i]
			local node = type(entry) == "table" and entry or (navMesh.NodeById and navMesh.NodeById[entry])
			if node and not seen[node] then
				seen[node] = true
				seeds[#seeds + 1] = node
			end
		end
		return seeds
	end
	if not ents or not ents.FindByClass then return seeds end
	for i = 1, #SPAWN_CLASSES do
		local found = ents.FindByClass(SPAWN_CLASSES[i]) or {}
		for j = 1, #found do
			local ent = found[j]
			if IsValid(ent) and ent.GetPos then
				local nearest = navMesh:GetNearestNodeOrNil(ent:GetPos())
				if nearest and not seen[nearest] then
					seen[nearest] = true
					seeds[#seeds + 1] = nearest
				end
			end
		end
	end
	return seeds
end

---Runs topology, geometry, link, and parameter diagnostics on `navMesh`.
---@param navMesh D3Navmesh
---@param opts table|nil  { spawnSeeds?, traceFn?, maxIssues?, checkGeometry? }
---@return table report
function Validator.Validate(navMesh, opts)
	opts = opts or {}
	local maxIssues = math.max(tonumber(opts.maxIssues) or 256, 1)
	local checkGeometry = opts.checkGeometry ~= false
	local doTrace = opts.traceFn or (util and util.TraceLine)
	local correctParams = (D3bot.Params and D3bot.Params.Correct) or {}

	local issues = {}
	local counts = { total = 0, error = 0, warn = 0, info = 0, byCode = {} }
	local truncated = false

	local function addIssue(code, severity, itemType, itemId, detail)
		counts.total = counts.total + 1
		counts[severity] = (counts[severity] or 0) + 1
		counts.byCode[code] = (counts.byCode[code] or 0) + 1
		if #issues < maxIssues then
			issues[#issues + 1] = {
				code = code,
				severity = severity,
				itemType = itemType,
				itemId = tostring(itemId),
				detail = tostring(detail or ""),
			}
		else
			truncated = true
		end
	end

	if not navMesh or not navMesh.NodeById then
		return { counts = counts, issues = issues, truncated = false }
	end

	local nonOrphanNodes = {}
	local hasLadderByNode = {}

	-- 1. Node topology, area integrity, geometry, and param validation
	for id, node in pairs(navMesh.NodeById) do
		local totalLinks, outDeg, inDeg = 0, 0, 0
		local hasLadder = false
		for neighbor, link in pairs(node.LinkByLinkedNode or {}) do
			totalLinks = totalLinks + 1
			if link.Params and link.Params.Path == "Ladder" then
				hasLadder = true
			end
			if canTraverseDirected(node, neighbor, link) then
				outDeg = outDeg + 1
			end
			if canTraverseDirected(neighbor, node, link) then
				inDeg = inDeg + 1
			end
		end
		hasLadderByNode[node] = hasLadder

		if totalLinks == 0 then
			addIssue("orphan", "warn", "node", id, "孤立节点（0 条连线）")
		else
			nonOrphanNodes[#nonOrphanNodes + 1] = node
			if inDeg > 0 and outDeg == 0 then
				addIssue("dead_end_out", "warn", "node", id, "单向死路（仅入不出，僵尸无法离开）")
			elseif outDeg > 0 and inDeg == 0 then
				addIssue("dead_end_in", "info", "node", id, "单向起点（仅出不入，请确认是否为高台出生点）")
			end
		end

		-- Area integrity check
		local p = node.Params or {}
		local axMin, axMax, ayMin, ayMax = p.AreaXMin, p.AreaXMax, p.AreaYMin, p.AreaYMax
		local areaCount = (axMin ~= nil and 1 or 0) + (axMax ~= nil and 1 or 0) + (ayMin ~= nil and 1 or 0) + (ayMax ~= nil and 1 or 0)
		if areaCount > 0 then
			if areaCount < 4 then
				addIssue("degenerate_area", "error", "node", id, "区域参数不完整（缺少部分 Min/Max 边界）")
			elseif (tonumber(axMin) or 0) >= (tonumber(axMax) or 0) or (tonumber(ayMin) or 0) >= (tonumber(ayMax) or 0) then
				addIssue("degenerate_area", "error", "node", id, "退化区域（AreaMin >= AreaMax）")
			end
		end

		-- Geometry ground/solid check
		if checkGeometry and doTrace and node.Pos then
			local pos = node.Pos
			local tr = doTrace({
				start = Vector(pos.x, pos.y, pos.z + 8),
				endpos = Vector(pos.x, pos.y, pos.z - 128),
				mask = MASK_SOLID_BRUSHONLY or 16395,
			})
			if tr then
				if tr.StartSolid then
					addIssue("buried", "error", "node", id, "节点埋地或嵌入实心墙体（StartSolid）")
				elseif not hasLadder then
					if not tr.Hit or not tr.HitPos then
						addIssue("floating", "warn", "node", id, "悬空节点（下方 128u 内无地面）")
					else
						local drop = pos.z - tr.HitPos.z
						if drop > MAX_FLOAT_DIST then
							addIssue("floating", "warn", "node", id, string.format("悬空节点（离地 %.0fu > %du）", drop, MAX_FLOAT_DIST))
						end
					end
				end
			end
		end

		-- Node parameter validation
		for k, v in pairs(p) do
			if not COORD_PARAMS[k] then
				local allowed = correctParams[k]
				if allowed == nil then
					addIssue("invalid_param", "warn", "node", id, "未知参数键: " .. tostring(k))
				elseif not isValidEnumValue(allowed, v) then
					addIssue("invalid_param", "warn", "node", id, "非法枚举值: " .. tostring(k) .. "=" .. tostring(v))
				end
			end
		end
	end

	-- 2. Disconnected island detection (weak connectivity from spawn seeds or largest component)
	if #nonOrphanNodes > 0 then
		local seeds = collectSpawnSeedNodes(navMesh, opts.spawnSeeds)
		if #seeds > 0 then
			local visited = {}
			local queue = {}
			local head = 1
			for i = 1, #seeds do
				visited[seeds[i]] = true
				queue[#queue + 1] = seeds[i]
			end
			while head <= #queue do
				local curr = queue[head]
				head = head + 1
				for neighbor, link in pairs(curr.LinkByLinkedNode or {}) do
					if not visited[neighbor] and (not link.Params or link.Params.Condition ~= "Blocked") then
						visited[neighbor] = true
						queue[#queue + 1] = neighbor
					end
				end
			end
			for i = 1, #nonOrphanNodes do
				local n = nonOrphanNodes[i]
				if not visited[n] then
					addIssue("island", "error", "node", n.Id, "孤岛节点（与人类/僵尸出生点不连通）")
				end
			end
		elseif #nonOrphanNodes >= 2 then
			local visited = {}
			local components = {}
			local largestIdx = 1
			for i = 1, #nonOrphanNodes do
				local startNode = nonOrphanNodes[i]
				if not visited[startNode] then
					local comp = {}
					local queue = { startNode }
					local head = 1
					visited[startNode] = true
					while head <= #queue do
						local curr = queue[head]
						head = head + 1
						comp[#comp + 1] = curr
						for neighbor, link in pairs(curr.LinkByLinkedNode or {}) do
							if not visited[neighbor] and (not link.Params or link.Params.Condition ~= "Blocked") then
								visited[neighbor] = true
								queue[#queue + 1] = neighbor
							end
						end
					end
					components[#components + 1] = comp
					if #comp > #components[largestIdx] then
						largestIdx = #components
					end
				end
			end
			if #components > 1 then
				for ci = 1, #components do
					if ci ~= largestIdx then
						local comp = components[ci]
						for j = 1, #comp do
							addIssue("island", "error", "node", comp[j].Id, "孤岛节点（脱离主连通分量）")
						end
					end
				end
			end
		end
	end

	-- 3. Link geometry & parameter validation
	for id, link in pairs(navMesh.LinkById or {}) do
		local p = link.Params or {}
		local nodeA = link.Nodes and link.Nodes[1]
		local nodeB = link.Nodes and link.Nodes[2]
		if nodeA and nodeB and nodeA.Pos and nodeB.Pos then
			local hasSpecialMove = (p.Path == "Ladder" or p.Jumping == "Needed" or p.Climbing == "Needed"
				or p.Pouncing == "Needed" or p.CrabPouncing == "Needed")
			if not hasSpecialMove then
				local dx = nodeA.Pos.x - nodeB.Pos.x
				local dy = nodeA.Pos.y - nodeB.Pos.y
				local dzAbs = math.abs(nodeA.Pos.z - nodeB.Pos.z)
				local dist = math.sqrt(dx * dx + dy * dy + dzAbs * dzAbs)
				if dist > MAX_FLAT_LINK_DIST then
					addIssue("steep_or_long_link", "warn", "link", id, string.format("超长连线 %.0fu (>%du)", dist, MAX_FLAT_LINK_DIST))
				elseif dzAbs > MAX_UNMARKED_STEP_UP then
					local isPureDownDrop = (p.Direction == "Forward" and nodeA.Pos.z > nodeB.Pos.z)
						or (p.Direction == "Backward" and nodeB.Pos.z > nodeA.Pos.z)
					if not isPureDownDrop then
						addIssue("steep_or_long_link", "warn", "link", id, string.format("陡峭高差 %.0fu 未标 Jumping/Ladder", dzAbs))
					end
				end
			end
		end

		for k, v in pairs(p) do
			local allowed = correctParams[k]
			if allowed == nil then
				addIssue("invalid_param", "warn", "link", id, "未知参数键: " .. tostring(k))
			elseif not isValidEnumValue(allowed, v) then
				addIssue("invalid_param", "warn", "link", id, "非法枚举值: " .. tostring(k) .. "=" .. tostring(v))
			end
		end
	end

	table.sort(issues, function(a, b)
		local ra = SEVERITY_RANK[a.severity] or 9
		local rb = SEVERITY_RANK[b.severity] or 9
		if ra ~= rb then return ra < rb end
		if a.code ~= b.code then return a.code < b.code end
		return a.itemId < b.itemId
	end)

	return {
		counts = counts,
		issues = issues,
		truncated = truncated,
	}
end

---Applies safe, deterministic cleanup fixes to `navMesh` (caller should snapshot Undo first).
---@param navMesh D3Navmesh
---@param fixMode string|nil  "all_safe" | "orphans" | "degenerate_areas" | "invalid_params"
---@return table stats
function Validator.AutoFix(navMesh, fixMode)
	fixMode = fixMode or "all_safe"
	local stats = {
		removedOrphans = 0,
		fixedAreas = 0,
		cleanedParams = 0,
		totalChanged = 0,
	}
	if not navMesh or not navMesh.NodeById then return stats end

	local doAreas = (fixMode == "all_safe" or fixMode == "degenerate_areas")
	local doParams = (fixMode == "all_safe" or fixMode == "invalid_params")
	local doOrphans = (fixMode == "all_safe" or fixMode == "orphans")
	local correctParams = (D3bot.Params and D3bot.Params.Correct) or {}

	if doAreas then
		for _, node in pairs(navMesh.NodeById) do
			local p = node.Params or {}
			local axMin, axMax, ayMin, ayMax = p.AreaXMin, p.AreaXMax, p.AreaYMin, p.AreaYMax
			local areaCount = (axMin ~= nil and 1 or 0) + (axMax ~= nil and 1 or 0) + (ayMin ~= nil and 1 or 0) + (ayMax ~= nil and 1 or 0)
			if areaCount > 0 then
				if areaCount < 4 then
					for _, k in ipairs{ "AreaXMin", "AreaXMax", "AreaYMin", "AreaYMax" } do
						node:SetParam(k, "")
					end
					stats.fixedAreas = stats.fixedAreas + 1
				else
					local x1, x2 = tonumber(axMin) or 0, tonumber(axMax) or 0
					local y1, y2 = tonumber(ayMin) or 0, tonumber(ayMax) or 0
					if x1 == x2 or y1 == y2 then
						for _, k in ipairs{ "AreaXMin", "AreaXMax", "AreaYMin", "AreaYMax" } do
							node:SetParam(k, "")
						end
						stats.fixedAreas = stats.fixedAreas + 1
					elseif x1 > x2 or y1 > y2 then
						if x1 > x2 then
							node:SetParam("AreaXMin", x2)
							node:SetParam("AreaXMax", x1)
						end
						if y1 > y2 then
							node:SetParam("AreaYMin", y2)
							node:SetParam("AreaYMax", y1)
						end
						stats.fixedAreas = stats.fixedAreas + 1
					end
				end
			end
		end
	end

	if doParams then
		local function cleanItemParams(item, skipCoords)
			local toRemove = {}
			for k, v in pairs(item.Params or {}) do
				if not (skipCoords and COORD_PARAMS[k]) then
					local allowed = correctParams[k]
					if allowed == nil or not isValidEnumValue(allowed, v) then
						toRemove[#toRemove + 1] = k
					end
				end
			end
			for i = 1, #toRemove do
				item:SetParam(toRemove[i], "")
				stats.cleanedParams = stats.cleanedParams + 1
			end
		end
		for _, node in pairs(navMesh.NodeById) do
			cleanItemParams(node, true)
		end
		for _, link in pairs(navMesh.LinkById or {}) do
			cleanItemParams(link, false)
		end
	end

	if doOrphans then
		local orphans = {}
		for _, node in pairs(navMesh.NodeById) do
			if next(node.LinkByLinkedNode or {}) == nil then
				orphans[#orphans + 1] = node
			end
		end
		for i = 1, #orphans do
			orphans[i]:Remove()
			stats.removedOrphans = stats.removedOrphans + 1
		end
	end

	stats.totalChanged = stats.removedOrphans + stats.fixedAreas + stats.cleanedParams
	if stats.totalChanged > 0 and navMesh.InvalidateCache then
		navMesh:InvalidateCache()
	end
	return stats
end
