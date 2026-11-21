-- [攻击档案 adapter] 僵尸职业（gamemode/zombieclasses 的 CLASS.Attack）是攻击数据
--（近战伤害/攻速/吼叫等）的唯一声明处；本基座经 GetAttackProfile 解析持有者职业
-- 档案并把值投回遗留字段（外部按 inflictor.MeleeDamage / SlowDownScale 等读取的
-- 消费点不变）。未迁移爪武器走遗留字段兜底，行为完全不变。
AddCSLuaFile("sh_attackprofile.lua")
include("sh_attackprofile.lua")

SWEP.ZombieOnly = true
SWEP.IsMelee = true

SWEP.PrintName = ""..translate.Get("weapon_zs_zombie")

SWEP.ViewModel = Model("models/Weapons/v_zombiearms.mdl")
SWEP.WorldModel = ""

SWEP.MeleeDelay = 0.74
SWEP.MeleeReach = 48
SWEP.MeleeSize = 4.5 --1.5
SWEP.MeleeDamage = 24
SWEP.MeleeForceScale = 1
SWEP.MeleeDamageType = DMG_SLASH

SWEP.AlertDelay = 2.5

SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "none"
SWEP.Primary.Delay = 1.2

SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = true
SWEP.Secondary.Ammo = "none"

function SWEP:StopMoaningSound()
	local owner = self:GetOwner()
	owner:StopSound("NPC_BaseZombie.Moan1")
	owner:StopSound("NPC_BaseZombie.Moan2")
	owner:StopSound("NPC_BaseZombie.Moan3")
	owner:StopSound("NPC_BaseZombie.Moan4")
end

function SWEP:StartMoaningSound()
	self:GetOwner():EmitSound("NPC_BaseZombie.Moan"..math.random(4))
end

function SWEP:PlayHitSound()
	self:EmitSound("npc/zombie/claw_strike"..math.random(3)..".wav", nil, nil, nil, CHAN_AUTO)
end

function SWEP:PlayMissSound()
	self:EmitSound("npc/zombie/claw_miss"..math.random(2)..".wav", nil, nil, nil, CHAN_AUTO)
end

-- （PlayAttackSound 已并入下方 [吼叫样板 · 配置行为] 统一实现）

function SWEP:Initialize()
	self:HideWorldModel()
	self:GetAttackProfile() -- 尽早解析（持有者就绪后 Deploy/开火路径会再次按职业复解析）
end

-- ==== GetAttackProfile - 攻击档案 adapter（唯一数据源：持有者职业 CLASS.Attack） ====
-- [薄 adapter] 按职业表缓存解析一次；结果投回遗留字段（MeleeDamage / MeleeDamageVsProps /
-- MeleeForceScale / SlowDownScale / EnfeebleDurationMul / MeleeReach / MeleeSize），
-- 旧消费点（含 obj_player_extend_sv 的 inflictor.SlowDownScale 一类外部读取）保持有效。
-- 武器遗留字段是未迁移职业的兜底（ZSZombieAttack.Resolve 内部优先级）。
function SWEP:GetAttackProfile()
	local owner = self:GetOwner()
	local classtab = self.AttackFromClass and owner and owner.GetZombieClassTable and owner:GetZombieClassTable() or nil
	local key = classtab or false

	if self.m_tAttackProfileKey ~= key then
		self.m_tAttackProfileKey = key
		local prof = ZSZombieAttack.Resolve(classtab and classtab.Attack or nil, self)
		self.m_tAttackProfile = prof

		-- 投回遗留字段（nil 表示未声明，不覆写——如 SlowDownScale 的外部 or 1 缺省）
		if prof.damage ~= nil then self.MeleeDamage = prof.damage end
		if prof.damage_vs_props ~= nil then self.MeleeDamageVsProps = prof.damage_vs_props end
		if prof.force_scale ~= nil then self.MeleeForceScale = prof.force_scale end
		if prof.slow_down_scale ~= nil then self.SlowDownScale = prof.slow_down_scale end
		if prof.enfeeble_mul ~= nil then self.EnfeebleDurationMul = prof.enfeeble_mul end
		if prof.reach ~= nil then self.MeleeReach = prof.reach end
		if prof.size ~= nil then self.MeleeSize = prof.size end
	end

	return self.m_tAttackProfile
