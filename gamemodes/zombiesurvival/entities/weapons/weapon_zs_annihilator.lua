SWEP.PrintName = ""..translate.Get("weapon_zs_annihilator")
SWEP.Description = ""..translate.Get("weapon_zs_annihilator_description")

SWEP.ShowViewModel = false
SWEP.ShowWorldModel = false

SWEP.WeaponType = "explosive"
SWEP.Category = "ZS Guns unofficial"
SWEP.Spawnable = true
DEFINE_BASECLASS("weapon_zs_baseshotgun")
SWEP.Base = "weapon_zs_baseshotgun"

SWEP.HoldType = "smg"

SWEP.ViewModel = "models/weapons/c_smg1.mdl"
SWEP.WorldModel = "models/weapons/w_pistol.mdl"

SWEP.Primary.Delay = 0.55
SWEP.Primary.ClipSize = 4
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "impactmine"
SWEP.Primary.DefaultClip = 8
SWEP.Primary.Damage = 120
SWEP.Primary.NumShots = 1
SWEP.MaxBombs = 8

SWEP.ReloadSpeed = 0.75
SWEP.Recoil = 1.5

SWEP.ConeMin = 0.0
SWEP.ConeMax = 0.0
SWEP.CooldownExtraSize = 2

SWEP.Primary.Gesture = ACT_HL2MP_GESTURE_RANGE_ATTACK_RPG
SWEP.ReloadGesture = ACT_HL2MP_GESTURE_RELOAD_RPG

SWEP.WalkSpeed = 150 * 0.85

SWEP.FireAnimSpeed = 0.75

SWEP.Tier = 4

SWEP.Primary.Projectile = "projectile_stickybomb"
SWEP.Primary.ProjVelocity = 900
SWEP.Primary.ProjExplosionTaper = 0.95

SWEP.ChargeTime = 2.4
SWEP.MinVelocity = 650
SWEP.MaxVelocity = 1600

SWEP.DrumTarget = 0
SWEP.DrumRot = 0
SWEP.LeverFrac = 0
SWEP.LeverKick = 0

function SWEP:EmitReloadSound()
	self:EmitSound("weapons/weapon_zs_annihilator/stickybomblauncher_worldreload.wav", 100, math.Rand(90, 110), 0.75, CHAN_WEAPON + 2)
end

function SWEP:EmitFireSound()
	self:EmitSound("weapons/weapon_zs_annihilator/stickybomblauncher_shoot.wav", 80, math.random(90, 113), 0.8)
end

function SWEP:EmitReloadFinishSound()
	self:EmitSound("weapons/357/357_spin1.wav", 80, 113, 0.8)
end

function SWEP:SendWeaponAnimation()
	self:SendWeaponAnim(ACT_VM_SECONDARYATTACK)
end

function SWEP:EntModify(ent)
end

function SWEP:PhysModify(physobj)
end

function SWEP:PrimaryAttack()
end

function SWEP:Deploy()
	self.Charging = false

	self:SetDTBool(3, false)
	self:SetDTFloat(5, 0)

	if BaseClass.Deploy then
		return BaseClass.Deploy(self)
	end
	return true
end

function SWEP:SecondaryAttack()
	if self:GetNextSecondaryFire() > CurTime() then return end

	if SERVER then
		local owner = self:GetOwner()
		for _, v in pairs(ents.FindByClass(self.Primary.Projectile)) do
			if v:IsValid() and v:GetOwner() == owner then
				v:Explode()
			end
		end
	end

	self:SetNextSecondaryFire(CurTime() + 0.5)
end

