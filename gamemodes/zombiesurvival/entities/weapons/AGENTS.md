# entities/weapons/

**Updated:** 2026-09-23

## OVERVIEW

All SWEP code: human guns/melee/deployables, zombie attack weapons, and the base-class hierarchy they inherit. ~564 Lua files. The local `arc9_weapon_base/` checkout at the repo root is a reference tree and is gitignored — do not edit it; port ideas into `weapon_zs_base/`.

## STRUCTURE

- `weapon_zs_base/` — gun base, feature-split into realm-prefixed sub-files (see below)
- `weapon_zs_basemelee/` — melee base, swing + animation system
- `weapon_zs_baseproj/` — projectile-firing gun base (extends `weapon_zs_base`)
- `weapon_zs_basethrown/` — grenade/throwable base (extends `weapon_zs_base`)
- `weapon_zs_basetrinket/` — trinket base (extends `weapon_zs_basemelee`)
- `weapon_zs_basefood/` — consumable base (extends `weapon_zs_basemelee`)
- `weapon_zs_baseshotgun.lua` — shotgun spread base (single file, not a folder)
- `weapon_zs_zombie/` — zombie claw-attack base; every zombie class weapon derives from it
- `weapon_map_base/` — ZE map pickup base, no attack capability
- `swep_construction_kit/` — SCK: view/world model attachment runtime + spawn-menu editor
- Remaining `weapon_zs_*.lua` single files and per-weapon folders — individual weapons beside the bases

`weapon_zs_base/` files:

| File | Role |
|------|------|
| `shared.lua` | Default property blocks (tier, walkspeed, models). Chinese comments. `ADSMagnification` default lives here |
| `sh_shoot.lua` / `sh_reload.lua` / `sh_recoil.lua` / `sh_think.lua` | Fire, reload, recoil, think |
| `sh_sights.lua` | Iron-sight delta, aim FOV target, sensitivity derivation |
| `sh_scope.lua` | `Scoped` eligibility + `IsScoped`, shared by both realms |
| `sh_anim.lua` / `sh_deploy.lua` / `sh_effects.lua` / `sh_init.lua` / `sh_qca.lua` | Anim, deploy, effects, init, QC attachment |
| `cl_scope.lua` | 狙击镜遮罩（`ScopeLegacyStyle` / 经典全屏圆镜） |
| `cl_sway.lua` | Unified ARC9-style viewmodel sway. Frame-guarded: `CalcViewModelView` can run more than once per frame |
| `cl_viewmodel.lua` / `cl_model.lua` / `cl_viewik.lua` / `cl_camera.lua` | Viewmodel, world model, view IK, camera |
| `cl_hud.lua` / `cl_inspect.lua` | Gun HUD and inspect |

## WHERE TO LOOK

| Task | Location |
|------|----------|
| Gun logic (shoot/reload/recoil/sights/think) | `weapon_zs_base/sh_shoot.lua`, `sh_reload.lua`, `sh_recoil.lua`, `sh_sights.lua`, `sh_think.lua` |
| ADS FOV / mouse sensitivity | `weapon_zs_base/sh_sights.lua` (`GetAimFOVTarget`, `AdjustMouseSensitivity`) |
| 狙击镜遮罩 | `weapon_zs_base/cl_scope.lua` + eligibility in `sh_scope.lua` |
| Viewmodel sway | `weapon_zs_base/cl_sway.lua` |
| Gun client rendering | `weapon_zs_base/cl_model.lua`, `cl_viewmodel.lua`, `cl_hud.lua`, `cl_inspect.lua` |
| Default gun property blocks | `weapon_zs_base/shared.lua` |
| Melee swings + anims | `weapon_zs_basemelee/shared.lua`, `animations.lua` |
| Zombie attack core (climb, moan, primary/secondary) | `weapon_zs_zombie/shared.lua` |
| Shotgun spread base | `weapon_zs_baseshotgun.lua` |
| Freeze turret placer | `weapon_zs_gunturret_freeze.lua` — places `prop_gunturret_pulse` (the entity is the turret; this file is only the SWEP) |
| New gun template | copy a sibling, e.g. `weapon_zs_akbar.lua` |
| Muzzle position / flash / light | `weapon_zs_base/sh_qca.lua` (`QCAs`, `GetTracerOrigin`), `sh_anim.lua` (`SpawnMuzzleFX`), `sh_effects.lua` (`GetMuzzleParticle`, `GetMuzzleLight`), `entities/effects/zs_muzzleflash.lua` |
| New zombie weapon template | `weapon_zs_classiczombie.lua` |
| Model attachment tables (VElements/WElements) | `swep_construction_kit/base_code.lua` |
| Quality / remantle (not in this folder) | `gamemode/sh_weaponquality.lua`, `gamemode/sv_quickremantle.lua`; UI is `vgui/pinventory.lua` |

