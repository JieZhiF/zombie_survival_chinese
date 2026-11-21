--[[---------------------------------------------------------------------------
	zs_quickremantle —— 变体快速重组指令（仅限一档品质武器）

	指令格式：
	  zs_quickremantle standard   （或 zs_quickremantle 0）
	      将手持的一档品质武器回退为基础武器，并按一档升级价退还废料；
	  zs_quickremantle <分支号>    （1..3）
	      将手持的一档品质武器切换为同基础武器、指定分支的一档变体。

	规则（档位适用 / 退款 / 手续费策略单一来源：换枪事务 module sh_weaponswap.lua）：
	  1) 回退：按 ZSWeaponSwap.GetRemantleRefund(当前武器表, true)（= 一档升级价）退还废料，
	     不收不付任何佣金；
	  2) 一档换轨：各分支一档的升级价同值，费用对冲净 0，不扣不退、不发佣金
	     （与「佣金不追回」共识一致，只有正向 zs_upgrade 付费才产生佣金）；
	  3) 仅处理一档品质武器（ZSWeaponSwap.IsRemantleable：有 BaseQuality 且 QualityTier == 1），
	     基础武器或二/三档品质武器一律拒绝（提示 pinv_only_tier1）。
	换枪序列（发放新枪/清空旧枪/切枪/迁移弹药）与废料结算与 zs_upgrade 共用换枪事务
	module 的一次实现，本命令只留校验与提示文案。
---------------------------------------------------------------------------]]

-- 变体快速重组：回退/换轨手持的一档品质武器
concommand.Add("zs_quickremantle", function(sender, command, arguments)
	-- 校验发送者：有效、已连接、存活的巨人类玩家，且必须携带目标参数
	if not (sender:IsValid() and sender:IsConnected() and sender:IsValidLivingHuman()) or #arguments == 0 then return end

	-- 必须靠近重构台（写法照 zs_upgrade）
	if not sender:NearRemantler() then
		GAMEMODE:ConCommandErrorMessage(sender, translate.ClientGet(sender, "need_to_be_near_remantler"))
		return
	end

	-- 取手持武器：必须是一档品质武器（档位适用规则单一来源：ZSWeaponSwap.IsRemantleable）
	local wep = sender:GetActiveWeapon()
	local wtbl = wep and wep:IsValid() and weapons.Get(wep:GetClass()) or nil
	if not ZSWeaponSwap.IsRemantleable(wtbl) then
		GAMEMODE:ConCommandErrorMessage(sender, translate.ClientGet(sender, "pinv_only_tier1"))
		return
	end

	-- 解析目标参数：standard/0 = 回退基础武器；1..3 = 切换分支
	local oldclass = wep:GetClass()
	local target = arguments[1]
	local revert = target == "standard" or target == "0"
	local targetclass

	if revert then
		-- 回退：目标类 = 基础武器类
		targetclass = wtbl.BaseQuality
	else
		local branch = tonumber(target)
		if not branch or branch < 1 or branch > 3 then return end

		-- 已处于该分支：原地直接返回
		if wtbl.Branch == branch then return end

		-- 换轨：目标类 = 基础武器对应分支的一档变体
		targetclass = GAMEMODE:GetWeaponClassOfQuality(wtbl.BaseQuality, 1, branch)
	end

	-- 目标类必须已注册（照 zs_upgrade 静默返回）
	local classtbl = weapons.Get(targetclass)
	if not classtbl then return end

	-- 玩家已拥有目标类武器时照 zs_upgrade 拒绝
	if sender:HasWeapon(targetclass) then
		GAMEMODE:ConCommandErrorMessage(sender, translate.ClientGet(sender, "remantle_cannot"))
		return
	end

	-- 回退退款额（退款策略单一来源：ZSWeaponSwap.GetRemantleRefund；换轨时为 0，不扣不退）
	local refund = ZSWeaponSwap.GetRemantleRefund(wtbl, revert)

	-- 换枪事务 + 废料结算（与 zs_upgrade 共用换枪事务 module 的一次实现，不再保留复制序列）
	local newwep = ZSWeaponSwap.Swap(sender, oldclass, targetclass, wtbl)
	if newwep then
		ZSWeaponSwap.SettleScrap(sender, { Refund = refund })

		if revert then
			-- 回退：退还升级废料（不收不付佣金）
			sender:CenterNotify(translate.ClientGet(sender, "pinv_reverted"))
		else
			-- 一档换轨：费用对冲净 0，不扣不退、不发佣金
			sender:CenterNotify(translate.ClientGet(sender, "pinv_switched"))
		end

		-- 回发重构确认，通知客户端刷新重构界面
		net.Start(NET_MSG.REMANTLECONF)
		net.Send(sender)
	end
end)
