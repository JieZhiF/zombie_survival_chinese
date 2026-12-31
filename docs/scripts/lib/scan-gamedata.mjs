/**
 * scan-gamedata.mjs — ZSC 游戏数据纯静态扫描引擎（零第三方依赖）
 *
 * 扫描 gamemodes/zombiesurvival/ 下的 Lua 源码，提取：
 *   weapons / zombies / deployables / trinkets / recipes / breakdowns / skills / mutations
 * 若存在 docs/scripts/data/weapon-special-notes.json，自动无损合并重组分支与特殊机制说明。
 *
 * 产出写入：
 *   - docs/.vitepress/data/gamedata.json
 *   - docs/public/data/gamedata.json
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
export const DOCS_DIR = path.resolve(HERE, '../..')
export const REPO_ROOT = path.resolve(DOCS_DIR, '..')
export const GM_ROOT = path.join(REPO_ROOT, 'gamemodes/zombiesurvival')
export const NOTES_FILE = path.join(DOCS_DIR, 'scripts/data/weapon-special-notes.json')
export const OUTPUT_PATHS = [
  path.join(DOCS_DIR, '.vitepress/data/gamedata.json'),
  path.join(DOCS_DIR, 'public/data/gamedata.json')
]
export const DEFAULT_INTERVAL_HOURS = 72

const toPosix = (p) => p.split(path.sep).join('/')
const relRepo = (p) => toPosix(path.relative(REPO_ROOT, p))

function getRepoMeta() {
  const repo =
    process.env.DOCS_REPO ||
    process.env.GITHUB_REPOSITORY ||
    'JieZhiF/zombie_survival_modified_edition'
  const branch = process.env.DOCS_BRANCH || 'main'
  return { repo, branch }
}

function makeSourceRef(repo, branch, label, filePathOrRel, line = null) {
  const rel = path.isAbsolute(filePathOrRel) ? relRepo(filePathOrRel) : toPosix(filePathOrRel)
  const validLine = Number.isInteger(line) && line > 0 ? line : null
  const url = `https://github.com/${repo}/blob/${branch}/${rel}${validLine ? `#L${validLine}` : ''}`
  return { label, path: rel, line: validLine, url }
}

function dedupeSources(list) {
  const seen = new Set()
  const out = []
  for (const item of list) {
    if (!item || !item.path) continue
    const key = `${item.path}:${item.line ?? ''}:${item.label}`
    if (seen.has(key)) continue
    seen.add(key)
    out.push(item)
  }
  return out
}

/** 计算 index 所在的 1-based 行号（stripLuaComments 保留全部换行，因此行号与原文件完全一致） */
function lineAt(text, index) {
  if (index == null || index < 0) return null
  let line = 1
  const limit = Math.min(index, text.length)
  for (let i = 0; i < limit; i++) {
    if (text.charCodeAt(i) === 10) line++
  }
  return line
}

/** 返回需要监听热重载的目录与补充数据文件路径 */
export function getWatchTargets() {
  return {
    dirs: [
      path.join(GM_ROOT, 'gamemode/languages'),
      path.join(GM_ROOT, 'gamemode/zombieclasses'),
      path.join(GM_ROOT, 'gamemode/skillweb'),
      path.join(GM_ROOT, 'gamemode/inventory/shared'),
      path.join(GM_ROOT, 'entities/weapons'),
      path.join(GM_ROOT, 'entities/entities')
    ],
    files: [
      path.join(GM_ROOT, 'gamemode/sh_globals.lua'),
      path.join(GM_ROOT, 'gamemode/sh_options.lua'),
      path.join(GM_ROOT, 'gamemode/sh_weaponquality.lua'),
      path.join(GM_ROOT, 'gamemode/sh_zombieshop.lua'),
      NOTES_FILE
    ]
  }
}

// ============================================================================
// 1. Lua 词法辅助：去注释、字符串解转义、括号平衡函数调用提取、安全表达式求值
// ============================================================================

/**
 * 剥离 Lua 单行注释 (-- ...) 与多行注释 (--[=[ ... ]=])，
 * 同时保留引号字符串与长括号字符串中的内容不被误伤。
 */
export function stripLuaComments(src) {
  let out = ''
  const n = src.length
  let i = 0

  const matchLongBracket = (pos) => {
    if (src[pos] !== '[') return -1
    let j = pos + 1
    while (j < n && src[j] === '=') j++
    if (j < n && src[j] === '[') return j - pos - 1
    return -1
  }

  const findLongBracketClose = (pos, eqCount) => {
    const closer = ']' + '='.repeat(eqCount) + ']'
    const idx = src.indexOf(closer, pos)
    return idx === -1 ? n : idx + closer.length
  }

  while (i < n) {
    const ch = src[i]

    // 引号字符串
    if (ch === '"' || ch === "'") {
      const quote = ch
      out += ch
      i++
      while (i < n) {
        const c = src[i]
        out += c
        i++
        if (c === '\\' && i < n) {
          out += src[i]
          i++
        } else if (c === quote) {
          break
        }
      }
      continue
    }

    // 长括号字符串 [[ ... ]] 或 [=[ ... ]=]
    if (ch === '[') {
      const eq = matchLongBracket(i)
      if (eq >= 0) {
        const end = findLongBracketClose(i + eq + 2, eq)
        out += src.slice(i, end)
        i = end
        continue
      }
    }

    // 注释
    if (ch === '-' && i + 1 < n && src[i + 1] === '-') {
      const eq = matchLongBracket(i + 2)
      if (eq >= 0) {
        const end = findLongBracketClose(i + 2 + eq + 2, eq)
        // 保留换行数量，避免相邻两行黏连
        for (let k = i; k < end; k++) {
          if (src[k] === '\n') out += '\n'
        }
        i = end
      } else {
        i += 2
        while (i < n && src[i] !== '\n') i++
      }
      continue
    }

    out += ch
    i++
  }

  return out
}

function unescapeLuaQuoted(raw) {
  let out = ''
  for (let i = 0; i < raw.length; i++) {
    const ch = raw[i]
    if (ch === '\\' && i + 1 < raw.length) {
      const next = raw[++i]
      if (next === 'n') out += '\n'
      else if (next === 'r') out += '\r'
      else if (next === 't') out += '\t'
      else if (next === '\\') out += '\\'
      else if (next === '"') out += '"'
      else if (next === "'") out += "'"
      else if (next === '\n') out += '\n'
      else out += next
    } else {
      out += ch
    }
  }
  return out
}

/** 从 pos 开始读取一个 Lua 字符串字面量（"..." / '...' / [[...]]），返回 { value, end } 或 null */
function readLuaStringLiteral(src, pos) {
  const n = src.length
  while (pos < n && /\s/.test(src[pos])) pos++
  if (pos >= n) return null

  const ch = src[pos]
  if (ch === '"' || ch === "'") {
    let i = pos + 1
    let raw = ''
    while (i < n) {
      const c = src[i]
      if (c === '\\' && i + 1 < n) {
        raw += c + src[i + 1]
        i += 2
      } else if (c === ch) {
        return { value: unescapeLuaQuoted(raw), end: i + 1 }
      } else {
        raw += c
        i++
      }
    }
    return null
  }

  if (ch === '[') {
    let j = pos + 1
    while (j < n && src[j] === '=') j++
    if (j < n && src[j] === '[') {
      const eq = j - pos - 1
      const closer = ']' + '='.repeat(eq) + ']'
      let start = j + 1
      if (src[start] === '\r' && src[start + 1] === '\n') start += 2
      else if (src[start] === '\n') start += 1
      const closeIdx = src.indexOf(closer, start)
      if (closeIdx === -1) return null
      return { value: src.slice(start, closeIdx), end: closeIdx + closer.length }
    }
  }

  return null
}

/** 扫描与 src[openIdx] 匹配的闭括号（支持 () / {} / []），忽略字符串内部字符 */
function findMatchingDelim(src, openIdx, openChar, closeChar) {
  let depth = 0
  const n = src.length
  let i = openIdx

  while (i < n) {
    const ch = src[i]
    if (ch === '"' || ch === "'") {
      const lit = readLuaStringLiteral(src, i)
      if (lit) {
        i = lit.end
        continue
      }
    }
    if (ch === '[') {
      let j = i + 1
      while (j < n && src[j] === '=') j++
      if (j < n && src[j] === '[') {
        const lit = readLuaStringLiteral(src, i)
        if (lit) {
          i = lit.end
          continue
        }
      }
    }
    if (ch === openChar) depth++
    else if (ch === closeChar) {
      depth--
      if (depth === 0) return i
    }
    i++
  }
  return -1
}

/** 按顶层逗号拆分参数列表字符串，尊重嵌套 () / {} / 字符串 */
function splitTopLevelArgs(argStr) {
  const args = []
  const n = argStr.length
  let depthParen = 0
  let depthBrace = 0
  let depthBracket = 0
  let start = 0
  let i = 0

  while (i < n) {
    const ch = argStr[i]
    if (ch === '"' || ch === "'") {
      const lit = readLuaStringLiteral(argStr, i)
      if (lit) {
        i = lit.end
        continue
      }
    }
    if (ch === '[') {
      let j = i + 1
      while (j < n && argStr[j] === '=') j++
      if (j < n && argStr[j] === '[') {
        const lit = readLuaStringLiteral(argStr, i)
        if (lit) {
          i = lit.end
          continue
        }
      }
      depthBracket++
      i++
      continue
    }
    if (ch === ']') {
      depthBracket--
      i++
      continue
    }
    if (ch === '(') depthParen++
    else if (ch === ')') depthParen--
    else if (ch === '{') depthBrace++
    else if (ch === '}') depthBrace--
    else if (ch === ',' && depthParen === 0 && depthBrace === 0 && depthBracket === 0) {
      args.push(argStr.slice(start, i).trim())
      start = i + 1
    }
    i++
  }
  const tail = argStr.slice(start).trim()
  if (tail.length > 0 || args.length > 0) {
    args.push(tail)
  }
  return args
}

/**
 * 提取所有匹配正则的函数调用，返回 [{ matchIndex, endIndex, args, rawArgs, fullMatch }]
 * regex 必须以匹配左括号 '(' 结尾（或紧跟 '('），且带 /g 标志。
 */
function extractCalls(src, regex) {
  const results = []
  const re = new RegExp(regex.source, regex.flags.includes('g') ? regex.flags : regex.flags + 'g')
  let m
  while ((m = re.exec(src)) !== null) {
    const openIdx = m.index + m[0].length - 1
    if (src[openIdx] !== '(') continue
    const closeIdx = findMatchingDelim(src, openIdx, '(', ')')
    if (closeIdx === -1) continue
    const rawArgs = src.slice(openIdx + 1, closeIdx)
    results.push({
      match: m,
      matchIndex: m.index,
      openIdx,
      endIndex: closeIdx + 1,
      rawArgs,
      args: splitTopLevelArgs(rawArgs)
    })
  }
  return results
}

/** 解析字符串拼接表达式（支持 translate.Get / translate.Format / 字符串字面量 / 本地变量） */
function resolveLuaStringExpr(expr, langMap, fallbackMap = {}, locals = {}) {
  if (!expr) return ''
  const trimmed = expr.trim()
  if (trimmed === 'nil' || trimmed === 'false') return ''

  // 按顶层 ".." 拆分拼接段
  const parts = []
  const n = trimmed.length
  let depthParen = 0
  let depthBrace = 0
  let start = 0
  let i = 0
  while (i < n) {
    const ch = trimmed[i]
    if (ch === '"' || ch === "'") {
      const lit = readLuaStringLiteral(trimmed, i)
      if (lit) {
        i = lit.end
        continue
      }
    }
    if (ch === '[') {
      let j = i + 1
      while (j < n && trimmed[j] === '=') j++
      if (j < n && trimmed[j] === '[') {
        const lit = readLuaStringLiteral(trimmed, i)
        if (lit) {
          i = lit.end
          continue
        }
      }
    }
    if (ch === '(') depthParen++
    else if (ch === ')') depthParen--
    else if (ch === '{') depthBrace++
    else if (ch === '}') depthBrace--
    else if (ch === '.' && trimmed[i + 1] === '.' && depthParen === 0 && depthBrace === 0) {
      parts.push(trimmed.slice(start, i).trim())
      i += 2
      start = i
      continue
    }
    i++
  }
  parts.push(trimmed.slice(start).trim())

  let result = ''
  for (const part of parts) {
    if (!part) continue

    // 1. 字符串字面量
    const lit = readLuaStringLiteral(part, 0)
    if (lit && part.slice(lit.end).trim() === '') {
      result += lit.value
      continue
    }

    // 2. translate.Get("key")
    const mGet = part.match(/^translate\.Get\s*\(([\s\S]*)\)$/)
    if (mGet) {
      const key = resolveLuaStringExpr(mGet[1], langMap, fallbackMap, locals)
      if (key) {
        const val = langMap[key] ?? fallbackMap[key] ?? key
        result += val
      }
      continue
    }

    // 3. translate.Format("key", ...)
    const mFmt = part.match(/^translate\.Format\s*\(([\s\S]*)\)$/)
    if (mFmt) {
      const fmtArgs = splitTopLevelArgs(mFmt[1])
      const key = resolveLuaStringExpr(fmtArgs[0], langMap, fallbackMap, locals)
      let tpl = langMap[key] ?? fallbackMap[key] ?? key
      let argIdx = 1
      tpl = tpl.replace(/%[sdif]/g, () => {
        const raw = fmtArgs[argIdx++]
        if (!raw) return ''
        const resolved = resolveLuaStringExpr(raw, langMap, fallbackMap, locals)
        return resolved || raw
      })
      result += tpl
      continue
    }

    // 4. 已知局部变量（例如 GOOD / BAD / description）
    if (Object.prototype.hasOwnProperty.call(locals, part)) {
      result += locals[part]
      continue
    }

    // 5. 纯数字拼接
    if (/^-?\d+(?:\.\d+)?$/.test(part)) {
      result += part
      continue
    }
  }

  return result.trim()
}

