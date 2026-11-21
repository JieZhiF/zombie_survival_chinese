-- ============================================================================
-- undead_fallback.lua — DEbot v2 General Undead Bot Handler
-- Refactored to:
--   1. Fix IsPathClearOfBarricades inverted trace filter.
--   2. Replace hardcoded class monolith with modular ClassTraits ability runner
--      supporting ALL 81 ZS + extrazombie classes (Ghoul, Shade/Frost Shade/Death,
--      Devourer, Giga Gore/Shadow Child, Tank, Undertaker/Grave Digger, Zombine,
--      Disguise Zombie, Large Boss ducking/door opening, Boss smart specials
--      without zs* map prefix restriction).
--   3. Delegate barricade ambush to Director + Scheduler (staggered, zero ents.GetAll).
--   4. Add ZSDowned awareness (prioritize rescuers or finish downed humans).
--   5. Replace stale potEntTargets with live WorldCache deployables + sigils.
--   6. Use unified D3bot.Basics.ApplyObstacleAvoidance & D3bot.NavGraph.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers.Undead_Fallback = D3bot.Handlers.Undead_Fallback or {}
local HANDLER = D3bot.Handlers.Undead_Fallback

HANDLER.Fallback = true
HANDLER.AngOffshoot = 45
HANDLER.BotTgtFixationDistMin = 250

-- Barricade ambush configuration
HANDLER.BarricadeCountdown = 10
HANDLER.BarricadeAttackRange = 150
HANDLER.BarricadeSkipRange = 50
HANDLER.BarricadeAmbushTimeout = 30
HANDLER.AmbushBarricadeAvoidDist = 300

-- Legacy class list preserved for compatibility (D3bot_RerollClass now uses ClassTraits)
HANDLER.BotClasses = {
	"Zombie", "Ghoul", "Wraith", "Bloated Zombie",
	"Fast Zombie", "Poison Zombie", "Zombine", "Flesh Creeper",
}

local function isStandardZSMap()
	local gm = GAMEMODE
	return gm and not gm.ZombieEscape and not gm.ObjectiveMap
end

---Fixed path-clear check (old filter returned false, ignoring EVERY entity!).
---@param botPos GVector
---@param targetPos GVector
---@return boolean
local function isPathClearOfBarricades(botPos, targetPos)
	local wc = D3bot.WorldCache
	local players = wc and wc.GetPlayers() or player.GetAll()

	local tr = util.TraceLine({
		start = botPos + Vector(0, 0, 32),
		endpos = targetPos + Vector(0, 0, 32),
		mask = MASK_SOLID,
		filter = players,
	})
	if tr.Hit and IsValid(tr.Entity) and wc and wc.IsBarricadeEntity(tr.Entity) then
		return false
	end

	local hullTr = util.TraceHull({
		start = botPos + Vector(0, 0, 32),
		endpos = targetPos + Vector(0, 0, 32),
		mins = Vector(-16, -16, 0),
		maxs = Vector(16, 16, 64),
		mask = MASK_SOLID,
		filter = players,
	})
	if hullTr.Hit and IsValid(hullTr.Entity) and wc and wc.IsBarricadeEntity(hullTr.Entity) then
		return false
	end

	return true
end
HANDLER.IsPathClearOfBarricades = isPathClearOfBarricades

--------------------------------------------------------------------------------
-- Modular ClassTraits Ability Execution
--------------------------------------------------------------------------------

local function findVisibleHumanInRange(bot, minDist, maxDist)
	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans() or {}
	local botPos = bot:GetPos()
	local minSqr = minDist * minDist
	local maxSqr = maxDist * maxDist
	for i = 1, #humans do
		local pl = humans[i]
		if IsValid(pl) then
			local d2 = botPos:DistToSqr(pl:GetPos())
			if d2 >= minSqr and d2 <= maxSqr and bot:D3bot_CanSeeTarget(nil, pl) then
				return pl, d2
			end
		end
	end
	return nil, math.huge
