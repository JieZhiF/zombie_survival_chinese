# CS2 风格准星（骨架 / 待补）

> **状态：骨架页**。本页仅收录经代码核实的入口文件与关联位置；详细样式参数、分享码格式与渲染规则待后续回填。

## 入口与组成文件

| 层 | 文件 | 备注 |
| --- | --- | --- |
| 准星渲染 | [`gamemode/cl_crosshair.lua`][cl_xh] | `ZSCrosshair`：样式 0–9、像素单位、描边/颜色/动态反馈 |
| 分享码与默认值 | [`gamemode/sh_crosshaircode.lua`][sh_xh] | `ZSCrosshairCode.DEFAULTS`、分享码（`ZSXH-2…`）与恢复默认 |
| ConVar 注册 | [`gamemode/cl_options.lua`][cl_opt] | 注册 `zs_xh_*` 客户端 ConVar |
| 设置入口 | F4 → 武器设置 → 准星与瞄准镜（CS2） | 关联[设置面板](/ui/settings) |

## 待补清单

- [ ] 样式 0–9 对应行为与 ConVar 完整对照表
- [ ] `ZSXH-2…` 分享码编解码结构与校验规则
- [ ] 与狙击镜 / 机瞄（[武器基础类](/gameplay/weapons)）的显隐交互
- [ ] 已知坑与分辨率缩放回归点

[cl_xh]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/cl_crosshair.lua
[sh_xh]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/sh_crosshaircode.lua
[cl_opt]: https://github.com/JieZhiF/zombie_survival_chinese/blob/main/gamemodes/zombiesurvival/gamemode/cl_options.lua
