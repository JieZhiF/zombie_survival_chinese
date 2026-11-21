---
layout: home

hero:
  name: ZS 开发知识库
  text: 跨文件的功能地图
  tagline: 查「这个界面由哪些文件拼起来」，而不是 grep 整个仓库
  actions:
    - theme: brand
      text: 从背包界面开始
      link: /features/inventory
    - theme: alt
      text: 架构与加载顺序
      link: /guide/architecture

features:
  - title: 功能页
    details: 一个界面或系统一页：入口、组成文件、数据流、常改点、坑。跨目录的拼装关系有地方放。
  - title: 自动索引
    details: 面板注册名、NET_MSG、include 关系由脚本扫描生成。代码变了重新生成，不靠人肉同步。
  - title: 开发记忆
    details: 踩过的坑、推翻过的判断、改过的结构，按日期记在 docs/memory/；下一个人先读这里再动手。
  - title: 与 SPEC.md 同源
    details: 站点不重复规则，只做导航与拼装；命名、注释、提交等规则以仓库根的 SPEC.md 为准。
---

## 这个站解决什么问题

想改背包，`pinventory.lua` 只是入口：弹药栏在 `dammobar.lua`，数据在 `inventory/`，同步走 `sv_net` / `cl_net`，文案在 `languages/`。功能页把这些一次列全，省掉在六个文件之间来回翻。

## 怎么用

- **改一个界面前**：先读对应的功能页，再读 `SPEC.md` 里的约定与坑。
- **找「谁注册了这个面板」「谁发了这条网络消息」**：用[文件地图](/reference/filemap)。
- **接手/改结构前**：先看[开发记忆](/memory/)，那里记着为什么这么写、哪些判断被推翻过。
- **新加的 `cl_*.lua` 没生效**：看[架构与加载顺序](/guide/architecture)，多半是没登记或放错目录。

## 页面从哪来

| 页面 | 谁维护 | 什么时候更新 |
| --- | --- | --- |
| 功能页 / 系统页 | 人 | 改动跨了目录、或踩到新坑时 |
| 开发记忆 | 人（经用户确认） | 结构变更、超过半小时的排查、同坑踩两次时；规则见 `SPEC.md` 第 1 节 |
| 文件地图 | 脚本（`npm run filemap`） | 每次构建自动重跑，不要手改 |
| 写法规则 | `SPEC.md` | 规则变化时；本站只链接过去 |
