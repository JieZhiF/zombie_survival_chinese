
-- ============================================================================
-- swep_construction_kit/menu/tool.lua - SCK 工具面板（客户端）
-- 负责：元素数量统计、动画序列预览、配置保存/加载、生成 SCK 代码文本
-- ============================================================================
-- 获取当前持有的 SCK 武器与其工具面板
local wep = GetSCKSWEP( LocalPlayer() )
local ptool = wep.ptool

local panim = SimplePanel(ptool)
	-- ***** Animations *****
	-- 动画预览区：序列列表与播放速度

	-- 第一人称元素数量标签（实时刷新）
	local vcount = vgui.Create("DLabel", panim)
	vcount:SetText("VElement 数量:")
	vcount:SizeToContents()
	vcount:Dock(TOP)

	-- 第三人称元素数量标签（实时刷新）
	local wcount = vgui.Create("DLabel", panim)
	wcount:SetText("WElement 数量:")
	wcount:SizeToContents()
	wcount:Dock(TOP)

	vcount.Think = function(s)
		local t = wep.v_models

		if not t then return end

		local num = table.Count(t)

		if num == s.Count then return end
		s.Count = num

		s:SetText("VElement 数量: "..num)
		s:SizeToContents()
		panim:SizeToChildren(false, true)
	end

	wcount.Think = function(s)
		local t = wep.w_models

		if not t then return end

		local num = table.Count(t)

		if num == s.Count then return end
		s.Count = num

		s:SetText("WElement 数量: "..num)
		s:SizeToContents()
		panim:SizeToChildren(false, true)
	end

	local alabel = vgui.Create( "DLabel", panim )
		alabel:SetTall( 18 )
		alabel:SetText( "播放动画序列:" )
	alabel:Dock( TOP )

	-- 播放序列列表（第一人称动画）
	local agrid = vgui.Create( "DListView", panim )
		agrid:AddColumn("序列")
		agrid:AddColumn("序列 ID")
		agrid:AddColumn("动作枚举 (ACT)")
		agrid:SetTall(240)

		function agrid:OnRowSelected(idx, pnl)
			pnl:PlaySequence()
		end

		agrid.UpdateList = function( self )

			local vm = wep:GetOwner():GetViewModel()

			for k, seq in SortedPairs( vm:GetSequenceList() ) do

				local abtn = self:AddLine(seq, k, vm:GetSequenceActivityName(k))
				abtn.PlaySequence = function()
					local vm = wep:GetOwner():GetViewModel()

					vm:ResetSequenceInfo()
					vm:SetCycle(0)

					local s = vm:LookupSequence( seq )
					if s then
						if game.SinglePlayer() then
							vm:SendViewModelMatchingSequence( s )
						else
							RunConsoleCommand( "swepck_playanimation", s, ptool.AnimationPlaybackRate or 1 )
						end
					end

					vm:SetPlaybackRate( ptool.AnimationPlaybackRate or 1 )

					vm.PlayAnimation = CurTime() + vm:SequenceDuration()

					if string.find( seq, "fire" ) or string.find( seq, "shoot" ) or string.find( seq, "slash" ) or string.find( seq, "hit" ) or string.find( seq, "miss" ) or string.find( seq, "attack" ) or string.find( seq, "fists_" ) then
						LocalPlayer():SetAnimation( PLAYER_ATTACK1 )
					end

					if string.find( seq, "reload" ) then
						LocalPlayer():SetAnimation( PLAYER_RELOAD )
					end
				end
			end

			self:SetTall(240)
		end
	agrid:DockMargin(0,5,0,0)
	agrid:Dock(TOP)

	-- 序列播放速度滑条
	local aplayback = vgui.Create( "DNumSlider", panim )
		aplayback:SetText( "动画播放速率" )
		aplayback:SetMinMax( -1, 5 )
		aplayback:SetDecimals( 1 )
		aplayback.Wang.ConVarChanged = function( p, value ) ptool.AnimationPlaybackRate = tonumber(value) end
		aplayback:SetValue( 1 )
		aplayback:SetTall( 25 )
	aplayback:Dock( TOP )

panim:SizeToChildren(false, true)
panim:DockPadding(0,5,0,5)
panim:Dock( TOP )
panim.PerformLayout = function(s) s:SizeToChildren(false, true) end

