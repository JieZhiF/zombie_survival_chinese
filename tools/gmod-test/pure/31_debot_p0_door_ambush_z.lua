-- ============================================================================
-- 31_debot_p0_door_ambush_z.lua — DEbot Phase 0 止血修复纯逻辑回归测试
-- 覆盖：
--   1. 按 E 开门：NextDoorUsePulse 重试、齐腰探测自动转视角对齐门板、
--      离门清状态防残留直接砸门、ScanBarricadeOnHindrance 不抢锁未上钉门、
--      未撞停前提前按 E 开门、func_door_sliding 兼容、多次按 E 无效后穿透拆障/砸门
--   2. 伏击防发呆：无活跃防线禁伏击、3D 到达判定（忽略错层不蹲死）、
--      超时 12s 且不无限重试、4s 无有效点自动放弃、波次间歇期立即退出
--   3. 高低差识别：verticalLimit 收紧至 52u 防跨层切点、CanWalkDirectlyTo
--      拦截向下深坑与隔沟断崖、ShouldRecomputePath 对非攀爬状态速僵落差重算、
--      FlowField 拦截未标注 >70u 上爬断崖并保留梯子与上爬代价
--
-- 运行：luajit tools/gmod-test/pure/31_debot_p0_door_ambush_z.lua
-- ============================================================================

local bit = require("bit")
_G.bit = bit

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
TEAM_HUMAN = 4
TEAM_SURVIVOR = 4
OBS_MODE_NONE = 0
FL_NOTARGET = 65536
MOVETYPE_WALK = 2
MOVETYPE_LADDER = 9
MASK_SOLID = 33570827
MASK_SOLID_BRUSHONLY = 16395
MASK_PLAYERSOLID = 33636363
IN_ATTACK = 1
IN_JUMP = 2
IN_DUCK = 4
IN_FORWARD = 8
IN_BACK = 16
IN_USE = 32
IN_MOVELEFT = 512
IN_MOVERIGHT = 1024
IN_ATTACK2 = 2048
IN_RELOAD = 8192
IN_SPEED = 131072
IN_ZOOM = 524288

