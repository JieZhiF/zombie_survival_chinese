-- ============================================================================
-- cl_recast_overlay.lua — Phase 3 WYSIWYG Hybrid Recast + Live Bot Path Renderer
-- Renders:
--   1. Sunrust-style translucent 3D Recast walkable triangles + cyan edges
--   2. Live actual bot path polylines:
--      - Bright Cyan-Green = Recast 3D path
--      - Warm Amber-Orange = D3botNav/SourceNav fallback path (ladders/flanks)
--      - Bright Lime       = Active `!d3bot debugpath` Recast probe route
-- Automatically paired with `viewmesh` / `editmesh` / `hidemesh` and `d3bot_recast_draw`.
-- Pure Lua 5.1 / LuaJIT compliant. Zero render cost when disabled.
-- ============================================================================

if not CLIENT then return end

D3bot = D3bot or {}
D3bot.RecastOverlay = D3bot.RecastOverlay or {}
local RO = D3bot.RecastOverlay

RO.Tris = RO.Tris or {}
RO.Paths = RO.Paths or {}
RO.Active = RO.Active or false
RO.Radius = RO.Radius or 1200
RO.LastUpdate = RO.LastUpdate or 0

local FILL_R, FILL_G, FILL_B, FILL_A = 40, 220, 200, 48
local EDGE_COLOR = Color(70, 255, 235, 190)
local PATH_RECAST_COLOR = Color(40, 255, 180, 245)
local PATH_FALLBACK_COLOR = Color(255, 175, 40, 245)
local PATH_DEBUG_COLOR = Color(180, 255, 60, 255)
local HUD_BG = Color(12, 22, 28, 190)
local HUD_BORDER = Color(60, 235, 215, 220)
local HUD_TEXT = Color(220, 255, 250, 255)

local PATH_Z_OFFSET = Vector(0, 0, 8)

local function getNetMsgName()
	return (D3bot.NetMsg and D3bot.NetMsg.RECAST_OVERLAY)
		or (NET_MSG and NET_MSG.D3BOT_RECAST_OVERLAY)
		or "D3bot Recast Overlay"
end

