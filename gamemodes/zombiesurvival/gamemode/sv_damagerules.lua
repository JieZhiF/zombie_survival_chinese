-- ============================================================================
-- sv_damagerules.lua — 有序 damage-rule sequence + 薄 dispatcher（工单 10）
-- ============================================================================
-- 中央伤害处理（GM:EntityTakeDamage）退化为薄派发器：每条伤害策略是一个规则，
-- 有序规则 sequence 是本 module 的内部知识 —— 顺序即语义（与归一前逐条一致）：
--
--   派发段（elseif 链语义：命中即止，HANDLED 后跳过其余派发规则）：
--     1  ProjectilePhysicsCrush   投射物物理压伤修正（归零）
--     2  FreshHeldPropGuard       刚放手道具的保护窗口（人类误伤免疫）
--     3  BrokenPropTripleDamage   破防道具吃 3 倍伤害
--     4  ObjectDamagedTimestamp   世界物件受击时间戳（修理冷却用）
--     5  EntityProcessDamageForward  实体自定义伤害处理转发（血甲吸收等职业/状态减免）
--     6  Wave0PropProtection      波次 0 禁止炸道具
--     7  ExplosiveChainTeamKill   爆炸链队伤阻断 + LastDamagedBy 簿记
--     8  NailDamageForward        钉子转发（钉住的道具先伤钉）
--     9  FrozenPlayerDamageScale  完全冻结玩家的伤害倍率
--    10  ResolvePBAttacker        PB 伤害来源回溯（受害者是玩家时生效）
--    11  PlayerDamageScore        PvP 计分与统计上报（HANDLED）
--    12  WorldObjectHealthDispatch 世界物件受击（sv_objecthealth.lua，HANDLED/STOP）
--    13  ConstructionDisplayFlag  拆家/建筑伤害的飘字标记（HANDLED）
--   后置段（无论是否命中都执行，直到 STOP）：
--    14  HolderTautRelease        持有绷带松手
--    15  DamageNumberDispatch     伤害飘字 / 伤害数字会话收集
--
-- 裁决（verdict）：nil=CONTINUE 继续 / HANDLED 命中（跳过其余派发规则，进后置段）
--                 / STOP 中止（钩子立即返回，后置段不跑）。
--
-- interface（调用方只需要知道这些）：
--   ZSDamageRules.Run(gm, ent, dmginfo)  跑完整个 sequence（GM:EntityTakeDamage 薄委托）
--   ZSDamageRules.Rules                  有序规则表（顺序是 module 内部知识）
--   ZSDamageRules.HANDLED / ZSDamageRules.STOP  裁决常量
--
-- 纯逻辑测试：tools/gmod-test/pure-logic/test_damagerules.lua（假 dmginfo/ent 直跑，
-- 单规则可独立验证；含规则顺序断言，防止有人无意间改动生效顺序）。
-- ============================================================================

ZSDamageRules = {}

local CONTINUE = nil
local HANDLED = "handled"
local STOP = "stop"

ZSDamageRules.HANDLED = HANDLED
ZSDamageRules.STOP = STOP

