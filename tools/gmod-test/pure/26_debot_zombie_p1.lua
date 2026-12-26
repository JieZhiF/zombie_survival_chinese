-- Pure LuaJIT test suite for DEbot Zombie AI P1 Fixes (11 items)
-- Verifies:
--   P1-NAV-04: Per-bot soft edge penalty (+1500), never penalizes on empty trace / teammates
--   P1-NAV-05: Deterministic 1-tick jump release, flat-ground knee/chest auto-vault, smooth ladder dismount
--   P1-NAV-06: Net-displacement stuck recovery (>85u clear), Boss clear-neighbor warp (120-400u), unified crab/creeper recovery
--   P1-CADE-03: No 1.5s LastDamage blind gap on multi-layer barricades, moveDir probe, true MeleeReach swing range
--   P1-CADE-04: Door angle/state tracking (no immediate re-close), Headcrab & Flesh Creeper active barricade scan
--   P1-CLS-05: Flesh Creeper <=28u build stop, 768u owner-protected nest check, NavMesh backoff, IN_RELOAD leap
--   P1-CLS-06: Headcrab 450/470 vel + min pitch + 0.9s windup + burrow-heal + no blind 1s stops
--   P1-CLS-07: Dynamic wall-climb + <200u/s clamp, PounceAuto <8 deg convergence gate, mid-life class transform refresh
--   P1-DEC-02: Zero-delay target validity check, 0.25s hysteresis scan breaking behind-wall fixation, A* budget lifted
--   P1-DEC-03: Deterministic smooth aim lead (no 66Hz jitter), no blind Attack/Use on crowding, jump-arc air-duck
--   P1-DEC-04: Ambush NavMesh routing, combat entry guard, instant cancel on damage

local bit = require("bit")
_G.bit = bit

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

-- Minimal GMod vector/angle/globals harness
SERVER = true
CLIENT = false
function Color(r, g, b, a) return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 } end
function ColorAlpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
function MsgC() end
function AddCSLuaFile() end
function PrintMessage() end
function isfunction(x) return type(x) == "function" end
function math.Round(v) return math.floor(v + 0.5) end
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

local curTime = 100
function CurTime() return curTime end
function RealTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and x._valid ~= false end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function tobool(x) return x == true or x == 1 or x == "1" end
function math.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
function math.Rand(lo, hi) return lo + math.random() * (hi - lo) end
function math.AngleDifference(a, b)
	local d = ((a - b) + 180) % 360 - 180
	return d
end
function Lerp(t, a, b) return a + (b - a) * t end

local VectorMeta = {}
VectorMeta.__index = VectorMeta
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VectorMeta)
end
function VectorMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VectorMeta.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function VectorMeta.__unm(a) return Vector(-a.x, -a.y, -a.z) end
function VectorMeta.__mul(a, b)
	if type(a) == "number" then return Vector(a * b.x, a * b.y, a * b.z) end
	return Vector(a.x * b, a.y * b, a.z * b)
end
function VectorMeta:DistToSqr(b)
	local dx, dy, dz = self.x - b.x, self.y - b.y, self.z - b.z
	return dx * dx + dy * dy + dz * dz
end
function VectorMeta:Distance(b) return math.sqrt(self:DistToSqr(b)) end
function VectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VectorMeta:Length() return math.sqrt(self:LengthSqr()) end
function VectorMeta:Length2DSqr() return self.x * self.x + self.y * self.y end
function VectorMeta:Length2D() return math.sqrt(self:Length2DSqr()) end
function VectorMeta:Normalize()
	local l = self:Length()
	if l > 1e-8 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
end
function VectorMeta:GetNormalized()
	local l = self:Length()
	if l > 1e-8 then return Vector(self.x / l, self.y / l, self.z / l) end
	return Vector(0, 0, 0)
end
function VectorMeta:Mul(s) self.x, self.y, self.z = self.x * s, self.y * s, self.z * s end
function VectorMeta:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function VectorMeta:Angle()
	local yaw = math.deg(math.atan2(self.y, self.x))
	local pitch = math.deg(math.atan2(-self.z, self:Length2D()))
	return Angle(pitch, yaw, 0)
end

local AngleMeta = {}
AngleMeta.__index = AngleMeta
function Angle(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, AngleMeta)
end
function AngleMeta:Forward()
	local pr, yr = math.rad(self.p), math.rad(self.y)
	local cp = math.cos(pr)
	return Vector(cp * math.cos(yr), cp * math.sin(yr), -math.sin(pr))
end
function AngleMeta:Right()
	local yr = math.rad(self.y - 90)
	return Vector(math.cos(yr), math.sin(yr), 0)
end
function LerpVector(t, a, b)
	return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end
function LerpAngle(t, a, b)
	local dp = math.AngleDifference(b.p, a.p)
	local dy = math.AngleDifference(b.y, a.y)
	return Angle(a.p + dp * t, a.y + dy * t, 0)
