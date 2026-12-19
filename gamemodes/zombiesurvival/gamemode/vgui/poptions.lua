-- ============================================================================
-- POptions - 游戏设置界面（ZSOptions）
-- 包含界面/HUD、游戏性、环境与效果、武器设置等分类
-- 支持复选框、滑块、颜色选择器、下拉框和字体编辑器
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 设置主窗口
-- [位置] ZSOptions / Init() / Paint() / MakepOptions()
-- [作用] 创建圆角设置窗口，自动选中第一个大类
-- [常改] 窗口比例、背景颜色、关闭按钮样式
--
-- [区域] 顶部大类栏
-- [位置] CreateTopCategoryBar()
-- [作用] 居中的大类按钮(界面/游戏性/环境/武器)，支持拖拽移动窗口
-- [常改] 按钮尺寸、选中色、拖拽逻辑
--
-- [区域] 左侧子分类列表
-- [位置] UpdateSubCategoryList()
-- [作用] 当前大类的子分类按钮，选中带动画高亮
-- [常改] 按钮高度、动画时长
--
-- [区域] 右侧设置项
-- [位置] UpdateContent() / AddCheckbox() / AddSlider() / AddColorMixer() / AddComboBox() / AddFontUsageEntry()
-- [作用] 按数据类型生成复选框/滑块/颜色/下拉/字体设置控件
-- [常改] 控件样式、数据来源
--
-- [区域] 名片设置
-- [位置] PopulateOptionsData() / OptionsData.NameCard
-- [作用] 选择自己显示的名片（net 上报服务器鉴权）、屏蔽他人的名片
-- [常改] 名片列表来源（GAMEMODE:GetNameCardChoices）、屏蔽开关 convar
--
-- [区域] 字体编辑器
-- [位置] OpenRealtimeFontEditor()
-- [作用] 实时预览并保存 ZSFont 字体配置
-- [常改] 编辑控件、保存逻辑
-- ============================================================================

local PANEL = {}

-- 定义常量以便于统一修改样式
local COLOR_BG = Color(45, 45, 55, 240)
local COLOR_BG_INNER = Color(35, 35, 45, 220)
local COLOR_ACCENT = Color(40, 155, 255)
local COLOR_TEXT = Color(248, 248, 248, 240)
local FONT_TOP_CATEGORY = "ZS2DFontHarmonyS"
local FONT_SUB_CATEGORY = "ZS2DFontHarmonyS"
local FONT_LABEL = "ZS2DFontHarmonySmallS"
local FONT_LABEL_SMALL = "ZS2DFontHarmonySmallS"

-- ============================================================================
-- Init - 初始化设置面板
-- ============================================================================
function PANEL:Init()
    local scale = BetterScreenScale and BetterScreenScale() or 1
    self.Scale = scale
    -- 宽高同时跟随屏幕比例与 BetterScreenScale（含 zs_interfacesize）：
    -- 内部控件都按 scale 排布，窗口本身也必须同步缩放，否则 1080p 以下会挤、高分辨率会显小。
    self:SetSize(ScrW() * 0.45 * scale, ScrH() * 0.55 * scale)
    self:Center()
    self:MakePopup()

    self:PopulateOptionsData()
    self:CreateLayout()
    self:CreateCloseButton()

    -- [状态持久化] 用 GMod 的 cookie 记住上次停留的分类与滚动位置。
    -- SetCookieName 会触发 LoadCookies()（若面板定义了），这里只存名字供读写。
    self:SetCookieName("zs_options_panel")
    self.LastTopCategory = self:GetCookie("last_top")
    self.LastSubCategory = self:GetCookie("last_sub")
    self.LastScroll = tonumber(self:GetCookie("last_scroll")) or 0

    if not IsValid(self) or not IsValid(self.TopCategoryBar) then return end
    -- 自动选中第一个顶级分类
    for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
        if IsValid(child) and isfunction(child.DoClick) then
            child:DoClick(false)
            break
        end
    end
end

-- ============================================================================
-- Paint - 绘制圆角背景
-- ============================================================================
function PANEL:Paint(w, h)
    draw.RoundedBox(8 * (self.Scale or 1), 0, 0, w, h, COLOR_BG)
end

-- ============================================================================
-- CreateLayout - 创建界面布局
-- ============================================================================
function PANEL:CreateLayout()
    local scale = self.Scale or 1

    self:CreateTopCategoryBar()

    local mainArea = vgui.Create("DPanel", self)
    self.MainArea = mainArea
    mainArea:Dock(FILL)
    mainArea:DockMargin(0, 8 * scale, 0, 0)
    mainArea.Paint = function() end

    local sub_category_width = self:GetWide() * 0.15
    self.SubCategoryList = vgui.Create("DScrollPanel", mainArea)
    self.SubCategoryList:SetWide(sub_category_width)
    self.SubCategoryList:Dock(LEFT)
    self.SubCategoryList:DockMargin(8 * scale, 0, 4 * scale, 8 * scale)

    self.ContentPanel = vgui.Create("DPanel", mainArea)
    self.ContentPanel:Dock(FILL)
    self.ContentPanel:DockMargin(4 * scale, 0, 8 * scale, 8 * scale)
    self.ContentPanel.Paint = function(pnl, w, h)
        draw.RoundedBox(8, 0, 0, w, h, COLOR_BG_INNER)
    end
end

-- ============================================================================
-- CreateCloseButton - 创建关闭按钮
-- ============================================================================
function PANEL:CreateCloseButton()
    local scale = self.Scale or 1
    local closeBtn = vgui.Create("DButton", self)
    self.CloseBtn = closeBtn
    closeBtn:SetSize(50 * scale, 50 * scale)
    closeBtn:SetPos(self:GetWide() - 75 * scale, 0)
    closeBtn:SetZPos(1)
    closeBtn:SetText("×")
    closeBtn:SetFont("ZS2DFontHarmonyMiddleS")
    closeBtn:SetTextColor(COLOR_TEXT)
    closeBtn:SetContentAlignment(5)

    closeBtn.Paint = function(pnl, w, h)
        if pnl:IsHovered() then
            draw.RoundedBox(6 * scale, 0, 0, w, h, Color(220, 50, 50, 230))
        else
            draw.RoundedBox(6 * scale, 0, 0, w, h, Color(0, 0, 0, 0))
        end
    end

    closeBtn.DoClick = function()
        -- [关闭 = 隐藏] 保留面板实例，下次 F4 直接 Show 并回到上次的分类/滚动位置。
        -- 不能 Remove：重建会把所有 Slider/ColorMixer 重新初始化，玩家会看到
        -- "每次打开都回到初始状态"。
        self:ClosePanel()
    end
end

-- ============================================================================
-- OnKeyCodePressed - ESC 也走"关闭即隐藏"
-- ============================================================================
function PANEL:OnKeyCodePressed(key)
    if key == KEY_ESCAPE then
        self:ClosePanel()
        return true
    end
end

