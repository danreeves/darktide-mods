# Healthbars performance report

**Status: baseline of 2026-12-09, updated for checkpoint A, for R1 of Path R, for increment 6, for checkpoint C's first session, for increment 8 offline, for checkpoint C's second session and for increments 8e (the top boss bars' adaptive layout), 8f (no indicator left out on a boss bar), 8g (two indicator rows on boss bars 3-6), 8h (boss bars 3 and 4 below grudge marks) and 8i (the classic layout on the top boss bars and the move of the boss HUD) offline, for R2 of Path R (damage numbers, DPS report and info label) offline, for R2's in-game session of 2026-12-17, for R3 of Path R (the DoT and debuff grid) offline, for R3's in-game session of 2026-12-19, for D2's cheaper idle polls offline (7.18), for their check in the game on 2026-12-19 (7.19), for the poll lane's timers in one array offline (7.20), for its check in the game the same day (7.21), for R4, Path R as the only overhead renderer, offline (7.22), for R4's in-game session of 2026-12-20 (7.23), for increment 13, Sanctification, offline (7.24), for increment 14, the timer model of `Time (s)`, offline (7.25, 7.26), for increment 14's two in-game sessions of 2026-12-21 and 2026-12-22 (7.27), for increment 14b, a client's times counted from the hits, offline (7.28), for increment 16's edge around the numbers in the game, prototypes and as built (7.29), for increment 17's warning before effects end in the game (7.30), and for increment 18's fade behind other enemies in the game (7.31).** This report states the goal and the method, models the cost of Healthbars 26.10.24 from the source, records what PR #352 changed and measured, and ranks what is left. Checkpoint A (2026-12-11) filled parts of section 7 and chose Path R. R1 of Path R is built behind a development flag and was measured in the game at checkpoint B (7.10); section 6 models its cost from engine call costs measured in the game (7.1) and Lua times measured offline, and 7.9 compares it offline with the world markers. Increment 6 (the status engine) is measured offline (7.11), and increments 6 and 7 in the game in checkpoint C's first session (7.12). Increment 8 (the boss bars) is measured offline (7.13) and in the game at checkpoint C's second session (7.14); its last parts, 8e, 8f, 8g and 8h, offline only (7.13), and 8i offline only (7.15), where FT-25's runs in the game on Darktide 1.14.3 recorded the move without timings. R2 of Path R is built behind the development flag: section 6 models its cost ("R2 cost model"), 7.9 compares it offline with the world markers, and 7.16 records its in-game session (2026-12-17), which measured the engine's text call (7.1) and R2's cost with the defaults at about four times the model's, the text call being far dearer than the model took it. R3 of Path R is built behind the same flag: section 6 models its cost ("R3 cost model") and 7.9 compares it offline with the world markers; 7.17 records its in-game session (2026-12-19): its R-00b probe measured the status grid's engine calls (7.1), with which section 6's model is redone; Path R's grid measured about 1.05-1.4 times that model, D1's slot ratio within its half and D1's Lua per text about 0.1 µs over its limit (an overrun the maintainer accepted), and D2's idle-poll trigger was met; R-17b, R2's re-check after `d0bb171`, put a damage number's own part above the text call at about 1.0-1.1 µs, over R2's limit of 0.5 (an overrun the maintainer accepted too). D2's short path then took about half off Path R's idle polls and lane offline (7.18); in the game later that day it saved about 1 µs of their 27 at 80 Ragers, and the game's own profiler put about a third of Path R's records update on the poll lane's tick, which reads each state's timer from its own table (7.19). The maintainer chose to keep the lane's timers in one array: offline, with the CPU's caches emptied before each frame, that takes about 6 µs a frame off Path R's status step at 80 Ragers (7.20). Later that day in the game the indicators added 15 µs at 78 idle Ragers, about 11 µs less than on D2's build and within the 8-12 expected, still above D2's trigger of about 10 µs (a cost the maintainer accepted on 2026-12-20); R-21, R-22, R-24 and R-25's automated part ran on the same build, the grid costing as in R3's session; the session's first runs, with the tester's frame generation on, which halves the game's own frame rate, are kept apart as not comparable (7.21). R4 made Path R the only overhead renderer and removed the world-marker template; offline, every R4 commit kept Path R's and the boss bars' draw calls and polls byte-identical to `998ccc2`'s (7.22). In R4's session in the game on 2026-12-20, as host, Path R took 218 µs with 80 bars forced visible and 12 µs idle, as on the earlier builds; its cost on a client is still to be measured, as a private mission needs a second player (7.23). Increment 13 added Sanctification, a 16th indicator, on by default: offline, a poll with its switch off runs the bytecodes it ran before increment 13, one for one; with the switch on, 14 more for an enemy that carries buffs; and with `holy` carried, about 250 ns more than with the switch off, with no allocation. In the game its icon and number added 85.5 µs a frame on 30 forced-visible Ragers, nearly all of it draw, measured with increment 14 (7.24, 7.27). Increment 14 gave `Time (s)` a timer model and offers it for every DoT: offline, a poll with no effect in `Time (s)` runs the bytecodes it ran before, one for one (7.25). In `Time (s)`, after four cost cuts, a poll of an enemy with six or seven effects costs about 0.8-1.2 µs more than with the defaults on a host, and about 1.1-1.5 µs more by a client's rules with seven DoTs, with no allocation (7.26). In the game, in two host sessions on 2026-12-21 and 2026-12-22, the indicators still added 15 µs at 80 idle Ragers and `Time (s)` nothing there; with six debuffs an enemy `Time (s)` took less than the defaults, as it drew fewer digits; with seven DoTs on every enemy and every bar forced visible it added 87.2 µs a frame at 80 Ragers and 37.2 at 30 on the host, about two thirds of it the drawing of more digits, and 225.5 at 80 by a client's rules forced on the host. Those three rows are over their bounds, overruns the maintainer accepted on 2026-12-22; a real client is still to be measured (7.27). Increment 14b counts a client's times from the hits that renew an effect: offline it costs a host and a client on `Stacks` nothing that stands out from the runs' spread, and a client in `Time (s)` up to about 11 µs a frame on average and 49 in the slowest 1 % of the frames, in the scenes with the most hits; not measured in the game, where 7.27's client rows need a new run on it (7.28). Every result cell that has not been measured reads Pending.

## Claim labels

| Label | Meaning |
|---|---|
| `[source]` | Read in game, mod or DMF source, with a citation. "Counted" means counted by hand from the cited lines. |
| `[measured]` | A number from a measurement, with who measured it and how. Numbers from outside this project are marked external. |
| `[expected]` | An expectation that has not been measured. |
| `[hypothesis]` | An explanation that has not been verified. |
| `[runtime]` | Observed in the running game. 7.1 writes it `[runtime-confirmed]`. |
| `[measured, offline]` | A number from the offline bench or the unit tests' stand-ins: LuaJIT with the JIT off on one PC, engine calls replaced by Lua stand-ins. Lua time only. |
| `[inferred]` | Follows from the cited code but was not observed. |
| `[measured, recording]`, `[measured, screenshots]` | Read from a screen recording of the game, frame by frame or from pixel counts, or from screenshots. |

Plans, method descriptions and revision metadata carry no label. Citations: game code as `scripts/….lua:LINE` (1.14.1), mod code as `Healthbars/scripts/mods/Healthbars/X.lua:LINE` with its revision (26.10.24, #352, R1, inc8 for the end of increment 8's code, `c02174c`, or R2 for the end of R2's, `6d26b2d`, or R4 for the end of R4, `a0ddcec`, or inc13 for the end of increment 13, `b1048ed`, whose code is `db47550`'s, or inc14 for the end of increment 14's code, `f463c54`, or inc14b for the end of increment 14b's, `ba04a1b`), DMF as `dmf/scripts/mods/dmf/…:LINE`. Since R4 `HealthbarMarker.lua` is gone: R4 removed its world-marker template and renamed the rest `HealthbarsCore.lua`; the file did not change from `70fac08` (R2) to `998ccc2`, whose copy, frozen as `tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua`, has the same lines. In running text, a citation that starts with `:` continues the file of the full citation before it.

| Item | Revision |
|---|---|
| Healthbars 26.10.24 | `main` at `fa6f02c` |
| PR #352 | head `3b5b42c`, by Vansinnet; open, not yet run in the game |
| Game source | decompiled mirror Aussiemon/Darktide-Source-Code at `53cc427` (1.14.1) |
| Game source of the offline runs for R1 | the same mirror at `eed37a4` (1.14.2), which changes no game file this report cites |
| Healthbars R1 (Path R, behind a development flag) | branch `healthbars-modernization` at `3ef23e3` |
| Healthbars increment 6 (status engine and layout) | branch `healthbars-modernization` at `90bf9c7`; the commit that adds 7.11 only drops four dead content fields from `on_enter`, and `bfe4d7a` after it changes only tests and documents |
| Healthbars at checkpoint C's first session (increments 6 and 7) | branch `healthbars-modernization` at `306816e` |
| Game at checkpoint C's first session | Darktide 1.14.2, the hotfix of 2026-12-10 (Steam build 27237733; its console log reports `game_version = 1.14.0-b840071`) |
| Healthbars increment 8 (boss bars) | branch `healthbars-modernization` at `c02174c` (mod code as `d439ed4`); offline (7.13), game source `eed37a4` (1.14.2) |
| Healthbars increment 8i (the classic layout on the top bars, the move of the boss HUD) | branch `healthbars-modernization` at `62f7b5d`, the commit after `274bc75` (8h); offline (7.15), game source 1.14.2 (the mirror at `7c17251`, which differs from `eed37a4` only in its README); in the game at FT-25 on Darktide 1.14.3 (Steam build 27321032), without timings (7.15) |
| Healthbars R2 (Path R's damage numbers, DPS report and info label, behind a development flag) | branch `healthbars-modernization` at `6d26b2d`; offline (section 6, 7.9), game source 1.14.3 (the mirror at `f465567`); in the game on 2026-12-17 (7.1, 7.16) with `b3a3e78`'s mod files, whose code is `6d26b2d`'s, and the in-game harness at `4c91083`, on Darktide 1.14.3 (Steam build 27321032) |
| Healthbars R3 (Path R's DoT and debuff grid, behind a development flag) | branch `healthbars-modernization` at `4f62e79`; offline (section 6, 7.9), game source 1.14.3 (the mirror at `f465567`); in the game on 2026-12-19 (7.1, 7.17) with `1d94c6a`'s mod files, whose code is `4f62e79`'s, and the in-game harness at `4f62e79`, on Darktide 1.14.3 (Steam build 27321032); the offline check of R-17b (7.17) compares `1d94c6a` with `cfeffd5`, the last commit before R3 |
| Healthbars D2's short path (the status engine's cheaper polls of an enemy with nothing on it) | branch `healthbars-modernization` at `5f6be4d`, the commit after `11d477f`; offline (7.18), game source 1.14.3 (the mirror at `f465567`), against `11d477f`, whose code is `1d94c6a`'s; in the game on 2026-12-19 (7.19) with `71965fb`'s mod files, whose code is `5f6be4d`'s |
| Healthbars with the poll lane's timers in one array | branch `healthbars-modernization` at `b594cc1`, the commit after `d8bb57c`; offline (7.20), game source 1.14.3 (the mirror at `f465567`), against `71965fb`'s mod files; in the game on 2026-12-19 (7.21) with `a7da46b`'s mod files, whose code is `b594cc1`'s, on the game build of R3's session |
| Healthbars R4 (Path R the only overhead renderer, the world-marker template removed) | branch `healthbars-modernization` at `a0ddcec`, the code as at `9868c35`; offline (7.22), game source 1.14.3 (the mirror at `f465567`, later at `185d23f`, with the same scripts), against `998ccc2`'s recordings made on `54bc53b`, whose code is `998ccc2`'s; in the game on 2026-12-20 (7.23) with `f902fb5`'s mod files, whose code is `9868c35`'s, and the in-game harness at `f902fb5`, on Darktide 1.14.3 (Steam build 27321032), as host only |
| Healthbars increment 13 (Sanctification, the `holy` indicator) | branch `healthbars-modernization` at `b1048ed`, the code as at `db47550`; offline (7.24), the status engine against `720294c`'s, the tests' buff template fixture; its cost rows in the game on 2026-12-21, with increment 14 on `fd96d37`'s mod files (7.27) |
| Healthbars increment 14 (the timer model of `Time (s)`, and `Time (s)` for Bleed, Burn, Toxin and Warpfire) | branch `healthbars-modernization` at `f463c54`, whose mod code is `2befc76`'s; offline (7.25, 7.26), game source 1.14.3, beside `fd96d37`, the increment before its four cost cuts, and `db47550`, the engine before the increment; in the game (7.27), as host only, on 2026-12-21 with `fd96d37`'s mod files and the in-game harness at `fd96d37`, and on 2026-12-22 with `f463c54`'s and the harness at `f463c54`, on Darktide 1.14.3 (Steam build 27321032) |
| Healthbars increment 14b (a client's `Time (s)` from the hits) | branch `healthbars-modernization` at `ba04a1b`; offline (7.28), beside `e75f8ae`, the build before its last rules, and `4e425c3`, whose mod code is increment 14's (`f463c54`); its in-game sessions of 2026-12-22 and 2026-12-23 measured no cost |
| Healthbars at checkpoint C's second session (increment 8) | branch `healthbars-modernization` at `017dbe2` (mod code as `d439ed4`), the same game build as the first session (7.14) |
| DMF | the current Nexus release (mod 8), with `.mod`-declared packages |

## 1. Goal and targets

Healthbars stays a full-featured mod, but players pay only for the features they turn on. With only healthbars on, its cost should come close to that of lightweight healthbar mods, without dropping visible behaviour or bending benchmark conditions.

**Reference.** Gabe's benchmark, published 2026-11-18, measured the CPU time per frame that each mod adds with only its healthbars shown, at 8, 30 and 80 enemies, in µs [measured, external]:

| Mod | Light, 8 enemies | Heavy, 30 | Extreme, 80 |
|---|---:|---:|---:|
| Healthbars | 144 | 577 | 1765 |
| Simple | 27 | 85 | 237 |
| Lightweight | 8 | 17 | 37 |
| Enemies Improved | 408 | 658 | 988* |

The asterisk is part of the published figure. For Healthbars this is about 18-22 µs per enemy [measured, external].

**Targets** for a comparable healthbar-only benchmark:

| Scene | Target | Stretch |
|---|---:|---:|
| Light, 8 enemies | ≤ 30 µs | ≤ 15 µs |
| Heavy, 30 enemies | ≤ 100 µs | ≤ 40 µs |
| Extreme, 80 enemies | ≤ 250 µs | ≤ 100 µs |

**Relative target.** At least 75 % less than the locally measured 26.10.24 baseline in the extreme scenario; about 85 % less is preferred. Absolute times depend on the machine and the scene, so the relative target uses the local baseline. On Gabe's scale, 250 µs at 80 enemies is 86 % below the published Healthbars figure [measured, external].

**Further acceptance criteria:**
- no steady-state Lua allocation in the healthbar-only configuration;
- no new GC spikes and no memory growth with all features on;
- an optional feature that is switched off costs close to nothing;
- any regression above about 5 % is justified in this report;
- anything not measured stays marked Pending.

## 2. How cost will be measured

**Metric.** The median per-frame Lua CPU time attributable to Healthbars: the median with Healthbars enabled minus the median with it disabled, in the same session and scene. The harness times the world-marker element's update and marker drawing, the boss HUD's update and draw, and `AttackReportManager.add_attack_result`, the hooked entry point that runs per attack. Each result row gives median, mean, P95 and P99 in µs per frame and allocations per frame (Lua heap growth in KB inside the world-marker update and draw, from `collectgarbage("count")`; the boss HUD and `add_attack_result` are timed, but their allocations are not counted). Engine calls per frame come from the offline bench; the in-game harness doesn't count them, because wrapping engine functions would slow every caller in the game. The raw data adds the live, drawn and visible marker counts. Since R1 the harness also times Path R's update and draw (`r_upd`, `r_drw`); since R4 Healthbars adds no world marker and hooks no attack report, so on R4's builds the world-marker and attack-report timings hold the game's own work only. In the Psykhanium, Healthbars off gives the enemies the game's own bars back (since increment 3), so on minus off is not Path R's cost there: the in-game sections from 7.10 on give Path R's own update and draw (`r_us`) instead (7.10, 7.16). Which metric the Final rows use is settled in increment 19.

**Acceptance scene.** Idle, healthbar-only, 80 passive enemies 10-20 m ahead of the camera, UI-throttling mods out of the load order. ABBA blocks (enabled, disabled, disabled, enabled), at least 8: each block discards the 60 frames after the switch, then records 300. No bar is visible in this scene: a bar appears only after damage, a shield change or a debuff change (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2178, 2203, 2412, 2613-2632`, 26.10.24) [source]. The scene therefore measures what markers cost while they show nothing; the forced-visible variant measures drawing.

**Setup.** The Psykhanium, where the player is the host and minion perception is off (`scripts/settings/game_mode/game_mode_settings_shooting_range.lua:8-9`) [source]. Enemies are queued through the minion spawn manager on a fixed grid and kept stationary, the range's own enemy loop is stopped, and Healthbars settings are snapshotted and restored afterwards.

**Timing.**
- Clock: `Application.query_performance_counter()` with `Application.time_since_query()`, which retail scripts use for millisecond timings (`scripts/extension_systems/weapon/weapon_system.lua:121-127`) [source]. Resolution and read overhead are calibrated first.
- GC: `Profiler.lua_stats()`, which returns six values including the actual GC time (`LuaGCInfo/scripts/mods/LuaGCInfo/HudElementLuaGCInfo.lua:71-82`, this repository) [source]. `jit.profile` sampling is added if it loads.
- The game switches the JIT compiler off at boot (`scripts/boot_init.lua:3-5`) [source], so all of this runs in the LuaJIT interpreter.

**No profiler code ships.** The in-game harness lives in `tests/Healthbars/bench/` and runs through LuaExec's `dt-cli`. It swaps function fields directly and restores them only if they still hold its own wrapper. It never uses DMF hooks, because every call through a DMF hook allocates (`dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 195-206`) [source]. Wrappers have fixed arity, samples go into buffers allocated before the run, nothing is logged per frame, and results come back as JSON. `tests/Healthbars/bench/README.md` describes the protocol.

**Other scenes.** Forced-visible (all bars visible); mixed (half the enemies behind the camera or beyond 25 m); all features; debuff-heavy; each optional feature alone; 0, 8, 30, 80 and 150 enemies; 1, 2 and 3 or more bosses. One other healthbar mod is measured once as a reference, in a scene comparable for both mods (elites and specials, damaged and kept alive). One run with UIThrottle on, and one passive capture as a client in a private Mission Board mission.

**Confounders.**
- UIThrottle 1.5 (Nexus mod 1386) wraps the `update_function` of every marker template except nameplates and runs world-marker logic at its own rate, 30 Hz by default (`UIThrottle/scripts/mods/UIThrottle/UIThrottle.lua:25-35, 259-290, 329-385`) [source]. Throttled updates would hide part of Healthbars' cost [expected], so UIThrottle stays out of the acceptance scene.
- On the host, health reads are Lua fields (`scripts/extension_systems/health/health_extension.lua:65-73`). On a client each health query makes two `GameSession.game_object_field` calls (`scripts/extension_systems/health/husk_health_extension.lua:6-11, 47-55, 75-79`) [source]. The Psykhanium scene therefore underestimates the client cost [expected], which the client capture covers.
- Disabling a mod only clears the active flag of its hooks; the dispatchers stay installed and keep running (`dmf/scripts/mods/dmf/modules/core/toggling.lua:18-21`; `dmf/scripts/mods/dmf/modules/core/hooks.lua:409-420`) [source]. The enabled-minus-disabled difference leaves that residual out.

**Offline bench and draw-call recorder.** For commits that must not change what is drawn: the mod files plus the game's real `HudElementWorldMarkers`, `UIWidget`, `UIPasses` and `UIRenderer` on LuaJIT with the JIT off, engine functions replaced by counted stand-ins, in seeded fights. These are the bench and recorder of PR #360 (`scripts/bench/healthbars/`), the tools behind #352's numbers. Every "no visible change" commit must record draw calls byte-identical to its parent's, and every performance commit reports Lua µs and engine-call counts. The bench sees Lua time only, so in-game numbers decide acceptance.

**Reporting.** Improvements are stated against 26.10.24, with #352's share shown separately.

## 3. Cost model of 26.10.24

This section is read from the source; counts were made by hand from the cited lines. It gives no times: the cost of one engine call in the interpreter is measured at checkpoint A.

### 3.1 Where the work runs

- Healthbars adds one world marker for every enemy of an enabled breed when the enemy's health extension is created (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:503-526, 908-930`, 26.10.24) [source].
- Every frame, the world-marker element runs a position loop over all markers, then calls `update_function` for every live marker, with no distance or visibility culling (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:271-499, 505-518`) [source].
- Healthbars' `max_distance = 25` (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:58`, 26.10.24) only switches off projection, line of sight and drawing (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:344-347, 485-494`) [source].
- Each marker with `marker.draw` set goes through `UIWidget.draw` (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:546-614`). The element has no retained mode (`scripts/ui/hud/hud_elements_player.lua:275-285`), so every drawn pass is submitted again each frame [source].
- Alpha only scales colours (`scripts/managers/ui/ui_widget.lua:341`; `scripts/managers/ui/ui_renderer.lua:227, 411, 862`): a marker at alpha 0 issues the same draw calls as a visible one [source].
- Line of sight: at most 10 rays every 5 frames, shared by all markers of all types, from a queue sorted in Lua (`scripts/ui/hud/elements/world_markers/hud_element_world_markers_settings.lua:6-7`; `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:799-829`) [source].

### 3.2 Per marker and frame

Engine calls per marker and frame [source, counted]:

| Marker state | World-marker element | Draw |
|---|---:|---:|
| Beyond 25 m | ~11 | 0 |
| Within 25 m, behind the camera or off screen | ~26 | 0 |
| Within 25 m and on screen, at any alpha | ~26 | ~178 (3.3) |

- Element: the head node looked up by name, the world position, the offset, `Vector3Box.store` and the distance (~11; `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:292-345`), plus direction, frustum test and screen projection within 25 m (~15; `:347-432`) [source].
- `update_function` runs in every state (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2117-2636`, 26.10.24) [source]:
  - 5-7 `mod:get` with the healthbar on (`:2142-2147, 2162-2164, 2503`). Each is a method call, a second method call for the mod name, table lookups and a `type()` check (`dmf/scripts/mods/dmf/modules/core/settings.lua:82-88`; `dmf/scripts/mods/dmf/modules/dmf_mod_data.lua:187-189`);
  - health, damage, shield and max-health reads (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2166-2171, 2372-2376`): no engine calls on the host, 4 on a client, 2 more for a shielded enemy (`:306-336`);
  - 16 indicator slots cleared (32 writes), 4 `table.clear` calls and 15 order lookups, also with no indicator active (`:2220-2255`);
  - the health-bar logic, 6 `.visible` writes, line-of-sight progress and fade (`:2470-2473, 2510-2515, 2520-2635`).

### 3.3 Drawing one marker

The widget has 39 passes: a logic pass for damage numbers, DPS report and info label, 4 bar rects, a shield rect, the bar end, and 16 indicator slots of one icon and one stacks text each (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:587-738`, 26.10.24). The icons have a visibility function; the texts have none (`:707-709, 712-734`) [source]. A drawn rect, texture or text pass makes 8 engine calls: `Vector3` and `Vector2` for the pass, two `Gui.scale_vector3`, a read and a write of the layer (the HUD sets `start_layer`, `scripts/ui/hud/elements/hud_element_base.lua:230`), `Color` and the `Gui2` call [source, counted]. In the healthbar-only configuration with no indicator active, one drawn marker costs per frame [source, counted]:

| Part | Engine calls | Source |
|---|---:|---|
| Widget: position, 2 `ResourceReferenceContext` pushes and pops | 8 | `scripts/managers/ui/ui_widget.lua:381, 405-406, 660-661, 732-736` |
| Logic pass; its damage-number and label code returns early | 2 | `scripts/managers/ui/ui_widget.lua:655`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:343-345, 368-374` (26.10.24) |
| Bar, ghost bar, max-health bar, background and bar end, 8 each | 40 | `scripts/managers/ui/ui_passes.lua:109-151, 574-587`; `scripts/managers/ui/ui_renderer.lua:201-260, 832-890` |
| 16 icons, skipped by their visibility function (16 Lua calls) | 0 | `scripts/managers/ui/ui_widget.lua:440-446, 482-484` |
| 16 stacks texts holding `""`, drawn anyway, 8 each | 128 | `scripts/managers/ui/ui_passes.lua:742-818`; `scripts/managers/ui/ui_renderer.lua:387-443` (no empty-text check) |
| Total | ~178 | |

An enemy that has not been hit is only made transparent (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2630-2635`, 26.10.24), so within 25 m and on screen it pays this full draw [source].

### 3.4 Status polls and indicators

Only for enemies with DoT or debuff indicators on (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`, 26.10.24) [source]:
- Each marker polls every 0.1 s (`:2187-2209`). The poll timer starts at 0 when the marker is created (`:767`), so enemies spawned in the same frame poll in the same frame.
- A poll walks all 15 status definitions with at least one `mod:get` for each definition of an enabled category (`:1395-1787, 1860-1883`). With every status on that is up to 32 `current_stacks` lookups by template name (`:957-978, 1040-1042, 1172, 1256-1258, 1422-1535`), each a hash lookup and a method call (`scripts/extension_systems/buff/buff_extension_base.lua:659-663`). Add walks of the buff list for named and keyword effects, a record table per active effect (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1872-1879`), and a parts table for the change signature, built even when nothing is active (`:294-304, 2199`).
- While an indicator shows, every frame: a placement table per indicator (`:2268, 2276, 2284`), up to 3 `mod:get` per indicator (`:2303, 2309` and the effect's text function) and a colour table for Brittleness (`:1581-1585`).

Increment 6 replaces all of this with the status engine (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua`): one pass over the buff list per poll with one table lookup per buff, no strings or tables per poll, slots written only when what they show changed, and staggered poll phases (6, 7.11).

### 3.5 Damage numbers, DPS report and info label

Per drawn marker and frame while they show (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`, 26.10.24) [source]: 3 colour tables and a clone (`:392-395`; `Color[name](255, true)` builds a new table, `scripts/foundation/utilities/color.lua:2638-2652`), an options table per text (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:362, 449, 467-468`) and a `string.format` for the DPS report (`:465`). Their timers advance only while the marker is drawn (`:404, 429, 455-459`).

Since R2, Path R draws them with its own element (section 6, "R2 cost model"; `Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua:769-964`, R2) [source]: per text a `Vector3`, a `Color` unless the frame's shared one fits, and `Gui2.slug_text`, with one options table for the element's life and the box and the shared colours once per frame; no Lua table or string per frame. The DPS text is formatted once per death and a label localized once per loc key and HUD (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:551-558, 590-638`, R2). Numbers are taken from a pool at a hit. A record's text flags are worked out when the settings change or at its promotion, not per frame.

### 3.6 Creation and retention

- Per spawn: the element deep-clones the template (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:77-79, 119`), Healthbars builds a new 39-pass definition with 17 closures (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:587-738`, 26.10.24), `UIWidget.init` deep-clones it again (`scripts/managers/ui/ui_widget.lua:14-53`), and `on_enter` adds per-marker tables, a `HudHealthBarLogic` and a `Localize` call (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:744-782`, 26.10.24) [source]. That comes to roughly 600 tables per spawn [expected]; the retention test measures it.
- The widget is stored in the element's `_widgets_by_name` (`scripts/ui/hud/elements/hud_element_base.lua:46-54`) and never removed: `_unregister_marker` does not call `_unregister_widget_name` (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:190-227`; `scripts/ui/hud/elements/hud_element_base.lua:56-60`). Every widget created stays reachable until the element is destroyed [source].

### 3.7 Hooks

- Every call through a DMF hook allocates a return-value table, plus a closure when no mod has a normal hook on the same function; `hook_safe` handlers run under `xpcall` (`dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 125-139, 181-186, 195-206`; `dmf/scripts/mods/dmf/modules/core/safe_calls.lua:66-72`) [source].
- `AttackReportManager.add_attack_result` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:932-947`, 26.10.24) runs for every attack result in the session: on the host from `scripts/utilities/attack/attack.lua:396`, on clients for every result the host sends (`scripts/managers/attack_report/attack_report_manager.lua:147-158, 241`) [source].
- `HudElementBossHealth.update` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:861-883`, 26.10.24) runs every frame the boss HUD updates, with or without a boss (`scripts/ui/hud/hud_elements_player.lua:37-48`; `scripts/managers/ui/ui_hud.lua:387-392`). Even in an idle scene this hook allocates every frame [source].
- Since increment 8 the boss hook returns at once while the boss element is inactive (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:1485-1492`, inc8), so without a boss Healthbars' own part is one field read. DMF's dispatch around it stays: per call a table for the return values and, while no mod has a normal hook on the method, a forwarding closure over three upvalues, about five GC objects per frame per boss element, with or without a boss and with the setting off [inferred, `dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 125-139, 195-206`]. Offline the dispatch takes about 0.18 µs per frame (section 6, R1 cost model) [measured, offline]; its bytes are measured in the game as `boss_kb` without a boss (PF-17): 0.16 KB per frame, the same with six bosses (7.14) [measured].
- `BtStaggerAction.enter` and `leave` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:885-906`, 26.10.24) run for every stagger of every minion on the host, where the behaviour tree exists (`scripts/extension_systems/unit_templates/minion_unit_template.lua:48, 310, 368`), with the Stagger indicator on or off [source].

### 3.8 Vanilla boss health bar indicators

For each boss bar with Healthbars' indicator widget, every frame: at least 4 `mod:get`, a 16-slot clear, packing and applying placements (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1979-1990, 2061-2112`, 26.10.24). With the feature off, the 16-slot clear still runs every frame for each boss bar (`:1807-1840, 2062-2066`) [source].

Since increment 8 (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1019-1102`; `Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:350-492`, inc8) [source]:
- A bar's widget is written only when what it shows can have changed (modernization plan, "Increment 8 status"). In a frame without a change a bar makes 6 Lua calls (`update_vanilla_boss_indicator`, its gate `boss_indicators_shown`, the settings cache, the breed check, `ScriptUnit.has_extension`, `Layout.apply_boss`) and about 25 table reads, writes only its poll timer and nothing into the widget; its poll every 0.1 s is as before. With the setting off, a hidden bar's hide returns at once.
- Bars 3-6 have an indicator widget each, with 32 passes (since increment 16 with 34, two of them for #158; the numbers here are for 32). Vanilla draws every widget of a drawn bar's group and walks every pass of each, also of a hidden widget (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:388-407`; `scripts/managers/ui/ui_widget.lua:405-484, 712-749`), so each such widget costs a fixed part per frame while its bar shows, also with the setting off once it exists, plus a part per shown indicator (7.13). In the game the fixed part is about 17 µs per widget, built-in ones included (7.14) [measured]. Since the fix after checkpoint C's second session a widget that shows nothing is parked out of its group, so vanilla's draw no longer reaches it and only a widget that shows something pays that part [source; offline numbers in 7.13]. Until 8g these bars used only the row nearest the bar, so with up to 8 indicators 16 of the 32 passes never drew; 8f started a longer row of c before slot 9, at slot 17 − c (slots 2-16 with 15). Since 8g they keep that single row only while the top bar above shows grudge marks (8g; since 8h no longer) or on another node than vanilla's centre anchor, and otherwise use the two rows, slots 1-16, so any of the 32 passes can draw.
- The write rule leaves the draw as it was: the same passes draw the same indicators [measured, offline: 7.13].
- Since 8e (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1043-1135, 1200-1216`; `Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:266-294, 446-472, 502-568`, 8e) [source]: with the indicators on, a top bar whose boss is alive works out its row key, the boss name's left edge, in every frame: one more Lua call (`boss_name_left`), about 18 table reads and a few comparisons, with no engine call and no allocation once the name is measured. A name is measured once per boss text and font size (`UIRenderer.styled_text_size`: a text layout, a table, a `Vector2` and a few engine calls), on at most two bars, four with Recolor Boss Health Bars' top line. A write also sets all 32 slot positions; writes stay rare (7.13). The draw is unchanged: the same passes, only the top bars' indicators in other places.
- Since 8f (`Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:169-180, 217-306, 456-502, 536-629`, 8f) [source]: no boss row leaves an indicator out; a row that does not fit its bar shrinks (modernization plan, "Increment 8 status"). A write also sets every slot's icon and text box size, 64 numbers more (two for each of the 32 boxes; a placed slot's text box is set twice, to 25 first and then to its row's size), and the packer now counts the debuffs also for a bar in a lower row, one more pass over its active list, while the name rule takes the upper row's count from the packer instead of counting the placements, one pass fewer. A shrunk row adds a division for its scale and a multiplication per slot for its position and per placed indicator for its font; a row that fits gets the same numbers as before, bit for bit, from expressions of about the same cost. Steady frames are unchanged: the scale follows from the packing, the row key and the widget's own width, each of which already makes a write, so the early return is the same. No allocation, no new table, closure or string [measured, offline: 7.13]. The draw is unchanged wherever 8e placed every indicator. Where it left some out (more than 8 on bars 3-6 or on Recolor Boss Health Bars' lower lines, more than 10 above a double bar's name), each of them is now drawn too (7.13); a shrunk row draws the same passes with smaller boxes and font sizes.
- Since 8g (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1137-1149, 1216-1238`; `Healthbars/scripts/mods/Healthbars/Healthbars.lua:1564-1568`, 8g) [source]: Healthbars' widgets on bars 3-6 (marked `healthbars_dynamic`) get a row key of their own. On vanilla's centre anchor they use the two rows, 8 to a row at full size, and one row by the bar while the top bar above shows grudge marks (bar 3 under the right top bar, bar 4 under the left one, bars 5 and 6 under neither; 8g, since 8h no longer, below); on any other node one row. The marks are vanilla's `target.num_grudge_marks`, 0 from the target's start and counted by vanilla's update before Healthbars' hook (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:169, 280-283, 459-476`). With the indicators on, every bar whose boss is alive now reads its widget's mark first: two table reads and a comparison per frame. Bars 3-6 then read their node and, on the centre anchor, call `boss_marks_above`, which reads the top bar's target and its count for bars 3 and 4 and nothing for bars 5 and 6; they no longer read the widget's offset (two reads). The update hook passes the targets array and the group index it already holds. No engine call, no vanilla write, no new hook or setting. The row key changes only when marks come or go over bar 3 or 4 (also as bosses move between bars) or the anchor changes, and each change writes the widget once (`tests/Healthbars/test_boss.lua`); no allocation [measured, offline: 7.13]. The same indicators draw; on bars 3-6 they move into two rows, at full size up to 8 a row where 8f shrank a single row of more than 8 (7.13).
- Since 8h (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:965-1097, 1687-1709, 1713-1743`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1202-1209`, 8h) [source]: bars 3-6 keep their two rows on vanilla's centre anchor, also under a top bar's grudge marks, and bars 3 and 4 move down below the marks with their whole widget group (modernization plan, "Increment 8 status"). An on-demand bar's row key reads only its node, and `boss_marks_above` is gone. Per frame, for bars 3 and 4, three table reads without marks (the top bar's target, its count of marks, and the group's recorded push). While marks show, a call (`boss_indicators_shown`, with the settings cache) and about ten reads for the gates, two calls (`moved_boss_y`) that read the bar's and the Toughness bar's records, then per widget of the moved group (about 3-5, the parked indicator widget included) a call and four to six table reads; `boss_push_of`, `boss_push_y` and the group's recorded push in `boss_pushed_groups` are written only when the push changes. No allocation: the allocation test, with bar 3 or 4 moving in its measured window, counts 0 bytes [measured, offline]. The anchor-event hook moves a moved group again when vanilla lays the bars out, which is rare. No engine call, no new setting; a vanilla write (the offset y of the widgets in groups 4 and 5 while marks show). The draw is unchanged: the same passes, a moved bar's in another place (7.13).
- Since 8i (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:1080-2061, 2658-2800`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:1054-1065, 1168-1240`; `Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:21-27, 59-114, 473-600, 640`, 8i) [source]: the top bars take the classic layout, their two rows above the bar with the name and grudge marks moved under it, bars 3-6 move below the top bar over them, and the boss HUD moves below what sits over the rows (modernization plan, "Increment 8 status"). Per frame:
  - **The update hook**, in every update of an active boss element: the status flags' due check (`refresh_boss_status`, two comparisons); a scan for a line below the top line (no loop with one or two bars; with three to six, one string and one number comparison per bar from bar 3 on); the element's record (one weak-table lookup and one comparison) and the layout's on-off check (two comparisons); per drawn bar its layout decision (`boss_top_mode`: about 12 field reads, one or two string comparisons, a cached lookup of whether its name pass carries the trampoline and the target's cached Toughness flag, no write while nothing changes); then the move (`update_boss_push`): outside an Expedition and the spectator HUD the compass and the banner are `false`, the progress bar is one field read, then about six comparisons. The 8e name rule now runs only in the fallback.
  - **Bars 3-6**, with three or more bosses: per top bar its need (`top_group_need`, three to six reads) and its x; per bar 3-6 two `math.abs` and two comparisons. Under a top bar in the classic layout the push is never 0, so 8h's `push_boss_group` (a `pairs()` over the group's three to five widgets, two weak-table lookups per widget) runs in every frame for bars 3 and 4, where 8h ran it only while marks showed.
  - **The draw**, for each drawn top-line health widget: one more call (the trampoline on the name pass) and a `pcall` of the mover, which checks the name (three reads and a comparison), works out the marks' move (about six reads, a multiplication and a `math.ceil`) and checks six mark styles (about four reads each, returning early). It writes only after vanilla, Literal Blight Marks or HUDTweaker wrote a base again, for the double bars' vanilla marks in every update. Bars 3-6 have no trampoline.
  - **The scenegraph recompute** (`UIScenegraph.update_scenegraph`, one engine traversal of the element's scenegraph) runs only in an update in which the move changes: 12 updates for a move down and 27 for a move up at 60 fps, none in a steady frame.
  - No table, closure or string is built per frame (the load test's opcode check, and the allocation test's 0 bytes), and no DMF hook is added [measured, offline]. The same passes draw; the top names, the top bars' indicators and, with three or more bosses, bars 3 and 4 in other places (7.15).

## 4. What PR #352 already changed

PR #352 changes `HealthbarMarker.lua` (+274/−165 lines) and adds one line to `Healthbars.lua` [source]. All rows below are [source], at #352:

| Change | Effect | Source |
|---|---|---|
| Stacks texts get a visibility function | empty slot texts are not drawn | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:798-801` |
| `widget.visible = false` when the final alpha is 0 | a transparent marker skips its passes but stays in the draw list, so other markers keep their draw layers; its damage-number and DPS timers advance in the update | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:421-434, 2732-2744` |
| Indicator slots rebuilt only after a poll, a settings change or an info-label row change | no per-frame slot clear and placement | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2276-2278, 2307-2313` |
| Settings cache `_setting`, cleared from `on_setting_changed` | no `mod:get` in hot paths | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:51-82`; `Healthbars/scripts/mods/Healthbars/Healthbars.lua:766-767` |
| One shared text options table, named colours looked up once, one reused text colour | no per-frame option tables or colour clones | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:378-395, 448-456` |
| Buff-only definitions skipped on an enemy with no buff; the signature returns `""` when nothing is active | cheaper polls on enemies without buffs | `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:326-329, 1944-1953` |

**Its measurements** [measured, external: by the PR author, on a synthetic bench, not in the game]. The bench runs the mod's files and the game's real `HudElementWorldMarkers`, `UIWidget`, `UIPasses` and `UIRenderer` on LuaJIT with the JIT off, engine functions replaced by counted Lua stand-ins, in a seeded fight of elites and specials at 60 fps. Values are Lua µs per frame, the median of three runs of 3,600 frames; the empty HUD costs 4 µs.

| Fight | Display | 26.10.24 | #352 | Change |
|---|---|---:|---:|---:|
| Light (8) | Bars only | 124 | 61 | −50 % |
| Light (8) | Bars and indicators | 154 | 89 | −43 % |
| Light (8) | Everything on | 181 | 92 | −49 % |
| Heavy (30) | Bars only | 475 | 222 | −53 % |
| Heavy (30) | Bars and indicators | 591 | 314 | −47 % |
| Heavy (30) | Everything on | 718 | 335 | −53 % |
| Extreme (80) | Bars only | 1,421 | 585 | −59 % |
| Extreme (80) | Bars and indicators | 1,827 | 911 | −50 % |
| Extreme (80) | Everything on | 2,249 | 998 | −56 % |

- Engine calls per frame in the heavy fight with indicators: 2,532 → 1,371 (text draws 196 → 17, rects 49 → 38, bitmaps 31 → 28) [measured, external].
- A recorder wrote every `Gui2.rect`, `Gui2.bitmap`, `Gui2.bitmap_uv` and `Gui2.slug_text` call with all its arguments, leaving out calls that cannot show anything (alpha-0 colour, empty text). The files of 26.10.24 and #352 were byte-identical in three seeded runs of 170,278, 167,003 and 161,657 calls. In the second run 26.10.24 made 563,247 more calls, all invisible. Three deliberate defects each made the files differ [measured, external].
- The times are Lua time only: the engine's own time for the removed calls is not in them. The bench has no stagger state and no boss bar, so it does not exercise the Stagger indicator or the vanilla boss health bar indicators [measured, external].

**What it leaves** [source unless marked]:
- Every live marker still runs the element's position loop and the full `update_function` each frame (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:271-518`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2204-2745`, #352), including health, shield and max-health reads, the health-bar logic and 6 `.visible` writes (`:2253-2258, 2568, 2607-2612`).
- A transparent marker within 25 m and on screen still goes through `UIWidget.draw`: 8 engine calls and a 39-pass loop in which every pass stops early (`scripts/managers/ui/ui_widget.lua:405-406, 408-484, 660-661, 712-749`).
- The PR description puts about 110 of the 222 µs of the heavy bars-only fight in the world-marker system for markers that show nothing [measured, external]. It leaves out creating markers lazily because the first bar would then appear later. The source agrees: a marker's line-of-sight fade-in starts only once its first ray is sent, and rays go out every fifth frame (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2617-2628`, #352; `scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:247-249, 824-826`).
- Vanilla boss health bar indicators only gained the settings cache; packing and applying still run every frame (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2148-2199`, #352).
- A setting changed through `mod:set` without notification keeps a stale cached value: the cache is cleared only from `on_setting_changed` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:766-767`, #352), which `mod:set` triggers only when asked to (`dmf/scripts/mods/dmf/modules/core/settings.lua:58-74`).

## 5. Remaining hotspots on top of #352

Ranked by their expected share of the acceptance metric and of GC work [expected]; checkpoint A confirms or reorders them. Mechanisms are [source], at #352 unless noted.

| # | Hotspot | How often | Healthbar-only? | Planned fix |
|---|---|---|---|---|
| 1 | Inherited world-marker cost for every live marker, whatever its visibility: ~11 engine calls (~26 within 25 m), the `update_function` call and its body; a transparent marker within 25 m and on screen also pays the `UIWidget.draw` overhead (8 engine calls) and a 39-pass loop (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:271-518, 546-614`; `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2204-2745`). #352 leaves ~110 of 222 µs here in its heavy fight [measured, external]. | every frame, per live marker | yes | renderer, gate R (9-12) |
| 2 | Creation per spawn: template deep clone, a 39-pass definition with 33 closures (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:651-806`), the `UIWidget.init` clone, an estimated ~600 tables [expected]; the widget stays in `_widgets_by_name` while the element lives (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:190-227`) | per spawn; retained all mission | yes | gate R: no per-enemy widget (R), or `on_exit` cleanup and feature-specific definitions (M) |
| 3 | Polls on enemies that carry buffs: up to 32 lookups by name, buff-list walks, a record table per active effect, a signature string, slots rebuilt every 0.1 s even when nothing changed, polls in lockstep (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:326-340, 835, 1941-1970, 2276-2278`) | every 0.1 s per marker | no | status engine (6); built, measured offline in 7.11 |
| 4 | Always-on hooks with DMF's per-call allocation: `add_attack_result` (every attack result), the boss HUD `update` (every frame), `BtStaggerAction` (every stagger on the host) (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:862-884, 886-907, 933-948`) | per event; per frame | yes | hook policy (5) |
| 5 | Vanilla boss health bar indicators packed, cleared and applied every frame (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:2148-2199`) | every frame per boss bar | no | boss bars (8); built, offline numbers in 7.13 |

## 6. Planned increments and expected effect

One commit per increment, on a branch stacked on #352. In-game checkpoints: A after increment 1, B after 2-5, C after 6-8, D1 after 13-14, D2 after 15-18; renderer steps are checked at B and C.

### Gate R: the renderer

Chosen at checkpoint A from measurements in the acceptance scene: 26.10.24, #352, a reference healthbar mod in a comparable scene, the world-marker floor on #352, and a forced-visible variant. The floor is the cost of keeping Healthbars' markers in the world-marker system once their own update returns at once: with every Healthbars marker's `max_distance` at −1, the enabled-minus-disabled time minus the time spent in their `update_function`, as `tests/Healthbars/bench/README.md` computes it. Rule, to be confirmed at the checkpoint: Path R if the #352 marker path cannot reach 85 % less than 26.10.24 (the floor alone above 15 % of the baseline) or the forced-visible scene stays above target; otherwise Path M.

- **Path R: a Healthbars HUD element without world markers.** One element registered through DMF's `register_hud_element` (`dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:170`) [source] keeps records only for enemies that have something to show. Records come from attack reports, a scan when the HUD is created, and a bounded round-robin scan that catches missed reports and damage-free debuffs. The element places each bar with the world-marker element's own camera calls and culls at 25 m as it does, runs its own bounded line-of-sight budget, and draws rects, bitmaps and text directly with shared per-frame colours, at visual parity with today. It is built behind a development flag: R1 bars, records and line of sight; R2 damage numbers, DPS report and info label; R3 the status grid; R4 makes it the default and deletes the world-marker template. R1 is built; its expected cost is below, its offline comparison with the world markers in 7.9. R2 is built too: its model is the R2 cost model below, its offline comparison in 7.9, its in-game session in 7.16. So is R3: the R3 cost model below, 7.9, and its in-game session in 7.17.
- **Path M: world markers on top of #352.** An idle marker sleeps at element level by setting its own `max_distance` to −1, which skips projection, drawing and the line-of-sight queue. A small always-run part keeps line of sight, shield and health changes, and removal. `on_exit` unregisters the widget and clears per-unit caches, and markers get feature-specific widget definitions ("layout keys"). Creating no marker until one is needed is decided at checkpoint B.
- **What each keeps.** With `max_distance` at −1 the element still looks up the head node, reads the position, computes the distance and calls `update_function` for every live marker (`scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:292-345, 505-518`) [source], so Path M keeps that base cost per live marker. Path R removes it, but takes over projection, line of sight and fading from the vanilla element and has to match today's visuals [expected].

### R1 cost model (Path R)

What R1 should cost in the game, built from the engine call costs measured in the game (7.1) and Lua times measured offline. Every total is [expected]; each input carries its own label. Checkpoint B measures R1 (regression row R-03), and its numbers replace these.

**Inputs.**

- Engine calls, µs per call [measured, B0 in 7.1]: `Vector3` 0.03; `Color.create` 0.03; `Gui2.rect` 0.33 and `Gui2.bitmap` of the bar's end cap 0.39, on screen; `Unit.world_position` with `Vector3.to_elements` 0.042; `Camera.world_to_screen` with `to_elements` 0.154; `GameSession.game_object_field` 0.225 (0.21-0.24).
- Not measured yet [hypothesis]: `Camera.inside_frustum` is taken at 0.14, like `Camera.world_to_screen` without `to_elements` (0.136); the five camera calls per frame (`Camera.local_position`, `Camera.local_rotation`, `Quaternion.forward` and two `to_elements`) at 0.15 together, from the rotation read (0.06) and the position read (0.042). The harness's `probe` measures `inside_frustum` since R1 (R-00); every 0.1 µs more adds 8 µs to the 80-bar rows.
- Lua [measured, offline]: R1's update and draw (`Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua`, R1) in the unit tests' element world (`tests/Healthbars/support/runtime_world.lua`) with the game's `HudHealthBarLogic`: host unless a row says client, 60 fps, enemies 6-18 m ahead of the camera, line of sight clear, 4 × 3,000 frames per scene. The engine stand-ins return constants, and their own cost, 0.008 µs per call, is subtracted with their count. Lua in the game is taken to run at the offline speed [hypothesis: the game's idle `HudHealthBarLogic:update` took 0.175 µs in B0 and takes about 0.22 µs offline].
- UIHud's dispatch of one more element, with the HUD scale applied and aborted around its update and its draw (`scripts/managers/ui/ui_hud.lua:316-333, 373-408, 429-454`): 0.34 µs per frame [measured, offline: a copy of those lines]. Disabling Healthbars removes the element, so the metric of section 2 sees all of it.
- Healthbars' `HudElementBossHealth.update` hook (registered at load, increment 5) is the same with both renderers and is Healthbars' only hook that runs every frame. With no boss its handler returned after two field reads at R1 (one since increment 8, 3.7); DMF's dispatch around it costs about 0.18 µs per frame, of which about 0.14 µs also runs while Healthbars is disabled, because the dispatcher stays installed (section 2), so the metric sees about 0.04 µs [measured, offline: a copy of `dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 125-139, 181-206`]. Its allocation per frame (3.7) is unchanged by R1. The rows below leave it out.

**Engine calls per bar** in `Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua` (R1) [source, counted], at the unit costs above:

| Part | Calls | µs |
|---|---:|---|
| Placing a bar in view: head position, anchor, frustum test, screen position | 6 | 0.042 + 0.03 + 0.14 + 0.154 = 0.37 |
| Full fill: position, colour, `Gui2.rect` | 3 | 0.03 + 0.03 + 0.33 = 0.39 |
| End cap: position, colour, `Gui2.bitmap` | 3 | 0.03 + 0.03 + 0.39 = 0.45 |
| **Full bar** | **12** | **1.21**; 1.15 when both colours are the frame's shared ones |
| Damaged bar: the fill's own size, plus a background (position, size, colour, `Gui2.rect`) | +5 | 0.03 + 0.42 = +0.45, so **1.66** |
| Ghost or shield line: position, size, colour, `Gui2.rect` | +4 | +0.42 |
| Per frame: the camera; shared sizes and colours; 1-2 ray directions | 5; up to 4; 1-2 | 0.15; up to 0.12; up to 0.06 |

The two `Gui2` calls are 0.72 µs of a full bar's 1.21. In the offline bench's heavy fight the world markers make about 131 engine calls per bar on screen and R1 about 22 (7.9).

**Scenes, host**, µs per frame. Lua is the offline update and the offline draw net of the stand-ins; engine is the offline element's call counts times the unit costs; the total adds 0.34 µs of UIHud dispatch.

| Scene | Lua, update | Lua, draw | Engine (calls) | Total | Target (stretch) | #352 [measured] |
|---|---:|---:|---:|---:|---|---|
| 80 idle: all candidates, nothing to show | 2.05 | 0.20 | 0 (0) | **2.6** | — | 1,928 (7.2) |
| 8 visible of 80 | 7.53 | 5.59 | 9.83 (102) | 23.3 | ≤ 30 (15) | — |
| 30 visible of 80 | 18.67 | 14.49 | 36.36 (366) | 69.9 | ≤ 100 (40) | — |
| **80 forced visible, full (R1 gate, R-03)** | 46.56 | 33.49 | 94.35 (889) | **174.7** | **≤ 250** (100) | 2,681 (7.4) |
| 8 damaged of 80 | 7.50 | 7.09 | 13.04 (129) | 28.0 | ≤ 30 | — |
| 30 damaged of 80 | 18.80 | 17.36 | 48.48 (470) | 85.0 | ≤ 100 | — |
| 80 damaged | 46.40 | 41.67 | 129.12 (1,248) | 217.5 | ≤ 250 | — |
| Kill-heavy: 150 tracked; 20 kills per second outright and 10 per second 2 s after a hit, each replaced; about 20 bars drawn, 50 records, 130 candidates | 40.58 | 15.34 | 32.67 (325) | 88.9 | — | — |

- The "visible" rows hold each bar open after a hit of 0.1 % of its health, so the fill needs its own size; the 80-bar gate row is the harness's forced-visible condition, full bars. "Damaged" bars are at 70 %, settled.
- Example, the gate row: engine = 244 `Vector3` × 0.03 + 80 `Color.create` × 0.03 + 80 `Gui2.rect` × 0.33 + 80 `Gui2.bitmap` × 0.39 + 80 × (0.042 + 0.154 + 0.14) + 0.15 = 7.32 + 2.40 + 26.40 + 31.20 + 26.88 + 0.15 = 94.35; Lua draw = 40.34 − 889 × 0.0077 = 33.49; total = 46.56 + 33.49 + 94.35 + 0.34 = 174.74.
- **Client:** each health read is a game-object field. 80 idle candidates: 6.67 reads per frame by the sweep, 1.50 µs, and 4.3 µs in all. The gate: 12.53 reads per frame (records every 0.1 s), 2.82 µs, but less Lua in the update (38.91 µs), 169.1 µs in all. Kill-heavy: 15.10 reads, 3.40 µs, 90.7 µs in all.

**Reading the table** [expected]:

- The R1 gate comes to about 175 µs: 30 % below the 250 µs target, 93.5 % below #352 (2,681 µs) and 97.1 % below 26.10.24 (5,936 µs) with every bar visible (7.4). Every scene meets its target and none its stretch: the 100 µs stretch at 80 bars is out of reach while the engine calls alone take 94 µs, 57.6 of them in `Gui2`.
- Idle drops from 1,928 µs (#352 in the acceptance scene, 7.2) to about 3 µs: 80 candidates cost 2.25 µs of Lua, no engine call on the host and 1.5 µs of reads on a client.
- Lua is 46 % of the gate's total: the update 0.58 µs per record (0.22 of it in `HudHealthBarLogic:update`, offline), the draw 0.42 µs per bar.
- **Kill-heavy.** With the defaults (post-kill 0, DPS report on for 3 s) an enemy killed after a hit stays a record for the report's 3 s with its bar hidden, because R2 draws the report there (since `0a22697`); R1 draws nothing for it. With the DPS report off the same scene keeps about 20 records instead of 50, and its update takes 22.1 µs instead of 40.6 [measured, offline]: about 18.5 µs per frame, 0.62 µs per dying record, that R1 spends for R2. A candidate killed with nothing to draw is released at once.

**Outside the element's own time** (frame time, not in the harness's `r_upd` and `r_drw`):

- 1-2 refresh rays per frame in steady play, up to 10 while new bars appear, cast in the game mode manager's update. The world-marker element casts up to 10 every fifth frame for every marker type (3.1).
- The game mode manager's ray queue moves its integer keys down with every ray, so its table rehashes now and then (`scripts/managers/game_mode/game_mode_manager.lua:99-148`). That is the game's amortized cost, which the world markers pay too [inferred]; the harness's KB per frame is judged on the median.
- One `unit_died` dispatch per death, and the DMF dispatch of the health-extension init hooks per spawn, as today.

**Once per event** [expected]: the scan when a HUD is created reads every tracked enemy, on a client with 2 game-object reads each (150 enemies: about 68 µs of reads); an entry's first promotion creates its `HudHealthBarLogic`, the only allocation, at event rate.

**Allocation:** none per frame, over 1,000 frames of a steady and of a churning fight (windows running out, deaths, releases, respawns), host and client, through the whole element with the garbage collector stopped; `HudHealthBarLogic`'s own event-rate allocations are counted apart (`tests/Healthbars/test_alloc.lua`) [measured, offline].

**Levers for checkpoint B**, if R-03 misses, in order of parity safety:

1. Skip `HudHealthBarLogic:update` for a settled record whose health has not changed. With no animation running and an unchanged value it sets no fraction (`scripts/ui/hud/elements/hud_health_bar_logic.lua:41-44, 133-167`) [source], so the bars stay exact. It saves 0.175 µs per record per frame, 14 µs at 80 [measured in B0, × 80]. R1 calls the logic every frame, as its design says; the skip needs the maintainer's agreement.
2. Until R2 draws the DPS report, release a dying record that R1 cannot draw: about 18.5 µs per frame in the kill-heavy row [measured, offline]. Obsolete since R2 (`0a22697`) draws the report.

### R2 cost model (Path R)

What R2's texts (damage numbers, DPS report and info label; modernization plan, "R2 status") should cost in the game on top of R1, built as R1's model from engine call costs measured in the game (7.1) and Lua times measured offline, with 7.10's lesson that the game's Lua runs at about a third of the offline speed. Every total is [expected]; each input carries its own label. Regression row R-17 measured R2 in the game on 2026-12-17 (7.16), after R-00 had measured the text call, S (7.1). The model below is the one made before that session, at S = 0.8 µs for every text; the measured S, the scenes' measured costs and what the model gives with the measured S stand beside it.

**Inputs.**

- Lua per text, offline (the design's offline limit per text) [measured, offline]: a micro-bench of the real `Draw.texts` (`Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua:937-964`, R2) over 80 records, LuaJIT with the JIT off, the stand-ins' cost subtracted, the minimum of 9 runs, in three repetitions. The design's limits were 0.25 µs for a number and 0.20 for a label or a DPS report; every case is within them.

  After R-17 (7.16) put Path R's own cost per text over D2's 0.5 µs in the game, `d0bb171` cut the texts' Lua by about half with every draw call byte-identical: the texts written out in one function that makes per-record values once, the template's text values as literal operands, the colours' RGB times the intensity made once per frame, the record's pivot and layer computed once for its texts and its bar, and the numbers that are not drawn only advanced. Its offline target was at most 0.11 µs per number in every state and 0.07 per label or DPS report, which, at the game's ratio to the offline time in R-17 (about 4.2-4.7 for a number), would put both under 0.5 µs in the game. The last two columns: the same records, states and formula, with the records' places precomputed so that either interface costs the same in the bench's loop, the median of 10 rounds (two sessions of 5 interleaved rounds, each round the minimum of 9 runs), the parent (`ea04914`, R2's code) and `d0bb171` in the same rounds [measured, offline]. In the game R3's session did not show the drop (R-17b, 7.17), and the maintainer accepted the overrun as measured there on 2026-12-19, with nothing more optimized for it.

  | Text | R2, `6d26b2d` | R2 again, `ea04914` | `d0bb171` |
  |---|---|---|---|
  | A damage number, one per record, at the frame's alpha / at another | 0.164-0.166 / 0.177-0.183 | 0.173 / 0.186 | **0.091 / 0.092** |
  | The same while it expands | 0.183-0.185 / — | 0.188 / 0.202 | **0.099 / 0.102** |
  | The same while it shrinks (at the frame's alpha with its colour among the stand-ins, as a shrinking number makes one; the bench's formula leaves it out, 0.227 / 0.135) | — | 0.191 / 0.190 | **0.100 / 0.097** |
  | A critical one | 0.190-0.194 / — | 0.197 / 0.210 | **0.094 / 0.097** |
  | Damage numbers, three per record, each | 0.126-0.129 / — | 0.126 / 0.136 | **0.062 / 0.065** |
  | The same, critical | — | 0.146 / 0.158 | 0.067 / 0.069 |
  | The same at another alpha, shrinking / expanding | — | 0.140 / 0.151 | 0.071 / 0.074 |
  | A DPS report alone, at the frame's alpha / at another | 0.108-0.113 / 0.111-0.125 | 0.114 / 0.125 | **0.058 / 0.066** |
  | A label alone, at the frame's alpha / at another | 0.110-0.113 / 0.120-0.128 | 0.110 / 0.121 | **0.061 / 0.065** |
  | A DPS report and a label, per text | — | 0.089 / 0.104 | 0.040 / 0.044 |
  | A record with a number, a DPS report and a label, per text | 0.102-0.103 / — | 0.100 / 0.118 | 0.045 / 0.047 |

  Single rounds lie above the medians, as some of the parent's do: 3 of `d0bb171`'s 140 number rounds above 0.11 (0.113, 0.122, 0.125) and 1 of its 60 label and DPS report rounds above 0.07 (0.071). The pivot `d0bb171` computes in `Draw.draw` is not in these figures: a record with a bar computed it before as well, in the bar; a record drawn for its texts alone pays it there, about 6 bytecodes. Measured with it (texts alone, the pivot in the bench's loop as `Draw.draw` computes it; two runs of 8 interleaved rounds, the median of each): a DPS report 0.111-0.112 → 0.066 µs at the frame's alpha and 0.122 → 0.073-0.074 at another, a label 0.107-0.108 → 0.067-0.068 / 0.118-0.120 → 0.073-0.074, a number 0.169-0.171 → 0.098-0.099 / 0.182-0.184 → 0.100-0.101 (critical at another alpha 0.207-0.211 → 0.105) [measured, offline]. With the defaults (post-kill 0) every DPS report is drawn on such a record, as `hide_post_kill` turns its bar off at the death, so at another alpha it is just over the 0.07 target. `bar()`'s early return, which `Draw.draw` makes on such a record too and which these figures leave out, as the parent's did, got shorter by about as much as the pivot costs: about 0.023-0.026 → 0.012-0.015 µs per record [inferred from measured: the bench again with the bar's call, 8 interleaved rounds]. Per record, texts and bar together (stand-ins included, the pivot in the loop): a number 0.450 → 0.333 µs at the frame's alpha and 0.621 → 0.470 at another, a label 0.387 → 0.307 and 0.552 → 0.453. Numbers advanced without a draw (a transparent record or a numbered candidate in view): 0.060 → 0.031 µs each, 0.080 → 0.042 for a critical one. Bytecodes dispatched per text: a number 152 → 88, a critical one 170 → 94, a label 94 → 60, a DPS report 97 → 60. The whole bench's heavy `text` fight (3,600 frames, `renderer=r`, five interleaved runs each): mean 60.0 → 59.0 µs per frame by the runs' median, for 18.2 texts a frame, within the runs' spread; `bars` 43.7 → 43.9 over 13 runs each, the runs spanning 42.6-46.0, so R1's bars cost what they did [measured, offline].

- Lua in the game is taken at three times the offline time [hypothesis: R1's Lua ran at about a third of the offline speed in the game, 7.10; R2's design took 2.5 times].
- Engine calls per text [source, counted: `Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua:769-844`, R2]: a `Vector3`, `Gui2.slug_text`, and a `Color.create` unless the text's alpha is the frame's. The model counts a `Color` for every text, as in the offline fight most numbers' alpha is below the frame's (the distance fade, the line of sight, the shrink) [measured, offline: 7.9]. `Vector3` and `Color.create` cost 0.03 µs each [measured, B0 in 7.1].
- `Gui2.slug_text`, S, measured in R2's session (R-00, 7.1) [measured]: 1.19-1.26 µs for an empty text, 2.23-2.29 µs for a two-digit number (the same for the number as for the string of its digits, at 17 as at 56.4 px), 3.35-3.39 µs for "123 DPS" and 4.40-4.50 µs for a 10-glyph label; the three texts with glyphs lie on about 1.7 µs plus 0.27 µs per glyph, the space in "123 DPS" costing nothing (7.1) [inferred from measured]. The Ragers of the acceptance scene carry the super-armour label "Carapace Armoured", 16 letters and a space: about 6.1 µs on that fit (6.3 if the space counts, 6.7 by the line through the empty text and the 10-glyph label), extrapolated past the probe's 10 glyphs [inferred from measured]. Before the session the model took S at 0.8 µs for every text [hypothesis: in a range of 0.4-2.0, as `Gui2.rect` costs 0.33-0.43 µs].
- Per frame with texts: the box's `Vector3` and up to four shared colours, with their Lua, about 0.2 µs [expected].

**Per text.** R2's own part is [expected]; S as above; the last column is R-17's (7.16) [inferred from measured: the added draw time over the texts drawn]:

| Text | Lua (3 × offline) | `Vector3` and `Color` | R2's own | S | Total with the measured S | Before the session, S = 0.8 | Measured (R-17) |
|---|---:|---:|---:|---:|---:|---:|---|
| The Rager's label, 16 letters and a space | 0.36 (0.12 offline) | 0.06 | **0.42** | about 6.1 (6.1-6.7) | about 6.5 (6.5-7.1) | 1.22 | about 6.9, about 0.8 of it Path R's own (0.2-0.8 by the extrapolation) |
| A DPS report, "123 DPS" | 0.36 (0.12 offline) | 0.06 | **0.42** | 3.35-3.39 | about 3.8 | 1.22 | not measured (no kill) |
| A damage number, two digits, one per enemy | 0.54 (0.18 offline) | 0.06 | **0.60** | 2.23-2.29 | about 2.85 | 1.40 | about 3.06, about 0.8 of it Path R's own |
| A damage number, three per enemy | 0.39 (0.13 offline) | 0.06 | 0.45 | 2.23-2.29 | about 2.7 | 1.25 | — |

A record drawn for its texts alone (a breed with its bar off, or a dying record shown for its DPS report) adds R1's projection, about 0.3 µs [expected].

**Scenes, R2 on top of R1**, µs per frame, as modelled before the session, at S = 0.8 µs [expected]: every one of N bars visible with a label and one number each, and a DPS report on 7 % of them, the ratio of the offline bench's heavy fight. R2 = 0.2 + 1.07 N (0.42 + S) + n N (0.60 + S) with n numbers per enemy (0.45 + S each with three). The last two columns are R-17's scene (7.16): a label on every Rager, about 1.2 numbers per Rager, no DPS report:

| Enemies | R2 off | Numbers off | Defaults (n = 1) | Heavy fire (n = 3) | Defaults, S 0.4-2.0 | Measured S, R-17's texts [inferred from measured] | Measured, the defaults (R-17) [measured] |
|---:|---:|---:|---:|---:|---|---:|---|
| 8 | 0 | 10.6 | **21.8** | 40.6 | 15.2-41.7 | about 81-86 | **+99** (18 texts) |
| 30 | 0 | 39.4 | **81.4** | 151.9 | 56.5-155.9 | about 297-316 | **+326** (66 texts) |
| 80 | 0 | 104.6 | **216.6** | 404.6 | 150.4-415.4 | about 793-843 | **+855** (176 texts); label only +550; R2 off 231 against R-03's 232 |

- At 2.5 times the offline time the defaults come to 20.6 / 76.7 / 204.3 µs.
- **The model against R-17** [inferred from measured]: its structure holds, its S does not. With the measured S (about 2.25 µs for a two-digit number; for the Rager's label about 6.1 µs, 6.1-6.7 by how the probe's texts are extrapolated) and its other inputs unchanged, the model gives 0.2 + N (0.42 + S) + m (0.60 + 2.25) for N labels and m numbers: about 81-86 / 297-316 / 793-843 µs for R-17's texts, 81-99 % of the measured 99 / 326 / 855; the remainder, 18-62 µs with the label at 6.1 µs and 10-13 µs at 6.7, is not separated. The model's 22 / 81 / 217 µs fell short by a factor of about four because it took one S of 0.8 µs for every text: a two-digit number's call costs about 2.8 times that, and the Rager's label's about 8 times. Labels, 80 of the 176 texts at 80 Ragers, take about 550 of the 855 µs (the label-only run). Even the range's top, S = 2.0 for every text, gives only about half of the measured with R-17's texts (about 46 / 166 / 443 µs).
- **With R1:** R1 costs 232 µs at 80 visible bars [measured, 7.10]; at 8 and 30 about 31 and 93, R1's model rows scaled by the measured 232 against the expected 175 [inferred]. With the defaults that makes about **53 / 174 / 449 µs**, and with numbers off about 42 / 132 / 337. Measured with the defaults and the harness's hits: 149 / 443.5 / 1,127 µs (7.16) [measured].
- **Against the targets** (decision D2, 2026-12-16): the 30 / 100 / 250 µs targets of section 1 stay healthbar-only, and with the defaults the totals are reported, not gated. R2 off is 0 by design: with every text setting off no frame without an event reads a text field [measured, offline: the unit tests' proxy entry]. Offline, Path R's Lua in the heavy `bars` fight still grows by about 1-3 µs per frame, at the edge of the runs' spread (7.9); in the game R2 off measured 231 µs against R-03's 232, within noise, so that growth does not show there (7.16) [measured].
- **Where the time goes** [inferred from measured, 7.16]: the engine's text call is most of a label's 6.9 µs (about 6.1-6.7) and about three quarters of a number's 3.06 µs, and grows with the glyphs, about 0.27-0.33 µs each. At 80 Ragers the defaults draw 176 texts a frame, so each 0.1 µs of S still moves them by about 18 µs. Before the session, at S = 0.8, S was taken as 57-66 % of a text.
- **D2's limit of 0.5 µs per text above the text call:** the model expected labels and DPS reports at about 0.42 µs; numbers about 0.60 with one per enemy (0.54 of it Lua) and 0.45 with three; averaged over the defaults' texts about 0.51. So numbers may miss it at a third of the offline speed; at 2.5 times the offline time labels and DPS reports are about 0.36 µs, a number 0.51 with one per enemy and 0.39 with three, and the defaults' average 0.43 [expected]. Measured (R-17, 7.16) [inferred from measured]: a label about 0.8 µs (0.2-0.8 by how the text call is extrapolated to its 16 letters and a space), so labels are not shown within the limit and are probably over it, like the numbers; a number about 0.8 µs, over it and over the model's 0.60; the DPS report not measured, as nothing died. After the session `d0bb171` halved the texts' Lua offline, to 0.091-0.102 µs per number in every state and 0.058-0.066 per label or DPS report on a record with a bar, and up to about 0.105 per number and 0.074 per label or DPS report on a record drawn for its texts alone, as the defaults draw every DPS report (the inputs above) [measured, offline]; at R-17's ratio for a number, about 4.2-4.7 times the offline time, that is about 0.38-0.49 µs for a number and 0.24-0.35 for a label or a DPS report, under the limit [expected]. R3's session ran the check (R-17b, 7.17): the drop did not show. By the draw alone a label cost what it did in R-17 (6.92 µs against 6.89) and a number more (3.42 against 3.06), so a number's own part above its call came to about 1.1 µs, over the limit; the rises lie within the blocks' spread, and R3 added no Lua to the texts' path [inferred from measured; measured, offline]. The maintainer accepted that overrun on 2026-12-19 (modernization plan, "R2 status"); why `d0bb171`'s offline gain does not show in the game is not known.
- **Against the world markers** (D2's third limit, at most half their cost per text): offline, in the heavy `text` fight, a world-marker text costs about 4.2 µs of Lua and 8.1 engine calls and a Path R text about 1.1 µs and 4.1 engine calls, about a quarter (7.9) [measured, offline]. R2's design estimated a world-marker text at about 2.2-2.5 µs in the game at S = 0.8 [expected], against 1.22-1.40 here. In the game, at 80 Ragers with the same hits, a world-marker text cost about 9.6 µs and a Path R text about 4.9 µs, about 0.51 of theirs: at D2's limit, not clearly within it (7.16) [inferred from measured].
- **Numbered candidates** (decision D1). Per candidate and frame, its share of the update's numbered step included. The offline Lua is from a micro-bench of the design's block before it was built (LuaJIT with the JIT off, 80 candidates, the stand-ins' cost subtracted, three runs) [measured, offline]; the game's column takes that Lua at 2.5-3 times and adds the engine calls at 7.1's costs (`Unit.world_position` with `to_elements` 0.042 µs, `Vector3` 0.03, `Camera.world_to_screen` with `to_elements` 0.154) [expected]:

  | A numbered candidate, per frame | Lua, offline | In the game |
  |---|---|---|
  | In view, 1 number | 0.142-0.146 | **0.63-0.73** |
  | In view, 1 number expanding, or a critical one | 0.157-0.169 | 0.67-0.80 |
  | Each further number in view | +0.041-0.048 | +0.10-0.14 |
  | In front, within reach, off screen | 0.069-0.074 | 0.45-0.51 |
  | Behind the camera | 0.063-0.066 | **0.25-0.30** |
  | Beyond 25 m | 0.051-0.054 | 0.22-0.27 |
  | The numbered step alone (in the update) | 0.020-0.022 | — |
  | A frame in which only numbered candidates need the draw (the camera reads, `begin_frame`) | — | about 0.5-1, once |

  In view a candidate's numbers run out within 3 s of in-view time, so the out-of-view rows are the usual ones: a horde of 30 left behind the camera with numbers costs about 8-9 µs per frame, where holding their records back from the candidates (D1's alternative) would have cost about 42.

  Measured roughly in R-17 (7.16) [inferred from measured]: about 1.15 µs per numbered candidate and frame looking away (33 of them), above the 0.25-0.51 µs of the table, from an idle baseline that faced the Ragers while the block looking away did not; in view not isolated, as the numbers ran out within the block that looked back.
- **Events** [expected]: a number about 1 µs (a pool take, about ten writes and, on the host, three extension calls); a DPS text about 1.5 µs per death; a zone read about 0.2 µs per attack report, only on the host and for labels that follow the hit zone; `refresh_text` about 0.3 µs per record per settings change. The settings revision also walks every candidate once, 0.01-0.02 µs each offline [measured, offline]; a slider drag revises the settings in every frame of the drag (DMF calls `on_setting_changed` per frame). In the game a setting changed once per frame for 120 frames, a stand-in for a drag, gave no error and left the texts unchanged; its time was not measured (7.16) [runtime].
- **Dying records kept for their DPS report:** R1 keeps them already (R1 cost model, kill-heavy row: 0.62 µs per dying record offline, so about 1.9 µs in the game [expected]); R2 adds their report's text while they are in view.
- **Offline, the heavy `text` fight:** R2's design expected about 3.5 µs per frame for the texts. At the numbers' commit (`23a6be6`) they took 10.7-11.5 µs for 10.4 texts per frame, and with all three texts about 20 µs for 18.2 (7.9) [measured, offline]: the bench's `Vector3` and `Color` stand-ins allocate a table per call, and the texts bring 74.6 engine calls per frame, among them the projections of records drawn for their texts alone, of dying records and of numbered candidates [measured, offline]. So the bench's time is not a per-text Lua figure; the micro-bench above is.

**Allocation:** none per frame [measured, offline]: 0 bytes over 1,000 frames of steady and churning fights with all three texts, numbered candidates, deaths with DPS reports and labels following the hit zone, through the records and through the whole element, host and client (`tests/Healthbars/test_alloc.lua`), and 0 bytes in `Draw.draw` with texts over 1,000 frames (`tests/Healthbars/test_draw.lua`). Event-rate bytes are counted apart: `HudHealthBarLogic`, one DPS string per death and the number pool's growth, which is 0 after the warm-up through the element. Whether the engine itself allocates for a number text per call is not visible offline. In the game: 0 KB per frame (median, at most 0.03, as in runs that draw no text) with 30 Ragers and 36 numbers drawn, and 0 in every R-17 run (R-19, 7.16) [measured]. So number texts allocate nothing per frame here [inferred from measured]. That does not show that the engine makes no string per call: the harness's hits all do about 22 damage, and LuaJIT hands back a string it already holds instead of allocating it again [inferred].

### R3 cost model (Path R)

What R3's grid and polls (modernization plan, "R3 status") should cost in the game, built as R2's model from engine call costs measured in the game (7.1) and Lua times measured offline, at the ratio of the game's Lua to the offline time that R-17 measured for R2's texts (7.16). Every total is [expected]; each input carries its own label. The model was first built with the status texts' engine call as a hypothesis. R3's session (2026-12-19, 7.17) measured that call and the status icons' bitmap first (R-00b, 7.1), and the model was redone with them before R-21's numbers were judged, as R2's model had missed R-17 by four times on the text call. Below, **before** is the model as it stood before the session; **with R-00b** is the same model with R-00b's measured calls and nothing else changed; **measured** is the session's (7.17). Both model columns of the comparison at the end apply their unit costs to the session's own counts (icons, texts, glyphs, records, polls and buffs per poll).

**Inputs.**

- Engine calls per slot [source, counted: `Healthbars/scripts/mods/Healthbars/HealthbarsDraw.lua`, `grid_slots`, R3]: an icon is a `Vector3`, a `Color.create` and `Gui2.bitmap`, a text a `Vector3`, a `Color.create` and `Gui2.slug_text`; per frame one `Vector3` for the slots' size. The world markers make six per pass: `Vector3` and `Vector2` in `UIWidget`, two `Gui.scale_vector3` in the pass, `Color.create` and the draw call in the renderer (`scripts/managers/ui/ui_widget.lua:655`; `scripts/managers/ui/ui_passes.lua:132-133, 787-792`; `scripts/managers/ui/ui_renderer.lua:227, 256, 411, 439`) [source], and they walk every slot pass of a drawn marker, empty ones included.
- In the game [measured, R-00, 7.1]: `Vector3` 0.030 µs, `Color.create` 0.031 (0.030 in R-00b), `Gui2.bitmap` of the end cap on screen 0.27-0.28 (0.43 at checkpoint B); `Gui2.slug_text` of R2's texts about 1.7 µs plus 0.27 µs per glyph, or 1.2 plus 0.33 by the line through the empty text [inferred from measured]. The world markers' two other calls per pass, `Vector2` 0.024 µs and `Gui.scale_vector3` 0.028 [measured, R-00b, 7.1].
- The status texts' call, S(g) for g glyphs.
  - **Before** [hypothesis]: they add a shadow, line spacing and alignments in a 25 × 25 box, so the model took 1.7 + 0.27 g (central), 1.2 + 0.33 g (low) and 1.7 + 0.54 g (high, the shadow doubling the glyphs' part). The status icons' bitmap: 0.27 µs, 0.43 at the high end [hypothesis].
  - **With R-00b** [inferred from measured, 7.1]: 1.936 + 0.426 g, the least-squares line through `"3"`, `"16"`, `"35%"` and `"100%"` (2.272, 2.904, 3.256 and 3.576 µs, the medians of three probes), with 1.820 + 0.446 g (low) and 2.088 + 0.402 g (high), the lines through each text's lowest and through its highest probe. A text of 1.65 glyphs costs about 2.64 µs where the model took 2.15, and one of 3 glyphs about 3.21 where it took 2.51. The shadow is about 0.70 µs of `"16"`. The status icons' bitmap: 0.280 µs (0.272-0.288) [measured].
- Lua per grid draw call, offline [measured, offline: a micro-bench of R3's `Draw.draw` over 80 records, every slot an icon and a text, the stand-ins' cost subtracted, the median of 7 interleaved runs of the best of 15]: at the frame's alpha / at another, 0.059 / 0.061 µs with one slot per record (the record's own work falls on two calls), 0.047 / 0.045 with two, 0.047 / 0.047 with three, 0.040 / 0.039 with twelve. In the game 4-4.5 times that [inferred from measured: R2's numbers ran at about 4.2-4.7 times their offline time, 7.16]: 0.16 µs (low), 0.20 (central), 0.27 (high) per draw call.
- Per record with slots, its cache, pivot and counters: about 0.11 µs [expected].
- The poll lane: 0.0115 µs per state and frame offline (80 and 150 states) [measured, offline]; about 0.049 µs in the game [expected].
- Polls are the same on both renderers: N × 10 / fps per frame for N tracked enemies with an indicator on (decision D2). One costs about 2.9 µs with no buff, 6.3 with two, 7.2 in a typical fight and 25.7 with twelve effects, its slot write included (PF-10, 7.12) [inferred from measured]. Since D2's short path (7.18) a poll of an enemy with nothing on it costs less; the model below is as it stood before.
- Loads per visible bar [measured, offline: the bench's heavy fights]: a typical fight has 1.98 icons and 1.71 texts of 1.65 glyphs on average, 0.78 of the bars with slots; twelve effects give 12 icons and 12 texts of about 2.2 glyphs. The in-game harness's loads (`tests/Healthbars/bench/README.md`, "The status condition"): `free2` 2 icons and 1 text ("40%"), `free4` 4 and 3, `free6` 6 and 5, `dots` 6 and 5 of one glyph each.
- The world markers' own part of a slot (their Lua and every engine call but the two draw calls). **Before:** about 2.3-3.3 µs [inferred: in PF-10's scene an icon with its number costs them about 4.9-5.9 µs, 7.12, of which the two draw calls take about 2.6], and an icon alone 1.5-2.5 µs [hypothesis]. **With R-00b:** the two draw calls of a slot whose text has 2.2 glyphs take about 3.15 µs (the bitmap 0.28, S 2.87) and the five small calls of each pass (`Vector3`, `Vector2`, two `Gui.scale_vector3`, `Color.create`) 0.14, so their own part comes to 1.75-2.75 µs and an icon alone to 1.15-1.65 [hypothesis: equal Lua per pass, which R-21's fit contradicts, 7.17]. Their text slots are moved to each load's glyphs at 0.426 µs per glyph.

**Per slot** [expected], central (low-high), and the session's fit (R-21, 7.17) [inferred from measured]:

| Part | Before | With R-00b | Measured |
|---|---|---|---|
| An icon: Lua, `Vector3`, `Color`, the bitmap | 0.53 (0.49-0.77) | 0.54 (0.49-0.62) | 0.83 |
| A text of 1.65 glyphs | 2.41 (1.96-2.93) | 2.90 (2.77-3.09) | 3.26 |
| A text of 3 glyphs ("40%") | 2.77 (2.41-3.66) | 3.47 (3.38-3.63) | 3.83 |
| Path R's own part of an icon and a text: everything but the two draw calls | **0.52** (0.43-0.67) | **0.52** (0.43-0.67) | **1.17** (an icon 0.55, a text 0.62) |
| The world markers' own part of a slot | 2.3-3.3 | 1.75-2.75 | 3.61 (an icon 0.68, a text 2.93) |
| D1's ratio: Path R's own part over the world markers' | 0.13-0.29 (central 0.19) | 0.16-0.38 (central 0.23) | **0.32** (icon 0.81, text 0.21) |
| Lua per text above the text call (D1's limit 0.5; the overrun accepted on 2026-12-19) | 0.20 (0.16-0.27) | the same | about 0.56 (0.62 with the text's `Vector3` and `Color`) |

- **Against D1** (the maintainer's budget, 2026-12-17; modernization plan, "R3 status"): Path R's own part of a slot at most half the world markers' own part. Before the session the model put Path R's 0.43-0.67 µs at about 0.13-0.29 of theirs, with R-00b's calls at 0.16-0.38 [expected]. Offline, in `parity.lua --grid`'s scene, the world markers' own part per slot draw call (their Lua and the stand-ins of every engine call but the draw call) is 1.52-1.62 µs and Path R's 0.32-0.35, a ratio of 0.20-0.22 over five runs, their walk of empty slot passes left out of both [measured, offline]. In the game the ratio measured 0.32, within the half, with both own parts above the model: Path R's about 2.2 times it (1.17 µs against 0.52), the world markers' 3.61 µs against 1.75-2.75 (7.17) [inferred from measured]. Lua per text above the text call: expected about 0.16-0.27 µs, under the 0.5 µs limit [expected]; measured about 0.56 µs, over it by about 0.1 [inferred from measured]. The maintainer accepted that overrun on 2026-12-19 (modernization plan, "R3 status"). Whole slots: expected Path R about 0.5-0.6 of the world markers', as both pay the text call, about three quarters of a slot; by the session's fits an icon with a text of 1.65 glyphs costs Path R about 4.1 µs and the world markers about 6.5, about 0.63 [inferred from measured]. D1 does not gate whole slots; they are reported.
- Each 0.1 µs of S moves the typical load's grid at 80 visible bars by about 14 µs, and twelve effects' by about 96 µs.

**The grid's draw per frame**, every bar visible, R2's texts off, µs [expected], **before** the session; Path R central (low-high), the world markers from their 4.9-5.9 µs per icon with a text and 1.5-2.5 per icon alone [hypothesis for the icon alone]:

| Load (icons + texts per bar) | Path R, 8 | 30 | 80 | World markers, 8 / 30 / 80 |
|---|---:|---:|---:|---|
| Typical (1.98 + 1.71) | 42 (35-52) | 157 (132-198) | 420 (352-528) | 70-86 / 263-322 / 702-861 |
| `free2` (2 + 1, "40%") | 31 (27-42) | 118 (104-158) | 315 (279-423) | 51-67 / 192-252 / 512-672 |
| `free4` (4 + 3) | 75 (63-95) | 284 (238-359) | 757 (636-958) | 129-161 / 486-606 / 1,296-1,616 |
| `free6` (6 + 5) | 124 (104-157) | 465 (392-592) | 1,242 (1,046-1,579) | 208-256 / 780-960 / 2,080-2,560 |
| `dots` (6 + 5, one glyph each) | 115 (94-140) | 433 (353-527) | 1,155 (941-1,406) | 208-256 / 780-960 / 2,080-2,560 |
| Twelve effects (12 + 12) | 297 (253-383) | 1,114 (950-1,439) | 2,970 (2,533-3,838) | 470-566 / 1,764-2,124 / 4,704-5,664; at 30 about 2,140 measured (PF-10, 7.12) [measured] |

The same **with R-00b's calls** [expected]; the world markers with their icon alone at 1.15-1.65 µs and their text slots moved to each load's glyphs:

| Load (icons + texts per bar) | Path R, 8 | 30 | 80 | World markers, 8 / 30 / 80 |
|---|---:|---:|---:|---|
| Typical (1.98 + 1.71) | 48 (46-52) | 183 (173-197) | 488 (463-527) | 66-81 / 248-304 / 663-810 |
| `free2` (2 + 1, "40%") | 37 (35-39) | 139 (133-149) | 373 (356-398) | 51-63 / 191-236 / 511-631 |
| `free4` (4 + 3) | 87 (83-95) | 329 (312-356) | **879** (832-950) | 121-149 / 455-560 / 1,213-1,493 |
| `free6` (6 + 5) | 145 (137-156) | 544 (517-587) | 1,453 (1,378-1,565) | 198-242 / 744-909 / 1,984-2,424 |
| `dots` (6 + 5, one glyph each) | 131 (123-143) | 493 (463-538) | 1,316 (1,236-1,437) | 184-228 / 692-857 / 1,847-2,287 |
| Twelve effects (12 + 12) | 353 (337-378) | 1,325 (1,265-1,417) | 3,535 (3,374-3,780) | 470-566 / 1,764-2,124 / 4,704-5,664 |

Measured in the game, forced visible, the draw above the same scene without a load (R-21, 7.17) [measured]: Path R's `free4` grid 109 / 369.5 / 1,129 µs at 8 / 30 / 80 Ragers and its `free6` grid 165.5 / 569 / 1,673.5; the world markers' 109.5 / 507.5 / 1,736 and 264.5 / 793 / 2,732.

**The rest, per frame** [expected]:

- **Polls,** both renderers alike, at 144 fps with 8 / 30 / 80 enemies: no effects 1.6 / 6.0 / 16; `free2` 3.5 / 13 / 35; typical 4.0 / 15 / 40; `free6` 9.2 / 35 / 92; twelve effects 14 / 54 / 143. At 60 fps 2.4 times as much per frame, the same per second. Measured (7.17) [inferred from measured]: an idle poll about 3.7 µs with the lane's 0.049 µs per Rager taken out, about 4.5 with it (R-20); with four buffs about 5.7-6.4 µs and with six about 10.9, where the model takes 9.8 and 13.2 (R-21's update above the scene without a load, taken as polls), so about 0.7-1.3 µs per buff above an idle poll of 2.9, not 1.71.
- **The lane:** 0.4 / 1.5 / 3.9 µs (7.3 at 150 enemies). In the game polls and the lane grow together (polls = lane × 10 / fps), so R-20 does not split them.
- **Slot writes,** at the rate of a poll that finds a change (the world markers' writer does at least as much): offline 0.94 / 1.41 / 4.11 µs per write with 2 / 3 / 12 active indicators and 0 bytes, measured on the design's version of the writer before R3 was built [measured, offline], so about 4.2 / 6.3 / 18.5 µs in the game. Not isolated in the session: after a load's first visits the harness only refreshes the buffs, which rewrites no slot (`tests/Healthbars/bench/README.md`, "The status condition"), and every block of the timed runs with a load (R-21 to R-25's allocation run) had `status_load.adds` 0; only the hands-on rounds' first blocks held the load's first visits.
- **Records kept visible by indicators:** R1's bar, about 2.9 µs (R-03: 232 µs for 80, 7.10), and the label when on, about 6.9 µs for "Carapace Armoured" (R-17, 7.16; 7.14 µs in R-17b, 7.17) [inferred from measured]; out of view such a record pays R1's per-record update, about 1 µs. In the bench's fights about 25 % more bars are visible with indicators [measured, offline].

**Scenes for R3's session**, µs per frame: before and with R-00b [expected] at 144 fps; measured [measured] (7.17):

| Scene | Path R before | Path R with R-00b | Path R measured | World markers before | World markers with R-00b | World markers measured |
|---|---|---|---|---|---|---|
| A. Idle (R-20): 80 tracked Ragers, indicators on, no effects, nothing visible | R1's 11 + polls 16 + lane 4 ≈ **31** (11 with the indicators off) | the same: no grid | **39**, 12 with the indicators off | the same polls, inside their markers' update | the same | not run (R-20 runs Path R alone) |
| B. The grid alone (R-21): 80 forced visible, `free4` | ≈ **760** above R1 | **879** (832-950), 922 (875-993) with the polls at the session's rate | **+1,151.5** (`r_us` above the scene without a load; draw +1,129) | ≈ 1,300-1,600 | 1,213-1,493, 1,420 (1,280-1,560) with the polls | **+1,807.5** |
| C. Visible through indicators alone (R-23): 80 Ragers, no hits, `free2`, the defaults (label on) | 80 × (2.9 + 6.9 + 3.9) + polls 35 + lane 4 ≈ **1,140** (114 / 427 at 8 / 30) | 80 × (2.9 + 6.9 + 4.66) + polls 35 + lane 4 ≈ **1,196** (120 / 449 at 8 / 30); 1,203 at the session's poll rate | **1,408.5** (`r_us`; `total_us` 1,523) | 80 × (28-32 + 9.6 + 5.9 + 1.5-2.5) ≈ 3,600-4,000 | 3,599-3,959; 3,581-4,021 at the session's poll rate | **5,269** |

**The model against the session**, µs per frame [expected; measured]. Path R is `r_us`, the world markers `total_us`, each above the same scene without a load where the row says so; the model columns use the session's counts, so they differ slightly from the scenes above, which assume 144 fps:

| Row (7.17) | Model before | Model with R-00b | Measured |
|---|---|---|---|
| R-20, the indicators on less off, 80 / 30 / 8 Ragers | 20 / 6.8 / 1.8 | the same | 27 / 13 / 6 |
| R-21 without a load, Path R, 80 / 30 / 8 | 252 / 94 / 25 | the same | 249.5 / 119.5 / 53 |
| R-21 without a load, world markers, 80 / 30 / 8 | 2,419 / 906 / 241 | the same | 2,887.5 / 1,373.5 / 491.5 |
| R-21 at 80, Path R above no load, (a) / (b) / (c) | 218 / 800 / 1,297 | 221 / 922 / 1,496 | 304 / 1,151.5 / 1,743 |
| R-21 at 30, the same | 80 / 297 / 477 | 81 / 342 / 551 | 95.5 / 378.5 / 580.5 |
| R-21 at 8, the same | 21 / 79 / 127 | 21.5 / 91 / 147 | 30 / 113.5 / 171 |
| R-21 at 80, Path R's grid draw alone, (a) / (b) / (c) | 179 / 757 / 1,221 | 182 / 879 / 1,419 | 261.5 / 1,129 / 1,673.5 (draw above no load) |
| R-21 at 80, Path R's polls, (a) / (b) / (c) | 39.5 / 42.6 / 76.4 | the same | 16.5 / 22.5 / 60.5 (update above no load) |
| R-21 at 80, world markers above no load, (a) / (b) / (c) | 694 / 1,522 / 2,438 | 503 / 1,420 / 2,288 | 393.5 / 1,807.5 / 2,934 |
| R-21 at 30, the same | 253 / 560 / 890 | 181 / 521 / 834 | −54.5 / 494.5 / 764 |
| R-21 at 8, the same | 67 / 149 / 237 | 48 / 139 / 222 | −34 / 102.5 / 260.5 |
| R-22 `dots`, Path R / world markers | 1,491 / 4,858 | 1,652 / 4,606 | 1,907 / 5,460 |
| R-22 DoT numbers only, Path R / world markers | 1,273 / 4,053 | 1,430 / 4,039 | 1,699.5 / 4,977 |
| R-23 (scene C), Path R / world markers | 1,145 / 3,822 | 1,203 / 3,801 | 1,408.5 / 5,269 |

Reading it [inferred from measured, unless marked]:

- **R-00b's text call moves the model toward the session, not all the way.** The measured Path R values with a grid (R-21, R-22, R-23) are 1.05-1.40 times the model with R-00b's calls, against 1.20-1.44 times before. For `free4` at 80 Ragers the text call closes about a third of the gap in the grid's draw (757 → 879 against 1,129), for `free6` about two fifths (1,221 → 1,419 against 1,673.5), and for the icon-only load nothing (179 → 182 against 261.5). The model's structure holds, as it did for R2.
- **What is left is Path R's own part:** about 0.28 µs per draw call above the model with R-00b over R-21's nine cells (738 µs over 2,596 calls; 0.11-0.45 by cell). By the fit an icon's own part is about 0.55 µs and a text's 0.62, where the model takes 0.26 each (Lua 0.20, `Vector3` and `Color`): per slot 1.17 µs against 0.52, about 2.2 times. Path R's draw per icon in the icon-only load is steady across the Rager counts: 0.82 / 0.75 / 0.88 µs at 80 / 30 / 8.
- **The polls err the other way:** about 0.7-1.3 µs per buff instead of 1.71 (above, "Polls"). Idle, R-20's on less off fits about 3.9 µs a frame plus 0.29 µs per Rager, about 3.7 µs per idle poll with the model's lane of 0.049 µs per Rager taken out (4.5 with it), against the model's 2.9.
- **R-23:** 1,408.5 µs against 1,203 expected. R-21's fitted grid gives this load about 66 µs more than the model (439 against 373) and the label at R-17b's 7.14 µs about 19 more, which leaves about 120 µs, about 1.5 µs per Rager, not attributed.
- **Without a load** Path R measures as modelled at 80 Ragers (249.5 against 252) but about 25-28 µs more at 30 and 8 (119.5 against 94, 53 against 25): a part that does not grow with the bars, which R1's 2.9 µs per bar leaves out. It lies in R1's part rather than R3's: R-20's idle indicators add only about 4 µs a frame that does not grow with the Ragers.
- **The world markers** with R-00b's calls come out about 21-22 % under the session at 80 Ragers for (b) and (c) (1,420 against 1,807.5, 2,288 against 2,934) and about 28 % over for (a) (503 against 393.5). At 30 and 8 their scene without a load moves by about ±100 µs between runs (negative differences for (a)), so those cells say little. Their fit (7.17) gives an icon pass about 0.96 µs and a text pass 4.87 µs plus 0.426 per glyph: an icon with a text of 2.2 glyphs about 6.76 µs, above PF-10's 4.9-5.9, with about 0.54 µs of Lua in an icon pass and about 2.8 in a text pass, so the equal Lua per pass behind their icon-alone input does not hold.
- **Why Path R's own part is about twice the model's** is not decided by this session's data [hypothesis]. (1) The probe draws one material or one string 125 times in a row, where a grid frame mixes 4-6 materials, different strings and the bars' rects, and on-screen `Gui2` calls already cost 0.27-0.43 µs in different sessions (7.1); 0.28 µs more per call in a real frame would bring Path R's own part to the model (an icon 0.27, a text 0.34). Against it, in R-22 the 400 more DoT icons of `dots` cost about 0.58 µs each, near the model's 0.54, if the texts of the numbers-only run cost as the dots' texts. The same extra cost on both renderers' draw calls would lower D1's icon ratio from 0.81 to 0.68 and the slot ratio from 0.32 to 0.20 [inferred]. (2) A grid cost per record well above the model's 0.11 µs: R-21 cannot separate it, as a fit with a term per record gives an icon −0.085 µs and a record 3.6 µs. (3) The grid's Lua running at about 10-12 times its offline time in the game, not the 4-4.5 times R2's texts did.
- **D2's check** (R-20): expected idle polls of about 16 µs (20 with the lane) at 80 Ragers and 144 fps, with the maintainer revisiting D2 above about 10 µs; measured, the indicators add 27 µs at 80 Ragers and 146 fps, polls and lane together (7.17) [measured]: the trigger is met, and D2 goes back to the maintainer. The maintainer chose cheaper polls the same day; the short path built for them takes 46 % off Path R's idle update offline, and about 16 µs instead of 27 is expected at 80 Ragers (7.18) [measured, offline; expected]. In the game on its build the indicators added 26 µs at 80 Ragers (38 against 12), about 1 µs less than before, and the game's profiler put about a third of Path R's records update on the lane's tick (7.19) [measured]. With the lane's timers then kept in one array, Path R's status step at 80 Ragers takes about 6 µs a frame less offline with the caches emptied before each frame, 0.17 µs with them warm (7.20) [measured, offline]. In the game on the array's build the indicators added 15 µs at 78 Ragers (26 against 11), about 11 µs less than on `71965fb`'s mod files and within the 8-12 expected; D2's trigger is still exceeded (7.21) [measured]; the maintainer accepted that cost on 2026-12-20, with nothing more optimized for it.
- **R2's check** (R-17b): after `d0bb171` Path R's own part should have been about 0.38-0.49 µs per number and 0.24-0.35 per label or DPS report (R2 cost model), so R-17's defaults at 80 Ragers about 1,050-1,090 µs against 1,127 before [expected]; measured 1,155 µs (7.17) [measured]. R3 added no Lua to the texts' path (7.17) [measured, offline]. A number's own part above its call came to about 1.0-1.1 µs, over R2's limit of 0.5 [inferred from measured]; the maintainer accepted that overrun on 2026-12-19.

**Nothing when off** [measured, offline]: with every indicator off, or both categories off on every breed, no state, birth or poll; the status step reads two numbers per frame; the records pass and the draw read no R3 field in a frame without an event (the unit tests' proxy entries, host and client); Path R's engine calls per frame in the heavy `bars`, `text` and `text_alt` fights equal those before R3 (210.8, 290.6, 298.5). In the game (7.17) [measured]: with both categories off Path R's idle cost is R1's (R-20: 12 µs at 80 Ragers against 11 at R-03) with no poll and an empty lane, and with every kind's toggle off no poll and an empty lane with the grid's load on (R-24).

**Allocation:** none per frame [measured, offline]: 0 bytes over 1,000 frames of churning fights with polls, slot writes, countdowns, promotions, demotions, hides, releases, revisions and Stagger, through the records and the whole element, host and client (`tests/Healthbars/test_alloc.lua`), and in `Draw.draw` with the grid (`tests/Healthbars/test_draw.lua`). Event-rate bytes are counted apart: a state, a slot cache and its slot records, the lane's growth. In the game: 0 KB per frame (median) in every block of R-25's `free6` run on 30 Ragers, at most 0.03, and in every Path R block of R-20 to R-24 (7.17) [measured].

### Increments

Expected effects are [expected] throughout.

| # | Increment | Expected effect on cost | Checked at |
|---|---|---|---|
| 0 | Baseline documents and test runner | none | — |
| 1 | Bench tooling: in-game harness; offline bench and recorder from PR #360 | none on the mod; the tooling stays outside it | A |
| 2 | #252 package ownership | none per frame; load time only | B |
| 3 | Lifecycle, renderer-neutral | none in steady state; no duplicate markers after a hot reload, which would double the per-marker cost | B |
| 4 | Health and DPS correctness | small: max health cached per unit instead of looked up every frame | B |
| 5 | Settings and hook policy | settings cache on the boss path and in `Healthbars.lua`; `add_attack_result` hooked only for a client's damage numbers, `BtStaggerAction` only for the `Stagger` indicator, so with those off no attack or stagger goes through a Healthbars hook [expected]. The boss HUD `update` hook stays registered from load, and every DMF dispatch allocates (`dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 199`) [source], so that hook is checked against the zero-allocation criterion | B |
| 6 | Status engine and layout modules | poll cost follows the buffs an enemy carries, not the effects Healthbars supports; no per-poll strings or record tables; slots rebuilt only on real changes; staggered poll phases, at the price of about 17 % more polls at 60 fps; draw calls unchanged at the legacy schedule (recorder, `schedule=legacy`); built, offline numbers in 7.11 | C |
| 7 | 1.14 status corrections | negligible: two more sources of increased damage taken, dead fallback lookups removed | C |
| 8 | Boss bars | built (modernization plan, "Increment 8 status"; offline numbers in 7.13): indicators written only when they change, so a bar in a frame without a change makes 6 Lua calls and about 25 reads, writes only its poll timer and nothing into the widget; the update hook returns at once without a boss, which leaves DMF's dispatch; bars 3-6 gain an indicator widget each, paid in the draw while those bars show: a fixed part per widget, also with the setting off once it exists, and about 6 µs per shown indicator in the game; at six bosses with 12 effects each about 680 µs for the boss element plus the widgets' fixed part, against 516 µs at `306816e`; one or two bosses slightly cheaper. Measured in the game (7.14) [measured]: 745 µs at six bosses, 155 and 281 µs with one and two; a hidden widget still costs about 17 µs, which parking hidden widgets out of their groups removes (built after the session, 7.13). 8e, the top bars' adaptive layout: a call and about 18 table reads per top bar and frame, one name measurement per boss, the draw unchanged [source]; offline about 1 µs more update at six bosses (7.13) [measured, offline]; not measured in the game. 8f, no indicator left out on a boss bar: a write sets 64 numbers more (both box sizes of every slot), and a shrunk row adds a division and a multiplication per slot and per placed font [source]; the draw grows by each indicator 8e left out, about 6 µs each in the game, so at six bosses with 12 effects each about 775 µs by 7.13's model instead of 680 [expected]; offline update and draw within the runs' spread (7.13) [measured, offline]; not measured in the game (FT-21 checked its layout only). 8g (the commit after `dd20a4c`), two indicator rows on boss bars 3-6: two more table reads per bar and frame, and on bars 3-6 a node read and a call of a few reads in place of the widget offset's two reads, no allocation [source]; the same indicators drawn, only bars 3-6's in two rows, and no measurable change in the offline update (7.13) [measured, offline], so 7.13's model stands [inferred]; not measured in the game (FT-22 checked its layout only). 8h (the commit after `a8697e3`), bars 3 and 4 below grudge marks: per frame three table reads for bars 3 and 4, and while marks show the gates' call and reads, two calls that read the bar's and the Toughness bar's records and a loop over the moved group's few widgets, a call and four to six reads each, the push tables written only when the push changes, no allocation [source; the allocation test, with the bars moving, 0 bytes: measured, offline]; no measurable change in the offline update, where the bench gives no grudge marks (7.13) [measured, offline]; not measured in the game (FT-23 checked its layout only, on 8i's `62f7b5d`). 8i (`62f7b5d`), the classic layout on the top bars and the move of the boss HUD: offline numbers in 7.15 [measured, offline]; not measured in the game (FT-23 to FT-25 and CMP-14 checked its layout and the move's timing only, 7.15) | C |
| 9-12 | Renderer, gate R | the main reduction for healthbar-only; see above. R2 (built): its model expected about 22 / 81 / 217 µs at 8 / 30 / 80 visible bars with the defaults at S = 0.8 µs and nothing with every text off (R2 cost model); measured in the game (7.16), +99 / +326 / +855 µs with the defaults and the harness's hits, and nothing with every text off (231 µs against R-03's 232) [measured], as the text call costs about 2.25 µs for a number and about 6.1-6.7 µs for the Ragers' label [inferred from measured]. R3 (built, offline in 7.9): its model expects about 20 µs a frame for the polls and the lane with 80 idle Ragers at 144 fps, about 760 µs for `free4`'s grid on 80 visible bars against 1,300-1,600 µs for the world markers', and nothing with every indicator off (R3 cost model); offline Path R's heavy `status` fight takes about 80 % less Lua time than the world markers' (7.9) [measured, offline]; with the status text call R-00b measured, the model expects about 879 µs for that grid [expected]; measured in the game (7.17) [measured]: the indicators add 27 µs a frame with 80 idle Ragers, `free4`'s grid on 80 visible bars adds 1,142 µs to Path R's total and 1,807.5 µs to the world markers', and with every indicator off Path R makes no poll and its lane is empty; D1's slot ratio 0.32, its Lua per text about 0.56 µs, D2's idle-poll trigger met; D2's short path then cut Path R's idle update with 80 Ragers from 5.18 to 2.81 µs offline, about 16 µs instead of 27 expected in the game (7.18); in the game it saved about 1 µs (26 µs added at 80 Ragers), and the lane's tick took about a third of Path R's records update in the game's profiler (7.19); the lane's timers then moved into one array, about 6 µs a frame less at 80 Ragers offline with the caches emptied before each frame, about 8-12 µs less expected in the game (7.20); in the game it took about 11 µs off, the indicators adding 15 µs at 78 idle Ragers, still above D2's trigger (a cost the maintainer accepted on 2026-12-20), and R-21's grid measured as in R3's session (7.21) | B, C |
| 13 | Sanctification | built (modernization plan, "Increment 13 status"; offline numbers in 7.24): one more effect in the status engine, a DoT entry reading `holy` alone, paid only when enabled. Switched off, a poll runs `720294c`'s bytecodes one for one; on, the default, a poll of an enemy that carries buffs walks one more entry (14 bytecodes, within the offline runs' spread), an enemy with nothing on it takes the short path as before, and a carried `holy` adds about 205 ns per poll offline (106 bytecodes; 250 ns and 120 bytecodes against a poll with the switch off); no allocation [measured, offline]. In the game about 0.75-1.3 µs more per poll of a Sanctified enemy, about 0.05-0.09 µs a frame each at 144 fps, plus its icon and number where they show [expected]. D5's case: on by default, so a player who had turned every DoT off gets Sanctification and its polls back; with every indicator off, Path R's poll lane and the boss bars' polls, which cost nothing then (R-24, 7.21), come back at about the indicators' idle cost, 15 µs a frame at 78 Ragers (R-20, 7.21), until the player turns it off [inferred from measured]. Measured in the game with increment 14 (7.27) [measured]: with `dots7` on 30 forced-visible Ragers it adds 85.5 µs a frame, 83.2 of it the draw of its icon and number (PF-07); with only Sanctification on, 80 forced-visible Ragers without `holy` take 20 µs more than with every kind off (R-24) | D1 |
| 14 | Timers (#157, #159) | built (modernization plan, "Increment 14 status"; offline numbers in 7.25 and 7.26), paid only by effects in `Time (s)`: with none, a poll runs `db47550`'s bytecodes one for one, and an enemy with nothing on it takes the short path as before. An effect in `Time (s)` adds about 120-340 ns to a poll offline (91-169 bytecodes), a client's rules about as much as a host's; no allocation; a state grows from 2.8 to 3.2 KB. Four cuts, built because the first in-game session's cost rows were over their bounds: with the game's `dots7` load all in `Time (s)`, a host's poll went from about 4.3 to 3.6 µs, a client's from 4.4 to 3.9, and the slot rewrite a countdown's step causes from about 2.6 to 1.0 µs [measured, offline]. Such a poll costs about 0.8-1.2 µs more than one with the defaults on a host and about 1.1-1.5 µs by a client's rules (7.26), at 7.10's ratio about three times that in the game [expected]. Measured in the game on `f463c54` (7.27) [measured]: idle, `Time (s)` costs what the defaults cost; with `free6` it takes 39.5 µs a frame less at 80 forced-visible Ragers, as it draws fewer digits; with `dots7` 87.2 µs more on the host (10.76 a poll; update 29.0, draw 58.5) and 225.5 by a client's rules, and 37.2 at 30 Ragers. The three `dots7` rows (R-27 twice, PF-07) are over their bounds: Failed, the overruns accepted by the maintainer on 2026-12-22. The cuts saved about 20-42 µs a frame of update there at 80 Ragers in `Time (s)`, an estimate across two sessions [inferred from measured] | D1 |
| 14b | A client's times from the hits (#157) | built (modernization plan, "Increment 14b status"; offline numbers in 7.28), paid only by a client that shows a `Time (s)` with a rule for hits: every attack report then costs 17 ns (a DoT's tick) to about 0.6 µs, and a poll with a counted hit about 0.1 µs more with three effects and 0.4 with eight; per frame up to about 11 µs more on average in the heaviest offline scene, and 49 in the slowest 1 % of its frames. A host and a client on `Stacks`: nothing that stands out. No allocation; a state grows from 3.2 to 3.5 KB [measured, offline]. Burn, Warpfire and Phosphor Burn now draw a number of two or three characters where they drew a `?`, so 7.27's client rows, already over their bounds, are expected to cost more [expected] | D2 |
| 15 | Width scale (#191) | built (modernization plan, "Increment 15 status"): applied on a settings change, by one pass over the tracked enemies; at any width one more bytecode per drawn frame and one per enemy whose texts are drawn, and nothing else [source]. No allocation beyond one slot grid per width, about 0.9 KB each [measured, offline]. With the enemies' own widths after it, every bar reads its left end from its record: the bytecodes per bar, text pass and records pass stay the same, one table read in place of a variable's, and a drawn frame's setup has three fewer, two fewer than before increment 15 [source]. Not measured in the game, increment 15's session included | D2 |
| 16 | Readability (#158) | built (modernization plan, "Increment 16 status"): **Outlined numbers** is off by default and then one comparison per number above enemies [source]; on a boss bar two more passes to walk per shown indicator widget, about 1 µs a frame [expected]; `Soft shadow` one bitmap per number, 0.44 µs, and `Full edge` four more texts per number, 12.8 µs [measured] (7.29); Sanctification's icon four more bitmaps, about 1.4 µs [expected] | 16's session, D2 |
| 17 | A warning before effects end (#160) | built (modernization plan, "Increment 17 status"): on by default; off, one test per poll and one per drawn icon [source]; on, about 10 µs a frame with 30 enemies that have four of its effects, and 15 more with all 120 icons pulsing [measured] (7.30); as a client the attack reports are read too (7.28); no engine call more in the draw [source] | 17's session, D2 |
| 18 | Overlapping healthbars (#192) | the nearest on top: the drawn healthbars sorted by distance and drawn in a second loop: about 1, 3 and 5 µs a frame more with 10, 30 and 80 healthbars, whether the enemies stand or walk (bars only; with texts and indicators the difference is lost in the scatter between runs). At most 8 and 46 µs in a single frame in which the whole order of 30 or 80 turns round, which no fight does; no allocation, no engine call [measured, offline] (modernization plan, "Increment 18 status"); the fade: its test version cost 7.5 to 17 µs a frame in the Psykhanium [measured]; the setting, off by default: off, one test a frame and a few writes per own hit, not measurable; on, about 2, 4 and 9 µs a frame on average at 60 frames a second with 11, 35 and 80 enemies that all have healthbars: 0.5, 1.3 and 3.2 µs in every frame, and a look, five times a second, of 16, 35 and 77 µs, without the engine's own work, and about 2 µs more of drawing with 80 [measured, offline]; in the game about 7 µs a frame with a horde of 35 and about 2 with 11 elites, the update alone (7.31) [inferred from measured] | 18's session, D2 |
| 18b | Sizes, colours and a limit for the texts | at most 0.007 µs more per text and 25 bytecodes less per frame with texts; other sizes and colours cost what the defaults cost; a new number in a full row 0.13 to 0.16 µs [measured, offline] (modernization plan, "Increment 18b status"). Not measured in the game, increment 18b's session included | D2 |
| 19 | Final reports and README | none | — |
| 20 | Release preparation | none | — |

## 7. Results

Checkpoint A (2026-12-11) filled 7.1, 7.2 and the forced-visible rows of 7.4, and the B0 probe after it added the engine call costs to 7.1. 7.9 adds R1's, R2's and R3's offline comparisons with the world markers, 7.10 checkpoint B, 7.11 increment 6 offline, 7.12 checkpoint C (increments 6 and 7 in the game), 7.13 increment 8 offline, 7.14 checkpoint C's second session (increment 8 in the game), 7.15 increment 8i offline, 7.16 R2's session in the game, whose R-00 probe added the text call to 7.1 and whose repeat of R-03 a row to 7.4, 7.17 R3's session in the game, whose R-00b probe added the status grid's calls to 7.1, 7.18 D2's short path offline, 7.19 its check in the game, 7.20 the poll lane's timer array offline, 7.21 its check in the game, 7.22 R4 offline, 7.23 R4's session in the game, 7.24 increment 13's engine-only cost offline, 7.25 increment 14's, 7.26 its cost per timed poll and the four cost cuts offline, 7.27 increment 14's two sessions in the game, and 7.28 increment 14b offline. Everything else is still pending. Columns follow section 2.

**How the checkpoint A numbers were taken** [measured]. One session per build, the game restarted between them, minimal load order (DMF, Healthbars, LuaExec; UIThrottle not loaded), the Psykhanium as host with its own enemy loop stopped. 80 passive Ragers on a grid 10-20 m ahead of a fixed camera (in the #352 session five of them stood at 21.5-22 m, because five grid points were off the navmesh); all 80 healthbar markers were in range and drawn. Healthbar-only settings, applied by the harness and restored afterwards. Each scene is 16 blocks in ABBA order, 8 with Healthbars enabled and 8 with it disabled through DMF, 300 recorded frames each after 60 dropped ones. A µs value is the median of the enabled blocks' medians minus the same for the disabled blocks; Mean is the same difference of block means; P95 and P99 are differences of the medians of the per-block percentiles. Allocations are the median per frame of `collectgarbage("count")` deltas inside the world-marker update and draw. The engine-call column comes only from the offline bench (7.8), a different scene.

### 7.1 Environment (checkpoint A)

| Item | Value |
|---|---|
| Game build | `game_version = 1.14.0-b840071` in the console log, engine branch `Patch1.14.x` [runtime-confirmed]: Darktide 1.14.2, the hotfix of 2026-12-10 (Steam build 27237733), whose version string stayed at 1.14.0 |
| LuaJIT version and JIT status (`jit.version`, `jit.status()`) | `LuaJIT 2.1.1771479498`, JIT off [runtime-confirmed] |
| Clock resolution and read overhead | `Application.query_performance_counter` and `time_since_query`: about 1 µs resolution; one read 0.04 µs, a mark and a read 0.064 µs [measured]. A handle is a slot that doesn't outlive the frame (a handle kept to a later frame read −1) [runtime-confirmed], so the harness takes frame time from the `dt` the HUD passes |
| Cost of one engine call | The engine calls Path R makes, from the B0 probe: table below [measured]. `Gui2.slug_text` (R2's text) from the harness's `probe` in R2's session, 2026-12-17 (R-00, below) [measured]. The status grid's texts and icons, `Vector2` and `Gui.scale_vector3` from the same probe in R3's session, 2026-12-19 (R-00b, below) [measured] |
| `Gui.scale_vector3` and the 1-px floor | `Gui.scale_vector3(Vector3(0.3, 0.3, 7), 1.3333)` returns `(1, 1, 7)`, and at scale 1 `(0.3, 0.3)` becomes `(1, 1)`: x and y have a floor of 1 px, z is not scaled [runtime-confirmed, B0] |
| The HUD renderer's render pass | `render_pass_flag` and `base_render_pass` are nil on the HUD's renderer [runtime-confirmed, B0] |
| Frame rate in the acceptance scene | 26.10.24, all 80 bars forced visible: frame time 13-15 ms with Healthbars enabled and about 7 ms with it disabled (six samples of the main timer's `dt`, not a block statistic) [measured] |

**Engine call costs (R-00, the B0 probe)** [measured]. 2026-12-11, after checkpoint A, as host in the Psykhanium at 2560×1440 with a HUD renderer scale of 1.3333. Each value is µs per call net of an empty loop, the median of 3 runs of 2,000 calls inside one frame. B0 was a one-off script; since R1 the harness's `probe` makes the same calls and a few more, `Camera.inside_frustum` among them (`tests/Healthbars/bench/README.md`, "Engine call costs and the 1-px floor").

| Call | µs per call |
|---|---|
| `Vector3(1, 2, 3)` | 0.03 |
| `Color.create(a, r, g, b)` | 0.03 |
| `Gui2.rect`, on screen, alpha 255 | 0.33 (0.29-0.35) |
| `Gui2.rect`, off screen, alpha 0 | 0.17-0.26 |
| `Gui2.bitmap` of the bar's end cap (`content/ui/materials/bars/simple/end`), on screen | 0.39 (0.38-0.42) |
| `Gui2.bitmap`, off screen, alpha 0 | 0.20 |
| `Unit.world_position` and `Vector3.to_elements` | 0.042 |
| `Camera.world_to_screen` | 0.136; with `to_elements` 0.154 |
| `Quaternion.to_elements(Camera.local_rotation(camera))` | 0.06 |
| `GameSession.game_object_field(session, id, "damage")`, a client's health read | 0.21-0.24 |
| `ScriptUnit.has_extension` (Lua) | 0.016 |
| `HudHealthBarLogic:update` with an unchanged value (Lua) | 0.175, 0 bytes allocated |

- The `Gui2` values differed by up to 0.09 µs between runs, the others by 0.03 µs or less.
- A `Gui2` call that cannot show anything (alpha 0, off screen) still costs half or more of a drawn one, so leaving such calls out, as #352 and R1 do, saves engine time too.
- Section 6's R1 cost model is built on these values.

**The same calls at checkpoint B (R-00, the harness's `probe`)** [measured]. 2026-12-11, R1 build, the same PC, scene and resolution; three probes, each the median of three interleaved rounds of 2,000 calls. Changed against B0: `Camera.inside_frustum` 0.230 (0.227-0.237), measured for the first time; `Gui2.rect` on screen 0.425 (0.373-0.475); `Gui2.bitmap` on screen 0.433 (0.417-0.506); `GameSession.game_object_field` 0.199; idle `HudHealthBarLogic:update` 0.167, 0 bytes. Everything else is within 0.01 µs of B0, and the 1-px floor and the render pass are as above. Section 6's model took `inside_frustum` at 0.14, so it was 0.09 µs low per drawn bar.

**The text calls in R2's session (R-00, the harness's `probe` at `4c91083`)** [measured]. 2026-12-17, `b3a3e78`'s mod files, Darktide 1.14.3 (Steam build 27321032), the same PC, the Psykhanium as host at 2560×1440 with a HUD renderer scale of 1.3333 (HUD scale 100 %), the harness's 80 Ragers spawned (7.16); LuaJIT 2.1.1771479498, JIT off. Three probes, each the median of three interleaved rounds: 2,000 calls a loop, 250 a text loop (`text_calls`). Nothing in `skipped`; the 1-px floor as above, and the HUD renderer's `render_pass_flag` and `base_render_pass` nil, as above. The texts are drawn as Healthbars' logic pass draws them (font, box, options), white, near the top of the screen (`tests/Healthbars/bench/README.md`, "Engine call costs and the 1-px floor"). The ranges are the three probes':

| Call | µs per call |
|---|---|
| `Gui2.slug_text`, the number `42` at 17 px (`text_number_17`) | 2.24-2.27 |
| The number `42` at 56.4 px, the newest number's size as its expand starts (`text_number_56`) | 2.23-2.29 |
| The string `"42"` at 17 px / at 56.4 px (`text_string_17`, `text_string_56`) | 2.24-2.31 / 2.16-2.44 |
| `"Unyielding"`, 10 glyphs, a label, at 14.4 px (`text_label`) | 4.40-4.50 |
| `"123 DPS"` at 14.4 px (`text_dps`) | 3.35-3.39 |
| `""` at 14.4 px (`text_empty`) | 1.19-1.26 |
| The number `42` at a size and alpha below 0, a number's last frame (`text_negative`) | 2.27-2.31 |
| `Localize` of an armour type's key, from the localization manager's cache (Lua, `localize`) | 0.30-0.36 |

- **S, one text call** [inferred from measured]: about 1.2 µs for an empty text; the three texts with glyphs lie on about 1.7 µs plus 0.27 µs per glyph, the space in "123 DPS" costing nothing (the fit gives 3.35 µs for it). A line through the empty text and the 10-glyph label instead, about 1.2 µs plus 0.33 µs per glyph, gives a two-digit number about 1.9 µs where it costs 2.25, and "123 DPS" about 3.5 if its space counts. Past 10 glyphs both are extrapolations: for the Rager's label, "Carapace Armoured" (16 letters and a space, 7.16), about 6.1 µs on the fit, 6.3 if the space counts, 6.7 on the line. A number costs the same as the string of its digits, the size between 17 and 56.4 px does not matter, and a number drawn at a size and alpha below 0 costs as much as a visible one. Section 6's R2 model had taken S at 0.8 µs for every text, in a range of 0.4-2.0 [hypothesis, before the session]; a two-digit number is above that range, and a label of 10 glyphs or more far above it.
- **The other calls**, within 0.03 µs of checkpoint B's but for the on-screen `Gui2` calls: `Camera.inside_frustum` 0.232-0.233; `GameSession.game_object_field` 0.17-0.19; idle `HudHealthBarLogic:update` 0.166-0.169, 0 bytes; `Vector3` 0.030 and `Color.create` 0.031; `Camera.world_to_screen` 0.137, 0.154 with `to_elements`; `Unit.world_position` with `to_elements` 0.041-0.044; the camera rotation read 0.056-0.057; `ScriptUnit.has_extension` 0.017-0.019 [measured]. `Gui2.rect` on screen 0.23-0.24 and `Gui2.bitmap` on screen 0.27-0.28, below B0's (0.33, 0.39) and checkpoint B's (0.425, 0.433); off screen at alpha 0 0.17 and 0.20-0.21, as before [measured]. Why the on-screen calls were cheaper in this session was not investigated.

**The status grid's calls in R3's session (R-00b, the harness's `probe` at `4f62e79`)** [measured]. 2026-12-19, `1d94c6a`'s mod files, Darktide 1.14.3 (Steam build 27321032), the same PC, the Psykhanium as host at 2560×1440 with a HUD renderer scale of 1.3333 (HUD scale 100 %) (7.17); LuaJIT 2.1.1771479498, JIT off. Three probes, each the median of three interleaved rounds: 2,000 calls a loop, 125 a text or status icon loop (`text_calls`). Nothing in `skipped`; the 1-px floor as above at the HUD scale and at 1, and the HUD renderer's `render_pass_flag` and `base_render_pass` nil, as above. The status texts are drawn as the world markers' status slots draw them: the nameplates' font, the text pass's options (line spacing, alignments, shadow), in a box of 25 × 25 UI units times the HUD scale, in the status texts' yellow; the icons as the HUD draws a bitmap (`tests/Healthbars/bench/README.md`, "Engine call costs and the 1-px floor"). The three probes' range, then their median:

| Call | µs per call |
|---|---|
| `Gui2.slug_text` of the stacks `"3"`, 1 glyph, at 14 units, right and bottom (`status_text_3`) | 2.23-2.40 (2.272) |
| The stacks `"16"`, 2 glyphs, the same (`status_text_16`) | 2.74-3.01 (2.904) |
| `"35%"`, 3 glyphs, at 11 units, centred (`status_text_35`) | 3.22-3.33 (3.256) |
| `"100%"`, 4 glyphs, at 9 units, centred (`status_text_100`) | 3.56-3.63 (3.576) |
| `"16"` without the `shadow` key (`status_text_16_no_shadow`) | 2.18-2.32 (2.208) |
| `"16"` without the two alignment keys (`status_text_16_no_alignment`) | 2.62-2.64 (2.624) |
| `Gui2.bitmap` of the Bleed icon / of the Brittleness icon in the slot's box (`status_icon_bleed`, `status_icon_brittleness`) | 0.272-0.288 (0.280) / 0.272-0.280 (0.280) |
| `Vector2(25, 25)` (`vector2`) | 0.023-0.024 (0.024) |
| `Gui.scale_vector3` of a position by the HUD scale (`scale_vector3`) | 0.028 |
| `Vector3`, `Color.create` | 0.029-0.030, 0.030 |

- **S, one status text call** [inferred from measured]: the least-squares line through the four texts' medians is 1.936 µs plus 0.426 µs per glyph, with residuals of −0.09 to +0.115 µs; the lines through each text's lowest and through its highest probe are 1.820 + 0.446 g and 2.088 + 0.402 g. The probe mixes sizes and alignments: from `"3"` to `"16"` at 14 units a glyph adds 0.63 µs, from `"35%"` at 11 units to `"100%"` at 9 units 0.32, so the slope is an average over them. The shadow is about 0.70 µs of `"16"`'s 2.90, the alignment keys about 0.28; without its shadow `"16"` costs what R2's string `"42"` at 17 px costs (2.21 against 2.20 µs). Section 6's R3 model had taken 1.7 + 0.27 g, in a range of 1.2 + 0.33 g to 1.7 + 0.54 g [hypothesis, before the session]: `"3"` and `"16"` lie just above that range (2.27 against 1.53-2.24, 2.90 against 1.86-2.78), `"35%"` and `"100%"` inside it.
- **The status icons' bitmap,** 0.280 µs for both, is inside the hypothesis's 0.27-0.43, close to the end cap's 0.266 in the same probes [measured].
- **R2's texts again** [measured]: the number `42` at 17 px 2.34-2.39 µs (2.24-2.27 on 2026-12-17), the string `"42"` at 17 px 2.20-2.25 (2.24-2.31), `"Unyielding"` 4.38-4.55 (4.40-4.50), `"123 DPS"` 3.22-3.45 (3.35-3.39), `""` 1.18-1.22 (1.19-1.26), the number at a size and alpha below 0 2.30-2.50 (2.27-2.31): the medians within about 4 % of the middle of R2's ranges, some higher and some lower; `localize` 0.28-0.30 (0.30-0.36). One call did not repeat: the number `42` at 56.4 px (`text_number_56`) took 6.26-7.21 µs where the string `"42"` at that size took 2.18-2.22; on 2026-12-17 they took 2.23-2.29 and 2.16-2.44. Its cause is unknown and was not investigated.
- **The other calls** [measured], within 0.03 µs of R2's session: `Camera.inside_frustum` 0.217-0.218; `Camera.world_to_screen` 0.124, 0.141-0.143 with `to_elements`; `GameSession.game_object_field` 0.18-0.19; idle `HudHealthBarLogic:update` 0.165, 0 bytes; `Unit.world_position` with `to_elements` 0.041; the camera rotation read 0.058; `ScriptUnit.has_extension` 0.017; `Gui2.rect` on screen 0.22-0.23 and `Gui2.bitmap` of the end cap on screen 0.27-0.28; off screen at alpha 0 0.17 and 0.20.
- Section 6's R3 model is redone with these values ("R3 cost model", "with R-00b").

### 7.2 Acceptance scene and gate R

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame (offline) |
|---|---|---|---|---|---|---|
| 26.10.24 | 6,129 | 6,204 | 6,420 | 6,599 | 0 KB | see 7.8 |
| #352 | 1,928 | 1,952 | 2,109 | 2,169 | 0 KB | see 7.8 |
| #352, world-marker floor (element without `update_function`) | ≈ 146 | — | — | — | — | — |
| #352, every marker at `max_distance` −1 | 404 | 427 | 499 | 616 | 0 KB | — |
| 26.10.24, comparable scene (elites and specials, damaged) | Pending | Pending | Pending | Pending | Pending | Pending |
| Reference healthbar mod, comparable scene | Pending | Pending | Pending | Pending | Pending | Pending |
| Checkpoint B build, R1 (Path R) idle: R1's own update and draw (7.10) | 11 | 11.2 | — | — | 0 KB | — |
| Checkpoint C build | Pending: not run in C's first session, whose scenes had 30 enemies (7.12) | Pending | Pending | Pending | Pending | Pending |
| Final build (D2) | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, re-run at D2 | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, re-run at D2 | Pending | Pending | Pending | Pending | Pending | Pending |

The floor row is derived: a separate run of 4 + 4 blocks with every Healthbars `update_function` wrapped, comparing the markers at `max_distance` −1 with Healthbars enabled; the world-marker time outside `update_function` minus the disabled blocks' world-marker time [measured, derived].

Where the time goes, 80 markers, medians per frame [measured]:

- **26.10.24:** about 590 µs in the world-marker update and 5,560 µs in drawing. Every marker within 25 m is drawn with all of its passes, also while fully transparent.
- **#352:** about 485 µs in the update and 1,420 µs in drawing. A transparent marker no longer draws its passes, but each one still goes through `_draw_markers`: `_get_fade`, then `UIWidget.draw` with its scenegraph position, resource-context push and pop, and a loop over every pass with visibility off (`scripts/managers/ui/ui_widget.lua:324-450`) [source], about 18 µs per marker.
- **#352 with every marker asleep:** about 250 µs in Healthbars' `update_function` (about 3.1 µs per marker, timing wrapper included), about 145 µs of world-marker work per live marker (about 1.8 µs each) and about 3 µs of drawing.
- **Forced visible:** a visible #352 bar costs about 10 µs more to draw than a transparent one, about 28 µs in all.

#352 alone takes 69 % off 26.10.24 in the acceptance scene and 55 % with every bar visible [measured]; 1,928 µs is still far above the 250 µs target for 80 enemies. The floor is 6.6 % of the 26.10.24 cost with `update_function` and about 2.4 % without it, so Path M passes the first half of the gate rule; the forced-visible scene, at 2,681 µs on #352, is the second half (7.4).

Gate R decision: **Path R**, decided at checkpoint A (2026-12-11). R1 is measured against the forced-visible target before the world-marker template is removed; if it misses, the work falls back to Path M. R1 is built, and section 6 expects about 175 µs in that scene [expected]; checkpoint B measures it (R-03). Reduction against 26.10.24 and verdict on the targets of section 1: pending the final build.

### 7.3 Enemy count (healthbar-only, idle)

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame (offline) |
|---|---|---|---|---|---|---|
| 26.10.24, 0 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 8 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 30 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 80 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 150 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 0 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 8 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 30 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 80 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 150 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 0 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 8 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 30 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 80 enemies | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 150 enemies | Pending | Pending | Pending | Pending | Pending | Pending |

### 7.4 Other scenes (80 enemies, except the debuff-heavy scene with 30 and the boss scenes)

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame (offline) |
|---|---|---|---|---|---|---|
| 26.10.24, forced-visible | 5,936 | 5,939 | 6,246 | 6,443 | 0 KB | — |
| #352, forced-visible | 2,681 | 2,650 | 2,916 | 3,076 | 0 KB | — |
| R1 (Path R), forced-visible: the R1 gate, R-03 (expected ≈ 175, section 6); R1's own update and draw (7.10), checkpoint B build | 310 (update 147, draw 163) | 323 | — | — | 0 KB | 889 in section 6's scene |
| R1 after the optimizations (`8ea556e`), forced-visible: R-03 again (7.10) | **232** (update 89, draw 143) | 245 | — | — | 0 KB | — |
| R2 build (`b3a3e78`'s mod files), R2 off, forced-visible: R-03 again (7.16) | 231 (update 83.5, draw 147) | 241.5 | — | — | 0 KB | — |
| Final, forced-visible | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, mixed | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, mixed | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, mixed | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, all features | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, all features | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, all features | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, debuff-heavy | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, debuff-heavy | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, debuff-heavy | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 1 boss | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 1 boss | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 1 boss | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 2 bosses | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 2 bosses | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 2 bosses | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, 3 or more bosses | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, 3 or more bosses | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, 3 or more bosses | Pending | Pending | Pending | Pending | Pending | Pending |

### 7.5 Each optional feature alone (final build, 30 enemies)

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame (offline) |
|---|---|---|---|---|---|---|
| Damage numbers | Pending | Pending | Pending | Pending | Pending | Pending |
| DPS report | Pending | Pending | Pending | Pending | Pending | Pending |
| Info label, armour type | Pending | Pending | Pending | Pending | Pending | Pending |
| Info label, enemy name | Pending | Pending | Pending | Pending | Pending | Pending |
| DoT indicators | Pending | Pending | Pending | Pending | Pending | Pending |
| Debuff indicators | Pending | Pending | Pending | Pending | Pending | Pending |
| Stagger indicator | Pending | Pending | Pending | Pending | Pending | Pending |
| Vanilla boss health bar indicators, 1 boss | Pending | Pending | Pending | Pending | Pending | Pending |
| Sanctification, with `dots7` (`fd96d37`) | +85.5 | +89.2 | +92.5 | +146.0 | 0 KB | Pending |
| `Time (s)` against the defaults, with `free6` (`f463c54`) | −13.8 | −14.0 | −15.5 | −38.5 | 0 KB | Pending |
| `Time (s)` against the defaults, with `dots7` (`f463c54`) | +37.2 | +39.0 | +50.8 | +77.0 | 0 KB | Pending |

The last three rows are from increment 14's sessions (7.27) [measured]: 30 Ragers forced visible with the named load, Path R's own update and draw (`r_us`) with the feature on less the same with it off, not Healthbars on minus off. PF-07 allows `Time (s)` 2 µs a frame: the `free6` row passes and the `dots7` row fails, an overrun the maintainer accepted on 2026-12-22 (7.27).

### 7.6 UIThrottle on, and client cost

UIThrottle at 30 Hz marker logic and 60 Hz positions, in the acceptance scene; client cost from a passive capture in a private Mission Board mission.

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame (offline) |
|---|---|---|---|---|---|---|
| 26.10.24, UIThrottle on | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, UIThrottle on | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, UIThrottle on | Pending | Pending | Pending | Pending | Pending | Pending |
| 26.10.24, client | Pending | Pending | Pending | Pending | Pending | Pending |
| #352, client | Pending | Pending | Pending | Pending | Pending | Pending |
| Final, client | Pending | Pending | Pending | Pending | Pending | Pending |

### 7.7 Memory and GC

These columns are not per-frame CPU times. GC from the all-features scene; retention from spawn and kill cycles with two full collections; the size of `_widgets_by_name` and the heap at the end of a mission.

| Build | GC ms/frame, median | GC ms/frame, P99 | Retained KB per spawned enemy | `_widgets_by_name` entries at mission end | Lua heap at mission end |
|---|---|---|---|---|---|
| 26.10.24 | Pending | Pending | Pending | Pending | Pending |
| #352 | Pending | Pending | Pending | Pending | Pending |
| Final | Pending | Pending | Pending | Pending | Pending |

Checkpoint A, not yet the scenes of this table [measured]: in the healthbar-only acceptance scene the GC ran about 0.50 ms per frame (`Profiler.lua_stats`) with and without Healthbars, on both builds. On #352, after the bench runs in the Psykhanium, the world-marker element's `_widgets_by_name` held 1,188 widgets: 93 live, 1,071 left by removed Healthbars markers (30 or more passes each) and 24 left by other markers; `collectgarbage("count")` was about 245 MB without a full collection. #352 doesn't change widget registration, so 26.10.24 behaves the same [source].

### 7.8 Offline bench, first run (heavy fight)

PR #360's bench, heavy fight (30 elites and specials, 120 horde enemies), 3,600 measured frames, median of three runs on one PC [measured, offline]. Lua time only: the engine's own cost of the calls in the last column is not in the µs. The branch head was run with one stand-in added to the bench, `is_server()` on its fake game session, which increment 5 calls.

| Config | 26.10.24 µs | #352 µs | Branch head µs | Engine calls/frame (26.10.24 / #352 / head) |
|---|---:|---:|---:|---|
| `bars` | 626 | 257 | 256 | 2,419 / 1,097 / 1,007 |
| `debuffs` | 736 | 378 | 360 | 2,532 / 1,371 / 1,281 |
| `full` | 890 | 399 | 404 | 2,793 / 1,347 / 1,257 |

- The branch adds no Lua time to #352 and makes about 90 engine calls fewer per frame, the health reads of increment 4's follow-up [measured, offline].
- Draw-call recordings of 1,500 frames, #352 against the branch head: `debuffs` identical (194,628 calls); `full` and `full_alt` differ only in number texts, the kill numbers and DPS reports increment 4 corrects (the bench's enemies have more health than their breed's base value), and `full_alt` shows 698 kill numbers more that #352 dropped [measured, offline].

### 7.9 Offline bench per commit (extreme fight, 80, bars only)

The last column records whether the draw-call recording is byte-identical to the parent commit's.

| Commit | Median µs | Mean µs | P95 µs | P99 µs | Allocations/frame | Engine calls/frame | Recorder vs parent |
|---|---|---|---|---|---|---|---|
| 26.10.24 | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| #352 | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 2 #252 package ownership | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 3 Lifecycle | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 4 Health and DPS correctness | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 5 Settings and hook policy | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 6 Status engine and layout | 790 | 903 | 1,700 | 2,842 | Pending | 2,871 | Byte-identical in every commit of increment 6 for `bars` (heavy fight, 600 frames); with indicators (`debuffs`, `full`, `full_alt`) byte-identical through 6e, and from 6f on only at `schedule=legacy`, the default schedule moving indicator updates by design (7.11) |
| 7 1.14 status corrections | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 8 Boss bars | Pending | Pending | Pending | Pending | Pending | Pending | Byte-identical to the parent's in every config for every commit but `f416cd6`, 8e (`c85e96e`) and 8g (the commit after `dd20a4c`), from `b35f689` on also with six bosses (`boss=6`, heavy fight, 600 frames). `f416cd6` is byte-identical without bosses; with `boss=6` it adds bars 3-6's indicators, and a boss that moves up from bar 3 keeps its 0.1 s poll phase, by design (modernization plan, "Increment 8 status"). 8e and 8g move boss bar indicators, by design: 8e the top bars' into the row above the name (without bosses byte-identical), 8g bars 3-6's into two rows (`boss=2` byte-identical; with `boss=6` the same draw calls once positions are stripped; 1,500 frames, `debuffs` and `full`) (7.13). 8h (the commit after `a8697e3`): 19 of 19 byte-identical to `8957019`'s, as the bench gives no grudge marks (7.13) |
| 9 Renderer, step 1 (R1) | Pending | Pending | Pending | Pending | Pending | Pending | Byte-identical with the flag at its default (world markers) for every R1 commit, on the heavy fight (600 frames: `bars`, `debuffs`, `full`, `full_alt`) |
| 10 Renderer, step 2 (R2) | Pending | Pending | Pending | Pending | Pending | Pending | Byte-identical with the flag at its default (world markers) for every R2 commit, on the heavy fight (600 frames: `bars`, `debuffs`, `full`, `full_alt`); Path R's `bars` too, and its `full` changes by design from `23a6be6` on (its texts; modernization plan, "R2 status") |
| 11 Renderer, step 3 (R3) | Pending | Pending | Pending | Pending | Pending | Pending | Byte-identical with the flag at its default (world markers) for every R3 commit, on the heavy fight (600 frames: `bars`, `debuffs`, `full`, `full_alt`, `text`, `text_alt`, and `status` and `status_alt` from `97dae84` on, whose tags changed the bench's fight; `debuffs`, `full`, `status` and `status_alt` also at `schedule=legacy`); Path R's `bars`, `text` and `text_alt` too, and its `debuffs`, `full` and `full_alt` change by design at `cb9d32a` (indicators keep records visible) and `15e7785` (the grid) only, its `status` and `status_alt` also at `97dae84`, whose tags changed the fight for both renderers (modernization plan, "R3 status"). D2's short path (the commit after `11d477f`): every recording of both renderers byte-identical to `1d94c6a`'s, the legacy schedule and the client runs included (7.18) |
| 12 Renderer, step 4 | Pending | Pending | Pending | Pending | Pending | Pending | Pending |
| 13 Sanctification | Pending | Pending | Pending | Pending | Pending | Pending | Byte-identical to `720294c`'s at `90a70e5` (13-2) and `db47550` (13-3), the commits that change the mod: R4's gate set (7.22's 18 draw-call recordings, heavy fight, 600 frames, and `polls.lua`'s 4 files), every result line equal outside its timing fields; the bench's fights carry no `holy`, and no bench boss row shrinks (7.24). `4ff2c9e` and `b1048ed` change only tests |
| 14 Timers | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `db47550`'s at every commit up to `35ff3a1` that changes the mod or the bench, and to `53a69c4`'s at each of the four cost cuts and at `2befc76`. `1029327` added one recording by a client's rules, which `694b562` changed by design (the hot join's `?`). What these recordings do not reach is in 7.26 |
| 14b A client's times from the hits | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `4e425c3`'s at each of the five commits that change the mod. The recording by a client's rules changed once by design, at `c18138a`: 146 of its 1,417 Brittleness texts went from `?` to `~4` or `~5`. The fight has no hit that renews an effect, so it does not reach the rules (regression test UT-32) |
| 15 Width scale | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) at 100 % byte-identical to `397adb9`'s; at other widths `parity.lua --width` against the marker built that wide (UT-26) |
| 16 Readability | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `397adb9`'s with the setting off; it has no Sanctification, so the wreath's edge is `parity.lua --grid` and `--boss`'s to check, as are the setting's other two values (UT-26) |
| 17 Warning before effects end | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `397adb9`'s with the setting off (the bench's `warning=off`, as it is on by default) |
| 18 Overlapping healthbars | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `397adb9`'s with the old order (the bench's `order=spawn`, with `warning=off`) |
| 18b Sizes, colours and a limit for the texts | Pending | Pending | Pending | Pending | Pending | Pending | R4's gate set (7.22) byte-identical to `397adb9`'s at the default settings (`order=spawn`, `warning=off`) |

#### R1 against the world markers (heavy fight)

PR #360's bench at `3ef23e3`, the heavy fight (30 elites and specials, 120 horde enemies), each renderer on the same seeded fight, on one PC with game source 1.14.2 [measured, offline]. Path R runs through `renderer=r`. How the bench runs Path R's element, and the options below, are in `scripts/bench/healthbars/README.md`.

**What they draw.** `record.lua --compare` recordings of 2,100 frames (1,500 after 600 warm-up frames), compared by `compare.lua --bars-only`: within a frame the order of the calls and each bar's place in the layers do not count, numbers compare within 0.001, and a difference is classed as a LOS transition (only the alpha differs), size, position, colour, or presence (a call on one side only). `los=assume_clear` starts new bars in clear view with both renderers, which takes their different first line of sight out of the comparison.

| Configs | Lines, markers / R1 | Equal | LOS transitions | Size, position, colour | Only markers / only R1 | Frames differing |
|---|---|---:|---:|---|---|---:|
| `bars`, both in clear view | 55,079 / 55,073 | 55,073 | 0 | 0, 0, 0 | 6 / 0 | 2 |
| `hudscale`, `alpha`, `intensity`, `snap`, `renderpass`, `layer7`, each both in clear view | 55,079 / 55,073 | 55,073 | 0 | 0, 0, 0 | 6 / 0 | 2 |
| `bars`, both at their default line of sight | 55,040 / 54,896 | 54,824 | 39 | 0, 0, 0 | 177 / 33 | 65 |
| `bars`, markers at their default, R1 in clear view | 55,040 / 55,073 | 54,992 | 42 | 0, 0, 0 | 6 / 39 | 15 |
| `bars` with `peer=client`, both in clear view | 55,079 / 54,998 | 54,512 | 301 | 39, 11, 0 | 216 / 135 | 113 |
| `debuffs`, both in clear view | 65,135 / 55,073 | 52,808 | 2,238 | 0, 0, 0 | 10,089 / 27 | 1,530 |
| `full`, both in clear view | 45,549 / 39,982 | 22,922 | 5,539 | 0, 13, 0 | 17,075 / 11,508 | 1,957 |
| `full_alt`, both in clear view | 48,192 / 42,423 | 24,649 | 5,789 | 0, 13, 0 | 17,741 / 11,972 | 1,957 |

- **Every render config draws the same.** HUD scale, alpha, colour intensity, pixel snap, render pass and draw layer give R1 exactly the world markers' calls. The 6 calls only the markers make, in frames 1377 and 1378, are one enemy killed by one hit while its bar was not showing: the markers draw its dead bar for two frames, R1 draws nothing, a difference by design. The markers' recording also left out 36,361 calls 0 wide or high, which cannot draw a pixel; R1 makes none.
- **First line of sight.** At their defaults, a marker that never cast a ray fades in from its first ray, while an R1 bar stays hidden until its first result and then shows at once ("settle"; R1 also hides a bar that comes back after more than 1 s without a ray). So in the two rows at a default line of sight a bar appears a few frames earlier on one side or the other.
- **`peer=client`.** A killing blow's report names no unit, and so does one report in ten. R1 then finds the change by reading, up to 0.1 s later for a record and up to 0.2 s plus a frame for a candidate, where the markers read every frame.
- **`debuffs`, `full` and `full_alt` differ by design.** In R1 a debuff does not keep a bar visible (R3), and R1 draws no text (R2). In `full` and `full_alt` the two renderers also meet different walls, because they cast different rays.
- These numbers are the same as at the bench commit (`202a082`), except the row with both at their default line of sight: R1 drew 54,959 lines there before `4e59299`, which hides a returning bar until a fresh ray, and 54,896 from it on.
- The `full` and `full_alt` rows are R1's, with no texts on Path R's side; R2's are in the next part.

**What it costs.** `heavy bars 3600 time`, three runs each, µs per frame:

| Run | Median of each run | Mean |
|---|---|---|
| Empty HUD (`none`) | 4.6 / 4.6 / 4.5 | 5.2-5.4 |
| World markers | 248.6 / 251.6 / 252.4 | 263-267 |
| R1 | 47.9 / 48.9 / 50.1 | 52-55 |
| R1, `peer=client` | 48.4 / 49.2 / 48.5 | 53 |

- Net of the empty HUD, the medians of the three runs give the world markers 247.0 µs and R1 44.3 µs: 82 % less Lua time per frame.
- Per frame the world markers kept 30.0 markers alive and drew 12.2 (in view and in reach, also transparent ones); R1 kept 20.1 records and 9.9 candidates and drew 7.6 bars.

`heavy bars 3600 count`, engine calls (stand-ins) per frame:

| Run | Calls per frame | Bars on screen | Calls per bar on screen | Net of the empty HUD's 11 calls |
|---|---:|---:|---:|---:|
| Empty HUD | 11 | — | — | — |
| World markers | 1,006.6 | 7.60 | 132.5 | 131.0 |
| R1 | 177.8 | 7.58 | 23.4 | 22.0 |

- About 131 engine calls per bar on screen for the world markers against about 22 for R1. These are averages over the fight: they include bars that are damaged or animating, records projected but not drawn, and, for the markers, the `Vector3` field reads the stand-ins count. They are not the per-bar counts of section 6, which come from `HealthbarsDraw.lua`.
- R1's largest counts per frame: `Vector3()` 52.0, `Vector3.to_elements` 28.3, `Unit.world_position` 18.7, `Color()` 17.1, `Gui2.rect` 15.2, `Camera.inside_frustum` 11.2, `Gui2.bitmap` 7.6, `Camera.world_to_screen` 7.6, `GameSession.game_object_field` 4.3 (the markers: 30.0).
- Rays over the run: 8,159 for the world markers, 7,465 for R1.

#### R2 against the world markers (heavy fight)

PR #360's bench at `6d26b2d` (R2's last code commit), the heavy fight, game source 1.14.3 (the mirror at `f465567`), on one PC [measured, offline]. Since R2 `compare.lua` pairs text calls as well: by text, font, box, options without the colour and the pass's place in the bar's layers, with position, font size and colour within the tolerance (`scripts/bench/healthbars/README.md`, "Path R against an older tree", so named since R4). The `text` and `text_alt` configs are `full`'s and `full_alt`'s settings with every enemy's DoTs and debuffs off and without `full`'s walls, so that every bar and text can pair; that a text hides behind a wall with its bar is checked by `parity.lua --texts` and the twin (modernization plan, "R2 status").

**What they draw**, both in clear view (`los=assume_clear`), every call compared:

| Config, frames recorded | Lines, markers / Path R | Equal | Of them | LOS transitions | Position | Only markers / only Path R |
|---|---|---:|---|---:|---:|---|
| `text`, 1,200 (600 after 600 warm-up) | 57,971 / 57,971 | 57,971 | 13,251 damage numbers, 482 DPS reports, 11,025 armour labels (3,958 super armour) | 0 | 0 | 0 / 0 |
| `text_alt`, 1,200 | 60,429 / 60,429 | 60,429 | 14,505 damage numbers, 240 DPS reports, 11,507 enemy names | 0 | 0 | 0 / 0 |
| `text` with `peer=client reports=full`, 1,200 | 57,971 / 57,971 | 57,971 | as `text`, the labels all body armour, as a client's hit zone is never named | 0 | 0 | 0 / 0 |
| `full`, 2,100 (1,500 after 600 warm-up) | 137,537 / 70,142 | 40,614 | — | 9,482 | 23 | 87,418 / 20,023 |
| `full_alt`, 2,100 | 128,801 / 75,790 | 44,641 | — | 10,190 | 12 | 73,958 / 20,947 |

- **`text` and `text_alt` draw the same, call for call.** Before `280c620` the text configs had `full`'s walls, which block a different third of the bars for each renderer, as the two cast different rays: bars only, `text` gave 15,341 equal lines, 2,872 LOS transitions and 6,735 / 6,094 lines on one side only, and without the walls 33,213 equal and nothing else (`text_alt` 34,177).
- **`full` and `full_alt` differ by design:** Path R draws no DoT and debuff grid yet (R3), a debuff does not keep its bar or label visible, and the two renderers meet the config's walls with different rays, so texts on bars that one side hides do not pair either. Their bars alone (`--bars-only`) are within a few dozen lines of R1's rows above: `full` 22,956 equal, 5,500 LOS transitions, 12 position, 17,075 / 11,524 on one side only; `full_alt` 24,649, 5,786, 12, 17,739 / 11,976.

**What it costs.** `heavy text` and `heavy bars`, 3,600 frames, `time`, three interleaved runs each, µs per frame. Path R before R2 drew texts is `280c620`, run by its own bench:

| Run | `text`, mean of each run | `text`, median of each run | `bars`, mean of each run | `bars`, median of each run |
|---|---|---|---|---|
| World markers | 399.5 / 396.5 / 404.3 | 356.0 / 353.5 / 359.3 | 323.9 / 321.2 / 326.4 | 283.4 / 281.6 / 281.0 |
| Path R, `280c620` (no texts) | 59.6 / 59.3 / 62.6 | 48.3 / 46.5 / 50.8 | 57.6 / 56.0 / 56.7 | 45.3 / 44.9 / 44.8 |
| Path R, `6d26b2d` (R2) | 79.0 / 80.1 / 81.3 | 65.1 / 65.9 / 66.6 | 58.5 / 60.0 / 60.4 | 47.3 / 47.4 / 48.8 |

- **The texts:** in `text` Path R draws 18.2 texts per frame (`r_texts`, 1.0 of them DPS reports), as many as the world markers' 18.2 `Gui2.slug_text` calls. With them Path R's time grows by 20.5 µs per frame (the runs' means, by their medians: 59.6 → 80.1), about 1.1 µs per text, and the world markers' `text` costs 75.7 µs per frame more than their `bars`, about 4.2 µs per text. A Path R text thus takes about a quarter of a world-marker text's Lua in the bench, within D2's half. At `23a6be6`, with numbers only, Path R's `text` had grown by 10.7-11.5 µs for 10.4 texts per frame.
- **Everything off:** Path R's `bars` grows from 56.7 to 60.0 µs (the runs' means, by their medians). Five more interleaved pairs, both trees run by `280c620`'s bench, give 60.2 and 61.0 µs, with paired differences of +3.0, +0.5, +5.8, −1.9 and +3.7 µs: about 1-3 µs, at the edge of the runs' spread, with the same engine calls. The unit tests find no text field read per frame with every text off (modernization plan, "R2 status"), so what remains is the cost of R2's gates in the records pass and the draw, or noise [hypothesis]. In the game R-17's run with R2 off measured 231 µs against R-03's 232, within noise (7.16) [measured].

`heavy text 3600 count` and `heavy bars 3600 count`, engine calls (stand-ins) per frame:

| Run | `text` | `bars` | Bars on screen in `text` |
|---|---:|---:|---:|
| World markers | 1,154.3 | 1,006.6 | 7.58 |
| Path R, `280c620` | 174.6 | 174.9 | 7.57 |
| Path R, `6d26b2d` | 249.2 | 174.9 | 7.57 |

- Per text the world markers make about 8.1 engine calls (147.7 per frame more than in `bars`, among them 7.6 `Localize` calls a frame for their labels) and Path R about 4.1 (74.6 per frame: 18.2 `Gui2.slug_text`, 21.5 `Vector3()`, 14.5 `Color()`, and about 20 for the projections of records drawn for their texts alone, of dying records, whose head node is looked up in every frame, and of numbered candidates). Path R's `bars` makes exactly the calls it made before R2.
- Path R's counters in `text`, per frame: 52.1 damage numbers kept (drawn or frozen out of view), 2.36 numbered candidates, 0.24 of them advanced in view; rays over the run 7,792, against 7,465 without texts, as records drawn for their texts alone get rays too.

#### R3 against the world markers (heavy fight)

PR #360's bench at `4f62e79` (R3's last commit before this section), the heavy fight, game source 1.14.3 (the mirror at `f465567`), on one PC [measured, offline]. The `status` and `status_alt` configs are `full`'s and `full_alt`'s settings without walls, with tags: every 2 s an elite or special that was never hit gets Brittleness for 5 s, damage-free, so that an indicator alone keeps its bar and label visible and its end shows the fade, the bar again and the last fade (`scripts/bench/healthbars/README.md`). Since R3 `compare.lua` pairs the grid's icons and texts as well; the grid's draw against the game's world-marker element is `parity.lua --grid`'s (modernization plan, "R3 status").

**What they draw**, both in clear view (`los=assume_clear`), every call compared, 1,200 frames (600 after 600 warm-up):

| Config | Lines equal | Of them grid calls | Anything else |
|---|---:|---|---|
| `status` | 111,889 | 48,523 (25,661 icons, 22,862 texts) | none |
| `status_alt` | 104,617 | 37,003 (17,446 icons, 19,557 texts) | none |
| `debuffs` | 89,750 | 51,520 (27,682 icons, 23,838 texts) | none |
| `status`, `status_alt`, `debuffs` at `schedule=legacy` | 111,717 / 104,524 / 89,561 | 48,356 / 36,915 / 51,340 | none |
| `status` with `peer=client reports=full` | 112,080 | 48,523 | none |

- Every line pairs, the bars, labels and numbers that indicators keep visible included. Before Path R's indicators kept records visible (`97dae84`), `status` gave 52,717 lines equal, with 48,523 grid calls and 9,693 calls of bars, labels and numbers on the world markers' side alone; from `cb9d32a` on 63,366 equal and the 48,523 grid calls alone; from `15e7785` on every line pairs.
- `polls.lua` (the poll schedule of every tracked enemy before every frame) gives the same file for both renderers, byte for byte, in `status` (5,997 and 5,126 polls at the staggered and the legacy schedule) and in `debuffs` (5,997 and 5,128).

**What it costs.** `heavy status` and `heavy status_alt`, 3,600 frames, `time`, `los=assume_clear`, three interleaved runs each, µs per frame:

| Run | `status`, median of each run | `status`, mean | `status_alt`, median | `status_alt`, mean |
|---|---|---|---|---|
| World markers | 423.6 / 423.8 / 429.0 | 444.7 / 443.8 / 452.6 | 424.9 / 418.9 / 423.0 | 449.1 / 437.6 / 440.8 |
| Path R | 86.4 / 85.3 / 86.1 | 93.4 / 92.6 / 94.5 | 90.8 / 89.2 / 89.9 | 98.7 / 96.4 / 97.2 |

- Path R takes about 80 % less Lua time per frame than the world markers in both configs. Per frame it draws, in `status`, 8.4 records' slots with 18.2 icons and 16.2 texts of 26.8 characters, and 2.2 records visible through an indicator alone; in `status_alt` 9.3 records' slots, 12.6 icons and 14.3 texts of 15.0 characters. Both renderers poll 5.004 times per frame in `status` and 5.329 in `status_alt`.
- In another session, the medians of six runs each: Path R's `status` took 65.0 µs before its indicators kept records visible and 74.3 µs at `cb9d32a`, before the grid was drawn; its `bars` 44.0 and 44.2 µs, so R3 up to `cb9d32a` left the bars' cost as it was. The whole of R3, measured after its in-game session (`1d94c6a` against `cfeffd5`, the last commit before R3; 24 interleaved rounds of `heavy bars`, `text` and `text_alt`, 3,600 frames, `time`, `renderer=r`): `bars` 43.75 → 44.65 µs by the runs' median, +0.8-1.2 µs per frame (the 95 % intervals +0.5-1.6), with 1.2 % more bytecodes dispatched in the timed spans (10,966 → 11,103 a frame); the same rise in `text` and `text_alt`, so it comes per record and frame from R3's gates in `records_pass` and `Draw.draw`, not per text (7.17, R-17b) [measured, offline]. Its 136.5 more bytecodes a frame would cost about 6-9 ns each, where `d0bb171`'s figures imply about 1.2; why was not determined.

`heavy status 3600 count` and `heavy status_alt 3600 count`, `los=assume_clear`, engine calls (stand-ins) per frame:

| Run | `status` | `status_alt` | Bars on screen | `Gui2.bitmap` | `Gui2.slug_text` |
|---|---:|---:|---|---|---|
| World markers | 1,501.8 | 1,482.5 | 11.05 / 11.99 | 29.29 / 24.63 | 37.76 / 37.92 |
| Path R | 412.5 | 401.6 | 11.05 / 11.99 | 29.29 / 24.63 | 37.76 / 37.92 |

- Both draw the same end caps, status icons and texts per frame. Per slot pass the world markers add a `Vector2` and two `Gui.scale_vector3`, and they walk every slot pass of a drawn marker; Path R makes a `Vector3` and a `Color` per slot call and one `Vector3` per frame. Path R's `bars`, `text` and `text_alt` make the engine calls they made before R3 (210.8, 290.6 and 298.5 per frame over 600 frames).
- The count mode runs for the world markers in the status configs from `852506a` on: before, the bench's `Vector3Box` stand-in failed on the box the world-marker element makes without a value for every marker it adds.

### 7.10 Checkpoint B: R1 in the game

2026-12-11, R1 build (`761a85c`), deployed after a game restart, minimal load order (DMF, Healthbars, LuaExec), the Psykhanium as host, 2560×1440, 80 passive Ragers 10-20 m ahead, healthbar-only settings applied and restored by the harness. Every run is 16 blocks in ABBA order, 300 recorded frames each after 60 dropped ones; R drew all 80 bars in every frame of every forced-visible block. No Lua error in the console log after about 50 renderer switches between blocks [measured].

**The "Healthbars off" baseline changed.** Since increment 3, disabling Healthbars in the Psykhanium gives every enemy of a breed it draws the vanilla Psykhanium bar back. The harness spawns its Ragers outside the range's own loop, so with Healthbars off they now carry vanilla `damage_indicator` markers that cost about 1.8 ms and 22.5 KB per frame in the world-marker element [measured]. Healthbars-on minus Healthbars-off is therefore no longer the checkpoint A metric. R's cost below is its own work, the runtime's update and draw timed inclusive (`r_upd`, `r_drw`); the world-marker element costs the same about 165 µs in every R condition (its other markers), and UIHud's dispatch of the element is about 0.3 µs (section 6).

| Scene, 80 Ragers | R1 update | R1 draw | R1 total (median) | Mean | Notes |
|---|---|---|---|---|---|
| Idle: none damaged, nothing drawn | 10 | 1 | **11** | 11.2 | 80 candidates; the four blocks not following a forced-visible block |
| 80 records, updated, nothing drawn (`sleep`) | 131 | 0 | **131** | — | about 1.6 µs per record and frame |
| **80 bars forced visible (R1 gate, R-03)** | 147 | 163 | **310** | 323 | update p99 199, draw p99 288 |

| Same scene, all 80 bars visible, ABBA of the two renderers | Total µs per frame, both elements | Frame time |
|---|---|---|
| R1 | **488** (R 310 + world-marker element 165 + rest) | 6.92 ms |
| World markers (this branch) | **3,036** | 8.38 ms |

- **The gate is missed.** R1 costs 310 µs with 80 visible bars against the 250 µs target: 24 % over it, and 77 % over the model's 175 µs. It is 89 % below the world markers in the same scene and 95 % below 26.10.24's forced-visible cost at checkpoint A (5,936 µs).
- **Where the model went wrong.** Section 6 took the game's Lua to run at the offline speed. R1's update alone costs about 1.6 µs per record in the game against about 0.6 µs offline: interpreted Lua in the game runs at roughly a third of the offline speed for this code [measured], as the second review of the design warned. The engine calls were close: 163 µs of draw for 80 bars is about 2.0 µs per bar, of which about 1.4 µs are engine calls at the 7.1 costs.
- **Idle is cheap.** With 80 undamaged enemies R1 costs 11 µs, against 1,928 µs for #352's markers at checkpoint A; the 250 µs target of the acceptance scene (PF-04) is met with a wide margin, the 100 µs stretch too.
- **The plan's fallback does not apply as written.** The gate rule sends a miss to Path M, but the world markers cost about 2,870 µs in this scene once the shared world-marker element is taken off, and Path M's floor alone was 404 µs at checkpoint A, so Path M cannot reach 250 µs with visible bars either. The choice between optimizing R1 and accepting it is the maintainer's.
- **Levers** [expected, per frame at 80 records]: skip `HudHealthBarLogic:update` for a settled record whose health has not changed (exact, about 15-20 µs); test the screen rectangle in Lua after `world_to_screen` instead of `Camera.inside_frustum` (about 18 µs; the frustum's near and far planes play no part within 25 m [inferred]); find the rest of the 1.6 µs per record with a line profile offline at the game's ratio, because the game's sampling profiler shows every mod file as one anonymous chunk.

**After the optimizations (2026-12-12).** An offline line profile of the 80-bar scene (LuaJIT's sampling profiler, which names the mod's files there but not in the game) found two thirds of R1's own time in three places: the game's `HudHealthBarLogic` updated every frame for bars that did not change (15 %), the records pass (20 %) and the bar functions of the draw with their small helpers (a fifth). Four commits followed, each with the draw's parity (0 differences in 127,582 calls), the twin test against the real marker and byte-identical markers recordings:

- `c4e0deb`: a settled bar whose health did not change skips `HudHealthBarLogic:update`. Exact: such an update gives no fractions, and only a new value starts an animation (fuzzed offline against the game's class over 635,410 frames, 0 differences). `1b6b269` counts these updates in a test.
- `bc5daa8`: the in-view test uses the pixel of `Camera.world_to_screen`, which the bar needs anyway, within `RESOLUTION_LOOKUP`'s size, and the depth past `Camera.near_range`, instead of `Camera.inside_frustum` (0.23 µs a bar); the draw reads its per-frame constants from upvalues and draws the fill and end cap without helper calls. `8ea556e` adds the near-plane tests and the `frustum_check` knob, which asks the engine as well and counts disagreements by side.

Offline the heavy bench fight went from 48 to 40 µs for R1 and the 80-bar scene from 113 to about 78 µs [measured, offline].

The same scene in the game, deployed after a restart, R1 against the world markers in ABBA order, all 80 bars visible and drawn in every frame [measured]:

| | R1 update | R1 draw | R1 total, median | Mean | World markers, total with the element | Frame time |
|---|---|---|---|---|---|---|
| Checkpoint B build (`761a85c`) | 147 | 163 | 310 | 323 | 3,036 | 6.9 / 8.4 ms |
| After the optimizations (`8ea556e`) | **89** | **143** | **232** | **245** | 3,122 | 7.1 / 8.9 ms |

- **The R1 gate passes:** 232 µs against 250, 7 % under it; the mean, 245, is under it too. It is 92 % below the world markers in the same scene (3,122 − 165 µs for the shared element) and 96 % below 26.10.24's forced-visible cost at checkpoint A.
- **The update fell by 40 %** (the skipped logic updates and the leaner records pass), the draw by 12 % (`inside_frustum`, about 18 µs at 80 bars, and the calls). Update p99 141 µs, draw p99 288 µs.
- **The frustum test agrees with the engine [measured]:** with `frustum_check`, 346,560 checks over the 80-Rager grid and then 623,418 with a further row of 50 Ragers 8 m ahead reaching past both side edges (97-100 of 130 bars drawn, the count changing as heads at the edges moved), with 0 disagreements of either kind. Not yet covered: the top and bottom edges, aiming down sights with a zoom, upscaling below 100 %, and other resolutions and aspect ratios (R-02).

### 7.11 Increment 6: the status engine, offline

Healthbars at `ddf28d8` (before increment 6), at `de80901` (6e: the engine wired in, still on the legacy schedule) and at the end of increment 6 (`90bf9c7` with the last commit's `on_enter` change: the staggered schedule), PR #360's bench, the game source 1.14.2, on one PC [measured, offline]. Lua time only. In the game, interpreted Lua ran at about a third of the offline speed for R1's code (7.10), so these times are not game times.

**The whole frame**, in the heavy fight (30 elites and specials, 120 horde enemies) and, for `bars`, the extreme one (80); 3,600 frames, three runs per build, interleaved; µs per frame, each the median of the three runs' values:

| Config | Build | Median (each run) | Mean | P95 | P99 |
|---|---|---|---|---|---|
| `debuffs` | `ddf28d8` | 415.1 (417.6 / 414.1 / 415.1) | 477.9 | 906.7 | 1,417.6 |
| `debuffs` | 6e | 386.3 (396.1 / 384.1 / 386.3) | 439.0 | 835.2 | 1,339.7 |
| `debuffs` | increment 6 | 392.3 (392.3 / 405.6 / 388.2) | 444.0 | 851.4 | 1,361.3 |
| `full` | `ddf28d8` | 451.4 (458.1 / 451.4 / 448.7) | 509.1 | 969.0 | 1,480.6 |
| `full` | 6e | 416.0 (416.0 / 417.2 / 415.0) | 455.8 | 796.5 | 1,293.8 |
| `full` | increment 6 | 412.6 (412.6 / 420.8 / 411.0) | 454.0 | 832.8 | 1,299.6 |
| `bars`, extreme fight (80) | `ddf28d8` | 811.6 (811.6 / 839.4 / 810.2) | 925.5 | 1,702.7 | 2,841.8 |
| `bars`, extreme fight (80) | increment 6 | 790.4 (797.0 / 790.4 / 784.4) | 903.2 | 1,700.1 | 2,842.4 |

- Increment 6 takes 5.5 % off the median and 7.1 % off the mean in `debuffs`, 8.6 % and 10.8 % in `full`. Most of the frame is the world markers' own work, which increment 6 does not touch (7.9).
- From 6e to the end the staggered schedule polls 17 % more often (below) without a measurable cost here: `debuffs` +1.6 %, `full` −0.8 %, within the runs' spread of up to about 4 %.
- `bars` runs no status code (no indicator is on); its 2.6 % is within the spread too.
- **A second session** at `bfe4d7a`, three interleaved runs of 3,600 frames per build, on the same PC under another load (so its times don't compare with the table's), adds the extreme fight with indicators: 80 enemies, about 57 indicators shown and 13.3 polls per frame. `debuffs` goes from 1,093.4 to 1,004.0 µs median (−8.2 %) and from 1,183.3 to 1,078.0 µs mean (−8.9 %), P99 3,072 → 2,697 µs; `full` from 1,131.8 to 1,031.3 µs median (−8.9 %) and from 1,225.6 to 1,098.7 µs mean (−10.4 %), P99 2,994 → 2,496 µs. The heavy fight repeats the table's picture: `debuffs` 368.7 → 353.0 µs median (−4.3 %), `full` 390.2 → 369.4 µs (−5.3 %). Both builds show the same indicators (56.757 per frame in the extreme `debuffs` fight) [measured, offline].
- What is shown stays the same [measured, offline: count mode, 3,600 frames]. In `debuffs` the bars showing indicators and the indicators shown per frame go from 7.457 and 18.941 to 7.461 and 18.953, against 7.464 and 18.950 in the fight; engine calls per frame from 1,281.05 to 1,281.22 (`full`: 1,256.74 to 1,256.79), indicators drawn in a few other frames. With `schedule=legacy` all four numbers are ddf28d8's to the last digit.
- **Polls:** 4.28 per frame on the legacy schedule, 5.00 on the staggered one, +17 % (the engine's counters, `status_polls`); each poll reads 1.53 buffs on average (`status_buffs`).

**One marker's update** (`support/marker_driver.lua` of the unit tests with their fake buff extension, buffs that do not expire, the default settings, a Flak gunner; the best of three runs of 20,000 updates). With `dt = 0.1` every update polls; with `dt = 1/600` none does. Bytes are allocated per update, net of the 160 B per update the driver then allocated itself (it no longer does; a run after that change gives these bytes directly):

| Buffs on the enemy | Update with a poll, `ddf28d8` → increment 6 | Allocated | Update without a poll | Allocated |
|---|---|---|---|---|
| none | 2.70 → 1.50 µs | 0 → 0 B | 0.95 → 0.85 µs | 0 → 0 B |
| 3, 2 of them tracked | 12.15 → 2.40 µs | 1,200 → 0 B | 1.15 → 0.90 µs | 20 → 0 B |
| 5 tracked | 15.95 → 3.90 µs | 2,736 → 0 B | 1.20 → 0.95 µs | 45 → 0 B |
| 12, 11 tracked | 25.15 → 6.15 µs | 5,296 → 0 B | 1.35 → 0.95 µs | 87 → 0 B |

- The poll itself, net of the update without one, goes from 23.8 to 5.2 µs with 12 buffs and from 14.8 to 3.0 µs with 5. The old update also rebuilt the 16 slots after every poll; the new one writes them only when what they show changed, which with these steady buffs never happens after the first poll.
- A unit test holds the zeros (`tests/Healthbars/test_status.lua`): with the garbage collector stopped, 30 markers and 3 boss bars run through the marker file for 1,000 frames (12, 2 or no buffs per enemy, a Time (s) countdown, stack counts that change, Staggers that come and go; about 5,600 polls and 2,400 slot changes) and must not grow the Lua heap by a byte [measured, offline].
- A marker's status state is about 2.75 KB, made only once the marker has an indicator to look for [measured, offline]; since increment 14 about 3.2 KB (7.25), since increment 14b about 3.5 (7.28).
- 30 markers made in one frame poll at most 6 to a frame at 60 fps (5 on average), where the legacy schedule polls all 30 in one frame every 7th frame (`tests/Healthbars/test_status.lua`) [measured, offline].

**Draw calls.** The recorder (heavy fight, 600 frames) gave byte-identical recordings to ddf28d8's for `bars`, `debuffs`, `full` and `full_alt` in every commit up to 6e, and for `bars` in all nine commits of increment 6. From 6f the indicator configs differ only in when indicators appear and change (114,901, 103,863 and 95,617 lines against 114,706, 103,716 and 95,537); with `schedule=legacy` all four stay byte-identical to ddf28d8's. The forced-schedule parity check shows the content is the same for any schedule [measured, offline].

**In the game:** 7.12.

### 7.12 Checkpoint C, first session: increments 6 and 7 in the game

2026-12-12, Healthbars `306816e` on the world markers (the default renderer), Darktide 1.14.2 (Steam build 27237733), minimal load order (DMF, Healthbars, LuaExec), the Psykhanium as host with its own enemy loop stopped, a fixed camera; 30 unkillable, passive Scab Ragers 7-20 m ahead, spawned from `dt-cli exec`. Every block is 300 recorded frames after 60 dropped ones, with Healthbars on. Since increment 3, turning Healthbars off gives these enemies vanilla bars (7.10), so the numbers are whole costs of the timed elements, vanilla's share included, not Healthbars on minus off. Every optional hook was registered before the harness's timing wrappers went in, so that turning a feature on between blocks never wrapped a timing wrapper. Median is the harness's median of the blocks' medians; Mean the mean of the block means; polls and buffs read per frame the mean of the blocks' values; the other columns the median of the blocks' values. Allocations, the median per frame of the Lua memory allocated inside the timed calls, were 0 KB in every block of the session. The status engine reads a buff's fields directly and calls the buff's getter methods only when a field is missing; `fallbacks` counts those calls, and it stayed 0 in every block and in the 49,299 polls before the runs [measured].

**Each feature alone, idle (PF-07).** No effects, nobody hit, no bar visible; 4 blocks per configuration, in this order, about 3 minutes in all:

| Configuration | Median µs | Mean µs | P95 µs | P99 µs | Update µs | Draw µs | Polls per frame |
|---|---|---|---|---|---|---|---|
| Healthbars only, first | 858 | 862 | 1,010 | 1,104 | 306 | 540 | 0 |
| Damage numbers | 883 | 900 | 1,052 | 1,244 | 326 | 544 | 0 |
| DPS report | 856 | 853 | 972 | 1,048 | 292 | 546 | 0 |
| Info label (armour type) | 857 | 860 | 986 | 1,086 | 296 | 540 | 0 |
| DoT indicators | 853 | 856 | 978 | 1,114 | 296 | 541 | 1.86 |
| Debuff indicators | 876 | 884 | 1,018 | 1,190 | 329 | 548 | 1.89 |
| Debuff indicators and Stagger | 877 | 880 | 1,026 | 1,148 | 322 | 542 | 1.88 |
| Healthbars only, last | 886 | 904 | 1,083 | 1,256 | 328 | 547 | 0 |

- No feature costs anything measurable while idle: every configuration lies between 853 and 886 µs, a 33 µs spread, about as wide as the 28 µs by which the two healthbar-only runs differ [measured]; that difference is taken to be the session's drift [hypothesis]. What a feature draws on a visible bar, and what damage numbers and the DPS report do on a hit, are not in these numbers.
- With DoT or debuff indicators off, no marker polls. With either on, each marker polls every 0.1 s even without buffs, 1.86 polls per frame at 161 fps, at no measurable cost [measured].

**Many effects (PF-10).** The same 30 Ragers with 12 effects each (Bleed, Chordclaw Bleed, Burn, Warpfire, Toxin, Phosphor Burn; Brittleness, Soften Them Up, Skullcrusher, Thunderstrike, Empyric Shock, Melee damage taken), added again every 2 s from `dt-cli exec`, every indicator in a number mode; 4 or 8 blocks per scene:

| Scene | Median µs | Mean µs | P95 µs | P99 µs | Update µs: median, P95, P99, max | Draw µs | Polls per frame | Buffs read per frame |
|---|---|---|---|---|---|---|---|---|
| Effects present, DoT and debuff indicators off | 1,365 | 1,378 | 1,559 | 1,730 | 304, 392, 444, 486 | 1,048 | 0 | 0 |
| Indicators on, staggered schedule | 3,601 | 3,584 | 3,867 | 4,102 | 371, 458, 509, 570 | 3,189 | 2.72 | 31.9 |
| Indicators on, legacy schedule, after a reload | 3,061 | 3,099 | 3,500 | 3,817 | 309, 696, 971, 1,152 | 2,734 | 2.55 | 30.0 |
| Indicators on, staggered schedule, after a second reload | 3,172 | 3,201 | 3,478 | 3,914 | 372, 477, 536, 666 | 2,801 | 2.72 | 32.0 |

- **The cost of many indicators is drawing them.** 30 healthbars with 12 indicators each, 360 icons with their numbers, add about 2,140 µs of draw per frame through the world markers (3,189 against 1,048 µs); the polls behind them, 2.7 per frame reading 32 buffs, add about 70 µs of update [measured]. R3 draws the status grid in Path R's element instead (modernization plan).
- **The staggered schedule removes the spikes.** The last two rows are the A/B: the same scene, one reload to `status_schedule = "legacy"` before the first and one back before the second. On the legacy schedule all 30 markers poll in the same frame every 0.1 s: the update's median is 309 µs, but its P95 696, P99 971 and maximum 1,152 µs. On the staggered schedule: 372, 477, 536 and 666 µs, so P99 45 % and the maximum 42 % lower, for 63 µs more in the median frame and 25 µs more in the mean (376 against 351 µs) [measured]. The staggered schedule polls 6.7 % more per frame (2.72 against 2.55) and 4.3 % more per second (300 against 288 polls per second, at 110 and 113 fps); offline at 60 fps it was 17 % (7.11) [measured].
- The two staggered rows differ by about 390 µs of draw (430 µs in the median frame): in the first, the Ragers were still losing health; by the A/B they were down to their last hit point, and their bars no longer changed [hypothesis: the bars' own drawing while health changes].
- **Allocations:** 0 KB per frame, the median, in every PF-10 block. The mean is 0.006 KB with and without polls, the same as in PF-07's blocks without a single poll; three PF-10 blocks, one of them with the indicators off, reach 0.013 KB through a single frame of about 2 KB [measured]. So the polls allocate nothing measurable; the unit test that holds them at zero is in 7.11.
- While PF-10's load ran, the game logged "Reached Out of proc event tables, ignoring proc!" at least four times and "Out of proc event tables, ignoring proc!" several hundred times [runtime]. A buff extension logs the first once when it runs out of its per-frame proc-event tables and the second for every proc after that (`scripts/extension_systems/buff/buff_extension_base.lua:1012-1024`) [source]. The 360 buffs added every 2 s are the likely cause; Healthbars only reads buffs [inferred].

**Boss bars (PF-17, MEM-06).** Plague Ogryns with the 12 effects each, in boss encounters started the way the harness's `show_boss_bars` starts them (regression tests, "Boss-bar setup"), the 30 Ragers idle in the scene; the boss HUD element's update and draw (`boss`), 4 blocks each:

| Boss encounters | Median µs | Mean µs | P99 µs |
|---|---|---|---|
| none | 3 | 3 | 5 |
| 1 | 184 | 188 | 250 |
| 2 | 330 | 333 | 420 |
| 6 | 516 | 520 | 640 |
| 6, a second run | 528 | 532 | 662 |
| 6, **Show DoT/debuff markers on vanilla boss health bars** off | 336 | 343 | 435 |

- With 6 bosses Healthbars' indicators cost about 180-190 µs of the element's 516-528 µs [measured]. They are still packed and written every frame (3.8) [source], which increment 8 makes change-driven. Only the first two bars carry Healthbars' indicators [runtime], the 1.14 gap that increment 8 closes. The shares with 1 and 2 bosses were not split from vanilla's.
- MEM-06: with the six encounters ended one at a time, 1 s apart, through `event_boss_encounter_end`, the 6 boss targets and 2 indicator states held in weak tables were all collected by 5.6 s after the last end (still 6 and 2 at 1.5 s; the counts were read in the session, not kept), without a forced collection [runtime]. No boss was killed; kills are still to run.

### 7.13 Increment 8: the boss bars, offline

PR #360's bench with the game's own boss health element (`boss=6`: six Plague Ogryns with boss bars, hit with the fight's debuffs, the first ending and a new one starting every 6 s; `scripts/bench/healthbars/README.md`, "Boss bars"), the heavy fight with indicators (`heavy debuffs 3600 time boss=6`), the game source 1.14.2, LuaJIT with the JIT off, on one PC [measured, offline]. Lua time only: interpreted Lua ran at about a third of this speed in the game (7.10), the engine's own draw time is not in these numbers, and the bench calls Healthbars' hook without DMF's dispatch. Update and draw are the boss element's (`boss_update_us`, Healthbars' hook included, and `boss_draw_us`), the mean µs per measured frame; writes are the boss bar indicator widgets written per frame (`boss_writes`). Each value is the median of three runs, interleaved with the other build's.

**The write rule** (`14b12ac`, which still wrote every shown bar in every frame as `306816e` did, against `a01ea4e`):

| Build | Update µs | Draw µs | Writes per frame |
|---|---|---|---|
| `14b12ac` | 27.8 | 124.6 | 1.41 |
| `a01ea4e` | 23.3 | 123.5 | 0.019 |
| No mod (`none`; three runs after the pairs) | 19.5 | 96.1 | — |

- The update loses 4.5 µs per frame (16 %); Healthbars' share of it, net of `none`, goes from about 8.4 to about 3.9 µs. The writes drop about 74-fold. `14b12ac` has no write counter; its 1.41 come from an untimed run of a copy that counts the writes.
- The draw does not change, as designed: the same passes draw.
- Two later sessions, a review's and one for this report with `none`, `14b12ac`, `a01ea4e`, `7c0f72c` and `c02174c` interleaved, repeat it: in the latter the update goes from 27.9 to 23.3 µs, Healthbars' share from 8.3 to 3.7 µs, with the same write counts [measured, offline].
- `boss_force_writes`, PF-17's A/B in the game, overstates the cost before the write rule. With the same forcing added to a scratch copy of the bench, `a01ea4e` took 28.5 µs (every shown widget written in every frame, 1.41 writes per frame) against `14b12ac`'s 27.4 in the same session, about 1 µs more, because each forced write also records the state's shown baseline and the stamps [measured, offline]. In the game it is an upper bound of the cost before increment 8 [inferred].

**Bars 3-6** (`7c0f72c` against `f416cd6`; the indicators counted in `record.lua --compare` recordings of the same 3,600 frames):

| Build | Update µs | Draw µs | Writes per frame | Polls per frame | Indicators drawn per frame, icons / texts |
|---|---|---|---|---|---|
| `7c0f72c`: indicators on bars 1-2 only | 23.1 | 126.8 | 0.019 | 5.339 | 3.22 / 3.01 |
| `f416cd6`: bars 3-6 too | 26.7 | 178.2 | 0.058 | 6.007 | 9.84 / 8.81 |

- The update grows by about 3.5 µs (3.1 µs in this report's five-build session): four more bars on its path, their polls (0.67 more per frame: four bars polling every 0.1 s at 60 fps; the count includes the fight's markers) and their writes.
- The draw grows by 51 µs in that session, and in three later ones by 42 µs (a review's: 112.7 → 154.7 µs), 42 µs (this report's five-build session, with `c02174c`, whose mod code differs from `f416cd6` only in the order of two checks in the creation path (`d439ed4`): 123.5 → 165.8 µs) and 50 µs (this report's second session, below: 124.1 → 173.8 µs) [measured, offline].
- It has two parts. A scratch variant of `f416cd6` that makes the on-demand widgets but keeps them hidden drew 134.4 µs in the review's session and 143.3 µs in this report's second session, against 112.7 and 124.1 µs without them: about 5 µs per frame for each on-demand widget, whether it shows anything or not, as vanilla draws every widget of a drawn bar and walks all its passes; the rest, 20-31 µs, is about 3-4.6 µs per shown indicator (6.6 icons and 5.8 texts more per frame) [measured, offline]. The fixed part stays while the setting is off once the widgets exist. Until 8g bars 3-6 used only the row nearest the bar, so with up to 8 indicators 16 of each widget's 32 passes never drew. A definition with only those 16 would have lowered the fixed part, but since 8f a row of more than 8 starts before slot 9 (up to slots 2-16), and since 8g bars 3-6 use the two rows, slots 1-16, so every slot is needed (not built).
- The fight applies at most 6 effect types, so bars 3-6 show fewer than the 8 a row of theirs holds at full size here (`scripts/bench/healthbars/bench.lua:467-474`) [source].

**Parking hidden widgets** (after checkpoint C's second session, against `fb93d9b`). A boss bar's indicator widget that shows nothing is taken out of its bar's widget group and put back when it shows something (modernization plan, "Increment 8 status"). `heavy <config> 3600 time boss=6`, three runs each, interleaved; medians [measured, offline]:

| Config | Draw µs, `fb93d9b` → parked | Update µs, `fb93d9b` → parked | Writes per frame |
|---|---|---|---|
| `bars` | 157.0 → 146.3 | 25.1 → 25.8 | 0.058, both |
| `debuffs` | 158.6 → 149.8 | 25.4 → 26.1 | 0.058, both |
| `debuffs`, **Show DoT/debuff markers on vanilla boss health bars** off (a scratch copy of the bench sets it after the config) | 99.6 → 94.3 | 21.8 → 22.1 | 0, both |

- The draw falls by 9-11 µs with the indicators on, where a new boss's bar shows nothing until its first effect, and by 5 µs with them off. With them off from the start no on-demand widget is made, so only the two built-in widgets of bars 1-2 are parked: about 2.5 µs each here [measured, offline]. The game measured about 17 µs per hidden widget (7.14); the engine calls a hidden widget's draw still makes cost more there than the bench's stand-ins [hypothesis].
- The update gains 0.3-0.8 µs: a field read and a comparison per bar and frame [inferred].
- The draw-call recordings (`heavy`, 600 frames, `bars`, `debuffs`, `full` and `full_alt`, without bosses and with `boss=6`) are byte-identical to `fb93d9b`'s: a parked widget drew nothing before either [measured, offline].

**The top bars' adaptive layout** (8e, against `a84dd64`). A top bar keeps its two rows while they end left of the boss name and otherwise moves its indicators into one row above the name (modernization plan, "Increment 8 status"). `heavy debuffs 3600 time boss=6`, three runs each, interleaved; medians [measured, offline]:

| Build | Update µs | Draw µs | Writes per frame |
|---|---|---|---|
| `a84dd64` | 26.7 | 157.9 | 0.058 |
| 8e | 27.7 | 162.4 | 0.058 |

- The update gains about 1.0 µs, 1.6 µs over nine runs (26.9 → 28.5), more than the 0.5 µs or less the design expected. A scratch variant without the name rule's call took 27.6 µs in a batch where `a84dd64` took 27.4 and 8e 28.7, so about 1.1 µs is that call path on the two top bars [measured, offline]. In a tight loop a steady `boss_name_left` call takes 0.059 µs; that the scene costs more per call because its target and widget tables are not in the CPU cache is not proven [hypothesis].
- The draw's medians differ by 4.5 µs (2.9 µs over nine runs), inside the runs' spread of 156-168 µs; the recordings below show the same passes and draw calls [measured, offline].
- Engine calls (count mode): 1,756.517 → 1,756.529 per frame, one name measurement per new boss [measured, offline].
- The bench's boss name is 495 px wide (its stand-in text extents give half the font size per byte, and the drawn name has 45 bytes), so on the two top bars every indicator goes above the name; on the single bar (`boss=1`) the two rows stay up to 2 icons per row [source].
- The draw-call recordings (`heavy`, 600 frames, `bars`, `debuffs`, `full` and `full_alt`): without bosses byte-identical to `a84dd64`'s; with `boss=6` 930 of the 1,200 frames differ in every config, frames 1-270 identical, each changed line exactly the predicted move into the row above the name and every other draw the same; with `boss=1` 450 frames differ, frames 1-360 identical, a bar moving exactly when its longer row holds 3 or more icons [measured, offline].
- In the game the extra update should be a few µs per frame at most, as its Lua ran at about a third of the bench's speed (7.10), against 745 µs for the boss element at six bosses (7.14) [expected].

**Nothing left out** (8f, against `c85e96e`, 8e). A boss row that holds more indicators than fit its bar shrinks instead of leaving any out (modernization plan, "Increment 8 status"). `heavy debuffs 3600 time boss=6`, three runs each, interleaved; medians, with the three runs' range [measured, offline]:

| Build | Update µs | Draw µs | Writes per frame |
|---|---|---|---|
| `c85e96e` (8e) | 28.2 (27.6-28.2) | 159.9 (159.1-166.0) | 0.058 |
| 8f | 28.1 (28.1-28.7) | 161.8 (161.1-167.1) | 0.058; `boss_shrinks` 0 |

- The ranges overlap, for the update and for the draw, and the writes are equal, as the write rule is the same [measured, offline]. The bench's bosses carry at most 6 effect types, so no row shrinks there (`boss_shrinks` 0): the A/B measures what every write now does more (the box sizes, the debuff count), not a shrunk row [source].
- The draw-call recordings (`heavy`, 600 frames, `bars`, `debuffs`, `full` and `full_alt`, at `boss=0`, `1` and `6`): 12 of 12 byte-identical to `c85e96e`'s, with `boss_writes` equal and `boss_shrinks` 0 in every cell with bosses; Path R's parity 0 differences over 1,152 frames; with `schedule=legacy`, `debuffs`, `full` and `full_alt` without bosses byte-identical to `ddf28d8`'s [measured, offline].
- `luajit -bl`: `Layout.apply_boss` 191 instructions, `pack_boss` 95, `boss_name_mode` 27, `boss_row_scale` 10 and `place_boss_slots` 90, with no `TNEW`, `TDUP`, `FNEW` or `CAT` in them, nor in `write_text_style` and `clear_boss_slots` [measured, offline].
- A shrunk write costs a division and a multiplication per slot and per placed font more than one that fits; at the writes the game measured at six bosses (0.06-0.08 per frame, 7.14) that is far below what a frame time can show [expected].
- The draw grows where a row used to be full: each indicator that was left out is now drawn. In PF-17's scene (six bosses with 12 effects each, 7.14) bars 3-6 drew 8 indicators each at `017dbe2`, and 8e's row above a double bar's name holds 10; with 8f every bar draws all 11 or 12 (PF-17's effects come and go): 14 to 20 indicators more than 8e at six bosses, about 85-130 µs of draw at the 6.1-6.4 µs per indicator measured there. Against `017dbe2`, whose bars 1-2 drew all of theirs in two rows, the growth is the 12 to 16 more on bars 3-6, about 75-100 µs on top of PF-17's 745 µs [expected]. It is paid only while a row holds more than 8e placed: more than 8 on bars 3-6 or on Recolor Boss Health Bars' lower lines (where the 9th and 10th now fit at full size), and more than 10 above a double bar's name.

**Two rows on bars 3-6** (8g, the commit after `dd20a4c`, against `dd20a4c`). Bars 3-6 get back the two rows of 26.10.24 above the bar, 8 to a row at full size, and keep one row by the bar while the top bar above shows grudge marks, or on another node than vanilla's centre anchor (3.8; modernization plan, "Increment 8 status"). `heavy debuffs 3600 time boss=6`, three runs each, in pairs; the update per pair, as the medians would compare different levels of the bench [measured, offline]:

| Pair | Update µs, `dd20a4c` → 8g |
|---|---|
| 1 | 26.6 → 27.0 |
| 2 | 27.2 → 42.4 |
| 3 | 42.5 → 42.5 |

- No measurable change. The first and third pairs differ by 0.4 µs and by nothing; the second straddles a shift to about 42 µs that the third pair shows in both builds, so that shift is the bench's, not 8g's [inferred]. The writes are 0.058 per frame in both builds [measured, offline].
- What a frame does more is a few table reads per bar and one Lua call on bars 3-6 (3.8) [source]; `boss_marks_above` builds no table, closure or string (the load test's opcode check, `tests/Healthbars/test_load.lua`) [measured, offline].
- The draw-call recordings (`heavy`, 1,500 frames, `debuffs` and `full`, against `dd20a4c`'s mod files): with `boss=2` byte-identical; with `boss=6` they differ, by design. With positions stripped the draw calls are the same (equal as multisets), and the only positions that changed are those of bars 3-6's rows: one row at y 138.5 before, two rows at 109.5 and 138.5 after [measured, offline].
- So 8g draws the same indicators as 8f, only bars 3-6's in other places, and 8f's draw estimate above and the cost model below stand. Where 8f shrank a single row of more than 8 on bars 3-6, 8g draws two rows of up to 8 at full size: the same passes with larger boxes and font sizes [inferred].

**Bars 3 and 4 below grudge marks** (8h, the commit after `a8697e3`, against `8957019`). Bars 3-6 keep their two rows under a top bar's grudge marks, and bars 3 and 4 move down below the marks with their whole group (3.8; modernization plan, "Increment 8 status"). The offline bench gives no boss grudge marks, so nothing moves there: these runs measure the frame without marks, the usual case [source]. `heavy debuffs 3600 time boss=6`, three runs each, in interleaved pairs [measured, offline]:

| Pair | Update µs, `8957019` → 8h |
|---|---|
| 1 | 26.99 → 27.25 |
| 2 | 28.19 → 28.29 |
| 3 | 27.33 → 27.04 |

- No measurable change: the pairs differ by +0.26, +0.10 and −0.29 µs. The writes are 0.058 per frame in all runs [measured, offline].
- Without marks a frame makes three table reads each for bars 3 and 4: the top bar's target, its count of marks, and the group's recorded push (3.8). With marks, which the bench does not give, it adds a call and about ten reads for the gates, two calls (`moved_boss_y`) that read the bar's and the Toughness bar's records, then per widget of the moved group (about 3-5, the parked indicator widget included) a call and four to six table reads; `boss_push_of`, `boss_push_y` and the group's recorded push in `boss_pushed_groups` are written only when the push changes [source]. `push_boss_group` and `push_boss_widget` build no table, closure or string (the load test's opcode check, `tests/Healthbars/test_load.lua`), and the allocation test, with bar 3 or 4 moving in its measured window, counts 0 bytes [measured, offline].
- The draw-call recordings (`heavy`, 600 frames, `bars`, `debuffs`, `full` and `full_alt` at `boss=0`, `1`, `2` and `6`, and `schedule=legacy` for `debuffs`, `full` and `full_alt`): 19 of 19 byte-identical to `8957019`'s; Path R's parity 0 differences [measured, offline].
- A moved bar draws the same passes in another place, so the draw and the cost model below stand [inferred].

**Allocation.** Healthbars' update handler, called directly with six bosses on static and on-demand bars, allocates nothing over 1,000 frames (bosses moving between bars through removals and re-inserts, stacks, Time (s), the setting, the full-debug flag) after a warm-up that runs the whole schedule once, with the garbage collector stopped (`tests/Healthbars/test_boss.lua`) [measured, offline]. DMF's dispatch around it is not in that test; the game measures it (`boss_kb`, PF-17). Since 8f two of the bosses carry 12 indicators, so rows shrink in the measured window (209 writes, 29 of them shrunk; since 8g 209 writes, 6 of them shrunk [measured, offline], as bars 3-6 hold 12 in their two rows at full size and only the top bars' rows above the name still shrink [inferred]), and the layout's writers allocate nothing over 800 shrunk writes (`tests/Healthbars/test_layout.lua`) [measured, offline].

**A cost model for the game**, for PF-17:
- At `306816e` (7.12) a drawn indicator cost about 5.9 µs of draw (PF-10: about 2,140 µs for 360 indicators), and at six bosses with 12 effects each the 24 indicators of bars 1-2 cost about 180 µs (PF-17: 516 against 336 µs with the setting off), so about 1.5 µs per indicator went to the update and the writes [inferred from measured numbers].
- The write rule removes most of that share in frames without a change: up to about 35 µs at six bosses [expected]. PF-17's blocks are not quiet (the effects are added again every 2 s, and a Time (s) text changes every second), so less of it shows there [expected].
- Bars 3-6 add their indicators' draw: at six bosses with 8 or more effects each 4 × 8 = 32 more indicators, their row's limit before 8f, about 190 µs at 5.9 µs each (since 8f every effect: 4 × 12 = 48 with 12, about 283 µs) [expected], plus the fixed part of the four on-demand widgets, which offline is about as large as the part per indicator at the bench's effect counts and is not measured in the game.
- Bars 3-6 also poll: four more bars every 0.1 s, about 0.4 more polls per frame at the 110 fps of PF-10, at about 25 µs each (PF-10: about 70 µs for 2.7 polls per frame, 7.12), so about 10 µs of update [expected]; offline their update added 3.1-3.5 µs, polls included (the table above) [measured, offline].
- At six bosses with 12 effects each the boss element then costs about 516 − 35 + 190 + 10 ≈ 680 µs before 8f and about 516 − 35 + 283 + 10 ≈ 775 µs since 8f, plus the widgets' fixed part [expected]. That growth is the feature's cost, paid with the setting on and three or more bosses, the fixed part also with the setting off once the widgets exist. With one or two bosses the element gets slightly cheaper [expected].
- PF-17's bounds in the regression tests follow from this model.

### 7.14 Checkpoint C, second session: increment 8 in the game

2026-12-13, Healthbars `017dbe2` (increment 8's mod code as `d439ed4`) on the world markers, Darktide 1.14.2, minimal load order (DMF, Healthbars, LuaExec), the Psykhanium as host with its own enemy loop stopped, a fixed camera. A scene like 7.12's PF-17: 30 passive Scab Ragers 8-14 m ahead (7-20 m there) and 6 unkillable, passive Plague Ogryns 20-25 m ahead, the Ogryns with PF-10's 12 effects added again every 2 s, in boss encounters started through the harness's stand-in (regression tests, "Boss-bar setup"). Blocks as in 7.12: 300 recorded frames after 60 dropped ones, 4 per run. `boss` is the boss element's update and draw, `boss_upd` and `boss_drw` the two timed apart (increment 8's harness), each the median of the blocks' medians; `boss_kb` the mean of the blocks' mean KB allocated inside the timed boss update per frame; writes the boss bar indicator widgets written per frame, per block. Frames took 6.4-7.2 ms (about 140-155 fps) [measured].

**Boss bars (PF-17).** The runs in this order: 6 bosses on, forced, forced, on, off, on, off; then 2, 1 and no bosses, each on and off. "On" and "off" are **Show DoT/debuff markers on vanilla boss health bars**; "forced" is `boss_force_writes` with the setting on (every shown widget written in every frame, an upper bound of the cost before increment 8, 7.13):

| Boss encounters | Setting | `boss` µs | `boss_upd` µs | `boss_drw` µs | Writes per frame | `boss_kb` KB |
|---|---|---|---|---|---|---|
| none | on | 3 | 3 | 0 | 0 | 0.16 |
| none | off | 3 | 3 | 0 | 0 | 0.16 |
| 1 | on | 155 | 31 | 121 | 0.01 | 0.16 |
| 1 | off | 88 | 30 | 57.5 | 0 | 0.16 |
| 2 | on | 280.5 | 50 | 228.5 | 0.02-0.027 | 0.16 |
| 2 | off | 152.5 | 48 | 103 | 0 | 0.16 |
| 6 | on, 3 runs | 752.5, 745, 745 | 124.5, 123, 122.5 | 622.5, 619, 618 | 0.06-0.08 | 0.16 |
| 6 | forced, 2 runs | 829, 827.5 | 220, 217.5 | 606.5, 605.5 | 6 | 0.16 |
| 6 | off, 2 runs | 398.5, 397 | 119, 118.5 | 276, 276.5 | 0 | 0.16 |

- **One and two bosses got cheaper**: 155 against 184 µs and 281 against 330 µs at `306816e` (7.12), 16 % and 15 % less [measured]. Bars 1-2 show what they showed before. Most of the difference is the writes they no longer make: the forced A/B below puts those at about 1.75 µs per shown indicator, about 21 µs with one boss and 42 with two; the rest is within the drift between sessions (28 µs between two equal runs in 7.12) [inferred from measured numbers].
- **The write rule** at six bosses: Healthbars' share of `boss_upd`, on minus off, is about 4 µs (123 against 119), against about 100 µs forced (219) [measured]. The writes drop from 6 to 0.06-0.08 per frame, below the bars' polls (six bars every 0.1 s at about 140 fps, about 0.4 per frame) [measured; polls inferred]. The writes left follow the effect load: effects added again every 2 s, Warpfire's stacks draining, Time (s) texts [inferred].
- **Bars 3-6 cost their indicators' draw.** Six bosses cost 745 µs against 516 at `306816e`. With the setting on they draw 343 µs more than with it off (619 against 276), for 54 to 56 shown indicators (11 or 12 on each of bars 1-2, in two rows, and 8 on each of bars 3-6, their row's limit on that build, as the effects come and go), about 6.1-6.4 µs each, as the model's 5.9 (7.13) [measured; the counts from `boss_dump` and the recorder, runtime].
- **A hidden indicator widget still costs about 17 µs of draw.** With the setting off and six bosses, an A/B in the order ABBA: the widgets in their groups, as built, 398.5 and 396.5 µs; taken out of the groups from `dt-cli exec` (test-only, put back after), 299.5 and 296 µs; the draw 275.5 against 178 and 176 µs [measured]. The six drawn bars' hidden widgets (two built in, four on demand) cost about 100 µs, about 17 µs each. Vanilla calls `UIWidget.draw` for every widget of a drawn bar's group, and `UIWidget.draw` works out a hidden widget's position, pushes two resource contexts and walks all its passes, skipping only their drawing (`scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:388-407`; `scripts/managers/ui/ui_widget.lua:324-484, 712-749`) [source]. Offline the part was about 5 µs per widget (7.13); the engine calls on the way cost more in the game [hypothesis].
  - So with the setting off, or on a bar whose boss shows nothing, each drawn bar pays about 17 µs: up to about 100 µs at six bosses. Before increment 8 the two built-in widgets paid it too, about 34 µs from two bosses on [inferred from measured numbers].
  - With the four on-demand widgets' fixed part, about 68 µs, the model's 680 µs at six bosses (7.13) becomes about 748, against 745 measured [inferred from measured numbers].
  - Taking a widget out of its group while it shows nothing, and putting it back when it does, removes that part: built after the session, offline numbers in 7.13; the game measures it at the next session.
- **Allocation: Healthbars' code allocates nothing per frame**: `boss_kb` is 0.16 KB in every run, with six bosses as without one, with the setting on and off [measured]. Without a boss Healthbars' handler returns at its first check, so the 0.16 KB are DMF's dispatch around the hooked update, for the one boss element, about 10 KB per second at 60 fps [inferred; 3.7]. The plan replaces the hook with its fallback if that is more than noise; the maintainer decides (modernization plan, "Increment 8 status").
- MEM-06 with kills, LC-06 with six bosses and ISS-252-3 with three: regression tests [runtime].

### 7.15 Increment 8i: the classic layout on the top bars and the move of the boss HUD, offline, and FT-25 in the game without timings

PR #360's bench with the game's own boss health element, the heavy fight with indicators (`heavy debuffs 3600 time boss=N`, N = 0, 1, 2 and 6), the game source 1.14.2, LuaJIT with the JIT off, on one PC [measured, offline]. Three runs each of `274bc75` (8h) and 8i (the commit after it), alternating, with nothing else heavy running; each value is the median of the three runs, with the runs in brackets. Lua time only, as in 7.13: the bench calls Healthbars' hook without DMF's dispatch, and its scenegraph stand-in moves no draw position (`scenegraph_update_children` is a stub), so the move of the boss HUD shows neither in its recordings nor in its draw, and the engine's part of a scenegraph recompute is not in these numbers. The default scene has no occupant and no grudge marks, which two new options add (below).

| `boss` | Metric | `274bc75` | 8i | Change |
|---|---|---|---|---|
| 0 | `mean_us` | 364.55 (364.55 / 356.53 / 368.48) | 380.18 (383.56 / 380.18 / 379.35) | +15.63 |
| 1 | `boss_update_us` | 7.67 (7.60 / 7.78 / 7.67) | 8.63 (8.71 / 8.54 / 8.63) | +0.96 |
| 1 | `boss_draw_us` | 33.44 (33.44 / 32.59 / 34.30) | 34.78 (34.78 / 35.66 / 34.73) | +1.34 |
| 1 | `mean_us` | 415.14 | 414.92 | −0.22 |
| 2 | `boss_update_us` | 11.48 (11.53 / 11.40 / 11.48) | 12.55 (12.89 / 12.51 / 12.55) | +1.07 |
| 2 | `boss_draw_us` | 56.72 (59.78 / 56.72 / 53.87) | 58.12 (59.44 / 58.12 / 57.67) | +1.40 |
| 2 | `mean_us` | 438.13 | 435.69 | −2.44 |
| 6 | `boss_update_us` | 26.14 (26.42 / 26.14 / 25.73) | 30.32 (30.46 / 30.16 / 30.32) | +4.18 |
| 6 | `boss_draw_us` | 139.19 (139.19 / 139.56 / 137.06) | 144.74 (145.24 / 144.74 / 142.04) | +5.55 |
| 6 | `mean_us` | 527.69 | 543.16 | +15.46 |

`boss_writes` is the same on both sides (0.01, 0.02 and 0.06 per frame at 1, 2 and 6 bosses), and `boss_shrinks` is 0 on both: the top bars' two rows hold the bench's indicators at full size.

- **One and two bosses**: the update +0.96 and +1.07 µs (the design expected +0.5 to 3: the layout decisions, the record and the move's steady check, less the 8e name rule, which no longer runs), the draw +1.34 and +1.40 µs (expected +0.5 to 2 per top bar: the trampoline, its `pcall` and the mover); `mean_us` within the runs' spread [measured, offline]. The mover takes 0.85 µs per call by direct timing, one call per drawn top bar [measured, offline].
- **Six bosses, the update**: +4.18 µs, of which about 3.1 µs is 8h's move of bars 3 and 4 (`push_boss_group`), which now runs in every frame, as their push under a top bar in the classic layout is 12 or more where 8h moved them only while marks showed; the rest is the layout decisions, as with one and two bosses. The design budgeted +1 to 4 µs for that move. With the garbage collector stopped over the measured frames: +3.7 µs (4 pairs) and +3.9 µs (10 pairs, standard deviation 0.6) [measured, offline].
- **Six bosses, the draw**: +5.55 µs in the main series, above the +1 to 4 µs the design expected for the two top bars. It is not a stable 8i cost: six more interleaved runs gave 140.63 → 143.62 µs on the means (+3.0) and 129.80 → 135.05 µs on the per-frame medians (+5.3), and 8i with the mover replaced by an empty function 143.11 and 134.00 µs, so the mover is about 0.5-1 µs of it. With the garbage collector stopped over the measured frames, 18 interleaved pairs give a paired median of about +2.8 µs and a mean of about +3.7; the last 10 pairs a median of +1.9, a mean of +3.6 and a standard deviation of 2.9, bimodal per process (6 pairs at +0.3 to +2.0, 4 at +6.7 to +7.2). With two bosses, 10 such pairs: median +2.6, mean +2.4, standard deviation 1.2 [measured, offline]. So the spread is per process, not the collector's placement, and on the median the draw stays within +1 to 4 µs, its mean at six bosses near the top of it. The trampoline sits only on the top line's name passes, not on bars 3-6's definition, so it runs twice per frame with two or six bosses [source]; per-widget draw timing showed run-level variation of 5-10 % that moves every widget alike, and no other 8i draw path was found [measured, offline].
- **No boss**: no 8i code runs per frame, as the bench has no boss element then and 8i adds no DMF hook and changes no function outside the boss bars [source]. With the garbage collector on, 8i's `mean_us` is higher (the table; over 11 pairs medians 359.93 and 368.18 µs, the paired differences' median +15.2, 4 of 11 negative), and its 15 runs fall into two clusters (349-359 and 367-390 µs) against `274bc75`'s 343-368. With the collector stopped over the measured frames the gap goes [measured, offline]:

  | Garbage collector | `274bc75` `mean_us` | 8i `mean_us` | Paired differences |
  |---|---|---|---|
  | on, 4 pairs | 358.71 (365.61 / 360.34 / 343.44 / 357.07) | 362.16 (381.03 / 367.29 / 349.76 / 357.03) | median +6.63 (+15.4, +6.9, +6.3, −0.0) |
  | stopped over the measured frames, 4 pairs | 336.33 (341.50 / 335.22 / 337.26 / 335.39) | 337.37 (337.92 / 336.82 / 325.79 / 343.47) | median −0.99 (−3.6, +1.6, −11.5, +8.1) |

  The allocation over the measured frames is identical, 320,588 KB in all eight runs with the collector stopped, and 8i's heap at the first measured frame is about 0.1-0.4 MB larger [measured, offline]. So the gap with the collector on is the collector's work or the process's memory layout, not per-frame work; which of the two is not identified [hypothesis].

**The paths the default scene does not take.** Two bench options, new in 8i (`scripts/bench/healthbars/README.md`, "Boss bars"): `marks=3` gives every boss three grudge marks, so vanilla rewrites the double bars' mark y in every update and the mover takes its write path; `occupant=compass` puts a compass stand-in into the bench HUD's element maps, shown and hidden every 3 s, so the move rises and falls in the measured frames. The bench also prints the median and the 99th percentile of the boss update and draw. Three runs per side; medians over the runs (µs) [measured, offline]:

| Config | Side | Update mean | Update median | Update p99 | Draw mean | Draw median | Draw p99 | `mean_us` |
|---|---|---|---|---|---|---|---|---|
| `boss=2` | `274bc75` | 11.48 | 10.60 | 24.50 | 56.72 | 52.70 | 138.00 | 438.13 |
| `boss=2` | 8i | 12.55 | 11.70 | 24.50 | 58.12 | 54.50 | 134.80 | 435.69 |
| `boss=6` | `274bc75` | 26.14 | 24.30 | 49.40 | 139.19 | 130.10 | 314.30 | 527.69 |
| `boss=6` | 8i | 30.32 | 28.30 | 54.10 | 144.74 | 135.70 | 334.50 | 543.16 |
| `boss=2 marks=3` | `274bc75` | 13.89 | 12.90 | 27.70 | 56.51 | 52.50 | 142.90 | 445.09 |
| `boss=2 marks=3` | 8i | 14.89 | 13.90 | 28.80 | 59.70 | 55.00 | 144.10 | 445.44 |
| `boss=6 marks=3` | `274bc75` | 34.70 | 32.30 | 58.70 | 138.56 | 129.60 | 324.60 | 543.76 |
| `boss=6 marks=3` | 8i | 36.67 | 34.60 | 60.90 | 146.17 | 138.20 | 346.60 | 547.01 |
| `boss=2 occupant=compass` | `274bc75` | 11.53 | 10.70 | 25.40 | 56.32 | 51.60 | 154.60 | 440.64 |
| `boss=2 occupant=compass` | 8i | 13.23 | 12.20 | 27.40 | 59.56 | 55.40 | 143.50 | 441.16 |

- **With three marks** the update grows by 1.0 µs with two bosses, as without marks, and by 2.0 µs with six, less than without marks, as `274bc75` already moves bars 3 and 4 while marks show. The draw grows by 3.2 µs with two bosses, about 1.8 µs more than without marks: the mover's writes after vanilla's rewrite of the marks in every update. With six bosses it grows by 7.6 µs, within the per-process spread above plus those writes; not separated further [measured, offline; the split inferred].
- **With the compass** 8i makes 390 scenegraph recomputes in the 3,600 measured frames, in runs of 12 (the move down) and 27 (the move up, after the 1 s wait); `274bc75` and the runs without the compass make none [measured, offline]. Against 8i without the compass the update's mean grows by 0.68 µs over the 10.8 % of frames that ease, about 6 µs of Lua per ease update, and its p99 from 24.5 to 27.4 µs [inferred from measured numbers]. The engine's traversal of each recompute is not in the bench, and FT-25's runs in the game took no `boss_upd` timings (below).

**Allocation.** With the garbage collector stopped over the measured frames, the bench allocates the same on both sides: 372,786 and 372,781 KB with two bosses, 451,583 and 451,577 KB with six (`274bc75` and 8i) [measured, offline]. `tests/Healthbars/test_boss.lua`'s allocation test, in the classic layout and in the fallback, with the compass and the progress bar toggled, a captain, vanilla's mark writes and the mover called in the measured window, counts 0 bytes over 1,000 frames, and the load test finds no `TNEW`, `TDUP`, `FNEW` or `CAT` in the 19 new per-frame functions, the trampoline included (21 checks: `refresh_boss_status` and the trampoline are each reached two ways) [measured, offline].

**Recordings** (regression test UT-04) [measured, offline]:
- Without bosses (`bars`, `debuffs`, `full` and `full_alt`, 1,500 frames) byte-identical to `274bc75`'s; with `schedule=legacy` (`debuffs`, `full` and `full_alt`, 600 frames) byte-identical to `274bc75`'s and to `ddf28d8`'s; Path R's parity 0 differences over 1,152 frames.
- With `boss=1`, `2` and `6` (`bars`, `debuffs`, `full` and `full_alt`) different by design. A script compares each pair frame by frame: the draw calls are the same once positions are stripped (equal as multisets), every call outside the boss draw is identical and in the same order, and every changed call is one of three designed moves, with none left over (12 of 12 cells). For `debuffs` (`full` the same) at 1, 2 and 6 bosses: each top boss name's text 56 lower (the name from −48 to +8), 1,200, 2,400 and 2,400 calls; the top bars' indicators from the row above the bench's 495 px name to the classic layout's rows, 16 or 45 lower, 4,218, 9,128 and 7,190 calls; with six bosses, bars 3 and 4 12 lower, 22,829 calls. No call of bars 5 and 6 moves. `bars` and `full_alt` change in the same way, as the boss indicators do not read the per-enemy settings that `bars` turns off.
- From 8i on, recordings with bosses compare against 8i's.

**In the game** [expected]. At the bench's speed 8i adds about 1 µs of update and 1.4 µs of draw per frame with one or two bosses, and about 4 µs of update and 2-4 µs of draw with six. The game's Lua ran at about a third of the bench's speed (7.10), so a few µs per frame with one or two bosses and about 12 µs of update and 6-12 µs of draw with six, against 745 µs for the boss element at six bosses (7.14). While the move eases, each update adds one engine traversal of the boss element's scenegraph, for 12 or 27 updates per move at 60 fps (33 down and 73 or 74 up in FT-25's recording at about 160 fps [measured]); that cost is not measured, offline or in the game (below).

**FT-25 in the game, without timings** (2026-12-15, `62f7b5d`, Darktide 1.14.3 (Steam build 27321032), the Psykhanium as host; regression tests) [runtime, measured]. Two Plague Ogryns with effects, the harness's stand-in of the large objective progress bar opened and closed from a scheduler, and Healthbars' push record (`applied`, `target`) and both nodes' world y recorded in every frame: 1,861 frames at about 160 fps (`dt` 6.2 ms mean, 10.2 ms max). `applied` reached 30 0.204 s after the open; after the close it held 30 for 1.0 s and was back at 0 1.445 s after the close; its largest change in one frame was 1.82 px, during an ease; `health_bar` and `extra_anchor_center` moved together in every frame. The harness's `boss_upd` and `boss_drw` were not taken, so neither the eases' scenegraph recomputes nor the rest of 8i's cost above is measured in the game. FT-25's Expedition step (partly: the compass shown and showing again; its hiding with a bar up has not been seen) and its UIThrottle step ran on 2026-12-16, also on `62f7b5d` and also without `boss_upd` and `boss_drw` (regression tests) [runtime, measured]. In a solo Expedition the move eased from 0 to 73 in 0.205 s as the compass showed again (15 frames at about 75 fps). With UIThrottle at its default 30 updates a second the eases advance only on the boss element's updates (every 0.032 s), in real time, in steps of at most 7.8 px; at 3 updates a second the move down and the fall complete in one and two updates; with UIThrottle's bypass at 3 updates a second the boss element updated in every frame and the fall eased over 73 frames, at most 0.75 px a frame. So under UIThrottle an ease makes one scenegraph recompute per boss update in which it changes, fewer than at the frame rate [inferred]; their engine cost is still not measured.

### 7.16 R2 in the game (2026-12-17)

2026-12-17, `b3a3e78`'s mod files (R2's code as `6d26b2d`) with the in-game harness at `4c91083`; Darktide 1.14.3 (Steam build 27321032), the game started fresh with DMF, Healthbars and LuaExec and two mods unrelated to enemy healthbars; the Psykhanium as host with its own enemy loop stopped, 2560×1440, HUD scale 100 % (`RESOLUTION_LOOKUP.scale` 1.333), language English, frame generation off; settings applied by the harness and restored afterwards [runtime]. R-00 ran first (7.1). The enemies are Ragers (`renegade_berzerker`, 2,500 maximum health here) spawned by the harness, whose `{ numbers = true }` condition hit them in turn, about 22 damage a hit (the knocked-down tick's damage profile with the local player as the attacker, its procs passed as already triggered), never killing: the lowest Rager at 81.6 % of its health in the statuses read after the 80-Rager runs of R2 off and the defaults with hits, at 72 % after R-19's 30-Rager run, and every run with hits had 0 late hits and 0 skips [runtime]. Runs as R-03: ABBA, 8 + 8 blocks of 300 recorded frames against Healthbars off. As at checkpoints B and C, Healthbars off gives the Psykhanium's Ragers the game's own bars back (about 1.7-1.9 ms a frame with 80), so on minus off is not the metric: Path R's cost is its own update and draw, `r_us` = `r_upd + r_drw`, the median of the blocks' medians [measured]. Texts and numbers a frame are the medians of the harness's per-frame text counters (`r_text_counters`).

**R-17, 80 Ragers forced visible**, frames of 7.1-7.5 ms [measured]:

| Run | `r_us` | Update | Draw | Texts a frame | Numbers live | KB a frame, median (max) |
|---|---:|---:|---:|---:|---:|---|
| R2 off, no hits (R-03 again) | 231 | 83.5 | 147 | 0 | 0 | 0 (0.03) |
| R2 off, hits | 272 | 88 | 182.5 | 0 | 0 | 0 (0.03) |
| Label only, hits | 822 | 88 | 734 | 80 | 0 | 0 (0.03) |
| The defaults (numbers, DPS report, label), hits | 1,127 | 89 | 1,027.5 | 176 | 96 | 0 (0.03) |

The world markers in the same scene with the same hits. Their cost lies in the world-marker element's update and draw, so this is `total_us` [measured]:

| Run | `total_us` | Frame time | KB a frame, median (max) |
|---|---:|---:|---|
| World markers, texts off, hits | 2,585 | 8.00 ms | 0 (0.03) |
| World markers, the defaults, hits | 4,270 | 9.95 ms | 4.4 (6.5) |

- **R2 off costs nothing:** 231 µs (update 83.5, draw 147; mean 241.5 against 245), R-03's 232 µs of 2026-12-12 (7.10) within noise; the offline growth of 1-3 µs (7.9) does not show [measured].
- **Hits alone** add about 41 µs (272 against 231), as bars animate after damage [measured; the cause inferred].
- **The label** [inferred from measured]: the Rager's label is its super-armour text, "Carapace Armoured" (16 letters and a space, localized once per HUD). 80 labels add 551.5 µs of draw, about 6.9 µs each. The engine's call for it, extrapolated past the probe's 10 glyphs (7.1), is about 6.1 µs (6.3 if the space counts, 6.7 by the line through the empty text), so Path R's own is about 0.8 µs per label (0.2-0.8 by the extrapolation): not shown within D2's 0.5, and probably over it, like the numbers. It is the difference of two values near 6-7 µs, one of them extrapolated, so it is rough.
- **The numbers** [inferred from measured]: the defaults add (1,027.5 − 734) / 96 ≈ 3.06 µs of draw per number; a two-digit number's call is about 2.25 µs (7.1), so about 0.8 µs per number is Path R's own: over D2's 0.5, and over the model's 0.60 (section 6).
- **Per text overall** [inferred from measured]: (1,127 − 272) / 176 ≈ 4.9 µs.
- **The offline figures behind these, and after the session**: this session ran R2's code, whose texts' Lua took 0.16-0.21 µs per number and 0.11-0.13 µs per label or DPS report offline (section 6, R2 cost model's inputs) [measured, offline], so the game ran it at about 4.2-4.7 times the offline time for a number (0.8 µs against 0.17-0.19). `d0bb171`, after the session, cut that Lua to 0.091-0.102 µs per number in every state and 0.058-0.066 per label or DPS report on a record with a bar (on a record drawn for its texts alone, as the defaults draw every DPS report, up to about 0.105 per number and 0.074 per label or DPS report; section 6), with every draw call byte-identical [measured, offline]; at the same ratio a number would cost about 0.38-0.49 µs of Path R's own and a label or DPS report about 0.24-0.35, under D2's 0.5 [expected]. R3's session ran R-17's label-only and defaults runs again (R-17b, 7.17): the drop did not show.
- **Against the world markers** [inferred from measured]: their texts cost 4,270 − 2,585 ≈ 1,685 µs a frame. The harness counts no texts for them, so Path R's 176 stand in, as the protocol says (`tests/Healthbars/bench/README.md`, "Protocol: R2 cost (R-17)"): about 9.6 µs per text. Path R's 4.9 µs is about 0.51 of that: at D2's limit of half, not clearly within it.
- **Allocation:** Path R 0 KB per frame (median, at most 0.03) in every run; the world markers 4.4 KB (median, 6.5 max) with their texts and 0 without [measured].

**R-17, 8 and 30 Ragers**, forced visible, hits, the same settings, in another camera direction, with frames of about 12.3 ms [measured]. The 80 row is from the runs above, the model columns from section 6:

| Ragers | R2 off, hits (`r_us`) | The defaults, hits (`r_us`) | Added | Texts a frame | Numbers live | Added per text [inferred from measured] | Model, S = 0.8 [expected] | Model, measured S and these texts [inferred from measured] |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 8 | 50 | 149 | +99 | 18 | 10 | 5.5 | 21.8 | about 81-86 |
| 30 | 117.5 | 443.5 | +326 | 66 | 36 | 4.9 | 81.4 | about 297-316 |
| 80 | 272 | 1,127 | +855 | 176 | 96 | 4.9 | 216.6 | about 793-843 |

- **The gap to the model is S** [inferred from measured]: the model took 0.8 µs for every text, where a two-digit number's call costs about 2.25 µs and the Rager's label's about 6.1-6.7. With those and the model's other inputs (section 6, "The model against R-17") it gives 81-99 % of the measured; the remainder, 18-62 µs with the label at 6.1 µs and 10-13 µs at 6.7, is not separated. Labels, 80 of the 176 texts at 80 Ragers, take about 550 of the 855 µs.

**R-17, numbered candidates (D1)**, texts on, not forced visible; rough [measured]:

| Block | `r_us` | Update | Draw | Numbered candidates | In view | Texts a frame | Frame time |
|---|---:|---:|---:|---:|---|---:|---:|
| Idle: facing the 80 Ragers, no hits | 11 | 10 | 1 | 0 | 0 | 0 | 7.0 ms |
| Looking away, after the harness had hit each at least once (97 numbers live at the `hit` block's frame) | 49 | 20 | 28 | 33 | 0 | 0 | 12.3 ms |
| Looking back, 240 frames from the turn | 45 | 20 | 25 | 33 | median 0, max 33 | 0 | 12.4 ms |

- About (49 − 11) / 33 ≈ 1.15 µs per numbered candidate and frame looking away [inferred from measured], against 0.25-0.30 µs expected behind the camera and 0.45-0.51 off screen within reach (section 6). Rough: the idle baseline faced the Ragers and the block looking away did not, and their frame times differ.
- Looking back, the numbers ran out within the block (`numbered_in_view` median 0), so the in-view cost (0.63-0.73 µs expected) is not isolated.
- As designed, numbered candidates draw nothing (0 texts) until a new hit promotes them [measured].

**R-19, in part** [measured, runtime]:

- **Allocation:** 30 Ragers, the defaults, hits, not forced visible, ABBA 8 + 8: `r_us` 446.5 µs with 66 texts a frame (36 numbers); 0.000 KB per frame (median) and at most 0.03 in every block with texts, as in the R2-off runs, which draw no texts [measured]. So number texts allocate nothing per frame, the question section 6 had left as a hypothesis; whether the engine makes a string per call it does not show, as the hits all do about 22 damage and LuaJIT hands back a string it already holds (section 6, "Allocation") [inferred from measured]. `gc_ms` peaked at 0.78-1.96 ms per block with texts. No Rager died, so no DPS report was drawn. The harness's hits allocate in the game's own attack path, under 0.1 KB each, outside the timed sections.
- **Settings mid-fight**, during a run with 30 Ragers and hits whose blocks are not used; Path R's counters read 1.5-3 s after each change [runtime]:

  | Change | Texts a frame | Numbers live |
  |---|---|---|
  | Start | 67 | 36 |
  | `show_damage_numbers` off / on | 30 / 66 | 0 / 36, from new hits |
  | `show_dps` off / on | no change (no deaths) | — |
  | `show_armour_type` off / on | 37 / 66 | — |
  | `renegade_berzerker_show_damage_numbers` off / on | 30 / 66 | 0 / 36 |
  | `renegade_berzerker_show_info_label` off / on | 36 / 66 | — |
  | `renegade_berzerker_info_label_content` `"enemy_name"`, then `"armour_type"` | the label cache gains "Scab Rager" | — |
  | `psykhanium_healthbar_behavior` `"full_debug"` / `"normal"` | 67 / 66 | — |

- **A stand-in for the slider drag:** `dps_report_duration` set from `dt-cli` once per frame for 120 frames, as DMF changes a setting in every frame of a drag: no error, the texts unchanged [runtime]. Its hitch was not timed, and the tester's own drag in the mod options was not done.
- **No Healthbars error or warning** in the game log over the session, and no Lua error or warning at all while the tests ran [runtime]. The engine's profiler logged frame stalls of 0.10-0.46 s throughout; one fell in a measured block, a Healthbars-off block of the 8-Rager run with R2 off (a 105.7 ms frame), which the metric does not use [runtime, measured].

**Not run:** R-16 (the texts against the world markers' by eye, with screenshots at both HUD scales), R-07 (the kill number and the DPS report), R-18 (a client), R-03's idle, floor, world-marker and 8- and 30-Rager scenes (healthbar only), R-17's label-only runs and numbered candidates at 8 and 30 Ragers, the DPS report and kills under R-19, the tester's own slider drag, and the numbered candidates in view. R3's session (7.17) ran R-16 and R-07 in part, with kills and the tester's slider drags by hand.

### 7.17 R3 in the game (2026-12-19)

2026-12-19, `1d94c6a`'s mod files (R3 with `d0bb171`; all 16 mod files deployed byte-identical to the commit) with the in-game harness at `4f62e79`; Darktide 1.14.3 (Steam build 27321032), the game started fresh with DMF, Healthbars and LuaExec plus one mod unrelated to enemy healthbars; the Psykhanium as host with its own enemy loop stopped, 2560×1440, HUD scale 100 % (`Hud.hud_scale()` 1.3333); settings applied by the harness between runs and restored afterwards, after which the saved settings matched the maintainer's own [runtime]. R-00b ran first (7.1). The enemies are Ragers (`renegade_berzerker`) spawned fresh by the harness for each run, 80 unless a row says otherwise. The status loads are the harness's status condition, which keeps debuffs or DoTs on them through the game's buff extensions and never hits, kills or staggers them (`tests/Healthbars/bench/README.md`, "The status condition"); the runs follow R3's protocol there ("Protocol: R3, the status grid"). Blocks record 300 frames (600 in R-23, 9,000 or 18,000 in the hands-on runs); R-17b and R-21 to R-24 drop 480 frames after each switch. As in 7.16, Healthbars off gives the Psykhanium's Ragers the game's own bars back, so Path R's cost is its own update and draw, `r_us` = `r_upd + r_drw`, and the world markers' is `total_us` = `upd + drw + boss + atk + r_upd + r_drw`. With Path R `total_us` holds its `r_us` and the same other spans, the world-marker element still running for the game's other markers, so the two renderers' `total_us` compare like with like. Every µs value is the median of the blocks' medians (in the hands-on rounds, one block's own statistics), taken from the blocks: the harness's `total_us_median_of_medians` is their mean, which moves R-22's four-block totals by up to 23 µs. Grid counts are the medians of the harness's per-frame counters (`grid_counters`: `r_grid_*` for Path R, `m_grid_*` for the world markers); they were equal on both renderers in every run that compared them.

**R-20, idle**: 80, 30 and 8 fresh Ragers, healthbar only, not forced visible, no effects; Path R against Healthbars off, ABBA, with the Rager's **Show DoTs** and **Show Debuffs** on, then off [measured]:

| Ragers | Indicators on: `r_us` (update, draw) | Polls a frame | Lane | Indicators off: `r_us` (update, draw) | Polls, lane | Added by the indicators | Model [expected] | Frame (on) |
|---:|---|---:|---:|---|---|---:|---:|---:|
| 80 | 39 (38, 1) | 5.54 | 80 | 12 (11, 1) | 0, 0 | +27 | 20 | 6.84 ms |
| 30 | 23 (22, 1) | 1.85 | 30 | 10 (9, 1) | 0, 0 | +13 | 6.8 | 6.18 ms |
| 8 | 13 (12, 1) | 0.50 | 8 | 7 (6, 1) | 0, 0 | +6 | 1.8 | 6.16 ms |

- **Nothing when off** (D1's first criterion): with the indicators off Path R takes 12 µs at 80 Ragers, R1's idle 11 µs (R-03, 7.10), with no poll and an empty lane [measured].
- **With them on** the indicators add 27 / 13 / 6 µs, about 0.34 µs per tracked Rager and frame at 80 [measured]; the three counts fit about 3.9 µs a frame plus 0.29 µs per Rager [inferred from measured]. Polls and lane grow together here (polls = lane × 10 / fps), so they are not split; less the model's lane of 0.049 µs per Rager, about 3.7 µs per idle poll (4.5 with the lane), against the model's 2.9 [inferred from measured]. The model expected about 20 µs at 80 Ragers and 144 fps, polls 16 and lane 4 (section 6, scene A), and 6.8 and 1.8 at 30 and 8 at the session's poll rate.
- **D2's trigger** (idle polls above about 10 µs at 80 Ragers) is met: 27 µs, polls and lane together; with the lane at the model's 3.9 µs the polls alone would be about 23 [inferred]. D2 goes back to the maintainer.
- KB a frame, median: 0 in every idle block (at most 0.50 once at 80 Ragers, 0.03 otherwise); no status promotions, repacks or windows; no reports [measured].

**R-17b, R2's halved Lua per text in the game**: R-17's scene again on this build, 80 Ragers forced visible with the harness's numbers condition, the indicators off, each run against Healthbars off, ABBA; frames of 7.1-7.5 ms [measured]:

| Run | `r_us` | Update | Draw | Texts a frame | Numbers live | Blocks' range | R-17 (7.16), `r_us` (range) |
|---|---:|---:|---:|---:|---:|---|---|
| R2 off, hits | 259.5 | 87 | 173 | 0 | 0 | 236-269 | 272 (258-274) |
| Label only, hits | 831 | 94 | 726.5 | 80 | 0 | 801-845 | 822 |
| The defaults (numbers, DPS report, label), hits | 1,155 | 94 | 1,055 | 176 | 96 | 1,102-1,171 | 1,127 (1,111-1,141) |

- **Per text** [inferred from measured]: per label, (label − R2 off) / 80, 7.14 µs (R-17 6.88); per number, (defaults − label) / 96, 3.38 µs (3.18); per text, (defaults − R2 off) / 176, 5.09 µs (4.86). By the draw alone a label 6.92 µs (6.89) and a number 3.42 (3.06).
- **The drop did not show.** After `d0bb171` the defaults were expected at about 1,050-1,090 µs (section 6) [expected]; they measured 1,155 [measured]. The rises over R-17, about 21 µs over 80 labels and 19 over 96 numbers, lie within the blocks' ranges (33, 44 and 69 µs wide), so this split does not resolve 0.2-0.4 µs per text [inferred from measured].
- **R3 added no Lua to the texts' path** [measured, offline], checked after the session on `1d94c6a` against `cfeffd5`, the last commit before R3. `Draw.texts` (385 instructions) and every helper it calls (`numbers`, `shared_number_color`, `shared_text_color`, `make_box`, `color_of`, `rect`), with `bar` and the records' `refresh_text`, have identical bytecode in both (`luajit -bl`). A count hook in the bench's timed spans finds R3 adding 136.5 bytecodes a frame in `heavy bars` and 141.2 and 140.8 in `text` and `text_alt`, so 4.7 and 4.3 a frame come with the texts: 0.26 and 0.21 bytecodes per text, against a text's 60-88 after `d0bb171`; two runs gave identical counts. 24 interleaved rounds put the change per text within ±0.05 µs offline, the signs mixed. R3's +0.7-1.2 µs a frame offline comes per record from its gates in `records_pass` and `Draw.draw`, the same with texts and without (7.9). R-17b ran with the indicators off, as the bench's text fights do, so only those gates ran, and its figures per text are differences of runs with the same 80 records, from which a cost per record cancels out. So R3's Lua does not explain the rise [inferred from measured, offline].
- **The engine's text calls that day** (R-00b, 7.1) [measured]: a number at 17 px 2.35 µs against 2.25 on 2026-12-17, about 4 % more, and the 10-glyph label 4.51 against 4.40-4.50; "123 DPS" and the string "42" a little less. In the same probes the number 42 at 56.4 px took 6.3-7.2 µs where the string "42" took 2.2. Path R draws its newest damage number as a number at up to that size while it expands, so that call would fit the numbers' rise by the draw (0.36 µs) beside the label's unchanged draw [hypothesis: whether Healthbars' numbers paid it was not measured].
- **R2's D2 limit** (0.5 µs per text above its call): a number's own part by the draw is about 3.42 − 2.35 ≈ 1.1 µs (R-17: about 0.8), over the limit and over the 0.38-0.49 µs `d0bb171` was expected to bring; the label's draw is R-17's (6.92 µs against 6.89), and its own part is not resolved: 0.2-0.8 µs by R-17's extrapolations of its call, about 0.1 by the draw (0.3 by `r_us`) with the day's 4.51 µs call for 10 glyphs extrapolated at R-00's 0.33 µs per glyph, below 0 at R-00b's 0.426 [inferred from measured]. While the 56.4 px call above is unexplained, the number's figure may hold part of the text call [hypothesis]. The maintainer accepted the number's overrun on 2026-12-19 (modernization plan, "R2 status"), with nothing more optimized for it.
- Every block: `numbers.late` 0 or 1, skips 0, `r_drawn` at least 80, `numbers_live` at least 92-96 with the texts on, KB a frame median 0 (at most 0.41 with the texts on, 0.03 otherwise); the hits allocate 0.04-0.08 KB each, outside the timed sections [measured].

**R-21, the grid against the world markers**: R2's texts off, the indicators on, forced visible, not hit; Path R against the world markers, ABBA, 8 + 8 blocks; three loads, (a) `free4` with Brittleness, Skullcrusher and Thunderstrike in icon-only mode, (b) `free4` and (c) `free6`, every other display mode at its default, each on fresh Ragers, and each Rager count once without a load [measured]. Per Rager the grid holds (a) 4 icons; (b) 4 icons and 3 texts of 5 glyphs together; (c) 6 icons and 5 texts of 8 glyphs. Every block: `status_load.late` 0, `skipped_gone` 0, `adds` 0 after each run's first block, KB a frame median 0, Path R's `r_drawn` at least the Ragers. Polls a frame differ between the renderers only through the frame rate (every 0.1 s per Rager). Draw is Path R's `r_drw` and the world markers' `_draw_markers`; polls and slot writes sit in the updates.

At 80 Ragers:

| Load | Path R `total_us` (above no load) | `r_us` (above) | Draw / update above | World markers `total_us` (above) | Draw / update above | Frame, Path R / world markers | Polls a frame, Path R / world markers |
|---|---|---|---|---|---|---|---|
| None | 364.0 | 249.5 (update 111.5, draw 137) | — | 2,887.5 (update 564, draw 2,312.5) | — | 6.96 / 8.28 ms | 5.60 / 6.63 |
| (a) `free4`, three icon-only | 663.0 (+299.0) | 553.5 (+304.0) | +261.5 / +16.5 | 3,281.0 (+393.5) | +359 / +16 | 7.07 / 9.32 ms | 5.71 / 7.45 |
| (b) `free4` | 1,506.0 (+1,142.0) | 1,401.0 (+1,151.5) | +1,129 / +22.5 | 4,695.0 (+1,807.5) | +1,736 / +52.5 | 7.46 / 11.03 ms | 6.02 / 8.76 |
| (c) `free6` | 2,103.5 (+1,739.5) | 1,992.5 (+1,743.0) | +1,673.5 / +60.5 | 5,821.5 (+2,934.0) | +2,732 / +165.5 | 8.73 / 12.89 ms | 7.03 / 10.38 |

At 30 and 8 Ragers:

| Ragers | Load | Path R `total_us` (above no load) | `r_us` above | Draw above | World markers `total_us` (above) | Draw above | Frame, Path R / world markers |
|---:|---|---|---:|---:|---|---:|---|
| 30 | None | 226.0 (`r_us` 119.5) | — | — | 1,373.5 | — | 6.17 / 6.26 ms |
| 30 | (a) | 319.0 (+93.0) | +95.5 | +90.0 | 1,319.0 (−54.5) | −22.0 | 6.16 / 6.13 ms |
| 30 | (b) | 600.0 (+374.0) | +378.5 | +369.5 | 1,868.0 (+494.5) | +507.5 | 6.16 / 6.48 ms |
| 30 | (c) | 800.0 (+574.0) | +580.5 | +569.0 | 2,137.5 (+764.0) | +793.0 | 6.15 / 6.50 ms |
| 8 | None | 154.5 (`r_us` 53.0) | — | — | 491.5 | — | 6.19 / 6.19 ms |
| 8 | (a) | 181.0 (+26.5) | +30.0 | +28.0 | 457.5 (−34.0) | −30.5 | 6.18 / 6.17 ms |
| 8 | (b) | 266.5 (+112.0) | +113.5 | +109.0 | 594.0 (+102.5) | +109.5 | 6.18 / 6.20 ms |
| 8 | (c) | 325.0 (+170.5) | +171.0 | +165.5 | 752.0 (+260.5) | +264.5 | 6.17 / 6.18 ms |

- **The fit** [inferred from measured]: each renderer's draw above no load, less R-00b's 0.426 µs per glyph, as a × icons + b × texts. Over all nine cells Path R's icon is 0.829 µs and its text 2.553, the world markers' 0.956 and 4.868; at 80 Ragers alone Path R 0.84 and 2.60, the world markers 1.13 and 4.85. Path R's residuals lie within −65 to +81 µs. The world markers' scene without a load moves by about ±100 µs between runs (their negative differences for (a) at 30 and 8), so their fit is noisy, with residuals down to −212 µs. At 80 alone residuals of up to 67 µs suggest that the slope per glyph differs by kind of text [inferred].
- **Own parts:** the fit less R-00b's draw calls, the bitmap 0.28 µs and a status text's 1.936 µs before its glyphs [inferred from measured]:

  | Fit | Path R: icon / text / slot | World markers: icon / text / slot | Ratio: slot (icon, text) |
  |---|---|---|---|
  | All nine cells | 0.55 / 0.62 / 1.17 | 0.68 / 2.93 / 3.61 | **0.32** (0.81, 0.21) |
  | 80 Ragers alone | 0.56 / 0.66 / 1.22 | 0.85 / 2.91 / 3.77 | 0.32 (0.65, 0.23) |
  | The model with R-00b's calls (section 6) [expected] | 0.26 / 0.26 / 0.52 (0.43-0.67) | 1.75-2.75 a slot | 0.16-0.38 |

  Path R's own part of a text less its `Vector3` and `Color` (0.06 µs) leaves about 0.56 µs of Lua above the text call [inferred from measured].
- Path R's draw per icon in (a) is steady: 0.82 / 0.75 / 0.88 µs at 80 / 30 / 8 Ragers [inferred from measured].
- **`free4` at 80 Ragers** (scene B): Path R +1,142 µs of `total_us` (+1,151.5 of `r_us`) above the scene without a load, expected about 760 for the grid alone before the session (800 with the polls at the session's rate) and 879 with R-00b's calls (922 with the polls); the world markers +1,807.5, expected 1,300-1,600 [measured; expected]. Path R's `total_us` is 0.32 of the world markers' with `free4` and 0.36 with `free6`, and its grid adds 0.63 and 0.59 of what theirs adds [inferred from measured].

**R-22, DoTs**: the `dots` load (Bleed, Chordclaw Bleed, Burn, Warpfire and Toxin at 8 stacks, Phosphor Burn at 1, on Ragers the harness makes unkillable), R2's texts off, indicators on, 80 fresh Ragers forced visible, the display modes at their defaults; pattern r m m r r m m r, then the same with **DoT numbers only** on the same Ragers [measured]:

| Run | Grid a frame: records, icons, texts, glyphs | Path R `r_us` (update, draw) | Path R `total_us` | World markers `total_us` (update, draw) | Frame, Path R / world markers | Polls a frame, Path R / world markers |
|---|---|---|---|---|---|---|
| `dots` | 80, 480, 400, 400 | 1,907 (170.5, 1,741) | 2,023 | 5,460 (694, 4,725.5) | 9.18 / 12.94 ms | 7.52 / 10.49 |
| **DoT numbers only** | 80, 80, 400, 400 | 1,699.5 (164, 1,508.5) | 1,822.5 | 4,977 (714, 4,225) | 8.69 / 12.34 ms | 7.09 / 10.06 |

- One warm-up run of four blocks was enough: `status_load.health_quiet_s` 22.4 s in its last block, above 2. In the measured runs every block had `health_changes` 0, `adds` 0 (the first block's too), `late` 0 and `skipped_gone` 0, KB a frame median 0 (at most 0.03) [measured]. The four blocks per renderer are few: the world markers' `dots` blocks fall in two groups, 5,205-5,219 and 5,701-5,778 µs.
- **The DoT ticks' death reports**: Path R reads 8.9 a frame (`r_status_per_frame.reports`, as the ring's 8.9); the ring takes 12.4 a frame in the world markers' blocks, with their longer frames [measured]. They fall in Path R's update; the model leaves them out.
- Against R-21's (c) at 80 Ragers (480 icons, 400 texts, 640 glyphs): Path R's `total_us` was 2,103.5 there and is 2,023 here, with 240 fewer glyphs and the reports [measured]. Path R's draw above R-21's scene without a load is 1,604 µs with `dots` and 1,371.5 with the numbers only, against 1,590 and 1,258 by R-21's fit; the 400 more icons of `dots` cost (1,604 − 1,371.5) / 400 ≈ 0.58 µs each, if the texts cost the same in both runs [inferred from measured].
- Path R's `total_us` is 0.37 of the world markers' in both runs [inferred from measured].
- After the runs the 80 Ragers were still unkillable, their DoTs running; 25 s later none was, the harness had made all 80 killable again, and they were despawned. No Rager was killed [runtime].

**R-23, visibility through indicators**: the defaults (the label on) with the indicators on, 80 fresh Ragers neither forced visible nor hit, two blocks with `free2` and two without, 600 recorded frames a block, then the same with the world markers [measured]:

| Renderer | Grid a frame (with the load) | Drawn | Own cost (update, draw) | Frame | KB a frame, median (max) |
|---|---|---|---|---|---|
| Path R | 80 records, 160 icons, 80 texts (Brittleness's "40%"), 240 glyphs | 80 bars and 80 labels; `r_status_only` 80 in every frame | `r_us` 1,408.5 (142, 1,259.5); `total_us` 1,523 | 8.01 ms | 0 (0.03) |
| World markers | the same | — | `total_us` 5,269 (742.5, 4,515) | 11.86 ms | 4.375 (6.22); 4.10 and 0 in the two blocks without the load |

- Every Rager in view showed its bar, its label ("Carapace Armoured") and its grid through the indicators alone; `late` 0, `adds` 0, `health_changes` 0 [measured]. Path R's first block without the load drew 61-80 bars (median 80) and 0-38 grid records, its second none.
- Expected (scene C): Path R about 1,140 µs before the session and 1,196 with R-00b's calls, the world markers 3,600-4,000 [expected]; measured 1,408.5 µs of Path R's own (1,523 of `total_us`) against 5,269, 0.27-0.29 of the world markers' [inferred from measured]. Path R allocates nothing; the world markers' 4.4 KB a frame come with their labels, as in R2's session (7.16) [inferred].
- **The fades** [measured, recording]: a screen recording of each renderer through the blocks without the load, at 2560×1440 and about 60 fps, the bars counted by their red pixels in the bars' band every 0.1 s and the grids by their yellow. With the load's stop estimated from the blocks' frame times, the grids end 4.7-5.7 s after it on Path R and 4-5 s on the world markers, and the last fades end 8.2-10.6 s and 7.6-10.1 s after it, against 3-5 s and 8.4-10.4 s expected. Between them the bars' red pixels dip to about 85 % (85-88 % on the world markers) while the staggered 0.35 s fades run and the bars show again. Strips of nine frames over the end show the same sequence on both renderers: the grids leave Rager by Rager while bars and labels stay, then the bars fade left to right in the same order.

**R-24, indicators off**: `free4` on 80 fresh Ragers, Path R alone (two blocks a run), forced visible, the display modes at their defaults, the settings changed between runs [measured]:

| Settings | `r_us` | Lane | Polls a frame | Grid a frame | `r_status_only` |
|---|---:|---:|---:|---|---:|
| Both categories on | 1,465.5 | 80 | 6.65 | 80 records, 320 icons, 240 texts, 400 glyphs | 80 |
| **Show DoTs** off | 1,451.0 | 80 | 6.53 | the same (`free4` is debuffs only) | 80 |
| **Show Debuffs** off | 277.0 | 80 | 5.74 | none | 0 |
| Both on, every kind's toggle off | 235.0 | 0 | 0 | none | 0 |

- With every indicator off Path R makes no poll, its lane is empty and it takes 235 µs, below R-21's scene without a load (249.5 µs, whose indicators were on and polled idle): D1's first criterion holds [measured]. With one category off the other's slots stay. With the debuffs off and the DoTs on Path R still polls every Rager, looking for DoTs: 277 µs, 42 above every indicator off (update +32.5 µs at 5.74 polls a frame, about 5.7 µs a poll of a Rager with four debuffs) [inferred from measured]. With both on, the same scene as R-21's (b) measured 1,465.5 µs here and 1,401 there, in other runs on other Ragers.
- Every block: `late` 0, `skipped_gone` 0, `adds` 0, KB a frame median 0 (at most 0.03); the harness's visits allocate 3.1 KB each (`status_load.kb_per_visit`, the game's `refresh_duration_of_stacking_buff`), outside the timed sections [measured].

**R-25, allocation**: `free6` on 30 fresh Ragers, the defaults (the label on), not forced visible, Path R against Healthbars off, ABBA [measured]. Path R `r_us` 895 µs (update 66.5, draw 827), with 30 records, 180 icons, 150 texts, 240 glyphs and 30 labels a frame, every Rager shown through its indicators alone; KB a frame median 0 in each of the 8 blocks, at most 0.03; `gc_ms` at most 2.07; frames of 6.2-6.3 ms; 1.9 polls a frame; `late`, `adds` and `skipped_gone` 0; the visits allocate 3.9 KB each, outside the timed sections. That is about R-21's (c) at 30 Ragers, 700 µs, plus 30 labels at R-17b's 7.14 µs (914) [inferred from measured].

**R-25, toggles**: in a run whose blocks are not used, with the same load, each kind's toggle, each category for the Rager, **DoT numbers only**, the DoT and debuff text sizes, the Rager's **Show Info Label** and **Psykhanium Healthbar Behavior** went off and on again, Path R's counters read after each: a debuff kind off took its slot out (180 → 150 icons) and back on put it back; **Show Debuffs** off emptied the grid while the lane stayed at 30 (the DoTs still polled); **Show Info Label** off took the 30 labels out; the DoT kinds, **Show DoTs** and **DoT numbers only** changed nothing, as `free6` carries no DoT [measured]. The regression tests record the row.

**R-25, the hands-on rounds** (R-07 within R-25): 30 fresh Ragers with `free6`, the texts at their defaults; the tester's own kills and slider drags in DMF's Mod Options; each round a run of one renderer with the load, recorded on screen; **Post-kill display duration** 0 and 2 s, each with each renderer [measured; measured, recording]. Frame data are the round's block: each round fell within one block of 9,000 frames. "No stall" is no profiler frame stall of 100 ms or more during a drag:

| Round | Renderer | Post-kill | Own cost a frame, median / p99 / max | Frame, median / p99 / max | KB a frame, median (max) | `gc_ms` max | Kills | Mod Options with slider drags | Mod Options closed |
|---|---|---|---|---|---|---:|---|---|---|
| A | Path R | 0 | not recorded: the round's run had ended before the round | — | — | — | about 27 of 30 | 3 times, no stall | 3 times, stalls of 195-201 ms |
| B | World markers | 0 | `total_us` 2,545 / 3,599 / 4,640 µs | 9.80 / 15.61 / 311.6 ms | 1.26 (3.91) | 3.15 | 7 | 3 times, no stall | 3 times, 198-206 ms |
| C | Path R | 2 s | `r_us` 912 / 1,181 / 1,838 µs (`total_us` at most 2,018) | 7.88 / 16.71 / 411.6 ms | 0 (2.0) | 2.72 | 7 | 2 times, no stall | 3 times, 196-203 ms, once without a change |
| D | World markers | 2 s | `total_us` 1,935 / 3,048 / 3,993 µs | 12.29 / 17.09 / 307.2 ms | 1.04 (3.91) | 3.07 | 9 | — | — |

- The grids a frame on average: round B 25 records and 150 icons, round C 26.4 records and 158 icons, round D 18 records [measured]. Round A's run, recorded before the round with no input: 30 records, 180 icons and 150 texts a frame, `r_us` median 923.5 µs (`total_us` 1,029.5), KB a frame median 0 (at most 1.41), frame medians 6.64-7.00 ms and p99 8.2-9.5 ms; its seventh block held one 349 ms frame, a 341 ms profiler stall without input, cause unknown [measured].
- **Kills** [measured, recording]: with post-kill 2 s both renderers show the same: the dead bar, the label, the kill number for about 2 s and the DPS report for its 3 s at the body (for a one-hit kill "2500" in yellow and "2500 DPS"). With post-kill 0 and the report on, the DPS report shows at the body on both; the world markers flash the kill number for about 0.1 s first (round B). Round A's footage on Path R had no one-hit kill to compare, so whether Path R shows the same flash with the report on was not shown; I2 (the report off) was not run.
- **No hitch from a slider drag:** no profiler stall of 100 ms or more during any drag of the DoT and debuff text sizes, the DPS report duration or the post-kill duration, on either renderer [measured]. Path R's round C, with two drags, its kills and Mod Options, reached 1,838 µs of `r_us` at most, about twice its median, and 16.71 ms frames at its p99 [measured]. Each drag frame runs Healthbars' `on_setting_changed` (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:2458-2497`, `1d94c6a`) [source]; its time per frame was not isolated.
- **Closing Mod Options stalls about 200 ms** on both renderers, also without a change (round C) [measured]. DMF's options view tears down its offscreen renderer, viewport and world on exit and sends an input-settings event that Healthbars does not listen to (`dmf/scripts/mods/dmf/modules/ui/options/dmf_options_view.lua:259-303`), so the stall is DMF's view exit, not Healthbars [hypothesis, source]. Opening Mod Options stalled once, 122 ms, in round A.
- **Every recording starts with a stall** of 300-400 ms, 4.4-5.0 s after the recording starts, with no input, in all four rounds [measured]: the recorder [hypothesis].
- Round A has no harness data because its run, started at setup, had ended before the tester played; the bench README's R3 protocol now carries that lesson.

**Not timed here.** R-26 (the grid's look in screenshots, at 2560×1440 at HUD scale 100 % only, the maintainer having skipped 1920×1080 at 75 %) and R-16 (the texts, from a frame-by-frame review of a recorded round by hand) found the same grid and texts on both renderers in everything they exercised, apart from sub-pixel differences (I7) [measured, screenshots; measured, recording]. Not exercised in the game: Path R's enemy-name label, a living enemy's numbers frozen out of view, and a second grid row. Both renderers share one layout trait, not a Path R change: a merged newest number that grows from three to four digits after its pop keeps the older number's place, which then touches it until the next hit lays the row out again [measured, recording]. The regression tests record R-16, R-26 and R-07.

**Runtime:** the console log of the whole session holds no Healthbars error: its only Healthbars lines are INFO lines of hook registration and of enabling and disabling, with no script error and no Lua stack [runtime].

**What the session means**; the maintainer accepted D1's overrun and chose cheaper polls for D2 on 2026-12-19, and accepted the numbers' overrun in R2's check (R2's D2) the same day:

- **D1** (modernization plan, "R3 status"), measured against its three criteria: nothing when off holds (R-20 with the indicators off 12 µs against R1's 11, no poll; R-24 with every kind off no poll and an empty lane) [measured]; Lua per text above the text call is about 0.56 µs, over the 0.5 µs limit by about 0.1 [inferred from measured: R-21's fit]; Path R's own part of a slot is 0.32 of the world markers', within the half, with both own parts above the model (Path R's 1.17 µs against 0.52) [inferred from measured: R-21's fit]. The maintainer accepted the Lua per text's overrun on 2026-12-19, with nothing optimized for it.
- **D2** (idle polls): the indicators add 27 µs a frame at 80 idle Ragers and 146 fps, polls and lane together, above the 10 µs trigger and the model's 20 [measured]. D2 goes back to the maintainer, who chose cheaper polls the same day (7.18).
- **The model**, redone with R-00b's calls (section 6, "R3 cost model"): Path R's measured costs with a grid are 1.05-1.40 times it, 1.20-1.44 times before R-00b. The rest is Path R's own part, about 2.2 times the model's; this session's data do not decide whether draw calls cost more in a real frame than in the probe, the grid costs more per record, or its Lua runs slower than R2's did [hypothesis]. The world markers measured 1.27-1.28 times the model with R-00b at 80 Ragers with texts, and 0.78 times it with icons alone.
- **R2's check** (R-17b): the drop `d0bb171` should have brought at the defaults did not show (1,155 µs against 1,050-1,090 expected and R-17's 1,127) [measured]; R3 added no Lua to the texts' path [measured, offline]; a number's own part above its call is about 1.0-1.1 µs, a label's not resolved [inferred from measured]. The maintainer accepted the number's overrun of R2's 0.5 µs on 2026-12-19, with nothing more optimized for it; why `d0bb171`'s offline gain does not show in the game is not known.
- **Totals**, reported, not gated: with the defaults, 80 Ragers visible through `free2` alone with their labels cost Path R 1,408.5 µs and the world markers 5,269 (R-23); with R2's texts off, `free4`'s grid on 80 forced-visible bars adds 1,142 µs to Path R and 1,807.5 to the world markers (R-21) [measured].

### 7.18 D2: the status engine's short path for an enemy with nothing on it, offline

After R-20 (7.17) the maintainer chose **cheaper polls** for D2 (modernization plan, "R3 status"): every tracked enemy keeps polling every 0.1 s at its world marker's phase, and a poll of an enemy with nothing on it takes a fast exit, profiled offline first. Built in the commit after `11d477f` (whose code is `1d94c6a`'s), measured offline with LuaJIT 2.1 and the JIT off, game source 1.14.3 (the mirror at `f465567`). Not run in the game.

**The short path** [source]: when an enemy's buff list is empty, and either no keyword entry is enabled in its categories or its extension's keywords are empty, `poll` (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua`) runs only the provider entries of its category combination (Stagger), from a list the settings resolution fills, and commits what they find; with nothing found and an empty signature it only checks the shown baseline, the one thing `commit` could change then. The buff scan, the keyword names' reset and the loop over every entry are left out. Everything else is the full path's: the field check of the first poll and of the first buff, the getters (`buffs()`; an extension without `_keywords` takes the full path and its `has_any_keyword()`), the counters (the poll, its fallbacks, no buff scanned), and the schedule. Both renderers and the boss bars poll through the one engine. Before, an idle poll spent 58 % of its time in the loop over the combo's 14 entries and 9 % in `commit` [measured, offline].

**Method** [measured, offline]: a harness outside the repository loads the real `HealthbarMarker.lua` (its engine and Stagger provider) and `HealthbarsRecords.lua` through the tests' `support/records_world.lua` for Path R and `support/marker_driver.lua` for the world markers: untouched Ragers (Flak), each with an empty stand-in buff extension, healthbar only, DoTs and debuffs on, every indicator kind at its default (Stagger off, or on where the table says), 144 fps (5.56 polls a frame at 80), the game's time manager dispatched through metatables as `TimeManager.time` and `Timer.time` are, and the Ragers' stagger blackboards not staggered. `11d477f`'s engine and the new one run side by side in one process: 31 interleaved runs of 1,440 frames each, the median, in three processes and, for the main rows, in both creation orders, then the median over the processes. In the table below the `11d477f` and short-path columns are each that median and the percent is their ratio, while a change in µs is the median of the processes' own differences, so it can differ from the two columns' difference by up to 0.04 µs. The world made first runs faster in a process (about 5 µs a frame for the world markers), so their difference is taken over both orders. Bytecodes come from a count hook on every instruction in the timed section. Path R's "update" is `poll_ring` and `Records.update`, less the same with the indicators off.

| 80 Ragers unless named | `11d477f` | Short path | Change |
|---|---:|---:|---:|
| Path R's status step, µs a frame above the indicators off | 4.88 | 2.59 | −2.28 (−47 %) |
| The same with Stagger on | 6.10 | 3.65 | −2.42 (−40 %) |
| Path R's update, µs a frame above the indicators off | 5.18 | 2.81 | −2.39 (−46 %) |
| The same at 30 Ragers | 2.00 | 1.15 | −0.85 (−43 %) |
| The same at 8 Ragers | 0.62 | 0.37 | −0.24 (−40 %) |
| The same with Stagger on | 6.64 | 4.10 | −2.58 (−38 %) |
| Path R's status step, bytecodes a frame | 2,944 | 1,522 | −48 % |
| The same with Stagger on | 3,322 | 1,861 | −44 % |
| The engine's part of an idle poll (`poll` and `commit`), bytecodes | 307 | 51 | −83 % |
| The world markers' update, bytecodes a frame | 35,613 | 34,191 | −1,422 |
| The same with Stagger on | 35,991 | 34,530 | −1,461 |
| The world markers' update, µs a frame | about 100 | about 98 | about −2.4 (−1.2 to −2.9 over the pairs of creation orders) |

- **Per poll** the short path saves about 0.41 µs of Path R's status step (2.28 µs over 5.56 polls a frame) [measured, offline]. The world markers save the same engine work per poll.
- **What is left** of Path R's idle frame, in bytecodes [measured, offline]: the lane's tick, 716 a frame (47 %), which no cut in bytecodes that keeps every timer's value reaches (its cost in the game lay in its reads of the states, which 7.20 takes out); Path R's due handling, 85 a poll (the due loop and the timer's wrap, `poll_due`, the buff extension's lookup and `lane_sync`; 31 %); `Status.step` and the short path, 60 a poll (22 %).
- **The bench's heavy fights** (3,600 frames, time mode; the median of three processes of each side, alternating) [measured, offline]: the mean µs a frame before and after, world markers `debuffs` 390.7 / 394.4, `full` 445.3 / 444.9, `status` 534.1 / 532.8, `status_alt` 502.1 / 496.2; Path R 86.9 / 85.8, 94.8 / 94.5, 110.2 / 110.0, 113.5 / 113.0. All within ±1.3 %, the runs' spread, with the same `status_polls` and `status_buffs`. About 39 % of their polls take the short path (1.97 of 5.0 a frame, counted on a copy of the build), which comes to about 0.8 µs a frame at 0.41 µs a poll [inferred from measured, offline]: nothing got slower that the runs can see.
- **Results unchanged** [measured, offline]: the 24 recordings of `record.lua` (both renderers, every config, `debuffs`, `full`, `status` and `status_alt` at the legacy schedule, the client runs) are byte-identical to `1d94c6a`'s, with the same counts in their summary lines; `polls.lua` gives the same file as `11d477f` for `status` and `debuffs` on both renderers at both schedules (5,997 and 5,126 or 5,128 polls). The unit tests compare the short path with the full path over random steps, each of its guards with a planted defect, and both renderers in the twin (modernization plan, "R3 status").
- **Not built** [measured, offline]: calling the poll from Path R's due poll without `Status.step` saves about 5 bytecodes a poll and timed −0.14 to +0.09 µs a frame over three processes, within their spread; skipping `lane_sync` after an unchanged poll would save about 13 a poll, but a poll's field check can resolve the settings again and change the gate, so results would not stay identical.

**Expected in the game** [expected]: R-20 measured 27 / 13 / 6 µs at 80 / 30 / 8 Ragers, about 3.9 µs a frame plus 0.29 µs per Rager (7.17), 4.6 times the offline slope of `11d477f`'s update above (0.063 µs per Rager) [inferred from measured]. At that ratio, or at the 3 to 4.5 times the cost model takes for the game's Lua, the offline saving of 2.39 µs a frame at 80 Ragers comes to about 7-12 µs, so R-20 would measure about 16 µs (15-20) at 80, about 9 at 30 and about 5 at 8: still above D2's trigger of about 10 µs at 80. R-20 is back to Not run, with R-21 to R-25, whose Ragers also poll through the changed engine (regression tests); R-20's re-check in the next session decides.

**What the game showed** (7.19) [measured]: at 80 Ragers 38 µs with the indicators on and 12 with them off, so the indicators add 26 µs against 27 on `1d94c6a`: the short path saved about 1 µs, not 7-12. Neither ratio above held for this saving, because the idle cost in the game sits in first reads of per-enemy tables that are no longer in the CPU's caches, which the offline bench, running its frames back to back, does not see [inferred] (7.19).

### 7.19 D2 in the game (2026-12-19)

2026-12-19, after R3's session (7.17), on `71965fb`'s mod files, whose code is `5f6be4d`'s (D2's short path, 7.18): against R3's session only `HealthbarsStatus.lua` changed, and the game was started fresh on it, the running engine's `poll` being the new file's [runtime]. DMF, Healthbars and LuaExec plus one mod unrelated to enemy healthbars; the Psykhanium as host, 2560×1440; settings applied by the harness between runs and restored afterwards, after which the saved settings matched the maintainer's own [runtime]. The console log holds no Healthbars error [runtime]. The enemies are Ragers spawned fresh by the harness, healthbar only, not forced visible, nothing damaged and no effects; every µs value is the median of the blocks' medians, as in 7.17.

**R-00b's probe**, three times first: the calls close to R3's session's but not all within its spread. Each median lies within 0.05 µs of 7.17's except two, both lower: "16" by 0.2 µs and "35%" by 0.12, which lay below R3's lowest in all three probes [measured]. A status text "3" 2.23-2.27 µs (2.27 in 7.17), "16" 2.68-3.10 (2.90), "35%" 3.09-3.20 (3.26), "100%" 3.52-3.61 (3.58); an icon 0.26-0.28 (0.28); the number at 17 px 2.30-2.37 (2.35) and the 10-glyph label 4.44-4.48 (4.51).

**R-20 at 80 Ragers**: the Rager's **Show DoTs** and **Show Debuffs** on, then off; `{ renderer = "r" }` against `{ enabled = false }`, ABBA, 8 + 8 blocks of 300 frames [measured]:

| Build | Indicators on: `r_us` (update, draw) | Polls a frame | Lane | Indicators off: `r_us` (update, draw) | Added by the indicators | Frame (on) |
|---|---|---:|---:|---|---:|---:|
| `71965fb`'s mod files (D2's short path) | 38.0 (37, 1) | 5.37 | 80 | 12.0 (11, 1) | +26 | 6.66 ms |
| `1d94c6a`'s (R3's session, 7.17) | 39 (38, 1) | 5.54 | 80 | 12 (11, 1) | +27 | 6.84 ms |

- **The short path was taken:** all 80 Ragers carried no buff and no keyword, and the engine's count of buffs scanned stayed flat while its poll count rose [runtime]. KB a frame median 0 [measured].
- **It saved about 1 µs a frame**, where about 7-12 were expected (7.18) [measured; expected]. 30 and 8 Ragers were not run.

**The polls taken out:** for one run of the same scene with the indicators on, the engine's `Status.step` was replaced by a function that returns false, then put back and checked [runtime]. It was called 18,673 times, and `r_us` was 33.5 µs [measured]. So the engine's step costs about 4.5 µs a frame at 80 Ragers, about 0.8 µs a poll, and the other 21.5 µs above the indicators off is Path R's own work around the polls: the lane's tick in every frame and the handling of each due tick [inferred from measured].

**The game's profiler.** LuaJIT's sampling profiler, `jit.profile`, runs in the game with the JIT off and samples the interpreter [runtime]. It was started through LuaExec in mode `li1`: a sample every 1 ms, with its line. Mod files run as chunks without a file name, so a mod frame shows as `[string]:LINE`; each sample's stack was also dumped with function names (`jit.profile.dumpstack`'s `f`), and the samples were counted by function and line: per function anywhere on the stack (inclusive) and per line of the sample's own frame (self). One run of 8 blocks of 2,400 idle frames, 80 Ragers, indicators on, with `r_us` at 36 µs (update 35) while it sampled, about as without it [measured]. Samples outside Path R's update are left out.

| Function (`HealthbarsRecords.lua` unless named) | Samples, inclusive |
|---|---:|
| `Records.update` | 376 |
| `status_step` | 279 |
| `poll_due` | 114 |
| The engine's `step` (`HealthbarsStatus.lua`) | 72 |

- **The lane's tick:** 136 of `Records.update`'s 376 samples, about 36 %, fell on two lines of `status_step`: `local timer = s.timer + dt` (line 2085, 74 samples) and `if timer < 0.1 then` (line 2088, 62) [measured]. At that share of the update the tick takes about 12-13 µs a frame, about 0.16 µs per Rager [inferred from measured]. Offline it takes about 0.015 µs per Rager: 7.18 counted it at 47 % of the status step's bytecodes, and 47 % of the step's 2.59 µs over 80 Ragers is 0.015 [inferred from measured, offline], about a tenth of the game's.
- **A due tick** spends its samples on the lines at or right after a first read of a per-enemy table: `poll_due`'s check of the unit's `ALIVE` entry, `e.remove` and `e.features` (line 2007) 18, and in the engine's poll the lines after the first reads of the buff extension's `_buffs`, the list's first entry, `_keywords` and the state's `sig_n` (`HealthbarsStatus.lua:1865, 1873, 1879, 1907`) about 10 each [measured]. `poll_due` with the engine's step held 114 of `Records.update`'s samples, about 30 %; at that share of the update about 2 µs per due tick [inferred from measured].

**Reading** [inferred]: Path R's idle work in the game costs what its first reads of per-enemy tables cost. Between two of Path R's updates the game runs about 6.6 ms of other work, so the 80 state tables the lane's tick reads, and the tables of the unit, its buff extension and its state that a due tick reads, are no longer in the CPU's caches, and each first read waits for memory. The offline bench runs Path R's frames back to back with every table in the cache, so neither its times nor the cost model's 3 to 4.5 times for the game's Lua show this. The short path cut bytecodes but kept every one of these reads, which is why it saved little in the game. Whether the same explains why Path R's own part of a slot and the grid's Lua run slower in the game than modelled (section 6) is not measured [hypothesis].

**What follows:** the maintainer stopped the session there on 2026-12-19, R-20 at 30 and 8 Ragers and R-21 to R-25 not run, and chose to build what the profile points at: the poll lane keeps its timers in one dense array of numbers instead of each state's `timer` field, with the same arithmetic, so every timer stays bit-identical to its world marker's and the tick reads one array instead of 80 tables (modernization plan, "R3 status"). About 10-12 µs less at 80 Ragers is expected from it [expected]. R-20 stays Not run, with this run as partial evidence (regression tests). The array is built and measured offline in 7.20, and in the game in 7.21.

### 7.20 The poll lane's timers in one array, offline

After 7.19 the maintainer chose to keep the poll lane's timers in one dense array (modernization plan, "R3 status"). Built in the commit after `d8bb57c`, measured offline with LuaJIT 2.1 and the JIT off, game source 1.14.3 (the mirror at `f465567`), against `71965fb`'s mod files. Not run in the game.

**What changed** [source]: `HealthbarsRecords.lua` keeps the timers of the lane's states in `lane_t`, an array of numbers made with the lane's other arrays and kept index for index with `lane_e` and `lane_s`. A state's timer is copied in when it joins the lane (`lane_add`) and back into its `timer` field when it leaves (`lane_remove`); a swap-remove moves it with its entry and state. The tick runs the marker's expressions in the marker's order on `lane_t[i]` (`timer + dt`, the comparison with 0.1, `Status.wrap_timer` on a due tick), so every timer is the float it was, and a tick that is not due reads no entry and no state; a due tick still counts its state's poll. `Records.status_timer` gives a state's current timer to the tests and the bench. `HealthbarMarker.lua` and the engine are unchanged, the world markers' tick included.

**Every reader and writer of a status state's `timer`** [source]: in the mod, the engine's `new_state` and `reset_state`, Path R's tick, and the marker file's two ticks (the world markers' and the vanilla boss bars'), which keep states of their own; the engine's poll and step read no timer. `reset_state` meets no lane member: a release takes the entry out of the lane first, and a birth's state joins after it. In the tests and the bench: the twin and `test_records.lua` now read Path R's timers through `Records.status_timer`, `polls.lua` dumps a lane member's timer from the lane's array, and the world markers' states that `support/status_parity.lua` reads and the parity bench writes are not Path R's.

**Method** [measured, offline]: 7.18's harness outside the repository, with a cold mode added (80 untouched Ragers through `support/records_world.lua`, every indicator kind at its default, Stagger off, 144 fps, 5.56 polls a frame), timing Path R's status step only, `71965fb`'s `HealthbarsRecords.lua` and the new one side by side in one process, interleaved runs in rotating order:
- **Cache-warm**, as in 7.18: frames back to back, a run timing 1,440 frames as one span; 31 runs, the median, three processes in each creation order, then the median over the processes.
- **Cache-cold:** before every frame, outside the timed section, a walk over a Lua array of 16 million numbers (128 MB, four times the 32 MB last-level cache of this CPU's core group) reads one number every 64 bytes, so none of the world's tables, nor the code that runs them, starts in a cache; then that frame's status step is timed alone. A run is the mean of 200 such frames; 15 runs, the median, two processes in each creation order. The timer pair alone after the same walk takes 1.4-1.7 µs, included in both columns.
- **The states' layout:** the bench spawns its 80 Ragers at once, so their states lie at nearly one distance from each other in memory, a stride the CPU's prefetchers can follow. In the game the game's own allocations fall between them. So the runs marked "scattered" give each Rager a frame of its own and make 1-8 tables of up to 199 numbers between two births, the same for both builds.

| 80 Ragers: Path R's status step, µs a frame | `71965fb` | Timer array | Change |
|---|---:|---:|---:|
| Cache-warm, as 7.18 | 2.56 | 2.39 | −0.17 (−6.5 %; −0.13 to −0.38 over the processes) |
| Cache-warm, scattered | 2.63 | 2.33 | −0.29 |
| **Cache-cold, scattered** | **26.4** | **20.3** | **−6.2 (−23 %; −4.6 to −8.1 over the processes)** |
| Cache-cold, packed as the bench spawns them | 23.0 | 20.3 | −0.9 and −4.3 (two processes) |
| Cache-cold, scattered, the tick alone (the due polls left out), per Rager from 80 and 8 Ragers, four runs | 0.126-0.176 | 0.042-0.058 | −0.084 to −0.126 (−65 to −74 %) |
| Bytecodes a frame | 1,529.9 | 1,456.4 | −73.5 (−4.8 %) |

- **The cold bench comes close to the game:** with scattered states the old tick costs about 0.126-0.176 µs per Rager a frame (four runs, each one process at 80 and one at 8 Ragers, three in one creation order and one in the other), against about 0.015 warm (7.19) and about 0.16 in the game, so it reproduces from about four fifths of the game's cost per Rager to about all of it; with the states packed it shows much less, the prefetchers hiding part of the reads [measured, offline; inferred]. Cold and scattered, the old status step takes 26.4 µs at 80 Ragers with the timer pair, about 25 without it, close to the 26 µs the indicators add in the game (7.19); the two measure different spans, but the closeness fits 7.19's reading that the game's idle cost is memory latency [inferred].
- **Where the saving comes from:** the tick alone drops by two thirds to three quarters per Rager when the caches are cold (65-74 % over the four runs), and the whole step by about 6 µs; warm, the step saves 0.17 µs, with 73 fewer bytecodes a frame: one fewer per Rager in the tick, less the due ticks' read of the state [measured, offline]. What remains of the tick cold, about 0.04-0.06 µs per Rager, is the array's own reads and the due states' poll counts, whose states the poll reads anyway [inferred].
- **Results unchanged** [measured, offline]: the 24 recordings of `record.lua` are byte-identical to `1d94c6a`'s (and so to `71965fb`'s), with the same non-timing fields in every log, and `polls.lua` gives the same files as `11d477f` for `status` and `debuffs` on both renderers at both schedules, now reading a lane member's timer from the lane's array. The twin compares Path R's timers with the markers' bit for bit, and a test of its own checks the array against the marker's arithmetic through joins, a swap-remove, leaves and a release (modernization plan, "R3 status").

**Expected in the game** [expected]: 7.19's profile put the lane's tick at about 12-13 µs a frame at 80 Ragers. If it falls by the 65-74 % it falls by cold offline, it saves about 8-10 µs; 7.19 expected about 10-12. So about 8-12 µs less at 80 Ragers, and the indicators would add about 14-18 µs there instead of 26, still above D2's trigger of about 10 µs; at 30 and 8 Ragers about 0.1-0.15 µs less per Rager. R-20, with R-21 to R-25, decides in the next session (regression tests).

**What the game showed** (7.21) [measured; inferred from measured]: with frame generation off, at about 157 fps, the indicators added 15 µs at 78 idle Ragers (26 with them on, 11 off), about 15.4 scaled to 80, against 26 on `71965fb`'s mod files: about 11 µs less, within the 8-12 expected, and inside the 14-18 µs expected added. At 30 and 8 Ragers, against R3's session (7.17), which predates D2's short path too, 0.17 and 0.13 µs less per Rager. D2's trigger of about 10 µs at 80 Ragers is still exceeded, a cost the maintainer accepted on 2026-12-20 (7.21).

### 7.21 The poll lane's timer array in the game (2026-12-19)

2026-12-19, after D2's check (7.19), on `a7da46b`'s mod files, whose code is `b594cc1`'s (the poll lane's timers in one array, 7.20): against 7.19's build only `HealthbarsRecords.lua` changed, and the game was started fresh on it, with `Records.status_timer` present and `Records.update` defined at the new file's line 2756 (2728 in `71965fb`'s) [runtime]. The same game build as R3's session: the console log reports the same game version [runtime]. DMF, Healthbars and LuaExec plus one mod unrelated to enemy healthbars; the Psykhanium as host with its own enemy loop stopped, 2560×1440; settings applied by the harness between runs and restored afterwards, after which the saved settings matched the maintainer's own [runtime]. The enemies are Ragers spawned fresh by the harness for each run; every µs value is the median of the blocks' medians, as in 7.17. The session had two parts: in the first the tester's frame generation was on, which keeps its R-20 from comparing with 7.17's and 7.19's; the second, with it off, is the comparable one.

**Frame generation.** In the first part R-00b's probe and R-20 ran with the game's frame generation on. The game's own frame rate, its `dt` and the harness's `frame_ms`, was then about 79 fps in every block (each block's median 12.5-12.8 ms a frame, the median of the blocks' medians 12.6-12.7), with Healthbars off and at 8 Ragers too, where 7.17 and 7.19 ran at 146-150 fps [measured]. The game set no cap of its own: no frame-rate cap in the render config or the user settings, vsync off, and the game's frame-rate manager held no request but gameplay's [runtime]. Short checks, 600 idle frames each with the indicators on [measured]:

| Check | Frame generation | Ragers | `frame_ms`, median (min-max) | `r_us` | Polls a frame |
|---|---|---:|---|---:|---:|
| After the first part's R-20, the same game process | on, turned off and on once during the check | 80 | 12.11 (6.67-64.2) | 36 | 9.10 |
| After the restart (below) | on | 78 | 12.63 (9.56-16.37) | 36 | 9.90 |
| The same game, frame generation turned off | off | 78 | 6.36 (5.49-7.63) | 26 | 4.97 |

- With frame generation on the game runs its own frames at half the rate here, about 79 fps against 157 [measured]. Each frame then carries about twice the due polls (10.15 a frame at 80 Ragers in the first R-20, 5.04 at 78 with it off), while the lane's tick still runs once a frame, so per-frame costs that scale with time double and the first part's R-20 does not compare with 7.17's and 7.19's [inferred from measured].
- The first part's R-00b probe (three runs with no live enemy at the time, so its three calls that need one were skipped) gave the status texts and icons, the number at 17 px and the label within 0.07 µs of the second part's medians [measured]: frame generation leaves the engine's call costs alone [inferred from measured].
- **The restart:** between the parts the game crashed in the engine's `Application.render_config`, which a query of the test tooling had called with a key the render config lacks; Healthbars was not involved [runtime]. Healthbars' settings had been restored and saved before, and the saved file matched the maintainer's own after the crash [runtime]. The game was started again on the same build with the same mods, and the tester turned frame generation off.

**R-20 with frame generation on**, context only, not comparable: the first part, before the restart, 80, 30 and 8 fresh Ragers, otherwise as below [measured]:

| Ragers | Indicators on: `r_us` (update, draw) | Polls a frame | Lane | Indicators off: `r_us` (update, draw) | Added by the indicators | Frame (on) |
|---:|---|---:|---:|---|---:|---:|
| 80 | 35.0 (34, 1) | 10.15 | 80 | 14.0 (13, 1) | +21 | 12.67 ms |
| 30 | 21.0 (20, 1) | 3.81 | 30 | 11.0 (10, 1) | +10 | 12.69 ms |
| 8 | 13.5 (12.5, 1) | 1.02 | 8 | 7.0 (6, 1) | +6.5 | 12.59 ms |

KB a frame median 0 in every Path R block (at most 0.03) [measured]. Against the comparable R-20 below, the indicators add about 6 µs more at 80 Ragers for about 5 more polls a frame, roughly 1 µs a poll; but with them off Path R also takes 1-3 µs more at each count, so the two runs differ in more than the poll rate [inferred from measured].

**The comparable part**, frame generation off, about 157 fps: R-00b's probe three times, R-20 at 78, 30 and 8 Ragers, then the automated parts of R-21, R-24, R-22 and R-25, in that order. From the tester's position two of the grid's spots were blocked during R-20, so its runs of 80 Ragers have 78; R-21 to R-24 spawned their 80 in full [measured]. The scene is the acceptance scene's step 4 with the Rager's **Show DoTs** and **Show Debuffs** on, so R2's texts are off throughout; R-21 to R-25 drop 480 frames after each switch (`tests/Healthbars/bench/README.md`, "Protocol: R3, the status grid").

**R-00b's probe**, three times first: close to both earlier sessions'. Each median lies within 0.05 µs of 7.19's except "100%" (0.13 lower) and the number at 17 px (0.10 lower), and within 0.06 µs of 7.17's except "16" (0.21 lower), "35%" (0.10), "100%" (0.13) and the number (0.11) [measured]. A status text "3" 2.24-2.30 µs (2.25 in 7.19, 2.27 in 7.17), "16" 2.61-2.70 (2.70, 2.90), "35%" 3.13-3.15 (3.14, 3.26), "100%" 3.45-3.46 (3.58, 3.58); an icon 0.26-0.28 (0.26-0.28 in 7.19, 0.28 in 7.17); the number at 17 px 2.19-2.33 (2.34, 2.35) and the 10-glyph label 4.40-4.51 (4.46, 4.51); `Vector2` 0.023-0.024 and `Gui.scale_vector3` 0.027-0.029 (0.024 and 0.028 in 7.17).

**R-20, idle**: 78, 30 and 8 fresh Ragers, healthbar only, not forced visible, nothing damaged and no effects; the Rager's **Show DoTs** and **Show Debuffs** on, then off; `{ renderer = "r" }` against `{ enabled = false }`, ABBA, 8 + 8 blocks of 300 frames, 60 dropped [measured]:

| Ragers | Build | Indicators on: `r_us` (update, draw) | Polls a frame | Lane | Indicators off: `r_us` (update, draw) | Added by the indicators | Frame (on) |
|---:|---|---|---:|---:|---|---:|---:|
| 78 | `a7da46b`'s mod files (the timer array) | 26.0 (25, 1) | 5.04 | 78 | 11.0 (10, 1) | +15 | 6.43 ms |
| 80 | `71965fb`'s (D2's short path, 7.19) | 38.0 (37, 1) | 5.37 | 80 | 12.0 (11, 1) | +26 | 6.66 ms |
| 80 | `1d94c6a`'s (R3's session, 7.17) | 39 (38, 1) | 5.54 | 80 | 12 (11, 1) | +27 | 6.84 ms |
| 30 | `a7da46b`'s | 17.0 (15.5, 1) | 1.90 | 30 | 9.0 (8, 1) | +8 | 6.36 ms |
| 30 | `1d94c6a`'s (7.17) | 23 (22, 1) | 1.85 | 30 | 10 (9, 1) | +13 | 6.18 ms |
| 8 | `a7da46b`'s | 11.0 (10, 1) | 0.51 | 8 | 6.0 (5, 1) | +5 | 6.35 ms |
| 8 | `1d94c6a`'s (7.17) | 13 (12, 1) | 0.50 | 8 | 7 (6, 1) | +6 | 6.16 ms |

- **The array's saving:** the indicators add 15 µs at 78 Ragers, about 15.4 scaled to 80, against 26 on `71965fb`'s mod files: about 11 µs less, within the 8-12 expected (7.20), and inside the 14-18 µs expected added [measured; inferred from measured; expected]. Polls 5.04 a frame, the lane's 78 Ragers × 10 / fps [measured].
- **At 30 and 8 Ragers** only R3's session measured before, on `1d94c6a`, before D2's short path too: 5 and 1 µs less, 0.17 and 0.13 µs per Rager, close to the 0.1-0.15 expected from the array alone (7.20), which they hold together with D2's short path, about 0.01 µs per Rager at 80 (7.19) [measured; inferred from measured; expected]. The three counts fit about 3.8 µs a frame plus 0.14 µs per Rager, against 3.9 plus 0.29 in R3's session (7.17): the part per Rager halved, the part per frame stayed [inferred from measured].
- **Nothing when off** (D1's first criterion): with the indicators off Path R takes 11 / 9 / 6 µs, R1's idle (R-03's 11 µs at 80, 7.10) and 7.17's 12 / 10 / 7, with no poll and an empty lane [measured].
- **D2's trigger** (idle polls above about 10 µs at 80 Ragers) is still met: 15 µs at 78 Ragers, polls and lane together [measured]. The maintainer accepted that cost on 2026-12-20 ("What the session means" below); R-20 now holds what the indicators add at 80 Ragers to about 16.4 µs, the 15.4 plus the 1 µs over which this run's block medians spread (on 26-27 µs, off 11 in all eight), so that a re-run of unchanged code passes (regression tests) [inferred from measured].
- KB a frame, median: 0 in every Path R block (at most 0.03) [measured].

**R-21, the grid against the world markers**: as in 7.17, R2's texts off, the indicators on, forced visible, not hit; Path R against the world markers, ABBA, 8 + 8 blocks; 7.17's three loads, (a) `free4` with Brittleness, Skullcrusher and Thunderstrike in icon-only mode, (b) `free4` and (c) `free6`, each on fresh Ragers, and each Rager count once without a load [measured]. Every block: `status_load.late` 0, `skipped_gone` 0, `adds` 0 after each run's first block, KB a frame median 0, Path R's `r_drawn` at least the Ragers; the grid counters equal on both renderers, per frame at 80 Ragers (a) 80 records, 320 icons, no text, (b) 320 icons, 240 texts, 400 glyphs, (c) 480 icons, 400 texts, 640 glyphs, at 30 and 8 in proportion. Draw is Path R's `r_drw` and the world markers' `_draw_markers`; polls and slot writes sit in the updates.

At 80 Ragers:

| Load | Path R `total_us` (above no load) | `r_us` (above) | Draw / update above | World markers `total_us` (above) | Draw / update above | Frame, Path R / world markers | Polls a frame, Path R / world markers | 7.17: Path R / world markers `total_us` (above) |
|---|---|---|---|---|---|---|---|---|
| None | 320.0 | 214.0 (update 82, draw 131) | — | 2,710.5 (update 495.5, draw 2,208.5) | — | 6.48 / 7.70 ms | 5.25 / 6.22 | 364.0 / 2,887.5 |
| (a) `free4`, three icon-only | 599.5 (+279.5) | 503.5 (+289.5) | +247.5 / +30.5 | 3,040.5 (+330.0) | +263 / +29 | 6.72 / 8.69 ms | 5.39 / 6.94 | 663.0 (+299.0) / 3,281.0 (+393.5) |
| (b) `free4` | 1,457.5 (+1,137.5) | 1,358.5 (+1,144.5) | +1,110.5 / +35.5 | 4,503.5 (+1,793.0) | +1,733 / +50.5 | 7.18 / 10.30 ms | 5.78 / 8.26 | 1,506.0 (+1,142.0) / 4,695.0 (+1,807.5) |
| (c) `free6` | 1,983.0 (+1,663.0) | 1,882.5 (+1,668.5) | +1,607 / +58 | 5,403.0 (+2,692.5) | +2,508 / +123.5 | 7.96 / 11.71 ms | 6.41 / 9.32 | 2,103.5 (+1,739.5) / 5,821.5 (+2,934.0) |

At 30 and 8 Ragers:

| Ragers | Load | Path R `total_us` (above no load) | `r_us` above | Draw above | World markers `total_us` (above) | Draw above | Frame, Path R / world markers | 7.17: Path R / world markers `total_us` (above) |
|---:|---|---|---:|---:|---|---:|---|---|
| 30 | None | 194.0 (`r_us` 99.5) | — | — | 1,196.5 | — | 6.21 / 6.15 ms | 226.0 (`r_us` 119.5) / 1,373.5 |
| 30 | (a) | 294.0 (+100.0) | +100.5 | +88.0 | 1,270.0 (+73.5) | +76.5 | 6.21 / 6.12 ms | 319.0 (+93.0) / 1,319.0 (−54.5) |
| 30 | (b) | 561.0 (+367.0) | +368.0 | +356.5 | 1,623.5 (+427.0) | +435.0 | 6.20 / 6.13 ms | 600.0 (+374.0) / 1,868.0 (+494.5) |
| 30 | (c) | 774.5 (+580.5) | +578.5 | +559.5 | 2,009.0 (+812.5) | +809.5 | 6.24 / 6.34 ms | 800.0 (+574.0) / 2,137.5 (+764.0) |
| 8 | None | 133.0 (`r_us` 46.0) | — | — | 443.5 | — | 6.18 / 6.19 ms | 154.5 (`r_us` 53.0) / 491.5 |
| 8 | (a) | 167.0 (+34.0) | +32.0 | +27.0 | 447.0 (+3.5) | +4.5 | 6.19 / 6.18 ms | 181.0 (+26.5) / 457.5 (−34.0) |
| 8 | (b) | 245.0 (+112.0) | +110.0 | +106.0 | 542.0 (+98.5) | +98.0 | 6.17 / 6.19 ms | 266.5 (+112.0) / 594.0 (+102.5) |
| 8 | (c) | 304.0 (+171.0) | +167.5 | +159.5 | 630.0 (+186.5) | +186.5 | 6.18 / 6.20 ms | 325.0 (+170.5) / 752.0 (+260.5) |

- **The grid draws as in R3's session:** the array changed no draw code (7.20) [source], and Path R's draw above the scene without a load at 80 Ragers measured 247.5 / 1,110.5 / 1,607 µs for (a) / (b) / (c), 1.6-5.4 % under 7.17's 261.5 / 1,129 / 1,673.5 [measured].
- **The fit** [inferred from measured], as in 7.17: each renderer's draw above no load, less R-00b's 0.426 µs per glyph, as a × icons + b × texts. Over all nine cells Path R's icon is 0.79 µs and its text 2.46 (standard errors 0.13 and 0.18), the world markers' 0.83 and 4.64; at 80 Ragers alone Path R 0.80 and 2.50, the world markers 0.87 and 4.76. Path R's residuals lie within −55 to +95 µs (+95 at 80 Ragers with (b)), the world markers' within −146 to +185.
- **Own parts:** the fit less R-00b's draw calls, the bitmap 0.28 µs and a status text's 1.936 µs before its glyphs [inferred from measured]:

  | Fit | Path R: icon / text / slot | World markers: icon / text / slot | Ratio: slot (icon, text) |
  |---|---|---|---|
  | All nine cells | 0.51 / 0.53 / 1.04 | 0.55 / 2.70 / 3.25 | **0.32** (0.94, 0.19) |
  | 80 Ragers alone | 0.52 / 0.57 / 1.09 | 0.59 / 2.83 / 3.41 | 0.32 (0.89, 0.20) |
  | R3's session, all nine cells (7.17) | 0.55 / 0.62 / 1.17 | 0.68 / 2.93 / 3.61 | 0.32 (0.81, 0.21) |

  Path R's own part of a text less its `Vector3` and `Color` (0.06 µs) leaves about 0.47 µs of Lua above the text call, against 0.56 in 7.17: a difference of about half the fit's standard error for a text, which the session does not resolve, with no draw code changed [inferred from measured].
- **Against R-21's Expected** (regression tests): Path R's own part per text 0.53 µs, under the about 0.95 µs that the overrun the maintainer accepted allows; D1's slot ratio 0.32, within its half; every block clean [inferred from measured; measured].
- **The scenes without a load** measured lower than in 7.17 at every count, on both renderers: Path R's `r_us` 214 / 99.5 / 46 µs at 80 / 30 / 8 Ragers against 249.5 / 119.5 / 53, the world markers' `total_us` 2,710.5 / 1,196.5 / 443.5 against 2,887.5 / 1,373.5 / 491.5 [measured]. At 80 Ragers Path R's is 35.5 µs lower (update 29.5, draw 6), but R-24's run with every indicator off, whose lane is empty, is 28 µs lower too (207 against 235), so most of it lies outside the lane, in a session whose forced-visible frames ran shorter on both renderers (6.48 against 6.96 ms with Path R and no load) [inferred from measured].
- **Totals:** Path R's `total_us` is 0.32 of the world markers' with `free4` and 0.37 with `free6`, and its grid adds 0.63 and 0.62 of what theirs adds (0.32, 0.36, 0.63 and 0.59 in 7.17) [inferred from measured]. Path R's draw per icon in (a): 0.77 / 0.73 / 0.84 µs at 80 / 30 / 8 Ragers (0.82 / 0.75 / 0.88 in 7.17) [inferred from measured].

**R-24, indicators off**: as in 7.17, `free4` on 80 fresh Ragers, Path R alone (two blocks a run), forced visible, the display modes at their defaults, the settings changed between runs [measured]:

| Settings | `r_us` | Lane | Polls a frame | Grid a frame | `r_status_only` | Frame | 7.17: `r_us` |
|---|---:|---:|---:|---|---:|---:|---:|
| Both categories on | 1,363.5 | 80 | 5.77 | 80 records, 320 icons, 240 texts, 400 glyphs | 80 | 7.12 ms | 1,465.5 |
| **Show DoTs** off | 1,377.5 | 80 | 5.95 | the same (`free4` is debuffs only) | 80 | 7.37 ms | 1,451.0 |
| **Show Debuffs** off | 236.5 | 80 | 5.22 | none | 0 | 6.52 ms | 277.0 |
| Both on, every kind's toggle off | 207.0 | 0 | 0 | none | 0 | 6.54 ms | 235.0 |

- With every indicator off Path R makes no poll, its lane is empty and it takes 207 µs, under R-03's 231-232 for the same 80 bars and under this session's R-21 scene without a load (214 µs, whose indicators were on and polled idle): D1's first criterion holds [measured]. With one category off the other's slots stay. With the debuffs off and the DoTs on Path R still polls every Rager for DoTs: 29.5 µs above every indicator off, against 42 in 7.17 (update +26 µs at 5.22 polls a frame, about 5.0 µs a poll with the lane's tick, against 5.7) [inferred from measured]; the 12.5 µs less is about R-20's saving at 80 Ragers [inferred].
- Every block: `late`, `skipped_gone`, `adds` and `health_changes` 0, KB a frame median 0 (at most 0.03); the harness's visits allocate 3.1 KB each, outside the timed sections [measured].

**R-22, DoTs**: as in 7.17, the `dots` load on 80 fresh Ragers the harness makes unkillable, R2's texts off, the indicators on, forced visible, the display modes at their defaults; pattern r m m r r m m r, then the same with **DoT numbers only** on the same Ragers [measured]:

| Run | Grid a frame: records, icons, texts, glyphs | Path R `r_us` (update, draw) | Path R `total_us` | World markers `total_us` (update, draw) | Frame, Path R / world markers | Polls a frame, Path R / world markers | 7.17: Path R `r_us` / `total_us` / world markers |
|---|---|---|---|---|---|---|---|
| `dots` | 80, 480, 400, 400 | 1,810.5 (137.5, 1,675) | 1,920.5 | 5,089.5 (589.5, 4,448.5) | 8.38 / 11.87 ms | 6.81 / 9.57 | 1,907 / 2,023 / 5,460 |
| **DoT numbers only** | 80, 80, 400, 400 | 1,591.0 (137.5, 1,418.5) | 1,703.0 | 4,737.0 (629.5, 4,045) | 8.22 / 11.51 ms | 6.64 / 9.33 | 1,699.5 / 1,822.5 / 4,977 |

- **The warm-up** ran three times instead of once: the script's check of `status_load.health_quiet_s` missed the run's record phase and started it again. The first warm-up's last block already had 22.2 s, above 2; its first block had 73 health changes, every later warm-up block none [measured].
- In the measured runs every block had `health_changes` 0, `adds` 0 (the first block's too), `late` 0 and `skipped_gone` 0, KB a frame median 0 (at most 0.03) [measured].
- **The DoT ticks' death reports:** Path R reads 7.96 a frame (`r_status_per_frame.reports`; the ring 7.98), the ring 11.18 in the world markers' blocks, with their longer frames (8.9 and 12.4 in 7.17) [measured].
- Path R's `total_us` is 0.38 of the world markers' with `dots` and 0.36 with the numbers only (0.37 in both in 7.17); its draw is 3.8 % and 6.0 % under 7.17's. The 400 more icons of `dots` cost (1,675 − 1,418.5) / 400 ≈ 0.64 µs each of Path R's draw, if the texts cost the same in both runs (0.58 in 7.17) [inferred from measured].
- **The numbers' colours** with **DoT numbers only** were not looked at in this session; R3's session found them in each DoT's colour, the same on both renderers, in R-26's screenshots on `1d94c6a` (7.17), and the array changed no draw code (7.20) [measured, screenshots; source].
- After the runs the 80 Ragers were still unkillable, their DoTs running; 25 s later none was, the harness had made all 80 killable again, and they were despawned. No Rager was killed [runtime].

**R-25, allocation**: `free6` on 30 fresh Ragers, R2's texts off as in this session's other rows, not forced visible, Path R against Healthbars off, ABBA, 8 + 8 blocks [measured]. Path R `r_us` 672.5 µs (update 56, draw 616), 767.0 in all, with 30 records, 180 icons, 150 texts and 240 glyphs a frame and no label, every Rager shown through its indicators alone; KB a frame median 0 in each of the 8 Path R blocks, at most 0.03; `gc_ms` at most 2.23; frames of 6.13-6.19 ms; 1.85 polls a frame; `late`, `adds`, `skipped_gone` and `health_changes` 0; the visits allocate 3.9 KB each, outside the timed sections. With Healthbars off the game's own Psykhanium bars allocate 8.44 KB a frame. 7.17's run, 895 µs, had the defaults with 30 labels; without them this run is about R-21's (c) at 30 Ragers in this session (`r_us` 678.0) [inferred from measured].

**R-25, toggles**: in a run whose blocks are not used, with the same load, the same changes as in 7.17 (each kind's toggle, each category for the Rager, **DoT numbers only**, the DoT and debuff text sizes, the Rager's **Show Info Label** and **Psykhanium Healthbar Behavior**, each off and on again), Path R's counters read 2 s after each, 43 reads with the first [measured]. Records, icons, texts, glyphs, the lane, `r_status_only` and the bars drawn equal 7.17's at every step: a debuff kind off took its slot out (180 → 150 icons) and back on put it back; **Show Debuffs** off emptied the grid while the lane stayed at 30 (the DoTs still polled); the DoT kinds, **Show DoTs** and **DoT numbers only** changed nothing, as `free6` carries no DoT. The labels drawn differ: none at any step here but **Psykhanium Healthbar Behavior** `Full Healthbars debug display`, which drew 30, where 7.17 had 30 at every step but the Rager's **Show Info Label** off [measured]. This session's scene keeps the labels off: the acceptance scene's step 4 turns the global **Show info label** off and sets **Psykhanium Healthbar Behavior** to `Use normal breed settings`, and Path R draws a label only with that global switch on or with the debug display, which shows every feature (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:1118, 1427`, `a7da46b`) [source]; R3's session ran R-25 with the defaults, the label on. So the Rager's **Show Info Label** had no label to take out here, and its check rests on 7.17 [inferred]. The label rows' move by 20 UI units was not checked: it needs a screenshot.

**Not run in this session:** R-23 (it needs a screen recording), a look at R-22's DoT numbers' colours, R-25's label switch (no label with the scene's settings, above) and its hands-on parts (the slider drags and R-07's kills by hand), R-26 and R-16. The regression tests record R-20 to R-25.

**Runtime:** the console log since the restart holds no script error and no Healthbars line but INFO lines; so does the first part's, the crash being the engine's [runtime].

**What the session means**; the maintainer accepted the indicators' idle cost for D2 on 2026-12-20, with nothing more optimized for it, and chose R4 as the next step:

- **The array** took about 11 µs a frame off the indicators' idle cost at 80 Ragers, within the 8-12 expected (7.20) [measured; expected]: they add 15 µs at 78 Ragers, and their cost per tracked Rager halved, about 0.14 µs against 0.29 in R3's session, while the part per frame stayed at about 3.8-3.9 µs [inferred from measured].
- **D2's trigger** (idle polls above about 10 µs at 80 Ragers) is still met: 15 µs at 78 Ragers, polls and lane together [measured]. The maintainer accepted that cost on 2026-12-20, about 15.4 µs scaled to 80, with nothing more optimized for it: the options for the cold reads left, which 7.19 found (modernization plan, "R3 status", "The poll lane's timers in one array", "Not built"), stay not built.
- **D1**, against its three criteria: nothing when off holds (R-20 with the indicators off 11 µs at 78 Ragers, R1's idle; R-24 with every kind off 207 µs, no poll and an empty lane) [measured]; Path R's own part of a slot is 0.32 of the world markers', within the half; its Lua per text above the text call is about 0.47-0.53 µs (0.53 the text's own part, 0.47 after `Vector3` and `Color`), about at D1's 0.5 µs and resolved neither from it nor from 7.17's 0.56-0.62 (the fit's standard error for a text 0.18), well within the about 0.95 µs that the overrun the maintainer accepted allows [inferred from measured: R-21's fit].
- **The grid** costs as in R3's session: the array changed no draw code, and R-21's and R-22's draws measured 1.6-6 % under 7.17's, in a session whose forced-visible runs were a little cheaper on both renderers [measured; inferred].
- **Frame generation** halves the game's own frame rate here and with it doubles every per-frame cost that scales with time, such as the 0.1 s polls; timed runs need it off, with `frame_ms` checked in a short run first (`tests/Healthbars/bench/README.md`) [measured; inferred].
- **Totals**, reported, not gated: `free4`'s grid on 80 forced-visible bars adds 1,137.5 µs to Path R's `total_us` and 1,793 to the world markers' (R-21); with `dots` Path R takes 1,920.5 µs in all and the world markers 5,089.5 (R-22) [measured].

### 7.22 R4: Path R the only overhead renderer, offline

R4 (modernization plan, "R4 status") made Path R the only overhead renderer, from a fresh game start, and removed the world-marker template, its glue in `Healthbars.lua` and the renderer switch; the rest of `HealthbarMarker.lua` became `HealthbarsCore.lua`, unchanged. Fourteen commits, `a442bca` to `a0ddcec`, each checked offline with LuaJIT 2.1 and the JIT off, game source 1.14.3. Its in-game session is 7.23.

**What R4 changes in the cost** [inferred]: nothing in Path R's. It changes no code of Path R's records, draw, numbers, line of sight or element, or of the status engine and layout (their stripped bytecode equals `998ccc2`'s; modernization plan, "R4 status", S9), and of `HealthbarsRuntime.lua` only the two renderer checks, which run when a HUD validates and creates the element and at the HUD-created check, not per frame. What every player stops paying is the world markers' work for Healthbars' markers in every frame (3.1-3.3, 7.2, 7.4) and, on a client with damage numbers on, the attack-report hook (3.7); Path R's cost in their place is what 7.10, 7.16, 7.17 and 7.21 measured on the host [measured]. Path R's cost on a client has not been measured.

**The gate** [measured, offline]: at every R4 commit and review fix the offline bench recorded the same set with `record.lua` and `polls.lua`, heavy fight, 600 frames after 600 warm-up, `renderer=r` named on every line so that the same command lines run before and after the default changed. The baseline was recorded on `54bc53b`, whose code is `998ccc2`'s.

| Files | Compared with | Result |
|---|---|---|
| Path R's 14 draw-call recordings: `bars`, `debuffs`, `full`, `full_alt`, `text`, `text_alt`, `status`, `status_alt`; `debuffs`, `full`, `status`, `status_alt` at `schedule=legacy`; `text` and `status` with `peer=client reports=full` | `998ccc2`'s | byte-identical at every commit |
| The boss bars' 4 recordings, drawn with Path R: `debuffs` with `boss=6`, `boss=7`, `boss=6 marks=3` and `boss=2 occupant=compass` | `998ccc2`'s | byte-identical at every commit |
| `polls.lua`'s 4 files: `status` and `debuffs` at both schedules, `los=assume_clear` | `998ccc2`'s | byte-identical at every commit |
| The 22 result lines | `998ccc2`'s at R4-1, R4-1's from R4-2 on | equal outside the timing fields; R4-1's bench adds `boss_writes` and `boss_shrinks` to Path R's boss lines, as it reads the boss counters through Path R's runtime |
| The world markers' 12 recordings and 4 poll files, `renderer=markers` | `998ccc2`'s | byte-identical up to R4-3; from R4-4 on the tree has no world markers to record |

At R4-3 `heavy bars 600` without `renderer=` also gave Path R's `bars` recording byte for byte, as Path R had become the default. R4 took no timing runs: with the same draw calls, the code Path R runs every frame (its records, draw, numbers, line of sight, element, status engine and layout, and of its runtime all but the two renderer checks, which do not run per frame) is the code it was before (modernization plan, "R4 status", S9) [inferred].

**The bench after R4** [source]: on this branch it measures Path R only. Without `renderer=` a tree with Path R's runtime and no renderer switch draws with Path R, and `renderer=markers` is refused there; the world markers' numbers in 7.9 and earlier stay those of their builds, and a comparison with them runs against an older tree (`scripts/bench/healthbars/README.md`, "Path R against an older tree"). `parity.lua` checks Path R's draw against the game's world-marker element with `998ccc2`'s frozen marker file as its oracle (`--oracle`): bars, texts and grid with 0 differences at every R4 commit (`tests/Healthbars/test_draw.lua`) [measured, offline].

**Expected in the game** [expected]: R-03 as on the earlier builds, about 207-232 µs for 80 forced-visible bars and about 11 µs idle, which R4's session measured again: 218 and 12 µs (7.23). Path R's cost on a client was to be measured there too (R-04, PF-16); that needs a second player and moved to the plan's session D2.

### 7.23 R4 in the game (2026-12-20)

2026-12-20, R4's session (regression tests, "R4's session"), on `f902fb5`'s mod files, whose code is `9868c35`'s (R4-7 and R4-8 changed only comments, test titles and documents), installed byte-identical to the commit with `HealthbarMarker.lua` removed and `HealthbarsCore.lua` added, the game started fresh on them; the in-game harness at `f902fb5`; Darktide 1.14.3 (Steam build 27321032); LuaJIT 2.1.1771479498, JIT off [runtime]. The timed runs: DMF, Healthbars and LuaExec plus one mod unrelated to enemy healthbars, the Psykhanium as host with its own enemy loop stopped, 2560×1440, HUD scale 100 %. Frame generation (7.21) was on at the start; the tester turned it off before the timed runs, and a short idle run then gave `frame_ms` 6.88 ms [runtime, measured]. Settings applied by the harness and restored, after which the settings file matched the tester's own [runtime]. Every µs value is the median of the blocks' medians, as in 7.17; Path R's cost is its own update and draw, `r_us`, as since checkpoint B (7.10, and below).

**R-03 and PF-04's Path R part**: 80, 30 and 8 fresh Ragers 10-20 m ahead, healthbar only, nothing damaged and no hits; Path R against `{ enabled = false }`, ABBA, 8 + 8 blocks of 300 frames, 60 dropped; forced visible (`visible = true`), idle, and Path R's floor (`visible = true, sleep = true`), as `tests/Healthbars/bench/README.md` describes under "Protocol: Path R (R1 gate)", without the world markers' step [measured]:

| Ragers | Forced visible: `r_us` (update, draw) | Its block medians | Per drawn bar | Idle: `r_us` (update, draw) | Floor: `r_us` (update, draw) | Frame: forced visible / idle / floor |
|---:|---|---|---:|---|---|---|
| 80 | **218** (79, 138) | 215-220 | 2.75-2.84 | **12** (11, 1) | 77.5 (76.5, 1) | 7.01 / 6.90 / 6.91 ms |
| 30 | 92 (31, 61) | 92-94 | 3.08-3.15 | 10 (9, 1) | 35 (34, 1) | 6.39 / 6.37 / 6.37 ms |
| 8 | 40 (13, 27) | 40-41 | 5.00-5.17 | 7 (6, 1) | 15 (14, 1) | 6.34 / 6.35 / 6.35 ms |

- Every forced-visible frame drew all its bars (80, 30 and 8), so no block needed `los_clear`; KB a frame median 0 in every Path R block, at most 0.03 [measured].
- **The targets** (section 1; the acceptance scene is idle): 12 µs at 80 Ragers against 250 (stretch 100), 10 at 30 against 100 (40), 7 at 8 against 30 (15): every target and stretch met [measured]. The R1 gate (R-03): 218 µs with 80 bars forced visible, under its 250 µs, not under its 100 µs stretch [measured]. PF-04: the 12 µs idle are 99.8 % below 26.10.24's 6,129 µs at checkpoint A (7.2) [inferred from measured]. The regression tests record the three targets in PF-04, PF-03 and PF-02.
- **Against the earlier builds** [measured]: forced visible at 80 Ragers 218 µs, against R2's session's 231 (`b3a3e78`'s mod files, update 83.5, draw 147; 7.16) and 232 after R1's optimizations (`8ea556e`, 7.10); 7.21's forced-visible runs on `a7da46b`'s mod files took 207 µs with every indicator off (R-24) and 214 / 99.5 / 46 at 80 / 30 / 8 Ragers with the Rager's indicators on and polled idle (R-21's scene without a load). Per drawn bar at 80 Ragers 2.75-2.84 µs, against R2's 2.92-3.06. Idle 12 / 10 / 7 µs, against 7.17's 12 / 10 / 7 and 7.21's 11 / 9 / 6, both with the indicators off. R4 changed none of the code Path R runs per frame (7.22), and at 80 Ragers forced visible and in the idle scenes these numbers lie within those sessions' spread, so R4 left Path R's cost where it was [inferred from measured]. Forced visible at 30 and 8 Ragers with the healthbar only has no earlier in-game number: 92 and 40 µs lie below 7.21's 99.5 and 46, which had the Rager's indicators on and polled [measured].
- **The floor**, every record updated and nothing drawn: 77.5 µs at 80 Ragers, about 1 µs a record and frame; it was last measured at checkpoint B, 131 µs before R1's optimizations (`761a85c`, 7.10) [measured; inferred from measured].
- **The cost per drawn bar** falls with more bars, from 5.0-5.17 µs at 8 Ragers to 2.75-2.84 at 80, as the part of Path R's frame that does not grow with the bars spreads over more of them [inferred from measured].

**The Healthbars-off blocks** [measured; inferred]: their `total_us` medians were 1,556-1,771 µs at 80 Ragers, 645.5-693 at 30 and 241-267 at 8 (one per run), with 22.5, 8.44 and 2.25 KB a frame, about 0.28 KB per Rager. That is not a cost of Healthbars: with Healthbars off the game's own Psykhanium bars come back on the harness's Ragers, and the world-marker element draws them, as at checkpoint B, where they cost about 1.8 ms and 22.5 KB a frame at 80 Ragers (7.10). So nothing is subtracted from Path R's `r_us`.

**Mission 2, as host, informative** [measured]: in a Mission Board mission the tester hosted with a solo-play mod in the first game session, so with DMF, Healthbars, LuaExec, one mod unrelated to enemy healthbars and the solo-play mod loaded, with the three text settings on (damage numbers, DPS report and info label), a passive capture of 12 blocks of 1,500 frames while the tester fought. Path R's `r_us` reached 272 µs as the median of its busiest block, which drew 7.5 bars and 47.5 texts a frame on average; KB a frame median 0 in every block. A fight by hand as host, not a bench scene: it gates nothing and says nothing about a client's cost [inferred].

**Not measured in this session:** Path R's cost on a client (R-04, PF-16): a private mission needs a strike team of at least two players, so no client mission ran (regression tests, R-04), and the rows move to the plan's session D2. UIThrottle's R-05 and CMP-08, optional, did not run.

**Runtime:** the first game session's log holds no script error and no crash, and of Healthbars only INFO lines; the second's no script error, no crash and no Healthbars error or warning [runtime].

**What the session means:**

- R4's build passes the R1 gate in the game, 218 µs for 80 forced-visible bars, and meets every idle target and stretch, 12 / 10 / 7 µs at 80 / 30 / 8 Ragers [measured]: what 7.22 expected, about 207-232 and about 11 µs [expected; measured].
- Against the world markers as checkpoint A measured them at 80 Ragers, 26.10.24's 6,129 µs idle and 5,936 forced visible and #352's 1,928 and 2,681 (7.2, 7.4), Path R on R4's build takes 12 and 218 µs on the host [measured].
- Path R's cost on a client is still unmeasured, so R4's changelog line keeps to what was measured (modernization plan, "R4 status", D6).

### 7.24 Increment 13: Sanctification's engine-only cost (offline)

Increment 13 (modernization plan, "Increment 13 status") added Sanctification, the Sister Novitiate's `holy` buff, as a 16th entry of the status registry, after Phosphor Burn, on by default (decision D5): four commits, `4ff2c9e` to `b1048ed`, the code as at `db47550`. Its cost is measured here offline, with the status engine alone, on 2026-12-21: LuaJIT 2.1.1720049189 with the JIT off (`luajit -joff`), on one PC. Its cost rows in the game ran with increment 14's (below, 7.27).

**What a poll does with it** [source]: the entry reads `holy` by its name alone (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:170-177`, inc13). With its switch off (and no full debug) the resolution leaves it out of every combo's entry list and `holy` out of every route (`Status.refresh`, :1037-1039, 1090-1136), so a poll that meets `holy` finds no route for it, as before increment 13 (the route lookup, :1962). With it on, a poll of an enemy that carries buffs walks one more entry in a combo with DoTs (the entry loop, :2057-2103), while an enemy with nothing on it takes the short path, which runs only the provider entries (:1881-1928), so nothing more. With `holy` carried a poll also takes the route hit, its stamp and stack count (:1962-2026), the stacks rule's sum over one source (`combine`, :1422), in Time (s) a multiply by the 1 s (`min_time`, :1382-1387), and `commit` meets one more active entry (:1634).

**Method** [measured, offline]: a script outside the repository builds the engine as the unit tests do (`tests/Healthbars/support/status_engine.lua`: `HealthbarsStatus.lua` in its own environment, the mod's default settings, the tests' buff template fixture) and polls 7.11's heaviest enemy: a Flak gunner with the twelve templates, 11 of them tracked, of the indicators' allocation test in `tests/Healthbars/test_status.lua`, each added twice through the tests' stand-in buff extension, with its raw fields and nothing expiring: 13 buffs (`taunted`, which does not stack, twice), 10 indicators active. The `holy` cases add 8 stacks of `holy`. Each poll is `Status.poll` with combo 3 (DoTs and debuffs shown; Stagger off, its default) on a steady state, so nothing changes after the first poll. A run times 200,000 polls of one case. A process makes each case's engine, its own copy of the file, and times 7 runs of every case, rotating their order; 5 processes, each making the cases in another order. `720294c`'s `HealthbarsStatus.lua`, the engine before increment 13, runs beside the current one in the same processes. A case's time below is the median of the five processes' medians; a difference is the median of the 35 runs' differences, each run timing its cases back to back. Bytecodes come from a count hook on every instruction of one poll, allocation from `collectgarbage("count")` around 1,000 polls with the collector stopped, in every process. The loop and the call take about 10 ns of each time.

| 7.11's heaviest enemy, one poll | ns | The five processes' medians | Bytecodes | Buffs scanned | Entries walked | Bytes per 1,000 polls |
|---|---:|---|---:|---:|---:|---:|
| `720294c`'s engine, no `holy` | 2,630 | 2,620-2,645 | 1,731 | 13 | 14 | 0 |
| `720294c`'s engine, `holy` at 8 stacks | 2,710 | 2,640-2,750 | 1,745 | 14 | 14 | 0 |
| Switch off, no `holy` | 2,625 | 2,615-2,705 | 1,731 | 13 | 14 | 0 |
| Switch off, `holy` at 8 stacks | 2,665 | 2,655-2,700 | 1,745 | 14 | 14 | 0 |
| **Switch on (the default), no `holy`** | **2,650** | 2,610-2,720 | **1,745** | 13 | 15 | 0 |
| **Switch on, `holy` at 8 stacks, `Stacks`** | **2,875** | 2,805-2,910 | **1,851** | 14 | 15 | 0 |

| Difference, per poll | ns: median of 35 runs (their middle half) | Bytecodes |
|---|---:|---:|
| Switch off against `720294c`, no `holy` | +5 (−10 to +40) | 0 |
| Switch off against `720294c`, `holy` carried | −35 (−75 to +20) | 0 |
| Switch on against off, no `holy` | +10 (−5 to +50) | +14 |
| `holy` carried against not, switch on | +205 (+180 to +245) | +106 |
| **Switch on with `holy` against switch off without** | **+250 (+210 to +260)** | **+120** |
| `holy` carried against not, switch off | +35 (+5 to +55) | +14 |

- **Switched off it costs nothing:** a poll runs `720294c`'s bytecodes one for one, with or without `holy` on the enemy, and the times differ by less than the runs' spread [measured, offline]. The unit tests hold the same over 3,000 random steps against a registry without the entry: states, results, provider calls, counters and the entries a poll walks (`tests/Healthbars/test_status.lua`, S3; modernization plan, "Increment 13 status").
- **Switched on, nothing Sanctified:** 14 bytecodes more per poll of an enemy that carries buffs, the one more entry in the loop; at about 1.5 ns a bytecode here (2,630 ns for 1,731) about 20 ns, which the runs do not resolve (+10 ns, the middle half −5 to +50) [measured, offline; inferred].
- **`holy` carried:** about 205-250 ns more per poll, about 8-9.5 % of this enemy's poll: 106 bytecodes over the switch on without it, 120 over the switch off [measured, offline]. With the switch off a carried `holy` costs what it did before increment 13: one more buff in the scan, 14 bytecodes, a route miss.
- **`Time (s)`** instead of `Stacks`, with `holy` carried: 15 bytecodes more, the multiply and the time it writes. In three processes of their own (the two cases only, 7 runs of 200,000 polls each) the processes' median differences were −230, −20 and +55 ns, so not resolved [measured, offline]. Increment 14 replaced the multiply with the timer model's read (7.25).
- **No allocation:** 0 bytes per 1,000 polls in every case and every process [measured, offline].
- **The spread:** the same case ran up to about 4 % apart from one process to another, and once 7 % (the `Stacks` case in one of the `Time (s)` processes, through all its runs), as each process lays its copies of the engine out in memory its own way [measured, offline; inferred]. Differences below about 50 ns are therefore not resolved; the bytecodes, which do not vary, carry those cases.

**Results unchanged** [measured, offline]: at `90a70e5` and `db47550`, the commits that change files under `Healthbars/` or `scripts/bench/`, R4's gate set (7.22's 18 draw-call recordings and `polls.lua`'s 4 files) was byte-identical to `720294c`'s, every result line equal outside its timing fields. The bench's fights carry no `holy`, and its bosses at most 6 effect types, so neither the entry nor 13-2's kept left end changes a draw call there (7.9). `parity.lua --grid`, which compares Path R's grid with the game's world-marker element, now draws 7 DoTs: 35,990 icons, 32,225 texts and 97,023 draw calls, against 34,451, 30,142 and 93,401 without `holy` (`tests/Healthbars/test_draw.lua`).

**What it means in the game** [expected]: the game ran Lua at about a third of the offline speed (7.10), and R3's session put a carried buff at about 0.7-1.3 µs per poll (section 6, "R3 cost model", "Polls"). So a poll of a Sanctified enemy costs about 0.75-1.3 µs more: at 144 fps, with every enemy polled every 0.1 s, about 0.05-0.09 µs a frame per Sanctified enemy, plus its icon and number where they show, as for any DoT. With the switch on, an enemy with other buffs pays about 0.03-0.1 µs more per poll, about 0.2-0.6 µs a frame with 80 of them at 144 fps; an enemy with nothing on it pays nothing. R-20's runs spread over about 1 µs (regression tests), so only many Sanctified enemies at once would show there. 7.19 to 7.21 found the indicators' idle cost in the game in cold reads of per-enemy tables, which these runs do not see: the switch's one more entry reads the engine's per-entry arrays that the loop reads for the other entries anyway, and a carried `holy` is one more buff for the scan, read like any other [inferred].

**D5's case** [inferred from measured]: Sanctification is on by default, so a player who had turned every DoT off gets it, and its polls, back until they turn it off. With every indicator off Path R makes no poll and its lane is empty (R-24, 7.21), and the boss bars poll nothing (`Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua:705`, inc13). With Sanctification on, every enemy whose settings show DoTs joins the poll lane again (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:1754, 1911`, inc13) and the boss bars poll again: idle, about what the indicators add in R-20, 15 µs a frame at 78 Ragers (7.21); on enemies with buffs, about what R-24 measured with only the DoTs on, 29.5 µs above every indicator off at 80 forced-visible Ragers with the `free4` load (7.21). A player who turned off only every DoT gets polls back only for the enemies whose settings show DoTs but no debuffs.

**In the game** (7.27) [measured]: these rows ran in increment 14's sessions, as increment 14 changes the same poll and text path (decision D6); increment 13's own session (2026-12-21) took no timings.
- **Shown** (PF-07, 7.5): on 30 forced-visible Ragers with `dots7`, Sanctification's icon and number add 85.5 µs a frame, about 2.9 a Rager; 83.2 of it is draw, and the update's 2.0 is little more than the 1.5 between two runs with the same settings.
- **Nothing Sanctified** (R-20): with Sanctification on, as by default, the indicators add 15 µs at 80 idle Ragers, what they added at 78 before it (7.21).
- **D5's case** (R-24): with only Sanctification on, 80 forced-visible Ragers with `free4` take 20 µs more than with every kind off, at 8.5 polls a frame; with **Show DoTs** off as well there is no poll, and nothing is added.
- **Allocation**: a median of 0 KB a frame, with Sanctification on (R-25) and off (R-24, PF-07).

### 7.25 Increment 14: the timer model's engine-only cost, offline

Increment 14 (modernization plan, "Increment 14 status") gave `Time (s)` a timer model (#157) and offers it for Bleed, Burn, Toxin and Warpfire as well (#159). This section measures the status engine alone, by 7.24's method, on 2026-12-22, with LuaJIT 2.1.1720049189 and the JIT off, on the same PC. It compares three engines: `db47550`'s, before the increment; `fd96d37`'s, the model before its cost cuts; and `f463c54`'s, with the four cuts of 7.26.

**What a poll does with it** [source]:
- **Outside `Time (s)`, nothing new.** The scan reads a source's time only for an entry that shows its time (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:1050-1063, 2740-2745`, inc14), and `combine` asks for an entry's time only then (:2342). An enemy with nothing on it takes the short path, which runs only Stagger (:2603-2676). Stagger's time, its default display, does not come from the model; its text costs one comparison more (:2060-2067).
- **In `Time (s)`**, `read_time` (:564-740) reads each timed buff's progress and duration, then follows the peer's rules. A host's window is the two multiplied. A host's drain also reads the buff's start and next tick, and the gameplay clock once per poll. A client's copy is compared with its silent point, and a drain becomes an estimate.
- `combine_time` (:746-939) then takes the entry's time from its sources. For a client's drain it also runs the stall counter.

**Method** [measured, offline]: 7.24's, with these differences.
- The three engines run in the same processes, on `f463c54`'s test support: 7 processes, one after another, each on one core at high priority. A run times 100,000 polls of one case; each process times 7 runs of every case, rotating their order, and makes the cases in an order of its own.
- The enemy is 7.11's Flak gunner. For the `Time (s)` cases it also carries `holy` at 8 stacks, Phosphor Burn, and Thunderstrike's debuff at 2, so that each of the eleven entries with `Time (s)` has a source.
- The state is steady: the clock and every buff's progress stand still. In the tails every drain's progress is 0.
- `db47550`'s and `fd96d37`'s engines call the stand-in buffs' methods, which count their calls; `f463c54`'s calls none. Part of the difference between them is therefore the stand-in's. 7.26 measures the cuts on buffs built as the game's.

| One poll: ns (the seven processes' medians), bytecodes | `db47550` | `fd96d37` | `f463c54` |
|---|---:|---:|---:|
| A. The defaults, 7.11's enemy | 2,720 (2,620-2,745), 1,747 | 2,670 (2,620-2,710), 1,747 | 2,700 (2,615-2,720), 1,747 |
| A. The defaults, with the three added buffs | 3,240 (3,215-3,310), 2,078 | 3,225 (3,170-3,350), 2,078 | 3,250 (3,160-3,350), 2,078 |
| F. The seven entries that had `Time (s)` before, host | 4,195 (4,155-4,255), 2,560 | 5,245 (5,130-5,710), 3,159 | 4,420 (4,360-4,465), 2,814 |
| C. All eleven in `Time (s)`, host | — | 6,255 (6,190-6,765), 3,819 | **5,085** (5,030-5,425), **3,291** |
| D. All eleven, client | — | 6,715 (6,400-7,070), 3,866 | **5,360** (5,215-5,740), **3,395** |
| E. All eleven, every drain in its tail, host | — | 6,350 (6,235-6,485), 3,823 | 5,110 (5,095-5,430), 3,295 |
| E. The same, client | — | 6,545 (6,430-7,040), 3,925 | 5,390 (5,325-5,535), 3,454 |
| G. Nothing on the enemy, all in `Time (s)` | 82, 60 | 83, 60 | 83, 60 |

| B. One entry in `Time (s)`, host, against the defaults with the three added buffs: ns, bytecodes | `fd96d37` | `f463c54` |
|---|---:|---:|
| Bleed, Chordclaw Bleed, Burn, Phosphor Burn, Sanctification, Warpfire (one source each) | +400 to +485, +183 to +189 | +260 to +315, +134 to +140 |
| Toxin (four sources, one on this enemy) | +470, +205 | +340, +169 |
| Brittleness (several sources, one on this enemy) | +400, +191 | +230, +155 |
| Skullcrusher, Thunderstrike, Empyric Shock (one source each, a window) | +320 to +340, +145 | +120 to +170, +91 |

All of the following is [measured, offline]:
- **Players who never pick `Time (s)` pay nothing:** with the defaults a poll runs `db47550`'s bytecodes one for one on both builds, and the times differ by less than the runs' spread (medians −1 to −41 ns). An enemy with nothing on it runs the same 60 bytecodes with every display in `Time (s)`.
- **The old `Time (s)` modes cost more than before:** with the same seven entries, `fd96d37` took about 1,070 ns more per poll than `db47550` (599 bytecodes). `f463c54` takes about 220 ns more (254 bytecodes).
- **All eleven on a host:** about 1,870 ns over the defaults (1,213 bytecodes), about 170 ns per entry; before the cuts about 3,050 (1,741).
- **A client's rules** take 104 bytecodes more than a host's with all eleven. The time, about 265 ns more (middle half +100 to +605), is not well resolved.
- **A drain's tail** costs 4 bytecodes more than its window on a host and 59 more on a client. It is the same at 2 and at 18 stacks, as the time comes from a formula, not from a loop over the stacks. While a client's stall counters run down, a poll takes at most 5 bytecodes more than at their end.
- **No allocation:** 0 bytes per 1,000 polls with the collector stopped, in every case and process. A state has two more arrays (the stall counters), made with it: about 3.2 KB instead of 2.8.
- **The spread:** the same case ran 2-11 % apart from one process to another, typically 5 %, and once 21 % (Burn alone on `fd96d37`). Differences below about 100 ns are not resolved; the bytecodes carry those.

### 7.26 Increment 14: the cost per timed poll and the four cost cuts, offline

The cost cuts were built because the first in-game session's cost rows were over their bounds. This section gives the cost of a timed poll before them (`fd96d37`) and with them (`f463c54`), under the loads the game's cost rows use, then what each cut does.

**Method** [measured, offline]: 2026-12-22, LuaJIT with the JIT off, 7.25's PC and process settings.
- 80 Ragers carry the harness's `free6` or `dots7` load (`tests/Healthbars/bench/hb_bench.lua:747-771`), refreshed at the load's own pace. Eight of them poll per frame of 10 ms. The clock and the buffs' progress and ticks move between the frames, untimed.
- The buffs, their classes and the time manager are built as the game's: the fields and methods of `scripts/extension_systems/buff/buffs/buff.lua` and `interval_buff.lua`, and of `scripts/foundation/managers/time/time_manager.lua` and `timer.lua` (1.14.3). Each build uses its own `HealthbarsCore.lua` clock.
- The polls and the slot rewrites they ask for are timed apart. 10 processes, one after another, 7 runs of 16,000 polls a case, both builds in each process.

**The cost per timed poll**, which R-27's bound cites (regression tests), is a poll with every display in `Time (s)` less a poll of the same enemies with the defaults:

| 80 Ragers, every display in `Time (s)` against the defaults: ns per poll (the processes' medians) | `fd96d37`, the poll | `fd96d37`, with its rewrites | `f463c54`, the poll | `f463c54`, with its rewrites | 3 × `f463c54`'s poll |
|---|---:|---:|---:|---:|---:|
| `dots7`, host, against the defaults with Phosphor Burn in `Time (s)` | +1,265 (1,135-1,375) | +2,185 | **+820** (770-885) | +1,200 | 2.5 µs |
| `dots7`, host, against the mod's defaults (Phosphor Burn as Icon only) | +1,880 (1,785-1,965) | +3,790 | **+1,120** (965-1,180) | +1,855 | 3.4 µs |
| `dots7`, client, Phosphor Burn in `Time (s)` | +1,560 (1,475-1,635) | +1,560 | **+1,135** (1,070-1,330) | +1,135 | 3.4 µs |
| `dots7`, client, the mod's defaults | +1,945 (1,850-2,025) | +1,945 | **+1,440** (1,395-1,655) | +1,440 | 4.3 µs |
| `free6`, host | +1,255 (1,155-1,335) | +1,650 | **+960** (880-1,480) | +1,165 | 2.9 µs |
| `free6`, client | +1,030 (935-1,185) | +1,030 | **+750** (675-865) | +750 | 2.3 µs |

- **In one range:** with `f463c54` a timed poll costs about 0.8-1.2 µs more than one with the defaults on a host, and about 1.1-1.5 µs more by a client's rules over `dots7`. With `fd96d37` it was about 1.3-1.9 on a host and 1.5-1.9 by a client's rules.
- **Why a range:** mostly the defaults compared with. Phosphor Burn is Icon only by default; a baseline that already has it in `Time (s)` pays for one timed source and, on a host, for the clock, so with `f463c54` the difference is about 300 ns smaller. The PC's load does the rest [inferred]: earlier runs of this bench's first version, against the baseline with Phosphor Burn in `Time (s)`, gave 0.86 and 1.1-1.2 µs on a host and 1.35-1.5 by a client's rules for `f463c54`, and 1.4-1.65 and 1.45-1.6 for `fd96d37`. Their whole polls were slower as well, by up to about a fifth.
- **R-27's bound** is 3 × the poll alone, in the row whose baseline the run had. The poll alone is the stricter reading on a host: R-27's difference also holds the rewrites and the draw of the texts.
- **Whole polls:** `dots7` in `Time (s)` 4,345 → 3,600 ns on a host and 4,410 → 3,900 by a client's rules, `free6` 4,150 → 3,860 and 3,920 → 3,665. With the mod's defaults both builds take the same: about 2,460 ns with `dots7`, 2,875 with `free6`.
- **Rewrites:** the countdowns and the loads' renewals change a text in 0.65 of a host's polls with `dots7` in `Time (s)` (0.31 with only Phosphor Burn's time, none with the mod's defaults) and in 0.10 with `free6`. By a client's rules these held loads show `?` and steady estimates, so nothing is rewritten.
- **One enemy** polled over and over, its state steady (five more processes), gives about the same for `dots7` (+0.98 µs on a host against the baseline with Phosphor Burn's time) and about a third less for `free6` (+0.63).
- **No allocation:** 0 bytes per 1,000 polls and their rewrites, in every case and process.

**The four cuts** [source; measured, offline]. The savings are from the commits' own benches, one enemy polled over and over on buffs built as the game's, unless "here" says this section's. A "poll" has every display in `Time (s)`.

| Cut | What it does | Saving offline |
|---|---|---|
| Texts-only rewrite (`ecfb465`) | When only texts changed since a marker's last full write, as when a countdown reaches its next whole second, the slot cache changes only those texts, a centred debuff's font size and the count of characters. Any other change goes to the full write, which now reads each entry's text and colour once instead of twice (`Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:508-583, 612-682`; `Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:2976-3045`, inc14) | A rewrite 2,580-2,690 → 950-1,040 ns; here, between other work, 2.9-3.1 → 1.1-1.2 µs with `dots7` and 4.0 → 2.1 with `free6`. A full write 3-15 % less |
| Field reads (`a74f112`) | A buff's progress and duration come from the fields that `duration_progress()` and `duration()` return, for the classes `Buff` and `IntervalBuff`. Any other class, a template that changes what the methods return, and a missing field still take the methods (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:585-649, 981-991`, inc14; `scripts/extension_systems/buff/buffs/buff.lua:579-596, 637-648`; `scripts/extension_systems/buff/buffs/interval_buff.lua:50-54`, 1.14.3) | `dots7` about 445 ns a poll on a host, 435 by a client's rules (140 bytecodes); `free6` 145 and 210 (56) |
| The clock (`ff68d65`) | The gameplay time comes from the timer's own field instead of three method calls; without the fields, the methods (`Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua:486-501`, inc14; `scripts/foundation/managers/time/time_manager.lua:40-42, 82-84`; `scripts/foundation/managers/time/timer.lua:37-39`, 1.14.3) | A read 74.5 → 12 ns (here 74 → 14), at most one per poll, only on a host with a drain in `Time (s)` (15 bytecodes) |
| The single-source path (`0fe9aac`, reshaped by `2befc76`) | An entry with one timed source takes its time from that source without the loop over sources: a window on both peers, a drain on a host only. A client's drains keep the loop that runs the stall counter (`Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:757-781, 879-903, 1017-1021`, inc14) | Host: switched on against off in one engine (`0fe9aac`), `dots7` 100-130 ns a poll, `free6` 70-90 (now 57 and 42 bytecodes). Client: `0fe9aac` made these polls 8-14 bytecodes dearer; since `2befc76` `dots7` is back where it was, and `free6` takes 51 bytecodes less than before both |

Together, a poll that finds no text changed went from 2,523 to 2,311 bytecodes with `dots7` on a host and from 2,503 to 2,363 by a client's rules; with `free6` from 2,230 to 2,132 and from 2,220 to 2,113. With the mod's defaults it kept its bytecodes [measured, offline].

**What the recordings gate covers** [measured, offline]: at each cut and at `2befc76`, the last commit that changed the mod, R4's set (7.22) and one more recording, `status_alt` with `peer=client`, stayed byte-identical to `53a69c4`'s, 23 files in all. Counted at `f463c54`, the recordings with indicators reach only the first cut: 12-183 texts-only rewrites in each of the seven counted. They never reach the field reads, the clock's field or the single-source path. The bench's buff templates name no class and give no DoT a duration, its time manager has no timers of its own, and its one effect in `Time (s)`, Brittleness, has several sources. The evidence for those three cuts is elsewhere:
- the unit tests, which hold each path against the methods or the loop it replaces, and pin the source text of the game's methods (`tests/Healthbars/test_status.lua`, `tests/Healthbars/test_audit.lua`; 619 tests at `f463c54`);
- a differential fuzz of the poll against `53a69c4`'s engine: 58,322 polls with 402,354 timed values, host and client, on buffs built as the game's, 0 differences. The write path had its own at the first cut: 469,661 writes, 0 differences.

**In the game** [expected]: these are Lua times on this PC. Darktide's own LuaJIT ran R1's code at about a third of the offline speed (7.10), hence R-27's factor of 3. Reads of per-enemy tables that are no longer in the CPU's caches come on top (7.19-7.21), and a timed poll reads more of each buff than a poll with the defaults; this bench does not show that. In the game on `f463c54` (7.27) the update with `dots7` in `Time (s)` rose by 3.58 µs a poll at 80 Ragers on a host, about three times the +1,200 ns of the poll with its rewrites [measured; inferred]. The whole row also holds the draw of the longer numbers, which this section leaves out, and is over R-27's bound.

### 7.27 Increment 14 in the game (2026-12-21 and 2026-12-22)

Checkpoint D1's cost rows, in two host sessions (regression tests, "Increment 14's sessions"). The first, on 2026-12-21, ran `fd96d37`'s mod files with the in-game harness at `fd96d37`, increment 13's Sanctification parts included. Its `dots7` rows were over their bounds, so the four cost cuts were built (7.26). The second, on 2026-12-22, ran the timer rows again on `f463c54`'s mod files with the harness at `f463c54`; between the two harnesses only the tool that measures glyph widths changed [source].

**Conditions**, the same in both sessions [runtime]: Darktide 1.14.3 (Steam build 27321032), a fresh game start and no reload; DMF, Healthbars and LuaExec plus one mod unrelated to enemy healthbars; the Psykhanium as host with its own enemy loop stopped; 2560×1440, HUD scale 100 %; frame generation off before the first timed run. The harness applied the settings and restored them; afterwards the settings file held the tester's own values plus exactly the four new settings of increments 13 and 14 at their defaults. Neither session's console log has a script error or a Healthbars warning.

**Method** [measured]:
- 80 or 30 Ragers spawned by the harness, healthbars and indicators only, nothing hit; forced visible but for R-20 and R-25. Fresh Ragers for each run, but the `dots7` runs of a row share theirs, after a warm-up run.
- A µs value is Path R's own update and draw (`r_us`), the median of the blocks' medians (300 frames a block); where a configuration ran twice, the mean of the two runs. Update and draw are medians of their own, so they do not add up exactly. Differences are taken before rounding.
- Every timed block was clean: `late`, `skipped_gone`, `adds` and `health_changes` 0, and where bars were forced visible all of them drawn in every frame.
- **The defaults** here are the mod's default displays, but with Phosphor Burn in `Time (s)`: its own default, `Icon only`, draws no text, and this way both sides draw the same number of texts. `Time (s)` is all eleven displays set to it. One earlier pair of `free6` runs of the first session, whose baseline had other displays, is left out.
- **A client's rules** are forced on the host with the harness's `peer`. No figure here comes from a real client.

**The cost rows** [measured], the number after the row's name being the Ragers. Bounds in µs a frame unless they say otherwise. R-27's are 3 × the poll alone in 7.26, in the rows with this baseline and each build's own column. The factor was fixed before the runs, the offline costs were measured after them; an earlier estimate, 4.9-8.3 µs a poll for `dots7`, summed single effects on the older build, and the `dots7` rows are over that too.

| Row | A → B | Mod files | A: `r_us` (update, draw) | B: `r_us` (update, draw) | Polls a frame, A / B | Glyphs a frame, A / B | Frame, A / B | B less A: `r_us` (update, draw) | Bound | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| R-20, 80 | Indicators off → on | `f463c54` | 12.0 (11.0, 1.0) | 27.0 (26.0, 1.0) | 0 / 5.23 | 0 / 0 | 6.42 / 6.47 ms | +15.0 (+15.0, 0) | 16.4 | Passed |
| R-20, 80 | Indicators off → on, longer frames | `fd96d37` | 16.0 (15.0, 1.0) | 40.0 (39.0, 1.0) | 0 / 8.33 | 0 / 0 | 10.36 / 10.36 ms | +24.0 (+24.0, 0) | — | Context (below) |
| R-20, 80 | Defaults → `Time (s)` | `fd96d37` | 28.0 (26.0, 1.0) | 28.0 (27.0, 1.0) | 5.51 / 5.57 | 0 / 0 | 6.86 / 6.88 ms | 0 (+1.0, 0) | equal within the spread | Passed |
| R-20, 80 | Defaults → `Time (s)` | `f463c54` | 27.0 (26.0, 1.0) | 27.0 (26.0, 1.0) | 5.23 / 5.20 | 0 / 0 | 6.47 / 6.46 ms | 0 (0, 0) | equal within the spread | Passed |
| R-24, 80 | Both categories off → every kind off | `fd96d37` | 249.5 (102.5, 145.5) | 250.0 (100.5, 148.0) | 0 / 0 | 0 / 0 | 10.73 / 10.44 ms | +0.5 (−2.0, +2.5) | the bars' time, no poll, empty lane | Passed |
| R-27 `free6`, 80 | Defaults → `Time (s)`, host | `fd96d37` | 1,845.5 (161.8, 1,671.5) | 1,818.8 (184.0, 1,611.5) | 6.90 / 6.76 | 640 / 519 | 8.58 / 8.44 ms | −26.8 (+22.2, −60.0): −3.95 a poll | 3.8 a poll | Passed |
| R-27 `free6`, 80 | Defaults → `Time (s)`, host | `f463c54` | 1,815.5 (154.2, 1,621.0) | 1,776.0 (173.8, 1,554.0) | 6.75 / 6.67 | 640 / 520 | 8.44 / 8.32 ms | −39.5 (+19.5, −67.0): −5.92 a poll | 2.9 a poll | Passed |
| R-27 `dots7`, 80 | Defaults → `Time (s)`, host | `fd96d37` | 2,418.5 (247.8, 2,154.0) | 2,524.5 (293.5, 2,212.0) | 9.46 / 9.46 | 640 / 800 | 11.67 / 11.66 ms | +106.0 (+45.8, +58.0): +11.21 a poll | 3.8 a poll | **Failed** |
| R-27 `dots7`, 80 | Defaults → `Time (s)`, host | `f463c54` | 2,246.8 (190.0, 2,040.0) | 2,334.0 (219.0, 2,098.5) | 8.05 / 8.11 | 640 / 800 | 10.01 / 10.10 ms | +87.2 (+29.0, +58.5): +10.76 a poll | 2.5 a poll | **Failed**, accepted |
| R-27 `dots7`, 80 | Defaults, host → `Time (s)`, a client's rules | `fd96d37` | 2,418.5 (247.8, 2,154.0) | 2,722.0 (295.0, 2,425.2) | 9.46 / 10.64 | 640 / 960 | 11.67 / 13.15 ms | +303.5 (+47.2, +271.2): +28.5 a poll (drift in it, below) | 4.7 a poll | **Failed** |
| R-27 `dots7`, 80 | Defaults, host → `Time (s)`, a client's rules | `f463c54` | 2,246.8 (190.0, 2,040.0) | 2,472.2 (205.5, 2,258.0) | 8.05 / 8.17 | 640 / 960 | 10.01 / 10.15 ms | +225.5 (+15.5, +218.0): +27.6 a poll | 3.4 a poll | **Failed**, accepted |
| R-27, a client's texts, 80 | `Time (s)`, host → a client's rules | `fd96d37` | 2,597.2 (337.2, 2,263.5) | 2,722.0 (295.0, 2,425.2) | 10.66 / 10.64 | 800 / 960 | 13.23 / 13.15 ms | +124.8 (−42.2, +161.8) | draw 713.6 | Passed |
| R-27, a client's texts, 80 | `Time (s)`, host → a client's rules | `f463c54` | 2,334.0 (219.0, 2,098.5) | 2,472.2 (205.5, 2,258.0) | 8.11 / 8.17 | 800 / 960 | 10.10 / 10.15 ms | +138.2 (−13.5, +159.5) | draw 713.6 | Passed |
| R-25, 30 | Defaults → `Time (s)` | `fd96d37` | 709.5 (88.0, 619.0) | 712.5 (110.0, 602.0) | 2.92 / 3.04 | 240 / 195 | 9.71 / 9.92 ms | +3.0 (+22.0, −17.0) | 0 KB a frame, both | Passed |
| R-25, 30 | Defaults → `Time (s)` | `f463c54` | 681.0 (74.0, 606.5) | 669.0 (82.0, 585.0) | 2.42 / 2.42 | 240 / 195 | 7.97 / 7.99 ms | −12.0 (+8.0, −21.5) | 0 KB a frame, both | Passed |
| PF-07 `free6`, 30 | Defaults → `Time (s)` | `fd96d37` | 718.8 (90.2, 627.8) | 711.8 (103.0, 605.8) | 2.97 / 2.96 | 240 / 195 | 9.82 / 9.83 ms | −7.0 (+12.8, −22.0) | 2 | Passed |
| PF-07 `free6`, 30 | Defaults → `Time (s)` | `f463c54` | 680.2 (73.0, 604.2) | 666.5 (81.5, 583.0) | 2.41 / 2.40 | 240 / 195 | 7.96 / 7.93 ms | −13.8 (+8.5, −21.2) | 2 | Passed |
| PF-07 `dots7`, 30 | Defaults → `Time (s)` | `fd96d37` | 849.8 (97.8, 750.0) | 895.0 (118.2, 774.0) | 2.97 / 2.97 | 240 / 300 | 9.82 / 9.83 ms | +45.2 (+20.5, +24.0) | 2 | **Failed** |
| PF-07 `dots7`, 30 | Defaults → `Time (s)` | `f463c54` | 827.5 (82.0, 743.0) | 864.8 (95.8, 766.0) | 2.53 / 2.57 | 240 / 300 | 8.35 / 8.46 ms | +37.2 (+13.8, +23.0) | 2 | **Failed**, accepted |
| PF-07 `dots7`, 30 | Sanctification off → on | `fd96d37` | 765.5 (95.8, 667.2) | 851.0 (97.8, 750.5) | 2.95 / 2.97 | 210 / 240 | 9.77 / 9.82 ms | +85.5 (+2.0, +83.2) | none | Reported |

Three rows fail on `f463c54`: R-27 with `dots7`, on the host and with a client's rules, and PF-07's `Time (s)` with `dots7`. They failed in the first session too.

**Why the `dots7` rows are over:**
- **More digits.** Both sides draw 560 texts a frame at 80 Ragers (210 at 30), but in `Time (s)` 800 glyphs instead of 640 (300 instead of 240) [measured]: the load holds the DoTs at 8 stacks, one digit, and two of the times have two. That is 58.5 of the 87.2 µs, and 23.0 of the 37.2 at 30 Ragers, about two thirds: 0.37-0.38 µs a glyph, a little under R-00b's 0.43 (section 6, "R3 cost model") [inferred from measured].
- **No change to the timer code removes that.** With an update that cost nothing, the draw alone would leave 7.2 µs a poll in R-27 and 23.0 µs a frame in PF-07, both over the bound [inferred from measured].
- **The update**, 29.0 µs a frame or 3.58 a poll, is over R-27's bound by itself, as it holds the slot rewrites too (5.09 a frame instead of 2.64) and the bound only the poll. Against 7.26's 1.2 µs with the rewrites it is about three times the offline cost, 7.10's ratio; at 30 Ragers, 5.35 µs a poll, about four and a half times [inferred from measured].
- **By a client's rules** (increment 14's; what 14b changes is in 7.28) the update rises by only 15.5 µs, as `?` and steady estimates are hardly ever rewritten (0.47 rewrites a frame). The draw rises by 218.0: each Rager shows three `?` (Burn, Phosphor Burn at its maximum of 1, Warpfire) and four numbers with a `~`, 960 glyphs in all [measured; which texts, inferred]. The bound for these texts, 240 × 2.4 + 320 × 0.43 = 713.6 µs, holds with 159.5. The 160 glyphs above the host's cost about 1.0 µs each, more than twice R-00b's; why is not known.
- **PF-07's 2 µs** came from an estimate for one timed DoT per enemy, without slot rewrites or extra digits; `dots7` switches six.
- **`Time (s)` is not always dearer:** with `free6` it has fewer digits to draw (520 glyphs instead of 640) and takes 39.5 µs less at 80 Ragers and 13.8 less at 30. Those rows pass through the draw: their updates still rise, by 19.5 µs (2.92 a poll, about the bound) and 8.5 [measured].

**The maintainer accepted the three overruns** on 2026-12-22. The rows stay Failed for `f463c54` and their bounds unchanged. About two thirds of the host's increase is drawing more digits, and two further cuts, prototyped offline, would save only about 2-4 µs of the 2,334 at 80 Ragers, most of it on hosts only [expected].

**The share of a frame** [inferred from measured]: on the host `Time (s)` takes 87.2 µs of a 10.1 ms frame at 80 Ragers, about 0.9 %, and 37.2 µs of 8.5 ms at 30, about 0.4 %; by a client's rules 225.5 µs, about 2.2 %. This is a worst case: every bar forced visible, and seven DoTs held on every enemy.

**What the four cuts saved** is an estimate, as the two builds never ran in one session and their frames differed: with `dots7` at 80 Ragers 11.7 ms in the first, 10.0 in the second, so fewer polls a frame. Path R's update with `dots7`, µs a frame less [inferred from measured]:

| Ragers | `Time (s)` | The defaults (Phosphor Burn in `Time (s)`) |
|---:|---|---|
| 80 | about 20-42 | about 12-30 |
| 30 | about 2-11 | about 0-5 |

- The ranges come from scaling the first session's update to the second's frame time in several ways. In `Time (s)` at 80 Ragers that is 1-2 % of Path R's time.
- **The controls** show that the raw differences between the two builds in the table are not the cuts' gain. The `free6` runs with the defaults poll with the same bytecodes in both builds and rewrite nothing, yet their update fell too, by 5 % at 80 Ragers and by 19 % at 30, where the frames were 19 % shorter. The draw code did not change [source], yet the draw at 80 Ragers fell by 50-58 µs with `free6` and by 114 with `dots7` [measured].
- R-27's value per poll does not show the gain either: it divides a draw cost per frame by the polls, so it rises with the frame rate. At the first session's polls the second's 10.76 would read about 9.8 [inferred from measured].

**Drift within a session.** In the second session's `dots7` runs at 80 Ragers Path R's time grew from the first run to the last, 2,193 to 2,300.5 µs with the defaults and 2,289.5 to 2,378.5 in `Time (s)`, nearly all of it draw, while the frame went from 9.7 to 10.3 ms; the updates stayed within 4 µs [measured]. In the first session the frames went from 6.9 ms in R-20 to 11.5-14 with `dots7`, the Healthbars-off blocks slowing too, and were still 10.4 ms at the end. The cause is not known.
- **The order of the runs** takes a steady drift out: defaults, `Time (s)`, `Time (s)`, defaults, in the second session's `dots7` series with the two client runs in the middle. A drift that is not steady could still be in the differences. The two halves of R-27's `dots7` row gave +96.5 and +78.0 µs, PF-07's +41.0 and +33.5 [measured].
- The first session's two client runs came after that series, between two more host runs. So its +303.5 µs holds drift; the client's 124.8 over those host runs and the host's 106.0 over the defaults make about 231, 21.7 a poll, still far over the bound [inferred from measured].

**R-20:** on `f463c54` the indicators add 15 µs at 80 idle Ragers, and `Time (s)` costs what the defaults cost, as an idle Rager has no time to read. The first session's only pair with the indicators on and off at the same frame time ran at 10.4 ms a frame: 24 µs for 8.33 polls. The bound was set at about 157 fps and 5 polls a frame, so that pair is context; per poll both sessions give 2.9 µs [inferred from measured].

**R-24, indicators off**, on `fd96d37`: 80 fresh Ragers for each run with `free4`, which holds debuffs only, two blocks a run, the settings changed between the runs [measured]:

| Settings | `r_us` (update, draw) | Lane | Polls a frame | Grid a frame | Frame |
|---|---|---:|---:|---|---:|
| Both categories on | 1,391.5 (211.0, 1,156.5) | 80 | 10.71 | 80 records, 320 icons, 240 texts, 400 glyphs | 13.34 ms |
| **Show DoTs** off | 1,401.0 (213.0, 1,165.0) | 80 | 10.74 | 80 records, 320 icons, 240 texts, 400 glyphs | 13.29 ms |
| **Show Debuffs** off | 322.5 (165.0, 150.5) | 80 | 10.10 | none | 12.47 ms |
| Both on, every kind's toggle off | 250.0 (100.5, 148.0) | 0 | 0 | none | 10.44 ms |
| The same, only Sanctification on | 270.0 (127.5, 138.5) | 80 | 8.51 | none | 10.55 ms |
| The same, with **Show DoTs** off | 251.0 (101.0, 148.5) | 0 | 0 | none | 10.42 ms |
| Both categories off | 249.5 (102.5, 145.5) | 0 | 0 | none | 10.73 ms |

With every kind off, Sanctification included, Path R takes what the bars alone take, with no poll and an empty lane. Sanctification alone brings the polls back for 20 µs a frame, and with **Show DoTs** off nothing. The frames here were longer than in 7.21's session, so its 207 µs do not compare.

**R-25:** 0 KB a frame, the median, in every Path R block, with the defaults and with `Time (s)`, on both builds; with Healthbars off the game's own Psykhanium bars allocate 8.44 KB a frame [measured]. In the first session's toggles run every change that `free6` can show was in Path R's counters at the next reading, 2 s later: the switches of its six debuffs, **Show Debuffs**, and Brittleness's and Empyric Shock's displays in `Time (s)`, while Skullcrusher's and Thunderstrike's showed only as more slot rewrites; the DoTs' switches and displays changed nothing, as the load has no DoT [measured]. The hands-on parts did not run.

**Memory steps, cause not established** [measured]. The medians are 0, but not every frame is:
- In 118 of the second session's 120 blocks with a load some frames show +0.78 KB and others −0.75; the two cancel out, and no block's mean is over about 0.016 KB a frame. In 109 blocks the +0.78 comes in at least one frame in twenty.
- All 182 such blocks of the first session have the −0.75 half too (−0.72 in 17 of them), those with every indicator off included, but not the other half. R-20's blocks, without a load, have neither in either session.
- Single frames of 1.2-2.0 KB came only in the second session, with a load and without, also with the indicators off. Four of its `free6` blocks hold a frame of −4.5 to −5.3 KB, which may be the garbage collector's work [hypothesis].
- The harness adds up the memory of the world-marker element's and Path R's updates and draws, so these runs do not show where the steps arise. In the second session the world-marker element also drew for 15-23 µs a frame beside Path R, against 1-4 in the first; that is outside `r_us`, and what it drew was not looked at. Offline the polls and rewrites allocate nothing (7.26). The next session is to count update and draw apart.

**Not measured:**
- A real client: its timing, a join in progress and latency need a second player (checkpoint D2).
- The two builds in one session, and each cut by itself in the game.
- R-24, R-25's toggles and Sanctification's row on `f463c54`; the DoTs' switches and displays under a load with DoTs; R-20 at 30 and 8 Ragers; R-27 and PF-07 against the mod's own defaults, with Phosphor Burn as `Icon only`.

### 7.28 Increment 14b: a client's times from the hits, offline

Increment 14b (modernization plan, "Increment 14b status") replaced most of a client's `?` by an estimate counted from the hits that renew an effect. For that a client in `Time (s)` hands every attack report to the rules of `HealthbarsRenewals.lua`, and its polls read the last hit noted. Everything here is offline: the in-game sessions of 2026-12-22 and 2026-12-23 measured no cost.

**Who pays** [source]:
- A host, and a client that shows no `Time (s)` with a rule for hits, notes nothing: one more call per frame with new reports and one more test per report (`Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua:1885-1926`; `Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:1106-1112`, inc14b).
- Such a client pays per report, for every attack on an enemy by anyone, and per poll. A DoT's tick, the most common report, leaves at the first test.

**Method** [measured, offline]: the frames on 2026-12-22, with the game open but idle in the background, the reports and polls on 2026-12-23; LuaJIT 2.1.1720049189 with the JIT off, on 7.25's PC.
- The unit tests' synthetic world with 8 to 80 enemies at 60 frames a second, 8 s a scene. A frame's time is Path R's reading of the reports and its update (`poll_ring` and `Records.update`), without the draw. Each frame is timed in five passes, of which the fastest counts.
- "Usual" enemies carry three effects (Bleed 8, Burn 12, Brittleness 16 stacks), "heavy" ones eight (Bleed, Burn, Warpfire and Toxin, and Brittleness, Skullcrusher, Thunderstrike and Empyric Shock at their caps). The attackers are built as the game's players on a client: components, items with blessings, talents.
- The reports: "none"; or the DoTs' ticks, two a second for each of three DoTs per enemy; or "all", which adds a flame on up to 30 enemies four times a second, 24 bullets and 24 critical pellets a second and three swings a second through 10 enemies. "Horde" has the ticks, and swings and bullets into 12 enemies without a healthbar, whose hits count only for the order of a Veteran's (compatibility report 7.5).
- The three versions, `4e425c3` (increment 14), `e75f8ae` (14b before its last rules) and `ba04a1b`, run on the same world, six times each, in turn. The table gives the best of the six runs. The means of one version differed from run to run by 0.3 to 9.5 µs, mostly by 1-3: smaller differences are not resolved.

| µs a frame, mean / 99th percentile | `4e425c3` | `e75f8ae` | `ba04a1b` | `ba04a1b` less `4e425c3` |
|---|---:|---:|---:|---:|
| Host in `Time (s)`, 80 usual, all | 68.0 / 72.2 | 70.4 / 75.1 | 70.5 / 74.8 | +2.5 / +2.6 |
| Client on `Stacks`, 80 usual, all | 69.0 / 73.7 | 69.2 / 73.6 | 68.4 / 73.6 | −0.6 / −0.1 |
| Client on `Stacks`, 30 usual, horde | 24.9 / 27.7 | 25.4 / 27.7 | 24.7 / 26.9 | −0.2 / −0.8 |
| Client in `Time (s)`, 30 usual, none | 21.5 / 24.5 | 22.2 / 25.0 | 21.6 / 25.3 | +0.1 / +0.8 |
| 80 usual, none | 53.5 / 57.6 | 57.0 / 60.9 | 55.4 / 60.8 | +1.9 / +3.2 |
| 80 heavy, none | 90.8 / 98.1 | 95.8 / 104.0 | 94.5 / 102.1 | +3.7 / +4.0 |
| 80 usual, ticks | 78.9 / 80.9 | 82.7 / 85.7 | 79.6 / 82.8 | +0.7 / +1.9 |
| 8 usual, all | 10.0 / 13.4 | 12.4 / 26.6 | 13.0 / 28.8 | +3.0 / +15.4 |
| 30 usual, ticks and the flame | 30.0 / 35.0 | 33.3 / 54.4 | 33.5 / 59.3 | +3.5 / +24.3 |
| 30 usual, horde | 30.7 / 33.5 | 31.8 / 37.4 | 32.6 / 39.4 | +1.9 / +5.9 |
| 30 heavy, all | 45.3 / 53.8 | 53.4 / 94.0 | 53.4 / 98.9 | **+8.1 / +45.1** |
| 80 heavy, all | 113.1 / 119.6 | 127.7 / 166.4 | 124.3 / 168.6 | **+11.2 / +49.0** |

- **A host and a client on `Stacks`:** no difference that stands out. The host's +2.5 µs is within what one version varies from run to run.
- **A client in `Time (s)`** pays where hits land. The slowest frames are those in which the flame reaches up to 30 enemies at once, dearest with its blessing. Without hits it is 0-4 µs.
- **No allocation:** the three versions allocate the same 48 bytes a frame in this world, and a unit test holds the reading of the reports to 0 bytes over 1,000 frames, on a host and on a client that counts from hits. A state has four arrays of 13 places in place of the stall counters, 3.5 KB instead of 3.2.

**One report** (`Renewals.note`; six runs of `e75f8ae` and `ba04a1b` in turn, the best of each, in ns) [measured, offline]:

| Report | `e75f8ae` | `ba04a1b` |
|---|---:|---:|
| A DoT's tick | 18 | 17 |
| No effect at its silent point: a melee hit, a bullet, a push, an arc | 119, 93, 89, 20 | 186, 182, 103, 75 |
| Brittleness at 16 stacks: a melee hit or bullet that has no rule for it | 280, 251 | 455, 463 |
| The same, by the weapon's blessing | 287, 260 | 369, 386 |
| The same, by a talent: a Veteran's bullet, an Ogryn's push, a Skitarius's arc | — | 475, 377, 183 |
| Burn and Brittleness at 16 stacks, a bullet without a rule for either | 264 | 579 |
| A melee hit on an enemy without a healthbar | not read | 77 |

The last rules made melee hits and bullets dearer, as each now also keeps the order of a player's shots and swings and asks for one talent more, a bullet for two.

**One poll** (the status engine alone; six runs of `4e425c3` and `ba04a1b` in turn, the best of each, in ns; 0 bytes) [measured, offline]:

| One enemy, every display in `Time (s)` unless noted | `4e425c3` | `ba04a1b` |
|---|---:|---:|
| Three effects, host | 1,607 | 1,637 |
| Three effects, client on `Stacks` | 1,007 | 992 |
| Three effects, client, no hit noted / a hit noted | 1,554 / 1,585 | 1,587 / 1,700 |
| Eight effects, client, no hit noted / a hit noted | 3,242 / 3,240 | 3,377 / 3,616 |
| Phosphor Burn and its Brittleness, client, no hit noted / a hit noted | 1,215 / 1,312 | 1,274 / 1,389 |

`4e425c3` reads no hits; its two values show the spread. Without the stall counters a client's DoT with one source takes the short path of 7.26's fourth cut too, since `e75f8ae` [source].

**In the game** nothing was measured, not in the missions played as a client on 2026-12-23 either (regression tests, "Two missions as a client"), and offline Lua time is about a third of what R1's code took there (7.10). Two things are to be expected [expected]:
- **7.27's client rows need a new run.** With `dots7` by a client's rules each Rager showed three `?` and four estimates, 12 glyphs. Now Burn shows `~8`, Phosphor Burn `~21` and Warpfire `~14`, 17 glyphs: 1,360 a frame at 80 Ragers instead of 960. The load renews every DoT each 0.5 s, so these numbers stand still and add no rewrites: only the draw costs more. In a fight, a number that counts down is rewritten about once a second. R-27 by a client's rules, which failed at +225.5 µs on `f463c54` and was accepted, will read higher on this build. The harness's loads are held without hits, so such a run does not show the reports' cost.
- **The reports' cost** needs a fight as a client, with teammates' blessed weapons on many enemies. If it matters there, the attacker's weapon can be looked up once per attacker and frame, which a prototype showed to save up to 5-11 µs in the slowest frames of the largest scenes [measured, offline].

### 7.29 Increment 16: an edge around the numbers in the game, prototypes and as built (2026-12-24)

What a dark edge around each number of the indicators costs, before it was built: `c4bb1ca`'s mod files after a fresh start, the Psykhanium as host, other mods loaded, at 2560x1440 and HUD scale 100 %, Darktide 1.14.3 (Steam build 27321032). 30 Ragers in the harness's `free6` load, with Skullcrusher, Thunderstrike and Empyric Shock in `Percent %` and Melee damage taken in `Icon + text %`: 180 icons and 180 numbers with 510 characters in every frame. The prototypes replaced the drawing state's `Gui2_slug_text` for the session. One run of 300 frames each, median of `r_us` (Path R's update and draw) [measured].

| Numbers | µs per frame | More than today | Per number |
|---|---:|---:|---:|
| As today, with the engine's shadow, first and last run | 993, 1,002 | — | — |
| The same through a function that only passes the call on | 1,001 | 3 | 0.0 |
| Without the shadow | 886 | −112 | −0.6 |
| One dark copy | 1,626 | 628 | 3.5 |
| Two dark copies with their shadows | 2,410 | 1,412 | 7.8 |
| Four dark copies, no shadows (`Full edge`) | 3,289 | 2,291 | 12.7 |

- `Full edge` is what the last row measures but for the copies' colour, which is made once per enemy instead of once per number [source]. It is the dearest setting of the mod: at 30 enemies with six numbers each it more than triples the frame's cost, at 10 numbers it is about 0.13 ms. So it is off by default, and its tooltip says so.
- `Soft shadow` could not be measured with the prototypes: its texture is not loaded in the Psykhanium with that build.

**As built** (`2a888e5`'s mod files, the same day, the same scene and the same 180 numbers, frame generation on, increment 16's session): two runs of 300 frames for each value, median of `r_us` [measured].

| Outlined numbers | µs per frame, two runs | More than `Off` | Per number |
|---|---:|---:|---:|
| `Off` | 1,006, 1,011 | — | — |
| `Soft shadow` | 1,088, 1,087 | 79 | 0.44 |
| `Full edge` | 3,313, 3,313 | 2,305 | 12.8 |

- `Off` costs what `c4bb1ca` cost in this scene (993 and 1,002 above) within about 1 %.
- With the shadow drawn once, twice and three times through a replaced function, a frame took 1,139, 1,206 and 1,260 µs: about 50 µs for the replacement itself, and about 0.3 µs per number for each further shadow [measured].
- The commit after `2a888e5` draws the shadow 1.4 times as large and fully dark, with the same calls [source], so its cost here should be the same; it was not measured, and neither was the graphics card's part.
- `Full edge` costs what its prototype did.

### 7.30 Increment 17: the warning before effects end in the game (2026-12-25)

What **Warn before effects end** costs: `cc4e706`'s mod files after a fresh start, the Psykhanium as host, other mods loaded, at 2560x1440 and HUD scale 100 %, frame generation on, Darktide 1.14.3 (Steam build 27321032). 30 Ragers in the harness's `free6` load, which has four of the setting's five effects (not Phosphor Burn): Brittleness, Melee damage taken and Increased damage taken in their default displays, Skullcrusher, Thunderstrike and Empyric Shock in `Stacks`: 180 icons and 150 texts in every frame. One run of 300 frames each, medians of Path R's update, draw and their sum `r_us` in µs [measured].

| Run | Update | Draw | Both |
|---|---:|---:|---:|
| Off, first and last run | 81, 81 | 774, 775 | 856, 855 |
| On, 2 seconds, two runs | 90, 91 | 773, 773 | 865, 866 |
| On, every known time warning: 120 icons pulse | 93 | 788 | 881 |
| A client's rules, off | 79 | 772 | 853 |
| A client's rules, on | 92 | 770 | 864 |

- On costs about 10 µs a frame here, all of it in the polls: about 2.5 µs per poll of such an enemy, at about 3.8 polls a frame [inferred from measured], three to four times the 0.7 µs measured offline for this load. The load renews its effects every 2 seconds, so no icon pulsed in these runs.
- 120 icons that pulse cost 15 µs more, about 0.1 µs each [measured]. So many should not pulse at once in play [expected].
- By a client's rules the update costs a little more, 13 µs instead of about 10, and both together 11. The attack reports a client then also reads (7.28) are not in these numbers, as nobody attacked.
- No run allocated more than the others.

### 7.31 Increment 18: the fade behind other enemies in the game (2026-12-26)

What **Fade healthbars behind other enemies** costs: `cbe70b4`'s mod files after a fresh start, the Psykhanium as host, other mods loaded, at 2560x1440, frame generation on, Darktide 1.14.3. Enemies that attack the player, who walks backwards: a horde of 35 with 24 healthbars on screen, and 11 elites with 9.4. The fade was on and off in turns of 1.5 seconds for about 25 seconds, beginning with on; the first five frames after each switch are left out. The time of Path R's update per frame in µs, mean and median [measured].

| The fade | Horde: mean | Median | Frames | Elites: mean | Median | Frames |
|---|---:|---:|---:|---:|---:|---:|
| Off | 69.3 | 70 | 904 | 41.5 | 41 | 906 |
| On, without a look | 69.2 | 74 | 950 | 40.0 | 41 | 950 |
| On, with a look (five a second) | 118.0 | 126 | 62 | 71.6 | 76 | 62 |

- The fade costs about 7 µs a frame with the horde and about 2 with the elites, worked out from the medians: 4 and 0 µs in every frame, and 52 and 35 µs more in a frame with a look, which is every 16th at 79 frames a second [inferred from measured].
- The means over all frames with the fade on, 72.2 and 41.9, would give only 2.9 and 0.4. They are too low: the first turn, with the fade on, ran before the first healthbar was on screen (about 1.5 to 2 seconds after the start), so about a tenth of its frames had little to do. That is also why the mean without a look is no higher than with the fade off.
- The test version, which worked from outside the mod, took 14.4 and 7.5 µs a frame in the same scenes the day before (regression tests, "Increment 18's session"). That is its own time, its counters included, not a difference between on and off, so the two compare only roughly.
- Not in these numbers: the drawing, where a faded healthbar can need colours of its own (about 2 µs with 80 healthbars offline).
