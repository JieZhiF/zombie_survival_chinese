# NavMesh 与 FlowField（骨架 / 待补）

> **状态：骨架页**。本页仅列出 `gamemode/d3bot/` 中经核实的导航网格、编辑器、流场与寻路文件清单。

## 文件清单

| 职责 | 文件（相对 `gamemode/d3bot/`） |
| --- | --- |
| 导航网格核心 | `1_navmesh.lua`、`1_navmesh_cl.lua`、`1_navmesh_sv.lua` |
| 地图 NavMesh 编辑器 UI | `2_mapnavmeshui_cl.lua`、`2_mapnavmeshui_sv.lua` |
| 导航图与元数据 | `sv_navgraph.lua`、`sv_navmeta.lua` |
| 自动生成与校验 | `sv_navmesh_generate.lua`、`sv_navmesh_validate.lua` |
| 反向流场与寻路 | `sv_flowfield.lua`、`sv_path.lua` |

## 相关记忆

- [SourceNav 反向 FlowField 入边与 Area ID 键契约](/memory/2026-12-05#sourcenav-flowfield-incoming-and-id-key)
- [DEbot FlowField 下坡快路径与每 Tick A* 预算契约](/memory/2026-12-07#debot-flowfield-and-astar-budget)
- [导航网格按需自动释放：DATA 域不读取插件内文件](/memory/2026-11-21#navmesh-auto-release)

## 待补清单

- [ ] NavMesh 编辑器快捷键与保存/校验工作流
- [ ] FlowField 与 A* 混合寻路流程图
- [ ] 常见薄墙/台阶/门/梯子链路排查步骤
