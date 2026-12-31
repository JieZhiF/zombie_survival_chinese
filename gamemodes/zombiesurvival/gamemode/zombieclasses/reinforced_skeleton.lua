-- ============================================================================
-- 强化骷髅 (Reinforced Skeleton) — 隐藏召唤职业
-- 继承自骷髅游荡者。玩家职业，R 键格挡；死神现在用 prop_deathguard 召唤士兵，
-- 本职业仍保留给旧巢穴/调试重生。
-- ============================================================================

-- 继承骷髅游荡者的基础属性
CLASS.Base = "skeletal_shambler"

-- 职业显示名称
CLASS.Name = "Reinforced Skeleton"
-- 翻译键名
CLASS.TranslationName = "class_reinforced_skeleton"
-- 描述文本键名
CLASS.Description = "description_reinforced_skeleton"
-- 控制帮助文本键名
CLASS.Help = "controls_reinforced_skeleton"

-- 隐藏（只能由死神召唤，不可直接选择）
CLASS.Hidden = true
-- 初始解锁（重生逻辑需要）
CLASS.Unlocked = true
-- 出场波次
CLASS.Wave = 0

-- 生命值（强化）
CLASS.Health = 600
-- 移动速度（强化）
CLASS.Speed = 170

-- 击杀得分（按强化后血量计算）
CLASS.Points = CLASS.Health / GM.SkeletonPointRatio

-- 专用武器：R 格挡，不再沿用普通骷髅的 R 近战
CLASS.SWEP = "weapon_zs_reinforcedskeleton"

-- 格挡期间受到的伤害倍率：0.3 = 降低 70%
CLASS.BlockDamageMul = 0.3

if SERVER then
	-- 先结算格挡减伤，再走基类的骨骼减伤与二次复活
	function CLASS:ProcessDamage(pl, dmginfo)
		local wep = pl:GetActiveWeapon()
		if IsValid(wep) and wep.IsBlocking and wep:IsBlocking() then
			dmginfo:SetDamage(dmginfo:GetDamage() * self.BlockDamageMul)
			if IsFirstTimePredicted() then
				pl:EmitSound("physics/wood/wood_plank_impact_hard" .. math.random(1, 3) .. ".wav", 74, math.random(90, 105))
				local effectdata = EffectData()
				effectdata:SetOrigin(dmginfo:GetDamagePosition())
				effectdata:SetNormal(pl:GetForward())
				util.Effect("StunstickImpact", effectdata, true, true)
			end
		end

		return self.BaseClass.ProcessDamage(self, pl, dmginfo)
	end
end

if not CLIENT then
	return
end

-- 第三人称：格挡时抬起左臂，做出举盾姿势
function CLASS:BuildBonePositions(pl)
	local wep = pl:GetActiveWeapon()
	local blocking = IsValid(wep) and wep.IsBlocking and wep:IsBlocking()
	local upper = pl:LookupBone("ValveBiped.Bip01_L_UpperArm")
	local forearm = pl:LookupBone("ValveBiped.Bip01_L_Forearm")
	local hand = pl:LookupBone("ValveBiped.Bip01_L_Hand")
	if upper then
		pl:ManipulateBoneAngles(upper, blocking and Angle(-35, -20, 40) or angle_zero)
	end
	if forearm then
		pl:ManipulateBoneAngles(forearm, blocking and Angle(0, -25, 15) or angle_zero)
	end
	if hand then
		pl:ManipulateBoneAngles(hand, blocking and Angle(10, 0, 20) or angle_zero)
	end
end
