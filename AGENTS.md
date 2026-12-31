# PROJECT KNOWLEDGE BASE

**Generated:** 2026-09-23
**Commit:** bf74b6c (working tree has uncommitted changes on top)
**Branch:** main

> **规则看 `SPEC.md`。** 本文件只回答「东西在哪」：目录、系统、命令、测试入口。
> 命名、注释、提交、记忆等写法规则以 `SPEC.md` 为准。

## OVERVIEW

Zombie Survival — a Garry's Mod gamemode where humans survive escalating waves of zombies. Forked from JetBoom's original, with Chinese-localized comments and modernized systems. Originally PvP (death converts a human into a zombie); the current fork adds a PvE downed-rescue path so a fatal zombie hit can knock a human down instead of converting them. Lua-only; assets live inside the gamemode folder.

Nested knowledge bases (read the one that matches the directory you are editing):

- `gamemodes/zombiesurvival/entities/weapons/AGENTS.md`
- `gamemodes/zombiesurvival/entities/entities/AGENTS.md`
- `gamemodes/zombiesurvival/entities/effects/AGENTS.md`
- `gamemodes/zombiesurvival/gamemode/vgui/AGENTS.md`
- `gamemodes/zombiesurvival/gamemode/zombieclasses/AGENTS.md`
- `gamemodes/zombiesurvival/gamemode/maps/AGENTS.md`

## STRUCTURE

