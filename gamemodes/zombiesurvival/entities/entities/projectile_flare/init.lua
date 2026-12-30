AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")

include("shared.lua")

function ENT:Initialize()
	self.DieTime = CurTime() + 4

	self:SetModel("models/props_junk/PopCan01a.mdl")
	self:SetMaterial("phoenix_storms/gear")
	self:SetColor(Color(255, 100, 100))
	self:PhysicsInitSphere(3)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetModelScale(1, 0)

	-- 启用重力下坠（用户要求）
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
		util.Effect("explosion_flaregun", effectdata)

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

	local pos = self:GetPos()
	local radius = 75

	local owner = self:GetOwner()
	if IsValid(owner) then
		local source = self:ProjectileDamageSource()
		util.BlastDamagePlayer(source, owner, pos, radius, self.ProjDamage or 105, DMG_BURN, self.ProjTaper)

		for _, ent in ipairs(ents.FindInSphere(pos, radius)) do
			if ent:IsValid() and ent:IsPlayer() and ent:Alive() and ent:Team() ~= owner:Team() then
				local dist = ent:NearestPoint(pos):Distance(pos)
				local frac = math.Clamp(1 - (dist / radius), 0, 1)
				local burntime = Lerp(frac, 0.3, 7.5)

				-- 本仓库 status_burn 无 SetDie，按每 0.5 秒 2 点伤害折算持续时间
				local status = ent:GiveStatus("burn")
				if status and status:IsValid() then
					status.Damager = owner
					status:AddDamage(burntime * 4)
				end
			end
		end
	end

	self:NextThink(CurTime())
end

function ENT:PhysicsCollide(data, phys)
	self.PhysicsData = data
	self:NextThink(CurTime())
end
