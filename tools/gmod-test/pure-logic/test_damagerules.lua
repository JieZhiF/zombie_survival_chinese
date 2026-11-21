-- 纯 LuaJIT 测试环境没有 GMod 的 string 扩展；补与引擎等价的桩。
-- （生产代码用 string.StartsWith/EndsWith，见 gamemode/loader.lua 等）
string.StartsWith = string.StartsWith or function(str, prefix)
	if prefix == "" then return true end
	return string.sub(str, 1, #prefix) == prefix
end
string.EndsWith = string.EndsWith or function(str, suffix)
	if suffix == "" then return true end
	return string.sub(str, -#suffix) == suffix
end

-- ============================================================================
-- test_damagerules.lua — damage-rule sequence 纯逻辑测试（工单 10）
-- ============================================================================
-- 假 dmginfo / 假 ent 直跑 sv_damagerules.lua（luajit，不启 srcds）。
-- 重点钉死三件事：
--   1. 规则顺序 = 归一前的生效顺序（含反破坏所在的世界物件规则），断言防漂移；
--   2. 每条规则可独立验证（假 dmginfo 单独驱动）；
--   3. 薄派发器语义：HANDLED 跳过其余派发规则、STOP 连后置段都不跑、
--      PvP 计分 / 统计上报 / 伤害飘字行为不变。
-- ============================================================================

local GMDIR = os.getenv("ZS_GAMEMODE_DIR") or "gamemodes/zombiesurvival/gamemode"

-- ---------------------------------------------------------------------------
-- GLua 运行时桩
-- ---------------------------------------------------------------------------
_G.GM = _G.GM or {}
TEAM_HUMAN = 1
TEAM_UNDEAD = 2
DMG_CRUSH = 32
DMG_ALWAYSGIB = 16384
DMG_BURN = 8
DMG_SLOWBURN = 268435456
FREEZE_DAMAGE_MULT = 1.5
STATTRACK_TYPE_ZOMBIECLASS = "zombieclass"
STATTRACK_TYPE_WEAPON = "weapon"
vector_origin = { x = 0, y = 0, z = 0 }
math.Clamp = function(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end
EffectData = function() local e = {} function e:SetOrigin(pos) end return e end
util = { Effect = function() end }
ents = { FindByClass = function() return {} end, Create = function() return nil end }

local clock = 100
CurTime = function() return clock end

-- gamemode.Call 桩：ShouldAntiGrief 一律不触发（反破坏顺序细节在 test_objecthealth 钉死）
gamemode = { Call = function(name, ...) return nil end }

local trace = {}
local function T(tag) trace[#trace + 1] = tag end
local function TraceString() return table.concat(trace, ",") end
local function TraceReset() for i = #trace, 1, -1 do trace[i] = nil end end

dofile(GMDIR .. "/sv_objecthealth.lua")
dofile(GMDIR .. "/sv_damagerules.lua")

local DR = ZSDamageRules

-- ---------------------------------------------------------------------------
-- 假对象
-- ---------------------------------------------------------------------------
local function FakeDmginfo(o)
	o = o or {}
	o.dmg = o.dmg or 10
	function o:GetDamage() return self.dmg end
	function o:SetDamage(v) self.dmg = v end
	function o:ScaleDamage(m) self.dmg = self.dmg * m end
	function o:GetDamageType() return self.dtype or 0 end
	function o:SetDamageType(t) self.dtype = t end
	function o:SetDamageForce(f) self.force = f end
	function o:GetAttacker() return self.attacker end
	function o:GetInflictor() return self.inflictor end
	function o:GetDamagePosition() return self.pos or "dmgpos" end
	return o
end

local function FakeEnt(o)
	o = o or {}
	o.DamageDealt = o.DamageDealt or { [TEAM_HUMAN] = 0, [TEAM_UNDEAD] = 0 }
	function o:IsPlayer() return self.isplayer or false end
	function o:IsProjectile() return self.projectile or false end
	function o:IsValid() return self.valid ~= false end
	function o:Team() return self.team or 0 end
	function o:GetClass() return self.class or "prop_physics" end
	function o:Health() return self.hp or 100 end
	function o:GetMaxHealth() return self.maxhp or 100 end
	function o:GetPos() local p = self.pos or { x = 1, y = 2, z = 3 } return p end
	function o:GetObjectHealth() return self.Heal or 50 end
	function o:GetColor() self.col = self.col or { r = 0, g = 0, b = 0 } return self.col end
	function o:SetColor(c) self.col = c end
	function o:EmitSound(s) end
	function o:Fire(input, param, delay) end
	function o:BoundingRadius() return self.br or 50 end
	function o:GetKeyValues() return { damagefilter = self.damagefilter } end
	function o:HasSpawnFlags(f) return self.spawnflags == f end
	function o:IsDoorLocked() return self.locked end
	function o:DamageNails(a, i, d, di)
		self.nail_calls = (self.nail_calls or 0) + 1
		return self.nail_forward or false
	end
	function o:GetHolder() return self.holder, self.holderstatus end
	function o:IsBarricadeProp() return self.barricade or false end
	function o:IsValidLivingZombie() return self.livingzombie or false end
	function o:IsValidLivingHuman() return self.livinghuman or false end
	function o:IsFrozenFull() return self.frozen or false end
	function o:HasDamageNumberSession() return self.dmgsess or false end
	function o:CollectDamageNumberSession(d, pos, ply)
		T("CollectDamageNumberSession")
		self.collected = { d, pos, ply }
	end
	function o:SetLastAttacker(a) self.lastattacker = a end
	function o:AddLifeHumanDamage(d) self.lifedmg = (self.lifedmg or 0) + d end
	function o:GetZombieClassTable() return self.classtab or { Name = "Zombie", Points = 50 } end
	function o:AntiGrief(dmginfo, arg) T("AntiGrief") end
	return o
end

local function FakeGM(o)
	o = o or {}
	o.wave = o.wave or 3
	o.stats = {}
	o.StatTracking = {
		IncreaseElementKV = function(self, kind, name, key, val)
			T("Stat:" .. key)
			o.stats[#o.stats + 1] = { kind, name, key, val }
		end,
	}
	function o:GetWave() return self.wave end
	function o:DamageFloater(attacker, victim, dmgpos, dmg)
		T("DamageFloater")
		self.floater_called = (self.floater_called or 0) + 1
	end
	return o
end

-- ---------------------------------------------------------------------------
-- 微型断言
-- ---------------------------------------------------------------------------
local failures, checks = 0, 0
local function check(cond, msg)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		print("  FAIL " .. msg)
	end
end
local function eq(got, want, msg)
	check(got == want, string.format("%s（got=%s want=%s）", msg, tostring(got), tostring(want)))
end

local function rule(id)
	for i = 1, #DR.Rules do
		if DR.Rules[i].ID == id then return DR.Rules[i], i end
	end
end

-- ---------------------------------------------------------------------------
-- 1) 规则顺序断言（防漂移：顺序即语义）
-- ---------------------------------------------------------------------------
do
	local expected = {
		"ProjectilePhysicsCrush", "FreshHeldPropGuard", "BrokenPropTripleDamage",
		"ObjectDamagedTimestamp", "EntityProcessDamageForward", "Wave0PropProtection",
		"ExplosiveChainTeamKill", "NailDamageForward", "FrozenPlayerDamageScale",
		"ResolvePBAttacker", "PlayerDamageScore", "WorldObjectHealthDispatch",
		"ConstructionDisplayFlag", "HolderTautRelease", "DamageNumberDispatch",
	}
	eq(#DR.Rules, #expected, "规则数量")
	local order_ok = true
	for i, id in ipairs(expected) do
		if not (DR.Rules[i] and DR.Rules[i].ID == id) then order_ok = false end
	end
	check(order_ok, "规则顺序与归一前生效顺序一致")
	eq(rule("HolderTautRelease").Post, true, "后置段标记：HolderTautRelease")
	eq(rule("DamageNumberDispatch").Post, true, "后置段标记：DamageNumberDispatch")
end

-- ---------------------------------------------------------------------------
-- 2) 单规则假 dmginfo 驱动
-- ---------------------------------------------------------------------------
do
	-- 投射物物理压伤：归零 + STOP
	local pr = rule("ProjectilePhysicsCrush")
	local atk = FakeEnt({ projectile = true })
	local d = FakeDmginfo({ dmg = 40, attacker = atk, inflictor = atk, dtype = DMG_CRUSH })
	eq(pr.Run({ gm = FakeGM(), ent = FakeEnt(), dmginfo = d, attacker = atk, inflictor = atk }), DR.STOP, "投射物压伤 STOP")
	eq(d:GetDamage(), 0, "投射物压伤归零")

	-- 刚放手道具保护：归零 + 类型/力度重置 + STOP
	pr = rule("FreshHeldPropGuard")
	local human = FakeEnt({ isplayer = true, team = TEAM_HUMAN })
	local ent = FakeEnt({ LastHeld = clock - 0.05 })
	d = FakeDmginfo({ dmg = 20, attacker = human, inflictor = human })
	eq(pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = human, inflictor = human }), DR.STOP, "持握保护 STOP")
	eq(d.dmg, 0, "持握保护归零")
	eq(d.dtype, 0, "持握保护清伤害类型")
	eq(d.force, vector_origin, "持握保护清伤害力度")

	-- 破防道具 3 倍伤害
	pr = rule("BrokenPropTripleDamage")
	ent = FakeEnt({ _BARRICADEBROKEN = true })
	local zombie = FakeEnt({ isplayer = true, team = TEAM_UNDEAD })
	d = FakeDmginfo({ dmg = 10, attacker = zombie, inflictor = zombie })
	pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = zombie, inflictor = zombie })
	eq(d.dmg, 10, "僵尸打破防道具不加倍")

	local barrel = FakeEnt({})
	d = FakeDmginfo({ dmg = 10, attacker = barrel, inflictor = barrel })
	pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = barrel, inflictor = barrel })
	eq(d.dmg, 30, "非僵尸打破防道具 3 倍")

	-- 受击时间戳：非人类攻击者才记
	pr = rule("ObjectDamagedTimestamp")
	ent = FakeEnt({ GetObjectHealth = function() return 50 end })
	clock = 123
	pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = barrel, inflictor = barrel })
	eq(ent.m_LastDamaged, 123, "物件受击时间戳")
	ent.m_LastDamaged = nil
	pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = human, inflictor = human })
	eq(ent.m_LastDamaged, nil, "人类修理不刷新受击时间戳")

	-- ProcessDamage 转发：返回 true 中止；改写来源后 ctx 重取
	pr = rule("EntityProcessDamageForward")
	local newatk = FakeEnt({ isplayer = true, team = TEAM_UNDEAD })
	ent = FakeEnt({ ProcessDamage = function(self, di) di.attacker = newatk return false end })
	local ctx = { gm = FakeGM(), ent = ent, dmginfo = d, attacker = barrel, inflictor = barrel }
	eq(pr.Run(ctx), nil, "ProcessDamage 返回 false 继续")
	eq(ctx.attacker, newatk, "ProcessDamage 改写来源后 ctx 重取")

	ent = FakeEnt({ ProcessDamage = function(self, di) return true end })
	eq(pr.Run({ gm = FakeGM(), ent = ent, dmginfo = d, attacker = barrel, inflictor = barrel }), DR.STOP, "ProcessDamage 返回 true STOP")

	-- 波次 0 禁炸道具
	pr = rule("Wave0PropProtection")
	local boom = FakeEnt({ class = "prop_fuel_barrel", NoPropDamageDuringWave0 = true })
	d = FakeDmginfo({ dmg = 50, attacker = barrel, inflictor = boom })
	eq(pr.Run({ gm = FakeGM({ wave = 0 }), ent = FakeEnt({ class = "prop_physics" }), dmginfo = d, attacker = barrel, inflictor = boom }), DR.STOP, "波次 0 禁炸 STOP")
	eq(d.dmg, 0, "波次 0 伤害归零")
	eq(d.dtype, DMG_ALWAYSGIB, "波次 0 改为爆裂类型")
	eq(pr.Run({ gm = FakeGM({ wave = 2 }), ent = FakeEnt({ class = "prop_physics" }), dmginfo = d, attacker = barrel, inflictor = boom }), nil, "波次 2 放行")

	-- 爆炸链队伤阻断 + 簿记
	pr = rule("ExplosiveChainTeamKill")
	local victim = FakeEnt({ isplayer = true, team = TEAM_HUMAN })
	local barrel2 = FakeEnt({ class = "prop_physics", LastDamagedByTeam = TEAM_HUMAN, LastDamagedBy = human })
	d = FakeDmginfo({ dmg = 30, attacker = victim, inflictor = barrel2, dtype = DMG_BURN })
	eq(pr.Run({ gm = FakeGM(), ent = victim, dmginfo = d, attacker = victim, inflictor = barrel2 }), DR.STOP, "爆炸链队伤 STOP")
	eq(d.dmg, 0, "爆炸链队伤归零")

	local prop = FakeEnt({ class = "prop_physics" })
	d = FakeDmginfo({ dmg = 30, attacker = human, inflictor = human })
	pr.Run({ gm = FakeGM(), ent = prop, dmginfo = d, attacker = human, inflictor = human })
	eq(prop.LastDamagedBy, human, "道具记录最后破坏者")
	eq(prop.LastDamagedByTeam, TEAM_HUMAN, "道具记录最后破坏者队伍")

	-- 钉子转发
	pr = rule("NailDamageForward")
	local nailed = FakeEnt({ nail_forward = true })
	d = FakeDmginfo({ dmg = 30, attacker = barrel, inflictor = barrel })
	eq(pr.Run({ gm = FakeGM(), ent = nailed, dmginfo = d, attacker = barrel, inflictor = barrel }), DR.STOP, "钉子吸收伤害 STOP")

	-- 冰冻倍率
	pr = rule("FrozenPlayerDamageScale")
	victim = FakeEnt({ isplayer = true, team = TEAM_HUMAN, frozen = true })
	d = FakeDmginfo({ dmg = 20, attacker = zombie, inflictor = zombie })
	pr.Run({ gm = FakeGM(), ent = victim, dmginfo = d, attacker = zombie, inflictor = zombie })
	eq(d.dmg, 20 * FREEZE_DAMAGE_MULT, "冰冻伤害倍率")