end

---Execute modular class-specific abilities driven by D3bot.ClassTraits.
local function executeClassAbilities(bot, mem, actions, facesHindrance, minorStuck, majorStuck)
	local ct = D3bot.ClassTraits
	if not ct then return end
	local info = ct.GetBotClassInfo(bot)
	if not info or not info.Traits then return end

	local traits = info.Traits
	local vol = mem.Volatile
	local now = CurTime()

	-- 1. Ghoul / Frigid Ghoul / Poison spit secondary attack
	if traits.ghoul_poison then
		if (vol.NextPoisonThrow or 0) <= now then
			vol.NextPoisonThrow = now + 4.5 + math.random() * 2.5
			if IsValid(mem.TgtOrNil) and bot:GetPos():DistToSqr(mem.TgtOrNil:GetPos()) <= 650 * 650 then
				actions.Attack2 = true
			end
		end
	end

	-- 2. Giga Gore / Shadow Child: prioritize throwing babies (max 5 active)
	if traits.giga_baby_throw then
		bot.D3bot_BabyCount = bot.D3bot_BabyCount or 0
		local canThrowBaby = bot.D3bot_BabyCount < 5
		if facesHindrance and canThrowBaby then
			actions.Attack = false
			if (vol.NextBabyThrow or 0) <= now then
				vol.NextBabyThrow = now + 2.0
				actions.Attack2 = true
			end
		elseif canThrowBaby then
			if (vol.NextBabyCheck or 0) <= now then
				vol.NextBabyCheck = now + 0.5
				local visHuman = findVisibleHumanInRange(bot, 0, 700)
				vol.ShouldThrowBaby = (visHuman ~= nil) and (math.random(100) <= 50)
			end
			if vol.ShouldThrowBaby then
				actions.Attack2 = true
			end
		end
	end

	-- 3. Shade / Frost Shade / Death: summon & throw rock/object at barricades or humans
	if traits.shade_throw then
		local controlClass = (info.Name == "Frost Shade") and "env_frostshadecontrol" or "env_shadecontrol"
		local hasRock = false
		if (vol.NextShadeScan or 0) <= now then
			vol.NextShadeScan = now + 0.25
			for _, ent in ipairs(ents.FindByClass(controlClass)) do
				if IsValid(ent) and ent:GetOwner() == bot and IsValid(ent:GetParent()) then
					hasRock = true
					break
				end
			end
			vol.ShadeHasRock = hasRock
		else
			hasRock = vol.ShadeHasRock == true
		end

		local wantsThrow = facesHindrance or IsValid(mem.BarricadeAttackEntity)
			or (IsValid(mem.TgtOrNil) and bot:GetPos():DistToSqr(mem.TgtOrNil:GetPos()) <= 600 * 600)
		if wantsThrow then
			if hasRock then
				if (vol.NextShadeThrow or 0) <= now then
					vol.NextShadeThrow = now + 0.7
					actions.Attack = true
				end
			else
				if (vol.NextShadeReload or 0) <= now then
					vol.NextShadeReload = now + 1.2
					actions.Reload = true
				end
			end
		end
	end

	-- 4. Devourer: grapple hook visible human at 200-800 range
	if traits.devourer_grapple then
		if (vol.NextGrappleCheck or 0) <= now then
			vol.NextGrappleCheck = now + 0.5
			local target = findVisibleHumanInRange(bot, 200, 800)
			vol.GrappleTarget = target
		end
		if IsValid(vol.GrappleTarget) then
			actions.Attack2 = true
		end
	end

	-- 5. Tank: rock throw at medium/long range or barricades
	if traits.tank_rock then
		if (vol.NextTankRock or 0) <= now then
			vol.NextTankRock = now + 3.0 + math.random() * 1.5
			local target = findVisibleHumanInRange(bot, 220, 950)
			if target or facesHindrance then
				actions.Attack2 = true
			end
		end
	end

	-- 6. Undertaker / The Grave Digger: ranged dart / special throw
	if traits.undertaker_dart then
		if (vol.NextDartCheck or 0) <= now then
			vol.NextDartCheck = now + 1.5
			local target = findVisibleHumanInRange(bot, 180, 800)
			if target then
				actions.Attack2 = true
			end
		end
	end

	-- 7. Zombine: pull grenade when closing in on a human or low HP near enemies
	if traits.zombine_grenade then
		if (vol.NextGrenadeCheck or 0) <= now then
			vol.NextGrenadeCheck = now + 1.0
			local lowHp = bot:Health() < (bot:GetMaxHealth() * 0.55)
			local closeHuman = findVisibleHumanInRange(bot, 0, lowHp and 320 or 180)
			if closeHuman then
				actions.Attack2 = true
			end
		end
	end

	-- 8. Disguise Zombie: toggle disguise when approaching at medium range
	if traits.disguise then
		if (vol.NextDisguiseCheck or 0) <= now then
			vol.NextDisguiseCheck = now + 4.0
			if IsValid(mem.TgtOrNil) and bot:GetPos():DistToSqr(mem.TgtOrNil:GetPos()) > 220 * 220 then
				actions.Reload = true
			end
		end
	end

	-- 9. Large hull bosses: duck when stuck or facing doorways/hindrances
	if traits.large_hull_duck then
		if facesHindrance or minorStuck or majorStuck then
			actions.Duck = true
		end
	end

	-- 10. Door opener bosses (Doom Crab, Extinction Crab, huge bosses): USE doors instead of punching them
	if traits.door_opener and facesHindrance then
		local eyePos = bot:EyePos()
		local tr = util.TraceLine({
			start = eyePos,
			endpos = eyePos + bot:EyeAngles():Forward() * 100,
			filter = bot,
			mask = MASK_SOLID,
		})
		if tr.Hit and IsValid(tr.Entity) then
			local cls = tr.Entity:GetClass()
			if cls == "prop_door_rotating" or cls == "func_door_rotating" or cls == "func_door" then
				actions.Use = true
				actions.Attack = false
			end
		end
	end

	-- 11. General Boss smart specials (no zs* map prefix restriction!)
	if traits.boss_special and not traits.giga_baby_throw and not traits.shade_throw then
		if (vol.NextBossSpecialCheck or 0) <= now then
			vol.NextBossSpecialCheck = now + 0.35
			local closeHuman = findVisibleHumanInRange(bot, 0, 200)
			vol.BossShouldSpecial = (closeHuman ~= nil)
		end
		if vol.BossShouldSpecial then
			actions.Attack2 = true
			if math.random(1, 3) == 1 then
				actions.Reload = true
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Handler Interface
--------------------------------------------------------------------------------

