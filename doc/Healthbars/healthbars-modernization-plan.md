# Healthbars modernization plan

This is the plan for modernizing Healthbars after version 26.10.24. The work is split into small increments, one commit each, on top of [PR #352](https://github.com/danreeves/darktide-mods/pull/352) by Vansinnet, which already removes much of the per-frame cost without changing what the mod draws.

Every increment updates this plan and three companion documents:

- [Performance report](healthbars-performance-report.md): method, cost model, measurements.
- [Compatibility report](healthbars-compatibility-report.md): lifecycle, Darktide 1.14, status data, other mods.
- [Regression tests](healthbars-regression-tests.md): what was tested, where, with which result.

Claims in these documents carry a label: **[source]** read in the game, mod or DMF source; **[runtime]** observed in the running game; **[measured]** a number from a measurement; **[expected]** not yet verified; **[hypothesis]** an unverified explanation.

## Goals

In priority order:

1. **Stability and lifecycle safety.** No crashes or stale state across hot reloads, mission transitions, despawns, destroyed extensions, or enabling and disabling the mod.
2. **Less CPU time and garbage.** Players pay only for the features they turn on. With only healthbars enabled, the cost should approach that of a lightweight healthbar mod.
3. **Darktide 1.14.1 compatibility.**
4. **Correct information.** Health, damage, DPS, DoT and debuff values match the game's own rules.
5. **Nothing lost.** Every feature and setting stays; an unavoidable migration is documented and tested.
6. **The open issues:** #252, #157, #159, #158, #160, #191 and #192.
7. **Maintainability** after future game patches.

### Performance targets

Gabe's benchmark of 2026-11-18 measured Healthbars 26.10.24 at 144 / 577 / 1765 µs of extra CPU time per frame with 8 / 30 / 80 enemies, healthbars only [measured, external]. The targets for a comparable healthbar-only scene:

| Enemies | Target | Stretch |
|---|---|---|
| 8 | ≤ 30 µs | ≤ 15 µs |
| 30 | ≤ 100 µs | ≤ 40 µs |
| 80 | ≤ 250 µs | ≤ 100 µs |

In the locally reproduced 80-enemy scene the cost must drop by at least 75 % against 26.10.24, preferably by 85 %. The [performance report](healthbars-performance-report.md) defines the scene and the metric.

## Starting point

- **26.10.24** draws every tracked enemy's bar as a vanilla world marker with a 39-pass widget, and runs its update function for every live marker in every frame, whether the marker shows anything or not [source]. The cost model is in the performance report.
- **PR #352** (open, not yet run in game) skips empty text passes and fully transparent widgets, rebuilds indicator slots only when they can change, caches settings, and removes per-frame tables. Its author measured 43-59 % less Lua time in an offline bench that runs the mod with the game's real HUD code, with draw calls identical to 26.10.24 [measured, external]. It leaves the world-marker system's own per-marker cost, which is about half of what remains in its heavy scene [measured, external].
- **Darktide 1.14** rebuilt the boss health HUD (up to six bars), added the Sister Novitiate and her Sanctification damage over time (`holy`), and changed buff stack caps [source]. Details are in the compatibility report.

## Design

### Shared core

These parts serve both renderer options below.

1. **Settings.** PR #352's settings cache stays the single cache. It is extended to the boss indicators and to the hot paths in `Healthbars.lua`, and also cleared when settings are reset, when the mod is enabled, and when the game state changes (the Psykhanium flags depend on it).
2. **Status engine** (`HealthbarsStatus.lua`). A data-driven registry replaces the per-indicator poll functions:
   - Each indicator lists its buff templates or keywords explicitly, so Sanctification (`holy`) is never counted as Burn although both carry the `burning` keyword (`scripts/settings/buff/weapon_buff_templates.lua:3135`) [source].
   - Values come from the game's buff templates where they are static, combined by stat type like the game does.
   - One pass over an enemy's buffs per poll, with no buff or extension objects kept between polls.
   - Per-enemy state is preallocated, and change detection is allocation-free, so slots are rebuilt only when something changed.
   - Polls are spread over frames instead of running in lockstep.
   - Overhead healthbars and boss bars share the engine.
   - A tool lists damage-taken, rending and DoT buff templates the registry doesn't track, to check after each game patch.
3. **Layout** (`HealthbarsLayout.lua`). Width-aware slot geometry and packing for the overhead grid and the boss rows, which the width setting (#191) needs.
4. **Timer model** (#157, #159). One model per buff instance, using `buff:duration()`:

   | Case | Host | Non-host client |
   |---|---|---|
   | Effects that expire after a fixed time | exact | exact while the stack count is below the point where refreshes stop being sent; hidden at or above it, after the client copy has finished, and after a hot join |
   | DoTs that drain one stack per tick (Bleed, Chordclaw Bleed, Burn, Warpfire, Toxin, Phosphor Burn) | end of the current window, then the first tick after it plus one interval per remaining stack | estimate: remaining window plus one interval per stack |
   | Sanctification (`holy`) | about one second per stack | about one second per stack |
   | Electrocuted, Weapon Malfunction, Melee damage taken, Soften Them Up | exact (longest instance) | presence only |
   | Effects without a duration | hidden | hidden |

   A timer is never shown as 0 while stacks remain; it is hidden when the remaining time is unknown.
5. **Testability.** New modules take their dependencies through an `init` function and don't `require` game scripts at file scope, so the unit tests can load them. Settings migration and package handling move into testable functions. At startup, the mod checks the private game fields it relies on and turns off only the affected feature, with one log line, if a patch removed one.
6. **Lifecycle.** One teardown path for unloading and disabling. Boss bar widgets are tracked and hidden on the player's own and the spectator HUD. The resync after a reload walks the health system's units, skips dying ones, and starts from their current damage, so a reload doesn't show fake kills or DPS. Dead code goes, Animation Events callbacks register once, and localized texts are read when used.
7. **Health correctness** (its own commit and changelog line). A kill counts the unit's own max health, read once, instead of the breed's base value; both health extensions already cap the damage total at the unit's health (`scripts/extension_systems/health/health_extension.lua:98-100`, `husk_health_extension.lua:75-79`) [source]. The DPS report spans first damage to death in main time, so it also counts time in which the HUD hides the world markers, and only damage dealt while the marker existed.
8. **#252 package ownership** (adopted from PR #361 by Vansinnet).
   - `Healthbars.mod` keeps declaring the icon packages. `Healthbars.lua` takes one more reference to each, with the reference name `"Healthbars"`, and keeps the load ids in `mod:persistent_table`.
   - A reloaded instance finds the ids and takes no new ones, so DMF's own references can come and go on a reload while every package stays loaded; nothing is released mid-session.
   - Icons are not held back until the packages report loaded: after a reload the packages are already loaded and adopted, and at game start they finish loading long before the first enemy appears [expected].
   - The first reload after updating from 26.10.24 still runs the old release once; a game restart after updating avoids it.
   - Radar and DMF are not changed; a proposal for them goes into the compatibility report.
9. **Hook policy.** Each optional hook is registered once, when its feature is first turned on, and enabled or disabled with the setting. Boss bar hooks are registered at load. The attack-report hook is needed only for a client's damage-number colours: the host reads weakspot and critical hits from the health extension, and a client's info label gains nothing from it. The stagger hooks are needed only for the `Stagger` indicator.

### Renderer decision (gate R)

The first in-game test session measures, in one scene (80 passive enemies 10-20 m ahead, healthbars only):

- 26.10.24;
- PR #352;
- the world-marker system's own cost per Healthbars marker on top of PR #352;
- a variant with every bar forced visible.

The rule, agreed at that session: if the marker-based path can't get 85 % below 26.10.24 (its floor alone is above 15 % of the baseline), or the forced-visible variant misses the target, the renderer becomes Path R; otherwise Path M.

**Decided at checkpoint A (2026-12-11): Path R.** The floor passed: with every marker out of range, #352 costs 6.6 % of 26.10.24, about 2.4 % without Healthbars' own update. The forced-visible scene did not: 2,681 µs on #352 against the 250 µs target for 80 enemies, because a world-marker widget costs about 28 µs per visible bar (performance report, 7.2 and 7.4). R1 is built next, before increment 6, and measured against the forced-visible target before anything is removed; if it misses, the work falls back to Path M.

**Path R — a Healthbars HUD element instead of world markers.**

- A single HUD element registered through DMF. It keeps today's game-mode and Psykhanium behaviour and today's vanilla damage-indicator suppression, and has defined spectator behaviour.
- Enemies become candidates when their health extension is created. A record is created when an enemy takes damage, when the HUD is created for an already damaged enemy, or when a slow round-robin check finds a change that came without a damage report (shield, tracked debuffs, stagger).
- Health is read only for a short time after each change.
- Positions are projected in Lua from one camera basis per frame. Bars are culled by squared distance.
- Line of sight uses its own bounded raycast budget, with the vanilla filter and fade speeds.
- Drawing goes straight to the renderer with shared per-frame colours and sizes, honouring HUD scale, alpha and render pass. It looks the same as today; the draw-call recorder proves it where the primitives match.
- Built behind a development flag in steps: bars, records and line of sight; numbers, DPS and label; status grid. The last step switches it on and removes the world-marker template.

**Path M — world markers on top of PR #352.**

- Idle markers sleep at element level, so the world-marker system skips their projection, drawing, line-of-sight queue and sort; a woken marker refreshes line of sight at once.
- An always-run tier keeps line-of-sight progress, the shield trigger, bar animation while health changes, and removal of dead units when not drawn.
- Leaving markers unregister their widget names and clear per-unit caches.
- Per-marker layouts with only the passes the enabled features need, with the full layout as the protected fallback.

## Increments

One commit each; nothing is pushed until the work is reviewed. "Checked at" names the in-game test session that verifies the increment.

| # | Increment | Content | Checked at | Status |
|---|---|---|---|---|
| 0 | Baseline documents | This plan, the three companion documents, the unit-test runner and checks | — | Done |
| 1 | Bench tooling | In-game measurement harness; offline bench and draw-call recorder adopted from PR #360 (`scripts/bench/healthbars/`) | A | Done; in-game harness not yet run |
| 2 | #252 package ownership | PR #361 (shared core item 8), with tests | B | Done, not yet tested in game |
| 3 | Lifecycle | Shared core item 6 | B | Done, not yet tested in game |
| 4 | Health and DPS correctness | Shared core item 7 (behaviour change) | B | Done, not yet tested in game |
| 5 | Settings and hook policy | Shared core items 1 and 9 | B | Done, not yet tested in game |
| 6 | Status engine and layout | Shared core items 2, 3 and 5, wired into the current renderer with identical draw output | C | Planned |
| 7 | 1.14 status corrections | Missing damage-taken sources and dead fallbacks (behaviour change) | C | Planned |
| 8 | Boss bars | Change-driven indicator updates, bars 3-6, rows clear of the 1.14 boss name | C | Planned |
| 9-12 | Renderer | Path R (decided at checkpoint A): R1 bars, records and line of sight, built next behind a development flag; R2 numbers, DPS report and info label; R3 status grid, after increment 6; R4 switches it on and removes the world-marker template | B, C | Planned |
| 13 | Sanctification | `holy` indicator: toggle (on by default), display mode (stacks, time, icon only), own icon and colour, after Phosphor Burn, per-enemy DoT gating, boss bars, 12 languages | D1 | Planned |
| 14 | Timers (#157, #159) | Timer model; "Time" display where the game data supports it | D1 | Planned |
| 15 | Width scale (#191) | Healthbar width 50-150 %, default 100 %; boss bars unchanged | D2 | Planned |
| 16 | Readability (#158) | Optional icon dimming behind centred percent text; default keeps today's look | D2 | Planned |
| 17 | Expiry cue (#160) | Off by default, with a threshold; only for reliable timers | D2 | Planned |
| 18 | Obstruction fade (#192) | Line-of-sight test first; a bounded, off-by-default fade, or a written deferral | D2 | Planned |
| 19 | Reports and README | Final numbers and results, feature documentation, compatibility notes | — | Planned |
| 20 | Release preparation | `info.json` version and changelog heading; merging to `main` publishes the release | — | Planned |

Behaviour changes get their own commits and changelog lines. Every commit runs the unit tests, the globals check and, where it applies, the offline recorder.

## Testing

- **Unit tests** in [`tests/Healthbars/`](../../tests/Healthbars/README.md) run outside the game with LuaJIT: loading, settings preservation, package adoption, lifecycle, health and DPS, and the benchmark harness; as the modules arrive, also status, layout, timers and migrations.
- **Offline bench and draw-call recorder** from PR #360 by Vansinnet (`scripts/bench/healthbars/`). The mod runs with the game's real HUD code and counted stand-ins for engine calls in seeded fights. A commit meant to change nothing visible must produce the same recorded draw calls as its parent. It has no boss bar and no stagger, so those still need the game.
- **In-game test sessions.** A dev build is driven through [LuaExec](https://www.nexusmods.com/warhammer40kdarktide/mods/1016)'s `dt-cli`. Host scenarios run in the Psykhanium, client scenarios in private Mission Board missions.

  | Session | After | Covers |
  |---|---|---|
  | A | increment 1 | baseline measurements, PR #352 in game, gate R, boss bars with several bosses, #252 reproduction |
  | B | increments 2-5 and the renderer steps | #252 fix, lifecycle, reloads |
  | C | increments 6-8 | status correctness, boss bars |
  | D1 | increments 13-14 | timers on host and client |
  | D2 | increments 15-18 | full regression matrix and final measurements |

- **Hot reloads** run only with a minimal load order (DMF, Healthbars, LuaExec), in the hub or the Psykhanium, and never in an online mission. A reload can crash in another mod's own package release while the HUD still uses one of its materials; this happened once with Radar during this work [runtime].

## Changelog entries for the release

Collected per increment; the release-preparation commit writes them into `Healthbars/CHANGELOG.md`, with credits.

- Fixed a crash when reloading mods while Healthbars icons are on screen. After updating, restart the game once before reloading mods. (increment 2, PR #361, #252)
- Fixed duplicate healthbars after reloading mods. (increment 3)
- Fixed a huge damage number, and an inflated DPS report, on enemies whose healthbar came back after respawning, spectating or a HUD rebuild. (increment 3)
- Fixed Psykhanium enemies having no healthbar at all after Healthbars was switched off. (increment 3)
- Fixed the `Stagger` estimates with Animation Events: they were missing or registered twice, depending on the mod order. (increment 3)
- Fixed the kill number and the DPS report of enemies with more health than their breed's base value, for example in Havoc. (increment 4)
- Fixed the DPS report reading too high when the healthbar was off screen, or while the tactical overlay or a menu was open during the fight. (increment 4)
- Fixed a huge damage number on enemies that spawn already damaged, such as the Karnak twins in their final fight. (increment 4)
- Improved performance when damage numbers or the `Stagger` indicator are off. (increment 5)
- Improved performance in online missions: each healthbar reads its enemy's health once per frame instead of four times. (increment 4 follow-up)

## Conventions for new settings

- Setting ids follow the existing style.
- Defaults keep today's behaviour.
- All 12 languages, using the game's official terms where they exist.
- Dropdowns use the existing `dropdown_option` helper.
- No settings schema bump unless an existing setting changes meaning.
- `mod.update` runs only while deferred work is queued.

## Not doing

- Indicators for taunt, shield blessings, mace hit mass and double tagging.
- A void-shield line.
- Damage-type-specific modifiers in Increased total damage taken.
- Changes to Radar or DMF. Proposals only, in the compatibility report.
- Copying code from other healthbar mods.
- Changes to PR #352's own diff. Findings go to its author.
