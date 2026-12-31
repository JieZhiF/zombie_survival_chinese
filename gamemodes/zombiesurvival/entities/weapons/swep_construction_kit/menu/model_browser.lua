-- ============================================================================
-- swep_construction_kit/menu/model_browser.lua - SCK 增强模型浏览器（客户端）
-- 参考 gPeek (Addon Content Inspector) 的浏览与预览机制：
--   - 双来源导航：GAME models/ 目录树 + 创意工坊/本地附加组件异步懒加载树
--   - 过滤搜索与可选递归扫描（协程分批 + 取消令牌，避免大目录卡顿）
--   - DAdjustableModelPanel 交互式 3D 预览 + PositionSpawnIcon 自动构图
--   - 预览控制：动画序列播放、皮肤、身体组滑条、背景调色板、右键复制路径
-- 对外接口：ZSSCKModelBrowser.Open(wep, current, callback)
-- ============================================================================

ZSSCKModelBrowser = ZSSCKModelBrowser or {}

local cv_bg_r = CreateClientConVar("sck_mb_bg_r", "52", true, false, "SCK 模型浏览器预览背景 R", 0, 255)
local cv_bg_g = CreateClientConVar("sck_mb_bg_g", "56", true, false, "SCK 模型浏览器预览背景 G", 0, 255)
local cv_bg_b = CreateClientConVar("sck_mb_bg_b", "62", true, false, "SCK 模型浏览器预览背景 B", 0, 255)
local cv_legacy = CreateClientConVar("sck_mb_legacy_addons", "1", true, false, "SCK 模型浏览器显示 legacy addons 目录", 0, 1)

local BATCH_SIZE = 24
local BATCH_DELAY = 0.01
local MAX_RECURSIVE_MODELS = 1500

local function normalize_path(path)
	path = tostring(path or ""):gsub("\\", "/")
	path = path:gsub("^/+", "")
	path = path:gsub("/+", "/")
	return path
end

local function strip_legacy_prefix(path)
	return path:match("^addons/[^/]+/(.+)$") or path
end

local function trim_mdl_dir(path)
	path = normalize_path(path)
	if path == "" then return "models" end
	return path
end

local function play_sequence(ent, seqName)
	if not IsValid(ent) or not seqName or seqName == "" then return end
	local seq = ent:LookupSequence(seqName)
	if not seq or seq < 0 then return end
	ent:ResetSequence(seq)
	ent:ResetSequenceInfo()
	ent:SetCycle(0)
	ent:SetPlaybackRate(1)
end

local function frame_model_camera(panel)
	if not IsValid(panel) then return end
	local ent = panel:GetEntity()
	if not IsValid(ent) then return end
	local pos = ent:GetPos()
	local cam = PositionSpawnIcon(ent, pos, true)
	if cam then
		panel:SetCamPos(cam.origin)
		panel:SetFOV(cam.fov)
		panel:SetLookAng(cam.angles)
	else
		local mins, maxs = ent:GetRenderBounds()
		local center = (mins + maxs) * 0.5
		local radius = math.max((maxs - mins):Length() * 0.5, 16)
		panel:SetLookAt(center)
		panel:SetCamPos(center + Vector(radius * 2, radius * 1.4, radius * 0.9))
		panel:SetFOV(45)
	end
end

local function run_batched(owner, items, fn, token, onDone)
	local co = coroutine.create(function()
		local count = 0
		for i = 1, #items do
			if token.cancelled then return end
			fn(items[i], i)
			count = count + 1
			if count >= BATCH_SIZE then
				count = 0
				coroutine.yield()
			end
		end
	end)

	local function step()
		if not IsValid(owner) or token.cancelled then return end
		if coroutine.status(co) == "dead" then
			if onDone then onDone() end
			return
		end
		local ok, err = coroutine.resume(co)
		if not ok then
			ErrorNoHalt("[SCK ModelBrowser] 异步任务出错: " .. tostring(err) .. "\n")
			if onDone then onDone() end
			return
		end
		if coroutine.status(co) == "dead" then
			if onDone then onDone() end
			return
		end
		timer.Simple(BATCH_DELAY, step)
	end

	step()
