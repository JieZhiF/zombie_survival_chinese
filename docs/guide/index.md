# 开始使用

这是一份**给改代码的人**看的站：仓库里的 `SPEC.md` 回答「怎么写」，`AGENTS.md` 回答「这个目录有什么」；这里回答「这个功能由哪些文件拼成、改它要动哪几处」。两边不重复，规则以 `SPEC.md` 为准。

## 四种页面

| 类型 | 回答的问题 | 例子 |
| --- | --- | --- |
| 功能页 | 一个界面/系统由哪些文件组成，数据怎么流 | [背包界面](/features/inventory) |
| 系统页 | 这个子系统的入口、核心文件、开关在哪 | [系统总览](/systems/) |
| 记忆页 | 为什么这么写、哪些判断被推翻过 | [开发记忆](/memory/) |
| 参考页 | 符号 → 文件的反向索引（自动生成） | [文件地图](/reference/filemap) |

## 按任务找页面

| 我想… | 先读 |
| --- | --- |
| 改背包、弹药横栏、拆解/升级 | [背包界面](/features/inventory) |
| 改商店价格、开局预算、库存 | [商店与军械库](/features/shop) |
| 加名片、改专属名片条件 | [名片系统](/features/namecards) |
| 加设置开关、改滑条范围 | [设置面板](/features/settings) |
| 加一把枪、调伤害/射速、改机瞄或狙击镜 | [武器基础类](/features/weapons) + `entities/weapons/AGENTS.md` |
| 改倒地规则、救援时长、自救 | [倒地与救援](/features/downed) |
| 加一个调试开关或诊断命令 | [调试菜单](/features/debugmenu) |
| 加文案、补语言、改提示 | [翻译与文案](/features/translate) |
| 加僵尸职业、改职业面板 | [职业选择](/features/class-select) + `gamemode/zombieclasses/AGENTS.md` |
| 加技能节点 | [技能树](/features/skillweb) |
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

1. 在对应目录建 `.md`（功能页放 `features/`，系统页放 `systems/`）。
2. 按[文档写作约定](/guide/writing)的六段模板写。
3. 在 `docs/.vitepress/config.mts` 的 `sidebar` 里加一行，否则页面只能靠 URL 访问。
4. 跑 `npm run build`，确认链接和构建都通过。

## 部署

`.github/workflows/docs.yml` 在 push 到 `main` 且改动 `docs/**` 时构建并发布 GitHub Pages。

- 仓库设置里把 Pages 的 Source 选成 **GitHub Actions**。
- `base` 自动按仓库名推导（用户主页仓库为 `/`，项目仓库为 `/<repo>/`），fork 后不用改代码；要自定义就设环境变量 `DOCS_BASE`。
- 站点里的代码链接指向 `DOCS_REPO`（默认 `JieZhiF/zombie_survival_chinese`）和 `DOCS_BRANCH`（默认 `main`），生成脚本读同一组变量。

## 搜索

用 VitePress 本地搜索，没有外部服务。中文按「单字 + 相邻二元组」切词（配置里的 `tokenize`），英文/数字仍按词。搜索索引标题和正文；代码块不参与索引，找函数名请用文件地图或编辑器搜索。