end

function SWEP:CheckIdleAnimation()
	if self.IdleAnimation and self.IdleAnimation <= CurTime() then
		self.IdleAnimation = nil
		self:SendWeaponAnim(ACT_VM_IDLE)
	end
end

function SWEP:CheckAttackAnimation()
	if self.NextAttackAnim and self.NextAttackAnim <= CurTime() then
		self.NextAttackAnim = nil
		self:SendAttackAnim()
	end
end

function SWEP:CheckMoaning()
	if self:IsMoaning() and self:GetOwner():Health() < self:GetMoanHealth() then
		self:SetNextSecondaryFire(CurTime() + 1)
		self:StopMoaning()
	end
end

function SWEP:CheckMeleeAttack()
	local swingend = self:GetSwingEndTime()
	if swingend == 0 or CurTime() < swingend then return end
	self:StopSwinging(0)

	self:Swung()
end

function SWEP:GetTracesNumPlayers(traces)
	local numplayers = 0

	local ent
	for _, trace in pairs(traces) do
		ent = trace.Entity
		if ent and ent:IsValidPlayer() then
			numplayers = numplayers + 1
		end
	end

	return numplayers
end

function SWEP:GetDamage(numplayers, basedamage)
	if self.Owner.m_Zombie_Damage1 then
		updmg = self.MeleeDamage * 1.07
		takedmg = updmg
	end

	basedamage = takedmg or self.MeleeDamage 

	
	if numplayers then
		return basedamage * math.Clamp(1.1 - numplayers * 0.1, 0.666, 1)
	end
	
	return basedamage
end

function SWEP:Swung()
	if not IsFirstTimePredicted() then return end

	local owner = self:GetOwner()

	local hit = false
	local traces = owner:CompensatedZombieMeleeTrace(self.MeleeReach, self.MeleeSize)
	local prehit = self.PreHit
	if prehit then
		local ins = true
		for _, tr in pairs(traces) do
			if tr.HitNonWorld then
				ins = false
				break
			end
		end
		if ins then
			local eyepos = owner:EyePos()
			if prehit.Entity:IsValid() and prehit.Entity:NearestPoint(eyepos):DistToSqr(eyepos) <= self.MeleeReach * self.MeleeReach then
				table.insert(traces, prehit)
			end
		end
		self.PreHit = nil
	end

	local damage = self:GetDamage(self:GetTracesNumPlayers(traces))
	local effectdata = EffectData()
	local ent

	for _, trace in ipairs(traces) do
		if trace.Hit then
			ent = trace.Entity

			hit = true

			if trace.HitWorld then
				self:MeleeHitWorld(trace)
			elseif ent and ent:IsValid() then
				self:MeleeHit(ent, trace, damage)
			end

			--if IsFirstTimePredicted() then
				effectdata:SetOrigin(trace.HitPos)
				effectdata:SetStart(trace.StartPos)
				effectdata:SetNormal(trace.HitNormal)
				util.Effect("RagdollImpact", effectdata)
				if not trace.HitSky then
					effectdata:SetSurfaceProp(trace.SurfaceProps)
					effectdata:SetDamageType(self.MeleeDamageType) --effectdata:SetDamageType(DMG_BULLET)
					effectdata:SetHitBox(trace.HitBox)
					effectdata:SetEntity(ent)
					util.Effect("Impact", effectdata)
				end
			--end
		end
	end

	--if IsFirstTimePredicted() then
		if hit then
			self:PlayHitSound()
		else
			self:PlayMissSound()
		end
	--end

	if self.FrozenWhileSwinging then
		owner:ResetSpeed()
	end
