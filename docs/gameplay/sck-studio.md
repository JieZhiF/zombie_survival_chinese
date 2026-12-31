# SCK 经典界面增强（模型浏览器 / TPIK 标签页 / 基础层）

> 停靠式工作台界面（`menu/studio.lua`）已撤回。装备 `swep_construction_kit` 后使用原有经典多窗口 SCK 界面，并在其中接入增强模型浏览器与 `TPIK` 标签页，底层复用 `sh_sck_studio.lua` 与 `cl_tpik.lua`。

## 入口与文件

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 纯逻辑 | [`gamemode/sck/sh_sck_studio.lua`][logic] | 源码字面量解析、Base 链合并、`WElementsFromView` 派生、替换/合并、TPIK 分享串、撤销/重做栈 |
| 打开方式 | [`client.lua`][client] `SWEP:OpenMenu` | 经典多窗口 SCK 界面；`DrawWorldModel` 支持 TPIK 第三人称预览；`TPCalcView` 增强为支持过肩/颈部模式、偏移、FOV、平滑与防穿模 |
| 模型浏览器 | [`menu/model_browser.lua`][mb] | 双来源树（GAME `models/` + 附加组件）、过滤/递归异步扫描、`DAdjustableModelPanel` 预览、序列/皮肤/身体组、背景调色板 |
| TPIK 标签页 | [`menu/tpik.lua`][tpikui] | 全局 TPIK 参数开关、按状态（idle/ironsights/reload）与目标（Weapon/Spine2/Spine4/Neck/Head/双手）编辑、撤销重做、分享串、JSON 预设与 Lua 导出 |
| 运行时 TPIK | [`cl_tpik.lua`][tpik] | 读取 `SWEP.ZSTPIKPose` 与预览状态 `ZS_TPIK_PreviewState`；单手/双手 holdtype 均应用辅助骨回拷与骨骼偏移 |
| 保存 | [`sck/cl_util.lua`][save] | GLON 存档额外写入 `ZSTPIKPose` 与 `WorldModelOffset` |

## 测试

```bash
luajit tools/gmod-test/pure/46_sck_studio.lua
```

## 历史参考

原停靠式界面（`menu/studio.lua`）保留在 Git 历史（提交 `48d2209` / `3b275f9`）中。

[logic]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sck/sh_sck_studio.lua
[client]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/swep_construction_kit/client.lua
[mb]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/swep_construction_kit/menu/model_browser.lua
[tpikui]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/swep_construction_kit/menu/tpik.lua
[tpik]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_tpik.lua
[save]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sck/cl_util.lua
