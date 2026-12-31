-- ============================================================================
-- swep_construction_kit/menu/tpik.lua - SCK 经典面板 TPIK 标签页（客户端）
-- 参考 Onge's TPIK Tools 的交互与目标划分，适配 ZS 的 ARC9 移植版 cl_tpik.lua
-- 及 gamemode/sck/sh_sck_studio.lua 数据基础层。
-- ============================================================================

local wep = GetSCKSWEP(LocalPlayer())
if not IsValid(wep) then return end

local ptpik = wep.ptpik
if not IsValid(ptpik) then return end

local hasStudio = ZSSCKStudio ~= nil

local function default_pose()
	if hasStudio and ZSSCKStudio.DefaultPose then
		return ZSSCKStudio.DefaultPose()
	end
	return {
		smoothing = 0.18,
		holdtype = "",
		fixHelpers = true,
		parentSpine = false,
		scale = 1,
		sightOffset = Vector(0, 0, 0),
		states = {
			idle = { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), bones = {} },
			ironsights = { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), bones = {} },
			reload = { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), bones = {} },
		},
	}
end

local function normalize_pose(pose, imported)
	if hasStudio and ZSSCKStudio.NormalizePose then
		return ZSSCKStudio.NormalizePose(pose, imported)
	end
	return pose or default_pose()
end

local function copy_val(v)
	if hasStudio and ZSSCKStudio.Copy then
		return ZSSCKStudio.Copy(v)
	end
	if isvector(v) then return Vector(v.x, v.y, v.z) end
	if isangle(v) then return Angle(v.p, v.y, v.r) end
	if istable(v) then return table.Copy(v) end
	return v
end

local function is_zero_vec(v)
	return not v or (math.abs(v.x or 0) < 0.0005 and math.abs(v.y or 0) < 0.0005 and math.abs(v.z or 0) < 0.0005)
end

local function is_zero_ang(a)
	return not a or (math.abs(a.p or 0) < 0.0005 and math.abs(a.y or 0) < 0.0005 and math.abs(a.r or 0) < 0.0005)
end

local function pose_has_manual_offset(pose)
	if not pose then return false end
	if pose.parentSpine then return true end
	if math.abs((pose.scale or 1) - 1) > 0.0005 then return true end
	if not is_zero_vec(pose.sightOffset) then return true end
	if pose.states then
		for _, st in pairs(pose.states) do
			if st and (not is_zero_vec(st.pos) or not is_zero_ang(st.ang)) then
				return true
			end
		end
	end
	return false
end

local function sync_world_offset()
	-- 仅当武器自带显式 WorldModelOffset 或主动勾选 Spine4 锚定时才写入手动锚定；
	-- 普通 bonemerge 武器保持 WorldModelOffset = nil，由 cl_tpik 叠加增量微调（0→0.001 连续无跳变）
	if wep._sckExplicitManual or (wep.ZSTPIKPose and wep.ZSTPIKPose.parentSpine) then
		if hasStudio and ZSSCKStudio.PoseToWorldModelOffset then
			wep.WorldModelOffset = ZSSCKStudio.PoseToWorldModelOffset(wep.ZSTPIKPose)
		else
			local idle = wep.ZSTPIKPose.states.idle
			local sight = wep.ZSTPIKPose.states.ironsights
			wep.WorldModelOffset = {
				Pos = copy_val(idle.pos),
				Ang = copy_val(idle.ang),
				TPIKPos = copy_val(sight.pos),
				TPIKAng = copy_val(sight.ang),
				Scale = wep.ZSTPIKPose.scale or 1,
				TPIKPosSightOffset = copy_val(wep.ZSTPIKPose.sightOffset),
			}
		end
		wep.TPIKParentToSpine4 = wep.ZSTPIKPose.parentSpine and true or false
		wep.save_data.WorldModelOffset = copy_val(wep.WorldModelOffset)
	else
		wep.WorldModelOffset = nil
		wep.ZS_TPIK_EffectiveOffset = nil
		wep.TPIKParentToSpine4 = false
		wep.save_data.WorldModelOffset = nil
	end
	wep.save_data.ZSTPIKPose = copy_val(wep.ZSTPIKPose)
end

-- 初始化当前武器上的 TPIK 姿态（兼容旧存档只有 WorldModelOffset 的情况）
if not wep.ZSTPIKPose then
	wep.ZSTPIKPose = normalize_pose(nil, {
		WorldModelOffset = wep.WorldModelOffset or (wep.save_data and wep.save_data.WorldModelOffset),
		TPIKParentToSpine4 = wep.TPIKParentToSpine4,
	})
else
	wep.ZSTPIKPose = normalize_pose(wep.ZSTPIKPose)
end

local STATES = {
	{ id = "idle", label = "待机 (idle)" },
	{ id = "ironsights", label = "开镜 (ironsights)" },
	{ id = "reload", label = "换弹 (reload)" },
}

-- 编辑目标（覆盖武器本体、躯干/头颈、双侧锁骨/大臂/小臂/尺骨/腕/手与十指根节）
local EDIT_TARGETS = {
	{ id = "Weapon", short = "武器", label = "Weapon (武器本体)" },
	{ id = "Pelvis", short = "骨盆", label = "骨盆 Pelvis (Bip01_Pelvis)", bone = "ValveBiped.Bip01_Pelvis" },
	{ id = "Spine", short = "腰椎", label = "腰椎 Spine (Bip01_Spine)", bone = "ValveBiped.Bip01_Spine" },
	{ id = "Spine1", short = "下胸", label = "下胸 Spine1 (Bip01_Spine1)", bone = "ValveBiped.Bip01_Spine1" },
	{ id = "Spine2", short = "中胸", label = "中胸 Spine2 (Bip01_Spine2)", bone = "ValveBiped.Bip01_Spine2" },
	{ id = "Spine4", short = "上胸", label = "上胸 Spine4 (Bip01_Spine4)", bone = "ValveBiped.Bip01_Spine4" },
	{ id = "Neck", short = "颈部", label = "颈部 Neck (Bip01_Neck1)", bone = "ValveBiped.Bip01_Neck1" },
	{ id = "Head", short = "头部", label = "头部 Head (Bip01_Head1)", bone = "ValveBiped.Bip01_Head1" },
	-- 右臂（主手 / 持枪手）
	{ id = "R_Clavicle", short = "右锁骨", label = "右锁骨/肩带 R_Clavicle", bone = "ValveBiped.Bip01_R_Clavicle" },
	{ id = "R_UpperArm", short = "右大臂", label = "右大臂/右肩 R_UpperArm", bone = "ValveBiped.Bip01_R_UpperArm" },
	{ id = "R_Forearm", short = "右小臂", label = "右小臂 R_Forearm", bone = "ValveBiped.Bip01_R_Forearm" },
	{ id = "R_Ulna", short = "右尺骨", label = "右尺骨辅助 R_Ulna", bone = "ValveBiped.Bip01_R_Ulna" },
	{ id = "R_Wrist", short = "右腕", label = "右腕辅助 R_Wrist", bone = "ValveBiped.Bip01_R_Wrist" },
	{ id = "RightHand", short = "右手", label = "右手 R_Hand", bone = "ValveBiped.Bip01_R_Hand" },
	-- 左臂（副手 / 护木手）
	{ id = "L_Clavicle", short = "左锁骨", label = "左锁骨/肩带 L_Clavicle", bone = "ValveBiped.Bip01_L_Clavicle" },
	{ id = "L_UpperArm", short = "左大臂", label = "左大臂/左肩 L_UpperArm", bone = "ValveBiped.Bip01_L_UpperArm" },
	{ id = "L_Forearm", short = "左小臂", label = "左小臂 L_Forearm", bone = "ValveBiped.Bip01_L_Forearm" },
	{ id = "L_Ulna", short = "左尺骨", label = "左尺骨辅助 L_Ulna", bone = "ValveBiped.Bip01_L_Ulna" },
	{ id = "L_Wrist", short = "左腕", label = "左腕辅助 L_Wrist", bone = "ValveBiped.Bip01_L_Wrist" },
	{ id = "LeftHand", short = "左手", label = "左手 L_Hand", bone = "ValveBiped.Bip01_L_Hand" },
	-- 右手五指根节
	{ id = "R_Finger0", short = "右拇指", label = "右拇指 R_Finger0", bone = "ValveBiped.Bip01_R_Finger0" },
	{ id = "R_Finger1", short = "右食指", label = "右食指 R_Finger1", bone = "ValveBiped.Bip01_R_Finger1" },
	{ id = "R_Finger2", short = "右中指", label = "右中指 R_Finger2", bone = "ValveBiped.Bip01_R_Finger2" },
	{ id = "R_Finger3", short = "右无名指", label = "右无名指 R_Finger3", bone = "ValveBiped.Bip01_R_Finger3" },
	{ id = "R_Finger4", short = "右小指", label = "右小指 R_Finger4", bone = "ValveBiped.Bip01_R_Finger4" },
	-- 左手五指根节
	{ id = "L_Finger0", short = "左拇指", label = "左拇指 L_Finger0", bone = "ValveBiped.Bip01_L_Finger0" },
	{ id = "L_Finger1", short = "左食指", label = "左食指 L_Finger1", bone = "ValveBiped.Bip01_L_Finger1" },
	{ id = "L_Finger2", short = "左中指", label = "左中指 L_Finger2", bone = "ValveBiped.Bip01_L_Finger2" },
	{ id = "L_Finger3", short = "左无名指", label = "左无名指 L_Finger3", bone = "ValveBiped.Bip01_L_Finger3" },
	{ id = "L_Finger4", short = "左小指", label = "左小指 L_Finger4", bone = "ValveBiped.Bip01_L_Finger4" },
}

