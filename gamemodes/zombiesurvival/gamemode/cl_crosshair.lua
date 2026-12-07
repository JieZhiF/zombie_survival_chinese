-- ============================================================================
-- cl_crosshair.lua — CS2 风格准星（2026-09-22 重做版口径）
-- ============================================================================
-- [对照] Valve 在 2026-09-22 / 09-23 / 09-30 三次更新里把准星改成：
--   * 像素单位 + 分辨率无关（cl_crosshair_screen_height 为基准高度）
--   * 样式扩到 0~9（0 动态十字 1 动态圆 2 经典动态 3 静态圆 4 静态十字
--     5 静态十字(开火反馈) 6 仅圆点 7 动态四角 8 静态方框 9 静态四角）
--   * 描边 0/1/2（关 / 全描边 / 半描边），描边颜色可调
--   * 颜色拆成 RGBA 四通道，透明度并入颜色
--   * 动态参数：扩散上限 / 分裂距离 / 内外透明度 / 最大分裂比例
--
-- [本文件] 只做“画”和“取值”，设置项在 cl_options.lua 登记、面板行在
--   vgui/poptions.lua（武器设置 → 准星）、描述符在 sh_debugregistry.lua。
--
-- 区域/位置/常改：
--   准星设置快照  → XH.GetSettings
--   像素单位换算  → XH.GetSettings 内的 scale（ScrH / screen_height）
--   单根线条+描边 → XH.DrawBar
--   中心点        → XH.DrawDotAt
--   圆环          → 样式 DrawCircle（整圆，非分段弧）
--   样式分发      → XH.Draw / XH.DrawDot
-- ============================================================================

ZSCrosshair = ZSCrosshair or {}
local XH = ZSCrosshair

local cvarcache = {}

-- 默认值兜底：优先读 ZSCrosshairCode.DEFAULTS（唯一来源），
-- 该模块未加载时才用这里的最终兜底值，保证任何情况下都不会画出 NaN 尺寸。
local D = (ZSCrosshairCode and ZSCrosshairCode.DEFAULTS) or {}
local function Def(key, fallback)
	local v = D[key]
	if v == nil then return fallback end
	return v
end

-- ConVar 对象缓存（按帧取值不打字符串查找）；未登记时每次重试，命中后缓存
local function CVar(name)
	local c = cvarcache[name]
	if c then return c end

	c = GetConVar(name)
	if c then cvarcache[name] = c end
	return c
end

local function Num(name, default)
	local c = CVar(name)
	return c and c:GetFloat() or default
end

-- ============================================================================
-- 设置快照：缓存复用，仅在 ConVar 变化或分辨率改变时重算（零每帧分配与 C++ 查询）
-- ============================================================================
local XH_WATCHED_CVARS = {
	"zs_xh_screenheight", "zs_xh_gap", "zs_xh_style", "zs_xh_length",
	"zs_xh_thickness", "zs_xh_dot", "zs_xh_t", "zs_xh_outline",
	"zs_xh_dynamic_spread_limit", "zs_xh_dynamic_splitdist",
	"zs_xh_dynamic_splitalpha_innermod", "zs_xh_dynamic_splitalpha_outermod",
	"zs_xh_dynamic_maxdist_splitratio",
	"zs_xh_color_r", "zs_xh_color_g", "zs_xh_color_b", "zs_xh_color_a",
	"zs_xh_outline_r", "zs_xh_outline_g", "zs_xh_outline_b", "zs_xh_outline_a",
}
local QUAD_SIGNS = { -1, 1 }
local splitInnerCol = Color(255, 255, 255, 255)
local splitOuterCol = Color(255, 255, 255, 255)
local drawCol = Color(255, 255, 255, 255)
local drawOCol = Color(0, 0, 0, 255)

local settingsDirty = true
local settingsLastScrH = -1
local cachedSettings = {
	col = Color(0, 255, 0, 255),
	ocol = Color(0, 0, 0, 255),
}

local function MarkSettingsDirty()
	settingsDirty = true
end

for i = 1, #XH_WATCHED_CVARS do
	cvars.AddChangeCallback(XH_WATCHED_CVARS[i], MarkSettingsDirty, "ZSCrosshair_SettingsCache")
end

