# 架构与加载顺序

GMod 只认三个入口：`gamemode/init.lua`（服务端）、`gamemode/cl_init.lua`（客户端）、`gamemode/shared.lua`（两端）。其余文件都靠下面三条腿被装载——搞清楚一条文件走哪条腿，比背目录结构有用。

## 三条装载腿

| 方式 | 谁调用 | 覆盖范围 | 新文件要不要手写注册 |
| --- | --- | --- | --- |
| 入口手工清单 | `init.lua` 的 `AddCSLuaFile` / `include`，`cl_init.lua` 的 `include` | 历史文件，正在逐步交给 loader | 老文件已写死；新文件不要往这里加 |
| `loader.LoadDir` | `shared.lua`（真正装载）、`init.lua`（部分只登记） | `gamemode/` 顶层、`vgui/`、`vault/`；`sck/`、`skillweb/`、`itemstocks/`、`noxapi/` 只接管「下发」 | 顶层 / `vgui/` / `vault/` 不用；其余仍要手工 include |
| `include_library` | `shared.lua`：`perf`、`player_movement`、`inventory`、`ammoexpand`；`init.lua`：`statistics` | 带 `server/`、`client/`、`shared/` 子目录的模块文件夹 | 新模块文件夹要在 `shared.lua` 里加一行 `include_library("名字")` |

`loader.LoadDir` 会把「已被入口清单 include 过」的文件识别为 **legacy-wired** 并让位，所以手写清单和自动装载可以并存，不会重复执行。

## 一次加载的顺序

```mermaid
flowchart TD
  E["引擎"] --> I["init.lua（服务端）"]
  E --> C["cl_init.lua（客户端）"]
  I --> L1["include loader.lua"]
  C --> L2["include loader.lua"]
  I --> R["register_only：sck / skillweb / itemstocks / noxapi（只下发）"]
  I --> S1["include shared.lua"]
  C --> S2["include shared.lua"]
  S1 --> M["include_library：perf / player_movement / inventory / ammoexpand"]
  S1 --> D1["loader.LoadDir('.') 顶层"]
  S1 --> D2["loader.LoadDir('vgui')"]
  S1 --> D3["loader.LoadDir('vault')"]
```

客户端的 `cl_init.lua` 在 `include("shared.lua")` 之后还有一长串手工 `include("vgui/...")`。这些文件已经被 loader 标成 legacy-wired：清单还在时按清单顺序走，清单删掉后自动接管。

## realm 怎么判断（flat 布局）

| 文件名 | 服务端 | 客户端 |
| --- | --- | --- |
| `sv_*` / `*_sv.lua` / `server.lua` / `init.lua` | include | 不下发 |
| `cl_*` / `*_cl.lua` / `client.lua` / `cl_init.lua` | `AddCSLuaFile` | include |
| 其余（`sh_*` 与无前缀） | include + `AddCSLuaFile` | include |

`vgui/` 用 `default_realm = "client"`：整个目录按客户端处理，服务端只下发。`vault/` 走 `server/`、`shared/` 约定。

例外写在 `loader.RootExceptions`：`mapeditor.lua`（服务端专属但没 `sv_` 前缀）、`cl_dermaskin_b.lua`（孤儿文件），每条都要写理由。

## 新文件放哪

| 要加的东西 | 放哪 | 要注册吗 |
| --- | --- | --- |
| 顶层共享逻辑 | `gamemode/sh_*.lua` | 不用，`loader.LoadDir(".")` 自动 |
| 客户端逻辑 | `gamemode/cl_*.lua` | 不用，loader 下发并装载 |
| 服务端逻辑 | `gamemode/sv_*.lua` | 不用 |
| VGUI 面板 | `gamemode/vgui/` | 不用，目录级接管 |
| 带 realm 子目录的模块 | `gamemode/<name>/` 下的 `server/`、`client/`、`shared/` | `shared.lua` 加 `include_library("<name>")` |
| 武器 / 实体 | `entities/weapons/`、`entities/entities/` | 引擎按目录加载 |
| 地图配置 | `gamemode/maps/<map>.lua` | 按地图名自动 include |
| 技能树节点 | `gamemode/skillweb/` | **不要**直接加，走固定拆分链（见 `SPEC.md` §2.2） |

## 五个坑

1. **客户端新文件没生效**：先看它有没有被 `AddCSLuaFile` / loader 下发。顶层和 `vgui/` 已自动，其他目录未必。
2. **`include` 的相对路径以调用文件所在目录为基准**，不是仓库根。`loader.lua` 里的路径相对 `gamemode/`。
3. **`loader.LoadDir` 只扫目录顶层**，不递归。子目录要么单独 `LoadDir`，要么用 `include_library`。
4. **legacy-wired 会让位**：删掉入口清单里的 include 后，文件改由 loader 按文件名顺序装载，顺序可能变。依赖次序的文件要写进 `loader.LoadDir` 的 `order`。
5. **延迟回调里的 `GM` 是 `nil`**：`timer`、`hook`、`net.Receive`、`concommand` 里用 `GAMEMODE`、`self`，或在加载期 `local gm = GM or GAMEMODE`。详见仓库 `SPEC.md` §2.4。

## 相关文件

- [`gamemode/loader.lua`][loader]：装载 seam 的实现与规则说明（文件头注释就是规范）
- [`gamemode/init.lua`][init]：服务端入口，手工清单 + `register_only` 段
- [`gamemode/cl_init.lua`][cl_init]：客户端入口，VGUI 手工 include 清单
- [`gamemode/shared.lua`][shared]：两端共享，`include_library` 与 `loader.LoadDir` 调用点
- [`gamemode/net_messages.lua`][netmsg]：`NET_MSG` 常量表

[loader]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/loader.lua
[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua
[cl_init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_init.lua
[shared]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/shared.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
