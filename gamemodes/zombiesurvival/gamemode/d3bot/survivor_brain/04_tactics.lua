--[[
    幸存者决策脑子模块 04：空间安全、路障站位、闪避、手雷与撤退锚点

    游戏内位置：由 `d3bot/sv_survivor_brain.lua` 按固定顺序装载
    文件位置：
        本文件    d3bot/survivor_brain/04_tactics.lua    空间安全、多路障分散、闪避/手雷/逃脱印记与清巢
        关联      d3bot/sv_survivor_brain.lua            门面与子模块装载器
                  d3bot/survivor_brain/05_think.lua      Think 中消费本模块的站位与战术辅助
    常改：
        闪避向量计算    SB.ComputeDodgeVector         投射物与毒气区，L213
        防线站位评分    SB.ScoreDefenseSpot           多路障站位区，L357
        安全撤退锚点    SB.ComputeSafeRetreatPoint    风筝撤退区，L528
    区域：
        1 毒气/分散/路障锚点  2 武器距离与手雷/闪避  3 逃脱印记与清巢  4 多路障分散与风筝撤退
]]

local SB = D3bot.SurvivorBrain
local _I = SB._Internal
local clamp01 = _I.clamp01
local mathMax = math.max
local mathSqrt = math.sqrt

-- 8. Spatial Safety, Barricade Inner-Side Anchor & Ally Spacing
--------------------------------------------------------------------------------

---Compute a small repulsive vector away from active gas clouds / poison hazards.
function SB.ComputeGasAvoidanceOffset(pos, gasList, radius)
	local r = radius or SB.GAS_AVOID_RADIUS
	local rSqr = r * r
	local ox, oy = 0, 0
	if not pos or not gasList or #gasList == 0 then
		return ox, oy
	end
	for i = 1, #gasList do
		local g = gasList[i]
		if IsValid(g) then
			local gp = g:GetPos()
			local dx = pos.x - gp.x
			local dy = pos.y - gp.y
			local d2 = dx * dx + dy * dy
			if d2 > 1 and d2 < rSqr then
				local d = mathSqrt(d2)
				local w = (1 - d / r) * 140
				ox = ox + (dx / d) * w
				oy = oy + (dy / d) * w
			end
		end
	end
	return ox, oy
end

---Compute gentle lateral separation so bots don't stack behind one doorway blocking gunfire.
function SB.ComputeAllySpreadOffset(bot, humans)
	local ox, oy = 0, 0
	if not IsValid(bot) or not humans or #humans <= 1 then
		return ox, oy
	end
	local bp = bot:GetPos()
	local minR, maxR = 36, 92
	local maxRSqr = maxR * maxR
	for i = 1, #humans do
		local other = humans[i]
		if other ~= bot and IsValid(other) and other.Alive and other:Alive() then
			local op = other:GetPos()
			local dx = bp.x - op.x
			local dy = bp.y - op.y
			local dz = bp.z - op.z
			if dz > -48 and dz < 48 then
				local d2 = dx * dx + dy * dy
				if d2 > 1 and d2 < maxRSqr then
					local d = mathSqrt(d2)
					local strength = (d < minR) and 85 or ((1 - d / maxR) * 55)
					ox = ox + (dx / d) * strength
					oy = oy + (dy / d) * strength
				end
			end
		end
	end
	return ox, oy
end

---Pick an inner/safe anchor point behind a barricade away from the nearest zombie threat.
function SB.ComputeSafeBarricadeSpot(cadePos, enemyPosOrNil, offsetDist)
	local dist = offsetDist or 110
	if not cadePos then return nil end
	if not enemyPosOrNil then
		return Vector(cadePos.x, cadePos.y, cadePos.z)
	end
	local dx = cadePos.x - enemyPosOrNil.x
	local dy = cadePos.y - enemyPosOrNil.y
	local len = mathSqrt(dx * dx + dy * dy)
	if len < 1 then
		return Vector(cadePos.x, cadePos.y, cadePos.z)
	end
	return Vector(cadePos.x + (dx / len) * dist, cadePos.y + (dy / len) * dist, cadePos.z)
end

--------------------------------------------------------------------------------
-- 8b. Phase 2: Weapon Mastery, Projectile/Pouncer Dodge & Sigil Escape
--------------------------------------------------------------------------------

---True when weapon is a scoped sniper rifle (`SWEP.Scoped = true`).
function SB.IsScopedSniper(wep, sweptable)
	if not IsValid(wep) then return false end
	if wep.Scoped == true then return true end
	if sweptable and sweptable.Scoped == true then return true end
	return false
