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
-- test_objecthealth.lua — world-object health module 纯逻辑测试（工单 09）
-- ============================================================================
-- 假 ent / attacker / dmginfo 直跑 sv_objecthealth.lua（luajit，不启 srcds）。
-- 重点钉死三件事：
--   1. 各类别的守卫顺序、反破坏（ShouldAntiGrief → AntiGrief）生效顺序与归一前一致；
--   2. 回血簿记、易碎变色、碎裂阈值与外观表现与归一前一致；
--   3. 类别派发优先级 = 原 elseif 链顺序。
-- ============================================================================

local GMDIR = os.getenv("ZS_GAMEMODE_DIR") or "gamemodes/zombiesurvival/gamemode"

-- ---------------------------------------------------------------------------
-- GLua 运行时桩（module 只在调用期用到这些全局）
-- ---------------------------------------------------------------------------
_G.GM = _G.GM or {}
TEAM_HUMAN = 1
TEAM_UNDEAD = 2

math.Clamp = function(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

local trace = {}
local function T(tag) trace[#trace + 1] = tag end
local function TraceString() return table.concat(trace, ",") end
local function TraceReset() for i = #trace, 1, -1 do trace[i] = nil end end

-- gamemode.Call 桩：记录调用；ShouldAntiGrief 的结论由 __ANTIGRIEF_YES 开关控制
gamemode = {}
__ANTIGRIEF_YES = false
function gamemode.Call(name, ...)
	T(name)
	return name == "ShouldAntiGrief" and __ANTIGRIEF_YES or nil
end

-- 特效/实体工厂桩（BreakProp / DoorDebris / BreakPhysbox 用）
local EFFECTS = {}
EffectData = function()
	local e = {}
	function e:SetOrigin(pos) e.origin = pos end
	return e
end
util = { Effect = function(name, ed, a, b) EFFECTS[#EFFECTS + 1] = name T("Effect:" .. name) end }
local HINGES = {}
ents = {
	FindByClass = function(class) return HINGES end,
	Create = function(class) return FakeDebris end,
}

dofile(GMDIR .. "/sv_objecthealth.lua")

local OH = ZSObjectHealth

-- ---------------------------------------------------------------------------
-- 假对象
-- ---------------------------------------------------------------------------
local function FakeDmg(dmg)
	local d = { dmg = dmg or 10 }
	function d:GetDamage() return self.dmg end
	function d:SetDamage(v) self.dmg = v end
	function d:ScaleDamage(m) self.dmg = self.dmg * m end
	return d
end

local function FakeAttacker(o)
	o = o or {}
	o.isplayer = o.isplayer or false
	o.team = o.team or TEAM_UNDEAD
	function o:IsPlayer() return self.isplayer end
	function o:Team() return self.team end
	function o:IsValid() return true end
	function o:AntiGrief(dmginfo, arg)
		T("AntiGrief")
		self.antigrief_calls = (self.antigrief_calls or 0) + 1
		self.antigrief_arg = arg
		-- 真 AntiGrief 是惩罚 + 伤害罚没；antigrief_zero 控制是否罚没到 0
		if self.antigrief_zero then dmginfo:SetDamage(0) end
	end
	return o
end

local function FakeEnt(o)
	o = o or {}
	o.class = o.class or "func_door_rotating"
	o.col = o.col or { r = 0, g = 0, b = 0 }
	function o:GetClass() return self.class end
	function o:GetKeyValues() return { damagefilter = self.damagefilter } end
	function o:HasSpawnFlags(f) return self.spawnflags == f end
	function o:IsDoorLocked() return self.locked end
	function o:BoundingRadius() return self.br or 50 end
	function o:GetColor() return self.col end
	function o:SetColor(c)
		T("Color")
		self.col = c
		self.color_calls = (self.color_calls or 0) + 1
	end
	function o:EmitSound(s)
		T("Sound")
		self.sounds = self.sounds or {}
		self.sounds[#self.sounds + 1] = s
	end
	function o:Fire(input, param, delay)
		T("Fire:" .. input)
		self.fires = self.fires or {}
		self.fires[#self.fires + 1] = input
	end
	function o:Health() return self.hp or 10 end
	function o:GetMaxHealth() return self.maxhp or 10 end
	function o:GetPos() return { x = 0, y = 0, z = 0, z0 = 0 } end
	function o:GetName() return self.name or "box1" end
	function o:GetHolder() return self.holder, self.holderstatus end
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

local GMF = { ZombieEscape = false, NoPropDamageFromHumanMelee = false }

-- ---------------------------------------------------------------------------
-- 1) 类别派发优先级与匹配
-- ---------------------------------------------------------------------------
do
	TraceReset()
	local prop = FakeEnt({ class = "prop_physics", PropHealth = 100, TotalHealth = 100 })
	local a = FakeAttacker({})
	local d = FakeDmg(10)
	eq(OH.TryHandle(prop, a, {}, d, GMF), OH.HANDLED, "脆弱道具被 VulnerableProp 命中")

	local unknown = FakeEnt({ class = "func_wall" })
	eq(OH.TryHandle(unknown, a, {}, d, GMF), nil, "未知类别返回 nil（交给后续规则）")

	-- 有 PropHealth 的物理箱：原 elseif 铜序 PropHealth 在前 → 走脆弱道具路径
	local box = FakeEnt({ class = "func_physbox", PropHealth = 40, TotalHealth = 40 })
	eq(OH.TryHandle(box, a, {}, d, GMF), OH.HANDLED, "PropHealth 优先于 func_physbox")
	eq(box.Heal, nil, "脆弱道具路径不动 Heal 池")
end

-- ---------------------------------------------------------------------------
-- 2) 脆弱道具：守卫 / 反破坏顺序 / 簿记 / 易碎变色 / 碎裂
-- ---------------------------------------------------------------------------
do
	-- 守卫 1：_PROPBROKEN 直接免伤
	TraceReset()
	local ent = FakeEnt({ PropHealth = 100, TotalHealth = 100, _PROPBROKEN = true })
	local d = FakeDmg(10)
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, d, GMF), OH.ABORT, "_PROPBROKEN 守卫中止")
	eq(d:GetDamage(), 0, "_PROPBROKEN 守卫把伤害归零")

	-- 守卫 2：人类近战拆家被 NoPropDamageFromHumanMelee 挡下
	ent = FakeEnt({ PropHealth = 100, TotalHealth = 100 })
	d = FakeDmg(10)
	local gmf = { NoPropDamageFromHumanMelee = true }
	local human = FakeAttacker({ isplayer = true, team = TEAM_HUMAN })
	local melinf = { IsMelee = true }
	eq(OH.TryHandle(ent, human, melinf, d, gmf), OH.ABORT, "人类近战守卫中止")
	eq(d:GetDamage(), 0, "人类近战守卫把伤害归零")

	-- 反破坏顺序：ShouldAntiGrief → AntiGrief → 扣血 → 变色（碎裂前）
	TraceReset()
	__ANTIGRIEF_YES = false
	ent = FakeEnt({ PropHealth = 100, TotalHealth = 100 })
	d = FakeDmg(30)
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, d, GMF), OH.HANDLED, "脆弱道具正常受击")
	eq(TraceString(), "ShouldAntiGrief,Color", "ShouldAntiGrief(false) 后不变地扣血变色")
	eq(ent.PropHealth, 70, "回血簿记：PropHealth 100-30")
	eq(ent.col.g, 255 * 0.7, "易碎变色：70/100")

	TraceReset()
	__ANTIGRIEF_YES = true
	ent = FakeEnt({ PropHealth = 100, TotalHealth = 100 })
	local atk = FakeAttacker({ antigrief_zero = true })
	d = FakeDmg(30)
	eq(OH.TryHandle(ent, atk, {}, d, GMF), OH.ABORT, "反破坏罚没伤害后中止")
	eq(TraceString(), "ShouldAntiGrief,AntiGrief", "反破坏顺序：判定 → 罚没 → 中止")
	eq(ent.PropHealth, 100, "罚没后不再扣血")
	eq(atk.antigrief_arg, nil, "脆弱道具 AntiGrief 第二参为空")

	-- 反破坏基准 = 扣血前的 PropHealth
	local basis
	gamemode.Call = function(name, ...)
		T(name)
		if name == "ShouldAntiGrief" then basis = select(4, ...) return false end
	end
	ent = FakeEnt({ PropHealth = 100, TotalHealth = 100 })
	OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(30), GMF)
	eq(basis, 100, "反破坏基准取扣血前 PropHealth")
	gamemode.Call = function(name, ...) T(name) return name == "ShouldAntiGrief" and __ANTIGRIEF_YES or nil end

	-- 碎裂阈值：碎裂当帧走爆炸 + break + PropBroken，且不变色
	TraceReset()
	__ANTIGRIEF_YES = false
	ent = FakeEnt({ PropHealth = 30, TotalHealth = 30 })
	d = FakeDmg(30)
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, d, GMF), OH.HANDLED, "脆弱道具碎裂帧处理")
	eq(ent.color_calls or 0, 0, "脆弱道具碎裂当帧不变色")
	eq(TraceString(), "ShouldAntiGrief,Effect:Explosion,Fire:break,PropBroken", "碎裂顺序：爆炸 + break + PropBroken")
