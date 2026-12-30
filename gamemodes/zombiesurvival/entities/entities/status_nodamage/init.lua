-- ============================================================================
-- status_nodamage/init.lua - 次数无敌状态（服务器）
-- 负责：管理格挡次数与持续时间；受击时伤害归零并消耗 1 次，次数归零即移除
--       内置 0.1s 同帧保护窗口，避免单发霰弹多弹丸瞬间清空全部次数
-- ============================================================================
INC_SERVER()

ENT.HitSound = "zombiesurvival/invincible_block.ogg"
ENT.HitGraceTime = 0.1
ENT.NextConsume = 0

-- ==== SetDie - 设置结束时间：0 立即结束，-1 永久，正数设定剩余时长 ====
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

-- ==== AddCharges - 增减格挡次数（归零时自动移除状态） ====
function ENT:AddCharges(delta)
	local nextCharges = math.max(0, self:GetCharges() + delta)
	self:SetCharges(nextCharges)
	if nextCharges <= 0 then
		self:Remove()
	end
end

-- ==== EntityTakeDamage - 拦截伤害：归零并消耗格挡次数 ====
function ENT:EntityTakeDamage(ent, dmginfo)
	local owner = self:GetOwner()
	if ent ~= owner or not IsValid(owner) then return end
	if dmginfo:GetDamage() <= 0 then return end

	dmginfo:SetDamage(0)
	dmginfo:ScaleDamage(0)
	dmginfo:SetDamageForce(vector_origin)

	local now = CurTime()
	-- 短暂保护窗口内仍免伤，但不重复扣减次数
	if now < (self.NextConsume or 0) then
		return true
	end

	self.NextConsume = now + self.HitGraceTime
	owner:EmitSound(self.HitSound, 75, 100, 1, CHAN_AUTO)

	self:AddCharges(-1)
	return true
end
