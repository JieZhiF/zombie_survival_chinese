-- ============================================================================
-- 40_debot_survivor_phase2.lua — 幸存者机器人二期战术反射纯逻辑回归
-- 覆盖：
--   1. 武器距控权重（霰弹近距加成/远距降权、开镜狙击中远距加成/贴脸降权）
--   2. 投掷物识别与聚群投雷安全门（>=3 人聚集、240u-720u 安全抛投、避免贴脸自炸）
--   3. 实时躲避向量（毒液投射物侧闪、绕开毒气侧、飞蟹扑击/冲锋者躲闪）
--   4. 印记紧急传送逃生（>=2 未腐化印记、包围/低血触发、选离尸群最远印记）
--   5. 防线站位评分（路障内侧、高地、远离毒气与僵尸出生点、视线加成）
--
-- 运行：luajit tools/gmod-test/pure/40_debot_survivor_phase2.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot"

local failures = 0
local passes = 0
local function check(cond, name)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. "\n")
	else
		passes = passes + 1
		print("PASS  " .. name)
	end
end

SERVER = true
CLIENT = false
TEAM_UNDEAD = 3
TEAM_SURVIVOR = 4

local curTime = 100.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local vecMeta = {}
vecMeta.__index = vecMeta
function vecMeta:DistToSqr(other)
	local dx = self.x - other.x
	local dy = self.y - other.y
	local dz = self.z - other.z
	return dx * dx + dy * dy + dz * dz
end
function vecMeta:Distance(other)
	return math.sqrt(self:DistToSqr(other))
end
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vecMeta)
end

hook = { Add = function() end }
GAMEMODE = { Wave = 2, GetWave = function(self) return self.Wave end }
D3bot = {
	BotHooksId = "D3bot",
	WorldCache = {
		GetBarricades = function() return {} end,
		GetDeployables = function() return {} end,
		GetHumans = function() return {} end,
		GetPlayers = function() return {} end,
		GetGasSpawners = function() return {} end,
	},
	ClassTraits = {
		HasTrait = function(ent, trait)
			return ent and ent._traits and ent._traits[trait] == true
		end,
	},
}

dofile(D3DIR .. "/sv_utility_brain.lua")
dofile(D3DIR .. "/sv_survivor_brain.lua")

local SB = D3bot.SurvivorBrain

local function makeEnt(pos, vel, extra)
	local e = { _valid = true, _pos = pos or Vector(0, 0, 0), _vel = vel or Vector(0, 0, 0) }
	if extra then
		for k, v in pairs(extra) do e[k] = v end
	end
	function e:GetPos() return self._pos end
	function e:GetVelocity() return self._vel end
	return e
end

-- ============================================================================
-- 1. Weapon Mastery (Shotgun / Scoped Sniper)
-- ============================================================================
do
	local shotgun = { _valid = true, Primary = { NumShots = 8 } }
	local sniper = { _valid = true, Scoped = true, Primary = { NumShots = 1 } }
	local rifle = { _valid = true, Primary = { NumShots = 1 } }

	check(SB.IsShotgun(shotgun) == true and SB.IsShotgun(rifle) == false, "WEP-1 正确识别多弹丸霰弹枪")
	check(SB.IsScopedSniper(sniper) == true and SB.IsScopedSniper(rifle) == false, "WEP-2 正确识别开镜狙击枪")
	check(SB.GetWeaponRangeMultiplier(shotgun, nil, 200) > 1.2 and SB.GetWeaponRangeMultiplier(shotgun, nil, 750) < 0.7,
		"WEP-3 霰弹枪近战显著加权、远距降权")
	check(SB.GetWeaponRangeMultiplier(sniper, nil, 700) > 1.2 and SB.GetWeaponRangeMultiplier(sniper, nil, 150) < 0.7,
		"WEP-4 狙击枪中远距加权、贴脸降权")
end

