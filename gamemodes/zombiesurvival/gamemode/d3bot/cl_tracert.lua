--[[
    DEbot 机器人追踪客户端界面（TRACERT）

    游戏内位置：管理员执行 `d3bot_tracert` 或 `!bot tracert` 后，屏幕中下显示追踪 HUD；按 R 打开列表与控制面板
    文件位置：
        本文件    d3bot/cl_tracert.lua       1P/3P 镜头接管、3D 路径渲染、底部遥测 HUD 与选择面板
        关联      d3bot/sv_tracert.lua       服务端假死保护、快照 diff、net 下发与指令处理
                  d3bot/languages/d3bot_chinesesim.lua  tracert 双语文案
                  其余见 docs/ai/index.md
    常改：
        发送追踪指令    TU.SendCmd            网络收发区，L75
        选择控制面板    TU.OpenMenu           菜单 UI 区，L209
        底部遥测 HUD    HUDPaint 回调         镜头与 HUD 区，L584
    区域：
        1 缩放与网络工具  2 字体与列表刷新  3 追踪控制面板
        4 网络消息接收    5 镜头与 3D 路径  6 底部遥测 HUD
]]

if not CLIENT then return end

D3bot = D3bot or {}
D3bot.TracertUI = D3bot.TracertUI or {}
local TU = D3bot.TracertUI

TU.Active = TU.Active or false
TU.State = TU.State or {}
TU.Roster = TU.Roster or {}
TU.MenuMeta = TU.MenuMeta or {}
TU.SmoothOrigin = TU.SmoothOrigin or nil
TU.SmoothAng = TU.SmoothAng or nil

---@param key string
---@param fallback string
---@return string
local function trText(key, fallback)
	local s = (translate and translate.Get and translate.Get(key)) or ""
	if s == "" or s == key then
		return fallback
	end
	return s
end

local function getScale()
	if istable(GAMEMODE) and GAMEMODE.InterfaceSize and type(BetterScreenScale) == "function" then
		return BetterScreenScale() or 1
	end
	if ScrH then
		return math.max(ScrH() / 1080, 0.75)
	end
	return 1
end

local function UI(n)
	return math.floor(n * getScale() + 0.5)
end

local function getNetState()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_STATE)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_STATE)
		or "D3bot Tracert State"
end

local function getNetCmd()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_CMD)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_CMD)
		or "D3bot Tracert Cmd"
end

local function getNetList()
	return (D3bot.NetMsg and D3bot.NetMsg.TRACERT_LIST)
		or (NET_MSG and NET_MSG.D3BOT_TRACERT_LIST)
		or "D3bot Tracert List"
end

function TU.SendCmd(op, arg)
	if not net or not net.Start then return end
	net.Start(getNetCmd())
		net.WriteString(tostring(op or ""))
		net.WriteString(tostring(arg or ""))
	net.SendToServer()
end

--------------------------------------------------------------------------------
-- Palette & Fonts (matches D3bot.NavUI dark slate)
--------------------------------------------------------------------------------
local COL = {
	bg = Color(16, 20, 26, 232),
	header = Color(24, 30, 39, 245),
	card = Color(32, 39, 49, 240),
	cardHover = Color(44, 54, 68, 248),
	cardActive = Color(34, 72, 92, 248),
	border = Color(62, 180, 198, 210),
	dimBorder = Color(64, 74, 88, 190),
	cyan = Color(60, 235, 215),
	green = Color(98, 220, 138),
	amber = Color(245, 190, 75),
	red = Color(235, 92, 92),
	purple = Color(185, 130, 250),
	text = Color(234, 240, 248),
	dim = Color(156, 168, 184),
	pathRecast = Color(40, 255, 185, 250),
	pathFallback = Color(255, 175, 45, 250),
	targetBeam = Color(255, 85, 85, 200),
	cadeBeam = Color(255, 210, 60, 220),
}

local TAG_COLORS = {
	START = COL.cyan,
	SPAWN = COL.green,
	CLASS = COL.purple,
	TARGET = COL.amber,
	ROUTE = COL.cyan,
	INTENT = Color(125, 205, 255),
	HTN = Color(125, 205, 255),
	OBST = Color(255, 165, 65),
	LADDER = Color(80, 230, 245),
	STUCK = COL.red,
	HIT = COL.green,
	HURT = Color(255, 130, 110),
	DEATH = COL.red,
	ADMIN = COL.purple,
	OPT = COL.amber,
	WARN = COL.red,
}

