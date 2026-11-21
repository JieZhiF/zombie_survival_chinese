return function(lib)
	lib.NetMsg = lib.NetMsg or {
		NAVMESH = (NET_MSG and NET_MSG.D3BOT_NAVMESH) or lib.MapNavMeshNetworkStr or "D3bot Map NavMesh",
		NAVMESH_DELTA = (NET_MSG and NET_MSG.D3BOT_NAVMESH_DELTA) or "D3bot Map NavMesh Delta",
		DEBUG_PATH = (NET_MSG and NET_MSG.D3BOT_DEBUG_PATH) or "D3bot Debug Path",
	}
	lib.MapNavMeshNetworkStr = lib.NetMsg.NAVMESH

	local chunks = {}

	net.Receive(lib.NetMsg.NAVMESH, function()
		local finished = net.ReadBool()
		local chunkLen = net.ReadUInt(16)
		if chunkLen > 0 then
			chunks[#chunks + 1] = net.ReadData(chunkLen)
		end

		if finished then
			local compressed = table.concat(chunks)
			chunks = {}

			local serialized = ""
			if #compressed > 0 then
				serialized = util.Decompress(compressed) or ""
			end
			lib.MapNavMesh = lib.DeserializeNavMesh(serialized)
			if lib.InvalidateMapNavMeshViewBlockedCache then
				lib.InvalidateMapNavMeshViewBlockedCache()
			end
		end
	end)

	net.Receive(lib.NetMsg.NAVMESH_DELTA, function()
		local op = net.ReadString()
		if not lib.MapNavMesh then
			lib.MapNavMesh = lib.NewNavMesh()
		end
		local navMesh = lib.MapNavMesh

		if op == "set_item" then
			local serializedItem = net.ReadString()
			if serializedItem and serializedItem ~= "" then
				local sepIdx = serializedItem:find(lib.NavMeshItemIdParamsPairSeparator, 1, true)
				local serializedId = sepIdx and serializedItem:sub(1, sepIdx - 1) or serializedItem
				local serializedParams = sepIdx and serializedItem:sub(sepIdx + 1) or ""
				local itemId = lib.DeserializeNavMeshItemId(serializedId)
				if itemId and itemId ~= "" then
					local item = navMesh:ForceGetItem(itemId)
					if item then
						for k in pairs(item.Params) do
							item:SetParam(k, "")
						end
						for _, serializedParam in ipairs(lib.GetSplitStr(serializedParams, lib.NavMeshItemParamsSeparator)) do
							local eqIdx = serializedParam:find(lib.NavMeshItemParamNameNumPairSeparator, 1, true)
							if eqIdx then
								local pName = serializedParam:sub(1, eqIdx - 1)
								local pVal = serializedParam:sub(eqIdx + 1)
								if pName ~= "" then
									item:SetParam(pName, pVal)
								end
							end
						end
					end
				end
			end
		elseif op == "del_item" then
			local idStr = net.ReadString()
			local itemId = lib.DeserializeNavMeshItemId(idStr)
			local item = navMesh.ItemById and navMesh.ItemById[itemId]
			if item and item.Remove then
				item:Remove()
			end
		elseif op == "set_map_param" then
			local key = net.ReadString()
			local val = net.ReadString()
			if key and key ~= "" then
				navMesh:SetParam(key, val)
			end
		end

		navMesh:InvalidateCache()
		if lib.InvalidateMapNavMeshViewBlockedCache then
			lib.InvalidateMapNavMeshViewBlockedCache()
		end
	end)

	net.Receive(lib.NetMsg.DEBUG_PATH, function()
		local count = net.ReadUInt(16)
		local ids = {}
		for i = 1, count do
			ids[i] = net.ReadInt(32)
		end
		if lib.SetShownMapNavMeshPath then
			lib.SetShownMapNavMeshPath(ids)
		end
	end)
end
