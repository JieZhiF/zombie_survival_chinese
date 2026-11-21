AddCSLuaFile()

SWEP.PrintName = ""..translate.Get("weapon_zs_akbar")
SWEP.Description = ""..translate.Get("weapon_zs_akbar_description")


SWEP.SlotPos = 0

if CLIENT then
    SWEP.Slot = GAMEMODE:GetWeaponSlot("WeaponSelectSlotAssaultRifles")
	SWEP.WeaponType = "rifle"
    SWEP.SlotGroup = WEPSELECT_ASSAULT_RIFLE
	SWEP.ViewModelFlip = false
	SWEP.ViewModelFOV = 60

	SWEP.HUD3DBone = "v_weapon.AK47_Parent"
	SWEP.HUD3DPos = Vector(-1, -4.5, -4)
	SWEP.HUD3DAng = Angle(0, 0, 0)
	SWEP.HUD3DScale = 0.015
end

SWEP.Base = "weapon_zs_base"

SWEP.HoldType = "ar2"

SWEP.ViewModel = "models/weapons/cstrike/c_rif_ak47.mdl"
SWEP.WorldModel = "models/weapons/w_rif_ak47.mdl"
SWEP.UseHands = true

SWEP.ReloadSound = Sound("Weapon_AK47.Clipout")
SWEP.Primary.Sound = Sound("Weapon_AK47.Single")
SWEP.Primary.Damage = 43.5
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 0.1

SWEP.Primary.ClipSize = 30
SWEP.Primary.DefaultClip = 9999
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "ar2"

--GAMEMODE:SetupDefaultClip(SWEP.Primary)

SWEP.ConeMax = 2.65
SWEP.ConeMin = 1.275
SWEP.WalkSpeed = SPEED_SLOW
-- [机瞄配置 · ARC9 形式] Pos/Ang=贴瞄偏移，Magnification=开镜变焦倍率（FOV÷值），
-- ViewModelFOV=开镜时视模型 FOV 平滑过渡目标

SWEP.IronSights = {
	Pos = Vector(-6.6, -12.57, 2.864),
    Ang = Angle(1.689, 0, 0	),
    Magnification = 1.15,
    ViewModelFOV = 55,
}
SWEP.Tier = 3

-- ============================================================================
-- [新版武器迁移模板 · 官方示例]
-- 把下方「复制区开始」到「复制区结束」整块拷进旧版武器文件，即可接入与 akbar
-- 一致的新版动画框架 + 双轨后坐力。最小必选只有两行：
--   SWEP.Recoil_Enabled = true          （多数存量枪默认 false，不开则弹簧层全无效）
--   SWEP.Animations.fire 声明           （不声明则仍走存量兼容路径）
-- ============================================================================

---------------- >>>>>>>> 复制区开始（从这里拷到「复制区结束」）<<<<<< ----------------

-- [1/5 动画框架接入·必选] 声明即成为框架"接入者"。
-- Activity 为 ZS 扩展：无标准化 "fire" 序列名的模型用它保持移植前表现，零风险；
-- 模型有标准化序列的武器可改用 Source = "fire"。
SWEP.Animations = {
	fire = { Activity = ACT_VM_PRIMARYATTACK },
	-- [升级位] 模型添加 "fire_sights"（或 "fire_iron"）序列并在此声明后，
	-- 开镜开火自动优先播专用动画，且优先生效于下方 [2/4] 的抑制开关：
	-- fire_sights = { Source = "fire_sights", Time = 0.06 },
}

-- [2/5 开镜开火行为·按武器定位选其一，本段可不拷走基座默认]
SWEP.CustomSightsAttackAnim = true -- akbar 现用：完全开镜不播关键帧、纯弹簧承担开火表现
-- SWEP.DoFireAnimation = false    -- 备选：任何状态都不播开火关键帧（纯弹簧极端形态）
SWEP.SuppressedFireFX = true   -- 弹簧抑制路径的特效补偿（sh_anim SpawnSuppressedFireFX）：
                               -- true=抑制开火动画时手动补发弹壳（默认）；false=不补

