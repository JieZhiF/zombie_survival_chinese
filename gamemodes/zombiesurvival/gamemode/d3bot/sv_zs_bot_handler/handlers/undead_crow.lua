-- ============================================================================
-- undead_crow.lua — DEbot v2 Crow Bot Handler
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
	local nextNodeOrNil = mem.NextNodeOrNil

	local result, actions, forwardSpeed, aimAngle
	forwardSpeed = 0.0
	if nextNodeOrNil then
		local nodePos = D3bot.Basics.GetNodePos(nextNodeOrNil)
		if nodePos then
			local flyPos = nodePos + Vector(0, 0, 64)
			result, actions, forwardSpeed, _, _, aimAngle = D3bot.Basics.Walk(bot, flyPos, nil)
		end
	end

	local buttons = 0
	if actions then
		actions.MoveForward = true
		actions.Use = false
		if math.random(1, 2) == 1 and result then
			actions.Jump = true
		end
		buttons = D3bot.Basics.ActionsToButtons(actions)
	elseif result and math.random(1, 2) == 1 then
		buttons = IN_JUMP
	end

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
