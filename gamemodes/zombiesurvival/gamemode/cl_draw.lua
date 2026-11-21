-- ============================================================
-- cl_draw.lua - 客户端绘制辅助函数
-- 提供带模糊效果的文本绘制、圆角矩形边框、任意四边形、
-- 圆弧/空心圆环、余弦插值及加粗描边等自定义绘制功能
-- ============================================================

-- 缓存原始绘制函数引用以提高性能（避免重复查表）
local draw_SimpleText = draw.SimpleText
local draw_DrawText = draw.DrawText

-- 字体模糊偏移量变量，由定时器不断随机更新以产生动态抖动效果
local FontBlurX = 0
local FontBlurX2 = 0
local FontBlurY = 0
local FontBlurY2 = 0

-- 定时器：每0.1秒更新一次字体模糊偏移量，模拟屏幕抖动/发光效果
timer.Create("fontblur", 0.1, 0, function()
	FontBlurX = math.random(-8, 8)
	FontBlurX2 = math.random(-8, 8)
	FontBlurY = math.random(-8, 8)
	FontBlurY2 = math.random(-8, 8)
end)

-- 两层模糊效果所使用的颜色常量
local color_blur1 = Color(60, 60, 60, 220)  -- 第一层模糊（较亮，透明度较高）
local color_blur2 = Color(40, 40, 40, 140)  -- 第二层模糊（较暗，透明度较低）

-- 带双重偏移模糊效果的 SimpleText 绘制函数
function draw.SimpleTextBlur(text, font, x, y, col, xalign, yalign)
	if GAMEMODE.FontEffects then
		color_blur1.a = col.a * 0.85
		color_blur2.a = col.a * 0.55
		draw_SimpleText(text, font, x + FontBlurX, y + FontBlurY, color_blur1, xalign, yalign)
		draw_SimpleText(text, font, x + FontBlurX2, y + FontBlurY2, color_blur2, xalign, yalign)
	end
	draw_SimpleText(text, font, x, y, col, xalign, yalign)
end

-- 带双重偏移模糊效果的 DrawText 绘制函数
function draw.DrawTextBlur(text, font, x, y, col, xalign)
	if GAMEMODE.FontEffects then
		color_blur1.a = col.a * 0.85
		color_blur2.a = col.a * 0.55
		draw_DrawText(text, font, x + FontBlurX, y + FontBlurY, color_blur1, xalign)
		draw_DrawText(text, font, x + FontBlurX2, y + FontBlurY2, color_blur2, xalign)
	end
	draw_DrawText(text, font, x, y, col, xalign)
end

-- 用于 SimpleTextBlurry/DrawTextBlurry 的临时颜色变量，避免重复创建
local colBlur = Color(0, 0, 0)

-- 带单层随机透明度模糊的 SimpleText 绘制函数（使用独立的 Blur 字体变体）
function draw.SimpleTextBlurry(text, font, x, y, col, xalign, yalign)
	if GAMEMODE.FontEffects then
		colBlur.r = col.r
		colBlur.g = col.g
		colBlur.b = col.b
		colBlur.a = col.a * math.Rand(0.35, 0.6)

		draw_SimpleText(text, font.."Blur", x, y, colBlur, xalign, yalign)
	end
	draw_SimpleText(text, font, x, y, col, xalign, yalign)
end

-- 带单层随机透明度模糊的 DrawText 绘制函数（使用独立的 Blur 字体变体）
function draw.DrawTextBlurry(text, font, x, y, col, xalign)
	if GAMEMODE.FontEffects then
		colBlur.r = col.r
		colBlur.g = col.g
		colBlur.b = col.b
		colBlur.a = col.a * math.Rand(0.35, 0.6)

		draw_DrawText(text, font.."Blur", x, y, colBlur, xalign)
	end
	draw_DrawText(text, font, x, y, col, xalign)
end

-- 缓存圆角纹理材质（与原版 draw.RoundedBoxEx 一致的五档尺寸）
local matCorner8 = Material("gui/corner8")
local matCorner16 = Material("gui/corner16")
local matCorner32 = Material("gui/corner32")
local matCorner64 = Material("gui/corner64")
local matCorner512 = Material("gui/corner512")

