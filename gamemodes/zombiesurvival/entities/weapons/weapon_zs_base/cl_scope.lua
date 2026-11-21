-- ============================================================================
-- weapon_zs_base/cl_scope.lua - 狙击镜遮罩（客户端）
-- 完全开镜后按武器的 ScopeLegacyStyle 绘制旧式全屏遮罩：
--   nil             → 原版圆形瞄准镜（obj_weapon_extend_cl.lua 的 DrawRegularScope：
--                     zombiesurvival/scope 圆形镜面铺满屏幕短边 + 长边方向黑边 +
--                     中心留隙的黑色细十字）
--   "futuristic"    → 科幻风遮罩（DrawFuturisticScope：蓝色线条 + 光晕）
--   function(wep)   → 武器自定义遮罩（nexus / crossbow 的外圈刻线等）
--
-- [历史 · PIP 已移除] 本文件原先实现画中画（PIP）瞄准镜：独立 RT 渲染、
-- 3D 镜片材质交换、镜头畸变/色差着色器、分划板烘焙、滚轮变焦与镜片校准。
-- 该功能已整体删除，开镜倍率回到主视角 FOV 缩放（IronsightsMultiplier），
-- 武器文件不再需要 PIPScope / ScopeMagnification / ScopeConfig 等字段。
-- ============================================================================

local IsValid = IsValid

-- 经典遮罩：旧式全屏瞄准镜（原版 ZS 观感）
function SWEP:DrawScopeClassicFallback()
	local style = self.ScopeLegacyStyle

	if isfunction(style) then
		style(self)
	elseif style == "futuristic" and self.DrawFuturisticScope then
		self:DrawFuturisticScope()
	elseif self.DrawRegularScope then
		self:DrawRegularScope()
	else
		-- 元表扩展缺失时的极简兜底（不应触达）
		local w, h = ScrW(), ScrH()
		local size = math.min(w, h)
		local cx, cy = w * 0.5, h * 0.5
		local extra = (w - size) * 0.5
		if extra > 0 then
			surface.SetDrawColor(0, 0, 0, 255)
			surface.DrawRect(0, 0, extra, h)
			surface.DrawRect(w - extra, 0, extra, h)
		end
		surface.SetDrawColor(160, 30, 30, 200)
		surface.DrawLine(0, cy, w, cy)
		surface.DrawLine(cx, 0, cx, h)
	end
end

---------------- [基座级 HUD 背景] ----------------

--[[ 基座统一入口：GM:_HUDPaintBackground → wep:DrawHUDBackground()
	完全开镜后绘制武器声明（或默认）的经典遮罩。 ]]
function SWEP:DrawHUDBackground()
	if not self.Scoped then return end
	if not GAMEMODE or GAMEMODE.DisableScopes or GAMEMODE.NoIronsights then return end
	if not self:GetIronsights() then return end

	local ply = MySelf
	if not IsValid(ply) or ply:ShouldDrawLocalPlayer() then return end

	if self:IsScoped() then
		self:DrawScopeClassicFallback()
	end
end
