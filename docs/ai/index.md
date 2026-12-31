# 机器人与导航（DEbot）总览

内置 DEbot 以单模扁平结构集成在 [`gamemode/d3bot/`][d3bot_dir]，覆盖僵尸与幸存者 AI 决策、双轨导航（`D3botNav` / `SourceNav`）、反向 `FlowField`、时间片协程调度、NavMesh 可视化编辑器与无头性能剖析。离线审查档案见 <a href="/reports/debot-zombie-ai-audit.html" target="_blank">DEbot 僵尸 AI 审计报告（HTML）</a>（24/24 项已修复，归档于 `docs/public/reports/debot-zombie-ai-audit.html`）。

- 导航网格、编辑器、FlowField 与排查细节见 [NavMesh 与 FlowField](/ai/navmesh)。

## 入口与装载顺序

ZSC 主模式通过 `loader.LoadDir(".")` 自动装载 [`sh_d3bot_bridge.lua`][bridge]，ULX 指令通过独立文件 [`ulx_zs_builtin_bot.lua`][ulx_entry] 转发，避免与外部 `addons/d3bot/` 产生 VFS 覆盖冲突。

```mermaid
flowchart LR
  A["sh_d3bot_bridge.lua"] --> B{"zs_builtin_bot = 1 且无外部 D3bot?"}
  B -- "否" --> C["自动让位 / 禁用内置"]
  B -- "是" --> D["d3bot/sh_boot.lua"]
  D --> E["azlib 引导 1_*/2_*"]
  D --> F["共享工具与客户端 UI / 多语言"]
  D --> G["服务端 AI 栈与剖析基准"]
```

- **外部让位条件**：`isExternalBotPresent()` 检测 `D3bot._Loaded == true` 或 `D3bot.MapNavMeshNetworkStr ~= nil`；外部 addon 的 `lua/autorun/d3bot.lua` 先于 gamemode 加载时会触发自动让位。
- **ULX 让位条件**：`ulx_zs_builtin_bot.lua` 检测到 `zs_builtin_bot = 0`、`D3bot._ULXLoaded` 或外部 `ulx/modules/sh/ulx_d3bot_module.lua` 存在时直接 `return`。
- **语言装载**：`sh_boot.lua` 会扫描 `d3bot/languages/d3bot_*.lua`，按 `sh_translate.lua` 规范在 `include` 前初始化全局 `LANGUAGE = {}`，写入 `translate.AddTranslation` 后置 `nil`。

## 组成文件

| 层 | 位置（相对 `gamemode/` 或 addon 根） | 职责 |
| --- | --- | --- |
| 启动桥接 | [`sh_d3bot_bridge.lua`][bridge] | `zs_builtin_bot` 开关、外部让位、`d3bot_scenario_run_*` 无空格别名、防线加载适配 |
| 单模引导 | [`d3bot/sh_boot.lua`][boot] | 经 `azlib.lua` 装载核心文件、注册 `D3bot.NetMsg`、加载多语言与双端模块 |
| ULX 入口 | [`lua/ulx/modules/sh/ulx_zs_builtin_bot.lua`][ulx_entry] | 转发装载 [`d3bot/ulx_d3bot_module.lua`][ulx_impl]，注册 `!human` 与 `!bot *` 指令 |
| 调度与共享工具 | `d3bot/sh_async.lua`、`sh_extend_entity.lua`、`sh_utilities.lua` | `D3bot.Scheduler` 时间片协程（默认每帧 1.5ms 预算）、兼容旧 `D3bot.Async.Run` |
| 配置与调试 | [`d3bot/sv_config.lua`][sv_cfg]、[`d3bot/sv_debug.lua`][sv_dbg] | `D3bot.*` 配置项、`d3bot_*` ConVar 双向同步、`D3bot.Debug.Cl` 客户端叠加层 |
| 世界缓存与职业特性 | [`sv_zs_worldcache.lua`][worldcache]、[`sv_zs_classtraits.lua`][classtraits] | 事件驱动缓存（路障/巢穴/印记/部署物/毒气/出生点）与动态僵尸职业特性表 |
| 战术导演 | [`sv_zs_director.lua`][director]、[`sv_zs_utilities.lua`][zs_util] | O(1) FlowField SmartSpawn、爬行者主从协调、防线伏击调度、倒地与 `ZSRescuing` 判断 |
| 玩家扩展 | [`sv_extend_player.lua`][ext_player] | `D3bot_UpdatePath`、`D3bot_ShouldRecomputePath`、`D3bot_UpdatePathProgress`、每 Tick A* 预算与缓存 |
| 角色处理器 | `d3bot/sv_zs_bot_handler/` | `supervisor.lua`、`handle.lua`、`basics.lua`、`node_metadata.lua`、`handlers/*.lua` |
| 导航与流场 | `d3bot/1_navmesh*.lua`、`2_mapnavmeshui_*.lua`、`sv_nav*.lua`、`sv_flowfield.lua`、`sv_path.lua` | 详见 [NavMesh 与 FlowField](/ai/navmesh) |
| 性能与基准 | [`sv_benchmark.lua`][bench]、[`sv_scenario_bench.lua`][scenario]、[`sv_mini_profiler.lua`][profiler] | 寻路微基准、三档负载对抗基准、无头函数级热点剖析 |
| 客户端界面 | [`cl_convars.lua`][cl_cv]、[`cl_ui.lua`][cl_ui]、`vgui/meshing_main.lua` | 导航编辑器深色侧栏与渲染开关 ConVar |

