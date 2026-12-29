-- ============================================================================
-- sv_recast_bridge.lua — DEbot Phase 3 Native Recast & Detour (gmsv_zsnav) Bridge
-- Connects D3bot.NavGraph to the optional 64-bit C++ `gmsv_zsnav` binary module.
-- Guarantees:
--   1. Zero-error graceful fallback to Phase 1 D3botNav/SourceNav when absent,
--      disabled (`d3bot_recast_nav 0`), or while baking asynchronously.
--   2. Strict main-thread isolation: only polls `zsnav.Poll()` on Think; all BSP
--      baking and DetourTileCache updates run on the single native worker thread.
--   3. Disk cache under `garrysmod/data/d3bot/recast/<map>.dat` for <10ms warm loads.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.RecastNav = D3bot.RecastNav or {}
local RN = D3bot.RecastNav

local mathAbs = math.abs
local mathFloor = math.floor

RN._Module = RN._Module or nil
RN._LoadAttempted = RN._LoadAttempted or false
RN._LoadError = RN._LoadError or nil
RN._Ready = RN._Ready or false
RN._ActiveMap = RN._ActiveMap or nil
RN._TempBspCacheByMap = RN._TempBspCacheByMap or {}
RN._SyncedObstacles = RN._SyncedObstacles or {}
RN._SyncedBlockVolumes = RN._SyncedBlockVolumes or {}
RN._SyncedDoors = RN._SyncedDoors or {}
RN._CachedDoors = RN._CachedDoors or nil
RN._NextObstacleSync = 0
RN.OBSTACLE_SYNC_INTERVAL = 1.0
RN.DOOR_OBSTACLE_ID_OFFSET = 200000
RN._DrawSubscribers = RN._DrawSubscribers or {}
RN._DebugPathPairs = RN._DebugPathPairs or {}
RN.DRAW_STREAM_INTERVAL = 0.45

-- Polymorphic waypoint node compatible with D3bot.NavGraph / D3bot_UpdatePathProgress / Basics.Walk
local RecastNodeMT = {
	__index = {
		Type = "recast_node",
		Params = {},
		GetContains = function(self, pos, verticalLimit)
			if not pos then return false end
			local dx = pos.x - self.Pos.x
			local dy = pos.y - self.Pos.y
			if (dx * dx + dy * dy) > (40 * 40) then
				return false
			end
			return mathAbs(pos.z - self.Pos.z) <= (verticalLimit or 52)
		end,
		GetClosestPointOnArea = function(self)
			return self.Pos
		end,
	},
}

---Create a polymorphic Recast waypoint node wrapping a world Vector.
---@param x number
---@param y number
---@param z number
---@param idx number|nil
---@return table
function RN.MakeWaypointNode(x, y, z, idx)
	return setmetatable({
		Pos = Vector(x, y, z),
		Id = idx and ("rc_" .. tostring(idx)) or "rc_pt",
		Params = {},
	}, RecastNodeMT)
end

---Attempt to load the optional native `gmsv_zsnav` binary module once.
---Safe to call even if `garrysmod/lua/bin/gmsv_zsnav_linux64.dll` does not exist.
---@return boolean available
function RN.TryLoadModule()
	if RN._Module then return true end
	if _G.zsnav and istable(_G.zsnav) and _G.zsnav.FindPath then
		RN._Module = _G.zsnav
		RN._LoadAttempted = true
		RN._LoadError = nil
		return true
	end
	if RN._LoadAttempted then
		return false
	end
	RN._LoadAttempted = true

	if not require then
		RN._LoadError = "require unavailable"
		return false
	end

	-- Verify binary presence on Linux64/Win64 if file.Exists is available so missing module stays quiet
	if file and file.Exists then
		local hasLinux64 = file.Exists("lua/bin/gmsv_zsnav_linux64.dll", "GAME")
		local hasWin64 = file.Exists("lua/bin/gmsv_zsnav_win64.dll", "GAME")
		if not hasLinux64 and not hasWin64 then
			RN._LoadError = "gmsv_zsnav binary not installed in garrysmod/lua/bin/"
			return false
		end
	end

	local ok, res = pcall(require, "zsnav")
	if not ok then
		RN._LoadError = tostring(res)
		return false
	end

	local mod = (istable(res) and res.FindPath and res) or (_G.zsnav and istable(_G.zsnav) and _G.zsnav)
	if not mod then
		RN._LoadError = "zsnav module did not register API table"
		return false
	end

	RN._Module = mod
	RN._LoadError = nil
	return true
end

