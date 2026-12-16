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
| `boss` | `HudElementBossHealth.update` and `draw`: `boss_upd + boss_drw` |
| `boss_upd`, `boss_drw` | `HudElementBossHealth.update` (Healthbars' hook on it included, and DMF's dispatch of it) and `HudElementBossHealth.draw` |
| `boss_kb` | Lua memory allocated inside `boss_upd` and `boss_drw`, DMF's dispatch of the hooked update included |
| `atk` | `AttackReportManager.add_attack_result`, timed on the attack-report manager instance: Healthbars registers and switches its own hook on the class at runtime, and DMF finds a hook by the class field's current value |
| `r_upd`, `r_drw` | Path R's update and draw: the `update` and `draw` of its runtime table, `get_mod("Healthbars")._hb_runtime`. Its HUD element (`HudElementHealthbarsOverhead`) calls them through the table at every call, and the table stays the same across HUDs and renderer switches, so the swaps go there. 0 while the world markers draw the bars |
| `r_drawn` | Bars Path R drew in the frame (the runtime's `n_drawn`) |
| `ring` | Attack reports written in the frame: the step of the attack report manager's write index |
| `kb` | Lua memory allocated inside `upd`, `drw`, `r_upd` and `r_drw` (a GC step inside makes it smaller or negative) |
| `gc_ms` | The engine's GC time for the frame, from `Profiler.lua_stats()` |
| `frame_ms` | Frame time, from the `dt` the HUD passes to the world-marker update |
| `total_us` | `upd + drw + boss + atk + r_upd + r_drw`, the number the comparisons use |
| `calc_excl_us` | `calc - fn`: the world-marker system's own work, with `wrap_fn` |

All timing goes through `Application.query_performance_counter` and `Application.time_since_query`. Frames are
recorded in blocks: a block applies its condition, discards `drop` frames, then records `frames` frames into buffers
allocated when the run starts. Nothing is logged per frame.

The frames are counted in the world-marker element's update, but a block's condition is applied in a swap of
`UIManager.update`, at the start of the next frame. A condition turns Healthbars off or on through DMF or switches its
renderer, and DMF then takes Path R's element out of the HUD's element array or appends it. `UIHud.update` and
`UIHud.draw` walk that array with a limit fixed when the loop starts
(`scripts/managers/ui/ui_hud.lua:373-375, 427-429`), so an element taken out during the world-marker update would
leave the loop a nil to index and crash the game. The frame in which a block starts still runs under the previous
condition and is dropped on top of `drop`.

Conditions:

| Condition | Meaning |
|---|---|
| `{ enabled = true }` | Healthbars on |
| `{ enabled = false }` | Healthbars off, through DMF. This removes its markers; turning it back on recreates them in the dropped frames. |
| `{ sleep = true }` | Every Healthbars marker is out of reach (`max_distance = -1`): the world-marker system skips its projection and drawing, but still calls its update. With Path R: its draw returns before any camera work (`dev.sleep`), its update still runs. |
| `{ visible = true }` | Every Healthbars bar stays visible, as if it had just taken damage. With Path R: every tracked enemy becomes a record whose window stays open (`dev.force_visible`). |
| `{ renderer = "r" }`, `{ renderer = "markers" }` | Switches the renderer through Healthbars' development switch `dev_set_renderer` while Healthbars is on (a condition that turns it off switches nothing). The renderer stays for the following blocks until another condition names one. |
| `{ los_assume_clear = true }` | Path R's new records start in clear view instead of hiding until their first ray's result (`dev.los_assume_clear`). Only the start value: a blocked result still fades the bar out within 0.1 s. |
| `{ los_clear = true }` | Every line-of-sight result of Path R counts as clear for the whole block (`dev.los_clear`), so every bar in view is drawn; the rays still go out and their cost stays in the numbers |
| `{ frustum_check = true }` | Path R's draw also asks `Camera.inside_frustum` for every record in reach (`dev.frustum_check`), behind the camera and before its near plane too, and counts where the engine disagrees with its own test on the pixel and the depth: `frustum_checks` and `frustum_mismatches` in the Path R counters, the mismatches split into `frustum_draw_only` (drawn, the engine says outside), `frustum_engine_only_screen` (the engine says inside, the pixel is off the screen: pixel space or field of view) and `frustum_engine_only_near` (the engine says inside, the depth is not past `Camera.near_range`). It adds that call's cost, so leave it out of timed blocks |

Path R's knobs live in its runtime's `dev` table; every block sets all four from its condition, and the final state after a run is `{ enabled = true }` with the knobs off. A renderer switch, and Path R's line of sight after `visible` turns its enemies into records (at most 8 first rays per frame), need dropped frames: keep `drop` at 30 or more (the default is 60).

`wrap_fn` adds about `qpc_mark_and_read_us` (from `probe`) to `upd` and `calc` per Healthbars marker. Run the
comparison numbers without it, and use it only for the split of `calc`.

The status engine of the DoT and debuff indicators (`HealthbarsStatus.lua`) is read through the function the marker
template hands it out by, `template.get_status()`: the template registered in the world-marker element, or a live
marker's copy. Its counters run over the life of the mod's load: `polls` (status polls), `buffs_scanned` (buffs those
polls read), `fallbacks` (reads that went through a getter because a raw field was missing; 0 expected),
`resolves` (settings resolutions) and `percent_formats`. `status_per_frame` gives the polls, buffs read and fallbacks per
recorded frame of a block. They are there only while the world markers draw the bars and Healthbars is on (with Path
R, or Healthbars off, no marker template is registered, so they are left out, although the boss bars still poll).
`status_engine.schedule` is the poll schedule, `staggered` unless the session flag
`persistent_table("dev").status_schedule` was `legacy` at the mod's load.

The boss bar writes come from the layout's counters the same way (`HealthbarsLayout.lua`'s `Layout.counters`, the
second value of `template.get_status()`): `boss_writes`, the boss bar indicator widgets written. A block gives them at
its recording's start and end (`boss_at_start`, `boss_at_end`) and per recorded frame (`boss_writes_per_frame`); they are
left out for a Healthbars without the counters, and while the status engine is.

