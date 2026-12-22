-- ============================================================================
-- 37_debot_open_door_avoidance.lua — 敞开门板卡住僵尸回归测试
-- 覆盖：
--   1. D3bot.RecastNav.SyncOpenDoorObstacles 将敞开/开启中的旋转门板同步为 Recast OBB
--      （门关上或上钉后自动移除，避免与路障/BlockAll ID 冲突）
--   2. D3bot.Basics.TryInteractDoor 在面对敞开门板且未受阻时不误关门也不压制攻击
--   3. 身体被敞开门板卡住（facesHindrance=true）时，计算门轴→门外缘逃逸方向，
--      并由 ApplyObstacleAvoidance 驱动沿门外缘绕出；持续 >=1.6s 触发推门/破门脱困
--   4. Recast 路径连续 3 次侧移失败后设置 mem.RecastBypassUntil 防止无限死循环
--
-- 运行：luajit tools/gmod-test/pure/37_debot_open_door_avoidance.lua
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
TEAM_HUMAN = 4
MASK_SOLID = 1
MASK_PLAYERSOLID = 2
MOVETYPE_LADDER = 9

local VecMT = {}
VecMT.__index = VecMT
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT)
end
function VecMT:__add(o) return Vector(self.x + o.x, self.y + o.y, self.z + o.z) end
function VecMT:__sub(o) return Vector(self.x - o.x, self.y - o.y, self.z - o.z) end
function VecMT:__mul(s) return Vector(self.x * s, self.y * s, self.z * s) end
function VecMT:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VecMT:Length2DSqr() return self.x * self.x + self.y * self.y end
function VecMT:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function VecMT:Normalize()
	local l = math.sqrt(self:LengthSqr())
	if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
end
function VecMT:Angle()
	return Angle(0, math.deg(math.atan2(self.y, self.x)), 0)
end

local AngMT = {}
AngMT.__index = AngMT
function Angle(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, AngMT)
end
function AngMT:Forward()
	local rad = math.rad(self.y)
	return Vector(math.cos(rad), math.sin(rad), 0)
end
function AngMT:Right()
	local rad = math.rad(self.y - 90)
	return Vector(math.cos(rad), math.sin(rad), 0)
end

function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.AngleDifference(a, b)
	local d = (a - b) % 360
	if d > 180 then d = d - 360 end
	return d
end

local curTime = 50.0
function CurTime() return curTime end
hook = { Add = function() end }
timer = { Create = function() end, Remove = function() end, Simple = function() end }
concommand = { Add = function() end }
player = { GetAll = function() return {} end }

local mockTraceResult = { Hit = false }
util = {
	TraceLine = function() return mockTraceResult end,
	TraceHull = function() return mockTraceResult end,
}

D3bot = {
	BotHooksId = "D3bot",
	UseRecastNav = true,
	RecastSyncBarricades = true,
}

dofile(D3DIR .. "/sv_recast_bridge.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")

-- ============================================================================
-- 1. RecastNav.SyncOpenDoorObstacles
-- ============================================================================
do
	local added, removed = {}, {}
	D3bot.RecastNav.SetModuleForTesting({
		IsReady = function() return true end,
		FindPath = function() return {} end,
		AddObstacle = function(id, cx, cy, cz, hx, hy, hz, yaw)
			added[id] = { cx = cx, cy = cy, cz = cz, hx = hx, hy = hy, hz = hz, yaw = yaw }
		end,
		RemoveObstacle = function(id)
			removed[id] = true
			added[id] = nil
		end,
	})

	local openDoor = {
		_valid = true,
		_state = 2,
		_nailed = false,
		EntIndex = function() return 154 end,
		GetClass = function() return "prop_door_rotating" end,
		GetInternalVariable = function(self, k) return k == "m_eDoorState" and self._state or nil end,
		IsNailed = function(self) return self._nailed end,
		GetPos = function() return Vector(436, 62, 82) end,
		OBBCenter = function() return Vector(0, 23, 0) end,
		OBBMins = function() return Vector(-6, -1.25, -54.25) end,
		OBBMaxs = function() return Vector(6, 47.25, 54.25) end,
		LocalToWorld = function() return Vector(413, 62, 82) end,
		GetAngles = function() return Angle(0, 90, 0) end,
	}

	D3bot.RecastNav.RefreshDoorCache({ openDoor })
	local n1 = D3bot.RecastNav.SyncOpenDoorObstacles()
	local obsId = (D3bot.RecastNav.DOOR_OBSTACLE_ID_OFFSET or 200000) + 154
	check(n1 == 1 and added[obsId] ~= nil and math.abs(added[obsId].cx - 407) < 0.1
		and math.abs(added[obsId].hy - 18.25) < 0.1 and added[obsId].hx <= 4 and added[obsId].yaw == 90,
		"OPENDOOR-1 敞开旋转门同步到 Recast OBB（门轴侧内缩 12u 防封门洞，外缘精准雕刻）")

	-- Opening mid-swing (state=1) must NOT carve the doorway prematurely
	openDoor._state = 1
	local nMid = D3bot.RecastNav.SyncOpenDoorObstacles()
	check(nMid == 0 and added[obsId] == nil,
		"OPENDOOR-2a 正在开启中（m_eDoorState=1）不提前雕刻，避免半开门封死门洞")

	-- Close door -> obstacle stays removed
	openDoor._state = 0
	local n2 = D3bot.RecastNav.SyncOpenDoorObstacles()
	check(n2 == 0 and added[obsId] == nil and removed[obsId] == true,
		"OPENDOOR-2b 门关闭（m_eDoorState=0）时保持无障碍，门洞可正常寻路")
