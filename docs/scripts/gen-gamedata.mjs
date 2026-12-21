#!/usr/bin/env node
/**
 * gen-gamedata.mjs — ZSC 游戏数据扫描 CLI 与守护模式入口
 *
 * 用法：
 *   node scripts/gen-gamedata.mjs                       # 单次扫描并写入 JSON
 *   node scripts/gen-gamedata.mjs --watch               # 监听 Lua 与补充数据变动（防抖 600ms）+ 每 24 小时定时重扫
 *   node scripts/gen-gamedata.mjs --watch --interval-ms 2000
 *   GAMEDATA_SCAN_INTERVAL_MS=2000 node scripts/gen-gamedata.mjs --watch
 *   node scripts/gen-gamedata.mjs --watch --on-scan "echo scanned"
 */
import fs from 'node:fs'
import path from 'node:path'
import { spawn } from 'node:child_process'
import {
  DEFAULT_INTERVAL_HOURS,
  NOTES_FILE,
  OUTPUT_PATHS,
  REPO_ROOT,
  getWatchTargets,
  scanGameData
} from './lib/scan-gamedata.mjs'

const DEBOUNCE_MS = 600
const DEFAULT_INTERVAL_MS = DEFAULT_INTERVAL_HOURS * 60 * 60 * 1000

function parseCliArgs(argv) {
  let watch = false
  let intervalMs = null
  let onScan = null

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    if (arg === '--watch' || arg === '-w') {
      watch = true
    } else if (arg === '--interval-ms' && argv[i + 1]) {
      intervalMs = Number(argv[++i])
    } else if (arg.startsWith('--interval-ms=')) {
      intervalMs = Number(arg.slice('--interval-ms='.length))
    } else if (arg === '--on-scan' && argv[i + 1]) {
      onScan = argv[++i]
    } else if (arg.startsWith('--on-scan=')) {
      onScan = arg.slice('--on-scan='.length)
    }
  }

  if (intervalMs == null && process.env.GAMEDATA_SCAN_INTERVAL_MS) {
    intervalMs = Number(process.env.GAMEDATA_SCAN_INTERVAL_MS)
  }

  if (!Number.isFinite(intervalMs) || intervalMs <= 0) {
    intervalMs = DEFAULT_INTERVAL_MS
  }

  return { watch, intervalMs, onScan }
}

function runOnScanHook(cmd, meta) {
  if (!cmd) return
  const child = spawn(cmd, {
    shell: true,
    stdio: 'inherit',
    env: {
      ...process.env,
      GAMEDATA_TRIGGER: meta.trigger,
      GAMEDATA_GENERATED_AT: meta.generatedAt
    }
  })
  child.on('error', (err) => {
    console.error(`[gamedata] --on-scan 命令执行失败: ${err.message}`)
  })
}

function formatSummary(data) {
  const { meta } = data
  const c = meta.counts
  const outs = OUTPUT_PATHS.map((p) => path.relative(REPO_ROOT, p)).join(', ')
  return (
    `[gamedata] trigger=${meta.trigger} | ${meta.durationMs}ms | ` +
    `${meta.sourceFileCount} files | ` +
    `weapons=${c.weapons} zombies=${c.zombies} deployables=${c.deployables} ` +
    `trinkets=${c.trinkets} recipes=${c.recipes} breakdowns=${c.breakdowns} ` +
    `skills=${c.skills} mutations=${c.mutations} -> ${outs}`
  )
}

function collectDirsRecursive(rootDir, out = []) {
  if (!fs.existsSync(rootDir)) return out
  out.push(rootDir)
  let entries
  try {
    entries = fs.readdirSync(rootDir, { withFileTypes: true })
  } catch {
    return out
  }
  for (const entry of entries) {
    if (entry.isDirectory()) {
      collectDirsRecursive(path.join(rootDir, entry.name), out)
    }
  }
  return out
}

const { watch, intervalMs, onScan } = parseCliArgs(process.argv.slice(2))
const intervalHours = Math.round((intervalMs / (60 * 60 * 1000)) * 10000) / 10000

