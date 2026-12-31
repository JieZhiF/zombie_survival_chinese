# 开始使用

本站拆分为两条入口：**普通玩家查询**（[玩家查询总览](/player/)，面向游玩与按键/规则速查）与**开发者文档**（[开发者工作台](/dev/)，面向改代码与排错）。本页介绍开发者文档的栏目分工与日常维护方式；仓库里的 `SPEC.md` 回答「怎么写」，`AGENTS.md` 回答「这个目录有什么」，本站回答「这个功能由哪些文件拼成、改它要动哪几处」。

## 栏目分工

| 栏目 | 回答的问题 | 入口 |
| --- | --- | --- |
| 玩家查询（`player/`） | 面向普通玩家的按键、规则、改造、准星与 FAQ 速查 | [玩家查询总览](/player/) |
| 开发者工作台（`dev/`） | 按修改任务快速路由至各领域与维护命令 | [开发者工作台](/dev/) |
| 玩法（`gameplay/`） | 规则、状态机、武器、职业与技能树怎么拼装 | [玩法总览](/gameplay/) |
| 界面（`ui/`） | 面板、HUD、准星、名片与文案怎么联动 | [界面总览](/ui/) |
| AI（`ai/`） | 内置 DEbot、NavMesh 与流场寻路入口 | [DEbot 总览](/ai/) |
| 运维（`ops/`） | 调试菜单、自动化测试与文档站部署 | [运维总览](/ops/) |
| 记忆（`memory/`） | 为什么这么写、哪些判断被推翻过 | [开发记忆](/memory/) |
| 参考（`reference/`） | 术语解释、自动符号索引与静态归档报告 | [参考总览](/reference/) |

## 按任务找页面

| 我想… | 先读 |
| --- | --- |
| 改背包、弹药横栏、拆解/升级 | [背包界面](/ui/inventory) |
| 改商店价格、开局预算、库存 | [商店与军械库](/ui/shop) |
| 加名片、改专属名片条件 | [名片系统](/ui/namecards) |
| 加设置开关、改滑条范围 | [设置面板](/ui/settings) |
| 改 CS2 风格准星与分享码 | [CS2 风格准星](/ui/crosshair) |
| 加文案、补语言、改提示 | [翻译与文案](/ui/translate) |
| 加一把枪、调伤害/射速、改机瞄或狙击镜 | [武器基础类](/gameplay/weapons) + `entities/weapons/AGENTS.md` |
| 改重组机 3D 配件改造 | [武器配件改造](/gameplay/weapon-customize) |
| 改倒地规则、救援时长、自救 | [倒地与救援](/gameplay/downed) |
| 加僵尸职业、改职业面板 | [职业选择](/gameplay/class-select) + `gamemode/zombieclasses/AGENTS.md` |
| 加技能节点 | [技能树](/gameplay/skillweb) |
| 查内置 DEbot 或 NavMesh / FlowField | [DEbot 总览](/ai/) / [NavMesh 与 FlowField](/ai/navmesh) |
| 加一个调试开关或诊断命令 | [调试菜单](/ops/debugmenu) |
| 跑自动化测试或环境自检 | [自动化测试](/ops/testing) |
| 构建或部署文档站 | [文档站构建与部署](/ops/deploy) |
| 不知道新文件该放哪、为什么没生效 | [架构与加载顺序](/guide/architecture) |
| 查面板注册名 / `NET_MSG` / include 关系 | [文件地图](/reference/filemap) |
| 接手项目、想知道以前踩过哪些坑 | [开发记忆](/memory/) |
| 看不懂 remantle、trinket、Scoped 这类词 | [术语表](/reference/glossary) |

## 本地预览

文档站就在 `docs/`，和代码同仓库。需要 Node 18+。

```bash
cd docs
npm install
npm run dev        # http://localhost:5173
```

改完页面后至少跑一次构建，确认没有坏链接：

```bash
npm run build
npm run preview    # 预览构建产物
```

## 生成文件地图

`docs/reference/filemap.md` 是扫描产物，不要手改：

```bash
npm run filemap
```

脚本会遍历 `gamemodes/zombiesurvival/**/*.lua`，提取 `vgui.Register`、`NET_MSG`、`include` / `loader.LoadDir` / `include_library`，按路径排序输出。CI 构建时会先跑一遍，所以线上永远是最新的。

## 新增一页

1. 在对应领域目录建 `.md`（`gameplay/`、`ui/`、`ai/`、`ops/`）。
2. 完整专题按[文档写作约定](/guide/writing)的六段模板写；新系统可先建骨架页。
3. 在 `docs/.vitepress/config.mts` 对应 `sidebar` 里加一行（`memory/` 除外，它会自动扫描生成）。
4. 跑 `npm run build`，确认链接和构建都通过。

## 部署

`.github/workflows/docs.yml` 在 push 到 `main` 且改动 `docs/**` 时构建并发布 GitHub Pages。

- 仓库设置里把 Pages 的 Source 选成 **GitHub Actions**。
- `base` 自动按仓库名推导（用户主页仓库为 `/`，项目仓库为 `/<repo>/`），fork 后不用改代码；要自定义就设环境变量 `DOCS_BASE`。
- 站点里的代码链接指向 `DOCS_REPO`（默认 `JieZhiF/zombie_survival_modified_edition`）和 `DOCS_BRANCH`（默认 `main`），生成脚本读同一组变量。

## 搜索

用 VitePress 本地搜索，没有外部服务。中文按「单字 + 相邻二元组」切词（配置里的 `tokenize`），英文/数字仍按词。搜索索引标题和正文；代码块不参与索引，找函数名请用文件地图或编辑器搜索。
