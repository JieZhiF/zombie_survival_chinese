# 武器配件改造（骨架 / 待补）

> **状态：骨架页**。本页仅收录经代码核实的入口文件与相关记忆链接；详细数据流、UI 交互与常改点待后续回填。

## 入口与组成文件

| 层 | 文件 | 备注 |
| --- | --- | --- |
| 共享定义 | [`gamemode/sh_weapon_customize.lua`][sh_wc] | 待补：槽位/配件定义与共享校验 |
| 服务端持久化 | [`gamemode/sv_weapon_customize.lua`][sv_wc] | 待补：网络校验、属性应用与持久化 |
| 客户端面板 | [`gamemode/vgui/pweaponcustomize.lua`][p_wc] | 待补：重组机 ARC9 风格 3D 配件改造界面 |

## 相关记忆与关联页

- [武器重组机模块化配件改造架构与双端持久化契约](/memory/2026-12-15#weapon-customize-contract)
- [子视口 3D 槽位精确投影与 SCK 第三人称枪械水平对齐](/memory/2026-12-15#subviewport-3d-proj-and-align)
- [`vgui/` 自动装载早于 `cl_util`、`cl_font` 与 legacy-wired 旧控件](/memory/2026-12-15#vgui-load-order-before-cl-util)
- 关联：[武器基础类](/gameplay/weapons)、[背包界面](/ui/inventory)

## 待补清单

- [ ] 打开条件与重组机交互入口
- [ ] 客户端/服务端 `NET_MSG` 契约与 Mermaid 数据流
- [ ] 槽位投影坐标与新武器接入步骤
- [ ] 已知坑与回归验证点

[sh_wc]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_weapon_customize.lua
[sv_wc]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sv_weapon_customize.lua
[p_wc]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/vgui/pweaponcustomize.lua
