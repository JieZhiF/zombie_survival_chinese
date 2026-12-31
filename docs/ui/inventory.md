# 背包界面（ALT 双栏面板）

按住 ALT 打开的人类菜单。**面板只是一个壳**：状态在 `gamemode/inventory/`，网络在 `sv_net.lua` / `cl_net.lua`，弹药横栏是另一个注册面板，文案在 `languages/`。改之前先认清这四层。

## 入口与开关

| 动作 | 位置 | 说明 |
| --- | --- | --- |
| 按下 `GAMEMODE.MenuKey`（ALT） | `GM:HumanMenu`（`cl_init.lua`） | 锁定近战目标后调用 `self:OpenInventoryPanel()` |
| 打开/复用单例 | [`GM:OpenInventoryPanel`][pinv_open] | 没有就 `vgui.Create("ZSInventoryPanel")`，存 `GAMEMODE.InventoryPanel` |
| 首次布局修正 | `timer.Simple(0)`（同一函数） | 鼠标居中 + 再 `RefreshAll()` 一次；首帧宽度为 0 会把变体/动作按钮算小 |
| 关闭 | `PANEL:Think` | `MenuKey` 松开后 0.1s 防抖隐藏，同时清掉附近人类菜单和合成菜单 |
| 定时刷新 | `PANEL:Think` | 0.25s 对比手持与库存签名重建左栏；0.5s 轮询拆解台距离 |

打开时 `SetKeyboardInputEnabled(false)`，所以按住 ALT 仍能移动；`MakePopup()` 只负责鼠标。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 面板 | [`vgui/pinventory.lua`][pinv] | `ZSInventoryPanel`、打开入口、区域索引、毛玻璃 |
| 弹药横栏 | [`vgui/dammobar.lua`][dammobar] | `ZSAmmoBar`，`Dock Bottom` 挂到主面板 |
| 数据与注册表 | [`inventory/shared/sh_inventory.lua`][sh_inv] | `INVCAT_*`、`ZSInventory` 计数接口、配方与饰品 |
| 客户端状态 | [`inventory/client/cl_inventory.lua`][cl_inv] | 客户端类别常量、面板构建/点击 glue，不自持计数 |
| 客户端网络 | [`inventory/client/cl_net.lua`][cl_net] | **库存同步唯一收包点**：`ApplyItem` / `ApplyWipe` / `ApplyGift` |
| 服务端状态 | [`inventory/server/sv_inventory.lua`][sv_inv] | `meta:AddInventoryItem` 等、合成请求处理 |
| 服务端网络 | [`inventory/server/sv_net.lua`][sv_net] | **唯一发包点**：`PushItem` / `PushWipe` / `PushGift` |
| 组件与初始饰品 | [`inventory/server/sv_components.lua`][sv_comp] | 世界物品转化配、`GM.StarterTrinkets` |
| 消息常量 | [`net_messages.lua`][netmsg] | `zs_inventoryitem`、`zs_wipeinventory`、`zs_trycraft`、`zs_invgiven` |
| 文案 | [`languages/chinese_simple.lua`][lang_cn]、[`english.lua`][lang_en] | `pinv_*` 键，两份都要加 |
| 装载 | `cl_init.lua` + `init.lua` | `AddCSLuaFile` + `include`；`inventory/` 由 `include_library` 装载 |

## 数据流

```mermaid
flowchart LR
  A["meta:AddInventoryItem"] --> B["ZSInventory.Add"]
  B --> C["ZSInventoryNet.PushItem"]
  C -->|"NET_MSG.INVENTORYITEM"| D["cl_net: ApplyItem"]
  D --> E["客户端 ZSInventory 镜像"]
  E --> F["面板签名变化，重建左栏"]
  G["面板：合成"] -->|"NET_MSG.TRYCRAFT"| H["sv_inventory: TryAssembleItem"]
  H --> A
```

- 同步的是**绝对值**，不是增量：`PushItem` 里读 `ZSInventory.GetCount` 再发。
- 清空走 `PushWipe`（`zs_wipeinventory`），赠送提示走 `PushGift`（`zs_invgiven`）。
- 面板自己**不保存**任何物品数量；它读 `ZSInventory` 客户端镜像，镜像只由 `cl_net` 写。
- 重铸/升级完成会回 `NET_MSG.REMANTLECONF`，面板收到后刷新右栏并重建左栏。

## 面板内部

