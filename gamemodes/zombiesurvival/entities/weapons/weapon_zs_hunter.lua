-- ============================================================================
-- weapon_zs_hunter.lua - 猎手狙击步枪
-- 负责：单发高伤害狙击步枪，开镜瞄准后精度极高；改造分支为双发弹匣+击杀爆炸
-- ============================================================================
AddCSLuaFile()

-- 武器显示名称与描述（本地化键）
SWEP.PrintName = ""..translate.Get("weapon_zs_hunter")
SWEP.Description = ""..translate.Get("weapon_zs_hunter_description")

-- 栏位内排序位置
SWEP.SlotPos = 0

if CLIENT then
	-- 武器栏位（步枪栏）
	SWEP.Slot = GAMEMODE:GetWeaponSlot("WeaponSelectSlotRifles")
	-- 武器类型与栏位分组（步枪）
	SWEP.WeaponType = "rifle"	
	SWEP.SlotGroup = WEPSELECT_RIFLE
	-- 第一人称视角设置
	SWEP.ViewModelFlip = false
	SWEP.ViewModelFOV = 65

	-- 3D HUD 绘制参数（在 AWM 骨上绘制弹药信息）
	SWEP.HUD3DBone = "v_weapon.awm_parent"
	SWEP.HUD3DPos = Vector(-1.25, -3.5, -16)
	SWEP.HUD3DAng = Angle(0, 0, 0)
	SWEP.HUD3DScale = 0.02
end

-- 注册自定义开火音效（基于 AWP 射击音，高音调起止）
sound.Add(
{
	name = "Weapon_Hunter.Single",
	channel = CHAN_WEAPON,
	volume = 1.0,
	soundlevel = 100,
	pitchstart = 134,
	pitchend = 10,
	sound = "weapons/awp/awp1.wav"
})

-- 继承基础武器类
SWEP.Base = "weapon_zs_base"

-- 持握姿势：AR2（步枪）
SWEP.HoldType = "ar2"

-- 第一人称/世界模型（AWP 狙击枪）
SWEP.ViewModel = "models/weapons/cstrike/c_snip_awp.mdl"

-- ==== 瞄准镜配置（重构：基座统一实现） ====
SWEP.Scoped = true
SWEP.IronsightsMultiplier = 0.5 --【经典狙击合法例外 · 原版遮罩手感】完全瞄准时的主视角 FOV 倍率（原版 2× 深缩放）；仅限 Scoped 狙击镜武器保留（AGENTS.md ADS / 狙击镜 节）
SWEP.WorldModel = "models/weapons/w_snip_awp.mdl"
-- 使用 C 模型手部
SWEP.UseHands = true

-- 换弹音效与开火音效
SWEP.ReloadSound = Sound("Weapon_AWP.ClipOut")
SWEP.Primary.Sound = Sound("Weapon_Hunter.Single")
-- 单发伤害、子弹数、攻击延迟
SWEP.Primary.Damage = 222
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 1.5
-- 换弹延迟等于攻击延迟
SWEP.ReloadDelay = SWEP.Primary.Delay

-- 弹匣容量1发、非全自动、使用357弹药、默认15发备弹
SWEP.Primary.ClipSize = 1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = "357"
SWEP.Primary.DefaultClip = 15

-- 开火与换弹手势动画
SWEP.Primary.Gesture = ACT_HL2MP_GESTURE_RANGE_ATTACK_CROSSBOW
SWEP.ReloadGesture = ACT_HL2MP_GESTURE_RELOAD_SHOTGUN

-- 准星扩散：最大扩散较大，最小扩散为0（开镜时完全精准）
SWEP.ConeMax = 2
SWEP.ConeMin = 0

-- [机瞄配置 · ARC9 形式] Pos/Ang=开镜贴瞄偏移，Magnification=开镜主视角变焦倍率
--（FOV÷值；Scoped 武器由 IronsightsMultiplier 决定经典深缩放），
-- ViewModelFOV=开镜时视模型 FOV 平滑过渡目标
SWEP.IronSights = {
	Pos = Vector(-7.435, -8.89, 2.326),
	Ang = Angle(0, 0, 0),
	Magnification = 1.15,
	ViewModelFOV = 60,
}

-- 持有时的移动速度（较慢）
SWEP.WalkSpeed = SPEED_SLOWER
-- 标记为狙击步枪（影响机瞄逻辑）
SWEP.SniperRifle = true
-- 武器等级
SWEP.Tier = 3
SWEP.AimDownSightsTime = 0.47
-- 弹道曳光弹类型（大型狙击曳光）
SWEP.TracerName = "tracer_sniper_big"

