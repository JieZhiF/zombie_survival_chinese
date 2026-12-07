-- Pure LuaJIT test suite for DEbot Zombie AI P2 Fixes (3 items)
-- Verifies:
--   P2-CADE-05: Dynamic barricade vs chase reroll mode based on live barricades & death context
--   P2-DEC-05: Node/Link death heatmap active without SurvivorsEnabled, ZombieDeathCost cap (1200) & exponential decay
--   P2-DEC-06: SmartSpawn Top-3 weighted flanking, ObjectiveSplitPct attack_sigil routing, Crow smooth 3D gliding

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

SERVER = true
CLIENT = false
function Color(r, g, b, a) return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 } end
function ColorAlpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
function MsgC() end
function AddCSLuaFile() end
function PrintMessage() end
function isfunction(x) return type(x) == "function" end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function IsValid(x) return x ~= nil and x ~= false and x._valid ~= false end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Round(v) return math.floor(v + 0.5) end
function math.AngleDifference(a, b) return ((a - b) + 180) % 360 - 180 end

local curTime = 100
function CurTime() return curTime end
function RealTime() return curTime end

local VectorMeta = {}
VectorMeta.__index = VectorMeta
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VectorMeta) end
function VectorMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VectorMeta.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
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
function VectorMeta:Length2D() return math.sqrt(self.x * self.x + self.y * self.y) end
function VectorMeta:Angle()
	return Angle(math.deg(math.atan2(-self.z, self:Length2D())), math.deg(math.atan2(self.y, self.x)), 0)
end

local AngleMeta = {}
AngleMeta.__index = AngleMeta
function Angle(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, AngleMeta)
end
function LerpAngle(t, a, b)
	return Angle(a.p + math.AngleDifference(b.p, a.p) * t, a.y + math.AngleDifference(b.y, a.y) * t, 0)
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
MASK_PLAYERSOLID = 33636363
TEAM_UNDEAD = 3
TEAM_HUMAN = 4
TEAM_SURVIVOR = 4
OBS_MODE_NONE = 0

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	if name == "Vector" then return VectorMeta end
	return {}
end

local registeredHooks = {}
hook = {
	Add = function(ev, id, fn)
		registeredHooks[ev] = registeredHooks[ev] or {}
		registeredHooks[ev][id] = fn
	end,
}
timer = { Simple = function(_, fn) fn() end }
player = { GetAll = function() return {} end, GetBots = function() return {} end, GetHumans = function() return {} end }
team = { GetPlayers = function() return {} end }
ents = { FindByClass = function() return {} end }
file = { Find = function() return {} end }
function include() end
util = {
	TraceHull = function() return { Hit = false } end,
	TraceLine = function() return { Hit = false } end,
}

GAMEMODE = {
	GetWave = function() return 3 end,
	GetWaveActive = function() return true end,
	ZombieClasses = {},
}

D3bot = {
	SurvivorsEnabled = false,
	IsEnabledCached = true,
	SmartSpawnEnabled = true,
	ObjectiveSplitPct = 25,
	DisableBotCrows = false,
	Handlers = {},
	WorldCache = {
		_Barricades = {},
		_Humans = {},
		_Sigils = {},
		_Nests = {},
		_ZSpawns = {},
		_Gas = {},
		_BossSpawns = {},
		GetPlayers = function() return {} end,
		GetHumans = function() return D3bot.WorldCache._Humans end,
		GetSigils = function() return D3bot.WorldCache._Sigils end,
		GetBarricades = function() return D3bot.WorldCache._Barricades end,
		GetNests = function() return D3bot.WorldCache._Nests end,
		GetZombieSpawns = function() return D3bot.WorldCache._ZSpawns end,
		GetGasSpawners = function() return D3bot.WorldCache._Gas end,
		GetBossSpawns = function() return D3bot.WorldCache._BossSpawns end,
	},
}

local base = "gamemodes/zombiesurvival/gamemode/d3bot/"
dofile(base .. "sv_extend_player.lua")
dofile(base .. "sv_zs_bot_handler/basics.lua")
dofile(base .. "sv_zs_bot_handler/node_metadata.lua")
dofile(base .. "sv_zs_director.lua")
dofile(base .. "sv_zs_bot_handler/handle.lua")
dofile(base .. "sv_zs_bot_handler/handlers/undead_crow.lua")

-- ============================================================================
-- P2-CADE-05: Dynamic barricade vs chase class reroll mode
-- ============================================================================
do
	-- Active barricades present -> biases toward "barricade"
	D3bot.WorldCache._Barricades = { { _valid = true }, { _valid = true } }
	check(D3bot.ChooseRerollMode(nil, function() return 0.2 end) == "barricade", "P2-CADE-05.1 场上存在活跃防线时动态切换为 barricade 破防选兵模式")
	check(D3bot.ChooseRerollMode(nil, function() return 0.9 end) == "balanced", "P2-CADE-05.2 防线场景保留 30% balanced 多样性")

	-- Open field (no barricades) -> biases toward "chase"
	D3bot.WorldCache._Barricades = {}
	check(D3bot.ChooseRerollMode(nil, function() return 0.2 end) == "chase", "P2-CADE-05.3 开放游击无防线时动态切换为 chase 追击选兵模式")

	-- Bot died while locked on a barricade even if global count < 2 -> "barricade"
	local deadOnCadeBot = { D3bot_Mem = { BarricadeAttackEntity = { _valid = true } } }
	check(D3bot.ChooseRerollMode(deadOnCadeBot, function() return 0.1 end) == "barricade", "P2-CADE-05.4 死于防线前的 Bot 优先重选 barricade 破防兵种")
end

