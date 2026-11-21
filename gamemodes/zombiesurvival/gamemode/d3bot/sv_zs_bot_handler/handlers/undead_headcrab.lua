-- ============================================================================
-- undead_headcrab.lua — DEbot v2 Headcrab Bot Handler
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
	local now = CurTime()
	mem.NextPounce = mem.NextPounce or (now + HANDLER.PounceInterval + math.random() * HANDLER.PounceIntervalPlusRandom)
	if mem.NextPounce <= now then
		mem.PounceActive = mem.PounceActive or now
		mem.NextPounce = nil
	end

	actions = actions or {}
	actions.Duck = false
	if mem.PounceActive then
		actions.Attack = true
		actions.Jump = false
		mem.AntiStuckTime = nil
		forwardSpeed = 0

		if mem.PounceActive + 1 <= now then
			mem.PounceActive = nil
		end
	end

	if majorStuck and GAMEMODE and GAMEMODE.GetWaveActive and GAMEMODE:GetWaveActive() then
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

	if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers < now then
		if not IsValid(mem.TgtOrNil) or mem.TgtOrNil:GetPos():DistToSqr(botPos) > (HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin) then
			mem.nextUpdateSurroundingPlayers = now + 0.9 + math.random() * 0.2
			local humans = wc and wc.GetHumans() or {}
			local bestTarget = nil
			local bestDistSqr = 500 * 500
			for i = 1, #humans do
				local v = humans[i]
				if IsValid(v) and HANDLER.CanBeTgt(bot, v) then
					local d2 = botPos:DistToSqr(v:GetPos())
					if d2 < bestDistSqr and bot:D3bot_CanSeeTarget(nil, v) then
						bestDistSqr = d2
						bestTarget = v
					end
				end
			end
			if bestTarget then
				bot:D3bot_SetTgtOrNil(bestTarget, false, nil)
				mem.nextUpdateSurroundingPlayers = now + 5
			end
		end
	end

	if not mem.nextCheckTarget or mem.nextCheckTarget < now then
		mem.nextCheckTarget = now + 0.9 + math.random() * 0.2
		if not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
			HANDLER.RerollTarget(bot)
		end
	end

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
	if IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos():DistToSqr(bot:GetPos()) <= (HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin) then
		return
	end
	mem.TgtOrNil = attacker
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
end

function HANDLER.OnDeathFunction(bot)
	bot:D3bot_RerollClass("balanced")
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
