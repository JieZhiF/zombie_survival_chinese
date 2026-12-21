# 参考总览

参考页存放**术语解释**、**脚本生成的符号索引**与**静态归档报告**，不解释业务流程。

| 页面 | 内容 | 来源 |
| --- | --- | --- |
| [术语表](/reference/glossary) | `ZSDowned`、remantle、quality、trinket、SCK、Scoped 等自造词与易混项 | 人工整理 + 代码对照 |
| [文件地图](/reference/filemap) | VGUI 注册名、`NET_MSG` 收发方、装载入口、include 反向关系、目录文件数 | `docs/scripts/gen-filemap.mjs` |

## 静态归档报告

存放在 `docs/public/reports/`，构建时原样拷入产物目录：

| 报告 | 说明 |
| --- | --- |
| <a href="/reports/debot-zombie-ai-audit.html" target="_blank">DEbot 僵尸 AI 审计报告（HTML）</a> | 离线 HTML 报告（原根目录 `debot_zombie_ai_audit.html`，2026-12-21 迁入归档） |

## 重新生成

```bash
cd docs
npm run filemap
```

CI 里 `docs.yml` 会在构建前先跑一次，所以线上文件地图永远对应当时的分支。本地如果只改文档，不需要重跑；改了面板注册、`NET_MSG`、`include` 之后要重跑。

## 能查到什么

- **面板注册名 → 文件行号**：`vgui.Register("ZSInventoryPanel", ...)` 在哪个文件第几行；重名会标 ⚠（例如 `DEXChangingLabel` 被注册了两次）。
- **`NET_MSG` 常量 → 字符串 → 定义 / 发送 / 接收**：排查「这条消息谁在收」时不用全局搜。
- **装载入口**：`loader.LoadDir` 与 `include_library` 的调用点。
- **文件被谁包含**：反向 include，最多列 12 处，超出显示总数。

## 查不到什么

脚本只做静态文本匹配，以下情况要回到 `rg`：

- `net.Start(variable)`、拼接出来的消息名；
- 表驱动的 include（`for` 循环里 `include(name)`）；
- 普通函数调用（`GM:OpenX()` 的调用点）——文件地图只索引定义侧。
- 引擎自动加载的 `entities/`、`gamemodes/` 文件不产生 include 边。

生成物不要手改：下次构建会被覆盖。要改格式或增加字段，改脚本。
