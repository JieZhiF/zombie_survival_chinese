# 注释漂移审计（第三轮：基类武器 / 变体 / 实体与特效补充）

> 审计时间：2026-10-26（Asia/Shanghai）
> 基线：`ab507ec` + 工作区已有未提交改动（工作树脏，见文末「复验与工作树说明」）
> 范围：`gamemodes/zombiesurvival/entities/weapons/` 的 7 个基类目录与 `_boss` / `_ex` / `_r` 变体；
> `entities/entities/` 的 `status_*` / `prop_*` / `projectile_*` 抽样；`entities/effects/` 的材质/渲染状态/音效断言抽样
> 前两轮：`docs/audit/comment-drift.md`（`gamemode/` 侧）、`docs/audit/comment-drift-entities.md`（实体/武器侧抽样）。
> **两份旧报告均未改动。**

## 审计范围与方法

只审「注释断言与代码事实不符」，不审文案风格、错别字、中英混排、历史叙述。判断证据只取代码行
（字段赋值、`for` 边界、`CreateConVar` / `AccessorFuncDT`、`ents.Create`、`math.random` 边界、
`render.*` 调用、`timer.Simple` / `Fire("kill", …)` 的时长等），不把其它注释、`AGENTS.md`、`docs/` 当作证据。

本轮新增一条硬规则：

> **判断「无消费者 / 只写不读 / 已废弃 / 仅某端使用」时必须全仓库 grep，不能只看当前文件。**
> 每条跨文件断言必须给出读取点或写入点的 `文件:行`。第二轮把 `logic_infliction` 的 `Infliction`
> 误判为「只写不读」（实际 `gamemode/init.lua:1959` 在读），本轮按此规则复核了所有类似断言。

三步：

1. **候选收集（模式扫描，不逐行通读）**：抓含「N 发 / N 秒 / N 点 / N 个 / N 层 / N 次 / 默认 / 仅 / 只 /
   已废弃 / 不再 / 取代 / 收缩 / 扩张」的注释；数值型断言优先与同文件字段对撞。
2. **逐条验证**：回定义处比对；跨文件断言先做全仓库搜索。轨迹点数量按
   `table.insert(…, 1, …)` + `if t[N] then table.remove(t, N)` 的实际边界计算。
3. **分级**：`确认不符`（能指出矛盾代码行）、`存疑`（无法证实，不改）、`相符`（放过）。
   发现代码疑似 bug 只报告，不改代码，也不改注释去迁就。

候选规模（模式命中，含重叠）：

| 范围 | 文件数 | 含数字/否定/清单断言的注释行 |
|---|---|---|
| 7 个基类目录（thrown / trinket / food / proj / melee / map_base / SCK） | 29 | 751（全部注释行） |
| `_boss` / `_ex` / `_r` 变体（按文件名筛出） | 9 | 88 |
| `status_*` / `prop_*` / `projectile_*` | 238 | 563（模式命中） |
| `effects/`（90 个文件） | 67 命中 | 428（数字 + 材质/渲染/音效类） |

对其中约 110 条做了逐条人工比对（基类 29 个文件全部打开；变体 9 个全部打开；
实体约 status 24 / prop 16 / projectile 20；特效约 22 个）。其余按主题抽样。

## 结论摘要

| 项目 | 数量 |
|---|---|
| 逐条核对候选 | 约 110 条 |
| 确认不符 | 13 条（12 个文件，27 行注释） |
| └ 已订正注释 | 13 条（12 个文件，27 行） |
| └ 待确认（涉及代码决策） | 0 条 |
| 存疑、未修改 | 4 条 |
| 代码疑似 bug / 设计待确认（只报告） | 6 条 |
| 因本次审计需要订正的既有功能文档 | 0 处（见文末说明） |

**本轮最成体系的两组漂移：**