## Rules

- Run `{ op = "remove" }` before any mod reload. A swapped field left in place during a reload confuses DMF's hook
  records.
- Never in a public mission. In a private Mission Board mission, only a passive capture as a client: no `spawn`, `despawn`, `despawn_all`, boss-bar or enemy-loop commands. Spawning and despawning work only as host, in the Psykhanium.
- Use a minimal load order: DMF, Healthbars, LuaExec. UIThrottle throttles marker updates, and other mods hook the
  world markers. Run one extra set with UIThrottle on if real-world numbers are wanted.
- Turn frame generation off and keep the resolution fixed.
- The harness counts frames in the world-marker element's update. A second HUD, such as a spectator HUD, would count
  twice; the Psykhanium has one. Path R's element has the world-marker element's visibility groups, so it updates and
  draws in exactly those frames.

## Commands

| `op` | Does |
|---|---|
| `probe` | LuaJIT version and JIT state, `jit.profile` availability, clock resolution and cost, `Profiler.lua_stats()`, Lua heap, game mode, host or client, Healthbars and UIThrottle state, Healthbars' renderer and whether it has Path R, markers by type; engine call costs, the 1-px floor and the HUD render pass (see below) |
| `status` | Installed swaps, Healthbars' renderer, Healthbars markers alive, drawn and visible, Path R's knobs, the mode UIThrottle gave its element (`exempt` expected) and its counters (`dev_snapshot`), the status engine's poll schedule and counters (`status_engine`, below), the boss bars (`boss`: `force_writes`, whether a renderer is kept for `boss_names`, the boss bar writes so far, `progress_bar_open`: whether a stand-in progress bar is open), spawned units, knobs, changed settings, the run's progress |
| `install`, `remove` | Install or remove the timing wrappers (Path R's two only with a Healthbars that has it) and the `UIManager.update` swap that applies the conditions; `start` refuses to run without that swap. `remove` also ends a run, drops a condition not yet applied, restores the knobs (Path R's too, once the harness set them), turns Healthbars back on if the harness turned it off, switches back to the renderer from before the harness's first switch, and closes a stand-in progress bar (`progress_bar`). |
| `wrap_fn`, `unwrap_fn` | Time every Healthbars marker update |
| `start` | Start a run: `pattern` (condition names in order) or `a`, `b` and `repeats` for ABBA, plus `conditions`, `frames` (300) and `drop` (60) |
| `results`, `raw`, `clear` | Per-block summaries (mean, median, P95, P99, min, max; with Path R also its counters when the block's recording started and ended, `r_at_start` and `r_at_end`, and `r_us_per_drawn_bar`; the status engine's counters at the same two points, `status_at_start` and `status_at_end`, and `status_per_frame`) and per-condition means with standard errors, with Path R's bars drawn (`r_drawn_mean`, and `r_drawn_min`, the fewest in any frame); one block's raw series (`block = n`); forget the results |
| `spawn` | Queue `count` enemies of `breed`, passive with perception off, on a grid `min_distance` to `max_distance` m (10-20) ahead of the camera, `spacing` m apart (1.5) |
| `despawn`, `despawn_all` | Despawn the harness's enemies, or every minion |
| `show_boss_bars`, `hide_boss_bars` | Start or end a boss health bar for each spawned enemy that has one. The boss HUD ignores encounters in the Psykhanium, so the harness hides the game mode from that check during the call only. |
| `boss_dump` | Per boss health element (the HUD's and the spectator HUD's): its bars (group, unit, breed, encounter, alive, the indicators its state holds, and `name_width`: the boss name's width Healthbars measured for a top bar's layout, -1 when it could not, absent before it measured) and every group (its widgets, and Healthbars' indicator widget, in the group or, while it shows nothing, parked out of it (`parked`): name, node, `healthbars_dynamic`, `visible`, active flag, slot count, offset, and each placed slot's icon, text, position, `size` (its icon box's width: 25, or smaller in a row shrunk to fit its bar) and `font` (its number's font size), listed only while the widget holds a complete write: a widget never written has the engine's placeholder material in every icon; `node`, its health widget's node: `health_bar` for the top line, `extra_anchor_center` for bars 3 to 6). On the top line also the name and the marks as Healthbars left them (8i): `name_y` (the name's offset y: -48 where vanilla puts it, 8 below the bar), `under` (Healthbars put the group in the layout with the name below the bar), `marks` (each grudge mark label and Literal Blight Marks icon the widget has: `id`, offset `y`, `dy` (the move Healthbars applied), `written` (the y it wrote), a label's `text`, an icon's `shown`) and `marks_bottom` (the bottom of Literal Blight Marks' lines the mover recorded). On bars 3 to 6, `push`: the push below the top bar above (8h; 0 without one), only from a Healthbars with the records below. Per element, `push`: the move of the whole boss HUD from Healthbars' record of the element (`mod._boss_push_records`): `applied` (UI px), `target`, `blocked`, `top_rel` (the reserved rows' top relative to the bar's centre; absent while nothing is reserved), `under`, the `occupants` the record found in the element's HUD (`compass` with `show` and `visible`, `progress` with `active`, `banner` with `visible`; `false` for one that HUD does not have) and `bottom`, B now, from Healthbars' own reader (`mod._boss_occupant_bottom`) at the HUD scale (`render_scale`); `{ recorded = false }` before the element's first update, absent for a Healthbars before 8i. Also which element Healthbars tracks, and `boss_force_writes`. Reads only. |
| `progress_bar` | `{ open = true }` shows the large objective progress bar, one of the three things the boss HUD moves down for (8i): the own HUD's `HudElementObjectiveProgressBar` gets a stand-in objective through its `event_objective_progress_bar_open`, as a mission's objective with a large progress bar opens it, but for that element only. The stand-in has what the element calls on it (`header()`, the bar's title "Healthbars bench"; `progression()`, `progress` from the command, 0 to 1, default 0.5; `ui_state()`, `"default"`). One at a time: a second `open` is refused while the first is shown. `{ open = false }` closes it, and so does `remove`. A stand-in left in an element that a new HUD replaced goes with that element. For FT-25 in the Psykhanium, which has no objective with a progress bar; an error without the element. |
| `boss_names` | Per bar of the HUD's boss element: the name as drawn (the health widget's text, the target's name with the leading space vanilla adds) and its width and height from `UIRenderer.text_size` with the name style's own font, size and text options, in the box of the widget's node, and `min_x`, where the drawn text starts in that box (`text_size`'s third value; a centred name has `min_x` = (box width - width) / 2), with the renderer the boss update was last given (after `install` and a frame). Widths only: where the glyphs start vertically comes from screenshots. Reads only. |
| `boss_grudge` | Adds the buffs of the first `count` (1 to 3) base grudge mark templates in use (`base_grudge_marks_templates.lua`) to the boss of bar `bar` (1), through its buff extension's `add_internally_controlled_buff` as the game applies them, so the bar shows that many grudge marks. For screenshots in the Psykhanium, as host: the buffs act as in a mission. |
| `boss_force_writes` | `{ on = true }`: before every timed boss update (outside `boss_upd`), every shown boss bar indicator widget is marked unwritten (`content.healthbars_indicator_active = false`), so Healthbars writes each again in every frame, as before increment 8: PF-17's A/B on one build without a reload. A hidden widget is left alone, as the writer before increment 8 skipped a bar with nothing to show. It is an upper bound of the cost before increment 8 while every drawn bar shows something (since a bar that shows nothing parks its widget out of the draw, which builds before increment 8 still walked, about 17 µs per widget in the game), not that cost: each forced write also records the state's shown baseline (`Status.mark_shown`) and the write's stamps, which the writer before increment 8 did not. Measured once offline, with the same forcing added to the offline bench's boss update (`heavy debuffs 3600 time boss=6`, three interleaved runs), that added about 1 µs to `boss_update_us` against the writer before increment 8 (two bars with indicators). `{ on = false }` stops it; `remove` turns it off. It works through the boss update swap, so `install` first. |
| `stop_enemies_loop`, `start_enemies_loop` | Stop or restart the Psykhanium's own respawning enemies |
| `settings_apply`, `settings_restore` | Set Healthbars settings (`values = { id = value }`) with notification, keeping each first old value; restore them all |
| `collect_garbage` | Two full collections, with the heap size before and after |