end

-- ---------------------------------------------------------------------------
-- 3) PvP 计分 / 统计上报 / 伤害飘字（行为不变）
-- ---------------------------------------------------------------------------
do
	local pr = rule("PlayerDamageScore")

	-- 场景 A：僵尸打人类 —— DamageDealt / AddLifeHumanDamage / HumanDamage 统计
	local gm = FakeGM()
	local zombie = FakeEnt({ isplayer = true, team = TEAM_UNDEAD, PointQueue = 0 })
	local human = FakeEnt({ isplayer = true, team = TEAM_HUMAN, DamagedBy = {}, m_LastWaveStartSpawn = 0, m_LastGasHeal = 0 })
	local d = FakeDmginfo({ dmg = 30, attacker = zombie, inflictor = zombie })
	local ctx = { gm = gm, ent = human, dmginfo = d, attacker = zombie, inflictor = zombie }

	eq(pr.Run(ctx), DR.HANDLED, "玩家伤害 HANDLED")
	eq(ctx.display, true, "玩家伤害标记飘字")
	eq(zombie.DamageDealt[TEAM_UNDEAD], 30, "PvP 计分：DamageDealt")
	eq(zombie.lifedmg, 30, "PvP 计分：AddLifeHumanDamage")
	eq(gm.stats[1][3], "HumanDamage", "统计上报：HumanDamage")

	-- 场景 B：人类打僵尸 —— DamagedBy / PointQueue / PointsEarned / Damage / LastDamageDealt*
	local gm2 = FakeGM()
	local human2 = FakeEnt({ class = "player", isplayer = true, team = TEAM_HUMAN, PointQueue = 0 })
	local zombie2 = FakeEnt({ class = "npc_zombie", isplayer = true, team = TEAM_UNDEAD, DamagedBy = {}, m_LastWaveStartSpawn = 0, m_LastGasHeal = 0 })
	local d2 = FakeDmginfo({ dmg = 30, attacker = human2, inflictor = human2 })
	local ctx2 = { gm = gm2, ent = zombie2, dmginfo = d2, attacker = human2, inflictor = human2 }

	eq(pr.Run(ctx2), DR.HANDLED, "人类打僵尸 HANDLED")
	eq(zombie2.DamagedBy[human2], 30, "PvP 计分：DamagedBy 簿记")
	eq(human2.PointQueue, 30 / 100 * 50, "PvP 计分：PointQueue 按血量比例折点")
	eq(human2.LastDamageDealtTime, clock, "PvP 计分：LastDamageDealtTime")
	eq(gm2.stats[1][3], "PointsEarned", "统计上报：PointsEarned")
	eq(gm2.stats[2][3], "Damage", "统计上报：Damage")

	-- 触发 hurt 来源只标记时间戳
	local hurt = FakeEnt({ class = "trigger_hurt" })
	human.LastHitWithTriggerHurt = nil
	ctx = { gm = gm, ent = human, dmginfo = d, attacker = hurt, inflictor = hurt }
	pr.Run(ctx)
	eq(human.LastHitWithTriggerHurt, clock, "trigger_hurt 标记")

	-- 非玩家受害者：CONTINUE（交给后面的世界物件规则）
	ctx = { gm = gm, ent = FakeEnt(), dmginfo = d, attacker = zombie, inflictor = zombie }
	eq(pr.Run(ctx), nil, "非玩家受害者继续派发")

	-- 伤害飘字（后置段）
	TraceReset()
	local floaterpr = rule("DamageNumberDispatch")
	d = FakeDmginfo({ dmg = 12, attacker = zombie, inflictor = zombie })
	ctx = { gm = gm, ent = human, dmginfo = d, attacker = zombie, inflictor = zombie, display = true }
	floaterpr.Run(ctx)
	eq(TraceString(), "DamageFloater", "飘字：display 时走 DamageFloater")

	TraceReset()
	ctx.display = false
	floaterpr.Run(ctx)
	eq(TraceString(), "", "飘字：无 display 不飘字")

	-- 伤害数字会话：收集优先于飘字
	TraceReset()
	zombie.dmgsess = true
	ctx.display = true
	floaterpr.Run(ctx)
	eq(TraceString(), "CollectDamageNumberSession", "飘字：会话模式收集不飘字")
	zombie.dmgsess = false

	-- 后置段：dmg 为 0 时不跑
	TraceReset()
	ctx = { gm = gm, ent = human, dmginfo = FakeDmginfo({ dmg = 0, attacker = zombie, inflictor = zombie }), attacker = zombie, inflictor = zombie, display = true }
	floaterpr.Run(ctx)
	eq(TraceString(), "", "飘字：0 伤害不跑")
