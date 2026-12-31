# CS2 风格准星

准星系统对齐 CS2（2026-09 重做版）口径：采用**像素单位 + 基准高度分辨率无关缩放**、支持 **0–9 十种样式**、全/半描边与 RGBA 颜色通道，并提供定长 78 字符分享码（`ZSXH-2…`）。

## 入口与组成文件

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 准星渲染 | [`gamemode/cl_crosshair.lua`][cl_xh] | `ZSCrosshair`：缓存设置快照（仅 ConVar 或分辨率变化时重算）、提供 `XH.Draw(wep)` 与 `XH.DrawDot(wep)` |
| 分享码与默认值 | [`gamemode/sh_crosshaircode.lua`][sh_xh] | `ZSCrosshairCode.DEFAULTS`（唯一默认值来源）、`Encode` / `Decode` / `Apply` / `ResetToDefaults` / `IsDefault` 与客户端命令 |
| ConVar 注册 | [`gamemode/cl_options.lua`][cl_opt] | 从 `ZSCrosshairCode.DEFAULTS` 派生注册全部 `zs_xh_*` 客户端 ConVar |
| 调用点 | [`gamemode/obj_weapon_extend_cl.lua`][wep_ext] | `DrawWeaponCrosshair()` 调 `ZSCrosshair.Draw`；`DrawCrosshairDot()` 调 `ZSCrosshair.DrawDot`；狙击镜十字读取 `zs_xh_sniper_width` |
| 设置入口 | F4 → 武器设置 → 准星与瞄准镜（CS2） | 由 [`vgui/poptions.lua`][poptions] 与 [`sh_debugregistry.lua`][debugreg] 描述符驱动，关联[设置面板](/ui/settings) |

## 样式 0–9 对照表

| `zs_xh_style` | 名称 | 行为说明 |
| :---: | --- | --- |
| `0` | 动态十字 | `gap` 随 `InaccuracyPx(wep)` 全幅张开 |
| `1` | 动态圆 | 整圆环（`surface.DrawArc`），半径随 `extra * 0.5` 胀开 |
| `2` | 经典动态（分裂） | 每根臂裂成内外两段，外段按 `splitdist` 推开，分别受 `inneralpha`/`outeralpha` 控制 |
| `3` | 静态圆 | 固定半径 `gap + length` 的整圆环 |
| `4` | 静态十字（默认） | 固定 `gap` 四臂（开启 `zs_xh_t` 去上臂） |
| `5` | 静态十字（开火反馈） | 与样式 `0` 同源，但张开幅度减半（`extra * 0.5`） |
| `6` | 仅圆点 | 只绘中心方块（恒绘制，尺寸 = `thickness`） |
| `7` | 动态四角 | 四象限 L 形括号，弧长按 `splitratio` 缩放，随 `extra * 0.5` 张开 |
| `8` | 静态方框 | 固定外半宽 `gap + length` 的四边方框 |
| `9` | 静态四角 | 固定 `gap` 的四象限 L 形括号 |

## ConVar 完整对照表

全部默认值统一派生自 `ZSCrosshairCode.DEFAULTS`（[`sh_crosshaircode.lua:80`][sh_xh]）；像素类数值在绘制时乘 `scale = ScrH() / zs_xh_screenheight`。

| ConVar | 默认值 | 范围 | 说明 |
| --- | :---: | --- | --- |
| `zs_xh_style` | `4` | `0–9` | 准星样式 |
| `zs_xh_length` | `8` | `0–255` | 臂长（基准高度下像素） |
| `zs_xh_gap` | `4` | `0–128` | 中心间隙（CS2 语义：`0` 和 `1` 均贴住中心） |
| `zs_xh_thickness` | `2` | `0–32` | 线宽（绘制最小 `1`），同时决定中心点尺寸 |
| `zs_xh_dot` | `0` | `0/1` | 中心点开关（样式 `6` 恒开） |
| `zs_xh_t` | `0` | `0/1` | T 形准星（隐藏上臂） |
| `zs_xh_outline` | `1` | `0–2` | 描边模式：`0` 无 / `1` 全描边 / `2` 半描边（上+左） |
| `zs_xh_screenheight` | `1080` | `240–4320` | 分辨率无关换算的基准屏幕高度 |
| `zs_xh_dynamic_spread_limit` | `255` | `0–255` | 动态样式扩散上限（像素） |
| `zs_xh_dynamic_splitdist` | `3` | `0–127` | 样式 `2` 分裂推开距离（像素） |
| `zs_xh_dynamic_splitalpha_innermod` | `0` | `0–1` | 样式 `2` 内段透明度系数 |
| `zs_xh_dynamic_splitalpha_outermod` | `1` | `0.3–1` | 样式 `2` 外段透明度系数 |
| `zs_xh_dynamic_maxdist_splitratio` | `1` | `0–1` | 样式 `2` 最大分裂比例 / 样式 `7` 与 `9` 四角弧长比例 |
| `zs_xh_sniper_width` | `1` | `0–20` | 狙击镜全屏十字线宽（`0` 不画线） |
| `zs_xh_color_{r,g,b,a}` | `0,255,0,255` | `0–255` | 准星颜色 RGBA（默认纯绿） |
| `zs_xh_outline_{r,g,b,a}` | `0,0,0,255` | `0–255` | 描边颜色 RGBA（注意前缀不是 `zs_xh_outline_color_`） |

