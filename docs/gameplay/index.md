# 玩法与机制总览

核心规则、战斗系统、武器与状态机相关文档入口。要追具体符号定义或网络消息收发方，去[文件地图](/reference/filemap)。

## 专题文档

| 页面 | 状态 | 涉及目录 | 说明 |
| --- | --- | --- | --- |
| [倒地与救援（PvE）](/gameplay/downed) | 已上线 | `sh_downed.lua`、`sv_downed.lua`、`status_zsdowned/`、`cl_init.lua` | 状态机 + 三条复活路径 + HUD；参数收在 module |
| [武器基础类](/gameplay/weapons) | 已上线 | `entities/weapons/weapon_zs_base/` | 开火/换弹 pipeline、瞄具 resolver、狙击镜遮罩、挂件派生 |
| [武器配件改造](/gameplay/weapon-customize) | 骨架 / 待补 | `sh_weapon_customize.lua`、`sv_weapon_customize.lua`、`vgui/pweaponcustomize.lua` | 重组机 ARC9 风格 3D 配件改造与双端持久化 |
| [SCK 基础层与 TPIK/模型浏览器](/gameplay/sck-studio) | 已接入经典界面 | `sck/sh_sck_studio.lua`、`swep_construction_kit/menu/model_browser.lua`、`menu/tpik.lua`、`cl_tpik.lua` | 保留经典 SCK 界面，新增增强模型浏览器与 TPIK 标签页 |
| [技能树](/gameplay/skillweb) | 已上线 | `skillweb/`、`vault/` | 拆分链顺序固定，节点分散在 7 个文件；技能点/转生 |
| [职业选择](/gameplay/class-select) | 已上线 | `vgui/pclassselect.lua`、`zombieclasses/`、`entities/weapons/` | 面板、职业定义、攻击武器三处联动；`DeathClass` 机制 |

## 其他核心系统入口

尚未单列专题页的玩法子系统，先按此表定位入口文件：

| 系统 | 入口 | 核心文件 | 备注 |
| --- | --- | --- | --- |
| 回合与波次 | `GM:Think`、`GM:EndRound`、`GM:RestartRound` | [`init.lua`][init]、`sh_globals.lua` | Boss 生成、波次间隔、结算都在服务端 `init.lua` |
| 伤害与护甲 | `GM:EntityTakeDamage` | [`init.lua`][init]、`sv_damagerules.lua` | 规则顺序不要随便插；倒地判定走 downed module |
| 网络契约 | `NET_MSG` 常量 | [`net_messages.lua`][netmsg]、`cl_net.lua`、`sv_*.lua` | 字符串统一 `zs_` 前缀；收发方见文件地图 |
| 僵尸职业注册 | `GM:RegisterZombieClasses` | [`sh_zombieclasses.lua`][classes]、`zombieclasses/` | 职业与攻击武器是两份定义 |

[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
[classes]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_zombieclasses.lua
