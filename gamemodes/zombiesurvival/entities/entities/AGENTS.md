# entities/entities/ — Scripted Entities

**Updated:** 2026-09-23

## OVERVIEW

All SENTs for the gamemode: deployable props, weapon-spawned projectiles, per-player status effects, and mapper-facing logic/spawn/trigger entities. ~252 class entries (~582 Lua files, because most classes are folders).

## STRUCTURE

Two layouts, class name equals folder/file name:

- `name/` folder: full SENT with `shared.lua` + `init.lua` + optional `cl_init.lua`; realm files open with `INC_SERVER()` / `INC_CLIENT()`.
- `name.lua` flat file: simpler entities (`func_*`, `point_*`, `info_noskills.lua`, `zs_hands.lua`, a few `prop_*`).

Entity families (entry counts, 2026-09-23):

- `status_*` (~93) — buff/debuff entities attached to a player (`ENT.Type = "anim"`, base `status__base`); move with owner, no physics.
- `projectile_*` (~57) — spawned by SWEPs in `entities/weapons/` via `ents.Create` on fire; entity holds flight/impact, weapon holds tuning.
- `prop_*` (~47) — world props and human deployables; physics props, often `ENT.Base = "prop_baseoutlined"`.
- `status_ghost_*` — one per deployable; the "currently placing" preview state, not the prop itself. Counted inside `status_*`.
- `logic_*` (~21) — point entities placed by mappers; drive the gamemode through `AcceptInput`.
- `info_*` (~10) / `gmod_player_start` — spawn points and map markers.
- `env_*` (~7), `zombiegasses` — hazard/cloud volumes.
- `point_*` (~5) — mapper I/O helpers.
- `func_*` / `trigger_*` — brush zones and class-change triggers.

## WHERE TO LOOK

| Need | Entities |
|------|----------|
| Dropped items | `prop_weapon`, `prop_ammo`, `prop_invitem` |
| Turrets | `prop_gunturret` + `_assault` / `_buckshot` / `_pulse` / `_rocket`, hitboxes in `prop_hitbox_*` |
| Freeze turret | `prop_gunturret_pulse` is the **freeze** turret (`ENT.SWEP = "weapon_zs_gunturret_freeze"`, applies `status_freeze`). The folder name still says pulse — do not rename it. Placer SWEP is `entities/weapons/weapon_zs_gunturret_freeze.lua`; ghost is `status_ghost_gunturret_pulse` |
| Other deployables | `prop_arsenalcrate`, `prop_resupplybox`, `prop_detpack`, `prop_remantler`, `prop_ffemitter`, `prop_medicfield`, `prop_repairfield`, `prop_spotlamp`, `prop_zapper*`, `prop_manhack*`, `prop_drone*`, `prop_nail`, `prop_camera`, `prop_messagebeacon` |
| DoTs / debuffs | `status_burn`, `status_poison`, `status_bleed`, `status_frost`, `status_slow`, `status_stun`, `status_knockdown`, `status_sickness` |
| Freeze (ice) | `status_freeze` — staged freeze. End time is also mirrored to NWFloat `zs_freeze_endtime` so the client overlay does not depend on the status entity being present |
| Buffs | `status_adrenalineamp`, `status_fastreload`, `status_fastshoot`, `status_strengthdartboost`, `status_arsenalpack`, `status_resupplypack` |
| Zombie self-revive | `status_revive`, `status_revive2`, `status_revive_slump*` — zombie leg-shot revive (`CLASS.Revives`). Not the human PvE system |
| PvE human downed | `status_zsdowned/` — human knockdown. DT: downed health, max, count, rescuer. Applied by `GM:EnterZSDowned` in `gamemode/init.lua`, not by `GiveStatus` from weapon code. Do not confuse with `status_revive` or `status_knockdown` |
| Zombie ambience loops | `status_ambience_*`, `status_*ambience` |
| Wave / round control | `logic_waves`, `logic_wavestart`, `logic_waveend`, `logic_winlose`, `logic_winreward`, `logic_beats` |
| Economy / unlocks | `logic_points`, `logic_worth`, `logic_experience`, `logic_classunlock`, `logic_startingloadout`, `logic_pickups`, `logic_pickupdrop` |
| Spawn points | `info_player_human`, `info_player_undead(_boss)`, `info_player_zombie(_boss)`, `info_player_redeemed`, `info_zombiespawn`, `info_sigilnode` |
| Brush zones | `func_arsenalzone`, `func_noair`, `func_status` |
| Class triggers | `trigger_zombieclass`, `trigger_bossclass` |
| Mapper I/O | `point_servercommand`, `point_zsmessage`, `point_worldhint`, `point_zombiespawngroup` |
| Objective mode | `prop_obj_sigil`, `prop_obj_exit` |
| Hazard volumes | `env_mediccloud`, `env_nanitecloud`, `env_molotovflame`, `env_shadecontrol` |

## CONVENTIONS

- Statuses are applied via `pl:GiveStatus("name")` (`obj_player_extend_sv.lua`), never raw `ents.Create`; it wires owner, attacker, and cleanup. State syncs through hard-coded DT slots (`SetDTFloat(0, ...)`). `ENT.Ephemeral = true` clears the status on death/reset.
- `status_zsdowned` is the exception to "weapons call `GiveStatus`": the gamemode owns the enter/rescue/true-death flow (`EnterZSDowned`, `RescueZSDowned`, `EnterZSDownedTrueDeath`). New downed behavior goes in `gamemode/init.lua`, not in a random caller.
- `logic_*` use `ENT.Type = "point"`; `AcceptInput` matches lowercased command names (`advancewave`, `setwave`, ...) and calls `gamemode.Call("SetWave*")` / globals. Inputs starting with `on` are re-fired as outputs via `FireOutput`.
- Mappers place `logic_*` / `info_*` / `func_*` / `trigger_*` in Hammer or from `gamemode/maps/<map>.lua` scripts.

## GOTCHAS

- Placement goes through the matching `status_ghost_*`. That state runs the validation; the real `prop_*` is what it spawns on confirm.
- DT slot indices are fixed per class and have no registry. Copy the nearest sibling's slot map and check for collisions before adding one. `status_zsdowned` already owns `DTFloat(0/1)` and `DTInt(0)`.
- New `AcceptInput` command names are lowercase. `logic_*` lowercases the input before matching.
- The freeze turret's class name stays `prop_gunturret_pulse`. Shop, ghost, and deployable info key on that string. The display name is the translation key `weapon_zs_gunturret_freeze`.
- A downed human is `status_zsdowned`. `status_revive` is the zombie revive ragdoll.
