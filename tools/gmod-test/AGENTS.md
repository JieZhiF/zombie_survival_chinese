# tools/gmod-test/

**Updated:** 2026-11-02

Read this before starting a server, running a headless test, injecting client Lua, or taking a screenshot. The procedures below were measured on this machine. When a step here disagrees with a script in this folder, the script wins.

## 自动化测试与截图（AI 可自主执行）

本项目原来是「Purely manual in-game testing」。现在有了一套可在无人类操作下
跑起来的测试与视觉验证工具链，位于 `tools/gmod-test/`。

### 一句话用法（AI 首选入口）

```bash
# 0. 先自检环境（30 秒内告诉你哪层能跑、缺什么、怎么修）
tools/gmod-test/doctor.sh

# 1. 全套：纯逻辑 → 静态扫描 → 无头断言（自动起/停隔离服）→ JSON + 退出码
tools/gmod-test/test-all.sh

# 2. 加视觉验证（拉 Windows 客户端、跑客户端断言、截图）
tools/gmod-test/test-all.sh --visual

# 只想快速看逻辑（约 30 秒，不启服）
tools/gmod-test/test-all.sh --fast
```

`test-all.sh` 的退出码就是结论：`0` 全过、`1` 有断言失败、`2` 环境没准备好
（没跑完，不等于通过）。**AI 读 `tools/gmod-test/out/last-run.json`，不要 grep stdout。**

| 产物 | 内容 |
|---|---|
| `out/last-run.json` | 最近一次聚合报告：`ok` / `complete` / `summary` / `layers[]`（每层的 pass/fail/skip、耗时、日志、失败详情） |
| `out/last-visual.json` | L3 视觉层报告：客户端断言 pass/fail、截图绝对路径 |
| `out/latest` | 指向最近一次运行目录的软链（`report.json` + `logs/` 就在里面） |
| `out/<日期>/<项目>/<时间戳>/` | 一次运行的归档：`report.json` + `logs/`（`headless.log` / `static.log` / `pure.log` / `visual.log`） |
| `out/<日期>/visual/debugmenu-<时间戳>.png` | L3 截图，AI 用 `read_image` 看 |

`out/` 按 **日期 → 项目 → 时间戳** 分三层，不再把结果堆在根目录：

```
out/
├── 2026-11-07/
│   ├── test-all/20261107-130643/{report.json,logs/}
│   ├── test-all/20261107-130914/{report.json,logs/}
│   ├── visual/debugmenu-20261107-131502.png
│   └── doctor/doctor-20261107-132413.json
├── 2026-11-06/
├── last-run.json      # 稳定指针，别去猜路径
├── last-visual.json
├── last-headless-report.txt
└── latest -> 2026-11-07/test-all/20261107-130643
```

`test-all.sh` → `test-all/`、`visual-check.sh` → `visual/`、`doctor.sh --json` → `doctor/`，
各自落在当天日期目录下，互不覆盖。

每个项目只保留最近 **10 次**运行，更早的自动删除；日期目录空了也一并清掉。
**要读结果就读 `out/last-run.json` 或 `out/latest/`**，这两个入口不会因为归档而失效。

**跑之前先检查权限**：`test-all.sh` / `visual-check.sh` 在动手前会真写一次探针文件，
探测 `out/`、`garrysmod/data`、`garrysmod/addons`（L3 另加客户端 `data/`）。
哪个写不进去就直接 **退出码 2** 并说明修法，而不是跑到一半卡在等报告上：

```
[gmod-test] 目录不可写：/home/viola/serverfiles/garrysmod/data（harness 报告 zs_test_report.txt）
[gmod-test]   修法：用 danger-full-access 提权重跑（默认 workspace-write 只允许写 addons/）
[gmod-test]         确认真是权限位问题再 chmod：ls -ld '/home/viola/serverfiles/garrysmod/data'
```

