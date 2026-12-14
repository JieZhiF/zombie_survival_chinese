-- ============================================================================
-- sh_weaponswap.lua — 换枪事务 module（swap-and-refund）：升级 / 快速重组共用
-- ============================================================================
-- module 职责：
--   * 品质档位策略唯一来源：适用档位（升级 / 快速重组）、废料退款、手续费（佣金）。
--   * 换枪事务一次实现：发放新枪 → 清空旧枪弹匣 → 切枪 → 移除旧枪 → 更新备选武器 → 迁移弹药。
--   * 废料结算一次实现：收费 / 退款 / 佣金。
-- 两个命令（zs_upgrade / zs_quickremantle）的差异只留在各自的校验与提示文案上。
--
-- interface（客户端 UI 与服务端命令共用）：
--   ZSWeaponSwap.ACTION_UPGRADE / ACTION_REMANTLE     动作种类常量
--   ZSWeaponSwap.GetVariantAction(wtbl)               档位策略：动作种类或 nil（nil = 灰置不可动）
--   ZSWeaponSwap.IsUpgradable(wtbl)                   升级适用档位（三档封顶）
--   ZSWeaponSwap.IsRemantleable(wtbl)                 快速重组适用档位（仅一档品质武器）
--   ZSWeaponSwap.GetUpgradeCharge(wtbl, qualitychoice) 升级收费（与 GetUpgradeScrap 同源）
--   ZSWeaponSwap.GetRemantleRefund(wtbl, revert)      快速重组退款（回退=一档升级价；换轨=0）
--   ZSWeaponSwap.GetCommission(charge)                重构台手续费（仅正向升级收取）
--   ZSWeaponSwap.Swap(pl, oldclass, newclass, oldtbl) 换枪事务（duck-typed player，假 player 可测）
--   ZSWeaponSwap.SettleScrap(pl, settle)              废料结算（Charge/Refund/Commission/Remantler）
--   ZSWeaponSwap.RequestVariantAction(wtbl, branch)   客户端动作入口（指令路由收在 module，UI 不拼命令字符串）—— CLIENT
--
-- 纯度：加载与调用均不触达引擎 API（net/ents/timer）；pl 参数是 duck-typed player
--       interface（GiveEmptyWeapon / GetActiveWeapon / SelectWeapon / StripWeapon /
--       UpdateAltSelectedWeapon / RemoveAmmo / GiveAmmo），换枪事务与结算可用假 player
--       直跑测试：tools/gmod-test/pure/11_weapon_swap.lua。
-- ============================================================================

ZSWeaponSwap = ZSWeaponSwap or {}

-- ---------------------------------------------------------------------------
-- 品质档位策略（单一来源：适用档位 / 退款 / 手续费）
-- ---------------------------------------------------------------------------

-- 动作种类
ZSWeaponSwap.ACTION_UPGRADE = "upgrade"    -- 升一档（基础武器可带分支；一/二档继续爬档）
ZSWeaponSwap.ACTION_REMANTLE = "remantle"  -- 一档快速重组（回退基础武器 / 换分支）

-- 档位策略：给定武器表，变体行/命令可执行的动作；nil = 二档以上灰置不可动
function ZSWeaponSwap.GetVariantAction(wtbl)
	if not wtbl then return nil end

	local tier = wtbl.QualityTier
	if tier == 1 then
		return ZSWeaponSwap.ACTION_REMANTLE
	end
	if (tier or 0) >= 2 then
		return nil
	end
	return ZSWeaponSwap.ACTION_UPGRADE
end

-- 升级适用档位（单一来源）：三档封顶（目标类是否注册由命令侧校验兜底，与旧实现一致）
function ZSWeaponSwap.IsUpgradable(wtbl)
	return wtbl ~= nil and (wtbl.QualityTier or 0) < 3
end

-- 快速重组适用档位（单一来源）：仅一档品质武器（有 BaseQuality 且 QualityTier == 1）
function ZSWeaponSwap.IsRemantleable(wtbl)
	return wtbl ~= nil and wtbl.BaseQuality ~= nil and wtbl.QualityTier == 1
end

-- 升级收费（与 GM:GetUpgradeScrap 同源同值）
function ZSWeaponSwap.GetUpgradeCharge(wtbl, qualitychoice)
	return GAMEMODE:GetUpgradeScrap(wtbl, qualitychoice)
end

