-- ============================================================
-- ZS 统一第三人称摄像机系统（精简原生移植自 Onge's 3rd-Person Camera）
-- 特性：
--   - 颈部骨骼锚点（ValveBiped.Bip01_Neck1，自动回退 Spine2 / EyePos，兼容异形僵尸）
--   - 四状态平滑混合：normal / sprint / aim / freelook
--   - 位置/角度独立指数平滑、左右肩平滑切换、呼吸/移动/鼠标晃动（Sway）
--   - 自由观察 360° 环绕与滚轮缩放（默认按住 V，避免冲突 ZS 的 Alt 菜单/旋转物品）
--   - Hull 碰撞防穿墙 + 准星射线校准（保留 LastOTSBlocked 遮挡提示）
--   - 零 hook.Call 劫持、零 ManipulateBoneAngles 骨骼篡改、零子弹起点修改
--   - 人类与僵尸共用一套相机，C 键（+menu_context）统一切换：第一人称 → 右肩 → 左肩 → 第一人称
-- ============================================================

local cv_dist = CreateClientConVar("zs_tpcam_dist", "105", true, false, "第三人称相机基础距离（normal）", 20, 240)
local cv_side = CreateClientConVar("zs_tpcam_side", "26", true, false, "第三人称相机左右肩偏移", -60, 60)
local cv_up = CreateClientConVar("zs_tpcam_up", "12", true, false, "第三人称相机上下偏移", -30, 50)
local cv_fov = CreateClientConVar("zs_tpcam_fov", "0", true, false, "第三人称基础 FOV（0=跟随游戏/武器默认）", 0, 120)
local cv_smooth = CreateClientConVar("zs_tpcam_smooth", "1", true, false, "启用位置/角度独立指数平滑", 0, 1)
local cv_collision = CreateClientConVar("zs_tpcam_collision", "1", true, false, "启用墙体防穿模碰撞检测", 0, 1)
local cv_sway = CreateClientConVar("zs_tpcam_sway", "1", true, false, "启用呼吸/移动/鼠标晃动效果", 0, 1)
local cv_instant_z = CreateClientConVar("zs_tpcam_instant_z", "0", true, false, "第三人称垂直高度直接同步第一人称视高（默认0=锁定角色颈部避免镜头先落）", 0, 1)
local cv_freelook_key = CreateClientConVar("zs_tpcam_freelook_key", "v", true, false, "按住进入 360° 自由观察的按键名（默认 v，避开 ZS 的 alt）")
local cv_zoom_step = CreateClientConVar("zs_tpcam_zoom_step", "12", true, false, "自由观察滚轮缩放步长", 2, 40)

concommand.Add("zs_tpcam_reset", function()
	RunConsoleCommand("zs_tpcam_dist", "105")
	RunConsoleCommand("zs_tpcam_side", "26")
	RunConsoleCommand("zs_tpcam_up", "12")
	RunConsoleCommand("zs_tpcam_fov", "0")
	RunConsoleCommand("zs_tpcam_smooth", "1")
	RunConsoleCommand("zs_tpcam_collision", "1")
	RunConsoleCommand("zs_tpcam_sway", "1")
	RunConsoleCommand("zs_tpcam_instant_z", "0")
	RunConsoleCommand("zs_tpcam_freelook_key", "v")
	RunConsoleCommand("zs_tpcam_zoom_step", "12")
end)

