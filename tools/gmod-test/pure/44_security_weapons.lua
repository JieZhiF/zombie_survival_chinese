--[[
    Batch D 武器安全与缺陷修复离线回归测试

    运行方式:
        /home/viola/.local/bin/luajit tools/gmod-test/pure/44_security_weapons.lua

    覆盖范围（直接加载真实源文件或提取真实函数块执行）:
        1. weapon_zs_base/debug/sv_weapon_audit.lua   权限 + 10s 冷却
        2. swep_construction_kit/menu/models.lua      粘贴导入沙盒（合法表 + 拦截 _G/os/io/while true/函数调用）
        3. swep_construction_kit/server.lua           SendLua 转义 + NaN/Inf/nil 校验与范围钳制
        4. weapon_zs_base/cl_camera.lua               滚转/FOV 限幅、NaN 自愈、camMax 平滑、outang.p 钳制
        5. weapon_zs_base/sh_think.lua                last_shot_time 为 nil 不报错、卡顿帧指数衰减
        6. weapon_zs_demon.lua                        大样本闪避率 ≈ 15%（非 50%）
        7. weapon_zs_hammer_r/init.lua                缓存 timerId、repairAmount <= 0 与满血停机
        8. weapon_zs_nailplacer/{init,shared}.lua     NaN 拦截、models/ 前缀校验、RemoveNextNail 上限
        9. weapon_zs_buffgun.lua                      拦截 poison/bleed 的 -1 时长
       10. weapon_zs_howler.lua                       重叠战吼不提前解锁、死亡不覆写 movetype
       11. weapon_zs_energysword_dasher.lua           双玩家钩子隔离、武器移除后仍复位
       12. weapon_zs_t_theworld.lua / theworld_humans hook 名隔离、不误解冻、保留原攻击者
       13. weapon_zs_teleportationdagger.lua          易主清空坐标、死亡不可传
       14. weapon_zs_hook.lua / crackedbottle.lua / electrohammer.lua  无效实体不报错
]]

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local WEPDIR = here .. "/../../../gamemodes/zombiesurvival/entities/weapons"

local failures = 0
local passes = 0

local function check(cond, name, detail)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. (detail and (" :: " .. tostring(detail)) or "") .. "\n")
	else
		passes = passes + 1
		print("PASS  " .. name)
	end
end

