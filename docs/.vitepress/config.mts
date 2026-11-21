import { defineConfig } from 'vitepress'

/**
 * 仓库信息：本地开发时用默认值，CI 里自动读 GITHUB_REPOSITORY，
 * fork 到别的仓库不用改代码。
 */
const GH_REPO = process.env.GITHUB_REPOSITORY || 'JieZhiF/zombie_survival_chinese'
const [GH_OWNER, GH_NAME] = GH_REPO.split('/')

/** GitHub Pages：用户主页仓库 base 为 /，项目仓库为 /<repo>/。 */
const isUserPages = GH_NAME.endsWith('.github.io')
const base =
  process.env.DOCS_BASE ??
  (process.env.GITHUB_ACTIONS ? (isUserPages ? '/' : `/${GH_NAME}/`) : '/')

/**
 * 中文分词：MiniSearch 默认按空白/符号切，整段中文会变成一个 token。
 * 这里对 CJK 逐字 + 相邻二元组，英文/数字仍按词，够本地搜索用。
 */
const CJK = /[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/

function tokenize(text) {
  const out = []
  const chunks = String(text).split(/[\s\-_/\\.,;:!?()[\]{}"'`<>|+=*&^%$#@~]+/)
  for (const chunk of chunks) {
    if (!chunk) continue
    if (!CJK.test(chunk)) {
      out.push(chunk.toLowerCase())
      continue
    }
    const chars = Array.from(chunk)
    for (let i = 0; i < chars.length; i++) {
      const ch = chars[i]
      if (CJK.test(ch)) {
        out.push(ch)
        const next = chars[i + 1]
        if (next && CJK.test(next)) out.push(ch + next)
      } else {
        let word = ch
        while (
          chars[i + 1] &&
          !CJK.test(chars[i + 1]) &&
          !/\s/.test(chars[i + 1])
        ) {
          word += chars[++i]
        }
        out.push(word.toLowerCase())
      }
    }
  }
  return out
}

export default defineConfig({
  lang: 'zh-CN',
  title: 'ZS 开发知识库',
  description: 'Zombie Survival 中文分支的开发指南、跨文件功能页与自动生成的代码索引',

  base,
  cleanUrls: false,
  lastUpdated: true,

  head: [['meta', { name: 'theme-color', content: '#2f6f5e' }]],

  markdown: {
    image: { lazyLoading: true },
    config(md) {
      // ```mermaid 围栏 → <div class="mermaid">，由主题里的客户端脚本渲染
      const fence = md.renderer.rules.fence
      md.renderer.rules.fence = (tokens, idx, options, env, self) => {
        const token = tokens[idx]
        if (token.info.trim() === 'mermaid') {
          return `<div class="mermaid">${md.utils.escapeHtml(token.content)}</div>\n`
        }
        return fence(tokens, idx, options, env, self)
      }
    }
  },

  themeConfig: {
    nav: [
      { text: '指南', link: '/guide/', activeMatch: '^/guide/' },
      { text: '系统', link: '/systems/', activeMatch: '^/systems/' },
      { text: '功能页', link: '/features/', activeMatch: '^/features/' },
      { text: '记忆', link: '/memory/', activeMatch: '^/memory/' },
      { text: '参考', link: '/reference/', activeMatch: '^/reference/' }
    ],

    sidebar: {
      '/guide/': [
        {
          text: '指南',
          items: [
            { text: '开始使用', link: '/guide/' },
            { text: '架构与加载顺序', link: '/guide/architecture' },
            { text: '文档写作约定', link: '/guide/writing' }
          ]
        }
      ],
      '/systems/': [
        {
          text: '系统',
          items: [{ text: '系统总览', link: '/systems/' }]
        }
      ],
      '/features/': [
        {
          text: '功能页',
          items: [
            { text: '功能页总览', link: '/features/' },
            { text: '背包界面', link: '/features/inventory' },
            { text: '商店与军械库', link: '/features/shop' },
            { text: '职业选择', link: '/features/class-select' },
            { text: '技能树', link: '/features/skillweb' },
            { text: '倒地与救援', link: '/features/downed' },
            { text: '武器基础类', link: '/features/weapons' },
            { text: '名片系统', link: '/features/namecards' },
            { text: '设置面板', link: '/features/settings' },
            { text: '调试菜单', link: '/features/debugmenu' },
            { text: '翻译与文案', link: '/features/translate' }
          ]
        }
      ],
      '/memory/': [
        {
          text: '开发记忆',
          items: [
            { text: '索引', link: '/memory/' },
            { text: '2026-11-02', link: '/memory/2026-11-02' },
            { text: '2026-11-01', link: '/memory/2026-11-01' },
            { text: '2026-10-27', link: '/memory/2026-10-27' },
            { text: '2026-08-21', link: '/memory/2026-08-21' },
            { text: '2026-08-20', link: '/memory/2026-08-20' }
          ]
        }
      ],
      '/reference/': [
        {
          text: '参考',
          items: [
            { text: '参考总览', link: '/reference/' },
            { text: '术语表', link: '/reference/glossary' },
            { text: '文件地图（自动生成）', link: '/reference/filemap' }
          ]
        }
      ],
      '/audit/': [
        {
          text: '审计',
          items: [
            { text: '注释漂移（gamemode）', link: '/audit/comment-drift' },
            { text: '注释漂移（entities / weapons）', link: '/audit/comment-drift-entities' },
            { text: '注释漂移（第三轮：基类 / 实体 / 特效）', link: '/audit/comment-drift-round2' },
            { text: '注释漂移（第四轮：武器长尾）', link: '/audit/comment-drift-round3' },
            { text: '交接说明（2026-10-26）', link: '/audit/handoff' }
          ]
        }
      ]
    },

    search: {
      provider: 'local',
      options: {
        miniSearch: {
          options: {
            tokenize,
            processTerm: (term) => term
          },
          searchOptions: {
            fuzzy: 0.2,
            prefix: true,
            boost: { title: 4, text: 2, titles: 1 }
          }
        },
        translations: {
          button: {
            buttonText: '搜索文档',
            buttonAriaLabel: '搜索文档'
          },
          modal: {
            displayDetails: '显示详情',
            resetButtonTitle: '清空',
            backButtonTitle: '返回',
            noResultsText: '没有找到结果',
            footer: {
              selectText: '选择',
              selectKeyAriaLabel: '回车',
              navigateText: '切换',
              navigateUpKeyAriaLabel: '上箭头',
              navigateDownKeyAriaLabel: '下箭头',
              closeText: '关闭',
              closeKeyAriaLabel: 'Esc'
            }
          }
        }
      }
    },

    outline: { level: [2, 3], label: '本页目录' },

    socialLinks: [
      { icon: 'github', link: `https://github.com/${GH_OWNER}/${GH_NAME}` }
    ],

    editLink: {
      pattern: `https://github.com/${GH_OWNER}/${GH_NAME}/edit/main/docs/:path`,
      text: '在 GitHub 上编辑此页'
    },

    docFooter: { prev: '上一页', next: '下一页' },
    lastUpdatedText: '最后更新',
    returnToTopLabel: '回到顶部',
    sidebarMenuLabel: '目录',
    darkModeSwitchLabel: '主题',

    footer: {
      message: '文档与代码同仓库维护；规则以仓库根目录的 SPEC.md 为准',
      copyright: 'JBGM License'
    }
  }
})