local function createTracertFonts()
	if not surface or not surface.CreateFont then return end
	local s = getScale()
	surface.CreateFont("DEbot_TraceTitle", { font = "HarmonyOS Sans SC", size = math.max(15, math.floor(s * 17)), weight = 700, extended = true, antialias = true })
	surface.CreateFont("DEbot_TraceBody", { font = "HarmonyOS Sans SC", size = math.max(13, math.floor(s * 14.5)), weight = 500, extended = true, antialias = true })
	surface.CreateFont("DEbot_TraceMono", { font = "Consolas", size = math.max(12, math.floor(s * 13.5)), weight = 500, extended = true, antialias = true })
	surface.CreateFont("DEbot_TraceHint", { font = "HarmonyOS Sans SC", size = math.max(12, math.floor(s * 13)), weight = 400, extended = true, antialias = true })
end

createTracertFonts()
hook.Add("Initialize", "D3bot_Tracert_Fonts", createTracertFonts)
hook.Add("OnScreenSizeChanged", "D3bot_Tracert_Fonts", createTracertFonts)

--------------------------------------------------------------------------------
-- Interactive Zombie Selector & Suicide Control Window
--------------------------------------------------------------------------------
function TU.CloseMenu()
	if IsValid(TU.MenuFrame) then
		TU.MenuFrame:Close()
	end
	TU.MenuFrame = nil
end