local curTime = 100.0
function CurTime() return curTime end
function RealTime() return curTime end
function SysTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function isfunction(x) return type(x) == "function" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Round(v) return math.floor(v + 0.5) end
function math.AngleDifference(a, b) return ((a - b) + 180) % 360 - 180 end
function Color(r, g, b, a) return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 } end
function ColorAlpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
function MsgC() end
function AddCSLuaFile() end
function PrintMessage() end
if not string.Explode then
	function string.Explode(sep, str)
		local out = {}
		if sep == "" then return { str } end
		local pos = 1
		while true do
			local s, e = string.find(str, sep, pos, true)
			if not s then out[#out + 1] = string.sub(str, pos); break end
			out[#out + 1] = string.sub(str, pos, s - 1)
			pos = e + 1
		end
		return out
	end
end
function string.Split(s, sep) return string.Explode(sep, s) end
function string.StripExtension(s) return (s:gsub("%.[^%./\\]+$", "")) end
function string.EndsWith(s, suf) return suf == "" or s:sub(-#suf) == suf end
function string.GetFileFromFilename(s) return s:match("([^/\\]+)$") or s end
function string.GetPathFromFilename(s) return s:match("^(.*[/\\])") or "" end
function string.Implode(sep, tbl) local o = {} for _, v in ipairs(tbl) do o[#o + 1] = tostring(v) end return table.concat(o, sep) end

local VecMT = {}
VecMT.__index = VecMT
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT) end
function VecMT.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VecMT.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function VecMT.__unm(a) return Vector(-a.x, -a.y, -a.z) end
function VecMT.__mul(a, b)
	if type(a) == "number" then return Vector(a * b.x, a * b.y, a * b.z) end
	return Vector(a.x * b, a.y * b, a.z * b)
end
function VecMT:Unpack() return self.x, self.y, self.z end
function VecMT:DistToSqr(b) local dx, dy, dz = self.x - b.x, self.y - b.y, self.z - b.z return dx * dx + dy * dy + dz * dz end
function VecMT:Distance(b) return math.sqrt(self:DistToSqr(b)) end
function VecMT:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VecMT:Length() return math.sqrt(self:LengthSqr()) end
function VecMT:Length2DSqr() return self.x * self.x + self.y * self.y end
function VecMT:Length2D() return math.sqrt(self:Length2DSqr()) end
function VecMT:Normalize() local l = self:Length() if l > 1e-8 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
function VecMT:GetNormalized() local l = self:Length() if l > 1e-8 then return Vector(self.x / l, self.y / l, self.z / l) end return Vector(0, 0, 0) end
function VecMT:Mul(s) self.x, self.y, self.z = self.x * s, self.y * s, self.z * s end
function VecMT:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function VecMT:Angle()
	return Angle(math.deg(math.atan2(-self.z, self:Length2D())), math.deg(math.atan2(self.y, self.x)), 0)
end

local AngMT = {}
AngMT.__index = AngMT
function Angle(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, AngMT) end
function AngMT:Forward()
	local pr, yr = math.rad(self.p), math.rad(self.y)
	local cp = math.cos(pr)
	return Vector(cp * math.cos(yr), cp * math.sin(yr), -math.sin(pr))
end
function AngMT:Right()
	local yr = math.rad(self.y - 90)
	return Vector(math.cos(yr), math.sin(yr), 0)
end
function LerpVector(t, a, b) return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t) end
function LerpAngle(t, a, b)
	return Angle(a.p + math.AngleDifference(b.p, a.p) * t, a.y + math.AngleDifference(b.y, a.y) * t, 0)
end
angle_zero = Angle(0, 0, 0)

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	if name == "Vector" then return VecMT end
	return {}
end

local tickCounter = 1
engine = { TickCount = function() return tickCounter end }
hook = { Add = function() end }
timer = { Simple = function(_, fn) fn() end }
player = { GetAll = function() return {} end, GetBots = function() return {} end }
team = { GetPlayers = function() return {} end }
ents = { FindByClass = function() return {} end }
file = { Find = function() return {} end }
concommand = { Add = function() end, Run = function() end }
physenv = { GetGravity = function() return Vector(0, 0, -600) end }
weapons = { GetStored = function() return nil end }

local traceLineFn = function() return { Hit = false, HitWorld = false, StartSolid = false } end
local traceHullFn = function() return { Hit = false, HitWorld = false, StartSolid = false } end
util = {
	TraceLine = function(td) return traceLineFn(td) end,
	TraceHull = function(td) return traceHullFn(td) end,
}

GAMEMODE = {
	Wave = 2,
	WaveActive = true,
	WaveEnd = 105.0,
	GetWave = function(self) return self.Wave end,
	GetWaveActive = function(self) return self.WaveActive end,
	GetWaveEnd = function(self) return self.WaveEnd end,
	ZombieClasses = {
		[1] = { Index = 1, Name = "Zombie", Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, HullDuck = { Vector(-16, -16, 0), Vector(16, 16, 36) }, JumpPower = 200 },
		[2] = { Index = 2, Name = "Fast Zombie", Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, HullDuck = { Vector(-16, -16, 0), Vector(16, 16, 36) }, JumpPower = 200 },
	},
}

D3bot = {
	UsingSourceNav = false,
	BotAngLerpFactor = 0.25,
	BotAttackAngLerpFactor = 0.25,
	BotAimPosVelocityOffshoot = 0,
	LinkBlacklistTTL = 25,
	Handlers = {},
	LinkMetadata = {},
	NodeMetadata = {},
	IsNavMeshNodeBlocked = function() return false end,
	CalculateJumpHeight = function(jp, g) return (jp * jp) / (2 * math.abs(g)) end,
	WorldCache = {
		_Humans = {},
		_Barricades = {},
		GetPlayers = function() return {} end,
		GetHumans = function() return D3bot.WorldCache._Humans end,
		GetSigils = function() return {} end,
		GetDeployables = function() return {} end,
		GetBarricades = function() return D3bot.WorldCache._Barricades end,
		IsBarricadeEntity = function(e) return e and (e._barricade == true or (e.IsNailed and e:IsNailed())) end,
		IsNearBarricade = function() return false end,
	},
	ZS = {
		FindNearestBuiltNest = function() return nil, math.huge end,
		CountAllBuiltNests = function() return 2 end,
		GetClosestHuman = function(pos)
			local best, bestD = nil, math.huge
			for i = 1, #D3bot.WorldCache._Humans do
				local h = D3bot.WorldCache._Humans[i]
				if IsValid(h) then
					local d = pos:Distance(h:GetPos())
					if d < bestD then bestD, best = d, h end
				end
			end
			return best, bestD
		end,
		IsSigilCorrupted = function() return false end,
	},
}

function D3bot.NewSortedQueue(cmp)
	local items = {}
	local q = {}
	function q:Enqueue(x) for i = 1, #items do if items[i] == x then return end end items[#items + 1] = x end
	function q:Dequeue()
		if #items == 0 then return nil end
		local bi = 1
		for i = 2, #items do if cmp(items[bi], items[i]) then bi = i end end
		return table.remove(items, bi)
	end
	return q
end

function include(relPath) return dofile(D3DIR .. "/" .. relPath:gsub("^d3bot/", "")) end
dofile(D3DIR .. "/azlib.lua")("D3bot", { "1_navmesh.lua" }, "d3bot/")
dofile(D3DIR .. "/sh_utilities.lua")
dofile(D3DIR .. "/sv_navgraph.lua")
dofile(D3DIR .. "/sv_path.lua")
dofile(D3DIR .. "/sv_flowfield.lua")
dofile(D3DIR .. "/sv_zs_classtraits.lua")
dofile(D3DIR .. "/sv_extend_player.lua")
dofile(D3DIR .. "/sv_zs_director.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_fallback.lua")
D3bot.ClassTraits.Refresh()

local function makeBot(clsIdx, pos, wep)
	local b = setmetatable({
		_valid = true,
		_clsIdx = clsIdx or 1,
		_pos = pos or Vector(0, 0, 0),
		_vel = Vector(0, 0, 0),
		_ang = Angle(0, 0, 0),
		_wep = wep or { _valid = true, MeleeReach = 60 },
		_hp = 200,
		_maxHp = 200,
		_onGround = true,
		_moveType = MOVETYPE_WALK,
	}, PlayerMeta)
	function b:IsPlayer() return true end
	function b:Team() return TEAM_UNDEAD end
	function b:Alive() return true end
	function b:Health() return self._hp end
	function b:GetMaxHealth() return self._maxHp end
	function b:GetPos() return self._pos end
	function b:EyePos() return self._pos + Vector(0, 0, 60) end
	function b:GetShootPos() return self._pos + Vector(0, 0, 60) end
	function b:WorldSpaceCenter() return self._pos + Vector(0, 0, 36) end
	function b:GetViewOffsetDucked() return Vector(0, 0, 28) end
	function b:EyeAngles() return self._ang end
	function b:SetEyeAngles(a) self._ang = a end
	function b:GetAimVector() return self._ang:Forward() end
	function b:GetForward() return self._ang:Forward() end
	function b:GetVelocity() return self._vel end
	function b:GetMaxSpeed() return 220 end
	function b:GetMoveType() return self._moveType end
	function b:IsOnGround() return self._onGround end
	function b:WaterLevel() return 0 end
	function b:Crouching() return false end
	function b:GetActiveWeapon() return self._wep end
	function b:GetZombieClass() return self._clsIdx end
	function b:GetZombieClassTable() return GAMEMODE.ZombieClasses[self._clsIdx] end
	function b:GetHull() return Vector(-16, -16, 0), Vector(16, 16, 72) end
	function b:GetModelScale() return 1 end
	function b:GetGravity() return 1 end
	function b:EntIndex() return 7 end
	function b:D3bot_CheckStuck() return false, false end
	b:D3bot_InitializeOrReset()
	return b
end

local function makeHuman(pos)
	return {
		_valid = true,
		_pos = pos,
		IsPlayer = function() return true end,
		Team = function() return TEAM_HUMAN end,
		Alive = function() return true end,
		GetObserverMode = function() return OBS_MODE_NONE end,
		IsFlagSet = function() return false end,
		GetPos = function(self) return self._pos end,
		EyePos = function(self) return self._pos + Vector(0, 0, 64) end,
		WorldSpaceCenter = function(self) return self._pos + Vector(0, 0, 36) end,
		GetVelocity = function() return Vector(0, 0, 0) end,
	}
end

local function makeCmd()
	return {
		buttons = 0, fwd = 0, side = 0, up = 0, ang = Angle(0, 0, 0),
		ClearButtons = function(self) self.buttons = 0 end,
		ClearMovement = function(self) self.fwd, self.side, self.up = 0, 0, 0 end,
		SetButtons = function(self, b) self.buttons = b end,
		SetForwardMove = function(self, v) self.fwd = v end,
		SetSideMove = function(self, v) self.side = v end,
		SetUpMove = function(self, v) self.up = v end,
		SetViewAngles = function(self, a) self.ang = a end,
	}
end

-- ============================================================================
-- 1. P0-DOOR: 按 E 开门重试、齐腰转视角、状态清理、不抢锁、未撞停提前开门
-- ============================================================================
do
	check(D3bot.Basics.IsDoorEntity({ _valid = true, GetClass = function() return "func_door_sliding" end }), "P0-DOOR.1 识别 func_door_sliding 滑门")

	curTime = 200.0
	local closedDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "prop_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(0, 50, 36) end,
		WorldSpaceCenter = function() return Vector(0, 50, 36) end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}

	-- 眼高细射线未命中（看向 +X 门缝），但齐腰盒体沿 +Y 命中门板
	traceLineFn = function() return { Hit = false, HitWorld = false } end
	traceHullFn = function() return { Hit = true, HitWorld = false, Entity = closedDoor, HitPos = Vector(0, 50, 36) } end

	local db = makeBot(1, Vector(0, 0, 0))
	db._ang = Angle(0, 0, 0)
	db.D3bot_Mem.Angs = Angle(0, 0, 0)

	-- 首次脉冲：发 IN_USE，且把 mem.Angs 转向门板（yaw ~ +90）
	local a1 = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, a1, Vector(0, 1, 0))
	check(a1.Use == true and not a1.Attack, "P0-DOOR.2 首次探测未上钉门发出 IN_USE 且不砸门")
	check(math.abs(math.AngleDifference(db.D3bot_Mem.Angs.y, 90)) < 5, "P0-DOOR.3 齐腰盒体命中门板时自动将视角转向门板以命中 Source +use")

	-- ScanBarricadeOnHindrance 期间不得对正在按 E 试探的未上钉门抢锁砸门
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = closedDoor, HitPos = Vector(0, 50, 36) } end
	local hijacked = D3bot.Basics.ScanBarricadeOnHindrance(db, db.D3bot_Mem, true, Vector(0, 1, 0))
	check(hijacked == false and db.D3bot_Mem.BarricadeAttackEntity == nil, "P0-DOOR.4 正在按 E 试探期间 ScanBarricadeOnHindrance 绝不抢锁砸未上钉门")

	-- 0.6s 后门仍未开：NextDoorUsePulse 触发第 2 次重试按 E
	curTime = 200.6
	local a2 = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, a2, Vector(0, 1, 0))
	check(a2.Use == true and not a2.Attack and db.D3bot_Mem.Volatile.DoorUseCount == 2, "P0-DOOR.5 NextDoorUsePulse 生效，0.55s 后准确重试第 2 次按 E")

	-- 离开门范围后再次撞同一扇门：旧 DoorUse 状态已清空，重新按 E 而非直接砸门
	curTime = 201.0
	traceLineFn = function() return { Hit = false, HitWorld = false } end
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	local aAway = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, aAway, Vector(0, 1, 0))
	check(db.D3bot_Mem.Volatile.DoorUseEntity == nil and db.D3bot_Mem.Volatile.DoorUseTime == nil, "P0-DOOR.6 脱离门后彻底清空 DoorUseEntity/DoorUseTime 防止残留状态直接砸门")

	curTime = 202.0
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = closedDoor, HitPos = Vector(0, 50, 36) } end
	local aBack = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, aBack, Vector(0, 1, 0))
	check(aBack.Use == true and not aBack.Attack, "P0-DOOR.7 再次接近同一扇门时重新按 E 开门而非直接升级砸门")

	-- 移动中（未撞停 facesHindrance == false）也应提前触发按 E 开门
	curTime = 205.0
	local walkDoorBot = makeBot(1, Vector(0, 0, 0))
	walkDoorBot._vel = Vector(200, 0, 0) -- full speed, NOT hindered!
	local _, wActs, _, _, _, _, _, _, wHind = D3bot.Basics.Walk(walkDoorBot, Vector(200, 0, 0), nil)
	check(wHind == false and wActs.Use == true and not wActs.Attack, "P0-DOOR.8 正常奔跑接近门时（未撞停）提前触发按 E 开门")

	traceLineFn = function() return { Hit = false, HitWorld = false } end
	traceHullFn = function() return { Hit = false, HitWorld = false } end