## 角色处理器职责表（`sv_zs_bot_handler/`）

`handle.lua` 启动时自动加载 `handlers/*.lua` 并通过 `D3bot.FindHandler(zombieClass, teamId)` 缓存匹配（非 Fallback 优先于 Fallback）。

| 模块 | 文件 | Fallback | 匹配条件 | 核心职责 |
| --- | --- | :---: | --- | --- |
| 人口与触发监管 | [`supervisor.lua`][supervisor] | — | 全局 `Think` | 维护僵尸/幸存者数量、`PreviouslyDied` 同步、节点 `DMGPerSecond` 与 `BotMod` 触发 |
| 生命周期分发 | [`handle.lua`][handle] | — | 全局 Hooks | `StartCommand`（拦截 `ZSDowned`/`IsFrozenFull`）、重生、死亡升爬行者、婴儿 Bot 回收、转职刷新 |
| 通用移动原语 | [`basics.lua`][basics] | — | 公共库 | `Walk` / `WalkAttackAuto` / `PounceAuto` / `WalkAimShoot`、`TryInteractDoor`、`ScanBarricadeOnHindrance`、`UpdateStuckRecovery` |
| 战术热度元数据 | [`node_metadata.lua`][nodemeta] | — | 公共库 | 节点/连线 `ZombieDeathFactor`、`ZombieDeathCost`（上限 1200、指数衰减 ×0.85） |
| 通用僵尸 | [`handlers/undead_fallback.lua`][h_undead] | 是 | `TEAM_UNDEAD` | `ClassTraits` 技能驱动、加权目标分流（救人者 2.5×）、伏击、分层卡死脱困与 Boss 邻点传送 |
| 血肉爬行者 | [`handlers/undead_fleshcreeper.lua`][h_fc] | 否 | `Flesh Creeper` | 9 态 FSM、ZS 规则一致选址、`Scheduler` 时间片搜点、≤28u 建/修巢穴、主从协作、768u 保护判定、`IN_RELOAD` 跃进 |
| 猎头蟹系 | [`handlers/undead_headcrab.lua`][h_crab] | 否 | `Headcrab` 或 `crab` 特性 | 扑击前摇与角度收敛、钻地回血（<50% 血且远离人类）、毒蟹/刺蟹 `Attack2` 远程喷吐 |
| 鬼火系 | [`handlers/undead_wisp.lua`][h_wisp] | 否 | `Wil O' Wisp`、`Cool Wisp` 或 `wisp_fly` | 纯 3D 飞行（`Jump` 上升 / `Duck` 下降），仅真实爆波半径内（52u/59u）引爆 |
| 乌鸦 | [`handlers/undead_crow.lua`][h_crow] | 否 | `Crow` | 受 `D3bot.DisableBotCrows`（默认 `true`）控制；启用时 3D 滑翔盘旋 |
| 幸存者（人类） | [`handlers/survivor_fallback.lua`][h_surv] | 是 | `TEAM_SURVIVOR` | 武器评分与补弹、救倒地队友、边走边打拉扯、按 `IN_ZOOM` 穿障、守防线/印记与撤离 |
| 赎罪者 | [`handlers/redeemer.lua`][h_redeem] | 是 | `TEAM_REDEEMER` | 完整委托至 `Survivor_Fallback` |

## 服务端 ConVar 与 `!debugmenu`

以下 ConVar 在 [`sh_debugregistry.lua`][debugreg] 登记，可通过 `!debugmenu` 或服务端控制台实时修改（`zs_builtin_bot` 需切图生效）。