-- 快捷选骨按钮（开镜调姿最高频的 8 个部位）
local QUICK_TARGETS = {
	{ id = "Weapon", label = "武器" },
	{ id = "Spine4", label = "上胸" },
	{ id = "R_UpperArm", label = "右肩" },
	{ id = "R_Forearm", label = "右小臂" },
	{ id = "RightHand", label = "右手" },
	{ id = "L_UpperArm", label = "左肩" },
	{ id = "L_Forearm", label = "左小臂" },
	{ id = "LeftHand", label = "左手" },
}

local HOLDTYPE_OPTIONS = {
	{ value = "", label = "自动 / 不覆盖" },
	{ value = "normal", label = "normal" },
	{ value = "passive", label = "passive / holstered" },
	{ value = "pistol", label = "pistol" },
	{ value = "revolver", label = "revolver" },
	{ value = "smg", label = "smg" },
	{ value = "ar2", label = "ar2 / rifle" },
	{ value = "shotgun", label = "shotgun" },
	{ value = "rpg", label = "rpg" },
	{ value = "crossbow", label = "crossbow" },
	{ value = "grenade", label = "grenade" },
	{ value = "melee", label = "melee" },
	{ value = "melee2", label = "melee2" },
	{ value = "knife", label = "knife" },
	{ value = "duel", label = "duel" },
	{ value = "slam", label = "slam" },
	{ value = "physgun", label = "physgun" },
	{ value = "camera", label = "camera" },
	{ value = "magic", label = "magic" },
	{ value = "fist", label = "fist" },
}

local PRESET_DIR = "swep_construction_kit/tpik"
local undoStack = (hasStudio and ZSSCKStudio.NewUndo) and ZSSCKStudio.NewUndo() or nil
local activeState = "idle"
local activeTarget = EDIT_TARGETS[1]
local syncingUI = false
local lastUndoTime = 0

local function to_vec(v)
	if isvector(v) then return Vector(v.x, v.y, v.z) end
	if istable(v) then return Vector(tonumber(v.x) or 0, tonumber(v.y) or 0, tonumber(v.z) or 0) end
	return Vector(0, 0, 0)
end

local function to_ang(a)
	if isangle(a) then return Angle(a.p, a.y, a.r) end
	if istable(a) then return Angle(tonumber(a.p) or 0, tonumber(a.y) or 0, tonumber(a.r) or 0) end
	return Angle(0, 0, 0)
end

local function pose_to_json_table(pose)
	pose = normalize_pose(pose)
	local out = {
		smoothing = pose.smoothing or 0.18,
		holdtype = pose.holdtype or "",
		fixHelpers = pose.fixHelpers ~= false,
		parentSpine = pose.parentSpine and true or false,
		scale = pose.scale or 1,
		sightOffset = { x = pose.sightOffset.x, y = pose.sightOffset.y, z = pose.sightOffset.z },
		states = {},
	}
	for name, st in pairs(pose.states or {}) do
		local bones = {}
		for bname, bmod in pairs(st.bones or {}) do
			local bp = to_vec(bmod.pos)
			local ba = to_ang(bmod.ang)
			bones[bname] = {
				pos = { x = bp.x, y = bp.y, z = bp.z },
				ang = { p = ba.p, y = ba.y, r = ba.r },
			}
		end
		local sp = to_vec(st.pos)
		local sa = to_ang(st.ang)
		out.states[name] = {
			pos = { x = sp.x, y = sp.y, z = sp.z },
			ang = { p = sa.p, y = sa.y, r = sa.r },
			bones = bones,
		}
	end
	return out
end

local function json_table_to_pose(tbl)
	local pose = default_pose()
	if not istable(tbl) then return pose end
	pose.smoothing = tonumber(tbl.smoothing) or pose.smoothing
	pose.holdtype = tostring(tbl.holdtype or "")
	pose.fixHelpers = tbl.fixHelpers ~= false
	pose.parentSpine = tbl.parentSpine and true or false
	pose.scale = tonumber(tbl.scale) or 1
	pose.sightOffset = to_vec(tbl.sightOffset)
	if istable(tbl.states) then
		for name, st in pairs(tbl.states) do
			if istable(st) then
				local bones = {}
				if istable(st.bones) then
					for bname, bmod in pairs(st.bones) do
						if istable(bmod) then
							bones[bname] = {
								pos = to_vec(bmod.pos),
								ang = to_ang(bmod.ang),
							}
						end
					end
				end
				pose.states[name] = {
					pos = to_vec(st.pos),
					ang = to_ang(st.ang),
					bones = bones,
				}
			end
		end
	end
	return normalize_pose(pose)
end

local function get_state_tbl(stateId)
	wep.ZSTPIKPose.states = wep.ZSTPIKPose.states or {}
	local st = wep.ZSTPIKPose.states[stateId]
	if not st then
		st = { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), bones = {} }
		wep.ZSTPIKPose.states[stateId] = st
	end
	st.pos = st.pos or Vector(0, 0, 0)
	st.ang = st.ang or Angle(0, 0, 0)
	st.bones = st.bones or {}
	return st
end

local function get_target_data(stateId, target)
	local st = get_state_tbl(stateId)
	if not target or target.id == "Weapon" then
		return st
	end
	local boneData = st.bones[target.bone]
	if not boneData then
		boneData = { pos = Vector(0, 0, 0), ang = Angle(0, 0, 0) }
		st.bones[target.bone] = boneData
	end
	boneData.pos = boneData.pos or Vector(0, 0, 0)
	boneData.ang = boneData.ang or Angle(0, 0, 0)
	return boneData
end

local function push_undo(force)
	if not (undoStack and ZSSCKStudio.PushUndo) then return end
	local now = CurTime()
	if not force and (now - lastUndoTime) < 0.35 then return end
	lastUndoTime = now
	ZSSCKStudio.PushUndo(undoStack, copy_val(wep.ZSTPIKPose))
end

local function make_category(title, expanded)
	local cat = vgui.Create("DCollapsibleCategory", ptpik)
	cat:SetLabel(title)
	cat:SetExpanded(expanded ~= false)
	cat:Dock(TOP)
	cat:DockMargin(0, 0, 0, 6)

	local body = vgui.Create("DPanel", cat)
	body:SetDrawBackground(false)
	body:DockPadding(6, 4, 6, 6)
	body.PerformLayout = function(self)
		self:SizeToChildren(false, true)
	end
	cat:SetContents(body)
	return body
end

local function make_slider(parent, text, minv, maxv, decimals, value, onChange)
	local s = vgui.Create("DNumSlider", parent)
	s:SetText(text)
	s:SetMin(minv)
	s:SetMax(maxv)
	s:SetDecimals(decimals or 3)
	s:SetValue(value or 0)
	s:SetTall(22)
	s:Dock(TOP)
	s:DockMargin(0, 0, 0, 2)
	s.OnValueChanged = function(_, val)
		if syncingUI then return end
		onChange(tonumber(val) or 0)
	end
	return s
end

local function make_row(parent, tall)
	local row = vgui.Create("DPanel", parent)
	row:SetDrawBackground(false)
	row:SetTall(tall or 24)
	row:Dock(TOP)
	row:DockMargin(0, 0, 0, 4)
	return row
end

local statusLabel = vgui.Create("DLabel", ptpik)
statusLabel:SetText("提示：开启下方预览并切到第三人称，即可实时调整 TPIK 姿态。")
statusLabel:SetWrap(true)
statusLabel:SetTall(30)
statusLabel:SetTextColor(Color(215, 225, 235))
statusLabel:Dock(TOP)
statusLabel:DockMargin(0, 0, 0, 6)

local function set_status(msg)
	if IsValid(statusLabel) then
		statusLabel:SetText(msg)
	end
end

-- ============================================================================
-- 1 预览与全局 TPIK 参数（直接映射 cl_tpik.lua 的 ConVar）
-- ============================================================================
local secRuntime = make_category("预览与全局开关（cl_tpik）", true)

