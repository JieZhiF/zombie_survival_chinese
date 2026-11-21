# 交接文档（2026-10-26）

> 范围：`docs/` 开发知识库、三轮注释审计、1 个代码修复。
> 状态：**全部未提交**；工作树在本次工作开始前就是脏的（146 个改动文件）。
> 读者：接手这个仓库的下一位开发者 / AI。先读完这一页，再决定提交还是继续审计。

## 一分钟版

- 建了一套与代码同仓库的 VitePress 开发知识库，解决「一个界面分散在多个文件里、查不到全貌」。
- 做了四轮「注释断言 vs 代码事实」审计，订正 **55 条注释**，修了 **2 个代码 bug**（`parsenal.lua` 的 `groupStart`、`basefood` 的幽灵血阈值）。
- 撤回过 **2 条误报**（`logic_infliction` 的 `Infliction`、`electron` 的双视图链路），原因写在下面的「审计方法」里。
- 2026-10-26 续作：P0 的 **6 条代码疑点已全部修代码**（`basefood` 的幽灵血阈值按「过半」语义改为比例判定）。
- 2026-10-26 续作二：补完**武器长尾**（第四轮），订正 12 条注释，报告见 `docs/audit/comment-drift-round3.md`。
- 2026-10-26 续作三：补齐 4 个功能页（倒地与救援 / 武器基础类 / 调试菜单 / 翻译与文案）、术语表、按任务索引。
- 2026-10-26 续作四：再补 3 个功能页（商店与军械库 / 名片系统 / 设置面板），并同步 `AGENTS.md` 里过时的倒地与武器基类章节。
- 站点构建通过、本地预览可用；GitHub Pages workflow 已写好，但**没有 commit、没有 push、没有开启 Pages**。

## 交付物

| 内容 | 路径 | 说明 |
| --- | --- | --- |
| 站点配置 | `docs/.vitepress/config.mts` | VitePress 1.6.4；base 按 `GITHUB_REPOSITORY` 自动推导；中文分词搜索 |
| 首页 | `docs/index.md` | 三条入口：功能页 / 架构 / 文件地图 |
| 指南 | `docs/guide/` | 开始使用、架构与加载顺序、文档写作约定 |
| 系统总览 | `docs/systems/index.md` | 14 个子系统的入口与核心文件 |
| 功能页 | `docs/features/` | 背包、商店与军械库、职业选择、技能树、倒地与救援、武器基础类、名片系统、设置面板、调试菜单、翻译与文案；每页按「入口 → 组成 → 数据流 → 修改点 → 坑」写 |
| 术语表 | `docs/reference/glossary.md` | `ZSDowned`、remantle、quality、trinket、SCK、PIP 等自造词与易混项 |
| 文件地图 | `docs/reference/filemap.md` | **生成物**：1854 个 Lua、47 个面板、121 条 `NET_MSG`、342 条 include 边 |
| 生成脚本 | `docs/scripts/gen-filemap.mjs` | 扫 `vgui.Register` / `NET_MSG` / `include` / `loader.LoadDir` |
| 审计报告 ×4 | `docs/audit/comment-drift*.md` | 按轮次记录候选、证据、处理、存疑、未覆盖 |
| 发布流水线 | `.github/workflows/docs.yml` | push 到 `main` 且改 `docs/**` 时构建并部署 Pages |
| 依赖锁 | `docs/package.json` / `package-lock.json` | CI 用 `npm ci` |

本地预览：`http://127.0.0.1:4173/`（当前由本会话的后台进程提供；会话结束可能消失，重启命令见下）。

## 怎么跑

```bash
cd /home/viola/serverfiles/garrysmod/addons/zombie_survival_change/docs
npm install                 # 首次
npm run dev                 # http://localhost:5173，热更新
npm run filemap             # 重新生成 reference/filemap.md
npm run build               # 构建，含死链检查
npm run preview -- --port 4173 --host 127.0.0.1
```

注意：

- `docs/node_modules/` 约 305MB，已 gitignore；CI 用 `npm ci`，不要把它提交进去。
- **预览进程只认启动时的文件列表**。新增 `.md` 页面后必须重启 preview（只重建 dist 不够），否则新页面 404。`npm run dev` 没有这个问题。
- 改 `docs/reference/filemap.md` 只能改脚本后重跑，不要手改生成物。

