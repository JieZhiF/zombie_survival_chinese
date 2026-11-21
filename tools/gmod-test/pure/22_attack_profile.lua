-- ============================================================================
-- 22_attack_profile.lua — 工单 22 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：攻击档案解析（ZSZombieAttack.Resolve）——职业档案优先、武器遗留字段兜底、
--      基座默认、nil 语义、对道具伤害显式声明位、吼叫样板归一；
--      并以表格断言迁移范本（ghoul / elder_ghoul / noxious_ghoul）的档案数值。
--
-- 运行：luajit tools/gmod-test/pure/22_attack_profile.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local MOD = here .. "/../../../gamemodes/zombiesurvival/entities/weapons/weapon_zs_zombie/sh_attackprofile.lua"

dofile(MOD)

assert(type(ZSZombieAttack) == "table" and type(ZSZombieAttack.Resolve) == "function", "ZSZombieAttack.Resolve 未加载")

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

local function near(a, b)
	return a ~= nil and b ~= nil and math.abs(a - b) < 1e-9
end

-- ---------------------------------------------------------------- 优先级与兜底
local p = ZSZombieAttack.Resolve({ damage = 32 }, { MeleeDamage = 19 })
check(p.damage == 32, "职业档案优先于武器遗留字段")

p = ZSZombieAttack.Resolve(nil, { MeleeDamage = 19, MeleeForceScale = 0.5, MeleeReach = 40 })
check(p.damage == 19 and p.force_scale == 0.5 and p.reach == 40, "无职业档案 → 武器遗留字段兜底（未迁移行为不变）")

p = ZSZombieAttack.Resolve(nil, nil)
check(p.damage == 24 and near(p.delay, 1.2) and p.reach == 48 and p.size == 4.5,
	"全缺省 → 基座默认（24 / 1.2 / 48 / 4.5）")

p = ZSZombieAttack.Resolve(nil, { Primary = { Delay = 0.5 } })
check(near(p.delay, 0.5), "攻速兜底读 Primary.Delay")

-- nil 语义：未声明不覆写（外部消费点自带 or 缺省，如 SlowDownScale 的 or 1）
p = ZSZombieAttack.Resolve(nil, nil)
check(p.slow_down_scale == nil and p.enfeeble_mul == nil, "未声明的减速/虚弱换算保持 nil（不覆写外部缺省）")
check(ZSZombieAttack.Resolve({ slow_down_scale = 0.25 }, nil).slow_down_scale == 0.25, "声明的减速倍率透传")

-- 对道具伤害：显式声明位（未显式 = 道具沿用缩放后伤害，旧版行为）
p = ZSZombieAttack.Resolve({ damage = 19 }, nil)
check(p.props_explicit == false and p.damage_vs_props == 19, "未显式 damage_vs_props → 道具沿用伤害（ghoul 形态）")
p = ZSZombieAttack.Resolve({ damage = 32, damage_vs_props = 24 }, nil)
check(p.props_explicit == true and p.damage_vs_props == 24, "显式 damage_vs_props → 固定道具伤害（noxious 形态）")

-- ---------------------------------------------------------------- 吼叫样板归一
p = ZSZombieAttack.Resolve({ sounds = {
	alert = { "npc/fast_zombie/fz_alert_close1.wav", 75, 70, 80 },
	attack = { "npc/fast_zombie/leap1.wav", 74, 110, 130 },
} }, nil)
check(p.sounds.alert[1] == "npc/fast_zombie/fz_alert_close1.wav", "警戒吼叫透传")
check(p.sounds.idle[1] == "npc/fast_zombie/fz_alert_close1.wav", "空闲吼叫缺省回落警戒吼叫（旧 PlayIdleSound = PlayAlertSound）")
check(p.sounds.attack[3] == 110 and p.sounds.attack[4] == 130, "挥击吼叫音调区间透传")
check(p.sounds.alert ~= ZSZombieAttack.Resolve({ sounds = { alert = { "x" } } }, nil).sounds.alert, "发声参数表深拷贝隔离")
check(ZSZombieAttack.Resolve(nil, nil).sounds.alert == nil, "无声明 → 基础武器走原版吼叫默认")

local path, level, pmin, pmax = ZSZombieAttack.SoundPitchRange(p.sounds.alert)
check(path == "npc/fast_zombie/fz_alert_close1.wav" and level == 75 and pmin == 70 and pmax == 80,
	"发声参数归一（路径/等级/音调区间）")

-- ------------------------------------------------ 迁移范本数值（ghoul 家族三档案）
local GHOUl_SOUNDS = {
	alert = { "npc/fast_zombie/fz_alert_close1.wav", 75, 70, 80 },
	idle = { "npc/fast_zombie/fz_alert_close1.wav", 75, 70, 80 },
	attack = { "npc/fast_zombie/leap1.wav", 74, 110, 130 },
}
local CASES = {
	{ name = "ghoul", attack = {
		damage = 19, force_scale = 0.5, slow_down_scale = 0.25, enfeeble_mul = 10 / 19,
		delay = 1.2, sounds = GHOUl_SOUNDS },
		expect = { damage = 19, props = 19, props_explicit = false, enfeeble = 10 / 19 } },
	{ name = "elder_ghoul", attack = {
		damage = 22, damage_vs_props = 22, force_scale = 0.5, slow_down_scale = 0.25,
		delay = 1.2, sounds = GHOUl_SOUNDS },
		expect = { damage = 22, props = 22, props_explicit = true } },
	{ name = "noxious_ghoul", attack = {
		damage = 32, damage_vs_props = 24, force_scale = 0.5, slow_down_scale = 0.25,
		enfeeble_mul = 10 / 32, delay = 1.2, sounds = GHOUl_SOUNDS },
		expect = { damage = 32, props = 24, props_explicit = true, enfeeble = 10 / 32 } },
}

for _, case in ipairs(CASES) do
	local r = ZSZombieAttack.Resolve(case.attack, nil)
	local e = case.expect
	check(r.damage == e.damage and r.damage_vs_props == e.props and r.props_explicit == e.props_explicit
		and (e.enfeeble == nil or near(r.enfeeble_mul, e.enfeeble))
		and near(r.force_scale, 0.5) and near(r.slow_down_scale, 0.25) and near(r.delay, 1.2)
		and r.sounds.alert[1] == "npc/fast_zombie/fz_alert_close1.wav"
		and r.sounds.attack[1] == "npc/fast_zombie/leap1.wav",
		string.format("范本档案 %s：伤害/道具伤害/攻速/吼叫逐项一致", case.name))
end

if failures > 0 then
	print(string.format("\n%d 个断言失败", failures))
	os.exit(1)
end
print("\n全部断言通过")
os.exit(0)