end

function SWEP:Think()
	self:CheckIdleAnimation()
	self:CheckAttackAnimation()
	self:CheckMoaning()
	self:CheckMeleeAttack()
end

function SWEP:MeleeHitWorld(trace)
end

function SWEP:MeleeHit(ent, trace, damage, forcescale)
	-- [对道具伤害] 职业档案显式声明 damage_vs_props 时，非玩家目标改用固定值
	--（旧版由爪武器 MeleeHit 覆写各自重演，已收敛为档案驱动）
	local prof = self:GetAttackProfile()
	if prof.props_explicit and not ent:IsPlayer() then
		damage = prof.damage_vs_props
	end
	if ent:IsPlayer() then
		self:MeleeHitPlayer(ent, trace, damage, forcescale)
	else
		self:MeleeHitEntity(ent, trace, damage, forcescale)
	end

	self:ApplyMeleeDamage(ent, trace, damage)
end

function SWEP:MeleeHitEntity(ent, trace, damage, forcescale)
	local phys = ent:GetPhysicsObject()
	if phys:IsValid() and phys:IsMoveable() then
		if trace.IsPreHit then
			phys:ApplyForceOffset(damage * 750 * (forcescale or self.MeleeForceScale) * self:GetOwner():GetAimVector(), (ent:NearestPoint(self:GetOwner():EyePos()) + ent:GetPos() * 5) / 6)
		else
			phys:ApplyForceOffset(damage * 750 * (forcescale or self.MeleeForceScale) * trace.Normal, (ent:NearestPoint(trace.StartPos) + ent:GetPos() * 2) / 3)
		end

		ent:SetPhysicsAttacker(self:GetOwner())
	end
end

function SWEP:MeleeHitPlayer(ent, trace, damage, forcescale)
	ent:ThrowFromPositionSetZ(self:GetOwner():GetPos(), damage * 2.5 * (forcescale or self.MeleeForceScale))
	ent:MeleeViewPunch(damage)
	local nearest = ent:NearestPoint(trace.StartPos)
	util.Blood(nearest, math.Rand(damage * 0.5, damage * 0.75), (nearest - trace.StartPos):GetNormalized(), math.Rand(damage * 5, damage * 10), true)
end

function SWEP:ApplyMeleeDamage(hitent, tr, damage)
	if not IsFirstTimePredicted() then return end

	local owner = self:GetOwner()

	local dmginfo = DamageInfo()
	dmginfo:SetDamagePosition(tr.HitPos)
	dmginfo:SetAttacker(owner)
	dmginfo:SetInflictor(self)
	dmginfo:SetDamageType(self.MeleeDamageType)
	dmginfo:SetDamage(damage)
	dmginfo:SetDamageForce(math.min(damage, 50) * 50 * owner:GetAimVector())

	local vel
	if hitent:IsPlayer() then
		if SERVER then
			hitent:SetLastHitGroup(tr.HitGroup)
			if tr.HitGroup == HITGROUP_HEAD then
				hitent:SetWasHitInHead()
			end

			if hitent:WouldDieFrom(damage, tr.HitPos) then
				dmginfo:SetDamageForce(math.min(damage, 50) * 400 * owner:GetAimVector())
			end
		end

		vel = hitent:GetVelocity()
	end

	hitent:DispatchTraceAttack(dmginfo, tr, owner:GetAimVector())

	-- No knockback vs. players
	if vel then
		hitent:SetLocalVelocity(vel)
	end

	--[[if hitent:IsPlayer() then
		local vel = hitent:GetVelocity()
		hitent:TakeSpecialDamage(damage, self.MeleeDamageType, self:GetOwner(), self, tr.HitPos)
		hitent:SetLocalVelocity(vel)
	else
		local dmgtype, owner, hitpos = self.MeleeDamageType, self:GetOwner(), tr.HitPos
		timer.Simple(0, function() -- Avoid prediction errors.
			if hitent:IsValid() and self:IsValid() and owner:IsValid() then
				hitent:TakeSpecialDamage(damage, dmgtype, owner, self, hitpos)
			end
		end)
	end]]