发布：

```bash
cd /home/viola/serverfiles/garrysmod/addons/zombie_survival_change
git add docs .github/workflows/docs.yml .gitignore
git commit -m "docs: ZS 开发知识库与注释审计"
```

推送后到仓库 **Settings → Pages → Source** 选 **GitHub Actions**。`base` 会按仓库名自动变成 `/<repo>/`，fork 不用改代码；自定义域名用 `DOCS_BASE` 覆盖。站点里代码链接默认指向 `JieZhiF/zombie_survival_chinese@main`，用 `DOCS_REPO` / `DOCS_BRANCH` 覆盖。

## 本次改了什么

### 1. 文档站（全部新增，未提交）

24 个 Markdown 页面 + VitePress 配置/主题 + 生成脚本 + workflow + `.gitignore` 里的 `docs/node_modules`、`docs/.vitepress/{cache,dist}`。

内容口径：**规则不重复写**。写法规则（命名/注释/提交/记忆）以仓库根 `SPEC.md` 为准，`AGENTS.md` 只回答「东西在哪」；本站管「跨文件的拼装关系」。功能页末尾的坑如果和规则重复，以 `SPEC.md` 为准。

### 2. 注释订正（55 条，47 个文件）

| 轮次 | 范围 | 订正 | 报告 |
| --- | --- | --- | --- |
| 一 | `gamemode/`（价格、Worth、Dsidemenu/DAmmoCounter、第 4/5 列） | 11 | `docs/audit/comment-drift.md` |
| 二 | `entities/weapons`（18 把武器伤害注释全是代码值的一半）+ `weapon_zs_base/shared.lua` | 19 | `docs/audit/comment-drift-entities.md` |
| 三 | 基类武器 / 变体 / 实体 / 特效（特效「收缩」实为扩张等） | 13 | `docs/audit/comment-drift-round2.md` |
| 四 | 武器长尾（近战 6 把仍是翻倍前旧值、magnum、teslakatana、hunter_bear、doomcrab 半径/伤害错位、eraser 措辞） | 12 | `docs/audit/comment-drift-round3.md` |

每轮都只改注释行，未改逻辑、字符串或顺序；所有改动文件都跑过 `luajit -bl <file> >/dev/null`（不是 `luac`）。

**关于「武器伤害注释是一半」**：`Primary.Damage` 在 `weapon_zs_base/sh_shoot.lua` 里直接传给 `FireBulletsLua`，后者 `for i=0, num-1` 每颗子弹都用全额 `damage`。`git log -S` 显示 `1d7151a「PvE 化改造 + 平衡调整」` 把伤害整体翻倍，注释没跟上。

### 3. 代码修复（1 条）

`gamemode/vgui/parsenal.lua:931`：`groupStart = 0` → `8`。`0` 在 Lua 中为真，原逻辑会让所有行下移且分组线永不绘制；改成 8 后第 8 行（`ConeMin`）前恢复分组线。未做游戏内视觉验证（本机没有 GMod 客户端）。

### 4. P0 续作（2026-10-26：6 条代码修复）

上一轮留下的 6 条 P0 全部修代码：`status_medrifledefboost` 的未定义 `applier`、`projectile_tithonus` 的重复
`PhysicsCollide` + 未定义 `source`、`glon.lua` 的 Player 编解码、`weapon_zs_basemelee` 的图标间距、
`projectile_harpoon_te` 的死字段，以及 `weapon_zs_basefood` 的幽灵血阈值（改为 `GetMaxHealth() * 0.5` 才减半）。
逐条结论与证据见「待办 → P0」。6 个文件全部过 `luajit -bl`，未做游戏内验证。

## 审计方法（下次继续时照这个来）

1. **只把代码行当证据**。注释之间互相印证不算，`AGENTS.md`、旧文档、提交信息也不能单独当证据（提交信息可作为「意图」的辅证）。
2. 先按模式抓候选（数字/清单/默认值/「仅」「已废弃」「收缩/扩张」），再逐条回代码核对；不要通读全库。
3. **跨文件断言必须全仓库 grep**。判断「无消费者 / 只写不读 / 仅某端」时，必须给出读取点或写入点的 `文件:行`。
4. 分三档：`确认不符`（能指出矛盾代码行）、`存疑`（无法证实，不改）、`相符`。只改「一句话能说对」的注释。
5. 发现代码疑似 bug：只报告，不改代码，也不改注释去迁就。

