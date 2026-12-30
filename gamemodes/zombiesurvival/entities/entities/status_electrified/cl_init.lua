-- ============================================================================
-- status_electrified/cl_init.lua - 感电状态（客户端）
-- 负责：每 0.25 秒在拥有者身上生成蓝白色短电弧粒子标识感电中
-- ============================================================================
INC_CLIENT()

ENT.NextEmit = 0

-- ==== Draw - 感电特效：蓝白色电弧粒子 ====
function ENT:Draw()
	local owner = self:GetOwner()
	if not IsValid(owner) or not owner:Alive() or (owner == MySelf and not owner:ShouldDrawLocalPlayer()) then return end
	local zct = owner:GetZombieClassTable()
	if zct and zct.IgnoreTargetAssist then return end
	if owner.SpawnProtection then return end

	local now = CurTime()
	if now < self.NextEmit then return end
	self.NextEmit = now + 0.25

	local pos = owner:WorldSpaceCenter()
	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(16, 24)

	for i = 1, 2 do
		local particle = emitter:Add("trails/electric", pos + VectorRand() * 10)
		if particle then
			particle:SetDieTime(0.12)
			particle:SetStartAlpha(230)
			particle:SetEndAlpha(0)
			particle:SetStartSize(2)
			particle:SetEndSize(0)
			particle:SetVelocity(VectorRand() * 8)
			particle:SetAirResistance(300)
			particle:SetStartLength(10)
			particle:SetEndLength(12)
			particle:SetColor(120, 210, 255)
		end
	end

	emitter:Finish()
end
