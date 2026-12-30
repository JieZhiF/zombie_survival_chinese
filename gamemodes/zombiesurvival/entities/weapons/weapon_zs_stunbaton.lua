-- ============================================================================
-- weapon_zs_stunbaton.lua - 电击棒（人类近战武器）
-- 负责：定义电击棒的近战伤害、挥击动画与腿部减速效果
-- ============================================================================
AddCSLuaFile()
DEFINE_BASECLASS("weapon_zs_basemelee")

-- 武器名称与描述（从翻译表读取）
SWEP.PrintName = ""..translate.Get("weapon_zs_stunbaton")
SWEP.Description = ""..translate.Get("weapon_zs_stunbaton_description")

if CLIENT then
	-- 第一人称视野大小
	SWEP.ViewModelFOV = 50

	local matStunGlow = Material("sprites/light_glow02_add")
	local colGlow = Color(110, 185, 255, 190)
	local colFlash = Color(210, 240, 255, 240)
	local colSpark = Color(220, 245, 255, 220)
	local sparkAttachments = {
		"spark1a", "spark2a", "spark3a", "spark4a", "spark5a", "spark6a",
		"spark7a", "spark8a", "spark9a", "spark10a", "spark11a",
	}

	-- 绘制警棍电弧辉光与随机电火花（兼容 c_stunstick 与 w_stunbaton 挂载点）
	local function DrawStunGlow(self, ent, baseSize, flashBoost)
		if not IsValid(ent) then return end

		local curtime = CurTime()
		local isSwinging = self:IsSwinging()
		local flash = math.Clamp(((self.m_StunFlash or 0) - curtime) / 0.15, 0, 1) * flashBoost
		local pulse = 0.85 + 0.15 * math.sin(curtime * 18)

		render.SetMaterial(matStunGlow)

		local rearId = ent:LookupAttachment("sparkrear")
		if rearId and rearId > 0 then
			local att = ent:GetAttachment(rearId)
			if att then
				local glowSize = (baseSize * (isSwinging and 1.35 or 1.0) + flash * baseSize) * pulse
				colGlow.a = math.min(255, math.floor((isSwinging and 220 or 160) + flash * 80))
				render.DrawSprite(att.Pos, glowSize, glowSize, colGlow)

				if flash > 0.05 then
					local coreSize = glowSize * 0.6
					colFlash.a = math.floor(flash * 255)
					render.DrawSprite(att.Pos, coreSize, coreSize, colFlash)
				end
			end
		end

		-- 随机跳动的 HL2 警棍电火花（挥击/命中时更密集）
		local chance = isSwinging and 0.45 or (flash > 0.05 and 0.65 or 0.15)
		if math.Rand(0, 1) < chance then
			local attName = sparkAttachments[math.random(#sparkAttachments)]
			local sid = ent:LookupAttachment(attName)
			if sid and sid > 0 then
				local satt = ent:GetAttachment(sid)
				if satt then
					local sparkSize = math.Rand(baseSize * 0.25, baseSize * 0.65)
					colSpark.a = math.random(170, 255)
					render.DrawSprite(satt.Pos, sparkSize, sparkSize, colSpark)
				end
			end
		end
	end

	function SWEP:PostDrawViewModel(vm)
		BaseClass.PostDrawViewModel(self, vm)
		DrawStunGlow(self, vm, 12, 0.9)
	end

	function SWEP:DrawWorldModel()
		local owner = self:GetOwner()
		if owner:IsValid() and (owner.ShadowMan or owner.SpawnProtection) then return end

		BaseClass.DrawWorldModel(self)
		DrawStunGlow(self, self, 16, 1.0)
	end
end

-- 基于近战武器母本
SWEP.Base = "weapon_zs_basemelee"

-- 视图模型与第三人称模型（借用警棍模型）
SWEP.ViewModel = "models/weapons/c_stunstick.mdl"
SWEP.WorldModel = "models/weapons/w_stunbaton.mdl"
SWEP.UseHands = true

-- 持握姿势
SWEP.HoldType = "melee"

-- 近战伤害、腿部伤害与攻击距离/判定半径
SWEP.MeleeDamage = 64
SWEP.LegDamage = 20
SWEP.MeleeRange = 49
SWEP.MeleeSize = 1.5
-- 攻击间隔
SWEP.Primary.Delay = 0.9

-- 挥击动画参数：时长、旋转、偏移与持握姿势
SWEP.SwingTime = 0.25
SWEP.SwingRotation = Angle(60, 0, 0)
SWEP.SwingOffset = Vector(0, -50, 0)
SWEP.SwingHoldType = "grenade"

-- 脉冲打击得分倍率
SWEP.PointsMultiplier = GAMEMODE.PulsePointsMultiplier

-- 允许强化
SWEP.AllowQualityWeapons = true

-- 格挡姿势的位置与角度
SWEP.BlockPos = Vector(-12.19, -8.29, 2.319)
SWEP.BlockAng = Angle(10.732, -4.687, -46.086)

-- 格挡伤害减免（默认值/当前值）
SWEP.DefendingDamageBlockedDefault = 1.5
SWEP.DefendingDamageBlocked = 1.5

-- 附加武器修正：攻击间隔 -0.09 秒、腿部伤害 +2
GAMEMODE:AttachWeaponModifier(SWEP, WEAPON_MODIFIER_FIRE_DELAY, -0.09)
GAMEMODE:AttachWeaponModifier(SWEP, WEAPON_MODIFIER_LEG_DAMAGE, 2)

-- ==== Deploy - 拔出警棍时播放 HL2 通电激活音效 ====
function SWEP:Deploy()
	if SERVER or IsFirstTimePredicted() then
		self:EmitSound("Weapon_StunStick.Activate")
	end

	return BaseClass.Deploy(self)
end

-- ==== PlaySwingSound - 播放挥击音效 ====
function SWEP:PlaySwingSound()
	self:EmitSound("Weapon_StunStick.Swing")
end

-- ==== PlayHitSound - 播放击中世界的音效 ====
function SWEP:PlayHitSound()
	self:EmitSound("Weapon_StunStick.Melee_HitWorld")
end

-- ==== PlayHitFleshSound - 播放击中血肉的音效 ====
function SWEP:PlayHitFleshSound()
	self:EmitSound("Weapon_StunStick.Melee_Hit")
end

-- ==== OnMeleeHit - 近战命中：触发 HL2 StunstickImpact 电弧火花，并对玩家目标附加腿部减速 ====
function SWEP:OnMeleeHit(hitent, hitflesh, tr)
	if IsFirstTimePredicted() and tr and tr.HitPos then
		if CLIENT then
			self.m_StunFlash = CurTime() + 0.15
		end

		local ed = EffectData()
		ed:SetOrigin(tr.HitPos)
		ed:SetNormal(tr.HitNormal or Vector(0, 0, 1))
		ed:SetMagnitude(hitflesh and 2 or 1)
		ed:SetScale(hitflesh and 1.2 or 1)
		util.Effect("StunstickImpact", ed)
	end

	if hitent:IsValid() and hitent:IsPlayer() then
		hitent:AddLegDamageExt(self.LegDamage, self:GetOwner(), self, SLOWTYPE_PULSE)
	end
end
