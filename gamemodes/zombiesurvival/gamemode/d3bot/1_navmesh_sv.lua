return function(lib)
	lib.MapNavMeshDir = "d3bot/navmesh/map/"
	lib.MapNavMeshBackupDir = "d3bot/navmesh/backups/"
	lib.NavMeshMaxBackupsPerMap = 5
	lib.NavUndoMaxSteps = 30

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

	lib.NetMsg = lib.NetMsg or {}
	lib.NetMsg.NAVMESH = lib.NetMsg.NAVMESH or (NET_MSG and NET_MSG.D3BOT_NAVMESH) or lib.MapNavMeshNetworkStr or "D3bot Map NavMesh"
	lib.NetMsg.NAVMESH_DELTA = lib.NetMsg.NAVMESH_DELTA or (NET_MSG and NET_MSG.D3BOT_NAVMESH_DELTA) or "D3bot Map NavMesh Delta"
	lib.NetMsg.DEBUG_PATH = lib.NetMsg.DEBUG_PATH or (NET_MSG and NET_MSG.D3BOT_DEBUG_PATH) or "D3bot Debug Path"
	lib.NetMsg.NAVMESH_EDITOR_CMD = lib.NetMsg.NAVMESH_EDITOR_CMD or (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_CMD) or "D3bot NavMesh Editor Cmd"
	lib.NetMsg.NAVMESH_EDITOR_STATE = lib.NetMsg.NAVMESH_EDITOR_STATE or (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_STATE) or "D3bot NavMesh Editor State"
	lib.NetMsg.NAVMESH_DEBUG_OVERLAY = lib.NetMsg.NAVMESH_DEBUG_OVERLAY or (NET_MSG and NET_MSG.D3BOT_NAVMESH_DEBUG_OVERLAY) or "D3bot NavMesh Debug Overlay"
	lib.NetMsg.NAVMESH_VALIDATE = lib.NetMsg.NAVMESH_VALIDATE or (NET_MSG and NET_MSG.D3BOT_NAVMESH_VALIDATE) or "D3bot NavMesh Validate"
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
	ensureNetworkString(lib.NetMsg.NAVMESH_EDITOR_CMD)
	ensureNetworkString(lib.NetMsg.NAVMESH_EDITOR_STATE)
	ensureNetworkString(lib.NetMsg.NAVMESH_DEBUG_OVERLAY)
	ensureNetworkString(lib.NetMsg.NAVMESH_VALIDATE)

	local navUploadSeq = 0

	local function filterValidRecipients(list)
		local out = {}
		for i = 1, #list do
			local p = list[i]
			if IsValid(p) then
				out[#out + 1] = p
			end
		end
		return out
	end

	function lib.UploadMapNavMesh(plOrPls, navMesh)
		local recipients
		if istable(plOrPls) then
			recipients = filterValidRecipients(plOrPls)
			if #recipients == 0 then return end
		elseif IsValid(plOrPls) then
			recipients = { plOrPls }
		else
			return
		end

		navMesh = navMesh or lib.GetDraftMapNavMesh()
		local serialized = navMesh and navMesh:Serialize() or ""
		local rawData = (serialized ~= "" and util.Compress(serialized)) or ""
		local dataLen = #rawData
		-- 留足 16KB 帧头余量（远离 64KB 单包上限），多片时分帧下发防可靠缓冲溢出断线
		local maxChunkSize = 48 * 1024

		local chunks = {}
		for i = 1, dataLen, maxChunkSize do
			local dataLeft = dataLen + 1 - i
			local chunkSize = math.min(maxChunkSize, dataLeft)
			chunks[#chunks + 1] = string.sub(rawData, i, i + chunkSize - 1)
		end

		local function sendFinish(targets)
			net.Start(lib.NetMsg.NAVMESH, false)
			net.WriteBool(true)
			net.WriteUInt(0, 16)
			net.Send(targets)
		end

		-- 单片或无 timer 环境直接同步发送
		if #chunks <= 1 or not (timer and timer.Create) then
			for idx = 1, #chunks do
				local subDataComp = chunks[idx]
				net.Start(lib.NetMsg.NAVMESH, false)
				net.WriteBool(false)
				net.WriteUInt(#subDataComp, 16)
				net.WriteData(subDataComp, #subDataComp)
				net.Send(recipients)
			end
			sendFinish(recipients)
			return
		end

		navUploadSeq = navUploadSeq + 1
		local timerId = "D3bot_UploadNavMesh_" .. tostring(navUploadSeq)
		local nextIdx = 1

		local function sendNextChunk()
			local alive = filterValidRecipients(recipients)
			if #alive == 0 then
				timer.Remove(timerId)
				return
			end
			if nextIdx <= #chunks then
				local subDataComp = chunks[nextIdx]
				nextIdx = nextIdx + 1
				net.Start(lib.NetMsg.NAVMESH, false)
				net.WriteBool(false)
				net.WriteUInt(#subDataComp, 16)
				net.WriteData(subDataComp, #subDataComp)
				net.Send(alive)
			else
				sendFinish(alive)
				timer.Remove(timerId)
			end
		end

		sendNextChunk()
		timer.Create(timerId, 0.05, #chunks + 1, sendNextChunk)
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

	-- ============================================================================
	-- Draft / Live State, 30-Step Undo/Redo History & Auto-Backup Rotation
	-- ============================================================================
	lib.NavUndoStack = lib.NavUndoStack or {}
	lib.NavRedoStack = lib.NavRedoStack or {}
	lib.DraftDirty = false
	lib.DraftUnpublished = false

	local function captureDraftSnapshot(label)
		local draft = lib.GetDraftMapNavMesh()
		if not draft then return nil end
		return {
			serialized = draft:Serialize(),
			paramsSerialized = draft:ParamsSerializeSorted(),
			nextNodeId = draft.NextNodeId or 1,
			label = tostring(label or "edit"),
		}
	end

	local function restoreDraftSnapshot(snap)
		if not snap then return false end
		local restored = lib.DeserializeNavMesh(snap.serialized or "")
		if snap.paramsSerialized and snap.paramsSerialized ~= "" then
			restored:DeserializeNavMeshParams(snap.paramsSerialized)
		end
		if snap.nextNodeId and snap.nextNodeId > (restored.NextNodeId or 1) then
			restored.NextNodeId = snap.nextNodeId
		end
		lib.ReplaceDraftMapNavMesh(restored)
		return true
	end

	function lib.ResetNavMeshHistory()
		lib.NavUndoStack = {}
		lib.NavRedoStack = {}
	end

	---Captures the current Draft BEFORE a mutation so Undo can restore it.
	---@param label string|nil
	function lib.PushNavMeshUndoSnapshot(label)
		local snap = captureDraftSnapshot(label)
		if not snap then return false end
		local stack = lib.NavUndoStack
		stack[#stack + 1] = snap
		local maxSteps = math.max(tonumber(lib.NavUndoMaxSteps) or 30, 1)
		while #stack > maxSteps do
			table.remove(stack, 1)
		end
		lib.NavRedoStack = {}
		lib.DraftDirty = true
		lib.DraftUnpublished = true
		return true
	end

	---Restores the most recent Draft snapshot from the Undo stack.
	---@return boolean ok
	---@return string|nil label
	function lib.UndoNavMeshDraft()
		local undoStack = lib.NavUndoStack
		if #undoStack == 0 then return false, nil end
		local prevSnap = table.remove(undoStack)
		local curSnap = captureDraftSnapshot(prevSnap.label)
		if curSnap then
			lib.NavRedoStack[#lib.NavRedoStack + 1] = curSnap
		end
		restoreDraftSnapshot(prevSnap)
		lib.DraftDirty = true
		lib.DraftUnpublished = true
		return true, prevSnap.label
	end

	---Re-applies the most recently undone Draft snapshot.
	---@return boolean ok
	---@return string|nil label
	function lib.RedoNavMeshDraft()
		local redoStack = lib.NavRedoStack
		if #redoStack == 0 then return false, nil end
		local nextSnap = table.remove(redoStack)
		local curSnap = captureDraftSnapshot(nextSnap.label)
		if curSnap then
			lib.NavUndoStack[#lib.NavUndoStack + 1] = curSnap
		end
		restoreDraftSnapshot(nextSnap)
		lib.DraftDirty = true
		lib.DraftUnpublished = true
		return true, nextSnap.label
	end

	function lib.GetNavMeshCounts(navMesh)
		if not navMesh then return 0, 0 end
		local nodes, links = 0, 0
		if navMesh.NodeById then
			for _ in pairs(navMesh.NodeById) do nodes = nodes + 1 end
		end
		if navMesh.LinkById then
			for _ in pairs(navMesh.LinkById) do links = links + 1 end
		end
		return nodes, links
	end

	function lib.GetNavMeshEditorSummary()
		local draftNodes, draftLinks = lib.GetNavMeshCounts(lib.GetDraftMapNavMesh())
		local liveNodes, liveLinks = lib.GetNavMeshCounts(lib.GetLiveMapNavMesh())
		local undoTop = lib.NavUndoStack[#lib.NavUndoStack]
		local redoTop = lib.NavRedoStack[#lib.NavRedoStack]
		return {
			draftNodes = draftNodes,
			draftLinks = draftLinks,
			liveNodes = liveNodes,
			liveLinks = liveLinks,
			dirty = not not lib.DraftDirty,
			unpublished = not not lib.DraftUnpublished,
			undoCount = #lib.NavUndoStack,
			redoCount = #lib.NavRedoStack,
			nextUndoLabel = undoTop and undoTop.label or "",
			nextRedoLabel = redoTop and redoTop.label or "",
		}
	end

	---Creates a timestamped backup of the current saved navmesh on disk before overwriting,
	---pruning older backups for the same map beyond `lib.NavMeshMaxBackupsPerMap`.
	---@param mapName string|nil
	---@param timestampOverride string|nil
	---@return boolean backedUp
	---@return string|nil backupRelPath
	function lib.BackupMapNavMesh(mapName, timestampOverride)
		mapName = mapName or game.GetMap()
		local srcPath = lib.GetMapNavMeshPath(mapName)
		if not file.Exists(srcPath, "DATA") then
			return false, nil
		end
		local raw = file.Read(srcPath, "DATA")
		if not raw or raw == "" then
			return false, nil
		end

		file.CreateDir(lib.MapNavMeshBackupDir)
		local stamp = timestampOverride or os.date("%Y%m%d_%H%M%S")
		local baseName = mapName .. "_" .. stamp
		local backupPath = lib.MapNavMeshBackupDir .. baseName .. ".txt"
		local suffix = 1
		while file.Exists(backupPath, "DATA") do
			backupPath = lib.MapNavMeshBackupDir .. baseName .. "_" .. tostring(suffix) .. ".txt"
			suffix = suffix + 1
		end
		file.Write(backupPath, raw)

		local srcParamsPath = lib.GetMapNavMeshParamsPath(mapName)
		if file.Exists(srcParamsPath, "DATA") then
			local rawParams = file.Read(srcParamsPath, "DATA")
			if rawParams and rawParams ~= "" then
				local paramsBackupPath = backupPath:sub(1, -5) .. ".params.txt"
				file.Write(paramsBackupPath, rawParams)
			end
		end

		-- Prune oldest backups beyond max per map.
		local maxKeep = math.max(tonumber(lib.NavMeshMaxBackupsPerMap) or 5, 1)
		local found = file.Find(lib.MapNavMeshBackupDir .. mapName .. "_*.txt", "DATA") or {}
		local primaries = {}
		for i = 1, #found do
			local fname = found[i]
			if not fname:find("%.params%.txt$") then
				primaries[#primaries + 1] = fname
			end
		end
		table.sort(primaries)
		local excess = #primaries - maxKeep
		if excess > 0 and file.Delete then
			for i = 1, excess do
				local oldFile = primaries[i]
				file.Delete(lib.MapNavMeshBackupDir .. oldFile)
				local oldParams = oldFile:sub(1, -5) .. ".params.txt"
				if file.Exists(lib.MapNavMeshBackupDir .. oldParams, "DATA") then
					file.Delete(lib.MapNavMeshBackupDir .. oldParams)
				end
			end
		end

		return true, backupPath
	end

	---Clones the current draft navmesh into the live navmesh and invalidates caches.
	function lib.PublishDraftToLive()
		local draft = lib.GetDraftMapNavMesh()
		if not draft then return false end
		lib.LiveMapNavMesh = draft.Clone and draft:Clone() or draft
		lib.LiveMapNavMesh:InvalidateCache()
		if lib.FlowField and lib.FlowField.Invalidate then
			lib.FlowField.Invalidate()
		end
		if lib.RecastNav and lib.RecastNav.SyncBlockVolumes then
			lib.RecastNav.SyncBlockVolumes()
		end
		if lib.ClearBlacklists then
			lib.ClearBlacklists()
		end
		lib.DraftUnpublished = false
		if lib.UpdateMapNavMeshUiViewers then
			lib.UpdateMapNavMeshUiViewers()
		end
		if lib.BroadcastNavMeshEditorState then
			lib.BroadcastNavMeshEditorState()
		end
		return true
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

	---Saves the Draft navmesh to disk (with timestamped backup).
	---Does NOT publish Draft to Live (manual separation).
	function lib.SaveMapNavMesh(timestampOverride)
		local draft = lib.GetDraftMapNavMesh()
		if not draft then return false, nil end
		local backedUp, backupPath = lib.BackupMapNavMesh(game.GetMap(), timestampOverride)
		file.Write(lib.MapNavMeshPath, draft:SerializeSorted())
		file.Write(lib.MapNavMeshParamsPath, draft:ParamsSerializeSorted())
		lib.DraftDirty = false
		if lib.BroadcastNavMeshEditorState then
			lib.BroadcastNavMeshEditorState()
		end
		return true, backedUp and backupPath or nil
	end

	function lib.SaveMapNavMeshParams()
		file.Write(lib.MapNavMeshParamsPath, lib.GetDraftMapNavMesh():ParamsSerializeSorted())
	end

	---Loads the map mesh from disk into the draft. The first call snapshots an independent
	---clone as the live mesh so draft edits never mutate the live mesh in-place.
	function lib.LoadMapNavMesh()
		local mapNavMesh = lib.ReadMapNavMeshFromDisk()
		lib.ResetNavMeshHistory()
		lib.DraftDirty = false
		if not lib.LiveMapNavMesh then
			lib.LiveMapNavMesh = mapNavMesh
			local draftClone = mapNavMesh.Clone and mapNavMesh:Clone() or lib.ReadMapNavMeshFromDisk()
			lib.ReplaceDraftMapNavMesh(draftClone)
			lib.DraftUnpublished = false
		else
			lib.ReplaceDraftMapNavMesh(mapNavMesh)
			local liveSer = lib.LiveMapNavMesh.SerializeSorted and lib.LiveMapNavMesh:SerializeSorted() or ""
			local draftSer = mapNavMesh.SerializeSorted and mapNavMesh:SerializeSorted() or ""
			lib.DraftUnpublished = (liveSer ~= draftSer)
		end
		if lib.BroadcastNavMeshEditorState then
			lib.BroadcastNavMeshEditorState()
		end
	end
	lib.LoadMapNavMesh()
end
