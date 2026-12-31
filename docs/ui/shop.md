# 商店与军械库

> **待同步提示**：本页尚未回填 2026-12-14 的积分商店 Worth 化改版、`WElements` 预览与弹药按量滑动条改动，最新契约先参考[开发记忆 2026-12-14](/memory/2026-12-14#pointsshop-ammo-slider-and-worth-blur)。

人类有两条购买路径，入口是同一个键（F2）：**开局 Worth**（预算内挑初始装备，只在波次开始前）和**军械库 / 点数商店**（波次中花点数或废料）。两个面板不是两套系统：物品信息查看器由 `parsenal.lua` 提供、`pworth.lua` 复用，物品目录都写在 `sh_options.lua`，购买最终都走服务端 concommand 校验。

## 入口

| 动作 | 代码路径 | 结果 |
| --- | --- | --- |
| 按 F2（`GM:ShowTeam`） | [`init.lua`][init_showteam] `pl:SendLua(...)` | 人类：`wave > 0` 开军械库，否则开 Worth；僵尸开变异商店 |
| Worth 结账 | `worthcheckout <id...>`（[`sv_concommands.lua`][concmd]） | 预算 / 技能 / 模式校验后发装备，标记 `CheckedOut` |
| Worth 随机 | `worthrandom` | `GM:GiveRandomEquipment` |
| 点数 / 废料购买 | `zs_pointsshopbuy <id> [scrap]` | 距离、库存、Tier、技能、货币校验后发货并扣费 |

Worth 只在 `PlayerCanCheckout` 为真时可用：服务端版本（[`init.lua`][init_checkout]）要求人类、存活、未结账、非开局预装、非 ZE、`wave < 2`；客户端版本（[`cl_init.lua`][cl_checkout]）只判 `wave <= 0`，用于决定按 F2 打开哪个面板。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 开局购物 | [`vgui/pworth.lua`][pworth] | 左购物车 / 中分类网格 / 右详情；`MakepWorth()` 单例，`GM:OpenWorth()` 入口 |
| 军械库 | [`vgui/parsenal.lua`][parsenal] | 分类页签、物品卡片、详情查看器、属性条、快速购买开关 |
| 共享查看器 | `parsenal.lua` 的 `GM:CreateItemInfoViewer` / `SupplyItemViewerDetail` | 两个面板共用，改它会同时影响两边 |
| 物品目录 | [`sh_options.lua`][options] | `GM:AddStartingItem` / `GM:AddPointShopItem` / `GM:AddDeployableInfo` |
| 购买校验 | [`sv_concommands.lua`][concmd] | `worthcheckout` / `zs_pointsshopbuy` / `worthrandom` 的服务端实现 |
| 库存 | `gamemode/inventory/` | 有 `ZSInventoryItemData` 的物品走 `AddInventoryItem`，其余直接 `Give` |
| 库存上限 | `itemstocks` 模块 | `GM:HasItemStocks(id)` / 购买后扣库存 |
| 网络 | [`net_messages.lua`][netmsg] | 只用于 `EXTRASTARTINGWORTH` 等提示，**购买本身不是 net 消息** |

## 数据流

```mermaid
flowchart LR
  A["F2 / ShowTeam"] --> B["服务端 SendLua"]
  B --> C{"wave > 0 ?"}
  C -->|"否"| D["MakepWorth"]
  C -->|"是"| E["OpenArsenalMenu"]
  D -->|"worthcheckout"| F["sv_concommands"]
  E -->|"zs_pointsshopbuy"| F
  F --> G["价格/技能/Tier/库存校验"]
  G --> H["Callback 或 Give / AddInventoryItem"]
  H --> I["扣点数或废料"]
  H --> J["ZSInventoryNet.PushItem → 面板刷新"]
```

- **结账是 concommand，不是 `net`**。面板用 `RunConsoleCommand` 发起；服务端把整张购物车重新算一遍价，不信任客户端金额。
- 购买成功后：有 `Callback` 的走回调；库存物品走 `AddInventoryItem`（小饰品已拥有时生成 `prop_invitem` 掉落）；武器已拥有且 `AmmoIfHas` 只补弹药，否则生成 `prop_weapon` 或直接 `Give`。
- 点数价会乘 `ArsenalDiscount`；废料价经 `GM:PointsToScrap` 向上取整。废料是弹药类型 `"scrap"`，不是点数。
- `EmptyWhenPurchased` 的武器在购买后会扣掉超出弹匣的备弹，避免「买枪即满弹」。

## 注册与加载

- 两个面板都在 `vgui/`，由 `loader.LoadDir("vgui")` 自动下发；主窗口没有 `vgui.Register`，`MakepWorth()` / `GM:OpenArsenalMenu()` 直接创建。
- 子控件有注册：`ItemAmountCounter`、`ZSWorthButton`（pworth）、`ZSItemStatBar`（parsenal），见[文件地图](/reference/filemap)。
- 物品目录在 `sh_options.lua` 加载期构建，`FindStartingItem` / `FindItem` 按签名查表；新增物品只改这份目录。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 开局预算 | `GAMEMODE.StartingWorth`；技能加成走 `ExtraStartingWorth` |
| 物品价格 / 分类 / 解锁波次 | `GM:AddStartingItem` / `GM:AddPointShopItem` 的参数（`price`、`category`、`Tier`） |
| 是否允许购买 | `PlayerCanCheckout` / `PlayerCanPurchase`，以及 `NearArsenalCrate` / `NearRemantler` 距离判定 |
| 废料兑换率 | `GM:PointsToScrap`（[`sh_weaponquality.lua`][quality]） |
| 商店折扣 | `pl.ArsenalDiscount` |
| 面板布局 | 文件头的「区域地图」；`pworth` 三栏比例、`parsenal` 网格列数 |

## 坑

1. **购买校验必须在服务端**。客户端价格只是显示；`worthcheckout` 会把整张清单重算，任何客户端改价都无效。
2. **两条货币**。Worth 用开局预算（不扣点数），军械库用 `GetPoints()` 或 `scrap` 弹药；别把 `StartingWorth` 当玩家余额。
3. **查看器只有一份**。`pworth` 右侧详情调用的是 `parsenal.lua` 的函数，改查看器要两个面板一起回归。
4. **距离门槛**。点数购买要求靠近军火箱（`NearArsenalCrate`），废料购买要求靠近重构台（`NearRemantler`），否则直接报错返回。
5. **`CheckedOut` 按 SteamID64 记录**，每回合重置；测试时别复用同一局的玩家状态判断「能不能再结账」。
6. **物品标志会叠加**：`SkillRequirement`、`NoClassicMode`、`NoZombieEscape`、`Tier`、库存上限各自独立校验，新增物品时漏一个就会出现「能买但不该买」。

[init_showteam]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua#L860
[init_checkout]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua#L3458
[cl_checkout]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_init.lua#L2684
[pworth]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pworth.lua
[parsenal]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/parsenal.lua
[options]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_options.lua#L159
[concmd]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_concommands.lua#L401
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[quality]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_weaponquality.lua#L686
