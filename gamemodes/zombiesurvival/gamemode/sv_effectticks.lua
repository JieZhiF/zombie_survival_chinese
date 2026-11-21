-- ============================================================================
-- sv_effectticks.lua — 每秒玩家效果 tick interface（工单 23）
-- ============================================================================
-- 每秒结算的技能/饰品效果（回复类、护甲类、自动换弹、储藏、AFK 广播等）不再是
-- 主循环里的内联触发：每个效果是一个注册项「条件(Scope/Condition) + 间隔(Interval)
-- + 动作(Action)」，由本 module 的 Tick 统一调度；效果状态归注册项独占，
-- 主循环（GM:ThinkPerSecond）只剩节拍 + 一次 Run。
--
-- interface（调用方只需要知道这些）：
--   ZSEffectTicks.New()             新建隔离调度器（纯逻辑测试用，互不污染）
--   ZSEffectTicks.Default           游戏实例（文件尾部的注册项清单）
--   inst:Register(def)              注册效果：
--       def.ID          标识（调试/测试用）
--       def.Interval    触发冷却/秒（可选；缺省 = 每 tick 都可触发）
--       def.NextField   冷却计时的存储字段名（可选；见下方「状态归属」）
--       def.Scope       玩家筛选（gm, pl, time）→ bool（可选）
--       def.Condition   生效条件（gm, pl, time, state）→ bool（可选）
--       def.Action      动作（gm, pl, time, state）
--   inst:Run(gm, time, players)     跑一次 tick（按注册顺序 × 玩家逐项调度）
--
-- 状态归属（工单验收「注册项各自持有私有状态」）：
--   * 注册项私有：def.States[pl]（弱键表，玩家离开即回收）——调度器冷却计时的
--     默认落点（state.next）与效果自用记号（如 afk-state 的 state.afk）都住这里，
--     主循环与注册项之间没有任何共享裸字段。
--   * 跨系统缝（声明即独占）：少数计时/记号被出生重置（init.lua PlayerInitialSpawnRound）、
--     受伤推后（obj_player_extend_sv）、换枪触发（GM:PlayerSwitchWeapon）、补给箱
--     （meta:Resupply）等外部系统共同维护，必须留在 pl 字段上 —— 注册项用
--     NextField 声明它独占的冷却字段（如 "NextRegenerate"），外部写入照旧生效。
--
-- 行为基线（与归一前逐条一致）：
--   * 触发间隔、生效条件、数值全部原样（6/12/8 秒冷却、br 相同折算、同文案同网络消息）。
--   * 冷却只在真正触发时推进（条件不满足不消耗冷却）——与原实现一致。
--   * 唯一结构性差异：原实现是「玩家外循环 × 内联效果」，现在是「注册顺序 × 玩家」。
--     同一玩家的效果相对顺序不变；跨玩家的交错顺序不影响任何可观察行为
--     （网络消息按每个接收者保持原有先后，广播类仍是最后一步）。
--
-- 纯逻辑测试：tools/gmod-test/pure-logic/test_effectticks.lua（假玩家直跑，
-- 钉死间隔/条件/私有状态/注册顺序；含游戏注册项清单断言防漂移）。
-- ============================================================================

ZSEffectTicks = {}
ZSEffectTicks.__index = ZSEffectTicks

function ZSEffectTicks.New()
	return setmetatable({ Entries = {} }, ZSEffectTicks)
end

