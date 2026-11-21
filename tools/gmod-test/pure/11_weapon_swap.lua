-- ============================================================================
-- 11_weapon_swap.lua — 工单 11 纯逻辑单测（不依赖 GMod，纯 LuaJIT 可跑）
-- 覆盖：换枪事务的调用序列不变量（发放新枪 → 清空旧枪 → 切枪 → 移除旧枪 →
--       备选更新 → AmmoIfHas 弹药迁移）、发放失败不产生任何后续副作用、
--       废料结算（收费/退款/佣金）、品质档位策略（适用档位/退款/手续费单一来源）。
-- 全部通过假 player（duck-typed interface）驱动，不触达引擎。
--
-- 运行（仓库根任意 cwd 均可）：
--     luajit tools/gmod-test/pure/11_weapon_swap.lua
-- 退出码 0 = 全部通过；1 = 有断言失败
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local GMDIR = here .. "/../../../gamemodes/zombiesurvival/gamemode"

-- ---------------------------------------------------------------------------
-- 最小 stub：换枪事务 module 的结算/收费经 GAMEMODE:GetUpgradeScrap 取价，
-- 这里用 sh_weaponquality.lua 的真实算术 + 固定价表，保证与实装同源。
-- ---------------------------------------------------------------------------
GM = {}
GAMEMODE = GM
translate = { Get = function(key) return key end, Format = function(key, ...) return key end }
Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
COLOR_GREEN = "COLOR_GREEN"

dofile(GMDIR .. "/sh_weaponquality.lua")
dofile(GMDIR .. "/sh_weaponswap.lua")

assert(type(ZSWeaponSwap) == "table" and type(ZSWeaponSwap.Swap) == "function", "ZSWeaponSwap 未加载")

GM.ScrapVals = { 4, 10, 20 }

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

-- ---------------------------------------------------------------------------
-- 假 player / 假武器 / 假重构台（duck-typed；记录调用序列与弹药账本）
-- ---------------------------------------------------------------------------
local function FakeWeapon(class, t)
	t = t or {}
	t.Class = class
	if t.Valid == nil then t.Valid = true end
	function t:IsValid() return self.Valid end
	function t:EmptyAll(back) self.Emptied = true end
	return t
end

local function FakeRemantler(owner)
	local ent = { scraps = 0, owner = owner, Valid = true, notifies = {} }
	function ent:IsValid() return self.Valid end
	function ent:GetObjectOwner() return self.owner end
	function ent:SetScraps(n) self.scraps = n end
	function ent:GetScraps() return self.scraps end
	return ent
end