1. **特效「收缩 / 扩张」方向写反**：`hit_hunter`、`sigil_teleport`、`flechette_charge` 三个特效的尺寸公式
   都是 `size = (1-delta)^0.5 * Size` 或 `128 - delta*92`，即**从小长到大**；注释却写成「快速收缩」。
   `death_shade` 更彻底——`Render` 固定 `300×300`，只改 alpha，注释仍写「控制光晕收缩」。共 4 个特效文件。
2. **轨迹点 / 流血次数的 off-by-one 与死字段**：`projectile_arrow_zea` 注释 24 个点，代码删索引 24，
   实际最多 23 个；`projectile_harpoon_te` 的 `TicksLeft = 50` 全仓库没有任何读取点，实际按
   0.35 秒节拍流血到 7 秒自毁（约 20 次）。

## 确认不符并已订正

以下每条都只改注释，未改动任何 Lua 逻辑、字符串或代码顺序。行号为**当前工作树**。

| 文件:行 | 注释原文（截断） | 实际情况 | 证据（文件:行 + 代码） | 处理 |
|---|---|---|---|---|
| `weapons/weapon_zs_basefood/cl_init.lua:27` | 「用正弦绝对值产生反复的抖动强度（**每秒 3 次**完整摆动）」 | 3 次完整摆动是**整个进食过程**的次数，不是每秒 | `:25`：`delta = (CurTime()-start) / GetFoodEatTime()`（0~1 进度）；`:28`：`math.sin(6*math.pi*delta)`（delta 0→1 共 3 个周期）；`shared.lua:18`：`FoodEatTime = 4`；实际默认 3/4 = 0.75 Hz | 已改「整个进食过程 3 次」 |
| `weapons/weapon_zs_basemelee/cl_init.lua:212` | `local x_start = scrW - total_width - 200 -- 整体右边距为32` | 右边距是 **200**，不是 32 | `:212`：同一行减法项就是 `200` | 已改 32→200 |
| `weapons/swep_construction_kit/glon.lua:28` | `-- 254: The number equal to -math.huge` | `-math.huge` 的类型 ID 是 **253**；254 是 `+math.huge` | `:100`：`(o == math.huge and 254) or (o == -math.huge and 253)`；`:349`：`[253] … -math.huge`；`:353`：`[254] … math.huge` | 已改 254→253 |
| `weapons/swep_construction_kit/glon.lua:26` | 类型清单从 `13: ConVar` 直接跳到 `15: Color` | 代码存在 **14: PhysObj**，且编码/解码都实现 | `:161`：`PhysObj = {14, function(o)`；`:331`：`[14] … PhysicsObject`；`:340`：`ent:GetPhysicsObjectNum(bone)` | 已补 `14: PhysObj` |
| `entities/prop_zapper_arc_ex/shared.lua:3-4` | 「每次电击 **55** 点」「伤害与**弹药机制继承自基础电击器**」 | 实体直生时 55 点；正常由武器部署时被 `ent.Damage = self.Primary.Damage` 覆写为 **90**；弹药消耗（1/发）、冷却（0.1 秒）、索敌（500）、跳跃半径（50）也都在 `init.lua` 覆写 | `entities/weapons/weapon_zs_zapper/init.lua:97`：`ent.Damage = self.Primary.Damage`；`weapon_zs_zapper_arc_ex/shared.lua:22`：`SWEP.Primary.Damage = 90`；`prop_zapper_arc_ex/init.lua:15,64,74,82,98`：500 / 1 发 / 0.1 秒 / 50 单位；基础版为 `prop_zapper_arc/init.lua:39,49,57,73` 的 3 发 / 4.5 秒 / 105 单位 | 已改为「实体直生 55；武器部署被 SWEP.Primary.Damage 覆写（弧扩展 90）；弹药/冷却/索敌在 init 覆写」 |
| `entities/projectile_arrow_mini/cl_init.lua:50` | 「**每秒**记录最新位置到轨迹头部（最多保留 17 个点）」 | `Think` 每帧执行，是**每帧**记录 | `:51`：`table.insert(self.TrailPositions, 1, self:GetPos())` 位于 `ENT:Think` 的 else 分支，无时间节流；`:52-53` 删索引 18，最多 17 点 | 已改「每帧」 |
| `entities/projectile_arrow_zea/cl_init.lua:79` | 「记录最近 **24** 个轨迹点」 | 最多 **23** 个 | `:81`：先 `insert` 到队首；`:82-83`：`if self.TrailPositions[24] then table.remove(…,24)`——第 24 个插入后立刻删除索引 24，长度回到 23 | 已改 24→23 |
| `entities/projectile_harpoon_te/init.lua:13` | 「剩余流血次数（钉入后共 **50** 次，每次约 0.35 秒）」 | `TicksLeft` **全仓库无读取点**；实际按 0.35 秒流血到钉入后 7 秒自毁，约 20 次 | `:14` 只有赋值；全仓库 `grep TicksLeft` 仅此一处（对照 `prop_meathook/init.lua:57,63` 有读有减）；`:73`：`NextDamage = CurTime() + 0.35`；`:121`：`DieTime = CurTime() + 7` | 已改为说明「字段未被读取，实际 0.35 秒/次到 7 秒」；代码见 bug 表 |
| `entities/status_bleed/shared.lua:35` | 「钳制在全局上限（**默认 1000**）内」 | 全局默认是 **50**；1000 只是 `or` 的兜底值 | `gamemode/sh_options.lua:1216`：`GM.MaxBleedDamage = 50`；`:37`：`math.min(GAMEMODE.MaxBleedDamage or 1000, damage)` | 已改「sh_options.lua 默认 50」 |
| `effects/sigil_teleport.lua:3,7,55,65` | 「六面**收缩**的光晕立方体」「决定光晕**收缩**速度」「六面**收缩**光立方」「光晕边长从 **128 收缩到 36**」 | 实际是 **36 → 128 扩张** | `:66`：`size = 128 - delta * 92`；`:60`：`delta` 为剩余寿命（1→0），故起始 36、结束 128；六个 `DrawQuadEasy` 都用该 `size` | 已全部改为「扩张 / 36→128」 |
| `effects/hit_hunter.lua:2,3,7,38,43,55` | 「**收缩**紫色光晕」「快速**收缩**」「光晕**收缩**并渐隐」「随剩余时间平方根比例**收缩**」「随后同步**收缩**」 | 实际是 **0 → 128 扩张** | `:44`：`size = rdelta ^ 0.5 * self.Size`；`:42`：`rdelta = 1 - delta`；`delta` 从 1→0，故 size 从 0→128；`:52-54` 全部用该 size 绘制 | 已全部改为「扩张」 |
| `effects/flechette_charge.lua:2,3,7,55,60,70` | 「命中点**收缩**光晕」「快速**收缩**的红色光晕与折射环」「决定光晕**收缩**」「光晕**收缩**并渐隐」「折射环尺寸…**收缩**」「尺寸同步**收缩**」 | 主光晕固定 `Size`，**折射环 0 → 42 扩张** | `:69`：`DrawSprite(self.Pos, self.Size, self.Size, …)`（固定）；`:61`：`size = rdelta ^ 0.5 * self.Size`（0→42）；`:74`：`DrawSprite(..., size, size, ...)` | 已改为「固定尺寸主光晕 + 扩张折射环」 |
| `effects/death_shade.lua:15` | 「Life 0 → 1 控制光晕**收缩**」 | 只改 alpha，尺寸固定 `300×300`，不收缩 | `:57`：`render.DrawSprite(self.Pos, 300, 300, Color(110,150,255,self.Alpha))`；`Think` 只更新 `Life/Alpha` | 已改「控制光晕渐隐」 |

