-- Give it a folder with server/client/shared subfolders and it'll load it up.

-- ============================================================================
-- loader — 文件登记 module：发现 → include → AddCSLuaFile 一次调用
-- ============================================================================
-- [作用]
--   文件登记的唯一 seam。一次调用完成「目录发现 → realm 分派 → include / 下发」，
--   调用方不需要（也不应该）再手写逐文件的 include / AddCSLuaFile 对。
--
-- [interface]
--   loader.LoadDir(dir, opts)   目录级装载入口（发现 → realm 分派 → include / AddCSLuaFile）
--   loader.Include(path)        include 一次（同端去重，双轨并行不重复装载）
--   loader.AddCS(path)          AddCSLuaFile 一次（仅服务端登记；客户端 no-op）
--   loader.DidLoad(path)        查询：本 seam 是否已 include 过该文件
--   loader.IsRegistered(path)   查询：本 seam 是否已登记（下发）过该文件
--   loader.IsLegacyWired(path)  查询：是否被入口 include 清单接管（装载腿让位）
--   loader.RootExceptions       根扫描显式例外清单（逐条注明理由，contract 清空）
--   include_library(folder)     兼容入口（等价 loader.LoadDir(folder, { layout = "library" })）
--
-- [opts]
--   layout        = "flat"（默认）| "library"
--   order         = { "a.lua", ... }
--                   加载顺序显式例外：列出的文件按数组顺序**最先**装载，
--                   其余发现的文件随后按文件名字典序装载。需要既定次序的文件
--                   必须写在这里（如 skillweb/registry 拆分链、入口序列文件）。
--   skip          = { ["x.lua"] = "理由" }
--                   显式例外清单：这些文件**不由本 seam 装载/登记**，逐条注明理由。
--                   migrate 阶段承载「仍归旧手工清单装载」的文件；
--                   contract 阶段清空后即达成「放入目录即装载」。
--   register_only = true
--                   只发现 + 下发（AddCSLuaFile），不 include。
--                   双轨期间客户端装载仍归 cl_init 手工清单的目录用。
--
-- [realm 分派]（flat 布局：gamemode 根式 / 扁平目录，按文件名约定）
--   sv_* / *_sv.lua / server.lua / init.lua     → 仅服务端 include
--   cl_* / *_cl.lua / client.lua / cl_init.lua  → 服务端下发 / 客户端 include
--   其余（sh_* 与无前缀）                       → 共享双做：两端 include + 服务端下发
--
-- [realm 分派]（library 布局：include_library 的既有约定，行为保持不变）
--   <folder>/*.lua        → 两端 include（保持旧行为：不下发）
--   <folder>/server/*.lua → 仅服务端 include
--   <folder>/client/*.lua → 客户端 include / 服务端下发
--   <folder>/shared/*.lua → 两端 include + 服务端下发
--
-- [注意]
--   * 发现只取目录顶层的 *.lua（file.Find 的第二返回值是全部子目录，忽略之）；
--     非 .lua 条目（如目录内知识库文档 AGENTS.md）天然不进装载。
--   * include / AddCSLuaFile 的相对路径相对本文件所在目录（gamemode/）解析。
--   * 本文件只在装载期执行；如需在延迟回调里取 gamemode 表，用 GAMEMODE。
-- ============================================================================

---@class LoaderOpts
---@field layout "flat"|"library"|nil
---@field register_only boolean|nil
---@field order string[]|nil
---@field skip table<string, string>|nil
---@field default_realm "shared"|"server"|"client"|nil

loader = loader or {}

local LOADED = {}      -- [realm..path] = true：本 seam 已 include（两端 VM 各自记账）
local REGISTERED = {}  -- [realm..path] = true：本 seam 已 AddCSLuaFile

-- 登记键带 realm 标签：GMod 两端是独立 VM，双端同名文件各自只装一次
local function Key(path)
	return (SERVER and "s:" or "c:")..path
end

-- 显式例外清单（根扫描专用，逐条注明理由）：
-- 这些顶层文件有历史/语义原因不能按约定自动接管。migrate 双轨期保留，
-- contract 阶段评估清空（清空后即「放入目录即装载、零例外」）。
loader.RootExceptions = {
	["mapeditor.lua"] = "服务端专属（历史命名无 sv_ 前缀），不下发、不自动装载",
	["cl_dermaskin_b.lua"] = "孤儿文件：无任何 include（今日行为=不加载不下发），启用与否待拍板",
}

-- 规范化相对路径（反斜杠转正斜杠、去掉前导 ./）
local function NormalizePath(path)
	path = string.gsub(path, "\\", "/")
	path = string.gsub(path, "^%./", "")
	return path
end

-- 取 gamemode 根（file.Find 用）；GM 仅装载期有效，延迟上下文自动回落 GAMEMODE
local function GamemodeRoot()
	local gm = GM or GAMEMODE
	return gm.FolderName.."/gamemode/"
end

-- include 一次（同端去重，双轨并行不重复装载）
---@param path string
---@return boolean
function loader.Include(path)
	path = NormalizePath(path)
	local key = Key(path)
	if LOADED[key] then return false end
	LOADED[key] = true
	include(path)
	return true
end

-- AddCSLuaFile 一次（仅服务端登记；客户端 no-op）
---@param path string
---@return boolean
function loader.AddCS(path)
	path = NormalizePath(path)
	if not SERVER then return false end
	local key = Key(path)
	if REGISTERED[key] then return false end
	REGISTERED[key] = true
	AddCSLuaFile(path)
	return true
end

---@param path string
---@return boolean
function loader.DidLoad(path)
	return LOADED[Key(NormalizePath(path))] == true
end

---@param path string
---@return boolean
function loader.IsRegistered(path)
	return REGISTERED[Key(NormalizePath(path))] == true
end

-- ============================================================================
-- 旧清单接管探测（legacy-wired detection）
-- ============================================================================
-- migrate 双轨期：凡被入口文件（init.lua / shared.lua / cl_init.lua）以
-- include("<路径>") 调用形态**提及**的文件，视为「旧手工清单装载中」，
-- 本 seam 的装载腿自动让位（登记腿不受影响）——结构性保证任何时刻不重复装载，
-- 并行开发里新增的手工 include 行无需同步任何清单。
-- 保守方向：注释里出现 include("x") 形态字样也会命中（宁可不自动装载，不双载）。
local ENTRY_SOURCES = { "init.lua", "shared.lua", "cl_init.lua" }
local WIRED_CACHE = nil
local WIRED_SCAN_OK = false

-- 旧清单接管探测（legacy-wired detection）扫描面：入口三件 + 全部顶层 *.lua
-- + 本次 LoadDir 目录内的文件。顶层互相 include（如 sh_zombieescape 被
-- sv_/cl_zombieescape 引入）与目录内部装配（如 noxapi/noxapi.lua 分发
-- shared/server/client、skillweb/registry.lua 装载拆分链、itemstocks/sv_stock.lua
-- 引入 sh_stock.lua）都必须算「已有装载主」，否则自动装载会双载。
local function WiredScanList(extra)
	local list = {}
	for _, entry in ipairs(ENTRY_SOURCES) do
		list[#list + 1] = entry
	end
	local root = GamemodeRoot()
	local found = file.Find(root.."*.lua", "LUA") or {}
	for _, filename in ipairs(found) do
		local known = false
		for _, entry in ipairs(ENTRY_SOURCES) do
			if filename == entry then known = true end
		end
		if not known then
			list[#list + 1] = filename
		end
	end
	for _, relpath in ipairs(extra or {}) do
		list[#list + 1] = relpath
	end
	return list
end

local BASE_WIRED_CACHE = nil
local BASE_WIRED_OK = false
local BASE_SCANNED_SET = nil

local function ScanSourceIncludes(root, entry, wired)
	local src = file.Read(root..entry, "LUA") or file.Read("gamemodes/"..root..entry, "LUA")
	if not src then return false end
	for mention in string.gmatch(src, 'include%s*%(%s*"([^"]+)"') do
		local path = NormalizePath(mention)
		wired[path] = true
		wired[string.gsub(path, "^.*/", "")] = true
	end
	for mention in string.gmatch(src, "include%s*%(%s*'([^']+)'") do
		local path = NormalizePath(mention)
		wired[path] = true
		wired[string.gsub(path, "^.*/", "")] = true
	end
	return true