local function FakePlayer()
	local pl = { calls = {}, ammo = {}, notes = {} }
	function pl:IsValid() return true end
	function pl:GiveEmptyWeapon(class)
		self.calls[#self.calls + 1] = "GiveEmptyWeapon:" .. class
		if self.FailGive then return FakeWeapon(class, { Valid = false }) end
		self.NewWeapon = FakeWeapon(class, { AmmoIfHas = self.NewAmmoIfHas, Primary = self.NewPrimary })
		return self.NewWeapon
	end
	function pl:GetActiveWeapon() return self.ActiveWeapon end
	function pl:SelectWeapon(class) self.calls[#self.calls + 1] = "SelectWeapon:" .. class end
	function pl:StripWeapon(class) self.calls[#self.calls + 1] = "StripWeapon:" .. class end
	function pl:UpdateAltSelectedWeapon() self.calls[#self.calls + 1] = "UpdateAltSelectedWeapon" end
	function pl:RemoveAmmo(n, amtype) self.calls[#self.calls + 1] = ("RemoveAmmo:%d:%s"):format(n, amtype)
		self.ammo[amtype] = (self.ammo[amtype] or 0) - n end
	function pl:GiveAmmo(n, amtype) self.calls[#self.calls + 1] = ("GiveAmmo:%d:%s"):format(n, amtype)
		self.ammo[amtype] = (self.ammo[amtype] or 0) + n end
	function pl:CenterNotify(...) self.notes[#self.notes + 1] = ... end
	return pl
end

local function seq_has(calls, step)
	for i, c in ipairs(calls) do
		if c == step then return i end
	end
	return nil
end

-- ---------------------------------------------------------- 换枪事务调用序列
do
	local pl = FakePlayer()
	pl.ActiveWeapon = FakeWeapon("weapon_zs_old")
	local oldtbl = { AmmoIfHas = true, Primary = { Ammo = "old_ammo" } }
	pl.NewAmmoIfHas = true
	pl.NewPrimary = { Ammo = "new_ammo" }

	local newwep = ZSWeaponSwap.Swap(pl, "weapon_zs_old", "weapon_zs_new", oldtbl)
	check(newwep ~= nil and newwep.Class == "weapon_zs_new", "事务：返回新枪")

	local c = pl.calls
	local i1 = seq_has(c, "GiveEmptyWeapon:weapon_zs_new")
	local i2 = seq_has(c, "EmptyAll") or (pl.ActiveWeapon.Emptied and 1 or nil)
	local i3 = seq_has(c, "SelectWeapon:weapon_zs_new")
	local i4 = seq_has(c, "StripWeapon:weapon_zs_old")
	local i5 = seq_has(c, "UpdateAltSelectedWeapon")
	local i6 = seq_has(c, "RemoveAmmo:1:old_ammo")
	local i7 = seq_has(c, "GiveAmmo:1:new_ammo")

	check(pl.ActiveWeapon.Emptied, "事务：旧枪弹匣清空（EmptyAll）")
	check(i1 and i3 and i4 and i5 and i1 < i3 and i3 < i4 and i4 < i5,
		"事务：发放→切枪→移除→备选更新的顺序不变")
	check(i6 and i7 and i5 < i6 and i6 < i7, "事务：AmmoIfHas 弹药迁移在换枪序列之后（旧-1/新+1）")
end

-- 发放失败：零副作用
do
	local pl = FakePlayer()
	pl.FailGive = true
	pl.ActiveWeapon = FakeWeapon("weapon_zs_old")
	local newwep = ZSWeaponSwap.Swap(pl, "weapon_zs_old", "weapon_zs_new", { AmmoIfHas = true, Primary = { Ammo = "a" } })
	check(newwep == nil, "事务：发放失败返回 nil")
	check(#pl.calls == 1, "事务：发放失败不产生任何后续调用（不切枪/不扣弹）")
end

-- 非 AmmoIfHas 武器不做弹药迁移
do
	local pl = FakePlayer()
	pl.ActiveWeapon = FakeWeapon("weapon_zs_old")
	ZSWeaponSwap.Swap(pl, "weapon_zs_old", "weapon_zs_new", {})
	check(seq_has(pl.calls, "RemoveAmmo:1:old_ammo") == nil and seq_has(pl.calls, "GiveAmmo:1:new_ammo") == nil,
		"事务：非 AmmoIfHas 不迁移弹药计数")
end

-- ------------------------------------------------------------ 废料结算
do
	local owner = FakePlayer()
	local remantler = FakeRemantler(owner)
	local pl = FakePlayer()

	ZSWeaponSwap.SettleScrap(pl, { Charge = 10, Refund = 0 })
	check(pl.ammo["scrap"] == -10, "结算：Charge 扣废料")
	check(#pl.notes == 0, "结算：纯收费无提示")

	pl = FakePlayer()
	ZSWeaponSwap.SettleScrap(pl, { Refund = 6 })
	check(pl.ammo["scrap"] == 6, "结算：Refund 退废料")

	pl = FakePlayer()
	ZSWeaponSwap.SettleScrap(pl, { Charge = 10, Commission = 1, Remantler = remantler })
	check(remantler.scraps == 1, "结算：佣金落重构台")
	check(owner.notes[1] == COLOR_GREEN, "结算：佣金提示发给重构台所有者")

	-- 所有者是结算者本人：不付佣金（与旧实现一致）
	local selfowner = FakePlayer()
	local selfremantler = FakeRemantler(selfowner)
	ZSWeaponSwap.SettleScrap(selfowner, { Charge = 10, Commission = 1, Remantler = selfremantler })
	check(selfremantler.scraps == 0, "结算：所有者=本人时不付佣金")
end

-- ------------------------------------------------------- 品质档位策略单一来源
local base = { Tier = 1 }                                  -- 基础武器（无 QualityTier）
local tier1 = { Tier = 1, QualityTier = 1, BaseQuality = "weapon_zs_x" }
local tier2 = { Tier = 1, QualityTier = 2, BaseQuality = "weapon_zs_x" }
local tier3 = { Tier = 1, QualityTier = 3, BaseQuality = "weapon_zs_x" }

check(ZSWeaponSwap.GetVariantAction(base) == ZSWeaponSwap.ACTION_UPGRADE, "档位策略：基础武器 → upgrade")
check(ZSWeaponSwap.GetVariantAction(tier1) == ZSWeaponSwap.ACTION_REMANTLE, "档位策略：一档 → remantle")
check(ZSWeaponSwap.GetVariantAction(tier2) == nil, "档位策略：二档 → nil（灰置）")
check(ZSWeaponSwap.GetVariantAction(tier3) == nil, "档位策略：三档 → nil（灰置）")

check(ZSWeaponSwap.IsUpgradable(base) and ZSWeaponSwap.IsUpgradable(tier2), "档位策略：升级适用 ≤ 二档")
check(not ZSWeaponSwap.IsUpgradable(tier3), "档位策略：三档封顶不可升")

check(ZSWeaponSwap.IsRemantleable(tier1), "档位策略：快速重组适用一档")
check(not ZSWeaponSwap.IsRemantleable(base), "档位策略：基础武器不可快速重组")
check(not ZSWeaponSwap.IsRemantleable(tier2), "档位策略：二档不可快速重组")

-- 退款策略：回退 = 一档升级价；换轨 = 0
check(ZSWeaponSwap.GetRemantleRefund(tier1, true) == GM:GetUpgradeScrap(tier1, 1),
	"退款策略：回退价与一档升级价同源同值")
check(ZSWeaponSwap.GetRemantleRefund(tier1, false) == 0, "退款策略：换轨净 0")

-- 手续费策略：8% 向上取整
check(ZSWeaponSwap.GetCommission(10) == 1, "手续费策略：8% 向上取整")
check(ZSWeaponSwap.GetCommission(13) == 2, "手续费策略：13×8%=1.04 向上取整 → 2")
check(ZSWeaponSwap.GetCommission(100) == 8, "手续费策略：100×8%=8")

-- ---------------------------------------------------------------- 收尾
if failures > 0 then
	print(string.format("FAILED: %d assertion(s)", failures))
	os.exit(1)
end
print("ALL PASS")
os.exit(0)