end

---True when weapon is a multi-pellet shotgun (`NumShots >= 4`).
function SB.IsShotgun(wep, sweptable)
	if not IsValid(wep) then return false end
	local primary = (sweptable and sweptable.Primary) or wep.Primary or {}
	local numShots = tonumber(primary.NumShots) or 0
	return numShots >= 4
end

---Apply Phase 2 weapon-distance suitability multiplier (shotgun CQC bonus, sniper mid/long bonus).
function SB.GetWeaponRangeMultiplier(wep, sweptable, targetDist)
	local dist = targetDist or 400
	if SB.IsShotgun(wep, sweptable) then
		if dist <= 320 then return 1.38 end
		if dist <= 520 then return 1.05 end
		return 0.48
	end
	if SB.IsScopedSniper(wep, sweptable) then
		if dist >= 480 then return 1.32 end
		if dist <= 220 then return 0.55 end
		return 1.0
	end
	return 1.0
end

---Check if weapon is a usable thrown grenade (`weapon_zs_basethrown` base) with ammo remaining.
function SB.FindReadyGrenade(bot)
	if not IsValid(bot) or not bot.GetWeapons then return nil end
	local list = bot:GetWeapons()
	if not list then return nil end
	local now = CurTime and CurTime() or 0
	for i = 1, #list do
		local w = list[i]
		if IsValid(w) then
			local base = string.lower(tostring(w.Base or ""))
			if string.find(base, "basethrown", 1, true) then
				local ammoType = w.GetPrimaryAmmoType and w:GetPrimaryAmmoType() or -1
				local clip = mathMax(0, w.Clip1 and w:Clip1() or 0)
				local reserve = (ammoType and ammoType >= 0 and bot.GetAmmoCount) and mathMax(0, bot:GetAmmoCount(ammoType) or 0) or 0
				local ready = (not w.GetNextPrimaryFire) or ((w:GetNextPrimaryFire() or 0) <= now)
				if (clip + reserve) > 0 and ready then
					return w
				end
			end
		end
	end
	return nil
end

---Find a zombie cluster suitable for throwing a grenade (>= minCluster enemies within clusterRadius,
---centroid within [minDist, maxDist] so bot never blows itself up).
---@return Vector|nil aimPos
---@return integer clusterCount
function SB.FindGrenadeClusterTarget(botPos, enemies, minCluster, minDist, maxDist, clusterRadius)
	if not botPos or not enemies or #enemies < (minCluster or 3) then
		return nil, 0
	end
	local req = minCluster or 3
	local minD2 = (minDist or 240) ^ 2
	local maxD2 = (maxDist or 720) ^ 2
	local rad2 = (clusterRadius or 165) ^ 2

	local bestCount = 0
	local bestPos = nil

	for i = 1, #enemies do
		local e = enemies[i]
		if IsValid(e) then
			local ep = e:GetPos()
			local d2 = botPos:DistToSqr(ep)
			if d2 >= minD2 and d2 <= maxD2 then
				local cx, cy, cz, count = 0, 0, 0, 0
				for j = 1, #enemies do
					local o = enemies[j]
					if IsValid(o) then
						local op = o:GetPos()
						if ep:DistToSqr(op) <= rad2 then
							cx = cx + op.x
							cy = cy + op.y
							cz = cz + op.z
							count = count + 1
						end
					end
				end
				if count >= req and count > bestCount then
					bestCount = count
					-- Aim slightly above cluster centroid for parabolic lob
					bestPos = Vector(cx / count, cy / count, (cz / count) + 36)
				end
			end
		end
	end

	if bestPos then
		return bestPos, bestCount
	end
	return nil, 0
end