-- [3/5 双轨后坐力·首行必选，数值按手感调]
--   FireAnimationEvent 屏蔽，勿在子类重接）
SWEP.Recoil_Enabled = true -- 启用双轨后坐力（不启用则镜头/枪模弹簧层全部无效）
SWEP.RecoilUp = 0.4 -- 基础垂直后坐力（度，经 cl_recoil_handler 注入真实视角）
SWEP.RecoilSide = 0.2 -- 基础水平后坐力（度）
SWEP.RecoilRandomUp = 0.2 -- 垂直后坐力随机附加范围（度）
SWEP.RecoilRandomSide = 0.2 -- 水平后坐力随机附加范围（度）
SWEP.RecoilAutoControl = 1 -- 停火自动回正强度（越大回正越快；消费点 cl_recoil_handler 阶段4）
SWEP.RecoilAutoControlTime = 0.08 -- 停火后多久重置连发计数（恢复首发倍率与 fire_N 变体判定）
SWEP.RecoilAutoControl_DontTryToReturnBack = false -- true=禁用手动压枪抵扣与自动回正（永久踢枪风格）
SWEP.RecoilResetTime = 0.12 -- 停火后多久开始冷却热度（RecoilAmount 渐进衰减的启动延迟）
SWEP.RecoilDissipationRate = 1 -- 热度冷却速率（停火后每秒按此倍率衰减 RecoilAmount，越大回落越快）
-- 渐进曲线
SWEP.RecoilFirstShotMult = 1.0 -- 首发后坐力倍率（第一发通常较大）
SWEP.RecoilSideBias = 0 -- 水平漂移方向偏好：正=视角向左漂移、负=向右（Source yaw 轴向）；0=随连射图案自然摆动
SWEP.RecoilPerShot = 1 -- 每发子弹增加的热度
SWEP.RecoilMax = 6 -- 热度上限
SWEP.RecoilModifierCap = 1.2 -- 满热度时的后坐力倍率上限
SWEP.RecoilMaxTotalUp = 45 -- [实际轨] 弹道垂直爬升累积上限(度)

-- [状态倍率 · GetRecoilModifier] 按持枪状态缩放实际轨踢枪量
SWEP.RecoilMultSights = 0.5 -- 瞄准时后坐力倍率
SWEP.RecoilMultCrouch = 0.75 -- 蹲下
SWEP.RecoilMultMidAir = 2.0 -- 空中
SWEP.RecoilMultMove = 1.3 -- 移动

-- [实际轨] 累积量经 cl_recoil_handler 渐进注入真实视角
SWEP.RecoilPatternDrift = 0.35 -- 连射方向图案逐发漂移幅度(度)，越大水平走位越飘
SWEP.RecoilAccumScale = 1 -- 实际轨累积量总乘数（服务器平衡旋钮；显式设定 [4/5] 弹簧参数后不影响视觉层）
SWEP.RecoilRiseSpeed = 25 -- 视角上抬速率乘数（ARC9 的 m=25），越大抬头越猛
SWEP.RecoilTimeStep = 0.02 -- 注入采样步长(秒)，越小上抬越平滑

-- [4/5 镜头与枪模弹簧·表现层，建议整段保留后微调]
SWEP.CamRecoilUp = 0.015 -- 镜头垂直后坐力 (屏幕视角弹跳)
SWEP.CamRecoilSide = 0.008 -- 镜头水平后坐力
SWEP.CamRecoilRoll = 0.01 -- 镜头滚转后坐力 (射击时屏幕倾斜)
SWEP.CamRecoilFOV = 1.2 -- 镜头FOV后坐力 (射击时FOV微变化)
SWEP.CamRecoilFOVStiffness = 200 -- FOV弹簧刚度
SWEP.CamRecoilFOVDamping = 12 -- FOV弹簧阻尼
SWEP.CamRecoilADSMult = 2.0 -- 开镜时镜头后坐力增强倍率（随开镜进度线性生效）

-- 枪模弹簧（ARC9 式双参数组：`*` 仅作用于开镜；腰射值由对应的 `*HipFire` 定义）
SWEP.UseVisualRecoil = true
SWEP.VisualRecoilPositionBump = 1.5 -- [ARC9] 开镜越满枪模向眼轴冲程越大（sh_recoil Lerp(ads,1,此值)）

