<script setup lang="ts">
import { computed, ref } from 'vue'

export interface KeybindRow {
  key: string
  action: string
  detail: string
  side: 'human' | 'zombie' | 'common'
  command?: string
}

const props = defineProps<{
  items: KeybindRow[]
}>()

const filter = ref<'all' | 'human' | 'zombie' | 'common'>('all')
const copied = ref<string | null>(null)

const tabs = [
  { id: 'all', label: '全部' },
  { id: 'human', label: '人类' },
  { id: 'zombie', label: '僵尸' },
  { id: 'common', label: '通用' }
] as const

const visibleItems = computed(() => {
  if (filter.value === 'all') return props.items
  return props.items.filter((item) => item.side === filter.value || item.side === 'common')
})

const sideLabel: Record<KeybindRow['side'], string> = {
  human: '人类',
  zombie: '僵尸',
  common: '通用'
}

async function copyCmd(cmd: string) {
  if (typeof navigator === 'undefined' || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(cmd)
    copied.value = cmd
    window.setTimeout(() => {
      if (copied.value === cmd) copied.value = null
    }, 1600)
  } catch {
    // ignore clipboard errors
  }
}
</script>

<template>
  <div class="zsc-kb-wrap">
    <div class="zsc-kb-tabs" role="tablist" aria-label="按阵营筛选按键">
      <button
        v-for="tab in tabs"
        :key="tab.id"
        type="button"
        role="tab"
        class="zsc-kb-tab"
        :class="{ 'is-active': filter === tab.id }"
        :aria-selected="filter === tab.id"
        @click="filter = tab.id"
      >
        {{ tab.label }}
      </button>
    </div>

    <div class="zsc-kb-list" role="list">
      <div v-for="row in visibleItems" :key="`${row.key}-${row.action}`" class="zsc-kb-row" role="listitem">
        <div class="zsc-kb-left">
          <kbd class="zsc-kbd">{{ row.key }}</kbd>
          <span class="zsc-kb-side">{{ sideLabel[row.side] }}</span>
        </div>
        <div class="zsc-kb-main">
          <div class="zsc-kb-action">{{ row.action }}</div>
          <div class="zsc-kb-detail">{{ row.detail }}</div>
        </div>
        <div v-if="row.command" class="zsc-kb-cmd">
          <code>{{ row.command }}</code>
          <button type="button" class="zsc-kb-copy" @click="copyCmd(row.command)">
            {{ copied === row.command ? '已复制' : '复制' }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.zsc-kb-wrap {
  margin: 20px 0 28px;
}

.zsc-kb-tabs {
  display: inline-flex;
  padding: 3px;
  margin-bottom: 14px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  gap: 2px;
}

.zsc-kb-tab {
  padding: 6px 14px;
  border: 0;
  border-radius: 4px;
  background: transparent;
  color: var(--zsc-ink-2);
  font-size: 13.5px;
  font-weight: 600;
  cursor: pointer;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-kb-tab.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-kb-list {
  border-top: 1px solid var(--zsc-border);
}

.zsc-kb-row {
  display: grid;
  grid-template-columns: 112px minmax(0, 1fr) auto;
  align-items: center;
  gap: 10px 16px;
  padding: 12px 6px;
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-kb-left {
  display: flex;
  align-items: center;
  gap: 8px;
}

.zsc-kb-side {
  font-size: 12.5px;
  color: var(--zsc-ink-3);
}

.zsc-kb-action {
  font-size: 14.5px;
  font-weight: 600;
  color: var(--zsc-ink-1);
}

.zsc-kb-detail {
  margin-top: 2px;
  font-size: 13.5px;
  line-height: 1.55;
  color: var(--zsc-ink-2);
}

.zsc-kb-cmd {
  display: inline-flex;
  align-items: center;
  gap: 8px;
}

.zsc-kb-cmd code {
  font-family: var(--vp-font-family-mono);
  font-size: 12.5px;
  color: var(--zsc-ink-2);
}

.zsc-kb-copy {
  padding: 3px 9px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--zsc-accent);
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: var(--zsc-radius-sm);
  cursor: pointer;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-kb-copy:hover {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

@media (max-width: 720px) {
  .zsc-kb-row {
    grid-template-columns: 1fr;
    gap: 6px;
  }
}
</style>