end

-- ============================================================================
-- 2. TryInteractDoor + ApplyObstacleAvoidance on Open Door Leaf V-Pocket
-- ============================================================================
do
	local openDoor = {
		_valid = true,
		_health = 0,
		EntIndex = function() return 154 end,
		GetClass = function() return "prop_door_rotating" end,
		GetInternalVariable = function(_, k) return k == "m_eDoorState" and 2 or 1 end,
		IsNailed = function() return false end,
		GetPos = function() return Vector(436, 62, 82) end,
		OBBCenter = function() return Vector(0, 23, 0) end,
		LocalToWorld = function() return Vector(413, 62, 82) end, -- hinge->tip = (-23, 0, 0) => (-1, 0, 0)
		WorldSpaceCenter = function() return Vector(413, 62, 82) end,
		Health = function(self) return self._health end,
	}
	mockTraceResult = { Hit = true, Entity = openDoor, HitPos = Vector(428, 62, 82) }

	local bot = {
		_valid = true,
		GetPos = function() return Vector(425, 40, 30) end,
		EyePos = function() return Vector(425, 40, 86) end,
		EyeAngles = function() return Angle(0, 90, 0) end, -- facing +Y into the open door panel!
		GetAimVector = function() return Vector(0, 1, 0) end,
		GetMaxSpeed = function() return 220 end,
	}
	local mem = { Volatile = {}, Angs = Angle(0, 90, 0), PathSource = "Recast" }
	local actions = {}

	-- When NOT hindered, passing an open door does NOT press Use and does NOT claim facingDoor
	local fdFree = D3bot.Basics.TryInteractDoor(bot, mem, actions, Vector(0, 1, 0), false)
	check(fdFree == false and actions.Use == false and mem.Volatile.OpenDoorAvoidDir == nil,
		"OPENDOOR-3 顺畅经过敞开门时不按 E 也不拦截正常攻击")

	-- When hindered against the open door panel, computes hinge->tip escape direction (-1, 0, 0)
	curTime = 50.5
	actions = {}
	local fdStuck = D3bot.Basics.TryInteractDoor(bot, mem, actions, Vector(0, 1, 0), true)
	local tip = mem.Volatile.OpenDoorAvoidDir
	check(fdStuck == false and tip ~= nil and tip.x < -0.9 and math.abs(tip.y) < 0.1,
		"OPENDOOR-4 被敞开门板卡住时立即算出门轴→门外缘逃逸方向 (-1, 0, 0)")

	-- Bot is facing +Y (yaw=90), so Right is +X; to move toward -X (door outer tip), sideSpeed must be negative (MoveLeft)!
	local rec, fwd, side = D3bot.Basics.ApplyObstacleAvoidance(bot, mem, actions, true, nil, nil)
	check(rec == true and side < -150 and actions.MoveLeft == true,
		"OPENDOOR-5 ApplyObstacleAvoidance 立即驱动僵尸朝门外缘侧移脱出 V 型夹角")

	-- Still wedged after 1.7s on a solo low-ROI open door -> pulses IN_USE once to swing it & recomputes path
	curTime = 52.3
	actions = {}
	local fdEsc = D3bot.Basics.TryInteractDoor(bot, mem, actions, Vector(0, 1, 0), true)
	check(fdEsc == true and actions.Use == true and mem.ForceRecomputePath == true,
		"OPENDOOR-6 单个小僵尸低性价比卡死 >=1.6s 时优先推门 + 重算路径脱困")

	-- Recast path repeated sidestep failure triggers temporary RecastBypassUntil
	local mem2 = { Volatile = {}, PathSource = "Recast", HindranceSince = 40.0, SidestepCount = 3, SidestepUntil = 50.0 }
	D3bot.Basics.ApplyObstacleAvoidance(bot, mem2, {}, true, nil, nil)
	check((mem2.RecastBypassUntil or 0) > curTime,
		"OPENDOOR-7 Recast 路径连续 3 次侧移脱困失败后触发临时 RecastBypassUntil 防止死循环")
