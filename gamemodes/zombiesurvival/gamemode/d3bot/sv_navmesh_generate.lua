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

function D3bot.ConvertNavmesh(callback)
	if D3bot.StartedConversion then return end
	D3bot.StartedConversion = true

	local co = coroutine.create(function()
		PrintMessage(HUD_PRINTTALK, "Starting navmesh conversion...")

		local mapNavMesh = D3bot.NewNavMesh()
		local allAreas = navmesh.GetAllNavAreas()
		local nodeByArea = {}
		local boundsByArea = {}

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

			nodeByArea[area] = node
			local zLow, zHigh = getAreaZBounds(area, center.z)
			boundsByArea[area] = { centerZ = center.z, low = zLow, high = zHigh }

			if (idx % 64) == 0 then
				coroutine.yield()
			end
		end

		PrintMessage(HUD_PRINTTALK, "Nodes placed.")

		local stepCount = 0
		for _, area in ipairs(allAreas) do
			local selectedNode = nodeByArea[area]
			local areaBounds = boundsByArea[area]
			if selectedNode and areaBounds then
				local areaCenterZ = areaBounds.centerZ
				local areaLowest = areaBounds.low
				local areaHighest = areaBounds.high

				for _, neighbor in ipairs(area:GetAdjacentAreas()) do
					local neighborNode = nodeByArea[neighbor]
					local neighborBounds = boundsByArea[neighbor]
					if neighborNode and neighborBounds then
						if math_abs(areaCenterZ - neighborBounds.centerZ) <= 58
							or math_abs(areaHighest - neighborBounds.low) <= 58
							or math_abs(areaLowest - neighborBounds.high) <= 58 then
							mapNavMesh:ForceGetLink(selectedNode, neighborNode)
						end
					end

					stepCount = stepCount + 1
					if (stepCount % 32) == 0 then
						coroutine.yield()
					end
				end
			end
		end

		PrintMessage(HUD_PRINTTALK, "Links connected.")
		PrintMessage(HUD_PRINTTALK, " ")

		D3bot.ReplaceDraftMapNavMesh(mapNavMesh)

		PrintMessage(HUD_PRINTTALK, "Complete!")
		PrintMessage(HUD_PRINTTALK, " ")
		PrintMessage(HUD_PRINTTALK, "This mesh does not autosave. Save this manually.")
		PrintMessage(HUD_PRINTTALK, "Also, make sure that D3bot.ValveNavOverride in sv_config.lua is set to false.")

		hook.Remove("Think", "ConverterCoroutineStep")
		D3bot.StartedConversion = false

		if callback then
			callback()
		end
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
