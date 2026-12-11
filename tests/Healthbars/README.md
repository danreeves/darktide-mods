# Healthbars tests

Pure-Lua checks that run outside the game with [LuaJIT](https://luajit.org/) 2.1. Run them from the repository root
before every commit that touches `Healthbars/`:

```sh
luajit tests/Healthbars/run.lua
luajit tests/Healthbars/check_globals.lua
```

`run.lua` takes an optional filter (`luajit tests/Healthbars/run.lua settings` runs only `test_settings.lua`). Both
scripts exit with code 1 on a failure. The game runs Lua with the JIT compiler off, so `run.lua` turns it off too.

## What is here

| Path | Purpose |
|---|---|
| `run.lua` | Runs the test files listed in it and prints one line per test. |
| `check_globals.lua` | Compiles every mod file and lists the globals it reads and writes, from the bytecode (`GGET`/`GSET`, as `luajit -bl` shows them). A read of a name outside the allowlist is most likely a typo or a missing `local`; any write is a leak. `--list` prints everything. |
| `test_load.lua` | Every mod file loads; the `.mod` file, the hooks registered at load and the marker widget's passes are what the current version has. |
| `test_settings.lua` | Setting ids are unique, every setting and dropdown option has an English text, and every setting of 26.10.24 keeps its id, type, default, dropdown values and range. |
| `test_packages.lua` | The #252 package references of PR #361: one `"Healthbars"` reference per package the `.mod` file declares, none taken or released by a reload, unknown packages skipped. |
| `test_lifecycle.lua` | Teardown on disable and on a reload (not at game exit), the Psykhanium's vanilla bars handed back on disable, the resync, destroyed HUD elements, the boss definitions hook, husk health extensions and the Animation Events registration. |
| `test_marker.lua` | One marker driven through its real `on_enter` and update function (`support/marker_driver.lua`): kill damage from the unit's own max health, read once; the DPS clock from first damage to death; enemies damaged before the marker was created or first updated. |
| `test_bench.lua` | Drives the in-game benchmark harness through simulated frames: install and remove rules, block recording, the knobs, boss encounters, the per-marker probe, and `probe`'s engine call costs and 1-px floor. |
| `bench/` | The in-game benchmark harness, `hb-bench.sh` to send it commands through LuaExec's `dt-cli`, and the measurement protocol ([`bench/README.md`](bench/README.md)). |
| `support/env.lua` | A fresh global table per test with Lua's standard library, the game's additions the mod uses, a DMF-like `mod` object that records hooks and log lines, and small stand-ins for engine globals. Reading a global or requiring a path without a stand-in raises an error. |
| `support/game_modules.lua` | Stand-ins for the game modules the mod requires. |
| `support/files.lua` | The mod's Lua files, for `check_globals.lua`. Add new files here. |
| `fixtures/` | Game data the tests need (breeds, buff settings), each with the game file and line it was copied from, and `settings_26_10_24.lua`, the settings of the last release. |
| `tools/dump_settings.lua` | Writes a settings fixture like `fixtures/settings_26_10_24.lua` for a released version. |

The offline benchmark and draw-call recorder are PR #360's, in `scripts/bench/healthbars/`.

## Writing a test

A test file returns an array of `{ name, function(t) ... end }` and is added to `TEST_FILES` in `run.lua`. `t` has
`ok`, `eq`, `near`, `same` (deep comparison), `raises` and `fail`, plus `t.Env` to create an environment:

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
