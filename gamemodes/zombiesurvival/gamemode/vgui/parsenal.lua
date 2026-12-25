-- ============================================================================
-- PArsenal - 积分商店界面（按 F2 打开，与初始 Worth 商店统一深色玻璃外观）
-- 包含物品列表（按类别分页）、物品详情查看器（含 3D WElements 预览）、
-- 购买/快速购买系统、弹药滑动条按单发换算购买以及属性对比条
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 商店主窗口
-- [位置] GM:OpenArsenalMenu()
-- [作用] 创建 Worth 风格积分商店框架，支持等宽顶部标签、悬停滑出关闭与淡入
-- [常改] 窗口尺寸、顶部/底部栏
--
-- [区域] 分类与子分类标签页
-- [位置] GM:OpenArsenalMenu() / ApplyWorthScrollBarStyle() / StyleWorthTabScroller()
-- [作用] 按物品类别等宽分页，枪支/近战/饰品带 Tier/子类筛选条
-- [常改] 标签高度、网格列数、子分类按钮
--
-- [区域] 物品卡片与弹药滑动条
-- [位置] GM:AddShopItem() / ItemPanelThink() / ItemPanelPaint() / ItemPanelDoClick()
-- [作用] Worth 风格 2D 图标卡片（无 3D 模型），弹药卡片内嵌滑动条实时换算数量与价格
-- [常改] 卡片尺寸、配色、滑动条区间
--
-- [区域] 详情查看器
-- [位置] GM:CreateItemInfoViewer() / GM:SupplyItemViewerDetail() / GM:ViewerStatBarUpdate()
-- [作用] 标题/3D 或 2D 预览/属性条/描述/购买与弹药滑动条按钮
-- [常改] 查看器布局、属性行数、购买按钮
--
-- [区域] 属性条组件
-- [位置] ZSItemStatBar / Paint()
-- [作用] 平滑渐变的属性对比条
-- [常改] 条体颜色、渐变材质
--
-- [区域] 快速购买开关
-- [位置] QuickBuyButton / quickbuyDoClick()
-- [作用] iOS 风格开关，切换 zs_alwaysquickbuy
-- [常改] 开关配色、动画速度
-- ============================================================================

-- 与初始商店（pworth.lua）一致的深色玻璃配色（提升卡片与文字对比度）
local colBG = Color(22, 22, 26, 175)
local colBGOn = Color(30, 34, 38, 225)
local colHover = Color(255, 255, 255, 14)
local colSelLine = Color(50, 255, 50, 255)
local colOwnedBar = Color(255, 130, 0, 220)
local colDarkTrack = Color(12, 12, 12, 220)

-- ============================================================================
-- RunPointShopBuy - 统一向服务端发送购买命令（弹药附加数量参数）
-- ============================================================================
local function RunPointShopBuy(id, nopointshop, amount)
	if amount then
		RunConsoleCommand("zs_pointsshopbuy", id, nopointshop and "scrap" or "points", tostring(amount))
	elseif nopointshop then
		RunConsoleCommand("zs_pointsshopbuy", id, "scrap")
	else
		RunConsoleCommand("zs_pointsshopbuy", id)
	end
end

-- ============================================================================
-- GetItemPurchaseDisplay - 计算卡片/查看器显示用的数量、换算价格与名称
-- ============================================================================
local function GetItemPurchaseDisplay(item, amount, nopointshop)
	local discount = MySelf and MySelf.ArsenalDiscount or 1
	if item and item.AmmoAmount then
		return GAMEMODE:GetAmmoItemPurchaseInfo(item, amount, discount, nopointshop)
	end

	local basePrice = item and (item.Price or item.Worth or 0) or 0
	local cost = nopointshop and math.ceil(GAMEMODE:PointsToScrap(basePrice)) or math.floor(basePrice * discount)
	return nil, cost, item and (item.Name or "") or ""
end

-- ============================================================================
-- ApplyWorthScrollBarStyle - 复用 Worth 菜单的 8px 半透明白色滚动条样式
-- ============================================================================
local function ApplyWorthScrollBarStyle(scrollpanel, screenscale)
	local vbar = scrollpanel:GetVBar()
	if not vbar then return end

	vbar:SetWide(8 * screenscale)
	vbar:SetHideButtons(true)
	vbar.Paint = function(self, w, h)
		draw.RoundedBox(2, 0, 0, w, h, Color(255, 255, 255, 15))
	end
	vbar.btnGrip.Paint = function(self, w, h)
		local alpha = self.Depressed and 140 or (self.Hovered and 110 or 70)
		draw.RoundedBox(4, 0, 0, w, h, Color(255, 255, 255, alpha))
	end
end

-- ============================================================================
-- CreateWorthAmmoSlider - 创建统一深色玻璃样式的弹药数量滑动条
-- ============================================================================
local function CreateWorthAmmoSlider(parent, minVal, maxVal, defaultVal, screenscale, sliderH, textW)
	local slider = vgui.Create("DNumSlider", parent)
	slider:SetTall(sliderH or (28 * screenscale))
	slider:SetText("")
	slider:SetMin(minVal)
	slider:SetMax(maxVal)
	slider:SetDecimals(0)
	if slider.SetDefaultValue then
		slider:SetDefaultValue(defaultVal)
	end
	slider:SetValue(defaultVal)

	if slider.Label then
		slider.Label:SetVisible(false)
		slider.Label:SetWide(0)
	end
	slider.PerformLayout = function(me)
		if me.Label then
			me.Label:SetWide(0)
		end
	end

	if slider.TextArea then
		slider.TextArea:SetWide(textW or (46 * screenscale))
		slider.TextArea:SetFont("ZS2DFontHarmonySmallS")
		slider.TextArea:SetTextColor(COLOR_WHITE)
		slider.TextArea.Paint = function(me, w, h)
			draw.RoundedBox(2, 0, 2, w, h - 4, Color(10, 10, 10, 190))
			if me.DrawTextEntryText then
				me:DrawTextEntryText(COLOR_WHITE, colSelLine, COLOR_WHITE)
			end
		end
	end

	if slider.Slider then
		slider.Slider.Paint = function(me, w, h)
			local frac = math.Clamp(me.GetSlideX and me:GetSlideX() or 0, 0, 1)
			local trackH = math.max(4, math.floor(4 * screenscale))
			local trackY = math.floor((h - trackH) * 0.5)
			draw.RoundedBox(2, 0, trackY, w, trackH, colDarkTrack)
			local fillCol = slider.m_CantAfford and Color(220, 60, 60, 200) or colSelLine
			draw.RoundedBox(2, 0, trackY, math.max(trackH, math.floor(w * frac)), trackH, fillCol)
		end
		if slider.Slider.Knob then
			local knobSz = math.max(10, math.floor(12 * screenscale))
			slider.Slider.Knob:SetSize(knobSz, knobSz)
			slider.Slider.Knob.Paint = function(me, w, h)
				local col = (me.Depressed or me.Hovered) and colSelLine or COLOR_WHITE
				draw.RoundedBox(math.floor(w * 0.5), 0, 0, w, h, col)
			end
		end
	end

	return slider
end

-- ============================================================================
-- 背景毛玻璃 RT（复用 ALT 背包 pinventory.lua 同源 PreDrawHUD 下采样方案）
-- 严禁放到 PostRender，防止把已画出的暗色面板反复拷回 RT 形成纯黑反馈环
-- ============================================================================
local arsenalBlurRT
local arsenalBlurMat
local arsenalBlurReady = false
local colBlurFrameDim = Color(8, 8, 10, 215)
local colBlurFrameBorder = Color(255, 255, 255, 22)

local function EnsureArsenalBlurRT()
	if arsenalBlurMat and arsenalBlurRT then return true end
	if not (GetRenderTargetEx and CreateMaterial and render and bit and ScrW and ScrH) then
		return false
	end

	arsenalBlurRT = GetRenderTargetEx(
		"pinv_blur_rt_hdr",
		math.max(256, math.floor(ScrW() / 4)),
		math.max(144, math.floor(ScrH() / 4)),
		RT_SIZE_HDR,
		MATERIAL_RT_DEPTH_NONE,
		bit.bor(4, 8, 256, 512), -- CLAMPS | CLAMPT | NOMIP | NOLOD（禁 POINTSAMPLE）
		0,
		IMAGE_FORMAT_DEFAULT
	)
	arsenalBlurMat = CreateMaterial("zs_arsenal_blur_mat_hdr", "UnlitGeneric", {
		["$basetexture"] = arsenalBlurRT:GetName(),
		["$ignorez"] = 1,
		["$vertexcolor"] = 1,
	})
	arsenalBlurMat:SetTexture("$basetexture", arsenalBlurRT)
	return true
end

if hook.Remove then hook.Remove("PostRender", "ZSArsenal_UpdateBlurRT") end
hook.Add("PreDrawHUD", "ZSArsenal_UpdateBlurRT", function()
	local pan = GAMEMODE.ArsenalInterface
	if not (pan and pan:IsValid() and pan:IsVisible()) then return end
	if not EnsureArsenalBlurRT() then return end

	render.UpdateScreenEffectTexture()
	render.PushRenderTarget(arsenalBlurRT)
		cam.Start2D()
			render.DrawTextureToScreen(render.GetScreenEffectTexture())
		cam.End2D()
	render.PopRenderTarget()
	render.BlurRenderTarget(arsenalBlurRT, 2, 2, 2)
	arsenalBlurReady = true
end)

-- ============================================================================
-- pointslabelThink - 刷新剩余积分显示
-- ============================================================================
local function pointslabelThink(self)
	local points = MySelf:GetPoints()
	if self.m_LastPoints ~= points then
		self.m_LastPoints = points

		self:SetText(translate.Get("arsenal_PointsToSpend") .. points)
		if points <= 0 then
			self:SetTextColor(COLOR_RED)
		else
			self:SetTextColor(COLOR_GREEN)
		end
		self:SizeToContents()
	end
end

