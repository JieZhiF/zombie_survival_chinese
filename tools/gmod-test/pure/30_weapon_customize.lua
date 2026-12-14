-- ============================================================================
-- 30_weapon_customize.lua — 武器配件改造系统纯逻辑单测
-- 覆盖：序列化/反序列化、M4/派生品质武器档案解析、sights_whocares++++++++
--       等组别切换（VElements 与 WElements 同步）、音效/倍率应用与复位、
--       非配置武器的自动探测与非法输入校验。
--
-- 运行：
--     luajit tools/gmod-test/pure/30_weapon_customize.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local ROOT = here .. "/../../.."

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

-- 轻量 GMod 桩环境
table.Copy = function(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do
		out[k] = type(v) == "table" and table.Copy(v) or v
	end
	return out
end

local registeredWeapons = {}
weapons = {
	Get = function(cls) return registeredWeapons[cls] end,
}

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/sh_weapon_customize.lua")

-- 构造与 weapon_zs_m4 一致的模拟表
local function makeM4Elements()
	return {
		["stvol"] = { type = "Model", active = nil },
		["reciever+++++++++"] = { type = "Model", active = nil },
		["reflux"] = { type = "Model", active = true },
		["reflux+"] = { type = "Model", active = true },
		["reflux++"] = { type = "Model", active = true },
		["reflux+++"] = { type = "Model", active = true },
		["reflux++++"] = { type = "Model", active = true },
		["reflux+++++"] = { type = "Model", active = true },
		["reflux++++++"] = { type = "Model", active = true },
		["reflux+++++++"] = { type = "Model", active = true },
		["reflux++++++++"] = { type = "Model", active = true },
		["sights_whocares"] = { type = "Model", active = false },
		["sights_whocares+"] = { type = "Model", active = false },
		["sights_whocares++"] = { type = "Model", active = false },
		["sights_whocares+++"] = { type = "Model", active = false },
		["sights_whocares+++++"] = { type = "Model", active = false },
		["sights_whocares++++++"] = { type = "Model", active = false },
		["sights_whocares+++++++"] = { type = "Model", active = false },
		["sights_whocares++++++++"] = { type = "Model", active = false },
		["tango"] = { type = "Model", active = false },
		["tango+"] = { type = "Model", active = false },
		["tango++"] = { type = "Model", active = false },
		["tango+++"] = { type = "Model", active = false },
		["tango+++++"] = { type = "Model", active = false },
		["tango++++++"] = { type = "Model", active = false },
		["acock"] = { type = "Model", active = false },
		["acock+"] = { type = "Model", active = false },
		["sosilence"] = { type = "Model", active = false },
		["sosilence+"] = { type = "Model", active = true },
		["sosilence++"] = { type = "Model", active = false },
		["muzzlehui"] = { type = "Model", active = false },
		["muzzlehui+"] = { type = "Model", active = false },
		["muzzlehui++"] = { type = "Model", active = false },
		["muzzlehui+++"] = { type = "Model", active = false },
		["foregrip_normal"] = { type = "Model", active = true },
		["foregrip_normal+"] = { type = "Model", active = true },
		["foregrip_skeleton"] = { type = "Model" },
		["foregrip_skeleton+"] = { type = "Model" },
		["foregrip_skeleton++"] = { type = "Model" },
		["foregrip_skeleton+++"] = { type = "Model" },
		["foregrip_skeleton++++"] = { type = "Model" },
		["foregrip_mark"] = { type = "Model", active = false },
		["foregrip_mark+"] = { type = "Model", active = false },
		["handle_magpul"] = { type = "Model", active = true },
		["handle_magpul+"] = { type = "Model", active = true },
		["handle_magpul++"] = { type = "Model", active = true },
		["handle_magpul+++"] = { type = "Model", active = true },
		["handle_skelet"] = { type = "Model", active = false },
		["stock+++"] = { type = "Model", active = true },
		["stock++++"] = { type = "Model", active = true },
		["stock+++++"] = { type = "Model", active = true },
		["stock++++++"] = { type = "Model", active = true },
		["stock+++++++"] = { type = "Model", active = true },
		["stock++++++++"] = { type = "Model", active = true },
		["stock_mark"] = { type = "Model", active = false },
		["stock_mark+"] = { type = "Model", active = false },
		["stock_mark++"] = { type = "Model", active = false },
		["lasersigmaedit+"] = { type = "Model", active = true },
		["laserbeam"] = { type = "Model", active = true },
	}
end

registeredWeapons["weapon_zs_m4"] = {
	ClassName = "weapon_zs_m4",
	VElements = makeM4Elements(),
}
registeredWeapons["weapon_zs_m4_q1"] = {
	ClassName = "weapon_zs_m4_q1",
	BaseQuality = "weapon_zs_m4",
	QualityTier = 1,
	VElements = makeM4Elements(),
}
registeredWeapons["weapon_zs_m4_r1"] = {
	ClassName = "weapon_zs_m4_r1",
	BaseQuality = "weapon_zs_m4",
	QualityTier = 1,
	Branch = 1,
	VElements = { ["lol"] = { type = "Model" }, ["SCOPE1"] = { type = "Model" } },
}

-- 1. 序列化与反序列化往返一致性
local raw = ZSWeaponCustomize.Serialize({ stock = "stock_mark", sights = "sights_whocares", muzzle = "muzzlehui" })
check(raw == "muzzle=muzzlehui;sights=sights_whocares;stock=stock_mark", "Serialize 按键排序确定性输出")
local parsed = ZSWeaponCustomize.Deserialize(raw)
check(parsed.sights == "sights_whocares" and parsed.muzzle == "muzzlehui" and parsed.stock == "stock_mark", "Deserialize 准确还原")
check(ZSWeaponCustomize.Serialize({}) == "", "空表序列化为空串")

-- 2. 档案解析与品质/分支过滤
check(ZSWeaponCustomize.ResolveProfileKey("weapon_zs_m4") == "weapon_zs_m4", "weapon_zs_m4 命中预设档案")
check(ZSWeaponCustomize.ResolveProfileKey("weapon_zs_m4_q1") == "weapon_zs_m4", "品质变体回溯 BaseQuality 命中预设档案")
check(#ZSWeaponCustomize.GetSlots("weapon_zs_m4") == 6, "M4 共 6 个改造槽位")
check(#ZSWeaponCustomize.GetSlots("weapon_zs_m4_r1") == 0, "M4 R1 分支替换 VElements 后不误暴露原 M4 槽位")

-- 3. 校验逻辑
check(ZSWeaponCustomize.ValidateChoice("weapon_zs_m4", "sights", "sights_whocares"), "合法选项 sights_whocares 通过校验")
check(not ZSWeaponCustomize.ValidateChoice("weapon_zs_m4", "sights", "invalid_opt"), "非法选项被拒绝")
check(not ZSWeaponCustomize.ValidateChoice("weapon_zs_m4", "invalid_slot", "reflux"), "非法槽位被拒绝")

-- 4. 应用到武器实例：验证 sights_whocares++++++++ 在 VElements 和 WElements 同步启用，音效与倍率正确变更及恢复
local mockWep = {
	IsValid = function() return true end,
	GetClass = function() return "weapon_zs_m4" end,
	GetTable = function(self) return self end,
	VElements = makeM4Elements(),
	WElements = makeM4Elements(),
	Primary = { Damage = 49, Delay = 0.11, Sound = "Weapon_PyatnadtsatSosilence.SingleHeavy", SilencedSound = "Weapon_PyatnadtsatSosilence.SingleHeavy" },
	ConeMin = 1.5,
	ConeMax = 5.0,
	RecoilUp = 0.4,
	RecoilSide = 0.2,
	AimDownSightsTime = 0.25,
	WalkSpeed = 190,
	IronSights = { Magnification = 1.15 },
}
-- 故意在 WElements 中把 sights_whocares 设为 true、reflux 设为 false，模拟原 weapon_zs_m4 的世界模差异
mockWep.WElements["sights_whocares++++++++"].active = true
mockWep.WElements["reflux"].active = false

ZSWeaponCustomize.ApplyToWeapon(mockWep, { sights = "sights_whocares", muzzle = "muzzlehui" })
check(mockWep.VElements["sights_whocares++++++++"].active == true, "VElements sights_whocares++++++++ 已开启")
check(mockWep.WElements["sights_whocares++++++++"].active == true, "WElements sights_whocares++++++++ 已开启")
check(mockWep.VElements["reflux"].active == false and mockWep.WElements["reflux"].active == false, "原默认 reflux 已在双端关闭")
check(mockWep.VElements["foregrip_skeleton"].active == false and mockWep.VElements["foregrip_normal"].active == true, "前握把互斥清理重叠部件")
check(mockWep.Primary.Sound == "Weapon_Pyatnadtsat.SingleHeavy", "切换制退器后切回非消音枪声")
check(math.abs(mockWep.Primary.Damage - 49 * 1.06) < 0.001, "M4 制退器生效单发伤害 +6%")
check(math.abs(mockWep.RecoilUp - 0.4 * 0.80) < 0.001, "M4 制退器生效后坐力 -20%")
check(math.abs(mockWep.AimDownSightsTime - 0.25 * 0.88) < 0.001, "M4 机械瞄具生效开镜速度 +12%")

-- 4.1 仅 M4 启用属性修饰；spm4 即使同模具也不改属性
local m4Slots = ZSWeaponCustomize.GetSlots("weapon_zs_m4")
local muzzleOpt = nil
for _, sl in ipairs(m4Slots) do
	if sl.id == "muzzle" then
		for _, op in ipairs(sl.options) do
			if op.id == "muzzlehui" then muzzleOpt = op break end
		end
	end
end
local badges = ZSWeaponCustomize.FormatOptionStats(muzzleOpt)
check(#badges == 3 and badges[1].isPro == true, "M4 配件属性格式化生成正负属性条目")

local mockSpM4 = {
	IsValid = function() return true end,
	GetClass = function() return "weapon_zs_spm4" end,
	GetTable = function(self) return self end,
	VElements = makeM4Elements(),
	WElements = makeM4Elements(),
	Primary = { Damage = 50, Delay = 0.11, Sound = "Weapon_PyatnadtsatSosilence.SingleHeavy", SilencedSound = "Weapon_PyatnadtsatSosilence.SingleHeavy" },
	RecoilUp = 0.4,
	IronSights = { Magnification = 1.15 },
}
ZSWeaponCustomize.ApplyToWeapon(mockSpM4, { muzzle = "muzzlehui" })
check(mockSpM4.Primary.Damage == 50 and mockSpM4.RecoilUp == 0.4, "仅 M4 启用属性更改，SPM4 保持原数值")

ZSWeaponCustomize.ApplyToWeapon(mockWep, { sights = "tango" })
check(mockWep.IronSights.Magnification == 1.35, "切换 Tango 倍镜后瞄准倍率更新为 1.35")

ZSWeaponCustomize.ApplyToWeapon(mockWep, { sights = "none" })
check(mockWep.IronSights.Magnification == 1.0, "拆掉瞄准镜后瞄准倍率归 1.0（无放大）")
check(type(mockWep.IronSights.Pos) == "table" and mockWep.IronSights.Pos[3] == 2.38, "拆掉瞄准镜后机瞄高度贴合裸导轨")

ZSWeaponCustomize.ApplyToWeapon(mockWep, {})
check(mockWep.Primary.Sound == "Weapon_PyatnadtsatSosilence.SingleHeavy", "清空状态后恢复原厂枪声")
check(mockWep.Primary.Damage == 49 and mockWep.RecoilUp == 0.4 and mockWep.AimDownSightsTime == 0.25, "清空状态后完整恢复 M4 原厂属性")
check(mockWep.IronSights.Magnification == 1.15, "清空状态后恢复原厂倍率")
local m4Align = ZSWeaponCustomize.GetAlignHints("weapon_zs_m4")
local stubberAlign = ZSWeaponCustomize.GetAlignHints("weapon_zs_stubber")
check(m4Align ~= nil and m4Align.axisElem == "stvol", "M4 返回水平摆正参照元素")
check(stubberAlign ~= nil and stubberAlign.axisElem == "barrel", "Stubber 返回枪管基准摆正（消除倾斜）")

-- 5. Stubber 拆镜关闭 Scoped 与深倍率，复位恢复
registeredWeapons["weapon_zs_stubber"] = {
	ClassName = "weapon_zs_stubber",
	Scoped = true,
	VElements = {
		["lutiscope"] = { type = "Model", active = true },
		["sosilence"] = { type = "Model", active = true },
	},
}
local mockStubber = {
	IsValid = function() return true end,
	GetClass = function() return "weapon_zs_stubber" end,
	GetTable = function(self) return self end,
	Scoped = true,
	VElements = table.Copy(registeredWeapons["weapon_zs_stubber"].VElements),
	WElements = table.Copy(registeredWeapons["weapon_zs_stubber"].VElements),
	Primary = { Sound = "Weapon_SV308.SingleHeavy", SilencedSound = "Weapon_SV308.Sosali" },
	IronSights = { Magnification = 1.15, Pos = { -7.198, -11.86, 2.747 }, Ang = { 0, 0, 0 } },
}
ZSWeaponCustomize.ApplyToWeapon(mockStubber, { sights = "none" })
check(mockStubber.Scoped == false and mockStubber.IronSights.Magnification == 1.0, "Stubber 拆镜后关闭经典狙击遮罩与放大")
ZSWeaponCustomize.ApplyToWeapon(mockStubber, {})
check(mockStubber.Scoped == true, "Stubber 复位后恢复 Scoped 状态")

-- 6. 自动探测兜底：未注册在 CURATED_PROFILES 的 SCK 武器
local customWep = {
	ClassName = "weapon_zs_custom_auto",
	VElements = {
		["body"] = { type = "Model" },
		["opt_holo"] = { type = "Model", active = false },
		["opt_holo+"] = { type = "Model", active = false },
	},
}
local autoSlots = ZSWeaponCustomize.GetSlots(customWep)
check(#autoSlots == 1 and autoSlots[1].id == "auto_opt_holo", "未配置武器自动按前缀聚类 active=false 部件")

if failures > 0 then
	print("FAILED: " .. failures)
	os.exit(1)
end
print("ALL PASSED")