**这台机器上几乎总是沙箱，不是权限位**：`garrysmod/data` 是 `drwxr--r--` 看着像 POSIX 问题，
但同样 `755` 的 `cfg/` 也写不进去、`chmod` 一次都没生效过 —— DSH 在 syscall 层就拒了。
所以提示先让人提权，`chmod` 只在确认真是权限位时才提。

单独调某一层时仍可直接跑原脚本（`run-headless.sh` / `visual-check.sh` / 纯逻辑），
但合流前的门禁统一用 `test-all.sh`。

### 各层与命令

```bash
# L2：逻辑测试（附着到在跑的服；不起服时用 test-all.sh 自动起）
tools/gmod-test/run-headless.sh --attach --port 27099

# 静态扫描：include ↔ AddCSLuaFile 一致性 + 坑 1 时间戳检测（不用起服）
tools/gmod-test/scan-lua-registrations.sh

# L3：视觉验证（起 Windows 客户端 → 连接 → 客户端断言 → 截图）
tools/gmod-test/visual-check.sh --attach
```

**L3 现在是断言制**（2026-11-02 起）：客户端驱动会写 `[CHECK] PASS|FAIL` 行，
`visual-check.sh` 默认 `--strict` —— 菜单没开、面板尺寸异常、中文缺失、流程没跑完
都会让 L3 **退出码 1**，不再「有截图就算过」。只想出图不改退出码用 `--no-strict`。
`zs_debugmenu_access` 由 EXIT trap 无条件还原（中途失败也不会把权限留在 1）。

### 工具清单

| 文件 | 作用 |
|---|---|
| `test-all.sh` | **AI 主入口**：纯逻辑 → 静态 → 无头 →（可选）视觉，聚合 JSON + 退出码 0/1/2 |
| `doctor.sh` | 环境自检：工具链 / srcds / RCON / harness / Windows 客户端 / 报告，逐条给修法 |
| `gt_report.py` | 报告工具：init/add/finish 原子写 JSON（`last-run.json` / `last-visual.json`） |
| `lib.sh` | 公共库：端口隔离、精确清理、RCON 封装、启动后端抽象 |
| `scan-lua-registrations.sh` | 静态扫描：注册一致性、（坑 1）客户端文件是否比服务器进程新 |
| `install-testharness.sh` | 把 `harness/` 同步进 `addons/zz_ai_testharness/` |
| `gen-test-manifest.sh` | 壳侧扫描测试文件 → 生成 `lua/zz_ai_test_manifest.lua` |
| `start-test-server.sh` | 起/停一个隔离测试服（独立端口 27099 + 独立进程组） |
| `visual-check.sh` | L3 编排：装客户端脚本 → 拉起 GMod → 连接 → 注入驱动 → 截图 → 落工作区 |
| `screenshot.ps1` | Windows 按**窗口**抓图（PrintWindow/DWM，不拍整个桌面） |
| `client-autotest.lua` | 客户端驱动脚本（**不是** autorun；落到客户端 `data/` 后由服务端 `SendLua` 注入执行） |
| `rcon.py` + `rcon_client.py` | RCON 客户端（内核复用已有 QQ RCON 机器人，处理了两个协议坑） |
| `harness/` | 被测无关的测试 harness（独立 addon，删掉即完全失效） |

### 起 / 停服务器

```bash
# 起主服（27088）。需要 danger-full-access：LinuxGSM 要 fork tmux
cd /home/viola && ./gmodserver start

# 停：**不要用 `./gmodserver stop`** —— lgsm/modules/command_stop.sh 缺失，
# 每次 stop 都会去 GitHub（不可达）/ Bitbucket（404）拉取并失败。
# 用 RCON quit，立刻释放端口、tmux session 自行消失：
python3 tools/gmod-test/rcon.py --port 27088 --password <RCON_PASSWORD> "quit"

# 隔离测试服（27099+）
tools/gmod-test/start-test-server.sh            # 起
tools/gmod-test/start-test-server.sh --status   # 查
tools/gmod-test/start-test-server.sh --stop     # 停
```