end
angle_zero = Angle(0, 0, 0)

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
MASK_SOLID = 33570827
MASK_SOLID_BRUSHONLY = 16395
MASK_PLAYERSOLID = 33636363
MASK_SHOT_HULL = 100679691
CONTENTS_SOLID = 1
CONTENTS_GRATE = 8
CONTENTS_MOVEABLE = 16384
CONTENTS_PLAYERCLIP = 65536
MOVETYPE_WALK = 2
MOVETYPE_LADDER = 9
TEAM_UNDEAD = 3
TEAM_HUMAN = 4
TEAM_SURVIVOR = 4
OBS_MODE_NONE = 0
FL_NOTARGET = 65536

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	if name == "Vector" then return VectorMeta end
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
function include() end
physenv = { GetGravity = function() return Vector(0, 0, -600) end }
concommand = { Run = function() end }

-- Programmable trace hooks
local traceLineFn = function() return { Hit = false, HitWorld = false, StartSolid = false } end
local traceHullFn = function() return { Hit = false, HitWorld = false, StartSolid = false } end
local traceEntityFn = function() return { Hit = false, HitWorld = false, StartSolid = false } end
util = {
	TraceLine = function(td) return traceLineFn(td) end,
	TraceHull = function(td) return traceHullFn(td) end,
	TraceEntity = function(td, ent) return traceEntityFn(td, ent) end,
	PointContents = function() return 0 end,
}