-- 当鼠标移出商店界面时自动关闭（拖动滑动条时不关闭）
hook.Add("Think", "ArsenalMenuThink", function()
	local pan = GAMEMODE.ArsenalInterface
	if pan and pan:IsValid() and pan:IsVisible() then
		if MySelf and MySelf:IsValid() and MySelf:Team() ~= TEAM_HUMAN then
			pan:SetVisible(false)
			return
		end
		if input and input.IsMouseDown and input.IsMouseDown(MOUSE_LEFT) then
			return
		end
		local mx, my = gui.MousePos()
		local x, y = pan:GetPos()
		if mx < x - 16 or my < y - 16 or mx > x + pan:GetWide() + 16 or my > y + pan:GetTall() + 16 then
			pan:SetVisible(false)
		end
	end
end)

-- 将鼠标指针锁定在商店窗口中心
local function ArsenalMenuCenterMouse(self)
	local x, y = self:GetPos()
	local w, h = self:GetSize()
	gui.SetMousePos(x + w / 2, y + h / 2)
end

-- 打开价值/装备菜单
local function worthmenuDoClick()
	MakepWorth()
	GAMEMODE.ArsenalInterface:Close()
end

-- ============================================================================
-- CanBuy - 检查玩家是否可购买该物品
-- 检查经典模式、层级锁定、库存和积分条件（弹药按当前滑动条数目换算）
-- ============================================================================
local function CanBuy(item, pan)
	if item.NoClassicMode and GAMEMODE:IsClassicMode() then
		return false
	end

	if item.Tier and GAMEMODE.LockItemTiers and not GAMEMODE.ZombieEscape and not GAMEMODE.ObjectiveMap and not GAMEMODE:IsClassicMode() then
		if not GAMEMODE:GetWaveActive() then
			if GAMEMODE:GetWave() + 1 < item.Tier then
				return false
			end
		elseif GAMEMODE:GetWave() < item.Tier then
			return false
		end
	end

	if item.MaxStock and not GAMEMODE:HasItemStocks(item.Signature) then
		return false
	end

	local _, cost = GetItemPurchaseDisplay(item, pan and pan.PurchaseAmount, pan and pan.NoPoints)
	if not (pan and pan.NoPoints) and MySelf:GetPoints() < cost then
		return false
	elseif pan and pan.NoPoints and MySelf:GetAmmoCount("scrap") < cost then
		return false
	end

	return true
end

-- ============================================================================
-- ItemPanelThink - 物品面板的每帧逻辑
-- 更新购买状态（文字颜色、滑动条色调）和库存显示
-- ============================================================================
local function ItemPanelThink(self)
	-- 菜单关闭（SetVisible(false)）时 Think 仍每帧调用，直接跳过
	if not self:IsVisible() then return end

	local itemtab = FindItem(self.ID)
	if itemtab then
		if self.m_IsAmmoCard and (MySelf.ArsenalDiscount or 1) ~= self.m_LastDiscount and self.UpdateAmmoDisplay then
			self:UpdateAmmoDisplay()
		end

		local newstate = CanBuy(itemtab, self)
		if newstate ~= self.m_LastAbleToBuy then
			self.m_LastAbleToBuy = newstate
			local col = newstate and COLOR_WHITE or COLOR_RED
			self.NameLabel:SetTextColor(col)
			self.NameLabel:InvalidateLayout()
			if self.PriceLabel and not self.m_MissingSkill then
				self.PriceLabel:SetTextColor(col)
				self.PriceLabel:InvalidateLayout()
			end
			if self.AmmoSlider then
				self.AmmoSlider.m_CantAfford = not newstate
			end
		end

		if self.StockLabel then
			local stocks = GAMEMODE:GetItemStocks(self.ID)
			if stocks ~= self.m_LastStocks then
				self.m_LastStocks = stocks

				self.StockLabel:SetText(stocks.." "..translate.Get("aresnal_remaining"))
				self.StockLabel:SizeToContents()
				self.StockLabel:SetPos(self:GetWide() - self.StockLabel:GetWide() - 8 * BetterScreenScale(), self:GetTall() * 0.48 - self.StockLabel:GetTall() * 0.5)
				self.StockLabel:SetTextColor(stocks > 0 and COLOR_GRAY or COLOR_RED)
				self.StockLabel:InvalidateLayout()
			end
		end
	end
end

-- 快速购买按钮点击回调
local function quickbuyDoClick()
	RunConsoleCommand("zs_alwaysquickbuy", GAMEMODE.AlwaysQuickBuy and "0" or "1")
end

-- ============================================================================
-- ItemPanelPaint - 物品面板的绘制函数（Worth 卡片风格）
-- 选中时绘制深底色 + 底部绿色高亮条，悬停微亮，已持有饰品带左侧橙条
-- ============================================================================
local function ItemPanelPaint(self, w, h)
	if self.On then
		draw.RoundedBox(2, 2, 2, w - 4, h - 4, colBGOn)
		draw.RoundedBox(0, 2, h - 4, w - 4, 2, colSelLine)
	else
		draw.RoundedBox(2, 1, 1, w - 2, h - 2, colBG)
	end

	if self.Hovered then
		draw.RoundedBox(2, 2, 2, w - 4, h - 4, colHover)
	end

	if self.ShopTabl and self.ShopTabl.SWEP and MySelf:HasInventoryItem(self.ShopTabl.SWEP) then
		draw.RoundedBox(0, 2, 4, 3, h - 8, colOwnedBar)
	end

	return true
end

-- ============================================================================
-- ViewerStatBarUpdate - 更新物品详情查看器的统计条
-- ============================================================================
function GM:ViewerStatBarUpdate(viewer, display, sweptable)
	local speedtotext = GAMEMODE.SpeedToText

	-- 先清空所有属性行
	for i = 1, 10 do
		viewer.ItemStats[i]:SetText("")
		viewer.ItemStatValues[i]:SetText("")
		viewer.ItemStatBars[i]:SetVisible(false)
	end
	if viewer.StatGroupLine then
		viewer.StatGroupLine:SetVisible(not display)
	end

	if display then return end

	-- 固定显示前 10 个 WeaponStatBarVals，缺失值显示 0
	for i = 1, 10 do
		local stat = GAMEMODE.WeaponStatBarVals[i]
		if not stat then break end

		local statnum = 0
		if stat[6] then
			local sub = sweptable[stat[6]]
			if sub and sub[stat[1]] and sub[stat[1]] ~= -1 then
				statnum = sub[stat[1]]
			end
		elseif sweptable[stat[1]] and sweptable[stat[1]] ~= -1 then
			statnum = sweptable[stat[1]]
		end

		local stattext
		if stat[1] == "Damage" and sweptable.Primary and sweptable.Primary.NumShots and sweptable.Primary.NumShots > 1 then
			stattext = statnum .. " x " .. sweptable.Primary.NumShots
		elseif stat[1] == "HeadshotMulti" then
			local damage = sweptable.Primary and sweptable.Primary.Damage or sweptable.Damage or 0
			stattext = math.Round(damage * statnum)
			statnum = damage * statnum
		elseif stat[1] == "WalkSpeed" then
			stattext = speedtotext[SPEED_NORMAL]
			if speedtotext[sweptable[stat[1]]] then
				stattext = speedtotext[sweptable[stat[1]]]
			elseif sweptable[stat[1]] and sweptable[stat[1]] < SPEED_SLOWEST then
				stattext = speedtotext[-1]
			end
		elseif stat[1] == "ClipSize" then
			local requiredclip = sweptable.RequiredClip or 1
			stattext = statnum / requiredclip
		else
			stattext = statnum
		end

		viewer.ItemStats[i]:SetText(stat[2])
		viewer.ItemStatValues[i]:SetText(stattext)

		if stat[1] == "Damage" and sweptable.Primary and sweptable.Primary.NumShots then
			statnum = statnum * sweptable.Primary.NumShots
		elseif stat[1] == "ClipSize" then
			statnum = statnum / (sweptable.RequiredClip or 1)
		elseif stat[1] == "HeadshotMulti" then
			local damage = sweptable.Primary and sweptable.Primary.Damage or sweptable.Damage or 0
			statnum = damage * statnum
		end

		viewer.ItemStatBars[i].Stat = statnum
		viewer.ItemStatBars[i].StatMin = stat[3]
		viewer.ItemStatBars[i].StatMax = stat[4]
		viewer.ItemStatBars[i].BadHigh = stat[5]
		viewer.ItemStatBars[i]:SetVisible(true)
	end
end

-- ============================================================================
-- HasPurchaseableAmmo - 检查武器是否有可购买的弹药
-- ============================================================================
function GM:HasPurchaseableAmmo(sweptable)
	if sweptable.Primary and self.AmmoToPurchaseNames[sweptable.Primary.Ammo] then
		return true
	end
end

