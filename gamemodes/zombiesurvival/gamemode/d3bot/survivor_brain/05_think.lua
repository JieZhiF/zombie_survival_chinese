--[[
    幸存者决策脑子模块 05：IAUS 8 意图评分与运行时 Think 入口

    游戏内位置：由 `d3bot/sv_survivor_brain.lua` 按固定顺序装载，每轮由 `Survivor_Fallback.ThinkFunction` 调用
    文件位置：
        本文件    d3bot/survivor_brain/05_think.lua      IAUS 意图评分、Think 主入口与回合重置钩子
        关联      d3bot/sv_survivor_brain.lua            门面与子模块装载器
                  d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua  Think 调用方
    常改：
        IAUS 意图评分   SB.EvaluateIntents    意图评分区，L47
        Think 决策入口  SB.EvaluateThink      运行时入口区，L193
    区域：
        1 IAUS 意图评分  2 复用上下文与 Think 主循环  3 回合重置钩子
]]

local SB = D3bot.SurvivorBrain
local _I = SB._Internal
local clamp01 = _I.clamp01
local getCurves = _I.getCurves
local HTN = SB.HTN
local mathMax = math.max
local mathSqrt = math.sqrt
local scratchShopCtx = {}

-- 9. IAUS Tactical Intent Scoring (8 Survivor Intents)
--------------------------------------------------------------------------------
local scratchFactors = { 0, 0, 0, 0 }
local scratchScores = {}
local INTENT_ORDER = {
	"extract_escape",
	"kite_retreat",
	"rescue_downed",
	"self_heal",
	"heal_ally",
	"repair_defense",
	"resupply_shop",
	"hold_defense",
}