---Compute a lateral dodge unit vector (dx, dy) and urgency [0, 1] against incoming zombie
---projectiles, pouncing headcrabs/fast zombies, or charging chargers.
---@return number dodgeX
---@return number dodgeY
---@return number urgency
function SB.ComputeDodgeVector(bot, projectiles, enemies, gasList)
	if not IsValid(bot) then return 0, 0, 0 end
	local bp = bot:GetPos()
	local bestX, bestY, bestUrg = 0, 0, 0

	local function considerThreat(tx, ty, vx, vy, maxDist, maxTti, hitRadius)
		local speedSqr = vx * vx + vy * vy
		if speedSqr < 140 * 140 then return end
		local rx, ry = bp.x - tx, bp.y - ty
		local distSqr = rx * rx + ry * ry
		if distSqr > maxDist * maxDist or distSqr < 1 then return end
		local tti = (rx * vx + ry * vy) / speedSqr
		if tti <= 0 or tti > maxTti then return end
		-- Closest point of approach distance
		local cx = rx - vx * tti
		local cy = ry - vy * tti
		local cpaSqr = cx * cx + cy * cy
		if cpaSqr > hitRadius * hitRadius then return end

		local speed = mathSqrt(speedSqr)
		local dirX, dirY = vx / speed, vy / speed
		-- Perpendicular candidates: (-dirY, dirX) and (dirY, -dirX)
		local lx, ly = -dirY, dirX
		local rdx, rdy = dirY, -dirX
		-- Pick side aligned away from trajectory (or away from gas clouds)
		local dotSide = cx * lx + cy * ly
		local pickX, pickY = (dotSide >= 0) and lx or rdx, (dotSide >= 0) and ly or rdy
		if gasList and #gasList > 0 then
			local lPos = Vector(bp.x + lx * 80, bp.y + ly * 80, bp.z)
			local rPos = Vector(bp.x + rdx * 80, bp.y + rdy * 80, bp.z)
			local lgx, lgy = SB.ComputeGasAvoidanceOffset(lPos, gasList, SB.GAS_AVOID_RADIUS)
			local rgx, rgy = SB.ComputeGasAvoidanceOffset(rPos, gasList, SB.GAS_AVOID_RADIUS)
			local lPen = lgx * lgx + lgy * lgy
			local rPen = rgx * rgx + rgy * rgy
			if math.abs(lPen - rPen) > 400 then
				if lPen < rPen then
					pickX, pickY = lx, ly
				else
					pickX, pickY = rdx, rdy
				end
			end
		end
		local urg = clamp01(1 - (tti / maxTti)) * 0.7 + 0.3
		if urg > bestUrg then
			bestUrg = urg
			bestX, bestY = pickX, pickY
		end
	end

	-- 1. Incoming zombie projectiles (poison spit, ghoul flesh, bile, etc.)
	if projectiles then
		for i = 1, #projectiles do
			local p = projectiles[i]
			if IsValid(p) and p.GetPos and p.GetVelocity then
				local pp = p:GetPos()
				local pv = p:GetVelocity()
				if math.abs(pp.z - (bp.z + 36)) <= 96 then
					considerThreat(pp.x, pp.y, pv.x or 0, pv.y or 0, 560, 0.80, 68)
				end
			end
		end
	end

	-- 2. Incoming pouncing / charging zombies
	if enemies then
		local ct = D3bot.ClassTraits
		for i = 1, #enemies do
			local e = enemies[i]
			if IsValid(e) and e.GetPos and e.GetVelocity then
				local ev = e:GetVelocity()
				local hSpdSqr = (ev.x or 0) * (ev.x or 0) + (ev.y or 0) * (ev.y or 0)
				if hSpdSqr >= 280 * 280 then
					local isThreatMover = false
					if (ev.z or 0) > 65 then
						isThreatMover = true -- Airborne pounce
					elseif ct and ct.HasTrait then
						isThreatMover = ct.HasTrait(e, "charger_charge") or ct.HasTrait(e, "pounce")
					end
					if isThreatMover then
						local ep = e:GetPos()
						considerThreat(ep.x, ep.y, ev.x or 0, ev.y or 0, 360, 0.65, 62)
					end
				end
			end
		end
	end

	return bestX, bestY, bestUrg
end

---Check if bot can initiate a legitimate ZS sigil escape teleport (`prop_obj_sigil:Use`).
---Requires: >= 2 uncorrupted sigils, bot within 120u of one, and surrounded (>=2 close enemies)
---or low HP (<0.45) with immediate pressure. Returns { fromSigil, targetSigil } or nil.
function SB.FindEscapeSigil(bot, enemies, dangerousCount, hpFrac, sigils)
	if not IsValid(bot) or not sigils or #sigils < 2 then return nil end
	if not ((dangerousCount or 0) >= 2 or (hpFrac <= 0.45 and (dangerousCount or 0) >= 1)) then
		return nil
	end

	local bp = bot:GetPos()
	local fromSigil = nil
	local fromDistSqr = 120 * 120
	for i = 1, #sigils do
		local s = sigils[i]
		if IsValid(s) then
			local d2 = bp:DistToSqr(s:GetPos())
			if d2 <= fromDistSqr then
				fromDistSqr = d2
				fromSigil = s
			end
		end
	end
	if not IsValid(fromSigil) then return nil end

	local bestTarget, bestMinEnemyDistSqr = nil, -1
	for i = 1, #sigils do
		local s = sigils[i]
		if IsValid(s) and s ~= fromSigil then
			local sp = s:GetPos()
			local minED2 = math.huge
			if enemies and #enemies > 0 then
				for j = 1, #enemies do
					local e = enemies[j]
					if IsValid(e) then
						local d2 = sp:DistToSqr(e:GetPos())
						if d2 < minED2 then minED2 = d2 end
					end
				end
			end
			if minED2 > bestMinEnemyDistSqr then
				bestMinEnemyDistSqr = minED2
				bestTarget = s
			end
		end
	end

	if IsValid(bestTarget) then
		return { fromSigil = fromSigil, targetSigil = bestTarget }
	end
	return nil
