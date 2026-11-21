# 功能页总览

功能页按「玩家看到的东西」组织，不按目录。每页回答同一个问题：**这个功能由哪些文件拼成，改它要动哪几处。**

| 功能页 | 状态 | 涉及目录 | 说明 |
| --- | --- | --- | --- |
| [背包界面](/features/inventory) | 已上线 | `vgui/`、`inventory/`、`languages/` | ALT 双栏面板，含弹药横栏与升级/拆解 |
| [商店与军械库](/features/shop) | 已上线 | `vgui/pworth.lua`、`vgui/parsenal.lua`、`sh_options.lua` | 开局预算 + 点数/废料购买；共用物品查看器 |
| [职业选择](/features/class-select) | 已上线 | `vgui/pclassselect.lua`、`zombieclasses/`、`entities/weapons/` | 面板、职业定义、攻击武器三处联动；`DeathClass` 机制 |
| [技能树](/features/skillweb) | 已上线 | `skillweb/`、`vault/` | 拆分链顺序固定，节点分散在 7 个文件；技能点/转生 |
| [倒地与救援](/features/downed) | 已上线 | `sh_downed.lua`、`sv_downed.lua`、`status_zsdowned/`、`cl_init.lua` | 状态机 + 三条复活路径 + HUD；参数收在 module |
| [武器基础类](/features/weapons) | 已上线 | `entities/weapons/weapon_zs_base/` | 开火/换弹 pipeline、瞄具 resolver、狙击镜遮罩、挂件派生 |
| [名片系统](/features/namecards) | 已上线 | `sh/cl/sv_namecards.lua`、`cl_scoreboard.lua`、`materials/namecards/` | 本地选择 → 服务端鉴权 → NWString；TAB 横幅 |
| [设置面板](/features/settings) | 已上线 | `vgui/poptions.lua`、`cl_options.lua`、`ZS_OPTION` | 描述符驱动；加设置 = 描述符 + 一行 |
| [调试菜单](/features/debugmenu) | 已上线 | `sh_debugregistry.lua`、`vgui/pdebugmenu.lua`、`sv/cl_debugmenu.lua` | 注册表驱动，面板只渲染；服务端白名单 |
| [翻译与文案](/features/translate) | 已上线 | `sh_translate.lua`、`languages/` | 11 种语言，中英为主；缺键显示 `@id@` |

## 什么时候值得开一页

满足任意一条就写：

- 改它需要同时动 **3 个以上文件**；
- 文件分布在 **2 个以上目录**；
- 有一个「不读代码就猜不到」的约定（单例字段、唯一收包点、固定装载顺序）。

只是单个文件里的函数，写进对应目录的 `AGENTS.md` 就够了，别开页。

## 模板

新页面照[文档写作约定](/guide/writing)的六段写：入口 → 组成文件 → 数据流 → 注册与加载 → 常改点 → 坑。