local previewCheck = vgui.Create("DCheckBoxLabel", secRuntime)
previewCheck:SetText("在 SCK 第三人称预览 TPIK（使用当前世界模型）")
if wep.TPIKPreview then
	wep.WorldModelMirror = wep.CurWorldModel
	wep.ZS_TPIK_PreviewState = wep.ZS_TPIK_PreviewState or activeState
end
previewCheck:SetValue(wep.TPIKPreview and 1 or 0)
previewCheck:Dock(TOP)
previewCheck:DockMargin(0, 0, 0, 4)
previewCheck.OnChange = function(_, checked)
	wep.TPIKPreview = checked
	if checked then
		wep.WorldModelMirror = wep.CurWorldModel
		wep.ZS_TPIK_PreviewState = activeState
		wep.ZS_TPIK_IKCache = nil
		wep.ZS_TPIK_PoseSmooth = nil
		sync_world_offset()
		set_status("已开启 SCK TPIK 预览（请切换到第三人称查看）")
	else
		wep.ZS_TPIK_PreviewState = nil
		wep.WorldModelMirror = nil
		wep.ZS_TPIK_IKCache = nil
		wep.ZS_TPIK_PoseSmooth = nil
		wep.ZS_TPIK_EffectiveOffset = nil
		if IsValid(wep.ZS_TPIK_Mirror) then
			wep.ZS_TPIK_Mirror:Remove()
			wep.ZS_TPIK_Mirror = nil
		end
		if IsValid(LocalPlayer()) then
			LocalPlayer():InvalidateBoneCache()
		end
		set_status("已关闭 SCK TPIK 预览")
	end
end

local function make_cvar_check(parent, label, cvarName)
	local c = vgui.Create("DCheckBoxLabel", parent)
	c:SetText(label)
	c:SetConVar(cvarName)
	c:Dock(TOP)
	c:DockMargin(0, 0, 0, 3)
	return c
end

make_cvar_check(secRuntime, "启用第三人称 TPIK (zs_tpik)", "zs_tpik")
make_cvar_check(secRuntime, "对其他玩家启用 (zs_tpik_others)", "zs_tpik_others")
make_cvar_check(secRuntime, "开镜上身俯仰追踪 (zs_tpik_spinepitch)", "zs_tpik_spinepitch")
make_cvar_check(secRuntime, "绘制 IK 调试线 (zs_tpik_debug，需 developer 1)", "zs_tpik_debug")

local function make_cvar_slider(parent, label, cvarName, minv, maxv, dec)
	local s = vgui.Create("DNumSlider", parent)
	s:SetText(label)
	s:SetMin(minv)
	s:SetMax(maxv)
	s:SetDecimals(dec or 0)
	s:SetConVar(cvarName)
	s:SetTall(22)
	s:Dock(TOP)
	s:DockMargin(0, 0, 0, 2)
	return s
end

make_cvar_slider(secRuntime, "本地解算频率上限", "zs_tpik_framerate_local", 10, 150, 0)
make_cvar_slider(secRuntime, "他人解算频率上限", "zs_tpik_framerate_others", 5, 150, 0)
make_cvar_slider(secRuntime, "他人最大距离 (0=不限)", "zs_tpik_distance", 0, 5000, 0)

local diagRow = make_row(secRuntime, 24)
local statusBtn = vgui.Create("DButton", diagRow)
statusBtn:SetText("打印状态 (zs_tpik_status)")
statusBtn:SetWide(190)
statusBtn:Dock(LEFT)
statusBtn.DoClick = function()
	RunConsoleCommand("zs_tpik_status")
	set_status("已输出 TPIK 状态到控制台")
end

local anchorBtn = vgui.Create("DButton", diagRow)
anchorBtn:SetText("校准起点 (zs_tpik_anchor)")
anchorBtn:Dock(FILL)
anchorBtn:DockMargin(6, 0, 0, 0)
anchorBtn.DoClick = function()
	RunConsoleCommand("zs_tpik_anchor")
	set_status("已请求输出 WorldModelOffset 起始参考值到控制台")
end

-- ============================================================================
-- 1.5 第三人称预览相机（统一融合：颈部锚点参数模型 + 360° 自由环绕）
-- ============================================================================
local secCam = make_category("第三人称预览相机（统一视角）", true)

local camTopRow = make_row(secCam, 24)
local camToggleBtn = vgui.Create("DButton", camTopRow)
camToggleBtn:SetText("切换第三人称")
camToggleBtn:SetWide(110)
camToggleBtn:Dock(LEFT)
camToggleBtn.DoClick = function()
	RunConsoleCommand("swepck_togglethirdperson")
end

local camResetBtn = vgui.Create("DButton", camTopRow)
camResetBtn:SetText("复位视角")
camResetBtn:Dock(FILL)
camResetBtn:DockMargin(6, 0, 0, 0)

local freeLookCheck = vgui.Create("DCheckBoxLabel", secCam)
freeLookCheck:SetText("自由观察（锁定角色朝向，可 360° 环绕观察）")
freeLookCheck:SetConVar("sck_tpcam_freelook")
freeLookCheck:Dock(TOP)
freeLookCheck:DockMargin(0, 2, 0, 2)
freeLookCheck.OnChange = function(_, checked)
	if checked then
		local ang = LocalPlayer():EyeAngles()
		wep.TPIKLockViewAng = Angle(ang.p, ang.y, 0)
		set_status("已锁定角色朝向：开窗右键拖动环绕，收窗直接移鼠标环绕")
	else
		wep.TPIKLockViewAng = nil
		set_status("已解除角色朝向锁定")
	end
end

local camHint = vgui.Create("DLabel", secCam)
camHint:SetText("提示：滚轮缩放距离；开窗右键拖动环绕 / E+右键缩放；收窗开自由观察直接移鼠标环绕。")
camHint:SetWrap(true)
camHint:SetTall(26)
camHint:SetTextColor(Color(196, 202, 212))
camHint:Dock(TOP)
camHint:DockMargin(0, 0, 0, 4)

local function apply_cam_preset(dist, side, up, fwd, fov, orbitYaw, orbitPitch)
	RunConsoleCommand("sck_tpcam_dist", tostring(dist))
	RunConsoleCommand("sck_tpcam_side", tostring(side))
	RunConsoleCommand("sck_tpcam_up", tostring(up))
	RunConsoleCommand("sck_tpcam_fwd", tostring(fwd))
	RunConsoleCommand("sck_tpcam_fov", tostring(fov))
	RunConsoleCommand("sck_tpcam_orbit_yaw", tostring(orbitYaw or 0))
	RunConsoleCommand("sck_tpcam_orbit_pitch", tostring(orbitPitch or 0))
	wep.thirdPersonDis = dist
	wep._tpCamState = nil
end

camResetBtn.DoClick = function()
	apply_cam_preset(64, 0, 0, 0, 0, 0, 0)
end

local camPresetRow = make_row(secCam, 24)
local function make_preset_btn(parent, label, width, fn)
	local b = vgui.Create("DButton", parent)
	b:SetText(label)
	b:SetWide(width)
	b:Dock(LEFT)
	b:DockMargin(0, 0, 4, 0)
	b.DoClick = fn
	return b
end
make_preset_btn(camPresetRow, "右过肩", 78, function() apply_cam_preset(56, 16, 5, 0, 75, 0, 0) end)
make_preset_btn(camPresetRow, "左过肩", 78, function() apply_cam_preset(56, -16, 5, 0, 75, 0, 0) end)
local closeBtn = vgui.Create("DButton", camPresetRow)
closeBtn:SetText("武器近景")
closeBtn:Dock(FILL)
closeBtn.DoClick = function() apply_cam_preset(28, 10, -1, 2, 55, 0, 0) end

local camAngleRow = make_row(secCam, 24)
make_preset_btn(camAngleRow, "正面", 60, function() apply_cam_preset(64, 0, 0, 0, 70, 180, 0) end)
make_preset_btn(camAngleRow, "背面", 60, function() apply_cam_preset(64, 0, 0, 0, 70, 0, 0) end)
make_preset_btn(camAngleRow, "左侧", 60, function() apply_cam_preset(64, 0, 0, 0, 70, 90, 0) end)
make_preset_btn(camAngleRow, "右侧", 60, function() apply_cam_preset(64, 0, 0, 0, 70, -90, 0) end)
local topBtn = vgui.Create("DButton", camAngleRow)
topBtn:SetText("俯视")
topBtn:Dock(FILL)
topBtn.DoClick = function() apply_cam_preset(76, 0, 4, 0, 70, 180, 65) end

make_cvar_slider(secCam, "偏航 (Yaw)", "sck_tpcam_orbit_yaw", -180, 180, 1)
make_cvar_slider(secCam, "俯仰 (Pitch)", "sck_tpcam_orbit_pitch", -85, 85, 1)

