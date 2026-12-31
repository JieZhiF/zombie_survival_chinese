-- ============================================================================
-- 25_debot_zombie_p0.lua — DEbot 僵尸阵营 10 项 P0 修复纯逻辑回归测试
-- 覆盖：
--   P0-NAV-01: 矮墙/窗台地面直通校验（眼高可见但脚/腰受阻时不弃 NavMesh）
--   P0-NAV-02: SourceNav 薄墙选点/推进拦截 + D3botNav >320u 与 >12 密集跨墙候选恢复
--   P0-NAV-03: 大体型 Boss 绕过共享 FlowField + A* MaxWidth 校验
--   P0-CADE-01: D3bot_FindBarricadeEntity 禁用 ignoreworld，禁止隔实心墙锁防线
--   P0-CADE-02: WorldCache 识别 prop_aegisboard + 未上钉堵路物理物兜底识别
--   P0-CLS-01: Undead_Wisp 3D 飞行控制（升空按 Jump 不死按 Duck，仅真实半径内自爆）
--   P0-CLS-02: Chem Burster / Death / humantraitor / Giga Child 四大反噬彻底修复
--   P0-CLS-03: ActionsToButtons 映射 IN_SPEED
--   P0-CLS-04: 全职业 ClassTraits 精确归类（Charger / Poison / PukePus / 噩梦屠夫 / Grave Digger 等）
--   P0-DEC-01: 禁止僵尸攻击 ZSDowned 倒地无敌人类布娃娃
--
-- 运行：luajit tools/gmod-test/pure/25_debot_zombie_p0.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot"

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		print("FAIL  " .. msg)
		failures = failures + 1
	end
end

-- ---------------------------------------------------------------------------
-- 最小 GLua 桩
-- ---------------------------------------------------------------------------
SERVER = true
CLIENT = false
TEAM_HUMAN = 3
TEAM_SURVIVOR = 3
TEAM_UNDEAD = 4
OBS_MODE_NONE = 0
FL_NOTARGET = 65536
MOVETYPE_WALK = 2
MOVETYPE_LADDER = 9
MASK_SOLID = 33570827
MASK_PLAYERSOLID = 33636363
MASK_SOLID_BRUSHONLY = 16395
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

local NOW = 200.0
function CurTime() return NOW end
function SysTime() return NOW end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function isfunction(x) return type(x) == "function" end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Round(v) return math.floor(v + 0.5) end
function math.Rand(a, b) return a + (b - a) * 0.5 end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
function ColorAlpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
function MsgC() end
function AddCSLuaFile() end
function PrintMessage() end
function LerpVector(f, a, b)
	return Vector(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f)
end
function LerpAngle(t, a, b)
	local p = (a.p or a.pitch or 0) + ((b.p or b.pitch or 0) - (a.p or a.pitch or 0)) * t
	local y = (a.y or a.yaw or 0) + ((b.y or b.yaw or 0) - (a.y or a.yaw or 0)) * t
	return Angle(p, y, 0)
end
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
function VecMT:Unpack() return self.x, self.y, self.z end
function VecMT:Distance(o) local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z return math.sqrt(dx * dx + dy * dy + dz * dz) end
function VecMT:DistToSqr(o) local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z return dx * dx + dy * dy + dz * dz end
function VecMT:Length() return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
function VecMT:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VecMT:Length2D() return math.sqrt(self.x * self.x + self.y * self.y) end
function VecMT:Length2DSqr() return self.x * self.x + self.y * self.y end
function VecMT:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
function VecMT:GetNormalized() local l = self:Length() if l > 0 then return Vector(self.x / l, self.y / l, self.z / l) end return Vector(0, 0, 0) end
function VecMT:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function VecMT:Mul(s) self.x, self.y, self.z = self.x * s, self.y * s, self.z * s end
function VecMT:Angle()
	local yaw = math.deg(math.atan2(self.y, self.x))
	local horiz = math.sqrt(self.x * self.x + self.y * self.y)
	local pitch = -math.deg(math.atan2(self.z, horiz))
	return Angle(pitch, yaw, 0)
