AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")

include("shared.lua")

function ENT:Initialize()
	self.DieTime = CurTime() + 4

	self:SetModel("models/Items/AR2_Grenade.mdl")
	self:PhysicsInitSphere(1)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetModelScale(2.0, 0)

	self:SetupGenericProjectile(true)
end

function ENT:Think()
	if self.PhysicsData then
		self:Explode()
	end

	if self.Exploded then
		local pos = self:GetPos()

		local effectdata = EffectData()
		effectdata:SetOrigin(pos)
		util.Effect("explosion_grenadepistol", effectdata)

		self:Remove()
		return
	elseif self.DieTime <= CurTime() then
		self:Explode()
		return
	end

	self:NextThink(CurTime())
	return true
end

function ENT:Explode()
	if self.Exploded then return end
	self.Exploded = true

	local owner = self:GetOwner()
	if owner:IsValid() then
		local pos = self:GetPos()

		local source = self:ProjectileDamageSource()
		util.BlastDamagePlayer(source, owner, pos, 75, self.ProjDamage or 160, self.ProjDamageType or DMG_BLAST, self.ProjTaper)
	end

	self:NextThink(CurTime())
end

function ENT:PhysicsCollide(data, phys)
	self.PhysicsData = data
	self:NextThink(CurTime())
end
