EFFECT.LifeTime = 0.335
EFFECT.Duration	= 0.8
EFFECT.Size = 20

function EFFECT:Init(data)
	self.DieTime = CurTime() + self.LifeTime

	local normal = data:GetNormal()
	local pos = data:GetOrigin() + normal * 2
	self.Pos = pos
	self.Normal = normal

	local light = DynamicLight(self:EntIndex())
	if light then
		light.Pos = self.Pos
		light.Size = 100
		light.Decay = 300
		light.R = 150
		light.G = 50
		light.B = 200
		light.Brightness = 1
		light.DieTime = CurTime() + self.Duration
	end

	sound.Play("weapons/physcannon/energy_disintegrate"..math.random(4, 5)..".wav", pos, 50, math.Rand(190, 210))
	sound.Play("weapons/weapon_zs_z9000/energy_disintegrate5.wav", pos, 50, math.random(210, 220))
end

function EFFECT:Think()
	return CurTime() < self.DieTime
end

local matGlow = Material("effects/rollerglow")
local matRefraction = Material("sprites/light_glow02_add")
local colGlow = Color(200, 50, 220)

function EFFECT:Render()
	local delta = math.Clamp((self.DieTime - CurTime()) / self.LifeTime, 0, 1)
	local rdelta = 1 - delta
	local size = rdelta ^ 0.5 * self.Size

	colGlow.a = delta * 200

	render.SetMaterial(matGlow)
	render.DrawQuadEasy(self.Pos, self.Normal, size, size, colGlow, 0)
	render.DrawQuadEasy(self.Pos, self.Normal * -1, size, size, colGlow, 0)
	render.DrawSprite(self.Pos, size, size, colGlow)

	matRefraction:SetFloat("$refractamount", math.sin(delta * 2 * math.pi) * 0.05)
	render.SetMaterial(matRefraction)
	render.UpdateRefractTexture()
	render.DrawQuadEasy(self.Pos, self.Normal, size, size, color_white, 0)
	render.DrawQuadEasy(self.Pos, self.Normal * -1, size, size, color_white, 0)
	render.DrawSprite(self.Pos, size, size, color_white)
end