## Engine call costs and the 1-px floor (R-00)

`probe` also measures what single engine calls cost in the running game: the unit costs of a HUD element that draws
healthbars with `Gui2` itself instead of through world markers (Path R of the modernization plan). The performance
report keeps them (row R-00 of the regression tests); B0 below is the first in-game run of these calls, recorded there.

`call_costs.us` holds µs per call, net of an empty loop of the same length. Each loop makes 2,000 calls (`calls`)
inside the one frame of the exec, a `text_*` loop 250 (`text_calls`); all loops run three times, interleaved, and the
median of the three counts. `empty_us` is the 2,000-call empty loop's own cost per iteration.

| Name | Call |
|---|---|
| `vector3` | `Vector3(1, 2, 3)` |
| `color_create` | `Color.create(a, r, g, b)` |
| `rect_on`, `rect_off_alpha0` | `Gui2.rect`, 1 × 1 px in the top left corner at alpha 255; far off screen at alpha 0 |
| `bitmap_on`, `bitmap_off_alpha0` | `Gui2.bitmap` of the bar's end cap (`content/ui/materials/bars/simple/end`), the same two ways |
| `text_number_17`, `text_number_56` | `Gui2.slug_text` of the number `42` at 17 and 56.4 px: a damage number at its default size, and the newest number's size when its expand starts, (17 + 30) × 1.2 |
| `text_string_17`, `text_string_56` | The same with the string `"42"` |
| `text_label`, `text_dps` | `"Unyielding"` (10 glyphs, a label) and `"123 DPS"` at 14.4 px |
| `text_empty` | `""` at 14.4 px. Healthbars never draws it; it shows what a call costs without glyphs |
| `text_negative` | The number `42` at -17/60 px with alpha -255/60: a damage number's last frame at 60 fps, which the world markers draw with a size and alpha below 0 |
| `localize` | `Localize("loc_glossary_armour_type_resistant")`, a Lua function that answers from the localization manager's cache, as the world markers' info label calls it in every frame |
| `world_position_to_elements` | `Unit.world_position` of a minion's head node, then `Vector3.to_elements` |
| `has_extension` | `ScriptUnit.has_extension`, a Lua function |
| `game_object_field` | `GameSession.game_object_field(session, id, "damage")`, the read behind a client's health getters [src `scripts/extension_systems/health/husk_health_extension.lua:57-59`] |
| `world_to_screen`, `world_to_screen_to_elements` | `Camera.world_to_screen` of the minion's head, without and with `to_elements` |
| `inside_frustum` | `Camera.inside_frustum` of the same position |
| `rotation_to_elements` | `Quaternion.to_elements(Camera.local_rotation(camera))` |
| `hhbl_update_idle` | `HudHealthBarLogic:update` with an unchanged value, with the marker template's `bar_settings` |