end

---Score a candidate defense anchor position (prefers inner cade side, high ground,
---clear LOS, far from gas & zombie spawns).
function SB.ScoreDefenseSpot(pos, cadePos, nearestEnemyPos, gasList, zombieSpawns, hasLOS)
	if not pos then return -math.huge end
	local score = 0

	if hasLOS then
		score = score + 35
	end

	-- Slight high-ground preference relative to enemy or barricade
	if nearestEnemyPos then
		local dz = pos.z - nearestEnemyPos.z
		score = score + math.Clamp(dz * 0.15, -20, 30)
	end

	-- Penalize spots near gas clouds
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(pos, gasList, SB.GAS_AVOID_RADIUS)
		score = score - mathSqrt(gox * gox + goy * goy) * 0.6
	end

	-- Penalize standing right on top of zombie spawn points
	if zombieSpawns and #zombieSpawns > 0 then
		local minD2 = math.huge
		for i = 1, #zombieSpawns do
			local sp = zombieSpawns[i]
			if IsValid(sp) then
				local d2 = pos:DistToSqr(sp:GetPos())
				if d2 < minD2 then minD2 = d2 end
			end
		end
		if minD2 < 450 * 450 then
			score = score - (1 - mathSqrt(minD2) / 450) * 65
		end
	end

	-- Reward staying on the safe inner side of the barricade (away from enemy)
	if cadePos and nearestEnemyPos then
		local toEnemyX, toEnemyY = nearestEnemyPos.x - cadePos.x, nearestEnemyPos.y - cadePos.y
		local toSpotX, toSpotY = pos.x - cadePos.x, pos.y - cadePos.y
		local dot = toEnemyX * toSpotX + toEnemyY * toSpotY
		if dot < 0 then
			score = score + 28
		else
			score = score - 22
		end
	end

	return score
end

---无紧迫僵尸威胁时，查找射程内可见的敌方筑巢者巢穴（`prop_creepernest`）予以清除。
---@param bot Player
---@param nests table|nil
---@param canShootFn function|nil
---@param maxDist number|nil
---@return Entity|nil nest
function SB.FindVisibleCreeperNest(bot, nests, canShootFn, maxDist)
	if not IsValid(bot) or not nests or #nests == 0 then return nil end
	local bp = bot:GetPos()
	local limit = maxDist or 850
	local limitSqr = limit * limit
	local bestNest, bestScore = nil, -math.huge

	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) and not nest.Destroyed then
			local hp = (nest.GetNestHealth and nest:GetNestHealth()) or 1
			if hp > 0 then
				local d2 = bp:DistToSqr(nest:GetPos())
				if d2 <= limitSqr then
					local visible = (not canShootFn) or canShootFn(bot, nest)
					if visible then
						local built = nest.GetNestBuilt and nest:GetNestBuilt() == true
						local maxHp = (nest.GetNestMaxHealth and nest:GetNestMaxHealth()) or mathMax(hp, 1)
						local lowHpBonus = (maxHp > 0) and ((1 - clamp01(hp / maxHp)) * 25) or 0
						local score = (built and 60 or 40) + lowHpBonus - mathSqrt(d2) * 0.05
						if score > bestScore then
							bestScore = score
							bestNest = nest
						end
					end
				end
			end
		end
	end
	return bestNest
end