end

-- ============================================================================
-- 2. P0-AMBUSH: 无防线禁伏击、3D 到达判定、12s 超时不无限重试、无点/间歇退出
-- ============================================================================
do
	curTime = 300.0
	GAMEMODE.Wave = 3
	GAMEMODE.WaveActive = true
	GAMEMODE.WaveEnd = 305.0 -- within 10s countdown

	local ab = makeBot(1, Vector(0, 0, 0))
	D3bot.WorldCache._Barricades = {}
	check(D3bot.Director.ShouldStartAmbush(ab) == false, "P0-AMBUSH.1 地图无活跃防线时 ShouldStartAmbush 返回 false，禁止空旷图莫名蹲地")

	D3bot.WorldCache._Barricades = { { _valid = true, _barricade = true } }
	D3bot.Director._AmbushWave = -1
	D3bot.Director._AmbushSlots = {}
	D3bot.Director.ShouldStartAmbush(ab) -- initializes staggered slot
	curTime = 304.5 -- past max 4.0s stagger window
	check(D3bot.Director.ShouldStartAmbush(ab) == true, "P0-AMBUSH.2 存在活跃防线且进入波次最后 10s 时允许触发伏击")

	-- 3D 到达判定：XY 相同但楼层相差 120u，不得原地蹲死
	local UF = D3bot.Handlers.Undead_Fallback
	check(UF.BarricadeAmbushTimeout == 12, "P0-AMBUSH.3 伏击超时由 30s 收紧至 12s")

	local floorBot = makeBot(1, Vector(500, 500, 0))
	floorBot.D3bot_Mem.Volatile.BehaviorState = "ambush"
	floorBot.D3bot_Mem.Volatile.AmbushPosition = Vector(500, 500, 120) -- 上层 120u
	floorBot.D3bot_Mem.Volatile.AmbushStartTime = curTime
	floorBot.D3bot_Mem.PosTgtOrNil = Vector(500, 500, 120)
	local fCmd = makeCmd()
	UF.UpdateBotCmdFunction(floorBot, fCmd)
	check(bit.band(fCmd.buttons, IN_DUCK) == 0, "P0-AMBUSH.4 伏击点在楼上(+120u)而 XY 重合时绝不原地蹲死")

	-- 4s 找不到有效伏击点 -> 立刻放弃伏击，且不重置 AmbushTriggered
	local oldDir = D3bot.Director
	D3bot.Director = {
		ShouldStartAmbush = function() return true end,
		RequestAmbushSpot = function() end,
		GetAmbushSpot = function() return nil end,
		ClearAmbush = function() end,
	}
	D3bot.WorldCache._Humans = { makeHuman(Vector(1500, 0, 0)) }
	local noSpotBot = makeBot(1, Vector(0, 0, 0))
	noSpotBot.D3bot_Mem.Volatile.BehaviorState = "ambush"
	noSpotBot.D3bot_Mem.Volatile.AmbushTriggered = true
	noSpotBot.D3bot_Mem.Volatile.AmbushWave = 3
	noSpotBot.D3bot_Mem.Volatile.AmbushStartTime = curTime - 4.5
	noSpotBot.D3bot_Mem.Volatile.NextBehaviorCheck = 0
	UF.ThinkFunction(noSpotBot)
	check(noSpotBot.D3bot_Mem.Volatile.BehaviorState == "normal" and noSpotBot.D3bot_Mem.Volatile.AmbushTriggered == true, "P0-AMBUSH.5 超过 4s 找不到伏击点立刻退出伏击，且同波次不无限重试")

	-- 波次间歇期（WaveActive == false）立即退出伏击
	GAMEMODE.WaveActive = false
	local interBot = makeBot(1, Vector(0, 0, 0))
	interBot.D3bot_Mem.Volatile.BehaviorState = "ambush"
	interBot.D3bot_Mem.Volatile.AmbushPosition = Vector(500, 500, 0)
	interBot.D3bot_Mem.Volatile.AmbushStartTime = curTime - 1.0
	interBot.D3bot_Mem.Volatile.AmbushWave = 3
	interBot.D3bot_Mem.Volatile.NextBehaviorCheck = 0
	UF.ThinkFunction(interBot)
	check(interBot.D3bot_Mem.Volatile.BehaviorState == "normal", "P0-AMBUSH.6 波次间歇期立即退出伏击状态")

	GAMEMODE.WaveActive = true
	D3bot.Director = oldDir
