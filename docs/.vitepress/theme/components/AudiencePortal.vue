<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { withBase } from 'vitepress'

type Audience = 'player' | 'dev'

const STORAGE_KEY = 'zsc_docs_audience'
const active = ref<Audience>('player')
const devQuery = ref('')
const copiedCmd = ref<string | null>(null)

function selectAudience(next: Audience) {
  active.value = next
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(STORAGE_KEY, next)
    } catch {
      // ignore storage restrictions
    }
  }
}

function onTabKeydown(event: KeyboardEvent) {
  if (event.key === 'ArrowRight' || event.key === 'ArrowLeft') {
    event.preventDefault()
    selectAudience(active.value === 'player' ? 'dev' : 'player')
  }
}

onMounted(() => {
  try {
    const saved = window.localStorage.getItem(STORAGE_KEY)
    if (saved === 'player' || saved === 'dev') {
      active.value = saved
    }
  } catch {
    // ignore storage restrictions
  }
  document.documentElement.setAttribute('data-audience', active.value)
})

watch(active, (val) => {
  if (typeof document !== 'undefined') {
    document.documentElement.setAttribute('data-audience', val)
  }
})

async function copyCommand(cmd: string) {
  if (typeof navigator === 'undefined' || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(cmd)
    copiedCmd.value = cmd
    window.setTimeout(() => {
      if (copiedCmd.value === cmd) copiedCmd.value = null
    }, 1800)
  } catch {
    // ignore clipboard errors
  }
}

const playerCards = [
  {
    title: '新手上手与按键速查',
    desc: '一局标准流程、人类与僵尸核心按键表，以及常用客户端指令。',
    link: '/player/quickstart'
  },
  {
    title: '倒地救援与 PvE 生存',
    desc: '僵尸击倒不掉武器、队友按 E 救援、R 键自救、波间起身与虚血递减规则。',
    link: '/player/survival'
  },
  {
    title: '背包、商店与武器改造',
    desc: '开局预算、点数与废料区分，ALT 双栏背包操作，以及重组机 3D 配件改造。',
    link: '/player/equipment'
  },
  {
    title: '技能树、转生与僵尸职业',
    desc: '人类 F3 六大技能树、解锁与激活区别、10 级洗点、60 级转生及僵尸 F3 选职。',
    link: '/player/progression'
  },
  {
    title: '设置、CS2 准星与名片',
    desc: 'F4 四大设置分类、样式 0–9 准星与 ZSXH-2 分享码、TAB 名片切换与屏蔽。',
    link: '/player/customize'
  },
  {
    title: '常见问题与玩家术语',
    desc: '高频疑惑一键筛选排查，以及 Worth、军械库、废料、饰品等通俗解释。',
    link: '/player/faq'
  }
]

const playerHotkeys = [
  { key: 'F2', label: '开局商店 / 军械库 / 僵尸变异商店' },
  { key: 'F3', label: '人类技能树 / 僵尸职业选择' },
  { key: 'F4', label: '设置面板与名片' },
  { key: 'ALT', label: '按住打开双栏背包（可移动）' },
  { key: 'E', label: '救援倒地队友 / 使用重组机' },
  { key: 'R', label: '倒地时消耗道具自救' }
]

const playerScenarios = [
  { q: '刚进服准备阶段怎么花初始预算？', a: '按 F2 打开开局商店挑选装备，波次开始后改用军械库。', link: '/player/equipment' },
  { q: '倒地了怎么活下来？', a: '队友按住 E 读条 2.5 秒、按 R 自救，或撑到波间自动起身。', link: '/player/survival' },
  { q: '点了技能为什么没生效？', a: '解锁只占技能点，必须在技能树里设为激活状态才会生效。', link: '/player/progression' },
  { q: '别人发的 ZSXH-2 准星码怎么用？', a: '按 F4 进入武器设置 → 准星与瞄准镜粘贴导入即可还原。', link: '/player/customize' }
]

