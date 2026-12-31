# 武器配件改造

靠近武器重组机（`prop_remantler`）按 `E` 打开重组界面后，切到 **「武器改造」** 标签页（`WeaponCustomize_Tab`），即可在 ARC9 风格 3D 视口内切换瞄具、枪口、握把、护木、枪托与战术配件，并同步生效与持久化。

## 入口与组成文件

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 宿主窗口 | [`gamemode/vgui/premantle.lua`][premantle] | 创建 `ZSWeaponCustomizePanel` 并挂载为「武器改造」标签页；升级换枪后回调 `RefreshTarget()` |
| 客户端 3D 面板 | [`gamemode/vgui/pweaponcustomize.lua`][p_wc] | ARC9 风格冷灰蓝工作台 3D 视口、矢量图标、悬浮槽位节点投影（`projectToPanel`）、底部配件栏 |
| 共享注册与纯逻辑 | [`gamemode/sh_weapon_customize.lua`][sh_wc] | `ZSWeaponCustomize`（挂载 `GM.WeaponCustomize`）：槽位配置、自动探测、序列化、校验与 `ApplyToWeapon` |
| 服务端鉴权与同步 | [`gamemode/sv_weapon_customize.lua`][sv_wc] | 接收 `NET_MSG.WEAPON_CUSTOMIZE`、近距校验、维护 `sender.ZSCustomizePresets`、`WeaponEquip` 回填（`init.lua` 显式 `include`） |
| 换枪状态延续 | [`gamemode/sh_weaponswap.lua`][swap] | `ZSWeaponSwap.Swap` 升级换枪时延续兼容的配件状态 |
| 网络常量 | [`gamemode/net_messages.lua`][netmsg] | `NET_MSG.WEAPON_CUSTOMIZE = "zs_weapon_customize"` |

## 数据流与双端持久化

```mermaid
flowchart LR
  A["玩家在 3D 面板选配件"] --> B["本地即时应用 ApplyToWeapon + 保存 cookie"]
  A --> C["net.Send(NET_MSG.WEAPON_CUSTOMIZE)"]
  C --> D["服务端校验存活人类 + NearRemantler 或 180u"]
  D --> E["ValidateChoice（或 __batch__ 逐项校验）"]
  E --> F["写 NWString('ZS_CustState') + ZSCustomizePresets"]
  F --> G["客户端同步挂件/倍率/音效/属性"]
  H["WeaponEquip / 换枪"] --> F
```

- **序列化格式**：`ZSWeaponCustomize.Serialize` 输出按槽位键排序的确定性串 `"slot1=opt1;slot2=opt2"`（剔除 `;`、`=` 防止注入）。
- **网络载荷**（客户端 → 服务端，固定三字段）：
  - `net.WriteBool(resetAll)`：`true` 时清空当前武器全部自定义状态。
  - `net.WriteString(slotId)`：普通槽位 ID，或 `"__batch__"`（批量恢复整串状态）。
  - `net.WriteString(optionId)`：选项 ID，或 `__batch__` 模式下的序列化串。
- **三层持久化**：
  1. 实体级：`wep.ZSCustomizeState` 与 `wep:SetNWString("ZS_CustState", serialized)`（`ZSWeaponSwap.Swap` 换枪延续）。
  2. 服务端玩家预设：`sender.ZSCustomizePresets[presetKey]`，在 `WeaponEquip`（`timer.Simple(0)`）且新武器 `ZS_CustState` 为空时自动回填。
  3. 客户端本地预设：`cookie.Set("zs_cust_preset_" .. key, serialized)`，经 `SaveClientPreset` / `LoadClientPreset` 读写。

## 槽位配置、属性与 3D 对齐

### 已手工配置武器（`CURATED_PROFILES`）

定义于 [`sh_weapon_customize.lua:279`][sh_wc]：

- `weapon_zs_m4`（含 `opt.stats` 属性乘数试用）、`weapon_zs_spm4`、`weapon_zs_zem4`
- `weapon_zs_htf_amt`、`weapon_zs_peashooter`、`weapon_zs_reaper`、`weapon_zs_stubber`、`weapon_zs_htf_sg15`、`weapon_zs_seditionist`

未列入 `CURATED_PROFILES` 的 SCK 武器会自动走 `AUTO_SLOT_PREFIX_RULES`（`sh_weapon_customize.lua:696`）按前缀探测，支持瞄具、枪口、战术、握把、枪托与弹匣前缀聚合。