SWEP.VisualRecoilPunch = 0 -- [开镜组] 枪模后坐冲击感（沿视轴的短促抽动分量）
SWEP.VisualRecoilPunchRandom = 0 -- [可选] 冲击感随机幅度

SWEP.VisualRecoilUp = 0 -- [开镜组] 枪模垂直位移
SWEP.VisualRecoilUpRandom = 0 -- [可选] 垂直位移随机幅度（同"基准 ± 此值"模式）

SWEP.VisualRecoilRoll = 0 -- [开镜组] 枪模滚转
SWEP.VisualRecoilRollRandom = 0 -- [可选] 滚转随机幅度

SWEP.VisualRecoilBack = 3 -- [开镜组] 沿枪身方向的后坐位移（朝射手方向的主体运动）
SWEP.VisualRecoilBackRandom = 0.2 -- 后坐随机幅度：每发在基准 ± 此值间取落点（0=逐发完全一致）

-- [腰射组] *HipFire 各项为腰射终值，与开镜组按开镜进度插值；未声明时腰射端按 0
--（"开镜组字面生效"——akbar 腰射枪模弹簧量全部来自下方 Back 的插值基线）
SWEP.VisualRecoilPunchHipFire = 0.8 -- 腰射冲击感
SWEP.VisualRecoilUpHipFire = 0.6    -- 腰射垂直位移
SWEP.VisualRecoilBackHipFire = 2.0  -- 腰射后坐位移
SWEP.VisualRecoilStiffness = 200 -- 弹簧刚度 (越高越"硬")
SWEP.VisualRecoilDamping = 20 -- 弹簧阻尼 (越高越快衰减)
SWEP.VisualRecoilCenter = Vector(0, 0, 0)

-- 微抖层：独立于上方振幅参数的高频细碎抖动系统（开火后 0.75s 内活跃）
-- 消费语义（cl_viewmodel/DoSubtleVisualRecoil）：false=关闭；数值=强度倍率
--（默认 1，腰射端另有 SubtleVisualRecoilHipFire ×2 默认）；要连主层一起完全
-- 静止，除上方振幅归零外还需本行 false
SWEP.SubtleVisualRecoil = false
SWEP.VisualRecoilYawFollow = 0 -- 水平跟随抖动：枪模偏航随实际轨水平漂移摆动（与三振幅参数解耦；0=关闭）

-- 鼠标摇摆：视角转动时枪身惯性滞后（默认惯性变体；经典变体 MouseSwayInertia=false）
SWEP.MouseSway = true -- 总开关（false=关闭）
SWEP.MouseSwayMult = 1 -- 强度倍率
-- SWEP.MouseSwayInertia = false -- 切换经典位移+整体旋转变体

-- 移动摇摆（ARC9 DarsuBob 步行循环：六轴正弦节奏 + 跳跃惯性 + 横移倾斜 + 下蹲变化；基座统一启用）
SWEP.BobWalkMult = 1 -- 走路摇摆倍率
SWEP.BobSprintMult = 1 -- 奔跑摇摆倍率
-- SWEP.BobSettingsMove = {0.5, 0.25, 1, 0.75, 2, 0.875} -- [逐枪微调] x y z pitch yaw roll 幅度表
-- SWEP.BobSettingsSpeed = {1, 0.75, 1, 1, 1, 0.75} -- 各轴节奏倍率

-- [5/5 弹道与特效·可选，不拷即继承基座默认]
SWEP.TracerName = "zs_tracer"           -- 曳光：ZS 适配版 ARC9 曳光（基座已默认；置 nil 回引擎默认）
SWEP.TracerSpeed = 5000                 -- PolyArms/ARC9 hitscan 曳光速度（effectdata:SetScale(5000)）
SWEP.TracerColor = Color(255, 255, 190) -- ARC9 / PolyArms 默认淡黄白曳光色
SWEP.TracerSize = 1                     -- 曳光粗细倍率（zs_tracer 特效读取）
SWEP.MuzzleFlashEffect = "zs_muzzleflash" -- 枪口焰：ARC9 同款 PCF 粒子（基座已默认；置 false 回引擎原版）
-- SWEP.MuzzleParticle = "muzzleflash_ak47" -- [升级位] 枪口粒子按武器定制（默认按 HoldType 自动选 muzzleflash_ar 等）
-- 纯弹簧开火时的弹壳补偿开关见 [2/5] 的 SuppressedFireFX

