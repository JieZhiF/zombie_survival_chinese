# 设置面板（F4）

玩家按 F4 打开设置。面板本身不定义「有哪些设置」：一行设置 = 一条 `ZS_OPTION` 描述符（写 ConVar 名、类型、范围、文案），面板只负责按描述符生成控件。改设置项通常只动两处：`sh_debugregistry.lua` 的描述符 + `poptions.lua` 的分组行。

## 入口

| 动作 | 代码路径 | 结果 |
| --- | --- | --- |
| 按 F4（`GM:ShowSpare2`） | [`init.lua`][init_spare2] `pl:SendLua("MakepOptions()")` | 打开设置窗口（单例） |
| 切大类 / 子类 | `CreateTopCategoryBar` / `UpdateSubCategoryList` | 重建右侧内容 |
| 改一项 | 控件的 `onselect` → `ZS_OPTION.Write` | 写 ConVar，触发 `cl_options.lua` 的变更回调 |
| 关窗 | `closeBtn.DoClick` | 移除面板，不保存额外状态 |

分类固定为：界面和 HUD（HUD / 准星 / 颜色 / 名片 / 字体）、游戏性、环境与效果、武器设置。大类与子类的表在 `PopulateOptionsData()` 里。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 面板 | [`vgui/poptions.lua`][poptions] | 窗口、分类、控件生成（复选框/滑块/颜色/下拉/字体）、名片子页 |
| 描述符 | [`sh_debugregistry.lua`][registry] 的 `ZS_OPTION` | `ZS_OPTION_DESCRIPTORS`：ConVar → kind / label / min / max / decimals / choices |
| ConVar 注册 | [`cl_options.lua`][cl_options] | `RegisterClientConVar`：创建 ConVar、镜像到 `GM` 字段、注册变更回调 |
| 文案 | `languages/*.lua` | 描述符的 `label` 是翻译键（`Option_*`），中英各一条 |
| 字体 | `cl_font.lua` + `ZSFont` | 全量字体定义 + 实时字体编辑器，独立保存 |

## 数据流

```mermaid
flowchart LR
  A["F4 / ShowSpare2"] --> B["MakepOptions"]
  B --> C["PopulateOptionsData：分类 + 行表"]
  C --> D["ZS_OPTION.Bind(row)：补 type/label/范围/choices/读写"]
  D --> E["AddCheckbox / AddSlider / AddColorMixer / AddComboBox"]
  E -->|"onselect"| F["ZS_OPTION.Write(key, value)"]
  F --> G["ConVar:SetValue"]
  G --> H["cl_options 变更回调：更新 GM 字段 / 重绘"]
```

- `ZS_OPTION.Bind(row)` 只认 `row.key`：类型、文案、范围、下拉项、默认值与读写闭包全部从描述符补。行里写了 `adapter = true` 则原样返回（显式保留手写控件）。
- `ZS_OPTION.Read` / `Write` 默认操作同名 ConVar；ConVar 本体由 `cl_options.lua` 的 `RegisterClientConVar` 注册。
- 设置**即时生效**：没有 Apply 按钮，写 ConVar 后由 `cl_options.lua` 的回调更新 `GM` 字段与渲染。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 加一个开关/滑条/下拉 | 在 `ZS_OPTION_DESCRIPTORS` 加一条，再在 `poptions.lua` 对应子类加一行 `{ key = "zs_xxx" }` |
| 改范围 / 步进 / 选项 | 描述符的 `min` / `max` / `decimals` / `choices` |
| 改文案 | 描述符 `label` 指向的 `Option_*` 键，中英各一条 |
| 新 ConVar | `cl_options.lua` 用 `RegisterClientConVar`（保存 + 回调）；不要再手写 `CreateClientConVar` |
| 名片子页 | `poptions.lua` 的 `OptionsData.NameCard`（组合框是 `adapter`，见[名片系统](/ui/namecards)） |
| 字体 | `ZSFont`（`cl_font.lua`）与 `OpenRealtimeFontEditor()` |

## 坑

1. **描述符和行缺一不可**。只加描述符不会出现在面板；只加行且没有描述符时，`Bind` 原样返回，控件会缺类型/范围/读写。
2. **`label` 是翻译键不是文本**。直接写中文会显示原文，英文玩家也不翻译。
3. **`kind` 决定控件**。`slider` 必须给 `min`/`max`（可带 `decimals`），`combo` 必须给 `choices`，否则控件退化或丢选项。
4. **`adapter = true` 不是偷懒**。名片（需要网络鉴权）、默认团队（两个 ConVar 复合）、分划板样式（动态来源）、颜色四元组、字体行都必须手写，并在行旁注明原因。
5. **ConVar 要在客户端注册**。描述符只做读写适配，不会替你创建；服务端 ConVar 不应出现在这个面板。
6. **F4 同时是名片入口**。名片选择在设置里，改「F4 打开什么」会同时影响名片与其他设置项。

[init_spare2]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua#L889
[poptions]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/poptions.lua
[registry]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua#L64
[cl_options]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_options.lua#L15
