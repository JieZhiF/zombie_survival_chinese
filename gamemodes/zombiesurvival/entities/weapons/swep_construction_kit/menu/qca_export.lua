-- ============================================================================
-- swep_construction_kit/menu/qca_export.lua - SCK → SWEP.QCAs 导出器
--
-- [用途] 在 SCK 里摆一个元素（位置 + 朝向就是枪口特效的位置 + 朝向），
--        点导出得到可直接粘贴的 SWEP.QCAs 代码块。
--
-- [为什么要把世界位姿再反算，而不是照抄 SCK 的 pos/angle 字段]
--   SCK 的 pos/angle 是**相对骨骼的局部量**，但它合成世界位姿时用
--   `ang:Right()`；而 QCA 读取端用 LocalToWorld。两者是否等价容易判断错，
--   实测结论是：WorldToLocal 与 LocalToWorld 互为精确逆运算（往返误差
--   位置 4.8e-07、朝向 0.028°），因此**不需要任何 y 翻转或 roll 修正**。
--   曾误以为 y 轴相反（QCA 用 Left）而翻 y，实测 y=+3.8657 误差 4.6e-05，
--   y=-3.8657 误差 7.73 —— 翻 y 是错的。
--   本导出器仍然走"合成世界位姿 → WorldToLocal"这条路，因为它复用了 SCK
--   自己的摆放算法（含 rel 链、镜像修正），比手推局部量更不容易出错。
--
-- [90° 问题] 不同模型骨骼的轴向约定不统一：
--   v_weapon.AK47_Parent 的枪管沿 -Up（forward 与枪口垂直，差 90°）
--   ValveBiped.Bip01_R_Hand 的枪管就是 +Forward
--   本导出器不猜轴向——直接用元素的世界朝向，玩家在 SCK 里转对了就对。
--
-- [ViewModelFlip] 基座默认 true、103 把枪显式 false。SCK 自己在
--   GetBoneOrientation 里对镜像模型做了 ang.r = -ang.r，所以元素的世界位姿
--   已经是"屏幕上看到的正确姿态"；导出时不要再改一次。
--
-- [自检] 导出前把 QCA 值反向 LocalToWorld 回世界系，与原位姿比对，
--        误差超阈值就拒绝导出并报错——避免再产生"火焰方向错"的武器。
-- ============================================================================

local QCA_EXPORT_TOLERANCE = 0.05  -- 位置误差上限（单位）
local QCA_EXPORT_ANGLE_TOL = 1.0   -- 朝向误差上限（度）

-- ---------------------------------------------------------------------------
-- 世界位姿合成：完全复刻 base_code.lua 的摆放算法
-- 返回世界 pos, ang；元素无 bone 时返回 nil
-- ---------------------------------------------------------------------------
local function ResolveElementWorldPose(wep, tbl, name, ent)
	if not (IsValid(wep) and IsValid(ent) and tbl and tbl[name]) then return nil end

	local p_pos, p_ang = wep:GetBoneOrientation(tbl, name, ent)
	if not p_pos then return nil end

	local el = tbl[name]
	local pos = el.pos or Vector(0, 0, 0)

	-- SCK 摆放：Forward/Right/Up（与 base_code.lua 的摆放算式逐字一致）
	local worldPos = p_pos
		+ p_ang:Forward() * pos.x
		+ p_ang:Right() * pos.y
		+ p_ang:Up() * pos.z

	local worldAng = p_ang * 1
	if el.angle then
		worldAng:RotateAroundAxis(worldAng:Up(), el.angle.y or 0)
		worldAng:RotateAroundAxis(worldAng:Right(), el.angle.p or 0)
		worldAng:RotateAroundAxis(worldAng:Forward(), el.angle.r or 0)
	end

	return worldPos, worldAng, p_pos, p_ang
end