const devCards = [
  {
    title: '入门指南与加载顺序',
    desc: 'loader.LoadDir、include_library、legacy-wired 规则与文档写作约定。',
    link: '/guide/'
  },
  {
    title: '玩法与状态机',
    desc: 'PvE 倒地模块、weapon_zs_base 管线、3D 配件改造、技能树拆分链与职业选择。',
    link: '/gameplay/'
  },
  {
    title: '界面、HUD 与本地化',
    desc: 'ALT 背包、商店与军械库、ZS_OPTION 描述符、名片、CS2 准星与 11 语言文案。',
    link: '/ui/'
  },
  {
    title: '机器人与导航（DEbot）',
    desc: '内置 DEbot 单模桥接、SourceNav / FlowField 寻路入口与僵尸 AI 审计报告。',
    link: '/ai/'
  },
  {
    title: '调试、测试与部署',
    desc: '!debugmenu 注册表驱动面板、自动化测试入口与 1Panel / Pages 发布脚本。',
    link: '/ops/'
  },
  {
    title: '开发记忆与文件地图',
    desc: '按日期倒序记录的踩坑与架构契约，以及自动扫描生成的符号与网络消息索引。',
    link: '/memory/'
  }
]

const devTasks = [
  { task: '查全量武器数值、重组分支、僵尸属性、放置物、饰品或技能节点', target: '全量游戏数据查询（开发者版）', link: '/data/?mode=dev', files: 'docs/.vitepress/data/gamedata.json · GitHub 文件索引' },
  { task: '改背包、弹药栏、拆解或升级', target: '背包界面', link: '/ui/inventory', files: 'vgui/pinventory.lua · inventory/' },
  { task: '改开局预算、点数/废料价格或弹药滑条', target: '商店与军械库', link: '/ui/shop', files: 'vgui/pworth.lua · parsenal.lua · sh_options.lua' },
  { task: '改倒地次数、虚血比例或救援时长', target: '倒地与救援', link: '/gameplay/downed', files: 'sh_downed.lua · sv_downed.lua' },
  { task: '加枪、调伤害射速或改机瞄狙击镜', target: '武器基础类', link: '/gameplay/weapons', files: 'entities/weapons/weapon_zs_base/' },
  { task: '改重组机 3D 配件槽位与持久化', target: '武器配件改造', link: '/gameplay/weapon-customize', files: 'sh_weapon_customize.lua · pweaponcustomize.lua' },
  { task: '新增技能节点或改转生公式', target: '技能树', link: '/gameplay/skillweb', files: 'skillweb/registry_consts.lua · skillweb_*.lua' },
  { task: '加僵尸职业或改 F3 职业面板', target: '职业选择', link: '/gameplay/class-select', files: 'vgui/pclassselect.lua · zombieclasses/' },
  { task: '新增 F4 设置开关、滑条或名片', target: '设置面板 / 名片', link: '/ui/settings', files: 'sh_debugregistry.lua · poptions.lua · cl_options.lua' },
  { task: '排查 DEbot 寻路或查看 AI 审计报告', target: 'DEbot 总览', link: '/ai/', files: 'gamemode/d3bot/ · sh_d3bot_bridge.lua' },
  { task: '查面板注册名、NET_MSG 收发方或 include 关系', target: '文件地图（自动生成）', link: '/reference/filemap', files: 'docs/scripts/gen-filemap.mjs' },
  { task: '新加 Lua 文件没生效或加载时序报错', target: '架构与加载顺序', link: '/guide/architecture', files: 'loader.lua · shared.lua · init.lua' },
  { task: '加调试开关、跑测试或部署文档站', target: '运维总览', link: '/ops/', files: 'sv_debugmenu.lua · tools/deploy-docs.sh' }
]

const filteredDevTasks = computed(() => {
  const q = devQuery.value.trim().toLowerCase()
  if (!q) return devTasks
  return devTasks.filter(
    (item) =>
      item.task.toLowerCase().includes(q) ||
      item.target.toLowerCase().includes(q) ||
      item.files.toLowerCase().includes(q)
  )
})

const devCommands = [
  { label: '本地热更新预览', cmd: 'cd docs && npm run dev' },
  { label: '重扫源码生成文件地图', cmd: 'cd docs && npm run filemap' },
  { label: '构建并干跑部署校验', cmd: 'tools/deploy-docs.sh --dry-run' }
]
</script>

