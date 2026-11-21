# 注释漂移审计（实体 / 武器侧）

> 审计时间：2026-10-26（Asia/Shanghai）
> 基线：`ab507ec` + 工作区已有未提交改动（工作树脏，共 134 个改动文件，见文末「复验与工作树说明」）
> 范围：`gamemodes/zombiesurvival/entities/**`——`weapons/`（`weapon_zs_base/` 全量 + 按类别抽样）、
> `entities/`（`status_*`、`prop_*`、`projectile_*`、`logic_*`）、`effects/`（粒子层数/数量断言）
> 上一轮：`docs/audit/comment-drift.md`（`gamemode/` 侧，本轮未改动该文件）

## 审计范围与方法

只审「注释断言与代码事实不符」，不审文案风格、错别字、中英混排、历史叙述。判断证据只取代码行
（`SWEP.*` 字段、`for` 边界、`CreateConVar` 默认值、`vgui.Register`、`ents.Create`、
`AddCSLuaFile`、表字面量、`timer.Simple` / `Fire("kill", …)` 的时长等），不把其它注释、
`AGENTS.md`、`docs/` 当作证据。

与上一轮一致的三步：

1. **候选收集（模式扫描，不逐行通读）**：抓含「N 发 / N 层 / N 个 / N 颗 / N 点伤害 /
   单发伤害 N / 第 N 层 / 默认 / 仅 / 只 / 已废弃 / 不再使用 / 由 X 取代」的注释行；
   对数值型断言优先做**机器比对**（脚本把注释里的数字与同文件字段值对撞）。
2. **逐条验证**：回定义处比对；数值断言优先用可机器判定的证据（`Primary.Damage`、
   `MeleeDamage`、`ClipSize`、`DefaultClip`、`NumShots`、`Primary.Delay`、`MeleeRange`、
   `MeleeSize`、`for i=…` 边界、`Fire("kill","",t)`）。
3. **分级**：`确认不符`（能指出矛盾代码行）、`存疑`（无法证实，不改）、`相符`（放过）。
   发现代码疑似 bug 时只报告，不改代码，也不改注释去迁就。

扫描到的候选（模式命中，含重叠）：

| 目录 | 命中注释行 |
|---|---|
| `weapons/weapon_zs_base/`（25 个文件） | 203 |
| `weapons/`（其余，含 `weapon_zs_*`） | 约 380（数值类另计约 60） |
| `entities/`（218 个子目录/文件） | 593（工具上限内取 250 条逐看） |
| `effects/`（90 个文件） | 约 120（层数/数量/寿命类） |

对其中的**约 95 条**做了逐条人工比对，其余按主题抽样（弹匣/备弹数值、粒子层数、
投射物寿命、状态跳数、ConVar 默认值、清单类断言）。

## 结论摘要

| 项目 | 数量 |
|---|---|
| 逐条核对候选 | 约 95 条 |
| 确认不符 | 19 条 |
| └ 已订正注释 | 19 条（19 个文件） |
| └ 待确认（涉及代码决策） | 0 条 |
| 存疑、未修改 | 3 条 |
| 设计待确认（只报告） | 1 条 |
| 因本次审计需要订正的既有功能文档 | 0 处（见文末说明） |

**本轮唯一成体系的漂移**：`SWEP.Primary.Damage` / `SWEP.MeleeDamage` 的数值注释**全部是代码值的一半**。
根因可用一条命令定位——`git log -S "SWEP.Primary.Damage = 173"` 只有一次提交
`1d7151a「PvE 化改造：倒地救援系统 + 平衡调整 + 名片微调」`：那次平衡把武器伤害整体翻倍，
注释未同步。18 把武器 + 1 条「无消费者」声明，共 19 条，均已按代码订正。

## 确认不符并已订正

以下每条都只改注释，未改动任何 Lua 逻辑、字符串或代码顺序。行号为**当前工作树**。
「实际」列一律按**单发弹丸/单次命中的伤害**计（基座 `sh_shoot.lua:62`
`self:ShootBullets(self.Primary.Damage, self.Primary.NumShots, …)` 把 `Primary.Damage`
原样作为每一颗弹丸的伤害，不再分摊）。

