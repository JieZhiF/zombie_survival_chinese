# 文档站构建与部署

本站基于 VitePress 1.6.4 + Vue 3，源码位于 `docs/`，同时发布至 **GitHub Pages** 与 **1Panel 自托管 OpenResty 站点**（`https://zxyycommunity.dpdns.org/`）。

## 关键文件

| 文件 | 作用 |
| --- | --- |
| [`docs/.vitepress/config.mts`][cfg] | 顶栏、侧边栏（`memory/` 按日期倒序自动扫描）、中文二元组分词搜索、Mermaid 属性编码 |
| [`docs/.vitepress/plugins/gamedata-scanner.ts`][plugin] | VitePress 构建期游戏数据扫描插件 |
| [`docs/scripts/gen-gamedata.mjs`][gen_gd] | 游戏数据扫描守护入口（文件改动 600ms 防抖 + 每 72h 重扫，产出双份 `gamedata.json`） |
| [`docs/scripts/gen-filemap.mjs`][gen_fm] | 扫描源码生成 `docs/reference/filemap.md` |
| `docs/public/reports/` | 静态直出 HTML 归档目录（构建时原样拷入产物） |
| [`tools/deploy-docs.sh`][deploy_sh] | 一键构建 → 打包 → `scp` 上传 → `docker cp` 解包至 1Panel 容器 → HTTP 探活 |
| [`.github/workflows/docs.yml`][ci_yml] | `push main`（改动 `docs/**`、`gamemodes/zombiesurvival/**` 或 workflow）及每 3 天（72h）`04:00 UTC` 自动构建部署 GitHub Pages |

## 常用命令

```bash
cd docs
npm run dev            # 本地热更新预览（默认 http://localhost:5173）
npm run filemap        # 重新生成 docs/reference/filemap.md
npm run gamedata       # 手动扫描全量游戏数据 -> gamedata.json
npm run gamedata:watch # 监听源码变动并自动重扫
npm run build          # gen-gamedata + vitepress build（含死链校验）
npm run preview        # 预览构建产物
```

自托管部署（在仓库根目录执行）：

```bash
tools/deploy-docs.sh --dry-run     # 仅构建并打包，打印临时包路径，不上传
tools/deploy-docs.sh --skip-build  # 跳过构建，直接上传现有 docs/.vitepress/dist
tools/deploy-docs.sh               # 构建 + 上传 + 容器解包 + HTTP 200 探活
```

## 环境变量约定

### 构建与扫描脚本（`config.mts`、`gen-*.mjs`、`scan-gamedata.mjs`）

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `DOCS_BASE` | 按环境推导 | GitHub Actions 下用户主页仓为 `/`、项目仓为 `/<repo>/`；本地默认 `/` |
| `DOCS_REPO` | 回退 `GITHUB_REPOSITORY` 或 `JieZhiF/zombie_survival_modified_edition` | 源码外链（文件地图与开发者版数据索引）目标仓库 |
| `DOCS_BRANCH` | `main` | 源码外链目标分支 |
| `GITHUB_REPOSITORY` | `JieZhiF/zombie_survival_modified_edition` | CI 自动注入，fork 后无需改代码 |
| `GAMEDATA_SCAN_INTERVAL_MS` | 72h | `gen-gamedata.mjs` 守护模式定时重扫间隔 |

### 自托管部署脚本（`tools/deploy-docs.sh`）

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `DOCS_SSH` | `gmodserver@49.234.120.120` | SSH 目标主机 |
| `DOCS_SSH_KEY` | `~/.ssh/id_rsa` | 私钥路径（不存在时交由 SSH 默认策略选择） |
| `DOCS_CONTAINER` | `1Panel-openresty-srG1` | 1Panel 的 OpenResty 容器名 |
| `DOCS_SITE_DIR` | `/www/sites/zxyycommunity/index` | 容器内静态站点根目录 |
| `DOCS_URL` | `https://zxyycommunity.dpdns.org/` | 部署后探测首页 URL |
| `DOCS_PROBE_PATH` | `/ui/inventory` | 额外探测的子路径（须返回 HTTP `200`） |

## 1Panel 容器写入与故障排查

`tools/deploy-docs.sh` 通过 `scp` 把压缩包传至远端 `/tmp/zs-docs-dist.tar.gz`，再执行 `docker cp` 进容器并在站点根目录解包，原因在于**宿主机挂载目录为 `root` 所有，普通 SSH 账号无法直接写入**。

- **清理旧资源且保护校验文件**：解包前仅保留 `.well-known`（ACME 证书续期）、`.user.ini` 与 `.htaccess`，其余旧文件全部删除（避免 VitePress 每次 hash 变化残留陈旧 `assets/`），随后执行 `chmod -R a+rX .` 确保 OpenResty  worker 可读。
- **`scp` / `ssh` 失败**：脚本默认启用 `BatchMode=yes` 与 `ConnectTimeout=10`；确认 `~/.ssh/id_rsa` 存在且公钥已写入目标账号 `authorized_keys`。
- **探测非 `200`**：检查 OpenResty 容器名（`DOCS_CONTAINER`）与站点根目录（`DOCS_SITE_DIR`）是否因 1Panel 面板重建而变更，以及 `DOCS_PROBE_PATH` 对应页面是否存在。
- **GitHub Pages 子路径异常**：在 `config.mts` 中已设 `cleanUrls: false`，所有自定义组件判断路径前须先剥离 `useData().site.value.base` 前缀，并同时用 `DOCS_BASE=/` 与 `DOCS_BASE=/zombie_survival_modified_edition/` 验证双构建。
- **`npm run build` 仅刷新 `gamedata.json` 时间戳**：未改 Lua 源码时可检查 `git diff` 后用 `git checkout -- docs/.vitepress/data/gamedata.json docs/public/data/gamedata.json` 还原。

## 相关记忆

- [VitePress 文档站双受众架构与全量游戏数据自动扫描契约](/memory/2026-12-21#docs-dual-audience-and-gamedata-scanner)
- [VitePress / Vue 3 静默陷阱：Mermaid 换行折叠、scoped CSS 覆写 `.dark`、非根 `base` 前缀与 `history.state`](/memory/2026-12-21#vitepress-vue-mermaid-dark-base-pitfalls)

[cfg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/docs/.vitepress/config.mts
[plugin]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/docs/.vitepress/plugins/gamedata-scanner.ts
[gen_gd]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/docs/scripts/gen-gamedata.mjs
[gen_fm]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/docs/scripts/gen-filemap.mjs
[deploy_sh]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/tools/deploy-docs.sh
[ci_yml]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/.github/workflows/docs.yml
