# 倒地与救援（PvE）

这是 PvE 分支和原版 PvP 最大的行为差异：**僵尸攻击致死不再立刻变僵尸**，而是进入倒地（虚血 + 等救援）。规则和状态迁移已经收进 `sh_downed.lua` / `sv_downed.lua` 两个 module，`init.lua` 里只剩薄委托——外部调用点看到的方法名没变，但实现不在那了。

## 入口与状态机

| 触发 | 代码位置 | 结果 |
| --- | --- | --- |
| 僵尸攻击致死 | `GM:DoPlayerDeath` 的 `zombiekilled` 分支 | `self:EnterZSDowned(pl, attacker)`，武器**不掉** |
| 环境 / 自爆致死 | 同一函数的 `else` 分支 | `DropAll()` + `ZSDowned.ChangeToZombieDelayed`，不倒地 |
| 队友按住 E | `GM:StartRescueDowned` → `ZSDowned.RescueThink` | 读条 2.5s 后 `Revive(pl, rescuer)` |
| 自救（R 键 / `!selfrevive`） | `ZSDowned.SelfRevive` | 扣一次 `pl.ZSSelfRevives`，`Revive(pl, pl)` |
| 波间无人救 | `GM:AutoReviveDowned`（波次结束时调用） | `Revive(pl, nil)`，不回血、不提示 |
| 虚血归零 / 次数耗尽 | `ZSDowned.TrueDeath` | 转僵尸，清空 `ZSDownedWeapons` |

```mermaid
stateDiagram-v2
  [*] --> Human
  Human --> Downed: 僵尸致死 Enter()
  Human --> Zombie: 环境致死 / 超限 TrueDeath()
  Downed --> Downed: 虚血按 zs_downdrain 衰减
  Downed --> Human: 队友 E / 自救 / 波间 AutoRevive
  Downed --> Zombie: 虚血归零 TrueDeath()
```

倒地次数记在 `pl.ZSDownedCount`：每次倒地 +1，超过 `ZSDowned.Limit` 直接真死。虚血上限按次数查 `ZSDowned.Defaults.HealthRatios`（50% / 35% / 20%，超出查最后一项）。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 参数与读接口 | [`sh_downed.lua`][sh_downed] | `ZSDowned.Defaults` 是参数唯一真相源；`zs_down*` ConVar 在此登记；纯解析 + 客户端读接口 |
| 状态迁移 | [`sv_downed.lua`][sv_downed] | `Enter` / `TrueDeath` / `Revive` / `SelfRevive` / `AutoRevive` / 每帧 `PlayerThink` |
| 薄委托 | [`init.lua`][init] `GM:EnterZSDowned` 等 | 保留旧接口，内部转调 module；`DoPlayerDeath` 与波次结束是触发点 |
| DT 同步 adapter | [`status_zsdowned/`][downed_entity] | 只存 DT：float0 虚血、float1 上限、float2 读条、int0 次数、entity0 救援者 |
| 客户端 HUD | [`cl_init.lua`][cl_init] `GM:ZSDownedHUD` / `DrawDownedMarkers` | 虚血条、救援读条、队友标记；数据只经 `ZSDowned.Get*` |
| 网络 | [`net_messages.lua`][netmsg] | `zs_zsdowned`、`zs_zstruedeath`、`zs_zsrescue` |
| 自救道具 | [`sh_options.lua`][options] `AddPointShopItem("selfrevive")` | 购买 +1 次 `ZSSelfRevives` |

## 数据流

```mermaid
flowchart LR
  A["DoPlayerDeath（僵尸致死）"] --> B["ZSDowned.Enter"]
  B --> C["GiveStatus('zsdowned')"]
  B --> D["SaveWeapons"]
  B --> E["NET_MSG.ZSDOWNED 广播"]
  E --> F["cl_init net.Receive → ClientApplyDowned"]
  C --> G["DT 同步：虚血/次数/救援者/进度"]
  G --> H["HUD 与队友标记（每帧读 ZSDowned.Get*）"]
  I["队友 E"] --> J["StartRescue → RescueThink"]
  J --> K["Revive"]
  K --> L["RemoveStatus → 原地重生 → RestoreWeapons"]
```

- 客户端**不直接读 DT 槽位**：统一走 `ZSDowned.GetHealth/GetHealthMax/GetDownCount/GetRescuer/GetRescueProgress/GetDownedPos`。
- 服务端每帧由 `GM:ThinkPlayersFrame` 调 `ZSDowned.PlayerThink(pl)`，它内部再分发读条、虚血衰减与 DT 同步；主循环不再自己算。
- 复活只有 `ZSDowned.Revive` 一个入口，`rescuer` 的取值决定表现：`nil` 波间、`pl` 自救、他人队友救援。

## 注册与加载

- `sh_downed.lua` / `sv_downed.lua` 放在 `gamemode/` 顶层，由 `loader.LoadDir(".")` 按 realm 自动装载，**不需要**写进 `init.lua` 的手工清单。
- `status_zsdowned` 由引擎按实体目录加载；`shared.lua` 里有 `AddCSLuaFile`。
- HUD 函数挂在 `GM` 上，由 `cl_init.lua` 的绘制入口调用；网络收包也在 `cl_init.lua`。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 倒地上限 / 虚血流失 / 救援时长 / 救援距离 | `ZSDowned.Defaults`（ConVar 默认值从它推导，别在别处写数字） |
| 每次倒地的虚血比例 | `ZSDowned.Defaults.HealthRatios` |
| 队友标记是否穿墙 | 客户端 ConVar `zs_downmarker`（0 隐藏 / 1 可见 / 2 穿墙） |
| HUD 文案与虚血条样式 | `cl_init.lua` 的 `GM:ZSDownedHUD` |
| 自救次数来源 | `sh_options.lua` 的 `selfrevive` 道具 |

## 坑

1. **参数只在 `Defaults`**。ConVar 默认值、调用方兜底、状态实体三处以前各写一份且互相不一致；现在任何一处写死数字都会重新引入漂移。
2. **`status_zsdowned` 只是同步 adapter**。不要往它身上挂规则字段；要加状态就加 DT 槽并在 `shared.lua` 补访问器（槽位是硬编码的，先查冲突）。
3. **别和僵尸的 `status_revive` / `status_knockdown` 混**。前者是僵尸断腿复活，后者是击倒动画，都不是人类倒地。
4. **倒地时武器留在身上**。`DoPlayerDeath` 对僵尸致死不 `DropAll`，`SaveWeapons` / `RestoreWeapons` 负责显示与恢复；真死时才清 `ZSDownedWeapons`。
5. **HUD 文案是硬编码中文**，没有走 `translate`。要支持多语言得先给这些字符串补键（见[翻译与文案](/ui/translate)）。
6. **延迟回调里没有全局 `GM`**。module 内部用 `GAMEMODE` 或加载期捕获的 `gm`，新增回调照此办理。

[sh_downed]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_downed.lua
[sv_downed]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_downed.lua
[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua#L4418
[downed_entity]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/entities/status_zsdowned
[cl_init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_init.lua#L1059
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua#L136
[options]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_options.lua#L932
