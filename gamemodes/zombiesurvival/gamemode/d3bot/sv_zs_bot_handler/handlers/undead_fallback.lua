-- ============================================================================
-- undead_fallback.lua — DEbot General Undead Bot Handler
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
	if traits.door_opener and facesHindrance and (vol.NextDoorOpenerTrace or 0) <= now then
		vol.NextDoorOpenerTrace = now + 0.25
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
-- Pure Stuck Recovery Policy (unit-testable)
--------------------------------------------------------------------------------

---Evaluate staged recovery action when a zombie bot is stuck.
---@param state table { now, stuckSince, lastDamage, isBoss, isBaby, suicideEnabled, suicideSec, attackingBarricade, lastWarpAt, stuckStage }
---@return string action "none" | "retarget" | "warp" | "suicide"
function HANDLER.EvaluateStuckRecovery(state)
	if not state or not state.stuckSince then return "none" end
	local now = state.now or 0
	local elapsed = now - state.stuckSince
	if elapsed < 0 then return "none" end

	-- Active effective combat/barricade breaking is not a true stuck state.
	local lastDmg = state.lastDamage or 0
	if lastDmg > 0 and (now - lastDmg) <= 4 then
		return "none"
	end

	local suicideSec = math.max(tonumber(state.suicideSec) or 15, 5)
	local stage = state.stuckStage or 0

	if state.isBaby then
		if elapsed >= math.min(12, suicideSec) then
			return "suicide"
		end
		return "none"
	end

	if state.isBoss then
		if stage < 1 and elapsed >= 6 then
			return "retarget"
		end
		local bossTimeout = suicideSec * 2
		local lastWarp = state.lastWarpAt or -999
		if elapsed >= bossTimeout and (now - lastWarp) >= 20 then
			return "warp"
		end
		return "none"
	end

	-- Regular zombie: stage 1 retarget/repath, stage 2 gentle suicide & SmartSpawn.
	if stage < 1 and elapsed >= 6 then
		return "retarget"
	end
	if state.suicideEnabled ~= false and not state.attackingBarricade and elapsed >= suicideSec then
		return "suicide"
	end
	return "none"
end

---Find a clear nearby nav node position to gently unstick a Boss bot without suiciding.
local function tryWarpBossToNavNode(bot)
	local nav = D3bot.NavGraph
	if not nav or not nav.GetNearestNode or not nav.GetNodePos then return false end
	local node = nav.GetNearestNode(bot:GetPos())
	if not node then return false end
	local nodePos = nav.GetNodePos(node)
	if not nodePos then return false end

	local dest = nodePos + Vector(0, 0, 8)
	local mins, maxs = bot:GetHull()
	local tr = util.TraceHull({
		start = dest,
		endpos = dest + Vector(0, 0, 4),
		mins = mins or Vector(-16, -16, 0),
		maxs = maxs or Vector(16, 16, 72),
		filter = bot,
		mask = MASK_PLAYERSOLID,
	})
	if tr.Hit then return false end

	bot:SetPos(dest)
	return true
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

	-- Search for barricade entity on hindrance (throttled to 5Hz); flag nest blocking into unified obstacle avoidance
	local scanNow = CurTime()
	if facesHindrance and (scanNow - (bot.D3bot_LastDamage or 0) > 1.5) and (vol.NextBarricadeScan or 0) <= scanNow then
		vol.NextBarricadeScan = scanNow + 0.2
		local entity, entityPos = bot:D3bot_FindBarricadeEntity(1)
		if IsValid(entity) and entityPos then
			if entity:GetClass() == "prop_creepernest" then
				vol.NestBlockingStart = vol.NestBlockingStart or scanNow
			else
				mem.BarricadeAttackEntity = entity
				mem.BarricadeAttackPos = entityPos
				mem.BarricadeLockUntil = scanNow + 3.0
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

	-- Staged stuck recovery (stage 1: retarget & repath; stage 2: suicide for regular/baby, nav-node warp for Boss)
	local now = CurTime()
	local isBaby = bot.D3bot_IsBabyBot and bot:D3bot_IsBabyBot() or false
	local isBoss = D3bot.ClassTraits and D3bot.ClassTraits.IsBoss(bot:GetZombieClass()) or false
	local attackingBarricade = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now

	if majorStuck or (facesHindrance and (not bot.D3bot_LastDamage or now - bot.D3bot_LastDamage > 4)) then
		vol.StuckSince = vol.StuckSince or now
	elseif not facesHindrance and bot:GetVelocity():Length2DSqr() > 40 * 40 then
		vol.StuckSince = nil
		vol.StuckStage = nil
	end

	if vol.StuckSince then
		local stuckState = vol._StuckState
		if not stuckState then
			stuckState = {}
			vol._StuckState = stuckState
		end
		stuckState.now = now
		stuckState.stuckSince = vol.StuckSince
		stuckState.lastDamage = bot.D3bot_LastDamage or 0
		stuckState.isBoss = isBoss
		stuckState.isBaby = isBaby
		stuckState.suicideEnabled = D3bot.StuckSuicideEnabled ~= false
		stuckState.suicideSec = D3bot.StuckSuicideSec or 15
		stuckState.attackingBarricade = attackingBarricade
		stuckState.lastWarpAt = vol.LastBossWarpAt or -999
		stuckState.stuckStage = vol.StuckStage or 0

		local action = HANDLER.EvaluateStuckRecovery(stuckState)

		if action == "retarget" then
			vol.StuckStage = 1
			mem.BarricadeAttackEntity = nil
			mem.BarricadeAttackPos = nil
			mem.BarricadeLockUntil = nil
			mem.ForceRecomputePath = true
			actions.Jump = true
			actions.Duck = true
			HANDLER.RerollTarget(bot)
		elseif action == "warp" then
			vol.LastBossWarpAt = now
			vol.StuckSince = now
			vol.StuckStage = 1
			if tryWarpBossToNavNode(bot) then
				mem.ForceRecomputePath = true
				HANDLER.RerollTarget(bot)
			end
		elseif action == "suicide" then
			vol.StuckSince = nil
			vol.StuckStage = nil
			bot:Kill()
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

