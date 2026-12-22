-- ============================================================================
-- 36_debot_tracert_and_fakedead.lua — 僵尸全过程追踪 (d3bot_tracert) 与
-- 假死漫游保护 (D3bot.SetFakeDead) 纯逻辑单元测试
--
-- 覆盖：
--   1. D3bot.SetFakeDead 引用计数（navui_roam + tracert）、零 KillSilent、保持 Alive() == true
--   2. 假死保护钩子拦截伤害、脚步声、捡武器、世界交互
--   3. 2_mapnavmeshui_sv.lua 高级模式切漫游视角不调用 KillSilent，退出时无损恢复
--   4. D3bot.Tracert.PickBot（准星/EntIndex/名字/nearest/next/prev）
--   5. D3bot.Tracert.BuildBotSnapshot & DiffAndLogEvents（重生/换目标/切导航/切意图/锁路障/死亡）
--   6. D3bot.Tracert.ToggleBotSuicide（D3bot_TracertNoSuicide）与 RequestSelfKill（唯一人类二次确认）
--
-- 运行：luajit tools/gmod-test/pure/36_debot_tracert_and_fakedead.lua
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
TEAM_SURVIVOR = 4
OBS_MODE_NONE = 0
OBS_MODE_ROAMING = 6
MOVETYPE_WALK = 2
MOVETYPE_NOCLIP = 8
MOVETYPE_LADDER = 9
COLLISION_GROUP_PLAYER = 5
COLLISION_GROUP_IN_VEHICLE = 10
FL_NOTARGET = 65536
HUD_PRINTCONSOLE = 2
IN_ATTACK = 1
IN_ATTACK2 = 2048
IN_JUMP = 2
IN_RELOAD = 8192

local VecMT = {}
VecMT.__index = VecMT
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT)
end
function VecMT:__add(o) return Vector(self.x + o.x, self.y + o.y, self.z + o.z) end
function VecMT:__sub(o) return Vector(self.x - o.x, self.y - o.y, self.z - o.z) end
function VecMT:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function VecMT:Distance(o) return math.sqrt(self:DistToSqr(o)) end
vector_origin = Vector(0, 0, 0)

function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function math.Round(v) return math.floor(v + 0.5) end
function table.RemoveByValue(tbl, val)
	for i = 1, #tbl do
		if tbl[i] == val then
			table.remove(tbl, i)
			return i
		end
	end
end

local curTime = 100.0
function CurTime() return curTime end

local hooks = {}
hook = {
	Add = function(ev, id, fn)
		hooks[ev] = hooks[ev] or {}
		hooks[ev][id] = fn
	end,
}
timer = {
	Create = function() end,
	Remove = function() end,
	Simple = function(_, fn) if fn then fn() end end,
}

local netSentCount = 0
net = {
	Start = function() netSentCount = netSentCount + 1 end,
	WriteBool = function() end,
	WriteString = function() end,
	WriteInt = function() end,
	WriteUInt = function() end,
	WriteVector = function() end,
	WriteAngle = function() end,
	Send = function() end,
	Receive = function() end,
}

local concommands = {}
concommand = {
	Add = function(name, fn) concommands[name] = fn end,
}

local allPlayers = {}
local botPlayers = {}
player = {
	GetAll = function() return allPlayers end,
	GetBots = function() return botPlayers end,
}

D3bot = {
	BotHooksId = "D3bot",
	NetMsg = {
		NAVMESH_EDITOR_STATE = "D3bot NavMesh Editor State",
		TRACERT_STATE = "D3bot Tracert State",
		TRACERT_CMD = "D3bot Tracert Cmd",
		TRACERT_LIST = "D3bot Tracert List",
	},
	BanditDirector = {
		GetCurrentBucket = function() return "fortress_heavy" end,
		GetActiveArmName = function() return "siege_breach" end,
		GetUtilityMultipliers = function() return 0.95, 1.25 end,
	},
}

dofile(D3DIR .. "/sv_tracert.lua")

