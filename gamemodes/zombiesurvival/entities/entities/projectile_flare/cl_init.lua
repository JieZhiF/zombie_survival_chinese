include("shared.lua")

local matGlow = Material("sprites/light_glow02_add")
local colCore = Color(255, 5, 5)
local colStreak = Color(255, 90, 40)

ENT.SmokeTimer = 0

function ENT:Draw()
	self:DrawModel()
	local pos = self:GetPos()
	render.SetMaterial(matGlow)
	render.DrawSprite(pos, 80, 80, colCore)
	render.DrawSprite(pos, 80, 5, colStreak)
	render.DrawSprite(pos, 5, 80, colStreak)
end

function ENT:Initialize()
	self.AmbientSound = CreateSound(self, "Missile.Ignite")
	self.AmbientSound:PlayEx(0.1, 245)
end

function ENT:Think()
	local alt = self:GetDTBool(0)
	local pos = self:GetPos()
	local emitter = ParticleEmitter(pos)
	if emitter then
		emitter:SetNearClip(24, 32)

		if self.SmokeTimer < CurTime() then
			self.SmokeTimer = CurTime() + (alt and 0.3 or 0.05)

			local particle = emitter:Add("effects/fire_cloud1", pos)
			if particle then
				particle:SetVelocity(self:GetVelocity() * -0.04 + VectorRand() * 1)
				particle:SetDieTime(1.5)
				particle:SetStartAlpha(100)
				particle:SetEndAlpha(0)
				particle:SetStartSize(0.4)
				particle:SetEndSize(math.Rand(1, 2))
				particle:SetRoll(math.Rand(-0.8, 0.8))
				particle:SetRollDelta(math.Rand(-3, 3))
				particle:SetColor(255, 5, 5)
			end

			particle = emitter:Add("particles/smokey", pos + VectorRand() * 1)
			if particle then
				particle:SetDieTime(math.Rand(1.4, 1.6))
				particle:SetStartAlpha(math.Rand(110, 130))
				particle:SetEndAlpha(0)
				particle:SetStartSize(2)
				particle:SetEndSize(math.Rand(2, 4))
				particle:SetRoll(math.Rand(0, 359))
				particle:SetRollDelta(math.Rand(-3, 3))
				particle:SetColor(255, 5, 5)
			end
		end

		emitter:Finish()
		emitter = nil
		collectgarbage("step", 64)
	end

	local dlight = DynamicLight(self:EntIndex())
	if dlight then
		dlight.Pos = pos
		dlight.r = 255
		dlight.g = 100
		dlight.b = 70
		dlight.Brightness = 2
		dlight.Size = 150
		dlight.Decay = 300
		dlight.DieTime = CurTime() + 2
	end
end

function ENT:OnRemove()
	if self.AmbientSound then
		self.AmbientSound:Stop()
	end

	local alt = self:GetDTBool(0)
	if not alt then return end

	local pos = self:GetPos()
	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(24, 32)
	local particle
	for i=0, 25 do
		particle = emitter:Add(matGlow, pos)
		particle:SetVelocity(VectorRand() * 30)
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
		particle:SetStartSize(math.Rand(6, 9))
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
		particle:SetStartSize(math.Rand(30, 60))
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
		particle:SetStartSize(2)
		particle:SetEndSize(0)
		particle:SetStartLength(1)
		particle:SetEndLength(15)
		particle:SetVelocity(VectorRand():GetNormal() * 200)
	end
	emitter:Finish()
	emitter = nil
	collectgarbage("step", 64)
end