## CONVENTIONS

- Inheritance via `SWEP.Base`. Measured 2026-09-23: ~78 guns on `weapon_zs_base`, ~54 melee, ~41 zombie claws, ~24 proj, ~13 shotgun, ~10 thrown, ~7 food, ~5 trinket.
- Folder weapons use the classic realm split: `shared.lua` + `init.lua` + `cl_init.lua`. Single-file weapons use one `.lua` with `AddCSLuaFile()` on top and `if CLIENT then` blocks inline.
- `weapon_zs_base` alone splits further by feature with `sh_`/`cl_` prefixes; match that when extending it. Do not grow `shared.lua` with a new subsystem — add a `sh_`/`cl_` file and include it the way the existing ones are.
- Names/descriptions always via `translate.Get("weapon_zs_<name>")`, never hardcoded strings. Add the key to both `languages/chinese_simple.lua` and `languages/english.lua`.
- Weapon select slot: `GAMEMODE:GetWeaponSlot("WeaponSelectSlot*")` plus `WEPSELECT_*` constant, CLIENT-only.
- Variant suffixes: `_boss` boss version, `_ex` upgraded, trailing `z` zombie-side remake (`graveshovelz`), `_r`/`_sp` hammer tiers, `_arc` zapper branch.
- Zombie weapons pair with `gamemode/zombieclasses/`: class file sets `CLASS.SWEP = "weapon_zs_<class>"`; boss classes reuse the base with overrides.
- SCK attachments live in `SWEP.VElements`, `SWEP.WElements`, `SWEP.ViewModelBoneMods` inside `if CLIENT then`.
- Iron-sight angles are `Angle`, not `Vector`.

## 枪口锚点（QCAs / 枪口焰 / 枪口光 / 弹壳）

`sh_qca.lua` 用「数据锚点」替代模型缺失的 QC `$attachment`。两个锚点各管一件事：

| 锚点名 | 是什么 | 影响什么 |
|--------|--------|----------|
| `muzzle` | **枪口**，枪管最前端 | 枪口火焰、曳光起点、动态光位置与朝向 |
| `eject`  | **抛壳口**，枪身中部的抛壳窗 | 弹壳抛出的位置（`ShellEject`） |

两者是不同的点，别混用：枪口在最前端，抛壳口在中段偏侧。

### 声明方式（逐把武器）

```lua
SWEP.QCAs = {
    muzzle = {
        bone = "ValveBiped.Bip01_R_Hand",  -- 必填；省略会让 declared=false 而不生效
        pos  = Vector(20, 2, -6),          -- 相对骨骼局部坐标：x=前 y=左 z=上
        ang  = Angle(90, 0, 0),            -- 相对骨骼局部朝向；ang:Forward()=枪口方向
        light = { r = 255, g = 200, b = 60, Size = 320 },  -- 可选，false = 关灯
    },
    eject = {                              -- 可选，弹壳抛出点
        pos = Vector(5, 3, 2),
        ang = Angle(0, 90, 0),
    },
}
```

### 枪口光（light）的可调字段

`light` 挂在 `muzzle` 下，也可用整枪级 `SWEP.MuzzleLight` 统一改。**七个字段全部可调**，逐字段回退——只写一个 `Size` 也生效，其余用 ARC9 原值。

| 字段 | 默认 | 含义 |
|------|------|------|
| `r` / `g` / `b` | 244 / 209 / 66 | 颜色，0..255（自动收束） |
| `Brightness` | 2 | 亮度，≥0 |
| `Size` | 256 | 光斑半径（单位），≥1 |
| `Decay` | 2500 | 衰减速度，≥1 |
| `DieTime` | 0.1 | 持续秒数，≥0.01 |

```lua
-- 锚点级（只影响这把枪的枪口锚点）
SWEP.QCAs = { muzzle = { bone = "...", pos = ..., ang = ...,
    light = { r = 255, g = 200, b = 60, Brightness = 2.5, Size = 320,
              Decay = 2500, DieTime = 0.1 } } }

-- 整枪级（不改位置）
SWEP.MuzzleLight = { r = 255, g = 230, b = 150, Size = 280 }

-- 关灯（任一层写 false 即可）
SWEP.MuzzleLight = false
```

