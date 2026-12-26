-- ============================================================================
-- undead_headcrab.lua — DEbot Headcrab Bot Handler
-- Cleaned up to use D3bot.NavGraph, D3bot.ClassTraits, D3bot.WorldCache,
-- D3bot.GetLinkMetadata, and D3bot.Basics.ActionsToButtons.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers.Undead_Headcrab = D3bot.Handlers.Undead_Headcrab or {}
local HANDLER = D3bot.Handlers.Undead_Headcrab

HANDLER.Fallback = false
HANDLER.AngOffshoot = 45
HANDLER.BotTgtFixationDistMin = 250
HANDLER.PounceInterval = 3
HANDLER.PounceIntervalPlusRandom = 5

function HANDLER.SelectorFunction(zombieClassName, teamId)
	if teamId ~= TEAM_UNDEAD then return false end
	if zombieClassName == "Headcrab" then return true end
	if D3bot.ClassTraits and D3bot.ClassTraits.HasTrait(zombieClassName, "crab") then
		return true
	end
	return false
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

	bot:D3bot_UpdatePathProgress()
	D3bot.Basics.SuicideOrRetarget(bot)

	local result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance
	result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance = D3bot.Basics.PounceAuto(bot, true)
	if not result then
		result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance = D3bot.Basics.WalkAttackAuto(bot)
		if not result then return end
	end

	local mem = bot.D3bot_Mem
	local vol = mem and mem.Volatile
	local now = CurTime()
	local wep = bot:GetActiveWeapon()
	local isSpitCrab = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait(bot, "poison_spit_crab") or false
	local busySpitting = IsValid(wep) and ((wep.IsGoingToSpit and wep:IsGoingToSpit()) or (wep.IsGoingToLeap and wep:IsGoingToLeap()))
	local isBurrowed = IsValid(wep) and ((wep.IsBurrowed and wep:IsBurrowed()) or (wep.IsBurrowing and wep:IsBurrowing())) or false

	actions = actions or {}
	actions.Duck = false

	-- Headcrab / Bloodsucker Headcrab burrow-heal (weapon_zs_headcrab/shared.lua: CanBurrow + IN_RELOAD)
	if IsValid(wep) and wep.CanBurrow and wep.IsBurrowed and not busySpitting then
		local hp = bot:Health()
		local maxHp = math.max(1, bot:GetMaxHealth())
		local hpFrac = hp / maxHp
		local botPos = bot:GetPos()
		local wc = D3bot.WorldCache
		local humans = wc and wc.GetHumans() or {}
		local nearestVisDistSqr = math.huge
		for i = 1, #humans do
			local pl = humans[i]
			if IsValid(pl) and HANDLER.CanBeTgt(bot, pl) then
				local d2 = botPos:DistToSqr(pl:GetPos())
				if d2 < nearestVisDistSqr and d2 <= 300 * 300 and bot:D3bot_CanSeeTarget(nil, pl) then
					nearestVisDistSqr = d2
				end
			end
		end

		if isBurrowed then
			-- Emerge once healed (>= 85%) or a human steps within ambush range (<= 160u)
			if hpFrac >= 0.85 or nearestVisDistSqr <= 160 * 160 then
				if (vol and (vol.NextBurrowToggle or 0) <= now) then
					actions.Reload = true
					vol.NextBurrowToggle = now + 2.0
				end
			else
				-- Stay hidden and regenerate HP peacefully
				forwardSpeed = 0
				sideSpeed = 0
				actions.Attack = false
				actions.Jump = false
			end
		elseif hpFrac < 0.50 and bot:IsOnGround() and nearestVisDistSqr > 260 * 260
			and wep:CanBurrow() and (not vol or (vol.NextBurrowToggle or 0) <= now) then
			actions.Reload = true
			actions.Attack = false
			forwardSpeed = 0
			sideSpeed = 0
			if vol then vol.NextBurrowToggle = now + 6.0 end
		end
	end

	-- Poison Headcrab / Barbed Headcrab: ranged Attack2 spit/bristle (900 u/s) against visible humans at 180-750u
	if not isBurrowed and isSpitCrab and bot:IsOnGround() and not busySpitting and (mem.NextCrabSpit or 0) <= now then
		local wc = D3bot.WorldCache
		local humans = wc and wc.GetHumans() or {}
		local botPos = bot:GetPos()
		local bestHuman, bestDistSqr = nil, 750 * 750
		for i = 1, #humans do
			local pl = humans[i]
			if IsValid(pl) and HANDLER.CanBeTgt(bot, pl) then
				local d2 = botPos:DistToSqr(pl:GetPos())
				if d2 >= 180 * 180 and d2 < bestDistSqr and bot:D3bot_CanSeeTarget(nil, pl) then
					bestDistSqr = d2
					bestHuman = pl
				end
			end
		end
		if IsValid(bestHuman) then
			local aimPos = bestHuman:WorldSpaceCenter() + bestHuman:GetVelocity() * 0.2
			local sAng = (aimPos - bot:GetShootPos()):Angle()
			bot:D3bot_AngsRotateTo(sAng, 0.7)
			aimAngle = mem.Angs
			actions.Attack2 = true
			actions.Attack = false
			forwardSpeed = 0
			mem.NextCrabSpit = now + 2.6 + math.random() * 0.6
		end
	end

	-- Direct pounce bite ONLY when visible target is within 75-300u and aimed within 22 deg (no blind 1s stops!)
	if not isBurrowed and not actions.Attack2 and not busySpitting and bot:IsOnGround()
		and IsValid(mem.TgtOrNil) and bot:D3bot_CanSeeTargetCached() then
		local tgtPos = bot:D3bot_GetAttackPosOrNil(0.6)
		if tgtPos then
			local shootPos = bot:GetShootPos()
			local d2 = shootPos:DistToSqr(tgtPos)
			if d2 >= 75 * 75 and d2 <= 300 * 300 then
				local desired = (tgtPos - shootPos):Angle()
				local yawDiff = math.abs(math.AngleDifference((mem.Angs and mem.Angs.y) or 0, desired.y))
				if yawDiff <= 22 then
					actions.Attack = true
					actions.Jump = false
				end
			end
		end
	end

	-- Active barricade scanning when hindered (CADE-04)
	if not isBurrowed and D3bot.Basics.ScanBarricadeOnHindrance then
		local moveDir = mem.NextNodeOrNil and (D3bot.Basics.GetNodePos(mem.NextNodeOrNil) - bot:GetPos()) or nil
		D3bot.Basics.ScanBarricadeOnHindrance(bot, mem, facesHindrance == true, moveDir)
	end

	-- Unified staged stuck recovery (NAV-06; skip while burrowed healing)
	if D3bot.Basics.UpdateStuckRecovery then
		D3bot.Basics.UpdateStuckRecovery(bot, mem, actions, facesHindrance == true, majorStuck == true, {
			skipStuck = isBurrowed == true,
			isBoss = D3bot.ClassTraits and D3bot.ClassTraits.IsBoss(bot:GetZombieClass()) or false,
			isBaby = bot.D3bot_IsBabyBot and bot:D3bot_IsBabyBot() or false,
			onRetarget = HANDLER.RerollTarget,
		})
	elseif majorStuck and GAMEMODE and GAMEMODE.GetWaveActive and GAMEMODE:GetWaveActive() then
		bot:Kill()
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