function ZSEffectTicks:Register(def)
	-- 注册项私有状态（弱键：玩家实体可回收）；重复注册保留既有状态
	def.States = def.States or setmetatable({}, { __mode = "k" })
	self.Entries[#self.Entries + 1] = def
end

-- 冷却就绪判定：Interval 缺省 = 每 tick 可触发
local function NextReady(def, pl, state, time)
	if not def.Interval then return true end

	local nextat
	if def.NextField then
		nextat = pl[def.NextField] or 0
	else
		nextat = state.next or 0
	end
	return time >= nextat
end

-- 冷却推进（只在真正触发后调用 —— 条件不满足不消耗冷却）
local function SetNext(def, pl, state, time)
	local nextat = time + def.Interval
	if def.NextField then
		pl[def.NextField] = nextat
	else
		state.next = nextat
	end
end

-- 一次 tick：按注册顺序 × 玩家逐项调度
function ZSEffectTicks:Run(gm, time, players)
	local entries = self.Entries

	for _, def in ipairs(entries) do
		local states = def.States

		for _, pl in pairs(players) do
			local state = states[pl]
			if not state then
				state = {}
				states[pl] = state
			end

			if (not def.Scope or def.Scope(gm, pl, time))
			and (not def.Condition or def.Condition(gm, pl, time, state))
			and NextReady(def, pl, state, time) then
				def.Action(gm, pl, time, state)
				if def.Interval then
					SetNext(def, pl, state, time)
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- 游戏注册项（顺序 = 原 ThinkPerSecond 的执行顺序，顺序是 module 内部知识）
-- ---------------------------------------------------------------------------
ZSEffectTicks.Default = ZSEffectTicks.New()

-- 人类且存活（回复/护甲/换弹/储藏类效果的公共筛选）
local function HumanAlive(gm, pl, time)
	return pl:Team() == TEAM_HUMAN and pl:Alive()
end

-- zs_afk_time 当前值（AFK 两类效果共用）
local function AFKTime()
	return GetConVar("zs_afk_time"):GetFloat()
end

-- 虚血/治疗上限折算（SKILL_D_FRAIL 减疗惩罚）
local function HealMax(pl)
	return pl:IsSkillActive(SKILL_D_FRAIL) and math.floor(pl:GetMaxHealth() * 0.25) or pl:GetMaxHealth()
end

local Default_Register = function(def) ZSEffectTicks.Default:Register(def) end

-- 1) AFK 检测：跟踪存活玩家（排除 bot）的位置移动；首次跟踪初始化计时起点
Default_Register{
	ID = "afk-track",
	Condition = function(gm, pl, time, state)
		return AFKTime() > 0 and pl:Alive() and not pl:IsBot()
	end,
	Action = function(gm, pl, time, state)
		local plpos = pl:GetPos()
		if pl.LastAFKPosition and (pl.LastAFKPosition.x ~= plpos.x or pl.LastAFKPosition.y ~= plpos.y or pl.LastAFKPosition.z ~= plpos.z) then
			pl.LastNotAFK = time
		elseif not pl.LastNotAFK then
			pl.LastNotAFK = time
		end
		pl.LastAFKPosition = plpos
	end,
}

-- 2) 溺水：水下 3 级给 drown 状态
Default_Register{
	ID = "drown",
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		return pl:WaterLevel() >= 3 and not (pl.status_drown and pl.status_drown:IsValid())
	end,
	Action = function(gm, pl, time, state)
		pl:GiveStatus("drown")
	end,
}

-- 3) 技能回复（SKILL_REGENERATOR）：6 秒 +1 血，治疗线 60% 上限
Default_Register{
	ID = "regenerator",
	Interval = 6,
	NextField = "NextRegenerate", -- 冷却缝：出生重置清零（init.lua）
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		return pl:IsSkillActive(SKILL_REGENERATOR) and pl:Health() < math.min(HealMax(pl), pl:GetMaxHealth() * 0.6)
	end,
	Action = function(gm, pl, time, state)
		pl:SetHealth(math.min(HealMax(pl), pl:Health() + 1))
	end,
}

-- 4) 饰品回复（regenimplant）：12 秒 +1 血
Default_Register{
	ID = "regenimplant",
	Interval = 12,
	NextField = "NextRegenTrinket", -- 冷却缝：受伤推后 +12（obj_player_extend_sv）/ 出生重置清零
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		return pl:HasTrinket("regenimplant") and pl:Health() < HealMax(pl)
	end,
	Action = function(gm, pl, time, state)
		pl:SetHealth(math.min(HealMax(pl), pl:Health() + 1))
	end,
}

-- 5) 血甲回复（SKILL_BLOODARMOR）：8 秒 +1 血甲（受增益倍率）
Default_Register{
	ID = "bloodarmor",
	Interval = 8,
	NextField = "NextBloodArmorRegen", -- 冷却缝：受伤推后 +5（obj_player_extend_sv）/ 出生重置清零
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		return pl:IsSkillActive(SKILL_BLOODARMOR) and pl.MaxBloodArmor > 0 and pl:GetBloodArmor() < pl.MaxBloodArmor
	end,
	Action = function(gm, pl, time, state)
		pl:SetBloodArmor(math.min(pl.MaxBloodArmor, pl:GetBloodArmor() + (1 * pl.BloodarmorGainMul)))
	end,
}

-- 6) 血之强心（SKILL_CARDIOTONIC）：冲刺烧血甲，烧干触发血之释放流血，没血甲则失速
Default_Register{
	ID = "cardiotonic",
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		return pl:KeyDown(IN_SPEED) and pl:GetVelocity() ~= vector_origin and pl:IsSkillActive(SKILL_CARDIOTONIC)
	end,
	Action = function(gm, pl, time, state)
		if pl:GetBloodArmor() > 0 then
			pl:SetBloodArmor(pl:GetBloodArmor() - 1)
			if pl:GetBloodArmor() == 0 and pl:IsSkillActive(SKILL_BLOODLETTER) then
				local bleed = pl:GiveStatus("bleed")
				if bleed and bleed:IsValid() then
					bleed:AddDamage(5)
					bleed.Damager = pl
				end
			end
		else
			pl:ResetSpeed()
		end
	end,
}

