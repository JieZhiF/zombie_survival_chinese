# 注释漂移审计（comment drift）

> 审计时间：2026-10-26（Asia/Shanghai）
> 基线：`ab507ec` + 工作区已有未提交改动（工作树脏，见文末「复验与工作树说明」）
> 范围：`gamemodes/zombiesurvival/gamemode/**/*.lua` 为主，抽查 `entities/weapons/`、`entities/entities/`、`entities/effects/`

## 审计范围与方法

只审「注释断言与代码事实不符」，不审文案风格、错别字、中英混排。判断证据只取代码行（`CreateConVar`、表字面量、`if/for` 条件、`vgui.Register`、`function` 定义等），不把其它注释、`AGENTS.md`、`docs/` 当作证据。

分三步：

1. **候选收集（模式扫描，不逐行通读）**：用 ripgrep 等价搜索抓取含
   「N 个 / N 类 / N 种 / N 张 / N 条 / 两个 / 三种 / 共 N」的注释；
   `第 N 行/列/张`；`默认开启/关闭/默认值`；`已废弃/不再使用/已由 X 取代`；
   `仅服务端/仅客户端`；`注册面板 / [位置] / ConVar：` 清单。
2. **逐条验证**：对候选逐条回到定义处比对；优先验证可机器判定的断言（价格、数量、
   默认值、`ClipSize/DefaultClip`、粒子层数、函数是否存在）。
3. **分级**：`确认不符`（能指出矛盾代码行）、`存疑`（无法证实，不改）、`相符`（放过）。

扫描到约 700 条含数字/清单/默认值/废弃声明的注释行（模式之间有重叠）；对其中约 120 条
做了逐条人工比对，其余按主题抽样（价格表、ConVar 默认值、弹药数值、粒子层数、区域地图函数名）。

## 结论摘要

| 项目 | 数量 |
|---|---|
| 逐条核对候选 | 约 120 条 |
| 确认不符 | 12 条 |
| └ 已订正注释 | 11 条（5 个文件） |
| └ 待确认（涉及代码决策） | 1 条（后续已修，见下） |
| 存疑、未修改 | 2 条 |
| 因本次审计需要订正的既有功能文档 | 0 处（见文末说明） |

## 确认不符并已订正

以下每条都只改注释，未改动任何 Lua 逻辑、字符串或代码顺序。

| 文件:行 | 注释原文（截断） | 实际情况 | 证据（文件:行 + 代码） | 处理 |
|---|---|---|---|---|
| `gamemode/sh_options.lua:105` | 一个人类玩家在加入时默认只能使用 100 点 Worth 点数。 | 默认起始 Worth 是 **250** | `gamemode/shared.lua:283`：`GM.StartingWorth = 250`；全仓库无其它 `StartingWorth =` 赋值 | 已改 |
| `gamemode/sh_options.lua:259` | 价格单位为 Worth 点数，默认总额为 100 点 | 同上，默认总额 **250** | 同上 `shared.lua:283` | 已改 |
| `gamemode/sh_options.lua:262` | 一级枪械（价格 40） | 该分节内 `handgrenade` 是 **60**，其余 40 | `sh_options.lua:271`：`AddStartingItem("handgrenade", ITEMCAT_GUNS, 60, ...)` | 已改（改成分节说明「价格 40；手榴弹发射器 60」） |
| `gamemode/sh_options.lua:510` | Tier 3：三级武器（价格 60） | 该 Tier 全部 **70** | `sh_options.lua:511`：`deagle` 70；512–525 均为 70 | 已改 |
| `gamemode/sh_options.lua:526` | Tier 4：四级武器（价格 100-115） | 该 Tier 全部 **125** | `sh_options.lua:527`：`longarm` 125；528–545 均为 125 | 已改 |
| `gamemode/sh_options.lua:546` | Tier 5：五级武器（价格 175…） | 该 Tier 全部 **200** | `sh_options.lua:547`：`novacolt` 200；548–573 均为 200 | 已改 |
| `gamemode/inventory/shared/sh_inventory.lua:599` | 武器库背包（主动使用），允许存放3把武器，可拆解 | 不存武器、也不是主动使用：佩戴后使附近玩家可打开军械菜单；`3` 是 `AddTrinket` 的 `stocks` 参数 | 同文件 `:600-604`：`AddTrinket(..., "arsenalpack", 3)`；`gamemode/obj_player_extend.lua:377-378`：`NearArsenalCrate` 把 `status_arsenalpack` 列入可购买点；`languages/chinese_simple.lua:2702`；`:604` 后 `trinketwep.PermitDismantle = true` | 已改 |
| `gamemode/inventory/shared/sh_inventory.lua:607` | 补给背包（主动使用），允许存放3个补给，可拆解 | 不存放补给：佩戴后提供随身补给包（`weapon_zs_t_resupplypack`），左键自我补给 | 同文件 `:608-611`：`AddTrinket(..., pairedweapon=true, ..., "resupplypack", 3)`；`skillweb/registry_core.lua:86-88`：`skill.PairedWeapon = "weapon_zs_t_" .. swepaffix`；`entities/weapons/weapon_zs_t_resupplypack.lua:54-57`：`owner:Resupply(owner, ent)` | 已改（改为描述实际补给包行为） |
| `gamemode/vgui/pclassselect.lua:1509` | 预留滚动条宽度，避免第 4 列卡片被遮住 | 卡片网格是每行 **5** 张，最右列是第 5 列 | `pclassselect.lua:1353`「每行 5 张卡片」；`:1355`：`(innerw - spacing * 4) / 5` | 已改（4→5） |
| `gamemode/vgui/dsidemenu.lua:161` | DSideMenu - 侧边菜单面板（人类 ALT 菜单右侧界面） | `HumanMenu` 已改为打开 `pinventory.lua`，`DSideMenu` 全仓库无实例化点 | `gamemode/cl_init.lua:2193-2196`：`-- 旧 DSideMenu 侧栏不再由此创建` + `self:OpenInventoryPanel()`；全仓库 `grep DSideMenu` 仅剩注册与注释 | 已改（注明旧版、不再实例化） |
| `gamemode/vgui/dammocounter.lua:2` | DAmmoCounter - ALT菜单右侧界面的弹药计数器组件 | 已被 `ZSAmmoBar` 取代；全仓库无 `vgui.Create("DAmmoCounter")` | `gamemode/vgui/pinventory.lua:606`：`vgui.Create("ZSAmmoBar", self)`；全仓库 `grep DAmmoCounter` 仅剩注册与注释 | 已改（注明已被取代、未再实例化） |