### 订正前后对照（关键几条）

```diff
- -- 用正弦绝对值产生反复的抖动强度（每秒 3 次完整摆动）
+ -- 用正弦绝对值产生反复的抖动强度（整个进食过程 3 次完整摆动）
- local x_start = scrW - total_width - 200 -- 整体右边距为32
+ local x_start = scrW - total_width - 200 -- 整体右边距为200
- -- 254: The number equal to -math.huge (tostring(math.huge) == "-1.#INF")
+ -- 253: The number equal to -math.huge (tostring(math.huge) == "-1.#INF")
- -- 剩余流血次数（钉入后共 50 次，每次约 0.35 秒）
+ -- 剩余流血次数（本字段当前未被读取；实际每 0.35 秒流血一次，直到钉入后 7 秒自毁）
- -- ==== SetDamage - 设置累计流血伤害：钳制在全局上限（默认 1000）内 ====
+ -- ==== SetDamage - 设置累计流血伤害：钳制在全局上限（sh_options.lua 默认 50）内 ====
- -- 光晕边长从 128 收缩到 36，形成向中心收拢的视觉
+ -- 光晕边长从 36 扩张到 128，形成向外撑开的视觉
- -- 光晕尺寸随剩余时间平方根比例收缩
+ -- 光晕尺寸随剩余时间平方根比例扩张
```

