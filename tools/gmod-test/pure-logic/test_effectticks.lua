-- ============================================================================
-- test_effectticks.lua — effect tick interface 纯逻辑测试（工单 23）
-- ============================================================================
-- 假玩家直跑 sv_effectticks.lua（luajit，不启 srcds）。重点钉死：
--   1. 调度器的间隔语义（冷却只在触发后推进、NextField 跨系统缝与外部重置）；
--   2. 条件语义（Scope/Condition 不满足不消耗冷却）与注册项私有状态隔离；
--   3. 游戏注册项清单与间隔数值防漂移（6/12/8 秒），并实跑两个真实注册项。
-- ============================================================================

local GMDIR = os.getenv("ZS_GAMEMODE_DIR") or "gamemodes/zombiesurvival/gamemode"

-- ---------------------------------------------------------------------------
-- GLua 运行时桩
-- ---------------------------------------------------------------------------
_G.GM = _G.GM or {}
TEAM_HUMAN = 1
TEAM_UNDEAD = 2
SKILL_D_FRAIL = "d_frail"
SKILL_REGENERATOR = "regenerator"
SKILL_BLOODARMOR = "bloodarmor"
SKILL_BLOODLETTER = "bloodletter"
SKILL_CARDIOTONIC = "cardiotonic"
SKILL_D_LATEBUYER = "latebuyer"
SKILL_STOCKPILE = "stockpile"
SKILL_STOWAGE = "stowage"
COLOR_CYAN = {}
COLOR_RED = {}
IN_SPEED = 1
DMG_ACID = 2
ESCAPESTAGE_DEATH = 1
vector_origin = { x = 0, y = 0, z = 0 }

