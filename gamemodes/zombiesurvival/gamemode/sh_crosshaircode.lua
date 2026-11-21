-- ============================================================================
-- sh_crosshaircode.lua — 准星分享代码（对齐 CS2 的 apply_crosshair_code 体验）
-- ============================================================================
-- [作用]
--   把当前准星设置编码成一段可复制的代码，粘贴到别人客户端即可还原整套设置。
--   纯数据模块：两端可见，不碰绘制、不碰 UI。
--
-- [格式]  "ZSXH-<版本><字段块>"
--   版本 2 的字段块 = 14 个四位十六进制字段 + 2 个八位颜色块，按 FIELDS 顺序拼接：
--     样式 长度 间隙 粗细 中心点 T形 描边 基准高度 扩展上限 分裂距离
--     内段alpha 外段alpha 分裂比例 狙击镜线宽 颜色RGBA 描边RGBA
--   颜色四个通道各占一字节，拼成 8 位十六进制（RRGGBBAA）。
--   总长固定 = 前缀 5 + 版本 1 + 14*4 + 2*8 = 78 字符。
--
-- [版本演进]
--   1 → 2：移除「跟随后坐力」字段（该选项已删除）。旧版本代码会被明确拒绝
--         （unsupported version），不做静默猜测，避免导入出错的准星。
--
-- [默认配置]
--   CC.DEFAULTS 是准星默认值的唯一来源：ConVar 注册（cl_options.lua）、
--   「恢复默认」（CC.ResetToDefaults）与代码生成都从这里取值，
--   避免三处各自写一份数字而逐渐漂移。
--
-- [为什么要带校验]
--   手抄/聊天框粘贴容易掉字符，长度或字符集不对就直接判定无效并给出原因，
--   不去猜一个"看起来像"的错误准星。
--
-- [interface]
--   ZSCrosshairCode.Encode(settings)            设置快照 → 代码字符串
--   ZSCrosshairCode.Decode(code)                代码 → 设置表 / nil, 错误原因
--   ZSCrosshairCode.EncodeCurrent()             读当前 convar → 代码
--   ZSCrosshairCode.Apply(code)                 解码并写回 convar（客户端）
--   ZSCrosshairCode.FIELDS                      字段次序（编解码与 UI 同源）
--   ZSCrosshairCode.DEFAULTS                    准星默认配置（唯一来源）
--   ZSCrosshairCode.ResetToDefaults()           把全部准星设置恢复为默认值
-- ============================================================================

ZSCrosshairCode = ZSCrosshairCode or {}
local CC = ZSCrosshairCode

CC.PREFIX = "ZSXH"
CC.VERSION = 2

-- 字段定义：cvar 后缀、最小值、最大值、是否整数
-- 顺序即代码里的字段顺序，新增字段只能追加到末尾并升版本号
CC.FIELDS = {
	{ key = "style",        min = 0,   max = 9,   int = true },
	{ key = "length",       min = 0,   max = 255, int = true },
	{ key = "gap",          min = 0,   max = 128, int = true },
	{ key = "thickness",    min = 0,   max = 32,  int = true },
	{ key = "dot",          min = 0,   max = 1,   int = true },
	{ key = "t",            min = 0,   max = 1,   int = true },
	{ key = "outline",      min = 0,   max = 2,   int = true },
	{ key = "screenheight", min = 240, max = 4320, int = true },
	{ key = "dynamic_spread_limit",        min = 0,   max = 255, int = true },
	{ key = "dynamic_splitdist",           min = 0,   max = 127, int = true },
	{ key = "dynamic_splitalpha_innermod", min = 0,   max = 1, float = true },
	{ key = "dynamic_splitalpha_outermod", min = 0.3, max = 1, float = true },
	{ key = "dynamic_maxdist_splitratio",  min = 0,   max = 1, float = true },
	{ key = "sniper_width", min = 0,   max = 20,  int = true },
}