## 代码疑似 bug / 设计待确认（只报告，未改动代码，也未改注释去迁就）

| 位置 | 现象 | 证据（文件:行 + 代码） | 说明 |
|---|---|---|---|
| `entities/weapons/weapon_zs_basefood/init.lua:31`（同类公式也在 `gamemode/obj_entity_extend_sv.lua:64`） | 注释说「幽灵血**过半**时恢复减半」，代码比较的是 **0.5 点绝对血量**，不是最大生命的 50% | `:31`：`owner:GetPhantomHealth() > 0.5 and 0.5 or 0`；`gamemode/obj_player_extend.lua:1279`：`GetPhantomHealth` 返回 `GetDTFloat`；`obj_player_extend_sv.lua:400`：`SetPhantomHealth(math.min(self:GetPhantomHealth() + damage/2, self:GetMaxHealth()))` 表明它是 0~MaxHealth 的血量值 | 若本意是「过半」应写成 `> GetMaxHealth() * 0.5`；当前行为实际是「只要幽灵血 > 0.5 点就减半」。属代码疑似 bug / 设计待确认，注释未改 |
| `entities/entities/status_medrifledefboost/init.lua:43` | `self.Applier.DefenceDamage = (applier.DefenceDamage or 0) + dmgfraction` 里的 `applier` **未定义**；函数内只有 `attacker` 和 `self.Applier` | `:24`：`local attacker = dmginfo:GetAttacker()`；`:42`：`if self.Applier and self.Applier:IsValidLivingHuman()`；`:43`：`applier` 没有 local/self 前缀；全仓库 grep 无同名全局赋值 | 条件成立时会报 `attempt to index global 'applier' (a nil value)`；应改为 `self.Applier.DefenceDamage` |
| `entities/entities/projectile_harpoon_te/init.lua:13-14` | `ENT.TicksLeft = 50` 是**只写不读**的死字段；实际流血由 7 秒 `DieTime` 与 0.35 秒节拍控制 | `:14` 赋值；全仓库 `grep TicksLeft` 仅此一处；`:73` `NextDamage = CurTime()+0.35`；`:121` `DieTime = CurTime()+7`；对照 `prop_meathook/init.lua:57,63` 会读并递减 | 若保留 50 次设计，需要在 `Think` 里判断并递减；当前实际约 20 次。注释已按实际改，代码未动 |
| `entities/weapons/swep_construction_kit/glon.lua:121-122,316-318` | Player 类型：编码写 `o:EntIndex()`，解码却用 `player.GetByID(num)`（按 UserID 查） | `:122`：`return o:EntIndex().."\1"`；`:318`：`return player.GetByID(num)` | 实体索引与 UserID 通常不相等，玩家对象可能解码错/为 nil；属 latent bug，SCK 当前主要序列化模型表，未必触发 |
| `entities/weapons/weapon_zs_basemelee/cl_init.lua:211-212,239/261/293` | `total_width` 按「图标间距 10」计算，但实际布局每格前进 `width + 50`；右边距也按 200 硬编码 | `:211`：`(icon_count * width) + ((icon_count - 1) * 10)`；`:239`/`:261`/`:293`：`current_x = current_x + width + 50` | 三个技能图标时实际占用比 `total_width` 宽 80px，HUD 可能超出右边距；两个图标时也宽 40px。属布局 bug，注释 `-- 图标间距为10` 与代码步进不一致，未改注释以免掩盖 |
| `entities/entities/projectile_tithonus/init.lua:56-61,63-84` | `ENT:PhysicsCollide` 定义了两次（第二份覆盖第一份，内容相同）；`Think` 里 `AddLegDamageExt(5.5, owner, source, …)` 的 `source` **未定义** | `:56-61` 与 `:63-68` 两份同名函数；`:82`：`source` 在 `Think` 内没有 local/上游赋值（同文件 `Explode` 才 `local source = self:ProjectileDamageSource()`） | 第二份定义使第一份失效（当前内容一样，暂无行为差异）；`source` 为 nil 可能影响减速来源/归属。属代码 bug，未改 |

