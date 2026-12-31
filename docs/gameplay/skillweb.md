# 技能树（人类 F3 / 主菜单）

人类按 F3 打开的 3D 技能网。**节点是 3D 悬空球，不是 VGUI 面板**；技能定义散在 7 个文件里，规则在 `sh_skillweb.lua`，收发包在 `sv_skillweb.lua` / `cl_skillweb.lua`，存档在 `vault/`。

## 入口

| 动作 | 位置 | 说明 |
| --- | --- | --- |
| 按 F3（`ShowSpare1`） | `GM:ShowSpare1`（`init.lua`） | 人类 → `SendLua("GAMEMODE:ToggleSkillWeb()")`；僵尸 F3 是职业选择 |
| 主菜单按钮 | `vgui/pmainmenu.lua` | 同一句 `GAMEMODE:ToggleSkillWeb()` |
| 开关 | `GM:ToggleSkillWeb()`（`cl_skillweb.lua`） | 已开就 `Remove()` 并清空 `GAMEMODE.SkillWeb`，否则 `vgui.Create("ZSSkillWeb")` |

面板注册名是 `ZSSkillWeb`，单例存在 `GAMEMODE.SkillWeb`。它没有父面板，直接铺满屏幕。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 加载入口 | [`skillweb/registry.lua`][registry] | 按固定顺序 include 下面 10 个文件，**不要在这里加技能** |
| 注册 API | [`skillweb/registry_core.lua`][core] | `GM.Skills`、`GM:AddSkill` / `AddSkillModifier` / `AddSkillFunction`、`TREE_*` 常量 |
| ID 常量 | [`skillweb/registry_consts.lua`][consts] | `SKILL_*`、`SKILLMOD_*`，新增技能先在这里拿号 |
| 修饰符处理 | [`skillweb/registry_mods.lua`][mods] | 每个 `SKILLMOD_*` 对应的实际加成函数 |
| 六棵树 | `skillweb/skillweb_{health,speed,support,building,gun,melee}.lua` | 技能定义：名称、描述、坐标、连接、树归属 |
| 自定义树 | `skillweb/skillweb_custom.lua` | 汉化版追加技能，仍挂在六棵树里 |
| 共享规则 | [`skillweb/sh_skillweb.lua`][sh] | 经验/等级公式、`SkillCanUnlock`、`ApplySkills`、技能点计算 |
| 服务端 | [`skillweb/sv_skillweb.lua`][sv] | 解锁/重置/转生、DT 同步、通知、位图序列化 |
| 客户端 | [`skillweb/cl_skillweb.lua`][cl] | 3D 节点渲染、点击解锁/切换、XP 条 HUD、收包 |
| 消息常量 | [`net_messages.lua`][netmsg] | `SKILLS_*` 共 13 条（解锁、激活、重置、转生、通知…） |
| 存档 | [`vault/server.lua`][vault] | `zombiesurvival_vault` 存 XP、已解锁、期望激活、重置冷却 |
| 文案 | `languages/` | `Skill_*`、`Skill_ui_*`、等级/技能点提示 |

六棵树由 `TREE_HEALTHTREE` 到 `TREE_GUNTREE` 编号；节点坐标 `x/y` 在 `AddSkill` 里给出，客户端按 `x*20, y*20` 摆到 3D 场景。

## 数据流

```mermaid
flowchart LR
  K["击杀获得点数"] --> X["AddZSXP"]
  X --> L["等级 = floor(1 + 0.2673*sqrt(xp))"]
  L --> P["技能点总数 = 等级 + 转生等级"]
  P --> U["点击未解锁节点"]
  U -->|"SKILL_IS_UNLOCKED"| V{"剩余 SP ≥ 1 且有相邻已解锁"}
  V -->|"通过"| S["SetSkillUnlocked + SetSkillDesired"]
  V -->|"不通过"| R["提示条件不足"]
  S --> A["ApplySkills 立即生效"]
  T["点击已解锁节点"] -->|"SKILL_IS_DESIRED"| S
```

