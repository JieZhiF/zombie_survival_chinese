AddCSLuaFile()

if CLIENT then
	SWEP.PrintName = ""..translate.Get("weapon_zs_grenadelocknload")
	SWEP.Description = ""..translate.Get("weapon_zs_grenadelocknload_description")

	SWEP.Slot = 3
	SWEP.SlotPos = 0

	SWEP.ViewModelFOV = 90
	SWEP.ViewModelFlip = false

	SWEP.HUD3DBone = "v_weapon.xm1014_Bolt"
	SWEP.HUD3DPos = Vector(-2, -2, 0)
	SWEP.HUD3DAng = Angle(0, 0, 0)
	SWEP.HUD3DScale = 0.02

	SWEP.VMPos = Vector(2, -6, -5.0)
	SWEP.VMAng = Angle(0, 0, 0)

	SWEP.ShowViewModel = false
	SWEP.ShowWorldModel = false

	SWEP.BaseBoneMods = {
		["ValveBiped.Bip01_L_Finger1"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 39.17, 0) },
		["ValveBiped.Bip01_L_Finger2"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 32.887, 0) },
		["ValveBiped.Bip01_L_Finger3"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 30.766, 0) },
		["ValveBiped.Bip01_L_Finger4"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(8.839, 41.069, 0) },
		["ValveBiped.Bip01_L_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(3.452, -0.932, -0.315), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_L_Forearm"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_R_Hand"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(-14.628, 0, 0) },
		["ValveBiped.Bip01_R_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(1.639, 3.38, 0.445), angle = Angle(0, 0, 0) }
	}

	SWEP.ViewModelBoneMods = {
		["ValveBiped.Bip01_L_Finger1"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 39.17, 0) },
		["ValveBiped.Bip01_L_Finger2"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 32.887, 0) },
		["ValveBiped.Bip01_L_Finger3"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 30.766, 0) },
		["ValveBiped.Bip01_L_Finger4"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(8.839, 41.069, 0) },
		["ValveBiped.Bip01_L_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(3.452, -0.932, -0.315), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_L_Forearm"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_R_Hand"] = { scale = Vector(1, 1, 1), pos = Vector(0, 0, 0), angle = Angle(-14.628, 0, 0) },
		["ValveBiped.Bip01_R_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(1.639, 3.38, 0.445), angle = Angle(0, 0, 0) }
	}

	SWEP.VElements = {
		["back_below"] = { type = "Model", model = "models/props_phx/construct/plastic/plastic_angle_180.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base_back_middle", pos = Vector(0, 1.434, -0.03), angle = Angle(0, 90, 0), size = Vector(0.044, 0.034, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["back_grip"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base_back_middle", pos = Vector(-0.231, -0.024, 4.656), angle = Angle(0, 0, 23.65), size = Vector(0.966, 0.532, 0.716), color = Color(125, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/fender_wood", skin = 0, bodygroup = {} },
		["back_grip+"] = { type = "Model", model = "models/XQM/CoasterTrack/slope_225_3.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "back_grip", pos = Vector(0.164, -1.282, -2.106), angle = Angle(95.728, 90, 0), size = Vector(0.006, 0.006, 0.006), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["back_grip_front_Filler"] = { type = "Model", model = "models/props_phx/wheels/magnetic_small_base.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base_back_middle", pos = Vector(0, -0.3, 0), angle = Angle(0, 0, 0), size = Vector(0.388, 0.85, 0.372), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2", skin = 0, bodygroup = {} },
		["back_top"] = { type = "Model", model = "models/props_phx/construct/plastic/plastic_angle_180.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "base_back_middle", pos = Vector(0, -1.442, -0.031), angle = Angle(0, -90, 0), size = Vector(0.044, 0.034, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["base_back_middle"] = { type = "Model", model = "models/hunter/plates/plate2x2.mdl", bone = "v_weapon.xm1014_Parent", rel = "", pos = Vector(0, -4.345, -2.557), angle = Angle(0, 0, 0), size = Vector(-0.034, 0.03, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_filler"] = { type = "Model", model = "models/hunter/blocks/cube075x2x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-3.293, -0.4, 1.612), angle = Angle(0, 90, 0), size = Vector(0.055, 0.055, 0.067), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_front_grip"] = { type = "Model", model = "models/Mechanics/robotics/a1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-11.621, -0.188, 1.6), angle = Angle(0, 0, 0), size = Vector(0.481, 0.17, 0.266), color = Color(212, 212, 212, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/wood_side", skin = 0, bodygroup = {} },
		["below_gunbarrel_bottom"] = { type = "Model", model = "models/hunter/tubes/tube4x4x6.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-8.35, -2.5, 1.6), angle = Angle(90, 0, 0), size = Vector(0.014, 0.014, 0.065), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_middle"] = { type = "Model", model = "models/hunter/plates/plate1x5.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-8.337, -3.9, 1.6), angle = Angle(0, 90, 0), size = Vector(0.005, 0.078, 0.04), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_top"] = { type = "Model", model = "models/hunter/tubes/tube4x4x6.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-8.4, -5.21, 1.6), angle = Angle(90, 0, 0), size = Vector(0.014, 0.014, 0.065), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_top+"] = { type = "Model", model = "models/hunter/blocks/cube1x7x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(0, -1.5, -0.05), angle = Angle(0, 90, 90), size = Vector(0.01, 0.056, 0.095), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top++"] = { type = "Model", model = "models/hunter/blocks/cube1x7x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(-0.001, -1.82, -7.513), angle = Angle(0, 90, 90), size = Vector(0.009, 0.011, 0.092), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights"] = { type = "Model", model = "models/Mechanics/roboticslarge/h1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-13.93, -7.3, 1.216), angle = Angle(0, 90, 90), size = Vector(0.016, 0.016, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights+"] = { type = "Model", model = "models/Mechanics/roboticslarge/h1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-13.93, -7.3, 1.976), angle = Angle(0, 90, -90), size = Vector(0.016, 0.016, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union"] = { type = "Model", model = "models/Mechanics/robotics/a1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-13.93, -7.886, 1.581), angle = Angle(90, 90, 0), size = Vector(0.068, 0.016, 0.016), color = Color(123, 123, 123, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+"] = { type = "Model", model = "models/hunter/blocks/cube025x05x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-13.825, -8.179, 1.592), angle = Angle(0, 10, 90), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-13.89, -8.56, 2.054), angle = Angle(0, 10, 90), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, -0.3, -0.56), angle = Angle(0, 0, 90), size = Vector(0.025, 0.049, 0.008), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union++++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, 1.09, -0.558), angle = Angle(0, 0, 90), size = Vector(0.025, 0.049, 0.008), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+++++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, 0.006, -3.3), angle = Angle(0, 0, 0), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, 7.361), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail+"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, 3.629), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail++"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, -0.15), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail+++"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, -3.903), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "v_weapon.xm1014_Parent", rel = "base_back_middle", pos = Vector(1.567, 3.141, -0.918), angle = Angle(90, 0, 0), size = Vector(0.036, 0.036, 0.067), color = Color(136, 136, 136, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base_filler_left"] = { type = "Model", model = "models/Mechanics/gears2/bevel_48t1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(0, 0, 0), angle = Angle(0, 0, 0), size = Vector(0.017, 0.017, 0.017), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base_filler_right"] = { type = "Model", model = "models/Mechanics/gears2/bevel_48t1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(0, 0, 3.195), angle = Angle(0, 0, 0), size = Vector(0.017, 0.017, 0.017), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_connector"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "v_weapon.xm1014_Parent", rel = "below_tilting_base", pos = Vector(0.86, 0.62, 3.075), angle = Angle(0, 0, 180), size = Vector(0.076, 0.076, 0.078), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_connector+"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "v_weapon.xm1014_Parent", rel = "below_tilting_base", pos = Vector(0.86, 0.62, 0.134), angle = Angle(0, 0, 180), size = Vector(0.076, 0.076, 0.078), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_top_base+"] = { type = "Model", model = "models/hunter/plates/plate1x4.mdl", bone = "v_weapon.xm1014_Parent", rel = "below_tilting_base", pos = Vector(-2.5, -1.1, 1.585), angle = Angle(90, 90, 0), size = Vector(0.068, 0.036, 0.067), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["grenade_bottom"] = { type = "Model", model = "models/items/flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-1.279, -2.528, 1.576), angle = Angle(0, -53, 0), size = Vector(0.75, 0.75, 0.75), color = Color(50, 255, 50, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["grenade_top"] = { type = "Model", model = "models/items/flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-1.352, -5.25, 1.576), angle = Angle(0, -53, 0), size = Vector(0.75, 0.75, 0.75), color = Color(50, 255, 50, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["gunbarrel_back_left"] = { type = "Model", model = "models/hunter/plates/plate2x3.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-0.85, -2.78, -0.038), angle = Angle(180, 0, 0), size = Vector(0.037, 0.023, 0.037), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_left+"] = { type = "Model", model = "models/hunter/tubes/tube2x2x1d.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "gunbarrel_back_left", pos = Vector(0, -1.604, -1.6), angle = Angle(-90, 180, 0), size = Vector(0.035, 0.05, 0.074), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_right"] = { type = "Model", model = "models/hunter/plates/plate2x3.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "below_tilting_base", pos = Vector(-0.849, -2.78, 3.153), angle = Angle(0, 0, 0), size = Vector(0.037, 0.023, 0.037), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_right+"] = { type = "Model", model = "models/hunter/tubes/tube2x2x1d.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "gunbarrel_back_right", pos = Vector(0, -1.604, -1.6), angle = Angle(-90, 180, 0), size = Vector(0.035, 0.05, 0.074), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["trigger_holder"] = { type = "Model", model = "models/hunter/tubes/tube4x4x2b.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "back_grip", pos = Vector(0.3, 1.256, -0.539), angle = Angle(-38.8, 90, 90), size = Vector(0.013, 0.013, 0.005), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["trigger_holder+"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "back_grip", pos = Vector(0.3, 1.521, -1.499), angle = Angle(-151.698, 90, 90), size = Vector(0.07, 0.046, 0.07), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} }
	}

	SWEP.WElements = {
		["back_below"] = { type = "Model", model = "models/props_phx/construct/plastic/plastic_angle_180.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base_back_middle", pos = Vector(0, 1.434, -0.03), angle = Angle(0, 90, 0), size = Vector(0.044, 0.034, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["back_grip"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base_back_middle", pos = Vector(-0.231, -0.024, 4.656), angle = Angle(0, 0, 23.65), size = Vector(0.966, 0.532, 0.716), color = Color(125, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/fender_wood", skin = 0, bodygroup = {} },
		["back_grip+"] = { type = "Model", model = "models/XQM/CoasterTrack/slope_225_3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "back_grip", pos = Vector(0.164, -1.282, -2.106), angle = Angle(95.728, 90, 0), size = Vector(0.006, 0.006, 0.006), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["back_grip_front_Filler"] = { type = "Model", model = "models/props_phx/wheels/magnetic_small_base.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base_back_middle", pos = Vector(0, -0.3, 0), angle = Angle(0, 0, 0), size = Vector(0.388, 0.85, 0.372), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2", skin = 0, bodygroup = {} },
		["back_top"] = { type = "Model", model = "models/props_phx/construct/plastic/plastic_angle_180.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base_back_middle", pos = Vector(0, -1.442, -0.031), angle = Angle(0, -90, 0), size = Vector(0.044, 0.034, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["base_back_middle"] = { type = "Model", model = "models/hunter/plates/plate2x2.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(6.58, 1.46, -1.732), angle = Angle(0, 90, -81.509), size = Vector(-0.034, 0.03, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_filler"] = { type = "Model", model = "models/hunter/blocks/cube075x2x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-3.293, -0.4, 1.612), angle = Angle(0, 90, 0), size = Vector(0.055, 0.055, 0.067), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_front_grip"] = { type = "Model", model = "models/Mechanics/robotics/a1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-11.621, -0.188, 1.6), angle = Angle(0, 0, 0), size = Vector(0.481, 0.17, 0.266), color = Color(212, 212, 212, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/wood_side", skin = 0, bodygroup = {} },
		["below_gunbarrel_bottom"] = { type = "Model", model = "models/hunter/tubes/tube4x4x6.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-8.35, -2.5, 1.6), angle = Angle(90, 0, 0), size = Vector(0.014, 0.014, 0.065), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_middle"] = { type = "Model", model = "models/hunter/plates/plate1x5.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-8.337, -3.9, 1.6), angle = Angle(0, 90, 0), size = Vector(0.005, 0.078, 0.04), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_top"] = { type = "Model", model = "models/hunter/tubes/tube4x4x6.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-8.4, -5.3, 1.6), angle = Angle(90, 0, 0), size = Vector(0.014, 0.014, 0.065), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal6", skin = 0, bodygroup = {} },
		["below_gunbarrel_top+"] = { type = "Model", model = "models/hunter/blocks/cube1x7x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(0, -1.5, -0.05), angle = Angle(0, 90, 90), size = Vector(0.01, 0.056, 0.095), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top++"] = { type = "Model", model = "models/hunter/blocks/cube1x7x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(-0.001, -1.82, -7.513), angle = Angle(0, 90, 90), size = Vector(0.009, 0.011, 0.092), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights"] = { type = "Model", model = "models/Mechanics/roboticslarge/h1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-13.93, -7.3, 1.216), angle = Angle(0, 90, 90), size = Vector(0.016, 0.016, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights+"] = { type = "Model", model = "models/Mechanics/roboticslarge/h1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-13.93, -7.3, 1.976), angle = Angle(0, 90, -90), size = Vector(0.016, 0.016, 0.016), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union"] = { type = "Model", model = "models/Mechanics/robotics/a1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-13.93, -7.886, 1.581), angle = Angle(90, 90, 0), size = Vector(0.068, 0.016, 0.016), color = Color(123, 123, 123, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+"] = { type = "Model", model = "models/hunter/blocks/cube025x05x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-13.825, -8.179, 1.592), angle = Angle(0, 10, 90), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-13.89, -8.56, 2.054), angle = Angle(0, 10, 90), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, -0.3, -0.56), angle = Angle(0, 0, 90), size = Vector(0.025, 0.049, 0.008), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union++++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, 1.09, -0.558), angle = Angle(0, 0, 90), size = Vector(0.025, 0.049, 0.008), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_ironsights_union+++++"] = { type = "Model", model = "models/hunter/blocks/cube025x125x025.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top_ironsights_union++", pos = Vector(0, 0.006, -3.3), angle = Angle(0, 0, 0), size = Vector(0.025, 0.025, 0.035), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, 7.361), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail+"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, 3.629), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail++"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, -0.15), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_gunbarrel_top_rail+++"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_gunbarrel_top", pos = Vector(0, -1.89, -3.903), angle = Angle(0, 90, 0), size = Vector(0.025, 0.023, 0.315), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "base_back_middle", pos = Vector(1.567, 3.141, -0.918), angle = Angle(90, 0, 0), size = Vector(0.036, 0.036, 0.067), color = Color(136, 136, 136, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base_filler_left"] = { type = "Model", model = "models/Mechanics/gears2/bevel_48t1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(0, 0, 0), angle = Angle(0, 0, 0), size = Vector(0.017, 0.017, 0.017), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_base_filler_right"] = { type = "Model", model = "models/Mechanics/gears2/bevel_48t1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(0, 0, 3.195), angle = Angle(0, 0, 0), size = Vector(0.017, 0.017, 0.017), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_connector"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(0.86, 0.62, 3.075), angle = Angle(0, 0, 180), size = Vector(0.076, 0.076, 0.078), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_tilting_connector+"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(0.86, 0.62, 0.134), angle = Angle(0, 0, 180), size = Vector(0.076, 0.076, 0.078), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["below_top_base+"] = { type = "Model", model = "models/hunter/plates/plate1x4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-2.5, -1.1, 1.585), angle = Angle(90, 90, 0), size = Vector(0.068, 0.036, 0.067), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_left"] = { type = "Model", model = "models/hunter/plates/plate2x3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-0.85, -2.78, -0.038), angle = Angle(180, 0, 0), size = Vector(0.037, 0.023, 0.037), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_left+"] = { type = "Model", model = "models/hunter/tubes/tube2x2x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "gunbarrel_back_left", pos = Vector(0, -1.604, -1.6), angle = Angle(-90, 180, 0), size = Vector(0.035, 0.05, 0.074), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_right"] = { type = "Model", model = "models/hunter/plates/plate2x3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "below_tilting_base", pos = Vector(-0.849, -2.78, 3.153), angle = Angle(0, 0, 0), size = Vector(0.037, 0.023, 0.037), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["gunbarrel_back_right+"] = { type = "Model", model = "models/hunter/tubes/tube2x2x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "gunbarrel_back_right", pos = Vector(0, -1.604, -1.6), angle = Angle(-90, 180, 0), size = Vector(0.035, 0.05, 0.074), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["trigger_holder"] = { type = "Model", model = "models/hunter/tubes/tube4x4x2b.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "back_grip", pos = Vector(0.3, 1.256, -0.539), angle = Angle(-38.8, 90, 90), size = Vector(0.013, 0.013, 0.005), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} },
		["trigger_holder+"] = { type = "Model", model = "models/hunter/misc/platehole1x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "back_grip", pos = Vector(0.3, 1.521, -1.499), angle = Angle(-151.698, 90, 90), size = Vector(0.07, 0.046, 0.07), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "metal2a", skin = 0, bodygroup = {} }
	}

	local function AnimateBarrel(velem, reloadstart, reloadfinish, time)
		local barrelang = velem["below_tilting_base"].angle

		if time < reloadfinish then
			local lowertime = math.min(reloadfinish - time, time - reloadstart)
			local delta = math.Clamp(lowertime * 15 / (reloadfinish - reloadstart), 0, 1)

			barrelang.p = Lerp(delta, 90, 0)
			barrelang.y = Lerp(delta * 5, 0, 90)
			barrelang.r = Lerp(delta * 5, 0, -90)
		else
			barrelang.p = 90
			barrelang.y = 0
			barrelang.r = 0
		end
	end

	local function AnimateGrenade(velem, reloadstart, reloadfinish, time)
		local top = velem["grenade_top"]
		local bottom = velem["grenade_bottom"]

		local baseX_top = -1.352
		local baseX_bottom = -1.279
		local startOffset = 4.5

		local weapon = LocalPlayer():GetActiveWeapon()
		if not IsValid(weapon) then return end

		local maxClip = weapon.Primary.ClipSize or 2
		local currentClip = weapon:Clip1()
		local ammoNeeded = maxClip - currentClip

		if not reloadstart or not reloadfinish then return end
		local total = (time - reloadstart) / (reloadfinish - reloadstart)
		total = math.Clamp(total, 0, 1)

		local initialDelay = 0.3
		local animationDuration = 0.2

		local function ease(x)
			return math.sin(x * math.pi * 0.5)
		end

		local function animate_part(part, baseX)
			if not part or not part.pos then return end

			if total < initialDelay - 0.15 then
				part.color = part.color or Color(255, 255, 255, 0)
				part.color.a = 0
			else
				part.color = part.color or Color(255, 255, 255, 255)
				part.color.a = 255
			end

			local t = (total - initialDelay) / animationDuration
			t = math.Clamp(t, 0, 1)
			local d = ease(t)
			part.pos.x = Lerp(d, baseX + startOffset, baseX)
		end

		animate_part(top, baseX_top)
		if ammoNeeded >= 2 then
			animate_part(bottom, baseX_bottom)
		end

		if top and top.angle then
			top.angle.p = 0
			top.angle.y = -53
			top.angle.r = 0
		end
		if bottom and bottom.angle then
			bottom.angle.p = 0
			bottom.angle.y = -53
			bottom.angle.r = 0
		end
	end

	local function AnimateArmReload(self, time)
		local reloadstart = self:GetReloadStart()
		local reloadfinish = self:GetReloadFinish()
		if not reloadstart or not reloadfinish then return end

		local reloadDuration = reloadfinish - reloadstart
		local reloadDelta = math.Clamp((time - reloadstart) / reloadDuration, 0, 1)
		local lerpSpeed = FrameTime() * 20

		local holdStart = 0.15
		local insertStart = 0.25
		local insertEnd = 0.50
		local returnStart = 0.90

		local reloadOffsets = {
			["ValveBiped.Bip01_L_UpperArm"] = {
				pos = Vector(-9, -3, -3),
				ang = Angle(0, 0, 0)
			},
			["ValveBiped.Bip01_L_Forearm"] = {
				pos = Vector(0, -6, 4),
				ang = Angle(0, 0, 163.604)
			},
			["ValveBiped.Bip01_L_Hand"] = {
				pos = Vector(0, 0, 0),
				ang = Angle(70.703, -91.601, 31.475)
			}
		}

		for boneName, vmBone in pairs(self.ViewModelBoneMods) do
			local base = self.BaseBoneMods[boneName]
			local anim = reloadOffsets[boneName]
			if base then
				if anim then
					if reloadDelta < holdStart then
						local t = reloadDelta / holdStart
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, base.pos + anim.pos * t)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, base.angle + anim.ang * t)
					elseif reloadDelta >= holdStart and reloadDelta < insertStart then
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, base.pos + anim.pos)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, base.angle + anim.ang)
					elseif reloadDelta >= insertStart and reloadDelta < insertEnd then
						local t = (reloadDelta - insertStart) / (insertEnd - insertStart)
						local wave = math.sin(t * math.pi)
						local insertOffset = Vector(0, 0, -8 * wave)
						local insertAngle = Angle(0, 4 * wave, 0)
						vmBone.pos = LerpVector(lerpSpeed * 6, vmBone.pos, base.pos + anim.pos + insertOffset)
						vmBone.angle = LerpAngle(lerpSpeed * 6, vmBone.angle, base.angle + anim.ang + insertAngle)
					elseif reloadDelta >= insertEnd and reloadDelta < returnStart then
						local t = (reloadDelta - insertEnd) / (returnStart - insertEnd)
						local exitOffset = Vector(0, 0, 0)
						local exitAngle = Angle(-5, 90, 0)
						local targetPos = base.pos + anim.pos + exitOffset * t
						local targetAng = base.angle + anim.ang + exitAngle * t
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, targetPos)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, targetAng)
					elseif reloadDelta >= returnStart then
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, base.pos)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, base.angle)
					end
				else
					vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, base.pos)
					vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, base.angle)
				end
			end
		end
	end

	local function AnimateWeaponPosition(self, time)
		if not self.VMPos or not self.VMAng then return end

		local reloadstart = self:GetReloadStart()
		local reloadfinish = self:GetReloadFinish()
		if not reloadstart or not reloadfinish then return end

		self.VMPos = Vector(self.VMPos.x, self.VMPos.y, self.VMPos.z)
		self.VMAng = Angle(self.VMAng.p, self.VMAng.y, self.VMAng.r)

		if not self.BaseVMAng or not self.BaseVMPos then
			self.BaseVMAng = Angle(self.VMAng.p, self.VMAng.y, self.VMAng.r)
			self.BaseVMPos = Vector(self.VMPos.x, self.VMPos.y, self.VMPos.z)
		end

		local reloadDuration = reloadfinish - reloadstart
		local reloadDelta = math.Clamp((time - reloadstart) / reloadDuration, 0, 1)
		local lerpSpeed = FrameTime() * 8

		local holdStart = 0.15
		local insertEnd = 0.35
		local returnStart = 0.35

		local basePos = self.BaseVMPos
		local baseAng = self.BaseVMAng
		local upAng = Angle(10, 0, 0)

		if reloadDelta < holdStart then
			local t = reloadDelta / holdStart
			self.VMPos = LerpVector(lerpSpeed, self.VMPos, basePos)
			self.VMAng = LerpAngle(lerpSpeed, Angle(self.VMAng.p, self.VMAng.y, self.VMAng.r), baseAng + upAng * t)
		elseif reloadDelta >= holdStart and reloadDelta < insertEnd then
			self.VMPos = LerpVector(lerpSpeed, self.VMPos, basePos)
			self.VMAng = LerpAngle(lerpSpeed, Angle(self.VMAng.p, self.VMAng.y, self.VMAng.r), baseAng + upAng)
		elseif reloadDelta >= returnStart then
			self.VMPos = LerpVector(lerpSpeed * 1.5, self.VMPos, basePos)
			self.VMAng = LerpAngle(lerpSpeed * 1.5, Angle(self.VMAng.p, self.VMAng.y, self.VMAng.r), baseAng)
		end

		if reloadDelta >= 1 then
			self.BaseVMAng = nil
			self.BaseVMPos = nil
		end
	end

	function SWEP:PostDrawViewModel(vm, pl, wep)
		if self.HUD3DPos then
			local pos, ang = self:GetHUD3DPos(vm)
			if pos then
				self:Draw3DHUD(vm, pos, ang)
			end
		end

		local velem = self.VElements
		local time = CurTime()
		local reloadfinish = self:GetReloadFinish()
		local reloadstart = self:GetReloadStart()

		AnimateBarrel(velem, reloadstart, reloadfinish, time)
		AnimateGrenade(velem, reloadstart, reloadfinish, time)
		AnimateArmReload(self, time)
		AnimateWeaponPosition(self, time)
	end

	function SWEP:DoShakeAnim()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		local vm = owner:GetViewModel()
		if not IsValid(vm) then return end

		local upperArm = self.ViewModelBoneMods["ValveBiped.Bip01_R_UpperArm"]
		if upperArm then
			local lerpSpeed = 1
			local shakePos = Vector(0, -0.2, -0.2)
			local shakeAngle = Angle(0, 0, 0)
			local originalPos = Vector(0, 0, 0)
			local originalAngle = Angle(0, 0, 0)

			upperArm.pos = LerpVector(lerpSpeed, upperArm.pos, shakePos)
			upperArm.angle = LerpAngle(lerpSpeed, upperArm.angle, shakeAngle)

			timer.Simple(1.2, function()
				if not IsValid(vm) then return end
				upperArm.pos = originalPos
				upperArm.angle = originalAngle
			end)
		end

		local parentBone = self.ViewModelBoneMods["v_weapon.xm1014_Parent"]
		if parentBone then
			local lerpSpeed = 1
			local shakePos = Vector(0, -0.2, -0.2)
			local shakeAngle = Angle(0, 15, 0)
			local originalPos = Vector(0, 0, 0)
			local originalAngle = Angle(0, 0, 0)

			parentBone.pos = LerpVector(lerpSpeed, parentBone.pos, shakePos)
			parentBone.angle = LerpAngle(lerpSpeed, parentBone.angle, shakeAngle)

			timer.Simple(1.2, function()
				if not IsValid(vm) then return end
				parentBone.pos = originalPos
				parentBone.angle = originalAngle
			end)
		end
	end
end

SWEP.Base = "weapon_zs_baseproj"
SWEP.HoldType = "crossbow"
SWEP.IronSightsHoldType = "crossbow"
SWEP.WeaponType = "explosive"
SWEP.Category = "ZS Guns unofficial"

SWEP.ViewModel = "models/weapons/cstrike/c_shot_xm1014.mdl"
SWEP.WorldModel = "models/weapons/w_pistol.mdl"
SWEP.UseHands = true

SWEP.CSMuzzleFlashes = false

SWEP.ReloadDelay = 1

SWEP.Primary.ClipSize = 2
SWEP.Primary.DefaultClip = 6
SWEP.Primary.Damage = 160
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 0.65
SWEP.Primary.Ammo = "impactmine"
SWEP.Primary.Automatic = false
SWEP.Recoil = 4
SWEP.RequiredClip = 1
SWEP.DamageType = DMG_BLAST

SWEP.IronSightsPos = Vector(-4.68, 0, 1.8)
SWEP.IronSightsAng = Vector(-0.65, -0.2, 0)
SWEP.VisualRecoil = true

SWEP.ConeMax = 0
SWEP.ConeMin = 0
SWEP.CooldownExtraSize = 2

SWEP.WalkSpeed = 200
SWEP.Tier = 3

SWEP.Secondary.ClipSize = -0
SWEP.Secondary.DefaultClip = -0
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

SWEP.reloadtimer = 0
SWEP.nextreloadfinish = 0

SWEP.FireAnimSpeed = 1
SWEP.ReloadSpeed = 1.0
SWEP.ReloadTime = 2.5

SWEP.Spawnable = true

SWEP.DrawCrosshair = true
SWEP.DrawAmmo = true

SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false

SWEP.Primary.Projectile = "projectile_grenadelauncher"
SWEP.Primary.ProjVelocity = 1513

function SWEP:EmitFireSound()
	self:EmitSound("weapons/grenade_launcher1.wav", 100, 180, 0.75, CHAN_WEAPON + 2)
	self:EmitSound("weapons/crossbow/fire1.wav", 100, 180, 0.9, CHAN_WEAPON + 25)
	self:EmitSound("weapons/weapon_zs_lochnload/loch_n_load_shoot.wav", 100, 100, 0.9, CHAN_WEAPON + 30)
end

function SWEP:EmitReloadFinishSound()
	if IsFirstTimePredicted() then
		self:EmitSound("weapons/galil/galil_boltpull.wav", 70, 130, CHAN_WEAPON + 2)
		self:EmitSound(")weapons/zs_sawnoff/barreldown.ogg", 75, math.random(110, 130), 1, CHAN_WEAPON + 25)
	end
end

function SWEP:EmitReloadSound()
	if IsFirstTimePredicted() then
		self:EmitSound("weapons/g3sg1/g3sg1_clipout.wav", 70, 110, 0.9, CHAN_AUTO)
	end
end

function SWEP:FinishReload()
	self:SendWeaponAnim(ACT_VM_IDLE)
	self:SetNextReload(0)
	self:SetReloadStart(0)
	self:SetReloadFinish(0)
	self:EmitReloadFinishSound()

	local owner = self:GetOwner()
	if not owner:IsValid() then return end

	local max1, max2 = self:GetPrimaryClipSize(), self:GetMaxClip2()
	if max1 > 0 then
		local ammotype, spare, current = self:GetPrimaryAmmoType(), owner:GetAmmoCount(self:GetPrimaryAmmoType()), self:Clip1()
		local needed = math.min(spare, max1 - current)
		self:SetClip1(current + needed)
		if SERVER then owner:RemoveAmmo(needed, ammotype) end
	end
	if max2 > 0 then
		local ammotype, spare, current = self:GetSecondaryAmmoType(), owner:GetAmmoCount(self:GetSecondaryAmmoType()), self:Clip2()
		local needed = math.min(spare, max2 - current)
		self:SetClip2(current + needed)
		if SERVER then owner:RemoveAmmo(needed, ammotype) end
	end

	if CLIENT then
		self:DoShakeAnim()
	end
end

function SWEP:Reload()
	local owner = self:GetOwner()
	if owner:IsHolding() then return end
	if self:GetIronsights() then
		self:SetIronsights(false)
	end

	if self:CanReload() then
		local curtime = CurTime()
		local ammoInClip = self:Clip1()
		local grenadesToLoad = self:GetMaxClip1() - ammoInClip

		local reloadTime = self.ReloadTime / self.ReloadSpeed
		if grenadesToLoad == 1 then
			reloadTime = reloadTime * 0.5
		end

		self:SetReloadStart(curtime)
		self:SetReloadFinish(curtime + reloadTime)

		local insertTime = 0.55 * reloadTime
		timer.Simple(insertTime, function()
			if not IsValid(self) then return end
			if IsFirstTimePredicted() then
				self:EmitSound("weapons/shotgun/shotgun_reload1.wav", 70, 110, 0.9, CHAN_AUTO + 22)
				self:EmitSound("weapons/g3sg1/g3sg1_clipin.wav", 70, 110, 0.9, CHAN_AUTO)
			end
		end)

		self:EmitReloadSound()
		owner:DoReloadEvent()
	end
end

function SWEP:Think()
	local owner = self:GetOwner()
	if IsValid(owner) and self:GetIronsights() and not owner:KeyDown(IN_ATTACK2) then
		self:SetIronsights(false)
	end

	if self:GetReloadFinish() > 0 then
		if CurTime() >= self:GetReloadFinish() then
			self:FinishReload()
		end
	elseif self.IdleAnimation and self.IdleAnimation <= CurTime() then
		self.IdleAnimation = nil
		self:SendWeaponAnim(self.IdleActivity)
	end

	if self.RecoilFrac and self.RecoilFrac > 0 then
		self.RecoilFrac = math.Approach(self.RecoilFrac, 0, FrameTime() * 5)
	end
end

if CLIENT then return end

function SWEP:ShootBullets(damage, numshots, cone)
	local owner = self:GetOwner()
	self:SendWeaponAnimation()
	owner:DoAttackEvent()

	if self.Recoil > 0 then
		local r = math.Rand(0.8, 1)
		owner:ViewPunch(Angle(r * -self.Recoil, 0, (1 - r) * (math.random(2) == 1 and -1 or 1) * self.Recoil))
	end

	local ssfw, ssup
	if self.SameSpread then
		ssfw, ssup = math.Rand(0, 360), math.Rand(-cone, cone)
	end

	for i = 0, numshots - 1 do
		local ent = ents.Create(self.Primary.Projectile)
		if ent:IsValid() then
			ent:SetPos(owner:GetShootPos())
			ent:SetAngles(owner:EyeAngles())
			ent:SetOwner(owner)
			ent.ProjDamage = self.Primary.Damage * (owner.ProjectileDamageMul or 1)
			ent.ProjSource = self
			ent.ProjDamageType = self.DamageType
			ent.ShotMarker = i
			ent.Team = owner:Team()

			self:EntModify(ent)
			ent:Spawn()

			local phys = ent:GetPhysicsObject()
			if phys:IsValid() then
				phys:Wake()

				local angle = owner:GetAimVector():Angle()
				angle:RotateAroundAxis(angle:Forward(), ssfw or math.Rand(0, 360))
				angle:RotateAroundAxis(angle:Up(), ssup or math.Rand(-cone, cone))

				ent.PreVel = angle:Forward() * self.Primary.ProjVelocity * (owner.ProjectileSpeedMul or 1)
				phys:SetVelocityInstantaneous(ent.PreVel)

				self:PhysModify(phys)
			end
		end
	end
end