-- 按圆角半径选纹理档位（半径越大用越大的角纹理，否则角会被拉伸成硬边）
local function ResolveHollowCornerMaterial(radius)
    if radius > 64 then return matCorner512 end
    if radius > 32 then return matCorner64 end
    if radius > 16 then return matCorner32 end
    if radius > 8 then return matCorner16 end
    return matCorner8
end

-- 绘制空心圆角矩形（四条边框矩形 + 四角圆角纹理）
-- [修复] 旧实现三个问题：
--   1. 边线厚度用 borderWidth-1、角块却用 borderWidth，两者错开 1px，角与边接不上；
--   2. 半径没有夹到宽高的一半，矮控件/细条会算出负宽高的边框，整框退化成实心方块；
--   3. 纹理只有 8/16 两档，半径 >16 时角被拉伸。
-- 现在：半径统一夹取 + 边线与角块同尺寸 + 五档纹理 + 退化时直接画直角描边。
function draw.RoundedBoxHollow(borderWidth, x, y, width, height, color)
    x = math.Round(x)
    y = math.Round(y)
    width = math.Round(width)
    height = math.Round(height)

    if not color then return end
    surface.SetDrawColor(color.r or 255, color.g or 255, color.b or 255, color.a or 255)

    -- 线宽必须 >=1 才有可见边框
    local line = math.max(1, math.Round(borderWidth))

    -- 尺寸退化：没有任何可用面积时直接返回，避免画出负宽高矩形
    if width <= 0 or height <= 0 then return end

    -- 半径不得超过短边的一半（否则四角与四条边互相重叠成实心块）
    local radius = math.min(line, math.floor(width / 2), math.floor(height / 2))
    if radius < 2 then
        -- 太小装不下圆角：退化成直角空心描边。
        -- 不用 surface.DrawOutlinedRect 的 thickness 参数（部分 GMod 版本不认第五个参数，
        -- 会退回 1px），这里直接用四条矩形手画，跨版本行为一致。
        local fl = math.min(line, math.floor(width / 2), math.floor(height / 2))
        if fl < 1 then
            -- 连 1px 边都装不下（宽或高为 0/1）：直接实心填充，避免负宽高
            surface.DrawRect(x, y, width, height)
            return
        end
        surface.DrawRect(x, y, width, fl)                                        -- 上
        surface.DrawRect(x, y + height - fl, width, fl)                          -- 下
        surface.DrawRect(x, y + fl, fl, height - fl * 2)                         -- 左
        surface.DrawRect(x + width - fl, y + fl, fl, height - fl * 2)            -- 右
        return
    end

    -- 四条边：厚度与角块同尺寸，首尾正好相接。
    -- [抗缝隙] 每条边向角块方向多伸 1px，垫在角块底下：角纹理缩小时内侧会因过滤
    -- 变半透明，没有实色垫底就会透出背景，视觉上就是"边与角之间有条缝"。
    local ov = 1
    surface.DrawRect(x + radius - ov, y, width - (radius - ov) * 2, line)                       -- 上
    surface.DrawRect(x + radius - ov, y + height - line, width - (radius - ov) * 2, line)       -- 下
    surface.DrawRect(x, y + radius - ov, line, height - (radius - ov) * 2)                      -- 左
    surface.DrawRect(x + width - line, y + radius - ov, line, height - (radius - ov) * 2)       -- 右

    surface.SetMaterial(ResolveHollowCornerMaterial(radius))

    -- 四角：统一用 radius 作为绘制尺寸（旧版这里用 borderWidth，与边线错位）
    surface.DrawTexturedRectUV(x, y, radius, radius, 0, 0, 1, 1)                                       -- 左上
    surface.DrawTexturedRectUV(x + width - radius, y, radius, radius, 1, 0, 0, 1)                       -- 右上
    surface.DrawTexturedRectUV(x, y + height - radius, radius, radius, 0, 1, 1, 0)                      -- 左下
    surface.DrawTexturedRectUV(x + width - radius, y + height - radius, radius, radius, 1, 1, 0, 0)     -- 右下
end

-- 存储四边形顶点坐标，复用此表避免重复创建表对象（性能优化）
local quadVerts = {{}, {}, {}, {}}