end

-- ---------------------------------------------------------------------------
-- 3) 旋转门（func_door_rotating）：守卫 / 大门上限 / 反破坏后音效 / 碎裂
-- ---------------------------------------------------------------------------
do
	TraceReset()
	local ent = FakeEnt({ damagefilter = "invul" })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), GMF), OH.ABORT, "invul 门免伤")

	ent = FakeEnt({ Broken = true })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), GMF), OH.ABORT, "已碎门免伤")

	ent = FakeEnt({})
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), { ZombieEscape = true }), OH.ABORT, "ZE 模式门免伤")

	ent = FakeEnt({ br = 81 })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), GMF), OH.ABORT, "大门（br>80）不入池")

	-- 反破坏顺序：判定 →（可能罚没）→ 撞门音效 → 扣血变色
	TraceReset()
	__ANTIGRIEF_YES = false
	ent = FakeEnt({ br = 40 })
	local atk = FakeAttacker({ isplayer = true, team = TEAM_UNDEAD })
	local d = FakeDmg(25)
	eq(OH.TryHandle(ent, atk, {}, d, GMF), OH.HANDLED, "旋转门正常受击")
	eq(TraceString(), "ShouldAntiGrief,Sound,Color", "旋转门顺序：反破坏 → 音效 → 变色")
	eq(ent.Heal, 40 * 35 - 25, "门血量池：br*35 折血再扣伤害")
	eq(ent.TotalHeal, 40 * 35, "门血量上限固定")

	-- 僵尸重击才出声：人类打门无声
	TraceReset()
	ent = FakeEnt({ br = 40 })
	local human = FakeAttacker({ isplayer = true, team = TEAM_HUMAN })
	OH.TryHandle(ent, human, {}, FakeDmg(25), GMF)
	eq(TraceString(), "ShouldAntiGrief,Color", "人类打门不出撞门声")

	-- 碎裂：碎裂当帧先变色再走金属碎裂动作
	TraceReset()
	__ANTIGRIEF_YES = true
	ent = FakeEnt({ br = 1 })
	atk = FakeAttacker({ antigrief_zero = true })
	d = FakeDmg(35)
	eq(OH.TryHandle(ent, atk, {}, d, GMF), OH.ABORT, "反破坏罚没后中止（门）")
	eq(atk.antigrief_calls, 1, "门也走反破坏")
	eq(atk.antigrief_arg, nil, "门 AntiGrief 第二参为空")

	TraceReset()
	__ANTIGRIEF_YES = false
	ent = FakeEnt({ br = 1 })
	d = FakeDmg(35)
	eq(OH.TryHandle(ent, FakeAttacker({ isplayer = true, team = TEAM_UNDEAD }), {}, d, GMF), OH.HANDLED, "旋转门碎裂帧处理")
	eq(ent.color_calls, 1, "门碎裂当帧先变色")
	eq(TraceString(), "ShouldAntiGrief,Sound,Color,Sound,Fire:unlock,Fire:open,Fire:break,Fire:kill", "门碎裂动作序列")
	eq(ent.Broken, true, "碎裂后标记 Broken")
