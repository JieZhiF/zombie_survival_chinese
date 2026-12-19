-- ============================================================================
-- zs_muzzleflash.lua - 枪口焰驱动器（ARC9 原版 PCF 粒子方案）
-- ARC9 的枪口焰由其 PCF 粒子系统驱动（arc9_fas_muzzleflashes 等），本特效
-- 不再自绘 sprite，只做三件事：解析枪口位置 → 在该位置挂接同款 PCF
-- 粒子 → 生成动态光。
-- 位置来源两条路径：
--   ① SetEntity + SetAttachment —— 视模型有 QC 枪口附件时，
--      PATTACH_POINT_FOLLOW 跟随枪口（第一人称默认路径）
--   ② SetOrigin + SetAngles —— 服务器广播，或武器声明了 SWEP.QCAs.muzzle
--      的数据锚点。一次性世界坐标生成，不依赖骨骼状态
-- 粒子系统名由武器侧 SWEP:GetMuzzleParticle() 决定（见 sh_effects.lua），
-- 光参数由 SWEP:GetMuzzleLight() 决定（缺省即 ARC9 原值）。
-- 粒子生命周期由引擎管理，本实体随即消亡。
-- 数据接口：SetEntity（视模型或世界模型）、SetAttachment（muzzle 附件索引）、
--           SetOrigin+SetAngles（无附件时的位置兜底 / QCA 锚点）
-- 消费方：sh_anim.lua SpawnMuzzleFX（框架开火的统一第一人称枪口焰）
-- ============================================================================

EFFECT.DieTime = 0