GAMEMODE = {
	Wave = 3,
	MaxLegDamage = 20,
	GetWave = function(self) return self.Wave end,
	GetWaveActive = function() return true end,
	ZombieClasses = {
		[1] = { Index = 1, Name = "Zombie", Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, HullDuck = { Vector(-16, -16, 0), Vector(16, 16, 36) }, JumpPower = 200 },
		[2] = { Index = 2, Name = "Zombie Torso", Hull = { Vector(-16, -16, 0), Vector(16, 16, 28) }, HullDuck = { Vector(-16, -16, 0), Vector(16, 16, 28) }, JumpPower = 150, IsTorso = true },
		[3] = { Index = 3, Name = "Headcrab", Hull = { Vector(-12, -12, 0), Vector(12, 12, 24) }, JumpPower = 200 },
		[4] = { Index = 4, Name = "Poison Headcrab", Hull = { Vector(-12, -12, 0), Vector(12, 12, 24) }, JumpPower = 200 },
		[5] = { Index = 5, Name = "Flesh Creeper", Hull = { Vector(-16, -16, 0), Vector(16, 16, 56) }, JumpPower = 200 },
		[6] = { Index = 6, Name = "Titan", Boss = true, ModelScale = 1.6, Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, HullDuck = { Vector(-16, -16, 0), Vector(16, 16, 36) }, JumpPower = 200 },
		[7] = { Index = 7, Name = "Fast Zombie", Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
		[8] = { Index = 8, Name = "Agile Dead", Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
	},
}

D3bot = {
	UsingSourceNav = false,
	BotAngLerpFactor = 0.25,
	BotAttackAngLerpFactor = 0.25,
	BotAimPosVelocityOffshoot = 0.35,
	LinkBlacklistTTL = 25,
	StuckSuicideEnabled = true,
	StuckSuicideSec = 15,
	Handlers = {},
	LinkMetadata = {},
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

local base = "gamemodes/zombiesurvival/gamemode/d3bot/"
function include(relPath) return dofile(base .. relPath:gsub("^d3bot/", "")) end
dofile(base .. "azlib.lua")("D3bot", { "1_navmesh.lua" }, "d3bot/")
dofile(base .. "sh_utilities.lua")
dofile(base .. "sv_path.lua")
dofile(base .. "sv_navgraph.lua")
dofile(base .. "sv_zs_classtraits.lua")
dofile(base .. "sv_extend_player.lua")
dofile(base .. "sv_zs_bot_handler/basics.lua")
dofile(base .. "sv_zs_bot_handler/handle.lua")
dofile(base .. "sv_zs_bot_handler/handlers/undead_fallback.lua")
dofile(base .. "sv_zs_bot_handler/handlers/undead_headcrab.lua")
dofile(base .. "sv_zs_bot_handler/handlers/undead_fleshcreeper.lua")
D3bot.ClassTraits.Refresh()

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

local function makeHuman(pos, alive)
	return {
		_valid = true,
		_pos = pos,
		_vel = Vector(0, 0, 0),
		_alive = alive ~= false,
		IsPlayer = function() return true end,
		Team = function() return TEAM_HUMAN end,
		Alive = function(self) return self._alive end,
		GetObserverMode = function() return OBS_MODE_NONE end,
		IsFlagSet = function() return false end,
		GetPos = function(self) return self._pos end,
		EyePos = function(self) return self._pos + Vector(0, 0, 64) end,
		WorldSpaceCenter = function(self) return self._pos + Vector(0, 0, 36) end,
		GetVelocity = function(self) return self._vel end,
		GetPhysicsObject = function() return nil end,
		GetClass = function() return "player" end,
		NearestPoint = function(self, p)
			local c = self._pos + Vector(0, 0, 36)
			local d = p - c
			local l = d:Length()
			if l <= 16 then return p end
			return c + d * (16 / l)
		end,
	}
end

local function makeBot(classIdx, pos, wep)
	local b = setmetatable({
		_valid = true,
		_classIdx = classIdx or 1,
		_pos = pos or Vector(0, 0, 0),
		_vel = Vector(0, 0, 0),
		_ang = Angle(0, 0, 0),
		_wep = wep or { _valid = true, MeleeReach = 60, GetNextPrimaryFire = function() return 0 end, GetNextSecondaryFire = function() return 0 end },
		_hp = 200,
		_maxHp = 200,
		_onGround = true,
		_moveType = MOVETYPE_WALK,
		_killed = false,
	}, PlayerMeta)
	function b:IsPlayer() return true end
	function b:Team() return TEAM_UNDEAD end
	function b:Alive() return not self._killed end
	function b:Kill() self._killed = true end
	function b:Health() return self._hp end
	function b:GetMaxHealth() return self._maxHp end
	function b:GetPos() return self._pos end
	function b:SetPos(p) self._pos = p end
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
	function b:GetZombieClass() return self._classIdx end
	function b:GetZombieClassTable() return GAMEMODE.ZombieClasses[self._classIdx] end
	function b:GetHull()
		local c = GAMEMODE.ZombieClasses[self._classIdx]
		local s = (c and c.ModelScale) or 1
		local h = (c and c.Hull) or { Vector(-16, -16, 0), Vector(16, 16, 72) }
		return h[1] * s, h[2] * s
	end
	function b:GetModelScale() return (GAMEMODE.ZombieClasses[self._classIdx] and GAMEMODE.ZombieClasses[self._classIdx].ModelScale) or 1 end
	function b:GetGravity() return 1 end
	function b:EntIndex() return 1 end
	function b:D3bot_CheckStuck() return false, false end
	b:D3bot_InitializeOrReset()
	return b
end

local function setNodePos(node, x, y, z)
	node:SetParam("X", x)
	node:SetParam("Y", y)
	node:SetParam("Z", z)
	node.Pos = Vector(x, y, z)
end

-- ============================================================================
-- P1-NAV-04: Per-bot soft edge penalty (+1500), never blacklist globally or on empty hit
-- ============================================================================
do
	local mesh = D3bot.NewNavMesh()
	local nA = mesh:NewNode(); setNodePos(nA, 0, 0, 0)
	local nB = mesh:NewNode(); setNodePos(nB, 100, 0, 0)
	local nDetour = mesh:NewNode(); setNodePos(nDetour, 50, 120, 0)
	local linkAB = mesh:ForceGetLink(nA, nB)
	mesh:ForceGetLink(nA, nDetour)
	mesh:ForceGetLink(nDetour, nB)
	D3bot.GetLiveMapNavMesh = function() return mesh end

	local bot1 = makeBot(1, Vector(0, 0, 0))
	local bot2 = makeBot(1, Vector(0, 0, 0))

	-- 1) Empty trace (not tr.Hit) must NEVER penalize the edge
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	bot1.D3bot_Mem.HindranceSince = curTime - 2
	bot1.D3bot_Mem.SidestepCount = 3
	bot1.D3bot_Mem.SidestepUntil = curTime - 0.1
	D3bot.Basics.ApplyObstacleAvoidance(bot1, bot1.D3bot_Mem, {}, true, nA, nB)
	check(bot1:D3bot_GetEdgePenalty(nA, nB) == 0, "P1-NAV-04.1 未命中实体(not tr.Hit)绝不施加边惩罚")

	-- 2) Solid world wall hit -> per-bot soft penalty (+1500), NOT global BlacklistedLinks
	traceHullFn = function() return { Hit = true, HitWorld = true } end
	bot1.D3bot_Mem.HindranceSince = curTime - 2
	bot1.D3bot_Mem.SidestepCount = 3
	bot1.D3bot_Mem.SidestepUntil = curTime - 0.1
	D3bot.Basics.ApplyObstacleAvoidance(bot1, bot1.D3bot_Mem, {}, true, nA, nB)
	check(bot1:D3bot_GetEdgePenalty(nA, nB) == 1500, "P1-NAV-04.2 撞实心墙对当前 Bot 施加 +1500 个人软代价")
	check(D3bot.IsLinkBlacklisted(linkAB) == false, "P1-NAV-04.3 不再调用全局拉黑封死全队路径")

	-- 3) bot1 detours via nDetour while bot2 still takes direct nA -> nB
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	bot1:D3bot_SetNodeTgtOrNil(nB)
	bot1:D3bot_UpdatePath(nil, nil)
	check(bot1.D3bot_Mem.NextNodeOrNil == nDetour, "P1-NAV-04.4 受罚 Bot 自动绕行低代价边 nDetour")

	bot2:D3bot_SetNodeTgtOrNil(nB)
	bot2:D3bot_UpdatePath(nil, nil)
	check(bot2.D3bot_Mem.NextNodeOrNil == nB, "P1-NAV-04.5 其余队友 Bot 不受影响仍走直达边 nB")
end

