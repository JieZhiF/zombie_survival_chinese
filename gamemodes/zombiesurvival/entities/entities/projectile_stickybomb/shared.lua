ENT.Type = "anim"

function ENT:ShouldNotCollide(ent)
	return ent:IsProjectile()
end

util.PrecacheModel("models/weapons/w_missile_closed.mdl")
