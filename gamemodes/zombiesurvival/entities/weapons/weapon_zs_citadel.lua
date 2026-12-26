-- AddCSLuaFile() should be at the top of the file.
AddCSLuaFile()

SWEP.VElements = {
["base"] = { type = "Model", model = "models/props_combine/CombineTrain01a.mdl", bone = "v_weapon.m249", rel = "", pos = Vector(0, 2.8, 7.665), angle = Angle(-90, 0, -90), size = Vector(0.05, 0.019, 0.019), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["battery"] = { type = "Model", model = "models/Items/battery.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base", pos = Vector(-2.8, 0.08, 4.16), angle = Angle(90, 0, 0), size = Vector(0.5, 0.5, 1.3), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["box"] = { type = "Model", model = "models/Items/combine_rifle_cartridge01.mdl", bone = "v_weapon.ammobox", rel = "", pos = Vector(2.241, -3.002, 0.075), angle = Angle(0, 0, -90), size = Vector(0.75, 0.75, 0.75), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet1", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet+"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet2", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet3", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet+++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet4", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet5", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet+++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet6", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet++++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet7", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet+++++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet8", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet++++++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet9", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["bullet+++++++++"] = { type = "Model", model = "models/props_lab/labpart.mdl", bone = "v_weapon.bullet10", rel = "", pos = Vector(-0.002, 0.072, -0.024), angle = Angle(0, 0, 0), size = Vector(0.077, 0.077, 0.077), color = Color(112, 247, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["cover"] = { type = "Model", model = "models/props_combine/combine_barricade_short01a.mdl", bone = "v_weapon.receiver", rel = "", pos = Vector(-2.894, -0.438, 0.487), angle = Angle(-90, 180, 90), size = Vector(0.1, 0.15, 0.055), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["muzzle"] = { type = "Model", model = "models/props_combine/combinethumper002.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base", pos = Vector(-15.248, -0.19, 4.56), angle = Angle(180, 90, -90), size = Vector(0.03, 0.03, 0.04), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} }
}
SWEP.WElements = {
["base"] = { type = "Model", model = "models/props_combine/CombineTrain01a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(6.092, 0.609, -3.327), angle = Angle(172.455, 0, 1), size = Vector(0.05, 0.019, 0.019), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["battery"] = { type = "Model", model = "models/Items/battery.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base", pos = Vector(-2.8, 0.08, 4.16), angle = Angle(90, 0, 0), size = Vector(0.5, 0.5, 1.3), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["box"] = { type = "Model", model = "models/Items/combine_rifle_cartridge01.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base", pos = Vector(-4.899, 2.091, 0.747), angle = Angle(0, -90, 0), size = Vector(0.95, 0.95, 0.95), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["cover"] = { type = "Model", model = "models/props_combine/combine_barricade_short01a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base", pos = Vector(0.27, -0.597, 5.794), angle = Angle(-90, 180, 90), size = Vector(0.1, 0.15, 0.055), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} },
["muzzle"] = { type = "Model", model = "models/props_combine/combinethumper002.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base", pos = Vector(-15.248, -0.19, 4.56), angle = Angle(180, 90, -90), size = Vector(0.03, 0.03, 0.04), color = Color(255, 255, 255, 255), surpresslightning = false, material = "", skin = 0, bodygroup = {} }
}

SWEP.ViewModelBoneMods = {
	["v_weapon.ammobox"] = { scale = Vector(0.01, 0.01, 0.01), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
	["v_weapon.handle"] = { scale = Vector(0.01, 0.01, 0.01), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
	["v_weapon.receiver"] = { scale = Vector(0.01, 0.01, 0.01), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) }
}

SWEP.PrintName = ""..translate.Get("weapon_zs_citadel")
SWEP.Description = "轻型等离子机枪，威力大、射速快，但后坐力大。"
SWEP.Base					= "weapon_zs_base"

SWEP.UseHands = true
SWEP.Slot					= 3
SWEP.SlotPos				= 0
SWEP.ViewModel 				= "models/weapons/cstrike/c_mach_m249para.mdl"
SWEP.WorldModel				= "models/weapons/w_mach_m249para.mdl"
SWEP.ViewModelFlip 			= false
SWEP.HoldType				= "ar2"

SWEP.Primary.Damage			= 50
SWEP.Primary.NumShots		= 1
SWEP.Primary.Sound			= Sound("weapons/citadel_fire.wav")
SWEP.Primary.ClipSize		= 100
SWEP.Primary.SpareClip		= 200
SWEP.Primary.DefaultClip = 200
SWEP.Primary.Delay			= 0.08
SWEP.Primary.Ammo			= "ar2"
SWEP.Primary.Automatic 		= true
SWEP.Tier = 5
SWEP.ConeMax = 4
SWEP.ConeMin = 1.2
SWEP.HUD3DBone = "v_weapon.m249"
SWEP.HUD3DPos = Vector(1.4, -1.3, 5)
SWEP.HUD3DAng = Angle(180, 0, -15)
SWEP.HUD3DScale = 0.015
SWEP.TracerName = "AR2Tracer"
-- 蓝色等离子枪口焰与动态光（匹配 AR2Tracer 与枪身青蓝光条；粒子来自 arc9_fas_muzzleflashes.pcf）
SWEP.MuzzleParticle = { "new_muzzle_center_blue", "muzzle_glow_blue", "muzzle_trace_blue" }
SWEP.MuzzleLight = { r = 80, g = 195, b = 255, Brightness = 2.0, Decay = 2800, Size = 220, DieTime = 0.08 }
-- [机瞄配置 · ARC9 形式] Pos/Ang=开镜贴瞄偏移
SWEP.IronSights = {
	Magnification = 1.15,
	Pos = Vector(-5.88, -13.76, 1.8),
	Ang = Angle(0, 0, 0),
}

-- ==== 枪口锚点（跟随自定义 VElements/WElements 的 base + muzzle，避免回退 CS:S M249 原生枪口）====
-- 原因：本武器隐藏/覆盖了 c_mach_m249para.mdl 原枪身，实际可见枪口为 rel="base" 的
-- VElements["muzzle"]（combinethumper002.mdl）；未声明 QCA 时 SpawnMuzzleFX 会挂到原生
-- M249 的 1 号附件，导致枪口焰相对实际枪口左上偏移。
-- 此处复用 cl_model.lua 的 GetBoneOrientation 直接换算 Screen 渲染位姿（base 的 -Forward 为枪口方向），
-- 避免手填骨骼局部坐标时受 ViewModelFlip/RotateAroundAxis 符号约定影响。
local function ResolveCitadelMuzzle(wep, elems, ent)
	if not (elems and wep.GetBoneOrientation and IsValid(ent)) then return nil end
	local el = elems["muzzle"]
	if not (el and el.pos) then return nil end

	local bp, ba = wep:GetBoneOrientation(elems, el, ent)
	if not (bp and ba) then return nil end

	local pos = bp + ba:Forward() * el.pos.x + ba:Right() * el.pos.y + ba:Up() * el.pos.z
	local ang = (-ba:Forward()):Angle()
	return pos, ang
end

function SWEP:HasCustomMuzzleQCA()
	return true
end

function SWEP:GetQCA(name, wm)
	if name == "muzzle" and CLIENT and self.GetBoneOrientation then
		if wm then
			local p, a = ResolveCitadelMuzzle(self, self.WElements, self)
			if p and a then return p, a, true end
		else
			local owner = self:GetOwner()
			local vm = IsValid(owner) and owner.GetViewModel and owner:GetViewModel()
			local p, a = ResolveCitadelMuzzle(self, self.VElements, vm)
			if p and a then return p, a, true end
		end
	end

	local base = self.BaseClass
	if base and base.GetQCA then
		return base.GetQCA(self, name, wm)
	end
	return nil
end

