--[[
    DEbot 通用移动、门/路障交互与瞄准射击原语

    游戏内位置：服务端每帧 `StartCommand` 中由各阵营 Bot Handler 调用
    文件位置：
        本文件    d3bot/sv_zs_bot_handler/basics.lua  移动核心、开门/拆门 ROI、脱困与瞄准射击
        关联      d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  幸存者调用 Walk / WalkAimShoot / AimAndShoot
                  d3bot/sv_zs_bot_handler/handlers/undead_fallback.lua    僵尸调用 WalkAttackAuto / UpdateStuckRecovery
                  d3bot/sv_extend_player.lua          路径节点推进与寻路预算
                  其余见 docs/ai/index.md
    常改：
        门交互与破门    D3bot.Basics.TryInteractDoor    门交互区，L471
        分层卡死脱困    D3bot.Basics.UpdateStuckRecovery 脱困区，L831
        通用步行原语    D3bot.Basics.Walk               移动核心区，L1581
        瞄准与射击      D3bot.Basics.AimAndShoot        战斗射击区，L2154
        边走边打拉扯    D3bot.Basics.WalkAimShoot       战斗射击区，L2273
    区域：
        1 导航节点读取与按键转换  2 门实体识别与破门 ROI  3 障碍/卡死脱困
        4 共享移动核心           5 扑击原语             6 骨骼瞄准/枪线避让/边走边打
]]

D3bot.Basics = D3bot.Basics or {}

local HINDRANCE_BEFORE_SIDESTEP = 0.4
local SIDESTEP_DURATION = 0.4
local NEST_AVOID_DURATION = 1.6

local function getNav()
	return D3bot.NavGraph
end

local function getNodePos(node)
	if not node then return nil end
	local nav = getNav()
	if nav and nav.GetNodePos then
		return nav.GetNodePos(node)
	end
	if node.GetCenter then return node:GetCenter() end
	return node.Pos
end

local function getNodeParams(node)
	if not node then return nil end
	local nav = getNav()
	if nav and nav.GetNodeParams then
		return nav.GetNodeParams(node)
	end
	if node.GetMetaData then
		local md = node:GetMetaData()
		return md and md.Params or nil
	end
	return node.Params
end

local function getLinkParams(nodeA, nodeB)
	if not nodeA or not nodeB then return nil end
	local nav = getNav()
	if nav and nav.GetLink and nav.GetLinkParams then
		local link = nav.GetLink(nodeA, nodeB)
		return link and nav.GetLinkParams(link) or nil
	end
	if nodeA.LinkByLinkedNode then
		local link = nodeA.LinkByLinkedNode[nodeB]
		return link and link.Params or nil
	end
	return nil
end

local function getClosestPoint(node, pos)
	if not node then return pos end
	local nav = getNav()
	if nav and nav.GetClosestPoint then
		return nav.GetClosestPoint(node, pos)
	end
	if node.GetClosestPointOnArea then
		return node:GetClosestPointOnArea(pos)
	end
	return getNodePos(node) or pos
end

local function nodeContainsPos(node, pos, margin)
	if not node then return false end
	local nav = getNav()
	if nav and nav.ContainsPos then
		return nav.ContainsPos(node, pos, margin)
	end
	if node.GetContains then
		return node:GetContains(pos, margin)
	end
	return false
end

D3bot.Basics.GetNodePos = getNodePos
D3bot.Basics.GetNodeParams = getNodeParams
D3bot.Basics.GetLinkParams = getLinkParams

---Convert an actions table into a Source CUserCmd IN_* button bitmask.
---@param actions table|nil
---@return integer
function D3bot.Basics.ActionsToButtons(actions)
	if not actions then return 0 end
	return bit.bor(
		actions.MoveForward and IN_FORWARD or 0,
		actions.MoveBackward and IN_BACK or 0,
		actions.MoveLeft and IN_MOVELEFT or 0,
		actions.MoveRight and IN_MOVERIGHT or 0,
		actions.Attack and IN_ATTACK or 0,
		(actions.Attack2 or actions.Attack2Hold) and IN_ATTACK2 or 0,
		actions.Reload and IN_RELOAD or 0,
		actions.Duck and IN_DUCK or 0,
		actions.Jump and IN_JUMP or 0,
		actions.Use and IN_USE or 0,
		actions.Phase and IN_ZOOM or 0,
		(actions.AltUse or actions.Speed) and IN_SPEED or 0
	)
end

---Returns true when `ent` is an interactive/breakable map door.
---@param ent any
---@return boolean
local function isDoorEntity(ent)
	if not IsValid(ent) then return false end
	local cls = ent:GetClass()
	return cls == "prop_door_rotating"
		or cls == "func_door_rotating"
		or cls == "func_door"
		or cls == "func_door_sliding"
end

---True when the entity in the way can be broken, opened, or walked around later.
local function isBreakableObstacle(ent)
	if not IsValid(ent) then return false end
	if ent:IsPlayer() then return true end
	if isDoorEntity(ent) then return true end
	if D3bot.WorldCache and D3bot.WorldCache.IsBarricadeEntity(ent) then return true end
	if ent.D3bot_IsBarricade and ent:D3bot_IsBarricade() then return true end
	if ent.IsBarricadeObject then return true end
	if ent.IsNailed and ent:IsNailed() then return true end
	local className = ent:GetClass()
	if className == "prop_physics"
		or className == "prop_physics_multiplayer"
		or className == "prop_creepernest" then
		return true
	end
	if className == "func_breakable"
		or className == "func_breakable_surf"
		or className == "func_physbox"
		or className == "func_physbox_multiplayer" then
		if ent.GetInternalVariable then
			local td = ent:GetInternalVariable("m_takedamage")
			if td ~= nil and tonumber(td) == 0 then return false end
		end
		if ent.GetKeyValues then
			local kv = ent:GetKeyValues()
			if kv and kv.damagefilter == "invul" then return false end
		end
		if className == "func_breakable" and ent.Health and ent.GetMaxHealth
			and ent:Health() == 0 and ent:GetMaxHealth() == 1 then
			return false
		end
		return true
	end
	return false
end

D3bot.Basics.IsDoorEntity = isDoorEntity
D3bot.Basics.IsBreakableObstacle = isBreakableObstacle

---Throttled door interaction when hindered: pulses IN_USE to open unlocked doors;
---escalates to attacking the door if still blocked (locked or nailed).
---@param bot Player
---@param mem table
---@param actions table
---@return boolean facingDoor
local DOOR_HULL_MINS = Vector(-14, -14, -16)
local DOOR_HULL_MAXS = Vector(14, 14, 16)
local DOOR_WAIST_OFFSET = Vector(0, 0, 36)
local cachedDoorFilterTick = -1
local cachedDoorFilterPlayers = {}