| ConVar | 默认值 | 范围 | 说明 |
| --- | --- | --- | --- |
| `zs_builtin_bot` | `1` | `0/1` | 启用 ZSC 内置机器人（复制 ConVar，改后切图生效） |
| `d3bot_enabled` | `1` | `0/1` | 运行时总开关，控制 AI 主循环与人口调度 |
| `d3bot_survivors_enabled` | `0` | `0/1` | 允许生成并接管幸存者（人类阵营）机器人 |
| `d3bot_smartspawn` | `1` | `0/1` | 启用基于 FlowField 距离场的僵尸智能选点重生 |
| `d3bot_debug_ai` | `0` | `0/1` | 输出详细服务端 AI 诊断日志 |
| `d3bot_zombies_mod` | `0` | 整数 | 在基础僵尸公式上额外增减的僵尸 Bot 数量 |
| `d3bot_scheduler_budget_ms` | `1.5` | `0.2–10.0` | `D3bot.Scheduler` 时间片协程每帧最大 CPU 预算（ms） |
| `d3bot_flowfield_interval` | `1.0` | `0.3–5.0` | FlowField 基础刷新周期（秒；人类跨节点时最快 0.5s 触发） |
| `d3bot_blacklist_ttl` | `25` | `5–300` | 黑名单导航边自动过期时间（秒） |
| `d3bot_stuck_suicide` | `1` | `0/1` | 允许普通僵尸在长时间严重卡死后自动自杀重刷 |
| `d3bot_stuck_suicide_sec` | `15` | `5–120` | 严重卡死触发自杀重刷或 Boss 邻点传送超时秒数 |
| `d3bot_objective_split_pct` | `25` | `0–80` | 僵尸重选目标时分流攻击部署物/未腐化符印的权重占比（%） |
| `d3bot_scenario_profile_sec` | `10` | `>=0` | 场景基准 Phase 1 结束后追加的剖析窗口秒数（`0` 关闭） |

> 另有一组三档场景负载 ConVar：`d3bot_scenario_{low,medium,high}_{survivors,zombies,wave,duration,bosses}`（定义于 [`sv_scenario_bench.lua`][scenario]），默认档位见下文基准测试节。

## 网络消息（`NET_MSG`）

定义于 [`gamemode/net_messages.lua`][netmsg]，并在 `sh_boot.lua` / `1_navmesh_sv.lua` 兜底注册。

| 常量 | 字符串 | 方向 | 用途 |
| --- | --- | --- | --- |
| `D3BOT_NAVMESH` | `D3bot Map NavMesh` | 服务端 → 客户端 | 全量导航网格压缩分片同步（48 KB/片、0.05s 间隔） |
| `D3BOT_NAVMESH_DELTA` | `D3bot Map NavMesh Delta` | 服务端 → 客户端 | 增量元素/地图参数更新（`set_item` / `del_item` / `set_map_param`） |
| `D3BOT_DEBUG_PATH` | `D3bot Debug Path` | 服务端 → 客户端 | 寻路调试折线坐标同步 |
| `D3BOT_NAVMESH_EDITOR_CMD` | `D3bot NavMesh Editor Cmd` | 客户端 → 服务端 | 编辑器操作、撤销重做、准星提示与 UI 模式（严格 `SuperAdmin` 鉴权） |
| `D3BOT_NAVMESH_EDITOR_STATE` | `D3bot NavMesh Editor State` | 服务端 → 客户端 | 编辑器状态、Draft/Live 计数、选区与撤销栈同步 |
| `D3BOT_NAVMESH_DEBUG_OVERLAY` | `D3bot NavMesh Debug Overlay` | 服务端 → 客户端 | 按需下发 Live 流场、黑名单与死亡热区叠加层 |
| `D3BOT_NAVMESH_VALIDATE` | `D3bot NavMesh Validate` | 服务端 → 客户端 | 网格质检报告同步 |

## 常用指令（ULX 与控制台）

### 玩家与管理员 ULX 指令

