# 文档站构建与部署（骨架 / 待补）

> **状态：骨架页**。记录本仓库 VitePress 文档站的构建脚本、自托管部署脚本与 CI 配置入口。

## 关键文件

| 文件 | 作用 |
| --- | --- |
| `docs/.vitepress/config.mts` | 顶栏、侧边栏（`memory/` 自动扫描倒序生成）、中文分词本地搜索 |
| `docs/scripts/gen-filemap.mjs` | 扫描源码生成 `docs/reference/filemap.md` |
| `docs/public/reports/` | 静态直出 HTML 归档目录（原样拷入构建产物） |
| `tools/deploy-docs.sh` | 构建 + 打包 + 上传至 1Panel OpenResty 容器 + HTTP 探活 |
| `.github/workflows/docs.yml` | push `main` 且改动 `docs/**` 时构建并发布 GitHub Pages |

## 常用命令

```bash
cd docs
npm run dev        # 本地热更新预览
npm run filemap    # 重新生成 docs/reference/filemap.md
npm run build      # 构建并校验死链
npm run preview    # 预览构建产物
```

自托管部署（在仓库根目录执行）：

```bash
tools/deploy-docs.sh --dry-run   # 仅构建打包，不上传
tools/deploy-docs.sh             # 构建 + 上传 + 探活（默认探测 / 和 /ui/inventory）
```

## 待补清单

- [ ] 1Panel 容器挂载目录权限与故障排查说明
- [ ] `DOCS_BASE` / `DOCS_REPO` / `DOCS_BRANCH` 环境变量约定表
