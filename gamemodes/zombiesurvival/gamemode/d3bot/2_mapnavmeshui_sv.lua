return function(lib)
	local from = lib.From

	local function getCursoredPosOrNil(pl)
		local trR = pl:GetEyeTrace()
		if not trR.Hit then return end
		return trR.HitPos
	end
	local function getCursoredNodeOrNil(pl)
		local item = lib.GetDraftMapNavMesh():GetCursoredItemOrNil(pl)
		if not item or item.Type ~= "node" then return end
		return item
	end

	local selectedNodesOrNilByPl = {}
	local function hasSelection(pl)
		local sel = selectedNodesOrNilByPl[pl]
		return sel ~= nil and #sel > 0
	end
	local function getSelectedNodes(pl) return selectedNodesOrNilByPl[pl] or {} end
	local function clearSelection(pl)
		selectedNodesOrNilByPl[pl] = nil
		if IsValid(pl) then
			pl:SendLua(lib.GlobalK .. ".ClearMapNavMeshViewHighlights()")
		end
	end
	local function trySelectCursoredNode(pl)
		local cursoredNodeOrNil = getCursoredNodeOrNil(pl)
		if not cursoredNodeOrNil then return end
		local sel = selectedNodesOrNilByPl[pl]
		if not sel then
			sel = {}
			selectedNodesOrNilByPl[pl] = sel
		end
		for _, existing in ipairs(sel) do
			if existing == cursoredNodeOrNil then return end
		end
		table.insert(sel, cursoredNodeOrNil)
		pl:SendLua(lib.GlobalK .. ".HighlightInMapNavMeshView(" .. cursoredNodeOrNil.Id .. ")")
	end

	-- Per-editor last parameter storage (with legacy fallback on lib.lastParamKey / lib.lastParamValue).
	local lastParamByPl = {}
	function lib.SetLastMapNavMeshParam(pl, key, val)
		if IsValid(pl) then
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

	local function round(num) return math.Round(num * 10) / 10 end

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

	local editModeByPl = {}
	local subscribers = {}
	local subscriptionTypeOrNilByPl = {}
	local nextEditActionByPl = {}
	local EDIT_CLICK_COOLDOWN = 0.05

	local function getActiveEditors()
		local editors = {}
		for _, pl in ipairs(subscribers) do
			if IsValid(pl) and subscriptionTypeOrNilByPl[pl] == "edit" then
				table.insert(editors, pl)
			end
		end
		return editors
	end

	-- Broadcasts a single-item delta to active editors if supported, otherwise falls back to full draft upload.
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
				return
			elseif op == "del_item" then
				local id = istable(itemOrId) and itemOrId.Id or itemOrId
				lib.BroadcastNavMeshDelta(editors, "del_item", {
					id = id,
					Id = id,
				})
				return
			end
		end
		lib.UploadMapNavMesh(editors, lib.GetDraftMapNavMesh())
	end

	local editModes = {
		{	Name = "Create Node",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local cursoredPos = getCursoredPosOrNil(pl)
					if not cursoredPos then return end
					local draft = lib.GetDraftMapNavMesh()
					local node = draft:NewNode()
					setPos(node, cursoredPos)
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", node)
				end } },
		{	Name = "Link Nodes",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then
						clearSelection(pl)
						trySelectCursoredNode(pl)
					else
						local node = getCursoredNodeOrNil(pl)
						if not node then return end
						local draft = lib.GetDraftMapNavMesh()
						local link = draft:ForceGetLink(selectedNode, node)
						clearSelection(pl)
						draft:InvalidateCache()
						if link then
							notifyDraftItemChanged("set_item", link)
						else
							lib.UpdateMapNavMeshUiSubscribers()
						end
					end
				end } },
		{	Name = "Merge/Split/Extend Nodes",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then
						clearSelection(pl)
						trySelectCursoredNode(pl)
					else
						local node = getCursoredNodeOrNil(pl)
						if not node then return end
						selectedNode:MergeWithNode(node)
						clearSelection(pl)
						lib.GetDraftMapNavMesh():InvalidateCache()
						lib.UpdateMapNavMeshUiSubscribers()
					end
				end,
				[IN_ATTACK2] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then return end
					local cursoredPos = getCursoredPosOrNil(pl)
					if not cursoredPos then return end
					local cursoredAxisName = getCursoredAxisName(pl, true)
					if not selectedNode:Split(cursoredPos, cursoredAxisName) then
						selectedNode:Extend(cursoredPos, cursoredAxisName)
					end
					clearSelection(pl)
					lib.GetDraftMapNavMesh():InvalidateCache()
					lib.UpdateMapNavMeshUiSubscribers()
				end } },
		{	Name = "Reposition Node",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then
						clearSelection(pl)
						trySelectCursoredNode(pl)
					else
						local cursoredPos = getCursoredPosOrNil(pl)
						if not cursoredPos then return end
						setPos(selectedNode, cursoredPos)
						lib.GetDraftMapNavMesh():InvalidateCache()
						notifyDraftItemChanged("set_item", selectedNode)
					end
				end,
				[IN_ATTACK2] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then return end
					local cursoredPos = getCursoredPosOrNil(pl)
					if not cursoredPos then return end
					local cursoredAxisName = getCursoredAxisName(pl)
					selectedNode:SetParam(cursoredAxisName, round(cursoredPos[cursoredAxisName:lower()]))
					lib.GetDraftMapNavMesh():InvalidateCache()
					notifyDraftItemChanged("set_item", selectedNode)
				end } },
		{	Name = "Resize Node Area",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					clearSelection(pl)
					trySelectCursoredNode(pl)
				end,
				[IN_ATTACK2] = function(pl)
					local selectedNode = getSelectedNodes(pl)[1]
					if not selectedNode then return end
					local cursoredPos = getCursoredPosOrNil(pl)
					if not cursoredPos then return end
					local cursoredAxisName = getCursoredAxisName(pl, true)
					local cursoredPosKey = cursoredAxisName:lower()
					local cursoredDimension = round(cursoredPos[cursoredPosKey])
					selectedNode:SetParam("Area" .. cursoredAxisName .. (cursoredDimension < selectedNode.Pos[cursoredPosKey] and "Min" or "Max"), cursoredDimension)
					lib.GetDraftMapNavMesh():InvalidateCache()
					notifyDraftItemChanged("set_item", selectedNode)
				end } },
		{	Name = "Copy Nodes",
			FuncByKey = {
				[IN_ATTACK] = trySelectCursoredNode,
				[IN_ATTACK2] = function(pl)
					local cursoredPos = getCursoredPosOrNil(pl)
					if not cursoredPos then return end
					local selectedNodes = getSelectedNodes(pl)
					if #selectedNodes == 0 then return end
					local cursoredAxisName = getCursoredAxisName(pl)
					local axisOffset
					local newNodeBySelectedNode = {}
					local draft = lib.GetDraftMapNavMesh()
					local offsetParamNamesSet = from{ cursoredAxisName, "Area" .. cursoredAxisName .. "Min", "Area" .. cursoredAxisName .. "Max" }:VsSet().R
					for idx, selectedNode in ipairs(selectedNodes) do
						if not axisOffset then axisOffset = round(cursoredPos[cursoredAxisName] - selectedNode.Pos[cursoredAxisName]) end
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
					lib.UpdateMapNavMeshUiSubscribers()
				end } },
		{	Name = "Set/Unset Last Parameter",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local item = draft:GetCursoredItemOrNil(pl)
					local lastKey, lastVal = lib.GetLastMapNavMeshParam(pl)
					if not item or not lastKey or lastKey == "" or lastVal == nil then return end
					item:SetParam(lastKey, lastVal)
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end,
				[IN_ATTACK2] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local item = draft:GetCursoredItemOrNil(pl)
					local lastKey = lib.GetLastMapNavMeshParam(pl)
					if not item or not lastKey or lastKey == "" then return end
					item:SetParam(lastKey, "")
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end } },
		{	Name = "Delete Item or Area",
			FuncByKey = {
				[IN_ATTACK] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local item = draft:GetCursoredItemOrNil(pl)
					if not item then return end
					local removedId = item.Id
					local isNode = item.Type == "node"
					item:Remove()
					draft:InvalidateCache()
					if isNode then
						-- Removing a node also removes incident links; sync full draft or delta.
						lib.UpdateMapNavMeshUiSubscribers()
					else
						notifyDraftItemChanged("del_item", removedId)
					end
				end,
				[IN_ATTACK2] = function(pl)
					local draft = lib.GetDraftMapNavMesh()
					local item = draft:GetCursoredItemOrNil(pl)
					if not item then return end
					for idx, name in ipairs{ "AreaXMin", "AreaXMax", "AreaYMin", "AreaYMax" } do item:SetParam(name, "") end
					draft:InvalidateCache()
					notifyDraftItemChanged("set_item", item)
				end } } }

	function lib.IsMapNavMeshEditor(pl) return subscriptionTypeOrNilByPl[pl] == "edit" end
	function lib.BeMapNavMeshUiSubscriber(pl) if not subscriptionTypeOrNilByPl[pl] then lib.SetMapNavMeshUiSubscription(pl, "view") end end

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

			pl.m_Weapons = {}
			for i, weap in ipairs(pl:GetWeapons()) do
				if IsValid(weap) then
					table.insert(pl.m_Weapons, weap:GetClass())
				end
			end
			pl:StripWeapons()

			if wantSpectator then
				pl.m_LastPos = pl:GetPos()
				pl.m_LastEyeAngles = pl:EyeAngles()
				pl.m_Spectate = true
				pl:KillSilent()
				pl:Spectate(OBS_MODE_ROAMING)
			end

			pl:SendLua(lib.GlobalK .. ".SetIsMapNavMeshViewEnabled(true)")
		elseif subscriptionTypeOrNil == nil then
			table.RemoveByValue(subscribers, pl)

			if pl.m_Spectate then
				pl:UnSpectate()
				pl:Spawn()
				if pl.m_LastPos then pl:SetPos(pl.m_LastPos) end
				if pl.m_LastEyeAngles then pl:SetEyeAngles(pl.m_LastEyeAngles) end
				pl.m_LastPos = nil
				pl.m_LastEyeAngles = nil
				pl.m_Spectate = nil
			end

			if pl.m_Weapons then
				for i, weap in pairs(pl.m_Weapons) do
					pl:Give(weap, true)
				end
				pl.m_Weapons = nil
			end

			pl:SendLua(lib.GlobalK .. ".SetIsMapNavMeshViewEnabled(false)")
		else
			-- Transition between view <-> edit or spectator <-> non-spectator while remaining subscribed.
			if wantSpectator and not wasSpectator then
				pl.m_LastPos = pl:GetPos()
				pl.m_LastEyeAngles = pl:EyeAngles()
				pl.m_Spectate = true
				pl:KillSilent()
				pl:Spectate(OBS_MODE_ROAMING)
			elseif not wantSpectator and wasSpectator then
				pl:UnSpectate()
				pl:Spawn()
				pl:StripWeapons()
				if pl.m_LastPos then pl:SetPos(pl.m_LastPos) end
				if pl.m_LastEyeAngles then pl:SetEyeAngles(pl.m_LastEyeAngles) end
				pl.m_LastPos = nil
				pl.m_LastEyeAngles = nil
				pl.m_Spectate = nil
			end
		end

		if formerSubscriptionTypeOrNil == "edit" and subscriptionTypeOrNil ~= "edit" then
			clearSelection(pl)
			if pl.m_D3botNoTarget then
				pl:RemoveFlags(FL_NOTARGET)
				pl.m_D3botNoTarget = nil
			end
		end
		if subscriptionTypeOrNil == "edit" and formerSubscriptionTypeOrNil ~= "edit" then
			editModeByPl[pl] = 1
			pl:AddFlags(FL_NOTARGET)
			pl.m_D3botNoTarget = true
			pl:SendLua(lib.GlobalK .. ".MapNavMeshEditMode = 1")
		end
		-- view and edit show different meshes. Re-upload when switching between them.
		if formerSubscriptionTypeOrNil and subscriptionTypeOrNil and formerSubscriptionTypeOrNil ~= subscriptionTypeOrNil then
			local navMesh = subscriptionTypeOrNil == "edit" and lib.GetDraftMapNavMesh() or lib.GetLiveMapNavMesh()
			lib.UploadMapNavMesh(pl, navMesh)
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
	end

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
		-- Fallback when SendDebugPath is not yet available.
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
		local timerId = getPathDebugTimerId(pl)
		timer.Remove(timerId)
		timer.Create(timerId, 0.1, 0, function()
			if not IsValid(pl) or not IsValid(entA) or not IsValid(entB) then
				timer.Remove(timerId)
				return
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
		if IsValid(pl) then
			sendDebugPathIds(pl, {})
		end
	end

	hook.Add("PlayerDisconnected", "D3bot_NavMeshUI_PlayerDisconnected", function(pl)
		timer.Remove(getPathDebugTimerId(pl))
		table.RemoveByValue(subscribers, pl)
		subscriptionTypeOrNilByPl[pl] = nil
		editModeByPl[pl] = nil
		selectedNodesOrNilByPl[pl] = nil
		lastParamByPl[pl] = nil
		nextEditActionByPl[pl] = nil
	end)

	concommand.Add("d3bot_navmesh_editmode", function(pl, cmd, args)
		if not IsValid(pl) or subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		local mode = tonumber(args and args[1])
		if not mode or not editModes[mode] or editModeByPl[pl] == mode then return end
		if hasSelection(pl) then
			clearSelection(pl)
		end
		editModeByPl[pl] = mode
		pl:SendLua(lib.GlobalK .. ".MapNavMeshEditMode = " .. mode)
	end)

	hook.Add("KeyPress", "D3bot_NavMeshUI_KeyPress", function(pl, key)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		if key == IN_RELOAD then
			if hasSelection(pl) then
				clearSelection(pl)
			else
				editModeByPl[pl] = ((editModeByPl[pl] or 1) % #editModes) + 1
				pl:SendLua(lib.GlobalK .. ".MapNavMeshEditMode = " .. editModeByPl[pl])
			end
		else
			local mode = editModes[editModeByPl[pl] or 1]
			local func = mode and mode.FuncByKey[key]
			if func then
				local now = CurTime()
				local nextAllowed = nextEditActionByPl[pl] or 0
				if now < nextAllowed and now >= nextAllowed - 5 then return end
				nextEditActionByPl[pl] = now + EDIT_CLICK_COOLDOWN
				func(pl)
			end
		end
	end)

	hook.Add("PlayerButtonDown", "D3bot_NavMeshUI_PlayerButtonDown", function(pl, key)
		if subscriptionTypeOrNilByPl[pl] ~= "edit" then return end
		if key >= KEY_0 and key <= KEY_9 and editModeByPl[pl] ~= key - 1 then
			if editModes[key - 1] then
				if hasSelection(pl) then
					clearSelection(pl)
				end
				editModeByPl[pl] = key - 1
				pl:SendLua(lib.GlobalK .. ".MapNavMeshEditMode = " .. (key - 1))
			end
		end
	end)
end