-- ============================================================================
-- [ARC9 移植配置 · hunter 为栓动狙击标杆]
-- 双轨后坐力：实际轨（弹道）+ 视觉轨（镜头/枪模弹簧），语义同 akbar 复制区注释；
-- 狙击定位差异：CamRecoilADSMult 收敛到 1（开镜打枪镜头不乱跳，画面稳定优先），
-- 枪模弹簧仅保留轻微抽动——PVP 狙击的开火观感集中在枪口与后坐位移
-- ============================================================================

-- [动画框架接入] 单发栓动狙击：无专用 fire 序列，走扩展 Activity
SWEP.Animations = {
	fire = { Activity = ACT_VM_PRIMARYATTACK },
}
-- 完全开镜不播关键帧，纯弹簧承担开火表现（狙击镜内开火抖动最小的形态）
SWEP.CustomSightsAttackAnim = true
SWEP.SubtleVisualRecoil = false -- 微抖层关闭：开镜后的深 FOV 缩放会把微抖放大到刺眼

-- [实际轨 · 弹道] 单发重狙击：首发重踢、无连射热度堆积
SWEP.Recoil_Enabled = true
SWEP.RecoilUp = 2.4          -- 单发垂直踢枪（度），AWP 量级
SWEP.RecoilSide = 0.4        -- 单发水平踢枪（度）
SWEP.RecoilRandomUp = 0.3
SWEP.RecoilRandomSide = 0.5
SWEP.RecoilAutoControl = 1.4 -- 单发武器回正要快，快速补枪准星归位
SWEP.RecoilAutoControlTime = 0.2
SWEP.RecoilPerShot = 2       -- 单发热度即高（首发热度倍率仅作用于第 1 发）
SWEP.RecoilMax = 3
SWEP.RecoilModifierCap = 1.1
SWEP.RecoilMaxTotalUp = 6    -- 单发上限即总上限
SWEP.RecoilFirstShotMult = 1.0
SWEP.RecoilPatternDrift = 0.4
SWEP.RecoilAccumScale = 1
SWEP.RecoilRiseSpeed = 25
SWEP.RecoilTimeStep = 0.02

-- [视觉轨 · 镜头] 单发清晰一击：FOV 冲击为主，角度弹跳收敛
SWEP.CamRecoilUp = 0.12
SWEP.CamRecoilSide = 0.04
SWEP.CamRecoilRoll = 0.05
SWEP.CamRecoilFOV = 2.2
SWEP.CamRecoilFOVStiffness = 200
SWEP.CamRecoilFOVDamping = 12
SWEP.CamRecoilADSMult = 1.0  -- 开镜打枪镜头稳定（只作用于主视角，不牵动枪模）

-- [视觉轨 · 枪模弹簧] 轻微抽动 + 后坐位移（作者量纲：填入值 = 内部 ×10）
SWEP.UseVisualRecoil = true
SWEP.VisualRecoilPunch = 1.2 -- 沿视轴短促抽动
SWEP.VisualRecoilBack = 2.2  -- 朝射手后坐位移
SWEP.VisualRecoilBackRandom = 0.3
SWEP.VisualRecoilUp = 0      -- 垂直不抬（栓动狙击上跳交给镜头层）
SWEP.VisualRecoilRoll = 0
SWEP.VisualRecoilStiffness = 200
SWEP.VisualRecoilDamping = 20
SWEP.VisualRecoilCenter = Vector(0, 0, 0)
SWEP.VisualRecoilYawFollow = 0

-- [状态倍率] 站立/移动/空中（狙击武器移动惩罚感）
SWEP.RecoilMultSights = 0.5
SWEP.RecoilMultCrouch = 0.75
SWEP.RecoilMultMidAir = 2.0
SWEP.RecoilMultMove = 1.3

-- [摇摆 · ARC9 DarsuBob / 鼠标惯性] 狙击枪重、摆动慢（参考 cl_sway.lua 头部调法）
SWEP.MouseSway = true
SWEP.MouseSwayMult = 0.7     -- 长枪管惯性更大、响应更钝
SWEP.BobWalkMult = 0.7
SWEP.BobSprintMult = 0.6
-- SWEP.BobSettingsMove = {0.7, 0.3, 0.9, 0.65, 1.8, 0.8} -- 逐枪微调位（默认 ARC9 标准值）