-- ============================================================================
-- SupplyItemViewerDetail - 在查看器中显示物品详情
-- 包括模型预览、描述文字、统计数据、弹药信息
-- ============================================================================
---@param viewer Panel
---@param sweptable table|nil
---@param shoptbl table|nil
function GM:SupplyItemViewerDetail(viewer, sweptable, shoptbl)
	local titleText = (sweptable and sweptable.PrintName) or (shoptbl and shoptbl.Name) or ""
	viewer.m_Title:SetText(titleText)
	viewer.m_Title:PerformLayout()

	local desctext = (sweptable and sweptable.Description) or (shoptbl and shoptbl.Description) or ""
	local isInventoryItem = shoptbl and shoptbl.SWEP and self.ZSInventoryItemData[shoptbl.SWEP]
	local hasWorldModel = not isInventoryItem and sweptable and sweptable.WorldModel and sweptable.WorldModel ~= ""

	if IsValid(viewer.m_Icon) then viewer.m_Icon:Remove() end
	if IsValid(viewer.m_Padlock) then viewer.m_Padlock:Remove() end

	if hasWorldModel and viewer.ModelPanel then
		if viewer.IconDisplay then
			viewer.IconDisplay:SetVisible(false)
		end
		viewer.ModelPanel:SetVisible(true)
		viewer.ModelPanel:SetWeaponModel(sweptable, Vector(1.15, 0.75, 0.5))
		viewer.m_VBG:SetVisible(true)
		if not viewer.IconDisplay then
			viewer.m_Desc:MoveBelow(viewer.m_VBG, 8)
		end
	elseif viewer.IconDisplay then
		if viewer.ModelPanel then
			viewer.ModelPanel:SetModel("")
			viewer.ModelPanel:SetVisible(false)
		end
		viewer.IconDisplay:SetVisible(true)

		local iconname = isInventoryItem and "weapon_zs_craftables" or (shoptbl and (shoptbl.SWEP or shoptbl.Model))
		local kitbl = iconname and killicon.Get(iconname) or nil
		kitbl = kitbl or killicon.Get("default")
		if kitbl then
			self:AttachKillicon(kitbl, viewer, viewer.IconDisplay, false, false)
		end

		viewer.m_VBG:SetVisible(true)
	else
		if viewer.ModelPanel then
			viewer.ModelPanel:SetModel("")
		end
		viewer.m_VBG:SetVisible(false)

		viewer.m_Desc:MoveBelow(viewer.m_Title, 20)
	end

	if not isInventoryItem and sweptable then
		if sweptable.NoDismantle then
			desctext = desctext .. "\n" .. translate.Get("arsenal_CannotDismantle")
		end
		viewer.m_Desc:SetFont("ZSBodyTextFont")
	else
		viewer.m_Desc:SetFont("ZSBodyTextFontBig")
	end

	-- 只有武器/近战类显示属性条，其余类别隐藏
	local displaystats = not sweptable or (shoptbl and shoptbl.Category ~= ITEMCAT_GUNS and shoptbl.Category ~= ITEMCAT_MELEE)
	self:ViewerStatBarUpdate(viewer, displaystats, sweptable)

	viewer.m_Desc:SetText(desctext)
	-- 无属性条时描述直接贴图标区下方，避免留出整块属性区空白
	-- （craftables 且无 IconDisplay 时图标区隐藏，改贴标题下方）
	if displaystats then
		if shoptbl and shoptbl.SWEP and self.ZSInventoryItemData[shoptbl.SWEP] and not viewer.IconDisplay then
			viewer.m_Desc:MoveBelow(viewer.m_Title, 20)
		else
			viewer.m_Desc:MoveBelow(viewer.m_VBG, 8)
		end
	else
		viewer.m_Desc:MoveBelow(viewer.ItemStats[10], 8)
	end

	if sweptable and self:HasPurchaseableAmmo(sweptable) and self.AmmoNames[string.lower(sweptable.Primary.Ammo)] then
		local lower = string.lower(sweptable.Primary.Ammo)

		viewer.m_AmmoType:SetText(self.AmmoNames[lower])
		viewer.m_AmmoType:PerformLayout()

		local ki = killicon.Get(self.AmmoIcons[lower])

		viewer.m_AmmoIcon:SetImage(ki[1])
		if ki[2] then viewer.m_AmmoIcon:SetImageColor(ki[2]) end

		viewer.m_AmmoIcon:SetVisible(true)
	else
		viewer.m_AmmoType:SetText("")
		viewer.m_AmmoIcon:SetVisible(false)
	end
end

-- ============================================================================
-- UpdateViewerAmmoDisplay - 同步查看器底部弹药按钮的数目、价格与卡片滑动条
-- ============================================================================
local function UpdateViewerAmmoDisplay(viewer, ammoItem, qty)
	if not viewer or not ammoItem then return end

	local screenscale = BetterScreenScale()
	local purb = viewer.m_AmmoB
	local purl = viewer.m_AmmoL
	local ppurbl = viewer.m_AmmoPrice
	local resolvedQty, price = GAMEMODE:GetAmmoItemPurchaseInfo(ammoItem, qty, MySelf and MySelf.ArsenalDiscount, false)
	if not resolvedQty then return end

	viewer.m_AmmoQuantity = resolvedQty
	purb.DoClick = function()
		RunPointShopBuy(ammoItem.Signature, false, viewer.m_AmmoQuantity)
	end

	purl:SetText(translate.Get("arsenal_Ammo") .. " x" .. resolvedQty)
	purl:SizeToContents()
	purl:SetPos(purb:GetWide() / 2 - purl:GetWide() / 2, purb:GetTall() * 0.34 - purl:GetTall() * 0.5)

	ppurbl:SetText(price .. translate.Get("arsenal_Points"))
	ppurbl:SizeToContents()
	ppurbl:SetPos(purb:GetWide() / 2 - ppurbl:GetWide() / 2, purb:GetTall() * 0.74 - ppurbl:GetTall() * 0.5)

	local canAfford = not (MySelf and MySelf:GetPoints() < price)
	local col = canAfford and COLOR_WHITE or COLOR_RED
	ppurbl:SetTextColor(col)
	if viewer.m_AmmoSlider then
		viewer.m_AmmoSlider.m_CantAfford = not canAfford
	end

	local cards = GAMEMODE.ArsenalAmmoCards
	local card = cards and cards[ammoItem.Signature]
	if card and card:IsValid() and card.AmmoSlider and not viewer.m_SyncingAmmo then
		card.m_SyncingAmmo = true
		card.PurchaseAmount = resolvedQty
		card.AmmoSlider:SetValue(resolvedQty)
		if card.UpdateAmmoDisplay then
			card:UpdateAmmoDisplay()
		end
		card.m_SyncingAmmo = false
	end
end

-- ============================================================================
-- ItemPanelDoClick - 物品面板点击回调
-- 选中物品并更新查看器，显示购买按钮和价格（弹药直接按滑动条数目购买）
-- ============================================================================
local function ItemPanelDoClick(self)
	local shoptbl = self.ShopTabl
	if not shoptbl then return end

	local sweptable = shoptbl.SWEP and (GAMEMODE.ZSInventoryItemData[shoptbl.SWEP] or (weapons and weapons.Get(shoptbl.SWEP)))

	if not sweptable or GAMEMODE.AlwaysQuickBuy then
		RunPointShopBuy(self.ID, self.NoPoints, self.PurchaseAmount)
		return
	end

	local viewer = self.NoPoints
		and (GAMEMODE.RemantlerInterface and GAMEMODE.RemantlerInterface.TrinketsFrame and GAMEMODE.RemantlerInterface.TrinketsFrame.Viewer)
		or (GAMEMODE.ArsenalInterface and GAMEMODE.ArsenalInterface.Viewer)
	if not viewer then return end

	for _, v in pairs(self:GetParent():GetChildren()) do
		v.On = false
	end
	self.On = true

	GAMEMODE:SupplyItemViewerDetail(viewer, sweptable, shoptbl)

	local screenscale = BetterScreenScale()
	local ammoPurchaseName = GAMEMODE:HasPurchaseableAmmo(sweptable) and GAMEMODE.AmmoToPurchaseNames[sweptable.Primary.Ammo]
	local ammoItem = ammoPurchaseName and FindItem("ps_" .. ammoPurchaseName)
	local canammo = ammoItem ~= nil
	local useWorthLayout = viewer.IconDisplay ~= nil

	local btnY = viewer:GetTall() - (useWorthLayout and 56 or 64) * screenscale
	local btnH = (useWorthLayout and 48 or 54) * screenscale
	local purb = viewer.m_PurchaseB
	if useWorthLayout then
		local halfW = math.floor((viewer:GetWide() - 24 * screenscale) * 0.48)
		purb:SetSize(canammo and halfW or math.floor(viewer:GetWide() * 0.56), btnH)
		purb:SetPos(canammo and (8 * screenscale) or ((viewer:GetWide() - purb:GetWide()) * 0.5), btnY)
	else
		purb:SetPos(canammo and viewer:GetWide() / 4 - viewer:GetWide() / 8 - 20 or viewer:GetWide() / 4, btnY)
	end
	purb.ID = self.ID
	purb.DoClick = function() RunPointShopBuy(self.ID, self.NoPoints, self.PurchaseAmount) end
	purb:SetVisible(true)

	local purl = viewer.m_PurchaseLabel
	purl:SetPos(purb:GetWide() / 2 - purl:GetWide() / 2, purb:GetTall() * 0.35 - purl:GetTall() * 0.5)
	purl:SetVisible(true)

	local ppurbl = viewer.m_PurchasePrice
	local price = self.NoPoints and math.ceil(GAMEMODE:PointsToScrap(shoptbl.Worth)) or math.floor(shoptbl.Worth * (MySelf.ArsenalDiscount or 1))
	ppurbl:SetText(price .. (self.NoPoints and translate.Get("arsenal_Scrap") or translate.Get("arsenal_Points")))
	ppurbl:SizeToContents()
	ppurbl:SetPos(purb:GetWide() / 2 - ppurbl:GetWide() / 2, purb:GetTall() * 0.75 - ppurbl:GetTall() * 0.5)
	ppurbl:SetVisible(true)

	local ammopb = viewer.m_AmmoB
	if useWorthLayout then
		local halfW = math.floor((viewer:GetWide() - 24 * screenscale) * 0.48)
		ammopb:SetSize(halfW, btnH)
		ammopb:SetPos(viewer:GetWide() - 8 * screenscale - halfW, btnY)
	else
		ammopb:SetPos(viewer:GetWide() * (3/4) - ammopb:GetWide() / 2, btnY)
	end
	ammopb:SetVisible(canammo)
	viewer.m_AmmoL:SetVisible(canammo)
	viewer.m_AmmoPrice:SetVisible(canammo)

	local ammoslider = viewer.m_AmmoSlider
	if canammo then
		ammopb.AmmoType = ammoPurchaseName
		viewer.m_AmmoItemID = ammoItem.Signature

		local card = GAMEMODE.ArsenalAmmoCards and GAMEMODE.ArsenalAmmoCards[ammoItem.Signature]
		local startQty = (card and card:IsValid() and card.PurchaseAmount) or ammoItem.AmmoAmount or 1
		if ammoslider then
			local maxQty = ammoItem.MaxPurchaseAmount or ((ammoItem.AmmoAmount or 1) * (GAMEMODE.AmmoPurchaseMaxMultiplier or 20))
			if useWorthLayout then
				ammoslider:SetSize(ammopb:GetWide(), 22 * screenscale)
				ammoslider:SetPos(viewer:GetWide() - 8 * screenscale - ammoslider:GetWide(), btnY - 26 * screenscale)
			end
			viewer.m_SyncingAmmo = true
			ammoslider:SetMin(1)
			ammoslider:SetMax(maxQty)
			if ammoslider.SetDefaultValue then
				ammoslider:SetDefaultValue(ammoItem.AmmoAmount or 1)
			end
			ammoslider:SetValue(startQty)
			viewer.m_SyncingAmmo = false
			ammoslider:SetVisible(true)
			ammoslider.OnValueChanged = function(me, val)
				local qty = math.Clamp(math.Round(tonumber(val) or (ammoItem.AmmoAmount or 1)), 1, maxQty)
				UpdateViewerAmmoDisplay(viewer, ammoItem, qty)
			end
		end
		UpdateViewerAmmoDisplay(viewer, ammoItem, startQty)
	else
		viewer.m_AmmoItemID = nil
		if ammoslider then
			ammoslider:SetVisible(false)
		end
	end
