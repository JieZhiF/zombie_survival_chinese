<script setup lang="ts">
import { computed, watchEffect } from 'vue'
import DefaultTheme from 'vitepress/theme'
import { useData, useRoute } from 'vitepress'
import AudienceBanner from './components/AudienceBanner.vue'

const { Layout } = DefaultTheme
const route = useRoute()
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

const normalizedPath = computed(() => stripBase(route.path || '/', site.value.base || '/'))

const isHome = computed(() => {
  const path = normalizedPath.value
  return path === '/' || path === '/index.html'
})

const isDataPage = computed(() => {
  const path = normalizedPath.value
  return /^\/data(\/|\/index\.html|\.html)?$/.test(path) || path.startsWith('/data/')
})

const hideBanner = computed(() => isHome.value || isDataPage.value)

const audience = computed<'player' | 'dev'>(() => {
  const path = normalizedPath.value
  if (path.startsWith('/player/') || path === '/player' || path === '/player.html') return 'player'
  if (
    path.startsWith('/dev') ||
    path.startsWith('/guide') ||
    path.startsWith('/gameplay') ||
    path.startsWith('/ui') ||
    path.startsWith('/ai') ||
    path.startsWith('/ops') ||
    path.startsWith('/memory') ||
    path.startsWith('/reference')
  ) {
    return 'dev'
  }
  return 'player'
})

watchEffect(() => {
  if (typeof document !== 'undefined' && !hideBanner.value) {
    document.documentElement.setAttribute('data-audience', audience.value)
  }
})
</script>

<template>
  <Layout>
    <template #doc-before>
      <AudienceBanner v-if="!hideBanner" :audience="audience" :path="normalizedPath" />
    </template>
  </Layout>
</template>