end

local function EnsureBaseWiredCache()
	if BASE_WIRED_CACHE then return BASE_WIRED_CACHE, BASE_WIRED_OK end
	local wired = {}
	local scannedSet = {}
	local ok = false
	local root = GamemodeRoot()
	for _, entry in ipairs(WiredScanList(nil)) do
		scannedSet[entry] = true
		if ScanSourceIncludes(root, entry, wired) then
			ok = true
		end
	end
	BASE_WIRED_CACHE = wired
	BASE_WIRED_OK = ok
	BASE_SCANNED_SET = scannedSet
	return wired, ok
end

local function BuildWiredCache(extra)
	local base, ok = EnsureBaseWiredCache()
	if not extra or #extra == 0 then
		return base, ok
	end

	local wired = {}
	for k, v in pairs(base) do
		wired[k] = v
	end
	local root = GamemodeRoot()
	for _, entry in ipairs(extra) do
		if not (BASE_SCANNED_SET and BASE_SCANNED_SET[entry]) then
			if ScanSourceIncludes(root, entry, wired) then
				ok = true
			end
		end
	end
	return wired, ok
end

-- 查询：该文件是否被既有 include 清单接管（装载归旧清单）
-- fail-safe：扫描源全读不到时一律视为 legacy-wired（宁可不自动装载，绝不双载）
---@param relpath string
---@return boolean
function loader.IsLegacyWired(relpath)
	if not WIRED_CACHE then
		WIRED_CACHE, WIRED_SCAN_OK = BuildWiredCache(nil)
	end
	if not WIRED_SCAN_OK then return true end
	relpath = NormalizePath(relpath)
	return WIRED_CACHE[relpath] == true or WIRED_CACHE[string.gsub(relpath, "^.*/", "")] == true
