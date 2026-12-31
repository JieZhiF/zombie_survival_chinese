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
HANDLER.BarricadeAmbushTimeout = 12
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

local UNREACHABLE_TARGET_TTL = 12
local UNREACHABLE_HIGH_Z = 90
local UNREACHABLE_CLOSE_XY_SQR = 260 * 260

local function botCanReachHigh(bot)
	local ct = D3bot.ClassTraits
	if not ct or not ct.HasTrait then return false end
	return ct.HasTrait(bot, "climb")
		or ct.HasTrait(bot, "pounce")
		or ct.HasTrait(bot, "wisp_fly")
		or ct.HasTrait(bot, "ranged")
end

local function isTargetTemporarilyIgnored(vol, tgt, now)
	local map = vol and vol.UnreachableTargets
	if not map or not tgt then return false end
	local untilT = map[tgt]
	if not untilT then return false end
	if not IsValid(tgt) or untilT <= now then
		map[tgt] = nil
		return false
	end
	return true
end

local function markTargetUnreachable(vol, tgt, now, ttl)
	if not vol or not IsValid(tgt) then return end
	local map = vol.UnreachableTargets
	if not map then
		map = {}
		vol.UnreachableTargets = map
	end
	map[tgt] = now + (ttl or UNREACHABLE_TARGET_TTL)
end

local function isVerticallyUnreachable(bot, botPos, tgtPos)
	if not botPos or not tgtPos then return false end
	if botCanReachHigh(bot) then return false end
	local dz = tgtPos.z - botPos.z
	if dz <= UNREACHABLE_HIGH_Z then return false end
	local dx = tgtPos.x - botPos.x
	local dy = tgtPos.y - botPos.y
	return (dx * dx + dy * dy) <= UNREACHABLE_CLOSE_XY_SQR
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
	local bestHuman = nil
	local bestDistSqr = math.huge
	for i = 1, #humans do
		local pl = humans[i]
		if IsValid(pl) then
			local d2 = botPos:DistToSqr(pl:GetPos())
			if d2 >= minSqr and d2 <= maxSqr and d2 < bestDistSqr and bot:D3bot_CanSeeTarget(nil, pl) then
				bestDistSqr = d2
				bestHuman = pl
			end
		end
	end
	return bestHuman, bestDistSqr
end

---Compute gravity-compensated ballistic aim angle for projectile throwers using D3bot.GetTrajectories.
local function computeBallisticAim(origin, targetPos, projSpeed)
	if not origin or not targetPos then return nil end
	if D3bot.GetTrajectories and projSpeed and projSpeed > 50 then
		local trajs = D3bot.GetTrajectories(projSpeed, origin, targetPos, 2)
		if trajs and trajs[1] then
			local t = trajs[1]
			return Angle(-math.deg(t.pitch), math.deg(t.yaw), 0)
		end
	end
	local diff = targetPos - origin
	if diff:LengthSqr() < 1 then return nil end
	local ang = diff:Angle()
	-- Fallback gentle gravity lift when target is at extreme range beyond ballistic apex
	local dist = diff:Length()
	if projSpeed and projSpeed > 50 then
		local liftDeg = math.Clamp((dist / projSpeed) * 14, 0, 32)
		ang.p = math.Clamp(ang.p - liftDeg, -65, 65)
	end
	return ang
end

