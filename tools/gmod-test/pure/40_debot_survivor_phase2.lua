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

print(string.format("\n40_debot_survivor_phase2: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
