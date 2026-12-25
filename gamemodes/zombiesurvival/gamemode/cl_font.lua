--[[
    字体总表（客户端唯一字体创建入口）

    游戏内位置：HUD、计分板、背包、商店、3D2D 世界文字；F4 → 界面和HUD → 字体设置
    文件位置：
        本文件    gamemode/cl_font.lua       全部全局字体的定义与创建（ZSFont）
        入口      gamemode/cl_init.lua       GM:Initialize 调 ZSFont.CreateAll()
        重建      gamemode/cl_init.lua       OnScreenSizeChanged 调 ZSFont.CreateScalingFonts()
                  gamemode/cl_options.lua    zs_interfacesize 变化时同上
        玩家配置  DATA/zs_fonts/config.json   F4 字体编辑器保存的覆盖值
        编辑器    gamemode/vgui/poptions.lua  OpenRealtimeFontEditor 读写 ZSFont
    常改：
        1. 改字号 / 粗细 / 族名     → 改 §3 对应条目，不要散回各面板
        2. 新增全局字体             → 加进 §3 对应组；创建顺序 static → 3D → 非缩放 → 缩放
        3. 让字体可被玩家修改       → 加进 §2 CustomDefinitions（F4 会出现一行）
        4. 只在一个文件里用的字体   → 留在那个文件，登记到 §6 LocalFonts（只描述不创建）

    分区：
        §1 字体族常量与旧式封装
        §2 玩家可自定义字体（CustomDefinitions）
        §3 固定字体（Static / 3D / 非缩放 / 缩放）
        §4 配置读写（zs_fonts/config.json）
        §5 创建入口（CreateAll / Initialize）
        §6 局部字体清单（LocalFonts，不创建，只登记）
        §7 钩子与命令
]]

ZSFont = ZSFont or {}

-- ============================================================================
-- §1 字体族常量与旧式封装
-- ============================================================================
-- 带空格的族名必须与随包 ttf / 系统字体完全一致：写错会静默回退 Tahoma，
-- 而 Tahoma 没有 CJK 字形，绘制时会逐字形回退查找，是明显的帧开销。
ZSFont.Family = {
    GHOULISH = "Ghoulish Fright AOE",
    REMINGTON = "Remington Noiseless",
    TYPENOKSIDI = "typenoksidi",
    HIDDEN = "hidden",
    HARMONY = "HarmonyOS Sans SC",
    SOURCE_SANS = "HarmonyOS Sans SC",
}

local F_GHOULISH = ZSFont.Family.GHOULISH
local F_REMINGTON = ZSFont.Family.REMINGTON
local F_TYPENOKSIDI = ZSFont.Family.TYPENOKSIDI
local F_HIDDEN = ZSFont.Family.HIDDEN
local F_HARMONY = ZSFont.Family.HARMONY

-- 旧 HUD 字号的统一加成：所有 ZSHUD* / ZSScoreBoard* 都按 screenscale * (基准 + 加成) 建。
-- 历史值 8，改它会整体推移这些字号（UI 布局按字号留了高度，别随手动）。
local SIZE_ADD = 8
local WEIGHT_BASE = 0

-- 旧式字体封装：cl_init 时代的全局 helper。外部脚本可能仍在调用，保持名字与签名不变。
function surface.CreateLegacyFont(font, size, weight, antialias, additive, name, shadow, outline, blursize)
    surface.CreateFont(name, {font = font, size = size, weight = weight, antialias = antialias, additive = additive, shadow = shadow, outline = outline, blursize = blursize})
end

