-- ============================================================================
-- 13_fire_pipeline.lua — 工单 13 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：开火/换弹 pipeline 的核心时序（阶段顺序不变量）、声明 hook 解析
--      （开火成本 / 射速修饰 / 换弹计时）、mock 换弹形态的阶段集切换。
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/13_fire_pipeline.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local PIPELINE = here .. "/../../../gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_pipeline.lua"

SWEP = {}
dofile(PIPELINE)

assert(type(ZSFirePipeline) == "table", "ZSFirePipeline 未加载")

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

local function index_of(plan, name)
	for i = 1, #plan do
		if plan[i].name == name then return i end
	end
	return nil
end

-- ---------------------------------------------------------- 开火阶段顺序不变量
local plan = ZSFirePipeline.PlanFire({}, { base_delay = 0.25 })
check(index_of(plan, "count") < index_of(plan, "payload"),
	"不变量：连发计数递增必须先于弹丸载荷（fire_N 变体探测依赖本帧新值）")
check(index_of(plan, "payload") < index_of(plan, "idle"),
	"不变量：开火动画握手兜底在弹丸载荷之后")
check(index_of(plan, "cost") < index_of(plan, "count"),
	"不变量：开火成本结算先于计数递增")
check(index_of(plan, "gate") == 2 and index_of(plan, "autoreload") == 1,
	"不变量：空仓换弹判断最先、开火门槛其次")
check(index_of(plan, "timing") < index_of(plan, "sound")
	and index_of(plan, "sound") < index_of(plan, "cost"),
	"不变量：射速上锁 → 开火音 → 成本 顺序保持旧实现")

-- AutoReloadOnEmpty=false 时无 autoreload 阶段（空仓走空枪音冷却）
plan = ZSFirePipeline.PlanFire({ AutoReloadOnEmpty = false }, { base_delay = 0.25 })
check(index_of(plan, "autoreload") == nil, "AutoReloadOnEmpty=false → 无空仓自动换弹阶段")
check(index_of(plan, "gate") == 1, "关闭自动换弹后 gate 首位")

-- ---------------------------------------------------------------- 开火成本解析
check(ZSFirePipeline.ResolveFireCost({}) == nil, "未声明成本 → nil（旧语义 TakeAmmo）")
check(ZSFirePipeline.ResolveFireCost({ FireCost = 2 }) == 2, "数字成本 2 原样解析")
check(ZSFirePipeline.ResolveFireCost({ FireCost = false }) == 0, "false → 本次免费")
check(ZSFirePipeline.ResolveFireCost({ FireCost = 0 }) == 0, "0 → 本次免费")
check(ZSFirePipeline.ResolveFireCost({ FireCost = -3 }) == 0, "负成本归一为免费")
check(ZSFirePipeline.ResolveFireCost({ FireCost = function(w) return w.want and 1 or false end, want = true }) == 1,
	"函数成本：返回数字走显式成本")
check(ZSFirePipeline.ResolveFireCost({ FireCost = function(w) return w.want and 1 or false end, want = false }) == 0,
	"函数成本：返回 false 走免费（交替双管形态）")

-- 成本不在 plan 展开时求值（允许状态性成本：交替双管），由派发器在成本阶段
-- 调用同一纯解析函数；此处断言纯解析规则本身
check(index_of(plan, "cost") ~= nil, "plan 含成本阶段（值在派发时经 ResolveFireCost 解析）")

-- ---------------------------------------------------------------- 射速修饰解析
check(near(ZSFirePipeline.ResolveFireRate({}), 1), "未声明射速修饰 → 1")
check(near(ZSFirePipeline.ResolveFireRate({ FireRate = 1.3333 }), 1.3333), "数字射速修饰原样生效")
check(near(ZSFirePipeline.ResolveFireRate({ FireRate = function(w) return w.ads and 2 or 1 end, ads = true }), 2),
	"函数射速修饰（机瞄减速形态）")
check(near(ZSFirePipeline.ResolveFireRate({ FireRate = 0 }), 1), "非法射速修饰归一为 1")
plan = ZSFirePipeline.PlanFire({ FireRate = 2 }, { base_delay = 0.15 })
check(near(plan[index_of(plan, "timing")].delay, 0.3), "timing 阶段延迟 = GetFireDelay × 声明乘数")

-- ---------------------------------------------------------------- 换弹计时解析
check(near(ZSFirePipeline.ResolveReloadTime({}, { sequence_duration = 1.5 }), 1.5),
	"未声明换弹计时 → SequenceDuration() 回退")
check(near(ZSFirePipeline.ResolveReloadTime({ ReloadTime = 2.5 }, { sequence_duration = 1.5 }), 2.5),
	"数字换弹计时优先")
check(near(ZSFirePipeline.ResolveReloadTime({ ReloadTime = function(w) return w.ReloadDelay end, ReloadDelay = 3.5 },
	{ sequence_duration = 1.5 }), 3.5), "函数换弹计时（自定换弹计时特例形态）")

-- ---------------------------------------------------------------- 换弹阶段顺序
plan = ZSFirePipeline.PlanReload({}, { sequence_duration = 1 })
check(index_of(plan, "state") < index_of(plan, "anim")
	and index_of(plan, "anim") < index_of(plan, "timing")
	and index_of(plan, "timing") < index_of(plan, "reset")
	and index_of(plan, "reset") < index_of(plan, "event")
	and index_of(plan, "event") < index_of(plan, "sound"),
	"不变量：留弹记账 → 动画 → 计时 → 后坐重置 → 事件 → 音效")
check(near(plan[index_of(plan, "timing")].duration, 1), "timing 阶段携带解析后的换弹时长")

-- mock 形态：只剩门槛与计时（模拟换弹/栓动），无记账/动画/音效/事件
plan = ZSFirePipeline.PlanReload({ ReloadStyle = "mock", ReloadTime = 2.5 }, { sequence_duration = 1 })
check(#plan == 4 and plan[1].name == "holdgate" and plan[2].name == "ironoff"
	and plan[3].name == "gate" and plan[4].name == "mocktiming",
	"mock 形态阶段集 = holdgate/ironoff/gate/mocktiming")
check(near(plan[4].duration, 2.5), "mock 形态计时同样走声明解析")

if failures > 0 then
	print(string.format("\n%d 个断言失败", failures))
	os.exit(1)
end
print("\n全部断言通过")
os.exit(0)