---将多名幸存者 Bot 分散到多处防线而非堆叠在同一路障后，综合距离、威胁、损毁、拥挤惩罚与粘滞奖励。
---@param bot Player
---@param botPos Vector
---@param barricades table|nil
---@param humans table|nil
---@param enemies table|nil
---@param maxDist number|nil
---@param prevCade Entity|nil
---@return Entity|nil cade
function SB.PickDefenseBarricade(bot, botPos, barricades, humans, enemies, maxDist, prevCade)
	if not botPos or not barricades or #barricades == 0 then return nil end
	local limit = maxDist or 6000
	local limitSqr = limit * limit
	local bestCade, bestScore = nil, -math.huge

	for i = 1, #barricades do
		local cade = barricades[i]
		if IsValid(cade) and cade.GetPos then
			local cp = cade:GetPos()
			local d2 = botPos:DistToSqr(cp)
			if d2 <= limitSqr then
				local dist = mathSqrt(d2)
				local score = 120 - dist * 0.045

				-- 粘滞奖励，防止在两处等距路障之间来回抖动
				if prevCade == cade then
					score = score + 14
				end

				-- 威胁/损毁奖励：引导防守者向正在突破的缺口靠拢
				if cade.GetBarricadeHealth and cade.GetMaxBarricadeHealth then
					local mx = cade:GetMaxBarricadeHealth() or 0
					local cur = cade:GetBarricadeHealth() or 0
					if mx > 0 and cur > 0 and cur < mx then
						score = score + (1 - cur / mx) * 35
					end
				end
				if enemies and #enemies > 0 then
					local nearestED2 = math.huge
					for j = 1, #enemies do
						local e = enemies[j]
						if IsValid(e) and e.GetPos then
							local ed2 = cp:DistToSqr(e:GetPos())
							if ed2 < nearestED2 then nearestED2 = ed2 end
						end
					end
					if nearestED2 < 650 * 650 then
						score = score + (1 - mathSqrt(nearestED2) / 650) * 38
					end
				end

				-- 拥挤惩罚：使队友分散驻守不同防线点（间距 > 140u）
				if humans and #humans > 1 then
					local crowdCount = 0
					for j = 1, #humans do
						local h = humans[j]
						if h ~= bot and IsValid(h) and h.Alive and h:Alive() and h.GetPos then
							if h:GetPos():DistToSqr(cp) <= 185 * 185 then
								crowdCount = crowdCount + 1
							end
						end
					end
					score = score - crowdCount * 28
				end

				if score > bestScore then
					bestScore = score
					bestCade = cade
				end
			end
		end
	end

	return bestCade
end

---计算风筝僵尸时的安全撤退锚点（远离威胁集群与毒气，向友方防线/印记/队友偏置）。
---@param botPos Vector
---@param enemies table|nil
---@param safeAnchorPos Vector|nil Optional friendly barricade/sigil/ally centroid
---@param gasList table|nil
---@param retreatDist number|nil
---@return Vector|nil retreatPos
function SB.ComputeSafeRetreatPoint(botPos, enemies, safeAnchorPos, gasList, retreatDist)
	if not botPos or not enemies or #enemies == 0 then return nil end
	local dist = retreatDist or 340
	local awayX, awayY = 0, 0
	for i = 1, #enemies do
		local e = enemies[i]
		if IsValid(e) and e.GetPos then
			local ep = e:GetPos()
			local dx, dy = botPos.x - ep.x, botPos.y - ep.y
			local d = mathSqrt(dx * dx + dy * dy)
			if d > 1 then
				local w = 1 / (1 + d / 220)
				awayX = awayX + (dx / d) * w
				awayY = awayY + (dy / d) * w
			end
		end
	end
	local len = mathSqrt(awayX * awayX + awayY * awayY)
	if len < 0.01 then return nil end
	awayX, awayY = awayX / len, awayY / len

	-- 轻微向友方锚点（路障/印记/队友）偏置，避免风筝时落单
	if safeAnchorPos then
		local ax, ay = safeAnchorPos.x - botPos.x, safeAnchorPos.y - botPos.y
		local alen = mathSqrt(ax * ax + ay * ay)
		if alen > 60 then
			ax, ay = ax / alen, ay / alen
			-- 仅当锚点不在冲锋僵尸正后方时才叠加偏置
			if (ax * awayX + ay * awayY) > -0.35 then
				awayX = awayX * 0.70 + ax * 0.30
				awayY = awayY * 0.70 + ay * 0.30
				local nlen = mathSqrt(awayX * awayX + awayY * awayY)
				if nlen > 0.01 then
					awayX, awayY = awayX / nlen, awayY / nlen
				end
			end
		end
	end

	local cand = Vector(botPos.x + awayX * dist, botPos.y + awayY * dist, botPos.z)
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(cand, gasList, SB.GAS_AVOID_RADIUS)
		cand.x = cand.x + gox
		cand.y = cand.y + goy
	end
	return cand
end

--------------------------------------------------------------------------------