```
.
├── tools/gmod-test/       # Headless + visual test harness (not part of the gamemode)
└── gamemodes/zombiesurvival/
    ├── gamemode/          # Core Lua: init, shared, client, VGUI, subsystems
    │   ├── zombieclasses/ # Zombie class definitions
    │   ├── vgui/          # HUD & menu panels
    │   ├── maps/          # Per-map configuration scripts
    │   ├── skillweb/      # Skill tree (registry is a loader; trees are split files)
    │   ├── inventory/     # Inventory data + server/client logic (UI is vgui/pinventory.lua)
    │   ├── profiler_premade/ # Map performance profiles
    │   └── weapons/        # (referenced as ../entities/weapons/)
    ├── entities/          # Scripted entities, weapons, effects
    │   ├── weapons/       # All weapons (SWEPs) and zombie attack weapons
    │   ├── entities/       # Props, projectiles, status effects, logic entities
    │   └── effects/        # Visual effects
    ├── content/           # Materials, models, sounds, fonts, particles
    ├── backgrounds/       # Loading screen images
    └── *.txt              # Convars, mapping guide, license, readme
```

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| Server entry & round logic | `gamemode/init.lua` | ~6125 lines; GM:Initialize, GM:Think, GM:EndRound, GM:PlayerSpawn, PvE downed |
| Client entry & rendering | `gamemode/cl_init.lua` | ~2777 lines; HUD, fog, VGUI, downed HUD, deferred hook activation |
| Shared game rules | `gamemode/shared.lua` | Team setup, waves, ammo, dynamic spawn, collision |
| Global constants | `gamemode/sh_globals.lua` | TEAM_*, DT_PLAYER_*, SPEED_*, ammo names/icons |
| Net message IDs | `gamemode/net_messages.lua` | NET_MSG table ("zs_" prefixed strings) |
| Module loader | `gamemode/loader.lua` | `include_library(folder)` auto-loads server/client/shared subfolders |
| Translation system | `gamemode/sh_translate.lua` + `gamemode/languages/` | 11 languages, Chinese/English primary |
| Weapons | `entities/weapons/` | ~564 Lua files; base classes + individual SWEPs. See nested AGENTS.md |
| Gun base (split) | `entities/weapons/weapon_zs_base/` | Modules: `sh_pipeline` (fire/reload order), `sh_sighting` (zoom resolver), `sh_elements` (view→world attachments); plus `sh_shoot/reload/recoil/sights/scope`, `cl_scope` (狙击镜遮罩), `cl_sway`, `cl_viewmodel` |
| Zombie classes | `gamemode/zombieclasses/` | ~100 files; normal + boss variants. See nested AGENTS.md |
| VGUI panels | `gamemode/vgui/` | 33 panels. Inventory is `pinventory.lua`; debug menu is `pdebugmenu.lua` |
| Skill tree | `gamemode/skillweb/` | `registry.lua` is a loader only; edit the matching `skillweb_*.lua` |
| Name cards | `sh_namecards.lua` + `cl_namecards.lua` + `sv_namecards.lua` | F4 select, TAB banner; register via `GAMEMODE:AddNameCard` |
| Crosshair (CS2-style) | `gamemode/cl_crosshair.lua` (`ZSCrosshair`) | Styles 0–9, pixel units, outline/colour/dynamic. Settings: F4 → 武器设置 → 准星与瞄准镜（CS2）; convars `zs_xh_*` registered in `cl_options.lua`; defaults live once in `ZSCrosshairCode.DEFAULTS` (`sh_crosshaircode.lua`), which also holds share codes (`ZSXH-2…`) and 恢复默认 |
| SCK classic + TPIK / browser | `gamemode/sck/sh_sck_studio.lua` + `entities/weapons/swep_construction_kit/menu/model_browser.lua` + `menu/tpik.lua` + `gamemode/cl_tpik.lua` + `gamemode/sck/cl_util.lua` | Classic SCK UI kept; enhanced model browser (`DAdjustableModelPanel`, addons, async scan, seq/skin/bodygroup) and `TPIK` tab (`ZSTPIKPose` / `WorldModelOffset`, share string, Lua export). Doc: `docs/gameplay/sck-studio.md` |
| Debug menu | `sh_debugregistry.lua` + `cl_debugmenu.lua` + `sv_debugmenu.lua` + `vgui/pdebugmenu.lua` | Chat `!debugmenu`; add options only in the registry |
| Fonts | `gamemode/cl_font.lua` (`ZSFont`) | All font creation; player-editable subset is `ZSFont.CustomDefinitions`; single-file fonts are only registered in `ZSFont.LocalFonts` |
| PvE downed / rescue | `gamemode/sh_downed.lua` + `sv_downed.lua` (module); `init.lua` keeps thin `GM:` delegates + `entities/entities/status_zsdowned/` | Not the old zombie `status_revive` |
| Weapon quality / remantle | `gamemode/sh_weaponquality.lua` + `sv_quickremantle.lua` | Used by the inventory upgrade / variant row |
| Map configs | `gamemode/maps/` | 119 per-map Lua scripts; also `prepackagedmapprofiles/` (43) |
| Effects | `entities/effects/` | ~90 visual effects (tracers, hits, explosions) |
| Scripted entities | `entities/entities/` | ~582 files: props, projectiles, status effects, logic entities |

## CODE MAP

LSP unavailable for Lua. Counts below were measured against the working tree on 2026-09-23, not against commit `bf74b6c` alone.

| Symbol | Type | Location | Role |
|--------|------|----------|------|
| `GM:Initialize` | method | `gamemode/init.lua` | Server bootstrap: resources, ammo, skills, networks, modes |
| `GM:Think` | method | `gamemode/init.lua` | Server main loop: waves, timers, player effects |
| `GM:EndRound` | method | `gamemode/init.lua` + `cl_init.lua` | Winner handling, cleanup, end-of-round UI |
| `GM:PlayerSpawn` | method | `gamemode/init.lua` | Spawn logic, team loadout |
| `GM:EntityTakeDamage` | method | `gamemode/init.lua` | Central damage processing hook |
| `GM:RestartRound` | method | `gamemode/init.lua` | Round reset orchestration |
| `GM:EnterZSDowned` / `RescueZSDowned` | method | `sh_downed.lua` / `sv_downed.lua` (thin delegates in `init.lua`) | PvE knockdown and teammate / self / wave-gap rescue |
| `GM:AddNameCard` | method | `sh_namecards.lua` | Register a scoreboard name card (exclusive cards use `CanUse`) |
| `GM:OpenInventoryPanel` | method | `vgui/pinventory.lua` | ALT inventory (SUNRUST two-column panel) |
| `include_library` | function | `gamemode/loader.lua` | Auto-loads `folder/*.lua`, then `server/`, `client/`, `shared/` subfolders |
| `meta:ChangeTeam` | method | `obj_player_extend_sv.lua` | Player team switch with pre/post hooks |
| `meta:ResetSpeed` | method | `obj_player_extend.lua` | Speed recalculation for both teams |
| `BetterScreenScale` | function | `cl_util.lua` | 1080p-based UI scaling used across all VGUI |
| `NET_MSG` | table | `net_messages.lua` | Central net message name constants |
| `GAMEMODE.ZombieClasses` | table | `sh_zombieclasses.lua` | Zombie class registry indexed by class ID |
| `translate.Get` / `translate.Format` | function | `sh_translate.lua` | i18n lookups used by client and shared code |
| `ZS_DEBUG` | table | `sh_debugregistry.lua` | Single source of truth for the debug menu |