-- ============================================================================
-- ClosePanel - 关闭即隐藏（ZSOptions 继承 DPanel，没有 DFrame:Close）
-- ============================================================================
function PANEL:ClosePanel()
    -- 先记录当前位置，供下次 RestoreSelection 使用
    if self.SaveSelection then self:SaveSelection() end

    self:SetVisible(false)
    -- 隐藏时要主动交还鼠标：MakePopup 抢过屏幕点击，不还回去玩家点不到世界
    if gui and gui.EnableScreenClicker then gui.EnableScreenClicker(false) end
    -- 隐藏后不再接收键盘：否则 ESC/回车仍会被这个不可见面板吃掉
    self:SetKeyboardInputEnabled(false)
end

-- ============================================================================
-- RefreshScale - 按当前 BetterScreenScale 重新排布整个面板
-- ============================================================================
-- [作用]
--   self.Scale 在 Init() 里只算一次，之后玩家再拖 F4 的「界面缩放」滑条
--   （zs_interfacesize）或改分辨率时，窗口与内部控件不会跟着变。
--   本方法原地重建布局，并恢复原来的大类/子分类选中项与滚动位置。
-- [注意]
--   不要在刷新期间触发音效：重建按钮时 DoClick(false) 已抑制，这里也不播放。
function PANEL:RefreshScale()
    if not IsValid(self) then return end

    -- 记录当前选中状态，重建后按名字恢复（不能用索引：分类顺序可能变）
    local topName, subName
    if IsValid(self.TopCategoryBar) then
        for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
            if IsValid(child) and child.isSelected then
                topName = child.categoryName
                break
            end
        end
    end
    if IsValid(self.SubCategoryList) and IsValid(self.SubCategoryList:GetCanvas()) then
        for _, child in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
            if IsValid(child) and child.isSelected then
                subName = child.categoryName
                break
            end
        end
    end
    local scrollY = 0
    if IsValid(self.ContentList) and IsValid(self.ContentList.VBar) then
        scrollY = self.ContentList.VBar:GetScroll()
    end

    -- 重算缩放并同步窗口尺寸
    local scale = BetterScreenScale and BetterScreenScale() or 1
    self.Scale = scale
    self:SetSize(ScrW() * 0.45 * scale, ScrH() * 0.55 * scale)
    self:Center()
    self:InvalidateLayout(true)

    -- 拆掉旧布局（CreateLayout 内部会重建顶栏，这里只清理旧实例）
    if IsValid(self.TopCategoryBar) then self.TopCategoryBar:Remove() end
    if IsValid(self.MainArea) then self.MainArea:Remove() end
    self:CreateLayout()
    if IsValid(self.CloseBtn) then
        self.CloseBtn:SetSize(50 * scale, 50 * scale)
        self.CloseBtn:SetPos(self:GetWide() - 75 * scale, 0)
        self.CloseBtn:SetZPos(1)
    end

    -- 恢复选中项（记录时为空说明面板还没选中任何大类，退回第一个）
    if IsValid(self.TopCategoryBar) then
        local restored = false
        if topName then
            for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
                if IsValid(child) and child.categoryName == topName and isfunction(child.DoClick) then
                    child:DoClick(false)
                    restored = true
                    break
                end
            end
        end
        if not restored then
            for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
                if IsValid(child) and isfunction(child.DoClick) then
                    child:DoClick(false)
                    break
                end
            end
        end
    end
    ---@diagnostic disable-next-line: undefined-global
    timer.Simple(0, function()
        if not IsValid(self) then return end
        if not IsValid(self.SubCategoryList) or not IsValid(self.SubCategoryList:GetCanvas()) then return end
        local target
        for _, child in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
            if IsValid(child) and child.categoryName == subName then
                target = child
                break
            end
        end
        if not target then return end
        -- 直接走 DoClick 会再触发一次 UpdateContent，这里只需要选中状态与内容
        for _, child in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
            if IsValid(child) and child.SetSelected then child:SetSelected(false) end
        end
        target:SetSelected(true)
        self:UpdateContent(target.categoryName)
        -- 恢复滚动位置（DPanelList 重建后回到顶部会打断连续调参）。
        -- 不能在同一帧恢复：VBar.CanvasSize 由 SetUp() 在列表首次 PerformLayout 时才算出，
        -- 初始值是 1，此时 SetScroll 会被 Clamp 成 0（等于没恢复）。等布局跑完再设。
        if scrollY > 0 then
            timer.Simple(0, function()
                if not IsValid(self) then return end
                if not IsValid(self.ContentList) or not IsValid(self.ContentList.VBar) then return end
                self.ContentList.VBar:SetScroll(scrollY)
            end)
        end
    end)
end