function XH.GetSettings()
	local scrH = ScrH()
	if not settingsDirty and scrH == settingsLastScrH then
		return cachedSettings
	end
	settingsDirty = false
	settingsLastScrH = scrH

	-- 分辨率无关：所有像素值以 zs_xh_screen_height（默认 1080）为基准
	local refheight = math.max(240, Num("zs_xh_screenheight", Def("screenheight", 1080)))
	local scale = scrH / refheight

	-- CS2：gap 0 和 1 都表示贴住中心，之后每加 1 才多一个像素
	local gap = math.max(0, Num("zs_xh_gap", Def("gap", 4)) - 1)

	local s = cachedSettings
	s.style = math.Clamp(math.Round(Num("zs_xh_style", Def("style", 4))), 0, 9)
	s.length = math.max(0, math.Round(Num("zs_xh_length", Def("length", 8)) * scale))
	s.gap = math.max(0, math.Round(gap * scale))
	s.thickness = math.max(1, math.Round(Num("zs_xh_thickness", Def("thickness", 2)) * scale))
	s.dot = Num("zs_xh_dot", Def("dot", 0)) ~= 0
	s.tstyle = Num("zs_xh_t", Def("t", 0)) ~= 0
	s.outline = math.Clamp(math.Round(Num("zs_xh_outline", Def("outline", 1))), 0, 2)
	s.spreadlimit = math.max(0, Num("zs_xh_dynamic_spread_limit", Def("dynamic_spread_limit", 255)))
	s.splitdist = math.max(0, Num("zs_xh_dynamic_splitdist", Def("dynamic_splitdist", 3)) * scale)
	s.inneralpha = math.Clamp(Num("zs_xh_dynamic_splitalpha_innermod", Def("dynamic_splitalpha_innermod", 0)), 0, 1)
	s.outeralpha = math.Clamp(Num("zs_xh_dynamic_splitalpha_outermod", Def("dynamic_splitalpha_outermod", 1)), 0, 1)
	s.splitratio = math.Clamp(Num("zs_xh_dynamic_maxdist_splitratio", Def("dynamic_maxdist_splitratio", 1)), 0, 1)

	s.col.r = math.Clamp(math.Round(Num("zs_xh_color_r", 0)), 0, 255)
	s.col.g = math.Clamp(math.Round(Num("zs_xh_color_g", 255)), 0, 255)
	s.col.b = math.Clamp(math.Round(Num("zs_xh_color_b", 0)), 0, 255)
	s.col.a = math.Clamp(math.Round(Num("zs_xh_color_a", 255)), 0, 255)

	s.ocol.r = math.Clamp(math.Round(Num("zs_xh_outline_r", 0)), 0, 255)
	s.ocol.g = math.Clamp(math.Round(Num("zs_xh_outline_g", 0)), 0, 255)
	s.ocol.b = math.Clamp(math.Round(Num("zs_xh_outline_b", 0)), 0, 255)
	s.ocol.a = math.Clamp(math.Round(Num("zs_xh_outline_a", 255)), 0, 255)

	return s
end

-- ============================================================================
-- 机瞄淡出：与旧准星同一口径（开镜时不画，除非玩家要求开镜也显示）
-- ============================================================================
local function AlphaMul(wep)
	if not IsValid(wep) or not wep.GetIronsightDelta then return 1 end

	local cv = CVar("zs_ironsightscrosshair")
	if wep.GetIronsights and wep:GetIronsights() and cv and cv:GetBool() then return 1 end

	return 1 - wep:GetIronsightDelta()
end

-- ============================================================================
-- 精度 → 屏幕像素：把武器锥角投影成准星应该张开的像素数
-- ============================================================================
local function InaccuracyPx(wep)
	if not IsValid(wep) or not wep.GetCone then return 0 end

	local cone = wep:GetCone() or 0
	if cone <= 0 then return 0 end

	local ply = LocalPlayer()
	local fov = IsValid(ply) and ply:GetFOV() or 90
	local halffov = math.tan(math.rad(math.max(1, fov) * 0.5))
	if halffov <= 0 then return 0 end

	return math.tan(math.rad(cone)) / halffov * (ScrH() * 0.5)
end

-- ============================================================================
-- 绘制原语
-- ============================================================================
-- 一根线条 + 描边。omode: 0 无 / 1 全描边 / 2 半描边（只描上、左）
function XH.DrawBar(x, y, w, h, col, ocol, omode)
	w = math.max(1, math.floor(w + 0.5))
	h = math.max(1, math.floor(h + 0.5))
	x = math.floor(x + 0.5)
	y = math.floor(y + 0.5)

	if omode == 1 then
		surface.SetDrawColor(ocol)
		surface.DrawRect(x - 1, y - 1, w + 2, h + 2)
	elseif omode == 2 then
		surface.SetDrawColor(ocol)
		surface.DrawRect(x - 1, y - 1, w + 2, 1)
		surface.DrawRect(x - 1, y, 1, h + 1)
	end

	surface.SetDrawColor(col)
	surface.DrawRect(x, y, w, h)