local function isFinite(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function readFile(path)
	local f, err = io.open(path, "rb")
	assert(f, "open failed: " .. tostring(path) .. " (" .. tostring(err) .. ")")
	local txt = f:read("*a")
	f:close()
	return txt
end

local function loadWeaponFile(relPath, extraEnv)
	local path = WEPDIR .. "/" .. relPath
	local chunk, err = loadfile(path)
	assert(chunk, "loadfile failed: " .. path .. " (" .. tostring(err) .. ")")
	if extraEnv then setfenv(chunk, extraEnv) end
	return chunk
end

-- ============================================================================
-- 基础 GLua 最小桩环境
-- ============================================================================
local curTime = 100.0
local realTime = 100.0
local frameTime = 0.015
local frameNum = 1

function CurTime() return curTime end
function RealTime() return realTime end
function FrameTime() return frameTime end
function RealFrameTime() return frameTime end
function FrameNumber() return frameNum end
function AddCSLuaFile() end
function INC_SERVER() end
function INC_CLIENT() end
function ErrorNoHalt() end
function MsgN() end
function Sound(s) return s end
function Model(s) return s end
function Material(s) return s end
function tobool(v) return v ~= nil and v ~= false and v ~= 0 and v ~= "0" and v ~= "false" end
function isnumber(v) return type(v) == "number" end
function isstring(v) return type(v) == "string" end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function math.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
function math.Rand(a, b) return a + (b - a) * math.random() end
function Lerp(t, a, b) return a + (b - a) * t end
function string.Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function string.StartWith(s, prefix) return s:sub(1, #prefix) == prefix end
function table.HasValue(t, val)
	for _, v in pairs(t) do
		if v == val then return true end
	end
	return false
end

function CompileString(code, identifier, handleError)
	local fn, err = loadstring(code, identifier)
	if not fn then
		if handleError == false then return err end
		return nil
	end
	return fn
end

function IsValid(x)
	if x == nil or x == false then return false end
	if type(x) == "table" and x._valid == false then return false end
	if type(x) == "table" and x.IsValid then return x:IsValid() end
	return true
end

local vecMeta = {}
vecMeta.__index = vecMeta
function vecMeta:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function vecMeta:Length()
	return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z)
end
function vecMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vecMeta.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vecMeta.__mul(a, s)
	if type(a) == "number" then return Vector(b.x * a, b.y * a, b.z * a) end
	return Vector(a.x * s, a.y * s, a.z * s)
end
function Vector(x, y, z)
	return setmetatable({ _kind = "vector", x = x or 0, y = y or 0, z = z or 0 }, vecMeta)
end
function isvector(v) return type(v) == "table" and v._kind == "vector" end

local angMeta = {}
angMeta.__index = function(self, k)
	if k == 1 or k == "p" or k == "pitch" then return rawget(self, "_p") end
	if k == 2 or k == "y" or k == "yaw" then return rawget(self, "_y") end
	if k == 3 or k == "r" or k == "roll" then return rawget(self, "_r") end
	return angMeta[k]
end
angMeta.__newindex = function(self, k, v)
	if k == 1 or k == "p" or k == "pitch" then rawset(self, "_p", v)
	elseif k == 2 or k == "y" or k == "yaw" then rawset(self, "_y", v)
	elseif k == 3 or k == "r" or k == "roll" then rawset(self, "_r", v)
	else rawset(self, k, v) end
end
angMeta.__add = function(a, b) return Angle(a.p + b.p, a.y + b.y, a.r + b.r) end
angMeta.__sub = function(a, b) return Angle(a.p - b.p, a.y - b.y, a.r - b.r) end
angMeta.__unm = function(a) return Angle(-a.p, -a.y, -a.r) end
angMeta.__mul = function(a, s) return Angle(a.p * s, a.y * s, a.r * s) end
angMeta.__div = function(a, s) return Angle(a.p / s, a.y / s, a.r / s) end
angMeta.Up = function() return Vector(0, 0, 1) end
angMeta.Forward = function() return Vector(1, 0, 0) end
angMeta.RotateAroundAxis = function() end
PLAYER_ATTACK1 = 1
function Angle(p, y, r)
	return setmetatable({ _kind = "angle", _p = p or 0, _y = y or 0, _r = r or 0 }, angMeta)
end
function isangle(a) return type(a) == "table" and a._kind == "angle" end

function Color(r, g, b, a)
	return { _kind = "color", r = r or 255, g = g or 255, b = b or 255, a = a or 255 }
end

vector_origin = Vector(0, 0, 0)
color_white = Color(255, 255, 255, 255)
TEAM_UNDEAD = 3
TEAM_ZOMBIE = 3
TEAM_SURVIVOR = 4
TEAM_SURVIVORS = 4
TEAM_HUMAN = 4
MASK_SOLID = 1
MOVETYPE_NONE = 0
MOVETYPE_WALK = 2
MOVETYPE_NOCLIP = 8
FL_FROZEN = 64
DMG_GENERIC = 0
DMG_DIRECT = 1
DMG_BULLET = 2
ACT_VM_HITCENTER = 1
ACT_VM_MISSCENTER = 2
ACT_HL2MP_GESTURE_RANGE_ATTACK_MELEE = 3
ACT_GMOD_GESTURE_TAUNT_ZOMBIE = 4
IN_ATTACK = 1
IN_ATTACK2 = 2
IN_RELOAD = 4
SPEED_SLOWER = 180
SPEED_FASTEST = 250
RENDERMODE_TRANSALPHA = 4
HUD_PRINTTALK = 3
HUD_PRINTCENTER = 4
WEAPON_MODIFIER_FIRE_DELAY = 1

NET_MSG = {
	DEMONBLADE_SLAY = "demon_slay",
	DEMONBLADE_EVADE = "demon_evade",
	NAILPLACER_MENU = "np_menu",
	NAILPLACER_SPAWN = "np_spawn",
	NAILPLACER_BADMODEL = "np_bad",
	NAILPLACER_MODELCHECK = "np_chk",
	NAILPLACER_SETLEVEL = "np_lvl",
	BUFFGUN_SELECT = "bg_sel",
	ELECTROHAMMER_SKILL = "eh_sk",
	PLATINUM_STAR_WORLD = "tw_star",
	THEWORLD_SCREENFX = "tw_fx",
	THEWORLD_ENDFX = "tw_end",
}

translate = {
	Get = function(k) return k end,
	Format = function(k, ...) return k end,
}

GAMEMODE = {
	NailHealthPerRepair = 10,
	MaxNails = 4,
	MaxPropsInBarricade = 10,
	CachedInvisibleEntities = {},
}
gamemode = {
	Call = function(name, ...)
		if name == "PlayerIsAdmin" then
			local pl = select(1, ...)
			return pl and pl._admin == true
		end
		return true
	end,
}

local function resetRegistries()
	local cmds = {}
	local hooks = {}
	local netRecv = {}
	local netStr = {}
	local timers = {}
	local simpleTimers = {}
	local sentNets = {}
	local writtenFiles = {}

	concommand = {
		Add = function(name, fn) cmds[name] = fn end,
		Get = function(name) return cmds[name] end,
	}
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
	local netReadQueue = {}
	net = {
		AddQueue = function(v) netReadQueue[#netReadQueue + 1] = v end,
		ClearQueue = function() netReadQueue = {} end,
		Receive = function(name, fn) netRecv[name] = fn end,
		Start = function(name) sentNets[#sentNets + 1] = { name = name } end,
		WriteString = function() end,
		WriteEntity = function() end,
		WriteUInt = function() end,
		WriteBool = function() end,
		WriteInt = function() end,
		WriteFloat = function() end,
		Send = function(t) if #sentNets > 0 then sentNets[#sentNets].target = t end end,
		Broadcast = function() if #sentNets > 0 then sentNets[#sentNets].broadcast = true end end,
		ReadString = function() return table.remove(netReadQueue, 1) end,
		ReadVector = function() return table.remove(netReadQueue, 1) end,
		ReadAngle = function() return table.remove(netReadQueue, 1) end,
		ReadFloat = function() return table.remove(netReadQueue, 1) end,
		ReadColor = function() return table.remove(netReadQueue, 1) end,
		ReadUInt = function() return table.remove(netReadQueue, 1) end,
		ReadInt = function() return table.remove(netReadQueue, 1) end,
		ReadEntity = function() return table.remove(netReadQueue, 1) end,
		ReadBool = function() return table.remove(netReadQueue, 1) end,
	}
	util = {
		AddNetworkString = function(s) netStr[s] = true end,
		IsValidModel = function(m) return type(m) == "string" and m:sub(-4) == ".mdl" end,
		Effect = function() end,
		ScreenShake = function() end,
		TraceLine = function() return { HitWorld = false, HitSky = false, Entity = { IsValid = function() return false end, _valid = false } } end,
	}
	file = {
		Exists = function(path) return type(path) == "string" and path:sub(-4) == ".mdl" and not path:find("missing") end,
		Write = function(path, content) writtenFiles[path] = content end,
	}
	timer = {
		Create = function(id, delay, reps, fn) timers[id] = { delay = delay, reps = reps, fn = fn } end,
		Remove = function(id) timers[id] = nil end,
		Simple = function(delay, fn) simpleTimers[#simpleTimers + 1] = { delay = delay, fn = fn, runAt = curTime + delay } end,
	}
	local function makeDmgInfo(amount, attacker, inflictor, dmgtype)
		local d = {
			amount = amount or 0,
			attacker = attacker,
			inflictor = inflictor,
			dmgtype = dmgtype or DMG_GENERIC,
		}
		function d:GetDamage() return self.amount end
		function d:SetDamage(v) self.amount = v end
		function d:ScaleDamage(s) self.amount = self.amount * s end
		function d:GetAttacker() return self.attacker end
		function d:SetAttacker(a) self.attacker = a end
		function d:GetInflictor() return self.inflictor end
		function d:SetInflictor(i) self.inflictor = i end
		function d:GetDamageType() return self.dmgtype end
		function d:SetDamageType(t) self.dmgtype = t end
		function d:SetDamageForce() end
		return d
	end
	DamageInfo = function() return makeDmgInfo(0) end
	EffectData = function()
		return {
			SetOrigin = function() end,
			SetNormal = function() end,
			SetMagnitude = function() end,
		}
	end

	return {
		cmds = cmds,
		hooks = hooks,
		netRecv = netRecv,
		netStr = netStr,
		timers = timers,
		simpleTimers = simpleTimers,
		sentNets = sentNets,
		writtenFiles = writtenFiles,
		makeDmgInfo = makeDmgInfo,
	}
end

-- ============================================================================
-- 1. weapon_zs_base/debug/sv_weapon_audit.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	local spawned = 0
	ents = {
		Create = function(cls)
			spawned = spawned + 1
			return {
				_valid = true,
				IsValid = function(self) return self._valid end,
				SetModel = function() end,
				GetModel = function() return "models/test.mdl" end,
				GetAttachments = function() return { { name = "muzzle" } } end,
				LookupBone = function() return 1 end,
				Remove = function(self) self._valid = false end,
			}
		end,
	}
	weapons = {
		GetList = function() return { { ClassName = "weapon_test" } } end,
		Get = function() return { ViewModel = "models/test.mdl" } end,
		GetStored = function() return {} end,
	}

	loadWeaponFile("weapon_zs_base/debug/sv_weapon_audit.lua")()
	local cmd = reg.cmds["zs_weapon_audit"]
	check(cmd ~= nil, "1.1 zs_weapon_audit command registered")

	local normalPly = { _valid = true, IsValid = function() return true end, IsSuperAdmin = function() return false end }
	local superPly = { _valid = true, IsValid = function() return true end, IsSuperAdmin = function() return true end }

	realTime = 100
	cmd(normalPly, "zs_weapon_audit", {})
	check(spawned == 0 and reg.writtenFiles["zs_weapon_audit.txt"] == nil, "1.2 non-superadmin rejected")

	cmd(superPly, "zs_weapon_audit", {})
	check(spawned == 1 and reg.writtenFiles["zs_weapon_audit.txt"] ~= nil, "1.3 superadmin allowed")

	realTime = 105
	cmd(superPly, "zs_weapon_audit", {})
	check(spawned == 1, "1.4 cooldown blocks second call within 10s")

	realTime = 111
	cmd(superPly, "zs_weapon_audit", {})
	check(spawned == 2, "1.5 call allowed after 10s cooldown")
end

-- ============================================================================
-- 2. swep_construction_kit/menu/models.lua (纯 Lua 递归下降解析器，零动态执行)
-- ============================================================================
do
	local src = readFile(WEPDIR .. "/swep_construction_kit/menu/models.lua")
	check(not src:find("%f[%w_]CompileString%f[^%w_]")
		and not src:find("%f[%w_]RunString%f[^%w_]")
		and not src:find("%f[%w_]loadstring%f[^%w_]")
		and not src:find("%f[%w_]setfenv%f[^%w_]"),
		"2.0 models.lua contains zero CompileString/RunString/loadstring/setfenv")

	local startIdx = src:find("local import_valid_types", 1, true)
	local endIdx = src:find("-- ==== InjectImportedElements", 1, true)
	assert(startIdx and endIdx, "could not slice SCK import block")
	local slice = src:sub(startIdx, endIdx - 1) .. "\nreturn ParsePastedElementCode\n"
	local fn, err = loadstring(slice, "sck_import_slice")
	assert(fn, "slice compile error: " .. tostring(err))
	local ParsePastedElementCode = fn()

	local validText = [[
SWEP.VElements = {
	-- 单行注释测试
	["can"] = {
		type = "Model",
		model = "models/props_junk/PopCan01a.mdl",
		bone = "ValveBiped.Bip01_R_Hand",
		rel = "",
		pos = Vector(1.5, -2.25e1, .5),
		angle = Angle(0, +90, -0.5e-1),
		size = Vector(0.5, 0.5, 0.5),
		color = Color(255, 128, 0, 200),
		surpresslightning = false,
		bodygroup = { [0] = 1, [2] = 3, }, -- 尾逗号
		/* legacy block comment */
		material = "mat\"escaped\nline\\end",
	},
}
SWEP.WElements = {
	["function_named_part"] = { type = "Model", model = "models/function_test.mdl", pos = Vector(0, 0, 0), angle = Angle(0, 0, 0), size = Vector(1, 1, 1), color = Color(255, 255, 255), },
	["sprite_part"] = { type = "Sprite", sprite = "sprites/glow04_noz", pos = Vector(), angle = Angle(), size = { x = 4, y = 8 }, color = Color(10, 20, 30, 40), additive = true, },
}
]]
	local parsed, perr = ParsePastedElementCode(validText)
	check(parsed ~= nil and parsed.v.can ~= nil
		and parsed.v.can.pos.x == 1.5 and parsed.v.can.pos.y == -22.5 and parsed.v.can.pos.z == 0.5
		and parsed.v.can.angle.y == 90 and parsed.v.can.color.g == 128
		and parsed.v.can.bodygroup[0] == 1 and parsed.v.can.bodygroup[2] == 3
		and parsed.v.can.material == "mat\"escaped\nline\\end",
		"2.1 valid VElements with Vector/Angle/Color/escapes/sci-notation/trailing-comma parsed", perr)
	check(parsed ~= nil and parsed.w.function_named_part ~= nil and parsed.w.sprite_part ~= nil
		and parsed.w.sprite_part.size.x == 4 and parsed.w.sprite_part.size.y == 8
		and parsed.w.function_named_part.color.a == 255,
		"2.2 WElements Color 3-arg default alpha, Sprite, comments, keyword-in-string allowed", perr)

	local p_g, e_g = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", skin = _G and 1 or 0 } }]])
	check(p_g == nil, "2.3 _G bare identifier blocked", e_g)
	local p_gx, e_gx = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", skin = _G.x } }]])
	check(p_gx == nil, "2.3b _G index access blocked", e_gx)

	local p_os, e_os = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", model = os.date() } }]])
	check(p_os == nil, "2.4 os.* call blocked", e_os)

	local p_io, e_io = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", model = io.popen("id") } }]])
	check(p_io == nil, "2.5 io.* call blocked", e_io)

	local p_loop, e_loop = ParsePastedElementCode([[SWEP.VElements = { ["x"] = (function() while true do end end)() }]])
	check(p_loop == nil, "2.6 while true / anonymous function blocked", e_loop)

	local p_rep, e_rep = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", model = ("a"):rep(1000000000) } }]])
	check(p_rep == nil, "2.7 method call (:rep) blocked", e_rep)

	local p_fn, e_fn = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", skin = print(1) } }]])
	check(p_fn == nil, "2.8 arbitrary function call blocked", e_fn)

	-- 深度限制 (32) 与输入长度限制 (512KB) 与畸形输入
	local deep = "SWEP.VElements = " .. string.rep("{", 40) .. string.rep("}", 40)
	local p_deep, e_deep = ParsePastedElementCode(deep)
	check(p_deep == nil, "2.9 excessive nesting depth (>32) rejected", e_deep)

	local big = "SWEP.VElements = { [\"a\"] = \"" .. string.rep("x", 520 * 1024) .. "\" }"
	local p_big, e_big = ParsePastedElementCode(big)
	check(p_big == nil, "2.10 oversized paste (>512KB) rejected", e_big)

	local p_nan, e_nan = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", pos = Vector(1e999, 0, 0) } }]])
	check(p_nan == nil, "2.11 non-finite number (1e999) rejected", e_nan)

	local p_uncl, e_uncl = ParsePastedElementCode([[SWEP.VElements = { ["x"] = { type = "Model", model = "unterminated } }]])
	check(p_uncl == nil, "2.12 unterminated string rejected", e_uncl)
end

-- ============================================================================
-- 3. swep_construction_kit/server.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	local activeWep = {
		_valid = true,
		IsValid = function(self) return self._valid end,
		EntIndex = function() return 42 end,
		GetClass = function() return "swep_construction_kit" end,
		ViewModel = "models/weapons/c_pistol.mdl",
		CurWorldModel = "models/weapons/w_pistol.mdl",
		ViewModelFOV = 70,
		SetModel = function(self, m) self.CurWorldModel = m end,
	}
	function GetSCKSWEP(pl) return activeWep end
	local sentLua = {}
	local vmState = { seq = nil, rate = nil }
	local vmObj = {
		_valid = true,
		IsValid = function(self) return self._valid end,
		SetWeaponModel = function() end,
		ResetSequenceInfo = function() end,
		SetCycle = function() end,
		SendViewModelMatchingSequence = function(self, s) vmState.seq = s end,
		SetPlaybackRate = function(self, r) vmState.rate = r end,
	}
	local lastScale = nil
	local ply = {
		_valid = true,
		_admin = true,
		IsValid = function(self) return self._valid end,
		IsAdmin = function(self) return self._admin end,
		GetViewModel = function() return vmObj end,
		SendLua = function(self, code) sentLua[#sentLua + 1] = code end,
		GetWeapons = function() return {} end,
		ChatPrint = function() end,
		SetModelScale = function(self, s) lastScale = s end,
	}
	local nonAdmin = {
		_valid = true,
		_admin = false,
		IsValid = function(self) return self._valid end,
		IsAdmin = function(self) return self._admin end,
		GetViewModel = function() return vmObj end,
		SendLua = function(self, code) sentLua[#sentLua + 1] = code end,
		GetWeapons = function() return {} end,
		ChatPrint = function() end,
		SetModelScale = function(self, s) lastScale = s end,
	}
	util.PrecacheModel = function() end

	SWEP = {}
	loadWeaponFile("swep_construction_kit/server.lua")()

	-- Non-admin must be rejected on swepck_* commands
	lastScale = nil
	reg.cmds["swepck_playermodelscale"](nonAdmin, "swepck_playermodelscale", { "2" })
	reg.cmds["swepck_viewmodel"](nonAdmin, "swepck_viewmodel", { "models/weapons/c_pistol" })
	check(lastScale == nil and #sentLua == 0, "3.0 non-admin rejected by swepck_* commands")

	-- Traversal path rejected even for admin
	sentLua = {}
	reg.cmds["swepck_viewmodel"](ply, "swepck_viewmodel", { "models/../secret" })
	reg.cmds["swepck_viewmodel"](ply, "swepck_viewmodel", { "sound/notamodel" })
	check(#sentLua == 0, "3.0b traversal / non-models/ path rejected by swepck_viewmodel")

	-- SendLua quoting test with quotes, backslash, newline
	local weird = 'models/a"b\\c\nd'
	reg.cmds["swepck_viewmodel"](ply, "swepck_viewmodel", { weird })
	local okCompile = true
	for _, code in ipairs(sentLua) do
		local c, cerr = loadstring(code)
		if not c then okCompile = false end
	end
	check(#sentLua >= 2 and okCompile, "3.1 swepck_viewmodel SendLua escapes quotes/backslash/newline into valid Lua")

	sentLua = {}
	reg.cmds["swepck_worldmodel"](ply, "swepck_worldmodel", { weird })
	local okW = true
	for _, code in ipairs(sentLua) do
		local c = loadstring(code)
		if not c then okW = false end
	end
	check(#sentLua >= 1 and okW, "3.2 swepck_worldmodel SendLua escapes special chars safely")

	-- Cmd_PlayAnimation finite & IsValid(vm)
	vmState.seq, vmState.rate = nil, nil
	reg.cmds["swepck_playanimation"](ply, "swepck_playanimation", { "nan", "1" })
	reg.cmds["swepck_playanimation"](ply, "swepck_playanimation", { "1", "inf" })
	check(vmState.seq == nil, "3.3 Cmd_PlayAnimation rejects NaN/Inf")

	reg.cmds["swepck_playanimation"](ply, "swepck_playanimation", { "3.9", "999" })
	check(vmState.seq == 3 and vmState.rate == 10, "3.4 Cmd_PlayAnimation floors seq and clamps playback to 10")

	vmObj._valid = false
	local okNoVm = pcall(reg.cmds["swepck_playanimation"], ply, "swepck_playanimation", { "1", "1" })
	check(okNoVm, "3.5 Cmd_PlayAnimation safe when vm invalid")
	vmObj._valid = true

	-- Cmd_ViewModelFOV
	activeWep.ViewModelFOV = 70
	reg.cmds["swepck_viewmodelfov"](ply, "swepck_viewmodelfov", { "nan" })
	reg.cmds["swepck_viewmodelfov"](ply, "swepck_viewmodelfov", { "huge" })
	check(activeWep.ViewModelFOV == 70, "3.6 Cmd_ViewModelFOV rejects NaN/non-number")
	reg.cmds["swepck_viewmodelfov"](ply, "swepck_viewmodelfov", { "500" })
	check(activeWep.ViewModelFOV == 179, "3.7 Cmd_ViewModelFOV clamps max to 179")
	reg.cmds["swepck_viewmodelfov"](ply, "swepck_viewmodelfov", { "-5" })
	check(activeWep.ViewModelFOV == 1, "3.8 Cmd_ViewModelFOV clamps min to 1")

	-- Cmd_PlayerModelScale
	lastScale = nil
	reg.cmds["swepck_playermodelscale"](ply, "swepck_playermodelscale", { "nan" })
	reg.cmds["swepck_playermodelscale"](ply, "swepck_playermodelscale", { "inf" })
	reg.cmds["swepck_playermodelscale"](ply, "swepck_playermodelscale", { "abc" })
	check(lastScale == nil, "3.9 Cmd_PlayerModelScale rejects NaN/Inf/nil")
	reg.cmds["swepck_playermodelscale"](ply, "swepck_playermodelscale", { "99" })
	check(lastScale == 5, "3.10 Cmd_PlayerModelScale clamps max to 5")
	reg.cmds["swepck_playermodelscale"](ply, "swepck_playermodelscale", { "-2" })
	check(lastScale == 0.1, "3.11 Cmd_PlayerModelScale clamps min to 0.1")
end

-- ============================================================================
-- 4. weapon_zs_base/cl_camera.lua
-- ============================================================================
do
	SERVER, CLIENT = false, true
	SWEP = {}
	loadWeaponFile("weapon_zs_base/cl_camera.lua")()

	-- NaN 初始值自愈 + 大后坐力 + ft=0.1
	local wep = setmetatable({
		CamFOVOffset = 0 / 0,
		CamFOV_Vel = 0 / 0,
		CamRecoilRollVal = 0 / 0,
		CamRecoilRollVel = 500,
		CamRecoilRollAcc = 500,
		CamRecoilCurrent = Angle(10, 0, 0),
		CamRecoilAngVel = Angle(200, 50, 0),
		CamRecoilAngAcc = Angle(100, 0, 0),
		GetClass = function() return "weapon_test" end,
	}, { __index = SWEP })

	frameTime = 0.1
	local allFinite = true
	for i = 1, 20 do
		frameNum = frameNum + 1
		local _, oa, ofov = wep:CalcView(nil, Vector(), Angle(85, 0, 0), 90)
		if oa then
			if not (isFinite(oa.p) and isFinite(oa.y) and isFinite(oa.r) and isFinite(ofov)) then
				allFinite = false
			end
			if oa.p > 89 or oa.p < -89 then
				allFinite = false
			end
		end
		if not (isFinite(wep.CamRecoilRollVel) and isFinite(wep.CamRecoilRollAcc)
			and isFinite(wep.CamFOVOffset) and isFinite(wep.CamFOV_Vel)) then
			allFinite = false
		end
		if math.abs(wep.CamFOVOffset) > 15 or math.abs(wep.CamFOV_Vel) > 100 then
			allFinite = false
		end
	end
	check(allFinite, "4.1 cl_camera heals NaN, bounds roll/FOV, and clamps outang.p to [-89,89] at ft=0.1")

	-- camMax 平滑过渡：比较 ft=0.089 vs ft=0.091 的滚转上限跳变
	local function sampleRollClamp(ftVal)
		frameNum = frameNum + 1
		frameTime = ftVal
		local w = setmetatable({
			CamRecoilRollVal = 50,
			CamRecoilRollVel = 0,
			CamRecoilRollAcc = 0,
			CamRecoilCurrent = Angle(0, 0, 0),
			GetClass = function() return "weapon_test" end,
		}, { __index = SWEP })
		w:CalcView(nil, Vector(), Angle(0, 0, 0), 90)
		return math.abs(w.CamRecoilRollVal)
	end
	local c089 = sampleRollClamp(0.089)
	local c091 = sampleRollClamp(0.091)
	check(math.abs(c089 - c091) < 2, "4.2 cl_camera camMax transitions smoothly across ft=0.09", string.format("0.089=%.2f 0.091=%.2f", c089, c091))
end

-- ============================================================================
-- 5. weapon_zs_base/sh_think.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	SWEP = {}
	loadWeaponFile("weapon_zs_base/sh_think.lua")()

	local w = setmetatable({
		last_shot_time = nil,
		ShotCount = 5,
		RecoilAccumUp = 10,
		RecoilAccumSide = -10,
		RecoilAmount = 0,
	}, { __index = SWEP })

	curTime = 50
	frameTime = 0.05
	local okNil = pcall(w.ThinkRecoil, w)
	check(okNil and w.ShotCount == 0, "5.1 ThinkRecoil handles nil last_shot_time without error")

	-- ft=0.15 and ft=0.3 exponential decay must keep sign and shrink (never flip/grow)
	local function checkDecay(ftVal)
		local w2 = setmetatable({
			last_shot_time = 0,
			RecoilAccumUp = 10,
			RecoilAccumSide = -10,
			RecoilAmount = 0,
		}, { __index = SWEP })
		frameTime = ftVal
		w2:ThinkRecoil()
		return w2.RecoilAccumUp > 0 and w2.RecoilAccumUp < 10
			and w2.RecoilAccumSide < 0 and w2.RecoilAccumSide > -10
	end
	check(checkDecay(0.15) and checkDecay(0.3), "5.2 ThinkRecoil exp decay never flips or grows at ft=0.15/0.3")
end

-- ============================================================================
-- 6. weapon_zs_demon.lua (N=10000 闪避率 ≈ 15%)
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	SWEP = { Primary = {} }
	GAMEMODE.AttachWeaponModifier = function() end
	loadWeaponFile("weapon_zs_demon.lua")()

	local evadeHook = reg.hooks.EntityTakeDamage and reg.hooks.EntityTakeDamage.DemonBlade_Evasion
	check(evadeHook ~= nil, "6.1 DemonBlade_Evasion hook registered")

	local demonWep = { _valid = true, IsValid = function() return true end, GetClass = function() return "weapon_zs_demon" end }
	local target = {
		_valid = true,
		IsValid = function() return true end,
		IsPlayer = function() return true end,
		Alive = function() return true end,
		GetActiveWeapon = function() return demonWep end,
		EmitSound = function() end,
	}

	math.randomseed(42)
	local evades = 0
	local N = 10000
	for i = 1, N do
		local dmg = reg.makeDmgInfo(100)
		evadeHook(target, dmg)
		if dmg:GetDamage() == 0 then evades = evades + 1 end
	end
	local rate = evades / N
	check(rate > 0.13 and rate < 0.17, "6.2 weapon_zs_demon evade rate near 15% (not 50%)", string.format("rate=%.4f", rate))
end

-- ============================================================================
-- 7. weapon_zs_hammer_r/init.lua (AutoRepair timer cleanup)
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	SWEP = {}
	loadWeaponFile("weapon_zs_hammer_r/init.lua")()

	local nailValid = true
	local trent = {
		_valid = true,
		IsValid = function(self) return self._valid end,
		GetMoveType = function() return 6 end,
		GetNailFrozen = function() return true end,
		IsProjectile = function() return false end,
		IsNailed = function() return true end,
		Nails = {},
		GetPropsInContraption = function() return 1 end,
		GetPhysicsObject = function() return { IsMoveable = function() return true end } end,
		GetChildren = function() return {} end,
		GetBarricadeHealth = function() return 50 end,
		GetMaxBarricadeHealth = function() return 100 end,
		GetBarricadeRepairs = function() return 20 end,
		SetBarricadeHealth = function(self, v) self._hp = v end,
		SetBarricadeRepairs = function(self, v) self._rep = v end,
	}
	trent._hp, trent._rep = 50, 20
	trent.GetBarricadeHealth = function(self) return self._hp end
	trent.GetBarricadeRepairs = function(self) return self._rep end
	trent.GetMaxHealth = function() return 100 end
	trent.Health = function() return 100 end
	trent.GetNails = function() return {} end

	local worldEnt = {
		_valid = false,
		IsValid = function() return false end,
		IsNailed = function() return false end,
	}

	local nail = {
		_valid = true,
		IsValid = function(self) return self._valid end,
		EntIndex = function(self) return self._valid and 77 or -1 end,
		SetActualOffset = function() end,
		SetPos = function() end,
		SetAngles = function() end,
		AttachTo = function() end,
		Spawn = function() end,
		SetDeployer = function() end,
		EmitSound = function() end,
	}
	ents = {
		Create = function() return nail end,
		FindByClass = function() return {} end,
	}
	table.Add = function(dest, src)
		for _, v in ipairs(src or {}) do dest[#dest + 1] = v end
		return dest
	end
	vecMeta.Angle = function() return Angle(0, 0, 0) end
	constraint = {
		FindConstraint = function() return nil end,
		Weld = function() return { DeleteOnRemove = function() end } end,
		FindConstraints = function() return {} end,
	}
	util.IsValidPhysicsObject = function() return true end
	GAMEMODE.EntityWouldBlockSpawn = function() return false end
	GAMEMODE.IsClassicMode = function() return false end
	MOVETYPE_VPHYSICS = 6
	MAT_GRATE, MAT_CLIP, MAT_GLASS = 1, 2, 3
	util.TraceLine = function() return { HitWorld = true, HitSky = false, MatType = 0, Entity = worldEnt, PhysicsBone = 0 } end

	local owner = {
		_valid = true,
		IsValid = function() return true end,
		SteamID = function() return "STEAM_0:0:999" end,
		GetBarricadeGhosting = function() return false end,
		CompensatedMeleeTrace = function() return { Fraction = 0.5, HitPos = Vector(0, 0, 0), Entity = trent, PhysicsBone = 0, MatType = 0 } end,
		GetAimVector = function() return Vector(1, 0, 0) end,
		DoAnimationEvent = function() end,
		PrintTranslatedMessage = function() end,
	}
	local wep = setmetatable({
		Primary = { Ammo = "nail" },
		MeleeRange = 64,
		MeleeSize = 1,
		GetOwner = function() return owner end,
		GetPrimaryAmmoCount = function() return 5 end,
		GetNextPrimaryFire = function() return 0 end,
		SetNextPrimaryFire = function() end,
		SendWeaponAnim = function() end,
		TakePrimaryAmmo = function() end,
	}, { __index = SWEP })

	curTime = 100
	wep:SecondaryAttack()
	local tObj = reg.timers["AutoRepair_77"]
	check(tObj ~= nil, "7.1 AutoRepair_77 timer created")

	-- Case A: nail invalid (EntIndex returns -1) must remove cached AutoRepair_77
	nail._valid = false
	tObj.fn()
	check(reg.timers["AutoRepair_77"] == nil, "7.2 invalid nail removes cached AutoRepair_77 (not -1)")

	-- Case B: repairAmount <= 0 stops timer
	nail._valid = true
	trent._hp, trent._rep = 50, 0
	wep:SecondaryAttack()
	tObj = reg.timers["AutoRepair_77"]
	tObj.fn()
	check(reg.timers["AutoRepair_77"] == nil, "7.3 repairAmount <= 0 removes AutoRepair timer")

	-- Case C: full health stops timer
	trent._hp, trent._rep = 100, 20
	wep:SecondaryAttack()
	tObj = reg.timers["AutoRepair_77"]
	tObj.fn()
	check(reg.timers["AutoRepair_77"] == nil, "7.4 full health removes AutoRepair timer")
end

-- ============================================================================
-- 8. weapon_zs_nailplacer/{init,shared}.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	GAMEMODE.LabourTime = 1
	GAMEMODE.AddNewRemantleBranch = function() end
	GAMEMODE.SetPrimaryWeaponModifier = function() end
	GAMEMODE.AttachWeaponModifier = function() end
	WEAPON_MODIFIER_MELEE_RANGE = 2
	SWEP = { Primary = {}, Secondary = {} }
	local spawnedProps = 0
	ents = {
		Create = function()
			spawnedProps = spawnedProps + 1
			return {
				_valid = true,
				IsValid = function() return true end,
				SetModel = function() end,
				SetModelScale = function() end,
				SetPos = function() end,
				SetAngles = function() end,
				Spawn = function() end,
				Activate = function() end,
				SetColor = function() end,
				SetRenderMode = function() end,
				GetDefaultBarricadeHealth = function() return 100 end,
			}
		end,
		FindByClass = function() return {} end,
	}
	loadWeaponFile("weapon_zs_nailplacer/init.lua")()

	local adminPly = {
		_valid = true,
		_admin = true,
		IsValid = function() return true end,
		IsAdmin = function() return true end,
		SteamID = function() return "STEAM_0:0:1111" end,
		GetActiveWeapon = function()
			return {
				_valid = true,
				IsValid = function() return true end,
				GetClass = function() return "weapon_zs_nailplacer" end,
				CanUseNailPlacer = function() return true end,
			}
		end,
		GetShootPos = function() return Vector(0, 0, 0) end,
	}

	local spawnHandler = reg.netRecv[NET_MSG.NAILPLACER_SPAWN]
	check(spawnHandler ~= nil, "8.1 NAILPLACER_SPAWN registered")

	local function sendSpawn(model, pos, ang, scale)
		curTime = curTime + 1
		net.ClearQueue()
		net.AddQueue(model)
		net.AddQueue(pos)
		net.AddQueue(ang)
		net.AddQueue(scale)
		net.AddQueue(Color(255, 255, 255, 255))
		net.AddQueue(1)
		spawnHandler(0, adminPly)
	end

	sendSpawn("models/props/ok.mdl", Vector(0 / 0, 0, 0), Angle(0, 0, 0), 1)
	check(spawnedProps == 0, "8.2 NaN pos rejected")

	sendSpawn("models/props/ok.mdl", Vector(0, 0, 0), Angle(0, 0 / 0, 0), 1)
	check(spawnedProps == 0, "8.3 NaN angle rejected")

	sendSpawn("sound/bad.mdl", Vector(0, 0, 0), Angle(0, 0, 0), 1)
	check(spawnedProps == 0, "8.4 non-models/ prefix rejected")

	sendSpawn("models/../bad.mdl", Vector(0, 0, 0), Angle(0, 0, 0), 1)
	check(spawnedProps == 0, "8.5 path traversal '..' rejected")

	sendSpawn("models/props/ok.mdl", Vector(10, 0, 0), Angle(0, 45, 0), 0 / 0)
	check(spawnedProps == 1, "8.6 valid model with NaN scale defaults safely to 1 and spawns")

	-- shared.lua RemoveNextNail retry cap (32) + invalid owner safety
	local reg2 = resetRegistries()
	SWEP = { Primary = {}, Secondary = {} }
	local fakeNail = {
		_valid = true,
		IsValid = function() return true end,
		GetParent = function(self) return self.parent end,
	}
	local fakeParent = {
		_valid = true,
		IsValid = function() return true end,
		EntIndex = function() return 10 end,
		GetFirstNail = function() return fakeNail end,
		RemoveNail = function() return true end, -- 模拟钉子永远清不掉
		SetMaxBarricadeHealth = function() end,
		SetBarricadeHealth = function() end,
		SetBarricadeRepairs = function() end,
		SetNailFrozen = function() end,
		SetMoveType = function() end,
		SetHealth = function() end,
		SetMaxHealth = function() end,
		GetDefaultBarricadeHealth = function() return 100 end,
		GetPhysicsObject = function() return nil end,
		CollisionRulesChanged = function() end,
	}
	fakeNail.parent = fakeParent
	ents = { FindByClass = function() return { fakeNail } end }
	constraint = { FindConstraints = function() return {} end }

	loadWeaponFile("weapon_zs_nailplacer/shared.lua")()
	local npWep = setmetatable({
		StartReload = 0,
		GetOwner = function()
			return {
				_valid = true,
				_admin = true,
				IsValid = function() return true end,
				IsAdmin = function() return true end,
				KeyDown = function() return true end,
				PrintTranslatedMessage = function() end,
			}
		end,
	}, { __index = SWEP })

	curTime = 10
	npWep:Think()
	local steps = 0
	while #reg2.simpleTimers > 0 and steps < 200 do
		local t = table.remove(reg2.simpleTimers, 1)
		t.fn()
		steps = steps + 1
	end
	check(steps < 100, "8.7 RemoveNextNail terminates at retry cap (32)", "steps=" .. steps)

	-- invalid owner in Think clears StartReload cleanly
	npWep.StartReload = 1
	npWep.GetOwner = function() return { _valid = false, IsValid = function() return false end } end
	local okThink = pcall(npWep.Think, npWep)
	check(okThink and npWep.StartReload == nil, "8.8 nailplacer Think handles invalid owner")
end

-- ============================================================================
-- 9. weapon_zs_buffgun.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	SWEP = { Primary = {} }
	loadWeaponFile("weapon_zs_buffgun.lua")()

	local admin = { _valid = true, _admin = true, IsValid = function() return true end }
	local wep = setmetatable({
		_valid = true,
		IsValid = function() return true end,
		GetClass = function() return "weapon_zs_buffgun" end,
		GetOwner = function() return admin end,
		SetDTString = function() end,
		SetDTFloat = function() end,
	}, { __index = SWEP })

	local handler = reg.netRecv[NET_MSG.BUFFGUN_SELECT]
	net.ClearQueue(); net.AddQueue(wep); net.AddQueue("poison"); net.AddQueue(-1)
	handler(0, admin)
	check(wep.BuffStatus == nil, "9.1 buffgun rejects poison with duration -1")

	net.ClearQueue(); net.AddQueue(wep); net.AddQueue("bleed"); net.AddQueue(-1)
	handler(0, admin)
	check(wep.BuffStatus == nil, "9.2 buffgun rejects bleed with duration -1")

	net.ClearQueue(); net.AddQueue(wep); net.AddQueue("poison"); net.AddQueue(10)
	handler(0, admin)
	check(wep.BuffStatus == "poison" and wep.BuffDuration == 10, "9.3 buffgun accepts valid poison duration 10")
end

-- ============================================================================
-- 10. weapon_zs_howler.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	SWEP = { Primary = {}, Secondary = {}, BaseClass = { Think = function() end } }
	local victim = {
		_valid = true,
		_alive = true,
		_mt = MOVETYPE_NOCLIP,
		IsValid = function(self) return self._valid end,
		IsValidLivingHuman = function(self) return self._valid and self._alive end,
		Alive = function(self) return self._alive end,
		WorldSpaceCenter = function() return Vector(0, 0, 0) end,
		GetMoveType = function(self) return self._mt end,
		SetMoveType = function(self, mt) self._mt = mt end,
		SetNWBool = function(self, k, v) self[k] = v end,
		GiveStatus = function() end,
	}
	WorldVisible = function() return true end
	ents = { FindInSphere = function() return { victim } end }
	loadWeaponFile("weapon_zs_howler.lua")()

	local owner = {
		_valid = true,
		IsValid = function() return true end,
		GetPos = function() return Vector(0, 0, 0) end,
		WorldSpaceCenter = function() return Vector(0, 0, 0) end,
		DoAnimationEvent = function() end,
		EmitSound = function() end,
	}
	local hw = setmetatable({
		GetOwner = function() return owner end,
		GetNextPrimaryFire = function() return 0 end,
		GetNextSecondaryFire = function() return 0 end,
		GetNextHowl = function() return 0 end,
		SetNextPrimaryFire = function() end,
		SetNextSecondaryFire = function() return end,
		SetNextHowl = function() end,
		SetBattlecry = function() end,
		GetBattlecry = function() return curTime + 5 end,
	}, { __index = SWEP })

	curTime = 100
	hw:SecondaryAttack()
	local firstTimer = reg.simpleTimers[#reg.simpleTimers]

	-- Overlapping second howl 1s later
	curTime = 101
	hw:SecondaryAttack()
	local secondTimer = reg.simpleTimers[#reg.simpleTimers]

	-- First timer fires at t=101.5: must NOT unlock yet
	curTime = 101.5
	firstTimer.fn()
	check(victim:GetMoveType() == MOVETYPE_NONE and victim.NoAttack == true,
		"10.1 overlapping howl does not unlock prematurely")

	-- Second timer fires at t=102.5: restores original MOVETYPE_NOCLIP
	curTime = 102.5
	secondTimer.fn()
	check(victim:GetMoveType() == MOVETYPE_NOCLIP and victim.NoAttack == false,
		"10.2 second howl restores original movetype and clears NoAttack")

	-- Dead victim must not have movetype overwritten
	victim._alive = true
	curTime = 110
	hw:SecondaryAttack()
	local deadTimer = reg.simpleTimers[#reg.simpleTimers]
	victim._alive = false
	victim._mt = 99
	curTime = 111.5
	deadTimer.fn()
	check(victim:GetMoveType() == 99, "10.3 dead victim movetype not overwritten")

	-- Think with invalid owner
	hw.GetOwner = function() return { _valid = false, IsValid = function() return false end } end
	hw.BattlecryInterval = 0
	local okThink = pcall(hw.Think, hw)
	check(okThink, "10.4 howler Think safe with invalid owner")
end

-- ============================================================================
-- 11. weapon_zs_energysword_dasher.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	SWEP = { Primary = {}, Secondary = { Delay = 10 } }
	loadWeaponFile("weapon_zs_energysword_dasher.lua")()

	local function makeDashPlayer(idx)
		return {
			_valid = true,
			_grav = 1,
			_fric = 1,
			IsValid = function() return true end,
			EntIndex = function() return idx end,
			GetEyeTrace = function() return { Normal = Vector(1, 0, 0) } end,
			GetAngles = function() return Angle(0, 0, 0) end,
			GetVelocity = function() return Vector(0, 0, 0) end,
			IsHolding = function() return false end,
			GetBarricadeGhosting = function() return false end,
			SetAnimation = function() end,
			SetGroundEntity = function() end,
			SetLocalVelocity = function() end,
			SetGravity = function(self, g) self._grav = g end,
			SetFriction = function(self, f) self._fric = f end,
		}
	end
	local function makeSword(ply)
		return setmetatable({
			_valid = true,
			Weapon = { SendWeaponAnim = function() end },
			IsValid = function(self) return self._valid end,
			GetOwner = function() return ply end,
			GetNextSecondaryFire = function() return 0 end,
			SetNextSecondaryFire = function() end,
			EmitSound = function() end,
		}, { __index = SWEP })
	end

	local p1, p2 = makeDashPlayer(11), makeDashPlayer(22)
	local s1, s2 = makeSword(p1), makeSword(p2)
	s1:SecondaryAttack()
	local t1 = reg.simpleTimers[#reg.simpleTimers]
	s2:SecondaryAttack()
	local t2 = reg.simpleTimers[#reg.simpleTimers]

	local deathHooks = reg.hooks.DoPlayerDeath or {}
	local hookCount = 0
	for _ in pairs(deathHooks) do hookCount = hookCount + 1 end
	check(hookCount == 2, "11.1 two dashing players keep separate DoPlayerDeath hooks", "count=" .. hookCount)

	-- Weapon removed before timer fires: player gravity/friction still reset
	s1._valid = false
	t1.fn()
	check(p1._grav == 1 and p1._fric == 1, "11.2 gravity/friction restored even after weapon removed")
	check(p2._grav == 0.2 and p2._fric == 0.01, "11.3 second player unaffected while still dashing")
	t2.fn()
	check(p2._grav == 1 and p2._fric == 1, "11.4 second player restored after timer")
end

-- ============================================================================
-- 12. weapon_zs_t_theworld.lua & weapon_zs_theworld_humans.lua
-- ============================================================================
do
	-- Client hook names must not collide
	SERVER, CLIENT = false, true
	local regC = resetRegistries()
	SWEP = {}
	loadWeaponFile("weapon_zs_t_theworld.lua")()
	loadWeaponFile("weapon_zs_theworld_humans.lua")()
	local rHooks = regC.hooks.RenderScreenspaceEffects or {}
	check(rHooks.TheWorldTGrayEffect ~= nil and rHooks.TheWorldHumansGrayEffect ~= nil,
		"12.1 client RenderScreenspaceEffects hook names do not collide")

	-- Server freeze protection + original attacker preservation
	SERVER, CLIENT = true, false
	local regS = resetRegistries()
	SWEP = {}
	loadWeaponFile("weapon_zs_t_theworld.lua")()

	local recordedDmg = {}
	local function makePly(idx, alreadyFrozen)
		return {
			_valid = true,
			_frozen = alreadyFrozen or false,
			IsValid = function() return true end,
			IsPlayer = function() return true end,
			IsBot = function() return true end,
			EntIndex = function() return idx end,
			EmitSound = function() end,
			GetStatus = function() return nil end,
			IsFlagSet = function(self, f) return f == FL_FROZEN and self._frozen end,
			Freeze = function(self, b) self._frozen = b end,
			TakeDamageInfo = function(self, d) recordedDmg[#recordedDmg + 1] = { ply = idx, attacker = d:GetAttacker(), amt = d:GetDamage(), dtype = d:GetDamageType() } end,
		}
	end
	local owner = makePly(1, false)
	local preFrozen = makePly(2, true)
	local normalVic = makePly(3, false)
	player = { GetAll = function() return { owner, preFrozen, normalVic } end }
	local tw = setmetatable({
		CanPrimaryAttack = function() return true end,
		SetNextPrimaryFire = function() end,
		GetOwner = function() return owner end,
	}, { __index = SWEP })

	tw:PrimaryAttack()
	local dmgHook
	for _, fn in pairs(regS.hooks.EntityTakeDamage or {}) do dmgHook = fn end
	local thirdParty = { _valid = true, IsValid = function() return true end }
	dmgHook(normalVic, regS.makeDmgInfo(42, thirdParty, thirdParty, DMG_BULLET))

	regS.simpleTimers[#regS.simpleTimers].fn()
	check(preFrozen._frozen == true, "12.2 pre-frozen player is NOT unfrozen when time-stop ends")
	check(normalVic._frozen == false, "12.3 player frozen by time-stop IS unfrozen")
	check(#recordedDmg == 1 and recordedDmg[1].attacker == thirdParty and recordedDmg[1].amt == 42 and recordedDmg[1].dtype == DMG_BULLET,
		"12.4 buffered damage preserves original attacker/amount/dmgtype")
end

-- ============================================================================
-- 13. weapon_zs_teleportationdagger.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	resetRegistries()
	SWEP = { Primary = {}, Secondary = {} }
	GAMEMODE.AttachWeaponModifier = function() end
	loadWeaponFile("weapon_zs_teleportationdagger.lua")()

	local p1 = {
		_valid = true,
		_alive = true,
		_pos = Vector(10, 20, 30),
		_ang = Angle(5, 6, 0),
		IsValid = function() return true end,
		Alive = function(self) return self._alive end,
		GetPos = function(self) return self._pos end,
		SetPos = function(self, p) self._pos = p end,
		EyeAngles = function(self) return self._ang end,
		SetEyeAngles = function(self, a) self._ang = a end,
		EmitSound = function() end,
		ChatPrint = function() end,
	}
	local p2 = {
		_valid = true,
		_alive = true,
		_pos = Vector(900, 900, 900),
		_ang = Angle(0, 0, 0),
		IsValid = function() return true end,
		Alive = function(self) return self._alive end,
		GetPos = function(self) return self._pos end,
		SetPos = function(self, p) self._pos = p end,
		EyeAngles = function(self) return self._ang end,
		SetEyeAngles = function(self, a) self._ang = a end,
		EmitSound = function() end,
		ChatPrint = function() end,
	}
	local curOwner = p1
	local dag = setmetatable({ GetOwner = function() return curOwner end }, { __index = SWEP })

	curTime = 10
	dag:Reload()
	check(dag.StoredPosition and dag.StoredPosition.pos.x == 10, "13.1 owner 1 stores position")

	-- Transfer to owner 2: old position (10,20,30) must be cleared, NOT teleported to
	curOwner = p2
	curTime = 12
	dag:Reload()
	check(p2._pos.x == 900 and dag.StoredPosition.owner == p2 and dag.StoredPosition.pos.x == 900,
		"13.2 transferring weapon clears previous owner's stored position and does not teleport p2")

	-- Dead owner cannot teleport
	curTime = 14
	dag:Reload() -- p2 stores (900,900,900)
	p2._pos = Vector(0, 0, 0)
	p2._alive = false
	curTime = 16
	dag:Reload()
	check(p2._pos.x == 0, "13.3 dead owner cannot teleport")
end

-- ============================================================================
-- 14. weapon_zs_hook.lua / weapon_zs_crackedbottle.lua / weapon_zs_electrohammer.lua
-- ============================================================================
do
	SERVER, CLIENT = true, false
	local reg = resetRegistries()
	GAMEMODE.LabourTime = 1
	GAMEMODE.AddNewRemantleBranch = function() end
	GAMEMODE.SetPrimaryWeaponModifier = function() end
	GAMEMODE.AttachWeaponModifier = function() end
	WEAPON_MODIFIER_MELEE_RANGE = 2
	SWEP = { Primary = {}, Secondary = {} }
	ents = {
		Create = function() return { _valid = false, IsValid = function() return false end } end,
	}
	loadWeaponFile("weapon_zs_hook.lua")()

	local hookWep = setmetatable({
		_valid = true,
		MeleeDamage = 10,
		IsValid = function(self) return self._valid end,
		GetClass = function() return "weapon_zs_hook" end,
		GetOwner = function() return { _valid = false, IsValid = function() return false end, EyeAngles = function() return Angle(0, 0, 0) end } end,
	}, { __index = SWEP })
	local hit = { _valid = true, IsValid = function() return true end, IsPlayer = function() return true end, Health = function() return 100 end }
	hookWep:OnMeleeHit(hit, nil, { HitPos = Vector(0, 0, 0) })
	local okHook = pcall(reg.simpleTimers[#reg.simpleTimers].fn)
	check(okHook, "14.1 weapon_zs_hook timer safe with invalid owner")

	-- crackedbottle
	local reg2 = resetRegistries()
	SWEP = { Primary = {}, Secondary = {} }
	loadWeaponFile("weapon_zs_crackedbottle.lua")()
	local bottle = setmetatable({
		_valid = false,
		IsValid = function(self) return self._valid end,
		GetClass = function() return "weapon_zs_crackedbottle" end,
		GetOwner = function() error("must not call GetOwner when invalid") end,
	}, { __index = SWEP })
	bottle:OnMeleeHit(hit, nil)
	local okBottle = pcall(reg2.simpleTimers[#reg2.simpleTimers].fn)
	check(okBottle, "14.2 weapon_zs_crackedbottle timer safe when weapon invalid")

	-- electrohammer UseSkill with invalid viewmodel + OnMeleeHit with invalid hitent
	local reg3 = resetRegistries()
	SWEP = { Primary = {}, Secondary = { Ammo = "pulse", Delay = 20 } }
	GAMEMODE.SetPrimaryWeaponModifier = function() end
	GAMEMODE.AttachWeaponModifier = function() end
	local healedTarget = nil
	gamemode.Call = function(name, owner, ent)
		if name == "PlayerRepairedObject" then healedTarget = ent end
		return true
	end
	local validTarget = {
		_valid = true,
		IsValid = function() return true end,
		IsNailed = function() return true end,
		GetPos = function() return Vector(5, 5, 5) end,
		NearestPoint = function() return Vector(5, 5, 5) end,
		GetBarricadeHealth = function() return 50 end,
		GetMaxBarricadeHealth = function() return 100 end,
		GetBarricadeRepairs = function() return 30 end,
		SetBarricadeHealth = function() end,
		SetBarricadeRepairs = function() end,
		EmitSound = function() end,
	}
	ents = {
		FindInSphere = function() return { validTarget } end,
		Create = function() return { _valid = false, IsValid = function() return false end } end,
	}
	WorldVisible = function() return true end
	loadWeaponFile("weapon_zs_electrohammer.lua")()

	local eOwner = {
		_valid = true,
		IsValid = function() return true end,
		GetAmmoCount = function() return 100 end,
		IsHolding = function() return false end,
		GetBarricadeGhosting = function() return false end,
		CompensatedMeleeTrace = function() return { HitPos = Vector(0, 0, 0), HitNormal = Vector(0, 0, 1) } end,
		DoAnimationEvent = function() end,
		GetViewModel = function() return { _valid = false, IsValid = function() return false end } end,
		RemoveAmmo = function() end,
	}
	local eWep = setmetatable({
		_valid = true,
		HealStrength = 1,
		Radius = 100,
		MeleeSize = 1,
		GetPos = function() return Vector(0, 0, 0) end,
		GetOwner = function() return eOwner end,
		GetNextSecondaryFire = function() return 0 end,
		SetNextPrimaryFire = function() end,
		SetNextSecondaryFire = function() end,
		SendWeaponAnim = function() end,
	}, { __index = SWEP })

	local okHit = pcall(eWep.OnMeleeHit, eWep, nil, nil, { HitNormal = Vector(0, 0, 1) })
	check(okHit and healedTarget == validTarget, "14.3 electrohammer OnMeleeHit uses target (safe with nil hitent)")

	local okSkill = pcall(eWep.UseSkill, eWep)
	local okSkillTimer = true
	if #reg3.simpleTimers > 0 then
		okSkillTimer = pcall(reg3.simpleTimers[#reg3.simpleTimers].fn)
	end
	check(okSkill and okSkillTimer, "14.4 electrohammer UseSkill safe when viewmodel invalid")

	-- electrohammer pulse < 60 must refuse cast
	local skillSpawned = 0
	ents.Create = function()
		skillSpawned = skillSpawned + 1
		return { _valid = true, IsValid = function() return true end, SetPos = function() end, SetOwner = function() end, Spawn = function() end, EmitSound = function() end }
	end
	eOwner.GetAmmoCount = function() return 59 end
	eOwner.EmitSound = function() end
	eWep:UseSkill()
	check(skillSpawned == 0, "14.5 electrohammer refuses nanite cloud with <60 pulse ammo")

	-- weapon_zs_longsword_z safe when IsBoss / SetPlayerClass missing
	local reg4 = resetRegistries()
	SWEP = { Primary = {}, Secondary = {} }
	local fakeCand = {
		_valid = true,
		IsValid = function() return true end,
		Team = function() return TEAM_SURVIVOR end,
		Alive = function() return true end,
		GetClass = function() return "player" end,
	}
	player = { GetAll = function() return { fakeCand } end }
	loadWeaponFile("weapon_zs_longsword_z.lua")()
	local lsz = setmetatable({
		GetOwner = function() return { _valid = true, IsValid = function() return true end } end,
	}, { __index = SWEP })
	local okLSZ = pcall(lsz.SecondaryAttack, lsz)
	check(okLSZ, "14.6 weapon_zs_longsword_z safe when IsBoss/SetPlayerClass undefined")

	-- weapon_zs_hero_awp hook targets weapon_zs_hero_awp (not weapon_zs_stm4)
	local reg5 = resetRegistries()
	SWEP = { Primary = {}, Secondary = {} }
	sound = { Add = function() end }
	loadWeaponFile("weapon_zs_hero_awp.lua")()
	check(reg5.hooks.EntityTakeDamage and reg5.hooks.EntityTakeDamage.HeroAWPTrackDamage ~= nil
		and reg5.hooks.EntityTakeDamage.InfernoAUGTrackDamage == nil,
		"14.7 weapon_zs_hero_awp registers HeroAWPTrackDamage hook")
	local awpWep = {
		_valid = true,
		_called = false,
		IsValid = function() return true end,
		GetClass = function() return "weapon_zs_hero_awp" end,
		EntityTakeDamage = function(self) self._called = true end,
	}
	local awpOwner = {
		_valid = true,
		IsValid = function() return true end,
		IsPlayer = function() return true end,
		GetActiveWeapon = function() return awpWep end,
	}
	reg5.hooks.EntityTakeDamage.HeroAWPTrackDamage(fakeCand, reg5.makeDmgInfo(50, awpOwner, awpWep, DMG_BULLET))
	check(awpWep._called == true, "14.8 HeroAWPTrackDamage dispatches to weapon_zs_hero_awp")
end

-- ============================================================================
-- 汇总
-- ============================================================================
print(string.format("\nSUMMARY  pass=%d  fail=%d", passes, failures))
if failures > 0 then os.exit(1) end
