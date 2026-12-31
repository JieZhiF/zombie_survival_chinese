# 武器基础类（weapon_zs_base）

所有人类枪械都继承 `weapon_zs_base`。这个基类已经不是单个大文件：**开火/换弹顺序、瞄具倍率、狙击镜遮罩、挂件派生各自有 module**，基类文件只做 adapter。改枪之前先认清「行为声明」和「顺序实现」的边界——顺序不变量在 module 里，武器文件只声明数值与钩子。

## 入口

| 入口 | 位置 | 说明 |
| --- | --- | --- |
| 开火 | [`SWEP:PrimaryAttack`][shoot] | 先向 `ZSFirePipeline` 要一份 plan，再按阶段派发 |
| 换弹 | [`SWEP:Reload`][reload] | 同上，`PlanReload`；支持 `mock` 换弹（栓动/空仓反馈） |
| 每帧 | [`SWEP:Think`][think] | 基座链尾调用 `SWEP.PerFrame`，武器不再覆写整个 `Think` |
| 瞄准倍率 | [`SWEP:GetSighting`][sighting] | 唯一出口，返回 `{ mode, fovmult, zoom }` |

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 默认属性 | [`shared.lua`][shared] | 默认数值、SCK 容器、`autoinclude` 本目录模块 |
| 开火/换弹顺序 | [`sh_pipeline.lua`][pipeline] | 纯逻辑：`PlanFire` / `PlanReload` / 成本与射速解析 |
| 执行器 | [`sh_shoot.lua`][shoot] / [`sh_reload.lua`][reload] / [`sh_think.lua`][think] | 按 plan 逐阶段派发，不自己排顺序 |
| 瞄具倍率 | [`sh_sighting.lua`][sighting] | 纯逻辑 resolver；`IronSights.Magnification` → `ADSMagnification` → 经典遗留字段 |
| FOV 与灵敏度 | [`sh_sights.lua`][sights] | `GetAimFOVTarget` 读 `fovmult`；`AdjustMouseSensitivity` 读 `zoom` |
| 狙击镜遮罩 | [`cl_scope.lua`][cl_scope] | 完全开镜后按 `ScopeLegacyStyle` 绘经典全屏遮罩 |
| 挂件派生 | [`sh_elements.lua`][elements] | 视模 `VElements` + `WElementsFromView` → 世界模挂件 |
| 视模/摇摆 | [`cl_viewmodel.lua`][cl_vm] / [`cl_sway.lua`][sway] | 摇摆每帧只算一次（`CalcViewModelView` 单帧可能跑多次） |

## 数据流

```mermaid
flowchart LR
  A["SWEP:PrimaryAttack"] --> B["PlanFire（顺序不变量）"]
  B --> C["autoreload → gate → timing"]
  C --> D["sound → cost → count"]
  D --> E["payload：FirePayload / Primary.Damage"]
  E --> F["idle 握手兜底"]
  G["SWEP:GetSighting"] --> H["ZSSighting.Resolve"]
  H --> I["fovmult → GetAimFOVTarget"]
  H --> J["zoom → AdjustMouseSensitivity"]
```

- **顺序只在 pipeline**。`ShotCount` 必须先于弹丸载荷（动画连发变体与后坐首发改判依赖它）；换弹的留弹记账先于计时，计时先于后坐重置。武器文件覆写 `PrimaryAttack` 重排顺序会破坏这些依赖。
- **倍率只有一个答案**。`zoom = 1 / fovmult`，鼠标灵敏度直接读它，不再自己乘；`fovmult` 只给主视角 FOV。

## 注册与加载

- 基类目录里的模块由 [`shared.lua`][shared] 末尾的 `autoinclude` 递归装载：只认 `sv_` / `cl_` / `sh_` 前缀，**其他文件名不会被 include**。新增基座文件必须按这三个前缀命名。
- 武器本身由引擎按 `entities/weapons/` 目录加载；新枪放单文件或 `weapon_zs_xxx/` 目录，`SWEP.Base = "weapon_zs_base"` 即接上基类。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 单发伤害 / 弹丸数 / 射速 | 武器文件里的 `Primary.Damage` / `NumShots` / `Delay`；覆盖行为用 `FirePayload` / `FireRate` |
| 开火成本（免费、多发消耗） | `SWEP.FireCost`（`nil` = 旧 `TakeAmmo` 语义，`false`/0 = 免费） |
| 空仓行为 | `SWEP.AutoReloadOnEmpty`（默认 `true`） |
| 机瞄放大 | `SWEP.IronSights = { Magnification = … }`（基类默认 1.15） |
| 狙击镜 | `SWEP.Scoped` + `SWEP.IronsightsMultiplier`（+ 可选 `SWEP.ScopeLegacyStyle`） |
| 0.25 深缩放（经典狙击） | 仅限 Scoped 狙击保留 `IronsightsMultiplier`（默认 0.25），其余枪不要写 |
| 挂件 | `VElements` 完整声明 + `WElementsFromView` 只写差异 |

## 坑

1. **不要覆写 `PrimaryAttack` / `Reload` / `Think` 来改顺序**。用 `FireCost` / `FireRate` / `FirePayload` / `ReloadTime` / `ReloadStyle` / `PerFrame` 这组声明钩子；覆写会绕过 pipeline 的握手与计数。
2. **`IronsightsMultiplier` 不是灵敏度旋钮**。它只在经典狙击遮罩分支作为 FOV 倍率语义消费；普通枪写了会让 resolver 走错分支。
3. **`CalcViewModelView` 一帧可能跑多次**（镜面反射/多 pass 渲染）。摇摆与任何逐帧视模修改必须保留 `cl_sway.lua` 的帧守卫。
4. **别用自定义 `table.Copy` 复制自引用表**。`cl_model.lua` / `basemelee/animations.lua` 有全量深拷贝，自引用会死循环。
5. **延迟回调里没有全局 `GM`**。`GAMEMODE`、`self` 或加载期捕获。
6. **基座文件命名决定 realm**。放进 `weapon_zs_base/` 但不是 `sh_`/`cl_`/`sv_` 前缀的文件永远不会被装载。

[shared]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/shared.lua
[pipeline]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_pipeline.lua
[shoot]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_shoot.lua#L78
[reload]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_reload.lua#L74
[think]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_think.lua#L7
[sighting]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_sighting.lua
[sights]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_sights.lua#L193
[cl_scope]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/cl_scope.lua
[elements]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_elements.lua
[cl_vm]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/cl_viewmodel.lua
[sway]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/cl_sway.lua