-- 对齐 Onge 默认四状态参数（normal/sprint/aim/freelook），
-- 距离/侧偏/高度与用户 ConVar 联动，保持比例一致
local PROFILES = {
	normal = {
		distance = 105,
		side = 26,
		up = 12,
		forward = 0,
		fovOffset = 0,
		followSmooth = 20,
		rotationSmooth = 22,
		swayAmount = 0.15,
		swaySpeed = 2.5,
		mouseSway = 0.05,
		moveSway = 0.1,
		lookAhead = 1000,
		lookAtUp = 4,
		lookAtCharacter = false,
	},
	sprint = {
		distance = 124,
		side = 26,
		up = 15,
		forward = -5,
		fovOffset = 2,
		followSmooth = 20,
		rotationSmooth = 22,
		swayAmount = 0.15,
		swaySpeed = 2.5,
		mouseSway = 0.05,
		moveSway = 0.1,
		lookAhead = 1000,
		lookAtUp = 4,
		lookAtCharacter = false,
	},
	aim = {
		distance = 55,
		side = 17,
		up = 9,
		forward = 7,
		fovOffset = -12,
		followSmooth = 20,
		rotationSmooth = 22,
		swayAmount = 0.08,
		swaySpeed = 2.0,
		mouseSway = 0.03,
		moveSway = 0.04,
		lookAhead = 1000,
		lookAtUp = 4,
		lookAtCharacter = false,
	},
	freelook = {
		distance = 112,
		side = 20,
		up = 16,
		forward = 0,
		fovOffset = 0,
		followSmooth = 20,
		rotationSmooth = 22,
		swayAmount = 0.12,
		swaySpeed = 2.5,
		mouseSway = 0.04,
		moveSway = 0.08,
		lookAhead = 0,
		lookAtUp = -4.9,
		lookAtCharacter = true,
	},
}

local COLLISION_RADIUS = 6
local COLLISION_MINS = Vector(-COLLISION_RADIUS, -COLLISION_RADIUS, -COLLISION_RADIUS)
local COLLISION_MAXS = Vector(COLLISION_RADIUS, COLLISION_RADIUS, COLLISION_RADIUS)
local TRACE_CROSSHAIR = { mask = MASK_SHOT }
local MAX_AIM_YAW_DIFF = 70
local FREELOOK_PITCH_LIMIT = 85
local FREELOOK_ZOOM_MIN = 18
local FREELOOK_ZOOM_MAX = 220

local BLEND_AIM_SPEED = 10
local BLEND_SPRINT_SPEED = 12
local BLEND_FREELOOK_SPEED = 12
local BLEND_SHOULDER_SPEED = 12
local ZOOM_SMOOTH_SPEED = 14

local otscameraangles = Angle()
local otsdesiredright = 0
local staggerdir = VectorRand():GetNormalized()

local camState = {
	camPos = nil,
	camAng = nil,
	shoulderSign = 1,
	aimFrac = 0,
	sprintFrac = 0,
	freelookFrac = 0,
	freelookActive = false,
	freelookLockedAng = nil,
	freeYaw = 0,
	freePitch = 0,
	freelookZoomTarget = 0,
	freelookZoomCurrent = 0,
	mouseVelX = 0,
	mouseVelY = 0,
	lastTeam = nil,
}

local function approachFloat(cur, target, speed, dt)
	if dt <= 0 or speed <= 0 then return target end
	local alpha = 1 - math.exp(-speed * dt)
	return cur + (target - cur) * alpha
end

local function lerpVecSmooth(cur, target, speed, dt)
	if not cur then
		return Vector(target.x, target.y, target.z)
	end
	local alpha = 1 - math.exp(-math.max(1, speed) * dt)
	return LerpVector(alpha, cur, target)
end

local function lerpAngSmooth(cur, target, speed, dt)
	if not cur then
		return Angle(target.p, target.y, target.r)
	end
	local alpha = 1 - math.exp(-math.max(1, speed) * dt)
	return LerpAngle(alpha, cur, target)
end

local MOUSE_KEY_ALIASES = {
	mouse3 = MOUSE_MIDDLE,
	mouse_middle = MOUSE_MIDDLE,
	middle = MOUSE_MIDDLE,
	mouse4 = MOUSE_4,
	mouse5 = MOUSE_5,
}

local function isFreelookKeyDown()
	if vgui.CursorVisible() or gui.IsGameUIVisible() then return false end
	if IsValid(MySelf) and MySelf.IsTyping and MySelf:IsTyping() then return false end

	local keyName = string.lower(string.Trim(cv_freelook_key:GetString() or "v"))
	if keyName == "" or keyName == "none" then return false end

	local mouseCode = MOUSE_KEY_ALIASES[keyName]
	if mouseCode then
		return input.IsMouseDown(mouseCode)
	end

	local keyCode = input.GetKeyCode and input.GetKeyCode(keyName) or KEY_NONE
	if keyCode and keyCode > 0 then
		return input.IsKeyDown(keyCode)
	end
	return false
end

