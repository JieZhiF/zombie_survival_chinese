AddCSLuaFile()
DEFINE_BASECLASS("weapon_zs_base")

if CLIENT then
	SWEP.PrintName = ""..translate.Get("weapon_zs_specterviper")
	SWEP.Description = ""..translate.Get("weapon_zs_specterviper_description")
	SWEP.Slot = 1
	SWEP.SlotPos = 0

	SWEP.ViewModelFOV = 75
	SWEP.ViewModelFlip = false

	SWEP.HUD3DBone = "v_weapon.slide_right"
	SWEP.HUD3DPos = Vector(1, 0.1, -1) + Vector(0.16, 0, 0)
	SWEP.HUD3DAng = Angle(180, 0, 0)
	SWEP.HUD3DScale = 0.015

	SWEP.ShowViewModel = true
	SWEP.ShowWorldModel = false

	SWEP.VMPos = Vector(-0.56, -7, -1)
	SWEP.VMAng = Angle(0, 0, 0)

	SWEP.LerpLeft = Angle(0, 0, 0)
	SWEP.LerpRight = Angle(0, 0, 0)
	SWEP.LerpFOV = 75

	SWEP.ViewModelBoneMods = {
		["v_weapon.elite_left"] = { scale = Vector(0.1, 0.1, 0.1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["v_weapon.elite_right"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["v_weapon.hammer_left"] = { scale = Vector(0.1, 0.1, 0.1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["v_weapon.magazine_left"] = { scale = Vector(0.1, 0.1, 0.1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["v_weapon.slide_left"] = { scale = Vector(0.1, 0.1, 0.1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["v_weapon.trigger_left"] = { scale = Vector(0.1, 0.1, 0.1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) }
	}

	SWEP.VElements = {
		["LaserSight"] = { type = "Model", model = "models/props_phx2/garbage_metalcan001a.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(1.275, 0.586, 2.955), angle = Angle(0.893, 0, 0), size = Vector(0.374, 0.374, 0.374), color = Color(255, 191, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["LaserSight Module"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left_spectre", pos = Vector(-26.763, -5.85, 5.205), angle = Angle(90, 0, 0), size = Vector(0.045, 0.045, 0.045), color = Color(252, 173, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["Magazine"] = { type = "Model", model = "models/hunter/blocks/cube1x2x025.mdl", bone = "v_weapon.magazine_left", rel = "", pos = Vector(0, 0.95, 0), angle = Angle(0, 0, 90), size = Vector(0.02, 0.02, 0.046), color = Color(83, 56, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["Magazine+"] = { type = "Model", model = "models/hunter/blocks/cube075x2x1.mdl", bone = "v_weapon.magazine_left", rel = "Magazine", pos = Vector(0.082, -0.16, -2.082), angle = Angle(0, 0, -76.981), size = Vector(0.021, 0.045, 0.025), color = Color(244, 104, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["cover_back"] = { type = "Model", model = "models/props_phx/construct/metal_wire1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(0.01, -0.65, -0.39), angle = Angle(0, 0, -90), size = Vector(0.018, 0.02, 0.02), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["cover_front"] = { type = "Model", model = "models/mechanics/solid_steel/sheetmetal_box90_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(0.01, -0.77, -0.42), angle = Angle(-180, 0, -45), size = Vector(0.009, 0.01, 0.01), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["cover_lens"] = { type = "Model", model = "models/props_phx/construct/glass/glass_plate1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(0.01, -0.692, -0.42), angle = Angle(-180, 0, -90), size = Vector(0.015, 0.015, 0.015), color = Color(255, 123, 0, 70), surpresslightning = true, bonemerge = false, highrender = true, nocull = false, material = "models/shadertest/vertexlit", skin = 0, bodygroup = {} },
		["dot"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_Spine4", rel = "cover_lens", pos = Vector(0, 0, 0), size = { x = 0.113, y = 0.113 }, color = Color(0, 255, 255, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["ductape_front"] = { type = "Model", model = "models/XQM/CoasterTrack/special_full_loop_3.mdl", bone = "v_weapon.elite_right", rel = "right_viper+", pos = Vector(0.436, 0.487, 2.853), angle = Angle(180, -82.434, -87.825), size = Vector(0.003, 0.013, 0.006), color = Color(89, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["eye_left"] = { type = "Sprite", sprite = "sprites/glow1", bone = "ValveBiped.Bip01_Spine4", rel = "fakesight_charm", pos = Vector(-0.162, -0.177, -0.157), size = { x = 0.537, y = 0.537 }, color = Color(0, 150, 0, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["eye_right"] = { type = "Sprite", sprite = "sprites/glow1", bone = "ValveBiped.Bip01_Spine4", rel = "fakesight_charm", pos = Vector(-0.162, 0.229, -0.157), size = { x = 0.537, y = 0.537 }, color = Color(0, 150, 0, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["fakesight_charm"] = { type = "Model", model = "models/Gibs/Antlion_gib_Large_2.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(-1.397, 0.476, -0.059), angle = Angle(90, 0, 180), size = Vector(-0.045, -0.045, -0.045), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["fang_sprite"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(0.3, 0.008, 10.037), size = { x = 0.56, y = 0.56 }, color = Color(190, 255, 0, 104), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["ironsight_back_left_glow"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(-1.216, 0.359, -2.26), size = { x = 0.17, y = 0.17 }, color = Color(255, 255, 255, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["ironsight_back_right_glow"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(-1.216, 0.599, -2.26), size = { x = 0.17, y = 0.17 }, color = Color(255, 255, 255, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["ironsight_front_glow+"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_Spine4", rel = "right_viper+", pos = Vector(-1.298, 0.46, 4.812), size = { x = 0.17, y = 0.17 }, color = Color(255, 255, 255, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["kingslayer_base"] = { type = "Model", model = "models/hunter/blocks/cube075x1x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "left_spectre", pos = Vector(-23.637, -5.92, 2.907), angle = Angle(0, 90, 0), size = Vector(0.024, 0.04, 0.015), color = Color(110, 110, 110, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["kingslayer_rightadjuster"] = { type = "Model", model = "models/Mechanics/gears/gear12x12_large.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(-0.474, -0.406, -0.191), angle = Angle(90, 9, 0), size = Vector(0.005, 0.005, 0.005), color = Color(108, 108, 108, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["kingslayer_rightadjuster+"] = { type = "Model", model = "models/props_phx/gears/bevel9.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(-0.474, 0.154, -0.191), angle = Angle(92.83, -90, 90), size = Vector(0.024, 0.024, 0.024), color = Color(142, 142, 142, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["laser"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.5), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.218), color = Color(255, 0, 0, 140), surpresslightning = true, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["laser+"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.1), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.422), color = Color(255, 0, 0, 144), surpresslightning = true, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["laser++"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.1), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.728), color = Color(255, 0, 0, 70), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["left"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(0.44, -0.572, -0.2), angle = Angle(0, 0, 0), size = Vector(0.01, 0.032, 0.01), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["left_slide"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "left", pos = Vector(-0.001, 0.015, -0.227), angle = Angle(0, 0, -4), size = Vector(0.01, 0.032, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["left_spectre"] = { type = "Model", model = "models/weapons/cstrike/c_pist_usp.mdl", bone = "ValveBiped.Bip01_L_Hand", rel = "", pos = Vector(-18.667, 7.586, 7.262), angle = Angle(180, 0, 0), size = Vector(-1, -1, -1), color = Color(224, 139, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["right"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "kingslayer_base", pos = Vector(-0.31, -0.571, -0.2), angle = Angle(0, 0, 0), size = Vector(0.01, 0.032, 0.01), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "right", pos = Vector(-0.001, 0.015, -0.227), angle = Angle(0, 0, -4), size = Vector(0.01, 0.032, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide++"] = { type = "Model", model = "models/props_phx/construct/metal_plate1_tri.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "left", pos = Vector(-0.115, 0.39, -0.26), angle = Angle(90, 0, -180), size = Vector(0.006, 0.02, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide+++"] = { type = "Model", model = "models/props_phx/construct/metal_plate1_tri.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "left", pos = Vector(-0.866, 0.418, -0.26), angle = Angle(90, 0, -180), size = Vector(0.006, 0.02, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_viper+"] = { type = "Model", model = "models/weapons/w_knife_t.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(5.074, 1.8, -2.935), angle = Angle(88.6, 0, 179), size = Vector(0.198, 0.373, 0.626), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} },
		["right_viper++"] = { type = "Model", model = "models/props_junk/harpoon002a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(0.232, 0.092, 4.64), angle = Angle(90, 0, -90), size = Vector(0.095, 0.12, 0.095), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} },
		["right_viper+++"] = { type = "Model", model = "models/props_junk/meathook001a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(0.401, 0, 4.75), angle = Angle(0, -90, -180), size = Vector(-0.007, 0.05, 0.095), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} }
	}

	SWEP.WElements = {
		["LaserSight"] = { type = "Model", model = "models/props_phx2/garbage_metalcan001a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(1.275, 0.586, 2.955), angle = Angle(0.893, 0, 0), size = Vector(0.374, 0.374, 0.374), color = Color(255, 191, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["LaserSight Module"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left_spectre", pos = Vector(4.248, -0.12, 4.288), angle = Angle(-92, 0, 0), size = Vector(0.045, 0.045, 0.045), color = Color(252, 173, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["Right_elite"] = { type = "Model", model = "models/weapons/w_pist_elite_single.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(3.491, 0.899, 2.729), angle = Angle(180, 176.795, 0), size = Vector(1, 1, 1), color = Color(255, 114, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["cover_back"] = { type = "Model", model = "models/props_phx/construct/metal_wire1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(0.01, -0.65, -0.39), angle = Angle(0, 0, -90), size = Vector(0.018, 0.02, 0.02), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["cover_front"] = { type = "Model", model = "models/mechanics/solid_steel/sheetmetal_box90_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(0.01, -0.77, -0.42), angle = Angle(-180, 0, -45), size = Vector(0.009, 0.01, 0.01), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["cover_lens"] = { type = "Model", model = "models/props_phx/construct/glass/glass_plate1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(0.01, -0.692, -0.42), angle = Angle(-180, 0, -90), size = Vector(0.015, 0.015, 0.015), color = Color(255, 123, 0, 70), surpresslightning = true, bonemerge = false, highrender = true, nocull = false, material = "models/shadertest/vertexlit", skin = 0, bodygroup = {} },
		["dot"] = { type = "Sprite", sprite = "sprites/orangecore1", bone = "ValveBiped.Bip01_R_Hand", rel = "cover_lens", pos = Vector(0, 0, 0), size = { x = 0.113, y = 0.113 }, color = Color(0, 255, 255, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["ductape_front"] = { type = "Model", model = "models/XQM/CoasterTrack/special_full_loop_3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(0.436, 0.647, 2.853), angle = Angle(180, -82.434, -87.825), size = Vector(0.003, 0.013, 0.006), color = Color(89, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["eye_left"] = { type = "Sprite", sprite = "sprites/glow1", bone = "ValveBiped.Bip01_R_Hand", rel = "fakesight_charm", pos = Vector(-0.162, -0.177, -0.157), size = { x = 0.537, y = 0.537 }, color = Color(0, 150, 0, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["eye_right"] = { type = "Sprite", sprite = "sprites/glow1", bone = "ValveBiped.Bip01_R_Hand", rel = "fakesight_charm", pos = Vector(-0.162, 0.229, -0.157), size = { x = 0.537, y = 0.537 }, color = Color(0, 150, 0, 255), nocull = true, additive = true, vertexalpha = true, vertexcolor = true, ignorez = false },
		["fakesight_charm"] = { type = "Model", model = "models/Gibs/Antlion_gib_Large_2.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(-1.397, 0.476, -0.059), angle = Angle(90, 0, 180), size = Vector(-0.045, -0.045, -0.045), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["kingslayer_base"] = { type = "Model", model = "models/hunter/blocks/cube075x1x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left_spectre", pos = Vector(1.389, -0.02, 6.499), angle = Angle(180, -90, 0), size = Vector(0.024, 0.04, 0.015), color = Color(110, 110, 110, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["kingslayer_rightadjuster"] = { type = "Model", model = "models/Mechanics/gears/gear12x12_large.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(-0.474, -0.406, -0.191), angle = Angle(90, 9, 0), size = Vector(0.005, 0.005, 0.005), color = Color(108, 108, 108, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["kingslayer_rightadjuster+"] = { type = "Model", model = "models/props_phx/gears/bevel9.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(-0.474, 0.154, -0.191), angle = Angle(92.83, -90, 90), size = Vector(0.024, 0.024, 0.024), color = Color(142, 142, 142, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["laser"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.5), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.218), color = Color(255, 0, 0, 140), surpresslightning = true, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["laser+"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.1), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.422), color = Color(255, 0, 0, 144), surpresslightning = true, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["laser++"] = { type = "Model", model = "models/props_c17/oildrum001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "LaserSight Module", pos = Vector(0, 0, 0.1), angle = Angle(0, 0, 0), size = Vector(0.006, 0.006, 0.728), color = Color(255, 0, 0, 70), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/debug/debugwhite", skin = 0, bodygroup = {} },
		["left"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(0.44, -0.572, -0.2), angle = Angle(0, 0, 0), size = Vector(0.01, 0.032, 0.01), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["left_slide"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left", pos = Vector(-0.001, 0.015, -0.227), angle = Angle(0, 0, -4), size = Vector(0.01, 0.032, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["left_spectre"] = { type = "Model", model = "models/weapons/w_pist_usp_silencer.mdl", bone = "ValveBiped.Bip01_L_Hand", rel = "", pos = Vector(3.273, 1.071, -2.237), angle = Angle(-4.993, -12.156, 0), size = Vector(1, 1, 1), color = Color(224, 139, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["right"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "kingslayer_base", pos = Vector(-0.31, -0.571, -0.2), angle = Angle(0, 0, 0), size = Vector(0.01, 0.032, 0.01), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right", pos = Vector(-0.001, 0.015, -0.227), angle = Angle(0, 0, -4), size = Vector(0.01, 0.032, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide++"] = { type = "Model", model = "models/props_phx/construct/metal_plate1_tri.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left", pos = Vector(-0.115, 0.39, -0.26), angle = Angle(90, 0, -180), size = Vector(0.006, 0.02, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_slide+++"] = { type = "Model", model = "models/props_phx/construct/metal_plate1_tri.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "left", pos = Vector(-0.866, 0.418, -0.26), angle = Angle(90, 0, -180), size = Vector(0.006, 0.02, 0.035), color = Color(170, 170, 170, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "models/props_trainstation/trainstation_ornament001", skin = 0, bodygroup = {} },
		["right_viper+"] = { type = "Model", model = "models/weapons/w_knife_t.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Right_elite", pos = Vector(2.001, -0.519, 5.932), angle = Angle(-90.391, 180, 179), size = Vector(0.198, 0.373, 0.626), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} },
		["right_viper++"] = { type = "Model", model = "models/props_junk/harpoon002a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(0.232, 0.092, 4.64), angle = Angle(90, 0, -90), size = Vector(0.095, 0.12, 0.095), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} },
		["right_viper+++"] = { type = "Model", model = "models/props_junk/meathook001a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "right_viper+", pos = Vector(0.401, 0, 4.75), angle = Angle(0, -90, -180), size = Vector(-0.007, 0.05, 0.095), color = Color(153, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/metal_wheel", skin = 0, bodygroup = {} }
	}
end

SWEP.Base = "weapon_zs_base"
SWEP.HoldType = "duel"
SWEP.Category = "ZS Guns unofficial"

SWEP.ViewModel = "models/weapons/cstrike/c_pist_elite.mdl"
SWEP.WorldModel = "models/weapons/w_pist_elite.mdl"
SWEP.UseHands = true

SWEP.CSMuzzleFlashes = true

SWEP.ReloadDelay = 2

SWEP.Primary.Sound = "weapons/elite/elite-1.wav"
SWEP.Primary.Damage = 52
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 0.2
SWEP.Recoil = 0.1
SWEP.HeadshotMulti = 0.85

SWEP.Primary.ClipSize = 32
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "pistol"
GAMEMODE:SetupDefaultClip(SWEP.Primary)

SWEP.IronSightsPos = Vector(-2.56, 0, 1.919)
SWEP.IronSightsAng = Vector(0, 0, 0)

SWEP.ConeMax = 2.268
SWEP.ConeMin = 1.2

SWEP.WalkSpeed = 255
SWEP.Tier = 4

SWEP.Secondary.ClipSize = -0
SWEP.Secondary.DefaultClip = -0
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"
SWEP.Secondary.Delay = 30

SWEP.reloadtimer = 0
SWEP.nextreloadfinish = 0

SWEP.FireAnimSpeed = 2

SWEP.Spawnable = true
SWEP.AdminSpawnable = true
SWEP.AdminOnly = false

SWEP.DrawCrosshair = true
SWEP.DrawAmmo = true

SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false

SWEP.FastFireDuration = 5
SWEP.FastFireCooldown = 15
SWEP.NextFastFireUse = 0
SWEP.FastFireActive = false
SWEP.FastFireEndTime = 0

if CLIENT then
	local mat = Material("models/props_canal/metalwall005b")
	function SWEP:PreDrawViewModel()
		render.SetColorModulation(0.2, 1, 0.2)
		render.MaterialOverrideByIndex(0, mat)
	end
end

function SWEP:EmitFireSound()
	if (self:Clip1() % 2 == 0) then
		self:EmitSound(self.Primary.Sound, math.random(90, 110), 255, 1, CHAN_WEAPON + 5)
		self:EmitSound("weapons/p228/p228-1.wav", 100, math.random(115, 130), 1, CHAN_WEAPON + 20)
	else
		self:EmitSound(self.Primary.Sound, 45, math.random(160, 180), 1, CHAN_WEAPON + 5)
		self:EmitSound("weapons/usp/usp1.wav", 100, math.random(60, 80), 1, CHAN_WEAPON + 20)
		self:EmitSound("weapons/m4a1/m4a1-1.wav", 100, math.random(60, 80), 1, CHAN_WEAPON + 2)
	end
end

function SWEP:SendWeaponAnimation()
	local owner = self:GetOwner()
	if not IsValid(owner) then return end
	local vm = owner:GetViewModel()
	if not IsValid(vm) then return end
	if (self:Clip1() % 2 == 0) then
		vm:SendViewModelMatchingSequence(vm:LookupSequence("shoot_left1"))
	else
		vm:SendViewModelMatchingSequence(vm:LookupSequence("shoot_right1"))
	end
end

if CLIENT then
	local SpriteMat = Material("sprites/glow04_noz")
	local colSprite = Color(255, 0, 0, 255)
	local spriteOffset = Vector(0, 0, 3)

	function SWEP:PostDrawViewModel(vm, wep, ply)
		render.SetColorModulation(1, 1, 1)
		render.MaterialOverrideByIndex(0)

		if self.ShowViewModel == false then
			render.SetBlend(1)
		end

		if self.HUD3DPos and GAMEMODE:ShouldDraw3DWeaponHUD() then
			local pos, ang = self:GetHUD3DPos(vm)
			if pos then
				self:Draw3DHUD(vm, pos, ang)
			end
		end

		if not IsValid(self) or not IsValid(vm) then return end

		local att = vm:GetAttachment(2)
		if not att then return end

		local startPos = att.Pos
		local ang = att.Ang
		local endPos = startPos + ang:Forward() * 5000

		local owner = self:GetOwner()
		local tr = util.TraceLine({
			start = startPos,
			endpos = endPos,
			filter = IsValid(owner) and owner or ply
		})

		cam.Start3D()
			render.SetMaterial(SpriteMat)
			render.DrawSprite(tr.HitPos - spriteOffset, 8, 8, colSprite)
		cam.End3D()
	end

	local texGradDown = surface.GetTextureID("VGUI/gradient_down")
	local colHUD = Color(170, 20, 20)

	function SWEP:DrawHUD()
		local scrW = ScrW()
		local scrH = ScrH()
		local screenscale = BetterScreenScale()
		local width = 200
		local height = 30
		local x, y = scrW - width - 32, scrH - height - 105 * screenscale
		local ratio = 0
		if self.NextFastFireUse and CurTime() < self.NextFastFireUse then
			ratio = (self.NextFastFireUse - CurTime()) / self.FastFireCooldown
			ratio = math.Clamp(ratio, 0, 1)
		end

		if ratio > 0 then
			surface.SetDrawColor(5, 5, 5, 180)
			surface.DrawRect(x - 30, y - 50, width, height)

			surface.SetDrawColor(255, 0, 0, 180)
			surface.SetTexture(texGradDown)
			surface.DrawTexturedRect(x - 30, y - 50, width * (1 - ratio), height)

			surface.SetDrawColor(255, 0, 0, 180)
			surface.DrawOutlinedRect(x - 30, y - 50, width + 2, height + 2)

			draw.SimpleTextBlur(translate.Get("specterviper_recharge"), "ZSHUDFontSmaller", x - 30 + width / 2, y - 80 * screenscale, colHUD, TEXT_ALIGN_CENTER)
		else
			draw.SimpleTextBlur(translate.Get("specterviper_gunslinger_ready"), "ZSHUDFontSmaller", x - 30 + width / 2, y - 35 * screenscale, colHUD, TEXT_ALIGN_CENTER)
		end

		BaseClass.DrawHUD(self)
	end
end

function SWEP:PrimaryAttack()
	if not self:CanPrimaryAttack() then return end
	local delay = self.Primary.Delay
	if self.FastFireActive then
		delay = delay / 2
	end

	self:SetNextPrimaryFire(CurTime() + delay)
	self:EmitFireSound()
	self:TakeAmmo()
	self:ShootBullets(self.Primary.Damage, self.Primary.NumShots, self:GetCone())
	self.IdleAnimation = CurTime() + self:SequenceDuration()
end

function SWEP:SecondaryAttack()
	if CurTime() < self.NextFastFireUse then return end

	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	self.FastFireActive = true
	self.FastFireEndTime = CurTime() + self.FastFireDuration
	self.NextFastFireUse = CurTime() + self.FastFireCooldown

	self:EmitSound("npc/env_headcrabcanister/incoming.wav", 80, math.Rand(120, 135))
	self.ConeMax = 3.3
	self.ConeMin = 3.3
	self.ReloadSpeed = 1.4

	local pos = owner:GetPos()
	local tr = util.TraceLine({
		start = pos,
		endpos = pos - Vector(0, 0, 1000),
		mask = MASK_SOLID
	})
	local groundPos = tr.HitPos or pos

	local effect = EffectData()
	effect:SetStart(groundPos)
	effect:SetOrigin(groundPos)
	effect:SetEntity(owner)
	effect:SetAttachment(1)
	util.Effect("human_battlecry", effect)

	timer.Simple(5, function()
		if not self:IsValid() then return end
		self:EmitSound("buttons/combine_button3.wav", 80, math.Rand(120, 135))
		self.ConeMax = 2.268
		self.ConeMin = 1.2
		self.ReloadSpeed = 1.0
	end)
	return true
end

function SWEP:Think()
	if CLIENT then
		local targetFOV = self.FastFireActive and 105 or 75
		self.LerpFOV = Lerp(0.1, self.LerpFOV, targetFOV)
		self.ViewModelFOV = self.LerpFOV
	end

	local owner = self:GetOwner()
	if self.FastFireActive and CurTime() >= self.FastFireEndTime then
		self.FastFireActive = false
		if IsValid(owner) then
			owner:EmitSound("buttons/button14.wav")
		end
	end

	if self:GetReloadFinish() > 0 then
		if CurTime() >= self:GetReloadFinish() then
			self:FinishReload()
		end
	elseif self.IdleAnimation and self.IdleAnimation <= CurTime() then
		self.IdleAnimation = nil
		self:SendWeaponAnim(self.IdleActivity)
	end
	if IsValid(owner) and self:GetIronsights() and not owner:KeyDown(IN_ATTACK2) then
		self:SetIronsights(false)
	end
end

local STACK_CHANCE = 0.05

function SWEP.BulletCallback(attacker, tr)
	local hitent = tr.Entity
	if SERVER and attacker:IsValid() and attacker:IsPlayer() then
		if hitent:IsValid() and (hitent:IsPlayer() or hitent:IsNPC() or hitent:IsNextBot()) then
			if math.random() <= STACK_CHANCE then
				local reaperstatus = attacker:GetStatus("reaper")
				if not reaperstatus then
					reaperstatus = attacker:GiveStatus("reaper", 14)
					local effectdata = EffectData()
					effectdata:SetOrigin(tr.HitPos)
					effectdata:SetNormal(tr.HitNormal)
					util.Effect("hit_reaper", effectdata, true, true)
				end

				if IsValid(reaperstatus) then
					reaperstatus:SetDTInt(1, math.min(reaperstatus:GetDTInt(1) + 1, 3))
					attacker:EmitSound("hl1/ambience/particle_suck1.wav", 55, 150 + reaperstatus:GetDTInt(1) * 30, 0.45)
				end
			end
		end
	end
end

function SWEP:OnZombieKilled(zombie)
	if not self.FastFireActive then return end

	local maxclip = self:GetPrimaryClipSize()
	if maxclip <= 0 then return end

	local refill = (IsValid(zombie) and zombie.WasHitInHead and zombie:WasHitInHead()) and 2 or 1
	local current = self:Clip1()
	if current < maxclip then
		self:SetClip1(math.min(current + refill, maxclip))
	end
end

if not CLIENT then return end

-- c_pist_elite.mdl: att[1]=右枪枪口(v_weapon.elite_right, z=7.81), att[2]=左枪枪口(v_weapon.elite_left, z=8.04)
-- att[3]/att[4] 是抛壳窗/击锤位置，不能用于曳光起点
local ELITE_LEFT_MUZZLE_LEN = 8.64 -- sqrt(0.04^2 + 3.16^2 + 8.04^2)

local function GetEliteMuzzlePos(wep, vm)
	local isLeft = (wep:Clip1() % 2 == 0)
	local attIdx = isLeft and 2 or 1
	local att = vm:GetAttachment(attIdx)
	if not (att and isvector(att.Pos)) then return nil, nil, attIdx end

	local pos = att.Pos
	-- v_weapon.elite_left 被缩放到 0.1；若引擎将附件偏移同步缩至 <3 单位，沿同方向还原至原枪口长度
	if isLeft then
		local bone = vm:LookupBone("v_weapon.elite_left")
		local m = bone and vm:GetBoneMatrix(bone)
		if m then
			local bpos = m:GetTranslation()
			local delta = pos - bpos
			local len = delta:Length()
			if len > 0.01 and len < 3 then
				pos = bpos + delta * (ELITE_LEFT_MUZZLE_LEN / len)
			end
		end
	end

	return pos, att.Ang, attIdx
end

function SWEP:GetTracerOrigin()
	local owner = self:GetOwner()
	if IsValid(owner) then
		local vm = owner:GetViewModel()
		if vm and vm:IsValid() then
			local pos = GetEliteMuzzlePos(self, vm)
			if pos then
				return pos
			end
		end
	end
end

function SWEP:GetFirstPersonTracerOrigin()
	if not CLIENT then return nil end

	local owner = self:GetOwner()
	if not IsValid(owner) then return nil end
	local vm = owner:GetViewModel()
	if not IsValid(vm) then return nil end

	local pos, ang, attIdx = GetEliteMuzzlePos(self, vm)
	if not isvector(pos) then
		return BaseClass.GetFirstPersonTracerOrigin(self)
	end

	if ZSFormatViewModelAttachment then
		pos = ZSFormatViewModelAttachment(pos, true)
	end

	return pos, ang, "vm:attachment:" .. attIdx
end

local colStack = Color(140, 50, 220, 180)
function SWEP:Draw3DHUD(vm, pos, ang)
	BaseClass.Draw3DHUD(self, vm, pos, ang)

	local wid, hei = 180, 200
	local x, y = wid * -0.6, hei * -0.5

	cam.Start3D2D(pos, ang, self.HUD3DScale)
		local owner = self:GetOwner()
		local ownerstatus = IsValid(owner) and owner:GetStatus("reaper")
		if ownerstatus then
			local stacks = ownerstatus:GetDTInt(1)
			for i = 1, stacks do
				local barWidth = 32
				local barHeight = 32
				local barX = x + wid / 2 - ((stacks / 2) * barWidth) + (i - 1) * barWidth
				local barY = y + hei * 0.1
				colStack.a = 150 + i * 30
				draw.RoundedBox(64, barX, barY, barWidth, barHeight, colStack)
			end
		end
	cam.End3D2D()
end
