--[[
    DEbot 玩家元表扩展（寻路、路径推进与体型适配）

    游戏内位置：服务端由所有接管的僵尸与人类 Bot 在 Think / StartCommand 中调用
    文件位置：
        本文件    d3bot/sv_extend_player.lua    A* 预算寻路、Recast 3D 衔接、防钻窗代价与路径推进
        关联      d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  幸存者寻路调用方
                  d3bot/sv_zs_bot_handler/basics.lua    使用 NextNodeOrNil 执行步行与攀爬
                  其余见 docs/ai/index.md
    常改：
        人类避窗代价    humanWindowAvoidCost        寻路代价区，L809
        路径重算入口    meta:D3bot_UpdatePath       寻路核心区，L1037
        路径节点推进    meta:D3bot_UpdatePathProgress 推进判定区，L1218
    区域：
        1 记忆初始化与体型指标  2 视角与视线工具  3 避窗代价与 A* 预算
        4 路径重算与推进       5 职业刷新与重骰
]]

local meta = FindMetaTable("Player")

local function getNav()
	return D3bot.NavGraph
end

local function getCachedPlayers()
	if D3bot.WorldCache and D3bot.WorldCache.GetPlayers then
		return D3bot.WorldCache.GetPlayers()
	end
	return player.GetAll()
end

---Returns true if this bot is a boss-spawned baby zombie (Gore Child / Shadow Child).
---@return boolean
function meta:D3bot_IsBabyBot()
	return (self.D3bot_BabyBot == true) or (self.IsBabyBot == true) or (self.D3bot_BabyOwner ~= nil)
end

---Get attack position for the target entity.
---@param fraction number|nil 0: feet, 1: head (default 0.75)
---@param target GEntity|nil
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNil(fraction, target)
	local mem = self.D3bot_Mem
	local tgt = target or (mem and mem.TgtOrNil)
	if not tgt or not IsValid(tgt) then return nil end
	return tgt:IsPlayer() and LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) or tgt:WorldSpaceCenter()
end

---Linearly extrapolated future attack position.
---@param fraction number|nil
---@param t number
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNilFuture(fraction, t)
	local mem = self.D3bot_Mem
	local tgt = mem and mem.TgtOrNil
	if not tgt or not IsValid(tgt) then return nil end
	if tgt:IsPlayer() then
		return LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) + tgt:GetVelocity() * (t or 0)
	end
	return tgt:WorldSpaceCenter()
end

---Linearly extrapolated future attack position using physics velocity when available.
---@param fraction number|nil
---@param t number
---@return GVector|nil
function meta:D3bot_GetAttackPosOrNilFuturePlatforms(fraction, t)
	local mem = self.D3bot_Mem
	local tgt = mem and mem.TgtOrNil
	if not tgt or not IsValid(tgt) then return nil end
	local phys = tgt:GetPhysicsObject()
	if not IsValid(phys) then
		return self:D3bot_GetAttackPosOrNilFuture(fraction, t)
	end
	if tgt:IsPlayer() then
		return LerpVector(fraction or 0.75, tgt:GetPos(), tgt:EyePos()) + phys:GetVelocity() * (t or 0)
	end
	return tgt:WorldSpaceCenter()
end

function meta:D3bot_IsLookingAt(targetPos, conditionCos)
	return self:GetAimVector():Dot((targetPos - self:EyePos()):GetNormalized()) > (conditionCos or 0.95)
end

local CRAB_MIN_POUNCE_PITCH = math.asin(0.45)

