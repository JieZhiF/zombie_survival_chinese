-- ============================================================================
-- weapon_zs_base/sh_scope.lua - 狙击镜系统（共享域）
-- 负责：基座级 IsScoped 判定、狙击镜开镜节奏与经典遮罩样式约定。
--
-- [重构说明] 此前约 14 把狙击武器各自复制粘贴同一份 IsScoped 实现，
-- 现收敛为本文件的基座统一实现；武器只需声明下方配置字段即可获得完整
-- 瞄准镜能力，不再需要覆写 IsScoped / GetViewModelPosition / DrawHUDBackground。
--
-- [框架陷阱修复] 旧版 sh_sights 以 self.IsScoped（方法存在性）判断狙击武器，
-- 基座统一提供 IsScoped 后该判断会对所有武器生效，因此改用显式标志位
-- SWEP.Scoped 判定，迁移武器时必须同时声明 Scoped = true。
--
-- [PIP 移除] 原画中画（PIP）瞄准镜整条链路已删除：开镜倍率回到主视角 FOV
-- 缩放（IronsightsMultiplier，原版 ZS 手感），完全开镜后由 cl_scope.lua
-- 绘制经典全屏遮罩。PIPScope / ScopeMagnification / ScopeLensElement /
-- ScopeConfig 等字段不再存在，武器文件不要再声明。
-- ============================================================================

local CurTime = CurTime

---------------- [瞄准镜默认配置] ----------------
SWEP.Scoped = false             -- 狙击镜武器总开关：true 走完整开镜流程（FOV 深缩放 + 经典遮罩）
SWEP.ScopeStableTime = 0.25     -- 开镜后到达"完全瞄准"的稳定秒数（旧版各武器硬编码 0.25）
SWEP.ScopeLegacyStyle = nil     -- 经典遮罩样式："futuristic" | function(wep) | nil（原版圆形镜）

-- ==== IsScoped - 是否已完全开镜（基座统一实现） ====
-- [跟随式] 客户端以平滑过渡进度走满（GetIronsightDelta >= 1）为准：
-- 藏枪/遮罩等切换时机自动对齐各武器的 AimDownSightsTime，
-- 不再绑定固定秒数（旧版各武器副本硬编码 fIronTime + 0.25）。
-- 进度尚未推进的首帧或服务端调用时，回退旧版固定秒数语义
-- （GetIronsights() 且 fIronTime + ScopeStableTime <= CurTime()）
function SWEP:IsScoped()
	if GAMEMODE and GAMEMODE.NoIronsights then return false end
	if GAMEMODE and GAMEMODE.DisableScopes then return false end

	if CLIENT and self.GetIronsightDelta then
		-- 带 GetIronsights() 前置：松开右键瞬间立即失效（旧版同款），
		-- 不等已走满的进度衰减下来
		return self:GetIronsights() and self:GetIronsightDelta() >= 1
	end

	local irontime = self.fIronTime
	return self:GetIronsights() and irontime and irontime + (self.ScopeStableTime or 0.25) <= CurTime()
end