end

-- ============================================================================
-- 3. P0-ZNAV: 高低差 52u 切点、向下深坑/隔沟拦截、速僵落差重算、FlowField 上爬拦截
-- ============================================================================
do
	curTime = 400.0
	local zMesh = D3bot.NewNavMesh()
	local nGround = zMesh:NewNode(); nGround:SetParam("X", 0); nGround:SetParam("Y", 0); nGround:SetParam("Z", 0)
	local nUpper = zMesh:NewNode(); nUpper:SetParam("X", 10); nUpper:SetParam("Y", 0); nUpper:SetParam("Z", 80)
	local nNext = zMesh:NewNode(); nNext:SetParam("X", 120); nNext:SetParam("Y", 0); nNext:SetParam("Z", 80)
	zMesh:ForceGetLink(nGround, nUpper)
	zMesh:ForceGetLink(nUpper, nNext)
	D3bot.UsingSourceNav = false
	D3bot.GetLiveMapNavMesh = function() return zMesh end

	-- 1) UpdatePathProgress: 80u 高度差不再提前推进航点（原 100u 会误判到达）
	local zb = makeBot(1, Vector(0, 0, 0))
	zb.D3bot_Mem.NodeOrNil = nGround
	zb.D3bot_Mem.NextNodeOrNil = nUpper
	zb.D3bot_Mem.RemainingNodes = { nNext }
	zb:D3bot_UpdatePathProgress()
	check(zb.D3bot_Mem.NextNodeOrNil == nUpper, "P0-ZNAV.1 常规航点垂直容差收紧至 52u，相距 80u 的上层节点绝不提前切点")

	-- 2) CanWalkDirectlyTo: 拦截向下深坑(>140u) 与隔沟断崖(中点无地面)
	local highBot = makeBot(1, Vector(0, 0, 200))
	local lowHuman = makeHuman(Vector(200, 0, 0))
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	check(highBot:D3bot_CanWalkDirectlyTo(lowHuman) == false, "P0-ZNAV.2 CanWalkDirectlyTo 拦截向下 200u 大落差，防止从高台直冲护栏")

	local bridgeBot = makeBot(1, Vector(0, 0, 0))
	local acrossGapHuman = makeHuman(Vector(220, 0, 0))
	traceLineFn = function(td)
		-- Bot 脚下(x=0)有地面，但中点(x=110)下方是深沟无地面
		if math.abs(td.start.x) < 10 then
			return { Hit = true, HitWorld = true, HitPos = Vector(0, 0, 0) }
		end
		return { Hit = false, HitWorld = false }
	end
	check(bridgeBot:D3bot_CanWalkDirectlyTo(acrossGapHuman) == false, "P0-ZNAV.3 CanWalkDirectlyTo 识别中点深沟断崖，强制走 NavMesh 绕桥")
	traceLineFn = function() return { Hit = false, HitWorld = false } end

	-- 3) ShouldRecomputePath: 未在爬墙/扑击的 Fast Zombie 跌落 >78u 立即触发重算
	local fastWep = { _valid = true, PounceVelocity = 700, GetClimbing = function() return false end }
	local fastBot = makeBot(2, Vector(0, 0, 0), fastWep)
	fastBot.D3bot_Mem.NodeOrNil = nGround
	fastBot.D3bot_Mem.NextNodeOrNil = nUpper -- z=80 (> 78u above bot)
	fastBot.D3bot_Mem.TgtOrNil = lowHuman
	fastBot.D3bot_Mem.PathTarget = lowHuman
	fastBot.D3bot_Mem.NextPathRecompute = 0
	check(fastBot:D3bot_ShouldRecomputePath() == true, "P0-ZNAV.4 未处于爬墙/扑击状态的速僵低于下一节点 >78u 时立即重算路径")

	-- 4) FlowField: 未标注 >70u 上爬断崖不可通行，梯子边可通行，小幅上爬附带代价
	local ffMesh = D3bot.NewNavMesh()
	local fLow = ffMesh:NewNode(); fLow:SetParam("X", 0); fLow:SetParam("Y", 0); fLow:SetParam("Z", 0)
	local fCliff = ffMesh:NewNode(); fCliff:SetParam("X", 60); fCliff:SetParam("Y", 0); fCliff:SetParam("Z", 120)
	ffMesh:ForceGetLink(fLow, fCliff) -- 未标 Jumping/Ladder 的 120u 陡崖
	D3bot.GetLiveMapNavMesh = function() return ffMesh end
	D3bot.FlowField.RebuildNow({ fCliff }, {})
	check(D3bot.FlowField.GetDistToHuman(fLow) == math.huge, "P0-ZNAV.5 FlowField 拦截未标注 >70u 向上陡崖边")

	local fLadLow = ffMesh:NewNode(); fLadLow:SetParam("X", 0); fLadLow:SetParam("Y", 200); fLadLow:SetParam("Z", 0)
	local fLadHigh = ffMesh:NewNode(); fLadHigh:SetParam("X", 0); fLadHigh:SetParam("Y", 200); fLadHigh:SetParam("Z", 180)
	local fLadLink = ffMesh:ForceGetLink(fLadLow, fLadHigh)
	fLadLink:SetParam("Path", "Ladder")
	D3bot.FlowField.RebuildNow({ fLadHigh }, {})
	check(D3bot.FlowField.GetDistToHuman(fLadLow) < math.huge, "P0-ZNAV.6 FlowField 保留 Path=Ladder 梯子边垂直通行")

	local fRampA = ffMesh:NewNode(); fRampA:SetParam("X", 0); fRampA:SetParam("Y", 400); fRampA:SetParam("Z", 0)
	local fRampB = ffMesh:NewNode(); fRampB:SetParam("X", 100); fRampB:SetParam("Y", 400); fRampB:SetParam("Z", 40)
	ffMesh:ForceGetLink(fRampA, fRampB)
	D3bot.FlowField.RebuildNow({ fRampB }, {})
	local expectedCost = math.sqrt(100 * 100 + 40 * 40) + 40 * 0.5
	check(math.abs(D3bot.FlowField.GetDistToHuman(fRampA) - expectedCost) < 1e-2, "P0-ZNAV.7 FlowField 对向上爬坡边附加合理高差代价(+0.5*dz)")
