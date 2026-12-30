-- ============================================================================
-- status_invincible/cl_init.lua - 无敌状态（客户端）
-- 负责：每 0.45 秒在拥有者周围生成少量青白色微光粒子
-- ============================================================================
INC_CLIENT()

ENT.NextEmit = 0

local vecGravity = Vector(0, 0, 18)

-- ==== Draw - 增益特效：青白色微光粒子 ====
function ENT:Draw()
	local owner = self:GetOwner()
	if not IsValid(owner) or not owner:Alive() or (owner == MySelf and not owner:ShouldDrawLocalPlayer()) then return end
	local zct = owner:GetZombieClassTable()
	if zct and zct.IgnoreTargetAssist then return end
	if owner.SpawnProtection then return end

	local now = CurTime()
	if now < self.NextEmit then return end
	self.NextEmit = now + 0.45

	local pos = owner:WorldSpaceCenter()
	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(16, 24)

	for i = 1, 2 do
		local particle = emitter:Add("sprites/light_glow02_add", pos + VectorRand() * 14)
		if particle then
			particle:SetDieTime(math.Rand(0.5, 0.8))
			particle:SetStartAlpha(180)
			particle:SetEndAlpha(0)
			particle:SetStartSize(5)
			particle:SetEndSize(0)
			particle:SetGravity(vecGravity)
			particle:SetAirResistance(200)
			particle:SetColor(140, 240, 255)
		end
	end

	emitter:Finish()
end
