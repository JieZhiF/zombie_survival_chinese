-- ============================================================================
-- PWeapons - 武器数据库界面（武器图鉴）
-- 分"武器"和"合成品"两个标签页，以树状列表展示所有武器
-- 点击武器后右侧显示详细信息和属性统计
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 武器数据库窗口
-- [位置] MakepWeapons()
-- [作用] 创建主框架，可复用已有窗口淡入显示
-- [常改] 窗口尺寸、标题
--
-- [区域] 分类标签页
-- [位置] MakepWeapons() 中 DPropertySheet / ConfigureMenuTabs
-- [作用] "武器"与"合成品"两个标签页
-- [常改] 标签高度、样式
--
-- [区域] 武器树列表
-- [位置] WeaponsTree / CraftsTree / WeaponButtonDoClick()
-- [作用] 树状节点展示商店武器与合成武器，点击切换详情
-- [常改] 节点排序、缩进
--
-- [区域] 详情查看器
-- [位置] SetWeaponViewerSWEP()
-- [作用] 右侧显示武器模型/描述/属性条/弹药/合成配方
-- [常改] 查看器位置尺寸、统计条
-- ============================================================================

-- ============================================================================
-- WeaponButtonDoClick - 武器树节点点击回调
-- ============================================================================
local function WeaponButtonDoClick(self)
	local swep = self.SWEP
	if swep then
		pWeapons:SetWeaponViewerSWEP(self.SWEP, self.Category, self.Comps)
	end
end

-- ============================================================================
-- SetWeaponViewerSWEP - 在查看器中显示武器详情
-- ============================================================================
local function SetWeaponViewerSWEP(self, swep, category, comps)
	if self.Viewer then
		if self.Viewer:IsValid() then
			self.Viewer:Remove()
		end
		self.Viewer = nil
	end

	local wid, hei = self:GetWide() * 0.6 - 16, self:GetTall() - self.ViewerY - 8
	local screenscale = BetterScreenScale()

	-- 创建查看器面板
	local viewer = vgui.Create("DPanel", self)
	viewer:SetPaintBackground(false)
	viewer:SetSize(wid, hei)
	viewer:SetPos(self:GetWide() - viewer:GetWide() - 8, self.ViewerY)
	self.Viewer = viewer

	if not swep then return end
	local sweptable = weapons.Get(swep)
	if not sweptable then return end

	-- 使用通用查看器组件
	GAMEMODE:CreateItemViewerGenericElems(viewer)

	viewer.m_Title:SetText(sweptable.PrintName)
	viewer.m_Title:PerformLayout()

	local desctext = sweptable.Description or ""

	viewer.ModelPanel:SetModel(sweptable.WorldModel)
	local mins, maxs = viewer.ModelPanel.Entity:GetRenderBounds()
	viewer.ModelPanel:SetCamPos(mins:Distance(maxs) * Vector(1.15, 0.75, 0.5))
	viewer.ModelPanel:SetLookAt((mins + maxs) / 2)
	viewer.m_VBG:SetVisible(true)

	if sweptable.NoDismantle then
		desctext = desctext .. "\n" .. translate.Get("CannotBeDismantledForScrap")
	end

	viewer.m_Desc:MoveBelow(viewer.m_VBG, 8)
	viewer.m_Desc:SetFont("ZSBodyTextFont")
	viewer.m_Desc:SetText(desctext)

	-- 更新统计条
	GAMEMODE:ViewerStatBarUpdate(viewer, category ~= ITEMCAT_GUNS and category ~= ITEMCAT_MELEE, sweptable)
	if GAMEMODE:HasPurchaseableAmmo(sweptable) and GAMEMODE.AmmoNames[string.lower(sweptable.Primary.Ammo)] then
		local lower = string.lower(sweptable.Primary.Ammo)

		viewer.m_AmmoType:SetText(GAMEMODE.AmmoNames[lower])
		viewer.m_AmmoType:PerformLayout()

		local ki = killicon.Get(GAMEMODE.AmmoIcons[lower])

		viewer.m_AmmoIcon:SetImage(ki[1])
		if ki[2] then viewer.m_AmmoIcon:SetImageColor(ki[2]) end

		viewer.m_AmmoIcon:SetVisible(true)
	else
		viewer.m_AmmoType:SetText("")
		viewer.m_AmmoIcon:SetVisible(false)
	end

	-- 合成配方显示
	if not viewer.m_Recipe1 then
		local recipe = EasyLabel(viewer, "", "ZSBodyTextFont", COLOR_TAN)
		recipe:SetContentAlignment(8)
		recipe:SetSize(viewer:GetWide(), 16 * screenscale)
		recipe:MoveBelow(viewer.ItemStatBars[6], 20)
		viewer.m_Recipe1 = recipe
	end

	if not viewer.m_Recipe2 then
		local recipe = EasyLabel(viewer, "", "ZSBodyTextFont", COLOR_TAN)
		recipe:SetContentAlignment(8)
		recipe:SetSize(viewer:GetWide(), 16 * screenscale)
		recipe:MoveBelow(viewer.m_Recipe1, 20)
		viewer.m_Recipe2 = recipe
	end

	viewer.m_Recipe1:SetText(comps and (
		GAMEMODE.ZSInventoryItemData[comps[1]].PrintName
	) or "")

	viewer.m_Recipe2:SetText(comps and (
		weapons.Get(comps[2]).PrintName
	) or "")
