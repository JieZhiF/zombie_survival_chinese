-- ============================================================================
-- weapon_zs_zombie/sh_attackprofile.lua - 僵尸攻击档案（module）
-- 僵尸职业（gamemode/zombieclasses/CLASS.Attack）是攻击数据的唯一声明处；
-- 配套爪武器（weapon_zs_*）经本模块解析职业档案，成为薄 adapter——近战伤害 /
-- 攻速等不再在职业与爪武器各写一遍。
--
-- [interface] ZSZombieAttack.Resolve(class_attack, weapon) —— 纯逻辑（不触碰
--   GMod API，可被纯 luajit 单测直接 dofile）。职业档案优先，武器遗留字段兜底
--   （未迁移爪武器行为完全不变）。
-- [adapter]   weapon_zs_zombie/shared.lua 的 SWEP:GetAttackProfile()。
--   [显式耦合] 只有声明 SWEP.AttackFromClass = true 的爪武器才从持有者职业解析
--   （迁移范本的 adapter 标记）；未声明的武器只走遗留字段——避免职业继承链
--   （如 chilled_ghoul 继承 ghoul 的 Attack 表）误伤未迁移武器。
--
-- [CLASS.Attack 档案字段（全部可选；缺省 = 武器遗留字段 / 基座默认）]
--   damage             近战单次伤害
--   damage_vs_props    对道具伤害（缺省 = damage）
--   force_scale        击退力度倍率
--   slow_down_scale    攻击时对持枪者的减速倍率
--   enfeeble_mul       虚弱状态时长换算（秒/点伤害）
--   delay              攻速：两次挥击间隔（秒）
--   reach / size       挥击距离 / 判定体积
--   sounds             吼叫样板（归基础武器配置行为消费）：
--     alert = { "路径", 等级, 音调下限, 音调上限 }  警戒吼叫
--     idle  = { ... }                              空闲吼叫（缺省 = alert）
--     attack= { ... }                              挥击吼叫
-- ============================================================================

ZSZombieAttack = ZSZombieAttack or {}

local function num_or(v, fallback)
	local n = tonumber(v)
	if n == nil then return fallback end
	return n
end

local function copy_sound(s)
	if type(s) ~= "table" then return s end
	return { s[1], s[2], s[3], s[4] }
end

-- [纯解析] class_attack（CLASS.Attack）> weapon（遗留字段同形表）> 基座默认
function ZSZombieAttack.Resolve(class_attack, weapon)
	local a = class_attack or {}
	local w = weapon or {}

	local damage = num_or(a.damage, num_or(w.MeleeDamage, 24))
	local profile = {
		damage = damage,
		damage_vs_props = num_or(a.damage_vs_props, num_or(w.MeleeDamageVsProps, damage)),
		force_scale = num_or(a.force_scale, num_or(w.MeleeForceScale, 1)),
		-- 缺省 nil = 未声明（外部消费点自带 or 缺省，如 SlowDownScale 的 or 1）
		slow_down_scale = num_or(a.slow_down_scale, num_or(w.SlowDownScale, nil)),
		enfeeble_mul = num_or(a.enfeeble_mul, num_or(w.EnfeebleDurationMul, nil)),
		delay = num_or(a.delay, num_or((w.Primary and w.Primary.Delay) or nil, 1.2)),
		reach = num_or(a.reach, num_or(w.MeleeReach, 48)),
		size = num_or(a.size, num_or(w.MeleeSize, 4.5)),
	}

	local sounds = a.sounds or {}
	profile.sounds = {
		alert = copy_sound(sounds.alert),
		idle = copy_sound(sounds.idle) or copy_sound(sounds.alert),
		attack = copy_sound(sounds.attack),
	}

	-- 对道具伤害是否显式声明（职业档案）：未显式时道具伤害沿用缩放后的实际伤害
	--（旧版仅显式声明的爪武器才以固定值替换）
	profile.props_explicit = a.damage_vs_props ~= nil

	return profile
end

-- [纯工具] 发声参数三元组归一（{ 路径, 等级, 音调下限, 音调上限 }，音调随机取区间）
function ZSZombieAttack.SoundPitchRange(soundtab)
	if type(soundtab) ~= "table" then return soundtab, 75, 100 end
	return soundtab[1], soundtab[2] or 75, soundtab[3] or 100, soundtab[4] or soundtab[3] or 100
end
