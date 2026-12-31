# 界面、交互与本地化总览

VGUI 面板、HUD、准星、名片与多语言文案相关文档入口。要查面板注册名与定义行号，去[文件地图](/reference/filemap)。

## 专题文档

| 页面 | 状态 | 涉及目录 | 说明 |
| --- | --- | --- | --- |
| [背包界面](/ui/inventory) | 已上线 | `vgui/`、`inventory/`、`languages/` | ALT 双栏面板，含弹药横栏与升级/拆解 |
| [商店与军械库](/ui/shop) | 已上线（待同步 2026-12-14 改版） | `vgui/pworth.lua`、`vgui/parsenal.lua`、`sh_options.lua` | 开局预算 + 点数/废料购买；共用物品查看器 |
| [设置面板](/ui/settings) | 已上线 | `vgui/poptions.lua`、`cl_options.lua`、`ZS_OPTION` | 描述符驱动；加设置 = 描述符 + 一行 |
| [名片系统](/ui/namecards) | 已上线 | `sh/cl/sv_namecards.lua`、`cl_scoreboard.lua`、`materials/namecards/` | 本地选择 → 服务端鉴权 → NWString；TAB 横幅 |
| [CS2 风格准星](/ui/crosshair) | 骨架 / 待补 | `cl_crosshair.lua`、`sh_crosshaircode.lua`、`cl_options.lua` | 像素单位准星渲染与分享码（`ZSXH-2…`） |
| [翻译与文案](/ui/translate) | 已上线 | `sh_translate.lua`、`languages/` | 11 种语言，中英为主；缺键显示 `@id@` |

## 其他界面入口

| 模块 | 入口 | 核心文件 | 备注 |
| --- | --- | --- | --- |
| HUD 单例 | `cl_init.lua` 创建 | `vgui/zs*.lua` | 新 HUD 元素在 `cl_init.lua` 创建，不要塞进 `Paint` |
| 字体管理 | `ZSFont` | [`gamemode/cl_font.lua`][cl_font] | 全量字体定义；玩家可编辑子集为 `ZSFont.CustomDefinitions` |
| 缩放工具 | `BetterScreenScale` | [`gamemode/cl_util.lua`][cl_util] | 1080p 基准缩放，全 VGUI 统一口径 |

[cl_font]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_font.lua
[cl_util]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_util.lua