if net and net.Receive then
	net.Receive(getNetMsgName(), function()
		local enabled = net.ReadBool()
		local radius = net.ReadUInt(12)
		local count = net.ReadUInt(11)

		local tris = {}
		for i = 1, count do
			local x1, y1, z1 = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
			local x2, y2, z2 = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
			local x3, y3, z3 = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
			tris[i] = {
				Vector(x1, y1, z1),
				Vector(x2, y2, z2),
				Vector(x3, y3, z3),
			}
		end

		local paths = {}
		local pathCount = net.ReadUInt(5)
		for i = 1, pathCount do
			local isRecast = net.ReadBool()
			local isDebug = net.ReadBool()
			local nPts = net.ReadUInt(4)
			local pts = {}
			for j = 1, nPts do
				pts[j] = Vector(net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)) + PATH_Z_OFFSET
			end
			paths[i] = {
				isRecast = isRecast,
				isDebug = isDebug,
				pts = pts,
			}
		end

		RO.Active = enabled
		RO.Radius = radius
		RO.Tris = tris
		RO.Paths = paths
		RO.LastUpdate = CurTime()
	end)
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_RecastOverlay_"

	hook.Add("PostDrawTranslucentRenderables", hookPrefix .. "Draw3D", function(bDepth, bSkybox)
		if bSkybox then return end
		if not RO.Active then return end

		local tris = RO.Tris
		local nTris = tris and #tris or 0
		local paths = RO.Paths
		local nPaths = paths and #paths or 0
		if nTris == 0 and nPaths == 0 then return end

		render.SetColorMaterial()

		if nTris > 0 then
			mesh.Begin(MATERIAL_TRIANGLES, nTris)
			for i = 1, nTris do
				local t = tris[i]
				mesh.Position(t[1]); mesh.Color(FILL_R, FILL_G, FILL_B, FILL_A); mesh.AdvanceVertex()
				mesh.Position(t[2]); mesh.Color(FILL_R, FILL_G, FILL_B, FILL_A); mesh.AdvanceVertex()
				mesh.Position(t[3]); mesh.Color(FILL_R, FILL_G, FILL_B, FILL_A); mesh.AdvanceVertex()
			end
			mesh.End()

			for i = 1, nTris do
				local t = tris[i]
				render.DrawLine(t[1], t[2], EDGE_COLOR, true)
				render.DrawLine(t[2], t[3], EDGE_COLOR, true)
				render.DrawLine(t[3], t[1], EDGE_COLOR, true)
			end
		end

		-- Draw live actual bot paths on top (WYSIWYG: cyan-green = Recast, amber-orange = D3botNav)
		for i = 1, nPaths do
			local entry = paths[i]
			local pts = entry.pts
			local col = entry.isDebug and PATH_DEBUG_COLOR
				or (entry.isRecast and PATH_RECAST_COLOR or PATH_FALLBACK_COLOR)
			local width = entry.isDebug and 3.5 or 2.2
			for j = 1, #pts - 1 do
				render.DrawBeam(pts[j], pts[j + 1], width, 0, 1, col)
			end
			for j = 2, #pts do
				render.DrawSphere(pts[j], entry.isDebug and 4.0 or 2.8, 6, 6, col)
			end
		end
	end)

	local LEGEND_ROWS = {
		{ kind = "box",  col = EDGE_COLOR,          txt = "青色三角面 = Recast 3D 原生可行走地面" },
		{ kind = "line", col = PATH_RECAST_COLOR,   txt = "青绿粗线   = 机器人实时路径（Recast 3D）", key = "recast" },
		{ kind = "line", col = PATH_FALLBACK_COLOR, txt = "暖橙粗线   = 机器人实时路径（D3botNav 回退/梯子）", key = "fallback" },
		{ kind = "line", col = PATH_DEBUG_COLOR,    txt = "黄绿粗线   = 路径调试探测线 (!bot debugpath)" },
	}

	hook.Add("HUDPaint", hookPrefix .. "HUD", function()
		if not RO.Active then return end
		local nTris = RO.Tris and #RO.Tris or 0
		local nRecast, nFallback = 0, 0
		local paths = RO.Paths
		if paths then
			for i = 1, #paths do
				if not paths[i].isDebug then
					if paths[i].isRecast then
						nRecast = nRecast + 1
					else
						nFallback = nFallback + 1
					end
				end
			end
		end

		local title = string.format("混合导航视图 · 线条颜色说明 | Recast 三角面: %d (半径 %du)", nTris, RO.Radius or 1200)
		local subNote = "D3botNav 节点线: 红=普通  浅青=梯子  紫=跳/爬  蓝=蹲伏  粉=黑名单/危险"

		surface.SetFont("DermaDefaultBold")
		local maxW = surface.GetTextSize(title)
		local rowLabels = {}
		for i = 1, #LEGEND_ROWS do
			local r = LEGEND_ROWS[i]
			local txt = r.txt
			if r.key == "recast" then
				txt = txt .. string.format(" [%d]", nRecast)
			elseif r.key == "fallback" then
				txt = txt .. string.format(" [%d]", nFallback)
			end
			rowLabels[i] = txt
			local tw = surface.GetTextSize(txt) + 26
			if tw > maxW then maxW = tw end
		end
		surface.SetFont("DermaDefault")
		local subW = surface.GetTextSize(subNote)
		if subW > maxW then maxW = subW end

		local padX, padY = 12, 8
		local rowH = 18
		local bw = maxW + padX * 2
		local bh = padY * 2 + 20 + (#LEGEND_ROWS * rowH) + 20
		local x, y = 18, ScrH() - bh - 18

		draw.RoundedBox(6, x, y, bw, bh, HUD_BG)
		surface.SetDrawColor(HUD_BORDER)
		surface.DrawOutlinedRect(x, y, bw, bh, 1)

		local cy = y + padY
		draw.SimpleText(title, "DermaDefaultBold", x + padX, cy, HUD_TEXT, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		cy = cy + 20

		for i = 1, #LEGEND_ROWS do
			local r = LEGEND_ROWS[i]
			local sx = x + padX
			local midY = cy + 8
			if r.kind == "box" then
				draw.RoundedBox(2, sx, midY - 5, 16, 10, Color(r.col.r, r.col.g, r.col.b, 95))
				surface.SetDrawColor(r.col)
				surface.DrawOutlinedRect(sx, midY - 5, 16, 10, 1)
			else
				surface.SetDrawColor(r.col)
				surface.DrawRect(sx, midY - 2, 16, 4)
			end
			draw.SimpleText(rowLabels[i], "DermaDefaultBold", sx + 22, midY, r.col, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			cy = cy + rowH
		end

		draw.SimpleText(subNote, "DermaDefault", x + padX, cy + 4, Color(185, 205, 215, 235), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	end)
end