## SYSTEMS ADDED SINCE 2026-08

These are the systems the August knowledge base did not cover. Prefer these files over grepping the whole tree.

### PvE downed rescue

A fatal zombie hit on a human enters knockdown instead of the old convert-to-zombie path. Rules live in a module; `init.lua` keeps thin `GM:` delegates so external call sites are unchanged.

- Server module: `sh_downed.lua` (params, `zs_down*` ConVars, pure parsing, read interface) + `sv_downed.lua` (`Enter` / `TrueDeath` / `Revive` / `SelfRevive` / `AutoRevive` / `PlayerThink`). `GM:EnterZSDowned` / `EnterZSDownedTrueDeath` / `RescueZSDowned` / `StartRescueDowned` / `FindDownedTargetNear` / `AutoReviveDowned` in `init.lua` are delegates.
- Params: defaults in `ZSDowned.Defaults` — limit 3, drain 1.5/s, ratios `{0.5, 0.35, 0.2}`, rescue 2.5 s / 120 u. ConVars `zs_downlimit` / `zs_downdrain` / `zs_downrescuerange` / `zs_downrescuetime` are registered in `sh_downed.lua` only (not `sh_options.lua`). There is no `GM.ZSDownedHealthRatios`.
- Status entity: `entities/entities/status_zsdowned/` (`status__base`) is a DT adapter only: float0 health, float1 max, float2 rescue progress, int0 count, entity0 rescuer. Do not confuse with zombie `status_revive` / `CLASS.Revives`.
- Rescue: teammate **holds** E (release/out-of-range interrupts); self-revive spends `pl.ZSSelfRevives` (`zs_selfrevive`, also R while downed); wave gap calls `AutoReviveDowned`.
- Client: `GM:ZSDownedHUD` / `DrawDownedMarkers` in `cl_init.lua`; read via `ZSDowned.Get*`, not raw DT. Marker mode is client ConVar `zs_downmarker` (0/1/2). HUD strings are hardcoded Chinese, not `translate`.

### Name cards

TAB scoreboard banner + hover card. F4 options select / hide.

- Register with `GAMEMODE:AddNameCard{ ID, Name, Desc, Material, SortOrder, Exclusive, CanUse }` in `sh_namecards.lua`. ID is the material filename under `materials/namecards/`.
- Client convars: `zs_namecard` (selection), `zs_hide_namecards` (local hide). Selection is reported on `NET_MSG.NAMECARD` (`zs_namecard`); the server writes NWString `zs_namecard` after `CanUse`.
- Change hook: `PlayerNameCardChanged`.
- Scoreboard rendering: `cl_scoreboard.lua` `RefreshPlayer` caches `GetPlayerNameCardMaterial(pl)`; the material resolver honours `zs_hide_namecards` for other players only.
- `GM:AddResources()` already `resource.AddFile`s `materials/namecards/*`.

### ADS / 狙击镜（深倍率走 FOV）

