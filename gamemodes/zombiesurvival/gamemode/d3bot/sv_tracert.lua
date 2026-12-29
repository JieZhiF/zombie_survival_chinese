--[[
    DEbot 机器人追踪服务端与假死漫游保护（TRACERT）

    游戏内位置：管理员执行 `d3bot_tracert` / `!bot tracert` 追踪人类或僵尸机器人并查看生命周期日志
    文件位置：
        本文件    d3bot/sv_tracert.lua       引用计数假死保护、Bot 快照与事件 diff、net 同步与命令入口
        关联      d3bot/cl_tracert.lua       客户端镜头、3D 路径与遥测 HUD
                  d3bot/languages/d3bot_chinesesim.lua  tracert 双语文案
                  其余见 docs/ai/index.md
    常改：
        假死保护开关    D3bot.SetFakeDead     假死保护区，L79
        构建遥测快照    TR.BuildBotSnapshot   快照与事件区，L481
        命令入口分发    TR.HandleCommand      指令与控制区，L1257
    区域：
        1 引用计数假死保护  2 目标筛选与拾取  3 快照构建与事件 diff
        4 网络状态与列表    5 会话与自杀控制  6 控制台命令入口
]]

D3bot = D3bot or {}
D3bot.Tracert = D3bot.Tracert or {}
local TR = D3bot.Tracert

local mathFloor = math.floor
local mathClamp = math.Clamp or function(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
local mathSqrt = math.sqrt
local stringFormat = string.format
local stringLower = string.lower
local stringFind = string.find

TR._Sessions = TR._Sessions or {}
TR._TracedBots = TR._TracedBots or {}
TR._SelfKillConfirmUntil = TR._SelfKillConfirmUntil or {}
TR.STREAM_INTERVAL = 0.2
TR.MAX_EVENTS = 12

--------------------------------------------------------------------------------
-- 1. Shared Ref-Counted Fake-Dead State (Safe Roam / Safe Tracert Viewer)
--------------------------------------------------------------------------------
local function getFakeDeadReasons(pl)
	if not pl._D3botFakeDeadReasons then
		pl._D3botFakeDeadReasons = {}
	end
	return pl._D3botFakeDeadReasons
end

local function hasAnyReason(reasons)
	if not reasons then return false end
	return next(reasons) ~= nil
end

local function applyFakeDeadMoveType(pl)
	local reasons = pl._D3botFakeDeadReasons
	if not reasons then return end
	if reasons.navui_roam then
		if pl.SetMoveType and MOVETYPE_NOCLIP ~= nil then
			pl:SetMoveType(MOVETYPE_NOCLIP)
		end
	elseif reasons.tracert then
		if pl.SetMoveType and MOVETYPE_NOCLIP ~= nil then
			pl:SetMoveType(MOVETYPE_NOCLIP)
		end
		if pl.SetVelocity then
			pl:SetVelocity(vector_origin or Vector(0, 0, 0))
		end
	end
end

---Toggle safe fake-dead state for an admin without ever calling `KillSilent()`.
---Preserves `pl:Alive() == true` so ZS `CalculateInfliction` never ends the round.
---@param pl GPlayer
---@param enable boolean
---@param reason string e.g. "navui_roam" or "tracert"
---@param opts table|nil { restorePos = boolean, stripWeapons = boolean }
---@return boolean active
function D3bot.SetFakeDead(pl, enable, reason, opts)
	if not pl or (IsValid and not IsValid(pl)) then return false end
	reason = tostring(reason or "default")
	opts = opts or {}

	local reasons = getFakeDeadReasons(pl)
	local wasActive = hasAnyReason(reasons)

	if enable then
		if pl.Alive and not pl:Alive() then
			return false
		end
		reasons[reason] = true

		if not wasActive then
			local saved = {
				pos = pl.GetPos and pl:GetPos() or nil,
				ang = pl.EyeAngles and pl:EyeAngles() or nil,
				moveType = pl.GetMoveType and pl:GetMoveType() or MOVETYPE_WALK,
				colGroup = pl.GetCollisionGroup and pl:GetCollisionGroup() or COLLISION_GROUP_PLAYER,
				hadNoTarget = pl.IsFlagSet and FL_NOTARGET and pl:IsFlagSet(FL_NOTARGET) or false,
			}
			pl._D3botFakeDeadSaved = saved

			if pl.SetNoDraw then pl:SetNoDraw(true) end
			if pl.DrawShadow then pl:DrawShadow(false) end
			if pl.DrawViewModel then pl:DrawViewModel(false) end
			if pl.SetNotSolid then pl:SetNotSolid(true) end
			if pl.SetCollisionGroup and COLLISION_GROUP_IN_VEHICLE ~= nil then
				pl:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
			end
			if pl.GodEnable then pl:GodEnable() end
			if pl.AddFlags and FL_NOTARGET ~= nil then pl:AddFlags(FL_NOTARGET) end

			pl.D3bot_FakeDead = true
			if pl.SetNWBool then pl:SetNWBool("D3bot_FakeDead", true) end
		end

		applyFakeDeadMoveType(pl)
		return true
	end

	-- Disable this reason
	reasons[reason] = nil
	if hasAnyReason(reasons) then
		-- Another system (e.g. navui_roam or tracert) still needs fake-dead active
		applyFakeDeadMoveType(pl)
		return true
	end

	if not wasActive and not pl.D3bot_FakeDead then
		return false
	end

	local saved = pl._D3botFakeDeadSaved
	pl._D3botFakeDeadSaved = nil
	pl._D3botFakeDeadReasons = nil
	pl.D3bot_FakeDead = nil
	if pl.SetNWBool then pl:SetNWBool("D3bot_FakeDead", false) end

	if pl.SetNoDraw then pl:SetNoDraw(false) end
	if pl.DrawShadow then pl:DrawShadow(true) end
	if pl.DrawViewModel then pl:DrawViewModel(true) end
	if pl.SetNotSolid then pl:SetNotSolid(false) end
	if pl.SetCollisionGroup then
		pl:SetCollisionGroup((saved and saved.colGroup) or COLLISION_GROUP_PLAYER or 5)
	end
	if pl.SetMoveType then
		pl:SetMoveType((saved and saved.moveType) or MOVETYPE_WALK or 2)
	end
	if pl.GodDisable then pl:GodDisable() end

	local keepNoTarget = (D3bot.IsMapNavMeshEditor and D3bot.IsMapNavMeshEditor(pl)) or (saved and saved.hadNoTarget)
	if not keepNoTarget and pl.RemoveFlags and FL_NOTARGET ~= nil then
		pl:RemoveFlags(FL_NOTARGET)
	end

	if opts.restorePos and saved then
		if saved.pos and pl.SetPos then pl:SetPos(saved.pos) end
		if saved.ang and pl.SetEyeAngles then pl:SetEyeAngles(saved.ang) end
	end

	return false
end

function D3bot.IsFakeDead(pl)
	return pl ~= nil and pl.D3bot_FakeDead == true
end

--------------------------------------------------------------------------------
-- 2. Net Message Name Helpers
--------------------------------------------------------------------------------
local function getNetState()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_STATE)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_STATE)
		or "D3bot Tracert State"