function HANDLER.ThinkFunction(bot)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local botPos = bot:GetPos()
	local now = CurTime()
	local wc = D3bot.WorldCache

	-- Zero-delay per-tick target validity check (DEC-02)
	if mem.TgtOrNil and not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
		HANDLER.RerollTarget(bot)
	end

	-- Fast 0.25s nearby human scan with hysteresis scoring (breaks 250u behind-wall tunnel fixation)
	if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers <= now then
		mem.nextUpdateSurroundingPlayers = now + 0.25
		local curTgt = mem.TgtOrNil
		local curVisible = IsValid(curTgt) and bot:D3bot_CanSeeTargetCached()
		local curScore = math.huge
		if IsValid(curTgt) and curTgt:IsPlayer() and HANDLER.CanBeTgt(bot, curTgt) then
			local curDist = botPos:Distance(curTgt:GetPos())
			curScore = curVisible and (curDist * 0.75) or (curDist + 400)
		end

		local humans = wc and wc.GetHumans() or {}
		local bestTarget = nil
		local bestScore = curScore
		for i = 1, #humans do
			local v = humans[i]
			if IsValid(v) and HANDLER.CanBeTgt(bot, v) then
				local d2 = botPos:DistToSqr(v:GetPos())
				if d2 < 650 * 650 and bot:D3bot_CanSeeTarget(nil, v) then
					local score = math.sqrt(d2)
					if v == curTgt then score = score * 0.75 end
					if score < bestScore then
						bestScore = score
						bestTarget = v
					end
				end
			end
		end
		if bestTarget and bestTarget ~= curTgt then
			bot:D3bot_SetTgtOrNil(bestTarget, false, nil)
		end
	end

	local function pathCostFunction(node, linkedNode, link)
		if not mem.ConsidersPathLethality or not link then return 0 end
		local meta = D3bot.GetLinkMetadata and D3bot.GetLinkMetadata(link) or D3bot.LinkMetadata[link]
		return (meta and meta.ZombieDeathCost) or 0
	end

	if not mem.nextUpdateOffshoot or mem.nextUpdateOffshoot <= now then
		mem.nextUpdateOffshoot = now + 0.5 + math.random() * 0.3
		if bot.D3bot_UpdateAngsOffshoot then
			bot:D3bot_UpdateAngsOffshoot(HANDLER.AngOffshoot)
		end
	end

	local recastActive = D3bot.NavGraph and D3bot.NavGraph.IsRecastReady and D3bot.NavGraph.IsRecastReady()
	local effectiveCostFn = (mem.ConsidersPathLethality and not recastActive) and pathCostFunction or nil

	local hasLegalTarget = HANDLER.CanBeTgt(bot, mem.TgtOrNil) or mem.PosTgtOrNil or mem.NodeTgtOrNil
	if not hasLegalTarget then
		if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
			mem.NextNoTargetRetry = now + 2
			HANDLER.RerollTarget(bot)
			if HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				bot:D3bot_UpdatePath(effectiveCostFn, nil, true)
			end
		end
	elseif bot:D3bot_ShouldRecomputePath() and (not mem.NextPathFailRetry or mem.NextPathFailRetry <= now) then
		local pathResult = bot:D3bot_UpdatePath(effectiveCostFn, nil, true)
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
	local mem = bot.D3bot_Mem
	if not mem then return end
	if mem.Volatile then
		mem.Volatile.LastDamagedAt = CurTime()
	end
	local attacker = dmg:GetAttacker()
	if not HANDLER.CanBeTgt(bot, attacker) then return end
	local curTgt = mem.TgtOrNil
	if IsValid(curTgt) and curTgt:GetPos():DistToSqr(bot:GetPos()) <= (HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin)
		and bot:D3bot_CanSeeTargetCached() then
		return
	end
	bot:D3bot_SetTgtOrNil(attacker, false, nil)
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local wc = D3bot.WorldCache
	local cls = IsValid(ent) and ent:GetClass() or ""
	if IsValid(ent) and ((wc and wc.IsBarricadeEntity(ent))
		or (ent.D3bot_IsBarricade and ent:D3bot_IsBarricade())
		or (D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent))
		or cls == "func_breakable" or cls == "func_breakable_surf"
		or cls == "func_physbox" or cls == "func_physbox_multiplayer") then
		mem.BarricadeAttackEntity = ent
		mem.BarricadeAttackPos = dmg:GetDamagePosition()
		mem.BarricadeLockUntil = CurTime() + 3.0
	end
end

function HANDLER.OnDeathFunction(bot)
	bot:D3bot_RerollClass("auto")
	HANDLER.RerollTarget(bot)
end

function HANDLER.CanBeTgt(bot, target)
	local fallback = D3bot.Handlers.Undead_Fallback
	if fallback and fallback.CanBeTgt then
		return fallback.CanBeTgt(bot, target)
	end
	if not IsValid(target) then return false end
	return target:IsPlayer() and target ~= bot and target:Team() ~= TEAM_UNDEAD
		and target:GetObserverMode() == OBS_MODE_NONE and not target:IsFlagSet(FL_NOTARGET) and target:Alive()
end

function HANDLER.RerollTarget(bot)
	local fallback = D3bot.Handlers.Undead_Fallback
	if fallback and fallback.RerollTarget then
		fallback.RerollTarget(bot)
		return
	end
	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans() or {}
	if #humans > 0 then
		bot:D3bot_SetTgtOrNil(humans[math.random(#humans)], false, nil)
	end
end
