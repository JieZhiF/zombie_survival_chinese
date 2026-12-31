return function(lib)
	local from = lib.From

	local function round(num) return math.Round(num * 10) / 10 end

	-- ============================================================================
	-- Pure, Unit-Testable NavMesh Editor Helpers
	-- ============================================================================

	---Returns true if `pl` is allowed to execute server-side navmesh editor actions.
	---Console/RCON (`not IsValid(pl)`) is allowed for non-player commands; players must be SuperAdmin.
	function lib.CanEditNavMesh(pl)
		if not pl or (IsValid and not IsValid(pl)) then return true end
		return pl.IsSuperAdmin and pl:IsSuperAdmin() or false
	end

	---Snaps XY coordinates to multiples of `gridSize` when `gridSize > 0` and rounds XYZ to 0.1.
	function lib.ApplyNavGridSnap(pos, gridSize)
		if not pos then return nil end
		local x, y, z = pos.x or 0, pos.y or 0, pos.z or 0
		gridSize = tonumber(gridSize) or 0
		if gridSize > 0 then
			x = math.Round(x / gridSize) * gridSize
			y = math.Round(y / gridSize) * gridSize
		end
		return Vector(round(x), round(y), round(z))
	end

	---Traces downward from `pos + (0,0,16)` to `pos - (0,0,128)` to snap node Z onto solid geometry.
	function lib.SnapNavPosToGround(pos, traceFn)
		if not pos then return nil end
		local doTrace = traceFn or (util and util.TraceLine)
		if not doTrace then return pos end
		local tr = doTrace({
			start = Vector(pos.x, pos.y, pos.z + 16),
			endpos = Vector(pos.x, pos.y, pos.z - 128),
			mask = MASK_SOLID_BRUSHONLY or 16395,
		})
		if tr and tr.Hit and not tr.StartSolid and tr.HitPos then
			return Vector(pos.x, pos.y, round(tr.HitPos.z))
		end
		return pos
	end

	---Creates or updates a link so `Direction` points from `fromNode` toward `toNode`.
	---If `flipIfMatching` is true and the link already points `fromNode -> toNode`, flips it to the opposite direction.
	function lib.SetDirectionalLink(draft, fromNode, toNode, flipIfMatching)
		if not draft or not fromNode or not toNode or fromNode == toNode then return nil end
		local link = draft:ForceGetLink(fromNode, toNode)
		if not link or not link.Nodes then return nil end
		local forwardDir = (link.Nodes[1] == fromNode) and "Forward" or "Backward"
		local oppositeDir = (forwardDir == "Forward") and "Backward" or "Forward"
		if flipIfMatching and link.Params and link.Params.Direction == forwardDir then
			link:SetParam("Direction", oppositeDir)
		else
			link:SetParam("Direction", forwardDir)
		end
		return link
	end

	---Cycles a link's `Direction` parameter: nil -> Forward -> Backward -> nil.
	function lib.CycleLinkDirection(link)
		if not link or link.Type ~= "link" then return nil end
		local cur = link.Params and link.Params.Direction
		if cur == nil or cur == "" then
			link:SetParam("Direction", "Forward")
			return "Forward"
		elseif cur == "Forward" then
			link:SetParam("Direction", "Backward")
			return "Backward"
		else
			link:SetParam("Direction", "")
			return nil
		end
	end

	---Translates a list of nodes (and any Area bounds they have) by `deltaVec`.
	function lib.BatchTranslateNodes(nodes, deltaVec)
		if not nodes or not deltaVec then return 0 end
		local dx, dy, dz = deltaVec.x or 0, deltaVec.y or 0, deltaVec.z or 0
		local count = 0
		for _, node in ipairs(nodes) do
			if node and node.NavMesh and node.Params then
				local p = node.Params
				node:SetParam("X", round((tonumber(p.X) or node.Pos.x or 0) + dx))
				node:SetParam("Y", round((tonumber(p.Y) or node.Pos.y or 0) + dy))
				node:SetParam("Z", round((tonumber(p.Z) or node.Pos.z or 0) + dz))
				if p.AreaXMin ~= nil then node:SetParam("AreaXMin", round(p.AreaXMin + dx)) end
				if p.AreaXMax ~= nil then node:SetParam("AreaXMax", round(p.AreaXMax + dx)) end
				if p.AreaYMin ~= nil then node:SetParam("AreaYMin", round(p.AreaYMin + dy)) end
				if p.AreaYMax ~= nil then node:SetParam("AreaYMax", round(p.AreaYMax + dy)) end
				count = count + 1
			end
		end
		return count
	end

	---Sets (or clears when `val == ""`) parameter `key` on all nodes in `nodes`.
	function lib.BatchSetNodeParam(nodes, key, val)
		if not nodes or not key or key == "" then return 0 end
		local count = 0
		for _, node in ipairs(nodes) do
			if node and node.NavMesh and node.SetParam then
				node:SetParam(key, val)
				count = count + 1
			end
		end
		return count
	end

	---Removes all valid nodes in `nodes` safely.
	function lib.BatchDeleteNodes(nodes)
		if not nodes then return 0 end
		local copy = {}
		for i = 1, #nodes do copy[i] = nodes[i] end
		local count = 0
		for i = 1, #copy do
			local node = copy[i]
			if node and node.NavMesh and node.Remove then
				node:Remove()
				count = count + 1
			end
		end
		return count
	end

	-- ============================================================================
	-- Editor Session State
	-- ============================================================================

	local selectedNodesOrNilByPl = {}
	local editModeByPl = {}
	local subscribers = {}
	local subscriptionTypeOrNilByPl = {}
	local nextEditActionByPl = {}
	local lastParamByPl = {}
	local cursorHintByPl = {}
	local lastChainNodeIdByPl = {}
	local ctrlHeldByPl = {}
	local advancedUiByPl = {}
	local EDIT_CLICK_COOLDOWN = 0.05
	local CURSOR_HINT_TTL = 0.5

	local function notifyPlayer(pl, msg)
		if IsValid and IsValid(pl) then
			if pl.ChatPrint then pl:ChatPrint(msg) end
		else
			print(msg)
		end
	end

	local function pruneSelection(pl)
		local sel = selectedNodesOrNilByPl[pl]
		if not sel then return {} end
		local draft = lib.GetDraftMapNavMesh()
		local nodeById = draft and draft.NodeById or {}
		local cleaned = {}
		for i = 1, #sel do
			local n = sel[i]
			if n and n.Id and nodeById[n.Id] then
				cleaned[#cleaned + 1] = nodeById[n.Id]
			end
		end
		if #cleaned == 0 then
			selectedNodesOrNilByPl[pl] = nil
			return {}
		end
		selectedNodesOrNilByPl[pl] = cleaned
		return cleaned
	end

	local function hasSelection(pl)
		return #pruneSelection(pl) > 0
	end

	local function getSelectedNodes(pl)
		return pruneSelection(pl)
	end

	local function getActiveChainAnchor(pl)
		local draft = lib.GetDraftMapNavMesh()
		if not draft or not draft.NodeById then return nil end
		local sel = getSelectedNodes(pl)
		if #sel > 0 then
			return sel[#sel]
		end
		local anchorId = lastChainNodeIdByPl[pl]
		if anchorId and draft.NodeById[anchorId] then
			return draft.NodeById[anchorId]
		end
		return nil
	end

	function lib.SetLastMapNavMeshParam(pl, key, val)
		if IsValid and IsValid(pl) then
			lastParamByPl[pl] = { Key = key, Value = val }
		end
		lib.lastParamKey = key
		lib.lastParamValue = val
	end

	function lib.GetLastMapNavMeshParam(pl)
		local entry = pl and lastParamByPl[pl]
		if entry then return entry.Key, entry.Value end
		return lib.lastParamKey, lib.lastParamValue
	end

	---Stores a client-reported cursored item ID for `pl` (validated against Draft on use).
	function lib.SetEditorCursorHint(pl, itemId)
		if not pl then return end
		if itemId == nil or itemId == "" then
			cursorHintByPl[pl] = nil
			return
		end
		cursorHintByPl[pl] = {
			id = lib.DeserializeNavMeshItemId and lib.DeserializeNavMeshItemId(tostring(itemId)) or itemId,
			time = CurTime and CurTime() or 0,
		}
	end

	---Returns the active cursored item for `pl`, preferring fresh validated client cursor hints.
	function lib.GetEditorCursoredItemOrNil(pl)
		local draft = lib.GetDraftMapNavMesh()
		if not draft then return nil end
		local hint = cursorHintByPl[pl]
		if hint and hint.id ~= nil then
			local now = CurTime and CurTime() or 0
			if (now - (hint.time or 0)) <= CURSOR_HINT_TTL then
				local hinted = draft.ItemById and draft.ItemById[hint.id]
				if hinted then
					return hinted
				end
			end
		end
		return draft:GetCursoredItemOrNil(pl)
	end

	local function getCursoredPosOrNil(pl)
		local trR = pl:GetEyeTrace()
		if not trR or not trR.Hit then return nil end
		return trR.HitPos
	end

	local function getCursoredNodeOrNil(pl)
		local item = lib.GetEditorCursoredItemOrNil(pl)
		if not item or item.Type ~= "node" then return nil end
		return item
	end

	local function getPlayerGridSnap(pl)
		if IsValid and IsValid(pl) and pl.GetInfoNum then
			return math.Clamp(math.floor(pl:GetInfoNum("d3bot_navmeshing_gridsnap", 0)), 0, 128)
		end
		return 0
	end

	local function getPlayerGroundSnap(pl)
		if IsValid and IsValid(pl) and pl.GetInfoNum then
			return pl:GetInfoNum("d3bot_navmeshing_groundsnap", 1) ~= 0
		end
		return true
	end

	local function resolveTargetPos(pl, allowGroundSnap)
		local rawPos = getCursoredPosOrNil(pl)
		if not rawPos then return nil end
		local snapped = lib.ApplyNavGridSnap(rawPos, getPlayerGridSnap(pl))
		if allowGroundSnap and getPlayerGroundSnap(pl) then
			snapped = lib.SnapNavPosToGround(snapped)
		end
		return snapped
	end

	local function setPos(node, pos)
		node:SetParam("X", round(pos.x))
		node:SetParam("Y", round(pos.y))
		node:SetParam("Z", round(pos.z))
	end

	local function getCursoredDirection(ang) return math.Round(math.abs(math.abs(ang) - 90) / 90) end
	local function getCursoredAxisName(pl, excludeZOrNil)
		local angs = pl:EyeAngles()
		if not excludeZOrNil and getCursoredDirection(angs.p) == 0 then return "Z" end
		return getCursoredDirection(angs.y) == 1 and "X" or "Y"
	end

	---Sends structured editor state to a single player over `D3BOT_NAVMESH_EDITOR_STATE`.
	function lib.SendNavMeshEditorState(pl)
		if not net or not net.Start or not IsValid or not IsValid(pl) then return end
		if not lib.NetMsg or not lib.NetMsg.NAVMESH_EDITOR_STATE then return end
		local summary = lib.GetNavMeshEditorSummary and lib.GetNavMeshEditorSummary() or {
			draftNodes = 0, draftLinks = 0, liveNodes = 0, liveLinks = 0,
			dirty = false, unpublished = false, undoCount = 0, redoCount = 0,
			nextUndoLabel = "", nextRedoLabel = "",
		}
		local subType = subscriptionTypeOrNilByPl[pl] or ""
		local cameraMode = pl.m_Spectate and "roam" or "entity"
		local editMode = editModeByPl[pl] or 1
		local lastKey, lastVal = lib.GetLastMapNavMeshParam(pl)
		local anchor = getActiveChainAnchor(pl)
		local sel = getSelectedNodes(pl)

		net.Start(lib.NetMsg.NAVMESH_EDITOR_STATE, false)
		net.WriteString(subType)
		net.WriteString(cameraMode)
		net.WriteUInt(math.Clamp(editMode, 1, 255), 8)
		net.WriteBool(summary.dirty == true)
		net.WriteBool(summary.unpublished == true)
		net.WriteUInt(math.min(summary.undoCount or 0, 65535), 16)
		net.WriteUInt(math.min(summary.redoCount or 0, 65535), 16)
		net.WriteString(tostring(summary.nextUndoLabel or ""))
		net.WriteString(tostring(summary.nextRedoLabel or ""))
		net.WriteUInt(math.min(summary.draftNodes or 0, 65535), 16)
		net.WriteUInt(math.min(summary.draftLinks or 0, 65535), 16)
		net.WriteUInt(math.min(summary.liveNodes or 0, 65535), 16)
		net.WriteUInt(math.min(summary.liveLinks or 0, 65535), 16)
		net.WriteString(tostring(lastKey or ""))
		net.WriteString(tostring(lastVal or ""))
		net.WriteInt(anchor and tonumber(anchor.Id) or 0, 32)
		local selCount = math.min(#sel, 4096)
		net.WriteUInt(selCount, 16)
		for i = 1, selCount do
			net.WriteInt(tonumber(sel[i].Id) or 0, 32)
		end
		net.Send(pl)
	end

	function lib.BroadcastNavMeshEditorState()
		for i = #subscribers, 1, -1 do
			local pl = subscribers[i]
			if not IsValid(pl) then
				table.remove(subscribers, i)
			else
				lib.SendNavMeshEditorState(pl)
			end
		end
	end

	local function clearSelection(pl)
		selectedNodesOrNilByPl[pl] = nil
		if IsValid and IsValid(pl) then
			lib.SendNavMeshEditorState(pl)
		end
	end

	local function selectNode(pl, node, toggleIfPresent)
		if not node or node.Type ~= "node" then return false end
		local sel = pruneSelection(pl)
		for i = 1, #sel do
			if sel[i].Id == node.Id then
				if toggleIfPresent then
					table.remove(sel, i)
					if #sel == 0 then selectedNodesOrNilByPl[pl] = nil end
					lib.SendNavMeshEditorState(pl)
					return true
				end
				return false
			end
		end
		sel[#sel + 1] = node
		selectedNodesOrNilByPl[pl] = sel
		lib.SendNavMeshEditorState(pl)
		return true
	end

	local function trySelectCursoredNode(pl, toggleIfPresent)
		local cursoredNodeOrNil = getCursoredNodeOrNil(pl)
		if not cursoredNodeOrNil then return false end
		return selectNode(pl, cursoredNodeOrNil, toggleIfPresent)
	end

	local function getActiveEditors()
		local editors = {}
		for _, pl in ipairs(subscribers) do
			if IsValid(pl) and subscriptionTypeOrNilByPl[pl] == "edit" then
				table.insert(editors, pl)
			end
		end
		return editors
	end

	local function notifyDraftItemChanged(op, itemOrId)
		local editors = getActiveEditors()
		if #editors == 0 then return end
		if lib.BroadcastNavMeshDelta then
			if op == "set_item" and istable(itemOrId) then
				lib.BroadcastNavMeshDelta(editors, "set_item", {
					id = itemOrId.Id,
					Id = itemOrId.Id,
					item = itemOrId,
					params = itemOrId.Params,
					Params = itemOrId.Params,
				})
				lib.BroadcastNavMeshEditorState()
				return
			elseif op == "del_item" then
				local id = istable(itemOrId) and itemOrId.Id or itemOrId
				lib.BroadcastNavMeshDelta(editors, "del_item", {
					id = id,
					Id = id,
				})
				lib.BroadcastNavMeshEditorState()
				return
			end
		end
		lib.UploadMapNavMesh(editors, lib.GetDraftMapNavMesh())
		lib.BroadcastNavMeshEditorState()
	end

	local function syncFullDraftToEditors()
		local editors = getActiveEditors()
		if #editors > 0 then
			lib.UploadMapNavMesh(editors, lib.GetDraftMapNavMesh())
		end
		lib.BroadcastNavMeshEditorState()
	end

	local function performUndo(pl)
		if not lib.UndoNavMeshDraft then return end
		local ok, label = lib.UndoNavMeshDraft()
		if not ok then
			notifyPlayer(pl, "[DEbot] 没有可撤销的操作。")
			return
		end
		for _, ed in ipairs(getActiveEditors()) do
			selectedNodesOrNilByPl[ed] = nil
		end
		syncFullDraftToEditors()
		notifyPlayer(pl, "[DEbot] 已撤销：" .. tostring(label or "edit"))
	end

	local function performRedo(pl)
		if not lib.RedoNavMeshDraft then return end
		local ok, label = lib.RedoNavMeshDraft()
		if not ok then
			notifyPlayer(pl, "[DEbot] 没有可重做的操作。")
			return
		end
		for _, ed in ipairs(getActiveEditors()) do
			selectedNodesOrNilByPl[ed] = nil
		end
		syncFullDraftToEditors()
		notifyPlayer(pl, "[DEbot] 已重做：" .. tostring(label or "edit"))
	end

	local function performSave(pl)
		local ok, backupPath = lib.SaveMapNavMesh()
		if not ok then
			notifyPlayer(pl, "[DEbot] 保存失败：草稿网格不可用。")
			return
		end
		local extra = backupPath and ("（已自动备份至 data/" .. backupPath .. "）") or ""
		notifyPlayer(pl, "[DEbot] 草稿已保存到磁盘" .. extra .. "。执行 d3bot_nav_publish 或 !bot publishmesh 以应用到运行中的机器人。")
	end

	local function performPublish(pl)
		local ok = lib.PublishDraftToLive()
		if ok then
			notifyPlayer(pl, "[DEbot] 已将草稿发布到 Live 导航网格并刷新 FlowField。")
		else
			notifyPlayer(pl, "[DEbot] 发布失败：草稿网格不可用。")
		end
	end

	function lib.SendNavValidateReport(pl, report)
		if not net or not net.Start or not IsValid or not IsValid(pl) then return end
		if not lib.NetMsg or not lib.NetMsg.NAVMESH_VALIDATE then return end
		report = report or { counts = { total = 0, error = 0, warn = 0, info = 0 }, issues = {}, truncated = false }
		local c = report.counts or {}
		local issues = report.issues or {}
		local sendCount = math.min(#issues, 256)

		net.Start(lib.NetMsg.NAVMESH_VALIDATE, false)
		net.WriteUInt(math.min(c.total or 0, 65535), 16)
		net.WriteUInt(math.min(c.error or 0, 65535), 16)
		net.WriteUInt(math.min(c.warn or 0, 65535), 16)
		net.WriteUInt(math.min(c.info or 0, 65535), 16)
		net.WriteBool(report.truncated == true)
		net.WriteUInt(sendCount, 16)
		for i = 1, sendCount do
			local it = issues[i]
			net.WriteString(tostring(it.code or ""))
			net.WriteString(tostring(it.severity or "warn"))
			net.WriteString(tostring(it.itemType or "node"))
			net.WriteString(tostring(it.itemId or ""))
			net.WriteString(tostring(it.detail or ""))
		end
		net.Send(pl)
	end

	local function performValidate(pl)
		if not lib.NavValidator or not lib.NavValidator.Validate then
			notifyPlayer(pl, "[DEbot] 质检模块未加载。")
			return nil
		end
		local report = lib.NavValidator.Validate(lib.GetDraftMapNavMesh())
		if IsValid and IsValid(pl) then
			lib.SendNavValidateReport(pl, report)
		end
		local c = report.counts or {}
		notifyPlayer(pl, string.format("[DEbot] 质检完成：共 %d 项（严重 %d / 警告 %d / 提示 %d）。",
			c.total or 0, c.error or 0, c.warn or 0, c.info or 0))
		return report
	end

	local function teleportPlayerToItem(pl, itemIdStr)
		if not IsValid or not IsValid(pl) then return end
		local draft = lib.GetDraftMapNavMesh()
		local id = lib.DeserializeNavMeshItemId(itemIdStr)
		local item = draft and draft.ItemById and draft.ItemById[id]
		if not item or not item.GetFocusPos then
			notifyPlayer(pl, "[DEbot] 未找到可定位元素：" .. tostring(itemIdStr))
			return
		end
		local focusPos = item:GetFocusPos()
		local camPos = pl.m_Spectate and (focusPos + Vector(0, -70, 55)) or (focusPos + Vector(0, 0, 8))
		pl:SetPos(camPos)
		local lookAng = (focusPos - camPos):Angle()
		pl:SetEyeAngles(lookAng)
	end

	local function performAutoFix(pl, fixMode)
		if not lib.NavValidator or not lib.NavValidator.AutoFix then
			notifyPlayer(pl, "[DEbot] 质检修复模块未加载。")
			return
		end
		fixMode = (fixMode and fixMode ~= "") and fixMode or "all_safe"
		local draft = lib.GetDraftMapNavMesh()
		local prevDirty = lib.DraftDirty
		local prevUnpub = lib.DraftUnpublished
		lib.PushNavMeshUndoSnapshot("自动清理: " .. fixMode)
		local stats = lib.NavValidator.AutoFix(draft, fixMode)
		if (stats.totalChanged or 0) == 0 then
			-- Pop the no-op snapshot cleanly
			if lib.NavUndoStack and #lib.NavUndoStack > 0 then
				table.remove(lib.NavUndoStack)
			end
			lib.DraftDirty = prevDirty
			lib.DraftUnpublished = prevUnpub
			notifyPlayer(pl, "[DEbot] 自动清理完成：未发现可自动修复项。")
			performValidate(pl)
			return
		end
		syncFullDraftToEditors()
		notifyPlayer(pl, string.format("[DEbot] 自动清理完成（可 Ctrl+Z 撤销）：删孤立点 %d、修退化区 %d、清无效参 %d。",
			stats.removedOrphans or 0, stats.fixedAreas or 0, stats.cleanedParams or 0))
		performValidate(pl)
	end

	-- ============================================================================
	-- Upgraded 8 Edit Modes (Undo-Safe, Chain-Draw, One-Way, Snap, Multi-Select)
	-- ============================================================================

	local editModes = {
		{	Name = "Create Node",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local targetPos = resolveTargetPos(pl, true)
					if not targetPos then return end
					lib.PushNavMeshUndoSnapshot("创建节点")
					local draft = lib.GetDraftMapNavMesh()
					local node = draft:NewNode()
					setPos(node, targetPos)
					lastChainNodeIdByPl[pl] = node.Id
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", node)
				end,
				[IN_ATTACK2] = function(pl)
					-- 连画模式：建点并自动连到上一个选中/创建的锚点节点
					local targetPos = resolveTargetPos(pl, true)
					if not targetPos then return end
					local draft = lib.GetDraftMapNavMesh()
					local anchor = getActiveChainAnchor(pl)
					lib.PushNavMeshUndoSnapshot("连画节点")
					local node = draft:NewNode()
					setPos(node, targetPos)
					local link = anchor and draft:ForceGetLink(anchor, node) or nil
					lastChainNodeIdByPl[pl] = node.Id
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", node)
					if link then
						notifyDraftItemChanged("set_item", link)
					end
				end } },
		{	Name = "Link Nodes",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local sel = getSelectedNodes(pl)
					if #sel == 0 then
						trySelectCursoredNode(pl, false)
					else
						local targetNode = getCursoredNodeOrNil(pl)
						if not targetNode then return end
						local draft = lib.GetDraftMapNavMesh()
						lib.PushNavMeshUndoSnapshot("连接节点")
						local lastLink
						local createdCount = 0
						for i = 1, #sel do
							if sel[i] ~= targetNode then
								lastLink = draft:ForceGetLink(sel[i], targetNode)
								if lastLink then createdCount = createdCount + 1 end
							end
						end
						clearSelection(pl)
						draft:InvalidateCache()
						if createdCount == 1 and lastLink then
							notifyDraftItemChanged("set_item", lastLink)
						else
							syncFullDraftToEditors()
						end
					end
				end,
				[IN_ATTACK2] = function(pl)
					-- 右键一键单向边 / 翻转连线方向
					local draft = lib.GetDraftMapNavMesh()
					local sel = getSelectedNodes(pl)
					if #sel == 0 then
						local item = lib.GetEditorCursoredItemOrNil(pl)
						if item and item.Type == "link" then
							lib.PushNavMeshUndoSnapshot("切换单向边")
							local newDir = lib.CycleLinkDirection(item)
							draft:InvalidateCache()
							notifyDraftItemChanged("set_item", item)
							notifyPlayer(pl, "[DEbot] 连线 " .. tostring(item.Id) .. " 方向：" .. (newDir or "双向"))
						end
						return
					end
					local targetNode = getCursoredNodeOrNil(pl)
					if not targetNode then return end
					lib.PushNavMeshUndoSnapshot("创建单向边")
					local lastLink
					local changed = 0
					for i = 1, #sel do
						if sel[i] ~= targetNode then
							lastLink = lib.SetDirectionalLink(draft, sel[i], targetNode, true)
							if lastLink then changed = changed + 1 end
						end
					end
					clearSelection(pl)
					draft:InvalidateCache()
					if changed == 1 and lastLink then
						notifyDraftItemChanged("set_item", lastLink)
					else
						syncFullDraftToEditors()
					end
				end } },
		{	Name = "Merge/Split/Extend Nodes",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then
						clearSelection(pl)
						trySelectCursoredNode(pl, false)
					else
						local node = getCursoredNodeOrNil(pl)
						if not node or node == selectedNode then return end
						lib.PushNavMeshUndoSnapshot("合并节点")
						selectedNode:MergeWithNode(node)
						clearSelection(pl)
						lib.GetDraftMapNavMesh():InvalidateCache()
						syncFullDraftToEditors()
					end
				end,
				[IN_ATTACK2] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then return end
					local targetPos = resolveTargetPos(pl, false)
					if not targetPos then return end
					local cursoredAxisName = getCursoredAxisName(pl, true)
					lib.PushNavMeshUndoSnapshot("拆分/延伸节点")
					if not selectedNode:Split(targetPos, cursoredAxisName) then
						selectedNode:Extend(targetPos, cursoredAxisName)
					end
					clearSelection(pl)
					lib.GetDraftMapNavMesh():InvalidateCache()
					syncFullDraftToEditors()
				end } },
		{	Name = "Reposition Node",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local sel = getSelectedNodes(pl)
					if #sel == 0 then
						trySelectCursoredNode(pl, false)
					else
						local targetPos = resolveTargetPos(pl, true)
						if not targetPos then return end
						local draft = lib.GetDraftMapNavMesh()
						if #sel == 1 then
							lib.PushNavMeshUndoSnapshot("移动节点")
							setPos(sel[1], targetPos)
							draft:InvalidateCache()
							notifyDraftItemChanged("set_item", sel[1])
						else
							lib.PushNavMeshUndoSnapshot("批量移动节点")
							local delta = targetPos - sel[1].Pos
							lib.BatchTranslateNodes(sel, delta)
							draft:InvalidateCache()
							syncFullDraftToEditors()
						end
					end
				end,
				[IN_ATTACK2] = function(pl)
					local sel = getSelectedNodes(pl)
					if #sel == 0 then return end
					local targetPos = resolveTargetPos(pl, false)
					if not targetPos then return end
					local cursoredAxisName = getCursoredAxisName(pl)
					local posKey = cursoredAxisName:lower()
					local draft = lib.GetDraftMapNavMesh()
					if #sel == 1 then
						lib.PushNavMeshUndoSnapshot("轴向移动节点")
						sel[1]:SetParam(cursoredAxisName, round(targetPos[posKey]))
						draft:InvalidateCache()
						notifyDraftItemChanged("set_item", sel[1])
					else
						lib.PushNavMeshUndoSnapshot("批量轴向移动节点")
						local offset = round(targetPos[posKey] - sel[1].Pos[posKey])
						local delta = Vector(
							cursoredAxisName == "X" and offset or 0,
							cursoredAxisName == "Y" and offset or 0,
							cursoredAxisName == "Z" and offset or 0
						)
						lib.BatchTranslateNodes(sel, delta)
						draft:InvalidateCache()
						syncFullDraftToEditors()
					end
				end } },
		{	Name = "Resize Node Area",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					clearSelection(pl)
					trySelectCursoredNode(pl, false)
				end,
				[IN_ATTACK2] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then return end
					local targetPos = resolveTargetPos(pl, false)
					if not targetPos then return end
					local cursoredAxisName = getCursoredAxisName(pl, true)
					local cursoredPosKey = cursoredAxisName:lower()
					local cursoredDimension = round(targetPos[cursoredPosKey])
					lib.PushNavMeshUndoSnapshot("调整区域")
					selectedNode:SetParam("Area" .. cursoredAxisName .. (cursoredDimension < selectedNode.Pos[cursoredPosKey] and "Min" or "Max"), cursoredDimension)
					lib.GetDraftMapNavMesh():InvalidateCache()
					notifyDraftItemChanged("set_item", selectedNode)
				end } },
		{	Name = "Copy Nodes",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					trySelectCursoredNode(pl, true)
				end,
				[IN_ATTACK2] = function(pl)
					local targetPos = resolveTargetPos(pl, false)
					if not targetPos then return end
					local selectedNodes = getSelectedNodes(pl)
					if #selectedNodes == 0 then return end
					local cursoredAxisName = getCursoredAxisName(pl)
					local axisOffset
					local newNodeBySelectedNode = {}
					local draft = lib.GetDraftMapNavMesh()
					lib.PushNavMeshUndoSnapshot("复制节点")
					local offsetParamNamesSet = from{ cursoredAxisName, "Area" .. cursoredAxisName .. "Min", "Area" .. cursoredAxisName .. "Max" }:VsSet().R
					for idx, selectedNode in ipairs(selectedNodes) do
						if not axisOffset then axisOffset = round(targetPos[cursoredAxisName] - selectedNode.Pos[cursoredAxisName]) end
						local newNode = draft:NewNode()
						for name, v in pairs(selectedNode.Params) do
							newNode:SetParam(name, (offsetParamNamesSet[name] and v + axisOffset or v))
						end
						newNodeBySelectedNode[selectedNode] = newNode
					end
					local copiedLinks = {}
					for idx, selectedNode in ipairs(selectedNodes) do
						for linkedNode, link in pairs(selectedNode.LinkByLinkedNode) do
							if not copiedLinks[link] then
								copiedLinks[link] = true
								local nodeA, nodeB = link.Nodes[1], link.Nodes[2]
								local newA = nodeA and newNodeBySelectedNode[nodeA]
								local newB = nodeB and newNodeBySelectedNode[nodeB]
								if newA and newB then
									local newLink = draft:ForceGetLink(newA, newB)
									if newLink and link.Params then
										for paramName, paramVal in pairs(link.Params) do
											newLink:SetParam(paramName, paramVal)
										end
									end
								end
							end
						end
					end
					draft:InvalidateCache()
					syncFullDraftToEditors()
				end } },
		{	Name = "Set/Unset Last Parameter",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local lastKey, lastVal = lib.GetLastMapNavMeshParam(pl)
					if not lastKey or lastKey == "" or lastVal == nil then return end
					local sel = getSelectedNodes(pl)
					if #sel > 0 then
						lib.PushNavMeshUndoSnapshot("批量设置参数")
						lib.BatchSetNodeParam(sel, lastKey, lastVal)
						draft:InvalidateCache()
						syncFullDraftToEditors()
						return
					end
					local item = lib.GetEditorCursoredItemOrNil(pl)
					if not item then return end
					lib.PushNavMeshUndoSnapshot("设置参数")
					item:SetParam(lastKey, lastVal)
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end,
				[IN_ATTACK2] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local lastKey = lib.GetLastMapNavMeshParam(pl)
					if not lastKey or lastKey == "" then return end
					local sel = getSelectedNodes(pl)
					if #sel > 0 then
						lib.PushNavMeshUndoSnapshot("批量清除参数")
						lib.BatchSetNodeParam(sel, lastKey, "")
						draft:InvalidateCache()
						syncFullDraftToEditors()
						return
					end
					local item = lib.GetEditorCursoredItemOrNil(pl)
					if not item then return end
					lib.PushNavMeshUndoSnapshot("清除参数")
					item:SetParam(lastKey, "")
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end } },
		{	Name = "Delete Item or Area",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local sel = getSelectedNodes(pl)
					if #sel > 0 then
						lib.PushNavMeshUndoSnapshot("批量删除节点")
						lib.BatchDeleteNodes(sel)
						clearSelection(pl)
						draft:InvalidateCache()
						syncFullDraftToEditors()
						return
					end
					local item = lib.GetEditorCursoredItemOrNil(pl)
					if not item then return end
					local removedId = item.Id
					local isNode = item.Type == "node"
					lib.PushNavMeshUndoSnapshot(isNode and "删除节点" or "删除连线")
					item:Remove()
					draft:InvalidateCache()
					if isNode then
						syncFullDraftToEditors()
					else
						notifyDraftItemChanged("del_item", removedId)
					end
				end,
				[IN_ATTACK2] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local sel = getSelectedNodes(pl)
					if #sel > 0 then
						lib.PushNavMeshUndoSnapshot("批量清除区域")
						for _, node in ipairs(sel) do
							for _, name in ipairs{ "AreaXMin", "AreaXMax", "AreaYMin", "AreaYMax" } do
								node:SetParam(name, "")
							end
						end
						draft:InvalidateCache()
						syncFullDraftToEditors()
						return
					end
					local item = lib.GetEditorCursoredItemOrNil(pl)
					if not item then return end
					lib.PushNavMeshUndoSnapshot("清除区域")
					for idx, name in ipairs{ "AreaXMin", "AreaXMax", "AreaYMin", "AreaYMax" } do item:SetParam(name, "") end
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end } } }

	-- ============================================================================
	-- Subscription, Camera Mode Switching & Lossless Restore
	-- ============================================================================

	function lib.IsMapNavMeshEditor(pl) return subscriptionTypeOrNilByPl[pl] == "edit" end
	function lib.BeMapNavMeshUiSubscriber(pl) if not subscriptionTypeOrNilByPl[pl] then lib.SetMapNavMeshUiSubscription(pl, "view") end end

	local function savePreEditOrigin(pl)
		if pl.m_EditOriginSaved then return end
		pl.m_EditOriginSaved = true
		pl.m_EditOriginPos = pl:GetPos()
		pl.m_EditOriginAng = pl:EyeAngles()
		pl.m_EditOriginHP = pl:Health()
		local activeWep = pl.GetActiveWeapon and pl:GetActiveWeapon()
		pl.m_EditOriginActiveWeapon = (IsValid(activeWep) and activeWep.GetClass) and activeWep:GetClass() or nil
		pl.m_Weapons = {}
		for _, weap in ipairs(pl:GetWeapons()) do
			if IsValid(weap) then
				table.insert(pl.m_Weapons, weap:GetClass())
			end
		end
	end

	local function restorePreEditOrigin(pl)
		if not pl.m_EditOriginSaved then return end
		if pl.m_Spectate then
			if pl.m_FakeDeadRoam then
				if lib.SetFakeDead then
					lib.SetFakeDead(pl, false, "navui_roam", { restorePos = false })
				end
				pl.m_FakeDeadRoam = nil
			else
				pl:UnSpectate()
				pl:Spawn()
			end
			pl.m_Spectate = nil
		end
		if pl.m_EditOriginPos then pl:SetPos(pl.m_EditOriginPos) end
		if pl.m_EditOriginAng then pl:SetEyeAngles(pl.m_EditOriginAng) end
		if pl.m_EditOriginHP and pl.m_EditOriginHP > 0 and pl.SetHealth then
			pl:SetHealth(pl.m_EditOriginHP)
		end
		if pl.m_Weapons then
			for _, weap in ipairs(pl.m_Weapons) do
				pl:Give(weap, true)
			end
		end
		if pl.m_EditOriginActiveWeapon and pl.SelectWeapon then
			pl:SelectWeapon(pl.m_EditOriginActiveWeapon)
		end
		pl.m_EditOriginSaved = nil
		pl.m_EditOriginPos = nil
		pl.m_EditOriginAng = nil
		pl.m_EditOriginHP = nil
		pl.m_EditOriginActiveWeapon = nil
		pl.m_Weapons = nil
		pl.m_LastPos = nil
		pl.m_LastEyeAngles = nil
	end

	local function enterRoamCamera(pl)
		local curPos = pl:GetPos()
		local curAng = pl:EyeAngles()
		pl.m_Spectate = true
		-- Use safe fake-dead roam when alive so ZS never triggers death / EndRound!
		if (not pl.Alive or pl:Alive()) and lib.SetFakeDead then
			pl.m_FakeDeadRoam = true
			lib.SetFakeDead(pl, true, "navui_roam")
			pl:SetPos(curPos)
			pl:SetEyeAngles(curAng)
			return
		end
		-- Fallback only if player is already dead/spectating (never call KillSilent on alive humans)
		pl.m_FakeDeadRoam = nil
		pl:Spectate(OBS_MODE_ROAMING)
		pl:SetPos(curPos)
		pl:SetEyeAngles(curAng)
	end

	local function enterEntityCamera(pl, keepWeapons)
		local camPos = pl:GetPos()
		local camAng = pl:EyeAngles()
		if pl.m_FakeDeadRoam then
			if lib.SetFakeDead then
				lib.SetFakeDead(pl, false, "navui_roam", { restorePos = false })
			end
			pl.m_FakeDeadRoam = nil
			pl:SetPos(camPos)
			pl:SetEyeAngles(camAng)
			pl.m_Spectate = nil
			return
		end
		pl:UnSpectate()
		pl:Spawn()
		if not keepWeapons then
			pl:StripWeapons()
		end
		pl:SetPos(camPos)
		pl:SetEyeAngles(camAng)
		pl.m_Spectate = nil
	end

	function lib.SetMapNavMeshUiSubscription(pl, subscriptionTypeOrNil, isSpectator)
		if not IsValid(pl) then return end
		local formerSubscriptionTypeOrNil = subscriptionTypeOrNilByPl[pl]
		local wasSpectator = not not pl.m_Spectate
		local wantSpectator = (subscriptionTypeOrNil ~= nil) and not not isSpectator

		if subscriptionTypeOrNil == formerSubscriptionTypeOrNil and wantSpectator == wasSpectator then return end
		subscriptionTypeOrNilByPl[pl] = subscriptionTypeOrNil

		if formerSubscriptionTypeOrNil == nil and subscriptionTypeOrNil ~= nil then
			table.insert(subscribers, pl)
			local navMesh = subscriptionTypeOrNil == "edit" and lib.GetDraftMapNavMesh() or lib.GetLiveMapNavMesh()
			lib.UploadMapNavMesh(pl, navMesh)

			-- viewmode 保留武器与退出位置，仅开启 FL_NOTARGET；editmode 仍保存现场并收起武器
			if subscriptionTypeOrNil == "edit" then
				savePreEditOrigin(pl)
				pl:StripWeapons()
			end

			if wantSpectator then
				enterRoamCamera(pl)
			end
		elseif subscriptionTypeOrNil == nil then
			table.RemoveByValue(subscribers, pl)
			if pl.m_EditOriginSaved then
				restorePreEditOrigin(pl)
			elseif pl.m_Spectate then
				enterEntityCamera(pl, true)
			end
		else
			-- Transition between view <-> edit or roam <-> entity while remaining subscribed.
			if formerSubscriptionTypeOrNil ~= "edit" and subscriptionTypeOrNil == "edit" then
				savePreEditOrigin(pl)
				pl:StripWeapons()
			end
			if wantSpectator and not wasSpectator then
				enterRoamCamera(pl)
			elseif not wantSpectator and wasSpectator then
				enterEntityCamera(pl, subscriptionTypeOrNil == "view")
			end
		end

		if formerSubscriptionTypeOrNil == "edit" and subscriptionTypeOrNil ~= "edit" then
			selectedNodesOrNilByPl[pl] = nil
			cursorHintByPl[pl] = nil
			lastChainNodeIdByPl[pl] = nil
			ctrlHeldByPl[pl] = nil
			advancedUiByPl[pl] = nil
		end
		if subscriptionTypeOrNil == nil then
			if pl.m_D3botNoTarget then
				pl:RemoveFlags(FL_NOTARGET)
				pl.m_D3botNoTarget = nil
			end
		else
			if subscriptionTypeOrNil == "edit" and formerSubscriptionTypeOrNil ~= "edit" then
				editModeByPl[pl] = 1
			end
			pl:AddFlags(FL_NOTARGET)
			pl.m_D3botNoTarget = true
		end

		if formerSubscriptionTypeOrNil and subscriptionTypeOrNil and formerSubscriptionTypeOrNil ~= subscriptionTypeOrNil then
			local navMesh = subscriptionTypeOrNil == "edit" and lib.GetDraftMapNavMesh() or lib.GetLiveMapNavMesh()
			lib.UploadMapNavMesh(pl, navMesh)
		end

		lib.SendNavMeshEditorState(pl)

		-- WYSIWYG hybrid view: automatically pair Recast 3D triangle mesh + live bot paths
		-- whenever an admin enters viewmesh/editmesh, and clean up on hidemesh.
		if lib.RecastNav and lib.RecastNav.SetDrawSubscription then
			if subscriptionTypeOrNil ~= nil then
				lib.RecastNav.SetDrawSubscription(pl, true, 1200, 420, "navui")
			else
				lib.RecastNav.SetDrawSubscription(pl, false, 900, 0, "navui")
			end
		end
	end

	function lib.UpdateMapNavMeshUiViewers()
		local viewers = {}
		for i = #subscribers, 1, -1 do
			local pl = subscribers[i]
			if not IsValid(pl) then
				table.remove(subscribers, i)
			elseif subscriptionTypeOrNilByPl[pl] ~= "edit" then
				table.insert(viewers, pl)
			end
		end
		if #viewers > 0 then
			lib.UploadMapNavMesh(viewers, lib.GetLiveMapNavMesh())
		end
	end

	function lib.UpdateMapNavMeshUiSubscribers()
		local editors, viewers = {}, {}
		for i = #subscribers, 1, -1 do
			local pl = subscribers[i]
			if not IsValid(pl) then
				table.remove(subscribers, i)
			elseif subscriptionTypeOrNilByPl[pl] == "edit" then
				table.insert(editors, pl)
			else
				table.insert(viewers, pl)
			end
		end
		if #editors > 0 then lib.UploadMapNavMesh(editors, lib.GetDraftMapNavMesh()) end
		if #viewers > 0 then lib.UploadMapNavMesh(viewers, lib.GetLiveMapNavMesh()) end
		lib.BroadcastNavMeshEditorState()
	end

	-- ============================================================================
	-- Debug Path Visualization
	-- ============================================================================

	local pathDebugTimerIdPrefix = "D3bot_NavMeshUI_PathDebug_"
	local function getPathDebugTimerId(pl)
		return pathDebugTimerIdPrefix .. (IsValid(pl) and pl:EntIndex() or tostring(pl))
	end

	local function sendDebugPathIds(pl, ids)
		if not IsValid(pl) then return end
		if lib.SendDebugPath then
			lib.SendDebugPath(pl, ids)
			return
		end
		local parts = {}
		for i, id in ipairs(ids) do parts[i] = tostring(id) end
		pl:SendLua(lib.GlobalK .. ".SetShownMapNavMeshPath{" .. table.concat(parts, ",") .. "}")
	end

	function lib.ShowMapNavMeshPath(pl, pathOrEntA, nilOrEntB)
		if not IsValid(pl) then return end
		if nilOrEntB == nil then
			local path = pathOrEntA or {}
			local ids = {}
			for i, node in ipairs(path) do
				ids[i] = node.Id
			end
			sendDebugPathIds(pl, ids)
			lib.BeMapNavMeshUiSubscriber(pl)
			return
		end
		local entA = pathOrEntA
		local entB = nilOrEntB
		if lib.RecastNav and lib.RecastNav.SetDebugPathPair then
			lib.RecastNav.SetDebugPathPair(pl, entA, entB)
		end
		local timerId = getPathDebugTimerId(pl)
		timer.Remove(timerId)
		timer.Create(timerId, 0.1, 0, function()
			if not IsValid(pl) or not IsValid(entA) or not IsValid(entB) then
				timer.Remove(timerId)
				return
			end
			-- If Recast handles this route completely, suppress stale D3botNav path highlight so the
			-- hybrid overlay shows the single true Recast path instead of two conflicting lines.
			if lib.NavGraph and lib.NavGraph.IsRecastReady and lib.NavGraph.IsRecastReady() and lib.NavGraph.FindPosPath then
				local rPath, rPartial = lib.NavGraph.FindPosPath(entA:GetPos(), entB:GetPos(), 24)
				if rPath and #rPath >= 2 and not rPartial then
					sendDebugPathIds(pl, {})
					lib.BeMapNavMeshUiSubscriber(pl)
					return
				end
			end
			local navMesh = subscriptionTypeOrNilByPl[pl] == "edit" and lib.GetDraftMapNavMesh() or lib.GetLiveMapNavMesh()
			local nodeA = navMesh:GetNearestNodeOrNil(entA:GetPos())
			local nodeB = navMesh:GetNearestNodeOrNil(entB:GetPos())
			local abilities = { Walk = true, Jump = 250, Height = 36, Width = 32 }
			lib.ShowMapNavMeshPath(pl, nodeA and nodeB and lib.GetBestMeshPathOrNil(nodeA, nodeB, nil, nil, abilities) or {})
		end)
	end

	function lib.HideMapNavMeshPath(pl)
		timer.Remove(getPathDebugTimerId(pl))
		if lib.RecastNav and lib.RecastNav.SetDebugPathPair then
			lib.RecastNav.SetDebugPathPair(pl, nil, nil)
		end
		if IsValid(pl) then
			sendDebugPathIds(pl, {})
		end
	end

	-- ============================================================================
	-- Live Debug Overlay (FlowField Arrows, Blacklisted Links, ZombieDeathFactor)
	-- ============================================================================

	local overlayActiveByPl = {}

	---Builds a compact Live debug overlay snapshot for editors/viewers.
	function lib.BuildNavDebugOverlayPayload(wantFlow, wantBlacklist, wantHeat, maxEntries)
		local limit = math.max(tonumber(maxEntries) or 256, 1)
		local payload = {
			flowArrows = {},
			blacklistedLinkIds = {},
			deathHeat = {},
		}

		if wantFlow and lib.FlowField and lib.FlowField.GetDebugArrows then
			payload.flowArrows = lib.FlowField.GetDebugArrows(limit)
		end

		if wantBlacklist and lib.BlacklistedLinks then
			local list = payload.blacklistedLinkIds
			for link in pairs(lib.BlacklistedLinks) do
				if type(link) == "table" and link.Id ~= nil then
					local isActive = lib.IsLinkBlacklisted and lib.IsLinkBlacklisted(link) or false
					if isActive then
						list[#list + 1] = tostring(link.Id)
						if #list >= limit then break end
					end
				end
			end
		end

		if wantHeat and lib.NodeMetadata then
			local list = payload.deathHeat
			for node, meta in pairs(lib.NodeMetadata) do
				if type(node) == "table" and tonumber(node.Id) and type(meta) == "table" then
					local zdf = tonumber(meta.ZombieDeathFactor) or 0
					if zdf > 0.1 then
						list[#list + 1] = { id = tonumber(node.Id), zdf = math.Clamp(zdf, 0, 1) }
						if #list >= limit then break end
					end
				end
			end
		end

		return payload
	end

	function lib.SendNavDebugOverlay(pl, payload)
		if not net or not net.Start or not IsValid or not IsValid(pl) then return end
		if not lib.NetMsg or not lib.NetMsg.NAVMESH_DEBUG_OVERLAY then return end
		payload = payload or { flowArrows = {}, blacklistedLinkIds = {}, deathHeat = {} }
		local arrows = payload.flowArrows or {}
		local bl = payload.blacklistedLinkIds or {}
		local heat = payload.deathHeat or {}

		net.Start(lib.NetMsg.NAVMESH_DEBUG_OVERLAY, false)
		local arrowCount = math.min(#arrows, 1024)
		net.WriteUInt(arrowCount, 16)
		for i = 1, arrowCount do
			net.WriteInt(tonumber(arrows[i].fromId) or 0, 32)
			net.WriteInt(tonumber(arrows[i].toId) or 0, 32)
		end
		local blCount = math.min(#bl, 1024)
		net.WriteUInt(blCount, 16)
		for i = 1, blCount do
			net.WriteString(tostring(bl[i] or ""))
		end
		local heatCount = math.min(#heat, 1024)
		net.WriteUInt(heatCount, 16)
		for i = 1, heatCount do
			net.WriteInt(tonumber(heat[i].id) or 0, 32)
			net.WriteUInt(math.Clamp(math.Round((tonumber(heat[i].zdf) or 0) * 255), 0, 255), 8)
		end
		net.Send(pl)
	end

	if timer and timer.Create then
		timer.Create("D3bot_NavMeshUI_LiveOverlay", 1.0, 0, function()
			if #subscribers == 0 then return end
			local payloadCache = {}
			for i = #subscribers, 1, -1 do
				local pl = subscribers[i]
				if not IsValid(pl) then
					table.remove(subscribers, i)
				elseif pl.GetInfoNum then
					local wantFlow = pl:GetInfoNum("d3bot_navmeshing_showflowfield", 0) ~= 0
					local wantBl = pl:GetInfoNum("d3bot_navmeshing_showblacklist", 0) ~= 0
					local wantHeat = pl:GetInfoNum("d3bot_navmeshing_showdeathheat", 0) ~= 0
					if wantFlow or wantBl or wantHeat then
						local mask = (wantFlow and 1 or 0) + (wantBl and 2 or 0) + (wantHeat and 4 or 0)
						local payload = payloadCache[mask]
						if not payload then
							payload = lib.BuildNavDebugOverlayPayload(wantFlow, wantBl, wantHeat, 256)
							payloadCache[mask] = payload
						end
						lib.SendNavDebugOverlay(pl, payload)
						overlayActiveByPl[pl] = true
					elseif overlayActiveByPl[pl] then
						lib.SendNavDebugOverlay(pl, nil)
						overlayActiveByPl[pl] = nil
					end
				end
			end
		end)
	end

	-- ============================================================================
	-- Hooks (Disconnect Cleanup, Roam Speed Control, KeyPress, Shortcuts)
	-- ============================================================================

	hook.Add("PlayerDisconnected", "D3bot_NavMeshUI_PlayerDisconnected", function(pl)
		timer.Remove(getPathDebugTimerId(pl))
		table.RemoveByValue(subscribers, pl)
		subscriptionTypeOrNilByPl[pl] = nil
		editModeByPl[pl] = nil
		selectedNodesOrNilByPl[pl] = nil
		lastParamByPl[pl] = nil
		nextEditActionByPl[pl] = nil
		cursorHintByPl[pl] = nil
		lastChainNodeIdByPl[pl] = nil
		ctrlHeldByPl[pl] = nil
		advancedUiByPl[pl] = nil
		overlayActiveByPl[pl] = nil
	end)

	hook.Add("SetupMove", "D3bot_NavMeshUI_RoamSpeed", function(pl, mv, cmd)
		if not pl.m_Spectate or not subscriptionTypeOrNilByPl[pl] then return end
		if mv:KeyDown(IN_WALK) then
			mv:SetMaxClientSpeed(160)
			mv:SetMaxSpeed(160)
		elseif mv:KeyDown(IN_SPEED) then
			mv:SetMaxClientSpeed(1400)
			mv:SetMaxSpeed(1400)
		end
	end)

	local function setEditMode(pl, mode)
		mode = tonumber(mode)
		if not mode or not editModes[mode] then return end
		if editModeByPl[pl] == mode then return end
		editModeByPl[pl] = mode
		lib.SendNavMeshEditorState(pl)
	end

	hook.Add("KeyPress", "D3bot_NavMeshUI_KeyPress", function(pl, key)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		if key == IN_RELOAD then
			-- In Advanced Mode (sidebar open), R cycles sidebar tabs on client; do not also cycle 1-8 tools here.
			if advancedUiByPl[pl] then return end
			if hasSelection(pl) then
				clearSelection(pl)
			else
				editModeByPl[pl] = ((editModeByPl[pl] or 1) % #editModes) + 1
				lib.SendNavMeshEditorState(pl)
			end
			return
		end

		-- Universal Shift + LMB multi-select toggle across all edit modes.
		if key == IN_ATTACK and pl.KeyDown and pl:KeyDown(IN_SPEED) and (editModeByPl[pl] or 1) ~= 6 then
			trySelectCursoredNode(pl, true)
			return
		end

		local mode = editModes[editModeByPl[pl] or 1]
		local func = mode and mode.FuncByKey[key]
		if func then
			local now = CurTime()
			local nextAllowed = nextEditActionByPl[pl] or 0
			if now < nextAllowed and now >= nextAllowed - 5 then return end
			nextEditActionByPl[pl] = now + EDIT_CLICK_COOLDOWN
			func(pl)
		end
	end)

	hook.Add("PlayerButtonDown", "D3bot_NavMeshUI_PlayerButtonDown", function(pl, key)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		if key == KEY_LCONTROL or key == KEY_RCONTROL then
			ctrlHeldByPl[pl] = true
			return
		end
		if (key == KEY_G or key == KEY_F7) and (not pl.IsTyping or not pl:IsTyping()) then
			pl:ConCommand("d3bot_meshing_menu")
			return
		end
		if ctrlHeldByPl[pl] then
			if key == KEY_Z then
				performUndo(pl)
				return
			elseif key == KEY_Y then
				performRedo(pl)
				return
			elseif key == KEY_S then
				performSave(pl)
				return
			end
		end
		if key >= KEY_0 and key <= KEY_9 and editModeByPl[pl] ~= key - 1 then
			if editModes[key - 1] then
				if hasSelection(pl) then
					clearSelection(pl)
				end
				setEditMode(pl, key - 1)
			end
		end
	end)

	hook.Add("PlayerButtonUp", "D3bot_NavMeshUI_PlayerButtonUp", function(pl, key)
		if key == KEY_LCONTROL or key == KEY_RCONTROL then
			ctrlHeldByPl[pl] = nil
		end
	end)

	-- ============================================================================
	-- Net Command Receiver (Client -> Server, Strict SuperAdmin Auth)
	-- ============================================================================

	if net and net.Receive and lib.NetMsg and lib.NetMsg.NAVMESH_EDITOR_CMD then
		net.Receive(lib.NetMsg.NAVMESH_EDITOR_CMD, function(_, pl)
			if not IsValid(pl) or not pl:IsSuperAdmin() then return end
			local op = net.ReadString()
			local arg1 = net.ReadString()
			local arg2 = net.ReadString()
			local arg3 = net.ReadString()

			if op == "cursor_hint" then
				if subscriptionTypeOrNilByPl[pl] == "edit" then
					lib.SetEditorCursorHint(pl, arg1)
				end
				return
			elseif op == "undo" then
				performUndo(pl)
			elseif op == "redo" then
				performRedo(pl)
			elseif op == "save" then
				performSave(pl)
			elseif op == "publish" then
				performPublish(pl)
			elseif op == "reload" then
				lib.LoadMapNavMesh()
				lib.UpdateMapNavMeshUiSubscribers()
				notifyPlayer(pl, "[DEbot] 已从磁盘重新加载草稿网格。")
			elseif op == "set_mode" then
				if subscriptionTypeOrNilByPl[pl] == "edit" then
					setEditMode(pl, tonumber(arg1))
				end
			elseif op == "set_camera" then
				local sub = subscriptionTypeOrNilByPl[pl]
				if sub then
					local wantSpec = (arg1 == "roam") or (arg1 == "toggle" and not pl.m_Spectate)
					lib.SetMapNavMeshUiSubscription(pl, sub, wantSpec)
				end
			elseif op == "clear_selection" then
				clearSelection(pl)
			elseif op == "select_radius" then
				if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
				local radius = math.Clamp(tonumber(arg1) or 256, 16, 4096)
				local center = getCursoredPosOrNil(pl) or pl:GetPos()
				local rSqr = radius * radius
				local draft = lib.GetDraftMapNavMesh()
				local sel = {}
				for _, node in pairs(draft.NodeById) do
					if node.Pos and node.Pos:DistToSqr(center) <= rSqr then
						sel[#sel + 1] = node
					end
				end
				selectedNodesOrNilByPl[pl] = #sel > 0 and sel or nil
				lib.SendNavMeshEditorState(pl)
				notifyPlayer(pl, string.format("[DEbot] 已框选半径 %d 内 %d 个节点。", radius, #sel))
			elseif op == "set_param" then
				local draft = lib.GetDraftMapNavMesh()
				local itemId = lib.DeserializeNavMeshItemId(arg1)
				local item = draft.ItemById and draft.ItemById[itemId]
				if not item or arg2 == "" then return end
				lib.TryCatch(function()
					lib.PushNavMeshUndoSnapshot("设置参数 " .. arg2)
					item:SetParam(arg2, arg3)
					lib.SetLastMapNavMeshParam(pl, arg2, arg3)
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end, function(err)
					notifyPlayer(pl, "[DEbot] 参数设置失败：" .. tostring(err))
				end)
			elseif op == "batch_set_param" then
				local sel = getSelectedNodes(pl)
				if #sel == 0 or arg1 == "" then return end
				local draft = lib.GetDraftMapNavMesh()
				lib.TryCatch(function()
					lib.PushNavMeshUndoSnapshot("批量设置参数 " .. arg1)
					lib.BatchSetNodeParam(sel, arg1, arg2)
					lib.SetLastMapNavMeshParam(pl, arg1, arg2)
					draft:InvalidateCache()
					syncFullDraftToEditors()
				end, function(err)
					notifyPlayer(pl, "[DEbot] 批量参数设置失败：" .. tostring(err))
				end)
			elseif op == "set_map_param" then
				if arg1 == "" then return end
				local draft = lib.GetDraftMapNavMesh()
				lib.TryCatch(function()
					lib.PushNavMeshUndoSnapshot("设置地图参数 " .. arg1)
					draft:SetParam(arg1, arg2)
					lib.SaveMapNavMeshParams()
					if lib.SyncMapParamToLive then lib.SyncMapParamToLive(arg1, arg2) end
					lib.BroadcastNavMeshEditorState()
				end, function(err)
					notifyPlayer(pl, "[DEbot] 地图参数设置失败：" .. tostring(err))
				end)
			elseif op == "batch_delete" then
				local sel = getSelectedNodes(pl)
				if #sel == 0 then return end
				local draft = lib.GetDraftMapNavMesh()
				lib.PushNavMeshUndoSnapshot("批量删除节点")
				local count = lib.BatchDeleteNodes(sel)
				clearSelection(pl)
				draft:InvalidateCache()
				syncFullDraftToEditors()
				notifyPlayer(pl, string.format("[DEbot] 已批量删除 %d 个节点。", count))
			elseif op == "flip_direction" then
				local draft = lib.GetDraftMapNavMesh()
				local itemId = arg1 ~= "" and lib.DeserializeNavMeshItemId(arg1) or nil
				local item = (itemId and draft.ItemById[itemId]) or lib.GetEditorCursoredItemOrNil(pl)
				if item and item.Type == "link" then
					lib.PushNavMeshUndoSnapshot("切换单向边")
					lib.CycleLinkDirection(item)
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end
			elseif op == "validate" then
				performValidate(pl)
			elseif op == "goto_item" then
				teleportPlayerToItem(pl, arg1)
			elseif op == "autofix" then
				performAutoFix(pl, arg1)
			elseif op == "set_ui_mode" then
				advancedUiByPl[pl] = (arg1 == "advanced")
			end
		end)
	end

	-- ============================================================================
	-- Standalone Console Commands (No ULX Required, SuperAdmin Guarded)
	-- ============================================================================

	local function addEditorCommand(name, needsPlayer, handler)
		if not concommand or not concommand.Add then return end
		concommand.Add(name, function(pl, cmd, args)
			if not lib.CanEditNavMesh(pl) then
				notifyPlayer(pl, "[DEbot] 需要超级管理员（SuperAdmin）权限。")
				return
			end
			if needsPlayer and (not IsValid or not IsValid(pl)) then
				print("[DEbot] " .. name .. " can only be executed by an in-game player.")
				return
			end
			handler(pl, args or {})
		end)
	end

	addEditorCommand("d3bot_navmesh_editmode", true, function(pl, args)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		local mode = tonumber(args[1])
		if not mode or not editModes[mode] then return end
		if hasSelection(pl) then clearSelection(pl) end
		setEditMode(pl, mode)
	end)

	addEditorCommand("d3bot_nav_editmode", true, function(pl, args)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		local mode = tonumber(args[1])
		if not mode or not editModes[mode] then return end
		if hasSelection(pl) then clearSelection(pl) end
		setEditMode(pl, mode)
	end)

	addEditorCommand("d3bot_nav_edit", true, function(pl, args)
		local arg = string.lower(tostring(args[1] or ""))
		local cur = subscriptionTypeOrNilByPl[pl]
		if arg == "off" or arg == "0" or arg == "hide" or (arg == "" and cur ~= nil) then
			lib.SetMapNavMeshUiSubscription(pl, nil)
			notifyPlayer(pl, cur == "view"
				and "[DEbot] 已退出路径预览模式。"
				or "[DEbot] 已退出路径编辑器（已还原位置与武器）。")
			return
		end
		if arg == "view" then
			lib.SetMapNavMeshUiSubscription(pl, "view", false)
			notifyPlayer(pl, "[DEbot] 已进入路径预览模式（Live 网格）。")
			return
		end
		local wantRoam = (arg ~= "entity" and arg ~= "foot")
		lib.SetMapNavMeshUiSubscription(pl, "edit", wantRoam)
		notifyPlayer(pl, wantRoam
			and "[DEbot] 已进入路径编辑器（假死飞行漫游视角，不触发ZS死亡/回合结束；d3bot_nav_camera 可切换原地实体）。"
			or "[DEbot] 已进入路径编辑器（原地实体模式；已开启 FL_NOTARGET）。")
	end)

	addEditorCommand("d3bot_nav_camera", true, function(pl, args)
		local cur = subscriptionTypeOrNilByPl[pl]
		if not cur then
			notifyPlayer(pl, "[DEbot] 请先执行 d3bot_nav_edit 进入编辑或预览模式。")
			return
		end
		local arg = string.lower(tostring(args[1] or "toggle"))
		local wantRoam
		if arg == "roam" or arg == "spec" then
			wantRoam = true
		elseif arg == "entity" or arg == "foot" then
			wantRoam = false
		else
			wantRoam = not pl.m_Spectate
		end
		lib.SetMapNavMeshUiSubscription(pl, cur, wantRoam)
		notifyPlayer(pl, wantRoam and "[DEbot] 已切换为假死飞行漫游视角（无敌隐身，不触发ZS死亡）。" or "[DEbot] 已切换为原地实体编辑视角。")
	end)

	addEditorCommand("d3bot_nav_save", false, function(pl)
		performSave(pl)
	end)

	addEditorCommand("d3bot_nav_publish", false, function(pl)
		performPublish(pl)
	end)

	addEditorCommand("d3bot_nav_reload", false, function(pl)
		lib.LoadMapNavMesh()
		lib.UpdateMapNavMeshUiSubscribers()
		notifyPlayer(pl, "[DEbot] 已从磁盘重新加载草稿网格（未改动运行中的 Live 网格）。")
	end)

	addEditorCommand("d3bot_nav_undo", false, function(pl)
		performUndo(pl)
	end)

	addEditorCommand("d3bot_nav_redo", false, function(pl)
		performRedo(pl)
	end)

	addEditorCommand("d3bot_nav_setparam", false, function(pl, args)
		local idStr, key, val = args[1], args[2], args[3] or ""
		if not idStr or not key or key == "" then
			notifyPlayer(pl, "[DEbot] 用法：d3bot_nav_setparam <节点/连线ID> <参数名> [参数值]")
			return
		end
		local draft = lib.GetDraftMapNavMesh()
		local item = draft.ItemById and draft.ItemById[lib.DeserializeNavMeshItemId(idStr)]
		if not item then
			notifyPlayer(pl, "[DEbot] 未找到元素 ID：" .. tostring(idStr))
			return
		end
		lib.TryCatch(function()
			lib.PushNavMeshUndoSnapshot("设置参数 " .. key)
			item:SetParam(key, val)
			if IsValid and IsValid(pl) then lib.SetLastMapNavMeshParam(pl, key, val) end
			draft:InvalidateCache()
			notifyDraftItemChanged("set_item", item)
		end, function(err)
			notifyPlayer(pl, "[DEbot] 参数设置失败：" .. tostring(err))
		end)
	end)

	addEditorCommand("d3bot_nav_setmapparam", false, function(pl, args)
		local key, val = args[1], args[2] or ""
		if not key or key == "" then
			notifyPlayer(pl, "[DEbot] 用法：d3bot_nav_setmapparam <地图参数名> [参数值]")
			return
		end
		local draft = lib.GetDraftMapNavMesh()
		lib.TryCatch(function()
			lib.PushNavMeshUndoSnapshot("设置地图参数 " .. key)
			draft:SetParam(key, val)
			lib.SaveMapNavMeshParams()
			if lib.SyncMapParamToLive then lib.SyncMapParamToLive(key, val) end
			lib.BroadcastNavMeshEditorState()
			notifyPlayer(pl, "[DEbot] 地图参数已更新：" .. key .. " = " .. tostring(val))
		end, function(err)
			notifyPlayer(pl, "[DEbot] 地图参数设置失败：" .. tostring(err))
		end)
	end)

	addEditorCommand("d3bot_nav_select_clear", true, function(pl)
		clearSelection(pl)
	end)

	addEditorCommand("d3bot_nav_select_radius", true, function(pl, args)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then
			notifyPlayer(pl, "[DEbot] 请先进入路径编辑模式。")
			return
		end
		local radius = math.Clamp(tonumber(args[1]) or 256, 16, 4096)
		local center = getCursoredPosOrNil(pl) or pl:GetPos()
		local rSqr = radius * radius
		local draft = lib.GetDraftMapNavMesh()
		local sel = {}
		for _, node in pairs(draft.NodeById) do
			if node.Pos and node.Pos:DistToSqr(center) <= rSqr then
				sel[#sel + 1] = node
			end
		end
		selectedNodesOrNilByPl[pl] = #sel > 0 and sel or nil
		lib.SendNavMeshEditorState(pl)
		notifyPlayer(pl, string.format("[DEbot] 已框选半径 %d 内 %d 个节点。", radius, #sel))
	end)

	addEditorCommand("d3bot_nav_validate", false, function(pl)
		performValidate(pl)
	end)

	addEditorCommand("d3bot_nav_goto", true, function(pl, args)
		if not args[1] or args[1] == "" then
			notifyPlayer(pl, "[DEbot] 用法：d3bot_nav_goto <节点或连线ID>")
			return
		end
		teleportPlayerToItem(pl, args[1])
	end)

	addEditorCommand("d3bot_nav_autofix", false, function(pl, args)
		performAutoFix(pl, args[1] or "all_safe")
	end)
end
