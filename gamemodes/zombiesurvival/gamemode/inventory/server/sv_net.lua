-- ============================================================================
-- sv_net.lua - 库存网络同步 adapter（服务端写侧）
-- 本文件是库存同步的唯一发包点：变更方法（AddInventoryItem / TakeInventoryItem /
-- WipePlayerInventory / GiveInventoryItemByType）只改 ZSInventory 状态，
-- 随后触发这里的 adapter 把增量推给客户端；业务规则不进本文件。
-- 客户端应用侧见 client/cl_net.lua（ZSInventoryNet.Apply*）。
-- ============================================================================

ZSInventoryNet = ZSInventoryNet or {}

-- 同步单条物品计数（推送当前绝对值，与旧实现的增量表现一致）
function ZSInventoryNet.PushItem(pl, item)
	net.Start(NET_MSG.INVENTORYITEM)
		net.WriteString(item)
		net.WriteUInt(ZSInventory.GetCount(pl, item), 8)
	net.Send(pl)
end

-- 同步库存清空
function ZSInventoryNet.PushWipe(pl)
	net.Start(NET_MSG.WIPEINVENTORY)
	net.Send(pl)
end

-- 赠送通知（给予其他玩家物品时的接收提示）
function ZSInventoryNet.PushGift(plyr, item, giver)
	net.Start(NET_MSG.INVGIVEN)
		net.WriteString(item)
		net.WriteEntity(giver)
	net.Send(plyr)
end
