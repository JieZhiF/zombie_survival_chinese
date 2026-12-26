--[[
    幸存者（人类）机器人主处理器（Survivor_Fallback）

    游戏内位置：开启 `d3bot_survivors_enabled 1` 时接管 `TEAM_SURVIVOR`（及 `TEAM_REDEEMER` 委托）
    文件位置：
        本文件    d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  按键驱动、武器切换、虚化穿障与打窗
        关联      d3bot/sv_survivor_brain.lua        IAUS + HTN 高层战术与经济决策脑
                  d3bot/sv_zs_bot_handler/basics.lua 移动、开门、瞄准射击与友军枪线避让原语
                  d3bot/sv_extend_player.lua         Recast 3D / NavGraph 寻路与路径推进
                  其余见 docs/ai/index.md
    常改：
        帧指令驱动      HANDLER.UpdateBotCmdFunction   主控区，L97
        最佳武器切换    updateBestWeapon               武器选择区，L674
        AI 周期 Think   HANDLER.ThinkFunction          思考循环区，L801
        武器距离评分    HANDLER.WeaponRatingFunction   武器评分区，L1056
        可破坏窗探测    HANDLER.FindBreakableObstacle  障碍探测区，L1236
    区域：
        1 辅助工具与状态清理  2 每帧指令执行  3 武器选择与评分
        4 Think 主循环       5 撤退/集结寻路  6 障碍/路障/敌我判定
]]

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

---Record a repair target as temporarily unreachable (12s) and clear active repair state.
---@param vol table
---@param repEnt Entity
---@param now number
local function markRepairUnreachable(vol, repEnt, now)
	if not vol or not IsValid(repEnt) then return end
	vol.UnreachableRepair = vol.UnreachableRepair or {}
	vol.UnreachableRepair[repEnt] = now + 12.0
	vol.RepairTarget = nil
	vol.RepairTool = nil
	vol.RepairStuckTarget = nil
	vol.RepairStuckSince = nil
	vol.RepairStuckPos = nil
	vol.RepairPathFails = 0
end

