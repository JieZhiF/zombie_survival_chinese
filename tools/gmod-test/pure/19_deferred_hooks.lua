-- ============================================================================
-- 19_deferred_hooks.lua — 工单 19 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：延迟 hook seam 的「一次声明，统一激活」不变量（防两份清单再次漂移）：
--   * GM.DeferredHooks 声明无重复钩子名
--   * 声明的每个实现引用（"_" 前缀键）在实现文件里真实存在（实现可放在任意文件：
--     cl_init.lua / cl_postprocess.lua / player_movement/client/player_movement.lua）
--   * 实现文件里的每个 _impl 都被声明（占位与换回不会再次各表一份）
--   * RenderScreenspaceEffects 带激活条件（DX≥80 门槛保留旧语义）
--   * PostDrawOpaqueRenderables 不在表内（陈旧漂移条目已移除，见工单备注）
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/19_deferred_hooks.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

local failures = 0
local function check(cond, msg)
	if cond then print("PASS  " .. msg) else print("FAIL  " .. msg) failures = failures + 1 end
end

local function read(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local src = f:read("*a")
	f:close()
	return src
end

local IMPL_FILES = {
	GMDIR .. "/cl_init.lua",
	GMDIR .. "/cl_postprocess.lua",
	GMDIR .. "/player_movement/client/player_movement.lua",
}

local cl_init = read(IMPL_FILES[1])
check(cl_init ~= nil, "读得到 cl_init.lua")
cl_init = cl_init or ""

-- 提取声明表（容忍字段换行：name/impl 相邻即配对）
local declared = {}
local nameseen = {}
local dup = 0
for name, impl in string.gmatch(cl_init, '{%s*name%s*=%s*"([^"]+)"%s*,%s*impl%s*=%s*"([^"]+)"') do
	if nameseen[name] then dup = dup + 1 end
	nameseen[name] = true
	declared[#declared + 1] = { name = name, impl = impl }
end

check(#declared >= 18, string.format("声明表条目齐全（%d 条，期望 ≥18）", #declared))
check(dup == 0, "声明无重复钩子名（旧清单的 HUDWeaponPickedUp 双点名已消除）")
check(nameseen.PostDrawOpaqueRenderables == nil,
	"PostDrawOpaqueRenderables 不在延迟清单（陈旧漂移条目已移除）")

-- 实现面：三个实现文件里的全部 GM:_X 定义
local implseen = {}
for _, path in ipairs(IMPL_FILES) do
	local src = read(path)
	if src then
		for impl in string.gmatch(src, "function%s+GM[.:]([_%w]+)%s*%(") do
			implseen[impl] = true
		end
	end
end

-- 逐条：实现引用必须真实存在
for _, decl in ipairs(declared) do
	check(implseen[decl.impl] == true,
		string.format("%s → %s 实现存在", decl.name, decl.impl))
end

-- 反向：实现文件里的每个 _impl 都要被声明（不再有「从未被恢复」）
for impl in pairs(implseen) do
	if string.sub(impl, 1, 1) == "_" then
		local found = false
		for _, decl in ipairs(declared) do
			if decl.impl == impl then found = true end
		end
		check(found, string.format("%s 已被声明（不再孤置）", impl))
	end
end

-- 激活条件保留旧语义
local rse = cl_init:match('{%s*name%s*=%s*"RenderScreenspaceEffects".-{\n?%s*when%s*=%s*function%s*()%s*return%s*render%.GetDXLevel%(%s*%)%s*>=?=?%s*80')
check(rse ~= nil or cl_init:match('name%s*=%s*"RenderScreenspaceEffects",%s*impl%s*=%s*"_RenderScreenspaceEffects",%s*\n%s*when%s*=') ~= nil,
	"RenderScreenspaceEffects 带 DX≥80 激活条件（旧 DX<80 保持占位语义）")

print(failures == 0 and "ALL PASS" or ("FAILURES: " .. failures))
os.exit(failures == 0 and 0 or 1)
