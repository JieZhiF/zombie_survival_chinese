return function(lib)
	lib.NetMsg = lib.NetMsg or {}
	lib.NetMsg.NAVMESH = lib.NetMsg.NAVMESH or (NET_MSG and NET_MSG.D3BOT_NAVMESH) or lib.MapNavMeshNetworkStr or "D3bot Map NavMesh"
	lib.NetMsg.NAVMESH_DELTA = lib.NetMsg.NAVMESH_DELTA or (NET_MSG and NET_MSG.D3BOT_NAVMESH_DELTA) or "D3bot Map NavMesh Delta"
	lib.NetMsg.DEBUG_PATH = lib.NetMsg.DEBUG_PATH or (NET_MSG and NET_MSG.D3BOT_DEBUG_PATH) or "D3bot Debug Path"
	lib.NetMsg.NAVMESH_EDITOR_CMD = lib.NetMsg.NAVMESH_EDITOR_CMD or (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_CMD) or "D3bot NavMesh Editor Cmd"
	lib.NetMsg.NAVMESH_EDITOR_STATE = lib.NetMsg.NAVMESH_EDITOR_STATE or (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_STATE) or "D3bot NavMesh Editor State"
	lib.NetMsg.NAVMESH_DEBUG_OVERLAY = lib.NetMsg.NAVMESH_DEBUG_OVERLAY or (NET_MSG and NET_MSG.D3BOT_NAVMESH_DEBUG_OVERLAY) or "D3bot NavMesh Debug Overlay"
	lib.NetMsg.NAVMESH_VALIDATE = lib.NetMsg.NAVMESH_VALIDATE or (NET_MSG and NET_MSG.D3BOT_NAVMESH_VALIDATE) or "D3bot NavMesh Validate"
	lib.MapNavMeshNetworkStr = lib.NetMsg.NAVMESH

	lib.NavValidateReport = lib.NavValidateReport or {
		counts = { total = 0, error = 0, warn = 0, info = 0 },
		issues = {},
		issueByItemId = {},
		focusedItemId = nil,
		focusUntil = 0,
		truncated = false,
		updatedAt = 0,
	}

	function lib.FocusNavValidateItem(itemId, duration)
		local rep = lib.NavValidateReport
		rep.focusedItemId = itemId and (lib.DeserializeNavMeshItemId and lib.DeserializeNavMeshItemId(tostring(itemId)) or itemId) or nil
		rep.focusUntil = (CurTime and CurTime() or 0) + (tonumber(duration) or 8)
	end

	function lib.ClearNavValidateHighlights()
		local rep = lib.NavValidateReport
		rep.issueByItemId = {}
		rep.focusedItemId = nil
		rep.focusUntil = 0
	end

	lib.NavDebugOverlay = lib.NavDebugOverlay or {
		flowArrows = {},
		blacklistedLinkIdSet = {},
		deathHeatByNodeId = {},
		updatedAt = 0,
	}

	lib.NavEditorState = lib.NavEditorState or {
		subType = "",
		cameraMode = "entity",
		editMode = 1,
		dirty = false,
		unpublished = false,
		undoCount = 0,
		redoCount = 0,
		nextUndoLabel = "",
		nextRedoLabel = "",
		draftNodes = 0,
		draftLinks = 0,
		liveNodes = 0,
		liveLinks = 0,
		lastParamKey = "",
		lastParamVal = "",
		chainAnchorId = 0,
		selectedIds = {},
	}

	function lib.SendNavMeshEditorCmd(op, arg1, arg2, arg3)
		if not net or not net.Start or not op then return end
		net.Start(lib.NetMsg.NAVMESH_EDITOR_CMD, false)
		net.WriteString(tostring(op))
		net.WriteString(tostring(arg1 or ""))
		net.WriteString(tostring(arg2 or ""))
		net.WriteString(tostring(arg3 or ""))
		net.SendToServer()
	end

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

	net.Receive(lib.NetMsg.NAVMESH_EDITOR_STATE, function()
		local st = lib.NavEditorState
		st.subType = net.ReadString()
		st.cameraMode = net.ReadString()
		st.editMode = net.ReadUInt(8)
		st.dirty = net.ReadBool()
		st.unpublished = net.ReadBool()
		st.undoCount = net.ReadUInt(16)
		st.redoCount = net.ReadUInt(16)
		st.nextUndoLabel = net.ReadString()
		st.nextRedoLabel = net.ReadString()
		st.draftNodes = net.ReadUInt(16)
		st.draftLinks = net.ReadUInt(16)
		st.liveNodes = net.ReadUInt(16)
		st.liveLinks = net.ReadUInt(16)
		st.lastParamKey = net.ReadString()
		st.lastParamVal = net.ReadString()
		st.chainAnchorId = net.ReadInt(32)
		local selCount = net.ReadUInt(16)
		local selIds = {}
		for i = 1, selCount do
			selIds[i] = net.ReadInt(32)
		end
		st.selectedIds = selIds

		lib.MapNavMeshEditMode = st.editMode
		if lib.SetMapNavMeshViewHighlights then
			lib.SetMapNavMeshViewHighlights(selIds)
		end
		if lib.SetIsMapNavMeshViewEnabled then
			lib.SetIsMapNavMeshViewEnabled(st.subType ~= "")
		end

		if st.subType == "" then
			if IsValid(lib.MeshingWindow) then
				lib.MeshingWindow:Remove()
				lib.MeshingWindow = nil
			end
			if lib.SetMeshingPanelFocus then
				lib.SetMeshingPanelFocus(false)
			end
		end
	end)

	net.Receive(lib.NetMsg.NAVMESH_DEBUG_OVERLAY, function()
		local ov = lib.NavDebugOverlay
		local flowCount = net.ReadUInt(16)
		local arrows = {}
		for i = 1, flowCount do
			arrows[i] = { fromId = net.ReadInt(32), toId = net.ReadInt(32) }
		end
		local blCount = net.ReadUInt(16)
		local blSet = {}
		for i = 1, blCount do
			local idStr = net.ReadString()
			if idStr ~= "" then blSet[idStr] = true end
		end
		local heatCount = net.ReadUInt(16)
		local heatMap = {}
		for i = 1, heatCount do
			local nid = net.ReadInt(32)
			local zdfByte = net.ReadUInt(8)
			if nid ~= 0 and zdfByte > 0 then
				heatMap[nid] = zdfByte / 255
			end
		end
		ov.flowArrows = arrows
		ov.blacklistedLinkIdSet = blSet
		ov.deathHeatByNodeId = heatMap
		ov.updatedAt = CurTime and CurTime() or 0
	end)

	net.Receive(lib.NetMsg.NAVMESH_VALIDATE, function()
		local rep = lib.NavValidateReport
		rep.counts = {
			total = net.ReadUInt(16),
			error = net.ReadUInt(16),
			warn = net.ReadUInt(16),
			info = net.ReadUInt(16),
		}
		rep.truncated = net.ReadBool()
		local count = net.ReadUInt(16)
		local issues = {}
		local byItemId = {}
		for i = 1, count do
			local code = net.ReadString()
			local severity = net.ReadString()
			local itemType = net.ReadString()
			local itemIdStr = net.ReadString()
			local detail = net.ReadString()
			issues[i] = {
				code = code,
				severity = severity,
				itemType = itemType,
				itemId = itemIdStr,
				detail = detail,
			}
			local parsedId = lib.DeserializeNavMeshItemId and lib.DeserializeNavMeshItemId(itemIdStr) or itemIdStr
			local prev = byItemId[parsedId]
			if not prev or (severity == "error" and prev ~= "error") then
				byItemId[parsedId] = severity
			end
		end
		rep.issues = issues
		rep.issueByItemId = byItemId
		rep.updatedAt = CurTime and CurTime() or 0
	end)
end