local function isSCKPreviewActive(pl)
	if not IsValid(pl) then return false end
	local wep = pl:GetActiveWeapon()
	return IsValid(wep) and wep.IsSCK and wep.useThirdPerson and true or false
end

local function getNeckAnchor(pl, eyeOrigin)
	local eyepos = eyeOrigin or pl:EyePos()
	local zOff = (pl:Team() == TEAM_UNDEAD) and math.min(5, pl:BoundingRadius() * 0.15) or 5
	local instantZ = cv_instant_z:GetBool()

	local idx = pl:LookupBone("ValveBiped.Bip01_Neck1")
		or pl:LookupBone("ValveBiped.Bip01_Spine2")
		or pl:LookupBone("ValveBiped.Bip01_Spine")
	if idx then
		local pos = pl:GetBonePosition(idx)
		if pos and not pos:IsZero() then
			if instantZ then
				-- 水平保留颈部骨骼偏移，垂直直接同步第一人称视高，消除第三人称蹲伏动画过渡延迟
				return Vector(pos.x, pos.y, eyepos.z - zOff)
			end
			return pos
		end
	end
	if pl:Team() == TEAM_UNDEAD then
		local c = pl:WorldSpaceCenter()
		if instantZ then
			return Vector(c.x, c.y, eyepos.z - zOff)
		end
		return c + Vector(0, 0, math.min(8, pl:BoundingRadius() * 0.2))
	end
	return eyepos - Vector(0, 0, zOff)
end

local function isPlayerAiming(pl)
	if not IsValid(pl) or pl:Team() ~= TEAM_HUMAN then return false end
	local wep = pl:GetActiveWeapon()
	if not IsValid(wep) then return false end
	if wep.GetIronsights and wep:GetIronsights() then return true end
	if wep.GetIronsightDelta and (wep:GetIronsightDelta() or 0) > 0.1 then return true end
	return false
end

local function buildScaledProfile(baseProfile, pl)
	local baseDist = math.Clamp(cv_dist:GetFloat(), 20, 240)
	local baseSide = math.Clamp(cv_side:GetFloat(), -60, 60)
	local baseUp = math.Clamp(cv_up:GetFloat(), -30, 50)

	local distRatio = baseDist / 105
	local sideRatio = baseSide / 26
	local upRatio = baseUp / 12

	local dist = baseProfile.distance * distRatio
	local side = baseProfile.side * sideRatio
	local up = baseProfile.up * upRatio
	local forward = baseProfile.forward * distRatio

	-- 异形/体型较小的僵尸按包围半径与职业 CameraDistance 适配，避免偏出画面
	if pl:Team() == TEAM_UNDEAD then
		local ztab = pl.GetZombieClassTable and pl:GetZombieClassTable() or nil
		local zCamDist = ztab and tonumber(ztab.CameraDistance) or nil
		if zCamDist and zCamDist > 0 then
			dist = math.max(dist, zCamDist)
		end
		local br = pl:BoundingRadius()
		if br > 0 and br < 34 then
			local scale = math.Clamp(br / 34, 0.45, 1)
			side = side * scale
			up = up * scale
		end
	end

	return {
		distance = dist,
		side = side,
		up = up,
		forward = forward,
		fovOffset = baseProfile.fovOffset,
		followSmooth = baseProfile.followSmooth,
		rotationSmooth = baseProfile.rotationSmooth,
		swayAmount = baseProfile.swayAmount,
		swaySpeed = baseProfile.swaySpeed,
		mouseSway = baseProfile.mouseSway,
		moveSway = baseProfile.moveSway,
		lookAhead = baseProfile.lookAhead,
		lookAtUp = baseProfile.lookAtUp,
		lookAtCharacter = baseProfile.lookAtCharacter,
	}
end