| 文件:行 | 注释原文（截断） | 实际情况 | 证据（文件:行 + 代码） | 处理 |
|---|---|---|---|---|
| `weapons/weapon_zs_fracture.lua:69` | 主攻击：7 弹丸 × **13** 伤害，射击间隔 0.9 秒 | 每弹丸 **26**（7 弹丸合计 182） | `weapon_zs_fracture.lua:71`：`SWEP.Primary.Damage = 26`；`:72`：`NumShots = 7`；`:73`：`Delay = 0.9`；发射走基座 `weapon_zs_base/sh_shoot.lua:62` | 已改 13→26 |
| `weapons/weapon_zs_pulserifle.lua:48` | 单发伤害 **29**，每次 1 颗子弹，间隔 0.2 秒 | **58** | `:49`：`SWEP.Primary.Damage = 58`；`:50`：`NumShots = 1`；`:51`：`Delay = 0.2` | 已改 29→58 |
| `weapons/weapon_zs_proliferator.lua:65` | 每发伤害 **7.2**，每次射击 3 颗子弹（扇形），间隔 0.15 秒 | **14.4** | `:66`：`Damage = 14.4`；`:67`：`NumShots = 3`；`:68`：`Delay = 0.15` | 已改 7.2→14.4 |
| `weapons/weapon_zs_waraxe.lua:57` | 主攻击设置：伤害**14**、3发子弹、0.3秒延迟 | **28** | `:58`：`Damage = 28`；`:59`：`NumShots = 3`；`:60`：`Delay = 0.3` | 已改 14→28 |
| `weapons/weapon_zs_sweepershotgun.lua:42` | 每发 8 弹片 × **14.75** 伤害、0.87 秒开火间隔 | **29.5** | `:44`：`Damage = 29.5`；`:45`：`NumShots = 8`；`:46`：`Delay = 0.87` | 已改 14.75→29.5 |
| `weapons/weapon_zs_juggernaut.lua:44` | 左键开火：单发伤害 **21**、单次 1 发、射速 0.08 秒一发 | **42** | `:46`：`Damage = 42`；`:47`：`NumShots = 1`；`:48`：`Delay = 0.08`；`:159`：`FireBulletsLua(…, numbul, dmg / (zeroclip and 1.5 or 1), …)` 直接消费 `dmg` | 已改 21→42 |
| `weapons/weapon_zs_lamp.lua:41` | 近战伤害 **44**、攻击距离 68、判定半径 2 | **88** | `:42`：`SWEP.MeleeDamage = 88`；`:43`：`MeleeRange = 68`；`:44`：`MeleeSize = 2`；基座 `weapon_zs_basemelee/shared.lua:442`：`local damage = self.MeleeDamage * damagemultiplier` | 已改 44→88 |
| `weapons/weapon_zs_innervator.lua:79` | 每轮 5 弹片 × **11** 伤害、1.6 秒开火间隔 | **22** | `:83`：`Damage = 22`；`:84`：`NumShots = 5`；`:85`：`Delay = 1.6` | 已改 11→22 |
| `weapons/weapon_zs_tosser.lua:46` | 单发伤害 **14**，每次射击 1 颗子弹，间隔 0.15 秒 | **28** | `:47`：`Damage = 28`；`:48`：`NumShots = 1`；`:49`：`Delay = 0.15` | 已改 14→28 |
| `weapons/weapon_zs_onyx.lua:86` | SG550 枪声、单发伤害 **86.5**、1 秒射击间隔 | **173** | `:88`：`Damage = 173`；`:89`：`NumShots = 1`；`:90`：`Delay = 1` | 已改 86.5→173 |
| `weapons/weapon_zs_z9000.lua:54` | 单发伤害 **14.5**、每次 1 发、0.2 秒射击间隔 | **29** | `:55`：`Damage = 29`；`:56`：`NumShots = 1`；`:57`：`Delay = 0.2` | 已改 14.5→29 |
| `weapons/weapon_zs_cinderrod/shared.lua:12` | 单发伤害 **54**，一次 1 发弹丸，开火间隔 1.5 秒 | **108** | `:13`：`Damage = 108`；`:14`：`NumShots = 1`；`:15`：`Delay = 1.5` | 已改 54→108 |
| `weapons/weapon_zs_novablaster/shared.lua:26` | 左键开火：单发伤害 **46**、每次 1 发、0.65 秒射击间隔 | **92** | `:29`：`Damage = 92`；`:30`：`NumShots = 1`；`:28`：`Delay = 0.65` | 已改 46→92 |
| `weapons/weapon_zs_smelter/shared.lua:25` | 射击间隔 1.25 秒，全自动；单发伤害 **20.5**，每次 7 颗弹丸 | **41** | `:29`：`Damage = 41`；`:30`：`NumShots = 7`；`:27`：`Delay = 1.25` | 已改 20.5→41 |
| `weapons/weapon_zs_pollutor/shared.lua:30` | 单发伤害 **34**、每次 1 发 | **68** | `:31`：`Damage = 68`；`:32`：`NumShots = 1` | 已改 34→68 |
| `weapons/weapon_zs_asmd/shared.lua:25` | 单发伤害 **53.5**，每次 1 颗子弹，间隔 0.45 秒 | **107** | `:26`：`Damage = 107`；`:27`：`NumShots = 1`；`:28`：`Delay = 0.45` | 已改 53.5→107 |
| `weapons/weapon_zs_zapper_arc/shared.lua:20` | 电击伤害 **45** | **90** | `:21`：`SWEP.Primary.Damage = 90`；`weapon_zs_zapper/init.lua:97`：`ent.Damage = self.Primary.Damage`；`entities/prop_zapper_arc/init.lua:59`：`self:HitTarget(target, self.Damage, owner)` | 已改 45→90 |
| `weapons/weapon_zs_wrench/shared.lua:25` | 攻击间隔 0.8 秒；近战伤害 **28**、距离 50、判定范围 0.875 | **56** | `:27`：`MeleeDamage = 56`；`:26`：`Delay = 0.8`；`:28`：`MeleeRange = 50`；`:29`：`MeleeSize = 0.875` | 已改 28→56 |
| `weapons/weapon_zs_base/shared.lua:74` | `--SWEP.Recoil = 0 -- [旧系统遗留] 当前无任何消费者，仅为兼容保留` | 该字段**有**武器自行消费（基座不再消费） | `weapons/weapon_zs_juggernaut.lua:116`：`if self.Recoil > 0 then`；`:119`：`owner:ViewPunch(Angle(r * -self.Recoil, …))`；`weapons/weapon_zs_slinger/cl_init.lua:55`；`weapons/weapon_zs_spm4.lua:409`。另 `weapon_zs_dag.lua:31` 等 10+ 武器赋值 `SWEP.Recoil` | 已改（改为「基座已不消费；juggernaut/slinger/spm4 等仍自行读取」） |