end
function VecMT.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VecMT.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function VecMT.__mul(a, b)
	if type(a) == "number" then return Vector(b.x * a, b.y * a, b.z * a) end
	return Vector(a.x * b, a.y * b, a.z * b)
end
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT) end

local AngMT = {}
AngMT.__index = AngMT
function AngMT:Forward()
	local pr, yr = math.rad(self.p or 0), math.rad(self.y or 0)
	local cp = math.cos(pr)
	return Vector(cp * math.cos(yr), cp * math.sin(yr), -math.sin(pr))
end
function AngMT:Right()
	local yr = math.rad((self.y or 0) - 90)
	return Vector(math.cos(yr), math.sin(yr), 0)
end
function Angle(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, AngMT) end
angle_zero = Angle(0, 0, 0)

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name) if name == "Player" then return PlayerMeta end return nil end

local traceLineFn = function() return { Hit = false, Fraction = 1.0 } end
local traceHullFn = function() return { Hit = false, Fraction = 1.0 } end
util = {
	TraceLine = function(td) return traceLineFn(td) end,
	TraceHull = function(td) return traceHullFn(td) end,
}

hook = { Add = function() end, Remove = function() end }
timer = { Create = function() end, Remove = function() end, Simple = function(_, fn) fn() end }
concommand = { Add = function() end, Run = function() end }
player = { GetAll = function() return {} end, GetBots = function() return {} end }
team = { GetPlayers = function() return {} end }
ents = { FindByClass = function() return {} end }
weapons = { GetStored = function() return nil end }

GAMEMODE = {
	GetWave = function() return 6 end,
	GetWaveActive = function() return true end,
	ZombieClasses = {
		[1] = { Index = 1, Name = "Wil O' Wisp", SWEP = "weapon_zs_special_wow", Boss = true, Speed = 240, Health = 2000, Hull = { Vector(-6,-6,0), Vector(6,6,12) } },
		[2] = { Index = 2, Name = "Cool Wisp", SWEP = "weapon_zs_coolwisp", Boss = true, Speed = 240, Health = 1800, Hull = { Vector(-6,-6,0), Vector(6,6,12) } },
		[3] = { Index = 3, Name = "Chem Burster", SWEP = "weapon_zs_burster", Speed = 225, Health = 350 },
		[4] = { Index = 4, Name = "Death", SWEP = "weapon_zs_deathscythe", Boss = true, Speed = 175, Health = 5000 },
		[5] = { Index = 5, Name = "humantraitor", SWEP = "weapon_zs_boss_longsword", Speed = 265, Health = 1400 },
		[6] = { Index = 6, Name = "Giga Gore Child", SWEP = "weapon_zs_gigagorechild", Speed = 230, Health = 5000, ModelScale = 1.3 },
		[7] = { Index = 7, Name = "Charger", SWEP = "weapon_zs_lacerator_charging", Speed = 220, Health = 700 },
		[8] = { Index = 8, Name = "Poison Zombie", SWEP = "weapon_zs_poisonzombie", Speed = 150, Health = 880 },
		[9] = { Index = 9, Name = "Wild Poison Zombie", SWEP = "weapon_zs_wildpoisonzombie", Speed = 150, Health = 920 },
		[10] = { Index = 10, Name = "Vile Bloated Zombie", SWEP = "weapon_zs_vilebloatedzombie", Speed = 135, Health = 700 },
		[11] = { Index = 11, Name = "Frigid Revenant", SWEP = "weapon_zs_frigidrevenant", Speed = 180, Health = 600 },
		[12] = { Index = 12, Name = "Puke Pus", SWEP = "weapon_zs_pukepus", Boss = true, Speed = 135, Health = 6600 },
		[13] = { Index = 13, Name = "噩梦屠夫", SWEP = "weapon_zs_butt_a", Speed = 265, Health = 6800 },
		[14] = { Index = 14, Name = "The Grave Digger", SWEP = "weapon_zs_graveshovelz", Boss = true, Speed = 200, Health = 9000 },
		[15] = { Index = 15, Name = "Poison Headcrab", SWEP = "weapon_zs_poisonheadcrab", Speed = 145, Health = 170 },
		[16] = { Index = 16, Name = "The Tickle Monster", SWEP = "weapon_zs_ticklemonster", Boss = true, Speed = 155, Health = 6000, Hull = { Vector(-16,-16,0), Vector(16,16,86) }, HullDuck = { Vector(-16,-16,0), Vector(16,16,48) } },
		[17] = { Index = 17, Name = "Bonemesh", SWEP = "weapon_zs_bonemesh", Boss = true, Speed = 195, Health = 4800 },
		[18] = { Index = 18, Name = "Doom Crab", SWEP = "weapon_zs_doomcrab", Boss = true, Speed = 210, Health = 5200, ModelScale = 3, Hull = { Vector(-16,-16,0), Vector(16,16,36) } },
		[19] = { Index = 19, Name = "Iron Armor", SWEP = "weapon_zs_ironarmor", Speed = 180, Health = 280 },
		[20] = { Index = 20, Name = "Tormented Wraith", SWEP = "weapon_zs_tormentedwraith", Speed = 150, Health = 300 },
	},
}