---Inject a preloaded native/mock module (for L0 unit testing).
---@param mod table|nil
function RN.SetModuleForTesting(mod)
	RN._Module = mod
	RN._LoadAttempted = (mod ~= nil)
	RN._LoadError = nil
	RN._Ready = (mod ~= nil and mod.IsReady and mod.IsReady() == true) or false
end

---Returns true when native Recast backend is enabled by config, loaded, and ready for queries.
---@return boolean
function RN.IsActive()
	if D3bot.UseRecastNav == false then return false end
	local mod = RN._Module
	if not mod or not mod.IsReady then return false end
	if not RN._Ready then
		if mod.IsReady() then
			RN._Ready = true
		else
			return false
		end
	end
	return true
end

local function sanitizeMapName(name)
	local s = string.lower(tostring(name or "unknown"))
	s = string.gsub(s, "[^%w_%-]", "_")
	return (s ~= "") and s or "unknown"
end

---Extract a VFS-mounted Workshop/VPK BSP into `garrysmod/data/d3bot/recast/bsp_cache/<map>.dat`
---so the native C++ `gmsv_zsnav` module can `stat()` and read it directly from disk.
---Reuses existing cache when byte size matches (preserving mtime for warm navmesh cache hits).
---@param mapName string
---@param rawBsp string
---@return string|nil osPath
local function extractVfsBspToDataCache(mapName, rawBsp)
	if not (file and file.Open and file.Exists and file.CreateDir) then
		return nil
	end
	local vfsPath = "maps/" .. rawBsp
	if not file.Exists(vfsPath, "GAME") then
		return nil
	end

	file.CreateDir("d3bot")
	file.CreateDir("d3bot/recast")
	file.CreateDir("d3bot/recast/bsp_cache")

	local safeKey = sanitizeMapName(mapName)
	local relCache = "d3bot/recast/bsp_cache/" .. safeKey .. ".dat"
	local osCache = "garrysmod/data/" .. relCache
	RN._TempBspCacheByMap = RN._TempBspCacheByMap or {}
	local srcSize = file.Size and file.Size(vfsPath, "GAME") or -1
	local dstSize = (file.Exists(relCache, "DATA") and file.Size and file.Size(relCache, "DATA")) or -1
	if srcSize > 0 and dstSize == srcSize then
		RN._TempBspCacheByMap[safeKey] = relCache
		return osCache
	end

	local src = file.Open(vfsPath, "rb", "GAME")
	if not src then return nil end
	local dst = file.Open(relCache, "wb", "DATA")
	if not dst then
		src:Close()
		return nil
	end

	local chunkSize = 1048576 -- 1 MiB streaming chunks to stay gentle on server RAM
	local totalWritten = 0
	while not src:EndOfFile() do
		local remaining = src:Size() - src:Tell()
		if remaining <= 0 then break end
		local toRead = (remaining < chunkSize) and remaining or chunkSize
		local buf = src:Read(toRead)
		if not buf or #buf == 0 then break end
		dst:Write(buf)
		totalWritten = totalWritten + #buf
	end

	dst:Close()
	src:Close()

	if totalWritten <= 0 then
		if file.Delete then file.Delete(relCache) end
		return nil
	end
	RN._TempBspCacheByMap[safeKey] = relCache
	return osCache
end

---Resolve on-disk path to `<map>.bsp` relative to SRCDS root.
---Prefers loose `garrysmod/maps/<map>.bsp` (`MOD`), and falls back to extracting
---Workshop/VPK maps from GMod's `GAME` VFS into `garrysmod/data/d3bot/recast/bsp_cache/<map>.dat`.
---@param mapName string
---@return string
function RN.ResolveBspPath(mapName)
	local raw = tostring(mapName or (game and game.GetMap and game.GetMap()) or "")
	if raw == "" or string.find(raw, "..", 1, true) or string.find(raw, "[/\\%c]") then
		return ""
	end
	if string.sub(raw, -4) ~= ".bsp" then
		raw = raw .. ".bsp"
	end
	if file and file.Exists and not file.Exists("maps/" .. raw, "MOD") and file.Exists("maps/" .. raw, "GAME") then
		local extracted = extractVfsBspToDataCache(string.sub(raw, 1, -5), raw)
		if extracted then
			return extracted
		end
	end
	return "garrysmod/maps/" .. raw
end