### 已撤回的误报（教训）

| 结论 | 为什么错 | 正确事实 |
| --- | --- | --- |
| `logic_infliction` 的 `Infliction`「只写不读」 | 只看当前文件，没全仓库搜 | `gamemode/init.lua:1959` 读 `ent.Infliction <= infliction`，作为 `OnInflictionReached` 的触发阈值；只是不回写 `GAMEMODE.CappedInfliction` |
| `weapon_zs_electron` 空 `CalcViewModelView` + 自定义 `GetViewModelPosition`「两条链路只能活一条」 | 没查引擎基座行为 | 本机 `garrysmod/gamemodes/base/gamemode/cl_init.lua:555-575`：`GM:CalcViewModelView` **先后调用** `GetViewModelPosition` 和 `CalcViewModelView`，后者返回 `nil` 时保留前者结果 |

## 待办

### P0：6 条代码疑点（2026-10-26 续作已全部处理）

| 位置 | 原问题 | 结论 | 处理 |
| --- | --- | --- | --- |
| `entities/weapons/weapon_zs_basefood/init.lua:31` | 注释「幽灵血过半」vs 代码 `> 0.5`（绝对值，几乎任何幽灵血都触发） | 确认：按「过半」语义，阈值应是最大生命的一半 | 改为 `GetPhantomHealth() > GetMaxHealth() * 0.5` 才减半；`- 0.5` 仍是恢复倍率减量 |
| `entities/entities/status_medrifledefboost/init.lua:43` | 使用未定义的 `applier` | 确认：同文件只有 `self.Applier` | `applier` → `self.Applier` |
| `entities/entities/projectile_harpoon_te/init.lua:14` | `TicksLeft` 只赋值、全仓库无读取 | 确认：流血按 `NextDamage` 时间结算 | 删除死字段，注释写明按时间结算 |
| `entities/weapons/swep_construction_kit/glon.lua:121` | Player 编码用 `EntIndex`、解码用 `player.GetByID`（UserID） | 确认 | 编码改 `o:UserID()`（含 `ValidEntity` 判空） |
| `entities/weapons/weapon_zs_basemelee/cl_init.lua:211` / `:239` | 总宽按间距 10 算，实际每步 `+50` | 确认 | 提取 `local spacing = 50`，总宽与三处步进统一 |
| `entities/entities/projectile_tithonus/init.lua` | 两个同名 `PhysicsCollide`（后者覆盖前者）；`source` 未定义 | 确认 | 删重复回调；`source` → `self:ProjectileDamageSource()` |

验证口径：6 个文件均过 `luajit -bl`。`basefood` 改为比例阈值后，`obj_entity_extend_sv.lua` 的
`HealPlayer` 也统一为「幽灵血 > 最大生命 50% 才把治疗倍率 -0.5」，两处同一口径。

2026-11-07 用 `tools/gmod-test/test-all.sh` 跑过两次，均 `ok=true`：

| 层 | 结果 |
|---|---|
| pure-logic | 3/0/0 |
| pure | 10/0/0 |
| static | 2/0/0 |
| headless | 44/0/1（`total=45 map=zs_snow`） |
| visual | 未请求（`--visual` 才跑） |

第一次 headless 失败过两次，都**不是本仓库 Lua 的问题**，而是测试工具与环境：

1. **`04_smoke.luatest` 的 NET_MSG 抽查会洪泛**。旧写法对每个消息名 `pcall(net.Start, name)`
   而不 `net.Send`，后续 `net.Start` 全部报「already started」并打堆栈，日志洪泛后超时。
   已改为 `util.NetworkStringToID(name) == 0` 判「未注册」，实测告警从 111 条降到 0 条。