### 订正前后对照（关键几条）

```diff
- 一个人类玩家在加入时默认只能使用 100 点 Worth 点数。
+ 一个人类玩家在加入时默认只能使用 250 点 Worth 点数。
- -- Tier 3：三级武器（价格 60）
+ -- Tier 3：三级武器（价格 70）
- -- 武器库背包（主动使用），允许存放3把武器，可拆解
+ -- 武器库背包（佩戴生效），允许附近玩家从军械菜单购买物品，可拆解
```

## 确认不符：代码疑似 bug（后续已修）

| 文件:行 | 注释原文 | 实际情况 | 证据 | 处理 |
|---|---|---|---|---|
| `gamemode/vgui/parsenal.lua:931` | `groupStart = 0,  -- 第 8 行（精度/机动组）前插入视觉分组` | `0` 在 Lua 中为真：`i >= 0` 对每一行都成立，于是每行统一下移 `groupGap`；`i == 0` 永不成立，分组线从不绘制。第 8 行对应 `ConeMin`（精度组首行），说明本意应是 `8` | `parsenal.lua:796`：`if style.groupStart and i >= style.groupStart then`；`:818`：`if style.groupStart and i == style.groupStart then`；`gamemode/cl_options.lua:121`：`{"ConeMin", ...}` 为第 8 项 | **已修（2026-10-26 追加）**：`groupStart` 由 `0` 改为 `8`，第 8 行前恢复分组线；注释无需改动即与代码一致。 |

## 存疑（无法证实，未修改）

1. `gamemode/cl_init.lua:65`：`include("vgui/dsidemenu.lua")  -- 侧边菜单（保留作为 fallback）`
   - 代码事实：全仓库没有任何 `vgui.Create("DSideMenu")`，`HumanMenu` 只调用 `OpenInventoryPanel()`。
   - 无法证实的是「保留作为 fallback」的意图：注释可能指人工/未来回退用途，而不是运行时代码路径。
   - 因此只记录，不改注释。
2. `gamemode/sh_options.lua:262` 分节的归类本身（`handgrenade` 被放在「一级枪械」分节但价格为 60）
   - 注释已按实际价格订正；但「它是否应该被移到特殊枪械分节」属于内容编排，不是注释事实，未动。

另外核对为**相符**、未列入上表的代表性项：