### L3 客户端驱动通道（关键设计）

客户端脚本**不能**靠 `lua/autorun/` 自启（原因见「视觉验证注意」）。实际通道是：

```
WSL 写脚本 → 客户端 <GarrysMod>\garrysmod\data\zz_ai_visual.lua
            ↓
RCON → lua_run player.GetHumans()[1]:SendLua(
         [==[CompileString(file.Read("zz_ai_visual.lua") or "","zz_ai_visual")()]==])
            ↓
客户端自跑：等就绪 → 开调试菜单 → 等布局稳定 → 写 [CHECK] 断言行 → 引擎截图 → 完成标记
            ↓
WSL 轮询客户端 data/ 里的标记（判据是「存在且与注入前不同」）→ PowerShell 截图 → read_image
```

要点（都踩过）：

- 注入目标用 `player.GetHumans()[1]`；**等 `#player.GetHumans() >= 1`** 再注入。
  `status` 里的 `1 humans` 会在玩家还处于 `spawning` 状态时就报出来，
  此时 Lua 侧 `player.GetAll()` 还是空表 —— 注入会 `attempt to index a nil value`。
  驱动侧因此做了重试（实测要重试到第 ~11 次）。
- 长脚本走两段式（先落盘再短引导），因为 RCON 命令有长度上限。
- 完成标记的轮询判据必须是「存在**且**与注入前不同」：驱动在开头会删掉陈旧标记，
  只看「不同」会把这次删除误判成完成，导致提前 ~7 秒截图（拍到还没开菜单的画面）。

### AI 判定契约（读 JSON，不读 stdout）

`out/last-run.json` 的字段是稳定的，脚本只增不改：

```json
{
  "ok": true,            // 没有 fail/error —— 可以合流
  "complete": true,      // 没有 skip —— 该跑的层都跑了
  "summary": { "layers": 4, "pass": 3, "fail": 0, "skip": 1, "error": 0 },
  "layers": [
    { "name": "headless", "status": "pass", "pass": 42, "fail": 0,
      "skip": 0, "warn": 0, "duration_s": 96.2,
      "log": "out/2026-11-07/test-all/20261107-130643/logs/headless.log", "detail": "total=42 map=zs_snow" }
  ]
}
```

判定顺序：`ok=false` → 先看 `layers[]` 里 `status` 为 `fail`/`error` 的层；
`detail` 给失败摘要，`log` 给完整输出。L3 的客户端断言在
`out/last-visual.json` 的 `layers[0].pass/fail` 与 `extra.screenshot`。

### 测试套件（`harness/.../tests/*.luatest`）

| 文件 | 内容 |
|---|---|
| `01_debugmenu` | 调试菜单数据层：注册表结构、ClampValue 边界、白名单、中英文本、网络字符串、权限 |
| `02_load_errors` | 坑 1：AddCSLuaFile 漂移检测（启动快照 vs 当前磁盘） |
| `03_code_hygiene` | 反模式扫描：`&&` `\|\|` `!=` `continue`、C 风格注释、延迟上下文裸 `GM` |
| `04_smoke` | gamemode 冒烟：模式/回调/地图/队伍/技能树/僵尸职业/弹药/翻译/字体/NET_MSG |
| `05_net_registry` | NET_MSG 每条唯一且已注册、可枚举面无裸消息字符串残留 |

### 必须知道的坑（都是实测踩出来的）

1. **harness 的位置**：addon 的 `lua/autorun/server/` **早于 gamemode 切换**执行
   （那时 `GAMEMODE` 还是 sandbox）。真正的 harness 必须放在
   `lua/gamemodes/<模式名>/gamemode/`（**gamemodes 复数**）。