end

-- 中心圆点：CS2 的圆点尺寸由 thickness 决定
function XH.DrawDotAt(cx, cy, size, col, ocol, omode)
	local h = math.floor(size * 0.5)
	XH.DrawBar(cx - h, cy - h, size, size, col, ocol, omode)
end

-- ============================================================================
-- 样式：十字（静态/动态/经典分裂/开火反馈共用）
-- ============================================================================
local function DrawCross(cx, cy, s, gap, col, ocol)
	local L, T = s.length, s.thickness
	local half = math.floor(T * 0.5)

	if L <= 0 then return end

	-- 左右臂
	XH.DrawBar(cx - gap - L, cy - half, L, T, col, ocol, s.outline)
	XH.DrawBar(cx + gap, cy - half, L, T, col, ocol, s.outline)

	-- 上下臂（T 形去掉上臂）
	if not s.tstyle then
		XH.DrawBar(cx - half, cy - gap - L, T, L, col, ocol, s.outline)
	end
	XH.DrawBar(cx - half, cy + gap, T, L, col, ocol, s.outline)
end

-- 经典动态：每根臂分裂成内外两段，外段被 splitdist 推开、透明度按 outer 系数
local function DrawSplitCross(cx, cy, s, gap, extra, col, ocol)
	local L, T = s.length, s.thickness
	local half = math.floor(T * 0.5)
	if L <= 0 then return end

	local px = math.max(0, math.min(extra, s.spreadlimit))
	local ratio = s.spreadlimit > 0 and math.Clamp(px / s.spreadlimit, 0, 1) or 1
	local sep = math.floor(s.splitdist * ratio + 0.5)
	local innerlen = math.min(L, sep)
	local outerlen = L - innerlen

	local inner = splitInnerCol
	inner.r, inner.g, inner.b, inner.a = col.r, col.g, col.b, col.a * s.inneralpha
	local outer = splitOuterCol
	outer.r, outer.g, outer.b, outer.a = col.r, col.g, col.b, col.a * s.outeralpha

	-- 内段：贴中心，透明度 inneralpha
	if innerlen > 0 and s.inneralpha > 0 then
		XH.DrawBar(cx - gap - innerlen, cy - half, innerlen, T, inner, ocol, s.outline)
		XH.DrawBar(cx + gap, cy - half, innerlen, T, inner, ocol, s.outline)
		if not s.tstyle then
			XH.DrawBar(cx - half, cy - gap - innerlen, T, innerlen, inner, ocol, s.outline)
		end
		XH.DrawBar(cx - half, cy + gap, T, innerlen, inner, ocol, s.outline)
	end

	-- 外段：整体向外推开 sep，透明度 outeralpha
	if outerlen > 0 then
		local off = gap + innerlen + sep
		XH.DrawBar(cx - off - outerlen, cy - half, outerlen, T, outer, ocol, s.outline)
		XH.DrawBar(cx + off, cy - half, outerlen, T, outer, ocol, s.outline)
		if not s.tstyle then
			XH.DrawBar(cx - half, cy - off - outerlen, T, outerlen, outer, ocol, s.outline)
		end
		XH.DrawBar(cx - half, cy + off, T, outerlen, outer, ocol, s.outline)
	end
end

-- 圆：整圆环（真圆，不是四段弧）；动态圆只是半径随精度胀开
-- 描边沿用同一套：1 = 内外各 1px，2 = 外侧细描边（圆环没有"上/左"语义）
local matRing = Material("vgui/white")
local function DrawCircle(cx, cy, s, radius, col, ocol)
	radius = math.max(2, math.floor(radius + 0.5))
	local thickness = math.max(1, s.thickness)
	-- 分段数随半径增长，大圆也不出棱角
	local segs = math.Clamp(math.floor(radius * 1.6), 32, 128)

	surface.SetMaterial(matRing)

	if s.outline == 1 then
		surface.DrawArc(cx, cy, radius - 1, radius + thickness + 1, 0, 360, segs, ocol)
	elseif s.outline == 2 then
		surface.DrawArc(cx, cy, radius - 1, radius + thickness, 0, 360, segs, ocol)
	end

	surface.DrawArc(cx, cy, radius, radius + thickness, 0, 360, segs, col)
end

