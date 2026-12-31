#!/usr/bin/env node
/**
 * gen-filemap.mjs —— 扫描 gamemode 源码，生成「符号 → 文件」反向索引。
 *
 * 产出：docs/reference/filemap.md
 *   - VGUI 面板注册名 → 文件/行
 *   - NET_MSG 常量 → 定义/发送/接收文件
 *   - loader / include 关系（谁装了谁）
 *   - 目录文件数
 *
 * 只读源码，不执行 Lua。输出按路径/名称排序，保证同一份代码生成同一份文档。
 *
 * 用法：
 *   node scripts/gen-filemap.mjs            # 写入 docs/reference/filemap.md
 *   node scripts/gen-filemap.mjs --stdout   # 只打印，不写文件（调试用）
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const DOCS_DIR = path.resolve(HERE, '..')
const REPO_ROOT = path.resolve(DOCS_DIR, '..')
const GM_ROOT = path.join(REPO_ROOT, 'gamemodes/zombiesurvival')
const OUT_FILE = path.join(DOCS_DIR, 'reference/filemap.md')

const REPO =
  process.env.DOCS_REPO ||
  process.env.GITHUB_REPOSITORY ||
  'JieZhiF/zombie_survival_modified_edition'
const BRANCH = process.env.DOCS_BRANCH || 'main'

const toPosix = (p) => p.split(path.sep).join('/')
const relRepo = (p) => toPosix(path.relative(REPO_ROOT, p))
const relGm = (p) => toPosix(path.relative(GM_ROOT, p))
const blob = (p, line) =>
  `https://github.com/${REPO}/blob/${BRANCH}/${relRepo(p)}` + (line ? `#L${line}` : '')

/** 行号：返回 index 所在的 1-based 行。 */
function lineAt(text, index) {
  let line = 1
  for (let i = 0; i < index && i < text.length; i++) {
    if (text.charCodeAt(i) === 10) line++
  }
  return line
}

function walkLua(dir, out = []) {
  let entries
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true })
  } catch {
    return out
  }
  for (const entry of entries) {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) walkLua(full, out)
    else if (entry.name.endsWith('.lua')) out.push(full)
  }
  return out
}