end

local function getNetCmd()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_CMD)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_CMD)
		or "D3bot Tracert Cmd"
end

local function getNetList()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_LIST)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_LIST)
		or "D3bot Tracert List"
end

---@param key string
---@param fallback string
---@return string
local function flagText(key, fallback)
	local s = (translate and translate.Get and translate.Get(key)) or ""
	if s == "" or s == key then
		return fallback
	end
	return s
end

---@param n number|nil
---@return number
local function clampInt16(n)
	n = mathFloor((tonumber(n) or 0) + 0.5)
	if n > 32767 then return 32767 end
	if n < -32768 then return -32768 end
	return n
end

local function replyConsole(pl, msg)
	print(msg)
	if pl and (not IsValid or IsValid(pl)) and pl.PrintMessage then
		pl:PrintMessage(HUD_PRINTCONSOLE or 2, msg .. "\n")
	end
end

--------------------------------------------------------------------------------
-- 3. Pure, Unit-Testable Bot Picking, Telemetry Snapshot & Timeline Differ
--------------------------------------------------------------------------------
local function isHumanTeam(teamId)
	local teamHuman = TEAM_SURVIVOR or TEAM_HUMAN or 4
	return teamId == teamHuman or (TEAM_REDEEMER and teamId == TEAM_REDEEMER)
end

local function isZombieBot(ent)
	if not ent or (IsValid and not IsValid(ent)) then return false end
	if ent.IsPlayer and not ent:IsPlayer() then return false end
	local isBot = (ent.IsBot and ent:IsBot()) or (ent.D3bot_Mem ~= nil)
	if not isBot then return false end
	local teamUndead = TEAM_UNDEAD or 3
	return ent.Team and ent:Team() == teamUndead
end

local function isHumanBot(ent)
	if not ent or (IsValid and not IsValid(ent)) then return false end
	if ent.IsPlayer and not ent:IsPlayer() then return false end
	local isBot = (ent.IsBot and ent:IsBot()) or (ent.D3bot_Mem ~= nil)
	if not isBot then return false end
	return ent.Team and isHumanTeam(ent:Team())
end

local function isTraceableBot(ent)
	return isZombieBot(ent) or isHumanBot(ent)
end

local function getBotDisplayClass(bot)
	if isHumanBot(bot) then
		local mem = bot.D3bot_Mem
		local vol = mem and mem.Volatile
		local role = vol and vol.SurvRole
		if role and role ~= "" then
			return "人类·" .. tostring(role)
		end
		return "人类"
	end
	local clsTab = bot.GetZombieClassTable and bot:GetZombieClassTable() or nil
	return (clsTab and clsTab.Name) or "Undead"
end

local function getBotIntentInfo(bot)
	local mem = bot and bot.D3bot_Mem
	if isHumanBot(bot) then
		local intent = (mem and mem.SurvIntent) or "hold_defense"
		local score = (mem and tonumber(mem.SurvIntentScore)) or 0
		local htn = mem and mem.SurvHTNPlan or nil
		local htnText = htn and (tostring(htn.name or "") .. " -> " .. tostring(htn.step or "")) or "-"
		local pts = (bot.GetPoints and bot:GetPoints()) or 0
		return intent, score, htnText, stringFormat("点数:%d", mathFloor(pts))
	end
	local intent = (mem and mem.UtilityIntent) or "hunt_human"
	local intentScore = (mem and tonumber(mem.UtilityScore)) or 0
	local htnPlan = mem and mem.HTNPlan or nil
	local htnText = htnPlan and (tostring(htnPlan.name or "") .. " -> " .. tostring(htnPlan.step or "")) or "-"
	local banditText = "-"
	local bd = D3bot.BanditDirector
	if bd and bd.GetCurrentBucket and bd.GetActiveArmName then
		local flankM, breachM = 1.0, 1.0
		if bd.GetUtilityMultipliers then
			flankM, breachM = bd.GetUtilityMultipliers()
		end
		banditText = stringFormat("%s/%s (破%.2f 绕%.2f)",
			tostring(bd.GetCurrentBucket() or "?"),
			tostring(bd.GetActiveArmName() or "?"),
			breachM or 1.0, flankM or 1.0)
	end
	return intent, intentScore, htnText, banditText
end

