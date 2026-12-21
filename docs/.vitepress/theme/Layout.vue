<script setup lang="ts">
import { computed, watchEffect } from 'vue'
import DefaultTheme from 'vitepress/theme'
import { useRoute } from 'vitepress'
import AudienceBanner from './components/AudienceBanner.vue'

const { Layout } = DefaultTheme
const route = useRoute()

const isHome = computed(() => {
  const path = route.path || '/'
  return path === '/' || path === '/index.html'
})

const isDataPage = computed(() => {
  const path = route.path || '/'
  return /(^|\/)data(\/|\/index\.html|\.html)?$/.test(path) || path.includes('/data/')
})

const hideBanner = computed(() => isHome.value || isDataPage.value)

const audience = computed<'player' | 'dev'>(() => {
  const path = route.path || '/'
  if (path.startsWith('/player/') || path === '/player') return 'player'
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
      <AudienceBanner v-if="!hideBanner" :audience="audience" :path="route.path" />
    </template>
  </Layout>
</template>