| 指令 | 权限 | 说明 |
| --- | --- | --- |
| `!human` | 所有人 | 僵尸自赎为人类（受 `IsSelfRedeemEnabled`、`SelfRedeemWaveMax` 与递增冷却约束） |
| `!botmod <n>` | Admin | 等同调整 `D3bot.ZombiesCountAddition` |
| `!killnests` / `!waveduration100h` | Admin | 清除全部巢穴 / 将当前波次延长 100 小时 |
| `!bot kickbot <名>` / `kickzombies` / `kickallbots` | SuperAdmin | 踢出指定 / 僵尸 / 全部 Bot |
| `!bot protectbot <名>` / `unprotectbot <名>` / `listprotected` | SuperAdmin | 保护 Bot 免受自动人口平衡踢出 |
| `!bot forceclass <职业名>` | Admin | 强制所有僵尸 Bot 死亡后切换至指定职业 |
| `!bot control` / `uncontrol <玩家>` | SuperAdmin | 接管或释放指定玩家/Bot 的 DEbot 控制 |
| `!bot viewmesh` / `editmesh` / `hidemesh`（及 `*spec`） | SuperAdmin | 进入预览/编辑/隐藏导航网格（`*spec` 为漫游视角） |
| `!bot savemesh` / `publishmesh` / `reloadmesh` / `validatemesh` / `generatemesh` | SuperAdmin | 网格保存、发布 Live、重载、质检、生成 |
| `!bot viewpath` / `debugpath` / `resetpath` | SuperAdmin | 可视化寻路结果（仅 `D3botNav`） |
| `!bot spawnprop` / `extraprop` / `saveextraprops` 等 | Admin | 额外道具管理（上限 64 个） |

### SmartSpawn 诊断命令

- `d3bot_smartspawn_test`：试算一次 SmartSpawn 选点与距离。
- `d3bot_smartspawn_list`：列出全部巢穴、出生点、毒气点、Boss 出生点及 FlowField 距离。
- `d3bot_smartspawn_debug [0/1]`：切换 SmartSpawn 调试日志。

## 性能基准与热点剖析

三套工具相互独立，均支持从服务端控制台（`0` 真人）或由 `SuperAdmin` 调用；报表因 GMod `file.Write` 白名单拦截 `.md`，统一写为 `.json` 与 `.md.txt`。

| 工具 | 文件 | 命令 | 输出目录（`garrysmod/data/` 下） |
| --- | --- | --- | --- |
| 寻路核心微基准 | [`sv_benchmark.lua`][bench] | `d3bot_benchmark`、`d3bot_benchmark_save` | `d3bot/benchmark/<map>_<navmesh>.txt`（按 median ±20% 判 `PASS` / `IMPROVED` / `REGRESSION`） |
| 三档负载场景基准 | [`sv_scenario_bench.lua`][scenario] | `d3bot_scenario_run <low、medium、high、all> [时长s] [种子] [剖析s]`<br>`d3bot_scenario_run_low` / `_medium` / `_high`<br>`d3bot_scenario_status`、`d3bot_scenario_stop`<br>`d3bot_scenario_compare <A> <B>`、`d3bot_scenario_save_cade` | `d3bot/benchmarks/scenarios/<map>_<tier>_<ts>.(json、md.txt)` |
| 独立 Mini Profiler | [`sv_mini_profiler.lua`][profiler] | `d3bot_profile_run [时长s] [标签]`、`d3bot_profile_status`、`d3bot_profile_stop` | `d3bot/benchmarks/profiles/<map>_<tag>_<ts>.(json、md.txt)` |

场景基准默认三档配置（需先用 `d3bot_scenario_save_cade` 或 `zs_savenails` 保存地图防线到 `data/zs_nailplacer/maps/<map>.json`）：

- **low**：4 人类 Bot vs 8 僵尸 Bot，第 1 波，90s，0 Boss。
- **medium**：8 人类 Bot vs 16 僵尸 Bot，第 3 波，120s，0 Boss。
- **high**：12 人类 Bot vs 24 僵尸 Bot，第 5 波，120s，2 Boss。

> 场景基准采用**两阶段隔离采样**：Phase 1 关闭 `debug.sethook` 在满血 JIT 下采集真实帧时（P50/P95/P99、GC 内存与战斗事件）；Phase 2 再开启 Mini Profiler（按 `SysTime()` 墙钟计时）采集 Self/Inclusive 热点与子系统占比，避免 hook 关 JIT 污染帧时。

## 自动化测试

统一测试入口见 [自动化测试](/ops/testing)。DEbot 专属用例：

- **L0 纯逻辑（LuaJIT）**：
  - `tools/gmod-test/pure/23_debot_ai_nav.lua`：黑名单 TTL、加权目标分流、`ZSRescuing`、卡死脱困、SourceNav 反向 FlowField 与转换器
  - `tools/gmod-test/pure/24_debot_naveditor.lua`：30 步撤销重做、备份轮转、Draft/Live 分离、网格/贴地吸附、单向边、批量操作与权限
  - `tools/gmod-test/pure/25_debot_zombie_p0.lua`：10 项 P0 修复回归
  - `tools/gmod-test/pure/26_debot_zombie_p1.lua`：11 项 P1 修复回归
  - `tools/gmod-test/pure/27_debot_zombie_p2.lua`：3 项 P2 修复回归