-- ============================================================================
-- P1-NAV-05: Deterministic jump, flat-ground knee/chest vault, smooth ladder exit
-- ============================================================================
do
	-- 1) Deterministic 1-tick jump (10/10 first-tick jumps, then 1-tick release)
	local jumpOkAll = true
	for i = 1, 10 do
		local jb = makeBot(1, Vector(0, 0, 0))
		local nCur = { Type = "node", Pos = Vector(0, 0, 0), Params = { Jump = "Always" } }
		jb.D3bot_Mem.NodeOrNil = nCur
		local _, acts1 = D3bot.Basics.Walk(jb, Vector(200, 0, 0), nil)
		local j1 = acts1.Jump == true
		local _, acts2 = D3bot.Basics.Walk(jb, Vector(200, 0, 0), nil)
		local j2 = acts2.Jump == true
		if not j1 or j2 then
			jumpOkAll = false
		end
	end
	check(jumpOkAll, "P1-NAV-05.1 消除 50% 随机吞跳：首帧 100% 起跳且次帧确定性释放 1 tick")

	-- 2) Flat-ground low obstacle (knee z+20 hits table, chest z+52 clear) -> auto vault Jump
	local vb = makeBot(1, Vector(0, 0, 0))
	vb._vel = Vector(0, 0, 0) -- facesHindrance = true
	traceLineFn = function(td)
		if td.start.z <= 25 then
			return { Hit = true, HitWorld = true, HitPos = Vector(20, 0, 20) }
		end
		return { Hit = false, HitWorld = false }
	end
	local _, vActs = D3bot.Basics.Walk(vb, Vector(200, 0, 0), nil) -- dz == 0
	check(vActs.Jump == true, "P1-NAV-05.2 平地矮障碍物（膝盖命中+胸部畅通）触发自动翻越起跳")
	traceLineFn = function() return { Hit = false, HitWorld = false } end

	-- 3) Smooth ladder dismount: no Jump+Use bounce-back, no BlockMovementUntil
	local lb = makeBot(1, Vector(0, 0, 180))
	lb._moveType = MOVETYPE_WALK
	lb.D3bot_Mem.IsOnLadder = true
	local _, lActs = D3bot.Basics.Walk(lb, Vector(100, 0, 180), nil)
	check(not lActs.Use and not lActs.Jump and lb.D3bot_Mem.BlockMovementUntil == nil, "P1-NAV-05.3 梯顶脱离不再强按 Jump+Use 弹飞或冻结移动 0.5s")
end

-- ============================================================================
-- P1-NAV-06: Net-displacement stuck recovery & Boss clear-neighbor warp
-- ============================================================================
do
	local sb = makeBot(1, Vector(0, 0, 0))
	curTime = 200
	D3bot.Basics.UpdateStuckRecovery(sb, sb.D3bot_Mem, {}, true, false, {})
	check(sb.D3bot_Mem.Volatile.StuckSince == 200, "P1-NAV-06.1 初始受阻记录 StuckSince 与锚点")

	-- Jitter at high velocity (>40u/s) but only 30u from anchor -> must NOT clear StuckSince!
	curTime = 203
	sb._pos = Vector(30, 0, 0)
	sb._vel = Vector(120, 0, 0)
	D3bot.Basics.UpdateStuckRecovery(sb, sb.D3bot_Mem, {}, false, false, {})
	check(sb.D3bot_Mem.Volatile.StuckSince == 200, "P1-NAV-06.2 原地高速抖动(净位移 30u < 85u)绝不重置卡死计时")

	-- True displacement >= 85u -> clears stuck timer
	curTime = 204
	sb._pos = Vector(100, 0, 0)
	D3bot.Basics.UpdateStuckRecovery(sb, sb.D3bot_Mem, {}, false, false, {})
	check(sb.D3bot_Mem.Volatile.StuckSince == nil, "P1-NAV-06.3 真实净位移 >= 85u 后正确清除卡死计时")

	-- Boss warp picks clear neighbor 120-400u away (skipping cramped MaxWidth=32 neighbor)
	local bossMesh = D3bot.NewNavMesh()
	local nStart = bossMesh:NewNode(); setNodePos(nStart, 0, 0, 0)
	local nCramped = bossMesh:NewNode(); setNodePos(nCramped, 200, 0, 0); nCramped:SetParam("MaxWidth", 32)
	local nWide = bossMesh:NewNode(); setNodePos(nWide, 0, 220, 0); nWide:SetParam("MaxWidth", 80)
	bossMesh:ForceGetLink(nStart, nCramped)
	bossMesh:ForceGetLink(nStart, nWide)
	D3bot.GetLiveMapNavMesh = function() return bossMesh end

	local boss = makeBot(6, Vector(0, 0, 0)) -- Titan: HullWidth = 32 * 1.6 = 51.2
	traceHullFn = function() return { Hit = false, HitWorld = false } end
	local warped = D3bot.Handlers.Undead_Fallback.TryWarpBossToNavNode(boss)
	check(warped == true and boss:GetPos().y >= 200, "P1-NAV-06.4 Boss 卡死拉回挑选 120-400u 净空宽节点而非原地/窄口")
end

