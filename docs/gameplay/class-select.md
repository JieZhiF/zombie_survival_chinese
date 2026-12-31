# 职业选择界面（僵尸 F3）

僵尸按 F3 打开的职业面板。它由**纯客户端 VGUI + 服务端职业注册表 + 两条网络消息 + 一个 `DeathClass` 字段**拼起来；面板本身不保存任何职业状态。

## 入口与开关

| 动作 | 位置 | 说明 |
| --- | --- | --- |
| 按 F3（`ShowSpare1`） | `GM:ShowSpare1`（`init.lua`） | 僵尸走 `SendLua("GAMEMODE:OpenClassSelect()")`；人类走 `ToggleSkillWeb()` |
| 打开窗口 | `GM:OpenClassSelect()`（`vgui/pclassselect.lua`） | 每次先 `Remove()` 旧窗口再 `vgui.Create("ClassSelect")`，淡入 + 菜单音效 |
| 动态生成模式 | `ShouldUseAlternateDynamicSpawn()` | 该模式下禁止手动换职业，只弹提示 |
| 关闭 | 面板右上角 / 选完职业 | 选完立即 `Window:Remove()` |

职业选择不是单例：每次打开都会重建窗口，所以不要在别处缓存 `ClassSelect` 实例。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 入口与服务端校验 | [`init.lua`][init] | `ShowSpare1` 打开；`NET_MSG.CHANGECLASS` 接收、校验、写 `DeathClass` |
| 面板 | [`vgui/pclassselect.lua`][pclass] | 主窗 + `ClassSelectTab` / `ClassButton` / `ClassDetailPanel` / `ZombieClassPreview` |
| 职业注册表 | [`sh_zombieclasses.lua`][classes] | `GAMEMODE.ZombieClasses`、`IsClassUnlocked`、`GetBestAvailableZombieClass` |
| 职业定义 | `zombieclasses/*.lua` | 每个职业的 `Name`、`Health`、`Speed`、`SWEP`、`Wave`、`Boss` 等 |
| 武器数值 | `entities/weapons/weapon_zs_*.lua` | 详情面板的近战伤害/距离/判定来自 `CLASS.SWEP` 指向的 SWEP |
| 解锁同步 | [`cl_net.lua`][cl_net] | `CLASSUNLOCKSTATE` 改 `Locked/Unlocked`，`CLASSUNLOCK` 弹解锁通知 |
| 迷你 BOSS 商店 | [`sh_zombieshop.lua`][zshop] | `Mutations` 里的 `MiniBossClass`、`Price`、`Signature` |
| 文案 | `languages/` | `zombieselect_*`、`class_*`、`boss_class_select` |

## 点一张卡片之后

```mermaid
flowchart TD
  C["点击职业卡片"] --> K{"哪种类型"}
  K -->|"普通职业"| N["NET_MSG.CHANGECLASS"]
  N --> V["服务端校验：队伍/模式/解锁/禁用"]
  V --> D["DeathClass = 职业索引，下次重生生效"]
  K -->|"BOSS"| B["写 convar zs_bossclass"]
  K -->|"迷你 BOSS"| M["代币足够则 zs_mutationshop_click 购买"]
```

- **普通职业**：客户端发 `CHANGECLASS`（职业名 + 是否立即自杀），服务端先过 `GetBestAvailableZombieClass()` 归并到最高可用版本，再检查队伍、复活状态、经典/婴儿/僵尸逃跑模式、是否解锁、是否 `Disabled`、是否 `Boss`/`Hidden`。通过后只写 `sender.DeathClass`，**下次重生才变**；只有 `suicide` 为真且波次剩余时间足够时才立即 `Kill()`。
- **BOSS**：不立刻生效。客户端只写 `zs_bossclass` 这个客户端 convar，服务器在玩家被选中当 Boss 时用 `GetInfo("zs_bossclass")` 读取；空值或 `[RANDOM]` 回落到 `Red Marrow`，婴儿模式强制 `Giga Gore Child`，匹配不到再用第一个 Boss。
- **迷你 BOSS**：走僵尸商店的购买指令 `zs_mutationshop_click <Signature>`，代币不足只提示，不发职业消息。

