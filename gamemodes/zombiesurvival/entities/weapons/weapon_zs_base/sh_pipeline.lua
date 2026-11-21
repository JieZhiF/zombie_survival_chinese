-- ============================================================================
-- weapon_zs_base/sh_pipeline.lua - 开火/换弹 pipeline（module）
-- 开火/换弹的顺序不变量与字段握手收在本文件一处；武器文件只声明行为，不再
-- 覆写基础方法重演调用顺序，也不再依赖握手字段（m_bIdleFromAnim 等）的存在时机。
--
-- [interface] 纯逻辑（不触碰任何 GMod API，可被纯 luajit 单测直接 dofile）：
--   ZSFirePipeline.PlanFire(w, ctx)   —— 展开一次开火的有序阶段序列（含解析值）
--   ZSFirePipeline.PlanReload(w, ctx) —— 展开一次换弹的有序阶段序列
--   ZSFirePipeline.ResolveFireCost / ResolveFireRate / ResolveReloadTime
-- [adapter] sh_shoot.lua / sh_reload.lua / sh_think.lua 按 plan 逐一派发阶段。
--
-- [武器声明 hook（全部可选）]
--   SWEP.FireCost          number|false|function(self)->number|false|nil
--                          开火成本：nil=旧语义 TakeAmmo()（AmmoUse/RequiredClip）；
--                          number>0=TakePrimaryAmmo(n)；false/0=本次免费。
--                          [求值时机] 成本阶段派发时（门槛通过后）才求值——成本
--                          函数允许推进武器状态（如交替双管的免费/消耗翻转），
--                          空枪/门槛拦截的点击不得翻转状态
--   SWEP.FireRate          number|function(self)->number
--                          射速修饰乘数（叠乘在 GetFireDelay 状态修饰之后）
--   SWEP.FirePayload       function(self)->dmg, numshots, cone
--                          弹丸载荷；缺省 Primary.Damage / Primary.NumShots / GetCone()
--   SWEP.AutoReloadOnEmpty bool（缺省 true）空仓自动换弹；false=空仓走空枪音冷却
--   SWEP.ReloadTime        number|function(self)->秒
--                          换弹计时基准（乘速前）；缺省 SequenceDuration()
--   SWEP.ReloadStyle       "full"(缺省) | "mock"
--                          mock=模拟换弹（栓动/空仓反馈）：只计时+完成装填，
--                          不播换弹动画/音效、不动后坐力状态、不触发 DoReloadEvent
--   SWEP.PerFrame          function(self) 每帧附加行为（基座 Think 链尾统一调用，
--                          替代直接覆写 Think 重演链路）
--
-- [顺序不变量（pipeline 内部，武器文件不得依赖其存在时机）]
--   开火：计数递增（ShotCount）必须先于弹丸载荷——动画框架 fire_N 连发变体探测
--         与后坐首发改判依赖本帧新值；开火动画握手（m_bIdleFromAnim）在载荷后
--         由 pipeline 兜底消费并清零；枪口特效门控（m_bFrameworkFire）只在
--         ShootBullets / SendWeaponAnimation 内部置位，武器文件不得触碰。
--   换弹：弹仓内留弹记账（HasChamberedRound）先于计时；计时（ProcessReloadEndTime）
--         先于后坐力重置；事件与音效最后。
-- ============================================================================

ZSFirePipeline = ZSFirePipeline or {}

-- 阶段顺序表：顺序不变量的唯一声明处，executor（sh_shoot/sh_reload）按 plan 派发
ZSFirePipeline.FIRE_STAGES = { "autoreload", "gate", "timing", "sound", "cost", "count", "payload", "idle" }
ZSFirePipeline.RELOAD_STAGES = { "holdgate", "ironoff", "gate", "state", "anim", "timing", "reset", "event", "sound" }
ZSFirePipeline.RELOAD_STAGES_MOCK = { "holdgate", "ironoff", "gate", "mocktiming" }

-- [纯解析 · 开火成本] 归一为三种取值：
--   nil = 未声明 → 旧语义（TakeAmmo：AmmoUse 小数累积 / RequiredClip）
--   number > 0 = 显式成本（TakePrimaryAmmo(n））；false / 0 = 本次免费
local function NormalizeCost(cost)
	if cost == nil then return nil end
	if cost == false then return 0 end
	cost = tonumber(cost) or 0
	if cost <= 0 then return 0 end
	return cost
end

function ZSFirePipeline.ResolveFireCost(w)
	local decl = w.FireCost
	if type(decl) == "function" then
		return NormalizeCost(decl(w))
	end
	return NormalizeCost(decl)
end

-- [纯解析 · 射速修饰] 缺省 1（不修饰）
function ZSFirePipeline.ResolveFireRate(w)
	local decl = w.FireRate
	local mult
	if type(decl) == "function" then
		mult = decl(w)
	else
		mult = decl
	end
	mult = tonumber(mult)
	if not mult or mult <= 0 then return 1 end
	return mult
end

-- [纯解析 · 换弹计时] 基准秒数（乘速前）；缺省回退 ctx.sequence_duration
--（adapter 传入 SequenceDuration()，纯测传桩值）
function ZSFirePipeline.ResolveReloadTime(w, ctx)
	ctx = ctx or {}
	local decl = w.ReloadTime
	local t
	if type(decl) == "function" then
		t = decl(w)
	else
		t = decl
	end
	t = tonumber(t)
	if not t or t < 0 then return ctx.sequence_duration or 0 end
	return t
end

-- [纯核心 · 开火 plan] 有序阶段序列（附各阶段解析值）
-- ctx.base_delay —— GetFireDelay()（已含 frost/fastshoot 状态修饰）
function ZSFirePipeline.PlanFire(w, ctx)
	ctx = ctx or {}

	local stages = {}
	local function push(name, values)
		local stage = { name = name }
		if values then
			for k, v in pairs(values) do stage[k] = v end
		end
		stages[#stages + 1] = stage
	end

	for _, name in ipairs(ZSFirePipeline.FIRE_STAGES) do
		if name == "autoreload" then
			-- 空仓自动换弹可按武器声明关闭（空仓走空枪音冷却）
			if w.AutoReloadOnEmpty ~= false then push(name) end
		elseif name == "timing" then
			push(name, { delay = (ctx.base_delay or 0) * ZSFirePipeline.ResolveFireRate(w) })
		else
			push(name)
		end
	end

	return stages
end

-- [纯核心 · 换弹 plan] 有序阶段序列；ReloadStyle="mock" 切换模拟换弹阶段集
function ZSFirePipeline.PlanReload(w, ctx)
	local style = w.ReloadStyle
	local order = (style == "mock") and ZSFirePipeline.RELOAD_STAGES_MOCK or ZSFirePipeline.RELOAD_STAGES

	local stages = {}
	for _, name in ipairs(order) do
		local stage = { name = name }
		if name == "timing" or name == "mocktiming" then
			stage.duration = ZSFirePipeline.ResolveReloadTime(w, ctx)
		end
		stages[#stages + 1] = stage
	end

	return stages
end