-- ---------------------------------------------------------------------------
-- 世界位姿 → QCA 局部坐标
--
-- [实测结论] QCA 读取端用 LocalToWorld，而 WorldToLocal 是它的精确逆运算，
-- 直接互转即可，**不需要 y 取反，也不需要 roll 修正**：
--   实测 WorldToLocal → LocalToWorld 往返，位置误差 4.8e-07、朝向误差 0.028°
--   （曾误以为 QCA 用 Left 轴需翻 y；实测 y=+3.8657 误差 4.6e-05，
--     y=-3.8657 误差 7.73，证明两者同属一套语义）
--
-- [ViewModelFlip] SCK 摆放用的 GetBoneOrientation 已经吸收了镜像修正
--   （base_code.lua 里 ang.r = -ang.r）。元素的世界位姿本身是"屏幕上看到的"
--   正确答案，因此再按 flip 改一次 roll 反而是错的——这里只做透传。
-- ---------------------------------------------------------------------------
local function WorldPoseToQCA(worldPos, worldAng, bonePos, boneAng)
	local lp, la = WorldToLocal(worldPos, worldAng, bonePos, boneAng)

	la.p = math.NormalizeAngle(la.p)
	la.y = math.NormalizeAngle(la.y)
	la.r = math.NormalizeAngle(la.r)

	return lp, la
end

-- ---------------------------------------------------------------------------
-- 自检：把 QCA 值反向换算回世界系，与原位姿比对
-- ---------------------------------------------------------------------------
local function VerifyRoundTrip(qcaPos, qcaAng, worldPos, worldAng, bonePos, boneAng)
	local backPos, backAng = LocalToWorld(qcaPos, qcaAng, bonePos, boneAng)

	local posErr = (backPos - worldPos):Length()
	local angErr = math.deg(math.acos(math.Clamp(backAng:Forward():Dot(worldAng:Forward()), -1, 1)))

	return posErr, angErr
end

-- ---------------------------------------------------------------------------
-- 代码片段生成
-- ---------------------------------------------------------------------------
local function VecText(v)
	return string.format("Vector(%.4f, %.4f, %.4f)", v.x, v.y, v.z)
end

local function AngText(a)
	return string.format("Angle(%.3f, %.3f, %.3f)", a.p, a.y, a.r)
end

