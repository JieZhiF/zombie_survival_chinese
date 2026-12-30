-- init.lua (服务器端)
INC_SERVER()

function ENT:SetDie(fTime)
	if fTime == 0 or not fTime then
		self.DieTime = 0
		self:SetDuration(0)
	elseif fTime == -1 then
		self.DieTime = 999999999
		self:SetDuration(-1)
	else
		self.DieTime = CurTime() + fTime
		self:SetDuration(fTime)
	end
end