2. **触发时机**：`hook.Add("InitPostEntity")` 在纯专用服务器上**永不触发**（无玩家）。
   用 `hook.Add("Initialize")`（gamemode 的 `GM:Initialize` 是它的监听器，后加载者后执行）。
3. **GLua 的文件系统是受限的**：`file.Find`/`file.Read` 只能访问**被引擎挂载过**的路径。
   子目录（如 `gamemode/itemstocks/`）枚举不到也读不到 → 磁盘遍历类检查一律放壳侧。
4. **`AddCSLuaFile("x")` 的路径相对于调用它的文件所在目录**解析，不是仓库根。
5. **命令行 `+foo 1` 在 srcds 的 Lua 里读不到**（`GetCommandLine()` 返回空串，
   `GetConVar("command_line")` 也不含）→ 参数走生成的配置文件
   `lua/zz_ai_test_config.lua`。
6. **GLua 没有 `loadstring`**，用 `CompileString(src, chunkname)`。
7. **GMod 专用服务器没有可用的 stdout 控制台回显**：`-console` + 重定向也读不到
   `echo` 的输出。要回读控制台只能走 RCON。
8. **RCON 协议两个坑**（已在 `rcon_client.py` 处理）：认证先回一个 type0 回声包再回
   判定包，不排空会污染下一次读取；exec 响应**没有终止包**，只能靠安静间隔判定结束。
9. **srcds 可以在这个环境里起**（旧结论「沙箱内必然卡死在 `SteamAPI_Init`」已实测推翻）：
   走 LinuxGSM 正常路径 `cd /home/viola && ./gmodserver start` 完全成功，服务器可用、
   客户端能连入并 spawn。裸 `setsid srcds` 那条路才是会卡住的。
   注意 `danger-full-access` 仍然是需要的 —— LinuxGSM 要 fork tmux，
   在 `workspace-write` 下 `fork` 被拒。停止请用 RCON `quit`
   （LinuxGSM 的 `stop` 是坏的，见「起 / 停服务器」）。
10. **秒级启动的错觉**：启动到 `Changing gamemode` 只要 ~6s，但之后
    `Initializing Steam libraries` → 地图加载会有 1~3 分钟静默期，属正常。
11. **`status` 的两个不可靠字段**：`uptime` 的 `map` 段在这台服上**恒为 `1s`**，
    不能用来判断地图是否加载完；`players` 会**包含 bot**。
12. **测试服必须传 `-ip 0.0.0.0`**（2026-11-02 新增，踩过一次「假卡死」）：
    本机 `/etc/hosts` 把主机名解析到 `127.0.1.1`。不传 `-ip` 时 srcds 只把
    RCON 绑在 `127.0.1.1:<port>`，而工具连 `127.0.0.1`，于是永远等不到 ——
    日志停在 `SteamInternal_SetMinidumpSteamID ... [API loaded no]`（这行是**正常**的），
    看起来像 SteamAPI 卡死，实际服务端已经跑起来了：
    `ss -ltnp | grep :27099` 能看到监听；用 tmux / FIFO 给它发 `status` 有响应。
    `lib.sh` 的 `gt_start_server` 现在固定加 `-strictportbind -ip 0.0.0.0`，
    `gt_rcon_wait_ready` 在 60s 后会打印「监听地址 vs 检查地址」的直接诊断。
    另外 `srcds_run_x64` 是**会自动重启子进程的包装脚本**，清理要连包装一起杀
    （`gt_kill_test_server` 按端口匹配会把两者都覆盖）。
13. **客户端注入有长度上限**：RCON 单条命令过长会得到
    `WARNING: Command too long... ignoring!` + `Cbuf_AddText: buffer overflow`，
    命令被整条丢弃（退出码仍是 0，必须查文本）。长脚本一律走
    「先写客户端 `data/`，再注入短引导代码」的两段式（见「L3 客户端驱动通道」）。

### 视觉验证注意