math.Clamp = function(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

translate = { ClientGet = function(pl, key) return key end }
GetConVar = function() return { GetFloat = function() return 0 end } end

local netlog = {}
net = {
	Start = function(name) netlog[#netlog + 1] = "start:" .. name end,
	WriteFloat = function(v) end,
	WriteInt = function(v, b) end,
	WriteEntity = function(e) end,
	WriteBool = function(b) end,
	Send = function(pl) netlog[#netlog + 1] = "send" end,
	Broadcast = function() netlog[#netlog + 1] = "broadcast" end,
}
NET_MSG = { NEXTRESUPPLYUSE = "zs_nextresupplyuse", STOWAGECACHES = "zs_stowagecaches", AFK_STATE = "zs_afk_state" }

dofile(GMDIR .. "/sv_effectticks.lua")

-- ---------------------------------------------------------------------------
-- 假对象
-- ---------------------------------------------------------------------------
local function FakeGM(o)
	o = o or {}
	o.wave = o.wave or 5
	function o:GetWave() return self.wave end
	function o:GetNumberOfWaves() return 6 end
	function o:GetWaveActive() return true end
	function o:GetWaveEnd() return 100 end
	function o:GetWaveStart() return 50 end
	function o:GetEscapeStage() return 0 end
	return o
end

local function FakePl(o)
	o = o or {}
	o.hp = o.hp or 50
	function o:Team() return self.team or TEAM_HUMAN end
	function o:Alive() return self.alive ~= false end
	function o:IsBot() return self.bot or false end
	function o:IsSkillActive(id) return self.skills and self.skills[id] or false end
	function o:HasTrinket(id) return self.trinkets and self.trinkets[id] or false end
	function o:Health() return self.hp end
	function o:SetHealth(v) self.hp = v end
	function o:GetMaxHealth() return self.maxhp or 100 end
	function o:WaterLevel() return self.water or 0 end
	function o:KeyDown(k) return self.keys and self.keys[k] or false end
	function o:GetVelocity() return self.vel or vector_origin end
	function o:GetPos() return self.pos or { x = 0, y = 0, z = 0 } end
	function o:IsBot() return self.bot or false end
	function o:CenterNotify(...) self.notified = (self.notified or 0) + 1 end
	function o:SendLua(code) self.lua_sent = code end
	function o:CheckTrinketRecharges() self.recharges = (self.recharges or 0) + 1 end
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

local function Entry(id)
	local e = ZSEffectTicks.Default.Entries
	for i = 1, #e do
		if e[i].ID == id then return e[i], i end
	end
end

local function RunOne(def, gm, pl, t)
	local inst = ZSEffectTicks.New()
	inst:Register(def)
	inst:Run(gm, t, { pl })
end

-- ---------------------------------------------------------------------------
-- 1) 游戏注册项清单与间隔数值（防漂移）
-- ---------------------------------------------------------------------------
do
	local expected = {
		"afk-track", "drown", "regenerator", "regenimplant", "bloodarmor", "cardiotonic",
		"latebuyer", "trinketrecharge", "autoreload", "stowage", "escape-acid", "afk-state",
	}
	local entries = ZSEffectTicks.Default.Entries
	eq(#entries, #expected, "注册项数量")
	local order_ok = true
	for i, id in ipairs(expected) do
		if not (entries[i] and entries[i].ID == id) then order_ok = false end
	end
	check(order_ok, "注册顺序 = 原 ThinkPerSecond 执行顺序")

	eq(Entry("regenerator").Interval, 6, "regenerator 冷却 6 秒")
	eq(Entry("regenerator").NextField, "NextRegenerate", "regenerator 冷却缝")
	eq(Entry("regenimplant").Interval, 12, "regenimplant 冷却 12 秒")
	eq(Entry("regenimplant").NextField, "NextRegenTrinket", "regenimplant 冷却缝")
	eq(Entry("bloodarmor").Interval, 8, "bloodarmor 冷却 8 秒")
	eq(Entry("bloodarmor").NextField, "NextBloodArmorRegen", "bloodarmor 冷却缝")
end

-- ---------------------------------------------------------------------------
-- 2) 间隔语义：冷却只在触发后推进
-- ---------------------------------------------------------------------------
do
	local fired = {}
	local def = {
		ID = "cadence",
		Interval = 3,
		Action = function(gm, pl, time, state) fired[#fired + 1] = time end,
	}
	local inst = ZSEffectTicks.New()
	inst:Register(def)
	local pl = FakePl({})
	for t = 0, 6 do inst:Run(FakeGM(), t, { pl }) end

	eq(table.concat(fired, ","), "0,3,6", "3 秒冷却的触发时刻")
	eq(def.States[pl].next, 9, "私有冷却计时落在 state.next")
end

-- ---------------------------------------------------------------------------
-- 3) NextField 跨系统缝：冷却落 pl 字段，外部重置立即生效
-- ---------------------------------------------------------------------------
do
	local fired = {}
	local def = {
		ID = "seam",
		Interval = 6,
		NextField = "NextReg",
		Action = function(gm, pl, time, state) fired[#fired + 1] = time end,
	}
	local inst = ZSEffectTicks.New()
	inst:Register(def)
	local pl = FakePl({}) -- pl.NextReg 初值 nil → 视作 0

	inst:Run(FakeGM(), 5, { pl })
	eq(fired[1], 5, "首次触发")
	eq(pl.NextReg, 11, "冷却计时落在 NextField")

	inst:Run(FakeGM(), 10, { pl })
	eq(#fired, 1, "冷却未到不触发")

	pl.NextReg = 0 -- 外部系统（出生重置）清零 → 立即可用
	inst:Run(FakeGM(), 11, { pl })
	eq(#fired, 2, "外部清零后立即触发（出生重置语义保留）")
end

-- ---------------------------------------------------------------------------
-- 4) 条件语义：不满足不消耗冷却（原实现重试语义）
-- ---------------------------------------------------------------------------
do
	local fired = {}
	local def = {
		ID = "retry",
		Interval = 3,
		Condition = function(gm, pl, time, state) return pl.ready end,
		Action = function(gm, pl, time, state) fired[#fired + 1] = time end,
	}
	local inst = ZSEffectTicks.New()
	inst:Register(def)
	local pl = FakePl({ ready = false })

	inst:Run(FakeGM(), 0, { pl })
	eq(#fired, 0, "条件不满足不触发")
	eq(def.States[pl].next, nil, "条件不满足不消耗冷却")

	pl.ready = true
	inst:Run(FakeGM(), 1, { pl })
	eq(fired[1], 1, "条件满足后下一 tick 立即触发（不等满冷却）")
end

-- ---------------------------------------------------------------------------
-- 5) Scope 筛选 / 无间隔每 tick / 私有状态按玩家与注册项隔离
-- ---------------------------------------------------------------------------
do
	local inst = ZSEffectTicks.New()
	local alive_fired, every_fired = 0, 0
	local A, B
	inst:Register{
		ID = "scope-only",
		Scope = function(gm, pl, time) return pl:Alive() end,
		Action = function(gm, pl, time, state) alive_fired = alive_fired + 1 end,
	}
	inst:Register{
		ID = "every",
		Action = function(gm, pl, time, state)
			every_fired = every_fired + 1
			state.count = (state.count or 0) + 1
			A = state
		end,
	}
	inst:Register{
		ID = "other",
		Action = function(gm, pl, time, state)
			state.count = (state.count or 0) + 10
			B = state
		end,
	}

	local live, dead = FakePl({}), FakePl({ alive = false })
	for t = 0, 2 do inst:Run(FakeGM(), t, { live, dead }) end

	eq(alive_fired, 3, "Scope 过滤掉死亡玩家")
	eq(every_fired, 6, "无 Interval 每 tick 触发（两玩家 × 三 tick）")
	check(A ~= B, "注册项私有状态互不共享")
	eq(A.count, 3, "私有状态按玩家累积")
	eq(B.count, 30, "另一注册项独立累积")
end

-- ---------------------------------------------------------------------------
-- 6) 注册顺序（同玩家内效果相对顺序不变）
-- ---------------------------------------------------------------------------
do
	local trace = {}
	local inst = ZSEffectTicks.New()
	for _, id in ipairs({ "first", "second", "third" }) do
		inst:Register{ ID = id, Action = function(gm, pl, time, state) trace[#trace + 1] = id end }
	end
	inst:Run(FakeGM(), 0, { FakePl({}) })
	eq(table.concat(trace, ","), "first,second,third", "注册顺序即执行顺序")
end

-- ---------------------------------------------------------------------------
-- 7) 实跑真实注册项：regenerator（间隔 + 缝 + 数值）与 latebuyer（条件 + 一次性）
-- ---------------------------------------------------------------------------
do
	local pl = FakePl({ hp = 50, skills = { [SKILL_REGENERATOR] = true } })
	RunOne(Entry("regenerator"), FakeGM(), pl, 0)
	eq(pl.hp, 51, "regenerator：+1 血")
	eq(pl.NextRegenerate, 6, "regenerator：冷却推进 6 秒")

	RunOne(Entry("regenerator"), FakeGM(), pl, 5)
	eq(pl.hp, 51, "regenerator：冷却中不回血")

	RunOne(Entry("regenerator"), FakeGM(), pl, 6)
	eq(pl.hp, 52, "regenerator：冷却到再回血")

	pl.hp = 60 -- 触到 60% 治疗线
	RunOne(Entry("regenerator"), FakeGM(), pl, 12)
	eq(pl.hp, 60, "regenerator：治疗线 60% 封顶")

	-- 晚购提示：过半程提示一次
	local gm = FakeGM({ wave = 5 }) -- 5 > 6/2 → 已过半程
	local buyer = FakePl({ skills = { [SKILL_D_LATEBUYER] = true } })
	RunOne(Entry("latebuyer"), gm, buyer, 0)
	eq(buyer.notified, 1, "latebuyer：提示一次")
	eq(buyer.LateBuyerMessage, true, "latebuyer：一次性记号（出生重置清 nil 的缝）")

	RunOne(Entry("latebuyer"), gm, buyer, 1)
	eq(buyer.notified, 1, "latebuyer：不重复提示")

	gm.wave = 2 -- 前半程不提示
	local buyer2 = FakePl({ skills = { [SKILL_D_LATEBUYER] = true } })
	RunOne(Entry("latebuyer"), gm, buyer2, 0)
	eq(buyer2.notified, nil, "latebuyer：前半程不提示")
end

print(string.format("test_effectticks: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
