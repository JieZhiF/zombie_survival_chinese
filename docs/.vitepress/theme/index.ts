import DefaultTheme from 'vitepress/theme'
import { useRouter } from 'vitepress'
import { onMounted } from 'vue'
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

/** 渲染页面上还没处理过的 ```mermaid 块。客户端专用。 */
async function renderMermaid() {
  const nodes = Array.from(document.querySelectorAll('.mermaid:not([data-processed])'))
  if (!nodes.length) return

  const mermaid = await loadMermaid()
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'loose',
    theme: document.documentElement.classList.contains('dark') ? 'dark' : 'default',
    fontFamily: 'var(--vp-font-family-base)'
  })
  await mermaid.run({ nodes })
}

export default {
  extends: DefaultTheme,
  setup() {
    const router = useRouter()

    // 首次进入 + 客户端路由切换后都要重跑（SPA 导航不会重新加载脚本）
    onMounted(() => {
      renderMermaid()
      window.setTimeout(renderMermaid, 260)
    })
    router.onAfterRouteChanged = () => {
      window.setTimeout(renderMermaid, 120)
    }
  }
}
