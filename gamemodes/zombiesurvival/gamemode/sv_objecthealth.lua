-- ============================================================================
-- sv_objecthealth.lua — world-object health module（工单 09）
-- ============================================================================
-- 深度模块：可破坏世界物件（脆弱道具 / 旋转门 / 道具门 / 可破坏物 / 物理箱）的
-- 受击序列只有一次实现 ——血量池簿记、易碎变色、反破坏判定、碎裂行为 ——
-- 各类别只是配置（守卫顺序、血量池存取、反破坏基准、碎裂动作）。
-- 实现一次的部分是 Process 管线：
--   守卫 → 反破坏 → 后置守卫/音效 → 扣血 → 易碎变色 → 碎裂
--
-- interface（调用方 = sv_damagerules.lua 的世界物件规则，只需要知道这些）：
--   ZSObjectHealth.TryHandle(ent, attacker, inflictor, dmginfo, gm)
--       → ZSObjectHealth.HANDLED  已按伤害路径处理（调用方继续伤害飘字）
--       → ZSObjectHealth.ABORT    守卫中止（调用方立即返回）
--       → nil                      不属于任何类别
--   ZSObjectHealth.Categories     有序类别配置（顺序即派发优先级，module 内部知识）
--
-- 行为基线（与归一前逐条一致，差异点均已注释）：
--   * 反破坏判定的生效顺序按类别原样保留：脆弱道具在守卫后；旋转门在血量池
--     初始化后、撞门音效前；道具门在撞门音效后、ZE 保护后；func_breakable 多传
--     AntiGrief 第二参 true；物理箱在 holder 脱手与 ZE 保护后。
--   * 易碎变色的时机按类别原样保留：脆弱道具仅存活时变色（碎裂当帧走爆炸），
--     其余类别碎裂当帧也先变色。
--   * 两处 ZombieEscape 分支原实现退出前给局部 display 标志赋值后即 return
--     （不可观察的死赋值），归一后不模拟。
--
-- GM 面（沿 sh_downed/sv_downed 先例）：反破坏缝仍是 gamemode.Call("ShouldAntiGrief")
-- 钩子（GM:ShouldAntiGrief 留在 init.lua 原位）；受击派发经 GM:EntityTakeDamage
-- 薄派发器（工单 10 的规则 sequence 调 TryHandle）。
-- 纯逻辑测试：tools/gmod-test/pure-logic/test_objecthealth.lua（假 ent/dmginfo 直跑）。
-- ============================================================================

ZSObjectHealth = {}

local ABORT = "abort"
local HANDLED = "handled"

ZSObjectHealth.ABORT = ABORT
ZSObjectHealth.HANDLED = HANDLED

-- ---------------------------------------------------------------------------
-- 公共守卫件（各类别按自己的顺序拼装）
-- ---------------------------------------------------------------------------

-- damagefilter=invul 的物件不吃伤害
function ZSObjectHealth.GuardInvulnerable(ent)
	if ent:GetKeyValues().damagefilter == "invul" then return ABORT end
end

-- 僵尸逃跑模式下世界物件不结算伤害
function ZSObjectHealth.GuardZombieEscape(gm)
	if gm.ZombieEscape then return ABORT end
end

-- 血量池初始化（门类按包围半径折血，35 血/单位半径）。
-- maxbr 非 nil 时超过该半径的大门不入池、不碎裂。
function ZSObjectHealth.EnsureDoorPool(ent, maxbr)
	if ent.Heal then return true end

	local br = ent:BoundingRadius()
	if maxbr and br > maxbr then return false end -- Don't break these kinds of doors that are bigger than this.

	local health = br * 35
	ent.Heal = health
	ent.TotalHeal = health
	return true
end

-- 僵尸重击门音效（单次伤害 >= 20）
function ZSObjectHealth.ZombiePoundSound(ent, attacker, dmginfo)
	if dmginfo:GetDamage() >= 20 and attacker:IsPlayer() and attacker:Team() == TEAM_UNDEAD then
		ent:EmitSound(math.random(2) == 1 and "npc/zombie/zombie_pound_door.wav" or "ambient/materials/door_hit1.wav")
	end