---Pure deterministic evaluation of survivor tactical intents.
---@param ctx table
---@param prevIntent string|nil
---@param prevIntentAge number|nil
---@return string bestIntent
---@return number bestScore
---@return table scores
function SB.EvaluateIntents(ctx, prevIntent, prevIntentAge)
	local C = getCurves()
	local hpFrac = clamp01(ctx.hpFrac or 1)
	local dangerCount = ctx.dangerousEnemies or 0
	local nearestEnemyDist = ctx.nearestEnemyDist or 2000
	local role = ctx.role or SB.ROLES.ASSAULT

	-- 1. extract_escape
	local extractScore = ctx.escapeOpen and 1.35 or 0

	-- 2. kite_retreat (immediate melee pressure)
	local kiteScore = 0
	if dangerCount > 0 then
		scratchFactors[1] = C.Inverse(nearestEnemyDist, 180)
		scratchFactors[2] = 0.72 + clamp01(dangerCount / 3) * 0.28
		scratchFactors[3] = 0.75 + (1 - hpFrac) * 0.25
		kiteScore = C.CompensatedProduct(scratchFactors, 3) * 1.18
	end

	-- 3. rescue_downed (only when elected rescuer & safe enough)
	local rescueScore = 0
	if ctx.hasRescueTask and dangerCount == 0 and hpFrac >= SB.RESCUE_ABORT_HP_FRAC then
		scratchFactors[1] = C.Inverse(ctx.rescueDist or 400, 450) * 0.5 + 0.5
		scratchFactors[2] = hpFrac * 0.45 + 0.55
		scratchFactors[3] = (role == SB.ROLES.MEDIC) and 1.0 or 0.88
		rescueScore = C.CompensatedProduct(scratchFactors, 3) * 1.06
	end

	-- 4. self_heal
	local selfHealScore = 0
	if ctx.canSelfHeal and hpFrac <= SB.SELF_HEAL_THRESHOLD then
		scratchFactors[1] = C.Quadratic(1 - hpFrac, 1.35, false)
		scratchFactors[2] = (dangerCount == 0) and 0.96 or 0.65
		selfHealScore = C.CompensatedProduct(scratchFactors, 2) * 1.04
	end

	-- 5. heal_ally (medic role preferred, non-medic with medkit still helps when calm)
	local healAllyScore = 0
	if ctx.hasHealAllyTarget and dangerCount == 0 then
		local allyHpFrac = clamp01(ctx.healAllyHpFrac or 0.5)
		scratchFactors[1] = C.Quadratic(1 - allyHpFrac, 1.2, false)
		scratchFactors[2] = C.Inverse(ctx.healAllyDist or 300, 500) * 0.5 + 0.5
		scratchFactors[3] = (role == SB.ROLES.MEDIC) and 1.0 or 0.65
		healAllyScore = C.CompensatedProduct(scratchFactors, 3) * 0.96
	end

	-- 6. repair_defense (conservative engineer — finish repairing to 100%, don't quit halfway!)
	local repairScore = 0
	if ctx.hasRepairTarget and dangerCount == 0 then
		local dmgFrac = clamp01(ctx.repairDamageFrac or 0.4)
		local calmBreak = (ctx.waveActive == false) or (nearestEnemyDist > 700)
		local baseUrgency = (role == SB.ROLES.ENGINEER or calmBreak) and (0.80 + dmgFrac * 0.20) or (0.55 + dmgFrac * 0.45)
		scratchFactors[1] = baseUrgency
		scratchFactors[2] = C.Inverse(ctx.repairDist or 400, 700) * 0.45 + 0.55
		scratchFactors[3] = (role == SB.ROLES.ENGINEER) and 1.0 or (calmBreak and 0.90 or 0.62)
		repairScore = C.CompensatedProduct(scratchFactors, 3) * (calmBreak and 0.98 or 0.92)
	end

	-- 7. resupply_shop（真实经济弹药补充、商店购买或重构台武器升级）
	local supplyScore = 0
	if ctx.hasSupplyTarget and dangerCount == 0 then
		local calmBreak = (ctx.waveActive == false) or (nearestEnemyDist > 650)
		local urgency, weight = 0, 0
		if ctx.needsAmmo then
			urgency = 0.92
			weight = 0.92
		elseif ctx.canShopUpgrade then
			if calmBreak or ctx.needsRoleTool then
				urgency = 0.86
				weight = 0.82
			else
				urgency = 0.76
				weight = 0.78
			end
		elseif ctx.canRemantleUpgrade and calmBreak then
			urgency = 0.82
			weight = 0.79
		end
		if urgency > 0 then
			scratchFactors[1] = urgency
			scratchFactors[2] = C.Inverse(ctx.supplyDist or 400, 700) * 0.5 + 0.5
			supplyScore = C.CompensatedProduct(scratchFactors, 2) * weight
		end
	end

	-- 8. hold_defense (baseline)
	local holdScore = 0.52

	scratchScores.extract_escape = extractScore
	scratchScores.kite_retreat = kiteScore
	scratchScores.rescue_downed = rescueScore
	scratchScores.self_heal = selfHealScore
	scratchScores.heal_ally = healAllyScore
	scratchScores.repair_defense = repairScore
	scratchScores.resupply_shop = supplyScore
	scratchScores.hold_defense = holdScore

	-- Inertia + decaying momentum when previous intent is still legal
	if prevIntent and scratchScores[prevIntent] and scratchScores[prevIntent] > 0 then
		local age = mathMax(0, prevIntentAge or 0)
		local momentum = SB.MOMENTUM_MAX_BONUS * clamp01(1 - (age / SB.MOMENTUM_WINDOW))
		scratchScores[prevIntent] = scratchScores[prevIntent] + SB.INERTIA_BONUS + momentum
	end

	local bestIntent = "hold_defense"
	local bestScore = -1
	for i = 1, #INTENT_ORDER do
		local name = INTENT_ORDER[i]
		local sc = scratchScores[name] or 0
		if sc > bestScore then
			bestScore = sc
			bestIntent = name
		end
	end

	return bestIntent, bestScore, scratchScores
end

--------------------------------------------------------------------------------
-- 10. Runtime Think Entry (called from Survivor_Fallback.ThinkFunction)
--------------------------------------------------------------------------------
local scratchCtx = {}
local scratchSurvBots = {}
local scratchRealHumans = {}
local scratchCandidates = {}
local scratchLosTrace = { mask = MASK_SOLID_BRUSHONLY }
local scratchCand2 = nil
local scratchCand3 = nil
local scratchLosStart = nil
local scratchCandEye = nil
local scratchPullback = nil
local scratchBestCand = nil

---清空复用数组在 `newLen` 之后的尾部残留引用。
---@param tbl table
---@param newLen number
local function clearTail(tbl, newLen)
	for i = newLen + 1, #tbl do
		tbl[i] = nil
	end
end

---Run one tactical decision update for a survivor bot.
---Populates `mem.Volatile` fields (`SurvIntent`, `SurvRole`, `RescueTarget`, `HealTarget`,
---`SelfHeal`, `RepairTarget`, `RepairTool`, `SupplyTarget`, `SupplyType`, `CoverTarget`)
---and updates path/target goals.
function SB.EvaluateThink(bot, handler, state)
	local mem = bot.D3bot_Mem
	if not mem then return false end
	local vol = mem.Volatile
	if not vol then return false end

	local now = CurTime()
	local botPos = bot:GetPos()
	local wc = D3bot.WorldCache
	local nav = D3bot.NavGraph
	local gm = GAMEMODE

	local role = SB.GetBotRole(bot, now)
	vol.SurvRole = role

	-- 确保开局/第 1 波出生的 Bot 领取合法 Worth 初始装备（独立标记避开共享 SteamID64 冲突）。
	if not bot.D3bot_WorthCheckedOut and D3bot.SurvivorRealEconomy ~= false then
		SB.EnsureBotStartingLoadout(bot, role)
	end

	local humans = wc and wc.GetHumans and wc.GetHumans() or {}
	local survBots = scratchSurvBots
	local realHumans = scratchRealHumans
	local sbCount, rhCount = 0, 0
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and h.Alive and h:Alive() then
			if h.D3bot_Mem then
				sbCount = sbCount + 1
				survBots[sbCount] = h
			else
				rhCount = rhCount + 1
				realHumans[rhCount] = h
			end
		end
	end
	clearTail(survBots, sbCount)
	clearTail(realHumans, rhCount)

	local maxHp = bot.GetMaxHealth and bot:GetMaxHealth() or 100
	local hp = bot.Health and bot:Health() or maxHp
	local hpFrac = (maxHp > 0) and clamp01(hp / maxHp) or 1

	-- Downed rescue election (cooperative: 1 rescuer + squad cover)
	local downedHumans = (D3bot.Director and D3bot.Director.GetDownedHumans and D3bot.Director.GetDownedHumans()) or {}
	local rescueMode, rescuePl = SB.EvaluateRescue(bot, #state.dangerousEnemies, hpFrac, downedHumans, survBots, handler)
	vol.CoverTarget = (rescueMode == "cover") and rescuePl or nil
	local coverPos = nil
	if IsValid(vol.CoverTarget) then
		coverPos = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(vol.CoverTarget)) or vol.CoverTarget:GetPos()
	end

	-- Threat-scored target selection (replaces naive closest-enemy pick)
	local bestEnemy, bestScore = nil, -1
	local nearestEnemyDist = math.huge
	local nearestEnemyPos = nil
	local bestEnemyCanShoot = false
	for i = 1, #state.closeEnemies do
		local v = state.closeEnemies[i]
		local d = botPos:Distance(v:GetPos())
		if d < nearestEnemyDist then
			nearestEnemyDist = d
			nearestEnemyPos = v:GetPos()
		end
		local canShoot = handler.CanShootTarget(bot, v)
		local sc = SB.ScoreEnemyTarget(botPos, v, d, canShoot, coverPos)
		if sc > bestScore then
			bestScore = sc
			bestEnemy = v
			bestEnemyCanShoot = canShoot
		end
	end
	if IsValid(bestEnemy) then
		if (not bestEnemyCanShoot) and #state.dangerousEnemies == 0 and nearestEnemyDist > 450 and wc and wc.GetNests then
			local nests = wc.GetNests(false)
			local targetNest = SB.FindVisibleCreeperNest(bot, nests, handler.CanShootTarget, 550)
			if IsValid(targetNest) then
				mem.AttackTgtOrNil = targetNest
			else
				mem.AttackTgtOrNil = bestEnemy
			end
		else
			mem.AttackTgtOrNil = bestEnemy
		end
	elseif #state.dangerousEnemies == 0 and wc and wc.GetNests then
		-- 无可射击即时僵尸时顺手清理筑巢者巢穴
		local nests = wc.GetNests(false)
		local targetNest = SB.FindVisibleCreeperNest(bot, nests, handler.CanShootTarget, 850)
		if IsValid(targetNest) then
			mem.AttackTgtOrNil = targetNest
		end
	end

	-- Medic evaluation
	local medkit = SB.GetMedkit(bot)
	local healTarget, isSelfHeal = nil, false
	if IsValid(medkit) then
		healTarget, isSelfHeal = SB.FindHealTarget(bot, medkit, humans)
	end

	-- Conservative engineer evaluation (repair-only)
	local repairTarget, repairTool = nil, nil
	if role == SB.ROLES.ENGINEER or (SB.GetHammer(bot) or SB.GetWrench(bot)) then
		repairTarget, repairTool = SB.FindRepairTarget(bot)
	end

	-- 经济与补给评估：传入完整 `state.enemies`（非 1200u 截断的 `closeEnemies`）以便覆盖 1400u 站点周边的 1200-1820u 僵尸。
	local gasList = wc and wc.GetGasSpawners and wc.GetGasSpawners() or {}
	local supplyTarget, supplyType, supplyDist = nil, nil, math.huge
	local upgradeWeapon = nil
	local needsAmmo = false
	local canShopUpgrade = false
	local canRemantleUpgrade = false
	local needsRoleTool = false
	if D3bot.SurvivorRealEconomy ~= false then
		needsAmmo = SB.NeedsAmmoSupply(bot)
		local points = (bot.GetPoints and bot:GetPoints()) or 0
		if needsAmmo then
			local rBox, rD2 = SB.FindResupplyBox(bot, state.enemies, gasList)
			if IsValid(rBox) then
				supplyTarget = rBox
				supplyType = "resupply"
				supplyDist = mathSqrt(rD2)
			end
		end
		if not IsValid(supplyTarget) and (needsAmmo or points >= 5)
			and (not gm or not gm.Call or gamemode.Call("PlayerCanPurchase", bot) ~= false) then
			local aStation, aD2 = SB.FindShopStation(bot, state.enemies, gasList)
			if IsValid(aStation) then
				-- Check if there is actually something worthwhile to buy
				local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
				local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
				local wave = (gm and gm.GetWave and gm:GetWave()) or 1
				scratchShopCtx.bot = bot
				scratchShopCtx.role = role
				scratchShopCtx.points = points
				scratchShopCtx.wave = wave
				scratchShopCtx.hasDefenseCades = #cades > 0
				scratchShopCtx.hasDeployables = #deps > 0
				scratchShopCtx.itemsTable = nil
				scratchShopCtx.waveActive = nil
				local wantedItem = SB.ChooseShopPurchaseFromContext(scratchShopCtx)
				if wantedItem then
					supplyTarget = aStation
					supplyType = "arsenal"
					supplyDist = mathSqrt(aD2)
					canShopUpgrade = true
					if wantedItem == "ps_medkit" or wantedItem == "ps_crphmr" or wantedItem == "ps_wrench" then
						needsRoleTool = true
					end
				end
			end
		end
		-- 持有足够真实废料且附近有安全重构台时升级武器
		if not IsValid(supplyTarget) and #state.dangerousEnemies == 0 then
			local remEnt, remWep, remD2 = SB.FindUpgradeTarget(bot, state.enemies, gasList)
			if IsValid(remEnt) and IsValid(remWep) then
				supplyTarget = remEnt
				supplyType = "remantler"
				supplyDist = mathSqrt(remD2)
				upgradeWeapon = remWep
				canRemantleUpgrade = true
			end
		end
	end

	-- 若已站在站点旁则顺手购买/重构
	if D3bot.SurvivorRealEconomy ~= false and (vol.NextShopTry or 0) <= now then
		vol.NextShopTry = now + 2.0
		if SB.TryShopPurchase(bot, role) then
			vol.NextShopTry = now + 4.0
		elseif IsValid(upgradeWeapon) and bot.NearRemantler and bot:NearRemantler() and SB.TryRemantleUpgrade(bot, upgradeWeapon) then
			vol.NextShopTry = now + 4.0
		end
	end

	local escapeOpen = state.escapeOpen == true
	local rescueDist = 9999
	if rescueMode == "rescue" and IsValid(rescuePl) then
		local rp = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(rescuePl)) or rescuePl:GetPos()
		rescueDist = botPos:Distance(rp)
	end

	local healAllyHpFrac, healAllyDist = 1, 9999
	if IsValid(healTarget) and not isSelfHeal then
		local aMax = healTarget.GetMaxHealth and healTarget:GetMaxHealth() or 100
		healAllyHpFrac = (aMax > 0) and clamp01((healTarget.Health and healTarget:Health() or aMax) / aMax) or 1
		healAllyDist = botPos:Distance(healTarget:GetPos())
	end

	local repairDmgFrac, repairDist = 0, 9999
	if IsValid(repairTarget) then
		if repairTarget.GetBarricadeHealth and repairTarget.GetMaxBarricadeHealth then
			local mx = repairTarget:GetMaxBarricadeHealth() or 0
			repairDmgFrac = (mx > 0) and (1 - clamp01((repairTarget:GetBarricadeHealth() or 0) / mx)) or 0
		elseif repairTarget.GetObjectHealth and repairTarget.GetMaxObjectHealth then
			local mx = repairTarget:GetMaxObjectHealth() or 0
			repairDmgFrac = (mx > 0) and (1 - clamp01((repairTarget:GetObjectHealth() or 0) / mx)) or 0
		end
		repairDist = botPos:Distance(repairTarget:GetPos())
	end

	-- Evaluate IAUS Utility intent
	local ctx = scratchCtx
	ctx.hpFrac = hpFrac
	ctx.dangerousEnemies = #state.dangerousEnemies
	ctx.nearestEnemyDist = nearestEnemyDist
	ctx.role = role
	ctx.escapeOpen = escapeOpen
	ctx.hasRescueTask = (rescueMode == "rescue" and IsValid(rescuePl))
	ctx.rescueDist = rescueDist
	ctx.canSelfHeal = isSelfHeal and IsValid(medkit)
	ctx.hasHealAllyTarget = (IsValid(healTarget) and not isSelfHeal)
	ctx.healAllyHpFrac = healAllyHpFrac
	ctx.healAllyDist = healAllyDist
	ctx.hasRepairTarget = IsValid(repairTarget) and IsValid(repairTool)
	ctx.repairDamageFrac = repairDmgFrac
	ctx.repairDist = repairDist
	ctx.hasSupplyTarget = IsValid(supplyTarget)
	ctx.supplyDist = supplyDist
	ctx.needsAmmo = needsAmmo
	ctx.canShopUpgrade = canShopUpgrade
	ctx.canRemantleUpgrade = canRemantleUpgrade
	ctx.needsRoleTool = needsRoleTool
	ctx.waveActive = (not gm or not gm.GetWaveActive) and true or (gm:GetWaveActive() == true)

	local prevIntent = mem.SurvIntent
	local prevAge = mem.SurvIntentSince and (now - mem.SurvIntentSince) or 0
	local intent, score = SB.EvaluateIntents(ctx, prevIntent, prevAge)
	local intentChanged = (intent ~= prevIntent)
	if intentChanged then
		mem.SurvIntent = intent
		mem.SurvIntentSince = now
	end
	mem.SurvIntentScore = score

	-- Clear volatile action targets before setting active intent state
	vol.RescueTarget = nil
	vol.HealTarget = nil
	vol.SelfHeal = false
	vol.RepairTarget = nil
	vol.RepairTool = nil
	vol.SupplyTarget = nil
	vol.SupplyType = nil
	vol.UpgradeWeapon = nil
	vol.GrenadeTarget = nil
	vol.GrenadeWeapon = nil
	vol.EscapeSigil = nil
	vol.DodgeX, vol.DodgeY, vol.DodgeUrgency = 0, 0, 0

	-- Phase 2 Tactical Reflexes: dodge vector, cluster grenade check, sigil escape teleport
	if D3bot.SurvivorTactics ~= false then
		local projectiles = wc and wc.GetZombieProjectiles and wc.GetZombieProjectiles() or {}
		vol.DodgeX, vol.DodgeY, vol.DodgeUrgency = SB.ComputeDodgeVector(bot, projectiles, state.closerEnemies, gasList)

		-- Emergency sigil escape teleport (legitimate prop_obj_sigil:Use, zero cheating)
		if (vol.NextSigilEscapeTry or 0) <= now then
			local sigils = wc and wc.GetSigils and wc.GetSigils(true) or {}
			local esc = SB.FindEscapeSigil(bot, state.closerEnemies, #state.dangerousEnemies, hpFrac, sigils)
			if esc then
				vol.EscapeSigil = esc
				vol.NextSigilEscapeTry = now + 2.5
			end
		end

		-- Opportunistic cluster grenade throw (when not busy rescuing/healing/repairing)
		if not vol.EscapeSigil and #state.dangerousEnemies == 0 and (vol.NextGrenadeCheck or 0) <= now
			and (intent == "hold_defense" or intent == "kite_retreat") then
			vol.NextGrenadeCheck = now + 1.2
			local nade = SB.FindReadyGrenade(bot)
			if IsValid(nade) then
				local clusterPos, cnt = SB.FindGrenadeClusterTarget(botPos, state.closeEnemies, 3, 240, 720, 165)
				if clusterPos and cnt >= 3 then
					vol.GrenadeTarget = clusterPos
					vol.GrenadeWeapon = nade
					vol.NextGrenadeCheck = now + 4.0
				end
			end
		end
	end

	if intent == "extract_escape" then
		HTN.Abort(mem)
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
	elseif intent == "rescue_downed" and IsValid(rescuePl) then
		vol.RescueTarget = rescuePl
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "rescue_and_cover" then
			HTN.Start(mem, "rescue_and_cover", now)
		end
		if mem.SurvHTNPlan and mem.SurvHTNPlan.step == "clear_threat" and #state.dangerousEnemies == 0 then
			HTN.Advance(mem, now) -- 清障转前往倒地队友
		end
		local rPos = (D3bot.Director and D3bot.Director.GetDownedPos and D3bot.Director.GetDownedPos(rescuePl)) or rescuePl:GetPos()
		bot:D3bot_SetPosTgtOrNil(rPos, 40)
	elseif intent == "self_heal" and IsValid(medkit) then
		vol.SelfHeal = true
		vol.HealTarget = bot
		if #state.dangerousEnemies > 0 and (not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.5) and nav and nav.GetNearestNode then
			mem.lastEscapePath = now
			local startNode = nav.GetNearestNode(botPos)
			if startNode then
				local esc = handler.FindEscapePath(bot, startNode, state.closerEnemies)
				if esc then
					mem.holdPathTime = now + 2.0
					bot:D3bot_SetPath(esc, false)
				end
			end
		end
	elseif intent == "heal_ally" and IsValid(healTarget) and IsValid(medkit) then
		vol.HealTarget = healTarget
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "medic_triage" then
			HTN.Start(mem, "medic_triage", now)
		end
		bot:D3bot_SetPosTgtOrNil(healTarget:GetPos(), 32)
	elseif intent == "repair_defense" and IsValid(repairTarget) and IsValid(repairTool) then
		vol.RepairTarget = repairTarget
		vol.RepairTool = repairTool
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "engineer_repair" then
			HTN.Start(mem, "engineer_repair", now)
		end
		local repPos = (repairTarget.NearestPoint and repairTarget:NearestPoint(botPos)) or repairTarget:GetPos()
		bot:D3bot_SetPosTgtOrNil(repPos, 44)
	elseif intent == "resupply_shop" and IsValid(supplyTarget) then
		vol.SupplyTarget = supplyTarget
		vol.SupplyType = supplyType
		vol.UpgradeWeapon = (supplyType == "remantler") and upgradeWeapon or nil
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "supply_run" then
			HTN.Start(mem, "supply_run", now)
		end
		bot:D3bot_SetPosTgtOrNil(supplyTarget:GetPos(), 52)
	elseif intent == "kite_retreat" then
		if intentChanged or not mem.SurvHTNPlan or mem.SurvHTNPlan.name ~= "kite_and_fire" then
			HTN.Start(mem, "kite_and_fire", now)
		end
		if mem.SurvHTNPlan and mem.SurvHTNPlan.step == "retreat_safe" and nearestEnemyDist > 300 then
			HTN.Advance(mem, now) -- 撤至安全区转集结防守
		end
		if not mem.NextNodeOrNil or (mem.lastEscapePath or 0) < now - 1.5 then
			mem.lastEscapePath = now
			local usedPath = false
			if nav and nav.GetNearestNode then
				local startNode = nav.GetNearestNode(botPos)
				if startNode then
					local escapePath = handler.FindEscapePath(bot, startNode, state.closerEnemies)
					if escapePath then
						mem.holdPathTime = now + 2.0
						bot:D3bot_SetPath(escapePath, false)
						usedPath = true
					end
				end
			end
			-- 纯 Recast 地图或死路兜底：向远离威胁的安全锚点风筝撤离
			if not usedPath then
				local safeAnchor = nil
				if wc then
					local cade = wc.FindNearestBarricade and wc.FindNearestBarricade(botPos, 1800) or nil
					if IsValid(cade) then
						safeAnchor = cade:GetPos()
					else
						local sig = wc.FindNearestSigil and wc.FindNearestSigil(botPos, true) or nil
						if IsValid(sig) then safeAnchor = sig:GetPos() end
					end
				end
				local retreatPt = SB.ComputeSafeRetreatPoint(botPos, state.closerEnemies, safeAnchor, gasList, 340)
				if retreatPt then
					mem.holdPathTime = now + 1.8
					bot:D3bot_SetPosTgtOrNil(retreatPt, 36)
				end
			end
		end
	else
		-- hold_defense: push to front-line barricades / real humans / sigils first!
		-- IMPORTANT: NEVER let ally spread (sox, soy) short-circuit front-line movement —
		-- otherwise bots spawned together at spawn jitter 36u forever and never advance.
		if mem.SurvHTNPlan and HTN.IsExpired(mem, now) then
			HTN.Abort(mem)
		end
		if not mem.holdPathTime or mem.holdPathTime < now then
			bot:D3bot_ResetTgt()
		end

		local gox, goy = SB.ComputeGasAvoidanceOffset(botPos, gasList, SB.GAS_AVOID_RADIUS)
		local sox, soy = SB.ComputeAllySpreadOffset(bot, humans)
		local inGasHazard = (gox * gox + goy * goy) > 400

		if inGasHazard and (mem.nextReposition or 0) < now then
			mem.nextReposition = now + 1.2
			bot:D3bot_SetPosTgtOrNil(Vector(botPos.x + gox + sox * 0.5, botPos.y + goy + soy * 0.5, botPos.z), 36)
			mem.holdPathTime = now + 2.0
		elseif IsValid(vol.CoverTarget) and coverPos and botPos:DistToSqr(coverPos) > 260 * 260
			and (mem.nextCoverMove or 0) < now then
			-- 协同掩护：靠近正在施救倒地队友的位置帮忙架枪
			mem.nextCoverMove = now + 1.8
			bot:D3bot_SetPosTgtOrNil(Vector(coverPos.x + sox * 0.8, coverPos.y + soy * 0.8, coverPos.z), 170)
			mem.holdPathTime = now + 3.0
		elseif not mem.NextNodeOrNil and ((mem.nextHumanPath or 0) < now or bot:WaterLevel() == 3) then
			local wave = (gm and gm.GetWave and gm:GetWave()) or 0
			mem.nextHumanPath = now + ((wave <= 1) and (2.2 + math.random() * 1.5) or (4.5 + math.random() * 4.0))
			local defended = false

			-- 优先级 A：多路障分布式防守（避免所有 Bot 堆叠在单个路障后）
			if wc then
				local zSpawns = wc.GetZombieSpawns and wc.GetZombieSpawns() or {}
				local cades = wc.GetBarricades and wc.GetBarricades() or nil
				local chosenCade = (cades and #cades > 0)
					and SB.PickDefenseBarricade(bot, botPos, cades, humans, state.enemies, 6000, vol.DefenseCade)
					or (wc.FindNearestBarricade and wc.FindNearestBarricade(botPos, 6000) or nil)
				if IsValid(chosenCade) then
					vol.DefenseCade = chosenCade
					local cp = chosenCade:GetPos()
					local anchor = SB.ComputeSafeBarricadeSpot(cp, nearestEnemyPos, 110)
					if anchor and D3bot.SurvivorTactics ~= false then
						-- 评估路障后方 3 点弧形候选点，执行真实墙体穿模与视线检测（复用临时向量避免分配）
						if not scratchCand2 then
							scratchCand2 = Vector(0, 0, 0)
							scratchCand3 = Vector(0, 0, 0)
							scratchLosStart = Vector(0, 0, 0)
							scratchCandEye = Vector(0, 0, 0)
							scratchPullback = Vector(0, 0, 0)
							scratchBestCand = Vector(0, 0, 0)
						end
						local dx, dy = anchor.x - cp.x, anchor.y - cp.y
						scratchCand2.x, scratchCand2.y, scratchCand2.z = anchor.x - dy * 0.65, anchor.y + dx * 0.65, anchor.z
						scratchCand3.x, scratchCand3.y, scratchCand3.z = anchor.x + dy * 0.65, anchor.y - dx * 0.65, anchor.z
						scratchCandidates[1] = anchor
						scratchCandidates[2] = scratchCand2
						scratchCandidates[3] = scratchCand3
						local bestCand, bestCandScore = nil, -math.huge
						scratchLosStart.x, scratchLosStart.y, scratchLosStart.z = cp.x, cp.y, cp.z + 36
						scratchLosTrace.start = scratchLosStart
						scratchLosTrace.endpos = scratchCandEye
						scratchLosTrace.mask = MASK_SOLID_BRUSHONLY
						for ci = 1, 3 do
							local c = scratchCandidates[ci]
							local hasLOS = true
							local skipSolid = false
							if util and util.TraceLine then
								scratchCandEye.x, scratchCandEye.y, scratchCandEye.z = c.x, c.y, c.z + 36
								local tr = util.TraceLine(scratchLosTrace)
								if tr.AllSolid or tr.StartSolid then
									-- 候选点位于实体刷子几何内部，直接跳过
									skipSolid = true
								elseif tr.Hit then
									hasLOS = false
									if tr.HitPos then
										-- 沿命中法线将候选点拉出墙体
										scratchPullback.x = tr.HitPos.x + (tr.HitNormal and tr.HitNormal.x * 24 or 0)
										scratchPullback.y = tr.HitPos.y + (tr.HitNormal and tr.HitNormal.y * 24 or 0)
										scratchPullback.z = c.z
										c = scratchPullback
									end
								end
							end
							if not skipSolid then
								local sc = SB.ScoreDefenseSpot(c, cp, nearestEnemyPos, gasList, zSpawns, hasLOS)
								if sc > bestCandScore then
									bestCandScore = sc
									scratchBestCand.x, scratchBestCand.y, scratchBestCand.z = c.x, c.y, c.z
									bestCand = scratchBestCand
								end
							end
						end
						anchor = bestCand or anchor
					end
					if anchor and botPos:DistToSqr(anchor) > 160 * 160 then
						bot:D3bot_SetPosTgtOrNil(Vector(anchor.x + sox * 0.6, anchor.y + soy * 0.6, anchor.z), 90)
						mem.holdPathTime = now + 8
						defended = true
					end
				end
			end

			-- Priority B: Companion follow real human players immediately (especially at round start / before cades exist)
			if not defended and #realHumans > 0 then
				local closestH, bestD2 = nil, math.huge
				for i = 1, #realHumans do
					local h = realHumans[i]
					local d2 = botPos:DistToSqr(h:GetPos())
					if d2 < bestD2 then
						bestD2 = d2
						closestH = h
					end
				end
				if IsValid(closestH) and bestD2 > 220 * 220 then
					local hpPos = closestH:GetPos()
					bot:D3bot_SetPosTgtOrNil(Vector(hpPos.x + sox * 0.8, hpPos.y + soy * 0.8, hpPos.z), 120)
					mem.holdPathTime = now + 6
					defended = true
				end
			end

			-- Priority C: Uncorrupted sigil
			if not defended and wc then
				local nearestSigil, sigilDistSqr = wc.FindNearestSigil(botPos, true)
				if IsValid(nearestSigil) and sigilDistSqr > 280 * 280 then
					local sp = nearestSigil:GetPos()
					bot:D3bot_SetPosTgtOrNil(Vector(sp.x + sox * 0.5, sp.y + soy * 0.5, sp.z), 150)
					mem.holdPathTime = now + 8
					defended = true
				end
			end

			-- Priority D: Survivor-populated nav nodes
			if not defended and nav and nav.GetNearestNode then
				local startNode = nav.GetNearestNode(botPos)
				if startNode then
					local path = handler.FindPathToHuman(startNode)
					if path then
						mem.holdPathTime = now + 10
						bot:D3bot_SetPath(path, false)
					end
				end
			end

			-- Priority E: Only apply gentle spread nudge when already settled at the front line
			if not defended and (sox * sox + soy * soy) > 1600 and (mem.nextReposition or 0) < now then
				mem.nextReposition = now + 2.5
				bot:D3bot_SetPosTgtOrNil(Vector(botPos.x + sox, botPos.y + soy, botPos.z), 36)
				mem.holdPathTime = now + 2.0
			end
		end
	end

	return true
end

function SB.ResetState()
	SB._RolesByBot = {}
	SB._LastRoleAssignAt = -1
	SB._RescueClaims = {}
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_SurvivorBrain_"
	hook.Add("PreRestartRound", hookPrefix .. "Reset", function()
		SB.ResetState()
	end)
end