function HANDLER.SelectorFunction(zombieClassName, teamId)
	return teamId == TEAM_UNDEAD
end

function HANDLER.UpdateBotCmdFunction(bot, cmd)
	cmd:ClearButtons()
	cmd:ClearMovement()

	if (bot.KnockedDown and IsValid(bot.KnockedDown))
		or (bot.Revive and type(bot.Revive) ~= "function" and IsValid(bot.Revive)) then
		return
	end

	if not bot:Alive() then
		cmd:SetButtons(IN_ATTACK)
		return
	end

	local mem = bot.D3bot_Mem
	if not mem then return end
	local vol = mem.Volatile

	bot:D3bot_UpdatePathProgress()
	D3bot.Basics.SuicideOrRetarget(bot)

	local result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance
	result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance = D3bot.Basics.PounceAuto(bot, false)

	if not result then
		result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance = D3bot.Basics.WalkAttackAuto(bot)
		if not result then return end
	end

	actions = actions or {}

	-- Search for barricade entity on hindrance; flag nest blocking into unified obstacle avoidance
	if facesHindrance and (CurTime() - (bot.D3bot_LastDamage or 0) > 2) then
		local entity, entityPos = bot:D3bot_FindBarricadeEntity(1)
		if IsValid(entity) and entityPos then
			if entity:GetClass() == "prop_creepernest" then
				vol.NestBlockingStart = vol.NestBlockingStart or CurTime()
			else
				mem.BarricadeAttackEntity = entity
				mem.BarricadeAttackPos = entityPos
			end
		end
	end

	-- Ambush behavior movement (coordinated by D3bot.Director)
	if isStandardZSMap() and vol.BehaviorState == "ambush" and vol.AmbushPosition then
		local botPos = bot:GetPos()
		local dir = vol.AmbushPosition - botPos
		dir.z = 0
		local dist = dir:Length()

		if dist > 50 then
			dir:Normalize()
			bot:D3bot_AngsRotateTo(dir:Angle(), D3bot.BotAngLerpFactor)
			local fwdVec = mem.Angs:Forward()
			fwdVec.z = 0
			fwdVec:Normalize()
			local rightVec = mem.Angs:Right()
			rightVec.z = 0
			rightVec:Normalize()
			forwardSpeed = dir:Dot(fwdVec) * (bot:GetMaxSpeed() or 250)
			sideSpeed = dir:Dot(rightVec) * (bot:GetMaxSpeed() or 250)
			aimAngle = mem.Angs
			actions.Attack = false
		else
			forwardSpeed = 0
			sideSpeed = 0
			actions.Duck = true
			actions.Attack = false
			aimAngle = mem.Angs

			-- Watch nearest human within ambush range
			local wc = D3bot.WorldCache
			local humans = wc and wc.GetHumans() or {}
			local bestHuman = nil
			local bestDistSqr = HANDLER.BarricadeAttackRange * HANDLER.BarricadeAttackRange
			for i = 1, #humans do
				local pl = humans[i]
				if IsValid(pl) then
					local d2 = botPos:DistToSqr(pl:GetPos())
					if d2 <= bestDistSqr then
						bestDistSqr = d2
						bestHuman = pl
					end
				end
			end
			if IsValid(bestHuman) then
				local lookDir = bestHuman:GetPos() - botPos
				lookDir.z = 0
				if lookDir:LengthSqr() > 0 then
					bot:D3bot_AngsRotateTo(lookDir:Angle(), D3bot.BotAngLerpFactor)
					aimAngle = mem.Angs
				end
			end
		end
	end

	-- Execute modular class traits (all 81 classes)
	executeClassAbilities(bot, mem, actions, facesHindrance, minorStuck, majorStuck)

	-- Baby bot stuck timeout (12s)
	if bot.D3bot_IsBabyBot and bot:D3bot_IsBabyBot() then
		if majorStuck then
			vol.BabyStuckTime = vol.BabyStuckTime or CurTime()
			if CurTime() - vol.BabyStuckTime > 12 then
				bot:Kill()
			end
		else
			vol.BabyStuckTime = nil
		end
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