local function lerpProfile(a, b, t)
	if t <= 0.001 then return a end
	if t >= 0.999 then return b end
	return {
		distance = Lerp(t, a.distance, b.distance),
		side = Lerp(t, a.side, b.side),
		up = Lerp(t, a.up, b.up),
		forward = Lerp(t, a.forward, b.forward),
		fovOffset = Lerp(t, a.fovOffset, b.fovOffset),
		followSmooth = Lerp(t, a.followSmooth, b.followSmooth),
		rotationSmooth = Lerp(t, a.rotationSmooth, b.rotationSmooth),
		swayAmount = Lerp(t, a.swayAmount, b.swayAmount),
		swaySpeed = Lerp(t, a.swaySpeed, b.swaySpeed),
		mouseSway = Lerp(t, a.mouseSway, b.mouseSway),
		moveSway = Lerp(t, a.moveSway, b.moveSway),
		lookAhead = Lerp(t, a.lookAhead, b.lookAhead),
		lookAtUp = Lerp(t, a.lookAtUp, b.lookAtUp),
		lookAtCharacter = (t >= 0.5) and b.lookAtCharacter or a.lookAtCharacter,
	}
end

local function getBlendedProfile(pl)
	local p = buildScaledProfile(PROFILES.normal, pl)
	if camState.sprintFrac > 0.001 then
		p = lerpProfile(p, buildScaledProfile(PROFILES.sprint, pl), camState.sprintFrac)
	end
	if camState.aimFrac > 0.001 then
		p = lerpProfile(p, buildScaledProfile(PROFILES.aim, pl), camState.aimFrac)
	end
	if camState.freelookFrac > 0.001 then
		p = lerpProfile(p, buildScaledProfile(PROFILES.freelook, pl), camState.freelookFrac)
	end
	return p
end

-- 重置平滑缓存（回第一人称、死亡、切队或 SCK 接管视角时调用）
function GM:ResetOTSCameraState()
	camState.camPos = nil
	camState.camAng = nil
	camState.aimFrac = 0
	camState.sprintFrac = 0
	camState.freelookFrac = 0
	camState.freelookActive = false
	camState.freelookLockedAng = nil
	camState.freeYaw = 0
	camState.freePitch = 0
	camState.freelookZoomTarget = 0
	camState.freelookZoomCurrent = 0
	camState.mouseVelX = 0
	camState.mouseVelY = 0
	self.LastOTSBlocked = false
end

-- 检查当前是否应使用统一第三人称摄像机
function GM:UseOverTheShoulder()
	if not self.OverTheShoulder or engine.IsPlayingDemo() then return false end
	if IsValid(MySelf) and isSCKPreviewActive(MySelf) then return false end
	return true
end

-- 切换第三人称视角（人类与僵尸共用，循环：第一人称 → 右肩 → 左肩 → 第一人称）
function GM:ToggleOTSCamera()
	if self.OverTheShoulder then
		if otsdesiredright == -1 then
			otsdesiredright = 0
			self.OverTheShoulder = false
			self.ZombieThirdPerson = false
			otscameraangles.roll = 0
			if IsValid(MySelf) then
				MySelf:SetEyeAngles(otscameraangles)
			end
			self:ResetOTSCameraState()
		else
			otsdesiredright = -1
		end
	else
		self.OverTheShoulder = true
		self.ZombieThirdPerson = true
		otsdesiredright = 1
		if IsValid(MySelf) then
			otscameraangles = MySelf:EyeAngles()
			otscameraangles.roll = 0
		end
		self:ResetOTSCameraState()
		camState.shoulderSign = 1
	end
end

-- 处理鼠标输入：普通模式更新相机视角，自由观察模式锁定角色朝向并 360° 环绕
function GM:InputMouseApplyOTS(cmd, x, y, ang)
	local flDown = isFreelookKeyDown()
	if flDown then
		if not camState.freelookActive then
			camState.freelookActive = true
			camState.freelookLockedAng = Angle(otscameraangles.p, otscameraangles.y, 0)
		end
		camState.freeYaw = math.NormalizeAngle(camState.freeYaw - x / 50)
		camState.freePitch = math.Clamp(camState.freePitch + y / 50, -FREELOOK_PITCH_LIMIT, FREELOOK_PITCH_LIMIT)
	else
		if camState.freelookActive then
			camState.freelookActive = false
			camState.freelookLockedAng = nil
			camState.freeYaw = 0
			camState.freePitch = 0
		end
		otscameraangles.pitch = math.Clamp(math.NormalizeAngle(otscameraangles.pitch + y / 50), -89, 89)
		otscameraangles.yaw = math.NormalizeAngle(otscameraangles.yaw - x / 50)
		otscameraangles.roll = ang.roll
	end

	-- 喂给 Onge 风格鼠标晃动（Mouse Sway）
	camState.mouseVelX = math.Clamp(camState.mouseVelX + x * 0.06, -320, 320)
	camState.mouseVelY = math.Clamp(camState.mouseVelY + y * 0.06, -320, 320)
