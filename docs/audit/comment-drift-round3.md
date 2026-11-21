# 注释漂移审计（第四轮：武器长尾）

> 审计时间：2026-10-26（Asia/Shanghai）
> 基线：`ab507ec` + 工作区未提交改动（工作树脏，见文末）
> 范围：`gamemodes/zombiesurvival/entities/weapons/` 中前三轮未覆盖的单文件武器与武器目录（约 530 个 Lua）
> 前几轮：`comment-drift.md`、`comment-drift-entities.md`、`comment-drift-round2.md`。**三份旧报告均未改动。**

## 范围与方法

本轮只做一件事：把武器长尾里「注释写的数字」与「同一文件的字段值」对撞。方法在上一轮基础上加了机器比对：

1. **候选收集**：扫描 `entities/weapons/**/*.lua`，抓含 `伤害 / 每发 / 单发 / 弹匣 / 备弹 / 颗 / 发` 且有数字的注释行，
   得到 **122 个文件、240 条候选注释**。
2. **机器对撞**：对每条候选，取同文件的 `Primary.Damage / MeleeDamage / NumShots / Delay / ClipSize /
   DefaultClip / MeleeRange / MeleeSize / Force`，先自动标出「注释数字 = 字段值 ×2 或 ÷2」的强候选
   （上一轮已确认 `1d7151a` 把伤害整体翻倍），再逐条回代码确认。
3. **人工复核**：对 240 条里的约 150 条逐条看代码上下文；剩下的是无数字、纯结构说明或翻译键，跳过。
4. **纪律**：只改注释；发现代码疑似 bug 只报告。跨文件断言（如「唯一声明处」「无消费者」）一律全仓库 grep。

## 结论摘要

| 项目 | 数量 |
|---|---|
| 扫描文件 | 570 个 Lua（`entities/weapons/**`） |
| 候选注释 | 240 条 / 122 个文件 |
| 逐条复核 | 约 150 条 |
| **确认不符** | **12 条 / 11 个文件** |
| 已订正注释 | 12 条（全部只改注释行） |
| 误报（不改） | 2 条 |
| 代码疑点（只报告） | 2 条 |

## 确认不符（已订正）

### A. 近战伤害仍是「翻倍前」的旧值（6 个文件）

与上一轮枪械伤害同源：`1d7151a` 把伤害翻倍，注释没跟上。这轮把近战长尾补齐。

| 文件:行 | 注释原值 | 代码事实 |
| --- | --- | --- |
| `weapon_zs_glassbottle.lua:46` | 40 伤害 | `MeleeDamage = 80` |
| `weapon_zs_keyboard.lua:52` | 35 伤害 | `MeleeDamage = 70` |
| `weapon_zs_ladel.lua:47` | 基础 34 × LabourTime | `MeleeDamage = 68 * GAMEMODE.LabourTime` |
| `weapon_zs_sawhack.lua:51` | 32 伤害 | `MeleeDamage = 64` |
| `weapon_zs_sledgehammer.lua:35` | 基础 75 × LabourTime | `MeleeDamage = 150 * GAMEMODE.LabourTime` |
| `weapon_zs_zeknife.lua:3` | 500 伤害 | `MeleeDamage = 1000` |

除伤害外，这几行的距离 / 判定尺寸 / 击退均与字段相符（55 / 1.9 / 100、48 / 0.875、52 / 1.25 等），只改数字。

### B. 枪械与倍率的零散漂移（5 个文件）

| 文件:行 | 注释原文 | 代码事实 |
| --- | --- | --- |
| `weapon_zs_magnum.lua:49` | 59 伤害 | `Primary.Damage = 118`（同 A 组，翻倍前旧值） |
| `weapon_zs_teslakatana.lua:151` | 「您可以修改 2.5 这个值」 | 下一行是 `damage = damage * 2` |
| `weapon_zs_hunter_bear.lua:147` | 设置 140 秒冷却 | `NextOverheat = CurTime() + 75` |
| `weapon_zs_hunter_bear.lua:150` | 设置 180 秒内伤害降低 | `WeakenUntil = CurTime() + 60`（降为 50%） |
| `weapon_zs_doomcrab/init.lua:54` | 内圈 112、外圈 22 | `BlastDamageEx(..., 112, 25)` 与 `(..., 22, 40)`；签名是 `(inflictor, attacker, pos, **radius**, damage)`，所以 112 是**外圈半径**、25 是伤害；22 才是内圈、40 是伤害 |

`weapon_zs_eraser.lua:80` 另有一条措辞订正：原件写「伤害随波次增长（每 15 波翻倍）」，
代码是 `dmg + dmg * GetWave()/15`（**线性**：15 波 +100%、30 波 +200%），已改为「每 15 波 +100%」。

## 误报（不改）

| 结论 | 为什么不是漂移 |
| --- | --- |
| `weapon_zs_hyena/shared.lua:36`「伤害降至 80%」 | 80 是百分比系数，不是伤害值；下一行 `Damage * 0.8` 与之一致 |
| `weapon_zs_evilknight.lua:21`「对非玩家目标改用 20 点伤害」 | 20 是分支内 `self.MeleeDamage = 20` 的临时值，不是主字段 32 |

## 代码疑点（只报告，未改）

1. **`weapon_zs_colossus.lua:157` 穿透上限疑似 off-by-one**。`SWEP.Pierces = 3`，但循环里
   `if i > self.Pierces - 1 then break end`，`i` 从 1 开始 → 只有前 **2** 个目标吃到伤害；
   文件头与循环注释都写「最多穿透 3 个目标」。最终弹道那发 `FireBulletsLua(..., 0, ...)` 伤害为 0。
   是「Pierces 语义应为命中数」还是「注释该写 2」，需要设计确认，本轮不改。
2. **`weapon_zs_firesword.lua:43` / `weapon_zs_firesword_x.lua:43` 分支描述与代码相反**。分支描述写
   「基础伤害提高」，代码却是 `wept.MeleeDamage = wept.MeleeDamage * 0.9`；旁边注释又说
   「默认为 1，若小于等于 1 则降低伤害」。三处口径不一致，属于玩法决策，本轮不改。

## 覆盖与未覆盖

- 已覆盖：武器单文件里**带数字断言**的注释（240 条候选的约 150 条）。
- 未覆盖：无数字的注释、`weapon_zs_base/`（第三轮已全量）、`_boss`/`_ex`/`_r` 变体里本轮未命中的文件。
- **仍未审**：`entities/entities/` 的 `status_*`（约 69 个未看）、`prop_*`（约 31 个）、`projectile_*`（约 37 个）、
  `logic_*`/`env_*`/`info_*`/`trigger_*`（基本没看）、`effects/`（90 个里约 22 个打开过）。
  这些留作下一轮；建议同样先跑「注释数字 vs 同文件字段」的机器对撞，再人工确认。

## 复验

- 11 个改动文件全部过 `luajit -bl <file> >/dev/null 2>&1`（退出码 0），**未使用** `luac`。
- 逐文件 `git diff --stat`：每个文件都是 1 行注释改动（`hunter_bear` 2 行），无代码行改动。
- 未起服务器、未跑 `tools/gmod-test/`；以上均为静态代码事实。
- 未 commit；工作树在本次之前已是脏的。