-- Module-level reusable path cost callback (avoids per-tick closure allocation in ThinkFunction).
local function lethalPathCostFunction(node, linkedNode, link)
	if not link then return 0 end
	local meta = D3bot.GetLinkMetadata and D3bot.GetLinkMetadata(link) or D3bot.LinkMetadata[link]
	return (meta and meta.ZombieDeathCost) or 0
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
			local tgtIsPlayer = IsValid(mem.TgtOrNil) and mem.TgtOrNil:IsPlayer()
			local fixDistSqr = HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin
			if not IsValid(mem.TgtOrNil) or (not tgtIsPlayer and vol.StuckSince) or mem.TgtOrNil:GetPos():DistToSqr(botPos) > fixDistSqr then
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
							local isRescuing = dir and dir.IsRescuing and dir.IsRescuing(pl)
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

	-- 4. Pathfinding via unified D3bot.NavGraph & D3bot.GetLinkMetadata (reusable callback)
	local pathCostFn = mem.ConsidersPathLethality and lethalPathCostFunction or nil

	local hasLegalTarget = HANDLER.CanBeTgt(bot, mem.TgtOrNil) or mem.PosTgtOrNil or mem.NodeTgtOrNil
	if not hasLegalTarget then
		if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
			mem.NextNoTargetRetry = now + 2
			HANDLER.RerollTarget(bot)
			if HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				bot:D3bot_UpdatePath(pathCostFn, nil, true)
			end
		end
	elseif bot:D3bot_ShouldRecomputePath() and (not mem.NextPathFailRetry or mem.NextPathFailRetry <= now) then
		local pathResult = bot:D3bot_UpdatePath(pathCostFn, nil, true)
		if pathResult == "deferred" then
			-- Per-tick A* budget reached; keep current path and retry on a subsequent Think
		elseif not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) then
			mem.ForceRecomputePath = true
			mem.NextPathFailRetry = now + 1.0
			if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
				mem.NextNoTargetRetry = now + 2
				HANDLER.RerollTarget(bot)
			end
		else
			mem.NextPathFailRetry = nil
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
	if IsValid(ent) and ((wc and wc.IsBarricadeEntity(ent))
		or (ent.D3bot_IsBarricade and ent:D3bot_IsBarricade())
		or (D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent))) then
		mem.BarricadeAttackEntity = ent
		mem.BarricadeAttackPos = dmg:GetDamagePosition()
		mem.BarricadeLockUntil = CurTime() + 3.0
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

	-- O(1) check against cached deployables set
	local wc = D3bot.WorldCache
	if wc then
		if wc.IsDeployable then
			return wc.IsDeployable(target)
		end
		local deployables = wc.GetDeployables()
		for i = 1, #deployables do
			if deployables[i] == target then
				return true
			end
		end
	end

	return false
end

---Base tactical value for non-human objective entities (turrets/crates/sigils).
---@param ent any
---@return number
function HANDLER.GetObjectiveValue(ent)
	if not ent then return 60 end
	local cls = ent.GetClass and ent:GetClass() or ent.class or ""
	if cls == "prop_obj_sigil" then
		return 95
	end
	if string.find(cls, "turret", 1, true) or string.sub(cls, 1, 11) == "prop_zapper" then
		return 110
	end
	if cls == "prop_arsenalcrate" or cls == "prop_resupplybox" then
		return 100
	end
	return 70
end

local function weightedPick(entries, randFn)
	local count = #entries
	if count == 0 then return nil end
	if count == 1 then return entries[1].target end

	local totalWeight = 0
	for i = 1, count do
		totalWeight = totalWeight + entries[i].weight
	end
	if totalWeight <= 0 then
		local idx = math.floor(randFn() * count) + 1
		if idx > count then idx = count end
		return entries[idx].target
	end

	local roll = randFn() * totalWeight
	local acc = 0
	for i = 1, count do
		acc = acc + entries[i].weight
		if roll <= acc then
			return entries[i].target
		end
	end
	return entries[count].target