- **L2 隔离服无头断言**：`tools/gmod-test/harness/lua/gamemodes/zombiesurvival/gamemode/tests/07_debot.luatest`。

## 排查与坑

1. **外部 `addons/d3bot` 覆盖内置 DEbot**：若改动不生效或 L2 `07_debot.luatest` 失败，先确认 `garrysmod/addons/d3bot` 已移至 `addons/_disabled_addons/`，否则 `sh_d3bot_bridge.lua` 会自动让位。
2. **禁止放入 `lua/d3bot/` 或同名 `ulx_d3bot_module.lua`**：必须留在 `gamemode/d3bot/` 与独立文件名 `ulx_zs_builtin_bot.lua`，以免按字母序覆盖外部插件。
3. **服务端禁用 `ZSDowned.GetRescuing`**：该函数仅客户端定义，服务端统一走 `D3bot.Director.IsRescuing(pl)` 读取 `pl.ZSRescuing`。
4. **波次解锁禁止双乘**：ZS 注册职业时已预乘总波次，`sv_zs_classtraits.lua` 直接比较 `GAMEMODE:GetWave() >= CLASS.Wave`。
5. **多 Bot 定时器禁拼 `SteamID64()`**：GMod 中所有 Bot 的 `SteamID64()` 相同，按玩家命名定时器必须使用 `EntIndex()`。
6. **`file.Write` 拦截 `.md`**：基准与剖析报告统一落盘为 `.md.txt` 和 `.json`。
7. **`WorldCache` 白名单与移动表复用**：新增可攻击部署物须同步加入 `sv_zs_worldcache.lua` 白名单；调用 `Walk` / `WalkAttackAuto` / `PounceAuto` 在 `result == false` 时 `actions` 为 `nil`，切勿直接解引用。

## 相关记忆

- [DEbot 绕墙能力一致、卡门后路障优先与低矮台阶起跳契约](/memory/2026-12-07#debot-door-barricade-and-wall-routing)
- [DEbot FlowField 下坡快路径与每 Tick A* 预算契约](/memory/2026-12-07#debot-flowfield-and-astar-budget)
- [DEbot `WorldCache` 精确白名单、`StartCommand` 复用表与 SourceNav 阻塞缓存契约](/memory/2026-12-07#debot-hotpath-invariants)
- [DEbot 黑名单边 TTL 与门实体不拉黑契约](/memory/2026-12-05#debot-blacklist-ttl-and-doors)
- [启用 ZSC 内置 DEbot 时需移除外部 addons/d3bot](/memory/2026-12-05#builtin-debot-external-override)
- [ZSC 内置机器人单模结构与外部机器人零冲突切换](/memory/2026-11-21#builtin-debot-single-mode)
- [ZSC 与内置 DEbot 跨模块契约对齐](/memory/2026-11-21#zs-bot-contract-alignment)
- [LuaJIT `debug.sethook` 根尾调用栈饱和与两阶段无污染剖析](/memory/2026-11-21#luajit-sethook-root-tailcall)

[d3bot_dir]: https://github.com/JieZhiF/zombie_survival_modified_edition/tree/main/gamemodes/zombiesurvival/gamemode/d3bot
[bridge]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_d3bot_bridge.lua
[boot]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sh_boot.lua
[ulx_entry]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/lua/ulx/modules/sh/ulx_zs_builtin_bot.lua
[ulx_impl]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/ulx_d3bot_module.lua
[sv_cfg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_config.lua
[sv_dbg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_debug.lua
[worldcache]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_worldcache.lua
[classtraits]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_classtraits.lua
[director]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_director.lua
[zs_util]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_utilities.lua
[ext_player]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_extend_player.lua
[supervisor]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/supervisor.lua
[handle]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handle.lua
[basics]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/basics.lua
[nodemeta]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/node_metadata.lua
[h_undead]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/undead_fallback.lua
[h_fc]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/undead_fleshcreeper.lua
[h_crab]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/undead_headcrab.lua
[h_wisp]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/undead_wisp.lua
[h_crow]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/undead_crow.lua
[h_surv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/survivor_fallback.lua
[h_redeem]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_zs_bot_handler/handlers/redeemer.lua
[bench]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_benchmark.lua
[scenario]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_scenario_bench.lua
[profiler]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_mini_profiler.lua
[cl_cv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/cl_convars.lua
[cl_ui]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/cl_ui.lua
[debugreg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
