# NavMesh 与 FlowField

DEbot 通过统一多态适配层 [`sv_navgraph.lua`][navgraph]（`D3bot.NavGraph`）同时兼容手工编辑的 **D3botNav** 与 Valve 原生 **SourceNav**（`.nav`），上层 `FlowField`、A*、编辑器与战术逻辑不再直接耦合单一底层网格格式。

## 组成文件

| 职责 | 文件（相对 `gamemode/d3bot/`） | 核心作用 |
| --- | --- | --- |
| 网格数据结构与薄墙检测 | [`1_navmesh.lua`][nm_core] | `D3Navmesh`、256u 空间哈希网格、参数白名单 `D3bot.Params.Correct`、`IsBrushWallBetween` |
| 服务端存取与 Draft/Live | [`1_navmesh_sv.lua`][nm_sv] | 自动释放内置网格、30 步撤销栈、5 份滚动备份、分片压缩同步、`PublishDraftToLive` |
| 客户端渲染与缓存 | [`1_navmesh_cl.lua`][nm_cl] | 接收全量/增量网格并维护绘制几何 |
| 统一图适配层 | [`sv_navgraph.lua`][navgraph] | `GetNodeKey`、`GetEdgeKey`、`ForEachNeighbor`、`ForEachIncoming`、`IsNodeBlocked` |
| SourceNav 元数据 | `sv_navmeta.lua` | 为原生 `CNavArea` 挂接扩展参数与元数据 |
| 反向流场 | [`sv_flowfield.lua`][flowfield] | 多源反向 Dijkstra（人类 + 未腐化符印），O(hops) 提取下坡路径 |
| A* 与黑名单 | [`sv_path.lua`][path] | `GetBestMeshPathOrNil` / Valve A*、TTL 黑名单边、节点阻塞 TTL 缓存（0.5s） |
| 自动生成与转换 | [`sv_navmesh_generate.lua`][gen] | `d3bot_nav_generate` 调用 `ConvertNavAreasToMesh` 保留单向落差、跳/蹲与梯子 |
| 质检与自动修复 | [`sv_navmesh_validate.lua`][validate] | 拓扑/几何/参数诊断（孤点、孤岛、埋地、悬空、退化区域等）与 `AutoFix` |
| 编辑器服务端与命令 | [`2_mapnavmeshui_sv.lua`][ui_sv] | 8 工具操作、快捷键、`d3bot_nav_*` 控制台命令、`SuperAdmin` 鉴权 |
| 编辑器客户端与侧栏 | [`2_mapnavmeshui_cl.lua`][ui_cl]、[`cl_ui.lua`][cl_ui]、`vgui/meshing_main.lua` | 简洁 HUD、语义配色、高级模式 5 标签深色侧栏 |
| 客户端显示开关 | [`cl_convars.lua`][cl_cv] | `d3bot_navmeshing_*` 渲染与吸附 ConVar |

## 混合寻路流程（FlowField + A*）

普通步行僵尸追击人类时优先沿共享 `FlowField` 零 A* 成本提取下坡路径；大体型 Boss、特殊能力职业、带个人软惩罚边或查询非人类目标时回退至受每 Tick 预算限流的 A*。

```mermaid
flowchart TD
  A["D3bot_UpdatePath"] --> B["getCachedNearestNode（0.25s / 20u）"]
  B --> C{"标准步行僵尸追人类 且无特殊能力/软惩罚?"}
  C -- "是 且 FlowField.IsReady()" --> D["FlowField.ExtractPathToHuman（O(hops)）"]
  D -- "命中" --> G["D3bot_SetPath（冷却 0.6–1.0s）"]
  C -- "否" --> E{"consumeAStarBudget（默认 MaxAStarPerTick = 24）"}
  D -- "未命中" --> E
  E -- "超额且 respectBudget" --> F["返回 'deferred'，保留旧路径"]
  E -- "有额度" --> H["NavGraph.FindPath（A*）"]
  H --> G
```

> `MaxAStarPerTick` 早期（2026-12-07 记忆）默认为 `3`，当前 `sv_extend_player.lua:717` 已上调为默认 `24`。