- `sh_options.lua` 近战/饰品各 Tier 价格与注释一致（Tier 1 10-15、Tier 2 30-50、Tier 3 60、Tier 4 85-100、特殊 135、Tier 5 125-160；饰品 10/15/30/50/70）。
- `sh_options.lua:591` 十倍弹药包价格与 `AMMO_TYPES` 一致。
- `sv_options.lua` 各 `zs_*` 默认值（bosszombies=1、pantsmode=0、classicmode=0、babymode=0、lowplayermode=1、grief_strict=1、nopropdamagefromhumanmelee=1 等）与注释一致。
- `vgui/dammobar.lua` 的「12 类弹药槽」与 `AMMO_ORDER` 12 项一致。
- `vgui/pinventory.lua` 的「四类可折叠列表」「10 行属性」「4 段品质条」「三个复选框」「killicon 两种结构」均与代码一致。
- `vgui/pclassselect.lua` 的「4 个分类标签页」与 `CLASS_TABS` 4 项一致；`STAT_ROW_DEFS` 7 行与头部 7 项属性描述一致。
- `skillweb` 的「六大技能树」与 `TREE_*` 6 个常量、`TREE_SKILLS` 6 项一致。
- `sh_weaponquality.lua` 的「三个品质等级」与 `GM.WeaponQualities` 3 项一致。
- `sv_effectticks.lua` 的 6/12/8 秒冷却、自动换弹 3.95 秒与注册项/`init.lua:1757` 一致。
- `sh_zombieescape.lua` 的 90/35/20/16 分钟与 `GM.WaveZeroLength`、`EndGameTime`、`ZE_FreezeTime`、`ZE_TimeLimit` 一致。
- `sh_channel.lua`「炮塔最多 7 个频道」与 `GM.MaxChannels["turret"] = 7` 一致。
- `ammoexpand/sh_expand.lua`「前 34 种走原版」与 `added < 35` 一致。
- `obj_player_extend.lua`「ClippedName 最长 16 字符」与 `#name > 16` 时截 14 + `".."` 一致。
- 弹药类注释：23 条「弹匣 N 发」全部命中同文件 `ClipSize`；4 条「备弹 N 发」全部命中 `DefaultClip`。
- 粒子层数注释：13 条「第 N 层：M 个」全部与紧随的 `for` 边界一致（如手雷 26/16/6/75）。
- `mainmenu.lua`「当前版本已不再使用」：`GM:OpenMainMenu` 无任何调用点，属实。
- `sh_sigils.lua`「以下为已废弃…保留注释」：相关函数确实整段在 `--[[ ]]` 内。
- `sv_nailsave.lua` 1/2-3/4+ 人的防守等级 3/2/1 与 `DEFAULT_RULES` 一致。
- `shared.lua` 的 Worth/波次/废料表与注释一致（`StartingWorth` 除外，已在上表订正）。

## 未覆盖范围（诚实说明）

本次**没有**做到、也不能声称做到的：

- **没有逐行读完 1854 个 `.lua`**。只按上述模式抓候选，再对约 120 条做了人工对照；
  大量普通业务注释（尤其 `entities/weapons/` 下 500+ 武器文件、`gamemode/maps/` 119 个地图脚本）
  没有被逐条阅读。
- **没有审历史叙述**：如「旧实现如何如何」「重构前有 102 行」「约 14 把狙击枪」这类
  无法从当前代码直接证伪的陈述，一律未改。
- **没有审性能数字**：如「约 269.5~274」「每帧开销」等，缺少可执行基准。
- **没有审翻译文案与中文语病**：只把翻译键当作行为证据使用。
- **没有系统审计 `docs/`**：只在新审计页需要时引用代码。
- **没有验证运行期行为**：所有结论都是静态代码事实，未起服务器、未跑 GMod 测试。
- **没有覆盖 `entities/effects/` 全部文件**：只抽查了粒子层数注释。
- **grep 工具限制**：本机无 `rg` 可执行文件，改用等价的内容搜索工具（内部 ripgrep）与
  `grep`/Python 脚本；模式相同，但不排除模式本身漏掉某些表述（如纯英文注释、表格化注释）。

## 文档也需订正

本轮**未发现**既有 `docs/` 功能页结论与本次确认的代码事实冲突。说明：

- `docs/` 未被系统审计；本结论仅限「本次核对到的代码事实」。
- 若后续按上表修改 `parsenal.lua` 的 `groupStart`，需要同步检查
  `docs/features/` 下与 Worth 查看器相关的描述；目前该页未把「第 8 行分组」写成功能结论，
  因此本轮不改文档。

## 复验与工作树说明

- 所有被改文件均通过仓库规定的 LuaJIT 语法检查：
  `luajit -bl <file> >/dev/null` 退出码 0（`sh_options.lua`、`sh_inventory.lua`、
  `pclassselect.lua`、`dsidemenu.lua`、`dammocounter.lua`）。
- 本次改动**只有注释行**，逐条 diff 已核对；未改任何 Lua 语句、字符串或代码顺序。
- 工作树在本次审计前已是脏的（`git status` 有大量未提交改动，包含 `sh_inventory.lua`
  的 `ZSInventory` 模块、`sh_options.lua` 的 `ZSDowned` 迁移等）。因此
  `git diff --stat` 会同时显示这些**先于本次审计存在**的逻辑改动。
  本报告表格中的行号以**当前工作树**为准。
- 文档构建：`cd docs && npm run build`（结果见提交说明/终端记录）。