## 分类与解锁

- 分类标签由 `CLASS_TABS` 定义，**当前是 4 类**：普通职业、迷你 BOSS、BOSS、超级 BOSS。加减分类要同步补 `zombieselect_*` 翻译键，并把 `ActiveCategory` 的默认值指向一个存在的分类。
- 只有「普通职业」分类会额外过滤 `Hidden` 和 `ObjectiveMap`；其他分类只按 `Boss/MiniBoss/SuperBoss` 字段分桶。
- 卡片会先按 `GetBestAvailableZombieClass(i)` 归并到最高可用版本，并去重；未解锁的 `BetterVersionOf` 不显示。
- 解锁判定在 `GM:IsClassUnlocked`：`Boss` 恒解锁；`Unlocked` 字段；`Wave` 波次；或开启印记系统后按腐蚀比例。
- 解锁状态由服务端 `CLASSUNLOCKSTATE` 逐条推送，客户端直接改对应职业表的 `Locked/Unlocked`，卡片状态行实时变。

## 详情面板

右侧 `ClassDetailPanel` 的属性条按全职业最大值归一化（`ComputeClassStatMaxes()`），包括生命、速度、点数、近战伤害、攻击距离、攻击判定。数值来自职业表与 `weapons.Get(CLASS.SWEP)`，所以**改武器会影响面板显示**。

- 3D 预览由 `zs_pclass_3d` 控制，默认 `0`，显示 2D 击杀图标。
- `zs_pclassdebug 1` 输出卡片/模型诊断。
- 面板顶部显示代币余额，迷你 BOSS 卡片用它判断买不买得起。

## 常改点

| 想改 | 改哪 |
| --- | --- |
| 分类标签 | `CLASS_TABS`（Key 要对应翻译键） |
| 卡片尺寸/每行数量 | `BuildClassGrid()` 里的 `cardw`、`cardh`、每行 5 张的除数 |
| 卡片状态颜色/文字 | `ClassButton:Paint()` 与状态行 |
| 详情属性行 | `ClassDetailPanel` 的 `StatRows` 构建段 |
| 3D 预览默认值 | `zs_pclass_3d` 的 `CreateClientConVar` 默认值 |
| 新增职业 | `zombieclasses/` 加定义 + 对应 SWEP + 两语言文案 |

## 坑

1. **分类数量不是写死的**，完全由 `CLASS_TABS` 决定；改分类后检查 `ActiveCategory` 默认值和翻译键，否则标签会显示键名。
2. **BOSS 选择不是网络消息**，是客户端 convar；服务器用 `GetInfo` 读。改这条链路时两端都要改。
3. **换职业不会立刻换身体**。写的是 `DeathClass`，死亡重生才应用；只有带 `suicide` 且波次允许时才立即死。
4. **Hidden 职业只影响普通分类**。别在迷你 BOSS/BOSS 分类里假设它会被隐藏。
5. **未解锁的 `BetterVersion` 不显示**，但基础版本可能显示——排查「职业不见了」时先看 `GetBestAvailableZombieClass` 的归并结果。
6. **新增职业不补 SWEP 或翻译**，卡片会空白或属性条为 0，且 `translate.Get` 直接暴露键名。

## 改完检查

- [ ] `luajit -bl gamemodes/zombiesurvival/gamemode/vgui/pclassselect.lua >/dev/null` 通过
- [ ] 普通职业点选后，下一次死亡重生确实变成该职业
- [ ] BOSS 选择后，被选中当 Boss 时确实是该职业
- [ ] 解锁一个职业后卡片从灰变亮（不用重开面板）
- [ ] 中英翻译都补了
- [ ] 1080p / 1440p 各看一次卡片和详情

[pclass]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pclassselect.lua
[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua
[classes]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_zombieclasses.lua
[cl_net]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_net.lua
[zshop]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_zombieshop.lua
