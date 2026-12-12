# Healthbars compatibility and correctness report

Status: baseline, written before the first increment of the Healthbars modernization, and updated for increments 2-6 and for R1 of Path R: increment 2 is PR #361 (the #252 fix, §3.4), increment 3 the lifecycle fixes marked below, increment 4 the health and DPS fixes, increment 5 the hook policy, R1 the Healthbars HUD element behind a development flag (§8.8, §9), and increment 6 the status engine and layout modules (§5.4, §6, §9.1, §9.3). None of them is tested in game yet. It lists what Healthbars 26.10.24, with PR #352 applied, gets wrong or relies on against Darktide 1.14.1, the Darktide Mod Framework (DMF) and other mods, and which planned increment fixes each item. Later increments update the entries.

## Claim labels

Every factual claim carries one label.

| Label | Meaning |
|---|---|
| [source] | Read in game, mod or DMF source, with a citation |
| [runtime] | Observed in the running game |
| [measured] | A number from a measurement |
| [expected] | An expectation not yet verified |
| [hypothesis] | An unverified explanation |
| [inferred] | Follows from the cited code but was not observed |

No in-game test has been run for this report. The only [runtime] items come from issue #252 (§3.1, §3.5), one crash during development (§3.6) and the engine call probe run after checkpoint A (§9.1). Planned designs, including every "Planned" column, stay [expected] until their increment lands and is tested. Unlabelled cells in the finding and audit tables are [source].

Citations:
- Game code: `scripts/...lua:LINE` in the decompiled 1.14.1 scripts. Other versions are named, for example "at 1.13.4".
- Mod code: `Healthbars/scripts/mods/Healthbars/X.lua:LINE`, with the revision: 26.10.24, #352, #361 for the #252 fix, R1 for the branch at `3ef23e3`, or inc6 for the end of increment 6, the commit after `90bf9c7` (it changes only `HealthbarMarker.lua`'s `on_enter`); an older commit is named in place, for example `888f3ec`.
- DMF: `dmf/scripts/mods/dmf/...:LINE`; the Darktide Mod Loader: `mods/base/mod_manager.lua:LINE`.
- Other mods: the path inside the mod, at the version named in §1.

## 1. Scope and versions

| Component | Revision read |
|---|---|
| Healthbars 26.10.24 | `main` at `fa6f02c` |
| PR #352 (per-frame cost) | head `3b5b42c`; the modernization branch starts from it |
| Healthbars R1 (Path R, behind a development flag) | branch `healthbars-modernization` at `3ef23e3` |
| Healthbars increment 6 (status engine and layout) | branch `healthbars-modernization`, the commit after `90bf9c7` |
| Darktide | 1.14.1 scripts; 1.13.4 and 1.14.0 where a change is dated |
| DMF | the current release, with `.mod`-declared packages |
| Other mods | Recolor Boss Health Bars 2.4, BossHealthFix 1.0.1, UIThrottle 1.5, Radar 4.0.0, Animation Events (Nexus mod 21), Alf's DMF Extensions 3.0.2, NumericUI from this repository |

