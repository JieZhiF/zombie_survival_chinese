# VGUI Panels

**Updated:** 2026-09-23

## OVERVIEW

All custom UI for the gamemode: HUD elements, menu windows, and a small reusable control library, loaded client-side via `cl_init.lua`. 33 panel files.

## STRUCTURE

Filename prefix groups panels by role:

- `d*.lua`: Derma-style widgets and side menus (`dammocounter`, `dammobar`, `dpingmeter`, `dteamcounter`, `dteamheading`, `dteamselect`, `dsidemenu`, `dspawnmenu`, `dmodelkillicon`, `dmodelpanelex`)
- `p*.lua`: full-screen / popup game panels, each with a `GM:Open*` or `Makep*` entry point (`pworth`, `parsenal`, `pclassselect`, `pendboard`, `pmainmenu`, `phelp`, `poptions`, `ptutorial`, `pweapons`, `pmutationshop`, `premantle`, `pinventory`, `pdebugmenu`)
- `zs*.lua`: always-on HUD areas (`zsgamestate`, `zshealtharea`, `zsstatusarea`, `zschanginglabel`)
- `dex*.lua`: DEX reusable control library (`dexroundedframe`, `dexroundedpanel`, `dexrotatedimage`, `dexnotificationslist`, `dexchanginglabel`)
- `mainmenu.lua`: legacy NOX-era main menu, unused in the current version

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| Starting-shop (Worth) menu | `pworth.lua` | 3-column layout; opened by `GM:OpenWorth()` in `cl_init.lua` |
| Zombie class selection | `pclassselect.lua` | Registers ClassSelect, ClassButton, ClassDetailPanel, ZombieClassPreview; entry `GM:OpenClassSelect()` |
| Arsenal / item viewer | `parsenal.lua` | Entry `GM:OpenArsenalMenu()`; defines `GAMEMODE:CreateItemInfoViewer()` reused by pworth |
| ALT inventory (current human menu) | `pinventory.lua` | `GM:OpenInventoryPanel()`; registered as `ZSInventoryPanel`. SUNRUST two-column panel. `GM:HumanMenu` in `cl_init.lua` (~2212) opens this, not `DSideMenu` |
| Ammo strip inside inventory | `dammobar.lua` | `ZSAmmoBar` + `ZSAmmoSlot`; docked to the bottom of `ZSInventoryPanel`. Selection-based. Do not revive the old side-menu ammo counter for this |
| Legacy human side menu | `dsidemenu.lua` | Still registers `DSideMenu` / `DZSSideMenuBase`, but `HumanMenu` no longer creates it |
| Remantle paths | `premantle.lua` | `ZSRemantlePath`; also reached from the inventory variant / upgrade row |
| Debug menu | `pdebugmenu.lua` | `MakepDebugMenu()` — not `vgui.Register`'d. Data comes from `ZS_DEBUG` in `../sh_debugregistry.lua`. Opened after server auth from `cl_debugmenu.lua` (`!debugmenu`) |
| Options (F4) | `poptions.lua` | Registers `ZSOptions`. Name-card select/hide and downed-marker mode live here |
| End-of-round board | `pendboard.lua` | `MakepEndBoard()` + `GM:AddHonorableMention()`; rows are `DEndBoardPlayerPanel` |
| F1 help / main menu | `pmainmenu.lua` | `GM:ShowHelp()`; player model and color pickers |
| Mutation shop | `pmutationshop.lua` | `MutationShopFrame` + `ZSMutationItemRow` |
| Wave/game-state HUD | `zsgamestate.lua` | `ZSGameState`; created once as `self.GameStatePanel` in `cl_init.lua` (~1948) |
| Health HUD | `zshealtharea.lua` | `ZSHealthArea`; `self.HealthHUD` in `cl_init.lua` (~1979) |
| Status effect HUD | `zsstatusarea.lua` | `ZSStatusArea` + `ZSStatusModern`; `self.StatusHUD` in `cl_init.lua` (~1982). Downed-state overlay itself is drawn by `GM:ZSDownedHUD` in `cl_init.lua`, not a panel here |
| Kill/icon notifications | `dexnotificationslist.lua` | `DEXNotificationsList`; instantiated twice (top + center) in `cl_init.lua` |
| Legacy ammo counter | `dammocounter.lua` | `DAmmoCounter`. Superseded for the human menu by `dammobar.lua`; do not add new ammo UI here |
| Zombie spawn menu | `dspawnmenu.lua` | `DZombieSpawnMenu` derives from `DZSSideMenuBase`; still created by `GM:ZombieSpawnMenu` (~2230) |

## CONVENTIONS

- Registration: `vgui.Register("Name", PANEL, "BaseClass")` at file bottom; registered names often differ from filenames (`pworth.lua` registers `ZSWorthButton`, `pclassselect.lua` registers `ClassSelect`, `pinventory.lua` registers `ZSInventoryPanel`).
- `pdebugmenu.lua` is the exception: entry point is the global `MakepDebugMenu()`, not a registered panel class.
- Instantiation: HUD panels are created once in `cl_init.lua` and stored on the GM table; menus are built on demand by `GM:Open*` / `Makep*` functions and guarded by an `IsValid()` popup check.
- DEX controls are the shared widget set; prefer `DEXRoundedFrame` / `DEXRoundedPanel` over raw `DFrame` / `DPanel` for new windows.
- Large `p*` files (`pinventory.lua`, `pdebugmenu.lua`, others) open with a Chinese region map (区域地图, four fields: [区域]/[位置]/[作用]/[常改]) mapping each window section to its function; keep this map in sync when editing.
- New user-facing strings go through `translate.Get` and need both `languages/chinese_simple.lua` and `languages/english.lua`.
- Fonts referenced here (HarmonyOS Sans SC, etc.) live in `content/resource/fonts/`; CJK text is expected throughout. Five of the nine fonts are still not `resource.AddFile`'d (HarmonyOS Sans SC, Noto Sans SC, Naskh, Source Sans Regular, Source Sans Semibold). This machine falls back cleanly; a clean client might not. Adding them is a ~19MB client download — leave that decision to the user.

## GOTCHAS

- `zschanginglabel.lua` re-registers the name `DEXChangingLabel` with itself as base, overwriting `dexchanginglabel.lua`. Leave that name alone; a third registration makes the winner depend on include order.
- `mainmenu.lua` is dead code kept for reference. New menu work goes in `pmainmenu.lua`.
- The human menu is `pinventory.lua`. `GM:HumanMenu` opens `ZSInventoryPanel`; `DSideMenu` stays registered but unused.
- HUD panels are singletons created once in `cl_init.lua`. A new HUD element is created there and stored on the GM table, never inside `Paint`.
- A new debug toggle is a row in `ZS_DEBUG.Options` (`sh_debugregistry.lua`). `pdebugmenu.lua` only renders that table.
