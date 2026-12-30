-- ============================================================================
-- status_invincible/init.lua - 无敌状态（服务器）
-- 负责：管理持续时间；拥有者被击中时将伤害归零并播放闪避音效（带节流）
-- ============================================================================
INC_SERVER()

ENT.ApplySound = "zombiesurvival/invincible_on.ogg"
ENT.HitSound = "zombiesurvival/invincible_block.ogg"
ENT.HitSoundCooldown = 0.15
ENT.NextHitSound = 0

-- ==== PlayerSet - 获得无敌时记录开始时间并播放激活音效 ====
function ENT:PlayerSet(pPlayer, bExists)
	self:SetStartTime(CurTime())
	if not bExists and IsValid(pPlayer) then
		pPlayer:EmitSound(self.ApplySound, 75, 100, 1, CHAN_AUTO)
	end
end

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

-- ==== EntityTakeDamage - 拦截伤害：伤害归零并播放音效 ====
function ENT:EntityTakeDamage(ent, dmginfo)
	local owner = self:GetOwner()
	if ent ~= owner or not IsValid(owner) then return end
	if dmginfo:GetDamage() <= 0 then return end

	dmginfo:SetDamage(0)
	dmginfo:ScaleDamage(0)
	dmginfo:SetDamageForce(vector_origin)

	local now = CurTime()
	if now >= (self.NextHitSound or 0) then
		self.NextHitSound = now + self.HitSoundCooldown
		owner:EmitSound(self.HitSound, 75, 100, 1, CHAN_AUTO)
	end

	return true
end
