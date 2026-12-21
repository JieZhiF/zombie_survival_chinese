# 机器人与导航（DEbot）总览（骨架 / 待补）

> **状态：骨架页**。本页汇总内置 DEbot 的入口文件、相关开发记忆与静态审计报告；详细架构图与调参指南待后续回填。

## 专题与报告

| 资源 | 状态 | 说明 |
| --- | --- | --- |
| [NavMesh 与 FlowField](/ai/navmesh) | 骨架 / 待补 | 导航网格编辑、反向流场、寻路与校验文件索引 |
| <a href="/reports/debot-zombie-ai-audit.html" target="_blank">DEbot 僵尸 AI 审计报告（HTML）</a> | 静态归档 | 自仓库根目录迁入的离线 HTML 报告（`docs/public/reports/debot-zombie-ai-audit.html`） |

## 入口与组成文件

| 层 | 位置 | 备注 |
| --- | --- | --- |
| 内置模块目录 | [`gamemode/d3bot/`][d3bot_dir] | DEbot 单模内置目录（含语言、名字、处理器、导航与基准脚本） |
| 桥接层 | [`gamemode/sh_d3bot_bridge.lua`][bridge] | 与 ZSC 主模式的桥接逻辑 |
| 启动入口 | [`gamemode/d3bot/sh_boot.lua`][boot] | 模块引导 |
| 服务端配置与调试 | [`sv_config.lua`][sv_cfg] / [`sv_debug.lua`][sv_dbg] | 待补：开关、预算与调试命令清单 |
| 僵尸/幸存者处理器 | `gamemode/d3bot/sv_zs_bot_handler/` | `basics.lua`、`handle.lua`、`handlers/` |

## 相关记忆

- [DEbot 绕墙能力一致、卡门后路障优先与低矮台阶起跳契约](/memory/2026-12-07#debot-door-barricade-and-wall-routing)
- [DEbot FlowField 下坡快路径与每 Tick A* 预算契约](/memory/2026-12-07#debot-flowfield-and-astar-budget)
- [DEbot `WorldCache` 精确白名单、`StartCommand` 复用表与 SourceNav 阻塞缓存契约](/memory/2026-12-07#debot-hotpath-invariants)
- [DEbot 黑名单边 TTL 与门实体不拉黑契约](/memory/2026-12-05#debot-blacklist-ttl-and-doors)
- [启用 ZSC 内置 DEbot 时需移除外部 addons/d3bot](/memory/2026-12-05#builtin-debot-external-override)
- [ZSC 内置机器人单模结构与外部机器人零冲突切换](/memory/2026-11-21#builtin-debot-single-mode)

## 待补清单

- [ ] `zs_builtin_bot` 等 ConVar 开关与外部 `addons/d3bot` 冲突排查说明
- [ ] `sv_zs_bot_handler/` 各角色处理器职责表
- [ ] 性能基准（`sv_benchmark.lua` / `sv_scenario_bench.lua` / `sv_mini_profiler.lua`）使用方式

[d3bot_dir]: https://github.com/JieZhiF/zombie_survival_chinese/tree/main/gamemodes/zombiesurvival/gamemode/d3bot
[bridge]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_d3bot_bridge.lua
[boot]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sh_boot.lua
[sv_cfg]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_config.lua
[sv_dbg]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_debug.lua