-- ============================================================================
-- §2 玩家可自定义字体
-- ============================================================================
-- 每个条目会在 F4 → 界面和HUD → 字体设置 里出现一行；玩家改动保存到
-- DATA/zs_fonts/config.json，启动时覆盖 default。
-- default 的 size 是固定像素（不乘 BetterScreenScale），与旧编辑器行为一致；
-- 需要随分辨率缩放的字体请放到 §3，并让面板派生自己的缩放副本（见 ptutorial）。
ZSFont.CustomDefinitions = {
    -- 武器/物品名字（3D 显示）
    ["weapon_name_ssp"] = {
        name = "武器/物品名字 (3D显示)",
        desc = "3D 世界里的武器/物品名字；prop_weapon、prop_invitem 使用。",
        default = { font = ZSFont.Family.SOURCE_SANS, size = 40, weight = 500, extended = true, antialias = true }
    },
    -- 物品属性说明（小号字体）
    ["weapon_name_ssp_small"] = {
        name = "物品属性说明 (小号)",
        desc = "商店标签页与地面物品/武器提示的小号说明字；pworth、prop_invitem、prop_weapon 使用。",
        default = { font = ZSFont.Family.SOURCE_SANS, size = 36, weight = 500, extended = true, antialias = true }
    },
    -- 屏幕 HUD 主要字体
    ["zstutorial"] = {
        name = "屏幕HUD主要字体",
        desc = "教程/HUD 主标题；ptutorial 会派生缩放副本 zs_tutorial_title_scaled。",
        default = { font = F_HARMONY, size = 64, weight = 500, extended = true, antialias = true }
    },
    -- 屏幕 HUD 次要/小字体
    ["zstutorial_text"] = {
        name = "屏幕HUD次要/小字体",
        desc = "教程/HUD 正文；ptutorial 会派生缩放副本 zs_tutorial_text_scaled。",
        default = { font = F_HARMONY, size = 52, weight = 500, extended = true, antialias = true }
    },
    -- 防线显示字体
    ["BarrierFont"] = {
        name = "防线显示字体",
        desc = "钉子/防线血量与提示文字；prop_nail 使用。",
        default = { font = F_HARMONY, size = 36, weight = 500, extended = true, antialias = true }
    },
    -- 商店介绍字体
    ["zs_wortharsenal"] = {
        name = "商店介绍字体",
        desc = "商店详情、增益枪面板正文；pworth、parsenal、weapon_zs_buffgun 使用。",
        default = { font = F_HARMONY, size = 25, weight = 350, extended = true, antialias = true }
    },
}

-- ============================================================================
-- §3 固定字体
-- ============================================================================
-- 这些字体不允许玩家改字号；条目顺序与历史行为一致（同名重复定义时后者覆盖前者）。

-- ----------------------------------------------------------------------------
-- 3.1 装载期固定字体：3D 世界文字与武器飘字
-- ----------------------------------------------------------------------------
function ZSFont.CreateStaticFonts()
    -- 近战招架/格挡飘字（melee_parry_text / melee_block_text）
    surface.CreateFont("zs_floatingtext_melee", {
        font = F_TYPENOKSIDI,
        extended = false,
        size = 40,
        shadow = true,
        outline = true,
    })

    -- 长剑等武器的 3D 文字
    surface.CreateFont("ZSM_Coolvetica", {
        font = "Coolvetica",
        extended = false,
        size = 25,
        shadow = true,
        outline = true,
    })

    surface.CreateFont("ZSM_CoolveticaBlur", {
        font = "Coolvetica",
        extended = false,
        size = 25,
        shadow = true,
        outline = true,
        blursize = 3,
    })

    -- CS 风格大号字（击杀提示等）
    surface.CreateFont("csfont", {
        font = "csd",
        extended = false,
        size = 65,
        weight = 0,
        blursize = 0,
        scanlines = 0,
    })

    -- 武器 3D 名字（固定 22 / 35 号，非缩放）
    surface.CreateFont("RemingtonNoiseless", {
        font = F_REMINGTON,
        extended = false,
        size = 22,
        shadow = true,
        outline = true,
    })

    surface.CreateFont("RemingtonNoiselessBlur", {
        font = F_REMINGTON,
        extended = false,
        size = 22,
        shadow = true,
        outline = true,
        blursize = 3,
    })

    surface.CreateFont("Typenoksidi", {
        font = F_TYPENOKSIDI,
        extended = false,
        size = 22,
        shadow = true,
        outline = true,
    })

    surface.CreateFont("TypenoksidiBlur", {
        font = F_TYPENOKSIDI,
        extended = false,
        size = 22,
        shadow = true,
        outline = true,
        blursize = 3,
    })

    surface.CreateFont("GhoulishFrightAOE", {
        font = F_GHOULISH,
        extended = false,
        size = 35,
        shadow = true,
        outline = true,
    })

    surface.CreateFont("GhoulishFrightAOEBlur", {
        font = F_GHOULISH,
        extended = false,
        size = 35,
        shadow = true,
        outline = true,
        blursize = 3,
    })