end

function SWEP:PrimaryAttack()
	if CurTime() < self:GetNextPrimaryFire() or IsValid(self:GetOwner().FeignDeath) then return end

	local owner = self:GetOwner()
	-- 完全冻结状态下无法攻击
	if owner:IsFrozenFull() then return end
	local armdelay = owner:GetMeleeSpeedMul()

	-- 攻速：职业档案 CLASS.Attack.delay（唯一数据源）；未声明走 Primary.Delay 旧字段
	self:GetAttackProfile()
	self:SetNextPrimaryFire(CurTime() + (self.m_tAttackProfile.delay or self.Primary.Delay) * armdelay)
	self:SetNextSecondaryFire(self:GetNextPrimaryFire() + 0.5)

	self:StartSwinging()
end

function SWEP:SecondaryAttack()
	if CurTime() < self:GetNextSecondaryFire() then return end
	self:SetNextSecondaryFire(CurTime() + self.AlertDelay)

	self:DoAlert()
end

-- [吼叫样板 · 配置行为] 换弹键复用基础吼叫（旧样板 = self.BaseClass.SecondaryAttack(self)：
-- 直调基础实现、绕过子类把 SecondaryAttack 覆写为职业技能的版本，如尸鬼投掷毒肉）
function SWEP:Reload()
	if not self.AlertOnReload then return end
	if CurTime() < self:GetNextSecondaryFire() then return end
	self:SetNextSecondaryFire(CurTime() + self.AlertDelay)

	self:DoAlert()
end

function SWEP:DoAlert()
	self:GetOwner():DoReloadEvent()

	if SERVER then
		local ent = self:GetOwner():CompensatedMeleeTrace(4096, 24).Entity
		if ent:IsValidPlayer() then
			self:PlayAlertSound()
		else
			self:PlayIdleSound()
		end
	end
end

-- [吼叫样板 · 配置行为] 发声参数由职业档案（CLASS.Attack.sounds）声明，
-- 未声明走原版僵尸吼叫默认；旧各爪武器复制的 Play*Sound 样板收敛于此
function SWEP:PlayAlertSound()
	local snd = self:GetAttackProfile().sounds.alert
	if snd then
		local path, level, pmin, pmax = ZSZombieAttack.SoundPitchRange(snd)
		self:GetOwner():EmitSound(path, level, math.Rand(pmin, pmax))
		return
	end
	self:GetOwner():EmitSound("npc/zombie/zombie_alert"..math.random(3)..".wav")
end

function SWEP:PlayIdleSound()
	local snd = self:GetAttackProfile().sounds.idle
	if snd then
		local path, level, pmin, pmax = ZSZombieAttack.SoundPitchRange(snd)
		self:GetOwner():EmitSound(path, level, math.Rand(pmin, pmax))
		return
	end
	self:GetOwner():EmitSound("npc/zombie/zombie_voice_idle"..math.random(14)..".wav")
end

function SWEP:PlayAttackSound()
	local snd = self:GetAttackProfile().sounds.attack
	if snd then
		local path, level, pmin, pmax = ZSZombieAttack.SoundPitchRange(snd)
		self:EmitSound(path, level, math.Rand(pmin, pmax))
		return
	end
	self:EmitSound("npc/zombie/zo_attack"..math.random(2)..".wav")
end


function SWEP:SendAttackAnim()
	local owner = self:GetOwner()
	local armdelay = self.MeleeAnimationMul

	if self.SwapAnims then
		self:SendWeaponAnim(ACT_VM_HITCENTER)
	else
		self:SendWeaponAnim(ACT_VM_SECONDARYATTACK)
	end
	self.SwapAnims = not self.SwapAnims
	if self.SwingAnimSpeed then
		owner:GetViewModel():SetPlaybackRate(self.SwingAnimSpeed * armdelay)
	else
		owner:GetViewModel():SetPlaybackRate(1 * armdelay)
	end