end

-- ---------------------------------------------------------------------------
-- 血量池存取（三种存储，一处接口）：Deal 返回扣血后的当前值
-- ---------------------------------------------------------------------------

-- 门与物理箱：ent.Heal / ent.TotalHeal
ZSObjectHealth.HealPool = {
	Cur = function(ent) return ent.Heal end,
	Max = function(ent) return ent.TotalHeal end,
	Deal = function(ent, dmg) ent.Heal = ent.Heal - dmg return ent.Heal end,
}

-- 脆弱道具：ent.PropHealth / ent.TotalHealth
ZSObjectHealth.PropPool = {
	Cur = function(ent) return ent.PropHealth end,
	Max = function(ent) return ent.TotalHealth end,
	Deal = function(ent, dmg) ent.PropHealth = ent.PropHealth - dmg return ent.PropHealth end,
}

-- func_breakable：血量与碎裂由引擎自管，钩子内不代扣
ZSObjectHealth.EnginePool = {
	Cur = function(ent) return ent:Health() end,
	Max = function(ent) return ent:GetMaxHealth() end,
	Deal = function(ent) return ent:Health() end,
}

-- ---------------------------------------------------------------------------
-- 公共表现件
-- ---------------------------------------------------------------------------

-- 易碎变色：血量越少越偏红
function ZSObjectHealth.BrittleColor(ent, cur, max)
	local brit = math.Clamp(cur / max, 0, 1)
	local col = ent:GetColor()
	col.r = 255
	col.g = 255 * brit
	col.b = 255 * brit
	ent:SetColor(col)
end

-- ---------------------------------------------------------------------------
-- 碎裂行为（门类共用一份，其余各类一份）
-- ---------------------------------------------------------------------------

-- 门类统一的金属碎裂动作（旋转门 / 道具门共用）
function ZSObjectHealth.BreakDoor(ent)
	ent.Broken = true

	ent:EmitSound("Breakable.Metal")
	ent:Fire("unlock", "", 0)
	ent:Fire("open", "", 0.01) -- Trigger any area portals.
	ent:Fire("break", "", 0.1)
	ent:Fire("kill", "", 0.15)
end

-- 道具门专属附加：甩出一块可推动的残骸（带 PropHealth 的残骸之后走脆弱道具路径）
function ZSObjectHealth.DoorDebris(ent, attacker, dmginfo)
	local physprop = ents.Create("prop_physics")
	if physprop:IsValid() then
		physprop:SetPos(ent:GetPos())
		physprop:SetAngles(ent:GetAngles())
		physprop:SetSkin(ent:GetSkin() or 0)
		physprop:SetMaterial(ent:GetMaterial())
		physprop:SetModel(ent:GetModel())
		physprop:Spawn()
		physprop:SetPhysicsAttacker(attacker)
		if attacker:IsValid() then
			local phys = physprop:GetPhysicsObject()
			if phys:IsValid() then
				phys:SetVelocityInstantaneous((physprop:NearestPoint(attacker:EyePos()) - attacker:EyePos()):GetNormalized() * math.Clamp(dmginfo:GetDamage() * 3, 40, 300))
			end
		end
		if physprop:GetMaxHealth() == 1 and physprop:Health() == 0 then
			local health = math.ceil((physprop:OBBMins():Length() + physprop:OBBMaxs():Length()) * 2)
			if health < 2000 then
				physprop.PropHealth = health
				physprop.TotalHealth = health
			end
		end
	end
end

-- 脆弱道具专属：爆炸特效 + break + 反破坏监控转发
function ZSObjectHealth.BreakProp(ent, attacker)
	local effectdata = EffectData()
		effectdata:SetOrigin(ent:GetPos())
	util.Effect("Explosion", effectdata, true, true)
	ent:Fire("break")

	gamemode.Call("PropBroken", ent, attacker)
end