- 客户端连接用 **WSL 的局域网 IP**（`hostname -I`），**不是 `127.0.0.1`**。
  实测 `+connect 127.0.0.1:27088` 会一直 `Retrying 127.0.0.1:27088...` 连不上。
- 截图走 `screenshot.ps1` 的 `printwindow` 方式，**不会拍到整个桌面**；
  抓不到才回落到屏幕拷贝。
- **客户端 `lua/autorun/` 不会被枚举、也不会被执行**（2026-09-20 实测，推翻了
  旧文档里「用 `+exec <cfg>` 或 `lua_openscript` 显式加载」的说法 ——
  `lua_openscript_cl` 被引擎拦下，回 `ConCommand is blocked!`）。
  实测覆盖 3 个位置 × 4 次冷启动，并且 `sv_allowcslua 1` 与客户端 `-allowcslua`
  **都无效**。客户端内部自问自答给出的权威证据：

  ```
  file.Read("autorun/client/zz_probe_root.lua","LUA")  → 成功（LEN=444）
  file.Exists(同一个路径,"LUA")                        → false
  file.Find("autorun/client/*.lua","LUA")              → 只有随游戏发行的 6 个文件
  ```

  即文件「可读但不可枚举」，GMod 客户端维护着一份 autorun 清单，
  后放进去的文件不在清单里 → 不执行。**唯一可用的通道是服务端 `SendLua`**：

  ```
  RCON: lua_run player.GetHumans()[1]:SendLua(<code>)
  ```

  它不需要客户端安装任何东西，且实测在 `sv_allowcslua 0`（生产默认）下照常生效。
  长脚本要先写到客户端 `data/zz_ai_visual.lua`，再注入
  `CompileString(file.Read("zz_ai_visual.lua") or "","zz_ai_visual")()`
  —— `visual-check.sh` 的 `gt_client_run_script` 就是这么做的。
- **客户端文件写入对扩展名有白名单**：实测 `file.Write`/`file.Append` 写
  `xxx.txt`、`xxx.dat` 成功，而 `xxx.log` 和**不带扩展名**的名字**静默失败**
  （不报错，文件就是不出现）。所以进度日志必须叫 `zs_ai_visual_log.txt`。
- 客户端**没有 `file.Remove`**（存在的是 `file.Delete`）；写了会
  `attempt to call field 'Remove' (a nil value)`。用时先探测。
- 客户端**没有 `game.IsLoading`**（实测 `type` 为 `nil`），别拿它当加载完成判据。
- 客户端**没有 `gui.HideLoadingScreen`**（实测 `type` 为 `nil`）。

### 视觉验证的已知外观问题（不影响验收）

这台机器上客户端进服后，**加载画面的 HTML 覆盖层不会消失**（背景一直有
"About This server / Rules / Reporting" 白板），几分钟后依然如此，
与调试菜单本身无关（HUD 正常、菜单正常、可交互）。因此截图背景会带这块白板。
菜单窗口、左侧分类、开关控件、中文描述、中文字体都能看清，验收不受影响。

### 顺带确认的一个真实问题（**已确认，未修**）

`GM:AddResources()`（`gamemode/init.lua`，`function GM:AddResources` 仍在约 434 行）只 `resource.AddFile` 了 4 个旧字体：

```lua
resource.AddFile("resource/fonts/typenoksidi.ttf")
resource.AddFile("resource/fonts/hidden.ttf")
resource.AddFile("resource/fonts/ghoulfriaoe.ttf")
resource.AddFile("resource/fonts/remingtonnoiseless.ttf")
```

`content/resource/fonts/` 下共 9 个 ttf，另外 5 个**没有任何 `resource.AddFile` 引用**。
2026-09-20 用 L3 链路拿到了一组 **1:1 对应的硬证据**：客户端 `console.log` 里
`Failed to load custom font file` 出现的文件，**正好就是这 5 个未登记的**；
4 个已登记的字体一次都没报错。

