# Healthbars benchmark harness

`hb_bench.lua` measures what Healthbars costs per frame in the running game. It is a development tool and never
ships with the mod: it runs through the `dt-cli` of [LuaExec](https://www.nexusmods.com/warhammer40kdarktide/mods/1016),
and `hb-bench.sh` sends one command at a time:

```sh
export DTCLI="<game>/mods/LuaExec/bin/dt-cli.exe"
tests/Healthbars/bench/hb-bench.sh '{ op = "probe" }'
```

The reply is JSON. Times are in µs per frame unless a field says otherwise. `test_bench.lua` in the parent folder
checks the harness against simulated frames.

## How it measures

The harness replaces a few class functions with timing wrappers. It doesn't use DMF hooks, which allocate on every call
and can't be removed. A replaced function is restored only while it still holds the harness's own wrapper.

| Probe | What it times |
|---|---|
| `upd` | `HudElementWorldMarkers.update`, which contains `_calculate_markers` and every marker's update function |
| `calc` | `HudElementWorldMarkers._calculate_markers` |
| `fn`, `fn_calls` | Healthbars marker update functions, only after `wrap_fn` |
| `drw` | `HudElementWorldMarkers._draw_markers` |
| `boss` | `HudElementBossHealth.update` and `draw` |
| `atk` | `AttackReportManager.add_attack_result`, timed on the attack-report manager instance: Healthbars registers and switches its own hook on the class at runtime, and DMF finds a hook by the class field's current value |
| `kb` | Lua memory allocated inside `upd` and `drw` (a GC step inside makes it smaller or negative) |
| `gc_ms` | The engine's GC time for the frame, from `Profiler.lua_stats()` |
| `frame_ms` | Frame time, from the `dt` the HUD passes to the world-marker update |
| `total_us` | `upd + drw + boss + atk`, the number the comparisons use |
| `calc_excl_us` | `calc - fn`: the world-marker system's own work, with `wrap_fn` |

All timing goes through `Application.query_performance_counter` and `Application.time_since_query`. Frames are
recorded in blocks: a block applies its condition, discards `drop` frames, then records `frames` frames into buffers
allocated when the run starts. Nothing is logged per frame.

Conditions:

| Condition | Meaning |
|---|---|
| `{ enabled = true }` | Healthbars on |
| `{ enabled = false }` | Healthbars off, through DMF. This removes its markers; turning it back on recreates them in the dropped frames. |
| `{ sleep = true }` | Every Healthbars marker is out of reach (`max_distance = -1`): the world-marker system skips its projection and drawing, but still calls its update. |
| `{ visible = true }` | Every Healthbars bar stays visible, as if it had just taken damage |

`wrap_fn` adds about `qpc_mark_and_read_us` (from `probe`) to `upd` and `calc` per Healthbars marker. Run the
comparison numbers without it, and use it only for the split of `calc`.

## Rules

- Run `{ op = "remove" }` before any mod reload. A swapped field left in place during a reload confuses DMF's hook
  records.
- Never in a public mission. In a private Mission Board mission, only a passive capture as a client: no `spawn`, `despawn`, `despawn_all`, boss-bar or enemy-loop commands. Spawning and despawning work only as host, in the Psykhanium.
- Use a minimal load order: DMF, Healthbars, LuaExec. UIThrottle throttles marker updates, and other mods hook the
  world markers. Run one extra set with UIThrottle on if real-world numbers are wanted.
- Turn frame generation off and keep the resolution fixed.
- The harness counts frames in the world-marker element's update. A second HUD, such as a spectator HUD, would count
  twice; the Psykhanium has one.

## Commands

| `op` | Does |
|---|---|
| `probe` | LuaJIT version and JIT state, `jit.profile` availability, clock resolution and cost, `Profiler.lua_stats()`, Lua heap, game mode, host or client, Healthbars and UIThrottle state, markers by type |
| `status` | Installed swaps, Healthbars markers alive, drawn and visible, spawned units, knobs, changed settings, the run's progress |
| `install`, `remove` | Install or remove the timing wrappers. `remove` also ends a run, restores the knobs, and turns Healthbars back on if the harness turned it off. |
| `wrap_fn`, `unwrap_fn` | Time every Healthbars marker update |
| `start` | Start a run: `pattern` (condition names in order) or `a`, `b` and `repeats` for ABBA, plus `conditions`, `frames` (300) and `drop` (60) |
| `results`, `raw`, `clear` | Per-block summaries (mean, median, P95, P99, max) and per-condition means with standard errors; one block's raw series (`block = n`); forget the results |
| `spawn` | Queue `count` enemies of `breed`, passive with perception off, on a grid `min_distance` to `max_distance` m (10-20) ahead of the camera, `spacing` m apart (1.5) |
| `despawn`, `despawn_all` | Despawn the harness's enemies, or every minion |
| `show_boss_bars`, `hide_boss_bars` | Start or end a boss health bar for each spawned enemy that has one. The boss HUD ignores encounters in the Psykhanium, so the harness hides the game mode from that check during the call only. |
| `stop_enemies_loop`, `start_enemies_loop` | Stop or restart the Psykhanium's own respawning enemies |
| `settings_apply`, `settings_restore` | Set Healthbars settings (`values = { id = value }`) with notification, keeping each first old value; restore them all |
| `collect_garbage` | Two full collections, with the heap size before and after |

## Protocol: the acceptance scene

1. Start the game with the build under test and the minimal load order, and enter the Psykhanium. Face an open area.
2. `{ op = "probe" }`, and keep the reply with the results.
3. Clear the range:
   - `{ op = "stop_enemies_loop" }`;
   - `{ op = "despawn_all" }`.
4. Healthbars only, for Ragers:

   ```lua
   { op = "settings_apply", values = {
     psykhanium_healthbar_behavior = "normal", show_bar = true, show_damage_numbers = false, show_dps = false,
     show_armour_type = false, renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true,
     renegade_berzerker_show_damage_numbers = false, renegade_berzerker_show_dps = false,
     renegade_berzerker_show_info_label = false, renegade_berzerker_show_dots = false,
     renegade_berzerker_show_debuffs = false } }
   ```

5. `{ op = "spawn", count = 80, breed = "renegade_berzerker" }`. The queue spawns one enemy per frame. Wait until
   `status` shows 80 units and 80 alive markers, then about 5 s more.
6. `{ op = "collect_garbage" }`, `{ op = "install" }`, then `{ op = "start", repeats = 4 }` (ABBA of on and off,
   16 blocks of 300 frames, 8 per condition). Poll `status` every few seconds, no more often, until the run is done; then save
   `{ op = "results" }`.
7. The same with these conditions, each against `off`:
   - `conditions = { vis = { visible = true }, off = { enabled = false } }, a = "vis"`;
   - `conditions = { sleep = { sleep = true }, off = { enabled = false } }, a = "sleep"`.
8. Split of `calc`: `{ op = "wrap_fn" }`, then `{ op = "start", pattern = { "on", "on" }, conditions = { on = {} } }`
   and the same for `sleep`; then `{ op = "unwrap_fn" }`.
9. Repeat steps 5-8 with 0, 8 and 30 enemies (`despawn` first) where the comparison needs them.
10. Clean up:
    - `{ op = "remove" }`;
    - `{ op = "settings_restore" }`;
    - `{ op = "despawn" }`;
    - `{ op = "start_enemies_loop" }`.

Result files stay outside the repository; the performance report records the summaries.

## Reading the numbers

- **Healthbars' cost:** `conditions.on.total_us_median_of_medians - conditions.off.total_us_median_of_medians`, the median metric of the performance report; the same difference of `total_us_mean`, with both `total_us_stderr`, shows how stable the run was.
- **Forced-visible cost:** the same with `vis`.
- **World-marker floor** (gate R in the modernization plan): the cost of keeping the markers in the world-marker
  system once their own update returns at once.

  ```text
  floor ≈ (total(sleep) - total(off)) from step 7  -  fn(sleep) from step 8
  ```

  `fn` includes part of one clock read per call, so the true floor lies between this value and this value plus
  `fn_calls × qpc_mark_and_read_us`. Compare it with `on - off` of 26.10.24.
