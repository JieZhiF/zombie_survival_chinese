-- ============================================================================
-- cl_net.lua - 库存网络同步 adapter（客户端应用侧）
-- 服务端唯一发包点在 server/sv_net.lua；本文件是库存同步的唯一收包点：
-- 收到消息只做「应用到 ZSInventory 状态 + 通知 UI 刷新」，不承载业务规则。
-- ============================================================================

ZSInventoryNet = ZSInventoryNet or {}

-- 应用单条物品计数（服务端推送的绝对值；目标玩家按 self 诚实取数）
function ZSInventoryNet.ApplyItem(pl, item, count)
	local prevcount = ZSInventory.GetCount(pl, item)
	ZSInventory.SetCount(pl, item, count)

	-- 如果库存界面打开，同步更新网格显示
	if GAMEMODE.InventoryMenu and GAMEMODE.InventoryMenu:IsValid() then
		if count > prevcount then
			GAMEMODE:InventoryAddGridItem(item, GAMEMODE:GetInventoryItemType(item))
		else
			GAMEMODE:InventoryRemoveGridItem(item)
		end
	end

	-- 更新本地玩家饰品效果
	if MySelf and MySelf:IsValid() then
		MySelf:ApplyTrinkets()
	end
end

-- 应用库存清空
function ZSInventoryNet.ApplyWipe(pl)
	ZSInventory.Reset(pl)

	if GAMEMODE.InventoryMenu and GAMEMODE.InventoryMenu:IsValid() then
		GAMEMODE:InventoryWipeGrid()
	end

	MySelf:ApplyTrinkets()
end

-- 接收服务器发来的单个库存物品数量更新（net 输入 adapter）
net.Receive(NET_MSG.INVENTORYITEM, function()
	local item = net.ReadString()
	local count = net.ReadUInt(8)
	ZSInventoryNet.ApplyItem(MySelf, item, count)
end)

-- 接收服务器清空库存指令（net 输入 adapter）
net.Receive(NET_MSG.WIPEINVENTORY, function()
	ZSInventoryNet.ApplyWipe(MySelf)
end)