Main-view ADS is ARC9-style division: `FOV / Magnification`. Scoped snipers get deep zoom from a main-view FOV multiplier (`IronsightsMultiplier`) plus the full-screen classic mask. The scope-in-lens picture-in-picture (PIP) renderer was removed in 2026-11 — do not reintroduce it.

- Declare `SWEP.IronSights.Magnification` or flat `SWEP.ADSMagnification` (base default 1.15, useful range ~1.05–1.15). Do **not** put `SWEP.IronsightsMultiplier` on a normal gun.
- Exception: a `Scoped` sniper keeps `IronsightsMultiplier` (0.25 for most, 0.5 hunter) plus the full-screen mask. That value is the original ZS look and must stay.
- Zoom is resolved once in `sh_sighting.lua` (`SWEP:GetSighting()` → `{ mode, fovmult, zoom }`); the FOV target and mouse sensitivity both read that single answer.
- Scope mask: `weapon_zs_base/cl_scope.lua` draws `ScopeLegacyStyle` (`"futuristic"` / function / default `DrawRegularScope`) once `IsScoped()`. Eligibility and `IsScoped` live in `sh_scope.lua`.
- Mouse sensitivity is derived in the base `AdjustMouseSensitivity`. Weapon files do not declare a sensitivity field.
- Sway is unified in `cl_sway.lua`. Iron-sight angles are `Angle`, not `Vector`.

### Fire / reload pipeline

`weapon_zs_base/sh_pipeline.lua` owns the order invariants; `sh_shoot.lua` / `sh_reload.lua` / `sh_think.lua` only dispatch the stages it returns.

- Declare behavior through hooks instead of re-overriding the methods: `SWEP.FireCost` (`nil` = legacy `TakeAmmo`, `false`/`0` = free), `FireRate` (delay multiplier), `FirePayload` (damage / numshots / cone), `AutoReloadOnEmpty`, `ReloadTime`, `ReloadStyle` (`"full"` | `"mock"`), `PerFrame`.
- Do not override `PrimaryAttack` / `Reload` / `Think` to re-order stages: `ShotCount` must precede payload (animation variants and recoil first-shot read it), and reload chamber bookkeeping must precede reload timing.

### Inventory (SUNRUST)

`vgui/pinventory.lua` is the ALT panel (`GM:OpenInventoryPanel`). Data still lives in `gamemode/inventory/`.

- Two columns: inventory list (four collapsible categories) and item info (variant row, stats/description, dismantle, action segments, upgrade bar).
- Ammo strip is `vgui/dammobar.lua` (`ZSAmmoBar`), docked to the panel — selection-based, not the old side-menu counter.
- Variant row calls `zs_upgrade` or `zs_quickremantle` by quality tier. Scrap refund goes through `GM:GetDismantleScrap`.
- Copy text goes through `translate.Get`. The file header is the region map; keep it in sync when editing.

### Debug menu

`!debugmenu` / `/debugmenu` / `zs_debugmenu`. Not a gameplay menu.

- Add a toggle or diagnostic command only in `sh_debugregistry.lua` (`ZS_DEBUG.Options`). The panel and `zs_debug_dump` read that table.
- The same file holds `ZS_OPTION_DESCRIPTORS`; the F4 settings panel (`vgui/poptions.lua`) and the debug mirror both derive from those descriptors — add a normal setting there, not as a hand-written row.
- Access: server convar `zs_debugmenu_access` (0 admin / 1 everyone / 2 superadmin), enforced in `sv_debugmenu.lua`.
- Client panel: `vgui/pdebugmenu.lua`, opened from `cl_debugmenu.lua` after the server snapshot.

### Skill web split

`skillweb/registry.lua` is a compatibility loader. Do not add skills there. Edit the tree file:

`registry_core.lua` → `registry_consts.lua` → `registry_mods.lua` → `skillweb_health/speed/support/building/gun/melee/custom.lua`

