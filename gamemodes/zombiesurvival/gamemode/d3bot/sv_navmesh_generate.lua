local math_abs = math.abs
local math_min = math.min
local math_max = math.max

local function round(num) return math.Round(num * 10) / 10 end

local function setPos(node, pos)
	node:SetParam("X", round(pos.x))
	node:SetParam("Y", round(pos.y))
	node:SetParam("Z", round(pos.z))
end

local function getAreaZBounds(area, centerZ)
	local nw = area:GetCorner(0).z
	local ne = area:GetCorner(1).z
	local se = area:GetCorner(2).z
	local sw = area:GetCorner(3).z
	if nw == se and ne == sw then
		return centerZ, centerZ
	end
	return math_min(nw, ne, se, sw), math_max(nw, ne, se, sw)
end

local function areaHasAttr(area, flag)
	if not area or not flag or not area.HasAttributes then return false end
	return area:HasAttributes(flag) == true
end

local function areaConnectsBack(neighbor, targetArea)
	if not neighbor or not neighbor.GetAdjacentAreas then return false end
	local backAdj = neighbor:GetAdjacentAreas()
	if not backAdj then return false end
	local targetId = targetArea.GetID and targetArea:GetID() or nil
	for _, a in pairs(backAdj) do
		if a == targetArea or (targetId ~= nil and a.GetID and a:GetID() == targetId) then
			return true
		end
	end
	return false
end

---Pure-friendly SourceNav -> D3botNav conversion core (preserves one-way ledges, jumps, crouch areas, and ladders).
---@param allAreas table
---@param mapNavMesh table
---@param yieldFn function|nil
---@return table mapNavMesh
function D3bot.ConvertNavAreasToMesh(allAreas, mapNavMesh, yieldFn)
	local nodeByKey = {}
	local boundsByKey = {}
	local attrCrouch = NAV_MESH_CROUCH or 1
	local attrJump = NAV_MESH_JUMP or 2

	local function getAreaKey(area)
		return (area.GetID and area:GetID()) or area
	end

	for idx, area in ipairs(allAreas) do
		local center = area:GetCenter()
		local node = mapNavMesh:NewNode()
		setPos(node, center)

		local northWestCorner = area:GetCorner(0)
		local southEastCorner = area:GetCorner(2)

		node:SetParam("AreaXMin", math_min(northWestCorner.x, southEastCorner.x))
		node:SetParam("AreaYMin", math_min(northWestCorner.y, southEastCorner.y))
		node:SetParam("AreaXMax", math_max(northWestCorner.x, southEastCorner.x))
		node:SetParam("AreaYMax", math_max(northWestCorner.y, southEastCorner.y))

		if areaHasAttr(area, attrCrouch) then
			node:SetParam("Duck", "Always")
			node:SetParam("MaxHeight", 40)
		end
		if areaHasAttr(area, attrJump) then
			node:SetParam("Jump", "Always")
		end

		local key = getAreaKey(area)
		nodeByKey[key] = node
		local zLow, zHigh = getAreaZBounds(area, center.z)
		boundsByKey[key] = { centerZ = center.z, low = zLow, high = zHigh }

		if yieldFn and (idx % 64) == 0 then
			yieldFn()
		end
	end

	local stepCount = 0
	for _, area in ipairs(allAreas) do
		local areaKey = getAreaKey(area)
		local selectedNode = nodeByKey[areaKey]
		local areaBounds = boundsByKey[areaKey]
		if selectedNode and areaBounds then
			local areaCenterZ = areaBounds.centerZ
			local areaLowest = areaBounds.low
			local areaHighest = areaBounds.high

			for _, neighbor in ipairs(area:GetAdjacentAreas() or {}) do
				local neighborKey = getAreaKey(neighbor)
				local neighborNode = nodeByKey[neighborKey]
				local neighborBounds = boundsByKey[neighborKey]
				if neighborNode and neighborBounds and neighborNode ~= selectedNode then
					local zUp = neighborBounds.centerZ - areaCenterZ
					local minZGap = math_min(
						math_abs(areaCenterZ - neighborBounds.centerZ),
						math_abs(areaHighest - neighborBounds.low),
						math_abs(areaLowest - neighborBounds.high)
					)
					local bidirectional = areaConnectsBack(neighbor, area)
					local canLink = (minZGap <= 58) or (zUp > 18 and zUp <= 68) or (not bidirectional and zUp < -58)

					if canLink then
						local link = mapNavMesh:ForceGetLink(selectedNode, neighborNode)
						if link then
							-- Preserve one-way ledge drops / one-way SourceNav connections
							if not bidirectional then
								local dirStr = (link.Nodes and link.Nodes[1] == selectedNode) and "Forward" or "Backward"
								link:SetParam("Direction", dirStr)
							end
							-- Annotate upward jumps (18..68u) or explicit NAV_MESH_JUMP areas
							if (zUp > 18 and zUp <= 68) or areaHasAttr(neighbor, attrJump) then
								link:SetParam("Jumping", "Needed")
							end
						end
					end
				end

				stepCount = stepCount + 1
				if yieldFn and (stepCount % 32) == 0 then
					yieldFn()
				end
			end

			-- Preserve SourceNav ladder links when engine exposes area:GetLadders()
			if area.GetLadders then
				local ladders = area:GetLadders() or {}
				for _, ladder in pairs(ladders) do
					if ladder then
						local topArea = ladder.GetTopArea and ladder:GetTopArea() or nil
						local bottomArea = ladder.GetBottomArea and ladder:GetBottomArea() or nil
						local topNode = topArea and nodeByKey[getAreaKey(topArea)] or nil
						local bottomNode = bottomArea and nodeByKey[getAreaKey(bottomArea)] or nil
						if topNode and bottomNode and topNode ~= bottomNode then
							local link = mapNavMesh:ForceGetLink(bottomNode, topNode)
							if link then
								link:SetParam("Path", "Ladder")
							end
						end
					end
				end
			end
		end
	end

	return mapNavMesh