local sCamDist = make_cvar_slider(secCam, "相机距离", "sck_tpcam_dist", 15, 300, 0)
local oldDistChange = sCamDist.OnValueChanged
sCamDist.OnValueChanged = function(self, val)
	if oldDistChange then oldDistChange(self, val) end
	wep.thirdPersonDis = math.Clamp(tonumber(val) or 64, 15, 300)
end
make_cvar_slider(secCam, "左右偏移 (Side)", "sck_tpcam_side", -60, 60, 1)
make_cvar_slider(secCam, "上下偏移 (Up)", "sck_tpcam_up", -40, 50, 1)
make_cvar_slider(secCam, "前后偏移 (Forward)", "sck_tpcam_fwd", -50, 50, 1)
make_cvar_slider(secCam, "预览 FOV (0=跟随)", "sck_tpcam_fov", 0, 120, 0)
make_cvar_slider(secCam, "位置跟随平滑", "sck_tpcam_follow_smooth", 1, 30, 0)
make_cvar_slider(secCam, "角度跟随平滑", "sck_tpcam_rot_smooth", 1, 30, 0)
make_cvar_check(secCam, "启用指数平滑 (sck_tpcam_smooth)", "sck_tpcam_smooth")
make_cvar_check(secCam, "墙体防穿模 (sck_tpcam_collision)", "sck_tpcam_collision")

-- ============================================================================
-- 2 姿态编辑（按状态 & 目标，兼容 WorldModelOffset + ZSTPIKPose）
-- ============================================================================
local secPose = make_category("姿态与骨骼编辑（WorldModelOffset / ZSTPIKPose）", true)

local stateRow = make_row(secPose, 24)
local stateLbl = vgui.Create("DLabel", stateRow)
stateLbl:SetText("状态:")
stateLbl:SetWide(42)
stateLbl:Dock(LEFT)

local stateBox = vgui.Create("DComboBox", stateRow)
stateBox:Dock(FILL)
for _, st in ipairs(STATES) do
	stateBox:AddChoice(st.label, st.id, st.id == activeState)
end

local targetRow = make_row(secPose, 24)
local targetLbl = vgui.Create("DLabel", targetRow)
targetLbl:SetText("目标:")
targetLbl:SetWide(42)
targetLbl:Dock(LEFT)

local targetBox = vgui.Create("DComboBox", targetRow)
targetBox:Dock(FILL)
for i, t in ipairs(EDIT_TARGETS) do
	targetBox:AddChoice(t.label, t.id, i == 1)
end

local quickRow = make_row(secPose, 22)
local function select_target_by_id(id)
	for i, t in ipairs(EDIT_TARGETS) do
		if t.id == id then
			activeTarget = t
			targetBox:ChooseOptionID(i)
			return
		end
	end
end
for i, qt in ipairs(QUICK_TARGETS) do
	local qb = vgui.Create("DButton", quickRow)
	qb:SetText(qt.label)
	qb:SetTall(20)
	qb:Dock(LEFT)
	qb:DockMargin(0, 0, i < #QUICK_TARGETS and 3 or 0, 0)
	qb:SetWide(42)
	qb.DoClick = function()
		select_target_by_id(qt.id)
	end
end
quickRow.PerformLayout = function(self, w)
	local kids = self:GetChildren()
	local n = #kids
	if n == 0 then return end
	local gap = 3
	local bw = math.max(28, math.floor((w - gap * (n - 1)) / n))
	for i, k in ipairs(kids) do
		k:SetWide(i == n and math.max(28, w - (bw + gap) * (n - 1)) or bw)
	end
end

local cvBoneHL = CreateClientConVar("sck_tpik_bone_hl", "1", true, false, "SCK 姿态编辑时高亮当前目标骨骼", 0, 1)
local cvBoneRange = CreateClientConVar("sck_tpik_bone_range", "1", true, false, "SCK 姿态编辑时在人物表面显示影响热力范围", 0, 1)

local hlOptRow = make_row(secPose, 20)
local hlCheck = vgui.Create("DCheckBoxLabel", hlOptRow)
hlCheck:SetText("高亮骨骼与连线")
hlCheck:SetConVar("sck_tpik_bone_hl")
hlCheck:SizeToContents()
hlCheck:Dock(LEFT)
hlCheck:DockMargin(0, 0, 14, 0)

local rangeCheck = vgui.Create("DCheckBoxLabel", hlOptRow)
rangeCheck:SetText("人物表面影响范围")
rangeCheck:SetConVar("sck_tpik_bone_range")
rangeCheck:SizeToContents()
rangeCheck:Dock(LEFT)

local targetInfoLabel = vgui.Create("DLabel", secPose)
targetInfoLabel:SetText("")
targetInfoLabel:SetWrap(true)
targetInfoLabel:SetTall(30)
targetInfoLabel:SetTextColor(Color(178, 214, 236))
targetInfoLabel:Dock(TOP)
targetInfoLabel:DockMargin(0, 0, 0, 4)

local function build_target_meta(target)
	if not target or target.id == "Weapon" then
		return {
			title = "Weapon 武器本体",
			scope = "影响武器模型表面位置/角度/缩放，并带动双手 IK 抓取。",
			surfaceGrip = { "ValveBiped.Bip01_R_Hand", "ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_L_Hand", "ValveBiped.Bip01_L_Forearm" },
		}
	end
	local id = target.id
	local meta = {
		title = target.short .. "  (" .. id .. ")",
		scope = "实时级联传播：旋转/平移此骨骼会同步带动其全部子骨骼与皮肤表面。",
	}
	if id == "Spine4" then
		meta.scope = "上胸级联带动双肩双臂/颈头；同时作为 TPIK ±38 钳制与 Spine4 锚定基准。"
		meta.showClamp = true
	elseif id == "L_UpperArm" or id == "L_Forearm" or id == "L_Clavicle" or id == "LeftHand" then
		meta.ikChain = { "ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand" }
	elseif id == "R_UpperArm" or id == "R_Forearm" or id == "R_Clavicle" or id == "RightHand" then
		meta.ikChain = { "ValveBiped.Bip01_R_UpperArm", "ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_R_Hand" }
	end
	return meta
end

local function update_target_info()
	if not IsValid(targetInfoLabel) then return end
	local meta = build_target_meta(activeTarget)
	targetInfoLabel:SetText(meta.scope or "")
end
update_target_info()

local sliders = {}
local function commit_edit()
	wep.ZSTPIKPose.states[activeState] = get_state_tbl(activeState)
	if wep.TPIKPreview then
		wep.WorldModelMirror = wep.CurWorldModel
		wep.ZS_TPIK_PreviewState = activeState
	end
	sync_world_offset()
end

sliders.px = make_slider(secPose, "Pos X", -30, 30, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).pos.x = v
	commit_edit()
end)
sliders.py = make_slider(secPose, "Pos Y", -30, 30, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).pos.y = v
	commit_edit()
end)
sliders.pz = make_slider(secPose, "Pos Z", -30, 30, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).pos.z = v
	commit_edit()
end)
sliders.ap = make_slider(secPose, "Pitch", -180, 180, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).ang.p = v
	commit_edit()
end)
sliders.ay = make_slider(secPose, "Yaw", -180, 180, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).ang.y = v
	commit_edit()
end)
sliders.ar = make_slider(secPose, "Roll", -180, 180, 3, 0, function(v)
	push_undo()
	get_target_data(activeState, activeTarget).ang.r = v
	commit_edit()
end)

-- ============================================================================
-- 3 武器全局姿态参数（缩放、平滑、持枪姿势、开镜抬枪偏移、锚点与辅助骨）
-- ============================================================================
local secGlobal = make_category("全局姿态参数", true)

local sScale = make_slider(secGlobal, "Weapon Scale (全局缩放)", 0.25, 2.5, 3, wep.ZSTPIKPose.scale or 1, function(v)
	push_undo()
	wep.ZSTPIKPose.scale = math.Clamp(v, 0.25, 2.5)
	commit_edit()
end)
local sSmooth = make_slider(secGlobal, "Smoothing (平滑)", 0, 0.95, 2, wep.ZSTPIKPose.smoothing or 0.18, function(v)
	push_undo()
	wep.ZSTPIKPose.smoothing = math.Clamp(v, 0, 0.95)
	commit_edit()
end)
local sSightX = make_slider(secGlobal, "Sight Offset X (开镜抬枪)", -15, 15, 3, wep.ZSTPIKPose.sightOffset.x, function(v)
	push_undo()
	wep.ZSTPIKPose.sightOffset.x = v
	commit_edit()
end)
local sSightY = make_slider(secGlobal, "Sight Offset Y (开镜抬枪)", -15, 15, 3, wep.ZSTPIKPose.sightOffset.y, function(v)
	push_undo()
	wep.ZSTPIKPose.sightOffset.y = v
	commit_edit()
end)
local sSightZ = make_slider(secGlobal, "Sight Offset Z (开镜抬枪)", -15, 15, 3, wep.ZSTPIKPose.sightOffset.z, function(v)
	push_undo()
	wep.ZSTPIKPose.sightOffset.z = v
	commit_edit()
end)

