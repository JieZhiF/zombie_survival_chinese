-- ============================================================================
-- undead_crow.lua — DEbot Crow Bot Handler
-- Cleaned up to use D3bot.NavGraph, D3bot.WorldCache, and ActionsToButtons.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers.Undead_Crow = D3bot.Handlers.Undead_Crow or {}
local HANDLER = D3bot.Handlers.Undead_Crow

HANDLER.Fallback = false
HANDLER.angOffshoot = 40

function HANDLER.SelectorFunction(zombieClassName, teamId)
	return teamId == TEAM_UNDEAD and zombieClassName == "Crow"
end

function HANDLER.UpdateBotCmdFunction(bot, cmd)
	if D3bot.DisableBotCrows then return end

	cmd:ClearButtons()
	cmd:ClearMovement()

	if (bot.KnockedDown and IsValid(bot.KnockedDown))
		or (bot.Revive and type(bot.Revive) ~= "function" and IsValid(bot.Revive)) then
		return
	end

	if not bot:Alive() and math.random(1, 50) == 1 then
		cmd:SetButtons(IN_ATTACK)
		return
	end

	bot:D3bot_UpdatePathProgress()
	local mem = bot.D3bot_Mem
	if not mem then return end

	local botPos = bot:GetPos()
	local flyPos = nil
	local nextNodeOrNil = mem.NextNodeOrNil
	if nextNodeOrNil then
		local nodePos = D3bot.Basics.GetNodePos(nextNodeOrNil)
		if nodePos then
			flyPos = nodePos + Vector(0, 0, 80)
		end
	end
	if not flyPos and IsValid(mem.TgtOrNil) then
		-- Orbit slightly above the target human for smooth 3D gliding
		local t = CurTime() * 1.4
		flyPos = mem.TgtOrNil:GetPos() + Vector(math.cos(t) * 140, math.sin(t) * 140, 110)
	end

	local actions = {}
	local forwardSpeed = bot:GetMaxSpeed() or 90
	local aimAngle = mem.Angs or angle_zero

	if flyPos then
		local delta = flyPos - botPos
		local desiredAng = delta:LengthSqr() > 1 and delta:Angle() or aimAngle
		-- Clamp pitch to smooth aerodynamic climb/glide envelope
		local p = desiredAng.p or 0
		if p > 180 then p = p - 360 end
		desiredAng.p = math.Clamp(p, -55, 45)
		desiredAng.pitch = desiredAng.p

		bot:D3bot_AngsRotateTo(desiredAng, 0.25)
		aimAngle = mem.Angs

		-- Match crow.lua CLASS:Move: on ground -> jump to lift off; airborne -> hold IN_JUMP + IN_FORWARD for smooth 450 u/s 3D glide!
		actions.MoveForward = true
		actions.Jump = true
		actions.Use = false
		actions.Duck = false
	end

	local buttons = D3bot.Basics.ActionsToButtons(actions)
	if aimAngle then
		bot:SetEyeAngles(aimAngle)
		cmd:SetViewAngles(aimAngle)
	end
	if forwardSpeed then cmd:SetForwardMove(forwardSpeed) end
	cmd:SetButtons(buttons)
end

function HANDLER.ThinkFunction(bot)
	if D3bot.DisableBotCrows then return end

	local mem = bot.D3bot_Mem
	if not mem then return end
	local now = CurTime()

	if not mem.nextCheckTarget or mem.nextCheckTarget < now then
		mem.nextCheckTarget = now + 0.9 + math.random() * 0.2
		if not HANDLER.CanBeTgt(bot, mem.TgtOrNil) or math.random(60) == 1 then
			HANDLER.RerollTarget(bot)
		end
	end

	local hasLegalTarget = HANDLER.CanBeTgt(bot, mem.TgtOrNil) or mem.PosTgtOrNil or mem.NodeTgtOrNil
	if not hasLegalTarget then
		if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
			mem.NextNoTargetRetry = now + 2
			HANDLER.RerollTarget(bot)
			if HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				bot:D3bot_UpdatePath(nil, nil)
			end
		end
	elseif bot:D3bot_ShouldRecomputePath() then
		bot:D3bot_UpdatePath(nil, nil)
		if not mem.NextNodeOrNil and not (mem.RemainingNodes and mem.RemainingNodes[1]) then
			mem.ForceRecomputePath = true
		end
	end
end

function HANDLER.OnTakeDamageFunction(bot, dmg)
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
end

function HANDLER.OnDeathFunction(bot)
	HANDLER.RerollTarget(bot)
end

function HANDLER.CanBeTgt(bot, target)
	if not IsValid(target) then return false end
	if target.D3bot_FakeDead or (FL_NOTARGET and target.IsFlagSet and target:IsFlagSet(FL_NOTARGET)) then return false end
	return target:IsPlayer() and not target.D3bot_Mem and target ~= bot
		and target:GetObserverMode() == OBS_MODE_NONE and target:Alive()
end

function HANDLER.RerollTarget(bot)
	local players = D3bot.RemoveObsDeadTgts and D3bot.RemoveObsDeadTgts(player.GetHumans()) or player.GetHumans()
	if #players > 0 then
		bot:D3bot_SetTgtOrNil(players[math.random(#players)], false, nil)
	else
		bot:D3bot_ResetTgt()
	end
end