## 存疑（无法证实，未修改）

1. `entities/weapons/weapon_zs_butcherknifz_ex.lua:8,12`：`SWEP.MeleeDamage = 18 --25`、`self.MeleeDamage = 12 --20`
   - 代码事实：当前值是 18 / 12，尾注释是 25 / 20。
   - 无法证实的是「25 / 20」是**旧值备忘**还是**写错的当前值**；按上一轮「历史叙述不审」的约定未改。
2. `entities/entities/status_revive2/shared.lua:11` 与 `status_revive/shared.lua:10`：
   「IsRising - 距复活完成不足 **2.5 秒**」，但客户端 `status_revive2/cl_init.lua:37-38` 的逐骨起身
   实际从「不足 **1 秒**」开始。
   - 全仓库 `grep IsRising` 只有两处定义、**无消费者**（`status_revive_slump/shared.lua` 是另一套 `AnimTime` 参数）。
   - 2.5 秒可能是给外部/未来调用的「预备阶段」，也可能就是写错；无法判定，未改。
3. `entities/effects/tracer_volt.lua:4,18,43`：「光束随生命周期快速**收缩**」「控制光束**收缩**」
   「随生命周期从全长**收缩到零**」。
   - 代码事实：`self.Life` 0→1，`:45-46` `Length = ((StartPos-EndPos)*Life):Length()` 从 0 增长到全长；
     但 `Length` 只用于 `DrawBeam` 的纹理坐标终点，光束几何本身始终是全长，视觉语义不易静态判定。
   - 故按「存疑」处理，未改。
4. `entities/weapons/weapon_zs_basefood/shared.lua:88`（`Think` 内）：
   `-- Derivitive of sin(x) = cos(x/2)` 既拼错又把导数写错；代码用的是
   `math.cos(12 * math.pi * (time-start) / FoodEatTime)`，而 `cl_init` 的视觉抖动是 `sin(6*pi*delta)`，
   两者频率差一倍。
   - 这更像代码/数学注释问题而非可一句话订正的事实断言；若按「导数」改，会掩盖 12π 与 6π 的潜在不一致，
     故只记录，未改。

## 核对为相符、未列入上表的代表性项

- **基类武器**：
  - `weapon_zs_basethrown/init.lua:16` 的「副投初速度 40%、出生点降低 16 单位」与 `:27,42` 的
    `(damage and 16 or 0)`、`(damage and 0.4 or 1)` 一致；`shared.lua:18`「弹匣 1 发、半自动」与
    `ClipSize=1`、`Automatic=false` 一致，`:78` 的「1 秒后」与 `NextDeploy = CurTime()+1` 一致。
  - `weapon_zs_baseproj/shared.lua:22` 的「3200 单位/秒」与 `ProjVelocity = 3200` 一致；`:25` 的
    「Recoil 默认 0」与 `SWEP.Recoil = 0` 一致；`init.lua:37,53` 的伤害/速度倍率说明与
    `ProjectileDamageMul`、`ProjectileSpeedMul` 一致。
  - `weapon_zs_basetrinket/cl_init.lua:8` 的「槽位 5（第六格）」与 `SWEP.Slot = 5` 一致；
    `shared.lua:27-49` 的移动速度/不可拆解/不可丢弃/不可转移/不自动切换逐项与字段一致。
  - `weapon_map_base/shared.lua` 的 `Slot = -1`、无攻击、部署后选 `weapon_zs_zeknife` / `weapon_zs_fists`
    与 `cl_init.lua:8`、`shared.lua:54-87` 一致。