function TU.PopulateMenuList()
	local scroll = TU.MenuScroll
	if not IsValid(scroll) then return end
	local vbar = scroll.GetVBar and scroll:GetVBar() or nil
	local savedScroll = (vbar and vbar.GetScroll) and vbar:GetScroll() or 0
	scroll:Clear()

	local roster = TU.Roster or {}
	local activeId = (TU.MenuMeta and TU.MenuMeta.activeId) or (TU.Active and TU.State and TU.State.entIdx) or 0

	if #roster == 0 then
		local emptyLbl = vgui.Create("DLabel", scroll)
		emptyLbl:Dock(TOP)
		emptyLbl:SetTall(UI(40))
		emptyLbl:DockMargin(UI(8), UI(12), UI(8), UI(8))
		emptyLbl:SetFont("DEbot_TraceBody")
		emptyLbl:SetTextColor(COL.dim)
		emptyLbl:SetContentAlignment(5)
		emptyLbl:SetText("当前没有机器人可供追踪")
		return
	end

	for i = 1, #roster do
		local entry = roster[i]
		local row = vgui.Create("DButton", scroll)
		row:Dock(TOP)
		row:SetTall(UI(34))
		row:DockMargin(UI(4), UI(2), UI(4), UI(2))
		row:SetText("")
		local isSelected = (entry.entIdx == activeId)

		row.Paint = function(self, w, h)
			local bg = isSelected and COL.cardActive or (self:IsHovered() and COL.cardHover or COL.card)
			draw.RoundedBox(4, 0, 0, w, h, bg)
			local barCol = isSelected and COL.cyan or (not entry.alive and COL.red or (string.sub(entry.className or "", 1, 6) == "人类" and Color(90, 185, 255) or COL.green))
			draw.RoundedBoxEx(4, 0, 0, UI(3), h, barCol, true, false, true, false)

			local leftTxt = string.format("#%d  %s  (%s)", entry.entIdx, entry.nick, entry.className)
			draw.SimpleText(leftTxt, "DEbot_TraceBody", UI(12), h * 0.5, COL.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

			local hpTxt = entry.alive and string.format("HP %d/%d", entry.hp, entry.maxHp) or "重生中"
			local rightTxt = string.format("%s  |  %s  |  %s  |  %du", hpTxt, entry.navEngine, entry.intent, entry.dist)
			draw.SimpleText(rightTxt, "DEbot_TraceMono", w - UI(10), h * 0.5, entry.alive and COL.dim or COL.red, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		end

		row.DoClick = function()
			TU.SendCmd("pick", tostring(entry.entIdx))
			TU.CloseMenu()
		end
	end

	if vbar and vbar.SetScroll and savedScroll > 0 then
		timer.Simple(0, function()
			if IsValid(vbar) then
				vbar:SetScroll(savedScroll)
			end
		end)
	end
end

function TU.OpenMenu()
	if IsValid(TU.MenuFrame) then
		TU.PopulateMenuList()
		TU.MenuFrame:MakePopup()
		return
	end

	local fw, fh = UI(680), UI(460)
	local frame = vgui.Create("DFrame")
	frame:SetSize(fw, fh)
	frame:Center()
	frame:SetTitle("")
	frame:ShowCloseButton(false)
	frame:SetDraggable(true)
	frame:MakePopup()
	TU.MenuFrame = frame

	frame.Paint = function(_, w, h)
		draw.RoundedBox(6, 0, 0, w, h, COL.bg)
		draw.RoundedBoxEx(6, 0, 0, w, UI(36), COL.header, true, true, false, false)
		surface.SetDrawColor(COL.border)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
		draw.SimpleText("DEbot 机器人全过程追踪器 (TRACERT) — 人类与僵尸", "DEbot_TraceTitle", UI(14), UI(18), COL.cyan, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end

	frame.OnKeyCodePressed = function(self, code)
		if code == KEY_ESCAPE or code == KEY_R then
			TU.CloseMenu()
		end
	end

	local closeBtn = vgui.Create("DButton", frame)
	closeBtn:SetSize(UI(28), UI(24))
	closeBtn:SetPos(fw - UI(34), UI(6))
	closeBtn:SetText("")
	closeBtn.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self:IsHovered() and COL.red or COL.card)
		draw.SimpleText("×", "DEbot_TraceTitle", w * 0.5, h * 0.5, COL.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	closeBtn.DoClick = function() TU.CloseMenu() end

	-- Toolbar row
	local topTools = vgui.Create("DPanel", frame)
	topTools:Dock(TOP)
	topTools:SetTall(UI(30))
	topTools:DockMargin(UI(8), UI(14), UI(8), UI(4))
	topTools.Paint = function() end

	local function makeActionBtn(parent, label, bgCol, onClick)
		local b = vgui.Create("DButton", parent)
		b:SetText("")
		b._lbl = label
		b.Paint = function(self, w, h)
			local c = bgCol or COL.card
			if self:IsHovered() then
				c = Color(math.min(c.r + 22, 255), math.min(c.g + 22, 255), math.min(c.b + 22, 255), 250)
			end
			draw.RoundedBox(4, 0, 0, w, h, c)
			surface.SetDrawColor(COL.dimBorder)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
			draw.SimpleText(self._lbl, "DEbot_TraceHint", w * 0.5, h * 0.5, COL.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
		b.DoClick = onClick
		return b
	end

	local topBtns = {
		makeActionBtn(topTools, "追踪最近机器人", Color(36, 92, 74), function()
			TU.SendCmd("pick", "nearest")
			TU.CloseMenu()
		end),
		makeActionBtn(topTools, "刷新列表", COL.card, function()
			TU.SendCmd("refresh_list", "")
		end),
		makeActionBtn(topTools, "切换视角 (1P/3P)", Color(42, 72, 102), function()
			TU.SendCmd("view", "toggle")
		end),
		makeActionBtn(topTools, "退出追踪", Color(128, 46, 52), function()
			TU.SendCmd("stop", "")
			TU.CloseMenu()
		end),
	}
	topTools.PerformLayout = function(_, w, h)
		local gap = UI(6)
		local bw = math.floor((w - gap * (#topBtns - 1)) / #topBtns)
		for i = 1, #topBtns do
			topBtns[i]:SetPos((i - 1) * (bw + gap), 0)
			topBtns[i]:SetSize(bw, h)
		end
	end

	-- Bottom suicide & safety control bar
	local botBar = vgui.Create("DPanel", frame)
	botBar:Dock(BOTTOM)
	botBar:SetTall(UI(34))
	botBar:DockMargin(UI(8), UI(4), UI(8), UI(8))
	botBar.Paint = function() end

	local btnKillBot = makeActionBtn(botBar, "处死当前目标 (看重生)", Color(132, 68, 38), function()
		TU.SendCmd("killbot", "")
	end)
	local btnToggleBotSuicide = makeActionBtn(botBar, "允许僵尸自杀: 开", COL.card, function()
		TU.SendCmd("toggle_botsuicide", "")
		timer.Simple(0.15, function()
			if IsValid(TU.MenuFrame) then TU.SendCmd("refresh_list", "") end
		end)
	end)
	local btnSelfKill = makeActionBtn(botBar, "自身主动自杀 (可选)", Color(112, 38, 46), function()
		TU.SendCmd("selfkill", "")
		TU.CloseMenu()
	end)

	local botBtns = { btnKillBot, btnToggleBotSuicide, btnSelfKill }
	botBar.PerformLayout = function(_, w, h)
		local gap = UI(6)
		local bw = math.floor((w - gap * (#botBtns - 1)) / #botBtns)
		for i = 1, #botBtns do
			botBtns[i]:SetPos((i - 1) * (bw + gap), 0)
			botBtns[i]:SetSize(bw, h)
		end
	end

	frame._nextListRefresh = RealTime() + 1.0
	botBar.Think = function()
		local allow = (TU.Active and TU.State.allowBotSuicide ~= false)
			or (not TU.Active and (TU.MenuMeta.allowBotSuicide ~= false))
		btnToggleBotSuicide._lbl = allow and "允许僵尸自杀: 开" or "允许僵尸自杀: 禁"
		local vm = (TU.Active and TU.State.viewMode) or (TU.MenuMeta.viewMode or "3p")
		topBtns[3]._lbl = (vm == "1p") and "当前: 第一人称 (切3P)" or "当前: 第三人称 (切1P)"
		local rt = RealTime()
		if rt >= (frame._nextListRefresh or 0) then
			frame._nextListRefresh = rt + 1.0
			TU.SendCmd("refresh_list", "")
		end
	end

	local scroll = vgui.Create("DScrollPanel", frame)
	scroll:Dock(FILL)
	scroll:DockMargin(UI(8), UI(2), UI(8), UI(2))
	TU.MenuScroll = scroll

	TU.PopulateMenuList()
end

--------------------------------------------------------------------------------
-- Net Receivers
--------------------------------------------------------------------------------
if net and net.Receive then
	net.Receive(getNetState(), function()
		local active = net.ReadBool()
		if not active then
			TU.Active = false
			TU.State = {}
			TU.SmoothOrigin = nil
			TU.SmoothAng = nil
			return
		end

		local st = {}
		st.viewMode = net.ReadString()
		st.viewerFakeDead = net.ReadBool()
		st.allowBotSuicide = net.ReadBool()
		st.entIdx = net.ReadInt(16)
		st.nick = net.ReadString()
		st.className = net.ReadString()
		st.isHuman = net.ReadBool()
		st.alive = net.ReadBool()
		st.hp = net.ReadInt(16)
		st.maxHp = math.max(1, net.ReadInt(16))
		st.speed = net.ReadUInt(12)
		st.pos = net.ReadVector()
		st.eyePos = net.ReadVector()
		st.eyeAng = net.ReadAngle()
		st.navEngine = net.ReadString()
		st.isRecast = net.ReadBool()
		st.isPartial = net.ReadBool()
		st.pathMs = net.ReadUInt(16) / 100
		st.intent = net.ReadString()
		st.intentScore = net.ReadUInt(8) / 200
		st.htnText = net.ReadString()
		st.banditText = net.ReadString()
		st.targetName = net.ReadString()
		st.targetDist = net.ReadUInt(16)
		if net.ReadBool() then
			st.targetPos = net.ReadVector()
		end
		st.canSee = net.ReadBool()
		st.canWalkDirect = net.ReadBool()
		st.barricadeName = net.ReadString()
		st.barricadeDist = net.ReadUInt(16)
		if net.ReadBool() then
			st.barricadePos = net.ReadVector()
		end
		st.flagsText = net.ReadString()

		local wpCount = net.ReadUInt(5)
		local wps = {}
		for i = 1, wpCount do
			wps[i] = Vector(net.ReadInt(16), net.ReadInt(16), net.ReadInt(16))
		end
		st.waypoints = wps

		local evCount = net.ReadUInt(4)
		local events = {}
		for i = 1, evCount do
			events[i] = {
				t = net.ReadString(),
				tag = net.ReadString(),
				text = net.ReadString(),
			}
		end
		st.events = events

		local econLabel = trText("D3bot_tracert_economy", "经济")
		local extraLabel = st.isHuman and econLabel or "Bandit"
		local brainFmt = trText("D3bot_tracert_brain_fmt", "决策: 意图=%s(%.2f)  |  HTN=%s  |  %s=%s")
		st.brainLine = string.format(brainFmt,
			st.intent or "-", st.intentScore or 0, st.htnText or "-", extraLabel, st.banditText or "-")
		st.hintText = trText("D3bot_tracert_hint", "左/右键: 切换上下机器人  ·  空格: 1P/3P视角  ·  R: 选择机器人与自杀控制  ·  d3bot_tracert off: 退出追踪")

		if TU.State and TU.State.entIdx ~= st.entIdx then
			TU.SmoothOrigin = nil
			TU.SmoothAng = nil
		end

		TU.Active = true
		TU.State = st
	end)

	net.Receive(getNetList(), function()
		local openMenu = net.ReadBool()
		local meta = {
			activeId = net.ReadInt(16),
			active = net.ReadBool(),
			viewMode = net.ReadString(),
			allowBotSuicide = net.ReadBool(),
			viewerFakeDead = net.ReadBool(),
		}
		local count = net.ReadUInt(7)
		local roster = {}
		for i = 1, count do
			roster[i] = {
				entIdx = net.ReadInt(16),
				nick = net.ReadString(),
				className = net.ReadString(),
				alive = net.ReadBool(),
				hp = net.ReadInt(16),
				maxHp = math.max(1, net.ReadInt(16)),
				navEngine = net.ReadString(),
				intent = net.ReadString(),
				dist = net.ReadUInt(16),
			}
		end
		TU.MenuMeta = meta
		TU.Roster = roster

		if openMenu then
			TU.OpenMenu()
		elseif IsValid(TU.MenuFrame) then
			TU.PopulateMenuList()
		end
	end)
end

--------------------------------------------------------------------------------
-- Camera Override (1P / 3P), 3D Path Highlight & Bottom-Center Tracert HUD
--------------------------------------------------------------------------------
if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_TracertUI_"

	-- Hide local player's body when in fake-dead roam or tracert
	hook.Add("ShouldDrawLocalPlayer", hookPrefix .. "HideFakeDead", function(pl)
		if TU.Active then return false end
		if IsValid(pl) and pl:GetNWBool("D3bot_FakeDead", false) then return false end
	end)

	-- High-priority camera override locking onto the traced zombie
	hook.Add("CalcView", hookPrefix .. "Camera", function(pl, origin, angles, fov, znear, zfar)
		if not TU.Active then return end
		local st = TU.State
		if not st or not st.pos then return end

		local ent = (st.entIdx and st.entIdx > 0) and Entity(st.entIdx) or nil
		local hasLiveEnt = IsValid(ent) and not ent:IsDormant()

		local targetEye = (hasLiveEnt and st.alive) and ent:EyePos() or (st.eyePos or (st.pos + Vector(0, 0, 56)))
		local targetAng = st.eyeAng or (hasLiveEnt and ent:EyeAngles()) or angles

		local desiredOrigin, desiredAng
		if st.viewMode == "1p" and st.alive then
			local fwd = targetAng:Forward()
			local tr = util.TraceLine({
				start = targetEye,
				endpos = targetEye + fwd * 14,
				mask = MASK_SOLID_BRUSHONLY,
			})
			desiredOrigin = tr.Hit and (tr.HitPos - fwd * 2) or (targetEye + fwd * 12)
			desiredAng = Angle(targetAng.p, targetAng.y, 0)
		else
			-- Third-person chase camera behind & slightly above zombie's aim yaw
			local chaseAng = Angle(math.Clamp((targetAng.p or 0) * 0.35 + 14, -20, 45), targetAng.y or 0, 0)
			local backDir = chaseAng:Forward()
			local pivot = targetEye + Vector(0, 0, 14)
			local rawCam = pivot - backDir * 96
			local tr = util.TraceHull({
				start = pivot,
				endpos = rawCam,
				mins = Vector(-6, -6, -6),
				maxs = Vector(6, 6, 6),
				mask = MASK_SOLID_BRUSHONLY,
			})
			desiredOrigin = tr.Hit and (tr.HitPos + tr.HitNormal * 4) or rawCam
			desiredAng = chaseAng
		end

		local ft = math.Clamp(FrameTime() * 16, 0.08, 1)
		if not TU.SmoothOrigin or TU.SmoothOrigin:DistToSqr(desiredOrigin) > (600 * 600) then
			TU.SmoothOrigin = desiredOrigin
			TU.SmoothAng = desiredAng
		else
			TU.SmoothOrigin = LerpVector(ft, TU.SmoothOrigin, desiredOrigin)
			TU.SmoothAng = LerpAngle(ft, TU.SmoothAng, desiredAng)
		end

		return {
			origin = TU.SmoothOrigin,
			angles = TU.SmoothAng,
			fov = fov,
			znear = znear,
			zfar = zfar,
			drawviewer = false,
		}
	end)

	-- 3D world visualization of the traced zombie's exact live path & target lock
	local Z_LIFT = Vector(0, 0, 10)
	hook.Add("PostDrawTranslucentRenderables", hookPrefix .. "Draw3D", function(_, bSkybox)
		if bSkybox or not TU.Active then return end
		local st = TU.State
		if not st then return end

		local wps = st.waypoints
		local nWps = wps and #wps or 0
		if nWps == 0 and not st.targetPos and not st.barricadePos then return end

		render.SetColorMaterial()
		local pathCol = st.isRecast and COL.pathRecast or COL.pathFallback

		if nWps >= 2 then
			for i = 1, nWps - 1 do
				render.DrawBeam(wps[i] + Z_LIFT, wps[i + 1] + Z_LIFT, 3.2, 0, 1, pathCol)
			end
			for i = 2, nWps do
				render.DrawSphere(wps[i] + Z_LIFT, 4.2, 8, 8, pathCol)
			end
		end

		local botPos = st.pos
		if botPos and st.targetPos then
			render.DrawLine(botPos + Vector(0, 0, 40), st.targetPos + Vector(0, 0, 40), COL.targetBeam, true)
		end
		if botPos and st.barricadePos then
			render.DrawBeam(botPos + Vector(0, 0, 36), st.barricadePos, 2.5, 0, 1, COL.cadeBeam)
			render.DrawSphere(st.barricadePos, 5.5, 8, 8, COL.cadeBeam)
		end
	end)

	-- Bottom-Center Tracert Telemetry & Full-Lifecycle Log HUD
	local TRACERT_LINE_LEGEND = {
		{ col = COL.pathRecast,   txt = "青绿粗线: Recast 3D路径" },
		{ col = COL.pathFallback, txt = "暖橙粗线: D3botNav回退路径" },
		{ col = COL.targetBeam,   txt = "红细线: 锁定目标方向" },
		{ col = COL.cadeBeam,     txt = "金黄粗线: 锁定路障/门" },
	}

	hook.Add("HUDPaint", hookPrefix .. "HUD", function()
		if not TU.Active then return end
		local st = TU.State
		if not st or not st.nick then return end

		local scrW, scrH = ScrW(), ScrH()
		local events = st.events or {}
		local maxVisEvents = 6
		local evShow = math.min(#events, maxVisEvents)
		local evStart = math.max(1, #events - evShow + 1)

		local lineH = UI(18)
		local panelW = math.min(UI(840), scrW - UI(32))
		local headerH = UI(28)
		local metaH = UI(42)
		local legendH = UI(22)
		local footerH = UI(22)
		local logH = math.max(UI(26), evShow * lineH + UI(10))
		local panelH = headerH + metaH + logH + legendH + footerH + UI(8)

		local x = math.floor((scrW - panelW) * 0.5)
		local y = scrH - panelH - UI(16)

		-- Outer card
		draw.RoundedBox(6, x, y, panelW, panelH, COL.bg)
		draw.RoundedBoxEx(6, x, y, panelW, headerH, COL.header, true, true, false, false)
		surface.SetDrawColor(COL.border)
		surface.DrawOutlinedRect(x, y, panelW, panelH, 1)

		-- Header: identity, HP, speed, view mode, safety badge
		local statusCol = st.alive and COL.green or COL.red
		local statusTxt = st.alive and "存活" or "重生中"
		local title = string.format("[TRACERT] #%d %s | %s | %s | HP %d/%d | %du/s",
			st.entIdx or 0, st.nick or "", st.className or "", statusTxt, st.hp or 0, st.maxHp or 1, st.speed or 0)
		draw.SimpleText(title, "DEbot_TraceTitle", x + UI(10), y + headerH * 0.5, statusCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

		local rightBadges = string.format("视角:%s | %s | 僵尸自杀:%s",
			(st.viewMode == "1p") and "第一人称(1P)" or "第三人称(3P)",
			st.viewerFakeDead and "假死保护" or "实体",
			st.allowBotSuicide ~= false and "开" or "禁")
		draw.SimpleText(rightBadges, "DEbot_TraceHint", x + panelW - UI(10), y + headerH * 0.5, COL.cyan, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)

		-- 决策概览（已在 net.Receive 中按快照频率预格式化，避免每帧查表与拼接）
		local my = y + headerH + UI(4)
		draw.SimpleText(st.brainLine or "", "DEbot_TraceBody", x + UI(10), my + UI(9), COL.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

		local losTxt = st.canWalkDirect and "可直行" or (st.canSee and "直视" or "遮挡")
		local cadeTxt = (st.barricadeName and st.barricadeName ~= "")
			and string.format(" | 路障:%s(%du)", st.barricadeName, st.barricadeDist or 0) or ""
		local navLine = string.format("导航: %s (%.2fms, %d点)  |  目标:%s(%du,%s)%s  |  状态:%s",
			st.navEngine or "-", st.pathMs or 0, math.max(0, #(st.waypoints or {}) - 1),
			st.targetName or "-", st.targetDist or 0, losTxt, cadeTxt, st.flagsText or "-")
		local navCol = st.isRecast and COL.cyan or COL.amber
		draw.SimpleText(navLine, "DEbot_TraceBody", x + UI(10), my + UI(28), navCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

		-- Divider
		local ly = my + metaH
		surface.SetDrawColor(COL.dimBorder)
		surface.DrawLine(x + UI(8), ly, x + panelW - UI(8), ly)

		-- Tracert timeline log
		local cy = ly + UI(6)
		if evShow == 0 then
			draw.SimpleText("等待机器人事件流...", "DEbot_TraceMono", x + UI(10), cy + UI(8), COL.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		else
			for i = evStart, #events do
				local ev = events[i]
				local tagCol = TAG_COLORS[ev.tag] or COL.text
				draw.SimpleText(ev.t or "", "DEbot_TraceMono", x + UI(10), cy + lineH * 0.5, COL.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				draw.SimpleText(string.format("%-6s", ev.tag or ""), "DEbot_TraceMono", x + UI(76), cy + lineH * 0.5, tagCol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				draw.SimpleText(ev.text or "", "DEbot_TraceMono", x + UI(136), cy + lineH * 0.5, COL.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				cy = cy + lineH
			end
		end

		-- 3D Line Color Legend strip
		local legY = y + panelH - footerH - legendH
		surface.SetDrawColor(COL.dimBorder)
		surface.DrawLine(x + UI(8), legY, x + panelW - UI(8), legY)
		local legMidY = legY + legendH * 0.5
		local lx = x + UI(10)
		draw.SimpleText("线条说明:", "DEbot_TraceHint", lx, legMidY, COL.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		surface.SetFont("DEbot_TraceHint")
		lx = lx + surface.GetTextSize("线条说明:") + UI(10)
		for i = 1, #TRACERT_LINE_LEGEND do
			local item = TRACERT_LINE_LEGEND[i]
			surface.SetDrawColor(item.col)
			surface.DrawRect(lx, legMidY - UI(2), UI(14), UI(4))
			lx = lx + UI(18)
			draw.SimpleText(item.txt, "DEbot_TraceHint", lx, legMidY, item.col, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			lx = lx + surface.GetTextSize(item.txt) + UI(16)
		end

		-- Footer hotkeys
		local fy = y + panelH - footerH
		surface.SetDrawColor(COL.dimBorder)
		surface.DrawLine(x + UI(8), fy, x + panelW - UI(8), fy)
		local hint = st.hintText or "左/右键: 切换上下机器人  ·  空格: 1P/3P视角  ·  R: 选择机器人与自杀控制  ·  d3bot_tracert off: 退出追踪"
		draw.SimpleText(hint, "DEbot_TraceHint", x + panelW * 0.5, fy + footerH * 0.5, COL.dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end)
end