ZSDamageRules.Rules = {
	-- -----------------------------------------------------------------------
	-- 派发段
	-- -----------------------------------------------------------------------
	{
		ID = "ProjectilePhysicsCrush",
		Run = function(ctx)
			local attacker, inflictor, dmginfo = ctx.attacker, ctx.inflictor, ctx.dmginfo

			if attacker == inflictor and attacker:IsProjectile() and dmginfo:GetDamageType() == DMG_CRUSH then -- Fixes projectiles doing physics-based damage.
				dmginfo:SetDamage(0)
				dmginfo:ScaleDamage(0)
				return STOP
			end
		end,
	},
	{
		ID = "FreshHeldPropGuard",
		Run = function(ctx)
			local attacker, ent, dmginfo = ctx.attacker, ctx.ent, ctx.dmginfo

			if ent.LastHeld and CurTime() < ent.LastHeld + 0.1 and attacker:IsPlayer() and attacker:Team() == TEAM_HUMAN then
				dmginfo:SetDamage(0)
				dmginfo:SetDamageType(0)
				dmginfo:ScaleDamage(0)
				dmginfo:SetDamageForce(vector_origin)
				return STOP
			end
		end,
	},
	{
		ID = "BrokenPropTripleDamage",
		Run = function(ctx)
			local attacker, ent, dmginfo = ctx.attacker, ctx.ent, ctx.dmginfo

			-- Props about to be broken props take 3x damage from anything except zombies
			if ent._BARRICADEBROKEN and not (attacker:IsPlayer() and attacker:Team() == TEAM_UNDEAD) then
				dmginfo:SetDamage(dmginfo:GetDamage() * 3)
			end
		end,
	},
	{
		ID = "ObjectDamagedTimestamp",
		Run = function(ctx)
			local attacker, ent = ctx.attacker, ctx.ent

			if ent.GetObjectHealth and not (attacker:IsPlayer() and attacker:Team() == TEAM_HUMAN) then
				ent.m_LastDamaged = CurTime()
			end
		end,
	},
	{
		ID = "EntityProcessDamageForward",
		Run = function(ctx)
			local ent, dmginfo = ctx.ent, ctx.dmginfo

			if ent.ProcessDamage and ent:ProcessDamage(dmginfo) then return STOP end

			-- ProcessDamage 允许改写伤害来源（如 PB 伤害回溯），下游规则一律用重取值
			ctx.attacker, ctx.inflictor = dmginfo:GetAttacker(), dmginfo:GetInflictor()
		end,
	},
	{
		ID = "Wave0PropProtection",
		Run = function(ctx)
			local ent, inflictor, dmginfo = ctx.ent, ctx.inflictor, ctx.dmginfo

			-- Don't allow blowing up props during wave 0.
			if ctx.gm:GetWave() <= 0 and inflictor.NoPropDamageDuringWave0 then
				local entClass = ctx.entClass
				if not entClass then
					entClass = ent:GetClass()
					ctx.entClass = entClass
				end
				if string.StartsWith(entClass, "prop_physics") then
					dmginfo:SetDamage(0)
					dmginfo:SetDamageType(DMG_ALWAYSGIB)
					return STOP
				end
			end
		end,
	},
	{
		ID = "ExplosiveChainTeamKill",
		Run = function(ctx)
			local ent, inflictor, dmginfo = ctx.ent, ctx.inflictor, ctx.dmginfo

			-- We need to stop explosive chains team killing.
			if inflictor:IsValid() then
				local dmgtype = dmginfo:GetDamageType()
				local isExplosiveOrBurn = (dmgtype == DMG_ALWAYSGIB or dmgtype == DMG_BURN or dmgtype == DMG_SLOWBURN)
				if ent:IsPlayer() then
					if isExplosiveOrBurn and string.StartsWith(inflictor:GetClass(), "prop_physics") then -- We'll assume a barrel did this damage to a player
						if inflictor.LastDamagedByTeam == ent:Team() and inflictor.LastDamagedBy ~= ent then -- A team member is trying to screw with us
							dmginfo:SetDamage(0)
							dmginfo:ScaleDamage(0)
							return STOP
						end
					end
				else
					local entClass = ctx.entClass
					if not entClass then
						entClass = ent:GetClass()
						ctx.entClass = entClass
					end
					if string.StartsWith(entClass, "prop_physics") then -- Physics object damaged by...
						if inflictor:IsPlayer() then
							ent.LastDamagedByTeam = inflictor:Team()
							ent.LastDamagedBy = inflictor
						elseif isExplosiveOrBurn and string.StartsWith(inflictor:GetClass(), "prop_physics") then -- A barrel damaging a barrel. Probably.
							if inflictor.LastDamagedByTeam then
								ent.LastDamagedByTeam = inflictor.LastDamagedByTeam
								ent.LastDamagedBy = inflictor.LastDamagedBy
							end
						end
					end
				end
			end
		end,
	},
	{
		ID = "NailDamageForward",
		Run = function(ctx)
			local attacker, ent, inflictor, dmginfo = ctx.attacker, ctx.ent, ctx.inflictor, ctx.dmginfo

			-- Prop is nailed. Forward damage to the nails.
			if ent:DamageNails(attacker, inflictor, dmginfo:GetDamage(), dmginfo) then return STOP end
		end,
	},
	{
		ID = "FrozenPlayerDamageScale",
		Run = function(ctx)
			local ent, dmginfo = ctx.ent, ctx.dmginfo
			if not ent:IsPlayer() then return CONTINUE end

			-- 完全冻结的玩家受到额外伤害（冰冻伤害倍率）
			if ent:IsFrozenFull() and dmginfo:GetDamage() > 0 then
				dmginfo:SetDamage(dmginfo:GetDamage() * FREEZE_DAMAGE_MULT)
			end
		end,
	},
	{
		ID = "ResolvePBAttacker",
		Run = function(ctx)
			local ent = ctx.ent
			if not ent:IsPlayer() then return CONTINUE end

			-- 受害者是玩家时才回溯 PB 伤害来源（与原实现的生效范围一致）
			if ctx.attacker.PBAttacker and ctx.attacker.PBAttacker:IsValid() then
				ctx.attacker = ctx.attacker.PBAttacker
			end
		end,
	},
	{
		ID = "PlayerDamageScore",
		Run = function(ctx)
			local ent = ctx.ent
			if not ent:IsPlayer() then return CONTINUE end

			ctx.display = true

			local attacker, inflictor, dmginfo = ctx.attacker, ctx.inflictor, ctx.dmginfo

			if attacker:IsValid() then
				if attacker:IsPlayer() then
					ent:SetLastAttacker(attacker)

					local myteam = attacker:Team()
					local otherteam = ent:Team()

					if myteam ~= otherteam then
						local damage = math.min(dmginfo:GetDamage(), ent:Health())
						if damage > 0 then
							local time = CurTime()

							attacker.DamageDealt[myteam] = attacker.DamageDealt[myteam] + damage

							if myteam == TEAM_UNDEAD then
								if otherteam == TEAM_HUMAN then
									attacker:AddLifeHumanDamage(damage)
									ctx.gm.StatTracking:IncreaseElementKV(STATTRACK_TYPE_ZOMBIECLASS, attacker:GetZombieClassTable().Name, "HumanDamage", damage)
								end
							elseif myteam == TEAM_HUMAN and otherteam == TEAM_UNDEAD then
								ent.DamagedBy[attacker] = (ent.DamagedBy[attacker] or 0) + damage
								if time >= ent.m_LastWaveStartSpawn + 3 and time >= ent.m_LastGasHeal + 2 then
									local points = damage / ent:GetMaxHealth() * ent:GetZombieClassTable().Points
									if POINTSMULTIPLIER then
										points = points * POINTSMULTIPLIER
									end
									if ent.PointsMultiplier then
										points = points * ent.PointsMultiplier
									end
									attacker.PointQueue = attacker.PointQueue + points

									ctx.gm.StatTracking:IncreaseElementKV(STATTRACK_TYPE_WEAPON, inflictor:GetClass(), "PointsEarned", points)
									ctx.gm.StatTracking:IncreaseElementKV(STATTRACK_TYPE_WEAPON, inflictor:GetClass(), "Damage", damage)
								end

								local pos = ent:GetPos()
								pos.z = pos.z + 32
								attacker.LastDamageDealtPos = pos
								attacker.LastDamageDealtTime = time
							end
						end
					end
				elseif attacker:GetClass() == "trigger_hurt" then
					ent.LastHitWithTriggerHurt = CurTime()
				end
			end

			return HANDLED
		end,
	},
	{
		ID = "WorldObjectHealthDispatch",
		Run = function(ctx)
			local verdict = ZSObjectHealth.TryHandle(ctx.ent, ctx.attacker, ctx.inflictor, ctx.dmginfo, ctx.gm)
			if verdict == ZSObjectHealth.ABORT then return STOP end
			if verdict == ZSObjectHealth.HANDLED then
				ctx.display = true
				return HANDLED
			end
		end,
	},
	{
		ID = "ConstructionDisplayFlag",
		Run = function(ctx)
			local attacker, ent = ctx.attacker, ctx.ent

			if ent:IsBarricadeProp() and attacker:IsValidLivingZombie() or ent.ZombieConstruction and attacker:IsValidLivingHuman() then
				ctx.display = true
				return HANDLED
			end
		end,
	},

	-- -----------------------------------------------------------------------
	-- 后置段（无论派发是否命中都执行）
	-- -----------------------------------------------------------------------
	{
		ID = "HolderTautRelease",
		Post = true,
		Run = function(ctx)
			local ent = ctx.ent
			if ent:IsPlayer() then return end
			local dmg = ctx.dmginfo:GetDamage()
			if dmg > 0 then
				local holder, status = ent:GetHolder()
				if holder and not holder.BuffTaut then status:Remove() end
			end
		end,
	},
	{
		ID = "DamageNumberDispatch",
		Post = true,
		Run = function(ctx)
			local dmg = ctx.dmginfo:GetDamage()
			if dmg > 0 then
				local attacker, ent, dmginfo = ctx.attacker, ctx.ent, ctx.dmginfo

				local dmgpos = dmginfo:GetDamagePosition()
				local hasdmgsess = attacker:IsPlayer() and attacker:HasDamageNumberSession()

				if attacker:IsPlayer() and ctx.display and not hasdmgsess then
					ctx.gm:DamageFloater(attacker, ent, dmgpos, dmg)
				elseif hasdmgsess and ctx.display then
					attacker:CollectDamageNumberSession(dmg, dmgpos, ent:IsPlayer())
				end
			end
		end,
	},
}

