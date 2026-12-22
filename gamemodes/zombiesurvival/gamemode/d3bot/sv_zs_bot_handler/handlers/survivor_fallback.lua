-- ============================================================================
-- survivor_fallback.lua — DEbot Production-Ready Survivor (Human) AI Handler
-- Built for Human AI vs Zombie AI scenarios across BOTH D3botNav and SourceNav:
--   1. Unified on D3bot.NavGraph (works on BOTH D3botNav and SourceNav!).
--   2. Nil-safe weapon rating across ALL ZS weapon bases (ranged + melee fallback,
--      ammoexpand compatible, smart reload & ammo top-up).
--   3. Downed teammate rescue via ZSDowned (navigates into rescue range, holds IN_USE).
--   4. Kites/retreats while shooting via D3bot.Basics.WalkAimShoot (never freezes).
--   5. Barricade phasing (IN_ZOOM), sigil/barricade defense, & escape door
--      navigation via GAMEMODE:IsEscapeDoorOpen().
--   6. Fixes duplicate enemy loop in FindEscapePath & uses WorldCache.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers.Survivor_Fallback = D3bot.Handlers.Survivor_Fallback or {}
local HANDLER = D3bot.Handlers.Survivor_Fallback

HANDLER.Fallback = true
HANDLER.angOffshoot = 20

HANDLER.Weapon_Types = {
	RANGED = 1,
	MELEE = 2,
}

local function getNav()
	return D3bot.NavGraph
end

local function isMeleeWeapon(weapon, sweptable)
	if not IsValid(weapon) then return true end
	if weapon.IsMelee == true then return true end
	if sweptable and sweptable.IsMelee == true then return true end
	local base = string.lower(tostring(weapon.Base or (sweptable and sweptable.Base) or ""))
	if string.find(base, "melee", 1, true) then return true end
	if weapon:GetMaxClip1() <= 0 then
		local ammoType = weapon:GetPrimaryAmmoType()
		if not ammoType or ammoType < 0 then
			return true
		end
	end
	return false
end

local function isUsableCombatWeapon(weapon)
	if not IsValid(weapon) then return false end
	local cls = string.lower(weapon:GetClass() or "")
	if cls == "weapon_zs_fists" or cls == "weapon_zs_hands" or cls == "weapon_zs_hammer"
		or string.find(cls, "medkit", 1, true) or string.find(cls, "medical", 1, true)
		or string.find(cls, "repair", 1, true) or string.find(cls, "deploy", 1, true)
		or string.find(cls, "grenade", 1, true) or string.find(cls, "mine", 1, true)
		or string.find(cls, "turret", 1, true) or string.find(cls, "arsenal", 1, true)
		or string.find(cls, "resupply", 1, true) then
		return false
	end
	return true
end

function HANDLER.SelectorFunction(zombieClassName, teamId)
	return teamId == TEAM_SURVIVOR
end

