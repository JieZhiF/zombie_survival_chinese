# 调试菜单

聊天框输入 `!debugmenu` 打开的开发菜单。它不是游戏功能菜单：**面板不定义任何选项**，只渲染 [`sh_debugregistry.lua`][registry] 里的 `ZS_DEBUG.Options`。加一个调试开关 = 在注册表加一条数据，其他地方不用改。

## 入口与权限

| 入口 | 位置 | 说明 |
| --- | --- | --- |
| `!debugmenu` / `/debugmenu` | [`sv_debugmenu.lua`][sv_debug] 的聊天监听 | 校验权限后下发快照，并通知客户端打开面板 |
| `zs_debugmenu` 控制台命令 | [`cl_debugmenu.lua`][cl_debug] | 客户端发起请求，走同一套网络协议 |
| `zs_debug_dump` | [`cl_debugmenu.lua`][cl_debug] | 把整张注册表连同当前取值打印到控制台 |
| 权限 | 服务端 ConVar `zs_debugmenu_access` | `0` 仅管理员（默认）/ `1` 所有人 / `2` 仅超级管理员 |

权限判定集中在 `GM:CanUseDebugMenu(pl)`；它走 `gamemode.Call("PlayerIsAdmin", pl)`，服务器可以覆盖管理员定义。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 注册表 | [`sh_debugregistry.lua`][registry] | `ZS_DEBUG.Version` / `Categories` / `Options`；纯数据表，两端共享 |
| 选项 seam | 同一文件里的 `ZS_OPTION` | 一个设置 = 一个 ConVar = 一条描述符；设置面板与调试镜像都从这推导 |
| 客户端逻辑 | [`cl_debugmenu.lua`][cl_debug] | 收快照、读写取值、`zs_debugmenu` / `zs_debug_dump` |
| 服务端逻辑 | [`sv_debugmenu.lua`][sv_debug] | 权限、白名单校验、快照与单项广播 |
| 面板 | [`vgui/pdebugmenu.lua`][panel] | 左侧分类 + 搜索 + 右侧卡片；bool→勾选、int→滑条、enum→下拉、action→按钮 |
| 网络 | [`net_messages.lua`][netmsg] | `zs_debugmenu`（C→S 请求/设置/执行）、`zs_debugmenu_state`（S→C 快照/单项） |

## 数据流

```mermaid
sequenceDiagram
  participant P as 玩家
  participant S as sv_debugmenu
  participant C as cl_debugmenu
  participant UI as pdebugmenu
  P->>S: !debugmenu（聊天）
  S->>S: CanUseDebugMenu(pl)
  S-->>C: DEBUGMENU_STATE 快照（cvar + 当前值）
  C->>UI: 打开面板，缓存 ZS_DEBUG.ServerValues
  P->>UI: 拖动/勾选某项
  alt 客户端项
    UI->>C: SetClientValue → 直接写 ConVar
  else 服务端项
    UI->>C: SetServerValue
    C->>S: DEBUGMENU MODE_SET
    S->>S: 白名单 + ClampValue
    S-->>C: DEBUGMENU_STATE 单项广播
  end
```

- 客户端与服务端各自只缓存自己那一端的值：客户端项读 ConVar，服务端项读快照。
- 服务端会拒绝注册表里没登记的 ConVar/命令，所以「加一个服务端开关」必须登记，不能只 `CreateConVar`。
- `MODE_ACTION` 用于诊断命令（如 `zs_profiler_viz`），按条目的 `realm` 选择本地执行或发包。

## 注册与加载

- `sh_debugregistry.lua` 由 [`shared.lua`][shared] include，两端都有；它**不要**在延迟回调里引用全局 `GM`。
- `cl_debugmenu.lua` 在 [`cl_init.lua`][cl_init] 手工 include；`sv_debugmenu.lua` 在 [`init.lua`][init] 手工 include。
- `vgui/pdebugmenu.lua` 在 `init.lua` 里 `AddCSLuaFile`、在 `cl_init.lua` 里 include。
- 面板注册名不是 `vgui.Register` 面板：入口是 `MakepDebugMenu(...)`，由客户端收到快照后调用。

## 加一个调试项

1. 在 `ZS_DEBUG.Options` 追加一条（字段见文件头注释）：`id`、`realm`、`kind`、`cvar`/`command`、`default`、`category`、中英 `name`/`desc`、`source`，有风险加 `danger = true`。
2. 确认这个 ConVar 或命令真的存在；`source` 写定义它的文件，方便回溯。
3. 如果是「设置面板里也该出现」的开关，优先走 `ZS_OPTION` 描述符，让 `poptions.lua` 与调试菜单共用同一份事实，而不是两边各抄一条。
4. 改了结构就递增 `ZS_DEBUG.Version`，便于排查「菜单与注册表不匹配」。
5. 跑一次 `zs_debug_dump`，确认新条目连同当前值出现在输出里。

## 坑

1. **面板不要加选项逻辑**。分类、排序、取值、权限都在注册表与服务端；面板只负责画。
2. **`realm` 写错会静默失效**。客户端项写成 `server` 会去读永远拿不到的快照；服务端项写成 `client` 则改不到。
3. **服务端项必须过白名单**。直接 `RunConsoleCommand` 只能改客户端 ConVar；服务端值要走 `SetServerValue`。
4. **`kind = "int"` 需要 `min`/`max`**，否则滑条没有边界；`enum` 要给 `choices`。
5. **延迟回调里没有全局 `GM`**。注册表是纯数据，面板与服务端逻辑用 `GAMEMODE`。
6. **`zs_debug_dump` 只打印，不改值**。它读的是注册表 + 当前缓存，不会触发任何设置。

[registry]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua
[cl_debug]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_debugmenu.lua
[sv_debug]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_debugmenu.lua
[panel]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pdebugmenu.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[shared]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/shared.lua#L223
[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua#L303
[cl_init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_init.lua#L35
