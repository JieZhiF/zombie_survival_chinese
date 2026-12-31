# 名片系统

玩家在 F4 设置里选一张名片，它会作为横幅画在 TAB 计分板的玩家行上，并在悬停卡片顶部显示大图。系统按端拆成三个文件：共享注册表、客户端选择与材质、服务端鉴权与广播——**选择是本地 ConVar，展示值是 NWString**，两者不要混。

## 入口

| 动作 | 代码路径 | 结果 |
| --- | --- | --- |
| F4 → 界面 → 名片 | [`poptions.lua`][poptions] `OptionsData.NameCard` | 下拉框（`GAMEMODE:GetNameCardChoices`）+ 屏蔽开关 |
| 选名片 | 客户端 ConVar `zs_namecard` | `cvars.AddChangeCallback` → `NET_MSG.NAMECARD` 上报 |
| 进服补报 | `hook.Add("InitPostEntity", …)` | 连接后主动上报一次（不依赖 userinfo） |
| 服务端鉴权 | [`sv_namecards.lua`][sv] `ApplyNameCard` | 专属名片校验 `CanUse`，通过后写 NWString 并广播 |
| TAB 绘制 | [`cl_scoreboard.lua`][scoreboard] `RefreshPlayer` | 读 `GetPlayerNameCardMaterial`，横幅 `DImage` |
| 自检 | `zs_namecard_check`（客户端）/ `zs_namecard_debug 1`（服务端） | 检查 convar、注册表、材质、NWString |

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 共享注册表 | [`sh_namecards.lua`][sh] | `GM.NameCards` / `NameCardsByID`、`AddNameCard`、排序缓存、`GetNameCard`、`IsNameCardUsable` |
| 客户端 | [`cl_namecards.lua`][cl] | `zs_namecard` / `zs_hide_namecards`、材质缓存、上报名单、自检命令 |
| 服务端 | [`sv_namecards.lua`][sv] | 选择校验、NWString 写入、`PlayerNameCardChanged` 钩子、调试开关 |
| 设置入口 | [`poptions.lua`][poptions] | 名片子分类；下拉选项带「专属/未解锁」后缀 |
| 计分板 | [`cl_scoreboard.lua`][scoreboard] | 玩家行横幅 + 悬停大图 |
| 材质 | `materials/namecards/*.png` / `*.vmt` | 文件名 = 名片 ID；`GM:AddResources` 按目录 `resource.AddFile` |

## 数据流

```mermaid
sequenceDiagram
  participant C as 客户端
  participant S as 服务端
  participant O as 其他客户端
  C->>C: 选择 zs_namecard（本地 ConVar）
  C->>S: NET_MSG.NAMECARD（zs_namecard）
  S->>S: GetNameCard + IsNameCardUsable(CanUse)
  alt 校验通过
    S->>O: SetNWString("zs_namecard", id)
    S->>S: gamemode.Call("PlayerNameCardChanged", …)
  else 拒绝
    S->>C: CenterNotify 提示，NWString 不写
  end
  O->>O: 计分板读 NWString → 材质缓存 → 画横幅
```

- 客户端**不信任**自己的选择：本地 ConVar 只决定「我想用哪张」，真正展示的是服务端写入的 NWString。
- `zs_hide_namecards` 纯本地，只在 `GetPlayerNameCard` 里对**他人**生效，不影响自己的名片。
- 材质缓存把加载失败记成 `false`，避免每帧重试；缺文件时表现为「没有横幅」而不是报错。

## 注册与加载

- `sh_namecards.lua` / `cl_namecards.lua` / `sv_namecards.lua` 都在 `init.lua` / `cl_init.lua` 的手工清单里（`AddCSLuaFile` + `include`），不是自动装载。
- 新增名片只需要 `GAMEMODE:AddNameCard{...}` 与对应材质文件；重复 ID 会被拒绝并打印提示。
- 专属名片靠 `Exclusive = true` + `CanUse(pl)`：服务端鉴权与客户端预览共用同一个函数。
- 排序由 `SortOrder` 决定（越小越靠前）；注册新名片会清空 `NameCardsSorted` 缓存。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 加一张名片 | `GM:AddNameCard` + `materials/namecards/<ID>.png` |
| 专属名片条件 | `CanUse = function(pl) … end`（两端共用） |
| 下拉排序 | `SortOrder` |
| 默认名片 / 关闭 | `NAMECARD_NONE`（ConVar 值 `none`） |
| 屏蔽行为 | 客户端 `zs_hide_namecards` |
| 计分板横幅尺寸 | `cl_scoreboard.lua` 的 `NameCardImage` 与 `PerformLayout` |

## 坑

1. **别用 userinfo 同步选择**。文件头写明了：部分环境下不可靠，所以走 `NET_MSG.NAMECARD` + NWString。
2. **ID 就是材质文件名**。改 ID 要同时改材质；缺文件不会报错，只是横幅不显示。
3. **专属名片两端都要能判**。`CanUse` 在服务端做鉴权、在客户端做「未解锁」预览；只写服务端会出现「选项显示已解锁但选了被拒」。
4. **`zs_hide_namecards` 只影响他人**。测试时用自己的客户端改这个开关看不到变化，是预期行为。
5. **材质按目录注册**。新增 `.png` / `.vmt` 放进 `materials/namecards/` 即可随资源下发，不需要单独 `resource.AddFile`。
6. **换图要清缓存**。客户端材质缓存按进程存活；改图后重进服或 `lua_run` 清缓存，不要以为改错了代码。

[sh]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_namecards.lua
[cl]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_namecards.lua
[sv]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_namecards.lua
[poptions]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/poptions.lua#L386
[scoreboard]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_scoreboard.lua#L603