### 订正前后对照（关键几条）

```diff
- -- 主攻击：7 弹丸 × 13 伤害，射击间隔 0.9 秒
+ -- 主攻击：7 弹丸 × 26 伤害，射击间隔 0.9 秒
- -- 单发伤害 29，每次 1 颗子弹，间隔 0.2 秒
+ -- 单发伤害 58，每次 1 颗子弹，间隔 0.2 秒
- -- 主攻击：SG550 枪声、单发伤害 86.5、1 秒射击间隔
+ -- 主攻击：SG550 枪声、单发伤害 173、1 秒射击间隔
- -- 近战伤害 44、攻击距离 68、判定半径 2
+ -- 近战伤害 88、攻击距离 68、判定半径 2
- --SWEP.Recoil = 0 -- [旧系统遗留] 当前无任何消费者，仅为兼容保留
+ --SWEP.Recoil = 0 -- [旧系统遗留] 基座已不消费；juggernaut/slinger/spm4 等武器仍自行读取 self.Recoil 施加视角冲击
```

## 设计待确认（只报告，未改动代码，也未改注释去迁就）

| 位置 | 现象 | 证据（文件:行 + 代码） | 说明 |
|---|---|---|---|
| `entities/entities/logic_infliction/init.lua:9,40` | 键值 `infliction` 只写进实体的 `self.Infliction`，**不会**更新 `GAMEMODE.CappedInfliction`；但它**不是只写不读** | `:9`：`self.Infliction = self.Infliction or 0.5`；`:40`：`self.Infliction = tonumber(value) or self.Infliction`；写入全局的两处是 `:28`：`GAMEMODE.CappedInfliction = math.max(GAMEMODE.CappedInfliction, tonumber(args) or 0)` 与 `:30`（都在 `AcceptInput` 内）；读取点 `gamemode/init.lua:1959`：`if ent.Infliction <= infliction then ent:Input("oninflictionreached", ...)` | 地图键值影响的是「何时触发 OnInflictionReached」，不是全局上限。若本意是同时设全局上限，需要在 KeyValue/Initialize 同步；当前行为可能是设计如此，属设计待确认，不是注释问题，未改注释 |