- **SourceNav 反向松弛契约**：`CNavArea` 是有向图且 userdata 不保证表键同一性。`sv_flowfield.lua` 反向 Dijkstra 必须经 `NavGraph.ForEachIncoming` 遍历 `GetIncomingConnections()`，距离表与队列键统一取 `NavGraph.GetNodeKey`（SourceNav 为 `area:GetID()`）。
- **FlowField 能力对齐**：`canTraverseForward` 在松弛前拦截 `Climbing/Pouncing/CrabPouncing == "Needed"`、`MaxHeight < 36`、`MaxWidth < 32`、`Jumping == "Needed"` 且 `zDiff > 70` 以及 `NavGraph.IsNodeBlocked`，避免步行僵尸被导进高墙或特殊边。
- **黑名单边 vs 个人软惩罚**：全局临时黑名单（`sv_path.lua`）存过期时间戳（`d3bot_blacklist_ttl`，默认 25s），回合重启调 `ClearBlacklists()` 清空；门实体与玩家不进全局黑名单。单个 Bot 反复受阻优先调用 `D3bot_AddEdgePenalty`（+1500，上限 4500）只绕行自己。
- **路径重算触发**：`D3bot_ShouldRecomputePath` 在目标变更、无下一路点且无视野、横向偏离线段 `>280u`、非垂向落差 `>78u` 或终点漂移超阈值（无视野 `140u` / 有视野 `400u`）时触发重算，并带 `2.0–2.6s` 相位抖动周期保底刷新。

## 网格存取、Draft/Live 分离与自动释放

- **目录布局**（位于 `garrysmod/data/` 下）：
  - 运行/草稿网格：`d3bot/navmesh/map/<map>.txt` 与 `<map>.params.txt`
  - 时间戳自动备份：`d3bot/navmesh/backups/`（每张地图滚动保留 `NavMeshMaxBackupsPerMap = 5` 份）
- **按需自动释放**：GMod 的 `file.Read(path, "DATA")` 不会读取插件包内文件；`1_navmesh_sv.lua` 在加载地图时调用 `EnsureNavMeshExtracted`，从 `"GAME"` 的 `data_static/` 或 `data/` 自动释放缺失的 `.txt` / `.params.txt` 到 `garrysmod/data/`（不覆盖本地已有定制）。执行 `d3bot_extract_navmeshes` 可批量释放。
- **Draft 与 Live 严格分离**：编辑、撤销（上限 `NavUndoMaxSteps = 30`）、重做与 `Save` 均仅作用于 Draft；`Save` 写盘后不会立刻影响线上 Bot，必须显式执行 **发布（Publish）**（`PublishDraftToLive`），同步克隆至 Live、失效 `FlowField` 并清空黑名单。
- **地图选择优先级**：`D3bot.ValveNav`（默认 `true`）控制是否允许使用 SourceNav；`D3bot.ValveNavOverride`（默认 `false`）为 `false` 时优先加载手工 D3botNav，为 `true` 时强制优先 SourceNav。

## NavMesh 编辑器双模式与快捷键

编辑器默认进入**简洁模式**（纯左上角 HUD + 3D 编图，不强制弹出侧边栏），所有写操作均要求 `SuperAdmin` 权限。

### 通用快捷键

| 按键 | 简洁模式（默认） | 高级模式（右侧栏打开） |
| --- | --- | --- |
| `G` | 切换进入高级模式 | 切回简洁模式 |
| `R` | 有选区时清选；否则循环切换 1–8 工具 | 循环切换 5 个标签页（编辑 / 属性 / 显示 / 质检 / 地图）；服务端抑制 `IN_RELOAD` |
| `Esc` | — | 关闭侧栏退回简洁模式 |
| `1`–`8` | 直接切换对应工具（会先清选） | 直接切换工具 |
| `Shift` + 左键 | 通用多选切换（除工具 6 外） | 同左 |
| `Ctrl+Z` / `Ctrl+Y` / `Ctrl+S` | 撤销 / 重做 / 保存草稿 | 同左 |
| `Shift` / `Alt`（漫游视角） | 加速（1400）/ 慢速（160）移动 | 同左 |

> 高级侧栏在 `base` 派生的 ZS 中通过 `Think` 轮询按键（不依赖 `OnContextMenuOpen`），仅在 `DTextEntry` 聚焦时开启键盘捕获，保证鼠标可点按钮的同时 `WASD` 仍可飞行漫游。

### 8 种编辑工具

| # | 工具名 | 左键（`IN_ATTACK`） | 右键（`IN_ATTACK2`） |
| --- | --- | --- | --- |
| 1 | `Create Node` | 创建节点 | 连画节点（创建并自动连到上一锚点） |
| 2 | `Link Nodes` | 选源点 / 批量连接到准星节点 | 一键单向边或翻转方向（支持无选区直点连线） |
| 3 | `Merge/Split/Extend Nodes` | 选节点 / 与准星节点合并 | 拆分或沿准星主轴延伸节点 |
| 4 | `Reposition Node` | 选节点 / 整体移动（多选批量平移） | 沿准星主轴移动（多选同量偏移） |
| 5 | `Resize Node Area` | 选中节点 | 沿准星主轴扩展 `Area*Min/Max` |
| 6 | `Copy Nodes` | 多选加入/移出节点 | 沿准星主轴复制节点及内部连线与参数 |
| 7 | `Set/Unset Last Parameter` | 对准星元素或选区批量写入上次参数 | 清除上次参数 |
| 8 | `Delete Item or Area` | 删除准星节点/连线或批量删选区 | 清除准星节点或选区的 `Area*` 边界 |

