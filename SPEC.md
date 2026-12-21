# SPEC — 僵尸生存开发规范

> 最后核对：2026-11-02
> 适用范围：本仓库全部 Lua、Markdown、配置与素材改动；人、AI、脚本一视同仁。
> 本文件是**规则的唯一来源**。`AGENTS.md` 只回答「东西在哪」，不再回答「该怎么写」。

## 0. 适用范围与优先级

- 规则冲突时：`SPEC.md` > `AGENTS.md` > `docs/` 下的说明页。
- 事实冲突时（API 行为、加载顺序、界面实际表现）：**以实测代码和游戏内表现为准**，并立刻回来改本文件。规范不是用来压事实的。
- 本文件与代码不一致，视为 bug：改代码或改本文件，二选一，不能放着。
- 本文件按「改动」生效：老代码不主动回填，但你**改到哪，哪就得合规**。

### 0.1 动手前：先找现成的

用户让你做东西时，先确认是不是已经有现成实现，再决定自己写。

**必须查**：

- 新增功能、接入第三方库/素材/工具；
- 要用的 GLua API 你不熟，或报错信息看不懂；
- 需要一套完整流程（打包、测试、部署、UI 布局）。

**可以不查**：纯本地重构、改数值/文案、仓库里已有同类实现（那就读代码，别搜网页）。

**怎么查**：

1. GitHub 搜同类 gamemode / addon / 模块，关键词用 `gmod <功能>`、`garrysmod <功能>`；优先看有 star、近两年有提交的仓库。
2. 读它的实现思路，**不要整段抄**；引入外部代码必须能说清来源与许可证。
3. 查不到就明说「未找到现成实现，以下是自研方案」，不要假装调研过。

**怎么记**：提交正文或回复末尾写 `参考：<链接>`；结论不显然的，按第 1 节写进 memory。

### 0.2 不确定就查 GMod Wiki

