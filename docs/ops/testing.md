# 自动化测试

自动化测试工具链收敛在 [`tools/gmod-test/`][gmod_test]，权威协议与机上实测细节以 `tools/gmod-test/AGENTS.md` 与仓库根目录 `SPEC.md` §4.1 为准。

## 统一入口与分层

| 时机 | 命令 | 覆盖层级 |
| --- | --- | --- |
| 环境自检（约 30s） | `tools/gmod-test/doctor.sh` | 工具链、srcds、RCON、harness、Windows 客户端、报告目录 |
| 秒级纯逻辑反馈 | `tools/gmod-test/test-all.sh --fast` | L0 `pure` + `pure-logic`、L1 静态扫描（不启服） |
| 提交前 / 合流前 | `tools/gmod-test/test-all.sh` | L0 + L1 + L2 无头断言（自动起停隔离服 `27099`） |
| 改了 UI / 客户端 / 网络 | `tools/gmod-test/test-all.sh --visual` | 以上 + L3 Windows 客户端断言与窗口截图 |

**退出码契约**：`0` = 全部通过；`1` = 存在断言失败；`2` = 环境未就绪或目录不可写（未跑完，不等同通过）。

## 脚本清单

| 脚本 | 职责 |
| --- | --- |
| `test-all.sh` | 主入口：串行调度 L0 → L1 → L2 →（可选）L3，写聚合 JSON |
| `doctor.sh` | 环境检查并逐条给出修复建议 |
| `run-headless.sh` | L2 无头测试（支持 `--attach --port 27099` 附着已运行隔离服） |
| `visual-check.sh` | L3 视觉验证：部署客户端驱动 → 拉起 GMod → `SendLua` 注入 → 断言与窗口截图（默认 `--strict`） |
| `start-test-server.sh` | 起/查/停独立端口（`27099+`）隔离测试服 |
| `install-testharness.sh` | 同步 `harness/` 到 `addons/zz_ai_testharness/` |
| `gen-test-manifest.sh` | 壳侧扫描测试文件并生成 `lua/zz_ai_test_manifest.lua` |
| `scan-lua-registrations.sh` | L1 静态扫描：`include` 与 `AddCSLuaFile` 一致性及服务端进程时间戳漂移 |
| `pure-logic/run.sh` | 跑 `pure-logic/` 下 LuaJIT 纯逻辑脚本 |
| `gt_report.py` / `lib.sh` / `rcon.py` | 报告原子写入、端口隔离与 RCON 封装 |

## 测试套件清单

### L0 纯逻辑（不依赖 GMod）

- `tools/gmod-test/pure/`（LuaJIT 单测，17 份）：
  `05_sighting_resolver.lua`、`08_inventory_logic.lua`、`11_weapon_swap.lua`、`12_quality_naming.lua`、`13_fire_pipeline.lua`、`15_loader_seam.lua`、`19_deferred_hooks.lua`、`20_option_descriptors.lua`、`22_attack_profile.lua`、`23_debot_ai_nav.lua`、`24_debot_naveditor.lua`、`25_debot_zombie_p0.lua`、`26_debot_zombie_p1.lua`、`27_debot_zombie_p2.lua`、`28_welement_preview.lua`、`29_pointsshop_ammo_slider.lua`、`30_weapon_customize.lua`。
- `tools/gmod-test/pure-logic/`：`test_damagerules.lua`、`test_effectticks.lua`、`test_objecthealth.lua`。

### L2 无头断言（`harness/.../gamemode/tests/*.luatest`）

| 文件 | 覆盖内容 |
| --- | --- |
| `01_debugmenu.luatest` | `!debugmenu` 注册表、`ClampValue`、白名单、中英文本、网络字符串与权限 |
| `02_load_errors.luatest` | `AddCSLuaFile` 漂移检测（启动快照 vs 当前磁盘） |
| `03_code_hygiene.luatest` | 反模式扫描（`&&`、`||`、`!=`、`continue`、C 风格注释、延迟裸 `GM`） |
| `04_smoke.luatest` | 模式/回调/队伍/技能树/僵尸职业/弹药/翻译/字体/`NET_MSG` 冒烟 |
| `05_net_registry.luatest` | `NET_MSG` 唯一性与注册完整性 |
| `07_debot.luatest` | 内置 DEbot 运行时与导航回归（注意须移除外部 `addons/d3bot`） |