- `hhbl_update_idle_bytes` is the Lua memory one idle `HudHealthBarLogic:update` allocates, in bytes.
- The unit calls need a live minion: the harness's own enemies first, then any other. Without a minion, a game object
  or a camera, the calls that need it are listed in `skipped` with the reason, and `world_to_screen` uses the origin.
  Without the font manager's data for the texts' font, the `text_*` calls are listed there too, and `localize` before
  the localization manager has set up `Localize`.
- The texts are drawn as Healthbars' logic pass draws its damage numbers, DPS reports and labels through
  `UIRenderer.draw_text` on the HUD renderer: the pass's font (`UIFontSettings.nameplates`) with the path array and render
  flags of `Managers.font:data_by_type`, the pass's box of 600 × 6, and the options `UIRenderer.script_draw_text` sets:
  material flags 0, the font's render flags, the colour, no render pass and no pixel snap, the values the HUD renderer
  gives them (B0 found no render pass flag and no base render pass, see `hud_render_pass`) [src
  `scripts/managers/ui/ui_renderer.lua:387-443`]. Each is white, 100 px below the top of the screen.
- The `Gui2` loops draw 2,000 one-pixel rects, 2,000 end caps and 250 of each text near the top left corner for one
  frame. The text loops are shorter so that one probe frame draws at most 6,000 texts (8 texts × 250 calls × 3 rounds,
  about 20,000 glyphs); 250 calls still take 100 to 500 µs a loop at 0.4 to 2.0 µs a text, far above the clock's
  resolution. With the B0 numbers the rects and end caps make the probe's frame about 13 ms longer, and the texts about
  2.4 to 12 ms more [expected]. `call_costs` is left out while a run is in progress, so no recorded frame stalls.