local function getDoorProbeFilter(bot, extraEnt)
	local tick = (engine and engine.TickCount and engine.TickCount()) or math.floor((CurTime and CurTime() or 0) * 66)
	if tick ~= cachedDoorFilterTick then
		cachedDoorFilterTick = tick
		cachedDoorFilterPlayers = (player and player.GetAll and player.GetAll()) or {}
	end
	if not extraEnt then
		return #cachedDoorFilterPlayers > 0 and cachedDoorFilterPlayers or bot
	end
	local list = {}
	for i = 1, #cachedDoorFilterPlayers do
		list[i] = cachedDoorFilterPlayers[i]
	end
	if #list == 0 then list[1] = bot end
	list[#list + 1] = extraEnt
	return list
end

local function isNailedDoorEntity(door)
	return (door.IsNailed and door:IsNailed()) or (door.GetNumNails and door:GetNumNails() > 0)
end

local function isLockedDoorEntity(door)
	return door.IsDoorLocked and door:IsDoorLocked() == true
end

---Inspect whether a map door can actually be destroyed under ZS sv_objecthealth.lua rules,
---and estimate its remaining / max HP (`door.Heal`, NOT engine `door:Health()` which is 0!).
---@param door Entity
---@return boolean breakable
---@return number remHp
---@return number maxHp
function D3bot.Basics.GetDoorBreakableInfo(door)
	if not IsValid(door) or not isDoorEntity(door) then
		return false, 0, 0
	end
	if door.Broken then
		return false, 0, 0
	end
	if GAMEMODE and GAMEMODE.ZombieEscape then
		return false, 0, 0
	end
	if door.GetKeyValues then
		local kv = door:GetKeyValues()
		if kv and kv.damagefilter == "invul" then
			return false, 0, 0
		end
	end

	local cls = door.GetClass and door:GetClass() or ""
	if cls == "prop_door_rotating" then
		if door.HasSpawnFlags and door:HasSpawnFlags(2048) and door.IsDoorLocked and door:IsDoorLocked() then
			return false, 0, 0
		end
		local br = (door.BoundingRadius and door:BoundingRadius()) or 58
		local maxHp = tonumber(door.TotalHeal) or (br * 35)
		local remHp = tonumber(door.Heal) or maxHp
		return remHp > 0, math.max(1, remHp), math.max(1, maxHp)
	elseif cls == "func_door_rotating" then
		local br = (door.BoundingRadius and door:BoundingRadius()) or 60
		if not door.Heal and br > 80 then
			return false, 0, 0
		end
		local maxHp = tonumber(door.TotalHeal) or (br * 35)
		local remHp = tonumber(door.Heal) or maxHp
		return remHp > 0, math.max(1, remHp), math.max(1, maxHp)
	end

	-- func_door / other: only breakable if explicitly given PropHealth or engine Health > 0
	if door.PropHealth and tonumber(door.PropHealth) > 0 then
		local rem = tonumber(door.PropHealth)
		local mx = tonumber(door.TotalHealth) or rem
		return true, rem, math.max(rem, mx)
	end
	if door.Health and (door:Health() or 0) > 0 then
		local rem = door:Health()
		local mx = (door.GetMaxHealth and door:GetMaxHealth()) or rem
		return true, rem, math.max(rem, mx)
	end
	return false, 0, 0
end

local function sampleNearbyDoorCrowd(door, selfBot, now)
	local doorPos = (door.WorldSpaceCenter and door:WorldSpaceCenter()) or (door.GetPos and door:GetPos())
	if not doorPos then
		return { nearby = 1, jammed = 1, extraDps = 0, committed = false }
	end
	local wc = D3bot.WorldCache
	local list = (wc and wc.GetUndead and wc.GetUndead())
		or (D3bot.GetBots and D3bot.GetBots())
		or (player and player.GetAll and player.GetAll())
		or {}
	local nearby = 1
	local jammed = 1
	local extraDps = 0
	local rSqr = 175 * 175

	for i = 1, #list do
		local other = list[i]
		if other ~= selfBot and IsValid(other) and other.Team and other:Team() == TEAM_UNDEAD
			and (not other.Alive or other:Alive()) then
			local opos = other.GetPos and other:GetPos()
			if opos and opos:DistToSqr(doorPos) <= rSqr then
				nearby = nearby + 1
				local vel = other.GetVelocity and other:GetVelocity()
				local spdSqr = vel and (vel.x * vel.x + vel.y * vel.y) or 0
				local omem = other.D3bot_Mem
				local ovol = omem and omem.Volatile
				local isJammed = (spdSqr < 65 * 65)
					or (ovol and (ovol.DoorEntity == door or ovol.OpenDoorStuckSince ~= nil))
					or (omem and omem.BarricadeAttackEntity == door)
				if isJammed then
					jammed = jammed + 1
				end
				local ocls = other.GetZombieClassTable and other:GetZombieClassTable() or nil
				local oIsBoss = (ocls and ocls.Boss == true) or (other.GetMaxHealth and other:GetMaxHealth() >= 800)
				extraDps = extraDps + (oIsBoss and 120 or 35)
			end
		end
	end

	local committed = (door._D3botBreakCommittedUntil or 0) > now
	return {
		nearby = nearby,
		jammed = jammed,
		extraDps = extraDps,
		committed = committed,
	}
end

---Pure cost-benefit (ROI) evaluator for deciding whether zombies should permanently smash
---a breakable obstructing door instead of walking around it.
---High ROI when: multiple zombies are jammed at the door, a Boss/breacher is snagged,
---the door is already chipped, or teammates are already breaking it.
---Low ROI when: a lone regular zombie briefly brushes a full-HP door (just walk around!).
---@param door Entity
---@param bot Player
---@param stuckSec number
---@param crowdInfo table|nil { nearby, jammed, extraDps, committed }
---@return boolean shouldBreak
---@return number roi
---@return table info
function D3bot.Basics.EvaluateDoorBreakValue(door, bot, stuckSec, crowdInfo)
	local breakable, remHp, maxHp = D3bot.Basics.GetDoorBreakableInfo(door)
	if not breakable then
		return false, 0, { breakable = false, remHp = 0, maxHp = 0, ttb = math.huge, jammed = 0 }
	end

	-- Never let Chem Burster melee-attack a door (left-click is irreversible self-destruct)
	local isBurster = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and D3bot.ClassTraits.HasTrait(bot, "chem_burster")
	if isBurster then
		return false, 0, { breakable = true, remHp = remHp, maxHp = maxHp, ttb = math.huge, jammed = 0 }
	end

	local now = CurTime and CurTime() or 0
	crowdInfo = crowdInfo or sampleNearbyDoorCrowd(door, bot, now)
	local nearby = math.max(1, tonumber(crowdInfo.nearby) or 1)
	local jammed = math.max(1, tonumber(crowdInfo.jammed) or 1)
	local extraDps = math.max(0, tonumber(crowdInfo.extraDps) or 0)
	local committed = crowdInfo.committed == true

	local zCls = bot and bot.GetZombieClassTable and bot:GetZombieClassTable() or nil
	local isBoss = (zCls and zCls.Boss == true) or (bot and bot.GetMaxHealth and bot:GetMaxHealth() >= 800) or false
	local isAntiCade = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and (
		D3bot.ClassTraits.HasTrait(bot, "heavy") or D3bot.ClassTraits.HasTrait(bot, "anti_cade")
	) or false

	local selfDps = isBoss and 130 or (isAntiCade and 65 or 35)
	local teamDps = selfDps + extraDps
	local ttb = remHp / math.max(teamDps, 20)

	local damageFrac = 1 - math.Clamp(remHp / math.max(maxHp, 1), 0, 1)
	local crowdBenefit = jammed * 0.55 + nearby * 0.20
	local stuckBenefit = math.min(math.max(stuckSec or 0, 0), 3.0) * 0.35 + (isBoss and 0.45 or 0)
	local chipBenefit = damageFrac * 1.40 + (committed and 0.65 or 0)
	local timeCost = math.max(0.5, ttb / 12.0)

	local roi = (crowdBenefit + stuckBenefit + chipBenefit) / timeCost
	local shouldBreak = roi >= 1.0
	return shouldBreak, roi, {
		breakable = true,
		remHp = remHp,
		maxHp = maxHp,
		ttb = ttb,
		jammed = jammed,
		nearby = nearby,
		teamDps = teamDps,
	}
end

local function isNonDoorBarricade(ent)
	if not IsValid(ent) or isDoorEntity(ent) then return false end
	if ent:GetClass() == "prop_creepernest" then return false end
	return isBreakableObstacle(ent)
end

---Probes behind/around an un-nailed door to find a barricade prop preventing it from opening.
local function findBarricadeBehindDoor(bot, door, probeDir, doorHitPos)
	local waistPos = bot:GetPos() + DOOR_WAIST_OFFSET
	local dir = probeDir
	if not dir or dir:Length2DSqr() < 0.01 then
		dir = bot:GetAimVector()
	end
	local filterThroughDoor = getDoorProbeFilter(bot, door)
	local tr = util.TraceHull({
		start = waistPos,
		endpos = waistPos + dir * 96,
		mins = DOOR_HULL_MINS,
		maxs = DOOR_HULL_MAXS,
		filter = filterThroughDoor,
		mask = MASK_SOLID,
	})
	if tr.Hit and isNonDoorBarricade(tr.Entity) then
		return tr.Entity, tr.HitPos
	end

	-- Fallback: check WorldCache barricades right next to the jammed door
	local wc = D3bot.WorldCache
	local barricades = wc and wc.GetBarricades and wc.GetBarricades()
	if barricades and #barricades > 0 then
		local doorCenter = doorHitPos or door:WorldSpaceCenter()
		local eyePos = bot:EyePos()
		local bestEnt, bestPos, bestDistSqr = nil, nil, math.huge
		for i = 1, #barricades do
			local ent = barricades[i]
			if isNonDoorBarricade(ent) then
				local nearDoor = ent:NearestPoint(doorCenter)
				if nearDoor:DistToSqr(doorCenter) <= 75 * 75 then
					local nearBot = ent:NearestPoint(eyePos)
					local d2 = eyePos:DistToSqr(nearBot)
					if d2 <= 115 * 115 and d2 < bestDistSqr then
						bestDistSqr = d2
						bestEnt = ent
						bestPos = nearBot
					end
				end
			end
		end
		if bestEnt then
			return bestEnt, bestPos
		end
	end
	return nil, nil
end

local function isDoorOpeningOrOpen(door, vol)
	if not IsValid(door) then return false end
	if door.GetInternalVariable then
		local rawState = door:GetInternalVariable("m_eDoorState")
		local state = rawState ~= nil and tonumber(rawState) or nil
		-- Source door states: 0=CLOSED, 1=OPENING, 2=OPEN, 3=CLOSING
		if state == 1 or state == 2 then
			return true
		end
	end
	if vol and vol.DoorUseEntity == door then
		if vol.DoorUseYaw and door.GetAngles then
			local ang = door:GetAngles()
			if ang and math.abs(math.AngleDifference(ang.y or 0, vol.DoorUseYaw)) > 8 then
				return true
			end
		end
		if vol.DoorUsePos and door.GetPos then
			local pos = door:GetPos()
			if pos and pos:DistToSqr(vol.DoorUsePos) > 6 * 6 then
				return true
			end
		end
	end
	return false
end

local function clearDoorState(vol)
	vol.DoorEntity = nil
	vol.DoorHitPos = nil
	vol.DoorBehindBarricade = nil
	vol.HumanWantOpenDoor = nil
	vol.DoorInteractSince = nil
	vol.DoorUseEntity = nil
	vol.DoorUseYaw = nil
	vol.DoorUsePos = nil
	vol.DoorUseTime = nil
	vol.DoorUseCount = nil
	vol.NextDoorUsePulse = nil
	vol.OpenDoorStuckSince = nil
	vol.OpenDoorUseCount = nil
	vol.OpenDoorAvoidDir = nil
	vol.OpenDoorAvoidUntil = nil
end

function D3bot.Basics.TryInteractDoor(bot, mem, actions, moveDir, facesHindrance)
	local now = CurTime()
	local vol = mem.Volatile
	if not vol then return false end

	local isUndead = (not bot.Team) or (bot:Team() == TEAM_UNDEAD)
	local aimDir = bot:GetAimVector()
	local probeDir = (moveDir and moveDir:Length2DSqr() >= 0.01) and moveDir or aimDir

	if (vol.NextDoorCheck or 0) <= now then
		vol.NextDoorCheck = now + 0.2
		local eyePos = bot:EyePos()
		local filter = getDoorProbeFilter(bot)
		local behindBarricade = false
		local tr = util.TraceLine({
			start = eyePos,
			endpos = eyePos + aimDir * 85,
			filter = filter,
			mask = MASK_SOLID,
		})
		local cadeBlocker = (tr.Hit and IsValid(tr.Entity) and not isDoorEntity(tr.Entity)) and tr.Entity or nil
		-- 细射线没打到门时，改用齐腰盒体沿移动方向探测（解决 Bot 透过门缝瞄准水晶/人类但身体被门板卡住）
		if not (tr.Hit and IsValid(tr.Entity) and isDoorEntity(tr.Entity)) then
			local waistPos = bot:GetPos() + DOOR_WAIST_OFFSET
			tr = util.TraceHull({
				start = waistPos,
				endpos = waistPos + probeDir * 72,
				mins = DOOR_HULL_MINS,
				maxs = DOOR_HULL_MAXS,
				filter = filter,
				mask = MASK_SOLID,
			})
			if not cadeBlocker and tr.Hit and IsValid(tr.Entity) and not isDoorEntity(tr.Entity) then
				cadeBlocker = tr.Entity
			end
		end
		-- 人类虚化穿障时，路障架子可能贴在关闭木门前挡住首次探测：穿透该路障再探一次，识别门板先开再过
		if not isUndead and not (tr.Hit and IsValid(tr.Entity) and isDoorEntity(tr.Entity)) and IsValid(cadeBlocker) then
			local hitEnt = cadeBlocker
			local isCade = (D3bot.WorldCache and D3bot.WorldCache.IsBarricadeEntity and D3bot.WorldCache.IsBarricadeEntity(hitEnt))
				or (hitEnt.IsNailed and hitEnt:IsNailed())
			if isCade then
				local waistPos = bot:GetPos() + DOOR_WAIST_OFFSET
				local passFilter = getDoorProbeFilter(bot, hitEnt)
				local tr2 = util.TraceLine({
					start = waistPos,
					endpos = waistPos + probeDir * 95,
					filter = passFilter,
					mask = MASK_SOLID,
				})
				if tr2.Hit and IsValid(tr2.Entity) and isDoorEntity(tr2.Entity) then
					tr = tr2
					behindBarricade = true
				end
			end
		end
		if tr.Hit and IsValid(tr.Entity) and isDoorEntity(tr.Entity) then
			if vol.DoorEntity ~= tr.Entity then
				-- Preserve DoorInteractSince when sliding between leaves of a double door so E-retry cannot reset forever
				local prevDoor = vol.DoorEntity
				local prevSince = vol.DoorInteractSince
				local carrySince = false
				if prevSince and IsValid(prevDoor) and facesHindrance
					and prevDoor.GetPos and tr.Entity.GetPos then
					local pA, pB = prevDoor:GetPos(), tr.Entity:GetPos()
					if pA and pB and pA:DistToSqr(pB) <= 140 * 140 then
						carrySince = true
					end
				end
				clearDoorState(vol)
				vol.DoorEntity = tr.Entity
				vol.DoorInteractSince = carrySince and prevSince or now
			end
			vol.DoorHitPos = tr.HitPos
			vol.DoorBehindBarricade = behindBarricade
			vol.DoorInteractSince = vol.DoorInteractSince or now
		else
			clearDoorState(vol)
		end
	end

	local door = vol.DoorEntity
	if not IsValid(door) then
		clearDoorState(vol)
		return false
	end

	-- Already committed to attacking this door (e.g. from OnDoDamage / previous escalation): do not reset back to IN_USE
	if isUndead and mem.BarricadeAttackEntity == door and (mem.BarricadeLockUntil or 0) > now
		and not (D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and D3bot.ClassTraits.HasTrait(bot, "chem_burster")) then
		local breakable = isNailedDoorEntity(door) or D3bot.Basics.GetDoorBreakableInfo(door)
		if breakable then
			actions.Use = false
			actions.Attack = true
			return true
		end
	end

	-- 门本身被钉死：僵尸直接拆门，人类绝不破坏友方钉门，交给 IN_ZOOM 虚化穿障或绕路
	if isNailedDoorEntity(door) then
		if not isUndead then
			vol.HumanWantOpenDoor = nil
			actions.Use = false
			actions.Attack = false
			return false
		end
		mem.BarricadeAttackEntity = door
		mem.BarricadeAttackPos = vol.DoorHitPos or door:WorldSpaceCenter()
		mem.BarricadeLockUntil = now + 2.5
		actions.Attack = true
		return true
	end

	-- 门已上锁但可被破坏（例如非 spawnflag 2048 的上锁旋转门）：
	-- 僵尸直接拆门；人类仅在门未上钉且可卸时把门卸掉（绝不碰上钉门或友方路障）
	if not isDoorOpeningOrOpen(door, vol) and isLockedDoorEntity(door) then
		if not isUndead then
			vol.HumanWantOpenDoor = nil
			if D3bot.Basics.GetDoorBreakableInfo(door) then
				vol.HumanBreakDoor = door
				vol.HumanBreakDoorPos = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
				vol.HumanBreakDoorUntil = now + 2.5
			end
			actions.Use = false
			actions.Attack = false
			return false
		end
		if D3bot.Basics.GetDoorBreakableInfo(door)
			and not (D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and D3bot.ClassTraits.HasTrait(bot, "chem_burster")) then
			mem.BarricadeAttackEntity = door
			mem.BarricadeAttackPos = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
			mem.BarricadeLockUntil = now + 2.5
			actions.Use = false
			actions.Attack = true
			return true
		end
	end

	-- 门已处于正在开启/已打开状态，或上次按 E 后角度/位移已显著变化：
	-- 正常通行时绝不按 E 关门；若身体被敞开的门板死死卡在门后 V 型夹角，先沿门轴→门外缘绕出，
	-- 持续受阻 >=1.6s 再按需打门或推门脱困！
	if isDoorOpeningOrOpen(door, vol) then
		vol.DoorInteractSince = nil
		vol.HumanWantOpenDoor = nil
		if not facesHindrance then
			vol.OpenDoorStuckSince = nil
			vol.OpenDoorUseCount = nil
			vol.OpenDoorAvoidDir = nil
			vol.OpenDoorAvoidUntil = nil
			actions.Use = false
			actions.Attack = false
			return false
		end

		vol.OpenDoorStuckSince = vol.OpenDoorStuckSince or now
		local stuckDur = now - vol.OpenDoorStuckSince
		if door.GetPos and door.LocalToWorld and door.OBBCenter then
			local tipVec = door:LocalToWorld(door:OBBCenter()) - door:GetPos()
			tipVec.z = 0
			if tipVec:Length2DSqr() > 4 then
				tipVec:Normalize()
				vol.OpenDoorAvoidDir = tipVec
				vol.OpenDoorAvoidUntil = now + 0.9
			end
		end

		-- 自动评估打门性价比（仅僵尸：卡门尸群数量、Boss/队伍DPS、门剩余血量与协同集火）：
		-- 性价比 >= 1.0 且受阻 >= 0.35s 时直接集火拆门，永久清除卡点！
		if isUndead and stuckDur >= 0.35 then
			local shouldBreak, roi, info = D3bot.Basics.EvaluateDoorBreakValue(door, bot, stuckDur)
			if shouldBreak then
				door._D3botBreakCommittedUntil = now + 4.0
				mem.BarricadeAttackEntity = door
				mem.BarricadeAttackPos = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
				mem.BarricadeLockUntil = now + 3.0
				mem.DoorBreakROI = roi
				mem.DoorBreakTTB = info.ttb
				mem.DoorBreakJammed = info.jammed
				actions.Use = false
				actions.Attack = true
				return true
			end
		end

		-- 低性价比（例如单个小僵尸独自卡满血门）持续 >= 1.6s 仍脱不出夹角：
		-- 优先尝试推门一次挪开门板；若推不动则僵尸切回打门兜底
		if stuckDur >= 1.6 then
			if (vol.OpenDoorUseCount or 0) == 0 and (now - (vol.LastOpenDoorUsePulse or 0)) >= 2.5 then
				vol.LastOpenDoorUsePulse = now
				vol.OpenDoorUseCount = 1
				vol.OpenDoorStuckSince = nil
				local lookTarget = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
				local eyePos = bot.EyePos and bot:EyePos()
				if lookTarget and eyePos then
					local lookVec = lookTarget - eyePos
					if lookVec:LengthSqr() > 0.01 then
						mem.Angs = lookVec:Angle()
					end
				end
				actions.Use = true
				actions.Attack = false
				mem.ForceRecomputePath = true
				return true
			elseif isUndead and (vol.OpenDoorUseCount or 0) >= 1
				and D3bot.Basics.GetDoorBreakableInfo(door)
				and not (D3bot.ClassTraits and D3bot.ClassTraits.HasTrait and D3bot.ClassTraits.HasTrait(bot, "chem_burster")) then
				door._D3botBreakCommittedUntil = now + 4.0
				mem.BarricadeAttackEntity = door
				mem.BarricadeAttackPos = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
				mem.BarricadeLockUntil = now + 3.0
				actions.Use = false
				actions.Attack = true
				return true
			end
		end

		actions.Use = false
		actions.Attack = false
		return false
	end
	vol.OpenDoorStuckSince = nil
	vol.OpenDoorUseCount = nil
	vol.OpenDoorAvoidDir = nil
	vol.OpenDoorAvoidUntil = nil

	-- 门未上钉但经过多次按 E 重试（>=2 次且距首按 >=1.25s）或总阻塞 >=1.8s 仍纹丝不动：
	-- 优先穿透检测门后是否被障碍物/路障顶住，先打障碍物再考虑打门
	local useCount = vol.DoorUseCount or 0
	local stuckOnDoor = (vol.DoorUseEntity == door and vol.DoorUseTime and useCount >= 2 and (now - vol.DoorUseTime >= 1.25))
		or (vol.DoorInteractSince and (now - vol.DoorInteractSince >= 1.8))
	if stuckOnDoor then
		if not isUndead then
			-- 人类多次按 E 仍打不开（例如被门前路障顶死无法摆开）：
			-- 若门本身未上钉且可卸，直接把门卸掉腾出通道；绝不砸友方路障！
			vol.HumanWantOpenDoor = nil
			if D3bot.Basics.GetDoorBreakableInfo(door) then
				vol.HumanBreakDoor = door
				vol.HumanBreakDoorPos = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
				vol.HumanBreakDoorUntil = now + 2.5
			else
				clearDoorState(vol)
				mem.ForceRecomputePath = true
			end
			actions.Use = false
			actions.Attack = false
			return false
		end
		local behindEnt, behindPos = findBarricadeBehindDoor(bot, door, probeDir, vol.DoorHitPos)
		if IsValid(behindEnt) and behindPos then
			mem.BarricadeAttackEntity = behindEnt
			mem.BarricadeAttackPos = behindPos
			mem.BarricadeLockUntil = now + 2.5
			clearDoorState(vol)
			actions.Attack = true
			return false
		end

		-- 门后无路障但依然打不开（锁死的地图门）：升级为砸门
		mem.BarricadeAttackEntity = door
		mem.BarricadeAttackPos = vol.DoorHitPos or door:WorldSpaceCenter()
		mem.BarricadeLockUntil = now + 2.5
		actions.Attack = true
		return true
	end

	-- 人类遇到未上钉的关闭门：先标记需暂停虚化穿障（GM:PlayerUse 禁止虚化态按 E），待退出虚化后按 E 开门
	if not isUndead then
		vol.HumanWantOpenDoor = door
		if bot.GetBarricadeGhosting and bot:GetBarricadeGhosting() then
			actions.Use = false
			actions.Attack = false
			return true
		end
	end

	-- 未上钉且尚未按过 E，或达到重试冷却（最多 3 次脉冲）：对齐门板视线并按 IN_USE 开门
	local firstPulse = (vol.DoorUseEntity ~= door) or (not vol.DoorUseTime)
	local retryPulse = (not firstPulse) and (useCount < 3) and (vol.NextDoorUsePulse and now >= vol.NextDoorUsePulse)
	if firstPulse or retryPulse then
		if firstPulse then
			vol.DoorUseEntity = door
			vol.DoorUseYaw = door.GetAngles and door:GetAngles().y or nil
			vol.DoorUsePos = door.GetPos and door:GetPos() or nil
			vol.DoorUseTime = now
			vol.DoorUseCount = 1
		else
			vol.DoorUseCount = useCount + 1
		end
		vol.NextDoorUsePulse = now + 0.55

		-- Source +use 沿实际视线判定：齐腰盒体命中的门必须将视线转向门板命中点
		local lookTarget = vol.DoorHitPos or (door.WorldSpaceCenter and door:WorldSpaceCenter())
		local eyePos = bot.EyePos and bot:EyePos()
		if lookTarget and eyePos then
			local lookVec = lookTarget - eyePos
			if lookVec:LengthSqr() > 0.01 then
				mem.Angs = lookVec:Angle()
			end
		end

		-- 若路障架子隔在门前挡住引擎默认 +use 射线，在满足 GM:PlayerUse 全部守卫时合法触发 door:Use 开门
		if not isUndead and vol.DoorBehindBarricade and door.Use
			and now >= (door.m_AntiDoorSpam or 0)
			and not (bot.GetBarricadeGhosting and bot:GetBarricadeGhosting()) then
			door.m_AntiDoorSpam = now + 0.85
			door:Use(bot, bot, USE_ON or 1, 1)
		end

		actions.Use = true
	end
	actions.Attack = false
	return true
end

---Shared throttled barricade scan on hindrance (used by Fallback, Headcrab, and Flesh Creeper).
---Removes the old 1.5s D3bot_LastDamage blind gap so multi-layer barricades transition immediately.
function D3bot.Basics.ScanBarricadeOnHindrance(bot, mem, facesHindrance, moveDir)
	if not facesHindrance or not mem then return false end
	local vol = mem.Volatile
	if not vol then return false end
	local now = CurTime()
	local hasActiveLock = IsValid(mem.BarricadeAttackEntity) and (mem.BarricadeLockUntil or 0) > now
	if hasActiveLock then return false end
	if (vol.NextBarricadeScan or 0) > now then return false end
	vol.NextBarricadeScan = now + 0.15

	local entity, entityPos = bot:D3bot_FindBarricadeEntity(1, moveDir)
	if IsValid(entity) and entityPos then
		if entity:GetClass() == "prop_creepernest" then
			vol.NestBlockingStart = vol.NestBlockingStart or now
			return false
		end
		-- 正在由 TryInteractDoor 尝试按 E 开启的未上钉门：禁止 ScanBarricadeOnHindrance 抢锁砸门
		if isDoorEntity(entity) and not isNailedDoorEntity(entity) then
			local lockedBreakable = isLockedDoorEntity(entity) and D3bot.Basics.GetDoorBreakableInfo(entity)
			local triedEnough = lockedBreakable
				or ((vol.DoorUseEntity == entity) and ((vol.DoorUseCount or 0) >= 2)
					and vol.DoorUseTime and ((now - vol.DoorUseTime) >= 1.25))
				or (vol.DoorInteractSince and ((now - vol.DoorInteractSince) >= 1.8))
			if not triedEnough then
				return false
			end
		end
		mem.BarricadeAttackEntity = entity
		mem.BarricadeAttackPos = entityPos
		mem.BarricadeLockUntil = now + 3.0
		return true
	end
	return false
end

---Shared net-displacement staged stuck recovery for Fallback, Headcrab, and Flesh Creeper.
---Prevents transient >40u/s jitter from resetting stuck timers; requires real >85u net displacement to clear.
---@param bot Player
---@param mem table
---@param actions table
---@param facesHindrance boolean
---@param majorStuck boolean
---@param opts table|nil { skipStuck, isBoss, isBaby, onRetarget, onWarp }
---@return string action "none" | "retarget" | "warp" | "suicide"
function D3bot.Basics.UpdateStuckRecovery(bot, mem, actions, facesHindrance, majorStuck, opts)
	if not mem or not mem.Volatile then return "none" end
	local vol = mem.Volatile
	local now = CurTime()
	opts = opts or {}

	if opts.skipStuck then
		vol.StuckSince = nil
		vol.StuckStage = nil
		vol.StuckAnchorPos = nil
		return "none"
	end

	local botPos = bot:GetPos()
	local recentDamage = bot.D3bot_LastDamage and (now - bot.D3bot_LastDamage <= 4)

	if majorStuck or (facesHindrance and not recentDamage) then
		if not vol.StuckSince then
			vol.StuckSince = now
			vol.StuckAnchorPos = Vector(botPos.x, botPos.y, botPos.z)
		end
	elseif vol.StuckSince then
		-- Only clear stuck state when bot actually moved >= 85u net 2D displacement away from anchor (or dealt damage)
		local anchor = vol.StuckAnchorPos
		local movedClear = false
		if recentDamage then
			movedClear = true
		elseif anchor then
			local dx = botPos.x - anchor.x
			local dy = botPos.y - anchor.y
			if (dx * dx + dy * dy) >= 85 * 85 then
				movedClear = true
			end
		elseif bot.D3bot_GetRecentNetDisplacementSqr then
			local netSqr = bot:D3bot_GetRecentNetDisplacementSqr(3)
			if netSqr and netSqr >= 85 * 85 then
				movedClear = true
			end
		end
		if movedClear then
			vol.StuckSince = nil
			vol.StuckStage = nil
			vol.StuckAnchorPos = nil
		end
	end

	if not vol.StuckSince then
		return "none"
	end

	local evalFn = D3bot.Handlers and D3bot.Handlers.Undead_Fallback and D3bot.Handlers.Undead_Fallback.EvaluateStuckRecovery
	if not evalFn then return "none" end

	local stuckState = vol._StuckState
	if not stuckState then
		stuckState = {}
		vol._StuckState = stuckState
	end
	stuckState.now = now
	stuckState.stuckSince = vol.StuckSince
	stuckState.lastDamage = bot.D3bot_LastDamage or 0
	stuckState.isBoss = opts.isBoss == true
	stuckState.isBaby = opts.isBaby == true
	stuckState.suicideEnabled = D3bot.StuckSuicideEnabled ~= false
	stuckState.suicideSec = D3bot.StuckSuicideSec or 15
	stuckState.lastWarpAt = vol.LastBossWarpAt or -999
	stuckState.stuckStage = vol.StuckStage or 0

	local action = evalFn(stuckState)
	if action == "retarget" then
		vol.StuckStage = 1
		mem.BarricadeAttackEntity = nil
		mem.BarricadeAttackPos = nil
		mem.BarricadeLockUntil = nil
		mem.ForceRecomputePath = true
		if actions then
			actions.Jump = true
			actions.Duck = true
		end
		if opts.onRetarget then
			opts.onRetarget(bot)
		end
	elseif action == "warp" then
		vol.LastBossWarpAt = now
		vol.StuckSince = now
		vol.StuckAnchorPos = Vector(botPos.x, botPos.y, botPos.z)
		vol.StuckStage = 1
		if opts.onWarp and opts.onWarp(bot) then
			mem.ForceRecomputePath = true
			if opts.onRetarget then
				opts.onRetarget(bot)
			end
		end
	elseif action == "suicide" then
		vol.StuckSince = nil
		vol.StuckStage = nil
		vol.StuckAnchorPos = nil
		if bot:Team() == TEAM_UNDEAD and not bot.D3bot_TracertNoSuicide then
			bot:Kill()
		end
	end
	return action
end

---Full-hull edge trace along node -> nextNode (filtering players/teammates).
---Returns true ONLY when solid world geometry or an unbreakable static prop blocks traversal.
---NEVER penalizes on `not tr.Hit` or teammate crowding!
local function forwardTraceShouldPenalize(bot, nodeOrNil, nextNodeOrNil)
	local botPos = bot:GetPos()
	local nextPos = nextNodeOrNil and getNodePos(nextNodeOrNil) or nil
	local startPos
	local endPos
	if nextPos then
		local nodePos = nodeOrNil and getNodePos(nodeOrNil) or botPos
		startPos = Vector(nodePos.x, nodePos.y, nodePos.z + 20)
		local dir = nextPos - nodePos
		local len = dir:Length()
		if len < 8 then
			startPos = Vector(botPos.x, botPos.y, botPos.z + 20)
			dir = nextPos - botPos
			len = dir:Length()
		end
		if len < 4 then return false end
		local probeLen = math.min(len, 160)
		endPos = startPos + dir * (probeLen / len)
	else
		startPos = Vector(botPos.x, botPos.y, botPos.z + 20)
		endPos = startPos + bot:GetAimVector() * 80
	end

	local filter = getDoorProbeFilter(bot)
	local tr
	if util.TraceHull then
		local mem = bot.D3bot_Mem
		local halfW = math.max(8, math.min(24, ((mem and mem.HullWidth) or 32) * 0.45))
		local h = math.max(24, math.min(52, ((mem and mem.CrouchHeight) or 36)))
		tr = util.TraceHull({
			start = startPos,
			endpos = endPos,
			mins = Vector(-halfW, -halfW, 0),
			maxs = Vector(halfW, halfW, h),
			filter = filter,
			mask = MASK_PLAYERSOLID,
		})
	else
		tr = util.TraceLine({
			start = startPos,
			endpos = endPos,
			filter = filter,
			mask = MASK_PLAYERSOLID,
		})
	end

	-- Nothing hit (or only teammates filtered out): NEVER penalize/blacklist this edge!
	if not tr or not tr.Hit then return false end
	if tr.HitWorld then return true end
	if IsValid(tr.Entity) and tr.Entity:IsPlayer() then return false end
	-- Humans cannot smash friendly nailed barricades/cabinets sealing a window: penalize any
	-- blocked non-door edge after sustained sidestep failure so humans reroute to open doorways!
	local isHuman = bot.Team and TEAM_UNDEAD and (bot:Team() ~= TEAM_UNDEAD)
	if isHuman then
		if isDoorEntity(tr.Entity) and not isNailedDoorEntity(tr.Entity) and not isLockedDoorEntity(tr.Entity) then
			return false
		end
		return true
	end
	return not isBreakableObstacle(tr.Entity)
end

---Unified stuck / obstacle / nest-blocking avoidance state machine.
---Handles:
---  1. Nest-blocking multi-phase strafe/backstep (when mem.Volatile.NestBlockingUntil > now)
---  2. Two alternating sidesteps on sustained hindrance
---  3. Edge blacklisting via D3bot.NavGraph.BlacklistEdge + path recomputation on persistent block
---@param bot Player
---@param mem table
---@param actions table
---@param facesHindrance boolean
---@param nodeOrNil any
---@param nextNodeOrNil any
---@return boolean recovering
---@return number|nil overrideForward
---@return number|nil overrideSide
function D3bot.Basics.ApplyObstacleAvoidance(bot, mem, actions, facesHindrance, nodeOrNil, nextNodeOrNil)
	local now = CurTime()
	local maxSpeed = bot:GetMaxSpeed() or 220

	-- 1. Active nest-blocking avoidance (shared across all undead handlers)
	local vol = mem.Volatile
	if vol and vol.NestBlockingStart then
		local elapsed = now - vol.NestBlockingStart
		if elapsed < NEST_AVOID_DURATION and facesHindrance then
			local phase = math.floor(elapsed / 0.4) % 4
			local fwd, side
			if phase == 0 then
				fwd, side = -maxSpeed * 0.75, maxSpeed * 0.7
			elseif phase == 1 then
				fwd, side = 0, -maxSpeed
			elseif phase == 2 then
				fwd, side = -maxSpeed * 0.75, -maxSpeed * 0.7
			else
				fwd, side = 0, maxSpeed
			end
			actions.MoveForward = fwd > 0
			actions.MoveBackward = fwd < 0
			actions.MoveRight = side > 0
			actions.MoveLeft = side < 0
			actions.Attack = false
			return true, fwd, side
		else
			vol.NestBlockingStart = nil
		end
	end

	-- 1b. Open-door leaf V-pocket escape: steer directly toward the door's free outer tip
	if vol and vol.OpenDoorAvoidDir and (vol.OpenDoorAvoidUntil or 0) > now and facesHindrance then
		local tip = vol.OpenDoorAvoidDir
		local eyeAng = bot.EyeAngles and bot:EyeAngles()
		local eyeFwd = eyeAng and eyeAng.Forward and eyeAng:Forward()
		local eyeRight = eyeAng and eyeAng.Right and eyeAng:Right()
		if eyeFwd and eyeRight then
			local flen = math.sqrt(eyeFwd.x * eyeFwd.x + eyeFwd.y * eyeFwd.y)
			local rlen = math.sqrt(eyeRight.x * eyeRight.x + eyeRight.y * eyeRight.y)
			if flen > 0.001 and rlen > 0.001 then
				local fx, fy = eyeFwd.x / flen, eyeFwd.y / flen
				local rx, ry = eyeRight.x / rlen, eyeRight.y / rlen
				local fwd = (tip.x * fx + tip.y * fy) * maxSpeed
				local side = (tip.x * rx + tip.y * ry) * maxSpeed
				actions.MoveForward = fwd > 0
				actions.MoveBackward = fwd < 0
				actions.MoveRight = side > 0
				actions.MoveLeft = side < 0
				return true, fwd, side
			end
		end
	end

	if not facesHindrance then
		mem.HindranceSince = nil
		mem.SidestepUntil = nil
		mem.SidestepCount = nil
		return false, nil, nil
	end

	mem.HindranceSince = mem.HindranceSince or now
	if now - mem.HindranceSince < HINDRANCE_BEFORE_SIDESTEP and not mem.SidestepUntil then
		return false, nil, nil
	end

	if not mem.SidestepUntil or now >= mem.SidestepUntil then
		mem.SidestepCount = (mem.SidestepCount or 0) + 1
		if mem.SidestepCount > 3 then
			local isHuman = bot.Team and TEAM_UNDEAD and (bot:Team() ~= TEAM_UNDEAD)
			if mem.PathSource == "Recast" then
				-- Temporarily bypass Recast if a bot repeatedly fails to squeeze past a tight doorway/obstacle.
				-- For humans actively ghosting through a barricade, stay on Recast (don't drop onto D3botNav window links!).
				local ghosting = isHuman and bot.GetBarricadeGhosting and bot:GetBarricadeGhosting()
				if not ghosting then
					mem.RecastBypassUntil = now + (isHuman and 2.0 or 3.5)
				end
			elseif nodeOrNil and nextNodeOrNil and forwardTraceShouldPenalize(bot, nodeOrNil, nextNodeOrNil) then
				-- Per-bot soft path cost penalty so open doorways override a blocked/sealed window shortcut
				if bot.D3bot_AddEdgePenalty then
					bot:D3bot_AddEdgePenalty(nodeOrNil, nextNodeOrNil, isHuman and 2500 or 1500)
				end
			end
			mem.ForceRecomputePath = true
			mem.HindranceSince = nil
			mem.SidestepUntil = nil
			mem.SidestepCount = nil
			return false, nil, nil
		end
		mem.SidestepUntil = now + SIDESTEP_DURATION
		mem.SidestepSign = (mem.SidestepCount % 2 == 1) and 1 or -1
	end

	-- Phases 1-2 slide diagonally forward past doorframes/pillars; phase 3 steps diagonally back out of 90-deg concave pockets
	local fwd = (mem.SidestepCount == 3) and (-maxSpeed * 0.35) or (maxSpeed * 0.35)
	local side = (mem.SidestepSign < 0 and 1 or -1) * maxSpeed
	actions.MoveLeft = mem.SidestepSign > 0
	actions.MoveRight = mem.SidestepSign < 0
	actions.MoveForward = fwd > 0
	actions.MoveBackward = fwd < 0
	return true, fwd, side
end

-- Backwards-compatible alias
D3bot.Basics.ApplyHindranceRecovery = D3bot.Basics.ApplyObstacleAvoidance

---Let the bot suicide or retarget based on the node Wall parameter.
---@param bot Player
function D3bot.Basics.SuicideOrRetarget(bot)
	local mem = bot.D3bot_Mem
	if not mem then return end
	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil
	if not nodeOrNil or not nextNodeOrNil then return end

	local nodePos = getNodePos(nodeOrNil)
	local nextPos = getNodePos(nextNodeOrNil)
	if not nodePos or not nextPos then return end

	if nextPos.z > nodePos.z + 55 then
		local nextParams = getNodeParams(nextNodeOrNil)
		local wallParam = nextParams and nextParams.Wall
		if wallParam == "Retarget" then
			local handler = D3bot.GetPlayerHandler and D3bot.GetPlayerHandler(bot)
			if handler and handler.RerollTarget then
				handler.RerollTarget(bot)
			end
		elseif wallParam == "Suicide" and bot:Team() == TEAM_UNDEAD and not bot.D3bot_TracertNoSuicide then
			bot:Kill()
		end
	end
end

--------------------------------------------------------------------------------
-- Shared Locomotion Core (deduplicates Walk and WalkAttackAuto)
--------------------------------------------------------------------------------

---@param bot Player
---@param movePos Vector
---@param origin Vector
---@param actions table
---@param opts table { slowdown, proximity, minInvProximity, shouldClimb, facesTgt }
local mathRad = math.rad
local mathCos = math.cos
local mathSin = math.sin
local mathSqrt = math.sqrt
local mathMin = math.min
local mathAbs = math.abs
local AIM_BONE_VEC = Vector(0, 0, 0)
local AIM_EYE_FALLBACK_VEC = Vector(0, 0, 0)
local LOF_CENTER_VEC = Vector(0, 0, 0)

local function resetBotActions(mem)
	local a = mem._Actions
	if not a then
		a = {}
		mem._Actions = a
	else
		for k in pairs(a) do
			a[k] = nil
		end
	end
	return a
end

local function fillMoveOpts(mem, slowdown, proximity, minInvProximity, shouldClimb, attackMode, attackBarricade, facesTgt)
	local opts = mem._MoveOpts
	if not opts then
		opts = {}
		mem._MoveOpts = opts
	end
	opts.slowdown = slowdown
	opts.proximity = proximity
	opts.minInvProximity = minInvProximity
	opts.shouldClimb = shouldClimb
	opts.attackMode = attackMode
	opts.attackBarricade = attackBarricade
	opts.facesTgt = facesTgt
	return opts
end

local function isCloseToNextNode(bot, origin, nextNodeOrNil)
	if not nextNodeOrNil then return false end
	local _, hullTop = bot:GetHull()
	local hullX = hullTop and math.abs(hullTop.x) or 16
	local hullY = hullTop and math.abs(hullTop.y) or 16
	local halfHullWidth = math.max(hullX, hullY) + 5
	local closestDiff = origin - getClosestPoint(nextNodeOrNil, origin)
	return closestDiff:Length2DSqr() <= halfHullWidth * halfHullWidth
end

local function moveInternal(bot, movePos, origin, actions, opts)
	local mem = bot.D3bot_Mem
	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil
	local nodeParams = getNodeParams(nodeOrNil)
	local nextParams = getNodeParams(nextNodeOrNil)
	local linkParams = getLinkParams(nextNodeOrNil, nodeOrNil) or getLinkParams(nodeOrNil, nextNodeOrNil)

	local duckParam = nodeParams and nodeParams.Duck
	local duckToParam = nextParams and nextParams.DuckTo
	local jumpParam = nodeParams and nodeParams.Jump
	local jumpToParam = nextParams and nextParams.JumpTo
	local ladderParam = nodeParams and nodeParams.Ladder
	local pathParam = linkParams and linkParams.Path
	local nextMaxHeightParam = nextParams and nextParams.MaxHeight

	if not jumpToParam and linkParams and linkParams.Jumping == "Needed" and nextNodeOrNil and nodeOrNil then
		local nodePos = getNodePos(nodeOrNil)
		local nextPos = getNodePos(nextNodeOrNil)
		if nodePos and nextPos and nextPos.z > nodePos.z then
			jumpToParam = "Close"
		end
	end

	-- SourceNav attribute parity: honor NAV_MESH_CROUCH / NAV_MESH_JUMP & step-up height when no manual params exist.
	local nav = getNav()
	if nav and nav.IsSourceNav and nav.IsSourceNav() then
		local attrCrouch = NAV_MESH_CROUCH or 1
		local attrJump = NAV_MESH_JUMP or 2
		if not duckParam and nodeOrNil and nodeOrNil.HasAttributes and nodeOrNil:HasAttributes(attrCrouch) then
			duckParam = "Always"
		end
		if not duckToParam and nextNodeOrNil and nextNodeOrNil.HasAttributes and nextNodeOrNil:HasAttributes(attrCrouch) then
			duckToParam = "Close"
		end
		if not jumpParam and nodeOrNil and nodeOrNil.HasAttributes and nodeOrNil:HasAttributes(attrJump) then
			jumpParam = "Always"
		end
		if not jumpToParam and nextNodeOrNil then
			if nextNodeOrNil.HasAttributes and nextNodeOrNil:HasAttributes(attrJump) then
				jumpToParam = "Close"
			elseif nodeOrNil then
				local nodePos = getNodePos(nodeOrNil)
				local nextPos = getNodePos(nextNodeOrNil)
				if nodePos and nextPos and (nextPos.z - nodePos.z) > 22 then
					jumpToParam = "Close"
				end
			end
		end
	end

	local onLadder = (MOVETYPE_LADDER ~= nil) and (bot:GetMoveType() == MOVETYPE_LADDER)
	local volFlags = (nav and nav.GetVolumeFlagsAt) and nav.GetVolumeFlagsAt(origin, mem._VolScratch) or nil
	if volFlags and not mem._VolScratch then
		mem._VolScratch = volFlags
	end

	-- Compute movement vector in bot's local 2D heading frame
	local movementVector = movePos - origin
	local verticalDelta = movePos.z - origin.z
	local proximity = opts.proximity or 10
	local minInv = opts.minInvProximity or 0
	local invProximity = math.Clamp((movementVector:Length2D() - proximity) / 60, minInv, 1)
	local speed = (bot:GetMaxSpeed() or 220) * ((opts.slowdown and not onLadder) and invProximity or 1)
	local velocity = onLadder and bot:GetVelocity():Length() or bot:GetVelocity():Length2D()
	local facesHindrance = velocity < 0.25 * speed
	if onLadder and math.abs(verticalDelta) > 12 then
		-- On vertical ladders, pure forward (+W) along climb pitch climbs straight up/down without sliding sideways off
		movementVector = Vector(speed, 0, 0)
	else
		movementVector.z = 0
		if movementVector:Length2DSqr() > 0.0001 then
			movementVector:Normalize()
		end
		-- Phase 1 Context Steering: smoothly deflect around unbreakable local obstacles, BlockAll volumes & teammate crowding
		local cs = D3bot.ContextSteering
		if cs and D3bot.UseContextSteering ~= false and not opts.shouldClimb and not opts.attackBarricade and movementVector:Length2DSqr() > 0.0001 then
			local flankSign = 0
			if mem.UtilityFlankActive then
				local idx = bot.EntIndex and bot:EntIndex() or 1
				flankSign = (idx % 2 == 0) and 1 or -1
			end
			local active, sx, sy = cs.ComputeSteer(bot, mem, movementVector.x, movementVector.y, facesHindrance, flankSign)
			if active then
				movementVector.x = sx
				movementVector.y = sy
			end
		end
		movementVector:Mul(speed)
		-- Gentle zero-alloc offshoot jitter inside wide node areas helps slide past corners; disabled off-mesh, in crouch ducts, and on narrow beams
		local offshootYaw = 0
		if not opts.shouldClimb and not opts.attackBarricade and not opts.facesTgt then
			local narrowNode = (duckParam == "Always" or duckToParam == "Always")
				or (nodeParams and tonumber(nodeParams.MaxWidth) and tonumber(nodeParams.MaxWidth) <= 48)
				or (nodeOrNil and nodeOrNil.GetSizeX and nodeOrNil.GetSizeY and math.min(nodeOrNil:GetSizeX(), nodeOrNil:GetSizeY()) < 56)
			local insideCurNode = (nodeOrNil ~= nil) and (not narrowNode) and nodeContainsPos(nodeOrNil, origin, nil)
			if insideCurNode then
				local off = mem.AngsOffshoot
				offshootYaw = (off and (off.yaw or off.y) or 0) * 0.35
			end
		end
		local yawRad = mathRad(offshootYaw - mem.Angs.yaw)
		local c, s = mathCos(yawRad), mathSin(yawRad)
		local vx, vy = movementVector.x, movementVector.y
		movementVector.x = vx * c - vy * s
		movementVector.y = vx * s + vy * c
	end

	local now = CurTime()

	-- Anti-stuck when stuck crouching below geometry
	if mem.AntiStuckTime and mem.AntiStuckTime > now then
		if not bot:Crouching() then
			mem.AntiStuckTime = nil
		else
			movementVector = -0.5 * movementVector
			actions.Jump = true
			actions.Attack = true
		end
	end

	local minorStuck, majorStuck = bot:D3bot_CheckStuck()

	if not facesHindrance then
		mem.lastNoHindrance = now
	end

	-- Height / ducking parameters (FIXED: now applies consistently to both Walk and WalkAttackAuto!)
	if not duckParam and not duckToParam and not jumpParam and not jumpToParam then
		if nextMaxHeightParam and mem.Height and nextMaxHeightParam < mem.Height then
			actions.Duck = true
		end
	end
	if duckParam == "Always" or duckToParam == "Always" or (volFlags and volFlags.PreferCrouch) then
		actions.Duck = true
	end

	if duckToParam == "Close" and isCloseToNextNode(bot, origin, nextNodeOrNil) then
		actions.Duck = true
	end

	-- Ladder dismount handling (smooth exit without bouncing backward with Jump+Use or freezing for 0.5s)
	if pathParam == "Ladder" then
		mem.IsOnLadder = true
		mem.LadderExitSince = nil
	else
		if mem.IsOnLadder and ladderParam ~= "NoDismount" then
			if onLadder then
				-- Still attached to ladder after leaving ladder edge: step forward smoothly off top,
				-- only tap Use if trapped on ladder for > 0.6s.
				mem.LadderExitSince = mem.LadderExitSince or now
				if (now - mem.LadderExitSince) >= 0.6 then
					actions.Use = true
					mem.LadderExitSince = now
				end
			else
				mem.IsOnLadder = false
				mem.LadderExitSince = nil
			end
		else
			mem.IsOnLadder = false
			mem.LadderExitSince = nil
		end
	end

	-- Compute normalized horizontal move direction once for vaulting, door probes, and climbing checks
	local flatMoveDir = Vector(movePos.x - origin.x, movePos.y - origin.y, 0)
	if flatMoveDir:Length2DSqr() > 0.01 then
		flatMoveDir:Normalize()
	else
		flatMoveDir = nil
	end

	local shouldClimb = opts.shouldClimb == true
	local activeWeapon = bot:GetActiveWeapon()
	-- Dynamic wall-climbing for Fast/Slingshot/Agile/Classic/Super zombies even without static Climbing="Needed" annotations
	if not shouldClimb and IsValid(activeWeapon) and activeWeapon.GetClimbSurface then
		local alreadyClimbing = activeWeapon.GetClimbing and activeWeapon:GetClimbing()
		local climbGoalPos = (IsValid(mem.TgtOrNil) and mem.TgtOrNil:GetPos()) or (nextNodeOrNil and getNodePos(nextNodeOrNil)) or movePos
		if alreadyClimbing then
			shouldClimb = true
		elseif climbGoalPos then
			local climbDz = climbGoalPos.z - bot:GetPos().z
			local horizSqr = (climbGoalPos.x - bot:GetPos().x) ^ 2 + (climbGoalPos.y - bot:GetPos().y) ^ 2
			if climbDz > 72 and horizSqr <= 260 * 260 and activeWeapon:GetClimbSurface() then
				shouldClimb = true
			end
		end
	end

	if bot:GetMoveType() ~= MOVETYPE_LADDER then
		mem.IsOnLadder = false
		local botOnGround = bot:IsOnGround()
		if botOnGround or bot:WaterLevel() > 0 then
			if shouldClimb or jumpParam == "Always" or jumpToParam == "Always" then
				actions.Jump = true
			end
			if jumpToParam == "Close" and isCloseToNextNode(bot, origin, nextNodeOrNil) then
				actions.Jump = true
			end
			-- 地面低台阶/平地矮障碍物自动翻越起跳（受 Sunrust 式 NoJump / Stairs 区域保护，避免 1u 装饰笔刷或楼梯误跳）
			local allowAutoVault = not (volFlags and (volFlags.NoJump or volFlags.Stairs))
			if allowAutoVault and not actions.Jump and (minorStuck or facesHindrance) and jumpParam ~= "Disabled" and jumpToParam ~= "Disabled" then
				local botPos = bot:GetPos()
				local botFootZ = botPos.z
				local targetPos = (opts.attackMode and IsValid(mem.TgtOrNil)) and mem.TgtOrNil:GetPos() or movePos
				local dz = targetPos.z - botFootZ
				local hdx, hdy = targetPos.x - botPos.x, targetPos.y - botPos.y
				local horizClose = (hdx * hdx + hdy * hdy) <= (160 * 160)
				if horizClose and dz > 16 and dz <= 72 then
					actions.Jump = true
				elseif flatMoveDir and (mem.NextVaultCheck or 0) <= now then
					mem.NextVaultCheck = now + 0.3
					local vaultFilter = getDoorProbeFilter(bot)
					local kneeStart = Vector(botPos.x, botPos.y, botFootZ + 18)
					local chestStart = Vector(botPos.x, botPos.y, botFootZ + 52)
					local trKnee = util.TraceLine({
						start = kneeStart,
						endpos = kneeStart + flatMoveDir * 44,
						filter = vaultFilter,
						mask = MASK_PLAYERSOLID,
					})
					if trKnee.Hit and not isDoorEntity(trKnee.Entity) then
						local trChest = util.TraceLine({
							start = chestStart,
							endpos = chestStart + flatMoveDir * 48,
							filter = vaultFilter,
							mask = MASK_PLAYERSOLID,
						})
						if not trChest.Hit then
							actions.Jump = true
						end
					end
				end
			end
		else
			-- Duck across jump/vault arcs, upward motion, or step-ups to clear ledges without crouch-spamming when walking down stairs
			local velZ = bot:GetVelocity().z
			local recentJump = mem.LastJumpAt and (now - mem.LastJumpAt) <= 1.1
			if (recentJump and velZ > -260) or velZ > 40 or (verticalDelta > 12 and velZ > -220) then
				actions.Duck = true
			end
		end

		if shouldClimb then
			if not botOnGround then
				actions.Attack2 = true
				if IsValid(activeWeapon) and activeWeapon.GetClimbing and activeWeapon:GetClimbing() then
					local yaw1 = bot:GetForward():Angle().yaw
					local yaw2 = Vector(movePos.x - origin.x, movePos.y - origin.y, 0):Angle().yaw
					movementVector.y = math.AngleDifference(yaw2, yaw1)
					movementVector.x = (movePos.z - origin.z + 20) * 10
					if (math.abs(movementVector.x) < 20 or bot:GetVelocity():Length() < 10) and math.abs(movementVector.y) > 1 then
						movementVector.x = 0
					end
				elseif IsValid(activeWeapon) and not activeWeapon.PounceVelocity then
					-- Agile/Classic/Super Zombie require Velocity:LengthSqr() < 40000 (<200 u/s) to latch onto wall
					if bot:GetVelocity():LengthSqr() >= 36000 then
						movementVector.x = 0
						movementVector.y = 0
					end
				end
			elseif IsValid(activeWeapon) and not activeWeapon.PounceVelocity and bot:GetVelocity():LengthSqr() >= 36000 then
				-- Slow slightly before jumping into wall so non-Fast climbers satisfy <200 u/s latch rule
				movementVector.x = movementVector.x * 0.45
				movementVector.y = movementVector.y * 0.45
			end
		end
	elseif minorStuck then
		actions.Jump = true
		actions.Duck = true
		actions.Use = true
	end

	if duckParam == "Disabled" or duckToParam == "Disabled" then
		actions.Duck = false
	end
	-- Deterministic 1-tick jump edge release (replaces old 50% random jump suppression!)
	if jumpParam == "Disabled" or jumpToParam == "Disabled" or (volFlags and volFlags.NoJump) or (not actions.Duck and bot:Crouching()) then
		actions.Jump = false
	elseif actions.Jump and mem.WasPressingJump and bot:IsOnGround() then
		actions.Jump = false
	end
	mem.WasPressingJump = actions.Jump == true
	if actions.Jump then
		mem.LastJumpAt = now
	end

	-- Anti-stuck crouch counter
	if bot:GetMoveType() ~= MOVETYPE_LADDER
		and bot:IsOnGround()
		and bot:Crouching()
		and not actions.Duck
		and (not bot.D3bot_LastDamage or bot.D3bot_LastDamage < now - 2)
		and (not mem.lastNoHindrance or mem.lastNoHindrance < now - 2) then
		mem.AntiStuckCounter = (mem.AntiStuckCounter or 0) + 1
		if mem.AntiStuckCounter > 30 then
			mem.AntiStuckCounter = nil
			mem.AntiStuckTime = now + 1
		end
	else
		mem.AntiStuckCounter = nil
	end

	local facingDoor = false
	if facesHindrance then
		-- 持续受阻 >=0.45s 才失效直行缓存并短时回退导航点，避免单帧蹭到斜坡/队友就扭头折返
		local hinderedDur = mem.lastNoHindrance and (now - mem.lastNoHindrance) or 0
		if hinderedDur >= 0.45 then
			if mem.CanSeeTargetCache then
				mem.CanSeeTargetCache.ValidUntil = 0
			end
			if mem.CanWalkDirectlyCache then
				mem.CanWalkDirectlyCache.ValidUntil = 0
			end
			if nextNodeOrNil then
				mem.ForceFollowNavUntil = now + 1.2
			end
		end
	end

	-- 无论是否已撞停，只要未在梯子上即可按 0.2s 节流提前探测并按 E 开门，避免撞死门板才响应
	if not onLadder then
		facingDoor = D3bot.Basics.TryInteractDoor(bot, mem, actions, flatMoveDir, facesHindrance)
	elseif mem.Volatile then
		clearDoorState(mem.Volatile)
	end

	local isBurster = D3bot.ClassTraits and D3bot.ClassTraits.HasTrait(bot, "chem_burster") or false
	if not facingDoor then
		if isBurster then
			-- Chem Burster 左键为不可逆自爆：禁止在普通行走受阻/蹭墙时自动触发 Attack！
			actions.Attack = false
		elseif opts.attackMode then
			-- Only attack when actually within reach of target or locked barricade (no blind air-swings on crowding/slopes!)
			actions.Attack = (opts.facesTgt == true) or (opts.attackBarricade == true)
		else
			actions.Attack = (opts.attackBarricade == true) and not shouldClimb
		end
		-- Never spam IN_USE blindly from facesHindrance (TryInteractDoor handles doors explicitly).
	end

	if movementVector.x > 0 then actions.MoveForward = true end
	if movementVector.x < 0 then actions.MoveBackward = true end
	if movementVector.y < 0 then actions.MoveRight = true end
	if movementVector.y > 0 then actions.MoveLeft = true end

	local recovering, ovFwd, ovSide = false, nil, nil
	local vol = mem.Volatile
	local holdingForBreakableDoor = facingDoor
		and (not (vol and vol.OpenDoorAvoidDir))
		and IsValid(vol and vol.DoorEntity)
		and (isNailedDoorEntity(vol.DoorEntity) or D3bot.Basics.GetDoorBreakableInfo(vol.DoorEntity))
	local activelyBreakingCade = actions.Attack == true
		and IsValid(mem.BarricadeAttackEntity)
		and (mem.BarricadeLockUntil or 0) > now
	if not onLadder and not activelyBreakingCade and not holdingForBreakableDoor then
		recovering, ovFwd, ovSide = D3bot.Basics.ApplyObstacleAvoidance(bot, mem, actions, facesHindrance, nodeOrNil, nextNodeOrNil)
	end
	local forwardSpeed = recovering and ovFwd or movementVector.x
	local sideSpeed = recovering and ovSide or (-movementVector.y)

	return true, actions, forwardSpeed, sideSpeed, nil, mem.Angs, minorStuck, majorStuck, facesHindrance
end

local function isMovementBlocked(bot, mem)
	if not mem.BlockMovementUntil then return false end
	if mem.BlockMovementUntil >= CurTime() and mem.BlockedOnNode and nodeContainsPos(mem.BlockedOnNode, bot:GetPos(), nil) then
		return true
	end
	mem.BlockMovementUntil = nil
	mem.BlockedOnNode = nil
	return false
end

---Basic walking handler.
function D3bot.Basics.Walk(bot, pos, aimAngle, slowdown, proximity)
	local mem = bot.D3bot_Mem
	if not mem then return false, nil, nil, nil, nil, angle_zero, false, false, false end

	if isMovementBlocked(bot, mem) then
		return false, nil, nil, nil, nil, mem.Angs, false, false, false
	end

	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil
	local nodeParams = getNodeParams(nodeOrNil)
	local nextParams = getNodeParams(nextNodeOrNil)
	local shouldClimb = (nodeParams and nodeParams.Climbing == "Needed") or (nextParams and nextParams.Climbing == "Needed")

	local origin = bot:GetPos()
	local actions = resetBotActions(mem)

	local attackingBarricade = false
	local now = CurTime()
	local wep = bot:GetActiveWeapon()
	local meleeReach = (IsValid(wep) and wep.MeleeReach) or 60
	local cadeLockRange = meleeReach + 60
	local cadeLockRangeSqr = cadeLockRange * cadeLockRange
	local cadeHitRange = math.max(meleeReach + 6, 48)
	local cadeHitRangeSqr = cadeHitRange * cadeHitRange

	if shouldClimb then
		local weapon = wep
		if IsValid(weapon) and weapon.GetClimbing and weapon:GetClimbing() and weapon.GetClimbSurface then
			local tr = weapon:GetClimbSurface()
			if tr and tr.Hit then
				bot:D3bot_AngsRotateTo((-tr.HitNormal):Angle(), 1)
			end
		else
			bot:D3bot_AngsRotateTo(Vector(pos.x - origin.x, pos.y - origin.y, 0):Angle(), 0.5)
		end
	elseif MOVETYPE_LADDER ~= nil and bot:GetMoveType() == MOVETYPE_LADDER then
		local dz = pos.z - origin.z
		local horiz = Vector(pos.x - origin.x, pos.y - origin.y, 0)
		local yaw = horiz:Length2DSqr() > 4 and horiz:Angle().yaw or (mem.Angs and mem.Angs.yaw or 0)
		local rawPitch = (pos - origin):Angle().pitch
		if rawPitch > 180 then rawPitch = rawPitch - 360 end
		local pitch = rawPitch
		if dz > 12 then
			pitch = math.min(rawPitch, -45)
		elseif dz < -12 then
			pitch = math.max(rawPitch, 45)
		end
		bot:D3bot_AngsRotateTo(Angle(pitch, yaw, 0), 0.5)
	else
		local lockAlive = (not mem.BarricadeLockUntil) or (mem.BarricadeLockUntil >= now)
		if lockAlive and IsValid(mem.BarricadeAttackEntity) and mem.BarricadeAttackPos
			and isBreakableObstacle(mem.BarricadeAttackEntity) then
			local shootPos = bot:GetShootPos()
			local hitPt = (mem.BarricadeAttackEntity.NearestPoint and mem.BarricadeAttackEntity:NearestPoint(shootPos))
				or mem.BarricadeAttackPos
			if hitPt:DistToSqr(shootPos) <= cadeLockRangeSqr then
				local targetAim = aimAngle or (hitPt - shootPos):Angle()
				bot:D3bot_AngsRotateTo(targetAim, 0.5)
				-- Only swing when actually within real melee reach (no 80-120u air swings!)
				attackingBarricade = hitPt:DistToSqr(shootPos) <= cadeHitRangeSqr
			else
				local targetAim = aimAngle or (pos - origin):Angle()
				bot:D3bot_AngsRotateTo(targetAim, D3bot.BotAngLerpFactor)
				mem.BarricadeAttackPos, mem.BarricadeAttackEntity, mem.BarricadeLockUntil = nil, nil, nil
			end
		else
			local targetAim = aimAngle or (pos - origin):Angle()
			bot:D3bot_AngsRotateTo(targetAim, D3bot.BotAngLerpFactor)
			mem.BarricadeAttackPos, mem.BarricadeAttackEntity, mem.BarricadeLockUntil = nil, nil, nil
		end
	end

	return moveInternal(bot, pos, origin, actions, fillMoveOpts(
		mem, slowdown, proximity or 10, 0, shouldClimb, false, attackingBarricade, false
	))
end

---Basic walk and attack handler (delegates locomotion to shared moveInternal).
function D3bot.Basics.WalkAttackAuto(bot)
	local mem = bot.D3bot_Mem
	if not mem then return false, nil, nil, nil, nil, angle_zero, false, false, false end

	if isMovementBlocked(bot, mem) then
		return false, nil, nil, nil, nil, mem.Angs, false, false, false
	end

	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil
	local nodeParams = getNodeParams(nodeOrNil)
	local nextParams = getNodeParams(nextNodeOrNil)
	local linkParams = getLinkParams(nextNodeOrNil, nodeOrNil) or getLinkParams(nodeOrNil, nextNodeOrNil)
	local shouldClimb = (nodeParams and nodeParams.Climbing == "Needed") or (nextParams and nextParams.Climbing == "Needed")
	local onLadder = (MOVETYPE_LADDER ~= nil) and (bot:GetMoveType() == MOVETYPE_LADDER)
	local isLadderLink = (linkParams and linkParams.Path == "Ladder") == true

	local nowWalk = CurTime and CurTime() or 0
	local forceNav = mem.ForceFollowNavUntil and mem.ForceFollowNavUntil > nowWalk
	local canWalkDirect = false
	if not forceNav then
		if bot.D3bot_CanWalkDirectlyToCached then
			canWalkDirect = bot:D3bot_CanWalkDirectlyToCached() == true
		else
			canWalkDirect = bot:D3bot_CanSeeTargetCached() == true
		end
	end

	if (shouldClimb or onLadder or isLadderLink) and nextNodeOrNil then
		return D3bot.Basics.Walk(bot, getNodePos(nextNodeOrNil), nil)
	elseif not canWalkDirect and nextNodeOrNil then
		return D3bot.Basics.Walk(bot, getNodePos(nextNodeOrNil), nil)
	elseif not canWalkDirect and not nextNodeOrNil and IsValid(mem.TgtOrNil) and not mem.DontAttackTgt and not bot:D3bot_CanSeeTargetCached() then
		-- 路径走完但目标仍被墙体遮挡：立刻请求重算路径，绝不盲目直线撞墙空挥
		mem.ForceRecomputePath = true
		mem.NextPathRecompute = 0
		if mem.NodeOrNil then
			local fallbackPos = getNodePos(mem.NodeOrNil)
			if fallbackPos and bot:GetPos():DistToSqr(fallbackPos) > 40 * 40 then
				return D3bot.Basics.Walk(bot, fallbackPos, nil)
			end
		end
	elseif IsValid(mem.TgtOrNil) and mem.DontAttackTgt then
		return D3bot.Basics.Walk(bot, mem.TgtOrNil:GetPos(), nil, true, mem.TgtProximity)
	elseif mem.PosTgtOrNil then
		return D3bot.Basics.Walk(bot, mem.PosTgtOrNil, nil, true, mem.PosTgtProximity)
	end

	local weapon = bot:GetActiveWeapon()
	local meleeReach = (IsValid(weapon) and weapon.MeleeReach) or 60
	-- True melee swing reach (surface-based via NearestPoint when available; no 50-108u air swings)
	local swingRange = math.max(meleeReach - 4, 38)
	local swingRangeSqr = swingRange * swingRange
	local cadeLockRange = meleeReach + 60
	local cadeLockRangeSqr = cadeLockRange * cadeLockRange
	local cadeHitRange = math.max(meleeReach + 6, 48)
	local cadeHitRangeSqr = cadeHitRange * cadeHitRange

	local actions = resetBotActions(mem)
	local facesTgt = false
	local origin = bot:GetShootPos()
	-- Deterministic smooth velocity lead (replaces per-tick 66Hz math.Rand head twitching!)
	local rawAttackPos = bot:D3bot_GetAttackPosOrNil(nil)
	local maxLead = D3bot.BotAimPosVelocityOffshoot or 0.35
	local leadTime = 0
	if rawAttackPos then
		local distToTgt = origin:Distance(rawAttackPos)
		local refSpeed = math.max((bot:GetMaxSpeed() or 220) * 2.5, 450)
		leadTime = math.Clamp(distToTgt / refSpeed, 0.04, maxLead)
	end
	local attackPos = bot:D3bot_GetAttackPosOrNilFuture(nil, leadTime)
	local movePos = attackPos or bot:GetPos()

	-- 若已被门/路障锁定阻挡且处于可攻击距离内，优先转向破坏挡在目标前面的阻挡物
	local attackingDoorOrBlock = false
	if mem.BarricadeAttackEntity and mem.BarricadeAttackPos then
		local lockAlive = (not mem.BarricadeLockUntil) or (mem.BarricadeLockUntil >= CurTime())
		if lockAlive and IsValid(mem.BarricadeAttackEntity) and isBreakableObstacle(mem.BarricadeAttackEntity) then
			local cadeHitPt = (mem.BarricadeAttackEntity.NearestPoint and mem.BarricadeAttackEntity:NearestPoint(origin))
				or mem.BarricadeAttackPos
			local cadeDistSqr = cadeHitPt:DistToSqr(origin)
			if cadeDistSqr <= cadeLockRangeSqr then
				local blockingDoor = isDoorEntity(mem.BarricadeAttackEntity)
				local tgtIsPlayer = IsValid(mem.TgtOrNil) and mem.TgtOrNil:IsPlayer()
				local tgtDistSqr = attackPos and attackPos:DistToSqr(origin) or math.huge
				if blockingDoor or not tgtIsPlayer or tgtDistSqr >= swingRangeSqr or cadeDistSqr < tgtDistSqr then
					attackPos = cadeHitPt
					movePos = cadeHitPt
					facesTgt = cadeDistSqr <= cadeHitRangeSqr
					attackingDoorOrBlock = true
				end
			else
				mem.BarricadeAttackPos, mem.BarricadeAttackEntity, mem.BarricadeLockUntil = nil, nil, nil
			end
		else
			mem.BarricadeAttackPos, mem.BarricadeAttackEntity, mem.BarricadeLockUntil = nil, nil, nil
		end
	end

	if not attackingDoorOrBlock and attackPos then
		local surfaceDistSqr
		if IsValid(mem.TgtOrNil) and mem.TgtOrNil.NearestPoint then
			surfaceDistSqr = mem.TgtOrNil:NearestPoint(origin):DistToSqr(origin)
		else
			surfaceDistSqr = attackPos:DistToSqr(origin)
		end
		if surfaceDistSqr <= swingRangeSqr then
			facesTgt = true
			if attackPos.z < bot:GetPos().z + bot:GetViewOffsetDucked().z then
				actions.Duck = true
			end
		end
	end

	if attackPos then
		bot:D3bot_AngsRotateTo((attackPos - origin):Angle(), D3bot.BotAttackAngLerpFactor)
	end

	return moveInternal(bot, movePos, origin, actions, fillMoveOpts(
		mem, true, 10, 0.01, false, true, false, facesTgt
	))
end

---Pouncing handler unified on D3bot.NavGraph.
function D3bot.Basics.PounceAuto(bot, crab)
	local mem = bot.D3bot_Mem
	if not mem then return false, nil, nil, nil, nil, angle_zero, false, false, false end

	if not bot:IsOnGround() or bot:GetMoveType() == MOVETYPE_LADDER then
		return false, nil, nil, nil, nil, angle_zero, false, false, false
	end

	local weapon = bot:GetActiveWeapon()
	if not IsValid(weapon) or (not weapon.PounceVelocity and not crab) then
		return false, nil, nil, nil, nil, angle_zero, false, false, false
	end

	local nodeOrNil = mem.NodeOrNil
	local nextNodeOrNil = mem.NextNodeOrNil
	local now = CurTime()

	local nextForcePounce = false
	if nextNodeOrNil then
		local lp = getLinkParams(nextNodeOrNil, nodeOrNil) or getLinkParams(nodeOrNil, nextNodeOrNil)
		nextForcePounce = lp ~= nil and ((crab and lp.CrabPouncing == "Needed") or (not crab and lp.Pouncing == "Needed"))
	end

	local pounceStartDelay = weapon.PounceStartDelay or weapon.PounceWindUp or 0
	local trajectory
	if not nextForcePounce and not mem.pouncing and mem.NextPounceEvaluation and mem.NextPounceEvaluation > now then
		trajectory = mem.PounceCacheTrajectory or nil
		if not trajectory and not mem.pounceWindupUntil then
			return false, nil, nil, nil, nil, angle_zero, false, false, false
		end
	else
		local tempPos = bot:GetPos()
		local tempDist = 0
		local pounceTargetPositions = {}

		if nextNodeOrNil then
			local nextPos = getNodePos(nextNodeOrNil)
			if nextPos then
				tempDist = tempDist + tempPos:Distance(nextPos)
				tempPos = nextPos
				pounceTargetPositions[#pounceTargetPositions + 1] = {
					Pos = nextPos + Vector(0, 0, 1),
					Dist = tempDist,
					TimeFactor = 1.1,
					ForcePounce = nextForcePounce,
				}
			end
		end

		if mem.RemainingNodes then
			for i = 1, math.min(2, #mem.RemainingNodes) do
				local nPos = getNodePos(mem.RemainingNodes[i])
				if nPos then
					tempDist = tempDist + tempPos:Distance(nPos)
					tempPos = nPos
					pounceTargetPositions[#pounceTargetPositions + 1] = {
						Pos = nPos + Vector(0, 0, 1),
						Dist = tempDist,
						TimeFactor = 1.1,
					}
				end
			end
		end

		local botPos = bot:GetPos()
		local tempAttackPosOrNil = bot:D3bot_GetAttackPosOrNilFuturePlatforms(0, mem.pounceFlightTime or 0)
		if tempAttackPosOrNil then
			tempDist = tempDist + botPos:Distance(tempAttackPosOrNil)
			pounceTargetPositions[#pounceTargetPositions + 1] = {
				Pos = tempAttackPosOrNil + Vector(0, 0, 1),
				Dist = tempDist,
				TimeFactor = 0.8,
				HeightDiff = 100,
			}
		elseif mem.PosTgtOrNil then
			tempDist = tempDist + botPos:Distance(mem.PosTgtOrNil)
			pounceTargetPositions[#pounceTargetPositions + 1] = {
				Pos = mem.PosTgtOrNil + Vector(0, 0, 1),
				Dist = tempDist,
				TimeFactor = 0.8,
				HeightDiff = 100,
			}
		end

		local maxSpeed = math.max(1, bot:GetMaxSpeed() or 220)
		local maxLegDmg = (GAMEMODE and GAMEMODE.MaxLegDamage) or 20
		local basePounceVel = weapon.PounceVelocity
		if not basePounceVel then
			if weapon.PounceWindUp ~= nil or weapon.SpitWindUp ~= nil then
				basePounceVel = 470
			elseif crab then
				basePounceVel = 450
			else
				basePounceVel = 400
			end
		end
		local legFactor = (not crab and maxLegDmg > 0) and (1 - 0.5 * ((bot.GetLegDamage and bot:GetLegDamage() or 0) / maxLegDmg)) or 1
		local initVel = legFactor * basePounceVel

		mem.NextPounceEvaluation = now + 0.1 + math.random() * 0.05
		for i = #pounceTargetPositions, 1, -1 do
			local pt = pounceTargetPositions[i]
			local bypassesTimeCheck = pt.ForcePounce or (pt.HeightDiff and (pt.Pos.z - botPos.z) > pt.HeightDiff)
			local mayPass = bypassesTimeCheck
			local timeToTarget
			if not mayPass then
				local distRad = math.sqrt((pt.Pos.x - botPos.x) ^ 2 + (pt.Pos.y - botPos.y) ^ 2)
				timeToTarget = pt.Dist / maxSpeed
				mayPass = timeToTarget > (distRad / initVel + pounceStartDelay) * pt.TimeFactor
			end
			if mayPass then
				local trajectories = bot:D3bot_CanPounceToPos(pt.Pos)
				if trajectories and (bypassesTimeCheck or timeToTarget > (trajectories[1].t1 + pounceStartDelay) * pt.TimeFactor) then
					trajectory = trajectories[1]
					break
				end
			end
		end
		mem.PounceCacheTrajectory = trajectory or false
	end

	local canFirePounce = (trajectory ~= nil)
		and now >= weapon:GetNextPrimaryFire()
		and now >= weapon:GetNextSecondaryFire()
		and now >= (weapon.NextAllowPounce or weapon:GetNextPrimaryFire())

	if canFirePounce or mem.pouncing or mem.pounceWindupUntil then
		local actions = resetBotActions(mem)
		local desiredAng = nil
		if trajectory and not mem.pounceLockedAng then
			desiredAng = Angle(-math.deg(trajectory.pitch), math.deg(trajectory.yaw), 0)
			-- Turn briskly toward launch angle so bots don't waste time or launch sideways
			local pounceLerp = math.max(D3bot.BotAngLerpFactor or 0.125, 0.35)
			bot:D3bot_AngsRotateTo(desiredAng, pounceLerp)
			mem.pounceFlightTime = trajectory.t1
		elseif mem.pounceLockedAng then
			mem.Angs = mem.pounceLockedAng
			mem.pounceFlightTime = math.Clamp((trajectory and trajectory.t1) or mem.pounceFlightTime or 0, 0, 1)
		end

		if not mem.pouncing then
			if not mem.pounceWindupUntil then
				mem.pounceWindupUntil = now + 0.85
			end
			local aligned = false
			if desiredAng and mem.Angs then
				local yawDiff = math.abs(math.AngleDifference(mem.Angs.y or 0, desiredAng.y or 0))
				local pitchDiff = math.abs(math.AngleDifference(mem.Angs.p or 0, desiredAng.p or 0))
				aligned = (yawDiff < 8 and pitchDiff < 8)
			end
			if aligned or now >= mem.pounceWindupUntil then
				local launchAng = desiredAng or Angle(mem.Angs.p, mem.Angs.y, 0)
				mem.pounceLockedAng = Angle(launchAng.p, launchAng.y, 0)
				mem.Angs = mem.pounceLockedAng
				actions.Attack2 = not crab
				actions.Attack = crab and true or false
				-- Account for weapon windup (e.g. Poison/Barbed Headcrab 0.9s PounceWindUp) so timer doesn't expire pre-launch
				mem.pouncingTimer = now + pounceStartDelay + 0.9 + math.random() * 0.2
				mem.pouncingStartTime = now + pounceStartDelay
				mem.pouncing = true
				mem.pounceWindupUntil = nil
			end
		elseif mem.pouncingTimer and mem.pouncingTimer < now and (now - mem.pouncingTimer > 5 or bot:WaterLevel() >= 2 or bot:IsOnGround()) then
			mem.pouncing = false
			mem.pounceFlightTime = nil
			mem.pounceLockedAng = nil
			mem.pounceWindupUntil = nil
			bot:D3bot_UpdatePathProgress()
		end

		return true, actions, 0, nil, nil, mem.Angs, false, false, false
	end

	return false, nil, nil, nil, nil, angle_zero, false, false, false
end

---Compute a modest deterministic velocity-lead aim position (practical human feel, no twitching).
---@param origin Vector
---@param targetPos Vector
---@param targetVel Vector|nil
---@param maxLeadSec number|nil
---@return Vector
function D3bot.Basics.ComputeLeadPosition(origin, targetPos, targetVel, maxLeadSec)
	if not origin or not targetPos or not targetVel then
		return targetPos
	end
	local vx = targetVel.x or 0
	local vy = targetVel.y or 0
	local vz = (targetVel.z or 0) * 0.25
	if (vx * vx + vy * vy) < 900 then
		return targetPos
	end
	local dist = origin:Distance(targetPos)
	local cap = maxLeadSec or 0.14
	-- Hitscan/fast ZS bullets need only a slight smoothing lead matching human reaction tracking.
	local leadTime = math.Clamp(dist / 3600, 0.02, cap)
	return Vector(targetPos.x + vx * leadTime, targetPos.y + vy * leadTime, targetPos.z + vz * leadTime)
end

---Compute an effective, archetype-aware aim point on `target` (zero per-frame Vector allocation).
--- - Non-players (e.g. prop_creepernest): WorldSpaceCenter()
--- - Low-profile zombies (headcrabs, torsos, crawlers; height < 48u): WorldSpaceCenter()
--- - Upright zombies: bone-guided head/upper-chest aim (precision rifles/snipers favor head bone,
---   other guns favor upper-chest/low-head) so bots land reliable hits & headshots without aimbot lock.
---@param bot Player
---@param target Entity
---@param weapon Entity|nil
---@param mem table|nil
---@return Vector
function D3bot.Basics.ComputeAimTargetPos(bot, target, weapon, mem)
	if not IsValid(target) then
		AIM_BONE_VEC.x, AIM_BONE_VEC.y, AIM_BONE_VEC.z = 0, 0, 0
		return AIM_BONE_VEC
	end
	if not (target.IsPlayer and target:IsPlayer()) then
		return target.WorldSpaceCenter and target:WorldSpaceCenter() or target:GetPos()
	end

	local tPos = target:GetPos()
	local tEye = target.EyePos and target:EyePos()
	if not tEye then
		AIM_EYE_FALLBACK_VEC.x = tPos.x
		AIM_EYE_FALLBACK_VEC.y = tPos.y
		AIM_EYE_FALLBACK_VEC.z = tPos.z + 56
		tEye = AIM_EYE_FALLBACK_VEC
	end
	local height = tEye.z - tPos.z
	if target.OBBMins and target.OBBMaxs then
		local mins, maxs = target:OBBMins(), target:OBBMaxs()
		if mins and maxs then
			local obbH = (maxs.z or 0) - (mins.z or 0)
			if obbH > 0 and obbH < height then
				height = obbH
			end
		end
	end

	-- Headcrabs, torsos, crawlers: aim center mass so bullets never sail over them
	if height < 48 then
		return target.WorldSpaceCenter and target:WorldSpaceCenter() or LerpVector(0.55, tPos, tEye)
	end

	local preferHead = false
	if IsValid(weapon) then
		if weapon.Scoped == true then
			preferHead = true
		elseif weapon.ConeMax and weapon.ConeMax <= 4.0 then
			preferHead = true
		end
	end

	if target.LookupBone and target.GetBonePosition then
		local boneName = preferHead and "ValveBiped.Bip01_Head1" or "ValveBiped.Bip01_Spine2"
		local boneId = target:LookupBone(boneName)
		if boneId and boneId >= 0 then
			local bPos = target:GetBonePosition(boneId)
			if bPos and (bPos.x ~= 0 or bPos.y ~= 0 or bPos.z ~= 0) then
				-- Slight downward bias on head bone to hit neck/chin/head hitbox reliably
				AIM_BONE_VEC.x = bPos.x
				AIM_BONE_VEC.y = bPos.y
				AIM_BONE_VEC.z = preferHead and (bPos.z - 2) or (bPos.z + 4)
				return AIM_BONE_VEC
			end
		end
	end

	local origin = (IsValid(bot) and bot.GetShootPos) and bot:GetShootPos() or tPos
	local distApprox = origin:Distance(tPos)
	local aimFactor = mem and mem.AimHeightFactor or nil
	if not aimFactor then
		aimFactor = preferHead and 0.88 or ((distApprox > 650) and 0.74 or 0.82)
		if mem then mem.AimHeightFactor = aimFactor end
	end
	return LerpVector(aimFactor, tPos, tEye)
end

---Detect whether a close living teammate (< 180u) stands inside the bot's firing corridor
---(pure 2D/3D point-to-segment distance, zero extra util.TraceLine or Vector allocation).
---Returns `blocked`, and a perpendicular unit sidestep `(strafeX, strafeY)` away from the ally.
---@param bot Player
---@param origin Vector
---@param targetPos Vector
---@param humans table|nil
---@return boolean blocked
---@return number strafeX
---@return number strafeY
function D3bot.Basics.CheckFriendlyFireLine(bot, origin, targetPos, humans)
	if not IsValid(bot) or not origin or not targetPos or not humans or #humans <= 1 then
		return false, 0, 0
	end
	local dx = targetPos.x - origin.x
	local dy = targetPos.y - origin.y
	local dz = targetPos.z - origin.z
	local segLenSqr = dx * dx + dy * dy + dz * dz
	if segLenSqr < 40 * 40 then return false, 0, 0 end
	local segLen = mathSqrt(segLenSqr)
	local dirX, dirY, dirZ = dx / segLen, dy / segLen, dz / segLen
	local maxCheckDist = mathMin(180, segLen - 28)
	if maxCheckDist < 24 then return false, 0, 0 end

	local botTeam = bot.Team and bot:Team() or nil
	local hLen = mathSqrt(dirX * dirX + dirY * dirY)
	if hLen < 0.01 then return false, 0, 0 end
	local lx, ly = -dirY / hLen, dirX / hLen

	for i = 1, #humans do
		local ally = humans[i]
		if ally ~= bot and IsValid(ally) and (not ally.Alive or ally:Alive())
			and (not botTeam or not ally.Team or ally:Team() == botTeam) then
			local aCenter = ally.WorldSpaceCenter and ally:WorldSpaceCenter()
			if not aCenter then
				local ap = ally:GetPos()
				LOF_CENTER_VEC.x, LOF_CENTER_VEC.y, LOF_CENTER_VEC.z = ap.x, ap.y, ap.z + 36
				aCenter = LOF_CENTER_VEC
			end
			local ax = aCenter.x - origin.x
			local ay = aCenter.y - origin.y
			local az = aCenter.z - origin.z
			local proj = ax * dirX + ay * dirY + az * dirZ
			if proj > 16 and proj < maxCheckDist then
				local px = ax - dirX * proj
				local py = ay - dirY * proj
				local pz = az - dirZ * proj
				if (px * px + py * py) <= 24 * 24 and mathAbs(pz) <= 34 then
					-- Sidestep away from the blocking ally
					local sideDot = px * lx + py * ly
					if sideDot >= 0 then
						return true, -lx, -ly
					else
						return true, lx, ly
					end
				end
			end
		end
	end

	return false, 0, 0
end

---Project a world-space LOF avoidance vector onto local forward/side move axes.
---@param yawDeg number
---@param sx number
---@param sy number
---@param speed number
---@return number fwdPush
---@return number sidePush
local function computeLofStrafeProjection(yawDeg, sx, sy, speed)
	local yawRad = mathRad(yawDeg or 0)
	local fx, fy = mathCos(yawRad), mathSin(yawRad)
	local rx, ry = fy, -fx
	return (sx * fx + sy * fy) * speed, (sx * rx + sy * ry) * speed
end

---Basic aim and shoot handler for survivor bots (uses cached player filter).
---Enhanced with archetype/bone aim, velocity lead, friendly line-of-fire sidestep,
---and close-range tactical reload abort.
---@param bot Player
---@param target Entity
---@param maxDistance number|nil
---@param opts table|nil
---@return boolean ok
---@return table actions
---@return number|nil forwardSpeed
---@return number|nil sideSpeed
---@return number|nil upSpeed
---@return Angle aimAngle
---@return boolean minorStuck
---@return boolean majorStuck
---@return boolean facesHindrance
---@return boolean|nil canShootTarget
function D3bot.Basics.AimAndShoot(bot, target, maxDistance, opts)
	local mem = bot.D3bot_Mem
	if not mem then return false, {}, nil, nil, nil, angle_zero, false, false, false end

	if mem.BlockMovementUntil then
		if mem.BlockMovementUntil >= CurTime() then
			return false, {}, nil, nil, nil, mem.Angs, false, false, false
		else
			mem.BlockMovementUntil = nil
		end
	end

	if not IsValid(target) then return false, {}, nil, nil, nil, angle_zero, false, false, false end

	local weapon = bot:GetActiveWeapon()
	if not IsValid(weapon) then return false, {}, nil, nil, nil, angle_zero, false, false, false end

	local now = CurTime()
	local actions = {}
	local isMelee = (weapon.IsMelee == true) or (weapon:GetMaxClip1() <= 0)
	local origin = bot:GetShootPos()
	local rawTargetPos = D3bot.Basics.ComputeAimTargetPos(bot, target, weapon, mem)

	local targetVel = (not isMelee and target.GetVelocity) and target:GetVelocity() or nil
	local targetPos = targetVel and D3bot.Basics.ComputeLeadPosition(origin, rawTargetPos, targetVel, 0.14) or rawTargetPos

	local distSqr = origin:DistToSqr(rawTargetPos)
	local effMaxDist = isMelee and ((weapon.MeleeReach or 70) + 15) or maxDistance
	if effMaxDist and distSqr > effMaxDist * effMaxDist then
		return false, {}, nil, nil, nil, angle_zero, false, false, false
	end

	local reloading = false
	local tacticalReload = false
	if not isMelee then
		local clip = weapon:Clip1() or 0
		local maxClip = weapon:GetMaxClip1() or 0
		local ammoType = weapon.GetPrimaryAmmoType and weapon:GetPrimaryAmmoType() or -1
		local reserve = (ammoType and ammoType >= 0 and bot.GetAmmoCount) and (bot:GetAmmoCount(ammoType) or 0) or 0
		if clip <= 0 and reserve > 0 then
			reloading = true
		elseif weapon.GetNextReload and (weapon:GetNextReload() or 0) > now - 0.5 and clip <= 0 then
			reloading = true
		elseif opts and opts.allowTacticalReload and distSqr > 260 * 260 and maxClip > 0 and reserve > 0 and (clip / maxClip) < 0.50 then
			tacticalReload = true
		end
		actions.Reload = (reloading or tacticalReload) and ((mem._NextReloadPulse or 0) <= now)
		if actions.Reload then
			mem._NextReloadPulse = now + 0.35
		end
	end

	-- Throttled line-of-sight check (cached ~6Hz to save traces)
	local canShootTarget
	if mem._ShootLOSCacheTarget == target and (mem._ShootLOSCacheUntil or 0) > now then
		canShootTarget = mem._ShootLOSCacheResult
	else
		local filter = D3bot.WorldCache and D3bot.WorldCache.GetPlayers() or player.GetAll()
		local tr = util.TraceLine({
			start = origin,
			endpos = rawTargetPos,
			filter = filter,
			mask = MASK_SHOT_HULL,
		})
		canShootTarget = (not tr.Hit) or (tr.Entity == target)
		mem._ShootLOSCacheTarget = target
		mem._ShootLOSCacheUntil = now + 0.15
		mem._ShootLOSCacheResult = canShootTarget
	end

	if not canShootTarget then
		mem.AimHeightFactor = math.Rand(0.55, 0.90)
	end

	local friendlyBlocked, lofStrafeX, lofStrafeY = false, 0, 0
	if canShootTarget and not isMelee then
		local humans = D3bot.WorldCache and D3bot.WorldCache.GetHumans and D3bot.WorldCache.GetHumans() or nil
		if humans and #humans > 1 then
			friendlyBlocked, lofStrafeX, lofStrafeY = D3bot.Basics.CheckFriendlyFireLine(bot, origin, rawTargetPos, humans)
		end
	end
	if mem.Volatile then
		mem.Volatile.LOFBlocked = friendlyBlocked
		mem.Volatile.LOFStrafeX = lofStrafeX
		mem.Volatile.LOFStrafeY = lofStrafeY
	end

	if canShootTarget then
		bot:D3bot_AngsRotateTo((targetPos - origin):Angle(), D3bot.BotAimAngLerpFactor)
	end

	local isAuto = weapon.Primary and weapon.Primary.Automatic
	local triggerPull = isAuto or (not mem.WasPressingAttack)
	local cosGate = (distSqr <= 220 * 220) and 0.78 or 0.86
	actions.Attack = (not reloading) and (not tacticalReload) and (not friendlyBlocked)
		and canShootTarget and bot:D3bot_IsLookingAt(targetPos, cosGate) and triggerPull
	mem.WasPressingAttack = actions.Attack

	return true, actions, 0, nil, nil, mem.Angs, false, false, false, canShootTarget
end

---Combined move + shoot handler so Survivor bots can retreat/kite while firing!
---When target is occluded (no LOS), lets Walk orient forward along `walkPos` instead of
---locking the bot onto a stale wall-facing angle (while keeping tactical reload active).
---When a close teammate blocks line of fire, adds gentle lateral sidestep to clear the lane.
---@param bot Player
---@param walkPos Vector|nil
---@param target Entity
---@param maxDistance number|nil
---@param opts table|nil
---@return boolean ok
---@return table actions
---@return number|nil forwardSpeed
---@return number|nil sideSpeed
---@return number|nil upSpeed
---@return Angle aimAngle
---@return boolean minorStuck
---@return boolean majorStuck
---@return boolean facesHindrance
function D3bot.Basics.WalkAimShoot(bot, walkPos, target, maxDistance, opts)
	local shootOk, shootActions, _, _, _, shootAng, _, _, _, hasLOS = D3bot.Basics.AimAndShoot(bot, target, maxDistance, opts)
	local mem = bot.D3bot_Mem
	local vol = mem and mem.Volatile
	if not walkPos then
		local sidePush = 0
		if vol and vol.LOFBlocked and shootAng then
			_, sidePush = computeLofStrafeProjection(shootAng.y, vol.LOFStrafeX or 0, vol.LOFStrafeY or 0, 145)
		end
		return shootOk, shootActions, 0, sidePush, nil, shootAng, false, false, false
	end

	local overrideAim = (shootOk and hasLOS) and shootAng or nil
	local walkOk, walkActions, fwd, side, up, walkAng, minorStuck, majorStuck, facesHindrance =
		D3bot.Basics.Walk(bot, walkPos, overrideAim, false, 16)

	if not walkOk then
		return shootOk, shootActions, 0, 0, nil, shootAng, false, false, false
	end

	if vol and vol.LOFBlocked and overrideAim then
		local df, ds = computeLofStrafeProjection(overrideAim.y, vol.LOFStrafeX or 0, vol.LOFStrafeY or 0, 130)
		fwd = (fwd or 0) + df
		side = (side or 0) + ds
	end

	walkActions.Attack = shootOk and shootActions.Attack or false
	walkActions.Reload = shootOk and shootActions.Reload or false
	return true, walkActions, fwd, side, up, (overrideAim or walkAng), minorStuck, majorStuck, facesHindrance
end

---Idle look-around handler for survivor bots.
function D3bot.Basics.LookAround(bot)
	local mem = bot.D3bot_Mem
	if not mem then return false, {}, nil, nil, nil, angle_zero, false, false, false end

	if math.random(200) == 1 then
		local players = D3bot.WorldCache and D3bot.WorldCache.GetPlayers() or player.GetAll()
		if #players > 0 then
			mem.LookTarget = players[math.random(#players)]
		end
	end

	if not IsValid(mem.LookTarget) or mem.LookTarget == bot then
		return false, {}, nil, nil, nil, angle_zero, false, false, false
	end

	local origin = bot:EyePos()
	bot:D3bot_AngsRotateTo((mem.LookTarget:EyePos() - origin):Angle(), D3bot.BotAngLerpFactor * 0.3)

	return true, {}, 0, nil, nil, mem.Angs, false, false, false
end
