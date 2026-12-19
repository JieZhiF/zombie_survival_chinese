-- ============================================================================
-- zs_tracer.lua - 曳光弹效果（ARC9 arc9_tracer 的 ZS 去耦适配版）
-- 来源：addons/arc9_weapon_base/lua/effects/arc9_tracer.lua
-- 改动：移除 wep.ARC9 门禁与 GetProcessedValue 依赖（改读 SWEP.TracerColor /
--       SWEP.TracerSize / SWEP.TracerSpeed 直通字段）；起点优先武器基座的
--       GetTracerOrigin（QCA→引擎附件→眼位三级解析）；忽略引擎 Scale 字段。
-- 接入：SWEP.TracerName = "zs_tracer"（weapon_zs_base/shared.lua 已设为默认）。
-- ============================================================================

EFFECT.StartPos = Vector(0, 0, 0)
EFFECT.EndPos = Vector(0, 0, 0)
EFFECT.StartTime = 0
EFFECT.LifeTime = 0.2
EFFECT.LifeTime2 = 0.2
EFFECT.DieTime = 0
EFFECT.Color = Color(255, 255, 255)
EFFECT.Speed = 15000 -- ARC9 默认兜底；实际优先用 effectdata:SetScale（PolyArms 为 5000）
EFFECT.Size = 1

-- [防御] 客户端还没下载到材质时，error 材质会被 DrawBeam 画成黑色粗条。
-- 缺图时退回 vgui/white，至少先能看见轨迹；资源下载齐全后自动恢复原贴图。
local function safeMat(name, fallback)
	local m = Material(name)
	if m and not m:IsError() then return m end
	return Material(fallback)
end

local head = safeMat("effects/whiteflare", "vgui/white")
local tracer = safeMat("arc9/tracer", "vgui/white")
local smoke = safeMat("effects/fas_smoke_beam", "vgui/white")
local smoker, smoked = Color(155, 155, 155, 155), Color(155, 155, 155, 0)

local cvWeaponFXMode
local function GetWeaponFXMode()
	if CLIENT and GAMEMODE and isnumber(GAMEMODE.WeaponFXMode) then
		return GAMEMODE.WeaponFXMode
	end
	if not cvWeaponFXMode and GetConVar then
		cvWeaponFXMode = GetConVar("zs_weapon_fx_mode")
	end
	return cvWeaponFXMode and cvWeaponFXMode:GetInt() or 0
end

function EFFECT:Init(data)
	-- [实体池防御] 特效 CSEnt 会被引擎回收复用，必须显式重置所有实例字段
	self.StartPos = nil
	self.EndPos = nil
	self.Dir = nil
	self.LifeTime = 0
	self.StartTime = 0
	self.DieTime = 0
	self.Cancelled = false
	self.Weapon = nil

	local fxMode = GetWeaponFXMode()
	if fxMode == 1 then
		-- 原版模式：远端/服务端广播的 zs_tracer 在本地转发为引擎默认 Tracer，
		-- 与本地预测替换路径（obj_entity_extend.lua）保持一致，且不会重入
		if util and util.Effect then
			util.Effect("Tracer", data)
		end
		self.Cancelled = true
		return
	elseif fxMode == 2 then
		self.Cancelled = true
		return
	end

	local hit = data:GetOrigin()
	local wep = data:GetEntity()

	if not IsValid(wep) or not isvector(hit) then
		self.Cancelled = true
		return
	end

	-- 起点解析（必须用局部变量，避免原型 EFFECT.StartPos = Vector(0,0,0) 吞掉兜底）：
	--   * 本地第一人称优先走视模型起点并做 FOV 换算（GetFirstPersonTracerOrigin）
	--   * 其他视角走基座世界模型守卫起点（GetSafeTracerOrigin / GetTracerOrigin）
	--   * 以上均不可信或缺失时，可靠回退 FireBulletsLua 传的 data:GetStart()
	local start = nil
	local owner = wep.GetOwner and wep:GetOwner()
	local isFirstPerson = CLIENT and IsValid(owner) and owner == LocalPlayer()
		and not (owner.ShouldDrawLocalPlayer and owner:ShouldDrawLocalPlayer())

	if isFirstPerson and wep.GetFirstPersonTracerOrigin then
		local o = wep:GetFirstPersonTracerOrigin()
		if isvector(o) then start = o end
	elseif wep.GetSafeTracerOrigin then
		local o = wep:GetSafeTracerOrigin()
		if isvector(o) then start = o end
	elseif wep.GetTracerOrigin then
		local o = wep:GetTracerOrigin()
		if isvector(o) then start = o end
	end

	if not isvector(start) then
		start = data:GetStart()
	end
	if not isvector(start) then
		self.Cancelled = true
		return
	end

	local diff = hit - start
	if diff:LengthSqr() < 1e-4 then
		self.Cancelled = true
		return
	end

	self.StartPos = start
	self.Dir = diff:GetNormalized()

	-- 弹着点方向上做一次快速检测，命中天空盒时把终点外推，曳光穿入天空（ARC9 同款）
	local hitt = util.QuickTrace(hit, self.Dir)
	self.EndPos = hitt.HitPos
	if hitt.HitSky then
		hit = start + self.Dir * 32768
		self.EndPos = hit
	end

	-- ARC9/PolyArms 用 FireBullets 的 effectdata scale 做速度（FireBulletsLua 固定 5000）；
	-- 没有 scale 时才退回 SWEP.TracerSpeed。
	local scale = data:GetScale()
	if scale and scale > 0 then
		self.Speed = scale
	else
		self.Speed = wep.TracerSpeed or self.Speed
	end

	local dist = (hit - start):Length()
	self.LifeTime = (self.Speed > 0) and (dist / self.Speed) or 0
	self.StartTime = UnPredictedCurTime()
	self.DieTime = self.StartTime + math.max(self.LifeTime, self.LifeTime2)

	-- 武器可直通覆写视觉参数
	self.Color = wep.TracerColor or self.Color
	self.Size = wep.TracerSize or self.Size

	self.Weapon = wep