-- ============================================================================
-- 2. Grenade Selection & Cluster Targeting
-- ============================================================================
do
	local nade = {
		_valid = true,
		Base = "weapon_zs_basethrown",
		Clip1 = function() return 1 end,
		GetPrimaryAmmoType = function() return 5 end,
		GetNextPrimaryFire = function() return 90 end,
	}
	local bot = makeEnt(Vector(0, 0, 0), nil, {
		GetWeapons = function() return { nade } end,
		GetAmmoCount = function() return 1 end,
	})
	check(SB.FindReadyGrenade(bot) == nade, "NADE-1 正确找到有弹且就绪的投掷手雷")

	local closeCluster = {
		makeEnt(Vector(120, 0, 0)),
		makeEnt(Vector(140, 20, 0)),
		makeEnt(Vector(130, -20, 0)),
	}
	local badPos, badCnt = SB.FindGrenadeClusterTarget(Vector(0, 0, 0), closeCluster, 3, 240, 720, 165)
	check(badPos == nil and badCnt == 0, "NADE-2 尸群过近（<240u）绝不投雷以免炸自己")

	local goodCluster = {
		makeEnt(Vector(400, 0, 0)),
		makeEnt(Vector(430, 30, 0)),
		makeEnt(Vector(420, -40, 0)),
		makeEnt(Vector(900, 900, 0)),
	}
	local goodPos, goodCnt = SB.FindGrenadeClusterTarget(Vector(0, 0, 0), goodCluster, 3, 240, 720, 165)
	check(goodPos ~= nil and goodCnt == 3 and goodPos.x > 390 and goodPos.z > 20,
		"NADE-3 选中>=3人安全聚集点并略微抬高抛射瞄点")
end

-- ============================================================================
-- 3. Projectile / Pouncer / Charger Lateral Dodge
-- ============================================================================
do
	local bot = makeEnt(Vector(0, 0, 0))
	local spit = makeEnt(Vector(250, 0, 36), Vector(-500, 0, 0))
	local dx, dy, urg = SB.ComputeDodgeVector(bot, { spit }, nil, nil)
	check(urg > 0.4 and math.abs(dy) > 0.9 and math.abs(dx) < 0.1,
		"DODGE-1 毒液直扑时输出高紧迫度垂直侧闪向量")

	-- Gas placed on +Y side -> dodge should prefer -Y side
	local gas = { makeEnt(Vector(0, 120, 0)) }
	local gx, gy, gurg = SB.ComputeDodgeVector(bot, { spit }, nil, gas)
	check(gurg > 0.4 and gy < -0.9,
		"DODGE-2 侧闪自动避开毒气一侧")

	local charger = makeEnt(Vector(200, 0, 0), Vector(-420, 0, 0), { _traits = { charger_charge = true } })
	local cx, cy, curg = SB.ComputeDodgeVector(bot, nil, { charger }, nil)
	check(curg > 0.3 and math.abs(cy) > 0.9,
		"DODGE-3 对高速冲锋者产生侧向躲避")
end

-- ============================================================================
-- 4. Sigil Escape Teleport Selection
-- ============================================================================
do
	local bot = makeEnt(Vector(20, 0, 0))
	local sA = makeEnt(Vector(0, 0, 0))
	local sB = makeEnt(Vector(600, 0, 0))
	local sC = makeEnt(Vector(-900, 0, 0))
	local enemies = { makeEnt(Vector(80, 0, 0)), makeEnt(Vector(100, 30, 0)) }

	local escCalm = SB.FindEscapeSigil(bot, enemies, 0, 0.95, { sA, sB, sC })
	check(escCalm == nil, "SIGIL-1 未受贴脸包围且血量健康时不滥用印记传送")

	local escOne = SB.FindEscapeSigil(bot, enemies, 2, 0.9, { sA })
	check(escOne == nil, "SIGIL-2 仅剩 1 个未腐化印记时不可传送")

	local esc = SB.FindEscapeSigil(bot, enemies, 2, 0.9, { sA, sB, sC })
	check(esc ~= nil and esc.fromSigil == sA and esc.targetSigil == sC,
		"SIGIL-3 被包围时选择距离尸群最远的未腐化印记传送")
end