function SWEP:Think()
	local owner = self:GetOwner()
	if not owner:IsValid() then return end
	if not IsFirstTimePredicted() then return end

	local holding = owner:KeyDown(IN_ATTACK)
	local canfire = self:GetNextPrimaryFire() <= CurTime()

	if holding then
		if not self.Charging and canfire and self:CanPrimaryAttack() then
			self.Charging = true
			self.ChargeStart = CurTime()

			self.ChargeSound = CreateSound(self, "weapons/weapon_zs_annihilator/stickybomblauncher_charge_up.wav")
			self.ChargeSound:Play()
		end

		if self.Charging then
			local charge = math.Clamp((CurTime() - self.ChargeStart) / self.ChargeTime, 0, 1)

			if charge >= 1 then
				self:FireChargedShot(1)

				self.Charging = false

				if self.ChargeSound then
					self.ChargeSound:Stop()
					self.ChargeSound = nil
				end
			end
		end
	else
		if self.Charging then
			local charge = math.Clamp((CurTime() - self.ChargeStart) / self.ChargeTime, 0, 1)

			self:FireChargedShot(charge)

			self.Charging = false

			if self.ChargeSound then
				self.ChargeSound:Stop()
				self.ChargeSound = nil
			end
		end
	end

	if CLIENT then
		self:HandleAnimation()
	end

	if self:ShouldDoReload() then
		self:DoReload()
	end

	if self.RecoilFrac and self.RecoilFrac > 0 then
		self.RecoilFrac = math.Approach(self.RecoilFrac, 0, FrameTime() * 5)
	end
end

function SWEP:FireChargedShot(charge)
	if not self:CanPrimaryAttack() then return end

	local velocity = Lerp(charge, self.MinVelocity, self.MaxVelocity)
	local damageMult = Lerp(charge, 1, 2.5)

	self.Primary.ProjVelocity = velocity

	self:EmitFireSound()
	self:TakeAmmo()

	self.DrumTarget = self.DrumTarget + 90

	self:ShootBullets(self.Primary.Damage * damageMult, self.Primary.NumShots, self:GetCone())

	self.RecoilFrac = self.Recoil
	self.IdleAnimation = CurTime() + self:SequenceDuration()

	self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
end

function SWEP:StopReloading()
	self:SetDTFloat(3, 0)
	self:SetDTBool(2, false)
	self:SetNextPrimaryFire(CurTime() + self.Primary.Delay * 0.75)

	self.DrumTarget = 0

	if CLIENT then
		self:EmitReloadFinishSound()
	end

	if self:Clip1() > 0 then
		if self.PumpSound then
			self:EmitSound(self.PumpSound)
		end
		if self.PumpActivity then
			self:SendWeaponAnim(self.PumpActivity)
			self:ProcessReloadAnim()
		end
	end
end

function SWEP:ShootBullets(damage, numshots, cone)
	if SERVER then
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
				local wep = owner:GetActiveWeapon()
				local charge = (IsValid(wep) and wep.Charging and wep.ChargeStart) and (CurTime() - wep.ChargeStart) / wep.ChargeTime or 0
				charge = math.Clamp(charge, 0, 1)
				local damageMult = Lerp(charge, 1, 2.5)
				ent.ProjDamage = self.Primary.Damage * damageMult * (owner.ProjectileDamageMul or 1)
				ent.ProjSource = self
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
end

function SWEP:DoReload()
	if not self:CanReload() or self:GetOwner():KeyDown(IN_ATTACK) or not self:GetDTBool(2) and not self:GetOwner():KeyDown(IN_RELOAD) then
		self:StopReloading()
		return
	end

	local delay = self:GetReloadDelay()
	if self.ReloadActivity then
		self:EmitReloadSound()
		self:ProcessReloadAnim()
	end
	if self.ReloadSound then
		self:EmitSound(self.ReloadSound)
	end

	self:GetOwner():RemoveAmmo(1, self.Primary.Ammo, false)
	self:SetClip1(self:Clip1() + 1)

	self.LeverKick = 1
	self.DrumTarget = self.DrumTarget - 90

	self:SetDTFloat(3, CurTime() + delay)
	self:SetDTBool(2, false)

	self:SetNextPrimaryFire(CurTime() + math.max(self.Primary.Delay, delay))
end

if not CLIENT then return end

SWEP.Slot = 3
SWEP.SlotPos = 0

SWEP.ViewModelFOV = 70
SWEP.ViewModelFlip = false
SWEP.UseHands = true

SWEP.HUD3DBone = "ValveBiped.base"
SWEP.HUD3DPos = Vector(1.5, 0.25, -2)
SWEP.HUD3DAng = Angle(180, 0, 0)
SWEP.HUD3DScale = 0.02

SWEP.VMPos = Vector(0, -4, -1)
SWEP.VMAng = Angle(0, 0, 0)

