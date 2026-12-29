--[[
    核心游戏模式（Batch B + F）安全与缺陷修复离线回归测试

    游戏内位置：无头本地单测，执行 `luajit tools/gmod-test/pure/43_security_core.lua`
    文件位置：
        本文件    tools/gmod-test/pure/43_security_core.lua
        覆盖模块  sh_serialization.lua, gmapex/sh_serialization.lua, mapeditor.lua,
                  sv_concommands.lua, shared.lua (GetBestAvailableZombieClass),
                  init.lua (CHANGECLASS/ZSFRIEND/NESTSPEC),
                  skillweb/{sv,cl}_skillweb.lua, ammoexpand/{server/sv,client/cl}_expand.lua,
                  sv_downed.lua, sv_weapon_customize.lua,
                  statistics/server/sv_statistics.lua, sck/cl_util.lua,
                  cl_recoil_handler.lua, player_movement/client/player_movement.lua
    区域：
        1 测试框架与公共桩        2 SRL 反序列化安全断言      3 sv_concommands 断言
        4 shared & init 网络断言  5 skillweb 位图往返断言     6 ammoexpand 16-bit 往返断言
        7 downed/customize/stats/sck/camera 余项断言
]]

local bit = require("bit")

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

local failures = 0
local passes = 0

local realPrint = print
local silentPrint = function() end

---@param cond boolean
---@param name string
local function check(cond, name)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. "\n")
	else
		passes = passes + 1
		realPrint("PASS  " .. name)
	end
end

local function readFile(path)
	local f = assert(io.open(path, "r"), "cannot open " .. path)
	local content = f:read("*a")
	f:close()
	return content
end