agrid.Think = function( self )
	if wep:GetOwner():GetViewModel() and ptool.LastViewModel ~= wep:GetOwner():GetViewModel():GetModel() and agrid then

		ptool.LastViewModel = wep:GetOwner():GetViewModel():GetModel()

		self:Clear()

		self:UpdateList()
		panim:SizeToChildren(false, true)
	end
end

local psettings = SimplePanel(ptool)

	-- ***** Settings saving / loading *****
	-- 设置保存/加载区：文件浏览器、另存为与加载
	-- 显示临时提示通知
	local function CreateSettingsNote( text )
		local notiflabel = vgui.Create( "DLabel", psettings )
			notiflabel:SetTall( 20 )
			notiflabel:SetText( text )
			notiflabel:SizeToContentsX()

		local notif = vgui.Create( "DNotify" , psettings )
			notif:SetPos( 150, 5 ) -- just hack it in
			notif:SetSize( notiflabel:GetWide(), 20 )
			notif:SetLife( 5 )
		notif:AddItem(notiflabel)

	end
	
	-- 打开/收起设计文件浏览器
	local function CreateDesignBrowser( parent, field )
		
		if parent.SCKBrowser and parent.SCKBrowser:IsValid() then
			parent.SCKBrowser:Remove()
			parent.SCKBrowser = nil
			parent:SetTall( 24 )
			return
		end
		
		if not file.Exists( "swep_construction_kit", "DATA" ) then
			file.CreateDir( "swep_construction_kit" )
		end
		
		local br = vgui.Create( "DFileBrowser", parent )
			br:SetTall( 150 )
			br:Dock( BOTTOM )
			br:DockMargin(5,0,0,0)

			br:SetPath( "DATA" )
			br:SetFileTypes( "*.txt" )
			br:SetBaseFolder( "swep_construction_kit" )
			br:SetOpen( true )
			br:SetCurrentFolder( "swep_construction_kit" )

			function br:OnSelect( path, pnl )
				if field then
					local autosave = string.find( path, "autosaves/" ) and "autosaves/" or ""
					field:SetText( autosave..string.StripExtension( pnl:GetValue( 1 ) ) )
				end	
			end
			
		parent.SCKBrowser = br
		parent:SetTall( 180 )
		
	end

	local selabel = vgui.Create( "DLabel", psettings )
		selabel:SetTall( 20 )
		selabel:SetText( "配置存档:" )
	selabel:Dock(TOP)

	-- 文件名非法字符替换（防止路径注入）
	local badsymbols = {"/", "\\", "?", ":", "*", "\"", "|", "<", ">"}
	local function sanitize_filename(text)
		for _, symb in ipairs(badsymbols) do
			text = string.Replace(text, symb, "_")
		end

		return text
	end

	-- 保存配置行：文件名输入 + 浏览 + 另存为按钮
	local psave = SimplePanel(psettings)
		
		psave:SetTall( 24 )

		local satext = vgui.Create( "DTextEntry", psave )
			satext:SetTall( 20 )
			satext:SetMultiline(false)
			if (wep.save_data._savename) then
				satext:SetText( wep.save_data._savename )
			else
				satext:SetText( "savename" )
			end
		satext:DockMargin(5,0,0,0)
		satext:Dock(FILL)
		
		local sbrowsebtn = vgui.Create( "DButton", psave )
			sbrowsebtn:SetTall( 16 )
			sbrowsebtn:SetText( "..." )
			
		sbrowsebtn:Dock( RIGHT )
		
		sbrowsebtn.DoClick = function()
			CreateDesignBrowser( psave, satext )
		end

		local sabtn = vgui.Create( "DButton", psave )
			sabtn:SetTall( 16 )
			sabtn:SetText( "另存为:" )

			sabtn.DoClick = function()
				local fn = GetDesiredFilename(satext)

				local filename = "swep_construction_kit/"..fn..".txt"
				if file.Exists(filename, "DATA") then
					Derma_Query("文件已存在，是否覆盖？", "警告", "覆盖", function() SaveAsSCKFile(nil, wep, satext, true)  end, "自动重命名", function() SaveAsSCKFile(nil, wep, satext)  end)
				else
					SaveAsSCKFile(nil, wep, satext)
				end
			end

		sabtn:Dock(LEFT)

	psave:DockMargin(0,5,0,5)
	psave:Dock(TOP)

	-- 加载配置行：文件名输入 + 浏览 + 加载按钮（GLON 解码）
	local pload = SimplePanel(psettings)

		pload:SetTall( 24 )
	
		local lftext = vgui.Create( "DTextEntry", pload )
			lftext:SetTall( 20 )
			lftext:SetMultiline(false)
			lftext:SetText( "loadname" )

		lftext:DockMargin(5,0,0,0)
		lftext:Dock(FILL)
		
		local browsebtn = vgui.Create( "DButton", pload )
			browsebtn:SetTall( 16 )
			browsebtn:SetText( "..." )
			
		browsebtn:Dock( RIGHT )
		
		browsebtn.DoClick = function()
			CreateDesignBrowser( pload, lftext )
		end
			

		local lfbtn = vgui.Create( "DButton", pload )
			lfbtn:SetTall( 16 )
			lfbtn:SetText( "加载文件:" )
			lfbtn.DoClick = function()
			local text = string.Trim(lftext:GetValue())
			if (text == "") then return end
				local filename = "swep_construction_kit/"..text..".txt"

				if (not file.Exists(filename, "DATA")) then
					CreateSettingsNote( "文件不存在！" )
					return
				end

				local glondata = file.Read(filename)
				local succ, new_preset = pcall(glon.decode, glondata)
				if (not succ or not new_preset) then LocalPlayer():ChatPrint("加载配置失败！") return end

				new_preset._savename = text

				wep:CleanMenu()
				wep:OpenMenu( new_preset )
				LocalPlayer():ChatPrint("已加载文件 \""..text.."\"!")
			end
		lfbtn:Dock(LEFT)

	pload:Dock(TOP)