- **变体**：`weapon_zs_boss_longsword.lua:60-62` 的 120 / 6 / 30 秒常量与 `:281,326,341,402,434` 的使用一致；
  `weapon_zs_butcherknife_boss.lua` 的「持续 30 秒 / 冷却 45 秒 / 最后 5 秒提示」与
  `SkillEndTime = CurTime()+30`、`SkillCooldown = CurTime()+45`、`SkillEndTime-5` 一致；
  `weapon_zs_zapper_arc_ex` 的 Tier 4 与 `SWEP.Primary.Damage=90` 一致；
  `prop_zapper_arc_ex` 的 `ENT.Damage=55` 只在实体直生时生效，武器部署时被 90 覆写（见上表）。
- **实体**：
  - `prop_detpack/init.lua:81` 的「256 半径 / 480 伤害」与 `BlastDamagePlayer(...,256,480,...)` 一致；
    `:118` 的「每 0.4 秒嘀声」与 `NextBlip = CurTime()+0.4` 一致。
  - `prop_nail/cl_init.lua:27,220,229` 的 32~48 / 35% / 6~12 与对应 `math.random` 边界一致。
  - `prop_ffemitterfield/cl_init.lua:54,60` 的 30 发 / 1/3 秒与 `GetAmmo() < 30`、`(CurTime()-LastDamaged)*3` 一致。
  - `prop_zapper_arc/init.lua` 的 3 发 / 4.5 秒 / 105 单位 / 3 次跳跃与 `:39,49,57,73` 一致；
    `prop_zapper_arc_ex/init.lua` 的 500 / 0.1 秒 / 1 发 / 50 单位与 `:15,64,74,82,98` 一致。
  - `status_reaper` 的「持续 14 秒 / 每击杀 +7 秒上限 14 / 每层 +8%」与 `init.lua:38,27` 一致；
    层数确由武器侧递增（`weapon_zs_glock3.lua:119`、`weapon_zs_reaper.lua:176`），不是只写不读。
  - `status_confusion` 的「默认 10 秒」、`status_slow` 的「40%（×0.6）」、`status_spawnslow` 的「40%」、
    `status_frostshadeshield` 的 128 / 7 秒 / 18 腿伤 / 30 爆炸 / 12 秒 / 0.4 秒 / 15 点回血、
    `status_patientzero` 的 15% / 25% / 20% / 10% 均与代码一致。
- **特效**：
  - `gib_player.lua:19` 的 1/3 概率、4 种音效与 `math.random(3)==3`、`math.random(4)` 一致。
  - `hit_glass.lua` 的 32 个环形烟尘（`step=360/32`、`for i=1,360,step` 共 32 次）、12 火焰云、13~16 烟尘一致。
  - `shadedeflect.lua` 的随机 5 种音效、2 个粒子、2 倍缩放、2 秒寿命一致。
  - `hit_zeus.lua` 的 15 火花 / 6 光斑 / 8 电弧 / 4 倍速一致；`explosion_doomball` 的 6 / 80 / 8、
    `explosion_extinctionspore` 的 5 / 70 / 8、`hit_stone` 的 5 / 6~10 秒、`hit_shadestone` 的 8 / 4~8 秒、
    `hit_medical` 的 40 / 5 / 1.5 秒、`weapon_shattered` 的 30 片均一致。
  - `corrupted_teleport.lua:64` 的「36 扩张到 128」与同一 `128 - delta*92` 公式一致——正好反证
    `sigil_teleport` 的「收缩」是写反了。