end

-- ============================================================================
-- ArsenalMenuThink - 商店菜单 Think（预留）
-- ============================================================================
local function ArsenalMenuThink(self)
end

-- ============================================================================
-- AttachKillicon - 在物品面板上附加击杀图标
-- ============================================================================
-- fit 字体缓存：同名缩放字体只创建一次。列表每次重建都会对每行走 AttachKillicon，
-- 重复 CreateFont 会使引擎字体图集失效并在渲染帧集中重建（打开/点分类卡顿尖峰）
local PinvFitFontCache = {}

function GM:AttachKillicon(kitbl, itempan, mdlframe, ammo, missing_skill)
	local function imgAdj(img, maximgx, maximgy)
		img:SizeToContents()
		local iwidth, height = img:GetSize()
		if height > maximgy then
			img:SetSize(maximgy / height * img:GetWide(), maximgy)
			iwidth, height = img:GetSize()
		end
		if iwidth > maximgx then
			img:SetWidth(maximgx)
		end

		img:Center()
	end

	if #kitbl == 2 then
		local img = vgui.Create("DImage", mdlframe)
		img:SetImage(kitbl[1])
		if kitbl[2] then
			img:SetImageColor(kitbl[2])
		end
		if missing_skill then img:SetAlpha(50) end

		imgAdj(img, mdlframe:GetWide() - 6, mdlframe:GetTall() - 3)
		if ammo then img:SetSize(img:GetWide() + 3, img:GetTall() + 3) end

		img:Center()
		itempan.m_Icon = img
	elseif #kitbl == 3 then
		local label = vgui.Create("DLabel", mdlframe)
		label:SetText(kitbl[2])
		local screenscale = BetterScreenScale()
		local isZSFont = (kitbl[1] == "zsdeathnotice" or kitbl[1] == "zsdeathnoticecs")
		local basefont = isZSFont and (kitbl[1]:match("cs$") and "csd" or "HL2MP") or nil
		local iconfont = isZSFont and (kitbl[1] .. "pa") or kitbl[1]
		-- 仅对内置 zsdeathnotice* 字体拼 "pa" 并动态缩放；外部 killicon 字体直接使用原字体名，避免拼出不存在的字体
		local ok = pcall(surface.SetFont, iconfont)
		if not ok then
			isZSFont = true
			basefont = "HL2MP"
			iconfont = "zsdeathnoticepa"
			surface.SetFont(iconfont)
		end
		local _, fh = surface.GetTextSize(kitbl[2])
		local maxh = mdlframe:GetTall() - 4
		if isZSFont and fh and fh > maxh then
			-- fit 字号按图标框高度计算，不同框高需要不同字号：字体名内嵌字号
			-- （同名同号、异名异号），缓存命中即跳过 CreateFont——既免每次重建
			-- 重复创建字体（渲染侧卡顿源），又避免不同尺寸图标共用一个字号导致错位
			local fitpx = math.max(8, math.ceil(72 * screenscale * maxh / fh))
			local fitBase = ok and kitbl[1] or "zsdeathnotice"
			local fitfont = fitBase .. "pafit" .. fitpx
			if not PinvFitFontCache[fitfont] then
				surface.CreateFont(fitfont, {font = basefont, size = fitpx, weight = 100, antialias = true})
				PinvFitFontCache[fitfont] = true
			end
			iconfont = fitfont
		end
		label:SetFont(iconfont)
		label:SetTextColor(kitbl[3] or color_white)
		label:SizeToContents()
		-- 与材质图标一致：绝对居中（原为中下对齐+Dock，导致字体图标位置偏移）
		label:SetContentAlignment(5)
		label:SetPos((mdlframe:GetWide() - label:GetWide()) / 2, (mdlframe:GetTall() - label:GetTall()) / 2)
		itempan.m_Icon = label
	end

	if missing_skill then
		local img = vgui.Create("DImage", mdlframe)
		img:SetImage("zombiesurvival/padlock.png")
		img:SetImageColor(Color(255, 30, 30))
		imgAdj(img, mdlframe:GetWide(), mdlframe:GetTall())

		img:Center()
		itempan.m_Padlock = img
	end
end

-- ============================================================================
-- AddShopItem - 向商店列表中添加物品面板（Worth 卡片样式 + 弹药滑动条）
-- ============================================================================
---@param list Panel
---@param i number
---@param tab table
---@param issub boolean|nil
---@param nopointshop boolean|nil
---@return Panel
function GM:AddShopItem(list, i, tab, issub, nopointshop)
	local screenscale = BetterScreenScale()

	local nottrinkets = tab.Category ~= ITEMCAT_TRINKETS
	local isammo = tab.AmmoAmount and tab.AmmoAmount > 0
	local missing_skill = tab.SkillRequirement and not MySelf:IsSkillActive(tab.SkillRequirement)
	local colW = (list.GetColWide and list:GetColWide() and list:GetColWide() > 0) and list:GetColWide() or (280 * screenscale)
	local wid = math.max(180 * screenscale, colW - 4 * screenscale)
	local hei = (nottrinkets and (isammo and 96 or 88) or 60) * screenscale

	local itempan = vgui.Create("DButton")
	itempan:SetText("")
	itempan:SetSize(wid, hei)
	itempan.ID = tab.Signature or i
	itempan.NoPoints = nopointshop
	itempan.ShopTabl = tab
	itempan.m_MissingSkill = missing_skill
	itempan.Think = ItemPanelThink
	itempan.Paint = ItemPanelPaint
	itempan.DoClick = ItemPanelDoClick
	itempan.DoRightClick = function()
		local menu = DermaMenu(itempan)
		menu:AddOption("Buy", function() RunPointShopBuy(itempan.ID, itempan.NoPoints, itempan.PurchaseAmount) end)
		menu:Open()
	end
	if tab.Description then
		itempan:SetTooltip(tab.Description)
	end
	list:AddItem(itempan)

	if isammo then
		itempan.PurchaseAmount = tab.AmmoAmount
		itempan.m_IsAmmoCard = true
	end

	-- 弹药图标（位于价格右侧，与 Worth 卡片右上角排布一致）
	local ammoicon
	local ammooffset = 0
	local sweptable = tab.SWEP and (self.ZSInventoryItemData[tab.SWEP] or (weapons and weapons.Get(tab.SWEP)))
	if sweptable and sweptable.Primary and sweptable.Primary.Ammo and self.AmmoIcons then
		local lower = string.lower(sweptable.Primary.Ammo)
		local ammoIconName = self.AmmoIcons[lower]
		local ki = ammoIconName and killicon.Get(ammoIconName)
		if ki then
			ammoicon = vgui.Create("DImage", itempan)
			ammoicon:SetSize(20 * screenscale, 20 * screenscale)
			ammoicon:SetImage(ki[1])
			if ki[2] then ammoicon:SetImageColor(ki[2]) end
			ammoicon:SetPos(wid - 8 * screenscale - ammoicon:GetWide(), 6 * screenscale)
			ammooffset = ammoicon:GetWide() + 4 * screenscale
			itempan.AmmoIcon = ammoicon
		end
	end

	local iconW = 0
	if nottrinkets then
		local mdlframe = vgui.Create("DPanel", itempan)
		iconW = isammo and math.min(64 * screenscale, wid * 0.24) or math.min(96 * screenscale, wid * 0.30)
		local iconH = isammo and (42 * screenscale) or (52 * screenscale)
		mdlframe:SetSize(iconW, iconH)
		mdlframe:SetPos(8 * screenscale, isammo and (6 * screenscale) or ((hei - iconH) * 0.5))
		mdlframe:SetMouseInputEnabled(false)
		mdlframe.Paint = function() end
		itempan.ModelFrame = mdlframe

		local kitbl = killicon.Get(self.ZSInventoryItemData[tab.SWEP] and "weapon_zs_craftables" or tab.SWEP or tab.Model)
		if kitbl then
			self:AttachKillicon(kitbl, itempan, mdlframe, tab.Category == ITEMCAT_AMMO, missing_skill)
		end
	end

	local counterW = 0
	if tab.SWEP or tab.Countables then
		local counter = vgui.Create("ItemAmountCounter", itempan)
		counter:SetItemID(i)
		if counter.SizeToContents then counter:SizeToContents() end
		itempan.ItemCounter = counter
		counterW = (counter.GetWide and counter:GetWide() or 0) + 6 * screenscale
	end

	local pricelabel = EasyLabel(itempan, "", "ZS2DFontHarmonySmallS")
	if missing_skill then
		pricelabel:SetTextColor(COLOR_RED)
		pricelabel:SetText(GAMEMODE.Skills[tab.SkillRequirement].Name)
	else
		local _, cost = GetItemPurchaseDisplay(tab, itempan.PurchaseAmount, nopointshop)
		pricelabel:SetText(tostring(cost)..(nopointshop and translate.Get("arsenal_Scrap") or translate.Get("arsenal_Points")))
	end
	pricelabel:SizeToContents()
	local priceX = wid - pricelabel:GetWide() - 8 * screenscale - ammooffset
	pricelabel:SetPos(priceX, 6 * screenscale)
	itempan.PriceLabel = pricelabel

	if tab.MaxStock then
		local stocklabel = EasyLabel(itempan, translate.Get("arsenal_StockRemaining"):format(tab.MaxStock), "ZS2DFontHarmonySmallS")
		stocklabel:SizeToContents()
		stocklabel:SetPos(wid - stocklabel:GetWide() - 8 * screenscale, hei * 0.48 - stocklabel:GetTall() * 0.5)
		itempan.StockLabel = stocklabel
	end

	local namelab = EasyLabel(itempan, tab.Name or "", "ZS2DFontHarmonySmallS", COLOR_WHITE)
	namelab:SetWrap(true)
	namelab:SetMultiline(true)
	namelab:SetAutoStretchVertical(false)
	namelab:SetContentAlignment(4)
	if missing_skill then
		namelab:SetAlpha(30)
	end
	itempan.NameLabel = namelab

	local nameX = nottrinkets and (8 * screenscale + iconW + 8 * screenscale) or (8 * screenscale)
	local nameW
	if isammo then
		nameW = math.max(60 * screenscale, priceX - nameX - 6 * screenscale)
		namelab:SetPos(nameX, 8 * screenscale)
		namelab:SetSize(nameW, 42 * screenscale)
	elseif nottrinkets then
		nameW = math.max(72 * screenscale, priceX - nameX - 6 * screenscale - counterW)
		namelab:SetPos(nameX, 24 * screenscale)
		namelab:SetSize(nameW, hei - 28 * screenscale)
		if itempan.ItemCounter then
			itempan.ItemCounter:SetPos(nameX + nameW + 4 * screenscale, (hei - itempan.ItemCounter:GetTall()) * 0.5)
		end
	else
		nameW = math.max(72 * screenscale, priceX - nameX - 6 * screenscale - counterW)
		namelab:SetPos(nameX, 26 * screenscale)
		namelab:SetSize(nameW, hei - 30 * screenscale)
		if itempan.ItemCounter then
			itempan.ItemCounter:SetPos(nameX + nameW + 4 * screenscale, (hei - itempan.ItemCounter:GetTall()) * 0.5)
		end
	end

	if missing_skill or (tab.NoClassicMode and self:IsClassicMode()) or (tab.NoZombieEscape and self.ZombieEscape) then
		itempan:SetAlpha(120)
	end

	if not nottrinkets and tab.SubCategory then
		local catlabel = EasyLabel(itempan, GAMEMODE.ItemSubCategories[tab.SubCategory], "zs_wortharsenal", Color(215, 225, 235))
		catlabel:SizeToContents()
		catlabel:SetPos(8 * screenscale, 6 * screenscale)
	end

	-- 弹药卡片内嵌滑动条：拖动实时更新购买数目与换算价格
	if isammo then
		local baseAmt = tab.AmmoAmount
		local maxAmt = tab.MaxPurchaseAmount or (baseAmt * (self.AmmoPurchaseMaxMultiplier or 20))
		local slider = CreateWorthAmmoSlider(itempan, 1, maxAmt, baseAmt, screenscale, 32 * screenscale, 46 * screenscale)
		slider:SetPos(8 * screenscale, 56 * screenscale)
		slider:SetWide(wid - 16 * screenscale)

		itempan.UpdateAmmoDisplay = function(me)
			local qty, cost, displayName = GetItemPurchaseDisplay(tab, me.PurchaseAmount, me.NoPoints)
			if not qty then return end
			me.PurchaseAmount = qty
			me.m_LastDiscount = MySelf and MySelf.ArsenalDiscount or 1
			me.NameLabel:SetText(displayName)
			if not me.m_MissingSkill then
				me.PriceLabel:SetText(tostring(cost) .. (me.NoPoints and translate.Get("arsenal_Scrap") or translate.Get("arsenal_Points")))
				me.PriceLabel:SizeToContents()
				local px = wid - me.PriceLabel:GetWide() - 8 * screenscale - ammooffset
				me.PriceLabel:SetPos(px, 6 * screenscale)
				me.NameLabel:SetWide(math.max(60 * screenscale, px - nameX - 6 * screenscale))
			end
			local able = CanBuy(tab, me)
			me.m_LastAbleToBuy = able
			local col = able and COLOR_WHITE or COLOR_RED
			me.NameLabel:SetTextColor(col)
			if not me.m_MissingSkill then
				me.PriceLabel:SetTextColor(col)
			end
			if me.AmmoSlider then
				me.AmmoSlider.m_CantAfford = not able
			end
		end

		slider.OnValueChanged = function(me, val)
			if itempan.m_SyncingAmmo then return end
			local qty = math.Clamp(math.Round(tonumber(val) or baseAmt), 1, maxAmt)
			itempan.PurchaseAmount = qty
			itempan:UpdateAmmoDisplay()

			local viewer = (not nopointshop) and GAMEMODE.ArsenalInterface and GAMEMODE.ArsenalInterface:IsValid() and GAMEMODE.ArsenalInterface.Viewer
			if viewer and viewer.m_AmmoSlider and viewer.m_AmmoSlider:IsVisible() and viewer.m_AmmoItemID == itempan.ID then
				viewer.m_SyncingAmmo = true
				viewer.m_AmmoSlider:SetValue(qty)
				viewer.m_SyncingAmmo = false
				UpdateViewerAmmoDisplay(viewer, tab, qty)
			end
		end

		itempan.AmmoSlider = slider
		itempan:UpdateAmmoDisplay()
		if not nopointshop then
			self.ArsenalAmmoCards = self.ArsenalAmmoCards or {}
			self.ArsenalAmmoCards[itempan.ID] = itempan
		end
	end

	return itempan