优先级：`QCAs.muzzle.light` → 模型表条目的 `light` → `SWEP.MuzzleLight` → ARC9 原值。

### 模型级锚点表（MODEL_ANCHORS）

386 把 ZS 武器共用 24 个 CS:S 视模型，逐把写 QCA 不现实。`sh_qca.lua` 的 `MODEL_ANCHORS` 按 `ViewModel` 路径登记，同模型武器自动继承。数据均为实测反推（`GetAttachment` → `WorldToLocal`），往返自检位置误差 0、朝向误差 ≤0.028°。

- 优先级：武器自己的 `QCAs` → 模型表 → 引擎附件回退链。逐枪声明可覆盖模型表。
- 模型表只对**视模型**有效（`wm=false`）；世界模型走引擎自带 `muzzle` 附件。
- 参考骨骼：23 个模型用 `ValveBiped.Bip01_R_Hand`，ak47 用 `v_weapon.AK47_Parent`。

### 要点

- **`declared` 必须检查**：骨骼缺失时 `GetQCA` 回退模型根坐标，只看返回值非空会把每把未声明 QCA 的枪误判为 QCA 路径。
- **未声明时**走原链路：视模型 `muzzle` → `muzzle_flash` → 1 号附件 → 眼位前推。与曳光解析保持一致，改其一必须同步另一个。
- **弹壳回退**：无 `eject` 锚点且模型无 `eject` 附件时，弹壳从**枪口**抛出（位置不对但可见）。CS:S/ARC9 枪模普遍没有命名 `eject` 附件，模型表已补齐。
- **flip 修正**：`GetQCAForFX` 按 `ViewModelFlip` 对 roll 取反（镜像只翻横轴）；`GetQCA` 保持原值供纯位置判定。
- 起点经 `GetSafeTracerOrigin` 守卫：离眼位 >128 单位或在眼位后方判为不可信。
- 调试：`zs_muzzlefx_check`（QCA 枪口/弹壳状态、枪口光参数）、`zs_tracer_check`（起点层级、离眼距）、`zs_weapon_audit`（服务端全武器审计）。

## ADS / 狙击镜（do not regress）

Main-view ADS is ARC9-style division: `FOV / Magnification`. Scoped snipers get deep zoom from a main-view FOV multiplier plus the full-screen classic mask; the scope-in-lens PIP renderer was removed in 2026-11.

- Declare `SWEP.IronSights.Magnification` (full table) or flat `SWEP.ADSMagnification` (base default 1.15, useful range ~1.05–1.15). Table wins over the flat field.
- Do **not** set `SWEP.IronsightsMultiplier` on a normal gun. That field is not a sensitivity knob.
- Exception: a `Scoped` sniper keeps `IronsightsMultiplier` (0.25 for most, 0.5 hunter) plus the full-screen mask. That is the original ZS look and must stay. When unset, the resolver falls back to the original 0.25.
- Scope eligibility is `SWEP.Scoped = true`; `SWEP.ScopeLegacyStyle` selects the mask (`nil` = `DrawRegularScope`, `"futuristic"`, or `function(wep)`).
- Mouse sensitivity is derived in the base `AdjustMouseSensitivity` from the resolver's `zoom`. Weapon files declare no sensitivity field.
- `CalcViewModelView` can run more than once per frame (mirror/multi-pass rendering). Sway and any new per-frame viewmodel mutation must keep the frame guard in `cl_sway.lua`.

## GOTCHAS

- New code uses `not` / `~=` / `and` / `or` and `--` comments. `swep_construction_kit/` and `weapon_zs_basemelee/animations.lua` still contain the old `!` / `!=` / `&&` / `||` / `//` / `continue` style; leave those files as-is unless the task is to clean them.
- `weapon_zs_base/cl_model.lua` and `weapon_zs_basemelee/animations.lua` warn that the custom `table.Copy` loops forever on a self-referencing table. Read those headers before copying a table there.
- ADS magnification is a FOV divisor, not a sensitivity. A normal gun declares `IronSights.Magnification` or `ADSMagnification`. `IronsightsMultiplier` stays only on Scoped snipers (see ADS / 狙击镜 above).
- Port ARC9 ideas into `weapon_zs_base/`. The gitignored `arc9_weapon_base/` tree at the repo root does not ship.