-- ============================================================================
-- PopulateOptionsData - 填充设置数据
-- ============================================================================
function PANEL:PopulateOptionsData()
    self.SettingsData = {
        { name = "Interface", text = "界面和HUD", subCategories = {
            {name = "HUD", text = translate.Get("Category_HUD")},
            {name = "Crosshair", text = "准星与近战 HUD"},
            {name = "Color", text = translate.Get("Category_Color")},
            {name = "NameCard", text = translate.Get("Category_NameCard")},
            {name = "Fonts", text = "字体设置"},
        }},
        { name = "Gameplay", text = "游戏性", subCategories = {
            {name = "Other", text = translate.Get("Category_Other")},
        }},
        { name = "Visuals", text = "环境与效果", subCategories = {
            {name = "Environment", text = translate.Get("Category_Environment")},
            {name = "Effect", text = translate.Get("Category_Effect")},
        }},
        { name = "Weapon", text = "武器设置", subCategories = {
            {name = "WeaponSlot", text = translate.Get("Category_WeaponSlot")},
            {name = "CrosshairCS2", text = "准星与瞄准镜（CS2）"},
        }},
    }

    -- 自动生成字体列表数据
    local fontOptions = {}
    
    for fontID, def in pairs(ZSFont.CustomDefinitions) do
        table.insert(fontOptions, {
            type = "font_entry",
            label = def.name,
            fontID = fontID,
            default = def.default
        })
    end
    
    table.sort(fontOptions, function(a, b) return a.label < b.label end)

    self.OptionsData = {
        HUD = {
            { key = "zs_alwaysshownails" },
            { key = "zs_drawxp" },
            { key = "zs_nofloatingscore" },
            { key = "zs_hidepacks" },
            { key = "zs_showfriends" },
            { key = "zs_postprocessing" },
            { key = "zs_filmgrain" },
            { key = "zs_colormod" },
            { key = "zs_drawpainflash" },
            { key = "zs_fonteffects" },
            { key = "zs_auras" },
            { key = "zs_damagefloaters" },
            { key = "zs_movementviewroll" },
            { key = "zs_messagebeaconshow" },
            { key = "zs_filmmode" },
            { key = "zs_hideviewmodels" },
            { key = "zs_damagefloaterswalls" },
            { key = "zs_nailplacer_ghostmode" },
            { key = "zs_tpik" },
            { key = "zs_interfacesize" },
            { key = "zs_ironsightzoom" },
            { key = "zs_filmgrainopacity" },
            { key = "zs_transparencyradius" },
            { key = "zs_transparencyradius3p" },
            { key = "zs_weaponhudmode" },
            { key = "zs_healthtargetdisplay" },
            { key = "zs_downmarker" },
        },
        Environment = {
            { key = "zs_beats" },
            { key = "zs_playmusic" },
            { key = "zs_beatsvolume" },
            -- 显式 adapter：读 GAMEMODE.BeatSet 状态（读侧非 convar）
            {
            type = "combobox", adapter = true,
            label = "Option_HumanAmbientMusic",
            choices = (function()
            local t = {}
            if not GAMEMODE or not GAMEMODE.Beats then return t end
            for setname in pairs(GAMEMODE.Beats) do
            if setname ~= GAMEMODE.BeatSetHumanDefault and setname ~= GAMEMODE.BeatSetZombieDefault then
            table.insert(t, { text = setname, value = setname })
            end
            end
            table.insert(t, { text = "none", value = "none" })
            table.insert(t, { text = "default", value = "default" })
            return t
            end)(),
            onselect = function(index, value)
            RunConsoleCommand("zs_beatset_human", value)
            end,
            getdefault = function()
            if not GAMEMODE then return "default" end
            local current = GAMEMODE.BeatSetHuman
            return current == GAMEMODE.BeatSetHumanDefault and "default" or current
            end
            },
            -- 显式 adapter：读 GAMEMODE.BeatSet 状态（读侧非 convar）
            {
            type = "combobox", adapter = true,
            label = "Option_ZombieAmbientMusic",
            choices = (function()
            local t = {}
            if not GAMEMODE or not GAMEMODE.Beats then return t end
            for setname in pairs(GAMEMODE.Beats) do
            if setname ~= GAMEMODE.BeatSetHumanDefault and setname ~= GAMEMODE.BeatSetZombieDefault then
            table.insert(t, { text = setname, value = setname })
            end
            end
            table.insert(t, { text = "none", value = "none" })
            table.insert(t, { text = "default", value = "default" })
            return t
            end)(),
            onselect = function(index, value)
            RunConsoleCommand("zs_beatset_zombie", value)
            end,
            getdefault = function()
            if not GAMEMODE then return "default" end
            local current = GAMEMODE.BeatSetZombie
            return current == GAMEMODE.BeatSetZombieDefault and "default" or current
            end
            },
        },
        Crosshair = {
            { key = "zs_ironsightscrosshair" },
            { key = "zsw_enable_cooldown" },
            { key = "zsw_enable_hud" },
            { key = "zsw_enable_rts_hud" },
        },
        Color = {
            -- 准星颜色已迁到「武器设置 → 准星（CS2）」，这里只保留血条指示色
            -- 颜色四元组行：r/g/b/a 各自一键（描述符不建模四元组，保留显式行）
            { type = "color", label = "Option_HumanHealthIndicatorHigh", r = "zs_auracolor_full_r", g = "zs_auracolor_full_g", b = "zs_auracolor_full_b", noalpha = true },
            -- 颜色四元组行：r/g/b/a 各自一键（描述符不建模四元组，保留显式行）
            { type = "color", label = "Option_HumanHealthIndicatorLow", r = "zs_auracolor_empty_r", g = "zs_auracolor_empty_g", b = "zs_auracolor_empty_b", noalpha = true },
        },
        Effect = {
            { key = "mat_specular" },
            { key = "r_eyes" },
            { key = "r_eyemove" },
            { key = "cl_drawownshadow" },
            { key = "mat_reduceparticles" },
            { key = "r_WaterDrawReflection" },
            { key = "r_WaterDrawRefraction" },
            { key = "violence_ablood" },
            { key = "violence_agibs" },
            { key = "violence_hblood" },
            { key = "violence_hgibs" },
            { key = "r_lod" },
            { key = "zs_weapon_fx_mode" },
        },
        Other = {
            { key = "zs_thirdpersonknockdown" },
            { key = "zs_alwaysvolunteer" },
            { key = "zs_alwaysquickbuy" },
            { key = "zs_suicideonchange" },
            { key = "zs_noredeem" },
            { key = "zs_nousetodeposit" },
            { key = "zs_nopickupprops" },
            { key = "zs_noironsights" },
            { key = "zs_disablescopes" },
            { key = "zs_nobosspick" },
            { key = "zs_one_click_unlock" },
            { key = "zs_dmgnumberscale" },
            { key = "zs_dmgnumberspeed" },
            { key = "zs_dmgnumberlife" },
            -- 显式 adapter：zs_alwaysspawnmenu + zs_lastspawnchoice 复合语义（写侧两个键）
            { type = "combobox", adapter = true, label = "Option_DefaultTeam", choices = {
            { text = "默认人类", value = "human" },
            { text = "默认僵尸", value = "zombie" },
            { text = "始终打开选择界面", value = "menu" }
            }, getdefault = function()
            local value = GetConVarNumber("zs_alwaysspawnmenu")
            if value == 1 then return "menu" end
            -- 显示当前持久化偏好（zs_lastspawnchoice），而非固定显示"默认人类"
            local pref = GetConVar("zs_lastspawnchoice")
            if pref and pref:GetString() == "zombie" then return "zombie" end
            return "human"
            end, onselect = function(index, value)
            if value == "menu" then
            RunConsoleCommand("zs_alwaysspawnmenu", "1")
            else
            RunConsoleCommand("zs_alwaysspawnmenu", "0")
            -- 直接写入本地持久化偏好 cvar（与出生菜单 SendChoice 相同机制）。
            -- 不能走 zs_spawnmenu 服务器命令：该命令仅在出生菜单待选时生效，
            -- 在选项界面调用会被静默忽略，导致"默认人类"完全不生效。
            local pref = GetConVar("zs_lastspawnchoice")
            if pref then
            pref:SetString(value == "zombie" and "zombie" or "human")
            end
            end
            end },
            { key = "zs_proprotationsens" },
            { key = "zs_proprotationsnap" },
        },
        WeaponSlot = {
            { key = "zs_wepslot_unarmed" },
            { key = "zs_wepslot_melee" },
            { key = "zs_wepslot_repairtools" },
            { key = "zs_wepslot_pistols" },
            { key = "zs_wepslot_smgs" },
            { key = "zs_wepslot_assaultrifles" },
            { key = "zs_wepslot_rifles" },
            { key = "zs_wepslot_shotguns" },
            { key = "zs_wepslot_bolt" },
            { key = "zs_wepslot_medicaltools" },
            { key = "zs_wepslot_medkits" },
            { key = "zs_wepslot_deployables" },
            { key = "zs_wepslot_misctools" },
            { key = "zs_wepslot_explosives" },
            { key = "zs_wepslot_food" },
        },
        CrosshairCS2 = {
            -- 分享代码（CS2 的 Share / Import）：导出当前设置、粘贴别人的代码还原
            { type = "share_code", label = "Option_CS2XH_Code" },
            -- 恢复默认：把 zs_xh_* 全部写回 ZSCrosshairCode.DEFAULTS
            { type = "reset_row", label = "Option_CS2XH_Reset" },
            -- CS2 风格准星（2026-09 重做版口径）：形状 / 描边 / 颜色 / 动态 / 后坐力
            { key = "zs_xh_style" },
            { key = "zs_xh_length" },
            { key = "zs_xh_gap" },
            { key = "zs_xh_thickness" },
            { key = "zs_xh_dot" },
            { key = "zs_xh_t" },
            { key = "zs_xh_outline" },
            -- 颜色四元组行：r/g/b/a 各自一键（描述符不建模四元组，保留显式行）
            { type = "color", label = "Option_CS2XH_Color", r = "zs_xh_color_r", g = "zs_xh_color_g", b = "zs_xh_color_b", a = "zs_xh_color_a" },
            -- 颜色四元组行：r/g/b/a 各自一键（描述符不建模四元组，保留显式行）
            { type = "color", label = "Option_CS2XH_OutlineColor", r = "zs_xh_outline_r", g = "zs_xh_outline_g", b = "zs_xh_outline_b", a = "zs_xh_outline_a" },
            { key = "zs_xh_screenheight" },
            { key = "zs_xh_dynamic_spread_limit" },
            { key = "zs_xh_dynamic_splitdist" },
            { key = "zs_xh_dynamic_splitalpha_innermod" },
            { key = "zs_xh_dynamic_splitalpha_outermod" },
            { key = "zs_xh_dynamic_maxdist_splitratio" },
            -- 狙击镜线宽（CS2 cl_crosshair_sniper_width）
            { key = "zs_xh_sniper_width" },
        },
        NameCard = {
            -- 显式 adapter：选择项来自注册表、写侧需网络上报服务器鉴权
            { type = "combobox", adapter = true, label = "Option_NameCardSelect", choices = (function()
            if GAMEMODE and GAMEMODE.GetNameCardChoices then
            return GAMEMODE:GetNameCardChoices()
            end
            return {}
            end)(),
            onselect = function(index, value) RunConsoleCommand("zs_namecard", value) end,
            getdefault = function()
            local cvar = GetConVar("zs_namecard")
            return cvar and cvar:GetString() or NAMECARD_NONE
            end },
            { key = "zs_hide_namecards" },
        },
        Fonts = fontOptions,
    }