---Updates the bot move data every frame.
function HANDLER.UpdateBotCmdFunction(bot, cmd)
	cmd:ClearButtons()
	cmd:ClearMovement()

	if (bot.KnockedDown and IsValid(bot.KnockedDown))
		or (bot.Revive and type(bot.Revive) ~= "function" and IsValid(bot.Revive)) then
		return
	end
	if ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot) then
		return
	end

	bot:D3bot_UpdatePathProgress()
	local mem = bot.D3bot_Mem
	if not mem then return end
	local vol = mem.Volatile
	local botPos = bot:GetPos()

	local result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance

	-- 1. Priority: Active downed teammate rescue when in range
	local rescueTarget = vol.RescueTarget
	if IsValid(rescueTarget) and ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(rescueTarget) then
		local rescuePos = D3bot.Director and D3bot.Director.GetDownedPos(rescueTarget) or rescueTarget:GetPos()
		local rescueRange = (ZSDowned.RescueRange and ZSDowned.RescueRange > 0) and ZSDowned.RescueRange or 85
		local distSqr = botPos:DistToSqr(rescuePos)

		if distSqr <= (rescueRange - 8) * (rescueRange - 8) then
			-- Hold USE while looking at downed teammate; if enemy is dangerously close, shoot while reviving if possible
			local lookAng = (rescuePos + Vector(0, 0, 16) - bot:EyePos()):Angle()
			bot:D3bot_AngsRotateTo(lookAng, D3bot.BotAimAngLerpFactor)
			actions = { Use = true, Duck = true }
			forwardSpeed = 0
			sideSpeed = 0
			aimAngle = mem.Angs
			result = true
		else
			-- Navigate toward downed teammate while defending self
			local nextPos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or rescuePos
			if IsValid(mem.AttackTgtOrNil) then
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.WalkAimShoot(bot, nextPos, mem.AttackTgtOrNil, mem.MaxShootingDistance)
			else
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.Walk(bot, nextPos, nil, false, 32)
			end
		end
	end

	-- 2. Combat movement: Walk + Shoot simultaneously (retreat/kite while firing!)
	if not result then
		local walkPos = nil
		if mem.NextNodeOrNil then
			walkPos = D3bot.Basics.GetNodePos(mem.NextNodeOrNil)
		elseif IsValid(mem.TgtOrNil) then
			walkPos = mem.TgtOrNil:GetPos()
		elseif mem.PosTgtOrNil then
			walkPos = mem.PosTgtOrNil
		end

		if walkPos and IsValid(mem.AttackTgtOrNil) then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
				D3bot.Basics.WalkAimShoot(bot, walkPos, mem.AttackTgtOrNil, mem.MaxShootingDistance)
		elseif walkPos then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
				D3bot.Basics.Walk(bot, walkPos, nil, true, mem.TgtProximity or mem.PosTgtProximity or 24)
			if result and actions then
				actions.Attack = false
			end
		elseif IsValid(mem.AttackTgtOrNil) then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle =
				D3bot.Basics.AimAndShoot(bot, mem.AttackTgtOrNil, mem.MaxShootingDistance)
		end

		if not result then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle = D3bot.Basics.LookAround(bot)
			if not result then return end
		end
	end

	actions = actions or {}

	if bot:WaterLevel() == 3 and not mem.NextNodeOrNil then
		actions.Jump = true
	end

	-- Barricade phasing (humans hold IN_ZOOM to ghost through nailed props)
	if facesHindrance and HANDLER.FacesBarricade(bot) then
		mem.PhaseTime = CurTime()
	end
	if mem.PhaseTime and mem.PhaseTime > CurTime() - 1.2 and math.random(2) == 1 then
		if not mem.TgtOrNil and not mem.PosTgtOrNil and not mem.NodeTgtOrNil then
			local wc = D3bot.WorldCache
			local humans = wc and wc.GetHumans() or {}
			for i = 1, #humans do
				local h = humans[i]
				if HANDLER.IsFriend(bot, h) and botPos:DistToSqr(h:GetPos()) < 500 * 500 then
					bot:D3bot_SetTgtOrNil(h, true, 48)
					break
				end
			end
		end
		actions.Phase = true
	end

	local buttons = D3bot.Basics.ActionsToButtons(actions)

	if aimAngle then
		bot:SetEyeAngles(aimAngle)
		cmd:SetViewAngles(aimAngle)
	end
	if forwardSpeed then cmd:SetForwardMove(forwardSpeed) end
	if sideSpeed then cmd:SetSideMove(sideSpeed) end
	if upSpeed then cmd:SetUpMove(upSpeed) end
	cmd:SetButtons(buttons)
end

---Select best combat weapon for current distance (nil-safe across all ZS bases + ammoexpand).
local function updateBestWeapon(bot, mem)
	local weaponsList = bot:GetWeapons()
	if not weaponsList then return end

	local enemyDist = IsValid(mem.AttackTgtOrNil) and mem.AttackTgtOrNil:GetPos():Distance(bot:GetPos()) or 400
	local bestRangedRating, bestRangedClass, bestRangedMaxDist = -1, nil, 1000
	local bestMeleeRating, bestMeleeClass, bestMeleeMaxDist = -1, nil, 90

	for i = 1, #weaponsList do
		local wep = weaponsList[i]
		if isUsableCombatWeapon(wep) then
			local wepType, rating, maxDist = HANDLER.WeaponRatingFunction(wep, enemyDist)
			if wepType == HANDLER.Weapon_Types.RANGED then
				local ammoType = wep:GetPrimaryAmmoType()
				local clip = wep:Clip1() or 0
				local reserve = (ammoType and ammoType >= 0) and (bot:GetAmmoCount(ammoType) or 0) or 0
				local totalAmmo = clip + reserve

				-- Top up ammo for bots so AI vs AI scenarios stay active (ammoexpand compatible)
				if totalAmmo <= 0 and ammoType and ammoType >= 0 then
					if bot:IsBot() then
						local topUp = math.max(30, (wep:GetMaxClip1() or 15) * 3)
						bot:SetAmmo(topUp, ammoType)
						totalAmmo = topUp
					else
						bot:ConCommand("zs_quickbuyammo")
					end
				end

				if totalAmmo > 0 and rating > bestRangedRating then
					bestRangedRating = rating
					bestRangedClass = wep:GetClass()
					bestRangedMaxDist = maxDist
				end
			else
				if rating > bestMeleeRating then
					bestMeleeRating = rating
					bestMeleeClass = wep:GetClass()
					bestMeleeMaxDist = maxDist
				end
			end
		end
	end

	-- Prefer ranged unless enemy is in melee reach and we have no ranged ammo
	if bestRangedClass then
		bot:SelectWeapon(bestRangedClass)
		mem.MaxShootingDistance = bestRangedMaxDist
	elseif bestMeleeClass then
		bot:SelectWeapon(bestMeleeClass)
		mem.MaxShootingDistance = bestMeleeMaxDist
	end