### 控制台命令（无需 ULX）

| 命令 | 说明 |
| --- | --- |
| `d3bot_nav_edit [off、view、entity、foot]` | 开关编辑器（默认飞行漫游；`entity`/`foot` 为原地实体带 `FL_NOTARGET`） |
| `d3bot_nav_camera [toggle、roam、entity]` | 切换漫游 / 原地实体视角 |
| `d3bot_nav_editmode <1–8>`（别名 `d3bot_navmesh_editmode`） | 切换编辑工具 |
| `d3bot_nav_save` / `d3bot_nav_publish` / `d3bot_nav_reload` | 保存草稿（含备份） / 发布 Live / 从磁盘重载草稿 |
| `d3bot_nav_undo` / `d3bot_nav_redo` | 撤销 / 重做（30 步） |
| `d3bot_nav_setparam <ID> <键> [值]` | 设置或清除节点/连线参数（留空即清除） |
| `d3bot_nav_setmapparam <键> [值]` | 设置地图级参数（同步 Draft 与 Live） |
| `d3bot_nav_select_radius [半径]` / `d3bot_nav_select_clear` | 按半径（16–4096）框选节点 / 清空选区 |
| `d3bot_nav_validate` / `d3bot_nav_autofix [模式]` | 执行质检 / 自动修复（`all_safe`、`orphans`、`degenerate_areas`、`invalid_params`） |
| `d3bot_nav_goto <ID>` | 传送视角到指定节点或连线 |
| `d3bot_nav_generate` | 从当前脚下生成 SourceNav 并经 `Scheduler` 转为 D3botNav 草稿 |
| `d3bot_meshing_menu` | 切换高级侧栏（同 `G` 键） |
| `d3bot_extract_navmeshes` | 批量释放插件内预置导航网格到 `garrysmod/data/` |

### 客户端显示 ConVar（`cl_convars.lua`）

| ConVar | 默认值 | 说明 |
| --- | --- | --- |
| `d3bot_navmeshing_smartdraw` | `1` | 自动隐藏被遮挡的节点与连线 |
| `d3bot_navmeshing_previewtool` | `1` | 预览当前工具改动效果 |
| `d3bot_navmeshing_drawdistance` | `0` | 最大绘制距离（`0` 不限制） |
| `d3bot_navmeshing_gridsnap` | `0` | XY 网格吸附步长（`0–128`，常用 8/16/32） |
| `d3bot_navmeshing_groundsnap` | `1` | 创建或移动节点时自动贴地 |
| `d3bot_navmeshing_hudmode` | `1` | HUD 标签（`0` 关 / `1` 准星+已选 / `2` 附近全部） |
| `d3bot_navmeshing_showflowfield` | `0` | 叠加显示 Live FlowField 方向箭头 |
| `d3bot_navmeshing_showblacklist` | `0` | 叠加显示临时黑名单连线 |
| `d3bot_navmeshing_showdeathheat` | `0` | 叠加显示 `ZombieDeathFactor` 死亡热区 |

## 常用参数与质检工作流

- **节点/连线常用参数**（完整白名单见 `1_navmesh.lua:65-91`）：
  - 移动：`Jump`、`JumpTo`、`Duck`、`DuckTo`、`Wall`（`Suicide`/`Retarget`）、`MaxHeight`、`Direction`（`Forward`/`Backward`）、`Path=Ladder`、`Ladder=NoDismount`
  - 能力要求：`Walking`、`Jumping`、`Climbing`、`Pouncing`、`CrabPouncing`（均为 `Needed`）
  - 封锁与触发：`Condition`（`Unblocked`/`Blocked`/`MapUnblocked`）、`BlockEntity`、`BlockRadius`、`BlockBeforeWave`、`BlockAfterWave`、`Cost`、`DMGPerSecond`、`BotMod`
- **地图级参数**（`D3bot.NavmeshParams.Correct`）：`BotMod`、`ZPP`、`ZPPM`、`ZPPW`、`ZPM`、`ZPW`、`SPP`、`SCA`。
- **标准编辑工作流**：
  1. `d3bot_nav_edit` 进入简洁模式（或 `d3bot_nav_generate` 从 SourceNav 转换草稿）。
  2. 编辑时开启 `d3bot_navmeshing_showflowfield 1` / `showblacklist 1` 辅助定位断路。
  3. 跑 `d3bot_nav_validate`（或高级模式「质检」标签），按需用 `d3bot_nav_goto <ID>` 跳转、`d3bot_nav_autofix all_safe` 清理孤点、退化区域与非法参数。
  4. `Ctrl+S` / `d3bot_nav_save` 落盘备份，确认无误后执行 `d3bot_nav_publish` 热更新至 Live。