SWEP.VElements = {
	["Ammo_Gear"] = { type = "Model", model = "models/Mechanics/gears2/gear_36t3.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Base_middle", pos = Vector(-2.346, 0.288, 2.5), angle = Angle(0, 0, 0), size = Vector(0.046, 0.046, 0.099), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum"] = { type = "Model", model = "models/props_phx/wheels/metal_wheel2.mdl", bone = "ValveBiped.base", rel = "Base_middle", pos = Vector(0.523, 2.891, 0.558), angle = Angle(0, 10, 0), size = Vector(0.081, 0.08, 0.536), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb1"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Ammo_drum", pos = Vector(0.92, -0.958, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb2"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Ammo_drum", pos = Vector(-0.993, -1.004, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb3"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Ammo_drum", pos = Vector(-0.993, 0.797, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb4"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Ammo_drum", pos = Vector(0.92, 0.797, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_front_cap"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Ammo_drum", pos = Vector(0, 0, 3.627), angle = Angle(0, 0, 0), size = Vector(0.058, 0.058, 0.058), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Back_Chamber2"] = { type = "Model", model = "models/hunter/tubes/tube4x4x1d.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_PostChamberUnion", pos = Vector(0.389, -0.383, 2.614), angle = Angle(0, -91.145, 180), size = Vector(0.006, 0.006, 0.092), color = Color(74, 74, 74, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/grey_chrome", skin = 0, bodygroup = {} },
	["Back_Chamber2_Lever"] = { type = "Model", model = "models/props_c17/TrapPropeller_Lever.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_Chamber2", pos = Vector(-0.582, 0.558, -1.363), angle = Angle(0, 135, 0), size = Vector(0.218, 0.174, 0.218), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Charm"] = { type = "Model", model = "models/props_phx/gears/bevel12.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_PostChamberUnion", pos = Vector(0, 0, 0.12), angle = Angle(180, 0, 0), size = Vector(0.088, 0.088, 0.088), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Back_PostChamberUnion"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_Union", pos = Vector(0, 0, -5.547), angle = Angle(0, 0, 0), size = Vector(0.022, 0.022, 0.022), color = Color(195, 195, 195, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_PreUnion"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_Union", pos = Vector(0, 0, -5.5), angle = Angle(0, 0, 0), size = Vector(0.046, 0.046, 0.116), color = Color(189, 189, 189, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Trigger"] = { type = "Model", model = "models/hunter/plates/platehole1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Back_Trigger_Guard", pos = Vector(-0.124, -1.682, 0), angle = Angle(0, 47.312, 0), size = Vector(0.048, 0.03, 0.03), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Trigger_Guard"] = { type = "Model", model = "models/hunter/plates/platehole3.mdl", bone = "ValveBiped.base", rel = "Base_middle", pos = Vector(0.2, 1.74, -3.247), angle = Angle(0, -80, 90), size = Vector(0.023, 0.028, 0.132), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Union"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Base_middle", pos = Vector(0, 0, -0.237), angle = Angle(0, 0, 0), size = Vector(0.026, 0.026, 0.129), color = Color(201, 201, 201, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Base_middle"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1b.mdl", bone = "ValveBiped.base", rel = "", pos = Vector(0, 0, 0), angle = Angle(0, -10.57, 0), size = Vector(0.049, 0.049, 0.103), color = Color(178, 178, 178, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Union", pos = Vector(0, 0, 2.2), angle = Angle(0, 0, 0), size = Vector(0.056, 0.056, 0.07), color = Color(189, 189, 189, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_Sight_left"] = { type = "Model", model = "models/Mechanics/robotics/b1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Barrel", pos = Vector(0.162, -1.514, 2.5), angle = Angle(0, -90, 0), size = Vector(-0.039, -0.039, -0.039), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_Sight_right"] = { type = "Model", model = "models/Mechanics/robotics/b1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Barrel", pos = Vector(-0.684, -1.349, 2.6), angle = Angle(0, -65, 180), size = Vector(-0.039, -0.039, -0.039), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_grip"] = { type = "Model", model = "models/props_phx/wheels/trucktire.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Barrel", pos = Vector(0.44, 1.748, 0.691), angle = Angle(0, 10, 90), size = Vector(0.03, 0.03, 0.205), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Front_Barrel_grip_grab"] = { type = "Model", model = "models/Mechanics/roboticslarge/f1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Barrel", pos = Vector(0.399, 1.3, 0.757), angle = Angle(0, 10, 180), size = Vector(0.015, 0.03, 0.021), color = Color(225, 225, 225, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_PostUnion"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Front_Union", pos = Vector(0, 0, 0.322), angle = Angle(0, 0, 0), size = Vector(0.054, 0.054, 0.04), color = Color(191, 191, 191, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Union"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Base_middle", pos = Vector(0, 0, 4.738), angle = Angle(0, 0, 0), size = Vector(0.026, 0.026, 0.129), color = Color(201, 201, 201, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["chamber"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1d.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "Base_middle", pos = Vector(-0.201, 0.25, 5.112), angle = Angle(180, 90, 0), size = Vector(0.057, 0.057, 0.11), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/grey_chrome", skin = 0, bodygroup = {} },
	["chamber_clip"] = { type = "ClipPlane", bone = "ValveBiped.Bip01_Spine4", rel = "chamber", pos = Vector(0, 12.535, 0.217), angle = Angle(0, 0, 0) }
}

SWEP.WElements = {
	["Ammo_Gear"] = { type = "Model", model = "models/Mechanics/gears2/gear_36t3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(-2.346, 0.288, 2.5), angle = Angle(0, 0, 0), size = Vector(0.046, 0.046, 0.099), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum"] = { type = "Model", model = "models/props_phx/wheels/metal_wheel2.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(0.523, 2.891, 0.558), angle = Angle(0, 10, 0), size = Vector(0.081, 0.08, 0.536), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb1"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Ammo_drum", pos = Vector(0.92, -0.958, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb2"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Ammo_drum", pos = Vector(0.92, 0.797, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb3"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Ammo_drum", pos = Vector(-0.993, 0.797, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_bomb4"] = { type = "Model", model = "models/Items/Flare.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Ammo_drum", pos = Vector(-0.993, -1.004, 1.72), angle = Angle(-145, 115.765, 90), size = Vector(0.5, 0.5, 0.5), color = Color(255, 255, 0, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Ammo_drum_front_cap"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Ammo_drum", pos = Vector(0, 0, 3.627), angle = Angle(0, 0, 0), size = Vector(0.058, 0.058, 0.058), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Back_Chamber2"] = { type = "Model", model = "models/hunter/tubes/tube4x4x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_PostChamberUnion", pos = Vector(0.389, -0.383, 2.614), angle = Angle(0, -91.145, 180), size = Vector(0.006, 0.006, 0.092), color = Color(74, 74, 74, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/grey_chrome", skin = 0, bodygroup = {} },
	["Back_Chamber2_Lever"] = { type = "Model", model = "models/props_c17/TrapPropeller_Lever.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_Chamber2", pos = Vector(-0.582, 0.558, -1.363), angle = Angle(0, 135, 0), size = Vector(0.218, 0.174, 0.218), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Charm"] = { type = "Model", model = "models/props_phx/gears/bevel12.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_PostChamberUnion", pos = Vector(0, 0, 0.12), angle = Angle(180, 0, 0), size = Vector(0.088, 0.088, 0.088), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Back_PostChamberUnion"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_Union", pos = Vector(0, 0, -5.547), angle = Angle(0, 0, 0), size = Vector(0.022, 0.022, 0.022), color = Color(195, 195, 195, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_PreUnion"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_Union", pos = Vector(0, 0, -5.5), angle = Angle(0, 0, 0), size = Vector(0.046, 0.046, 0.116), color = Color(189, 189, 189, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Trigger"] = { type = "Model", model = "models/hunter/plates/platehole1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Back_Trigger_Guard", pos = Vector(-0.124, -1.682, 0), angle = Angle(0, 47.312, 0), size = Vector(0.048, 0.03, 0.03), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Trigger_Guard"] = { type = "Model", model = "models/hunter/plates/platehole3.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(0.2, 1.74, -3.247), angle = Angle(0, -80, 90), size = Vector(0.023, 0.028, 0.132), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Back_Union"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(0, 0, -0.237), angle = Angle(0, 0, 0), size = Vector(0.026, 0.026, 0.129), color = Color(201, 201, 201, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Base_middle"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1b.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(5.547, 0.482, -4.444), angle = Angle(5.699, -92.388, -100), size = Vector(0.049, 0.049, 0.103), color = Color(178, 178, 178, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Union", pos = Vector(0, 0, 2.2), angle = Angle(0, 0, 0), size = Vector(0.056, 0.056, 0.07), color = Color(189, 189, 189, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_Sight_left"] = { type = "Model", model = "models/Mechanics/robotics/b1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Barrel", pos = Vector(0.162, -1.514, 2.5), angle = Angle(0, -90, 0), size = Vector(-0.039, -0.039, -0.039), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_Sight_right"] = { type = "Model", model = "models/Mechanics/robotics/b1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Barrel", pos = Vector(-0.684, -1.349, 2.6), angle = Angle(0, -65, 180), size = Vector(-0.039, -0.039, -0.039), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Barrel_grip"] = { type = "Model", model = "models/props_phx/wheels/trucktire.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Barrel", pos = Vector(0.44, 1.748, 0.691), angle = Angle(0, 10, 90), size = Vector(0.03, 0.03, 0.205), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "", skin = 0, bodygroup = {} },
	["Front_Barrel_grip_grab"] = { type = "Model", model = "models/Mechanics/roboticslarge/f1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Barrel", pos = Vector(0.399, 1.3, 0.757), angle = Angle(0, 10, 180), size = Vector(0.015, 0.03, 0.021), color = Color(225, 225, 225, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_PostUnion"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Front_Union", pos = Vector(0, 0, 0.322), angle = Angle(0, 0, 0), size = Vector(0.054, 0.054, 0.04), color = Color(191, 191, 191, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["Front_Union"] = { type = "Model", model = "models/props_phx/construct/metal_angle360.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(0, 0, 4.738), angle = Angle(0, 0, 0), size = Vector(0.026, 0.026, 0.129), color = Color(201, 201, 201, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/gear", skin = 0, bodygroup = {} },
	["chamber"] = { type = "Model", model = "models/hunter/tubes/tube1x1x1d.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "Base_middle", pos = Vector(-0.201, 0.25, 5.112), angle = Angle(180, 90, 0), size = Vector(0.057, 0.057, 0.11), color = Color(255, 255, 255, 255), surpresslightning = false, bonemerge = false, highrender = false, nocull = false, material = "phoenix_storms/grey_chrome", skin = 0, bodygroup = {} },
	["chamber_clip"] = { type = "ClipPlane", bone = "ValveBiped.Bip01_R_Hand", rel = "chamber", pos = Vector(-2.114, 0.432, 5.166), angle = Angle(-180, 0, 0) }
}

SWEP.ViewModelBoneMods = {
	["ValveBiped.Bip01_L_Hand"] = { scale = Vector(1, 1, 1), pos = Vector(-0.31, -0.693, 0.581), angle = Angle(-1.737, -39.774, -3.209) },
	["ValveBiped.Bip01_L_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(2.403, -0.408, -1.55), angle = Angle(0, 0, 0) },
	["ValveBiped.Bip01_R_UpperArm"] = { scale = Vector(1, 1, 1), pos = Vector(2.686, -0.199, -0.477), angle = Angle(0, 0, 0) }
}

function SWEP:GetReloadFrac()
	if not self.ReloadStart or not self.ReloadDuration then return 0 end
	return math.Clamp((CurTime() - self.ReloadStart) / self.ReloadDuration, 0, 1)
end

local order = {
	"Ammo_drum_bomb1",
	"Ammo_drum_bomb2",
	"Ammo_drum_bomb3",
	"Ammo_drum_bomb4",
}

local function UpdateBombVisuals(self)
	if not self.VElements then return end

	local ammo = self:Clip1()
	local rotation = math.floor((self.DrumRot or 0) / 90) % 4

	for visualIndex = 1, 4 do
		local logicalIndex = ((visualIndex - rotation - 1) % 4) + 1
		local elem = self.VElements[order[logicalIndex]]
		if elem then
			elem.color.a = (logicalIndex <= ammo) and 255 or 0
		end
	end
end

local function AnimateWeaponPosition(self, time)
	local vmpos, vmang = self.VMPos, self.VMAng

	local reloadFrac = self:GetReloadFrac()
	local fireFrac = self.LeverKick or 0
	local total = math.max(reloadFrac, fireFrac)

	local wave = math.sin(total * math.pi)
	local push = -2 * wave

	if self:IsReloading() then
		vmang.x = Lerp(4 * FrameTime(), vmang.x, -10 + wave * 8)
		vmang.z = Lerp(4 * FrameTime(), vmang.z, -10 - wave * 3)

		vmpos.y = Lerp(6 * FrameTime(), vmpos.y, push * 1.1)
		vmpos.z = Lerp(4 * FrameTime(), vmpos.z, push * 2)
	else
		vmang.x = Lerp(6 * FrameTime(), vmang.x, 0)
		vmang.z = Lerp(6 * FrameTime(), vmang.z, 0)

		vmpos.y = Lerp(6 * FrameTime(), vmpos.y, -4)
		vmpos.z = Lerp(6 * FrameTime(), vmpos.z, -1)
	end
end

local function UpdateDrumRotation(self)
	if not self.VElements then return end

	local drum = self.VElements["Ammo_drum"]
	local gear = self.VElements["Ammo_Gear"]

	self.DrumRot = Lerp(FrameTime() * 10, self.DrumRot or 0, self.DrumTarget or 0)

	if drum then
		drum.angle.y = 10 + self.DrumRot
	end

	if gear then
		gear.angle.y = 10 - self.DrumRot
	end
end

local leverBasePos = Vector(-0.582, 0.558, -1.363)
function SWEP:HandleAnimation()
	if self.LeverKick and self.LeverKick > 0 then
		self.LeverKick = math.Approach(self.LeverKick, 0, FrameTime() * 4)
	end

	local lever = self.VElements and self.VElements["Back_Chamber2_Lever"]
	if lever then
		local reloadFrac = self:GetReloadFrac()
		local fireFrac = self.LeverKick or 0
		local total = math.max(reloadFrac, fireFrac)
		lever.pos.x = leverBasePos.x
		lever.pos.y = leverBasePos.y
		lever.pos.z = leverBasePos.z + 3.5 * total
	end
end

function SWEP:PostDrawViewModel(vm)
	if self.ShowViewModel == false then
		render.SetBlend(1)
	end

	if not self.HUD3DPos then return end
	if not GAMEMODE:ShouldDraw3DWeaponHUD() then return end

	local pos, ang = self:GetHUD3DPos(vm)
	if pos then
		self:Draw3DHUD(vm, pos, ang)
	end

	UpdateBombVisuals(self)
	UpdateDrumRotation(self)
end

function SWEP:CalcViewModelView(vm, oldpos, oldang, pos, ang)
	local time = CurTime()
	pos, ang = BaseClass.CalcViewModelView(self, vm, oldpos, oldang, pos, ang)
	AnimateWeaponPosition(self, time)
	return pos, ang
end

local BGColor = Color(20, 20, 20, 200)
local ColWhite = Color(255, 255, 255, 255)
local emptyColor = Color(100, 100, 100, 100)

function SWEP:Draw3DHUD(vm, pos, ang)
	BaseClass.Draw3DHUD(self, vm, pos, ang)

	local wid, hei = 200, 240
	local x, y = wid * -0.6, hei * -0.5

	cam.Start3D2D(pos, ang, self.HUD3DScale / 2)
		self:OnDraw3DHUD(vm, pos, ang, self:Clip1(), 0, self.Primary.ClipSize, x, y, wid, hei)
	cam.End3D2D()
end

function SWEP:OnDraw3DHUD(vm, pos, ang, clip, spare, maxclip, x, y, wid, hei)
	local charge = 0
	if self.Charging and self.ChargeStart then
		charge = math.Clamp((CurTime() - self.ChargeStart) / self.ChargeTime, 0, 1)
	end

	local barW = wid * 0.1
	local barH = hei * 0.6

	local bx = x + wid * 0.58
	local by = y + hei * 0.75

	local fillH = barH * charge

	draw.RoundedBox(6, bx - 150, by - barH, barW, barH, BGColor)
	draw.RoundedBox(6, bx - 150, by - fillH, barW, fillH, ColWhite)
end

function SWEP:OnDrawCooldowns()
	local charge = (self.Charging and self.ChargeStart) and math.Clamp((CurTime() - self.ChargeStart) / self.ChargeTime, 0, 1) or 0
	if charge <= 0 then return end

	local centerX, centerY = ScrW() * 0.5, ScrH() * 0.5
	local radius, thickness = 40, 6

	surface.DrawArc(centerX, centerY, radius, radius + thickness, -90, 90, 48, emptyColor)
	surface.DrawArc(centerX, centerY, radius, radius + thickness, 90, 90 - 180 * charge, 48, ColWhite)
end

function SWEP:DrawHUD()
	BaseClass.DrawHUD(self)
	self:OnDrawCooldowns()
end