- PR #352 rewrites parts of `HealthbarMarker.lua` and adds one line to `Healthbars.lua`: `MarkerTemplate.on_settings_changed()` at line 767 [source]. `Healthbars.lua` line numbers above 766 are therefore one higher in #352. This report cites `Healthbars.lua` at 26.10.24 and `HealthbarMarker.lua` at #352, with the 26.10.24 line where it helps.
- Every function Healthbars hooks still exists in 1.14.1 with compatible parameters (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:27, 106`; `scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:259`; `scripts/extension_systems/health/health_extension.lua:6`; `scripts/extension_systems/health/husk_health_extension.lua:13`; `scripts/managers/attack_report/attack_report_manager.lua:101`; `scripts/extension_systems/behavior/nodes/actions/bt_stagger_action.lua:21, 226`) [source].
- The 1.14.1 hotfix changes 13 script files: player health extensions, the meltagun beam, a crossbow, a Sister Novitiate player passive and a few others. None handles minion health, minion buffs, world markers or the boss HUD [source].
- Increment numbers, renderer paths R and M, and checkpoints A-D (in-game test sessions) follow `healthbars-modernization-plan.md`.
- Not covered here: per-frame cost (`healthbars-performance-report.md`) and the test matrix (`healthbars-regression-tests.md`).

## 2. Lifecycle findings

Context:
- A DMF hot reload calls each mod's `on_unload(false)`, then releases every DMF-held package and removes every hook, all in one frame. It never calls `on_disabled` (`dmf/scripts/mods/dmf/dmf_loader.lua:89-98`) [source]. Healthbars 26.10.24 has no `on_unload` [source].
- `hook_safe` handlers and DMF events run under `xpcall` (`dmf/scripts/mods/dmf/modules/core/hooks.lua:181-186`; `dmf/scripts/mods/dmf/modules/core/events.lua:11-16`; both through `dmf.safe_call_nr`, `dmf/scripts/mods/dmf/modules/core/safe_calls.lua:66-72`) [source].
- Normal `mod:hook` handlers (`dmf/scripts/mods/dmf/modules/core/hooks.lua:164-171`), `hook_require` callbacks (`dmf/scripts/mods/dmf/modules/core/hooks.lua:530-542`, called inside `require` by `dmf/scripts/mods/dmf/modules/core/require.lua:67-81`) and world-marker template callbacks are not protected, so DMF does not catch their errors [source].

| # | Finding | Evidence | Fix |
|---|---|---|---|
| L1 | No `on_unload`. After a hot reload, markers created before it keep the previous instance's cloned template and run its `update_function`. The reloaded instance starts with an empty `_custom_marker_units`, and outside the Psykhanium its resync does not check existing markers, so every tracked enemy gets a second marker. Boss indicator widgets keep what they last drew until the new update hook runs [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:61, 611-622, 819-832` (26.10.24); `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:119, 509-514`; `dmf/scripts/mods/dmf/modules/dmf_mod_manager.lua:37-49`; `dmf/scripts/mods/dmf/modules/core/hooks.lua:500-512`; `scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:401-404` | Done in increment 3: one `teardown()` for `on_unload(false)` and `on_disabled`; the resync never adds a second marker. Not yet tested in game |
| L2 | Per-unit caches (`_custom_marker_units`, last-hit and stagger tables) are weak-keyed and never cleared when a marker goes. The template has no `on_exit`, which vanilla calls on every removal path [source]. `_custom_marker_units[unit]` is set before the add event is sent, and the spectator HUD has no world-marker element, so units that spawn while spectating count as having markers that don't exist until the next HUD init [source]. Whether unit handles are ever collected from weak tables is unknown [hypothesis]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:52-54, 61-67, 517-523, 834-845` (26.10.24); `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:195-201`; `scripts/ui/hud/hud_elements_player.lua:276` (no world-marker entry in `scripts/ui/hud/hud_elements_spectator.lua`); `scripts/managers/player/player_game_states/human_gameplay.lua:498-519` | Increments 9-12 (renderer): path M sets the entry in `on_enter` and clears all caches in `on_exit`; path R replaces world markers |
| L3 | Marker widgets never leave the element's `_widgets_by_name`, so each tracked enemy's 39-pass widget (7 base passes, 16 icon and 16 text slots) stays reachable until the HUD is destroyed [source]. | `scripts/ui/hud/elements/hud_element_base.lua:46-60`; `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:190-227`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:651-806` (#352) | Increments 9-12: path M unregisters the widget name in `on_exit`; path R has no marker widgets |
| L4 | Stale element references. `mod._world_markers` is cleared only in `on_disabled`, `mod._boss_health_element` never. The boss reference flips between the own and the spectator HUD's boss element, and hiding reaches only the last one. `.destroyed` is never checked [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:708-730, 740, 810, 862` (26.10.24); `scripts/ui/hud/elements/hud_element_base.lua:276`; `scripts/ui/hud/hud_elements_player.lua:38`; `scripts/ui/hud/hud_elements_spectator.lua:45`; `scripts/managers/player/player_game_states/human_gameplay.lua:498-519` | Done in increment 3: references dropped by `destroy` hooks, `.destroyed` checked before use, indicators hidden on both HUDs. Not yet tested in game |
| L5 | Markers are removed through the broadcast event `remove_world_marker`, but ids are per-element counters [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:579, 689` (26.10.24); `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:87-104, 168-188` | Done in increment 3: removal through the owning element |
| L6 | The resync accepts units that are `ALIVE` but no longer `HEALTH_ALIVE`, and every new marker starts at `damage_taken = 0`. The first update turns a dying unit's base max health, or a living unit's damage so far, into one damage number and a DPS report [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:466-477` (26.10.24); `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:815, 2469-2512` (#352) | Done in increments 3 and 4: resync over `_unit_to_extension_map` keys with `HEALTH_ALIVE`; a new marker starts from the damage the unit already has, at creation or on its first update |
| L7 | The resync also scans `_health_extensions`, which `HealthSystem` doesn't have, and `_extensions`, which maps extension names to counts [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:617-619, 682-684` (26.10.24); `scripts/extension_systems/health/health_system.lua:24`; `scripts/foundation/managers/extension/extension_system_base.lua:78, 98` | Done in increment 3 |
| L8 | The `HuskHealthExtension.init` hook copies five `HealthExtension` methods onto every husk. The husk class has had its own since 1.1.0, and the setter only runs on the server [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:921-925` (26.10.24); `scripts/extension_systems/health/husk_health_extension.lua:105-126`; `scripts/utilities/attack/damage.lua:238-239`; `scripts/utilities/attack/attack.lua:530-545` | Done in increment 3: dead code removed |
| L9 | Animation Events: Healthbars registers its callbacks in `on_enabled` and also publishes them, and Animation Events collects published definitions in its own `on_all_mods_loaded` without de-duplicating. Each callback can end up registered three times. Every register and unregister also calls `clear_indices()`, which drops Animation Events' per-unit event cache [source]. | `Healthbars/scripts/mods/Healthbars/Healthbars.lua:132-135, 185-208, 242-244, 264` (26.10.24); `animation_events/scripts/mods/animation_events/animation_events.lua:35-37, 97-134, 168-170` | Done in increment 3: one direct, idempotent registration; nothing published, nothing added to `animation_events.events`. Registered once whatever the load order, which also fixes a second bug: with Animation Events loaded after Healthbars, 26.10.24 never registered at all |
| L10 | `Localize` is copied into a local when `HealthbarMarker.lua` loads, so a hook that another mod installs on the global later is bypassed [source]. | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:26` (#352; 26.10.24: 27); `dmf/scripts/mods/dmf/modules/core/hooks.lua:208-210` | Done in increment 3: call-time `Localize` |
| L11 | Unprotected code: vanilla calls `on_enter`, `update_function` and the logic pass directly; the `hook_require` callback indexes three definition tables without nil checks; the add-marker hook is a normal `hook`. Vanilla registers a marker before it builds the widget, so an error while the widget is built leaves a registered marker without a widget, which `_calculate_markers` indexes every frame; an error in `on_enter` leaves the marker with its widget but only partly initialised [source]. | `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:116-130, 279, 509-514`; `Healthbars/scripts/mods/Healthbars/Healthbars.lua:847-859, 949-965` (26.10.24); `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:812-851` (#352) | `hook_require` nil-guarded in increment 3. Planned: definitions built and validated once in protected code (increments 9-12, path M); startup checks (increment 6, §9) |
| L12 | The #352 settings cache is cleared only from `on_setting_changed`; a value written with `mod:set(id, value, false)` stays stale [source]. | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:51-82` (#352); `Healthbars/scripts/mods/Healthbars/Healthbars.lua:767` (#352); `dmf/scripts/mods/dmf/modules/core/settings.lua:58-74` | Done in increment 5: also cleared from `on_settings_reset`, `on_enabled` and `on_game_state_changed` |

Test note: a mod that rebuilds the player HUD after all mods have loaded hides L1's duplicates, because the new world-marker element resets the caches and resyncs. NumericUI does this (`NumericUI/scripts/mods/NumericUI/NumericUI.lua:104-126, 141-167`) [source]. Lifecycle tests run without such mods.

## 3. #252: the hot-reload crash

### 3.1 The report

[runtime] (reported in #252): after a DMF hot reload during a mission, the engine asserted `refcount == 0` while unloading `packages/ui/views/inventory_background_view/inventory_background_view`, with `reference_name = "DMF/Healthbars"` and the reference holder `UIWidget.draw->UIHud_..._UIHud_ui_renderer`. The issue identifies the resource as `content/ui/materials/icons/presets/preset_01`. Cleanup in `on_unload`, `strict_lifetime` on the icon passes, `UIWidget.destroy` on marker removal and retained texture passes did not stop the crash. Removing `inventory_background_view` from `Healthbars.mod` did, but some Healthbars icons need that package.

### 3.2 Mechanism

1. Healthbars 26.10.24 declares four packages (`Healthbars/Healthbars.mod:11-16`). DMF loads each with the reference `"DMF/Healthbars"` before the mod script runs (`dmf/scripts/mods/dmf/modules/dmf_mod_manager.lua:119-126`; `dmf/scripts/mods/dmf/modules/dmf_package_manager.lua:56-58, 66-80, 249-286`) [source].
2. On a hot reload, DMF releases every declared package of every mod in one frame, after `on_unload(false)` (`dmf/scripts/mods/dmf/dmf_loader.lua:89-98`; `dmf/scripts/mods/dmf/modules/dmf_package_manager.lua:293-305`) [source].
3. If that was the package's last reference and one of the 64 async slots is free, `PackageManager.release` starts the native unload in the same call (`scripts/foundation/managers/package/package_manager.lua:5, 201-238, 260-289`) [source].
4. The mod loader then re-runs one mod per frame, so the reloaded Healthbars requests the packages again a few frames later (Darktide Mod Loader, `mods/base/mod_manager.lua:126-149`) [source]. A load cannot cancel an unload that has started; it waits for it to finish (`scripts/foundation/managers/package/package_manager.lua:128-135, 184-186`) [source]. Only a release that went to the overflow queue is cancelled by a later load (`scripts/foundation/managers/package/package_manager.lua:96-106, 222-227`) [source]. That may be why the crash is intermittent [hypothesis].
5. The holder string is the reference context that `UIWidget.draw` pushes while it draws a widget's passes, followed by the renderer's name. For the player HUD, that name ends in `UIHud_ui_renderer` (`scripts/managers/ui/ui_widget.lua:405-406, 712-749`; `scripts/managers/ui/ui_hud.lua:39`; `scripts/managers/ui/ui_manager.lua:468-474, 484`). It names the HUD's renderer, not a widget or a mod [source].
6. `reference_name` belongs to the last owner that released the package; it says nothing about who drew the material (`scripts/foundation/managers/package/package_manager.lua:260-271`) [source].
7. Whether a renderer keeps a material referenced after the widget that drew it stops drawing is not established [hypothesis]. NumericUI's fix for #305 holds icon references until a `hook_safe` on `UIHud.destroy` (`NumericUI/scripts/mods/NumericUI/TeamPlayerPanel.lua:1062`), and its commit message (`9f586ce`) reports that an earlier release, when the panel was destroyed, still crashed [source]. The fix below does not depend on the answer.

### 3.3 Who draws `preset_01`

- Healthbars itself draws it for Melee damage taken, which is on by default, on overhead markers and on boss-bar indicators (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:27` (26.10.24); `Healthbars/scripts/mods/Healthbars/Healthbars_data.lua:454-456`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2124, 2436` (#352; 26.10.24: 2037, 2340)) [source].
- Radar 4.0.0 draws it for berzerker markers (`Radar/scripts/mods/Radar/Radar_enemy_definitions.lua:878-902`) and declares `player_weapon`, `inventory_background_view` and `material_sets/circumstances` in its own `.mod` (`Radar/Radar.mod:14, 15, 27`) [source].
- So the holder in #252 cannot be attributed from the log alone, and Healthbars is not ruled out: the issue found it unlikely to be one of the world-marker widgets it had logged and destroyed, but the boss-bar indicators draw `preset_01` too [source].
- Which Healthbars icon needs which of the four packages has not been checked at bundle level [hypothesis], so the fix holds all four (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:20-25`, #361) [source].

### 3.4 Fix design (increment 2: PR #361)

The branch adopts PR #361 by Vansinnet, which reached the same analysis independently. None of it is tested in game yet, so whether it stops the crash is [expected]. What it does [source]:
1. `Healthbars.mod` keeps declaring the four packages, so DMF still holds its `DMF/Healthbars` references and releases them on a reload (`Healthbars/Healthbars.mod:11-16`).
2. The block after the requires in `Healthbars.lua` runs at module scope, on every load and reload. For each of those packages it calls `Managers.package:load(name, "Healthbars")`, unless `mod:persistent_table("held_packages")` already holds an id for it, and skips a package the game doesn't have (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:14-34`, #361).
3. A stored id is trusted as it is. Nothing else releases a `Healthbars` reference, and the table lives exactly as long as the package manager (below), so an id cannot go stale within a session [source].
4. The references are never released mid-session: not in `on_unload(false)`, not in `on_disabled`. When DMF releases its own references on a reload, these keep every package above zero references. At game exit, `PackageManager:destroy()` releases every remaining id after the UI manager is gone.
5. Icons are not held back until a package reports loaded: after a reload the packages are already loaded, and at game start they finish loading long before the first enemy appears [expected].

This branch first had its own version of the fix: an empty `.mod` package list and a separate module that checked each stored id against the package manager's private load-call records. It was replaced by #361, which is smaller, keeps the `.mod` file as it is and gives players the same result; the branch adds tests for it (`tests/Healthbars/test_packages.lua`).

Why it holds [source]:
- `mod:persistent_table` lives in `Managers.dmf`, which survives DMF reloads, and is keyed by mod name, so the reloaded instance gets the same table (`dmf/scripts/mods/dmf/modules/core/persistent_tables.lua:5-12, 26-41`).
- Each `load()` gets its own load-call item and id, and `reference_count` counts the items per reference name (`scripts/foundation/managers/package/package_manager.lua:25-39, 93-138, 369-384`).
- Global managers are destroyed in reverse creation order. The package manager is created at boot and the UI manager later, in `StateGame`, so the UI manager goes first; `PackageManager.destroy` then releases every remaining id (`scripts/foundation/managers/managers.lua:11-23`; `scripts/game_states/boot/boot_state_init_managers.lua:14`; `scripts/game_states/state_game.lua:282, 295, 318`; `scripts/foundation/managers/package/package_manager.lua:327-337`).
- DMF already loads declared packages whether the mod is enabled or not, and keeps them until a reload or game exit (`dmf/scripts/mods/dmf/modules/dmf_mod_manager.lua:119-135`; `dmf/scripts/mods/dmf/modules/core/toggling.lua:10-32`; `dmf/scripts/mods/dmf/dmf_loader.lua:81-98`). Holding them for the session keeps the memory profile of 26.10.24.

Without a release there is no unload, whichever renderer drew the material [expected]. This also protects consumers that draw the same materials without a reference of their own [expected].

### 3.5 Why `has_loaded()` isn't ownership

- `has_loaded(name)` only reports that the package is resident and not loading (`scripts/foundation/managers/package/package_manager.lua:351-353`). A reference exists only per `load()` call, and the package unloads when its last load-call item is released (`scripts/foundation/managers/package/package_manager.lua:201-238`) [source].
- A consumer that skips `load()` because `has_loaded()` is true holds nothing and loses the package when the real owner releases it [source].
- Healthbars used exactly this gate before #216 (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:296-309` at `888f3ec`, the parent of #216) [source]; it was safe only because nothing released [hypothesis]. The Radar build used for the #252 tests did the same and logged that the package was already loaded [runtime] (reported in #252).

### 3.6 Upgrade caveat and other mods

- A hot reload that switches a running game from 26.10.24 to the fixed build still runs DMF's release of the `DMF/Healthbars` references that 26.10.24 declared [source]. That one reload can still crash [expected]. Restart the game after updating.
- [runtime] On 2026-12-09, a DMF hot reload during development of this overhaul crashed the game. The crash happened while DMF released Radar's own `.mod`-declared packages (reference `DMF/Radar`); a material from them was still referenced by the HUD.
- DMF releases every mod's declared packages the same way (`dmf/scripts/mods/dmf/modules/dmf_package_manager.lua:293-305`) [source], so the #252 mechanism is not specific to Healthbars. Reload tests therefore run only with the minimal load order (DMF, Healthbars, LuaExec), in the hub or the Psykhanium and never in an online mission, and crashes are attributed by `reference_name`.
- Radar 4.0.0 and Healthbars 26.10.24 release `player_weapon`, `inventory_background_view` and `material_sets/circumstances` in the same pass, so neither protects the other [source]. Since increment 2 (#361), Healthbars' own references keep these three loaded through a reload (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:20-34`, #361; `scripts/foundation/managers/package/package_manager.lua:201-238`), so Radar's release no longer unloads them while Healthbars is loaded [expected].
- Proposals only, outside this overhaul: Radar could own its references as in §3.4; DMF could keep declared-package ids across a reload and hand them to the reloaded mod instead of releasing them [expected].

## 4. Health, damage and DPS correctness

| # | Finding | Evidence | Fix |
|---|---|---|---|
| H1 | At death the damage total becomes the breed's base max health for the difficulty, not the unit's real max health. A spawn gets base × `optional_health_modifier` (Havoc, circumstances, hordes, spawners). With a modifier above 1, the kill's final damage number comes out too small, or is missing once the damage before the kill reaches the base value, and DPS is under-reported; below 1, the final number is inflated. The same base value clamps summed damage numbers [source]. | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2258, 2472, 2545` (#352; 26.10.24: 2171, 2375, 2448); `scripts/managers/difficulty/difficulty_manager.lua:38-44`; `scripts/extension_systems/unit_templates/minion_unit_template.lua:180-181`; `scripts/managers/minion/minion_spawn_manager.lua:145-168, 181-183`; `scripts/extension_systems/minion_spawner/minion_spawner_extension.lua:307` | Done in increment 4: the unit's own max health, read once (on creation for an existing unit, else on the first update), used at death and for the clamp. A follow-up reads the health with one getter per frame, `min(max_health, damage_taken())` and the fraction from it, instead of `current_health_percent()` and `total_damage_taken()`: one engine read on a client instead of four (H2) |
| H2 | A unit's max health never changes: `_health` is set only in `init`, and heals lower the damage instead, so a per-unit cache is valid for the unit's life [source]. On the host, `damage_taken()` returns the uncapped internal damage, while the network field that clients read is capped, so the planned read must cap it [source]. `total_damage_taken()`, used today, is capped but costs two engine reads on a husk instead of one [source]. | `scripts/extension_systems/health/health_extension.lua:9, 75-77, 98-100, 106-116, 140-158`; `scripts/extension_systems/health/husk_health_extension.lua:57-59, 75-83` | Design input for increment 4 and its follow-up (H1) |
| H3 | The DPS clock only advances inside `_draw_damage_numbers`, which runs in the logic pass of a drawn marker. #352 also advances it for fully transparent markers that are still drawn, but not for markers beyond 25 m, behind the camera or off screen. Time out of view is missing, so DPS is overstated [source]. | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:90, 518-523, 2738-2744` (#352; 26.10.24: 58, 455-458); `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:345, 404-430, 546-548` | Done in increment 4: the report spans first damage to death in main time, which keeps running while the HUD hides the world markers, and counts only damage dealt while the marker existed. Not yet tested in game |
| H4 | Healing lowers the damage a marker reads, so damage numbers and the DPS report show health removed, not damage dealt. In 1.14, a grudge mark can regenerate a boss's health [source]. | `scripts/extension_systems/health/health_extension.lua:140-158`; `scripts/settings/buff/grudge_marks_buff_templates.lua:257, 321` | None planned; a known limitation |
| H5 | A marker added by the resync starts from zero damage (L6) [source]. | see L6 | Done in increments 3 and 4 (see L6) |

## 5. Darktide 1.14 changes

### 5.1 Boss HUD with up to six bars

- 1.14 shows up to six boss bars instead of two (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:26`; two at line 19 at 1.13.4) [source].
- Groups 1-3 are the static single, left and right definitions (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:40-64`). One boss uses group 1, and n ≥ 2 bosses use groups 2 to n+1 (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:271`), so bosses 3-6 use groups 4-7. Those are created on first use from `right_side_widget_template`, with only `health` and `toughness` widgets (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:493-513`) [source].
- Healthbars adds `healthbars_indicators` to the three static definition tables only (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:847-859`, 26.10.24). Its update hook finds no widget in groups 4+ and skips them (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:861-883`, 26.10.24), so boss bars 3-6 show no indicators and log no error [source].
- Vanilla draws every widget in a group (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:401-404`), so a widget added to a dynamic group is drawn with its bar [source].
- Dynamic groups sit on the `extra_anchor_center` node at y = 180 and x = ±170 or ±510, with 228 px bars (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:463-482`; `scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:114-124`; `scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings.lua:20-23`) [source].
- An indicator widget there must copy the bar's `scenegraph_id` and offset. The non-zero offset selects Healthbars' single-row layout, whose eight 25 px icons with 4 px gaps span exactly 228 px (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:252-257, 2191-2195`, #352) [source].
- Vanilla sorts bars by `boss_health_bar_priority`, so a boss's bar index can change (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:191`). Healthbars keeps its indicator state on the target table, not per bar, which stays correct (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2173-2178`, #352) [source].
- #352 still packs and applies the boss indicators every frame (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2193-2196`, #352) [source].
- Planned, increment 8: widgets for groups 4+ created the way NumericUI #347 does it (§8.7), and placements applied only when they change [expected].

### 5.2 Boss name position

- At 1.13.4 the boss name was centred 15 px below the centre of the bar's node (`scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:33-37` at 1.13.4). At 1.14.1 it is centred 48 px above it, in font size 22, and grudge-mark texts take the place below (`scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:32-38, 41`; `scripts/ui/hud/elements/boss_health/hud_element_boss_name_settings.lua:10`) [source].
- Healthbars centres its two indicator rows 61 px and 32 px above the node's centre, with 25 px icons (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:252, 271, 593-602`, #352) [source].
- The name therefore overlaps the bottom of the upper row and the top of the lower row [expected]; a screenshot will confirm it.
- The README still says the game renders up to two boss bars (`doc/Healthbars/README.md:234`) [source].
- Planned, increment 8: rows moved clear of the name after screenshots with 1, 2 and 3+ bosses; README fixed [expected].

### 5.3 Sister Novitiate

1.14 added these enemy-side effects alongside the Sister Novitiate. Every template below is new in 1.14 except `rending_debuff` and `flamer_assault`, which gained new appliers [source].

| Effect | Template and applier | Healthbars today | Plan |
|---|---|---|---|
| Sanctification | `holy` (`scripts/settings/buff/weapon_buff_templates.lua:3125-3205`), applied for example by the whip ability (`scripts/settings/equipment/weapon_templates/combat_abilities/dauntless_whip.lua:320`) | not shown | Increment 13 (§5.4) |
| Whip shock | `dauntless_whip_electrocution` and `_upgraded`, keyword `electrocuted` (`scripts/settings/buff/weapon_buff_templates.lua:3055-3065, 3117-3118`; `scripts/settings/equipment/weapon_templates/combat_abilities/dauntless_whip.lua:327-328`) | Electrocuted | none needed |
| Whip rending | `rending_debuff` (`scripts/settings/equipment/weapon_templates/combat_abilities/dauntless_whip.lua:326`) | Brittleness indicator | none needed |
| New burns | the new flamer pistol gas (`scripts/settings/projectile/flamer_gas_templates.lua:21-50, 66-95`) and the new two-handed maul's weapon buffs (`scripts/settings/equipment/weapon_templates/mauls_2h/maul_2h_p1_m1.lua:1814-1815`; `scripts/settings/buff/weapon_buff_templates.lua:3278-3338`) apply `flamer_assault` | Burn | none needed |
| Icon of Purity vs monsters and captains | `dauntless_ability_banner_vs_monsters_damage_taken_multiplier` (`scripts/settings/buff/archetype_buff_templates/dauntless_buff_templates.lua:223-258`) | missing from Increased total damage taken | Increment 7 (§6) |
| Taunt | `dauntless_taunted` (`scripts/settings/buff/weapon_buff_templates.lua:1300-1301`) | not shown | Not doing (§10) |
| Blade-and-shield blessings | `combatsword_shield_p1_melee_attack_speed_debuff` and `_and_damage_debuff` (`scripts/settings/buff/weapon_buff_templates.lua:3436-3458`) | not shown | Not doing |
| Maul hit-mass blessing | `stackable_hit_mass_reduction_debuff` (`scripts/settings/buff/weapon_buff_templates.lua:1604-1614`; `scripts/settings/equipment/weapon_traits/weapon_traits_bespoke_maul_2h_p1.lua:411, 425`) | not shown | Not doing |
| Double-tag marks | `dauntless_passive_double_tag_co_strikes_minion_tag` and `_oath_minion_tag` (`scripts/settings/buff/archetype_buff_templates/dauntless_buff_templates.lua:4381, 4436`) | not shown | Not doing |

### 5.4 Sanctification (`holy`), which must never count as Burn

- `holy` is an interval buff for minions only: duration = interval = 20 / 20 = 1 s, 20 stacks with a cap of 20, one stack removed per interval after the window, start time refreshed on every new stack (`scripts/settings/buff/weapon_buff_templates.lua:3120-3144`) [source]. Its damage tick runs only on the server (`scripts/settings/buff/weapon_buff_templates.lua:3184-3185`), and `attack_interval = 0.4` is stored but never read (`scripts/settings/buff/weapon_buff_templates.lua:3142, 3147`) [source].
- A stack count of N therefore means about N seconds left, on host and client alike [source]. Each added or removed stack is an RPC, so the client's stack count is reliable (`scripts/extension_systems/buff/minion_buff_extension.lua:403-441`) [source].
- It carries the `burning` keyword, like `flamer_assault`, `warp_fire` and `phosphor_burn` (`scripts/settings/buff/weapon_buff_templates.lua:75-77, 129-131, 2492-2493, 3134-3136`), and the game's `MinionState.is_burning` treats all of them as burning (`scripts/utilities/minion_state.lua:88-92`) [source].
- Burn and `holy` are separate stacking entries and can be on one enemy at once (`scripts/extension_systems/buff/buff_extension_base.lua:484-536`) [source].
- Healthbars' Burn reads only `current_stacks("flamer_assault")` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1541`, #352; 26.10.24: 1469). `holy` is therefore not counted as Burn today, and it is not shown at all [source].
- Keyword-based detection would merge the two, so the status engine uses explicit template lists: since increment 6, Burn's only source is `flamer_assault` (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:155`, inc6) [source], and a unit test checks that `holy`, `warp_fire` and `phosphor_burn` feed no other DoT [measured, offline].
- Its infinite-duration hook keys on `infinite_holy_debuff`, which no 1.14.1 script grants (`scripts/settings/buff/weapon_buff_templates.lua:3137-3139`; `scripts/settings/buff/buff_settings.lua:25`) [source].
- The display name "Sanctification" is [expected]: the talents format the glossary term `loc_term_glossary_dauntless_holy_debuff` (`scripts/settings/ability/archetype_talents/talents/dauntless_talents.lua:188`), and the particles are named `dauntless_sanctification` (`scripts/settings/burning/burning_settings.lua:185, 193`). Increment 13 reads the term with `Localize` in game.
- Planned, increment 13 [expected]:
  - its own toggle, on by default;
  - display modes Stacks, Time (s) and Icon only;
  - an unused `presets/preset_XX` icon from the package Healthbars already holds, in pale gold;
  - placed after Phosphor Burn and gated by the per-enemy DoT switch;
  - also shown on boss bars;
  - 12 languages, using the official term through `Localize` with a fallback.

### 5.5 Other 1.14 changes that matter here

- Every buff template with `max_stacks` and no `max_stacks_cap` now gets `max_stacks_cap = max_stacks` (`scripts/settings/buff/buff_templates.lua:15-17`; absent at 1.13.4) [source]. This drives §7.
- Minion buffs can pause their timer while a keyword is present (`scripts/extension_systems/buff/buffs/buff.lua:38-53`). Only `flamer_assault` and `holy` use it (`scripts/settings/buff/weapon_buff_templates.lua:78-80, 3137-3139`), and nothing grants their keywords [source].
- The new breed `chaos_poxwalker_spewer` is tagged special (`scripts/settings/breed/breeds/chaos/chaos_poxwalker_spewer_breed.lua:60-64`). It gets a per-enemy entry under Specials, on by default, with no code change (`Healthbars/scripts/mods/Healthbars/Healthbars_data.lua:126-145`) [source].
- `BtStaggerAction.enter` can now shorten `stagger_time` for melee pushes, inside `enter` itself (`scripts/extension_systems/behavior/nodes/actions/bt_stagger_action.lua:139-155`). Healthbars' `hook_safe` runs after `enter`, so it reads the final value [source].

## 6. Status indicator audit

Every tracked template body is unchanged between 1.13.4 and 1.14.1, except `flamer_assault` (infinite-duration hook added) and `zealot_bled_enemies_take_more_damage_effect` (explicit `max_stacks_cap` added) [source]. The talent settings behind the values are unchanged too [source]. With the 1.14 implicit cap (§5.5), Healthbars' own `cap` clamps no longer change any result [source]. Mod lines are at #352.

| Indicator | Reads | Values vs 1.14.1 | Missing sources, dead fallbacks |
|---|---|---|---|
| Bleed | `current_stacks("bleed")` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1492`) | 1.5 s window, 0.5 s interval, cap 16, draining (`scripts/settings/buff/weapon_buff_templates.lua:253-263`); no time mode [source] | missing, Mortis only: `hordes_ailment_infinite_minion_bleed` from the Veteran shout and `hordes_buff_bleeding_and_burning_on_melee_hit_ailment` carry `bleeding`, have no duration and are not read (`scripts/settings/buff/hordes_buff_templates.lua:522-534, 563-568`; `scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_veteran_buff_templates.lua:134-160`; `scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_generic_buff_templates.lua:503-563`) [source] |
| Chordclaw Bleed | `bleed_long` stacks; Time (s) = 9.5 × progress (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:867-869, 1506-1516`) | 9.5 s, 0.375 s, cap 18, draining (`scripts/settings/buff/weapon_buff_templates.lua:293-303`) [source] | time blank for up to 18 × 0.375 = 6.75 s while stacks drain [source] |
| Burn | `flamer_assault` only (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1541`) | 4 s, 0.5 s, cap 31, `burning` (`scripts/settings/buff/weapon_buff_templates.lua:65-80`) [source] | missing: liquid-area burns such as the fire grenade's `flame_grenade_liquid_area` and `fire_burninating` (`scripts/settings/liquid_area/liquid_area_templates/player_liquid_area_templates.lua:6-11`; `scripts/settings/buff/liquid_area_buff_templates.lua:140-164, 355-380`), and the Mortis-only `hordes_buff_bleeding_and_burning_on_melee_hit_ailment` (`scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_generic_buff_templates.lua:503-563`), all carrying `burning` [source]; must stay template-based because of `holy` [source] |
| Phosphor Burn | `phosphor_burn`, presence; Time (s) = 20 × progress (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:871-873, 1558-1568`) | 20 s, 0.55 s, cap 1 (`scripts/settings/buff/weapon_buff_templates.lua:2482-2493`) [source] | cap 1: every re-hit is a silent refresh on clients [source] |
| Warpfire / Soulblaze | `warp_fire` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1591`) | 8 s, 0.75 s, cap 31 (`scripts/settings/buff/weapon_buff_templates.lua:119-131`) [source] | none known |
| Toxin | sum of three neurotoxin templates and `exploding_toxin_interval_buff` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1606-1610`) | windows 4, 0.35, 2.6 and 4 s, caps 30-31 (`scripts/settings/buff/weapon_buff_templates.lua:1467-1534, 1615-1624`) [source] | `exploding_toxin_interval_buff` has no keyword, so only a template list finds it [source]; missing, Mortis only: `hordes_buff_broker_self_propagating_toxin_debuff`, which carries `toxin` and deals damage every 0.85 s (`scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_broker_buff_templates.lua:213-215, 252-269, 305-322`) [source] |
| Stagger | host: `stagger_time` from the `BtStaggerAction.enter` hook and the blackboard's `num_triggered_staggers`; client: Animation Events estimate (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1365-1452`) | compatible with the 1.14 push clamp (§5.5) [source] | none |
| Brittleness indicator | Σ stacks × per-stack % over 7 templates, only on Flak, Carapace, Maniac and Unyielding (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:854-862, 1256-1261`) | 2.5 % × 16, 10 % × 2, 1 % × 20, 2.5 % × 15, 25 % × 1, 15 % × 1 and the Mortis grenade's 75 % × 6, all as in source (`scripts/settings/buff/weapon_buff_templates.lua:384-430, 976-985, 2472-2481`; `scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_grenade_buff_templates.lua:309, 342-351`; `scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_buffs_data.lua:278-283`) [source] | missing: the Hive Scum passives' `broker_passive_ranged_apply_brittleness_stack` and `broker_passive_melee_apply_brittleness_stack`, 10 % × 2 each, 5 s (`scripts/settings/buff/archetype_buff_templates/broker_buff_templates.lua:3104-3120, 3135-3151`) [source] |
| Electrocuted | `has_any_keyword` over the 6-keyword `electrocuted` group (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1618-1633`) | group in `scripts/settings/buff/buff_settings.lua:38-45`; the 1.14 whip shock is covered [source] | dead: the single-keyword fallback (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:34-37`) and `_has_any_keyword`'s `has_keyword` loop (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:954-962`), because both APIs exist (`scripts/settings/buff/buff_settings.lua:64-65`; `scripts/extension_systems/buff/buff_extension_base.lua:958`) [source] |
| Weapon Malfunction | keyword `weapon_malfunction` on a 15-breed list (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1273-1289, 1634-1651`) | template unchanged (`scripts/settings/buff/weapon_buff_templates.lua:2523-2562`) [source] | none known |
| Skullcrusher | `increase_damage_received_while_staggered`, 10 % per stack, cap 8 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:877-881`) | 0.1 `damage_vs_staggered`, 5 s, 8 stacks (`scripts/settings/buff/weapon_buff_templates.lua:353-367`) [source] | dead: the entry named `damage_vs_staggered` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:880`) is a stat name, not a template [source] |
| Thunderstrike | `increase_impact_received_while_staggered`, 10 % per stack, cap 8 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:885-889`) | 0.1 `impact_modifier`, 5 s, 8 stacks (`scripts/settings/buff/weapon_buff_templates.lua:343-352`) [source] | dead: the entry named `impact_modifier` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:888`) [source] |
| Melee damage taken | number of active sources × 15 % (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:900-903, 1783-1791`) | both sources 0.15, 5 s, 1 stack (`scripts/settings/buff/archetype_buff_templates/ogryn_buff_templates.lua:3180-3189`; `scripts/settings/buff/archetype_buff_templates/adamant_buff_templates.lua:3665-3674`; `scripts/settings/talent/talent_settings_ogryn.lua:124-127`; `scripts/settings/talent/talent_settings_adamant.lua:400-403`) [source] | none known; this is the `preset_01` icon of #252 |
| Increased total damage taken | 5 additive modifiers, 5 multipliers, Focus Target 1.05ⁿ (cap 6), Enfeeble × 1.10 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:920-943, 1020-1068`) | all values match; Soften Them Up is still +15 % (`scripts/settings/buff/archetype_buff_templates/ogryn_buff_templates.lua:781-790`) [source] | missing: Icon of Purity × 1.15, or × 1.30 within 10 m (`scripts/settings/buff/archetype_buff_templates/dauntless_buff_templates.lua:223-258`; `scripts/settings/talent/talent_settings_dauntless.lua:203-207`); Arbites whistle electrocution × 1.1 (`scripts/settings/buff/weapon_buff_templates.lua:1150-1164`; `scripts/settings/ability/shout_target_templates.lua:12`); the Mortis Zealot stun-grenade debuff `hordes_buff_increase_next_hit_damage`, +250 % until the next hit that isn't buff damage (`scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_zealot_buff_templates.lua:194-248`; `scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_zealot_buffs_data.lua:22-34`) [source] |
| Empyric Shock | `psyker_force_staff_quick_attack_debuff`, 1.06ⁿ, cap 5 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:894-896, 1236-1254`) | 1.06 warp damage taken, 10 s, 5 stacks (`scripts/settings/buff/archetype_buff_templates/psyker_buff_templates.lua:3566-3575`) [source] | none known |
| Sanctification | nothing | `holy` (§5.4) [source] | missing entirely [source]; increment 13 |

Notes:
- The total uses `(1 + Σ modifiers) × Π multipliers`. That matches the generic damage-taken part of the game's calculation (`scripts/utilities/attack/damage_calculation.lua:647-649`) and the stat types (`scripts/settings/buff/buff_settings.lua:799-800`) [source].
- Type-specific stats are left out on purpose (§10): melee, ranged, warp, burning and toxin, for example `broker_increased_toxin_damage` and the Mortis `hordes_buff_elemental_weakness` (`scripts/settings/buff/archetype_buff_templates/broker_buff_templates.lua:2857-2864`; `scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/hordes_legendary_grenade_buff_templates.lua:294-307`) [source].
- The banner's 10 m tier depends on the buff's `source_unit`, which `rpc_add_buff` does not send. A client therefore always computes × 1.15, and only the host can show × 1.30 (`scripts/settings/buff/archetype_buff_templates/dauntless_buff_templates.lua:239-254`; `scripts/extension_systems/buff/buff_extension_base.lua:1468-1476`) [source].
- Enfeeble counts at most once, as × 1.10, but the game multiplies every active multiplier buff, so two different Enfeeble templates on one enemy give × 1.21 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1058-1060`, #352; `scripts/extension_systems/buff/buffs/buff.lua:776-781`) [source].
- Each Skullcrusher and Thunderstrike poll makes one extra `current_stacks` call for its dead entry, two in Time (s) mode, and each returns 0 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:877-889, 1109-1111, 1170-1174, 1707-1713, 1743-1749`, #352; `scripts/extension_systems/buff/buff_extension_base.lua:659-663`) [source]. Since increment 6 they cost nothing: a poll looks up each buff's own template name in a table of the tracked names, and no buff has these (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:1633`, inc6) [source].
- Increment 6 (built, not tested in game) replaced `DEBUFF_DEFS` with a data registry, one entry per indicator with explicit template lists (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:145-245`, inc6) [source]. It keeps 26.10.24's values as literals, the dead entries and the single-keyword fallback included, so the table above still describes what each indicator reads and computes; a parity check against the earlier marker file shows the same values, texts and colours [measured, offline].
- The buff audit (`tests/Healthbars/tools/audit_buffs.lua`, regression test UT-17) lists the game's templates with a DoT keyword, a damage-taken stat or `rending_multiplier` that the registry does not track. Its first run, offline on the 1.14.2 scripts, lists 114 (28 DoT, 69 damage taken, 17 rending), among them every missing source in the table and the Mortis stun grenade's `hordes_buff_increase_next_hit_damage`; the others, many of them player buffs that carry the same stats, still need the review [measured, offline].
- Planned [expected]: increment 7 reads the values from `BuffTemplates` where they are static, combined per stat type like `Buff._calculate_stat_buffs`, adds the banner and whistle multipliers and removes the dead fallbacks.

## 7. Timers on host vs non-host client

### 7.1 How minion buffs reach a client

- Each stack is one `rpc_add_buff`, carrying the template, a server index, the owner and a lerp value, but no start time or duration. The client starts its copy at its own latest fixed time (`scripts/extension_systems/buff/buff_extension_base.lua:1468-1479`; `scripts/extension_systems/buff/minion_buff_extension.lua:403-434`) [source].
- Start-time and extra-duration sync exists only for player buffs (`scripts/extension_systems/buff/player_unit_buff_extension.lua:188-204`; `scripts/extension_systems/buff/buffs/buff.lua:620-621, 697-698`) [source].
- Clients never remove a minion's stacks themselves; an expired copy stays until `rpc_remove_buff` arrives (`scripts/extension_systems/buff/minion_buff_extension.lua:393-401, 436-441`) [source].
- A hot join sends every existing minion buff only to the joining client, which starts each copy at the join time; other clients keep their timers (`scripts/extension_systems/buff/minion_buff_extension.lua:33-74`; `scripts/extension_systems/buff/buff_extension_base.lua:1468-1471, 1481-1484`) [source].
- Clients have no behaviour blackboard for minions: the husk template adds none (`scripts/extension_systems/unit_templates/minion_unit_template.lua:64, 368-542`). Stagger and weapon-malfunction timing is host-only: the malfunction ends at the blackboard's `weapon_malfunction.malfunctioning_time`, and the `minion_weapon_malfunction` buff the behaviour tree adds has no duration (`scripts/extension_systems/behavior/utilities/bt_enter_hooks.lua:113-135`; `scripts/extension_systems/behavior/nodes/actions/bt_weapon_malfunction_action.lua:57-69`; `scripts/utilities/minion_state.lua:130-138`; `scripts/settings/buff/weapon_buff_templates.lua:2523-2562`) [source]. The 12 s `minion_weapon_malfunction_restricted_ranged_combat` that five breeds also get is capped at 1, so its re-applications are silent refreshes (§7.2; `scripts/utilities/minion_state.lua:124-128`; `scripts/settings/buff/weapon_buff_templates.lua:2597-2603`) [source].

### 7.2 #157 root causes

1. **Unreplicated refreshes at the stack cap.**
   - At the cap, a new application only refreshes the start time on the server and sends nothing (`scripts/extension_systems/buff/buff_extension_base.lua:614-644`; `scripts/extension_systems/buff/minion_buff_extension.lua:266-283`) [source].
   - An applier at its own maximum does the same through `refresh_duration_of_stacking_buff` (`scripts/extension_systems/buff/buff_extension_base.lua:646-651`; `scripts/settings/buff/buff_utils.lua:73-78`) [source].
   - The 1.14 implicit cap (`scripts/settings/buff/buff_templates.lua:15-17`) added caps to Skullcrusher and Thunderstrike (8), the pickaxe debuff (8), Empyric Shock (5), `rending_burn_debuff` (20), the shotgun and phosphor rending debuffs, Soften Them Up, Virulent Strain, Valuable Distraction and both melee damage taken sources (1), all of which refresh on stack (`scripts/settings/buff/weapon_buff_templates.lua:333-342`; `scripts/settings/buff/archetype_buff_templates/broker_buff_templates.lua:3237-3245`; `scripts/settings/buff/archetype_buff_templates/ogryn_buff_templates.lua:465-474`) [source]. Its caps on Focus Target (6), Warp Rupture and the Nuncio-Aquila debuff (1) change no timer: Warp Rupture does not refresh on stack, and the other two have no duration (`scripts/settings/buff/archetype_buff_templates/veteran_buff_templates.lua:3460-3467`; `scripts/settings/buff/archetype_buff_templates/psyker_buff_templates.lua:442-451`; `scripts/settings/buff/archetype_buff_templates/adamant_buff_templates.lua:462-469`) [source].
   - Skullcrusher's applier allows 31 stacks (`scripts/settings/buff/weapon_traits_buff_templates/base_weapon_trait_buff_templates.lua:540-541`). At 1.13.4 every hit above 8 added a replicated stack; at 1.14.1 every hit at 8 is a silent refresh [source].
   - A client's countdown then runs out and goes blank while the effect continues on the server [expected].
2. **Draining DoTs keep stacks after `duration_progress` reaches 0**, on host and client.
   - After the window, one stack goes per interval tick (`scripts/extension_systems/buff/buffs/buff.lua:57-61`; `scripts/extension_systems/buff/buffs/interval_buff.lua:42-44, 56-64`; `scripts/extension_systems/buff/buff_extension_base.lua:221-234`) [source].
   - Healthbars computes `duration × progress`, gets nothing and hides the time (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1162-1199`, #352; `doc/Healthbars/README.md:215`) [source].
3. **Hard-coded durations** (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:854-896`, #352) instead of `Buff:duration()`, which includes `duration_per_stack`, `extra_duration` and the burning-duration multiplier (`scripts/extension_systems/buff/buffs/buff.lua:579-596`; `scripts/extension_systems/buff/buffs/interval_buff.lua:50-54, 66-118`) [source].

### 7.3 #159

- Time (s) exists today for Chordclaw Bleed, Phosphor Burn, the Brittleness indicator, Stagger (host only), Skullcrusher, Thunderstrike and Empyric Shock (`Healthbars/scripts/mods/Healthbars/Healthbars_data.lua:265, 301, 382, 410, 429, 448, 500`, both revisions) [source].
- With progress × fixed duration, a time is right only for buffs that don't drain and whose `Buff:duration()` equals the hard-coded value, and on a client only while refreshes are still replicated, below the stack cap or the applier's maximum (§7.2) [expected].
- Increment 14 offers Time (s) wherever the model below gives a reliable value [expected].

### 7.4 Planned timer model (increment 14)

Planned [expected]: computed per buff instance, from `buff:duration()`; `{min, max}` intervals use the mean. On clients, draining DoTs show stack-based estimates, every unknown time is hidden, and "0" never shows while stacks remain. The silent-refresh threshold is the stack count from which refreshes are no longer replicated: the template cap, or the applier's maximum if lower.

| Case | Host | Non-host client |
|---|---|---|
| Non-decaying (`start + duration() - t`) | exact | exact while stacks < silent-refresh threshold; hidden at/above it, after the copy `finished()`, after hot join |
| Draining DoT (bleed, chordclaw, burn, warpfire, toxins, phosphor) | window end, then first tick after it + (stacks-1) × interval | ≈ max(0, start + duration - t) + stacks × interval |
| Sanctification (`holy`) | ≈ stacks × 1 s | ≈ stacks × 1 s |
| Electrocution, weapon malfunction, melee damage taken, Soften Them Up | exact (max over instances); weapon malfunction from the blackboard's `weapon_malfunction.malfunctioning_time`, because `minion_weapon_malfunction` has no duration; electrocution hidden while an instance without a duration, such as Smite's or chain lightning's, is active | presence only |
| Infinite-duration keyword active | hidden | hidden |

## 8. Optional dependencies and other mods

### 8.1 Animation Events

- Optional since 26.10.24: `info.json` lists it under `self_after`, not `required`, and `Healthbars.mod` lost its `load_after` in `fd92035` [source].
- It feeds only the client-side estimated Stagger icon, which never shows a countdown (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1365-1422, 1455-1457`, #352) [source].
- Healthbars detects it by checking three of its functions and four of its tables (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:247-262`, 26.10.24) [source].
- Healthbars registers every stagger animation in `BreedActions` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:93-101`, 26.10.24). Animation Events learns a unit's event indices by playing each registered event on it (`animation_events/scripts/mods/animation_events/animation_events.lua:47-82`), and `clear_indices()` forces that again for every unit (L9) [source].
- Increment 3 registers the pack and callbacks directly and only once, and calls `clear_indices()` only when something was added (`Healthbars/scripts/mods/Healthbars/Healthbars.lua`, `register_animation_events_definitions`) [source]. Runs with and without Animation Events, and in both load orders, at checkpoint B [expected].

### 8.2 Alf's DMF Mod Settings Extensions

- Optional; no load-order entry since 26.10.24 (`fd92035`) [source].
- Healthbars' settings carry `tab` fields and dropdown options with `icon`, `icon_colour` and `icon_style` (`Healthbars/scripts/mods/Healthbars/Healthbars_data.lua:48-61, 152`) [source].
- DMF's own options view draws `icon` and `icon_style` (`dmf/scripts/mods/dmf/modules/ui/options/dmf_options_view_content_blueprints.lua:850-863, 947-964`); Alf's extension reads `icon_colour` (`Alfs_DMF_Extensions/scripts/mods/Alfs_DMF_Extensions/modules/dropdown_icons.lua:25-50, 117-122`) [source].
- The README lists two presentation-only issues with Alf's tabbed interface (`doc/Healthbars/README.md:52-57`) [source]; this report has not re-checked them.
- Those dropdown icons come from the same packages as the HUD icons. With §3.4 they stay loaded for the session, also while Healthbars is disabled [expected].
- New settings use `dropdown_option`, so both menus show their icons [expected].

### 8.3 Recolor Boss Health Bars

- Its `hook_safe` on `HudElementBossHealth.init` sets `_max_health_bars` to lines × columns, 3 × 4 = 12 by default (`RecolorBossHealthBars/scripts/mods/RecolorBossHealthBars/RecolorBossHealthBars.lua:377-379`; `RecolorBossHealthBars/scripts/mods/RecolorBossHealthBars/RecolorBossHealthBars_data.lua:118-121, 133-136`) [source].
- Its `hook_safe` on `_setup_widget_groups` appends groups cloned from the left and right definitions and sets the offset of every widget in them (`RecolorBossHealthBars/scripts/mods/RecolorBossHealthBars/RecolorBossHealthBars.lua:381-436`) [source].
- Because `hook_require` changes the shared definition tables, the clones include `healthbars_indicators` and move with their bar. A non-zero Y offset selects the single-row layout (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2191-2195`, #352; `doc/Healthbars/README.md:235-236`) [source].
- Load order does not matter: `hook_require` applies to every past and future instance of the file (`dmf/scripts/mods/dmf/modules/core/hooks.lua:452-476`) [source].
- Recolor creates as many groups as its bar limit needs, so vanilla never creates a dynamic group and its dynamic-group path stays dormant with it [source]. Vanilla still sizes the health and toughness fills of every group from index 4 for a 228 px extra bar, Recolor's 305 px bars included (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:235-257, 305, 362`; `scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:316, 337`) [source].
- Its update hook indexes `widget_group.health` without a nil check (`RecolorBossHealthBars/scripts/mods/RecolorBossHealthBars/RecolorBossHealthBars.lua:255-287`). That is safe while the group count covers the limit, and DMF would catch an error there [source].
- The 1.14 name position (§5.2) applies to its rows too [expected]. The README already lists overlaps on stacked rows (`doc/Healthbars/README.md:298`) [source].
- Planned, increment 8: dynamic-group widgets only for groups vanilla created, marked so they are not confused with Recolor's clones; Recolor on and off at checkpoint C [expected].

### 8.4 BossHealthFix

- A plain `hook` on `HudElementBossHealth.update` removes active and queued targets that have neither `HEALTH_ALIVE` nor a health extension, before vanilla and before every `hook_safe` (`BossHealthFix/scripts/mods/BossHealthFix/BossHealthFix.lua:33-35, 41-90, 97-101`) [source].
- In 1.14.1 the crash sites it guards are behind `HEALTH_ALIVE` or a fresh `has_extension` (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:275, 286, 312, 324-325`), so what it still does is drop stale targets [source].
- Healthbars keeps its indicator state on the target table and fetches the buff extension again each frame, so pruned targets simply lose their state (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2159-2178`, #352) [source]. The two mods should therefore stay compatible; checkpoint C checks it [expected]. No change is planned.

### 8.5 UIThrottle

- It hooks `HudElementWorldMarkers.update` and runs marker logic at `world_markers_fps` (30) and positions at `world_markers_position_fps` (60) (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:25-35, 329-385`) [source].
- It wraps `update_function` in place on every registered template and on each per-marker clone (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:259-290, 367`). Healthbars registers its module-level template table by reference (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:739`, 26.10.24), so the wrapper is written onto Healthbars' own table [source].
- On skipped logic frames `update_function` isn't called; on due frames it gets the accumulated `dt` [source]. Its own `remove_dead_markers` checks `marker.remove` and `ALIVE`, like vanilla (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:314-327`) [source].
- Other HUD elements with their own `update`, DMF-injected ones included, are throttled to `general_hud_fps` (30), unless they are protected, have a dedicated rate or carry an exemption field such as `_ui_throttle_exempt` (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:9-21, 182-207, 568-662, 693-698`; `scripts/managers/ui/ui_hud.lua:229-244`) [source].
- That covers `HudElementBossHealth`, so Healthbars' boss hook runs at that rate with accumulated `dt` [source].
- Path R's element carries `_ui_throttle_exempt`, so UIThrottle leaves its update alone (§8.8) [source]; it also places its bars in its draw, which UIThrottle does not throttle [source]. Path R therefore shows no throttle lag, a change from today's markers, whose positions follow UIThrottle's rate [expected].
- Planned: teardown removes the template entry instead of restoring function fields; one test run with UIThrottle at 30/60 (checkpoint B, CMP-08 and R-05) [expected].

### 8.6 Radar

- Radar 4.0.0 declares 23 packages in its `.mod` (`Radar/Radar.mod:11-35`), so a DMF reload releases them exactly like Healthbars' (§3.6) [source].
- Its berzerker markers draw `preset_01` (§3.3) [source].
- Healthbars does not call Radar and Radar does not call Healthbars [source].
- Planned: no change to Radar; the written proposal for its package ownership is in §3.6 [expected].

### 8.7 NumericUI's boss-bar fix pattern (#347)

NumericUI fixed the same 1.14 gap for its numbers [source]:
- Its `hook_require` adds its definitions to `right_side_widget_template` (`NumericUI/scripts/mods/NumericUI/BossHealth.lua:134-155`).
- Its update hook creates the widgets once per dynamic group, only when the group index is above 3 and they are missing, named the way vanilla names the bar's widgets (`NumericUI/scripts/mods/NumericUI/BossHealth.lua:223-241, 243-262`).
- It marks them on the content (`_numericui_dynamic`) to tell them apart from static widgets that other mods copy into their own groups (`NumericUI/scripts/mods/NumericUI/BossHealth.lua:236`).
- It copies `scenegraph_id` and offset from the bar (`NumericUI/scripts/mods/NumericUI/BossHealth.lua:179-199`).
- A `hook_safe` on `event_boss_hud_update_dynamic_bar_anchors` lays them out again whenever vanilla does (`NumericUI/scripts/mods/NumericUI/BossHealth.lua:309-321`).

Healthbars increment 8 follows the same pattern [expected].

### 8.8 Path R's HUD element (R1)

R1 of Path R draws the healthbars from a HUD element of Healthbars' own instead of world markers. It is built behind a development flag and not tested in game; with the flag at its default nothing below runs except the registration. Mod lines in this section are at R1.

**Class name.**
- The element's class is `HudElementHealthbarsOverhead` (`Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua:23`) [source].
- `class()` keeps every class in the global `CLASSES` table by name (`scripts/foundation/utilities/class.lua:58-104`), so another mod's class of the same name would share one table, and DMF refuses to inject a second element of a name a HUD already has (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:99-102`) [source]. The name carries the mod's name for that reason; none of the other mods this report covers uses it [source].
- The class clears `begin_update` and `end_update` after `class()` on every run of the file, as `class()` copies the base class's methods in each time, and UIHud calls them only when present (`Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua:34-35`; `scripts/foundation/utilities/class.lua:58-104`; `scripts/managers/ui/ui_hud.lua:388-396`) [source]. That saves a render pass per frame for an element without widgets.

**Registration** (`Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:122-154`; `Healthbars/scripts/mods/Healthbars/Healthbars.lua:1496`) [source]:
- `mod:register_hud_element` with the world-marker element's visibility groups (`alive`, `communication_wheel`, `player_in_danger_zone`) and HUD scale (`scripts/ui/hud/hud_elements_player.lua:275-285`), so the bars update and draw exactly when the markers do; no package and no `allowed_game_modes`.
- It is registered whatever the renderer, as the last statement of `Healthbars.lua`. Its validation function returns true only with Path R, Healthbars enabled, a player HUD (the spectator HUD's params carry a `renderer_name`, `scripts/managers/ui/ui_manager.lua:464-494`) and a game mode other than `hub`, `hub_singleplay` and `prologue_hub`. UIHud calls it before it requires the file, so a false costs nothing per frame (`scripts/managers/ui/ui_hud.lua:249-268`).
- DMF runs the element's file again for every HUD that creates it (`dmf/scripts/mods/dmf/modules/core/require.lua:66-70`; `dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:104-106`), so the file keeps no state.
- Spectating: the spectator HUD has no world-marker element and gets no Path R element either, so spectating shows no overhead bars, as today [source].
- If a player HUD that should have the element has none attached, because the element failed to load and DMF then dropped its registration (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:218-232, 244-260`), Healthbars logs one warning from `event_player_hud_created` and does not register again (`Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:387-438`) [source].

**UIThrottle exemption.**
- UIThrottle 1.5 wraps every HUD element that UIHud adds (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:693-698`), DMF-injected ones included, since DMF injects through `UIHud._setup_element` and `_add_element` (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:104-106`; `scripts/managers/ui/ui_hud.lua:229-268`) [source].
- An element with a true `_ui_throttle_exempt` keeps its own update; UIThrottle reads the flag with normal indexing, so a class field counts, and marks the element `exempt` (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:182-207, 601-606`) [source]. Path R's class sets it (`Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua:28`) [source]. UIThrottle never wraps a `draw` [source].
- Without the flag, UIThrottle would run the element's update at `general_hud_fps` (30) with accumulated `dt` (§8.5), so health reads and timers would run late [inferred]. The harness's `status` reports the mode the element got; checkpoint B expects `exempt` (R-05) [expected].

**DMF internals on the development path.** The live renderer switch `mod.dev_set_renderer(name)` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:1449-1492`) is for development only; nothing in the mod calls it [source]. It uses:
- `mod:persistent_table("dev")`, a public DMF function, for the flag: it outlasts a hot reload and is never written to the settings file (`dmf/scripts/mods/dmf/modules/core/persistent_tables.lua:5-12, 26-41`) [source].
- `dmf.remove_injected_hud_elements(mod)` and `dmf.inject_hud_elements(mod)`, which DMF lists under its internal functions, not under the `DMFMod` methods (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:241-265`) [source]. The switch checks that both exist, and without them it logs that the switch takes effect at the next HUD [source].
- The order matters [source]:
  - DMF marks an element INJECTED for every HUD it was offered to, also when its validation said no, and injects only one that is not marked (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:95-97, 104-108`).
  - Removing resets the mark to REGISTERED, takes the element out of the HUD's `_elements_array` with `table.remove` and destroys it, which detaches Path R (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:40-86`).
  - So the switch removes, then injects, and the new validation decides.
- Both act on DMF's `_player_hud`, the last HUD that ran `_setup_elements` (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:218-219`) [source].
- Disabling and enabling Healthbars run the same two functions through `set_mod_state`, and a hot reload runs the removal first (`dmf/scripts/mods/dmf/modules/core/toggling.lua:10-22`; `dmf/scripts/mods/dmf/dmf_loader.lua:89-92`) [source]. On a reload with Path R, DMF injects the element while `Healthbars.lua` is still loading, because the mod counts as enabled during the load, and `set_mod_state` then finds it marked (`dmf/scripts/mods/dmf/modules/dmf_mod_data.lua:112`; `dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:95-97, 196-209`), so one element and one attach result [inferred]; checkpoint B checks it (R-10).
- `UIHud.update` and `UIHud.draw` walk `_elements_array` with a limit fixed when the loop starts (`scripts/managers/ui/ui_hud.lua:373-375, 429-431`) [source], so removing the element from inside an element's update would leave the loop a nil to index. The in-game harness therefore applies its conditions, which switch the renderer or turn Healthbars off, at the start of `UIManager.update`, outside both loops (`tests/Healthbars/bench/README.md`) [source]. Anyone calling `dev_set_renderer` from code that runs inside the HUD's loops would hit the same crash [inferred].

**The attack-report ring.** Path R learns of hits by reading the attack report manager's ring instead of hooking `add_attack_result` (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:878-900, 1169-1220`) [source]:
- Fields read: the manager's `_ring_buffer` and `_write_index`, and in each entry `attacked_unit`, `attacking_unit`, `attack_type`, `hit_weakspot` and `is_critical_strike` (`scripts/managers/attack_report/attack_report_manager.lua:23, 38-60, 101-145`) [source]. The ring has 2,048 preallocated entries; `_write_index` is the next slot to write and wraps as `index % 2048 + 1`.
- Who writes it: the host right after it applied the damage (`scripts/utilities/attack/attack.lua:391-396`); a client when the host's `rpc_add_attack_result` arrives (`scripts/managers/attack_report/attack_report_manager.lua:147-158`). The host sends a killing blow on a minion without the unit (`scripts/managers/attack_report/attack_report_manager.lua:211-226`) [source]; Path R learns of those deaths from `unit_died` and its sweep.
- Check at each HUD and each new manager: `_ring_buffer` is a table with an entry at 2,048 and none at 2,049, and `_write_index` is a number. Reading starts at the current write index [source].
- Fallback: if the check fails, the ring is not read, the sweep that reads every candidate at least every 0.2 s runs at twice its rate, and one warning is logged (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:878-900, 1327`) [source]. Records are read every 0.1 s on a client and every frame on the host anyway, so bars that already show stay current; a hit on an enemy without a bar shows up to about 0.1 s later [inferred].
- Limits: more than 256 new entries in one frame are skipped, and a gap of more than 0.5 s between two updates (a hidden HUD can lap the ring unseen) doubles the sweep's rate until it has read every candidate (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:54-55, 82, 1191-1198, 1649-1651`) [source].
- With Path R, Healthbars never hooks `add_attack_result` or `BtStaggerAction` (§9.2) [source].

**Other game interfaces it uses** [source]:
- Line of sight: one raycast object per HUD from the game mode manager, with the vanilla filter `filter_interactable_line_of_sight_marker_check`, and its `add_safe_raycast` queue (`Healthbars/scripts/mods/Healthbars/HealthbarsSight.lua:141-176`; `scripts/managers/game_mode/game_mode_manager.lua:95-118`). The manager calls the result callback without protection (`scripts/managers/game_mode/game_mode_manager.lua:71-93`), so it only writes fields. If the object cannot be created, every bar counts as in clear view, with one warning.
- The health system's `_unit_to_extension_map` for the scan when a HUD is created and for giving vanilla bars back on disable in the Psykhanium (§9.3).
- The game's `HudHealthBarLogic` for each record's bar animation.
- The health-extension init hooks need `ALIVE` and `HEALTH_ALIVE` set when they run. The extension manager registers the unit's position, which fills `ALIVE`, before it adds the extensions, and the health system sets `HEALTH_ALIVE` before it creates its extension (`scripts/foundation/managers/extension/extension_manager.lua:208-240`; `scripts/managers/position_lookup/position_lookup_manager.lua:39-40, 50-53`; `scripts/extension_systems/health/health_system.lua:47-51`) [source]. Otherwise an enemy would be tracked only from the next scan; checkpoint B confirms it in game (R-10) [expected].

## 9. Engine and private-field assumptions

### 9.1 Runtime

- The game turns the LuaJIT compiler off at boot (`scripts/boot_init.lua:3-5`) [source].
- `Darktide.exe` contains the version string `LuaJIT 2.1.1771479498`, not 2.1.0-beta3 [source]; checkpoint A confirms `jit.version` in game.
- Errors in unprotected code (§2) stop the game, so every new hook or callback either runs under DMF protection or validates its inputs first [expected].
- What Path R's direct drawing relies on, from the engine call probe after checkpoint A (performance report 7.1) [runtime]:
  - `Gui.scale_vector3` floors x and y at 1 px and leaves z unscaled: `(0.3, 0.3, 7)` at scale 1.3333 gives `(1, 1, 7)`, and `(0.3, 0.3)` at scale 1 gives `(1, 1)`. Path R applies the same floor to its positions and sizes, so a bar drawn with `Gui2` directly matches one drawn through `UIRenderer` (`scripts/managers/ui/ui_renderer.lua:837-838`) [source].
  - The HUD renderer's `render_pass_flag` and `base_render_pass` are nil. Path R still follows `UIRenderer` when they are set (`Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua`, R1), which the offline parity check covers [measured, offline].
  - Path R makes some colours and size vectors once per frame and passes each to many `Gui2` calls. The world-marker element passes one camera-position `Vector3` to every ray of a frame (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:812-822`) [source]; that the engine reads a `Color` or `Vector3` only during the call is [inferred], and wrong colours or sizes in the checkpoint B screenshots would show otherwise (R-15).

- A texture pass without a value draws the engine's placeholder material: `UIWidget` gives such a pass `content/ui/materials/base/ui_default_base` (`scripts/managers/ui/ui_widget.lua:203-224`; `scripts/ui/default_pass_values.lua:5`) [source]. Since increment 6 a marker's indicator state is made only when there is an indicator to look for, so `on_enter` empties the 16 slots itself (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:847`, inc6); before, the first update's slot rebuild did. The offline parity check found the placeholder icons before the fix [measured, offline]. Checkpoint C looks for them in game.

### 9.2 Hooks and callbacks

All lines are in `Healthbars/scripts/mods/Healthbars/Healthbars.lua` at 26.10.24 unless noted. Every column but Planned is [source]; Planned is [expected], except what it says R1 does, which is [source] at R1 and not tested in game. The last four rows are Path R's, which R1 adds behind the development flag (§8.8).

| Target | Kind and lines | Runs | Protected | Planned |
|---|---|---|---|---|
| `HudElementWorldMarkers.init` | `hook_safe`, 834-845 | each player HUD build | yes | path M keeps it; R1 keeps it with both renderers, to track the element for the Psykhanium's vanilla bars, and registers the template only for the world markers |
| `HudElementWorldMarkers.event_add_world_marker_unit` | `hook`, 949-965 | every unit world-marker add, any type | no | kept for the Psykhanium suppression; path M also passes a layout key; R1 refuses Healthbars' own marker type while Path R draws the bars |
| boss definitions file | `hook_require`, 847-859 | every `require` of the file | no | nil-guarded (3); dynamic groups (8) |
| `HudElementBossHealth.update` | `hook_safe`, 861-883 | every frame the boss element updates, on the own and the spectator HUD, with or without bosses | yes | registered at load (5); change-driven apply (8) |
| `BtStaggerAction.enter`, `leave` | `hook_safe`, 885-906 | each stagger, host only | yes | registered only while Stagger is on (5) and, since R1, the world markers draw the bars |
| `HealthExtension.init`, `HuskHealthExtension.init` | `hook_safe`, 908-930 | each spawn | yes | husk method copy removed (3); R1 hands the unit and its extension to Path R's runtime when Path R draws the bars |
| `AttackReportManager.add_attack_result` | `hook_safe`, 932-947 | every attack report: per attack on the host, per forwarded report on clients (`scripts/utilities/attack/attack.lua:394-396`; `scripts/managers/attack_report/attack_report_manager.lua:147-158, 241`) | yes | registered only while a feature needs it (5); never while Path R draws the bars, which reads the attack-report ring instead (R1, §8.8) |
| marker `on_enter`, `update_function`, logic pass | template callbacks, `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:661-665, 812-851, 2204-2745` (#352) | per marker added, per marker per frame, per drawn marker | no | path M: definitions validated once; path R: replaced |
| `HudElementHealthbarsOverhead` `init`, `update`, `draw`, `destroy` | HUD element registered with DMF, `Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua:37-89` (R1) | each player HUD build with Path R; every frame the world markers update and draw | no: UIHud calls them directly, DMF protects only the injection (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:197-208, 221-230`) | R1: forwards to the runtime, which does nothing for an element that is not the attached one |
| `unit_died` | event, registered by the element (`Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua:49`, R1) | each death, host and client | no: `EventManager.trigger` is a plain call (`scripts/managers/event/event_manager.lua:60-76`) | R1: two table writes; `HudElementBase.destroy` unregisters it |
| `event_player_hud_created` | listener of `Managers.event` (`Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:416-438`, R1) | each player and spectator HUD creation, with Path R only | no | R1: the one-time warning of §8.8 |
| line-of-sight result | `add_safe_raycast` callback (`Healthbars/scripts/mods/Healthbars/HealthbarsSight.lua:150-152`, R1) | each ray result | no: the game mode manager calls it directly (`scripts/managers/game_mode/game_mode_manager.lua:71-93`) | R1: field writes only, ignored after the HUD is gone or the enemy was released |

### 9.3 Private fields

Planned check: Healthbars checks each field it relies on. If one is missing, it disables only the feature that needs it and logs that once [expected]. Increment 6 built the check for the buff fields the status engine reads (the `BuffExtensionBase` row): it runs at the first poll and at the first buff the engine reads, since there is nothing to look at before (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:1447-1566`, inc6) [source], and the unit tests remove each field in turn (regression test UT-16) [measured, offline]. The other rows are not checked yet. The "Defined at" and "Used by" columns are [source]; the last column is [expected], except in the built row, where it is [source].

| Field | Defined at | Used by | Disabled if missing |
|---|---|---|---|
| `HudElementWorldMarkers._marker_templates`, `_markers_by_type` | `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:33, 35` | template registration, removal, resync (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:560-561, 624-626, 733-740`, 26.10.24) | overhead markers (path M) |
| marker `draw`, `raycast_initialized`, `raycast_result` | `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:494, 788, 824-825, 858` | line-of-sight fade and #352's transparent-marker timers (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2617-2628, 2742`, #352) | line-of-sight fade, transparent-marker skip |
| `HealthSystem._unit_to_extension_map` | `scripts/foundation/managers/extension/extension_system_base.lua:47, 109, 172` | resync (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:617, 682`, 26.10.24) | resync |
| `HudElementBossHealth._widget_groups`, `_active_targets_array`, `_max_health_bars`; target `unit`, `breed` | `scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:23, 26, 59-63, 167-185` | boss indicators (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:862-882`, 26.10.24; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2156-2157`, #352) | boss indicators |
| definition tables `single_target_widget_definitions`, `left_double_…`, `right_double_…`; `right_side_widget_template` (planned use, increment 8) | `scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:845-852` | `hook_require` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:847-859`, 26.10.24) | boss indicators |
| `BuffExtensionBase._buffs`, `_keywords`; `Buff._template_name`, `_template`, `_template_context.stack_count`, `_duration_progress` | `scripts/extension_systems/buff/buff_extension_base.lua:74, 82`; `scripts/extension_systems/buff/buffs/buff.lua:105, 109, 116, 118` | the status engine's poll: the buff list, each buff's template name, and for a tracked buff its template and stack count; the keywords for Electrocuted and Weapon Malfunction; `duration_progress()` for Time (s), which proc buffs override, and the raw field only without it (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:1581-1759`, inc6) | built (increment 6): a raw field missing is read through its getter (`buffs()`, `has_any_keyword()`, `template_name()`, `template()`, `stack_count()`), with one log line; a field missing with its getter turns off only what reads it, with one log line: every buff indicator (the list, a name, a template or a stack count), the buff sources' Time (s), or the keyword indicators. Stagger is not a buff and stays |
| `BuffExtensionBase._is_server`; `Buff._start_time`; `IntervalBuff._next_interval_t` | `scripts/extension_systems/buff/buff_extension_base.lua:44`; `scripts/extension_systems/buff/buffs/buff.lua:119`; `scripts/extension_systems/buff/buffs/interval_buff.lua:27` | the timer model (increment 14, planned use) | public methods instead (`start_time()`) |
| network fields `shield_health`, `shield_max_health` | `scripts/extension_systems/shield/minion_shield_extension.lua:38, 163` | shield bar (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:364-365`, #352) | shield bar |
| `BLACKBOARDS[unit].stagger.num_triggered_staggers`, `scratchpad.stagger_time` | `scripts/utilities/attack/stagger.lua:453`; `scripts/extension_systems/behavior/nodes/actions/bt_stagger_action.lua:128, 154` | Stagger (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1446-1452`, #352; `Healthbars/scripts/mods/Healthbars/Healthbars.lua:889-894`, 26.10.24) | Stagger time |
| Animation Events `packs`, `events`, `callbacks`, `all_events`, `register_callback`, `clear_indices` | `animation_events/scripts/mods/animation_events/animation_events.lua:11-15, 129-134, 168-170` | estimated Stagger (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:185-262`, 26.10.24; the check at 247-262 also needs `minion_handle_event` and `handle_callbacks`) | the estimate (already checked today) |
| `AttackReportManager._ring_buffer`, `_write_index`; in each entry `attacked_unit`, `attacking_unit`, `attack_type`, `hit_weakspot`, `is_critical_strike` | `scripts/managers/attack_report/attack_report_manager.lua:23, 38-60, 101-145` | Path R's hit intake (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:878-900, 1169-1220`, R1) | the ring intake; the sweep then runs at twice its rate, with one warning. R1 already checks the two manager fields and the ring's size at each HUD (§8.8) |
| DMF `dmf.remove_injected_hud_elements`, `dmf.inject_hud_elements` (internal functions) | `dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:244-265` | the development switch `mod.dev_set_renderer` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:1449-1492`, R1) | the live switch, which then takes effect at the next HUD; R1 already checks both |
| `UIHud._params`; the element's `_parent` with its `player_camera()` and `player_unit()` | `scripts/managers/ui/ui_hud.lua:19, 137, 149`; `scripts/ui/hud/elements/hud_element_base.lua:13` | Path R's HUD-created check, camera and own hits (`Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:392-412, 373`; `Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:1203`, R1) | the HUD-created check; the bars (no camera) |
| `UIRenderer.gui`, `render_pass_flag`, `base_render_pass` | `scripts/managers/ui/ui_renderer.lua:83-107` | Path R's draw (`Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua:198-226`, R1) | Path R's bars |

## 10. Not doing

- No new indicators for the Sister Novitiate's taunt, the blade-and-shield blessings, the maul hit-mass blessing or the double-tag marks (§5.3).
- No void-shield (Toughness) line on overhead bars.
- No type-specific damage modifiers (melee, ranged, warp, burning, toxin) in the Increased total damage taken figure.
- No code copied from other healthbar mods.
- No changes to PR #352's own diff; findings about it go to that PR.
- No changes to Radar or DMF; proposals only (§3.6).
- Pushes, releases and closing issues stay with the maintainers.