附带观察（不构成 bug，仅记录）：`weapon_zs_deagle.lua:87` / `weapon_zs_renegade.lua:140` 仍给
`SWEP.CamRecoilLerpSpeed` 赋值（28 / 26），而该字段全仓库无读取点——基座
`weapon_zs_base/shared.lua:107` 的「当前无消费者」注释属实，只是这两个赋值是死配置。

### 复核排除：weapon_zs_electron 的双视图链路

原列为「疑似 bug」，复核后排除。GMod 基座 `GM:CalcViewModelView`（本机 `garrysmod/gamemodes/base/gamemode/cl_init.lua:555-575`）会**先后调用** `wep.GetViewModelPosition` 与 `wep.CalcViewModelView`；后者返回 `nil` 时保留前者结果。electron 的空 `CalcViewModelView` 只是不叠加基座那套效果，`GetViewModelPosition` 仍然生效，不构成「两条链路只能活一条」。

## 存疑（无法证实，未修改）

1. `entities/entities/prop_camera/cl_init.lua:26`：「僵尸视角：超过**约 122 单位**（15000 = 122^2）不再绘制」
   - 代码事实：`:29` `if dist > 15000 then return end`，`:31` `render_SetBlend(math.Clamp(1 - dist / 7500, 0, 1))`。
   - 算式的精确值不对：√15000 ≈ 122.47，而 122² = 14884。因注释已写「约」且断言的是阈值 15000
     （代码事实），不构成可判定的错误，故不改。
2. `entities/weapons/weapon_zs_base/sh_scope.lua:5`：「此前**约 14 把**狙击武器各自复制粘贴同一份 `IsScoped` 实现」
   - 属于历史叙述：那些副本已在本轮重构中删除，无法用当前代码证实或证伪。按方法约定不审。
3. `entities/weapons/weapon_zs_cameracontrol/cl_init.lua:15`：「`BobScale`/`SwayScale` 不再使用，摆动统一由基座 cl_sway.lua 接管」
   - 就**本文件**而言属实（本文件确实不再设置这两个字段）。
   - 但全仓库层面这两个字段仍被写：`weapon_zs_base/cl_sway.lua:137-138`（`self.SwayScale = 0` / `self.BobScale = 0`，
     为屏蔽引擎叠摆）与 `weapon_zs_electron.lua:527-528,543-544`（0.1 / 1 动态调节）。
   - 两种读法都成立（「本武器不再调参」vs「字段已死」），不改。

## 核对为相符、未列入上表的代表性项

- `weapon_zs_base/sh_anim.lua:286`「盘点确认 **11 把**武器依赖此能力」：全仓库
  `function SWEP:SendWeaponAnimation` 覆写恰为 11 个（stm4 / dag / charon / blaster / smelter /
  deathdealers / colossus / hunter / redeemers / asmd / artemis）。
- `weapon_zs_base/cl_scope.lua:1070`「**40 段**椭圆近似」：`:1074` `for i = 0, 39 do`。
- `weapon_zs_base/cl_scope.lua:1385`「约 **1.2 秒**淡出」：`:1387` `RealTime() - changed_at < 1.2`；
  `:1463`「停留 **4 秒**」：`:1466` `self.m_fPIPZoomHintUntil = RealTime() + 4`。
- `weapon_zs_base/cl_viewik.lua:105`「默认 **25%** 时长」：`:106` `(lcfg.fade or 0.25) * dur`。
- `weapon_zs_base/sh_recoil.lua:53`「填入值为放大**十倍**后的数值」：`:55` `local AMP10 = 0.1`。
- `weapon_zs_base/sh_anim.lua:195`「上限 **10** 防御性截断」：`:196` `local n = math.min(self.ShotCount or 0, 10)`。
- `weapon_zs_base/sh_scopeconfig.lua:40`「默认值与 sh_scope.lua 扁平默认一致」：`Normalize` 的
  4 / 2 / 8 / 0.88 与 `sh_scope.lua:20-26` 的 `ScopeMagnification = 4`、`ScopeMagMin = 2`、
  `ScopeMagMax = 8`、`PIPMainFOVMult = 0.88` 逐项一致。