-- ============================================================================
-- P1-CADE-03: No 1.5s blind gap, moveDir probe, true MeleeReach swing range
-- ============================================================================
do
	curTime = 300
	local plank2 = { _valid = true, _barricade = true, IsPlayer = function() return false end, GetClass = function() return "prop_physics" end, IsNailed = function() return true end, NearestPoint = function() return Vector(45, 0, 40) end }
	local cb = makeBot(1, Vector(0, 0, 0))
	cb.D3bot_LastDamage = curTime - 0.1 -- Just broke plank #1 0.1s ago!
	cb._ang = Angle(0, 90, 0) -- Looking sideways (+Y), moving +X into plank2

	traceLineFn = function(td)
		if td.endpos.x > 30 and math.abs(td.endpos.y) < 10 then
			return { Hit = true, HitWorld = false, Entity = plank2, HitPos = Vector(45, 0, 40) }
		end
		return { Hit = false, HitWorld = false }
	end
	local locked = D3bot.Basics.ScanBarricadeOnHindrance(cb, cb.D3bot_Mem, true, Vector(1, 0, 0))
	check(locked == true and cb.D3bot_Mem.BarricadeAttackEntity == plank2, "P1-CADE-03.1 打爆前板 0.1s 后无 1.5s 静默空档，且沿 moveDir 扫到侧向路障")
	traceLineFn = function() return { Hit = false, HitWorld = false } end

	-- True MeleeReach swing range: 100u away -> NO air swing; 50u away -> swings!
	local farH = makeHuman(Vector(110, 0, 0), true)
	local closeH = makeHuman(Vector(55, 0, 0), true)
	local mb = makeBot(1, Vector(0, 0, 0))
	mb._vel = Vector(200, 0, 0)
	mb.D3bot_Mem.TgtOrNil = farH
	local _, mActsFar = D3bot.Basics.WalkAttackAuto(mb)
	check(not mActsFar.Attack, "P1-CADE-03.2 距离人类 > MeleeReach 时绝不挥空气")

	mb.D3bot_Mem.TgtOrNil = closeH
	local _, mActsClose = D3bot.Basics.WalkAttackAuto(mb)
	check(mActsClose.Attack == true, "P1-CADE-03.3 进入真实近战距离(NearestPoint <= MeleeReach-4)准确挥拳")
end

-- ============================================================================
-- P1-CADE-04: Door angle/state tracking prevents re-closing opened door
-- ============================================================================
do
	curTime = 400
	local doorState = 0
	local doorYaw = 0
	local door = {
		_valid = true,
		IsPlayer = function() return false end,
		GetClass = function() return "prop_door_rotating" end,
		GetAngles = function() return Angle(0, doorYaw, 0) end,
		GetPos = function() return Vector(40, 0, 40) end,
		WorldSpaceCenter = function() return Vector(40, 0, 40) end,
		GetInternalVariable = function(_, k) if k == "m_eDoorState" then return doorState end end,
	}
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = door, HitPos = Vector(40, 0, 40) } end
	local db = makeBot(1, Vector(0, 0, 0))
	local a1 = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, a1, Vector(1, 0, 0))
	check(a1.Use == true and not a1.Attack, "P1-CADE-04.1 首次碰未钉门按一次 IN_USE 开门")

	-- Door begins swinging open (yaw changed 15 deg, state=1 OPENING): must NOT press IN_USE again!
	curTime = 400.7
	doorYaw = 15
	doorState = 1
	local a2 = {}
	D3bot.Basics.TryInteractDoor(db, db.D3bot_Mem, a2, Vector(1, 0, 0))
	check(a2.Use == false and a2.Attack == false, "P1-CADE-04.2 门已开启/转动 >8° 后绝不再发 IN_USE 把门关上")
	traceLineFn = function() return { Hit = false, HitWorld = false } end
end