end

---Find nearest downed teammate that needs rescue (not already being revived by someone else).
local function findDownedTeammate(bot)
	local dir = D3bot.Director
	if not dir then return nil end
	local downed = dir.GetDownedHumans()
	if #downed == 0 then return nil end

	local botPos = bot:GetPos()
	local bestPl = nil
	local bestDistSqr = 900 * 900
	for i = 1, #downed do
		local pl = downed[i]
		if IsValid(pl) and pl ~= bot then
			local rescuer = ZSDowned and ZSDowned.GetRescuer and ZSDowned.GetRescuer(pl)
			if not IsValid(rescuer) or rescuer == bot then
				local dPos = dir.GetDownedPos(pl)
				if dPos then
					local d2 = botPos:DistToSqr(dPos)
					if d2 < bestDistSqr then
						bestDistSqr = d2
						bestPl = pl
					end
				end
			end
		end
	end
	return bestPl
end

-- Module-level reusable path cost callback (avoids per-tick closure allocation in ThinkFunction).
local function survivorPathCostFunction(node, linkedNode, link)
	local meta = D3bot.GetNodeMetadata and D3bot.GetNodeMetadata(linkedNode) or D3bot.NodeMetadata[linkedNode]
	local pTeam = meta and meta.PlayerFactorByTeam
	local surv = pTeam and pTeam[TEAM_SURVIVOR] or 0
	local undead = pTeam and pTeam[TEAM_UNDEAD] or 0
	return undead * 3000 - surv * 4000
end