local BREAK_HULL_MINS = Vector(-16, -16, -16)
local BREAK_HULL_MAXS = Vector(16, 16, 16)
local BREAK_TRACE_CFG = {
	mins = BREAK_HULL_MINS,
	maxs = BREAK_HULL_MAXS,
	mask = MASK_SOLID,
}
local BREAK_START_VEC = Vector(0, 0, 0)
local BREAK_END_VEC = Vector(0, 0, 0)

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

	local sb = (D3bot.UseSurvivorBrain ~= false) and D3bot.SurvivorBrain or nil
	local tacticsOn = sb ~= nil and (D3bot.SurvivorTactics ~= false)

	-- 0. Phase 2 Emergency sigil escape teleport (legitimate prop_obj_sigil:Use, zero cheat)
	-- Preserve vol.ActiveSigilTarget & vol.ActiveSigilFrom across the full 2s channel so
	-- SigilTeleportDestination() reads the bot's aim vector pointing at the destination sigil.
	local activeSigilTP = (bot.GetStatus and bot:GetStatus("sigilteleport")) or nil
	local channelingSigilTP = IsValid(activeSigilTP)
	if not channelingSigilTP then
		vol.ActiveSigilTarget = nil
		vol.ActiveSigilFrom = nil
	end
	if tacticsOn and (channelingSigilTP or (vol.EscapeSigil and IsValid(vol.EscapeSigil.fromSigil) and IsValid(vol.EscapeSigil.targetSigil))) then
		local tgtSigil = nil
		if channelingSigilTP then
			tgtSigil = IsValid(vol.ActiveSigilTarget) and vol.ActiveSigilTarget
				or (vol.EscapeSigil and vol.EscapeSigil.targetSigil)
				or nil
		else
			local fromSigil = vol.EscapeSigil.fromSigil
			tgtSigil = vol.EscapeSigil.targetSigil
			if fromSigil.Use and botPos:DistToSqr(fromSigil:GetPos()) <= 128 * 128 then
				fromSigil:Use(bot)
				vol.ActiveSigilTarget = tgtSigil
				vol.ActiveSigilFrom = fromSigil
				channelingSigilTP = true
			end
			vol.EscapeSigil = nil
		end
		if IsValid(tgtSigil) then
			local lookAng = (tgtSigil:WorldSpaceCenter() - bot:EyePos()):Angle()
			bot:D3bot_AngsRotateTo(lookAng, math.max(D3bot.BotAimAngLerpFactor or 0.35, 0.5))
			actions = { Speed = false }
			forwardSpeed, sideSpeed = 0, 0
			aimAngle = mem.Angs
			result = true
		end
	end

	-- 0b. Phase 2 Opportunistic cluster grenade throw
	if not result and tacticsOn and vol.GrenadeTarget and IsValid(vol.GrenadeWeapon) then
		local gWep = vol.GrenadeWeapon
		if bot:GetActiveWeapon() ~= gWep then
			bot:SelectWeapon(gWep:GetClass())
		end
		local aimPos = vol.GrenadeTarget
		local lookVec = aimPos - bot:GetShootPos()
		local flatDist = math.sqrt(lookVec.x * lookVec.x + lookVec.y * lookVec.y)
		-- Gentle ballistic pitch compensation based on range (~ThrowVel=800)
		local lobAng = lookVec:Angle()
		local pitchLift = math.Clamp(flatDist / 42, 4, 24)
		lobAng.p = math.Clamp(lobAng.p - pitchLift, -65, 65)
		bot:D3bot_AngsRotateTo(lobAng, 0.75)
		local aligned = true
		if bot.D3bot_IsLookingAt then
			aligned = bot:D3bot_IsLookingAt(aimPos, 0.85)
		end
		actions = { Attack = aligned }
		if aligned then
			vol.GrenadeTarget = nil
			vol.GrenadeWeapon = nil
		end
		forwardSpeed, sideSpeed = 0, 0
		aimAngle = mem.Angs
		result = true
	end

	-- 1. Priority: Active downed teammate rescue when in range
	local rescueTarget = vol.RescueTarget
	if not result and IsValid(rescueTarget) and ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(rescueTarget) then
		local rescuePos = D3bot.Director and D3bot.Director.GetDownedPos(rescueTarget) or rescueTarget:GetPos()
		local rescueRange = (ZSDowned.RescueRange and ZSDowned.RescueRange > 0) and ZSDowned.RescueRange or 85
		local distSqr = botPos:DistToSqr(rescuePos)

		if distSqr <= (rescueRange - 8) * (rescueRange - 8) then
			-- Hold USE while looking at downed teammate
			if sb and sb.HTN and sb.HTN.AdvanceIfStep then
				sb.HTN.AdvanceIfStep(mem, "rescue_and_cover", "hold_revive", CurTime(), true)
			end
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

	-- 1b. Medic self-heal (SecondaryAttack on weapon_zs_medicalkit)
	if not result and sb and vol.SelfHeal then
		local medkit = sb.GetMedkit(bot)
		if IsValid(medkit) and sb.GetMedkitAmmo(bot, medkit) > 0 then
			if bot:GetActiveWeapon() ~= medkit then
				bot:SelectWeapon(medkit:GetClass())
			end
			local walkPos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or nil
			if walkPos then
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.Walk(bot, walkPos, nil, false, 24)
			else
				actions = {}
				forwardSpeed, sideSpeed = 0, 0
				aimAngle = mem.Angs
				result = true
			end
			if result and actions then
				actions.Attack = false
				actions.Attack2 = true
			end
		end
	end

	-- 1c. Medic heal injured ally (PrimaryAttack on weapon_zs_medicalkit within HealRange)
	if not result and sb and IsValid(vol.HealTarget) and not vol.SelfHeal then
		local ally = vol.HealTarget
		local medkit = sb.GetMedkit(bot)
		if IsValid(medkit) and sb.GetMedkitAmmo(bot, medkit) > 0 and ally:Alive() then
			local healRange = (medkit.HealRange and medkit.HealRange > 0) and medkit.HealRange or 36
			local allyPos = ally:GetPos()
			local d2 = botPos:DistToSqr(allyPos)
			if d2 <= (healRange + 14) * (healRange + 14) then
				if sb.HTN and sb.HTN.AdvanceIfStep then
					sb.HTN.AdvanceIfStep(mem, "medic_triage", "approach_ally", CurTime())
				end
				if bot:GetActiveWeapon() ~= medkit then
					bot:SelectWeapon(medkit:GetClass())
				end
				local lookAng = (ally:WorldSpaceCenter() - bot:EyePos()):Angle()
				bot:D3bot_AngsRotateTo(lookAng, D3bot.BotAimAngLerpFactor)
				actions = { Attack = true }
				forwardSpeed, sideSpeed = 0, 0
				aimAngle = mem.Angs
				result = true
			else
				local nextPos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or allyPos
				if IsValid(mem.AttackTgtOrNil) then
					result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
						D3bot.Basics.WalkAimShoot(bot, nextPos, mem.AttackTgtOrNil, mem.MaxShootingDistance)
				else
					result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
						D3bot.Basics.Walk(bot, nextPos, nil, false, 24)
				end
			end
		end
	end

	-- 1d. Conservative engineer repair (hammer for barricades, wrench for deployables)
	if not result and sb and IsValid(vol.RepairTarget) and IsValid(vol.RepairTool) then
		local repEnt = vol.RepairTarget
		local repTool = vol.RepairTool
		local hitPt = repEnt.NearestPoint and repEnt:NearestPoint(bot:EyePos()) or repEnt:WorldSpaceCenter()
		-- weapon_zs_hammer uses MeleeRange=75, weapon_zs_wrench uses MeleeRange=50 (NOT MeleeReach!).
		-- Subtract a 10u safety margin so bots always swing solidly inside actual hit range.
		local rawRange = (repTool.MeleeRange and repTool.MeleeRange > 0) and repTool.MeleeRange
			or ((repTool.MeleeReach and repTool.MeleeReach > 0) and repTool.MeleeReach or 55)
		local reach = math.max(36, rawRange - 10)
		if bot:EyePos():DistToSqr(hitPt) <= reach * reach then
			vol.RepairStuckSince = nil
			if sb.HTN and sb.HTN.AdvanceIfStep then
				sb.HTN.AdvanceIfStep(mem, "engineer_repair", "approach_object", CurTime())
			end
			if bot:GetActiveWeapon() ~= repTool then
				bot:SelectWeapon(repTool:GetClass())
			end
			local lookAng = (hitPt - bot:EyePos()):Angle()
			bot:D3bot_AngsRotateTo(lookAng, D3bot.BotAimAngLerpFactor)
			actions = { Attack = true }
			forwardSpeed, sideSpeed = 0, 0
			aimAngle = mem.Angs
			result = true
		else
			local nextPos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or hitPt
			if IsValid(mem.AttackTgtOrNil) then
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.WalkAimShoot(bot, nextPos, mem.AttackTgtOrNil, mem.MaxShootingDistance)
			else
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.Walk(bot, nextPos, nil, false, math.max(24, reach - 12))
			end
			-- Temporarily blacklist unreachable repair target ONLY if stuck on the SAME target
			-- for >= 4s with < 48u net displacement (resets immediately when target changes or bot advances).
			local nowRep = CurTime()
			if majorStuck then
				if vol.RepairStuckTarget ~= repEnt or not vol.RepairStuckPos then
					vol.RepairStuckTarget = repEnt
					vol.RepairStuckSince = nowRep
					vol.RepairStuckPos = Vector(botPos.x, botPos.y, botPos.z)
				else
					local dx = botPos.x - vol.RepairStuckPos.x
					local dy = botPos.y - vol.RepairStuckPos.y
					if (dx * dx + dy * dy) >= 48 * 48 then
						vol.RepairStuckSince = nowRep
						vol.RepairStuckPos.x, vol.RepairStuckPos.y, vol.RepairStuckPos.z = botPos.x, botPos.y, botPos.z
					elseif (nowRep - (vol.RepairStuckSince or nowRep)) >= 4.0 then
						markRepairUnreachable(vol, repEnt, nowRep)
						mem.ForceRecomputePath = true
					end
				end
			else
				vol.RepairStuckTarget = nil
				vol.RepairStuckSince = nil
				vol.RepairStuckPos = nil
			end
		end
	end

	-- 1e. Supply run (prop_resupplybox IN_USE / prop_arsenalcrate or prop_obj_sigil points shop)
	if not result and sb and IsValid(vol.SupplyTarget) then
		local supEnt = vol.SupplyTarget
		local eyePos = bot:EyePos()
		local supPos = (supEnt.NearestPoint and supEnt:NearestPoint(eyePos)) or supEnt:GetPos()
		local d2 = eyePos:DistToSqr(supPos)
		local now = CurTime()
		if d2 <= 95 * 95 then
			if sb.HTN and sb.HTN.AdvanceIfStep then
				sb.HTN.AdvanceIfStep(mem, "supply_run", "approach_station", now)
			end
			local lookAng = (supEnt:WorldSpaceCenter() - bot:EyePos()):Angle()
			bot:D3bot_AngsRotateTo(lookAng, D3bot.BotAimAngLerpFactor)
			actions = {}
			if vol.SupplyType == "resupply" then
				if (vol.NextResupplyUse or 0) <= now then
					vol.NextResupplyUse = now + 1.0
					if supEnt.Use then
						supEnt:Use(bot, bot)
					end
				end
				actions.Use = true
			elseif vol.SupplyType == "arsenal" then
				if (vol.NextShopTry or 0) <= now then
					vol.NextShopTry = now + 1.5
					sb.TryShopPurchase(bot, vol.SurvRole)
				end
			elseif vol.SupplyType == "remantler" then
				if (vol.NextShopTry or 0) <= now then
					vol.NextShopTry = now + 1.8
					sb.TryRemantleUpgrade(bot, vol.UpgradeWeapon)
				end
			end
			forwardSpeed, sideSpeed = 0, 0
			aimAngle = mem.Angs
			result = true
		else
			local nextPos = mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil) or supPos
			if IsValid(mem.AttackTgtOrNil) then
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.WalkAimShoot(bot, nextPos, mem.AttackTgtOrNil, mem.MaxShootingDistance)
			else
				result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
					D3bot.Basics.Walk(bot, nextPos, nil, false, 44)
			end
		end
	end

	-- 2. Combat movement: Walk + Shoot simultaneously (retreat/kite while firing!)
	local activeWalkPos = nil
	if not result then
		local walkPos = nil
		local isFinalTarget = false
		if mem.NextNodeOrNil then
			walkPos = D3bot.Basics.GetNodePos(mem.NextNodeOrNil)
		elseif IsValid(mem.TgtOrNil) then
			walkPos = mem.TgtOrNil:GetPos()
			isFinalTarget = true
		elseif mem.PosTgtOrNil then
			walkPos = mem.PosTgtOrNil
			isFinalTarget = true
		end
		activeWalkPos = walkPos

		local shootOpts = nil
		if sb then
			local targetDist = IsValid(mem.AttackTgtOrNil) and mem.AttackTgtOrNil:GetPos():Distance(botPos) or 9999
			shootOpts = { allowTacticalReload = (targetDist > 320) }
		end

		if walkPos and IsValid(mem.AttackTgtOrNil) then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
				D3bot.Basics.WalkAimShoot(bot, walkPos, mem.AttackTgtOrNil, mem.MaxShootingDistance, shootOpts)
		elseif walkPos then
			-- CRITICAL: Only apply final-destination slowdown & PosTgtProximity/TgtProximity when
			-- walking directly to the FINAL target (no intermediate NextNodeOrNil). Passing
			-- slowdown=true + proximity=90..160 on an intermediate waypoint clamps speed to 0 u/s
			-- before entering NextNodeOrNil, permanently freezing the bot in wide-open space.
			local useSlowdown = isFinalTarget
			local useProximity = isFinalTarget and (mem.TgtProximity or mem.PosTgtProximity or 24) or 16
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle, minorStuck, majorStuck, facesHindrance =
				D3bot.Basics.Walk(bot, walkPos, nil, useSlowdown, useProximity)
			if result and actions then
				actions.Attack = false
				if sb and not IsValid(mem.AttackTgtOrNil) then
					local activeWep = bot:GetActiveWeapon()
					if IsValid(activeWep) and activeWep:GetMaxClip1() > 0 and activeWep:Clip1() < activeWep:GetMaxClip1() then
						local aType = activeWep:GetPrimaryAmmoType()
						if aType and aType >= 0 and (bot:GetAmmoCount(aType) or 0) > 0 then
							actions.Reload = true
						end
					end
				end
			end
		elseif IsValid(mem.AttackTgtOrNil) then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle =
				D3bot.Basics.AimAndShoot(bot, mem.AttackTgtOrNil, mem.MaxShootingDistance, shootOpts)
		end

		if not result then
			result, actions, forwardSpeed, sideSpeed, upSpeed, aimAngle = D3bot.Basics.LookAround(bot)
			if not result then return end
		end
	end

	actions = actions or {}

	-- Phase 2: Scoped sniper auto-ADS at mid/long range (>=420u); drop scope at close range (<220u)
	if tacticsOn and IsValid(mem.AttackTgtOrNil) and not vol.SelfHeal and not vol.GrenadeTarget then
		local activeWep = bot:GetActiveWeapon()
		if IsValid(activeWep) and sb.IsScopedSniper(activeWep) then
			local d2 = botPos:DistToSqr(mem.AttackTgtOrNil:GetPos())
			if d2 >= 420 * 420 then
				actions.Attack2 = true
			elseif d2 < 220 * 220 then
				actions.Attack2 = false
			end
		end
	end

	-- Phase 2: Lateral dodge against incoming zombie projectiles / pouncers / chargers
	local isStationaryAction = actions.Use == true or channelingSigilTP or (vol.GrenadeTarget ~= nil)
	if tacticsOn and not isStationaryAction and (vol.DodgeUrgency or 0) > 0 then
		local dx, dy = vol.DodgeX or 0, vol.DodgeY or 0
		if (dx * dx + dy * dy) > 0.01 then
			local yawRad = math.rad((aimAngle and aimAngle.y) or (mem.Angs and mem.Angs.y) or 0)
			local fx, fy = math.cos(yawRad), math.sin(yawRad)
			local rx, ry = fy, -fx
			local dodgeSpeed = 260 * math.Clamp(vol.DodgeUrgency, 0.5, 1.0)
			forwardSpeed = (forwardSpeed or 0) * 0.45 + (dx * fx + dy * fy) * dodgeSpeed
			sideSpeed = (sideSpeed or 0) * 0.45 + (dx * rx + dy * ry) * dodgeSpeed
		end
	end

	-- Barricade phasing (humans hold IN_ZOOM continuously to ghost through nailed props).
	-- IMPORTANT: GM:PlayerUse (init.lua:4230) returns false while GetBarricadeGhosting() is true!
	-- When a closed, unlocked, unnailed door blocks the path behind a barricade (vol.HumanWantOpenDoor),
	-- pause IN_ZOOM (and step back slightly if currently ghosting) so the bot opens the door FIRST,
	-- then re-engages IN_ZOOM to walk right through.
	local nowCmd = CurTime()
	local openingDoorFirst = IsValid(vol.HumanWantOpenDoor) and not (vol.HumanBreakDoor and (vol.HumanBreakDoorUntil or 0) > nowCmd)
	local isNearBarricade = (not openingDoorFirst) and (facesHindrance or minorStuck or majorStuck) and HANDLER.FacesBarricade(bot)
	if isNearBarricade then
		mem.PhaseTime = nowCmd
		if not (bot.GetBarricadeGhosting and bot:GetBarricadeGhosting()) then
			mem.PhaseNeedEdge = true
		end
	end
	local isPhasing = (not openingDoorFirst) and ((mem.PhaseTime and mem.PhaseTime > nowCmd - 1.6) == true)
	if openingDoorFirst then
		actions.Phase = false
		if bot.GetBarricadeGhosting and bot:GetBarricadeGhosting() then
			-- Gently back out of the nailed prop so GetBarricadeGhosting() clears and IN_USE can open the door
			forwardSpeed = -100
			sideSpeed = 0
			actions.MoveForward = false
			actions.MoveBackward = true
			actions.MoveLeft = false
			actions.MoveRight = false
		end
	elseif isPhasing then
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
		-- Clean rising edge when ghosting has not engaged yet; otherwise hold IN_ZOOM solidly
		if mem.PhaseNeedEdge and not (bot.GetBarricadeGhosting and bot:GetBarricadeGhosting()) and bot:IsOnGround() then
			if (mem.LastPhaseEdge or 0) <= nowCmd - 0.15 then
				actions.Phase = false
				mem.LastPhaseEdge = nowCmd
				mem.PhaseNeedEdge = false
			else
				actions.Phase = true
			end
		else
			actions.Phase = true
			if bot.GetBarricadeGhosting and bot:GetBarricadeGhosting() then
				mem.PhaseNeedEdge = false
			end
		end
		-- Crouch slightly when severely wedged inside a window lintel while ghosting through
		if majorStuck then
			actions.Duck = true
		end
	end

	-- Break unnailed map windows/glass/slats (func_breakable / func_breakable_surf / physbox)
	-- OR an unnailed jammed/locked door that refused to open (vol.HumanBreakDoor).
	-- NEVER targets nailed friendly barricades, nailed doors, or deployables.
	if IsValid(vol.HumanBreakDoor) and (vol.HumanBreakDoorUntil or 0) > nowCmd and not vol.HumanBreakDoor.Broken then
		vol.BreakObstacleTarget = vol.HumanBreakDoor
		vol.BreakObstaclePos = vol.HumanBreakDoorPos
		vol.BreakObstacleUntil = vol.HumanBreakDoorUntil
	else
		vol.HumanBreakDoor = nil
		vol.HumanBreakDoorPos = nil
		vol.HumanBreakDoorUntil = nil
		if (not IsValid(vol.BreakObstacleTarget) or (vol.BreakObstacleUntil or 0) <= nowCmd)
			and (facesHindrance or minorStuck or majorStuck) and HANDLER.FindBreakableObstacle then
			local moveProbeDir = nil
			local probeGoal = activeWalkPos or (mem.NextNodeOrNil and D3bot.Basics.GetNodePos(mem.NextNodeOrNil)) or mem.PosTgtOrNil
			if probeGoal then
				local dv = Vector(probeGoal.x - botPos.x, probeGoal.y - botPos.y, 0)
				if dv:Length2DSqr() > 4 then
					dv:Normalize()
					moveProbeDir = dv
				end
			end
			local brkEnt, brkPos = HANDLER.FindBreakableObstacle(bot, moveProbeDir)
			if IsValid(brkEnt) and brkPos then
				if vol.BreakObstacleTarget ~= brkEnt then
					vol.BreakObstacleStart = nowCmd
					vol.BreakObstacleInitHp = brkEnt.Health and brkEnt:Health() or nil
				end
				vol.BreakObstacleTarget = brkEnt
				vol.BreakObstaclePos = brkPos
				vol.BreakObstacleUntil = nowCmd + 1.2
			end
		elseif not IsValid(vol.BreakObstacleTarget) or vol.BreakObstacleTarget.Broken then
			vol.BreakObstacleTarget = nil
			vol.BreakObstaclePos = nil
			vol.BreakObstacleUntil = nil
			vol.BreakObstacleStart = nil
			vol.BreakObstacleInitHp = nil
		end
	end
	local breakingObstacle = (not isStationaryAction)
		and (not IsValid(mem.AttackTgtOrNil) or majorStuck)
		and IsValid(vol.BreakObstacleTarget) and not vol.BreakObstacleTarget.Broken and (vol.BreakObstacleUntil or 0) > nowCmd
	if breakingObstacle then
		local brkEnt = vol.BreakObstacleTarget
		-- Timeout guard: if a window/glass takes no damage for >= 2.2s (e.g. blocked by cabinets/sill
		-- or out of melee reach), blacklist it for 18s, penalize this nav edge, and reroute via doorway!
		local startAt = vol.BreakObstacleStart or nowCmd
		vol.BreakObstacleStart = startAt
		local curHp = brkEnt.Health and brkEnt:Health() or nil
		local isDoor = D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(brkEnt)
		if curHp and vol.BreakObstacleInitHp and curHp < vol.BreakObstacleInitHp then
			-- Making real damage progress: reset stall timer
			vol.BreakObstacleInitHp = curHp
			vol.BreakObstacleStart = nowCmd
		elseif not isDoor and (nowCmd - startAt) >= 2.2 then
			vol.UnreachableBreakable = vol.UnreachableBreakable or {}
			vol.UnreachableBreakable[brkEnt] = nowCmd + 18.0
			vol.BreakObstacleTarget = nil
			vol.BreakObstaclePos = nil
			vol.BreakObstacleUntil = nil
			vol.BreakObstacleStart = nil
			vol.BreakObstacleInitHp = nil
			if bot.D3bot_AddEdgePenalty and mem.NodeOrNil and mem.NextNodeOrNil then
				bot:D3bot_AddEdgePenalty(mem.NodeOrNil, mem.NextNodeOrNil, 3000)
			end
			mem.RecastBypassUntil = 0
			mem.ForceRecomputePath = true
			breakingObstacle = false
		end
	end
	if breakingObstacle then
		local brkEnt = vol.BreakObstacleTarget
		local shootPos = bot:GetShootPos()
		local hitPos = (brkEnt.NearestPoint and brkEnt:NearestPoint(shootPos))
			or vol.BreakObstaclePos
			or (brkEnt.WorldSpaceCenter and brkEnt:WorldSpaceCenter())
		if hitPos then
			local distSqr = shootPos:DistToSqr(hitPos)
			if distSqr > 130 * 130 then
				vol.BreakObstacleTarget = nil
				vol.BreakObstaclePos = nil
				vol.BreakObstacleUntil = nil
				breakingObstacle = false
			else
				local lookAng = (hitPos - shootPos):Angle()
				bot:D3bot_AngsRotateTo(lookAng, 0.85)
				aimAngle = mem.Angs
				-- Hold steady in front of the breakable window instead of jumping/strafing off it
				actions.Jump = false
				actions.Duck = (hitPos.z < botPos.z + 28)
				actions.MoveLeft = false
				actions.MoveRight = false
				actions.MoveBackward = false
				sideSpeed = 0
				forwardSpeed = (distSqr > 52 * 52) and 110 or 0
				actions.MoveForward = forwardSpeed > 0
				local activeWep = bot:GetActiveWeapon()
				if IsValid(activeWep) and activeWep:GetMaxClip1() > 0 and activeWep:Clip1() <= 0 then
					actions.Attack = false
					actions.Reload = true
					mem.WasPressingBreakAttack = false
				else
					-- Pulse trigger for semi-auto pistols (e.g. Battleaxe/Peashooter) so they don't stall after 1 shot
					local isAuto = (not IsValid(activeWep))
						or (activeWep.Primary and activeWep.Primary.Automatic)
						or (activeWep.IsMelee == true)
						or (activeWep.GetMaxClip1 and activeWep:GetMaxClip1() <= 0)
					actions.Attack = isAuto or (not mem.WasPressingBreakAttack)
					mem.WasPressingBreakAttack = actions.Attack
				end
			end
		end
	else
		mem.WasPressingBreakAttack = false
	end

	-- Phase 2: Non-suicidal human stuck recovery (sidestep + jump only when NOT phasing or breaking a window)
	if tacticsOn and not isStationaryAction and not breakingObstacle and (minorStuck or majorStuck) then
		if (vol.NextHumanStuckStep or 0) <= nowCmd then
			vol.NextHumanStuckStep = nowCmd + 0.65
			vol.HumanStuckSign = -(vol.HumanStuckSign or 1)
			mem.ForceRecomputePath = true
		end
		sideSpeed = (sideSpeed or 0) + (vol.HumanStuckSign or 1) * 180
		if majorStuck and not isPhasing then
			actions.Jump = true
		end
	end

	if bot:WaterLevel() == 3 and not mem.NextNodeOrNil then
		actions.Jump = true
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
	local vol = mem and mem.Volatile
	-- Keep active utility tool equipped ONLY when self-healing or close to the heal/repair target
	-- (never run 800u across the map holding a hammer/medkit instead of a gun!).
	if D3bot.UseSurvivorBrain ~= false and vol then
		local botPos = bot:GetPos()
		if vol.SelfHeal or (IsValid(vol.HealTarget) and botPos:DistToSqr(vol.HealTarget:GetPos()) <= 180 * 180) then
			local medkit = D3bot.SurvivorBrain and D3bot.SurvivorBrain.GetMedkit(bot)
			if IsValid(medkit) and D3bot.SurvivorBrain.GetMedkitAmmo(bot, medkit) > 0 then
				bot:SelectWeapon(medkit:GetClass())
				return
			end
		elseif IsValid(vol.RepairTarget) and IsValid(vol.RepairTool)
			and botPos:DistToSqr(vol.RepairTarget:GetPos()) <= 180 * 180 then
			bot:SelectWeapon(vol.RepairTool:GetClass())
			return
		end
	end

	local weaponsList = bot:GetWeapons()
	if not weaponsList then return end

	local realEconomy = (D3bot.SurvivorRealEconomy ~= false)
	local enemyDist = IsValid(mem.AttackTgtOrNil) and mem.AttackTgtOrNil:GetPos():Distance(bot:GetPos()) or 400
	local bestRangedRating, bestRangedClass, bestRangedMaxDist, bestRangedClipEmpty = -1, nil, 1000, false
	local bestLoadedRating, bestLoadedClass, bestLoadedMaxDist = -1, nil, 1000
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

				-- Only top up ammo when real economy is explicitly disabled (stress-test fallback)
				if not realEconomy and totalAmmo <= 0 and ammoType and ammoType >= 0 then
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
					bestRangedClipEmpty = (clip <= 0)
				end
				if clip > 0 and rating > bestLoadedRating then
					bestLoadedRating = rating
					bestLoadedClass = wep:GetClass()
					bestLoadedMaxDist = maxDist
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

	-- Distance-aware weapon switching:
	--   1. If primary gun clip is empty under close pressure (<=260u), switch to a loaded secondary gun immediately!
	--   2. Only fall back to melee at point-blank (<=115u) when no loaded gun is ready, or when completely out of ammo.
	if enemyDist <= 260 and bestRangedClipEmpty and bestLoadedClass then
		bot:SelectWeapon(bestLoadedClass)
		mem.MaxShootingDistance = bestLoadedMaxDist
	elseif enemyDist <= 115 and bestMeleeClass and ((not bestRangedClass) or bestRangedClipEmpty) then
		bot:SelectWeapon(bestMeleeClass)
		mem.MaxShootingDistance = bestMeleeMaxDist
	elseif bestRangedClass then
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

		-- Immediate combat weapon draw when point-blank danger arrives while holding a tool/medkit
		if #dangerousEnemies > 0 then
			local activeWep = bot:GetActiveWeapon()
			if IsValid(activeWep) and not isUsableCombatWeapon(activeWep) then
				updateBestWeapon(bot, mem)
			end
		end

		-- Check if escape door is open (end-of-round extraction)
		local gm = GAMEMODE
		local escapeOpen = (gm and gm.IsEscapeDoorOpen and gm:IsEscapeDoorOpen())
			or (gm and gm.GetWave and gm.GetNumberOfWaves and gm:GetWave() >= gm:GetNumberOfWaves())

		-- Delegate tactical decision-making to D3bot.SurvivorBrain when enabled
		local sb = (D3bot.UseSurvivorBrain ~= false) and D3bot.SurvivorBrain or nil
		if sb and sb.EvaluateThink then
			sb.EvaluateThink(bot, HANDLER, {
				enemies = enemies,
				closeEnemies = closeEnemies,
				closerEnemies = closerEnemies,
				dangerousEnemies = dangerousEnemies,
				escapeOpen = escapeOpen,
			})
		else
			-- Legacy fallback path (d3bot_survivor_brain = 0)
			local rescuePl = (#dangerousEnemies == 0) and findDownedTeammate(bot) or nil
			if IsValid(rescuePl) then
				vol.RescueTarget = rescuePl
				local rescuePos = D3bot.Director and D3bot.Director.GetDownedPos(rescuePl) or rescuePl:GetPos()
				bot:D3bot_SetPosTgtOrNil(rescuePos, 40)
			else
				vol.RescueTarget = nil

				if escapeOpen then
					if not mem.nextEscapeUpdate or mem.nextEscapeUpdate < now then
						mem.nextEscapeUpdate = now + 3.0 + math.random() * 1.5
						local escapeDoors = (wc and wc.GetEscapeDoors and wc.GetEscapeDoors()) or ents.FindByClass("prop_obj_exit")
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

					if not mem.NextNodeOrNil and ((mem.nextHumanPath or 0) < now or bot:WaterLevel() == 3) then
						mem.nextHumanPath = now + 6 + math.random() * 8

						local defended = false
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
	end

	if not mem.nextUpdateOffshoot or mem.nextUpdateOffshoot <= now then
		mem.nextUpdateOffshoot = now + 0.5 + math.random() * 0.3
		if bot.D3bot_UpdateAngsOffshoot then
			bot:D3bot_UpdateAngsOffshoot(HANDLER.angOffshoot)
		end
	end

	-- 2. Path recomputation using unified D3bot.NavGraph & native Recast 3D
	-- When Recast 3D is active, pass nil pathCostFunction for standard navigation so human bots
	-- use native C++ Recast/Detour 3D (obstacle-accurate, ~0.01ms) instead of unconditionally
	-- falling back to coarse D3botNav("绕后/热区避险"). Escape/kiting paths still use FindEscapePath.
	local recastActive = nav and nav.IsRecastReady and nav.IsRecastReady()
	local pathCostFn = (not recastActive) and survivorPathCostFunction or nil
	if bot:D3bot_ShouldRecomputePath() and (not mem.NextPathFailRetry or mem.NextPathFailRetry <= now) then
		local pathResult = bot:D3bot_UpdatePath(pathCostFn, nil, true)
		if pathResult == "deferred" then
			-- Per-tick A* budget reached; retry next Think
		elseif not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) then
			if IsValid(vol.RepairTarget) then
				vol.RepairPathFails = (vol.RepairPathFails or 0) + 1
				if vol.RepairPathFails >= 2 then
					markRepairUnreachable(vol, vol.RepairTarget, now)
				end
			else
				vol.RepairPathFails = 0
			end
			mem.ForceRecomputePath = true
			mem.NextPathFailRetry = now + 1.0
		else
			vol.RepairPathFails = 0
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
		mem.Volatile.HealTarget = nil
		mem.Volatile.SelfHeal = false
		mem.Volatile.RepairTarget = nil
		mem.Volatile.RepairTool = nil
		mem.Volatile.SupplyTarget = nil
		mem.Volatile.SupplyType = nil
		mem.Volatile.UpgradeWeapon = nil
		mem.Volatile.DefenseCade = nil
		mem.Volatile.CoverTarget = nil
		mem.Volatile.GrenadeTarget = nil
		mem.Volatile.GrenadeWeapon = nil
		mem.Volatile.EscapeSigil = nil
		mem.Volatile.ActiveSigilTarget = nil
		mem.Volatile.ActiveSigilFrom = nil
		mem.Volatile.HumanWantOpenDoor = nil
		mem.Volatile.HumanBreakDoor = nil
		mem.Volatile.HumanBreakDoorPos = nil
		mem.Volatile.HumanBreakDoorUntil = nil
		mem.Volatile.UnreachableRepair = nil
		mem.Volatile.RepairStuckTarget = nil
		mem.Volatile.RepairStuckSince = nil
		mem.Volatile.RepairStuckPos = nil
		mem.Volatile.RepairPathFails = nil
		mem.Volatile.BreakObstacleTarget = nil
		mem.Volatile.BreakObstaclePos = nil
		mem.Volatile.BreakObstacleUntil = nil
		mem.Volatile.BreakObstacleStart = nil
		mem.Volatile.BreakObstacleInitHp = nil
		mem.Volatile.UnreachableBreakable = nil
		mem.Volatile.DodgeX, mem.Volatile.DodgeY, mem.Volatile.DodgeUrgency = 0, 0, 0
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

	local rangeMult = 1.0
	if D3bot.UseSurvivorBrain ~= false and D3bot.SurvivorTactics ~= false
		and D3bot.SurvivorBrain and D3bot.SurvivorBrain.GetWeaponRangeMultiplier then
		rangeMult = D3bot.SurvivorBrain.GetWeaponRangeMultiplier(weapon, sweptable, dist)
	end

	return HANDLER.Weapon_Types.RANGED, dmgPerSec * areaIntersection * rangeMult, maxDistance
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
	local endPos = (target.IsPlayer and target:IsPlayer() and target.EyePos) and target:EyePos()
		or (target.WorldSpaceCenter and target:WorldSpaceCenter())
		or target:GetPos()
	local tr = util.TraceLine({
		start = bot:EyePos(),
		endpos = endPos,
		filter = filter,
		mask = MASK_SHOT_HULL,
	})
	return (not tr.Hit) or (tr.Entity == target)