end

-- ---------------------------------------------------------------------------
-- 4) 薄派发器语义（HANDLED 跳过其余派发规则 / STOP 连后置段都不跑）
-- ---------------------------------------------------------------------------
do
	-- STOP：钉子吸收 → 后置段（holder 松手）不执行
	local removed = 0
	local status = { Remove = function() removed = removed + 1 end }
	local nailed = FakeEnt({ nail_forward = true, holder = {}, holderstatus = status })
	local barrel = FakeEnt({})
	local d = FakeDmginfo({ dmg = 30, attacker = barrel, inflictor = barrel })
	TraceReset()
	DR.Run(FakeGM(), nailed, d)
	eq(removed, 0, "STOP 后置段不跑")
	eq(nailed.nail_calls, 1, "钉子转发被调用")

	-- HANDLED：拆家道具 → ConstructionDisplayFlag 命中 → 飘字；
	-- 且 WorldObjectHealthDispatch 之后没有别的派发规则被跑（elseif 语义）
	local gm = FakeGM()
	local human = FakeEnt({ isplayer = true, team = TEAM_HUMAN, DamageDealt = {} })
	local wall = FakeEnt({ barricade = true, class = "prop_physics_override" })
	local zombie = FakeEnt({ isplayer = true, team = TEAM_UNDEAD, livingzombie = true, PointQueue = 0 })
	d = FakeDmginfo({ dmg = 15, attacker = zombie, inflictor = zombie })
	TraceReset()
	DR.Run(gm, wall, d)
	eq(gm.floater_called, 1, "拆家伤害飘字")
	eq(wall.m_LastDamaged, clock, "拆家道具也刷新受击时间戳（顺序：时间戳规则在前）")

	-- 脆弱道具走世界物件规则（HANDLED）→ 飘字
	gm = FakeGM()
	local prop = FakeEnt({ PropHealth = 50, TotalHealth = 50 })
	d = FakeDmginfo({ dmg = 10, attacker = zombie, inflictor = zombie })
	TraceReset()
	DR.Run(gm, prop, d)
	eq(prop.PropHealth, 40, "世界物件规则簿记生效")
	eq(gm.floater_called, 1, "世界物件伤害飘字")

	-- 世界物件守卫中止（STOP）→ 后置段不跑
	local removed2 = 0
	local status2 = { Remove = function() removed2 = removed2 + 1 end }
	prop = FakeEnt({ PropHealth = 50, TotalHealth = 50, _PROPBROKEN = true, holder = {}, holderstatus = status2 })
	d = FakeDmginfo({ dmg = 10, attacker = zombie, inflictor = zombie })
	gm = FakeGM()
	DR.Run(gm, prop, d)
	eq(removed2, 0, "世界物件守卫 STOP 后置段不跑")
	eq(gm.floater_called or 0, 0, "世界物件守卫 STOP 不飘字")

	-- 玩家受害者：PlayerDamageScore HANDLED → 世界物件规则被跳过
	gm = FakeGM()
	local human2 = FakeEnt({ class = "player", isplayer = true, team = TEAM_HUMAN, DamagedBy = {}, m_LastWaveStartSpawn = 0, m_LastGasHeal = 0, PropHealth = 50, TotalHealth = 50 })
	d = FakeDmginfo({ dmg = 30, attacker = zombie, inflictor = zombie })
	DR.Run(gm, human2, d)
	eq(human2.PropHealth, 50, "玩家受害者跳过世界物件规则")
	eq(gm.floater_called, 1, "玩家伤害飘字")
end

print(string.format("test_damagerules: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
