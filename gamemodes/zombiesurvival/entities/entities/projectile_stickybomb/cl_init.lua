INC_CLIENT()

local matGlow = Material("sprites/light_glow02_add")
local colGlow = Color(255, 60, 60)

ENT.SmokeTimer = 0

function ENT:Draw()
	self:DrawModel()
	local pos = self:GetPos()

	render.SetMaterial(matGlow)
	local size = 18 + math.sin(CurTime() * 10) * 4
	render.DrawSprite(pos, size, size, colGlow)
end

function ENT:Think()
	local pos = self:GetPos()
	local stuck = self:GetDTBool(0)

	local dlight = DynamicLight(self:EntIndex())
	if dlight then
		dlight.Pos = pos
		dlight.r = 255
		dlight.g = 5
		dlight.b = 5
		dlight.Brightness = 2
		dlight.Size = 150
		dlight.Decay = 300
		dlight.DieTime = CurTime() + 0.1
	end

	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(24, 32)

	if not stuck then
		if self.SmokeTimer < CurTime() then
			self.SmokeTimer = CurTime() + 0.05

			local particle = emitter:Add("sprites/light_glow02_add", pos)
			if particle then
				particle:SetVelocity(self:GetVelocity() * -0.4 + VectorRand() * 60)
				particle:SetDieTime(0.4)
				particle:SetStartAlpha(100)
				particle:SetEndAlpha(0)
				particle:SetStartSize(12)
				particle:SetEndSize(4)
				particle:SetColor(90, 75, 5)
			end
		end
	else
		if self.SmokeTimer < CurTime() then
			self.SmokeTimer = CurTime() + 0.3

			local particle = emitter:Add(matGlow, pos)
			if particle then
				particle:SetVelocity(VectorRand() * 5)
				particle:SetDieTime(0.3)
				particle:SetStartAlpha(200)
				particle:SetEndAlpha(0)
				particle:SetStartSize(8)
				particle:SetEndSize(0)
				particle:SetColor(255, 120, 40)
			end
		end
	end

	emitter:Finish()
end

function ENT:OnRemove()
	local pos = self:GetPos()

	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(24, 32)
	local particle
	for i=0, 25 do
		particle = emitter:Add(matGlow, pos)
		particle:SetVelocity(VectorRand() * 275)
		particle:SetDieTime(0.5)
		particle:SetStartAlpha(255)
		particle:SetEndAlpha(0)
		particle:SetStartSize(math.Rand(7, 9))
		particle:SetEndSize(0)
		particle:SetRoll(math.Rand(-0.8, 0.8))
		particle:SetRollDelta(math.Rand(-3, 3))
		particle:SetColor(245, 155, 30)
	end
	for i=1, 16 do
		particle = emitter:Add("effects/fire_embers"..math.random(1, 3), pos)
		particle:SetVelocity(VectorRand():GetNormal() * 250)
		particle:SetDieTime(math.Rand(1.25, 1.5))
		particle:SetStartAlpha(130)
		particle:SetEndAlpha(0)
		particle:SetStartSize(math.Rand(15, 19))
		particle:SetEndSize(1)
		particle:SetRoll(math.Rand(0, 359))
		particle:SetRollDelta(math.Rand(-3, 3))
		particle:SetAirResistance(50)
		particle:SetCollide(true)
		particle:SetBounce(0.3)
		particle:SetGravity(Vector(0,0,-400))
	end
	for i=0,5 do
		particle = emitter:Add(matGlow, pos)
		particle:SetVelocity(VectorRand() * 5)
		particle:SetDieTime(0.3)
		particle:SetStartAlpha(255)
		particle:SetEndAlpha(0)
		particle:SetStartSize(math.Rand(127, 129))
		particle:SetEndSize(0)
		particle:SetRoll(math.Rand(-0.8, 0.8))
		particle:SetRollDelta(math.Rand(-3, 3))
		particle:SetColor(245, 175, 60)
	end
	for i=1, 75 do
		particle = emitter:Add("effects/splash2", pos)
		particle:SetDieTime(0.6)
		particle:SetColor(255, 130, 0)
		particle:SetStartAlpha(255)
		particle:SetEndAlpha(0)
		particle:SetStartSize(5)
		particle:SetEndSize(0)
		particle:SetStartLength(1)
		particle:SetEndLength(15)
		particle:SetVelocity(VectorRand():GetNormal() * 200)
	end
	emitter:Finish()
	emitter = nil
	collectgarbage("step", 64)
end
