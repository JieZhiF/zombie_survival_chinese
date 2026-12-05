-- ============================================================================
-- 24_debot_naveditor.lua — DEbot NavMesh Editor Stage 1 Pure-LuaJIT Unit Tests
-- Covers:
--   T1. 30-step Undo/Redo stack (cap, restore nodes/links/params, redo reset)
--   T2. Save + timestamped auto-backup + 5-file rotation + manual Save/Publish split
--   T3. XY Grid Snap & Ground Snap (hit, miss, startSolid)
--   T4. Directional link creation (A-B & B-A orderings), flip, and CycleLinkDirection
--   T5. Multi-select batch translate (nodes + areas), batch set/unset param, batch delete + single Undo
--   T6. SuperAdmin permission guard & cursor hint validation
--
-- Run: luajit tools/gmod-test/pure/24_debot_naveditor.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local D3BOT_DIR = here .. "/../../../gamemodes/zombiesurvival/gamemode/d3bot/"

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then
		passed = passed + 1
		print("PASS  " .. msg)
	else
		failed = failed + 1
		print("FAIL  " .. msg)
	end
end

-- ---------------------------------------------------------------------------
-- Minimal GLua / GMod Mocks
-- ---------------------------------------------------------------------------
SERVER = true
CLIENT = false
MASK_SOLID_BRUSHONLY = 16395
IN_ATTACK = 1
IN_ATTACK2 = 2048
IN_RELOAD = 8192
IN_SPEED = 131072
IN_WALK = 262144
KEY_0, KEY_9 = 1, 10
KEY_Z, KEY_Y, KEY_S = 36, 35, 29
KEY_LCONTROL, KEY_RCONTROL = 83, 84
FL_NOTARGET = 65536
OBS_MODE_ROAMING = 6

local nowTime = 100
function CurTime() return nowTime end
function istable(x) return type(x) == "table" end
function isnumber(x) return type(x) == "number" end
function isstring(x) return type(x) == "string" end
function isfunction(x) return type(x) == "function" end
function IsValid(x) return type(x) == "table" and x._valid ~= false end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
function ColorAlpha(c, a) return Color(c.r, c.g, c.b, a) end
function MsgC(...) end
function AddCSLuaFile() end

function math.Round(num, idp)
	local mult = 10 ^ (idp or 0)
	return math.floor(num * mult + 0.5) / mult
end
function math.Clamp(val, lo, hi)
	if val < lo then return lo end
	if val > hi then return hi end
	return val
end

local VecMeta = {}
VecMeta.__index = VecMeta
function VecMeta:__add(o) return Vector(self.x + o.x, self.y + o.y, self.z + o.z) end
function VecMeta:__sub(o) return Vector(self.x - o.x, self.y - o.y, self.z - o.z) end
function VecMeta:__mul(s) return Vector(self.x * s, self.y * s, self.z * s) end
function VecMeta:__div(s) return Vector(self.x / s, self.y / s, self.z / s) end
function VecMeta:Unpack() return self.x, self.y, self.z end
function VecMeta:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0, X = x or 0, Y = y or 0, Z = z or 0 }, VecMeta)
end
function LerpVector(t, a, b)
	return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

