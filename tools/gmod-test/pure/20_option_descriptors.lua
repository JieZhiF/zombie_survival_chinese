-- ============================================================================
-- 20_option_descriptors.lua — 工单 20 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：选项描述符 seam（设置面板 × 调试镜像的单一数据源）——
--   * 一个设置一个键：poptions 每个 key 行都有描述符；类型/文案/范围/选择项由描述符驱动
--   * 调试菜单镜像零漂移：ZS_DEBUG 的 ConVar 型条目事实（realm/kind/cvar/default/min/max/enum）
--     从描述符推导且字段齐全（与 01_debugmenu 的结构断言同形）
--   * 默认读写适配到 convar；Bind 产出 getdefault/onselect 闭包对
--   * 非 convar 设置走显式 adapter（poptions 里 adapter = true 的行原样保留）
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/20_option_descriptors.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

local failures = 0
local function check(cond, msg)
	if cond then print("PASS  " .. msg) else print("FAIL  " .. msg) failures = failures + 1 end
end

-- ---------------------------------------------------------------------------
-- GLua 桩
-- ---------------------------------------------------------------------------
CLIENT = true
SERVER = false
local CONVARS = {}
local RUNLOG = {}
local CREATELOG = {}

-- 桩必须与真实 GMod ConVar 的**实际方法面**一致，否则测试会替 bug 背书。
-- 真实 ConVar 只有：GetBool / GetDefault / GetFlags / GetFloat / GetHelpText /
-- GetInt / GetMax / GetMin / GetName / GetString / IsFlagSet / Revert / Set*
-- （https://wiki.facepunch.com/gmod/ConVar ）。历史上这里凭空造了一个 GetNumber，
-- 于是 sh_debugregistry 的 ZS_OPTION.Read 调用了不存在的 ConVar:GetNumber，
-- 单测全绿、进游戏一开 F4 就 attempt to call method 'GetNumber' (a nil value)。
-- 不要为了「让测试跑过」往桩里补不存在的方法。
local function MakeConVar(name, default)
	local cv = { name = name, str = default or "0" }
	function cv:GetString() return self.str end
	function cv:GetFloat() return tonumber(self.str) or 0 end
	function cv:GetInt() return math.floor((tonumber(self.str) or 0) + 0.5) end
	function cv:GetBool() return tonumber(self.str) ~= 0 end
	return cv
end