end

---Distance- and value-weighted target selection splitting pressure between humans and key objectives.
---@param botPos GVector|nil
---@param humans table
---@param downed table
---@param sigils table
---@param deployables table
---@param getDistFn function|nil function(target, kind) -> number
---@param splitPct number|nil 0..80 percentage routed to objectives when both pools exist
---@param randFn function|nil returns [0, 1)
---@param isRescuingFn function|nil function(pl) -> boolean
---@return any|nil
function HANDLER.PickWeightedTarget(botPos, humans, downed, sigils, deployables, getDistFn, splitPct, randFn, isRescuingFn)
	randFn = randFn or math.random
	splitPct = math.Clamp(tonumber(splitPct) or 25, 0, 80)

	local function resolveDist(tgt, kind)
		if getDistFn then
			local d = getDistFn(tgt, kind)
			if d and d < math.huge then
				return math.max(0, d)
			end
		end
		if botPos and tgt and tgt.GetPos then
			return math.max(0, botPos:Distance(tgt:GetPos()))
		end
		return 600
	end

	local humanPool = {}
	for i = 1, #(humans or {}) do
		local pl = humans[i]
		if pl then
			local baseVal = 100
			if isRescuingFn and isRescuingFn(pl) then
				baseVal = baseVal * 2.5
			end
			local dist = resolveDist(pl, "human")
			humanPool[#humanPool + 1] = {
				target = pl,
				weight = baseVal / (1 + dist / 600),
			}
		end
	end

	-- Downed humans: primary fallback if no standing humans, otherwise small finishing weight.
	local downedBase = (#humanPool == 0) and 80 or 20
	for i = 1, #(downed or {}) do
		local dPl = downed[i]
		if dPl then
			local dist = resolveDist(dPl, "downed")
			humanPool[#humanPool + 1] = {
				target = dPl,
				weight = downedBase / (1 + dist / 600),
			}
		end
	end

	local objectivePool = {}
	for i = 1, #(sigils or {}) do
		local s = sigils[i]
		if s then
			local dist = resolveDist(s, "sigil")
			objectivePool[#objectivePool + 1] = {
				target = s,
				weight = HANDLER.GetObjectiveValue(s) / (1 + dist / 600),
			}
		end
	end
	for i = 1, #(deployables or {}) do
		local dep = deployables[i]
		if dep then
			local dist = resolveDist(dep, "deployable")
			objectivePool[#objectivePool + 1] = {
				target = dep,
				weight = HANDLER.GetObjectiveValue(dep) / (1 + dist / 600),
			}
		end
	end

	local chosenPool
	if #humanPool > 0 and #objectivePool > 0 then
		if (randFn() * 100) < splitPct then
			chosenPool = objectivePool
		else
			chosenPool = humanPool
		end
	elseif #humanPool > 0 then
		chosenPool = humanPool
	elseif #objectivePool > 0 then
		chosenPool = objectivePool
	else
		return nil
	end

	return weightedPick(chosenPool, randFn)
end

function HANDLER.RerollTarget(bot)
	local wc = D3bot.WorldCache
	local dir = D3bot.Director
	local ff = D3bot.FlowField
	local botPos = bot:GetPos()

	local rawHumans = wc and wc.GetHumans() or D3bot.RemoveObsDeadTgts(team.GetPlayers(TEAM_HUMAN))
	local humans = {}
	for i = 1, #rawHumans do
		local h = rawHumans[i]
		if IsValid(h) and h ~= bot then
			humans[#humans + 1] = h
		end
	end

	local downed = {}
	if dir and dir.GetDownedHumans then
		local rawDowned = dir.GetDownedHumans()
		for i = 1, #rawDowned do
			if IsValid(rawDowned[i]) then
				downed[#downed + 1] = rawDowned[i]
			end
		end
	end

	local sigils = {}
	local deployables = {}
	if wc then
		local rawSigils = wc.GetSigils(true)
		for i = 1, #rawSigils do
			if IsValid(rawSigils[i]) then
				sigils[#sigils + 1] = rawSigils[i]
			end
		end
		local rawDeps = wc.GetDeployables()
		for i = 1, #rawDeps do
			if IsValid(rawDeps[i]) then
				deployables[#deployables + 1] = rawDeps[i]
			end
		end
	end

	local function getDist(tgt, kind)
		if ff and kind == "sigil" and ff.GetDistToSigil then
			local d = ff.GetDistToSigil(botPos)
			if d and d < math.huge then
				return math.max(d, botPos:Distance(tgt:GetPos()))
			end
		end
		return botPos:Distance(tgt:GetPos())
	end

	local splitPct = D3bot.ObjectiveSplitPct
	if splitPct == nil then splitPct = 25 end

	local picked = HANDLER.PickWeightedTarget(
		botPos,
		humans,
		downed,
		sigils,
		deployables,
		getDist,
		splitPct,
		math.random,
		dir and dir.IsRescuing or nil
	)

	if picked then
		bot:D3bot_SetTgtOrNil(picked, false, nil)
	else
		bot:D3bot_ResetTgt()
	end
end
