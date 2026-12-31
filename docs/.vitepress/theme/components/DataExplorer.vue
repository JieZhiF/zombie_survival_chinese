<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, shallowRef, watch } from 'vue'
import initialGameData from '../../data/gamedata.json'

interface GameDataMeta {
  generatedAt?: string
  trigger?: string
  intervalHours?: number
  durationMs?: number
  sourceFileCount?: number
  repo?: string
  branch?: string
  counts?: {
    weapons?: number
    zombies?: number
    deployables?: number
    trinkets?: number
    recipes?: number
    breakdowns?: number
    skills?: number
    mutations?: number
  }
}

interface SourceRef {
  label?: string | null
  path: string
  line?: number | null
  url?: string | null
}

interface StatModifier {
  key?: string
  label?: string
  value?: string | number | null
  minQuality?: number | null
}

interface RemantleBranch {
  index: number
  name?: string | null
  description?: string | null
  modeChange?: string | null
  summary?: string | null
  statChanges?: string[]
  newNames?: string[] | Record<string, string> | null
}

interface HasSourceInfo {
  sourceFile?: string | null
  sourceLine?: number | null
  sourceFiles?: string[]
  sources?: SourceRef[]
}

interface WeaponItem extends HasSourceInfo {
  id: string
  name: string
  nameEn?: string | null
  category?: string | null
  subType?: string | null
  tier?: number | null
  worthPrice?: number | null
  pointPrice?: number | null
  damage?: number | null
  numShots?: number | null
  delay?: number | null
  dps?: number | null
  clipSize?: number | null
  ammo?: string | null
  ammoLabel?: string | null
  coneMin?: number | null
  coneMax?: number | null
  meleeRange?: number | null
  meleeSize?: number | null
  meleeKnockback?: number | null
  walkSpeed?: number | null
  automatic?: boolean | null
  burstShots?: number | null
  allowQuality?: boolean | null
  maxStock?: number | null
  skillRequirement?: string | null
  description?: string | null
  modifiers?: StatModifier[]
  remantleBranches?: RemantleBranch[]
  specialFeatures?: string[]
  craftFrom?: unknown
  breakdownTo?: unknown
}

interface ZombieItem extends HasSourceInfo {
  id: string
  name: string
  nameEn?: string | null
  category?: string | null
  waveRaw?: string | number | null
  waveUnlock?: number | null
  waveLabel?: string | null
  unlockedByDefault?: boolean | null
  infliction?: number | null
  health?: number | null
  speed?: number | null
  points?: number | null
  knockbackScale?: number | null
  fearPerInstance?: number | null
  swep?: string | null
  attackDamage?: number | null
  attackDelay?: number | null
  attackRange?: number | null
  betterVersion?: string | null
  baseClass?: string | null
  traits?: string[]
  description?: string | null
  help?: string | null
}

interface DeployableItem extends HasSourceInfo {
  id: string
  entityClass?: string | null
  wepClass?: string | null
  name: string
  nameEn?: string | null
  category?: string | null
  tier?: number | null
  worthPrice?: number | null
  pointPrice?: number | null
  maxHealth?: number | null
  damage?: number | null
  fireDelay?: number | null
  range?: number | null
  spread?: number | null
  healValue?: number | null
  ammoType?: string | null
  ammoLabel?: string | null
  maxAmmo?: number | null
  packUpTime?: number | null
  maxStock?: number | null
  canPackUp?: boolean | null
  isBarricadeObject?: boolean | null
  ignoreBullets?: boolean | null
  noClassicMode?: boolean | null
  skillRequirement?: string | null
  description?: string | null
  modifiers?: Array<StatModifier | string>
}

interface TrinketItem extends HasSourceInfo {
  id: string
  name: string
  subCategory?: string | null
  tier?: number | null
  worthPrice?: number | null
  pointPrice?: number | null
  activatable?: boolean | null
  permitDismantle?: boolean | null
  description?: string | null
  modifiers?: StatModifier[]
}

interface RecipeItem extends HasSourceInfo {
  resultId: string
  resultName: string
  resultType?: string | null
  componentId?: string | null
  componentName?: string | null
  baseId?: string | null
  baseName?: string | null
}

interface BreakdownItem extends HasSourceInfo {
  weaponId: string
  weaponName: string
  resultId: string
  resultName: string
}

interface SkillItem extends HasSourceInfo {
  id: string
  name: string
  tree?: string | null
  isRoot?: boolean | null
  disabled?: boolean | null
  remortLevel?: number | null
  good?: string[]
  bad?: string[]
  connections?: string[]
}

interface MutationItem extends HasSourceInfo {
  id: string
  name: string
  category?: string | null
  price?: number | null
  description?: string | null
}

interface GameData {
  meta?: GameDataMeta
  weapons?: WeaponItem[]
  zombies?: ZombieItem[]
  deployables?: DeployableItem[]
  trinkets?: TrinketItem[]
  recipes?: RecipeItem[]
  breakdowns?: BreakdownItem[]
  skills?: SkillItem[]
  mutations?: MutationItem[]
}

interface ResolvedSource {
  label: string
  path: string
  line: number | null
  shortText: string
  url: string
}

type ViewMode = 'player' | 'dev'
type DatasetTab = 'weapons' | 'zombies' | 'deployables' | 'trinkets' | 'skills' | 'mutations'
type TrinketSubTab = 'trinkets' | 'recipes' | 'breakdowns'

const STORAGE_KEY = 'zsc_docs_audience'
const gameData = shallowRef<GameData>((initialGameData || {}) as GameData)

if (import.meta.hot) {
  import.meta.hot.accept('../../data/gamedata.json', (newMod) => {
    if (newMod?.default) {
      gameData.value = newMod.default as GameData
    }
  })
  import.meta.hot.on('zsc:gamedata-updated', (payload: unknown) => {
    if (payload && typeof payload === 'object' && 'weapons' in payload) {
      gameData.value = payload as GameData
    }
  })
}

// Primary state: dual-audience mode (player / dev)
const rootEl = ref<HTMLElement | null>(null)
const mode = ref<ViewMode>('player')
const isDev = computed(() => mode.value === 'dev')
const activeTab = ref<DatasetTab>('weapons')
const searchQuery = ref('')
const activeItemId = ref<string | null>(null)
const copiedText = ref<string | null>(null)
const expandedKeys = ref<Record<string, boolean>>({})

// Per-dataset filters & sorting
const weaponCategory = ref('all')
const weaponTier = ref('all')
const weaponAmmo = ref('all')
const weaponSpecialOnly = ref(false)
const weaponSort = ref('default')

const zombieCategory = ref('all')
const zombieWave = ref('all')
const zombieSort = ref('wave_asc')

const deployableCategory = ref('all')
const deployablePackable = ref('all')
const deployableSort = ref('default')

const trinketSubTab = ref<TrinketSubTab>('trinkets')
const trinketSubCategory = ref('all')
const trinketTier = ref('all')
const trinketSort = ref('default')
const recipeTypeFilter = ref('all')

const skillTreeFilter = ref('all')
const skillRootOnly = ref(false)

const mutationCategory = ref('all')
const mutationSort = ref('default')

// Safe dataset arrays
const weapons = computed(() => gameData.value.weapons ?? [])
const zombies = computed(() => gameData.value.zombies ?? [])
const deployables = computed(() => gameData.value.deployables ?? [])
const trinkets = computed(() => gameData.value.trinkets ?? [])
const recipes = computed(() => gameData.value.recipes ?? [])
const breakdowns = computed(() => gameData.value.breakdowns ?? [])
const skills = computed(() => gameData.value.skills ?? [])
const mutations = computed(() => gameData.value.mutations ?? [])
const meta = computed(() => gameData.value.meta ?? {})

// Source index builder (supports scanner `sources[]` + fallback to `sourceFile`/`sourceFiles` + `meta.repo`/`meta.branch`)
const repoSlug = computed(() => meta.value.repo || 'JieZhiF/zombie_survival_modified_edition')
const repoBranch = computed(() => meta.value.branch || 'main')

function buildGithubUrl(filePath: string, line?: number | null): string {
  const clean = filePath.replace(/^\/+/, '')
  const lineHash = typeof line === 'number' && line > 0 ? `#L${line}` : ''
  return `https://github.com/${repoSlug.value}/blob/${repoBranch.value}/${clean}${lineHash}`
}

function shortSourceLabel(filePath: string, line?: number | null): string {
  const parts = filePath.split('/')
  const base = parts[parts.length - 1] || filePath
  return typeof line === 'number' && line > 0 ? `${base}:${line}` : base
}

function getItemSources(item: HasSourceInfo): ResolvedSource[] {
  const out: ResolvedSource[] = []
  const seen = new Set<string>()

  const pushSource = (path: string, line?: number | null, label?: string | null, url?: string | null) => {
    const cleanPath = String(path || '').trim()
    if (!cleanPath) return
    const numLine = typeof line === 'number' && line > 0 ? line : null
    const dedupKey = `${cleanPath}:${numLine ?? ''}`
    if (seen.has(dedupKey)) return
    seen.add(dedupKey)
    out.push({
      label: label?.trim() || '源码定义',
      path: cleanPath,
      line: numLine,
      shortText: shortSourceLabel(cleanPath, numLine),
      url: url && /^https?:\/\//.test(url) ? url : buildGithubUrl(cleanPath, numLine)
    })
  }

  if (Array.isArray(item.sources) && item.sources.length > 0) {
    for (const s of item.sources) {
      if (s && s.path) {
        pushSource(s.path, s.line, s.label, s.url)
      }
    }
    return out
  }

  if (item.sourceFile) {
    pushSource(item.sourceFile, item.sourceLine, '源码定义')
  }
  if (Array.isArray(item.sourceFiles)) {
    for (const fp of item.sourceFiles) {
      pushSource(fp, null, '关联源码')
    }
  }
  return out
}

// Mode switcher with localStorage & data-audience theme sync
function setMode(next: ViewMode, persist = true, syncHistory = true) {
  mode.value = next
  if (typeof document !== 'undefined') {
    document.documentElement.setAttribute('data-audience', next)
  }
  if (persist && typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(STORAGE_KEY, next)
    } catch {
      // ignore storage errors
    }
  }
  if (syncHistory) {
    cancelPendingUrlSync()
    syncUrl('replace')
  }
}

function onModeKeydown(event: KeyboardEvent) {
  if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
    event.preventDefault()
    setMode(mode.value === 'player' ? 'dev' : 'player')
  }
}

// Lookup maps for cross-references
const skillNameById = computed(() => {
  const map = new Map<string, string>()
  for (const s of skills.value) {
    map.set(s.id, s.name || s.id)
  }
  return map
})

const recipesByResultId = computed(() => {
  const map = new Map<string, RecipeItem[]>()
  for (const r of recipes.value) {
    const list = map.get(r.resultId) || []
    list.push(r)
    map.set(r.resultId, list)
  }
  return map
})

const recipesUsingBaseId = computed(() => {
  const map = new Map<string, RecipeItem[]>()
  for (const r of recipes.value) {
    if (!r.baseId) continue
    const list = map.get(r.baseId) || []
    list.push(r)
    map.set(r.baseId, list)
  }
  return map
})

const breakdownsByWeaponId = computed(() => {
  const map = new Map<string, BreakdownItem[]>()
  for (const b of breakdowns.value) {
    const list = map.get(b.weaponId) || []
    list.push(b)
    map.set(b.weaponId, list)
  }
  return map
})

// Tab metadata
const TABS: Array<{ id: DatasetTab; label: string }> = [
  { id: 'weapons', label: '武器' },
  { id: 'zombies', label: '僵尸职业' },
  { id: 'deployables', label: '放置物' },
  { id: 'trinkets', label: '饰品与合成' },
  { id: 'skills', label: '技能树' },
  { id: 'mutations', label: '变异商店' }
]

const tabCounts = computed<Record<DatasetTab, number>>(() => ({
  weapons: meta.value.counts?.weapons ?? weapons.value.length,
  zombies: meta.value.counts?.zombies ?? zombies.value.length,
  deployables: meta.value.counts?.deployables ?? deployables.value.length,
  trinkets: meta.value.counts?.trinkets ?? trinkets.value.length,
  skills: meta.value.counts?.skills ?? skills.value.length,
  mutations: meta.value.counts?.mutations ?? mutations.value.length
}))

const totalEntryCount = computed(() => {
  const c = meta.value.counts
  if (c) {
    return (
      (c.weapons ?? 0) +
      (c.zombies ?? 0) +
      (c.deployables ?? 0) +
      (c.trinkets ?? 0) +
      (c.recipes ?? 0) +
      (c.breakdowns ?? 0) +
      (c.skills ?? 0) +
      (c.mutations ?? 0)
    )
  }
  return (
    weapons.value.length +
    zombies.value.length +
    deployables.value.length +
    trinkets.value.length +
    recipes.value.length +
    breakdowns.value.length +
    skills.value.length +
    mutations.value.length
  )
})

// Labels & Formatters
const WEAPON_CAT_LABELS: Record<string, string> = {
  gun: '枪械',
  melee: '近战',
  tool: '工具',
  other: '其他'
}

const ZOMBIE_CAT_LABELS: Record<string, string> = {
  normal: '普通',
  miniboss: '迷你 BOSS',
  boss: 'BOSS',
  superboss: '超级 BOSS',
  hidden: '隐藏'
}

const DEPLOYABLE_CAT_LABELS: Record<string, string> = {
  turret: '炮塔',
  support: '补给与功能',
  drone_trap: '无人机与陷阱',
  barricade: '路障'
}

const TRIGGER_LABELS: Record<string, string> = {
  cli: '手动扫描',
  manual: '手动扫描',
  watch: '源码监听',
  'vite-dev': '开发监听',
  'vite-watch': '开发监听',
  'vite-build': '构建扫描',
  build: '构建扫描',
  interval: '定时重扫',
  'vite-interval': '定时重扫',
  schedule: '定时重扫',
  cron: '定时重扫'
}

const SKILL_TREE_LABELS: Record<string, string> = {
  TREE_SPEEDTREE: '机动与速度',
  TREE_DEFENSETREE: '防御与生存',
  TREE_MEDICTREE: '医疗与救援',
  TREE_GUNTREE: '枪械与弹药',
  TREE_MELEETREE: '近战与力量',
  TREE_GADJETS: '工程与道具',
  TREE_GADGETS: '工程与道具',
  TREE_BUILDINGTREE: '建筑与工程',
  SPEED: '机动与速度',
  DEFENSE: '防御与生存',
  MEDIC: '医疗与救援',
  GUN: '枪械与弹药',
  MELEE: '近战与力量',
  BUILDING: '建筑与工程'
}

function formatTrigger(trigger?: string) {
  if (!trigger) return '静态扫描'
  return TRIGGER_LABELS[trigger] || trigger
}

