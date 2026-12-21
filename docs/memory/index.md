# 开发记忆

记录三类：**重大改动**、**复杂问题的解法**、**AI 容易犯的错**。写入规则见仓库根目录 `SPEC.md` 第 1 节。

条目按日期存放（`YYYY-MM-DD.md`），本页只做索引，按日期倒序。

| 日期 | 主题 | 类别 |
| --- | --- | --- |
| 2026-12-21 | [VitePress 文档站双受众架构与全量游戏数据自动扫描契约](2026-12-21.md#docs-dual-audience-and-gamedata-scanner) | 重大改动 |
| 2026-12-21 | [VitePress / Vue 3 静默陷阱：Mermaid 换行折叠、scoped CSS 覆写 `.dark`、非根 `base` 前缀与 `history.state`](2026-12-21.md#vitepress-vue-mermaid-dark-base-pitfalls) | AI 易错 |
| 2026-12-21 | [Lua 静态数据扫描的继承链、攻击来源优先级与译文对齐契约](2026-12-21.md#gamedata-scanner-inheritance-and-attack-precedence) | 复杂问题的解法 |
| 2026-12-15 | [武器重组机模块化配件改造架构与双端持久化契约](2026-12-15.md#weapon-customize-contract) | 重大改动 |
| 2026-12-15 | [子视口 3D 槽位精确投影与 SCK 第三人称枪械水平对齐](2026-12-15.md#subviewport-3d-proj-and-align) | 复杂问题的解法 |
| 2026-12-15 | [`vgui/` 自动装载早于 `cl_util`、`cl_font` 与 legacy-wired 旧控件](2026-12-15.md#vgui-load-order-before-cl-util) | AI 易错 |
| 2026-12-14 | [积分商店 Worth 化、弹药滑动条契约与毛玻璃/关闭按钮陷阱](2026-12-14.md#pointsshop-ammo-slider-and-worth-blur) | 重大改动 |
| 2026-12-14 | [VGUI 武器第三人称 `WElements` 预览与卡片禁 3D 契约](2026-12-14.md#welement-vgui-preview-and-card-no3d) | 复杂问题的解法 |
| 2026-12-07 | [部署物与电视 `SetupPlayerVisibility(pl)` 按观看者/操控态隔离契约](2026-12-07.md#deployable-pvs-isolation) | 重大改动 |
| 2026-12-07 | [多 Bot 定时器严禁用 `SteamID64()` 命名，且异步回调须预缓存 `EntIndex()`](2026-12-07.md#bot-timer-id-and-entindex-cache) | AI 易错 |
| 2026-12-07 | [多监听者 `net.Receive` 必须转发到共享 `hook.Run`](2026-12-07.md#shared-net-receive-hook) | AI 易错 |
| 2026-12-07 | [DEbot 绕墙能力一致、卡门后路障优先与低矮台阶起跳契约](2026-12-07.md#debot-door-barricade-and-wall-routing) | 复杂问题的解法 |
| 2026-12-07 | [掉落物 `prop_weapon` / `prop_invitem` 隐藏底模前须校验骨骼与子模型创建](2026-12-07.md#dropped-item-sck-bone-guard) | 复杂问题的解法 |
| 2026-12-07 | [VGUI 毛玻璃 RT 必须在 `PreDrawHUD` 下采样，严禁放 `PostRender`](2026-12-07.md#pinv-blur-predrawhud) | AI 易错 |
| 2026-12-07 | [技能树实时生效权限校验与确定性位流排序契约](2026-12-07.md#skillweb-auth-and-bitorder) | AI 易错 |
| 2026-12-07 | [实体反查索引契约：`object._HoldingStatus` 与 `cons._Nails`](2026-12-07.md#entity-reverse-indexes) | 重大改动 |
| 2026-12-07 | [DEbot FlowField 下坡快路径与每 Tick A* 预算契约](2026-12-07.md#debot-flowfield-and-astar-budget) | 重大改动 |
| 2026-12-07 | [客户端特效共享 `ParticleEmitter` 与 SCK `ClientsideModel` 回收契约](2026-12-07.md#client-emitter-and-sck-lifecycle) | AI 易错 |
| 2026-12-07 | [`status__base` 玩家级状态索引 `pPlayer._Statuses` 与惰性清理契约](2026-12-07.md#player-status-index) | 重大改动 |
| 2026-12-07 | [`sv_nailsave` 磁盘缓存失效点与 Bot 过滤契约](2026-12-07.md#nailsave-cache-and-bot-guard) | 重大改动 |
| 2026-12-07 | [`ZSDamageRules.Run` 递归深度 `ctx` 池化与 `ProjectileTraceAhead` 双射线契约](2026-12-07.md#damagerules-ctx-pool-and-proj-trace) | 复杂问题的解法 |
| 2026-12-07 | [DEbot `WorldCache` 精确白名单、`StartCommand` 复用表与 SourceNav 阻塞缓存契约](2026-12-07.md#debot-hotpath-invariants) | 重大改动 |
| 2026-12-07 | [移除旧系统时同步清理 `tools/gmod-test/harness/` 过期 `.luatest`](2026-12-07.md#cleanup-stale-luatest) | AI 易错 |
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