end

local function isBarricadeProp(entity)
	if not IsValid(entity) then return false end
	return (D3bot.WorldCache and D3bot.WorldCache.IsBarricadeEntity(entity))
		or (entity.IsNailed and entity:IsNailed())
end

local function isNeutralBreakableObstacle(ent)
	if not IsValid(ent) then return false end
	if ent:IsPlayer() then return false end
	if isBarricadeProp(ent) then return false end
	if D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent) then return false end
	if D3bot.WorldCache and D3bot.WorldCache.IsDeployable and D3bot.WorldCache.IsDeployable(ent) then return false end
	local cls = ent:GetClass()
	if cls == "prop_obj_sigil" or cls == "prop_creepernest" then return false end
	-- Only smash map-side breakable windows/glass/slats/physboxes (never nailed friendly barricades!)
	if cls == "func_breakable" or cls == "func_breakable_surf"
		or cls == "func_physbox" or cls == "func_physbox_multiplayer" then
		if D3bot.Basics and D3bot.Basics.IsBreakableObstacle then
			return D3bot.Basics.IsBreakableObstacle(ent)
		end
		return true
	end
	return false
end

local function isAllowedBreakable(ent, unreach, now)
	if not isNeutralBreakableObstacle(ent) then return false end
	if unreach and (unreach[ent] or 0) > now then return false end
	return true
