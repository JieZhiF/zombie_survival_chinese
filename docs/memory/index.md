# 开发记忆

记录三类：**重大改动**、**复杂问题的解法**、**AI 容易犯的错**。写入规则见仓库根目录 `SPEC.md` 第 1 节。

条目按日期存放（`YYYY-MM-DD.md`），本页只做索引，按日期倒序。

| 日期 | 主题 | 类别 |
| --- | --- | --- |
| 2026-12-05 | [DEbot 黑名单边 TTL 与门实体不拉黑契约](2026-12-05.md#debot-blacklist-ttl-and-doors) | 重大改动 |
| 2026-12-05 | [SourceNav 反向 FlowField 入边与 Area ID 键契约](2026-12-05.md#sourcenav-flowfield-incoming-and-id-key) | 复杂问题的解法 |
| 2026-12-05 | [ZSDowned 服务端救人者字段契约](2026-12-05.md#zsdowned-server-rescuing-field) | AI 易错 |
| 2026-12-05 | [启用 ZSC 内置 DEbot 时需移除外部 addons/d3bot](2026-12-05.md#builtin-debot-external-override) | AI 易错 |
| 2026-11-21 | [ZSC 内置机器人单模结构与外部机器人零冲突切换](2026-11-21.md#builtin-debot-single-mode) | 重大改动 |
| 2026-11-21 | [GMod include 相对路径、ConCommand 与 file.Write 白名单陷阱](2026-11-21.md#gmod-include-and-filewrite-rules) | AI 易错 |
| 2026-11-21 | [导航网格按需自动释放：DATA 域不读取插件内文件](2026-11-21.md#navmesh-auto-release) | 复杂问题的解法 |
| 2026-11-21 | [LuaJIT debug.sethook 根尾调用栈饱和与两阶段无污染剖析](2026-11-21.md#luajit-sethook-root-tailcall) | 复杂问题的解法 |
| 2026-11-21 | [ZSC 与内置 DEbot 跨模块契约对齐](2026-11-21.md#zs-bot-contract-alignment) | 重大改动 |
| 2026-11-08 | [UI 缩放口径统一：1080p 基准 + 单一最小下限](2026-11-08.md#ui-scale-unified-1080) | 重大改动 |
| 2026-11-08 | [非 ZS 面板接入缩放：本地兜底 + 字体重建](2026-11-08.md#non-zs-addon-scale) | 复杂问题的解法 |
| 2026-11-08 | [纯 LuaJIT 测试缺 GMod 字符串扩展](2026-11-08.md#pure-test-missing-gmod-string-ext) | AI 易错 |
| 2026-11-08 | [ZS 核心现代化第一批](2026-11-08.md#zs-core-modernization-1) | AI 易错 |
| 2026-11-07 | [幽灵血「减半」口径统一](2026-11-07.md#phantom-health-half) | 重大改动 |
| 2026-11-02 | [AI 自动测试统一入口与 JSON 判定契约](2026-11-02.md#ai-test-entrypoint) | 重大改动 |
| 2026-11-02 | [测试服 RCON 绑到 127.0.1.1 造成的「假死」](2026-11-02.md#rcon-bind-127-0-1-1) | 复杂解法 |
| 2026-11-02 | [截图通过不等于 UI 通过：L3 必须断言](2026-11-02.md#l3-assertions) | AI 易错 |
| 2026-11-02 | [加载期裸读 GAMEMODE 会中断整份客户端文件](2026-11-02.md#gamemode-nil-at-load) | AI 易错 |
| 2026-11-02 | [harness 配置的两个静默失败：include 相对路径与清理顺序](2026-11-02.md#harness-config-silent-miss) | 复杂解法 |
| 2026-11-01 | [UI 尺寸不能「屏幕比例 × BetterScreenScale」双重缩放](2026-11-01.md#ui-double-scale) | AI 易错 |
| 2026-11-01 | [缩放字体必须在 OnScreenSizeChanged 重建](2026-11-01.md#font-rebuild-on-resize) | 重大改动 |
| 2026-11-01 | [给按 BSS 布局的面板加缩放字体副本，不要改原字体](2026-11-01.md#scaled-font-copies) | 复杂解法 |
| 2026-10-27 | [建立 SPEC.md，规则从 AGENTS.md 迁出](2026-10-27.md#spec-migration) | 重大改动 |
| 2026-10-27 | [AGENTS.md 的「文件登记」条款已过时](2026-10-27.md#stale-loading-rule) | AI 易错 |
| 2026-10-27 | [注释行号必须用 grep 核对](2026-10-27.md#line-number-check) | AI 易错 |
| 2026-08-21 | [sv_sigils 崩溃与阵营偏好本地化](2026-08-21.md) | 复杂解法 / 重大改动 |
| 2026-08-20 | [DrawCircle 参数签名崩溃](2026-08-20.md) | 复杂解法 |