-- ============================================================================
-- 默认配置（唯一来源）
-- ============================================================================
-- [为什么集中在这里] 同一组默认值原本分散在三个地方：cl_options.lua 的
--   CreateClientConVar 字符串、cl_crosshair.lua 的 Num(name, fallback) 兜底、
--   以及面板描述符的范围。三处各自手写，改一个忘一个就会漂移。
--   现在以本表为准，其余位置都从这里派生：
--     · ConVar 注册  → cl_options.lua 的 XH_Default()
--     · 绘制兜底      → cl_crosshair.lua 的 Def()
--     · 恢复默认      → 本文件 CC.ResetToDefaults()
--     · 分享代码      → 本文件 CC.Encode(CC.DEFAULTS)
--   改默认值只改这一张表；改完务必跑一次「默认值编码往返」自检
--   （默认值必须能完整编码再解码回来，否则说明字段范围与 DEFAULTS 不一致）。
--
-- [取值依据] 对齐 CS2 2026-09 重做后的出厂值。CS2 的默认样式是 7（动态四角），
--   这里取 4（静态十字）是刻意偏离：动态准星在连射时持续胀缩，反而干扰瞄准，
--   社区长期共识是静态更利于建立肌肉记忆（详见 CS2 准星指南）。
--   动态参数本身仍按 CS2 的默认值保留，玩家切到动态样式时观感一致。
--
-- [字段单位] 长度/间隙/粗细在绘制时按 ScrH / screenheight 缩放，
--   所以这里的数字是「基准高度下的像素」，不是当前屏幕的绝对像素。
CC.DEFAULTS = {
	-- 样式（0~9）：0 动态十字 / 1 动态圆 / 2 经典动态(分裂) / 3 静态圆
	--   4 静态十字 / 5 静态十字(开火反馈) / 6 仅圆点 / 7 动态四角
	--   8 静态方框 / 9 静态四角。绘制分支见 cl_crosshair.lua 的 XH.Draw。
	style = 4,

	-- 线条长度（0~255，像素 @ 基准高度）：每根臂的长度。
	--   调大更容易在复杂画面里看见；调小遮挡更少，远距离对枪更准。
	length = 8,

	-- 中心间隙（0~128，像素）：线条与屏幕中心的距离。
	--   CS2 语义：0 和 1 都表示贴住中心，从 2 开始每加 1 才多一个像素。
	--   调大能把目标框在中间而不是盖住它，狙击手偏好大间隙。
	gap = 4,

	-- 线条粗细（0~32，像素）：同时决定中心点尺寸（CS2 的 thickness 语义）。
	--   1 = 单像素最精细；背景亮、容易丢准星时再往上加。
	thickness = 2,

	-- 中心点（0 关 / 1 开）：在十字正中心额外画一个方块。
	--   用大间隙时开它补一个精确参考；间隙接近 0 时开它只是多余的噪点。
	dot = 0,

	-- T 形准星（0 关 / 1 开）：去掉上臂，只留左/右/下。
	--   上臂正是预瞄时盖住远处头部的那一根，去掉了更利于看头线。
	t = 0,

	-- 描边模式（0 无 / 1 全描边 / 2 半描边只描上+左）：
	--   描边是在每根线条外围补一圈底色，保证亮色背景下准星仍然可见。
	--   全描边是 CS2 默认，也是"永远不会消失"的那一档。
	outline = 1,

	-- 像素基准高度（240~4320）：所有像素值的换算基准。
	--   绘制时 scale = 屏幕高度 / 本值。填 1080 表示"上面那些像素是按 1080p 量的"，
	--   换到 1440p 会自动等比放大，保证准星在不同分辨率下视觉大小一致。
	screenheight = 1080,

	-- ==== 动态样式参数（仅样式 0/1/7 使用）====
	-- 扩散上限（0~255，像素）：动态准星随武器精度张开时的封顶值。
	--   255 相当于不限制；调小可以避免腰射时准星胀得过大盖住目标。
	dynamic_spread_limit = 255,

	-- 分裂距离（0~127，像素）：仅样式 2（经典动态）使用。
	--   连射时每条臂断成内外两段、外段向外推开的距离。
	dynamic_splitdist = 3,

	-- 分裂内段透明度（0~1）：仅样式 2。0 = 内段完全隐藏，只留外段。
	dynamic_splitalpha_innermod = 0,

	-- 分裂外段透明度（0.3~1）：仅样式 2。1 = 外段完全不透明。
	dynamic_splitalpha_outermod = 1,

	-- 最大分裂比例 / 四角弧长比例（0~1）：样式 2 的分裂程度，
	--   以及样式 7/9（四角括号）的弧长比例。1 = 用满长度。
	dynamic_maxdist_splitratio = 1,

	-- ==== 瞄准镜 ====
	-- 狙击镜线宽（0~20，像素 @ 基准高度）：镜内全屏十字的线宽。
	--   0 = 完全不画准星线；1 = 单像素细线（CS2 默认值）。
	--   高分辨率下单像素几乎看不见，1440p 以上建议加到 2。
	sniper_width = 1,

	-- ==== 颜色 ====
	-- 准星颜色 RGBA：默认纯绿不透明。
	--   选色原则是"挑地图上不存在于自然环境的颜色"，绿色和青色最稳；
	--   红色/黄色容易和血迹、沙地、爆炸火光混在一起。
	color = { r = 0, g = 255, b = 0, a = 255 },

	-- 描边颜色 RGBA：默认纯黑不透明。
	--   CS2 2026-09-30 更新后描边可染色，这里保留最通用的黑色。
	outline_color = { r = 0, g = 0, b = 0, a = 255 },
}