local function selectNestSpawnTarget(bot, nestPos)
	local behavior = bot.NestSpawnBehavior or "attack_humans"
	local humansNearNest = D3bot.ZS.FindHumansNearPosition(nestPos, 2500)
	local blueSigils = D3bot.ZS.FindUncorruptedSigils(nestPos)

	if behavior == "attack_sigil" and #blueSigils > 0 then
		for i = 1, #blueSigils do
			local sigil = blueSigils[i].sigil
			if #D3bot.ZS.FindHumansNearPosition(sigil:GetPos(), 1500) == 0 then
				return sigil, "sigil_no_humans"
			end
		end
		return blueSigils[1].sigil, "blue_sigil_fallback"
	end

	if #humansNearNest > 0 then
		return humansNearNest[1].ply, "human_near_nest"
	end

	for i = 1, #blueSigils do
		local humansNearSigil = D3bot.ZS.FindHumansNearPosition(blueSigils[i].sigil:GetPos(), 1500)
		if #humansNearSigil > 0 then
			return humansNearSigil[1].ply, "human_near_blue_sigil"
		end
	end

	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans() or {}
	if #humans > 0 then
		return humans[math.random(#humans)], "random_human_fallback"
	end

	if #blueSigils > 0 then
		return blueSigils[1].sigil, "sigil_near_nest"
	end
	return nil, nil
end

function HANDLER.ThinkFunction(bot)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local vol = mem.Volatile
	local botPos = bot:GetPos()
	local now = CurTime()
	local dir = D3bot.Director
	local wc = D3bot.WorldCache

	-- 1. Initial nest-spawn target selection (once per life)
	if not vol.NestSpawnChecked then
		vol.NestSpawnChecked = true
		local hasBehaviorFlag = bot.NestSpawnBehavior ~= nil
		local nearestNest, nestDistSqr = D3bot.ZS.FindNearestBuiltNest(botPos)

		if (nearestNest and nestDistSqr < 500 * 500) or hasBehaviorFlag then
			local nestPos = IsValid(nearestNest) and nearestNest:GetPos() or botPos
			local target, targetType = selectNestSpawnTarget(bot, nestPos)
			bot.NestSpawnBehavior = nil
			if target then
				bot:D3bot_SetTgtOrNil(target, false, nil)
				bot:D3bot_UpdatePath(nil, nil)
				if mem.NextNodeOrNil or (mem.RemainingNodes and mem.RemainingNodes[1]) then
					vol.NestSpawnTarget = target
					vol.NestSpawnTargetType = targetType
					vol.NestSpawnTargetLockTime = now + 5
					vol.NestSpawnStartPos = botPos
					vol.NestSpawnStartTime = now
				end
			end
		else
			bot.NestSpawnBehavior = nil
		end
	end

	-- Validate nest target lock
	local hasLockedNestTarget = vol.NestSpawnTargetLockTime and vol.NestSpawnTargetLockTime > now
	if hasLockedNestTarget then
		local lockedTgt = vol.NestSpawnTarget
		local targetDead = (not IsValid(lockedTgt)) or (lockedTgt.Alive and not lockedTgt:Alive())
		local noPath = (not mem.NextNodeOrNil) and (not mem.NodeOrNil)
		local stalled = vol.NestSpawnStartPos and vol.NestSpawnStartTime
			and (now - vol.NestSpawnStartTime > 3)
			and (botPos:DistToSqr(vol.NestSpawnStartPos) < 50 * 50)

		if targetDead or noPath or stalled then
			vol.NestSpawnTargetLockTime = nil
			vol.NestSpawnTarget = nil
			hasLockedNestTarget = false
		end
	end

	-- 2. Staggered Barricade Ambush (delegated to Director + Scheduler; zero ents.GetAll)
	local isBoss = D3bot.ClassTraits and D3bot.ClassTraits.IsBoss(bot:GetZombieClass())
	if isStandardZSMap() and not isBoss and dir then
		if (vol.NextBehaviorCheck or 0) <= now then
			vol.NextBehaviorCheck = now + 0.5
			local state = vol.BehaviorState or "normal"
			local currentWave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0

			if state == "normal" and not vol.AmbushTriggered and dir.ShouldStartAmbush(bot) then
				local _, nearestDist = D3bot.ZS.GetClosestHuman(botPos)
				vol.AmbushTriggered = true
				vol.AmbushWave = currentWave
				if nearestDist > HANDLER.BarricadeSkipRange then
					vol.BehaviorState = "ambush"
					vol.AmbushStartTime = now
					vol.AmbushPosition = nil
					dir.RequestAmbushSpot(bot)
				end
			elseif state == "ambush" then
				if not vol.AmbushPosition then
					local spot = dir.GetAmbushSpot(bot)
					if spot then
						vol.AmbushPosition = spot
					else
						dir.RequestAmbushSpot(bot)
					end
				end

				local shouldEnd = false
				local allowRetry = false
				if vol.AmbushPosition then
					local visHuman = findVisibleHumanInRange(bot, 0, 450)
					if visHuman then
						shouldEnd = true
					end
				end
				if not shouldEnd and vol.AmbushStartTime and (now - vol.AmbushStartTime > HANDLER.BarricadeAmbushTimeout) then
					shouldEnd = true
					allowRetry = true
				end

				if shouldEnd then
					vol.BehaviorState = "normal"
					vol.AmbushPosition = nil
					vol.AmbushStartTime = nil
					dir.ClearAmbush(bot)
					if allowRetry then
						vol.AmbushTriggered = nil
					end
				end
			end

			if vol.AmbushWave and currentWave > vol.AmbushWave then
				vol.AmbushTriggered = nil
				vol.AmbushWave = nil
			end
		end
	end

	-- 3. Nearby target acquisition + ZSDowned awareness (prioritize rescuers or downed humans)
	if not hasLockedNestTarget then
		if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers < now then
			if not IsValid(mem.TgtOrNil) or mem.TgtOrNil:GetPos():DistToSqr(botPos) > (HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin) then
				mem.nextUpdateSurroundingPlayers = now + 0.9 + math.random() * 0.2

				-- Check nearby living humans first (rescuers get priority!)
				local humans = wc and wc.GetHumans() or {}
				local bestTarget = nil
				local bestScore = math.huge
				for i = 1, #humans do
					local pl = humans[i]
					if IsValid(pl) and HANDLER.CanBeTgt(bot, pl) then
						local d2 = botPos:DistToSqr(pl:GetPos())
						if d2 < 500 * 500 then
							-- Prioritize humans currently reviving a downed teammate!
							local isRescuing = ZSDowned and ZSDowned.GetRescuing and IsValid(ZSDowned.GetRescuing(pl))
							local score = isRescuing and (d2 * 0.25) or d2
							if score < bestScore and bot:D3bot_CanSeeTarget(nil, pl) then
								bestScore = score
								bestTarget = pl
							end
						end
					end
				end

				-- If no standing human nearby, check downed humans to finish/camp them
				if not bestTarget and dir then
					local downed = dir.GetDownedHumans()
					for i = 1, #downed do
						local dPl = downed[i]
						local dPos = dir.GetDownedPos(dPl)
						if IsValid(dPl) and dPos and botPos:DistToSqr(dPos) < 450 * 450 then
							bestTarget = dPl
							break
						end
					end
				end

				if bestTarget then
					bot:D3bot_SetTgtOrNil(bestTarget, false, nil)
					mem.nextUpdateSurroundingPlayers = now + 4.5
				end
			end
		end

		if not mem.nextCheckTarget or mem.nextCheckTarget < now then
			mem.nextCheckTarget = now + 0.9 + math.random() * 0.2
			if not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				HANDLER.RerollTarget(bot)
			end
		end
	end

	-- 4. Pathfinding via unified D3bot.NavGraph & D3bot.GetLinkMetadata
	local function pathCostFunction(node, linkedNode, link)
		if not mem.ConsidersPathLethality or not link then return 0 end
		local meta = D3bot.GetLinkMetadata and D3bot.GetLinkMetadata(link) or D3bot.LinkMetadata[link]
		return (meta and meta.ZombieDeathCost) or 0
	end

	local hasLegalTarget = HANDLER.CanBeTgt(bot, mem.TgtOrNil) or mem.PosTgtOrNil or mem.NodeTgtOrNil
	if not hasLegalTarget then
		if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
			mem.NextNoTargetRetry = now + 2
			HANDLER.RerollTarget(bot)
			if HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				bot:D3bot_UpdatePath(pathCostFunction, nil)
			end
		end
	elseif bot:D3bot_ShouldRecomputePath() then
		bot:D3bot_UpdatePath(pathCostFunction, nil)
		if not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) then
			mem.ForceRecomputePath = true
			if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
				mem.NextNoTargetRetry = now + 2
				HANDLER.RerollTarget(bot)
			end
		end
	end
end

function HANDLER.OnTakeDamageFunction(bot, dmg)
	local attacker = dmg:GetAttacker()
	if not HANDLER.CanBeTgt(bot, attacker) then return end
	local mem = bot.D3bot_Mem
	if not mem then return end

	if mem.Volatile.NestSpawnTargetLockTime and mem.Volatile.NestSpawnTargetLockTime > CurTime() then
		return
	end
	if IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos():DistToSqr(bot:GetPos()) <= (HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin) then
		return
	end
	mem.TgtOrNil = attacker
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local wc = D3bot.WorldCache
	if IsValid(ent) and ((wc and wc.IsBarricadeEntity(ent)) or (ent.D3bot_IsBarricade and ent:D3bot_IsBarricade())) then
		mem.BarricadeAttackEntity = ent
		mem.BarricadeAttackPos = dmg:GetDamagePosition()
	end
end

function HANDLER.OnDeathFunction(bot)
	if D3bot.Director and D3bot.Director.ClearAmbush then
		D3bot.Director.ClearAmbush(bot)
	end
	bot:D3bot_RerollClass("balanced")
	HANDLER.RerollTarget(bot)
end

--------------------------------------------------------------------------------
-- Target Validation & Selection (uses live WorldCache, zero stale globals)
--------------------------------------------------------------------------------

function HANDLER.CanBeTgt(bot, target)
	if not IsValid(target) then return false end

	if target:IsPlayer() then
		if target == bot or target:Team() == TEAM_UNDEAD then return false end
		if target:IsFlagSet(FL_NOTARGET) then return false end
		-- Allow living non-spectator humans OR downed humans (ZSDowned)
		if target:Alive() and target:GetObserverMode() == OBS_MODE_NONE then
			return true
		end
		if D3bot.Director and D3bot.Director.IsDowned(target) then
			return true
		end
		return false
	end

	local cls = target:GetClass()
	if cls == "prop_obj_sigil" then
		return not D3bot.ZS.IsSigilCorrupted(target)
	end

	-- Live check against cached deployables
	local wc = D3bot.WorldCache
	if wc then
		local deployables = wc.GetDeployables()
		for i = 1, #deployables do
			if deployables[i] == target then
				return true
			end
		end
	end

	return false
end

function HANDLER.RerollTarget(bot)
	local wc = D3bot.WorldCache
	local targets = {}

	-- 1. Living humans
	local humans = wc and wc.GetHumans() or D3bot.RemoveObsDeadTgts(team.GetPlayers(TEAM_HUMAN))
	for i = 1, #humans do
		if IsValid(humans[i]) and humans[i] ~= bot then
			targets[#targets + 1] = humans[i]
		end
	end

	-- 2. Downed humans (if no standing humans, or small chance to finish them)
	if D3bot.Director then
		local downed = D3bot.Director.GetDownedHumans()
		if #targets == 0 or (#downed > 0 and math.random(1, 4) == 1) then
			for i = 1, #downed do
				if IsValid(downed[i]) then
					targets[#targets + 1] = downed[i]
				end
			end
		end
	end

	-- 3. Uncorrupted sigils & deployables from WorldCache
	if wc then
		local sigils = wc.GetSigils(true)
		for i = 1, #sigils do
			if IsValid(sigils[i]) then
				targets[#targets + 1] = sigils[i]
			end
		end
		local deployables = wc.GetDeployables()
		for i = 1, #deployables do
			if IsValid(deployables[i]) then
				targets[#targets + 1] = deployables[i]
			end
		end
	end

	if #targets > 0 then
		bot:D3bot_SetTgtOrNil(targets[math.random(#targets)], false, nil)
	else
		bot:D3bot_ResetTgt()
	end
end