end

-- ============================================================================
-- ConfigureMenuTabs - 配置菜单属性的标签按钮样式和行为
-- ============================================================================
function GM:ConfigureMenuTabs(tabs, tabhei, callback)
	local screenscale = BetterScreenScale()

	for _, tab in pairs(tabs) do
		tab:SetFont(screenscale > 0.85 and "ZSHUDFontTiny" or "DefaultFontAA")
		tab.GetTabHeight = function()
			return tabhei
		end
		tab.PerformLayout = function(me)
			me:ApplySchemeSettings()

			if not me.Image then return end
			me.Image:SetPos(7, me:GetTabHeight()/2 - me.Image:GetTall()/2 + 3)
			me.Image:SetImageColor(Color(255, 255, 255, not me:IsActive() and 155 or 255))
		end
		tab.DoClick = function(me)
			me:GetPropertySheet():SetActiveTab(me)

			if callback then callback(tab) end
		end
	end
end

-- ============================================================================
-- ZSItemStatBar - 武器属性条组件
-- 显示伤害、射速等属性的横向对比条
-- ============================================================================
local PANEL = {}

PANEL.Stat = 50
PANEL.StatMin = 0
PANEL.StatMax = 100
PANEL.BadHigh = false
PANEL.LerpStat = 50

function PANEL:Init()
	self:SetMouseInputEnabled(false)
	self:SetKeyboardInputEnabled(false)
end

local matGradientLeft = CreateMaterial("gradient-l", "UnlitGeneric", {["$basetexture"] = "vgui/gradient-l", ["$vertexalpha"] = "1", ["$vertexcolor"] = "1", ["$ignorez"] = "1", ["$nomip"] = "1"})

-- ============================================================================
-- Paint - 绘制属性渐变条
-- ============================================================================
function PANEL:Paint(w, h)
	self.LerpStat = Lerp(FrameTime() * 4, self.LerpStat, self.Stat)
	local progress = math.Clamp((self.StatMax - self.LerpStat)/(self.StatMax - self.StatMin), 0, 1)
	if not self.BadHigh then
		progress = 1 - progress
	end

	local barh = math.max(2, h)

	surface.SetDrawColor(0, 0, 0, 220)
	surface.DrawRect(0, 0, w, barh)
	surface.SetDrawColor(250, 250, 250, 20)
	surface.DrawRect(math.min(w * 0.95, w * progress), 0, 1, barh)
	surface.SetDrawColor(200 * (1 - progress), 200 * progress, 10, 160)
	surface.SetMaterial(matGradientLeft)
	surface.DrawTexturedRect(0, 0, w * progress, barh - 1)
end
vgui.Register("ZSItemStatBar", PANEL, "Panel")

local function createViewerModelPanel(vbg, style, screenscale)
	local modelpanel = vgui.Create("DModelPanelEx", vbg)
	if style then
		modelpanel:SetPos(8 * screenscale, 50 * screenscale)
		modelpanel:SetSize(vbg:GetWide() - 16 * screenscale, vbg:GetTall() - 74 * screenscale)
		modelpanel:SetVisible(false)
	else
		modelpanel:Dock(FILL)
	end
	modelpanel:SetModel("")
	modelpanel:AutoCam()
	modelpanel:SetDirectionalLight(BOX_TOP, Color(100, 255, 100))
	modelpanel:SetDirectionalLight(BOX_FRONT, Color(255, 100, 100))
	return modelpanel
end

