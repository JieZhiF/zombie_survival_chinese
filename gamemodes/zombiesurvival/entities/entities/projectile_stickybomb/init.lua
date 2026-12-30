INC_SERVER()

function ENT:Initialize()
	self:SetModel("models/maxofs2d/hover_rings.mdl")
	self:PhysicsInitSphere(5)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetModelScale(0.5, 0)

	self:SetupGenericProjectile(true)
end

function ENT:Think()
	if self.Exploded then
		local pos = self:GetPos()

		local effectdata = EffectData()
		effectdata:SetOrigin(pos)
		util.Effect("explosion_stickybomb", effectdata)
		self:EmitSound("weapons/weapon_zs_annihilator/stickybomblauncher_det.wav", 150, 100)

		self:Remove()
		return
	end

	self:NextThink(CurTime())
	return true
end

function ENT:Explode()
	if self.Exploded then return end
	self.Exploded = true

	local owner = self:GetOwner()
	local pos = self:GetPos()
	local baseDmg = self.ProjDamage or 120

	if IsValid(owner) then
		local radius = 85
		for _, ent in ipairs(ents.FindInSphere(pos, radius)) do
			if ent:IsValid() and (ent:IsPlayer() or ent:IsNPC()) then
				local dmg = baseDmg

				if ent == owner then
					dmg = dmg * 0.40
				end

				local dmginfo = DamageInfo()
				dmginfo:SetDamage(dmg)
				dmginfo:SetDamageType(DMG_BLAST)
				dmginfo:SetAttacker(owner)
				dmginfo:SetInflictor(self)
				dmginfo:SetDamagePosition(pos)

				ent:TakeDamageInfo(dmginfo)
			end
		end

		local diff = owner:GetPos() - pos
		local dist = diff:Length()
		local maxDist = 200

		if dist <= maxDist then
			local dir = diff:GetNormalized()
			local strength = 1 - (dist / maxDist)
			local baseForce = 400
			local damageScale = math.sqrt(math.max(baseDmg, 1) / 50)
			local force = baseForce * strength * damageScale

			dir.z = math.max(dir.z, 0.5)
			owner:SetVelocity(dir * force)
		end
	end

	self:NextThink(CurTime())
end

function ENT:PhysicsCollide(data, phys)
	if self.Stuck then return end

	if IsValid(data.HitEntity) and not data.HitEntity:IsWorld() then return end

	self.Stuck = true
	self:SetDTBool(0, true)

	phys:EnableMotion(false)
	phys:Sleep()
	self:SetMoveType(MOVETYPE_NONE)

	self:SetPos(data.HitPos)
	self:SetAngles(data.HitNormal:Angle())
end