end

-- ============================================================================
-- 3. Automatic Door-Break Cost-Benefit (ROI) Evaluator
-- ============================================================================
do
	local function makeDoor(opts)
		opts = opts or {}
		return {
			_valid = true,
			Heal = opts.heal,
			TotalHeal = opts.totalHeal,
			Broken = opts.broken,
			GetClass = function() return opts.cls or "prop_door_rotating" end,
			BoundingRadius = function() return opts.br or 58 end,
			GetKeyValues = function() return { damagefilter = opts.invul and "invul" or "" } end,
			HasSpawnFlags = function(_, f) return opts.sf2048 and f == 2048 or false end,
			IsDoorLocked = function() return opts.locked == true end,
		}
	end
	local stdBot = { GetMaxHealth = function() return 200 end, GetZombieClassTable = function() return { Name = "Zombie", Boss = false } end }
	local bossBot = { GetMaxHealth = function() return 6000 end, GetZombieClassTable = function() return { Name = "The Tickle Monster", Boss = true } end }

	-- 1. Solo regular zombie brushing a full-HP door -> LOW ROI -> do NOT break
	local dFull = makeDoor({ heal = 2030, totalHeal = 2030 })
	local sb1, roi1 = D3bot.Basics.EvaluateDoorBreakValue(dFull, stdBot, 0.4, { nearby = 1, jammed = 1, extraDps = 0, committed = false })
	check(sb1 == false and roi1 < 1.0,
		"DOORROI-1 单个小僵尸蹭到满血敞开门性价比低（不浪费时间单拆）")

	-- 2. Crowd of 4 zombies jammed on the door -> HIGH ROI -> break it!
	local sb2, roi2 = D3bot.Basics.EvaluateDoorBreakValue(dFull, stdBot, 0.5, { nearby = 4, jammed = 4, extraDps = 105, committed = false })
	check(sb2 == true and roi2 >= 1.5,
		"DOORROI-2 大量僵尸（4只）卡在可破坏门处时性价比极高，直接集体拆门")

	-- 3. Boss snagged on a breakable door -> HIGH ROI -> smash it!
	local sb3, roi3 = D3bot.Basics.EvaluateDoorBreakValue(dFull, bossBot, 0.8, { nearby = 2, jammed = 1, extraDps = 35, committed = false })
	check(sb3 == true and roi3 >= 1.0,
		"DOORROI-3 Boss（高DPS）被可破坏门卡住时自动判定高性价比并拆门")

	-- 4. Half-damaged door with 2 zombies -> HIGH ROI -> finish it off!
	local dChipped = makeDoor({ heal = 800, totalHeal = 2000 })
	local sb4, roi4 = D3bot.Basics.EvaluateDoorBreakValue(dChipped, stdBot, 0.5, { nearby = 2, jammed = 2, extraDps = 35, committed = false })
	check(sb4 == true and roi4 >= 1.5,
		"DOORROI-4 残血门（40% HP）性价比高，自动顺手彻底拆掉")

	-- 5. Unbreakable doors (invul, spawnflag 2048 locked, giant func_door_rotating > 80) -> NEVER break
	local dInvul = makeDoor({ invul = true })
	local dLock2048 = makeDoor({ sf2048 = true, locked = true })
	local dGiant = makeDoor({ cls = "func_door_rotating", br = 120 })
	local sbInv = D3bot.Basics.EvaluateDoorBreakValue(dInvul, bossBot, 3.0, { nearby = 10, jammed = 10, extraDps = 500, committed = true })
	local sbLock = D3bot.Basics.EvaluateDoorBreakValue(dLock2048, bossBot, 3.0, { nearby = 10, jammed = 10, extraDps = 500, committed = true })
	local sbGiant = D3bot.Basics.EvaluateDoorBreakValue(dGiant, bossBot, 3.0, { nearby = 10, jammed = 10, extraDps = 500, committed = true })
	check(sbInv == false and sbLock == false and sbGiant == false,
		"DOORROI-5 不可破坏门（invul / spawnflag 2048 锁门 / 大半径旋转门）绝不浪费攻击")
end

print(string.format("\n37_debot_open_door_avoidance: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