### `ApplyToWeapon` 应用项

`ApplyToWeapon(wep, stateTbl)` 在双端执行以下变更，并**先缓存原厂快照 + 深拷实例表**以防污染类原型或重复切换累乘：

- **SCK 挂件**：更新 `VElements` / `WElements` 的 `active` 状态；客户端发生变更时重建 `ClientsideModel`。
- **枪口音效**：缓存 `_CustOrigPrimarySound`，复制 `wep.Primary`，按 `silenced` / `unsilencedSound` 切换开火音效。
- **瞄具与开镜**：缓存 `_CustOrigScoped`、`_CustOrigMagnification`、`_CustOrigIronPos`、`_CustOrigIronAng`，复制 `wep.IronSights`，切换后置 `wep._SightingCache = nil` 使 `sh_sighting` 立即生效；支持 `disableScoped = true` 关闭经典狙击遮罩。
- **属性乘数**（仅带 `opt.stats` 的选项生效）：缓存 `_CustOrigStats`，按原厂值重算 `Primary.Damage`（`damageMult`）、`Primary.Delay`（`delayMult`）、`ConeMin`（`coneMinMult`）、`ConeMax`（`coneMaxMult`）、`RecoilUp` / `RecoilSide`（`recoilMult`）、`AimDownSightsTime`（`adsTimeMult`）、`WalkSpeed`（`walkSpeedMult`）。

### 新武器接入步骤

1. 在 `sh_weapon_customize.lua` 的 `CURATED_PROFILES` 中以武器类名新增槽位数组（`id`、`nameKey`、`icon`、`anchorElem`、`options`），选项按需声明 `elements`、`default`、`silenced`、`magnification`、`ironPos`/`ironAng`、`disableScoped` 与 `stats`。
2. 在同文件 `ALIGN_HINTS`（`L1269`）补齐 3D 展示基准轴向（`axisElem` 或 `front`/`back`/`top`/`bottom`），确保第三人称枪模水平居中对齐。
3. 若新增文案键（`cust_slot_*` / `cust_opt_*` / `cust_desc_*`），同步补齐中英语言文件。
4. 运行纯逻辑单测：`luajit tools/gmod-test/pure/30_weapon_customize.lua`。

## 坑与注意事项

1. **`vgui/` 加载时序**：`loader.LoadDir("vgui")` 早于 `cl_util.lua`（`BetterScreenScale`）、`cl_font.lua`（`ZSFont`）和 `cl_init.lua` 手工清单中的 `DModelPanelEx`。`pweaponcustomize.lua` 严禁在顶层捕获上述全局或继承尚未注册的旧控件，必须在 `Init` / 运行时懒解析。
2. **子视口 3D 投影禁用 `Vector:ToScreen()`**：必须用显式 `aspect = w / math.max(h, 1)` 的 `cam.Start({ type = "3D", ... })` 配解析投影函数 `projectToPanel`，否则槽位节点会偏移至边缘。
3. **服务端近距容错**：`NearRemantler()` 在轻微地形/人物遮挡时可能失败；`canCustomizeAtRemantler` 额外放行距任意 `prop_remantler` `<= 180u`（`DistToSqr <= 32400`）的合法请求。
4. **`Primary` / `IronSights` 实例隔离**：绝不要直接改写 `wep.Primary` 或 `wep.IronSights` 共享类原型，改前必须确认 `_CustPrimaryCopied` / `_CustIronCopied`。
5. **跳过缺失材质的挂件**：如 M4 `tango` 瞄具已显式跳过依赖不存在 `!tfa_rtmaterial` 的子元素，接入新枪时注意过滤无效 RT 零件。

## 相关记忆与关联页

- [武器重组机模块化配件改造架构与双端持久化契约](/memory/2026-12-15#weapon-customize-contract)
- [子视口 3D 槽位精确投影与 SCK 第三人称枪械水平对齐](/memory/2026-12-15#subviewport-3d-proj-and-align)
- [`vgui/` 自动装载早于 `cl_util`、`cl_font` 与 legacy-wired 旧控件](/memory/2026-12-15#vgui-load-order-before-cl-util)
- 关联：[武器基础类](/gameplay/weapons)、[背包界面](/ui/inventory)

[premantle]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/premantle.lua
[p_wc]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pweaponcustomize.lua
[sh_wc]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_weapon_customize.lua
[sv_wc]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_weapon_customize.lua
[swap]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_weaponswap.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