<template>
  <div class="zsc-portal" :data-audience="active">
    <header class="zsc-portal-header">
      <div class="zsc-portal-headline">
        <h1>ZS 中文指南与知识库</h1>
        <p class="zsc-portal-sub">
          Garry's Mod Zombie Survival 中文分支的玩法速查手册与工程开发索引，按你的身份直接切入所需内容。
        </p>
      </div>

      <div
        class="zsc-segment"
        role="tablist"
        aria-label="选择阅读身份"
        @keydown="onTabKeydown"
      >
        <button
          id="tab-player"
          type="button"
          role="tab"
          class="zsc-segment-btn"
          :class="{ 'is-active': active === 'player' }"
          :aria-selected="active === 'player'"
          aria-controls="panel-player"
          @click="selectAudience('player')"
        >
          普通玩家查询
        </button>
        <button
          id="tab-dev"
          type="button"
          role="tab"
          class="zsc-segment-btn"
          :class="{ 'is-active': active === 'dev' }"
          :aria-selected="active === 'dev'"
          aria-controls="panel-dev"
          @click="selectAudience('dev')"
        >
          开发者文档
        </button>
      </div>
    </header>

    <!-- 普通玩家查询视角 -->
    <section
      v-if="active === 'player'"
      id="panel-player"
      role="tabpanel"
      aria-labelledby="tab-player"
      class="zsc-panel"
    >
      <a class="zsc-data-callout" :href="withBase('/data/?mode=player')">
        <div class="zsc-data-callout-body">
          <div class="zsc-data-callout-title">全量游戏数据查询（武器 / 僵尸 / 放置物 / 饰品 / 技能）</div>
          <p class="zsc-data-callout-desc">
            普通用户版直达：按数值、弹药、Tier、波次实时筛选排序，重点查看武器重组改造分支、僵尸生命移速、放置物耐久与技能正负词条。
          </p>
        </div>
        <span class="zsc-data-callout-cta">
          打开数据查询 <span class="zsc-arrow" aria-hidden="true">→</span>
        </span>
      </a>

      <div class="zsc-section-head">
        <h2>玩家常用查询</h2>
        <a class="zsc-inline-link" :href="withBase('/player/')">查看完整玩家目录 →</a>
      </div>

      <div class="zsc-grid-3">
        <a
          v-for="card in playerCards"
          :key="card.link"
          class="zsc-topic-card"
          :href="withBase(card.link)"
        >
          <div class="zsc-topic-title">
            <span>{{ card.title }}</span>
            <span class="zsc-arrow" aria-hidden="true">→</span>
          </div>
          <p class="zsc-topic-desc">{{ card.desc }}</p>
        </a>
      </div>

      <div class="zsc-split-band">
        <div class="zsc-band-col">
          <div class="zsc-section-head">
            <h2>进服高频按键</h2>
            <a class="zsc-inline-link" :href="withBase('/player/quickstart')">全部按键与指令 →</a>
          </div>
          <ul class="zsc-hotkey-list">
            <li v-for="item in playerHotkeys" :key="item.key" class="zsc-hotkey-item">
              <kbd class="zsc-kbd">{{ item.key }}</kbd>
              <span>{{ item.label }}</span>
            </li>
          </ul>
        </div>

        <div class="zsc-band-col">
          <div class="zsc-section-head">
            <h2>常见疑问直达</h2>
            <a class="zsc-inline-link" :href="withBase('/player/faq')">全部常见问题 →</a>
          </div>
          <ul class="zsc-scenario-list">
            <li v-for="s in playerScenarios" :key="s.q" class="zsc-scenario-item">
              <a :href="withBase(s.link)" class="zsc-scenario-link">
                <span class="zsc-scenario-q">{{ s.q }}</span>
                <span class="zsc-scenario-a">{{ s.a }}</span>
              </a>
            </li>
          </ul>
        </div>
      </div>
    </section>

    <!-- 开发者使用视角 -->
    <section
      v-else
      id="panel-dev"
      role="tabpanel"
      aria-labelledby="tab-dev"
      class="zsc-panel"
    >
      <a class="zsc-data-callout" :href="withBase('/data/?mode=dev')">
        <div class="zsc-data-callout-body">
          <div class="zsc-data-callout-title">全量游戏数据查询（武器 / 僵尸 / 放置物 / 饰品 / 技能）</div>
          <p class="zsc-data-callout-desc">
            开发者版直达：查看 weapon_zs_*、prop_*、SKILL_*、CLASS.Base，并点击「文件索引」直接跳转 GitHub 对应源码行号。
          </p>
        </div>
        <span class="zsc-data-callout-cta">
          打开开发者版查询 <span class="zsc-arrow" aria-hidden="true">→</span>
        </span>
      </a>

      <div class="zsc-section-head">
        <h2>工程技术领域</h2>
        <a class="zsc-inline-link" :href="withBase('/dev/')">进入开发者工作台 →</a>
      </div>

      <div class="zsc-grid-3">
        <a
          v-for="card in devCards"
          :key="card.link"
          class="zsc-topic-card"
          :href="withBase(card.link)"
        >
          <div class="zsc-topic-title">
            <span>{{ card.title }}</span>
            <span class="zsc-arrow" aria-hidden="true">→</span>
          </div>
          <p class="zsc-topic-desc">{{ card.desc }}</p>
        </a>
      </div>

      <div class="zsc-dev-workbench">
        <div class="zsc-task-col">
          <div class="zsc-section-head">
            <h2>按修改任务定位页面</h2>
            <label class="zsc-filter-box">
              <span class="sr-only">筛选开发任务</span>
              <input
                v-model="devQuery"
                type="search"
                placeholder="筛选任务、模块或文件名（如 背包 / NET_MSG / DEbot）"
              />
            </label>
          </div>

          <div class="zsc-task-table" role="list">
            <a
              v-for="row in filteredDevTasks"
              :key="row.task"
              :href="withBase(row.link)"
              class="zsc-task-row"
              role="listitem"
            >
              <span class="zsc-task-name">{{ row.task }}</span>
              <span class="zsc-task-meta">
                <strong>{{ row.target }}</strong>
                <code>{{ row.files }}</code>
              </span>
            </a>
            <p v-if="filteredDevTasks.length === 0" class="zsc-empty">
              未匹配到任务，可直接按顶栏搜索框全文检索文档。
            </p>
          </div>
        </div>

        <aside class="zsc-cmd-col">
          <div class="zsc-section-head">
            <h2>常用维护命令</h2>
          </div>
          <div class="zsc-cmd-list">
            <div v-for="item in devCommands" :key="item.cmd" class="zsc-cmd-item">
              <div class="zsc-cmd-label">{{ item.label }}</div>
              <div class="zsc-cmd-bar">
                <code>{{ item.cmd }}</code>
                <button
                  type="button"
                  class="zsc-copy-btn"
                  @click="copyCommand(item.cmd)"
                >
                  {{ copiedCmd === item.cmd ? '已复制' : '复制' }}
                </button>
              </div>
            </div>
          </div>

          <div class="zsc-spec-note">
            <strong>单一真相源约定</strong>
            <p>
              命名、注释、提交与记忆写入规则以仓库根目录 <code>SPEC.md</code> 为准；符号与网络消息收发表由
              <code>npm run filemap</code> 自动生成，请勿手改。
            </p>
          </div>
        </aside>
      </div>
    </section>
  </div>
