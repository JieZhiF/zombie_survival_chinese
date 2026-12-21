import fs from 'node:fs'
import path from 'node:path'
import type { Plugin, ViteDevServer } from 'vite'
import {
  DEFAULT_INTERVAL_HOURS,
  OUTPUT_PATHS,
  REPO_ROOT,
  getWatchTargets,
  scanGameData
} from '../../scripts/lib/scan-gamedata.mjs'

const DEBOUNCE_MS = 600
const DEFAULT_INTERVAL_MS = DEFAULT_INTERVAL_HOURS * 60 * 60 * 1000

export interface GamedataScannerPluginOptions {
  /** 定时重扫间隔（毫秒），默认 24 小时，可用环境变量 GAMEDATA_SCAN_INTERVAL_MS 覆盖 */
  intervalMs?: number
  /** 文件改动防抖时间（毫秒），默认 600ms */
  debounceMs?: number
}

function collectDirsRecursive(rootDir: string, out: string[] = []): string[] {
  if (!fs.existsSync(rootDir)) return out
  out.push(rootDir)
  let entries: fs.Dirent[]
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

function notifyGamedataHmr(server: ViteDevServer) {
  const dataJsonPath = path.resolve(OUTPUT_PATHS[0])
  const mods = server.moduleGraph.getModulesByFile(dataJsonPath)
  if (mods && mods.size > 0) {
    for (const mod of mods) {
      server.moduleGraph.invalidateModule(mod)
    }
  }
  server.ws.send({
    type: 'custom',
    event: 'zsc:gamedata-updated',
    data: { updatedAt: new Date().toISOString() }
  })
  server.ws.send({ type: 'full-reload' })
}

/**
 * Vite / VitePress 插件：
 * - buildStart：启动/构建前自动执行一次游戏数据扫描
 * - configureServer：dev 模式下监听 gamemodes/zombiesurvival/ Lua 与补充 JSON 变动
 *   （防抖 600ms 重扫并触发 Vite HMR 刷新）+ 每 24 小时自动定时重扫；
 *   关闭 dev server 时自动清理所有文件监听与定时器。
 */
export function gamedataScannerPlugin(options: GamedataScannerPluginOptions = {}): Plugin {
  const envInterval = Number(process.env.GAMEDATA_SCAN_INTERVAL_MS)
  const intervalMs =
    options.intervalMs && options.intervalMs > 0
      ? options.intervalMs
      : Number.isFinite(envInterval) && envInterval > 0
        ? envInterval
        : DEFAULT_INTERVAL_MS
  const debounceMs = options.debounceMs ?? DEBOUNCE_MS
  const intervalHours = Math.round((intervalMs / (60 * 60 * 1000)) * 10000) / 10000

  let hasScannedOnBuildStart = false

  return {
    name: 'zsc-gamedata-scanner',

    buildStart() {
      if (hasScannedOnBuildStart) return
      hasScannedOnBuildStart = true
      const data = scanGameData({ trigger: 'vite-build', write: true, intervalHours })
      const c = data.meta.counts
      console.log(
        `[zsc-gamedata-scanner] buildStart 扫描完成 (${data.meta.durationMs}ms): ` +
          `weapons=${c.weapons}, zombies=${c.zombies}, deployables=${c.deployables}, ` +
          `trinkets=${c.trinkets}, skills=${c.skills}`
      )
    },

    configureServer(server) {
      const watchers: fs.FSWatcher[] = []
      let debounceTimer: ReturnType<typeof setTimeout> | null = null
      let intervalTimer: ReturnType<typeof setInterval> | null = null
      let closed = false

      const runRescan = (trigger: string, reason: string) => {
        if (closed) return
        try {
          const data = scanGameData({ trigger, write: true, intervalHours })
          const c = data.meta.counts
          server.config.logger.info(
            `[zsc-gamedata-scanner] ${trigger} (${reason}) 重扫完成 (${data.meta.durationMs}ms): ` +
              `weapons=${c.weapons}, zombies=${c.zombies}, deployables=${c.deployables}`,
            { timestamp: true }
          )
          notifyGamedataHmr(server)
        } catch (err) {
          server.config.logger.error(
            `[zsc-gamedata-scanner] 重扫失败: ${err instanceof Error ? err.message : String(err)}`,
            { timestamp: true }
          )
        }
      }

      const scheduleRescan = (reason: string) => {
        if (closed) return
        if (debounceTimer) clearTimeout(debounceTimer)
        debounceTimer = setTimeout(() => {
          debounceTimer = null
          runRescan('vite-watch', reason)
        }, debounceMs)
      }

      const targets = getWatchTargets()
      const watchedDirs = new Set<string>()

      for (const dir of targets.dirs) {
        for (const sub of collectDirsRecursive(dir)) {
          if (watchedDirs.has(sub) || !fs.existsSync(sub)) continue
          watchedDirs.add(sub)
          try {
            const w = fs.watch(sub, (_event, filename) => {
              if (filename && !String(filename).endsWith('.lua')) return
              const label = filename
                ? path.join(path.relative(REPO_ROOT, sub), String(filename))
                : path.relative(REPO_ROOT, sub)
              scheduleRescan(label)
            })
            w.on('error', () => {})
            watchers.push(w)
          } catch {
            // 忽略单个无法监听的目录
          }
        }
      }

      const fileMap = new Map<string, Set<string>>()
      for (const file of targets.files) {
        const dir = path.dirname(file)
        const base = path.basename(file)
        if (!fileMap.has(dir)) fileMap.set(dir, new Set())
        fileMap.get(dir)!.add(base)
      }

      for (const [dir, allowed] of fileMap.entries()) {
        if (!fs.existsSync(dir)) continue
        try {
          const w = fs.watch(dir, (_event, filename) => {
            if (!filename || allowed.has(String(filename))) {
              const label = filename
                ? path.join(path.relative(REPO_ROOT, dir), String(filename))
                : path.relative(REPO_ROOT, dir)
              scheduleRescan(label)
            }
          })
          w.on('error', () => {})
          watchers.push(w)
        } catch {
          // 忽略单个无法监听的文件目录
        }
      }

      intervalTimer = setInterval(() => {
        runRescan('vite-interval', `每 ${intervalHours}h 定时重扫`)
      }, intervalMs)

      const cleanup = () => {
        if (closed) return
        closed = true
        if (debounceTimer) {
          clearTimeout(debounceTimer)
          debounceTimer = null
        }
        if (intervalTimer) {
          clearInterval(intervalTimer)
          intervalTimer = null
        }
        for (const w of watchers) {
          try {
            w.close()
          } catch {
            // ignore
          }
        }
        watchers.length = 0
      }

      server.httpServer?.once('close', cleanup)
      const originalClose = server.close.bind(server)
      server.close = async () => {
        cleanup()
        return originalClose()
      }
    }
  }
}

export default gamedataScannerPlugin
