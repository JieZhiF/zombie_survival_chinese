-- ============================================================================
-- sv_context_steering.lua — DEbot 8-Slot Context Steering (Andrew Fray)
-- Phase 1 Local Reactive Locomotion:
--   - Precomputed 8-direction Interest Map & Danger Map (zero per-tick table allocs)
--   - Separates local obstacle walls, BlockAll Volumes, and teammate crowding
--   - Never steers away from openable doors or locked attackable barricades
--   - Smooth neighbor-slot interpolation avoids robotic 45-degree snapping
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.ContextSteering = D3bot.ContextSteering or {}
local CS = D3bot.ContextSteering

local mathSqrt = math.sqrt
local mathMax = math.max
local mathMin = math.min

local INV_SQRT2 = 0.7071067811865475

-- 8 unit world-XY direction slots (0, 45, 90, 135, 180, 225, 270, 315 degrees)
local SLOT_COUNT = 8
local SLOT_X = { 1, INV_SQRT2, 0, -INV_SQRT2, -1, -INV_SQRT2, 0, INV_SQRT2 }
local SLOT_Y = { 0, INV_SQRT2, 1, INV_SQRT2, 0, -INV_SQRT2, -1, -INV_SQRT2 }
CS.SLOT_COUNT = SLOT_COUNT
CS.SLOT_X = SLOT_X
CS.SLOT_Y = SLOT_Y

local PROBE_DIST = 44
local PROBE_Z_OFFSET = 26
local DANGER_MASK_THRESHOLD = 0.85
local DANGER_ACTIVATE_THRESHOLD = 0.15
local TEAMMATE_SEP_RADIUS = 44
local TEAMMATE_SEP_RADIUS_SQR = TEAMMATE_SEP_RADIUS * TEAMMATE_SEP_RADIUS

local scratchVolFlags = {}
local scratchNet = { 0, 0, 0, 0, 0, 0, 0, 0 }

---Pure mathematical resolution of Interest & Danger 8-slot maps (Andrew Fray Context Steering).
---Masks blocked slots (danger >= 0.85), picks best net slot, and smoothly blends immediate neighbors.
---@param interest table Array[8] in [0, 1]
---@param danger table Array[8] in [0, 1]
---@return number dirX
---@return number dirY
---@return number bestScore
---@return integer bestSlot
function CS.ResolveMaps(interest, danger)
	local bestIdx = 1
	local bestNet = -1

	for i = 1, SLOT_COUNT do
		local d = danger[i] or 0
		local val = 0
		if d < DANGER_MASK_THRESHOLD then
			val = mathMax(0, (interest[i] or 0) - d * 0.85)
		end
		scratchNet[i] = val
		if val > bestNet then
			bestNet = val
			bestIdx = i
		end
	end

	if bestNet <= 0.001 then
		-- All forward slots heavily blocked: pick slot with minimum danger
		local minDanger = math.huge
		for i = 1, SLOT_COUNT do
			local d = danger[i] or 0
			if d < minDanger then
				minDanger = d
				bestIdx = i
			end
		end
		return SLOT_X[bestIdx], SLOT_Y[bestIdx], 0, bestIdx
	end

	-- Smooth sub-slot interpolation with immediate circular neighbors
	local prevIdx = (bestIdx == 1) and SLOT_COUNT or (bestIdx - 1)
	local nextIdx = (bestIdx == SLOT_COUNT) and 1 or (bestIdx + 1)

	local wBest = scratchNet[bestIdx]
	local wPrev = scratchNet[prevIdx] * 0.55
	local wNext = scratchNet[nextIdx] * 0.55

	local sx = SLOT_X[bestIdx] * wBest + SLOT_X[prevIdx] * wPrev + SLOT_X[nextIdx] * wNext
	local sy = SLOT_Y[bestIdx] * wBest + SLOT_Y[prevIdx] * wPrev + SLOT_Y[nextIdx] * wNext
	local len = mathSqrt(sx * sx + sy * sy)
	if len > 1e-5 then
		return sx / len, sy / len, bestNet, bestIdx
	end
	return SLOT_X[bestIdx], SLOT_Y[bestIdx], bestNet, bestIdx
end

local function getOrCreateState(mem)
	local st = mem._CtxSteer
	if not st then
		st = {
			interest = { 0, 0, 0, 0, 0, 0, 0, 0 },
			danger = { 0, 0, 0, 0, 0, 0, 0, 0 },
			nextEval = 0,
			active = false,
			steerX = 0,
			steerY = 0,
		}
		mem._CtxSteer = st
	end
	return st
end

local cachedFilterTick = -1
local cachedFilterPlayers = {}
local function getRayFilter(bot)
	local tick = (engine and engine.TickCount and engine.TickCount()) or math.floor((CurTime and CurTime() or 0) * 66)
	if tick ~= cachedFilterTick then
		cachedFilterTick = tick
		cachedFilterPlayers = (player and player.GetAll and player.GetAll()) or {}
	end
	return #cachedFilterPlayers > 0 and cachedFilterPlayers or bot
end

