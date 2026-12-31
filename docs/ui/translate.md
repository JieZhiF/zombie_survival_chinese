# 翻译与文案

界面、武器名、提示消息的文案都走 `translate`。系统在两端各有一份实现：客户端按玩家自己的语言取，服务端固定默认语言（中文）；跨端提示用 `translate.ClientGet/ClientFormat` 按收件人语言发。文案本身在 `gamemode/languages/`，**每个键要在中文和英文各写一条**。

## 入口

| 函数 | 端 | 说明 |
| --- | --- | --- |
| `translate.Get(id)` | 两端 | 取当前语言的文本；找不到回退默认语言，再找不到返回 `@id@` |
| `translate.Format(id, ...)` | 两端 | `Get` + `string.format`，占位符个数必须匹配 |
| `translate.ClientGet(pl, id)` | 服务端 | 按玩家的 `gmod_language_rep` 取文本 |
| `translate.ClientFormat(pl, id, ...)` | 服务端 | 按玩家语言格式化 |
| `Player:PrintTranslatedMessage(type, id, ...)` | 服务端 | 向全体玩家广播一条已翻译的提示 |

客户端与服务端的语言来源：

- 客户端：`gmod_language` → `CurrentLanguage`，并镜像到 `gmod_language_rep` 供服务端读取。
- 服务端：`CurrentLanguage` 固定 `DefaultLanguage`（`zh-CN`），所以服务端日志与控制台输出恒为中文。

## 组成文件

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 翻译引擎 | [`sh_translate.lua`][translate] | `Languages` / `Translations` 注册表、查表与回退、`AddLanguage` / `AddTranslation` |
| 语言文件 | `gamemode/languages/*.lua` | 每个文件声明 `translate.AddLanguage(...)` 并向 `LANGUAGE` 写键值；共 11 种 |
| 键的使用方 | 各界面与武器文件 | `weapon_zs_<name>`、`weapon_zs_<name>_description`、`pinv_*`、`zs_*` 等 |
| 设置面板镜像 | [`sh_debugregistry.lua`][registry] 的 `ZS_OPTION` | 选项标签同样是翻译键，中英描述在描述符里 |

现有语言文件：中文（`zh-CN`）、英文（`en`）、丹麦语、荷兰语、法语、德语、意大利语、韩语、葡萄牙语、俄语、西班牙语。主维护的两份是中文和英文，其余按需补。

## 数据流

```mermaid
flowchart LR
  A["languages/*.lua"] --> B["LANGUAGE 表"]
  B --> C["translate.AddTranslation(id, text)"]
  C --> D["Translations[lang][id]"]
  E["translate.Get(id)"] --> F["CurrentLanguage 查表"]
  F -->|"未命中"| G["DefaultLanguage（zh-CN）"]
  G -->|"仍未命中"| H["@id@"]
```

- 语言文件是**自动扫描**的：`file.Find(GM.FolderName .. "/gamemode/languages/*.lua", "LUA")`，服务端 `include`，同时 `AddCSLuaFile` 下发客户端。
- `AddLanguage(short, long)` 的 `short` 必须是 GMod 菜单里的合法语言代码（`en`、`zh-CN`、`es-ES`…）。
- 键在 `LANGUAGE` 表里是**全局命名空间**：不同文件写同一个键会静默覆盖，后加载的赢。

## 注册与加载

- `sh_translate.lua` 在 `shared.lua` 里 include，早于绝大多数使用方；语言文件由它自己扫描。
- 新增语言文件不需要改任何清单：放进 `languages/` 就会被扫到，但客户端要重新进服才会下发。
- 新增翻译键不需要注册，直接在两份语言文件里写 `LANGUAGE.键 = "文本"`。

## 常改点

| 想改什么 | 改哪 |
| --- | --- |
| 加一条文案 | `languages/chinese_simple.lua` 和 `languages/english.lua` 各加一行；键名沿用现有前缀 |
| 带参数的文案 | 用 `translate.Format`，两份语言文件的 `%s` / `%d` 顺序必须一致 |
| 按玩家语言发提示 | 服务端用 `translate.ClientFormat(pl, ...)` 或 `pl:PrintTranslatedMessage(...)` |
| 武器名/描述 | `weapon_zs_<class>` 与 `weapon_zs_<class>_description`，SWEP 文件里用 `translate.Get` 取 |
| 面板文案 | 面板文件里 `translate.Get`；`pinventory` 的键清单在文件尾 |

## 坑

1. **只加中文会显示 `@id@`**。缺键不报错，界面直接出现占位符；上线前用中文文件做一次键差集对比。
2. **默认语言是 `zh-CN`，不是英文**。`english.lua` 文件头还写着「找不到回退英文」，那是旧注释，以代码为准。
3. **服务端恒用中文**。服务端写的聊天/日志如果直接 `translate.Get`，英文玩家也会收到中文；要按人发就用 `ClientGet` / `ClientFormat`。
4. **改完语言文件要重进服**。语言表在加载期构建，没有热重载；`refresh` 不会重新扫描。
5. **不是所有界面都走翻译**。倒地 HUD、部分调试文案是硬编码中文；改这些页面文案时别只在语言文件里找。
6. **同名键会静默覆盖**。加键前先在本仓库 grep 一次，避免覆盖其他模块的同名条目。

[translate]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_translate.lua
[registry]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_debugregistry.lua