local holdRow = make_row(secGlobal, 24)
local holdLbl = vgui.Create("DLabel", holdRow)
holdLbl:SetText("持枪姿势:")
holdLbl:SetWide(60)
holdLbl:Dock(LEFT)

local holdBox = vgui.Create("DComboBox", holdRow)
holdBox:Dock(FILL)
for _, opt in ipairs(HOLDTYPE_OPTIONS) do
	holdBox:AddChoice(opt.label, opt.value, opt.value == (wep.ZSTPIKPose.holdtype or ""))
end
holdBox.OnSelect = function(_, _, _, data)
	if syncingUI then return end
	push_undo()
	wep.ZSTPIKPose.holdtype = data or ""
	if data and data ~= "" then
		RunConsoleCommand("swepck_setholdtype", data)
	end
	commit_edit()
end

local spineCheck = vgui.Create("DCheckBoxLabel", secGlobal)
spineCheck:SetText("锚定到 Spine4 (TPIKParentToSpine4)")
spineCheck:SetValue(wep.ZSTPIKPose.parentSpine and 1 or 0)
spineCheck:Dock(TOP)
spineCheck:DockMargin(0, 2, 0, 3)
spineCheck.OnChange = function(_, checked)
	if syncingUI then return end
	push_undo()
	wep.ZSTPIKPose.parentSpine = checked and true or false
	commit_edit()
end

local helperCheck = vgui.Create("DCheckBoxLabel", secGlobal)
helperCheck:SetText("修正腕部/尺骨辅助骨 (fixHelpers)")
helperCheck:SetValue(wep.ZSTPIKPose.fixHelpers ~= false and 1 or 0)
helperCheck:Dock(TOP)
helperCheck:DockMargin(0, 0, 0, 2)
helperCheck.OnChange = function(_, checked)
	if syncingUI then return end
	push_undo()
	wep.ZSTPIKPose.fixHelpers = checked and true or false
	commit_edit()
end

local function refresh_ui()
	syncingUI = true
	local data = get_target_data(activeState, activeTarget)
	sliders.px:SetValue(data.pos.x or 0)
	sliders.py:SetValue(data.pos.y or 0)
	sliders.pz:SetValue(data.pos.z or 0)
	sliders.ap:SetValue(data.ang.p or 0)
	sliders.ay:SetValue(data.ang.y or 0)
	sliders.ar:SetValue(data.ang.r or 0)

	sScale:SetValue(wep.ZSTPIKPose.scale or 1)
	sSmooth:SetValue(wep.ZSTPIKPose.smoothing or 0.18)
	local so = wep.ZSTPIKPose.sightOffset or Vector(0, 0, 0)
	sSightX:SetValue(so.x or 0)
	sSightY:SetValue(so.y or 0)
	sSightZ:SetValue(so.z or 0)
	spineCheck:SetValue(wep.ZSTPIKPose.parentSpine and 1 or 0)
	helperCheck:SetValue(wep.ZSTPIKPose.fixHelpers ~= false and 1 or 0)
	holdBox:SetValue(wep.ZSTPIKPose.holdtype ~= "" and wep.ZSTPIKPose.holdtype or "自动 / 不覆盖")
	syncingUI = false
end

stateBox.OnSelect = function(_, _, _, data)
	activeState = data or "idle"
	if wep.TPIKPreview then
		wep.ZS_TPIK_PreviewState = activeState
		if activeState == "ironsights" and not (wep._sckExplicitManual or (wep.ZSTPIKPose and wep.ZSTPIKPose.parentSpine)) then
			set_status("已切到「开镜」预览（bonemerge 增量微调模式，0→任意值连续平滑无跳变）")
		elseif activeState == "ironsights" then
			set_status("已切到「开镜」预览（手动锚定模式）")
		end
	else
		set_status("提示：请先勾选上方「在 SCK 第三人称预览 TPIK」以查看姿态变化。")
	end
	refresh_ui()
end

targetBox.OnSelect = function(_, _, _, data)
	for _, t in ipairs(EDIT_TARGETS) do
		if t.id == data then
			activeTarget = t
			break
		end
	end
	update_target_info()
	refresh_ui()
end

-- ============================================================================
-- 4 从现有武器导入 TPIK 数据（复用 ZSSCKStudio 解析基础层）
-- ============================================================================
local secImport = make_category("从武器导入 TPIK", false)

local importRow = make_row(secImport, 24)
local importEntry = vgui.Create("DTextEntry", importRow)
importEntry:SetPlaceholderText("输入武器类名，如 weapon_zs_m4")
importEntry:Dock(FILL)

local importBtn = vgui.Create("DButton", importRow)
importBtn:SetText("导入 TPIK")
importBtn:SetWide(84)
importBtn:Dock(RIGHT)
importBtn:DockMargin(4, 0, 0, 0)
importBtn.DoClick = function()
	local class = string.Trim(importEntry:GetValue() or "")
	if class == "" then
		set_status("请先输入武器类名")
		return
	end
	if not hasStudio then
		set_status("缺少 ZSSCKStudio 基础模块")
		return
	end

	local imported
	local stored = weapons and weapons.GetStored and weapons.GetStored(class)
	if stored then
		imported = ZSSCKStudio.ImportFromStored(class, stored)
	end
	if not imported or not imported.supported then
		imported = ZSSCKStudio.ImportFromSources(class, function(path)
			return file.Read(path, "LUA")
		end)
	end
	if not imported or (not imported.WorldModelOffset and not imported.ZSTPIKPose) then
		set_status(string.format("%s 未定义 WorldModelOffset 或 ZSTPIKPose", class))
		return
	end

	push_undo()
	wep.ZSTPIKPose = normalize_pose(imported.ZSTPIKPose, imported)
	if imported.WorldModel then
		wep.CurWorldModel = imported.WorldModel
		RunConsoleCommand("swepck_worldmodel", string.gsub(imported.WorldModel, "%.mdl", ""))
	end
	commit_edit()
	refresh_ui()
	set_status(string.format("已从 %s 导入 TPIK 姿态", class))
end

-- ============================================================================
-- 5 快捷操作、分享串、预设与 Lua 导出
-- ============================================================================
local secActions = make_category("快捷操作 / 分享 / 导出", true)

local function add_btn_pair(lblA, fnA, lblB, fnB)
	local row = make_row(secActions, 24)
	local a = vgui.Create("DButton", row)
	a:SetText(lblA)
	a:Dock(LEFT)
	a:SetWide(200)
	a.DoClick = fnA
	row.PerformLayout = function(self, w)
		local half = math.floor((w - 6) * 0.5)
		a:SetWide(half)
	end

	local b = vgui.Create("DButton", row)
	b:SetText(lblB)
	b:Dock(FILL)
	b:DockMargin(6, 0, 0, 0)
	b.DoClick = fnB
end

add_btn_pair("复制当前状态", function()
	wep._tpikStateClip = copy_val(get_state_tbl(activeState))
	set_status("已复制状态: " .. activeState)
end, "粘贴到当前状态", function()
	if not wep._tpikStateClip then
		set_status("剪贴板为空")
		return
	end
	push_undo()
	wep.ZSTPIKPose.states[activeState] = copy_val(wep._tpikStateClip)
	commit_edit()
	refresh_ui()
	set_status("已粘贴到状态: " .. activeState)
end)

add_btn_pair("复制全部姿态", function()
	wep._tpikAllClip = copy_val(wep.ZSTPIKPose)
	set_status("已复制全部 TPIK 姿态")
end, "粘贴全部姿态", function()
	if not wep._tpikAllClip then
		set_status("剪贴板为空")
		return
	end
	push_undo()
	wep.ZSTPIKPose = normalize_pose(copy_val(wep._tpikAllClip))
	commit_edit()
	refresh_ui()
	set_status("已粘贴全部 TPIK 姿态")
end)

add_btn_pair("撤销", function()
	if not undoStack or not ZSSCKStudio.Undo then return end
	local prev, ok = ZSSCKStudio.Undo(undoStack, copy_val(wep.ZSTPIKPose))
	if not ok then set_status("没有可撤销的记录") return end
	wep.ZSTPIKPose = normalize_pose(prev)
	commit_edit()
	refresh_ui()
	set_status("已撤销")
end, "重做", function()
	if not undoStack or not ZSSCKStudio.Redo then return end
	local nxt, ok = ZSSCKStudio.Redo(undoStack, copy_val(wep.ZSTPIKPose))
	if not ok then set_status("没有可重做的记录") return end
	wep.ZSTPIKPose = normalize_pose(nxt)
	commit_edit()
	refresh_ui()
	set_status("已重做")
end)

