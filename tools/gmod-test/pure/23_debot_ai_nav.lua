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
	now = 116, stuckSince = 100, lastDamage = 114, isBoss = false, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = true, stuckStage = 1,
}) == "none", "T3.4 正在持续有效拆防线（4s 内有伤害）时不误触发卡死自杀")

check(UF.EvaluateStuckRecovery({
	now = 116, stuckSince = 100, lastDamage = 0, isBoss = false, isBaby = false,
	suicideEnabled = true, suicideSec = 15, attackingBarricade = true, stuckStage = 1,
}) == "suicide", "T3.4b 锁定不可达路障持续 >=15s 零伤害时正常触发卡死自杀脱困")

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

-- T4.2b: 真实 CNavLink Lua table 下 SourceNav FlowField 保留真实欧氏距离与 Params.Cost（防 istable(link) 边权坍缩为 1）
do
	local cLinkArea1 = makeValveArea(31, Vector(0, 0, 0))
	local cLinkArea2 = makeValveArea(32, Vector(300, 0, 0))
	cLinkArea2._meta.Params.Cost = 250
	local fakeCNavLink = {
		area_1 = cLinkArea1,
		area_2 = cLinkArea2,
		metaData = { Params = { Cost = 150 } },
		GetMetaData = function(self) return self.metaData end,
	}
	cLinkArea1.SharesLink = function(_, other) return other == cLinkArea2 and fakeCNavLink or nil end
	cLinkArea2.SharesLink = function(_, other) return other == cLinkArea1 and fakeCNavLink or nil end
	cLinkArea1._adj[1] = cLinkArea2
	cLinkArea2._inc[1] = cLinkArea1
	D3bot.FlowField.RebuildNow({ cLinkArea2 }, {})
	local distCNavLink = D3bot.FlowField.GetDistToHuman(cLinkArea1)
	check(math.abs(distCNavLink - 700) < 1e-3, "T4.2b SourceNav CNavLink 表下流场精确累加欧氏距离(300)+AreaCost(250)+LinkCost(150)=700")
end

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