Load order is fixed. `GM:GetTrinketSkillID` must not touch global `GM` (see `SPEC.md` §2.4); the old bug was in this registry.

## CONVENTIONS

写法规则（命名、加载、性能、网络、UI、配置）见 `SPEC.md` 第 2 节；本文件不再重复。

## ANTI-PATTERNS

见 `SPEC.md` §2.9 与附录的检查清单。本文件不再维护独立规则清单。

## UNIQUE STYLES

- **Deferred client activation**: `cl_init.lua` defines hooks like `GM.Think` as empty initially, then swaps them to `GM:_Think` only after `LocalPlayer()` is valid.
- **Bilingual codebase**: English identifiers and Chinese comments; `workshopdesc.txt` / readme are Chinese-facing.
- **Map-driven config**: `maps/<mapname>.lua` is auto-included by `shared.lua`; `prepackagedmapprofiles/` and `profiler_premade/` tune spawn/props per map.
- **Zombie class dual representation**: Each class is defined in `gamemode/zombieclasses/` AND has a corresponding weapon entity under `entities/weapons/`.
- **Chinese font support**: `content/resource/fonts/` has 9 ttf files. `GM:AddResources()` registers only the 4 legacy ones (`typenoksidi`, `hidden`, `ghoulfriaoe`, `remingtonnoiseless`). The other five (HarmonyOS Sans SC, Noto Sans SC, Naskh, both Source Sans) log `Failed to load custom font file` on a client. This machine falls back cleanly. Registering them is a ~19MB download (HarmonyOS SC 8.2MB + Noto Sans SC 10.6MB) — leave that call to the user. Name-card materials are already registered by directory; they are not part of this gap.
- **Region-map headers**: large VGUI files open with a Chinese 区域/位置/常改 map; the required shape and update duty live in `SPEC.md` §3.1.

## COMMANDS

```bash
# Manual deployment (no build step)
cp -r gamemodes/zombiesurvival /path/to/garrysmod/gamemodes/
# In GMod console on a supported map:
gamemode zombiesurvival
map zs_somemap

# 文档站：构建 + 推到 1Panel 静态站点（https://zxyycommunity.dpdns.org/）
tools/deploy-docs.sh

# List all project ConVars
find zs_

# Git info
git log --oneline -10
git status
```

## LUA VALIDATION

见 `SPEC.md` §2.3 与 §4。要点：只用 `luajit -bl` 验证，不要用 PUC `luac`。

---

## TESTING

Standard entry: `tools/gmod-test/test-all.sh` (add `--visual` for UI/client checks). Read its verdict from `tools/gmod-test/out/last-run.json`, not stdout. Headless tests, the isolated server, client Lua injection, and screenshots: read `tools/gmod-test/AGENTS.md` before running any of them. Stop the main server with RCON `quit`, not `./gmodserver stop`.

## NOTES

- **没有 Lua CI**：`.github/workflows/` 只有 `docs.yml`（文档站），没有 `glualint.json` / `.luacheckrc`。
  测试只能靠 `tools/gmod-test/`（流程在 `tools/gmod-test/AGENTS.md`）。
- **Content path is non-standard**: Assets are under `gamemodes/zombiesurvival/content/` instead of the addon root; this is valid for gamemodes.
- **Gamemode (2).7z**: Backup archive inside `gamemodes/zombiesurvival/` is gitignored and likely stale.
- **Workshop incompatibility**: `workshopdesc.txt` warns the gamemode will not work from Steam Workshop; SVN/manual install is intended.
- **Tooling directories**: `.omo/`, `.codegraph/`, `.opencode/` are ignored by git and hold AI/session indexes; do not commit them. `arc9_weapon_base/` is a local reference checkout, also ignored.
- **Uncommitted as of this generation**: debug menu (`sh_debugregistry.lua`, `cl_debugmenu.lua`, `sv_debugmenu.lua`, `vgui/pdebugmenu.lua`), the skillweb split files, and `tools/gmod-test/` are on disk but not in `bf74b6c`. Treat the working tree as source of truth.