---Collect all zombie bots sorted stably by EntIndex (kept for backward compatibility).
---@param sourceList table|nil Optional list for unit testing
---@return table
function TR.GetZombieBots(sourceList)
	local raw = sourceList
	if not raw then
		raw = (D3bot.GetBots and D3bot.GetBots()) or (player and player.GetBots and player.GetBots()) or {}
	end
	local list = {}
	for i = 1, #raw do
		local b = raw[i]
		if isZombieBot(b) then
			list[#list + 1] = b
		end
	end
	table.sort(list, function(a, b)
		local ia = (a.EntIndex and a:EntIndex()) or 0
		local ib = (b.EntIndex and b:EntIndex()) or 0
		return ia < ib
	end)
	return list
end

---Collect all traceable bots (both zombie AND human/survivor bots) sorted stably by team then EntIndex.
---@param sourceList table|nil Optional list for unit testing
---@return table
function TR.GetTraceableBots(sourceList)
	local raw = sourceList
	if not raw then
		raw = (D3bot.GetBots and D3bot.GetBots()) or (player and player.GetBots and player.GetBots()) or {}
	end
	local list = {}
	for i = 1, #raw do
		local b = raw[i]
		if isTraceableBot(b) then
			list[#list + 1] = b
		end
	end
	table.sort(list, function(a, b)
		local ha = isHumanBot(a) and 0 or 1
		local hb = isHumanBot(b) and 0 or 1
		if ha ~= hb then return ha < hb end
		local ia = (a.EntIndex and a:EntIndex()) or 0
		local ib = (b.EntIndex and b:EntIndex()) or 0
		return ia < ib
	end)
	return list
end

---Resolve a zombie bot from a user query, current selection, eye trace, or distance.
---@param bots table
---@param query string|nil ("nearest"|"auto"|"next"|"prev"|<entIdx>|<partialNick>)
---@param currentBot GPlayer|nil
---@param eyeEnt GEntity|nil
---@param viewerPos GVector|nil
---@return GPlayer|nil
function TR.PickBot(bots, query, currentBot, eyeEnt, viewerPos)
	bots = bots or {}
	if #bots == 0 then return nil end

	local q = query and stringLower(tostring(query)) or ""

	if q == "" and isTraceableBot(eyeEnt) then
		return eyeEnt
	end

	if q == "next" or q == "prev" then
		local curIdx = 0
		for i = 1, #bots do
			if bots[i] == currentBot then
				curIdx = i
				break
			end
		end
		if curIdx == 0 then
			return bots[1]
		end
		local step = (q == "next") and 1 or -1
		local nextIdx = ((curIdx - 1 + step) % #bots) + 1
		return bots[nextIdx]
	end

	if q == "nearest" or q == "auto" then
		local bestAlive, bestAliveD2 = nil, math.huge
		local bestAny, bestAnyD2 = bots[1], math.huge
		for i = 1, #bots do
			local b = bots[i]
			local d2 = (viewerPos and b.GetPos and b:GetPos()) and viewerPos:DistToSqr(b:GetPos()) or i
			local alive = not b.Alive or b:Alive()
			if alive and d2 < bestAliveD2 then
				bestAlive = b
				bestAliveD2 = d2
			end
			if d2 < bestAnyD2 then
				bestAny = b
				bestAnyD2 = d2
			end
		end
		return bestAlive or bestAny
	end

	if q ~= "" then
		local numId = tonumber(q)
		if numId then
			for i = 1, #bots do
				if bots[i].EntIndex and bots[i]:EntIndex() == numId then
					return bots[i]
				end
			end
		end
		for i = 1, #bots do
			local nick = (bots[i].Nick and bots[i]:Nick()) or ""
			if stringFind(stringLower(nick), q, 1, true) then
				return bots[i]
			end
		end
	end

	return nil
end

local function resolveNavEngineLabel(mem)
	if not mem then return "无路径", false, false end
	local src = mem.PathSource
	local reason = mem.PathFallbackReason
	local suffix = (reason and reason ~= "") and ("·" .. reason) or ""
	if src == "Recast" then
		return "Recast 3D", true, false
	elseif src == "Recast(partial)" then
		return "Recast 3D(半路径)", true, true
	elseif src == "FlowField" then
		return "D3botNav(流场" .. suffix .. ")", false, false
	elseif src == "D3botNav" then
		return (suffix ~= "") and ("D3botNav(" .. reason .. ")") or "D3botNav", false, false
	elseif src == "SourceNav" then
		return (suffix ~= "") and ("SourceNav(" .. reason .. ")") or "SourceNav", false, false
	end
	local nextNode = mem.NextNodeOrNil or mem.NodeOrNil
	if nextNode and nextNode.Type == "recast_node" then
		return "Recast 3D", true, false
	elseif nextNode then
		return D3bot.UsingSourceNav and "SourceNav" or "D3botNav", false, false
	end
	return "无路径", false, false
end

local function extractWaypoints(bot, mem, maxPts)
	local pts = {}
	if not bot or not bot.GetPos then return pts end
	local bPos = bot:GetPos()
	if bPos then
		pts[1] = bPos
	end
	if not mem then return pts end

	local limit = maxPts or 16
	local nav = D3bot.NavGraph
	local function nodePos(n)
		if not n then return nil end
		if nav and nav.GetNodePos then return nav.GetNodePos(n) end
		if n.GetCenter then return n:GetCenter() end
		return n.Pos
	end

	if mem.NextNodeOrNil then
		local p = nodePos(mem.NextNodeOrNil)
		if p then pts[#pts + 1] = p end
	end
	local rem = mem.RemainingNodes
	if rem then
		for i = 1, #rem do
			if #pts >= limit then break end
			local p = nodePos(rem[i])
			if p then pts[#pts + 1] = p end
		end
	end
	return pts
end

local function getEntityShortLabel(ent)
	if not ent or (IsValid and not IsValid(ent)) then return "" end
	if ent.IsPlayer and ent:IsPlayer() and ent.Nick then
		return ent:Nick()
	end
	local cls = ent.GetClass and ent:GetClass() or "entity"
	local idx = ent.EntIndex and ent:EntIndex() or 0
	return stringFormat("%s#%d", cls, idx)
end

---Build a complete, pure-Lua telemetry snapshot for a zombie bot.
---@param bot GPlayer
---@param now number|nil
---@return table snap
function TR.BuildBotSnapshot(bot, now)
	now = now or (CurTime and CurTime() or 0)
	local mem = bot.D3bot_Mem
	local vol = mem and mem.Volatile or nil
	local alive = (not bot.Alive) or bot:Alive()
	local pos = (bot.GetPos and bot:GetPos()) or Vector(0, 0, 0)
	local eyePos = (bot.EyePos and bot:EyePos()) or (pos + Vector(0, 0, 56))
	local eyeAng = (mem and mem.Angs) or (bot.EyeAngles and bot:EyeAngles()) or Angle(0, 0, 0)
	local vel = (bot.GetVelocity and bot:GetVelocity()) or Vector(0, 0, 0)
	local speed = mathFloor(mathSqrt(vel.x * vel.x + vel.y * vel.y) + 0.5)

	local className = getBotDisplayClass(bot)
	local hp = (bot.Health and bot:Health()) or 0
	local maxHp = (bot.GetMaxHealth and bot:GetMaxHealth()) or math.max(hp, 1)

	local navEngine, isRecast, isPartial = resolveNavEngineLabel(mem)
	local waypoints = extractWaypoints(bot, mem, 16)

	local intent, intentScore, htnText, banditText = getBotIntentInfo(bot)

	local targetName, targetDist, targetPos = "无目标", 0, nil
	if mem then
		local picked = nil
		local prefix = ""
		if isHumanBot(bot) then
			if vol and vol.RescueTarget and (not IsValid or IsValid(vol.RescueTarget)) then
				picked, prefix = vol.RescueTarget, "救:"
			elseif vol and vol.HealTarget and (not IsValid or IsValid(vol.HealTarget)) and not vol.SelfHeal then
				picked, prefix = vol.HealTarget, "奶:"
			elseif vol and vol.RepairTarget and (not IsValid or IsValid(vol.RepairTarget)) then
				picked, prefix = vol.RepairTarget, "修:"
			elseif vol and vol.SupplyTarget and (not IsValid or IsValid(vol.SupplyTarget)) then
				picked, prefix = vol.SupplyTarget, "补:"
			elseif mem.AttackTgtOrNil and (not IsValid or IsValid(mem.AttackTgtOrNil)) then
				picked, prefix = mem.AttackTgtOrNil, "敌:"
			elseif mem.TgtOrNil and (not IsValid or IsValid(mem.TgtOrNil)) then
				picked, prefix = mem.TgtOrNil, ""
			end
		elseif mem.TgtOrNil and (not IsValid or IsValid(mem.TgtOrNil)) then
			picked = mem.TgtOrNil
		end

		if picked then
			targetName = prefix .. getEntityShortLabel(picked)
			targetPos = picked.GetPos and picked:GetPos() or nil
			if targetPos then
				targetDist = mathFloor(pos:Distance(targetPos) + 0.5)
			end
		elseif mem.PosTgtOrNil then
			targetPos = mem.PosTgtOrNil
			targetName = stringFormat("定点(%.0f,%.0f,%.0f)", targetPos.x, targetPos.y, targetPos.z)
			targetDist = mathFloor(pos:Distance(targetPos) + 0.5)
		end
	end

	local canSee = (mem and mem.CanSeeTargetCache and mem.CanSeeTargetCache.Result == true) or false
	local canWalkDirect = (mem and mem.CanWalkDirectlyCache and mem.CanWalkDirectlyCache.Result == true) or false

	local barricadeName, barricadeDist, barricadePos = "", 0, nil
	if mem and mem.BarricadeAttackEntity and (not IsValid or IsValid(mem.BarricadeAttackEntity))
		and ((mem.BarricadeLockUntil or 0) > now) then
		barricadeName = getEntityShortLabel(mem.BarricadeAttackEntity)
		if mem.DoorBreakROI and D3bot.Basics and D3bot.Basics.IsDoorEntity and D3bot.Basics.IsDoorEntity(mem.BarricadeAttackEntity) then
			barricadeName = stringFormat("%s[拆门ROI=%.1f/%d尸]", barricadeName, mem.DoorBreakROI, mem.DoorBreakJammed or 1)
		end
		barricadePos = mem.BarricadeAttackPos or (mem.BarricadeAttackEntity.GetPos and mem.BarricadeAttackEntity:GetPos())
		if barricadePos then
			barricadeDist = mathFloor(pos:Distance(barricadePos) + 0.5)
		end
	end

	local flags = {}
	local onLadder = (bot.GetMoveType and MOVETYPE_LADDER ~= nil and bot:GetMoveType() == MOVETYPE_LADDER)
		or (mem and mem.IsOnLadder == true)
	if onLadder then flags[#flags + 1] = "爬梯" end
	if bot.Crouching and bot:Crouching() then flags[#flags + 1] = "蹲伏" end
	if bot.IsOnGround and not bot:IsOnGround() and alive then flags[#flags + 1] = "腾空" end
	if mem and mem.pouncing then flags[#flags + 1] = "扑击" end
	if mem and (mem.MajorStuckCounter or 0) > 0 then
		flags[#flags + 1] = "卡死计数:" .. tostring(mem.MajorStuckCounter)
	end
	if vol and vol.StuckStage and vol.StuckStage > 0 then
		flags[#flags + 1] = "脱困阶段:" .. tostring(vol.StuckStage)
	end
	if bot.D3bot_TracertNoSuicide then
		flags[#flags + 1] = "禁自杀"
	end
	if isHumanBot(bot) then
		if bot.GetBarricadeGhosting and bot:GetBarricadeGhosting() then flags[#flags + 1] = "虚化穿障" end
		if vol and vol.BreakObstacleTarget and (not IsValid or IsValid(vol.BreakObstacleTarget)) and (vol.BreakObstacleUntil or 0) > now then
			flags[#flags + 1] = "打窗"
		end
		if vol and (vol.DodgeUrgency or 0) > 0 then flags[#flags + 1] = "闪避" end
		if vol and vol.SelfHeal then flags[#flags + 1] = "自奶" end
		if vol and vol.SupplyType == "remantler" then flags[#flags + 1] = flagText("D3bot_tracert_flag_upgrade", "升级武器") end
		if vol and vol.CoverTarget and (not IsValid or IsValid(vol.CoverTarget)) then flags[#flags + 1] = flagText("D3bot_tracert_flag_cover", "掩护") end
		if mem and mem.AttackTgtOrNil and (not IsValid or IsValid(mem.AttackTgtOrNil))
			and mem.AttackTgtOrNil.GetClass and mem.AttackTgtOrNil:GetClass() == "prop_creepernest" then
			flags[#flags + 1] = flagText("D3bot_tracert_flag_clearnest", "清巢")
		end
		if vol and vol.HumanWantOpenDoor and (not IsValid or IsValid(vol.HumanWantOpenDoor)) then flags[#flags + 1] = flagText("D3bot_tracert_flag_opendoor", "开门") end
		if vol and vol.HumanBreakDoor and (not IsValid or IsValid(vol.HumanBreakDoor)) then flags[#flags + 1] = flagText("D3bot_tracert_flag_breakdoor", "卸门") end
	end
	local flagsText = (#flags > 0) and table.concat(flags, " · ") or "正常行进"

	return {
		entIdx = (bot.EntIndex and bot:EntIndex()) or 0,
		nick = (bot.Nick and bot:Nick()) or "ZombieBot",
		className = className,
		isHuman = isHumanBot(bot),
		alive = alive,
		hp = mathFloor(hp + 0.5),
		maxHp = mathFloor(maxHp + 0.5),
		speed = speed,
		pos = pos,
		eyePos = eyePos,
		eyeAng = eyeAng,
		navEngine = navEngine,
		isRecast = isRecast,
		isPartial = isPartial,
		pathMs = (mem and tonumber(mem.LastPathComputeMs)) or 0,
		lastPathTime = (mem and mem.LastPathComputeTime) or 0,
		waypointCount = math.max(0, #waypoints - 1),
		waypoints = waypoints,
		intent = intent,
		intentScore = intentScore,
		htnText = htnText,
		banditText = banditText,
		targetName = targetName,
		targetDist = targetDist,
		targetPos = targetPos,
		canSee = canSee,
		canWalkDirect = canWalkDirect,
		barricadeName = barricadeName,
		barricadeDist = barricadeDist,
		barricadePos = barricadePos,
		onLadder = onLadder,
		stuckStage = (vol and vol.StuckStage) or 0,
		flagsText = flagsText,
		spawnBehavior = bot.NestSpawnBehavior or "",
	}
end

---Append a timestamped tracert hop/event entry to a session's ring buffer.
---@param session table
---@param tag string
---@param text string
---@param now number|nil
function TR.PushEvent(session, tag, text, now)
	if not session then return end
	now = now or (CurTime and CurTime() or 0)
	local rel = math.max(0, now - (session.lifeStart or now))
	local events = session.events
	if not events then
		events = {}
		session.events = events
	end
	events[#events + 1] = {
		t = stringFormat("+%05.1fs", rel),
		tag = tostring(tag or "INFO"),
		text = tostring(text or ""),
	}
	local maxEv = session.maxEvents or TR.MAX_EVENTS
	while #events > maxEv do
		table.remove(events, 1)
	end
end

---Diff current snapshot against previous snapshot and record lifecycle milestones.
---@param session table
---@param snap table
---@param now number|nil
function TR.DiffAndLogEvents(session, snap, now)
	if not session or not snap then return end
	now = now or (CurTime and CurTime() or 0)
	local prev = session.lastSnap

	if not prev then
		session.lifeStart = now
		TR.PushEvent(session, "START", stringFormat("开始追踪 #%d %s (%s, HP %d/%d)",
			snap.entIdx, snap.nick, snap.className, snap.hp, snap.maxHp), now)
		if snap.targetName ~= "无目标" then
			TR.PushEvent(session, "TARGET", stringFormat("当前目标 %s (距离 %du, %s)",
				snap.targetName, snap.targetDist, snap.canSee and "直视" or "遮挡"), now)
		end
		if snap.waypointCount > 0 then
			TR.PushEvent(session, "ROUTE", stringFormat("%s -> %d 航点 (%.2fms)",
				snap.navEngine, snap.waypointCount, snap.pathMs), now)
		end
		session.lastSnap = snap
		return
	end

	-- Respawn transition
	if not prev.alive and snap.alive then
		session.lifeStart = now
		local beh = (snap.spawnBehavior ~= "") and (" [" .. snap.spawnBehavior .. "]") or ""
		TR.PushEvent(session, "SPAWN", stringFormat("重生为 %s @ (%.0f,%.0f,%.0f)%s",
			snap.className, snap.pos.x, snap.pos.y, snap.pos.z, beh), now)
	elseif prev.alive and not snap.alive then
		TR.PushEvent(session, "DEATH", stringFormat("%s 已死亡，等待下次重生...", snap.className), now)
	elseif snap.className ~= prev.className then
		TR.PushEvent(session, "CLASS", stringFormat("兵种切换: %s -> %s", prev.className, snap.className), now)
	end

	if snap.alive then
		if snap.targetName ~= prev.targetName then
			TR.PushEvent(session, "TARGET", stringFormat("目标变更 -> %s (%du)", snap.targetName, snap.targetDist), now)
		end

		if snap.navEngine ~= prev.navEngine or (snap.lastPathTime ~= prev.lastPathTime and snap.lastPathTime > 0) then
			if snap.navEngine ~= prev.navEngine then
				TR.PushEvent(session, "ROUTE", stringFormat("导航切换: %s -> %s (%d 航点, %.2fms)",
					prev.navEngine, snap.navEngine, snap.waypointCount, snap.pathMs), now)
			elseif (now - (session._lastRouteLog or 0)) >= 2.0 then
				session._lastRouteLog = now
				TR.PushEvent(session, "ROUTE", stringFormat("%s 重算路径 -> %d 航点 (%.2fms)",
					snap.navEngine, snap.waypointCount, snap.pathMs), now)
			end
		end

		if snap.intent ~= prev.intent then
			TR.PushEvent(session, "INTENT", stringFormat("意图: %s -> %s (%.2f | %s)",
				prev.intent, snap.intent, snap.intentScore, snap.htnText), now)
		elseif snap.htnText ~= prev.htnText and snap.htnText ~= "-" then
			TR.PushEvent(session, "HTN", stringFormat("战术推进: %s", snap.htnText), now)
		end

		if snap.barricadeName ~= prev.barricadeName then
			if snap.barricadeName ~= "" then
				TR.PushEvent(session, "OBST", stringFormat("锁定路障/障碍: %s (%du)",
					snap.barricadeName, snap.barricadeDist), now)
			else
				TR.PushEvent(session, "OBST", "障碍解除，恢复行进", now)
			end
		end

		if snap.onLadder and not prev.onLadder then
			TR.PushEvent(session, "LADDER", "进入梯子攀爬状态", now)
		elseif not snap.onLadder and prev.onLadder then
			TR.PushEvent(session, "LADDER", "离开梯子", now)
		end

		if snap.stuckStage > prev.stuckStage and snap.stuckStage > 0 then
			TR.PushEvent(session, "STUCK", stringFormat("触发脱困阶段 #%d", snap.stuckStage), now)
		end
	end

	session.lastSnap = snap
end

--------------------------------------------------------------------------------
-- 4. Session Lifecycle & Network Streaming
--------------------------------------------------------------------------------
local function rebuildTracedBotsIndex()
	local map = {}
	for pl, sess in pairs(TR._Sessions) do
		if (not IsValid or IsValid(pl)) and sess and sess.bot and (not IsValid or IsValid(sess.bot)) then
			local list = map[sess.bot]
			if not list then
				list = {}
				map[sess.bot] = list
			end
			list[#list + 1] = sess
		end
	end
	TR._TracedBots = map
end

local function refreshBotNoSuicideFlag(bot)
	if not bot or (IsValid and not IsValid(bot)) then return end
	local block = false
	for _, sess in pairs(TR._Sessions) do
		if sess and sess.bot == bot and sess.allowBotSuicide == false then
			block = true
			break
		end
	end
	bot.D3bot_TracertNoSuicide = block or nil
end

function TR.SendInactive(pl)
	if not net or not net.Start or not pl or (IsValid and not IsValid(pl)) then return end
	net.Start(getNetState(), false)
		net.WriteBool(false)
	net.Send(pl)
end

function TR.SendState(pl, session, snap)
	if not net or not net.Start or not pl or (IsValid and not IsValid(pl)) then return end
	if not session or not snap then
		TR.SendInactive(pl)
		return
	end

	local wps = snap.waypoints or {}
	local wpCount = math.min(#wps, 16)
	local events = session.events or {}
	local evCount = math.min(#events, 6)
	local evStart = math.max(1, #events - evCount + 1)

	net.Start(getNetState(), false)
		net.WriteBool(true)
		net.WriteString(session.viewMode or "3p")
		net.WriteBool(D3bot.IsFakeDead(pl))
		net.WriteBool(session.allowBotSuicide ~= false)
		net.WriteInt(clampInt16(snap.entIdx), 16)
		net.WriteString(snap.nick or "")
		net.WriteString(snap.className or "")
		net.WriteBool(snap.isHuman == true)
		net.WriteBool(snap.alive == true)
		net.WriteInt(clampInt16(snap.hp), 16)
		net.WriteInt(clampInt16(snap.maxHp), 16)
		net.WriteUInt(mathClamp(snap.speed or 0, 0, 4095), 12)
		net.WriteVector(snap.pos or Vector(0, 0, 0))
		net.WriteVector(snap.eyePos or Vector(0, 0, 0))
		net.WriteAngle(snap.eyeAng or Angle(0, 0, 0))
		net.WriteString(snap.navEngine or "")
		net.WriteBool(snap.isRecast == true)
		net.WriteBool(snap.isPartial == true)
		net.WriteUInt(mathClamp(mathFloor((snap.pathMs or 0) * 100 + 0.5), 0, 65535), 16)
		net.WriteString(snap.intent or "")
		net.WriteUInt(mathClamp(mathFloor((snap.intentScore or 0) * 200 + 0.5), 0, 255), 8)
		net.WriteString(snap.htnText or "-")
		net.WriteString(snap.banditText or "-")
		net.WriteString(snap.targetName or "无目标")
		net.WriteUInt(mathClamp(snap.targetDist or 0, 0, 65535), 16)
		net.WriteBool(snap.targetPos ~= nil)
		if snap.targetPos then
			net.WriteVector(snap.targetPos)
		end
		net.WriteBool(snap.canSee == true)
		net.WriteBool(snap.canWalkDirect == true)
		net.WriteString(snap.barricadeName or "")
		net.WriteUInt(mathClamp(snap.barricadeDist or 0, 0, 65535), 16)
		net.WriteBool(snap.barricadePos ~= nil)
		if snap.barricadePos then
			net.WriteVector(snap.barricadePos)
		end
		net.WriteString(snap.flagsText or "")

		net.WriteUInt(wpCount, 5)
		for i = 1, wpCount do
			local p = wps[i]
			net.WriteInt(clampInt16(p.x), 16)
			net.WriteInt(clampInt16(p.y), 16)
			net.WriteInt(clampInt16(p.z), 16)
		end

		net.WriteUInt(evCount, 4)
		for i = evStart, #events do
			local ev = events[i]
			net.WriteString(ev.t or "")
			net.WriteString(ev.tag or "")
			net.WriteString(ev.text or "")
		end
	net.Send(pl)
end

function TR.SendBotList(pl, openMenu)
	if not net or not net.Start or not pl or (IsValid and not IsValid(pl)) then return end
	local bots = TR.GetTraceableBots()
	local myPos = pl.GetPos and pl:GetPos() or Vector(0, 0, 0)
	local sess = TR._Sessions[pl]
	local activeId = (sess and sess.bot and (not IsValid or IsValid(sess.bot)) and sess.bot:EntIndex()) or 0

	local count = math.min(#bots, 64)
	net.Start(getNetList(), false)
		net.WriteBool(openMenu == true)
		net.WriteInt(clampInt16(activeId), 16)
		net.WriteBool(sess ~= nil)
		net.WriteString((sess and sess.viewMode) or "3p")
		net.WriteBool(sess == nil or sess.allowBotSuicide ~= false)
		net.WriteBool(D3bot.IsFakeDead(pl))
		net.WriteUInt(count, 7)
		for i = 1, count do
			local b = bots[i]
			local mem = b.D3bot_Mem
			local navLabel = resolveNavEngineLabel(mem)
			local dist = (b.GetPos and b:GetPos()) and mathFloor(myPos:Distance(b:GetPos()) + 0.5) or 0
			local bIntent = getBotIntentInfo(b)
			net.WriteInt(clampInt16(b:EntIndex()), 16)
			net.WriteString(b:Nick() or "Bot")
			net.WriteString(getBotDisplayClass(b))
			net.WriteBool(b:Alive())
			net.WriteInt(clampInt16(b:Health()), 16)
			net.WriteInt(clampInt16(b:GetMaxHealth()), 16)
			net.WriteString(navLabel)
			net.WriteString(bIntent)
			net.WriteUInt(mathClamp(dist, 0, 65535), 16)
		end
	net.Send(pl)
end

---Start or switch a tracert session for `pl` targeting `bot`.
function TR.Start(pl, bot, viewMode)
	if not pl or (IsValid and not IsValid(pl)) then return false end
	if not isTraceableBot(bot) then return false end

	local prevSess = TR._Sessions[pl]
	local prevBot = prevSess and prevSess.bot or nil
	local chosenView = viewMode or (prevSess and prevSess.viewMode) or "3p"
	if chosenView ~= "1p" and chosenView ~= "3p" then chosenView = "3p" end
	local allowSuicide = (prevSess == nil) and true or (prevSess.allowBotSuicide ~= false)

	local now = CurTime and CurTime() or 0
	local session = {
		viewer = pl,
		bot = bot,
		viewMode = chosenView,
		allowBotSuicide = allowSuicide,
		lifeStart = now,
		nextSend = 0,
		events = {},
		lastSnap = nil,
		maxEvents = TR.MAX_EVENTS,
	}
	TR._Sessions[pl] = session
	pl.D3bot_TracertActive = true

	if prevBot and prevBot ~= bot then
		refreshBotNoSuicideFlag(prevBot)
	end
	refreshBotNoSuicideFlag(bot)
	rebuildTracedBotsIndex()

	-- Put admin in safe fake-dead state (never calls KillSilent, never triggers ZS round end)
	if pl.Alive and pl:Alive() then
		D3bot.SetFakeDead(pl, true, "tracert", { freezeMove = true })
	end

	local snap = TR.BuildBotSnapshot(bot, now)
	TR.DiffAndLogEvents(session, snap, now)
	TR.SendState(pl, session, snap)
	return true
end

---Stop a tracert session for `pl` and restore fake-dead protection cleanly.
function TR.Stop(pl, opts)
	if not pl then return false end
	opts = opts or {}
	local sess = TR._Sessions[pl]
	if not sess then
		if pl.D3bot_TracertActive then pl.D3bot_TracertActive = nil end
		TR.SendInactive(pl)
		return false
	end

	local oldBot = sess.bot
	TR._Sessions[pl] = nil
	pl.D3bot_TracertActive = nil
	TR._SelfKillConfirmUntil[pl] = nil

	refreshBotNoSuicideFlag(oldBot)
	rebuildTracedBotsIndex()

	if not IsValid or IsValid(pl) then
		D3bot.SetFakeDead(pl, false, "tracert", { restorePos = not opts.keepPos and not opts.selfKill })
		TR.SendInactive(pl)
	end
	return true
end

function TR.SetViewMode(pl, mode)
	local sess = TR._Sessions[pl]
	if not sess then return false end
	if mode == "toggle" or not mode or mode == "" then
		sess.viewMode = (sess.viewMode == "1p") and "3p" or "1p"
	elseif mode == "1p" or mode == "3p" then
		sess.viewMode = mode
	end
	sess.nextSend = 0
	return true
end

function TR.KillTracedBot(pl)
	local sess = TR._Sessions[pl]
	if not sess or not sess.bot or (IsValid and not IsValid(sess.bot)) then return false end
	local bot = sess.bot
	if bot.Alive and bot:Alive() and bot.Kill then
		TR.PushEvent(sess, "ADMIN", "管理员触发处死，等待重生观察全过程...", CurTime and CurTime() or 0)
		bot:Kill()
		sess.nextSend = 0
		return true
	end
	return false
end

function TR.ToggleBotSuicide(pl, forceVal)
	local sess = TR._Sessions[pl]
	if not sess then return false end
	if forceVal ~= nil then
		sess.allowBotSuicide = forceVal == true
	else
		sess.allowBotSuicide = not (sess.allowBotSuicide ~= false)
	end
	refreshBotNoSuicideFlag(sess.bot)
	TR.PushEvent(sess, "OPT", sess.allowBotSuicide and "已允许该僵尸按规则自杀" or "已禁止该僵尸卡死/遇墙自杀", CurTime and CurTime() or 0)
	sess.nextSend = 0
	return sess.allowBotSuicide
end

local function countAliveHumans()
	if not player or not player.GetAll then return 0 end
	local teamHuman = TEAM_HUMAN or 4
	local n = 0
	for _, p in ipairs(player.GetAll()) do
		if IsValid(p) and p:Team() == teamHuman and p:Alive() then
			n = n + 1
		end
	end
	return n
end

---Optional admin self-suicide during tracert (explicitly user-triggered, never automatic).
function TR.RequestSelfKill(pl, force)
	if not pl or (IsValid and not IsValid(pl)) then return false end
	if pl.Alive and not pl:Alive() then
		replyConsole(pl, "[Tracert] 你当前已处于死亡/旁观状态。")
		return false
	end

	local now = CurTime and CurTime() or 0
	local teamHuman = TEAM_HUMAN or 4
	local isLastHuman = (pl.Team and pl:Team() == teamHuman) and (countAliveHumans() <= 1)
	if isLastHuman and not force then
		local confirmUntil = TR._SelfKillConfirmUntil[pl] or 0
		if now > confirmUntil then
			TR._SelfKillConfirmUntil[pl] = now + 8
			local sess = TR._Sessions[pl]
			if sess then
				TR.PushEvent(sess, "WARN", "你是唯一存活人类！8秒内再点/执行一次确认自杀（会触发回合结束）", now)
				sess.nextSend = 0
			end
			replyConsole(pl, "[Tracert] 警告：你是当前唯一存活人类，自杀会触发 ZS 回合结束。8 秒内再次执行 d3bot_tracert selfkill 或点击按钮确认。")
			return false
		end
	end

	TR._SelfKillConfirmUntil[pl] = nil
	TR.Stop(pl, { selfKill = true })
	if pl.Kill then
		pl:Kill()
	end
	replyConsole(pl, "[Tracert] 已退出假死保护并执行自身自杀。")
	return true
end

--------------------------------------------------------------------------------
-- 5. Hooks (Fake-Dead Protection, PVS, Camera Lock, Live Event Capture)
--------------------------------------------------------------------------------
if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_Tracert_"

	-- Fake-dead safety hooks: immune to all damage, footsteps, weapon pickups, and world use
	hook.Add("PlayerShouldTakeDamage", hookPrefix .. "FakeDeadNoDmg", function(pl)
		if IsValid(pl) and pl.D3bot_FakeDead then return false end
	end)

	hook.Add("EntityTakeDamage", hookPrefix .. "DamageTrackAndGuard", function(ent, dmg)
		if IsValid(ent) and ent.D3bot_FakeDead then
			return true
		end
		if next(TR._TracedBots) == nil then return end

		local now = CurTime()
		local amt = mathFloor((dmg and dmg.GetDamage and dmg:GetDamage() or 0) + 0.5)
		if amt <= 0 then return end

		local victimSessions = TR._TracedBots[ent]
		if victimSessions then
			local atk = dmg:GetAttacker()
			local atkName = getEntityShortLabel(atk)
			for i = 1, #victimSessions do
				local sess = victimSessions[i]
				if (now - (sess._lastHurtLog or 0)) >= 0.75 then
					sess._lastHurtLog = now
					TR.PushEvent(sess, "HURT", stringFormat("受到 %s 伤害 -%d (HP %d)",
						atkName ~= "" and atkName or "未知", amt, math.max(0, ent:Health() - amt)), now)
				end
			end
		end

		local attacker = dmg and dmg.GetAttacker and dmg:GetAttacker() or nil
		local atkSessions = attacker and TR._TracedBots[attacker] or nil
		if atkSessions and attacker ~= ent then
			local tgtName = getEntityShortLabel(ent)
			for i = 1, #atkSessions do
				local sess = atkSessions[i]
				if (now - (sess._lastHitLog or 0)) >= 0.75 then
					sess._lastHitLog = now
					TR.PushEvent(sess, "HIT", stringFormat("攻击 %s 造成 +%d 伤害",
						tgtName ~= "" and tgtName or "目标", amt), now)
				end
			end
		end
	end)

	hook.Add("PlayerFootstep", hookPrefix .. "FakeDeadSilentStep", function(pl)
		if IsValid(pl) and pl.D3bot_FakeDead then return true end
	end)

	hook.Add("PlayerCanPickupWeapon", hookPrefix .. "FakeDeadNoPickup", function(pl)
		if IsValid(pl) and pl.D3bot_FakeDead then return false end
	end)

	hook.Add("PlayerUse", hookPrefix .. "FakeDeadNoUse", function(pl)
		if IsValid(pl) and pl.D3bot_FakeDead then return false end
	end)

	hook.Add("SetupPlayerVisibility", hookPrefix .. "PVS", function(pl)
		local sess = TR._Sessions[pl]
		if not sess then return end
		local bot = sess.bot
		if IsValid(bot) then
			AddOriginToPVS(bot:GetPos())
		end
	end)

	hook.Add("SetupMove", hookPrefix .. "FreezeViewer", function(pl, mv)
		local sess = TR._Sessions[pl]
		if not sess then return end
		-- If admin is also roaming in navmesh editor, let navmesh roam move freely
		if pl._D3botFakeDeadReasons and pl._D3botFakeDeadReasons.navui_roam then return end
		mv:SetForwardSpeed(0)
		mv:SetSideSpeed(0)
		mv:SetUpSpeed(0)
		mv:SetVelocity(vector_origin)
	end)

	hook.Add("KeyPress", hookPrefix .. "Hotkeys", function(pl, key)
		local sess = TR._Sessions[pl]
		if not sess then return end
		if D3bot.IsMapNavMeshEditor and D3bot.IsMapNavMeshEditor(pl) then return end

		if key == IN_ATTACK then
			local bots = TR.GetTraceableBots()
			local nxt = TR.PickBot(bots, "next", sess.bot)
			if nxt and nxt ~= sess.bot then TR.Start(pl, nxt) end
		elseif key == IN_ATTACK2 then
			local bots = TR.GetTraceableBots()
			local prv = TR.PickBot(bots, "prev", sess.bot)
			if prv and prv ~= sess.bot then TR.Start(pl, prv) end
		elseif key == IN_JUMP then
			TR.SetViewMode(pl, "toggle")
		elseif key == IN_RELOAD then
			TR.SendBotList(pl, true)
		end
	end)

	hook.Add("PlayerDeath", hookPrefix .. "BotDeath", function(victim, _, attacker)
		if IsValid(victim) and victim.D3bot_FakeDead then
			D3bot.SetFakeDead(victim, false, "tracert")
			D3bot.SetFakeDead(victim, false, "navui_roam")
		end
		local list = TR._TracedBots[victim]
		if not list then return end
		local now = CurTime()
		local atkName = getEntityShortLabel(attacker)
		for i = 1, #list do
			TR.PushEvent(list[i], "DEATH", stringFormat("被 %s 击杀（保持锁定，等待重生）",
				(atkName ~= "" and attacker ~= victim) and atkName or "自杀/环境"), now)
			list[i].nextSend = 0
		end
	end)

	hook.Add("PlayerSpawn", hookPrefix .. "BotSpawn", function(pl)
		local list = TR._TracedBots[pl]
		if not list then return end
		local now = CurTime()
		timer.Simple(0.05, function()
			if not IsValid(pl) then return end
			local listNow = TR._TracedBots[pl]
			if not listNow then return end
			local clsTab = pl.GetZombieClassTable and pl:GetZombieClassTable() or nil
			local clsName = (clsTab and clsTab.Name) or "Undead"
			local beh = (pl.NestSpawnBehavior and pl.NestSpawnBehavior ~= "") and (" [" .. pl.NestSpawnBehavior .. "]") or ""
			for i = 1, #listNow do
				local sess = listNow[i]
				sess.lifeStart = now
				TR.PushEvent(sess, "SPAWN", stringFormat("重生为 %s%s", clsName, beh), now)
				sess.nextSend = 0
			end
		end)
	end)

	hook.Add("Think", hookPrefix .. "Stream", function()
		if next(TR._Sessions) == nil then return end
		local now = CurTime()
		for pl, sess in pairs(TR._Sessions) do
			if not IsValid(pl) then
				TR.Stop(pl)
			elseif not IsValid(sess.bot) then
				-- Bot was kicked/disconnected; try switching to nearest surviving zombie or exit
				local fallback = TR.PickBot(TR.GetTraceableBots(), "nearest", nil, nil, pl:GetPos())
				if fallback then
					TR.Start(pl, fallback)
				else
					replyConsole(pl, "[Tracert] 被追踪的机器人已离线且当前无其他机器人，已自动退出追踪。")
					TR.Stop(pl)
				end
			elseif now >= (sess.nextSend or 0) then
				sess.nextSend = now + TR.STREAM_INTERVAL
				local snap = TR.BuildBotSnapshot(sess.bot, now)
				TR.DiffAndLogEvents(sess, snap, now)
				TR.SendState(pl, sess, snap)
			end
		end
	end)

	hook.Add("PlayerDisconnected", hookPrefix .. "Cleanup", function(pl)
		if TR._Sessions[pl] then
			TR.Stop(pl, { keepPos = true })
		end
		if pl and pl.D3bot_FakeDead then
			D3bot.SetFakeDead(pl, false, "navui_roam")
			D3bot.SetFakeDead(pl, false, "tracert")
		end
	end)

	hook.Add("PreRestartRound", hookPrefix .. "RoundReset", function()
		for pl in pairs(TR._Sessions) do
			TR.Stop(pl, { keepPos = true })
		end
		if player and player.GetAll then
			for _, pl in ipairs(player.GetAll()) do
				if IsValid(pl) and pl.D3bot_FakeDead then
					D3bot.SetFakeDead(pl, false, "navui_roam")
					D3bot.SetFakeDead(pl, false, "tracert")
					pl.m_FakeDeadRoam = nil
					pl.m_Spectate = nil
				end
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- 6. Client -> Server Net Commands (Admin Guarded)
--------------------------------------------------------------------------------
if net and net.Receive then
	net.Receive(getNetCmd(), function(_, pl)
		if not IsValid(pl) or not pl:IsAdmin() then return end
		local op = net.ReadString()
		local arg = net.ReadString()

		if op == "pick" then
			local bot = TR.PickBot(TR.GetTraceableBots(), arg, TR._Sessions[pl] and TR._Sessions[pl].bot, nil, pl:GetPos())
			if bot then
				TR.Start(pl, bot)
			else
				replyConsole(pl, "[Tracert] 未找到匹配的僵尸机器人：" .. tostring(arg))
			end
		elseif op == "next" or op == "prev" then
			local cur = TR._Sessions[pl] and TR._Sessions[pl].bot
			local bot = TR.PickBot(TR.GetTraceableBots(), op, cur, nil, pl:GetPos())
			if bot then TR.Start(pl, bot) end
		elseif op == "view" then
			TR.SetViewMode(pl, arg)
		elseif op == "killbot" then
			TR.KillTracedBot(pl)
		elseif op == "toggle_botsuicide" then
			TR.ToggleBotSuicide(pl)
		elseif op == "selfkill" then
			TR.RequestSelfKill(pl, arg == "force")
		elseif op == "refresh_list" then
			TR.SendBotList(pl, false)
		elseif op == "stop" then
			TR.Stop(pl)
		end
	end)
end

--------------------------------------------------------------------------------
-- 7. Admin Console Command (`d3bot_tracert`)
--------------------------------------------------------------------------------
function TR.HandleCommand(pl, args)
	if IsValid and IsValid(pl) and not pl:IsAdmin() then return end
	if not pl or (IsValid and not IsValid(pl)) then
		print("[Tracert] d3bot_tracert 需要在游戏内由管理员执行。")
		return
	end

	local rawArg = args and args[1] and tostring(args[1]) or ""
	local low = stringLower(rawArg)

	if low == "off" or low == "0" or low == "stop" or low == "exit" then
		TR.Stop(pl)
		replyConsole(pl, "[Tracert] 已退出僵尸追踪，恢复原位置与正常状态。")
		return
	end

	if low == "list" or low == "menu" then
		local bots = TR.GetTraceableBots()
		replyConsole(pl, stringFormat("[Tracert] 当前可追踪机器人数量（人类+僵尸）: %d", #bots))
		for i = 1, #bots do
			local b = bots[i]
			local navLabel = resolveNavEngineLabel(b.D3bot_Mem)
			replyConsole(pl, stringFormat("  #%d | %s | %s | HP %d/%d | %s | %s",
				b:EntIndex(), b:Nick(), getBotDisplayClass(b),
				b:Health(), b:GetMaxHealth(), b:Alive() and "存活" or "重生中", navLabel))
		end
		TR.SendBotList(pl, low == "menu")
		return
	end

	if low == "1p" or low == "3p" or low == "view" then
		if not TR._Sessions[pl] then
			replyConsole(pl, "[Tracert] 当前未处于追踪状态，请先执行 d3bot_tracert 选择一只僵尸。")
			return
		end
		TR.SetViewMode(pl, low == "view" and "toggle" or low)
		replyConsole(pl, "[Tracert] 视角已切换为：" .. tostring(TR._Sessions[pl].viewMode))
		return
	end

	if low == "killbot" then
		if TR.KillTracedBot(pl) then
			replyConsole(pl, "[Tracert] 已处死当前追踪僵尸，将持续锁定观察其重生全过程。")
		else
			replyConsole(pl, "[Tracert] 当前没有可处死的存活追踪僵尸。")
		end
		return
	end

	if low == "nosuicide" then
		if not TR._Sessions[pl] then
			replyConsole(pl, "[Tracert] 当前未处于追踪状态。")
			return
		end
		local allowed = TR.ToggleBotSuicide(pl)
		replyConsole(pl, allowed and "[Tracert] 已允许被追踪僵尸自动自杀。" or "[Tracert] 已禁止被追踪僵尸卡死/遇墙自杀。")
		return
	end

	if low == "selfkill" then
		TR.RequestSelfKill(pl, args and args[2] == "force")
		return
	end

	local bots = TR.GetTraceableBots()
	if #bots == 0 then
		replyConsole(pl, "[Tracert] 当前没有机器人可供追踪。")
		return
	end

	-- No args: if aiming at a bot, trace immediately; otherwise open interactive selector panel!
	if low == "" then
		local eyeEnt = pl.GetEyeTrace and pl:GetEyeTrace().Entity or nil
		if isTraceableBot(eyeEnt) then
			TR.Start(pl, eyeEnt)
			replyConsole(pl, stringFormat("[Tracert] 已锁定准星所指机器人 #%d %s（假死保护中；空格切 1P/3P，R 打开选单，d3bot_tracert off 退出）。",
				eyeEnt:EntIndex(), eyeEnt:Nick()))
			return
		end
		TR.SendBotList(pl, true)
		replyConsole(pl, "[Tracert] 已打开机器人追踪选择面板（也可输入 d3bot_tracert <编号/名字/nearest/off>）。")
		return
	end

	local cur = TR._Sessions[pl] and TR._Sessions[pl].bot
	local picked = TR.PickBot(bots, rawArg, cur, nil, pl:GetPos())
	if not picked then
		replyConsole(pl, "[Tracert] 未找到匹配的僵尸：" .. rawArg .. "。输入 d3bot_tracert list 查看列表。")
		return
	end

	TR.Start(pl, picked)
	replyConsole(pl, stringFormat("[Tracert] 正在追踪 #%d %s（视角 %s，假死保护中；左/右键切换，空格切 1P/3P，R 打开选单，d3bot_tracert off 退出）。",
		picked:EntIndex(), picked:Nick(), TR._Sessions[pl].viewMode))
end

if concommand and concommand.Add then
	concommand.Add("d3bot_tracert", function(pl, _, args)
		TR.HandleCommand(pl, args or {})
	end)
end