质检规则代码（`sv_navmesh_validate.lua`）：

| 代码 | 级别 | 含义 |
| --- | :---: | --- |
| `buried` | error | 节点埋地或嵌入实心墙体（`StartSolid`） |
| `degenerate_area` | error | `AreaX/YMin/Max` 参数缺失或 `Min >= Max` |
| `island` | error | 与人类/僵尸出生点或主连通分量不连通 |
| `orphan` | warn | 0 条连线的孤立节点 |
| `dead_end_out` / `dead_end_in` | warn / info | 单向死路（仅入不出）/ 单向起点（仅出不入） |
| `floating` | warn | 悬空节点（离地 `>48u` 或下方 `128u` 无地面） |
| `steep_or_long_link` | warn | 超长连线（`>650u`）或未标 `Jumping`/`Ladder` 的陡峭高差（`>64u`） |
| `invalid_param` | warn | 未知参数键或非法枚举值 |

## 常见薄墙 / 台阶 / 门 / 梯子排查步骤

1. **薄墙或薄楼板隔墙吸附 / 穿点推进**：
   - `1_navmesh.lua` 的 `D3bot.IsBrushWallBetween` 使用双高度 `MASK_SOLID_BRUSHONLY` 射线（`28u` 步高 + `34u` 蹲伏顶高）拦截隔墙节点；仅在 `StartSolid` 或全候选均被阻挡时回退欧氏最近节点。
   - 若 Bot 仍隔墙原地顶撞，先查两节点之间是否有超薄 `func_detail` / 笔刷，再检查是否误把非笔刷门/窗框当成连通边，必要时拆分成绕门节点并补设 `Direction` 或 `BlockEntity`。
2. **低矮台阶卡步**：
   - 正常低矮台阶（`16u < dz <= 72u`）在 `minorStuck` / `facesHindrance` 且当前节点未禁跳时会自动触发起跳；若仍卡住，检查节点 `Jump` 是否误设为 `Disabled` 或 `MaxHeight` 低于蹲高（`36u`）。
3. **卡门或门后路障**：
   - 门实体（`prop_door_rotating`、`func_door_rotating`、`func_door`）由 `basics.lua` 的 `TryInteractDoor` 先以眼高细射线 + 齐腰盒体（`DOOR_WAIST_OFFSET`）探测并脉冲按 `E` 开门；门本身上钉直接拆门，未上钉但开门受阻 `>=0.8s` 会穿透门优先探测门后路障并攻击。
   - 若门所在区域被误拉黑或绕远，开启 `d3bot_navmeshing_showblacklist 1` 确认是否为临时黑名单；门板应保持可通行连线，不要人工标 `Condition=Blocked`。
4. **竖梯无法登顶或中途摔落**：
   - 确认连接梯子底/顶节点的连线已标记 `Path=Ladder`（必要时加 `Ladder=NoDismount`），并在 `MOVETYPE_LADDER` 或梯子边上依赖收紧后的 `verticalLimit = 24u`（避免距梯顶 `99u` 提前切点跳梯）。
   - 用 `d3bot_nav_validate` 核对底/顶节点未被判为 `steep_or_long_link`，且节点水平位置紧贴梯面法线方向、不要把梯顶节点放离墙体过远。

## 相关记忆

- [SourceNav 反向 FlowField 入边与 Area ID 键契约](/memory/2026-12-05#sourcenav-flowfield-incoming-and-id-key)
- [DEbot FlowField 下坡快路径与每 Tick A* 预算契约](/memory/2026-12-07#debot-flowfield-and-astar-budget)
- [DEbot 导航网格编辑器双模式、草稿发布分离与 VGUI2 交互契约](/memory/2026-12-05#debot-naveditor-ux-and-vgui2)
- [DEbot 薄墙感知最近节点与竖梯攀爬契约](/memory/2026-12-05#debot-thin-wall-and-vertical-ladder)
- [DEbot 绕墙能力一致、卡门后路障优先与低矮台阶起跳契约](/memory/2026-12-07#debot-door-barricade-and-wall-routing)
- [导航网格按需自动释放：DATA 域不读取插件内文件](/memory/2026-11-21#navmesh-auto-release)

[nm_core]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/1_navmesh.lua
[nm_sv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/1_navmesh_sv.lua
[nm_cl]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/1_navmesh_cl.lua
[navgraph]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_navgraph.lua
[flowfield]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_flowfield.lua
[path]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_path.lua
[gen]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_navmesh_generate.lua
[validate]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/sv_navmesh_validate.lua
[ui_sv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/2_mapnavmeshui_sv.lua
[ui_cl]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/2_mapnavmeshui_cl.lua
[cl_ui]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/cl_ui.lua
[cl_cv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/d3bot/cl_convars.lua