-- [TPIK · 第三人称] 默认 bonemerge 镜像路径开箱即用，无需声明；
-- 仅当第三人称持枪观感需要手工校准时才解除下行注释改走手动锚定（见 cl_tpik.lua 头）
-- SWEP.WorldModelOffset = {
-- 	Pos = Vector(-5.5, 3, -6), Ang = Angle(0, 0, 180),
-- 	TPIKPos = Vector(-8, 2, -5), TPIKAng = Angle(-12, 0, 180),
-- 	TPIKPosSightOffset = Vector(-1, 3, -2),
-- }

-- 武器修饰符：换弹速度+0.1
GAMEMODE:AttachWeaponModifier(SWEP, WEAPON_MODIFIER_RELOAD_SPEED, 0.1)

-- 改造分支1：双发弹匣+击杀爆炸
GAMEMODE:AddNewRemantleBranch(SWEP, 1, ""..translate.Get("weapon_zs_hunter_r1"), ""..translate.Get("weapon_zs_hunter_r1_description"), function(wept)
	-- 弹匣容量改为2发
	wept.Primary.ClipSize = 2
	-- 每次射击需要2发弹药
	wept.RequiredClip = 2
	-- 换弹速度提升
	wept.ReloadSpeed = 0.9

	-- 覆盖击杀僵尸回调：击杀时触发爆炸
	wept.OnZombieKilled = function(self, zombie, total, dmginfo)
		local killer = self:GetOwner()
		-- 计算溢出伤害（负生命值）
		local minushp = -zombie:Health()
		-- 溢出伤害超过10时触发爆炸
		if killer:IsValid() and minushp > 10 then
			local pos = zombie:GetPos()

			-- 延迟0.15秒后造成范围爆炸伤害
			timer.Simple(0.15, function()
				util.BlastDamagePlayer(killer:GetActiveWeapon(), killer, pos, 72, minushp, DMG_ALWAYSGIB, 0.94)
			end)

			-- 播放爆炸特效
			local effectdata = EffectData()
				effectdata:SetOrigin(pos)
			util.Effect("Explosion", effectdata, true, true)
		end
	end
end)

-- ==== IsScoped - 判断是否处于开镜瞄准状态 ====
-- [重构] IsScoped 已收敛进 weapon_zs_base/sh_scope.lua；本武器瞄准镜配置见文件上方

-- ==== SendWeaponAnimation - 发送武器开火动画 ====
function SWEP:SendWeaponAnimation()
	-- 播放主攻击动画
	self:SendWeaponAnim(ACT_VM_PRIMARYATTACK)

	local owner = self:GetOwner()
	local vm = owner:GetViewModel()
	-- 计算换弹速度倍率
	local speed = self.ReloadSpeed * self:GetReloadSpeedMultiplier()

	if vm:IsValid() then
		-- 视角模型播放速率设为0.5倍（慢动作拉栓）
		vm:SetPlaybackRate(0.5 * speed)
	end

	-- 栓动完成时间与换弹计时同源（ReloadTime 声明，GetReloadDuration 统一解析）
	self:SetReloadFinish(CurTime() + self:GetReloadDuration() / speed)
end

-- ============================================================================
-- [pipeline 声明 · sh_pipeline.lua 契约] 栓动狙击的换弹/每帧行为：
-- 模拟换弹（mock）只推进计时与完成装填，不播换弹动画/音效、不动后坐力状态；
-- 旧版 MockReload/Reload/Think 三个覆写已收敛为下方声明（行为逐项一致）。
-- ============================================================================
SWEP.ReloadStyle = "mock"
SWEP.ReloadTime = 2.5 -- 换弹计时基准（秒，乘速前）：模拟换弹与拉栓共用

-- [每帧附加行为] 弹匣和备弹都耗尽时触发模拟换弹（播放空弹换弹动画）
SWEP.PerFrame = function(self)
	if self:Clip1() <= 0 and self:GetPrimaryAmmoCount() <= 0 then
		self:MockReload()
	end
end

-- ==== Deploy - 武器部署 ====
function SWEP:Deploy()
	-- 调用基类部署逻辑
	self.BaseClass.Deploy(self)

	-- 部署时弹匣为空则自动开始模拟换弹
	if self:Clip1() <= 0 then
		self:MockReload()
	end

	return true
end

-- （每帧弹药检查已迁至上方 SWEP.PerFrame 声明，Think 链由基座统一驱动）

-- ==== BulletCallback - 子弹命中回调（绘制命中特效） ====
function SWEP.BulletCallback(attacker, tr, dmginfo)
	-- 在命中位置播放猎手专属命中特效
	local effectdata = EffectData()
		effectdata:SetOrigin(tr.HitPos)
		effectdata:SetNormal(tr.HitNormal)
	util.Effect("hit_hunter", effectdata)
end