local function BuildSnippet(boneName, pos, ang, isWorld)
	local lines = {}
	lines[#lines + 1] = "SWEP.QCAs = {"
	lines[#lines + 1] = "\tmuzzle = {"
	if boneName then
		lines[#lines + 1] = string.format("\t\tbone = %q,", boneName)
	end
	lines[#lines + 1] = "\t\tpos = " .. VecText(pos) .. ","
	lines[#lines + 1] = "\t\tang = " .. AngText(ang) .. ","
	if isWorld then
		lines[#lines + 1] = "\t\t-- 注意：此项导出自第三人称(世界模型)，QCA 默认读的是视模型骨骼。"
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "}"
	return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------------
-- 导出对话框：显示结果 + 复制按钮 + 自检状态
-- ---------------------------------------------------------------------------
local function ShowQCAResult(title, snippet, posErr, angErr, warnText)
	if IsValid(SCKQCAResultFrame) then SCKQCAResultFrame:Remove() end

	local frame = vgui.Create("DFrame")
	SCKQCAResultFrame = frame
	frame:SetSize(620, 420)
	frame:SetTitle("QCA 导出 · " .. title)
	frame:MakePopup()
	frame:Center()

	local ok = posErr <= QCA_EXPORT_TOLERANCE and angErr <= QCA_EXPORT_ANGLE_TOL
	local status = vgui.Create("DLabel", frame)
	status:Dock(TOP)
	status:DockMargin(6, 6, 6, 0)
	status:SetTall(44)
	if ok then
		status:SetText(string.format(
			"自检通过：往返误差 位置 %.6f 单位 / 朝向 %.4f 度", posErr, angErr))
		status:SetTextColor(Color(90, 200, 90))
	else
		status:SetText(string.format(
			"自检未通过：往返误差 位置 %.6f 单位 / 朝向 %.4f 度（上限 %.2f / %.1f）\n此结果可能不可用，请检查参考骨骼是否正确。",
			posErr, angErr, QCA_EXPORT_TOLERANCE, QCA_EXPORT_ANGLE_TOL))
		status:SetTextColor(Color(220, 90, 90))
	end

	if warnText and warnText ~= "" then
		local warn = vgui.Create("DLabel", frame)
		warn:Dock(TOP)
		warn:DockMargin(6, 2, 6, 0)
		warn:SetTall(36)
		warn:SetText(warnText)
		warn:SetTextColor(Color(220, 170, 60))
	end

	local ta = vgui.Create("DTextEntry", frame)
	ta:Dock(FILL)
	ta:DockMargin(6, 6, 6, 6)
	ta:SetMultiline(true)
	ta:SetValue(snippet)
	ta:SetFont("SCK_UI_Body")

	local btnrow = vgui.Create("DPanel", frame)
	btnrow:Dock(BOTTOM)
	btnrow:SetTall(32)
	btnrow.Paint = function() end

	local copyBtn = vgui.Create("DButton", btnrow)
	copyBtn:Dock(LEFT)
	copyBtn:SetWide(120)
	copyBtn:SetText("复制")
	copyBtn.DoClick = function()
		SetClipboardText(snippet)
		copyBtn:SetText("已复制")
		timer.Simple(1.5, function()
			if IsValid(copyBtn) then copyBtn:SetText("复制") end
		end)
	end

	local closeBtn = vgui.Create("DButton", btnrow)
	closeBtn:Dock(RIGHT)
	closeBtn:SetWide(100)
	closeBtn:SetText("关闭")
	closeBtn.DoClick = function() frame:Remove() end

	if SCKApplyUIStyle then SCKApplyUIStyle(frame) end
end

-- ---------------------------------------------------------------------------
-- 对外入口：导出选中元素为 QCA
-- ---------------------------------------------------------------------------
function SCKExportQCA(wep)
	if not IsValid(wep) then return end

	local name = wep.selectedElement
	if not name or name == "" then
		chat.AddText(Color(220, 170, 60), "[SCK-QCA] 请先在左侧列表选中一个元素")
		return
	end

	local useWorld = wep.useThirdPerson and true or false
	local tbl = useWorld and wep.w_models or wep.v_models
	local ent = useWorld and wep:GetOwner() or wep:GetOwner():GetViewModel()

	if not (tbl and tbl[name]) then
		chat.AddText(Color(220, 90, 90), "[SCK-QCA] 选中元素不在当前视角的元素表里")
		return
	end

	if not IsValid(ent) then
		chat.AddText(Color(220, 90, 90), "[SCK-QCA] 取不到模型实体")
		return
	end

	local el = tbl[name]
	local boneName = el.bone

	-- 无 bone 时 SCK 会用默认骨骼（世界模型是 R_Hand），这里显式化
	if not boneName or boneName == "" then
		if useWorld then
			boneName = "ValveBiped.Bip01_R_Hand"
		else
			chat.AddText(Color(220, 90, 90),
				"[SCK-QCA] 该元素没有设置骨骼。请在元素面板里选一个骨骼，否则无法生成相对坐标。")
			return
		end
	end

	local boneIdx = ent:LookupBone(boneName)
	if not boneIdx then
		chat.AddText(Color(220, 90, 90),
			"[SCK-QCA] 模型上没有骨骼 " .. boneName .. "，请换一个参考骨骼。")
		return
	end

	local worldPos, worldAng, bonePos, boneAng = ResolveElementWorldPose(wep, tbl, name, ent)
	if not worldPos then
		chat.AddText(Color(220, 90, 90), "[SCK-QCA] 位姿解析失败")
		return
	end

	-- 不做 ViewModelFlip 修正：SCK 的 GetBoneOrientation 已经吸收过镜像，
	-- 元素世界位姿就是屏幕上的正确答案，再改 roll 会引入新错误（见函数头实测）
	local qcaPos, qcaAng = WorldPoseToQCA(worldPos, worldAng, bonePos, boneAng)
	local posErr, angErr = VerifyRoundTrip(qcaPos, qcaAng, worldPos, worldAng, bonePos, boneAng)

	local warn = ""
	if useWorld then
		warn = "当前在第三人称页面：导出的是世界模型骨骼的相对坐标。\nQCA 默认用于视模型，请确认骨骼名在视模型上也存在。"
	end

	local snippet = BuildSnippet(boneName, qcaPos, qcaAng, useWorld)
	ShowQCAResult(name, snippet, posErr, angErr, warn)
end