--[[
    武器配件改造服务端鉴权与同步

    游戏内位置：玩家靠近武器重组机操作「武器改造」标签页时接收网络请求
    文件位置：
        本文件    gamemode/sv_weapon_customize.lua    校验请求、维护玩家预设并写入 NWString("ZS_CustState")
        关联      gamemode/sh_weapon_customize.lua    槽位/配件配置表、校验与挂件应用
                  gamemode/sh_weaponswap.lua          升级换枪时延续兼容配件状态
                  gamemode/net_messages.lua           NET_MSG.WEAPON_CUSTOMIZE 常量注册
                  gamemode/init.lua                   服务端显式引入本文件
    常改：
        网络消息处理    net.Receive(NET_MSG.WEAPON_CUSTOMIZE)    L59
    区域：
        1 网络请求鉴权与批量同步   2 玩家同型武器预设自动延续
]]

if util and util.AddNetworkString and NET_MSG and NET_MSG.WEAPON_CUSTOMIZE then
	util.AddNetworkString(NET_MSG.WEAPON_CUSTOMIZE)
end

-- 允许在重组台附近合理交互距离内修改（避免地形/人物轻微遮挡 WorldVisible 导致合法操作被静默丢弃）
local function canCustomizeAtRemantler(sender)
	if sender:NearRemantler() then return true end
	if not (ents and ents.FindByClass) then return false end

	local pos = sender:EyePos()
	for _, ent in pairs(ents.FindByClass("prop_remantler")) do
		if IsValid(ent) and pos:DistToSqr(ent:NearestPoint(pos)) <= 32400 then -- 180 单位
			return true
		end
	end
	return false
end

local function persistAndApplyWeaponState(sender, wep, stateTbl)
	wep.ZSCustomizeState = stateTbl or {}
	local serialized = ZSWeaponCustomize.Serialize(wep.ZSCustomizeState)
	wep:SetNWString("ZS_CustState", serialized)
	ZSWeaponCustomize.ApplyToWeapon(wep, wep.ZSCustomizeState)

	local presetKey = ZSWeaponCustomize.GetPresetKey(wep)
	if presetKey then
		sender.ZSCustomizePresets = sender.ZSCustomizePresets or {}
		local saved = {}
		for k, v in pairs(wep.ZSCustomizeState) do
			saved[k] = v
		end
		sender.ZSCustomizePresets[presetKey] = saved
	end
end

-- ============================================================================
-- 1 网络请求鉴权与批量同步
-- ============================================================================

---接收客户端的武器配件更换/批量恢复/重置请求，校验后写入 NWString 并保存到玩家预设
---@param _len number
---@param sender Player
net.Receive(NET_MSG.WEAPON_CUSTOMIZE, function(_len, sender)
	if not (IsValid(sender) and sender:IsConnected() and sender:IsValidLivingHuman()) then return end

	local now = CurTime()
	if (sender._NextWeaponCustomizeNet or 0) > now then return end
	sender._NextWeaponCustomizeNet = now + 0.1

	if not canCustomizeAtRemantler(sender) then
		GAMEMODE:ConCommandErrorMessage(sender, translate.ClientGet(sender, "need_to_be_near_remantler"))
		return
	end

	local wep = sender:GetActiveWeapon()
	if not IsValid(wep) then return end

	local resetAll = net.ReadBool()
	local slotId = net.ReadString()
	local optionId = net.ReadString()
	if #slotId > 64 or #optionId > 512 then return end

	if resetAll then
		persistAndApplyWeaponState(sender, wep, {})
		return
	end

	if slotId == "__batch__" then
		local incoming = ZSWeaponCustomize.Deserialize(optionId)
		local validated = {}
		for k, v in pairs(incoming) do
			if ZSWeaponCustomize.ValidateChoice(wep, k, v) then
				validated[k] = v
			end
		end
		persistAndApplyWeaponState(sender, wep, validated)
		return
	end

	if not ZSWeaponCustomize.ValidateChoice(wep, slotId, optionId) then return end

	local nextState = {}
	if wep.ZSCustomizeState then
		for k, v in pairs(wep.ZSCustomizeState) do
			nextState[k] = v
		end
	end
	nextState[slotId] = optionId

	persistAndApplyWeaponState(sender, wep, nextState)
end)

-- ============================================================================
-- 2 玩家同型武器预设自动延续
-- ============================================================================

hook.Add("WeaponEquip", "ZSCustomizeRestorePreset", function(wep, owner)
	if not (IsValid(wep) and IsValid(owner) and owner:IsPlayer()) then return end
	if not owner.ZSCustomizePresets then return end

	timer.Simple(0, function()
		if not (IsValid(wep) and IsValid(owner)) then return end
		if wep:GetNWString("ZS_CustState", "") ~= "" then return end

		local presetKey = ZSWeaponCustomize.GetPresetKey(wep)
		local preset = presetKey and owner.ZSCustomizePresets[presetKey]
		if not preset or next(preset) == nil then return end

		local validated = {}
		for k, v in pairs(preset) do
			if ZSWeaponCustomize.ValidateChoice(wep, k, v) then
				validated[k] = v
			end
		end
		if next(validated) == nil then return end

		wep.ZSCustomizeState = validated
		wep:SetNWString("ZS_CustState", ZSWeaponCustomize.Serialize(validated))
		ZSWeaponCustomize.ApplyToWeapon(wep, validated)
	end)
end)