---Called every frame.
function HANDLER.ThinkFunction(bot)
	local mem = bot.D3bot_Mem
	if not mem or not bot:Alive() then return end
	local vol = mem.Volatile
	local botPos = bot:GetPos()
	local now = CurTime()
	local nav = getNav()
	local wc = D3bot.WorldCache

	if not HANDLER.IsEnemy(bot, mem.AttackTgtOrNil) then
		mem.AttackTgtOrNil = nil
	end

	-- 1. Threat assessment, downed rescue, kiting, and barricade/sigil defense (~2.5Hz)
	if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers < now then
		mem.nextUpdateSurroundingPlayers = now + 0.4 + math.random() * 0.2

		local players = wc and wc.GetPlayers() or player.GetAll()
		local enemies = {}
		local closeEnemies = {}
		local closerEnemies = {}
		local dangerousEnemies = {}

		local closestShootable = nil
		local closestShootableDistSqr = math.huge

		for i = 1, #players do
			local v = players[i]
			if HANDLER.IsEnemy(bot, v) then
				enemies[#enemies + 1] = v
				local d2 = botPos:DistToSqr(v:GetPos())
				if d2 < 1200 * 1200 then
					closeEnemies[#closeEnemies + 1] = v
					if d2 < closestShootableDistSqr and HANDLER.CanShootTarget(bot, v) then
						closestShootableDistSqr = d2
						closestShootable = v
					end
				end
				if d2 < 600 * 600 then
					closerEnemies[#closerEnemies + 1] = v
				end
				if d2 < 260 * 260 then
					dangerousEnemies[#dangerousEnemies + 1] = v
				end
			end
		end

		if closestShootable then
			mem.AttackTgtOrNil = closestShootable
		elseif #closerEnemies > 0 then
			mem.AttackTgtOrNil = closerEnemies[math.random(#closerEnemies)]
		elseif #closeEnemies > 0 then
			mem.AttackTgtOrNil = closeEnemies[math.random(#closeEnemies)]
		end

		-- Check if escape door is open (end-of-round extraction)
		local gm = GAMEMODE
		local escapeOpen = (gm and gm.IsEscapeDoorOpen and gm:IsEscapeDoorOpen())
			or (gm and gm.GetWave and gm.GetNumberOfWaves and gm:GetWave() >= gm:GetNumberOfWaves())

		-- Check for downed teammate to rescue (unless surrounded by immediate threats)
		local rescuePl = (#dangerousEnemies == 0) and findDownedTeammate(bot) or nil
		if IsValid(rescuePl) then
			vol.RescueTarget = rescuePl
			local rescuePos = D3bot.Director and D3bot.Director.GetDownedPos(rescuePl) or rescuePl:GetPos()
			bot:D3bot_SetPosTgtOrNil(rescuePos, 40)
		else
			vol.RescueTarget = nil

			if escapeOpen then
				-- Navigate toward nearest escape door
				if not mem.nextEscapeUpdate or mem.nextEscapeUpdate < now then
					mem.nextEscapeUpdate = now + 3.0 + math.random() * 1.5
					local escapeDoors = ents.FindByClass("prop_obj_exit")
					local closestDoor, bestDistSqr = nil, math.huge
					for i = 1, #escapeDoors do
						local door = escapeDoors[i]
						if IsValid(door) then
							local d2 = door:GetPos():DistToSqr(botPos)
							if d2 < bestDistSqr then
								bestDistSqr = d2
								closestDoor = door
							end
						end
					end
					if IsValid(closestDoor) then
						bot:D3bot_SetTgtOrNil(closestDoor, true, 16)
					end
				end
			elseif #dangerousEnemies > 0 then
				-- Kite/retreat along safe escape path while continuing to fire!
				local threat = dangerousEnemies[1]
				mem.AttackTgtOrNil = threat
				if (not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.8) and nav and nav.GetNearestNode then
					mem.lastEscapePath = now
					local startNode = nav.GetNearestNode(botPos)
					if startNode then
						local escapePath = HANDLER.FindEscapePath(bot, startNode, closerEnemies)
						if escapePath then
							mem.holdPathTime = now + 2.0
							bot:D3bot_SetPath(escapePath, false)
						end
					end
				end
			else
				if not mem.holdPathTime or mem.holdPathTime < now then
					bot:D3bot_ResetTgt()
				end

				-- Group up near barricades / uncorrupted sigils / teammates when idle
				if not mem.NextNodeOrNil and ((mem.nextHumanPath or 0) < now or bot:WaterLevel() == 3) then
					mem.nextHumanPath = now + 6 + math.random() * 8

					local defended = false
					-- Priority A: Hold near cached barricades or uncorrupted sigil
					if wc then
						local nearestCade, cadeDist = wc.FindNearestBarricade(botPos, 1800)
						if IsValid(nearestCade) and cadeDist > 260 then
							bot:D3bot_SetPosTgtOrNil(nearestCade:GetPos(), 160)
							mem.holdPathTime = now + 10
							defended = true
						elseif not defended then
							local nearestSigil, sigilDistSqr = wc.FindNearestSigil(botPos, true)
							if IsValid(nearestSigil) and sigilDistSqr > 300 * 300 then
								bot:D3bot_SetPosTgtOrNil(nearestSigil:GetPos(), 180)
								mem.holdPathTime = now + 10
								defended = true
							end
						end
					end

					-- Priority B: Move toward survivor-populated nodes
					if not defended and nav and nav.GetNearestNode then
						local startNode = nav.GetNearestNode(botPos)
						if startNode then
							local path = HANDLER.FindPathToHuman(startNode)
							if path then
								mem.holdPathTime = now + 14
								bot:D3bot_SetPath(path, false)
							end
						end
					end
				end
			end
		end
	end

	if not mem.nextUpdateOffshoot or mem.nextUpdateOffshoot <= now then
		mem.nextUpdateOffshoot = now + 0.5 + math.random() * 0.3
		if bot.D3bot_UpdateAngsOffshoot then
			bot:D3bot_UpdateAngsOffshoot(HANDLER.angOffshoot)
		end
	end

	-- 2. Path recomputation using unified D3bot.NavGraph & D3bot.GetNodeMetadata
	if bot:D3bot_ShouldRecomputePath() and (not mem.NextPathFailRetry or mem.NextPathFailRetry <= now) then
		local pathResult = bot:D3bot_UpdatePath(survivorPathCostFunction, nil, true)
		if pathResult == "deferred" then
			-- Per-tick A* budget reached; retry next Think
		elseif not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) then
			mem.ForceRecomputePath = true
			mem.NextPathFailRetry = now + 1.0
		else
			mem.NextPathFailRetry = nil
		end
	end

	-- 3. Weapon selection & ammo management (~0.8Hz)
	if not mem.nextHeldWeaponUpdate or mem.nextHeldWeaponUpdate < now then
		mem.nextHeldWeaponUpdate = now + 1.0 + math.random() * 0.5
		updateBestWeapon(bot, mem)
	end
end

function HANDLER.OnTakeDamageFunction(bot, dmg)
	local attacker = dmg:GetAttacker()
	if not HANDLER.CanBeAttackTgt(bot, attacker) then return end
	local mem = bot.D3bot_Mem
	if not mem then return end
	mem.AttackTgtOrNil = attacker
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
end

function HANDLER.OnDeathFunction(bot)
	local mem = bot.D3bot_Mem
	if mem and mem.Volatile then
		mem.Volatile.RescueTarget = nil
	end
end

--------------------------------------------------------------------------------
-- Weapon Rating (nil-safe across ALL ZS weapon bases + melee fallback)
--------------------------------------------------------------------------------

function HANDLER.WeaponRatingFunction(weapon, targetDistance)
	if not IsValid(weapon) then
		return HANDLER.Weapon_Types.MELEE, 0, 70
	end

	local cls = weapon.ClassName or weapon:GetClass()
	local sweptable = (weapons and weapons.GetStored and cls) and weapons.GetStored(cls) or nil
	local primary = (sweptable and sweptable.Primary) or weapon.Primary or {}

	if isMeleeWeapon(weapon, sweptable) then
		local dmg = tonumber(weapon.MeleeDamage or (sweptable and sweptable.MeleeDamage) or primary.Damage) or 25
		local delay = math.max(0.15, tonumber(primary.Delay or (sweptable and sweptable.Delay)) or 0.6)
		local reach = tonumber(weapon.MeleeReach or (sweptable and sweptable.MeleeReach)) or 70
		return HANDLER.Weapon_Types.MELEE, dmg / delay, reach + 20
	end

	local targetDiameter = 12
	local targetArea = math.pi * ((targetDiameter * 0.5) ^ 2)

	local numShots = math.max(1, tonumber(primary.NumShots) or 1)
	local damage = tonumber((sweptable and sweptable.Damage) or weapon.Damage or primary.Damage) or 18
	local delay = math.max(0.05, tonumber(primary.Delay) or 0.25)

	local cone = 6
	if weapon.GetCone then
		local ok, c = pcall(weapon.GetCone, weapon)
		if ok and type(c) == "number" and c > 0 then
			cone = c
		end
	elseif weapon.ConeMax or weapon.ConeMin then
		cone = ((weapon.ConeMax or 10) + (weapon.ConeMin or 2) * 6) / 7
	end
	cone = math.Clamp(cone, 0.25, 45)

	local tanCone = math.max(0.004, math.tan(math.rad(cone)))
	local dist = math.max(50, targetDistance or 400)
	local dmgPerSec = (damage * numShots) / delay
	local maxDistance = math.Clamp(targetDiameter / (tanCone * 2), 250, 2200)
	local spreadRadius = tanCone * dist
	local spreadArea = math.max(1, math.pi * spreadRadius * spreadRadius)
	local areaIntersection = math.min(targetArea, spreadArea) / spreadArea

	return HANDLER.Weapon_Types.RANGED, dmgPerSec * areaIntersection, maxDistance
end

--------------------------------------------------------------------------------
-- Escape & Regroup Pathfinding (unified on D3bot.NavGraph, duplicate loop fixed)
--------------------------------------------------------------------------------

function HANDLER.FindEscapePath(bot, startNode, enemies)
	local nav = getNav()
	if not startNode or not nav then return nil end

	local tempNodePenalty = {}
	local escapeDirection = Vector(0, 0, 0)
	local botPos = bot:GetPos()

	-- Single loop (fixes legacy duplicate enemy loop!)
	for i = 1, #enemies do
		local enemy = enemies[i]
		if IsValid(enemy) then
			local enemyNode = nav.GetNearestNode(enemy:GetPos())
			if enemyNode and D3bot.NeighbourNodeFalloff then
				tempNodePenalty = D3bot.NeighbourNodeFalloff(enemyNode, 2, 1, 0.5, tempNodePenalty)
			end
			escapeDirection:Add(botPos - enemy:GetPos())
		end
	end
	if escapeDirection:LengthSqr() > 0.0001 then
		escapeDirection:Normalize()
	end

	local function pathCostFunction(node, linkedNode, link)
		local directionPenalty = 0
		if node == startNode then
			local nPos = nav.GetNodePos(node)
			local lPos = nav.GetNodePos(linkedNode)
			if nPos and lPos then
				local dir = (lPos - nPos)
				if dir:LengthSqr() > 0.0001 then
					dir:Normalize()
					directionPenalty = (1 - dir:Dot(escapeDirection)) * 1000
				end
			end
		end
		local meta = D3bot.GetNodeMetadata and D3bot.GetNodeMetadata(linkedNode) or D3bot.NodeMetadata[linkedNode]
		local pTeam = meta and meta.PlayerFactorByTeam
		local surv = pTeam and pTeam[TEAM_SURVIVOR] or 0
		local undead = pTeam and pTeam[TEAM_UNDEAD] or 0
		return -surv * 50 + undead * 150 + (tempNodePenalty[linkedNode] or 0) * 500 + directionPenalty
	end

	local function heuristicCostFunction(node)
		local meta = D3bot.GetNodeMetadata and D3bot.GetNodeMetadata(node) or D3bot.NodeMetadata[node]
		local pTeam = meta and meta.PlayerFactorByTeam
		local undead = pTeam and pTeam[TEAM_UNDEAD] or 0
		return undead * 150 + (tempNodePenalty[node] or 0) * 10
	end

	return nav.FindEscapePath(startNode, 50, pathCostFunction, heuristicCostFunction, { Walk = true, Height = 36, Jump = 70, Width = 32 })
end

function HANDLER.FindPathToHuman(startNode)
	local nav = getNav()
	if not startNode or not nav then return nil end

	local function pathCostFunction(node, linkedNode, link)
		local a = nav.GetNodePos(node)
		local b = nav.GetNodePos(linkedNode)
		return (a and b) and (a:Distance(b) * 0.1) or 10
	end

	local function heuristicCostFunction(node)
		local meta = D3bot.GetNodeMetadata and D3bot.GetNodeMetadata(node) or D3bot.NodeMetadata[node]
		local pTeam = meta and meta.PlayerFactorByTeam
		local surv = pTeam and pTeam[TEAM_SURVIVOR] or 0
		local undead = pTeam and pTeam[TEAM_UNDEAD] or 0
		return -surv * 1600000 + undead * 500000
	end

	return nav.FindEscapePath(startNode, 200, pathCostFunction, heuristicCostFunction, { Walk = true, Height = 36, Jump = 70, Width = 32 })
end

function HANDLER.CanShootTarget(bot, target)
	if not IsValid(target) then return false end
	local filter = D3bot.WorldCache and D3bot.WorldCache.GetPlayers() or player.GetAll()
	local tr = util.TraceLine({
		start = bot:EyePos(),
		endpos = target:EyePos(),
		filter = filter,
		mask = MASK_SHOT_HULL,
	})
	return not tr.Hit
end

function HANDLER.FacesBarricade(bot)
	local tr = bot:GetEyeTrace()
	local entity = tr.Entity
	if not IsValid(entity) then return false end
	local isCade = (D3bot.WorldCache and D3bot.WorldCache.IsBarricadeEntity(entity))
		or (entity.IsNailed and entity:IsNailed())
	if not isCade then return false end
	return bot:EyePos():DistToSqr(tr.HitPos) < 100 * 100
end

function HANDLER.IsEnemy(bot, ply)
	if not IsValid(ply) or bot == ply or not ply:IsPlayer() then return false end
	if ply.D3bot_FakeDead or (FL_NOTARGET and ply.IsFlagSet and ply:IsFlagSet(FL_NOTARGET)) then return false end
	return ply:Team() ~= bot:Team() and ply:GetObserverMode() == OBS_MODE_NONE and ply:Alive()
end

function HANDLER.IsFriend(bot, ply)
	if not IsValid(ply) or bot == ply or not ply:IsPlayer() then return false end
	if ply.D3bot_FakeDead or (FL_NOTARGET and ply.IsFlagSet and ply:IsFlagSet(FL_NOTARGET)) then return false end
	return ply:Team() == bot:Team() and ply:GetObserverMode() == OBS_MODE_NONE and ply:Alive()
end

function HANDLER.CanBeAttackTgt(bot, target)
	return HANDLER.IsEnemy(bot, target)
end