end

function EFFECT:Think()
	return self.DieTime > UnPredictedCurTime()
end

local Lerp = Lerp
local function LerpColor(d, col1, col2)
	local r = Lerp(d, col1.r, col2.r)
	local g = Lerp(d, col1.g, col2.g)
	local b = Lerp(d, col1.b, col2.b)
	local a = Lerp(d, col1.a, col2.a)
	return Color(r, g, b, a)
end

function EFFECT:Render()
	if self.Cancelled or (IsValid(self.Weapon) and self.Weapon.TracerCancelled) then self.Cancelled = true return end
	if GetWeaponFXMode() ~= 0 then self.Cancelled = true return end
	if not self.Dir or not self.StartPos or not self.EndPos then self.Cancelled = true return end

	local elapsed = UnPredictedCurTime() - self.StartTime
	local rawD = (self.LifeTime > 0) and (elapsed / self.LifeTime) or 1
	local d = math.Clamp(rawD, 0, 1)
	local d2 = math.Clamp((self.LifeTime2 > 0) and (elapsed / self.LifeTime2) or 1, 0, 1)

	local path = self.EndPos - self.StartPos
	local startpos = self.StartPos + (d * 0.1 * path)
	local endpos = self.StartPos + (d * path)

	-- [临时测试] 原式 log(dist²-256²) 在 256 单位内是 log(负数)=NaN，近距直接不画。
	-- 这里改成 2*log(max(dist,256))：远距观感基本一致，近距不会变 NaN。
	local eyeDist = math.sqrt(EyePos():DistToSqr(endpos))
	local size = self.Size * math.Clamp(2 * math.log(math.max(eyeDist, 256)), 0, math.huge)

	local col = self.Color
	local col2 = LerpColor(d2, smoker, smoked)

	-- 光斑头：仅在弹头尚未到达终点时绘制（命中后不再飞过目标或停在墙面发光）
	if rawD < 1 then
		local lp = LocalPlayer()
		local lpVel = IsValid(lp) and lp:GetVelocity() or vector_origin
		local vel = self.Dir * self.Speed - lpVel
		local dot = math.abs(EyeAngles():Forward():Dot(vel:GetNormalized()))
		local headsize = size * dot * 2

		render.SetMaterial(head)
		render.DrawSprite(endpos, headsize, headsize, col)
	end

	-- 尾迹长度钳制到 [0, segLen]，防止近距 < 64 单位时出现负值反向穿出终点
	local segLen = (endpos - startpos):Length()
	local tailLen = math.max(0, math.min(self.Speed / 25, 512, segLen))

	if rawD < 1 and tailLen > 0 then
		local tail = self.Dir * tailLen
		render.SetMaterial(tracer)
		render.DrawBeam(endpos, endpos - tail, size * 0.75, 1, 0, col)

		render.SetMaterial(smoke)
		render.DrawBeam(endpos - tail, startpos, size * d2, 0, 1, col2)
	else
		-- 命中后仅保留停在终点处的渐消烟带，绝不穿过目标飞到墙上
		render.SetMaterial(smoke)
		render.DrawBeam(endpos, startpos, size * d2, 0, 1, col2)
	end
end