/**
 * 安全的算术表达式求值器，支持 + - * / ()、math.floor/ceil/Round/min/max、变量查找。
 */
function evalLuaNumber(expr, vars = {}) {
  if (expr == null) return null
  let s = String(expr).trim()
  if (!s || s === 'nil' || s === 'false' || s === 'true') return null

  // 去掉括号包裹的纯表达式尾部杂项（如注释残留/分号）
  s = s.replace(/;+$/, '').trim()

  // 分词
  const tokens = []
  let i = 0
  while (i < s.length) {
    const ch = s[i]
    if (/\s/.test(ch)) {
      i++
      continue
    }
    if (/\d/.test(ch) || (ch === '.' && /\d/.test(s[i + 1] || ''))) {
      let j = i
      while (j < s.length && /[\d.eE]/.test(s[j])) {
        if ((s[j] === 'e' || s[j] === 'E') && (s[j + 1] === '+' || s[j + 1] === '-')) j += 2
        else j++
      }
      tokens.push({ type: 'num', val: Number(s.slice(i, j)) })
      i = j
      continue
    }
    if (/[A-Za-z_]/.test(ch)) {
      let j = i
      while (j < s.length && /[A-Za-z0-9_.]/.test(s[j])) j++
      tokens.push({ type: 'id', val: s.slice(i, j) })
      i = j
      continue
    }
    if ('+-*/(),'.includes(ch)) {
      tokens.push({ type: 'op', val: ch })
      i++
      continue
    }
    return null
  }

  let pos = 0
  const peek = () => tokens[pos]
  const consume = () => tokens[pos++]

  function parseExpr() {
    let left = parseTerm()
    if (left === null) return null
    while (peek() && peek().type === 'op' && (peek().val === '+' || peek().val === '-')) {
      const op = consume().val
      const right = parseTerm()
      if (right === null) return null
      left = op === '+' ? left + right : left - right
    }
    return left
  }

  function parseTerm() {
    let left = parseUnary()
    if (left === null) return null
    while (peek() && peek().type === 'op' && (peek().val === '*' || peek().val === '/')) {
      const op = consume().val
      const right = parseUnary()
      if (right === null) return null
      if (op === '/' && right === 0) return null
      left = op === '*' ? left * right : left / right
    }
    return left
  }

  function parseUnary() {
    if (peek() && peek().type === 'op' && (peek().val === '+' || peek().val === '-')) {
      const op = consume().val
      const val = parseUnary()
      if (val === null) return null
      return op === '-' ? -val : val
    }
    return parsePrimary()
  }

  function parsePrimary() {
    const tok = peek()
    if (!tok) return null
    if (tok.type === 'num') {
      consume()
      return Number.isFinite(tok.val) ? tok.val : null
    }
    if (tok.type === 'op' && tok.val === '(') {
      consume()
      const val = parseExpr()
      if (!peek() || peek().val !== ')') return null
      consume()
      return val
    }
    if (tok.type === 'id') {
      consume()
      if (peek() && peek().type === 'op' && peek().val === '(') {
        consume()
        const fnArgs = []
        if (!peek() || peek().val !== ')') {
          while (true) {
            const a = parseExpr()
            if (a === null) return null
            fnArgs.push(a)
            if (peek() && peek().val === ',') consume()
            else break
          }
        }
        if (!peek() || peek().val !== ')') return null
        consume()
        const fn = tok.val
        if (fn === 'math.floor') return Math.floor(fnArgs[0])
        if (fn === 'math.ceil') return Math.ceil(fnArgs[0])
        if (fn === 'math.Round') {
          const dec = fnArgs[1] || 0
          const f = 10 ** dec
          return Math.round(fnArgs[0] * f) / f
        }
        if (fn === 'math.min') return Math.min(...fnArgs)
        if (fn === 'math.max') return Math.max(...fnArgs)
        return null
      }
      if (Object.prototype.hasOwnProperty.call(vars, tok.val)) {
        return vars[tok.val]
      }
      // 允许去掉 GM. / GAMEMODE. 前缀兜底
      const stripped = tok.val.replace(/^(?:GM|GAMEMODE)\./, '')
      if (Object.prototype.hasOwnProperty.call(vars, stripped)) {
        return vars[stripped]
      }
      return null
    }
    return null
  }

  const value = parseExpr()
  if (value === null || pos !== tokens.length || !Number.isFinite(value)) return null
  return value
}

function roundNum(v, decimals = 2) {
  if (v == null || !Number.isFinite(v)) return null
  const f = 10 ** decimals
  return Math.round(v * f) / f
}

// ============================================================================
// 2. 加载语言表与全局常量
// ============================================================================

function parseLanguageFile(filePath, counter) {
  const map = {}
  if (!fs.existsSync(filePath)) return map
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))

  const re = /\bLANGUAGE\.([A-Za-z0-9_]+)\s*=\s*/g
  let m
  while ((m = re.exec(clean)) !== null) {
    const key = m[1]
    let pos = m.index + m[0].length
    let val = ''
    let ok = false
    while (pos < clean.length) {
      const lit = readLuaStringLiteral(clean, pos)
      if (!lit) break
      val += lit.value
      ok = true
      pos = lit.end
      // 检查是否有 .. 拼接
      let k = pos
      while (k < clean.length && /\s/.test(clean[k])) k++
      if (clean[k] === '.' && clean[k + 1] === '.') {
        pos = k + 2
      } else {
        break
      }
    }
    if (ok) {
      map[key] = val
    }
  }

  return map
}

function loadGlobals(langZh, langEn, counter) {
  const filePath = path.join(GM_ROOT, 'gamemode/sh_globals.lua')
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))
  const vars = {}

  for (const line of clean.split('\n')) {
    const trimmed = line.trim()
    if (!trimmed) continue

    // 匹配 SPEED_* / DEFAULT_* / CARRY_* / GM.* = <数值或算术表达式>
    const m = trimmed.match(/^((?:GM\.)?[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$/)
    if (m) {
      const name = m[1]
      const rhs = m[2].trim()
      const num = evalLuaNumber(rhs, vars)
      if (num !== null) {
        vars[name] = num
        if (name.startsWith('GM.')) {
          vars[name.slice(3)] = num
          vars['GAMEMODE.' + name.slice(3)] = num
        }
      }
    }
  }

  // 解析 GM.AmmoNames["key"] = ...
  const ammoLabels = {}
  const reAmmo = /GM\.AmmoNames\s*\[\s*["']([^"']+)["']\s*\]\s*=\s*([^\n]+)/g
  let m
  while ((m = reAmmo.exec(clean)) !== null) {
    const key = m[1].toLowerCase()
    const label = resolveLuaStringExpr(m[2], langZh, langEn)
    if (label) ammoLabels[key] = label
  }

  // 补充常见部署/衍生弹药的中文兜底标签（源码中部分通过其他文件注册）
  const extraAmmoFallbacks = {
    turret_rocket: '火箭炮塔',
    turret_pulse: '冰冻炮塔',
    drone_hauler: '搬运无人机',
    pulse_cutter: '脉冲无人机',
    rollermine: '滚雷',
    none: '无',
    dummy: '无'
  }
  for (const [k, v] of Object.entries(extraAmmoFallbacks)) {
    if (!ammoLabels[k]) ammoLabels[k] = v
  }

  return { vars, ammoLabels }
}

function loadWeaponQualityModifiers(langZh, langEn, counter) {
  const filePath = path.join(GM_ROOT, 'gamemode/sh_weaponquality.lua')
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))
  const modifiers = {}

  const calls = extractCalls(clean, /\bGM:AddWeaponQualityModifier\s*\(/g)
  for (const c of calls) {
    const key = (c.args[0] || '').trim()
    const label = resolveLuaStringExpr(c.args[1], langZh, langEn)
    const displayRaw = (c.args[2] || '').trim() === 'true'
    if (key) {
      modifiers[key] = { key, label: label || key, displayRaw }
    }
  }

  return modifiers
}

/** SKILLMOD_* 中文标签表（对照 skillweb/registry_mods.lua 与 sv_registry.lua 核实） */
const SKILLMOD_LABELS = {
  SKILLMOD_HEALTH: '最大生命值',
  SKILLMOD_SPEED: '移动速度',
  SKILLMOD_WORTH: '初始 Worth 点数',
  SKILLMOD_FALLDAMAGE_THRESHOLD_MUL: '摔落安全高度阈值',
  SKILLMOD_FALLDAMAGE_RECOVERY_MUL: '摔落恢复速度',
  SKILLMOD_FALLDAMAGE_SLOWDOWN_MUL: '摔落减速幅度',
  SKILLMOD_FOODRECOVERY_MUL: '食物回复量',
  SKILLMOD_FOODEATTIME_MUL: '进食耗时',
  SKILLMOD_JUMPPOWER_MUL: '跳跃高度',
  SKILLMOD_RELOADSPEED_MUL: '装弹速度',
  SKILLMOD_DEPLOYSPEED_MUL: '切枪/部署速度',
  SKILLMOD_UNARMED_DAMAGE_MUL: '徒手伤害',
  SKILLMOD_UNARMED_SWING_DELAY_MUL: '徒手攻击间隔',
  SKILLMOD_MELEE_DAMAGE_MUL: '近战伤害',
  SKILLMOD_HAMMER_SWING_DELAY_MUL: '木工锤挥动间隔',
  SKILLMOD_CONTROLLABLE_SPEED_MUL: '遥控单位移速',
  SKILLMOD_CONTROLLABLE_HANDLING_MUL: '遥控单位操控性',
  SKILLMOD_CONTROLLABLE_HEALTH_MUL: '遥控单位生命值',
  SKILLMOD_MANHACK_DAMAGE_MUL: '猎头虫伤害',
  SKILLMOD_BARRICADE_PHASE_SPEED_MUL: '穿路障移速',
  SKILLMOD_MEDKIT_COOLDOWN_MUL: '医疗包冷却',
  SKILLMOD_MEDKIT_EFFECTIVENESS_MUL: '医疗包治疗效果',
  SKILLMOD_REPAIRRATE_MUL: '修理速度',
  SKILLMOD_TURRET_HEALTH_MUL: '炮塔生命值',
  SKILLMOD_TURRET_SCANSPEED_MUL: '炮塔扫描速度',
  SKILLMOD_TURRET_SCANANGLE_MUL: '炮塔扫描角度',
  SKILLMOD_BLOODARMOR: '血甲上限',
  SKILLMOD_MELEE_KNOCKBACK_MUL: '近战击退',
  SKILLMOD_SELF_DAMAGE_MUL: '自伤倍率',
  SKILLMOD_AIMSPREAD_MUL: '射击散布',
  SKILLMOD_POINTS: '初始积分',
  SKILLMOD_POINT_MULTIPLIER: '积分获取倍率',
  SKILLMOD_FALLDAMAGE_DAMAGE_MUL: '摔落伤害',
  SKILLMOD_MANHACK_HEALTH_MUL: '猎头虫生命值',
  SKILLMOD_DEPLOYABLE_HEALTH_MUL: '放置物生命值',
  SKILLMOD_DEPLOYABLE_PACKTIME_MUL: '放置物打包时间',
  SKILLMOD_DRONE_SPEED_MUL: '无人机速度',
  SKILLMOD_DRONE_CARRYMASS_MUL: '无人机载重',
  SKILLMOD_MEDGUN_FIRE_DELAY_MUL: '治疗枪射击间隔',
  SKILLMOD_RESUPPLY_DELAY_MUL: '补给箱冷却',
  SKILLMOD_FIELD_RANGE_MUL: '力场/领域范围',
  SKILLMOD_FIELD_DELAY_MUL: '力场/领域触发间隔',
  SKILLMOD_DRONE_GUN_RANGE_MUL: '无人机射程',
  SKILLMOD_HEALING_RECEIVED: '受治疗效果',
  SKILLMOD_RELOADSPEED_PISTOL_MUL: '手枪装弹速度',
  SKILLMOD_RELOADSPEED_SMG_MUL: '冲锋枪装弹速度',
  SKILLMOD_RELOADSPEED_ASSAULT_MUL: '突击步枪装弹速度',
  SKILLMOD_RELOADSPEED_SHELL_MUL: '霰弹枪装弹速度',
  SKILLMOD_RELOADSPEED_RIFLE_MUL: '步枪装弹速度',
  SKILLMOD_RELOADSPEED_XBOW_MUL: '弩装弹速度',
  SKILLMOD_RELOADSPEED_PULSE_MUL: '脉冲武器装弹速度',
  SKILLMOD_RELOADSPEED_EXP_MUL: '爆炸物装弹速度',
  SKILLMOD_MELEE_ATTACKER_DMG_REFLECT: '近战反伤（固定）',
  SKILLMOD_PULSE_WEAPON_SLOW_MUL: '脉冲减速效果',
  SKILLMOD_MELEE_DAMAGE_TAKEN_MUL: '受到近战伤害',
  SKILLMOD_POISON_DAMAGE_TAKEN_MUL: '受到毒素伤害',
  SKILLMOD_BLEED_DAMAGE_TAKEN_MUL: '受到流血伤害',
  SKILLMOD_MELEE_SWING_DELAY_MUL: '近战挥动间隔',
  SKILLMOD_MELEE_DAMAGE_TO_BLOODARMOR_MUL: '近战伤害转血甲',
  SKILLMOD_MELEE_MOVEMENTSPEED_ON_KILL: '近战击杀移速加成',
  SKILLMOD_MELEE_POWERATTACK_MUL: '近战蓄力重击伤害',
  SKILLMOD_KNOCKDOWN_RECOVERY_MUL: '倒地/击倒恢复',
  SKILLMOD_MELEE_RANGE_MUL: '近战攻击距离',
  SKILLMOD_SLOW_EFF_TAKEN_MUL: '受到减速幅度',
  SKILLMOD_EXP_DAMAGE_TAKEN_MUL: '受到爆炸伤害',
  SKILLMOD_FIRE_DAMAGE_TAKEN_MUL: '受到火焰伤害',
  SKILLMOD_PROP_CARRY_CAPACITY_MUL: '搬运重量上限',
  SKILLMOD_PROP_THROW_STRENGTH_MUL: '投掷物品力度',
  SKILLMOD_PHYSICS_DAMAGE_TAKEN_MUL: '受到物理伤害',
  SKILLMOD_VISION_ALTER_DURATION_MUL: '视野干扰时长',
  SKILLMOD_DIMVISION_EFF_MUL: '视野昏暗程度',
  SKILLMOD_PROP_CARRY_SLOW_MUL: '搬运物品减速',
  SKILLMOD_BLEED_SPEED_MUL: '流血伤害速率',
  SKILLMOD_MELEE_LEG_DAMAGE_ADD: '近战附加腿伤',
  SKILLMOD_SIGIL_TELEPORT_MUL: '印记传送耗时',
  SKILLMOD_MELEE_ATTACKER_DMG_REFLECT_PERCENT: '近战反伤触发率',
  SKILLMOD_POISON_SPEED_MUL: '毒素发作速率',
  SKILLMOD_PROJECTILE_DAMAGE_TAKEN_MUL: '受到投射物伤害',
  SKILLMOD_EXP_DAMAGE_RADIUS: '爆炸伤害半径',
  SKILLMOD_MEDGUN_RELOAD_SPEED_MUL: '治疗枪装弹速度',
  SKILLMOD_WEAPON_WEIGHT_SLOW_MUL: '武器负重减速',
  SKILLMOD_FRIGHT_DURATION_MUL: '恐惧持续时间',
  SKILLMOD_IRONSIGHT_EFF_MUL: '机瞄效果',
  SKILLMOD_BLOODARMOR_DMG_REDUCTION: '血甲减伤比例',
  SKILLMOD_BLOODARMOR_MUL: '血甲倍率',
  SKILLMOD_BLOODARMOR_GAIN_MUL: '血甲获取倍率',
  SKILLMOD_LOW_HEALTH_SLOW_MUL: '低血量减速',
  SKILLMOD_PROJ_SPEED: '投射物速度',
  SKILLMOD_SCRAP_START: '初始废料',
  SKILLMOD_ENDWAVE_POINTS: '波末奖励积分',
  SKILLMOD_ARSENAL_DISCOUNT: '军械库折扣',
  SKILLMOD_CLOUD_RADIUS: '毒云/治疗云半径',
  SKILLMOD_CLOUD_TIME: '云雾持续时间',
  SKILLMOD_PROJECTILE_DAMAGE_MUL: '投射物伤害',
  SKILLMOD_EXP_DAMAGE_MUL: '爆炸伤害',
  SKILLMOD_TURRET_RANGE_MUL: '炮塔索敌射程',
  SKILLMOD_AIM_SHAKE_MUL: '瞄准晃动',
  SKILLMOD_MEDDART_EFFECTIVENESS_MUL: '治疗镖效果'
}