end

---Find an unnailed breakable map window/glass/slat blocking the bot's path (zero per-call allocs).
---@param bot Player
---@param moveDir Vector|nil
---@return Entity|nil ent
---@return Vector|nil hitPos
function HANDLER.FindBreakableObstacle(bot, moveDir)
	if not IsValid(bot) then return nil, nil end
	local mem = bot.D3bot_Mem
	local unreach = mem and mem.Volatile and mem.Volatile.UnreachableBreakable or nil
	local now = CurTime and CurTime() or 0
	local tr = bot:GetEyeTrace()
	if isAllowedBreakable(tr.Entity, unreach, now) and bot:EyePos():DistToSqr(tr.HitPos) <= 105 * 105 then
		return tr.Entity, tr.HitPos
	end
	if util and util.TraceHull then
		local pos = bot:GetPos()
		BREAK_START_VEC.x, BREAK_START_VEC.y, BREAK_START_VEC.z = pos.x, pos.y, pos.z + 32
		BREAK_TRACE_CFG.start = BREAK_START_VEC
		BREAK_TRACE_CFG.endpos = BREAK_END_VEC
		BREAK_TRACE_CFG.filter = bot
		BREAK_TRACE_CFG.mask = MASK_SOLID

		local dir1 = (moveDir and moveDir:Length2DSqr() > 0.01) and moveDir or nil
		local dir2 = bot:GetForward()
		for i = 1, 2 do
			local d = (i == 1) and dir1 or dir2
			if d then
				BREAK_END_VEC.x = BREAK_START_VEC.x + d.x * 72
				BREAK_END_VEC.y = BREAK_START_VEC.y + d.y * 72
				BREAK_END_VEC.z = BREAK_START_VEC.z + d.z * 72
				local htr = util.TraceHull(BREAK_TRACE_CFG)
				if isAllowedBreakable(htr.Entity, unreach, now) then
					return htr.Entity, htr.HitPos
				end
			end
		end
	end
	return nil, nil