local function makeMockPlayer(opts)
	opts = opts or {}
	local p = {
		_valid = true,
		_entIdx = opts.entIdx or 1,
		_nick = opts.nick or "Admin",
		_team = opts.team or TEAM_HUMAN,
		_isBot = opts.isBot == true,
		_isAdmin = opts.isAdmin ~= false,
		_alive = opts.alive ~= false,
		_hp = opts.hp or 100,
		_maxHp = opts.maxHp or 100,
		_pos = opts.pos or Vector(0, 0, 0),
		_ang = opts.ang or Angle(0, 0, 0),
		_vel = opts.vel or Vector(0, 0, 0),
		_moveType = MOVETYPE_WALK,
		_colGroup = COLLISION_GROUP_PLAYER,
		_noDraw = false,
		_shadow = true,
		_viewModel = true,
		_notSolid = false,
		_god = false,
		_flags = {},
		_nwBools = {},
		_weapons = {},
		_className = opts.className or "Zombie",
		kills = 0,
		silentKills = 0,
		spawns = 0,
		spectates = 0,
		D3bot_Mem = opts.mem,
	}
	function p:EntIndex() return self._entIdx end
	function p:Nick() return self._nick end
	function p:IsPlayer() return true end
	function p:IsBot() return self._isBot end
	function p:IsAdmin() return self._isAdmin end
	function p:IsSuperAdmin() return self._isAdmin end
	function p:Team() return self._team end
	function p:Alive() return self._alive end
	function p:Health() return self._hp end
	function p:GetMaxHealth() return self._maxHp end
	function p:SetHealth(v) self._hp = v end
	function p:GetPos() return self._pos end
	function p:SetPos(v) self._pos = v end
	function p:EyePos() return self._pos + Vector(0, 0, 56) end
	function p:EyeAngles() return self._ang end
	function p:SetEyeAngles(a) self._ang = a end
	function p:GetVelocity() return self._vel end
	function p:SetVelocity(v) self._vel = v end
	function p:GetMoveType() return self._moveType end
	function p:SetMoveType(m) self._moveType = m end
	function p:GetCollisionGroup() return self._colGroup end
	function p:SetCollisionGroup(g) self._colGroup = g end
	function p:SetNoDraw(v) self._noDraw = v end
	function p:DrawShadow(v) self._shadow = v end
	function p:DrawViewModel(v) self._viewModel = v end
	function p:SetNotSolid(v) self._notSolid = v end
	function p:GodEnable() self._god = true end
	function p:GodDisable() self._god = false end
	function p:AddFlags(f) self._flags[f] = true end
	function p:RemoveFlags(f) self._flags[f] = nil end
	function p:IsFlagSet(f) return self._flags[f] == true end
	function p:SetNWBool(k, v) self._nwBools[k] = v end
	function p:GetNWBool(k, d) return self._nwBools[k] ~= nil and self._nwBools[k] or d end
	function p:GetWeapons() return self._weapons end
	function p:StripWeapons() self._weapons = {} end
	function p:Give(cls) self._weapons[#self._weapons + 1] = cls end
	function p:Kill() self.kills = self.kills + 1; self._alive = false end
	function p:KillSilent() self.silentKills = self.silentKills + 1; self._alive = false end
	function p:Spawn() self.spawns = self.spawns + 1; self._alive = true end
	function p:Spectate() self.spectates = self.spectates + 1 end
	function p:UnSpectate() end
	function p:GetZombieClassTable() return { Name = self._className } end
	function p:PrintMessage() end
	function p:ChatPrint() end
	return p
end

-- ============================================================================
-- 1. Shared Ref-Counted Fake-Dead State (Zero KillSilent, Alive preserved)
-- ============================================================================
do
	local admin = makeMockPlayer({ entIdx = 1, nick = "Viola", pos = Vector(100, 200, 32) })
	local ok = D3bot.SetFakeDead(admin, true, "navui_roam")
	check(ok and admin:Alive() and admin.silentKills == 0 and admin.kills == 0,
		"FAKEDEAD-1 启用假死漫游不调用 KillSilent 且保持 Alive() == true（不触发 ZS 结束）")
	check(admin.D3bot_FakeDead == true and admin._god == true and admin._noDraw == true
		and admin._notSolid == true and admin:IsFlagSet(FL_NOTARGET) and admin._moveType == MOVETYPE_NOCLIP,
		"FAKEDEAD-2 假死状态正确启用无敌/隐身/非实体/FL_NOTARGET/MOVETYPE_NOCLIP")

	-- Safety hooks block damage, footsteps, weapon pickup, world use
	local noDmg = hooks.PlayerShouldTakeDamage["D3bot_Tracert_FakeDeadNoDmg"](admin)
	local noEntDmg = hooks.EntityTakeDamage["D3bot_Tracert_DamageTrackAndGuard"](admin, nil)
	local noStep = hooks.PlayerFootstep["D3bot_Tracert_FakeDeadSilentStep"](admin)
	local noPick = hooks.PlayerCanPickupWeapon["D3bot_Tracert_FakeDeadNoPickup"](admin)
	local noUse = hooks.PlayerUse["D3bot_Tracert_FakeDeadNoUse"](admin)
	check(noDmg == false and noEntDmg == true and noStep == true and noPick == false and noUse == false,
		"FAKEDEAD-3 假死安全钩子拦截伤害、脚步声、拾取武器与交互")

	-- Reference counting across two systems (navui_roam + tracert)
	D3bot.SetFakeDead(admin, true, "tracert")
	D3bot.SetFakeDead(admin, false, "navui_roam")
	check(admin.D3bot_FakeDead == true,
		"FAKEDEAD-4 引用计数：退出 navui_roam 时 tracert 仍保持假死保护")

	admin:SetPos(Vector(999, 999, 500))
	D3bot.SetFakeDead(admin, false, "tracert", { restorePos = true })
	check(admin.D3bot_FakeDead == nil and admin._god == false and admin._noDraw == false
		and admin._notSolid == false and admin._moveType == MOVETYPE_WALK
		and not admin:IsFlagSet(FL_NOTARGET) and admin:GetPos().x == 100,
		"FAKEDEAD-5 全部退出后完整恢复物理/可见/无敌/非目标与原位置")
end

-- ============================================================================
-- 2. NavMesh Editor Advanced Mode Roam Integration (2_mapnavmeshui_sv.lua)
-- ============================================================================
do
	local dummyDraft = {
		NodeById = {}, ItemById = {},
		GetCursoredItemOrNil = function() return nil end,
		InvalidateCache = function() end,
	}
	D3bot.From = function() return { VsSet = function() return { R = {} } end } end
	D3bot.GetDraftMapNavMesh = function() return dummyDraft end
	D3bot.GetLiveMapNavMesh = function() return dummyDraft end
	D3bot.UploadMapNavMesh = function() end

	local initNavUi = dofile(D3DIR .. "/2_mapnavmeshui_sv.lua")
	initNavUi(D3bot)

	local admin = makeMockPlayer({ entIdx = 2, nick = "Mapper", pos = Vector(50, 60, 10) })
	D3bot.SetMapNavMeshUiSubscription(admin, "edit", true)
	check(admin:Alive() and admin.silentKills == 0 and admin.m_FakeDeadRoam == true and admin.D3bot_FakeDead == true,
		"NAVUI-1 高级模式/漫游视角使用假死漫游，零 KillSilent，不触发 ZS 死亡")

	admin:SetPos(Vector(300, 400, 200))
	D3bot.SetMapNavMeshUiSubscription(admin, "edit", false)
	check(admin:Alive() and admin.spawns == 0 and admin.D3bot_FakeDead == nil and admin:GetPos().x == 300,
		"NAVUI-2 漫游切回实体保留飞行位置、不调用 Spawn() 且解除假死状态")

	D3bot.SetMapNavMeshUiSubscription(admin, nil)
	check(admin:GetPos().x == 50 and admin.silentKills == 0,
		"NAVUI-3 退出编辑器无损还原编辑前位置")
end

-- ============================================================================
-- 3. Tracert Bot Selection (PickBot)
-- ============================================================================
do
	local z1 = makeMockPlayer({ entIdx = 10, nick = "AlphaZombie", team = TEAM_UNDEAD, isBot = true, pos = Vector(500, 0, 0), mem = {} })
	local z2 = makeMockPlayer({ entIdx = 12, nick = "BetaHunter", team = TEAM_UNDEAD, isBot = true, pos = Vector(120, 0, 0), mem = {} })
	local z3 = makeMockPlayer({ entIdx = 15, nick = "GammaBoss", team = TEAM_UNDEAD, isBot = true, pos = Vector(900, 0, 0), mem = {} })
	local bots = { z1, z2, z3 }

	check(D3bot.Tracert.PickBot(bots, "", nil, z3, Vector(0, 0, 0)) == z3,
		"PICK-1 准星对准僵尸时直接选中该僵尸")
	check(D3bot.Tracert.PickBot(bots, "12", nil, nil, Vector(0, 0, 0)) == z2,
		"PICK-2 按 EntIndex 精确选中僵尸")
	check(D3bot.Tracert.PickBot(bots, "gamma", nil, nil, Vector(0, 0, 0)) == z3,
		"PICK-3 按名字子串模糊选中僵尸")
	check(D3bot.Tracert.PickBot(bots, "nearest", nil, nil, Vector(0, 0, 0)) == z2,
		"PICK-4 nearest 选中距离最近存活僵尸")
	check(D3bot.Tracert.PickBot(bots, "next", z2) == z3 and D3bot.Tracert.PickBot(bots, "prev", z1) == z3,
		"PICK-5 next/prev 循环切换上下僵尸")
end

-- ============================================================================
-- 4. Tracert Snapshot, Full-Lifecycle Event Timeline & Optional Suicide Controls
-- ============================================================================
do
	local admin = makeMockPlayer({ entIdx = 1, nick = "Viola", team = TEAM_HUMAN, pos = Vector(0, 0, 0) })
	local humanTarget = makeMockPlayer({ entIdx = 3, nick = "Survivor1", team = TEAM_HUMAN, pos = Vector(400, 0, 0) })
	local cadeEnt = {
		_valid = true,
		EntIndex = function() return 88 end,
		GetClass = function() return "prop_physics" end,
		GetPos = function() return Vector(250, 0, 20) end,
	}
	local mem = {
		PathSource = "Recast",
		LastPathComputeMs = 0.04,
		LastPathComputeTime = 100.0,
		UtilityIntent = "hunt_human",
		UtilityScore = 0.78,
		HTNPlan = { name = "flank_assault", step = "route_flank" },
		TgtOrNil = humanTarget,
		NextNodeOrNil = { Type = "recast_node", Pos = Vector(100, 0, 0) },
		RemainingNodes = { { Type = "recast_node", Pos = Vector(250, 0, 0) } },
		CanSeeTargetCache = { Result = false },
		CanWalkDirectlyCache = { Result = false },
		Volatile = {},
	}
	local zbot = makeMockPlayer({
		entIdx = 20, nick = "FastBot", team = TEAM_UNDEAD, isBot = true,
		className = "Fast Zombie", hp = 180, maxHp = 180, pos = Vector(10, 0, 0),
		vel = Vector(240, 0, 0), mem = mem,
	})
	allPlayers = { admin, zbot }
	botPlayers = { zbot }

	local started = D3bot.Tracert.Start(admin, zbot, "3p")
	check(started and admin.D3bot_FakeDead == true and admin:Alive() and admin.silentKills == 0,
		"TRACE-1 启动追踪自动进入假死保护且不杀死管理员")

	local sess = D3bot.Tracert._Sessions[admin]
	check(sess ~= nil and #sess.events >= 2 and sess.lastSnap.navEngine == "Recast 3D",
		"TRACE-2 初始快照记录 Recast 3D 与起始事件")

	-- Simulate full lifecycle transitions: intent change, barricade lock, fallback nav, death, respawn
	curTime = 103.5
	mem.UtilityIntent = "breach_barricade"
	mem.UtilityScore = 0.89
	mem.PathSource = "D3botNav"
	mem.LastPathComputeTime = 103.5
	mem.BarricadeAttackEntity = cadeEnt
	mem.BarricadeLockUntil = 110.0
	local snap2 = D3bot.Tracert.BuildBotSnapshot(zbot, curTime)
	D3bot.Tracert.DiffAndLogEvents(sess, snap2, curTime)

	local sawRoute, sawIntent, sawObst = false, false, false
	for _, ev in ipairs(sess.events) do
		if ev.tag == "ROUTE" and ev.text:find("D3botNav", 1, true) then sawRoute = true end
		if ev.tag == "INTENT" and ev.text:find("breach_barricade", 1, true) then sawIntent = true end
		if ev.tag == "OBST" and ev.text:find("prop_physics#88", 1, true) then sawObst = true end
	end
	check(sawRoute and sawIntent and sawObst,
		"TRACE-3 时间线完整捕获 导航切换(Recast->D3botNav)、意图切换与路障锁定")

	-- Toggle bot no-suicide flag
	local allow = D3bot.Tracert.ToggleBotSuicide(admin, false)
	check(allow == false and zbot.D3bot_TracertNoSuicide == true,
		"TRACE-4 禁自杀开关正确设置 D3bot_TracertNoSuicide")

	-- Kill bot while keeping trace locked across death & respawn
	D3bot.Tracert.KillTracedBot(admin)
	check(zbot.kills == 1 and not zbot:Alive() and D3bot.Tracert._Sessions[admin] == sess,
		"TRACE-5 管理员可手动处死追踪僵尸并保持锁定观察其重生")

	-- Admin optional self-kill: sole alive human requires 2nd confirmation
	local killedFirst = D3bot.Tracert.RequestSelfKill(admin, false)
	check(killedFirst == false and admin:Alive() and admin.kills == 0,
		"TRACE-6 唯一存活人类首次点击自身自杀仅警告不误杀")

	local killedSecond = D3bot.Tracert.RequestSelfKill(admin, false)
	check(killedSecond == true and admin.kills == 1 and not admin:Alive() and admin.D3bot_FakeDead == nil,
		"TRACE-7 二次确认后正常解除假死保护并执行管理员自愿自杀")
end

print(string.format("\n36_debot_tracert_and_fakedead: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