end

-- 自由观察时滚轮缩放距离，并阻止误切武器
hook.Add("PlayerBindPress", "ZS_TPCam_FreelookWheel", function(pl, bind, pressed)
	if not pressed or pl ~= LocalPlayer() then return end
	if not GAMEMODE or not GAMEMODE:UseOverTheShoulder() then return end
	if not camState.freelookActive and not isFreelookKeyDown() then return end

	if bind == "invprev" then
		camState.freelookZoomTarget = math.Clamp((camState.freelookZoomTarget or 0) - cv_zoom_step:GetFloat(), -120, 140)
		return true
	elseif bind == "invnext" then
		camState.freelookZoomTarget = math.Clamp((camState.freelookZoomTarget or 0) + cv_zoom_step:GetFloat(), -120, 140)
		return true
	end
end)

-- 移动方向校正与低血量/惊吓镜头摇晃
function GM:CreateMoveOTS(cmd)
	if IsValid(MySelf) and MySelf:Team() == TEAM_HUMAN then
		local maxhealth = MySelf:GetMaxHealth()
		local threshold = MySelf.HasPalsy and maxhealth - 1 or maxhealth * 0.25
		local health = MySelf:Health()
		local frightened = MySelf:GetStatus("frightened")
		local gunsway = MySelf.GunSway

		if (health <= threshold or frightened or gunsway) and not GAMEMODE.ZombieEscape then
			local ft = math.min(FrameTime(), 0.1)
			if ft > 0 then
				staggerdir = (staggerdir + ft * 8 * VectorRand()):GetNormalized()
				local rate = MySelf:GetRateOfPalsy(ft, frightened, health, threshold, gunsway)
				otscameraangles.pitch = math.Clamp(otscameraangles.pitch + staggerdir.z * rate, -89, 89)
				otscameraangles.yaw = math.NormalizeAngle(otscameraangles.yaw + staggerdir.x * rate)
			end
		end
	end

	-- 移动方向对齐相机朝向（无论人类或僵尸、是否自由观察）
	local refYaw = camState.freelookActive and camState.freelookLockedAng and camState.freelookLockedAng.y or otscameraangles.yaw
	local offsetyaw = refYaw - cmd:GetViewAngles().yaw
	local corrected = Vector(cmd:GetForwardMove(), cmd:GetSideMove(), 0)
	local sign = cmd:GetForwardMove() < 0
	local length = corrected:Length()
	if length > 0 then
		corrected = Angle(0, corrected:Angle().y - offsetyaw, 0):Forward()
		cmd:SetForwardMove(math.Clamp(corrected.x * length, sign and -length or 0, length))
		cmd:SetSideMove(corrected.y * length)
	end
end

local myteam = 0
local function IgnoreTeam(ent)
	return not (ent:IsPlayer() and ent:Team() == myteam)
end