-- 快速重组退款（回退 = 与当初升级到一档的花费同源同值；换轨 = 0，不扣不退）
function ZSWeaponSwap.GetRemantleRefund(wtbl, revert)
	return revert and GAMEMODE:GetUpgradeScrap(wtbl, 1) or 0
end

-- 重构台手续费（仅正向 zs_upgrade 付费才产生佣金；「佣金不追回」共识不变）
function ZSWeaponSwap.GetCommission(charge)
	return math.ceil(charge * 0.08)
end

-- ---------------------------------------------------------------------------
-- 换枪事务（唯一实现）：升级与快速重组共用，不再各留一份「照 zs_upgrade」的复制序列
-- ---------------------------------------------------------------------------

-- 发放新枪 → 清空旧枪弹匣退备弹 → 选中新枪 → 移除旧枪 → 更新备选武器 → 迁移 AmmoIfHas 弹药计数。
-- 返回 newwep；发放失败（无效实体）返回 nil 且不做任何后续步骤。
function ZSWeaponSwap.Swap(pl, oldclass, newclass, oldtbl)
	local oldwep = pl:GetActiveWeapon()
	local oldcust = oldwep and oldwep.ZSCustomizeState or nil

	local newwep = pl:GiveEmptyWeapon(newclass)
	if not newwep or not newwep:IsValid() then return nil end

	oldwep:EmptyAll(true)
	pl:SelectWeapon(newclass)
	pl:StripWeapon(oldclass)
	pl:UpdateAltSelectedWeapon()

	-- 延续兼容的武器配件改造状态（如升级品质时保留瞄具/握把/枪口）
	if oldcust and ZSWeaponCustomize then
		local carried = {}
		for slotId, optId in pairs(oldcust) do
			if ZSWeaponCustomize.ValidateChoice(newwep, slotId, optId) then
				carried[slotId] = optId
			end
		end
		if next(carried) ~= nil then
			newwep.ZSCustomizeState = carried
			newwep:SetNWString("ZS_CustState", ZSWeaponCustomize.Serialize(carried))
			ZSWeaponCustomize.ApplyToWeapon(newwep, carried)
		end
	end

	-- AmmoIfHas 类武器的弹药计数迁移（旧枪 -1 / 新枪 +1）
	if oldtbl and oldtbl.AmmoIfHas then
		pl:RemoveAmmo(1, oldtbl.Primary.Ammo)
	end
	if newwep.AmmoIfHas then
		pl:GiveAmmo(1, newwep.Primary.Ammo)
	end

	return newwep
end

-- 废料结算（唯一实现）：settle = { Charge=收费, Refund=退款, Commission=佣金, Remantler=重构台 }
-- 佣金只在正向升级的结算单里出现（策略见 GetCommission）；重构台无所有者或所有者是
-- 结算者本人时不付佣金（与旧实现一致）。
function ZSWeaponSwap.SettleScrap(pl, settle)
	if settle.Charge and settle.Charge > 0 then
		pl:RemoveAmmo(settle.Charge, "scrap")
	end

	if settle.Refund and settle.Refund > 0 then
		pl:GiveAmmo(settle.Refund, "scrap")
	end

	if settle.Commission and settle.Commission > 0 and settle.Remantler and settle.Remantler:IsValid() then
		local owner = settle.Remantler.GetObjectOwner and settle.Remantler:GetObjectOwner() or settle.Remantler:GetOwner()
		if owner:IsValid() and owner ~= pl then
			settle.Remantler:SetScraps(settle.Remantler:GetScraps() + settle.Commission)
			owner:CenterNotify(COLOR_GREEN, translate.Format("remantle_used", settle.Commission))
		end
	end
end

-- ---------------------------------------------------------------------------
-- 客户端动作入口：变体行只问档位策略拿动作，指令名与参数拼装收在 module
-- ---------------------------------------------------------------------------
if CLIENT then
	function ZSWeaponSwap.RequestVariantAction(wtbl, branch)
		local action = ZSWeaponSwap.GetVariantAction(wtbl)
		if not action then return false end

		if action == ZSWeaponSwap.ACTION_REMANTLE then
			-- 一档快速重组：回退传 standard，换轨传分支号
			RunConsoleCommand("zs_quickremantle", branch == 0 and "standard" or tostring(branch))
		else
			-- 升一档：标准传 0，分支传分支号
			RunConsoleCommand("zs_upgrade", branch == 0 and "0" or tostring(branch))
		end

		return true
	end
end
