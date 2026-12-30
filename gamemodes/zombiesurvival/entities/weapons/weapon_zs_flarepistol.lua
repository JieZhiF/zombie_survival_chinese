AddCSLuaFile()

if CLIENT then
	SWEP.PrintName = ""..translate.Get("weapon_zs_flarepistol")
	SWEP.Description = ""..translate.Get("weapon_zs_flarepistol_description")

	SWEP.Slot = 1
	SWEP.SlotPos = 0

	SWEP.ViewModelFOV = 90
	SWEP.ViewModelFlip = false

	SWEP.HUD3DBone = "ValveBiped.square"
	SWEP.HUD3DPos = Vector(2.245, -0.700, -0.430)
	SWEP.HUD3DAng = Angle(180, 0, 0)
	SWEP.HUD3DScale = 0.015

	SWEP.VMPos = Vector(1, -13, -2)
	SWEP.VMAng = Angle(5, 0, 0)

	SWEP.ShowViewModel = false
	SWEP.ShowWorldModel = false

	SWEP.ViewModelBoneMods = {
		["ValveBiped.Bip01_L_Forearm"] = { scale = Vector(1.000, 1.000, 1.000), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_L_Hand"] = { scale = Vector(1.000, 1.000, 1.000), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_L_UpperArm"] = { scale = Vector(1.000, 1.000, 1.000), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
		["ValveBiped.Bip01_R_UpperArm"] = { scale = Vector(1.000, 1.000, 1.000), pos = Vector(0, 0, 0), angle = Angle(0, 0, 0) },
	}

	SWEP.VElements = {
		["Back_tap"] = { type = "Model", model = "models/props_phx/construct/metal_dome360.mdl", bone = "ValveBiped.square", rel = "", pos = Vector(0, 0.54, 0.091), angle = Angle(180, 0, 0), size = Vector(0.03, 0.03, 0.03), color = Color(255, 91, 91, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Back_tap+"] = { type = "Model", model = "models/props_phx/construct/metal_angle180.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(-0.35, 0, 0.05), angle = Angle(-90, 0, 0), size = Vector(0.03, 0.03, 0.2), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Back_tap++"] = { type = "Model", model = "models/props_phx/construct/metal_angle180.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(0, -0.493, 0.077), angle = Angle(-90, 90, 180), size = Vector(0.03, 0.03, 0.2), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Barrel"] = { type = "Model", model = "models/hunter/tubes/tube1x1x2.mdl", bone = "ValveBiped.square", rel = "", pos = Vector(0, 0.5, 0.083), angle = Angle(0, 0, 0), size = Vector(0.06, 0.06, 0.1), color = Color(255, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_above_cosmetic"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Barrel", pos = Vector(0, -1.62, 3.375), angle = Angle(0, 0, 90), size = Vector(0.06, 0.06, 0.062), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_above_cosmetic_string"] = { type = "Model", model = "models/XQM/CoasterTrack/slope_225_4.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "barrel_above_cosmetic", pos = Vector(-0.061, 1.848, -0.036), angle = Angle(-175.06799, -91.739, -3.136), size = Vector(0.004, 0.006, 0.02), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_below_cosmetic"] = { type = "Model", model = "models/props_wasteland/panel_leverhandle001a.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Barrel", pos = Vector(0, 0.716, 3.134), angle = Angle(0, -90, 0), size = Vector(0.404, 0.404, 0.597), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["barrel_front"] = { type = "Model", model = "models/hunter/tubes/tube4x4x1to2x2.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Barrel", pos = Vector(0, 0, 9.1), angle = Angle(180, 0, 0), size = Vector(0.02, 0.02, 0.017), color = Color(255, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["grip"] = { type = "Model", model = "models/props_phx/wheels/trucktire.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(-0.056, 0.482, 0.565), angle = Angle(0, 0, 34.234), size = Vector(0.034, 0.035, 0.165), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["ammo"] = { type = "Model", model = "models/XQM/Rails/gumball_1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Barrel", pos = Vector(0, 0, -1.8), angle = Angle(0, 0, 0), size = Vector(0.078, 0.078, 0.078), color = Color(255, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["grip+"] = { type = "Model", model = "models/props_phx/wheels/magnetic_small_base.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(-0.078, 1.526, 2.423), angle = Angle(15.293, 0.452, 73.664), size = Vector(0.21, 0.261, 0.841), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["hammer"] = { type = "Model", model = "models/props_wasteland/prison_throwswitchlever001.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap+", pos = Vector(-1.5, -0.506, 0.404), angle = Angle(0, 47.547, -90), size = Vector(0.163, 0.163, 0.112), color = Color(255, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["trigger"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1c.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(0.094, 1.626, 0.104), angle = Angle(-90, 0, 180), size = Vector(0.035, 0.035, 0.005), color = Color(255, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["trigger_guard"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1b.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_tap", pos = Vector(0.23, 1.954, 0.369), angle = Angle(90, 0, 0), size = Vector(0.035, 0.035, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} }
	}

	SWEP.WElements = {
		["Back_tap"] = { type = "Model", model = "models/props_phx/construct/metal_dome360.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(5.121, 1.41, -2.972), angle = Angle(0, 90, -90), size = Vector(0.03, 0.03, 0.03), color = Color(255, 91, 91, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Back_tap+"] = { type = "Model", model = "models/props_phx/construct/metal_angle180.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(-0.35, 0, 0.05), angle = Angle(-90, 0, 0), size = Vector(0.03, 0.03, 0.2), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Back_tap++"] = { type = "Model", model = "models/props_phx/construct/metal_angle180.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(0, -0.493, 0.077), angle = Angle(-90, 90, 180), size = Vector(0.03, 0.03, 0.2), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["Barrel"] = { type = "Model", model = "models/hunter/tubes/tube1x1x2.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(5.13, 1.404, -2.977), angle = Angle(0, -90, -90), size = Vector(0.06, 0.06, 0.1), color = Color(255, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_above_cosmetic"] = { type = "Model", model = "models/mechanics/solid_steel/box_beam_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Barrel", pos = Vector(0, -1.62, 3.375), angle = Angle(0, 0, 90), size = Vector(0.06, 0.06, 0.062), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_above_cosmetic_string"] = { type = "Model", model = "models/XQM/CoasterTrack/slope_225_4.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "barrel_above_cosmetic", pos = Vector(-0.061, 1.848, -0.036), angle = Angle(-175.06799, -91.739, -3.136), size = Vector(0.004, 0.006, 0.02), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["barrel_below_cosmetic"] = { type = "Model", model = "models/props_wasteland/panel_leverhandle001a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Barrel", pos = Vector(0, 0.716, 3.134), angle = Angle(0, -90, 0), size = Vector(0.404, 0.404, 0.597), color = Color(0, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
		["barrel_front"] = { type = "Model", model = "models/hunter/tubes/tube4x4x1to2x2.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Barrel", pos = Vector(0, 0, 9.1), angle = Angle(180, 0, 0), size = Vector(0.02, 0.02, 0.017), color = Color(255, 125, 125, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["grip"] = { type = "Model", model = "models/props_phx/wheels/trucktire.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(-0.056, 0.482, 0.565), angle = Angle(0, 0, 34.234), size = Vector(0.034, 0.035, 0.165), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["grip+"] = { type = "Model", model = "models/props_phx/wheels/magnetic_small_base.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(-0.078, 1.526, 2.423), angle = Angle(15.293, 0.452, 73.664), size = Vector(0.21, 0.261, 0.841), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["hammer"] = { type = "Model", model = "models/props_wasteland/prison_throwswitchlever001.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap+", pos = Vector(-1.5, -0.506, 0.404), angle = Angle(0, 47.547, -90), size = Vector(0.163, 0.163, 0.112), color = Color(255, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["trigger"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1c.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(0.094, 1.626, 0.104), angle = Angle(-90, 0, 180), size = Vector(0.035, 0.035, 0.005), color = Color(255, 0, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
		["trigger_guard"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1b.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_tap", pos = Vector(0.23, 1.954, 0.369), angle = Angle(90, 0, 0), size = Vector(0.035, 0.035, 0.015), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} }
	}

	local function AnimateBarrel(velem, reloadstart, reloadfinish, time)
		local barrel = velem["Barrel"]
		if not barrel then return end
		local barrelpos = barrel.pos
		local barrelang = barrel.angle

		if time < reloadfinish and reloadfinish > reloadstart then
			local lowertime = math.min(reloadfinish - time, time - reloadstart)
			local delta = math.Clamp(lowertime * 20 / (reloadfinish - reloadstart), 0, 1)

			barrelpos.y = Lerp(delta, barrelpos.y or 0, 1.763)
			barrelpos.z = Lerp(delta, barrelpos.z or 0, 1.485)
			barrelang.r = Lerp(delta, barrelang.r or 0, 90)
		else
			barrelpos.y = 0.5
			barrelpos.z = 0
			barrelang.r = 0
		end
	end

	local function AnimateGrenade(velem, reloadstart, reloadfinish, time)
		local ammo = velem["ammo"]
		if not ammo then return end
		local grenadepos = ammo.pos
		local grenadeang = ammo.angle

		if time < reloadfinish and reloadfinish > reloadstart then
			local reloadDelta = (time - reloadstart) / (reloadfinish - reloadstart)
			local startExpel = 0.6
			local endExpel = 0.8
			if reloadDelta >= startExpel and reloadDelta <= endExpel then
				local expelDelta = (reloadDelta - startExpel) / (endExpel - startExpel)
				grenadepos.z = Lerp(expelDelta, -1.8, 0)
			end
			grenadeang.p = 90
			grenadeang.y = 0
			grenadeang.r = 0
		else
			grenadepos.z = 4.018
			grenadeang.p = 90
			grenadeang.y = 0
			grenadeang.r = 0
		end
	end

	local function AnimateWeaponPosition(self, time)
		local vmpos = self.VMPos
		local vmang = self.VMAng
		local ft = FrameTime()

		if self:GetReloadFinish() > time + 2 then
			vmang.p = Lerp(4 * ft, vmang.p, 6.700)
			vmang.y = Lerp(2 * ft, vmang.y, 15.262)
			vmang.r = Lerp(2 * ft, vmang.r, -19.855)

			vmpos.x = Lerp(4 * ft, vmpos.x, 0)
			vmpos.y = Lerp(4 * ft, vmpos.y, -7.880)
			vmpos.z = Lerp(4 * ft, vmpos.z, -3.601)
		elseif self:GetReloadFinish() > time + 0.4 then
			vmang.p = Lerp(4 * ft, vmang.p, -15)
			vmang.y = Lerp(2 * ft, vmang.y, 0)
			vmpos.z = Lerp(4 * ft, vmpos.z, 2)
		else
			vmang.p = Lerp(6 * ft, vmang.p, 0)
			vmang.y = Lerp(6 * ft, vmang.y, 0)
			vmang.r = Lerp(6 * ft, vmang.r, 0)

			vmpos.x = Lerp(6 * ft, vmpos.x, 1)
			vmpos.y = Lerp(6 * ft, vmpos.y, -13)
			vmpos.z = Lerp(6 * ft, vmpos.z, -2)
		end
	end

	local VEC_ZERO = Vector(0, 0, 0)
	local ANG_ZERO = Angle(0, 0, 0)
	local ARM_RELOAD_POS_START = Vector(-2.765, 0.9, 13.7)
	local ARM_RELOAD_POS_END = Vector(-2.765, -2, 13.7)
	local ARM_RELOAD_ANG = Angle(-16.177, -95.677, 45.511)
	local ARM_SHAKE_ANG = Angle(-3, -1, -3)

	local function AnimateArmReload(self, time)
		if not self.ViewModelBoneMods then return end
		local reloadstart = self:GetReloadStart()
		local reloadfinish = self:GetReloadFinish()
		if not reloadstart or not reloadfinish or reloadfinish <= reloadstart then return end

		local reloadDuration = reloadfinish - reloadstart
		local reloadDelta = math.Clamp((time - reloadstart) / reloadDuration, 0, 1)

		local startTime = 0.40
		local endTime = 0.80
		local shakeStart = endTime
		local shakeEnd = endTime + 0.10
		local lerpSpeed = math.Clamp(FrameTime() * 5, 0, 1)
		local lerpFast = math.Clamp(lerpSpeed * 2, 0, 1)

		for boneName, vmBone in pairs(self.ViewModelBoneMods) do
			if istable(vmBone) then
				if not isvector(vmBone.pos) then vmBone.pos = Vector(0, 0, 0) end
				if not isangle(vmBone.angle) then vmBone.angle = Angle(0, 0, 0) end

				if reloadDelta >= startTime and reloadDelta <= endTime then
					if boneName == "ValveBiped.Bip01_L_UpperArm" then
						local t = math.ease.InOutCubic(math.Clamp((reloadDelta - startTime) / (endTime - startTime), 0, 1))
						vmBone.pos = LerpVector(lerpFast, vmBone.pos, Vector(-2.765, Lerp(t, ARM_RELOAD_POS_START.y, ARM_RELOAD_POS_END.y), 13.7))
						vmBone.angle = LerpAngle(lerpFast, vmBone.angle, ARM_RELOAD_ANG)
					else
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, VEC_ZERO)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, ANG_ZERO)
					end
				elseif reloadDelta > shakeStart and reloadDelta <= shakeEnd then
					local shakeDelta = (reloadDelta - shakeStart) / (shakeEnd - shakeStart)
					local shakeAmount = 5
					if boneName == "ValveBiped.Bip01_L_UpperArm" then
						vmBone.pos = LerpVector(lerpFast, vmBone.pos, Vector(shakeAmount * shakeDelta, 0, 3))
						vmBone.angle = LerpAngle(lerpFast, vmBone.angle, ARM_SHAKE_ANG)
					else
						vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, VEC_ZERO)
						vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, ANG_ZERO)
					end
				else
					vmBone.pos = LerpVector(lerpSpeed, vmBone.pos, VEC_ZERO)
					vmBone.angle = LerpAngle(lerpSpeed, vmBone.angle, ANG_ZERO)
				end
			end
		end
	end

	function SWEP:PostDrawViewModel(vm, pl, wep)
		if self.HUD3DPos and GAMEMODE:ShouldDraw3DWeaponHUD() then
			local pos, ang = self:GetHUD3DPos(vm)
			if pos then
				self:Draw3DHUD(vm, pos, ang)
			end
		end

		local velem = self.VElements
		if not velem then return end
		local time = CurTime()
		local reloadfinish = self:GetReloadFinish()
		local reloadstart = self:GetReloadStart()

		AnimateBarrel(velem, reloadstart, reloadfinish, time)
		AnimateWeaponPosition(self, time)
		AnimateArmReload(self, time)
		AnimateGrenade(velem, reloadstart, reloadfinish, time)
	end

	function SWEP:DoShakeAnim()
		local owner = self:GetOwner()
		if not IsValid(owner) then return end

		local vm = owner:GetViewModel()
		if not IsValid(vm) then return end

		local upperArm = self.ViewModelBoneMods and self.ViewModelBoneMods["ValveBiped.Bip01_R_UpperArm"]
		if istable(upperArm) then
			if not isvector(upperArm.pos) then upperArm.pos = Vector(0, 0, 0) end
			if not isangle(upperArm.angle) then upperArm.angle = Angle(0, 0, 0) end
			local shakePos = Vector(0, -0.2, -0.2)
			local shakeAngle = Angle(0, 0, 0)

			upperArm.pos = LerpVector(1, upperArm.pos, shakePos)
			upperArm.angle = LerpAngle(1, upperArm.angle, shakeAngle)

			timer.Simple(1.2, function()
				if not IsValid(vm) then return end
				upperArm.pos = Vector(0, 0, 0)
				upperArm.angle = Angle(0, 0, 0)
			end)
		end
	end
end

SWEP.Base = "weapon_zs_baseproj"
SWEP.HoldType = "pistol"
SWEP.IronSightsHoldType = "revolver"
SWEP.WeaponType = "explosive"
SWEP.Category = "ZS Guns unofficial"

SWEP.ViewModel = "models/weapons/c_pistol.mdl"
SWEP.WorldModel = "models/weapons/w_pistol.mdl"
SWEP.UseHands = true

SWEP.CSMuzzleFlashes = false

SWEP.ReloadDelay = 1

SWEP.Primary.ClipSize = 1
SWEP.Primary.DefaultClip = 6
SWEP.Primary.Damage = 105
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 1.0
SWEP.Primary.Ammo = "impactmine"
SWEP.Primary.Automatic = false
SWEP.Recoil = 0.5
SWEP.RequiredClip = 1

SWEP.IronSightsPos = Vector(-4.68, 0, 1.8)
SWEP.IronSightsAng = Vector(-0.65, -0.2, 0)
SWEP.VisualRecoil = false

SWEP.ConeMax = 0
SWEP.ConeMin = 0
SWEP.CooldownExtraSize = 2

SWEP.WalkSpeed = 200
SWEP.Tier = 1

SWEP.Secondary.ClipSize = -0
SWEP.Secondary.DefaultClip = -0
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

SWEP.reloadtimer = 0
SWEP.nextreloadfinish = 0

SWEP.FireAnimSpeed = 0.2
SWEP.ReloadSpeed = 1.4

SWEP.Spawnable = true

SWEP.DrawCrosshair = true
SWEP.DrawAmmo = true

SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false

SWEP.Primary.Projectile = "projectile_flare"
SWEP.Primary.ProjVelocity = 2000

function SWEP:EmitFireSound()
	self:EmitSound("weapons/grenade_launcher1.wav", 100, 230, 0.75, CHAN_WEAPON + 2)
	self:EmitSound("weapons/weapon_zs_flaregun/flaregun_shoot.wav", 100, 100, 0.9, CHAN_WEAPON + 25)
end

function SWEP:EmitReloadFinishSound()
	if IsFirstTimePredicted() then
		self:EmitSound("weapons/weapon_zs_flaregun/flaregun_tube_closefinish.wav", 100, math.random(90, 130), 1, CHAN_WEAPON + 5)
		self:EmitSound("weapons/weapon_zs_flaregun/flaregun_boltback.wav", 50, math.random(90, 130), 1, CHAN_WEAPON + 25)
	end
end

function SWEP:EmitReloadSound()
	if IsFirstTimePredicted() then
		self:EmitSound("weapons/weapon_zs_flaregun/flaregun_tube_closestart.wav", 100, 100, 0.9, CHAN_AUTO)
		self:EmitSound("weapons/weapon_zs_flaregun/flaregun_boltforward.wav", 50, math.random(90, 130), 1, CHAN_WEAPON + 25)
	end
end

function SWEP:SendReloadAnimation()
	self:SendWeaponAnim(ACT_VM_IDLE)
	timer.Simple(self.ReloadSpeed, function()
		if not IsValid(self) then return end
		self:EmitSound("weapons/weapon_zs_annabelle/rifle_reload_bulletin_" .. math.random(5) .. ".wav", 100, math.Rand(130, 140), 0.75, CHAN_WEAPON + 2)
	end)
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
end

function SWEP:Handle3D2Dhud()
	if SERVER then return end
	local time = CurTime()
	local reloadfinish = self:GetReloadFinish()
	local ft = FrameTime() * 5

	local targetY = (time < reloadfinish) and -2.700 or -0.700
	local targetZ = (time < reloadfinish) and -0.7 or -0.430

	self.HUD3DPos.x = math.Approach(self.HUD3DPos.x, 2.245, ft)
	self.HUD3DPos.y = math.Approach(self.HUD3DPos.y, targetY, ft)
	self.HUD3DPos.z = math.Approach(self.HUD3DPos.z, targetZ, ft)

	self.HUD3DAng.p = math.Approach(self.HUD3DAng.p, 180, ft)
	self.HUD3DAng.y = math.Approach(self.HUD3DAng.y, 0, FrameTime() * 15)
	self.HUD3DAng.r = math.Approach(self.HUD3DAng.r, 0, ft)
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

	self:Handle3D2Dhud()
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
			local shootpos = owner:GetShootPos()
			local eyeAngles = owner:EyeAngles()
			local right = eyeAngles:Right()
			local up = eyeAngles:Up()

			local offset = right * 4 + up * -3
			local spawnPos = shootpos + offset
			ent:SetPos(spawnPos)
			ent:SetAngles(owner:EyeAngles() + Angle(90, 0, 0))
			ent:SetOwner(owner)
			ent.ProjDamage = self.Primary.Damage * (owner.ProjectileDamageMul or 1)
			ent.ProjSource = self
			ent.ShotMarker = i
			ent.Team = owner:Team()

			self:EntModify(ent)
			ent:Spawn()

			local phys = ent:GetPhysicsObject()
			if phys:IsValid() then
				phys:Wake()

				local aimdir = owner:GetAimVector()
				local tr = util.TraceLine({
					start = shootpos,
					endpos = shootpos + aimdir * 8192,
					filter = owner
				})

				local dir = (tr.HitPos - ent:GetPos()):GetNormalized()
				local angle = dir:Angle()
				angle:RotateAroundAxis(angle:Forward(), ssfw or math.Rand(0, 360))
				angle:RotateAroundAxis(angle:Up(), ssup or math.Rand(-cone, cone))

				ent.PreVel = angle:Forward() * self.Primary.ProjVelocity * (owner.ProjectileSpeedMul or 1)
				phys:SetVelocityInstantaneous(ent.PreVel)

				self:PhysModify(phys)
			end
		end
	end
end