end

-- flat 布局 realm 分派：文件名约定 → 该文件的装载动作
-- default_realm：无 sv_/cl_ 前缀也不匹配固定名约定时的归属（vgui 等纯客户端目录传 "client"）
local function DispatchFlat(relpath, filename, register_only, default_realm, load_allowed, register_allowed)
	local isserver = string.StartsWith(filename, "sv_") or string.EndsWith(filename, "_sv.lua")
		or filename == "server.lua" or filename == "init.lua"
	local isclient = string.StartsWith(filename, "cl_") or string.EndsWith(filename, "_cl.lua")
		or filename == "client.lua" or filename == "cl_init.lua"
	if not isserver and not isclient then
		isserver = default_realm == "server"
		isclient = default_realm == "client"
	end

	-- 登记腿（下发）：服务端专属文件不进客户端，其余登记
	if register_allowed and not isserver then
		loader.AddCS(relpath)
	end

	-- 装载腿（include）：register_only 或旧清单接管（legacy-wired）时让位
	if not load_allowed then return end

	if isserver then
		if SERVER then loader.Include(relpath) end
	elseif isclient then
		if not SERVER then loader.Include(relpath) end
	else
		loader.Include(relpath)
	end
end

-- library 布局 realm 分派（保持 include_library 旧行为：base 文件不下发）
---@param folder string
---@param subdir string|nil
function loader.LoadLibraryGroup(folder, subdir)
	local root = GamemodeRoot()
	local pattern = root..folder.."/*.lua"
	local prefix = folder.."/"
	if subdir and subdir ~= "" then
		pattern = root..folder.."/"..subdir.."/*.lua"
		prefix = folder.."/"..subdir.."/"
	end

	local files = file.Find(pattern, "LUA")
	files = files or {}
	table.sort(files)

	for _, filename in ipairs(files) do
		local relpath = prefix..filename
		if subdir == "server" then
			if SERVER then loader.Include(relpath) end
		elseif subdir == "client" then
			if SERVER then
				loader.AddCS(relpath)
			else
				loader.Include(relpath)
			end
		elseif subdir == "shared" then
			loader.Include(relpath)
			loader.AddCS(relpath)
		else
			-- base 文件：两端 include，保持旧行为不下发
			loader.Include(relpath)
		end
	end
end