end

-- ---------------------------------------------------------------------------
-- 4) 道具门（prop_door_rotating）：锁定门 / 音效在反破坏前 / 碎裂甩残骸
-- ---------------------------------------------------------------------------
do
	TraceReset()
	local ent = FakeEnt({ class = "prop_door_rotating", spawnflags = 2048, locked = true })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), GMF), OH.ABORT, "锁定门免伤")

	-- 音效在反破坏之前（与旋转门相反 —— 原实现顺序差异必须保留）
	TraceReset()
	__ANTIGRIEF_YES = false
	ent = FakeEnt({ class = "prop_door_rotating", br = 20 })
	eq(OH.TryHandle(ent, FakeAttacker({ isplayer = true, team = TEAM_UNDEAD }), {}, FakeDmg(25), GMF), OH.HANDLED, "道具门正常受击")
	eq(TraceString(), "Sound,ShouldAntiGrief,Color", "道具门顺序：音效 → 反破坏 → 变色")

	-- ZE 模式：音效照出、随后中止（原实现顺序差异必须保留）
	TraceReset()
	ent = FakeEnt({ class = "prop_door_rotating", br = 20 })
	eq(OH.TryHandle(ent, FakeAttacker({ isplayer = true, team = TEAM_UNDEAD }), {}, FakeDmg(25), { ZombieEscape = true }), OH.ABORT, "ZE 模式道具门中止")
	eq(TraceString(), "Sound", "ZE 模式道具门仍先出声")

	-- 碎裂组合：BreakDoor + DoorDebris
	local debris_called = 0
	local real_debris = OH.DoorDebris
	OH.DoorDebris = function(e, a, d) debris_called = debris_called + 1 end
	TraceReset()
	ent = FakeEnt({ class = "prop_door_rotating", br = 1 })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(35), GMF), OH.HANDLED, "道具门碎裂帧处理")
	eq(debris_called, 1, "道具门碎裂额外甩残骸")
	eq(ent.Broken, true, "道具门碎裂后标记 Broken")
	OH.DoorDebris = real_debris
