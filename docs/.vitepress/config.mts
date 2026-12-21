import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vitepress'
import { gamedataScannerPlugin } from './plugins/gamedata-scanner'

const DOCS_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

function buildMemorySidebar() {
  const memoryDir = path.join(DOCS_ROOT, 'memory')
  const dates = fs
    .readdirSync(memoryDir)
    .filter((name) => /^\d{4}-\d{2}-\d{2}\.md$/.test(name))
    .map((name) => name.slice(0, -3))
    .sort((a, b) => b.localeCompare(a))

  return [
    {
      text: '开发记忆',
      items: [
        { text: '索引', link: '/memory/' },
        ...dates.map((date) => ({ text: date, link: `/memory/${date}` }))
      ]
    }
  ]
}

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

function tokenize(text: string) {
  const out: string[] = []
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

const playerSidebar = [
  {
    text: '普通玩家查询',
    items: [
      { text: '玩家查询总览', link: '/player/' },
      { text: '新手上手与按键速查', link: '/player/quickstart' },
      { text: '倒地救援与 PvE 生存', link: '/player/survival' },
      { text: '背包、商店与武器改造', link: '/player/equipment' },
      { text: '技能树、转生与僵尸职业', link: '/player/progression' },
      { text: '设置、CS2 准星与名片', link: '/player/customize' },
      { text: '常见问题与玩家术语', link: '/player/faq' }
    ]
  }
]

const devOverviewSidebar = [
  {
    text: '开发者工作台',
    items: [
      { text: '工作台总览', link: '/dev/' },
      { text: '入门与架构规范', link: '/guide/' },
      { text: '玩法与机制', link: '/gameplay/' },
      { text: '界面与本地化', link: '/ui/' },
      { text: '机器人与导航（DEbot）', link: '/ai/' },
      { text: '调试、测试与部署', link: '/ops/' },
      { text: '开发记忆', link: '/memory/' },
      { text: '参考与文件地图', link: '/reference/' }
    ]
  }
]

export default defineConfig({
  lang: 'zh-CN',
  title: 'ZS 中文指南与知识库',
  description: 'Zombie Survival 中文分支的普通玩家查询手册与开发者工程知识库',

  base,
  cleanUrls: false,
  lastUpdated: true,

  vite: {
    plugins: [gamedataScannerPlugin()]
  },

  head: [['meta', { name: 'theme-color', content: '#1f6b56' }]],

  markdown: {
    image: { lazyLoading: true },
    config(md) {
      // ```mermaid 围栏 → <div class="mermaid" data-mermaid-src="...">，规避 Vue 模板空白折叠与插值破坏
      const fence = md.renderer.rules.fence
      md.renderer.rules.fence = (tokens, idx, options, env, self) => {
        const token = tokens[idx]
        if (token.info.trim() === 'mermaid') {
          const encoded = encodeURIComponent(token.content)
          return `<div class="mermaid" data-mermaid-src="${encoded}"></div>\n`
        }
        return fence ? fence(tokens, idx, options, env, self) : ''
      }
    }
  },

  themeConfig: {
    nav: [
      { text: '玩家查询', link: '/player/', activeMatch: '^/player/' },
      { text: '数据查询', link: '/data/', activeMatch: '^/data/' },
      {
        text: '开发者',
        activeMatch: '^/(dev|guide|gameplay|ui|ai|ops)/',
        items: [
          { text: '开发者工作台', link: '/dev/' },
          { text: '入门与架构', link: '/guide/' },
          { text: '玩法与机制', link: '/gameplay/' },
          { text: '界面与本地化', link: '/ui/' },
          { text: '机器人与导航（DEbot）', link: '/ai/' },
          { text: '测试、调试与部署', link: '/ops/' }
        ]
      },
      { text: '开发记忆', link: '/memory/', activeMatch: '^/memory/' },
      { text: '文件地图', link: '/reference/filemap', activeMatch: '^/reference/' }
    ],

    sidebar: {
      '/player/': playerSidebar,
      '/dev/': devOverviewSidebar,
      '/guide/': [
        {
          text: '指南',
          items: [
            { text: '开发者工作台', link: '/dev/' },
            { text: '开始使用', link: '/guide/' },
            { text: '架构与加载顺序', link: '/guide/architecture' },
            { text: '文档写作约定', link: '/guide/writing' }
          ]
        }
      ],
      '/gameplay/': [
        {
          text: '玩法与机制',
          items: [
            { text: '玩法总览', link: '/gameplay/' },
            { text: '倒地与救援', link: '/gameplay/downed' },
            { text: '武器基础类', link: '/gameplay/weapons' },
            { text: '武器配件改造（骨架）', link: '/gameplay/weapon-customize' },
            { text: '技能树', link: '/gameplay/skillweb' },
            { text: '职业选择', link: '/gameplay/class-select' }
          ]
        }
      ],
      '/ui/': [
        {
          text: '界面、交互与本地化',
          items: [
            { text: '界面总览', link: '/ui/' },
            { text: '背包界面', link: '/ui/inventory' },
            { text: '商店与军械库', link: '/ui/shop' },
            { text: '设置面板', link: '/ui/settings' },
            { text: '名片系统', link: '/ui/namecards' },
            { text: 'CS2 风格准星（骨架）', link: '/ui/crosshair' },
            { text: '翻译与文案', link: '/ui/translate' }
          ]
        }
      ],
      '/ai/': [
        {
          text: '机器人与导航（DEbot）',
          items: [
            { text: 'DEbot 总览（骨架）', link: '/ai/' },
            { text: 'NavMesh 与 FlowField（骨架）', link: '/ai/navmesh' }
          ]
        }
      ],
      '/ops/': [
        {
          text: '测试、调试与部署',
          items: [
            { text: '运维总览', link: '/ops/' },
            { text: '调试菜单', link: '/ops/debugmenu' },
            { text: '自动化测试（骨架）', link: '/ops/testing' },
            { text: '文档站构建与部署（骨架）', link: '/ops/deploy' }
          ]
        }
      ],
      '/memory/': buildMemorySidebar(),
      '/reference/': [
        {
          text: '参考',
          items: [
            { text: '参考总览', link: '/reference/' },
            { text: '术语表', link: '/reference/glossary' },
            { text: '文件地图（自动生成）', link: '/reference/filemap' }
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
            buttonText: '搜索指南 / 开发文档',
            buttonAriaLabel: '搜索指南 / 开发文档'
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
      message: '普通玩家指南与开发者文档同仓维护；开发规范以仓库根目录 SPEC.md 为准',
      copyright: 'JBGM License'
    }
  }
})