-- ============================================================================
-- P1-CLS-05: Flesh Creeper <=28u stop, 768u owner protection, NavMesh backoff, Reload leap
-- ============================================================================
do
	curTime = 500
	local fc = makeBot(5, Vector(0, 0, 0))
	fc.D3bot_Mem.Volatile.FleshcreeperState = 4 -- STATE_BUILDING
	fc.D3bot_Mem.Volatile.BuildPosition = Vector(45, 0, 0) -- 45u > 28u (beyond weapon's 32u trace!)
	local cmd1 = makeCmd()
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, cmd1)
	check(bit.band(cmd1.buttons, IN_ATTACK2) == 0 and cmd1.fwd > 0, "P1-CLS-05.1 爬行者距巢穴 45u 继续走近（不再 56u 停步导致 32u 射线打空）")

	fc._pos = Vector(22, 0, 0) -- 23u <= 28u
	local cmd2 = makeCmd()
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, cmd2)
	check(bit.band(cmd2.buttons, IN_ATTACK2) ~= 0 and cmd2.fwd == 0, "P1-CLS-05.2 爬行者进入 <= 28u 后停步按 Attack2 筑巢")

	-- 768u owner protection check
	local otherOwner = makeBot(5, Vector(500, 0, 0))
	local protectedNest = {
		_valid = true,
		GetPos = function() return Vector(0, 0, 0) end,
		GetNestOwner = function() return otherOwner end,
	}
	check(D3bot.Handlers.Undead_Fleshcreeper.CanDestroyNest(fc, protectedNest, fc.D3bot_Mem.Volatile, curTime) == false, "P1-CLS-05.3 巢穴 Owner 存活且在 768u 内时拒绝进入无意义的拆巢状态")
	otherOwner._pos = Vector(900, 0, 0)
	check(D3bot.Handlers.Undead_Fleshcreeper.CanDestroyNest(fc, protectedNest, fc.D3bot_Mem.Volatile, curTime) == true, "P1-CLS-05.4 巢穴 Owner 超出 768u 后允许拆除废弃巢穴")

	-- STATE_BACKING_OFF follows NavMesh NextNodeOrNil + uses IN_RELOAD leap
	fc._pos = Vector(0, 0, 0)
	fc._vel = Vector(180, 0, 0)
	fc.D3bot_Mem.Volatile.FleshcreeperState = 7 -- STATE_BACKING_OFF
	fc.D3bot_Mem.Volatile.BackoffPos = Vector(-300, 0, 0)
	fc.D3bot_Mem.NextNodeOrNil = { Type = "node", Pos = Vector(0, 150, 0), Params = {} }
	local cmd3 = makeCmd()
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, cmd3)
	check(bit.band(cmd3.buttons, IN_RELOAD) ~= 0 and fc.D3bot_Mem.Angs.y > 5, "P1-CLS-05.5 撤退走 NavMesh 转向 NextNode 并触发 IN_RELOAD 飞跃")

	-- Tracert intent sync for Flesh Creeper FSM states
	fc.D3bot_Mem.Volatile.FleshcreeperState = 4 -- STATE_BUILDING
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, makeCmd())
	check(fc.D3bot_Mem.UtilityIntent == "build_nest" and fc.D3bot_Mem.UtilityScore == 1.0
		and fc.D3bot_Mem.HTNPlan and fc.D3bot_Mem.HTNPlan.step == "building",
		"P1-CLS-05.6 筑巢者 STATE_BUILDING 自动同步 tracert 意图 build_nest")

	fc.D3bot_Mem.Volatile.FleshcreeperState = 3 -- STATE_MOVING_TO_BUILD
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, makeCmd())
	check(fc.D3bot_Mem.UtilityIntent == "move_to_nest",
		"P1-CLS-05.7 筑巢者 STATE_MOVING_TO_BUILD 自动同步 tracert 意图 move_to_nest")

	fc.D3bot_Mem.Volatile.FleshcreeperState = 9 -- STATE_ATTACKING
	D3bot.Handlers.Undead_Fleshcreeper.UpdateBotCmdFunction(fc, makeCmd())
	check(fc.D3bot_Mem.UtilityIntent == "hunt_human" and fc.D3bot_Mem.HTNPlan == nil,
		"P1-CLS-05.8 筑巢者达标转进攻时同步 tracert 意图回 hunt_human")
end

-- ============================================================================
-- P1-CLS-06: Headcrab 450/470 velocity, min pitch, 0.9s windup, burrow-heal
-- ============================================================================
do
	curTime = 600
	local crabWep = {
		_valid = true,
		HitRecovery = 1,
		CanBurrow = function() return true end,
		IsBurrowed = function(self) return self._burrowed == true end,
		IsBurrowing = function() return false end,
		GetNextPrimaryFire = function() return 0 end,
		GetNextSecondaryFire = function() return 0 end,
	}
	local crab = makeBot(3, Vector(0, 0, 0), crabWep)
	crab._hp = 20
	crab._maxHp = 100
	D3bot.WorldCache._Humans = {}
	crab.D3bot_Mem.PosTgtOrNil = Vector(300, 0, 0)

	-- Low HP + safe + CanBurrow -> press Reload to burrow-heal
	local cCmd = makeCmd()
	D3bot.Handlers.Undead_Headcrab.UpdateBotCmdFunction(crab, cCmd)
	check(bit.band(cCmd.buttons, IN_RELOAD) ~= 0, "P1-CLS-06.1 头蟹低血量(<50%)且安全地面可钻地时按 IN_RELOAD 钻地回血")

	-- Burrowed & healed to >=85% -> press Reload to emerge
	curTime = 610
	crabWep._burrowed = true
	crab._hp = 90
	local cCmd2 = makeCmd()
	D3bot.Handlers.Undead_Headcrab.UpdateBotCmdFunction(crab, cCmd2)
	check(bit.band(cCmd2.buttons, IN_RELOAD) ~= 0, "P1-CLS-06.2 头蟹钻地回血至 >=85% 后自动按 IN_RELOAD 破土出击")

	-- Poison Headcrab 470 velocity + min pitch >= asin(0.45) filtering
	local poisonWep = { _valid = true, PounceWindUp = 0.9, SpitWindUp = 0.8, GetNextPrimaryFire = function() return 0 end, GetNextSecondaryFire = function() return 0 end }
	local pCrab = makeBot(4, Vector(0, 0, 0), poisonWep)
	local trajs = pCrab:D3bot_CanPounceToPos(Vector(220, 0, 0))
	local allSteepEnough = trajs ~= nil and #trajs > 0
	if trajs then
		for i = 1, #trajs do
			if trajs[i].pitch < math.asin(0.45) - 0.03 then
				allSteepEnough = false
			end
		end
	end
	check(allSteepEnough, "P1-CLS-06.3 毒头蟹 D3bot_CanPounceToPos 采用 470 初速并过滤低于 asin(0.45) 的平射轨迹")
end

