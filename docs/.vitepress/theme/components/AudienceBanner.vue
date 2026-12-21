<script setup lang="ts">
import { computed } from 'vue'
import { useData, withBase } from 'vitepress'

const { site } = useData()

function stripBase(rawPath: string, base: string): string {
  const path = rawPath || '/'
  const normBase = base && base !== '/' ? (base.endsWith('/') ? base : `${base}/`) : '/'
  if (normBase === '/') return path.startsWith('/') ? path : `/${path}`
  const baseNoSlash = normBase.slice(0, -1)
  if (path === baseNoSlash || path === normBase) return '/'
  if (path.startsWith(normBase)) return `/${path.slice(normBase.length)}`
  return path.startsWith('/') ? path : `/${path}`
}

const props = defineProps<{
  audience: 'player' | 'dev'
  path: string
}>()

interface CrossLink {
  match: string
  target: string
  label: string
}

const PLAYER_TO_DEV: CrossLink[] = [
  { match: '/player/survival', target: '/gameplay/downed', label: '查看开发者实现：倒地与救援状态机' },
  { match: '/player/equipment', target: '/ui/inventory', label: '查看开发者实现：背包与商店代码拼装' },
  { match: '/player/progression', target: '/gameplay/skillweb', label: '查看开发者实现：技能树与职业选择' },
  { match: '/player/customize', target: '/ui/settings', label: '查看开发者实现：设置、准星与名片' },
  { match: '/player/quickstart', target: '/guide/', label: '切换至开发者指南' },
  { match: '/player/faq', target: '/reference/glossary', label: '查看开发者术语表' }
]

const DEV_TO_PLAYER: CrossLink[] = [
  { match: '/gameplay/downed', target: '/player/survival', label: '切换为玩家查询：倒地救援与生存规则' },
  { match: '/gameplay/skillweb', target: '/player/progression', label: '切换为玩家查询：技能树与转生说明' },
  { match: '/gameplay/class-select', target: '/player/progression', label: '切换为玩家查询：僵尸职业选择' },
  { match: '/gameplay/weapon-customize', target: '/player/equipment', label: '切换为玩家查询：重组机与配件改造' },
  { match: '/ui/inventory', target: '/player/equipment', label: '切换为玩家查询：背包、废料与商店' },
  { match: '/ui/shop', target: '/player/equipment', label: '切换为玩家查询：商店与开局预算' },
  { match: '/ui/settings', target: '/player/customize', label: '切换为玩家查询：F4 设置面板' },
  { match: '/ui/crosshair', target: '/player/customize', label: '切换为玩家查询：CS2 准星与分享码' },
  { match: '/ui/namecards', target: '/player/customize', label: '切换为玩家查询：名片系统' },
  { match: '/reference/glossary', target: '/player/faq', label: '切换为玩家查询：常见问题与术语' }
]

const banner = computed(() => {
  const cleanPath = stripBase(props.path || '/', site.value.base || '/').replace(/\.html$/, '')
  if (props.audience === 'player') {
    const matched = PLAYER_TO_DEV.find((item) => cleanPath.startsWith(item.match))
    return {
      roleLabel: '当前阅读：普通玩家查询',
      target: matched ? matched.target : '/dev/',
      actionLabel: matched ? matched.label : '切换到开发者文档'
    }
  }
  const matched = DEV_TO_PLAYER.find((item) => cleanPath.startsWith(item.match))
  return {
    roleLabel: '当前阅读：开发者文档',
    target: matched ? matched.target : '/player/',
    actionLabel: matched ? matched.label : '切换到普通玩家查询'
  }
})
</script>

<template>
  <div class="zsc-context-bar" :class="`is-${audience}`" role="note">
    <span class="zsc-context-role">
      <span class="zsc-context-dot" aria-hidden="true" />
      {{ banner.roleLabel }}
    </span>
    <a class="zsc-context-link" :href="withBase(banner.target)">
      {{ banner.actionLabel }}
      <span aria-hidden="true">→</span>
    </a>
  </div>
</template>

<style scoped>
.zsc-context-bar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 8px 16px;
  margin-bottom: 24px;
  padding: 10px 14px;
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-left: 3px solid var(--zsc-accent);
  border-radius: var(--zsc-radius-sm);
  font-size: 13.5px;
  line-height: 1.45;
}

.zsc-context-role {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  font-weight: 600;
  color: var(--zsc-ink-1);
}

.zsc-context-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--zsc-accent);
  flex-shrink: 0;
}

.zsc-context-link {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  color: var(--zsc-accent);
  font-weight: 500;
  text-decoration: none;
  transition: color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-context-link:hover {
  color: var(--zsc-accent-hover);
  text-decoration: underline;
  text-underline-offset: 3px;
}
</style>