- **经验**：人类击杀结算把点数转成 XP（`AddZSXP`），等级 `floor(1 + 0.2673 * sqrt(xp))`，上限 60 级，`XPForLevel(level) = 14 * (level-1)²`。
- **技能点**：`总数 = 等级 + 转生等级`，`已用 = 已解锁技能数`，`剩余 = 总数 - 已用`。解锁一个技能永久花 1 点，停用不退还。
- **解锁条件**：`SkillCanUnlock` 要求「有 `SKILL_NONE` 根标记」或「任意一个相连技能已解锁」，另外可选的 `RemortLevel` 要求；服务端还要求剩余 SP ≥ 1 且技能未 `Disabled`。
- **解锁 ≠ 激活**：解锁只占点；是否生效看「期望激活」（desired），重生时 `ApplySkills` 应用，切换时立即重算。
- **重置**：等级 ≥ 10 且不在冷却（3600 秒）时清空所有技能，SP 全部退回。
- **转生**：等级达到 60 后 `SkillsRemort()`：转生等级 +1、XP 归零、技能清空，技能点总数因此 +1。
- **版本变更**：`GM.SkillTreeVersion` 提高后，老存档加载时会 `SkillsReset()` 并标记 `SkillsRefunded`，下次进服提示「技能树已变更，点数已退还」。

## 界面

- `ZSSkillWeb:Init()` 为每个非饰品技能 `ClientsideModel("models/dav0r/hoverball.mdl")`，按 `x*20, y*20` 摆位；六棵树用 `offsets` 表在 3D 空间里错开。
- 相机在 `Vector(15000, 0, 0)`，FOV 6，靠缩放看整棵树；禁用技能节点缩到 `0.44`，正常 `0.57`。
- 点击行为：未解锁 → 解锁（绿字提示）；已解锁 → 激活/停用；`Disabled` 占位节点不可点。
- 面板里有快速统计、配装保存/加载（存客户端 `data`）、重置与转生按钮。
- 屏幕底部 XP 条是独立面板 `ZSExperienceHUD`，在 `cl_init.lua` 创建并 `ParentToHUD()`；剩余 SP > 0 时数字闪烁。

## 加一个技能

1. `registry_consts.lua` 里加 ID（不要复用旧号，见下面的坑）。
2. 对应的 `skillweb_*.lua` 里调用 `GM:AddSkill(id, translate.Get("Skill_X"), 描述, x, y, {相连技能}, TREE_*)`。
3. `languages/chinese_simple.lua` 与 `english.lua` 各补 `Skill_X`、`Skill_X_Good`、`Skill_X_Bad`。
4. 数值效果：`GM:AddSkillModifier(id, SKILLMOD_*, 数值)`；如果修饰符是新的，还要在 `registry_mods.lua` 注册处理函数。
5. 重进游戏验证：能解锁、能激活、重生后效果在。

连接是双向的：`GM:FixSkillConnections()` 会在启动时把单向连接补成双向，所以只写一边也能通。

## 坑

1. **`registry.lua` 只是加载器**。往里面写 `AddSkill` 会在固定链加载后被覆盖或顺序错乱，技能一律写树文件。
2. **拆分链顺序固定**：常量与 API → 修饰符 → 各树。树文件顶部用 `local GM = GM or GAMEMODE` 捕获，因为 `GM` 在延迟上下文是 `nil`（见仓库 `SPEC.md` §2.4）。
3. **位图按 `pairs(GM.Skills)` 顺序写**。`WriteSkillBits` 逐个技能写一个 bool，两端必须加载完全相同的技能集合；只改服务端或只改客户端会导致解锁状态错位。
4. **只解锁不激活等于没效果**。`SKILL_IS_UNLOCKED` 带一个 `activate` 标志，客户端点节点时是 `true`；走其他入口时别漏。
5. **改树结构要提 `SkillTreeVersion`**。否则老玩家带着旧解锁列表进来，可能指向已删除的技能。
6. **3D 坐标会重叠**。`x/y` 直接乘 20 当世界坐标，新节点离邻居太近会盖住；先在游戏里看位置再加。
7. **技能 ID 是 `UInt16`**（单技能消息）且参与位图，别超过 65535，也别删了又复用。

## 改完检查

- [ ] `luajit -bl gamemodes/zombiesurvival/gamemode/skillweb/<file>.lua >/dev/null` 通过
- [ ] 新技能在树上能看到、能解锁、能激活
- [ ] 重生后技能效果仍在（`ApplySkills` 生效）
- [ ] 重置后 SP 全部退回，冷却 1 小时
- [ ] 转生后等级归零、转生等级 +1
- [ ] 中英两份 `Skill_*` 都补了

[registry]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/registry.lua
[core]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/registry_core.lua
[consts]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/registry_consts.lua
[mods]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/registry_mods.lua
[sh]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/sh_skillweb.lua
[sv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/sv_skillweb.lua
[cl]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/cl_skillweb.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[vault]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vault/server.lua