- **跨文件默认值**：`status_bleed` 的 50 来自 `gamemode/sh_options.lua:1216`；第二轮「只写不读」教训后，
  本轮对 `TicksLeft`、`IsRising`、`Recoil` 类断言都做了全仓库读取点核对。

## 未覆盖范围（诚实说明）

本轮**没有**做到、也不能声称做到的：

- **没有逐行读完实体/武器全库**。武器侧只覆盖 7 个基类目录（29 文件）与 9 个按文件名匹配的
  `_boss` / `_ex` / `_r` 变体；`weapon_zs_gunturret_*`、500+ 个单件武器、`weapon_zs_base/` 的 25 个文件
  仍未系统审计（后者已在第二轮审过，但本轮没有重新逐条复核）。
- **实体侧**：`status_*` 93 个只细看约 24 个；`prop_*` 47 个只细看约 16 个；`projectile_*` 57 个只细看约 20 个。
  未看 `logic_*`、`env_*`、`info_*`、`point_*`、`func_*`、`trigger_*`、`dummy_*` 等家族。
- **`effects/`**：90 个文件只打开约 22 个；只审「数量 / 寿命 / 收缩-扩张 / 随机音效数 / 渲染状态复位」，
  没有逐个验证材质路径是否存在、`Material()` 是否成功、音效文件是否随包发货。
- **没有验证运行期行为**：所有结论都是静态代码事实，未起服务器、未跑 `tools/gmod-test/`、未截图。
- **没有审历史叙述**（「旧版如何」「以前 50 次」），也没有审性能数字、翻译文案与中文语病；
  翻译键只当行为证据使用。
- **没有系统审计 `docs/`**：只在本轮需要时引用代码；未改动 `docs/.vitepress/config.mts`、sidebar、
  `docs/features/`、前两份报告或任何生成物。
- **grep 限制**：模式扫描会漏掉纯英文注释、表格化注释与拆行表述；「约 N」「N 左右」这类模糊限定词
  一律按不改处理。

## 文档也需订正

本轮**未发现**既有 `docs/` 功能页结论与本次确认的代码事实冲突。说明：

- `docs/` 未被系统审计；本结论仅限「本轮核对到的代码事实」。
- 本轮订正的是基类/实体/特效注释。若后续按 bug 表修 `weapon_zs_basefood` 的幽灵血阈值或
  `status_medrifledefboost` 的 `applier`，需要同步检查 `docs/features/` 中与进食回复、医疗步枪减伤相关的描述；
  本轮未发现这些页面把上述数字写成功能结论，故不改。
- 按要求未改动 `docs/.vitepress/config.mts`、sidebar、功能页、`docs/audit/comment-drift.md`、
  `docs/audit/comment-drift-entities.md`。

## 复验与工作树说明

- 所有被改文件均通过仓库规定的 LuaJIT 语法检查：`luajit -bl <file> >/dev/null` 退出码 0
  （12 个文件：`weapon_zs_basefood/cl_init.lua`、`weapon_zs_basemelee/cl_init.lua`、
  `swep_construction_kit/glon.lua`、`prop_zapper_arc_ex/shared.lua`、`projectile_arrow_mini/cl_init.lua`、
  `projectile_arrow_zea/cl_init.lua`、`projectile_harpoon_te/init.lua`、`status_bleed/shared.lua`、
  `sigil_teleport.lua`、`hit_hunter.lua`、`flechette_charge.lua`、`death_shade.lua`）。**未使用** `luac`。
- 本次改动**只有注释行**，逐条 diff 已核对；未改任何 Lua 语句、字符串或代码顺序。
- 工作树在本次审计前已是脏的（`git status --porcelain` 含大量先于本轮的改动）。因此 `git diff --stat`
  会同时显示这些既有逻辑改动；本报告表格中的行号以**当前工作树**为准，不代表全部 diff 都是本轮产生的。
- 未 commit、未跑 `npm run build`、未触碰 4173 端口的预览服务。
