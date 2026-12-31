-- 统一缩放：以 1080p 为基准，随分辨率等比变化。
local function UI(n)
	local scale = BetterScreenScale and BetterScreenScale() or (ScrH() / 1080)
	return n * scale
end


return function(lib)
	local from = lib.From

	local isEnabled = false
	local hooksId = "D3bot_NavMeshUI"
	
	local cursoredItemOrNil
	local nextCursorCheck = 0
	local lastSentCursorHintId = ""
	local nextCursorHintRefresh = 0
	local hudTextCacheMesh, hudTextCache, hudTextCursoredCache
	local hudTextCacheNextRefresh = 0

	function lib.GetClientCursoredItemOrNil() return cursoredItemOrNil end
	
	local isPathPieceById = {}
	function lib.SetShownMapNavMeshPath(ids)
		isPathPieceById = {}
		local previousId
		for k, id in ipairs(ids) do
			isPathPieceById[id] = true
			if previousId then
				isPathPieceById[previousId .. lib.NavMeshLinkNodesSeparator .. id] = true
				isPathPieceById[id .. lib.NavMeshLinkNodesSeparator .. previousId] = true
			end
			previousId = id
		end
	end
	
	local isHighlightedById = {}
	local selectedNodeIDs = {} -- Contains the same information as `isHighlightedById`, but is sorted by selection order.
	function lib.HighlightInMapNavMeshView(id) isHighlightedById[id] = true table.insert(selectedNodeIDs, id) end
	function lib.ClearMapNavMeshViewHighlights() isHighlightedById, selectedNodeIDs = {}, {} end
	function lib.SetMapNavMeshViewHighlights(ids)
		isHighlightedById = {}
		selectedNodeIDs = {}
		if not ids then return end
		for i = 1, #ids do
			local id = ids[i]
			if id and not isHighlightedById[id] then
				isHighlightedById[id] = true
				selectedNodeIDs[#selectedNodeIDs + 1] = id
			end
		end
	end

	local isHiddenParamByParamName = from((" "):Explode("X Y Z AreaXMin AreaYMin AreaXMax AreaYMax")):VsSet().R

	local nodeVisualProperties = {}
	local nodeVisualPropertiesQueue = {}

	local blockedNodeById = {}
	local blockedNodeUpdateQueue = {}

	function lib.InvalidateMapNavMeshViewBlockedCache()
		blockedNodeById = {}
		blockedNodeUpdateQueue = {}
		hudTextCache = {}
		hudTextCursoredCache = {}
	end

	-- Reuses cached nodeVisualProperties instead of firing uncached ShouldDraw traces every frame.
	local function getClientCursoredItemOrNil(mesh, pl)
		if not IsValid(pl) or not mesh or not mesh.ItemById then return nil end
		local smartDraw = D3bot.Convar_Navmeshing_SmartDraw:GetBool()
		local maxDrawingDistanceSqr = math.max(D3bot.Convar_Navmeshing_DrawDistance:GetInt(), 0) ^ 2
		local relAngMax = 5
		local bestScore = math.huge
		local bestItem
		local eyePos, eyeAngs = pl:EyePos(), pl:EyeAngles()
		for id, item in pairs(mesh.ItemById) do
			local focusPos = item:GetFocusPos()
			local distSqr = focusPos:DistToSqr(eyePos)
			local inViewRange = (maxDrawingDistanceSqr <= 0) or (distSqr <= maxDrawingDistanceSqr)
			if inViewRange then
				local angs = (focusPos - eyePos):Angle()
				local relP = math.AngleDifference(eyeAngs.p, angs.p)
				local relY = math.AngleDifference(eyeAngs.y, angs.y)
				local relAng = math.sqrt(relP * relP + relY * relY)
				if relAng < relAngMax then
					local score = relAng + math.sqrt(distSqr) / 4000
					if score < bestScore then
						local visible = true
						if smartDraw then
							if item.Type == "link" and item.Nodes then
								local idA, idB = item.Nodes[1].Id, item.Nodes[2].Id
								local vpA, vpB = nodeVisualProperties[idA], nodeVisualProperties[idB]
								if vpA ~= nil and vpB ~= nil then
									visible = not vpA.ShouldHide and not vpB.ShouldHide
								else
									visible = item:ShouldDraw(eyePos)
								end
							else
								local vp = nodeVisualProperties[id]
								if vp ~= nil then
									visible = not vp.ShouldHide
								else
									visible = item:ShouldDraw(eyePos)
								end
							end
						end
						if visible then
							bestItem = item
							bestScore = score
						end
					end
				end
			end
		end
		return bestItem
	end

	local function getPathfindingWave()
		return (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0
	end

	local function updateBlockedNodeCache(batchSize)
		if not lib.MapNavMesh or not lib.MapNavMesh.NodeById then return end
		if #blockedNodeUpdateQueue == 0 then
			for id in pairs(lib.MapNavMesh.NodeById) do
				table.insert(blockedNodeUpdateQueue, id)
			end
		end
		local wave = getPathfindingWave()
		for i = 1, batchSize do
			local id = table.remove(blockedNodeUpdateQueue)
			if not id then break end
			local node = lib.MapNavMesh.NodeById[id]
			blockedNodeById[id] = node and D3bot.IsNavMeshNodeBlocked(node.Params, node.Pos, wave) or false
		end
	end

	local function isItemPathBlocked(item)
		if item.Type == "node" then
			return blockedNodeById[item.Id] == true
		end
		if item.Type == "link" then
			local nodeA, nodeB = unpack(item.Nodes)
			return blockedNodeById[nodeA.Id] or blockedNodeById[nodeB.Id]
		end
	end

	local SEMANTIC_COLORS = {
		Selected = Color(70, 240, 110),
		Cursored = Color(255, 165, 35),
		Path = Color(255, 245, 70),
		Blacklisted = Color(255, 45, 165),
		Blocked = Color(110, 130, 170),
		Condition = Color(145, 155, 175),
		Ladder = Color(40, 225, 245),
		Jump = Color(185, 95, 255),
		Duck = Color(75, 150, 255),
		Hazard = Color(240, 80, 165),
		Cost = Color(215, 175, 55),
		Default = Color(235, 65, 65),
		FlowField = Color(50, 255, 190),
		Anchor = Color(40, 225, 245),
	}

	---Classifies a navmesh node or link into semantic color, badge tag, and beam width.
	---Pure & unit-testable. Priority: selected > cursored > inPath > blacklisted > blocked > param semantics.
	function lib.GetNavItemSemanticStyle(item, flags)
		flags = flags or {}
		if flags.selected then
			return { color = SEMANTIC_COLORS.Selected, tag = "已选中", width = 2.0 }
		end
		if flags.cursored then
			return { color = SEMANTIC_COLORS.Cursored, tag = "准星", width = 2.2 }
		end
		if flags.inPath then
			return { color = SEMANTIC_COLORS.Path, tag = "路径", width = 2.0 }
		end
		if flags.blacklisted then
			return { color = SEMANTIC_COLORS.Blacklisted, tag = "黑名单", width = 3.0 }
		end
		if flags.blocked then
			return { color = SEMANTIC_COLORS.Blocked, tag = "已阻断", width = 1.4 }
		end

		local p = (item and item.Params) or {}
		if p.Condition == "Blocked" or p.Condition == "Unblocked" or p.BlockBeforeWave ~= nil or p.BlockAfterWave ~= nil or p.BlockEntity ~= nil then
			return { color = SEMANTIC_COLORS.Condition, tag = "条件封锁", width = 1.4 }
		end
		if p.Path == "Ladder" or p.Ladder ~= nil then
			return { color = SEMANTIC_COLORS.Ladder, tag = "梯子", width = 1.8 }
		end
		if p.Jumping == "Needed" or p.Jump == "Always" or p.JumpTo == "Always"
			or p.Pouncing == "Needed" or p.CrabPouncing == "Needed" or p.Climbing == "Needed" then
			return { color = SEMANTIC_COLORS.Jump, tag = "跳跃/攀爬", width = 1.6 }
		end
		local maxH = tonumber(p.MaxHeight)
		if p.Duck == "Always" or p.DuckTo == "Always" or (item and item.Type == "node" and maxH and maxH <= 48) then
			return { color = SEMANTIC_COLORS.Duck, tag = "蹲伏", width = 1.6 }
		end
		if p.Wall == "Suicide" or p.Wall == "Retarget" or p.DMGPerSecond ~= nil then
			return { color = SEMANTIC_COLORS.Hazard, tag = "危险/贴墙", width = 1.6 }
		end
		local costNum = tonumber(p.Cost)
		if costNum and costNum > 0 then
			return { color = SEMANTIC_COLORS.Cost, tag = "高代价", width = 1.5 }
		end
		return { color = SEMANTIC_COLORS.Default, tag = "", width = 1.1 }
	end

	local function isLinkLiveBlacklisted(item)
		if not item or item.Type ~= "link" then return false end
		local showBl = D3bot.Convar_Navmeshing_ShowBlacklist and D3bot.Convar_Navmeshing_ShowBlacklist:GetBool()
		if not showBl then return false end
		local ov = lib.NavDebugOverlay
		return ov and ov.blacklistedLinkIdSet and ov.blacklistedLinkIdSet[tostring(item.Id)] == true or false
	end

	local function getItemStyle(item)
		return lib.GetNavItemSemanticStyle(item, {
			selected = isHighlightedById[item.Id] == true,
			cursored = item == cursoredItemOrNil,
			inPath = isPathPieceById[item.Id] == true,
			blacklisted = isLinkLiveBlacklisted(item),
			blocked = isItemPathBlocked(item) == true,
		})
	end

	local function getItemColor(item)
		return getItemStyle(item).color
	end
	local function getItemAreaColor(item)
		local c = getItemColor(item)
		return Color(c.r, c.g, c.b, 42)
	end
	local function getOutlineColor(item)
		if isHighlightedById[item.Id] then return SEMANTIC_COLORS.Selected end
		if item == cursoredItemOrNil then return SEMANTIC_COLORS.Cursored end
		if isItemPathBlocked(item) then return SEMANTIC_COLORS.Blocked end
		return lib.Color.Black
	end

	local function drawArrowHead3D(tipPos, dir, wingLen, beamWidth, color)
		local up = Vector(0, 0, 1)
		local right = dir:Cross(up)
		if right:LengthSqr() < 0.001 then
			right = dir:Cross(Vector(1, 0, 0))
		end
		right:Normalize()
		local back = tipPos - dir * wingLen
		local wingL = back + right * (wingLen * 0.55)
		local wingR = back - right * (wingLen * 0.55)
		render.DrawBeam(tipPos, wingL, beamWidth, 0, 1, color)
		render.DrawBeam(tipPos, wingR, beamWidth, 0, 1, color)
	end
	
	local function isNodeIdHighlightedOrSelected(id) return isHighlightedById[id] or (cursoredItemOrNil and cursoredItemOrNil.Id == id) end
	local function isNodeIdVisible(id) return isNodeIdHighlightedOrSelected(id) or nodeVisualProperties[id] and not nodeVisualProperties[id].ShouldHide end
	
	---Returns the position that the local player is looking at.
	---@param pl GPlayer
	---@return GVector|nil
	local function getCursoredPosOrNil(pl)
		local trR = pl:GetEyeTrace()
		if not trR.Hit then return nil end
		return trR.HitPos
	end

	local function getCursoredDirection(ang) return math.Round(math.abs(math.abs(ang) - 90) / 90) end
	local function getCursoredAxisName(pl, excludeZOrNil)
		local angs = pl:EyeAngles()
		if not excludeZOrNil and getCursoredDirection(angs.p) == 0 then return "Z" end
		return getCursoredDirection(angs.y) == 1 and "X" or "Y"
	end

	local function round(num) return math.Round(num * 10) / 10 end

	-- Client side list of edit modes (synced with server 1..8).
	local editModes = {
		{ Name = "创建节点 / 右键连画" },
		{ Name = "连接节点 / 右键单向" },
		{ Name = "合并 / 拆分 / 延伸" },
		{ Name = "移动节点 (多选)" },
		{ Name = "调整节点区域" },
		{ Name = "复制节点" },
		{ Name = "刷上次参数 (多选)" },
		{ Name = "删除元素 / 区域 (多选)" },
	}

	function lib.SetIsMapNavMeshViewEnabled(bool)
		local forceDrawInSkybox = false
		local forceDrawInSkyboxCounter = 0
		if isEnabled == bool then return end
		isEnabled = bool
		if isEnabled then
			nodeVisualProperties = {}
			lib.InvalidateMapNavMeshViewBlockedCache()
			hook.Add("Think", hooksId, function()
				local mesh = lib.MapNavMesh
				if not mesh or not mesh.NodeById then cursoredItemOrNil = nil return end
				-- Throttled: the cursor lookup traces, no need to do it every frame.
				local now = CurTime()
				if now >= nextCursorCheck or now < nextCursorCheck - 1 then
					nextCursorCheck = now + 0.05
					cursoredItemOrNil = getClientCursoredItemOrNil(mesh, LocalPlayer())
					local st = lib.NavEditorState
					if st and st.subType == "edit" and lib.SendNavMeshEditorCmd then
						local hintId = cursoredItemOrNil and tostring(cursoredItemOrNil.Id) or ""
						if hintId ~= lastSentCursorHintId or (hintId ~= "" and (now >= nextCursorHintRefresh or now < nextCursorHintRefresh - 5)) then
							lastSentCursorHintId = hintId
							nextCursorHintRefresh = now + 0.25
							lib.SendNavMeshEditorCmd("cursor_hint", hintId)
						end
					end
				end
				updateBlockedNodeCache(20)
				
				local smartDraw = D3bot.Convar_Navmeshing_SmartDraw:GetBool()
				if smartDraw then
					-- Add nodes to visual property queue
					if #nodeVisualPropertiesQueue == 0 then
						for id, node in pairs(mesh.NodeById) do
							table.insert(nodeVisualPropertiesQueue, {Id = id})
						end
					end
					-- Check visibility of the queue elements
					local eyePos = EyePos()
					for i = 1, 20 do
						local queueElement = table.remove(nodeVisualPropertiesQueue)
						if not queueElement then break end
						local id = queueElement.Id
						local node = mesh.NodeById[id]
						if node then
							local visualProperty = {}
							if node:IsViewBlocked(eyePos) then
								visualProperty.TraceBlocked = true
								visualProperty.ShouldHide = true
								for node, link in pairs(node.LinkByLinkedNode) do
									if nodeVisualProperties[node.Id] and not nodeVisualProperties[node.Id].TraceBlocked then
										visualProperty.ShouldHide = false
										break
									end
								end
							end
							nodeVisualProperties[id] = visualProperty
						end
					end
				end
				
			end)
			hook.Add("PostDrawOpaqueRenderables", hooksId, function(bDrawingDepth, bDrawingSkybox)
				if not lib.MapNavMesh or not lib.MapNavMesh.NodeById then return end
				if forceDrawInSkyboxCounter > 1 then
					forceDrawInSkybox = true
					print("D3bot: Force drawing of navmesh in skybox, it won't draw correctly otherwise.")
				end
				if not forceDrawInSkybox and bDrawingSkybox then
					forceDrawInSkyboxCounter = forceDrawInSkyboxCounter + 1
					return
				end
				forceDrawInSkyboxCounter = 0
				local smartDraw = D3bot.Convar_Navmeshing_SmartDraw:GetBool()
				local previewDraw = D3bot.Convar_Navmeshing_PreviewTool:GetBool()
				local maxDrawingDistanceSqr = math.max(D3bot.Convar_Navmeshing_DrawDistance:GetInt(), 0) ^ 2
				local eyePos = EyePos()
				render.SetColorMaterial()
				if not smartDraw then
					cam.IgnoreZ(true)
				end

				local inViewRange = true
				for id, node in pairs(lib.MapNavMesh.NodeById) do
					if maxDrawingDistanceSqr > 0 then
						inViewRange = node.Pos:DistToSqr(eyePos) <= maxDrawingDistanceSqr
					end

					if inViewRange or isNodeIdHighlightedOrSelected(id) then
						if smartDraw and isNodeIdHighlightedOrSelected(id) then
							cam.IgnoreZ(true)
						end
						if not smartDraw or isNodeIdVisible(id) then
							if node.HasArea then
								local z = node.Pos.z + 0.2
								local params = node.Params
								local areaCol = getItemAreaColor(node)
								for k, cullMode in ipairs{ MATERIAL_CULLMODE_CW, MATERIAL_CULLMODE_CCW } do
									render.CullMode(cullMode)
									render.DrawQuad(
										Vector(params.AreaXMin, params.AreaYMin, z),
										Vector(params.AreaXMin, params.AreaYMax, z),
										Vector(params.AreaXMax, params.AreaYMax, z),
										Vector(params.AreaXMax, params.AreaYMin, z),
										areaCol)
								end
							end
							render.DrawSphere(node.Pos, 2.2, 8, 8, getItemColor(node))
							local st = lib.NavEditorState
							if st and st.chainAnchorId == id then
								render.DrawWireframeSphere(node.Pos, 6, 8, 8, SEMANTIC_COLORS.Anchor, true)
							end
							local blockRadius = tonumber(node.Params.BlockRadius)
							if blockRadius and node.Params.BlockEntity then
								render.DrawWireframeSphere(node.Pos, blockRadius, 12, 12, blockedNodeById[id] and lib.Color.Blocked or lib.Color.Blocked.HalfAlpha, true)
							end
						end
						if smartDraw and isNodeIdHighlightedOrSelected(id) then
							cam.IgnoreZ(false)
						end
					end
				end

				local inViewRange = true
				for id, link in pairs(lib.MapNavMesh.LinkById) do
					local nodeA, nodeB = unpack(link.Nodes)
					if maxDrawingDistanceSqr > 0 then
						inViewRange = link:GetFocusPos():DistToSqr(eyePos) <= maxDrawingDistanceSqr
					end

					if inViewRange or isNodeIdHighlightedOrSelected(id) then
						if smartDraw and isNodeIdHighlightedOrSelected(id) then
							cam.IgnoreZ(true)
						end
						if not smartDraw or isNodeIdVisible(nodeA.Id) and isNodeIdVisible(nodeB.Id) then
							local style = getItemStyle(link)
							local pA = nodeA.Pos + Vector(0, 0, 1)
							local pB = nodeB.Pos + Vector(0, 0, 1)
							local dirParam = link.Params and link.Params.Direction
							local beamW = (dirParam == "Forward" or dirParam == "Backward") and math.max(style.width, 1.6) or style.width
							render.DrawBeam(pA, pB, beamW, 0, 1, style.color)
							if dirParam == "Forward" or dirParam == "Backward" then
								local fromP = dirParam == "Forward" and pA or pB
								local toP = dirParam == "Forward" and pB or pA
								local diff = toP - fromP
								local dist = diff:Length()
								if dist > 4 then
									local dir = diff / dist
									local mid = (fromP + toP) * 0.5 + Vector(0, 0, 0.8)
									local wingLen = math.Clamp(dist * 0.18, 6, 18)
									drawArrowHead3D(mid + dir * (wingLen * 0.35), dir, wingLen, beamW + 0.3, style.color)
								end
							end
						end
						if smartDraw and isNodeIdHighlightedOrSelected(id) then
							cam.IgnoreZ(false)
						end
					end
				end
				
				if previewDraw then
					local editmodeid = lib.MapNavMeshEditMode
					local hitPos = getCursoredPosOrNil(LocalPlayer())
					if hitPos then
						local pos = hitPos
						if editmodeid == 1 or editmodeid == 4 then -- Create Node / Reposition Node
							render.DrawSphere(pos, 2, 8, 8, lib.Color["Red"])
							if editmodeid == 4 then
								for nodeID in pairs(isHighlightedById) do
									local node = lib.MapNavMesh.NodeById[nodeID]
									if node then

										local area = getCursoredAxisName(LocalPlayer())

										if area == "X" then
											render.DrawSphere(Vector(pos.x, node.Pos.y, node.Pos.z), 2, 8, 8, lib.Color["Red"].HalfAlpha)
										elseif area == "Y" then
											render.DrawSphere(Vector(node.Pos.x, pos.y, node.Pos.z), 2, 8, 8, lib.Color["Red"].HalfAlpha)
										elseif area == "Z" then
											render.DrawSphere(Vector(node.Pos.x, node.Pos.y, pos.z), 2, 8, 8, lib.Color["Red"].HalfAlpha)

											if node.HasArea then
												for _, cullMode in ipairs{MATERIAL_CULLMODE_CW, MATERIAL_CULLMODE_CCW} do
													render.CullMode(cullMode)
													render.DrawQuad(
														Vector(node.Params.AreaXMin, node.Params.AreaYMin, pos.z + 0.4),
														Vector(node.Params.AreaXMin, node.Params.AreaYMax, pos.z + 0.4),
														Vector(node.Params.AreaXMax, node.Params.AreaYMax, pos.z + 0.4),
														Vector(node.Params.AreaXMax, node.Params.AreaYMin, pos.z + 0.4),
														lib.Color["Red"].HalfAlpha)
												end
											end
										end

									end
								end
							end
						elseif editmodeid == 2 then -- Link Node
							for nodeid, _ in pairs(isHighlightedById) do
								if lib.MapNavMesh.NodeById[nodeid] then
									if cursoredItemOrNil and cursoredItemOrNil.Type == "node" and cursoredItemOrNil.Pos then
										pos = cursoredItemOrNil.Pos
									else
										pos = hitPos
									end

									render.DrawBeam(lib.MapNavMesh.NodeById[nodeid].Pos + Vector(0, 0, 1), pos + Vector(0, 0, 1), 1, 0, 1, lib.Color["Red"])
								end
							end
						elseif ( editmodeid == 3 or editmodeid == 5 ) then -- Merge/Split/Extend Nodes / Resize Node Area
							for nodeid, _ in pairs(isHighlightedById) do
								local node = lib.MapNavMesh.NodeById[nodeid]
								if node and node.HasArea then
									cam.IgnoreZ(true)

									local z = node.Pos.z + 0.4
									local params = node.Params

									local area = getCursoredAxisName(LocalPlayer(), true)

									pos = hitPos

									local xmin, ymin = params.AreaXMin, params.AreaYMin
									local xmax, ymax = params.AreaXMax, params.AreaYMax

									local ext = false
									if area == "X" then
										if params.AreaXMax > pos.x and params.AreaXMin < pos.x then
											xmin = params.AreaXMin
											xmax = params.AreaXMax
											ymin = params.AreaYMin
											ymax = params.AreaYMax

											ext = true
										else
											ext = false
										end

										if not ext then
											if xmin < pos.x then
												xmin = pos.x
											end

											if xmax > pos.x then
												xmax = pos.x
											end
										end
									else
										if params.AreaYMax > pos.y and params.AreaYMin < pos.y then
											xmin = params.AreaXMin
											xmax = params.AreaXMax
											ymin = params.AreaYMin
											ymax = params.AreaYMax

											ext = true
										else
											ext = false
										end

										if not ext then
											if ymin < pos.y then
												ymin = pos.y
											end

											if ymax > pos.y then
												ymax = pos.y
											end
										end
									end

									if not cursoredItemOrNil then
										if not smartDraw or isNodeIdVisible(nodeid) then
											if ext then
												pos = hitPos

												local vec2, vec3, vec4
												if area == "X" then
													vec2 = Vector(xmin, ymax, z)
													vec3 = Vector(pos.x, ymax, z)
													vec4 = Vector(pos.x, ymin, z)
												else
													vec2 = Vector(xmin, pos.y, z)
													vec3 = Vector(xmax, pos.y, z)
													vec4 = Vector(xmax, ymin, z)
												end

												if area == "X" then
													render.DrawLine(vec3, vec4, lib.Color["Red"], true)

													if editmodeid ~= 5 then
														render.DrawSphere(Vector(((xmax + xmin) / 2), node.Pos.y, z) + Vector((pos.x - xmin) / 2, 0, 0), 2, 8, 8, lib.Color["Red"])
														render.DrawSphere(Vector(((xmax + xmin) / 2), node.Pos.y, z) + Vector((pos.x - xmax) / 2, 0, 0), 2, 8, 8, lib.Color["Red"])
													end
												else
													render.DrawLine(vec2, vec3, lib.Color["Red"], true)

													if editmodeid ~= 5 then
														render.DrawSphere(Vector(node.Pos.x, (ymax + ymin) / 2, z) + Vector(0, (pos.y - ymin) / 2, 0), 2, 8, 8, lib.Color["Red"])
														render.DrawSphere(Vector(node.Pos.x, (ymax + ymin) / 2, z) + Vector(0, (pos.y - ymax) / 2, 0), 2, 8, 8, lib.Color["Red"])
													end
												end
											else
												for _, cullMode in ipairs{MATERIAL_CULLMODE_CW, MATERIAL_CULLMODE_CCW} do
													render.CullMode(cullMode)
													render.DrawQuad(
														Vector(xmin, ymin, z),
														Vector(xmin, ymax, z),
														Vector(xmax, ymax, z),
														Vector(xmax, ymin, z),
														lib.Color["Red"].EightAlpha)
												end

												if editmodeid ~= 5 then
													if area == "X" then
														render.DrawSphere(Vector((xmax + xmin) / 2, node.Pos.y, z), 2, 8, 8, lib.Color["Red"])
													else
														render.DrawSphere(Vector(node.Pos.x, (ymax + ymin) / 2, z), 2, 8, 8, lib.Color["Red"])
													end
												end
											end
										end
									end

									cam.IgnoreZ(not smartDraw) -- Restore the state we had before the preview.
								end
							end
						elseif editmodeid == 6 then -- Copy Node

							local cursoredPos = getCursoredPosOrNil(LocalPlayer())
							if cursoredPos then
								local cursoredAxisName = getCursoredAxisName(LocalPlayer())
								local axisOffset
								for _, nodeID in ipairs(selectedNodeIDs) do
									local node = lib.MapNavMesh.NodeById[nodeID]
									if node then
										if not axisOffset then axisOffset = round(cursoredPos[cursoredAxisName] - node.Pos[cursoredAxisName]) end

										local xMin, yMin = node.Params.AreaXMin or node.Pos.x, node.Params.AreaYMin or node.Pos.y
										local xMax, yMax = node.Params.AreaXMax or node.Pos.x, node.Params.AreaYMax or node.Pos.y
										local x, y, z = node.Pos.x, node.Pos.y, node.Pos.z + 0.4

										if cursoredAxisName == "X" then
											xMin, xMax, x = xMin + axisOffset, xMax + axisOffset, x + axisOffset
										elseif cursoredAxisName == "Y" then
											yMin, yMax, y = yMin + axisOffset, yMax + axisOffset, y + axisOffset
										elseif cursoredAxisName == "Z" then
											z = z + axisOffset
										end

										for _, cullMode in ipairs{MATERIAL_CULLMODE_CW, MATERIAL_CULLMODE_CCW} do
											render.CullMode(cullMode)

											render.DrawQuad(
												Vector(xMin, yMin, z),
												Vector(xMin, yMax, z),
												Vector(xMax, yMax, z),
												Vector(xMax, yMin, z),
												lib.Color["Red"].HalfAlpha
											)
										end
										render.DrawSphere(Vector(x, y, z), 2, 8, 8, lib.Color["Red"].HalfAlpha)
									end
								end
							end
						end

					end
				end

				-- Live Debug Overlay Layers (FlowField arrows + ZombieDeathFactor heat spheres)
				local ov = lib.NavDebugOverlay
				if ov then
					local showFlow = D3bot.Convar_Navmeshing_ShowFlowField and D3bot.Convar_Navmeshing_ShowFlowField:GetBool()
					if showFlow and ov.flowArrows and #ov.flowArrows > 0 then
						local nodeById = lib.MapNavMesh.NodeById
						for i = 1, #ov.flowArrows do
							local ar = ov.flowArrows[i]
							local nFrom = nodeById[ar.fromId]
							local nTo = nodeById[ar.toId]
							if nFrom and nTo then
								local inRange = (maxDrawingDistanceSqr <= 0) or (nFrom.Pos:DistToSqr(eyePos) <= maxDrawingDistanceSqr)
								if inRange and (not smartDraw or isNodeIdVisible(nFrom.Id)) then
									local startP = nFrom.Pos + Vector(0, 0, 6)
									local targetP = nTo.Pos + Vector(0, 0, 6)
									local diff = targetP - startP
									local dist = diff:Length()
									if dist > 4 then
										local dir = diff / dist
										local segLen = math.min(dist * 0.55, 42)
										local endP = startP + dir * segLen
										render.DrawBeam(startP, endP, 1.4, 0, 1, SEMANTIC_COLORS.FlowField)
										drawArrowHead3D(endP, dir, math.Clamp(segLen * 0.32, 5, 11), 1.4, SEMANTIC_COLORS.FlowField)
									end
								end
							end
						end
					end

					local showHeat = D3bot.Convar_Navmeshing_ShowDeathHeat and D3bot.Convar_Navmeshing_ShowDeathHeat:GetBool()
					if showHeat and ov.deathHeatByNodeId then
						local nodeById = lib.MapNavMesh.NodeById
						for nid, zdf in pairs(ov.deathHeatByNodeId) do
							local node = nodeById[nid]
							if node then
								local inRange = (maxDrawingDistanceSqr <= 0) or (node.Pos:DistToSqr(eyePos) <= maxDrawingDistanceSqr)
								if inRange and (not smartDraw or isNodeIdVisible(nid)) then
									local g = math.Clamp(math.floor((1 - zdf) * 180), 20, 180)
									local heatCol = Color(255, g, 35, 190)
									render.DrawWireframeSphere(node.Pos + Vector(0, 0, 12), 8 + zdf * 18, 10, 10, heatCol, true)
								end
							end
						end
					end
				end

				if not smartDraw then
					cam.IgnoreZ(false)
				end

				-- Validator 3D issue markers & pulsing focus beacon
				local valRep = lib.NavValidateReport
				if valRep and lib.MapNavMesh and lib.MapNavMesh.ItemById then
					local now = CurTime()
					local pulse = 0.5 + 0.5 * math.sin(now * 8)
					if valRep.issueByItemId then
						for itemId, sev in pairs(valRep.issueByItemId) do
							local item = lib.MapNavMesh.ItemById[itemId]
							if item and item.GetFocusPos then
								local ipos = item:GetFocusPos()
								local inRange = (maxDrawingDistanceSqr <= 0) or (ipos:DistToSqr(eyePos) <= maxDrawingDistanceSqr)
								if inRange then
									local col = (sev == "error") and Color(255, 55, 55, 220) or Color(255, 190, 45, 190)
									render.DrawWireframeSphere(ipos + Vector(0, 0, 8), 8 + pulse * 5, 8, 8, col, true)
								end
							end
						end
					end
					if valRep.focusedItemId ~= nil and now < (valRep.focusUntil or 0) then
						local fItem = lib.MapNavMesh.ItemById[valRep.focusedItemId]
						if fItem and fItem.GetFocusPos then
							local fpos = fItem:GetFocusPos()
							local beaconCol = Color(255, math.floor(80 + pulse * 165), 30, 255)
							cam.IgnoreZ(true)
							render.DrawWireframeSphere(fpos + Vector(0, 0, 10), 14 + pulse * 10, 12, 12, beaconCol, true)
							render.DrawBeam(fpos, fpos + Vector(0, 0, 120), 2.5 + pulse * 1.5, 0, 1, beaconCol)
							cam.IgnoreZ(false)
						end
					end
				end

				local maxDrawingDistanceSqr = math.max(math.min(D3bot.Convar_Navmeshing_DrawDistance:GetInt(), 500), 0) ^ 2
				if maxDrawingDistanceSqr <= 0 then maxDrawingDistanceSqr = 500*500 end
				for id, node in pairs(lib.MapNavMesh.NodeById) do
					if node.Pos:DistToSqr(eyePos) <= maxDrawingDistanceSqr and (not smartDraw or isNodeIdVisible(id)) then
						if node.HasArea then
							local z = node.Pos.z + 0.2
							local params = node.Params
							local color = getOutlineColor(node)
							local vec1 = Vector(params.AreaXMin, params.AreaYMin, z)
							local vec2 = Vector(params.AreaXMin, params.AreaYMax, z)
							local vec3 = Vector(params.AreaXMax, params.AreaYMax, z)
							local vec4 = Vector(params.AreaXMax, params.AreaYMin, z)
							render.DrawLine(vec1, vec2, color, true)
							render.DrawLine(vec2, vec3, color, true)
							render.DrawLine(vec3, vec4, color, true)
							render.DrawLine(vec4, vec1, color, true)
							render.DrawLine(vec1, vec1 + Vector(0, 0, 10), color, true)
							render.DrawLine(vec2, vec2 + Vector(0, 0, 10), color, true)
							render.DrawLine(vec3, vec3 + Vector(0, 0, 10), color, true)
							render.DrawLine(vec4, vec4 + Vector(0, 0, 10), color, true)
							render.DrawLine(vec1, node.Pos + Vector(0, 0, 0.2), color, true)
							render.DrawLine(vec2, node.Pos + Vector(0, 0, 0.2), color, true)
							render.DrawLine(vec3, node.Pos + Vector(0, 0, 0.2), color, true)
							render.DrawLine(vec4, node.Pos + Vector(0, 0, 0.2), color, true)
						end
						if node.Params.MaxHeight then
							local color = getOutlineColor(node)
							local vec1 = node.Pos
							local vec2 = vec1 + Vector(0, 0, node.Params.MaxHeight)
							render.DrawLine(vec1, vec2, color, true)
						end
					end
				end
			end)
			hook.Add("HUDPaint", hooksId, function()
				local mesh = lib.MapNavMesh
				if not mesh or not mesh.ItemById then return end
				local now = CurTime()
				if hudTextCacheMesh ~= mesh or now >= hudTextCacheNextRefresh or now < hudTextCacheNextRefresh - 5 then
					hudTextCacheMesh = mesh
					hudTextCache = {}
					hudTextCursoredCache = {}
					hudTextCacheNextRefresh = now + 0.25
				end
				local smartDraw = D3bot.Convar_Navmeshing_SmartDraw:GetBool()
				local hudMode = D3bot.Convar_Navmeshing_HudMode and D3bot.Convar_Navmeshing_HudMode:GetInt() or 1
				local maxDrawingDistanceSqr = math.max(math.min(D3bot.Convar_Navmeshing_DrawDistance:GetInt(), 500), 0) ^ 2
				if maxDrawingDistanceSqr <= 0 then maxDrawingDistanceSqr = 500*500 end
				local navFonts = lib.NavUI and lib.NavUI.Fonts
				local fontSmall = (navFonts and navFonts.Small) or "Default"
				local fontSection = (navFonts and navFonts.Section) or "Default"
				surface.SetFont(fontSmall)
				local eyePos = EyePos()
				local ov = lib.NavDebugOverlay
				local showHeat = D3bot.Convar_Navmeshing_ShowDeathHeat and D3bot.Convar_Navmeshing_ShowDeathHeat:GetBool()

				local panelOpen = IsValid(lib.MeshingWindow) and lib.MeshingWindow:IsVisible()
				local px1, py1, px2, py2 = 0, 0, 0, 0
				if panelOpen then
					local x, y, pw, ph = lib.MeshingWindow:GetBounds()
					local pad = UI(6)
					px1, py1, px2, py2 = x - pad, y - pad, x + pw + pad, y + ph + pad
				end
				local function isInsidePanel(sx, sy)
					return panelOpen and sx >= px1 and sx <= px2 and sy >= py1 and sy <= py2
				end

				if hudMode > 0 then
					for id, item in pairs(mesh.ItemById) do
						local isCursored = item == cursoredItemOrNil
						local isSel = isHighlightedById[id] == true
						local shouldShow = isCursored or isSel or (hudMode >= 2 and item:GetFocusPos():DistToSqr(eyePos) <= maxDrawingDistanceSqr)
						if shouldShow then
							local itemPos = item:GetFocusPos()
							local pos = itemPos:ToScreen()
							local visible = true
							if smartDraw and not isCursored and not isSel then
								if item.Type == "link" and item.Nodes then
									visible = isNodeIdVisible(item.Nodes[1].Id) and isNodeIdVisible(item.Nodes[2].Id)
								else
									visible = isNodeIdVisible(id)
								end
							end
							if pos.visible and visible and not isInsidePanel(pos.x, pos.y) then
								local cache = isCursored and hudTextCursoredCache or hudTextCache
								local txt = cache[item]
								if not txt then
									local names = {}
									for name in pairs(item.Params) do
										if isCursored or not isHiddenParamByParamName[name] then names[#names + 1] = name end
									end
									table.sort(names)
									local prefix = item.Type == "link" and "连线 " or "节点 #"
									local style = getItemStyle(item)
									local badge = ""
									if item.Type == "link" and item.Params and item.Params.Direction then
										badge = " [单向 " .. tostring(item.Params.Direction) .. "]"
									end
									if style.tag ~= "" then
										badge = badge .. " [" .. style.tag .. "]"
									end
									local lines = { prefix .. tostring(item.Id) .. badge }
									for k, name in ipairs(names) do lines[#lines + 1] = name .. " = " .. tostring(item.Params[name]) end
									txt = table.concat(lines, "\n")
									cache[item] = txt
								end
								if item.Type == "node" and blockedNodeById[item.Id] then
									txt = txt .. "\n[已阻断 BLOCKED]"
								end
								if item.Type == "link" and isLinkLiveBlacklisted(item) then
									txt = txt .. "\n[临时黑名单 BLACKLISTED]"
								end
								if showHeat and item.Type == "node" and ov and ov.deathHeatByNodeId and ov.deathHeatByNodeId[item.Id] then
									txt = txt .. string.format("\n[死亡热区 ZDF=%.2f]", ov.deathHeatByNodeId[item.Id])
								end
								surface.SetFont(fontSmall)
								local txtW, txtH = surface.GetTextSize(txt)
								local w = txtW + UI(16)
								local h = txtH + UI(10)
								local borderCol = getItemColor(item)
								draw.RoundedBox(5, pos.x, pos.y, w, h, Color(20, 24, 31, isCursored and 236 or 202))
								draw.RoundedBoxEx(5, pos.x, pos.y, UI(3), h, borderCol, true, false, true, false)
								draw.DrawText(txt, fontSmall, pos.x + UI(9), pos.y + UI(5), Color(235, 240, 248))
							end
						end
					end
				end

				-- Compute top-left anchor below GAMEMODE.XPHUD and any stacked resupply / BLV badges
				local anchorY = UI(180)
				if istable(GAMEMODE) then
					local extraOffset = 10
					local lp = MySelf or (LocalPlayer and LocalPlayer())
					if IsValid(lp) and lp:Team() == TEAM_HUMAN and lp.IsSkillActive and lp:IsSkillActive(SKILL_STOWAGE) then
						extraOffset = extraOffset + 44
					end
					if GAMEMODE.GetWave and GAMEMODE.GetWaveActive and GAMEMODE:GetWave() == 0 and not GAMEMODE:GetWaveActive() then
						extraOffset = extraOffset + 30
					end
					local xpHud = GAMEMODE.XPHUD
					if IsValid(xpHud) and xpHud:IsVisible() then
						local _, xy = xpHud:GetPos()
						anchorY = xy + xpHud:GetTall() + UI(extraOffset)
					elseif IsValid(GAMEMODE.GameStatePanel) then
						local _, gy = GAMEMODE.GameStatePanel:GetPos()
						anchorY = gy + GAMEMODE.GameStatePanel:GetTall() + UI(38 + extraOffset)
					end
				end

				local st = lib.NavEditorState
				if st and st.subType ~= "" then
					local boxX = UI(14)
					local editmodeid = lib.MapNavMeshEditMode or 1
					local curModeName = (editModes[editmodeid] and editModes[editmodeid].Name) or "编辑"
					local gridSnap = D3bot.Convar_Navmeshing_GridSnap and D3bot.Convar_Navmeshing_GridSnap:GetInt() or 0
					local groundSnap = D3bot.Convar_Navmeshing_GroundSnap and D3bot.Convar_Navmeshing_GroundSnap:GetBool()
					local snapTxt = (gridSnap > 0 and (tostring(gridSnap) .. "u") or "关") .. " / 贴地:" .. (groundSnap and "开" or "关")

					if panelOpen then
						-- 高级模式：右侧编辑栏开启，左上角仅保留极简 2 行提示条（不冲突）
						local pillW, pillH = UI(430), UI(54)
						draw.RoundedBox(6, boxX, anchorY, pillW, pillH, Color(22, 25, 31, 222))
						draw.RoundedBoxEx(6, boxX, anchorY, UI(3), pillH, Color(86, 156, 214), true, false, true, false)
						draw.SimpleText(string.format("DEbot 高级模式 · [%d] %s", editmodeid, curModeName),
							fontSection, boxX + UI(12), anchorY + UI(16), Color(235, 240, 248), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
						draw.SimpleText("按 G/F7 切回简洁模式 · 按 R 切换面板标签  |  吸附:" .. snapTxt,
							fontSmall, boxX + UI(12), anchorY + UI(38), Color(115, 200, 255), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
					else
						-- 简洁模式（默认）：纯文字 HUD + 3D 编图，不强制弹出侧边栏
						local camLabel = st.cameraMode == "roam" and "飞行漫游(假死)" or "原地实体"
						local modeTag = st.subType == "edit" and ("简洁模式 · " .. camLabel) or ("预览 Live · " .. camLabel)
						local syncTag = "已同步"
						local syncCol = Color(98, 198, 126)
						if st.dirty then
							syncTag = "草稿未保存"
							syncCol = Color(236, 190, 82)
						elseif st.unpublished then
							syncTag = "已保存·未发布"
							syncCol = Color(86, 156, 214)
						end
						local cardW, cardH = UI(460), UI(80)
						draw.RoundedBox(6, boxX, anchorY, cardW, cardH, Color(22, 25, 31, 228))
						draw.RoundedBoxEx(6, boxX, anchorY, UI(3), cardH, syncCol, true, false, true, false)
						draw.SimpleText(string.format("DEbot %s · %s", modeTag, syncTag),
							fontSection, boxX + UI(12), anchorY + UI(16), syncCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
						draw.SimpleText(string.format("Draft %d/%d  ·  Live %d/%d  ·  撤销 %d / 重做 %d  ·  已选 %d",
							st.draftNodes or 0, st.draftLinks or 0, st.liveNodes or 0, st.liveLinks or 0,
							st.undoCount or 0, st.redoCount or 0, #(st.selectedIds or {})),
							fontSmall, boxX + UI(12), anchorY + UI(41), Color(225, 232, 242), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
						draw.SimpleText("按 G/F7 切高级模式 · R 切工具/清选  |  吸附:" .. snapTxt,
							fontSmall, boxX + UI(12), anchorY + UI(64), Color(156, 165, 180), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

						if st.subType == "edit" then
							local listY = anchorY + cardH + UI(6)
							local rowH = UI(24)
							local listH = #editModes * rowH + UI(8)
							draw.RoundedBox(6, boxX, listY, UI(245), listH, Color(22, 25, 31, 200))
							for i, mod in ipairs(editModes) do
								local ry = listY + UI(4) + (i - 1) * rowH
								local isAct = (editmodeid == i)
								if isAct then
									draw.RoundedBox(3, boxX + UI(4), ry, UI(237), rowH - UI(2), Color(42, 68, 98, 225))
								end
								draw.SimpleText(string.format("[%d] %s", i, mod.Name), fontSmall,
									boxX + UI(10), ry + (rowH - UI(2)) * 0.5,
									isAct and Color(240, 245, 255) or Color(172, 180, 194), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
							end
						end
					end
				end
			end)
		else
			lib.InvalidateMapNavMeshViewBlockedCache()
			hook.Remove("Think", hooksId)
			hook.Remove("PostDrawOpaqueRenderables", hooksId)
			hook.Remove("HUDPaint", hooksId)
		end
	end
end