-- 物理箱专属：先拆铰链轴（拆到一根回血 120 续命），轴拆完才 break
function ZSObjectHealth.BreakPhysbox(ent)
	local foundaxis = false
	local entname = ent:GetName()
	local allaxis = ents.FindByClass("phys_hinge")
	for _, axis in pairs(allaxis) do
		local keyvalues = axis:GetKeyValues()
		if keyvalues.attach1 == entname or keyvalues.attach2 == entname then
			foundaxis = true
			axis:Remove()
			ent.Heal = ent.Heal + 120
		end
	end

	if not foundaxis then
		ent:Fire("break", "", 0)
	end
end

-- ---------------------------------------------------------------------------
-- 受击序列（一次实现）
-- ---------------------------------------------------------------------------

--[[
	守卫 → 反破坏 → 后置守卫/音效 → 扣血 → 易碎变色 → 碎裂
	返回 ABORT / HANDLED（见文件头 interface）。
]]
function ZSObjectHealth.Process(ent, attacker, inflictor, dmginfo, gm, cfg)
	local verdict = cfg.Guard(ent, attacker, inflictor, dmginfo, gm)
	if verdict then return verdict end

	-- 反破坏判定：入口保持 gamemode.Call("ShouldAntiGrief") 原钩子（顺序按类别配置）
	if cfg.AntiGrief then
		if gamemode.Call("ShouldAntiGrief", ent, attacker, dmginfo, cfg.AntiGrief.Health(ent)) then
			attacker:AntiGrief(dmginfo, cfg.AntiGrief.Arg)
			if dmginfo:GetDamage() <= 0 then return ABORT end
		end
	end

	if cfg.AfterAntiGrief then
		verdict = cfg.AfterAntiGrief(ent, attacker, inflictor, dmginfo, gm)
		if verdict then return verdict end
	end

	local cur = cfg.Pool.Deal(ent, dmginfo:GetDamage())

	-- 易碎变色：脆弱道具只在存活时变色；其余类别碎裂当帧也先变色（原实现如此）
	if cfg.BrittleOnBreak or cur > 0 then
		ZSObjectHealth.BrittleColor(ent, cur, cfg.Pool.Max(ent))
	end

	if cur <= 0 and cfg.Break then
		cfg.Break(ent, attacker, dmginfo)
	end

	return HANDLED
end

-- 类别派发：按 Categories 顺序取第一个命中类别（顺序即原 elseif 链优先级）
function ZSObjectHealth.TryHandle(ent, attacker, inflictor, dmginfo, gm)
	for _, cfg in ipairs(ZSObjectHealth.Categories) do
		if cfg.Match(ent) then
			return ZSObjectHealth.Process(ent, attacker, inflictor, dmginfo, gm, cfg)
		end
	end
end

