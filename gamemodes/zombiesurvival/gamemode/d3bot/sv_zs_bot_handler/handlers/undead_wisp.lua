-- ============================================================================
-- undead_wisp.lua — DEbot 3D Flying Handler for Wil O' Wisp & Cool Wisp
-- Matches boss_willowisp/shared.lua CLASS:Move (IN_JUMP = ascend, IN_DUCK =
-- descend, WASD along 3D EyeAngles) and true blast radii (57u Cool / 64u Wil).
-- Eliminates the ground-scraping IN_DUCK bug from basics.lua:643.
-- Pure Lua 5.1 / LuaJIT compliant. Zero ents.GetAll().
-- ============================================================================

D3bot.Handlers.Undead_Wisp = D3bot.Handlers.Undead_Wisp or {}
local HANDLER = D3bot.Handlers.Undead_Wisp

HANDLER.Fallback = false
HANDLER.BotTgtFixationDistMin = 220

local HULL_MINS = Vector(-8, -8, -4)
local HULL_MAXS = Vector(8, 8, 12)

function HANDLER.SelectorFunction(zombieClassName, teamId)
	if teamId ~= TEAM_UNDEAD then return false end
	if zombieClassName == "Wil O' Wisp" or zombieClassName == "Cool Wisp" then
		return true
	end
	if D3bot.ClassTraits and D3bot.ClassTraits.HasTrait(zombieClassName, "wisp_fly") then
		return true
	end
	return false
end

local function canFlyDirectly3D(bot, fromPos, toPos, targetEnt)
	if not (util and util.TraceHull) then return true end
	local wc = D3bot.WorldCache
	local players = wc and wc.GetPlayers() or player.GetAll()
	local tr = util.TraceHull({
		start = fromPos,
		endpos = toPos,
		mins = HULL_MINS,
		maxs = HULL_MAXS,
		mask = MASK_SOLID_BRUSHONLY,
		filter = players,
	})
	if not tr.Hit then return true end
	if IsValid(targetEnt) and IsValid(tr.Entity) and tr.Entity == targetEnt then
		return true
	end
	return false
end

local function getBlastRadius(bot)
	local cls = bot.GetZombieClassTable and bot:GetZombieClassTable()
	local name = cls and cls.Name or ""
	if name == "Cool Wisp" then
		return 52 -- Cool Wisp real radius is 57u; leave 5u margin
	end
	return 59 -- Wil O' Wisp real radius is 64u; leave 5u margin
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

	bot:D3bot_UpdatePathProgress()

	local botPos = bot:GetPos()
	local tgt = mem.TgtOrNil
	local flyPos = nil

	if IsValid(tgt) then
		local tgtPos = tgt:IsPlayer() and (tgt:WorldSpaceCenter() + Vector(0, 0, 8)) or (tgt:WorldSpaceCenter() + Vector(0, 0, 16))
		if canFlyDirectly3D(bot, botPos, tgtPos, tgt) or not mem.NextNodeOrNil then
			flyPos = tgtPos
		end
	end

	if not flyPos and mem.NextNodeOrNil then
		local nodePos = D3bot.Basics.GetNodePos(mem.NextNodeOrNil)
		if nodePos then
			flyPos = nodePos + Vector(0, 0, 56)
		end
	end

	if not flyPos and mem.PosTgtOrNil then
		flyPos = mem.PosTgtOrNil + Vector(0, 0, 48)
	end

	if not flyPos then return end

	local delta = flyPos - botPos
	local distSqr = delta:LengthSqr()
	local aimAng = distSqr > 1 and delta:Angle() or (mem.Angs or angle_zero)
	bot:D3bot_AngsRotateTo(aimAng, 0.35)
	aimAng = mem.Angs

	local actions = {}
	local maxSpeed = bot:GetMaxSpeed() or 240
	local forwardSpeed = maxSpeed
	local sideSpeed = 0

	-- Pure 3D vertical thrust (matching boss_willowisp/shared.lua CLASS:Move)
	if delta.z > 12 then
		actions.Jump = true
	elseif delta.z < -12 then
		actions.Duck = true
	end
	actions.MoveForward = true

	-- Unstick: if velocity is nearly zero while trying to move, briefly climb and strafe
	if bot:GetVelocity():LengthSqr() < 25 * 25 then
		local phase = math.floor(CurTime() * 2) % 3
		if phase == 0 then
			actions.Jump = true
			actions.Duck = false
		elseif phase == 1 then
			sideSpeed = maxSpeed
			actions.MoveRight = true
		else
			sideSpeed = -maxSpeed
			actions.MoveLeft = true
		end
	end

	-- Only detonate blast wave when a living human is actually inside the true blast radius
	local blastR = getBlastRadius(bot)
	local blastRSqr = blastR * blastR
	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans() or {}
	local inBlastRange = false
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and botPos:DistToSqr(h:WorldSpaceCenter()) <= blastRSqr then
			inBlastRange = true
			break
		end
	end
	if not inBlastRange and IsValid(tgt) and not tgt:IsPlayer() and botPos:DistToSqr(tgt:WorldSpaceCenter()) <= blastRSqr then
		inBlastRange = true
	end
	if inBlastRange then
		actions.Attack = true
	end

	local buttons = D3bot.Basics.ActionsToButtons(actions)
	bot:SetEyeAngles(aimAng)
	cmd:SetViewAngles(aimAng)
	cmd:SetForwardMove(forwardSpeed)
	cmd:SetSideMove(sideSpeed)
	cmd:SetButtons(buttons)
end

function HANDLER.ThinkFunction(bot)
	local mem = bot.D3bot_Mem
	if not mem or not bot:Alive() then return end
	local now = CurTime()
	local botPos = bot:GetPos()
	local wc = D3bot.WorldCache

	-- Acquire nearest living human within 650u
	if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers < now then
		mem.nextUpdateSurroundingPlayers = now + 0.5
		local humans = wc and wc.GetHumans() or {}
		local bestTarget = nil
		local bestDistSqr = 650 * 650
		for i = 1, #humans do
			local pl = humans[i]
			if IsValid(pl) and HANDLER.CanBeTgt(bot, pl) then
				local d2 = botPos:DistToSqr(pl:GetPos())
				if d2 < bestDistSqr and canFlyDirectly3D(bot, botPos, pl:WorldSpaceCenter(), pl) then
					bestDistSqr = d2
					bestTarget = pl
				end
			end
		end
		if bestTarget then
			bot:D3bot_SetTgtOrNil(bestTarget, false, nil)
		end
	end

	if not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
		HANDLER.RerollTarget(bot)
	end

	local hasLegalTarget = HANDLER.CanBeTgt(bot, mem.TgtOrNil) or mem.PosTgtOrNil or mem.NodeTgtOrNil
	if not hasLegalTarget then
		if not mem.NextNoTargetRetry or mem.NextNoTargetRetry < now then
			mem.NextNoTargetRetry = now + 1.0
			HANDLER.RerollTarget(bot)
			if HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
				bot:D3bot_UpdatePath(nil, nil, false)
			end
		end
	elseif bot:D3bot_ShouldRecomputePath() then
		bot:D3bot_UpdatePath(nil, nil, false)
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
	bot:D3bot_SetTgtOrNil(attacker, false, nil)
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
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
	end
end