function string.Explode(sep, str)
	local out = {}
	if not str or str == "" then return out end
	local i = 1
	while true do
		local s, e = str:find(sep, i, true)
		if not s then
			out[#out + 1] = str:sub(i)
			break
		end
		out[#out + 1] = str:sub(i, s - 1)
		i = e + 1
	end
	return out
end
function string.Split(str, sep) return string.Explode(sep, str) end
function string.StripExtension(str) return (str:gsub("%.[^%./\\]+$", "")) end
function string.EndsWith(str, suffix) return suffix == "" or str:sub(-#suffix) == suffix end
function string.GetFileFromFilename(str) return str:match("([^/\\]+)$") or str end
function string.GetPathFromFilename(str) return str:match("^(.*[/\\])") or "" end
function string.Implode(sep, tbl)
	local out = {}
	for _, v in ipairs(tbl) do out[#out + 1] = tostring(v) end
	return table.concat(out, sep)
end
function table.RemoveByValue(tbl, val)
	for i = #tbl, 1, -1 do
		if tbl[i] == val then table.remove(tbl, i) end
	end
end

-- Virtual DATA filesystem
local VFS = {}
file = {
	CreateDir = function() end,
	Exists = function(path, realm)
		if realm == "DATA" then return VFS[path] ~= nil end
		return false
	end,
	Read = function(path, realm)
		if realm == "DATA" then return VFS[path] end
		return nil
	end,
	Write = function(path, data)
		VFS[path] = data
	end,
	Delete = function(path)
		VFS[path] = nil
	end,
	Find = function(pattern, realm)
		if realm ~= "DATA" then return {} end
		local dir = pattern:match("^(.*)/[^/]+$") or ""
		local basePat = pattern:match("([^/]+)$") or pattern
		local luaPat = "^" .. basePat:gsub("([%.%+%-%^%$%(%)%[%]%%])", "%%%1"):gsub("%*", ".*") .. "$"
		local res = {}
		local prefix = dir ~= "" and (dir .. "/") or ""
		for p in pairs(VFS) do
			if p:sub(1, #prefix) == prefix then
				local fname = p:sub(#prefix + 1)
				if not fname:find("/", 1, true) and fname:match(luaPat) then
					res[#res + 1] = fname
				end
			end
		end
		return res
	end,
}

game = { GetMap = function() return "zs_test_editor" end }
util = {
	AddNetworkString = function() end,
	NetworkStringToID = function() return 0 end,
	Compress = function(s) return s end,
	Decompress = function(s) return s end,
}
net = {
	Start = function() end,
	WriteString = function() end,
	WriteBool = function() end,
	WriteUInt = function() end,
	WriteInt = function() end,
	WriteData = function() end,
	Send = function() end,
	Receive = function() end,
}
hook = { Add = function() end }
concommand = { Add = function() end }
timer = { Remove = function() end, Create = function() end }

function include(relPath)
	local clean = relPath:gsub("^d3bot/", "")
	return dofile(D3BOT_DIR .. clean)
end

-- Boot azlib + navmesh modules
local initAzlib = include("d3bot/azlib.lua")
initAzlib("D3bot", {
	"1_navmesh.lua",
	"1_navmesh_sv.lua",
	"2_mapnavmeshui_sv.lua",
}, "d3bot/")

local flowInvalidated = 0
D3bot.FlowField = { Invalidate = function() flowInvalidated = flowInvalidated + 1 end }
local blacklistsCleared = 0
D3bot.ClearBlacklists = function() blacklistsCleared = blacklistsCleared + 1 end

-- ---------------------------------------------------------------------------
-- T1: 30-Step Undo / Redo Stack
-- ---------------------------------------------------------------------------
do
	local draft = D3bot.GetDraftMapNavMesh()
	D3bot.ResetNavMeshHistory()
	-- Push 35 edits -> verify Undo stack capped at 30
	for i = 1, 35 do
		D3bot.PushNavMeshUndoSnapshot("add_" .. i)
		local n = draft:NewNode()
		n:SetParam("X", i * 10)
		n:SetParam("Y", 0)
		n:SetParam("Z", 0)
	end
	local summary = D3bot.GetNavMeshEditorSummary()
	check(summary.undoCount == 30, "T1.1 Undo stack capped at 30 steps (got " .. tostring(summary.undoCount) .. ")")
	check(summary.redoCount == 0, "T1.2 Redo stack empty after pushes")
	check(summary.draftNodes == 35, "T1.3 Draft has 35 nodes before undo")
	check(summary.dirty == true and summary.unpublished == true, "T1.4 Draft marked dirty & unpublished")

	-- Undo 2 steps -> should drop to 33 nodes, redoCount == 2
	local ok1, lbl1 = D3bot.UndoNavMeshDraft()
	local ok2, lbl2 = D3bot.UndoNavMeshDraft()
	local s2 = D3bot.GetNavMeshEditorSummary()
	check(ok1 and lbl1 == "add_35" and ok2 and lbl2 == "add_34", "T1.5 Undo pops labels in LIFO order")
	check(s2.draftNodes == 33 and s2.undoCount == 28 and s2.redoCount == 2, "T1.6 Undo restores exact Draft node count")

	-- Redo 1 step -> should go back to 34 nodes
	local okR, lblR = D3bot.RedoNavMeshDraft()
	local s3 = D3bot.GetNavMeshEditorSummary()
	check(okR and lblR == "add_34" and s3.draftNodes == 34 and s3.redoCount == 1, "T1.7 Redo re-applies snapshot")

	-- New edit clears Redo stack
	D3bot.PushNavMeshUndoSnapshot("branch_edit")
	local nNew = D3bot.GetDraftMapNavMesh():NewNode()
	nNew:SetParam("X", 999)
	local s4 = D3bot.GetNavMeshEditorSummary()
	check(s4.redoCount == 0 and s4.draftNodes == 35, "T1.8 New edit clears Redo stack")
end

-- ---------------------------------------------------------------------------
-- T2: Save + Timestamped Auto-Backup + 5-File Rotation + Manual Save/Publish Split
-- ---------------------------------------------------------------------------
do
	-- Reset clean navmesh with 2 nodes
	local fresh = D3bot.NewNavMesh()
	local n1 = fresh:NewNode()
	n1:SetParam("X", 100)
	n1:SetParam("Y", 200)
	n1:SetParam("Z", 0)
	D3bot.ReplaceDraftMapNavMesh(fresh)
	D3bot.PublishDraftToLive()
	flowInvalidated = 0
	blacklistsCleared = 0

	-- Mutate Draft (add node 2) and Save 7 times with distinct timestamps
	D3bot.PushNavMeshUndoSnapshot("add_n2")
	local n2 = D3bot.GetDraftMapNavMesh():NewNode()
	n2:SetParam("X", 300)
	n2:SetParam("Y", 200)
	n2:SetParam("Z", 0)

	-- First Save writes initial file (no backup yet since disk was empty)
	local okSave0, bak0 = D3bot.SaveMapNavMesh("20261205_140000")
	check(okSave0 and bak0 == nil, "T2.1 First save creates disk file with no prior backup")
	local sumAfterSave = D3bot.GetNavMeshEditorSummary()
	check(sumAfterSave.dirty == false, "T2.2 Save clears DraftDirty")
	check(sumAfterSave.unpublished == true, "T2.3 Save does NOT auto-publish (DraftUnpublished stays true)")
	check(sumAfterSave.liveNodes == 1 and sumAfterSave.draftNodes == 2, "T2.4 Live mesh untouched by Save (1 vs 2 nodes)")
	check(flowInvalidated == 0, "T2.5 FlowField not invalidated by Save alone")

	-- Save 7 more times -> should produce backups and prune to max 5
	for i = 1, 7 do
		local ts = string.format("20261205_14000%d", i)
		D3bot.SaveMapNavMesh(ts)
	end
	local allBaks = file.Find(D3bot.MapNavMeshBackupDir .. "zs_test_editor_*.txt", "DATA")
	local primaries = {}
	for _, f in ipairs(allBaks) do
		if not f:find("%.params%.txt$") then primaries[#primaries + 1] = f end
	end
	table.sort(primaries)
	check(#primaries == 5, "T2.6 Auto-backup rotation retains latest 5 backups (got " .. tostring(#primaries) .. ")")
	check(primaries[1] == "zs_test_editor_20261205_140003.txt" and primaries[5] == "zs_test_editor_20261205_140007.txt",
		"T2.7 Oldest backups (01, 02) pruned, newest (03..07) kept")

	-- Now manually Publish -> Live updates, FlowField & blacklists refresh, unpublished clears
	local okPub = D3bot.PublishDraftToLive()
	local sumAfterPub = D3bot.GetNavMeshEditorSummary()
	check(okPub and sumAfterPub.unpublished == false, "T2.8 PublishDraftToLive clears DraftUnpublished")
	check(sumAfterPub.liveNodes == 2, "T2.9 PublishDraftToLive clones Draft into Live (2 nodes)")
	check(flowInvalidated == 1 and blacklistsCleared == 1, "T2.10 Publish invalidates FlowField and clears blacklists")
end

-- ---------------------------------------------------------------------------
-- T3: XY Grid Snap & Ground Snap
-- ---------------------------------------------------------------------------
do
	local p0 = D3bot.ApplyNavGridSnap(Vector(13.44, -27.66, 5.26), 0)
	check(p0.x == 13.4 and p0.y == -27.7 and p0.z == 5.3, "T3.1 GridSnap=0 rounds to 0.1")

	local p16 = D3bot.ApplyNavGridSnap(Vector(13.44, -27.66, 5.26), 16)
	check(p16.x == 16 and p16.y == -32 and p16.z == 5.3, "T3.2 GridSnap=16 snaps XY to multiples of 16")

	local p32 = D3bot.ApplyNavGridSnap(Vector(50, 15, 10), 32)
	check(p32.x == 64 and p32.y == 0 and p32.z == 10, "T3.3 GridSnap=32 snaps XY to multiples of 32")

	local gHit = D3bot.SnapNavPosToGround(Vector(10, 20, 50), function()
		return { Hit = true, StartSolid = false, HitPos = Vector(10, 20, 12.34) }
	end)
	check(gHit.z == 12.3, "T3.4 GroundSnap lowers Z to hit floor")

	local gMiss = D3bot.SnapNavPosToGround(Vector(10, 20, 50), function()
		return { Hit = false, StartSolid = false }
	end)
	check(gMiss.z == 50, "T3.5 GroundSnap preserves Z on miss")

	local gSolid = D3bot.SnapNavPosToGround(Vector(10, 20, 50), function()
		return { Hit = true, StartSolid = true, HitPos = Vector(10, 20, 0) }
	end)
	check(gSolid.z == 50, "T3.6 GroundSnap ignores StartSolid hits")
end

-- ---------------------------------------------------------------------------
-- T4: Directional Link Creation (Both Orderings), Flip & CycleLinkDirection
-- ---------------------------------------------------------------------------
do
	local m = D3bot.NewNavMesh()
	local a = m:NewNode()
	local b = m:NewNode()
	-- Create link A -> B (Nodes[1] == a)
	local l1 = D3bot.SetDirectionalLink(m, a, b, true)
	check(l1 and l1.Params.Direction == "Forward", "T4.1 SetDirectionalLink(A,B) sets Direction=Forward when Nodes[1]==A")

	-- Repeat A -> B with flipIfMatching=true -> flips to Backward
	D3bot.SetDirectionalLink(m, a, b, true)
	check(l1.Params.Direction == "Backward", "T4.2 Repeating SetDirectionalLink(A,B) flips to Backward")

	-- Call B -> A on existing link where Nodes[1]==A: forwardDir for B->A is Backward, so flipIfMatching flips to Forward!
	D3bot.SetDirectionalLink(m, b, a, false)
	check(l1.Params.Direction == "Backward", "T4.3 SetDirectionalLink(B,A,false) sets Direction=Backward when Nodes[1]==A")

	-- CycleLinkDirection: Backward -> nil -> Forward -> Backward
	local c1 = D3bot.CycleLinkDirection(l1)
	check(c1 == nil and l1.Params.Direction == nil, "T4.4 CycleLinkDirection Backward -> bidirectional (nil)")
	local c2 = D3bot.CycleLinkDirection(l1)
	check(c2 == "Forward" and l1.Params.Direction == "Forward", "T4.5 CycleLinkDirection nil -> Forward")
	local c3 = D3bot.CycleLinkDirection(l1)
	check(c3 == "Backward" and l1.Params.Direction == "Backward", "T4.6 CycleLinkDirection Forward -> Backward")
end

-- ---------------------------------------------------------------------------
-- T5: Multi-Select Batch Ops + Single-Step Undo Recovery
-- ---------------------------------------------------------------------------
do
	local m = D3bot.NewNavMesh()
	local n1 = m:NewNode()
	n1:SetParam("X", 10) n1:SetParam("Y", 20) n1:SetParam("Z", 0)
	n1:SetParam("AreaXMin", 0) n1:SetParam("AreaXMax", 20)
	n1:SetParam("AreaYMin", 10) n1:SetParam("AreaYMax", 30)
	local n2 = m:NewNode()
	n2:SetParam("X", 50) n2:SetParam("Y", 60) n2:SetParam("Z", 5)
	m:ForceGetLink(n1, n2)
	D3bot.ReplaceDraftMapNavMesh(m)
	D3bot.ResetNavMeshHistory()

	-- Batch translate
	D3bot.PushNavMeshUndoSnapshot("batch_move")
	local moved = D3bot.BatchTranslateNodes({ n1, n2 }, Vector(100, -10, 5))
	check(moved == 2 and n1.Pos.x == 110 and n1.Params.AreaXMin == 100 and n1.Params.AreaXMax == 120 and n2.Pos.z == 10,
		"T5.1 BatchTranslateNodes shifts node positions and Area bounds together")

	-- Batch set param
	D3bot.PushNavMeshUndoSnapshot("batch_param")
	D3bot.BatchSetNodeParam({ n1, n2 }, "Duck", "Always")
	check(n1.Params.Duck == "Always" and n2.Params.Duck == "Always", "T5.2 BatchSetNodeParam sets Duck=Always on all selected")

	-- Batch delete + single Undo restores both nodes and their link + params
	D3bot.PushNavMeshUndoSnapshot("batch_del")
	local deleted = D3bot.BatchDeleteNodes({ n1, n2 })
	local nodesAfterDel, linksAfterDel = D3bot.GetNavMeshCounts(D3bot.GetDraftMapNavMesh())
	check(deleted == 2 and nodesAfterDel == 0 and linksAfterDel == 0, "T5.3 BatchDeleteNodes removes all selected nodes & links")

	local okUndo = D3bot.UndoNavMeshDraft()
	local restored = D3bot.GetDraftMapNavMesh()
	local rn, rl = D3bot.GetNavMeshCounts(restored)
	check(okUndo and rn == 2 and rl == 1 and restored.NodeById[1].Params.Duck == "Always",
		"T5.4 Single Undo restores batch-deleted nodes, link, and Duck=Always param")
end

-- ---------------------------------------------------------------------------
-- T6: SuperAdmin Permission Guard & Cursor Hint Validation
-- ---------------------------------------------------------------------------
do
	local regularPl = { _valid = true, IsSuperAdmin = function() return false end }
	local superPl = { _valid = true, IsSuperAdmin = function() return true end }
	check(D3bot.CanEditNavMesh(regularPl) == false, "T6.1 Non-SuperAdmin rejected by CanEditNavMesh")
	check(D3bot.CanEditNavMesh(superPl) == true, "T6.2 SuperAdmin allowed by CanEditNavMesh")
	check(D3bot.CanEditNavMesh(nil) == true, "T6.3 Server console (nil) allowed by CanEditNavMesh")

	-- Cursor hint validation
	local draft = D3bot.GetDraftMapNavMesh()
	D3bot.SetEditorCursorHint(superPl, "1")
	local hinted = D3bot.GetEditorCursoredItemOrNil(superPl)
	check(hinted and hinted.Id == 1, "T6.4 Fresh valid cursor hint resolves exact Draft item #1")

	-- Invalid / non-existent ID falls back safely (no crash)
	D3bot.SetEditorCursorHint(superPl, "999999")
	superPl.GetInfoNum = function() return 0 end
	superPl.EyePos = function() return Vector(0, 0, 0) end
	superPl.EyeAngles = function() return { p = 0, y = 0, r = 0 } end
	math.AngleDifference = function(a, b) return math.abs(a - b) end
	VecMeta.Angle = function() return { p = 90, y = 90, r = 0 } end
	local fallbackItem = D3bot.GetEditorCursoredItemOrNil(superPl)
	check(fallbackItem == nil, "T6.5 Non-existent cursor hint ID safely falls back without error")
end

-- ---------------------------------------------------------------------------
-- T7: FlowField Next-Hop & GetDebugArrows
-- ---------------------------------------------------------------------------
do
	-- Load real NavGraph + FlowField modules
	D3bot.UsingSourceNav = false
	D3bot.IsEnabledCached = true
	D3bot.IsNavMeshNodeBlocked = function() return false end
	include("d3bot/sv_navgraph.lua")
	include("d3bot/sv_flowfield.lua")

	local gmMesh = D3bot.NewNavMesh()
	local n1 = gmMesh:NewNode() n1:SetParam("X", 0) n1:SetParam("Y", 0) n1:SetParam("Z", 0)
	local n2 = gmMesh:NewNode() n2:SetParam("X", 100) n2:SetParam("Y", 0) n2:SetParam("Z", 0)
	local n3 = gmMesh:NewNode() n3:SetParam("X", 200) n3:SetParam("Y", 0) n3:SetParam("Z", 0)
	local l12 = gmMesh:ForceGetLink(n1, n2)
	l12:SetParam("Direction", "Forward") -- 1 -> 2 only
	local l23 = gmMesh:ForceGetLink(n2, n3)
	l23:SetParam("Direction", "Forward") -- 2 -> 3 only

	D3bot.ReplaceDraftMapNavMesh(gmMesh)
	D3bot.PublishDraftToLive()

	local liveMesh = D3bot.GetLiveMapNavMesh()
	local ln1, ln2, ln3 = liveMesh.NodeById[1], liveMesh.NodeById[2], liveMesh.NodeById[3]
	D3bot.FlowField.RebuildNow({ ln3 }, {})

	local hop1 = D3bot.FlowField.GetNextHopToHuman(ln1)
	local hop2 = D3bot.FlowField.GetNextHopToHuman(ln2)
	local hop3 = D3bot.FlowField.GetNextHopToHuman(ln3)
	check(hop1 and hop1.Id == 2, "T7.1 FlowField.GetNextHopToHuman(node 1) == node 2")
	check(hop2 and hop2.Id == 3, "T7.2 FlowField.GetNextHopToHuman(node 2) == node 3")
	check(hop3 == nil, "T7.3 FlowField.GetNextHopToHuman(seed node 3) == nil")

	local arrows = D3bot.FlowField.GetDebugArrows(16)
	local arrowMap = {}
	for _, a in ipairs(arrows) do arrowMap[a.fromId] = a.toId end
	check(#arrows == 2 and arrowMap[1] == 2 and arrowMap[2] == 3,
		"T7.4 FlowField.GetDebugArrows returns exact {1->2, 2->3} edges")
end

-- ---------------------------------------------------------------------------
-- T8: BuildNavDebugOverlayPayload (FlowField + Active Blacklist + ZDF Heat)
-- ---------------------------------------------------------------------------
do
	local liveMesh = D3bot.GetLiveMapNavMesh()
	local ln1, ln2 = liveMesh.NodeById[1], liveMesh.NodeById[2]
	local link12 = liveMesh.LinkById["1-2"]
	local linkFakeExpired = { Id = "99-100", Type = "link" }

	D3bot.BlacklistedLinks = {
		[link12] = nowTime + 20,
		[linkFakeExpired] = nowTime - 5,
	}
	D3bot.IsLinkBlacklisted = function(lnk)
		local exp = D3bot.BlacklistedLinks[lnk]
		return exp ~= nil and exp > nowTime
	end
	D3bot.NodeMetadata = {
		[ln1] = { ZombieDeathFactor = 0.75 },
		[ln2] = { ZombieDeathFactor = 0.05 }, -- below 0.1 threshold
	}

	local payload = D3bot.BuildNavDebugOverlayPayload(true, true, true, 64)
	check(#payload.flowArrows == 2, "T8.1 Overlay payload includes 2 FlowField arrows")
	check(#payload.blacklistedLinkIds == 1 and payload.blacklistedLinkIds[1] == "1-2",
		"T8.2 Overlay payload includes active blacklisted link '1-2' and filters expired")
	check(#payload.deathHeat == 1 and payload.deathHeat[1].id == 1 and payload.deathHeat[1].zdf == 0.75,
		"T8.3 Overlay payload includes ZDF>0.1 node #1 and filters <=0.1 node #2")

	local emptyPayload = D3bot.BuildNavDebugOverlayPayload(false, false, false, 64)
	check(#emptyPayload.flowArrows == 0 and #emptyPayload.blacklistedLinkIds == 0 and #emptyPayload.deathHeat == 0,
		"T8.4 Overlay payload is empty when all 3 toggles are off")
end

-- ---------------------------------------------------------------------------
-- T9: 3D Semantic Style Classification & Priority Overrides
-- ---------------------------------------------------------------------------
do
	-- Load 2_mapnavmeshui_cl.lua directly onto D3bot
	local clInit = include("d3bot/2_mapnavmeshui_cl.lua")
	clInit(D3bot)

	local sLadder = D3bot.GetNavItemSemanticStyle({ Type = "link", Params = { Path = "Ladder" } })
	check(sLadder.tag == "梯子" and sLadder.color.b == 245, "T9.1 Path=Ladder classified as cyan 梯子")

	local sJump = D3bot.GetNavItemSemanticStyle({ Type = "link", Params = { Jumping = "Needed" } })
	check(sJump.tag == "跳跃/攀爬" and sJump.color.r == 185, "T9.2 Jumping=Needed classified as purple 跳跃/攀爬")

	local sDuck = D3bot.GetNavItemSemanticStyle({ Type = "node", Params = { MaxHeight = 40 } })
	check(sDuck.tag == "蹲伏" and sDuck.color.b == 255, "T9.3 MaxHeight<=48 node classified as blue 蹲伏")

	local sCond = D3bot.GetNavItemSemanticStyle({ Type = "node", Params = { Condition = "Blocked" } })
	check(sCond.tag == "条件封锁", "T9.4 Condition=Blocked classified as 条件封锁")

	local sCost = D3bot.GetNavItemSemanticStyle({ Type = "link", Params = { Cost = 500 } })
	check(sCost.tag == "高代价", "T9.5 Cost>0 link classified as 高代价")

	local sHaz = D3bot.GetNavItemSemanticStyle({ Type = "node", Params = { Wall = "Suicide" } })
	check(sHaz.tag == "危险/贴墙", "T9.6 Wall=Suicide node classified as 危险/贴墙")

	-- Priority overrides: selected > cursored > inPath > blacklisted > blocked > semantic
	local ladderItem = { Type = "link", Params = { Path = "Ladder" } }
	check(D3bot.GetNavItemSemanticStyle(ladderItem, { selected = true, cursored = true, blacklisted = true }).tag == "已选中",
		"T9.7 Selected overrides cursored/blacklisted/semantic")
	check(D3bot.GetNavItemSemanticStyle(ladderItem, { cursored = true, inPath = true }).tag == "准星",
		"T9.8 Cursored overrides inPath/semantic")
	check(D3bot.GetNavItemSemanticStyle(ladderItem, { blacklisted = true, blocked = true }).tag == "黑名单",
		"T9.9 Blacklisted overrides blocked/semantic")
end

-- ---------------------------------------------------------------------------
-- T10: NavValidator Topology Checks (Orphan, Dead-Ends, Spawn-Disconnected Island)
-- ---------------------------------------------------------------------------
do
	include("d3bot/sv_navmesh_validate.lua")

	local m = D3bot.NewNavMesh()
	-- Main component: 1 -> 2 (1 is dead_end_in, 2 is dead_end_out), plus 1 <-> 3 (seed on 3 makes 1 have in+out)
	local n1 = m:NewNode() n1:SetParam("X", 0) n1:SetParam("Y", 0) n1:SetParam("Z", 0)
	local n2 = m:NewNode() n2:SetParam("X", 100) n2:SetParam("Y", 0) n2:SetParam("Z", 0)
	local n3 = m:NewNode() n3:SetParam("X", -100) n3:SetParam("Y", 0) n3:SetParam("Z", 0)
	-- Link 1 -> 2 one-way (2 becomes dead_end_out)
	local l12 = m:ForceGetLink(n1, n2) l12:SetParam("Direction", "Forward")
	-- Link 3 -> 1 one-way (3 becomes dead_end_in)
	local l31 = m:ForceGetLink(n3, n1) l31:SetParam("Direction", "Forward")

	-- Orphan node #4 (0 links)
	local n4 = m:NewNode() n4:SetParam("X", 400) n4:SetParam("Y", 0) n4:SetParam("Z", 0)

	-- Disconnected island #5 <-> #6 (not reachable from seed #3)
	local n5 = m:NewNode() n5:SetParam("X", 600) n5:SetParam("Y", 0) n5:SetParam("Z", 0)
	local n6 = m:NewNode() n6:SetParam("X", 700) n6:SetParam("Y", 0) n6:SetParam("Z", 0)
	m:ForceGetLink(n5, n6)

	local rep = D3bot.NavValidator.Validate(m, { spawnSeeds = { n3 }, checkGeometry = false })
	local byCode = rep.counts.byCode
	check(byCode.orphan == 1, "T10.1 Detects exactly 1 orphan node (#4)")
	check(byCode.dead_end_out == 1, "T10.2 Detects 1 one-way dead-end-out node (#2)")
	check(byCode.dead_end_in == 1, "T10.3 Detects 1 one-way dead-end-in node (#3)")
	check(byCode.island == 2, "T10.4 Detects 2 island nodes (#5, #6) disconnected from spawn seed")
end

-- ---------------------------------------------------------------------------
-- T11: NavValidator Geometry, Link & Param Checks
-- ---------------------------------------------------------------------------
do
	local m = D3bot.NewNavMesh()
	-- Node 1: buried (StartSolid) + inverted Area
	local n1 = m:NewNode()
	n1:SetParam("X", 0) n1:SetParam("Y", 0) n1:SetParam("Z", 0)
	n1:SetParam("AreaXMin", 50) n1:SetParam("AreaXMax", 10)
	n1:SetParam("AreaYMin", 0) n1:SetParam("AreaYMax", 20)
	-- Node 2: floating (100u above floor) + unknown param + bad enum
	local n2 = m:NewNode()
	n2:SetParam("X", 100) n2:SetParam("Y", 0) n2:SetParam("Z", 100)
	n2:SetParam("UnknownKey", "abc")
	n2:SetParam("Duck", "BogusVal")
	-- Node 3: grounded normal node, steep unmarked link from 1 (dz=100) -> 2, and steep marked Ladder link 2 -> 3
	local n3 = m:NewNode()
	n3:SetParam("X", 100) n3:SetParam("Y", 0) n3:SetParam("Z", 220)
	m:ForceGetLink(n1, n2) -- unmarked dz=100 -> steep_or_long_link
	local lLadder = m:ForceGetLink(n2, n3)
	lLadder:SetParam("Path", "Ladder") -- marked Ladder -> allowed, also exempts n2/n3? Wait: n2 has ladder so let's add n4 for floating!
	local n4 = m:NewNode()
	n4:SetParam("X", 200) n4:SetParam("Y", 0) n4:SetParam("Z", 100)
	m:ForceGetLink(n1, n4) -- dz=100 unmarked

	local mockTrace = function(t)
		if t.start.x == 0 then
			return { Hit = true, StartSolid = true, HitPos = Vector(0, 0, 0) }
		elseif t.start.x == 200 then
			return { Hit = true, StartSolid = false, HitPos = Vector(200, 0, 10) } -- 90u drop -> floating
		end
		return { Hit = true, StartSolid = false, HitPos = Vector(t.start.x, t.start.y, t.start.z - 8) }
	end

	local rep = D3bot.NavValidator.Validate(m, { spawnSeeds = { n1 }, traceFn = mockTrace })
	local byCode = rep.counts.byCode
	check(byCode.buried == 1, "T11.1 Detects buried StartSolid node (#1)")
	check(byCode.floating == 1, "T11.2 Detects floating node (#4, 90u above ground) while exempting ladder node (#2)")
	check(byCode.degenerate_area == 1, "T11.3 Detects inverted AreaMin > AreaMax on #1")
	check(byCode.steep_or_long_link == 2, "T11.4 Detects 2 unmarked steep links while passing Path=Ladder link")
	check(byCode.invalid_param == 2, "T11.5 Detects unknown param key and invalid enum value")
end

-- ---------------------------------------------------------------------------
-- T12: Undoable Safe Auto-Fix (all_safe + Ctrl+Z restore)
-- ---------------------------------------------------------------------------
do
	local m = D3bot.NewNavMesh()
	local n1 = m:NewNode()
	n1:SetParam("X", 0) n1:SetParam("Y", 0) n1:SetParam("Z", 0)
	n1:SetParam("AreaXMin", 40) n1:SetParam("AreaXMax", 10)
	n1:SetParam("AreaYMin", 0) n1:SetParam("AreaYMax", 20)
	n1:SetParam("BadKey", "1")
	local n2 = m:NewNode()
	n2:SetParam("X", 80) n2:SetParam("Y", 0) n2:SetParam("Z", 0)
	m:ForceGetLink(n1, n2)
	local nOrphan = m:NewNode()
	nOrphan:SetParam("X", 300) nOrphan:SetParam("Y", 0) nOrphan:SetParam("Z", 0)

	D3bot.ReplaceDraftMapNavMesh(m)
	D3bot.ResetNavMeshHistory()
	D3bot.PushNavMeshUndoSnapshot("autofix_test")

	local stats = D3bot.NavValidator.AutoFix(D3bot.GetDraftMapNavMesh(), "all_safe")
	check(stats.removedOrphans == 1 and stats.fixedAreas == 1 and stats.cleanedParams == 1 and stats.totalChanged == 3,
		"T12.1 AutoFix('all_safe') removes 1 orphan, fixes 1 inverted area, cleans 1 invalid param")
	local draftAfter = D3bot.GetDraftMapNavMesh()
	local dn, dl = D3bot.GetNavMeshCounts(draftAfter)
	check(dn == 2 and dl == 1, "T12.2 Valid connected nodes & link preserved after AutoFix")
	check(draftAfter.NodeById[1].Params.AreaXMin == 10 and draftAfter.NodeById[1].Params.AreaXMax == 40,
		"T12.3 Inverted AreaXMin/AreaXMax swapped cleanly to valid bounds")
	check(draftAfter.NodeById[1].Params.BadKey == nil, "T12.4 Invalid param BadKey removed")

	-- Single Undo reverts all 3 AutoFix mutations cleanly!
	local okUndo = D3bot.UndoNavMeshDraft()
	local restored = D3bot.GetDraftMapNavMesh()
	local rn, rl = D3bot.GetNavMeshCounts(restored)
	check(okUndo and rn == 3 and rl == 1 and restored.NodeById[1].Params.BadKey == 1,
		"T12.5 Single Undo restores orphan node, original area, and params")
end

-- ---------------------------------------------------------------------------
-- T13: Bilingual Parameter Formatter (Concise ZH+EN vs Pure EN zero-Chinese)
-- ---------------------------------------------------------------------------
do
	CLIENT = true
	hook.Remove = function() end
	include("d3bot/cl_ui.lua")
	local NavUI = D3bot.NavUI

	local missingParam = {}
	for k in pairs(D3bot.Params.Correct) do
		local zh = NavUI.FormatParamKey(k, true)
		if not zh:find("[\128-\255]") then
			missingParam[#missingParam + 1] = k
		end
	end
	check(#missingParam == 0, "T13.1 All 25 D3bot.Params.Correct keys have concise Chinese glosses"
		.. (#missingParam > 0 and (" (missing: " .. table.concat(missingParam, ",") .. ")") or ""))

	local missingMap = {}
	for k in pairs(D3bot.NavmeshParams.Correct) do
		local zh = NavUI.FormatMapParamKey(k, true)
		if not zh:find("[\128-\255]") then
			missingMap[#missingMap + 1] = k
		end
	end
	check(#missingMap == 0, "T13.2 All 8 D3bot.NavmeshParams.Correct keys have concise Chinese glosses")

	local leakedEn = {}
	for k, vals in pairs(D3bot.Params.Correct) do
		if NavUI.FormatParamKey(k, false):find("[\128-\255]") then leakedEn[#leakedEn + 1] = k end
		for _, v in ipairs(vals) do
			if NavUI.FormatParamValue(k, v, false):find("[\128-\255]") then leakedEn[#leakedEn + 1] = k .. "=" .. v end
			if NavUI.FormatParamRow(k, v, false):find("[\128-\255]") then leakedEn[#leakedEn + 1] = "row:" .. k .. "=" .. v end
		end
	end
	for k in pairs(D3bot.NavmeshParams.Correct) do
		if NavUI.FormatMapParamKey(k, false):find("[\128-\255]") then leakedEn[#leakedEn + 1] = "map:" .. k end
	end
	check(#leakedEn == 0, "T13.3 English client mode outputs pure English with ZERO Chinese characters")
	check(NavUI.FormatParamKey("Direction", true) == "Direction · 单向通行"
		and NavUI.FormatParamValue("Direction", "Forward", true) == "Forward · 正向",
		"T13.4 Chinese mode formats Direction/Forward concisely")
	check(NavUI.FormatParamRow("Direction", "Forward", false) == "Direction = Forward",
		"T13.5 English mode FormatParamRow returns exact 'Direction = Forward'")

	-- Verify free-input vs enum classification and per-param hints
	check(NavUI.IsEnumParam("Direction") == true and NavUI.IsEnumParam("Path") == true,
		"T13.6 Direction & Path classified as enum params (dropdown only)")
	check(NavUI.IsEnumParam("Cost") == false and NavUI.IsEnumParam("BotMod") == false,
		"T13.7 Cost & BotMod classified as free-input params (text input + hint)")

	local missingHint, leakedHint = {}, {}
	for k, vals in pairs(D3bot.Params.Correct) do
		if #vals == 0 then
			local hz = NavUI.GetParamInputHint(k, true)
			local he = NavUI.GetParamInputHint(k, false)
			if not NavUI.ParamInputHints[k] or not hz:find("[\128-\255]") then missingHint[#missingHint + 1] = k end
			if he:find("[\128-\255]") then leakedHint[#leakedHint + 1] = k end
		end
	end
	for k in pairs(D3bot.NavmeshParams.Correct) do
		local hz = NavUI.GetMapParamInputHint(k, true)
		local he = NavUI.GetMapParamInputHint(k, false)
		if not NavUI.MapParamInputHints[k] or not hz:find("[\128-\255]") then missingHint[#missingHint + 1] = "map:" .. k end
		if he:find("[\128-\255]") then leakedHint[#leakedHint + 1] = "map:" .. k end
	end
	check(#missingHint == 0, "T13.8 All 8 free-input params & 8 map params have dedicated Chinese hints")
	check(#leakedHint == 0, "T13.9 All English input hints have ZERO Chinese characters")

	-- Verify +/- numeric strings (+2 / -1) work cleanly with SetParam("BotMod", ...)
	local tm = D3bot.NewNavMesh()
	local tn = tm:NewNode()
	tn:SetParam("BotMod", "+2")
	local vPlus = tn.Params.BotMod
	tn:SetParam("BotMod", "-1")
	local vMinus = tn.Params.BotMod
	check(vPlus == 2 and vMinus == -1, "T13.10 SetParam('BotMod', '+2'/'-1') parses signed numbers cleanly")
end

print(string.format("\n=== 24_debot_naveditor Summary: %d passed, %d failed ===", passed, failed))
os.exit(failed == 0 and 0 or 1)
