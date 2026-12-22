-- ============================================================================
-- 32_debot_p1_architecture.lua — DEbot Phase 1 现代 AI 架构纯逻辑回归测试
-- 覆盖：
--   1. P1-3DVOL: 3D 空间哈希分楼层选点、Sunrust 式 Volume (BlockAll/NoJump/PreferCrouch)
--      生效及序列化/反序列化/Clone 完整保留
--   2. P1-INF: 模块化 Influence Maps（FireThreat 1-hop 扩散、GetFlankCost、衰减、受击写入）
--   3. P1-UTIL: Utility AI (IAUS 补偿乘积、75 职业自动画像、Inertia 防抖、硬否决瞬断伏击、
--      高火力/拥堵触发 flank_route + HTN 状态推进)
--   4. P1-STEER: 8 槽位 Context Steering（屏蔽实心墙平滑绕行、不避让可开门/路障、
--      队友拥堵分流、空旷零偏移快路径）
--
-- 运行：luajit tools/gmod-test/pure/32_debot_p1_architecture.lua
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

local traceLineFn = function() return { Hit = false, HitWorld = false, StartSolid = false, Fraction = 1.0 } end
local traceHullFn = function() return { Hit = false, HitWorld = false, StartSolid = false, Fraction = 1.0 } end
util = {
	TraceLine = function(td) return traceLineFn(td) end,
	TraceHull = function(td) return traceHullFn(td) end,
}

