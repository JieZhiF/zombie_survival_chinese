<script setup lang="ts">
const taskRoutes = [
  {
    category: '数据查询',
    title: '全量游戏数据查询（武器 / 僵尸 / 放置物 / 饰品 / 技能）',
    body: '由 Lua 源码静态扫描自动生成，支持普通用户版 / 开发者版切换，开发者版提供内部类名与 GitHub 文件索引直达源码行号。',
    command: 'cd docs && npm run gamedata',
    link: '/data/?mode=dev',
    linkLabel: '打开开发者版数据工作台'
  },
  {
    category: '界面 UI',
    title: '改背包面板、弹药横栏、拆解或升级逻辑',
    body: '入口在 vgui/pinventory.lua 与 dammobar.lua，数据与收发包集中在 inventory/，文案在 languages/（pinv_*）。',
    link: '/ui/inventory',
    linkLabel: '打开背包界面文档'
  },
  {
    category: '界面 UI',
    title: '改开局预算（Worth）、点数/废料价格或弹药滑动条',
    body: 'pworth.lua 与 parsenal.lua 共用物品信息查看器，目录与价格契约在 sh_options.lua 与 sv_concommands.lua。',
    link: '/ui/shop',
    linkLabel: '打开商店与军械库文档'
  },
  {
    category: '界面 UI',
    title: '新增 F4 设置开关、滑条或名片权限',
    body: '设置面板由 sh_debugregistry.lua 中的 ZS_OPTION 描述符驱动；名片走 sh/cl/sv_namecards.lua 鉴权与 NWString。',
    link: '/ui/settings',
    linkLabel: '打开设置面板文档'
  },
  {
    category: '界面 UI',
    title: '修改 CS2 风格准星渲染、分享码或翻译文案',
    body: '准星渲染与 ZSXH-2 编解码在 cl_crosshair.lua / sh_crosshaircode.lua；翻译键统一维护中英两份语言文件。',
    link: '/ui/crosshair',
    linkLabel: '打开 CS2 准星文档'
  },
  {
    category: '玩法机制',
    title: '修改 PvE 倒地次数、虚血比例或救援时长',
    body: '参数唯一真相源在 sh_downed.lua（ZSDowned.Defaults），状态迁移在 sv_downed.lua，DT 同步实体为 status_zsdowned。',
    link: '/gameplay/downed',
    linkLabel: '打开倒地与救援文档'
  },
  {
    category: '玩法机制',
    title: '新增武器、调伤害射速或改机瞄/狙击镜',
    body: 'weapon_zs_base 按 sh_pipeline.lua、sh_sighting.lua、cl_scope.lua 拆分，武器文件通过声明钩子接入。',
    link: '/gameplay/weapons',
    linkLabel: '打开武器基础类文档'
  },
  {
    category: '玩法机制',
    title: '修改重组机 ARC9 风格 3D 配件改造与持久化',
    body: '槽位定义在 sh_weapon_customize.lua，鉴权与预设持久化在 sv_weapon_customize.lua，3D 面板在 vgui/pweaponcustomize.lua。',
    link: '/gameplay/weapon-customize',
    linkLabel: '打开武器配件改造文档'
  },
  {
    category: '玩法机制',
    title: '新增人类技能节点或僵尸职业',
    body: '技能树须按 registry_consts → registry_mods → 树文件顺序挂载；僵尸职业需同步定义、SWEP 与中英文案。',
    link: '/gameplay/skillweb',
    linkLabel: '打开技能树文档'
  },
  {
    category: 'AI 与导航',
    title: '排查内置 DEbot 寻路、流场或查看 AI 审计报告',
    body: '内置单模目录 gamemode/d3bot/ 与 sh_d3bot_bridge.lua；含离线 HTML 审计报告与多条性能契约记忆。',
    link: '/ai/',
    linkLabel: '打开 DEbot 总览'
  },
  {
    category: '架构与运维',
    title: '新加 Lua 文件没生效，或排查 vgui/ 加载时序报错',
    body: '核对 loader.LoadDir、include_library 与 legacy-wired 规则，特别注意 vgui/ 自动装载早于 cl_util 与 cl_font。',
    link: '/guide/architecture',
    linkLabel: '打开架构与加载顺序'
  },
  {
    category: '架构与运维',
    title: '查找面板注册名、NET_MSG 收发方或 include 反向引用',
    body: '直接查脚本扫描生成的文件地图，无需全局 grep；改完面板或消息后重跑 npm run filemap。',
    command: 'cd docs && npm run filemap',
    link: '/reference/filemap',
    linkLabel: '打开文件地图'
  },
  {
    category: '架构与运维',
    title: '新增 !debugmenu 调试项、跑自动化测试或部署文档站',
    body: '调试菜单由 sh_debugregistry.lua 驱动；自托管部署走 tools/deploy-docs.sh，CI 发布走 GitHub Pages。',
    command: 'tools/deploy-docs.sh --dry-run',
    link: '/ops/',
    linkLabel: '打开运维总览'
  }
]
</script>

# 开发者工作台

本区面向**改代码、排错与维护分支的开发者**（以及协助改代码的 AI）。站点专注于「跨文件拼装关系、数据流、加载顺序与历史踩坑」，不重复抄写规范——命名、注释、提交与记忆规则以仓库根目录 `SPEC.md` 为准。

> [!TIP] 全量游戏数据查询（武器 / 僵尸 / 放置物 / 饰品 / 技能）
> 需要快速核对武器数值、重组分支回调、僵尸 `CLASS.Base` / SWEP、放置物实体或技能节点？直达 **[全量游戏数据查询（开发者版）](/data/?mode=dev)**，点击条目「文件索引」即可新开标签页跳转 GitHub 对应源码行号。

## 六大技术栏目

| 栏目 | 覆盖范围 | 入口 |
| --- | --- | --- |
| **全量数据查询** | 源码自动扫描产出的武器、重组分支、僵尸、放置物、饰品合成、技能与变异全量数据（含 GitHub 文件索引） | [全量游戏数据查询（开发者版）](/data/?mode=dev) |
| **入门与架构** | 栏目分工、三腿装载顺序、文档写作约定（含玩家页边界） | [开始使用](/guide/) · [架构与加载顺序](/guide/architecture) |
| **玩法与机制** | PvE 倒地、武器基类、3D 配件改造、技能树、僵尸职业 | [玩法总览](/gameplay/) |
| **界面与本地化** | ALT 背包、Worth/军械库、F4 设置、名片、CS2 准星、翻译 | [界面总览](/ui/) |
| **机器人与导航** | 内置 DEbot、SourceNav / FlowField、AI 审计报告 | [DEbot 总览](/ai/) |
| **运维与测试** | `!debugmenu`、自动化测试入口、1Panel / Pages 构建部署 | [运维总览](/ops/) |
| **记忆与参考** | 按日期倒序的开发记忆、术语表、自动生成文件地图 | [开发记忆](/memory/) · [文件地图](/reference/filemap) |

## 按修改任务快速定位

<QuickFilterList
  :items="taskRoutes"
  placeholder="输入任务、模块或文件名筛选（如 背包 / downed / DEbot / NET_MSG）"
/>

## 动代码前必查三件事

1. **接手或改结构前**：先看 [开发记忆](/memory/)，确认历史踩过的坑和已确立的架构契约。
2. **找注册名或网络消息**：用 [文件地图](/reference/filemap)（由 `docs/scripts/gen-filemap.mjs` 自动扫描源码生成，不要手改）。
3. **改了面向玩家的玩法/按键/界面**：同步检查 [玩家查询手册](/player/) 对应页面，避免玩家看到的规则与代码漂移。