-- [枪口锚点 · QCA 示例] CS:S 的 c_rif_ak47.mdl 只有两个**无名**视模型附件（1、2），
-- 没有 "muzzle" 命名附件；而它的世界模型 w_rif_ak47.mdl 有 "muzzle"。
-- 这导致曳光（读世界模型 muzzle）与第一人称火焰（回退到无名 1 号附件）锚点分家。
-- 下面用数据锚点把两者统一到同一个物理位置：
--
--   bone = "v_weapon.AK47_Parent"  视模型里承载整枪的骨骼（第 39 号，
--                                 即 ValveBiped.Bip01_R_Hand 的挂载点）
--   pos/ang = 相对该骨骼的局部坐标。数值由服务器实测反推：
--             GetAttachment(1) 经 WorldToLocal 到该骨骼 → (0, 3.8657, -25.5269)
--             再经 LocalToWorld 回算枪口，与附件实测误差 4.6e-05 —— 等价。
--   注意：世界模型没有 v_weapon.AK47_Parent 骨骼（它只有 ValveBiped.Bip01_R_Hand），
--         所以 GetQCA(name, true) 会走骨骼缺失分支、declared=false，
--         曳光自动回退到世界模型自带的 "muzzle" 附件 —— 这是预期行为，
--         两层各自都精确，无需为世界模型再写一套坐标。
SWEP.QCAs = {
	muzzle = {
		bone = "v_weapon.AK47_Parent",
		pos = Vector(0, 3.8657, -25.5269),
		ang = Angle(90, 0, 0),
		-- [枪口光] 可选：不写就用 ARC9 默认（244,209,66 / 2 / 256 / 2500 / 0.1s）。
		-- 这里给 AK 稍冷一点的白黄光并把光斑放大一档，示意可调项。
		light = {
			r = 255, g = 196, b = 92,
			Brightness = 2.2,
			Size = 300,
		},
	},
	eject = {
		bone = "v_weapon.AK47_Parent",
		pos = Vector(0, 5.4653, -5.3320),
		ang = Angle(0, 165, 0),
	},
}