-- 四角：每个象限一个 L 形括号（长度按 splitratio 缩放）
local function DrawQuadrant(cx, cy, s, gap, col, ocol)
	local L = math.max(2, math.floor(s.length * math.max(0.25, s.splitratio) + 0.5))
	local T = s.thickness
	local half = math.floor(T * 0.5)

	for i = 1, 2 do
		local sx = QUAD_SIGNS[i]
		for j = 1, 2 do
			local sy = QUAD_SIGNS[j]
			local ox = cx + sx * gap
			local oy = cy + sy * gap
			-- 横臂（从角落向外）
			XH.DrawBar(sx < 0 and ox - L or ox, oy - half, L, T, col, ocol, s.outline)
			-- 竖臂
			XH.DrawBar(ox - half, sy < 0 and oy - L or oy, T, L, col, ocol, s.outline)
		end
	end
end

-- 方框：四条边组成的静态方框
local function DrawSquare(cx, cy, s, gap, col, ocol)
	local H = gap + s.length
	local T = s.thickness

	XH.DrawBar(cx - H, cy - H, H * 2, T, col, ocol, s.outline)
	XH.DrawBar(cx - H, cy + H - T, H * 2, T, col, ocol, s.outline)
	XH.DrawBar(cx - H, cy - H, T, H * 2, col, ocol, s.outline)
	XH.DrawBar(cx + H - T, cy - H, T, H * 2, col, ocol, s.outline)
end

-- ============================================================================
-- 对外入口
-- ============================================================================
-- 完整准星（武器 HUD 调用）
function XH.Draw(wep)
	local cv = CVar("crosshair")
	if cv and cv:GetInt() ~= 1 then return end

	local ply = LocalPlayer()
	if not IsValid(ply) then return end

	local amul = AlphaMul(wep)
	if amul <= 0.01 then return end

	local s = XH.GetSettings()
	local col = drawCol
	col.r, col.g, col.b, col.a = s.col.r, s.col.g, s.col.b, s.col.a * amul
	local ocol = drawOCol
	ocol.r, ocol.g, ocol.b, ocol.a = s.ocol.r, s.ocol.g, s.ocol.b, s.ocol.a * amul

	local cx, cy = math.floor(ScrW() * 0.5), math.floor(ScrH() * 0.5)


	local extra = math.min(InaccuracyPx(wep), s.spreadlimit)
	local gap = s.gap

	if s.style == 1 or s.style == 3 then
		-- 圆：动态圆按精度胀开
		local r = gap + s.length
		if s.style == 1 then r = r + extra * 0.5 end
		DrawCircle(cx, cy, s, r, col, ocol)
	elseif s.style == 7 or s.style == 9 then
		-- 四角括号
		local g = gap
		if s.style == 7 then g = g + math.floor(extra * 0.5 + 0.5) end
		DrawQuadrant(cx, cy, s, g, col, ocol)
	elseif s.style == 8 then
		DrawSquare(cx, cy, s, gap, col, ocol)
	elseif s.style == 6 then
		-- 仅圆点：不画十字
	elseif s.style == 2 then
		DrawSplitCross(cx, cy, s, gap, extra, col, ocol)
	elseif s.style == 5 then
		-- 开火反馈：按当前精度轻微张开（与样式 0 的动态源一致，但幅度减半，
		-- 保留"开火时准星短暂张开"的观感而不过分跳动）
		DrawCross(cx, cy, s, gap + math.floor(extra * 0.5 + 0.5), col, ocol)
	else
		-- 0 动态十字 / 4 静态十字
		local g = gap
		if s.style == 0 then g = g + math.floor(extra + 0.5) end
		DrawCross(cx, cy, s, g, col, ocol)
	end

	-- 中心点（样式 6 恒画）
	if s.dot or s.style == 6 then
		XH.DrawDotAt(cx, cy, s.thickness, col, ocol, s.outline)
	end
end

-- 只有中心点（部署物/僵尸爪等只需要瞄准点的武器）
function XH.DrawDot(wep)
	local cv = CVar("crosshair")
	if cv and cv:GetInt() ~= 1 then return end

	local ply = LocalPlayer()
	if not IsValid(ply) then return end

	local amul = AlphaMul(wep)
	if amul <= 0.01 then return end

	local s = XH.GetSettings()
	local col = drawCol
	col.r, col.g, col.b, col.a = s.col.r, s.col.g, s.col.b, s.col.a * amul
	local ocol = drawOCol
	ocol.r, ocol.g, ocol.b, ocol.a = s.ocol.r, s.ocol.g, s.ocol.b, s.ocol.a * amul

	local cx, cy = math.floor(ScrW() * 0.5), math.floor(ScrH() * 0.5)
	XH.DrawDotAt(cx, cy, s.thickness, col, ocol, s.outline)
end
