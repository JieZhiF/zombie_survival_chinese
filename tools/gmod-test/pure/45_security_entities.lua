--[[
    entities & effects 安全与缺陷回归纯逻辑测试

    游戏内位置：无头本地单测，执行 `luajit tools/gmod-test/pure/45_security_entities.lua`
    文件位置：
        本文件    tools/gmod-test/pure/45_security_entities.lua  批次 E 修复全量离线回归断言
        关联      gamemodes/zombiesurvival/entities/entities/    被测实体脚本
                  gamemodes/zombiesurvival/entities/effects/     被测特效脚本
    区域：
        1 GLua 最小桩环境  2 打包竞态与 18 个部署物 OnPackedUp
        3 prop_remantler / _zs_rotateang / prop_weapon / prop_ammo
        4 prop_tv / status_chaos / effects/flechette_charge
        5 Low 修复与共享/粒子泄漏抽测
]]

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local ENT_DIR = here .. "/../../../gamemodes/zombiesurvival/entities/entities"
local EFF_DIR = here .. "/../../../gamemodes/zombiesurvival/entities/effects"

local failures = 0
local passes = 0
local function check(cond, name, detail)
	if not cond then
		failures = failures + 1
		io.stderr:write("FAIL  " .. name .. (detail and (" (" .. tostring(detail) .. ")") or "") .. "\n")
	else
		passes = passes + 1
		print("PASS  " .. name)
	end
end

-- ============================================================================
-- 1. GLua 最小桩环境与加载助手
-- ============================================================================
TEAM_UNDEAD = 3
TEAM_HUMAN = 4
SIMPLE_USE = 3
SOLID_VPHYSICS = 6
SOLID_BBOX = 2
MOVETYPE_NONE = 0
COLLISION_GROUP_WORLD = 20
COLLISION_GROUP_DEBRIS_TRIGGER = 2
COLLISION_GROUP_PASSABLE_DOOR = 15
RENDERGROUP_TRANSLUCENT = 7
RENDERGROUP_OPAQUE = 6
HUD_PRINTTALK = 3
ACT_GMOD_GESTURE_ITEM_GIVE = 1
DMG_ALWAYSGIB = 8192
INVCAT_TRINKETS = 1
NET_MSG = {
	AMMOPICKUP = "ZS_AMMOPICKUP",
	REMANTLERCONTENT = "ZS_REMANTLERCONTENT",
	TVCAMERA = "ZS_TVCAMERA",
}
COLOR_RED = { r = 255, g = 0, b = 0, a = 255 }
COLOR_WHITE = { r = 255, g = 255, b = 255, a = 255 }
COLOR_DARKBLUE = { r = 0, g = 0, b = 128, a = 255 }
COLOR_HURT = { r = 255, g = 60, b = 60, a = 255 }
COLOR_GREEN = { r = 0, g = 255, b = 0, a = 255 }
COLOR_GRAY = { r = 180, g = 180, b = 180, a = 255 }
COLOR_LBLUE = { r = 100, g = 180, b = 255, a = 255 }

local curTime = 100.0
local frameTime = 0.016
function CurTime() return curTime end
function FrameTime() return frameTime end
function RealTime() return curTime end
function AddCSLuaFile() end
function INC_SERVER() end
function INC_CLIENT() end
function ErrorNoHalt() end
function Msg() end
function MsgN() end
function tonumbersafe(v)
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then return nil end
	return n
end
function IsValid(x)
	return x ~= nil and x ~= false and (type(x) ~= "table" or x._valid ~= false)
end

-- math 扩展
function math.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end
function math.NormalizeAngle(a)
	return (a + 180) % 360 - 180
end
function math.Rand(a, b)
	return (a + b) * 0.5
end

-- string 扩展
function string.Explode(sep, str)
	local t = {}
	if str == "" then return { "" } end
	local pos = 1
	while true do
		local s, e = str:find(sep, pos, true)
		if not s then
			t[#t + 1] = str:sub(pos)
			break
		end
		t[#t + 1] = str:sub(pos, s - 1)
		pos = e + 1
	end
	return t
end
function string.Trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- table 扩展
function table.HasValue(t, val)
	for _, v in pairs(t) do
		if v == val then return true end
	end
	return false
end

-- Vector / Angle / Color
local vecMeta = {}
vecMeta.__index = vecMeta
function vecMeta:DistToSqr(o)
	local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z
	return dx * dx + dy * dy + dz * dz
end
function vecMeta:LengthSqr()
	return self.x * self.x + self.y * self.y + self.z * self.z
end
function vecMeta:Length()
	return math.sqrt(self:LengthSqr())
end
function vecMeta:GetNormalized()
	local l = self:Length()
	if l == 0 then return Vector(0, 0, 0) end
	return Vector(self.x / l, self.y / l, self.z / l)
end
vecMeta.GetNormal = vecMeta.GetNormalized
function vecMeta:Dot(o)
	return self.x * o.x + self.y * o.y + self.z * o.z
end
function vecMeta:Angle()
	return Angle(0, 0, 0)
end
function vecMeta.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vecMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vecMeta.__mul(a, s)
	if type(a) == "number" then return Vector(s.x * a, s.y * a, s.z * a) end
	return Vector(a.x * s, a.y * s, a.z * s)
end
function vecMeta.__div(a, s) return Vector(a.x / s, a.y / s, a.z / s) end
function vecMeta.__unm(a) return Vector(-a.x, -a.y, -a.z) end

function Vector(x, y, z)
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vecMeta)
end
function VectorRand()
	return Vector(0.5, 0.5, 0.5)
end
vector_origin = Vector(0, 0, 0)

local angMeta = {}
angMeta.__index = angMeta
function angMeta:Forward() return Vector(1, 0, 0) end
function angMeta:Right() return Vector(0, 1, 0) end
function angMeta:Up() return Vector(0, 0, 1) end
function angMeta:RotateAroundAxis() end
function angMeta.__sub(a, b) return Angle(a.p - b.p, a.y - b.y, a.r - b.r) end
function angMeta.__add(a, b) return Angle(a.p + b.p, a.y + b.y, a.r + b.r) end

function Angle(p, y, r)
	return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, angMeta)
end
angle_zero = Angle(0, 0, 0)

function Color(r, g, b, a)
	return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 }
end
color_white = Color(255, 255, 255, 255)

-- 全局记录器
local hooks = {}
local hookRemoved = {}
local concommands = {}
local netReceivers = {}
local netLog = {}
local createdEnts = {}
local entitiesByClass = {}
local worldVisibleCalls = {}
local gamemodeCalls = {}
local activeLocalPlayer = nil
local currentRT = "SCREEN_RT"
local renderState = { rt = "SCREEN_RT", renderViewCalls = 0, shouldError = false, drawSpriteColors = {} }
local particleLog = { created = 0, finished = 0, addReturnNil = false }

local function resetGlobals()
	hooks = {}
	hookRemoved = {}
	concommands = {}
	netReceivers = {}
	netLog = {}
	createdEnts = {}
	entitiesByClass = {}
	worldVisibleCalls = {}
	gamemodeCalls = {}
	currentRT = "SCREEN_RT"
	renderState = { rt = "SCREEN_RT", renderViewCalls = 0, shouldError = false, drawSpriteColors = {} }
	particleLog = { created = 0, finished = 0, addReturnNil = false }
	FROM_CAMERA = nil
	MyCamera = NULL
end

NULL = setmetatable({
	_valid = false,
	_isNull = true,
	IsValid = function() return false end,
	IsPlayer = function() return false end,
	IsProjectile = function() return false end,
	GetClass = function() return "" end,
}, {
	__eq = function(a, b) return a._isNull and type(b) == "table" and b._isNull end,
})

function LocalPlayer() return activeLocalPlayer or NULL end
function EyePos() return Vector(0, 0, 64) end

