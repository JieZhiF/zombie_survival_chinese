-- ============================================================================
-- 23_debot_ai_nav.lua — DEbot 核心 AI 与双轨导航纯逻辑单测（不依赖 GMod）
-- 覆盖：
--   1. 黑名单导航边 TTL 自动过期、回合清理与门/玩家不拉黑
--   2. 目标距离+价值加权分流、服务端 pl.ZSRescuing 救人者优先
--   3. 卡死分级脱困策略（普通僵尸换目标->自杀、关闭开关不自杀、Boss 拉回）
--   4. SourceNav 兼容：FlowField 反向 Dijkstra 走 GetIncomingConnections()、
--      稳定 Area ID NodeKey、SourceNav A* 数值 Cost 与能力校验、阻塞缓存
--   5. sv_navmesh_generate 转换器：单向落差、跳/蹲、梯子标注
--   6. ClassTraits：Death 不再误归 shade_throw
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/23_debot_ai_nav.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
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
NAV_MESH_CROUCH = 1
NAV_MESH_JUMP = 2
HUD_PRINTTALK = 3

local NOW = 100.0
function CurTime() return NOW end
function SysTime() return NOW end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false) end
function FindMetaTable(_) return nil end
function math.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
function math.Round(v)
	return math.floor(v + 0.5)
end
function PrintMessage() end

local VecMT = {}
VecMT.__index = VecMT
function VecMT:Distance(other)
	local dx = self.x - other.x
	local dy = self.y - other.y
	local dz = self.z - other.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end
function VecMT:DistToSqr(other)
	local dx = self.x - other.x
	local dy = self.y - other.y
	local dz = self.z - other.z
	return dx * dx + dy * dy + dz * dz
end
function VecMT.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function VecMT.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VecMT)
end

local HOOKS = {}
hook = {
	Add = function(ev, id, fn)
		HOOKS[ev] = HOOKS[ev] or {}
		HOOKS[ev][id] = fn
	end,
	Remove = function(ev, id)
		if HOOKS[ev] then HOOKS[ev][id] = nil end
	end,
	Run = function(ev, ...)
		if not HOOKS[ev] then return end
		for _, fn in pairs(HOOKS[ev]) do fn(...) end
	end,
}
timer = { Create = function() end, Remove = function() end, Simple = function(_, fn) fn() end }
concommand = { Add = function() end }
GAMEMODE = {
	GetWave = function() return 2 end,
	ZombieClasses = {
		[1] = { Index = 1, Name = "Shade", SWEP = "weapon_zs_shade", Health = 200, Speed = 180 },
		[2] = { Index = 2, Name = "Death", SWEP = "weapon_zs_deathscythe", Health = 900, Speed = 210, Boss = true },
	},
}
weapons = { GetStored = function() return nil end }

D3bot = {
	LinkBlacklistTTL = 25,
	Handlers = {},
	LinkMetadata = {},
	NodeMetadata = {},
}

