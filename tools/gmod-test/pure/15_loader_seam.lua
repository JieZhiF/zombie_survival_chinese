-- 纯 LuaJIT 测试环境没有 GMod 的 string 扩展；补与引擎等价的桩。
-- （生产代码用 string.StartsWith/EndsWith，见 gamemode/loader.lua 等）
string.StartsWith = string.StartsWith or function(str, prefix)
	if prefix == "" then return true end
	return string.sub(str, 1, #prefix) == prefix
end
string.EndsWith = string.EndsWith or function(str, suffix)
	if suffix == "" then return true end
	return string.sub(str, -#suffix) == suffix
end

-- ============================================================================
-- 15_loader_seam.lua — 工单 15/16/17 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：loader 注册 seam 的 interface ——
--   * realm 分派矩阵（sv_/cl_/sh_/无前缀/固定名 server.lua 等 × 服务端/客户端）
--   * legacy-wired 让位（旧清单接管的文件装载腿让位、登记腿不受影响，结构性防双载）
--   * register_only（只发现 → 下发）、RootExceptions 显式例外、opts.order / opts.skip
--   * include-once（realm 标签，双端 VM 各自记账）、*.lua 过滤（AGENTS.md 类条目不进装载）
--   * library 布局与 include_library 旧行为等价
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/15_loader_seam.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"
local ROOT = "zombiesurvival/gamemode/"

local calls = { include = {}, addcs = {} }
local FS = {}       -- file.Find 结果
local SOURCES = {}  -- file.Read 结果

SERVER = true
CLIENT = false
GM = { FolderName = "zombiesurvival" }
GAMEMODE = GM
file = {}

function file.Find(pattern, _) return FS[pattern] or {} end
function file.Read(path, _) return SOURCES[path] or SOURCES[path:gsub("^gamemodes/", "")] end
function include(path) calls.include[#calls.include + 1] = path end
function AddCSLuaFile(path) calls.addcs[#calls.addcs + 1] = path end

FS[ROOT .. "*.lua"] = {
	"init.lua", "shared.lua", "cl_init.lua", "loader.lua",
	"sh_globals.lua",       -- legacy-wired（入口提及）
	"cl_draw.lua",          -- legacy-wired（入口提及）
	"sh_newfile.lua",       -- 新共享文件：应双端装载+下发
	"cl_newfile.lua",       -- 新客户端文件：应下发（服务端不装）
	"sv_newfile.lua",       -- 新服务端文件：应服务端装载、不下发
	"mapeditor.lua",        -- RootExceptions
	"cl_dermaskin_b.lua",   -- RootExceptions（孤儿）
}
SOURCES[ROOT .. "init.lua"] = 'include("sh_globals.lua")\ninclude("mapeditor.lua")'
SOURCES[ROOT .. "shared.lua"] = 'include("sh_globals.lua")'
SOURCES[ROOT .. "cl_init.lua"] = "include('cl_draw.lua')"

dofile(GMDIR .. "/loader.lua")

local function reset() calls = { include = {}, addcs = {} } end
local function has(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
local failures = 0
local function check(cond, msg)
	if cond then print("PASS  " .. msg) else print("FAIL  " .. msg) failures = failures + 1 end
end

-- S1：服务端 Call R（register_only，root）
reset()
loader.LoadDir(".", { register_only = true })
check(#calls.include == 0, "S1 register_only 不 include")
check(has(calls.addcs, "sh_globals.lua"), "S1 登记 legacy-wired 共享文件（登记腿不受让位影响）")
check(has(calls.addcs, "cl_draw.lua"), "S1 登记 legacy-wired 客户端文件")
check(has(calls.addcs, "sh_newfile.lua") and has(calls.addcs, "cl_newfile.lua"), "S1 登记新 sh/cl 文件")
check(not has(calls.addcs, "sv_newfile.lua"), "S1 不登记 sv 文件")
check(not has(calls.addcs, "mapeditor.lua") and not has(calls.addcs, "cl_dermaskin_b.lua"), "S1 RootExceptions 不登记")
check(has(calls.addcs, "cl_init.lua") and has(calls.addcs, "shared.lua") and has(calls.addcs, "loader.lua"),
	"S1 客户端入口文件照常登记下发（contract 后下发只剩 seam 一路）")
check(not has(calls.addcs, "init.lua"), "S1 init.lua 服务端专属不下发")

-- S2：共享 realm Call L（装载）
reset()
loader.LoadDir(".")
check(not has(calls.include, "sh_globals.lua") and not has(calls.include, "cl_draw.lua"), "S2 legacy-wired 让位（不双载）")
check(has(calls.include, "sh_newfile.lua"), "S2 新共享文件服务端装载")
check(has(calls.include, "sv_newfile.lua"), "S2 新服务端文件服务端装载")
check(not has(calls.include, "cl_newfile.lua"), "S2 服务端不装载客户端文件")
check(loader.IsRegistered("sh_newfile.lua") and loader.IsRegistered("cl_newfile.lua"), "S2 装载调用双腿覆盖（登记在表）")
check(not has(calls.addcs, "mapeditor.lua") and not has(calls.include, "mapeditor.lua"), "S2 RootExceptions 双腿都不动")

-- S3：客户端 Call L
reset()
SERVER, CLIENT = false, true
loader.LoadDir(".")
check(has(calls.include, "sh_newfile.lua"), "S3 新共享文件客户端装载")
check(has(calls.include, "cl_newfile.lua"), "S3 新客户端文件客户端装载")
check(not has(calls.include, "sv_newfile.lua"), "S3 客户端不装载服务端文件")
check(#calls.addcs == 0, "S3 客户端 AddCS 为 no-op")

-- S4：include-once 同端去重
reset()
loader.Include("sh_once.lua")
loader.Include("sh_once.lua")
check(#calls.include == 1, "S4 include-once 同端去重")

-- S5：order 显式例外先行 + 字典序 + 调用方 skip
reset()
SERVER, CLIENT = true, false
FS[ROOT .. "*.lua"] = { "sh_b.lua", "sh_a.lua", "sh_c.lua", "sh_x.lua" }
loader.LoadDir(".", { order = { "sh_c.lua", "sh_a.lua" }, skip = { ["sh_x.lua"] = "测试例外" } })
check(calls.include[1] == "sh_c.lua" and calls.include[2] == "sh_a.lua" and calls.include[3] == "sh_b.lua",
	"S5 order 例外先行，其余字典序")
check(not has(calls.include, "sh_x.lua") and not has(calls.addcs, "sh_x.lua"), "S5 调用方 skip 双腿生效")

-- S6：default_realm（vgui 式纯客户端目录）+ *.lua 过滤
reset()
FS["zombiesurvival/gamemode/vgui/*.lua"] = { "poptions.lua", "AGENTS.md" }
loader.LoadDir("vgui", { default_realm = "client" })
check(has(calls.addcs, "vgui/poptions.lua"), "S6 无前缀文件按 default_realm=client 下发")
check(not has(calls.include, "vgui/poptions.lua"), "S6 服务端不装载客户端目录文件")
check(#calls.addcs == 1, "S6 非 .lua 条目（AGENTS.md）不进登记")

-- S7：library 布局（include_library 旧行为）
reset()
FS["zombiesurvival/gamemode/perf/*.lua"] = { "base_x.lua" }
FS["zombiesurvival/gamemode/perf/server/*.lua"] = { "sv_x.lua" }
FS["zombiesurvival/gamemode/perf/client/*.lua"] = { "cl_x.lua" }
FS["zombiesurvival/gamemode/perf/shared/*.lua"] = { "sh_x.lua" }
include_library("perf")
check(has(calls.include, "perf/base_x.lua") and has(calls.include, "perf/server/sv_x.lua"), "S7 base/server 装载")
check(has(calls.include, "perf/shared/sh_x.lua") and has(calls.addcs, "perf/shared/sh_x.lua"), "S7 shared 双做")
check(not has(calls.include, "perf/client/cl_x.lua") and has(calls.addcs, "perf/client/cl_x.lua"), "S7 client 下发不装")
check(not has(calls.addcs, "perf/base_x.lua"), "S7 base 文件保持旧行为不下发")

-- S8：目录内部装配（noxapi 式）：装配文件提及的兄弟文件让位
reset()
SERVER, CLIENT = true, false
FS["zombiesurvival/gamemode/noxapi/*.lua"] = { "noxapi.lua", "shared.lua", "client.lua", "fresh.lua" }
SOURCES["zombiesurvival/gamemode/noxapi/noxapi.lua"] = 'include("shared.lua")\ninclude("server.lua")\ninclude("client.lua")'
loader.LoadDir("noxapi")
check(not has(calls.include, "noxapi/shared.lua") and not has(calls.include, "noxapi/client.lua"),
	"S8 目录内部装配的兄弟文件让位（不双载）")
check(has(calls.include, "noxapi/fresh.lua") and has(calls.addcs, "noxapi/fresh.lua"), "S8 目录内新文件双做")
check(has(calls.addcs, "noxapi/client.lua"), "S8 让位不影响登记腿")

print(failures == 0 and "ALL PASS" or ("FAILURES: " .. failures))
os.exit(failures == 0 and 0 or 1)
