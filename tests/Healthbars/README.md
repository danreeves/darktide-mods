# Healthbars tests

Pure-Lua checks that run outside the game with [LuaJIT](https://luajit.org/) 2.1. Run them from the repository root
before every commit that touches `Healthbars/`:

```sh
luajit tests/Healthbars/run.lua
luajit tests/Healthbars/check_globals.lua
```

`run.lua` takes an optional filter (`luajit tests/Healthbars/run.lua settings` runs only `test_settings.lua`). Both
scripts exit with code 1 on a failure. The game runs Lua with the JIT compiler off, so `run.lua` turns it off too.

Some tests run game files instead of a stand-in: the game's `HudHealthBarLogic`, which Path R's records and the markers
both use, and the world-marker element with `UIWidget` and `UIRenderer`, which the bench's `parity.lua` runs against
Path R's draw (`test_draw.lua` starts it with the interpreter that runs `run.lua`). They read them from a copy of the
game's Lua source: the folder that holds the game's `scripts` folder, named by the `HB_GAME_SOURCE` environment
variable, or else the `../Darktide-Source-Code/` checkout next to this repository that `.luarc.json` and the offline
bench mention. No file of the game is in this repository. Without a copy those tests are skipped and `run.lua` prints
them as `skip` and counts them apart.

```sh
HB_GAME_SOURCE=/path/to/Darktide-Source-Code luajit tests/Healthbars/run.lua
```

`test_status_parity.lua` and `test_status.lua` run 40 seeded random fights against the status indicators' oracle by
default; `HB_PARITY_SEEDS=600` runs 600 (about a minute for both), as every increment-6 commit that changes the
indicators does:

```sh
HB_PARITY_SEEDS=600 luajit tests/Healthbars/run.lua test_status
```

## What is here

| Path | Purpose |
|---|---|
| `run.lua` | Runs the test files listed in it and prints one line per test. |
| `check_globals.lua` | Compiles every mod file and lists the globals it reads and writes, from the bytecode (`GGET`/`GSET`, as `luajit -bl` shows them). A read of a name outside the allowlist is most likely a typo or a missing `local`; any write is a leak. `--list` prints everything. |
| `test_load.lua` | Every mod file loads; the `.mod` file, the hooks registered at load, Path R's element registration (once, its fields, kept out of every HUD while the world markers draw) and the marker widget's passes are what the current version has; the renderer comes only from the session's persistent table. |
| `test_settings.lua` | Setting ids are unique, every setting and dropdown option has an English text, and every setting of 26.10.24 keeps its id, type, default, dropdown values and range. |
| `test_packages.lua` | The #252 package references of PR #361: one `"Healthbars"` reference per package the `.mod` file declares, none taken or released by a reload, unknown packages skipped. |
| `test_lifecycle.lua` | Teardown on disable and on a reload (not at game exit), the Psykhanium's vanilla bars handed back on disable, the resync, destroyed HUD elements, the boss definitions hook, husk health extensions and the Animation Events registration (off while Path R draws the bars). With Path R, through a HUD and DMF's element registry as the game and DMF run them: the element and the init hook track the enemies and no marker is added, the renderer switch both ways mid-fight (remove, then inject; one bar per enemy), disable and enable in the Psykhanium (vanilla bars back from the health system, then taken again), a reload in the Psykhanium (the old runtime inert, the new one attached, the world-marker element tracked by `on_enabled`), and the HUD-created check. |
| `test_hooks.lua` | Hooks that only some features need are registered once and then switched with their feature; Path R never hooks the attack reports or the staggers, and the renderer switch switches those hooks. |
| `test_marker.lua` | One marker driven through its real `on_enter` and update function (`support/marker_driver.lua`): kill damage from the unit's own max health, read once; the DPS clock from first damage to death; enemies damaged before the marker was created or first updated. |
| `test_records.lua` | Path R's `HealthbarsRecords.lua`: which enemies are tracked, seeding (at the next update from the init hook, a whole horde in one update, at once from the scan and the resync), the bar logic updated only while it animates or the health changes, the attack report ring (watch checkpoints, client read windows, the 256 cap, boosts, a new manager, missing fields), the sweep's 0.25 s bound and its 32-a-frame cap after a new or a hidden HUD, host and client deaths (a killed candidate is kept only for what R1 draws) (also a client unit that loses its extension without `unit_died`), no health read after `HEALTH_ALIVE` is cleared, reused unit handles, hysteresis, spawn order, shields, line of sight at promotion and when a quiet record's window opens again (an old result hides the bar until a new one), the settings snapshot, the pool, and a seeded property test of the containers at 30 and 144 fps. Needs the game source. |
| `test_r_parity.lua` | The twin driver: one scripted fight through the real marker (`support/marker_driver.lua`) and through `HealthbarsRecords.lua`, both with the game's `HudHealthBarLogic`, compared bit for bit every frame (alpha, timers, damage, line of sight, and each bar pass drawn or not and where) over post-kill, DPS, show-bar, per-breed and Psykhanium settings, plus a hit during the fade-out, a ghost that keeps an old target, an unset post-kill time, the two-frame flash of a dead bar, random fights in which records come back, and the two differences by design (a killed candidate with nothing R1 draws is released). Needs the game source. |
| `test_sight.lua` | Path R's `HealthbarsSight.lua`: the raycast object and its filter, the rays (from the camera to the anchor), at most 8 first rays per frame in spawn order with the local player's own hits first, one or two refresh rays by frames in view and distance, no second ray in flight, a refresh period no longer than the world-marker element's for the same bars (a model of its schedule), the result (blocked by another unit's actor), "settle", the `los_clear` knob, results ignored after a release or a detach, no raycast object, and no allocation per frame. Four tests run it with the records and need the game source, one of them a bar that comes back after a quiet spell with a wall gone up or come down. |
| `test_draw.lua` | Path R's `HealthbarsDraw.lua` with engine stand-ins: a full and a damaged bar's rects and end cap where the marker widget puts them, the HUD scale, the 1-px floor, the alpha and colour intensity, the distance fade, which bars are drawn (reach, behind, the near plane, frustum, nothing to show, not ALIVE), the `frustum_check` knob (also against a frustum made of planes with the pixel space or the near range off), the head node (once for a live record, in every frame for a dying one, whose handle may name another unit by then), the in-view list for the line of sight, layers up to the cap, pixel snap, render pass and material flags, the engine calls per bar, and no allocation per frame. Its last test runs the bench's `parity.lua` (needs the game source). |
| `test_element.lua` | Path R's HUD element (`HudElementHealthbarsOverhead.lua`) and `HealthbarsRuntime.lua` in `support/runtime_world.lua`: the registration's fields, validation per game mode and for the spectator HUD, the world-marker renderer and a disabled mod, the class flags after DMF loads the file again, no `begin_update` or `end_update`, attach with the scan of live enemies (read at once, so a hit before the first update shows) and detach (no game-session manager or HUD gui kept), a stale element, no physics world, `unit_died` through the element, the init hook, ensure and drop, the bars drawn after their first ray, a bar that dies while the HUD is hidden on a handle that then names another unit, no camera work with nothing to show, the `sleep`, `force_visible` and `los_clear` knobs (and `los_assume_clear` against a wall), an inactive settings snapshot, the HUD-created check and the counters. Runs without the game source (the stand-in `HudHealthBarLogic`). |
| `test_alloc.lua` | 1,000 frames with the garbage collector stopped allocate nothing: a steady fight (80 records and 40 candidates) and a churning one (windows running out and fading, demotions and promotions, animating bars, shield changes, deaths with their timers, releases and respawns, with `HudHealthBarLogic`'s own allocations counted apart), each through the records alone and through the whole element's update and draw, host and client. Needs the game source. |
| `test_bench.lua` | Drives the in-game benchmark harness through simulated frames, with a HUD that walks its element array as `UIHud` does (an element taken out during the walk fails the test): install and remove rules, block recording, conditions applied at the next `UIManager.update` and never inside the HUD's update, the knobs, boss encounters, the per-marker probe, and `probe`'s engine call costs and 1-px floor. With a fake Path R: the swaps on its runtime table, the renderer switch through `dev_set_renderer` both ways and back on remove, its knobs, its times, bars drawn and time per bar, its counters at a block's start and end, the attack reports per frame, and `status`. |
| `test_compare.lua` | The offline bench's `compare.lua`: bars in another order and on other layers are equal, numbers within the tolerance, alpha-only differences as LOS transitions that do not fail, size, colour, position and presence differences, `--bars-only`, files with other frames. Its last test records the bench's fight drawn by the world markers and by Path R (`record.lua --compare`, `los=assume_clear`) and compares them (needs the game source). |
| `test_layout.lua` | `HealthbarsLayout.lua`, the DoT and debuff indicator slots: the ids, sizes and layers; the marker's and the boss bar's slot positions bit for bit against the oracle's formulas (also for other bar sizes, x following the width, one grid per size); every one of the 2^15 sets of active indicators packed as the oracle packed them, below a marker's bar and around a boss bar in two rows and in one; no allocation in the packers; and the marker file's widget definitions (the marker's and three boss bars') equal to the oracle's. |
| `test_status.lua` | `HealthbarsStatus.lua`, the DoT and debuff indicators' status engine, on its own (`support/status_engine.lua`): the registry against the buff template fixture, the oracle's order and the mod's settings (every dropdown value has its own text; defaults as 26.10.24, Melee damage taken's text fallback included), validation (a bad entry raises in tests; otherwise only it is off, with one log line), values worked out by hand, Time (s), keywords and their buff names, relevance by breed, the categories and `ANY`, one settings resolution per key and none that allocates, one read of the buff list with raw fields and getters only where a field is missing, the same states from raw fields only, getters only and hidden extension fields, no allocation over 1,000 polls and no buff or extension kept, the shown baseline (unchanged polls, a countdown, a clear), the signature (a clear keeps it, a stale one is reported gone, `Status.step`), the cached texts over their ranges, the signature's percent guard over all 225,791 reachable Increased damage taken values, state reuse (`reset_state` equals `new_state` and allocates nothing), `present` and the poll schedule. Then, before the marker file uses the engine, the engine polled in the oracle's poll frames over the parity scenarios and seeded fights (`support/status_probe.lua`: the oracle's entries, signature changes and slot contents), and planted defects in the engine and the packing (`support/status_mutants.lua`, `Mutants.ENGINE`) that must each be caught. |
| `test_status_parity.lua` | The DoT and debuff indicators, on the markers and the boss bars, against an oracle: ddf28d8's `HealthbarMarker.lua` (`fixtures/legacy/`, pinned by its length and hash) run side by side with the current one on one buff extension and compared after every frame (`support/status_parity.lua`). Groups of scenarios (`support/status_scenarios.lua`): every indicator in every display mode, combinations, settings timing, lifecycle, breeds, Stagger, boss bars, and seeded random fights. A forced schedule makes the oracle poll in the frames the current marker polled, so a different poll schedule is compared for what it shows; a self-test runs the oracle on random schedules against itself, and a miscounted poll must fail. Planted defects in the oracle (`support/status_mutants.lua`) must each be caught. Also the fixtures (the icons and colours `Healthbars.lua` builds, the buff templates and their game lines), the fake buff extension's rules and the driver's settings order. The template lines need the game source. |
| `bench/` | The in-game benchmark harness, `hb-bench.sh` to send it commands through LuaExec's `dt-cli`, and the measurement protocol ([`bench/README.md`](bench/README.md)). |
| `support/env.lua` | A fresh global table per test with Lua's standard library, the game's additions the mod uses, a DMF-like `mod` object that records hooks and log lines, and small stand-ins for engine globals (also those Path R reads when its element is first created: a pinhole camera, `Gui2`, `Unit` positions). Reading a global or requiring a path without a stand-in raises an error. `ScriptUnit.extension` returns nil for a missing extension, as the game's does. `Env.new({ sources = { [path] = text } })` runs a text instead of a file, for mutants. |
| `support/game_modules.lua` | Stand-ins for the game modules the mod requires. `Env.new({ game_modules = { path } })` runs the game's own file for a path instead (see above). |
| `support/marker_driver.lua` | One marker driven by hand: the real template, `on_enter` and update function on a widget built from the template's definition, with health, shields and kills under the test's control. For the status indicators also another marker file, a breed and a buff extension, settings changed in `Healthbars.lua`'s order (`set`), per-enemy features, the Psykhanium's full-debug flag, the Stagger sources (with the gameplay clock they read), and boss bar indicator widgets. |
| `support/fake_buff_extension.lua` | A minion's buff extension built from `fixtures/buff_templates.lua`: the game's raw fields and getters, its rules for stacking, caps, refreshes, expiry, removal and keywords, call counters, and variants without raw fields, without methods, or with keywords a frame late. |
| `support/status_parity.lua`, `support/status_scenarios.lua`, `support/status_mutants.lua` | The status parity pair, its scenarios and its mutant framework (see `test_status_parity.lua`); the pair also runs the oracle's side alone, for the probe. |
| `support/status_engine.lua`, `support/status_probe.lua` | A standalone status engine with the mod's default settings, the fixtures' icons and colours and a Stagger source the test sets; and the probe, which runs the oracle marker and a standalone engine on one buff extension and compares them after every frame in which the oracle polled (see `test_status.lua`). |
| `support/records_world.lua` | A small game for `HealthbarsRecords.lua`: host or client health extensions that fail the test when read after death, `unit_died`, an attack report ring, shields, a frame loop and the container invariants. |
| `support/runtime_world.lua` | `records_world.lua` with Path R's whole element: the managers the runtime reads (game session, unit spawner, attack reports, health system, a game mode manager that answers rays a frame later, `Managers.event`, `Managers.ui`), engine stand-ins that record their calls or reuse tables, and a UIHud that creates, updates, draws and destroys the element as `ui_hud.lua` does. |
| `support/files.lua` | The mod's Lua files, for `check_globals.lua`. Add new files here. |
| `fixtures/` | Game data the tests need (breeds, buff settings, the buff templates the indicators read), each with the game file and line it was copied from; `settings_26_10_24.lua`, the settings of the last release; `status_colors.lua`, the indicators' icons and colours as `Healthbars.lua` sets them; and `legacy/HealthbarMarker_ddf28d8.lua`, the status indicators' oracle (see `test_status_parity.lua`). |
| `tools/dump_settings.lua` | Writes a settings fixture like `fixtures/settings_26_10_24.lua` for a released version. |

The offline benchmark and draw-call recorder are PR #360's, in `scripts/bench/healthbars/`.

## Writing a test

A test file returns an array of `{ name, function(t) ... end }` and is added to `TEST_FILES` in `run.lua`. `t` has
`ok`, `eq`, `near`, `same` (deep comparison), `raises`, `fail` and `skip`, `t.need_game_source()` for a test that runs
game files, plus `t.Env` to create an environment:

```lua
local env = t.Env.new({ settings = { bleed = true } })

env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

local template = env:load("Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua")
```

Stand-ins hold only what the mod reads. When a test needs more game data, copy it into `fixtures/` with the game file
and line it came from (game version 1.14.1), rather than guessing its shape.

A deliberate change to what these tests pin down (a hook, a package, a widget pass, a setting's default) updates the
expectation in the same commit and says why in the commit message. A changed default also needs a settings migration:
DMF saves the default of every setting that has no saved value when it first loads the options
(`dmf/scripts/mods/dmf/modules/core/options.lua:720`), so a new default never reaches existing players.