end

function D3bot.ConvertNavmesh(callback)
	if D3bot.StartedConversion then return end
	D3bot.StartedConversion = true

	local function runConversion(yieldFn)
		PrintMessage(HUD_PRINTTALK, "Starting navmesh conversion...")

		local mapNavMesh = D3bot.NewNavMesh()
		local allAreas = navmesh.GetAllNavAreas()

		D3bot.ConvertNavAreasToMesh(allAreas, mapNavMesh, yieldFn)

		PrintMessage(HUD_PRINTTALK, "Nodes and links converted.")
		D3bot.ReplaceDraftMapNavMesh(mapNavMesh)

		PrintMessage(HUD_PRINTTALK, "Complete!")
		PrintMessage(HUD_PRINTTALK, " ")
		PrintMessage(HUD_PRINTTALK, "This mesh does not autosave. Save this manually.")
		PrintMessage(HUD_PRINTTALK, "Also, make sure that D3bot.ValveNavOverride in sv_config.lua is set to false.")

		D3bot.StartedConversion = false
		if callback then
			callback()
		end
	end

	-- Prefer D3bot.Scheduler budget-capped coroutine when available
	if D3bot.Scheduler and D3bot.Scheduler.Run then
		D3bot.Scheduler.Run("D3bot_NavMesh_Convert", function()
			local ok, err = pcall(runConversion, D3bot.Scheduler.YieldIfOverBudget)
			if not ok then
				D3bot.StartedConversion = false
				D3bot.LogError("Navmesh conversion failed: " .. tostring(err))
			end
		end)
		return
	end

	local co = coroutine.create(function()
		runConversion(coroutine.yield)
		hook.Remove("Think", "ConverterCoroutineStep")
	end)

	hook.Add("Think", "ConverterCoroutineStep", function()
		local ok, err = coroutine.resume(co)
		if not ok then
			hook.Remove("Think", "ConverterCoroutineStep")
			D3bot.StartedConversion = false
			D3bot.LogError("Navmesh conversion failed: " .. tostring(err))
		elseif coroutine.status(co) == "dead" then
			hook.Remove("Think", "ConverterCoroutineStep")
			D3bot.StartedConversion = false
		end
	end)
end

function D3bot.GenerateAndConvertNavmesh(initPos, onGround, callback)
	if not navmesh.IsLoaded() then
		navmesh.Load()
	end

	if not navmesh.IsLoaded() then
		if not onGround then
			PrintMessage(HUD_PRINTTALK, "Please stand on flat/level terrain in the playable area before starting.")
			return
		end

		PrintMessage(HUD_PRINTTALK, "Starting Valve navmesh generation... (Be patient this takes a while!)")
		PrintMessage(HUD_PRINTTALK, "Be sure to run GenerateMesh again after the map change.")
		PrintMessage(HUD_PRINTTALK, "You may check the finished mesh by typing \"nav_edit 1\" in the developer console with cheats enabled in a non-dedicated server")
		PrintMessage(HUD_PRINTTALK, "See the valve developer wiki for more information, especially if your mesh is sub-optimal: https:" .. "/" .. "/developer.valvesoftware.com/wiki/Nav_Mesh_Editing")
		PrintMessage(HUD_PRINTTALK, "It is recommended to check before full conversion.")

		navmesh.AddWalkableSeed(initPos, Vector(0, 0, 1))
		navmesh.BeginGeneration()
	end

	local pollTimerId = "D3bot_WaitNavMeshGeneration"
	timer.Remove(pollTimerId)
	timer.Create(pollTimerId, 1, 0, function()
		if not navmesh.IsGenerating() then
			timer.Remove(pollTimerId)
			if navmesh.IsLoaded() then
				D3bot.ConvertNavmesh(callback)
			end
		end
	end)
end

concommand.Add("d3bot_nav_generate", function(ply, str, args, argStr)
	if not IsValid(ply) or not ply:IsSuperAdmin() then return end

	D3bot.GenerateAndConvertNavmesh(ply:GetPos(), ply:IsOnGround(), function()
		D3bot.UpdateMapNavMeshUiSubscribers()
	end)
end)
