return function(lib)
	lib.MapNavMeshDir = "d3bot/navmesh/map/"

	function lib.GetMapNavMeshPath(mapName)
		return lib.MapNavMeshDir .. mapName .. ".txt"
	end
	function lib.GetMapNavMeshParamsPath(mapName)
		return lib.MapNavMeshDir .. mapName .. ".params.txt"
	end
	lib.MapNavMeshPath = lib.GetMapNavMeshPath(game.GetMap())
	lib.MapNavMeshParamsPath = lib.GetMapNavMeshParamsPath(game.GetMap())

	lib.BundledNavMeshPrefixes = {
		"data_static/",
		"data/",
	}

	local function findBundledNavFile(relDataPath)
		for i = 1, #lib.BundledNavMeshPrefixes do
			local gamePath = lib.BundledNavMeshPrefixes[i] .. relDataPath
			if file.Exists(gamePath, "GAME") then
				return gamePath
			end
		end
		return nil
	end

	---Auto-releases a bundled navmesh file (and its .params.txt) from addon data_static/ or data/
	---into writable garrysmod/data/d3bot/navmesh/map/ when DATA does not already have it.
	---@param mapName string
	---@return boolean extracted
	function lib.EnsureNavMeshExtracted(mapName)
		mapName = mapName or game.GetMap()
		local extractedAny = false
		local targets = {
			lib.GetMapNavMeshPath(mapName),
			lib.GetMapNavMeshParamsPath(mapName),
		}
		for i = 1, #targets do
			local relPath = targets[i]
			if not file.Exists(relPath, "DATA") then
				local bundledPath = findBundledNavFile(relPath)
				if bundledPath then
					local raw = file.Read(bundledPath, "GAME")
					if raw and raw ~= "" then
						file.CreateDir(lib.MapNavMeshDir)
						file.Write(relPath, raw)
						extractedAny = true
					end
				end
			end
		end
		if extractedAny then
			print(string.format("D3bot: Auto-released bundled navmesh for %q into data/%s", mapName, lib.MapNavMeshDir))
		end
		return extractedAny
	end

	---Bulk-extracts all bundled map navmeshes from addon data_static/ or data/ into garrysmod/data/
	---without overwriting existing server-customized files.
	---@return number extractedCount
	---@return number skippedCount
	function lib.ExtractAllBundledNavMeshes()
		file.CreateDir(lib.MapNavMeshDir)
		local extracted, skipped = 0, 0
		local seen = {}
		for i = 1, #lib.BundledNavMeshPrefixes do
			local prefix = lib.BundledNavMeshPrefixes[i]
			local files = file.Find(prefix .. lib.MapNavMeshDir .. "*.txt", "GAME") or {}
			for j = 1, #files do
				local fname = files[j]
				if not seen[fname] then
					seen[fname] = true
					local relPath = lib.MapNavMeshDir .. fname
					if file.Exists(relPath, "DATA") then
						skipped = skipped + 1
					else
						local raw = file.Read(prefix .. relPath, "GAME")
						if raw and raw ~= "" then
							file.Write(relPath, raw)
							extracted = extracted + 1
						end
					end
				end
			end
		end
		return extracted, skipped
	end

	function lib.CheckMapNavMesh(mapName)
		local relPath = lib.GetMapNavMeshPath(mapName)
		if file.Exists(relPath, "DATA") then
			return true
		end
		return findBundledNavFile(relPath) ~= nil
	end

	if concommand and concommand.Add then
		concommand.Add("d3bot_extract_navmeshes", function(ply)
			if IsValid and IsValid(ply) and not ply:IsSuperAdmin() then return end
			local extracted, skipped = lib.ExtractAllBundledNavMeshes()
			local msg = string.format("[D3bot] 导航网格批量释放完成：新释放 %d 个，已存在跳过 %d 个（目录 data/%s）", extracted, skipped, lib.MapNavMeshDir)
			print(msg)
			if IsValid and IsValid(ply) and ply.PrintMessage then
				ply:PrintMessage(HUD_PRINTTALK, msg)
			end
		end)
	end

	lib.NetMsg = lib.NetMsg or {
		NAVMESH = (NET_MSG and NET_MSG.D3BOT_NAVMESH) or lib.MapNavMeshNetworkStr or "D3bot Map NavMesh",
		NAVMESH_DELTA = (NET_MSG and NET_MSG.D3BOT_NAVMESH_DELTA) or "D3bot Map NavMesh Delta",
		DEBUG_PATH = (NET_MSG and NET_MSG.D3BOT_DEBUG_PATH) or "D3bot Debug Path",
	}
	lib.MapNavMeshNetworkStr = lib.NetMsg.NAVMESH

	local function ensureNetworkString(str)
		if not str or str == "" then return end
		if not util.NetworkStringToID or util.NetworkStringToID(str) == 0 then
			util.AddNetworkString(str)
		end
	end

	ensureNetworkString(lib.NetMsg.NAVMESH)
	ensureNetworkString(lib.NetMsg.NAVMESH_DELTA)
	ensureNetworkString(lib.NetMsg.DEBUG_PATH)

	function lib.UploadMapNavMesh(plOrPls, navMesh)
		navMesh = navMesh or lib.GetDraftMapNavMesh()
		local serialized = navMesh and navMesh:Serialize() or ""
		local rawData = (serialized ~= "" and util.Compress(serialized)) or ""
		local dataLen = #rawData
		local maxChunkSize = 2 ^ 16 - 10 -- Leave 10 bytes for framing.

		for i = 1, dataLen, maxChunkSize do
			local dataLeft = dataLen + 1 - i
			local chunkSize = math.min(maxChunkSize, dataLeft)
			local subDataComp = string.sub(rawData, i, i + chunkSize - 1)

			net.Start(lib.NetMsg.NAVMESH, false)
			net.WriteBool(false)
			net.WriteUInt(chunkSize, 16)
			net.WriteData(subDataComp, chunkSize)
			net.Send(plOrPls)
		end

		-- Finish the transfer.
		net.Start(lib.NetMsg.NAVMESH, false)
		net.WriteBool(true)
		net.WriteUInt(0, 16)
		net.Send(plOrPls)
	end

	local function serializeSingleItem(item)
		if not istable(item) or not item.Id then return tostring(item or "") end
		local parts = {}
		for k, v in pairs(item.Params or {}) do
			parts[#parts + 1] = tostring(k) .. lib.NavMeshItemParamNameNumPairSeparator .. tostring(v)
		end
		return tostring(item.Id) .. lib.NavMeshItemIdParamsPairSeparator .. table.concat(parts, lib.NavMeshItemParamsSeparator)
	end

	---Broadcasts a lightweight navmesh edit delta to subscribers.
	---Supported ops: "set_item", "del_item", "set_map_param", "full_sync_hint"
	---@param plOrPls any
	---@param op string
	---@param payload any
	function lib.BroadcastNavMeshDelta(plOrPls, op, payload)
		if not plOrPls or not op then return end
		if istable(plOrPls) and #plOrPls == 0 then return end

		net.Start(lib.NetMsg.NAVMESH_DELTA, false)
		net.WriteString(op)

		if op == "set_item" then
			local serialized
			if isstring(payload) then
				serialized = payload
			elseif istable(payload) then
				if payload.serialized then
					serialized = tostring(payload.serialized)
				elseif payload.item then
					serialized = serializeSingleItem(payload.item)
				elseif payload.Id then
					serialized = serializeSingleItem(payload)
				elseif payload.id then
					local draft = lib.GetDraftMapNavMesh()
					local item = draft and draft.ItemById[payload.id]
					serialized = item and serializeSingleItem(item) or tostring(payload.id) .. ":"
				end
			end
			net.WriteString(serialized or "")
		elseif op == "del_item" then
			local idStr = ""
			if istable(payload) then
				idStr = tostring(payload.Id or payload.id or "")
			elseif payload ~= nil then
				idStr = tostring(payload)
			end
			net.WriteString(idStr)
		elseif op == "set_map_param" then
			local key = istable(payload) and tostring(payload.key or payload.name or "") or ""
			local val = istable(payload) and tostring(payload.val or payload.value or "") or ""
			net.WriteString(key)
			net.WriteString(val)
		end

		net.Send(plOrPls)
	end

	---Sends a debug path (list of node IDs or node tables) to `pl` over net message
	---instead of `SendLua` (avoiding the 255-byte truncation limit).
	---@param pl any
	---@param nodeIds table|nil
	function lib.SendDebugPath(pl, nodeIds)
		if not IsValid(pl) then return end
		nodeIds = nodeIds or {}
		local count = math.min(#nodeIds, 4096)

		net.Start(lib.NetMsg.DEBUG_PATH, false)
		net.WriteUInt(count, 16)
		for i = 1, count do
			local entry = nodeIds[i]
			local id = istable(entry) and entry.Id or tonumber(entry) or 0
			net.WriteInt(id, 32)
		end
		net.Send(pl)
	end

	file.CreateDir(lib.MapNavMeshDir)

	local function readNavDataOrBundled(relPath)
		if file.Exists(relPath, "DATA") then
			return file.Read(relPath, "DATA") or ""
		end
		local bundledPath = findBundledNavFile(relPath)
		if bundledPath then
			return file.Read(bundledPath, "GAME") or ""
		end
		return ""
	end

	---Reads the map's navmesh from disk (auto-releasing from addon bundle if DATA is empty). Does not publish it.
	---@return D3Navmesh
	function lib.ReadMapNavMeshFromDisk()
		lib.EnsureNavMeshExtracted(game.GetMap())
		local mapNavMesh
		lib.TryCatch(function()
			mapNavMesh = lib.DeserializeNavMesh(readNavDataOrBundled(lib.MapNavMeshPath))
		end, function(errorMsg)
			mapNavMesh = lib.NewNavMesh()
			lib.LogError("Couldn't load " .. lib.MapNavMeshPath .. " (using empty nav mesh instead):\n" .. errorMsg)
		end)
		lib.TryCatch(function()
			mapNavMesh:DeserializeNavMeshParams(readNavDataOrBundled(lib.MapNavMeshParamsPath))
		end, function(errorMsg)
			lib.LogError("Couldn't load params for " .. lib.MapNavMeshParamsPath .. ":\n" .. errorMsg)
		end)
		return mapNavMesh
	end

	---The mesh bots walk. Taken once at load (or updated via PublishDraftToLive).
	---Isolated from unsaved Draft edits.
	function lib.GetLiveMapNavMesh()
		return lib.LiveMapNavMesh or lib.MapNavMesh
	end

	---The shared draft editors edit. savemesh writes this. reloadmesh and generatemesh replace it.
	function lib.GetDraftMapNavMesh()
		return lib.DraftMapNavMesh or lib.MapNavMesh
	end

	---Installs a mesh as the draft only. The live snapshot is left alone.
	---@param mapNavMesh D3Navmesh
	function lib.ReplaceDraftMapNavMesh(mapNavMesh)
		lib.DraftMapNavMesh = mapNavMesh
		lib.MapNavMesh = mapNavMesh
		mapNavMesh:InvalidateCache()
	end

	---Clones the current draft navmesh into the live navmesh and invalidates caches.
	function lib.PublishDraftToLive()
		local draft = lib.GetDraftMapNavMesh()
		if not draft then return end
		lib.LiveMapNavMesh = draft.Clone and draft:Clone() or draft
		lib.LiveMapNavMesh:InvalidateCache()
		if lib.FlowField and lib.FlowField.Invalidate then
			lib.FlowField.Invalidate()
		end
	end

	---Synchronizes a map-level navmesh parameter onto both Draft and Live meshes.
	---@param key string
	---@param val any
	function lib.SyncMapParamToLive(key, val)
		if not key or key == "" then return end
		local live = lib.LiveMapNavMesh
		if live and live ~= lib.DraftMapNavMesh then
			live:SetParam(key, val)
		end
	end

	function lib.SaveMapNavMesh()
		local draft = lib.GetDraftMapNavMesh()
		file.Write(lib.MapNavMeshPath, draft:SerializeSorted())
		file.Write(lib.MapNavMeshParamsPath, draft:ParamsSerializeSorted())
	end

	function lib.SaveMapNavMeshParams()
		file.Write(lib.MapNavMeshParamsPath, lib.GetDraftMapNavMesh():ParamsSerializeSorted())
	end

	---Loads the map mesh from disk into the draft. The first call snapshots an independent
	---clone as the live mesh so draft edits never mutate the live mesh in-place.
	function lib.LoadMapNavMesh()
		local mapNavMesh = lib.ReadMapNavMeshFromDisk()
		if not lib.LiveMapNavMesh then
			lib.LiveMapNavMesh = mapNavMesh
			local draftClone = mapNavMesh.Clone and mapNavMesh:Clone() or lib.ReadMapNavMeshFromDisk()
			lib.ReplaceDraftMapNavMesh(draftClone)
		else
			lib.ReplaceDraftMapNavMesh(mapNavMesh)
		end
	end
	lib.LoadMapNavMesh()
end
