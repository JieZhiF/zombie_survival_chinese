-- ============================================================================
-- 34_debot_p3_recast_bridge.lua — DEbot Phase 3 原生 Recast/Detour 桥接回归测试
-- 覆盖：
--   1. P3-FALLBACK: 未安装二进制或 d3bot_recast_nav=0 时零报错无感回退 Phase 1 导航
--   2. P3-NATIVE: 加载真实 64 位 gmsv_zsnav_linux64.dll 异步烘焙 zs_snow.bsp 并主线程 Poll
--   3. P3-PATH: 无手工 D3botNav/SourceNav 的新地图上，D3bot_UpdatePath 自动经 Recast 寻路
--   4. P3-3DPROG: RecastNode 航点严格遵守 3D 垂直容差（同层推进，错层 120u 不误切点）
--   5. P3-OBB: SyncBarricadeObstacles 动态同步新增/静止去重/销毁移除路障 OBB
--
-- 运行：luajit tools/gmod-test/pure/34_debot_p3_recast_bridge.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local REPO = here .. "/../../.."
local D3DIR = REPO .. "/gamemodes/zombiesurvival/gamemode/d3bot"
local DLL_PATH = REPO .. "/native/gmsv_zsnav/build/gmsv_zsnav_linux64.dll"
local BSP_PATH = "/home/viola/gmod/serverfiles/garrysmod/maps/zs_snow.bsp"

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
MOVETYPE_WALK = 2
MOVETYPE_LADDER = 9

local curTime = 100.0
function CurTime() return curTime end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function math.Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local VecMT = {}
VecMT.__index = VecMT
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT) end
function VecMT:DistToSqr(b) local dx, dy, dz = self.x - b.x, self.y - b.y, self.z - b.z return dx * dx + dy * dy + dz * dz end
function VecMT:Distance(b) return math.sqrt(self:DistToSqr(b)) end

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	if name == "Vector" then return VecMT end
	return {}
end

hook = { Add = function() end }
timer = { Simple = function(_, fn) fn() end }
concommand = { Add = function() end }
file = { Exists = function() return false end, CreateDir = function() end }
physenv = { GetGravity = function() return Vector(0, 0, -600) end }
game = { GetMap = function() return "zs_snow" end }
GAMEMODE = { GetWave = function() return 1 end }

D3bot = {
	UsingSourceNav = false,
	UseRecastNav = true,
	RecastSyncBarricades = true,
	LinkBlacklistTTL = 25,
	IsNavMeshNodeBlocked = function() return false end,
	WorldCache = {
		_Barricades = {},
		GetBarricades = function() return D3bot.WorldCache._Barricades end,
	},
}

dofile(D3DIR .. "/sv_recast_bridge.lua")
dofile(D3DIR .. "/sv_navgraph.lua")
dofile(D3DIR .. "/sv_extend_player.lua")

local RN = D3bot.RecastNav
local NG = D3bot.NavGraph

local function makeBot(pos)
	local b = setmetatable({
		_valid = true,
		_pos = pos or Vector(0, 0, 0),
	}, PlayerMeta)
	function b:GetPos() return self._pos end
	function b:GetMoveType() return MOVETYPE_WALK end
	function b:GetActiveWeapon() return nil end
	function b:GetHull() return Vector(-16, -16, 0), Vector(16, 16, 72) end
	function b:GetModelScale() return 1 end
	function b:GetGravity() return 1 end
	function b:GetZombieClassTable() return { Hull = { Vector(-16, -16, 0), Vector(16, 16, 72) } } end
	b:D3bot_InitializeOrReset()
	return b
end

-- ============================================================================
-- 1. P3-FALLBACK: Missing Binary & Disabled ConVar Graceful Fallback
-- ============================================================================
do
	check(RN.TryLoadModule() == false, "P3-FALLBACK.1 未安装二进制时 TryLoadModule 静默返回 false 不抛错")
	check(NG.IsRecastReady() == false and NG.FindPosPath(Vector(0, 0, 0), Vector(100, 0, 0)) == nil,
		"P3-FALLBACK.2 未就绪时 NavGraph.FindPosPath 返回 nil 无感回退 Phase 1")
end

