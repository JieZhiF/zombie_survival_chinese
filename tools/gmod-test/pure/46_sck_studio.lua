-- ============================================================================
-- 46_sck_studio.lua — SCK 工作台纯逻辑：武器源码导入、继承合并、替换/合并、TPIK 分享串
--
-- 运行：
--     luajit tools/gmod-test/pure/46_sck_studio.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local ROOT = here .. "/../../.."

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/sck/sh_sck_studio.lua")

local function read_file(path)
	local f = io.open(ROOT .. "/gamemodes/zombiesurvival/entities/" .. path, "r")
	if not f then
		return nil
	end
	local src = f:read("*a")
	f:close()
	return src
end

local m4 = ZSSCKStudio.ImportFromSources("weapon_zs_m4", read_file)
local nv, nw = 0, 0
for _ in pairs(m4.VElements or {}) do nv = nv + 1 end
for _ in pairs(m4.WElements or {}) do nw = nw + 1 end
check(m4.supported == true, "M4 import is supported")
check(m4.ViewModel == "models/weapons/cstrike/c_rif_m4a1.mdl", "M4 view model")
check(m4.HoldType == "ar2", "M4 hold type survives base chain")
check(m4.ViewModelFlip == false, "M4 last ViewModelFlip wins")
check(nv >= 80, "M4 view elements parsed, got " .. tostring(nv))
check(m4.derivedWorld == true and nw > 0, "M4 world elements derived from WElementsFromView")
check(m4.WElements.stvol and m4.WElements.stvol.bone == "ValveBiped.Bip01_R_Hand", "derived stvol uses world bone")
check(m4.ViewModelBoneMods and m4.ViewModelBoneMods["v_weapon.m4_Parent"] ~= nil, "M4 bone mods imported")
check(m4.BaseChain[1] == "weapon_zs_base" and m4.BaseChain[#m4.BaseChain] == "weapon_zs_m4", "base chain parent then child")

local wrench = ZSSCKStudio.ImportFromSources("weapon_zs_wrench", read_file)
check(wrench.supported and wrench.VElements and wrench.VElements.base ~= nil, "folder weapon wrench imports VElements")
check(wrench.WElements and wrench.WElements.base ~= nil, "folder weapon wrench imports WElements")

local empty = ZSSCKStudio.ImportFromSources("weapon_zs_does_not_exist", read_file)
check(empty.supported ~= true, "missing weapon is unsupported")

local current = {
	v_models = { keep = { type = "Model", model = "models/props_junk/PopCan01a.mdl", pos = { x = 1, y = 0, z = 0 } } },
	w_models = {},
	v_bonemods = {},
}
local replaced = ZSSCKStudio.BuildPreset(m4, current, "replace")
check(replaced.v_models.keep == nil and replaced.v_models.stvol ~= nil, "replace drops previous elements")
local merged = ZSSCKStudio.BuildPreset(m4, current, "merge")
check(merged.v_models.keep ~= nil and merged.v_models.stvol ~= nil, "merge keeps previous elements")

local pose = ZSSCKStudio.DefaultPose()
pose.states.idle.pos.x = 3.5
pose.holdtype = "ar2"
local share = ZSSCKStudio.EncodePoseShare(pose)
local decoded = ZSSCKStudio.DecodePoseShare(share)
check(decoded and math.abs(decoded.states.idle.pos.x - 3.5) < 0.001 and decoded.holdtype == "ar2", "TPIK share string roundtrip")
check(ZSSCKStudio.DecodePoseShare("nope") == nil, "bad share prefix rejected")

local lua = ZSSCKStudio.ExportPoseLua(pose)
check(lua:find("SWEP.WorldModelOffset", 1, true) and lua:find("SWEP.ZSTPIKPose", 1, true), "pose exports WorldModelOffset and ZSTPIKPose")

check(ZSSCKStudio.ClassFromFileName("weapons/weapon_zs_m4.lua") == "weapon_zs_m4", "class from flat file")
check(ZSSCKStudio.ClassFromFileName("weapons/weapon_zs_wrench/cl_init.lua") == "weapon_zs_wrench", "class from folder file")

local bad = ZSSCKStudio.ParseWeaponSource("SWEP.VElements = { [\"x\"] = { model = os.date() } }")
check(bad ~= nil and (bad.VElements == nil or bad.VElements.x == nil), "non-literal element value is not executed")

if failures > 0 then
	print(failures .. " failed")
	os.exit(1)
end
print("all passed")
