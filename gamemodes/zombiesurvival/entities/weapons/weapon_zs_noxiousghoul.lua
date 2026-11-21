-- ============================================================================
-- weapon_zs_noxiousghoul.lua - 剧毒食尸鬼（Noxious Ghoul）
-- 负责：近战伤害转化为毒性伤害并附加"虚弱"状态；右键向准星周围扇形喷吐
--       一排毒肉弹体（普毒/剧毒交替）；客户端视模型呈紫红色僵尸皮肤
-- ============================================================================
AddCSLuaFile()

-- 武器显示名称（本地化）
SWEP.PrintName = ""..translate.Get("weapon_zs_noxiousghoul")

-- 继承通用僵尸近战武器基底
SWEP.Base = "weapon_zs_zombie"

-- [攻击档案 adapter · 工单 22] 攻击数据（近战伤害/攻速/吼叫）唯一声明处是职业
-- gamemode/zombieclasses/noxious_ghoul.lua 的 CLASS.Attack；本武器只解析档案（薄 adapter）。
-- 旧数据块与 MeleeHit/Reload/Play*Sound 样板已移入职业档案 + 基础武器配置行为
SWEP.AttackFromClass = true
SWEP.AlertOnReload = true -- 换弹键触发吼叫（基础武器配置行为）

-- ==== ApplyMeleeDamage - 伤害结算：转换为毒性伤害，命中玩家附加虚弱状态 ====
function SWEP:ApplyMeleeDamage(ent, trace, damage)
	-- 所有近战伤害均以毒性伤害结算（无视护甲等减免）
	ent:PoisonDamage(damage, self:GetOwner(), self, trace.HitPos)
	if SERVER and ent:IsPlayer() then
		-- 附加虚弱状态，时长随伤害缩放
		local gt = ent:GiveStatus("enfeeble", damage * self.EnfeebleDurationMul)
		if gt and gt:IsValid() then
			-- 记录虚弱来源
			gt.Applier = self:GetOwner()
		end
	end
end

-- （对道具伤害 → CLASS.Attack.damage_vs_props 由基础 MeleeHit 档案驱动；
--   换弹吼叫 → SWEP.AlertOnReload；Play*Sound 样板 → CLASS.Attack.sounds，均已收敛）

-- 喷吐的扇形散布模式（水平偏移角 + 垂直偏移角，从中心向两侧展开）
local PoisonPattern = {
	{-0.66, 0},
	{-0.33, 0},
	{0, 0},
	{0, 1},
	{0, -1},
	{0.33, 0},
	{0.66, 0},
}

-- ==== DoFleshThrow - 执行扇面喷吐：沿每个散布方向投出毒肉弹体 ====
local function DoFleshThrow(owner, self)
	local startpos = owner:GetShootPos()
	local aimang = owner:EyeAngles()
	local ang

	for k, spr in pairs(PoisonPattern) do
		if k ~= "BaseClass" then
			-- 在瞄准方向上叠加水平/垂直散布角度
			ang = Angle(aimang.p, aimang.y, aimang.r)
			ang:RotateAroundAxis(ang:Up(), spr[1] * 12.5)
			ang:RotateAroundAxis(ang:Right(), spr[2] * 5)
			local heading = ang:Forward()

			-- 第 1/4/7 号投掷"剧毒肉块"，其余投掷"普毒肉块"
			local ent = ents.Create(k % 3 == 1 and "projectile_ghoulfleshno" or "projectile_poisonflesh")
			if ent:IsValid() then
				-- 在枪口前方生成并绑定所有者
				ent:SetPos(startpos + heading * 8)
				ent:SetOwner(owner)
				ent:Spawn()

				-- 沿散布方向抛出
				local phys = ent:GetPhysicsObject()
				if phys:IsValid() then
					phys:SetVelocityInstantaneous(heading * 400)
				end
			end
		end
	end

	-- 血肉迸裂声
	owner:EmitSound(string.format("physics/body/body_medium_break%d.wav", math.random(2, 4)), 72, math.Rand(105, 115))
end


-- ==== SecondaryAttack - 右键技能：扇形喷吐毒肉（冷却 3 秒，0.7 秒后服务器端投掷） ====
function SWEP:SecondaryAttack()
	local owner = self:GetOwner()
	-- 冷却未到或处于假死状态：不可使用
	if CurTime() < self:GetNextPrimaryFire() or CurTime() < self:GetNextSecondaryFire() or IsValid(owner.FeignDeath) then return end

	-- 进入 3 秒喷吐冷却
	self:SetNextSecondaryFire(CurTime() + 3)
	self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)

	-- 触发僵尸事件、播放扑击与血肉声、播放命中动画并记录闲置动画时间
	self:GetOwner():DoZombieEvent()
	self:EmitSound("npc/fast_zombie/leap1.wav", 74, math.Rand(110, 130))
	self:EmitSound(string.format("physics/body/body_medium_break%d.wav", math.random(2, 4)), 72, math.Rand(85, 95))
	self:SendWeaponAnim(ACT_VM_HITCENTER)
	self.IdleAnimation = CurTime() + self:SequenceDuration()

	if SERVER then
		-- 延迟 0.7 秒执行实际投掷（配合动画前摇）
		timer.Simple(0.7, function() DoFleshThrow(owner, self) end)
	end
end

-- 以下仅为客户端内容，服务器端到此结束
if not CLIENT then return end

-- ==== ViewModelDrawn - 视模型绘制后恢复默认材质与颜色 ====
function SWEP:ViewModelDrawn()
	render.ModelMaterialOverride(0)
	render.SetColorModulation(1, 1, 1)
end

-- 僵尸手臂皮肤材质
local matSheet = Material("models/weapons/v_zombiearms/ghoulsheet")
-- ==== PreDrawViewModel - 绘制视模型前覆盖为僵尸皮肤并染成紫红色 ====
function SWEP:PreDrawViewModel(vm)
	render.ModelMaterialOverride(matSheet)
	render.SetColorModulation(0.9, 0.55, 0.9)
end
