--[[
    Batch A+C 安全修复纯逻辑回归测试

    执行：`luajit tools/gmod-test/pure/42_security_d3bot_recast.lua`
    覆盖：
      1. `ulx_d3bot_module.lua`: `ulx.human` 拒绝旁观者、保留 `TEAM_HUMAN` 提示、拒绝 `RoundEnded`、拒绝 `LASTHUMAN`、允许正常僵尸自赎
      2. `sv_scenario_bench.lua`: `Scenario.Compare` 路径限定在 `d3bot/benchmarks/scenarios/` 内，拒绝 `..`/`/`/`\`/控制字符
      3. `sv_recast_bridge.lua`: `RN.ResolveBspPath` 拒绝路径穿越，`_TempBspCacheByMap` 并发完成不互删临时缓存
      4. `survivor_brain/05_think.lua`: `repairDmgFrac` 在 `GetMax*Health() == 0` 时无除零 `NaN`
      5. `sv_mini_profiler.lua`: `d3bot_profile_status` 确认拦截非超管
]]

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

-- ============================================================================
-- Shared minimal GLua stubs
-- ============================================================================
SERVER = true
CLIENT = false
TEAM_SPECTATOR = 1
TEAM_UNDEAD = 3
TEAM_HUMAN = 4
TEAM_SURVIVOR = 4
HUD_PRINTCENTER = 4
HUD_PRINTTALK = 3
HUD_PRINTCONSOLE = 2
FCVAR_ARCHIVE = 128
FCVAR_REPLICATED = 8192
MASK_PLAYERSOLID = 1
MASK_SOLID_BRUSHONLY = 2
LASTHUMAN = false

local curTime = 100.0
function CurTime() return curTime end
function SysTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isfunction(x) return type(x) == "function" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Round(n) return math.floor((n or 0) + 0.5) end
function string.Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function tobool(v) return v == true or v == 1 or v == "1" or v == "true" end
function LerpVector(t, a, b)
	return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

local vecMT = {}
vecMT.__index = vecMT
function vecMT:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function vecMT:Distance(o) return math.sqrt(self:DistToSqr(o)) end
function vecMT.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vecMT.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vecMT) end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
function table.Random(t) return t and t[1] or nil end

local hooks = {}
hook = {
	Add = function(ev, id, fn)
		hooks[ev] = hooks[ev] or {}
		hooks[ev][id] = fn
	end,
	Remove = function(ev, id)
		if hooks[ev] then hooks[ev][id] = nil end
	end,
	GetTable = function() return hooks end,
}
timer = { Create = function() end, Remove = function() end, Simple = function() end }

local concommands = {}
concommand = {
	Add = function(name, fn) concommands[name] = fn end,
	Run = function() end,
}

local convars = {}
function CreateConVar(name, val)
	local cv = {
		_val = val,
		GetBool = function(self) return self._val == "1" or self._val == true end,
		GetInt = function(self) return tonumber(self._val) or 0 end,
		GetFloat = function(self) return tonumber(self._val) or 0 end,
		GetString = function(self) return tostring(self._val) end,
		SetInt = function(self, v) self._val = tostring(v) end,
	}
	convars[name] = cv
	return cv
end
function GetConVar(name) return convars[name] end

local curMap = "zs_cliffside_v2"
game = { GetMap = function() return curMap end }
engine = { ActiveGamemode = function() return "zombiesurvival" end }
ents = { FindByClass = function() return {} end, GetAll = function() return {} end }
team = { GetPlayers = function() return {} end }
player = { GetAll = function() return {} end, GetBots = function() return {} end, GetCount = function() return 0 end }
translate = {
	ClientGet = function(_, k) return k end,
	ClientFormat = function(_, k, ...) return k .. ":" .. tostring((...)) end,
	Format = function(k, ...) return k end,
}
util = {
	TraceHull = function() return { Hit = false } end,
	TraceLine = function() return { Hit = false } end,
	JSONToTable = function(s)
		if s == "{\"frameStats\":{}}" then return { frameStats = {} } end
		return nil
	end,
	TableToJSON = function() return "{}" end,
	IsValidModel = function() return false end,
}

local fileStore = {}
local readPaths = {}
local deletedPaths = {}
file = {
	Exists = function(p, domain)
		if domain == "GAME" then return fileStore["GAME:" .. p] ~= nil end
		return fileStore["DATA:" .. p] ~= nil
	end,
	Read = function(p, domain)
		readPaths[#readPaths + 1] = (domain or "DATA") .. ":" .. p
		return fileStore[(domain or "DATA") .. ":" .. p]
	end,
	Size = function(p, domain)
		local v = fileStore[(domain or "DATA") .. ":" .. p]
		return v and #v or -1
	end,
	CreateDir = function() end,
	Delete = function(p)
		deletedPaths[#deletedPaths + 1] = p
		fileStore["DATA:" .. p] = nil
	end,
	Open = function(p, mode, domain)
		local key = (domain or "DATA") .. ":" .. p
		if mode == "rb" then
			local content = fileStore[key]
			if not content then return nil end
			local pos = 0
			return {
				EndOfFile = function() return pos >= #content end,
				Size = function() return #content end,
				Tell = function() return pos end,
				Read = function(_, n)
					local chunk = content:sub(pos + 1, pos + n)
					pos = pos + #chunk
					return chunk
				end,
				Close = function() end,
			}
		elseif mode == "wb" then
			local buf = {}
			return {
				Write = function(_, chunk) buf[#buf + 1] = chunk end,
				Close = function() fileStore[key] = table.concat(buf) end,
			}
		end
		return nil
	end,
}

ULib = {
	ACCESS_ALL = "all",
	ACCESS_ADMIN = "admin",
	ACCESS_SUPERADMIN = "superadmin",
	cmds = { PlayersArg = 1, NumArg = 2, StringArg = 3, takeRestOfLine = 4, optional = 5 },
}
ulx = {
	command = function()
		return { addParam = function() end, defaultAccess = function() end, help = function() end }
	end,
}

D3bot = {
	IsEnabledCached = true,
	IsSelfRedeemEnabled = true,
	SelfRedeemWaveMax = 3,
	BotHooksId = "D3bot",
}
GAMEMODE = {
	RoundEnded = false,
	ZombieEscape = false,
	GetWave = function() return 1 end,
	GetWaveActive = function() return true end,
	SetWaveEnd = function() end,
}

-- ============================================================================
-- 1. ulx_d3bot_module.lua: ulx.human guards
-- ============================================================================
dofile(D3DIR .. "/ulx_d3bot_module.lua")

local function makePl(teamId, id64)
	local chats, gave = {}, {}
	return {
		_team = teamId,
		_chats = chats,
		_gave = gave,
		_changedTeam = nil,
		Team = function(self) return self._team end,
		SteamID64 = function() return id64 end,
		UniqueID = function() return id64 end,
		ChatPrint = function(_, m) chats[#chats + 1] = m end,
		PrintMessage = function() end,
		ChangeTeam = function(self, t) self._changedTeam = t; self._team = t end,
		SetDeaths = function() end,
		SetPoints = function() end,
		DoHulls = function() end,
		UnSpectateAndSpawn = function() end,
		StripWeapons = function() end,
		StripAmmo = function() end,
		Give = function(_, w) gave[#gave + 1] = w end,
		GiveAmmo = function() end,
		OBBMins = function() return Vector(-16, -16, 0) end,
		OBBMaxs = function() return Vector(16, 16, 72) end,
		GetPos = function() return Vector(0, 0, 0) end,
		SetPos = function() end,
		IsBot = function() return false end,
	}
end

local spec = makePl(TEAM_SPECTATOR, "spec_1")
ulx.human(spec)
check(spec._changedTeam == nil and #spec._gave == 0, "ulx.human rejects TEAM_SPECTATOR")

local hum = makePl(TEAM_HUMAN, "hum_1")
ulx.human(hum)
check(hum._changedTeam == nil and hum._chats[1] == "D3bot_alreadyhum", "ulx.human rejects TEAM_HUMAN with original msg")

GAMEMODE.RoundEnded = true
local zRoundEnd = makePl(TEAM_UNDEAD, "zom_1")
ulx.human(zRoundEnd)
check(zRoundEnd._changedTeam == nil and #zRoundEnd._gave == 0, "ulx.human rejects TEAM_UNDEAD when RoundEnded")
GAMEMODE.RoundEnded = false

LASTHUMAN = true
local zLastHuman = makePl(TEAM_UNDEAD, "zom_2")
ulx.human(zLastHuman)
check(zLastHuman._changedTeam == nil and zLastHuman._chats[1] == "D3bot_noredeemlasthuman", "ulx.human rejects LASTHUMAN")
LASTHUMAN = false

local zOk = makePl(TEAM_UNDEAD, "zom_3")
ulx.human(zOk)
check(zOk._changedTeam == TEAM_HUMAN and #zOk._gave > 0, "ulx.human allows eligible TEAM_UNDEAD")

-- ============================================================================
-- 2. sv_scenario_bench.lua: resolveScenarioFile traversal blocking
-- ============================================================================
dofile(D3DIR .. "/sv_scenario_bench.lua")

local superAdmin = {
	IsSuperAdmin = function() return true end,
	IsAdmin = function() return true end,
	PrintMessage = function() end,
}

fileStore["DATA:secret.json"] = "{\"frameStats\":{}}"
fileStore["DATA:other/sub.json"] = "{\"frameStats\":{}}"
fileStore["DATA:d3bot/benchmarks/scenarios/valid_a.json"] = "{\"frameStats\":{}}"

local function tryCompare(a, b)
	readPaths = {}
	D3bot.ScenarioBench.Compare(superAdmin, a, b)
	return #readPaths
end

check(tryCompare("../secret.json", "valid_a.json") == 0, "Scenario.Compare blocks ../ path")
check(tryCompare("data/../secret.json", "valid_a.json") == 0, "Scenario.Compare blocks data/../ path")
check(tryCompare("other/sub.json", "valid_a.json") == 0, "Scenario.Compare blocks subdirectory path")
check(tryCompare("a\\b.json", "valid_a.json") == 0, "Scenario.Compare blocks backslash path")
check(tryCompare("bad\nname.json", "valid_a.json") == 0, "Scenario.Compare blocks control char path")
check(tryCompare("secret.json", "valid_a.json") == 0, "Scenario.Compare blocks data root file outside BENCH_DIR")
check(tryCompare("valid_a", "data/d3bot/benchmarks/scenarios/valid_a.json") == 2, "Scenario.Compare allows valid files inside BENCH_DIR")

-- ============================================================================
-- 3. sv_recast_bridge.lua: ResolveBspPath + concurrent temp BSP cache cleanup
-- ============================================================================
dofile(D3DIR .. "/sv_recast_bridge.lua")
local RN = D3bot.RecastNav

check(RN.ResolveBspPath("../evil") == "", "ResolveBspPath blocks ../ traversal")
check(RN.ResolveBspPath("sub/map") == "", "ResolveBspPath blocks forward slash")
check(RN.ResolveBspPath("sub\\map") == "", "ResolveBspPath blocks backslash")
check(RN.ResolveBspPath("bad\nmap") == "", "ResolveBspPath blocks control char")
check(RN.ResolveBspPath("") == "", "ResolveBspPath returns empty for empty name")

fileStore["DATA:maps/zs_plain_ok.bsp"] = nil
fileStore["GAME:maps/zs_plain_ok.bsp"] = nil
check(RN.ResolveBspPath("zs_plain_ok") == "garrysmod/maps/zs_plain_ok.bsp", "ResolveBspPath accepts valid map name")

-- Concurrent VFS map extractions
fileStore["GAME:maps/map_a.bsp"] = "AAAA"
fileStore["GAME:maps/map_b.bsp"] = "BBBB"
deletedPaths = {}

local pathA = RN.ResolveBspPath("map_a")
local pathB = RN.ResolveBspPath("map_b")
check(pathA == "garrysmod/data/d3bot/recast/bsp_cache/map_a.dat", "ResolveBspPath extracts map_a cache")
check(pathB == "garrysmod/data/d3bot/recast/bsp_cache/map_b.dat", "ResolveBspPath extracts map_b cache")

local pollQueue = {
	{ type = "ready", map = "map_a", tiles = 1, polys = 1, buildMs = 1, fromCache = false },
	{ type = "error", map = "map_b", error = "boom" },
}
RN._Module = {
	Poll = function() return table.remove(pollQueue, 1) end,
	Shutdown = function() end,
}

RN.Poll()
check(fileStore["DATA:d3bot/recast/bsp_cache/map_a.dat"] == nil, "Poll(ready map_a) deletes map_a cache")
check(fileStore["DATA:d3bot/recast/bsp_cache/map_b.dat"] == "BBBB", "Poll(ready map_a) preserves map_b cache")

RN.Poll()
check(fileStore["DATA:d3bot/recast/bsp_cache/map_b.dat"] == nil, "Poll(error map_b) deletes map_b cache")

-- ============================================================================
-- 4. survivor_brain/05_think.lua: mx == 0 division guard
-- ============================================================================
D3bot.WorldCache = {
	GetHumans = function() return {} end,
	GetBarricades = function() return {} end,
	GetDeployables = function() return {} end,
	GetGasSpawners = function() return {} end,
	GetZombieProjectiles = function() return {} end,
	GetSigils = function() return {} end,
	GetZombieSpawns = function() return {} end,
	GetNests = function() return {} end,
}
D3bot.Director = { GetDownedHumans = function() return {} end }
D3bot.SurvivorRealEconomy = false

dofile(D3DIR .. "/sv_survivor_brain.lua")
local SB = D3bot.SurvivorBrain

local zeroCade = {
	GetPos = function() return Vector(10, 0, 0) end,
	NearestPoint = function(_, p) return Vector(10, 0, 0) end,
	GetBarricadeHealth = function() return 0 end,
	GetMaxBarricadeHealth = function() return 0 end,
}
local fakeHammer = { GetClass = function() return "weapon_zs_hammer" end }
SB.FindRepairTarget = function() return zeroCade, fakeHammer end

local botMem = { Volatile = {} }
local fakeBot = {
	D3bot_Mem = botMem,
	EntIndex = function() return 10 end,
	GetPos = function() return Vector(0, 0, 0) end,
	Health = function() return 100 end,
	GetMaxHealth = function() return 100 end,
	Alive = function() return true end,
	Team = function() return TEAM_SURVIVOR end,
	GetWeapons = function() return { fakeHammer } end,
	WaterLevel = function() return 0 end,
	D3bot_SetPosTgtOrNil = function() end,
	D3bot_ResetTgt = function() end,
}
local fakeHandler = {
	CanShootTarget = function() return false end,
	FindEscapePath = function() return nil end,
	FindPathToHuman = function() return nil end,
}
local okThink = SB.EvaluateThink(fakeBot, fakeHandler, {
	closeEnemies = {},
	closerEnemies = {},
	dangerousEnemies = {},
	enemies = {},
	escapeOpen = false,
})
check(okThink == true, "SB.EvaluateThink runs with zero-max-HP repair target")
local sc = botMem.SurvIntentScore
check(type(sc) == "number" and sc == sc and math.abs(sc) < math.huge, "SB.EvaluateThink score is finite (no NaN)")

-- ============================================================================
-- 5. sv_mini_profiler.lua: d3bot_profile_status blocks non-superadmin
-- ============================================================================
dofile(D3DIR .. "/sv_mini_profiler.lua")
local normalChats = 0
local normalPl = {
	IsSuperAdmin = function() return false end,
	IsAdmin = function() return false end,
	PrintMessage = function() normalChats = normalChats + 1 end,
}
concommands["d3bot_profile_status"](normalPl)
check(normalChats == 0, "d3bot_profile_status rejects non-superadmin")

local saChats = 0
local saPl = {
	IsSuperAdmin = function() return true end,
	IsAdmin = function() return true end,
	PrintMessage = function() saChats = saChats + 1 end,
}
concommands["d3bot_profile_status"](saPl)
check(saChats == 1, "d3bot_profile_status allows superadmin")

-- ============================================================================
-- 6. sv_scenario_bench.lua: spawnBossOnBot rejects humans/spectators & verifies boss state
-- ============================================================================
do
	local f = assert(io.open(D3DIR .. "/sv_scenario_bench.lua", "r"))
	local src = f:read("*a")
	f:close()
	local block = assert(src:match("(local function isBossZombie%(.-)\n%-%-%-清除 Bot"), "extract spawnBossOnBot block")
	local fn = assert(loadstring(block .. "\nreturn spawnBossOnBot"))
	local spawnBossOnBot = fn()

	local savedGM = GAMEMODE
	local spawnCalled = 0
	GAMEMODE = {
		ZombieClasses = { { Index = 9, Name = "Boss", Boss = true, Disabled = false } },
		SpawnBossZombie = function(_, b)
			spawnCalled = spawnCalled + 1
			if b._switchOnSpawn then
				b._team = TEAM_HUMAN
				return
			end
			if b._becomeBoss then
				b._isBoss = true
			end
			if b._throwOnSpawn then
				error("simulated error")
			end
		end,
	}

	local function makeTestBot(teamId, isPlayer)
		return {
			_team = teamId,
			_isBoss = false,
			_zclass = nil,
			_spawned = false,
			IsPlayer = function() return isPlayer ~= false end,
			Team = function(self) return self._team end,
			GetZombieClassTable = function(self) return self._isBoss and { Boss = true } or { Boss = false } end,
			SetZombieClass = function(self, idx) self._zclass = idx; self._isBoss = (idx == 9) end,
			UnSpectateAndSpawn = function(self) self._spawned = true end,
		}
	end

	local humBot = makeTestBot(TEAM_HUMAN)
	check(spawnBossOnBot(humBot) == false and spawnCalled == 0 and humBot._zclass == nil, "spawnBossOnBot rejects TEAM_HUMAN bot")

	local specBot = makeTestBot(TEAM_SPECTATOR)
	check(spawnBossOnBot(specBot) == false and spawnCalled == 0 and specBot._zclass == nil, "spawnBossOnBot rejects TEAM_SPECTATOR bot")

	local nonPl = makeTestBot(TEAM_UNDEAD, false)
	check(spawnBossOnBot(nonPl) == false and spawnCalled == 0, "spawnBossOnBot rejects non-player entity")

	-- SpawnBossZombie returns without error but did not actually convert to boss -> fallback converts undead bot
	local silentBot = makeTestBot(TEAM_UNDEAD)
	silentBot._becomeBoss = false
	check(spawnBossOnBot(silentBot) == true and silentBot._zclass == 9 and silentBot._isBoss == true, "spawnBossOnBot falls back only for TEAM_UNDEAD when SpawnBossZombie no-ops")

	-- Team switch race during SpawnBossZombie -> fallback must refuse to convert now-human bot
	local raceBot = makeTestBot(TEAM_UNDEAD)
	raceBot._switchOnSpawn = true
	check(spawnBossOnBot(raceBot) == false and raceBot._zclass == nil and raceBot._isBoss == false, "spawnBossOnBot aborts fallback if bot switched to TEAM_HUMAN during SpawnBossZombie")

	-- Normal undead conversion succeeds without needing fallback
	local okBot = makeTestBot(TEAM_UNDEAD)
	okBot._becomeBoss = true
	check(spawnBossOnBot(okBot) == true and okBot._isBoss == true and okBot._zclass == nil, "spawnBossOnBot succeeds when TEAM_UNDEAD becomes boss")

	GAMEMODE = savedGM
end

print(string.format("\nSummary: pass=%d fail=%d", passes, failures))
if failures > 0 then os.exit(1) end