end

local function get_legacy_addons()
	if not cv_legacy:GetBool() then return {} end
	local out = {}
	local _, dirs = file.Find("addons/*", "GAME")
	for _, dir in ipairs(dirs or {}) do
		out[#out + 1] = {
			title = "[Legacy] " .. dir,
			path = "GAME",
			dir = "addons/" .. dir,
			mounted = "legacy",
			wsid = nil,
		}
	end
	return out
end

local function build_browser(wep)
	local browser = vgui.Create("DFrame")
	browser:SetSize(math.Clamp(ScrW() * 0.72, 760, 1180), math.Clamp(ScrH() * 0.82, 540, 900))
	browser:Center()
	browser:SetDraggable(true)
	browser:SetSizable(true)
	browser:ShowCloseButton(true)
	browser:SetDeleteOnClose(false)
	browser:SetTitle("模型浏览器 / Model Browser")
	wep.modelbrowser = browser

	local state = {
		selected = "",
		currentRows = {},
		dirCache = {},
		scanToken = { cancelled = false },
		addonToken = { cancelled = false },
		lastSearchPath = "models",
		lastSearchSource = "GAME",
		lastSearchLegacy = false,
	}

	local function restore_parent()
		if IsValid(wep) and IsValid(wep.Frame) then
			wep.Frame:SetVisible(true)
			wep.Frame:MakePopup()
		end
	end

	local function cancel_scans()
		state.scanToken.cancelled = true
	end

	browser.OnClose = function()
		cancel_scans()
		restore_parent()
	end

	local oldOnRemove = browser.OnRemove
	browser.OnRemove = function(self)
		cancel_scans()
		state.addonToken.cancelled = true
		if oldOnRemove then oldOnRemove(self) end
	end

	-- 主左右分割：左侧导航（目录 / 附加组件），右侧列表 + 3D 预览
	local hdiv = vgui.Create("DHorizontalDivider", browser)
	hdiv:Dock(FILL)
	hdiv:DockMargin(4, 4, 4, 4)
	hdiv:SetLeftWidth(250)
	hdiv:SetLeftMin(180)
	hdiv:SetRightMin(360)
	hdiv:SetDividerWidth(6)

	local navSheet = vgui.Create("DPropertySheet", hdiv)
	hdiv:SetLeft(navSheet)

	-- ========================================================================
	-- 右侧区域：过滤栏 + 模型列表 + 底部预览与检查器
	-- ========================================================================
	local right = vgui.Create("DPanel", hdiv)
	right:SetDrawBackground(false)
	hdiv:SetRight(right)

	local filterBar = vgui.Create("DPanel", right)
	filterBar:SetTall(26)
	filterBar:SetDrawBackground(false)
	filterBar:Dock(TOP)
	filterBar:DockMargin(0, 0, 0, 4)

	local filterEntry = vgui.Create("DTextEntry", filterBar)
	filterEntry:Dock(FILL)
	filterEntry:SetPlaceholderText("过滤模型名称或路径（例如 rifle / props_junk / c_）...")

	local clearBtn = vgui.Create("DButton", filterBar)
	clearBtn:SetWide(48)
	clearBtn:SetText("清空")
	clearBtn:Dock(RIGHT)
	clearBtn:DockMargin(4, 0, 0, 0)

	local recursiveCheck = vgui.Create("DCheckBoxLabel", filterBar)
	recursiveCheck:SetText("包含子目录")
	recursiveCheck:SetValue(0)
	recursiveCheck:SizeToContents()
	recursiveCheck:Dock(RIGHT)
	recursiveCheck:DockMargin(8, 5, 4, 0)
	recursiveCheck:SetTooltip("扫描所选目录或附加组件下的所有子目录 .mdl（上限 " .. MAX_RECURSIVE_MODELS .. " 个）")

	local statusLabel = vgui.Create("DLabel", right)
	statusLabel:SetTall(18)
	statusLabel:SetText("选择左侧目录或附加组件以浏览模型")
	statusLabel:SetTextColor(Color(232, 236, 244))
	statusLabel:Dock(TOP)
	statusLabel:DockMargin(2, 0, 2, 4)

	-- 列表与底部预览使用垂直分割，方便调节大小
	local vdiv = vgui.Create("DVerticalDivider", right)
	vdiv:Dock(FILL)
	vdiv:SetTopHeight(260)
	vdiv:SetTopMin(120)
	vdiv:SetBottomMin(240)
	vdiv:SetDividerHeight(6)

	local modlist = vgui.Create("DListView", vdiv)
	modlist:SetMultiSelect(false)
	modlist:AddColumn("模型名"):SetFixedWidth(210)
	modlist:AddColumn("完整路径")
	vdiv:SetTop(modlist)
	wep.modelbrowser_list = modlist

	-- 底部预览区：左侧交互式 3D 视口 + 调色板，右侧序列/皮肤/身体组与操作按钮
	local bottom = vgui.Create("DPanel", vdiv)
	bottom:SetDrawBackground(false)
	vdiv:SetBottom(bottom)

	local viewerWrap = vgui.Create("DPanel", bottom)
	viewerWrap:SetWide(310)
	viewerWrap:Dock(LEFT)
	viewerWrap:DockMargin(0, 0, 6, 0)
	viewerWrap.Paint = function(_, w, h)
		surface.SetDrawColor(cv_bg_r:GetInt(), cv_bg_g:GetInt(), cv_bg_b:GetInt(), 255)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(30, 32, 36, 255)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end

	local palette = vgui.Create("DColorPalette", viewerWrap)
	palette:SetTall(28)
	palette:Dock(TOP)
	palette:DockMargin(4, 4, 4, 0)
	palette:SetButtonSize(14)
	palette:SetConVarR("sck_mb_bg_r")
	palette:SetConVarG("sck_mb_bg_g")
	palette:SetConVarB("sck_mb_bg_b")

	local modview = vgui.Create("DAdjustableModelPanel", viewerWrap)
	modview:Dock(FILL)
	modview:SetModel("")
	modview.LayoutEntity = function() end
	modview.Paint = function(self, w, h)
		self.BaseClass.Paint(self, w, h)
		local ent = self:GetEntity()
		if IsValid(ent) then
			ent:FrameAdvance()
		end
	end

	local inspector = vgui.Create("DPanel", bottom)
	inspector:SetDrawBackground(false)
	inspector:Dock(FILL)

	local pathLabel = vgui.Create("DLabel", inspector)
	pathLabel:SetText("")
	pathLabel:SetWrap(true)
	pathLabel:SetTall(32)
	pathLabel:SetTextColor(Color(246, 248, 252))
	pathLabel:Dock(TOP)
	pathLabel:DockMargin(0, 0, 0, 2)

	local infoLabel = vgui.Create("DLabel", inspector)
	infoLabel:SetText("左键拖拽旋转，滚轮缩放，WASD 移动视角")
	infoLabel:SetTall(18)
	infoLabel:SetTextColor(Color(210, 216, 226))
	infoLabel:Dock(TOP)
	infoLabel:DockMargin(0, 0, 0, 4)

	local ctrlScroll = vgui.Create("DScrollPanel", inspector)
	ctrlScroll:Dock(FILL)
	ctrlScroll:DockMargin(0, 0, 0, 6)

	local ctrlBody = vgui.Create("DPanel", ctrlScroll)
	ctrlBody:SetDrawBackground(false)
	ctrlBody:Dock(TOP)
	ctrlBody:DockPadding(2, 2, 6, 2)
	ctrlBody.PerformLayout = function(self)
		self:SizeToChildren(false, true)
	end

	local btnBar = vgui.Create("DPanel", inspector)
	btnBar:SetTall(28)
	btnBar:SetDrawBackground(false)
	btnBar:Dock(BOTTOM)

	local chooseBtn = vgui.Create("DButton", btnBar)
	chooseBtn:SetText("选择此模型")
	chooseBtn:SetWide(110)
	chooseBtn:Dock(LEFT)

	local resetCamBtn = vgui.Create("DButton", btnBar)
	resetCamBtn:SetText("复位视角")
	resetCamBtn:SetWide(80)
	resetCamBtn:Dock(LEFT)
	resetCamBtn:DockMargin(6, 0, 0, 0)

	local copyPathBtn = vgui.Create("DButton", btnBar)
	copyPathBtn:SetText("复制路径")
	copyPathBtn:SetWide(80)
	copyPathBtn:Dock(LEFT)
	copyPathBtn:DockMargin(6, 0, 0, 0)

	local cancelBtn = vgui.Create("DButton", btnBar)
	cancelBtn:SetText("取消")
	cancelBtn:SetWide(72)
	cancelBtn:Dock(RIGHT)

	local function build_model_controls(path)
		ctrlBody:Clear()

		local ent = modview:GetEntity()
		if not IsValid(ent) then
			infoLabel:SetText("无法加载模型预览")
			return
		end

		local seqs = ent:GetSequenceList() or {}
		local info = util.GetModelInfo(path)
		local skinCount = (info and info.SkinCount) or ent:SkinCount() or 1
		local bgCount = ent:GetNumBodyGroups() or 0

		infoLabel:SetText(string.format("序列 %d  |  皮肤 %d  |  身体组 %d", #seqs, skinCount, bgCount))

		if #seqs > 0 then
			local seqLabel = vgui.Create("DLabel", ctrlBody)
			seqLabel:SetText("动画序列:")
			seqLabel:SetTall(16)
			seqLabel:Dock(TOP)

			local seqBox = vgui.Create("DComboBox", ctrlBody)
			seqBox:SetTall(22)
			seqBox:SetValue("选择动画序列...")
			seqBox:Dock(TOP)
			seqBox:DockMargin(0, 2, 0, 6)
			for _, name in ipairs(seqs) do
				seqBox:AddChoice(name)
			end
			seqBox.OnSelect = function(_, _, val)
				play_sequence(modview:GetEntity(), val)
			end
		end

		if skinCount > 1 then
			local skinSlider = vgui.Create("DNumSlider", ctrlBody)
			skinSlider:SetText("皮肤 (Skin)")
			skinSlider:SetMin(0)
			skinSlider:SetMax(skinCount - 1)
			skinSlider:SetDecimals(0)
			skinSlider:SetValue(0)
			skinSlider:SetTall(24)
			skinSlider:Dock(TOP)
			skinSlider:DockMargin(0, 0, 0, 4)
			skinSlider.OnValueChanged = function(_, val)
				local e = modview:GetEntity()
				if IsValid(e) then
					e:SetSkin(math.Round(val))
				end
			end
		end

		for i = 0, bgCount - 1 do
			local count = ent:GetBodygroupCount(i) or 0
			if count > 1 then
				local bgSlider = vgui.Create("DNumSlider", ctrlBody)
				bgSlider:SetText(ent:GetBodygroupName(i) or ("Bodygroup " .. i))
				bgSlider:SetMin(0)
				bgSlider:SetMax(count - 1)
				bgSlider:SetDecimals(0)
				bgSlider:SetValue(0)
				bgSlider:SetTall(24)
				bgSlider:Dock(TOP)
				bgSlider:DockMargin(0, 0, 0, 4)
				local bgIdx = i
				bgSlider.OnValueChanged = function(_, val)
					local e = modview:GetEntity()
					if IsValid(e) then
						e:SetBodygroup(bgIdx, math.Round(val))
					end
				end
			end
		end

		ctrlBody:InvalidateLayout(true)
		if SCKApplyUIStyle then SCKApplyUIStyle(ctrlBody) end
	end

	local function preview_model(path)
		path = normalize_path(path)
		state.selected = path
		pathLabel:SetText(path ~= "" and path or "(未选择模型)")
		if path == "" then
			modview:SetModel("")
			ctrlBody:Clear()
			infoLabel:SetText("左键拖拽旋转，滚轮缩放，WASD 移动视角")
			return
		end

		modview:SetModel(path)
		frame_model_camera(modview)
		build_model_controls(path)
	end

	local function confirm_model(path)
		local picked = normalize_path(path or state.selected)
		if picked == "" then return end
		if wep.browser_callback then
			pcall(wep.browser_callback, picked)
		end
		browser:Close()
	end

	chooseBtn.DoClick = function()
		confirm_model(state.selected)
	end

	resetCamBtn.DoClick = function()
		frame_model_camera(modview)
	end

	copyPathBtn.DoClick = function()
		if state.selected ~= "" then
			SetClipboardText(state.selected)
			statusLabel:SetText("已复制路径: " .. state.selected)
		end
	end

	cancelBtn.DoClick = function()
		browser:Close()
	end

	modlist.OnRowSelected = function(_, lineIndex, override)
		if type(override) == "string" then
			preview_model(override)
			return
		end
		local line = modlist:GetLine(lineIndex)
		if IsValid(line) then
			preview_model(line:GetValue(2))
		end
	end

	modlist.DoDoubleClick = function(_, lineIndex)
		local line = modlist:GetLine(lineIndex)
		if IsValid(line) then
			confirm_model(line:GetValue(2))
		end
	end

	modlist.OnRowRightClick = function(_, lineIndex)
		local line = modlist:GetLine(lineIndex)
		if not IsValid(line) then return end
		local path = line:GetValue(2)
		preview_model(path)

		local menu = DermaMenu()
		menu:AddOption("选择此模型", function()
			confirm_model(path)
		end):SetIcon("icon16/accept.png")
		menu:AddOption("复制模型路径", function()
			SetClipboardText(path)
			statusLabel:SetText("已复制路径: " .. path)
		end):SetIcon("icon16/page_copy.png")
		menu:AddOption("复位预览视角", function()
			frame_model_camera(modview)
		end):SetIcon("icon16/camera.png")
		menu:Open()
	end

	local function apply_filter()
		modlist:Clear()
		local needle = string.lower(string.Trim(filterEntry:GetValue() or ""))
		local shown = 0
		for _, row in ipairs(state.currentRows) do
			if needle == "" or string.find(row.lower, needle, 1, true) then
				modlist:AddLine(row.name, row.path)
				shown = shown + 1
			end
		end
		if needle ~= "" then
			statusLabel:SetText(string.format("显示 %d / %d 个模型（过滤: %s）", shown, #state.currentRows, needle))
		else
			statusLabel:SetText(string.format("共 %d 个模型（%s）", shown, state.lastSearchPath))
		end
	end

	filterEntry.OnChange = function()
		apply_filter()
	end

	filterEntry.OnEnter = function()
		apply_filter()
	end

	clearBtn.DoClick = function()
		filterEntry:SetText("")
		apply_filter()
	end

	local function collect_models(source, dir, isLegacy, recursive, onDone)
		cancel_scans()
		local token = { cancelled = false }
		state.scanToken = token
		state.lastSearchPath = dir
		state.lastSearchSource = source
		state.lastSearchLegacy = isLegacy
		state.currentRows = {}
		modlist:Clear()

		local cacheKey = source .. "|" .. dir .. "|" .. (recursive and "R" or "F")
		if state.dirCache[cacheKey] then
			state.currentRows = state.dirCache[cacheKey]
			apply_filter()
			if onDone then onDone() end
			return
		end

		local rows = {}
		local queue = { dir }
		local visited = {}

		local function to_game_path(full)
			if isLegacy then
				return strip_legacy_prefix(normalize_path(full))
			end
			return normalize_path(full)
		end

		local function step()
			if not IsValid(browser) or token.cancelled then return end
			local processed = 0
			while #queue > 0 and processed < 4 and #rows < MAX_RECURSIVE_MODELS do
				local cur = table.remove(queue, 1)
				if not visited[cur] then
					visited[cur] = true
					processed = processed + 1
					local files, dirs = file.Find(cur .. "/*", source)
					table.sort(files or {})
					for _, f in ipairs(files or {}) do
						if string.EndsWith(string.lower(f), ".mdl") then
							local full = to_game_path(cur .. "/" .. f)
							rows[#rows + 1] = {
								name = f,
								path = full,
								lower = string.lower(full),
							}
							if #rows >= MAX_RECURSIVE_MODELS then break end
						end
					end
					if recursive then
						table.sort(dirs or {})
						for _, d in ipairs(dirs or {}) do
							queue[#queue + 1] = cur .. "/" .. d
						end
					end
				end
			end

			statusLabel:SetText(string.format("正在扫描 %s ... 已找到 %d 个模型", dir, #rows))
			if #queue > 0 and #rows < MAX_RECURSIVE_MODELS then
				timer.Simple(BATCH_DELAY, step)
				return
			end

			table.sort(rows, function(a, b) return a.lower < b.lower end)
			state.dirCache[cacheKey] = rows
			state.currentRows = rows
			apply_filter()
			if #rows >= MAX_RECURSIVE_MODELS then
				statusLabel:SetText(string.format("共 %d 个模型（已达扫描上限 %d，请缩小目录）", #rows, MAX_RECURSIVE_MODELS))
			end
			if onDone then onDone() end
		end

		step()
	end

	recursiveCheck.OnChange = function()
		if state.lastSearchPath and state.lastSearchPath ~= "" then
			collect_models(state.lastSearchSource, state.lastSearchPath, state.lastSearchLegacy, recursiveCheck:GetChecked())
		end
	end

	-- ========================================================================
	-- 左侧 Tab 1：GAME models/ 目录树
	-- ========================================================================
	local dirPanel = vgui.Create("DPanel", navSheet)
	dirPanel:SetDrawBackground(false)
	navSheet:AddSheet("目录", dirPanel, "icon16/folder.png")

	local dirTree = vgui.Create("DTree", dirPanel)
	dirTree:Dock(FILL)

	local function add_dir_node(parent, source, dirPath, label, isLegacy)
		local node = parent:AddNode(label, "icon16/folder.png")
		node.Loaded = false
		node.DoClick = function(self)
			if not self.Loaded then
				self.Loaded = true
				local _, subdirs = file.Find(dirPath .. "/*", source)
				table.sort(subdirs or {})
				for _, d in ipairs(subdirs or {}) do
					add_dir_node(self, source, dirPath .. "/" .. d, d, isLegacy)
				end
			end
			collect_models(source, dirPath, isLegacy, recursiveCheck:GetChecked())
		end
		node.DoRightClick = function()
			local menu = DermaMenu()
			menu:AddOption("递归扫描此目录", function()
				recursiveCheck:SetValue(1)
				collect_models(source, dirPath, isLegacy, true)
			end):SetIcon("icon16/magnifier.png")
			menu:AddOption("复制目录路径", function()
				SetClipboardText(isLegacy and strip_legacy_prefix(dirPath) or dirPath)
			end):SetIcon("icon16/page_copy.png")
			menu:Open()
		end
		return node
	end

	local rootNode = add_dir_node(dirTree, "GAME", "models", "models", false)
	rootNode:DoClick()
	rootNode:SetExpanded(true)

	-- ========================================================================
	-- 左侧 Tab 2：附加组件浏览（参考 gPeek，支持搜索与异步懒加载）
	-- ========================================================================
	local addonPanel = vgui.Create("DPanel", navSheet)
	addonPanel:SetDrawBackground(false)
	navSheet:AddSheet("附加组件", addonPanel, "icon16/bricks.png")

	local addonSearch = vgui.Create("DTextEntry", addonPanel)
	addonSearch:Dock(TOP)
	addonSearch:DockMargin(0, 0, 0, 4)
	addonSearch:SetPlaceholderText("搜索附加组件...")

	local addonLegacy = vgui.Create("DCheckBoxLabel", addonPanel)
	addonLegacy:Dock(TOP)
	addonLegacy:DockMargin(2, 0, 2, 4)
	addonLegacy:SetText("显示 legacy addons 目录")
	addonLegacy:SetConVar("sck_mb_legacy_addons")

	local addonTree = vgui.Create("DTree", addonPanel)
	addonTree:Dock(FILL)

	local function load_addons(term)
		state.addonToken.cancelled = true
		local token = { cancelled = false }
		state.addonToken = token
		addonTree:Clear()

		local needle = string.lower(string.Trim(term or ""))
		local list = {}
		for _, a in ipairs(engine.GetAddons() or {}) do
			if a.mounted then
				list[#list + 1] = {
					title = a.title or tostring(a.wsid or "addon"),
					path = a.title or "GAME",
					dir = "models",
					mounted = a.mounted,
					wsid = a.wsid,
					isLegacy = false,
				}
			end
		end
		for _, a in ipairs(get_legacy_addons()) do
			a.dir = a.dir .. "/models"
			a.isLegacy = true
			list[#list + 1] = a
		end

		table.sort(list, function(a, b)
			return string.lower(a.title) < string.lower(b.title)
		end)

		local filtered = {}
		for _, a in ipairs(list) do
			if needle == "" or string.find(string.lower(a.title), needle, 1, true) then
				filtered[#filtered + 1] = a
			end
		end

		run_batched(browser, filtered, function(a)
			local icon = a.isLegacy and "icon16/folder_link.png" or "icon16/plugin.png"
			local node = addonTree:AddNode(a.title, icon)
			node.Loaded = false
			node.DoClick = function(self)
				if not self.Loaded then
					self.Loaded = true
					local _, subdirs = file.Find(a.dir .. "/*", a.path)
					table.sort(subdirs or {})
					for _, d in ipairs(subdirs or {}) do
						add_dir_node(self, a.path, a.dir .. "/" .. d, d, a.isLegacy)
					end
				end
				collect_models(a.path, a.dir, a.isLegacy, recursiveCheck:GetChecked())
			end
			node.DoRightClick = function()
				local menu = DermaMenu()
				if a.wsid then
					menu:AddOption("在创意工坊查看", function()
						steamworks.ViewFile(tostring(a.wsid))
					end):SetIcon("icon16/link_go.png")
				end
				menu:AddOption("递归扫描全部模型", function()
					recursiveCheck:SetValue(1)
					collect_models(a.path, a.dir, a.isLegacy, true)
				end):SetIcon("icon16/magnifier.png")
				menu:AddOption("复制附加组件标题", function()
					SetClipboardText(a.title)
				end):SetIcon("icon16/page_copy.png")
				menu:Open()
			end
		end, token)
	end

	addonSearch.OnChange = function(self)
		load_addons(self:GetValue())
	end
	addonLegacy.OnChange = function()
		timer.Simple(0, function()
			if IsValid(browser) then
				load_addons(addonSearch:GetValue())
			end
		end)
	end

	load_addons("")

	browser.PreviewModel = preview_model
	browser.SetSelected = preview_model

	return browser
end

function ZSSCKModelBrowser.Open(wep, current, callback)
	if not IsValid(wep) then return end
	wep.browser_callback = callback
	if IsValid(wep.Frame) then
		wep.Frame:SetVisible(false)
	end

	local browser = wep.modelbrowser
	if not IsValid(browser) then
		browser = build_browser(wep)
	end

	browser:SetVisible(true)
	browser:MakePopup()
	if SCKApplyUIStyle then SCKApplyUIStyle(browser) end
	if browser.PreviewModel then
		browser.PreviewModel(current or "")
	end
end