end

-- ============================================================================
-- 4. P0-DOOR-BREAK: 上锁可破坏门、双开门切扇保计时、已锁防抢回、func_breakable 探测、敞开门推不开兜底打门、高门 NearestPoint
-- ============================================================================
do
	D3bot.WorldCache._Barricades = {}
	-- 4.1 Locked breakable func_door_rotating -> immediate attack (no futile E pulse)
	curTime = 500.0
	local lockedFuncDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(40, 0, 64) end,
		WorldSpaceCenter = function() return Vector(40, 0, 64) end,
		BoundingRadius = function() return 64 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		IsDoorLocked = function() return true end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = lockedFuncDoor, HitPos = Vector(40, 0, 64) } end
	local lb = makeBot(1, Vector(0, 0, 0))
	local lAct = {}
	D3bot.Basics.TryInteractDoor(lb, lb.D3bot_Mem, lAct, Vector(1, 0, 0), true)
	check(lAct.Attack == true and not lAct.Use and lb.D3bot_Mem.BarricadeAttackEntity == lockedFuncDoor,
		"P0-DOOR-BREAK.1 上锁且可破坏的 func_door_rotating 直接锁门攻击，不再无效按 E")

	-- 4.2 Spawnflag 2048 locked prop_door_rotating -> invulnerable, must NOT immediate-attack
	curTime = 501.0
	local invulPropDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "prop_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(40, 0, 64) end,
		WorldSpaceCenter = function() return Vector(40, 0, 64) end,
		BoundingRadius = function() return 58 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		HasSpawnFlags = function(_, f) return f == 2048 end,
		IsDoorLocked = function() return true end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = invulPropDoor, HitPos = Vector(40, 0, 64) } end
	local ib = makeBot(1, Vector(0, 0, 0))
	local iAct = {}
	D3bot.Basics.TryInteractDoor(ib, ib.D3bot_Mem, iAct, Vector(1, 0, 0), true)
	check(iAct.Use == true and not iAct.Attack,
		"P0-DOOR-BREAK.2 spawnflag 2048 上锁道具门按 sv_objecthealth 不可破坏，不触发直接砸门")

	-- 4.3 Double door leaf switch (within 140u while hindered) preserves DoorInteractSince -> escalates at 1.8s
	curTime = 510.0
	local leafA = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(40, -56, 64) end,
		WorldSpaceCenter = function() return Vector(40, -28, 64) end,
		BoundingRadius = function() return 64 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		IsDoorLocked = function() return false end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}
	local leafB = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(40, 56, 64) end, -- 112u from leafA (<= 140u)
		WorldSpaceCenter = function() return Vector(40, 28, 64) end,
		BoundingRadius = function() return 64 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		IsDoorLocked = function() return false end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}
	local ddb = makeBot(1, Vector(0, 0, 0))
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = leafA, HitPos = Vector(40, -10, 64) } end
	D3bot.Basics.TryInteractDoor(ddb, ddb.D3bot_Mem, {}, Vector(1, 0, 0), true)
	curTime = 510.5
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = leafB, HitPos = Vector(40, 10, 64) } end
	local ddAct1 = {}
	D3bot.Basics.TryInteractDoor(ddb, ddb.D3bot_Mem, ddAct1, Vector(1, 0, 0), true)
	check(ddb.D3bot_Mem.Volatile.DoorInteractSince == 510.0 and ddAct1.Use == true,
		"P0-DOOR-BREAK.3 双开门切到另一扇门板时保留 DoorInteractSince 并先试按一次 E")
	curTime = 511.9
	local ddAct2 = {}
	D3bot.Basics.TryInteractDoor(ddb, ddb.D3bot_Mem, ddAct2, Vector(1, 0, 0), true)
	check(ddAct2.Attack == true and ddb.D3bot_Mem.BarricadeAttackEntity == leafB,
		"P0-DOOR-BREAK.4 双开门累计受阻 >= 1.8s 后正常升级砸门，不再被切扇无限清零")

	-- 4.4 Already committed BarricadeAttackEntity == door is NOT overridden back to IN_USE
	curTime = 520.0
	local cb = makeBot(1, Vector(0, 0, 0))
	cb.D3bot_Mem.BarricadeAttackEntity = leafA
	cb.D3bot_Mem.BarricadeAttackPos = Vector(40, -10, 64)
	cb.D3bot_Mem.BarricadeLockUntil = curTime + 2.5
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = leafA, HitPos = Vector(40, -10, 64) } end
	local cAct = {}
	D3bot.Basics.TryInteractDoor(cb, cb.D3bot_Mem, cAct, Vector(1, 0, 0), true)
	check(cAct.Attack == true and cAct.Use == false,
		"P0-DOOR-BREAK.5 门已锁定为 BarricadeAttackEntity 时 TryInteractDoor 绝不压制回按 E")

	-- 4.5 Low-ROI open breakable door: push once at 1.6s, escalate to Attack if still wedged >= 1.6s later
	curTime = 530.0
	local openDoor = {
		_valid = true,
		Heal = 2030,
		TotalHeal = 2030,
		IsPlayer = function() return false end,
		GetClass = function() return "prop_door_rotating" end,
		GetAngles = function() return Angle(0, 90, 0) end,
		GetPos = function() return Vector(40, 0, 64) end,
		OBBCenter = function() return Vector(0, 23, 0) end,
		LocalToWorld = function() return Vector(17, 0, 64) end,
		WorldSpaceCenter = function() return Vector(17, 0, 64) end,
		BoundingRadius = function() return 58 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 2 end end,
	}
	local ob = makeBot(1, Vector(0, 0, 0))
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = openDoor, HitPos = Vector(20, 0, 64) } end
	D3bot.Basics.TryInteractDoor(ob, ob.D3bot_Mem, {}, Vector(1, 0, 0), true)
	curTime = 531.7
	local oAct1 = {}
	D3bot.Basics.TryInteractDoor(ob, ob.D3bot_Mem, oAct1, Vector(1, 0, 0), true)
	check(oAct1.Use == true and oAct1.Attack == false and ob.D3bot_Mem.Volatile.OpenDoorUseCount == 1,
		"P0-DOOR-BREAK.6 低性价比敞开门首次受阻 >= 1.6s 先推门一次")
	curTime = 532.0
	D3bot.Basics.TryInteractDoor(ob, ob.D3bot_Mem, {}, Vector(1, 0, 0), true)
	curTime = 533.7
	local oAct2 = {}
	D3bot.Basics.TryInteractDoor(ob, ob.D3bot_Mem, oAct2, Vector(1, 0, 0), true)
	check(oAct2.Attack == true and oAct2.Use == false and ob.D3bot_Mem.BarricadeAttackEntity == openDoor,
		"P0-DOOR-BREAK.7 推门一次仍受阻 >= 1.6s 后兜底升级为拆门")

	-- 4.6 D3bot_FindBarricadeEntity detects func_breakable / func_physbox (respects invul & m_takedamage=0)
	local brkDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_breakable" end,
		GetInternalVariable = function(_, k) if k == "m_takedamage" then return 2 end end,
		GetKeyValues = function() return { damagefilter = "" } end,
	}
	local invulBrk = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_breakable" end,
		GetInternalVariable = function(_, k) if k == "m_takedamage" then return 2 end end,
		GetKeyValues = function() return { damagefilter = "invul" } end,
	}
	local placeholderBrk = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_breakable" end,
		GetInternalVariable = function(_, k) if k == "m_takedamage" then return 2 end end,
		GetKeyValues = function() return { damagefilter = "" } end,
		Health = function() return 0 end,
		GetMaxHealth = function() return 1 end,
	}
	local fb = makeBot(1, Vector(0, 0, 0))
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = brkDoor, HitPos = Vector(40, 0, 50) } end
	local foundBrk = fb:D3bot_FindBarricadeEntity(1, Vector(1, 0, 0))
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = invulBrk, HitPos = Vector(40, 0, 50) } end
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	local foundInv = fb:D3bot_FindBarricadeEntity(1, Vector(1, 0, 0))
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = placeholderBrk, HitPos = Vector(40, 0, 50) } end
	local foundPlaceholder = fb:D3bot_FindBarricadeEntity(1, Vector(1, 0, 0))
	check(foundBrk == brkDoor and foundInv == nil and foundPlaceholder == nil,
		"P0-DOOR-BREAK.8 D3bot_FindBarricadeEntity 识别可破坏 func_breakable 并跳过 invul 与占位不可破坏体")

	-- 4.7 Walk uses NearestPoint(shootPos) for tall door lock distance
	curTime = 540.0
	local tallDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_door_rotating" end,
		GetPos = function() return Vector(40, 0, 120) end,
		WorldSpaceCenter = function() return Vector(40, 0, 120) end,
		NearestPoint = function() return Vector(40, 0, 60) end, -- right in front of eyePos (0,0,60)!
		BoundingRadius = function() return 64 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return 0 end end,
	}
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = tallDoor, HitPos = Vector(40, 0, 60) } end
	local tb = makeBot(1, Vector(0, 0, 0))
	tb.D3bot_Mem.BarricadeAttackEntity = tallDoor
	tb.D3bot_Mem.BarricadeAttackPos = Vector(40, 0, 120) -- > 108u from feet (0,0,0)!
	tb.D3bot_Mem.BarricadeLockUntil = curTime + 2.5
	local _, tActs = D3bot.Basics.Walk(tb, Vector(200, 0, 0), nil)
	check(tActs.Attack == true and tb.D3bot_Mem.BarricadeAttackEntity == tallDoor,
		"P0-DOOR-BREAK.9 Walk 按 NearestPoint(shootPos) 判距，高大门板不被误清锁")

	-- 4.8 GetInternalVariable returning 0 values (real GMod func_door_rotating without m_eDoorState) must not throw
	curTime = 545.0
	local noVarDoor = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "func_door_rotating" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetPos = function() return Vector(40, 0, 64) end,
		WorldSpaceCenter = function() return Vector(40, 0, 64) end,
		BoundingRadius = function() return 64 end,
		GetKeyValues = function() return { damagefilter = "" } end,
		GetInternalVariable = function() end, -- returns 0 values, not nil!
	}
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = noVarDoor, HitPos = Vector(40, 0, 64) } end
	local nb = makeBot(1, Vector(0, 0, 0))
	local okNoVar, errNoVar = pcall(D3bot.Basics.TryInteractDoor, nb, nb.D3bot_Mem, {}, Vector(1, 0, 0), true)
	check(okNoVar == true, "P0-DOOR-BREAK.10 GetInternalVariable 返回 0 个值时不触发 tonumber 报错: " .. tostring(errNoVar))

	traceLineFn = function() return { Hit = false, HitWorld = false } end
	traceHullFn = function() return { Hit = false, HitWorld = false } end