## 分享码格式（`ZSXH-2…`）与控制台命令

固定长度 **78 字符**：`前缀 "ZSXH-" (5) + 版本 "2" (1) + 14 个 4 位十六进制字段 (56) + 2 个 8 位 RGBA 颜色块 (16)`。

- **字段顺序**（见 `ZSCrosshairCode.FIELDS`，新增只能追加到末尾并升版本号）：
  `style` → `length` → `gap` → `thickness` → `dot` → `t` → `outline` → `screenheight` → `dynamic_spread_limit` → `dynamic_splitdist` → `dynamic_splitalpha_innermod` → `dynamic_splitalpha_outermod` → `dynamic_maxdist_splitratio` → `sniper_width` → `color(RRGGBBAA)` → `outline_color(RRGGBBAA)`。
- **浮点量化**：`0–1` 浮点字段乘 `100` 取整后写为 4 位十六进制，解码时除 `100` 并夹紧范围。
- **版本校验**：v1 → v2 删除了「跟随后坐力」字段；传入旧版本、非法字符、截断或多余尾部数据均明确返回 `nil, reason`，不做静默容错。
- **客户端控制台命令**：
  - `zs_crosshair_code`：生成当前代码，打印到聊天栏并复制到剪贴板。
  - `zs_crosshair_apply <代码>`：校验并写回全部 `zs_xh_*` ConVar。
  - `zs_crosshair_reset [force]`：弹确认框恢复 `DEFAULTS`；传 `force` 跳过确认（供脚本调用）。

## 与机瞄 / 狙击镜交互

- **总开关**：遵守引擎 ConVar `crosshair`（不为 `1` 时直接跳过绘制）。
- **机瞄淡出**：`AlphaMul(wep)` 按 `1 - wep:GetIronsightDelta()` 平滑淡出；若玩家开启 `zs_ironsightscrosshair` 且处于 `GetIronsights()`，则保持 `alpha = 1`。
- **狙击镜全屏十字**：`obj_weapon_extend_cl.lua:274` 独立读取 `zs_xh_sniper_width` 与 `zs_xh_screenheight` 计算像素线宽（`0` 时隐藏十字线），不随准星颜色变化。
- **越肩遮挡提示**：`DrawCrosshairDot()` 在 `ZSCrosshair.DrawDot` 之后仍保留 ZS 专有红圈提示（`GAMEMODE.LastOTSBlocked`）。

## 坑

1. **默认值只改 `ZSCrosshairCode.DEFAULTS`**：`cl_options.lua`、`cl_crosshair.lua` 与 `ResetToDefaults()` 全部从此表派生；改后需确保 `DEFAULTS` 所有字段均在 `FIELDS` 范围内（往返编解码一致）。
2. **描边色前缀陷阱**：实际注册名是 `zs_xh_outline_{r,g,b,a}`，不是 `zs_xh_outline_color_*`。
3. **圆环没有半描边方向语义**：样式 `1` / `3` 处于 `outline == 2` 时绘内侧细描边，而非“上+左”。
4. **渲染热路径复用**：`cl_crosshair.lua` 通过 `cvars.AddChangeCallback` 失效缓存并复用 `cachedSettings` / `drawCol` / `drawOCol`，不要在 `XH.Draw` 中每帧 `new Color`。
5. **1080p / 1440p 缩放**：默认 `screenheight = 1080`，`1440p` 下 `sniper_width = 1` 仅约 `1.33px`，如需粗线应调至 `2`。

[cl_xh]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_crosshair.lua
[sh_xh]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_crosshaircode.lua
[cl_opt]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_options.lua
[wep_ext]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/obj_weapon_extend_cl.lua
[poptions]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/poptions.lua
[debugreg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua
