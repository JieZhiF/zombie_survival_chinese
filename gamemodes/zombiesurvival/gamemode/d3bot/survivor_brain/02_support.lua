--[[
    幸存者决策脑子模块 02：威胁评分、协同救援/自救、医疗与保守工兵维修

    游戏内位置：由 `d3bot/sv_survivor_brain.lua` 按固定顺序装载
    文件位置：
        本文件    d3bot/survivor_brain/02_support.lua    威胁评分、倒地救援/自救、治疗与维修目标筛选
        关联      d3bot/sv_survivor_brain.lua            门面与子模块装载器
                  d3bot/survivor_brain/01_roles_htn.lua  共享内部工具与角色常量
    常改：
        威胁目标评分    SB.ScoreEnemyTarget     威胁评分区，L36
        协同倒地救援    SB.EvaluateRescue       救援与自救区，L97
        维修目标筛选    SB.FindRepairTarget     医疗与维修区，L396
    区域：
        1 威胁目标评分  2 协同倒地救援与自救  3 医疗目标与保守工兵维修
]]

local SB = D3bot.SurvivorBrain
local _I = SB._Internal
local clamp01 = _I.clamp01
local botKey = _I.botKey
local getMedkitAmmo = SB.GetMedkitAmmo
local mathMax = math.max
local mathSqrt = math.sqrt

-- 4. Threat-Scored Target Selection
--------------------------------------------------------------------------------

---Score an enemy target for practical survivor prioritization.
---Higher score = higher priority.
---@param botPos Vector
---@param enemy Player
---@param dist number
---@param canShoot boolean
---@param downedAllyPos Vector|nil
---@return number score
function SB.ScoreEnemyTarget(botPos, enemy, dist, canShoot, downedAllyPos)
	local score = 100 / (1 + mathMax(0, dist) / 380)

	if canShoot then
		score = score + 55
	else
		score = score * 0.35
	end

	-- Urgent close threat
	if dist <= 260 then
		score = score + 90
	elseif dist <= 450 then
		score = score + 30
	end

	-- Low-HP finish bonus
	local hp = enemy.Health and enemy:Health() or 100
	local maxHp = enemy.GetMaxHealth and enemy:GetMaxHealth() or 100
	if maxHp > 0 and hp > 0 then
		local frac = hp / maxHp
		if frac < 0.35 then
			score = score + 28
		end
	end

	-- Threatening a downed teammate being rescued
	if downedAllyPos and enemy.GetPos then
		local ed2 = enemy:GetPos():DistToSqr(downedAllyPos)
		if ed2 <= 280 * 280 then
			score = score + 55
		end
	end

	-- High-priority zombie archetypes (Boss, ranged spitter, pouncer)
	local ct = D3bot.ClassTraits
	if ct and ct.GetBotClassInfo then
		local info = ct.GetBotClassInfo(enemy)
		if info then
			if info.Boss then
				score = score + 35
			elseif info.Traits and (info.Traits.poison_spit or info.Traits.pounce or info.Traits.pukepus_vomit) then
				score = score + 25
			end
		end
	elseif enemy.GetZombieClassTable then
		local zcls = enemy:GetZombieClassTable()
		if zcls and zcls.Boss then
			score = score + 35
		end
	end

	return score
end

--------------------------------------------------------------------------------
-- 5. Cooperative Downed Rescue (1 rescuer + squad cover + safe abort)
--------------------------------------------------------------------------------

---Evaluate whether `bot` should rescue a downed teammate or provide cover fire.
---Returns: role ("rescue" | "cover" | "none"), downedTarget
function SB.EvaluateRescue(bot, dangerousCount, hpFrac, downedHumans, survBots, handler)
	if not IsValid(bot) or not downedHumans or #downedHumans == 0 then
		return "none", nil
	end

	-- Safety gate: never commit to reviving when critically wounded or swarmed at point blank
	local botPos = bot:GetPos()
	local myKey = botKey(bot)

	-- Clear stale claims
	for dk, rescuer in pairs(SB._RescueClaims) do
		if not IsValid(rescuer) or (rescuer.Alive and not rescuer:Alive()) then
			SB._RescueClaims[dk] = nil
		end
	end

	local dir = D3bot.Director
	local bestRescue = nil
	local bestCover = nil
	local bestRescueDistSqr = SB.RESCUE_SEARCH_DIST * SB.RESCUE_SEARCH_DIST
	local bestCoverDistSqr = 700 * 700

	for i = 1, #downedHumans do
		local downed = downedHumans[i]
		if IsValid(downed) and downed ~= bot then
			local dPos = (dir and dir.GetDownedPos and dir.GetDownedPos(downed)) or downed:GetPos()
			local d2 = botPos:DistToSqr(dPos)
			local dk = botKey(downed)

			local existingRescuer = (ZSDowned and ZSDowned.GetRescuer and ZSDowned.GetRescuer(downed)) or SB._RescueClaims[dk]
			if IsValid(existingRescuer) and existingRescuer ~= bot then
				-- Someone else is already rescuing this ally -> offer cover fire if nearby
				if d2 <= bestCoverDistSqr then
					bestCoverDistSqr = d2
					bestCover = downed
				end
			elseif d2 <= bestRescueDistSqr then
				-- Eligible if healthy enough and not swarmed point-blank
				if hpFrac >= SB.RESCUE_ABORT_HP_FRAC and (dangerousCount or 0) == 0 then
					-- Deterministic election among nearby healthy survivor bots:
					-- Medic preferred, otherwise closest bot
					local isBetter = true
					if survBots and #survBots > 1 then
						local myRole = SB.GetBotRole(bot)
						local myScore = d2 * (myRole == SB.ROLES.MEDIC and 0.65 or 1.0)
						for j = 1, #survBots do
							local other = survBots[j]
							if other ~= bot and IsValid(other) and other.Alive and other:Alive() then
								local oHp = other.Health and other:Health() or 100
								local oMax = other.GetMaxHealth and other:GetMaxHealth() or 100
								if oMax > 0 and (oHp / oMax) >= SB.RESCUE_ABORT_HP_FRAC then
									local oD2 = other:GetPos():DistToSqr(dPos)
									local oRole = SB.GetBotRole(other)
									local oScore = oD2 * (oRole == SB.ROLES.MEDIC and 0.65 or 1.0)
									if oScore < myScore * 0.90 then
										isBetter = false
										break
									end
								end
							end
						end
					end

					if isBetter then
						bestRescueDistSqr = d2
						bestRescue = downed
						SB._RescueClaims[dk] = bot
					elseif d2 <= bestCoverDistSqr then
						bestCoverDistSqr = d2
						bestCover = downed
					end
				elseif d2 <= bestCoverDistSqr then
					-- Too wounded or immediate danger: fight/cover instead of dying mid-revive
					bestCoverDistSqr = d2
					bestCover = downed
				end
			end
		end
	end

	if IsValid(bestRescue) then
		local bestKey = botKey(bestRescue)
		for dk, rescuer in pairs(SB._RescueClaims) do
			if rescuer == bot and dk ~= bestKey then
				SB._RescueClaims[dk] = nil
			end
		end
		return "rescue", bestRescue
	end

	-- Release any stale claim held by this bot
	for dk, rescuer in pairs(SB._RescueClaims) do
		if rescuer == bot then
			SB._RescueClaims[dk] = nil
		end
	end

	if IsValid(bestCover) then
		return "cover", bestCover
	end
	return "none", nil
end

---判断持有 `ZSSelfRevives > 0` 的倒地幸存者 Bot 当前是否应自救：无队友施救且出血危急（<=35%）或 650u 内无健康队友且威胁 <= 1。
---@param bot Player
---@param downedHpFrac number
---@param hasActiveRescuer boolean
---@param nearbyHealthyAllies integer
---@param nearbyDangerEnemies integer
---@return boolean
function SB.ShouldSelfRevive(bot, downedHpFrac, hasActiveRescuer, nearbyHealthyAllies, nearbyDangerEnemies)
	if not IsValid(bot) then return false end
	if (bot.ZSSelfRevives or 0) <= 0 then return false end
	if hasActiveRescuer then return false end
	local frac = clamp01(downedHpFrac or 1)
	if frac <= 0.35 then
		return true
	end
	if (nearbyHealthyAllies or 0) <= 0 and (nearbyDangerEnemies or 0) <= 1 then
		return true
	end
	return false
end

---为倒地人类 Bot 尝试合法的 PvE 自救（`ZSDowned.SelfRevive`）。
---@param bot Player
---@param now number|nil
---@return boolean revived
function SB.TryBotSelfRevive(bot, now)
	if not IsValid(bot) then return false end
	if not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot) and ZSDowned.SelfRevive) then
		return false
	end
	if (bot.ZSSelfRevives or 0) <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	local mem = bot.D3bot_Mem
	if mem and (mem._NextSelfReviveCheck or 0) > now then
		return false
	end
	if mem then
		mem._NextSelfReviveCheck = now + 0.6
	end

	local rescuer = ZSDowned.GetRescuer and ZSDowned.GetRescuer(bot) or nil
	local hasRescuer = IsValid(rescuer)
	local dHp = ZSDowned.GetHealth and ZSDowned.GetHealth(bot) or 0
	local dMax = ZSDowned.GetHealthMax and ZSDowned.GetHealthMax(bot) or 1
	local hpFrac = (dMax > 0) and (dHp / dMax) or 1

	local botPos = (ZSDowned.GetDownedPos and ZSDowned.GetDownedPos(bot)) or bot:GetPos()
	local wc = D3bot.WorldCache
	local humans = wc and wc.GetHumans and wc.GetHumans() or {}
	local nearbyAllies = 0
	for i = 1, #humans do
		local h = humans[i]
		if IsValid(h) and h ~= bot and h.Alive and h:Alive()
			and not (ZSDowned.IsDowned and ZSDowned.IsDowned(h)) then
			local hMax = h.GetMaxHealth and h:GetMaxHealth() or 100
			local hHp = h.Health and h:Health() or hMax
			if hMax > 0 and (hHp / hMax) >= SB.RESCUE_ABORT_HP_FRAC
				and botPos:DistToSqr(h:GetPos()) <= 650 * 650 then
				nearbyAllies = nearbyAllies + 1
			end
		end
	end

	local undead = wc and wc.GetUndead and wc.GetUndead() or {}
	local nearbyDanger = 0
	for i = 1, #undead do
		local z = undead[i]
		if IsValid(z) and z.Alive and z:Alive()
			and botPos:DistToSqr(z:GetPos()) <= 200 * 200 then
			nearbyDanger = nearbyDanger + 1
		end
	end

	if SB.ShouldSelfRevive(bot, hpFrac, hasRescuer, nearbyAllies, nearbyDanger) then
		ZSDowned.SelfRevive(bot)
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- 6. Medic & Conservative Engineer Target Finders
--------------------------------------------------------------------------------

---检查医疗包是否有电且已过 ZS 充能冷却（`GetNextCharge` / `NextMedKitUse`）。
---@param bot Player
---@param medkit Entity
---@param now number|nil
---@return boolean
function SB.IsMedkitReady(bot, medkit, now)
	if not IsValid(bot) or not IsValid(medkit) then return false end
	if getMedkitAmmo(bot, medkit) <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	if medkit.GetNextCharge and (medkit:GetNextCharge() or 0) > now then
		return false
	end
	if (bot.NextMedKitUse or 0) > now then
		return false
	end
	return true
end

---查找需要医疗包治疗的受伤队友（无电量或冷却中时不抢占）。
function SB.FindHealTarget(bot, medkit, humans)
	if not IsValid(bot) or not IsValid(medkit) then return nil, false end
	if not SB.IsMedkitReady(bot, medkit) then return nil, false end

	local maxHp = bot.GetMaxHealth and bot:GetMaxHealth() or 100
	local hp = bot.Health and bot:Health() or maxHp
	local selfFrac = (maxHp > 0) and (hp / maxHp) or 1
	local canSelfHeal = true
	if hook and hook.Call and gamemode and gamemode.Call then
		local allowed = gamemode.Call("PlayerCanBeHealed", bot)
		if allowed == false then canSelfHeal = false end
	end

	-- Self-heal if significantly injured
	if canSelfHeal and selfFrac <= SB.SELF_HEAL_THRESHOLD then
		return bot, true
	end

	if not humans or #humans == 0 then return nil, false end
	local botPos = bot:GetPos()
	local bestAlly, bestScore = nil, -1
	local maxDistSqr = SB.ALLY_HEAL_SEARCH_DIST * SB.ALLY_HEAL_SEARCH_DIST

	for i = 1, #humans do
		local ally = humans[i]
		if IsValid(ally) and ally ~= bot and ally.Alive and ally:Alive()
			and not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(ally)) then
			local aMax = ally.GetMaxHealth and ally:GetMaxHealth() or 100
			local aHp = ally.Health and ally:Health() or aMax
			if aMax > 0 and aHp < aMax then
				local aFrac = aHp / aMax
				if aFrac <= SB.ALLY_HEAL_THRESHOLD then
					local d2 = botPos:DistToSqr(ally:GetPos())
					if d2 <= maxDistSqr then
						local allowed = true
						if gamemode and gamemode.Call then
							local ok = gamemode.Call("PlayerCanBeHealed", ally)
							if ok == false then allowed = false end
						end
						if allowed then
							local score = (1 - aFrac) * 100 - mathSqrt(d2) * 0.04
							-- Slight priority for real human players
							if ally.IsBot and not ally:IsBot() then
								score = score + 18
							end
							if score > bestScore then
								bestScore = score
								bestAlly = ally
							end
						end
					end
				end
			end
		end
	end

	return bestAlly, false