---Queue asynchronous Recast navmesh load/bake for `mapName` on the single native worker thread.
---@param mapName string|nil
---@param bspPathOverride string|nil
---@param cachePathOverride string|nil
---@return boolean queued
function RN.LoadMapAsync(mapName, bspPathOverride, cachePathOverride)
	if D3bot.UseRecastNav == false then return false end
	if not RN.TryLoadModule() then return false end

	local mod = RN._Module
	local map = mapName or (game and game.GetMap and game.GetMap()) or ""
	if map == "" then return false end

	local cachePath = cachePathOverride
	local relNavCache = "d3bot/recast/" .. sanitizeMapName(map) .. ".dat"
	if not cachePath then
		if file and file.CreateDir then
			file.CreateDir("d3bot")
			file.CreateDir("d3bot/recast")
		end
		cachePath = "garrysmod/data/" .. relNavCache
	end

	-- Fast cache-only path: if navmesh cache already exists on disk and no loose MOD BSP exists,
	-- skip extracting Workshop BSP to bsp_cache entirely!
	local bspPath = bspPathOverride
	if not bspPath then
		local rawBsp = (string.sub(map, -4) == ".bsp") and map or (map .. ".bsp")
		local hasLooseMod = file and file.Exists and file.Exists("maps/" .. rawBsp, "MOD")
		local hasNavCache = (not cachePathOverride) and file and file.Exists and file.Exists(relNavCache, "DATA")
			and ((file.Size and file.Size(relNavCache, "DATA")) or 0) > 0
		if hasNavCache and not hasLooseMod then
			bspPath = ""
		else
			bspPath = RN.ResolveBspPath(map)
		end
	end

	RN._Ready = false
	RN._ActiveMap = map
	RN._SyncedObstacles = {}
	RN._SyncedBlockVolumes = {}
	RN._SyncedDoors = {}
	RN._CachedDoors = nil
	return mod.LoadMapAsync(map, bspPath, cachePath) == true
end

---Non-blocking main-thread poll for worker completion events.
---@return table|nil event
function RN.Poll()
	local mod = RN._Module
	if not mod or not mod.Poll then return nil end
	local ev = mod.Poll()
	if not ev then return nil end
	if ev.type == "ready" then
		RN._Ready = true
		local evKey = sanitizeMapName(ev.map)
		local tempRel = RN._TempBspCacheByMap and RN._TempBspCacheByMap[evKey]
		if tempRel and file and file.Delete then
			file.Delete(tempRel)
			RN._TempBspCacheByMap[evKey] = nil
		end
		RN.SyncBlockVolumes()
		RN.SyncOpenDoorObstacles()
		if D3bot.DebugAI then
			print(string.format(
				"[D3bot RecastNav] Ready map=%s tiles=%d polys=%d buildMs=%.1f fromCache=%s",
				tostring(ev.map), tonumber(ev.tiles) or 0, tonumber(ev.polys) or 0,
				tonumber(ev.buildMs) or 0, tostring(ev.fromCache)
			))
		end
	elseif ev.type == "error" then
		RN._Ready = false
		local evKey = sanitizeMapName(ev.map)
		local tempRel = RN._TempBspCacheByMap and RN._TempBspCacheByMap[evKey]
		if tempRel and file and file.Delete then
			file.Delete(tempRel)
			RN._TempBspCacheByMap[evKey] = nil
		end
		RN._LoadError = tostring(ev.error or "unknown error")
		if D3bot.DebugAI then
			print("[D3bot RecastNav] Fallback to Phase 1 nav: " .. RN._LoadError)
		end
	end
	return ev
end

---Query nearest walkable point on Recast navmesh.
---@param pos GVector
---@return GVector|nil point
---@return number|nil polyRef
function RN.FindNearestPoint(pos, extX, extY, extZ)
	if not RN.IsActive() or not pos then return nil, nil end
	local ok, nx, ny, nz, ref = RN._Module.FindNearestPoint(
		pos.x, pos.y, pos.z,
		extX or 128, extY or 128, extZ or 192
	)
	if not ok then return nil, nil end
	return Vector(nx, ny, nz), ref
end

---Find a 3D straight-path waypoint chain wrapped as polymorphic DEbot nav nodes.
---@param startPos GVector
---@param endPos GVector
---@param maxPoints number|nil
---@return table|nil nodes
---@return boolean isPartial
function RN.FindPathNodes(startPos, endPos, maxPoints)
	if not RN.IsActive() or not startPos or not endPos then return nil, false end
	local raw, isPartial = RN._Module.FindPath(startPos.x, startPos.y, startPos.z, endPos.x, endPos.y, endPos.z, maxPoints or 64)
	if not raw or #raw == 0 then return nil, false end

	local nodes = {}
	for i = 1, #raw do
		local pt = raw[i]
		nodes[i] = RN.MakeWaypointNode(pt[1], pt[2], pt[3], i)
	end
	return nodes, (isPartial == true)
end

