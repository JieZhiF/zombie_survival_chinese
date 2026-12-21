<script setup lang="ts">
import { computed, ref } from 'vue'
import { withBase } from 'vitepress'

export interface FilterItem {
  title: string
  body: string
  category: string
  command?: string
  link?: string
  linkLabel?: string
}

const props = defineProps<{
  items: FilterItem[]
  placeholder?: string
}>()

const query = ref('')
const activeCategory = ref('全部')
const copied = ref<string | null>(null)

const categories = computed(() => {
  const set = new Set<string>()
  for (const item of props.items) {
    set.add(item.category)
  }
  return ['全部', ...Array.from(set)]
})

const filtered = computed(() => {
  const q = query.value.trim().toLowerCase()
  return props.items.filter((item) => {
    const matchCat = activeCategory.value === '全部' || item.category === activeCategory.value
    if (!matchCat) return false
    if (!q) return true
    return (
      item.title.toLowerCase().includes(q) ||
      item.body.toLowerCase().includes(q) ||
      item.category.toLowerCase().includes(q) ||
      (item.command ? item.command.toLowerCase().includes(q) : false)
    )
  })
})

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
  <div class="zsc-qf">
    <div class="zsc-qf-controls">
      <input
        v-model="query"
        type="search"
        class="zsc-qf-input"
        :placeholder="placeholder || '输入关键词快速筛选…'"
        aria-label="关键词筛选"
      />
      <div class="zsc-qf-cats" role="tablist" aria-label="按分类筛选">
        <button
          v-for="cat in categories"
          :key="cat"
          type="button"
          role="tab"
          class="zsc-qf-cat"
          :class="{ 'is-active': activeCategory === cat }"
          :aria-selected="activeCategory === cat"
          @click="activeCategory = cat"
        >
          {{ cat }}
        </button>
      </div>
    </div>

    <div class="zsc-qf-list" role="list">
      <article v-for="item in filtered" :key="item.title" class="zsc-qf-item" role="listitem">
        <div class="zsc-qf-head">
          <h3>{{ item.title }}</h3>
          <span class="zsc-qf-cat-text">{{ item.category }}</span>
        </div>
        <p class="zsc-qf-body">{{ item.body }}</p>
        <div v-if="item.command || item.link" class="zsc-qf-foot">
          <div v-if="item.command" class="zsc-qf-cmd">
            <code>{{ item.command }}</code>
            <button type="button" class="zsc-qf-copy" @click="copyCmd(item.command)">
              {{ copied === item.command ? '已复制' : '复制' }}
            </button>
          </div>
          <a v-if="item.link" :href="withBase(item.link)" class="zsc-qf-link">
            {{ item.linkLabel || '查看详情' }} →
          </a>
        </div>
      </article>
      <p v-if="filtered.length === 0" class="zsc-qf-empty">
        没有找到匹配条目，可以换个关键词，或点击顶部搜索框全站搜索。
      </p>
    </div>
  </div>
</template>

<style scoped>
.zsc-qf {
  margin: 20px 0 28px;
}

.zsc-qf-controls {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  margin-bottom: 16px;
}

.zsc-qf-input {
  flex: 1 1 240px;
  max-width: 380px;
  padding: 9px 12px;
  font-size: 14px;
  color: var(--zsc-ink-1);
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  transition: border-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-qf-input:focus {
  outline: none;
  border-color: var(--zsc-accent);
}

.zsc-qf-cats {
  display: inline-flex;
  flex-wrap: wrap;
  padding: 3px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  gap: 2px;
}

.zsc-qf-cat {
  padding: 6px 12px;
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

.zsc-qf-cat.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-qf-list {
  border-top: 1px solid var(--zsc-border);
}

.zsc-qf-item {
  padding: 16px 4px;
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-qf-head {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 8px 16px;
}

.zsc-qf-head h3 {
  margin: 0;
  font-size: 15.5px;
  font-weight: 650;
  color: var(--zsc-ink-1);
}

.zsc-qf-cat-text {
  font-size: 13px;
  color: var(--zsc-ink-3);
}

.zsc-qf-body {
  margin: 8px 0 0;
  font-size: 14.5px;
  line-height: 1.7;
  color: var(--zsc-ink-2);
}

.zsc-qf-foot {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 10px 16px;
  margin-top: 10px;
}

.zsc-qf-cmd {
  display: inline-flex;
  align-items: center;
  gap: 8px;
}

.zsc-qf-cmd code {
  font-family: var(--vp-font-family-mono);
  font-size: 13px;
  color: var(--zsc-ink-1);
}

.zsc-qf-copy {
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

.zsc-qf-copy:hover {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-qf-link {
  font-size: 13.5px;
  font-weight: 600;
  color: var(--zsc-accent);
  text-decoration: none;
}

.zsc-qf-link:hover {
  color: var(--zsc-accent-hover);
  text-decoration: underline;
  text-underline-offset: 3px;
}

.zsc-qf-empty {
  padding: 20px 4px;
  font-size: 14px;
  color: var(--zsc-ink-2);
}
</style>