-- ============================================================================
-- 2. P3-OBB: Barricade OBB Sync Diffing (Zero Redundant Updates)
-- ============================================================================
do
	local addCalls, remCalls = 0, 0
	local mockMod = {
		IsReady = function() return true end,
		AddObstacle = function() addCalls = addCalls + 1; return true end,
		RemoveObstacle = function() remCalls = remCalls + 1; return true end,
		FindPath = function() return nil end,
	}
	RN.SetModuleForTesting(mockMod)
	RN._SyncedObstacles = {}

	local cade = {
		_valid = true,
		EntIndex = function() return 42 end,
		OBBCenter = function() return Vector(0, 0, 0) end,
		OBBMins = function() return Vector(-30, -8, -32) end,
		OBBMaxs = function() return Vector(30, 8, 32) end,
		LocalToWorld = function() return Vector(100, 200, 32) end,
		GetAngles = function() return { y = 45 } end,
	}
	D3bot.WorldCache._Barricades = { cade }
	RN.SyncBarricadeObstacles()
	RN.SyncBarricadeObstacles() -- stationary prop: must NOT re-add!
	check(addCalls == 1 and remCalls == 0, "P3-OBB.1 新增路障同步 1 次，静止路障二次扫描零重复重烘焙")

	D3bot.WorldCache._Barricades = {}
	RN.SyncBarricadeObstacles()
	check(remCalls == 1, "P3-OBB.2 路障被击破后自动调用 RemoveObstacle 清理 DetourTileCache")

	-- Editor BlockAll Volume -> negative-ID DetourTileCache obstacle sync
	local volAdds, volRems, lastVolId = 0, 0, 0
	mockMod.AddObstacle = function(id) volAdds = volAdds + 1; lastVolId = id; return true end
	mockMod.RemoveObstacle = function(id) volRems = volRems + 1; return true end
	local blockNode = {
		Id = 77,
		HasArea = true,
		PosX = 200, PosY = 300, PosZ = 0,
		Params = {
			Volume = "BlockAll",
			AreaXMin = 150, AreaXMax = 250,
			AreaYMin = 260, AreaYMax = 340,
			VolumeZMin = -16, VolumeZMax = 96,
		},
	}
	local fakeLiveMesh = { VolumeNodes = { [blockNode] = "BlockAll" } }
	D3bot.GetLiveMapNavMesh = function() return fakeLiveMesh end
	RN._SyncedBlockVolumes = {}
	local c1 = RN.SyncBlockVolumes()
	local c2 = RN.SyncBlockVolumes() -- unchanged -> zero duplicate AddObstacle calls
	check(c1 == 1 and c2 == 1 and volAdds == 1 and lastVolId == -77,
		"P3-OBB.3 编辑器 BlockAll 禁行框以负 ID 自动同步挖空 Recast 且静止零重复重烘")

	fakeLiveMesh.VolumeNodes = {}
	RN.SyncBlockVolumes()
	check(volRems == 1, "P3-OBB.4 删除 BlockAll 禁行框后自动恢复 Recast 瓦片")
	D3bot.GetLiveMapNavMesh = nil

	-- Disable toggle immediately suppresses IsActive
	D3bot.UseRecastNav = false
	check(NG.IsRecastReady() == false, "P3-OBB.5 d3bot_recast_nav=0 时立即关闭 Recast 切回 Phase 1")
	D3bot.UseRecastNav = true
	RN.SetModuleForTesting(nil)
end

-- ============================================================================
-- 3. P3-NATIVE + P3-PATH + P3-3DPROG: Real Compiled gmsv_zsnav_linux64.dll
-- ============================================================================
do
	local initFn = package.loadlib(DLL_PATH, "luaopen_zsnav")
	local bspFile = io.open(BSP_PATH, "rb")
	if bspFile then bspFile:close() end

	if initFn and bspFile then
		local mod = initFn()
		RN.SetModuleForTesting(mod)
		local cachePath = "/tmp/zs_snow_p3_test.dat"
		os.remove(cachePath)

		local queued = RN.LoadMapAsync("zs_snow", BSP_PATH, cachePath)
		local ev = nil
		for _ = 1, 5000000 do
			ev = RN.Poll()
			if ev then break end
		end
		check(queued and ev ~= nil and ev.type == "ready" and NG.IsRecastReady() == true,
			"P3-NATIVE.1 真实 64 位 gmsv_zsnav 后台线程完成 zs_snow.bsp 烘焙并经 Poll() 就绪")

		local pA = RN.FindNearestPoint(Vector(-50, 280, 20), 256, 256, 256)
		local pB = RN.FindNearestPoint(Vector(-10, 410, 20), 256, 256, 256)
		check(pA ~= nil and pB ~= nil, "P3-NATIVE.2 FindNearestPoint 在真实 BSP 网格上找到有效 3D 落点")

		-- Zero D3botNav / zero SourceNav: bot still computes valid 3D path via Recast!
		local bot = makeBot(pA)
		bot:D3bot_SetPosTgtOrNil(pB, 40)
		local okPath = bot:D3bot_UpdatePath()
		check(okPath == true and bot.D3bot_Mem.NodeOrNil ~= nil and bot.D3bot_Mem.NodeOrNil.Type == "recast_node",
			"P3-PATH.1 零手工导航网格的新地图上，D3bot_UpdatePath 经 RecastNav 无缝生成多态航点链")

		-- Verify 3D vertical tolerance on RecastNode waypoint progression
		local wp = RN.MakeWaypointNode(100, 200, 0, 1)
		local pBot = makeBot(Vector(105, 205, 120)) -- same XY, wrong floor (+120u Z)
		pBot.D3bot_Mem.NextNodeOrNil = wp
		pBot.D3bot_Mem.RemainingNodes = {}
		pBot:D3bot_UpdatePathProgress()
		check(pBot.D3bot_Mem.NextNodeOrNil == wp,
			"P3-3DPROG.1 RecastNode 航点在同 XY 错层 +120u 时拒绝误切点")

		pBot._pos = Vector(105, 205, 18) -- same floor within 52u vertical tolerance
		pBot:D3bot_UpdatePathProgress()
		check(pBot.D3bot_Mem.NextNodeOrNil == nil and pBot.D3bot_Mem.NodeOrNil == wp,
			"P3-3DPROG.2 RecastNode 航点在真实 3D 到达后正常推进")

		local dbgTris = RN.GetDebugTris(pA, 900, 320)
		check(type(dbgTris) == "table" and #dbgTris > 0 and #dbgTris[1] == 9,
			"P3-DRAW.1 GetDebugTris 从真实 Recast 网格导出 3D 三角面供客户端可视化（导出=" .. tostring(#dbgTris) .. "）")

		mod.Shutdown()
		os.remove(cachePath)
	else
		print("SKIP  P3-NATIVE (compiled dll or zs_snow.bsp unavailable in this environment)")
	end
end

print(string.format("\n34_debot_p3_recast_bridge: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