---Sync live nailed barricades from WorldCache into DetourTileCache as dynamic OBB obstacles.
---Zero ents.GetAll(); runs at low frequency (every 1.5s) and batches changes to the worker thread.
function RN.SyncBarricadeObstacles()
	if not RN.IsActive() or D3bot.RecastSyncBarricades == false then return end
	local mod = RN._Module
	if not mod or not mod.AddObstacle or not mod.RemoveObstacle then return end
	local wc = D3bot.WorldCache
	local barricades = wc and wc.GetBarricades and wc.GetBarricades()
	if not barricades then return end

	local seen = {}
	local limit = math.min(#barricades, 128)
	for i = 1, limit do
		local ent = barricades[i]
		if IsValid(ent) and ent.EntIndex and ent.OBBCenter and ent.OBBMins and ent.OBBMaxs then
			local id = ent:EntIndex()
			seen[id] = true
			local center = ent:LocalToWorld(ent:OBBCenter())
			local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
			local hx = mathAbs(maxs.x - mins.x) * 0.5
			local hy = mathAbs(maxs.y - mins.y) * 0.5
			local hz = mathAbs(maxs.z - mins.z) * 0.5
			local ang = ent.GetAngles and ent:GetAngles() or nil
			local yaw = ang and (ang.y or ang.yaw or 0) or 0

			-- Quantize pose signature so stationary props trigger ZERO tile rebuilds
			local sig = string.format("%d:%d:%d:%d:%d:%d:%d",
				mathFloor(center.x * 0.25), mathFloor(center.y * 0.25), mathFloor(center.z * 0.25),
				mathFloor(hx * 0.5), mathFloor(hy * 0.5), mathFloor(hz * 0.5),
				mathFloor(yaw * 0.2)
			)
			if RN._SyncedObstacles[id] ~= sig then
				RN._SyncedObstacles[id] = sig
				mod.AddObstacle(id, center.x, center.y, center.z, hx, hy, hz, yaw)
			end
		end
	end

	-- Remove destroyed/unnailed barricades from DetourTileCache
	for id in pairs(RN._SyncedObstacles) do
		if not seen[id] then
			RN._SyncedObstacles[id] = nil
			mod.RemoveObstacle(id)
		end
	end

	RN.SyncOpenDoorObstacles()
end

---Collect rotating map doors once per map/round (zero ents.GetAll()).
function RN.RefreshDoorCache(forceList)
	if forceList then
		RN._CachedDoors = forceList
		return forceList
	end
	local list = {}
	if ents and ents.FindByClass then
		for _, cls in ipairs({ "prop_door_rotating", "func_door_rotating" }) do
			local found = ents.FindByClass(cls)
			if found then
				for i = 1, #found do
					list[#list + 1] = found[i]
				end
			end
		end
	end
	RN._CachedDoors = list
	return list
end

---Sync OPEN/OPENING rotating door leaves into DetourTileCache as oriented OBB obstacles.
---Closed unnailed doors are NOT added (so Recast routes through closed doors and bots press E);
---open door leaves jutting into corridors/porches ARE carved out so bots route cleanly around them
---instead of walking straight into the V-pocket behind an open door panel!
---@return number activeOpenDoors
function RN.SyncOpenDoorObstacles()
	if not RN.IsActive() then return 0 end
	local mod = RN._Module
	if not mod or not mod.AddObstacle or not mod.RemoveObstacle then return 0 end

	local doors = RN._CachedDoors
	if not doors then
		doors = RN.RefreshDoorCache()
	end

	local seen = {}
	local count = 0
	local offset = RN.DOOR_OBSTACLE_ID_OFFSET or 200000

	for i = 1, #doors do
		local ent = doors[i]
		if IsValid(ent) and ent.EntIndex and ent.OBBCenter and ent.OBBMins and ent.OBBMaxs then
			local nailed = (ent.IsNailed and ent:IsNailed()) or (ent.GetNumNails and ent:GetNumNails() > 0)
			local rawState = ent.GetInternalVariable and ent:GetInternalVariable("m_eDoorState") or nil
			local state = rawState ~= nil and tonumber(rawState) or 0
			-- Source m_eDoorState: 0=CLOSED, 1=OPENING, 2=OPEN, 3=CLOSING
			-- Only carve FULLY OPEN (state == 2) leaves so mid-swing (state == 1) doors never seal the doorway!
			if not nailed and state == 2 then
				local obsId = offset + ent:EntIndex()
				seen[obsId] = true
				count = count + 1

				local center = ent:LocalToWorld(ent:OBBCenter())
				local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
				local hx = mathAbs(maxs.x - mins.x) * 0.5
				local hy = mathAbs(maxs.y - mins.y) * 0.5
				local hz = mathAbs(maxs.z - mins.z) * 0.5
				local ang = ent.GetAngles and ent:GetAngles() or nil
				local yaw = ang and (ang.y or ang.yaw or 0) or 0

				-- Trim 12u off the hinge side so the carved open door leaf NEVER pinches
				-- the doorway threshold (already eroded by agentRadius=12), while still carving
				-- the outer open leaf cleanly so Recast detours around the door panel!
				local hinge = ent.GetPos and ent:GetPos() or nil
				if hinge then
					local tx, ty = center.x - hinge.x, center.y - hinge.y
					local tLen = math.sqrt(tx * tx + ty * ty)
					if tLen > 4 then
						local longIsY = hy >= hx
						local longHalf = longIsY and hy or hx
						local halfTrim = math.min(6, math.max(0, longHalf - 8))
						if halfTrim > 0 then
							center = Vector(
								center.x + (tx / tLen) * halfTrim,
								center.y + (ty / tLen) * halfTrim,
								center.z
							)
							if longIsY then
								hy = hy - halfTrim
								hx = math.min(hx, 4)
							else
								hx = hx - halfTrim
								hy = math.min(hy, 4)
							end
						end
					end
				end

				-- Quantize pose so stationary open doors trigger ZERO tile rebuilds
				local sig = string.format("%d:%d:%d:%d:%d:%d:%d",
					mathFloor(center.x * 0.25), mathFloor(center.y * 0.25), mathFloor(center.z * 0.25),
					mathFloor(hx * 0.5), mathFloor(hy * 0.5), mathFloor(hz * 0.5),
					mathFloor(yaw * 0.2)
				)
				if RN._SyncedDoors[obsId] ~= sig then
					RN._SyncedDoors[obsId] = sig
					mod.AddObstacle(obsId, center.x, center.y, center.z, hx, hy, hz, yaw)
				end
			end
		end
	end

	for obsId in pairs(RN._SyncedDoors) do
		if not seen[obsId] then
			RN._SyncedDoors[obsId] = nil
			mod.RemoveObstacle(obsId)
		end
	end

	return count
end

---Sync manual D3botNav `Volume = "BlockAll"` boxes into Recast DetourTileCache as negative-ID obstacles.
---Called on Recast ready, on `d3bot_nav_publish` (`PublishDraftToLive`), and after round reset.
---@return number activeCount
function RN.SyncBlockVolumes()
	if not RN.IsActive() then return 0 end
	local mod = RN._Module
	if not mod or not mod.AddObstacle or not mod.RemoveObstacle then return 0 end

	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh() or nil
	local vols = liveMesh and liveMesh.VolumeNodes or nil
	local seen = {}
	local count = 0

	if vols then
		local fallbackSeq = 0
		for node, volType in pairs(vols) do
			if volType == "BlockAll" and node and node.Params then
				local p = node.Params
				local numId = tonumber(node.Id)
				if not numId then
					fallbackSeq = fallbackSeq + 1
					numId = 100000 + fallbackSeq
				end
				-- Negative IDs keep static editor BlockAll volumes strictly disjoint from entity EntIndex() barricades
				local obsId = -math.abs(mathFloor(numId))
				if obsId == 0 then obsId = -99999 end
				seen[obsId] = true
				count = count + 1

				local nodeZ = node.PosZ or (node.Pos and node.Pos.z) or 0
				local zMin = tonumber(p.VolumeZMin) or (nodeZ - 16)
				local zMax = tonumber(p.VolumeZMax) or (nodeZ + 96)
				local cz = (zMin + zMax) * 0.5
				local hz = math.max(16, mathAbs(zMax - zMin) * 0.5)

				local cx, cy, hx, hy
				if node.HasArea and p.AreaXMin and p.AreaXMax and p.AreaYMin and p.AreaYMax then
					cx = (p.AreaXMin + p.AreaXMax) * 0.5
					cy = (p.AreaYMin + p.AreaYMax) * 0.5
					hx = math.max(8, mathAbs(p.AreaXMax - p.AreaXMin) * 0.5)
					hy = math.max(8, mathAbs(p.AreaYMax - p.AreaYMin) * 0.5)
				else
					cx = node.PosX or (node.Pos and node.Pos.x) or 0
					cy = node.PosY or (node.Pos and node.Pos.y) or 0
					hx = 32
					hy = 32
				end

				local sig = string.format("%d:%d:%d:%d:%d:%d",
					mathFloor(cx), mathFloor(cy), mathFloor(cz),
					mathFloor(hx), mathFloor(hy), mathFloor(hz)
				)
				if RN._SyncedBlockVolumes[obsId] ~= sig then
					RN._SyncedBlockVolumes[obsId] = sig
					mod.AddObstacle(obsId, cx, cy, cz, hx, hy, hz, 0)
				end
			end
		end
	end

	for obsId in pairs(RN._SyncedBlockVolumes) do
		if not seen[obsId] then
			RN._SyncedBlockVolumes[obsId] = nil
			mod.RemoveObstacle(obsId)
		end
	end

	-- Push an immediate visual refresh to any active viewmesh/editmesh/draw viewers
	for _, cfg in pairs(RN._DrawSubscribers) do
		cfg.nextSend = 0
	end
	return count
end

---Subscribe or unsubscribe an admin/editor to the hybrid Recast + live-bot-path 3D overlay.
---Automatically called by `2_mapnavmeshui_sv.lua` on viewmesh / editmesh / hidemesh.
---@param pl GPlayer
---@param enabled boolean
---@param radius number|nil
---@param maxTris number|nil
---@param source string|nil "navui" | "manual"
function RN.SetDrawSubscription(pl, enabled, radius, maxTris, source)
	if not IsValid(pl) then return end
	if not enabled then
		RN._DrawSubscribers[pl] = nil
		RN._DebugPathPairs[pl] = nil
		RN.SendDebugOverlayTo(pl, false, 900, 0)
		return
	end
	local r = math.Clamp(tonumber(radius) or 1200, 128, 3000)
	local m = math.Clamp(tonumber(maxTris) or 420, 32, 1024)
	RN._DrawSubscribers[pl] = {
		radius = r,
		maxTris = m,
		source = source or "navui",
		nextSend = CurTime() + RN.DRAW_STREAM_INTERVAL,
	}
	RN.SendDebugOverlayTo(pl, true, r, m)
end

---Register or clear a live hybrid debug path between two entities (used by `!d3bot debugpath`).
---@param pl GPlayer
---@param entA GEntity|nil
---@param entB GEntity|nil
function RN.SetDebugPathPair(pl, entA, entB)
	if not IsValid(pl) then return end
	if IsValid(entA) and IsValid(entB) then
		RN._DebugPathPairs[pl] = { a = entA, b = entB }
		if RN._DrawSubscribers[pl] then
			RN._DrawSubscribers[pl].nextSend = 0
		end
	else
		RN._DebugPathPairs[pl] = nil
	end
end

local function collectLiveBotPathsNear(viewerPos, radius)
	local paths = {}
	if not viewerPos then return paths end
	local rSqr = (radius + 256) * (radius + 256)
	local nav = D3bot.NavGraph
	local bots = (D3bot.GetBots and D3bot.GetBots()) or (player and player.GetBots and player.GetBots()) or {}
	for i = 1, #bots do
		if #paths >= 16 then break end
		local bot = bots[i]
		if IsValid(bot) and bot.Alive and bot:Alive() and bot.D3bot_Mem then
			local mem = bot.D3bot_Mem
			local bPos = bot:GetPos()
			if bPos and bPos:DistToSqr(viewerPos) <= rSqr and (mem.NextNodeOrNil or mem.NodeOrNil) then
				local pts = { bPos }
				local isRecast = false
				if mem.NextNodeOrNil then
					if mem.NextNodeOrNil.Type == "recast_node" then isRecast = true end
					local p = (nav and nav.GetNodePos and nav.GetNodePos(mem.NextNodeOrNil)) or mem.NextNodeOrNil.Pos
					if p then pts[#pts + 1] = p end
				elseif mem.NodeOrNil and mem.NodeOrNil.Type == "recast_node" then
					isRecast = true
				end
				local rem = mem.RemainingNodes
				if rem then
					for j = 1, math.min(#rem, 10) do
						local n = rem[j]
						if n then
							if n.Type == "recast_node" then isRecast = true end
							local p = (nav and nav.GetNodePos and nav.GetNodePos(n)) or n.Pos
							if p then pts[#pts + 1] = p end
						end
					end
				end
				if #pts >= 2 then
					paths[#paths + 1] = {
						isRecast = isRecast,
						isDebug = false,
						pts = pts,
					}
				end
			end
		end
	end
	return paths
end

---Query walkable Recast triangles near `pos` for 3D debug rendering.
---@param pos GVector
---@param radius number|nil
---@param maxTris number|nil
---@return table tris
function RN.GetDebugTris(pos, radius, maxTris)
	if not RN.IsActive() or not pos or not RN._Module or not RN._Module.GetDebugTris then
		return {}
	end
	return RN._Module.GetDebugTris(pos.x, pos.y, pos.z, radius or 900, maxTris or 320) or {}
end

local function getOverlayNetName()
	return (D3bot.NetMsg and D3bot.NetMsg.RECAST_OVERLAY)
		or (NET_MSG and NET_MSG.D3BOT_RECAST_OVERLAY)
		or "D3bot Recast Overlay"
end

local function clampInt16(v)
	local n = mathFloor((tonumber(v) or 0) + 0.5)
	if n < -32768 then return -32768 end
	if n > 32767 then return 32767 end
	return n
end

---Send a compact 3D Recast triangle + live bot path snapshot to one subscribed admin/editor client.
---@param pl GPlayer
---@param enabled boolean
---@param radius number
---@param maxTris number
function RN.SendDebugOverlayTo(pl, enabled, radius, maxTris)
	if not IsValid(pl) or not (net and net.Start) then return end
	local viewerPos = pl:GetPos()
	local tris = enabled and RN.GetDebugTris(viewerPos, radius, maxTris) or {}
	local count = math.min(#tris, 1024)

	local paths = enabled and collectLiveBotPathsNear(viewerPos, radius or 1200) or {}
	-- Include optional `!d3bot debugpath` hybrid probe line if active
	local dbgPair = enabled and RN._DebugPathPairs[pl] or nil
	if dbgPair and IsValid(dbgPair.a) and IsValid(dbgPair.b) and RN.IsActive() then
		local rNodes, isPartial = RN.FindPathNodes(dbgPair.a:GetPos(), dbgPair.b:GetPos(), 24)
		if rNodes and #rNodes >= 2 and not isPartial then
			local pts = {}
			for i = 1, math.min(#rNodes, 12) do
				pts[i] = rNodes[i].Pos
			end
			paths[#paths + 1] = { isRecast = true, isDebug = true, pts = pts }
		end
	end

	local pathCount = math.min(#paths, 20)

	net.Start(getOverlayNetName(), true)
		net.WriteBool(enabled == true)
		net.WriteUInt(math.Clamp(mathFloor(radius or 1200), 64, 4095), 12)
		net.WriteUInt(count, 11)
		for i = 1, count do
			local t = tris[i]
			net.WriteInt(clampInt16(t[1]), 16)
			net.WriteInt(clampInt16(t[2]), 16)
			net.WriteInt(clampInt16(t[3]), 16)
			net.WriteInt(clampInt16(t[4]), 16)
			net.WriteInt(clampInt16(t[5]), 16)
			net.WriteInt(clampInt16(t[6]), 16)
			net.WriteInt(clampInt16(t[7]), 16)
			net.WriteInt(clampInt16(t[8]), 16)
			net.WriteInt(clampInt16(t[9]), 16)
		end
		net.WriteUInt(pathCount, 5)
		for i = 1, pathCount do
			local entry = paths[i]
			local pts = entry.pts
			local nPts = math.min(#pts, 12)
			net.WriteBool(entry.isRecast == true)
			net.WriteBool(entry.isDebug == true)
			net.WriteUInt(nPts, 4)
			for j = 1, nPts do
				local p = pts[j]
				net.WriteInt(clampInt16(p.x), 16)
				net.WriteInt(clampInt16(p.y), 16)
				net.WriteInt(clampInt16(p.z), 16)
			end
		end
	net.Send(pl)
end

---Format diagnostic status string for server console.
---@return string
function RN.DebugStatus()
	local mod = RN._Module
	if not mod then
		return "[RecastNav] unavailable (" .. tostring(RN._LoadError or "not loaded") .. ") -> using Phase 1 fallback"
	end
	local st = mod.GetState and mod.GetState() or {}
	return string.format(
		"[RecastNav] ver=%s enabled=%s status=%s map=%s tiles=%d polys=%d mem=%.2fMB buildMs=%.1f fromCache=%s obstacles=%d err=%s",
		tostring(mod.Version and mod.Version() or "?"),
		tostring(D3bot.UseRecastNav ~= false),
		tostring(st.status or "?"),
		tostring(st.map or ""),
		tonumber(st.tiles) or 0,
		tonumber(st.polys) or 0,
		(tonumber(st.memBytes) or 0) / (1024 * 1024),
		tonumber(st.buildMs) or 0,
		tostring(st.fromCache),
		tonumber(st.obstacles) or 0,
		tostring(st.error or "")
	)
end

--------------------------------------------------------------------------------
-- Server Hooks & Admin Console Commands
--------------------------------------------------------------------------------
if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_RecastNav_"

	hook.Add("InitPostEntity", hookPrefix .. "Init", function()
		if D3bot.UseRecastNav ~= false then
			RN.LoadMapAsync()
		end
	end)

	hook.Add("Think", hookPrefix .. "Poll", function()
		if not RN._Module then return end
		RN.Poll()
		if RN.IsActive() then
			local now = CurTime()
			if D3bot.RecastSyncBarricades ~= false and now >= RN._NextObstacleSync then
				RN._NextObstacleSync = now + RN.OBSTACLE_SYNC_INTERVAL
				RN.SyncBarricadeObstacles()
			end
			if next(RN._DrawSubscribers) ~= nil then
				for pl, cfg in pairs(RN._DrawSubscribers) do
					if not IsValid(pl) then
						RN._DrawSubscribers[pl] = nil
					elseif now >= (cfg.nextSend or 0) then
						cfg.nextSend = now + RN.DRAW_STREAM_INTERVAL
						RN.SendDebugOverlayTo(pl, true, cfg.radius, cfg.maxTris)
					end
				end
			end
		end
	end)

	hook.Add("EntityRemoved", hookPrefix .. "DoorRemovedCleanup", function(ent)
		if not RN._Module or not RN._Module.RemoveObstacle then return end
		if not ent or not ent.EntIndex then return end
		local obsId = (RN.DOOR_OBSTACLE_ID_OFFSET or 200000) + ent:EntIndex()
		if RN._SyncedDoors and RN._SyncedDoors[obsId] then
			RN._SyncedDoors[obsId] = nil
			RN._Module.RemoveObstacle(obsId)
		end
	end)

	hook.Add("PlayerDisconnected", hookPrefix .. "CleanDrawSub", function(pl)
		RN._DrawSubscribers[pl] = nil
		RN._DebugPathPairs[pl] = nil
	end)

	hook.Add("PreRestartRound", hookPrefix .. "RoundClearObstacles", function()
		if RN._Module and RN._Module.ClearObstacles then
			RN._Module.ClearObstacles()
			RN._SyncedObstacles = {}
			RN._SyncedBlockVolumes = {}
			RN._SyncedDoors = {}
			RN._CachedDoors = nil
			RN.SyncBlockVolumes()
			RN.SyncOpenDoorObstacles()
		end
	end)

	hook.Add("ShutDown", hookPrefix .. "Shutdown", function()
		if RN._Module and RN._Module.Shutdown then
			RN._Module.Shutdown()
		end
		RN._Ready = false
	end)
end

if concommand and concommand.Add then
	local function reply(pl, msg)
		print(msg)
		if IsValid(pl) and pl.PrintMessage then
			pl:PrintMessage(HUD_PRINTCONSOLE, msg .. "\n")
		end
	end

	concommand.Add("d3bot_recast_status", function(pl)
		if IsValid(pl) and not pl:IsAdmin() then return end
		reply(pl, RN.DebugStatus())
	end)

	concommand.Add("d3bot_recast_reload", function(pl)
		if IsValid(pl) and not pl:IsAdmin() then return end
		local ok = RN.LoadMapAsync()
		reply(pl, "[RecastNav] LoadMapAsync queued=" .. tostring(ok) .. " (" .. RN.DebugStatus() .. ")")
	end)

	concommand.Add("d3bot_recast_draw", function(pl, _, args)
		if not IsValid(pl) then
			print("[RecastNav] d3bot_recast_draw must be invoked by an in-game admin client.")
			return
		end
		if not pl:IsAdmin() then return end

		local cur = RN._DrawSubscribers[pl]
		local enable
		if args and args[1] ~= nil then
			enable = (tonumber(args[1]) or 0) ~= 0
		else
			enable = (cur == nil)
		end

		if not enable then
			RN.SetDrawSubscription(pl, false, 900, 0, "manual")
			reply(pl, "[RecastNav] 3D 混合导航可视化已关闭。")
			return
		end

		if not RN.IsActive() then
			reply(pl, "[RecastNav] 原生 Recast 导航尚未就绪：" .. RN.DebugStatus())
			return
		end

		local radius = math.Clamp(tonumber(args and args[2]) or 1200, 128, 3000)
		local maxTris = math.Clamp(tonumber(args and args[3]) or 420, 32, 1024)
		RN.SetDrawSubscription(pl, true, radius, maxTris, "manual")
		reply(pl, string.format("[RecastNav] 3D 混合导航可视化已开启（半径=%du，上限=%d三角面，含实时机器人路径）。输入 d3bot_recast_draw 0 关闭。", radius, maxTris))
	end)
end