hook = {
	Add = function(name, id, fn)
		hooks[name] = hooks[name] or {}
		hooks[name][id] = fn
	end,
	Remove = function(name, id)
		hookRemoved[#hookRemoved + 1] = { name = name, id = id }
		if hooks[name] then hooks[name][id] = nil end
	end,
}

concommand = {
	Add = function(name, fn) concommands[name] = fn end,
}

local curNetMsg = nil
net = {
	Receive = function(name, fn) netReceivers[name] = fn end,
	Start = function(name)
		curNetMsg = { name = name, uints = {}, strings = {}, ents = {} }
		netLog[#netLog + 1] = curNetMsg
	end,
	WriteUInt = function(val, bits) curNetMsg.uints[#curNetMsg.uints + 1] = { val = val, bits = bits } end,
	WriteString = function(val) curNetMsg.strings[#curNetMsg.strings + 1] = val end,
	WriteEntity = function(val) curNetMsg.ents[#curNetMsg.ents + 1] = val end,
	Send = function(pl) curNetMsg.target = pl end,
	ReadEntity = function() return net._nextEnt or NULL end,
	ReadString = function() return net._nextStr or "" end,
}

ents = {
	FindByClass = function(cls) return entitiesByClass[cls] or {} end,
	Create = function(cls)
		local e = {
			_valid = true,
			_class = cls,
			_removed = false,
			IsValid = function(s) return s._valid and not s._removed end,
			Remove = function(s) s._removed = true; s._valid = false end,
			SetModel = function() end,
			SetMaterial = function() end,
			SetAngles = function() end,
			SetPos = function() end,
			SetSkin = function() end,
			SetColor = function() end,
			SetOwner = function() end,
			SetParent = function() end,
			SetFreezeMode = function() end,
			GetPhysicsObject = function() return NULL end,
			Spawn = function() end,
			Fire = function() end,
			SetInventoryItemType = function(s, t)
				if s._rejectInv then return false end
				return true
			end,
		}
		createdEnts[#createdEnts + 1] = e
		return e
	end,
}

scripted_ents = {
	Register = function() end,
	IsBasedOn = function(cls, base)
		if base == "prop_deployablehitbox" then
			return cls == "prop_hitbox_gunturret" or cls == "prop_hitbox_camera"
		end
		return false
	end,
	Get = function()
		return {
			MaxSpeed = 200,
			Acceleration = 300,
			CarryMass = 100,
			HitDamage = 20,
		}
	end,
}

weapons = {
	Get = function(cls)
		if weapons._map then return weapons._map[cls] end
		return nil
	end,
}

GAMEMODE = {
	AmmoCache = { smg1 = 60, ar2 = 60, pulse = 50 },
	ZombieClasses = {
		{ Index = 1, Name = "Zombie" },
		{ Index = 2, Name = "Fast Zombie" },
		{ Index = 3, Name = "Poison Zombie" },
	},
	HumanXPMulti = 1,
	ZombieXPMulti = 1,
	GetWave = function() return 1 end,
}

gamemode = {
	Call = function(name, ...)
		gamemodeCalls[#gamemodeCalls + 1] = { name = name, args = { ... } }
		if gamemode._override and gamemode._override[name] then
			return gamemode._override[name](...)
		end
		return false
	end,
}

player = {
	GetAll = function() return player._all or {} end,
}

function WorldVisible(a, b)
	worldVisibleCalls[#worldVisibleCalls + 1] = { a = a, b = b }
	return true
end

util = {
	Effect = function() end,
	BlastDamagePlayer = function() end,
	TraceLine = function() return { Hit = false, Entity = NULL } end,
	PrecacheSound = function() end,
}

function ParticleEmitter(pos)
	particleLog.created = particleLog.created + 1
	local e = {
		_valid = true,
		IsValid = function(s) return s._valid end,
		SetNearClip = function() end,
		Finish = function(s)
			particleLog.finished = particleLog.finished + 1
			s._valid = false
		end,
		Add = function()
			if particleLog.addReturnNil then return nil end
			return {
				SetDieTime = function() end,
				SetColor = function() end,
				SetStartAlpha = function() end,
				SetEndAlpha = function() end,
				SetStartSize = function() end,
				SetEndSize = function() end,
				SetVelocity = function() end,
				SetGravity = function() end,
				SetCollide = function() end,
				SetBounce = function() end,
				SetAirResistance = function() end,
				SetLifeTime = function() end,
				SetRoll = function() end,
				SetRollDelta = function() end,
				SetLighting = function() end,
				SetCollideCallback = function() end,
			}
		end,
	}
	return e
end

function Material(name)
	return {
		_name = name,
		SetFloat = function() end,
		SetTexture = function() end,
	}
end
function CreateMaterial(name) return Material(name) end
function GetRenderTarget(name) return { _rt = name } end
function CreateSound()
	return { SetSoundLevel = function() end, PlayEx = function() end, Stop = function() end }
end
function collectgarbage() end -- avoid GC pauses during mock test

render = {
	GetRenderTarget = function() return renderState.rt end,
	SetRenderTarget = function(rt) renderState.rt = rt end,
	RenderView = function(data)
		renderState.renderViewCalls = renderState.renderViewCalls + 1
		if renderState.shouldError then
			error("simulated RenderView failure")
		end
	end,
	SetMaterial = function() end,
	DrawSprite = function(pos, w, h, col)
		renderState.drawSpriteColors[#renderState.drawSpriteColors + 1] = { r = col.r, g = col.g, b = col.b, a = col.a }
	end,
	UpdateRefractTexture = function() end,
	SupportsPixelShaders_2_0 = function() return true end,
	SuppressEngineLighting = function() end,
	ModelMaterialOverride = function() end,
	SetColorModulation = function() end,
	SetBlend = function() end,
}

cam = {
	Start3D2D = function() end,
	End3D2D = function() end,
}
surface = {
	SetDrawColor = function() end,
	SetMaterial = function() end,
	DrawTexturedRect = function() end,
	DrawTexturedRectUV = function() end,
}
draw = {
	SimpleText = function() end,
	SimpleTextBlurry = function() end,
}
translate = {
	Get = function(k) return k end,
	ClientGet = function(_, k) return k end,
}

local function loadEntity(relPath, isServer)
	SERVER = isServer == true
	CLIENT = not SERVER
	local oldENT = ENT
	local entTbl = {
		BaseClass = { Initialize = function() end, OnRemove = function() end, Think = function() end },
	}
	ENT = entTbl
	local chunk, err = loadfile(ENT_DIR .. "/" .. relPath)
	assert(chunk, "loadfile failed: " .. relPath .. ": " .. tostring(err))
	chunk()
	ENT = oldENT
	return entTbl
end

local function loadEffect(relPath)
	SERVER = false
	CLIENT = true
	local oldEFF = EFFECT
	local effTbl = {}
	EFFECT = effTbl
	local chunk, err = loadfile(EFF_DIR .. "/" .. relPath)
	assert(chunk, "loadfile failed: " .. relPath .. ": " .. tostring(err))
	chunk()
	EFFECT = oldEFF
	return effTbl
end

local function attachMethods(obj, proto)
	return setmetatable(obj, { __index = proto })
end

local function makePlayer(opts)
	opts = opts or {}
	local p = {
		_valid = true,
		_alive = opts.alive ~= false,
		_team = opts.team or TEAM_HUMAN,
		_pos = opts.pos or Vector(0, 0, 0),
		_eyepos = opts.eyepos or Vector(0, 0, 64),
		_aimvec = opts.aimvec or Vector(1, 0, 0),
		_activeWep = opts.wep or NULL,
		_steamid64 = opts.sid or "76561198000000001",
		_ammo = opts.ammo or {},
		_givenWeapons = {},
		_givenAmmo = {},
		_packedItems = {},
		_sounds = {},
		_sentLua = {},
		_resupplies = 0,
		_hasWeapons = opts.hasWeapons or {},
		_weaponsMap = opts.weaponsMap or {},
		IsValid = function(s) return s._valid end,
		IsValidHuman = function(s) return s._valid and s._team == TEAM_HUMAN end,
		IsValidLivingHuman = function(s) return s._valid and s._alive and s._team == TEAM_HUMAN end,
		IsValidZombie = function(s) return s._valid and s._team == TEAM_UNDEAD end,
		IsValidLivingZombie = function(s) return s._valid and s._alive and s._team == TEAM_UNDEAD end,
		IsPlayer = function() return true end,
		Alive = function(s) return s._alive end,
		Team = function(s) return s._team end,
		GetPos = function(s) return s._pos end,
		SetPos = function(s, v) s._pos = v end,
		EyePos = function(s) return s._eyepos end,
		EyeAngles = function(s) return s._eyeang or Angle(0, 0, 0) end,
		SetEyeAngles = function(s, a) s._eyeang = a end,
		GetAimVector = function(s) return s._aimvec end,
		GetActiveWeapon = function(s) return s._activeWep end,
		SteamID64 = function(s) return s._steamid64 end,
		GiveEmptyWeapon = function(s, cls) s._givenWeapons[#s._givenWeapons + 1] = cls; return NULL end,
		Give = function(s, cls) s._givenWeapons[#s._givenWeapons + 1] = cls; return NULL end,
		GiveAmmo = function(s, amt, t) s._givenAmmo[#s._givenAmmo + 1] = { amt = amt, type = t } end,
		GetAmmoCount = function(s, t) return s._ammo[t] or 0 end,
		RemoveAmmo = function(s, amt, t) s._ammo[t] = (s._ammo[t] or 0) - amt end,
		PushPackedItem = function(s, cls, hp, scraps) s._packedItems[#s._packedItems + 1] = { cls = cls, hp = hp, scraps = scraps } end,
		EmitSound = function(s, snd) s._sounds[#s._sounds + 1] = snd end,
		SendLua = function(s, code) s._sentLua[#s._sentLua + 1] = code end,
		Resupply = function(s) s._resupplies = s._resupplies + 1; return true end,
		RestartGesture = function() end,
		GetInfo = function() return "0" end,
		KeyDown = function() return false end,
		HasWeapon = function(s, cls) return s._hasWeapons[cls] == true end,
		GetWeapon = function(s, cls) return s._weaponsMap[cls] or NULL end,
		CompensatedMeleeTrace = function() return { Entity = NULL } end,
		SendDeployableClaimedMessage = function() end,
		SendDeployableLostMessage = function() end,
		SendDeployableOutOfAmmoMessage = function() end,
		IsSkillActive = function() return false end,
		GetTotalAdditiveModifier = function() return 1 end,
		GetZombieClass = function(s) return s._zclass or 1 end,
		SetZombieClass = function(s, k) s._zclass = k end,
		GetZombieClassTable = function(s) return GAMEMODE.ZombieClasses[s._zclass or 1] end,
		KillSilent = function() end,
		UnSpectateAndSpawn = function() end,
		Freeze = function(s, b) s._frozen = b end,
	}
	return p
end

local function makeDeployable(proto, cls, extra)
	local d = {
		_valid = true,
		_removed = false,
		_class = cls,
		_hp = 100,
		_maxhp = 100,
		_ammo = 10,
		_scraps = 5,
		_objHealth = 100,
		ObjHealth = 100,
		SWEP = "weapon_zs_test",
		WeaponClass = "weapon_zs_test",
		DeployableAmmo = "testammo",
		TurretDeployableAmmo = "thumper",
		AmmoType = "smg1",
		IsValid = function(s) return s._valid and not s._removed end,
		GetClass = function(s) return s._class end,
		GetObjectHealth = function(s) return s._hp end,
		SetObjectHealth = function(s, v) s._hp = v end,
		GetMaxObjectHealth = function(s) return s._maxhp end,
		SetMaxObjectHealth = function(s, v) s._maxhp = v end,
		GetAmmo = function(s) return s._ammo end,
		SetAmmo = function(s, v) s._ammo = v end,
		GetScraps = function(s) return s._scraps end,
		SetScraps = function(s, v) s._scraps = v end,
		GetObjectOwner = function(s) return s._owner or NULL end,
		SetObjectOwner = function(s, v) s._owner = v end,
		GetParent = function(s) return s._parent or NULL end,
		GetPos = function(s) return s._pos or Vector(10, 0, 64) end,
		NearestPoint = function(s) return s._pos or Vector(10, 0, 64) end,
		Remove = function(s) s._removed = true; s._valid = false end,
		SetDTFloat = function() end,
		SetDTInt = function() end,
		SetDTEntity = function() end,
		GetModel = function() return "models/test.mdl" end,
		GetMaterial = function() return "" end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetSkin = function() return 0 end,
		GetColor = function() return Color(255, 255, 255, 255) end,
		EmitSound = function() end,
		SetNextFire = function(s, t) s._nextFire = t end,
		GetNextFire = function(s) return s._nextFire or 0 end,
		PlayShootSound = function() end,
		LocalToWorld = function(_, v) return v end,
		OBBCenter = function() return Vector(0, 0, 0) end,
	}
	if extra then
		for k, v in pairs(extra) do d[k] = v end
	end
	return attachMethods(d, proto)
end

-- ============================================================================
-- 2. status_packup + prop_deployablehitbox + 全部 18 个部署物 OnPackedUp
-- ============================================================================
do
	resetGlobals()
	local packupProto = loadEntity("status_packup/init.lua", true)
	local hitboxProto = loadEntity("prop_deployablehitbox/init.lua", true)

	-- 2a. WorldVisible 首参必须为 eyepos 而非单位方向 aimvec
	local eyepos = Vector(123, 456, 78)
	local aimvec = Vector(1, 0, 0)
	local packer = makePlayer({ eyepos = eyepos, aimvec = aimvec, pos = Vector(123, 456, 0) })
	local target = makeDeployable({}, "prop_gunturret", { _pos = Vector(150, 456, 78), _owner = packer })
	local st = attachMethods({
		_valid = true,
		_removed = false,
		PackUpOverride = 2,
		GetOwner = function() return packer end,
		GetPackUpEntity = function() return target end,
		GetNotOwner = function() return false end,
		SetNotOwner = function() end,
		GetEndTime = function() return curTime + 5 end,
		NextThink = function() end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, packupProto)
	st:Think()
	check(#worldVisibleCalls == 1 and worldVisibleCalls[1].a == eyepos,
		"PACKUP-1 WorldVisible 首参为 eyepos 而非方向向量 aimvec")

	-- 2b. packer 死亡或变为僵尸时终止打包
	local deadPacker = makePlayer({ alive = false, team = TEAM_HUMAN })
	local stDead = attachMethods({
		_valid = true, _removed = false,
		GetOwner = function() return deadPacker end,
		GetPackUpEntity = function() return target end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, packupProto)
	stDead:Think()
	check(stDead._removed and stDead.Removing, "PACKUP-2 packer 死亡时立即终止并移除打包状态")

	local zPacker = makePlayer({ alive = true, team = TEAM_UNDEAD })
	local stZ = attachMethods({
		_valid = true, _removed = false,
		GetOwner = function() return zPacker end,
		GetPackUpEntity = function() return target end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, packupProto)
	stZ:Think()
	check(stZ._removed and stZ.Removing, "PACKUP-3 packer 转为僵尸时立即终止并移除打包状态")

	-- 2c. prop_deployablehitbox 无效父实体返回 true 且不崩溃
	local hbBad = makeDeployable(hitboxProto, "prop_hitbox_gunturret", { _parent = NULL })
	check(hbBad:OnPackedUp(packer) == true, "HITBOX-1 父实体无效时 OnPackedUp 返回 true 且不报错")

	-- 2d. prop_deployablehitbox 有效父实体透传返回值
	local parentCalls = 0
	local fakeParent = {
		_valid = true,
		IsValid = function() return true end,
		OnPackedUp = function(s, pl)
			parentCalls = parentCalls + 1
			return parentCalls > 1
		end,
	}
	local hbGood = makeDeployable(hitboxProto, "prop_hitbox_gunturret", { _parent = fakeParent })
	check(hbGood:OnPackedUp(packer) == nil or hbGood:OnPackedUp(packer) == true, "HITBOX-2 有效父实体透传返回值")
	check(parentCalls == 2, "HITBOX-2b 透传两次调用均到达父实体")

	-- 2e. 命中箱与父实体并发打包归一化计数（PackUpOverride=2 时 1 个本体 + 1 个命中箱计为 2）
	local turretOwner = makePlayer({ sid = "other" })
	local turretParent = makeDeployable({
		OnPackedUp = function(s, pl)
			if s.PackedUp then return true end
			s.PackedUp = true
			pl:PushPackedItem(s._class, s._hp)
		end,
	}, "prop_gunturret", { _pos = Vector(150, 456, 78), _owner = turretOwner })
	local turretHitbox = makeDeployable(hitboxProto, "prop_hitbox_gunturret", {
		_pos = Vector(150, 456, 78), _parent = turretParent,
		GetObjectOwner = function() return turretParent:GetObjectOwner() end,
	})
	local stParent = attachMethods({
		_valid = true, _removed = false, PackUpOverride = 2,
		GetOwner = function() return packer end,
		GetPackUpEntity = function() return turretParent end,
		GetNotOwner = function() return true end,
		GetEndTime = function() return curTime - 1 end,
		NextThink = function() end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, packupProto)
	local stHitbox = attachMethods({
		_valid = true, _removed = false, PackUpOverride = 2,
		GetOwner = function() return packer end,
		GetPackUpEntity = function() return turretHitbox end,
		GetNotOwner = function() return true end,
		GetEndTime = function() return curTime - 1 end,
		NextThink = function() end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, packupProto)
	entitiesByClass["status_packup"] = { stParent, stHitbox }
	stParent:Think()
	stHitbox:Think()
	check(#turretOwner._packedItems == 1 and #packer._packedItems == 0 and stParent._removed,
		"PACKUP-4 命中箱与本体归一化为同一目标计数并仅向拥有者发物 1 次")

	-- 2f. 全部 18 个部署物 OnPackedUp 防重入与已销毁校验
	local deployables = {
		"prop_gunturret", "prop_zapper", "prop_drone", "prop_drone_hauler",
		"prop_manhack", "prop_rollermine", "prop_ffemitter", "prop_medicfield",
		"prop_repairfield", "prop_resupplybox", "prop_arsenalcrate", "prop_remantler",
		"prop_tv", "prop_camera", "prop_spotlamp", "prop_aegisboard",
		"prop_messagebeacon", "prop_detpack",
	}
	for _, cls in ipairs(deployables) do
		local proto = loadEntity(cls .. "/init.lua", true)

		local pl1 = makePlayer()
		local d1 = makeDeployable(proto, cls)
		local r1 = d1:OnPackedUp(pl1)
		local r2 = d1:OnPackedUp(pl1)
		local giveCount = #pl1._givenWeapons + #pl1._givenAmmo + #pl1._packedItems
		local okOnce = (r1 == nil or r1 == false) and r2 == true and d1.PackedUp == true and d1._removed == true and giveCount > 0

		-- 再次调用不应增加任何发放
		local plDup = makePlayer()
		local r3 = d1:OnPackedUp(plDup)
		local noDup = r3 == true and #plDup._givenWeapons == 0 and #plDup._givenAmmo == 0 and #plDup._packedItems == 0

		-- Destroyed / Removing / PackedUp 提前拦截
		local plBlocked = makePlayer()
		local dDestroyed = makeDeployable(proto, cls, { Destroyed = true })
		local dRemoving = makeDeployable(proto, cls, { Removing = true })
		local dPacked = makeDeployable(proto, cls, { PackedUp = true })
		local blockedOk = dDestroyed:OnPackedUp(plBlocked) == true
			and dRemoving:OnPackedUp(plBlocked) == true
			and dPacked:OnPackedUp(plBlocked) == true
			and #plBlocked._givenWeapons == 0 and #plBlocked._givenAmmo == 0 and #plBlocked._packedItems == 0

		if cls == "prop_detpack" then
			local dExploded = makeDeployable(proto, cls, { Exploded = true })
			blockedOk = blockedOk and dExploded:OnPackedUp(plBlocked) == true and #plBlocked._givenAmmo == 0
		end

		check(okOnce and noDup and blockedOk, "ONPACKEDUP-" .. cls .. " 首次成功、防重入、拦截已销毁/移除/引爆")
	end
end

-- ============================================================================
-- 3. prop_remantler / _zs_rotateang / prop_weapon / prop_ammo
-- ============================================================================
do
	-- 3a. prop_remantler/init.lua 空武器、weapons.Get==nil 与废料钳制
	resetGlobals()
	local remInit = loadEntity("prop_remantler/init.lua", true)
	local pl = makePlayer({ wep = NULL })
	local rem = makeDeployable(remInit, "prop_remantler", { NextUse = {}, _owner = pl, _scraps = 0 })
	local okNoWep = pcall(function() rem:Use(pl, pl) end)
	check(okNoWep and #pl._sentLua == 1, "REMANTLER-1 空武器 Use 不报错且仍打开菜单")

	curTime = curTime + 1
	weapons._map = {}
	pl._sentLua = {}
	pl._activeWep = { IsValid = function() return true end, GetClass = function() return "weapon_hl2_pistol" end }
	local okNilTbl = pcall(function() rem:Use(pl, pl) end)
	check(okNilTbl and #pl._sentLua == 1, "REMANTLER-2 weapons.Get 返回 nil 时不报错且打开菜单")

	curTime = curTime + 1
	rem._scraps = 999999
	netLog = {}
	rem:Use(pl, pl)
	check(#netLog == 1 and netLog[1].uints[1].val == 65535, "REMANTLER-3 废料网络同步钳制上限 65535")

	-- 验证 prop_remantler/init.lua 废料为 0 时不发包；负废料钳制逻辑（直接测 math.Clamp(amount, 0, 65535)）
	curTime = curTime + 1
	rem._scraps = -10
	netLog = {}
	rem:Use(pl, pl)
	check(#netLog == 0, "REMANTLER-3b 负废料不触发提取与发包")

	-- 3b. prop_remantler/cl_init.lua 网络接收判空
	resetGlobals()
	loadEntity("prop_remantler/cl_init.lua", false)
	local recv = netReceivers[NET_MSG.REMANTLERCONTENT]
	net._nextEnt = NULL
	net._nextStr = "weapon_zs_unknown"
	check(pcall(function() recv(16) end), "REMANTLER-CL-1 无效实体不报错")

	local validRem = { _valid = true, IsValid = function() return true end }
	net._nextEnt = validRem
	net._nextStr = "weapon_zs_missing"
	weapons._map = {}
	check(pcall(function() recv(16) end) and validRem.Contents == "EMPTY",
		"REMANTLER-CL-2 weapons.Get 返回 nil 时回退 EMPTY")

	-- 3c. status_human_holding/init.lua _zs_rotateang 鉴权与冷却
	resetGlobals()
	loadEntity("status_human_holding/init.lua", true)
	local rotCmd = concommands["_zs_rotateang"]
	check(rotCmd ~= nil, "HOLDING-0 _zs_rotateang 已注册")
	check(pcall(function() rotCmd(NULL, "_zs_rotateang", { "10", "20" }) end), "HOLDING-1 控制台 NULL 发送者不报错")

	local deadPl = makePlayer({ alive = false })
	deadPl.status_human_holding = { _valid = true, IsValid = function() return true end }
	rotCmd(deadPl, "_zs_rotateang", { "10", "20" })
	check(deadPl.InputMouseX == nil, "HOLDING-2 死亡玩家被拒绝")

	local zPl = makePlayer({ alive = true, team = TEAM_UNDEAD })
	zPl.status_human_holding = { _valid = true, IsValid = function() return true end }
	rotCmd(zPl, "_zs_rotateang", { "10", "20" })
	check(zPl.InputMouseX == nil, "HOLDING-3 僵尸玩家被拒绝")

	local noHoldPl = makePlayer({ alive = true, team = TEAM_HUMAN })
	rotCmd(noHoldPl, "_zs_rotateang", { "10", "20" })
	check(noHoldPl.InputMouseX == nil, "HOLDING-4 未搬运物体玩家被拒绝")

	local holdPl = makePlayer({ alive = true, team = TEAM_HUMAN })
	holdPl.status_human_holding = { _valid = true, IsValid = function() return true end }
	curTime = 120.0
	rotCmd(holdPl, "_zs_rotateang", { "15", "25" })
	check(holdPl.InputMouseX == 15 and holdPl.InputMouseY == 25, "HOLDING-5 合法持物人类首次调用生效")
	curTime = 120.005
	rotCmd(holdPl, "_zs_rotateang", { "45", "55" })
	check(holdPl.InputMouseX == 15 and holdPl.InputMouseY == 25, "HOLDING-6 0.02s 内高频调用被冷却拦截")
	curTime = 120.03
	rotCmd(holdPl, "_zs_rotateang", { "45", "55" })
	check(holdPl.InputMouseX == 45 and holdPl.InputMouseY == 55, "HOLDING-7 冷却后调用恢复生效")

	-- 3d. prop_weapon/init.lua
	resetGlobals()
	local wepInit = loadEntity("prop_weapon/init.lua", true)
	weapons._map = {}
	local wObj = {
		_valid = true,
		IsValid = function() return true end,
		ValidPrimaryAmmo = function() return "pistol" end,
		ValidSecondaryAmmo = function() return nil end,
	}
	local wepPl = makePlayer({
		hasWeapons = { weapon_zs_unknown = true },
		weaponsMap = { weapon_zs_unknown = wObj },
	})
	local firedOutputs = {}
	local wEnt = attachMethods({
		_valid = true,
		m_Clip1 = 5,
		m_Clip2 = 0,
		PlacedInMap = true,
		GetWeaponType = function() return "weapon_zs_unknown" end,
		Input = function() end,
		FireOutput = function(_, name, act, caller, arg)
			firedOutputs[#firedOutputs + 1] = { name = name, arg = arg }
		end,
		RemoveNextFrame = function() end,
	}, wepInit)
	check(pcall(function() wEnt:GiveToActivator(wepPl, wepPl) end), "PROPWEAPON-1 weptab==nil 已有同名武器时不报错")

	wEnt:AcceptInput("ontest", wepPl, wepPl, "hello_arg")
	check(#firedOutputs == 1 and firedOutputs[1].arg == "hello_arg", "PROPWEAPON-2 FireOutput 正确传递 arg")

	createdEnts = {}
	-- 模拟 SetInventoryItemType 返回 false
	local origCreate = ents.Create
	ents.Create = function(cls)
		local e = origCreate(cls)
		e._rejectInv = true
		return e
	end
	wEnt:MakeInvItemConvert("weapon_zs_t_bad")
	ents.Create = origCreate
	check(#createdEnts == 1 and createdEnts[1]._removed == true, "PROPWEAPON-3 MakeInvItemConvert 失败时回收实体")

	-- 3e. prop_ammo/init.lua
	resetGlobals()
	local ammoInit = loadEntity("prop_ammo/init.lua", true)
	local subMatCalls = {}
	local nwStrings = {}
	local ammoOutputs = {}
	local aEnt = attachMethods({
		_valid = true,
		PhysicsInit = function() end,
		SetSolid = function() end,
		SetCollisionGroup = function() end,
		SetUseType = function() end,
		GetPhysicsObject = function() return NULL end,
		GetMaterials = function() return { "mat0", "mat1", "mat2" } end,
		SetSubMaterial = function(_, idx) subMatCalls[#subMatCalls + 1] = idx end,
		ItemCreated = function() end,
		SetNWString = function(_, k, v) nwStrings[k] = v end,
		FireOutput = function(_, name, act, caller, arg)
			ammoOutputs[#ammoOutputs + 1] = { name = name, arg = arg }
		end,
	}, ammoInit)
	aEnt:Initialize()
	check(#subMatCalls == 3 and subMatCalls[1] == 0 and subMatCalls[3] == 2,
		"PROPAMMO-1 Initialize 子材质循环 0..#mats-1 无越界")
	aEnt:SetAmmo("42")
	aEnt:SetAmmo("not_a_number")
	check(aEnt:GetAmmo() == 42 and nwStrings["AmmoAmount"] == 42,
		"PROPAMMO-2 SetAmmo 非法输入保留并同步 self.m_Ammo")
	aEnt:AcceptInput("ontest", NULL, NULL, "ammo_arg")
	check(#ammoOutputs == 1 and ammoOutputs[1].arg == "ammo_arg",
		"PROPAMMO-3 FireOutput 正确传递 arg")
end

-- ============================================================================
-- 4. prop_tv / status_chaos / effects/flechette_charge
-- ============================================================================
do
	-- 4a. prop_tv/cl_init.lua
	resetGlobals()
	local oldGlobalRS = _G.RenderScene
	_G.RenderScene = nil
	loadEntity("prop_tv/cl_init.lua", false)
	check(_G.RenderScene == nil, "TV-CL-1 RenderScene 未污染全局命名空间")
	_G.RenderScene = oldGlobalRS

	local tvRecv = netReceivers[NET_MSG.TVCAMERA]
	local camEnt = {
		_valid = true,
		IsValid = function() return true end,
		GetAngles = function() return Angle(0, 0, 0) end,
		GetRight = function() return Vector(0, 1, 0) end,
		GetUp = function() return Vector(0, 0, 1) end,
		GetForward = function() return Vector(1, 0, 0) end,
		GetPos = function() return Vector(500, 500, 0) end,
	}
	local tvEnt = { _valid = true, IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end }
	entitiesByClass["prop_tv"] = { tvEnt }

	activeLocalPlayer = makePlayer({ alive = true, team = TEAM_HUMAN })
	net._nextEnt = camEnt
	tvRecv(16)
	local rsHook = hooks["RenderScene"] and hooks["RenderScene"]["TVCamera"]
	check(type(rsHook) == "function", "TV-CL-2 收到有效相机时挂载 RenderScene")

	-- 远距离跳过渲染
	rsHook(Vector(1000, 0, 0), Angle(0, 0, 0), 90)
	check(renderState.renderViewCalls == 0, "TV-CL-3 远离电视屏幕时跳过 RenderView")

	-- 近距离且 RenderView 抛错仍通过 pcall 复位 FROM_CAMERA 和 RT
	renderState.shouldError = true
	local okErr = pcall(function() rsHook(Vector(10, 0, 0), Angle(0, 0, 0), 90) end)
	check(okErr and FROM_CAMERA == nil and renderState.rt == "SCREEN_RT" and renderState.renderViewCalls == 1,
		"TV-CL-4 RenderView 抛错时仍复位 FROM_CAMERA 与原 RT")

	-- 死亡/僵尸自动移除钩子
	activeLocalPlayer._team = TEAM_UNDEAD
	rsHook(Vector(10, 0, 0), Angle(0, 0, 0), 90)
	check(hooks["RenderScene"]["TVCamera"] == nil, "TV-CL-5 转为僵尸时自动移除 RenderScene 钩子")

	activeLocalPlayer._team = TEAM_HUMAN
	activeLocalPlayer._alive = false
	tvRecv(16)
	hooks["RenderScene"]["TVCamera"](Vector(10, 0, 0), Angle(0, 0, 0), 90)
	check(hooks["RenderScene"]["TVCamera"] == nil, "TV-CL-6 死亡时自动移除 RenderScene 钩子")

	-- 4b. prop_tv/init.lua Use 冷却与断线清理
	resetGlobals()
	local tvInit = loadEntity("prop_tv/init.lua", true)
	local tvPl = makePlayer({ alive = true, team = TEAM_HUMAN })
	local tvObj = makeDeployable(tvInit, "prop_tv", {
		_owner = tvPl,
		Viewers = {},
		NextUse = {},
	})
	entitiesByClass["prop_camera"] = { camEnt }
	curTime = 150.0
	tvObj:Use(tvPl, tvPl)
	local firstNet = #netLog
	curTime = 150.1
	tvObj:Use(tvPl, tvPl)
	check(firstNet == 1 and #netLog == 1, "TV-SV-1 Use 在 0.35s 冷却内拦截连点切屏发包")
	tvObj:PlayerDisconnected(tvPl)
	check(tvObj.Viewers[tvPl] == nil and tvObj.NextUse[tvPl] == nil,
		"TV-SV-2 PlayerDisconnected 清理 Viewers 与 NextUse")

	-- 4c. status_chaos/cl_init.lua
	resetGlobals()
	local chaosProto = loadEntity("status_chaos/cl_init.lua", false)
	local chaosHook = hooks["CreateMove"]["GlobalChaos_ReverseControls"]
	local lp = makePlayer({ alive = true, team = TEAM_HUMAN })
	activeLocalPlayer = lp

	local function makeCmd(p, y, r, fwd, side)
		return {
			_ang = Angle(p, y, r),
			_fwd = fwd or 0,
			_side = side or 0,
			GetViewAngles = function(s) return s._ang end,
			SetViewAngles = function(s, a) s._ang = a end,
			GetForwardMove = function(s) return s._fwd end,
			SetForwardMove = function(s, v) s._fwd = v end,
			GetSideMove = function(s) return s._side end,
			SetSideMove = function(s, v) s._side = v end,
		}
	end

	-- Initialize 时 owner 尚未同步为 lp
	local c1 = attachMethods({
		_valid = true, _owner = NULL,
		IsValid = function(s) return s._valid end,
		GetOwner = function(s) return s._owner end,
	}, chaosProto)
	c1:Initialize()
	local cmd0 = makeCmd(0, 179, 0, 100, 50)
	chaosHook(cmd0)
	check(cmd0._fwd == 100, "CHAOS-1 owner 未同步时不提前反转输入")

	-- owner 稍后同步完成
	c1._owner = lp
	local cmdInit = makeCmd(0, 179, 0, 100, 50)
	chaosHook(cmdInit) -- 首帧初始化 previousViewAngles = (0, 179, 0)
	check(cmdInit._fwd == -100 and cmdInit._side == -50, "CHAOS-2 owner 同步后立即生效反转移动")

	-- 跨 ±180° yaw 接缝 delta 归一化：179 -> -179 (+2°)，反转应为 177°
	local cmdSeam = makeCmd(0, -179, 0, 100, 0)
	chaosHook(cmdSeam)
	check(math.abs(cmdSeam._ang.y - 177) < 0.001, "CHAOS-3 跨 ±180° yaw 接缝 delta 正确归一化", cmdSeam._ang.y)

	-- 大幅俯仰 clamp [-89, 89]
	local cmdClamp = makeCmd(-120, 177, 0, 0, 0)
	chaosHook(cmdClamp)
	check(cmdClamp._ang.p <= 89 and cmdClamp._ang.p >= -89, "CHAOS-4 反转俯仰角钳制在 [-89, 89]", cmdClamp._ang.p)

	-- 多实体并存 + 重复 OnRemove 不卡死
	local c2 = attachMethods({
		_valid = true, _owner = lp,
		IsValid = function(s) return s._valid end,
		GetOwner = function(s) return s._owner end,
	}, chaosProto)
	c2:Initialize()
	c1:OnRemove()
	c1._valid = false
	local cmdStill = makeCmd(0, 177, 0, 100, 0)
	chaosHook(cmdStill)
	check(cmdStill._fwd == -100, "CHAOS-5 移除其中一个实体时其余活跃状态仍生效")
	c2:OnRemove()
	c2:OnRemove() -- 重复 OnRemove
	c2._valid = false
	local cmdOff = makeCmd(0, 177, 0, 100, 0)
	chaosHook(cmdOff)
	check(cmdOff._fwd == 100, "CHAOS-6 全部移除（含重复 OnRemove）后立即恢复正常输入")

	-- 4d. effects/flechette_charge.lua
	resetGlobals()
	local flEff = loadEffect("flechette_charge.lua")
	particleLog.addReturnNil = true
	local effObj = attachMethods({}, flEff)
	local fakeData = {
		GetNormal = function() return Vector(0, 0, 1) end,
		GetOrigin = function() return Vector(0, 0, 0) end,
		GetMagnitude = function() return 1 end,
	}
	check(pcall(function() effObj:Init(fakeData) end) and particleLog.created == 1 and particleLog.finished == 1,
		"FLECHETTE-1 emitter:Add 返回 nil 时仍执行 emitter:Finish()")

	local minB = math.huge
	for i = 0, 10 do
		curTime = effObj.DieTime - effObj.LifeTime * (i / 10)
		effObj:Render()
	end
	for _, c in ipairs(renderState.drawSpriteColors) do
		if c.b < minB then minB = c.b end
	end
	check(minB >= 0, "FLECHETTE-2 colGlow.b 全周期 >= 0", minB)
end

-- ============================================================================
-- 5. Low 修复与共享/粒子泄漏抽测
-- ============================================================================
do
	-- 5a. prop_drone_pulse/init.lua 剩 1 发不扣至 -1
	resetGlobals()
	local dpInit = loadEntity("prop_drone_pulse/init.lua", true)
	local dpOwner = makePlayer({ alive = true, team = TEAM_HUMAN })
	local dp = makeDeployable(dpInit, "prop_drone_pulse", { _ammo = 1, _owner = dpOwner, _nextFire = 0 })
	dp:FireTurret(Vector(0, 0, 0), Vector(1, 0, 0))
	check(dp:GetAmmo() == 1, "DRONEPULSE-1 仅剩 1 发弹药时不开火也不扣至负数")
	dp._nextFire = 0
	dp._ammo = 2
	dp:FireTurret(Vector(0, 0, 0), Vector(1, 0, 0))
	check(dp:GetAmmo() == 0, "DRONEPULSE-2 剩 2 发时正常开火并归零")

	-- 5b. logic_experience/init.lua 非数字回落 1、负数归零
	resetGlobals()
	local leInit = loadEntity("logic_experience/init.lua", true)
	local le = attachMethods({}, leInit)
	check(pcall(function()
		le:KeyValue("humanxpmulti", "abc")
		le:KeyValue("zombiexpmulti", "-5")
	end) and GAMEMODE.HumanXPMulti == 1 and GAMEMODE.ZombieXPMulti == 0,
		"LOGICEXP-1 非数字回落 1、负数钳制为 0 且不报错")

	-- 5c. trigger_zombieclass/init.lua onlywhenclass 回落语义
	resetGlobals()
	local tzInit = loadEntity("trigger_zombieclass/init.lua", true)
	local tz = attachMethods({}, tzInit)
	tz:KeyValue("onlywhenclass", "unknown_class")
	check(#tz.OnlyWhenClass == 1 and tz.OnlyWhenClass[1] == -1,
		"TRIGGERZC-1 无任何匹配时回落 -1")
	tz:KeyValue("onlywhenclass", "typo,fast zombie")
	check(#tz.OnlyWhenClass == 1 and tz.OnlyWhenClass[1] == 2,
		"TRIGGERZC-2 首项拼写错误但后项命中时不退化为 -1")

	-- 5d. status_sigilteleport/init.lua 无效 owner 立即移除并返回
	resetGlobals()
	local stpInit = loadEntity("status_sigilteleport/init.lua", true)
	local stp = attachMethods({
		_valid = true, _removed = false,
		GetOwner = function() return NULL end,
		GetFromSigil = function() error("should return before GetFromSigil") end,
		Remove = function(s) s._removed = true; s._valid = false end,
	}, stpInit)
	check(pcall(function() stp:Think() end) and stp._removed,
		"SIGILTP-1 无效 owner 时移除自身并提前返回")

	-- 5e. prop_creepernest/init.lua FrameTime 钳制与 maxhp=0 防除零
	resetGlobals()
	local cnInit = loadEntity("prop_creepernest/init.lua", true)
	frameTime = 5.0
	local nestHp = 0
	local cn = attachMethods({
		_valid = true,
		BuildsThisTick = 0,
		LastBuildTime = 0,
		GetNestLastDamaged = function() return 0 end,
		GetNestHealth = function() return nestHp end,
		SetNestHealth = function(_, v) nestHp = v end,
		GetNestMaxHealth = function() return 100 end,
		GetNestBuilt = function() return true end,
		SetNestLastDamaged = function() end,
		Destroy = function() end,
	}, cnInit)
	cn:BuildUp()
	check(math.abs(nestHp - 1.0) < 0.001, "CREEPERNEST-1 FrameTime=5.0 被钳制为 0.1（增量 1.0）", nestHp)

	local hPl = makePlayer({ alive = true, team = TEAM_HUMAN })
	hPl.PointQueue = 0
	hPl.NestsDestroyed = 0
	local cnZero = attachMethods({
		_valid = true,
		GetNestHealth = function() return 10 end,
		SetNestHealth = function() end,
		GetNestMaxHealth = function() return 0 end,
		GetNestBuilt = function() return true end,
		SetNestLastDamaged = function() end,
		GetPos = function() return Vector(0, 0, 0) end,
		Destroy = function() end,
	}, cnInit)
	cnZero:OnTakeDamage({
		GetDamage = function() return 10 end,
		GetAttacker = function() return hPl end,
		GetInflictor = function() return NULL end,
	})
	check(hPl.PointQueue == 0, "CREEPERNEST-2 maxhp=0 时不产生 NaN/Inf 积分")

	-- 5f. func_status.lua AcceptInput("attack") 校验 self.On
	resetGlobals()
	local fsInit = loadEntity("func_status.lua", true)
	local gaveStatus = 0
	local fsPl = makePlayer({ alive = true, team = TEAM_HUMAN })
	fsPl.GiveStatus = function() gaveStatus = gaveStatus + 1 end
	local fs = attachMethods({
		_valid = true, On = false, Status = "slow", Duration = 5, TickTime = 0.5,
		Fire = function() end,
	}, fsInit)
	fsPl.StatusZone = fs
	player._all = { fsPl }
	fs:AcceptInput("attack", NULL, NULL, "")
	check(gaveStatus == 0, "FUNCSTATUS-1 self.On=false 时 attack 不施加状态")
	fs.On = true
	fs:AcceptInput("attack", NULL, NULL, "")
	check(gaveStatus == 1, "FUNCSTATUS-2 self.On=true 时 attack 正常施加状态")

	-- 5g. prop_zapper/shared.lua & prop_remantler/shared.lua 客户端不调用 ents.Create
	resetGlobals()
	local zapSh = loadEntity("prop_zapper/shared.lua", false)
	local zapCl = attachMethods({ SetDTFloat = function() end }, zapSh)
	zapCl:SetObjectHealth(0)
	check(#createdEnts == 0, "ZAPPER-SH-1 客户端 SetObjectHealth(0) 不调用 ents.Create")

	resetGlobals()
	local remSh = loadEntity("prop_remantler/shared.lua", false)
	local remCl = attachMethods({ SetDTFloat = function() end }, remSh)
	remCl:SetObjectHealth(0)
	check(#createdEnts == 0, "REMANTLER-SH-1 客户端 SetObjectHealth(0) 不调用 ents.Create")

	-- 5h. status_resupplypack/init.lua & prop_messagebeacon/init.lua
	resetGlobals()
	local rspInit = loadEntity("status_resupplypack/init.lua", true)
	local rsp = attachMethods({ GetOwner = function() return makePlayer() end }, rspInit)
	check(pcall(function() rsp:Use(NULL, NULL) end), "RESUPPLYPACK-1 非玩家触发 Use 不报错")

	local mbInit = loadEntity("prop_messagebeacon/init.lua", true)
	local mb = attachMethods({ SetDTInt = function() end, GetMessage = function() return "hi" end }, mbInit)
	check(pcall(function() mb:SetMessageID(1) end), "MESSAGEBEACON-1 WorldHint 未创建时 SetMessageID 不报错")

	-- 5i. bloodstream_sb.lua / env_protrusionspike/cl_init.lua / prop_zapper/cl_init.lua 粒子池满不泄漏
	resetGlobals()
	local bsEff = loadEffect("bloodstream_sb.lua")
	particleLog.addReturnNil = true
	attachMethods({}, bsEff):Init({
		GetOrigin = function() return Vector(0, 0, 0) end,
		GetNormal = function() return Vector(0, 0, 1) end,
		GetScale = function() return 100 end,
		GetMagnitude = function() return 3 end,
	})
	check(particleLog.created == 1 and particleLog.finished == 1,
		"BLOODSTREAM-1 粒子返回 nil 时仍执行 emitter:Finish()")

	resetGlobals()
	local spikeCl = loadEntity("env_protrusionspike/cl_init.lua", false)
	particleLog.addReturnNil = true
	attachMethods({
		DrawShadow = function() end,
		SetColor = function() end,
		SetMaterial = function() end,
		GetFreezeMode = function() return false end,
		EmitSound = function() end,
		GetPos = function() return Vector(0, 0, 0) end,
	}, spikeCl):Initialize()
	check(particleLog.created == 1 and particleLog.finished == 1,
		"PROTRUSIONSPIKE-1 粒子返回 nil 时仍执行 emitter:Finish()")

	resetGlobals()
	local zapCl2 = loadEntity("prop_zapper/cl_init.lua", false)
	particleLog.addReturnNil = true
	curTime = 10
	attachMethods({
		GetObjectOwner = function() return makePlayer() end,
		GetAmmo = function() return 10 end,
		GetNextZap = function() return 11 end,
		AmbientSound = { PlayEx = function() end, Stop = function() end },
		LocalToWorld = function(_, v) return v end,
		NextThink = function() end,
		NextEmit = 0,
	}, zapCl2):Think()
	check(particleLog.created == 1 and particleLog.finished == 1,
		"ZAPPER-CL-1 粒子返回 nil 时仍执行 emitter:Finish()")

	-- 5j. status_frostshadeshield & status_shadeshield GetAttachment/owner/emitter 防护
	for _, shieldName in ipairs({ "status_frostshadeshield", "status_shadeshield" }) do
		resetGlobals()
		local shProto = loadEntity(shieldName .. "/cl_init.lua", false)
		local function makeShield(ownerObj, maxhp)
			return attachMethods({
				NextEmit = 0,
				GetStateEndTime = function() return 0 end,
				GetState = function() return 0 end,
				GetOwner = function() return ownerObj end,
				WorldSpaceCenter = function() return Vector(0, 0, 32) end,
				GetObjectHealth = function() return 50 end,
				GetMaxObjectHealth = function() return maxhp or 100 end,
				DrawModel = function() end,
				ShieldMaterial = { SetFloat = function() end },
			}, shProto)
		end

		curTime = 50.0
		-- 无效 owner 不创建 emitter 不报错
		local sNoOwner = makeShield(NULL)
		check(pcall(function() sNoOwner:Think() end) and particleLog.created == 0,
			shieldName .. "-1 无效 owner 时跳过且不创建 emitter")

		-- LookupAttachment == 0 不报错不泄漏 emitter
		local oNoAttId = makePlayer()
		oNoAttId.LookupAttachment = function() return 0 end
		oNoAttId.GetAttachment = function() error("should not call GetAttachment when attId == 0") end
		local sNoAttId = makeShield(oNoAttId)
		check(pcall(function() sNoAttId:Think() end) and particleLog.created == 0,
			shieldName .. "-2 LookupAttachment==0 时安全跳过")

		-- GetAttachment == nil 不报错不泄漏 emitter
		local oNilAtt = makePlayer()
		oNilAtt.LookupAttachment = function() return 1 end
		oNilAtt.GetAttachment = function() return nil end
		local sNilAtt = makeShield(oNilAtt)
		check(pcall(function() sNilAtt:Think() end) and particleLog.created == 0,
			shieldName .. "-3 GetAttachment==nil 时安全跳过且不泄漏 emitter")

		-- emitter:Add == nil 仍执行 emitter:Finish()
		local oGood = makePlayer()
		oGood.LookupAttachment = function() return 1 end
		oGood.GetAttachment = function() return { Pos = Vector(10, 0, 32) } end
		particleLog.addReturnNil = true
		local sNilPart = makeShield(oGood)
		check(pcall(function() sNilPart:Think() end) and particleLog.created == 1 and particleLog.finished == 1,
			shieldName .. "-4 emitter:Add==nil 时仍调用 emitter:Finish()")

		-- DrawTranslucent maxhp == 0 防除零
		local sZeroHp = makeShield(oGood, 0)
		local modColor = nil
		local origMod = render.SetColorModulation
		render.SetColorModulation = function(r, g, b) if not modColor then modColor = { r, g, b } end end
		local okDraw = pcall(function() sZeroHp:DrawTranslucent() end)
		render.SetColorModulation = origMod
		check(okDraw and modColor and modColor[1] == 0,
			shieldName .. "-5 GetMaxObjectHealth()==0 时不产生 NaN/Inf")
	end

	-- 5k. ZSPackUp 事务助手：异常回滚防锁死、显式 return false 允许重试、并发重入阻止、成功锁定
	resetGlobals()
	loadEntity("status_packup/init.lua", true)
	local txPl = makePlayer()
	local txEntErr = makeDeployable({}, "prop_gunturret")
	local txErrRet = ZSPackUp.Execute(txEntErr, txPl, function() error("simulated pack error") end)
	check(txErrRet == true and not txEntErr._PackInFlight and not txEntErr.PackedUp and ZSPackUp.CanPack(txEntErr),
		"ZSPACKUP-1 回调抛错时回滚 _PackInFlight 防永久锁死")

	local txEntRetry = makeDeployable({}, "prop_gunturret")
	local attempt = 0
	local rRetry1 = ZSPackUp.Execute(txEntRetry, txPl, function()
		attempt = attempt + 1
		return false
	end)
	local rRetry2 = ZSPackUp.Execute(txEntRetry, txPl, function(ent, owner)
		attempt = attempt + 1
		owner:PushPackedItem(ent._class, ent._hp)
	end)
	check(rRetry1 == true and rRetry2 == false and attempt == 2 and txEntRetry.PackedUp and #txPl._packedItems == 1,
		"ZSPACKUP-2 显式返回 false 允许重试，成功置 PackedUp 且仅发物 1 次")

	local txEntReent = makeDeployable({}, "prop_gunturret")
	local innerRet = nil
	local outerRet = ZSPackUp.Execute(txEntReent, txPl, function(ent, owner)
		innerRet = ZSPackUp.Execute(ent, owner, function()
			error("re-entrant call must be blocked")
		end)
	end)
	check(outerRet == false and innerRet == true and txEntReent.PackedUp and not txEntReent._PackInFlight,
		"ZSPACKUP-3 事务执行中阻止并发/递归重入")

	-- 5l. status_freeze/init.lua Extend 单次步长(4s)与剩余总时长上限(10s)
	resetGlobals()
	local frInit = loadEntity("status_freeze/init.lua", true)
	curTime = 100.0
	local frOwner = makePlayer({ alive = true, team = TEAM_UNDEAD })
	frOwner.SetNWFloat = function() end
	local fr = attachMethods({
		_valid = true,
		DieTime = 102.0,
		_startTime = 100.0,
		_duration = 2.0,
		GetOwner = function() return frOwner end,
		GetStartTime = function(s) return s._startTime end,
		SetStartTime = function(s, v) s._startTime = v end,
		GetDuration = function(s) return s._duration end,
		SetDuration = function(s, v) s._duration = v end,
		GetRemaining = function(s) return math.max(0, s._startTime + s._duration - CurTime()) end,
	}, frInit)
	fr:Extend(-5)
	fr:Extend(0 / 0)
	check(fr.DieTime == 102.0 and fr._duration == 2.0, "FREEZE-1 忽略负数与 NaN 延长时长")
	fr:Extend(50)
	check(fr.DieTime == 106.0 and fr._duration == 6.0, "FREEZE-2 单次 Extend 步长钳制为 4s", fr.DieTime)
	fr:Extend(4)
	fr:Extend(4)
	fr:Extend(4)
	check(fr.DieTime == 110.0 and fr:GetRemaining() == 10.0, "FREEZE-3 累计剩余时长钳制为 10s", fr:GetRemaining())
	curTime = 120.0
	fr:Extend(20)
	check(fr.DieTime == 124.0 and fr:GetRemaining() == 4.0, "FREEZE-4 到期后重置 StartTime 并按步长钳制")

	-- 5m. prop_gunturret_pulse/init.lua 不含残留 [FREEZE-DBG] 且可正常触发 ApplyFreeze
	resetGlobals()
	local fpPulse = io.open(ENT_DIR .. "/prop_gunturret_pulse/init.lua", "r")
	local pulseSrc = fpPulse:read("*a")
	fpPulse:close()
	check(not pulseSrc:find("FREEZE%-DBG"), "FREEZETURRET-1 已移除残留 [FREEZE-DBG] 调试输出")

	local ftInit = loadEntity("prop_gunturret_pulse/init.lua", true)
	local ftTarget = makePlayer({ alive = true, team = TEAM_UNDEAD })
	local extended = 0
	ftTarget.GetFreezeEffectMult = function() return 1 end
	ftTarget.GetStatus = function() return { Extend = function(_, a) extended = extended + a end } end
	local ftOwner = makePlayer({ alive = true, team = TEAM_HUMAN })
	local ftEnt = makeDeployable(ftInit, "prop_gunturret_pulse", {
		_owner = ftOwner, _ammo = 10, _nextFire = 0, FireDelay = 0.2, FreezeRate = 3, AmmoPerShot = 1,
		GetManualControl = function() return false end,
		GetTarget = function() return ftTarget end,
	})
	ftEnt:FireTurret(Vector(0, 0, 0), Vector(1, 0, 0))
	check(math.abs(extended - 0.6) < 0.001 and ftEnt:GetAmmo() == 9, "FREEZETURRET-2 冰冻炮塔正常累加时长并扣弹")
end

print(string.format("\n45_security_entities: %d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