function executeScan(trigger) {
  try {
    const data = scanGameData({ trigger, write: true, intervalHours })
    console.log(formatSummary(data))
    runOnScanHook(onScan, data.meta)
    return data
  } catch (err) {
    console.error(`[gamedata] 扫描失败 (trigger=${trigger}):`, err)
    return null
  }
}

// 启动时先执行一次完整扫描
const initial = executeScan(watch ? 'watch-init' : 'cli')
if (!watch) {
  process.exit(initial ? 0 : 1)
}

// 守护模式：监听 Lua 源码目录与补充 JSON，防抖 600ms，外加每 24 小时（或自定义间隔）定时重扫
const watchers = []
let debounceTimer = null
let pendingReason = ''

const scheduleRescan = (reason) => {
  pendingReason = reason
  if (debounceTimer) clearTimeout(debounceTimer)
  debounceTimer = setTimeout(() => {
    debounceTimer = null
    console.log(`[gamedata] 检测到文件变动 (${pendingReason})，触发重扫...`)
    executeScan('watch')
  }, DEBOUNCE_MS)
}

const targets = getWatchTargets()
const watchedDirs = new Set()

const attachDirWatcher = (dir, filterFn) => {
  if (watchedDirs.has(dir) || !fs.existsSync(dir)) return
  watchedDirs.add(dir)
  try {
    const w = fs.watch(dir, { persistent: true }, (_eventType, filename) => {
      if (filename && filterFn && !filterFn(String(filename))) return
      scheduleRescan(filename ? path.join(path.relative(REPO_ROOT, dir), String(filename)) : path.relative(REPO_ROOT, dir))
    })
    w.on('error', (err) => {
      console.warn(`[gamedata] 监听目录异常 (${dir}): ${err.message}`)
    })
    watchers.push(w)
  } catch (err) {
    console.warn(`[gamedata] 无法监听目录 (${dir}): ${err.message}`)
  }
}

for (const dir of targets.dirs) {
  for (const sub of collectDirsRecursive(dir)) {
    attachDirWatcher(sub, (name) => name.endsWith('.lua'))
  }
}

// 监听单文件（按其所在目录监听对应文件名，兼容原子重命名写入）
const watchedFileMap = new Map()
for (const file of targets.files) {
  const dir = path.dirname(file)
  const base = path.basename(file)
  if (!watchedFileMap.has(dir)) watchedFileMap.set(dir, new Set())
  watchedFileMap.get(dir).add(base)
}
for (const [dir, allowedNames] of watchedFileMap.entries()) {
  if (!fs.existsSync(dir)) continue
  try {
    const w = fs.watch(dir, { persistent: true }, (_eventType, filename) => {
      if (!filename || allowedNames.has(String(filename))) {
        scheduleRescan(filename ? path.join(path.relative(REPO_ROOT, dir), String(filename)) : path.relative(REPO_ROOT, dir))
      }
    })
    w.on('error', (err) => {
      console.warn(`[gamedata] 监听文件目录异常 (${dir}): ${err.message}`)
    })
    watchers.push(w)
  } catch (err) {
    console.warn(`[gamedata] 无法监听文件目录 (${dir}): ${err.message}`)
  }
}

const intervalTimer = setInterval(() => {
  console.log(`[gamedata] 达到定时周期 (${intervalMs}ms)，执行自动重扫...`)
  executeScan('interval')
}, intervalMs)

console.log(
  `[gamedata] watch 模式已启动：监听 ${watchers.length} 个目录/文件句柄（防抖 ${DEBOUNCE_MS}ms），` +
    `定时重扫间隔 ${intervalMs}ms（补充数据：${path.relative(REPO_ROOT, NOTES_FILE)}）`
)

const cleanup = () => {
  if (debounceTimer) {
    clearTimeout(debounceTimer)
    debounceTimer = null
  }
  clearInterval(intervalTimer)
  for (const w of watchers) {
    try {
      w.close()
    } catch {
      // ignore
    }
  }
  process.exit(0)
}

process.on('SIGINT', cleanup)
process.on('SIGTERM', cleanup)