-- ============================================================================
-- 5. Defense Spot Scoring
-- ============================================================================
do
	local cadePos = Vector(100, 0, 0)
	local enemyPos = Vector(300, 0, 0)
	local innerHigh = Vector(-10, 0, 48)
	local outerLow = Vector(200, 0, 0)
	local nearSpawn = Vector(-10, 0, 0)
	local spawns = { makeEnt(Vector(-20, 0, 0)) }

	local sInner = SB.ScoreDefenseSpot(innerHigh, cadePos, enemyPos, nil, nil, true)
	local sOuter = SB.ScoreDefenseSpot(outerLow, cadePos, enemyPos, nil, nil, true)
	local sSpawn = SB.ScoreDefenseSpot(nearSpawn, cadePos, enemyPos, nil, spawns, true)

	check(sInner > sOuter, "SPOT-1 内侧高地站位得分高于外侧暴露位")
	check(sInner > sSpawn, "SPOT-2 远离僵尸出生点的站位得分高于贴出生点位置")
end

-- ============================================================================
-- 6. Survivor_Fallback Navigation & Window-Breaking Regressions
-- ============================================================================
do
	-- Minimal stubs to exercise Survivor_Fallback.UpdateBotCmdFunction & ThinkFunction
	function vecMeta:Length2DSqr() return self.x * self.x + self.y * self.y end
	function vecMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
	function vecMeta:Normalize()
		local len = math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z)
		if len > 0 then self.x, self.y, self.z = self.x / len, self.y / len, self.z / len end
	end
	function vecMeta:__sub(o) return Vector(self.x - o.x, self.y - o.y, self.z - o.z) end
	function vecMeta:__add(o) return Vector(self.x + o.x, self.y + o.y, self.z + o.z) end
	function vecMeta:__mul(s)
		if type(self) == "number" then return Vector(s.x * self, s.y * self, s.z * self) end
		return Vector(self.x * s, self.y * s, self.z * s)
	end
	function vecMeta:Angle() return { p = 0, y = 0, r = 0 } end

	D3bot.Handlers = D3bot.Handlers or {}
	local walkCalls = {}
	D3bot.Basics = {
		GetNodePos = function(n) return n.Pos end,
		Walk = function(bot, pos, ang, slowdown, prox)
			walkCalls[#walkCalls + 1] = { pos = pos, slowdown = slowdown, prox = prox }
			return true, { MoveForward = true }, 220, 0, nil, { p = 0, y = 0, r = 0 }, false, false, false
		end,
		ActionsToButtons = function(a) return (a and a.Attack) and 1 or 0 end,
		LookAround = function() return false end,
		IsDoorEntity = function() return false end,
		IsBreakableObstacle = function() return true end,
	}
	local recastReady = true
	D3bot.NavGraph = {
		IsRecastReady = function() return recastReady end,
		GetNodePos = function(n) return n.Pos end,
	}
	dofile(D3DIR .. "/sv_zs_bot_handler/handlers/survivor_fallback.lua")
	local H = D3bot.Handlers.Survivor_Fallback

	local function makeFakeCmd()
		local c = { buttons = 0, fwd = 0, side = 0 }
		function c:ClearButtons() self.buttons = 0 end
		function c:ClearMovement() self.fwd, self.side = 0, 0 end
		function c:SetViewAngles() end
		function c:SetForwardMove(v) self.fwd = v end
		function c:SetSideMove(v) self.side = v end
		function c:SetUpMove() end
		function c:SetButtons(b) self.buttons = b end
		return c
	end

	local semiPistol = {
		_valid = true,
		Primary = { Automatic = false },
		GetMaxClip1 = function() return 10 end,
		Clip1 = function() return 8 end,
		GetPrimaryAmmoType = function() return 1 end,
		GetClass = function() return "weapon_zs_battleaxe" end,
	}
	local bot = {
		_valid = true,
		_pos = Vector(0, 0, 0),
		_wep = semiPistol,
		D3bot_Mem = {
			Volatile = {},
			NextNodeOrNil = { Pos = Vector(100, 0, 0) },
			PosTgtOrNil = Vector(600, 0, 0),
			PosTgtProximity = 150,
			Angs = { p = 0, y = 0, r = 0 },
		},
		D3bot_UpdatePathProgress = function() end,
		D3bot_AngsRotateTo = function() end,
		GetPos = function(self) return self._pos end,
		EyePos = function(self) return Vector(self._pos.x, self._pos.y, self._pos.z + 64) end,
		GetShootPos = function(self) return Vector(self._pos.x, self._pos.y, self._pos.z + 64) end,
		GetForward = function() return Vector(1, 0, 0) end,
		GetEyeTrace = function() return { Entity = nil, HitPos = Vector(0, 0, 0) } end,
		GetActiveWeapon = function(self) return self._wep end,
		GetAmmoCount = function() return 30 end,
		WaterLevel = function() return 0 end,
		IsOnGround = function() return true end,
		SetEyeAngles = function() end,
		Alive = function() return true end,
		Team = function() return TEAM_SURVIVOR end,
		GetWeapons = function(self) return { self._wep } end,
		SelectWeapon = function() end,
		D3bot_ShouldRecomputePath = function() return true end,
	}

	-- 6a. Intermediate waypoint must NOT inherit slowdown=true + PosTgtProximity=150
	walkCalls = {}
	H.UpdateBotCmdFunction(bot, makeFakeCmd())
	check(#walkCalls == 1 and walkCalls[1].slowdown == false and walkCalls[1].prox == 16,
		"NAV-1 经过中间航点 NextNodeOrNil 时禁用 slowdown 与终点 proximity，杜绝 0u/s 原地卡死")

	-- Final target (no NextNodeOrNil) SHOULD keep slowdown=true + PosTgtProximity=150
	walkCalls = {}
	bot.D3bot_Mem.NextNodeOrNil = nil
	H.UpdateBotCmdFunction(bot, makeFakeCmd())
	check(#walkCalls == 1 and walkCalls[1].slowdown == true and walkCalls[1].prox == 150,
		"NAV-2 抵达最终目标（无中间航点）时正常启用 slowdown 与目标 proximity")

	-- 6b. Recast ready -> D3bot_UpdatePath receives nil pathCostFunction; not ready -> custom cost fn
	local seenCostFns = {}
	bot.D3bot_UpdatePath = function(_, costFn)
		seenCostFns[#seenCostFns + 1] = { fn = costFn }
		bot.D3bot_Mem.NextNodeOrNil = { Pos = Vector(100, 0, 0) }
		return true
	end
	bot.D3bot_Mem.nextUpdateSurroundingPlayers = curTime + 99
	bot.D3bot_Mem.nextHeldWeaponUpdate = curTime + 99
	recastReady = true
	H.ThinkFunction(bot)
	recastReady = false
	H.ThinkFunction(bot)
	check(#seenCostFns == 2 and seenCostFns[1].fn == nil and type(seenCostFns[2].fn) == "function",
		"NAV-3 Recast 3D 就绪时传 nil 走原生 C++ Recast，未就绪时才回退自定义代价函数")

	-- 6c. Semi-auto weapon breaking window pulses IN_ATTACK cleanly instead of stalling
	local brkWin = {
		_valid = true,
		GetClass = function() return "func_breakable" end,
		WorldSpaceCenter = function() return Vector(40, 0, 48) end,
	}
	bot.D3bot_Mem.Volatile.BreakObstacleTarget = brkWin
	bot.D3bot_Mem.Volatile.BreakObstaclePos = Vector(40, 0, 48)
	bot.D3bot_Mem.Volatile.BreakObstacleUntil = curTime + 2.0
	local c1, c2, c3 = makeFakeCmd(), makeFakeCmd(), makeFakeCmd()
	H.UpdateBotCmdFunction(bot, c1)
	H.UpdateBotCmdFunction(bot, c2)
	H.UpdateBotCmdFunction(bot, c3)
	check(c1.buttons == 1 and c2.buttons == 0 and c3.buttons == 1,
		"NAV-4 打窗时半自动手枪自动松开再扣扳机脉冲射击，不卡第一枪")

	-- 6c-2. Unreachable window timeout: if no damage after 2.2s, blacklist it, penalize nav edge, restore Recast!
	local penalizedEdge = false
	bot.D3bot_AddEdgePenalty = function() penalizedEdge = true end
	bot.D3bot_Mem.NodeOrNil = { Pos = Vector(0, 0, 0) }
	bot.D3bot_Mem.NextNodeOrNil = { Pos = Vector(50, 0, 0) }
	bot.D3bot_Mem.RecastBypassUntil = curTime + 5.0
	bot.D3bot_Mem.ForceRecomputePath = false
	bot.D3bot_Mem.Volatile.BreakObstacleStart = curTime - 2.5
	bot.D3bot_Mem.Volatile.BreakObstacleInitHp = 100
	brkWin.Health = function() return 100 end
	H.UpdateBotCmdFunction(bot, makeFakeCmd())
	check(bot.D3bot_Mem.Volatile.BreakObstacleTarget == nil
		and bot.D3bot_Mem.Volatile.UnreachableBreakable and (bot.D3bot_Mem.Volatile.UnreachableBreakable[brkWin] or 0) > curTime
		and penalizedEdge == true
		and bot.D3bot_Mem.RecastBypassUntil == 0
		and bot.D3bot_Mem.ForceRecomputePath == true,
		"NAV-5 窗户超过 2.2s 未掉血时拉黑该窗、加边罚分并立即恢复 Recast 改道正门")

	-- 6d. Sigil escape teleport preserves ActiveSigilTarget across 2s channel ticks
	bot.D3bot_Mem.Volatile.BreakObstacleTarget = nil
	bot.D3bot_Mem.Volatile.BreakObstacleUntil = nil
	local tpStatus = nil
	local sigFrom = {
		_valid = true,
		GetPos = function() return Vector(20, 0, 0) end,
		WorldSpaceCenter = function() return Vector(20, 0, 48) end,
		Use = function() tpStatus = { _valid = true } end,
	}
	local sigTo = {
		_valid = true,
		GetPos = function() return Vector(800, 0, 0) end,
		WorldSpaceCenter = function() return Vector(800, 0, 48) end,
	}
	bot.GetStatus = function(_, name) return name == "sigilteleport" and tpStatus or nil end
	bot.D3bot_Mem.Volatile.EscapeSigil = { fromSigil = sigFrom, targetSigil = sigTo }
	-- Even with active DodgeUrgency on the trigger tick, channelingSigilTP must suppress dodge movement
	bot.D3bot_Mem.Volatile.DodgeX, bot.D3bot_Mem.Volatile.DodgeY, bot.D3bot_Mem.Volatile.DodgeUrgency = 1, 0, 1.0
	local stCmd1, stCmd2 = makeFakeCmd(), makeFakeCmd()
	H.UpdateBotCmdFunction(bot, stCmd1)
	H.UpdateBotCmdFunction(bot, stCmd2)
	check(bot.D3bot_Mem.Volatile.ActiveSigilTarget == sigTo
		and bot.D3bot_Mem.Volatile.ActiveSigilFrom == sigFrom
		and stCmd1.fwd == 0 and stCmd1.side == 0
		and stCmd2.fwd == 0 and stCmd2.side == 0,
		"SIGIL-4 触发印记传送首帧及后续均保留目标并抑制闪避位移，读条不中断")
	tpStatus = nil
	bot.D3bot_Mem.Volatile.DodgeUrgency = 0
	H.UpdateBotCmdFunction(bot, makeFakeCmd())
	check(bot.D3bot_Mem.Volatile.ActiveSigilTarget == nil and bot.D3bot_Mem.Volatile.ActiveSigilFrom == nil,
		"SIGIL-5 印记传送状态结束后自动清理 ActiveSigilTarget 与 ActiveSigilFrom")
end

-- ============================================================================
-- 7. Basics.lua Human Door Isolation & Occluded WalkAimShoot Regressions
-- ============================================================================
do
	bit = bit or { bor = function(...) local r = 0 for i = 1, select("#", ...) do r = r + (select(i, ...) or 0) end return r end }
	IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT = 1, 2, 4, 8
	IN_ATTACK, IN_ATTACK2, IN_RELOAD, IN_DUCK, IN_JUMP, IN_USE, IN_ZOOM, IN_SPEED = 16, 32, 64, 128, 256, 512, 1024, 2048
	MASK_SOLID, MASK_SHOT_HULL = 1, 2
	angle_zero = { p = 0, y = 0, r = 0 }
	function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
	function LerpVector(t, a, b) return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t) end
	function math.Rand(a, b) return (a + b) * 0.5 end
	function math.AngleDifference(a, b) return ((a - b + 180) % 360) - 180 end
	local nailedDoor = {
		_valid = true,
		GetClass = function() return "prop_door_rotating" end,
		IsNailed = function() return true end,
		WorldSpaceCenter = function() return Vector(40, 0, 40) end,
	}
	util = {
		TraceLine = function(cfg)
			if cfg.mask == MASK_SHOT_HULL then
				return { Hit = true, HitWorld = true } -- Occluded enemy behind wall
			end
			return { Hit = true, Entity = nailedDoor, HitPos = Vector(40, 0, 40) }
		end,
		TraceHull = function() return { Hit = false } end,
	}
	player = { GetAll = function() return {} end }
	D3bot.Basics = {}
	dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")

	local hMem = { Volatile = {}, Angs = Angle(0, 0, 0) }
	local humanBot = {
		_valid = true,
		Team = function() return TEAM_SURVIVOR end,
		EyePos = function() return Vector(0, 0, 64) end,
		GetPos = function() return Vector(0, 0, 0) end,
		GetAimVector = function() return Vector(1, 0, 0) end,
		D3bot_Mem = hMem,
	}
	local hActions = {}
	D3bot.Basics.TryInteractDoor(humanBot, hMem, hActions, Vector(1, 0, 0), true)
	check(hActions.Attack ~= true and hMem.BarricadeAttackEntity == nil,
		"DOOR-1 人类面对上钉友方门绝不触发砸门或锁定 BarricadeAttackEntity")

	local zMem = { Volatile = {}, Angs = Angle(0, 0, 0) }
	local undeadBot = {
		_valid = true,
		Team = function() return TEAM_UNDEAD end,
		EyePos = function() return Vector(0, 0, 64) end,
		GetPos = function() return Vector(0, 0, 0) end,
		GetAimVector = function() return Vector(1, 0, 0) end,
		D3bot_Mem = zMem,
	}
	local zActions = {}
	D3bot.Basics.TryInteractDoor(undeadBot, zMem, zActions, Vector(1, 0, 0), true)
	check(zActions.Attack == true and zMem.BarricadeAttackEntity == nailedDoor,
		"DOOR-2 僵尸面对上钉门保持正常锁定并拆门")

	-- Human facing a nailed shelf with a closed unnailed wooden door behind it:
	-- 1) Probes through shelf -> sets HumanWantOpenDoor; while ghosting waits to drop ghosting
	-- 2) Once ghosting drops -> opens door legitimately via door:Use
	-- 3) If door STILL jammed shut after retries -> unhinges the unnailed door (HumanBreakDoor), NEVER touches shelf!
	local nailedShelf = {
		_valid = true,
		GetClass = function() return "prop_physics" end,
		IsNailed = function() return true end,
		WorldSpaceCenter = function() return Vector(28, 0, 36) end,
	}
	local doorUseCalls = 0
	local closedUnnailedDoor = {
		_valid = true,
		GetClass = function() return "prop_door_rotating" end,
		IsNailed = function() return false end,
		IsDoorLocked = function() return false end,
		HasSpawnFlags = function() return false end,
		BoundingRadius = function() return 56 end,
		GetPos = function() return Vector(60, 0, 36) end,
		GetAngles = function() return Angle(0, 0, 0) end,
		WorldSpaceCenter = function() return Vector(60, 0, 40) end,
		Use = function() doorUseCalls = doorUseCalls + 1 end,
	}
	local origTraceLine = util.TraceLine
	util.TraceLine = function(cfg)
		if cfg.mask == MASK_SHOT_HULL then
			return { Hit = true, HitWorld = true }
		end
		-- When nailedShelf is in filter (pass-through probe), return the closed door behind it
		if type(cfg.filter) == "table" then
			for i = 1, #cfg.filter do
				if cfg.filter[i] == nailedShelf then
					return { Hit = true, Entity = closedUnnailedDoor, HitPos = Vector(60, 0, 40) }
				end
			end
		end
		return { Hit = true, Entity = nailedShelf, HitPos = Vector(28, 0, 36) }
	end
	local bMem = { Volatile = {}, Angs = Angle(0, 0, 0) }
	local ghostingNow = true
	local blockedHuman = {
		_valid = true,
		Team = function() return TEAM_SURVIVOR end,
		EyePos = function() return Vector(0, 0, 64) end,
		GetPos = function() return Vector(0, 0, 0) end,
		GetAimVector = function() return Vector(1, 0, 0) end,
		GetBarricadeGhosting = function() return ghostingNow end,
		D3bot_Mem = bMem,
	}
	local actGhost = {}
	D3bot.Basics.TryInteractDoor(blockedHuman, bMem, actGhost, Vector(1, 0, 0), true)
	check(bMem.Volatile.HumanWantOpenDoor == closedUnnailedDoor and doorUseCalls == 0 and actGhost.Use ~= true,
		"DOOR-3 人类穿透门前路障识别关闭未上钉门并先暂停虚化，虚化态不浪费按 E")

	ghostingNow = false
	local actOpen = {}
	D3bot.Basics.TryInteractDoor(blockedHuman, bMem, actOpen, Vector(1, 0, 0), true)
	check(doorUseCalls == 1 and actOpen.Use == true and bMem.BarricadeAttackEntity == nil,
		"DOOR-4 退出虚化后立即合法触发开门，绝不破坏门前路障")

	-- Simulate jammed door refusing to open after retries -> escalate to HumanBreakDoor on the unnailed door
	curTime = curTime + 2.5
	bMem.Volatile.DoorUseCount = 2
	local actJammed = {}
	D3bot.Basics.TryInteractDoor(blockedHuman, bMem, actJammed, Vector(1, 0, 0), true)
	check(bMem.Volatile.HumanBreakDoor == closedUnnailedDoor and bMem.BarricadeAttackEntity == nil,
		"DOOR-5 未上钉门被顶死推不开时升级为 HumanBreakDoor 直接卸门，仍不碰友方路障")
	util.TraceLine = origTraceLine

	-- Occluded enemy in WalkAimShoot must pass nil aimAngle to Walk (walk forward instead of staring at wall)
	local capturedWalkAim = "unset"
	local origWalk = D3bot.Basics.Walk
	D3bot.Basics.Walk = function(_, _, aimAng)
		capturedWalkAim = aimAng
		return true, {}, 200, 0, nil, Angle(0, 90, 0), false, false, false
	end
	local gun = {
		_valid = true,
		Primary = { Automatic = true },
		GetMaxClip1 = function() return 30 end,
		Clip1 = function() return 30 end,
		GetPrimaryAmmoType = function() return 1 end,
	}
	local shooter = {
		_valid = true,
		D3bot_Mem = { Volatile = {}, Angs = Angle(0, 10, 0) },
		GetActiveWeapon = function() return gun end,
		GetShootPos = function() return Vector(0, 0, 64) end,
		GetPos = function() return Vector(0, 0, 0) end,
		GetAmmoCount = function() return 60 end,
		D3bot_AngsRotateTo = function() end,
		D3bot_IsLookingAt = function() return true end,
	}
	local enemyBehindWall = {
		_valid = true,
		IsPlayer = function() return true end,
		GetPos = function() return Vector(300, 0, 0) end,
		EyePos = function() return Vector(300, 0, 64) end,
		GetVelocity = function() return Vector(0, 0, 0) end,
	}
	D3bot.Basics.WalkAimShoot(shooter, Vector(0, 200, 0), enemyBehindWall, 1000)
	D3bot.Basics.Walk = origWalk
	check(capturedWalkAim == nil,
		"AIM-1 敌人被墙体遮挡时 WalkAimShoot 传 nil 视角给 Walk，不再倒走看墙")
end

print(string.format("\n40_debot_survivor_phase2: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