function meta:D3bot_CanPounceToPos(pos)
	if not pos then return nil end

	local weapon = self:GetActiveWeapon()
	if not IsValid(weapon) then return nil end

	local mem = self.D3bot_Mem
	local isCrab = (mem and mem.IsCrab == true)
		or (weapon.HitRecovery ~= nil)
		or (weapon.PounceWindUp ~= nil)
		or (weapon.SpitWindUp ~= nil)

	-- Match real SWEP launch velocities: Poison/Barbed Headcrab = 470, Standard/Fast/Bloodsucker Headcrab = 450
	local baseVel = weapon.PounceVelocity
	if not baseVel then
		if weapon.PounceWindUp ~= nil or weapon.SpitWindUp ~= nil then
			baseVel = 470
		elseif isCrab then
			baseVel = 450
		else
			baseVel = 400
		end
	end

	local maxLegDmg = (GAMEMODE and GAMEMODE.MaxLegDamage) or 20
	local legFactor = (not isCrab and maxLegDmg > 0) and (1 - 0.5 * ((self.GetLegDamage and self:GetLegDamage() or 0) / maxLegDmg)) or 1
	local initVel = legFactor * baseVel

	local selfPos = self:GetPos()
	local trajectories = D3bot.GetTrajectories(initVel, selfPos, pos, 8)
	local resultTrajectories = {}
	for i = 1, #trajectories do
		local trajectory = trajectories[i]
		-- Headcrab SWEPs clamp vel.z = math.max(0.45, vel.z) on launch; reject flat trajectories that would overshoot.
		if not isCrab or (trajectory.pitch and trajectory.pitch >= CRAB_MIN_POUNCE_PITCH - 0.03) then
			local lastPoint = nil
			local hit = false
			for j = 1, #trajectory.points do
				local point = trajectory.points[j]
				if lastPoint then
					local tr = util.TraceEntity({
						start = point,
						endpos = lastPoint,
						mask = CONTENTS_SOLID + CONTENTS_GRATE + CONTENTS_MOVEABLE + CONTENTS_PLAYERCLIP,
					}, self)
					if tr.Hit and pos:DistToSqr(tr.HitPos) > 16 * 16 then
						hit = true
						break
					end
				end
				lastPoint = point
			end
			if not hit then
				resultTrajectories[#resultTrajectories + 1] = trajectory
			end
		end
	end
	if #resultTrajectories == 0 then return nil end
	return resultTrajectories
end

function meta:D3bot_CanSeeTargetCached(fraction, target)
	local mem = self.D3bot_Mem
	if not mem then return false end
	local now = CurTime()
	local cache = mem.CanSeeTargetCache
	if not cache or cache.ValidUntil < now then
		local res = self:D3bot_CanSeeTarget(fraction, target)
		if not cache then
			cache = {}
			mem.CanSeeTargetCache = cache
		end
		cache.ValidUntil = now + 0.25 + math.random() * 0.1
		cache.Result = res
	end
	return cache.Result
end

---Visibility hull trace using a local trace table and cached per-tick player filter
---(never mutates shared D3bot.BotSeeTr).
function meta:D3bot_CanSeeTarget(fraction, target)
	local attackPos = self:D3bot_GetAttackPosOrNil(fraction, target)
	if not attackPos then return false end

	local mem = self.D3bot_Mem
	if mem and mem.TgtNodeOrNil and mem.NodeOrNil ~= mem.TgtNodeOrNil then
		local nav = getNav()
		local tgtParams = nav and nav.GetNodeParams(mem.TgtNodeOrNil)
			or (mem.TgtNodeOrNil.Params)
		if tgtParams and tgtParams.See == "Disabled" then
			return false
		end
	end

	local baseTr = D3bot.BotSeeTr
	local trData = {
		start = self:EyePos(),
		endpos = attackPos,
		mins = baseTr and baseTr.mins or Vector(-15, -15, -15),
		maxs = baseTr and baseTr.maxs or Vector(15, 15, 15),
		mask = baseTr and baseTr.mask or MASK_PLAYERSOLID,
		filter = getCachedPlayers(),
	}
	return not util.TraceHull(trData).Hit
end

---Ground-level walkability check to prevent bots from abandoning NavMesh to charge straight into waist-high walls, windows, or railings.
---@param target GEntity|nil
---@return boolean
function meta:D3bot_CanWalkDirectlyTo(target)
	local mem = self.D3bot_Mem
	local tgt = target or (mem and mem.TgtOrNil)
	if not IsValid(tgt) then return false end

	if not self:D3bot_CanSeeTarget(nil, tgt) then
		return false
	end

	-- Pure unit-test environments without util.TraceHull fall back to visual LOS.
	if not (util and util.TraceHull) then
		return true
	end

	local botPos = self:GetPos()
	local tgtPos = tgt:GetPos()
	local maxStepUp = ((mem and mem.JumpHeight) or 30) + 18
	if (tgtPos.z - botPos.z) > maxStepUp then
		return false
	end

	-- 向下大落差（>140u 且非贴脸）禁止抛弃导航直接冲向阳台/断崖
	local hdx, hdy = tgtPos.x - botPos.x, tgtPos.y - botPos.y
	local horizSqr = hdx * hdx + hdy * hdy
	if (botPos.z - tgtPos.z) > 140 and horizSqr > (48 * 48) then
		return false
	end

	local hullHeight = (mem and mem.Height) or 72
	local topZ = math.max(24, math.min(hullHeight - 18, 52))
	local halfW = math.min(15, math.max(6, ((mem and mem.HullWidth) or 32) * 0.45))

	local tr = util.TraceHull({
		start = Vector(botPos.x, botPos.y, botPos.z + 18),
		endpos = Vector(tgtPos.x, tgtPos.y, tgtPos.z + 18),
		mins = Vector(-halfW, -halfW, 0),
		maxs = Vector(halfW, halfW, topZ),
		mask = MASK_PLAYERSOLID,
		filter = getCachedPlayers(),
	})
	if tr.Hit then
		-- Allow direct approach if the blocking hit is the target entity itself (e.g. sigil/turret/barricade objective).
		if IsValid(tr.Entity) and tr.Entity == tgt then
			return true
		end
		return false
	end

	-- 隔沟/隔天井检验：仅在确认脚下存在真实地面且水平跨度 >96u 时，校验中点下方 120u 内有连续地面支撑
	if horizSqr > (96 * 96) and util and util.TraceLine then
		local footGround = util.TraceLine({
			start = Vector(botPos.x, botPos.y, botPos.z + 8),
			endpos = Vector(botPos.x, botPos.y, botPos.z - 24),
			mask = MASK_SOLID_BRUSHONLY,
		})
		if footGround and footGround.Hit then
			local midX = (botPos.x + tgtPos.x) * 0.5
			local midY = (botPos.y + tgtPos.y) * 0.5
			local midZ = math.min(botPos.z, tgtPos.z) + 18
			local midGround = util.TraceLine({
				start = Vector(midX, midY, midZ),
				endpos = Vector(midX, midY, midZ - 120),
				mask = MASK_SOLID_BRUSHONLY,
			})
			if midGround and not midGround.Hit then
				return false
			end
		end
	end

	return true
end

function meta:D3bot_CanWalkDirectlyToCached(target)
	local mem = self.D3bot_Mem
	if not mem then return false end
	if not (util and util.TraceHull) then
		return self:D3bot_CanSeeTargetCached(nil, target)
	end
	local now = CurTime and CurTime() or 0
	local tgt = target or mem.TgtOrNil
	local cache = mem.CanWalkDirectlyCache
	if not cache or cache.ValidUntil < now or cache.Target ~= tgt then
		local res = self:D3bot_CanWalkDirectlyTo(tgt)
		if not cache then
			cache = {}
			mem.CanWalkDirectlyCache = cache
		end
		cache.Target = tgt
		cache.ValidUntil = now + 0.2 + math.random() * 0.08
		cache.Result = res
	end
	return cache.Result
end

function meta:D3bot_AngsRotateTo(angle, lerpFactor)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.Angs = LerpAngle(lerpFactor, mem.Angs, angle)
end

function meta:D3bot_GetOffshoot(offshootFactor)
	local mem = self.D3bot_Mem
	local off = mem and mem.AngsOffshoot
	if not off then return angle_zero end
	local factor = offshootFactor or 1
	if factor == 1 then return off end
	if factor == 0 then return angle_zero end
	return Angle((off.p or off.pitch or 0) * factor, (off.y or off.yaw or 0) * factor, (off.r or off.roll or 0) * factor)
end

local function isBarricadeOrBreakableTarget(ent, wc)
	if not IsValid(ent) then return false end
	local cls = ent:GetClass()
	if cls == "prop_creepernest" then
		return true
	end
	if wc and wc.IsBarricadeEntity(ent) then
		return true
	end
	if ent.D3bot_IsBarricade and ent:D3bot_IsBarricade() then
		return true
	end
	if D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(ent) then
		return true
	end
	if cls == "func_breakable"
		or cls == "func_breakable_surf"
		or cls == "func_physbox"
		or cls == "func_physbox_multiplayer" then
		if ent.GetInternalVariable then
			local td = ent:GetInternalVariable("m_takedamage")
			if td ~= nil and tonumber(td) == 0 then return false end
		end
		if ent.GetKeyValues then
			local kv = ent:GetKeyValues()
			if kv and kv.damagefilter == "invul" then return false end
		end
		if cls == "func_breakable" and ent.Health and ent.GetMaxHealth
			and ent:Health() == 0 and ent:GetMaxHealth() == 1 then
			return false
		end
		return true
	end
	return false
end

local function isUnnailedBlockingProp(ent)
	if not IsValid(ent) then return false end
	local cls = ent:GetClass()
	return cls == "prop_physics" or cls == "prop_physics_multiplayer"
end

---Finds a nearby nailed barricade (or blocking door/unnailed prop/nest) via deterministic fan & hull probes.
---NEVER uses ignoreworld=true so solid map walls block behind-wall false locks!
---Optionally probes along `moveDir` in addition to `EyeAngles` so bots looking sideways still detect body-blocking props.
function meta:D3bot_FindBarricadeEntity(samples, moveDir)
	local weapon = self:GetActiveWeapon()
	local reach = math.max((IsValid(weapon) and weapon.MeleeReach) or 65, 55) + 18
	local shootPos = self:GetShootPos()
	local footPos = self:GetPos()
	local lowStart = Vector(footPos.x, footPos.y, footPos.z + 24)
	local aimAng = self:EyeAngles()
	local fwd = aimAng:Forward()
	local wc = D3bot.WorldCache

	local moveFwd = nil
	if moveDir and moveDir.Length2DSqr and moveDir:Length2DSqr() > 0.01 then
		moveFwd = Vector(moveDir.x, moveDir.y, 0)
		moveFwd:Normalize()
	end

	local playersFilter = getCachedPlayers()
	local traceData = {
		filter = #playersFilter > 0 and playersFilter or self,
		mask = MASK_SOLID,
	}

	-- Deterministic probe directions: straight (eye & waist), horizontal fan (+/-25 deg), pitch (+/-20 deg), plus moveDir
	local probes = {
		{ start = shootPos, dir = fwd },
		{ start = lowStart, dir = fwd },
		{ start = shootPos, dir = Angle(aimAng.p, aimAng.y + 25, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p, aimAng.y - 25, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p - 20, aimAng.y, 0):Forward() },
		{ start = shootPos, dir = Angle(aimAng.p + 20, aimAng.y, 0):Forward() },
	}
	if moveFwd then
		probes[#probes + 1] = { start = lowStart, dir = moveFwd }
		probes[#probes + 1] = { start = shootPos, dir = moveFwd }
	end

	local hullDir = moveFwd or fwd

	local isDoorFn = D3bot.Basics and D3bot.Basics.IsDoorEntity
	local bestEnt, bestPos, bestDistSqr = nil, nil, math.huge
	local bestDoorEnt, bestDoorPos, bestDoorDistSqr = nil, nil, math.huge
	local bestPropEnt, bestPropPos, bestPropDistSqr = nil, nil, math.huge
	local nestEnt, nestPos = nil, nil

	for i = 1, #probes do
		local p = probes[i]
		traceData.start = p.start
		traceData.endpos = p.start + p.dir * reach
		local tr = util.TraceLine(traceData)
		local trEnt = tr.Entity
		if tr.Hit and not tr.HitWorld and IsValid(trEnt) then
			if isBarricadeOrBreakableTarget(trEnt, wc) then
				if trEnt:GetClass() == "prop_creepernest" then
					nestEnt = nestEnt or trEnt
					nestPos = nestPos or tr.HitPos
				else
					local d2 = p.start:DistToSqr(tr.HitPos)
					local isUnnailedDoor = isDoorFn and isDoorFn(trEnt)
						and not ((trEnt.IsNailed and trEnt:IsNailed()) or (trEnt.GetNumNails and trEnt:GetNumNails() > 0))
					if isUnnailedDoor then
						if d2 < bestDoorDistSqr then
							bestDoorDistSqr = d2
							bestDoorEnt = trEnt
							bestDoorPos = tr.HitPos
						end
					elseif d2 < bestDistSqr then
						bestDistSqr = d2
						bestEnt = trEnt
						bestPos = tr.HitPos
					end
				end
			elseif isUnnailedBlockingProp(trEnt) then
				local d2 = p.start:DistToSqr(tr.HitPos)
				if d2 < bestPropDistSqr then
					bestPropDistSqr = d2
					bestPropEnt = trEnt
					bestPropPos = tr.HitPos
				end
			end
		end
	end

	if bestEnt then
		return bestEnt, bestPos
	end

	-- 若前方命中了未上钉的门，先穿透该门探测门后是否被真实路障顶住（优先打门后障碍物而非打门；保留世界墙阻挡）
	if IsValid(bestDoorEnt) then
		local throughFilter = {}
		for i = 1, #playersFilter do
			throughFilter[i] = playersFilter[i]
		end
		if #throughFilter == 0 then throughFilter[1] = self end
		throughFilter[#throughFilter + 1] = bestDoorEnt

		local behindTr = util.TraceHull({
			start = lowStart,
			endpos = lowStart + fwd * (reach + 24),
			mins = Vector(-12, -12, -8),
			maxs = Vector(12, 12, 28),
			filter = throughFilter,
			mask = MASK_SOLID,
		})
		local bEnt = behindTr.Entity
		if behindTr.Hit and not behindTr.HitWorld and IsValid(bEnt) and bEnt:GetClass() ~= "prop_creepernest"
			and not (isDoorFn and isDoorFn(bEnt)) and (isBarricadeOrBreakableTarget(bEnt, wc) or isUnnailedBlockingProp(bEnt)) then
			return bEnt, behindTr.HitPos
		end
	end

	-- Compact forward hull fallback to catch thin planks / diagonal slats (respects solid world walls)
	local hullTr = util.TraceHull({
		start = lowStart,
		endpos = lowStart + hullDir * reach,
		mins = Vector(-12, -12, -8),
		maxs = Vector(12, 12, 28),
		filter = #playersFilter > 0 and playersFilter or self,
		mask = MASK_SOLID,
	})
	if hullTr.Hit and not hullTr.HitWorld and IsValid(hullTr.Entity) then
		local hEnt = hullTr.Entity
		if isBarricadeOrBreakableTarget(hEnt, wc) then
			local isUnnailedDoor = isDoorFn and isDoorFn(hEnt)
				and not ((hEnt.IsNailed and hEnt:IsNailed()) or (hEnt.GetNumNails and hEnt:GetNumNails() > 0))
			if not isUnnailedDoor then
				return hEnt, hullTr.HitPos
			elseif not bestDoorEnt then
				bestDoorEnt, bestDoorPos = hEnt, hullTr.HitPos
			end
		elseif isUnnailedBlockingProp(hEnt) and not bestPropEnt then
			bestPropEnt, bestPropPos = hEnt, hullTr.HitPos
		end
	end

	if IsValid(bestDoorEnt) then
		return bestDoorEnt, bestDoorPos
	end

	if IsValid(bestPropEnt) then
		return bestPropEnt, bestPropPos
	end

	if nestEnt then
		return nestEnt, nestPos
	end

	return nil, nil
end

---Select dynamic class-reroll mode ("barricade" | "chase" | "balanced") based on live barricades & death context.
---@param bot GPlayer|nil
---@param randFn function|nil
---@return string
function D3bot.ChooseRerollMode(bot, randFn)
	randFn = randFn or math.random
	local wc = D3bot.WorldCache
	local cades = wc and wc.GetBarricades and wc.GetBarricades() or nil
	local cadeCount = cades and #cades or 0
	local mem = bot and bot.D3bot_Mem
	local diedOnCade = mem and IsValid(mem.BarricadeAttackEntity) or false
	if diedOnCade then
		return (randFn() < 0.7) and "barricade" or "balanced"
	end

	-- Phase 2: Online Contextual Bandit macro reroll bias (clamped & guarded against 0-barricade waste)
	local bd = D3bot.BanditDirector
	if bd and D3bot.UseBanditDirector ~= false and bd.GetRerollBias then
		local bias = bd.GetRerollBias()
		if bias == "barricade" and cadeCount > 0 then
			return (randFn() < 0.75) and "barricade" or "balanced"
		elseif bias == "chase" then
			return (randFn() < 0.7) and "chase" or "balanced"
		elseif bias == "balanced" then
			return "balanced"
		end
	end

	if cadeCount >= 2 then
		return (randFn() < 0.7) and "barricade" or "balanced"
	end
	if cadeCount == 0 then
		return (randFn() < 0.7) and "chase" or "balanced"
	end
	return "balanced"
end

---Reroll next-life zombie class using D3bot.ClassTraits (supports all 81 ZS + extrazombie classes).
---@param classesOrMode table|string|nil Optional legacy class list, or mode ("auto"|"balanced"|"barricade"|"chase"), or nil
function meta:D3bot_RerollClass(classesOrMode)
	local gm = GAMEMODE
	if not gm or not gm.GetWaveActive or not gm:GetWaveActive() then return end
	if gm.ZombieEscape or gm.PantsMode or (gm.IsClassicMode and gm:IsClassicMode()) or (gm.IsBabyMode and gm:IsBabyMode()) then
		return
	end

	-- Never reroll baby bots (Gore Child / Shadow Child spawned by bosses)
	if self:D3bot_IsBabyBot() then return end

	local fcCanJoin = D3bot.ZS and D3bot.ZS.CanBecomeFleshCreeper and D3bot.ZS.CanBecomeFleshCreeper()
	local excludeFC = not fcCanJoin

	local ct = D3bot.ClassTraits
	if ct and ct.PickWeightedClass then
		local mode = (type(classesOrMode) == "string" and classesOrMode ~= "auto") and classesOrMode
			or D3bot.ChooseRerollMode(self)
		local chosen = ct.PickWeightedClass(mode, excludeFC)
		if chosen and chosen.Index then
			self.DeathClass = chosen.Index
			return
		end
	end

	-- Fallback if ClassTraits unavailable and a legacy list was passed
	if type(classesOrMode) == "table" and gm.ZombieClasses then
		local pool = {}
		local wave = gm:GetWave()
		for i = 1, #classesOrMode do
			local cls = gm.ZombieClasses[classesOrMode[i]]
			if cls and not cls.Locked and not cls.Boss and not cls.Hidden and not cls.Disabled then
				if (cls.Unlocked or (cls.Wave or 0) <= wave) then
					if not (excludeFC and cls.Name == "Flesh Creeper") then
						pool[#pool + 1] = cls
					end
				end
			end
		end
		local picked = (#pool > 0) and pool[math.random(#pool)] or gm.ZombieClasses[gm.DefaultZombieClass]
		if picked and picked.Index then
			self.DeathClass = picked.Index
		end
	end
end

function meta:D3bot_ResetTgt()
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = nil
	mem.NodeOrNil = nil
	mem.NextNodeOrNil = nil
	mem.RemainingNodes = {}
end

function meta:D3bot_SetTgtOrNil(target, dontAttack, proximity)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = target, dontAttack, proximity
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = nil
end

function meta:D3bot_SetPosTgtOrNil(targetPos, proximity)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = targetPos, proximity
	mem.NodeTgtOrNil = nil
end

function meta:D3bot_SetNodeTgtOrNil(targetNode)
	local mem = self.D3bot_Mem
	if not mem then return end
	mem.TgtOrNil, mem.DontAttackTgt, mem.TgtProximity = nil, nil, nil
	mem.PosTgtOrNil, mem.PosTgtProximity = nil, nil
	mem.NodeTgtOrNil = targetNode
end

---Refresh hull, height, jump, and crab metrics from current active zombie class & weapon.
---Called on spawn AND whenever a mid-life class transform occurs (e.g. Zombie -> Zombie Torso/Legs).
function meta:D3bot_RefreshClassMetrics()
	local m = self.D3bot_Mem
	if not m then return end

	local weapon = self:GetActiveWeapon()
	local isCrab = false
	if IsValid(weapon) then
		isCrab = (weapon.HitRecovery ~= nil or weapon.SpitWindUp ~= nil or weapon.PounceWindUp ~= nil)
	end
	if not isCrab and D3bot.ClassTraits then
		isCrab = D3bot.ClassTraits.HasTrait(self, "crab")
	end
	m.IsCrab = isCrab

	local myClass = self.GetZombieClassTable and self:GetZombieClassTable() or {}
	local scale = (myClass.ModelScale) or (self.GetModelScale and self:GetModelScale()) or 1
	if scale <= 0 then scale = 1 end
	m.Height = ((myClass.Hull and myClass.Hull[2] and myClass.Hull[2].z) or 72) * scale
	m.CrouchHeight = ((myClass.HullDuck and myClass.HullDuck[2] and myClass.HullDuck[2].z)
		or (myClass.Hull and myClass.Hull[2] and math.min(36, myClass.Hull[2].z))
		or 36) * scale

	local _, hullMaxs = self:GetHull()
	local clsHalfX = myClass.Hull and myClass.Hull[2] and math.abs(myClass.Hull[2].x) or nil
	local clsHalfY = myClass.Hull and myClass.Hull[2] and math.abs(myClass.Hull[2].y) or nil
	local hullHalfX = clsHalfX or (hullMaxs and math.abs(hullMaxs.x)) or 16
	local hullHalfY = clsHalfY or (hullMaxs and math.abs(hullMaxs.y)) or 16
	m.HullWidth = math.max(hullHalfX, hullHalfY) * 2 * scale

	local gravVec = physenv and physenv.GetGravity and physenv.GetGravity()
	local gravZ = gravVec and gravVec.z or -600
	local entGrav = self.GetGravity and self:GetGravity() or 1
	local g = gravZ * ((entGrav and entGrav ~= 0) and entGrav or 1)
	local jumpPower = (myClass and myClass.JumpPower) or DEFAULT_JUMP_POWER or 200

	if D3bot.CalculateJumpHeight then
		m.JumpHeight = D3bot.CalculateJumpHeight(jumpPower, g, false)
		m.JumpCrouchHeight = m.JumpHeight + (m.Height - m.CrouchHeight)
		m.CrouchJumpHeight = D3bot.CalculateJumpHeight(jumpPower, g, true) + (m.Height - m.CrouchHeight)
	end

	if self.GetZombieClass then
		self.D3bot_LastZombieClass = self:GetZombieClass()
	end
end

function meta:D3bot_InitializeOrReset()
	self.D3bot_Mem = self.D3bot_Mem or {}
	local mem = self.D3bot_Mem

	-- Reset all handler-specific volatile state on spawn/reset
	mem.Volatile = {}

	local considerPathLethality = math.random(1, D3bot.BotConsideringDeathCostAntichance or 3) == 1

	mem.TgtOrNil = nil
	mem.PosTgtOrNil = nil
	mem.NodeTgtOrNil = nil
	mem.TgtNodeOrNil = nil
	mem.NodeOrNil = nil
	mem.NextNodeOrNil = nil
	mem.RemainingNodes = {}
	mem.ConsidersPathLethality = considerPathLethality
	mem.Angs = (self.EyeAngles and self:EyeAngles()) or angle_zero
	mem.AngsOffshoot = angle_zero
	mem.CanSeeTargetCache = nil
	mem.CanWalkDirectlyCache = nil
	mem.ForceFollowNavUntil = nil
	mem.EdgePenalties = nil
	mem.WasPressingJump = false
	mem.LastJumpAt = nil

	mem.DontAttackTgt = nil
	mem.TgtProximity = nil
	mem.PosTgtProximity = nil
	mem.NextCheckStuck = nil
	mem.MajorStuckCounter = nil

	mem.IsCrab = false
	mem.Height = 72
	mem.CrouchHeight = 36
	mem.HullWidth = 32
	mem.JumpHeight = 30
	mem.JumpCrouchHeight = 68
	mem.CrouchJumpHeight = 70
	mem.IsOnLadder = false

	timer.Simple(0, function()
		if not IsValid(self) or not self.D3bot_Mem then return end
		self:D3bot_RefreshClassMetrics()
	end)
end

function meta:D3bot_Deinitialize()
	self.D3bot_Mem = nil
end

---Update random aim offshoot, safely checking node & link params via D3bot.NavGraph.
function meta:D3bot_UpdateAngsOffshoot(angOffshoot)
	local mem = self.D3bot_Mem
	if not mem then return end
	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil

	local nav = getNav()
	local nodeParams = (nav and nodeOrNil) and nav.GetNodeParams(nodeOrNil) or (nodeOrNil and nodeOrNil.Params)
	local nextParams = (nav and nextNodeOrNil) and nav.GetNodeParams(nextNodeOrNil) or (nextNodeOrNil and nextNodeOrNil.Params)
	local linkParams = nil
	if nodeOrNil and nextNodeOrNil then
		if nav then
			local link = nav.GetLink(nextNodeOrNil, nodeOrNil)
			linkParams = link and nav.GetLinkParams(link) or nil
		elseif nextNodeOrNil.LinkByLinkedNode then
			local link = nextNodeOrNil.LinkByLinkedNode[nodeOrNil]
			linkParams = link and link.Params or nil
		end
	end

	if (nodeParams and nodeParams.Aim == "Straight")
		or (nextParams and nextParams.AimTo == "Straight")
		or (linkParams and (linkParams.CrabPouncing == "Needed" or linkParams.Path == "Ladder"))
		or (self.GetMoveType and MOVETYPE_LADDER ~= nil and self:GetMoveType() == MOVETYPE_LADDER) then
		mem.AngsOffshoot = angle_zero
		return
	end

	mem.AngsOffshoot = Angle(math.random(-angOffshoot, angOffshoot), math.random(-angOffshoot, angOffshoot), 0)
end

function meta:D3bot_SetPath(path, noReset)
	if not noReset then self:D3bot_ResetTgt() end
	local mem = self.D3bot_Mem
	if not mem or not path then return end
	if mem.NextNodeOrNil and mem.NextNodeOrNil == path[1] then
		table.insert(path, 1, mem.NodeOrNil)
	end
	mem.NodeOrNil = table.remove(path, 1)
	mem.NextNodeOrNil = table.remove(path, 1)
	mem.RemainingNodes = path
	mem.PathEndPos = self:D3bot_CurrentPathEndPos()
	mem.PathTarget = mem.TgtOrNil
	local now = CurTime and CurTime() or 0
	mem.NextPeriodicRecompute = now + 2.0 + math.random() * 0.6
end

function meta:D3bot_CurrentPathEndPos()
	local mem = self.D3bot_Mem
	if not mem then return nil end
	local endNode = (mem.RemainingNodes and mem.RemainingNodes[#mem.RemainingNodes]) or mem.NextNodeOrNil or mem.NodeOrNil
	if not endNode then return nil end
	local nav = getNav()
	if nav and nav.GetNodePos then
		return nav.GetNodePos(endNode)
	end
	if endNode.GetCenter then return endNode:GetCenter() end
	return endNode.Pos
end

local astarBudgetTick = -1
local astarBudgetUsed = 0
local NEAREST_NODE_CACHE_TTL = 0.25
local NEAREST_NODE_MOVE_DIST_SQR = 20 * 20

local function consumeAStarBudget()
	local tick = (engine and engine.TickCount and engine.TickCount()) or math.floor((CurTime and CurTime() or 0) * 66)
	if tick ~= astarBudgetTick then
		astarBudgetTick = tick
		astarBudgetUsed = 0
	end
	local limit = D3bot.MaxAStarPerTick
	if limit == nil then limit = 24 end
	if limit <= 0 then
		return true
	end
	if astarBudgetUsed >= limit then
		return false
	end
	astarBudgetUsed = astarBudgetUsed + 1
	return true
end

---Soft walkability cost for human bots on D3botNav/SourceNav fallback so they strongly prefer
---normal doorways/corridors over squeezing or crouch-jumping through high/narrow map windows.
---@param nodeA any
---@param nodeB any
---@param link any
---@return number
local function humanWindowAvoidCost(nodeA, nodeB, link)
	local nav = getNav()
	local penalty = 0
	local nextParams = (nav and nav.GetNodeParams and nav.GetNodeParams(nodeB)) or (istable(nodeB) and nodeB.Params) or nil
	local linkParams = link and ((nav and nav.GetLinkParams and nav.GetLinkParams(link)) or link.Params) or nil

	if linkParams then
		if linkParams.Climbing == "Needed" then
			penalty = penalty + 1200
		elseif linkParams.Jumping == "Needed" then
			penalty = penalty + 650
		end
	end
	if nextParams then
		if nextParams.Duck == "Always" or nextParams.DuckTo == "Always" or nextParams.DuckTo == "Close" then
			penalty = penalty + 550
		end
		if nextParams.Jump == "Always" or nextParams.JumpTo == "Always" or nextParams.JumpTo == "Close" then
			penalty = penalty + 550
		end
		local maxH = tonumber(nextParams.MaxHeight)
		if maxH and maxH > 0 and maxH < 66 then
			penalty = penalty + 500
		end
		local maxW = tonumber(nextParams.MaxWidth)
		if maxW and maxW > 0 and maxW <= 44 then
			penalty = penalty + 350
		end
	end

	-- Penalize steep step-ups (>24u, typical window sills) unless it's a ladder
	if not (linkParams and linkParams.Path == "Ladder") then
		local posA = (nav and nav.GetNodePos and nav.GetNodePos(nodeA)) or (istable(nodeA) and nodeA.Pos) or nil
		local posB = (nav and nav.GetNodePos and nav.GetNodePos(nodeB)) or (istable(nodeB) and nodeB.Pos) or nil
		if posA and posB then
			local dz = posB.z - posA.z
			if dz > 24 then
				penalty = penalty + 500
			end
		end
	end
	return penalty
end

local function makeEdgeKey(nodeA, nodeB)
	local nav = getNav()
	if nav and nav.GetEdgeKey then
		return nav.GetEdgeKey(nodeA, nodeB)
	end
	if not nodeA or not nodeB then return nil end
	local kA = (nodeA.GetID and nodeA:GetID()) or (istable(nodeA) and (nodeA.Id or nodeA.ID)) or tostring(nodeA)
	local kB = (nodeB.GetID and nodeB:GetID()) or (istable(nodeB) and (nodeB.Id or nodeB.ID)) or tostring(nodeB)
	return tostring(kA) .. ">" .. tostring(kB)
end

---Add a per-bot soft traversal cost penalty on `(nodeA -> nodeB)` instead of globally blacklisting the edge for all bots.
function meta:D3bot_AddEdgePenalty(nodeA, nodeB, extraCost, ttl)
	local mem = self.D3bot_Mem
	if not mem or not nodeA or not nodeB then return end
	local key = makeEdgeKey(nodeA, nodeB)
	if not key then return end
	local now = CurTime and CurTime() or 0
	mem.EdgePenalties = mem.EdgePenalties or {}
	local prev = mem.EdgePenalties[key]
	local baseCost = extraCost or 1500
	local cost = (prev and prev.untilTime > now) and math.min((prev.cost or baseCost) + baseCost, 4500) or baseCost
	mem.EdgePenalties[key] = {
		cost = cost,
		untilTime = now + (ttl or (D3bot.LinkBlacklistTTL or 25)),
	}
end

---Returns the current per-bot soft penalty cost for `(nodeA -> nodeB)` (0 if none or expired).
function meta:D3bot_GetEdgePenalty(nodeA, nodeB)
	local mem = self.D3bot_Mem
	local pens = mem and mem.EdgePenalties
	if not pens then return 0 end
	local key = makeEdgeKey(nodeA, nodeB)
	if not key then return 0 end
	local entry = pens[key]
	if not entry then return 0 end
	local now = CurTime and CurTime() or 0
	if now >= entry.untilTime then
		pens[key] = nil
		return 0
	end
	return entry.cost or 0
end

local function pruneAndHasEdgePenalties(mem, now)
	local pens = mem and mem.EdgePenalties
	if not pens then return false end
	local any = false
	for k, entry in pairs(pens) do
		if not entry or now >= (entry.untilTime or 0) then
			pens[k] = nil
		else
			any = true
		end
	end
	if not any then
		mem.EdgePenalties = nil
	end
	return any
end

local function getCachedNearestNode(holder, pos, nav, mapNavMesh, bypassCache)
	local now = CurTime and CurTime() or 0
	local meshRef = mapNavMesh or (D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()) or true
	if not bypassCache and holder and holder._D3botCachedNode and holder._D3botCachedNodeMesh == meshRef
		and now < (holder._D3botCachedNodeExpire or 0)
		and holder._D3botCachedNodePos and holder._D3botCachedNodePos:DistToSqr(pos) <= NEAREST_NODE_MOVE_DIST_SQR then
		return holder._D3botCachedNode
	end

	local node
	if nav and nav.GetNearestNode then
		node = nav.GetNearestNode(pos)
	elseif mapNavMesh then
		node = mapNavMesh:GetNearestNodeOrNil(pos)
	end

	if holder and node then
		holder._D3botCachedNode = node
		holder._D3botCachedNodeMesh = meshRef
		holder._D3botCachedNodePos = pos
		holder._D3botCachedNodeExpire = now + NEAREST_NODE_CACHE_TTL
	end
	return node
end

local function pointToSegmentDistSqr(p, a, b)
	local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
	local lenSqr = abx * abx + aby * aby + abz * abz
	if lenSqr < 1 then return p:DistToSqr(a) end
	local t = ((p.x - a.x) * abx + (p.y - a.y) * aby + (p.z - a.z) * abz) / lenSqr
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end
	local dx = p.x - (a.x + abx * t)
	local dy = p.y - (a.y + aby * t)
	local dz = p.z - (a.z + abz * t)
	return dx * dx + dy * dy + dz * dz
end

function meta:D3bot_ShouldRecomputePath()
	local mem = self.D3bot_Mem
	if not mem then return false end
	if mem.ForceRecomputePath then return true end
	local hasNextWaypoint = mem.NextNodeOrNil ~= nil or (mem.RemainingNodes and mem.RemainingNodes[1] ~= nil)
	if not hasNextWaypoint and not mem.NodeOrNil then
		return true
	end
	if mem.TgtOrNil and mem.PathTarget ~= mem.TgtOrNil then return true end

	local now = CurTime and CurTime() or 0
	if now < (mem.NextPathRecompute or 0) then
		return false
	end

	-- Phase-jittered periodic safety refresh (2.0-2.6s) so knocked-back / displaced bots recover without tick spikes
	if mem.NextPeriodicRecompute and now >= mem.NextPeriodicRecompute then
		return true
	end

	-- Self-deviation check: segment-distance lateral drift (>280u) or non-vertical ledge fall (dz > 78u)
	local botPos = self:GetPos()
	local nav = getNav()
	local isFlying = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and self.GetZombieClass and D3bot.ClassTraits.HasTrait(self, "wisp_fly")
	if botPos and mem.NextNodeOrNil and not mem.pouncing and not isFlying then
		local onLadder = self.GetMoveType and MOVETYPE_LADDER ~= nil and self:GetMoveType() == MOVETYPE_LADDER
		local nextPos = (nav and nav.GetNodePos and nav.GetNodePos(mem.NextNodeOrNil)) or mem.NextNodeOrNil.Pos
		if nextPos and not onLadder then
			local curNode = mem.NodeOrNil
			local nextParams = (nav and nav.GetNodeParams and nav.GetNodeParams(mem.NextNodeOrNil)) or mem.NextNodeOrNil.Params
			local link = (curNode and nav and nav.GetLink) and (nav.GetLink(mem.NextNodeOrNil, curNode) or nav.GetLink(curNode, mem.NextNodeOrNil))
				or (curNode and curNode.LinkByLinkedNode and curNode.LinkByLinkedNode[mem.NextNodeOrNil])
				or nil
			local linkParams = link and ((nav and nav.GetLinkParams and nav.GetLinkParams(link)) or link.Params) or nil
			local wep = self.GetActiveWeapon and self:GetActiveWeapon() or nil
			local activelyClimbing = IsValid(wep) and wep.GetClimbing and wep:GetClimbing() == true
			local canVertical = (nextParams and nextParams.Climbing == "Needed")
				or (linkParams and (linkParams.Climbing == "Needed" or linkParams.Pouncing == "Needed" or linkParams.CrabPouncing == "Needed"))
				or activelyClimbing
			if not canVertical and (nextPos.z - botPos.z) > 78 then
				return true
			end
			local curClosest = curNode and ((nav and nav.GetClosestPoint and nav.GetClosestPoint(curNode, botPos)) or curNode.Pos)
			local nextClosest = (nav and nav.GetClosestPoint and nav.GetClosestPoint(mem.NextNodeOrNil, botPos)) or nextPos
			local devSqr = (curClosest and nextClosest) and pointToSegmentDistSqr(botPos, curClosest, nextClosest)
				or (nextClosest and botPos:DistToSqr(nextClosest) or 0)
			if devSqr > 280 * 280 then
				return true
			end
		end
	end

	local handler = D3bot.GetPlayerHandler and D3bot.GetPlayerHandler(self)
		or (D3bot.FindHandler and D3bot.FindHandler(self:GetZombieClass(), self:Team()))
	local targetLegal = true
	if mem.TgtOrNil then
		targetLegal = (handler and handler.CanBeTgt and handler.CanBeTgt(self, mem.TgtOrNil)) or IsValid(mem.TgtOrNil)
	elseif not mem.PosTgtOrNil and not mem.NodeTgtOrNil then
		targetLegal = false
	end
	if not targetLegal then return true end

	-- 路径已走到尽头但视线被墙/转角挡住：立刻重算绕墙路径，避免 WalkAttackAuto 直线撞墙
	local canSee = self:D3bot_CanSeeTargetCached()
	if not hasNextWaypoint and not canSee then
		return true
	end

	local endPos = mem.PathEndPos or self:D3bot_CurrentPathEndPos()
	local targetPos = (IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or mem.PosTgtOrNil
	if endPos and targetPos then
		local maxDriftSqr = canSee and (400 * 400) or (140 * 140)
		if endPos:DistToSqr(targetPos) > maxDriftSqr then
			return true
		end
	end
	return false
end

---Recompute path to target using unified D3bot.NavGraph (works on BOTH D3botNav and SourceNav).
---Uses FlowField downhill path when eligible (O(hops), zero A* cost), and enforces per-tick A* budget when `respectBudget` is true.
function meta:D3bot_UpdatePath(pathCostFunction, heuristicCostFunction, respectBudget)
	local mem = self.D3bot_Mem
	if not mem then return end
	if not IsValid(mem.TgtOrNil) and not mem.PosTgtOrNil and not mem.NodeTgtOrNil then return end

	local nav = getNav()
	local nowBeforePath = CurTime and CurTime() or 0
	local pathStartSys = SysTime and SysTime() or nil
	local hasPenalties = pruneAndHasEdgePenalties(mem, nowBeforePath)

	-- Phase 3 Fast Seam: Native 64-bit Recast/Detour 3D pathfinding (~1-5us in C++, zero A* budget cost).
	-- Complete paths are accepted immediately; partial paths (disconnected doorway/ladder/jump/sealed room)
	-- let Phase 1 D3botNav/SourceNav attempt a complete route first, and only serve as a last-resort fallback.
	local recastPartialFallback = nil
	local fallbackReason = nil
	local recastReady = nav and nav.FindPosPath and nav.IsRecastReady and nav.IsRecastReady()
	if recastReady then
		if nowBeforePath < (mem.RecastBypassUntil or 0) then
			fallbackReason = "脱困绕过"
		elseif pathCostFunction or heuristicCostFunction then
			fallbackReason = "绕后/热区避险"
		elseif hasPenalties then
			fallbackReason = "局部边罚分"
		elseif mem.NodeTgtOrNil then
			fallbackReason = "节点目标"
		else
			local targetPos = (IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or mem.PosTgtOrNil
			if targetPos then
				local rPath, rPartial = nav.FindPosPath(self:GetPos(), targetPos, 64)
				if rPath and #rPath >= 1 then
					if not rPartial then
						local now = CurTime and CurTime() or 0
						mem.ForceRecomputePath = nil
						mem.LastPathComputeTime = now
						mem.LastPathComputeMs = pathStartSys and ((SysTime() - pathStartSys) * 1000) or 0
						mem.PathSource = "Recast"
						mem.PathFallbackReason = nil
						mem.NextPathRecompute = now + 0.5 + math.random() * 0.3
						self:D3bot_SetPath(rPath, true)
						return true
					else
						recastPartialFallback = rPath
						fallbackReason = "Recast半路径回退"
					end
				else
					fallbackReason = "Recast无路径"
				end
			end
		end
	end

	local mapNavMesh = (not (nav and nav.GetNearestNode)) and D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh() or nil
	if not (nav and nav.GetNearestNode) and not mapNavMesh then
		if recastPartialFallback then
			local now = CurTime and CurTime() or 0
			mem.ForceRecomputePath = nil
			mem.LastPathComputeTime = now
			mem.LastPathComputeMs = pathStartSys and ((SysTime() - pathStartSys) * 1000) or 0
			mem.PathSource = "Recast(partial)"
			mem.NextPathRecompute = now + 0.5 + math.random() * 0.3
			self:D3bot_SetPath(recastPartialFallback, true)
			return true
		end
		return
	end

	local bypassCache = mem.ForceRecomputePath == true
	local startNode = getCachedNearestNode(mem, self:GetPos(), nav, mapNavMesh, bypassCache)
	local tgtNode = mem.NodeTgtOrNil
	if not tgtNode then
		if IsValid(mem.TgtOrNil) then
			tgtNode = getCachedNearestNode(mem.TgtOrNil, mem.TgtOrNil:GetPos(), nav, mapNavMesh, bypassCache)
		elseif mem.PosTgtOrNil then
			tgtNode = getCachedNearestNode(nil, mem.PosTgtOrNil, nav, mapNavMesh, true)
		end
	end

	mem.TgtNodeOrNil = tgtNode
	if not startNode or not tgtNode then
		if recastPartialFallback then
			local now = CurTime and CurTime() or 0
			mem.ForceRecomputePath = nil
			mem.LastPathComputeTime = now
			mem.LastPathComputeMs = pathStartSys and ((SysTime() - pathStartSys) * 1000) or 0
			mem.PathSource = "Recast(partial)"
			mem.NextPathRecompute = now + 0.5 + math.random() * 0.3
			self:D3bot_SetPath(recastPartialFallback, true)
			return true
		end
		return
	end

	local abilities = mem._PathAbilities
	if not abilities then
		abilities = {}
		mem._PathAbilities = abilities
	end
	abilities.Walk = true
	abilities.Jump = mem.CrouchJumpHeight or 70
	abilities.Height = mem.CrouchHeight or 36
	abilities.Width = mem.HullWidth or 32
	abilities.Crab = mem.IsCrab == true
	abilities.Pounce = nil
	abilities.Climb = nil

	local weapon = self:GetActiveWeapon()
	if IsValid(weapon) then
		if weapon.PounceVelocity then abilities.Pounce = true end
		if weapon.GetClimbing then abilities.Climb = true end
	end

	local isHuman = self.Team and TEAM_UNDEAD and (self:Team() ~= TEAM_UNDEAD)
	local effectiveCostFn = pathCostFunction
	if hasPenalties or isHuman then
		local pens = hasPenalties and mem.EdgePenalties or nil
		effectiveCostFn = function(nodeA, nodeB, link)
			local base = pathCostFunction and pathCostFunction(nodeA, nodeB, link) or 0
			if isHuman then
				base = base + humanWindowAvoidCost(nodeA, nodeB, link)
			end
			if pens then
				local key = makeEdgeKey(nodeA, nodeB)
				local entry = key and pens[key]
				if entry and nowBeforePath < entry.untilTime then
					base = base + (entry.cost or 1500)
				end
			end
			return base
		end
	end

	local path = nil
	local pathSource = nil
	-- Fast path: ONLY standard-sized walking undead without personal edge penalties use shared FlowField.
	-- Large bosses (Tickle Monster, Titan, Giga Child, Doom/Extinction Crab, Ass Kicker, Shit Slapper) run individual A* with true Hull bounds.
	local flowField = D3bot.FlowField
	if flowField and flowField.ExtractPathToHuman and flowField.IsReady and flowField.IsReady()
		and not effectiveCostFn and not heuristicCostFunction
		and not abilities.Crab and not abilities.Pounce and not abilities.Climb
		and (abilities.Height or 36) <= 36 and (abilities.Width or 32) <= 32 and (abilities.Jump or 70) >= 65
		and IsValid(mem.TgtOrNil) and mem.TgtOrNil:IsPlayer() and mem.TgtOrNil:Team() == TEAM_HUMAN then
		path = flowField.ExtractPathToHuman(startNode, 128, tgtNode)
		if path then pathSource = "FlowField" end
	end

	if not path then
		if respectBudget and not consumeAStarBudget() then
			return "deferred"
		end
		if nav and nav.FindPath then
			path = nav.FindPath(startNode, tgtNode, effectiveCostFn, heuristicCostFunction, abilities)
		else
			path = D3bot.GetBestMeshPathOrNil(startNode, tgtNode, effectiveCostFn, heuristicCostFunction, abilities)
		end
		if path then
			pathSource = D3bot.UsingSourceNav and "SourceNav" or "D3botNav"
		end
	end

	local now = CurTime and CurTime() or 0
	mem.ForceRecomputePath = nil
	mem.LastPathComputeTime = now
	mem.LastPathComputeMs = pathStartSys and ((SysTime() - pathStartSys) * 1000) or 0
	if not path and recastPartialFallback then
		path = recastPartialFallback
		pathSource = "Recast(partial)"
	end
	if not path then
		mem.PathSource = nil
		mem.PathFallbackReason = fallbackReason
		mem.NodeOrNil, mem.NextNodeOrNil, mem.RemainingNodes, mem.PathEndPos = nil, nil, {}, nil
		return false
	end
	mem.PathSource = pathSource
	mem.PathFallbackReason = (pathSource == "Recast(partial)") and "Recast半路径" or fallbackReason
	mem.NextPathRecompute = now + 0.6 + math.random() * 0.4
	self:D3bot_SetPath(path, true)
	return true
end

---Advance path progress along D3bot.NavGraph (works on BOTH D3botNav and SourceNav).
function meta:D3bot_UpdatePathProgress()
	local mem = self.D3bot_Mem
	if not mem then return end
	local nav = getNav()
	local pos = self:GetPos()
	local onLadder = self.GetMoveType and MOVETYPE_LADDER ~= nil and self:GetMoveType() == MOVETYPE_LADDER

	while mem.NextNodeOrNil do
		local nextNode = mem.NextNodeOrNil
		local curNode = mem.NodeOrNil
		local isVerticalTransition = onLadder == true

		if not isVerticalTransition and curNode then
			local linkParams = nil
			if nav and nav.GetLink and nav.GetLinkParams then
				local link = nav.GetLink(nextNode, curNode) or nav.GetLink(curNode, nextNode)
				linkParams = link and nav.GetLinkParams(link) or nil
			elseif curNode.LinkByLinkedNode then
				local link = curNode.LinkByLinkedNode[nextNode]
				linkParams = link and link.Params or nil
			end
			if linkParams and linkParams.Path == "Ladder" then
				isVerticalTransition = true
			end
		end

		local verticalLimit = isVerticalTransition and 24 or 52
		local inside
		if nav and nav.ContainsPos then
			inside = nav.ContainsPos(nextNode, pos, verticalLimit)
		elseif nextNode.GetContains then
			inside = nextNode:GetContains(pos, verticalLimit)
		else
			inside = false
		end

		-- Prevent advancing through a thin solid brush wall into a node on the other side (28u/34u traces clear stairs safely)
		if inside and D3bot.IsBrushWallBetween then
			local closestPt = (nav and nav.GetClosestPoint and nav.GetClosestPoint(nextNode, pos))
				or (nextNode.GetClosestPointOnArea and nextNode:GetClosestPointOnArea(pos))
				or nextNode.Pos
			if closestPt then
				local wallBlocked, startSolid = D3bot.IsBrushWallBetween(pos.x, pos.y, pos.z, closestPt.x, closestPt.y, closestPt.z)
				if wallBlocked and not startSolid then
					inside = false
				end
			end
		end

		if inside then
			mem.NodeOrNil = nextNode
			mem.NextNodeOrNil = table.remove(mem.RemainingNodes, 1)
		else
			break
		end
	end
end

function meta:D3bot_StorePos()
	self.D3bot_PosList = self.D3bot_PosList or {}
	local posList = self.D3bot_PosList
	table.insert(posList, 1, self:GetPos())
	while #posList > 30 do
		table.remove(posList)
	end
end

---Returns squared 2D net displacement over the last `windowSamples` stored positions (nil if insufficient history).
function meta:D3bot_GetRecentNetDisplacementSqr(windowSamples)
	local posList = self.D3bot_PosList
	if not posList or #posList < 2 then return nil end
	local idx = math.min(windowSamples or 3, #posList)
	local curPos = self:GetPos()
	local oldPos = posList[idx]
	if not curPos or not oldPos then return nil end
	local dx = curPos.x - oldPos.x
	local dy = curPos.y - oldPos.y
	return dx * dx + dy * dy
end

---Returns if and how a bot may be stuck (minorStuck, majorStuck).
function meta:D3bot_CheckStuck()
	local mem = self.D3bot_Mem
	if not mem then return false, false end
	local now = CurTime()
	if not mem.NextCheckStuck or mem.NextCheckStuck < now then
		mem.NextCheckStuck = now + 0.9 + math.random() * 0.2
	else
		return false, false
	end

	local posList = self.D3bot_PosList
	if not posList then return false, false end

	local pos_1, pos_2, pos_4, pos_10 = posList[1], posList[2], posList[4], posList[10]
	local minorStuck = (pos_1 ~= nil and pos_2 ~= nil and pos_1:DistToSqr(pos_2) < 8 * 8)
		or (pos_1 ~= nil and pos_4 ~= nil and pos_1:DistToSqr(pos_4) < 32 * 32)
	local preMajorStuck = (pos_1 ~= nil and pos_10 ~= nil and pos_1:DistToSqr(pos_10) < 300 * 300)
	local majorStuck = false

	if preMajorStuck and (not self.D3bot_LastDamage or self.D3bot_LastDamage < now - 5) then
		mem.MajorStuckCounter = (mem.MajorStuckCounter or 0) + 1
		if mem.MajorStuckCounter > 15 then
			majorStuck = true
			mem.MajorStuckCounter = nil
		end
	else
		mem.MajorStuckCounter = nil
	end

	return minorStuck, majorStuck
end