end

-- ============================================================================
-- CreateTopCategoryBar - 创建顶部主分类栏（带拖拽功能）
-- ============================================================================
function PANEL:CreateTopCategoryBar()
    local scale = self.Scale or 1
    self.TopCategoryBar = vgui.Create("DPanel", self)
    self.TopCategoryBar:Dock(TOP)
    self.TopCategoryBar:SetTall(50 * scale)
    self.TopCategoryBar:DockMargin(0, 0, 0, 0)

    -- 为顶部大类栏添加拖拽功能
    self.TopCategoryBar.m_bDragging = false
    self.TopCategoryBar.m_DragStart = {}
    self.TopCategoryBar.OnMousePressed = function( pnl, mcode )
        if mcode == MOUSE_LEFT then
            pnl.m_bDragging = true
            pnl.m_DragStart = { gui.MouseX() - self.x, gui.MouseY() - self.y }
        end
    end
    self.TopCategoryBar.OnMouseReleased = function( pnl, mcode )
        if mcode == MOUSE_LEFT then
            pnl.m_bDragging = false
        end
    end
    self.TopCategoryBar.Think = function( pnl )
        if pnl.m_bDragging then
            if input.IsMouseDown( MOUSE_LEFT ) then
                self:SetPos( gui.MouseX() - pnl.m_DragStart[1], gui.MouseY() - pnl.m_DragStart[2] )
            else
                pnl.m_bDragging = false
            end
        end
    end

    self.TopCategoryBar.PerformLayout = function(pnl, w, h)
        local buttons = {}
        for _, child in ipairs(pnl:GetChildren()) do
           table.insert(buttons, child)
        end
        if #buttons == 0 then return end

        local buttonMargin = 4 * scale
        local totalButtonWidth = 0
        for _, btn in ipairs(buttons) do
            totalButtonWidth = totalButtonWidth + btn:GetWide()
        end
        totalButtonWidth = totalButtonWidth + buttonMargin * (#buttons - 1)

        local currentX = (w - totalButtonWidth) / 2
        local buttonY = (h - buttons[1]:GetTall() - 2 * scale) / 2

        for _, btn in ipairs(buttons) do
            btn:SetPos(currentX, buttonY)
            currentX = currentX + btn:GetWide() + buttonMargin
        end
    end

    self.TopCategoryBar.Paint = function(pnl, w, h)
        surface.SetDrawColor(COLOR_BG_INNER)
        surface.DrawRect(0, h - 2, w, 2)
    end

    local rootPanel = self

    -- 创建每个顶级分类按钮
    for _, catData in ipairs(self.SettingsData) do
        local btn = vgui.Create("DButton", self.TopCategoryBar)
        btn:SetText(catData.text)
        btn:SetTextColor(COLOR_TEXT)
        btn:SetFont(FONT_TOP_CATEGORY)
        btn:SetContentAlignment(5)
        btn:SetSize(140 * scale, 35 * scale)
        btn.subCategories = catData.subCategories
        btn.categoryName = catData.name
        btn.isSelected = false

        function btn:SetSelected(b) self.isSelected = b end

        function btn:Paint(w, h)
            local bgColor = Color(0,0,0,0)
            if self.isSelected then
                bgColor = COLOR_ACCENT
            elseif self:IsHovered() then
                bgColor = ColorAlpha(COLOR_ACCENT, 100)
            end
            draw.RoundedBox(4 * scale, 0, 0, w, h, bgColor)
        end

        function btn:DoClick(play_sound)
            for _, child in ipairs(self:GetParent():GetChildren()) do
                if IsValid(child) and child.SetSelected then child:SetSelected(false) end
            end
            self:SetSelected(true)
            rootPanel:UpdateSubCategoryList(self.subCategories)
            timer.Simple(0, function()
                if not IsValid(rootPanel) then return end
                local subCategoryList = rootPanel.SubCategoryList
                if IsValid(subCategoryList) and IsValid(subCategoryList:GetCanvas()) then
                    local children = subCategoryList:GetCanvas():GetChildren()
                    if #children > 0 then
                        local firstBtn = children[1]
                        if IsValid(firstBtn) and isfunction(firstBtn.DoClick) then
                            firstBtn:DoClick(false)
                        end
                    end
                end
            end)
            if play_sound ~= false then
                surface.PlaySound("ui/buttonclick.wav")
            end
        end
    end
end

-- ============================================================================
-- UpdateSubCategoryList - 更新左侧子分类列表
-- ============================================================================
function PANEL:UpdateSubCategoryList(subCategories)
    if not IsValid(self.SubCategoryList) then return end
    self.SubCategoryList:Clear()

    local rootPanel = self
    local scale = self.Scale or 1

    for _, cat in ipairs(subCategories) do
        local btn = vgui.Create("DButton", self.SubCategoryList)
        btn:SetText(cat.text)
        btn:SetTextColor(COLOR_TEXT)
        btn:SetFont(FONT_SUB_CATEGORY)
        btn:SetContentAlignment(5)
        btn:Dock(TOP)
        btn:SetTall(50 * scale)
        btn:DockMargin(0, 0, 0, 4 * scale)
        btn.categoryName = cat.name
        btn.isSelected = false
        btn.animStartTime = 0
        btn.animDuration = 0.2

        function btn:SetSelected(b)
            if self.isSelected ~= b then
                self.isSelected = b
                if b then self.animStartTime = CurTime() end
            end
        end

        function btn:Paint(w, h)
            local bgColor = COLOR_BG
            if self.isSelected then
                local progress = math.Clamp((CurTime() - self.animStartTime) / self.animDuration, 0, 1)
                local animatedAlpha = Lerp(progress, 40, 240)
                bgColor = ColorAlpha(COLOR_ACCENT, animatedAlpha)
            elseif self:IsHovered() then
                 draw.RoundedBox(4 * scale, 0, 0, w, h, ColorAlpha(COLOR_ACCENT, 100))
            end
            draw.RoundedBox(4 * scale, 0, 0, w, h, bgColor)
        end

        function btn:DoClick(play_sound)
            for _, child in ipairs(self:GetParent():GetChildren()) do
                if child.SetSelected and child ~= self then
                    child:SetSelected(false)
                end
            end
            self:SetSelected(true)
            rootPanel:UpdateContent(self.categoryName)

            if play_sound ~= false then
                surface.PlaySound("ui/buttonclick.wav")
            end
        end
    end
end

-- ============================================================================
-- AddResetRow - 「恢复默认」按钮行
-- ============================================================================
-- 只作用于准星设置（zs_xh_*），不影响同页的瞄准镜设置。
-- 默认值来自 ZSCrosshairCode.DEFAULTS，与 ConVar 注册同源。
function PANEL:AddResetRow(parent, data)
    local scale = self.Scale or 1

    local container = vgui.Create("DPanel")
    container:SetTall(38 * scale)
    container.Paint = function() end
    parent:AddItem(container)

    local btn = vgui.Create("DButton", container)
    btn:Dock(LEFT)
    btn:SetWide(160 * scale)
    btn:SetText(translate.Get(data.label) or data.label)
    btn:SetFont(FONT_LABEL)

    -- 已经是默认值时置灰，避免玩家以为点了没反应
    local function RefreshState()
        if not IsValid(btn) then return end
        local isDefault = ZSCrosshairCode and ZSCrosshairCode.IsDefault and ZSCrosshairCode.IsDefault()
        btn:SetEnabled(not isDefault)
    end
    RefreshState()

    btn.DoClick = function()
        if not ZSCrosshairCode or not ZSCrosshairCode.ResetToDefaults then return end

        -- 恢复默认会覆盖玩家当前所有准星设置，且没有撤销入口，
        -- 所以走一次确认弹窗（与拆解武器的 Derma_Query 惯例一致）。
        Derma_Query(
            translate.Get("Option_CS2XH_ResetQueryText") or "将把所有准星设置恢复为默认值，当前设置会被覆盖且无法撤销。",
            translate.Get("Option_CS2XH_ResetQueryTitle") or "确认恢复默认准星",
            translate.Get("Option_CS2XH_ResetQueryConfirm") or "恢复默认",
            function()
                ZSCrosshairCode.ResetToDefaults()
                chat.AddText(COLOR_ACCENT, "[ZS 准星] ", COLOR_TEXT,
                    translate.Get("Option_CS2XH_ResetDone") or "已恢复默认设置")

                -- 重建当前页，让滑条/取色器/下拉全部同步到默认值
                if IsValid(self.ContentList) and self.CurrentCategory then
                    self:UpdateContent(self.CurrentCategory)
                end
            end,
            translate.Get("Option_CS2XH_ResetQueryCancel") or "取消",
            function() end
        )
    end

    -- 说明文字：告诉玩家这一行改的是什么
    local hint = vgui.Create("DLabel", container)
    hint:Dock(FILL)
    hint:DockMargin(10 * scale, 0, 0, 0)
    hint:SetFont(FONT_LABEL_SMALL)
    hint:SetTextColor(Color(160, 165, 175, 220))
    hint:SetText(translate.Get("Option_CS2XH_ResetHint") or "只重置准星（zs_xh_*），不影响瞄准镜设置")
end

-- ============================================================================
-- UpdateContent - 根据选中的子分类更新右侧内容面板
-- ============================================================================
function PANEL:UpdateContent(category)
    if not IsValid(self.ContentPanel) then return end
    self.ContentPanel:Clear()
    -- 记住当前子页：分享代码导入后需要重建本页让控件同步
    self.CurrentCategory = category

    local options = self.OptionsData[category]
    if not options then return end

    local scale = self.Scale or 1
    local list = vgui.Create("DPanelList", self.ContentPanel)
    self.ContentList = list
    list:Dock(FILL)
    list:EnableVerticalScrollbar(true)
    list:SetPadding(15 * scale)
    list:SetSpacing(15 * scale)

    for _, row in ipairs(options) do
        -- 描述符驱动（工单 20）：行只带 key（或显式 adapter），类型/文案/范围/读写由 ZS_OPTION 补全
        local data = ZS_OPTION.Bind(row)
        if data.type == "checkbox" then
            self:AddCheckbox(list, data)
        elseif data.type == "slider" then
            self:AddSlider(list, data)
        elseif data.type == "color" then
            self:AddColorMixer(list, data)
        elseif data.type == "combobox" then
            self:AddComboBox(list, data)
        elseif data.type == "font_entry" then
            self:AddFontUsageEntry(list, data)
        elseif data.type == "share_code" then
            self:AddShareCode(list, data)
        elseif data.type == "reset_row" then
            self:AddResetRow(list, data)
        end
    end
end

-- ============================================================================
-- AddShareCode - 准星分享代码行（导出 / 复制 / 导入）
-- ============================================================================
-- 对齐 CS2 的 Share / Import：导出当前设置成一段代码，粘贴别人的代码即可还原。
-- 编解码在 gamemode/sh_crosshaircode.lua；这里只做 UI 与剪贴板。
function PANEL:AddShareCode(parent, data)
    local scale = self.Scale or 1

    local label = vgui.Create("DLabel")
    label:SetText(translate.Get(data.label) or data.label)
    label:SetFont(FONT_LABEL)
    label:SetTextColor(COLOR_TEXT)
    label:SetDark(true)
    parent:AddItem(label)

    local entry = vgui.Create("DTextEntry", parent)
    entry:SetTall(32 * scale)
    entry:SetFont(FONT_LABEL_SMALL)
    entry:SetText(ZSCrosshairCode and ZSCrosshairCode.EncodeCurrent() or "")
    entry:SetEditable(false)
    entry:SetUpdateOnType(false)
    parent:AddItem(entry)

    local row = vgui.Create("DPanel")
    row:SetTall(36 * scale)
    row.Paint = function() end
    parent:AddItem(row)

    local function notify(msg, col)
        chat.AddText(col or COLOR_ACCENT, "[ZS 准星] ", COLOR_TEXT, msg)
    end

    -- 重新生成：读当前设置编码到输入框
    local refresh = vgui.Create("DButton", row)
    refresh:Dock(LEFT)
    refresh:DockMargin(0, 0, 8 * scale, 0)
    refresh:SetWide(110 * scale)
    refresh:SetText(translate.Get("Option_CS2XH_CodeRefresh") or "重新生成")
    refresh.DoClick = function()
        entry:SetText(ZSCrosshairCode.EncodeCurrent() or "")
    end

    -- 复制到剪贴板
    local copy = vgui.Create("DButton", row)
    copy:Dock(LEFT)
    copy:DockMargin(0, 0, 8 * scale, 0)
    copy:SetWide(110 * scale)
    copy:SetText(translate.Get("Option_CS2XH_CodeCopy") or "复制")
    copy.DoClick = function()
        local code = entry:GetText()
        if code == "" then return end
        SetClipboardText(code)
        notify(translate.Get("Option_CS2XH_CodeCopied") or "已复制到剪贴板")
    end

    -- 粘贴导入：把输入框内容当代码解出来并写回设置
    local import = vgui.Create("DButton", row)
    import:Dock(LEFT)
    import:SetWide(110 * scale)
    import:SetText(translate.Get("Option_CS2XH_CodeImport") or "导入")
    import.DoClick = function()
        -- 优先读剪贴板：输入框是只读的导出结果，玩家粘贴在别处也能直接导入
        local code = GetClipboardText and GetClipboardText() or nil
        if not code or code == "" then code = entry:GetText() end

        local ok, err = ZSCrosshairCode.Apply(code)
        if ok then
            notify(translate.Get("Option_CS2XH_CodeImported") or "已导入，设置已应用")
            -- 重建当前页，让所有滑条/取色器同步到新值
            if IsValid(self.ContentList) and self.CurrentCategory then
                self:UpdateContent(self.CurrentCategory)
            end
        else
            notify((translate.Get("Option_CS2XH_CodeInvalid") or "代码无效") .. " (" .. tostring(err) .. ")", COLOR_RED)
        end
    end
end

-- 辅助函数 (创建UI控件) - 新的简约高级感样式

-- ============================================================================
-- AddCheckbox - 添加自定义 iOS 风格复选框
-- ============================================================================
function PANEL:AddCheckbox(parent, data)
    local scale = self.Scale or 1
    local container = vgui.Create("DPanel", parent)
    container:SetTall(30 * scale)
    container:SetPaintBackground(false)
    parent:AddItem(container)

    local checkbox = vgui.Create("DCheckBox", container)
    checkbox:SetSize(90 * scale, 30 * scale)
    checkbox:Dock(LEFT)
    checkbox:DockMargin(0, 2 * scale, 0, 0)
    checkbox:SetConVar(data.convar)

    -- [只读同步，不写回] DCheckBox:SetValue 除了设置勾选状态，还会经 ConVarChanged
    -- 反向 RunConsoleCommand 一次。对 mat_specular / mat_reduceparticles / r_lod /
    -- violence_* 这类引擎自带的受保护变量，客户端写入会被拒绝并刷出
    -- "RunConsoleCommand: Command is blocked!"，所以这里只同步勾选状态。
    -- 玩家点击时才由 Toggle → SetValue 写回（那是引擎允许的用户操作路径）。
    local cv = GetConVar(data.convar)
    if cv then
        checkbox:SetChecked(cv:GetBool())
        checkbox.m_strConVarValue = cv:GetString()
    end

    checkbox.animProgress = checkbox:GetChecked() and 1 or 0
    checkbox.lastAnimTime = CurTime()

    checkbox.Paint = function(self, w, h)
        local checked = self:GetChecked()
        local targetProgress = checked and 1 or 0
        local deltaTime = CurTime() - self.lastAnimTime
        self.lastAnimTime = CurTime()
        self.animProgress = Lerp(deltaTime * 12, self.animProgress, targetProgress)

        local padding = 3
        local knobSize = h - padding * 2

        local trackColor = self._TrackColor
        if not trackColor then
            trackColor = Color(80, 85, 95, 255)
            self._TrackColor = trackColor
        end
        trackColor.r = Lerp(self.animProgress, 80, COLOR_ACCENT.r)
        trackColor.g = Lerp(self.animProgress, 85, COLOR_ACCENT.g)
        trackColor.b = Lerp(self.animProgress, 95, COLOR_ACCENT.b)
        trackColor.a = 255

        local knobColor = self._KnobColor
        if not knobColor then
            knobColor = Color(180, 185, 195, 255)
            self._KnobColor = knobColor
        end
        knobColor.r = Lerp(self.animProgress, 180, 255)
        knobColor.g = Lerp(self.animProgress, 185, 255)
        knobColor.b = Lerp(self.animProgress, 195, 255)
        knobColor.a = 255

        if self:IsHovered() then
            trackColor.r = math.min(255, trackColor.r + 20)
            trackColor.g = math.min(255, trackColor.g + 20)
            trackColor.b = math.min(255, trackColor.b + 20)
        end

        local startX = padding
        local endX = w - knobSize - padding
        local knobX = Lerp(self.animProgress, startX, endX)

        draw.RoundedBoxEx(h / 2, 0, 0, w, h, trackColor)
        draw.RoundedBoxEx(knobSize / 2, knobX, padding, knobSize, knobSize, knobColor)
    end

    local label = vgui.Create("DLabel", container)
    label:Dock(FILL)
    label:SetMouseInputEnabled(true)
    label:SetFont(FONT_LABEL)
    label:SetText(translate.Get(data.label) or data.label)
    label:SetTextColor(COLOR_TEXT)
    label:SetContentAlignment(4)
    label:DockMargin(10 * scale, 0, 0, 0)

    label.DoClick = function()
        -- Toggle → SetValue：这是用户操作路径，可以正常写回 convar
        checkbox:Toggle()
    end
end

-- ============================================================================
-- AddSlider - 添加滑块控件
-- ============================================================================
function PANEL:AddSlider(parent, data)
    local slider = vgui.Create("DNumSlider")
    slider:SetText(translate.Get(data.label) or data.label)
    slider:SetMin(data.min or 0)
    slider:SetMax(data.max or 100)
    slider:SetDecimals(data.decimals or 0)
    slider:SetConVar(data.convar)
    slider:SetDark(true)
    slider.Label:SetFont(FONT_LABEL)
    slider.Label:SetTextColor(COLOR_TEXT)

    if IsValid(slider.NumEntry) then
        slider.NumEntry:SetFont(FONT_LABEL)
    end

    parent:AddItem(slider)
end

-- ============================================================================
-- AddColorMixer - 添加颜色选择器
-- ============================================================================
function PANEL:AddColorMixer(parent, data)
    local scale = self.Scale or 1
    local label = vgui.Create("DLabel")
    label:SetText(translate.Get(data.label) or data.label)
    label:SetFont(FONT_LABEL)
    label:SetTextColor(COLOR_TEXT)
    label:SetDark(true)
    parent:AddItem(label)

    local picker = vgui.Create("DColorMixer")
    picker:SetAlphaBar(not data.noalpha)
    picker:SetPalette(false)
    picker:SetConVarR(data.r)
    picker:SetConVarG(data.g)
    picker:SetConVarB(data.b)
    if not data.noalpha and data.a then
        picker:SetConVarA(data.a)
    end
    picker:SetTall(120 * scale)
    parent:AddItem(picker)
end

-- ============================================================================
-- AddComboBox - 添加下拉选择框
-- ============================================================================
function PANEL:AddComboBox(parent, data)
    local label = vgui.Create("DLabel")
    label:SetText(translate.Get(data.label) or data.label)
    label:SetFont(FONT_LABEL)
    label:SetTextColor(COLOR_TEXT)
    label:SetDark(true)
    parent:AddItem(label)

    local combo = vgui.Create("DComboBox")
    local defaultVal = data.getdefault and data.getdefault()

    for i, choice in ipairs(data.choices) do
        combo:AddChoice(choice.text, choice.value)
        if defaultVal and choice.value == defaultVal then
            combo:SetText(choice.text)
        end
    end

    combo.OnSelect = function(pnl, index, text, val)
        if data.onselect then
            data.onselect(index, val)
        end
    end
    parent:AddItem(combo)
end

-- ============================================================================
-- AddFontUsageEntry - 添加字体设置行
-- ============================================================================
function PANEL:AddFontUsageEntry(parent, data)
    local scale = self.Scale or 1
    local container = vgui.Create("DPanel")
    container:SetTall(50 * scale)
    container.Paint = function(pnl, w, h)
        draw.RoundedBox(4 * scale, 0, 0, w, h, Color(60, 60, 65, 150))
        surface.SetDrawColor(COLOR_ACCENT)
        surface.DrawRect(0, 0, 4 * scale, h)
    end

    local label = vgui.Create("DLabel", container)
    label:SetText(data.label)
    label:SetFont("ZS2DFontHarmonyS")
    label:SetTextColor(Color(240, 240, 240))
    label:Dock(LEFT)
    label:DockMargin(20 * scale, 0, 0, 0)
    label:SetWide(350 * scale)

    local btn = vgui.Create("DButton", container)
    btn:SetText("修改设置")
    btn:Dock(RIGHT)
    btn:DockMargin(0, 10 * scale, 10 * scale, 10 * scale)
    btn:SetWide(100 * scale)
    btn.DoClick = function()
        self:OpenRealtimeFontEditor(data.fontID, data.label, data.default)
    end

    parent:AddItem(container)
end

-- ============================================================================
-- OpenRealtimeFontEditor - 打开字体实时编辑器
-- ============================================================================
function PANEL:OpenRealtimeFontEditor(fontID, friendlyName, defaultData)
    local currentConfig = ZSFont.GetConfig()[fontID] or defaultData
    local PREVIEW_FONT_ID = "ZSFont_Temp_Preview"
    local scale = self.Scale or 1

    local frame = vgui.Create("DFrame")
    frame:SetSize(900 * scale, 600 * scale)
    frame:SetTitle("编辑字体: " .. friendlyName)
    frame:Center()
    frame:MakePopup()
    frame:SetBackgroundBlur(true)

    -- 左侧预览区
    local leftPnl = vgui.Create("DPanel", frame)
    leftPnl:Dock(LEFT); leftPnl:SetWide(450 * scale); leftPnl:DockMargin(5 * scale, 5 * scale, 5 * scale, 5 * scale)
    leftPnl.Paint = function(s,w,h) draw.RoundedBox(4 * scale,0,0,w,h,Color(30,30,30)) end

    local previewLabel = vgui.Create("DLabel", leftPnl)
    previewLabel:Dock(FILL); previewLabel:SetContentAlignment(5)
    previewLabel:SetText("预览 Text\n1234567890\n中文测试\nWeapon Name")
    previewLabel:SetFont(fontID)
    previewLabel:SetWrap(true)

    -- 右侧设置区
    local rightPnl = vgui.Create("DScrollPanel", frame)
    rightPnl:Dock(FILL)

    local entryFont, sliderSize, sliderWeight, checkAA, checkOutline, checkShadow, entryPreviewText

    -- 实时刷新函数（滑块拖动走 0.15s 防抖，避免每像素重建 CJK 字体图集）
    local function UpdateRealtimePreview()
        if not IsValid(frame) or not IsValid(previewLabel) then return end
        local fontName = entryFont:GetValue()
        if fontName == "" then fontName = "Arial" end

        local newParams = {
            font = fontName,
            size = math.Round(sliderSize:GetValue()),
            weight = math.Round(sliderWeight:GetValue()),
            antialias = checkAA:GetChecked(),
            outline = checkOutline:GetChecked(),
            shadow = checkShadow:GetChecked(),
            extended = true
        }

        surface.CreateFont(PREVIEW_FONT_ID, newParams)
        previewLabel:SetFont(PREVIEW_FONT_ID)
        previewLabel:SetText(entryPreviewText:GetValue())
        leftPnl:InvalidateLayout()
    end

    local function ScheduleRealtimePreview()
        timer.Create("ZSOptions_FontPreviewDebounce", 0.15, 1, UpdateRealtimePreview)
    end

    -- 创建控件 (输入框、滑块等)
    local function AddLabel(txt) local l = vgui.Create("DLabel", rightPnl); l:SetText(txt); l:Dock(TOP); return l end
    
    AddLabel("自定义预览文字:")
    entryPreviewText = vgui.Create("DTextEntry", rightPnl); entryPreviewText:Dock(TOP); entryPreviewText:SetTall(30 * scale); entryPreviewText:SetText("预览 Text\nWeapon Name")
    entryPreviewText.OnTextChanged = ScheduleRealtimePreview

    AddLabel("字体名称 (如: Microsoft YaHei):")
    entryFont = vgui.Create("DTextEntry", rightPnl); entryFont:Dock(TOP); entryFont:SetTall(30 * scale); entryFont:SetText(currentConfig.font)
    entryFont.OnValueChange = ScheduleRealtimePreview

    sliderSize = vgui.Create("DNumSlider", rightPnl); sliderSize:Dock(TOP); sliderSize:SetText("大小"); sliderSize:SetMinMax(10,150); sliderSize:SetValue(currentConfig.size)
    sliderSize.OnValueChanged = ScheduleRealtimePreview

    sliderWeight = vgui.Create("DNumSlider", rightPnl); sliderWeight:Dock(TOP); sliderWeight:SetText("粗细"); sliderWeight:SetMinMax(100,1000); sliderWeight:SetValue(currentConfig.weight)
    sliderWeight.OnValueChanged = ScheduleRealtimePreview

    checkAA = vgui.Create("DCheckBoxLabel", rightPnl); checkAA:Dock(TOP); checkAA:SetText("抗锯齿"); checkAA:SetValue(currentConfig.antialias); checkAA.OnChange = UpdateRealtimePreview
    checkShadow = vgui.Create("DCheckBoxLabel", rightPnl); checkShadow:Dock(TOP); checkShadow:SetText("阴影"); checkShadow:SetValue(currentConfig.shadow or false); checkShadow.OnChange = UpdateRealtimePreview
    checkOutline = vgui.Create("DCheckBoxLabel", rightPnl); checkOutline:Dock(TOP); checkOutline:SetText("描边"); checkOutline:SetValue(currentConfig.outline or false); checkOutline.OnChange = UpdateRealtimePreview

    -- 保存按钮
    local btnSave = vgui.Create("DButton", frame)
    btnSave:Dock(BOTTOM); btnSave:SetTall(40 * scale); btnSave:SetText("保存并应用")
    btnSave.DoClick = function()
        local finalData = {
            font = entryFont:GetValue(),
            size = math.Round(sliderSize:GetValue()),
            weight = math.Round(sliderWeight:GetValue()),
            antialias = checkAA:GetChecked(),
            shadow = checkShadow:GetChecked(),
            outline = checkOutline:GetChecked(),
            extended = true
        }
        local allConfig = ZSFont.GetConfig()
        allConfig[fontID] = finalData
        ZSFont.SaveConfig(allConfig)
        surface.CreateFont(fontID, finalData)
        frame:Close()
    end
    
    UpdateRealtimePreview()
end

vgui.Register("ZSOptions", PANEL, "DPanel")

local WindowInstance = nil

-- ============================================================================
-- MakepOptions - 打开设置窗口
-- ============================================================================
function MakepOptions()
    -- [复用实例] 面板只创建一次：关闭是隐藏，再次 F4 只是显示。
    -- 这样滑条位置、分类、滚动位置全都保留，也避免了每次重建的卡顿。
    if IsValid(WindowInstance) then
        WindowInstance:SetVisible(true)
        WindowInstance:SetKeyboardInputEnabled(true)
        WindowInstance:SetMouseInputEnabled(true)
        WindowInstance:MakePopup()
        WindowInstance:SetAlpha(0)
        WindowInstance:AlphaTo(255, 0.15)
        -- 回到上次停留的分类（面板被隐藏期间分类不会被清空，无需重建）
        if WindowInstance.RestoreSelection then
            WindowInstance:RestoreSelection()
        end
        return
    end

    WindowInstance = vgui.Create("ZSOptions")
    WindowInstance:SetAlpha(0)
    WindowInstance:AlphaTo(255, 0.2)
end

-- ============================================================================
-- RestoreSelection - 回到 cookie 里记录的分类与滚动位置
-- ============================================================================
function PANEL:RestoreSelection()
    if not IsValid(self.TopCategoryBar) then return end

    local topName = self.LastTopCategory
    local subName = self.LastSubCategory
    local scrollY = self.LastScroll or 0

    local restored = false
    if topName and topName ~= "" then
        for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
            if IsValid(child) and child.categoryName == topName and isfunction(child.DoClick) then
                child:DoClick(false)
                restored = true
                break
            end
        end
    end
    if not restored then
        for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
            if IsValid(child) and isfunction(child.DoClick) then
                child:DoClick(false)
                break
            end
        end
        return
    end

    -- 子分类与滚动位置要等布局跑完才能设
    timer.Simple(0, function()
        if not IsValid(self) then return end
        if subName and subName ~= "" and IsValid(self.SubCategoryList) and IsValid(self.SubCategoryList:GetCanvas()) then
            for _, child in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
                if IsValid(child) and child.categoryName == subName then
                    for _, other in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
                        if IsValid(other) and other.SetSelected then other:SetSelected(false) end
                    end
                    child:SetSelected(true)
                    self:UpdateContent(child.categoryName)
                    break
                end
            end
        end
        if scrollY > 0 and IsValid(self.ContentList) and IsValid(self.ContentList.VBar) then
            timer.Simple(0, function()
                if not IsValid(self) or not IsValid(self.ContentList) then return end
                if not IsValid(self.ContentList.VBar) then return end
                self.ContentList.VBar:SetScroll(scrollY)
            end)
        end
    end)
end

-- ============================================================================
-- OnClose - 隐藏时记住当前位置，供下次打开恢复
-- ============================================================================
function PANEL:OnClose()
    self:SaveSelection()
end

-- ============================================================================
-- SaveSelection - 记录当前分类与滚动位置（关闭时调用）
-- ============================================================================
function PANEL:SaveSelection()
    local topName, subName
    if IsValid(self.TopCategoryBar) then
        for _, child in ipairs(self.TopCategoryBar:GetChildren()) do
            if IsValid(child) and child.isSelected then
                topName = child.categoryName
                break
            end
        end
    end
    if IsValid(self.SubCategoryList) and IsValid(self.SubCategoryList:GetCanvas()) then
        for _, child in ipairs(self.SubCategoryList:GetCanvas():GetChildren()) do
            if IsValid(child) and child.isSelected then
                subName = child.categoryName
                break
            end
        end
    end

    local scrollY = 0
    if IsValid(self.ContentList) and IsValid(self.ContentList.VBar) then
        scrollY = self.ContentList.VBar:GetScroll()
    end

    self.LastTopCategory = topName or ""
    self.LastSubCategory = subName or ""
    self.LastScroll = scrollY or 0

    self:SetCookie("last_top", self.LastTopCategory)
    self:SetCookie("last_sub", self.LastSubCategory)
    self:SetCookie("last_scroll", tostring(math.Round(self.LastScroll)))
end

-- ============================================================================
-- 面板刷新触发：HUD 比例 / 分辨率变化时重排 F4 窗口
-- ============================================================================
-- 设置面板的 self.Scale 只在 Init() 算一次。玩家在面板里拖「界面缩放」滑条，
-- 或改分辨率/窗口大小时，必须重排窗口，否则窗口与内部控件都停在旧比例上
-- （表现为「界面变小了」「不跟着 HUD 缩放」）。
-- 这里只在窗口开着时动作，不开面板不产生任何开销。
--
-- 防抖：拖动滑条会让 convar 连续变化，而 RefreshScale 会重建整个内容区。
-- 若在按住鼠标拖动期间重建，正在拖的那个滑块会被销毁，手感直接断掉。
-- 所以统一延迟到「鼠标松开之后」再重建一次。
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true

    local function step()
        if not IsValid(WindowInstance) then refreshQueued = false return end
        -- 面板只是隐藏（F4 关掉了）时不需要重排，等下次打开再说
        if not WindowInstance:IsVisible() then refreshQueued = false return end
        -- 玩家还按着鼠标（正在拖滑条）：稍后再看
        if input.IsMouseDown(MOUSE_LEFT) then
            timer.Simple(0.1, step)
            return
        end
        refreshQueued = false
        WindowInstance:RefreshScale()
    end

    timer.Simple(0, step)
end

cvars.AddChangeCallback("zs_interfacesize", function()
    -- 等本次 convar 回调链（cl_options 的 HUD 重排）跑完再重建，避免读到旧 InterfaceSize
    QueueRefresh()
end, "ZS_OptionsPanelRescale")

hook.Add("OnScreenSizeChanged", "ZS_OptionsPanelRescale", function()
    QueueRefresh()
end)