### 新增用例最小示例

- **新增 L0（推荐优先）**：在 `tools/gmod-test/pure/` 建 `<序号>_<主题>.lua`，纯 Lua 5.1/LuaJIT 编写、断言失败时 `os.exit(1)`；运行 `luajit tools/gmod-test/pure/<文件名>.lua` 验证。
- **新增 L2**：在 `tools/gmod-test/harness/lua/gamemodes/zombiesurvival/gamemode/tests/` 建 `<序号>_<主题>.luatest`，改完后执行 `tools/gmod-test/install-testharness.sh` 重建 `zz_ai_test_manifest.lua` 并同步进测试服。删除旧子系统时**必须同步删除或改写过期 `.luatest`**。

## 报告路径与 JSON 判定契约

AI 或 CI 判定一律读 `out/last-run.json` 与 `out/last-visual.json`，不要 grep stdout。归档目录按 `out/<日期>/<项目>/<时间戳>/` 组织，每项只保留最近 10 次；`out/latest` 软链指向最近一次运行目录。

```json
{
  "ok": true,
  "complete": true,
  "summary": { "layers": 4, "pass": 3, "fail": 0, "skip": 1, "error": 0 },
  "layers": [
    {
      "name": "headless",
      "status": "pass",
      "pass": 42,
      "fail": 0,
      "skip": 0,
      "warn": 0,
      "duration_s": 96.2,
      "log": "out/2026-11-07/test-all/20261107-130643/logs/headless.log",
      "detail": "total=42 map=zs_snow"
    }
  ]
}
```

| 字段 | 语义 |
| --- | --- |
| `ok` | `true` 表示没有 `fail` / `error`（可合流判定） |
| `complete` | `true` 表示没有 `skip`（所有期望层级均已实际执行） |
| `layers[].status` | `pass` / `fail` / `skip` / `error` |
| `layers[].detail` / `log` | 失败摘要与完整日志文件相对路径 |
| `out/last-visual.json` | L3 客户端 `[CHECK] PASS/FAIL` 断言计数与 `extra.screenshot` 截图绝对路径 |

## 常见踩坑

1. **停主服禁用 `./gmodserver stop`**：LinuxGSM 缺少 `command_stop.sh` 会卡在拉取；改用 `python3 tools/gmod-test/rcon.py --port 27088 --password <密码> "quit"`。
2. **测试服必须传 `-ip 0.0.0.0`**：本机 `/etc/hosts` 将主机名解析到 `127.0.1.1`，不传 `-ip` 会让 RCON 错绑地址造成假卡死（`lib.sh` 已固定加 `-strictportbind -ip 0.0.0.0`）。
3. **L3 只能走服务端 `SendLua` 两段式注入**：GMod 客户端维护静态 autorun 清单，后放入 `lua/autorun/` 的脚本不会被枚举执行；长脚本先落盘客户端 `data/zz_ai_visual.lua` 再用短引导 `CompileString(file.Read(...))()` 执行。
4. **RCON 注入需等 `#player.GetHumans() >= 1`**：`status` 报 `1 humans` 时玩家可能仍在 `spawning`，`player.GetAll()` 仍为空。
5. **完成标记判据**：轮询客户端完成标记必须同时满足「存在且与注入前不同」，防止误判开头删除旧标记的动作。
6. **harness 文件位置与时机**：必须在 `lua/gamemodes/<模式名>/gamemode/`（复数 `gamemodes`），且用 `hook.Add("Initialize")` 而非纯专用服不会触发的 `InitPostEntity`。

## 相关记忆

- [AI 自动测试统一入口与 JSON 判定契约](/memory/2026-11-02#ai-test-entrypoint)
- [移除旧系统时同步清理 `tools/gmod-test/harness/` 过期 `.luatest`](/memory/2026-12-07#cleanup-stale-luatest)
- [截图通过不等于 UI 通过：L3 必须断言](/memory/2026-11-02#l3-assertions)

[gmod_test]: https://github.com/JieZhiF/zombie_survival_modified_edition/tree/main/tools/gmod-test