add_btn_pair("重置当前目标", function()
	push_undo()
	local data = get_target_data(activeState, activeTarget)
	data.pos = Vector(0, 0, 0)
	data.ang = Angle(0, 0, 0)
	commit_edit()
	refresh_ui()
	set_status("已重置 " .. activeState .. " / " .. activeTarget.id)
end, "重置全部姿态", function()
	push_undo()
	wep.ZSTPIKPose = default_pose()
	commit_edit()
	refresh_ui()
	set_status("已重置全部 TPIK 姿态")
end)

add_btn_pair("复制分享串 (ZSTPIK1:)", function()
	if not hasStudio or not ZSSCKStudio.EncodePoseShare then
		set_status("缺少 ZSSCKStudio 分享编码接口")
		return
	end
	SetClipboardText(ZSSCKStudio.EncodePoseShare(wep.ZSTPIKPose))
	set_status("已复制 ZSTPIK1 分享串")
end, "导入分享串", function()
	if not hasStudio or not ZSSCKStudio.DecodePoseShare then
		set_status("缺少 ZSSCKStudio 分享解码接口")
		return
	end
	Derma_StringRequest("导入 TPIK 分享串", "粘贴 ZSTPIK1: 分享串", "", function(text)
		local decoded, err = ZSSCKStudio.DecodePoseShare(string.Trim(text or ""))
		if not decoded then
			set_status("分享串无效: " .. tostring(err))
			return
		end
		push_undo()
		wep.ZSTPIKPose = normalize_pose(decoded)
		commit_edit()
		refresh_ui()
		set_status("已导入分享串")
	end)
end)

add_btn_pair("保存预设 JSON", function()
	Derma_StringRequest("保存 TPIK 预设", "输入预设文件名（保存到 data/" .. PRESET_DIR .. "/）", "default", function(name)
		name = string.gsub(string.Trim(name or ""), "[^%w_%-]", "_")
		if name == "" then return end
		file.CreateDir(PRESET_DIR)
		file.Write(PRESET_DIR .. "/" .. name .. ".txt", util.TableToJSON(pose_to_json_table(wep.ZSTPIKPose), true))
		set_status("已保存预设: " .. PRESET_DIR .. "/" .. name .. ".txt")
	end)
end, "加载预设 JSON", function()
	local files = file.Find(PRESET_DIR .. "/*.txt", "DATA") or {}
	if #files == 0 then
		set_status("暂无已保存的 TPIK 预设")
		return
	end
	local menu = DermaMenu()
	for _, fn in ipairs(files) do
		menu:AddOption(fn, function()
			local raw = file.Read(PRESET_DIR .. "/" .. fn, "DATA")
			local tbl = raw and util.JSONToTable(raw)
			if not istable(tbl) then
				set_status("预设解析失败: " .. fn)
				return
			end
			push_undo(true)
			wep.ZSTPIKPose = json_table_to_pose(tbl)
			commit_edit()
			refresh_ui()
			set_status("已加载预设: " .. fn)
		end)
	end
	menu:Open()
end)

local exportBtn = vgui.Create("DButton", secActions)
exportBtn:SetText("复制 Lua 代码（WorldModelOffset + ZSTPIKPose）")
exportBtn:SetTall(26)
exportBtn:Dock(TOP)
exportBtn:DockMargin(0, 2, 0, 0)
exportBtn.DoClick = function()
	if not hasStudio or not ZSSCKStudio.ExportPoseLua then
		set_status("缺少 ZSSCKStudio.ExportPoseLua")
		return
	end
	local code = ZSSCKStudio.ExportPoseLua(wep.ZSTPIKPose)
	SetClipboardText(code)
	set_status("已复制 Lua 代码到剪贴板，可直接粘贴到武器文件")
end

refresh_ui()

-- ============================================================================
-- 6 骨骼高亮与人物表面热力影响范围（Stencil 贴合渲染 + 精简骨架线）
-- ============================================================================
local HL_COL_ACTIVE = Color(255, 196, 64, 245)
local HL_COL_SURF_HOT = Color(255, 190, 46, 145)
local HL_COL_SURF_MID = Color(62, 212, 255, 92)
local HL_COL_SURF_FAR = Color(58, 178, 255, 50)
local HL_COL_SURF_WEAPON = Color(255, 196, 64, 96)
local HL_COL_RANGE_LINE = Color(72, 209, 255, 185)
local HL_COL_IK = Color(255, 128, 92, 215)
local HL_COL_CLAMP = Color(255, 128, 92, 95)
local HL_COL_OTHER = Color(200, 210, 224, 110)
local HL_COL_AXIS_X = Color(255, 86, 86, 245)
local HL_COL_AXIS_Y = Color(96, 232, 118, 245)
local HL_COL_AXIS_Z = Color(86, 168, 255, 245)
local HL_COL_HUD_BG = Color(18, 21, 27, 215)
local HL_COL_HUD_BORDER = Color(86, 98, 118, 220)
local HL_COL_HUD_TEXT = Color(240, 244, 250, 255)
local HL_COL_HUD_MUTED = Color(176, 190, 208, 240)

local TPIK_CLAMP_RADIUS = 38 -- 与 cl_tpik.lua 的 BONE_CLAMP_RADIUS 保持一致
local treeCache = { model = nil, byRoot = {} }
local lastHUDData = nil
local inStencilPass = false