-- ============================================================
-- 绘制任意四边形（使用 DrawPoly 绘制多边形）
-- x1~y4：四个顶点的屏幕坐标
-- color：填充颜色
-- ============================================================
function surface.DrawQuad(x1, y1, x2, y2, x3, y3, x4, y4,color)
    quadVerts[1].x, quadVerts[1].y = x1, y1
    quadVerts[2].x, quadVerts[2].y = x2, y2
    quadVerts[3].x, quadVerts[3].y = x3, y3
    quadVerts[4].x, quadVerts[4].y = x4, y4
    -- 注：原代码中有一行被注释掉的 surface.DrawPoly(quadVerts)，此处已移除
    surface.SetDrawColor(color.r, color.g, color.b, color.a)
    surface.DrawPoly(quadVerts)
end

-- 角度转换常量：度转弧度（math.pi / 180）
local degToRad = math.pi / 180
local drawQuad = surface.DrawQuad

-- ============================================================
-- 绘制圆弧环形（从内半径到外半径）
-- centerX, centerY：圆心坐标
-- innerRadius：内圈半径
-- outerRadius：外圈半径
-- startAngle：起始角度（度）
-- endAngle：结束角度（度）
-- segments：分段数，值越大圆弧越平滑
-- color：填充颜色
-- ============================================================
function surface.DrawArc(centerX, centerY, innerRadius, outerRadius, startAngle, endAngle, segments,color)
    startAngle, endAngle = startAngle * degToRad, endAngle * degToRad
    local angleStep = (endAngle - startAngle) / segments
    local prevX, prevY = math.cos(startAngle), math.sin(startAngle)
    
    -- 逐段绘制环形四边形
    for i = 0, segments - 1 do
        local angle = i * angleStep + startAngle
        local currX, currY = prevX, prevY
        prevX, prevY = math.cos(angle + angleStep), math.sin(angle + angleStep)

        -- 使用 DrawQuad 绘制每段环形分段
        drawQuad(
            centerX + currX * innerRadius, centerY + currY * innerRadius,
            centerX + currX * outerRadius, centerY + currY * outerRadius,
            centerX + prevX * outerRadius, centerY + prevY * outerRadius,
            centerX + prevX * innerRadius, centerY + prevY * innerRadius,
            color
        )
    end
end

-- 用于 HollowCircle 背景的材质，确保半透明颜色能正确渲染（alpha 混合必需）
local matAlphaBack = Material("vgui/white")

-- 绘制圆弧段的便捷封装函数（自动设置纹理后调用 DrawArc）
function DrawArcSegment(centerX, centerY, innerR, outerR, startAng, endAng, color, segments)
    surface.SetMaterial(matAlphaBack)
    surface.DrawArc(centerX, centerY, innerR, outerR, startAng, endAng, segments, color)
end

-- ============================================================
-- 画一个空心圆弧（Hollow Circle），即环形/圆环
-- centerX, centerY：圆心坐标
-- radius：内半径
-- thickness：圆环厚度
-- startAngle：起始角度（度）
-- endAngle：结束角度（度）
-- color：填充颜色
-- ============================================================
function draw.HollowCircle(centerX, centerY, radius, thickness, startAngle, endAngle, color, linesTable)
    surface.SetMaterial(matAlphaBack)
    surface.DrawArc(centerX, centerY, radius, radius + thickness, startAngle, endAngle, 36, color)
end

-- ============================================================
-- 余弦插值函数（用于平滑动画过渡）
-- y1：起始值
-- y2：结束值
-- mu：插值进度（0.0 ~ 1.0）
-- 返回值：插值后的中间值
-- ============================================================
function CosineInterpolation(y1, y2, mu)
    local mu2 = (1 - math.cos(mu * math.pi)) / 2
    return y1 * (1 - mu2) + y2 * mu2
end

-- ============================================================
-- 画加粗矩形描边（通过多次绘制向外扩展轮廓）
-- x, y：矩形左上角坐标
-- width, height：矩形宽高
-- thickness：描边宽度
-- color：颜色
-- ============================================================
function DrawThickOutline(x, y, width, height, thickness, color)
    surface.SetDrawColor(color.r, color.g, color.b, color.a)
    for i = 0, thickness - 1 do
        -- 每次循环向外扩展一层像素绘制轮廓框
        surface.DrawOutlinedRect(x - i, y - i, width + 2 * i, height + 2 * i)
    end
end