2. **沙箱拒绝写 `garrysmod/data`**。harness 用 `file.Write("zs_test_report.txt","DATA")` 落报告，
   写不进去时静默失败，`run-headless.sh` 一直等 `DONE` 直到超时；日志停在
   `[ZS-TEST] SUMMARY ...` 之后没有任何后续行，看起来像「测试卡死」。
   `chmod` 改不动（不是 POSIX 权限位问题），必须用 `danger-full-access` 提权跑。

两项都已固化进工具：`lib.sh` 的 `gt_check_env_writable` 在跑之前真写一次探针，
不可写就 **退出码 2**（环境未就绪）；`doctor.sh` 同样把这几个目录当显式检查项报出来。
`complete=false` 现在只在真跳层时出现，不再因为超时而误判。


### P0 遗留（无）

无。上表 6 条已闭环。

### P1：审计长尾（收益递减）

- 武器：第四轮已把「带数字断言的注释」扫完（240 条候选 / 122 个文件，逐条复核约 150 条）。
  剩下是**无数字**的注释与变体里未命中的文件；第四轮另发现 2 条代码疑点（`colossus` 穿透 off-by-one、
  `firesword`/`firesword_x` 分支描述与 `×0.9` 相反），见 `docs/audit/comment-drift-round3.md`。
- 实体：`status_*` 约 24/93、`prop_*` 约 16/47、`projectile_*` 约 20/57；`logic_*`、`env_*`、`info_*`、`trigger_*` 基本没看。
  **这是下一轮的起点**；建议先跑「注释数字 vs 同文件字段」的机器对撞。
- 特效：90 个里约 22 个打开过，材质/音效文件是否真实存在未验证。
- 所有结论都是静态代码事实，**没有起服务器验证**；如需运行期结论，用 `tools/gmod-test/`（先读它的 `AGENTS.md`）。

### P2：发布

- `git add` 时注意：工作树里有大量**先于本次工作**的逻辑改动（`sh_options.lua` 的 ZSDowned 迁移、`weapon_zs_proliferator`/`juggernaut` 的 `FireRate/FirePayload` 重构等）。不要 `git add -A` 一把梭；按 `docs/`、workflow、以及注释文件分批提交。
- `docs/` 目前是 untracked；Pages 需要在仓库设置里手动开启。

## 工作树与运维提醒

- 开始时工作树已脏（146 个改动文件），本次工作只新增 `docs/`、`.github/workflows/docs.yml`，并改了 36 个 Lua 文件的注释（+1 个代码修复）。**没有 commit**。
- 2026-10-26 续作又改了 5 个文件（`status_medrifledefboost`、`projectile_tithonus`、`glon.lua`、`weapon_zs_basemelee/cl_init.lua`、`projectile_harpoon_te`）+ `basefood/init.lua`（幽灵血阈值）。仍未 commit。
- 第四轮（武器长尾）再改 11 个武器文件，**全部只动注释**。仍未 commit。
- `docs/node_modules/`、`docs/.vitepress/dist/`、`docs/.vitepress/cache/` 已在 `.gitignore`。
- 预览进程：`npm run preview -- --port 4173 --host 127.0.0.1`；新增页面后必须重启。
- 站点 `base` 在本地构建时是 `/`，在 `GITHUB_ACTIONS=true` 时按仓库名变成 `/<repo>/`；验证部署效果可以：
  ```bash
  GITHUB_ACTIONS=true GITHUB_REPOSITORY=JieZhiF/zombie_survival_chinese npm run build
  ```
- 中文搜索是自己写的 `tokenize`（CJK 单字 + 相邻二元组），没有外部搜索服务；改 `config.mts` 里的 `tokenize` 会让旧索引失效，重新构建即可。

## 验收清单

- [x] `cd docs && npm run build` 通过（含死链检查）— 2026-10-26 续作已验证
- [x] `npm run filemap` 生成物与 `git status` 一致，无手改痕迹 — 重跑后 md5 未变
- [x] 新增的审计页/交接页在侧边栏可见，且 `npm run preview` 下返回 200
- [x] 改过的 Lua 文件都过 `luajit -bl` — P0 六个文件已验证
- [ ] 提交前按批次 `git diff`，确认没有把先前的逻辑改动混进「只改注释」的提交
- [ ] push 后开启 Pages，确认 `/<repo>/` 下的资源路径正确