-- ============================================================================
-- CreateItemViewerGenericElems - 创建物品查看器的通用 UI 元素
-- 包括标题、弹药类型、弹药图标、模型面板、描述、统计条
-- ============================================================================
function GM:CreateItemViewerGenericElems(viewer, style)
	local screenscale = BetterScreenScale()

	local vtitle = EasyLabel(viewer, "", "ZSHUDFontSmaller", COLOR_GRAY)
	vtitle:SetContentAlignment(2)
	vtitle:SetSize(viewer:GetWide(), 40 * screenscale)
	vtitle:SetWrap(true)
	vtitle:SetMultiline(true)
	vtitle:SetAutoStretchVertical(true)
	viewer.m_Title = vtitle

	local vammot = EasyLabel(viewer, "", "ZSBodyTextFontBig", COLOR_GRAY)
	vammot:SetContentAlignment(2)
	vammot:SetSize(viewer:GetWide(), 16 * screenscale)
	vammot:MoveBelow(vtitle, 20)
	vammot:CenterHorizontal(0.35)
	viewer.m_AmmoType = vammot

	local vammoi = vgui.Create("DImage", viewer)
	vammoi:SetSize(40 * screenscale, 40 * screenscale)
	vammoi:MoveBelow(vtitle, 8)
	vammoi:CenterHorizontal(0.7)
	viewer.m_AmmoIcon = vammoi

	local vbg = vgui.Create("DPanel", viewer)
	vbg:SetSize(240 * screenscale, 140 * screenscale)
	vbg:CenterHorizontal()
	vbg:MoveBelow(vammot, 24)
	vbg:SetBackgroundColor(Color(0, 0, 0, 255))
	vbg:SetVisible(false)
	viewer.m_VBG = vbg

	if style then
		local iconWidth = style.iconW <= 1 and viewer:GetWide() * style.iconW or style.iconW * screenscale
		vbg:SetSize(iconWidth, style.iconH * screenscale)
		vbg:CenterHorizontal()
		vbg:SetBackgroundColor(Color(0, 0, 0, 150))
		-- 标题/弹药类型已移入 vbg 内部，上移 vbg 消除初始布局（vtitle+vammot）留下的顶部空隙
		vbg:AlignTop(8)
	end

	if style then
		local bx, by = vbg:GetPos()
		if style.titleFont then
			vtitle:SetFont(style.titleFont)
		end
		vtitle:SetPos(bx + 8 * screenscale, by + 6 * screenscale)
		vtitle:SetSize(vbg:GetWide() - 16 * screenscale, 42 * screenscale)
		vtitle:SetWrap(true)
		vtitle:SetMultiline(true)
		vtitle:SetAutoStretchVertical(false)
		vtitle:SetContentAlignment(4)
		vtitle:SetTextInset(0, 0)
		vtitle:SetZPos(10)

		vammot:SetPos(bx + 8 * screenscale, by + vbg:GetTall() - 20 * screenscale)
		vammot:SetSize(vbg:GetWide() - 48 * screenscale, 16 * screenscale)
		vammot:SetContentAlignment(6)
		vammot:SetTextInset(0, 0)
		vammot:SetZPos(10)

		vammoi:SetSize(24 * screenscale, 24 * screenscale)
		vammoi:SetPos(bx + vbg:GetWide() - 32 * screenscale, by + vbg:GetTall() - 28 * screenscale)
		vammoi:SetZPos(10)

		local icondisplay = vgui.Create("DPanel", vbg)
		icondisplay:SetPos(8 * screenscale, 50 * screenscale)
		icondisplay:SetSize(vbg:GetWide() - 16 * screenscale, vbg:GetTall() - 74 * screenscale)
		icondisplay.Paint = function() end
		viewer.IconDisplay = icondisplay
		viewer.ModelPanel = createViewerModelPanel(vbg, style, screenscale)
	else
		viewer.ModelPanel = createViewerModelPanel(vbg, nil, screenscale)
	end

	local itemdesc = vgui.Create("DLabel", viewer)
	itemdesc:SetFont("ZSBodyTextFont")
	itemdesc:SetTextColor(COLOR_GRAY)
	itemdesc:SetMultiline(true)
	itemdesc:SetWrap(true)
	itemdesc:SetAutoStretchVertical(true)
	itemdesc:SetTextInset(0, 0)
	itemdesc:SetWide(viewer:GetWide() - 16)
	itemdesc:CenterHorizontal()
	itemdesc:SetText("")
	itemdesc:MoveBelow(vbg, 8)
	viewer.m_Desc = itemdesc

	local itemstats, itemsbs, itemsvs = {}, {}, {}
	for i = 1, 10 do
		local itemstat = vgui.Create("DLabel", viewer)
		itemstat:SetFont("ZSBodyTextFont")
		itemstat:SetTextColor(COLOR_GRAY)
		itemstat:SetWide(viewer:GetWide() * 0.35)
		itemstat:SetText("")
		itemstat:CenterHorizontal(0.2)
		itemstat:SetContentAlignment(4)
		
		local itemsb = vgui.Create("ZSItemStatBar", viewer)
		itemsb:SetWide(viewer:GetWide() * 0.35)
		itemsb:SetTall(6 * screenscale)
		itemsb:CenterHorizontal(0.55)
		itemsb:SetVisible(false)
		
		local itemsv = vgui.Create("DLabel", viewer)
		itemsv:SetFont("ZSBodyTextFont")
		itemsv:SetTextColor(COLOR_GRAY)
		itemsv:SetWide(viewer:GetWide() * 0.3)
		itemsv:SetText("")
		itemsv:CenterHorizontal(0.85)
		itemsv:SetContentAlignment(6)
		
		if style then
			-- 新样式布局
			local _, vbgY = vbg:GetPos()
			local rowy = vbgY + vbg:GetTall() + style.iconGap * screenscale + (i - 1) * style.statRowH * screenscale
			-- 视觉分组：从 groupStart 行起额外下移并绘制分组线
			if style.groupStart and i >= style.groupStart then
				rowy = rowy + style.groupGap * screenscale
			end
			
			-- 设置标题样式
			if style.titleFont then
				vtitle:SetFont(style.titleFont)
			end
			if style.titleColor then
				vtitle:SetTextColor(style.titleColor)
			end
			
			-- 属性文字加大（原 15px 过小），数值列加宽避免显示不全
			itemstat:SetFont("zs_wortharsenal")
			itemsv:SetFont("zs_wortharsenal")
			itemstat:SetTextInset(0, 0)
			itemsv:SetTextInset(0, 0)
			
			-- 设置统计条高度
			itemsb:SetTall(style.barTall * screenscale)
			
			-- 分组分隔线（仅在显示武器属性条时可见，空状态不悬空横线）
			if style.groupStart and i == style.groupStart then
				local gline = vgui.Create("DPanel", viewer)
				gline:SetPos(8 * screenscale, rowy - style.groupGap * screenscale * 0.5 - 1)
				gline:SetSize(viewer:GetWide() - 16 * screenscale, 1)
				gline:SetVisible(false)
				gline.Paint = function(self, w, h)
					surface.SetDrawColor(255, 255, 255, 70)
					surface.DrawRect(0, 0, w, h)
				end
				viewer.StatGroupLine = gline
			end
			
			-- 设置位置
			itemstat:SetPos(8 * screenscale, rowy)
			itemstat:SetWide(viewer:GetWide() * 0.28)
			
			local barx = viewer:GetWide() * 0.40
			local bary = rowy + (style.statRowH * screenscale - itemsb:GetTall()) / 2
			itemsb:SetPos(barx, bary)
			itemsb:SetWide(viewer:GetWide() * 0.30)
			
			local valx = viewer:GetWide() - 8 * screenscale - viewer:GetWide() * 0.24
			itemsv:SetPos(valx, rowy)
			itemsv:SetWide(viewer:GetWide() * 0.24)
			
			-- 分隔符
			if style.separator then
				local separator = vgui.Create("DLabel", viewer)
				separator:SetFont("ZSBodyTextFont")
				separator:SetText("-----")
				separator:SetTextColor(Color(110, 110, 110, 200))
				separator:SetPos(viewer:GetWide() * 0.30, rowy + 2)
				separator:SetWide(viewer:GetWide() * 0.07)
				separator:SetContentAlignment(5)
			end
		else
			-- 旧样式布局（保持向后兼容）
			itemstat:MoveBelow(i == 1 and vbg or itemstats[i-1], (i == 1 and 140 or 6) * screenscale)
			
			itemsb:MoveBelow(i == 1 and vbg or itemstats[i-1], ((i == 1 and 140 or 6) + 5) * screenscale)
			
			itemsv:MoveBelow(i == 1 and vbg or itemstats[i-1], (i == 1 and 140 or 6) * screenscale)
		end
		
		table.insert(itemstats, itemstat)
		table.insert(itemsbs, itemsb)
		table.insert(itemsvs, itemsv)
	end
	viewer.ItemStats = itemstats
	viewer.ItemStatValues = itemsvs
	viewer.ItemStatBars = itemsbs
end

-- 菜单类型常量
MENU_POINTSHOP = 1
MENU_WORTH = 2
MENU_REMANTLER = 3