end

function SWEP:DoSwingEvent()
	self:GetOwner():DoZombieEvent()
end

function SWEP:StartSwinging()
	if not IsFirstTimePredicted() then return end

	local owner = self:GetOwner()
	local armdelay = owner:GetMeleeSpeedMul()

	self.MeleeAnimationMul = 1 / armdelay
	if self.MeleeAnimationDelay then
		self.NextAttackAnim = CurTime() + self.MeleeAnimationDelay * armdelay
	else
		self:SendAttackAnim()
	end

	self:DoSwingEvent()

	self:PlayAttackSound()

	self:StopMoaning()

	if self.FrozenWhileSwinging then
		self:GetOwner():SetSpeed(1)
	end

	if self.MeleeDelay > 0 then
		self:SetSwingEndTime(CurTime() + self.MeleeDelay * armdelay)

		local trace = owner:CompensatedMeleeTrace(self.MeleeReach, self.MeleeSize)
		if trace.HitNonWorld and not trace.Entity:IsPlayer() then
			trace.IsPreHit = true
			self.PreHit = trace
		end

		self.IdleAnimation = CurTime() + (self:SequenceDuration() + (self.MeleeAnimationDelay or 0)) * armdelay
	else
		self:Swung()
	end
end

function SWEP:StopSwinging()
	self:SetSwingEndTime(0)
end

function SWEP:KnockedDown(status, exists)
	self:StopSwinging()
end



--[[
function SWEP:StartMoaning()
	if self:IsMoaning() or IsValid(self:GetOwner().Revive) or IsValid(self:GetOwner().FeignDeath) then return end
	self:SetMoaning(true)

	self:SetMoanHealth(self:GetOwner():Health())

	self:StartMoaningSound()
end
]]
function SWEP:StopMoaning()
	if not self:IsMoaning() then return end
	if not self.Owner.m_Zombie_MoanGuard then
		self:SetMoaning(false)
		self.Owner:ResetSpeed()
		self:StopMoaningSound()
	end
end

function SWEP:StartMoaning()
	if not self.Owner.m_Zombie_Moan then return end
	if self:IsMoaning() or IsValid(self:GetOwner().Revive) or IsValid(self:GetOwner().FeignDeath) then return end
	self:SetMoaning(true)

	self:SetMoanHealth(self.Owner:Health())
	self.Owner:SetWalkSpeed( self.Owner:GetMaxSpeed() * 1.6 )

	self:StartMoaningSound()
end

function SWEP:Deploy()
	self.IdleAnimation = CurTime() + self:SequenceDuration()

	if self.DelayWhenDeployed and self.Primary.Delay > 0 then
		self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
		self:SetNextSecondaryFire(self:GetNextPrimaryFire() + 0.5)
	end

	return true
end

function SWEP:OnRemove()
	if IsValid(self:GetOwner()) then
		self:StopMoaning()
	end
end
SWEP.Holster = SWEP.OnRemove

function SWEP:SetMoaning(moaning)
	self:SetDTBool(0, moaning)
end

function SWEP:GetMoaning()
	return self:GetDTBool(0)
end
SWEP.IsMoaning = SWEP.GetMoaning

function SWEP:SetMoanHealth(health)
	self:SetDTInt(0, health)
end

function SWEP:GetMoanHealth()
	return self:GetDTInt(0)
end

function SWEP:SetSwingEndTime(time)
	self:SetDTFloat(0, time)
end

function SWEP:GetSwingEndTime()
	return self:GetDTFloat(0)
end

function SWEP:IsSwinging()
	return self:GetSwingEndTime() > 0
end
SWEP.IsAttacking = SWEP.IsSwinging