end

-- ----------------------------------------------------------------------------
-- 3.2 3D2D 世界空间字体（固定像素，不随分辨率缩放）
-- ----------------------------------------------------------------------------
function ZSFont.Create3DFonts()
    local size3D = 0
    local weight3D = 0

    surface.CreateLegacyFont(F_HIDDEN, 28 + size3D, weight3D, false, false, "ZS3D2DFontSmaller", false, true)
    surface.CreateLegacyFont(F_HIDDEN, 48 + size3D, weight3D, false, false, "ZS3D2DFontSmall", false, true)
    surface.CreateLegacyFont(F_HIDDEN, 72 + size3D, weight3D, false, false, "ZS3D2DFont", false, true)
    surface.CreateLegacyFont(F_HIDDEN, 128 + size3D, weight3D, false, false, "ZS3D2DFontBig", false, true)
    surface.CreateLegacyFont(F_HIDDEN, 28 + size3D, weight3D, false, false, "ZS3D2DFontSmallerBlur", false, false, 16)
    surface.CreateLegacyFont(F_HIDDEN, 48 + size3D, weight3D, false, false, "ZS3D2DFontSmallBlur", false, false, 16)
    surface.CreateLegacyFont(F_HIDDEN, 72 + size3D, weight3D, false, false, "ZS3D2DFontBlur", false, false, 16)
    surface.CreateLegacyFont(F_HIDDEN, 128 + size3D, weight3D, false, false, "ZS3D2DFontBigBlur", false, false, 16)

    surface.CreateLegacyFont(F_GHOULISH, 40 + size3D, weight3D, false, false, "ZS3D2DFont2Smaller", false, true)
    surface.CreateLegacyFont(F_GHOULISH, 48 + size3D, weight3D, false, false, "ZS3D2DFont2Small", false, true)
    surface.CreateLegacyFont(F_GHOULISH, 72 + size3D, weight3D, false, false, "ZS3D2DFont2", false, true)
    surface.CreateLegacyFont(F_GHOULISH, 128 + size3D, weight3D, false, false, "ZS3D2DFont2Big", false, true)
    surface.CreateLegacyFont(F_GHOULISH, 40 + size3D, weight3D, false, false, "ZS3D2DFont2SmallerBlur", false, false, 16)
    surface.CreateLegacyFont(F_GHOULISH, 48 + size3D, weight3D, false, false, "ZS3D2DFont2SmallBlur", false, false, 16)
    surface.CreateLegacyFont(F_GHOULISH, 72 + size3D, weight3D, false, false, "ZS3D2DFont2Blur", false, false, 16)
    surface.CreateLegacyFont(F_GHOULISH, 128 + size3D, weight3D, false, false, "ZS3D2DFont2BigBlur", false, false, 16)

    surface.CreateLegacyFont(F_REMINGTON, 14 + size3D, weight3D, false, false, "ZS3D2DUnstyleTiny", false, true)
    surface.CreateLegacyFont(F_REMINGTON, 24 + size3D, weight3D, false, false, "ZS3D2DUnstyleSmallest", false, true)
    surface.CreateLegacyFont(F_REMINGTON, 36 + size3D, weight3D, false, false, "ZS3D2DUnstyleSmaller", false, true)

    surface.CreateFont("3D2D_Typenoksidi", {font = F_TYPENOKSIDI, extended = false, size = 128, shadow = true, outline = true})
    surface.CreateFont("3D2D_TypenoksidiBlur", {font = F_TYPENOKSIDI, blursize = 4, extended = false, size = 128, shadow = true, outline = true})
    surface.CreateFont("3D2D_Typenoksidi_Small", {font = F_TYPENOKSIDI, extended = false, size = 80, shadow = true, outline = true})
    surface.CreateFont("3D2D_Typenoksidi_SmallBlur", {font = F_TYPENOKSIDI, blursize = 4, extended = false, size = 80, shadow = true, outline = true})
    surface.CreateFont("3D2D_Typenoksidi_Smallest", {font = F_TYPENOKSIDI, extended = false, size = 60, shadow = true, outline = true})
    surface.CreateFont("3D2D_Typenoksidi_SmallestBlur", {font = F_TYPENOKSIDI, blursize = 4, extended = false, size = 60, shadow = true, outline = true})
