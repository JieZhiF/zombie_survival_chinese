local mathSqrt = math.sqrt
local mathFloor = math.floor
local mathMin = math.min
local mathMax = math.max
local mathAbs = math.abs

return function(lib)
	local from = lib.From

	lib.NavMeshMeta = { __index = {} }
	lib.NavMeshItemMeta = { __index = {} }
	lib.NavMeshNodeMeta = {
		__index = setmetatable({ Type = "node" }, lib.NavMeshItemMeta),
		__tostring = function(node) return "N" .. node.Id end,
	}
	lib.NavMeshLinkMeta = {
		__index = setmetatable({ Type = "link" }, lib.NavMeshItemMeta),
		__tostring = function(link) return link.Id end,
	}

	---@class D3Navmesh
	---@field public ItemById table<any, D3NavmeshItem>
	---@field public NodeById table<any, D3NavmeshNode>
	---@field public LinkById table<any, D3NavmeshLink>
	---@field public Params table<string, number|string>
	---@field public NextNodeId number
	---@field public SpatialGrid table<number, table<number, table<D3NavmeshNode, boolean>>>
	---@field public NodeCells table<D3NavmeshNode, table>
	local fallback = lib.NavMeshMeta.__index

	---@class D3NavmeshItem
	---@field public GetFocusPos function
	---@field public ShouldDraw function
	---@field public NavMesh D3Navmesh
	---@field public Id number|string
	---@field public Pos GVector
	---@field public PosX number
	---@field public PosY number
	---@field public PosZ number
	---@field public Params table<string, number|string>
	local itemFallback = lib.NavMeshItemMeta.__index

	---@class D3NavmeshNode : D3NavmeshItem
	---@field public HasArea boolean
	---@field public LinkByLinkedNode table<D3NavmeshNode, D3NavmeshLink>
	local nodeFallback = lib.NavMeshNodeMeta.__index

	---@class D3NavmeshLink : D3NavmeshItem
	local linkFallback = lib.NavMeshLinkMeta.__index

	lib.BotNodeMinProximitySqr = 40 * 40
	lib.SpatialGridCellSize = 256
	lib.SpatialGridCellHeight = 128

	lib.MapNavMeshNetworkStr = (lib.NetMsg and lib.NetMsg.NAVMESH) or "D3bot Map NavMesh"

	lib.NavMeshItemsSeparator = "\n"
	lib.NavMeshItemsSeparatorOld = ";"
	lib.NavMeshItemIdParamsPairSeparator = ":"
	lib.NavMeshItemParamsSeparator = ","
	lib.NavMeshItemParamNameNumPairSeparator = "="
	lib.NavMeshLinkNodesSeparator = "-"

	lib.Params = {
		Correct = {
			Jump = { "Disabled", "Always" },
			JumpTo = { "Disabled", "Always", "Close" },
			Duck = { "Disabled", "Always" },
			DuckTo = { "Disabled", "Always", "Close" },
			Wall = { "Suicide", "Retarget" },
			See = { "Disabled" },
			Aim = { "Straight" },
			AimTo = { "Straight" },
			Cost = {},
			Condition = { "Unblocked", "Blocked", "MapUnblocked" },
			BlockEntity = {},
			BlockRadius = {},
			BlockBeforeWave = {},
			BlockAfterWave = {},
			Direction = { "Forward", "Backward" },
			Walking = { "Needed" },
			Pouncing = { "Needed" },
			CrabPouncing = { "Needed" },
			Climbing = { "Needed" },
			Jumping = { "Needed" },
			Path = { "Ladder" },
			Ladder = { "NoDismount" },
			MaxHeight = {},
			MaxWidth = {},
			DMGPerSecond = {},
			BotMod = {},
			Volume = { "BlockAll", "NoJump", "PreferCrouch", "AmbushHint" },
			VolumeZMin = {},
			VolumeZMax = {},
		},
		Replace = {
			Unidir = "Direction",
		},
	}

	lib.NavmeshParams = {
		Correct = {
			BotMod = {},
			ZPP = {},
			ZPPM = {},
			ZPPW = {},
			ZPM = {},
			ZPW = {},
			SPP = {},
			SCA = {},
		},
		Replace = {},
	}

	function lib.NormalizeParam(name, numOrSerializedNumOrStrOrEmpty)
		for k, v in pairs(lib.Params.Replace) do
			if k:lower() == name:lower() then
				name = v
				break
			end
		end
		for k, v in pairs(lib.Params.Correct) do
			if k:lower() == name:lower() then
				name = k
				if type(numOrSerializedNumOrStrOrEmpty) == "string" then
					for _, v2 in pairs(v) do
						if v2:lower() == numOrSerializedNumOrStrOrEmpty:lower() then
							numOrSerializedNumOrStrOrEmpty = v2
							break
						end
					end
				end
				break
			end
		end
		return name, numOrSerializedNumOrStrOrEmpty
	end

	function lib.NormalizeNavmeshParam(name, numOrSerializedNumOrStrOrEmpty)
		for k, v in pairs(lib.NavmeshParams.Replace) do
			if k:lower() == name:lower() then
				name = v
				break
			end
		end
		for k, v in pairs(lib.NavmeshParams.Correct) do
			if k:lower() == name:lower() then
				name = k
				if type(numOrSerializedNumOrStrOrEmpty) == "string" then
					for _, v2 in pairs(v) do
						if v2:lower() == numOrSerializedNumOrStrOrEmpty:lower() then
							numOrSerializedNumOrStrOrEmpty = v2
							break
						end
					end
				end
				break
			end
		end
		return name, numOrSerializedNumOrStrOrEmpty
	end

	-- ============================================================================
	-- 3D Spatial Hash Grid Helpers (XY CellSize = 256, Z CellHeight = 128)
	-- ============================================================================
	local CELL_SIZE = lib.SpatialGridCellSize
	local INV_CELL_SIZE = 1 / CELL_SIZE
	local CELL_HEIGHT = lib.SpatialGridCellHeight or 128
	local INV_CELL_HEIGHT = 1 / CELL_HEIGHT
	local MAX_SPAN_CELLS = 32

	local function removeNodeFromGrid(navMesh, node)
		if not navMesh or not navMesh.NodeCells then return end
		local cells = navMesh.NodeCells[node]
		if not cells then return end
		for i = 1, #cells do
			cells[i][node] = nil
		end
		navMesh.NodeCells[node] = nil
	end

	local function updateNodeInGrid(navMesh, node)
		if not navMesh or not navMesh.SpatialGrid then return end
		removeNodeFromGrid(navMesh, node)

		local posX = node.PosX or 0
		local posY = node.PosY or 0
		local posZ = node.PosZ or 0
		local minX, maxX = posX, posX
		local minY, maxY = posY, posY

		if node.HasArea then
			local params = node.Params
			local axMin = params.AreaXMin or posX
			local axMax = params.AreaXMax or posX
			local ayMin = params.AreaYMin or posY
			local ayMax = params.AreaYMax or posY
			if axMin < minX then minX = axMin end
			if axMax > maxX then maxX = axMax end
			if ayMin < minY then minY = ayMin end
			if ayMax > maxY then maxY = ayMax end
		end

		local cxMin = mathFloor(minX * INV_CELL_SIZE)
		local cxMax = mathFloor(maxX * INV_CELL_SIZE)
		local cyMin = mathFloor(minY * INV_CELL_SIZE)
		local cyMax = mathFloor(maxY * INV_CELL_SIZE)
		local cz = mathFloor(posZ * INV_CELL_HEIGHT)

		if cxMax - cxMin > MAX_SPAN_CELLS then cxMax = cxMin + MAX_SPAN_CELLS end
		if cyMax - cyMin > MAX_SPAN_CELLS then cyMax = cyMin + MAX_SPAN_CELLS end

		local grid = navMesh.SpatialGrid
		local cells = {}
		for cx = cxMin, cxMax do
			local col = grid[cx]
			if not col then
				col = {}
				grid[cx] = col
			end
			for cy = cyMin, cyMax do
				local zCol = col[cy]
				if not zCol then
					zCol = {}
					col[cy] = zCol
				end
				local bucket = zCol[cz]
				if not bucket then
					bucket = {}
					zCol[cz] = bucket
				end
				bucket[node] = true
				cells[#cells + 1] = bucket
			end
		end
		navMesh.NodeCells[node] = cells
	end

	local function updateVolumeIndex(navMesh, node)
		if not navMesh or not navMesh.VolumeNodes then return end
		local vol = node.Params and node.Params.Volume
		if vol and vol ~= "" then
			navMesh.VolumeNodes[node] = vol
		else
			navMesh.VolumeNodes[node] = nil
		end
	end

	function lib.NewNavMesh()
		return setmetatable({
			ItemById = {},
			NodeById = {},
			LinkById = {},
			Params = {},
			NextNodeId = 1,
			SpatialGrid = {},
			NodeCells = {},
			VolumeNodes = {},
		}, lib.NavMeshMeta)
	end

	local function newItem(navMesh, id, isNode)
		local r = {
			NavMesh = navMesh,
			Id = id,
			Params = {},
		}
		if isNode then
			r.Pos = Vector(0, 0, 0)
			r.PosX = 0
			r.PosY = 0
			r.PosZ = 0
		end
		navMesh.ItemById[id] = r
		return r
	end

	---Invalidates the cache(s) of the navmesh.
	function fallback:InvalidateCache()
		for _, link in pairs(self.LinkById) do
			link.CachedDist = nil
			link.CachedZDiff = nil
		end
	end

	---Deep-copies the NavMesh (nodes, links, map Params, NextNodeId, and spatial hash).
	---@return D3Navmesh
	function fallback:Clone()
		local copy = lib.NewNavMesh()
		copy.NextNodeId = self.NextNodeId or 1

		for k, v in pairs(self.Params) do
			copy.Params[k] = v
		end

		for id, node in pairs(self.NodeById) do
			local clonedNode = copy:ForceGetNode(id)
			for k, v in pairs(node.Params) do
				clonedNode.Params[k] = v
			end
			local px = tonumber(node.Params.X) or node.PosX or 0
			local py = tonumber(node.Params.Y) or node.PosY or 0
			local pz = tonumber(node.Params.Z) or node.PosZ or 0
			clonedNode.PosX = px
			clonedNode.PosY = py
			clonedNode.PosZ = pz
			clonedNode.Pos = Vector(px, py, pz)
			clonedNode.HasArea = not not (
				clonedNode.Params.AreaXMin
				and clonedNode.Params.AreaXMax
				and clonedNode.Params.AreaYMin
				and clonedNode.Params.AreaYMax
			)
			updateNodeInGrid(copy, clonedNode)
			updateVolumeIndex(copy, clonedNode)
		end

		for _, link in pairs(self.LinkById) do
			local nodeA = link.Nodes and link.Nodes[1]
			local nodeB = link.Nodes and link.Nodes[2]
			if nodeA and nodeB then
				local clonedA = copy.NodeById[nodeA.Id]
				local clonedB = copy.NodeById[nodeB.Id]
				if clonedA and clonedB then
					local clonedLink = copy:ForceGetLink(clonedA, clonedB)
					if clonedLink then
						for k, v in pairs(link.Params) do
							clonedLink.Params[k] = v
						end
					end
				end
			end
		end

		if (self.NextNodeId or 1) > copy.NextNodeId then
			copy.NextNodeId = self.NextNodeId
		end

		return copy
	end

	function fallback:ForceGetItem(id)
		return isnumber(id) and self:ForceGetNode(id) or self:ForceGetLink(id)
	end

	function fallback:NewNode()
		local id = self.NextNodeId or 1
		while self.NodeById[id] or self.ItemById[id] do
			id = id + 1
		end
		self.NextNodeId = id + 1
		return self:ForceGetNode(id)
	end

	function fallback:ForceGetNode(id)
		if isnumber(id) and id >= (self.NextNodeId or 1) then
			self.NextNodeId = mathFloor(id) + 1
		end
		local existing = self.NodeById[id]
		if existing then return existing end
		---@type D3NavmeshNode
		local r = setmetatable(newItem(self, id, true), lib.NavMeshNodeMeta)
		r.LinkByLinkedNode = {}
		self.NodeById[id] = r
		updateNodeInGrid(self, r)
		return r
	end

	function fallback:ForceGetLink(idOrNodeA, nilOrNodeB)
		local nodeA, nodeB
		if nilOrNodeB == nil then
			local id = idOrNodeA
			local serializedNodeIds = id:Split(lib.NavMeshLinkNodesSeparator)
			if #serializedNodeIds ~= 2 then error("Link must have exactly 2 nodes to link.", 2) end
			local idA = tonumber(serializedNodeIds[1])
			local idB = tonumber(serializedNodeIds[2])
			if not idA or not idB then error("Invalid node ID.", 2) end
			nodeA = self:ForceGetNode(idA)
			nodeB = self:ForceGetNode(idB)
		else
			nodeA = idOrNodeA
			nodeB = nilOrNodeB
		end
		if not nodeA or not nodeB or nodeA == nodeB then return nil end
		local r = nodeA.LinkByLinkedNode[nodeB]
		if r then return r end
		local id = nodeA.Id .. lib.NavMeshLinkNodesSeparator .. nodeB.Id
		---@type D3NavmeshLink
		r = setmetatable(newItem(self, id, false), lib.NavMeshLinkMeta)
		r.Nodes = { nodeA, nodeB }
		lib.TwoWay(nodeA, nodeB, function(node, linkedNode) node.LinkByLinkedNode[linkedNode] = r end)
		self.LinkById[id] = r
		return r
	end

	function fallback:SetParam(name, numOrSerializedNumOrStrOrEmpty)
		if name == "" then error("Name is empty.", 2) end
		name, numOrSerializedNumOrStrOrEmpty = lib.NormalizeNavmeshParam(name, numOrSerializedNumOrStrOrEmpty)
		if numOrSerializedNumOrStrOrEmpty == "" or numOrSerializedNumOrStrOrEmpty == nil then
			self.Params[name] = nil
			return
		end
		local numOrStr = tonumber(numOrSerializedNumOrStrOrEmpty) or numOrSerializedNumOrStrOrEmpty
		if (name .. (isstring(numOrStr) and numOrStr or "")):find("[^%w_]") then
			error("Only alphanumeric letters and underscore allowed in name and string values.", 2)
		end
		self.Params[name] = numOrStr
	end

	local isSpatialParam = {
		X = true,
		Y = true,
		Z = true,
		AreaXMin = true,
		AreaXMax = true,
		AreaYMin = true,
		AreaYMax = true,
	}

	local function itemParamChanged(item, paramName)
		if item.Type ~= "node" then return end
		local params = item.Params
		if paramName == "X" or paramName == "Y" or paramName == "Z" then
			local px = tonumber(params.X) or 0
			local py = tonumber(params.Y) or 0
			local pz = tonumber(params.Z) or 0
			item.PosX = px
			item.PosY = py
			item.PosZ = pz
			item.Pos = Vector(px, py, pz)
		end
		item.HasArea = not not (params.AreaXMin and params.AreaXMax and params.AreaYMin and params.AreaYMax)
		if isSpatialParam[paramName] and item.NavMesh then
			updateNodeInGrid(item.NavMesh, item)
		end
		if paramName == "Volume" and item.NavMesh then
			updateVolumeIndex(item.NavMesh, item)
		end
	end

	function itemFallback:SetParam(name, numOrSerializedNumOrStrOrEmpty)
		if name == "" then error("Name is empty.", 2) end
		name, numOrSerializedNumOrStrOrEmpty = lib.NormalizeParam(name, numOrSerializedNumOrStrOrEmpty)
		if numOrSerializedNumOrStrOrEmpty == "" or numOrSerializedNumOrStrOrEmpty == nil then
			self.Params[name] = nil
			itemParamChanged(self, name)
			return
		end
		local numOrStr = tonumber(numOrSerializedNumOrStrOrEmpty) or numOrSerializedNumOrStrOrEmpty
		if (name .. (isstring(numOrStr) and numOrStr or "")):find("[^%w_]") then
			error("Only alphanumeric letters and underscore allowed in name and string values.", 2)
		end
		self.Params[name] = numOrStr
		itemParamChanged(self, name)
	end

	---Returns a point that lies on the node's area, and is closest to the given position pos.
	---Always uses the node's Z coordinate (`self.Pos.z`).
	---@param pos GVector
	---@return GVector
	function nodeFallback:GetClosestPointOnArea(pos)
		if not self.HasArea then return self.Pos end
		local posX, posY = pos:Unpack()

		local params = self.Params
		local areaXMin = params.AreaXMin
		local areaXMax = params.AreaXMax
		local areaYMin = params.AreaYMin
		local areaYMax = params.AreaYMax

		posX = (posX > areaXMax and areaXMax) or (posX < areaXMin and areaXMin) or posX
		posY = (posY > areaYMax and areaYMax) or (posY < areaYMin and areaYMin) or posY

		return Vector(posX, posY, self.PosZ or self.Pos.z)
	end

	function nodeFallback:GetFocusPos() return self.Pos end
	function linkFallback:GetFocusPos() return LerpVector(0.5, self.Nodes[1].Pos, self.Nodes[2].Pos) end

	function linkFallback:GetParam(name)
		return self.Params[name] or self.Nodes[1].Params[name] or self.Nodes[2].Params[name]
	end

	---@param pos GVector
	---@param verticalLimit number?
	---@return boolean
	function nodeFallback:GetContains(pos, verticalLimit)
		local nodeZ = self.PosZ or self.Pos.z
		if verticalLimit and mathAbs(pos.z - nodeZ) > verticalLimit then
			return false
		end
		if not self.HasArea then
			local dx = pos.x - (self.PosX or self.Pos.x)
			local dy = pos.y - (self.PosY or self.Pos.y)
			return (dx * dx + dy * dy) < lib.BotNodeMinProximitySqr
		end
		local params = self.Params
		return pos.x >= params.AreaXMin
			and pos.x <= params.AreaXMax
			and pos.y >= params.AreaYMin
			and pos.y <= params.AreaYMax
	end

	function nodeFallback:IsViewBlocked(eyePos)
		local tr = util.TraceLine({
			start = eyePos,
			endpos = self.Pos,
			mask = MASK_SOLID_BRUSHONLY,
		})
		return tr and tr.Fraction <= 0.98 or false
	end
	function nodeFallback:ShouldDraw(eyePos)
		if not self:IsViewBlocked(eyePos) then return true end
		for node in pairs(self.LinkByLinkedNode) do
			if not node:IsViewBlocked(eyePos) then return true end
		end
		return false
	end
	function linkFallback:ShouldDraw(eyePos)
		for _, node in ipairs(self.Nodes) do
			if not node:ShouldDraw(eyePos) then return false end
		end
		return true
	end

	function fallback:GetCursoredItemOrNil(pl)
		local oldDraw = pl:GetInfoNum("d3bot_navmeshing_smartdraw", 1) == 0
		local drawDist = pl:GetInfoNum("d3bot_navmeshing_drawdistance", 0)
		local maxDrawingDistanceSqr = drawDist > 0 and (drawDist * drawDist) or 0
		local relAngMin = 5
		local cursoredItemOrNil
		local eyePos, eyeAngs = pl:EyePos(), pl:EyeAngles()
		local inViewRange = true
		for _, item in pairs(self.ItemById) do
			local focusPos = item:GetFocusPos()
			if maxDrawingDistanceSqr > 0 then
				inViewRange = focusPos:DistToSqr(eyePos) <= maxDrawingDistanceSqr
			end

			if inViewRange then
				local angs = (focusPos - eyePos):Angle()
				local relP = math.AngleDifference(eyeAngs.p, angs.p)
				local relY = math.AngleDifference(eyeAngs.y, angs.y)
				local relAng = mathSqrt(relP * relP + relY * relY)
				if relAng < relAngMin and (oldDraw or item:ShouldDraw(eyePos)) then
					cursoredItemOrNil = item
					relAngMin = relAng
				end
			end
		end
		return cursoredItemOrNil
	end

	local WALL_TRACE_Z_OFFSET = 28
	local WALL_TRACE_Z_HIGH = 34
	local WALL_CHECK_MAX_DIST_SQR = 4096 * 4096
	local WALL_FALLBACK_RADIUS_MIN = 768
	local WALL_CANDIDATE_MAX_CHECKS = 256

	---Returns (blocked: boolean, startSolid: boolean) using dual-height (step-safe 28u + crouch-ceiling 34u) brush-only traces.
	local function checkBrushWallBetween(ax, ay, az, bx, by, bz)
		if not (util and util.TraceLine and Vector) then return false, false end
		local dx, dy, dz = bx - ax, by - ay, bz - az
		if (dx * dx + dy * dy) <= 14 * 14 and mathAbs(dz) <= 36 then
			return false, false
		end
		local mask = MASK_SOLID_BRUSHONLY or 16395
		local tr = util.TraceLine({
			start = Vector(ax, ay, az + WALL_TRACE_Z_OFFSET),
			endpos = Vector(bx, by, bz + WALL_TRACE_Z_OFFSET),
			mask = mask,
		})
		if not tr then return false, false end
		if tr.StartSolid then return true, true end
		if tr.Hit == true and (tr.Fraction or 0) < 0.98 then
			return true, false
		end
		-- Secondary height below crouch ceiling (34u < 36u) to catch half-walls, window sills, and upper ledges.
		local trHigh = util.TraceLine({
			start = Vector(ax, ay, az + WALL_TRACE_Z_HIGH),
			endpos = Vector(bx, by, bz + WALL_TRACE_Z_HIGH),
			mask = mask,
		})
		if trHigh and not trHigh.StartSolid and trHigh.Hit == true and (trHigh.Fraction or 0) < 0.98 then
			return true, false
		end
		return false, false
	end
	lib.IsBrushWallBetween = checkBrushWallBetween

	---Queries Sunrust-style spatial correction Volumes overlapping `pos`.
	---Returns nil when no Volumes match (zero allocations on maps without Volumes).
	---@param pos GVector
	---@param out table|nil Optional scratch table to fill & reuse
	---@return table|nil flags { BlockAll?, NoJump?, PreferCrouch?, AmbushHint? }
	function fallback:GetVolumeFlagsAt(pos, out)
		local vols = self.VolumeNodes
		if not vols or next(vols) == nil or not pos then return nil end
		local px, py, pz
		if pos.Unpack then
			px, py, pz = pos:Unpack()
		else
			px, py, pz = pos.x or 0, pos.y or 0, pos.z or 0
		end
		local matched = nil
		for node, volType in pairs(vols) do
			local p = node.Params
			if p then
				local nodeZ = node.PosZ or (node.Pos and node.Pos.z) or 0
				local zMin = tonumber(p.VolumeZMin) or (nodeZ - 16)
				local zMax = tonumber(p.VolumeZMax) or (nodeZ + 96)
				if pz >= zMin and pz <= zMax then
					local insideXY = false
					if node.HasArea then
						insideXY = px >= p.AreaXMin and px <= p.AreaXMax and py >= p.AreaYMin and py <= p.AreaYMax
					else
						local dx = px - (node.PosX or 0)
						local dy = py - (node.PosY or 0)
						insideXY = (dx * dx + dy * dy) <= lib.BotNodeMinProximitySqr
					end
					if insideXY then
						if not matched then
							matched = out or {}
							if out then
								for k in pairs(out) do out[k] = nil end
							end
						end
						matched[volType] = true
					end
				end
			end
		end
		return matched
	end

	---Returns the node that is closest to the given position using the 3D Spatial Hash Grid
	---with mathematically exact expanding-ring termination, linear fallback, BlockAll volume exclusion,
	---and thin-wall brush LOS verification.
	---@param pos GVector
	---@param opts table|nil
	---@return D3NavmeshNode|nil
	function fallback:GetNearestNodeOrNil(pos, opts)
		if not pos then return nil end
		local posX, posY, posZ
		if pos.Unpack then
			posX, posY, posZ = pos:Unpack()
		else
			posX, posY, posZ = pos.x or 0, pos.y or 0, pos.z or 0
		end
		local includeBlocked = opts and opts.includeBlockedVolumes == true

		local nearestNodeOrNil
		local bestX, bestY, bestZ = 0, 0, 0
		local distSqrMin = math.huge
		local distMin = math.huge
		local distMinNeg = -distMin
		local foundInGrid = false

		local grid = self.SpatialGrid
		local centerCellX, centerCellY, centerCellZ
		if grid and next(grid) ~= nil then
			centerCellX = mathFloor(posX * INV_CELL_SIZE)
			centerCellY = mathFloor(posY * INV_CELL_SIZE)
			centerCellZ = mathFloor(posZ * INV_CELL_HEIGHT)
			local seen = {}
			local maxRings = 8

			for r = 0, maxRings do
				-- Exact 3D shell expansion: cover all Z buckets reachable within current horizontal ring radius
				local zSpan = mathMin(6, r * 2 + 1)
				for cx = centerCellX - r, centerCellX + r do
					local col = grid[cx]
					if col then
						local isBorderX = (cx == centerCellX - r) or (cx == centerCellX + r)
						for cy = centerCellY - r, centerCellY + r do
							local zCol = col[cy]
							if zCol then
								local isBorderXY = isBorderX or (cy == centerCellY - r) or (cy == centerCellY + r)
								for cz = centerCellZ - zSpan, centerCellZ + zSpan do
									local isBorderZ = (r == 0) or (mathAbs(cz - centerCellZ) >= (r * 2 - 1))
									if isBorderXY or isBorderZ then
										local bucket = zCol[cz]
										if bucket then
											for node in pairs(bucket) do
												if not seen[node] then
													seen[node] = true
													if includeBlocked or not (node.Params and node.Params.Volume == "BlockAll") then
														local nodeX = node.PosX
														local nodeY = node.PosY
														local nodeZ = node.PosZ
														if not nodeX then
															nodeX, nodeY, nodeZ = node.Pos:Unpack()
														end

														if node.HasArea then
															local params = node.Params
															local areaXMin = params.AreaXMin
															local areaXMax = params.AreaXMax
															local areaYMin = params.AreaYMin
															local areaYMax = params.AreaYMax

															nodeX = (posX > areaXMax and areaXMax) or (posX < areaXMin and areaXMin) or posX
															nodeY = (posY > areaYMax and areaYMax) or (posY < areaYMin and areaYMin) or posY
														end

														local diffX = posX - nodeX
														if diffX < distMin and diffX > distMinNeg then
															local diffY = posY - nodeY
															if diffY < distMin and diffY > distMinNeg then
																local diffZ = posZ - nodeZ
																if diffZ < distMin and diffZ > distMinNeg then
																	local distSqr = diffX * diffX + diffY * diffY + diffZ * diffZ
																	if distSqr < distSqrMin then
																		nearestNodeOrNil = node
																		bestX, bestY, bestZ = nodeX, nodeY, nodeZ
																		distSqrMin = distSqr
																		distMin = mathSqrt(distSqr)
																		distMinNeg = -distMin
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end

				-- Any cell outside shell r has distance >= min(r * CELL_SIZE, zSpan * CELL_HEIGHT) == r * CELL_SIZE.
				if nearestNodeOrNil and (r * CELL_SIZE) >= distMin then
					foundInGrid = true
					break
				end
			end
		end

		-- Fallback linear scan when grid is empty or nearest node lies beyond maxRings * CELL_SIZE.
		if not foundInGrid then
			for _, node in pairs(self.NodeById) do
				if includeBlocked or not (node.Params and node.Params.Volume == "BlockAll") then
					local nodeX = node.PosX
					local nodeY = node.PosY
					local nodeZ = node.PosZ
					if not nodeX then
						nodeX, nodeY, nodeZ = node.Pos:Unpack()
					end

					if node.HasArea then
						local params = node.Params
						local areaXMin = params.AreaXMin
						local areaXMax = params.AreaXMax
						local areaYMin = params.AreaYMin
						local areaYMax = params.AreaYMax

						nodeX = (posX > areaXMax and areaXMax) or (posX < areaXMin and areaXMin) or posX
						nodeY = (posY > areaYMax and areaYMax) or (posY < areaYMin and areaYMin) or posY
					end

					local diffX = posX - nodeX
					if diffX < distMin and diffX > distMinNeg then
						local diffY = posY - nodeY
						if diffY < distMin and diffY > distMinNeg then
							local diffZ = posZ - nodeZ
							if diffZ < distMin and diffZ > distMinNeg then
								local distSqr = diffX * diffX + diffY * diffY + diffZ * diffZ
								if distSqr < distSqrMin then
									nearestNodeOrNil = node
									bestX, bestY, bestZ = nodeX, nodeY, nodeZ
									distSqrMin = distSqr
									distMin = mathSqrt(distSqr)
									distMinNeg = -distMin
								end
							end
						end
					end
				end
			end
		end

		if not nearestNodeOrNil then return nil end
		if (opts and opts.skipWallCheck) or distSqrMin > WALL_CHECK_MAX_DIST_SQR or not (util and util.TraceLine and Vector) then
			return nearestNodeOrNil
		end

		-- Fast path (1 brush trace): accept immediately when unobstructed or start is inside solid geometry.
		local blocked, startSolid = checkBrushWallBetween(posX, posY, posZ, bestX, bestY, bestZ)
		if not blocked or startSolid then
			return nearestNodeOrNil
		end

		-- Thin-wall / thin-floor recovery: find closest unobstructed candidate within searchRadius.
		local searchRadius = mathMax(distMin * 4, WALL_FALLBACK_RADIUS_MIN)
		local searchRadiusSqr = searchRadius * searchRadius
		local candidates = {}
		local function considerCandidate(node)
			if node == nearestNodeOrNil then return end
			if not includeBlocked and node.Params and node.Params.Volume == "BlockAll" then return end
			local nodeX = node.PosX
			local nodeY = node.PosY
			local nodeZ = node.PosZ
			if not nodeX then
				nodeX, nodeY, nodeZ = node.Pos:Unpack()
			end
			if node.HasArea then
				local params = node.Params
				local areaXMin = params.AreaXMin
				local areaXMax = params.AreaXMax
				local areaYMin = params.AreaYMin
				local areaYMax = params.AreaYMax
				nodeX = (posX > areaXMax and areaXMax) or (posX < areaXMin and areaXMin) or posX
				nodeY = (posY > areaYMax and areaYMax) or (posY < areaYMin and areaYMin) or posY
			end
			local dx = posX - nodeX
			local dy = posY - nodeY
			local dz = posZ - nodeZ
			local dSqr = dx * dx + dy * dy + dz * dz
			if dSqr <= searchRadiusSqr then
				candidates[#candidates + 1] = { node = node, distSqr = dSqr, x = nodeX, y = nodeY, z = nodeZ }
			end
		end

		if grid and centerCellX ~= nil then
			local seenCand = {}
			local ringRange = mathMin(8, mathFloor(searchRadius * INV_CELL_SIZE) + 1)
			local zRange = mathMin(8, mathFloor(searchRadius * INV_CELL_HEIGHT) + 1)
			for cx = centerCellX - ringRange, centerCellX + ringRange do
				local col = grid[cx]
				if col then
					for cy = centerCellY - ringRange, centerCellY + ringRange do
						local zCol = col[cy]
						if zCol then
							for cz = centerCellZ - zRange, centerCellZ + zRange do
								local bucket = zCol[cz]
								if bucket then
									for node in pairs(bucket) do
										if not seenCand[node] then
											seenCand[node] = true
											considerCandidate(node)
										end
									end
								end
							end
						end
					end
				end
			end
		end
		if #candidates == 0 then
			for _, node in pairs(self.NodeById) do
				considerCandidate(node)
			end
		end

		if #candidates > 1 then
			table.sort(candidates, function(a, b) return a.distSqr < b.distSqr end)
		end

		local maxChecks = mathMin(#candidates, WALL_CANDIDATE_MAX_CHECKS)
		for i = 1, maxChecks do
			local c = candidates[i]
			local cBlocked = checkBrushWallBetween(posX, posY, posZ, c.x, c.y, c.z)
			if not cBlocked then
				return c.node
			end
		end

		return nearestNodeOrNil
	end

	local isIgnoreParameter = from((" "):Explode("X Y Z AreaXMin AreaYMin AreaXMax AreaYMax")):VsSet().R

	local function copyLinkParams(oldLinkParams, oldFromNode, newLink, newFromNode)
		if not oldLinkParams or not newLink then return end
		local sameOrientation = (newLink.Nodes and newLink.Nodes[1] == newFromNode)
		for k, v in pairs(oldLinkParams) do
			if k == "Direction" and not sameOrientation then
				if v == "Forward" then
					newLink:SetParam(k, "Backward")
				elseif v == "Backward" then
					newLink:SetParam(k, "Forward")
				else
					newLink:SetParam(k, v)
				end
			else
				newLink:SetParam(k, v)
			end
		end
	end

	function nodeFallback:MergeWithNode(node)
		if not node or self == node then return false end

		local function round(num) return math.Round(num * 10) / 10 end

		-- Store linked nodes and their link parameters.
		local tempLinks = {}
		for linkedNode, link in pairs(node.LinkByLinkedNode) do
			if linkedNode ~= self then
				local savedParams = {}
				for k, v in pairs(link.Params) do
					savedParams[k] = v
				end
				tempLinks[#tempLinks + 1] = {
					linkedNode = linkedNode,
					params = savedParams,
					nodeWasFirst = (link.Nodes and link.Nodes[1] == node),
				}
			end
		end

		-- Store non-spatial node parameters.
		local tempParameters = {}
		for paramKey, paramValue in pairs(node.Params) do
			if not isIgnoreParameter[paramKey] then
				tempParameters[paramKey] = paramValue
			end
		end

		local selfArea = ((self.Params.AreaXMax or self.Pos.x) - (self.Params.AreaXMin or self.Pos.x))
			* ((self.Params.AreaYMax or self.Pos.y) - (self.Params.AreaYMin or self.Pos.y))
		local nodeArea = ((node.Params.AreaXMax or node.Pos.x) - (node.Params.AreaXMin or node.Pos.x))
			* ((node.Params.AreaYMax or node.Pos.y) - (node.Params.AreaYMin or node.Pos.y))

		local pos
		if selfArea + nodeArea > 1 then
			pos = (self.Pos * selfArea + node.Pos * nodeArea) / (selfArea + nodeArea)
		else
			pos = (self.Pos + node.Pos) / 2
		end

		self:SetParam("AreaXMax", mathMax(self.Params.AreaXMax or self.Pos.x, node.Params.AreaXMax or node.Pos.x))
		self:SetParam("AreaXMin", mathMin(self.Params.AreaXMin or self.Pos.x, node.Params.AreaXMin or node.Pos.x))
		self:SetParam("AreaYMax", mathMax(self.Params.AreaYMax or self.Pos.y, node.Params.AreaYMax or node.Pos.y))
		self:SetParam("AreaYMin", mathMin(self.Params.AreaYMin or self.Pos.y, node.Params.AreaYMin or node.Pos.y))

		self:SetParam("X", round(pos.x))
		self:SetParam("Y", round(pos.y))
		self:SetParam("Z", round(pos.z))

		-- Restore links and preserve link parameters.
		for _, info in ipairs(tempLinks) do
			local hadExisting = self.LinkByLinkedNode[info.linkedNode] ~= nil
			local newLink = self.NavMesh:ForceGetLink(self, info.linkedNode)
			if newLink and not hadExisting then
				local refNode = info.nodeWasFirst and self or info.linkedNode
				copyLinkParams(info.params, refNode, newLink, refNode)
			end
		end

		for paramKey, paramValue in pairs(tempParameters) do
			if self.Params[paramKey] == nil then
				self:SetParam(paramKey, paramValue)
			end
		end

		node:Remove()

		return true
	end

	function nodeFallback:Split(splitPos, axisName)
		if not splitPos then return end
		if axisName ~= "X" and axisName ~= "Y" then return end

		local function round(num) return math.Round(num * 10) / 10 end

		local posKey = axisName:lower()
		local splitCoord = round(splitPos[posKey])

		if round(self.Params["Area" .. axisName .. "Min"] or self.Pos[posKey]) > splitCoord
			or round(self.Params["Area" .. axisName .. "Max"] or self.Pos[posKey]) < splitCoord then
			return
		end

		-- Store linked nodes and link parameters before modifying links.
		local tempLinks = {}
		for linkedNode, link in pairs(self.LinkByLinkedNode) do
			local savedParams = {}
			for k, v in pairs(link.Params) do
				savedParams[k] = v
			end
			tempLinks[#tempLinks + 1] = {
				linkedNode = linkedNode,
				params = savedParams,
				selfWasFirst = (link.Nodes and link.Nodes[1] == self),
			}
		end

		local newNode = self.NavMesh:NewNode()

		for name, v in pairs(self.Params) do
			newNode:SetParam(name, v)
		end

		self:SetParam(axisName, round(((self.Params["Area" .. axisName .. "Min"] or self.Pos[posKey]) + splitCoord) / 2))
		self:SetParam("Area" .. axisName .. "Max", splitCoord)

		newNode:SetParam(axisName, round(((newNode.Params["Area" .. axisName .. "Max"] or newNode.Pos[posKey]) + splitCoord) / 2))
		newNode:SetParam("Area" .. axisName .. "Min", splitCoord)

		for _, info in ipairs(tempLinks) do
			local linkedNode = info.linkedNode
			if round(linkedNode.Params["Area" .. axisName .. "Min"] or linkedNode.Pos[posKey]) >= splitCoord then
				local link = self.LinkByLinkedNode[linkedNode]
				if link then link:Remove() end
			end
			if round(linkedNode.Params["Area" .. axisName .. "Max"] or linkedNode.Pos[posKey]) > splitCoord then
				local newLink = self.NavMesh:ForceGetLink(newNode, linkedNode)
				if newLink then
					local refNode = info.selfWasFirst and newNode or linkedNode
					copyLinkParams(info.params, refNode, newLink, refNode)
				end
			end
		end

		self.NavMesh:ForceGetLink(self, newNode)

		return newNode
	end

	function nodeFallback:Extend(extendPos, axisName)
		if not extendPos then return end
		if axisName ~= "X" and axisName ~= "Y" then return end

		local function round(num) return math.Round(num * 10) / 10 end

		local posKey = axisName:lower()
		local extendCoord = round(extendPos[posKey])

		if not self.HasArea then return end
		local minCoord, maxCoord
		if extendCoord > round(self.Params["Area" .. axisName .. "Max"]) then
			minCoord, maxCoord = round(self.Params["Area" .. axisName .. "Max"]), extendCoord
		elseif extendCoord < round(self.Params["Area" .. axisName .. "Min"]) then
			minCoord, maxCoord = extendCoord, round(self.Params["Area" .. axisName .. "Min"])
		else
			return
		end

		local newNode = self.NavMesh:NewNode()
		newNode:SetParam("X", self.Params.X)
		newNode:SetParam("Y", self.Params.Y)
		newNode:SetParam("Z", self.Params.Z)
		newNode:SetParam("AreaXMax", self.Params.AreaXMax)
		newNode:SetParam("AreaXMin", self.Params.AreaXMin)
		newNode:SetParam("AreaYMax", self.Params.AreaYMax)
		newNode:SetParam("AreaYMin", self.Params.AreaYMin)

		newNode:SetParam(axisName, round((minCoord + maxCoord) / 2))
		newNode:SetParam("Area" .. axisName .. "Min", minCoord)
		newNode:SetParam("Area" .. axisName .. "Max", maxCoord)

		self.NavMesh:ForceGetLink(self, newNode)

		return newNode
	end

	local function removeItem(item)
		if not item.NavMesh then return end
		item.NavMesh.ItemById[item.Id] = nil
		item.NavMesh = nil
	end

	function nodeFallback:Remove()
		if not self.NavMesh then return end
		removeNodeFromGrid(self.NavMesh, self)
		if self.NavMesh.VolumeNodes then
			self.NavMesh.VolumeNodes[self] = nil
		end
		local linksToRemove = {}
		for _, link in pairs(self.LinkByLinkedNode) do
			linksToRemove[#linksToRemove + 1] = link
		end
		for i = 1, #linksToRemove do
			linksToRemove[i]:Remove()
		end
		if self.NavMesh then
			self.NavMesh.NodeById[self.Id] = nil
			removeItem(self)
		end
	end

	function linkFallback:Remove()
		if not self.NavMesh then return end
		local nodeA, nodeB = self.Nodes[1], self.Nodes[2]
		self.Nodes = {}
		if nodeA and nodeB then
			lib.TwoWay(nodeA, nodeB, function(node, linkedNode)
				if node.LinkByLinkedNode then
					node.LinkByLinkedNode[linkedNode] = nil
				end
			end)
		end
		self.NavMesh.LinkById[self.Id] = nil
		removeItem(self)
	end

	function fallback:Serialize()
		return from(self.ItemById):Sel(function(id, item)
			return nil, id .. lib.NavMeshItemIdParamsPairSeparator .. from(item.Params):Sel(function(name, numOrStr)
				return nil, name .. lib.NavMeshItemParamNameNumPairSeparator .. numOrStr
			end):Join(lib.NavMeshItemParamsSeparator).R
		end):Join(lib.NavMeshItemsSeparator).R
	end

	function fallback:SerializeSorted()
		return from(self.ItemById):SelSort(function(id, item)
			return nil, id .. lib.NavMeshItemIdParamsPairSeparator .. from(item.Params):SelSort(function(name, numOrStr)
				return nil, name .. lib.NavMeshItemParamNameNumPairSeparator .. numOrStr
			end, function(a, b) return tostring(a) < tostring(b) end):Join(lib.NavMeshItemParamsSeparator).R
		end, function(a, b) return tostring(a) < tostring(b) end):Join(lib.NavMeshItemsSeparator).R
	end

	function fallback:ParamsSerializeSorted()
		return from(self.Params):SelSort(function(name, numOrStr)
			return nil, name .. lib.NavMeshItemParamNameNumPairSeparator .. numOrStr
		end, function(a, b) return tostring(a) < tostring(b) end):Join(lib.NavMeshItemsSeparator).R
	end

	function lib.DeserializeNavMesh(serialized)
		local navMesh = lib.NewNavMesh()
		if not serialized or serialized == "" then
			return navMesh
		end

		serialized = serialized:gsub("\r\n", "\n")
		serialized = serialized:gsub("\r", "\n")
		serialized = serialized:gsub(lib.NavMeshItemsSeparatorOld, lib.NavMeshItemsSeparator)

		for _, rawLine in ipairs(lib.GetSplitStr(serialized, lib.NavMeshItemsSeparator)) do
			local serializedItem = rawLine:match("^%s*(.-)%s*$")
			if serializedItem and serializedItem ~= "" then
				local sepIdx = serializedItem:find(lib.NavMeshItemIdParamsPairSeparator, 1, true)
				local serializedId = sepIdx and serializedItem:sub(1, sepIdx - 1) or serializedItem
				local serializedParams = sepIdx and serializedItem:sub(sepIdx + 1) or ""
				serializedId = serializedId:match("^%s*(.-)%s*$")

				if serializedId and serializedId ~= "" then
					local item = navMesh:ForceGetItem(lib.DeserializeNavMeshItemId(serializedId))
					if item and serializedParams ~= "" then
						for _, serializedParam in ipairs(lib.GetSplitStr(serializedParams, lib.NavMeshItemParamsSeparator)) do
							local paramTrimmed = serializedParam:match("^%s*(.-)%s*$")
							if paramTrimmed and paramTrimmed ~= "" then
								local eqIdx = paramTrimmed:find(lib.NavMeshItemParamNameNumPairSeparator, 1, true)
								if eqIdx then
									local pName = paramTrimmed:sub(1, eqIdx - 1):match("^%s*(.-)%s*$")
									local pVal = paramTrimmed:sub(eqIdx + 1):match("^%s*(.-)%s*$")
									if pName and pName ~= "" then
										item:SetParam(pName, pVal or "")
									end
								end
							end
						end
					end
				end
			end
		end

		return navMesh
	end

	function fallback:DeserializeNavMeshParams(serialized)
		if not serialized or serialized == "" then return end
		serialized = serialized:gsub("\r\n", "\n"):gsub("\r", "\n")
		for _, rawLine in ipairs(lib.GetSplitStr(serialized, lib.NavMeshItemsSeparator)) do
			local serializedItem = rawLine:match("^%s*(.-)%s*$")
			if serializedItem and serializedItem ~= "" then
				local eqIdx = serializedItem:find(lib.NavMeshItemParamNameNumPairSeparator, 1, true)
				if eqIdx then
					local serializedName = serializedItem:sub(1, eqIdx - 1):match("^%s*(.-)%s*$")
					local serializedNumOrStr = serializedItem:sub(eqIdx + 1):match("^%s*(.-)%s*$")
					if serializedName and serializedName ~= "" then
						self:SetParam(serializedName, serializedNumOrStr or "")
					end
				end
			end
		end
	end

	function lib.DeserializeNavMeshItemId(serializedId)
		return tonumber(serializedId) or serializedId
	end
end