--psettings:SetTall(selabel:GetTall() + lftext:GetTall() + satext:GetTall() + pload:GetTall())
psettings:SetTall(selabel:GetTall() + psave:GetTall() + pload:GetTall() + 24)

psettings.Think = function( self )
	self.NextCheck = self.NextCheck or 0
	if self.NextCheck > CurTime() then return end
	
	if selabel and psave and pload then
		--self:SetTall(selabel:GetTall() + lftext:GetTall() + satext:GetTall() + pload:GetTall())
		self:SetTall(selabel:GetTall() + psave:GetTall() + pload:GetTall() + 24)
	end
	
	self.NextCheck = CurTime() + 0.1
end

psettings:DockPadding(0,5,0,5)
psettings:Dock(TOP)

-- ***** 导入武器文件（复用 ZSSCKStudio 基础层）*****
local pimport = vgui.Create("DCollapsibleCategory", ptool)
pimport:SetLabel("导入武器文件（weapon_zs_* / 第三方 SWEP）")
pimport:SetExpanded(true)
pimport:DockMargin(0, 5, 0, 5)
pimport:Dock(TOP)

local impBody = vgui.Create("DPanel", pimport)
impBody:SetDrawBackground(false)
impBody:DockPadding(4, 4, 4, 6)
impBody.PerformLayout = function(self)
	self:SizeToChildren(false, true)
end
pimport:SetContents(impBody)

local impStatus = vgui.Create("DLabel", impBody)
impStatus:SetText("双击或点按钮导入；右键可选择替换/合并导入。")
impStatus:SetWrap(true)
impStatus:SetTall(28)
impStatus:SetTextColor(Color(215, 225, 235))
impStatus:Dock(TOP)
impStatus:DockMargin(0, 0, 0, 4)

local impSearchRow = vgui.Create("DPanel", impBody)
impSearchRow:SetDrawBackground(false)
impSearchRow:SetTall(24)
impSearchRow:Dock(TOP)
impSearchRow:DockMargin(0, 0, 0, 4)

local impFilter = vgui.Create("DTextEntry", impSearchRow)
impFilter:SetPlaceholderText("过滤武器类名或文件，如 weapon_zs_m4...")
impFilter:Dock(FILL)

local impRefresh = vgui.Create("DButton", impSearchRow)
impRefresh:SetText("刷新")
impRefresh:SetWide(54)
impRefresh:Dock(RIGHT)
impRefresh:DockMargin(4, 0, 0, 0)