---Execute modular class-specific abilities driven by D3bot.ClassTraits.
---Returns updated (aimAngle, forwardSpeed, sideSpeed).
local function executeClassAbilities(bot, mem, actions, facesHindrance, minorStuck, majorStuck, aimAngle, forwardSpeed, sideSpeed)
	local ct = D3bot.ClassTraits
	if not ct then return aimAngle, forwardSpeed, sideSpeed end
	local info = ct.GetBotClassInfo(bot)
	if not info or not info.Traits then return aimAngle, forwardSpeed, sideSpeed end

	local traits = info.Traits
	local vol = mem.Volatile
	local now = CurTime()
	local botPos = bot:GetPos()
	local shootPos = bot:GetShootPos()
	local wep = bot:GetActiveWeapon()

	-- 0. Chem Burster: NEVER detonate on wall hindrance; only trigger irreversible 2.1s charge near humans/barricade!
	if traits.chem_burster then
		local charging = IsValid(wep) and wep.GetChargeStart and (wep:GetChargeStart() > 0)
		actions.Attack = false
		if charging then
			actions.Duck = false
		else
			local closeHuman = findVisibleHumanInRange(bot, 0, 260)
			if closeHuman then
				actions.Attack = true
			elseif IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos
				and botPos:DistToSqr(mem.BarricadeAttackPos) <= 115 * 115 then
				local _, nearestHumanDist = D3bot.ZS.GetClosestHuman(botPos)
				if nearestHumanDist <= 380 then
					actions.Attack = true
				end
			end
		end
		return aimAngle, forwardSpeed, sideSpeed
	end

	-- 1. Death Boss: 1200u single-target harvest (NEVER double-tap Reload while channeling!) + skeleton nests
	if traits.death_boss then
		local isTeleporting = IsValid(wep) and wep.IsTeleporting and wep:IsTeleporting()
		actions.Reload = false
		if isTeleporting then
			-- Stay locked until the harvest channel completes; do NOT press Reload (cancels it!)
			-- Keep looking at the locked human so a last-moment LOS break is less likely from the bot turning away.
			local locked = wep.GetTeleportTarget and wep:GetTeleportTarget()
			if IsValid(locked) then
				local tPos = locked:WorldSpaceCenter()
				bot:D3bot_AngsRotateTo((tPos - shootPos):Angle(), 0.7)
				aimAngle = mem.Angs
			end
			forwardSpeed = 0
			sideSpeed = 0
			actions.Attack = false
			actions.Attack2 = false
			return aimAngle, forwardSpeed, sideSpeed
		end

		local nextTele = 0
		if IsValid(wep) then
			nextTele = (wep.GetTeleportReady and wep:GetTeleportReady()) or wep.NextTeleport or 0
		end
		if nextTele <= now and (vol.NextDeathTeleTry or 0) <= now then
			local teleTgt = findVisibleHumanInRange(bot, 220, 1150)
			if IsValid(teleTgt) then
				local tPos = teleTgt:WorldSpaceCenter()
				local desiredAng = (tPos - shootPos):Angle()
				bot:D3bot_AngsRotateTo(desiredAng, 0.55)
				aimAngle = mem.Angs
				if bot:D3bot_IsLookingAt(tPos, 0.96) then
					actions.Reload = true
					vol.NextDeathTeleTry = now + 2.0
				end
			end
		end

		-- Throw reinforced skeleton nests (Attack2) at medium/long range or against barricades
		if (vol.NextDeathSummon or 0) <= now then
			local visHuman = findVisibleHumanInRange(bot, 150, 900)
			if visHuman or IsValid(mem.BarricadeAttackEntity) then
				vol.NextDeathSummon = now + 2.0
				actions.Attack2 = true
			end
		end
		return aimAngle, forwardSpeed, sideSpeed
	end

	-- 2. humantraitor: IN_RELOAD "穿心剑" (6s invuln + 300u AOE, 120s CD) ONLY within 280u of visible humans!
	if traits.humantraitor then
		actions.Reload = false
		if (vol.NextTraitorUltCheck or 0) <= now then
			vol.NextTraitorUltCheck = now + 0.35
			local closeHuman, d2 = findVisibleHumanInRange(bot, 0, 280)
			local lowHp = bot:Health() < (bot:GetMaxHealth() * 0.80)
			if closeHuman and (lowHp or d2 <= 220 * 220) then
				actions.Reload = true
				vol.NextTraitorUltCheck = now + 5.0
			end
		end
		return aimAngle, forwardSpeed, sideSpeed
	end

	-- 3. Ranged flesh / poison / frost / bone throwers (Ghoul, Elder/Noxious/Frigid, Frigid Revenant,
	--    Vile Bloated, Poison/Wild Poison Zombie, Bonemesh, Doom/Extinction Crab)
	--    Enforces LOS + parabolic gravity elevation; NEVER fires Doom/Extinction Crab self-root at point-blank!
	if traits.ranged_flesh and info.RangedProfile then
		local prof = info.RangedProfile
		if (vol.NextRangedThrow or 0) <= now then
			local throwTargetPos = nil
			local visHuman = findVisibleHumanInRange(bot, prof.minRange, prof.maxRange)
			if IsValid(visHuman) then
				throwTargetPos = visHuman:WorldSpaceCenter() + visHuman:GetVelocity() * 0.35
			elseif prof.antiCade and IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos then
				local bDistSqr = botPos:DistToSqr(mem.BarricadeAttackPos)
				if bDistSqr >= (prof.minRange * 0.5) ^ 2 and bDistSqr <= prof.maxRange * prof.maxRange then
					throwTargetPos = mem.BarricadeAttackPos
				end
			end

			if throwTargetPos then
				local bAng = computeBallisticAim(shootPos, throwTargetPos, prof.speed)
				if bAng then
					bot:D3bot_AngsRotateTo(bAng, 0.65)
					aimAngle = mem.Angs
				end
				actions.Attack2 = true
				vol.NextRangedThrow = now + (prof.cd or 3.5) + math.random() * 0.8
			end
		end
	end

	-- 4. Giga Gore / Shadow Child: NEVER disable melee on barricades; throw babies at mid-range; use Reload 150u AoE cry!
	if traits.giga_baby_throw then
		if (vol.NextGigaCry or 0) <= now then
			local cryHuman = findVisibleHumanInRange(bot, 0, 150)
			if cryHuman then
				actions.Reload = true
				vol.NextGigaCry = now + 8.5
			end
		end

		if (vol.NextBabyThrow or 0) <= now then
			local visHuman = findVisibleHumanInRange(bot, 180, 750)
			if IsValid(visHuman) and not facesHindrance then
				local tPos = visHuman:WorldSpaceCenter()
				local bAng = computeBallisticAim(shootPos, tPos, 650)
				if bAng then
					bot:D3bot_AngsRotateTo(bAng, 0.55)
					aimAngle = mem.Angs
				end
				actions.Attack2 = true
				vol.NextBabyThrow = now + 3.0 + math.random() * 1.0
			end
		end
	end

	-- 5. Puke Pus: 35-projectile vomit barrage on IN_ATTACK (no melee!); requires visible human or active barricade
	if traits.pukepus_vomit then
		actions.Attack = false
		local vomitTargetPos = nil
		local visHuman, d2 = findVisibleHumanInRange(bot, 0, 520)
		if IsValid(visHuman) then
			vomitTargetPos = visHuman:WorldSpaceCenter() + visHuman:GetVelocity() * 0.25
			-- Hold comfortable mid-range standoff while vomiting instead of walking into shotgun barrels
			if d2 <= 320 * 320 and d2 >= 140 * 140 then
				forwardSpeed = 0
				sideSpeed = 0
			end
		elseif IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos
			and botPos:DistToSqr(mem.BarricadeAttackPos) <= 450 * 450 then
			vomitTargetPos = mem.BarricadeAttackPos
		end

		if vomitTargetPos then
			local bAng = computeBallisticAim(shootPos, vomitTargetPos, 680)
			if bAng then
				bot:D3bot_AngsRotateTo(bAng, 0.5)
				aimAngle = mem.Angs
			end
			actions.Attack = true
		end
	end

	-- 6. Shade / Frost Shade: LOS-gated rock/ice summon, aim-before-throw, standoff distance & prop grab
	if traits.shade_throw then
		local controlClass = (info.Name == "Frost Shade") and "env_frostshadecontrol" or "env_shadecontrol"
		local hasRock = false
		if (vol.NextShadeScan or 0) <= now then
			vol.NextShadeScan = now + 0.2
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

		local shieldActive = bot.ShadeShield and IsValid(bot.ShadeShield)
		local throwTargetPos = nil
		local visHuman, d2 = findVisibleHumanInRange(bot, 0, 680)
		if IsValid(visHuman) then
			throwTargetPos = visHuman:WorldSpaceCenter() + visHuman:GetVelocity() * 0.25
			-- Hold mid-range standoff when target is visible and clear
			if d2 >= 200 * 200 and d2 <= 440 * 440 then
				forwardSpeed = 0
			end
		elseif IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos
			and botPos:DistToSqr(mem.BarricadeAttackPos) <= 520 * 520 then
			throwTargetPos = mem.BarricadeAttackPos
		end

		actions.Attack = false
		if throwTargetPos and not shieldActive then
			local bAng = computeBallisticAim(shootPos, throwTargetPos, 1000)
			if bAng then
				bot:D3bot_AngsRotateTo(bAng, 0.55)
				aimAngle = mem.Angs
			end
			if hasRock then
				if (vol.NextShadeThrow or 0) <= now and bot:D3bot_IsLookingAt(throwTargetPos, 0.90) then
					vol.NextShadeThrow = now + 0.75
					actions.Attack = true
				end
			else
				if (vol.NextShadeReload or 0) <= now then
					vol.NextShadeReload = now + 1.1
					actions.Reload = true
				end
			end
		end
	end

	-- 7. Shade / Frost Shade / 噩梦屠夫 Shift Shield (IN_SPEED toggle — pulse 1 tick, NEVER hold continuously!)
	if traits.shade_shield and bot:IsOnGround() then
		local shieldActive = bot.ShadeShield and IsValid(bot.ShadeShield)
		local recentlyHit = vol.LastDamagedAt and (now - vol.LastDamagedAt < 1.5)
		local shieldReady = (not bot.NextShield or bot.NextShield <= now) and (vol.NextShieldPulse or 0) <= now
		if shieldReady then
			local visHuman, d2 = findVisibleHumanInRange(bot, 0, 750)
			if not shieldActive and recentlyHit and IsValid(visHuman) and d2 >= 160 * 160 and not vol.ShadeHasRock then
				actions.AltUse = true
				vol.NextShieldPulse = now + 0.9
			elseif shieldActive and ((not recentlyHit and (not vol.LastDamagedAt or now - vol.LastDamagedAt > 3.5))
				or (IsValid(visHuman) and d2 < 120 * 120)) then
				actions.AltUse = true
				vol.NextShieldPulse = now + 0.9
			end
		end
	end

	-- 8. Charger: IN_ATTACK2 critical charge along clear line at visible human or barricade (160-650u)
	if traits.charger_charge and bot:IsOnGround() then
		local isCharging = IsValid(wep) and ((wep.IsCharging and wep:IsCharging()) or (wep.GetChargeStart and wep:GetChargeStart() > 0))
		if not isCharging and (vol.NextChargeCheck or 0) <= now then
			vol.NextChargeCheck = now + 0.35
			local chargeTargetPos = nil
			local visHuman = findVisibleHumanInRange(bot, 160, 650)
			if IsValid(visHuman) then
				chargeTargetPos = visHuman:WorldSpaceCenter()
			elseif IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos then
				local bd2 = botPos:DistToSqr(mem.BarricadeAttackPos)
				if bd2 >= 140 * 140 and bd2 <= 520 * 520 then
					chargeTargetPos = mem.BarricadeAttackPos
				end
			end
			if chargeTargetPos then
				local cAng = (chargeTargetPos - shootPos):Angle()
				bot:D3bot_AngsRotateTo(cAng, 0.55)
				aimAngle = mem.Angs
				if bot:D3bot_IsLookingAt(chargeTargetPos, 0.90) then
					actions.Attack2 = true
					vol.NextChargeCheck = now + 2.5
				end
			end
		end
	end

	-- 9. Devourer & 噩梦屠夫: grapple hook visible human at 200-850 range WITH explicit aim-on-target!
	if traits.devourer_grapple then
		if (vol.NextGrappleCheck or 0) <= now then
			vol.NextGrappleCheck = now + 0.35
			local target = findVisibleHumanInRange(bot, 200, 850)
			vol.GrappleTarget = target
		end
		if IsValid(vol.GrappleTarget) and bot:D3bot_CanSeeTarget(nil, vol.GrappleTarget) then
			local tPos = vol.GrappleTarget:WorldSpaceCenter() + vol.GrappleTarget:GetVelocity() * 0.2
			local gAng = (tPos - shootPos):Angle()
			bot:D3bot_AngsRotateTo(gAng, 0.65)
			aimAngle = mem.Angs
			if bot:D3bot_IsLookingAt(tPos, 0.94) then
				actions.Attack2 = true
			end
		else
			vol.GrappleTarget = nil
		end
	end

	-- 10. Wraith / Tormented Wraith: hold IN_SPEED to stealth-approach at 180-600u; Tormented Wraith fast Attack2 claw!
	if traits.wraith_stealth then
		local visHuman, d2 = findVisibleHumanInRange(bot, 0, 620)
		if IsValid(visHuman) and d2 >= 180 * 180 and not actions.Attack then
			actions.Speed = true
		end
		if traits.tormented_wraith and IsValid(visHuman) and d2 <= 95 * 95 then
			-- Prefer fast 0.4s right-click claw against moving humans
			if visHuman:GetVelocity():Length2DSqr() > 80 * 80 then
				actions.Attack = false
				actions.Attack2 = true
			end
		end
	end

	-- 11. Iron Armor: trigger server-side zs_ironarmor_skill honeycomb shield when taking gunfire
	if traits.iron_armor_shield then
		local recentlyHit = vol.LastDamagedAt and (now - vol.LastDamagedAt < 1.0)
		local readyAt = bot.NextIronArmorSkill or 0
		if recentlyHit and readyAt <= now and concommand and concommand.Run then
			concommand.Run(bot, "zs_ironarmor_skill", {}, "")
		end
	end

	-- 12. Howler: 240u AoE warcry (50% DR + 80u ally buff + 240u human freeze/disarm)
	if traits.howler_howl then
		if (vol.NextHowlCheck or 0) <= now then
			vol.NextHowlCheck = now + 0.35
			local closeHuman = findVisibleHumanInRange(bot, 0, 240)
			if closeHuman then
				actions.Attack2 = true
				vol.NextHowlCheck = now + 1.5
			end
		end
	end

	-- 13. The Butcher: IN_RELOAD 30s 4x attack speed bloodlust when closing in on living humans
	if traits.butcher_bloodlust then
		if (vol.NextBloodlustCheck or 0) <= now then
			vol.NextBloodlustCheck = now + 0.5
			local closeHuman = findVisibleHumanInRange(bot, 0, 280)
			if closeHuman then
				actions.Reload = true
				vol.NextBloodlustCheck = now + 4.0
			end
		end
	end

	-- 14. Legacy optional addon traits (Tank / Undertaker / Zombine / Disguise Zombie)
	if traits.tank_rock then
		if (vol.NextTankRock or 0) <= now then
			vol.NextTankRock = now + 3.0 + math.random() * 1.5
			local target = findVisibleHumanInRange(bot, 220, 950)
			if target or facesHindrance then
				actions.Attack2 = true
			end
		end
	end
	if traits.undertaker_dart then
		if (vol.NextDartCheck or 0) <= now then
			vol.NextDartCheck = now + 1.5
			local target = findVisibleHumanInRange(bot, 180, 800)
			if target then
				actions.Attack2 = true
			end
		end
	end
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
	if traits.disguise then
		if (vol.NextDisguiseCheck or 0) <= now then
			vol.NextDisguiseCheck = now + 4.0
			if IsValid(mem.TgtOrNil) and botPos:DistToSqr(mem.TgtOrNil:GetPos()) > 220 * 220 then
				actions.Reload = true
			end
		end
	end

	-- 15. Large hull bosses: duck when stuck or facing doorways/hindrances
	if traits.large_hull_duck then
		if facesHindrance or minorStuck or majorStuck then
			actions.Duck = true
		end
	end

	-- 16. Door opener bosses (Doom Crab, Extinction Crab, huge bosses): USE doors instead of punching them
	--     (unless the door is nailed or already escalated to BarricadeAttackEntity)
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
			local ent = tr.Entity
			local cls = ent:GetClass()
			local nailed = (ent.IsNailed and ent:IsNailed()) or (ent.GetNumNails and ent:GetNumNails() > 0)
			local lockedToBreak = (mem.BarricadeAttackEntity == ent) and ((mem.BarricadeLockUntil or 0) > now)
			if not nailed and not lockedToBreak
				and (cls == "prop_door_rotating" or cls == "func_door_rotating" or cls == "func_door") then
				actions.Use = true
				actions.Attack = false
			end
		end
	end

	-- 17. Fallback Boss specials ONLY for bosses without dedicated ability handlers above
	if traits.boss_special
		and not traits.giga_baby_throw
		and not traits.shade_throw
		and not traits.death_boss
		and not traits.humantraitor
		and not traits.pukepus_vomit
		and not traits.bonemesh_throw
		and not traits.crab_bone_throw
		and not traits.devourer_grapple
		and not traits.howler_howl
		and not traits.butcher_bloodlust
		and not traits.wisp_fly
		and not traits.iron_armor_shield then
		if (vol.NextBossSpecialCheck or 0) <= now then
			vol.NextBossSpecialCheck = now + 0.45
			local closeHuman = findVisibleHumanInRange(bot, 0, 180)
			vol.BossShouldSpecial = (closeHuman ~= nil)
		end
		if vol.BossShouldSpecial then
			actions.Attack2 = true
		end
	end

	return aimAngle, forwardSpeed, sideSpeed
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
	-- Effective barricade attacks already reset stuck via `lastDmg <= 4s` above; do not let unreachable barricade locks suppress suicide forever.
	if stage < 1 and elapsed >= 6 then
		return "retarget"
	end
	if state.suicideEnabled ~= false and elapsed >= suicideSec then
		return "suicide"
	end
	return "none"