// ============================================================================
// 3. 解析 sh_options.lua（商店价格、分类、前置技能、可部署物清单）
// ============================================================================

function parseOptions(langZh, langEn, counter) {
  const filePath = path.join(GM_ROOT, 'gamemode/sh_options.lua')
  const fileRel = relRepo(filePath)
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))

  // 解析饰品子分类中文名称
  const subCatLabels = {}
  const reSubCat = /\[\s*(ITEMSUBCAT_[A-Z0-9_]+)\s*\]\s*=\s*([^\n,}]+)/g
  let m
  while ((m = reSubCat.exec(clean)) !== null) {
    subCatLabels[m[1]] = resolveLuaStringExpr(m[2], langZh, langEn)
  }

  // 解析 GM:AddStartingItem / GM:AddPointShopItem
  const worthBySwep = new Map()
  const pointBySwep = new Map()
  const shopDeployables = []

  const itemCalls = extractCalls(clean, /\b(?:GM|GAMEMODE):(AddStartingItem|AddPointShopItem)\s*\(/g)
  for (let idx = 0; idx < itemCalls.length; idx++) {
    const c = itemCalls[idx]
    const kind = c.match[1]
    const signature = resolveLuaStringExpr(c.args[0], langZh, langEn)
    const category = (c.args[1] || '').trim()
    const price = evalLuaNumber(c.args[2])
    const swep = resolveLuaStringExpr(c.args[3], langZh, langEn)
    const name = c.args[4] ? resolveLuaStringExpr(c.args[4], langZh, langEn) : ''
    const desc = c.args[5] ? resolveLuaStringExpr(c.args[5], langZh, langEn) : ''

    if (!swep) continue

    const line = lineAt(clean, c.matchIndex)

    // 读取紧跟在调用后的链式属性 (.Countables = ... / .SubCategory = ... 等)
    // 以及 item = GM:Add... 之后到下一次调用前的 item.xxx = ...
    const nextStart = idx + 1 < itemCalls.length ? itemCalls[idx + 1].matchIndex : clean.length
    const lookBefore = clean.slice(Math.max(0, c.matchIndex - 20), c.matchIndex)
    const assignedToItem = /\bitem\s*=\s*$/.test(lookBefore)
    const afterImmediate = clean.slice(c.endIndex, Math.min(nextStart, c.endIndex + 400))

    let countables = null
    let subCategoryConst = null
    let skillRequirement = null
    let noClassicMode = false

    const applyPropBlock = (block) => {
      const mCount = block.match(/\.Countables\s*=\s*["']([^"']+)["']/)
      if (mCount) countables = mCount[1]
      const mSub = block.match(/\.SubCategory\s*=\s*(ITEMSUBCAT_[A-Z0-9_]+)/)
      if (mSub) subCategoryConst = mSub[1]
      const mSkill = block.match(/\.SkillRequirement\s*=\s*(SKILL_[A-Z0-9_]+)/)
      if (mSkill) skillRequirement = mSkill[1]
      if (/\.NoClassicMode\s*=\s*true\b/.test(block)) noClassicMode = true
    }

    // 1) 直接链式赋值: GM:Add...(..).SkillRequirement = ...
    const mChain = afterImmediate.match(/^\s*\.[A-Za-z0-9_]+\s*=\s*[^\n]+/)
    if (mChain) {
      applyPropBlock(mChain[0])
    }
    // 2) item = GM:Add... 后的 item.xxx 赋值块
    if (assignedToItem) {
      const blockUntilNextItem = clean.slice(c.endIndex, nextStart)
      // 截断到下一个 `item =` 或无关语句块
      const cut = blockUntilNextItem.search(/\bitem\s*=/)
      const scope = cut >= 0 ? blockUntilNextItem.slice(0, cut) : blockUntilNextItem
      applyPropBlock(scope)
    }

    const entry = {
      signature,
      category,
      price,
      swep,
      name,
      description: desc,
      countables,
      subCategory: subCategoryConst ? subCatLabels[subCategoryConst] || subCategoryConst : null,
      subCategoryConst,
      skillRequirement,
      noClassicMode,
      sourceFile: fileRel,
      sourceLine: line
    }

    if (kind === 'AddStartingItem') {
      worthBySwep.set(swep, entry)
    } else {
      pointBySwep.set(swep, entry)
    }

    if (category === 'ITEMCAT_DEPLOYABLES') {
      shopDeployables.push(entry)
    }
  }

  // 解析 GM:AddDeployableInfo(class, name, wepclass)
  const deployableInfos = []
  const depCalls = extractCalls(clean, /\bGM:AddDeployableInfo\s*\(/g)
  for (const c of depCalls) {
    const entityClass = resolveLuaStringExpr(c.args[0], langZh, langEn)
    const nameEn = resolveLuaStringExpr(c.args[1], langZh, langEn)
    const wepClass = resolveLuaStringExpr(c.args[2], langZh, langEn)
    if (entityClass) {
      deployableInfos.push({
        entityClass,
        nameEn,
        wepClass,
        sourceFile: fileRel,
        sourceLine: lineAt(clean, c.matchIndex)
      })
    }
  }

  return { worthBySwep, pointBySwep, deployableInfos, shopDeployables, subCatLabels, sourceFile: fileRel }
}

// ============================================================================
// 4. 解析 sh_inventory.lua（组件、分解、合成、饰品）
// ============================================================================

function parseInventory(langZh, langEn, shopData, repoMeta, counter) {
  const filePath = path.join(GM_ROOT, 'gamemode/inventory/shared/sh_inventory.lua')
  const fileRel = relRepo(filePath)
  const { repo, branch } = repoMeta
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))

  // 4.1 分解配方: GM:AddWeaponBreakdownRecipe("weapon", "result")
  const rawBreakdowns = []
  for (const c of extractCalls(clean, /\bGM:AddWeaponBreakdownRecipe\s*\(/g)) {
    const weaponId = resolveLuaStringExpr(c.args[0], langZh, langEn)
    const resultId = resolveLuaStringExpr(c.args[1], langZh, langEn)
    if (weaponId && resultId) {
      rawBreakdowns.push({
        weaponId,
        resultId,
        sourceFile: fileRel,
        sourceLine: lineAt(clean, c.matchIndex)
      })
    }
  }

  // 4.2 合成配方: GM.Assemblies["result"] = {"comp", "base"}
  const rawRecipes = []
  const recipeLineByResult = new Map()
  const reAsm = /GM\.Assemblies\s*\[\s*["']([^"']+)["']\s*\]\s*=\s*\{\s*["']([^"']+)["']\s*,\s*["']([^"']+)["']\s*\}/g
  let m
  while ((m = reAsm.exec(clean)) !== null) {
    const line = lineAt(clean, m.index)
    rawRecipes.push({
      resultId: m[1],
      componentId: m[2],
      baseId: m[3],
      sourceFile: fileRel,
      sourceLine: line
    })
    recipeLineByResult.set(m[1], line)
  }

  // 4.3 组件/库存物品元数据: GM:AddInventoryItemData(id, name, desc, ...)
  const components = new Map()
  for (const c of extractCalls(clean, /\bGM:AddInventoryItemData\s*\(/g)) {
    const id = resolveLuaStringExpr(c.args[0], langZh, langEn)
    const name = resolveLuaStringExpr(c.args[1], langZh, langEn)
    const nameEn = resolveLuaStringExpr(c.args[1], langEn, langEn)
    const description = resolveLuaStringExpr(c.args[2], langZh, langEn)
    if (id) {
      components.set(id, {
        id,
        name: name || id,
        nameEn: nameEn || id,
        description,
        sourceFile: fileRel,
        sourceLine: lineAt(clean, c.matchIndex)
      })
    }
  }

  // 4.4 饰品注册: GM:AddTrinket(name, swepaffix, pairedweapon, veles, weles, tier, description, status, stocks)
  const trinketCalls = extractCalls(clean, /\bGM:AddTrinket\s*\(/g)
  const trinkets = []

  // 提取局部变量赋值（如 description = ""..translate.Get(...)）按位置追踪
  const descAssignments = []
  const reLocalDesc = /\bdescription\s*=\s*([^\n]+)/g
  while ((m = reLocalDesc.exec(clean)) !== null) {
    descAssignments.push({
      index: m.index,
      value: resolveLuaStringExpr(m[1], langZh, langEn)
    })
  }

  for (let i = 0; i < trinketCalls.length; i++) {
    const c = trinketCalls[i]
    const locals = {}
    for (const da of descAssignments) {
      if (da.index < c.matchIndex) locals.description = da.value
    }

    const name = resolveLuaStringExpr(c.args[0], langZh, langEn, locals)
    const affix = resolveLuaStringExpr(c.args[1], langZh, langEn, locals)
    const pairedweapon = (c.args[2] || '').trim() === 'true'
    const tierRaw = evalLuaNumber(c.args[5])
    const description = resolveLuaStringExpr(c.args[6], langZh, langEn, locals)

    if (!affix) continue
    const id = 'trinket_' + affix
    const sourceLine = lineAt(clean, c.matchIndex)

    const modifiers = []
    let permitDismantle = false

    // 情况 A: 内联包裹 GM:AddSkillModifier(GM:AddTrinket(...), SKILLMOD_*, val)
    const beforeCall = clean.slice(Math.max(0, c.matchIndex - 40), c.matchIndex)
    if (/GM:AddSkillModifier\s*\(\s*$/.test(beforeCall)) {
      const outerOpenIdx = clean.lastIndexOf('(', c.matchIndex)
      const outerCloseIdx = findMatchingDelim(clean, outerOpenIdx, '(', ')')
      if (outerCloseIdx !== -1) {
        const afterInner = clean.slice(c.endIndex, outerCloseIdx)
        const extraArgs = splitTopLevelArgs(afterInner.replace(/^\s*,\s*/, ''))
        const modKey = (extraArgs[0] || '').trim()
        const modVal = evalLuaNumber(extraArgs[1])
        if (modKey && modVal !== null) {
          modifiers.push({
            key: modKey,
            label: SKILLMOD_LABELS[modKey] || modKey,
            value: roundNum(modVal, 4)
          })
        }
      }
    }

    // 情况 B: 后续到下一个 AddTrinket 之间的 GM:AddSkillModifier(trinket, ...) 与 PermitDismantle = true
    const nextStart = i + 1 < trinketCalls.length ? trinketCalls[i + 1].matchIndex : clean.length
    const between = clean.slice(c.endIndex, nextStart)
    for (const mc of extractCalls(between, /\bGM:AddSkillModifier\s*\(/g)) {
      const target = (mc.args[0] || '').trim()
      if (target === 'trinket') {
        const modKey = (mc.args[1] || '').trim()
        const modVal = evalLuaNumber(mc.args[2])
        if (modKey && modVal !== null) {
          modifiers.push({
            key: modKey,
            label: SKILLMOD_LABELS[modKey] || modKey,
            value: roundNum(modVal, 4)
          })
        }
      }
    }
    if (/\btrinketwep\.PermitDismantle\s*=\s*true\b/.test(between)) {
      permitDismantle = true
    }

    const worthEntry = shopData.worthBySwep.get(id)
    const pointEntry = shopData.pointBySwep.get(id)
    const subCategory = pointEntry?.subCategory || worthEntry?.subCategory || '其他'

    const sources = [makeSourceRef(repo, branch, '饰品定义', fileRel, sourceLine)]
    if (worthEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, 'Worth 商店', worthEntry.sourceFile, worthEntry.sourceLine))
    }
    if (pointEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, '积分商店', pointEntry.sourceFile, pointEntry.sourceLine))
    }
    if (recipeLineByResult.has(id)) {
      sources.push(makeSourceRef(repo, branch, '合成配方', fileRel, recipeLineByResult.get(id)))
    }

    trinkets.push({
      id,
      name: name || id,
      subCategory,
      tier: tierRaw ?? 1,
      worthPrice: worthEntry?.price ?? null,
      pointPrice: pointEntry?.price ?? null,
      activatable: pairedweapon,
      permitDismantle,
      description,
      modifiers,
      sourceFile: fileRel,
      sourceLine,
      sources: dedupeSources(sources)
    })
  }

  return { rawBreakdowns, rawRecipes, components, trinkets, sourceFile: fileRel }
}