-- 颜色块字段：key 是解码结果里的表名，prefix 是实际 convar 前缀
-- （注意：描边色注册名是 zs_xh_outline_*，不是 zs_xh_outline_color_*）
CC.COLOR_FIELDS = {
	{ key = "color",         prefix = "zs_xh_color",   channels = 4 },
	{ key = "outline_color", prefix = "zs_xh_outline", channels = 4 },
}

local function Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

-- 数值字段统一 4 位十六进制（0~65535）：既能容纳 screenheight 4320，
-- 也避免了 3 位在 4095 以上溢出、导致字段错位整串解不出来
CC.FIELD_WIDTH = 4

-- 0~1 的小数按百分之一取整（0~100）
local function FloatToHex(v, lo, hi)
	local n = math.floor(Clamp(v, lo, hi) * 100 + 0.5)
	return string.format("%04x", n)
end

local function HexToFloat(hex, lo, hi)
	local n = tonumber(hex, 16) or 0
	return Clamp(n / 100, lo, hi)
end

-- 整数同样 4 位；超出字段上限说明描述表写错了，编码阶段就夹住
local function IntToHex(v, lo, hi)
	local n = math.floor(Clamp(v, lo, hi) + 0.5)
	return string.format("%04x", n)
end

local function HexToInt(hex, lo, hi)
	local n = tonumber(hex, 16) or 0
	return Clamp(n, lo, hi)
end

local function ColorToHex(c)
	return string.format("%02x%02x%02x%02x",
		Clamp(math.floor((c.r or 0) + 0.5), 0, 255),
		Clamp(math.floor((c.g or 0) + 0.5), 0, 255),
		Clamp(math.floor((c.b or 0) + 0.5), 0, 255),
		Clamp(math.floor((c.a or 255) + 0.5), 0, 255))
end

local function HexToColor(hex)
	return {
		r = tonumber(string.sub(hex, 1, 2), 16) or 0,
		g = tonumber(string.sub(hex, 3, 4), 16) or 0,
		b = tonumber(string.sub(hex, 5, 6), 16) or 0,
		a = tonumber(string.sub(hex, 7, 8), 16) or 255,
	}
end