-- ---------------------------------------------------------------------------
-- 薄派发器：构造上下文 → 按序跑规则（顺序是 Rules 数组顺序）
-- ---------------------------------------------------------------------------
-- 按递归深度池化 ctx 表（兼容反伤/触发伤害递归，常规单层零表分配）
local ctxPool = {}
local ctxDepth = 0

function ZSDamageRules.Run(gm, ent, dmginfo)
	ctxDepth = ctxDepth + 1
	local ctx = ctxPool[ctxDepth]
	if not ctx then
		ctx = {}
		ctxPool[ctxDepth] = ctx
	end

	ctx.gm = gm
	ctx.ent = ent
	ctx.dmginfo = dmginfo
	ctx.attacker = dmginfo:GetAttacker()
	ctx.inflictor = dmginfo:GetInflictor()
	ctx.display = false
	ctx.entClass = nil

	local rules = ZSDamageRules.Rules
	local matched = false

	for i = 1, #rules do
		local rule = rules[i]
		if rule.Post or not matched then
			local verdict = rule.Run(ctx)
			if verdict == STOP then break end
			if verdict == HANDLED then matched = true end
		end
	end

	ctx.gm = nil
	ctx.ent = nil
	ctx.dmginfo = nil
	ctx.attacker = nil
	ctx.inflictor = nil
	ctx.entClass = nil
	ctxDepth = ctxDepth - 1
end
