# 参考总览

参考页是**扫描生成**的索引，回答「这个符号在哪、被谁用」，不解释业务。

| 页面 | 内容 | 来源 |
| --- | --- | --- |
| [术语表](/reference/glossary) | `ZSDowned`、remantle、quality、trinket、SCK、Scoped 等自造词与易混项 | 人工整理 + 代码对照 |
| [开发记忆](/memory/) | 重大改动、复杂解法、AI 易错项的按日索引 | 人工（经用户确认）写入 |
| [文件地图](/reference/filemap) | VGUI 注册名、`NET_MSG` 收发方、装载入口、include 反向关系、目录文件数 | `docs/scripts/gen-filemap.mjs` |
| [注释审计（gamemode）](/audit/comment-drift) | 注释断言与代码事实的对照：候选模式、逐条证据、已改/存疑/未覆盖 | 人工审计 + 代码对照 |
| [注释审计（entities / weapons）](/audit/comment-drift-entities) | 武器伤害/弹匣/粒子层数与注释的对照，含 2 条代码疑似 bug | 人工审计 + 代码对照 |
| [注释审计（第三轮）](/audit/comment-drift-round2) | 基类武器 / 变体 / 实体 / 特效：13 条订正、4 条存疑、6 条代码疑点 | 人工审计 + 代码对照 |
| [注释审计（第四轮）](/audit/comment-drift-round3) | 武器长尾：240 条候选、12 条订正、2 条代码疑点 | 人工审计 + 代码对照 |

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