-- ============================================================================
-- P1-CLS-07: Dynamic climb, PounceAuto <8 deg gate, mid-life class transform refresh
-- ============================================================================
do
	curTime = 700
	-- 1) Dynamic wall climb without static Climbing="Needed"
	local climbWep = {
		_valid = true,
		GetClimbSurface = function() return { Hit = true, HitNormal = Vector(-1, 0, 0) } end,
		GetClimbing = function() return false end,
		GetNextPrimaryFire = function() return 0 end,
		GetNextSecondaryFire = function() return 0 end,
	}
	local agile = makeBot(8, Vector(0, 0, 0), climbWep)
	agile._onGround = false
	agile._vel = Vector(240, 0, 0) -- >= 200 u/s: must brake so Agile climb <40000 sqr succeeds
	agile.D3bot_Mem.TgtOrNil = makeHuman(Vector(100, 0, 140), true) -- +140u above (>72u)
	local _, clActs, clFwd = D3bot.Basics.Walk(agile, Vector(100, 0, 140), nil)
	check(clActs.Attack2 == true and clFwd == 0, "P1-CLS-07.1 无静态标注时高差 >72u 触发动态攀爬，且 Agile 超速时自动限速抓墙")

	-- 2) PounceAuto waits for < 8 deg alignment instead of blindly firing sideways after 0.2s
	local fastWep = { _valid = true, PounceVelocity = 700, PounceStartDelay = 0.5, GetNextPrimaryFire = function() return 0 end, GetNextSecondaryFire = function() return 0 end }
	local fast = makeBot(7, Vector(0, 0, 0), fastWep)
	fast._ang = Angle(0, 180, 0) -- Facing opposite direction!
	fast.D3bot_Mem.Angs = Angle(0, 180, 0)
	fast.D3bot_Mem.PosTgtOrNil = Vector(350, 0, 140)
	local okP1, pActs1 = D3bot.Basics.PounceAuto(fast, false)
	curTime = 700.25 -- Past old 0.2s blind timeout, but yaw still far from 0 deg!
	local okP2, pActs2 = D3bot.Basics.PounceAuto(fast, false)
	check(okP1 and okP2 and not pActs2.Attack2, "P1-CLS-07.2 PounceAuto 角度未收敛至 <8° 时不盲目在 0.2s 侧身起飞")

	-- 3) Mid-life class transform Zombie (72u) -> Zombie Torso (28u) refreshes hull & forces repath
	local morphBot = makeBot(1, Vector(0, 0, 0))
	D3bot.GetPlayerHandler(morphBot)
	check(morphBot.D3bot_Mem.Height == 72, "P1-CLS-07.3 变形前普通僵尸 Height = 72")
	morphBot._classIdx = 2 -- Mid-life split into Zombie Torso!
	D3bot.GetPlayerHandler(morphBot)
	check(morphBot.D3bot_Mem.Height == 28 and morphBot.D3bot_Mem.ForceRecomputePath == true, "P1-CLS-07.4 中途变形为 Zombie Torso 自动刷新 Height=28 并触发重算路径")
end

-- ============================================================================
-- P1-DEC-02: Zero-delay target validity check, 0.25s hysteresis scan, lifted A* cap
-- ============================================================================
do
	curTime = 800
	local h1 = makeHuman(Vector(120, 0, 0), true)
	local h2 = makeHuman(Vector(200, 0, 0), true)
	D3bot.WorldCache._Humans = { h1, h2 }

	local db = makeBot(1, Vector(0, 0, 0))
	db:D3bot_SetTgtOrNil(h1, false, nil)
	db.D3bot_Mem.nextCheckTarget = curTime + 50 -- Even if old timer far in future
	h1._alive = false -- h1 just died this tick!
	D3bot.WorldCache._Humans = { h2 }
	D3bot.Handlers.Undead_Fallback.ThinkFunction(db)
	check(db.D3bot_Mem.TgtOrNil == h2, "P1-DEC-02.1 目标死亡当帧零延迟切换新目标，不鞭尸 1 秒")

	-- Behind-wall 250u target breaks tunnel fixation when open closer human appears
	curTime = 801
	local hWall = makeHuman(Vector(180, 0, 0), true)
	local hOpen = makeHuman(Vector(0, 220, 0), true)
	D3bot.WorldCache._Humans = { hWall, hOpen }
	db:D3bot_SetTgtOrNil(hWall, false, nil)
	db.D3bot_Mem.CanSeeTargetCache = { ValidUntil = curTime + 5, Result = false }
	db.D3bot_Mem.CanWalkDirectlyCache = { ValidUntil = curTime + 5, Result = false, Target = hWall }
	traceHullFn = function(td)
		if td.endpos.x > 100 then return { Hit = true, HitWorld = true } end -- Wall blocking hWall
		return { Hit = false, HitWorld = false }
	end
	db.D3bot_Mem.nextUpdateSurroundingPlayers = 0
	D3bot.Handlers.Undead_Fallback.ThinkFunction(db)
	check(db.D3bot_Mem.TgtOrNil == hOpen, "P1-DEC-02.2 原目标被墙阻挡时，0.25s 滞回扫描立刻打破 250u 固执锁定转火开放人类")
	check(db.D3bot_Mem.nextUpdateSurroundingPlayers <= curTime + 0.3, "P1-DEC-02.3 扫描冷却由 4.5s 降至 0.25s")
	traceHullFn = function() return { Hit = false, HitWorld = false } end

	-- A* budget lifted above old 3/tick cap
	tickCounter = 999
	local meshBudget = D3bot.NewNavMesh()
	local bN1 = meshBudget:NewNode(); setNodePos(bN1, 0, 0, 0)
	local bN2 = meshBudget:NewNode(); setNodePos(bN2, 100, 0, 0)
	meshBudget:ForceGetLink(bN1, bN2)
	D3bot.GetLiveMapNavMesh = function() return meshBudget end
	local deferredCount = 0
	for i = 1, 12 do
		local tb = makeBot(1, Vector(0, 0, 0))
		tb:D3bot_SetNodeTgtOrNil(bN2)
		if tb:D3bot_UpdatePath(nil, nil, true) == "deferred" then
			deferredCount = deferredCount + 1
		end
	end
	check(deferredCount == 0, "P1-DEC-02.4 单 tick 12 次 A* 寻路不再被旧 3/tick 预算卡死")