-- 目录级装载入口：发现 → realm 分派 → include / AddCSLuaFile 一次调用
-- 返回：本次实际派工的相对路径数组（发现顺序，供测试/扫描器核对）
---@param dir string
---@param opts LoaderOpts|nil
---@return string[]|nil
function loader.LoadDir(dir, opts)
	opts = opts or {}
	dir = NormalizePath(dir or "")
	if dir == "." then dir = "" end

	local layout = opts.layout or "flat"
	local register_only = opts.register_only
	local skip = opts.skip or {}
	local order = opts.order or {}
	local default_realm = opts.default_realm or "shared"

	if layout == "library" then
		-- library 布局：固定分组次序 base → server → client → shared（旧行为）
		loader.LoadLibraryGroup(dir, "")
		loader.LoadLibraryGroup(dir, "server")
		loader.LoadLibraryGroup(dir, "client")
		loader.LoadLibraryGroup(dir, "shared")
		return
	end

	local root = GamemodeRoot()
	local pattern = dir == "" and (root.."*.lua") or (root..dir.."/*.lua")
	local prefix = dir == "" and "" or (dir.."/")

	local found = file.Find(pattern, "LUA")
	found = found or {}
	-- 只认 *.lua 条目（file.Find 的 files 侧按 pattern 过滤，这里再兜一层）：
	-- 目录内知识库文档（AGENTS.md 等）永不进登记/装载
	local files = {}
	for _, filename in ipairs(found) do
		if string.EndsWith(filename, ".lua") then
			files[#files + 1] = filename
		end
	end
	found = files
	table.sort(found)

	-- 内置例外（仅根扫描）：入口文件的**装载序列**在 init/cl_init 固化（装载腿在 Dispatch 让位），
	-- 但客户端入口文件（cl_init/shared/loader）必须照常**登记下发**——
	-- contract 删除手工清单后它们的下发只剩 seam 这一路（init.lua 服务端专属，派工层不下发）。
	local ENTRY_FILES = {
		["init.lua"] = "服务端入口，装载序列固化在 init.lua",
		["cl_init.lua"] = "客户端入口，装载序列固化在 cl_init.lua",
		["shared.lua"] = "共享入口，装载序列固化在 init/cl_init 的 include(shared.lua)",
		["loader.lua"] = "本文件（loader module 自身）",
	}

	-- 显式例外清单（loader.RootExceptions，仅根扫描生效，逐条注明理由）：
	-- contract 阶段清空后即达成「放入目录即装载、零例外」。
	-- 显式例外清单（调用方 opts.skip）：跳过仍归旧手工清单装载/登记的条目
	local pending = {}
	for _, filename in ipairs(found) do
		local skip_reason = skip[filename]
		if not skip_reason and dir == "" then
			skip_reason = loader.RootExceptions[filename]
		end
		if not skip_reason then
			pending[filename] = true
		end
	end

	local dispatched = {}

	-- 仅在需要执行自动装载时才扫描旧清单接管缓存（register_only 跳过全盘读盘+正则）
	local wired, scan_ok
	if not register_only then
		local scanned = {}
		for _, filename in ipairs(found) do
			scanned[#scanned + 1] = prefix..filename
		end
		wired, scan_ok = BuildWiredCache(scanned)
	end

	-- 派工一个文件：登记腿总是执行（显式例外除外；入口文件照常登记下发，init.lua 服务端专属不下发），
	-- 装载腿额外受 register_only、入口文件（装载序固化）与 legacy-wired（旧清单接管）三重让位
	local function Dispatch(filename)
		local relpath = prefix..filename
		local load_allowed = false
		if not register_only then
			local isentry = dir == "" and ENTRY_FILES[filename] ~= nil
			local iswired = true
			if scan_ok then
				iswired = wired[relpath] == true or wired[string.gsub(relpath, "^.*/", "")] == true
			end
			load_allowed = not isentry and not iswired
		end
		DispatchFlat(relpath, filename, register_only, default_realm, load_allowed, true)
		dispatched[#dispatched + 1] = relpath
	end

	-- 加载顺序显式例外：opts.order 列出的文件按数组顺序最先装载
	for _, filename in ipairs(order) do
		if pending[filename] then
			pending[filename] = nil
			Dispatch(filename)
		end
	end

	-- 其余文件按文件名字典序装载
	local rest = {}
	for filename in pairs(pending) do
		rest[#rest + 1] = filename
	end
	table.sort(rest)
	for _, filename in ipairs(rest) do
		Dispatch(filename)
	end

	return dispatched
end

-- ============================================================================
-- 兼容入口：include_library（server/client/shared 子目录约定的模块文件夹）
-- 等价 loader.LoadDir(folder, { layout = "library" })，调用方无需改动。
-- ============================================================================
---@param folder string
---@return string[]|nil
function include_library(folder)
	loader.LoadDir(folder, { layout = "library" })
end
include_folder = include_library
load_folder = include_library
load_library = include_library