-- 7) 晚购提示（SKILL_D_LATEBUYER）：过半程后提示一次（每条命一次）
Default_Register{
	ID = "latebuyer",
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		if not (pl:IsSkillActive(SKILL_D_LATEBUYER) and not pl.LateBuyerMessage) then return false end

		local midwave = gm:GetWave() < gm:GetNumberOfWaves() / 2 or gm:GetWave() == gm:GetNumberOfWaves() / 2 and gm:GetWaveActive() and time < gm:GetWaveEnd() - (gm:GetWaveEnd() - gm:GetWaveStart()) / 2
		return not midwave
	end,
	Action = function(gm, pl, time, state)
		pl:CenterNotify(COLOR_CYAN, translate.ClientGet(pl, "late_buyer_finished"))
		pl:SendLua("surface.PlaySound(\"buttons/button5.wav\")")
		pl.LateBuyerMessage = true -- 缝：出生重置清 nil（init.lua）
	end,
}

-- 8) 饰品充能推进（具体冷却在 meta:CheckTrinketRecharges 内）
Default_Register{
	ID = "trinketrecharge",
	Scope = HumanAlive,
	Action = function(gm, pl, time, state)
		pl:CheckTrinketRecharges()
	end,
}

-- 9) 自动换弹（autoreload 饰品）：换枪 3.95 秒后补满弹匣
Default_Register{
	ID = "autoreload",
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		-- 缝：GM:PlayerSwitchWeapon 写 OldWeaponToReload / NextAutomatedReload
		return pl:HasTrinket("autoreload") and pl.OldWeaponToReload and time > (pl.NextAutomatedReload or 0)
	end,
	Action = function(gm, pl, time, state)
		local mywep = pl.OldWeaponToReload
		if mywep and mywep:IsValid() and mywep.FinishReload then
			local max1 = mywep:GetPrimaryClipSize()

			if max1 > 0 then
				local ammotype = mywep:GetPrimaryAmmoType()
				local spare = pl:GetAmmoCount(ammotype)
				local current = mywep:Clip1()
				local needed = max1 - current

				needed = math.min(spare, needed)

				mywep:SetClip1(current + needed)
				pl:RemoveAmmo(needed, ammotype)
			end
		end

		pl.NextAutomatedReload = math.huge
		pl.OldWeaponToReload = nil
	end,
}

-- 10) 储藏补给（SKILL_STOWAGE）：按冷却攒补给次数（STOCKPILE 加速攒）
Default_Register{
	ID = "stowage",
	Scope = HumanAlive,
	Condition = function(gm, pl, time, state)
		-- 缝：meta:Resupply / 客户端 HUD 共用 NextResupplyUse / StowageCaches
		return pl:IsSkillActive(SKILL_STOWAGE) and gm:GetWave() > 0 and time > (pl.NextResupplyUse or 0)
	end,
	Action = function(gm, pl, time, state)
		local stockpiling = pl:IsSkillActive(SKILL_STOCKPILE)

		pl.NextResupplyUse = time + gm.ResupplyBoxCooldown * (pl.ResupplyDelayMul or 1) * (stockpiling and 2.12 or 1)
		pl.StowageCaches = (pl.StowageCaches or 0) + (stockpiling and 2 or 1)

		net.Start(NET_MSG.NEXTRESUPPLYUSE)
			net.WriteFloat(pl.NextResupplyUse)
		net.Send(pl)

		net.Start(NET_MSG.STOWAGECACHES)
			net.WriteInt(pl.StowageCaches, 8)
		net.Send(pl)
	end,
}

-- 11) 死亡阶段酸雨：全人类每秒 15 点酸伤（原实现不查存活）
Default_Register{
	ID = "escape-acid",
	Condition = function(gm, pl, time, state)
		return gm:GetEscapeStage() == ESCAPESTAGE_DEATH and pl:Team() == TEAM_HUMAN
	end,
	Action = function(gm, pl, time, state)
		pl:TakeSpecialDamage(15, DMG_ACID)
	end,
}

-- 12) AFK 状态同步（TAB 记分板；状态变化才广播）——state.afk 是本注册项私有记号
Default_Register{
	ID = "afk-state",
	Condition = function(gm, pl, time, state)
		local afktime = AFKTime()
		local afk = afktime > 0 and pl:Alive() and not pl:IsBot() and pl.LastNotAFK and (time - pl.LastNotAFK >= afktime) or false
		state.afk = afk
		return pl.ZSAFKSent ~= afk
	end,
	Action = function(gm, pl, time, state)
		pl.ZSAFKSent = state.afk -- 缝：boss 候选排除等读取（init.lua）
		net.Start(NET_MSG.AFK_STATE)
			net.WriteEntity(pl)
			net.WriteBool(state.afk)
		net.Broadcast()

		-- 变 AFK 时提醒玩家本人（移动可解除）
		if state.afk then
			pl:CenterNotify(COLOR_RED, translate.ClientGet(pl, "afk_notice"))
		end
	end,
}