/** 把源码里的相对路径解析成真实文件；解析不到返回 null。 */
function resolveInclude(includer, target) {
  const clean = target.replace(/\\/g, '/').replace(/^\.\//, '')
  const candidates = [
    path.resolve(path.dirname(includer), clean),
    path.resolve(GM_ROOT, clean),
    path.resolve(GM_ROOT, '..', clean),
    path.resolve(GM_ROOT, '..', 'entities', clean)
  ]
  for (const candidate of candidates) {
    if (candidate.endsWith('.lua') && fs.existsSync(candidate)) return candidate
  }
  return null
}

const files = walkLua(GM_ROOT).sort()

const includes = [] // { from, target, to, line, kind }
const panels = [] // { name, file, line }
const netDefs = new Map() // NAME -> { value, file, line }
const netSenders = new Map() // NAME -> [{ file, line }]
const netReceivers = new Map()
const netRefs = new Map() // NAME -> Set(file)

const reInclude =
  /(?<![\w.])(AddCSLuaFile|include_library|include_folder|include|loader\.LoadDir)\s*\(\s*["']([^"']+)["']/g
const reRegister = /(?<![\w.])vgui\.Register\s*\(\s*["']([^"']+)["']/g
const reNetRef = /\bNET_MSG\.([A-Z0-9_]+)/g
const reNetStart = /net\.Start\s*\(\s*NET_MSG\.([A-Z0-9_]+)/g
const reNetReceive = /net\.Receive\s*\(\s*NET_MSG\.([A-Z0-9_]+)/g
const reNetDef = /^\s*([A-Z0-9_]+)\s*=\s*["']([^"']+)["']/gm

for (const file of files) {
  const text = fs.readFileSync(file, 'utf8')

  for (const m of text.matchAll(reInclude)) {
    const [full, kind, target] = m
    const targetFile = resolveInclude(file, target)
    includes.push({
      from: file,
      target,
      to: targetFile,
      line: lineAt(text, m.index),
      kind
    })
  }

  for (const m of text.matchAll(reRegister)) {
    panels.push({ name: m[1], file, line: lineAt(text, m.index) })
  }

  for (const m of text.matchAll(reNetStart)) {
    const list = netSenders.get(m[1]) || []
    list.push({ file, line: lineAt(text, m.index) })
    netSenders.set(m[1], list)
  }

  for (const m of text.matchAll(reNetReceive)) {
    const list = netReceivers.get(m[1]) || []
    list.push({ file, line: lineAt(text, m.index) })
    netReceivers.set(m[1], list)
  }

  for (const m of text.matchAll(reNetRef)) {
    if (!netRefs.has(m[1])) netRefs.set(m[1], new Set())
    netRefs.get(m[1]).add(file)
  }
}

const netMessagesFile = path.join(GM_ROOT, 'gamemode/net_messages.lua')
if (fs.existsSync(netMessagesFile)) {
  const text = fs.readFileSync(netMessagesFile, 'utf8')
  for (const m of text.matchAll(reNetDef)) {
    netDefs.set(m[1], {
      value: m[2],
      file: netMessagesFile,
      line: lineAt(text, m.index)
    })
  }
}

// 反向 include：目标文件 ← 包含它的文件
const includedBy = new Map()
for (const edge of includes) {
  if (!edge.to) continue
  const key = edge.to
  if (!includedBy.has(key)) includedBy.set(key, [])
  includedBy.get(key).push(edge)
}

const dirCounts = new Map()
for (const file of files) {
  const rel = relGm(file)
  const dir = rel.includes('/') ? rel.slice(0, rel.lastIndexOf('/')) : '(根)'
  const top = dir.split('/')[0]
  dirCounts.set(top, (dirCounts.get(top) || 0) + 1)
}

/** 表格单元：`路径`，链接到 GitHub 对应行。 */
const cell = (file, line, label) =>
  `[\`${label || relGm(file)}\`](${blob(file, line)})`

const out = []
out.push('---')
out.push('outline: deep')
out.push('---')
out.push('')
out.push('# 文件地图（自动生成）')
out.push('')
out.push(
  '> 本页由 `npm run filemap`（`docs/scripts/gen-filemap.mjs`）扫描源码生成，**请勿手改**。' +
    '改了代码后重新生成即可；CI 构建时也会重新跑一遍。'
)
out.push('')

out.push('## 概览')
out.push('')
out.push('| 指标 | 数量 |')
out.push('| --- | --- |')
out.push(`| Lua 文件 | ${files.length} |`)
out.push(`| VGUI 注册名 | ${panels.length} |`)
out.push(`| NET_MSG 常量 | ${netDefs.size} |`)
out.push(`| include / 装载边 | ${includes.length} |`)
out.push('')

out.push('## VGUI 面板')
out.push('')
out.push('注册名来自 `vgui.Register("Name", ...)`。注册名与文件名不同是常态（见 `vgui/AGENTS.md`）。')
out.push('')
out.push('| 注册名 | 文件 | 行 |')
out.push('| --- | --- | --- |')
const panelByName = new Map()
for (const panel of panels) {
  if (!panelByName.has(panel.name)) panelByName.set(panel.name, [])
  panelByName.get(panel.name).push(panel)
}
for (const name of [...panelByName.keys()].sort((a, b) => a.localeCompare(b))) {
  const list = panelByName.get(name)
  list.sort((a, b) => relGm(a.file).localeCompare(relGm(b.file)))
  if (list.length > 1) {
    out.push(
      `| \`${name}\` ⚠ 重复 | ${list
        .map((p) => `${cell(p.file, p.line)}（${p.line}）`)
        .join('<br>')} | — |`
    )
  } else {
    const p = list[0]
    out.push(`| \`${name}\` | ${cell(p.file, p.line)} | ${p.line} |`)
  }
}
out.push('')

out.push('## NET_MSG 消息')
out.push('')
out.push('定义在 `gamemode/net_messages.lua`；「发送」是 `net.Start`，「接收」是 `net.Receive`。')
out.push('')
out.push('| 常量 | 字符串 | 定义 | 发送 | 接收 |')
out.push('| --- | --- | --- | --- | --- |')
const netNames = [...netDefs.keys()].sort((a, b) => a.localeCompare(b))
for (const name of netNames) {
  const def = netDefs.get(name)
  const senders = (netSenders.get(name) || [])
    .sort((a, b) => relGm(a.file).localeCompare(relGm(b.file)))
    .map((s) => cell(s.file, s.line))
  const receivers = (netReceivers.get(name) || [])
    .sort((a, b) => relGm(a.file).localeCompare(relGm(b.file)))
    .map((s) => cell(s.file, s.line))
  out.push(
    `| \`${name}\` | \`${def.value}\` | ${cell(def.file, def.line)} | ${senders.join('<br>') || '—'} | ${receivers.join('<br>') || '—'} |`
  )
}
out.push('')

out.push('## 装载入口')
out.push('')
out.push('三种装载方式：入口手工清单、`loader.LoadDir`、`include_library`（目录级）。下表是后两种。')
out.push('')
out.push('| 调用 | 目标 | 文件 | 行 |')
out.push('| --- | --- | --- | --- |')
const loaders = includes
  .filter((e) => e.kind === 'loader.LoadDir' || e.kind === 'include_library')
  .sort(
    (a, b) =>
      a.kind.localeCompare(b.kind) ||
      a.target.localeCompare(b.target) ||
      relGm(a.from).localeCompare(relGm(b.from))
  )
for (const edge of loaders) {
  out.push(
    `| \`${edge.kind}\` | \`${edge.target}\` | ${cell(edge.from, edge.line)} | ${edge.line} |`
  )
}
out.push('')

out.push('## 文件被谁包含')
out.push('')
out.push(
  '反向索引：按被包含文件的路径排序。同一文件被多处包含时逐条列出，' +
    '便于定位「改这个文件会影响谁」。'
)
out.push('')
out.push('| 被包含文件 | 包含它的文件（行） |')
out.push('| --- | --- |')
const includedFiles = [...includedBy.keys()].sort((a, b) => relGm(a).localeCompare(relGm(b)))
for (const target of includedFiles) {
  const list = includedBy
    .get(target)
    .sort(
      (a, b) => relGm(a.from).localeCompare(relGm(b.from)) || a.line - b.line
    )
  const shown = list.slice(0, 12).map((e) => `${cell(e.from, e.line, relGm(e.from))}（${e.line}）`)
  const more = list.length > shown.length ? `<br>等 ${list.length} 处` : ''
  out.push(`| ${cell(target)} | ${shown.join('<br>')}${more} |`)
}
out.push('')

out.push('## 目录文件数')
out.push('')
out.push('| 目录（相对 `gamemodes/zombiesurvival/`） | Lua 文件 |')
out.push('| --- | --- |')
for (const [dir, count] of [...dirCounts.entries()].sort((a, b) =>
  a[0].localeCompare(b[0])
)) {
  out.push(`| \`${dir}\` | ${count} |`)
}
out.push('')

const markdown = out.join('\n')

if (process.argv.includes('--stdout')) {
  process.stdout.write(markdown)
} else {
  fs.mkdirSync(path.dirname(OUT_FILE), { recursive: true })
  fs.writeFileSync(OUT_FILE, markdown)
  console.log(
    `filemap: ${files.length} lua files, ${panels.length} panels, ` +
      `${netDefs.size} net messages, ${includes.length} include edges -> ${path.relative(REPO_ROOT, OUT_FILE)}`
  )
}