-- 最小优先队列（与 azlib.NewSortedQueue 兼容）
function D3bot.NewSortedQueue(isHigherPriority)
	local items = {}
	local q = {}
	function q:Enqueue(item)
		for i = 1, #items do
			if items[i] == item then return end
		end
		items[#items + 1] = item
	end
	function q:Dequeue()
		if #items == 0 then return nil end
		local bestIdx = 1
		for i = 2, #items do
			if isHigherPriority(items[bestIdx], items[i]) then
				bestIdx = i
			end
		end
		return table.remove(items, bestIdx)
	end
	return q
end

local blockCheckCount = 0
function D3bot.IsNavMeshNodeBlocked(params, pos, wave)
	blockCheckCount = blockCheckCount + 1
	if params.BlockBeforeWave and wave < params.BlockBeforeWave then return true end
	if params.Condition == "Blocked" then return true end
	return false
end

-- 加载被测模块
dofile(D3DIR .. "/sv_navgraph.lua")
dofile(D3DIR .. "/sv_path.lua")
dofile(D3DIR .. "/sv_flowfield.lua")
dofile(D3DIR .. "/sv_zs_director.lua")
dofile(D3DIR .. "/sv_zs_classtraits.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/basics.lua")
dofile(D3DIR .. "/sv_zs_bot_handler/handlers/undead_fallback.lua")
dofile(D3DIR .. "/sv_navmesh_generate.lua")

-- ============================================================================
-- T1: 黑名单边 TTL 自动过期、回合清理与门/玩家不拉黑
-- ============================================================================
NOW = 100
D3bot.LinkBlacklistTTL = 20
local linkA = { Type = "link", Params = {} }
D3bot.BlacklistLink(linkA)
check(D3bot.IsLinkBlacklisted(linkA) == true, "T1.1 黑名单边写入后生效")

NOW = 119.5
check(D3bot.IsLinkBlacklisted(linkA) == true, "T1.2 未达 TTL 仍保持拉黑")

NOW = 120.5
check(D3bot.IsLinkBlacklisted(linkA) == false, "T1.3 超过 TTL 自动解封")
check(D3bot.BlacklistedLinks[linkA] == nil, "T1.4 过期条目已惰性清理")

local area1 = { GetID = function() return 101 end }
local area2 = { GetID = function() return 102 end }
D3bot.BlacklistAdjacency(area1, area2)
check(D3bot.IsAdjacencyBlacklisted(area1, area2) == true, "T1.5 SourceNav 邻接黑名单生效")
hook.Run("PreRestartRound")
check(D3bot.IsAdjacencyBlacklisted(area1, area2) == false, "T1.6 PreRestartRound 自动清空黑名单")

local doorEnt = { GetClass = function() return "prop_door_rotating" end, IsPlayer = function() return false end }
local playerEnt = { GetClass = function() return "player" end, IsPlayer = function() return true end }
local wallEnt = { GetClass = function() return "worldspawn" end, IsPlayer = function() return false end }
check(D3bot.Basics.IsDoorEntity(doorEnt) == true, "T1.7 门类实体识别正确")
check(D3bot.Basics.IsBreakableObstacle(doorEnt) == true, "T1.8 门类实体纳入可交互障碍，不会拉黑边")
check(D3bot.Basics.IsBreakableObstacle(playerEnt) == true, "T1.9 玩家实体不会拉黑边")
check(D3bot.Basics.IsBreakableObstacle(wallEnt) == false, "T1.10 不可破静物仍可判定为不可破")

-- ============================================================================
-- T2: 服务端 ZSDowned 救人者检测 & 目标距离+价值加权分流
-- ============================================================================
local downedPl = { _id = "downed", GetPos = function() return Vector(200, 0, 0) end }
local rescuerPl = { _id = "rescuer", ZSRescuing = downedPl, GetPos = function() return Vector(220, 0, 0) end }
local idleHuman = { _id = "idle", GetPos = function() return Vector(220, 0, 0) end }
check(D3bot.Director.IsRescuing(rescuerPl) == true, "T2.1 服务端 Director.IsRescuing 读取 pl.ZSRescuing 生效")
check(D3bot.Director.IsRescuing(idleHuman) == false, "T2.2 未救人玩家 IsRescuing 返回 false")

local UF = D3bot.Handlers.Undead_Fallback
local turret = { _id = "turret", GetClass = function() return "prop_gunturret" end, GetPos = function() return Vector(300, 0, 0) end }
local sigil = { _id = "sigil", GetClass = function() return "prop_obj_sigil" end, GetPos = function() return Vector(1200, 0, 0) end }

-- 构造确定性随机序列：先落入战术池（roll 0.1 * 100 < 25），炮塔权 73.3 vs 远距符印权 31.7（炮塔占 ~70%，roll 0.50 命中炮塔）
local seq1 = { 0.10, 0.50 }
local idx1 = 0
local pickedObj = UF.PickWeightedTarget(Vector(0, 0, 0), { idleHuman }, {}, { sigil }, { turret }, nil, 25, function()
	idx1 = idx1 + 1
	return seq1[idx1] or 0.5
end, D3bot.Director.IsRescuing)
check(pickedObj == turret, "T2.3 ObjectiveSplitPct 分流进入战术目标池并优先近距高价值炮塔")

-- 构造确定性随机序列：落入人类池（roll 0.50 * 100 >= 25），同距下救人者权重是普通人的 2.5 倍（占比 2.5/3.5 ≈ 0.714）
local seq2 = { 0.50, 0.60 }
local idx2 = 0
local pickedHuman = UF.PickWeightedTarget(Vector(0, 0, 0), { rescuerPl, idleHuman }, {}, { sigil }, { turret }, nil, 25, function()
	idx2 = idx2 + 1
	return seq2[idx2] or 0.5
end, D3bot.Director.IsRescuing)
check(pickedHuman == rescuerPl, "T2.4 人类池中正在救人者获得 2.5x 权重优势")

-- ============================================================================
-- T3: 卡死分级脱困策略
-- ============================================================================
check(UF.EvaluateStuckRecovery({
	now = 107, stuckSince = 100, lastDamage = 0, isBoss = false, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = false, stuckStage = 0,
}) == "retarget", "T3.1 普通僵尸卡死 >=6s 进入第 1 阶段 retarget")

check(UF.EvaluateStuckRecovery({
	now = 116, stuckSince = 100, lastDamage = 0, isBoss = false, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = false, stuckStage = 1,
}) == "suicide", "T3.2 普通僵尸卡死 >=15s 且未拆防线触发 suicide")

check(UF.EvaluateStuckRecovery({
	now = 116, stuckSince = 100, lastDamage = 0, isBoss = false, isBaby = false,
	suicideEnabled = false, suicideSec = 15, attackingBarricade = false, stuckStage = 1,
}) == "none", "T3.3 关闭 StuckSuicideEnabled 时普通僵尸不自杀")

check(UF.EvaluateStuckRecovery({
	now = 116, stuckSince = 100, lastDamage = 0, isBoss = false, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = true, stuckStage = 1,
}) == "none", "T3.4 正在持续拆防线时不误触发卡死自杀")

check(UF.EvaluateStuckRecovery({
	now = 132, stuckSince = 100, lastDamage = 0, isBoss = true, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = false, lastWarpAt = -999, stuckStage = 1,
}) == "warp", "T3.5 Boss 卡死 >=2x 超时不自杀而触发导航节点拉回 warp")

-- ============================================================================
-- T4: SourceNav 双轨兼容（FlowField 入边 + NodeKey + A* 能力/Cost/缓存）
-- ============================================================================
local function makeValveArea(id, pos, attrs)
	local open, closed = false, false
	local costSoFar, totalCost = math.huge, math.huge
	local adj, inc = {}, {}
	local meta = { Params = {} }
	local a = {}
	function a:GetID() return id end
	function a:GetCenter() return pos end
	function a:GetCorner(i)
		if i == 0 then return Vector(pos.x - 20, pos.y - 20, pos.z) end
		if i == 1 then return Vector(pos.x + 20, pos.y - 20, pos.z) end
		if i == 2 then return Vector(pos.x + 20, pos.y + 20, pos.z) end
		return Vector(pos.x - 20, pos.y + 20, pos.z)
	end
	function a:HasAttributes(flag) return attrs and attrs[flag] == true or false end
	function a:GetAdjacentAreas() return self._adj end
	function a:GetIncomingConnections() return self._inc end
	function a:GetMetaData() return meta end
	function a:SharesLink() return nil end
	function a:ClearSearchLists() open = false; closed = false; costSoFar = math.huge; totalCost = math.huge end
	function a:AddToOpenList() open = true end
	function a:UpdateOnOpenList() end
	function a:IsOpen() return open end
	function a:AddToClosedList() open = false; closed = true end
	function a:RemoveFromClosedList() closed = false end
	function a:IsClosed() return closed end
	function a:SetCostSoFar(c) costSoFar = c end
	function a:GetCostSoFar() return costSoFar end
	function a:SetTotalCost(c) totalCost = c end
	function a:GetTotalCost() return totalCost end
	a._adj = adj
	a._inc = inc
	a._meta = meta
	return a
end

-- 单向高台：highArea(z=200) -> lowArea(z=0)，反向不可达
local highArea = makeValveArea(1, Vector(0, 0, 200))
local lowArea = makeValveArea(2, Vector(100, 0, 0))
highArea._adj[1] = lowArea
lowArea._inc[1] = highArea

D3bot.UsingSourceNav = true
D3bot.FlowField.RebuildNow({ lowArea }, {})
-- 用不同 table 包装但相同 GetID() 模拟 GMod CNavArea userdata 包装差异
local highAreaWrapper = { GetID = function() return 1 end, GetCenter = function() return Vector(0, 0, 200) end }
local distFromHigh = D3bot.FlowField.GetDistToHuman(highAreaWrapper)
check(distFromHigh < math.huge and distFromHigh > 200, "T4.1 SourceNav FlowField 走 GetIncomingConnections 且按 GetID() 稳定命中")

-- 验证反方向（种子在高台，低台没有到高台的边）不可达
D3bot.FlowField.RebuildNow({ highArea }, {})
local distFromLow = D3bot.FlowField.GetDistToHuman(lowArea)
check(distFromLow == math.huge, "T4.2 单向高台低处无法逆向上跳，距离为 math.huge")

-- SourceNav A* 数值 Cost 与 MaxHeight 校验 & 阻塞缓存
local sStart = makeValveArea(10, Vector(0, 0, 0))
local sExpensive = makeValveArea(11, Vector(100, 0, 0))
local sCheap = makeValveArea(12, Vector(100, 120, 0))
local sGoal = makeValveArea(13, Vector(200, 0, 0))
sExpensive._meta.Params.Cost = 5000
sCheap._meta.Params.MaxHeight = 40
sStart._adj = { sExpensive, sCheap }
sExpensive._adj = { sGoal }
sCheap._adj = { sGoal }

local allValveById = { [10] = sStart, [11] = sExpensive, [12] = sCheap, [13] = sGoal }
navmesh = { GetNavAreaByID = function(id) return allValveById[id] end }
-- 给 sStart 补齐 A* 队列桩方法
local openList = {}
for _, a in pairs(allValveById) do
	function a:ClearSearchLists()
		openList = {}
		for _, x in pairs(allValveById) do
			x._o = false; x._c = false; x._g = math.huge; x._f = math.huge
		end
	end
	function a:AddToOpenList() self._o = true; openList[#openList + 1] = self end
	function a:IsOpen() return self._o == true end
	function a:IsOpenListEmpty() return #openList == 0 end
	function a:PopOpenList()
		local best = 1
		for i = 2, #openList do
			if (openList[i]._f or math.huge) < (openList[best]._f or math.huge) then best = i end
		end
		local x = table.remove(openList, best)
		if x then x._o = false end
		return x
	end
	function a:AddToClosedList() self._c = true end
	function a:RemoveFromClosedList() self._c = false end
	function a:IsClosed() return self._c == true end
	function a:SetCostSoFar(c) self._g = c end
	function a:GetCostSoFar() return self._g or math.huge end
	function a:SetTotalCost(c) self._f = c end
	function a:GetTotalCost() return self._f or math.huge end
end

local pathTall = D3bot.GetBestValveMeshPathOrNil(sStart, sGoal, nil, nil, { Walk = true, Height = 60, Jump = 70 })
check(pathTall ~= nil and pathTall[2]:GetID() == 11, "T4.3 SourceNav A* 校验 MaxHeight：高体型绕过矮口走 11")

local pathSmall = D3bot.GetBestValveMeshPathOrNil(sStart, sGoal, nil, nil, { Walk = true, Height = 36, Jump = 70 })
check(pathSmall ~= nil and pathSmall[2]:GetID() == 12, "T4.4 SourceNav A* 数值 Cost 生效：矮体型绕开 Cost=5000 走 12")

-- 阻塞缓存验证
sCheap._meta.Params.BlockBeforeWave = 5
blockCheckCount = 0
local _ = D3bot.GetBestValveMeshPathOrNil(sStart, sGoal, nil, nil, { Walk = true, Height = 36, Jump = 70 })
local _ = D3bot.GetBestValveMeshPathOrNil(sStart, sGoal, nil, nil, { Walk = true, Height = 36, Jump = 70 })
check(blockCheckCount == 1, "T4.5 SourceNav A* 复用 TTL 阻塞缓存（两次寻路仅判定 1 次）")

-- ============================================================================
-- T5: sv_navmesh_generate 转换器（单向落差、跳、蹲、梯子）
-- ============================================================================
local mockNodes = {}
local mockLinks = {}
local mockMesh = {}
function mockMesh:NewNode()
	local n = { Id = #mockNodes + 1, Params = {} }
	function n:SetParam(k, v) self.Params[k] = v end
	mockNodes[#mockNodes + 1] = n
	return n
end
function mockMesh:ForceGetLink(a, b)
	for i = 1, #mockLinks do
		local l = mockLinks[i]
		if (l.Nodes[1] == a and l.Nodes[2] == b) or (l.Nodes[1] == b and l.Nodes[2] == a) then
			return l
		end
	end
	local l = { Nodes = { a, b }, Params = {} }
	function l:SetParam(k, v) self.Params[k] = v end
	mockLinks[#mockLinks + 1] = l
	return l
end

local convHigh = makeValveArea(201, Vector(0, 0, 200))
local convLow = makeValveArea(202, Vector(100, 0, 0), { [NAV_MESH_CROUCH] = true })
local convStep = makeValveArea(203, Vector(100, 100, 40), { [NAV_MESH_JUMP] = true })
convHigh._adj = { convLow }
convLow._adj = { convStep }
convStep._adj = { convLow }
local mockLadder = { GetTopArea = function() return convHigh end, GetBottomArea = function() return convLow end }
function convLow:GetLadders() return { mockLadder } end

D3bot.ConvertNavAreasToMesh({ convHigh, convLow, convStep }, mockMesh, nil)
check(mockNodes[2].Params.Duck == "Always" and mockNodes[2].Params.MaxHeight == 40, "T5.1 转换器保留 NAV_MESH_CROUCH 蹲伏与高度标注")
check(mockNodes[3].Params.Jump == "Always", "T5.2 转换器保留 NAV_MESH_JUMP 跳跃标注")

local foundOneWay, foundJumpLink, foundLadder = false, false, false
for i = 1, #mockLinks do
	local l = mockLinks[i]
	if l.Params.Direction == "Forward" then foundOneWay = true end
	if l.Params.Jumping == "Needed" then foundJumpLink = true end
	if l.Params.Path == "Ladder" then foundLadder = true end
end
check(foundOneWay, "T5.3 转换器保留单向高台落差 Direction=Forward")
check(foundJumpLink, "T5.4 转换器保留向上跳跃边 Jumping=Needed")
check(foundLadder, "T5.5 转换器保留梯子连接 Path=Ladder")

-- ============================================================================
-- T6: ClassTraits — Death 不再误归 shade_throw
-- ============================================================================
D3bot.ClassTraits.Refresh()
local shadeInfo = D3bot.ClassTraits.GetClassInfo("Shade")
local deathInfo = D3bot.ClassTraits.GetClassInfo("Death")
check(shadeInfo and shadeInfo.Traits.shade_throw == true, "T6.1 Shade 保留 shade_throw")
check(deathInfo and deathInfo.Traits.shade_throw == nil and deathInfo.Traits.boss_special == true, "T6.2 Death 不含 shade_throw 且归为 boss_special")

print(string.format("\n23_debot_ai_nav: failures=%d", failures))
os.exit(failures == 0 and 0 or 1)