// ============================================================================
// 5. 解析全部武器（entities/weapons/）并解析 SWEP.Base 继承链
// ============================================================================

const ABSTRACT_WEAPON_BASES = new Set([
  'swep_construction_kit',
  'weapon_map_base',
  'weapon_zs_base',
  'weapon_zs_basemelee',
  'weapon_zs_baseproj',
  'weapon_zs_baseshotgun',
  'weapon_zs_basethrown',
  'weapon_zs_basefood',
  'weapon_zs_basetrinket'
])

function extractSwepField(clean, propPattern) {
  // 匹配独立语句的 SWEP.<prop> = <expr>（排除分支回调里的 wept.*）
  const re = new RegExp(`(?:^|[;\\n])\\s*SWEP\\.${propPattern}\\s*=\\s*([^\\n;]+)`, 'g')
  let last = null
  let m
  while ((m = re.exec(clean)) !== null) {
    last = m[1].trim()
  }
  return last
}

function parseAllWeapons(langZh, langEn, globalVars, weaponModDefs, counter) {
  const wdir = path.join(GM_ROOT, 'entities/weapons')
  const entries = fs.readdirSync(wdir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
  const rawMap = new Map()

  for (const entry of entries) {
    let id, files, primarySourceFile
    if (entry.isDirectory()) {
      id = entry.name
      const dirFull = path.join(wdir, entry.name)
      const candidates = ['shared.lua', 'cl_init.lua', 'init.lua']
      files = candidates.map((f) => path.join(dirFull, f)).filter((fp) => fs.existsSync(fp))
      if (!files.length) continue
      primarySourceFile = relRepo(files[0])
    } else if (entry.name.endsWith('.lua')) {
      id = entry.name.slice(0, -4)
      files = [path.join(wdir, entry.name)]
      primarySourceFile = relRepo(files[0])
    } else {
      continue
    }

    counter.count += files.length
    const cleanParts = files.map((fp) => stripLuaComments(fs.readFileSync(fp, 'utf8')))
    const clean = cleanParts.join('\n')

    // 定位主定义文件的精准行号（优先 SWEP.PrintName，其次 SWEP.Base，否则第 1 行）
    const primaryClean = cleanParts[0]
    let sourceLine = 1
    const mNameLine = primaryClean.match(/(?:^|[;\n])[ \t]*SWEP\.PrintName\s*=/)
    const mBaseLine = primaryClean.match(/(?:^|[;\n])[ \t]*SWEP\.Base\s*=/)
    if (mNameLine) {
      sourceLine = lineAt(primaryClean, mNameLine.index + mNameLine[0].indexOf('SWEP.'))
    } else if (mBaseLine) {
      sourceLine = lineAt(primaryClean, mBaseLine.index + mBaseLine[0].indexOf('SWEP.'))
    }
    const extraFiles = files.slice(1).map((fp) => relRepo(fp))

    const localVars = { ...globalVars }

    const baseExpr = extractSwepField(clean, 'Base')
    let base = baseExpr ? resolveLuaStringExpr(baseExpr, langZh, langEn) : null
    if (!base) {
      const mDefBase = clean.match(/\bDEFINE_BASECLASS\s*\(\s*["']([^"']+)["']\s*\)/)
      if (mDefBase) base = mDefBase[1]
    }

    const printNameExpr = extractSwepField(clean, 'PrintName')
    const descExpr = extractSwepField(clean, 'Description')
    const normalizeQuote = (s) => (s ? s.replace(/^''+/, "'") : s)
    const name = printNameExpr ? normalizeQuote(resolveLuaStringExpr(printNameExpr, langZh, langEn)) : null
    const nameEn = printNameExpr ? normalizeQuote(resolveLuaStringExpr(printNameExpr, langEn, langEn)) : null
    const description = descExpr ? resolveLuaStringExpr(descExpr, langZh, langEn) : null

    const tier = evalLuaNumber(extractSwepField(clean, 'Tier'), localVars)
    const primaryDamage = evalLuaNumber(extractSwepField(clean, 'Primary\\.Damage'), localVars)
    if (primaryDamage !== null) localVars['SWEP.Primary.Damage'] = primaryDamage

    const primaryNumShots = evalLuaNumber(extractSwepField(clean, 'Primary\\.NumShots'), localVars)
    const primaryDelay = evalLuaNumber(extractSwepField(clean, 'Primary\\.Delay'), localVars)
    const primaryClipSize = evalLuaNumber(extractSwepField(clean, 'Primary\\.ClipSize'), localVars)
    const primaryBurstShots = evalLuaNumber(extractSwepField(clean, 'Primary\\.BurstShots'), localVars)

    const ammoExpr = extractSwepField(clean, 'Primary\\.Ammo')
    const ammo = ammoExpr ? resolveLuaStringExpr(ammoExpr, langZh, langEn) : null

    const autoExpr = extractSwepField(clean, 'Primary\\.Automatic')
    const automatic = autoExpr === 'true' ? true : autoExpr === 'false' ? false : null

    const coneMin = evalLuaNumber(extractSwepField(clean, 'ConeMin'), localVars)
    const coneMax = evalLuaNumber(extractSwepField(clean, 'ConeMax'), localVars)

    const meleeDamage = evalLuaNumber(extractSwepField(clean, 'MeleeDamage'), localVars)
    const pounceDamage = evalLuaNumber(extractSwepField(clean, 'PounceDamage'), localVars)
    const meleeDelay = evalLuaNumber(extractSwepField(clean, 'MeleeDelay'), localVars)
    const meleeRange = evalLuaNumber(extractSwepField(clean, 'MeleeRange'), localVars)
    const meleeReach = evalLuaNumber(extractSwepField(clean, 'MeleeReach'), localVars)
    const meleeSize = evalLuaNumber(extractSwepField(clean, 'MeleeSize'), localVars)
    const meleeKnockback = evalLuaNumber(extractSwepField(clean, 'MeleeKnockBack'), localVars)

    const walkSpeed = evalLuaNumber(extractSwepField(clean, 'WalkSpeed'), localVars)
    const maxStock = evalLuaNumber(extractSwepField(clean, 'MaxStock'), localVars)

    const allowQExpr = extractSwepField(clean, 'AllowQualityWeapons')
    const allowQuality = allowQExpr === 'true' ? true : allowQExpr === 'false' ? false : null

    const isMeleeExpr = extractSwepField(clean, 'IsMelee')
    const isMelee = isMeleeExpr === 'true' ? true : isMeleeExpr === 'false' ? false : null

    const zombieOnlyExpr = extractSwepField(clean, 'ZombieOnly')
    const isZombieExpr = extractSwepField(clean, 'IsZombie')
    const zombieOnly = zombieOnlyExpr === 'true' || isZombieExpr === 'true'
    const attackFromClass = extractSwepField(clean, 'AttackFromClass') === 'true'

    const weaponTypeExpr = extractSwepField(clean, 'WeaponType')
    const weaponType = weaponTypeExpr ? resolveLuaStringExpr(weaponTypeExpr, langZh, langEn) : null
    const slotGroup = extractSwepField(clean, 'SlotGroup')
    const deployClassExpr = extractSwepField(clean, 'DeployClass')
    const deployClass = deployClassExpr ? resolveLuaStringExpr(deployClassExpr, langZh, langEn) : null

    const turretAmmoTypeExpr = extractSwepField(clean, 'TurretAmmoType')
    const turretAmmoType = turretAmmoTypeExpr ? resolveLuaStringExpr(turretAmmoTypeExpr, langZh, langEn) : null
    const turretSpread = evalLuaNumber(extractSwepField(clean, 'TurretSpread'), localVars)
    const heal = evalLuaNumber(extractSwepField(clean, 'Heal'), localVars)
    const repair = evalLuaNumber(extractSwepField(clean, 'Repair'), localVars)
    const headshotMulti = evalLuaNumber(extractSwepField(clean, 'HeadshotMulti'), localVars)
    const pierces = evalLuaNumber(extractSwepField(clean, 'Pierces'), localVars)
    const requiredClip = evalLuaNumber(extractSwepField(clean, 'RequiredClip'), localVars)

    // 强化词条：AttachWeaponModifier / SetPrimaryWeaponModifier
    const modifiers = []
    for (const mc of extractCalls(clean, /\b(?:GM|GAMEMODE):SetPrimaryWeaponModifier\s*\(/g)) {
      const modKey = (mc.args[1] || '').trim()
      const val = evalLuaNumber(mc.args[2], localVars)
      if (modKey && val !== null) {
        modifiers.push({
          key: modKey,
          label: weaponModDefs[modKey]?.label || modKey,
          value: roundNum(val, 4),
          minQuality: 1
        })
      }
    }
    for (const mc of extractCalls(clean, /\b(?:GM|GAMEMODE):AttachWeaponModifier\s*\(/g)) {
      const modKey = (mc.args[1] || '').trim()
      const val = evalLuaNumber(mc.args[2], localVars)
      const minQ = evalLuaNumber(mc.args[3], localVars) ?? 2
      if (modKey && val !== null) {
        modifiers.push({
          key: modKey,
          label: weaponModDefs[modKey]?.label || modKey,
          value: roundNum(val, 4),
          minQuality: minQ
        })
      }
    }

    // 重组分支：AddNewRemantleBranch(SWEP, index, name, desc, callback)
    const remantleBranches = []
    const branchCalls = extractCalls(clean, /\b(?:GM|GAMEMODE):AddNewRemantleBranch\s*\(/g)
    for (let bi = 0; bi < branchCalls.length; bi++) {
      const bc = branchCalls[bi]
      const index = evalLuaNumber(bc.args[1], localVars)
      const bName = resolveLuaStringExpr(bc.args[2], langZh, langEn)
      const bDesc = resolveLuaStringExpr(bc.args[3], langZh, langEn)
      if (index === null) continue

      // 检查后面是否紧跟 branch.NewNames = { ... }
      const nextPos = bi + 1 < branchCalls.length ? branchCalls[bi + 1].matchIndex : clean.length
      const afterBranch = clean.slice(bc.endIndex, Math.min(nextPos, bc.endIndex + 600))
      const newNames = []
      const mNewNames = afterBranch.match(/\bbranch\.NewNames\s*=\s*\{/)
      if (mNewNames) {
        const braceOpen = mNewNames.index + mNewNames[0].length - 1
        const braceClose = findMatchingDelim(afterBranch, braceOpen, '{', '}')
        if (braceClose !== -1) {
          const items = splitTopLevelArgs(afterBranch.slice(braceOpen + 1, braceClose))
          for (const it of items) {
            const resolved = resolveLuaStringExpr(it, langZh, langEn)
            if (resolved) newNames.push(resolved)
          }
        }
      }

      remantleBranches.push({
        index,
        name: bName || `分支 ${index}`,
        description: bDesc || '',
        modeChange: null,
        summary: null,
        statChanges: [],
        newNames
      })
    }

    // 自动探测的客观特殊机制标签
    const specialFeatures = []
    if (primaryBurstShots && primaryBurstShots > 1) {
      specialFeatures.push(`${primaryBurstShots} 连发点射`)
    }
    if (pierces && pierces > 1) {
      specialFeatures.push(`子弹穿透 ${pierces} 名目标`)
    }
    if (headshotMulti && headshotMulti !== 2) {
      specialFeatures.push(`爆头倍率 ×${headshotMulti}`)
    }
    if (requiredClip && requiredClip > 1) {
      specialFeatures.push(`单次开火消耗 ${requiredClip} 发弹药`)
    }

    rawMap.set(id, {
      id,
      base,
      name,
      nameEn,
      description,
      tier,
      primaryDamage,
      primaryNumShots,
      primaryDelay,
      primaryClipSize,
      primaryBurstShots,
      ammo,
      automatic,
      coneMin,
      coneMax,
      meleeDamage,
      pounceDamage,
      meleeDelay,
      meleeRange,
      meleeReach,
      meleeSize,
      meleeKnockback,
      walkSpeed,
      maxStock,
      allowQuality,
      isMelee,
      zombieOnly,
      attackFromClass,
      weaponType,
      slotGroup,
      deployClass,
      turretAmmoType,
      turretSpread,
      heal,
      repair,
      modifiers,
      remantleBranches,
      specialFeatures,
      sourceFile: primarySourceFile,
      sourceLine,
      extraFiles
    })
  }

  // 解析 SWEP.Base 继承链
  const resolvedMap = new Map()
  const resolveOne = (id, visited = new Set()) => {
    if (resolvedMap.has(id)) return resolvedMap.get(id)
    const raw = rawMap.get(id)
    if (!raw) return null
    if (visited.has(id)) return { ...raw, baseChain: [] }
    visited.add(id)

    const parent = raw.base ? resolveOne(raw.base, visited) : null
    const baseChain = raw.base ? [raw.base, ...(parent?.baseChain || [])] : []

    const pick = (k) => (raw[k] !== null && raw[k] !== undefined ? raw[k] : parent ? parent[k] : null)

    const merged = {
      id: raw.id,
      base: raw.base,
      baseChain,
      name: raw.name || parent?.name || null,
      nameEn: raw.nameEn || parent?.nameEn || null,
      description: raw.description ?? parent?.description ?? '',
      tier: pick('tier'),
      primaryDamage: pick('primaryDamage'),
      primaryNumShots: pick('primaryNumShots'),
      primaryDelay: pick('primaryDelay'),
      primaryClipSize: pick('primaryClipSize'),
      primaryBurstShots: pick('primaryBurstShots'),
      ammo: pick('ammo'),
      automatic: pick('automatic'),
      coneMin: pick('coneMin'),
      coneMax: pick('coneMax'),
      meleeDamage: pick('meleeDamage'),
      pounceDamage: pick('pounceDamage'),
      meleeDelay: pick('meleeDelay'),
      meleeRange: pick('meleeRange'),
      meleeReach: pick('meleeReach'),
      meleeSize: pick('meleeSize'),
      meleeKnockback: pick('meleeKnockback'),
      walkSpeed: pick('walkSpeed'),
      maxStock: pick('maxStock'),
      allowQuality: pick('allowQuality') ?? false,
      isMelee: pick('isMelee') ?? false,
      zombieOnly: raw.zombieOnly || Boolean(parent?.zombieOnly),
      attackFromClass: raw.attackFromClass || Boolean(parent?.attackFromClass),
      weaponType: raw.weaponType || parent?.weaponType || null,
      slotGroup: raw.slotGroup || parent?.slotGroup || null,
      deployClass: raw.deployClass || parent?.deployClass || null,
      turretAmmoType: raw.turretAmmoType || parent?.turretAmmoType || null,
      turretSpread: pick('turretSpread'),
      heal: pick('heal'),
      repair: pick('repair'),
      modifiers: raw.modifiers.length ? raw.modifiers : (parent?.modifiers || []),
      remantleBranches: raw.remantleBranches.length ? raw.remantleBranches : [],
      specialFeatures: [...raw.specialFeatures],
      sourceFile: raw.sourceFile,
      sourceLine: raw.sourceLine,
      extraFiles: raw.extraFiles || []
    }

    resolvedMap.set(id, merged)
    return merged
  }

  for (const id of rawMap.keys()) {
    resolveOne(id)
  }

  return resolvedMap
}

// ============================================================================
// 6. 解析僵尸职业（gamemode/zombieclasses/），支持 CLASS.Base 继承链
// ============================================================================

const ZOMBIE_NON_INHERITED = new Set([
  'betterVersion',
  'infliction',
  'hidden',
  'unlocked',
  'disabled',
  'order',
  'isDefault'
])

function extractClassField(clean, propPattern) {
  const re = new RegExp(`(?:^|[;\\n])\\s*CLASS\\.${propPattern}\\s*=\\s*([^\\n;]+)`, 'g')
  let last = null
  let m
  while ((m = re.exec(clean)) !== null) {
    last = m[1].trim()
  }
  return last
}

function parseClassAttackTable(clean, vars) {
  const m = clean.match(/\bCLASS\.Attack\s*=\s*\{/)
  if (!m) return null
  const openIdx = m.index + m[0].length - 1
  const closeIdx = findMatchingDelim(clean, openIdx, '{', '}')
  if (closeIdx === -1) return null
  const body = clean.slice(openIdx + 1, closeIdx)

  const readField = (key) => {
    const rm = body.match(new RegExp(`\\b${key}\\s*=\\s*([^,\\n}]+)`))
    return rm ? evalLuaNumber(rm[1], vars) : null
  }

  return {
    damage: readField('damage'),
    delay: readField('delay'),
    reach: readField('reach') ?? readField('range')
  }
}

function parseZombies(langZh, langEn, globalVars, allWeaponsMap, repoMeta, counter) {
  const { repo, branch } = repoMeta
  const zdir = path.join(GM_ROOT, 'gamemode/zombieclasses')
  const entries = fs.readdirSync(zdir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
  const rawById = new Map()
  const numWaves = globalVars.NumberOfWaves || 6

  for (const entry of entries) {
    if (entry.name === 'AGENTS.md') continue
    let id, files, sourceFile
    if (entry.isDirectory()) {
      id = entry.name
      const dirFull = path.join(zdir, entry.name)
      files = ['shared.lua', 'server.lua', 'client.lua']
        .map((f) => path.join(dirFull, f))
        .filter((fp) => fs.existsSync(fp))
      if (!files.length) continue
      sourceFile = relRepo(files[0])
    } else if (entry.name.endsWith('.lua')) {
      id = entry.name.slice(0, -4)
      files = [path.join(zdir, entry.name)]
      sourceFile = relRepo(files[0])
    } else {
      continue
    }

    counter.count += files.length
    const cleanParts = files.map((fp) => stripLuaComments(fs.readFileSync(fp, 'utf8')))
    const clean = cleanParts.join('\n')

    const primaryClean = cleanParts[0]
    let sourceLine = 1
    const mNameLine = primaryClean.match(/(?:^|[;\n])[ \t]*CLASS\.Name\s*=/)
    if (mNameLine) {
      sourceLine = lineAt(primaryClean, mNameLine.index + mNameLine[0].indexOf('CLASS.'))
    }
    const extraFiles = files.slice(1).map((fp) => relRepo(fp))

    const baseExpr = extractClassField(clean, 'Base')
    const baseClass = baseExpr ? resolveLuaStringExpr(baseExpr, langZh, langEn) : null

    const rawName = resolveLuaStringExpr(extractClassField(clean, 'Name'), langZh, langEn) || null
    const transNameKey = resolveLuaStringExpr(extractClassField(clean, 'TranslationName'), langZh, langEn) || null
    const descKey = resolveLuaStringExpr(extractClassField(clean, 'Description'), langZh, langEn) || null
    const helpKey = resolveLuaStringExpr(extractClassField(clean, 'Help'), langZh, langEn) || null
    const betterVersion = resolveLuaStringExpr(extractClassField(clean, 'BetterVersion'), langZh, langEn) || null
    const swep = resolveLuaStringExpr(extractClassField(clean, 'SWEP'), langZh, langEn) || null

    const health = evalLuaNumber(extractClassField(clean, 'Health'), globalVars)
    const speed = evalLuaNumber(extractClassField(clean, 'Speed'), globalVars)
    const knockbackScale = evalLuaNumber(extractClassField(clean, 'KnockbackScale'), globalVars)
    const fearPerInstance = evalLuaNumber(extractClassField(clean, 'FearPerInstance'), globalVars)
    const infliction = evalLuaNumber(extractClassField(clean, 'Infliction'), globalVars)
    const order = evalLuaNumber(extractClassField(clean, 'Order'), globalVars)

    const waveExpr = extractClassField(clean, 'Wave')
    const pointsExpr = extractClassField(clean, 'Points')

    const readBool = (field) => {
      const v = extractClassField(clean, field)
      if (v === 'true') return true
      if (v === 'false') return false
      return null
    }

    const attack = parseClassAttackTable(clean, globalVars)

    rawById.set(id, {
      id,
      baseClass,
      rawName,
      transNameKey,
      descKey,
      helpKey,
      betterVersion,
      swep,
      health,
      speed,
      pointsExpr,
      waveExpr,
      knockbackScale,
      fearPerInstance,
      infliction,
      order,
      boss: readBool('Boss'),
      miniBoss: readBool('MiniBoss'),
      superBoss: readBool('SuperBoss'),
      hidden: readBool('Hidden'),
      unlocked: readBool('Unlocked'),
      disabled: readBool('Disabled'),
      isDefault: readBool('IsDefault'),
      revives: readBool('Revives'),
      canFeignDeath: readBool('CanFeignDeath'),
      canTaunt: readBool('CanTaunt'),
      noFallDamage: readBool('NoFallDamage'),
      noHead: readBool('NoHead'),
      skeletal: readBool('Skeletal'),
      isHeadcrab: readBool('IsHeadcrab'),
      isTorso: readBool('IsTorso'),
      resistFrost: readBool('ResistFrost') || (evalLuaNumber(extractClassField(clean, 'FreezeResistance'), globalVars) ?? 0) > 0,
      noGibs: readBool('NoGibs'),
      hasIronArmorSkill: /\bCLASS\.IronArmorSkill\s*=/.test(clean),
      attack,
      sourceFile,
      sourceLine,
      extraFiles
    })
  }

  // 解析继承链（严格遵循 sh_zombieclasses.lua 中 table.Inherit 与不继承字段清单）
  const resolvedById = new Map()
  const resolveZombie = (id, visited = new Set()) => {
    if (resolvedById.has(id)) return resolvedById.get(id)
    const raw = rawById.get(id)
    if (!raw) return null
    if (visited.has(id)) return raw
    visited.add(id)

    const parent = raw.baseClass ? resolveZombie(raw.baseClass, visited) : null
    const merged = { ...raw }
    if (parent) {
      for (const [k, v] of Object.entries(parent)) {
        if (k === 'id' || k === 'baseClass' || k === 'sourceFile' || k === 'sourceLine' || k === 'extraFiles') continue
        if (ZOMBIE_NON_INHERITED.has(k)) continue
        if (merged[k] === null || merged[k] === undefined) {
          merged[k] = v
        }
      }
      // 合并 CLASS.Attack 子字段
      if (parent.attack && raw.attack) {
        merged.attack = {
          damage: raw.attack.damage ?? parent.attack.damage ?? null,
          delay: raw.attack.delay ?? parent.attack.delay ?? null,
          reach: raw.attack.reach ?? parent.attack.reach ?? null
        }
      }
    }
    resolvedById.set(id, merged)
    return merged
  }

  for (const id of rawById.keys()) resolveZombie(id)

  // 建立 CLASS.Name -> 本地化名映射（用于翻译 betterVersion）
  const nameToZh = new Map()
  for (const z of resolvedById.values()) {
    const key = z.transNameKey || z.rawName || z.id
    const zh = langZh[key] ?? langEn[key] ?? z.rawName ?? z.id
    if (z.rawName) nameToZh.set(z.rawName, zh)
  }

  const zombies = []
  const zombieClassSweps = new Set()

  for (const z of resolvedById.values()) {
    if (z.swep) zombieClassSweps.add(z.swep)

    const transKey = z.transNameKey || z.rawName || z.id
    const name = langZh[transKey] ?? langEn[transKey] ?? z.rawName ?? z.id
    const nameEn = langEn[transKey] ?? z.rawName ?? z.id

    // 分类判定优先级：superboss > boss > miniboss > hidden > normal
    let category = 'normal'
    if (z.superBoss) category = 'superboss'
    else if (z.boss) category = 'boss'
    else if (z.miniBoss) category = 'miniboss'
    else if (z.hidden) category = 'hidden'

    // 波次换算（按默认 6 波制 math.floor(wave * 6)）
    const waveRaw = z.waveExpr ? z.waveExpr.trim() : null
    const waveRatio = waveRaw ? evalLuaNumber(waveRaw, globalVars) : null
    const waveUnlock = waveRatio !== null ? Math.floor(waveRatio * numWaves + 1e-9) : null
    const unlockedByDefault = Boolean(z.unlocked || waveUnlock === 0)

    let waveLabel = '未定'
    if (category === 'superboss') waveLabel = '超级BOSS波次'
    else if (category === 'boss') waveLabel = 'BOSS波次'
    else if (category === 'miniboss') waveLabel = '僵尸商店（迷你BOSS）'
    else if (category === 'hidden') waveLabel = '隐藏/特殊'
    else if (unlockedByDefault) waveLabel = '第 1 波（初始解锁）'
    else if (waveUnlock !== null && waveUnlock > 0) waveLabel = `第 ${waveUnlock} 波`

    // 积分求值（支持 CLASS.Health / GM.*PointRatio）
    const pointVars = {
      ...globalVars,
      'CLASS.Health': z.health ?? 0,
      Health: z.health ?? 0
    }
    const pointsVal = z.pointsExpr ? evalLuaNumber(z.pointsExpr, pointVars) : null
    const points = pointsVal !== null ? roundNum(pointsVal, 2) : 0

    // 攻击属性：仅当绑定武器声明 SWEP.AttackFromClass = true（或无绑定武器）时采用 CLASS.Attack，避免子类未启用时错用基类 CLASS.Attack
    const boundWep = z.swep ? allWeaponsMap.get(z.swep) : null
    const useClassAttack = Boolean(boundWep?.attackFromClass || (!boundWep && z.attack))
    const attackDamage =
      (useClassAttack ? z.attack?.damage : null) ??
      boundWep?.meleeDamage ??
      boundWep?.pounceDamage ??
      boundWep?.primaryDamage ??
      null
    const attackDelay =
      (useClassAttack ? z.attack?.delay : null) ??
      boundWep?.primaryDelay ??
      boundWep?.meleeDelay ??
      null
    const attackRange =
      (useClassAttack ? z.attack?.reach : null) ??
      boundWep?.meleeReach ??
      boundWep?.meleeRange ??
      null

    // 特性列表
    const traits = []
    if (z.isDefault) traits.push('默认职业')
    if (z.revives) traits.push('可复活分裂')
    if (z.canFeignDeath) traits.push('可装死')
    if (z.canTaunt) traits.push('可嘲讽')
    if (z.noFallDamage) traits.push('免疫摔伤')
    if (z.noHead) traits.push('无爆头判定')
    if (z.knockbackScale === 0) traits.push('免疫击退')
    if (z.skeletal) traits.push('骨骼减伤')
    if (z.isHeadcrab) traits.push('猎头蟹')
    if (z.isTorso) traits.push('躯干形态')
    if (z.resistFrost) traits.push('抗冰冻')
    if (z.noGibs) traits.push('无碎尸')
    if (z.hasIronArmorSkill) traits.push('蜂窝护盾技能')
    if (z.disabled) traits.push('已禁用')

    const description = z.descKey ? (langZh[z.descKey] ?? langEn[z.descKey] ?? '') : ''
    const help = z.helpKey ? (langZh[z.helpKey] ?? langEn[z.helpKey] ?? '') : ''
    const betterVersionName = z.betterVersion ? (nameToZh.get(z.betterVersion) || z.betterVersion) : null

    const sources = [makeSourceRef(repo, branch, '职业定义', z.sourceFile, z.sourceLine)]
    for (const ef of z.extraFiles || []) {
      const label = ef.endsWith('/server.lua') ? '服务端脚本' : ef.endsWith('/client.lua') ? '客户端脚本' : '关联脚本'
      sources.push(makeSourceRef(repo, branch, label, ef, null))
    }
    if (boundWep?.sourceFile) {
      sources.push(makeSourceRef(repo, branch, '绑定武器', boundWep.sourceFile, boundWep.sourceLine || 1))
    }

    zombies.push({
      id: z.id,
      name,
      nameEn,
      category,
      waveRaw,
      waveUnlock,
      waveLabel,
      unlockedByDefault,
      infliction: z.infliction ?? null,
      health: z.health ?? null,
      speed: z.speed ?? null,
      points,
      knockbackScale: z.knockbackScale ?? 1,
      fearPerInstance: z.fearPerInstance ?? 0,
      swep: z.swep || null,
      attackDamage: roundNum(attackDamage, 2),
      attackDelay: roundNum(attackDelay, 3),
      attackRange: roundNum(attackRange, 2),
      betterVersion: betterVersionName,
      baseClass: z.baseClass || null,
      traits,
      description,
      help,
      sourceFile: z.sourceFile,
      sourceLine: z.sourceLine,
      sources: dedupeSources(sources)
    })
  }

  const catRank = { normal: 1, miniboss: 2, boss: 3, superboss: 4, hidden: 5 }
  zombies.sort(
    (a, b) =>
      catRank[a.category] - catRank[b.category] ||
      (a.waveUnlock ?? 99) - (b.waveUnlock ?? 99) ||
      a.id.localeCompare(b.id)
  )

  return { zombies, zombieClassSweps }
}

// ============================================================================
// 7. 解析可部署物（AddDeployableInfo + ITEMCAT_DEPLOYABLES + entities/entities/prop_*）
// ============================================================================

function extractEntField(clean, propPattern) {
  const re = new RegExp(`(?:^|[;\\n])\\s*ENT\\.${propPattern}\\s*=\\s*([^\\n;]+)`, 'g')
  let last = null
  let m
  while ((m = re.exec(clean)) !== null) {
    last = m[1].trim()
  }
  return last
}

function parseDeployableEntities(langZh, langEn, globalVars, counter) {
  const edir = path.join(GM_ROOT, 'entities/entities')
  const entries = fs.readdirSync(edir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
  const rawEnts = new Map()

  for (const entry of entries) {
    if (!entry.name.startsWith('prop_')) continue
    let id, files
    if (entry.isDirectory()) {
      id = entry.name
      const dirFull = path.join(edir, entry.name)
      files = ['shared.lua', 'init.lua']
        .map((f) => path.join(dirFull, f))
        .filter((fp) => fs.existsSync(fp))
      if (!files.length) continue
    } else if (entry.name.endsWith('.lua')) {
      id = entry.name.slice(0, -4)
      files = [path.join(edir, entry.name)]
    } else {
      continue
    }

    counter.count += files.length
    const cleanParts = files.map((fp) => stripLuaComments(fs.readFileSync(fp, 'utf8')))
    const clean = cleanParts.join('\n')
    const primaryClean = cleanParts[0]
    let sourceLine = 1
    const mEntLine = primaryClean.match(/(?:^|[;\n])[ \t]*ENT\.(?:MaxHealth|Damage|Type|Base|SWEP)\s*=/)
    if (mEntLine) {
      sourceLine = lineAt(primaryClean, mEntLine.index + mEntLine[0].indexOf('ENT.'))
    }

    const base = resolveLuaStringExpr(extractEntField(clean, 'Base'), langZh, langEn) || null
    const swep = resolveLuaStringExpr(extractEntField(clean, 'SWEP'), langZh, langEn) || null
    const ammoType = resolveLuaStringExpr(extractEntField(clean, 'AmmoType'), langZh, langEn) || null

    // MaxHealth：优先 ENT.MaxHealth / ENT.ObjHealth，其次 self:SetMaxObjectHealth(<数值>)
    let maxHealth =
      evalLuaNumber(extractEntField(clean, 'MaxHealth'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'ObjHealth'), globalVars)
    if (maxHealth === null) {
      const mHp = clean.match(/self:SetMaxObjectHealth\s*\(\s*([0-9.+\-*/\s]+)\s*\)/)
      if (mHp) maxHealth = evalLuaNumber(mHp[1], globalVars)
    }

    let damage =
      evalLuaNumber(extractEntField(clean, 'Damage'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'HitDamage'), globalVars)
    if (damage === null) {
      const mProj = clean.match(/\.ProjDamage\s*=\s*([0-9.]+)/)
      if (mProj) damage = evalLuaNumber(mProj[1], globalVars)
    }
    if (damage === null) {
      // prop_drone FireBulletsLua(src, dir, 5, 1, 16.5, ...)
      const mBullet = clean.match(/self:FireBulletsLua\s*\([^,]+,[^,]+,\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)/)
      if (mBullet) damage = evalLuaNumber(mBullet[3], globalVars)
    }

    let fireDelay =
      evalLuaNumber(extractEntField(clean, 'FireDelay'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'MedicDelay'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'HitCooldown'), globalVars)
    if (fireDelay === null) {
      const mZap = clean.match(/self:SetNextZap\s*\(\s*CurTime\(\)\s*\+\s*([0-9.]+)/)
      if (mZap) fireDelay = evalLuaNumber(mZap[1], globalVars)
    }
    if (fireDelay === null) {
      const mRep = clean.match(/local\s+nextTime\s*=\s*now\s*\+\s*([0-9.]+)/)
      if (mRep) fireDelay = evalLuaNumber(mRep[1], globalVars)
    }
    if (fireDelay === null) {
      const mFire = clean.match(/self:SetNextFire\s*\(\s*CurTime\(\)\s*\+\s*([0-9.]+)\s*\)/)
      if (mFire) fireDelay = evalLuaNumber(mFire[1], globalVars)
    }

    let range =
      evalLuaNumber(extractEntField(clean, 'SearchDistance'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'MaxDistance'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'GunRange'), globalVars) ??
      evalLuaNumber(extractEntField(clean, 'BeamRange'), globalVars)
    if (range === null) {
      const mSphere = clean.match(/ents\.FindInSphere\s*\(\s*pos\s*,\s*([0-9.]+)/)
      if (mSphere) range = evalLuaNumber(mSphere[1], globalVars)
    }

    let spread = evalLuaNumber(extractEntField(clean, 'Spread'), globalVars)
    if (spread === null) {
      const mBullet = clean.match(/self:FireBulletsLua\s*\([^,]+,[^,]+,\s*([0-9.]+)\s*,/)
      if (mBullet) spread = evalLuaNumber(mBullet[1], globalVars)
    }

    const healValue = evalLuaNumber(extractEntField(clean, 'HealValue'), globalVars)
    const maxAmmo = evalLuaNumber(extractEntField(clean, 'MaxAmmo'), globalVars)
    const packUpTime = evalLuaNumber(extractEntField(clean, 'PackUpTime'), globalVars)

    const readBool = (k) => {
      const v = extractEntField(clean, k)
      if (v === 'true') return true
      if (v === 'false') return false
      return null
    }

    const isFreezeOnlyBeam = /\bApplyFreeze\s*\(/.test(clean) && !/\bFireBulletsLua\s*\(/.test(clean) && !/\bTakeDamage/.test(clean)

    rawEnts.set(id, {
      id,
      base,
      swep,
      ammoType,
      maxHealth,
      damage,
      isFreezeOnlyBeam,
      fireDelay,
      range,
      spread,
      healValue,
      maxAmmo,
      packUpTime,
      canPackUp: readBool('CanPackUp'),
      isBarricadeObject: readBool('IsBarricadeObject'),
      ignoreBullets: readBool('IgnoreBullets'),
      sourceFile: relRepo(files[0]),
      sourceLine,
      sourceFiles: files.map(relRepo)
    })
  }

  // 解析 ENT.Base 继承链
  const resolved = new Map()
  const resolveEnt = (id, visited = new Set()) => {
    if (resolved.has(id)) return resolved.get(id)
    const raw = rawEnts.get(id)
    if (!raw) return null
    if (visited.has(id)) return raw
    visited.add(id)
    const parent = raw.base ? resolveEnt(raw.base, visited) : null
    const pick = (k) => (raw[k] !== null && raw[k] !== undefined ? raw[k] : parent ? parent[k] : null)
    const merged = {
      id: raw.id,
      base: raw.base,
      swep: pick('swep'),
      ammoType: pick('ammoType'),
      maxHealth: pick('maxHealth'),
      damage: raw.isFreezeOnlyBeam ? null : pick('damage'),
      fireDelay: pick('fireDelay'),
      range: pick('range'),
      spread: pick('spread'),
      healValue: pick('healValue'),
      maxAmmo: pick('maxAmmo'),
      packUpTime: pick('packUpTime'),
      canPackUp: pick('canPackUp') ?? false,
      isBarricadeObject: pick('isBarricadeObject') ?? false,
      ignoreBullets: pick('ignoreBullets') ?? false,
      sourceFile: raw.sourceFile,
      sourceLine: raw.sourceLine,
      sourceFiles: [...raw.sourceFiles]
    }
    resolved.set(id, merged)
    return merged
  }

  for (const id of rawEnts.keys()) resolveEnt(id)
  return resolved
}

function classifyDeployableCategory(entityClass, wepClass, ent) {
  const key = `${entityClass || ''} ${wepClass || ''}`.toLowerCase()
  if (key.includes('gunturret') || key.includes('zapper')) return 'turret'
  if (key.includes('drone') || key.includes('manhack') || key.includes('rollermine') || key.includes('detpack')) {
    return 'drone_trap'
  }
  if (key.includes('aegis') || key.includes('barricade') || key.includes('boardpack') || key.includes('ffemitter')) {
    return 'barricade'
  }
  return 'support'
}

function buildDeployables(shopData, deployableEntities, allWeaponsMap, ammoLabels, globalVars, repoMeta) {
  const { repo, branch } = repoMeta
  const itemsByKey = new Map()

  const addOrUpdate = ({ entityClass, nameEn, wepClass, infoSourceFile = null, infoSourceLine = null }) => {
    const wep = wepClass ? allWeaponsMap.get(wepClass) : null
    // 修正 sh_options.lua 中 Arc Zapper EX 误填 prop_zapper_arc：若武器 DeployClass 指向独立实体则优先采用
    let resolvedEntity = entityClass
    if (wep?.deployClass && deployableEntities.has(wep.deployClass)) {
      resolvedEntity = wep.deployClass
    }
    const id = resolvedEntity || wepClass
    if (!id) return

    const existing = itemsByKey.get(id)
    if (existing) {
      if (!existing.wepClass && wepClass) existing.wepClass = wepClass
      if (!existing.nameEn && nameEn) existing.nameEn = nameEn
      if (!existing.infoSourceLine && infoSourceLine) {
        existing.infoSourceFile = infoSourceFile
        existing.infoSourceLine = infoSourceLine
      }
      return
    }
    itemsByKey.set(id, {
      id,
      entityClass: resolvedEntity || null,
      wepClass: wepClass || null,
      nameEn: nameEn || null,
      infoSourceFile,
      infoSourceLine
    })
  }

  // 1. AddDeployableInfo 全部条目
  for (const info of shopData.deployableInfos) {
    addOrUpdate({
      entityClass: info.entityClass,
      nameEn: info.nameEn,
      wepClass: info.wepClass,
      infoSourceFile: info.sourceFile,
      infoSourceLine: info.sourceLine
    })
  }

  // 2. sh_options.lua 中 ITEMCAT_DEPLOYABLES 条目（如 barricadekit / boardpack）
  for (const s of shopData.shopDeployables) {
    const wep = allWeaponsMap.get(s.swep)
    let entityClass = s.countables || wep?.deployClass || null
    if (!entityClass && s.swep === 'weapon_zs_barricadekit') entityClass = 'prop_aegisboard'
    addOrUpdate({
      entityClass,
      nameEn: wep?.nameEn || null,
      wepClass: s.swep
    })
  }

  // 3. 若有独立 prop_spotlamp / prop_detpack 且对应武器存在，也补齐
  for (const [entId, ent] of deployableEntities.entries()) {
    if (['prop_spotlamp', 'prop_detpack', 'prop_aegisboard'].includes(entId) && !itemsByKey.has(entId)) {
      const wepClass =
        ent.swep ||
        (entId === 'prop_spotlamp'
          ? 'weapon_zs_spotlamp'
          : entId === 'prop_detpack'
            ? 'weapon_zs_detpack'
            : 'weapon_zs_barricadekit')
      addOrUpdate({ entityClass: entId, nameEn: null, wepClass })
    }
  }

  const deployables = []
  for (const item of itemsByKey.values()) {
    const ent = item.entityClass ? deployableEntities.get(item.entityClass) : null
    const wep = item.wepClass ? allWeaponsMap.get(item.wepClass) : null
    const worthEntry = item.wepClass ? shopData.worthBySwep.get(item.wepClass) : null
    const pointEntry = item.wepClass ? shopData.pointBySwep.get(item.wepClass) : null

    const ammoType = ent?.ammoType || wep?.turretAmmoType || wep?.ammo || null
    const ammoLabel = ammoType ? ammoLabels[ammoType.toLowerCase()] || ammoType : null

    const name = wep?.name || item.nameEn || item.id
    const nameEn = item.nameEn || wep?.nameEn || item.id

    const sourceFiles = []
    const sources = []
    if (ent?.sourceFiles) {
      for (let fi = 0; fi < ent.sourceFiles.length; fi++) {
        const ef = ent.sourceFiles[fi]
        sourceFiles.push(ef)
        const label = fi === 0 ? '实体定义' : ef.endsWith('/init.lua') ? '实体服务端' : '实体脚本'
        sources.push(makeSourceRef(repo, branch, label, ef, fi === 0 ? ent.sourceLine : null))
      }
    }
    if (wep?.sourceFile) {
      sourceFiles.push(wep.sourceFile)
      sources.push(makeSourceRef(repo, branch, '部署武器', wep.sourceFile, wep.sourceLine || 1))
    }
    if (item.infoSourceLine) {
      sources.push(makeSourceRef(repo, branch, '部署物登记', item.infoSourceFile, item.infoSourceLine))
    }
    if (worthEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, 'Worth 商店', worthEntry.sourceFile, worthEntry.sourceLine))
    }
    if (pointEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, '积分商店', pointEntry.sourceFile, pointEntry.sourceLine))
    }

    const primarySourceFile = ent?.sourceFile || wep?.sourceFile || item.infoSourceFile || null
    const primarySourceLine = ent?.sourceLine || wep?.sourceLine || item.infoSourceLine || 1

    const canPackUp = ent?.canPackUp ?? false
    const packUpTime = ent?.packUpTime ?? (canPackUp ? (globalVars.LabourTime ?? 1) : null)

    deployables.push({
      id: item.id,
      entityClass: item.entityClass,
      wepClass: item.wepClass,
      name,
      nameEn,
      category: classifyDeployableCategory(item.entityClass, item.wepClass, ent),
      tier: wep?.tier ?? 1,
      worthPrice: worthEntry?.price ?? null,
      pointPrice: pointEntry?.price ?? null,
      maxHealth: ent?.maxHealth ?? null,
      damage: roundNum(ent?.damage ?? null, 2),
      fireDelay: roundNum(ent?.fireDelay ?? null, 3),
      range: roundNum(ent?.range ?? null, 2),
      spread: roundNum(ent?.spread ?? wep?.turretSpread ?? null, 2),
      healValue: roundNum(ent?.healValue ?? null, 2),
      ammoType,
      ammoLabel,
      maxAmmo: ent?.maxAmmo ?? null,
      packUpTime: roundNum(packUpTime, 2),
      maxStock: wep?.maxStock ?? null,
      canPackUp,
      isBarricadeObject: ent?.isBarricadeObject ?? false,
      ignoreBullets: ent?.ignoreBullets ?? false,
      noClassicMode: Boolean(worthEntry?.noClassicMode || pointEntry?.noClassicMode),
      skillRequirement: pointEntry?.skillRequirement || worthEntry?.skillRequirement || null,
      description: wep?.description || worthEntry?.description || pointEntry?.description || '',
      modifiers: wep?.modifiers || [],
      sourceFile: primarySourceFile,
      sourceLine: primarySourceLine,
      sourceFiles: [...new Set(sourceFiles)],
      sources: dedupeSources(sources)
    })
  }

  const catRank = { turret: 1, support: 2, drone_trap: 3, barricade: 4 }
  deployables.sort(
    (a, b) =>
      catRank[a.category] - catRank[b.category] ||
      (a.tier ?? 1) - (b.tier ?? 1) ||
      a.id.localeCompare(b.id)
  )

  return deployables
}

// ============================================================================
// 8. 解析技能树（gamemode/skillweb/skillweb_*.lua）
// ============================================================================

function parseSkills(langZh, langEn, repoMeta, counter) {
  const { repo, branch } = repoMeta
  const sdir = path.join(GM_ROOT, 'gamemode/skillweb')
  const treeMap = {
    TREE_HEALTHTREE: langZh.Skill_HealthTree || langEn.Skill_HealthTree || '生命',
    TREE_SPEEDTREE: langZh.Skill_SpeedTree || langEn.Skill_SpeedTree || '速度',
    TREE_SUPPORTTREE: langZh.Skill_SupportTree || langEn.Skill_SupportTree || '支援',
    TREE_BUILDINGTREE: langZh.Skill_BuildingTree || langEn.Skill_BuildingTree || '建造',
    TREE_MELEETREE: langZh.Skill_MeleeTree || langEn.Skill_MeleeTree || '近战',
    TREE_GUNTREE: langZh.Skill_GunTree || langEn.Skill_GunTree || '枪械'
  }

  const GOOD_MARK = '\u0001GOOD\u0001'
  const BAD_MARK = '\u0001BAD\u0001'
  const locals = { GOOD: GOOD_MARK, BAD: BAD_MARK }

  const skillFiles = fs
    .readdirSync(sdir)
    .filter((f) => f.startsWith('skillweb_') && f.endsWith('.lua'))
    .sort()

  const skillsById = new Map()

  for (const fname of skillFiles) {
    const fp = path.join(sdir, fname)
    counter.count++
    const clean = stripLuaComments(fs.readFileSync(fp, 'utf8'))
    const calls = extractCalls(clean, /\b(?:GM|GAMEMODE):AddSkill\s*\(/g)

    for (let i = 0; i < calls.length; i++) {
      const c = calls[i]
      const id = (c.args[0] || '').trim()
      if (!id) continue

      const name = resolveLuaStringExpr(c.args[1], langZh, langEn, locals)
      const descRaw = resolveLuaStringExpr(c.args[2], langZh, langEn, locals)
      const connStr = (c.args[5] || '').trim()
      const treeConst = (c.args[6] || '').trim()

      const rawConns = [...connStr.matchAll(/\bSKILL_[A-Z0-9_]+/g)].map((m) => m[0])
      const isRoot = rawConns.includes('SKILL_NONE')
      const connections = rawConns.filter((x) => x !== 'SKILL_NONE')

      const good = []
      const bad = []
      for (const rawLine of descRaw.split('\n')) {
        const line = rawLine.trim()
        if (!line) continue
        if (line.startsWith(BAD_MARK)) {
          const text = line.slice(BAD_MARK.length).replace(/^\^\d+/, '').trim()
          if (text) bad.push(text)
        } else if (line.startsWith(GOOD_MARK)) {
          const text = line.slice(GOOD_MARK.length).replace(/^\^\d+/, '').trim()
          if (text) good.push(text)
        } else {
          const text = line.replace(/^\^\d+/, '').trim()
          if (text) good.push(text)
        }
      }

      // 检查是否紧跟 .RemortLevel 或 .Disabled
      const nextStart = i + 1 < calls.length ? calls[i + 1].matchIndex : clean.length
      const after = clean.slice(c.endIndex, Math.min(nextStart, c.endIndex + 200))
      let remortLevel = 0
      const mRem = after.match(/\.RemortLevel\s*=\s*(\d+)/)
      if (mRem) remortLevel = Number(mRem[1])
      const disabled = name.length === 0 || /\.Disabled\s*=\s*true\b/.test(after)

      const sourceFile = relRepo(fp)
      const sourceLine = lineAt(clean, c.matchIndex)

      skillsById.set(id, {
        id,
        name: name || id,
        tree: treeMap[treeConst] || treeConst || '其他',
        isRoot,
        disabled,
        remortLevel,
        good,
        bad,
        connections,
        sourceFile,
        sourceLine,
        sources: [makeSourceRef(repo, branch, '技能定义', sourceFile, sourceLine)]
      })
    }
  }

  // 对称补全双向连接（与 sh_skillweb.lua GM:FixSkillConnections 一致）
  for (const [id, skill] of skillsById.entries()) {
    for (const connId of skill.connections) {
      const other = skillsById.get(connId)
      if (other && !other.connections.includes(id)) {
        other.connections.push(id)
      }
    }
  }

  const skills = [...skillsById.values()]
  skills.sort((a, b) => a.tree.localeCompare(b.tree, 'zh-CN') || (b.isRoot ? 1 : 0) - (a.isRoot ? 1 : 0) || a.id.localeCompare(b.id))
  return skills
}

// ============================================================================
// 9. 解析僵尸变异商店（gamemode/sh_zombieshop.lua）
// ============================================================================

function parseMutations(langZh, langEn, repoMeta, counter) {
  const { repo, branch } = repoMeta
  const filePath = path.join(GM_ROOT, 'gamemode/sh_zombieshop.lua')
  const fileRel = relRepo(filePath)
  counter.count++
  const clean = stripLuaComments(fs.readFileSync(filePath, 'utf8'))

  // 解析分类名称表
  const categories = {}
  const reCat = /\[\s*["']([^"']+)["']\s*\]\s*=\s*\{([\s\S]*?)\}/g
  let m
  while ((m = reCat.exec(clean)) !== null) {
    const key = m[1]
    const body = m[2]
    const mName = body.match(/\bName\s*=\s*([^\n,]+)/)
    if (mName) {
      categories[key] = resolveLuaStringExpr(mName[1], langZh, langEn)
    }
  }

  const mutations = []

  // 普通变异项：GM:AddMutationItem(sig, name, desc, GM.ZombieShopCategories["..."], price, ...)
  for (const c of extractCalls(clean, /\bGM:AddMutationItem\s*\(/g)) {
    const id = resolveLuaStringExpr(c.args[0], langZh, langEn)
    if (!id) continue // 跳过 AddMiniBossPurchase 函数体内的形参调用
    const name = resolveLuaStringExpr(c.args[1], langZh, langEn)
    const description = resolveLuaStringExpr(c.args[2], langZh, langEn)
    const catMatch = (c.args[3] || '').match(/ZombieShopCategories\s*\[\s*["']([^"']+)["']\s*\]/)
    const category = catMatch ? categories[catMatch[1]] || catMatch[1] : '其他'
    const price = evalLuaNumber(c.args[4]) ?? 0
    const sourceLine = lineAt(clean, c.matchIndex)

    mutations.push({
      id,
      name: name || id,
      category,
      price,
      description,
      sourceFile: fileRel,
      sourceLine,
      sources: [makeSourceRef(repo, branch, '变异商店', fileRel, sourceLine)]
    })
  }

  // 迷你 BOSS 购买项：AddMiniBossPurchase(sig, classname, translationnamekey, price)
  const miniDesc = langZh.zshop_miniboss_purchase_desc || langEn.zshop_miniboss_purchase_desc || ''
  const miniCat = categories.MiniBoss || '迷你BOSS'
  for (const c of extractCalls(clean, /\bAddMiniBossPurchase\s*\(/g)) {
    const id = resolveLuaStringExpr(c.args[0], langZh, langEn)
    const transKey = resolveLuaStringExpr(c.args[2], langZh, langEn)
    const price = evalLuaNumber(c.args[3]) ?? 0
    if (!id) continue
    const name = langZh[transKey] || langEn[transKey] || resolveLuaStringExpr(c.args[1], langZh, langEn) || id
    const sourceLine = lineAt(clean, c.matchIndex)
    mutations.push({
      id,
      name,
      category: miniCat,
      price,
      description: miniDesc,
      sourceFile: fileRel,
      sourceLine,
      sources: [makeSourceRef(repo, branch, '变异商店', fileRel, sourceLine)]
    })
  }

  return mutations
}

// ============================================================================
// 10. 组装人类武器列表、合成/分解配方、合并 weapon-special-notes.json
// ============================================================================

function inferWeaponCategory(w, shopEntry) {
  if (shopEntry) {
    if (shopEntry.category === 'ITEMCAT_GUNS') return 'gun'
    if (shopEntry.category === 'ITEMCAT_MELEE') return 'melee'
    if (shopEntry.category === 'ITEMCAT_TOOLS') return 'tool'
    if (shopEntry.category === 'ITEMCAT_DEPLOYABLES') return 'tool'
    if (shopEntry.category === 'ITEMCAT_OTHER') return 'other'
  }
  if (w.isMelee || w.baseChain.includes('weapon_zs_basemelee')) return 'melee'
  if (
    w.baseChain.includes('weapon_zs_basethrown') ||
    w.baseChain.includes('weapon_zs_basefood') ||
    w.baseChain.includes('weapon_zs_basetrinket')
  ) {
    return 'other'
  }
  if (
    w.deployClass ||
    w.heal ||
    w.repair ||
    /control$|remote$|placer$|hammer|wrench|medic|heal|shot$/.test(w.id)
  ) {
    return 'tool'
  }
  if (
    w.baseChain.includes('weapon_zs_base') ||
    w.baseChain.includes('weapon_zs_baseshotgun') ||
    w.baseChain.includes('weapon_zs_baseproj')
  ) {
    return 'gun'
  }
  return 'other'
}

function inferWeaponSubType(w, category) {
  if (w.weaponType) return w.weaponType.toLowerCase()
  if (w.deployClass) return 'deployable'
  const sg = w.slotGroup || ''
  if (sg === 'WEPSELECT_PISTOL') return 'pistol'
  if (sg === 'WEPSELECT_SHOTGUN') return 'shotgun'
  if (sg === 'WEPSELECT_SMG') return 'smg'
  if (sg === 'WEPSELECT_ASSAULT_RIFLE') return 'rifle'
  if (sg === 'WEPSELECT_SNIPER') return 'sniper'
  if (sg === 'WEPSELECT_MELEE') return 'melee'
  if (sg === 'WEPSELECT_TOOL') return 'tool'
  if (sg === 'WEPSELECT_EXPLOSIVE') return 'explosive'

  if (w.baseChain.includes('weapon_zs_basethrown')) return 'thrown'
  if (w.baseChain.includes('weapon_zs_basefood')) return 'food'
  if (w.baseChain.includes('weapon_zs_basetrinket')) return 'trinket_item'
  if (w.baseChain.includes('weapon_zs_baseshotgun')) return 'shotgun'
  if (w.baseChain.includes('weapon_zs_baseproj')) return 'projectile'

  const ammo = (w.ammo || '').toLowerCase()
  if (ammo === 'pistol') return 'pistol'
  if (ammo === 'smg1') return 'smg'
  if (ammo === 'ar2') return 'rifle'
  if (ammo === 'buckshot') return 'shotgun'
  if (ammo === '357') return 'rifle'
  if (ammo === 'xbowbolt') return 'crossbow'
  if (ammo === 'pulse') return 'pulse'
  if (ammo === 'impactmine') return 'explosive'
  if (ammo === 'chemical') return 'chemical'
  return category
}

function loadSpecialNotes() {
  if (!fs.existsSync(NOTES_FILE)) return null
  try {
    return JSON.parse(fs.readFileSync(NOTES_FILE, 'utf8'))
  } catch (err) {
    console.warn(`[scan-gamedata] 警告：无法解析补充数据 ${NOTES_FILE}:`, err.message)
    return null
  }
}

function buildWeaponsAndRecipes(allWeaponsMap, zombieClassSweps, shopData, inventoryData, ammoLabels, specialNotes, repoMeta) {
  const { repo, branch } = repoMeta
  // 名称与源码解析辅助（武器 / 饰品 / 组件）
  const trinketById = new Map(inventoryData.trinkets.map((t) => [t.id, t]))
  const resolveEntityName = (id) => {
    if (allWeaponsMap.has(id) && allWeaponsMap.get(id).name) return allWeaponsMap.get(id).name
    if (trinketById.has(id)) return trinketById.get(id).name
    if (inventoryData.components.has(id)) return inventoryData.components.get(id).name
    return id
  }

  // 构建 recipes[] 与 craftFrom 反向索引
  const recipes = []
  const craftFromMap = new Map()
  const craftSourceMap = new Map()
  for (const r of inventoryData.rawRecipes) {
    const resultType = r.resultId.startsWith('trinket_') ? 'trinket' : 'weapon'
    const sources = [makeSourceRef(repo, branch, '合成配方', r.sourceFile, r.sourceLine)]
    if (resultType === 'weapon' && allWeaponsMap.has(r.resultId)) {
      const rw = allWeaponsMap.get(r.resultId)
      sources.push(makeSourceRef(repo, branch, '成品武器', rw.sourceFile, rw.sourceLine || 1))
    } else if (resultType === 'trinket' && trinketById.has(r.resultId)) {
      const rt = trinketById.get(r.resultId)
      sources.push(makeSourceRef(repo, branch, '成品饰品', rt.sourceFile, rt.sourceLine))
    }

    const item = {
      resultId: r.resultId,
      resultName: resolveEntityName(r.resultId),
      resultType,
      componentId: r.componentId,
      componentName: resolveEntityName(r.componentId),
      baseId: r.baseId,
      baseName: resolveEntityName(r.baseId),
      sourceFile: r.sourceFile,
      sourceLine: r.sourceLine,
      sources: dedupeSources(sources)
    }
    recipes.push(item)
    craftFromMap.set(r.resultId, {
      componentId: item.componentId,
      componentName: item.componentName,
      baseId: item.baseId,
      baseName: item.baseName
    })
    craftSourceMap.set(r.resultId, { sourceFile: r.sourceFile, sourceLine: r.sourceLine })
  }

  // 构建 breakdowns[] 与 breakdownTo 索引
  const breakdowns = []
  const breakdownToMap = new Map()
  const breakdownSourceMap = new Map()
  for (const b of inventoryData.rawBreakdowns) {
    const sources = [makeSourceRef(repo, branch, '分解配方', b.sourceFile, b.sourceLine)]
    if (allWeaponsMap.has(b.weaponId)) {
      const bw = allWeaponsMap.get(b.weaponId)
      sources.push(makeSourceRef(repo, branch, '原武器', bw.sourceFile, bw.sourceLine || 1))
    }
    const item = {
      weaponId: b.weaponId,
      weaponName: resolveEntityName(b.weaponId),
      resultId: b.resultId,
      resultName: resolveEntityName(b.resultId),
      sourceFile: b.sourceFile,
      sourceLine: b.sourceLine,
      sources: dedupeSources(sources)
    }
    breakdowns.push(item)
    breakdownToMap.set(b.weaponId, {
      resultId: item.resultId,
      resultName: item.resultName
    })
    breakdownSourceMap.set(b.weaponId, { sourceFile: b.sourceFile, sourceLine: b.sourceLine })
  }

  // 过滤并构建人类 weapons[]
  const weapons = []
  for (const w of allWeaponsMap.values()) {
    // 排除抽象母本、开发工具、纯僵尸爪武器
    if (ABSTRACT_WEAPON_BASES.has(w.id)) continue
    if (w.zombieOnly || zombieClassSweps.has(w.id)) continue

    const worthEntry = shopData.worthBySwep.get(w.id)
    const pointEntry = shopData.pointBySwep.get(w.id)
    const shopEntry = pointEntry || worthEntry
    const category = inferWeaponCategory(w, shopEntry)
    const subType = inferWeaponSubType(w, category)

    const isMelee = category === 'melee' || (w.meleeDamage != null && w.primaryDamage == null)
    const damage = isMelee ? (w.meleeDamage ?? null) : (w.primaryDamage ?? null)
    const delay = isMelee ? (w.primaryDelay ?? w.meleeDelay ?? null) : (w.primaryDelay ?? null)
    const numShots = isMelee ? 1 : (w.primaryNumShots ?? 1)
    const burstShots = isMelee ? null : (w.primaryBurstShots && w.primaryBurstShots > 1 ? w.primaryBurstShots : null)

    let dps = null
    if (damage != null && damage > 0 && delay != null && delay > 0) {
      dps = roundNum((damage * numShots * (burstShots || 1)) / delay, 1)
    }

    const ammo = w.ammo && w.ammo !== 'none' && w.ammo !== 'dummy' ? w.ammo : null
    const ammoLabel = ammo ? ammoLabels[ammo.toLowerCase()] || ammo : null

    // 无损合并 weapon-special-notes.json
    const note = specialNotes?.weapons?.[w.id] || null
    const mergedFeatures = [...w.specialFeatures]
    if (Array.isArray(note?.specialFeatures)) {
      for (const f of note.specialFeatures) {
        if (f && !mergedFeatures.includes(f)) mergedFeatures.push(f)
      }
    }

    const remantleBranches = w.remantleBranches.map((b) => {
      const bNote = note?.remantleNotes?.[String(b.index)]
      return {
        index: b.index,
        name: b.name,
        description: b.description,
        modeChange: bNote?.modeChange ?? b.modeChange ?? null,
        summary: bNote?.summary ?? b.summary ?? null,
        statChanges: Array.isArray(bNote?.statChanges) ? [...bNote.statChanges] : [...b.statChanges],
        newNames: [...b.newNames]
      }
    })

    // 兜底名称：若 ZE 武器等继承自父武器，已有 name；实在缺失则回退 id
    const isZeWeapon =
      w.id !== 'weapon_zs_zeus' &&
      (w.id.startsWith('weapon_zs_ze') || w.baseChain.includes('weapon_zs_zegrenade'))
    let name = w.name || shopEntry?.name || w.id
    let nameEn = w.nameEn || w.name || w.id
    if (isZeWeapon) {
      if (!name.startsWith('[ZE]')) name = `[ZE] ${name}`
      if (!nameEn.startsWith('[ZE]')) nameEn = `[ZE] ${nameEn}`
      if (!mergedFeatures.includes('僵尸逃跑（ZE）模式专用')) {
        mergedFeatures.push('僵尸逃跑（ZE）模式专用')
      }
    }

    const sources = [makeSourceRef(repo, branch, '武器定义', w.sourceFile, w.sourceLine || 1)]
    for (const ef of w.extraFiles || []) {
      const label = ef.endsWith('/cl_init.lua') ? '客户端脚本' : ef.endsWith('/init.lua') ? '服务端脚本' : '关联脚本'
      sources.push(makeSourceRef(repo, branch, label, ef, null))
    }
    if (worthEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, 'Worth 商店', worthEntry.sourceFile, worthEntry.sourceLine))
    }
    if (pointEntry?.sourceLine) {
      sources.push(makeSourceRef(repo, branch, '积分商店', pointEntry.sourceFile, pointEntry.sourceLine))
    }
    if (craftSourceMap.has(w.id)) {
      const cs = craftSourceMap.get(w.id)
      sources.push(makeSourceRef(repo, branch, '合成配方', cs.sourceFile, cs.sourceLine))
    }
    if (breakdownSourceMap.has(w.id)) {
      const bs = breakdownSourceMap.get(w.id)
      sources.push(makeSourceRef(repo, branch, '分解配方', bs.sourceFile, bs.sourceLine))
    }

    weapons.push({
      id: w.id,
      name,
      nameEn,
      category,
      subType,
      tier: w.tier ?? 1,
      worthPrice: worthEntry?.price ?? null,
      pointPrice: pointEntry?.price ?? null,
      damage: roundNum(damage, 2),
      numShots: isMelee ? null : numShots,
      delay: roundNum(delay, 3),
      dps,
      clipSize: w.primaryClipSize != null && w.primaryClipSize > 0 ? w.primaryClipSize : null,
      ammo,
      ammoLabel,
      coneMin: roundNum(w.coneMin, 3),
      coneMax: roundNum(w.coneMax, 3),
      meleeRange: roundNum(w.meleeRange ?? w.meleeReach, 2),
      meleeSize: roundNum(w.meleeSize, 2),
      meleeKnockback: roundNum(w.meleeKnockback, 2),
      walkSpeed: roundNum(w.walkSpeed, 1),
      automatic: Boolean(w.automatic),
      burstShots,
      allowQuality: Boolean(w.allowQuality),
      maxStock: w.maxStock ?? null,
      skillRequirement: pointEntry?.skillRequirement || worthEntry?.skillRequirement || null,
      description: w.description || shopEntry?.description || '',
      modifiers: w.modifiers,
      remantleBranches,
      specialFeatures: mergedFeatures,
      craftFrom: craftFromMap.get(w.id) || null,
      breakdownTo: breakdownToMap.get(w.id) || null,
      sourceFile: w.sourceFile,
      sourceLine: w.sourceLine || 1,
      sources: dedupeSources(sources)
    })
  }

  const catRank = { gun: 1, melee: 2, tool: 3, other: 4 }
  weapons.sort(
    (a, b) =>
      catRank[a.category] - catRank[b.category] ||
      (a.tier ?? 1) - (b.tier ?? 1) ||
      (a.pointPrice ?? 9999) - (b.pointPrice ?? 9999) ||
      a.id.localeCompare(b.id)
  )

  return { weapons, recipes, breakdowns }
}

// ============================================================================
// 11. 主入口：scanGameData({ trigger, write, intervalHours })
// ============================================================================

export function scanGameData({
  trigger = 'manual',
  write = true,
  intervalHours = DEFAULT_INTERVAL_HOURS
} = {}) {
  const startMs = Date.now()
  const counter = { count: 0 }
  const repoMeta = getRepoMeta()

  // 1. 语言表（english.lua 作为缺失键回退）
  const langEn = parseLanguageFile(path.join(GM_ROOT, 'gamemode/languages/english.lua'), counter)
  const langZhRaw = parseLanguageFile(path.join(GM_ROOT, 'gamemode/languages/chinese_simple.lua'), counter)
  const langZh = { ...langEn, ...langZhRaw }

  // 2. 全局常量与武器强化词条定义
  const { vars: globalVars, ammoLabels } = loadGlobals(langZh, langEn, counter)
  const weaponModDefs = loadWeaponQualityModifiers(langZh, langEn, counter)

  // 3. 商店、库存与配方
  const shopData = parseOptions(langZh, langEn, counter)
  const inventoryData = parseInventory(langZh, langEn, shopData, repoMeta, counter)

  // 4. 全量武器（含僵尸爪，供僵尸职业攻击数据引用）
  const allWeaponsMap = parseAllWeapons(langZh, langEn, globalVars, weaponModDefs, counter)

  // 5. 僵尸职业
  const { zombies, zombieClassSweps } = parseZombies(langZh, langEn, globalVars, allWeaponsMap, repoMeta, counter)

  // 6. 可部署物
  const deployableEntities = parseDeployableEntities(langZh, langEn, globalVars, counter)
  const deployables = buildDeployables(shopData, deployableEntities, allWeaponsMap, ammoLabels, globalVars, repoMeta)

  // 7. 技能树与变异商店
  const skills = parseSkills(langZh, langEn, repoMeta, counter)
  const mutations = parseMutations(langZh, langEn, repoMeta, counter)

  // 8. 补充数据（无损合并，绝不写回）
  const specialNotes = loadSpecialNotes()
  if (specialNotes) counter.count++

  // 9. 人类武器与合成/分解表
  const { weapons, recipes, breakdowns } = buildWeaponsAndRecipes(
    allWeaponsMap,
    zombieClassSweps,
    shopData,
    inventoryData,
    ammoLabels,
    specialNotes,
    repoMeta
  )

  const durationMs = Date.now() - startMs
  const data = {
    meta: {
      generatedAt: new Date().toISOString(),
      trigger,
      intervalHours,
      durationMs,
      sourceFileCount: counter.count,
      repo: repoMeta.repo,
      branch: repoMeta.branch,
      counts: {
        weapons: weapons.length,
        zombies: zombies.length,
        deployables: deployables.length,
        trinkets: inventoryData.trinkets.length,
        recipes: recipes.length,
        breakdowns: breakdowns.length,
        skills: skills.length,
        mutations: mutations.length
      }
    },
    weapons,
    zombies,
    deployables,
    trinkets: inventoryData.trinkets,
    recipes,
    breakdowns,
    skills,
    mutations
  }

  if (write) {
    const json = JSON.stringify(data, null, 2) + '\n'
    for (const outPath of OUTPUT_PATHS) {
      fs.mkdirSync(path.dirname(outPath), { recursive: true })
      fs.writeFileSync(outPath, json, 'utf8')
    }
  }

  return data
}