---Computes a smoothed Context Steering horizontal unit vector (steerX, steerY) for `bot`.
---Fast-paths cleanly (returns false) when no local danger exists so open-space movement has zero drift.
---@param bot GPlayer
---@param mem table
---@param desiredX number Normalized world desired X
---@param desiredY number Normalized world desired Y
---@param facesHindrance boolean
---@param flankSign number|nil -1, 0, or +1 gentle flank preference
---@return boolean active
---@return number steerX
---@return number steerY
function CS.ComputeSteer(bot, mem, desiredX, desiredY, facesHindrance, flankSign)
	if not bot or not mem then return false, desiredX, desiredY end
	local st = getOrCreateState(mem)
	local now = CurTime and CurTime() or 0

	-- Throttled recomputation (0.12s normal, 0.05s when hindered) for minimal CPU overhead on 24+ bots
	local minInterval = facesHindrance and 0.05 or 0.12
	if now < st.nextEval then
		if st.active then
			return true, st.steerX, st.steerY
		end
		return false, desiredX, desiredY
	end
	st.nextEval = now + minInterval

	local interest = st.interest
	local danger = st.danger
	local fSign = flankSign or 0
	-- Perpendicular vector for subtle flank bias
	local perpX, perpY = -desiredY * fSign, desiredX * fSign

	for i = 1, SLOT_COUNT do
		local dot = SLOT_X[i] * desiredX + SLOT_Y[i] * desiredY
		local flankDot = (fSign ~= 0) and (SLOT_X[i] * perpX + SLOT_Y[i] * perpY) or 0
		-- Map dot [-1, 1] -> interest [0, 1], with mild preference for forward hemisphere
		local val = mathMax(0, dot * 0.85 + 0.15 + flankDot * 0.22)
		interest[i] = mathMin(1, val)
		danger[i] = 0
	end

	local botPos = bot:GetPos()
	local maxDanger = 0

	-- 1. Forward-hemisphere solid obstacle probes (skips doors & breakable barricades!)
	if util and util.TraceLine and Vector then
		local startPos = Vector(botPos.x, botPos.y, botPos.z + PROBE_Z_OFFSET)
		local filter = getRayFilter(bot)
		local isBreakable = D3bot.Basics and D3bot.Basics.IsBreakableObstacle
		local mask = MASK_PLAYERSOLID or 33636363

		for i = 1, SLOT_COUNT do
			local dot = SLOT_X[i] * desiredX + SLOT_Y[i] * desiredY
			-- Only raycast forward & side slots (5 of 8 rays max)
			if dot >= -0.05 then
				local endPos = Vector(startPos.x + SLOT_X[i] * PROBE_DIST, startPos.y + SLOT_Y[i] * PROBE_DIST, startPos.z)
				local tr = util.TraceLine({
					start = startPos,
					endpos = endPos,
					filter = filter,
					mask = mask,
				})
				if tr and tr.Hit then
					local ent = tr.Entity
					local ignoreHit = (not tr.HitWorld) and IsValid(ent) and isBreakable and isBreakable(ent)
					if not ignoreHit then
						local frac = tr.Fraction or 0.5
						local d = mathMin(1, mathMax(0.25, 1.0 - frac * 0.75))
						if d > danger[i] then danger[i] = d end
						if d > maxDanger then maxDanger = d end
					end
				end
			end
		end
	end

	-- 2. BlockAll Volume repulsion (zero-cost when map has no Volumes)
	local nav = D3bot.NavGraph
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if liveMesh and liveMesh.VolumeNodes and next(liveMesh.VolumeNodes) ~= nil and nav and nav.GetVolumeFlagsAt then
		for i = 1, SLOT_COUNT do
			if interest[i] > 0.2 then
				local probePt = Vector(botPos.x + SLOT_X[i] * 36, botPos.y + SLOT_Y[i] * 36, botPos.z)
				local vFlags = nav.GetVolumeFlagsAt(probePt, scratchVolFlags)
				if vFlags and vFlags.BlockAll then
					danger[i] = 1.0
					maxDanger = 1.0
				end
			end
		end
	end

	-- 3. Teammate crowd separation (prevents doorway conga-line stacking among 24+ zombies)
	local wc = D3bot.WorldCache
	local players = wc and wc.GetPlayers and wc.GetPlayers()
	if players and #players > 1 then
		local myTeam = bot.Team and bot:Team() or TEAM_UNDEAD
		local px, py, pz = botPos.x, botPos.y, botPos.z
		for pIdx = 1, #players do
			local other = players[pIdx]
			if other ~= bot and IsValid(other) and other.Team and other:Team() == myTeam and other.Alive and other:Alive() then
				local oPos = other:GetPos()
				local dx = oPos.x - px
				local dy = oPos.y - py
				local dz = oPos.z - pz
				if dz > -48 and dz < 48 then
					local d2 = dx * dx + dy * dy
					if d2 > 1 and d2 < TEAMMATE_SEP_RADIUS_SQR then
						local dist = mathSqrt(d2)
						local nx, ny = dx / dist, dy / dist
						local crowdStrength = (dist <= 32) and 0.92 or ((1 - dist / TEAMMATE_SEP_RADIUS) * 0.85)
						for i = 1, SLOT_COUNT do
							local align = SLOT_X[i] * nx + SLOT_Y[i] * ny
							if align > 0.35 then
								local d = mathMin(1.0, align * crowdStrength)
								if d > danger[i] then danger[i] = d end
								if d > maxDanger then maxDanger = d end
							end
						end
					end
				end
			end
		end
	end

	-- Fast path: open space with negligible danger keeps exact original heading
	if maxDanger < DANGER_ACTIVATE_THRESHOLD then
		st.active = false
		return false, desiredX, desiredY
	end

	local sx, sy = CS.ResolveMaps(interest, danger)
	st.active = true
	st.steerX = sx
	st.steerY = sy
	return true, sx, sy
end