-- ---------------------------------------------------------------------------
-- 类别配置（派发顺序 = 原 elseif 链顺序：脆弱道具 → 旋转门 → 道具门
-- → func_breakable → 物理箱；顺序是 module 内部知识）
-- ---------------------------------------------------------------------------
ZSObjectHealth.Categories = {
	{
		-- 脆弱道具：原 PropHealth 分支（被 nailplacer/SetupProps 转为可破坏的道具）
		ID = "VulnerableProp",
		Match = function(ent) return ent.PropHealth ~= nil end,
		Guard = function(ent, attacker, inflictor, dmginfo, gm)
			if ent._PROPBROKEN or gm.NoPropDamageFromHumanMelee and attacker:IsPlayer() and attacker:Team() == TEAM_HUMAN and inflictor.IsMelee then
				dmginfo:SetDamage(0)
				return ABORT
			end
		end,
		AntiGrief = { Health = function(ent) return ent.PropHealth end },
		Pool = ZSObjectHealth.PropPool,
		BrittleOnBreak = false, -- 碎裂当帧走爆炸，不变色
		Break = function(ent, attacker, dmginfo) ZSObjectHealth.BreakProp(ent, attacker) end,
	},
	{
		-- 旋转门（func_door_rotating）：半径 > 80 的大门不入池、不碎裂
		ID = "FuncDoorRotating",
		Match = function(ent) return ent:GetClass() == "func_door_rotating" end,
		Guard = function(ent, attacker, inflictor, dmginfo, gm)
			if ZSObjectHealth.GuardInvulnerable(ent) then return ABORT end
			if ent.Broken then return ABORT end
			if ZSObjectHealth.GuardZombieEscape(gm) then return ABORT end
			if not ZSObjectHealth.EnsureDoorPool(ent, 80) then return ABORT end
		end,
		AntiGrief = { Health = function(ent) return ent.TotalHeal end },
		AfterAntiGrief = function(ent, attacker, inflictor, dmginfo, gm)
			-- 原顺序：反破坏判定后、扣血前出撞门声
			ZSObjectHealth.ZombiePoundSound(ent, attacker, dmginfo)
		end,
		Pool = ZSObjectHealth.HealPool,
		BrittleOnBreak = true,
		Break = function(ent, attacker, dmginfo) ZSObjectHealth.BreakDoor(ent) end,
	},
	{
		-- 道具门（prop_door_rotating）：碎裂时额外甩残骸；锁定门（spawnflag 2048）不吃伤害
		ID = "PropDoorRotating",
		Match = function(ent) return ent:GetClass() == "prop_door_rotating" end,
		Guard = function(ent, attacker, inflictor, dmginfo, gm)
			if ZSObjectHealth.GuardInvulnerable(ent) then return ABORT end
			if ent:HasSpawnFlags(2048) and ent:IsDoorLocked() or ent.Broken then return ABORT end
			if not ZSObjectHealth.EnsureDoorPool(ent) then return ABORT end
			-- 原顺序：ZE 保护前先出撞门声（ZE 房间里门也会响）
			ZSObjectHealth.ZombiePoundSound(ent, attacker, dmginfo)
			if ZSObjectHealth.GuardZombieEscape(gm) then return ABORT end
		end,
		AntiGrief = { Health = function(ent) return ent.TotalHeal end },
		Pool = ZSObjectHealth.HealPool,
		BrittleOnBreak = true,
		Break = function(ent, attacker, dmginfo)
			ZSObjectHealth.BreakDoor(ent)
			ZSObjectHealth.DoorDebris(ent, attacker, dmginfo)
		end,
	},
	{
		-- 可破坏物（func_breakable）：血量/碎裂由引擎自管，本类别只共享
		-- 管线里的易碎变色与反破坏（AntiGrief 多传 true 变体）
		ID = "FuncBreakable",
		Match = function(ent) return ent:GetClass() == "func_breakable" end,
		Guard = function(ent, attacker, inflictor, dmginfo, gm)
			if ZSObjectHealth.GuardInvulnerable(ent) then return ABORT end
			if ZSObjectHealth.GuardZombieEscape(gm) then return ABORT end
		end,
		AntiGrief = { Health = function(ent) return ent:GetMaxHealth() end, Arg = true },
		AfterAntiGrief = function(ent, attacker, inflictor, dmginfo, gm)
			-- 原顺序：反破坏判定后才排除“引擎占位血量”的不可破坏物
			if ent:Health() == 0 and ent:GetMaxHealth() == 1 then return ABORT end
		end,
		Pool = ZSObjectHealth.EnginePool,
		BrittleOnBreak = true,
		Break = nil, -- 引擎自断，无碎裂动作
	},
	{
		-- 物理箱（func_physbox_*）：被持有时先脱手（holder status 移除）
		ID = "FuncPhysbox",
		Match = function(ent) return string.StartsWith(ent:GetClass(), "func_physbox") end,
		Guard = function(ent, attacker, inflictor, dmginfo, gm)
			local holder, status = ent:GetHolder()
			if holder then status:Remove() end

			if ZSObjectHealth.GuardInvulnerable(ent) then return ABORT end
			if not ent.IgnoreZEProtect and ZSObjectHealth.GuardZombieEscape(gm) then return ABORT end

			-- 原实现是逐字段 or 兜底（与门类的整池初始化不同，保持原样）
			ent.Heal = ent.Heal or ent:BoundingRadius() * 35
			ent.TotalHeal = ent.TotalHeal or ent.Heal
		end,
		AntiGrief = { Health = function(ent) return ent.TotalHeal end },
		Pool = ZSObjectHealth.HealPool,
		BrittleOnBreak = true,
		Break = function(ent, attacker, dmginfo) ZSObjectHealth.BreakPhysbox(ent) end,
	},
}