- `weapon_zs_base/shared.lua:134` `IronSights = { Magnification = 1.15 }` 与 `sh_sighting.lua:13`
  「基座默认 1.15」一致。
- `cl_scope.lua` 头部 ConVar 清单（`zs_scope_brightness 0.2~2`、`zs_scope_eyecheck 默认关`、
  `zs_pipscope 1=新版`、`zs_pip_parallax ≤1 为默认`）与 `gamemode/sh_debugregistry.lua:189,245,249,258`
  的 `reg.default` / `min` / `max` 一致。
- 弹药类：`weapons/` 下全部「弹匣 N 发」「备弹 N 发」注释与同文件 `ClipSize` / `DefaultClip`
  **零不符**（脚本比对，0 命中）。
- 间隔/距离/判定类：`weapons/` 下「间隔 N 秒」「攻击间隔 N 秒」「距离 N」「判定半径/范围 N」
  与 `Primary.Delay` / `MeleeRange` / `MeleeSize` 仅 5 条初筛命中，逐条回看**全部相符**
  （blaster:68 的 0.15 与 `timer.Simple(0.15,…)`；hunter:220 的 0.15 与 `timer.Simple(0.15,…)`；
  devourer:52-53 与 butt_a:39-40 的 0.9 与 `SetHookTime(CurTime() + 0.9)`；
  glock3:132 的 0.2 与改造分支内 `wept.Primary.Delay = 0.2`）。
- 倍率类：`glock3.lua:106`「+20%」/ `:130`「2.3 倍」、`ender.lua:84`「5.5 倍」、
  `bulletstorm.lua:107`「2/3、弹丸数翻倍」、`longarm.lua:97`「降伤害 30%、提速 32%、扩容至 16 发」、
  `asmd/shared.lua:102`「1.67 倍 / 1.35 倍」均与紧邻代码一致。
- 僵尸武器：`weapon_zs_zombie_gore_blaster.lua:14`（近战 18 / 流血 8 / 场景物 28）与
  `:15-17`（`MeleeDamage = 18`、`BleedDamageMul = 8 / SWEP.MeleeDamage`、`MeleeDamageVsProps = 28`）一致；
  `weapon_zs_butcherknifez.lua:10` 与 `MeleeDamage = 35`、`weapon_zs_evilknight.lua:13` 与 `:14` 的 32 一致。
- `entities/`：`status_fistcombo.lua`（4 连击 / 18 点 / 3 秒）、`status_zombie_regen`（0.1 秒 / 1~5 点 /
  36% / 单次上限 75）、`status_feigndeath`（0.25 秒 / 3 点或 3.5%）、`status_revive2`（2.5 秒 / 1 秒）、
  `status_healdartboost.lua:46`（+50）、`status_zsdowned`（DT 槽位确在 `shared.lua`，模块文件存在）、
  `prop_zapper/shared.lua:12`（打包 4 秒 = `PackUpTime = 4`）、`prop_gunturret_assault.lua:40`（4 个客户端模型 =
  4 次 `ClientsideModel(`）、`prop_harpoon`（10 次 / 0.35 秒 / 15 秒）、`prop_drone_hauler`（0.5/2/0.2/10/0.5 秒）、
  `projectile_asmd` 与 `projectile_nova`（20/6/45 层）、`projectile_flakbomb`（26/6/75 层）、
  `projectile_arrow_zea`（33% / 60 半径 / 7 秒 / 8 条电流 / 24 轨迹点）、`projectile_emi`（1.3 秒 = `:23`；0.1 秒 = `:43`）、
  `projectile_zsgrenade`（256 半径/伤害）、`projectile_wispball`（32 半径 / 4 点）、
  多个 `projectile_*` 的 15/30 秒寿命（`self.DeathTime = CurTime() + N` 或 `Fire("kill","",N)`）均一致。
