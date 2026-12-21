import type { Theme } from 'vitepress'
import DefaultTheme from 'vitepress/theme'
import { useRouter } from 'vitepress'
import { onMounted, onUnmounted } from 'vue'
import Layout from './Layout.vue'
import AudiencePortal from './components/AudiencePortal.vue'
import DataExplorer from './components/DataExplorer.vue'
import KeybindGrid from './components/KeybindGrid.vue'
import QuickFilterList from './components/QuickFilterList.vue'
import './tokens.css'
import './custom.css'

type MermaidApi = {
  initialize: (config: Record<string, unknown>) => void
  run: (options: { nodes: Element[] }) => Promise<void>
}

let mermaidPromise: Promise<MermaidApi> | null = null

function loadMermaid(): Promise<MermaidApi> {
  if (!mermaidPromise) {
    mermaidPromise = import('mermaid').then((mod) => mod.default as unknown as MermaidApi)
  }
  return mermaidPromise
}

function decodeMermaidSource(raw: string): string {
  try {
    return decodeURIComponent(raw)
  } catch {
    return raw
  }
}

/**
 * 渲染页面上的 ```mermaid 块；从 data-mermaid-src（encodeURIComponent 编码）解码还原完整换行源码，
 * 支持深浅色切换时无损重绘。
 */
async function renderMermaid(force = false) {
  if (typeof document === 'undefined') return
  const allNodes = Array.from(document.querySelectorAll('.mermaid'))
  if (!allNodes.length) return

  const isDark = document.documentElement.classList.contains('dark')
  const themeKey = isDark ? 'dark' : 'default'
  const toRender: Element[] = []

  for (const node of allNodes) {
    const rawAttr = node.getAttribute('data-mermaid-src')
    let src: string
    if (rawAttr) {
      src = decodeMermaidSource(rawAttr)
    } else {
      src = node.textContent || ''
      node.setAttribute('data-mermaid-src', encodeURIComponent(src))
    }
    const renderedTheme = node.getAttribute('data-mermaid-theme')
    const processed = node.hasAttribute('data-processed')

    if (force || !processed || renderedTheme !== themeKey) {
      node.removeAttribute('data-processed')
      node.textContent = src
      node.setAttribute('data-mermaid-theme', themeKey)
      toRender.push(node)
    }
  }

  if (!toRender.length) return

  const mermaid = await loadMermaid()
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'loose',
    theme: themeKey,
    fontFamily: 'var(--vp-font-family-base)'
  })
  await mermaid.run({ nodes: toRender })
}

export default {
  extends: DefaultTheme,
  Layout,
  enhanceApp({ app }) {
    app.component('AudiencePortal', AudiencePortal)
    app.component('DataExplorer', DataExplorer)
    app.component('KeybindGrid', KeybindGrid)
    app.component('QuickFilterList', QuickFilterList)
  },
  setup() {
    const router = useRouter()
    let observer: MutationObserver | null = null
    let lastDark: boolean | null = null

    onMounted(() => {
      lastDark = document.documentElement.classList.contains('dark')
      renderMermaid()
      window.setTimeout(() => renderMermaid(), 240)

      observer = new MutationObserver(() => {
        const nowDark = document.documentElement.classList.contains('dark')
        if (nowDark !== lastDark) {
          lastDark = nowDark
          renderMermaid(true)
        }
      })
      observer.observe(document.documentElement, {
        attributes: true,
        attributeFilter: ['class']
      })
    })

    onUnmounted(() => {
      observer?.disconnect()
      observer = null
    })

    router.onAfterRouteChanged = () => {
      window.setTimeout(() => renderMermaid(), 120)
    }
  }
} satisfies Theme