end

-- ---------------------------------------------------------------------------
-- 5) func_breakable：引擎血量池 / AntiGrief true 变体 / 占位物在反破坏后排除
-- ---------------------------------------------------------------------------
do
	TraceReset()
	__ANTIGRIEF_YES = true
	local ent = FakeEnt({ class = "func_breakable", hp = 50, maxhp = 100 })
	local atk = FakeAttacker({})
	eq(OH.TryHandle(ent, atk, {}, FakeDmg(30), GMF), OH.HANDLED, "func_breakable 受击")
	eq(atk.antigrief_arg, true, "func_breakable AntiGrief 第二参为 true")
	eq(ent.hp, 50, "引擎血量池不在钩子里代扣")
	eq(ent.color_calls, 1, "func_breakable 变色走引擎当前血量")

	-- 占位物（0/1 血）在反破坏之后才排除（顺序与原实现一致）
	TraceReset()
	__ANTIGRIEF_YES = true
	ent = FakeEnt({ class = "func_breakable", hp = 0, maxhp = 1 })
	atk = FakeAttacker({})
	eq(OH.TryHandle(ent, atk, {}, FakeDmg(30), GMF), OH.ABORT, "占位物中止")
	eq(TraceString(), "ShouldAntiGrief,AntiGrief", "占位物在反破坏判定之后才排除")
	eq(ent.color_calls or 0, 0, "占位物不变色")
end

-- ---------------------------------------------------------------------------
-- 6) func_physbox：holder 脱手 / IgnoreZEProtect / 铰链拆解续命
-- ---------------------------------------------------------------------------
do
	TraceReset()
	__ANTIGRIEF_YES = false
	local removed = 0
	local status = { Remove = function() removed = removed + 1 end }
	local ent = FakeEnt({ class = "func_physbox_box", holder = {}, holderstatus = status, br = 10 })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), GMF), OH.HANDLED, "物理箱受击")
	eq(removed, 1, "被持有时先脱手（holder status 移除）")
	eq(ent.Heal, 10 * 35 - 10, "物理箱血量池：br*35 再扣伤害")

	ent = FakeEnt({ class = "func_physbox_box", br = 10 })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), { ZombieEscape = true }), OH.ABORT, "ZE 模式物理箱中止")

	ent = FakeEnt({ class = "func_physbox_box", br = 10, IgnoreZEProtect = true })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(10), { ZombieEscape = true }), OH.HANDLED, "IgnoreZEProtect 物理箱在 ZE 仍受击")

	-- 碎裂：有铰链先拆轴回血 120 续命（不 break）；拆完才 break
	HINGES = {}
	local hinge_removed = 0
	HINGES = {
		{
			GetKeyValues = function() return { attach1 = "box1", attach2 = "anchor" } end,
			Remove = function() hinge_removed = hinge_removed + 1 end,
		},
	}
	ent = FakeEnt({ class = "func_physbox_box", name = "box1", br = 1 })
	TraceReset()
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(35), GMF), OH.HANDLED, "物理箱碎裂帧处理")
	eq(hinge_removed, 1, "铰链轴被拆除")
	eq(ent.Heal, 1 * 35 - 35 + 120, "拆轴回血 120 续命")
	eq(ent.fires, nil, "拆轴续命时不 break")

	HINGES = {}
	ent = FakeEnt({ class = "func_physbox_box", name = "box1", br = 1 })
	eq(OH.TryHandle(ent, FakeAttacker({}), {}, FakeDmg(35), GMF), OH.HANDLED, "物理箱无轴碎裂帧处理")
	eq(ent.fires and ent.fires[1], "break", "无铰链轴时才 break")
end

-- ---------------------------------------------------------------------------
-- 7) BreakProp / BreakDoor 公共件本体
-- ---------------------------------------------------------------------------
do
	TraceReset()
	local ent = FakeEnt({ PropHealth = 0, TotalHealth = 30 })
	OH.BreakProp(ent, FakeAttacker({}))
	eq(EFFECTS[#EFFECTS], "Explosion", "脆弱道具碎裂出爆炸特效")

	TraceReset()
	ent = FakeEnt({})
	OH.BreakDoor(ent)
	eq(ent.sounds[1], "Breakable.Metal", "门碎裂出金属碎裂声")
	eq(ent.Broken, true, "门碎裂标记 Broken")
end

print(string.format("test_objecthealth: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
