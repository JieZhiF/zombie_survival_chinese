-- ============================================================================
-- 12_quality_naming.lua — 工单 12 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：品质档位数据的命名化收口——命名字段（Name/DamageMult/BranchSuffix、
--       Main/Killicon）是唯一形态，位置镜像 [1]/[2]/[3] 已退役（无位置槽位）；
--       分支自定义品质名经 GetBranchQualityName 命名读取；
--       击杀图标取色的历史槽位语义经 GM:GetBranchKilliconColor 锁定
--       （含分支号 ≥2 越界返 nil 的既有表现，勿"修复"）。
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/12_quality_naming.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

GM = {}
GAMEMODE = GM
translate = { Get = function(key) return key end, Format = function(key, ...) return key end }
Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end

dofile(GMDIR .. "/sh_weaponquality.lua")

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

-- -------------------------------------------- 品质档位：命名字段是唯一形态
for tier, quality in ipairs(GM.WeaponQualities) do
	check(type(quality.Name) == "string" and quality.Name ~= "",
		("命名化：品质%d 存在 Name 字段"):format(tier))
	check(type(quality.DamageMult) == "number",
		("命名化：品质%d 存在 DamageMult 字段"):format(tier))
	check(type(quality.BranchSuffix) == "string",
		("命名化：品质%d 存在 BranchSuffix 字段"):format(tier))

	-- 无位置镜像：命名字段是唯一形态（历史 [1]/[2]/[3] 已退役）
	check(rawget(quality, 1) == nil and rawget(quality, 2) == nil and rawget(quality, 3) == nil,
		("无镜像：品质%d 无位置槽位 [1]/[2]/[3]"):format(tier))
end

for tier, row in ipairs(GM.WeaponQualityColors) do
	check(type(row.Main) == "table", ("命名化：品质%d 存在 Main 颜色字段"):format(tier))
	check(type(row.Killicon) == "table", ("命名化：品质%d 存在 Killicon 颜色字段"):format(tier))
	check(rawget(row, 1) == nil and rawget(row, 2) == nil,
		("无镜像：品质%d 颜色行无位置槽位 [1]/[2]"):format(tier))
end

-- ------------------------------------ 击杀图标取色的历史槽位语义（命名化后不变）
local row1 = GM.WeaponQualityColors[1]
check(GM:GetBranchKilliconColor(1, nil) == row1.Main, "取色语义：无分支 → Main 色")
check(GM:GetBranchKilliconColor(1, 0) == row1.Main, "取色语义：b=0 → Main 色")
check(GM:GetBranchKilliconColor(1, 1) == row1.Killicon, "取色语义：b=1 → Killicon 色")
check(GM:GetBranchKilliconColor(1, 2) == nil, "取色语义：b=2 越界 → nil（既有表现锁定）")
check(GM:GetBranchKilliconColor(1, 3) == nil, "取色语义：b=3 越界 → nil（既有表现锁定）")
check(GM:GetBranchKilliconColor(99, nil) == nil, "取色语义：未知档位 → nil")

-- -------------------------------------------- 分支自定义品质名的命名读取收口
local branch = { NewNames = { "A", "B", "C" }, PrintName = "BR" }
check(GM:GetBranchQualityName(branch, 1) == "A", "命名读取：NewNames[1] 经 interface 取出")
check(GM:GetBranchQualityName(branch, 3) == "C", "命名读取：NewNames[3] 经 interface 取出")
check(GM:GetBranchQualityName({ PrintName = "X" }, 1) == nil, "命名读取：无 NewNames → nil")
check(GM:GetBranchQualityName(nil, 1) == nil, "命名读取：无分支 → nil")

-- ---------------------------------------------------------------- 收尾
if failures > 0 then
	print(string.format("FAILED: %d assertion(s)", failures))
	os.exit(1)
end
print("ALL PASS")
os.exit(0)