-- [自定义骨骼示例] 若模型连 v_weapon.* 这类枪身骨骼都没有，只想要"相对整把枪的某个点"，
-- 省略 bone 即可 —— 此时以模型根坐标系为基准（见 sh_qca.lua 的 LocalToWorld 兜底）：
--
-- SWEP.QCAs = {
--     muzzle = { pos = Vector(30, 0, -8), ang = Angle(90, 0, 0) },
-- }
--
-- 注意：省略 bone 时 GetQCA 返回 declared=false，sh_anim 的 QCA 分支不会启用它
-- （保守设计：避免"以为生效了其实是根坐标兜底"）。要真正接管必须给 bone。
--
-- 自己量坐标的方法（游戏内控制台，需 sv_cheats 1）：
--   lua_run local vm=LocalPlayer():GetViewModel() local a=vm:GetAttachment(vm:LookupAttachment("muzzle")) print(a.Pos, a.Ang)
-- 拿到世界坐标后，减去参考骨骼的世界坐标并转到骨骼局部系（WorldToLocal），
-- 也可直接用基座的调试命令验证：zs_muzzlefx_check 会打印 QCA 是否生效与反算位置。
-- 最省事的还是 SCK：摆好元素点「Export QCA」，直接得到下面格式的代码块。
--
-- ============================================================================
-- [SWEP.QCAs 完整写法速查 · 可直接复制]
-- ============================================================================
-- 两个锚点各管一件事，别混用：
--   muzzle —— 枪口（枪管最前端）  → 枪口火焰、曳光弹起点、动态光位置与朝向
--   eject  —— 抛壳口（枪身中部抛壳窗）→ 弹壳抛出的位置
--
-- 字段说明：
--   bone  参考骨骼名。必填（否则 declared=false 不生效）。
--         查模型骨骼名：vm:GetBoneName(i) 遍历，或 SCK 骨骼下拉框里看。
--   pos   相对参考骨骼的局部坐标（Vector）。x=前, y=左, z=上（骨骼局部系）。
--   ang   相对参考骨骼的局部朝向（Angle）。pitch/yaw/roll。
--         枪口方向 = ang:Forward()，"90" 常见于补枪管与骨骼轴的 90° 差。
--   light 可选，枪口动态光参数。false = 关灯。缺省字段用 ARC9 原值。
--
-- 【范例 1】只定位置和朝向（最常见）
-- SWEP.QCAs = {
--     muzzle = {
--         bone = "v_weapon.AK47_Parent",
--         pos = Vector(0, 3.8657, -25.5269),
--         ang = Angle(90, 0, 0),
--     },
-- }
--
-- 【范例 2】带自定义枪口光
-- SWEP.QCAs = {
--     muzzle = {
--         bone = "ValveBiped.Bip01_R_Hand",
--         pos = Vector(39.7721, -6.8233, -4.0555),
--         ang = Angle(1.146, -0.088, 85.500),
--         light = {
--             r = 255, g = 200, b = 60,   -- 颜色 0..255
--             Brightness = 2.5,           -- 亮度
--             Size = 320,                 -- 光斑半径（单位）
--             Decay = 2500,               -- 衰减速度
--             DieTime = 0.1,              -- 持续秒数
--         },
--     },
-- }
--
-- 【范例 3】整枪统一改光、不动位置（位置走模型表或附件链）
-- SWEP.MuzzleLight = {
--     r = 255, g = 230, b = 150,
--     Size = 280,
-- }
--
-- 【范例 4】关掉枪口光，保留火焰
-- SWEP.QCAs = {
--     muzzle = { bone = "v_weapon.AK47_Parent", pos = Vector(0, 3.8657, -25.5269),
--                ang = Angle(90, 0, 0), light = false },
-- }
-- （也可以写 SWEP.MuzzleLight = false，效果等同）
--
-- 【范例 5】只有位置、想保持原有朝向
--   ⚠ 不要省略 ang —— ang 缺省会变成 Angle(0,0,0)，火焰朝向会偏。
--   想沿用附件朝向就别写 QCA，让附件链处理。
--
-- 【范例 6】同一把枪打多种火型（MuzzleParticle 可给表）
-- SWEP.MuzzleParticle = { "muzzleflash_ak47", "muzzleflash_smg" }
--
-- 【范例 7】同时指定枪口与抛壳口（弹壳从这里飞出，而不是从枪管口）
-- SWEP.QCAs = {
--     muzzle = {
--         bone = "v_weapon.AK47_Parent",
--         pos = Vector(0, 3.8657, -25.5269),
--         ang = Angle(90, 0, 0),
--     },
--     eject = {
--         bone = "v_weapon.AK47_Parent",   -- 可与 muzzle 共用同一参考骨骼
--         pos = Vector(0, 5.4653, -5.3320),
--         ang = Angle(0, 165, 0),
--     },
-- }
-- 注：不写 eject 时，若模型没有命名 "eject" 附件，弹壳会退回枪口位置抛出。
--     ZS 的 24 个 CS:S 枪模已在模型表 MODEL_ANCHORS 里补齐 eject，无需逐把声明。
--
-- 【优先级】武器自己的 QCAs  >  模型级 MODEL_ANCHORS[ViewModel]  >  附件回退链
--   所以给某把枪单独写了 QCA，它会覆盖同模型的兄弟武器。
-- ============================================================================

-- [TPIK · 第三人称] 默认 bonemerge 镜像路径开箱即用（cl_tpik.lua），无需声明；
-- 手工校准才解除注释改走手动锚定模式
-- SWEP.WorldModelOffset = {
-- 	Pos = Vector(-5.5, 3, -6), Ang = Angle(0, 0, 180),
-- 	TPIKPos = Vector(-8, 2, -5), TPIKAng = Angle(-12, 0, 180),
-- 	TPIKPosSightOffset = Vector(-1, 3, -2),
-- }

---------------- >>>>>>>> 复制区结束 <<<<<<<< ----------------


GAMEMODE:AttachWeaponModifier(SWEP, WEAPON_MODIFIER_MAX_SPREAD, -0.344)
GAMEMODE:AttachWeaponModifier(SWEP, WEAPON_MODIFIER_MIN_SPREAD, -0.172)