-- ============================================================================
-- StyleWorthTabScroller - 将 DPropertySheet 顶部标签栏统一为 Worth 等宽绿线样式
-- ============================================================================
local function StyleWorthTabScroller(frame, propertysheet, tabs, tabhei, tabrowx, tabrowy, tabroww)
	propertysheet.tabScroller:SetOverlap(0)

	local tabsrc = propertysheet.tabScroller
	tabsrc:Dock(0)
	tabsrc:SetParent(frame)
	tabsrc:SetPos(tabrowx, tabrowy)
	tabsrc:SetSize(tabroww, tabhei)

	local tabFont = "weapon_name_ssp_small"
	local equalW = math.floor(tabroww / math.max(1, #tabs))

	local function CalcMaxW(font)
		surface.SetFont(font)
		local maxw = 0
		for _, tab in pairs(tabs) do
			maxw = math.max(maxw, math.ceil(surface.GetTextSize(tab:GetText())) + 36)
		end
		return maxw
	end

	local maxW = CalcMaxW(tabFont)
	local confTbl = ZSFont and ZSFont.GetConfig and ZSFont.GetConfig()
	local conf = confTbl and confTbl["weapon_name_ssp_small"]
	if conf and maxW > equalW then
		local size = conf.size
		while maxW > equalW and size > 12 do
			size = size - 2
			tabFont = "weapon_name_ssp_small_tab" .. size
			surface.CreateFont(tabFont, { font = conf.font, size = size, weight = conf.weight, extended = conf.extended, antialias = conf.antialias })
			maxW = CalcMaxW(tabFont)
		end
	end

	for _, tab in pairs(tabs) do
		tab:SetFont(tabFont)
		local baseapply = tab.ApplySchemeSettings
		tab.ApplySchemeSettings = function(me)
			if baseapply then baseapply(me) end
			me:SetWide(equalW)
		end

		tab.PerformLayout = function(me)
			me:ApplySchemeSettings()
			if me.Image then
				me.Image:SetVisible(true)
				me.Image:SetSize(12, 12)
				me.Image:SetImageColor(Color(255, 255, 255, me:IsActive() and 255 or 215))
			end
		end

		tab.Paint = function(me, w, h)
			local active = me:IsActive()
			if active then
				surface.SetDrawColor(50, 255, 50, 255)
				surface.DrawRect(0, h - 3, w, 3)
			elseif me.Hovered then
				draw.RoundedBox(2, 0, 0, w, h, Color(255, 255, 255, 16))
			end

			local textcol = active and Color(255, 255, 255, 255) or (me.Hovered and Color(255, 255, 255, 245) or Color(235, 238, 245, 215))
			surface.SetFont(me:GetFont())
			local textWidth = surface.GetTextSize(me:GetText())
			local iconWidth = me.Image and me.Image:IsValid() and me.Image:IsVisible() and me.Image:GetWide() + 4 or 0
			local startX = (w - textWidth - iconWidth) * 0.5
			if iconWidth > 0 then
				me.Image:SetPos(startX, h * 0.5 - me.Image:GetTall() * 0.5)
			end
			draw.SimpleText(me:GetText(), me:GetFont(), startX + iconWidth, h * 0.5, textcol, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

			return true
		end
	end
end

-- ============================================================================
-- CreateItemInfoViewer - 创建物品信息查看器框架
-- ============================================================================
---@param frame Panel
---@param propertysheet Panel
---@param topspace Panel
---@param bottomspace Panel
---@param menutype number
---@param viewerWidth number|nil
---@param tabHeight number|nil
function GM:CreateItemInfoViewer(frame, propertysheet, topspace, bottomspace, menutype, viewerWidth, tabHeight)
	local __, topy = topspace:GetPos()
	local ___, boty = bottomspace:GetPos()
	local screenscale = BetterScreenScale()

	local worthmenu = menutype == MENU_WORTH
	local pointshop = menutype == MENU_POINTSHOP
	local remantler = menutype == MENU_REMANTLER
	local worthstyle = worthmenu or pointshop

	local viewer = vgui.Create("DPanel", frame)

	viewer:SetPaintBackground(false)
	if worthstyle then
		viewer.Paint = function(self, w, h)
			draw.RoundedBox(4, 0, 0, w, h, Color(0, 0, 0, 110))
		end
	end
	local viewerwid
	if remantler then
		viewerwid = frame:GetWide() * 0.40
	elseif worthstyle then
		viewerwid = viewerWidth or frame:GetWide() * 0.30
	else
		viewerwid = frame:GetWide() - propertysheet:GetWide() - 16 * screenscale
	end
	viewer:SetSize(viewerwid, boty - topy - 8 - topspace:GetTall())

	viewer:MoveBelow(topspace, 4)
	if worthstyle then
		viewer:AlignRight(8 * (pointshop and screenscale or 1))
		if tabHeight then
			local x, y = viewer:GetPos()
			viewer:SetPos(x, y + tabHeight + 2)
			viewer:SetTall(viewer:GetTall() - tabHeight - 2)
		end
	else
		viewer:Dock(RIGHT)
	end
	frame.Viewer = viewer

	-- 价值菜单与积分商店统一使用深色玻璃样式表（积分商店底部预留购买/弹药区高度）
	local viewerstyle
	if worthstyle then
		local lowResPointShop = pointshop and (viewer:GetTall() / screenscale) < 620
		viewerstyle = {
			titleFont = "ZSHUDFontTiny",
			titleColor = COLOR_WHITE,
			-- 使用 3D 第三人称模型（含 WElements），无模型物品回退 2D 图标
			iconW = 0.96, -- 图标宽度（相对于查看器宽度的比例）
			iconH = worthmenu and 300 or (lowResPointShop and 180 or 240), -- 图标高度
			iconGap = 12, -- 图标与属性条之间的间距
			statRowH = worthmenu and 24 or (lowResPointShop and 19 or 22), -- 每行属性条高度
			barTall = 8, -- 属性条高度
			separator = false,
			groupStart = 8,  -- 第 8 行（精度/机动组）前插入视觉分组
			groupGap = lowResPointShop and 8 or 12,
		}
	end
	self:CreateItemViewerGenericElems(viewer, viewerstyle)

	local function paintActionButton(baseCol, hoverCol, downCol)
		return function(self, w, h)
			local col = baseCol
			if self.Depressed then
				col = downCol
			elseif self.Hovered then
				col = hoverCol
			end
			draw.RoundedBox(4, 0, 0, w, h, col)
			if self.Hovered then
				draw.RoundedBox(4, 1, 1, w - 2, h - 2, Color(255, 255, 255, 22))
			end
			return true
		end
	end

	-- 购买按钮
	local purchaseb = vgui.Create("DButton", viewer)
	purchaseb:SetText("")
	purchaseb:SetSize(viewer:GetWide() / 2, (pointshop and 48 or 54) * screenscale)
	purchaseb:SetVisible(false)
	if pointshop then
		purchaseb.Paint = paintActionButton(Color(35, 75, 35, 210), Color(50, 110, 50, 235), Color(70, 150, 70, 255))
	end
	viewer.m_PurchaseB = purchaseb

	local namelab = EasyLabel(purchaseb, translate.Get("arsenal_Purchase"), "ZSBodyTextFontBig", COLOR_WHITE)
	namelab:SetVisible(false)
	viewer.m_PurchaseLabel = namelab

	local pricelab = EasyLabel(purchaseb, "", "ZSBodyTextFont", COLOR_WHITE)
	pricelab:SetVisible(false)
	viewer.m_PurchasePrice = pricelab

	-- 弹药购买按钮（配合查看器内的弹药滑动条）
	local ammopb = vgui.Create("DButton", viewer)
	ammopb:SetText("")
	ammopb:SetSize(viewer:GetWide() / 4, (pointshop and 48 or 54) * screenscale)
	ammopb:SetVisible(false)
	if pointshop then
		ammopb.Paint = paintActionButton(Color(38, 52, 72, 210), Color(52, 75, 105, 235), Color(70, 100, 140, 255))
	end
	viewer.m_AmmoB = ammopb

	namelab = EasyLabel(ammopb, translate.Get("arsenal_Ammo"), "ZSBodyTextFontBig", COLOR_WHITE)
	namelab:SetVisible(false)
	viewer.m_AmmoL = namelab

	pricelab = EasyLabel(ammopb, "", "ZSBodyTextFont", COLOR_WHITE)
	pricelab:SetVisible(false)
	viewer.m_AmmoPrice = pricelab

	if pointshop then
		local ammoslider = CreateWorthAmmoSlider(viewer, 1, 100, 1, screenscale, 22 * screenscale, 42 * screenscale)
		ammoslider:SetVisible(false)
		viewer.m_AmmoSlider = ammoslider
	end
end

-- ============================================================================
-- OpenArsenalMenu - 打开积分商店主窗口（对齐初始 Worth 商店视觉与交互）
-- ============================================================================
function GM:OpenArsenalMenu()
	if self.ArsenalInterface and self.ArsenalInterface:IsValid() then
		arsenalBlurReady = false
		self.ArsenalInterface:SetVisible(true)
		self.ArsenalInterface:SetAlpha(0)
		self.ArsenalInterface:AlphaTo(255, 0.15, 0)
		self.ArsenalInterface:CenterMouse()
		return
	end

	arsenalBlurReady = false
	self.ArsenalAmmoCards = {}

	local screenscale = BetterScreenScale()
	local wid, hei = ScrW() * 0.667, ScrH() * 0.833
	local tabhei = 30 * screenscale
	local panelgap = 8 * screenscale

	-- 创建主窗口框架（ALT 背包同款毛玻璃 + 深色暗化底）
	local frame = vgui.Create("DFrame")
	frame:SetSize(wid, hei)
	frame:Center()
	frame:SetDeleteOnClose(false)
	frame:SetTitle(" ")
	frame:SetDraggable(false)
	if frame.btnMinim and frame.btnMinim:IsValid() then frame.btnMinim:SetVisible(false) end
	if frame.btnMaxim and frame.btnMaxim:IsValid() then frame.btnMaxim:SetVisible(false) end
	if frame.btnClose and frame.btnClose:IsValid() then frame.btnClose:SetZPos(100) end
	frame.Paint = function(me, w, h)
		if arsenalBlurReady and arsenalBlurMat then
			local x, y = me:LocalToScreen(0, 0)
			local sw, sh = ScrW(), ScrH()
			surface.SetMaterial(arsenalBlurMat)
			surface.SetDrawColor(255, 255, 255, 255)
			surface.DrawTexturedRectUV(0, 0, w, h, x / sw, y / sh, (x + w) / sw, (y + h) / sh)
		end
		-- DrawTexturedRectUV 后必须用 draw.NoTexture/draw.RoundedBox 解除纹理绑定，否则暗化层带材质发亮失效
		draw.RoundedBox(0, 0, 0, w, h, colBlurFrameDim)
		surface.SetDrawColor(colBlurFrameBorder)
		surface.DrawOutlinedRect(0, 0, w, h, 1)
	end
	frame.CenterMouse = ArsenalMenuCenterMouse
	frame.Think = ArsenalMenuThink
	self.ArsenalInterface = frame

	-- 顶部空间：左快速购买开关、中标题/副标题、右 Worth 菜单按钮
	local topspace = vgui.Create("DPanel", frame)
	topspace:SetWide(wid - panelgap * 2)
	topspace:SetPaintBackground(false)

	local title = EasyLabel(topspace, translate.Get("arsenal_PointsShopTitle"), "ZS2DFontHarmonyMiddleS", COLOR_WHITE)
	title:CenterHorizontal()
	local subtitle = EasyLabel(topspace, translate.Get("arsenal_PointsShopSubtitle"), "zs_wortharsenal", Color(195, 200, 205))
	subtitle:CenterHorizontal()
	subtitle:MoveBelow(title, 2)

	local _, y = subtitle:GetPos()
	topspace:SetTall(math.max(54 * screenscale, y + subtitle:GetTall() + 6))
	topspace:AlignTop(8)
	topspace:CenterHorizontal()

	-- 快速购买开关（iOS 风格圆角胶囊开关 + 说明标签）
	local QuickBuyButton = vgui.Create("DCheckBox", topspace)
	QuickBuyButton:SetSize(38 * screenscale, 18 * screenscale)
	QuickBuyButton:SetPos(0, math.floor((topspace:GetTall() - QuickBuyButton:GetTall()) * 0.5))
	QuickBuyButton:SetText("")
	QuickBuyButton:SetTooltip(translate.Get("Option_AlwaysQuickBuy"))
	QuickBuyButton.DoClick = quickbuyDoClick
	QuickBuyButton:SetConVar("zs_alwaysquickbuy")

	local convar_state = GetConVar("zs_alwaysquickbuy"):GetBool()
	QuickBuyButton:SetValue(convar_state)
	QuickBuyButton.animProgress = QuickBuyButton:GetChecked() and 1 or 0
	QuickBuyButton.lastAnimTime = CurTime()
	QuickBuyButton.Paint = function(self, w, h)
		local checked = self:GetChecked()
		local targetProgress = checked and 1 or 0
		local deltaTime = CurTime() - self.lastAnimTime
		self.lastAnimTime = CurTime()
		self.animProgress = Lerp(deltaTime * 12, self.animProgress, targetProgress)

		local padding = 2
		local knobSize = h - padding * 2

		local COLOR_TRACK_OFF = Color(70, 75, 85, 220)
		local COLOR_TRACK_ON = Color(50, 205, 80, 230)
		local COLOR_KNOB_OFF = Color(190, 195, 205, 255)
		local COLOR_KNOB_ON = Color(255, 255, 255, 255)

		local trackColor = Color(
			Lerp(self.animProgress, COLOR_TRACK_OFF.r, COLOR_TRACK_ON.r),
			Lerp(self.animProgress, COLOR_TRACK_OFF.g, COLOR_TRACK_ON.g),
			Lerp(self.animProgress, COLOR_TRACK_OFF.b, COLOR_TRACK_ON.b)
		)
		local knobColor = Color(
			Lerp(self.animProgress, COLOR_KNOB_OFF.r, COLOR_KNOB_ON.r),
			Lerp(self.animProgress, COLOR_KNOB_OFF.g, COLOR_KNOB_ON.g),
			Lerp(self.animProgress, COLOR_KNOB_OFF.b, COLOR_KNOB_ON.b)
		)

		if self:IsHovered() then
			trackColor.r = math.min(255, trackColor.r + 20)
			trackColor.g = math.min(255, trackColor.g + 20)
			trackColor.b = math.min(255, trackColor.b + 20)
		end

		local startX = padding
		local endX = w - knobSize - padding
		local knobX = Lerp(self.animProgress, startX, endX)

		draw.RoundedBox(math.floor(h * 0.5), 0, 0, w, h, trackColor)
		draw.RoundedBox(math.floor(knobSize * 0.5), knobX, padding, knobSize, knobSize, knobColor)
	end

	local quickbuylab = EasyLabel(topspace, translate.Get("Option_AlwaysQuickBuy"), "DermaDefault", Color(210, 215, 220))
	quickbuylab:SetWide(math.max(120, topspace:GetWide() * 0.28))
	quickbuylab:SetWrap(false)
	quickbuylab:SetPos(QuickBuyButton:GetWide() + 8 * screenscale, math.floor((topspace:GetTall() - quickbuylab:GetTall()) * 0.5))

	-- 价值菜单按钮（Worth 深色玻璃按钮样式，无描边字体，避让右上角关闭按钮）
	local wsb = vgui.Create("DButton", topspace)
	wsb:SetText("")
	wsb:SetFont("ZS2DFontHarmonySmallS")
	wsb.LabelText = translate.Get("arsenal_WorthMenu")
	surface.SetFont("ZS2DFontHarmonySmallS")
	local wsbTextW, wsbTextH = surface.GetTextSize(wsb.LabelText)
	wsb:SetSize(wsbTextW + 22 * screenscale, math.max(28 * screenscale, wsbTextH + 8 * screenscale))
	wsb:AlignRight(math.max(36, 36 * screenscale))
	wsb:SetPos(select(1, wsb:GetPos()), math.floor((topspace:GetTall() - wsb:GetTall()) * 0.5))
	wsb.DoClick = worthmenuDoClick
	wsb.Paint = function(me, w, h)
		local col = me.Depressed and colBGOn or (me.Hovered and Color(45, 48, 54, 220) or colBG)
		draw.RoundedBox(4, 0, 0, w, h, col)
		if me.Hovered then
			draw.RoundedBox(4, 1, 1, w - 2, h - 2, Color(255, 255, 255, 18))
		end
		draw.SimpleText(me.LabelText, me:GetFont(), w * 0.5, h * 0.5, COLOR_WHITE, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		return true
	end

	-- 底部空间：与 Worth 底部剩余点数栏对齐
	local bottomspace = vgui.Create("DPanel", frame)
	bottomspace:SetWide(topspace:GetWide())
	bottomspace:SetPaintBackground(false)

	local lab = EasyLabel(bottomspace, " ", "ZSHUDFontTiny")
	lab:AlignTop(4)
	lab:AlignRight(4)
	frame.m_SpacerBottomLabel = lab

	_, y = lab:GetPos()
	bottomspace:SetTall(y + lab:GetTall() + 4)
	bottomspace:AlignBottom(16)
	bottomspace:CenterHorizontal()

	local pointslabel = EasyLabel(frame, translate.Get("arsenal_PointsToSpend") .. "0", "ZS2DFontHarmonyS", COLOR_GREEN)
	pointslabel:SetPos(10 * screenscale, frame:GetTall() - pointslabel:GetTall() - 14)
	pointslabel.Think = pointslabelThink
	frame.PointsLabel = pointslabel

	local __, topy = topspace:GetPos()
	local ___, boty = bottomspace:GetPos()
	local contenttall = boty - topy - 8 - topspace:GetTall()
	local viewerwid = math.max(320 * screenscale, wid * 0.30)
	local browserwid = wid - viewerwid - panelgap * 3

	-- 创建分页属性表（左侧商品浏览器，透明背景融入主框架）
	local propertysheet = vgui.Create("DPropertySheet", frame)
	propertysheet:SetSize(browserwid, contenttall)
	propertysheet:SetPos(panelgap, topy + topspace:GetTall() + 4)
	propertysheet:SetPadding(1)
	propertysheet.Paint = function() end
	frame.PropertySheet = propertysheet

	local gridColW = math.floor((browserwid - 12 * screenscale) / 2)

	-- 遍历物品类别，为每个类别创建标签页
	for catid, catname in ipairs(GAMEMODE.ItemCategories) do
		local hasitems = false
		for i, tab in ipairs(GAMEMODE.Items) do
			if tab.Category == catid and tab.PointShop then
				hasitems = true
				break
			end
		end

		if hasitems then
			local tabpane = vgui.Create("DPanel", propertysheet)
			tabpane.Paint = function() end
			tabpane.Grids = {}
			tabpane.Buttons = {}

			local usecats = catid == ITEMCAT_GUNS or catid == ITEMCAT_MELEE or catid == ITEMCAT_TRINKETS
			local trinkets = catid == ITEMCAT_TRINKETS
			local isammocat = catid == ITEMCAT_AMMO
			local offset = trinkets and (62 * screenscale) or (40 * screenscale)

			local itemframe = vgui.Create("DScrollPanel", tabpane)
			itemframe:SetSize(browserwid, contenttall - tabhei - 6 - (usecats and offset or 0))
			itemframe:SetPos(0, usecats and offset or 0)
			ApplyWorthScrollBarStyle(itemframe, screenscale)

			-- 创建网格布局辅助函数
			local mkgrid = function()
				local list = vgui.Create("DGrid", itemframe)
				list:SetPos(0, 0)
				list:SetSize(browserwid - 8 * screenscale, contenttall)
				list:SetCols(2)
				list:SetColWide(gridColW)
				list:SetRowHeight((trinkets and 64 or (isammocat and 104 or 96)) * screenscale)

				return list
			end

			local subcats = GAMEMODE.ItemSubCategories
			if usecats then
				local count = trinkets and #subcats or 5
				local colsPerRow = trinkets and 3 or 5
				local btnGap = 4 * screenscale
				local btnW = math.floor((browserwid - 8 * screenscale - btnGap * (colsPerRow - 1)) / colsPerRow)
				local btnH = trinkets and (24 * screenscale) or (28 * screenscale)

				-- 子分类筛选按钮（Tier 1-5 或饰品子类），统一样式对齐 Worth 标签
				for i = 1, count do
					local start = i == (catid == ITEMCAT_GUNS and 2 or 1)
					local row = math.floor((i - 1) / colsPerRow)
					local col = (i - 1) % colsPerRow
					local bx = col * (btnW + btnGap)
					local by = 4 * screenscale + row * (btnH + btnGap)

					local tbn = vgui.Create("DButton", tabpane)
					tbn:SetText("")
					tbn:SetSize(btnW, btnH)
					tbn:SetPos(bx, by)
					tbn:SetFont(trinkets and "zs_wortharsenal" or "ZS2DFontHarmonySmallS")
					tbn.LabelText = trinkets and subcats[i] or ("Tier " .. i)
					tbn.Active = start
					tbn.Paint = function(me, w, h)
						local bg = me.Active and colBGOn or colBG
						draw.RoundedBox(2, 0, 0, w, h, bg)
						if me.Hovered then
							draw.RoundedBox(2, 0, 0, w, h, colHover)
						end
						if me.Active then
							surface.SetDrawColor(50, 255, 50, 255)
							surface.DrawRect(0, h - 2, w, 2)
						end
						local tc = me.Active and COLOR_WHITE or (me.Hovered and Color(255, 255, 255, 245) or Color(235, 238, 245, 210))
						draw.SimpleText(me.LabelText, me:GetFont(), w * 0.5, h * 0.5, tc, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
						return true
					end
					tbn.DoClick = function(me)
						for k, v in pairs(tabpane.Grids) do
							v:SetVisible(k == i)
							tabpane.Buttons[k].Active = (k == i)
						end
					end

					tabpane.Grids[i] = mkgrid()
					tabpane.Grids[i]:SetVisible(start)
					tabpane.Buttons[i] = tbn
				end
			else
				tabpane.Grid = mkgrid()
			end

			local sheet = propertysheet:AddSheet(catname, tabpane, GAMEMODE.ItemCategoryIcons[catid], false, false)
			sheet.Panel:SetPos(0, tabhei + 2)

			-- 将物品添加到对应的网格
			for i, tab in ipairs(GAMEMODE.Items) do
				if tab.PointShop and tab.Category == catid then
					self:AddShopItem(
						trinkets and tabpane.Grids[tab.SubCategory] or tabpane.Grid or tabpane.Grids[tab.Tier or 1],
						i, tab
					)
				end
			end

			-- 配置标签按钮基础回调
			local scroller = propertysheet:GetChildren()[1]
			local dragbase = scroller:GetChildren()[1]
			local tabs = dragbase:GetChildren()

			self:ConfigureMenuTabs(tabs, tabhei)
		end
	end

	self:CreateItemInfoViewer(frame, propertysheet, topspace, bottomspace, MENU_POINTSHOP, viewerwid, tabhei)

	local scroller = propertysheet:GetChildren()[1]
	if scroller and scroller:IsValid() then
		local dragbase = scroller:GetChildren()[1]
		local tabs = dragbase and dragbase:GetChildren() or {}
		StyleWorthTabScroller(frame, propertysheet, tabs, tabhei, panelgap, topy + topspace:GetTall() + 4, wid - panelgap * 2)
		if dragbase then dragbase:InvalidateLayout(true) end
		scroller:InvalidateLayout(true)
	end

	frame:SetAlpha(0)
	frame:AlphaTo(255, 0.15, 0)
	frame:MakePopup()
	frame:CenterMouse()
end