end

-- ============================================================================
-- MakepWeapons - 创建武器数据库窗口
-- ============================================================================
function MakepWeapons(silent)
	if not silent then
		PlayMenuOpenSound()
	end

	if pWeapons then
		pWeapons:SetAlpha(0)
		pWeapons:AlphaTo(255, 0.15, 0)
		pWeapons:SetVisible(true)
		pWeapons:MakePopup()
		return
	end

	local added = {}
	local addedcat = {}

	local weps = {}
	local crafts = {}

	-- 收集所有商店物品中的武器
	for _, tab in ipairs(GAMEMODE.Items) do
		if tab.SWEP and not added[tab.SWEP] then
			if weapons.Get(tab.SWEP) then
				weps[#weps + 1] = tab.SWEP
				added[tab.SWEP] = true
				addedcat[tab.SWEP] = tab.Category
			end
		end
	end

	-- 收集所有合成武器
	for wep, comps in pairs(GAMEMODE.Assemblies) do
		if not added[wep] then
			if weapons.Get(wep) then
				crafts[#crafts + 1] = wep
				added[wep] = true
			end
		end
	end

	local screenscale = BetterScreenScale()
	local wid, hei = math.min(ScrW(), 700) * screenscale, math.min(ScrH(), 700) * screenscale
	local tabhei = 24 * screenscale

	-- 创建主框架
	local frame = vgui.Create("DFrame")
	frame:SetDeleteOnClose(false)
	frame:SetSize(wid, hei)
	frame:SetTitle(" ")
	frame:Center()
	frame.SetWeaponViewerSWEP = SetWeaponViewerSWEP
	pWeapons = frame

	local y = 8

	-- 标题
	local title = EasyLabel(frame, translate.Get("weapons_database_title"), "ZSHUDFont", color_white)
	title:SetPos(wid * 0.5 - title:GetWide() * 0.5, y)
	y = y + title:GetTall() + 8

	-- 分页属性表
	local propertysheet = vgui.Create("DPropertySheet", frame)

	propertysheet:SetSize(wid * 0.4 - 8, hei - title:GetTall() - 32 * screenscale)
	propertysheet:MoveBelow(title, 16 * screenscale)
	propertysheet:SetPadding(1)

	-- 武器树
	local tree = vgui.Create("DTree", propertysheet)
	tree:SetWide(propertysheet:GetWide() - 16 * screenscale)
	local sheet = propertysheet:AddSheet("Weapons", tree, nil, false, false)
	sheet.Panel:SetPos(0, tabhei + 2 * screenscale)
	tree:SetIndentSize(4 * screenscale)
	frame.WeaponsTree = tree

	-- 合成品树
	tree = vgui.Create("DTree", propertysheet)
	tree:SetWide(propertysheet:GetWide() - 16 * screenscale)
	sheet = propertysheet:AddSheet("Crafts", tree, nil, false, false)
	sheet.Panel:SetPos(0, tabhei + 2 * screenscale)
	tree:SetIndentSize(4 * screenscale)
	frame.CraftsTree = tree

	-- 配置标签样式
	local scroller = propertysheet:GetChildren()[1]
	local dragbase = scroller:GetChildren()[1]
	local tabs = dragbase:GetChildren()

	GAMEMODE:ConfigureMenuTabs(tabs, tabhei)

	frame.ViewerY = y

	-- 添加武器节点到树
	for _, wep in pairs(weps) do
		local enttab = weapons.Get(wep)
		local wepnode
		if enttab then
			wepnode = frame.WeaponsTree:AddNode(enttab.PrintName or wep)
		else
			wepnode = frame.WeaponsTree:AddNode(wep)
		end
		wepnode.SWEP = wep
		wepnode.DoClick = WeaponButtonDoClick
		wepnode.Category = addedcat[wep] or ITEMCAT_GUNS
	end

	-- 添加合成品节点到树
	for _, wep in pairs(crafts) do
		local enttab = weapons.Get(wep)
		local wepnode
		if enttab then
			wepnode = frame.CraftsTree:AddNode(enttab.PrintName or wep)
		else
			wepnode = frame.CraftsTree:AddNode(wep)
		end
		wepnode.SWEP = wep
		wepnode.DoClick = WeaponButtonDoClick
		wepnode.Category = enttab.RequiredClip and ITEMCAT_GUNS or (enttab.Primary.Ammo == "none" and enttab.MeleeRange) and ITEMCAT_MELEE or ITEMCAT_TOOLS
		wepnode.Comps = GAMEMODE.Assemblies[wep]
	end

	frame:SetWeaponViewerSWEP()

	MakepWeapons(true)
end
