-- ============================================================================
-- sh_effects.lua - 枪口粒子（PCF）注册与选择（移植自 ARC9 particles/）
-- 负责：加载 ARC9 的两个枪口焰 PCF、预缓存常用粒子系统、
--       提供 HoldType → 通用枪口粒子的自动映射（可被 SWEP.MuzzleParticle 覆写）
-- 消费方：zs_muzzleflash 特效（框架开火的统一第一人称枪口焰）
-- ============================================================================

game.AddParticles("particles/arc9_fas_muzzleflashes.pcf")
game.AddParticles("particles/arc9_muzzleflashes_test_b.pcf")

-- 按类型通用的枪口粒子（与 ARC9 同名，观感即 ARC9 原版）
local precache = {
	"muzzleflash_pistol",
	"muzzleflash_pistol_deagle",
	"muzzleflash_smg",
	"muzzleflash_ar",
	"muzzleflash_shotgun",
	"muzzleflash_slug",
	"muzzleflash_lmg",
	"muzzleflash_dmr",
	"muzzleflash_suppressed",
	"muzzleflash_ak47",
	"muzzleflash_ak74",
	"muzzleflash_mp5",
	"muzzleflash_m3",
	"muzzleflash_g3",
	"muzzleflash_FAMAS",
	-- 蓝色/等离子枪口粒子（weapon_zs_citadel 等使用）
	"new_muzzle_center_blue",
	"muzzle_glow_blue",
	"muzzle_trace_blue",
}
for _, name in ipairs(precache) do
	PrecacheParticleSystem(name)
end

-- HoldType → 通用粒子映射（ZS 武器的 HoldType 与 ARC9 武器类型天然对应）
local holdmap = {
	pistol = "muzzleflash_pistol",
	revolver = "muzzleflash_pistol_deagle",
	smg = "muzzleflash_smg",
	ar2 = "muzzleflash_ar",
	rifle = "muzzleflash_ar",
	shotgun = "muzzleflash_shotgun",
	duel = "muzzleflash_pistol",
}

function SWEP:GetMuzzleParticle()
	-- 逐枪覆写优先（如 akbar 可设 SWEP.MuzzleParticle = "muzzleflash_ak47"）
	if self.MuzzleParticle ~= nil then return self.MuzzleParticle end
	return holdmap[self.HoldType] or "muzzleflash_ar"
end

-- ==== GetMuzzleLight - 枪口动态光参数（作者可覆写）====
-- 优先级：QCAs.muzzle.light（按锚点独立调）→ SWEP.MuzzleLight（整把枪）→ ARC9 原值。
-- 未声明的字段逐项回退，所以只写一个 r 也能生效。
-- 声明方式（两处任选）：
--   SWEP.QCAs = { muzzle = { bone = "...", pos = ..., ang = ...,
--                  light = { r = 255, g = 200, b = 60, Size = 320 } } }
--   SWEP.MuzzleLight = { r = 244, g = 209, b = 66,
--                        Brightness = 2, Decay = 2500, Size = 256, DieTime = 0.1 }
-- light = false 可整体关掉该武器的枪口光（粒子不受影响）。
-- 位置永远取自 QCA/附件解析结果，本表只管颜色与强度。
local MUZZLE_LIGHT_DEFAULT = {
	r = 244, g = 209, b = 66,
	Brightness = 2,
	Decay = 2500,
	Size = 256,
	DieTime = 0.1,
}

local function clamp01_255(v, fallback)
	if not isnumber(v) then return fallback end
	return math.Clamp(math.floor(v + 0.5), 0, 255)
end

-- 单表 → 完整结构，逐字段回退；src 为 nil/非表 时整表用默认值
local function normalizeLight(src, d)
	if istable(src) then
		return {
			r = clamp01_255(src.r, d.r),
			g = clamp01_255(src.g, d.g),
			b = clamp01_255(src.b, d.b),
			-- 亮度/衰减为正量，低于下限视为无效（DynamicLight 接受 0 但无意义）
			Brightness = isnumber(src.Brightness) and math.max(src.Brightness, 0) or d.Brightness,
			Decay = isnumber(src.Decay) and math.max(src.Decay, 1) or d.Decay,
			Size = isnumber(src.Size) and math.max(src.Size, 1) or d.Size,
			DieTime = isnumber(src.DieTime) and math.max(src.DieTime, 0.01) or d.DieTime,
		}
	end
	return {
		r = d.r, g = d.g, b = d.b,
		Brightness = d.Brightness, Decay = d.Decay, Size = d.Size, DieTime = d.DieTime,
	}
end

function SWEP:GetMuzzleLight()
	-- 锚点级 light 来源有两处：武器自己的 QCAs.muzzle.light，或模型表里
	-- 该视模型的 light（模型表条目也可带 light，见 sh_qca.lua 的 MODEL_ANCHORS）。
	-- 武器自身声明优先；都没有时 anchorLight 为 nil，走整枪/默认值。
	local anchor = self.QCAs and self.QCAs.muzzle
	local anchorLight = anchor and anchor.light
	local modelRec = self.MODEL_ANCHORS and self.ViewModel and self.MODEL_ANCHORS[self.ViewModel]
	if not anchorLight and modelRec then anchorLight = modelRec.light end

	local gunLight = self.MuzzleLight

	-- [关闭开关] 任一层显式写 false 即关灯
	if gunLight == false or anchorLight == false then return nil end

	-- 逐层叠加：默认 ← 整枪覆盖 ← 锚点覆盖
	local base = normalizeLight(gunLight, MUZZLE_LIGHT_DEFAULT)
	return normalizeLight(anchorLight, base)
end