function EFFECT:Init(data)
	local ent = data:GetEntity()

	local att = data:GetAttachment() or 0

	-- [效果模式门禁] 0=ARC9（默认），1=原版，2=禁用：非 ARC9 模式一律不生成 PCF 枪口焰
	if CLIENT then
		local fxMode = GAMEMODE and GAMEMODE.WeaponFXMode
		if not isnumber(fxMode) and GetConVar then
			local cv = GetConVar("zs_weapon_fx_mode")
			fxMode = cv and cv:GetInt() or 0
		end
		if fxMode == 1 or fxMode == 2 then
			self.DieTime = 0
			self:Remove()
			return
		end
	end

	-- [本地第一人称去重] 本视角的视模型特效已由武器端直接挂接（对齐最准，
	-- 开镜全程不错位），广播份一律拦下防双焰；广播份只服务于远端观察者与
	-- 本地第三人称视角。广播携带实体仅作归属标识，位置走 Origin 坐标
	-- （不依赖世界模型骨骼状态）
	local owner
	local isFirstPersonVM = false
	if CLIENT and IsValid(ent) then
		owner = ent.GetOwner and ent:GetOwner()
		if IsValid(owner) and owner == LocalPlayer() then
			local vm = owner.GetViewModel and owner:GetViewModel()
			local thirdPerson = owner:ShouldDrawLocalPlayer()
			if ent == vm and not thirdPerson then
				isFirstPersonVM = true
			elseif ent ~= vm and not thirdPerson then
				self:Remove() return
			end
		end
	end

	local pa = (att > 0 and IsValid(ent)) and ent:GetAttachment(att) or nil
	-- [版本兼容] GetAttachment 新版返回 {Pos,Ang} 表、旧版返回 pos,ang 双值
	local pos, ang
	if istable(pa) and isvector(pa.Pos) then
		pos, ang = pa.Pos, pa.Ang
	elseif isvector(pa) then
		pos, ang = pa, ent:GetAngles()
	else
		pos = data:GetOrigin()
		ang = data:GetAngles()
		if ang:IsZero() and IsValid(ent) then ang = ent:GetAngles() end
	end

	-- [实体池防御] 特效 CSEnt 会被引擎回收复用，所有字段先于提前 return 初始化
	self.Pos = pos
	self.Ang = ang
	self.DieTime = CurTime()

	-- 粒子系统名：武器侧决定（HoldType 自动映射 / SWEP.MuzzleParticle 覆写）
	-- [路径修正] 第一人称传入的是视模型，第三人称/服务器广播传入的是武器实体：
	-- 前者取 Owner 才是武器，后者本身就是武器。只走 GetOwner 会让广播份
	-- 取到玩家，拿不到 GetMuzzleParticle，全部退化成 muzzleflash_ar。
	local wep
	if IsValid(ent) then
		if ent:IsWeapon() then
			wep = ent
		else
			wep = ent.GetOwner and ent:GetOwner()
		end
	end

	local particle = "muzzleflash_ar"
	if IsValid(wep) and wep.GetMuzzleParticle then
		particle = wep:GetMuzzleParticle() or particle
	end

	-- ARC9 的 MuzzleParticle 允许是表（一次挂多个系统），这里保持同样语义
	local names = istable(particle) and particle or {particle}
	for _, name in ipairs(names) do
		if isstring(name) and name ~= "" then
			if att > 0 and IsValid(ent) then
				-- 跟随附件：开火期间枪口位移时火焰不脱锚（本地视模型路径）
				ParticleEffectAttach(name, PATTACH_POINT_FOLLOW, ent, att)
			else
				-- [世界坐标路径] 两种情况都走这里，一次性世界生成、不依赖骨骼：
				--   ① 服务器广播（纯坐标、无附件），覆盖远端观察者与第三人称
				--   ② 第一人称的 QCA 锚点：作者用数据锚点指定枪口，没有 QC 附件
				--     可挂。PATTACH_ABSORIGIN_FOLLOW 挂的是实体原点（视模型
				--     根部/枪托），不是锚点，会明显错位，故不用。
				-- 火焰本身只存活约 0.1 秒，世界坐标生成与跟随后坐力的观感差异
				-- 在这个尺度下不可见；服务器广播路径已验证同款可行。
				ParticleEffect(name, self.Pos, self.Ang, nil)
			end
		end
	end

	-- [动态光] 量纲端口自 arc9_muzzleeffect：暖黄、高衰减、约 0.1 秒熄灭。
	-- 参数优先级：QCAs.muzzle.light → SWEP.MuzzleLight → ARC9 原值（见 sh_effects.lua）。
	-- 注意 GetMuzzleLight 用 nil 表示"该武器关灯"，而服务器广播路径拿不到武器
	-- 实体时 wep 也无效——这两种情况必须区分：前者跳过整盏灯，后者用默认值
	local cfg
	local lightOff = false
	if IsValid(wep) and wep.GetMuzzleLight then
		cfg = wep:GetMuzzleLight()
		lightOff = (cfg == nil)
	end

	if not lightOff then
		local light = DynamicLight(self:EntIndex())
		if light then
			local lightPos = self.Pos
			-- 第一人称挂接视模型附件时，pa.Pos 仍在 ViewModelFOV 空间内，
			-- 动态光在主世界空间照明，需换算一次以免光斑偏移
			if isFirstPersonVM and att > 0 and ZSFormatViewModelAttachment then
				lightPos = ZSFormatViewModelAttachment(lightPos, true)
			end
			light.Pos = lightPos
			if istable(cfg) then
				light.r, light.g, light.b = cfg.r, cfg.g, cfg.b
				light.Brightness = cfg.Brightness
				light.Decay = cfg.Decay
				light.Size = cfg.Size
				light.DieTime = CurTime() + cfg.DieTime
			else
				light.r, light.g, light.b = 244, 209, 66
				light.Brightness = 2
				light.Decay = 2500
				light.Size = 256
				light.DieTime = CurTime() + 0.1
			end
		end
	end
end

function EFFECT:Think()
	-- 粒子已挂接到父实体自行演化，宿主特效立即退场即可
	return false
end

function EFFECT:Render()
end