</template>

<style scoped>
.zsc-portal {
  max-width: 1152px;
  margin: 0 auto;
  padding: 36px 24px 64px;
}

.zsc-portal-header {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-end;
  justify-content: space-between;
  gap: 20px 32px;
  padding-bottom: 28px;
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-portal-headline {
  max-width: 660px;
}

.zsc-portal-headline h1 {
  margin: 0;
  font-size: clamp(1.85rem, 3.2vw, 2.55rem);
  font-weight: 700;
  line-height: 1.18;
  letter-spacing: -0.03em;
  color: var(--zsc-ink-1);
}

.zsc-portal-sub {
  margin: 12px 0 0;
  font-size: 15.5px;
  line-height: 1.65;
  color: var(--zsc-ink-2);
}

/* Segmented audience switch (non-button-wall accessible tablist) */
.zsc-segment {
  display: inline-grid;
  grid-template-columns: 1fr 1fr;
  padding: 4px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-md);
  gap: 4px;
  flex-shrink: 0;
}

.zsc-segment-btn {
  padding: 9px 20px;
  border: 0;
  border-radius: 7px;
  background: transparent;
  color: var(--zsc-ink-2);
  font-size: 14.5px;
  font-weight: 600;
  cursor: pointer;
  white-space: nowrap;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-segment-btn:hover:not(.is-active) {
  color: var(--zsc-ink-1);
}

.zsc-segment-btn.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-panel {
  padding-top: 28px;
}

.zsc-data-callout {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px 24px;
  margin-bottom: 24px;
  padding: 16px 20px;
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-left: 3px solid var(--zsc-accent);
  border-radius: var(--zsc-radius-md);
  text-decoration: none;
  transition:
    border-color var(--zsc-dur-fast) var(--zsc-ease),
    background-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-data-callout:hover {
  border-color: var(--zsc-accent);
  background: var(--zsc-surface-hover);
}

.zsc-data-callout-body {
  flex: 1 1 360px;
}

.zsc-data-callout-title {
  font-size: 16px;
  font-weight: 700;
  color: var(--zsc-ink-1);
}

.zsc-data-callout-desc {
  margin: 4px 0 0;
  font-size: 13.5px;
  line-height: 1.6;
  color: var(--zsc-ink-2);
}

.zsc-data-callout-cta {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 14px;
  font-weight: 600;
  color: var(--zsc-accent);
  white-space: nowrap;
}

.zsc-data-callout:hover .zsc-arrow {
  transform: translateX(3px);
}

.zsc-section-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  margin-bottom: 16px;
}

.zsc-section-head h2 {
  margin: 0;
  padding: 0;
  border: 0;
  font-size: 1.15rem;
  font-weight: 650;
  letter-spacing: -0.015em;
  color: var(--zsc-ink-1);
}

.zsc-inline-link {
  font-size: 14px;
  font-weight: 500;
  color: var(--zsc-accent);
  text-decoration: none;
  transition: color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-inline-link:hover {
  color: var(--zsc-accent-hover);
  text-decoration: underline;
  text-underline-offset: 3px;
}

/* 3-column hairline topic grid */
.zsc-grid-3 {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 14px;
}

.zsc-topic-card {
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding: 18px 20px;
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-md);
  text-decoration: none;
  transition:
    border-color var(--zsc-dur-fast) var(--zsc-ease),
    transform var(--zsc-dur-fast) var(--zsc-ease),
    background-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-topic-card:hover {
  border-color: var(--zsc-accent);
  background: var(--zsc-surface-hover);
  transform: translateY(-1px);
}

.zsc-topic-title {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  font-size: 15.5px;
  font-weight: 650;
  color: var(--zsc-ink-1);
}

.zsc-arrow {
  color: var(--zsc-accent);
  font-weight: 600;
  transition: transform var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-topic-card:hover .zsc-arrow {
  transform: translateX(3px);
}

.zsc-topic-desc {
  margin: 0;
  font-size: 14px;
  line-height: 1.65;
  color: var(--zsc-ink-2);
}

/* Player lower split band */
.zsc-split-band {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1.35fr);
  gap: 28px;
  margin-top: 36px;
  padding-top: 28px;
  border-top: 1px solid var(--zsc-border);
}

.zsc-hotkey-list,
.zsc-scenario-list {
  list-style: none;
  margin: 0;
  padding: 0;
  border-top: 1px solid var(--zsc-border);
}

.zsc-hotkey-item {
  display: flex;
  align-items: center;
  gap: 14px;
  padding: 11px 4px;
  border-bottom: 1px solid var(--zsc-border);
  font-size: 14px;
  color: var(--zsc-ink-1);
}

.zsc-hotkey-item .zsc-kbd {
  min-width: 44px;
  flex-shrink: 0;
}

.zsc-scenario-item {
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-scenario-link {
  display: flex;
  flex-direction: column;
  gap: 3px;
  padding: 11px 6px;
  text-decoration: none;
  transition: background-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-scenario-link:hover {
  background: var(--zsc-accent-soft);
}

.zsc-scenario-q {
  font-size: 14.5px;
  font-weight: 600;
  color: var(--zsc-ink-1);
}

.zsc-scenario-a {
  font-size: 13.5px;
  line-height: 1.55;
  color: var(--zsc-ink-2);
}

/* Developer workbench lower split */
.zsc-dev-workbench {
  display: grid;
  grid-template-columns: minmax(0, 1.55fr) minmax(0, 1fr);
  gap: 28px;
  margin-top: 36px;
  padding-top: 28px;
  border-top: 1px solid var(--zsc-border);
}

.zsc-filter-box {
  flex: 1 1 260px;
  max-width: 360px;
}

.zsc-filter-box input {
  width: 100%;
  padding: 8px 12px;
  font-size: 13.5px;
  color: var(--zsc-ink-1);
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  transition: border-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-filter-box input:focus {
  outline: none;
  border-color: var(--zsc-accent);
}

.zsc-task-table {
  border-top: 1px solid var(--zsc-border);
}

.zsc-task-row {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 6px 16px;
  padding: 11px 8px;
  border-bottom: 1px solid var(--zsc-border);
  text-decoration: none;
  transition: background-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-task-row:hover {
  background: var(--zsc-accent-soft);
}

.zsc-task-name {
  font-size: 14px;
  font-weight: 500;
  color: var(--zsc-ink-1);
}

.zsc-task-meta {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 8px;
  font-size: 13px;
}

.zsc-task-meta strong {
  color: var(--zsc-accent);
  font-weight: 600;
}

.zsc-task-meta code {
  font-family: var(--vp-font-family-mono);
  font-size: 12.5px;
  color: var(--zsc-ink-3);
}

.zsc-empty {
  padding: 16px 8px;
  font-size: 14px;
  color: var(--zsc-ink-2);
}

.zsc-cmd-list {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.zsc-cmd-item {
  padding: 12px 14px;
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
}

.zsc-cmd-label {
  font-size: 13.5px;
  font-weight: 600;
  color: var(--zsc-ink-1);
  margin-bottom: 8px;
}

.zsc-cmd-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}

.zsc-cmd-bar code {
  font-family: var(--vp-font-family-mono);
  font-size: 12.5px;
  color: var(--zsc-ink-2);
  overflow-x: auto;
  white-space: nowrap;
}

.zsc-copy-btn {
  padding: 4px 10px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--zsc-accent);
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: var(--zsc-radius-sm);
  cursor: pointer;
  flex-shrink: 0;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-copy-btn:hover {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-spec-note {
  margin-top: 16px;
  padding: 14px 16px;
  background: var(--zsc-bg-alt);
  border-left: 3px solid var(--zsc-accent);
  border-radius: var(--zsc-radius-sm);
  font-size: 13.5px;
  line-height: 1.65;
  color: var(--zsc-ink-2);
}

.zsc-spec-note strong {
  display: block;
  margin-bottom: 4px;
  color: var(--zsc-ink-1);
}

.zsc-spec-note p {
  margin: 0;
}

.sr-only {
  position: absolute;
  width: 1px;
  height: 1px;
  padding: 0;
  margin: -1px;
  overflow: hidden;
  clip: rect(0, 0, 0, 0);
  white-space: nowrap;
  border: 0;
}

@media (max-width: 960px) {
  .zsc-grid-3 {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  .zsc-split-band,
  .zsc-dev-workbench {
    grid-template-columns: 1fr;
  }
}

@media (max-width: 640px) {
  .zsc-portal {
    padding: 24px 16px 48px;
  }
  .zsc-grid-3 {
    grid-template-columns: 1fr;
  }
  .zsc-segment {
    width: 100%;
  }
  .zsc-segment-btn {
    padding: 9px 12px;
  }
}
</style>