D3bot = {
	LinkBlacklistTTL = 25,
	BotAngLerpFactor = 0.5,
	BotAttackAngLerpFactor = 0.5,
	BotAimPosVelocityOffshoot = 0,
	Handlers = {},
	LinkMetadata = {},
	NodeMetadata = {},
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
dofile(D3DIR .. "/sv_zs_worldcache.lua")
dofile(D3DIR .. "/sv_zs_classtraits.lua")
dofile(D3DIR .. "/sv_zs_utilities.lua")
dofile(D3DIR .. "/sv_extend_player.lua")
dofile(D3DIR .. "/sv_zs_director.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_fallback.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_wisp.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_headcrab.lua")

D3bot.ClassTraits.Refresh()

-- 辅助构造玩家/Bot
local function makeHuman(pos, alive, downed)
	local h = {
		_valid = true,
		_pos = pos,
		_alive = alive ~= false,
		_downed = downed == true,
	}
	function h:IsPlayer() return true end
	function h:Team() return TEAM_HUMAN end
	function h:Alive() return self._alive end
	function h:GetObserverMode() return OBS_MODE_NONE end
	function h:IsFlagSet() return false end
	function h:GetPos() return self._pos end
	function h:EyePos() return self._pos + Vector(0, 0, 64) end
	function h:WorldSpaceCenter() return self._pos + Vector(0, 0, 36) end
	function h:GetVelocity() return Vector(0, 0, 0) end
	return h
end

local function makeBot(clsIdx, pos, wep)
	local cls = GAMEMODE.ZombieClasses[clsIdx]
	local b = setmetatable({
		_valid = true,
		_clsIdx = clsIdx,
		_pos = pos or Vector(0, 0, 0),
		_ang = Angle(0, 0, 0),
		_vel = Vector(0, 0, 0),
		_wep = wep,
		_hp = cls and cls.Health or 200,
		_maxHp = cls and cls.Health or 200,
		_onGround = true,
		D3bot_Mem = {
			Angs = Angle(0, 0, 0),
			AngsOffshoot = angle_zero,
			RemainingNodes = {},
			Volatile = {},
			Height = 72,
			CrouchHeight = 36,
			HullWidth = 32,
			JumpHeight = 30,
		},
	}, PlayerMeta)
	function b:IsPlayer() return true end
	function b:Team() return TEAM_UNDEAD end
	function b:Alive() return true end
	function b:Health() return self._hp end
	function b:GetMaxHealth() return self._maxHp end
	function b:GetZombieClass() return self._clsIdx end
	function b:GetZombieClassTable() return GAMEMODE.ZombieClasses[self._clsIdx] end
	function b:GetPos() return self._pos end
	function b:EyePos() return self._pos + Vector(0, 0, 64) end
	function b:GetShootPos() return self._pos + Vector(0, 0, 64) end
	function b:EyeAngles() return self._ang end
	function b:SetEyeAngles(a) self._ang = a end
	function b:GetAimVector() return self._ang:Forward() end
	function b:GetForward() return self._ang:Forward() end
	function b:GetVelocity() return self._vel end
	function b:GetMaxSpeed() return cls and cls.Speed or 200 end
	function b:IsOnGround() return self._onGround end
	function b:GetMoveType() return MOVETYPE_WALK end
	function b:WaterLevel() return 0 end
	function b:Crouching() return false end
	function b:GetHull() return Vector(-16, -16, 0), Vector(16, 16, 72) end
	function b:GetViewOffsetDucked() return Vector(0, 0, 28) end
	function b:GetActiveWeapon() return self._wep end
	function b:D3bot_CheckStuck() return false, false end
	return b
end

local function makeCmd()
	local c = { buttons = 0, fwd = 0, side = 0, up = 0, ang = angle_zero }
	function c:ClearButtons() self.buttons = 0 end
	function c:ClearMovement() self.fwd, self.side, self.up = 0, 0, 0 end
	function c:SetButtons(b) self.buttons = b end
	function c:SetForwardMove(v) self.fwd = v end
	function c:SetSideMove(v) self.side = v end
	function c:SetUpMove(v) self.up = v end
	function c:SetViewAngles(a) self.ang = a end
	return c
end

-- ============================================================================
-- P0-NAV-01: 隔矮墙（眼高可见，膝/腰受阻）不弃导航直撞
-- ============================================================================
traceHullFn = function(td)
	-- EyePos trace (start.z >= 50) passes over 40u low wall; knee trace (start.z < 40) hits wall!
	if td.start.z >= 50 then return { Hit = false } end
	return { Hit = true, HitWorld = true }
end
local lowWallHuman = makeHuman(Vector(200, 0, 0), true)
local navBot = makeBot(3, Vector(0, 0, 0))
navBot.D3bot_Mem.TgtOrNil = lowWallHuman
check(navBot:D3bot_CanSeeTarget(nil, lowWallHuman) == true, "P0-NAV-01.1 隔矮墙时视觉 CanSeeTarget 为 true")
check(navBot:D3bot_CanWalkDirectlyTo(lowWallHuman) == false, "P0-NAV-01.2 隔矮墙时地面直通 CanWalkDirectlyTo 返回 false")

local detourNode = { Type = "node", Pos = Vector(0, 120, 0), Params = {}, LinkByLinkedNode = {} }
navBot.D3bot_Mem.NextNodeOrNil = detourNode
local okNav, _, _, _, _, aimNav = D3bot.Basics.WalkAttackAuto(navBot)
check(okNav and aimNav.y > 10, "P0-NAV-01.3 隔矮墙时 WalkAttackAuto 转向绕行导航点而非直线顶墙")

-- ============================================================================
-- P0-NAV-02: SourceNav 薄墙选点 + 密集 >12 跨墙候选恢复
-- ============================================================================
traceLineFn = function(td)
	if (td.start.x < 0 and td.endpos.x > 0) or (td.start.x > 0 and td.endpos.x < 0) then
		return { Hit = true, Fraction = 0.4, StartSolid = false }
	end
	return { Hit = false, Fraction = 1.0, StartSolid = false }
end

local denseMesh = D3bot.NewNavMesh()
for i = 1, 15 do
	local n = denseMesh:NewNode()
	n:SetParam("X", -10 - i * 2)
	n:SetParam("Y", i * 3)
	n:SetParam("Z", 0)
end
local farSameSide = denseMesh:NewNode()
farSameSide:SetParam("X", 380)
farSameSide:SetParam("Y", 0)
farSameSide:SetParam("Z", 0)
check(denseMesh:GetNearestNodeOrNil(Vector(20, 0, 0)) == farSameSide, "P0-NAV-02.1 薄墙对面 15 个更近节点且同侧节点 >320u 时仍正确选同侧节点")

D3bot.UsingSourceNav = true
local sAreaOther = { GetID = function() return 1 end, GetCenter = function() return Vector(-20, 0, 0) end, GetClosestPointOnArea = function() return Vector(-20, 0, 0) end }
local sAreaSame = { GetID = function() return 2 end, GetCenter = function() return Vector(80, 0, 0) end, GetClosestPointOnArea = function() return Vector(80, 0, 0) end }
navmesh = {
	GetNearestNavArea = function() return sAreaOther end,
	Find = function() return { sAreaOther, sAreaSame } end,
}
check(D3bot.NavGraph.GetNearestNode(Vector(10, 0, 0)) == sAreaSame, "P0-NAV-02.2 SourceNav GetNearestNode 跳过跨墙 Area 选同侧 Area")
D3bot.UsingSourceNav = false

-- ============================================================================
-- P0-NAV-03: 大体型 Boss 绕过 FlowField + A* MaxWidth 校验
-- ============================================================================
local wMesh = D3bot.NewNavMesh()
local wStart = wMesh:NewNode(); wStart:SetParam("X", 0); wStart:SetParam("Y", 0); wStart:SetParam("Z", 0)
local wNarrow = wMesh:NewNode(); wNarrow:SetParam("X", 100); wNarrow:SetParam("Y", 0); wNarrow:SetParam("Z", 0); wNarrow:SetParam("MaxWidth", 40)
local wWide = wMesh:NewNode(); wWide:SetParam("X", 100); wWide:SetParam("Y", 150); wWide:SetParam("Z", 0)
local wGoal = wMesh:NewNode(); wGoal:SetParam("X", 200); wGoal:SetParam("Y", 0); wGoal:SetParam("Z", 0)
wMesh:ForceGetLink(wStart, wNarrow); wMesh:ForceGetLink(wNarrow, wGoal)
wMesh:ForceGetLink(wStart, wWide); wMesh:ForceGetLink(wWide, wGoal)
local pWide = D3bot.GetBestMeshPathOrNil(wStart, wGoal, nil, nil, { Walk = true, Jump = 70, Height = 36, Width = 96 })
check(pWide ~= nil and pWide[2] == wWide, "P0-NAV-03.1 A* 校验 MaxWidth：96u 宽体型绕开 MaxWidth=40 窄口")

-- ============================================================================
-- P0-CADE-01 & P0-CADE-02: 禁止穿世界墙锁防线 + 识别神盾板 + 堵路物理杂物
-- ============================================================================
local worldWallHit = false
traceLineFn = function(td)
	if td.ignoreworld then worldWallHit = true end
	return { Hit = true, HitWorld = true, Entity = nil, HitPos = Vector(10, 0, 24) }
end
traceHullFn = function(td)
	if td.ignoreworld then worldWallHit = true end
	return { Hit = true, HitWorld = true, Entity = nil, HitPos = Vector(10, 0, 24) }
end
local wallBarBot = makeBot(7, Vector(0, 0, 0))
local foundBehindWall = wallBarBot:D3bot_FindBarricadeEntity(1)
check(foundBehindWall == nil and not worldWallHit, "P0-CADE-01 D3bot_FindBarricadeEntity 不使用 ignoreworld，实心墙后不误锁防线")

local aegis = { _valid = true, GetClass = function() return "prop_aegisboard" end }
check(D3bot.WorldCache.IsBarricadeEntity(aegis) == true, "P0-CADE-02.1 WorldCache.IsBarricadeEntity 正确识别 prop_aegisboard")

local unnailedSofa = { _valid = true, GetClass = function() return "prop_physics" end }
traceLineFn = function() return { Hit = true, HitWorld = false, Entity = unnailedSofa, HitPos = Vector(30, 0, 24) } end
local foundSofa = wallBarBot:D3bot_FindBarricadeEntity(1)
check(foundSofa == unnailedSofa, "P0-CADE-02.2 堵门未上钉 prop_physics 可作为兜底阻挡目标被清除")

-- ============================================================================
-- P0-CLS-01: Wil O' Wisp / Cool Wisp 3D 飞行 Handler
-- ============================================================================
traceLineFn = function() return { Hit = false, Fraction = 1.0 } end
traceHullFn = function() return { Hit = false, Fraction = 1.0 } end
local WispH = D3bot.Handlers.Undead_Wisp
check(WispH.SelectorFunction("Cool Wisp", TEAM_UNDEAD) == true and WispH.SelectorFunction("Wil O' Wisp", TEAM_UNDEAD) == true, "P0-CLS-01.1 Undead_Wisp 正确接管 Cool Wisp 与 Wil O' Wisp")

local highHuman = makeHuman(Vector(80, 0, 120), true)
D3bot.WorldCache._HumansTick = NOW
D3bot.WorldCache._HumansCache = { highHuman }
local coolBot = makeBot(2, Vector(0, 0, 0))
coolBot._onGround = false
coolBot.D3bot_Mem.TgtOrNil = highHuman
local wispCmd = makeCmd()
WispH.UpdateBotCmdFunction(coolBot, wispCmd)
check(bit.band(wispCmd.buttons, IN_JUMP) ~= 0 and bit.band(wispCmd.buttons, IN_DUCK) == 0, "P0-CLS-01.2 鬼火追高处目标按 IN_JUMP 升空且绝不死按 IN_DUCK")
check(bit.band(wispCmd.buttons, IN_ATTACK) == 0, "P0-CLS-01.3 鬼火在 144u 外绝不提前空炸 57u 冰爆")

coolBot._pos = Vector(60, 0, 145) -- ~22u from highHuman:WorldSpaceCenter() (80,0,156)
WispH.UpdateBotCmdFunction(coolBot, wispCmd)
check(bit.band(wispCmd.buttons, IN_ATTACK) ~= 0, "P0-CLS-01.4 鬼火进入 52u 真实冰爆半径内准确引爆")

-- ============================================================================
-- P0-CLS-02 & P0-CLS-03 & P0-CLS-04: 四大反噬修复 + IN_SPEED + 全职业归类
-- ============================================================================
check(bit.band(D3bot.Basics.ActionsToButtons({ AltUse = true }), IN_SPEED) ~= 0, "P0-CLS-03 ActionsToButtons 正确映射 AltUse/Speed 到 IN_SPEED")

-- Chem Burster 撞墙不自爆
local farHuman = makeHuman(Vector(900, 0, 0), true)
D3bot.WorldCache._HumansCache = { farHuman }
local bursterWep = { _valid = true, GetChargeStart = function() return 0 end }
local burster = makeBot(3, Vector(0, 0, 0), bursterWep)
burster._vel = Vector(0, 0, 0) -- facesHindrance = true
burster.D3bot_Mem.TgtOrNil = farHuman
local bCmd = makeCmd()
D3bot.Handlers.Undead_Fallback.UpdateBotCmdFunction(burster, bCmd)
check(bit.band(bCmd.buttons, IN_ATTACK) == 0, "P0-CLS-02.1 Chem Burster 远距撞墙受阻绝不触发自爆")

-- Death 牵引引导期间绝不再按 R 取消
local nearHuman = makeHuman(Vector(120, 0, 0), true)
D3bot.WorldCache._HumansCache = { nearHuman }
local deathWep = { _valid = true, IsTeleporting = function() return true end, GetTeleportReady = function() return 0 end, GetTeleportTarget = function() return nearHuman end }
local deathBot = makeBot(4, Vector(0, 0, 0), deathWep)
deathBot.D3bot_Mem.TgtOrNil = nearHuman
local dCmd = makeCmd()
D3bot.Handlers.Undead_Fallback.UpdateBotCmdFunction(deathBot, dCmd)
check(bit.band(dCmd.buttons, IN_RELOAD) == 0, "P0-CLS-02.2 Death 正在牵引引导期间绝不再按 IN_RELOAD 自毁取消")

-- humantraitor 远距绝不放空 120s 穿心剑
D3bot.WorldCache._HumansCache = { farHuman }
local traitorInfo = D3bot.ClassTraits.GetClassInfo("humantraitor")
check(traitorInfo.Traits.humantraitor == true and traitorInfo.Traits.disguise == nil, "P0-CLS-02.3 humantraitor 移除错误 disguise 标记")
local traitorBot = makeBot(5, Vector(0, 0, 0))
traitorBot.D3bot_Mem.TgtOrNil = farHuman
local tCmd = makeCmd()
D3bot.Handlers.Undead_Fallback.UpdateBotCmdFunction(traitorBot, tCmd)
check(bit.band(tCmd.buttons, IN_RELOAD) == 0, "P0-CLS-02.4 humantraitor 在 900u 外绝不空放穿心剑")

-- Giga Gore Child 撞防线保留近战拳 + 150u 内触发 Reload 哭嚎
D3bot.WorldCache._HumansCache = { nearHuman }
local gigaBot = makeBot(6, Vector(0, 0, 0))
gigaBot._vel = Vector(0, 0, 0) -- facesHindrance = true
gigaBot.D3bot_Mem.TgtOrNil = nearHuman
gigaBot.D3bot_Mem.BarricadeAttackEntity = {
	_valid = true,
	IsPlayer = function() return false end,
	GetClass = function() return "prop_physics" end,
	IsNailed = function() return true end,
	NearestPoint = function() return Vector(40, 0, 56) end,
}
gigaBot.D3bot_Mem.BarricadeAttackPos = Vector(40, 0, 56)
gigaBot.D3bot_Mem.BarricadeLockUntil = CurTime() + 3
local gCmd = makeCmd()
D3bot.Handlers.Undead_Fallback.UpdateBotCmdFunction(gigaBot, gCmd)
check(bit.band(gCmd.buttons, IN_ATTACK) ~= 0, "P0-CLS-02.5 Giga Gore Child 撞防线保留近战挥拳，不再永久禁拳")
check(bit.band(gCmd.buttons, IN_RELOAD) ~= 0, "P0-CLS-02.6 Giga Gore Child 150u 内有人类时触发 IN_RELOAD 哭嚎击倒")

-- CLS-04 职业能力表完整性
check(D3bot.ClassTraits.HasTrait("Charger", "charger_charge"), "P0-CLS-04.1 Charger 正确配置 charger_charge")
check(D3bot.ClassTraits.HasTrait("Poison Zombie", "ranged_flesh") and D3bot.ClassTraits.HasTrait("Wild Poison Zombie", "ranged_flesh"), "P0-CLS-04.2 Poison/Wild Poison Zombie 配置 ranged_flesh")
check(D3bot.ClassTraits.HasTrait("Vile Bloated Zombie", "ranged_flesh") and D3bot.ClassTraits.HasTrait("Frigid Revenant", "ranged_flesh"), "P0-CLS-04.3 Vile Bloated / Frigid Revenant 配置 ranged_flesh")
check(D3bot.ClassTraits.HasTrait("Puke Pus", "pukepus_vomit"), "P0-CLS-04.4 Puke Pus 配置 pukepus_vomit")
check(D3bot.ClassTraits.HasTrait("噩梦屠夫", "devourer_grapple") and D3bot.ClassTraits.HasTrait("噩梦屠夫", "shade_shield"), "P0-CLS-04.5 噩梦屠夫配置远程钩爪 + 暗影盾")
check(not D3bot.ClassTraits.HasTrait("The Grave Digger", "undertaker_dart"), "P0-CLS-04.6 The Grave Digger 移除错误远程飞镖标记")
check(D3bot.ClassTraits.HasTrait("Poison Headcrab", "poison_spit_crab"), "P0-CLS-04.7 Poison Headcrab 配置远程吐毒")

-- ============================================================================
-- P0-DEC-01: 禁止僵尸将 ZSDowned 倒地无敌布娃娃视为合法攻击目标
-- ============================================================================
ZSDowned = { IsDowned = function(pl) return pl._downed == true end }
local downedHuman = makeHuman(Vector(80, 0, 0), false, true)
check(D3bot.Handlers.Undead_Fallback.CanBeTgt(gigaBot, downedHuman) == false, "P0-DEC-01 Undead_Fallback.CanBeTgt 拒绝死亡/倒地人类布娃娃")

print(string.format("\n25_debot_zombie_p0: failures=%d", failures))
os.exit(failures == 0 and 0 or 1)