- `effects/`：`gore_blast`（15/64/3 + 16~22 泼洒）、`hit_glass`（32 环形 + 12 火焰云 + 13~16 烟尘，
  `step = 360/32` 与注释一致）、`explosion_fusordisc`（「6 个光环」= 3 次循环 × 2 次 Add）、
  `explosion_bonemesh`（`math.random(100,130)`）、`hit_barb`/`hit_spit`（60~85）、`hit_ice`（6~8）、
  `zombie_battlecry`（3 组共 6 个）、`hit_medical`（5 个十字）、`tracer_zapper`（6 倍速 ≈ 0.17 秒）均一致。

## 未覆盖范围（诚实说明）

本轮**没有**做到、也不能声称做到的：

- **没有逐行读完 570 个武器文件、582 个实体文件、90 个特效文件**。做法是模式扫描 + 机器比对 +
  抽样回看：`weapon_zs_base/` 25 个文件全部扫过，其中 11 个文件的数值/清单断言逐条核对；
  其余武器**共打开 38 个文件**（手枪/步枪/霰弹/近战/僵尸/爆破/部署各若干），远不是全部。
- **武器侧明确没看**：`weapon_zs_basethrown/`、`weapon_zs_basetrinket/`、`weapon_zs_basefood/`、
  `weapon_map_base/`、`swep_construction_kit/`、`weapon_zs_gunturret_*`、`weapon_zs_baseproj/`
  的大部分逻辑，以及 500+ 个单件武器里没抽到的那些（尤其 `weapon_zs_*_boss` / `_ex` / `_r` 变体）。
- **实体侧明确没看**：`env_*`、`info_*`、`point_*`、`func_*`、`dummy_*`、`bolt2`、`fakedeath` 之外的大多数
  非四类实体；`projectile_*` 共 57 个只看约 15 个；`prop_*` 共 47 个只看 6 个（camera / zapper /
  gunturret_assault / harpoon / drone_hauler / invitem 部分）；`status_*` 共 93 个只看 10 个。
- **`effects/` 只审了「粒子层数 / 数量 / 寿命」三类断言**，未审材质路径、渲染状态、
  `render.SetMaterial` 与音效断言；`effects/` 90 个文件里只有约 25 个进入机器比对。
- **没有审历史叙述**（「旧版如何如何」「约 14 把」），没有审性能数字，没有审翻译文案与中文语病；
  翻译键只当行为证据使用。
- **没有验证运行期行为**：所有结论都是静态代码事实，未起服务器、未跑 `tools/gmod-test/`。
- **没有系统审计 `docs/`**：只在新审计页需要时引用代码。
- **grep 工具限制**：模式匹配会漏掉纯英文注释、表格化注释与拆行表述；「约 N」「N 左右」这类
  模糊限定词一律按不改处理。

## 文档也需订正

本轮**未发现**既有 `docs/` 功能页结论与本次确认的代码事实冲突。说明：

- `docs/` 未被系统审计；本结论仅限「本轮核对到的代码事实」。
- 本轮订正的是武器伤害注释。若 `docs/features/` 下任何页面把武器伤害写成「单发 29 / 86.5 / 45…」
  这类旧数值，需要同步；本轮抽查的功能页里没有出现这些数字，故不改。
- 按要求未改动 `docs/.vitepress/config.mts`、sidebar 与上一轮报告 `docs/audit/comment-drift.md`。

## 复验与工作树说明

- 所有被改文件均通过仓库规定的 LuaJIT 语法检查：`luajit -bl <file> >/dev/null` 退出码 0
  （18 个武器文件 + `weapon_zs_base/shared.lua`，共 19 个）。**未使用** `luac`。
- 本次改动**只有注释行**，逐条 diff 已核对；未改任何 Lua 语句、字符串或代码顺序。
- 工作树在本次审计前已是脏的（`git status --porcelain` 共 134 项，含 `sh_inventory.lua`、
  `sh_options.lua`、skillweb 拆分等**先于本轮**的改动）。因此 `git diff --stat` 会同时显示这些
  既有逻辑改动；本报告表格中的行号以**当前工作树**为准，不代表全部 diff 都是本轮产生的。
- 未 commit、未跑 `npm run build`、未触碰 4173 端口的预览服务。
