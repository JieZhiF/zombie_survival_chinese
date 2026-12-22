-- ============================================================================
-- vgui/meshing_main.lua — DEbot NavMesh Editor 5 Custom Dark Tab Panels
-- Built on D3bot.NavUI (HarmonyOS Sans SC + Consolas, zero default white lists).
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

if not CLIENT then return end

local function getUI()
	return D3bot and D3bot.NavUI
end

local function UI(n)
	local nav = getUI()
	if nav and nav.UI then return nav.UI(n) end
	local scale = BetterScreenScale and BetterScreenScale() or (ScrH() / 1080)
	return math.floor(n * scale + 0.5)
end

local editModesInfo = {
	{ short = "[1] 创建 / 连画", tip = "左键：准星落点建点\n右键：建点并自动连到上一锚点（连画）" },
	{ short = "[2] 连接 / 单向", tip = "左键：选中起点再点终点建双向边\n右键：建单向边或循环翻转现有连线方向" },
	{ short = "[3] 合并 / 拆分", tip = "左键：合并两个节点\n右键：沿准星轴向拆分区域或向外延伸" },
	{ short = "[4] 移动节点", tip = "左键：移动到落点（多选时整体平移含区域）\n右键：沿准星单轴微调" },
	{ short = "[5] 调整区域", tip = "左键：选中节点\n右键：按网格吸附拉伸/收缩区域边界" },
	{ short = "[6] 复制节点", tip = "左键：加入/移出多选\n右键：沿准星轴向复制选中节点与内部连线" },
	{ short = "[7] 刷参数", tip = "左键：将最近参数应用到选中/准星项\n右键：清除该参数" },
	{ short = "[8] 删除 / 清区", tip = "左键：删除全部选中节点或准星项\n右键：清除区域（保留节点）" },
}

-- ============================================================================
-- Tab 1: 编辑 (D3bot_MeshingMain)
-- ============================================================================
local MAIN = {}