local function extractChunk(path, startPat, endPat)
	local src = readFile(path)
	local s = assert(src:find(startPat, 1, false), "start pattern not found in " .. path .. ": " .. startPat)
	local e = assert(src:find(endPat, s, false), "end pattern not found in " .. path .. ": " .. endPat)
	return src:sub(s, e + #endPat - 1)
end

local function extractFunction(path, sig)
	local src = readFile(path)
	local s = assert(src:find(sig, 1, true), "signature not found in " .. path .. ": " .. sig)
	local lineStart = src:sub(1, s):match("()[^\n]*$")
	local e = assert(src:find("\nend", s, true), "end not found in " .. path .. " for: " .. sig)
	return src:sub(lineStart, e + 3)
end

-- ============================================================================
-- 1. 公共 GMod API 最小桩（含真实 bit-width 截断的 net 缓冲区）
-- ============================================================================

local curTime = 100.0
function CurTime() return curTime end
function FrameTime() return _G.__frameTime or 0.016 end
function IsValid(x)
	if x == nil or x == false then return false end
	if type(x) == "table" then return x._valid ~= false end
	return true
end
function isstring(x) return type(x) == "string" end
function istable(x) return type(x) == "table" end
function isnumber(x) return type(x) == "number" end
function tonumbersafe(x) return tonumber(x) end
function math.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
function math.NormalizeAngle(a)
	a = (a + 180) % 360 - 180
	return a
end
function string.EndsWith(s, suf) return s:sub(-#suf) == suf end
function string.StartsWith(s, pre) return s:sub(1, #pre) == pre end
function string.Split(str, sep)
	local out = {}
	local start = 1
	while true do
		local idx = string.find(str, sep, start, true)
		if not idx then
			out[#out + 1] = str:sub(start)
			break
		end
		out[#out + 1] = str:sub(start, idx - 1)
		start = idx + #sep
	end
	return out
end
function string.Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function string.Replace(s, find, rep)
	local out, idx = {}, 1
	while true do
		local a, b = string.find(s, find, idx, true)
		if not a then
			out[#out + 1] = s:sub(idx)
			break
		end
		out[#out + 1] = s:sub(idx, a - 1)
		out[#out + 1] = rep
		idx = b + 1
	end
	return table.concat(out)
end
function table.IsSequential(t)
	local i = 1
	for _ in pairs(t) do
		if t[i] == nil then return false end
		i = i + 1
	end
	return true
end
function table.ToAssoc(t)
	local out = {}
	if type(t) == "table" then
		for _, v in pairs(t) do
			out[v] = true
		end
	end
	return out
end
function table.ToKeyValues(t)
	local out = {}
	if type(t) == "table" then
		for _, v in pairs(t) do
			out[#out + 1] = v
		end
	end
	return out
end
function table.Copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = table.Copy(v) end
	return out
end
function table.Count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end
function table.Add(dst, src)
	for _, v in ipairs(src) do dst[#dst + 1] = v end
	return dst
end
function table.RemoveByValue(t, val)
	for i, v in ipairs(t) do
		if v == val then
			table.remove(t, i)
			return i
		end
	end
end

local vecMT = {}
vecMT.__index = vecMT
function vecMT:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function Vector(x, y, z)
	return setmetatable({ __type = "Vector", x = x or 0, y = y or 0, z = z or 0 }, vecMT)
end

local angMT = {}
angMT.__index = angMT
function angMT.__sub(a, b) return Angle(a.p - b.p, a.y - b.y, a.r - b.r) end
function angMT:Normalize()
	self.p = math.NormalizeAngle(self.p)
	self.y = math.NormalizeAngle(self.y)
	self.r = math.NormalizeAngle(self.r)
end
function Angle(p, y, r)
	return setmetatable({ __type = "Angle", p = p or 0, y = y or 0, r = r or 0, pitch = p or 0, yaw = y or 0, roll = r or 0 }, angMT)
end

function CompileString(code, name)
	local fn, err = loadstring(code, name)
	return fn or err
end

function FindMetaTable(name)
	_G.__metas = _G.__metas or {}
	_G.__metas[name] = _G.__metas[name] or {}
	return _G.__metas[name]
end

local function makeNetBus()
	local receivers = {}
	local curName = nil
	local buf = {}
	local ridx = 1
	local sentLog = {}
	local readTableCalled = false
	local n = {}

	local function maskUInt(val, bits)
		val = math.floor(tonumber(val) or 0)
		if bits >= 32 then return val % 4294967296 end
		local mod = 2 ^ bits
		return val % mod
	end

	function n.Receive(msg, fn) receivers[msg] = fn end
	function n.GetReceiver(msg) return receivers[msg] end
	function n.Start(msg) curName = msg; buf = {}; ridx = 1 end
	function n.WriteBool(b) buf[#buf + 1] = { t = "bool", v = not not b } end
	function n.WriteString(s) buf[#buf + 1] = { t = "str", v = tostring(s or "") } end
	function n.WriteUInt(v, bits) buf[#buf + 1] = { t = "uint", bits = bits, v = maskUInt(v, bits) } end
	function n.WriteInt(v, bits) buf[#buf + 1] = { t = "int", bits = bits, v = v } end
	function n.WriteFloat(v) buf[#buf + 1] = { t = "float", v = v } end
	function n.WriteEntity(e) buf[#buf + 1] = { t = "ent", v = e } end
	function n.WriteTable(t) buf[#buf + 1] = { t = "table", v = t } end

	function n.ReadBool()
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "bool", "net.ReadBool mismatch")
		return it.v
	end
	function n.ReadString()
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "str", "net.ReadString mismatch")
		return it.v
	end
	function n.ReadUInt(bits)
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "uint" and it.bits == bits, "net.ReadUInt bit mismatch: got " .. tostring(it and it.bits) .. " expected " .. tostring(bits))
		return maskUInt(it.v, bits)
	end
	function n.ReadInt(bits)
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "int" and it.bits == bits, "net.ReadInt mismatch")
		return it.v
	end
	function n.ReadFloat()
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "float", "net.ReadFloat mismatch")
		return it.v
	end
	function n.ReadEntity()
		local it = buf[ridx]; ridx = ridx + 1
		assert(it and it.t == "ent", "net.ReadEntity mismatch")
		return it.v
	end
	function n.ReadTable()
		readTableCalled = true
		error("net.ReadTable must not be called")
	end

	function n.Send(target) sentLog[#sentLog + 1] = { msg = curName, target = target, buf = buf } end
	function n.Broadcast() sentLog[#sentLog + 1] = { msg = curName, target = "broadcast", buf = buf } end
	function n.SendToServer() sentLog[#sentLog + 1] = { msg = curName, target = "server", buf = buf } end
	function n.Deliver(sender)
		local fn = assert(receivers[curName], "no receiver for " .. tostring(curName))
		ridx = 1
		fn(#buf, sender)
	end
	function n.GetLog() return sentLog end
	function n.ClearLog() sentLog = {} end
	function n.WasReadTableCalled() return readTableCalled end
	return n
end

local commands = {}
concommand = {
	Add = function(name, fn) commands[name] = fn end,
	Run = function(pl, name, args)
		local fn = assert(commands[name], "no cmd " .. name)
		fn(pl, name, args or {})
	end,
}

local hooks = {}
hook = {
	Add = function(evt, id, fn)
		hooks[evt] = hooks[evt] or {}
		hooks[evt][id] = fn
	end,
	GetTable = function() return hooks end,
}

util = {
	AddNetworkString = function() end,
	JSONToTable = function(s) return nil end,
	TableToJSON = function() return "{}" end,
}

file = {
	CreateDir = function() end,
	Exists = function() return false end,
	Read = function() return nil end,
	Write = function() end,
	Delete = function() end,
	Find = function() return {}, {} end,
}

game = {
	GetMap = function() return "zs_test" end,
	SinglePlayer = function() return false end,
}

translate = {
	Get = function(k) return k end,
	ClientGet = function(_, k) return k end,
	ClientFormat = function(_, k, ...) return k end,
	Format = function(k, ...) return k end,
}

COLOR_RED = { r = 255, g = 0, b = 0 }
COLOR_GREEN = { r = 0, g = 255, b = 0 }
COLOR_CYAN = { r = 0, g = 255, b = 255 }
COLOR_YELLOW = { r = 255, g = 255, b = 0 }
COLOR_LIMEGREEN = { r = 0, g = 255, b = 0 }
color_white = { r = 255, g = 255, b = 255 }
HUD_PRINTTALK = 3
HUD_PRINTCONSOLE = 2
TEAM_HUMAN = 4
TEAM_UNDEAD = 3
INVCAT_TRINKETS = 2
STATTRACK_TYPE_WEAPON = 1
STATTRACK_TYPE_ZOMBIECLASS = 2
STATTRACK_TYPE_ROUND = 3
STATTRACK_TYPE_SKILL = 4
IN_DUCK = 4
IN_JUMP = 2
IN_ZOOM = 524288
NULL = { _valid = false, IsValid = function() return false end }

NET_MSG = {
	UI_SOUND = "zs_ui_sound",
	AMMOPICKUP = "zs_ammopickup",
	INVITEM = "zs_invitem",
	REMANTLECONF = "zs_remantleconf",
	COMMISSION = "zs_commission",
	AMMOGIVE = "zs_ammogive",
	AMMOGIVEN = "zs_ammogiven",
	MUTATIONS_TABLE = "zs_mutations_table",
	CHANGECLASS = "zs_changeclass",
	ZSFRIEND = "zs_zsfriend",
	ZSFRIENDADDED = "zs_zsfriendadded",
	NESTSPEC = "zs_nestspec",
	SKILL_IS_DESIRED = "zs_skill_is_desired",
	SKILLS_DESIRED = "zs_skills_desired",
	SKILLS_ALL_DESIRED = "zs_skills_all_desired",
	SKILL_SET_DESIRED = "zs_skill_set_desired",
	SKILL_IS_UNLOCKED = "zs_skill_is_unlocked",
	SKILLS_REMORT = "zs_skills_remort",
	SKILLS_RESET = "zs_skills_reset",
	SKILLS_REFUNDED = "zs_skills_refunded",
	SKILLS_NEXTRESET = "zs_skills_nextreset",
	SKILLS_NOTIFY = "zs_skills_notify",
	SKILLS_ACTIVE = "zs_skills_active",
	SKILLS_UNLOCKED = "zs_skills_unlocked",
	CUSAMMO = "zs_cusammo",
	CUSAMMO_REMOVEALL = "zs_cusammo_removeall",
	ZSRESCUE = "zs_rescue",
	WEAPON_CUSTOMIZE = "zs_weapon_customize",
}

local realPrint = print
local silentPrint = function() end

-- Load real ZSGuard middleware so sv_concommands / skillweb / init / mapeditor / sv_weapon_customize run through it
do
	SERVER = true
	CLIENT = false
	dofile(GMDIR .. "/sv_input_guard.lua")
end

-- ============================================================================
-- 2. sh_serialization.lua / gmapex/sh_serialization.lua / mapeditor.lua (纯 Lua 解析)
-- ============================================================================
do
	SERVER = true
	CLIENT = false
	GM = {}
	GAMEMODE = GM
	net = makeNetBus()

	local srlFiles = {
		{ label = "sh_serialization.lua", path = GMDIR .. "/sh_serialization.lua" },
		{ label = "gmapex/sh_serialization.lua", path = GMDIR .. "/gmapex/sh_serialization.lua" },
		{ label = "mapeditor.lua", path = GMDIR .. "/mapeditor.lua" },
	}

	local badPayloads = {
		{ name = "nil", val = nil },
		{ name = "empty", val = "" },
		{ name = "oversize>8MB", val = "SRL={" .. string.rep("1,", 4200000) .. "}" },
		{ name = "depth>64", val = "SRL=" .. string.rep("{", 66) .. string.rep("}", 66) },
		{ name = "while_true_bypass", val = "SRL={};(function() while true do end end)();x={}" },
		{ name = "string_rep_dos", val = "SRL={(\"a\"):rep(1e9)}" },
		{ name = "os_execute", val = "SRL={[1]=os.execute(\"id\")}" },
		{ name = "malformed_1..2", val = "SRL={1..2}" },
		{ name = "malformed_1abc", val = "SRL={1abc}" },
		{ name = "non_finite_1e999", val = "SRL={1e999}" },
		{ name = "comment", val = "SRL={--comment\n}" },
		{ name = "long_bracket_val", val = "SRL={[[str]]}" },
		{ name = "long_bracket_key", val = "SRL={[1]=[[str]]}" },
		{ name = "vector_call_chain", val = "SRL={Vector(1,2,3)()}" },
		{ name = "vector_2args", val = "SRL={Vector(1,2)}" },
		{ name = "bare_ident_key", val = "SRL={a=1}" },
		{ name = "trailing_garbage", val = "SRL={1} extra" },
		{ name = "nodes>200k", val = "SRL={" .. string.rep("1,", 200005) .. "}" },
	}

	-- Deep structural equivalence check for verifying pure parser vs Lua literal eval
	local function deepEq(a, b)
		if type(a) ~= type(b) then return false end
		if type(a) ~= "table" then return a == b end
		for k, v in pairs(a) do
			if not deepEq(v, b[k]) then return false end
		end
		for k in pairs(b) do
			if a[k] == nil then return false end
		end
		return true
	end

	-- Collect all 224 real SRL profile files in repo
	local realPaths = {}
	local p = io.popen("ls " .. GMDIR .. "/prepackagedmapprofiles/*.lua " .. GMDIR .. "/profiler_premade/*.lua 2>/dev/null")
	for path in p:lines() do
		local content = readFile(path)
		if content:sub(1, 3) == "SRL" then
			realPaths[#realPaths + 1] = { path = path, content = content }
		end
	end
	p:close()

	-- Poison CompileString/RunString/setfenv to guarantee pure parser NEVER invokes them
	local origCompile, origRun, origSetfenv = CompileString, RunString, setfenv
	CompileString = function() error("CompileString must never be called!") end
	RunString = function() error("RunString must never be called!") end
	setfenv = function() error("setfenv must never be called!") end

	print = silentPrint
	for _, spec in ipairs(srlFiles) do
		local rawSrc = readFile(spec.path)
		local codeOnly = rawSrc:gsub("%-%-[^\n]*", "")
		check(
			not codeOnly:find("CompileString", 1, true)
				and not codeOnly:find("RunString", 1, true)
				and not codeOnly:find("loadstring", 1, true)
				and not codeOnly:find("setfenv", 1, true),
			"SRL-PURE " .. spec.label .. " contains zero CompileString/RunString/loadstring/setfenv"
		)

		SRL_VER = nil
		Deserialize = nil
		Serialize = nil
		dofile(spec.path)

		local rt = Deserialize(Serialize({
			num = 1e-5,
			neg = -0,
			str = "a\"b\\c\nline",
			vec = Vector(1, -2.5, 3),
			ang = Angle(0, -89.9, -0),
			flag = true,
			off = false,
		}))
		check(
			type(rt) == "table" and rt.num == 1e-5 and rt.str == "a\"b\\c\nline"
				and rt.vec and rt.vec.x == 1 and rt.ang and rt.ang.y == -89.9
				and rt.flag == true and rt.off == false,
			"SRL-RT " .. spec.label .. " roundtrip valid data"
		)

		-- Grammar edges: trailing comma, nil value, escapes, .5 / 5. / 1.2e+3 / \065
		local edge = Deserialize("SRL={[1]=.5,[2]=5.,[3]=1.2e+3,[4]=nil,[5]=\"\\a\\b\\f\\n\\r\\t\\v\\\\\\\"\\'\\065\",[true]=true,[false]=false,}")
		check(
			edge[1] == 0.5 and edge[2] == 5 and edge[3] == 1200 and edge[4] == nil
				and edge[5] == "\a\b\f\n\r\t\v\\\"'A" and edge[true] == true and edge[false] == false,
			"SRL-EDGE " .. spec.label .. " parses trailing commas, nil, floats, scientific & escapes"
		)

		local allBlocked = true
		for _, bad in ipairs(badPayloads) do
			local ok, res = pcall(Deserialize, bad.val)
			if not ok or type(res) ~= "table" or next(res) ~= nil then
				allBlocked = false
				io.stderr:write("  [" .. spec.label .. "] leaked payload: " .. bad.name .. "\n")
			end
		end
		check(allBlocked, "SRL-SEC " .. spec.label .. " rejects all " .. #badPayloads .. " invalid/malicious payloads")

		-- Verify all real repo SRL files parse AND match reference Lua literal eval
		if spec.label == "sh_serialization.lua" then
			local eqOk, eqFail = 0, nil
			for _, rf in ipairs(realPaths) do
				local parsed = Deserialize(rf.content)
				local refFn = assert(loadstring(rf.content .. " return SRL"))
				local ref = refFn()
				if type(parsed) == "table" and deepEq(parsed, ref) then
					eqOk = eqOk + 1
				else
					eqFail = rf.path
					break
				end
			end
			check(eqOk == #realPaths and #realPaths >= 224,
				"SRL-224 " .. spec.label .. " matches reference eval on all " .. eqOk .. "/" .. #realPaths .. " real files" .. (eqFail and (" (fail: " .. eqFail .. ")") or ""))
		else
			local okCount = 0
			for _, rf in ipairs(realPaths) do
				local parsed = Deserialize(rf.content)
				if type(parsed) == "table" and next(parsed) ~= nil then
					okCount = okCount + 1
				end
			end
			check(okCount == #realPaths and #realPaths >= 224,
				"SRL-224 " .. spec.label .. " parses all " .. okCount .. "/" .. #realPaths .. " real files")
		end
	end
	CompileString, RunString, setfenv = origCompile, origRun, origSetfenv
	print = realPrint

	-- mapeditor_* rejects invalid sender
	local okME = true
	for _, cname in ipairs({
		"mapeditor_add", "mapeditor_addonme", "mapeditor_remove", "mapeditor_pickup",
		"mapeditor_nudgeup", "mapeditor_nudgeforward", "mapeditor_nudgeright",
		"mapeditor_rotateup", "mapeditor_rotateforward", "mapeditor_rotateright", "mapeditor_drop",
	}) do
		local ok = pcall(concommand.Run, NULL, cname, { "prop_physics" })
		if not ok then okME = false end
	end
	check(okME, "MAPED-1 all 11 mapeditor_* commands safely ignore invalid sender")
end

-- ============================================================================
-- 2b. sv_input_guard.lua (ZSGuard) + workshopfix.lua .lua filter
-- ============================================================================
do
	check(ZSGuard.ValidString("abc", 5) and not ZSGuard.ValidString("abcdef", 5) and not ZSGuard.ValidString(123, 5),
		"GUARD-1 ValidString enforces type and max length")
	check(ZSGuard.FiniteNumber(0 / 0) == nil and ZSGuard.FiniteNumber(math.huge) == nil and ZSGuard.FiniteNumber(99, 0, 10) == 10,
		"GUARD-2 FiniteNumber rejects NaN/Inf and clamps bounds")

	local gPl = { _valid = true, IsValid = function(s) return s._valid end, IsPlayer = function() return true end }
	curTime = 50.0
	check(ZSGuard.CanRun(gPl, "test:k", 0.5) == true and ZSGuard.CanRun(gPl, "test:k", 0.5) == false,
		"GUARD-3 CanRun enforces per-player cooldown")
	curTime = 50.6
	check(ZSGuard.CanRun(gPl, "test:k", 0.5) == true,
		"GUARD-4 CanRun allows call after cooldown expires")
	-- Simulate PlayerDisconnected hook cleanup
	local dcHook = hooks.PlayerDisconnected and hooks.PlayerDisconnected.ZSGuard_CleanupCooldowns
	check(dcHook ~= nil, "GUARD-5a registers PlayerDisconnected cleanup hook")
	dcHook(gPl)
	check(ZSGuard.CanRun(gPl, "test:k", 0.5) == true,
		"GUARD-5b PlayerDisconnected clears player cooldown bucket")

	-- Check workshopfix.lua filters .lua on single-file entity/effect/weapon loops
	local wfSrc = readFile(GMDIR .. "/workshopfix.lua")
	local _, count = wfSrc:gsub('string%.EndsWith%(string%.lower%(filename%), "%.lua"%)', "")
	check(count >= 3, "WORKSHOP-1 workshopfix.lua filters single-file entities/effects/weapons to .lua (skips AGENTS.md)")
end

-- ============================================================================
-- 3. sv_concommands.lua: zs_dismantle / zs_shitmap_teleport_off / zsdropweapon / throttle
-- ============================================================================
do
	commands = {}
	net = makeNetBus()
	SERVER = true
	CLIENT = false

	local firedEvents = {}
	local statCalls = 0
	local fakeTeleport = {
		_valid = true,
		Fire = function(_, input, param, delay)
			firedEvents[#firedEvents + 1] = { input = input, param = param, delay = delay }
		end,
	}
	ents = {
		FindByClass = function(cls)
			if cls == "trigger_teleport" then return { fakeTeleport } end
			return {}
		end,
	}
	weapons = { Get = function() return nil end }

	GAMEMODE = {
		ZombieEscape = false,
		ZSInventoryItemData = {
			trinket_ok = { PermitDismantle = true },
			trinket_false = { PermitDismantle = false },
			trinket_nil = {},
		},
		Breakdowns = {},
		StatTracking = { IncreaseElementKV = function() statCalls = statCalls + 1 end },
		GetInventoryItemType = function(_, k) return k:sub(1, 8) == "trinket_" and INVCAT_TRINKETS or -1 end,
		GetDismantleScrap = function() return 15 end,
		ConCommandErrorMessage = function() end,
		SendUISound = function() end,
	}
	GM = GAMEMODE

	dofile(GMDIR .. "/sv_concommands.lua")

	local function makeHuman()
		local inv = { trinket_ok = 2, trinket_false = 2, trinket_nil = 2 }
		local ammo = {}
		return {
			_valid = true,
			_inv = inv,
			_ammo = ammo,
			IsValid = function(s) return s._valid end,
			IsPlayer = function() return true end,
			IsBot = function() return false end,
			IsConnected = function() return true end,
			IsValidLivingHuman = function() return true end,
			IsAdmin = function() return true end,
			IsSuperAdmin = function() return true end,
			Alive = function() return true end,
			Team = function() return TEAM_HUMAN end,
			HasInventoryItem = function(s, k) return (s._inv[k] or 0) > 0 end,
			TakeInventoryItem = function(s, k) s._inv[k] = (s._inv[k] or 0) - 1 end,
			GiveAmmo = function(s, n, t) s._ammo[t] = (s._ammo[t] or 0) + n end,
			CenterNotify = function() end,
			PrintMessage = function() end,
			GetActiveWeapon = function() return NULL end,
		}
	end

	local pl = makeHuman()
	curTime = 100.0
	concommand.Run(pl, "zs_dismantle", { "trinket_ok" })
	check(pl._inv.trinket_ok == 1 and pl._ammo.scrap == 15,
		"CMD-DISM-1 PermitDismantle=true allows dismantle and grants scrap")

	-- Immediate second click must be throttled (<0.1s)
	concommand.Run(pl, "zs_dismantle", { "trinket_ok" })
	check(pl._inv.trinket_ok == 1 and pl._ammo.scrap == 15,
		"CMD-THROTTLE zs_dismantle blocks rapid repeat within 0.1s")

	curTime = 101.0
	concommand.Run(pl, "zs_dismantle", { "trinket_false" })
	check(pl._inv.trinket_false == 2 and pl._ammo.scrap == 15,
		"CMD-DISM-2 PermitDismantle=false rejects dismantle")

	curTime = 102.0
	concommand.Run(pl, "zs_dismantle", { "trinket_nil" })
	check(pl._inv.trinket_nil == 2 and pl._ammo.scrap == 15,
		"CMD-DISM-3 PermitDismantle=nil rejects dismantle")

	-- zs_shitmap_teleport_off fires "disable"
	firedEvents = {}
	concommand.Run(pl, "zs_shitmap_teleport_off", {})
	check(#firedEvents == 1 and firedEvents[1].input == "disable",
		"CMD-TP-1 zs_shitmap_teleport_off fires 'disable' (not 'enable')")

	-- zs_shitmap_* and zsdropweapon safely handle invalid sender (server console)
	local okDrop = pcall(concommand.Run, NULL, "zsdropweapon", {})
	local okTpOff = pcall(concommand.Run, NULL, "zs_shitmap_teleport_off", {})
	local okCheck = pcall(concommand.Run, NULL, "zs_shitmap_check", {})
	check(okDrop and okTpOff and okCheck,
		"CMD-NULL zsdropweapon and zs_shitmap_* safely ignore invalid sender")

	-- Verify zs_pointsshopbuy throttle blocks rapid spam (before hitting shop lookup)
	local buyCalls = 0
	GAMEMODE.GetWave = function() return 1 end
	GAMEMODE.GetNumberOfWaves = function() return 6 end
	GAMEMODE.GetWaveActive = function() return true end
	GAMEMODE.GetWaveEnd = function() return 300 end
	GAMEMODE.GetWaveStart = function() return 0 end
	pl.IsSkillActive = function() return false end
	pl.NearArsenalCrate = function() buyCalls = buyCalls + 1; return false end
	curTime = 110.0
	concommand.Run(pl, "zs_pointsshopbuy", { "1" })
	concommand.Run(pl, "zs_pointsshopbuy", { "1" })
	curTime = 110.1
	concommand.Run(pl, "zs_pointsshopbuy", { "1" })
	check(buyCalls == 2, "CMD-THROTTLE-2 zs_pointsshopbuy blocks repeat within 0.05s and allows after cooldown")
end

-- ============================================================================
-- 4. shared.lua GetBestAvailableZombieClass & init.lua CHANGECLASS/ZSFRIEND/NESTSPEC
-- ============================================================================
do
	GM = {}
	local fnChunk = extractFunction(GMDIR .. "/shared.lua", "function GM:GetBestAvailableZombieClass(baseclass_id)")
	assert(loadstring(fnChunk, "shared.lua:GetBestAvailableZombieClass"))()

	GM.ShouldUseBetterVersionSystem = function() return true end
	GM.IsClassUnlocked = function() return true end
	GM.IsClassicMode = function() return false end
	GM.IsBabyMode = function() return false end
	GM.ZombieEscape = false
	GM.ZombieClasses = {
		a = { Index = 1, BetterVersion = "b" },
		b = { Index = 2, BetterVersion = "a" }, -- cycle!
		z1 = { Index = 10, BetterVersion = "z2" },
		z2 = { Index = 11 },
	}
	check(GM:GetBestAvailableZombieClass("nonexistent") == nil,
		"SHARED-1 GetBestAvailableZombieClass returns nil for unknown class")
	check(GM:GetBestAvailableZombieClass("z1") == 11,
		"SHARED-2 GetBestAvailableZombieClass upgrades to BetterVersion")
	local okCycle, cycleRes = pcall(GM.GetBestAvailableZombieClass, GM, "a")
	check(okCycle and (cycleRes == 1 or cycleRes == 2),
		"SHARED-3 GetBestAvailableZombieClass terminates on BetterVersion cycle")

	-- Test init.lua net receivers directly
	net = makeNetBus()
	GAMEMODE = GM
	gamemode = { Call = function(_, name, ...) if name == "IsClassUnlocked" then return true end return true end }
	local playersById = {}
	player = { GetBySteamID = function(id) return playersById[id] end }
	local ccSrc = extractChunk(GMDIR .. "/init.lua", "ZSGuard%.NetReceive%(NET_MSG%.CHANGECLASS", "\nend%)")
	local frSrc = extractChunk(GMDIR .. "/init.lua", "ZSGuard%.NetReceive%(NET_MSG%.ZSFRIEND", "\nend%)")
	local nsSrc = extractChunk(GMDIR .. "/init.lua", "ZSGuard%.NetReceive%(NET_MSG%.NESTSPEC", "\nend%)")
	assert(loadstring(ccSrc, "init.lua:CHANGECLASS"))()
	assert(loadstring(frSrc, "init.lua:ZSFRIEND"))()
	assert(loadstring(nsSrc, "init.lua:NESTSPEC"))()

	local notices = 0
	local zSender = {
		_valid = true,
		IsValid = function(s) return s._valid end,
		IsPlayer = function() return true end,
		IsValidZombie = function() return true end,
		Team = function() return TEAM_UNDEAD end,
		Alive = function() return false end,
		GetZombieClassTable = function() return { Name = "z1", NeverAlive = false } end,
		CenterNotify = function() notices = notices + 1 end,
		Spectate = function() end,
		SpectateEntity = function() end,
	}
	local friendEnt = {
		_valid = true,
		IsValid = function(s) return s._valid end,
	}
	playersById["STEAM_0:1:2"] = friendEnt
	playersById["STEAM_0:1:1"] = zSender

	-- Unknown class in CHANGECLASS must not error
	curTime = 200.0
	net.Start(NET_MSG.CHANGECLASS); net.WriteString("no_such_class"); net.WriteBool(false)
	local okCC, errCC = pcall(net.Deliver, zSender)
	if not okCC then io.stderr:write("  INIT-CC-1 err: " .. tostring(errCC) .. "\n") end
	check(okCC and notices == 0, "INIT-CC-1 CHANGECLASS ignores unknown classname without error")

	-- Throttle blocks rapid CHANGECLASS
	net.Start(NET_MSG.CHANGECLASS); net.WriteString("z1"); net.WriteBool(false)
	net.Deliver(zSender)
	check(zSender.DeathClass == nil, "INIT-CC-2 CHANGECLASS throttles repeat within 0.2s")

	-- ZSFRIEND: blocks self-add, initializes ZSFriends if nil, sends ZSFRIENDADDED for valid peer
	curTime = 201.0
	net.ClearLog()
	net.Start(NET_MSG.ZSFRIEND); net.WriteString("STEAM_0:1:1"); net.WriteBool(true)
	net.Deliver(zSender)
	check(#net.GetLog() == 0, "INIT-FR-1 ZSFRIEND blocks self-add")

	curTime = 202.0
	zSender.ZSFriends = nil
	net.ClearLog()
	net.Start(NET_MSG.ZSFRIEND); net.WriteString("STEAM_0:1:2"); net.WriteBool(true)
	net.Deliver(zSender)
	check(zSender.ZSFriends and zSender.ZSFriends[friendEnt] == true and #net.GetLog() == 1 and net.GetLog()[1].msg == NET_MSG.ZSFRIENDADDED,
		"INIT-FR-2 ZSFRIEND initializes nil ZSFriends and sends ZSFRIENDADDED")

	-- ZSFRIEND throttled within 0.2s
	net.ClearLog()
	net.Start(NET_MSG.ZSFRIEND); net.WriteString("STEAM_0:1:2"); net.WriteBool(false)
	net.Deliver(zSender)
	check(#net.GetLog() == 0, "INIT-FR-3 ZSFRIEND throttles repeat within 0.2s")

	-- NESTSPEC invalid sender safe + throttled
	local okNS = pcall(function()
		net.Start(NET_MSG.NESTSPEC); net.WriteEntity(NULL)
		net.Deliver(NULL)
	end)
	check(okNS, "INIT-NS-1 NESTSPEC safely ignores invalid sender")
end

-- ============================================================================
-- 5. skillweb/sv_skillweb.lua + cl_skillweb.lua 双端 bit-buffer 往返
-- ============================================================================
do
	SERVER = true
	CLIENT = false
	net = makeNetBus()
	local sortedIDs = { 10, 20, 30, 40 }
	local skillsTbl = {
		[10] = { Name = "s10", AlwaysActive = true },
		[20] = { Name = "s20" },
		[30] = { Name = "s30", Disabled = true },
		[40] = { Name = "s40" },
	}
	GAMEMODE = {
		Skills = skillsTbl,
		MaxXP = 100000,
		GetSortedSkillIDs = function() return sortedIDs end,
	}
	GM = GAMEMODE
	local pMeta = FindMetaTable("Player")
	pMeta.GetUnlockedSkills = function(s) return s._unlocked or {} end
	pMeta.GetDesiredActiveSkills = function(s) return s.DesiredActiveSkills or {} end
	pMeta.ApplySkills = function(s) s._applyCount = (s._applyCount or 0) + 1 end
	pMeta.IsSkillUnlocked = function(s, id) return table.ToAssoc(s._unlocked)[id] == true end
	pMeta.IsSkillDesired = function(s, id) return table.ToAssoc(s._desired)[id] == true end
	pMeta.GetZSSPRemaining = function() return 0 end
	pMeta.SkillCanUnlock = function() return false end
	pMeta.CanSkillsRemort = function() return false end
	pMeta.GetZSLevel = function() return 1 end
	pMeta.SkillNotify = function() end

	dofile(GMDIR .. "/skillweb/sv_skillweb.lua")

	-- Extract the EXACT SKILL_SET_DESIRED send snippet from cl_skillweb.lua
	local clSendSrc = extractChunk(GMDIR .. "/skillweb/cl_skillweb.lua",
		"local assoc = table%.ToAssoc%(newloadout%)",
		"net%.SendToServer%(%)")
	local clSendFn = assert(loadstring("local newloadout = ...\n" .. clSendSrc, "cl_skillweb:SKILL_SET_DESIRED"))

	local pl = setmetatable({
		_valid = true,
		_unlocked = { 10, 20, 30 }, -- 40 not unlocked, 30 disabled, 10 always active
		DesiredActiveSkills = {},
		_applyCount = 0,
		IsValid = function(s) return s._valid end,
	}, { __index = pMeta })

	curTime = 300.0
	clSendFn({ 20, 30, 40 }) -- request 20 (valid), 30 (disabled), 40 (locked); omit 10 (always active)
	net.Deliver(pl)
	local got = table.ToAssoc(pl.DesiredActiveSkills)
	check(not net.WasReadTableCalled() and got[10] and got[20] and not got[30] and not got[40],
		"SKILL-1 SKILL_SET_DESIRED bit-buffer roundtrip enforces unlocked/disabled/AlwaysActive without net.ReadTable")

	-- Invalid player rejected across all 6 handlers
	local okAllInvalid = true
	for _, msg in ipairs({
		NET_MSG.SKILL_IS_DESIRED, NET_MSG.SKILLS_DESIRED, NET_MSG.SKILLS_ALL_DESIRED,
		NET_MSG.SKILL_SET_DESIRED, NET_MSG.SKILL_IS_UNLOCKED, NET_MSG.SKILLS_REMORT,
		NET_MSG.SKILLS_RESET, NET_MSG.SKILLS_REFUNDED,
	}) do
		net.Start(msg)
		local ok = pcall(net.Deliver, NULL)
		if not ok then okAllInvalid = false end
	end
	check(okAllInvalid, "SKILL-2 all skillweb net handlers safely reject invalid player")

	-- Rapid SKILL_IS_DESIRED throttled within 0.1s
	local before = pl._applyCount
	curTime = 301.0
	net.Start(NET_MSG.SKILL_IS_DESIRED); net.WriteUInt(20, 16); net.WriteBool(false); net.Deliver(pl)
	net.Start(NET_MSG.SKILL_IS_DESIRED); net.WriteUInt(20, 16); net.WriteBool(true); net.Deliver(pl)
	check(pl._applyCount == before + 1, "SKILL-3 SKILL_IS_DESIRED throttles rapid calls within 0.1s")
end

-- ============================================================================
-- 6. ammoexpand/server/sv_expand.lua + client/cl_expand.lua 16-bit 往返
-- ============================================================================
do
	net = makeNetBus()
	CUSTOM_AMMO = {
		testammo = { index = 128 },
	}
	local pMeta = FindMetaTable("Player")
	local baseStore = {}
	pMeta.GiveAmmo = function(_, n, t) baseStore[t] = (baseStore[t] or 0) + n end
	pMeta.GetAmmoCount = function(_, t) return baseStore[t] or 0 end
	pMeta.RemoveAmmo = function(_, n, t) baseStore[t] = math.max((baseStore[t] or 0) - n, 0) end
	pMeta.SetAmmo = function(_, n, t) baseStore[t] = n end
	pMeta.RemoveAllAmmo = function() baseStore = {} end
	pMeta.StripAmmo = function() baseStore = {} end

	local entMeta = FindMetaTable("Entity")
	entMeta.GetTable = function(s) return s end

	-- Load server side
	dofile(GMDIR .. "/ammoexpand/server/sv_expand.lua")
	local svGive = pMeta.GiveAmmo
	local svRemove = pMeta.RemoveAmmo
	local svSet = pMeta.SetAmmo
	local svGet = pMeta.GetAmmoCount
	local svSync = pMeta.UpdateCustomAmmoCount

	-- Load client side into a separate player metatable via isolated FindMetaTable
	local clPMeta = {}
	local origFindMeta = FindMetaTable
	local localPl = {}
	FindMetaTable = function(name) return name == "Player" and clPMeta or entMeta end
	LocalPlayer = function() return localPl end
	dofile(GMDIR .. "/ammoexpand/client/cl_expand.lua")
	FindMetaTable = origFindMeta

	local pl = { ca = {}, UpdateCustomAmmoCount = svSync }

	-- 5000 (>1023) roundtrip
	net.ClearLog()
	svGive(pl, 5000, "testammo", true)
	net.Deliver(pl)
	check(svGet(pl, "testammo") == 5000 and clPMeta.GetAmmoCount(localPl, "testammo") == 5000,
		"AMMO-1 CUSAMMO 16-bit roundtrip preserves 5000 (>1023)")

	-- 65535 roundtrip + overflow clamped to 65535
	svSet(pl, 65535, "testammo")
	net.Deliver(pl)
	check(clPMeta.GetAmmoCount(localPl, "testammo") == 65535,
		"AMMO-2 CUSAMMO 16-bit roundtrip preserves 65535")

	svGive(pl, 100, "testammo", true)
	net.Deliver(pl)
	check(svGet(pl, "testammo") == 65535 and clPMeta.GetAmmoCount(localPl, "testammo") == 65535,
		"AMMO-3 GiveAmmo clamps overflow at 65535 without wrapping")

	-- Negative / NaN rejected
	svSet(pl, 1000, "testammo")
	net.Deliver(pl)
	svGive(pl, -500, "testammo", true)
	svGive(pl, 0 / 0, "testammo", true)
	svRemove(pl, -500, "testammo")
	svRemove(pl, 0 / 0, "testammo")
	svSet(pl, 0 / 0, "testammo")
	check(svGet(pl, "testammo") == 1000,
		"AMMO-4 GiveAmmo/RemoveAmmo/SetAmmo reject negative and NaN values")
end

-- ============================================================================
-- 7. sv_downed / sv_weapon_customize / sv_statistics / sck/cl_util / cl_recoil / player_movement
-- ============================================================================
do
	-- 7a. sv_downed.lua RescueThink invalid target
	net = makeNetBus()
	ZSDowned = {}
	GM = {}
	GAMEMODE = GM
	dofile(GMDIR .. "/sv_downed.lua")
	local rescuer = { ZSRescuing = NULL }
	local okRescue = pcall(ZSDowned.RescueThink, rescuer)
	check(okRescue and rescuer.ZSRescuing == nil and #net.GetLog() == 1 and net.GetLog()[1].msg == NET_MSG.ZSRESCUE,
		"DOWNED-1 RescueThink clears invalid target and broadcasts cancel")

	-- 7b. sv_weapon_customize.lua length cap & cooldown
	net = makeNetBus()
	local applied = 0
	ZSWeaponCustomize = {
		Serialize = function() return "" end,
		Deserialize = function() applied = applied + 1; return {} end,
		ValidateChoice = function() return false end,
		ApplyToWeapon = function() end,
		GetPresetKey = function() return nil end,
	}
	dofile(GMDIR .. "/sv_weapon_customize.lua")
	local wcPl = {
		_valid = true,
		IsValid = function(s) return s._valid end,
		IsConnected = function() return true end,
		IsValidLivingHuman = function() return true end,
		NearRemantler = function() return true end,
		GetActiveWeapon = function() return { _valid = true, IsValid = function() return true end, SetNWString = function() end } end,
	}
	curTime = 400.0
	net.Start(NET_MSG.WEAPON_CUSTOMIZE); net.WriteBool(false); net.WriteString("__batch__"); net.WriteString(string.rep("a=b;", 200))
	net.Deliver(wcPl)
	check(applied == 0, "CUST-1 WEAPON_CUSTOMIZE rejects optionId > 512 bytes")

	curTime = 401.0
	net.Start(NET_MSG.WEAPON_CUSTOMIZE); net.WriteBool(false); net.WriteString("__batch__"); net.WriteString("s=o")
	net.Deliver(wcPl)
	net.Start(NET_MSG.WEAPON_CUSTOMIZE); net.WriteBool(false); net.WriteString("__batch__"); net.WriteString("s=o")
	net.Deliver(wcPl)
	check(applied == 1, "CUST-2 WEAPON_CUSTOMIZE allows valid batch and throttles repeat within 0.1s")

	-- 7c. statistics/server/sv_statistics.lua hook ID & .Ser nil fallback
	hooks = {}
	timer = { Create = function() end }
	player = { GetAll = function() return {} end }
	file = {
		CreateDir = function() end,
		Exists = function() return true end,
		Read = function() return "SRL={}" end,
		Write = function() end,
	}
	GM = {}
	GAMEMODE = GM
	Deserialize = function() return {} end -- missing .Ser!
	dofile(GMDIR .. "/statistics/server/sv_statistics.lua")
	check(hooks.Initialize and hooks.Initialize.ZSStatTracking ~= nil and hooks.Initialize.ZSProfiler == nil,
		"STAT-1 sv_statistics uses ZSStatTracking hook ID (no ZSProfiler collision)")
	check(type(GM.StatTracking.WeaponData) == "table" and type(GM.StatTracking.SkillData) == "table",
		"STAT-2 sv_statistics falls back to {} when .Ser is missing")

	-- 7d. sck/cl_util.lua sanitize_filename strips ".."
	local savedPath = nil
	file = {
		Exists = function() return false end,
		Write = function(p) savedPath = p end,
	}
	glon = { encode = function() return "encoded" end }
	local fakeLocal = { ChatPrint = function() end }
	LocalPlayer = function() return fakeLocal end
	dofile(GMDIR .. "/sck/cl_util.lua")
	local fakeWep = {
		_valid = true,
		save_data = {},
		v_models = {},
		w_models = {},
		v_bonemods = {},
		GetIronSights = function() return false end,
		GetIronSightCoordination = function() return Vector(), Angle() end,
	}
	SaveAsSCKFile(nil, fakeWep, { GetValue = function() return "..\\..\\evil....txt" end }, true)
	check(savedPath ~= nil and not savedPath:find("..", 1, true) and not savedPath:find("\\", 1, true),
		"SCK-1 sanitize_filename strips '..' and path separators")

	-- 7e. cl_recoil_handler.lua switch weapon clears LastEyeAngles & clamps RecoilRiseAngle.p
	hooks = {}
	CLIENT = true
	SERVER = false
	local wepA = {
		_valid = true,
		Recoil_Enabled = true,
		RecoilAccumUp = 10,
		RecoilAccumSide = 0,
		RecoilRiseSpeed = 100,
		RecoilTimeStep = 0.06,
		RecoilAutoControl = 0,
		RecoilInjectNext = 0,
		LastEyeAngles = Angle(10, 20, 0),
	}
	local wepB = {
		_valid = true,
		Recoil_Enabled = true,
		RecoilAccumUp = 10,
		RecoilAccumSide = 0,
		RecoilRiseSpeed = 100,
		RecoilTimeStep = 0.06,
		RecoilAutoControl = 0,
		RecoilInjectNext = 0,
		LastEyeAngles = Angle(5, 5, 0),
	}
	local activeWep = wepA
	LocalPlayer = function()
		return {
			_valid = true,
			Alive = function() return true end,
			GetActiveWeapon = function() return activeWep end,
		}
	end
	dofile(GMDIR .. "/cl_recoil_handler.lua")
	local cmFn = assert(hooks.CreateMove and hooks.CreateMove.ZS_RecoilHandler)
	local viewAng = Angle(-88.5, 0, 0) -- very close to -89 clamp
	local cmd = {
		GetViewAngles = function() return Angle(viewAng.p, viewAng.y, viewAng.r) end,
		SetViewAngles = function(_, a) viewAng = a end,
	}
	_G.__frameTime = 0.05
	curTime = 500.0
	cmFn(cmd)
	check(viewAng.p == -89 and math.abs(wepA.RecoilRiseAngle.p - (-0.5)) < 1e-4,
		"RECOIL-1 RecoilRiseAngle.p records only clamped delta (-0.5) at -89 limit")
	activeWep = wepB
	cmFn(cmd)
	check(wepA.LastEyeAngles == nil,
		"RECOIL-2 switching active weapon clears previous weapon LastEyeAngles")

	-- 7f. player_movement/client/player_movement.lua TimeDuckHeld clamps FrameTime()
	VectorRand = function() return setmetatable({ x = 1, y = 0, z = 0, GetNormalized = function(s) return s end }, vecMT) end
	GM = {}
	GAMEMODE = GM
	MySelf = {
		IsPlayingTaunt = function() return false end,
		Alive = function() return false end,
		GetLegDamage = function() return 0 end,
		Team = function() return TEAM_HUMAN end,
		OnGround = function() return false end,
	}
	dofile(GMDIR .. "/player_movement/client/player_movement.lua")
	local buttons = IN_DUCK
	local duckCmd = {
		GetButtons = function() return buttons end,
		SetButtons = function(_, b) buttons = b end,
	}
	_G.__frameTime = 0.016
	GM:_CreateMove(duckCmd) -- sets TimeDuckHeld = 0.9
	buttons = 0
	_G.__frameTime = 5.0 -- huge hitch frame must be clamped to 0.1
	GM:_CreateMove(duckCmd)
	check(bit.band(buttons, IN_DUCK) ~= 0,
		"MOVE-1 TimeDuckHeld clamps hitch FrameTime (5.0 -> 0.1) and keeps IN_DUCK active")
end

-- ============================================================================
-- 8. init.lua Boss 选择与变身阵营防护（直接抽取真实源码函数）
-- ============================================================================
do
	SERVER = true
	CLIENT = false
	TEAM_SPECTATOR = 1
	NET_MSG.NEXTBOSS = "zs_nextboss"
	NET_MSG.BOSS_SPAWNED = "zs_boss_spawned"
	net = makeNetBus()

	GM = {
		ZombieClasses = {
			[1] = { Index = 1, Name = "Zombie", Boss = false },
			[2] = { Index = 2, Name = "Red Marrow", Boss = true },
			[3] = { Index = 3, Name = "Ass Kicker", Boss = false, MiniBoss = true },
		},
		StatTracking = { IncreaseElementKV = function() end },
		GetWave = function() return 2 end,
	}
	GAMEMODE = GM

	local bossSrc1 = extractChunk(GMDIR .. "/init.lua",
		"local function BossZombieSort%(za, zb%)",
		"function GM:SpawnMiniBoss%(pl, classname%)")
	local miniBossFull = extractFunction(GMDIR .. "/init.lua", "function GM:SpawnMiniBoss(pl, classname)")
	local calcBossFull = extractFunction(GMDIR .. "/init.lua", "function GM:CalculateNextBoss()")
	-- 合并前半段（去掉重复的 SpawnMiniBoss 签名行）
	local headerOnly = bossSrc1:gsub("function GM:SpawnMiniBoss%(pl, classname%)%s*$", "")
	assert(loadstring(headerOnly .. "\n" .. miniBossFull .. "\n" .. calcBossFull, "init.lua:BossLogic"))()

	local function makeActor(name, teamId, opts)
		opts = opts or {}
		local act = {
			_valid = opts.valid ~= false,
			_name = name,
			_team = teamId,
			_alive = opts.alive ~= false,
			_class = opts.class or 1,
			_bossClassIdx = opts.bossClassIdx or 2,
			_deaths = opts.deaths or 0,
			_noboss = opts.noboss or "0",
			_isPlayer = opts.isPlayer ~= false,
			ZSAFKSent = opts.afk or false,
			D3bot_BabyBot = opts.baby or false,
			WaveBarricadeDamage = opts.barricadeDmg,
			WaveHumanDamage = opts.humanDmg,
			_killed = 0,
			_spawned = 0,
			_hullCalls = 0,
			IsValid = function(s) return s._valid end,
			IsPlayer = function(s) return s._isPlayer end,
			Team = function(s) return s._team end,
			Alive = function(s) return s._alive end,
			Deaths = function(s) return s._deaths end,
			GetInfo = function(s, k) return k == "zs_nobosspick" and s._noboss or "" end,
			GetZombieClass = function(s) return s._class end,
			GetZombieClassTable = function(s)
				if opts.nilClass then return nil end
				return GM.ZombieClasses[s._class]
			end,
			GetBossZombieIndex = function(s) return s._bossClassIdx end,
			KillSilent = function(s) s._killed = s._killed + 1 end,
			SetZombieClass = function(s, idx) s._class = idx end,
			DoHulls = function(s) s._hullCalls = s._hullCalls + 1 end,
			UnSpectateAndSpawn = function(s) s._spawned = s._spawned + 1 end,
		}
		return act
	end

	local undeadList = {}
	local botList = {}
	team = { GetPlayers = function(tid) return tid == TEAM_UNDEAD and undeadList or {} end }
	D3bot = { GetBots = function() return botList end }

	-- 8a. 混合池（故意混入人类、旁观者、婴儿 Bot、AFK、拒绝 Boss 偏好、已有 Boss）随机执行 200 次
	local human1 = makeActor("human1", TEAM_HUMAN)
	local human2 = makeActor("human2", TEAM_HUMAN)
	local spec1 = makeActor("spec1", TEAM_SPECTATOR)
	local zValidHigh = makeActor("zValidHigh", TEAM_UNDEAD, { barricadeDmg = 200, humanDmg = 100 })
	local zValidLow = makeActor("zValidLow", TEAM_UNDEAD, { barricadeDmg = 10, humanDmg = 0 })
	local zNoBoss = makeActor("zNoBoss", TEAM_UNDEAD, { noboss = "1", humanDmg = 999 })
	local zAfk = makeActor("zAfk", TEAM_UNDEAD, { afk = true, humanDmg = 999 })
	local zAlreadyBoss = makeActor("zAlreadyBoss", TEAM_UNDEAD, { class = 2, humanDmg = 999 })
	local zNilClass = makeActor("zNilClass", TEAM_UNDEAD, { nilClass = true, humanDmg = 999 })
	local zBot = makeActor("zBot", TEAM_UNDEAD, { humanDmg = 500 })
	local babyBot = makeActor("babyBot", TEAM_UNDEAD, { baby = true, humanDmg = 999 })
	local hBot = makeActor("hBot", TEAM_HUMAN, { humanDmg = 999 })

	local humanLeaked = false
	for i = 1, 200 do
		zValidHigh._class = 1; zValidLow._class = 1
		undeadList = { human1, spec1, zNoBoss, zAfk, zAlreadyBoss, zNilClass, zValidLow, zValidHigh }
		botList = { human2, hBot, babyBot, zBot }
		local nb = GM:CalculateNextBoss()
		GM:SpawnMultipleBosses(2)
		if nb and nb:Team() ~= TEAM_UNDEAD then humanLeaked = true end
		if human1._class == 2 or human2._class == 2 or spec1._class == 2 or hBot._class == 2 then
			humanLeaked = true
		end
		if human1._killed > 0 or human2._killed > 0 or spec1._killed > 0 or hBot._killed > 0 then
			humanLeaked = true
		end
	end
	check(not humanLeaked, "BOSS-1 mixed pool over 200 runs never selects or converts human/spectator")
	check(zValidHigh._class == 2 and zValidLow._class == 2 and zNoBoss._class == 1 and zAfk._class == 1 and babyBot._class == 1,
		"BOSS-2 valid undead candidates chosen while nobosspick/AFK/babyBot remain untouched")

	-- 8b. 全是人类/旁观者（即便误入 undeadList / botList）安全跳过，不报错不强转
	undeadList = { human1, spec1 }
	botList = { human2, hBot }
	net.ClearLog()
	local okOnlyH = pcall(function()
		assert(GM:CalculateNextBoss() == nil)
		GM:SpawnMultipleBosses(3)
	end)
	check(okOnlyH and human1._class == 1 and human2._class == 1 and spec1._class == 1 and human1._killed == 0,
		"BOSS-3 all-human/spectator pool safely skips without error or conversion")

	-- 8c. 直接调用 SpawnBossZombie / SpawnMiniBoss 传入人类或旁观者必须被拦截
	GM:SpawnBossZombie(human1, false, 2, false)
	GM:SpawnBossZombie(spec1, false, 2, false)
	GM:SpawnMiniBoss(human1, "Ass Kicker")
	check(human1._class == 1 and human1._killed == 0 and human1._hullCalls == 0 and spec1._class == 1 and spec1._killed == 0,
		"BOSS-4 direct SpawnBossZombie/SpawnMiniBoss strictly rejects human and spectator")

	-- 8d. 无玩家候选时回退到合法亡灵 Bot（忽略人类 Bot 与婴儿 Bot）
	undeadList = { human1, zNoBoss, zAfk }
	botList = { hBot, babyBot, zBot }
	zBot._class = 1
	local fallbackBoss = GM:CalculateNextBoss()
	check(fallbackBoss == zBot, "BOSS-5 fallback picks eligible undead bot and skips human/baby bots")

	-- 8e. GetBossZombieIndex 返回 -1 时 CalculateNextBoss / SpawnBossZombie 安全跳过不报错
	local zBadIdx = makeActor("zBadIdx", TEAM_UNDEAD, { bossClassIdx = -1 })
	undeadList = { zBadIdx }
	botList = {}
	local okBadIdx, resBadIdx = pcall(function()
		local c = GM:CalculateNextBoss()
		GM:SpawnBossZombie(zBadIdx, false)
		return c
	end)
	check(okBadIdx and resBadIdx == nil and zBadIdx._killed == 0,
		"BOSS-6 invalid boss class index (-1) safely skipped without nil dereference")

	-- 8f. SetRandomToZombie 人类池为空时安全返回（不抛 math.random(0) 错误）
	local randZSrc = extractFunction(GMDIR .. "/init.lua", "function GM:SetRandomToZombie()")
	assert(loadstring(randZSrc, "init.lua:SetRandomToZombie"))()
	team = { GetPlayers = function() return {} end }
	local okEmpty, resEmpty = pcall(GM.SetRandomToZombie, GM)
	check(okEmpty and resEmpty == nil, "BOSS-7 SetRandomToZombie returns nil safely on empty human pool")
end

print(string.format("\n43_security_core: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