- `scale_floor` is `Gui.scale_vector3(Vector3(0.3, 0.3, 7), scale)`, the function UIRenderer scales positions and
  sizes with [src `scripts/managers/ui/ui_renderer.lua:837-838`], at `hud_scale` and at 1. `hud_scale` is
  `Hud.hud_scale()`, the scale UIHud sets for an element with `use_hud_scale` [src
  `scripts/managers/ui/ui_hud.lua:317-324, 380, 437`]. B0 found x and y floored to 1 px at both scales and z not scaled [runtime].
- `hud_render_pass` gives the HUD renderer's `render_pass_flag` and `base_render_pass` as text. B0 found both nil
  [runtime].

Run it as host in the Psykhanium with enemies about, after `stop_enemies_loop` and `spawn` if the range is empty. Run
`probe` three times and keep the replies: in B0 the `Gui2` values differed by up to 0.09 µs between runs, the others
by 0.03 µs or less [measured].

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

## Protocol: Path R (R1 gate)

The same scene as above, with Healthbars' Path R (`HudElementHealthbarsOverhead`):

1. Steps 1-5 above (80 Ragers, healthbar only).
2. `{ op = "collect_garbage" }`, `{ op = "install" }`; check that the reply has `Path R runtime.update: installed` and
   `Path R runtime.draw: installed`.
3. `{ op = "start", repeats = 4, conditions = { vis = { renderer = "r", visible = true }, off = { enabled = false } }, a = "vis" }`.
   Poll `status` until the run is done, then save `{ op = "results" }`. The gate counts only blocks in which Path R drew
   78 or more bars in every frame (`r_drawn_min` of the condition, `stats.r_drawn.min` of a block). If walls or other
   enemies block the view of some, run it again with `los_clear = true` in `vis`: the bars behind them are then drawn
   too, and the rays still go out. `los_assume_clear` does not help here: it only sets a new record's start value, and
   the first blocked result fades the bar out again.
4. The same with `{ renderer = "r" }` (idle: nothing damaged, nothing drawn) and with
   `{ renderer = "r", visible = true, sleep = true }` (R's floor: everything tracked and updated, nothing drawn), each
   against `off`; and the world markers in the same run for comparison: `{ renderer = "markers", visible = true }`.
5. Repeat with 8 and 30 enemies where the comparison needs them.
6. `status` shows UIThrottle's mode for the element; with UIThrottle on it must be `exempt`.
7. Clean up as above; `remove` also switches back to the renderer from before the run.

## Reading the numbers

- **Healthbars' cost:** `conditions.on.total_us_median_of_medians - conditions.off.total_us_median_of_medians`, the median metric of the performance report; the same difference of `total_us_mean`, with both `total_us_stderr`, shows how stable the run was.
- **Forced-visible cost:** the same with `vis`.
- **Path R per bar:** `r_us_per_drawn_bar` of a block, Path R's update and draw (block means) over the bars it drew.
  `total_us` already holds `r_upd` and `r_drw`, so `on - off` compares the two renderers the same way.
- **World-marker floor** (gate R in the modernization plan): the cost of keeping the markers in the world-marker
  system once their own update returns at once.

  ```text
  floor ≈ (total(sleep) - total(off)) from step 7  -  fn(sleep) from step 8
  ```

  `fn` includes part of one clock read per call, so the true floor lies between this value and this value plus
  `fn_calls × qpc_mark_and_read_us`. Compare it with `on - off` of 26.10.24.