-- ============================================================================
-- Encode：设置快照 → 代码
-- ============================================================================
-- settings 只需要带 FIELDS 里的字段 + color / outline_color 两个颜色表
function CC.Encode(settings)
	if type(settings) ~= "table" then return nil end

	local parts = { string.format("%s-%d", CC.PREFIX, CC.VERSION) }

	for _, f in ipairs(CC.FIELDS) do
		local v = tonumber(settings[f.key]) or f.min
		if f.float then
			parts[#parts + 1] = FloatToHex(v, f.min, f.max)
		else
			parts[#parts + 1] = IntToHex(v, f.min, f.max)
		end
	end

	for _, cf in ipairs(CC.COLOR_FIELDS) do
		parts[#parts + 1] = ColorToHex(settings[cf.key] or { r = 0, g = 0, b = 0, a = 255 })
	end

	return table.concat(parts)
end

-- ============================================================================
-- Decode：代码 → 设置表
-- 返回 settings, nil 或 nil, 错误原因
-- ============================================================================
function CC.Decode(code)
	if type(code) ~= "string" then return nil, "not a string" end

	code = string.Trim(code)
	if code == "" then return nil, "empty" end

	local prefix, rest = string.match(code, "^(%u+)%-(.+)$")
	if not prefix then return nil, "malformed" end
	if prefix ~= CC.PREFIX then return nil, "wrong prefix" end

	-- 版本号定宽一位：正文也是十六进制，用 %d+ 会被贪婪吞掉整段正文
	local version = tonumber(string.sub(rest, 1, 1), 16)
	if not version then return nil, "malformed version" end
	if version ~= CC.VERSION then return nil, "unsupported version" end

	local body = string.sub(rest, 2)
	if body == "" then return nil, "truncated" end
	if string.find(body, "[^0-9a-fA-F]") then return nil, "invalid characters" end

	local pos, out = 1, {}
	local function Take(n)
		local s = string.sub(body, pos, pos + n - 1)
		if #s < n then return nil end
		pos = pos + n
		return s
	end

	for _, f in ipairs(CC.FIELDS) do
		local hex = Take(CC.FIELD_WIDTH)
		if not hex then return nil, "truncated" end
		if f.float then
			out[f.key] = HexToFloat(hex, f.min, f.max)
		else
			out[f.key] = HexToInt(hex, f.min, f.max)
		end
	end

	for _, cf in ipairs(CC.COLOR_FIELDS) do
		local hex = Take(8)
		if not hex then return nil, "truncated" end
		out[cf.key] = HexToColor(hex)
	end

	if pos <= #body then return nil, "trailing data" end

	return out
end

-- ============================================================================
-- 当前设置 ↔ convar
-- ============================================================================
local function CV(name, default)
	local c = GetConVar and GetConVar(name)
	return c and c:GetFloat() or default
end

local function CVColor(prefix, fallback)
	return {
		r = CV(prefix .. "_r", fallback.r),
		g = CV(prefix .. "_g", fallback.g),
		b = CV(prefix .. "_b", fallback.b),
		a = CV(prefix .. "_a", fallback.a),
	}
end

-- 当前 convar → 设置快照（与 cl_crosshair.GetSettings 同口径，但保留未取整的原值）
function CC.ReadCurrent()
	if not GetConVar then return nil end

	local s = {}
	for _, f in ipairs(CC.FIELDS) do
		s[f.key] = CV("zs_xh_" .. f.key, f.min)
	end
	s.color = CVColor("zs_xh_color", { r = 0, g = 255, b = 0, a = 255 })
	s.outline_color = CVColor("zs_xh_outline", { r = 0, g = 0, b = 0, a = 255 })
	return s
end

function CC.EncodeCurrent()
	return CC.Encode(CC.ReadCurrent())
end

-- 代码 → 写回 convar；返回 成功, 错误原因
function CC.Apply(code)
	local s, err = CC.Decode(code)
	if not s then return false, err end

	for _, f in ipairs(CC.FIELDS) do
		local v = s[f.key]
		RunConsoleCommand("zs_xh_" .. f.key, f.float and string.format("%.2f", v) or tostring(math.floor(v + 0.5)))
	end

	for _, cf in ipairs(CC.COLOR_FIELDS) do
		local col = s[cf.key]
		local base = cf.prefix .. "_"
		RunConsoleCommand(base .. "r", tostring(math.floor(col.r + 0.5)))
		RunConsoleCommand(base .. "g", tostring(math.floor(col.g + 0.5)))
		RunConsoleCommand(base .. "b", tostring(math.floor(col.b + 0.5)))
		RunConsoleCommand(base .. "a", tostring(math.floor(col.a + 0.5)))
	end

	return true
end

-- ============================================================================
-- 恢复默认
-- ============================================================================
-- 把全部准星设置写回 CC.DEFAULTS。走 RunConsoleCommand 而不是直接改 convar，
-- 这样 ConVar 变更回调（面板滑条、调试镜像）都能正常收到通知。
function CC.ResetToDefaults()
	if not RunConsoleCommand then return false end

	local d = CC.DEFAULTS

	-- 数值字段：按描述表逐项写回，float 统一保留两位
	for _, f in ipairs(CC.FIELDS) do
		local v = d[f.key]
		-- 默认表缺项说明两处没对齐；跳过而不是写入 0，避免静默改坏设置
		if v ~= nil then
			RunConsoleCommand("zs_xh_" .. f.key,
				f.float and string.format("%.2f", v) or tostring(math.floor(v + 0.5)))
		end
	end

	-- 颜色块：每个通道单独写回
	for _, cf in ipairs(CC.COLOR_FIELDS) do
		local col = d[cf.key]
		if col then
			local base = cf.prefix .. "_"
			RunConsoleCommand(base .. "r", tostring(math.floor((col.r or 0) + 0.5)))
			RunConsoleCommand(base .. "g", tostring(math.floor((col.g or 0) + 0.5)))
			RunConsoleCommand(base .. "b", tostring(math.floor((col.b or 0) + 0.5)))
			RunConsoleCommand(base .. "a", tostring(math.floor((col.a or 255) + 0.5)))
		end
	end

	return true
end

-- 当前设置是否已经是默认值（面板据此置灰「恢复默认」按钮）
function CC.IsDefault()
	local cur = CC.ReadCurrent()
	if not cur then return false end

	local d = CC.DEFAULTS
	for _, f in ipairs(CC.FIELDS) do
		local want = d[f.key]
		if want ~= nil then
			local got = cur[f.key] or 0
			-- 浮点按百分之一比对（与编码精度一致），整数直接比
			if f.float then
				if math.abs(got - want) > 0.005 then return false end
			elseif math.floor(got + 0.5) ~= want then
				return false
			end
		end
	end

	for _, cf in ipairs(CC.COLOR_FIELDS) do
		local want, got = d[cf.key], cur[cf.key]
		if want and got then
			if math.floor((got.r or 0) + 0.5) ~= want.r
				or math.floor((got.g or 0) + 0.5) ~= want.g
				or math.floor((got.b or 0) + 0.5) ~= want.b
				or math.floor((got.a or 255) + 0.5) ~= want.a then
				return false
			end
		end
	end

	return true
end

-- ============================================================================
-- 控制台命令（仅客户端；不进面板也能用）
--   zs_crosshair_code            打印当前代码并复制到剪贴板
--   zs_crosshair_apply <代码>    按下粘贴的代码
--   zs_crosshair_reset          恢复默认配置（弹确认框；加 force 跳过）
-- ============================================================================
if CLIENT then
	concommand.Add("zs_crosshair_code", function()
		local code = CC.EncodeCurrent()
		if not code then return end

		SetClipboardText(code)
		chat.AddText(Color(40, 155, 255), "[ZS 准星] ", Color(240, 240, 240), code)
	end)

	concommand.Add("zs_crosshair_reset", function(_, _, args)
		-- 控制台命令同样会覆盖玩家设置，给一次确认；
		-- 想跳过确认（脚本化场景）用 zs_crosshair_reset force
		if string.lower(tostring(args[1] or "")) == "force" then
			CC.ResetToDefaults()
			chat.AddText(Color(40, 155, 255), "[ZS 准星] ", Color(240, 240, 240), "已恢复默认设置（跳过确认）")
			return
		end

		local function T(key, fallback)
			return (translate and translate.Get and translate.Get(key)) or fallback
		end

		Derma_Query(
			T("Option_CS2XH_ResetQueryText", "将把所有准星设置恢复为默认值，当前设置会被覆盖且无法撤销。"),
			T("Option_CS2XH_ResetQueryTitle", "确认恢复默认准星"),
			T("Option_CS2XH_ResetQueryConfirm", "恢复默认"), function()
				CC.ResetToDefaults()
				chat.AddText(Color(40, 155, 255), "[ZS 准星] ", Color(240, 240, 240),
					T("Option_CS2XH_ResetDone", "已恢复默认设置"))
			end,
			T("Option_CS2XH_ResetQueryCancel", "取消"), function() end
		)
	end)

	concommand.Add("zs_crosshair_apply", function(_, _, args)
		local code = table.concat(args, " ")
		local ok, err = CC.Apply(code)
		if ok then
			chat.AddText(Color(40, 155, 255), "[ZS 准星] ", Color(240, 240, 240), "已应用")
		else
			chat.AddText(Color(255, 80, 80), "[ZS 准星] 代码无效: ", Color(240, 240, 240), tostring(err))
		end
	end)
end