end

function HANDLER.FacesBarricade(bot)
	local tr = bot:GetEyeTrace()
	if isBarricadeProp(tr.Entity) and bot:EyePos():DistToSqr(tr.HitPos) < 100 * 100 then
		return true
	end
	-- Also check waist-level body/hull contact so bots wedged sideways/crouched inside a
	-- nailed window frame still trigger barricade ghosting even while aiming elsewhere.
	if util and util.TraceHull then
		local origin = bot:GetPos() + Vector(0, 0, 28)
		local fwd = bot:GetForward()
		local htr = util.TraceHull({
			start = origin,
			endpos = origin + fwd * 44,
			mins = Vector(-16, -16, -16),
			maxs = Vector(16, 16, 16),
			filter = bot,
			mask = MASK_PLAYERSOLID,
		})
		if isBarricadeProp(htr.Entity) then
			return true
		end
	end
	local wc = D3bot.WorldCache
	if wc and wc.IsNearBarricade and wc.IsNearBarricade(bot:GetPos(), 58) then
		return true
	end
	return false
end

---@param bot Player
---@param ent Entity
---@return boolean
function HANDLER.IsEnemy(bot, ent)
	if not IsValid(ent) or bot == ent then return false end
	if ent.IsPlayer and ent:IsPlayer() then
		if ent.D3bot_FakeDead or (FL_NOTARGET and ent.IsFlagSet and ent:IsFlagSet(FL_NOTARGET)) then return false end
		return ent:Team() ~= bot:Team() and ent:GetObserverMode() == OBS_MODE_NONE and ent:Alive()
	end
	if ent.GetClass and ent:GetClass() == "prop_creepernest" then
		if ent.Destroyed then return false end
		local hp = (ent.GetNestHealth and ent:GetNestHealth()) or 1
		return hp > 0
	end
	return false
end

function HANDLER.IsFriend(bot, ply)
	if not IsValid(ply) or bot == ply or not ply:IsPlayer() then return false end
	if ply.D3bot_FakeDead or (FL_NOTARGET and ply.IsFlagSet and ply:IsFlagSet(FL_NOTARGET)) then return false end
	return ply:Team() == bot:Team() and ply:GetObserverMode() == OBS_MODE_NONE and ply:Alive()
end

function HANDLER.CanBeAttackTgt(bot, target)
	return HANDLER.IsEnemy(bot, target)
end
