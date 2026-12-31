# SCK 工作台

管理员装备 `swep_construction_kit` 后打开的默认界面。旧的多窗口经典面板仍可从工作台顶栏进入，旧 GLON 存档继续能加载。

## 入口与文件

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 纯逻辑 | [`gamemode/sck/sh_sck_studio.lua`][logic] | 源码字面量解析、Base 链合并、`WElementsFromView` 派生、替换/合并、TPIK 分享串 |
| 工作台 | [`menu/studio.lua`][studio] | 停靠布局、视口、层级、检查器、导入列表、TPIK 面板 |
| 打开方式 | [`client.lua`][client] `SWEP:OpenMenu` | 默认工作台；`OpenClassicMenu` 保留旧界面 |
| 运行时 TPIK | [`cl_tpik.lua`][tpik] | 读取 `SWEP.ZSTPIKPose`，没有该表时仍走原来的 `WorldModelOffset` / bonemerge |
| 保存 | [`sck/cl_util.lua`][save] | GLON 存档额外写入 `ZSTPIKPose` 与 `WorldModelOffset` |

## 一键导入

底部列表扫描 `weapons/weapon_zs_*.lua`、同名武器目录，以及 `weapons.GetList()` 里尚未列出的第三方 SWEP。

- 双击、回车、顶栏「导入」：按当前模式导入。
- 右键：替换导入或合并导入。
- 本模式武器优先读 `weapons.GetStored`（引擎已展开 `Base`）。没有注册表时再解析源文件，并沿 `SWEP.Base` 向上合并，子类覆盖父类。
- 只有 `VElements` + `WElementsFromView` 的武器会派生世界模挂件。
- 函数体内的赋值（例如品质分支里的 `wept.VElements`）不导入，状态栏提示有字段被跳过。
- 没有模型也没有挂件时，提示无法导入，不改当前编辑内容。

解析只接受字符串、数字、布尔、`Vector` / `Angle` / `Color` 和表，不执行 `loadstring`。

## TPIK

右侧 **TPIK** 页按状态编辑：待机、开镜、换弹。可改武器位置/角度、平滑、缩放、持枪姿势、脊柱/颈/头/双手骨骼偏移，以及腕部辅助骨修正。

数据同时写成：

- `SWEP.WorldModelOffset`：兼容现有手动锚定。`Pos/Ang` 取待机，`TPIKPos/TPIKAng` 取开镜。
- `SWEP.ZSTPIKPose`：状态、骨骼、平滑、辅助骨。

分享串前缀 `ZSTPIK1:`。预设写在 `data/swep_construction_kit/tpik/`。编辑停顿后自动写 `autosave.txt`，不弹窗。

没有 `ZSTPIKPose` 的旧武器行为不变。

## 工作台布局与快捷键

| 区域 | 内容 |
| --- | --- |
| 顶栏 | VM / WM / TPIK、移动/旋转/缩放、骨骼、撤销/重做、导入、保存、经典面板 |
| 左 | 视模/世界模层级，可搜索 |
| 中 | 视口：左键拖动按当前操纵器改选中元素，右键或 Shift 平移，滚轮缩放 |
| 右 | 检查器（位置、角度、尺寸、模型/材质浏览器）与 TPIK |
| 底 | 可过滤的武器文件列表 |

| 快捷键 | 作用 |
| --- | --- |
| `Ctrl+Z` / `Ctrl+Y` | 撤销 / 重做 |
| `Ctrl+C` / `Ctrl+V` / `Ctrl+D` | 复制 / 粘贴 / 重复元素 |
| `Ctrl+S` | 保存 |
| `Delete` | 删除选中元素 |
| `1` `2` `3` | VM / WM / TPIK |
| `F` | 复位视口 |
| `Enter` | 导入当前选中武器 |
| `Esc` | 关闭 |

## 延后项

- 视口里的三轴操纵器手柄还是拖动增量，不是可点选的轴向箭头。
- 第三方 SWEP 只导入已注册表或能解析成字面量的源文件；动态生成的挂件不会展开。
- 品质分支在运行时改写的挂件需要导入后再手改，或继续用经典面板粘贴。

[logic]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sck/sh_sck_studio.lua
[studio]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/swep_construction_kit/menu/studio.lua
[client]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/swep_construction_kit/client.lua
[tpik]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_tpik.lua
[save]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sck/cl_util.lua