function MAIN:Init()
	local NavUI = getUI()
	local C = NavUI.Col
	self.Paint = function() end

	local scroll = vgui.Create("DScrollPanel", self)
	scroll:Dock(FILL)

	NavUI.MakeSection(scroll, "编辑模式（数字键 1-8 或 R 轮换）")

	-- 2x4 Visual Mode Card Grid
	local grid = vgui.Create("DPanel", scroll)
	grid:Dock(TOP)
	grid:SetTall(UI(148))
	grid:DockMargin(UI(8), UI(2), UI(8), UI(4))
	grid.Paint = function() end

	local modeBtns = {}
	for i, info in ipairs(editModesInfo) do
		modeBtns[i] = NavUI.MakeButton(grid, info.short, {
			bg = C.card,
			alignLeft = true,
			font = NavUI.Fonts.Small,
			activeFn = function() return (D3bot.MapNavMeshEditMode or 1) == i end,
		}, function()
			D3bot.MapNavMeshEditMode = i
			if D3bot.SendNavMeshEditorCmd then
				D3bot.SendNavMeshEditorCmd("set_mode", tostring(i))
			else
				RunConsoleCommand("d3bot_nav_editmode", tostring(i))
			end
		end)
	end
	grid.PerformLayout = function(_, w)
		local gap = UI(4)
		local bw = math.floor((w - gap) / 2)
		local bh = UI(34)
		for i = 1, #modeBtns do
			local colIdx = (i - 1) % 2
			local rowIdx = math.floor((i - 1) / 2)
			modeBtns[i]:SetPos(colIdx * (bw + gap), rowIdx * (bh + gap))
			modeBtns[i]:SetSize(bw, bh)
		end
	end

	-- Active Mode Tip Card
	local tipCard = vgui.Create("DPanel", scroll)
	tipCard:Dock(TOP)
	tipCard:SetTall(UI(52))
	tipCard:DockMargin(UI(8), UI(2), UI(8), UI(4))
	tipCard.Paint = function(_, w, h)
		draw.RoundedBox(4, 0, 0, w, h, Color(30, 38, 50, 240))
		draw.RoundedBoxEx(4, 0, 0, UI(3), h, C.warn, true, false, true, false)
		local m = editModesInfo[D3bot.MapNavMeshEditMode or 1] or editModesInfo[1]
		local lines = string.Explode("\n", m.tip)
		draw.SimpleText(lines[1] or "", NavUI.Fonts.Small, UI(10), UI(16), C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		draw.SimpleText(lines[2] or "", NavUI.Fonts.Small, UI(10), UI(36), C.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end

	-- Grid Snap Segmented Control
	NavUI.MakeSection(scroll, "XY 网格吸附与贴地")
	NavUI.MakeSegmented(scroll, {
		{ label = "关闭", val = 0 },
		{ label = "8u", val = 8 },
		{ label = "16u", val = 16 },
		{ label = "32u", val = 32 },
	}, function()
		return D3bot.Convar_Navmeshing_GridSnap and D3bot.Convar_Navmeshing_GridSnap:GetInt() or 0
	end, function(v)
		RunConsoleCommand("d3bot_navmeshing_gridsnap", tostring(v))
	end)

	NavUI.MakeCheckRow(scroll, "自动贴地 (Ground Snap)", "d3bot_navmeshing_groundsnap", "建点与移动时自动贴合下方地面，防止悬空")

	-- Multi-Select Tools
	NavUI.MakeSection(scroll, "多选批量操作（Shift + 左键可任意增减）")
	local selRow = vgui.Create("DPanel", scroll)
	selRow:Dock(TOP)
	selRow:SetTall(UI(28))
	selRow:DockMargin(UI(8), UI(2), UI(8), UI(8))
	selRow.Paint = function() end
	local selBtns = {
		NavUI.MakeButton(selRow, "框选 256u", { bg = C.card }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("select_radius", "256") end
		end),
		NavUI.MakeButton(selRow, "框选 512u", { bg = C.card }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("select_radius", "512") end
		end),
		NavUI.MakeButton(selRow, "批量删除选中", { bg = C.dangerBg }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("batch_delete") end
		end),
	}
	selRow.PerformLayout = function(_, w, h)
		local gap = UI(4)
		local bw = math.floor((w - gap * 2) / 3)
		for i = 1, 3 do
			selBtns[i]:SetPos((i - 1) * (bw + gap), 0)
			selBtns[i]:SetSize(bw, h)
		end
	end
end

vgui.Register("D3bot_MeshingMain", MAIN, "DPanel")

-- ============================================================================
-- Tab 2: 属性检查器 (D3bot_MeshingInspector)
-- ============================================================================
local INSPECTOR = {}

local LINK_PRESETS = {
	{ zh = "单向正向 · Forward", en = "Direction = Forward", key = "Direction", val = "Forward", bar = Color(86, 156, 214) },
	{ zh = "单向反向 · Backward", en = "Direction = Backward", key = "Direction", val = "Backward", bar = Color(86, 156, 214) },
	{ zh = "恢复双向 (清除)", en = "Clear Direction", key = "Direction", val = "", bar = Color(120, 128, 142) },
	{ zh = "梯子 · Ladder", en = "Path = Ladder", key = "Path", val = "Ladder", bar = Color(40, 225, 245) },
	{ zh = "需跳跃 · Jumping", en = "Jumping = Needed", key = "Jumping", val = "Needed", bar = Color(185, 95, 255) },
	{ zh = "需攀爬 · Climbing", en = "Climbing = Needed", key = "Climbing", val = "Needed", bar = Color(185, 95, 255) },
	{ zh = "需扑击 · Pouncing", en = "Pouncing = Needed", key = "Pouncing", val = "Needed", bar = Color(185, 95, 255) },
	{ zh = "高代价 · Cost=500", en = "Cost = 500", key = "Cost", val = "500", bar = Color(215, 175, 55) },
}

local NODE_PRESETS = {
	{ zh = "强制蹲伏 · Duck", en = "Duck = Always", key = "Duck", val = "Always", bar = Color(75, 150, 255) },
	{ zh = "强制跳跃 · Jump", en = "Jump = Always", key = "Jump", val = "Always", bar = Color(185, 95, 255) },
	{ zh = "禁止跳跃 · NoJump", en = "Jump = Disabled", key = "Jump", val = "Disabled", bar = Color(145, 155, 175) },
	{ zh = "遇墙自杀 · Suicide", en = "Wall = Suicide", key = "Wall", val = "Suicide", bar = Color(240, 80, 165) },
	{ zh = "遇墙重寻 · Retarget", en = "Wall = Retarget", key = "Wall", val = "Retarget", bar = Color(240, 80, 165) },
	{ zh = "封锁 · Blocked", en = "Condition = Blocked", key = "Condition", val = "Blocked", bar = Color(145, 155, 175) },
	{ zh = "解封 · Unblocked", en = "Condition = Unblocked", key = "Condition", val = "Unblocked", bar = Color(98, 198, 126) },
	{ zh = "清除限高 · MaxHeight", en = "Clear MaxHeight", key = "MaxHeight", val = "", bar = Color(120, 128, 142) },
}

function INSPECTOR:Init()
	local NavUI = getUI()
	local C = NavUI.Col
	self.Paint = function() end
	self.LockedItemId = nil
	self.LastSig = ""

	local scroll = vgui.Create("DScrollPanel", self)
	scroll:Dock(FILL)
	self.Scroll = scroll

	-- Target Header Card
	local targetCard = vgui.Create("DPanel", scroll)
	targetCard:Dock(TOP)
	targetCard:SetTall(UI(38))
	targetCard:DockMargin(UI(8), UI(8), UI(8), UI(4))
	targetCard.Paint = function(_, w, h)
		draw.RoundedBox(4, 0, 0, w, h, C.card)
		surface.SetDrawColor(C.border.r, C.border.g, C.border.b, 180)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local targetLbl = vgui.Create("DLabel", targetCard)
	targetLbl:Dock(FILL)
	targetLbl:DockMargin(UI(10), 0, UI(6), 0)
	targetLbl:SetFont(NavUI.Fonts.Section)
	targetLbl:SetTextColor(C.warn)
	targetLbl:SetText("当前目标：无（对准元素或先多选）")
	self.TargetLabel = targetLbl

	local lockBtn = NavUI.MakeButton(targetCard, "锁定准星", { bg = C.accentSoft }, function()
		if self.LockedItemId ~= nil then
			self.LockedItemId = nil
		else
			local cur = D3bot.GetClientCursoredItemOrNil and D3bot.GetClientCursoredItemOrNil()
			if cur and cur.Id ~= nil then
				self.LockedItemId = cur.Id
			end
		end
		self.LastSig = ""
	end)
	lockBtn:Dock(RIGHT)
	lockBtn:SetWide(UI(76))
	lockBtn:DockMargin(0, UI(4), UI(4), UI(4))
	self.LockBtn = lockBtn

	local function applyParam(key, val)
		if not key or key == "" or not D3bot.SendNavMeshEditorCmd then return end
		local st = D3bot.NavEditorState
		local selIds = st and st.selectedIds or {}
		if #selIds > 0 and self.LockedItemId == nil then
			D3bot.SendNavMeshEditorCmd("batch_set_param", key, val or "")
			return
		end
		local targetId = self.LockedItemId
		if targetId == nil then
			local cur = D3bot.GetClientCursoredItemOrNil and D3bot.GetClientCursoredItemOrNil()
			targetId = cur and cur.Id or nil
		end
		if targetId ~= nil then
			D3bot.SendNavMeshEditorCmd("set_param", tostring(targetId), key, val or "")
		end
	end
	self.ApplyParam = applyParam

	local isZh = NavUI.IsChinese()
	local function buildPresetGrid(title, presets)
		NavUI.MakeSection(scroll, title)
		local grid = vgui.Create("DPanel", scroll)
		grid:Dock(TOP)
		local rows = math.ceil(#presets / 2)
		grid:SetTall(rows * UI(30) + (rows - 1) * UI(4))
		grid:DockMargin(UI(8), UI(2), UI(8), UI(4))
		grid.Paint = function() end
		local btns = {}
		for i, preset in ipairs(presets) do
			local lbl = isZh and preset.zh or preset.en
			btns[i] = NavUI.MakeButton(grid, lbl, {
				bg = C.card,
				accentBar = preset.bar,
				alignLeft = true,
				font = NavUI.Fonts.Small,
			}, function()
				applyParam(preset.key, preset.val)
			end)
		end
		grid.PerformLayout = function(_, w)
			local gap = UI(4)
			local bw = math.floor((w - gap) / 2)
			local bh = UI(30)
			for i = 1, #btns do
				local colIdx = (i - 1) % 2
				local rowIdx = math.floor((i - 1) / 2)
				btns[i]:SetPos(colIdx * (bw + gap), rowIdx * (bh + gap))
				btns[i]:SetSize(bw, bh)
			end
		end
	end

	buildPresetGrid(isZh and "连线一键预设（Link Presets）" or "Link Presets", LINK_PRESETS)
	buildPresetGrid(isZh and "节点一键预设（Node Presets）" or "Node Presets", NODE_PRESETS)

	-- Custom Parameter Form (Bilingual on Chinese clients; pure English on English clients)
	-- Fixed-slot container prevents VGUI2 Dock/SetVisible/Focus z-order jumps below ParamsContainer.
	NavUI.MakeSection(scroll, isZh and "自定义参数（支持全部 D3bot.Params）" or "Custom Parameters (D3bot.Params)")
	self.SelectedParamKey = nil
	self.SelectedEnumVal = nil
	self.CustomFormMode = "none" -- "none" | "enum" | "text"

	local customForm = vgui.Create("DPanel", scroll)
	customForm:Dock(TOP)
	customForm:DockMargin(UI(8), UI(2), UI(8), UI(4))
	customForm.Paint = function() end
	self.CustomForm = customForm

	local keyBox = NavUI.StyleComboBox(vgui.Create("DComboBox", customForm))
	keyBox:SetValue(isZh and "选择参数名..." or "Select parameter...")
	local paramKeys = {}
	if D3bot.Params and D3bot.Params.Correct then
		for k in pairs(D3bot.Params.Correct) do paramKeys[#paramKeys + 1] = k end
		table.sort(paramKeys)
		for _, k in ipairs(paramKeys) do
			keyBox:AddChoice(NavUI.FormatParamKey(k), k)
		end
	end
	self.KeyBox = keyBox

	-- Dynamic Value Controls: enumBox (shown for enum params) OR valEntry + inputHintCard (shown for free-input params)
	local enumBox = NavUI.StyleComboBox(vgui.Create("DComboBox", customForm))
	enumBox:SetVisible(false)
	enumBox.OnSelect = function(_, _, val, data)
		self.SelectedEnumVal = data or val
	end
	self.EnumBox = enumBox

	local valEntry = NavUI.StyleTextEntry(vgui.Create("DTextEntry", customForm))
	valEntry:SetVisible(false)
	self.ValEntry = valEntry

	local inputHintCard = vgui.Create("DPanel", customForm)
	inputHintCard:SetVisible(false)
	inputHintCard._hintText = ""
	inputHintCard.Paint = function(selfCard, w, h)
		draw.RoundedBox(4, 0, 0, w, h, C.hintBg)
		draw.RoundedBoxEx(4, 0, 0, UI(3), h, C.warn, true, false, true, false)
		draw.SimpleText(selfCard._hintText or "", NavUI.Fonts.Small, UI(9), h * 0.5, C.hintText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	self.InputHintCard = inputHintCard

	local function resolveSelectedParamKey()
		if self.SelectedParamKey and self.SelectedParamKey ~= "" then
			return self.SelectedParamKey
		end
		local txt = keyBox:GetValue() or ""
		return txt:match("^([%w_]+)")
	end

	local formRow = vgui.Create("DPanel", customForm)
	formRow.Paint = function() end
	local bApply = NavUI.MakeButton(formRow, isZh and "应用到目标" or "Apply", { bg = C.successBg }, function()
		local k = resolveSelectedParamKey()
		if not k or k == "" then return end
		local outVal = NavUI.IsEnumParam(k) and (self.SelectedEnumVal or "") or (valEntry:GetValue() or "")
		applyParam(k, outVal)
	end)
	local bClear = NavUI.MakeButton(formRow, isZh and "清除该参数" or "Clear", { bg = C.dangerBg }, function()
		local k = resolveSelectedParamKey()
		if k and k ~= "" then
			applyParam(k, "")
		end
	end)
	formRow.PerformLayout = function(_, w, h)
		local gap = UI(4)
		local bw = math.floor((w - gap) / 2)
		bApply:SetPos(0, 0) bApply:SetSize(bw, h)
		bClear:SetPos(bw + gap, 0) bClear:SetSize(bw, h)
	end

	local function layoutCustomForm(w)
		local rowH = UI(30)
		local hintH = UI(26)
		local gap = UI(4)
		local y = 0
		keyBox:SetPos(0, y)
		keyBox:SetSize(w, rowH)
		y = y + rowH + gap

		if self.CustomFormMode == "enum" then
			enumBox:SetPos(0, y)
			enumBox:SetSize(w, rowH)
			y = y + rowH + gap
		elseif self.CustomFormMode == "text" then
			valEntry:SetPos(0, y)
			valEntry:SetSize(w, rowH)
			y = y + rowH + gap
			inputHintCard:SetPos(0, y)
			inputHintCard:SetSize(w, hintH)
			y = y + hintH + gap
		end

		formRow:SetPos(0, y)
		formRow:SetSize(w, rowH)
		y = y + rowH
		return y
	end

	local function refreshCustomFormHeight()
		local w = customForm:GetWide()
		local totalH = layoutCustomForm(w > 0 and w or UI(400))
		customForm:SetTall(totalH)
		local canvas = scroll.GetCanvas and scroll:GetCanvas()
		if IsValid(canvas) then canvas:InvalidateLayout(true) end
		scroll:InvalidateLayout(true)
	end

	customForm.PerformLayout = function(_, w)
		layoutCustomForm(w)
	end
	refreshCustomFormHeight()

	local function selectParamKey(selectedKey, presetVal)
		self.SelectedParamKey = selectedKey
		self.SelectedEnumVal = nil
		if not selectedKey or selectedKey == "" then
			self.CustomFormMode = "none"
			enumBox:SetVisible(false)
			valEntry:SetVisible(false)
			inputHintCard:SetVisible(false)
			refreshCustomFormHeight()
			return
		end
		local candidates = D3bot.Params and D3bot.Params.Correct and D3bot.Params.Correct[selectedKey]
		if candidates and #candidates > 0 then
			-- Enum parameter: dropdown ONLY
			self.CustomFormMode = "enum"
			valEntry:SetVisible(false)
			inputHintCard:SetVisible(false)
			enumBox:SetVisible(true)
			enumBox:Clear()
			local chosen = presetVal or candidates[1]
			for _, v in ipairs(candidates) do
				enumBox:AddChoice(NavUI.FormatParamValue(selectedKey, v), v)
			end
			self.SelectedEnumVal = chosen
			enumBox:SetValue(NavUI.FormatParamValue(selectedKey, chosen))
		else
			-- Free-input parameter: text input + high-contrast hint card ONLY
			self.CustomFormMode = "text"
			enumBox:SetVisible(false)
			valEntry:SetVisible(true)
			inputHintCard:SetVisible(true)
			local hint = NavUI.GetParamInputHint(selectedKey)
			valEntry:SetPlaceholderText(hint)
			inputHintCard._hintText = hint
			valEntry:SetValue(presetVal ~= nil and tostring(presetVal) or "")
		end
		refreshCustomFormHeight()
	end
	self.SelectParamKey = selectParamKey

	keyBox.OnSelect = function(_, _, displayText, rawKey)
		local selectedKey = rawKey or (displayText and displayText:match("^([%w_]+)")) or displayText
		selectParamKey(selectedKey, nil)
	end

	-- Custom Dark Current-Params List (with inline 1-click delete)
	NavUI.MakeSection(scroll, "当前元素已有参数（点击回填 / × 删除）")
	local paramsContainer = vgui.Create("DPanel", scroll)
	paramsContainer:Dock(TOP)
	paramsContainer:SetTall(UI(40))
	paramsContainer:DockMargin(UI(8), UI(2), UI(8), UI(10))
	paramsContainer.Paint = function() end
	self.ParamsContainer = paramsContainer
end

function INSPECTOR:RebuildParamRows(item, batchCount)
	local NavUI = getUI()
	local C = NavUI.Col
	local cont = self.ParamsContainer
	if not IsValid(cont) then return end
	cont:Clear()

	if batchCount and batchCount > 0 then
		local lbl = vgui.Create("DLabel", cont)
		lbl:Dock(TOP)
		lbl:SetTall(UI(24))
		lbl:SetFont(NavUI.Fonts.Small)
		lbl:SetTextColor(C.dim)
		lbl:SetText(string.format("批量模式：点击上方预设或表单将同步应用到 %d 个节点", batchCount))
		cont:SetTall(UI(28))
		return
	end

	if not item then
		local lbl = vgui.Create("DLabel", cont)
		lbl:Dock(TOP)
		lbl:SetTall(UI(24))
		lbl:SetFont(NavUI.Fonts.Small)
		lbl:SetTextColor(C.faint)
		lbl:SetText("对准节点或连线，或点右上「锁定准星」查看属性")
		cont:SetTall(UI(28))
		return
	end

	local keys = {}
	for k in pairs(item.Params or {}) do keys[#keys + 1] = k end
	table.sort(keys)
	if #keys == 0 then
		local lbl = vgui.Create("DLabel", cont)
		lbl:Dock(TOP)
		lbl:SetTall(UI(24))
		lbl:SetFont(NavUI.Fonts.Small)
		lbl:SetTextColor(C.faint)
		lbl:SetText("（该元素暂无自定义参数）")
		cont:SetTall(UI(28))
		return
	end

	local rowH = UI(28)
	for _, k in ipairs(keys) do
		local v = tostring(item.Params[k])
		local row = vgui.Create("DPanel", cont)
		row:Dock(TOP)
		row:SetTall(rowH)
		row:DockMargin(0, 0, 0, UI(2))
		row.Paint = function(_, w, h)
			draw.RoundedBox(3, 0, 0, w, h, C.card)
		end

		local delBtn = NavUI.MakeButton(row, "×", { bg = C.dangerBg, font = NavUI.Fonts.Small }, function()
			self.ApplyParam(k, "")
		end)
		delBtn:Dock(RIGHT)
		delBtn:SetWide(UI(24))
		delBtn:DockMargin(UI(2), UI(2), UI(2), UI(2))

		local rowText = NavUI.FormatParamRow(k, v)
		local fillBtn = vgui.Create("DButton", row)
		fillBtn:Dock(FILL)
		fillBtn:SetText("")
		fillBtn.Paint = function(selfBtn, w, h)
			if selfBtn:IsHovered() then
				draw.RoundedBox(3, 0, 0, w, h, C.cardHover)
			end
			draw.SimpleText(rowText, NavUI.Fonts.Small, UI(8), h * 0.5, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
		fillBtn.DoClick = function()
			self.KeyBox:SetValue(NavUI.FormatParamKey(k))
			if self.SelectParamKey then
				self.SelectParamKey(k, v)
			end
		end
	end
	cont:SetTall(#keys * (rowH + UI(2)) + UI(4))
end

function INSPECTOR:Think()
	local now = CurTime()
	if self.NextRefresh and now < self.NextRefresh then return end
	self.NextRefresh = now + 0.15

	local st = D3bot.NavEditorState
	local selIds = st and st.selectedIds or {}
	local mesh = D3bot.MapNavMesh
	local item = nil
	if self.LockedItemId ~= nil and mesh and mesh.ItemById then
		item = mesh.ItemById[self.LockedItemId]
		if not item then self.LockedItemId = nil end
	end
	if not item and #selIds == 0 and D3bot.GetClientCursoredItemOrNil then
		item = D3bot.GetClientCursoredItemOrNil()
	end

	self.LockBtn:SetLabelText(self.LockedItemId ~= nil and "解锁目标" or "锁定准星")

	if #selIds > 0 and self.LockedItemId == nil then
		self.TargetLabel:SetText(string.format("批量目标：%d 个已选节点", #selIds))
		if self.LastSig ~= ("batch:" .. #selIds) then
			self.LastSig = "batch:" .. #selIds
			self:RebuildParamRows(nil, #selIds)
		end
		return
	end

	if not item then
		self.TargetLabel:SetText("当前目标：无（对准元素或先多选）")
		if self.LastSig ~= "none" then
			self.LastSig = "none"
			self:RebuildParamRows(nil, 0)
		end
		return
	end

	local kindTxt = item.Type == "link" and "连线" or "节点"
	local lockTag = self.LockedItemId ~= nil and " [锁定]" or ""
	self.TargetLabel:SetText(string.format("%s #%s%s", kindTxt, tostring(item.Id), lockTag))

	local parts = { tostring(item.Id) }
	local keys = {}
	for k in pairs(item.Params or {}) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(item.Params[k]) end
	local sig = table.concat(parts, ";")
	if sig ~= self.LastSig then
		self.LastSig = sig
		self:RebuildParamRows(item, 0)
	end
end

vgui.Register("D3bot_MeshingInspector", INSPECTOR, "DPanel")

-- ============================================================================
-- Tab 3: 显示与调试 (D3bot_MeshingView)
-- ============================================================================
local VIEW = {}

local LEGEND_ITEMS = {
	{ col = Color(235, 65, 65), txt = "普通节点/连线" },
	{ col = Color(70, 240, 110), txt = "已选中元素" },
	{ col = Color(255, 165, 35), txt = "准星悬停项" },
	{ col = Color(40, 225, 245), txt = "梯子 / 连画锚点" },
	{ col = Color(185, 95, 255), txt = "跳跃 / 攀爬 / 扑击" },
	{ col = Color(75, 150, 255), txt = "强制蹲伏 / 限高" },
	{ col = Color(145, 155, 175), txt = "条件封锁 / 波次锁" },
	{ col = Color(215, 175, 55), txt = "高代价边 (Cost)" },
	{ col = Color(255, 45, 165), txt = "危险 / 黑名单边" },
	{ col = Color(50, 255, 190), txt = "FlowField 流向" },
	{ col = Color(70, 255, 235), txt = "Recast 3D 三角网格" },
	{ col = Color(40, 255, 180), txt = "实时路径: Recast 3D" },
	{ col = Color(255, 175, 40), txt = "实时路径: D3botNav" },
	{ col = Color(180, 255, 60), txt = "调试路径 (DebugPath)" },
	{ col = Color(255, 85, 85), txt = "追踪锁定目标 (Tracert)" },
	{ col = Color(255, 210, 60), txt = "追踪锁定路障 (Tracert)" },
}

function VIEW:Init()
	local NavUI = getUI()
	local C = NavUI.Col
	self.Paint = function() end

	local scroll = vgui.Create("DScrollPanel", self)
	scroll:Dock(FILL)

	NavUI.MakeSection(scroll, "基础 3D 渲染选项")
	NavUI.MakeCheckRow(scroll, "智能遮挡隐藏 (SmartDraw)", "d3bot_navmeshing_smartdraw")
	NavUI.MakeCheckRow(scroll, "工具操作预览 (PreviewTool)", "d3bot_navmeshing_previewtool")

	local sliderWrap = vgui.Create("DPanel", scroll)
	sliderWrap:Dock(TOP)
	sliderWrap:SetTall(UI(34))
	sliderWrap:DockMargin(UI(8), UI(2), UI(8), UI(4))
	sliderWrap.Paint = function(_, w, h) draw.RoundedBox(4, 0, 0, w, h, C.card) end

	local slider = vgui.Create("DNumSlider", sliderWrap)
	slider:Dock(FILL)
	slider:DockMargin(UI(8), 0, UI(6), 0)
	slider:SetText("渲染距离 (0=不限)")
	slider:SetMin(0)
	slider:SetMax(8000)
	slider:SetDecimals(0)
	slider:SetConVar("d3bot_navmeshing_drawdistance")
	slider.Label:SetFont(NavUI.Fonts.Small)
	slider.Label:SetTextColor(C.text)

	NavUI.MakeSection(scroll, "3D 浮窗标签模式 (HUD 降噪)")
	NavUI.MakeSegmented(scroll, {
		{ label = "隐藏浮窗", val = 0 },
		{ label = "仅悬停+选中", val = 1 },
		{ label = "附近全部", val = 2 },
	}, function()
		return D3bot.Convar_Navmeshing_HudMode and D3bot.Convar_Navmeshing_HudMode:GetInt() or 1
	end, function(v)
		RunConsoleCommand("d3bot_navmeshing_hudmode", tostring(v))
	end)

	NavUI.MakeSection(scroll, "Live 实时调试叠加层（按需低频下发）")
	NavUI.MakeCheckRow(scroll, "FlowField 僵尸流场箭头", "d3bot_navmeshing_showflowfield")
	NavUI.MakeCheckRow(scroll, "BlacklistedLinks 临时黑名单边", "d3bot_navmeshing_showblacklist")
	NavUI.MakeCheckRow(scroll, "ZombieDeathFactor 死亡热区", "d3bot_navmeshing_showdeathheat")

	NavUI.MakeSection(scroll, "3D 语义着色图例")
	local legendBox = vgui.Create("DPanel", scroll)
	legendBox:Dock(TOP)
	local rows = math.ceil(#LEGEND_ITEMS / 2)
	legendBox:SetTall(rows * UI(26) + UI(12))
	legendBox:DockMargin(UI(8), UI(2), UI(8), UI(10))
	legendBox.Paint = function(_, w, h)
		draw.RoundedBox(4, 0, 0, w, h, C.card)
		local colW = math.floor((w - UI(16)) / 2)
		for i, item in ipairs(LEGEND_ITEMS) do
			local ci = (i - 1) % 2
			local ri = math.floor((i - 1) / 2)
			local x = UI(8) + ci * colW
			local y = UI(8) + ri * UI(26)
			draw.RoundedBox(4, x, y + UI(5), UI(11), UI(11), item.col)
			draw.SimpleText(item.txt, NavUI.Fonts.Small, x + UI(18), y + UI(10), C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end
end

vgui.Register("D3bot_MeshingView", VIEW, "DPanel")

-- ============================================================================
-- Tab 4: 质检诊断 (D3bot_MeshingValidate)
-- ============================================================================
local VALIDATE = {}

local ISSUE_CODE_LABEL = {
	orphan = "孤立节点",
	dead_end_out = "单向死路",
	dead_end_in = "单向起点",
	island = "断联孤岛",
	degenerate_area = "退化区域",
	floating = "悬空节点",
	buried = "埋地/嵌墙",
	steep_or_long_link = "超长/陡峭边",
	invalid_param = "无效参数",
}

local TOPO_CODES = { orphan = true, dead_end_out = true, dead_end_in = true, island = true }

function VALIDATE:Init()
	local NavUI = getUI()
	local C = NavUI.Col
	self.Paint = function() end
	self.FilterMode = "all"
	self.LastReportTime = -1

	-- Top bar
	local topRow = vgui.Create("DPanel", self)
	topRow:Dock(TOP)
	topRow:SetTall(UI(28))
	topRow:DockMargin(UI(8), UI(8), UI(8), UI(4))
	topRow.Paint = function() end
	local bRun = NavUI.MakeButton(topRow, "运行质检 (Validate)", { bg = C.successBg }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("validate") end
	end)
	local bClear = NavUI.MakeButton(topRow, "清除高亮", { bg = C.card }, function()
		if D3bot.ClearNavValidateHighlights then D3bot.ClearNavValidateHighlights() end
	end)
	topRow.PerformLayout = function(_, w, h)
		local gap = UI(4)
		local w1 = math.floor((w - gap) * 0.65)
		bRun:SetPos(0, 0) bRun:SetSize(w1, h)
		bClear:SetPos(w1 + gap, 0) bClear:SetSize(w - w1 - gap, h)
	end

	local sumLbl = vgui.Create("DLabel", self)
	sumLbl:Dock(TOP)
	sumLbl:SetTall(UI(20))
	sumLbl:DockMargin(UI(8), 0, UI(8), UI(4))
	sumLbl:SetFont(NavUI.Fonts.Small)
	sumLbl:SetTextColor(C.dim)
	sumLbl:SetText("点击「运行质检」扫描当前草稿网格，点击条目即可传送定位")
	self.SummaryLabel = sumLbl

	NavUI.MakeSegmented(self, {
		{ label = "全部", val = "all" },
		{ label = "仅严重", val = "error" },
		{ label = "拓扑/孤岛", val = "topo" },
		{ label = "几何/参数", val = "geom" },
	}, function() return self.FilterMode end, function(v)
		self.FilterMode = v
		self:PopulateIssues()
	end)

	-- Bottom undoable Auto-Fix bar
	local fixHint = vgui.Create("DLabel", self)
	fixHint:Dock(BOTTOM)
	fixHint:SetTall(UI(18))
	fixHint:DockMargin(UI(8), UI(2), UI(8), UI(6))
	fixHint:SetFont(NavUI.Fonts.Small)
	fixHint:SetTextColor(C.faint)
	fixHint:SetText("提示：所有自动清理均进入 Undo 栈，随时可 Ctrl+Z 撤销")

	local fixRow2 = vgui.Create("DPanel", self)
	fixRow2:Dock(BOTTOM)
	fixRow2:SetTall(UI(26))
	fixRow2:DockMargin(UI(8), 0, UI(8), UI(2))
	fixRow2.Paint = function() end
	local fixBtns2 = {
		NavUI.MakeButton(fixRow2, "删孤立点", { bg = C.card, accentBar = C.warn }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("autofix", "orphans") end
		end),
		NavUI.MakeButton(fixRow2, "修退化区", { bg = C.card, accentBar = C.warn }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("autofix", "degenerate_areas") end
		end),
		NavUI.MakeButton(fixRow2, "清无效参", { bg = C.card, accentBar = C.warn }, function()
			if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("autofix", "invalid_params") end
		end),
	}
	fixRow2.PerformLayout = function(_, w, h)
		local gap = UI(4)
		local bw = math.floor((w - gap * 2) / 3)
		for i = 1, 3 do
			fixBtns2[i]:SetPos((i - 1) * (bw + gap), 0)
			fixBtns2[i]:SetSize(bw, h)
		end
	end

	local fixAllBtn = NavUI.MakeButton(self, "一键安全自动清理（孤立点 + 退化区 + 无效参数）", { bg = Color(118, 68, 34) }, function()
		if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("autofix", "all_safe") end
	end)
	fixAllBtn:Dock(BOTTOM)
	fixAllBtn:SetTall(UI(28))
	fixAllBtn:DockMargin(UI(8), UI(4), UI(8), UI(4))

	-- Custom dark scrollable issue cards
	local issueScroll = vgui.Create("DScrollPanel", self)
	issueScroll:Dock(FILL)
	issueScroll:DockMargin(UI(8), UI(2), UI(8), UI(4))
	self.IssueScroll = issueScroll
end

function VALIDATE:PopulateIssues()
	local NavUI = getUI()
	local C = NavUI.Col
	local rep = D3bot.NavValidateReport
	if not rep or not IsValid(self.IssueScroll) then return end

	local c = rep.counts or {}
	local truncTxt = rep.truncated and "（仅前256条）" or ""
	self.SummaryLabel:SetText(string.format("共 %d 项：严重 %d / 警告 %d / 提示 %d %s",
		c.total or 0, c.error or 0, c.warn or 0, c.info or 0, truncTxt))
	self.SummaryLabel:SetTextColor((c.error or 0) > 0 and C.danger or ((c.warn or 0) > 0 and C.warn or C.success))

	self.IssueScroll:Clear()
	local shown = 0
	for _, it in ipairs(rep.issues or {}) do
		local pass = true
		if self.FilterMode == "error" then
			pass = (it.severity == "error")
		elseif self.FilterMode == "topo" then
			pass = TOPO_CODES[it.code] == true
		elseif self.FilterMode == "geom" then
			pass = not TOPO_CODES[it.code]
		end
		if pass then
			shown = shown + 1
			local sevCol = (it.severity == "error") and C.danger or ((it.severity == "warn") and C.warn or C.accent)
			local titleTxt = (ISSUE_CODE_LABEL[it.code] or it.code) .. "  #" .. tostring(it.itemId)
			local detailTxt = tostring(it.detail or "")
			local card = vgui.Create("DButton", self.IssueScroll)
			card:Dock(TOP)
			card:SetTall(UI(46))
			card:DockMargin(0, 0, UI(4), UI(4))
			card:SetText("")
			card.Paint = function(selfBtn, w, h)
				draw.RoundedBox(4, 0, 0, w, h, selfBtn:IsHovered() and C.cardHover or C.card)
				draw.RoundedBoxEx(4, 0, 0, UI(3), h, sevCol, true, false, true, false)
				draw.SimpleText(titleTxt, NavUI.Fonts.Section, UI(10), UI(14), C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				draw.SimpleText(detailTxt, NavUI.Fonts.Small, UI(10), UI(33), C.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				if selfBtn:IsHovered() then
					draw.SimpleText("传送 →", NavUI.Fonts.Small, w - UI(8), UI(14), C.accent, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
				end
			end
			card.DoClick = function()
				if D3bot.FocusNavValidateItem then D3bot.FocusNavValidateItem(it.itemId, 8) end
				if D3bot.SendNavMeshEditorCmd then D3bot.SendNavMeshEditorCmd("goto_item", tostring(it.itemId)) end
			end
		end
	end

	if shown == 0 then
		local empty = vgui.Create("DLabel", self.IssueScroll)
		empty:Dock(TOP)
		empty:SetTall(UI(28))
		empty:SetFont(NavUI.Fonts.Body)
		empty:SetTextColor(C.success)
		empty:SetText("当前筛选条件下无问题项")
	end
end

function VALIDATE:Think()
	local rep = D3bot.NavValidateReport
	if rep and (rep.updatedAt or 0) ~= self.LastReportTime then
		self.LastReportTime = rep.updatedAt or 0
		self:PopulateIssues()
	end
end

vgui.Register("D3bot_MeshingValidate", VALIDATE, "DPanel")

-- ============================================================================
-- Tab 5: 地图参数与快捷键 (D3bot_MeshingMapParams)
-- ============================================================================
local MAPPARAMS = {}

function MAPPARAMS:Init()
	local NavUI = getUI()
	local C = NavUI.Col
	self.Paint = function() end

	local scroll = vgui.Create("DScrollPanel", self)
	scroll:Dock(FILL)

	local isZh = NavUI.IsChinese()
	NavUI.MakeSection(scroll, isZh and "地图级参数 (.params.txt)" or "Map Parameters (.params.txt)")
	self.SelectedMapKey = "BotMod"

	local mapForm = vgui.Create("DPanel", scroll)
	mapForm:Dock(TOP)
	mapForm:DockMargin(UI(8), UI(2), UI(8), UI(8))
	mapForm.Paint = function() end

	local mapKeyBox = NavUI.StyleComboBox(vgui.Create("DComboBox", mapForm))
	mapKeyBox:SetValue(NavUI.FormatMapParamKey("BotMod"))
	for _, k in ipairs{ "BotMod", "ZPP", "ZPPM", "ZPPW", "ZPM", "ZPW", "SPP", "SCA" } do
		mapKeyBox:AddChoice(NavUI.FormatMapParamKey(k), k)
	end

	local mapValEntry = NavUI.StyleTextEntry(vgui.Create("DTextEntry", mapForm))
	mapValEntry:SetPlaceholderText(NavUI.GetMapParamInputHint("BotMod"))

	local mapHintCard = vgui.Create("DPanel", mapForm)
	mapHintCard._hintText = NavUI.GetMapParamInputHint("BotMod")
	mapHintCard.Paint = function(selfCard, w, h)
		draw.RoundedBox(4, 0, 0, w, h, C.hintBg)
		draw.RoundedBoxEx(4, 0, 0, UI(3), h, C.warn, true, false, true, false)
		draw.SimpleText(selfCard._hintText or "", NavUI.Fonts.Small, UI(9), h * 0.5, C.hintText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end

	mapKeyBox.OnSelect = function(_, _, displayText, rawKey)
		local selKey = rawKey or (displayText and displayText:match("^([%w_]+)")) or "BotMod"
		self.SelectedMapKey = selKey
		local hint = NavUI.GetMapParamInputHint(selKey)
		mapValEntry:SetPlaceholderText(hint)
		mapHintCard._hintText = hint
	end

	local btnRow = vgui.Create("DPanel", mapForm)
	btnRow.Paint = function() end
	local bSet = NavUI.MakeButton(btnRow, isZh and "保存地图参数" or "Save Map Param", { bg = C.successBg }, function()
		local k = self.SelectedMapKey or "BotMod"
		if k ~= "" and D3bot.SendNavMeshEditorCmd then
			D3bot.SendNavMeshEditorCmd("set_map_param", k, mapValEntry:GetValue() or "")
		end
	end)
	local bUnset = NavUI.MakeButton(btnRow, isZh and "清除地图参数" or "Clear Map Param", { bg = C.dangerBg }, function()
		local k = self.SelectedMapKey or "BotMod"
		if k ~= "" and D3bot.SendNavMeshEditorCmd then
			D3bot.SendNavMeshEditorCmd("set_map_param", k, "")
		end
	end)
	btnRow.PerformLayout = function(_, w, h)
		local gap = UI(4)
		local bw = math.floor((w - gap) / 2)
		bSet:SetPos(0, 0) bSet:SetSize(bw, h)
		bUnset:SetPos(bw + gap, 0) bUnset:SetSize(bw, h)
	end

	local mapRowH = UI(30)
	local mapHintH = UI(26)
	local mapBtnH = UI(28)
	local mapGap = UI(4)
	mapForm:SetTall(mapRowH + mapGap + mapRowH + mapGap + mapHintH + mapGap + mapBtnH)
	mapForm.PerformLayout = function(_, w)
		local y = 0
		mapKeyBox:SetPos(0, y)
		mapKeyBox:SetSize(w, mapRowH)
		y = y + mapRowH + mapGap
		mapValEntry:SetPos(0, y)
		mapValEntry:SetSize(w, mapRowH)
		y = y + mapRowH + mapGap
		mapHintCard:SetPos(0, y)
		mapHintCard:SetSize(w, mapHintH)
		y = y + mapHintH + mapGap
		btnRow:SetPos(0, y)
		btnRow:SetSize(w, mapBtnH)
	end

	NavUI.MakeSection(scroll, "操作速查")
	local keys = {
		{ "G 键", "切换 简洁模式（文字HUD）↔ 高级模式（编辑栏）" },
		{ "R 键", "模式内切换（简洁切 1-8 工具 / 高级切标签页）" },
		{ "数字键 1-8", "直接切换 1-8 编辑工具" },
		{ "Shift + 左键", "任意模式下增减多选节点" },
		{ "右键（模式1/2）", "连画自动连线 / 一键单向边与方向翻转" },
		{ "Ctrl+Z / Y / S", "撤销 / 重做 / 保存草稿（自动备份）" },
		{ "Shift / Alt", "漫游视角下加速 / 慢速微调" },
		{ "Save vs Publish", "保存仅写盘，点「发布 Live」才热更新机器人" },
	}
	for _, pair in ipairs(keys) do
		local row = vgui.Create("DPanel", scroll)
		row:Dock(TOP)
		row:SetTall(UI(28))
		row:DockMargin(UI(8), 0, UI(8), UI(3))
		row.Paint = function(_, w, h)
			draw.RoundedBox(3, 0, 0, w, h, C.card)
			draw.SimpleText(pair[1], NavUI.Fonts.Mono, UI(8), h * 0.5, C.accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			draw.SimpleText(pair[2], NavUI.Fonts.Small, UI(136), h * 0.5, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end
end

vgui.Register("D3bot_MeshingMapParams", MAPPARAMS, "DPanel")