-- 核心第三人称视图计算（人类与僵尸共用）
-- 返回期望 FOV（nil 表示保持传入 FOV）
function GM:CalcViewOTS(pl, origin, angles, fov, znear, zfar)
	if not IsValid(pl) or isSCKPreviewActive(pl) then
		self:ResetOTSCameraState()
		return fov
	end

	local curTeam = pl:Team()
	if camState.lastTeam ~= curTeam then
		camState.lastTeam = curTeam
		self:ResetOTSCameraState()
		otscameraangles = Angle(angles.p, angles.y, 0)
	end

	local dt = math.Clamp(FrameTime(), 0, 0.1)
	local smoothOn = cv_smooth:GetBool()
	local swayOn = cv_sway:GetBool()

	-- 鼠标晃动指数衰减
	local swayDecay = math.exp(-12 * dt)
	camState.mouseVelX = camState.mouseVelX * swayDecay
	camState.mouseVelY = camState.mouseVelY * swayDecay

	-- 实时检测自由观察按键状态（兼容没触发鼠标移动时的按键松开）
	local flDown = isFreelookKeyDown()
	if not flDown and camState.freelookActive then
		camState.freelookActive = false
		camState.freelookLockedAng = nil
		camState.freeYaw = 0
		camState.freePitch = 0
	elseif flDown and not camState.freelookActive then
		camState.freelookActive = true
		camState.freelookLockedAng = Angle(otscameraangles.p, otscameraangles.y, 0)
	end

	-- 决定当前状态权重
	local aimActive = (not camState.freelookActive) and isPlayerAiming(pl)
	local moving = pl:GetVelocity():Length2D() > 15
	local shiftDown = pl.KeyDown and pl:KeyDown(IN_SPEED)
	local sprintActive = (not camState.freelookActive) and (not aimActive) and shiftDown and moving
	local targetShoulder = (otsdesiredright >= 0) and 1 or -1

	if smoothOn then
		camState.aimFrac = approachFloat(camState.aimFrac, aimActive and 1 or 0, BLEND_AIM_SPEED, dt)
		camState.sprintFrac = approachFloat(camState.sprintFrac, sprintActive and 1 or 0, BLEND_SPRINT_SPEED, dt)
		camState.freelookFrac = approachFloat(camState.freelookFrac, camState.freelookActive and 1 or 0, BLEND_FREELOOK_SPEED, dt)
		camState.shoulderSign = approachFloat(camState.shoulderSign, targetShoulder, BLEND_SHOULDER_SPEED, dt)
	else
		camState.aimFrac = aimActive and 1 or 0
		camState.sprintFrac = sprintActive and 1 or 0
		camState.freelookFrac = camState.freelookActive and 1 or 0
		camState.shoulderSign = targetShoulder
	end

	local p = getBlendedProfile(pl)
	p.side = p.side * camState.shoulderSign

	-- 自由观察滚轮缩放平滑收敛
	if not camState.freelookActive then
		camState.freelookZoomTarget = 0
	end
	camState.freelookZoomCurrent = approachFloat(camState.freelookZoomCurrent, camState.freelookZoomTarget, ZOOM_SMOOTH_SPEED, dt)
	if math.abs(camState.freelookZoomCurrent) > 0.001 then
		p.distance = math.Clamp(p.distance + camState.freelookZoomCurrent, FREELOOK_ZOOM_MIN, FREELOOK_ZOOM_MAX)
	end

	-- 视角基角 + 自由观察 360° 偏移
	local orbitT = camState.freelookFrac
	local baseView = (camState.freelookActive and camState.freelookLockedAng) or otscameraangles
	local camPitchLimit = Lerp(orbitT, 78, FREELOOK_PITCH_LIMIT)
	local camInputAng = Angle(math.Clamp(baseView.p or 0, -78, 78), baseView.y or 0, 0)
	local orbitBasePitch = Lerp(orbitT, camInputAng.p, 0)
	local blendedFreeYaw = camState.freeYaw * orbitT
	local blendedFreePitch = camState.freePitch * orbitT

	local offsetAng = Angle(
		math.Clamp(orbitBasePitch + blendedFreePitch, -camPitchLimit, camPitchLimit),
		math.NormalizeAngle(camInputAng.y + blendedFreeYaw),
		0
	)

	local eyepos = Vector(origin.x, origin.y, origin.z)
	local neck = getNeckAnchor(pl, eyepos)

	-- Onge 风格呼吸 / 移动 / 鼠标晃动
	local speedFrac = math.Clamp(pl:GetVelocity():Length2D() / math.max(pl:GetWalkSpeed(), 1), 0, 2)
	local t = CurTime() * (p.swaySpeed or 2.5)
	local swayX = swayOn and (math.sin(t * 0.73) * p.swayAmount) or 0
	local swayY = swayOn and (math.cos(t * 0.97) * p.swayAmount * 0.55) or 0
	local swayZ = swayOn and (math.sin(t * 1.21) * p.swayAmount * 0.35) or 0
	local mouseX = swayOn and math.Clamp(camState.mouseVelX * p.mouseSway, -18, 18) or 0
	local mouseY = swayOn and math.Clamp(camState.mouseVelY * p.mouseSway, -18, 18) or 0
	local moveSway = swayOn and (p.moveSway * speedFrac) or 0

	local targetPos = neck
		+ offsetAng:Forward() * (-p.distance + p.forward - mouseY * 0.025)
		+ offsetAng:Right() * (p.side + swayX + mouseX * 0.025)
		+ offsetAng:Up() * (p.up + swayY + moveSway + swayZ)

	-- 墙体防穿模 Hull 检测
	if cv_collision:GetBool() then
		local tr = util.TraceHull({
			start = neck + Vector(0, 0, 3),
			endpos = targetPos,
			mins = COLLISION_MINS,
			maxs = COLLISION_MAXS,
			filter = pl,
			mask = MASK_SOLID_BRUSHONLY,
		})
		if tr.Hit then
			targetPos = tr.HitPos + tr.HitNormal * COLLISION_RADIUS
		end
	end

	-- 注视目标（自由观察时环绕角色中心，常规模式注视前方远点实现肩部准星收敛）
	local forwardTarget = neck + camInputAng:Forward() * (p.lookAhead > 0 and p.lookAhead or 1000) + camInputAng:Up() * (p.lookAtUp or 4)
	local charTarget = neck + Vector(0, 0, p.lookAtUp or 4)
	local lookTarget = LerpVector(orbitT, forwardTarget, charTarget)

	local targetAng = (lookTarget - targetPos):Angle()
	if swayOn then
		targetAng.p = targetAng.p + math.Clamp(-mouseY * 0.015, -2, 2)
		targetAng.r = targetAng.r + math.Clamp(-mouseX * 0.025, -1.5, 1.5)
	end
	targetAng:Normalize()

	if smoothOn then
		local nextPos = lerpVecSmooth(camState.camPos, targetPos, p.followSmooth, dt)
		if cv_instant_z:GetBool() then
			-- 水平保留平滑观感，垂直 Z 轴直接跟手，蹲起与第一人称同速
			nextPos.z = targetPos.z
		end
		camState.camPos = nextPos
		camState.camAng = lerpAngSmooth(camState.camAng, targetAng, p.rotationSmooth, dt)
	else
		camState.camPos = Vector(targetPos.x, targetPos.y, targetPos.z)
		camState.camAng = Angle(targetAng.p, targetAng.y, targetAng.r)
	end

	-- 准星收敛与遮挡检测（仅在非自由观察时旋转角色瞄准屏幕中心）
	eyepos = pl:EyePos()
	if not camState.freelookActive and orbitT < 0.1 then
		myteam = curTeam
		TRACE_CROSSHAIR.start = camState.camPos
		TRACE_CROSSHAIR.endpos = camState.camPos + camState.camAng:Forward() * 32768
		TRACE_CROSSHAIR.filter = IgnoreTeam
		local crosshair_tr = util.TraceLine(TRACE_CROSSHAIR)
		local crosshair_pos = crosshair_tr.HitPos

		if crosshair_pos:DistToSqr(eyepos) > 1 then
			local desired_angles = (crosshair_pos - eyepos):Angle()
			desired_angles.yaw = math.ApproachAngle(otscameraangles.yaw, desired_angles.yaw, MAX_AIM_YAW_DIFF)
			pl:SetEyeAngles(desired_angles)
		end

		if curTeam == TEAM_HUMAN then
			local blockTr = util.TraceLine({
				start = eyepos,
				endpos = crosshair_pos,
				filter = pl,
				mask = MASK_SOLID_BRUSHONLY,
			})
			GAMEMODE.LastOTSBlocked = blockTr.Fraction <= 0.5
		else
			GAMEMODE.LastOTSBlocked = false
		end
	else
		GAMEMODE.LastOTSBlocked = false
	end

	origin:Set(camState.camPos)
	angles:Set(camState.camAng)

	-- FOV 计算：0 表示跟随游戏/武器默认（瞄准镜 FOV < 60 时不干扰）
	local fovSetting = cv_fov:GetFloat()
	if fovSetting >= 35 and fovSetting <= 120 then
		return math.Clamp(fovSetting + p.fovOffset, 35, 120)
	elseif fov and fov >= 60 then
		return math.Clamp(fov + p.fovOffset * 0.5, 45, 120)
	end
	return fov
end