local function get_bone_subtree(ent, rootIdx)
	if not IsValid(ent) or not rootIdx or rootIdx < 0 then return {}, {} end
	local mdl = ent:GetModel() or ""
	if treeCache.model ~= mdl then
		treeCache.model = mdl
		treeCache.byRoot = {}
	end
	local cached = treeCache.byRoot[rootIdx]
	if cached then return cached.nodes, cached.edges end

	local count = ent:GetBoneCount() or 0
	local children = {}
	for i = 0, count - 1 do
		local p = ent:GetBoneParent(i)
		if p and p >= 0 then
			children[p] = children[p] or {}
			children[p][#children[p] + 1] = i
		end
	end

	local nodes = {}
	local edges = {}
	local queue = { { idx = rootIdx, depth = 0 } }
	local seen = { [rootIdx] = true }
	local qi = 1
	while qi <= #queue do
		local cur = queue[qi]
		qi = qi + 1
		nodes[#nodes + 1] = cur
		local kids = children[cur.idx]
		if kids then
			for _, k in ipairs(kids) do
				if not seen[k] then
					seen[k] = true
					edges[#edges + 1] = { parent = cur.idx, child = k, depth = cur.depth + 1 }
					queue[#queue + 1] = { idx = k, depth = cur.depth + 1 }
				end
			end
		end
	end

	treeCache.byRoot[rootIdx] = { nodes = nodes, edges = edges }
	return nodes, edges
end

local function get_live_bone_mat(ent, idx)
	if not IsValid(ent) or not idx or idx < 0 then return nil end
	local mat = ent:GetBoneMatrix(idx)
	if mat then return mat end
	local pos, ang = ent:GetBonePosition(idx)
	if not pos then return nil end
	local m = Matrix()
	m:SetTranslation(pos)
	m:SetAngles(ang or angle_zero)
	return m
end

-- 按解剖部位返回贴合人物衣物/皮肤表面的胶囊半径
local function bone_surface_radius(boneName)
	if not boneName then return 3.6 end
	local n = string.lower(boneName)
	if string.find(n, "finger", 1, true) then return 1.5 end
	if string.find(n, "hand", 1, true) or string.find(n, "wrist", 1, true) then return 3.4 end
	if string.find(n, "forearm", 1, true) or string.find(n, "ulna", 1, true) then return 3.7 end
	if string.find(n, "upperarm", 1, true) then return 4.5 end
	if string.find(n, "clavicle", 1, true) then return 5.0 end
	if string.find(n, "head", 1, true) then return 7.0 end
	if string.find(n, "neck", 1, true) then return 3.8 end
	if string.find(n, "spine4", 1, true) then return 7.8 end
	if string.find(n, "spine", 1, true) or string.find(n, "pelvis", 1, true) then return 8.4 end
	if string.find(n, "thigh", 1, true) then return 5.5 end
	if string.find(n, "calf", 1, true) then return 4.0 end
	if string.find(n, "foot", 1, true) then return 3.2 end
	return 3.5
end

local function draw_capsule_volume(p1, p2, r1, r2, col)
	local diff = p2 - p1
	local len = diff:Length()
	if len < 0.05 then
		render.DrawSphere(p1, math.max(r1, r2), 10, 8, col)
		return
	end
	local stepDist = math.max(1.2, math.min(r1, r2) * 0.65)
	local steps = math.min(8, math.max(1, math.ceil(len / stepDist)))
	for i = 0, steps do
		local t = i / steps
		render.DrawSphere(LerpVector(t, p1, p2), Lerp(t, r1, r2), 10, 8, col)
	end
end

-- 将影响范围严格裁剪到实体可见表面（STENCIL_EQUAL=1 + STENCIL_INCR 确保每像素只着色一次、零悬浮）
local function draw_surface_heatmap(ent, drawFn)
	if inStencilPass or not IsValid(ent) then return end
	inStencilPass = true

	render.ClearStencil()
	render.SetStencilEnable(true)
	render.SetStencilWriteMask(0xFF)
	render.SetStencilTestMask(0xFF)
	render.SetStencilReferenceValue(1)
	render.SetStencilCompareFunction(STENCIL_ALWAYS)
	render.SetStencilPassOperation(STENCIL_REPLACE)
	render.SetStencilFailOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_KEEP)

	render.OverrideColorWriteEnable(true, false)
	render.OverrideDepthEnable(true, false)
	ent:DrawModel()
	render.OverrideDepthEnable(false)
	render.OverrideColorWriteEnable(false)

	render.SetStencilCompareFunction(STENCIL_EQUAL)
	render.SetStencilPassOperation(STENCIL_INCR)
	render.SetStencilFailOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_KEEP)
	render.SetColorMaterial()
	cam.IgnoreZ(true)

	drawFn()

	cam.IgnoreZ(false)
	render.SetStencilEnable(false)
	inStencilPass = false
end

local function draw_dashed_line(p1, p2, col, dashLen, gapLen)
	local diff = p2 - p1
	local total = diff:Length()
	if total < 0.01 then return end
	local dir = diff / total
	dashLen = dashLen or 1.4
	gapLen = gapLen or 1.0
	local d = 0
	while d < total do
		local e = math.min(d + dashLen, total)
		render.DrawLine(p1 + dir * d, p1 + dir * e, col, false)
		d = d + dashLen + gapLen
	end
end

local function draw_circle_ring(center, radius, axisA, axisB, col, segments, dashed)
	segments = segments or 32
	local prev = center + axisA * radius
	for i = 1, segments do
		local th = (i / segments) * math.pi * 2
		local nxt = center + axisA * (math.cos(th) * radius) + axisB * (math.sin(th) * radius)
		if not dashed or (i % 2 == 1) then
			render.DrawLine(prev, nxt, col, false)
		end
		prev = nxt
	end
end

local function draw_axes(mat, len)
	local origin = mat:GetTranslation()
	local ang = mat:GetAngles()
	render.DrawBeam(origin, origin + ang:Forward() * len, 0.18, 0, 1, HL_COL_AXIS_X)
	render.DrawBeam(origin, origin + ang:Right() * len, 0.18, 0, 1, HL_COL_AXIS_Y)
	render.DrawBeam(origin, origin + ang:Up() * len, 0.18, 0, 1, HL_COL_AXIS_Z)
end

local function should_draw_highlight()
	local pl = LocalPlayer()
	if not IsValid(pl) or not IsValid(wep) or not wep.IsSCK or pl:GetActiveWeapon() ~= wep then
		return false, true
	end
	if not IsValid(wep.Frame) then
		return false, true
	end
	if not cvBoneHL:GetBool() or not wep.useThirdPerson then
		return false, false
	end

	local sheet = wep.Frame.PropertySheet
	if wep.Frame:IsVisible() then
		local activeTab = sheet and sheet.GetActiveTab and sheet:GetActiveTab()
		local isTPIK = activeTab and activeTab.GetPanel and activeTab:GetPanel() == wep.ptpik
		wep._tpikLastTabWasTPIK = isTPIK and true or false
		return isTPIK, false
	end

	return wep._tpikLastTabWasTPIK and true or false, false
end

local function cleanup_highlight_hooks()
	hook.Remove("PostDrawTranslucentRenderables", "SCK_TPIK_BoneHighlight")
	hook.Remove("HUDPaint", "SCK_TPIK_BoneHighlightHUD")
	lastHUDData = nil
end

local function peek_offset_text()
	local st = wep.ZSTPIKPose and wep.ZSTPIKPose.states and wep.ZSTPIKPose.states[activeState]
	local data = st
	if activeTarget and activeTarget.bone then
		data = st and st.bones and st.bones[activeTarget.bone] or nil
	end
	local p = data and data.pos or vector_origin
	local a = data and data.ang or angle_zero
	return string.format("Pos(%.2f, %.2f, %.2f)  Ang(%.1f, %.1f, %.1f)", p.x, p.y, p.z, a.p, a.y, a.r)
end

local function count_modified_bones()
	local st = wep.ZSTPIKPose and wep.ZSTPIKPose.states and wep.ZSTPIKPose.states[activeState]
	if not (st and st.bones) then return 0 end
	local n = 0
	for _, mod in pairs(st.bones) do
		if mod and (not is_zero_vec(mod.pos) or not is_zero_ang(mod.ang)) then
			n = n + 1
		end
	end
	return n
end

hook.Add("PostDrawTranslucentRenderables", "SCK_TPIK_BoneHighlight", function(bDepth, bSkybox, b3DSkybox)
	if bDepth or bSkybox or b3DSkybox or inStencilPass then return end
	local active, expired = should_draw_highlight()
	if expired then
		cleanup_highlight_hooks()
		return
	end
	if not active then
		lastHUDData = nil
		return
	end

	local pl = LocalPlayer()
	local target = activeTarget or EDIT_TARGETS[1]
	local meta = build_target_meta(target)
	local showRange = cvBoneRange:GetBool()
	local hud = {
		title = meta.title,
		state = activeState,
		offset = peek_offset_text(),
		modifiedCount = count_modified_bones(),
		markers = {},
		childCount = 0,
	}

	local spine4Idx = pl:LookupBone("ValveBiped.Bip01_Spine4")
	local spine4Mat = spine4Idx and get_live_bone_mat(pl, spine4Idx)

	if target.id == "Weapon" then
		local pose = wep.ZSTPIKPose
		local useSpineAnchor = (wep.TPIKParentToSpine4 or (pose and pose.parentSpine)) and true or false
		local anchorName = useSpineAnchor and "ValveBiped.Bip01_Spine4" or "ValveBiped.Bip01_R_Hand"
		local anchorIdx = pl:LookupBone(anchorName)
		local anchorMat = anchorIdx and get_live_bone_mat(pl, anchorIdx)
		local mirror = IsValid(wep.ZS_TPIK_Mirror) and wep.ZS_TPIK_Mirror or nil

		-- 人物表面：高亮抓取该武器的双手与小臂
		if showRange and meta.surfaceGrip then
			draw_surface_heatmap(pl, function()
				for _, bname in ipairs(meta.surfaceGrip) do
					local bidx = pl:LookupBone(bname)
					local bmat = bidx and get_live_bone_mat(pl, bidx)
					if bmat then
						local r = bone_surface_radius(bname)
						local pIdx = pl:GetBoneParent(bidx)
						local pmat = (pIdx and pIdx >= 0 and string.find(bname, "Hand", 1, true)) and get_live_bone_mat(pl, pIdx) or nil
						if pmat then
							draw_capsule_volume(pmat:GetTranslation(), bmat:GetTranslation(), r, r, HL_COL_SURF_MID)
						else
							render.DrawSphere(bmat:GetTranslation(), r + 0.8, 10, 8, HL_COL_SURF_MID)
						end
					end
				end
			end)
		end

		-- 武器表面：直接在武器模型表面覆盖琥珀金高亮
		if showRange and mirror then
			draw_surface_heatmap(mirror, function()
				local bpos = mirror:WorldSpaceCenter()
				local br = math.max(18, mirror:BoundingRadius() + 8)
				render.DrawSphere(bpos, br, 12, 10, HL_COL_SURF_WEAPON)
			end)
		end

		render.SetColorMaterial()
		cam.IgnoreZ(true)

		if anchorMat then
			local apos = anchorMat:GetTranslation()
			render.DrawSphere(apos, 0.72, 10, 10, HL_COL_ACTIVE)
			render.DrawWireframeSphere(apos, 1.15, 8, 8, HL_COL_ACTIVE, false)
			draw_axes(anchorMat, 5.0)
			hud.markers[#hud.markers + 1] = {
				pos = apos,
				label = useSpineAnchor and "锚点 Spine4" or "锚点 R_Hand",
				active = true,
			}
		end

		if mirror and mirror.ZS_Manual then
			local wpos = mirror:GetRenderOrigin()
			if not wpos or wpos:IsZero() then wpos = mirror:GetPos() end
			local wang = mirror:GetRenderAngles() or mirror:GetAngles()
			local mins, maxs = mirror:GetModelBounds()
			if mins and maxs then
				render.DrawWireframeBox(wpos, wang, mins, maxs, HL_COL_RANGE_LINE, false)
			end
			if anchorMat then
				render.DrawBeam(anchorMat:GetTranslation(), wpos, 0.16, 0, 1, HL_COL_ACTIVE)
			end
		end

		if spine4Mat and showRange then
			draw_circle_ring(spine4Mat:GetTranslation(), TPIK_CLAMP_RADIUS, Vector(1, 0, 0), Vector(0, 1, 0), HL_COL_CLAMP, 40, true)
		end

		cam.IgnoreZ(false)
	elseif target.bone then
		local rootIdx = pl:LookupBone(target.bone)
		local rootMat = rootIdx and get_live_bone_mat(pl, rootIdx)
		if rootMat then
			local rpos = rootMat:GetTranslation()
			hud.markers[#hud.markers + 1] = { pos = rpos, label = target.short, active = true }

			local nodes, edges = get_bone_subtree(pl, rootIdx)
			local validPts = {}
			local nodeDepth = {}
			local nodeName = {}
			for _, n in ipairs(nodes) do
				local nm = get_live_bone_mat(pl, n.idx)
				if nm then
					local np = nm:GetTranslation()
					if np:DistToSqr(rpos) < 90 * 90 then
						validPts[n.idx] = np
						nodeDepth[n.idx] = n.depth
						nodeName[n.idx] = pl:GetBoneName(n.idx) or ""
					end
				end
			end
			hud.childCount = math.max(0, #nodes - 1)

			-- 1) 人物表面热力影响范围（直接贴合衣物/手臂/头部/手指表面，按层级三档着色）
			if showRange then
				draw_surface_heatmap(pl, function()
					-- 第一档：目标骨骼本身（琥珀金）
					local rootR = bone_surface_radius(target.bone)
					render.DrawSphere(rpos, rootR + 0.6, 12, 10, HL_COL_SURF_HOT)
					for _, e in ipairs(edges) do
						if e.depth == 1 then
							local cp = validPts[e.child]
							if cp then
								local cr = bone_surface_radius(nodeName[e.child])
								draw_capsule_volume(rpos, cp, rootR, cr, HL_COL_SURF_HOT)
							end
						end
					end

					-- 第二档：近端子骨骼（亮青蓝）
					for _, e in ipairs(edges) do
						if e.depth == 2 then
							local pp = validPts[e.parent]
							local cp = validPts[e.child]
							if pp and cp then
								draw_capsule_volume(pp, cp, bone_surface_radius(nodeName[e.parent]), bone_surface_radius(nodeName[e.child]), HL_COL_SURF_MID)
							end
						end
					end

					-- 第三档：远端层级子骨（柔天蓝）
					for _, e in ipairs(edges) do
						if e.depth >= 3 then
							local pp = validPts[e.parent]
							local cp = validPts[e.child]
							if pp and cp then
								draw_capsule_volume(pp, cp, bone_surface_radius(nodeName[e.parent]), bone_surface_radius(nodeName[e.child]), HL_COL_SURF_FAR)
							end
						end
					end
				end)
			end

			-- 2) 精简骨架线 + 当前关节节点 + 局部 XYZ 坐标轴
			render.SetColorMaterial()
			cam.IgnoreZ(true)

			-- 其余常用骨骼仅画极小淡点（避免大球遮挡人物）
			for _, qt in ipairs(QUICK_TARGETS) do
				if qt.id ~= target.id and qt.id ~= "Weapon" then
					for _, t in ipairs(EDIT_TARGETS) do
						if t.id == qt.id and t.bone then
							local bidx = pl:LookupBone(t.bone)
							local bmat = bidx and get_live_bone_mat(pl, bidx)
							if bmat then
								render.DrawSphere(bmat:GetTranslation(), 0.48, 6, 6, HL_COL_OTHER)
							end
							break
						end
					end
				end
			end

			-- 子层级纤细骨架线
			if showRange then
				for _, e in ipairs(edges) do
					local pp = validPts[e.parent]
					local cp = validPts[e.child]
					if pp and cp then
						local alpha = math.max(75, 200 - e.depth * 22)
						render.DrawBeam(pp, cp, math.max(0.10, 0.22 - e.depth * 0.025), 0, 1, Color(HL_COL_RANGE_LINE.r, HL_COL_RANGE_LINE.g, HL_COL_RANGE_LINE.b, alpha))
						render.DrawSphere(cp, math.max(0.32, 0.52 - e.depth * 0.05), 6, 6, HL_COL_RANGE_LINE)
					end
				end
			end

			-- 到父骨骼参考虚线
			local parentIdx = pl:GetBoneParent(rootIdx)
			if parentIdx and parentIdx >= 0 then
				local pmat = get_live_bone_mat(pl, parentIdx)
				if pmat then
					draw_dashed_line(pmat:GetTranslation(), rpos, HL_COL_ACTIVE, 1.2, 0.8)
				end
			end

			-- 关联手臂 IK 链（肩→肘→手）
			if meta.ikChain then
				local prevPos = nil
				for _, name in ipairs(meta.ikChain) do
					local idx = pl:LookupBone(name)
					local mat = idx and get_live_bone_mat(pl, idx)
					if mat then
						local p = mat:GetTranslation()
						if name ~= target.bone then
							render.DrawSphere(p, 0.62, 6, 6, HL_COL_IK)
						end
						if prevPos then
							draw_dashed_line(prevPos, p, HL_COL_IK, 1.4, 0.9)
						end
						prevPos = p
					end
				end
			end

			-- 当前选中关节：利落小核心 + 细线框环 + XYZ 轴
			render.DrawSphere(rpos, 0.68, 10, 10, HL_COL_ACTIVE)
			render.DrawWireframeSphere(rpos, 1.15, 8, 8, HL_COL_ACTIVE, false)
			draw_axes(rootMat, 5.2)

			if meta.showClamp then
				draw_circle_ring(rpos, TPIK_CLAMP_RADIUS, Vector(1, 0, 0), Vector(0, 1, 0), HL_COL_CLAMP, 40, true)
			end

			cam.IgnoreZ(false)
		end
	end

	lastHUDData = hud
end)

hook.Add("HUDPaint", "SCK_TPIK_BoneHighlightHUD", function()
	local active, expired = should_draw_highlight()
	if expired then
		cleanup_highlight_hooks()
		return
	end
	if not active or not lastHUDData then return end

	local fontBody = "SCK_UI_Body"
	local fontBold = "SCK_UI_Bold"

	-- 屏幕空间当前目标标签
	for _, m in ipairs(lastHUDData.markers) do
		local scr = m.pos:ToScreen()
		if scr and scr.visible then
			surface.SetFont(fontBold)
			local tw, th = surface.GetTextSize(m.label)
			local bx, by = math.floor(scr.x + 10), math.floor(scr.y - th * 0.5 - 2)
			draw.RoundedBox(4, bx - 5, by - 1, tw + 10, th + 2, Color(38, 30, 14, 228))
			draw.SimpleText(m.label, fontBold, bx, by, HL_COL_ACTIVE, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		end
	end

	-- 右上角紧凑摘要面板
	local pad = 12
	local lines = {
		lastHUDData.title .. "  [" .. tostring(lastHUDData.state) .. "]",
		lastHUDData.offset,
		string.format("当前状态已调骨骼: %d 根   级联子骨: %d 根", lastHUDData.modifiedCount or 0, lastHUDData.childCount or 0),
	}

	local maxW = 286
	for i, txt in ipairs(lines) do
		surface.SetFont(i == 1 and fontBold or fontBody)
		local tw = surface.GetTextSize(txt)
		if tw > maxW then maxW = tw end
	end
	local boxW = maxW + pad * 2
	local lineH = 18
	local boxH = 14 + #lines * lineH + 22
	local bx = ScrW() - boxW - 18
	local by = 18

	draw.RoundedBox(6, bx, by, boxW, boxH, HL_COL_HUD_BG)
	surface.SetDrawColor(HL_COL_HUD_BORDER)
	surface.DrawOutlinedRect(bx, by, boxW, boxH, 1)

	for i, txt in ipairs(lines) do
		local col = i == 1 and HL_COL_ACTIVE or (i == 2 and HL_COL_HUD_TEXT or HL_COL_HUD_MUTED)
		local f = i == 1 and fontBold or fontBody
		draw.SimpleText(txt, f, bx + pad, by + 8 + (i - 1) * lineH, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
	end

	local ly = by + boxH - 18
	local legend = {
		{ col = HL_COL_SURF_HOT, text = "直接影响" },
		{ col = HL_COL_SURF_MID, text = "近端子骨" },
		{ col = HL_COL_SURF_FAR, text = "远端子骨" },
		{ col = HL_COL_IK, text = "IK/钳制" },
	}
	local lx = bx + pad
	surface.SetFont(fontBody)
	for _, item in ipairs(legend) do
		draw.RoundedBox(3, lx, ly + 3, 8, 8, Color(item.col.r, item.col.g, item.col.b, 235))
		draw.SimpleText(item.text, fontBody, lx + 12, ly, HL_COL_HUD_MUTED, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
		lx = lx + 12 + surface.GetTextSize(item.text) + 12
	end
end)