- API 名称、参数顺序、返回值、回调触发时机：以 [GMod Wiki](https://wiki.facepunch.com/gmod/) 为准，**禁止凭记忆写**。
- Wiki 与仓库旧用法冲突时：以 Wiki + 游戏内实测为准，把差异写进 memory，并在提交正文说明。
- 引擎跑 LuaJIT：Lua 5.1 语义 + 部分 5.2 扩展；`continue`、`&&` 是 GLua 预处理语法，不是标准 Lua，不要拿 PUC Lua 的行为去推断。

## 1. 记忆（memory）

记忆解决一个问题：**下一个人（或下一个 AI）不必重新踩同一个坑**。

### 1.1 记什么

只记三类：

1. **重大改动**：改了系统结构、加载顺序、跨端契约、存档格式这类「不知道就会改错」的事。
2. **复杂问题的解法**：排查过程超过半小时、根因不显然、或推翻了最初判断的问题。
3. **AI 容易犯的错**：同一个坑被踩过两次以上，或某类改动反复需要人纠正。

**不记**：本次改了哪些文件（`git log` 有）、临时调试输出、显然的 API 用法、密钥与令牌、用户隐私。

### 1.2 放哪

- 正文：`docs/memory/YYYY-MM-DD.md`，一天一个文件，追加不覆盖。
- 索引：`docs/memory/index.md`，一行一条，按日期倒序。
- 草稿：`.scratch/memory-draft.md`（已 gitignore），任务进行中随手写。

### 1.3 流程

1. 任务中把候选条目写进草稿，一条一块，不追求措辞。
2. 任务结束，在回复末尾列出「拟写入记忆」，逐条给标题 + 一句话结论。
3. 用户确认（可以说「记」，也可以逐条删减）后，才追加到日期文件并更新 `index.md`。
4. 写入后清空草稿；**用户没确认就保留草稿**，下次继续用。

AI 可以自动写草稿，但**落盘前必须问**。没问就写进 `docs/memory/`，视为违规。

### 1.4 条目模板

```markdown
## 2026-10-27 注释行号漂移的检查方式

- 类别：AI 易错
- 结论：改完代码必须 `grep -n` 核对文件头里的行号，不能凭记忆写。
- 依据：原 `docs/audit/comment-drift*.md`（已于 2026-12-21 移除）记录 55 处注释与代码不符；
  被否决方案：靠人眼复查（漏检率高）。
- 落点：`SPEC.md` §3.4。
- 失效条件：无。
```

同一天多条时，标题末尾加 `{#稳定英文锚点}`，索引用它链接。`index.md` 一行一条：

```markdown
- 2026-10-27 [注释行号漂移的检查方式](2026-10-27.md#注释行号漂移的检查方式)（AI 易错）
```

### 1.5 维护

- 条目过时了不删，在标题后标 `（已失效）`，正文补一句「被 X 取代」。
- 同一个主题出现三条以上，合并成一条，旧条目标 `（已合并）`。
- 每季度复盘 `index.md`：反复出现的「AI 易错」升级成 SPEC 条款；只影响单个文件的细节留在 memory。
- `.workbuddy/` 已于 2026-10-27 删除；两条旧记录迁入 `docs/memory/2026-08-20.md`、`2026-08-21.md`，标注了来源。

## 2. 代码规范

### 2.1 命名与文件布局

- 文件名前缀决定 realm：`cl_` 客户端、`sv_` 服务端、`sh_` 共享、`obj_` 元表扩展；需要成对时用 `*_cl.lua` / `*_sv.lua`。
- 常量用 `SCREAMING_SNAKE_CASE`（`TEAM_HUMAN`、`SPEED_NORMAL`）。
- Gamemode 钩子写成 `GM:MethodName`，调用方用 `self` 或 `GAMEMODE:MethodName`。
- 武器是 `weapon_zs_*`；自定义实体是 `prop_*` / `logic_*`。
- 文件和目录用小写 + 下划线；中文只出现在注释、文档和语言文件里。
- 新文件放哪：

  | 要加的东西 | 放哪 | 还要做什么 |
  | --- | --- | --- |
  | 顶层共享 / 客户端 / 服务端逻辑 | `gamemode/sh_*.lua`、`cl_*.lua`、`sv_*.lua` | 无，放入即装载 |
  | VGUI 面板 | `gamemode/vgui/` | 无，目录级接管 |
  | 带 `server/`、`client/`、`shared/` 子目录的模块 | `gamemode/<name>/` | 在 `shared.lua` 加 `include_library("<name>")` |
  | 技能树节点 | `gamemode/skillweb/` | 走固定拆分链，见 2.2 |
  | 地图配置 | `gamemode/maps/<map>.lua` | 按地图名自动 include |

### 2.2 加载与注册（以实测为准）

- 顶层 `gamemode/*.lua` 由 `shared.lua` 里的 `loader.LoadDir(".")` 自动装载；`vgui/`（客户端 realm）和 `vault/` 同理。
- **`vgui/` 加载时序陷阱**：`shared.lua` 在 `cl_init.lua` 第 22 行执行 `loader.LoadDir("vgui")`，早于 `cl_util.lua`（`BetterScreenScale`）、`cl_font.lua`（`ZSFont`）以及仍在 `cl_init.lua` 手工清单里的旧 `vgui/*.lua`（如 `dmodelpanelex.lua`）。新加入 `vgui/` 的文件**顶层禁止**局部捕获 `BetterScreenScale` / `ZSFont` 等后续全局，也**禁止**在顶层直接 `vgui.Register(..., "旧控件")` 继承 legacy-wired 控件；必须放到运行时回调或 `Init()` 懒注册里解析。
- 手工 `AddCSLuaFile` / `include` 清单是历史双轨，被清单提及的文件会被识别为 legacy-wired 并让 loader 让位；**新文件不要再往清单里加**。
- 显式例外只有两处：`loader.RootExceptions`（`mapeditor.lua`、`cl_dermaskin_b.lua`）和 `register_only` 目录（`sck`、`skillweb`、`itemstocks`、`noxapi`）。
- 技能树不要加进 `skillweb/registry.lua`，改树文件，顺序固定：
  `registry_core.lua` → `registry_consts.lua` → `registry_mods.lua` → `skillweb_health/speed/support/building/gun/melee/custom.lua`
- `AGENTS.md` 旧条款「新 `cl_`/`sh_` 文件不在 `init.lua` 清单里就到不了客户端」已过时，以本节为准。

### 2.3 语法与校验

- 禁用 GLua 私有运算符：`!`、`!=`、`&&`、`||`；用 `not`、`~=`、`and`、`or`。
- 禁用 `continue`；用 `if/else` 或提前 `return`。
- 禁用 C 风格注释 `//`、`/* */`；用 `--`、`--[[ ]]`。
- 只认 LuaJIT。**禁止**用 PUC `luac` / `luac5.1` / `luac5.4` 判断语法，它们会把 `goto` 和 GLua 语法误报为错误。
- 每个改过的 `.lua` 在报告完成前跑一次：`luajit -bl <file> >/dev/null 2>&1`，退出码 0 才算过。
- 仓库里已有的违规（`continue`、`&&`、`//`）是已知反模式，**不要顺手大改**，除非任务就是清理它们。集中区域：`entities/weapons/swep_construction_kit/`、`entities/effects/`、武器动画文件。

检查改动：

```bash
git diff -U0 -- '*.lua' | grep -E '^\+[^+].*(&&|\|\||!=|//|continue)'
```

### 2.4 全局与延迟上下文

- 全局 `GM` 只在游戏模式文件**装载期**有效。任何延迟回调里（`timer.*`、`hook.Add`、`net.Receive`、`concommand.Add`、`cvars.AddChangeCallback`）读 `GM` 都可能崩。
- 延迟上下文用 `GAMEMODE`；需要在闭包里捕获时，在装载期写 `local gm = GM or GAMEMODE`。
- `function GM:Method()` 体内用 `self`，不要用全局 `GM`。
- 不新增全局变量。跨文件共享状态挂到 `GAMEMODE` 表上，并说明谁写谁读。
- 历史 bug：`cl_options.lua` 的透明度半径闭包、`skillweb/registry.lua` 的 `GM.Skills`（均已修，别照抄旧写法）。

### 2.5 性能

- **热点路径**（`Think`、`HUDPaint`、`Draw`、每帧计时器）必须把频繁访问的全局局部化：`local CurTime = CurTime`、`local M_Player = FindMetaTable("Player")`。
- 热点路径里禁止每帧建表、每帧 `FindMetaTable`、每帧字符串拼接。
- 非热点文件不强制抄一遍 `local pairs = pairs`；那是仪式，不是优化。
- 自定义 `table.Copy` 不能用于自引用表（`weapon_zs_base/cl_model.lua`、`weapon_zs_basemelee/animations.lua` 有明示），会死循环。

### 2.6 网络

- 消息名只能来自 `gamemode/net_messages.lua` 的 `NET_MSG`，禁止裸字符串 `net.Start("zs_xxx")`。
- 新增一条消息要做三件事：`NET_MSG` 加常量、`init.lua` 的 `AddNetworkStrings` 注册、发送端与接收端同时写。
- 服务端是权威。客户端发来的数据只当请求，不当事实；涉及金钱、血量、权限的判定必须在服务端重算。
- 高频同步先想清楚频率；能用 NW 变量/状态实体表达的，不要每帧发 `net`。

### 2.7 UI 与文案

- 新面板、新按钮、新提示的字符串走 `translate.Get` / `translate.Format`，并且 `languages/chinese_simple.lua` 与 `languages/english.lua` 同时加。
- 尺寸用 `BetterScreenScale`（`cl_util.lua`），不要写死像素。
- 字体在初始化时创建，不要在 `HUDPaint` 里 `surface.CreateFont`。
- 老面板里已硬编码的中文（如 `cl_init.lua` 的倒地 HUD）不要求回填；**新增文案必须双语**。
- 界面改动至少在 1080p 与 1440p 各看一次。

### 2.8 配置

- ConVar 注册在拥有它的模块里；不要为了集中而把模块 ConVar 塞进 `sh_options.lua`（`zs_downed.lua` 就是范本）。
- F4 设置项只改 `sh_debugregistry.lua` 的 `ZS_OPTION_DESCRIPTORS`，面板与调试镜像都从描述符生成，不手写行。
- 调试开关只加在 `ZS_DEBUG.Options`；权限由服务端 `zs_debugmenu_access` 校验，客户端只发请求。
- 面向玩家的数值（价格、倍率、冷却）优先给 ConVar 或配置表，不散落在逻辑里。

### 2.9 明令禁止

- **不得加入「付费获得游戏优势」**：`license.txt`（JBGM）明确禁止，这是仓库的红线。
- 不用已废弃的 `TrueVisibleFilters`（`sh_util.lua` 约 199 行），改用旁边的函数式过滤器。
- 不依赖 `draw.SimpleText` / `draw.DrawText` 的返回值：`perf/client/buffthefps.lua` 会 hook 掉。
- 不把 ADS 倍率当鼠标灵敏度；`SWEP.IronsightsMultiplier` 只允许经典狙击保留，普通枪用 `Magnification`。
- 不靠覆盖整个文件来改行为：优先 `hook.Add` + `gamemode.Call`（见作者 `scripting and addons.txt`）。

## 3. 注释规范

注释服务两个读者：**三个月后的你**，和**没有上下文的 AI**。既要通俗到能一眼看懂，也要专业到能直接定位。

### 3.1 文件头（区域图）

所有新建 `.lua` 必须写；超过 400 行、包含 3 个以上功能区的老文件，在被改动时补齐。模板：

```lua
--[[
    ALT 背包面板（SUNRUST 双栏）

    游戏内位置：持枪时按 ALT 打开；左栏物品列表、右栏详情、底部弹药横栏
    文件位置：
        本文件    vgui/pinventory.lua      面板主体：布局、列表、详情、交互
        关联      vgui/dammobar.lua        底部弹药横栏，本文件负责 dock 它（见 Init）
                  inventory/sv_net.lua     数据与同步，本文件只读，不写
    常改：
        格子尺寸        ITEM_W / ITEM_H      RebuildList 上方，L812
        配色            COL_*               文件顶部常量区，L40
        分类顺序        CATEGORIES          列表构建区，L905
    区域：
        1 常量与尺寸   2 生命周期   3 列表构建
        4 详情绘制     5 交互回调   6 网络与刷新
]]
```

硬规则：

- **游戏内位置**写「什么条件 + 按什么键 + 出现什么界面」，不写「客户端面板」这类废话。
- **文件位置**分「本文件 / 关联」两列；关联文件**必须双向提示**——`pinventory.lua` 提 `dammobar.lua`，`dammobar.lua` 头部也要提 `pinventory.lua` 以及自己被谁 dock。
- 关联文件超过 3 个时只列主要的，其余指到 `docs/` 对应领域页（`gameplay/`、`ui/`、`ai/`、`ops/`）。
- **常改**回答「想改 X 去哪里」，写「符号名 + 行号」，行号格式 `L812`；行号会漂，见 3.4 的核对义务。
- **区域**按功能分，不按代码顺序分；区域名用玩家/开发者看得懂的中文（「列表构建」而不是「第三段」）。
- 文件头不写作者、不写日期、不写 changelog。

### 3.2 类型注解（LuaLS / EmmyLua 风格）

用 LuaLS 注解，写在被描述对象的正上方：

```lua
---@class ZS_NAILINFO
---@field base string
---@field attach string
---@field pos Vector 钉子位置
---@field ang Angle 钉子角度

---@param ent Entity
---@param usehierarchy boolean|nil
---@return boolean
function GM:EvaluatePropFreeze(ent, usehierarchy)
```

范围：

- **新文件**：所有函数都要有 `---@param` / `---@return`（无参数可省 `---@param`，无返回值可省 `---@return`）。
- **改动的函数**：签名变了就必须补；只改函数体不强制。
- **公共契约**：`GM:` 钩子、`SWEP` / `ENT` 方法、`NET_MSG` 常量、全局函数，无论新旧都要带。
- `---@class` / `---@field` 只给「以表当对象用」的结构（存档结构、metatable 类、跨文件数据契约），不给普通配置表。
- 类型名用 GMod 习惯写法：`Player`、`Entity`、`Vector`、`Angle`、`table`、`string`、`number`、`boolean`、`function`；自定义结构用自己的 `---@class`。
- 需要表达可见性或继承时用 LuaLS 写法：`---@field public id string`、`---@class D3NavmeshNode : D3NavmeshItem`；只在真有继承关系时用。
- 注解是文档，不是运行时检查。**类型写错比不写更糟**，不确定就写宽类型或加注释说明。

### 3.3 行内注释

- 只写三类：**为什么这么做**、**这里的坑**、**不能破坏的不变量**。
- 不写「是什么」：「给玩家加血」这种注释，代码已经说了。
- 注释掉的代码一律删除；需要留历史就靠 `git`。
- 禁止 `!!!`、`???`、ASCII 艺术分隔线超过一行；区域分隔用 `-- =====` 一行即可。
- 中文注释，英文标识符；专有名词保留英文原文（`NW 变量`、`PIP`、`remantle`）。

### 3.4 同步义务（硬性）

- 改了行为，**同一提交内**必须核对该函数、该分支、该常量上的注释。
- 注释里出现的数字、阈值、调用顺序、键名，必须能在代码里对上；对不上就是 bug。
- **行号核对**：AI 改完文件后必须用 `grep -n` 重新确认文件头「常改」里的行号与实际一致，不能凭记忆写。改代码导致行号变化时，同提交更新。
- `TODO` / `FIXME` 必须带月份：`-- TODO(2026-10): 说明`；裸 `TODO` 视为未完成品，不允许提交。
- 注释审计不在每次提交做；大改前或每季度跑一轮，静态报告可归入 `docs/public/reports/`。

### 3.5 注解校验

- 仓库根目录放 `.luarc.json`，`runtime.version` 设为 `LuaJIT`，关掉 `undefined-global`、`undefined-field` 等噪音。
- 只要求「注解语法与类型名可解析」，不要求全仓库零告警；不设提交门槛（本项目没有 Lua CI）。
- 编辑器装 `lua-language-server` 即可；没装不影响提交，但 AI 写注解时要自查拼写。
- **已知限制**：GLua 的 `continue`、`&&`、`!` 是预处理器语法，LuaLS 会报语法错（例如 `status_human_holding/init.lua` 的两个 `continue`）。这类文件的合法性以 `luajit -bl` 为准，LuaLS 只用来查注解和类型，不要拿它当语法裁判。

## 4. 验证与测试

- **每个改过的 `.lua`**：`luajit -bl <file> >/dev/null 2>&1`，退出码 0。
- **全量语法**：`/lua-check`，它会把已知 GLua 语法与真错误分开。
- **运行时**：按 4.1 跑 `test-all.sh`；细节（隔离服、客户端注入、截图）见 `tools/gmod-test/AGENTS.md`。停主服务器用 RCON `quit`，不要用 `./gmodserver stop`。
- **界面**：1080p 与 1440p 各看一次；背包、商店、名片这类面板要真的打开看，不只看代码。L3 的 1280×720 截图不能替代这两档检查。
- **注释**：改完核对文件头行号（3.4）。
- **CI 现状**：只有 `docs.yml` 部署文档站，没有 Lua CI；别在提交信息里写「CI 通过」。

### 4.1 AI 自动测试（统一入口）

验证顺序固定，不要自己拼命令：

| 时机 | 命令 | 覆盖 |
| --- | --- | --- |
| 改完纯逻辑，想秒级反馈 | `tools/gmod-test/test-all.sh --fast` | L0 `pure` + `pure-logic`、L1 静态扫描 |
| 提交前 / 合流前 | `tools/gmod-test/test-all.sh` | 以上 + L2 无头断言（自动起停隔离服） |
| 改了 UI / 客户端 / 网络 | `tools/gmod-test/test-all.sh --visual` | 以上 + L3 视觉验证与客户端断言 |
| 第一次上手 / 怀疑环境 | `tools/gmod-test/doctor.sh` | 工具链、服务端、harness、客户端、报告 |

规则：

- **结论只读 JSON**：`tools/gmod-test/out/last-run.json` 的 `ok` / `complete` / `layers[]`；L3 的断言与截图在 `out/last-visual.json`。stdout 只用于排错，不作为判定依据。
- **产物按日期归档**：一次运行落在 `out/<YYYY-MM-DD>/<项目>/<时间戳>/`（内含 `report.json` + `logs/`），L3 截图落在 `out/<日期>/visual/`。`out/last-run.json`、`out/latest` 是稳定入口，归档改动不影响它们。每个项目保留最近 10 次。
- **跑前先验权限**：`test-all.sh` / `visual-check.sh` 会先真写一次探针，探测 `out/`、`garrysmod/data`、`garrysmod/addons`（L3 另加客户端 `data/`）。写不进去立即退出码 `2`，不允许跑到一半再卡在等报告上。
- **退出码**：`0` 全过；`1` 有断言失败；`2` 环境没准备好（没跑完）。**`2` 不等于通过**。
- **L3 是断言制**：客户端 `[CHECK]` 失败即退出码 1；截图只是证据之一，通过后仍要用 `read_image` 看一遍。
- **L2 的 `total=0` 视为失败**（测试清单缺失或 harness 未加载），不能因为「没报错」算过。
- 测试默认自己起停隔离服（27099+），不要求人工先起服；附着生产实例必须显式 `--port/--attach`，且不得重启它。停止一律走 RCON `quit`。
- **Skipped 不能当 Passed 汇报**：报告里要写明跳过的条目与原因（例如权限三级判定需要真人玩家）。
- 测试产物 `tools/gmod-test/out/` 不入库；新增测试层或改 JSON 字段，必须同提交更新本节与 `gt_report.py` 头部的协议说明。

交付前自查：

- [ ] 改过的文件都过 `luajit -bl`
- [ ] 没有新增 `!`、`!=`、`&&`、`||`、`continue`、`//`
- [ ] 新增网络消息已注册 `NET_MSG` + `AddNetworkStrings`
- [ ] 新增文案中英双语
- [ ] 文件头行号已核对
- [ ] 跑过 `test-all.sh`（或说明为何跑不了），`out/last-run.json` 的 `ok=true`
- [ ] L3 通过时看过截图（`read_image`），不是只看断言
- [ ] 需要时补了 memory 条目（并按 1.3 询问）

## 5. 提交与协作

### 5.1 提交信息

格式：`范围：摘要`，正文写动机与验证。

```text
背包：修复变体行在空槽位时错位

原因：RebuildList 在 item == nil 时仍按上一行的宽度排版。
验证：1080p 打开 ALT 背包，清空第一格后重排正常；luajit -bl 通过。
```

- 范围用功能名（`背包`、`开镜`、`PvE 倒地`），不用文件名。
- 摘要说结果，不说过程；一行说完。
- 一个提交只做一件事；修 bug 不夹带重命名或格式化。
- 规则变更与代码同提交：改了 SPEC 条款，提交里要包含 SPEC.md。

### 5.2 工作树纪律

- 不提交 `.opencode/`、`.omo/`、`.codegraph/`、`.scratch/`、`docs/node_modules/`、`tools/gmod-test/out/`。
- 提交前看 `git status`；出现上述路径说明 `.gitignore` 漏了或文件放错地方。
- 大文件（模型、贴图、音频）确认来源与许可证后再提交。

### 5.3 本文件怎么维护

- 规则变了就改，和代码同一个提交；不设 changelog，`git log` 够用。
- 顶部「最后核对」日期每次核对时更新。
- 每季度读 `docs/memory/index.md`，把反复出现的坑升级成条款，把过时条款删掉。

## 6. 附录：反模式清单

改完对照一遍，命中就改。

| 反模式 | 正确做法 | 检查 |
| --- | --- | --- |
| 延迟回调里用全局 `GM` | `GAMEMODE` 或 `local gm = GM or GAMEMODE` | 搜改动里的 `GM.` / `GM:` 是否在 timer/hook/net 内 |
| `!` `!=` `&&` `\|\|` `continue` | `not` `~=` `and` `or` / 提前 return | 2.3 的 `git diff` 命令 |
| `//` 或 `/* */` 注释 | `--` / `--[[ ]]` | 同上 |
| 用 PUC `luac` 验语法 | `luajit -bl` | 命令本身 |
| 裸字符串 `net.Start("zs_x")` | `NET_MSG` 常量 + `AddNetworkStrings` | 搜改动里的 `net.Start("` |
| 新面板字符串硬编码中文 | `translate.Get` + 中英双文件 | 搜改动里的中文字符串常量 |
| `TrueVisibleFilters` | 函数式过滤器 | 搜 `TrueVisibleFilters` |
| 依赖 `draw.SimpleText` 返回值 | 不依赖，另算宽度 | 搜 `= draw.SimpleText` |
| `table.Copy` 拷贝自引用表 | 深拷贝或显式复制 | 搜 `table.Copy` |
| 给付费玩家发游戏优势 | 只做外观/便利，不做数值 | 人工判断 + `license.txt` |
| 注释与代码不符 | 同提交修注释 | 3.4 的行号核对 |

## 参考

作者原版文档（`gamemodes/zombiesurvival/`，可能过时，冲突时以实测为准）：

- `convars.txt` — ConVar 列表、调试菜单入口与 `zs_debugmenu_access` 权限。
- `license.txt` — JBGM 许可证；禁止付费优势的依据。
- `scripting and addons.txt` — 作者维护的 hook 清单；`gamemode.Call` 用法。
- `mapping and new entities.txt` — 地图实体行为（`filter_team`、门、道具、动态刷怪）。
- `workshopdesc.txt` — 只能手动/SVN 安装，Workshop 不完整。
- `zombiesurvival.txt` — gamemode 清单与地图前缀。

仓库内：

- `docs/guide/architecture.md` — 三条装载腿、realm 判定、新文件放哪。
- `docs/reference/filemap.md` — 脚本生成的面板/消息/include 索引。
- `tools/gmod-test/AGENTS.md` — 无头测试、隔离服务器、截图流程。
- `d3bot`（同机另一 addon）`lua/d3bot/1_navmesh.lua:31` — `---@class` / `---@field` 写法样例。

外部：

- [GMod Wiki](https://wiki.facepunch.com/gmod/) — API 与回调的最终依据。
- [LuaLS annotations](https://luals.github.io/wiki/annotations/) — 注解语法。
- [LuaJIT](https://luajit.org/) — 运行时语义。