end

-- ============================================================================
-- P1-DEC-03: Deterministic aim lead, no blind Attack/Use on crowding, jump-arc air-duck
-- ============================================================================
do
	curTime = 900
	local movingH = makeHuman(Vector(250, 0, 0), true)
	movingH._vel = Vector(0, 220, 0)
	local ab1 = makeBot(1, Vector(0, 0, 0))
	local ab2 = makeBot(1, Vector(0, 0, 0))
	ab1.D3bot_Mem.TgtOrNil = movingH
	ab2.D3bot_Mem.TgtOrNil = movingH
	local _, _, _, _, _, ang1 = D3bot.Basics.WalkAttackAuto(ab1)
	local _, _, _, _, _, ang2 = D3bot.Basics.WalkAttackAuto(ab2)
	check(math.abs(ang1.y - ang2.y) < 1e-6, "P1-DEC-03.1 目标移动预判改为确定性平滑提前量，零 66Hz 随机甩头抽搐")

	-- Crowding hindrance without target in reach or locked barricade -> NO blind Attack / Use
	local crowdBot = makeBot(1, Vector(0, 0, 0))
	crowdBot._vel = Vector(0, 0, 0) -- facesHindrance = true
	crowdBot.D3bot_Mem.PosTgtOrNil = Vector(300, 0, 0)
	local _, cActs = D3bot.Basics.WalkAttackAuto(crowdBot)
	check(not cActs.Attack and not cActs.Use, "P1-DEC-03.2 出生点拥挤/上坡受阻且无门无防线时不再盲目挥空气与狂按 IN_USE")

	-- Stepping down stairs (airborne without recent jump) -> NO crouch spam
	local stairBot = makeBot(1, Vector(0, 0, 50))
	stairBot._onGround = false
	stairBot._vel = Vector(180, 0, -50)
	stairBot.D3bot_Mem.LastJumpAt = nil
	local _, sActs = D3bot.Basics.Walk(stairBot, Vector(200, 0, 0), nil)
	check(not sActs.Duck, "P1-DEC-03.3 下楼梯失地（非主动起跳）不再鬼畜闪蹲")
end

-- ============================================================================
-- P1-DEC-04: Ambush combat guard, NavMesh routing, instant cancel on damage
-- ============================================================================
do
	curTime = 1000
	local ambushCleared = false
	local ambushSpot = Vector(500, 500, 0)
	D3bot.Director = {
		ShouldStartAmbush = function() return true end,
		RequestAmbushSpot = function() end,
		GetAmbushSpot = function() return ambushSpot end,
		ClearAmbush = function() ambushCleared = true end,
	}

	-- 1) Active combat (<350u human) blocks entering ambush
	local combatH = makeHuman(Vector(200, 0, 0), true)
	D3bot.WorldCache._Humans = { combatH }
	local amBot = makeBot(1, Vector(0, 0, 0))
	D3bot.Handlers.Undead_Fallback.ThinkFunction(amBot)
	check(amBot.D3bot_Mem.Volatile.BehaviorState ~= "ambush", "P1-DEC-04.1 战斗中(200u < 350u 有人类)禁止进入伏击状态")

	-- 2) Safe distance -> enters ambush and routes via NavMesh (PosTgtOrNil = ambushSpot)
	curTime = 1002
	local distantH = makeHuman(Vector(1200, 0, 0), true)
	D3bot.WorldCache._Humans = { distantH }
	D3bot.Handlers.Undead_Fallback.ThinkFunction(amBot)
	curTime = 1002.2
	D3bot.Handlers.Undead_Fallback.ThinkFunction(amBot)
	check(amBot.D3bot_Mem.Volatile.BehaviorState == "ambush" and amBot.D3bot_Mem.PosTgtOrNil == ambushSpot, "P1-DEC-04.2 脱离战斗后进入伏击并通过 PosTgtOrNil 走 NavMesh 寻路")

	-- 3) Taking damage instantly cancels ambush and switches to attacker
	curTime = 1002.3
	D3bot.Handlers.Undead_Fallback.OnTakeDamageFunction(amBot, { GetAttacker = function() return distantH end })
	check(amBot.D3bot_Mem.Volatile.BehaviorState == "normal" and ambushCleared and amBot.D3bot_Mem.TgtOrNil == distantH, "P1-DEC-04.3 伏击期间受伤当帧立即取消伏击并转火攻击者")
end

print(string.format("\n26_debot_zombie_p1: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
