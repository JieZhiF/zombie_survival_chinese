-- ============================================================================
-- 08_inventory_logic.lua — 工单 07/08 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：物品登记（双键注册表 + Index 序列）、前缀类别解析、合成/分解配方注册与
--       纯查询（含品质变体类名覆盖）、计数增减语义（1→0 置 nil、无货拒绝）、
--       每玩家状态 interface（07：按目标玩家诚实取数，多玩家不串数）、
--       拆解返还与升级收费算术（GetDismantleScrap / GetUpgradeScrap）。
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/08_inventory_logic.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

-- 通过脚本自身路径定位实现文件
local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

-- ---------------------------------------------------------------------------
-- 最小引擎 / 兄弟模块 stub（加载期触达面：translate.Get、Color、GM 表、
-- SKILLMOD_* 常量、skillweb 的 AddTrinket/AddSkillModifier/AddSkillFunction）
-- ---------------------------------------------------------------------------
GM = {}
GAMEMODE = GM

translate = { Get = function(key) return key end, Format = function(key, ...) return key end }
Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
Vector = function(x, y, z) return { x = x, y = y, z = z } end
Angle = function(p, y_, r) return { p = p, y = y_, r = r } end

-- SKILLMOD_* 常量自动桩（trinket 注册段在加载期引用；本测试不考技能数值）
setmetatable(_G, {
	__index = function(t, k)
		if type(k) == "string" and k:sub(1, 9) == "SKILLMOD_" then
			rawset(t, k, k)
			return k
		end
		return nil
	end,
})

-- skillweb 注册桩（trinket 段的加载期副作用不进本测试的覆盖面）
function GM:AddTrinket(name, id) return id, {} end
function GM:AddSkillModifier() end
function GM:AddSkillFunction() end

-- sh_weaponquality.lua 先加载（提供 GetWeaponClassOfQuality 等品质算术）
dofile(GMDIR .. "/sh_weaponquality.lua")
-- 库存 module（物品登记 / 配方 / 计数 / 每玩家 interface）
dofile(GMDIR .. "/inventory/shared/sh_inventory.lua")

assert(type(ZSInventory) == "table" and type(ZSInventory.CountAdd) == "function", "ZSInventory interface 未加载")

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

local function checkf(a, b, msg)
	check(math.abs(a - b) < 1e-9, string.format("%s (期望 %.6f，实际 %.6f)", msg, b, a))
end

-- ---------------------------------------------------------------- 物品登记
local dat = GM.ZSInventoryItemData
check(dat["comp_modbarrel"] ~= nil, "物品登记：按名可查")
check(dat["comp_modbarrel"] == dat[dat["comp_modbarrel"].Index], "物品登记：名字键与 Index 键指向同一数据表")
check(dat["comp_modbarrel"].PrintName == "Inventory_comp_modbarrel", "物品登记：名称字段写入")
check(dat["comp_burstmech"].Index == dat["comp_modbarrel"].Index + 1, "物品登记：Index 序列递增")

-- 前缀类别解析
check(GM:GetInventoryItemType("trinket_ammovestii") == INVCAT_TRINKETS, "类别解析：trin → 饰品")
check(GM:GetInventoryItemType("comp_sawblade") == INVCAT_COMPONENTS, "类别解析：comp → 组件")
check(GM:GetInventoryItemType("cons_x") == INVCAT_CONSUMABLES, "类别解析：cons → 消耗品")
check(GM:GetInventoryItemType("weapon_zs_stubber") == -1, "类别解析：非库存前缀 → -1")

-- ------------------------------------------------------- 合成 / 分解配方
check(GM.Assemblies["weapon_zs_sawhack"][1] == "comp_sawblade", "合成配方：组件槽登记")
check(GM.Assemblies["weapon_zs_sawhack"][2] == "weapon_zs_axe", "合成配方：基础件槽登记")

check(ZSInventory.FindAssembly(GM.Assemblies, "comp_sawblade", "weapon_zs_axe") == "weapon_zs_sawhack",
	"合成查询：(组件, 基础件) → 结果")
check(ZSInventory.FindAssembly(GM.Assemblies, "comp_sawblade", "weapon_zs_glock3") == nil,
	"合成查询：错配基础件 → nil")
check(ZSInventory.FindAssembly(GM.Assemblies, "comp_nope", "weapon_zs_axe") == nil,
	"合成查询：未知组件 → nil")

local bd = ZSInventory.FindBreakdown(GM.Breakdowns, "weapon_zs_stubber")
check(bd and bd.Result == "comp_modbarrel", "分解查询：基础类 → 产物")
check(ZSInventory.FindBreakdown(GM.Breakdowns, "weapon_zs_stubber_q1") == bd,
	"分解查询：品质变体类共享同一配方")