function GetConVar(name) return CONVARS[name] end
function RunConsoleCommand(name, value) RUNLOG[#RUNLOG + 1] = name .. "=" .. tostring(value) end
function CreateClientConVar(name, default, save, userinfo, help, min, max)
	CREATELOG[#CREATELOG + 1] = { name = name, default = default, save = save, userinfo = userinfo, help = help, min = min, max = max }
	CONVARS[name] = MakeConVar(name, default)
	return CONVARS[name]
end
translate = { Get = function(k) return k end, Format = function(k) return k end }

dofile(GMDIR .. "/sh_debugregistry.lua")

check(type(ZS_OPTION) == "table" and type(ZS_OPTION.Bind) == "function", "ZS_OPTION seam 已加载")
check(type(ZS_OPTION_DESCRIPTORS) == "table", "描述符表已加载")

-- ---------------------------------------------------------------------------
-- S0：源码扫描，先于任何 Read 调用执行
-- 回归：ConVar 没有 GetNumber。曾经的 bug 是 ZS_OPTION.Read 调了
-- ConVar:GetNumber，进游戏一开 F4 就 attempt to call method 'GetNumber' (a nil value)。
-- 扫描必须在读取之前跑：否则实现带 bug 时会先在本测试里抛同样异常，
-- 只剩一个 traceback，看不出是哪条不变量被破坏。
-- ---------------------------------------------------------------------------
local BAD_METHODS = { GetNumber = true }  -- 明确不存在的假方法，防止回归
local implsrc = io.open(GMDIR .. "/sh_debugregistry.lua", "r")
local impl = implsrc and implsrc:read("*a") or ""
if implsrc then implsrc:close() end
local leaks = {}
for bad in pairs(BAD_METHODS) do
	if impl:find(":" .. bad .. "%s*%(") then leaks[#leaks + 1] = "sh_debugregistry 调用了 ConVar:" .. bad end
	if impl:find("function%s+cv%." .. bad) then leaks[#leaks + 1] = "描述符实现定义了 cv." .. bad end
end
check(#leaks == 0, "实现不使用不存在的 ConVar 方法: " .. (#leaks == 0 and "OK" or table.concat(leaks, ", ")))

-- 扫描已判定实现带假方法：后面的 Read 调用会抛同样的错，此时直接收尾，
-- 让报告停在这条失败上，而不是给一串和自己的断言无关的 traceback。
if #leaks > 0 then
	print("FAILURES: " .. failures)
	os.exit(1)
end

-- ---------------------------------------------------------------------------
-- S1：poptions 每个 key 行都有描述符（一个设置一个键，零悬空键）
-- ---------------------------------------------------------------------------
local pf = io.open(GMDIR .. "/vgui/poptions.lua", "r")
local psrc = pf and pf:read("*a") or ""
if pf then pf:close() end

local keycount = 0
local missing = {}
for key in psrc:gmatch('{ key = "([^"]+)"') do
	keycount = keycount + 1
	if not ZS_OPTION_DESCRIPTORS[key] then missing[#missing + 1] = key end
end
check(keycount >= 90, string.format("poptions key 行齐备（%d 行）", keycount))
check(#missing == 0, "每个 key 行都有描述符: " .. (#missing == 0 and "无悬空" or table.concat(missing, ", ")))

-- ---------------------------------------------------------------------------
-- S2：调试菜单镜像事实由描述符推导且字段齐全
-- ---------------------------------------------------------------------------
local REQUIRED = { "id", "realm", "kind", "cvar", "default", "category", "name", "desc", "source" }
local probs = {}
for _, opt in ipairs(ZS_DEBUG.Options) do
	if opt.kind ~= "action" then
		for _, f in ipairs(REQUIRED) do
			if opt[f] == nil then probs[#probs + 1] = opt.id .. " 缺 " .. f end
		end
		local d = ZS_OPTION_DESCRIPTORS[opt.cvar]
		if not d or not d.debug then
			probs[#probs + 1] = opt.id .. " 的事实没有描述符 debug 块"
		elseif d.debug.kind ~= opt.kind or d.debug.default ~= opt.default then
			probs[#probs + 1] = opt.id .. " 镜像事实与描述符漂移"
		end
	end
end
check(#probs == 0, "ConVar 型镜像条目事实齐全且零漂移: " .. (#probs == 0 and "OK" or table.concat(probs, "; ")))

-- 抽查关键镜像
local ByID = ZS_DEBUG.ByID
check(ByID.tpik_debug.kind == "bool" and ByID.tpik_debug.default == "0", "tpik_debug 镜像事实（bool/0）")
check(ByID.menu_access.enum and ByID.menu_access.enum[2] ~= nil, "menu_access 枚举随描述符带出")
check(ByID.namecard_debug.realm == "server", "namecard_debug realm=server")

-- 白名单一致性（与 01_debugmenu 同不变量）
for cvar in pairs(ZS_DEBUG.ServerCvarWhitelist) do
	local d = ZS_OPTION_DESCRIPTORS[cvar]
	check(d ~= nil and d.debug ~= nil and d.debug.realm == "server", "白名单 " .. cvar .. " 来自描述符")
end

-- ---------------------------------------------------------------------------
-- S3：Bind 补全 + 默认读写闭包对（下拉行不再手写成对闭包）
-- ---------------------------------------------------------------------------
CONVARS["zs_weaponhudmode"] = MakeConVar("zs_weaponhudmode", "1")
local row = ZS_OPTION.Bind({ key = "zs_weaponhudmode" })
check(row.type == "combobox" and row.label == "Option_WeaponHUDDisplay", "Bind 类型/文案由描述符驱动")
check(row.convar == "zs_weaponhudmode" and #row.choices == 3, "Bind convar 键与静态选择项")
check(type(row.getdefault) == "function" and type(row.onselect) == "function", "Bind 产出读写闭包对")
check(row.getdefault() == 1, "默认读取适配到 convar")
row.onselect(1, 2)
check(RUNLOG[#RUNLOG] == "zs_weaponhudmode=2", "默认写入适配到 convar")

local srow = ZS_OPTION.Bind({ key = "zs_interfacesize" })
check(srow.type == "slider" and srow.min == 0.7 and srow.max == 1.6 and srow.decimals == 1, "滑条范围/精度由描述符驱动")

-- 回归：ConVar 的数值读取只能用真实存在的方法（GetFloat / GetInt / GetBool）。
-- 源码扫描已在上方 S0 执行（先于任何 Read 调用）；这里补桩面与精度断言。
local GLUA_CONVAR_METHODS = {
	GetBool = true, GetDefault = true, GetFlags = true, GetFloat = true,
	GetHelpText = true, GetInt = true, GetMax = true, GetMin = true,
	GetName = true, GetString = true, IsFlagSet = true, Revert = true,
	SetBool = true, SetFloat = true, SetInt = true, SetString = true,
}
local BAD_METHODS = { GetNumber = true }

-- 桩方法面必须是真实方法面的子集（否则桩会替 bug 背书）
local probe = MakeConVar("probe", "0")
local fake = {}
for m in pairs(GLUA_CONVAR_METHODS) do
	if type(probe[m]) == "function" then fake[#fake + 1] = m end
end
local stubbad = {}
for m in pairs(BAD_METHODS) do
	if type(probe[m]) == "function" then stubbad[#stubbad + 1] = m end
end
check(#stubbad == 0, "测试桩不包含不存在的 ConVar 方法: " .. (#stubbad == 0 and "OK" or table.concat(stubbad, ", ")))

-- 数值读取必须走 GetFloat，才能保住 decimals 精度（GetInt 会把 0.35 截成 0）
CONVARS["zs_ironsightzoom"] = MakeConVar("zs_ironsightzoom", "0.35")
check(math.abs((ZS_OPTION.Read("zs_ironsightzoom") or -1) - 0.35) < 1e-6,
	"默认读取保留滑条小数精度（GetFloat，不是 GetInt）")

-- 显式 adapter 行原样透传
local adapter = { type = "combobox", adapter = true, label = "X", getdefault = function() return "z" end }
check(ZS_OPTION.Bind(adapter) == adapter, "adapter = true 的行原样保留（显式 adapter）")

print(failures == 0 and "ALL PASS" or ("FAILURES: " .. failures))
os.exit(failures == 0 and 0 or 1)