function formatDateTime(iso?: string) {
  if (!iso) return '尚未扫描'
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return iso
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

function formatNum(val: number | null | undefined, decimals = 0, suffix = '') {
  if (val === null || val === undefined || Number.isNaN(val)) return '—'
  const fixed = decimals > 0 ? Number(val).toFixed(decimals).replace(/\.?0+$/, '') : String(Math.round(val))
  return suffix ? `${fixed}${suffix}` : fixed
}

function formatFloat(val: number | null | undefined, decimals = 2, suffix = '') {
  if (val === null || val === undefined || Number.isNaN(val)) return '—'
  const s = Number(val).toFixed(decimals).replace(/\.?0+$/, '')
  return suffix ? `${s}${suffix}` : s
}

function formatPrice(points?: number | null, worth?: number | null) {
  const parts: string[] = []
  if (typeof points === 'number' && points > 0) parts.push(`${points} 点`)
  if (typeof worth === 'number' && worth > 0) parts.push(`${worth} 预算`)
  return parts.length > 0 ? parts.join(' / ') : '—'
}

function formatTreeLabel(tree?: string | null) {
  if (!tree) return '未分类'
  return SKILL_TREE_LABELS[tree] || tree
}

function formatZombieWave(z: ZombieItem) {
  if (z.waveLabel) return z.waveLabel
  if (z.unlockedByDefault) return '默认解锁'
  if (typeof z.waveUnlock === 'number') {
    return z.waveUnlock <= 0 ? '默认解锁' : `第 ${z.waveUnlock} 波`
  }
  return '—'
}

function formatBranchNewNames(newNames: RemantleBranch['newNames']): string[] {
  if (!newNames) return []
  if (Array.isArray(newNames)) return newNames.filter(Boolean)
  if (typeof newNames === 'object') {
    return Object.entries(newNames).map(([k, v]) => `${k}: ${v}`)
  }
  return []
}

function hasWeaponSpecial(w: WeaponItem) {
  return (w.remantleBranches?.length ?? 0) > 0 || (w.specialFeatures?.length ?? 0) > 0
}

function weaponAmmoText(w: WeaponItem) {
  return w.ammoLabel || w.ammo || ''
}

function normalizeCraftEntries(raw: unknown): Array<{ label: string; id?: string }> {
  if (!raw) return []
  const items = Array.isArray(raw) ? raw : [raw]
  const out: Array<{ label: string; id?: string }> = []
  for (const item of items) {
    if (!item) continue
    if (typeof item === 'string') {
      out.push({ label: item })
    } else if (typeof item === 'object') {
      const obj = item as Record<string, unknown>
      const base = String(obj.baseName || obj.baseId || '')
      const comp = String(obj.componentName || obj.componentId || '')
      const res = String(obj.resultName || obj.resultId || obj.name || obj.id || '')
      if (base && comp) {
        out.push({ label: `${base} + ${comp}`, id: String(obj.baseId || '') })
      } else if (res) {
        out.push({ label: res, id: String(obj.resultId || obj.id || '') })
      }
    }
  }
  return out
}

// Dynamic option lists
const weaponTiers = computed(() => {
  const set = new Set<number>()
  for (const w of weapons.value) {
    if (typeof w.tier === 'number' && w.tier > 0) set.add(w.tier)
  }
  return Array.from(set).sort((a, b) => a - b)
})

const weaponAmmos = computed(() => {
  const set = new Set<string>()
  for (const w of weapons.value) {
    const label = weaponAmmoText(w)
    if (label) set.add(label)
  }
  return Array.from(set).sort((a, b) => a.localeCompare(b, 'zh-CN'))
})

const zombieWaves = computed(() => {
  const set = new Set<number>()
  for (const z of zombies.value) {
    if (typeof z.waveUnlock === 'number' && z.waveUnlock > 0) {
      set.add(z.waveUnlock)
    }
  }
  return Array.from(set).sort((a, b) => a - b)
})

const trinketSubCategories = computed(() => {
  const set = new Set<string>()
  for (const t of trinkets.value) {
    if (t.subCategory) set.add(t.subCategory)
  }
  return Array.from(set).sort((a, b) => a.localeCompare(b, 'zh-CN'))
})

const trinketTiers = computed(() => {
  const set = new Set<number>()
  for (const t of trinkets.value) {
    if (typeof t.tier === 'number' && t.tier > 0) set.add(t.tier)
  }
  return Array.from(set).sort((a, b) => a - b)
})

const skillTrees = computed(() => {
  const set = new Set<string>()
  for (const s of skills.value) {
    if (s.tree) set.add(s.tree)
  }
  return Array.from(set)
})

const mutationCategories = computed(() => {
  const set = new Set<string>()
  for (const m of mutations.value) {
    if (m.category) set.add(m.category)
  }
  return Array.from(set)
})

// Filtering & Sorting
const normalizedQuery = computed(() => searchQuery.value.trim().toLowerCase())

function matchesTokens(fields: Array<string | number | null | undefined>): boolean {
  const q = normalizedQuery.value
  if (!q) return true
  const tokens = q.split(/\s+/).filter(Boolean)
  const haystack = fields
    .filter((v) => v !== null && v !== undefined && v !== '')
    .map((v) => String(v).toLowerCase())
    .join(' ')
  return tokens.every((tok) => haystack.includes(tok))
}

function sourceSearchText(item: HasSourceInfo): string {
  return getItemSources(item)
    .map((s) => `${s.path} ${s.shortText}`)
    .join(' ')
}

function compareNullableNum(
  a: number | null | undefined,
  b: number | null | undefined,
  dir: 'asc' | 'desc'
) {
  const aValid = typeof a === 'number' && !Number.isNaN(a)
  const bValid = typeof b === 'number' && !Number.isNaN(b)
  if (!aValid && !bValid) return 0
  if (!aValid) return 1
  if (!bValid) return -1
  return dir === 'asc' ? a - b : b - a
}

const filteredWeapons = computed(() => {
  const list = weapons.value.filter((w) => {
    if (weaponCategory.value !== 'all' && (w.category || 'other') !== weaponCategory.value) {
      return false
    }
    if (weaponTier.value !== 'all' && String(w.tier ?? '') !== weaponTier.value) {
      return false
    }
    if (weaponAmmo.value !== 'all' && weaponAmmoText(w) !== weaponAmmo.value) {
      return false
    }
    if (weaponSpecialOnly.value && !hasWeaponSpecial(w)) {
      return false
    }
    const branchText = (w.remantleBranches ?? [])
      .map((b) => [b.name, b.modeChange, b.summary, b.description, ...(b.statChanges ?? [])].join(' '))
      .join(' ')
    const featureText = (w.specialFeatures ?? []).join(' ')
    const modText = (w.modifiers ?? []).map((m) => `${m.label ?? ''} ${m.value ?? ''}`).join(' ')
    return matchesTokens([
      w.id,
      w.name,
      w.nameEn,
      w.subType,
      w.ammoLabel,
      w.ammo,
      w.description,
      sourceSearchText(w),
      branchText,
      featureText,
      modText
    ])
  })

  if (weaponSort.value === 'default') return list
  return [...list].sort((a, b) => {
    switch (weaponSort.value) {
      case 'damage_desc':
        return compareNullableNum(a.damage, b.damage, 'desc')
      case 'dps_desc':
        return compareNullableNum(a.dps, b.dps, 'desc')
      case 'accuracy_asc':
        return compareNullableNum(a.coneMin, b.coneMin, 'asc')
      case 'price_asc':
        return compareNullableNum(a.pointPrice ?? a.worthPrice, b.pointPrice ?? b.worthPrice, 'asc')
      case 'price_desc':
        return compareNullableNum(a.pointPrice ?? a.worthPrice, b.pointPrice ?? b.worthPrice, 'desc')
      case 'tier_asc':
        return compareNullableNum(a.tier, b.tier, 'asc')
      case 'tier_desc':
        return compareNullableNum(a.tier, b.tier, 'desc')
      default:
        return 0
    }
  })
})

const filteredZombies = computed(() => {
  const list = zombies.value.filter((z) => {
    if (zombieCategory.value !== 'all' && (z.category || 'normal') !== zombieCategory.value) {
      return false
    }
    if (zombieWave.value === 'default') {
      if (!z.unlockedByDefault && (z.waveUnlock ?? 0) > 0) return false
    } else if (zombieWave.value !== 'all') {
      if (String(z.waveUnlock ?? '') !== zombieWave.value) return false
    }
    return matchesTokens([
      z.id,
      z.name,
      z.nameEn,
      z.category,
      z.waveLabel,
      z.description,
      z.help,
      z.swep,
      z.baseClass,
      sourceSearchText(z),
      ...(z.traits ?? [])
    ])
  })

  return [...list].sort((a, b) => {
    switch (zombieSort.value) {
      case 'wave_asc': {
        const aw = a.unlockedByDefault ? 0 : (a.waveUnlock ?? 99)
        const bw = b.unlockedByDefault ? 0 : (b.waveUnlock ?? 99)
        return aw - bw || compareNullableNum(a.health, b.health, 'asc')
      }
      case 'health_desc':
        return compareNullableNum(a.health, b.health, 'desc')
      case 'speed_desc':
        return compareNullableNum(a.speed, b.speed, 'desc')
      case 'damage_desc':
        return compareNullableNum(a.attackDamage, b.attackDamage, 'desc')
      case 'points_desc':
        return compareNullableNum(a.points, b.points, 'desc')
      default:
        return 0
    }
  })
})

const filteredDeployables = computed(() => {
  const list = deployables.value.filter((d) => {
    if (deployableCategory.value !== 'all' && (d.category || 'support') !== deployableCategory.value) {
      return false
    }
    if (deployablePackable.value === 'yes' && !d.canPackUp) return false
    if (deployablePackable.value === 'no' && d.canPackUp) return false
    const modText = (d.modifiers ?? [])
      .map((m) => (typeof m === 'string' ? m : `${m.label ?? ''} ${m.value ?? ''}`))
      .join(' ')
    return matchesTokens([
      d.id,
      d.entityClass,
      d.wepClass,
      d.name,
      d.nameEn,
      d.ammoLabel,
      d.description,
      modText,
      sourceSearchText(d)
    ])
  })

  if (deployableSort.value === 'default') return list
  return [...list].sort((a, b) => {
    switch (deployableSort.value) {
      case 'health_desc':
        return compareNullableNum(a.maxHealth, b.maxHealth, 'desc')
      case 'price_asc':
        return compareNullableNum(a.pointPrice ?? a.worthPrice, b.pointPrice ?? b.worthPrice, 'asc')
      case 'price_desc':
        return compareNullableNum(a.pointPrice ?? a.worthPrice, b.pointPrice ?? b.worthPrice, 'desc')
      case 'damage_desc':
        return compareNullableNum(a.damage, b.damage, 'desc')
      case 'range_desc':
        return compareNullableNum(a.range, b.range, 'desc')
      default:
        return 0
    }
  })
})

const filteredTrinkets = computed(() => {
  const list = trinkets.value.filter((t) => {
    if (trinketSubCategory.value !== 'all' && t.subCategory !== trinketSubCategory.value) {
      return false
    }
    if (trinketTier.value !== 'all' && String(t.tier ?? '') !== trinketTier.value) {
      return false
    }
    const modText = (t.modifiers ?? []).map((m) => `${m.label ?? ''} ${m.value ?? ''}`).join(' ')
    return matchesTokens([t.id, t.name, t.subCategory, t.description, modText, sourceSearchText(t)])
  })

  if (trinketSort.value === 'default') return list
  return [...list].sort((a, b) => {
    switch (trinketSort.value) {
      case 'tier_asc':
        return compareNullableNum(a.tier, b.tier, 'asc')
      case 'tier_desc':
        return compareNullableNum(a.tier, b.tier, 'desc')
      case 'points_asc':
        return compareNullableNum(a.pointPrice, b.pointPrice, 'asc')
      case 'worth_asc':
        return compareNullableNum(a.worthPrice, b.worthPrice, 'asc')
      default:
        return 0
    }
  })
})

const filteredRecipes = computed(() => {
  return recipes.value.filter((r) => {
    if (recipeTypeFilter.value !== 'all' && r.resultType !== recipeTypeFilter.value) {
      return false
    }
    return matchesTokens([
      r.resultId,
      r.resultName,
      r.componentId,
      r.componentName,
      r.baseId,
      r.baseName,
      sourceSearchText(r)
    ])
  })
})

const filteredBreakdowns = computed(() => {
  return breakdowns.value.filter((b) =>
    matchesTokens([b.weaponId, b.weaponName, b.resultId, b.resultName, sourceSearchText(b)])
  )
})

const filteredSkills = computed(() => {
  return skills.value.filter((s) => {
    if (skillTreeFilter.value !== 'all' && s.tree !== skillTreeFilter.value) {
      return false
    }
    if (skillRootOnly.value && !s.isRoot) {
      return false
    }
    return matchesTokens([
      s.id,
      s.name,
      s.tree,
      formatTreeLabel(s.tree),
      sourceSearchText(s),
      ...(s.good ?? []),
      ...(s.bad ?? [])
    ])
  })
})

const filteredMutations = computed(() => {
  const list = mutations.value.filter((m) => {
    if (mutationCategory.value !== 'all' && m.category !== mutationCategory.value) {
      return false
    }
    return matchesTokens([m.id, m.name, m.category, m.description, sourceSearchText(m)])
  })

  if (mutationSort.value === 'default') return list
  return [...list].sort((a, b) => {
    if (mutationSort.value === 'price_asc') return compareNullableNum(a.price, b.price, 'asc')
    if (mutationSort.value === 'price_desc') return compareNullableNum(a.price, b.price, 'desc')
    return 0
  })
})

// Active result counter
const currentCounts = computed(() => {
  switch (activeTab.value) {
    case 'weapons':
      return { shown: filteredWeapons.value.length, total: weapons.value.length }
    case 'zombies':
      return { shown: filteredZombies.value.length, total: zombies.value.length }
    case 'deployables':
      return { shown: filteredDeployables.value.length, total: deployables.value.length }
    case 'trinkets':
      if (trinketSubTab.value === 'recipes') {
        return { shown: filteredRecipes.value.length, total: recipes.value.length }
      }
      if (trinketSubTab.value === 'breakdowns') {
        return { shown: filteredBreakdowns.value.length, total: breakdowns.value.length }
      }
      return { shown: filteredTrinkets.value.length, total: trinkets.value.length }
    case 'skills':
      return { shown: filteredSkills.value.length, total: skills.value.length }
    case 'mutations':
      return { shown: filteredMutations.value.length, total: mutations.value.length }
  }
})

const hasActiveFilters = computed(() => {
  if (searchQuery.value.trim()) return true
  switch (activeTab.value) {
    case 'weapons':
      return (
        weaponCategory.value !== 'all' ||
        weaponTier.value !== 'all' ||
        weaponAmmo.value !== 'all' ||
        weaponSpecialOnly.value ||
        weaponSort.value !== 'default'
      )
    case 'zombies':
      return zombieCategory.value !== 'all' || zombieWave.value !== 'all' || zombieSort.value !== 'wave_asc'
    case 'deployables':
      return (
        deployableCategory.value !== 'all' ||
        deployablePackable.value !== 'all' ||
        deployableSort.value !== 'default'
      )
    case 'trinkets':
      if (trinketSubTab.value === 'recipes') return recipeTypeFilter.value !== 'all'
      if (trinketSubTab.value === 'breakdowns') return false
      return (
        trinketSubCategory.value !== 'all' ||
        trinketTier.value !== 'all' ||
        trinketSort.value !== 'default'
      )
    case 'skills':
      return skillTreeFilter.value !== 'all' || skillRootOnly.value
    case 'mutations':
      return mutationCategory.value !== 'all' || mutationSort.value !== 'default'
  }
})

function resetCurrentFilters() {
  searchQuery.value = ''
  switch (activeTab.value) {
    case 'weapons':
      weaponCategory.value = 'all'
      weaponTier.value = 'all'
      weaponAmmo.value = 'all'
      weaponSpecialOnly.value = false
      weaponSort.value = 'default'
      break
    case 'zombies':
      zombieCategory.value = 'all'
      zombieWave.value = 'all'
      zombieSort.value = 'wave_asc'
      break
    case 'deployables':
      deployableCategory.value = 'all'
      deployablePackable.value = 'all'
      deployableSort.value = 'default'
      break
    case 'trinkets':
      trinketSubCategory.value = 'all'
      trinketTier.value = 'all'
      trinketSort.value = 'default'
      recipeTypeFilter.value = 'all'
      break
    case 'skills':
      skillTreeFilter.value = 'all'
      skillRootOnly.value = false
      break
    case 'mutations':
      mutationCategory.value = 'all'
      mutationSort.value = 'default'
      break
  }
}

// Row expand / collapse
function toggleExpand(key: string) {
  expandedKeys.value = {
    ...expandedKeys.value,
    [key]: !expandedKeys.value[key]
  }
}

function isExpanded(key: string) {
  return Boolean(expandedKeys.value[key])
}

// Tab switchers (each user navigation pushes one history entry so Back/mouse side button returns here)
function selectMainTab(nextTab: DatasetTab) {
  if (activeTab.value === nextTab) return
  cancelPendingUrlSync()
  activeTab.value = nextTab
  activeItemId.value = null
  syncUrl('push')
}

function selectTrinketSubTab(nextSub: TrinketSubTab) {
  if (trinketSubTab.value === nextSub) return
  cancelPendingUrlSync()
  trinketSubTab.value = nextSub
  activeItemId.value = null
  syncUrl('push')
}

// Jump helper from crafting / breakdown to target item (batched state + single pushState + scroll to top)
function jumpToItem(targetTab: DatasetTab, queryText: string, expandId?: string) {
  cancelPendingUrlSync()
  isSuppressingUrlSync = true
  try {
    activeTab.value = targetTab
    if (targetTab === 'trinkets') {
      trinketSubTab.value = 'trinkets'
    }
    searchQuery.value = queryText
    activeItemId.value = expandId ?? null
    if (expandId) {
      expandedKeys.value = { ...expandedKeys.value, [`${targetTab}:${expandId}`]: true }
    }
  } finally {
    isSuppressingUrlSync = false
  }
  syncUrl('push')
  if (typeof window !== 'undefined') {
    if (rootEl.value) {
      rootEl.value.scrollIntoView({ behavior: 'smooth', block: 'start' })
    } else {
      window.scrollTo({ top: 0, behavior: 'smooth' })
    }
  }
}

// Copy dev identifier
async function copyId(text: string) {
  if (typeof navigator === 'undefined' || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(text)
    copiedText.value = text
    window.setTimeout(() => {
      if (copiedText.value === text) copiedText.value = null
    }, 1500)
  } catch {
    // ignore clipboard errors
  }
}

// Keyboard navigation for main tablist
function onMainTabKeydown(event: KeyboardEvent) {
  const idx = TABS.findIndex((t) => t.id === activeTab.value)
  if (idx < 0) return
  let nextIdx = idx
  if (event.key === 'ArrowRight') nextIdx = (idx + 1) % TABS.length
  else if (event.key === 'ArrowLeft') nextIdx = (idx - 1 + TABS.length) % TABS.length
  else if (event.key === 'Home') nextIdx = 0
  else if (event.key === 'End') nextIdx = TABS.length - 1
  else return
  event.preventDefault()
  selectMainTab(TABS[nextIdx].id)
}

// URL query & history sync (?mode=player|dev&tab=...&sub=...&q=...&item=...)
const TAB_ALIASES: Record<string, DatasetTab> = {
  weapons: 'weapons',
  weapon: 'weapons',
  zombies: 'zombies',
  zombie: 'zombies',
  deployables: 'deployables',
  deployable: 'deployables',
  trinkets: 'trinkets',
  trinket: 'trinkets',
  recipes: 'trinkets',
  breakdowns: 'trinkets',
  skills: 'skills',
  skill: 'skills',
  mutations: 'mutations',
  mutation: 'mutations'
}

let isSuppressingUrlSync = false
let urlSyncTimer: number | null = null

function cancelPendingUrlSync() {
  if (urlSyncTimer !== null && typeof window !== 'undefined') {
    window.clearTimeout(urlSyncTimer)
    urlSyncTimer = null
  }
}

function buildUrl(): string {
  const params = new URLSearchParams()
  params.set('mode', mode.value)
  params.set('tab', activeTab.value)
  if (activeTab.value === 'trinkets' && trinketSubTab.value !== 'trinkets') {
    params.set('sub', trinketSubTab.value)
  }
  const q = searchQuery.value.trim()
  if (q) params.set('q', q)
  if (activeItemId.value) params.set('item', activeItemId.value)
  const qs = params.toString()
  return `${window.location.pathname}${qs ? `?${qs}` : ''}${window.location.hash}`
}

function syncUrl(historyMode: 'push' | 'replace') {
  if (typeof window === 'undefined' || isSuppressingUrlSync) return
  const nextUrl = buildUrl()
  const currentUrl = `${window.location.pathname}${window.location.search}${window.location.hash}`
  if (nextUrl === currentUrl) return
  const existingState =
    window.history.state && typeof window.history.state === 'object'
      ? (window.history.state as Record<string, unknown>)
      : {}
  if (historyMode === 'push') {
    // Save current scroll position on the leaving entry (matches VitePress router.js)
    window.history.replaceState({ ...existingState, scrollPosition: window.scrollY }, '')
    window.history.pushState({ scrollPosition: 0 }, '', nextUrl)
  } else {
    window.history.replaceState(existingState, '', nextUrl)
  }
}

function readFromUrl(useStorageFallback = true) {
  if (typeof window === 'undefined') return
  cancelPendingUrlSync()
  isSuppressingUrlSync = true
  try {
    const params = new URLSearchParams(window.location.search)

    const rawMode = (params.get('mode') || '').toLowerCase()
    const legacyDev = params.get('dev')
    if (rawMode === 'dev' || rawMode === 'player') {
      setMode(rawMode, true, false)
    } else if (legacyDev === '1') {
      setMode('dev', true, false)
    } else if (useStorageFallback) {
      let saved: string | null = null
      try {
        saved = window.localStorage.getItem(STORAGE_KEY)
      } catch {
        // ignore storage errors
      }
      setMode(saved === 'dev' ? 'dev' : 'player', false, false)
    }

    const rawTab = (params.get('tab') || '').toLowerCase()
    if (rawTab && TAB_ALIASES[rawTab]) {
      activeTab.value = TAB_ALIASES[rawTab]
    } else {
      activeTab.value = 'weapons'
    }

    const sub = params.get('sub')
    if (sub === 'trinkets' || sub === 'recipes' || sub === 'breakdowns') {
      trinketSubTab.value = sub
    } else if (rawTab === 'recipes') {
      trinketSubTab.value = 'recipes'
    } else if (rawTab === 'breakdowns') {
      trinketSubTab.value = 'breakdowns'
    } else {
      trinketSubTab.value = 'trinkets'
    }

    const q = params.get('q')
    searchQuery.value = q ?? ''

    const item = params.get('item')
    activeItemId.value = item || null
    if (item) {
      expandedKeys.value = { ...expandedKeys.value, [`${activeTab.value}:${item}`]: true }
    }
  } finally {
    isSuppressingUrlSync = false
  }
}

watch(
  searchQuery,
  () => {
    if (typeof window === 'undefined' || isSuppressingUrlSync) return
    activeItemId.value = null
    cancelPendingUrlSync()
    urlSyncTimer = window.setTimeout(() => {
      syncUrl('replace')
      urlSyncTimer = null
    }, 180)
  },
  { flush: 'sync' }
)

function onPopState() {
  readFromUrl(false)
}

onMounted(() => {
  readFromUrl(true)
  window.addEventListener('popstate', onPopState)
})

onUnmounted(() => {
  if (typeof window !== 'undefined') {
    window.removeEventListener('popstate', onPopState)
  }
  cancelPendingUrlSync()
})
</script>

<template>
  <div ref="rootEl" class="zsc-de" :data-audience="mode">
    <!-- Tactical Header with Dual-Audience Segmented Switch -->
    <header class="zsc-de-header">
      <div class="zsc-de-title-block">
        <h1>全量游戏数据查询</h1>
        <p class="zsc-de-subtitle">
          <template v-if="isDev">
            开发者版：显示内部类名、继承链与 GitHub 源码文件索引，点击文件名直接跳转对应行号。
          </template>
          <template v-else>
            普通用户版：清爽查阅武器数值与重组改造分支、僵尸血量波次、放置物耐久、饰品合成与技能树词条。
          </template>
        </p>
      </div>

      <div
        class="zsc-mode-segment"
        role="tablist"
        aria-label="切换查看版本"
        @keydown="onModeKeydown"
      >
        <button
          type="button"
          role="tab"
          class="zsc-mode-btn"
          :class="{ 'is-active': mode === 'player' }"
          :aria-selected="mode === 'player'"
          @click="setMode('player')"
        >
          普通用户版
        </button>
        <button
          type="button"
          role="tab"
          class="zsc-mode-btn"
          :class="{ 'is-active': mode === 'dev' }"
          :aria-selected="mode === 'dev'"
          @click="setMode('dev')"
        >
          开发者版
        </button>
      </div>
    </header>

    <!-- Compact Metadata Bar -->
    <section class="zsc-de-metabar" aria-label="扫描元数据">
      <dl class="zsc-de-meta-list">
        <div class="zsc-de-meta-item">
          <dt>最后扫描</dt>
          <dd class="zsc-num">{{ formatDateTime(meta.generatedAt) }}</dd>
        </div>
        <div class="zsc-de-meta-item">
          <dt>触发方式</dt>
          <dd>{{ formatTrigger(meta.trigger) }}</dd>
        </div>
        <div class="zsc-de-meta-item">
          <dt>自动更新</dt>
          <dd class="zsc-num">每 {{ meta.intervalHours || 24 }} 小时自动扫描</dd>
        </div>
        <div class="zsc-de-meta-item">
          <dt>收录条目</dt>
          <dd class="zsc-num">
            共 {{ totalEntryCount }} 条
            <span v-if="isDev && meta.sourceFileCount" class="zsc-de-meta-muted">
              （{{ meta.sourceFileCount }} 个源文件{{ meta.durationMs ? ` · ${meta.durationMs}ms` : '' }}）
            </span>
          </dd>
        </div>
        <div v-if="isDev" class="zsc-de-meta-item">
          <dt>源码仓库</dt>
          <dd>
            <a
              class="zsc-source-link"
              :href="`https://github.com/${repoSlug}/tree/${repoBranch}`"
              target="_blank"
              rel="noopener noreferrer"
            >
              {{ repoSlug }}@{{ repoBranch }} ↗
            </a>
          </dd>
        </div>
      </dl>
    </section>

    <!-- Search + 6-Dataset Segmented Tablist -->
    <section class="zsc-de-nav-bar" aria-label="数据集切换与全局搜索">
      <div
        class="zsc-de-tabs"
        role="tablist"
        aria-label="选择游戏数据集"
        @keydown="onMainTabKeydown"
      >
        <button
          v-for="tab in TABS"
          :id="`zsc-tab-${tab.id}`"
          :key="tab.id"
          type="button"
          role="tab"
          class="zsc-de-tab"
          :class="{ 'is-active': activeTab === tab.id }"
          :aria-selected="activeTab === tab.id"
          :aria-controls="`zsc-panel-${tab.id}`"
          @click="selectMainTab(tab.id)"
        >
          <span>{{ tab.label }}</span>
          <span class="zsc-de-tab-count zsc-num">{{ tabCounts[tab.id] }}</span>
        </button>
      </div>

      <div class="zsc-de-search-wrap">
        <label class="sr-only" for="zsc-de-search">实时搜索当前数据集</label>
        <input
          id="zsc-de-search"
          v-model="searchQuery"
          type="search"
          class="zsc-de-search-input"
          :placeholder="
            isDev
              ? '搜索名称、weapon_zs_* / prop_* / SKILL_*、文件名或描述'
              : '搜索名称、重组特性、弹药或描述（支持空格多关键词）'
          "
        />
        <button
          v-if="searchQuery"
          type="button"
          class="zsc-de-search-clear"
          aria-label="清空搜索"
          @click="searchQuery = ''"
        >
          ×
        </button>
      </div>
    </section>

    <!-- Dataset Filters & Result Summary -->
    <section class="zsc-de-toolbar" aria-label="筛选与排序">
      <!-- Weapons Filters -->
      <div v-if="activeTab === 'weapons'" class="zsc-de-controls">
        <label class="zsc-field">
          <span class="zsc-field-label">分类</span>
          <select v-model="weaponCategory" class="zsc-select">
            <option value="all">全部分类</option>
            <option value="gun">枪械</option>
            <option value="melee">近战</option>
            <option value="tool">工具</option>
            <option value="other">其他</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">等级</span>
          <select v-model="weaponTier" class="zsc-select">
            <option value="all">全部 Tier</option>
            <option v-for="t in weaponTiers" :key="t" :value="String(t)">Tier {{ t }}</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">弹药口径</span>
          <select v-model="weaponAmmo" class="zsc-select">
            <option value="all">全部弹药</option>
            <option v-for="ammo in weaponAmmos" :key="ammo" :value="ammo">{{ ammo }}</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">排序</span>
          <select v-model="weaponSort" class="zsc-select">
            <option value="default">默认排序</option>
            <option value="damage_desc">伤害（高 → 低）</option>
            <option value="dps_desc">DPS（高 → 低）</option>
            <option value="accuracy_asc">精度（散布越小越准）</option>
            <option value="price_asc">点数价格（低 → 高）</option>
            <option value="price_desc">点数价格（高 → 低）</option>
            <option value="tier_asc">等级（低 → 高）</option>
            <option value="tier_desc">等级（高 → 低）</option>
          </select>
        </label>

        <label class="zsc-check">
          <input v-model="weaponSpecialOnly" type="checkbox" />
          <span>仅看含重组分支 / 特殊功能</span>
        </label>
      </div>

      <!-- Zombies Filters -->
      <div v-else-if="activeTab === 'zombies'" class="zsc-de-controls">
        <label class="zsc-field">
          <span class="zsc-field-label">分类</span>
          <select v-model="zombieCategory" class="zsc-select">
            <option value="all">全部分类</option>
            <option value="normal">普通</option>
            <option value="miniboss">迷你 BOSS</option>
            <option value="boss">BOSS</option>
            <option value="superboss">超级 BOSS</option>
            <option value="hidden">隐藏</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">解锁波次</span>
          <select v-model="zombieWave" class="zsc-select">
            <option value="all">全部波次</option>
            <option value="default">默认解锁</option>
            <option v-for="w in zombieWaves" :key="w" :value="String(w)">第 {{ w }} 波</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">排序</span>
          <select v-model="zombieSort" class="zsc-select">
            <option value="wave_asc">解锁波次（低 → 高）</option>
            <option value="health_desc">生命值（高 → 低）</option>
            <option value="speed_desc">移速（高 → 低）</option>
            <option value="damage_desc">攻击伤害（高 → 低）</option>
            <option value="points_desc">击杀点数（高 → 低）</option>
          </select>
        </label>
      </div>

      <!-- Deployables Filters -->
      <div v-else-if="activeTab === 'deployables'" class="zsc-de-controls">
        <label class="zsc-field">
          <span class="zsc-field-label">分类</span>
          <select v-model="deployableCategory" class="zsc-select">
            <option value="all">全部分类</option>
            <option value="turret">炮塔</option>
            <option value="support">补给与功能</option>
            <option value="drone_trap">无人机与陷阱</option>
            <option value="barricade">路障</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">打包属性</span>
          <select v-model="deployablePackable" class="zsc-select">
            <option value="all">全部</option>
            <option value="yes">仅可打包回收</option>
            <option value="no">不可打包</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">排序</span>
          <select v-model="deployableSort" class="zsc-select">
            <option value="default">默认排序</option>
            <option value="health_desc">最大耐久（高 → 低）</option>
            <option value="price_asc">价格（低 → 高）</option>
            <option value="price_desc">价格（高 → 低）</option>
            <option value="damage_desc">伤害（高 → 低）</option>
            <option value="range_desc">射程（高 → 低）</option>
          </select>
        </label>
      </div>

      <!-- Trinkets & Crafting Filters -->
      <div v-else-if="activeTab === 'trinkets'" class="zsc-de-controls">
        <div class="zsc-sub-segment" role="tablist" aria-label="饰品与合成视图切换">
          <button
            type="button"
            role="tab"
            class="zsc-sub-btn"
            :class="{ 'is-active': trinketSubTab === 'trinkets' }"
            :aria-selected="trinketSubTab === 'trinkets'"
            @click="selectTrinketSubTab('trinkets')"
          >
            饰品列表 <span class="zsc-num">({{ trinkets.length }})</span>
          </button>
          <button
            type="button"
            role="tab"
            class="zsc-sub-btn"
            :class="{ 'is-active': trinketSubTab === 'recipes' }"
            :aria-selected="trinketSubTab === 'recipes'"
            @click="selectTrinketSubTab('recipes')"
          >
            合成配方 <span class="zsc-num">({{ recipes.length }})</span>
          </button>
          <button
            type="button"
            role="tab"
            class="zsc-sub-btn"
            :class="{ 'is-active': trinketSubTab === 'breakdowns' }"
            :aria-selected="trinketSubTab === 'breakdowns'"
            @click="selectTrinketSubTab('breakdowns')"
          >
            分解配方 <span class="zsc-num">({{ breakdowns.length }})</span>
          </button>
        </div>

        <template v-if="trinketSubTab === 'trinkets'">
          <label v-if="trinketSubCategories.length > 0" class="zsc-field">
            <span class="zsc-field-label">子分类</span>
            <select v-model="trinketSubCategory" class="zsc-select">
              <option value="all">全部子分类</option>
              <option v-for="sc in trinketSubCategories" :key="sc" :value="sc">{{ sc }}</option>
            </select>
          </label>

          <label v-if="trinketTiers.length > 0" class="zsc-field">
            <span class="zsc-field-label">等级</span>
            <select v-model="trinketTier" class="zsc-select">
              <option value="all">全部 Tier</option>
              <option v-for="t in trinketTiers" :key="t" :value="String(t)">Tier {{ t }}</option>
            </select>
          </label>

          <label class="zsc-field">
            <span class="zsc-field-label">排序</span>
            <select v-model="trinketSort" class="zsc-select">
              <option value="default">默认排序</option>
              <option value="tier_asc">等级（低 → 高）</option>
              <option value="tier_desc">等级（高 → 低）</option>
              <option value="points_asc">点数价格（低 → 高）</option>
              <option value="worth_asc">开局预算（低 → 高）</option>
            </select>
          </label>
        </template>

        <template v-else-if="trinketSubTab === 'recipes'">
          <label class="zsc-field">
            <span class="zsc-field-label">产物类型</span>
            <select v-model="recipeTypeFilter" class="zsc-select">
              <option value="all">全部产物</option>
              <option value="weapon">武器</option>
              <option value="trinket">饰品</option>
            </select>
          </label>
        </template>
      </div>

      <!-- Skills Filters -->
      <div v-else-if="activeTab === 'skills'" class="zsc-de-controls">
        <label class="zsc-field">
          <span class="zsc-field-label">技能树分支</span>
          <select v-model="skillTreeFilter" class="zsc-select">
            <option value="all">全部 6 大分支</option>
            <option v-for="tree in skillTrees" :key="tree" :value="tree">
              {{ formatTreeLabel(tree) }}
            </option>
          </select>
        </label>

        <label class="zsc-check">
          <input v-model="skillRootOnly" type="checkbox" />
          <span>仅看根节点</span>
        </label>
      </div>

      <!-- Mutations Filters -->
      <div v-else-if="activeTab === 'mutations'" class="zsc-de-controls">
        <label class="zsc-field">
          <span class="zsc-field-label">分类</span>
          <select v-model="mutationCategory" class="zsc-select">
            <option value="all">全部分类</option>
            <option v-for="cat in mutationCategories" :key="cat" :value="cat">{{ cat }}</option>
          </select>
        </label>

        <label class="zsc-field">
          <span class="zsc-field-label">排序</span>
          <select v-model="mutationSort" class="zsc-select">
            <option value="default">默认排序</option>
            <option value="price_asc">价格（低 → 高）</option>
            <option value="price_desc">价格（高 → 低）</option>
          </select>
        </label>
      </div>

      <div class="zsc-de-result-bar">
        <span class="zsc-num">
          显示 <strong>{{ currentCounts.shown }}</strong> / {{ currentCounts.total }} 条
        </span>
        <button
          v-if="hasActiveFilters"
          type="button"
          class="zsc-reset-btn"
          @click="resetCurrentFilters"
        >
          重置筛选
        </button>
      </div>
    </section>

    <!-- ================================================================
         PANEL 1: WEAPONS
         ================================================================ -->
    <section
      v-if="activeTab === 'weapons'"
      id="zsc-panel-weapons"
      role="tabpanel"
      aria-labelledby="zsc-tab-weapons"
      class="zsc-de-panel"
    >
      <div class="zsc-table-head zsc-cols-weapons" aria-hidden="true">
        <span>武器名称</span>
        <span>分类 / Tier</span>
        <span class="zsc-align-right">单发伤害</span>
        <span class="zsc-align-right">DPS</span>
        <span class="zsc-align-right">最小散布</span>
        <span class="zsc-align-right">点数 / 预算</span>
        <span>弹药 / 特性</span>
      </div>

      <div v-if="filteredWeapons.length === 0" class="zsc-empty">
        没有找到符合条件的武器，可尝试放宽筛选或重置条件。
      </div>

      <div v-else class="zsc-list" role="list">
        <article
          v-for="w in filteredWeapons"
          :key="w.id"
          class="zsc-row"
          :class="{ 'is-expanded': isExpanded(`weapons:${w.id}`) }"
          role="listitem"
        >
          <button
            type="button"
            class="zsc-row-summary zsc-cols-weapons"
            :aria-expanded="isExpanded(`weapons:${w.id}`)"
            @click="toggleExpand(`weapons:${w.id}`)"
          >
            <div class="zsc-cell-primary">
              <span class="zsc-caret" aria-hidden="true">▸</span>
              <div class="zsc-name-stack">
                <span class="zsc-item-name">{{ w.name || w.id }}</span>
                <code v-if="isDev" class="zsc-dev-inline">{{ w.id }}</code>
              </div>
            </div>

            <div class="zsc-cell-meta">
              <span>{{ WEAPON_CAT_LABELS[w.category || 'other'] || w.category || '其他' }}</span>
              <span v-if="w.tier" class="zsc-tier-tag zsc-num">T{{ w.tier }}</span>
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="伤害">
              <template v-if="w.damage !== null && w.damage !== undefined">
                {{ formatFloat(w.damage, 1) }}<span v-if="w.numShots && w.numShots > 1" class="zsc-metric-sub">×{{ w.numShots }}</span>
              </template>
              <template v-else>—</template>
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="DPS">
              {{ formatNum(w.dps, 0) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="散布">
              {{ formatFloat(w.coneMin, 2) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="价格">
              {{ formatPrice(w.pointPrice, w.worthPrice) }}
            </div>

            <div class="zsc-cell-tags">
              <span v-if="weaponAmmoText(w)" class="zsc-muted-text">{{ weaponAmmoText(w) }}</span>
              <span
                v-if="(w.remantleBranches?.length ?? 0) > 0"
                class="zsc-accent-marker zsc-num"
              >
                重组 ×{{ w.remantleBranches?.length }}
              </span>
              <span
                v-else-if="(w.specialFeatures?.length ?? 0) > 0"
                class="zsc-subtle-marker"
              >
                特殊机制
              </span>
            </div>
          </button>

          <!-- Dev Row-Level File Index Bar (valid sibling outside button) -->
          <div v-if="isDev && getItemSources(w).length > 0" class="zsc-row-filebar">
            <span class="zsc-filebar-label">文件索引</span>
            <a
              v-for="(src, idx) in getItemSources(w)"
              :key="idx"
              class="zsc-file-chip"
              :href="src.url"
              target="_blank"
              rel="noopener noreferrer"
              :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
            >
              <span class="zsc-file-chip-tag">{{ src.label }}</span>
              <code>{{ src.shortText }}</code>
              <span aria-hidden="true">↗</span>
            </a>
          </div>

          <!-- Expanded Weapon Detail -->
          <div v-if="isExpanded(`weapons:${w.id}`)" class="zsc-detail">
            <p v-if="w.description" class="zsc-detail-desc">{{ w.description }}</p>

            <!-- Core Combat Parameters -->
            <dl class="zsc-stat-grid">
              <div class="zsc-stat">
                <dt>单发伤害</dt>
                <dd class="zsc-num">
                  {{ formatFloat(w.damage, 2) }}
                  <span v-if="w.numShots && w.numShots > 1">（每发 {{ w.numShots }} 弹丸）</span>
                </dd>
              </div>
              <div class="zsc-stat">
                <dt>理论 DPS</dt>
                <dd class="zsc-num">{{ formatFloat(w.dps, 1) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>射击 / 挥击间隔</dt>
                <dd class="zsc-num">{{ formatFloat(w.delay, 3, ' 秒') }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>弹匣容量</dt>
                <dd class="zsc-num">{{ w.clipSize && w.clipSize > 0 ? w.clipSize : '—' }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>弹药口径</dt>
                <dd>{{ weaponAmmoText(w) || '—' }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>散布范围（最小–最大）</dt>
                <dd class="zsc-num">
                  <template v-if="w.coneMin !== null && w.coneMin !== undefined">
                    {{ formatFloat(w.coneMin, 2) }} – {{ formatFloat(w.coneMax, 2) }}
                  </template>
                  <template v-else>—</template>
                </dd>
              </div>
              <div class="zsc-stat">
                <dt>射击模式</dt>
                <dd>
                  <template v-if="w.burstShots && w.burstShots > 1">{{ w.burstShots }} 连发点射</template>
                  <template v-else-if="w.automatic === true">全自动</template>
                  <template v-else-if="w.automatic === false">半自动 / 单发</template>
                  <template v-else>—</template>
                </dd>
              </div>
              <div class="zsc-stat">
                <dt>持枪移速</dt>
                <dd class="zsc-num">{{ formatNum(w.walkSpeed, 0) }}</dd>
              </div>
              <div v-if="w.meleeRange" class="zsc-stat">
                <dt>近战范围 / 判定</dt>
                <dd class="zsc-num">
                  {{ formatFloat(w.meleeRange, 1) }}
                  <span v-if="w.meleeSize"> / 半径 {{ formatFloat(w.meleeSize, 1) }}</span>
                </dd>
              </div>
              <div v-if="w.meleeKnockback" class="zsc-stat">
                <dt>近战击退</dt>
                <dd class="zsc-num">{{ formatFloat(w.meleeKnockback, 1) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>军械库点数 / 开局预算</dt>
                <dd class="zsc-num">{{ formatPrice(w.pointPrice, w.worthPrice) }}</dd>
              </div>
              <div v-if="w.maxStock" class="zsc-stat">
                <dt>商店限购库存</dt>
                <dd class="zsc-num">{{ w.maxStock }}</dd>
              </div>
              <div v-if="w.allowQuality !== null && w.allowQuality !== undefined" class="zsc-stat">
                <dt>重组品质强化</dt>
                <dd>{{ w.allowQuality ? '支持强化' : '不可强化' }}</dd>
              </div>
              <div v-if="w.skillRequirement" class="zsc-stat">
                <dt>前置技能</dt>
                <dd>{{ skillNameById.get(w.skillRequirement) || w.skillRequirement }}</dd>
              </div>
            </dl>

            <!-- Special Features -->
            <div v-if="(w.specialFeatures?.length ?? 0) > 0" class="zsc-detail-block">
              <h3 class="zsc-detail-heading">特殊机制与玩法特点</h3>
              <ul class="zsc-plain-list">
                <li v-for="(feat, i) in w.specialFeatures" :key="i">{{ feat }}</li>
              </ul>
            </div>

            <!-- Highlighted Remantle Branches -->
            <div
              v-if="(w.remantleBranches?.length ?? 0) > 0"
              class="zsc-detail-block zsc-remantle-section"
            >
              <h3 class="zsc-detail-heading">
                重组改造分支
                <span class="zsc-detail-subcount zsc-num">（共 {{ w.remantleBranches?.length }} 条分支）</span>
              </h3>
              <div class="zsc-remantle-list">
                <div
                  v-for="branch in w.remantleBranches"
                  :key="branch.index"
                  class="zsc-remantle-item"
                >
                  <div class="zsc-remantle-head">
                    <span class="zsc-remantle-idx zsc-num">分支 {{ branch.index }}</span>
                    <strong class="zsc-remantle-name">{{ branch.name || `分支 ${branch.index}` }}</strong>
                    <span v-if="branch.modeChange" class="zsc-mode-change">
                      {{ branch.modeChange }}
                    </span>
                  </div>
                  <p v-if="branch.summary" class="zsc-remantle-summary">
                    {{ branch.summary }}
                  </p>
                  <ul v-if="(branch.statChanges?.length ?? 0) > 0" class="zsc-stat-change-list">
                    <li v-for="(sc, idx) in branch.statChanges" :key="idx" class="zsc-num">
                      {{ sc }}
                    </li>
                  </ul>
                  <p v-if="branch.description" class="zsc-remantle-orig">
                    游戏原描述：{{ branch.description }}
                  </p>
                  <p
                    v-if="formatBranchNewNames(branch.newNames).length > 0"
                    class="zsc-remantle-names"
                  >
                    强化命名：{{ formatBranchNewNames(branch.newNames).join(' · ') }}
                  </p>
                </div>
              </div>
            </div>

            <!-- Quality / Weapon Modifiers -->
            <div v-if="(w.modifiers?.length ?? 0) > 0" class="zsc-detail-block">
              <h3 class="zsc-detail-heading">强化与属性词条</h3>
              <ul class="zsc-mod-list">
                <li v-for="(mod, idx) in w.modifiers" :key="idx" class="zsc-mod-item">
                  <span class="zsc-mod-label">{{ mod.label || mod.key }}</span>
                  <span v-if="mod.value !== undefined && mod.value !== null && mod.value !== ''" class="zsc-mod-val zsc-num">
                    {{ mod.value }}
                  </span>
                  <span v-if="mod.minQuality" class="zsc-mod-qual zsc-num">
                    品质 +{{ mod.minQuality }} 起
                  </span>
                </li>
              </ul>
            </div>

            <!-- Craft & Breakdown Chains -->
            <div
              v-if="
                normalizeCraftEntries(w.craftFrom).length > 0 ||
                normalizeCraftEntries(w.breakdownTo).length > 0 ||
                (recipesByResultId.get(w.id)?.length ?? 0) > 0 ||
                (recipesUsingBaseId.get(w.id)?.length ?? 0) > 0 ||
                (breakdownsByWeaponId.get(w.id)?.length ?? 0) > 0
              "
              class="zsc-detail-block"
            >
              <h3 class="zsc-detail-heading">合成与分解链路</h3>
              <div class="zsc-chain-list">
                <div
                  v-for="(r, idx) in recipesByResultId.get(w.id) || []"
                  :key="`rc-${idx}`"
                  class="zsc-chain-row"
                >
                  <span class="zsc-chain-tag">合成来源</span>
                  <span>
                    {{ r.baseName || r.baseId }} + {{ r.componentName || r.componentId }} →
                    <strong>{{ r.resultName || w.name }}</strong>
                  </span>
                </div>
                <template v-if="!(recipesByResultId.get(w.id)?.length)">
                  <div
                    v-for="(c, idx) in normalizeCraftEntries(w.craftFrom)"
                    :key="`cf-${idx}`"
                    class="zsc-chain-row"
                  >
                    <span class="zsc-chain-tag">合成来源</span>
                    <span>{{ c.label }}</span>
                  </div>
                </template>
                <div
                  v-for="(r, idx) in recipesUsingBaseId.get(w.id) || []"
                  :key="`rb-${idx}`"
                  class="zsc-chain-row"
                >
                  <span class="zsc-chain-tag">可合成为</span>
                  <span>
                    + {{ r.componentName || r.componentId }} →
                    <button
                      type="button"
                      class="zsc-inline-jump"
                      @click="
                        jumpToItem(
                          r.resultType === 'trinket' ? 'trinkets' : 'weapons',
                          r.resultName || r.resultId,
                          r.resultId
                        )
                      "
                    >
                      {{ r.resultName || r.resultId }}
                    </button>
                  </span>
                </div>
                <div
                  v-for="(b, idx) in breakdownsByWeaponId.get(w.id) || []"
                  :key="`bd-${idx}`"
                  class="zsc-chain-row"
                >
                  <span class="zsc-chain-tag">分解产物</span>
                  <span>{{ b.resultName || b.resultId }}</span>
                </div>
                <template v-if="!(breakdownsByWeaponId.get(w.id)?.length)">
                  <div
                    v-for="(b, idx) in normalizeCraftEntries(w.breakdownTo)"
                    :key="`bt-${idx}`"
                    class="zsc-chain-row"
                  >
                    <span class="zsc-chain-tag">分解产物</span>
                    <span>{{ b.label }}</span>
                  </div>
                </template>
              </div>
            </div>

            <!-- Developer Info & GitHub File Index -->
            <div v-if="isDev" class="zsc-dev-panel">
              <div class="zsc-dev-kv-row">
                <div class="zsc-dev-kv">
                  <span>Class ID</span>
                  <button type="button" class="zsc-code-btn" @click="copyId(w.id)">
                    <code>{{ w.id }}</code>
                    <span class="zsc-copy-hint">{{ copiedText === w.id ? '已复制' : '复制' }}</span>
                  </button>
                </div>
                <div v-if="w.nameEn" class="zsc-dev-kv">
                  <span>English Name</span>
                  <code>{{ w.nameEn }}</code>
                </div>
                <div v-if="w.subType" class="zsc-dev-kv">
                  <span>SubType</span>
                  <code>{{ w.subType }}</code>
                </div>
                <div v-if="w.ammo" class="zsc-dev-kv">
                  <span>Ammo Type</span>
                  <code>{{ w.ammo }}</code>
                </div>
                <div v-if="w.skillRequirement" class="zsc-dev-kv">
                  <span>Skill Req</span>
                  <code>{{ w.skillRequirement }}</code>
                </div>
              </div>

              <div v-if="getItemSources(w).length > 0" class="zsc-dev-sources">
                <span class="zsc-dev-sources-title">文件索引（GitHub 源码）</span>
                <ul class="zsc-dev-source-list">
                  <li v-for="(src, idx) in getItemSources(w)" :key="idx">
                    <span class="zsc-file-chip-tag">{{ src.label }}</span>
                    <a
                      class="zsc-source-link"
                      :href="src.url"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      <code>{{ src.path }}<template v-if="src.line">:{{ src.line }}</template></code>
                      <span aria-hidden="true"> ↗</span>
                    </a>
                  </li>
                </ul>
              </div>
            </div>
          </div>
        </article>
      </div>
    </section>

    <!-- ================================================================
         PANEL 2: ZOMBIES
         ================================================================ -->
    <section
      v-else-if="activeTab === 'zombies'"
      id="zsc-panel-zombies"
      role="tabpanel"
      aria-labelledby="zsc-tab-zombies"
      class="zsc-de-panel"
    >
      <div class="zsc-table-head zsc-cols-zombies" aria-hidden="true">
        <span>僵尸职业</span>
        <span>分类</span>
        <span>解锁波次</span>
        <span class="zsc-align-right">生命值</span>
        <span class="zsc-align-right">移速</span>
        <span class="zsc-align-right">攻击伤害</span>
        <span class="zsc-align-right">击杀点数</span>
      </div>

      <div v-if="filteredZombies.length === 0" class="zsc-empty">
        没有找到符合条件的僵尸职业。
      </div>

      <div v-else class="zsc-list" role="list">
        <article
          v-for="z in filteredZombies"
          :key="z.id"
          class="zsc-row"
          :class="{ 'is-expanded': isExpanded(`zombies:${z.id}`) }"
          role="listitem"
        >
          <button
            type="button"
            class="zsc-row-summary zsc-cols-zombies"
            :aria-expanded="isExpanded(`zombies:${z.id}`)"
            @click="toggleExpand(`zombies:${z.id}`)"
          >
            <div class="zsc-cell-primary">
              <span class="zsc-caret" aria-hidden="true">▸</span>
              <div class="zsc-name-stack">
                <span class="zsc-item-name">{{ z.name || z.id }}</span>
                <code v-if="isDev" class="zsc-dev-inline">
                  {{ z.id }}<template v-if="z.baseClass"> ← {{ z.baseClass }}</template>
                </code>
              </div>
            </div>

            <div class="zsc-cell-meta">
              <span :class="{ 'zsc-accent-marker': z.category === 'boss' || z.category === 'superboss' }">
                {{ ZOMBIE_CAT_LABELS[z.category || 'normal'] || z.category || '普通' }}
              </span>
            </div>

            <div class="zsc-cell-metric zsc-num" data-label="波次">
              {{ formatZombieWave(z) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="生命">
              {{ formatNum(z.health, 0) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="移速">
              {{ formatNum(z.speed, 0) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="攻击">
              {{ formatFloat(z.attackDamage, 1) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="点数">
              {{ formatFloat(z.points, 1) }}
            </div>
          </button>

          <div v-if="isDev && getItemSources(z).length > 0" class="zsc-row-filebar">
            <span class="zsc-filebar-label">文件索引</span>
            <a
              v-for="(src, idx) in getItemSources(z)"
              :key="idx"
              class="zsc-file-chip"
              :href="src.url"
              target="_blank"
              rel="noopener noreferrer"
              :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
            >
              <span class="zsc-file-chip-tag">{{ src.label }}</span>
              <code>{{ src.shortText }}</code>
              <span aria-hidden="true">↗</span>
            </a>
          </div>

          <div v-if="isExpanded(`zombies:${z.id}`)" class="zsc-detail">
            <p v-if="z.description" class="zsc-detail-desc">{{ z.description }}</p>

            <dl class="zsc-stat-grid">
              <div class="zsc-stat">
                <dt>解锁波次</dt>
                <dd class="zsc-num">{{ formatZombieWave(z) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>生命值</dt>
                <dd class="zsc-num">{{ formatNum(z.health, 0) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>移动速度</dt>
                <dd class="zsc-num">{{ formatNum(z.speed, 0) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>攻击伤害</dt>
                <dd class="zsc-num">{{ formatFloat(z.attackDamage, 1) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>攻击间隔</dt>
                <dd class="zsc-num">{{ formatFloat(z.attackDelay, 2, ' 秒') }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>攻击距离</dt>
                <dd class="zsc-num">{{ formatFloat(z.attackRange, 1) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>击杀点数</dt>
                <dd class="zsc-num">{{ formatFloat(z.points, 1) }}</dd>
              </div>
              <div v-if="z.knockbackScale !== null && z.knockbackScale !== undefined" class="zsc-stat">
                <dt>受击击退倍率</dt>
                <dd class="zsc-num">{{ formatFloat(z.knockbackScale, 2, '×') }}</dd>
              </div>
              <div v-if="z.fearPerInstance" class="zsc-stat">
                <dt>恐惧值</dt>
                <dd class="zsc-num">{{ formatFloat(z.fearPerInstance, 2) }}</dd>
              </div>
              <div v-if="z.infliction" class="zsc-stat">
                <dt>感染度需求</dt>
                <dd class="zsc-num">{{ formatFloat(z.infliction * 100, 0, '%') }}</dd>
              </div>
              <div v-if="z.betterVersion" class="zsc-stat">
                <dt>进阶职业</dt>
                <dd>{{ z.betterVersion }}</dd>
              </div>
            </dl>

            <div v-if="(z.traits?.length ?? 0) > 0" class="zsc-detail-block">
              <h3 class="zsc-detail-heading">职业特性</h3>
              <ul class="zsc-plain-list">
                <li v-for="(trait, idx) in z.traits" :key="idx">{{ trait }}</li>
              </ul>
            </div>

            <div v-if="z.help" class="zsc-detail-block zsc-help-callout">
              <h3 class="zsc-detail-heading">操作提示</h3>
              <p class="zsc-help-text">{{ z.help }}</p>
            </div>

            <div v-if="isDev" class="zsc-dev-panel">
              <div class="zsc-dev-kv-row">
                <div class="zsc-dev-kv">
                  <span>Class ID</span>
                  <button type="button" class="zsc-code-btn" @click="copyId(z.id)">
                    <code>{{ z.id }}</code>
                    <span class="zsc-copy-hint">{{ copiedText === z.id ? '已复制' : '复制' }}</span>
                  </button>
                </div>
                <div v-if="z.nameEn" class="zsc-dev-kv">
                  <span>English Name</span>
                  <code>{{ z.nameEn }}</code>
                </div>
                <div v-if="z.baseClass" class="zsc-dev-kv">
                  <span>CLASS.Base</span>
                  <code>{{ z.baseClass }}</code>
                </div>
                <div v-if="z.swep" class="zsc-dev-kv">
                  <span>SWEP</span>
                  <code>{{ z.swep }}</code>
                </div>
                <div v-if="z.waveRaw !== null && z.waveRaw !== undefined" class="zsc-dev-kv">
                  <span>Wave Raw</span>
                  <code>{{ z.waveRaw }}</code>
                </div>
              </div>

              <div v-if="getItemSources(z).length > 0" class="zsc-dev-sources">
                <span class="zsc-dev-sources-title">文件索引（GitHub 源码）</span>
                <ul class="zsc-dev-source-list">
                  <li v-for="(src, idx) in getItemSources(z)" :key="idx">
                    <span class="zsc-file-chip-tag">{{ src.label }}</span>
                    <a
                      class="zsc-source-link"
                      :href="src.url"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      <code>{{ src.path }}<template v-if="src.line">:{{ src.line }}</template></code>
                      <span aria-hidden="true"> ↗</span>
                    </a>
                  </li>
                </ul>
              </div>
            </div>
          </div>
        </article>
      </div>
    </section>

    <!-- ================================================================
         PANEL 3: DEPLOYABLES
         ================================================================ -->
    <section
      v-else-if="activeTab === 'deployables'"
      id="zsc-panel-deployables"
      role="tabpanel"
      aria-labelledby="zsc-tab-deployables"
      class="zsc-de-panel"
    >
      <div class="zsc-table-head zsc-cols-deployables" aria-hidden="true">
        <span>放置物名称</span>
        <span>分类</span>
        <span class="zsc-align-right">最大耐久</span>
        <span class="zsc-align-right">价格</span>
        <span class="zsc-align-right">伤害 / 治疗</span>
        <span class="zsc-align-right">射程</span>
        <span>打包</span>
      </div>

      <div v-if="filteredDeployables.length === 0" class="zsc-empty">
        没有找到符合条件的放置物。
      </div>

      <div v-else class="zsc-list" role="list">
        <article
          v-for="d in filteredDeployables"
          :key="d.id"
          class="zsc-row"
          :class="{ 'is-expanded': isExpanded(`deployables:${d.id}`) }"
          role="listitem"
        >
          <button
            type="button"
            class="zsc-row-summary zsc-cols-deployables"
            :aria-expanded="isExpanded(`deployables:${d.id}`)"
            @click="toggleExpand(`deployables:${d.id}`)"
          >
            <div class="zsc-cell-primary">
              <span class="zsc-caret" aria-hidden="true">▸</span>
              <div class="zsc-name-stack">
                <span class="zsc-item-name">{{ d.name || d.id }}</span>
                <code v-if="isDev" class="zsc-dev-inline">{{ d.entityClass || d.id }}</code>
              </div>
            </div>

            <div class="zsc-cell-meta">
              <span>{{ DEPLOYABLE_CAT_LABELS[d.category || 'support'] || d.category || '功能' }}</span>
              <span v-if="d.tier" class="zsc-tier-tag zsc-num">T{{ d.tier }}</span>
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="耐久">
              {{ formatNum(d.maxHealth, 0) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="价格">
              {{ formatPrice(d.pointPrice, d.worthPrice) }}
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="伤害/治疗">
              <template v-if="d.damage">{{ formatFloat(d.damage, 1) }} 伤</template>
              <template v-else-if="d.healValue">+{{ formatFloat(d.healValue, 1) }} 疗</template>
              <template v-else>—</template>
            </div>

            <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="射程">
              {{ formatNum(d.range, 0) }}
            </div>

            <div class="zsc-cell-tags">
              <span v-if="d.canPackUp" class="zsc-subtle-marker">可打包</span>
              <span v-else class="zsc-muted-text">不可打包</span>
            </div>
          </button>

          <div v-if="isDev && getItemSources(d).length > 0" class="zsc-row-filebar">
            <span class="zsc-filebar-label">文件索引</span>
            <a
              v-for="(src, idx) in getItemSources(d)"
              :key="idx"
              class="zsc-file-chip"
              :href="src.url"
              target="_blank"
              rel="noopener noreferrer"
              :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
            >
              <span class="zsc-file-chip-tag">{{ src.label }}</span>
              <code>{{ src.shortText }}</code>
              <span aria-hidden="true">↗</span>
            </a>
          </div>

          <div v-if="isExpanded(`deployables:${d.id}`)" class="zsc-detail">
            <p v-if="d.description" class="zsc-detail-desc">{{ d.description }}</p>

            <dl class="zsc-stat-grid">
              <div class="zsc-stat">
                <dt>最大耐久</dt>
                <dd class="zsc-num">{{ formatNum(d.maxHealth, 0) }}</dd>
              </div>
              <div class="zsc-stat">
                <dt>点数 / 开局预算</dt>
                <dd class="zsc-num">{{ formatPrice(d.pointPrice, d.worthPrice) }}</dd>
              </div>
              <div v-if="d.damage" class="zsc-stat">
                <dt>单次伤害</dt>
                <dd class="zsc-num">{{ formatFloat(d.damage, 1) }}</dd>
              </div>
              <div v-if="d.fireDelay" class="zsc-stat">
                <dt>开火 / 触发间隔</dt>
                <dd class="zsc-num">{{ formatFloat(d.fireDelay, 2, ' 秒') }}</dd>
              </div>
              <div v-if="d.range" class="zsc-stat">
                <dt>有效射程 / 半径</dt>
                <dd class="zsc-num">{{ formatNum(d.range, 0) }}</dd>
              </div>
              <div v-if="d.spread !== null && d.spread !== undefined" class="zsc-stat">
                <dt>散布</dt>
                <dd class="zsc-num">{{ formatFloat(d.spread, 3) }}</dd>
              </div>
              <div v-if="d.healValue" class="zsc-stat">
                <dt>单次治疗量</dt>
                <dd class="zsc-num">{{ formatFloat(d.healValue, 1) }}</dd>
              </div>
              <div v-if="d.ammoLabel || d.ammoType" class="zsc-stat">
                <dt>使用弹药</dt>
                <dd>
                  {{ d.ammoLabel || d.ammoType }}
                  <span v-if="d.maxAmmo" class="zsc-num">（上限 {{ d.maxAmmo }}）</span>
                </dd>
              </div>
              <div v-if="d.packUpTime" class="zsc-stat">
                <dt>打包耗时</dt>
                <dd class="zsc-num">{{ formatFloat(d.packUpTime, 1, ' 秒') }}</dd>
              </div>
              <div v-if="d.maxStock" class="zsc-stat">
                <dt>商店限购库存</dt>
                <dd class="zsc-num">{{ d.maxStock }}</dd>
              </div>
              <div v-if="d.skillRequirement" class="zsc-stat">
                <dt>前置技能</dt>
                <dd>{{ skillNameById.get(d.skillRequirement) || d.skillRequirement }}</dd>
              </div>
            </dl>

            <div
              v-if="d.canPackUp || d.isBarricadeObject || d.ignoreBullets || d.noClassicMode"
              class="zsc-detail-block"
            >
              <h3 class="zsc-detail-heading">部署规则</h3>
              <ul class="zsc-flag-list">
                <li v-if="d.canPackUp">可长按打包回收</li>
                <li v-if="d.isBarricadeObject">属于路障防线物体</li>
                <li v-if="d.ignoreBullets">友方子弹可穿透（不挡枪线）</li>
                <li v-if="d.noClassicMode">经典模式下不可用</li>
              </ul>
            </div>

            <div v-if="(d.modifiers?.length ?? 0) > 0" class="zsc-detail-block">
              <h3 class="zsc-detail-heading">特性与词条</h3>
              <ul class="zsc-mod-list">
                <li v-for="(mod, idx) in d.modifiers" :key="idx" class="zsc-mod-item">
                  <template v-if="typeof mod === 'string'">
                    <span>{{ mod }}</span>
                  </template>
                  <template v-else>
                    <span class="zsc-mod-label">{{ mod.label || mod.key }}</span>
                    <span v-if="mod.value !== undefined && mod.value !== null && mod.value !== ''" class="zsc-mod-val zsc-num">
                      {{ mod.value }}
                    </span>
                  </template>
                </li>
              </ul>
            </div>

            <div v-if="isDev" class="zsc-dev-panel">
              <div class="zsc-dev-kv-row">
                <div class="zsc-dev-kv">
                  <span>ID</span>
                  <button type="button" class="zsc-code-btn" @click="copyId(d.id)">
                    <code>{{ d.id }}</code>
                    <span class="zsc-copy-hint">{{ copiedText === d.id ? '已复制' : '复制' }}</span>
                  </button>
                </div>
                <div v-if="d.entityClass" class="zsc-dev-kv">
                  <span>Entity Class</span>
                  <code>{{ d.entityClass }}</code>
                </div>
                <div v-if="d.wepClass" class="zsc-dev-kv">
                  <span>Weapon Class</span>
                  <code>{{ d.wepClass }}</code>
                </div>
                <div v-if="d.nameEn" class="zsc-dev-kv">
                  <span>English Name</span>
                  <code>{{ d.nameEn }}</code>
                </div>
              </div>

              <div v-if="getItemSources(d).length > 0" class="zsc-dev-sources">
                <span class="zsc-dev-sources-title">文件索引（GitHub 源码）</span>
                <ul class="zsc-dev-source-list">
                  <li v-for="(src, idx) in getItemSources(d)" :key="idx">
                    <span class="zsc-file-chip-tag">{{ src.label }}</span>
                    <a
                      class="zsc-source-link"
                      :href="src.url"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      <code>{{ src.path }}<template v-if="src.line">:{{ src.line }}</template></code>
                      <span aria-hidden="true"> ↗</span>
                    </a>
                  </li>
                </ul>
              </div>
            </div>
          </div>
        </article>
      </div>
    </section>

    <!-- ================================================================
         PANEL 4: TRINKETS & CRAFTING
         ================================================================ -->
    <section
      v-else-if="activeTab === 'trinkets'"
      id="zsc-panel-trinkets"
      role="tabpanel"
      aria-labelledby="zsc-tab-trinkets"
      class="zsc-de-panel"
    >
      <!-- Sub-panel A: Trinkets List -->
      <template v-if="trinketSubTab === 'trinkets'">
        <div class="zsc-table-head zsc-cols-trinkets" aria-hidden="true">
          <span>饰品名称</span>
          <span>子分类 / Tier</span>
          <span class="zsc-align-right">点数 / 预算</span>
          <span>类型</span>
          <span>效果摘要</span>
        </div>

        <div v-if="filteredTrinkets.length === 0" class="zsc-empty">
          没有找到符合条件的饰品。
        </div>

        <div v-else class="zsc-list" role="list">
          <article
            v-for="t in filteredTrinkets"
            :key="t.id"
            class="zsc-row"
            :class="{ 'is-expanded': isExpanded(`trinkets:${t.id}`) }"
            role="listitem"
          >
            <button
              type="button"
              class="zsc-row-summary zsc-cols-trinkets"
              :aria-expanded="isExpanded(`trinkets:${t.id}`)"
              @click="toggleExpand(`trinkets:${t.id}`)"
            >
              <div class="zsc-cell-primary">
                <span class="zsc-caret" aria-hidden="true">▸</span>
                <div class="zsc-name-stack">
                  <span class="zsc-item-name">{{ t.name || t.id }}</span>
                  <code v-if="isDev" class="zsc-dev-inline">{{ t.id }}</code>
                </div>
              </div>

              <div class="zsc-cell-meta">
                <span>{{ t.subCategory || '饰品' }}</span>
                <span v-if="t.tier" class="zsc-tier-tag zsc-num">T{{ t.tier }}</span>
              </div>

              <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="价格">
                {{ formatPrice(t.pointPrice, t.worthPrice) }}
              </div>

              <div class="zsc-cell-tags">
                <span v-if="t.activatable" class="zsc-accent-marker">主动激活</span>
                <span v-else class="zsc-muted-text">被动常驻</span>
              </div>

              <div class="zsc-cell-ellipsis">
                {{ t.description || '点击展开查看词条详情' }}
              </div>
            </button>

            <div v-if="isDev && getItemSources(t).length > 0" class="zsc-row-filebar">
              <span class="zsc-filebar-label">文件索引</span>
              <a
                v-for="(src, idx) in getItemSources(t)"
                :key="idx"
                class="zsc-file-chip"
                :href="src.url"
                target="_blank"
                rel="noopener noreferrer"
                :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
              >
                <span class="zsc-file-chip-tag">{{ src.label }}</span>
                <code>{{ src.shortText }}</code>
                <span aria-hidden="true">↗</span>
              </a>
            </div>

            <div v-if="isExpanded(`trinkets:${t.id}`)" class="zsc-detail">
              <p v-if="t.description" class="zsc-detail-desc">{{ t.description }}</p>

              <dl class="zsc-stat-grid">
                <div class="zsc-stat">
                  <dt>子分类</dt>
                  <dd>{{ t.subCategory || '—' }}</dd>
                </div>
                <div class="zsc-stat">
                  <dt>等级</dt>
                  <dd class="zsc-num">{{ t.tier ? `Tier ${t.tier}` : '—' }}</dd>
                </div>
                <div class="zsc-stat">
                  <dt>点数 / 开局预算</dt>
                  <dd class="zsc-num">{{ formatPrice(t.pointPrice, t.worthPrice) }}</dd>
                </div>
                <div class="zsc-stat">
                  <dt>触发方式</dt>
                  <dd>{{ t.activatable ? '主动触发' : '装备即生效（被动）' }}</dd>
                </div>
                <div v-if="t.permitDismantle !== null && t.permitDismantle !== undefined" class="zsc-stat">
                  <dt>允许拆解</dt>
                  <dd>{{ t.permitDismantle ? '可拆解' : '不可拆解' }}</dd>
                </div>
              </dl>

              <div v-if="(t.modifiers?.length ?? 0) > 0" class="zsc-detail-block">
                <h3 class="zsc-detail-heading">属性加成</h3>
                <ul class="zsc-mod-list">
                  <li v-for="(mod, idx) in t.modifiers" :key="idx" class="zsc-mod-item">
                    <span class="zsc-mod-label">{{ mod.label || mod.key }}</span>
                    <span v-if="mod.value !== undefined && mod.value !== null && mod.value !== ''" class="zsc-mod-val zsc-num">
                      {{ mod.value }}
                    </span>
                  </li>
                </ul>
              </div>

              <div v-if="isDev" class="zsc-dev-panel">
                <div class="zsc-dev-kv-row">
                  <div class="zsc-dev-kv">
                    <span>Trinket ID</span>
                    <button type="button" class="zsc-code-btn" @click="copyId(t.id)">
                      <code>{{ t.id }}</code>
                      <span class="zsc-copy-hint">{{ copiedText === t.id ? '已复制' : '复制' }}</span>
                    </button>
                  </div>
                </div>

                <div v-if="getItemSources(t).length > 0" class="zsc-dev-sources">
                  <span class="zsc-dev-sources-title">文件索引（GitHub 源码）</span>
                  <ul class="zsc-dev-source-list">
                    <li v-for="(src, idx) in getItemSources(t)" :key="idx">
                      <span class="zsc-file-chip-tag">{{ src.label }}</span>
                      <a
                        class="zsc-source-link"
                        :href="src.url"
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        <code>{{ src.path }}<template v-if="src.line">:{{ src.line }}</template></code>
                        <span aria-hidden="true"> ↗</span>
                      </a>
                    </li>
                  </ul>
                </div>
              </div>
            </div>
          </article>
        </div>
      </template>

      <!-- Sub-panel B: Crafting Recipes -->
      <template v-else-if="trinketSubTab === 'recipes'">
        <div
          class="zsc-table-head"
          :class="isDev ? 'zsc-cols-recipes-dev' : 'zsc-cols-recipes'"
          aria-hidden="true"
        >
          <span>合成产物</span>
          <span>类型</span>
          <span>合成公式（基础 + 部件）</span>
          <span v-if="isDev">文件索引</span>
        </div>

        <div v-if="filteredRecipes.length === 0" class="zsc-empty">
          没有找到符合条件的合成配方。
        </div>

        <div v-else class="zsc-list" role="list">
          <article
            v-for="(r, idx) in filteredRecipes"
            :key="`${r.resultId}-${r.baseId}-${r.componentId}-${idx}`"
            class="zsc-row zsc-row-static"
            :class="isDev ? 'zsc-cols-recipes-dev' : 'zsc-cols-recipes'"
            role="listitem"
          >
            <div class="zsc-name-stack">
              <button
                type="button"
                class="zsc-inline-jump zsc-item-name"
                @click="
                  jumpToItem(
                    r.resultType === 'trinket' ? 'trinkets' : 'weapons',
                    r.resultName || r.resultId,
                    r.resultId
                  )
                "
              >
                {{ r.resultName || r.resultId }}
              </button>
              <code v-if="isDev" class="zsc-dev-inline">{{ r.resultId }}</code>
            </div>

            <div class="zsc-cell-meta">
              <span>{{ r.resultType === 'trinket' ? '饰品' : '武器' }}</span>
            </div>

            <div class="zsc-formula">
              <span class="zsc-formula-part">
                {{ r.baseName || r.baseId || '—' }}
                <code v-if="isDev && r.baseId" class="zsc-dev-inline">{{ r.baseId }}</code>
              </span>
              <span class="zsc-formula-op" aria-hidden="true">+</span>
              <span class="zsc-formula-part">
                {{ r.componentName || r.componentId || '—' }}
                <code v-if="isDev && r.componentId" class="zsc-dev-inline">{{ r.componentId }}</code>
              </span>
            </div>

            <div v-if="isDev" class="zsc-cell-files">
              <a
                v-for="(src, sIdx) in getItemSources(r)"
                :key="sIdx"
                class="zsc-file-chip"
                :href="src.url"
                target="_blank"
                rel="noopener noreferrer"
                :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
              >
                <code>{{ src.shortText }}</code>
                <span aria-hidden="true">↗</span>
              </a>
            </div>
          </article>
        </div>
      </template>

      <!-- Sub-panel C: Breakdowns -->
      <template v-else>
        <div
          class="zsc-table-head"
          :class="isDev ? 'zsc-cols-breakdowns-dev' : 'zsc-cols-breakdowns'"
          aria-hidden="true"
        >
          <span>源武器</span>
          <span>分解产出部件</span>
          <span v-if="isDev">文件索引</span>
        </div>

        <div v-if="filteredBreakdowns.length === 0" class="zsc-empty">
          没有找到符合条件的分解配方。
        </div>

        <div v-else class="zsc-list" role="list">
          <article
            v-for="(b, idx) in filteredBreakdowns"
            :key="`${b.weaponId}-${b.resultId}-${idx}`"
            class="zsc-row zsc-row-static"
            :class="isDev ? 'zsc-cols-breakdowns-dev' : 'zsc-cols-breakdowns'"
            role="listitem"
          >
            <div class="zsc-name-stack">
              <button
                type="button"
                class="zsc-inline-jump zsc-item-name"
                @click="jumpToItem('weapons', b.weaponName || b.weaponId, b.weaponId)"
              >
                {{ b.weaponName || b.weaponId }}
              </button>
              <code v-if="isDev" class="zsc-dev-inline">{{ b.weaponId }}</code>
            </div>

            <div class="zsc-formula">
              <span class="zsc-formula-op" aria-hidden="true">→</span>
              <span class="zsc-formula-part">
                <strong>{{ b.resultName || b.resultId }}</strong>
                <code v-if="isDev" class="zsc-dev-inline">{{ b.resultId }}</code>
              </span>
            </div>

            <div v-if="isDev" class="zsc-cell-files">
              <a
                v-for="(src, sIdx) in getItemSources(b)"
                :key="sIdx"
                class="zsc-file-chip"
                :href="src.url"
                target="_blank"
                rel="noopener noreferrer"
                :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
              >
                <code>{{ src.shortText }}</code>
                <span aria-hidden="true">↗</span>
              </a>
            </div>
          </article>
        </div>
      </template>
    </section>

    <!-- ================================================================
         PANEL 5: SKILLS
         ================================================================ -->
    <section
      v-else-if="activeTab === 'skills'"
      id="zsc-panel-skills"
      role="tabpanel"
      aria-labelledby="zsc-tab-skills"
      class="zsc-de-panel"
    >
      <div v-if="filteredSkills.length === 0" class="zsc-empty">
        没有找到符合条件的技能节点。
      </div>

      <div v-else class="zsc-list" role="list">
        <article
          v-for="s in filteredSkills"
          :key="s.id"
          class="zsc-row zsc-skill-row"
          :class="{ 'is-disabled': s.disabled }"
          role="listitem"
        >
          <div class="zsc-skill-head">
            <div class="zsc-skill-title-wrap">
              <h3 class="zsc-skill-name">{{ s.name || s.id }}</h3>
              <span class="zsc-skill-tree">{{ formatTreeLabel(s.tree) }}</span>
              <span v-if="s.isRoot" class="zsc-accent-marker">根节点</span>
              <span v-if="s.remortLevel && s.remortLevel > 0" class="zsc-tier-tag zsc-num">
                需转生 {{ s.remortLevel }}
              </span>
              <span v-if="s.disabled" class="zsc-muted-text">（已禁用）</span>
            </div>

            <div v-if="isDev" class="zsc-skill-dev">
              <button type="button" class="zsc-code-btn" @click="copyId(s.id)">
                <code>{{ s.id }}</code>
                <span class="zsc-copy-hint">{{ copiedText === s.id ? '已复制' : '复制' }}</span>
              </button>
              <a
                v-for="(src, idx) in getItemSources(s)"
                :key="idx"
                class="zsc-file-chip"
                :href="src.url"
                target="_blank"
                rel="noopener noreferrer"
                :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
              >
                <code>{{ src.shortText }}</code>
                <span aria-hidden="true">↗</span>
              </a>
            </div>
          </div>

          <div class="zsc-skill-effects">
            <ul v-if="(s.good?.length ?? 0) > 0" class="zsc-effect-list is-good">
              <li v-for="(line, idx) in s.good" :key="`g-${idx}`">
                <span class="zsc-effect-sign" aria-hidden="true">+</span>
                <span>{{ line }}</span>
              </li>
            </ul>
            <ul v-if="(s.bad?.length ?? 0) > 0" class="zsc-effect-list is-bad">
              <li v-for="(line, idx) in s.bad" :key="`b-${idx}`">
                <span class="zsc-effect-sign" aria-hidden="true">−</span>
                <span>{{ line }}</span>
              </li>
            </ul>
          </div>

          <div v-if="(s.connections?.length ?? 0) > 0" class="zsc-skill-links">
            <span class="zsc-skill-links-label">相邻连接：</span>
            <span
              v-for="(conn, idx) in s.connections"
              :key="conn"
              class="zsc-skill-conn"
            >
              {{ skillNameById.get(conn) || conn }}<code v-if="isDev" class="zsc-dev-inline">({{ conn }})</code><template v-if="idx < (s.connections?.length ?? 0) - 1"> · </template>
            </span>
          </div>
        </article>
      </div>
    </section>

    <!-- ================================================================
         PANEL 6: MUTATIONS
         ================================================================ -->
    <section
      v-else-if="activeTab === 'mutations'"
      id="zsc-panel-mutations"
      role="tabpanel"
      aria-labelledby="zsc-tab-mutations"
      class="zsc-de-panel"
    >
      <div
        class="zsc-table-head"
        :class="isDev ? 'zsc-cols-mutations-dev' : 'zsc-cols-mutations'"
        aria-hidden="true"
      >
        <span>变异名称</span>
        <span>分类</span>
        <span class="zsc-align-right">价格</span>
        <span>效果说明</span>
        <span v-if="isDev">文件索引</span>
      </div>

      <div v-if="filteredMutations.length === 0" class="zsc-empty">
        没有找到符合条件的变异项目。
      </div>

      <div v-else class="zsc-list" role="list">
        <article
          v-for="m in filteredMutations"
          :key="m.id"
          class="zsc-row zsc-row-static"
          :class="isDev ? 'zsc-cols-mutations-dev' : 'zsc-cols-mutations'"
          role="listitem"
        >
          <div class="zsc-name-stack">
            <span class="zsc-item-name">{{ m.name || m.id }}</span>
            <code v-if="isDev" class="zsc-dev-inline">{{ m.id }}</code>
          </div>

          <div class="zsc-cell-meta">
            <span>{{ m.category || '变异' }}</span>
          </div>

          <div class="zsc-cell-metric zsc-align-right zsc-num" data-label="价格">
            {{ formatNum(m.price, 0, ' 点') }}
          </div>

          <div class="zsc-mutation-desc">
            {{ m.description || '—' }}
          </div>

          <div v-if="isDev" class="zsc-cell-files">
            <a
              v-for="(src, sIdx) in getItemSources(m)"
              :key="sIdx"
              class="zsc-file-chip"
              :href="src.url"
              target="_blank"
              rel="noopener noreferrer"
              :title="`${src.label}：${src.path}${src.line ? ':' + src.line : ''}`"
            >
              <code>{{ src.shortText }}</code>
              <span aria-hidden="true">↗</span>
            </a>
          </div>
        </article>
      </div>
    </section>
  </div>
</template>

<style scoped>
/* ==========================================================================
   DataExplorer — Dual-Audience Tactical Reference Workbench
   Uses tokens.css 60/30/10 palette (松绿 player / 蓝钢 dev), zero nested cards.
   ========================================================================== */

.zsc-de {
  max-width: 1240px;
  margin: 0 auto;
  padding: 28px 24px 64px;
  color: var(--zsc-ink-1);
}

.zsc-num {
  font-variant-numeric: tabular-nums;
}

.zsc-align-right {
  text-align: right;
}

/* Header + Prominent Dual-Mode Segmented Switch */
.zsc-de-header {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-end;
  justify-content: space-between;
  gap: 16px 28px;
  padding-bottom: 18px;
}

.zsc-de-title-block {
  max-width: 720px;
}

.zsc-de-title-block h1 {
  margin: 0;
  font-size: clamp(1.6rem, 2.6vw, 2.15rem);
  font-weight: 700;
  line-height: 1.2;
  letter-spacing: -0.025em;
  color: var(--zsc-ink-1);
}

.zsc-de-subtitle {
  margin: 8px 0 0;
  font-size: 14.5px;
  line-height: 1.6;
  color: var(--zsc-ink-2);
}

.zsc-mode-segment {
  display: inline-grid;
  grid-template-columns: 1fr 1fr;
  padding: 4px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-md);
  gap: 4px;
  flex-shrink: 0;
}

.zsc-mode-btn {
  padding: 8px 18px;
  border: 0;
  border-radius: 7px;
  background: transparent;
  color: var(--zsc-ink-2);
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
  white-space: nowrap;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-mode-btn:hover:not(.is-active) {
  color: var(--zsc-ink-1);
}

.zsc-mode-btn.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

/* Metadata Bar */
.zsc-de-metabar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 10px 24px;
  padding: 11px 16px;
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-left: 3px solid var(--zsc-accent);
  border-radius: var(--zsc-radius-md);
  margin-bottom: 18px;
}

.zsc-de-meta-list {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 22px;
  margin: 0;
}

.zsc-de-meta-item {
  display: inline-flex;
  align-items: baseline;
  gap: 7px;
  font-size: 13px;
}

.zsc-de-meta-item dt {
  color: var(--zsc-ink-3);
  font-weight: 500;
}

.zsc-de-meta-item dd {
  margin: 0;
  color: var(--zsc-ink-1);
  font-weight: 600;
}

.zsc-de-meta-muted {
  color: var(--zsc-ink-3);
  font-weight: 400;
}

/* Main Tablist & Global Search */
.zsc-de-nav-bar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px 16px;
  margin-bottom: 14px;
}

.zsc-de-tabs {
  display: inline-flex;
  flex-wrap: wrap;
  padding: 4px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-md);
  gap: 3px;
}

.zsc-de-tab {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 7px 13px;
  border: 0;
  border-radius: 7px;
  background: transparent;
  color: var(--zsc-ink-2);
  font-size: 13.5px;
  font-weight: 600;
  cursor: pointer;
  white-space: nowrap;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-de-tab:hover:not(.is-active) {
  color: var(--zsc-ink-1);
}

.zsc-de-tab.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-de-tab-count {
  font-size: 12px;
  opacity: 0.8;
}

.zsc-de-search-wrap {
  position: relative;
  flex: 1 1 280px;
  max-width: 440px;
}

.zsc-de-search-input {
  width: 100%;
  padding: 9px 32px 9px 12px;
  font-size: 14px;
  color: var(--zsc-ink-1);
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  transition: border-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-de-search-input:focus {
  outline: none;
  border-color: var(--zsc-accent);
}

.zsc-de-search-clear {
  position: absolute;
  right: 6px;
  top: 50%;
  transform: translateY(-50%);
  width: 24px;
  height: 24px;
  border: 0;
  border-radius: 4px;
  background: transparent;
  color: var(--zsc-ink-3);
  font-size: 16px;
  line-height: 1;
  cursor: pointer;
}

.zsc-de-search-clear:hover {
  color: var(--zsc-ink-1);
  background: var(--zsc-bg-alt);
}

/* Filter Toolbar */
.zsc-de-toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px 18px;
  padding: 12px 0 16px;
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-de-controls {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px 14px;
}

.zsc-field {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 13px;
}

.zsc-field-label {
  color: var(--zsc-ink-3);
  font-weight: 500;
  white-space: nowrap;
}

.zsc-select {
  padding: 6px 26px 6px 10px;
  font-size: 13.5px;
  color: var(--zsc-ink-1);
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  cursor: pointer;
  transition: border-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-select:focus {
  outline: none;
  border-color: var(--zsc-accent);
}

.zsc-check {
  display: inline-flex;
  align-items: center;
  gap: 7px;
  font-size: 13.5px;
  color: var(--zsc-ink-1);
  cursor: pointer;
  user-select: none;
}

.zsc-check input {
  accent-color: var(--zsc-accent);
  width: 15px;
  height: 15px;
  margin: 0;
}

.zsc-sub-segment {
  display: inline-flex;
  padding: 3px;
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: var(--zsc-radius-sm);
  gap: 2px;
}

.zsc-sub-btn {
  padding: 5px 11px;
  border: 0;
  border-radius: 4px;
  background: transparent;
  color: var(--zsc-ink-2);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-sub-btn.is-active {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-de-result-bar {
  display: inline-flex;
  align-items: center;
  gap: 12px;
  font-size: 13px;
  color: var(--zsc-ink-2);
}

.zsc-reset-btn {
  padding: 4px 10px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--zsc-accent);
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: var(--zsc-radius-sm);
  cursor: pointer;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-reset-btn:hover {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

/* Table / Structured List Grids */
.zsc-de-panel {
  margin-top: 8px;
}

.zsc-table-head {
  display: grid;
  align-items: center;
  gap: 12px;
  padding: 10px 12px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--zsc-ink-3);
  border-bottom: 1px solid var(--zsc-border-strong);
}

.zsc-cols-weapons {
  grid-template-columns: minmax(180px, 2fr) minmax(96px, 0.9fr) 82px 72px 76px 116px minmax(120px, 1.2fr);
}

.zsc-cols-zombies {
  grid-template-columns: minmax(180px, 2fr) 98px 96px 84px 72px 84px 84px;
}

.zsc-cols-deployables {
  grid-template-columns: minmax(180px, 2fr) 110px 84px 116px 94px 72px 84px;
}

.zsc-cols-trinkets {
  grid-template-columns: minmax(170px, 1.6fr) 124px 116px 84px minmax(180px, 2fr);
}

.zsc-cols-recipes {
  grid-template-columns: minmax(180px, 1.3fr) 80px minmax(220px, 2.2fr);
}

.zsc-cols-recipes-dev {
  grid-template-columns: minmax(170px, 1.2fr) 72px minmax(200px, 1.8fr) minmax(160px, 1fr);
}

.zsc-cols-breakdowns {
  grid-template-columns: minmax(180px, 1.3fr) minmax(200px, 1.7fr);
}

.zsc-cols-breakdowns-dev {
  grid-template-columns: minmax(170px, 1.1fr) minmax(180px, 1.3fr) minmax(160px, 1fr);
}

.zsc-cols-mutations {
  grid-template-columns: minmax(160px, 1.2fr) 110px 84px minmax(220px, 2.4fr);
}

.zsc-cols-mutations-dev {
  grid-template-columns: minmax(150px, 1.1fr) 100px 76px minmax(200px, 2fr) minmax(160px, 1fr);
}

.zsc-list {
  display: flex;
  flex-direction: column;
}

.zsc-row {
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-row.is-expanded {
  background: var(--zsc-surface);
}

.zsc-row-summary {
  width: 100%;
  display: grid;
  align-items: center;
  gap: 12px;
  padding: 12px;
  border: 0;
  background: transparent;
  color: inherit;
  text-align: left;
  font: inherit;
  font-size: 14px;
  cursor: pointer;
  transition: background-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-row-summary:hover {
  background: var(--zsc-surface-hover);
}

.zsc-row-static {
  display: grid;
  align-items: center;
  gap: 12px;
  padding: 12px;
  font-size: 14px;
}

/* Row-level File Index Bar (Dev Mode) */
.zsc-row-filebar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px 8px;
  padding: 0 12px 10px 32px;
  font-size: 12px;
}

.zsc-filebar-label {
  color: var(--zsc-ink-3);
  font-weight: 600;
  flex-shrink: 0;
}

.zsc-file-chip {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 2px 8px;
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: 4px;
  color: var(--zsc-accent);
  font-size: 12px;
  text-decoration: none;
  max-width: 100%;
  transition:
    background-color var(--zsc-dur-fast) var(--zsc-ease),
    color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-file-chip:hover {
  background: var(--zsc-accent);
  color: var(--zsc-on-accent);
}

.zsc-file-chip code {
  font-family: var(--vp-font-family-mono);
  font-size: 11.5px;
  color: inherit;
  word-break: break-all;
}

.zsc-file-chip-tag {
  font-size: 11px;
  font-weight: 600;
  opacity: 0.85;
  white-space: nowrap;
}

.zsc-cell-files {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.zsc-source-link {
  color: var(--zsc-accent);
  text-decoration: none;
  font-weight: 500;
  word-break: break-all;
}

.zsc-source-link:hover {
  color: var(--zsc-accent-hover);
  text-decoration: underline;
  text-underline-offset: 3px;
}

.zsc-cell-primary {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  min-width: 0;
}

.zsc-caret {
  color: var(--zsc-ink-3);
  font-size: 12px;
  line-height: 1.5;
  flex-shrink: 0;
  transition: transform var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-row.is-expanded .zsc-caret {
  color: var(--zsc-accent);
  transform: rotate(90deg);
}

.zsc-name-stack {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 0;
}

.zsc-item-name {
  font-weight: 600;
  color: var(--zsc-ink-1);
  line-height: 1.4;
  word-break: break-word;
}

.zsc-dev-inline {
  font-family: var(--vp-font-family-mono);
  font-size: 12px;
  color: var(--zsc-ink-3);
  word-break: break-all;
}

.zsc-cell-meta {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  font-size: 13px;
  color: var(--zsc-ink-2);
}

.zsc-tier-tag {
  padding: 1px 6px;
  font-size: 12px;
  font-weight: 600;
  color: var(--zsc-ink-2);
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: 4px;
}

.zsc-cell-metric {
  font-size: 13.5px;
  color: var(--zsc-ink-1);
}

.zsc-metric-sub {
  color: var(--zsc-ink-3);
  font-size: 12px;
}

.zsc-cell-tags {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  font-size: 12.5px;
}

.zsc-accent-marker {
  padding: 1px 7px;
  font-size: 12px;
  font-weight: 600;
  color: var(--zsc-accent);
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: 4px;
  white-space: nowrap;
}

.zsc-subtle-marker {
  padding: 1px 7px;
  font-size: 12px;
  font-weight: 500;
  color: var(--zsc-ink-2);
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: 4px;
  white-space: nowrap;
}

.zsc-muted-text {
  font-size: 12.5px;
  color: var(--zsc-ink-3);
}

.zsc-cell-ellipsis {
  font-size: 13px;
  color: var(--zsc-ink-2);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

/* Expanded Detail Drawer (single surface, hairline dividers, no card-in-card) */
.zsc-detail {
  padding: 16px 20px 20px 32px;
  background: var(--zsc-bg-alt);
  border-top: 1px solid var(--zsc-border);
}

.zsc-detail-desc {
  margin: 0 0 14px;
  font-size: 14px;
  line-height: 1.65;
  color: var(--zsc-ink-1);
  white-space: pre-line;
}

.zsc-stat-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(176px, 1fr));
  gap: 10px 20px;
  margin: 0;
  padding: 12px 0;
  border-top: 1px solid var(--zsc-border);
  border-bottom: 1px solid var(--zsc-border);
}

.zsc-stat dt {
  font-size: 12px;
  color: var(--zsc-ink-3);
  margin-bottom: 2px;
}

.zsc-stat dd {
  margin: 0;
  font-size: 13.5px;
  font-weight: 600;
  color: var(--zsc-ink-1);
}

.zsc-detail-block {
  margin-top: 16px;
}

.zsc-detail-heading {
  margin: 0 0 8px;
  font-size: 13.5px;
  font-weight: 700;
  color: var(--zsc-ink-1);
}

.zsc-detail-subcount {
  font-weight: 500;
  color: var(--zsc-ink-3);
}

.zsc-plain-list {
  margin: 0;
  padding-left: 18px;
  font-size: 13.5px;
  line-height: 1.65;
  color: var(--zsc-ink-2);
}

/* Remantle Branches Highlight */
.zsc-remantle-section {
  padding: 14px 16px;
  background: var(--zsc-surface);
  border-left: 3px solid var(--zsc-accent);
  border-radius: 0 var(--zsc-radius-sm) var(--zsc-radius-sm) 0;
}

.zsc-remantle-list {
  display: flex;
  flex-direction: column;
}

.zsc-remantle-item {
  padding: 10px 0;
  border-top: 1px solid var(--zsc-border);
}

.zsc-remantle-item:first-child {
  border-top: 0;
  padding-top: 2px;
}

.zsc-remantle-item:last-child {
  padding-bottom: 0;
}

.zsc-remantle-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 10px;
}

.zsc-remantle-idx {
  font-size: 12px;
  font-weight: 700;
  color: var(--zsc-ink-3);
  text-transform: uppercase;
}

.zsc-remantle-name {
  font-size: 14.5px;
  font-weight: 700;
  color: var(--zsc-ink-1);
}

.zsc-mode-change {
  padding: 2px 9px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--zsc-accent);
  background: var(--zsc-accent-soft);
  border: 1px solid var(--zsc-accent-border);
  border-radius: var(--zsc-radius-sm);
}

.zsc-remantle-summary {
  margin: 7px 0 0;
  font-size: 13.5px;
  line-height: 1.6;
  color: var(--zsc-ink-1);
}

.zsc-stat-change-list {
  display: flex;
  flex-wrap: wrap;
  gap: 6px 10px;
  list-style: none;
  margin: 8px 0 0;
  padding: 0;
}

.zsc-stat-change-list li {
  padding: 2px 8px;
  font-family: var(--vp-font-family-mono);
  font-size: 12px;
  color: var(--zsc-ink-1);
  background: var(--zsc-bg-alt);
  border: 1px solid var(--zsc-border);
  border-radius: 4px;
}

.zsc-remantle-orig {
  margin: 7px 0 0;
  font-size: 13px;
  line-height: 1.55;
  color: var(--zsc-ink-2);
}

.zsc-remantle-names {
  margin: 4px 0 0;
  font-size: 12.5px;
  color: var(--zsc-ink-3);
}

/* Modifiers & Flags */
.zsc-mod-list {
  display: flex;
  flex-wrap: wrap;
  gap: 8px 16px;
  list-style: none;
  margin: 0;
  padding: 0;
}

.zsc-mod-item {
  display: inline-flex;
  align-items: baseline;
  gap: 6px;
  font-size: 13.5px;
  color: var(--zsc-ink-1);
}

.zsc-mod-val {
  font-weight: 600;
  color: var(--zsc-accent);
}

.zsc-mod-qual {
  font-size: 12px;
  color: var(--zsc-ink-3);
}

.zsc-flag-list {
  display: flex;
  flex-wrap: wrap;
  gap: 6px 14px;
  list-style: none;
  margin: 0;
  padding: 0;
  font-size: 13.5px;
  color: var(--zsc-ink-2);
}

.zsc-flag-list li::before {
  content: '· ';
  color: var(--zsc-accent);
  font-weight: 700;
}

/* Crafting & Breakdown Chains */
.zsc-chain-list {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.zsc-chain-row {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 8px;
  font-size: 13.5px;
  color: var(--zsc-ink-2);
}

.zsc-chain-tag {
  padding: 1px 6px;
  font-size: 12px;
  font-weight: 600;
  color: var(--zsc-ink-2);
  background: var(--zsc-surface);
  border: 1px solid var(--zsc-border);
  border-radius: 4px;
}

.zsc-inline-jump {
  padding: 0;
  border: 0;
  background: transparent;
  color: var(--zsc-accent);
  font: inherit;
  font-weight: 600;
  text-align: left;
  cursor: pointer;
}

.zsc-inline-jump:hover {
  color: var(--zsc-accent-hover);
  text-decoration: underline;
  text-underline-offset: 3px;
}

.zsc-formula {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px 8px;
  font-size: 13.5px;
  color: var(--zsc-ink-2);
}

.zsc-formula-part {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 5px;
  color: var(--zsc-ink-1);
}

.zsc-formula-op {
  color: var(--zsc-accent);
  font-weight: 700;
}

/* Help Callout */
.zsc-help-callout {
  padding: 10px 14px;
  background: var(--zsc-surface);
  border-left: 3px solid var(--zsc-border-strong);
  border-radius: 0 var(--zsc-radius-sm) var(--zsc-radius-sm) 0;
}

.zsc-help-text {
  margin: 0;
  font-size: 13.5px;
  line-height: 1.65;
  color: var(--zsc-ink-2);
  white-space: pre-line;
}

/* Developer Info & GitHub File Index Panel */
.zsc-dev-panel {
  display: flex;
  flex-direction: column;
  gap: 12px;
  margin-top: 16px;
  padding-top: 12px;
  border-top: 1px dashed var(--zsc-border-strong);
  font-size: 12.5px;
}

.zsc-dev-kv-row {
  display: flex;
  flex-wrap: wrap;
  gap: 8px 20px;
}

.zsc-dev-kv {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
}

.zsc-dev-kv > span {
  color: var(--zsc-ink-3);
}

.zsc-dev-kv code {
  font-family: var(--vp-font-family-mono);
  font-size: 12px;
  color: var(--zsc-ink-1);
  word-break: break-all;
}

.zsc-dev-sources {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.zsc-dev-sources-title {
  font-size: 12px;
  font-weight: 700;
  color: var(--zsc-ink-2);
}

.zsc-dev-source-list {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 5px;
}

.zsc-dev-source-list li {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 8px;
}

.zsc-dev-source-list code {
  font-family: var(--vp-font-family-mono);
  font-size: 12px;
}

.zsc-code-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 2px 6px;
  border: 1px solid var(--zsc-border);
  border-radius: 4px;
  background: var(--zsc-surface);
  cursor: pointer;
  transition: border-color var(--zsc-dur-fast) var(--zsc-ease);
}

.zsc-code-btn:hover {
  border-color: var(--zsc-accent);
}

.zsc-copy-hint {
  font-size: 11px;
  color: var(--zsc-accent);
  font-weight: 600;
}

/* Skills List */
.zsc-skill-row {
  padding: 14px 12px;
}

.zsc-skill-row.is-disabled {
  opacity: 0.65;
}

.zsc-skill-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 8px 16px;
}

.zsc-skill-title-wrap {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
}

.zsc-skill-name {
  margin: 0;
  font-size: 15px;
  font-weight: 650;
  color: var(--zsc-ink-1);
}

.zsc-skill-tree {
  font-size: 12.5px;
  color: var(--zsc-ink-2);
}

.zsc-skill-dev {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
}

.zsc-skill-effects {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
  gap: 8px 18px;
  margin-top: 10px;
}

.zsc-effect-list {
  list-style: none;
  margin: 0;
  padding: 8px 12px;
  border-radius: var(--zsc-radius-sm);
  font-size: 13.5px;
  line-height: 1.55;
}

.zsc-effect-list.is-good {
  background: var(--zsc-good-bg);
  color: var(--zsc-good-fg);
  border: 1px solid var(--zsc-good-border);
}

.zsc-effect-list.is-bad {
  background: var(--zsc-bad-bg);
  color: var(--zsc-bad-fg);
  border: 1px solid var(--zsc-bad-border);
}

.zsc-effect-list li {
  display: flex;
  align-items: baseline;
  gap: 6px;
}

.zsc-effect-sign {
  font-weight: 700;
  flex-shrink: 0;
}

.zsc-skill-links {
  margin-top: 8px;
  font-size: 12.5px;
  color: var(--zsc-ink-2);
  line-height: 1.5;
}

.zsc-skill-links-label {
  font-weight: 600;
  color: var(--zsc-ink-1);
}

/* Mutations */
.zsc-mutation-desc {
  font-size: 13.5px;
  line-height: 1.55;
  color: var(--zsc-ink-2);
}

.zsc-empty {
  padding: 36px 16px;
  text-align: center;
  font-size: 14px;
  color: var(--zsc-ink-2);
  border-bottom: 1px solid var(--zsc-border);
}

.sr-only {
  position: absolute;
  width: 1px;
  height: 1px;
  padding: 0;
  margin: -1px;
  overflow: hidden;
  clip: rect(0, 0, 0, 0);
  white-space: nowrap;
  border: 0;
}

/* ==========================================================================
   Responsive Layout (Tablet & Mobile 390px — zero horizontal overflow)
   ========================================================================== */
@media (max-width: 960px) {
  .zsc-table-head {
    display: none;
  }

  .zsc-row-summary,
  .zsc-row-static {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px 14px;
    padding: 12px 10px;
  }

  .zsc-row-filebar {
    padding: 0 10px 10px 10px;
  }

  .zsc-cell-primary {
    flex: 1 1 100%;
  }

  .zsc-cell-metric {
    text-align: left;
  }

  .zsc-cell-metric::before {
    content: attr(data-label) ' ';
    font-size: 12px;
    color: var(--zsc-ink-3);
    font-weight: 400;
  }

  .zsc-cell-ellipsis,
  .zsc-mutation-desc,
  .zsc-cell-files {
    flex: 1 1 100%;
    white-space: normal;
  }

  .zsc-detail {
    padding: 14px 12px 18px;
  }
}

@media (max-width: 640px) {
  .zsc-de {
    padding: 20px 14px 48px;
  }

  .zsc-mode-segment {
    width: 100%;
  }

  .zsc-mode-btn {
    padding: 8px 12px;
  }

  .zsc-de-metabar {
    padding: 10px 12px;
  }

  .zsc-de-tabs {
    width: 100%;
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }

  .zsc-de-tab {
    justify-content: center;
    padding: 7px 6px;
    font-size: 13px;
  }

  .zsc-de-search-wrap {
    max-width: none;
    width: 100%;
  }

  .zsc-field {
    width: 100%;
    justify-content: space-between;
  }

  .zsc-select {
    flex: 1;
    min-width: 0;
    max-width: 68%;
  }

  .zsc-sub-segment {
    width: 100%;
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }

  .zsc-sub-btn {
    padding: 6px 4px;
    font-size: 12.5px;
    text-align: center;
  }

  .zsc-stat-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }

  .zsc-skill-effects {
    grid-template-columns: 1fr;
  }
}
</style>