end

-- ============================================================================
-- 5. P0-UNREACHABLE: 普通僵尸打不到高台人类时临时拉黑并切换至可达目标
-- ============================================================================
do
	curTime = 600.0
	local UF = D3bot.Handlers.Undead_Fallback
	local highHuman = makeHuman(Vector(20, 0, 200))
	local groundHuman = makeHuman(Vector(300, 0, 0))
	D3bot.WorldCache._Humans = { highHuman, groundHuman }
	traceLineFn = function() return { Hit = false, HitWorld = false } end
	traceHullFn = function() return { Hit = false, HitWorld = false } end

	local gz = makeBot(1, Vector(0, 0, 0))
	gz.D3bot_Mem.TgtOrNil = highHuman
	gz.D3bot_Mem.NextNodeOrNil = nil
	gz.D3bot_Mem.RemainingNodes = {}
	gz.D3bot_Mem.nextUpdateSurroundingPlayers = 0
	UF.ThinkFunction(gz)
	check(gz.D3bot_Mem.TgtOrNil == groundHuman
		and gz.D3bot_Mem.Volatile.UnreachableTargets ~= nil
		and (gz.D3bot_Mem.Volatile.UnreachableTargets[highHuman] or 0) > curTime,
		"P0-UNREACHABLE.1 无路径且高差 >90u 时普通僵尸自动拉黑高台人类并切换至地面目标")

	-- Fast Zombie (climb/pounce) keeps targeting high human
	local fz = makeBot(2, Vector(0, 0, 0))
	fz.D3bot_Mem.TgtOrNil = highHuman
	fz.D3bot_Mem.NextNodeOrNil = nil
	fz.D3bot_Mem.RemainingNodes = {}
	fz.D3bot_Mem.nextUpdateSurroundingPlayers = 0
	UF.ThinkFunction(fz)
	check(fz.D3bot_Mem.TgtOrNil == highHuman,
		"P0-UNREACHABLE.2 可攀爬/扑击的速僵不无视高台人类")

	-- RerollTarget falls back when ALL humans are ignored (never freeze at nil target)
	gz.D3bot_Mem.Volatile.UnreachableTargets[groundHuman] = curTime + 12
	UF.RerollTarget(gz)
	check(gz.D3bot_Mem.TgtOrNil ~= nil,
		"P0-UNREACHABLE.3 所有目标都在临时拉黑表时回退兜底，不冻结在无目标")
end

print(string.format("\n31_debot_p0_door_ambush_z: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