check(ZSInventory.FindBreakdown(GM.Breakdowns, GM:GetWeaponClassOfQuality("weapon_zs_stubber", 3, 1)) == bd,
	"分解查询：分支品质变体类共享同一配方")
check(ZSInventory.FindBreakdown(GM.Breakdowns, "weapon_zs_nonexistent") == nil,
	"分解查询：未注册类 → nil")

-- ------------------------------------------------------------ 计数增减语义
local counts = {}
check(ZSInventory.CountAdd(counts, "comp_sawblade") == 1, "计数：首增 → 1")
check(ZSInventory.CountAdd(counts, "comp_sawblade") == 2, "计数：再增 → 2")
check(ZSInventory.CountTake(counts, "comp_sawblade") == 1, "计数：扣减 → 1")
check(ZSInventory.CountTake(counts, "comp_sawblade") == 0, "计数：扣到 0 返回 0")
check(counts["comp_sawblade"] == nil, "计数：1→0 置 nil 清键")
check(ZSInventory.CountTake(counts, "comp_sawblade") == false, "计数：无货扣减 → false")

-- ------------------------------------------------ 每玩家状态 interface（07）
local plA, plB = {}, {}   -- 假 player（纯表即可承载状态）
ZSInventory.Add(plA, "comp_sawblade")
ZSInventory.Add(plA, "comp_sawblade")
check(ZSInventory.GetCount(plA, "comp_sawblade") == 2, "每玩家：Add 经 interface 落到目标玩家")
check(ZSInventory.GetCount(plB, "comp_sawblade") == 0, "每玩家：其他玩家不串数（07 诚实取数）")
check(plA.ZSInventory ~= plB.ZSInventory, "每玩家：状态表各自独立")

ZSInventory.SetCount(plB, "comp_sawblade", 5)
check(ZSInventory.GetCount(plB, "comp_sawblade") == 5, "每玩家：SetCount 写绝对值（同步落点）")
check(ZSInventory.GetCount(plA, "comp_sawblade") == 2, "每玩家：SetCount 不影响他人")

check(ZSInventory.Take(plB, "comp_sawblade") == 4, "每玩家：Take 返回新计数")
check(ZSInventory.Wipe(plB) == true, "每玩家：Wipe 非空 → true")
check(ZSInventory.GetCount(plB, "comp_sawblade") == 0, "每玩家：Wipe 后为空")
check(ZSInventory.Wipe(plB) == false, "每玩家：Wipe 空表 → false")

ZSInventory.Reset(plA)
check(ZSInventory.GetCount(plA, "comp_sawblade") == 0, "每玩家：Reset 重建空表")

-- ------------------------------------------------ 拆解返还 / 升级收费算术
GM.ScrapVals = { 4, 10, 20 }
GM.ScrapValsTrinkets = { 2, 6 }
GM.DismantleMultipliers = { 1, 1.5, 2, 3 }

-- 基础武器全返：ScrapVals[Tier] * mult[1]，无修正、无折扣
checkf(GM:GetDismantleScrap({ Tier = 1 }), 4, "拆解返还：基础枪 tier1 全返")
-- 品质武器按品质乘数上浮（QualityTier=2 → mult[3]）
checkf(GM:GetDismantleScrap({ Tier = 2, QualityTier = 2 }), 10 * 2, "拆解返还：品质2 乘数上浮")
-- 近战 0.75 折扣
checkf(GM:GetDismantleScrap({ Tier = 1, IsMelee = true }), 4 * 0.75, "拆解返还：近战 ×0.75")
-- 库存物品走饰品价表且减半（除数 2）
checkf(GM:GetDismantleScrap({ Tier = 2 }, true), 6 / 2, "拆解返还：饰品价表 + 减半")

-- 升级收费：ScrapVals[Tier] × 档位系数 × 近战折扣（向上取整）
check(GM:GetUpgradeScrap({ Tier = 2 }, 1) == 10, "升级收费：tier2 升一档")
check(GM:GetUpgradeScrap({ Tier = 2 }, 3) == 30, "升级收费：档位系数线性")
check(GM:GetUpgradeScrap({ Tier = 1, IsMelee = true }, 1) == math.ceil(4 * 0.85), "升级收费：近战 ×0.85 向上取整")

-- 点数/废料互转往返
checkf(GM:ScrapToPoints(GM:PointsToScrap(70)), 70, "经济换算：点数⇄废料往返守恒")

-- ---------------------------------------------------------------- 收尾
if failures > 0 then
	print(string.format("FAILED: %d assertion(s)", failures))
	os.exit(1)
end
print("ALL PASS")
os.exit(0)