```
Failed to load custom font file '.../content/resource/fonts/harmonyos_sans_sc_regular.ttf'
Failed to load custom font file '.../content/resource/fonts/notosanssc-regular.ttf'
Failed to load custom font file '.../content/resource/fonts/harmonyos_sans_naskh_arabic_regular.ttf'
Failed to load custom font file '.../content/resource/fonts/sourcesans_pro_regular.ttf'
Failed to load custom font file '.../content/resource/fonts/sourcesans_pro_semibold.ttf'
```

（共 45 条，去重后正好这 5 个文件；路径是客户端 workshop 挂载的那份 gamemode。）

**注意**：即便如此，这台机器上调试菜单的中文渲染是**正常**的（`read_image` 看过，
无方块）—— 说明有回退字体兜底。所以「干净客户端会变方块」仍是**未验证的推断**，
不是实测结论。

修法很简单（在 `GM:AddResources()` 里补 5 行 `resource.AddFile`），
但要权衡：HarmonyOS SC 8.2MB + NotoSansSC 10.6MB，会给每个客户端增加约 19MB 下载量。
因此**没有擅自修改**，留给你决定。

名片材质（`materials/namecards/`）
已经在 `AddResources` 里按目录登记，不要和这 5 个字体混为一谈。

## 纯逻辑测试（秒级反馈，不启服）

改 module 层纯逻辑（解析器 / 规则序列 / 调度器 / 数据 interface）时，**先跑纯逻辑
测试，再跑 run-headless**：纯逻辑层逐文件 `luajit` 直跑、秒级反馈、不需要 srcds；
run-headless（L2）作最终 gate。两套基建都在仓库里，退出码 0 = 全过、1 = 有断言失败：

| 目录 | 跑法 | 内容 |
|---|---|---|
| `tools/gmod-test/pure/` | `luajit tools/gmod-test/pure/05_sighting_resolver.lua`（逐文件直跑） | 工单单测：`05_sighting_resolver` / `08_inventory_logic` / `11_weapon_swap` / `12_quality_naming` / `13_fire_pipeline` / `20_option_descriptors` |
| `tools/gmod-test/pure-logic/` | `tools/gmod-test/pure-logic/run.sh`（聚合跑完全部） | module 本体直跑：`test_objecthealth` / `test_damagerules` / `test_effectticks`（工单 09/10/23） |

约定：

- **`pure/`**：每文件自带 GLua 桩与断言，按脚本自身路径定位被测实现后 `dofile`
  （cwd 不敏感，仓库根任意位置可跑）；一个工单（或一组工单）一个文件。
- **`pure-logic/`**：测试 `dofile` **上线的 module 本体**（`gamemode/sv_objecthealth.lua`
  / `sv_damagerules.lua` / `sv_effectticks.lua` —— 只在调用期用 GLua 全局，测试负责
  打桩），所以测的就是部署的那份代码，不是复制品。`run.sh` 聚合输出与退出码；
  module 目录可用环境变量 `ZS_GAMEMODE_DIR` 覆盖。测试内新增的假 ent/dmginfo/玩家
  是 interface 的可执行规格（例：假 dmginfo 单独驱动伤害规则）。
- **与 run-headless（L2）的分工**：纯逻辑先行（改完即跑，覆盖簿记数值、间隔/条件、
  顺序防漂移这类可判定断言），headless 作 gate（合流前跑，覆盖注册一致性、真实
  net / 文件系统 / 加载链）。纯逻辑绿 ≠ gate 绿，两层都要过。
- **同期新增冒烟断言** `harness/lua/gamemodes/zombiesurvival/gamemode/tests/05_net_registry.luatest`
  （gate 侧）：NET_MSG 每条唯一且已注册、gamemode 可枚举面无裸消息字符串残留
  ——守住「常量表即注册表」不变量（NET_MSG 推导注册见 `gamemode/net_messages.lua`）。

—— 核心 seam 组补充（工单 04/09/10/23 收尾）