end

---为单个可维修候选实体评分（综合血量比例、危急加成与距离衰减）。
---保留平铺参数以保持热路径零表分配（内部 local，仅在本文件调用 2 次）。
---@param botPos Vector
---@param ent Entity|nil
---@param cur number
---@param maxH number
---@param bonus number
---@param maxDistSqr number
---@param now number
---@param unreach table|nil
---@return number|nil
local function scoreRepairCandidate(botPos, ent, cur, maxH, bonus, maxDistSqr, now, unreach)
	if not IsValid(ent) then return nil end
	if unreach and (unreach[ent] or 0) > now then return nil end
	if maxH <= 0 or cur <= 0 or cur >= maxH then return nil end
	local nearPt = ent.NearestPoint and ent:NearestPoint(botPos) or ent:GetPos()
	local d2 = botPos:DistToSqr(nearPt)
	if d2 > maxDistSqr then return nil end
	local hpFrac = cur / maxH
	local dmgFrac = 1 - hpFrac
	local criticalBonus = 0
	if hpFrac < 0.15 then
		criticalBonus = 65
	elseif hpFrac < 0.35 then
		criticalBonus = 35
	end
	return dmgFrac * 100 + criticalBonus - mathSqrt(d2) * 0.04 + bonus
end

---Find damaged existing barricade (hammer) or deployable (wrench).
---CONSERVATIVE ENGINEER: repair-only, NEVER nails new props over player bases!
---@param bot Player
---@return Entity|nil ent
---@return Entity|nil tool
function SB.FindRepairTarget(bot)
	if not IsValid(bot) then return nil, nil end
	local wc = D3bot.WorldCache
	if not wc then return nil, nil end

	local botPos = bot:GetPos()
	local now = CurTime and CurTime() or 0
	local maxDistSqr = SB.REPAIR_SEARCH_DIST * SB.REPAIR_SEARCH_DIST
	local mem = bot.D3bot_Mem
	local unreach = mem and mem.Volatile and mem.Volatile.UnreachableRepair or nil

	local bestEnt, bestTool, bestScore = nil, nil, -1

	-- 1. Damaged nailed barricades (requires hammer)
	local hammer = SB.GetHammer(bot)
	if IsValid(hammer) then
		local cades = wc.GetBarricades and wc.GetBarricades() or {}
		for i = 1, #cades do
			local cade = cades[i]
			if IsValid(cade) and cade.GetBarricadeHealth and cade.GetMaxBarricadeHealth and cade.GetBarricadeRepairs
				and (cade:GetBarricadeRepairs() or 0) > 0.01 then
				local score = scoreRepairCandidate(
					botPos, cade, cade:GetBarricadeHealth() or 0, cade:GetMaxBarricadeHealth() or 0,
					10, maxDistSqr, now, unreach
				)
				if score and score > bestScore then
					bestScore = score
					bestEnt = cade
					bestTool = hammer
				end
			end
		end
	end

	-- 2. Damaged deployables (requires wrench, respects ZS 4s post-damage cooldown)
	local wrench = SB.GetWrench(bot)
	if IsValid(wrench) then
		local deps = wc.GetDeployables and wc.GetDeployables() or {}
		for i = 1, #deps do
			local dep = deps[i]
			if IsValid(dep) and dep.GetObjectHealth and dep.GetMaxObjectHealth
				and not (dep.m_LastDamaged and (now < dep.m_LastDamaged + 4)) then
				local score = scoreRepairCandidate(
					botPos, dep, dep:GetObjectHealth() or 0, dep:GetMaxObjectHealth() or 0,
					0, maxDistSqr, now, unreach
				)
				if score and score > bestScore then
					bestScore = score
					bestEnt = dep
					bestTool = wrench
				end
			end
		end
	end

	return bestEnt, bestTool
end

--------------------------------------------------------------------------------