end

-- ----------------------------------------------------------------------------
-- 3.3 非缩放字体（固定像素；屏幕空间，但字号不跟 BetterScreenScale）
-- ----------------------------------------------------------------------------
function ZSFont.CreateNonScaleFonts()
    surface.CreateLegacyFont("tahoma", 96, 1000, true, false, "zshintfont", false, true)

    -- GMod13 改过 Default* 的默认值，这里按旧值重建一份具名字体。
    surface.CreateFont("DefaultFontVerySmall", {font = "tahoma", size = 10, weight = 0, antialias = false})
    surface.CreateFont("DefaultFontSmall", {font = "tahoma", size = 11, weight = 0, antialias = false})
    surface.CreateFont("DefaultFontSmallDropShadow", {font = "tahoma", size = 11, weight = 0, shadow = true, antialias = false})
    surface.CreateFont("DefaultFont", {font = "tahoma", size = 13, weight = 500, antialias = false})
    surface.CreateFont("DefaultFontAA", {font = "tahoma", size = 13, weight = 500, antialias = true})
    surface.CreateFont("DefaultFontBold", {font = "tahoma", size = 13, weight = 1000, antialias = false})
    surface.CreateFont("DefaultFontLarge", {font = "tahoma", size = 16, weight = 0, antialias = false})
    surface.CreateFont("DefaultFontLargeAA", {font = "tahoma", size = 16, weight = 0, antialias = true})
    surface.CreateFont("DefaultFontLargest", {font = "tahoma", size = 22, weight = 0, antialias = false})
    surface.CreateFont("DefaultFontLargestAA", {font = "tahoma", size = 22, weight = 0, antialias = true})

    surface.CreateFont("ZSA_HUD_Name", {font = "Trebuchet24", size = 24, weight = 500, extended = true})
    surface.CreateFont("ZSA_HUD_Clip", {font = "Trebuchet24", size = 32, weight = 500, extended = true})
    surface.CreateFont("ZSA_HUD_Ammo", {font = "Trebuchet24", size = 20, weight = 500, extended = true})

    -- ⚠ 历史遗留：这四条原本引用 fontfamilyRemington，而该变量从未定义（nil），
    -- 引擎按默认字体创建；它们会覆盖 §3.1 里的同名字体（RemingtonNoiseless*）。
    -- 为不改变现有观感，这里继续传 nil。要修正观感（真的用 Remington Noiseless），
    -- 把 legacyRemington 改成 F_REMINGTON 前先确认武器 HUD/3D 名字的最终效果。
    local legacyRemington
    surface.CreateFont("RemingtonNoiseless_Big", {font = legacyRemington, extended = false, size = 40, shadow = true, outline = true})
    surface.CreateFont("RemingtonNoiseless_BigBlur", {font = legacyRemington, extended = false, size = 40, shadow = true, outline = true, blursize = 4})
    surface.CreateFont("RemingtonNoiseless", {font = legacyRemington, extended = false, size = 22, shadow = true, outline = true})
    surface.CreateFont("RemingtonNoiselessBlur", {font = legacyRemington, extended = false, size = 22, shadow = true, outline = true, blursize = 4})

    -- 族名 "HarmonyOS Sans SC"（无空格）；带空格写法静默回退 Tahoma（无 CJK 字形，逐字形回退查找有帧开销）
    surface.CreateFont("ZS2DFontHarmonySmall", {font = F_HARMONY, size = 24, weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZS2DFontHarmony", {font = F_HARMONY, size = 28, weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZS2DFontHarmonyMiddle", {font = F_HARMONY, size = 34, weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZS2DFontHarmonyBig", {font = F_HARMONY, size = 50, weight = 200, extended = true, antialias = true})
end

-- ----------------------------------------------------------------------------
-- 3.4 缩放字体（字号 = BetterScreenScale() * 基准）
-- ----------------------------------------------------------------------------
-- 玩家在游戏内改分辨率 / zs_interfacesize 时会再次调用本函数。
function ZSFont.CreateScalingFonts()
    local fontaa = true
    local fontshadow = false
    local fontoutline = true

    local screenscale = BetterScreenScale()

    -- 击杀提示
    surface.CreateLegacyFont("csd", screenscale * 42, 100, true, false, "zsdeathnoticecs", false, false)
    surface.CreateLegacyFont("HL2MP", screenscale * 42, 100, true, false, "zsdeathnotice", false, false)
    surface.CreateLegacyFont("csd", screenscale * 96, 100, true, false, "zsdeathnoticecsws", false, false)
    surface.CreateLegacyFont("HL2MP", screenscale * 96, 100, true, false, "zsdeathnoticews", false, false)
    surface.CreateLegacyFont("csd", screenscale * 72, 100, true, false, "zsdeathnoticecspa", false, false)
    surface.CreateLegacyFont("HL2MP", screenscale * 72, 100, true, false, "zsdeathnoticepa", false, false)

    -- HUD 主字号（Ghoulish）
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (16 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontTiny", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (20 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallest", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (22 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmaller", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (28 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmall", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (42 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFont", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (72 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontBig", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (16 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontTinyBlur", false, false, 8)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (22 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallerBlur", false, false, 8)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (28 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallBlur", false, false, 8)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (42 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontBlur", false, false, 8)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (72 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontBigBlur", false, false, 8)

    surface.CreateLegacyFont(F_GHOULISH, screenscale * (20 + SIZE_ADD / 2), 0, fontaa, false, "ZSAmmoName", false, false)

    -- 武器 HUD 右下角：大字体弹匣数字 / 小字体备弹数字（备弹叠在弹匣数字下方）
    surface.CreateFont("ZSWeaponHUDClip", {font = "Tahoma", size = math.max(34, screenscale * 62), weight = 700, antialias = true, outline = true, extended = true})
    surface.CreateFont("ZSWeaponHUDReserve", {font = "Tahoma", size = math.max(20, screenscale * 36), weight = 500, antialias = true, outline = true, extended = true})

    -- 计分板字体与布局统一走同一个 BetterScreenScale，避免布局和字号使用不同的下限
    local liscreenscale = BetterScreenScale()

    surface.CreateLegacyFont(F_GHOULISH, liscreenscale * (32 + SIZE_ADD), WEIGHT_BASE, true, false, "ZSScoreBoardTitle", false, true)
    surface.CreateLegacyFont(F_GHOULISH, liscreenscale * (22 + SIZE_ADD), WEIGHT_BASE, true, false, "ZSScoreBoardSubTitle", false, true)
    surface.CreateLegacyFont(F_GHOULISH, liscreenscale * (16 + SIZE_ADD), WEIGHT_BASE, true, false, "ZSScoreBoardPlayer", false, true)
    surface.CreateLegacyFont(F_GHOULISH, liscreenscale * (24 + SIZE_ADD), WEIGHT_BASE, true, false, "ZSScoreBoardHeading", false, false)
    surface.CreateLegacyFont("arial", 18 * liscreenscale, 0, true, false, "ZSScoreBoardPlayerSmall", false, true)
    surface.CreateLegacyFont("arial", 15 * liscreenscale, 0, true, false, "ZSScoreBoardPlayerSmaller", false, true)
    surface.CreateLegacyFont("tahoma", 11 * liscreenscale, 0, true, false, "ZSScoreBoardPing")

    -- 无阴影版 HUD 字号（NS = No Shadow）
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (16 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontTinyNS", false, false)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (20 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallestNS", false, false)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (22 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallerNS", false, false)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (28 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontSmallNS", false, false)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (42 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontNS", false, false)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (72 + SIZE_ADD), WEIGHT_BASE, fontaa, false, "ZSHUDFontBigNS", false, false)

    -- 正文（Remington）
    surface.CreateLegacyFont(F_REMINGTON, screenscale * 13, WEIGHT_BASE, fontaa, false, "ZSBodyTextFontSmall", fontshadow)
    surface.CreateLegacyFont(F_REMINGTON, screenscale * 15, WEIGHT_BASE, fontaa, false, "ZSBodyTextFont", fontshadow, fontoutline)
    surface.CreateLegacyFont(F_REMINGTON, screenscale * 20, WEIGHT_BASE, fontaa, false, "ZSBodyTextFontBig", fontshadow, fontoutline)

    surface.CreateLegacyFont(F_GHOULISH, screenscale * (20 + SIZE_ADD), 0, true, false, "ZSDamageResistance", false, true)
    surface.CreateLegacyFont(F_GHOULISH, screenscale * (20 + SIZE_ADD), 0, true, false, "ZSDamageResistanceBlur", false, true)

    surface.CreateFont("ZSXPBar", {font = "tahoma", size = screenscale * 14, weight = 500, antialias = false, shadow = true})

    -- 非缩放字体族的缩放副本：原 ZS2DFontHarmony* 等写死字号，仅供按 BetterScreenScale
    -- 布局的面板使用（poptions / 计分板悬停卡 / 状态 HUD / Instinct HUD）。
    -- 3D2D 世界空间文字不要用这些，仍用原始固定字号版本。
    surface.CreateFont("ZS2DFontHarmonySmallS", {font = F_HARMONY, size = math.max(10, screenscale * 24), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZS2DFontHarmonyS", {font = F_HARMONY, size = math.max(12, screenscale * 28), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZS2DFontHarmonyMiddleS", {font = F_HARMONY, size = math.max(14, screenscale * 34), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZsStatusFontModern", {font = "Roboto", size = math.max(12, screenscale * 26), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZSInstinctName", {font = "Trebuchet MS", size = math.max(12, screenscale * 24), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZSInstinctStat", {font = "Trebuchet MS", size = math.max(10, screenscale * 18), weight = 500, extended = true, antialias = true})
    surface.CreateFont("ZSDefaultFontSmall", {font = "tahoma", size = math.max(8, screenscale * 13), weight = 500, antialias = false})
end

-- ============================================================================
-- 3.5 字体参数速查（注释示例，不执行）
-- ============================================================================
--[[
surface.CreateFont("TextName", {
	font = "FontName", -- 字体族名
	size = 28, -- 字体大小
	weight = 500, -- 字体粗细(100-1000)
	antialias = true, -- 是否抗锯齿
	extended = true, -- 是否支持更多字符集
	shadow = false, -- 是否有阴影
	outline = false, -- 是否有描边
	blursize = 0, -- 描边宽度
	scanlines = 0, -- 扫描线宽度
	additive = false, -- 是否使用加法混合
	italic = false, -- 是否斜体
	strikeout = false, -- 是否删除线
	underline = false, -- 是否下划线
	-- 等等更多参数可以查阅 wiki
})
]]

-- ============================================================================
-- §4 配置读写（DATA/zs_fonts/config.json）
-- ============================================================================
-- 读：默认值打底，再用玩家存档覆盖（存档只存 §2 的 id → 参数）。
function ZSFont.GetConfig()
    local config = {}

    for id, data in pairs(ZSFont.CustomDefinitions) do
        config[id] = table.Copy(data.default)
    end

    if file.Exists("zs_fonts/config.json", "DATA") then
        local saved = util.JSONToTable(file.Read("zs_fonts/config.json", "DATA"))
        if saved then
            table.Merge(config, saved)
        end
    end

    return config
end

-- 写：F4 编辑器保存整份配置（含未改动的条目），保持旧文件格式。
function ZSFont.SaveConfig(fullConfig)
    if not file.Exists("zs_fonts", "DATA") then file.CreateDir("zs_fonts") end
    file.Write("zs_fonts/config.json", util.TableToJSON(fullConfig, true))
end

-- 只应用"玩家可改"的那几款字体（其余由 §3 固定创建）。
function ZSFont.ApplyCustom()
    local config = ZSFont.GetConfig()

    for id, params in pairs(config) do
        surface.CreateFont(id, params)
    end

    print("[ZSFont] 玩家自定义字体已应用")
end

-- ============================================================================
-- §5 创建入口
-- ============================================================================
-- 全量创建：启动时由 GM:Initialize 调一次；顺序与历史一致（同名重复定义时后者覆盖前者）。
function ZSFont.CreateAll()
    ZSFont.CreateStaticFonts()
    ZSFont.Create3DFonts()
    ZSFont.CreateNonScaleFonts()
    ZSFont.CreateScalingFonts()
    ZSFont.ApplyCustom()
end

-- 兼容旧名字（zs_reload_fonts / sv_devreload 调用）：只重新应用玩家自定义字体。
function ZSFont.Initialize()
    ZSFont.ApplyCustom()
end

-- ============================================================================
-- §6 局部字体清单（只登记，不创建）
-- ============================================================================
-- 只在一个文件里创建、使用的字体不搬进本文件：它们的字号/生命周期和对应面板绑定，
-- 集中反而会互相牵制。这里登记"在哪、干什么、什么时候重建"，改之前先看那个文件。
ZSFont.LocalFonts = {
    {
        ids = {"12ptFont", "24ptFont"},
        file = "entities/weapons/swep_construction_kit/client.lua",
        desc = "建造工具建造菜单的说明文字（Arial 12 / 24，固定字号，不随分辨率重建）。",
    },
    {
        ids = {"dexfont_med"},
        file = "gamemode/vgui/dexroundedpanel.lua",
        desc = "DEX 圆角面板默认标题字（impact 19，带描边）。",
    },
    {
        ids = {"ZS_DebugTitle", "ZS_DebugName", "ZS_DebugDesc", "ZS_DebugMeta"},
        file = "gamemode/vgui/pdebugmenu.lua",
        desc = "调试菜单的标题 / 名称 / 描述 / ConVar 名（HarmonyOS + Consolas）。装载、Initialize、OnScreenSizeChanged 各建一次。",
    },
    {
        ids = {"ZSInvAmmoCount"},
        file = "gamemode/vgui/dammobar.lua",
        desc = "背包弹药横栏的数量字（Harmony 17 加粗）。首次绘制懒创建，分辨率变化后重建。",
    },
    {
        ids = {"PINV_FontTitle", "PINV_FontItem", "PINV_FontRow", "PINV_FontSmall"},
        file = "gamemode/vgui/pinventory.lua",
        desc = "ALT 背包的四级文字（标题 / 物品名 / 行 / 小字），首次 Init 时按 BetterScreenScale 创建。",
    },
    {
        ids = {"zs_tutorial_title_scaled", "zs_tutorial_text_scaled"},
        file = "gamemode/vgui/ptutorial.lua",
        desc = "教程窗口按缩放派生出的标题 / 正文副本，源字体是 §2 的 zstutorial / zstutorial_text；缩放值变化时重建。",
    },
    {
        ids = {"ZSFont_Temp_Preview"},
        file = "gamemode/vgui/poptions.lua",
        desc = "F4 字体编辑器的实时预览临时字体，每次拖动控件重建，关窗即弃。",
    },
    {
        ids = {"weapon_name_ssp_small_tab<N>"},
        file = "gamemode/vgui/pworth.lua",
        desc = "商店标签放不下时按 2px 步进缩小的副本，N 是实际字号；参数取自 §2 的 weapon_name_ssp_small。",
    },
    {
        ids = {"<kit>cart"},
        file = "gamemode/vgui/pworth.lua",
        desc = "购物车图标字（csd / HL2MP），按图标高度创建一次后按名字缓存。",
    },
    {
        ids = {"<kit>pafit<N>"},
        file = "gamemode/vgui/parsenal.lua",
        desc = "物品面板击杀图标字，按图标框高度适配字号；N 是像素，按名字缓存避免重复重建。",
    },
}

-- ============================================================================
-- §7 钩子与命令
-- ============================================================================
-- 引擎 Initialize 钩子：确保玩家自定义字体在面板开始绘制前已应用。
hook.Add("Initialize", "ZSFont_Init", function()
    ZSFont.Initialize()
end)

-- 调试命令：重新应用玩家自定义字体（改字体文件 / 出现方块字时用）。
concommand.Add("zs_reload_fonts", function()
    ZSFont.Initialize()
end)
