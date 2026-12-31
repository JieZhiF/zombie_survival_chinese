-- ============================================================================
-- status_deathpull/init.lua - 死神牵引状态（服务器）
-- ============================================================================

INC_SERVER()

function ENT:SetDie(fTime)
	if fTime == 0 or not fTime then
		self.DieTime = 0
	elseif fTime == -1 then
		self.DieTime = 999999999
		self:SetDuration(-1)
	else
		self.DieTime = CurTime() + fTime
		self:SetDuration(fTime)
	end
end

function ENT:Think()
	self.BaseClass.Think(self)

	local owner = self:GetOwner()
	if not (owner:IsValid() and owner:Alive()) then
		self:Remove()
	end
end