-- ============================================================================
-- T7: 薄墙感知 GetNearestNodeOrNil + 竖梯攀爬/路径推进引擎级修复
-- ============================================================================
MOVETYPE_WALK = 2
MOVETYPE_LADDER = 9
MASK_SOLID_BRUSHONLY = 16395
D3bot.BotAngLerpFactor = 0.125
D3bot.BotAttackAngLerpFactor = 0.125
D3bot.BotAimPosVelocityOffshoot = 0
if not string.Explode then
	function string.Explode(sep, str)
		local out = {}
		if sep == "" then return { str } end
		local pos = 1
		while true do
			local s, e = string.find(str, sep, pos, true)
			if not s then
				out[#out + 1] = string.sub(str, pos)
				break
			end
			out[#out + 1] = string.sub(str, pos, s - 1)
			pos = e + 1
		end
		return out
	end
end

local AngMT = {}
AngMT.__index = AngMT
function Angle(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, AngMT)
end
angle_zero = Angle(0, 0, 0)
function LerpAngle(t, a, b)
	local p = (a.pitch or a.p or 0) + ((b.pitch or b.p or 0) - (a.pitch or a.p or 0)) * t
	local y = (a.yaw or a.y or 0) + ((b.yaw or b.y or 0) - (a.yaw or a.y or 0)) * t
	return Angle(p, y, 0)
end
function VecMT:Unpack() return self.x, self.y, self.z end
function VecMT:Length() return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
function VecMT:Length2D() return math.sqrt(self.x * self.x + self.y * self.y) end
function VecMT:Length2DSqr() return self.x * self.x + self.y * self.y end
function VecMT:Normalize()
	local l = self:Length()
	if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
end
function VecMT:Mul(s) self.x, self.y, self.z = self.x * s, self.y * s, self.z * s end
function VecMT:Rotate(ang)
	local rad = math.rad(ang.yaw or ang.y or 0)
	local c, s = math.cos(rad), math.sin(rad)
	local nx = self.x * c - self.y * s
	local ny = self.x * s + self.y * c
	self.x, self.y = nx, ny
end
function VecMT:Angle()
	local yaw = math.deg(math.atan2(self.y, self.x))
	local horiz = math.sqrt(self.x * self.x + self.y * self.y)
	local pitch = -math.deg(math.atan2(self.z, horiz))
	return Angle(pitch, yaw, 0)
end

local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function FindMetaTable(name)
	if name == "Player" then return PlayerMeta end
	return nil
end

local traceMode = "wall_x0"
util = {
	TraceLine = function(td)
		if traceMode == "wall_x0" then
			-- Thin solid wall at x = 0
			if (td.start.x < 0 and td.endpos.x > 0) or (td.start.x > 0 and td.endpos.x < 0) then
				return { Hit = true, Fraction = 0.4, StartSolid = false }
			end
			return { Hit = false, Fraction = 1.0, StartSolid = false }
		elseif traceMode == "floor_z96" then
			-- Thin floor/ceiling at z = 96
			if (td.start.z < 96 and td.endpos.z > 96) or (td.start.z > 96 and td.endpos.z < 96) then
				return { Hit = true, Fraction = 0.5, StartSolid = false }
			end
			return { Hit = false, Fraction = 1.0, StartSolid = false }
		elseif traceMode == "start_solid" then
			return { Hit = true, Fraction = 0, StartSolid = true }
		elseif traceMode == "all_blocked" then
			return { Hit = true, Fraction = 0.2, StartSolid = false }
		end
		return { Hit = false, Fraction = 1.0, StartSolid = false }
	end,
}

if not string.Split then function string.Split(str, sep) return string.Explode(sep, str) end end
if not string.StripExtension then function string.StripExtension(str) return (str:gsub("%.[^%./\\]+$", "")) end end
if not string.EndsWith then function string.EndsWith(str, suffix) return suffix == "" or str:sub(-#suffix) == suffix end end
if not string.GetFileFromFilename then function string.GetFileFromFilename(str) return str:match("([^/\\]+)$") or str end end
if not string.GetPathFromFilename then function string.GetPathFromFilename(str) return str:match("^(.*[/\\])") or "" end end
if not string.Implode then
	function string.Implode(sep, tbl)
		local out = {}
		for _, v in ipairs(tbl) do out[#out + 1] = tostring(v) end
		return table.concat(out, sep)
	end
end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
function ColorAlpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
function isnumber(x) return type(x) == "number" end
function isfunction(x) return type(x) == "function" end
function MsgC() end
function AddCSLuaFile() end
function include(relPath)
	local clean = relPath:gsub("^d3bot/", "")
	return dofile(D3DIR .. "/" .. clean)
end
dofile(D3DIR .. "/azlib.lua")("D3bot", { "1_navmesh.lua" }, "d3bot/")
dofile(D3DIR .. "/sv_extend_player.lua")

local function setNodePos(n, x, y, z)
	n:SetParam("X", x)
	n:SetParam("Y", y)
	n:SetParam("Z", z)
end

-- T7.1: Thin wall at x = 0 — GetNearestNodeOrNil skips closer cross-wall node A (-20) and picks same-side node B (+60)
local wallMesh = D3bot.NewNavMesh()
local nodeOtherSide = wallMesh:NewNode()
setNodePos(nodeOtherSide, -20, 0, 0)
local nodeSameSide = wallMesh:NewNode()
setNodePos(nodeSameSide, 60, 0, 0)

traceMode = "wall_x0"
local pickedSame = wallMesh:GetNearestNodeOrNil(Vector(10, 0, 0))
check(pickedSame == nodeSameSide, "T7.1 薄墙感知 GetNearestNodeOrNil 跳过跨墙更近节点并选同侧节点")

-- T7.2: StartSolid & all-blocked gracefully fall back to Euclidean nearest (never nil)
traceMode = "start_solid"
check(wallMesh:GetNearestNodeOrNil(Vector(10, 0, 0)) == nodeOtherSide, "T7.2 StartSolid 时优雅回退到欧氏最近节点")
traceMode = "all_blocked"
check(wallMesh:GetNearestNodeOrNil(Vector(10, 0, 0)) == nodeOtherSide, "T7.3 全部候选被遮挡时优雅回退不返回 nil")

-- T7.4: Thin ceiling at z = 96 — 1F player skips 2F node directly above (dist 110) and picks 1F node (dist 140)
local floorMesh = D3bot.NewNavMesh()
local node2F = floorMesh:NewNode()
setNodePos(node2F, 0, 0, 110)
local node1F = floorMesh:NewNode()
setNodePos(node1F, 140, 0, 0)
traceMode = "floor_z96"
check(floorMesh:GetNearestNodeOrNil(Vector(0, 0, 0)) == node1F, "T7.4 薄楼板感知跳过 2F 头顶节点并选 1F 同层节点")

-- Ensure D3bot.NavGraph uses D3botNav (non-SourceNav) for path progress tests
D3bot.UsingSourceNav = false
D3bot.GetLiveMapNavMesh = function() return wallMesh end

-- T7.5: D3bot_UpdatePathProgress blocks advancing through a thin wall (< 40u point node proximity)
local function makeNavBot(pos, moveType)
	local b = setmetatable({
		_pos = pos,
		_moveType = moveType or MOVETYPE_WALK,
		_vel = Vector(0, 0, 0),
		_canSee = false,
		D3bot_Mem = {
			Angs = Angle(0, 0, 0),
			AngsOffshoot = Angle(10, 10, 0),
			RemainingNodes = {},
		},
	}, PlayerMeta)
	function b:GetPos() return self._pos end
	function b:GetShootPos() return self._pos + Vector(0, 0, 64) end
	function b:GetMoveType() return self._moveType end
	function b:GetVelocity() return self._vel end
	function b:GetMaxSpeed() return 220 end
	function b:IsOnGround() return self._moveType ~= MOVETYPE_LADDER end
	function b:WaterLevel() return 0 end
	function b:Crouching() return false end
	function b:GetActiveWeapon() return nil end
	function b:GetHull() return Vector(-16, -16, 0), Vector(16, 16, 72) end
	function b:D3bot_CheckStuck() return false, false end
	function b:D3bot_CanSeeTargetCached() return self._canSee end
	return b
end

traceMode = "wall_x0"
local wallBot = makeNavBot(Vector(10, 0, 0), MOVETYPE_WALK)
wallBot.D3bot_Mem.NodeOrNil = nodeSameSide
wallBot.D3bot_Mem.NextNodeOrNil = nodeOtherSide
wallBot.D3bot_Mem.RemainingNodes = {}
wallBot:D3bot_UpdatePathProgress()
check(wallBot.D3bot_Mem.NextNodeOrNil == nodeOtherSide, "T7.5 D3bot_UpdatePathProgress 禁止隔薄墙穿点推进（30u < 40u）")

wallBot._pos = Vector(-10, 0, 0) -- Moved to same side of thin wall
wallBot:D3bot_UpdatePathProgress()
check(wallBot.D3bot_Mem.NodeOrNil == nodeOtherSide and wallBot.D3bot_Mem.NextNodeOrNil == nil, "T7.6 绕过薄墙到同侧后正常推进节点")

-- T7.7: Vertical ladder path progress uses tight 24u vertical limit (never pops 90u early!)
traceMode = "clear"
local ladderMesh = D3bot.NewNavMesh()
local ladBotNode = ladderMesh:NewNode()
setNodePos(ladBotNode, 0, 0, 0)
local ladTopNode = ladderMesh:NewNode()
setNodePos(ladTopNode, 0, 0, 180)
local ladPlatNode = ladderMesh:NewNode()
setNodePos(ladPlatNode, 60, 0, 180)
local ladLink = ladderMesh:ForceGetLink(ladBotNode, ladTopNode)
ladLink:SetParam("Path", "Ladder")
ladderMesh:ForceGetLink(ladTopNode, ladPlatNode)

local ladBot = makeNavBot(Vector(0, 0, 90), MOVETYPE_LADDER)
ladBot._vel = Vector(0, 0, 180) -- Pure vertical climb: Length2D() == 0, Length() == 180
ladBot.D3bot_Mem.NodeOrNil = ladBotNode
ladBot.D3bot_Mem.NextNodeOrNil = ladTopNode
ladBot.D3bot_Mem.RemainingNodes = { ladPlatNode }

ladBot:D3bot_UpdatePathProgress()
check(ladBot.D3bot_Mem.NextNodeOrNil == ladTopNode, "T7.7 竖梯半空（距梯顶 90u）不提前误判到达梯顶")

-- T7.8: Vertical ladder locomotion — no false hindrance, no IN_USE detach, pure forward + upward pitch
local okW, actsW, fwdW, sideW, _, angsW, _, _, hindranceW = D3bot.Basics.Walk(ladBot, ladTopNode.Pos, nil)
check(okW == true and hindranceW == false, "T7.8 竖梯纯垂直攀爬不误判 facesHindrance（按 3D 速度）")
check(not actsW.Use, "T7.9 竖梯攀爬中不误触发 IN_USE 强制脱梯")
check(actsW.MoveForward == true and fwdW > 0 and math.abs(sideW) < 0.01, "T7.10 竖梯攀爬保持纯向前推力且不横向滑落")
check(angsW.pitch <= -20, "T7.11 竖梯向上攀爬时俯仰角明确抬头（pitch <= -20）")

-- T7.12: WalkAttackAuto stays on ladder path even when human target is visible
ladBot._canSee = true
ladBot.D3bot_Mem.TgtOrNil = { _valid = true, GetPos = function() return Vector(200, 200, 0) end }
local okWA, actsWA, fwdWA = D3bot.Basics.WalkAttackAuto(ladBot)
check(okWA == true and actsWA.MoveForward == true and fwdWA > 0 and not actsWA.Attack, "T7.12 梯上看到人类也不打断爬梯去直追攻击")

-- T7.13: UpdateAngsOffshoot zeros offshoot on ladder link / MOVETYPE_LADDER
ladBot:D3bot_UpdateAngsOffshoot(15)
check(ladBot.D3bot_Mem.AngsOffshoot == angle_zero, "T7.13 梯子边与 MOVETYPE_LADDER 自动清零随机视角偏移")

-- T7.14: Reaching within 24u of ladder top advances to platform node
ladBot._pos = Vector(0, 0, 160)
ladBot:D3bot_UpdatePathProgress()
check(ladBot.D3bot_Mem.NodeOrNil == ladTopNode and ladBot.D3bot_Mem.NextNodeOrNil == ladPlatNode, "T7.14 爬至梯顶 24u 内正常推进到上岸平台节点")

print(string.format("\n23_debot_ai_nav: failures=%d", failures))
os.exit(failures == 0 and 0 or 1)