-- ============================================================================
-- P2-DEC-05: Node/Link metadata active when SurvivorsEnabled=false, cap + decay
-- ============================================================================
do
	D3bot.SurvivorsEnabled = false
	local link = { Id = 42 }
	for i = 1, 10 do
		D3bot.LinkMetadata_ZombieDeath(link, 300)
	end
	local meta = D3bot.GetLinkMetadata(link)
	check(meta and meta.ZombieDeathCost == 1200, "P2-DEC-05.1 ZombieDeathCost 正确封顶在 1200，防止单边死亡代价无限累积")

	-- Run Think hook with SurvivorsEnabled = false after 6s -> must decay!
	curTime = 110
	local thinkFn = registeredHooks.Think and registeredHooks.Think["D3botNodeMetadataThink"]
	check(thinkFn ~= nil, "P2-DEC-05.2 NodeMetadataThink 钩子已注册")
	if thinkFn then thinkFn() end
	check(meta.ZombieDeathCost < 1200 and math.abs(meta.ZombieDeathCost - 1020) < 1e-3, "P2-DEC-05.3 关闭 SurvivorsEnabled 时死亡热力图仍按 0.85 指数衰减 (1200 -> 1020)")

	-- Repeated decay eventually cleans up entry completely
	for i = 1, 40 do
		D3bot.DecayMetadataOnce()
	end
	check(D3bot.GetLinkMetadata(link) == nil, "P2-DEC-05.4 长期无人死亡的旧路线最终完全衰减归零并回收")
end

-- ============================================================================
-- P2-DEC-06: SmartSpawn Top-3 flanking, attack_sigil split, Crow 3D gliding
-- ============================================================================
do
	local human = { _valid = true, GetPos = function() return Vector(0, 0, 0) end }
	local sigil = { _valid = true, GetPos = function() return Vector(2000, 0, 0) end }
	D3bot.WorldCache._Humans = { human }
	D3bot.WorldCache._Sigils = { sigil }

	local sp1 = { _valid = true, name = "sp1", GetPos = function() return Vector(400, 0, 0) end }
	local sp2 = { _valid = true, name = "sp2", GetPos = function() return Vector(0, 460, 0) end }
	local sp3 = { _valid = true, name = "sp3", GetPos = function() return Vector(-500, 0, 0) end }
	local spFar = { _valid = true, name = "spFar", GetPos = function() return Vector(5000, 0, 0) end }
	D3bot.WorldCache._ZSpawns = { sp1, sp2, sp3, spFar }

	-- 1) SmartSpawn Top-3 weighted random flanking (never picks spFar, distributes across sp1/sp2/sp3)
	math.randomseed(12345)
	local counts = { sp1 = 0, sp2 = 0, sp3 = 0, spFar = 0 }
	for i = 1, 120 do
		local ent = D3bot.Director.SelectSmartSpawn("Zombie", false, "attack_humans")
		if ent and ent.name then counts[ent.name] = counts[ent.name] + 1 end
	end
	check(counts.sp1 > 0 and counts.sp2 > 0 and counts.sp3 > 0 and counts.spFar == 0,
		string.format("P2-DEC-06.1 SmartSpawn 在 Top-3 候选点间加权侧翼分流 (sp1=%d, sp2=%d, sp3=%d, spFar=%d)", counts.sp1, counts.sp2, counts.sp3, counts.spFar))

	-- 2) ObjectiveSplitPct drives attack_sigil vs attack_humans
	D3bot.ObjectiveSplitPct = 30
	check(D3bot.PickSpawnBehavior(false, function() return 0.1 end) == "attack_sigil", "P2-DEC-06.2 非 Boss 按 ObjectiveSplitPct 分流传递 attack_sigil")
	check(D3bot.PickSpawnBehavior(false, function() return 0.5 end) == "attack_humans", "P2-DEC-06.3 其余比例保持 attack_humans")
	check(D3bot.PickSpawnBehavior(true, function() return 0.05 end) == "attack_humans", "P2-DEC-06.4 Boss 始终走 attack_humans 不被切去打空符印")

	-- 3) Crow smooth 3D gliding: holds IN_JUMP + IN_FORWARD continuously (no 50% random drop!)
	local crow = setmetatable({
		_valid = true,
		_pos = Vector(0, 0, 40),
		_ang = Angle(0, 0, 0),
		D3bot_Mem = {
			Angs = Angle(0, 0, 0),
			NextNodeOrNil = { Type = "node", Pos = Vector(200, 0, 120), Params = {} },
			RemainingNodes = {},
		},
	}, PlayerMeta)
	function crow:Alive() return true end
	function crow:GetPos() return self._pos end
	function crow:GetMaxSpeed() return 90 end
	function crow:SetEyeAngles(a) self._ang = a end
	function crow:D3bot_UpdatePathProgress() end

	local glideAllTicks = true
	for i = 1, 15 do
		local cmd = {
			buttons = 0, fwd = 0, ang = Angle(0, 0, 0),
			ClearButtons = function(self) self.buttons = 0 end,
			ClearMovement = function(self) self.fwd = 0 end,
			SetButtons = function(self, b) self.buttons = b end,
			SetForwardMove = function(self, v) self.fwd = v end,
			SetViewAngles = function(self, a) self.ang = a end,
		}
		D3bot.Handlers.Undead_Crow.UpdateBotCmdFunction(crow, cmd)
		if bit.band(cmd.buttons, IN_JUMP) == 0 or bit.band(cmd.buttons, IN_FORWARD) == 0 then
			glideAllTicks = false
		end
	end
	check(glideAllTicks and crow._ang.p < -5, "P2-DEC-06.5 乌鸦持续按住 IN_JUMP+IN_FORWARD 沿 3D 仰角丝滑滑翔（消除 50% 随机松跳掉地）")
end

print(string.format("\n27_debot_zombie_p2: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
