-- ============================================================================
-- weapon_zs_base/sh_think.lua - 武器母本 Think 逻辑（共享）
-- 负责：机瞄输入与网络同步、换弹完成处理、待机动画、客户端后坐力消散与镜头平滑
-- ============================================================================

-- ==== Think - 每帧更新：机瞄输入、完成换弹、播放待机动画、驱动后坐力消散 ====
function SWEP:Think()
	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	if self.SyncCustomizeState then
		self:SyncCustomizeState()
	end

	-- [网络同步] 客户端检测 DT 布尔翻转并补记时间戳；首次同步仅建立基线，不视为翻转
	local iron = self:GetIronsights()
	if iron ~= self.m_bLastIronNet then
		if self.m_bLastIronNet ~= nil then
			self.fIronTime = CurTime()
		end
		self.m_bLastIronNet = iron
	end

	-- [瞄准输入] 切换模式按右键沿翻转；长按模式松开即退出
	if self:IsToggleADS() then
		if owner:KeyPressed(IN_ATTACK2) and self.IronEnable ~= false and not owner:IsHolding() and self:GetReloadFinish() == 0 then
			self:SetIronsights(not iron)
		end
	elseif iron and not owner:KeyDown(IN_ATTACK2) then
		self:SetIronsights(false)
	end

	-- [卡墙] 幽灵探身时强制收镜，避免视角模型与探身动作叠加错位
	if self:GetIronsights() and owner:GetBarricadeGhosting() then
		self:SetIronsights(false)
	end

	if self:GetReloadFinish() > 0 then
		if CurTime() >= self:GetReloadFinish() then
			self:FinishReload()
		end
	elseif self.IdleAnimation and self.IdleAnimation <= CurTime() then
		self.IdleAnimation = nil
		self:SendWeaponAnim(self.IdleActivity)
	end

	if CLIENT then
		self.offset = Lerp(RealFrameTime() * 10, self.offset or 0, 0)

		-- [机瞄过渡进度] 每帧确定性推进一次（ARC9 ThinkSights 同构）：
		-- 主视角 FOV/枪模/镜片/灵敏度等全部表现层消费同一份进度
		if self.UpdateIronsightDelta then self:UpdateIronsightDelta() end
	end

	-- [双轨分离] 后坐力 Think 提升为共享域：热度消散/连射计数/弹道偏移衰减
	-- 需要服务端与客户端预测保持一致；镜头平滑等纯表现逻辑在函数内部按 realm 分支
	self:ThinkRecoil()

	-- [pipeline · 每帧附加行为] PerFrame 声明统一在链尾调用（sh_pipeline.lua 契约），
	-- 武器不再直接覆写 Think 重演链路（也避免漏调基类打断机瞄同步/换弹完成/待机）
	if self.PerFrame then
		self:PerFrame()
	end
end

-- ==== ThinkRecoil - 热度消散、连射计数重置、[实际轨]弹道偏移指数衰减与镜头平滑回正 ====
function SWEP:ThinkRecoil()
	local ct = CurTime()
	local ft = FrameTime()
	if ft <= 0 then return end
	if ft > 0.1 then ft = 0.1 end

	local last_shot = self.last_shot_time or 0
	local recoil_amount = self.RecoilAmount or 0

	-- 1. 热度消散 (停火后逐渐冷却)
	local resetTime = self.RecoilResetTime or 0.12
	if ct > (last_shot + resetTime) then
		if recoil_amount > 0 then
			local decay = ft * (self.RecoilDissipationRate or 10) * 1.5
			self.RecoilAmount = math.max(recoil_amount - decay, 0)
		end
	end

	-- 2. [实际轨] 后坐力累积指数衰减（exp 形式防掉帧符号翻转与发散）：共享域执行保证双端一致
	local bu = self.RecoilAccumUp or 0
	local bs = self.RecoilAccumSide or 0
	if bu ~= 0 or bs ~= 0 then
		local decay = math.exp(-ft * 10)
		bu = bu * decay
		bs = bs * decay
		self.RecoilAccumUp = math.abs(bu) < 0.001 and 0 or bu
		self.RecoilAccumSide = math.abs(bs) < 0.001 and 0 or bs
	end

	-- 3. 连射计数重置 (停火超过自动回正时间后重置)
	local autoTime = self.RecoilAutoControlTime or 0.1
	if (ct - last_shot) > autoTime then
		self.ShotCount = 0
	end

	-- [镜头弹跳/枪模弹簧] 已迁移：镜头角度与滚转由 cl_camera.lua Verlet 积分，
	-- 枪模双层弹簧由 cl_viewmodel.lua ThinkVisualRecoil 驱动，此处不再做 LerpAngle 平滑
end