end

---Find a clear neighbor nav node 120-400u away (satisfying Boss hull width/height) to gently unstick a Boss bot without suiciding.
---Falls back to nearest node only when no neighbor candidate in 120-400u is clear.
local function tryWarpBossToNavNode(bot)
	local nav = D3bot.NavGraph
	if not nav or not nav.GetNearestNode or not nav.GetNodePos then return false end
	local botPos = bot:GetPos()
	local startNode = nav.GetNearestNode(botPos)
	if not startNode then return false end

	local mem = bot.D3bot_Mem
	local hullWidth = (mem and mem.HullWidth) or 32
	local crouchHeight = (mem and mem.CrouchHeight) or 36
	local mins, maxs = bot:GetHull()
	mins = mins or Vector(-16, -16, 0)
	maxs = maxs or Vector(16, 16, 72)

	local function isNodeClearForBoss(node)
		local pos = nav.GetNodePos(node)
		if not pos then return nil end
		local params = nav.GetNodeParams and nav.GetNodeParams(node) or nil
		if params then
			local maxH = tonumber(params.MaxHeight)
			if maxH and maxH < crouchHeight then return nil end
			local maxW = tonumber(params.MaxWidth)
			if maxW and maxW < hullWidth then return nil end
		end
		if hullWidth > 36 and node.GetSizeX and node.GetSizeY then
			local sx, sy = node:GetSizeX(), node:GetSizeY()
			if sx and sy and math.max(sx, sy) < hullWidth * 0.85 then
				return nil
			end
		end
		local dest = pos + Vector(0, 0, 8)
		local tr = util.TraceHull({
			start = dest,
			endpos = dest + Vector(0, 0, 4),
			mins = mins,
			maxs = maxs,
			filter = bot,
			mask = MASK_PLAYERSOLID,
		})
		if tr.Hit then return nil end
		return dest
	end

	-- 2-hop BFS over nav neighbors to pick a clear node 120-400u away (biased toward target if valid)
	local tgtPos = (mem and IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or (mem and mem.PosTgtOrNil) or nil
	local bestDest, bestScore = nil, math.huge
	if nav.ForEachNeighbor then
		local visited = {}
		local keyFn = nav.GetNodeKey or function(n) return n end
		visited[keyFn(startNode)] = true
		local hop1 = {}
		nav.ForEachNeighbor(startNode, function(nbr)
			local k = keyFn(nbr)
			if not visited[k] then
				visited[k] = true
				hop1[#hop1 + 1] = nbr
			end
		end)
		local candidates = {}
		for i = 1, #hop1 do
			candidates[#candidates + 1] = hop1[i]
			nav.ForEachNeighbor(hop1[i], function(nbr2)
				local k2 = keyFn(nbr2)
				if not visited[k2] then
					visited[k2] = true
					candidates[#candidates + 1] = nbr2
				end
			end)
		end
		for i = 1, #candidates do
			local cand = candidates[i]
			local cPos = nav.GetNodePos(cand)
			if cPos then
				local d2 = botPos:DistToSqr(cPos)
				if d2 >= 120 * 120 and d2 <= 400 * 400 then
					local dest = isNodeClearForBoss(cand)
					if dest then
						local score = tgtPos and dest:DistToSqr(tgtPos) or d2
						if score < bestScore then
							bestScore = score
							bestDest = dest
						end
					end
				end
			end
		end
	end

	if not bestDest then
		bestDest = isNodeClearForBoss(startNode)
	end
	if not bestDest then return false end

	bot:SetPos(bestDest)
	return true
end
HANDLER.TryWarpBossToNavNode = tryWarpBossToNavNode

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

	-- Active barricade scan on hindrance (no 1.5s D3bot_LastDamage blind gap; probes along moveDir + EyeAngles)
	local scanMoveDir = nil
	if mem.NextNodeOrNil then
		local np = D3bot.Basics.GetNodePos(mem.NextNodeOrNil)
		if np then scanMoveDir = np - bot:GetPos() end
	elseif mem.PosTgtOrNil then
		scanMoveDir = mem.PosTgtOrNil - bot:GetPos()
	elseif IsValid(mem.TgtOrNil) then
		scanMoveDir = mem.TgtOrNil:GetPos() - bot:GetPos()
	end
	if D3bot.Basics.ScanBarricadeOnHindrance then
		D3bot.Basics.ScanBarricadeOnHindrance(bot, mem, facesHindrance == true, scanMoveDir)
	end

	-- Ambush behavior (DEC-04): travel via NavMesh (PosTgtOrNil set in ThinkFunction); only crouch & watch once arrived in 3D!
	local inAmbushStationary = false
	if isStandardZSMap() and vol.BehaviorState == "ambush" and vol.AmbushPosition then
		local botPos = bot:GetPos()
		local dx = vol.AmbushPosition.x - botPos.x
		local dy = vol.AmbushPosition.y - botPos.y
		local dz = vol.AmbushPosition.z - botPos.z
		if (dx * dx + dy * dy) <= 55 * 55 and math.abs(dz) <= 48 then
			inAmbushStationary = true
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
		else
			-- Walking to ambush spot via NavMesh: do not blindly swing along the way unless clearing a locked barricade
			if not IsValid(mem.BarricadeAttackEntity) then
				actions.Attack = false
			end
		end
	end

	-- Execute modular class traits (all 75 zombie_survival_change classes)
	aimAngle, forwardSpeed, sideSpeed = executeClassAbilities(
		bot, mem, actions, facesHindrance, minorStuck, majorStuck, aimAngle, forwardSpeed, sideSpeed
	)

	-- Unified net-displacement staged stuck recovery (stage 1: retarget & repath; stage 2: suicide / Boss clear-neighbor warp)
	local isBaby = bot.D3bot_IsBabyBot and bot:D3bot_IsBabyBot() or false
	local isBoss = D3bot.ClassTraits and D3bot.ClassTraits.IsBoss(bot:GetZombieClass()) or false
	local validAmbushWait = inAmbushStationary == true
		and vol.AmbushStartTime ~= nil
		and (CurTime() - vol.AmbushStartTime) <= HANDLER.BarricadeAmbushTimeout
	if D3bot.Basics.UpdateStuckRecovery then
		D3bot.Basics.UpdateStuckRecovery(bot, mem, actions, facesHindrance == true, majorStuck == true, {
			skipStuck = validAmbushWait,
			isBoss = isBoss,
			isBaby = isBaby,
			onRetarget = function(b)
				local bmem = b and b.D3bot_Mem
				local bvol = bmem and bmem.Volatile
				if bvol and bmem and IsValid(bmem.TgtOrNil) then
					markTargetUnreachable(bvol, bmem.TgtOrNil, CurTime(), UNREACHABLE_TARGET_TTL)
				end
				HANDLER.RerollTarget(b)
			end,
			onWarp = tryWarpBossToNavNode,
		})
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
	if D3bot.Influence and D3bot.Influence.GetFlankCost then
		return D3bot.Influence.GetFlankCost(node, linkedNode, link)
	end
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
				local recastActive = D3bot.NavGraph and D3bot.NavGraph.IsRecastReady and D3bot.NavGraph.IsRecastReady()
				local initCostFn = (mem.UtilityFlankActive or (not recastActive and mem.ConsidersPathLethality)) and lethalPathCostFunction or nil
				bot:D3bot_UpdatePath(initCostFn, nil)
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

	-- 2. Phase 1 Utility AI (IAUS) + Lightweight HTN Tactical Brain (falls back cleanly if disabled/unloaded)
	local utilityHandled = false
	if D3bot.UtilityBrain and D3bot.UseUtilityBrain ~= false and D3bot.UtilityBrain.EvaluateThink then
		utilityHandled = D3bot.UtilityBrain.EvaluateThink(bot, HANDLER) == true
	end

	-- Legacy staggered Barricade Ambush path (only when UtilityBrain is disabled or unloaded in isolated tests)
	local isBoss = D3bot.ClassTraits and D3bot.ClassTraits.IsBoss(bot:GetZombieClass())
	if not utilityHandled and isStandardZSMap() and not isBoss and dir then
		local state = vol.BehaviorState or "normal"
		local checkInterval = (state == "ambush") and 0.1 or 0.4
		if (vol.NextBehaviorCheck or 0) <= now then
			vol.NextBehaviorCheck = now + checkInterval
			local currentWave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 0

			if state == "normal" and not vol.AmbushTriggered and dir.ShouldStartAmbush(bot) then
				local _, nearestDist = D3bot.ZS.GetClosestHuman(botPos)
				local recentlyHurt = vol.LastDamagedAt and (now - vol.LastDamagedAt < 4.0)
				local breakingCade = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now
				-- Block entering ambush while actively in combat (<350u human, recent damage, or breaching barricade)
				if nearestDist > 350 and not recentlyHurt and not breakingCade then
					vol.AmbushTriggered = true
					vol.AmbushWave = currentWave
					vol.BehaviorState = "ambush"
					vol.AmbushStartTime = now
					vol.AmbushPosition = nil
					vol.NextBehaviorCheck = now + 0.1
					dir.RequestAmbushSpot(bot)
					local spot = dir.GetAmbushSpot and dir.GetAmbushSpot(bot) or nil
					if spot then
						vol.AmbushPosition = spot
						bot:D3bot_SetPosTgtOrNil(spot, 45)
						mem.ForceRecomputePath = true
					end
				end
			elseif state == "ambush" then
				if not vol.AmbushPosition then
					local spot = dir.GetAmbushSpot(bot)
					if spot then
						vol.AmbushPosition = spot
						-- Route to ambush spot via NavMesh instead of straight-line wall slamming!
						bot:D3bot_SetPosTgtOrNil(spot, 45)
						mem.ForceRecomputePath = true
					else
						dir.RequestAmbushSpot(bot)
					end
				elseif mem.PosTgtOrNil ~= vol.AmbushPosition then
					bot:D3bot_SetPosTgtOrNil(vol.AmbushPosition, 45)
					mem.ForceRecomputePath = true
				end

				local shouldEnd = false
				local gm = GAMEMODE
				local waveInactive = gm and gm.GetWaveActive and not gm:GetWaveActive()
				local recentlyHurt = vol.LastDamagedAt and vol.AmbushStartTime and (vol.LastDamagedAt >= vol.AmbushStartTime)
				if waveInactive or recentlyHurt then
					shouldEnd = true
				elseif (not vol.AmbushPosition) and vol.AmbushStartTime and (now - vol.AmbushStartTime > 4.0) then
					-- 4 秒内找不到有效伏击点则立刻放弃伏击，避免发呆
					shouldEnd = true
				else
					local visHuman = findVisibleHumanInRange(bot, 0, 450)
					if visHuman then
						shouldEnd = true
					else
						local _, nearDist = D3bot.ZS.GetClosestHuman(botPos)
						if nearDist and nearDist <= 220 then
							shouldEnd = true
						end
					end
				end
				if not shouldEnd and vol.AmbushStartTime and (now - vol.AmbushStartTime > HANDLER.BarricadeAmbushTimeout) then
					shouldEnd = true
				end

				if shouldEnd then
					vol.BehaviorState = "normal"
					vol.AmbushPosition = nil
					vol.AmbushStartTime = nil
					dir.ClearAmbush(bot)
					if mem.PosTgtOrNil then
						mem.PosTgtOrNil = nil
						mem.PosTgtProximity = nil
					end
					HANDLER.RerollTarget(bot)
					mem.ForceRecomputePath = true
				end
			end

			if vol.AmbushWave and currentWave ~= vol.AmbushWave then
				vol.AmbushTriggered = nil
				vol.AmbushWave = nil
			end
		end
	end

	-- 3. Zero-delay target validity check & 0.25s hysteresis nearby human scan (DEC-02)
	local inAmbush = vol.BehaviorState == "ambush"
	if not hasLockedNestTarget and not inAmbush then
		-- Zero-delay per-tick target alive/legal check (no 1s corpse-slashing lag!)
		if mem.TgtOrNil and not HANDLER.CanBeTgt(bot, mem.TgtOrNil) then
			HANDLER.RerollTarget(bot)
		end

		if not mem.nextUpdateSurroundingPlayers or mem.nextUpdateSurroundingPlayers <= now then
			mem.nextUpdateSurroundingPlayers = now + 0.25

			local curTgt = mem.TgtOrNil
			local curIsPlayer = IsValid(curTgt) and curTgt:IsPlayer() and HANDLER.CanBeTgt(bot, curTgt)
			local curIgnored = curIsPlayer and isTargetTemporarilyIgnored(vol, curTgt, now)
			local hasCurWaypoint = mem.NextNodeOrNil ~= nil or (mem.RemainingNodes and mem.RemainingNodes[1] ~= nil)
			local curHighBlocked = curIsPlayer and not hasCurWaypoint and isVerticallyUnreachable(bot, botPos, curTgt:GetPos())
			local curVisible = curIsPlayer and bot:D3bot_CanSeeTargetCached()
			local curWalkable = curIsPlayer and (bot.D3bot_CanWalkDirectlyToCached and bot:D3bot_CanWalkDirectlyToCached() or curVisible)
			local blockedByCade = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now
			local curScore = math.huge
			if curIsPlayer then
				local curDist = botPos:Distance(curTgt:GetPos())
				local curRescuing = dir and dir.IsRescuing and dir.IsRescuing(curTgt)
				local base = curRescuing and (curDist * 0.35) or curDist
				-- Hysteresis bonus (0.75x) only when current target is genuinely reachable;
				-- if behind a wall/barricade or temporarily unreachable/high-ledge with no path, yield to reachable humans!
				if curIgnored or curHighBlocked then
					curScore = base + 1200
				elseif curWalkable and not blockedByCade then
					curScore = base * 0.75
				elseif curVisible and not blockedByCade then
					curScore = base * 0.9
				else
					curScore = base + 400
				end
			end

			local humans = wc and wc.GetHumans() or {}
			local bestTarget = nil
			local bestScore = curScore
			for i = 1, #humans do
				local pl = humans[i]
				if IsValid(pl) and HANDLER.CanBeTgt(bot, pl) then
					local plPos = pl:GetPos()
					local skipUnreachable = (pl ~= curTgt) and (
						isTargetTemporarilyIgnored(vol, pl, now)
						or isVerticallyUnreachable(bot, botPos, plPos)
					)
					if not skipUnreachable then
						local d2 = botPos:DistToSqr(plPos)
						if d2 < 650 * 650 and bot:D3bot_CanSeeTarget(nil, pl) then
							local isRescuing = dir and dir.IsRescuing and dir.IsRescuing(pl)
							local dist = math.sqrt(d2)
							local score = isRescuing and (dist * 0.35) or dist
							if pl == curTgt then
								score = curScore
							end
							if score < bestScore then
								bestScore = score
								bestTarget = pl
							end
						end
					end
				end
			end

			if bestTarget and bestTarget ~= curTgt then
				if curHighBlocked then
					markTargetUnreachable(vol, curTgt, now, UNREACHABLE_TARGET_TTL)
				end
				bot:D3bot_SetTgtOrNil(bestTarget, false, nil)
				mem.ForceRecomputePath = true
			elseif curHighBlocked then
				markTargetUnreachable(vol, curTgt, now, UNREACHABLE_TARGET_TTL)
				HANDLER.RerollTarget(bot)
				mem.ForceRecomputePath = true
			end
		end
	end

	-- 4. Periodic offshoot refresh (activates gentle corner-sliding jitter in basics.lua)
	if not mem.nextUpdateOffshoot or mem.nextUpdateOffshoot <= now then
		mem.nextUpdateOffshoot = now + 0.5 + math.random() * 0.3
		if bot.D3bot_UpdateAngsOffshoot then
			bot:D3bot_UpdateAngsOffshoot(HANDLER.AngOffshoot)
		end
	end

	-- 5. Pathfinding via unified D3bot.NavGraph & Modular Influence Maps (reusable callback)
	-- When Recast 3D is active, use lethalPathCostFunction ONLY during active UtilityFlankActive
	-- so normal pursuit stays consistently on Recast 3D without Recast <-> D3botNav flip-flops.
	local recastActive = D3bot.NavGraph and D3bot.NavGraph.IsRecastReady and D3bot.NavGraph.IsRecastReady()
	local pathCostFn = (mem.UtilityFlankActive or (not recastActive and mem.ConsidersPathLethality)) and lethalPathCostFunction or nil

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
			local failTgt = mem.TgtOrNil
			if IsValid(failTgt) then
				local failPos = failTgt.GetPos and failTgt:GetPos() or nil
				local cantWalk = (bot.D3bot_CanWalkDirectlyTo and not bot:D3bot_CanWalkDirectlyTo(failTgt)) or false
				if isVerticallyUnreachable(bot, botPos, failPos) or cantWalk then
					markTargetUnreachable(vol, failTgt, now, UNREACHABLE_TARGET_TTL)
				end
			end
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
	local now = CurTime()
	local vol = mem.Volatile
	vol.LastDamagedAt = now

	-- Immediately cancel ambush on any damage (DEC-04) & sync UtilityBrain / HTN
	if vol.BehaviorState == "ambush" then
		vol.BehaviorState = "normal"
		vol.AmbushPosition = nil
		vol.AmbushStartTime = nil
		if D3bot.Director and D3bot.Director.ClearAmbush then
			D3bot.Director.ClearAmbush(bot)
		end
		if mem.PosTgtOrNil then
			mem.PosTgtOrNil = nil
			mem.PosTgtProximity = nil
		end
		if mem.UtilityIntent == "ambush_choke" then
			mem.UtilityIntent = "hunt_human"
			mem.UtilityIntentSince = now
		end
		if D3bot.UtilityBrain and D3bot.UtilityBrain.HTN then
			D3bot.UtilityBrain.HTN.Abort(mem)
		end
		mem.ForceRecomputePath = true
	end

	local attacker = dmg:GetAttacker()
	if D3bot.Influence and D3bot.Influence.RecordFireThreat and IsValid(attacker) and attacker:IsPlayer() and attacker:Team() ~= TEAM_UNDEAD then
		local dmgAmt = (dmg.GetDamage and dmg:GetDamage()) or 25
		D3bot.Influence.RecordFireThreat(bot:GetPos(), math.Clamp(dmgAmt / 120, 0.12, 0.6))
	end
	if not HANDLER.CanBeTgt(bot, attacker) then return end

	if isTargetTemporarilyIgnored(vol, attacker, now)
		and isVerticallyUnreachable(bot, bot:GetPos(), attacker:GetPos()) then
		return
	end

	if vol.NestSpawnTargetLockTime and vol.NestSpawnTargetLockTime > now then
		return
	end
	local curTgt = mem.TgtOrNil
	if IsValid(curTgt) and curTgt ~= attacker then
		local botPos = bot:GetPos()
		local curDistSqr = curTgt:GetPos():DistToSqr(botPos)
		local fixDistSqr = HANDLER.BotTgtFixationDistMin * HANDLER.BotTgtFixationDistMin
		local curVisible = bot:D3bot_CanSeeTargetCached()
		local blockedByCade = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now
		-- Only keep current target fixation if it is genuinely within 250u AND visible AND not blocked by a barricade
		if curDistSqr <= fixDistSqr and curVisible and not blockedByCade then
			local attackerDistSqr = attacker:GetPos():DistToSqr(botPos)
			if attackerDistSqr >= curDistSqr * 0.64 then
				return
			end
		end
	end
	bot:D3bot_SetTgtOrNil(attacker, false, nil)
	mem.ForceRecomputePath = true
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
	local mem = bot and bot.D3bot_Mem
	if mem and mem.Volatile then
		mem.Volatile.UnreachableTargets = nil
	end
	if D3bot.Director and D3bot.Director.ClearAmbush then
		D3bot.Director.ClearAmbush(bot)
	end
	bot:D3bot_RerollClass("auto")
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
		-- Only living, non-spectator humans are valid combat targets (ZSDowned ragdolls are dead/unhittable!)
		if target:Alive() and target:GetObserverMode() == OBS_MODE_NONE then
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

	local mem = bot.D3bot_Mem
	local vol = mem and mem.Volatile or nil
	local now = CurTime and CurTime() or 0

	local rawHumans = wc and wc.GetHumans() or D3bot.RemoveObsDeadTgts(team.GetPlayers(TEAM_HUMAN))
	local humans = {}
	local fallbackHumans = {}
	for i = 1, #rawHumans do
		local h = rawHumans[i]
		if IsValid(h) and h ~= bot then
			fallbackHumans[#fallbackHumans + 1] = h
			if not isTargetTemporarilyIgnored(vol, h, now) then
				humans[#humans + 1] = h
			end
		end
	end

	-- Downed humans are unhittable ragdolls in ZSDowned; do not route zombies to slash air over them.
	local downed = {}

	local sigils = {}
	local fallbackSigils = {}
	local deployables = {}
	local fallbackDeployables = {}
	if wc then
		local rawSigils = wc.GetSigils(true)
		for i = 1, #rawSigils do
			local s = rawSigils[i]
			if IsValid(s) then
				fallbackSigils[#fallbackSigils + 1] = s
				if not isTargetTemporarilyIgnored(vol, s, now) then
					sigils[#sigils + 1] = s
				end
			end
		end
		local rawDeps = wc.GetDeployables()
		for i = 1, #rawDeps do
			local dep = rawDeps[i]
			if IsValid(dep) then
				fallbackDeployables[#fallbackDeployables + 1] = dep
				if not isTargetTemporarilyIgnored(vol, dep, now) then
					deployables[#deployables + 1] = dep
				end
			end
		end
	end

	-- Only fall back to ignored targets when zero reachable alternatives remain on the map
	if #humans == 0 and #sigils == 0 and #deployables == 0 then
		humans = fallbackHumans
		sigils = fallbackSigils
		deployables = fallbackDeployables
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

	local bd = D3bot.BanditDirector
	local splitPct = (bd and bd.GetEffectiveObjectiveSplitPct) and bd.GetEffectiveObjectiveSplitPct(D3bot.ObjectiveSplitPct) or D3bot.ObjectiveSplitPct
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
