-- ============================================================================
-- weapon_zs_base/sh_sighting.lua - 瞄具倍率 resolver（module）
-- 有效放大量只在本文件解析一次，base 给出唯一答案（effective zoom）：
-- FOV 目标与鼠标灵敏度两个消费者读同一答案，不再各自推导缩放。
--
-- [interface] ZSSighting.Resolve(w, ctx) —— 纯逻辑实现（不触碰任何 GMod API，
--   可被纯 luajit 单测直接 dofile 断言）。输入武器同形表 + 运行时上下文，
--   输出唯一答案 record：{ mode, fovmult, zoom }。
-- [adapter]   SWEP:GetSighting() —— 收集运行时状态喂给纯解析；武器实例唯一出口。
--
-- [字段拼写优先级 · resolver 内部实现，调用方不得再自行推导]
--   1) 表字段   self.IronSights.Magnification —— 统一 sighting 配置（ARC9 形式，
--      基座默认 1.15 即经此声明）
--   2) 扁平字段 self.ADSMagnification —— 遗留拼写，仅作未迁移第三方配置的回退
--      （本仓库武器文件已不再声明）
--   3) 经典狙击遗留字段 self.IronsightsMultiplier —— 语义是 FOV 倍率而非放大
--      倍数（原版 0.25 = 4× 深缩放），解析时按 FOV 倍率语义消费。
--   [隔离处理] 遗留字段仅在经典狙击遮罩分支（Scoped）作为首选来源
--   （原版遮罩手感必须保留）；通用 ADS 路径里它排在表/扁平之后，仅作未迁移
--   第三方配置的兜底。除经典狙击合法例外（见 AGENTS.md ADS / 狙击镜 节）外，
--   武器文件一律不要再声明该字段。
--
-- [答案字段]
--   mode    —— "classic"（狙击镜遮罩深缩放）| "ads"（普通机瞄）
--   fovmult —— 完全瞄准时主视角 FOV 倍率目标（GetSmoothedFOVMult 的终点）
--   zoom    —— 有效放大（玩家感知总倍率）：鼠标灵敏度唯一缩放来源
-- ============================================================================

ZSSighting = ZSSighting or {}

-- 纯工具函数（不依赖 GMod 的 math.Clamp / istable，保持纯 luajit 可测）
local function clamp(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

local function max(a, b)
	if a > b then return a end
	return b
end

-- [纯解析核心] w：武器同形普通表；ctx：运行时上下文
--   ctx.scopes_blocked—— GAMEMODE.DisableScopes（全局禁镜）
--   ctx.zoom_scale    —— GAMEMODE.IronsightZoomScale（模式级变焦缩放）
-- 返回唯一答案 record（全新表，调用方可自由持有）
function ZSSighting.Resolve(w, ctx)
	ctx = ctx or {}

	local zoom_scale = ctx.zoom_scale or 1
	local scopes_blocked = ctx.scopes_blocked and true or false

	-- ---- 狙击镜遮罩分支（原版 ZS 观感）：深 FOV 缩放 + 全屏圆形遮罩
	-- 这里是经典狙击遗留字段的隔离消费点：表/扁平字段不参与本分支；
	-- 未声明时回退原版默认 0.25（4× 深缩放），无需再推导光学倍率
	if w.Scoped and not scopes_blocked then
		local deep = tonumber(w.IronsightsMultiplier) or 0.25
		local fovmult = 1 - (1 - deep) * zoom_scale

		return {
			mode = "classic",
			fovmult = fovmult,
			zoom = 1 / max(fovmult, 0.01),
		}
	end

	-- [ads] 普通机瞄：表字段 > 扁平字段（除法语义 FOV÷mag，×0.95 与 ARC9 同因子）
	local itab = type(w.IronSights) == "table" and w.IronSights or nil
	local magnification = (itab and tonumber(itab.Magnification))
		or tonumber(w.ADSMagnification)

	local fovmult
	if magnification and magnification > 0 then
		fovmult = 1 - (1 - clamp(1 / (magnification * 0.95), 0.05, 1)) * zoom_scale
	else
		-- 遗留字段兜底（未迁移第三方配置；语义为 FOV 倍率）
		fovmult = 1 - (1 - (w.IronsightsMultiplier or 0.6)) * zoom_scale
	end

	return {
		mode = "ads",
		fovmult = fovmult,
		zoom = 1 / max(fovmult, 0.01),
	}
end

-- [adapter] 收集运行时状态 → 纯解析 → 唯一答案（按输入快照缓存，消除 TranslateFOV 每帧建表）
-- 双端可调（当前消费者均在 client）
local _sightingCtx = { scopes_blocked = false, zoom_scale = 1 }

function SWEP:GetSighting()
	local gamemode_tab = GAMEMODE
	local scopes_blocked = (gamemode_tab and gamemode_tab.DisableScopes) and true or false
	local zoom_scale = (gamemode_tab and gamemode_tab.IronsightZoomScale) or 1
	local scoped = self.Scoped and true or false
	local itab = type(self.IronSights) == "table" and self.IronSights or nil
	local mag = (itab and itab.Magnification) or self.ADSMagnification
	local mult = self.IronsightsMultiplier

	local c = self._SightingCache
	if c and c.scopes_blocked == scopes_blocked and c.zoom_scale == zoom_scale
		and c.scoped == scoped and c.mag == mag and c.mult == mult then
		return c.result
	end

	_sightingCtx.scopes_blocked = scopes_blocked
	_sightingCtx.zoom_scale = zoom_scale
	local res = ZSSighting.Resolve(self, _sightingCtx)

	if not c then
		c = {}
		self._SightingCache = c
	end
	c.scopes_blocked = scopes_blocked
	c.zoom_scale = zoom_scale
	c.scoped = scoped
	c.mag = mag
	c.mult = mult
	c.result = res
	return res
end