local impList = vgui.Create("DListView", impBody)
impList:SetMultiSelect(false)
impList:SetTall(180)
impList:AddColumn("武器类名 / 文件")
impList:AddColumn("来源"):SetFixedWidth(70)
impList:Dock(TOP)
impList:DockMargin(0, 0, 0, 4)

local impBtnRow = vgui.Create("DPanel", impBody)
impBtnRow:SetDrawBackground(false)
impBtnRow:SetTall(26)
impBtnRow:Dock(TOP)

local impReplaceBtn = vgui.Create("DButton", impBtnRow)
impReplaceBtn:SetText("替换导入")
impReplaceBtn:Dock(LEFT)
impReplaceBtn:SetWide(140)

local impMergeBtn = vgui.Create("DButton", impBtnRow)
impMergeBtn:SetText("合并导入")
impMergeBtn:Dock(FILL)
impMergeBtn:DockMargin(6, 0, 0, 0)

impBtnRow.PerformLayout = function(self, w)
	impReplaceBtn:SetWide(math.floor((w - 6) * 0.5))
end

local impRows = {}

local function fmt_val(v)
	local t = type(v)
	if t == "Vector" then
		return string.format("V(%.4f,%.4f,%.4f)", v.x or 0, v.y or 0, v.z or 0)
	elseif t == "Angle" then
		return string.format("A(%.4f,%.4f,%.4f)", v.p or 0, v.y or 0, v.r or 0)
	elseif t == "table" then
		if v.r ~= nil and v.g ~= nil and v.b ~= nil then
			return string.format("C(%d,%d,%d,%d)", tonumber(v.r) or 255, tonumber(v.g) or 255, tonumber(v.b) or 255, tonumber(v.a) or 255)
		end
		local keys = {}
		for k in pairs(v) do keys[#keys + 1] = tostring(k) end
		table.sort(keys)
		local parts = {}
		for _, k in ipairs(keys) do
			local rv = v[k]
			if rv == nil then rv = v[tonumber(k) or k] end
			parts[#parts + 1] = k .. "=" .. fmt_val(rv)
		end
		return "{" .. table.concat(parts, ";") .. "}"
	end
	return tostring(v)
end

local function weapon_visual_sig(sw)
	if not sw then return "" end
	local fields = {
		"ViewModel", "WorldModel", "ShowViewModel", "ShowWorldModel", "WElementsFromView",
	}
	local parts = {}
	for _, f in ipairs(fields) do
		parts[#parts + 1] = f .. "=" .. fmt_val(sw[f])
	end
	for _, tblKey in ipairs({ "VElements", "WElements", "ViewModelBoneMods" }) do
		local tbl = sw[tblKey]
		if type(tbl) == "table" then
			local keys = {}
			for k in pairs(tbl) do keys[#keys + 1] = tostring(k) end
			table.sort(keys)
			local items = {}
			for _, k in ipairs(keys) do
				local el = tbl[k]
				if type(el) == "table" then
					items[#items + 1] = k .. ":" .. table.concat({
						fmt_val(el.type), fmt_val(el.model), fmt_val(el.bone), fmt_val(el.rel),
						fmt_val(el.pos), fmt_val(el.angle), fmt_val(el.size), fmt_val(el.scale),
						fmt_val(el.color), fmt_val(el.material), fmt_val(el.skin), fmt_val(el.bodygroup),
					}, ",")
				end
			end
			parts[#parts + 1] = tblKey .. "=[" .. table.concat(items, "|") .. "]"
		else
			parts[#parts + 1] = tblKey .. "=nil"
		end
	end
	return table.concat(parts, "\n")
end

local function scan_import_weapons()
	local rows = {}
	local seen = {}
	local function add(class, path, kind)
		if not class or class == "" or seen[class] then return end
		seen[class] = true
		rows[#rows + 1] = { class = class, path = path or class, kind = kind or "zs" }
	end

	local files = file.Find("weapons/weapon_zs_*.lua", "LUA") or {}
	for _, name in ipairs(files) do
		local cls = (ZSSCKStudio and ZSSCKStudio.ClassFromFileName) and ZSSCKStudio.ClassFromFileName("weapons/" .. name) or string.StripExtension(name)
		add(cls, "weapons/" .. name, "zs")
	end

	local _, dirs = file.Find("weapons/*", "LUA")
	for _, dir in ipairs(dirs or {}) do
		if string.StartWith(dir, "weapon_zs_") then
			add(dir, "weapons/" .. dir .. "/", "zs")
		end
	end

	if weapons and weapons.GetList then
		local branchCandidates = {}
		for _, sw in ipairs(weapons.GetList()) do
			local cls = sw.ClassName or sw.Class
			if cls and not seen[cls] then
				if sw.Branch ~= nil and sw.BaseQuality ~= nil then
					branchCandidates[#branchCandidates + 1] = sw
				elseif sw.BaseQuality == nil and sw.QualityTier == nil and sw.Branch == nil then
					add(cls, cls, string.StartWith(cls, "weapon_zs_") and "zs" or "other")
				end
			end
		end

		-- 分支武器：仅保留改变了模型/挂件/材质/颜色/骨骼缩放的变体，并按视觉签名去重（优先最低品质等级）
		table.sort(branchCandidates, function(a, b)
			local ba, bb = tostring(a.BaseQuality or ""), tostring(b.BaseQuality or "")
			if ba ~= bb then return ba < bb end
			local ra, rb = tonumber(a.Branch) or 0, tonumber(b.Branch) or 0
			if ra ~= rb then return ra < rb end
			local ta, tb = tonumber(a.QualityTier) or 0, tonumber(b.QualityTier) or 0
			if ta ~= tb then return ta < tb end
			return tostring(a.ClassName or "") < tostring(b.ClassName or "")
		end)

		local baseSigCache = {}
		local seenBranchSig = {}
		for _, sw in ipairs(branchCandidates) do
			local cls = sw.ClassName or sw.Class
			local baseCls = sw.BaseQuality
			if baseSigCache[baseCls] == nil then
				local baseSw = (weapons.Get and weapons.Get(baseCls)) or (weapons.GetStored and weapons.GetStored(baseCls))
				baseSigCache[baseCls] = weapon_visual_sig(baseSw)
			end
			local sig = weapon_visual_sig(sw)
			if sig ~= baseSigCache[baseCls] then
				local dedupKey = tostring(baseCls) .. "#" .. tostring(sw.Branch) .. "#" .. sig
				if not seenBranchSig[dedupKey] then
					seenBranchSig[dedupKey] = true
					add(cls, cls, "branch")
				end
			end
		end
	end

	table.sort(rows, function(a, b) return a.class < b.class end)
	impRows = rows
end

local function refresh_import_list()
	impList:Clear()
	local needle = string.lower(string.Trim(impFilter:GetValue() or ""))
	local shown = 0
	for _, row in ipairs(impRows) do
		if needle == "" or string.find(string.lower(row.class), needle, 1, true) or string.find(string.lower(row.path), needle, 1, true) then
			local src = row.kind == "zs" and "本模式" or (row.kind == "branch" and "分支" or "第三方")
			local line = impList:AddLine(row.path, src)
			line._wepClass = row.class
			shown = shown + 1
		end
	end
	impStatus:SetText(string.format("共找到 %d 个武器（显示 %d 个）。双击或右键导入。", #impRows, shown))
end

local function do_import_weapon(class, mode)
	if not class or class == "" then
		impStatus:SetText("请先在列表中选择一个武器文件")
		return
	end
	if not ZSSCKStudio then
		impStatus:SetText("缺少 ZSSCKStudio 基础模块（gamemode/sck/sh_sck_studio.lua）")
		return
	end

	local data
	local stored = weapons and weapons.GetStored and weapons.GetStored(class)
	if stored and (stored.VElements or stored.WElements or stored.WElementsFromView or stored.ViewModel) then
		data = ZSSCKStudio.ImportFromStored(class, stored)
	end
	if not data or not data.supported then
		data = ZSSCKStudio.ImportFromSources(class, function(path)
			return file.Read(path, "LUA")
		end)
	end

	if not data or not data.supported then
		impStatus:SetText("无法导入 " .. class .. "：没有可用的模型或挂件数据")
		return
	end

	local current = {
		v_models = wep.v_models,
		w_models = wep.w_models,
		v_bonemods = wep.v_bonemods,
		ViewModel = wep.ViewModel,
		CurWorldModel = wep.CurWorldModel,
		HoldType = wep.HoldType,
		ViewModelFOV = wep.ViewModelFOV,
		ViewModelFlip = wep.ViewModelFlip,
		UseHands = wep.UseHands,
		ShowViewModel = wep.ShowViewModel,
		ShowWorldModel = wep.ShowWorldModel,
		IronSightsPos = wep.IronSightsPos,
		IronSightsAng = wep.IronSightsAng,
		WorldModelOffset = wep.WorldModelOffset,
		ZSTPIKPose = wep.ZSTPIKPose,
	}

	local preset = ZSSCKStudio.BuildPreset(data, current, mode or "replace")
	local nv = table.Count(preset.v_models or {})
	local nw = table.Count(preset.w_models or {})
	local warn = (data.warnings and #data.warnings > 0) and "（部分动态字段已跳过）" or ""

	if preset.ViewModel then
		RunConsoleCommand("swepck_viewmodel", string.gsub(preset.ViewModel, "%.mdl", ""))
	end
	if preset.CurWorldModel then
		RunConsoleCommand("swepck_worldmodel", string.gsub(preset.CurWorldModel, "%.mdl", ""))
	end
	if preset.HoldType then
		RunConsoleCommand("swepck_setholdtype", preset.HoldType)
	end
	if preset.ViewModelFOV then
		RunConsoleCommand("swepck_viewmodelfov", tostring(preset.ViewModelFOV))
	end

	wep:CleanMenu()
	wep:OpenMenu(preset)
	LocalPlayer():ChatPrint(string.format("[SCK] 已%s %s：视模 %d，世界模 %d %s", mode == "merge" and "合并导入" or "替换导入", class, nv, nw, warn))
end

local function selected_import_class()
	local _, line = impList:GetSelectedLine()
	return IsValid(line) and line._wepClass or nil
end

impFilter.OnChange = function() refresh_import_list() end
impRefresh.DoClick = function() scan_import_weapons() refresh_import_list() end
impReplaceBtn.DoClick = function() do_import_weapon(selected_import_class(), "replace") end
impMergeBtn.DoClick = function() do_import_weapon(selected_import_class(), "merge") end
impList.DoDoubleClick = function(_, _, line)
	if IsValid(line) then
		do_import_weapon(line._wepClass, "replace")
	end
end
impList.OnRowRightClick = function(_, _, line)
	if not IsValid(line) then return end
	local cls = line._wepClass
	local menu = DermaMenu()
	menu:AddOption("替换导入", function() do_import_weapon(cls, "replace") end):SetIcon("icon16/page_refresh.png")
	menu:AddOption("合并导入", function() do_import_weapon(cls, "merge") end):SetIcon("icon16/page_add.png")
	menu:AddOption("复制武器类名", function() SetClipboardText(cls) end):SetIcon("icon16/page_copy.png")
	menu:Open()
end

scan_import_weapons()
refresh_import_list()

-- ==== GetWeaponPrintText - 生成基础武器属性代码文本 ====
local function GetWeaponPrintText( wep )
	str = ""
	str = str.."SWEP.HoldType = \""..wep.HoldType.."\"\n"
	str = str.."SWEP.ViewModelFOV = "..wep.ViewModelFOV.."\n"
	str = str.."SWEP.ViewModelFlip = "..tostring(wep.ViewModelFlip).."\n"
	str = str.."SWEP.ViewModel = \""..wep.ViewModel.."\"\n"
	str = str.."SWEP.WorldModel = \""..wep.CurWorldModel.."\"\n"
	str = str.."SWEP.ShowViewModel = "..tostring(wep.ShowViewModel).."\n"
	str = str.."SWEP.ShowWorldModel = "..tostring(wep.ShowWorldModel).."\n"
	str = str.."SWEP.UseHands = "..tostring(wep.UseHands).."\n"
	str = str.."SWEP.ViewModelBoneMods = {"
	local i = 0
	local num = table.Count( wep.v_bonemods )
	for k, v in SortedPairs(wep.v_bonemods) do
		if not (v.scale == Vector(1,1,1) and v.pos == Vector(0,0,0) and v.angle == Angle(0,0,0)) then
			if (i == 0) then str = str.."\n" end
			i = i + 1
			str = str.."\t[\""..k.."\"] = { scale = "..PrintVec( v.scale )..", pos = "..PrintVec( v.pos )..", angle = "..PrintAngle( v.angle ).." }"

			if (i < num) then str = str.."," end
			str = str.."\n"
		end
	end
	str = str.."}"

	str = string.Replace(str,",\n}","\n}") -- remove the last comma

	return str
end


-- ==== GetIronSightPrintText - 生成机瞄偏移代码文本（pos 为 Vector，ang 为 Angle） ====
local function GetIronSightPrintText( vec, ang )
	return "SWEP.IronSightsPos = "..PrintVec( vec ).."\nSWEP.IronSightsAng = "..PrintAngle( ang )
end

-- ==== GetVModelsText - 生成 VElements（第一人称元素）代码文本 ====
local function GetVModelsText()
	local wep = GetSCKSWEP(LocalPlayer())
	if not IsValid(wep) then return "" end

	local str = "SWEP.VElements = {\n"
	local i = 0
	local num = table.Count(wep.v_models)
	for k, v in SortedPairs( wep.v_models ) do
		if (v.type == "Model") then
			str = str.."\t[\""..k.."\"] = { type = \"Model\", model = \""..v.model.."\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)
			str = str..", angle = "..PrintAngle( v.angle )..", size = "..PrintVec(v.size)..", color = "..PrintColor( v.color )
			str = str..", surpresslightning = "..tostring(v.surpresslightning)..", bonemerge = "..tostring(v.bonemerge)..", highrender = "..tostring(v.highrender)..", nocull = "..tostring(v.nocull)..", material = \""..v.material.."\", skin = "..v.skin
			str = str..", bodygroup = {"
			local i = 0
			for k, v in SortedPairs( v.bodygroup ) do
				if v > 0 then
				if ( i ~= 0 ) then str = str..", " end
				i = 1
				str = str.."["..k.."] = "..v
				end
			end
			str = str.."} }"
		elseif (v.type == "Sprite") then
			str = str.."\t[\""..k.."\"] = { type = \"Sprite\", sprite = \""..v.sprite.."\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)
			str = str..", size = { x = "..v.size.x..", y = "..v.size.y.." }, color = "..PrintColor( v.color )..", nocull = "..tostring(v.nocull)
			str = str..", additive = "..tostring(v.additive)..", vertexalpha = "..tostring(v.vertexalpha)..", vertexcolor = "..tostring(v.vertexcolor)
			str = str..", ignorez = "..tostring(v.ignorez).."}"
		elseif (v.type == "Quad") then
			str = str.."\t[\""..k.."\"] = { type = \"Quad\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)..", angle = "..PrintAngle( v.angle )
			str = str..", size = "..v.size
			str = str..", draw_func = nil}"
		elseif (v.type == "ClipPlane") then
			str = str.."\t[\""..k.."\"] = { type = \"ClipPlane\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)..", angle = "..PrintAngle( v.angle )
			str = str.."}"
		end

		if (v.type) then
			i = i + 1
			if (i < num) then str = str.."," end
			str = str.."\n"
		end
	end
	str = str.."}"

	return str
end

-- ==== GetWModelsText - 生成 WElements（第三人称元素）代码文本 ====
local function GetWModelsText()
	local wep = GetSCKSWEP( LocalPlayer() )
	if not IsValid(wep) then return "" end

	local str = "SWEP.WElements = {\n"
	local i = 0
	local num = table.Count(wep.w_models)
	for k, v in SortedPairs( wep.w_models ) do
		if (v.type == "Model") then
			str = str.."\t[\""..k.."\"] = { type = \"Model\", model = \""..v.model.."\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)
			str = str..", angle = "..PrintAngle( v.angle )..", size = "..PrintVec(v.size)..", color = "..PrintColor( v.color )
			str = str..", surpresslightning = "..tostring(v.surpresslightning)..", bonemerge = "..tostring(v.bonemerge)..", highrender = "..tostring(v.highrender)..", nocull = "..tostring(v.nocull)..", material = \""..v.material.."\", skin = "..v.skin
			str = str..", bodygroup = {"
			local i = 0
			for k, v in SortedPairs( v.bodygroup ) do
				if v > 0 then
				if ( i ~= 0 ) then str = str..", " end
				i = 1
				str = str.."["..k.."] = "..v
				end
			end
			str = str.."} }"
		elseif (v.type == "Sprite") then
			str = str.."\t[\""..k.."\"] = { type = \"Sprite\", sprite = \""..v.sprite.."\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)
			str = str..", size = { x = "..v.size.x..", y = "..v.size.y.." }, color = "..PrintColor( v.color )..", nocull = "..tostring(v.nocull)
			str = str..", additive = "..tostring(v.additive)..", vertexalpha = "..tostring(v.vertexalpha)..", vertexcolor = "..tostring(v.vertexcolor)
			str = str..", ignorez = "..tostring(v.ignorez).."}"
		elseif (v.type == "Quad") then
			str = str.."\t[\""..k.."\"] = { type = \"Quad\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)..", angle = "..PrintAngle( v.angle )
			str = str..", size = "..v.size
			str = str..", draw_func = nil}"
		elseif (v.type == "ClipPlane") then
			str = str.."\t[\""..k.."\"] = { type = \"ClipPlane\", bone = \""..v.bone.."\", rel = \""..v.rel.."\", pos = "..PrintVec(v.pos)..", angle = "..PrintAngle( v.angle )
			str = str.."}"
		end

		if (v.type) then
			i = i + 1
			if (i < num) then str = str.."," end
			str = str.."\n"
		end
	end
	str = str.."}"

	str = str.."\n\n"

	return str
end

-- ==== CompileIncompatibleMaterials - 收集所有用到的 SCK 材质列表 ====
local function CompileIncompatibleMaterials()
	local list = {}
	local donealready = {}

	for k, v in SortedPairs( wep.w_models ) do
		if not donealready[v.material] and SCKMaterials[v.material] then
			table.insert(list, v.material)
			donealready[v.material] = true
		end
	end

	for k, v in SortedPairs( wep.v_models ) do
		if not donealready[v.material] and SCKMaterials[v.material] then
			table.insert(list, v.material)
			donealready[v.material] = true
		end
	end

	local startstr = "SWEP.SCKMaterials = {"

	for k, v in ipairs(list) do
		startstr = startstr.."\""..v.."\""..", "
	end
	startstr = string.Trim(startstr)
	startstr = startstr.."}"

	return startstr
end

-- 复制 SCK 配置代码到剪贴板按钮
local pcbtn = vgui.Create( "DButton", ptool )
	pcbtn:SetTall( 30 )
	pcbtn:SetText( "复制 SCK 代码到剪贴板" )
	pcbtn.DoClick = function()
		local t = ""

		t = t ..GetWeaponPrintText(wep)
		t = t .. "\n\n"

		t = t .. CompileIncompatibleMaterials()
		t = t .. "\n\n"

		local vec, ang = wep:GetIronSightCoordination()
		t = t .. GetIronSightPrintText( vec, ang )

		t = t .. "\n\n"
		t = t .. GetVModelsText()
		t = t .. "\n\n"
		t = t .. GetWModelsText()

		SetClipboardText(t)

		LocalPlayer():ChatPrint("SCK 代码已复制到剪贴板！")
	end
pcbtn:DockMargin(0,5,0,0)
pcbtn:Dock(TOP)

-- 打印 SCK 配置代码到控制台按钮
local prbtn = vgui.Create( "DButton", ptool )
	prbtn:SetTall( 30 )
	prbtn:SetText( "打印 SCK 代码到控制台" )
	prbtn.DoClick = function()
		MsgN("*********************************************")

		for k, v in pairs(string.Explode("\n",GetWeaponPrintText(wep))) do
			MsgN(v)
		end

		local vec, ang = wep:GetIronSightCoordination()
		MsgN(GetIronSightPrintText( vec, ang ))

		for k, v in ipairs(string.Explode("\n",GetVModelsText())) do
			MsgN(v)
		end

		MsgN(" ")

		for k, v in ipairs(string.Explode("\n",GetWModelsText())) do
			MsgN(v)
		end


		MsgN("*********************************************")

		LocalPlayer():ChatPrint("SCK 代码已打印到控制台！")
	end
prbtn:DockMargin(0,5,0,0)
prbtn:Dock(TOP)
