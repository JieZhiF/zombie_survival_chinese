# 自动化测试（骨架 / 待补）

> **状态：骨架页**。自动化测试的权威流程与协议以 `tools/gmod-test/AGENTS.md` 和仓库根目录 `SPEC.md` §4.1 为准，本页仅提供站内导航。

## 统一入口（`tools/gmod-test/`）

| 时机 | 命令 | 覆盖 |
| --- | --- | --- |
| 秒级纯逻辑反馈 | `tools/gmod-test/test-all.sh --fast` | L0 `pure` + `pure-logic`、L1 静态扫描 |
| 提交前 / 合流前 | `tools/gmod-test/test-all.sh` | 以上 + L2 无头断言（自动起停隔离服） |
| 改了 UI / 客户端 / 网络 | `tools/gmod-test/test-all.sh --visual` | 以上 + L3 视觉验证与客户端断言 |
| 环境自检 | `tools/gmod-test/doctor.sh` | 工具链、服务端、harness、客户端、报告 |

## 经核实的脚本清单

- `tools/gmod-test/test-all.sh`
- `tools/gmod-test/doctor.sh`
- `tools/gmod-test/run-headless.sh`
- `tools/gmod-test/visual-check.sh`
- `tools/gmod-test/start-test-server.sh`
- `tools/gmod-test/install-testharness.sh`
- `tools/gmod-test/gen-test-manifest.sh`
- `tools/gmod-test/scan-lua-registrations.sh`
- `tools/gmod-test/pure-logic/run.sh`
- `tools/gmod-test/lib.sh`

## 相关记忆

- [AI 自动测试统一入口与 JSON 判定契约](/memory/2026-11-02#ai-test-entrypoint)
- [移除旧系统时同步清理 `tools/gmod-test/harness/` 过期 `.luatest`](/memory/2026-12-07#cleanup-stale-luatest)
- [截图通过不等于 UI 通过：L3 必须断言](/memory/2026-11-02#l3-assertions)

## 待补清单

- [ ] 新增 L0/L2/L3 用例的最小示例与目录约定
- [ ] `out/last-run.json` 与 `out/last-visual.json` 关键字段速查