GAMEMODE = {
	Wave = 3,
	WaveActive = true,
	WaveEnd = 105.0,
	GetWave = function(self) return self.Wave end,
	GetWaveActive = function(self) return self.WaveActive end,
	GetWaveEnd = function(self) return self.WaveEnd end,
	ZombieClasses = {
		[1] = { Index = 1, Name = "Zombie", Speed = 175, Health = 220, Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
		[2] = { Index = 2, Name = "Fast Zombie", SWEP = "weapon_zs_fastzombie", Speed = 250, Health = 160, Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
		[3] = { Index = 3, Name = "Bloated Zombie", SWEP = "weapon_zs_bloatedzombie", Speed = 140, Health = 650, Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
		[4] = { Index = 4, Name = "Titan", SWEP = "weapon_zs_titan", Boss = true, Speed = 170, Health = 6000, Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) }, JumpPower = 200 },
	},
}

D3bot = {
	UsingSourceNav = false,
	UseUtilityBrain = true,
	UseContextSteering = true,
	BotAngLerpFactor = 0.25,
	BotAttackAngLerpFactor = 0.25,
	BotAimPosVelocityOffshoot = 0,
	LinkBlacklistTTL = 25,
	ObjectiveSplitPct = 25,
	Handlers = {},
	LinkMetadata = {},
	NodeMetadata = {},
	IsNavMeshNodeBlocked = function() return false end,
	CalculateJumpHeight = function(jp, g) return (jp * jp) / (2 * math.abs(g)) end,
	WorldCache = {
		_Players = {},
		_Humans = {},
		_Barricades = {},
		_Sigils = {},
		_Deployables = {},
		GetPlayers = function() return D3bot.WorldCache._Players end,
		GetHumans = function() return D3bot.WorldCache._Humans end,
		GetSigils = function() return D3bot.WorldCache._Sigils end,
		GetDeployables = function() return D3bot.WorldCache._Deployables end,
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
dofile(D3DIR .. "/sv_zs_bot_handler/node_metadata.lua")
dofile(D3DIR .. "/sv_context_steering.lua")
dofile(D3DIR .. "/sv_utility_brain.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_fallback.lua")
D3bot.ClassTraits.Refresh()

local function makeBot(clsIdx, pos, id)
	local cls = GAMEMODE.ZombieClasses[clsIdx or 1]
	local b = setmetatable({
		_valid = true,
		_clsIdx = clsIdx or 1,
		_id = id or 1,
		_pos = pos or Vector(0, 0, 0),
		_vel = Vector(0, 0, 0),
		_ang = Angle(0, 0, 0),
		_wep = { _valid = true, MeleeReach = 60 },
		_hp = cls and cls.Health or 200,
		_maxHp = cls and cls.Health or 200,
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
	function b:GetMaxSpeed() return cls and cls.Speed or 200 end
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
	function b:EntIndex() return self._id end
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

-- ============================================================================
-- 1. P1-3DVOL: 3D 空间哈希 + Sunrust 式 Volumes
-- ============================================================================
do
	local mesh = D3bot.NewNavMesh()
	local f1 = mesh:NewNode(); f1:SetParam("X", 0); f1:SetParam("Y", 0); f1:SetParam("Z", 0)
	local f2 = mesh:NewNode(); f2:SetParam("X", 0); f2:SetParam("Y", 0); f2:SetParam("Z", 160)
	local f3 = mesh:NewNode(); f3:SetParam("X", 0); f3:SetParam("Y", 0); f3:SetParam("Z", 320)
	local blockNode = mesh:NewNode()
	blockNode:SetParam("X", 50); blockNode:SetParam("Y", 0); blockNode:SetParam("Z", 0)
	blockNode:SetParam("AreaXMin", 20); blockNode:SetParam("AreaXMax", 80)
	blockNode:SetParam("AreaYMin", -30); blockNode:SetParam("AreaYMax", 30)
	blockNode:SetParam("Volume", "BlockAll")

	local noJumpNode = mesh:NewNode()
	noJumpNode:SetParam("X", 200); noJumpNode:SetParam("Y", 0); noJumpNode:SetParam("Z", 0)
	noJumpNode:SetParam("AreaXMin", 160); noJumpNode:SetParam("AreaXMax", 240)
	noJumpNode:SetParam("AreaYMin", -40); noJumpNode:SetParam("AreaYMax", 40)
	noJumpNode:SetParam("Volume", "NoJump")

	local crouchNode = mesh:NewNode()
	crouchNode:SetParam("X", 350); crouchNode:SetParam("Y", 0); crouchNode:SetParam("Z", 0)
	crouchNode:SetParam("AreaXMin", 310); crouchNode:SetParam("AreaXMax", 390)
	crouchNode:SetParam("AreaYMin", -40); crouchNode:SetParam("AreaYMax", 40)
	crouchNode:SetParam("Volume", "PreferCrouch")

	mesh:ForceGetLink(f1, blockNode)
	D3bot.GetLiveMapNavMesh = function() return mesh end

	check(mesh:GetNearestNodeOrNil(Vector(5, 0, 155)) == f2, "P1-3DVOL.1 3D 空间哈希精准命中 2F 节点而非 1F/3F")
	check(mesh:GetNearestNodeOrNil(Vector(50, 0, 0)) == f1, "P1-3DVOL.2 BlockAll Volume 节点被 GetNearestNodeOrNil 自动排除")
	check(D3bot.NavGraph.IsNodeBlocked(blockNode, 1) == true, "P1-3DVOL.3 NavGraph.IsNodeBlocked 拦截 BlockAll Volume")

	D3bot.FlowField.RebuildNow({ blockNode }, {})
	check(D3bot.FlowField.GetDistToHuman(f1) == math.huge, "P1-3DVOL.4 FlowField 拒绝穿越 BlockAll Volume")

	-- Serialization + Clone preserves VolumeNodes
	local ser = mesh:SerializeSorted()
	local loaded = D3bot.DeserializeNavMesh(ser)
	local cloned = loaded:Clone()
	local vf = cloned:GetVolumeFlagsAt(Vector(200, 0, 10))
	check(vf ~= nil and vf.NoJump == true, "P1-3DVOL.5 Volume 参数经 Serialize -> Deserialize -> Clone 完整保留并可查询")

	-- basics.lua respects NoJump & PreferCrouch Volumes
	local vb = makeBot(1, Vector(200, 0, 0))
	vb._vel = Vector(0, 0, 0) -- facesHindrance
	traceLineFn = function(td)
		if td.start.z <= 25 then return { Hit = true, HitWorld = true, HitPos = Vector(220, 0, 18) } end
		return { Hit = false, HitWorld = false }
	end
	local _, njActs = D3bot.Basics.Walk(vb, Vector(260, 0, 24), nil)
	check(not njActs.Jump, "P1-3DVOL.6 NoJump Volume 内彻底抑制自动翻越误跳（解决 1u 装饰笔刷误跳）")
	traceLineFn = function() return { Hit = false, HitWorld = false, Fraction = 1.0 } end

	local cb = makeBot(1, Vector(350, 0, 0))
	local _, crActs = D3bot.Basics.Walk(cb, Vector(420, 0, 0), nil)
	check(crActs.Duck == true, "P1-3DVOL.7 PreferCrouch Volume 内自动触发平滑蹲伏")
end

-- ============================================================================
-- 2. P1-INF: 模块化 Influence Maps
-- ============================================================================
do
	local imesh = D3bot.NewNavMesh()
	local nCenter = imesh:NewNode(); nCenter:SetParam("X", 0); nCenter:SetParam("Y", 0); nCenter:SetParam("Z", 0)
	local nAdj = imesh:NewNode(); nAdj:SetParam("X", 120); nAdj:SetParam("Y", 0); nAdj:SetParam("Z", 0)
	local link = imesh:ForceGetLink(nCenter, nAdj)
	D3bot.GetLiveMapNavMesh = function() return imesh end

	D3bot.Influence.RecordFireThreat(Vector(0, 0, 0), 0.6)
	local sCenter = D3bot.Influence.SampleNode(nCenter)
	local sAdj = D3bot.Influence.SampleNode(nAdj)
	check(math.abs(sCenter.fireThreat - 0.6) < 1e-4 and math.abs(sAdj.fireThreat - 0.3) < 1e-4, "P1-INF.1 RecordFireThreat 记录局部火力威胁并 1-hop 0.5x 扩散至邻点")

	D3bot.LinkMetadata_ZombieDeath(link, 300)
	local flankCost = D3bot.Influence.GetFlankCost(nCenter, nAdj, link)
	check(math.abs(flankCost - (300 + 0.3 * 420)) < 1e-3, "P1-INF.2 GetFlankCost 正确叠加死亡代价与邻点火力威胁")

	D3bot.DecayMetadataOnce()
	local sDecayed = D3bot.Influence.SampleNode(nCenter)
	check(sDecayed.fireThreat < 0.6 and sDecayed.fireThreat > 0.45, "P1-INF.3 DecayMetadataOnce 正确衰减 FireThreat")

	-- OnTakeDamageFunction records fire threat from living human attacker
	local dmgHuman = makeHuman(Vector(200, 0, 0))
	local dmgBot = makeBot(1, Vector(0, 0, 0))
	local beforeThreat = D3bot.Influence.SampleNode(nCenter).fireThreat
	D3bot.Handlers.Undead_Fallback.OnTakeDamageFunction(dmgBot, {
		GetAttacker = function() return dmgHuman end,
		GetDamage = function() return 60 end,
	})
	check(D3bot.Influence.SampleNode(nCenter).fireThreat > beforeThreat, "P1-INF.4 僵尸受到人类枪火伤害时自动写入 Influence Map FireThreat")
end

-- ============================================================================
-- 3. P1-UTIL: Utility AI (IAUS) + 轻量 HTN
-- ============================================================================
do
	local UB = D3bot.UtilityBrain
	local C = UB.Curves
	check(C.CompensatedProduct({ 0.8, 0.0, 0.9 }, 3) == 0, "P1-UTIL.1 IAUS 任一考量因子为 0 时立即硬否决")
	local rawProd = 0.7 * 0.7 * 0.7
	local compProd = C.CompensatedProduct({ 0.7, 0.7, 0.7 }, 3)
	check(compProd > rawProd and compProd <= 1, "P1-UTIL.2 IAUS 补偿乘积防止多因子连乘过度衰减")

	-- Auto-derived profiles across archetypes
	local pFast = UB.GetProfile(makeBot(2))
	local pBloat = UB.GetProfile(makeBot(3))
	local pBoss = UB.GetProfile(makeBot(4))
	check(pFast.role == "flanker" and pBloat.role == "breacher" and pBoss.role == "boss" and pBoss.ambushBias == 0, "P1-UTIL.3 基于 ClassTraits 自动归类 flanker/breacher/boss 画像，零硬编码分支")

	-- Flanker picks flank_route under high fire threat & zombie congestion
	local flankCtx = {
		nearestHumanDist = 650,
		hpFrac = 0.85,
		hasBarricades = true,
		activeBarricadeLock = false,
		hasObjectives = false,
		fireThreat = 0.85,
		undeadDensity = 0.80,
		deathHeat = 0.60,
		barricadePressure = 0.4,
		waveActive = true,
		waveCountdownReady = false,
	}
	local intent1 = UB.EvaluateIntents(flankCtx, pFast, nil, 0)
	check(intent1 == "flank_route", "P1-UTIL.4 高火力+高拥堵走廊下 flanker 自动选择 flank_route 侧翼包抄")

	-- Hard veto breaks Inertia immediately when taking damage during ambush_choke
	local hurtAmbushCtx = {
		nearestHumanDist = 700,
		hpFrac = 0.8,
		hasBarricades = true,
		waveActive = true,
		waveCountdownReady = true,
		recentlyHurt = true,
	}
	local intentHurt = UB.EvaluateIntents(hurtAmbushCtx, pFast, "ambush_choke", 0.5)
	check(intentHurt ~= "ambush_choke", "P1-UTIL.5 伏击中受伤触发硬否决，立即打破 Inertia 切回进攻")

	-- Runtime EvaluateThink drives HTN ambush_strike: acquire_spot -> move_to_spot -> hold_watch
	curTime = 500.0
	local ambushSpot = Vector(400, 400, 0)
	local oldDir = D3bot.Director
	D3bot.Director = {
		ShouldStartAmbush = function() return true end,
		RequestAmbushSpot = function() end,
		GetAmbushSpot = function() return ambushSpot end,
		ClearAmbush = function() end,
	}
	D3bot.WorldCache._Barricades = { { _valid = true, _barricade = true } }
	D3bot.WorldCache._Humans = { makeHuman(Vector(1200, 0, 0)) }
	local htnBot = makeBot(2, Vector(0, 0, 0))
	D3bot.Handlers.Undead_Fallback.ThinkFunction(htnBot)
	check(htnBot.D3bot_Mem.UtilityIntent == "ambush_choke" and htnBot.D3bot_Mem.HTNPlan ~= nil and htnBot.D3bot_Mem.HTNPlan.step == "move_to_spot",
		"P1-UTIL.6 EvaluateThink 驱动 HTN ambush_strike 并自动从 acquire_spot 推进到 move_to_spot")

	htnBot._pos = Vector(410, 405, 10) -- Arrived in 3D
	curTime = 500.3
	D3bot.Handlers.Undead_Fallback.ThinkFunction(htnBot)
	check(htnBot.D3bot_Mem.HTNPlan and htnBot.D3bot_Mem.HTNPlan.step == "hold_watch", "P1-UTIL.7 3D 到达伏击点后 HTN 自动推进到 hold_watch")
	D3bot.Director = oldDir
end

-- ============================================================================
-- 4. P1-STEER: 8 槽位 Context Steering
-- ============================================================================
do
	local CS = D3bot.ContextSteering

	-- Pure map resolution: +X blocked (danger=1.0), +Y open -> deflects toward +Y
	local interest = { 1.0, 0.7, 0.3, 0, 0, 0, 0.3, 0.7 }
	local danger = { 1.0, 0.9, 0.0, 0, 0, 0, 0.1, 0.0 }
	local dx, dy = CS.ResolveMaps(interest, danger)
	check(dx > 0.3 and dy < -0.3, "P1-STEER.1 ResolveMaps 屏蔽受阻槽位并沿开放对角槽位平滑偏转")

	-- Open space fast path (no hits, no teammates) -> active == false
	curTime = 600.0
	D3bot.WorldCache._Players = {}
	traceLineFn = function() return { Hit = false, HitWorld = false, Fraction = 1.0 } end
	local openBot = makeBot(1, Vector(0, 0, 0), 10)
	local actOpen = CS.ComputeSteer(openBot, openBot.D3bot_Mem, 1, 0, false, 0)
	check(actOpen == false, "P1-STEER.2 空旷路径零危险走快路径（active=false），保持精确原航向")

	-- Solid wall straight ahead (+X) & +X+Y -> steers cleanly toward -Y side
	curTime = 601.0
	traceLineFn = function(td)
		local dirX = td.endpos.x - td.start.x
		local dirY = td.endpos.y - td.start.y
		if dirX > 20 and dirY >= -5 then
			return { Hit = true, HitWorld = true, Fraction = 0.2 }
		end
		return { Hit = false, HitWorld = false, Fraction = 1.0 }
	end
	local wallBot = makeBot(1, Vector(0, 0, 0), 11)
	local actWall, wx, wy = CS.ComputeSteer(wallBot, wallBot.D3bot_Mem, 1, 0, true, 0)
	check(actWall == true and wy < -0.3, "P1-STEER.3 前方遇到实心墙/柱子时平滑向开放侧偏转绕行")

	-- Breakable barricade straight ahead -> MUST NOT steer away (active == false)
	curTime = 602.0
	local cadeEnt = { _valid = true, _barricade = true, IsPlayer = function() return false end, GetClass = function() return "prop_physics" end, IsNailed = function() return true end }
	traceLineFn = function() return { Hit = true, HitWorld = false, Entity = cadeEnt, Fraction = 0.2 } end
	local cadeBot = makeBot(1, Vector(0, 0, 0), 12)
	local actCade = CS.ComputeSteer(cadeBot, cadeBot.D3bot_Mem, 1, 0, true, 0)
	check(actCade == false, "P1-STEER.4 前方为可破坏路障/门时绝不规避绕开")

	-- Teammate crowding right ahead (20u in +X) -> separates smoothly sideways
	curTime = 603.0
	traceLineFn = function() return { Hit = false, HitWorld = false, Fraction = 1.0 } end
	local crowdA = makeBot(1, Vector(0, 0, 0), 13)
	local crowdB = makeBot(1, Vector(20, 4, 0), 14)
	D3bot.WorldCache._Players = { crowdA, crowdB }
	local actCrowd, cx, cy = CS.ComputeSteer(crowdA, crowdA.D3bot_Mem, 1, 0, true, 0)
	check(actCrowd == true and math.abs(cy) > 0.2, "P1-STEER.5 队友在前方 20u 堵路时触发群体分离，消除门洞排队")
end

print(string.format("\n32_debot_p1_architecture: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
