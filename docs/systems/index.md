# 系统总览

按「玩家能感知到的系统」分。每行给出入口和核心文件；要追符号定义或消息收发，去[文件地图](/reference/filemap)。

| 系统 | 入口 | 核心文件 | 备注 |
| --- | --- | --- | --- |
| 回合与波次 | `GM:Think`、`GM:EndRound`、`GM:RestartRound` | [`init.lua`][init]、`sh_globals.lua` | Boss 生成、波次间隔、结算都在服务端 `init.lua` |
| 伤害与护甲 | `GM:EntityTakeDamage` | [`init.lua`][init]、`sv_damagerules.lua` | 规则顺序不要随便插；倒地判定走 downed module |
| 武器 | `SWEP:PrimaryAttack` / `GetSighting` | [`weapon_zs_base/`][weapons]、`sh_pipeline.lua`、`sh_sighting.lua` | 顺序在 pipeline，武器只声明行为；有[功能页](/features/weapons) |
| 网络 | `NET_MSG` 常量 | [`net_messages.lua`][netmsg]、`cl_net.lua`、`sv_*.lua` | 字符串统一 `zs_` 前缀；收发方见文件地图 |
| 翻译 | `translate.Get` / `translate.Format` | [`sh_translate.lua`][translate]、`languages/` | 中英各一份，缺键回退 `zh-CN`，仍有[功能页](/features/translate) |
| 僵尸职业 | `GM:RegisterZombieClasses` | [`sh_zombieclasses.lua`][classes]、`zombieclasses/` | 职业与攻击武器是两份定义；有[功能页](/features/class-select) |
| 技能树 | `registry.lua` 加载链 | [`skillweb/registry.lua`][registry] | 拆分链顺序固定，别在 registry 里加节点；有[功能页](/features/skillweb) |
| 背包 | `GM:OpenInventoryPanel` | [`vgui/pinventory.lua`][pinv]、`inventory/`、`vgui/dammobar.lua` | 有[功能页](/features/inventory) |
| 商店与军械库 | `GM:OpenWorth` / `GM:OpenArsenalMenu` | `vgui/pworth.lua`、`vgui/parsenal.lua` | 两者共用 item info viewer；有[功能页](/features/shop) |
| 名片 | `GAMEMODE:AddNameCard` | `sh/cl/sv_namecards.lua`、`cl_scoreboard.lua` | 本地选择 → 服务端鉴权 → NWString；有[功能页](/features/namecards) |
| 设置 | F4（`GM:ShowSpare2`） | `vgui/poptions.lua`、`cl_options.lua`、`ZS_OPTION` | 描述符驱动；有[功能页](/features/settings) |
| 倒地与救援 | `GM:EnterZSDowned` / `GM:RescueZSDowned` | [`sh_downed.lua`][downed] / `sv_downed.lua`、`entities/entities/status_zsdowned/` | 规则收在 module，`init.lua` 只是薄委托；有[功能页](/features/downed) |
| 调试菜单 | 聊天 `!debugmenu` | [`sh_debugregistry.lua`][debugreg]、`vgui/pdebugmenu.lua` | 只改注册表，面板只渲染；有[功能页](/features/debugmenu) |
| HUD | `cl_init.lua` 创建的单例 | `vgui/zs*.lua` | 新 HUD 元素在 `cl_init.lua` 创建，不要塞进 `Paint` |

## 找不到入口时

1. 在[文件地图](/reference/filemap)搜符号名（面板注册名、`NET_MSG` 常量、`GM:` 方法）。
2. 用 `rg "OpenInventoryPanel"` 找调用点——文件地图只索引注册与网络，不索引普通函数调用。
3. 目录级说明看就近的 `AGENTS.md`（武器、实体、VGUI、职业、地图各有一份）。

[init]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/init.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[translate]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_translate.lua
[classes]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_zombieclasses.lua
[registry]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/registry.lua
[pinv]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pinventory.lua
[debugreg]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua
[downed]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_downed.lua
[weapons]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base
