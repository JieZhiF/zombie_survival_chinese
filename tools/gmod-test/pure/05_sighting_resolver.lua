-- ============================================================================
-- 05_sighting_resolver.lua — 工单 05 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：三种字段拼写（表字段 / 扁平字段 / 经典狙击遗留字段）的优先级规则、
--       冲突取舍、经典狙隔离处理、经典遮罩 / 普通机瞄两种模式的唯一答案。
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/05_sighting_resolver.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

-- 通过脚本自身路径定位 resolver 实现（sh_sighting.lua 无 GMod API 调用，可直接 dofile）
local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local RESOLVER = here .. "/../../../gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_sighting.lua"

SWEP = {} -- sh_sighting.lua 会向 SWEP 表挂 adapter 方法
dofile(RESOLVER)

assert(type(ZSSighting) == "table" and type(ZSSighting.Resolve) == "function", "ZSSighting.Resolve 未加载")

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
	return math.abs(a - b) < 1e-9
end

local function checkf(a, b, msg)
	check(near(a, b), string.format("%s (期望 %.6f，实际 %.6f)", msg, b, a))
end

-- ---------------------------------------------------------------- 三种拼写
-- 1) 表字段：IronSights.Magnification（统一 sighting 配置）
local r = ZSSighting.Resolve({ IronSights = { Magnification = 2 } }, { zoom_scale = 1 })
check(r.mode == "ads", "表字段 → 普通机瞄模式")
checkf(r.fovmult, 1 - (1 - 1 / (2 * 0.95)) * 1, "表字段倍率 2 → FOV 目标（除法语义 FOV÷(mag×0.95)）")
checkf(r.zoom, 1 / r.fovmult, "表字段 → zoom 与 fovmult 同源")

-- 2) 扁平字段：ADSMagnification（基座默认 1.15 同拼写）
r = ZSSighting.Resolve({ ADSMagnification = 1.5 }, { zoom_scale = 1 })
checkf(r.fovmult, 1 - (1 - 1 / (1.5 * 0.95)) * 1, "扁平字段倍率 1.5 → FOV 目标")

-- 3) 经典狙击遗留字段：IronsightsMultiplier（FOV 倍率语义）
r = ZSSighting.Resolve({ IronsightsMultiplier = 0.5 }, { zoom_scale = 1 })
checkf(r.fovmult, 0.5, "遗留字段兜底（FOV 倍率语义 0.5）")

-- 全部未声明 → 旧默认 0.6
r = ZSSighting.Resolve({}, { zoom_scale = 1 })
checkf(r.fovmult, 0.6, "无声明 → 旧默认 0.6 兜底")

-- ---------------------------------------------------------- 冲突取舍（优先级）
r = ZSSighting.Resolve({
	IronSights = { Magnification = 2 },
	ADSMagnification = 1.5,
	IronsightsMultiplier = 0.25,
}, { zoom_scale = 1 })
checkf(r.fovmult, 1 - (1 - 1 / (2 * 0.95)) * 1, "表字段 > 扁平字段 > 遗留字段（三者齐全取表字段）")

r = ZSSighting.Resolve({ ADSMagnification = 1.5, IronsightsMultiplier = 0.25 }, { zoom_scale = 1 })
checkf(r.fovmult, 1 - (1 - 1 / (1.5 * 0.95)) * 1, "扁平字段 > 遗留字段（两者齐全取扁平字段）")

r = ZSSighting.Resolve({ IronSights = { Magnification = 2 }, ADSMagnification = 1.5 }, { zoom_scale = 1 })
checkf(r.fovmult, 1 - (1 - 1 / (2 * 0.95)) * 1, "表字段 > 扁平字段（两者齐全取表字段）")

-- 非数字表键回退下一级拼写
r = ZSSighting.Resolve({ IronSights = { Magnification = "abc" }, ADSMagnification = 1.5 }, { zoom_scale = 1 })
checkf(r.fovmult, 1 - (1 - 1 / (1.5 * 0.95)) * 1, "表字段非法 → 回退扁平字段")

-- 表字段为 0 → 不放大（与旧实现同判：不走 1/mag 除法，落遗留兜底）
r = ZSSighting.Resolve({ IronSights = { Magnification = 0 }, IronsightsMultiplier = 0.5 }, { zoom_scale = 1 })
checkf(r.fovmult, 0.5, "表字段 0 → 落遗留兜底")

-- ------------------------------------------------------ 经典狙隔离处理（0.25 例外）
-- 表/扁平字段齐全但处于经典遮罩分支：遗留字段是唯一来源，不参与通用优先级
r = ZSSighting.Resolve({
	Scoped = true,
	IronSights = { Magnification = 1.15 },
	ADSMagnification = 1.15,
	IronsightsMultiplier = 0.25,
}, { zoom_scale = 1 })
check(r.mode == "classic", "Scoped → 经典遮罩模式")
checkf(r.fovmult, 0.25, "经典狙遗留字段 0.25 隔离生效（表/扁平字段不参与）")
checkf(r.zoom, 4, "经典狙 zoom = 1/fovmult（原版 4× 深缩放手感）")

-- 未声明遗留字段 → 回退原版默认 0.25（4× 深缩放）
r = ZSSighting.Resolve({ Scoped = true }, { zoom_scale = 1 })
checkf(r.fovmult, 0.25, "经典狙未声明遗留字段 → 回退原版 0.25")

-- ------------------------------------------------------- 模式级缩放与禁镜
r = ZSSighting.Resolve({ ADSMagnification = 1.5 }, { zoom_scale = 0.5 })
checkf(r.fovmult, 1 - (1 - 1 / (1.5 * 0.95)) * 0.5, "GAMEMODE.IronsightZoomScale 折进 FOV 目标")

r = ZSSighting.Resolve({
	Scoped = true,
	IronsightsMultiplier = 0.25,
}, { scopes_blocked = true, zoom_scale = 1 })
check(r.mode == "ads", "DisableScopes → 经典狙回退普通机瞄路径")
checkf(r.fovmult, 0.25, "禁镜时不进经典分支，遗留字段走通用兜底（FOV 倍率语义）")

r = ZSSighting.Resolve({ Scoped = true }, { scopes_blocked = true, zoom_scale = 1 })
checkf(r.fovmult, 0.6, "禁镜且无任何拼写 → 0.6 旧默认兜底")

-- ---------------------------------------------------------------- adapter 出口
-- SWEP:GetSighting 收集运行时上下文喂纯解析；这里用同形普通表验证组装
GAMEMODE = { IronsightZoomScale = 1 }
local fake = {
	Scoped = true,
	IronsightsMultiplier = 0.25,
}
r = SWEP.GetSighting(fake)
check(r.mode == "classic" and near(r.fovmult, 0.25), "adapter：经典狙 0.25 例外经唯一出口生效")

GAMEMODE = { IronsightZoomScale = 1, DisableScopes = true }
r = SWEP.GetSighting(fake)
check(r.mode == "ads", "adapter：DisableScopes 传递到解析")

if failures > 0 then
	print(string.format("\n%d 个断言失败", failures))
	os.exit(1)
end
print("\n全部断言通过")
os.exit(0)