文件开头有一份「区域 / 位置 / 作用 / 常改」索引，改布局时同步更新。区域划分：

| 区域 | 主函数 | 常改 |
| --- | --- | --- |
| 根面板与字体 | `PANEL:Init` / `PerformLayout` / `EnsurePinvFonts` | 宽高比例、配色、字号 |
| 顶部标题行 | `BuildColumns` | 标题字号、按钮宽度 |
| 左栏列表 | `BuildInventoryList` / `AddItemRow` | 折叠头高度、行高、图标尺寸、反白配色 |
| 右栏物品信息 | `BuildItemInfo` / `UpdateItemInfo` | 展示行高度、页签宽度 |
| 变体行 | `RebuildVariantRow` | 按钮宽度策略、灰置条件 |
| 升级块 | `BuildUpgradeBlock` | 分段数、亮暗色、满品质文案 |
| 动作/拆解行 | `RebuildActionRow` | 按钮顺序、切段宽度、返还取法 |
| 弹药横栏 | `BuildAmmoBar` | 挂载边距 |
| 开关行 | `BuildSwitchRow` | 复选框顺序、ConVar、按钮宽度 |

关键常量在文件前部：`PANEL_WIDTH_RATIO = 0.48`、`PANEL_HEIGHT_RATIO = 0.80`、`LEFT_COLUMN_RATIO = 0.48`、`COLUMN_GAP = 20`，以及一组行高（`HEADER_TALL`、`LIST_ROW_TALL` 等）。全部经 `BetterScreenScale()` 换算。

毛玻璃是文件尾部的 `PreDrawHUD` hook（3D 场景之后、HUD 与 VGUI 之前）：每帧将屏幕下采样进 1/4 分辨率 `blurRT`（`RT_SIZE_HDR`）再做双 pass 高斯模糊，`Paint` 里只采样。面板不可见时 hook 直接 return。

## 改文案

所有 `pinv_*` 键都要在中文和英文两份语言文件里各加一条：

```lua
-- languages/chinese_simple.lua
LANGUAGE.pinv_craft = "合成"

-- languages/english.lua
LANGUAGE.pinv_craft = "Craft"
```

现有键在 `pinventory.lua` 文件尾部的「翻译键清单」里，包括 `pinv_title`、`pinv_iteminfo`、`pinv_cat_*`、`pinv_variants`、`pinv_stats`、`pinv_upgrade`、`pinv_drop`、`pinv_dismantle`、`pinv_craft` 等。

## 坑

1. **改了数据不推网络，UI 不会变**。所有增减都必须经过 `ZSInventoryNet`；不要在面板里直接改镜像。
2. **不要新增库存同步的收包逻辑**。库存同步只经 `cl_net.lua`；面板自己只收 `NET_MSG.REMANTLECONF` 这类纯 UI 回包（刷新右栏）。新消息请加到 `cl_net.lua`，面板监听结果。
3. **不要重复 `vgui.Create("ZSInventoryPanel")`**。单例入口是 `GM:OpenInventoryPanel()`，直接创建会出现两份鼠标抢占。
4. **首帧宽度是 0**。任何依赖面板宽高的尺寸计算，都要放到 `PerformLayout` 或 `timer.Simple(0)` 之后。
5. **区域索引会过期**。移动了区域就更新文件头，否则下一个人按索引找函数会找错。
6. **1080p 与 1440p 都看一遍**。比例常量是按 2560×1440 靶子图实测的，`BetterScreenScale` 兜底但按钮文字可能溢出。

## 改完检查

- [ ] `luajit -bl gamemodes/zombiesurvival/gamemode/vgui/pinventory.lua >/dev/null` 通过
- [ ] 中英两份 `pinv_*` 都加了
- [ ] ALT 按住能移动，松开正常关闭
- [ ] 增删物品、合成、拆解、给予后界面立即更新
- [ ] 控制台无 `attempt to index` / `bad argument` 报错
- [ ] 1080p 和 1440p 各开一次

[pinv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pinventory.lua
[pinv_open]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pinventory.lua#L1986
[dammobar]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/dammobar.lua
[sh_inv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/shared/sh_inventory.lua
[cl_inv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/client/cl_inventory.lua
[cl_net]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/client/cl_net.lua
[sv_inv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/server/sv_inventory.lua
[sv_net]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/server/sv_net.lua
[sv_comp]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/server/sv_components.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[lang_cn]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/languages/chinese_simple.lua
[lang_en]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/languages/english.lua
