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
| `atk` | `AttackReportManager.add_attack_result`, timed on the attack-report manager instance: a Healthbars before R4 registers and switches its own hook on the class at runtime, and DMF finds a hook by the class field's current value; since R4 Healthbars hooks no attack report, so `atk` is the game's own work |
| `r_upd`, `r_drw` | Path R's update and draw: the `update` and `draw` of its runtime table, `get_mod("Healthbars")._hb_runtime`. Its HUD element (`HudElementHealthbarsOverhead`) calls them through the table at every call, and the table stays the same across HUDs and renderer switches, so the swaps go there. 0 while the world markers draw the bars (a build before R4) |
| `r_drawn` | Bars Path R drew in the frame (the runtime's `n_drawn`) |
| `r_texts`, `r_numbers`, `r_numbered`, `r_numbered_view`, `r_dps` | Path R's text counters in the frame (R2): texts drawn, damage numbers live, numbered candidates, numbered candidates in view, DPS reports drawn; `dev_snapshot`'s `texts_drawn`, `numbers_live`, `numbered_candidates`, `numbered_in_view` and `dps_reports`. Read from the runtime's own fields, which is what `dev_snapshot` copies (`HealthbarsRuntime.lua:501-504, 575-577, 610, 613`), in the Path R draw swap after its timed section, for the attached element and only while a block records; reads only, nothing allocated. 0 in a frame without Path R's draw and for a Healthbars before R2 |
| `r_grid_records`, `r_grid_icons`, `r_grid_texts`, `r_grid_glyphs`, `r_lane`, `r_status_only` | Path R's status counters in the frame (R3): records whose DoT and debuff slots it drew, their icons, their texts and the texts' characters, the enemies whose status poll timers run (its poll lane), and the records visible through an active indicator alone; `dev_snapshot`'s `grid_records`, `grid_icons`, `grid_texts`, `grid_glyphs`, `status_lane` and `status_only`, read from the runtime's and its records' own fields as the text counters are (`HealthbarsRuntime.lua:470-473, 505-508, 580-583, 620, 626`). 0 in a frame without Path R's draw and for a Healthbars before R3 |
| `m_grid_records`, `m_grid_icons`, `m_grid_texts`, `m_grid_glyphs` | The world markers' status slots in the frame: of each visible Healthbars marker (drawn, its widget visible with an alpha above 0, as `status` counts visible markers), the icons (`status_icon_1` to `status_icon_16` not nil) and texts (`status_stacks_1` to `status_stacks_16` not `""`) its slot passes draw (`998ccc2`'s `HealthbarMarker.lua:806-857`, frozen as `tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua`), the texts' characters, and the markers with at least one. Read in the `_draw_markers` swap after its timed section, only while a block records; reads only, nothing allocated. 0 while Path R draws the bars, so always from R4 on |
| `r_us` | `r_upd + r_drw` per frame (block statistics only) |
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
| `{ enabled = false }` | Healthbars off, through DMF. This removes its markers, or since R4 its element; turning it back on recreates them in the dropped frames. |
| `{ sleep = true }` | Every Healthbars marker is out of reach (`max_distance = -1`): the world-marker system skips its projection and drawing, but still calls its update. With Path R: its draw returns before any camera work (`dev.sleep`), its update still runs. |
| `{ visible = true }` | Every Healthbars bar stays visible, as if it had just taken damage. With Path R: every tracked enemy becomes a record whose window stays open (`dev.force_visible`). |
| `{ renderer = "r" }`, `{ renderer = "markers" }` | On a build with the renderer switch (before `ca4ac56`, R4-4), switches the renderer through Healthbars' development switch `dev_set_renderer` while Healthbars is on (a condition that turns it off switches nothing). The renderer stays for the following blocks until another condition names one. A Healthbars with Path R's runtime and no renderer switch (no `_renderer`, as from R4 on) draws with Path R alone: `"r"` holds there as it is, and `start` refuses `"markers"` (see "Protocol: R4, the default renderer"). The protocols below that name `renderer = "markers"` need a build before R4. |
| `{ los_assume_clear = true }` | Path R's new records start in clear view instead of hiding until their first ray's result (`dev.los_assume_clear`). Only the start value: a blocked result still fades the bar out within 0.1 s. |
| `{ los_clear = true }` | Every line-of-sight result of Path R counts as clear for the whole block (`dev.los_clear`), so every bar in view is drawn; the rays still go out and their cost stays in the numbers |
| `{ frustum_check = true }` | Path R's draw also asks `Camera.inside_frustum` for every record in reach (`dev.frustum_check`), behind the camera and before its near plane too, and counts where the engine disagrees with its own test on the pixel and the depth: `frustum_checks` and `frustum_mismatches` in the Path R counters, the mismatches split into `frustum_draw_only` (drawn, the engine says outside), `frustum_engine_only_screen` (the engine says inside, the pixel is off the screen: pixel space or field of view) and `frustum_engine_only_near` (the engine says inside, the depth is not past `Camera.near_range`). It adds that call's cost, so leave it out of timed blocks |
| `{ numbers = true }` | The harness hits its own enemies, one at a time, so that each bar keeps about one damage number, with either renderer (see below). Host in the Psykhanium only |
| `{ status = "free2" }`, `"free4"`, `"free6"`, `"dots"`, `"dots7"` | The harness keeps a load of damage-free debuffs or of DoTs on its own enemies, with either renderer (see below). Host in the Psykhanium only |

Path R's knobs live in its runtime's `dev` table; every block sets all four from its condition, and the final state after a run is `{ enabled = true }` with the knobs and the numbers and status conditions off. A renderer switch, and Path R's line of sight after `visible` turns its enemies into records (at most 8 first rays per frame), need dropped frames: keep `drop` at 30 or more (the default is 60).

### The numbers condition

`{ numbers = true }`, alone or with other fields (`{ renderer = "r", visible = true, numbers = true }`), hits the live minions the harness spawned, N of them when the condition goes on: every 2.5 s / N the next one in turn, so each one every 2.5 s, at most one hit a frame. A damage number lives 3 s and hits closer than 0.2 s merge, so each bar shows one number, two in the last 0.5 s before its next hit. Consecutive blocks with it keep its schedule; a block without it, the run's end and `remove` turn it off.

- **The hit** is `Attack.execute(unit, DamageProfileTemplates.knocked_down_tick, "target_index", 1, "target_number", 1, "power_level", 100, "hit_zone_name", "torso", "attacking_unit", <the local player's unit>, "attack_type", "melee", "is_critical_strike", false, "instakill", false, "triggered_proc_events", { on_hit = true, on_damage_dealt = true, on_kill = true, on_bleed_on_activated_hit_trait_hit = true })`: the call the game's knocked-down tick makes (`scripts/settings/buff/player_buff_templates.lua:118-123`), with the player as the attacker, as the game's test hooks hit a minion for a player (`scripts/game_states/game/state_gameplay_testify.lua:278-289`), and with every proc event the attack path raises for the attacker passed as already triggered, as the game passes them so that a hit does not proc twice (`attack.lua:181, 561-567, 600, 644, 688, 732`; `scripts/settings/buff/archetype_buff_templates/broker_buff_templates.lua:2127-2166`), so the hit raises none of the character's procs (see **The player**). On the host it deals the damage through `Damage.deal_damage` and writes the attack report with the player as the attacker (`scripts/utilities/attack/attack.lua:385, 396, 545`), so the world markers see the health change, and Path R the report and the change, as after the player's own hit. The profile has no impact power (`scripts/settings/damage/damage_profiles/common_damage_profile_templates.lua:602-639`), so nothing staggers; at power level 100 a hit deals 14 before the character's damage buffs (`power_level_settings.lua:21-54`, `damage_calculation.lua:235-246`): a white two-digit number, neither critical nor on a weakspot. There is no hit position, so the crosshair shows no hit marker (`attack_report_manager.lua:245-248`). The hit asks the minion to aggro, which the harness's enemies ignore, their perception being off (`attack.lua:1013-1018`, `scripts/utilities/minion_perception.lua:19-22`).
- **Where it runs:** in the `UIManager.update` swap, right after a queued condition is applied: at the start of the frame, before the HUD, outside every timed section. The hit's attack report passes the `atk` wrapper, which keeps none of its time; it counts in `ring`. The hit's own time lengthens that frame's `frame_ms`.
- **It never kills.** Before each hit the enemy must keep at least 50 % of its maximum health after a hit as large as the bound: 10 % of the maximum until a hit was measured since the condition went on, then twice the largest hit so far. Otherwise its turn stays empty. A hit larger than the bound it was allowed by stops the condition and the run, so only that hit could end below 50 %. An enemy that lost health between two of its hits (the tester's own hit, say) leaves the rotation for good; a dead enemy, or one whose perception is on, leaves its turn empty. A whole pass of empty turns stops the condition and the run; `run.error` and `status`'s `numbers.stopped` give the reason (despawn and spawn new enemies then).
- **Refused** outside the Psykhanium (game mode `shooting_range`), as a client, and without a live minion the harness spawned: `start` refuses, and a block whose condition is applied there ends the run. It hits only minions in the harness's list, never the player's unit or enemies the harness did not spawn; `despawn` and `despawn_all` stop it, and a run with it.
- **Allocation:** none in a frame without a hit. A hit allocates what the game's attack path allocates without procs: the box of the attack direction in its buff code (`attack.lua:587`), and whatever the stats hook (`attack.lua:870`) and the telemetry (`attack.lua:398`) add. `numbers.kb_per_hit` in a block's results measures it in the game; its rate is N / 2.5 hits a second, 32 with 80 Ragers.
- **The player:** the character's procs don't fire. With them, a talent like Kinetic Flayer (`psyker_smite_on_hit`: a smite at a hit on an elite, a special or a monster, at most every 12 s, `scripts/settings/buff/archetype_buff_templates/psyker_buff_templates.lua:1988-2087`, `scripts/settings/talent/talent_settings_psyker.lua:249-252`) would hit a Rager later in the buff update, outside the guard, with `psyker_smite_kill` (`scripts/settings/damage/damage_profiles/archetypes/psyker_damage_profile_templates.lua:143-186`), killing and staggering it, and a bleed, burn or electrocute blessing would put a DoT or a stagger on every target. What remains of a real hit for the player: a leech stat heals (`damage.lua:138-156`), and the stats hook records the damage (`attack.lua:870`). Any character will do.
- **Budget:** at 14 per hit an 850-health Rager (the lowest, `scripts/settings/difficulty/minion_difficulty_settings.lua:338-344`) takes 29 hits before the floor (each needs 425 + 2 × 14 health before it), about 72 s of the condition. `status` gives `numbers.lowest_health_share` and the enemies' `max_health`; spawn new enemies before each run with the condition.
- **Ramp:** every enemy has its first number 2.5 s after the condition goes on. A block with it that follows a block without it must drop 3 s of frames (`drop` = 3 × the frame rate) before it records; `r_text_counters.numbers_live.min` ≥ N shows that every bar held a number in every recorded frame.

### The status condition

`{ status = "free2" }` (or `"free4"`, `"free6"`, `"dots"`, `"dots7"`), alone or with other fields (`{ renderer = "r", visible = true, status = "free4" }`), keeps a load of debuffs or DoTs on the live minions the harness spawned, N of them when the condition goes on. A run names one load at most; consecutive blocks with it keep its schedule; a block without it, the run's end, `remove`, `despawn` and `despawn_all` turn it off.

| Load | Buffs (stacks) | Indicators in the default display modes | Period |
|---|---|---|---|
| `free2` | Brittleness (`rending_debuff` × 16, its cap), Melee damage taken (`ogryn_staggering_damage_taken_increase` × 1) | 2 icons, 1 text: Brittleness's centred "40%"; Melee damage taken shows its icon alone | 2 s |
| `free4` | `free2`'s, Skullcrusher (`increase_damage_received_while_staggered` × 8) and Thunderstrike (`increase_impact_received_while_staggered` × 8) | 4 icons, 3 texts ("8" twice) | 2 s |
| `free6` | `free4`'s, Empyric Shock (`psyker_force_staff_quick_attack_debuff` × 5) and Increased damage taken (Focus Target, `veteran_improved_tag_debuff` × 1) | 6 icons, 5 texts (Empyric Shock's "5", Increased damage taken's percent) | 2 s |
| `dots` | Bleed (`bleed`), Chordclaw Bleed (`bleed_long`), Burn (`flamer_assault`), Warpfire (`warp_fire`) and Toxin (`neurotoxin_interval_buff`) × 8 each, Phosphor Burn (`phosphor_burn` × 1), on enemies made unkillable | 6 icons, 5 texts ("8" each; Phosphor Burn its icon) | 1 s |
| `dots7` | `dots`'s and Sanctification (`holy` × 8), on enemies made unkillable: a load of its own, so that R-22's `dots` runs stay comparable (increment 14) | 7 icons, 6 texts | 0.5 s: Sanctification lasts 1 s before it drains (`scripts/settings/buff/weapon_buff_templates.lua:3120-3144`) |

- **A visit** gives one enemy each buff of its load up to its stack count, through its buff extension's `add_internally_controlled_buff`, with no owner unit, as the game adds Empyric Shock (`scripts/settings/buff/archetype_buff_templates/psyker_buff_templates.lua:3562`). A buff already at its count gets `refresh_duration_of_stacking_buff` instead, which moves its start time and adds no stack (`scripts/extension_systems/buff/buff_extension_base.lua:646-651`), so the enemy's indicators keep their signature after the first visit: no slot rewrite and no 5 s window. An add at the count would do the same only at a template's cap, where it moves the start time and adds no stack (`buff_extension_base.lua:614-644`). That holds for the debuffs with a duration, whose counts are their caps: a template that sets only `max_stacks`, as Skullcrusher's, Thunderstrike's and Empyric Shock's do, gets a `max_stacks_cap` equal to it when the game loads its templates (`scripts/settings/buff/buff_templates.lua:15-17`; 8, 8 and 5 in the game [runtime]). The DoTs of `dots` and `dots7` but Phosphor Burn are held at 8, below their caps, where each add would add a stack (`buff_extension_base.lua:484-512`). A timed buff ends on its duration however it was added (`scripts/extension_systems/buff/buffs/buff.lua:28-61`, `buff_extension_base.lua:221-233`), so each enemy is visited every period, shorter than each timed buff's duration (5 s for the debuffs, 10 s for Empyric Shock, 1 s for Sanctification, 1.5 s for Bleed and more for the other DoTs). When the condition goes on it checks the game's `BuffTemplates` for that and for each template's stack limit, and refuses a load whose templates changed. Focus Target has no duration: it is added once per enemy with `add_externally_controlled_buff`, kept by its local index, and removed by that index when the condition goes off (`scripts/extension_systems/buff/minion_buff_extension.lua:285-335`).
- **Where it runs:** in the `UIManager.update` swap, after a queued condition and the numbers condition's hit: at the start of the frame, outside every timed section. The visits are spread out: one enemy every period / N seconds, with 80 enemies one every 25 ms (`free*`), 12.5 ms (`dots`) or 6.25 ms (`dots7`), at most 4 in a frame; a frame that finds the schedule more than a period behind (a hitch) starts it again from there and counts as `late`. The first visit of an enemy adds its stacks (38 adds in `free6`), so the first period goes into the first block's `drop` (see the protocol).
- **Never touches the player:** only live minions in the harness's list, and no owner unit, so nothing reaches a player's buff extension (a buff's events go to its owner's extension too, `buff_extension_base.lua:1426-1451`) and a DoT's tick has no attacker (Bleed's is the enemy itself, `scripts/settings/buff/weapon_buff_templates.lua:253-332`). The condition makes no attack of its own.
- **Never kills, never staggers:** the debuffs deal no damage. The DoTs deal theirs through the game's `Attack.execute`, with damage profiles of no impact power (`scripts/settings/damage/damage_profiles/buff_damage_profile_templates.lua:301-356, 417-466, 652-683`), so nothing staggers (`scripts/utilities/attack/stagger_calculation.lua:66-93, 127-159`). The `dots` and `dots7` loads make their enemies unkillable first (`set_unkillable(true)`, `scripts/extension_systems/health/health_extension.lua:208-218`): their health falls to 0 and stays there, and from then on each tick's attack result is a death the enemy does not die (`scripts/utilities/attack/damage_taken_calculation.lua:566-576`). After the load goes off its enemies stay unkillable until each one's DoTs ran out (about 21 s at most: Phosphor Burn's 20 s and its last tick), checked one enemy a frame while no load is on, no timer section records and nothing is held (see "Protocol: increment 14, timers (D1)"), then `set_unkillable(false)`; a despawned enemy just leaves the list. The DoTs it waits for are every DoT indicator's templates, Sanctification's and Toxin's four included. `remove` makes those whose DoTs ran out killable at once and reports how many others stay unkillable, until a later install's frames or a despawn.
- **Refused** outside the Psykhanium (game mode `shooting_range`), as a client, and without a live minion the harness spawned, as the numbers condition is; also for a load other than the five, for two loads in one run, and for the `dots` or `dots7` load in a run with a numbers condition, whose hits its damage would stop (the guard skips an enemy hurt by something else). A block whose condition is applied where it can't run, or whose templates changed, ends the run; so does a visit that raises (`run.error`, `status`'s `status_load.stopped`).
- **Allocation:** none in a frame without a visit. A visit allocates what the game's buff code allocates: a buff instance at a first add, little or nothing at a refresh; a block's `status_load.kb_per_visit` measures it in the game.
- **The `dots` warm-up:** the enemies' health falls until it is 0; how long that takes was not measured. `status`'s `status_load.health_quiet_s` is the time since a visit last saw an enemy's health change: the warm-up is done once it is above 2 s. A block's `status_load.health_changes` is 0 once every enemy stays at 0. An unkillable enemy's damage still adds up (`health_extension.lua:208-218`), so its health stays at 0 after the load goes off; a later `dots` load makes it unkillable again before its first DoT and counts one health change per enemy at the first visits. Once its 1.5 s ran out, Bleed loses a stack at each 0.5 s tick (`scripts/settings/buff/weapon_buff_templates.lua:253-261`, `scripts/extension_systems/buff/buffs/interval_buff.lua:42-44, 55-62`), so a hitch that delays an enemy's 1 s visit by more than 0.5 s can cost it a stack, which the next visit adds back: it shows only as `adds` in that block.

`wrap_fn` adds about `qpc_mark_and_read_us` (from `probe`) to `upd` and `calc` per Healthbars marker. Run the
comparison numbers without it, and use it only for the split of `calc`.

The status engine of the DoT and debuff indicators (`HealthbarsStatus.lua`) is read through the function that hands it
out, `get_status()`: on a build before R4 the marker template's, from the template registered in the world-marker
element or a live marker's copy; since R4 the core's (`HealthbarsCore.lua`), through Path R's runtime (below). Its
counters run over the life of the mod's load: `polls` (status polls), `buffs_scanned` (buffs those polls read),
`fallbacks` (reads that went through a getter because a raw field was missing; 0 expected), `resolves` (settings
resolutions) and `percent_formats`. `status_per_frame` gives the polls, buffs read and fallbacks per recorded frame of
a block. While Path R draws the bars, or Healthbars is off, no marker template is registered (since R4 never), and the
harness reads the same engine through Path R's runtime, which keeps the same function (`runtime.get_status`,
`HealthbarsRuntime.lua:146-148`), so the counters run on across a renderer switch; they are left out only for a
Healthbars without the engine.
`status_engine.schedule` is the poll schedule, `staggered` unless the session flag
`persistent_table("dev").status_schedule` was `legacy` at the mod's load.

The boss bar writes come from the layout's counters the same way (`HealthbarsLayout.lua`'s `Layout.counters`, the
second value of `get_status()`): `boss_writes`, the boss bar indicator widgets written. A block gives them at
its recording's start and end (`boss_at_start`, `boss_at_end`) and per recorded frame (`boss_writes_per_frame`); they are
left out for a Healthbars without the counters, and while the status engine is.

## Rules

- Run `{ op = "remove" }` before any mod reload. A swapped field left in place during a reload confuses DMF's hook
  records.
- Never in a public mission. In a private Mission Board mission, only a passive capture as a client: no `spawn`, `despawn`, `despawn_all`, boss-bar or enemy-loop commands. Spawning and despawning work only as host, in the Psykhanium.
  A match through the Mission Board's queue is a public mission on a dedicated server, also for a tester alone: R4's
  session's first mission was one, and a passive capture ran there by mistake; its numbers were not used. A private
  mission needs a strike team of at least two players, so a client run needs a second player; alone, a solo-play mod
  makes the tester the host (2026-12-20).
- Use a minimal load order: DMF, Healthbars, LuaExec. UIThrottle throttles marker updates, and other mods hook the
  world markers. Run one extra set with UIThrottle on if real-world numbers are wanted.
- Turn frame generation off and keep the resolution fixed. Frame generation changes the game's own frame rate, the `dt`
  that `frame_ms` gives: with frame generation on it was about 79 fps here, against about 157 with it off
  (performance report 7.21) [measured]. Every per-frame cost that scales with time then doubles per frame: each
  enemy's status poll comes every 0.1 s, so 80 idle Ragers had about 10 due polls a frame instead of 5. Check
  `frame_ms` with a short run before the timed ones, for example
  `{ op = "start", pattern = { "idle" }, frames = 600, conditions = { idle = { renderer = "r" } } }` on the spawned
  Ragers, and compare its `stats.frame_ms.median` with the sessions in the performance report (about 6.4-6.8 ms with
  80 idle Ragers).
- From `dt-cli exec`, call `Application.render_config` only with keys the game's own Lua reads: `"settings"` with
  `"nv_framerate_cap"`, `"upscaling_mode"`, `"ffx_frame_gen_enabled"` or `"rt_reflections_enabled"` [src
  `scripts/managers/frame_rate/frame_rate_manager.lua:39`, `scripts/settings/options/render_settings.lua:643, 722, 1173`].
  With a key the render config lacks (`"settings", "dlss_g_enabled"`) it crashed the game: a native access violation,
  which `pcall` does not catch [runtime]. Read the user's settings with `Application.user_setting` instead, as the game
  does (`Application.user_setting("render_settings", "vertical_fov")`, `scripts/managers/camera/camera_manager.lua:91`):
  the game's two frame-generation options, `dlss_g` and `ffx_frame_gen` under `master_render_settings`, write
  `dlss_g_enabled` and `ffx_frame_gen_enabled` under `render_settings` [src
  `scripts/settings/options/render_settings.lua:219-288, 665-694`].
- The harness counts frames in the world-marker element's update. A second HUD, such as a spectator HUD, would count
  twice; the Psykhanium has one. Path R's element has the world-marker element's visibility groups, so it updates and
  draws in exactly those frames.
- Settings may change while the swaps are installed and during a run, through `settings_apply` or the mod options.
  Healthbars' setting handler (`Healthbars.lua`, `mod.on_setting_changed`) adds or removes no HUD element (before R4
  only markers in the world-marker element, through its resync) and hooks none of the swapped functions: the hooks it
  switches at runtime are on `BtStaggerAction`, and before R4 also on `AttackReportManager.add_attack_result`'s class
  field, which the harness's instance wrapper calls through. The conditions change no setting. A block that records
  across a change mixes two configurations, so measured runs change settings only between runs (R-17); during a run,
  only in one whose blocks are not used (R-19's toggles).
- A DMF reload and a game-state change (into or out of a mission, the Psykhanium or the Mourningstar) both save the
  mod settings, so `settings_restore` comes before either, and the settings file is checked afterwards. In R4's
  session a mission's text settings were still on when the tester left it, and the game saved them; they were
  restored and saved again about a minute later.
- Hits, kills and buffs run inside the frame. A hit through `Attack.execute` straight from `dt-cli exec` runs outside
  it and fails in the game's backstab check with `Vector3 expected, got userdata` [runtime]: the positions it reads
  from `POSITION_LOOKUP` [src `scripts/utilities/attack/attack_positioning.lua:18-21`] are the frame's Vector3
  temporaries [inferred]. Use the numbers condition, or a test-only scheduler that runs the call inside the frame
  (R4's session hooked one on `GameplayStateRun.update` through LuaExec's mod, for buffs, HUD rebuilds, setting
  changes mid-fight, the death and the rescue).

## Commands

| `op` | Does |
|---|---|
| `probe` | LuaJIT version and JIT state, `jit.profile` availability, clock resolution and cost, `Profiler.lua_stats()`, Lua heap, game mode, host or client, Healthbars and UIThrottle state, Healthbars' renderer (`"r"` for a Healthbars with Path R and no renderer switch) and whether it has Path R, markers by type; engine call costs, the 1-px floor and the HUD render pass (see below) |
| `status` | Installed swaps, Healthbars' renderer (as `probe` gives it), Healthbars markers alive, drawn and visible, Path R's knobs, the mode UIThrottle gave its element (`exempt` expected) and its counters (`dev_snapshot`), the status engine's poll schedule and counters (`status_engine`, below), the boss bars (`boss`: `force_writes`, whether a renderer is kept for `boss_names`, the boss bar writes so far, `progress_bar_open`: whether a stand-in progress bar is open), the numbers condition (`numbers`: `on`, its `targets` and `interval_s` while on, its counters `hits`, `kb`, `late`, `skipped_guard`, `skipped_gone`, `skipped_aware` and `skipped_foreign`, `max_hit` (the largest hit since it last went on), why it `stopped`, and the harness's live enemies: `live_units`, the first one's `max_health` and the `lowest_health_share`), the status condition (`status_load`: `on`, its `load`, `targets` and `period_s` while on, its counters `visits`, `adds`, `refreshes`, `skipped_gone`, `late`, `health_changes`, `kb`, `focus_added`, `focus_removed` and `made_killable`, why it `stopped`, `unkillable`: the enemies the `dots` loads and the timer session made unkillable that still are, and `health_quiet_s`), the timer session (`timer`: the recording section's number, whether it records, its frames and why it stopped; the holds and keyword pauses in force, the last hold's error, the `peer` the harness chose, and whether the census counts and its events), spawned units, knobs, changed settings, the run's progress |
| `install`, `remove` | Install or remove the timing wrappers (Path R's two only with a Healthbars that has it) and the `UIManager.update` swap that applies the conditions; `start` refuses to run without that swap. `remove` also ends a run, drops a condition not yet applied, restores the knobs (Path R's too, once the harness set them), turns Healthbars back on if the harness turned it off, switches back to the renderer from before the harness's first switch (a Healthbars without the switch was never switched), closes a stand-in progress bar (`progress_bar`), turns the numbers and status conditions off (the status condition removes its Focus Targets; the enemies of a `dots` load or the timer session whose DoTs still run stay unkillable, and `remove` says how many), and ends the timer session's tools: the recording section stops (its rows stay for `timer_dump`), every hold and keyword pause ends, the census stops and its swaps are restored with the others, and the status engine follows each buff extension's own peer again (`peer`). Each swap records the harness version that installed it; `start` and `timer_rec` refuse swaps of an older harness, whose wrappers run that harness's own code: those of the harness before R2 neither hit nor read Path R's texts, the first with the numbers condition let its hits raise the character's procs, those before R3 count no status slots, and those before increment 14 record no timer rows (`remove`, then `install`). |
| `wrap_fn`, `unwrap_fn` | Time every Healthbars marker update |
| `start` | Start a run: `pattern` (condition names in order) or `a`, `b` and `repeats` for ABBA, plus `conditions`, `frames` (300), `drop` (60) and `clear_results` (true). Refuses a `numbers` or `status` condition outside the Psykhanium, as a client, or without a live minion the harness spawned; a `status` other than the five loads, two loads in one run, and the `dots` or `dots7` load in a run with a numbers condition |
| `results`, `raw`, `clear` | Per-block summaries (mean, median, P95, P99, min, max; with Path R also its counters when the block's recording started and ended, `r_at_start` and `r_at_end`, `r_us_per_drawn_bar`, its text counters per recorded frame (`r_text_counters`: `texts_drawn` min, median, max and mean, `numbers_live`, `numbered_candidates`, `numbered_in_view` and `dps_reports` min, median and max) and `r_us_per_text`, the median of `r_upd + r_drw` over the median of `texts_drawn` where that is above 0; the status engine's counters at the same two points, `status_at_start` and `status_at_end`, and `status_per_frame`; with the numbers condition its hits in the recorded frames, `numbers`: `hits`, `hits_per_s`, `kb` and `kb_per_hit` (Lua KB allocated inside the hits, outside every timed section; a GC step inside one lowers it), `late` (frames that found the schedule more than an interval behind) and the skips by reason; `grid_counters`: min, median, max and mean per recorded frame of `r_grid_records`, `r_grid_icons`, `r_grid_texts`, `r_grid_glyphs`, `r_lane`, `r_status_only`, `m_grid_records`, `m_grid_icons`, `m_grid_texts` and `m_grid_glyphs`; with Path R since R3 `r_status_per_frame`, its status events per recorded frame from its counters at the block's start and end: `status_states` (states made), `status_ticks` (due poll ticks), `status_burns`, `status_repacks` (slot writes), `status_promotions` and `status_windows` (by a poll), and `reports` (the attack reports it read); with the status condition its work in the recorded frames, `status_load`: `load`, `visits`, `adds`, `refreshes`, `skipped_gone`, `late`, `health_changes`, `kb` and `kb_per_visit`, the Lua KB allocated inside the visits, outside every timed section) and per-condition means with standard errors, with Path R's bars drawn (`r_drawn_mean`, and `r_drawn_min`, the fewest in any frame) and texts drawn (`r_texts_mean`); one block's raw series (`block = n`); forget the results |
| `spawn` | Queue `count` enemies of `breed`, passive with perception off, on a grid `min_distance` to `max_distance` m (10-20) ahead of the camera, `spacing` m apart (1.5) |
| `despawn`, `despawn_all` | Despawn the harness's enemies, or every minion. Either stops the numbers and status conditions while they are on (the status condition removes its Focus Targets first), and a run with them (`run.error`). A run with neither condition goes on after them and records the next enemies: end it with `remove`, then `install` again (R4's session) |
| `show_boss_bars`, `hide_boss_bars` | Start or end a boss health bar for each spawned enemy that has one. The boss HUD ignores encounters in the Psykhanium, so the harness hides the game mode from that check during the call only. |
| `boss_dump` | Per boss health element (the HUD's and the spectator HUD's): its bars (group, unit, breed, encounter, alive, the indicators its state holds, and `name_width`: the boss name's width Healthbars measured for a top bar's layout, -1 when it could not, absent before it measured) and every group (its widgets, and Healthbars' indicator widget, in the group or, while it shows nothing, parked out of it (`parked`): name, node, `healthbars_dynamic`, `visible`, active flag, slot count, offset, and each placed slot's icon, text, position, `size` (its icon box's width: 25, or smaller in a row shrunk to fit its bar) and `font` (its number's font size), listed only while the widget holds a complete write: a widget never written has the engine's placeholder material in every icon; `node`, its health widget's node: `health_bar` for the top line, `extra_anchor_center` for bars 3 to 6). On the top line also the name and the marks as Healthbars left them (8i): `name_y` (the name's offset y: -48 where vanilla puts it, 8 below the bar), `under` (Healthbars put the group in the layout with the name below the bar), `marks` (each grudge mark label and Literal Blight Marks icon the widget has: `id`, offset `y`, `dy` (the move Healthbars applied), `written` (the y it wrote), a label's `text`, an icon's `shown`) and `marks_bottom` (the bottom of Literal Blight Marks' lines the mover recorded). On bars 3 to 6, `push`: the push below the top bar above (8h; 0 without one), only from a Healthbars with the records below. Per element, `push`: the move of the whole boss HUD from Healthbars' record of the element (`mod._boss_push_records`): `applied` (UI px), `target`, `blocked`, `top_rel` (the reserved rows' top relative to the bar's centre; absent while nothing is reserved), `under`, the `occupants` the record found in the element's HUD (`compass` with `show` and `visible`, `progress` with `active`, `banner` with `visible`; `false` for one that HUD does not have) and `bottom`, B now, from Healthbars' own reader (`mod._boss_occupant_bottom`) at the HUD scale (`render_scale`); `{ recorded = false }` before the element's first update, absent for a Healthbars before 8i. Also which element Healthbars tracks, and `boss_force_writes`. Reads only. |
| `progress_bar` | `{ open = true }` shows the large objective progress bar, one of the three things the boss HUD moves down for (8i): the own HUD's `HudElementObjectiveProgressBar` gets a stand-in objective through its `event_objective_progress_bar_open`, as a mission's objective with a large progress bar opens it, but for that element only. The stand-in has what the element calls on it (`header()`, the bar's title "Healthbars bench"; `progression()`, `progress` from the command, 0 to 1, default 0.5; `ui_state()`, `"default"`). One at a time: a second `open` is refused while the first is shown. `{ open = false }` closes it, and so does `remove`. A stand-in left in an element that a new HUD replaced goes with that element. For FT-25 in the Psykhanium, which has no objective with a progress bar; an error without the element. |
| `boss_names` | Per bar of the HUD's boss element: the name as drawn (the health widget's text, the target's name with the leading space vanilla adds) and its width and height from `UIRenderer.text_size` with the name style's own font, size and text options, in the box of the widget's node, and `min_x`, where the drawn text starts in that box (`text_size`'s third value; a centred name has `min_x` = (box width - width) / 2), with the renderer the boss update was last given (after `install` and a frame). Widths only: where the glyphs start vertically comes from screenshots. Reads only. |
| `boss_grudge` | Adds the buffs of the first `count` (1 to 3) base grudge mark templates in use (`base_grudge_marks_templates.lua`) to the boss of bar `bar` (1), through its buff extension's `add_internally_controlled_buff` as the game applies them, so the bar shows that many grudge marks. For screenshots in the Psykhanium, as host: the buffs act as in a mission. |
| `boss_force_writes` | `{ on = true }`: before every timed boss update (outside `boss_upd`), every shown boss bar indicator widget is marked unwritten (`content.healthbars_indicator_active = false`), so Healthbars writes each again in every frame, as before increment 8: PF-17's A/B on one build without a reload. A hidden widget is left alone, as the writer before increment 8 skipped a bar with nothing to show. It is an upper bound of the cost before increment 8 while every drawn bar shows something (since a bar that shows nothing parks its widget out of the draw, which builds before increment 8 still walked, about 17 µs per widget in the game), not that cost: each forced write also records the state's shown baseline (`Status.mark_shown`) and the write's stamps, which the writer before increment 8 did not. Measured once offline, with the same forcing added to the offline bench's boss update (`heavy debuffs 3600 time boss=6`, three interleaved runs), that added about 1 µs to `boss_update_us` against the writer before increment 8 (two bars with indicators). `{ on = false }` stops it; `remove` turns it off. It works through the boss update swap, so `install` first. |
| `stop_enemies_loop`, `start_enemies_loop` | Stop or restart the Psykhanium's own respawning enemies |
| `settings_apply`, `settings_restore` | Set Healthbars settings (`values = { id = value }`) with notification, keeping each first old value; restore them all |
| `collect_garbage` | Two full collections, with the heap size before and after |
| `timer_rec` | Increment 14's timer recorder (see "Protocol: increment 14, timers (D1)"). `{ start = true, units = { 1, 2 }, boss = 1, entries = { "chordclaw_bleed", ... }, frames = 12000 }` starts a section that watches harness enemies by their index in the harness's list (`status`'s units, in spawn order) and the target of a boss bar (a harness enemy too), each made unkillable first, as the `dots` load's are, and kept so while the section records; `entries` picks timed indicators (default: all eleven). `{ stop = true }` stops it; without either it answers the summary: per watch and indicator the frames in Time (s) that showed a text and those that showed `0`, `""` or `?`, a smoke view only, and the section's counts and why it stopped (`stop`, `remove`, or a full column: `full: frames` and the like). As host in the Psykhanium; needs `install` (its rows come from Path R's draw swap). Changes nothing but the enemies it makes unkillable; while it runs, `HealthbarsRenewals.lua`'s `note` is called through a wrapper that keeps which hits it noted, taken out by the stop or by `remove` |
| `timer_dump` | A recorded section's rows for `tests/Healthbars/tools/timer_check.lua`, after `timer_rec`'s stop: `{ part = "header" }`, then `{ from = 1, count = 2000 }`, `{ from = 2001 }` and so on while a reply's `more` is true; `{ part = "census", from = 1, count = 5000 }` the census's events, `{ part = "renewals", from = 1, count = 5000 }` the `renewals` log's rows. Each reply's `lua` field is a Lua chunk that returns the part; save each into a file of its own |
| `hold` | `{ unit = i, name = template, count = n, seconds = s, period = 0.3, owner = j }` keeps template `name` on harness enemy i at n stacks for s seconds (or until stopped): at the start of a frame every `period` seconds of gameplay time, below n it adds stacks up to n, at n it refreshes the buff (`refresh_duration_of_stacking_buff`) after checking that its instance exists; `owner`, another harness enemy, is the adds' owner unit, whose `burning_duration` stat a new burn takes. `{ unit, name, add = n }` adds n stacks once (a mid-drain re-add); `{ unit, name, add_duration = s }` calls `add_duration_of_stacking_buff` once. An enemy gets a DoT only once it is unkillable. A new hold of the same enemy and template replaces the old one. `{ stop = true }` releases every hold, or those of `unit` and `name`; `remove` too. As host in the Psykhanium, on the harness's own enemies, stacking templates only |
| `pause_kw` | `{ unit = i, keyword = "infinite_holy_debuff", seconds = 3 }` writes the keyword (or `infinite_flamer_assault_debuff`) into harness enemy i's keywords at the start of every frame of its span, after the buffs' update, whose rebuild takes it off again each time (`scripts/extension_systems/buff/buff_extension_base.lua:380-404`): Sanctification or Burn on it pauses (`scripts/extension_systems/buff/buffs/buff.lua:29-50`). `{ stop = true }` ends every pause; `remove` too. As host in the Psykhanium |
| `peer` | `{ peer = "client" }` or `"host"` has the status engine follow that peer's rules for Time (s) (`Status.set_peer`, never saved, reset by a reload), through the engine Path R's runtime hands out; `{}` goes back to each buff extension's own (`_is_server`); `remove` too. Anywhere |
| `glyphs` | `{ from = 10, to = 24, texts = { "8", "88", "~8", "~88", "?" } }` (the defaults) measures each text at each text size with `UIRenderer.text_size` as Path R draws a DoT's or debuff's number: `proxima_nova_bold` at the size times the HUD scale, in the slot's 25-unit box at the HUD scale, right and bottom: its `width` and `line_height` on one line (left and top in a 4,096-unit box: right-aligned without a box, the extents have no width), its `height` in the box, whether it `fits` the box's width and whether it `wraps` (taller in the box than on one line). Input for #158; changes nothing |
| `census` | `{ on = true }` counts what the server does with the timed indicators' templates on the harness's own enemies, through swaps of `MinionBuffExtension`'s methods (`class()` copies a base class's methods into the subclass, so the swaps go on the subclass): the buff RPCs it sends for them (`_add_rpc_synced_buff`, `_remove_rpc_synced_buff`), its renewals at the stack cap (`_check_max_stacks_cap` returning false: no RPC), the appliers' renewals (`refresh_duration_of_stacking_buff`: no RPC) and `add_duration_of_stacking_buff`; it logs each with its gameplay time, enemy, template and stacks for `timer_dump` (up to `events`, 20,000). `{}` answers the counts per template, with the stack counts at which renewals came (`refreshed_at`) and the longest frame; `{ on = false }` stops it and restores its swaps; `remove` too. As host in the Psykhanium |
| `renewals` | `{ on = true }` logs, on the harness's own enemies alive now, the server's renewals beside the hits Healthbars takes for them (see "Protocol: increment 14b, the renewing hits"): in every frame, per enemy and source in `HealthbarsRenewals.lua`'s `SLOT`, a row when the buff's stacks, its real `_start_time` or the last hit Healthbars noted changed, or a poll first counted from that hit, up to `rows` (20,000); rows past them are only counted (`lost`). Needs `install` (its rows come from Path R's draw swap), `{ op = "peer", peer = "client" }` and an indicator of such a source in Time (s), as Healthbars notes no hit otherwise; it ends by itself when no hit is noted any more or another game session begins. `{}` answers a smoke view: per source the renewals without a stack gained and the hits, and `players`, a line per player unit alive with whose it is (`own`, `teammate` or `bot`, no name), the slot in hand, how many traits its item has and the sources Healthbars finds in them, each with the stacks at which the blessing renews it (`teammate, slot_primary: 2 traits, rending_debuff at 16`). `{ on = false }` stops it; `remove` too, and its rows stay for `timer_dump`. Changes nothing; it takes the hits from the same wrapper around `note` as `timer_rec`, not from `st.hits`, into which a removal writes too. The log as host in the Psykhanium; `{}` anywhere, without `install` |

## Engine call costs and the 1-px floor (R-00)

`probe` also measures what single engine calls cost in the running game: the unit costs of a HUD element that draws
healthbars with `Gui2` itself instead of through world markers (Path R of the modernization plan). The performance
report keeps them (row R-00 of the regression tests, R-00b for the status grid's calls); B0 below is the first in-game
run of these calls, recorded there.

`call_costs.us` holds µs per call, net of an empty loop of the same length. Each loop makes 2,000 calls (`calls`)
inside the one frame of the exec, a `text_*`, `status_text_*` or `status_icon_*` loop 125 (`text_calls`); all loops run
three times, interleaved, and the median of the three counts. `empty_us` is the 2,000-call empty loop's own cost per
iteration.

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
| `status_text_3`, `status_text_16` | `Gui2.slug_text` of a status grid's stacks, `"3"` and `"16"`, at 14 × the HUD scale, right and bottom in the slot's box, with the status text options (below) |
| `status_text_35`, `status_text_100` | `"35%"` at 11 and `"100%"` at 9 × the HUD scale, centred: a debuff's percent, as Brittleness shows it |
| `status_text_16_no_shadow`, `status_text_16_no_alignment` | `"16"` as `status_text_16`, without the `shadow` key, and without the two alignment keys: their parts of a status text's cost |
| `status_icon_bleed`, `status_icon_brittleness` | `Gui2.bitmap` of Healthbars' Bleed and Brittleness icons (`mod.textures.bleed`, `.brittleness`) in the slot's box, white |
| `vector2` | `Vector2(25, 25)`, the size UIWidget hands each pass |
| `scale_vector3` | `Gui.scale_vector3` of a position by the HUD scale, which a world-marker pass calls twice (position and size) |
| `localize` | `Localize("loc_glossary_armour_type_resistant")`, a Lua function that answers from the localization manager's cache, as the world markers' info label calls it in every frame |
| `world_position_to_elements` | `Unit.world_position` of a minion's head node, then `Vector3.to_elements` |
| `has_extension` | `ScriptUnit.has_extension`, a Lua function |
| `game_object_field` | `GameSession.game_object_field(session, id, "damage")`, the read behind a client's health getters [src `scripts/extension_systems/health/husk_health_extension.lua:57-59`] |
| `world_to_screen`, `world_to_screen_to_elements` | `Camera.world_to_screen` of the minion's head, without and with `to_elements` |
| `inside_frustum` | `Camera.inside_frustum` of the same position |
| `rotation_to_elements` | `Quaternion.to_elements(Camera.local_rotation(camera))` |
| `hhbl_update_idle` | `HudHealthBarLogic:update` with an unchanged value, with a copy of `HealthbarsCore.lua`'s `bar_settings` (the marker template's before R4) |

- `hhbl_update_idle_bytes` is the Lua memory one idle `HudHealthBarLogic:update` allocates, in bytes.
- The unit calls need a live minion: the harness's own enemies first, then any other. Without a minion, a game object
  or a camera, the calls that need it are listed in `skipped` with the reason, and `world_to_screen` uses the origin.
  Without the font manager's data for the texts' font, the `text_*` and `status_text_*` calls are listed there too, and
  `localize` before the localization manager has set up `Localize`.
- The texts are drawn as Healthbars' logic pass draws its damage numbers, DPS reports and labels through
  `UIRenderer.draw_text` on the HUD renderer: the pass's font (`UIFontSettings.nameplates`) with the path array and render
  flags of `Managers.font:data_by_type`, the pass's box of 600 × 6, and the options `UIRenderer.script_draw_text` sets:
  material flags 0, the font's render flags, the colour, no render pass and no pixel snap, the values the HUD renderer
  gives them (B0 found no render pass flag and no base render pass, see `hud_render_pass`) [src
  `scripts/managers/ui/ui_renderer.lua:387-443`]. Each is white, 100 px below the top of the screen.
- The status grid's calls are those of the world markers' status slots: each slot is an icon pass and a text pass,
  both 25 × 25 UI units centred on the same place, drawn by the world-marker element's renderer at the HUD scale
  (`scale_floor.hud_scale`) [src `998ccc2`'s `Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua:806-857`, frozen in
  `tests/Healthbars/fixtures/legacy/`,
  `scripts/managers/ui/ui_passes.lua:83-151, 742-818`]. The probe draws both at one place on screen, 140 px below the
  top, in a box of 25 × the HUD scale square. A status text has the nameplates' font, as the damage numbers, and the text
  pass's options: those of `DefaultPassStyles.text` with the slot's alignments through the game's own
  `UIFonts.get_font_options_by_style` (line spacing 1.2, the alignments, `shadow`; no character spacing), then the five
  keys of `UIRenderer.script_draw_text` with the HUD's values as above, in the status texts' yellow [src
  `scripts/ui/default_pass_styles.lua:237-242`, `scripts/managers/ui/ui_fonts.lua:55-79`]. Its font size is its size in
  UI units times the HUD scale, at least 1 [src `scripts/managers/ui/ui_passes.lua:781-783`]. The icons have the options
  `UIRenderer.script_draw_bitmap` gives the HUD's draws, as the end cap's [src
  `scripts/managers/ui/ui_renderer.lua:201-258`]. Healthbars holds the icons' packages from its load; without its
  `textures` table the icons are listed in `skipped` ("no Healthbars texture").
- A world-marker slot makes six engine calls per pass: `Vector3` and `Vector2` (UIWidget), two `Gui.scale_vector3`
  (the pass), `Color.create` and the draw (the renderer). `vector2` and `scale_vector3` price the two that the other
  values here do not.
- The `Gui2` loops draw 2,000 one-pixel rects and 2,000 end caps, and 125 of each text and status icon, near the top
  left corner for one frame. The text and status icon loops are shorter so that one probe frame draws at most 6,000 of
  them, as many as its texts before the status grid's calls were added (8 texts, 6 status texts and 2 status icons ×
  125 calls × 3 rounds, about 15,000 glyphs): the frame's draw calls stay at 30,000. 125 calls still take 30 to 600 µs
  a loop at 0.25 to 4.5 µs a call, far above the clock's resolution. With R-00's numbers the rects and end caps make
  the probe's frame about 5 ms longer and the `text_*` calls about 8 ms more, and the status texts and icons add about
  5 to 8 ms at 2 to 3.5 µs a status text [expected]. `call_costs` is left out while a run is in progress, so no
  recorded frame stalls.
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

1. Start the game with the build under test, the minimal load order and frame generation off (see Rules), and enter
   the Psykhanium. Face an open area.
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
   against `off`; and the world markers in the same run for comparison: `{ renderer = "markers", visible = true }`
   (a build before R4).
5. Repeat with 8 and 30 enemies where the comparison needs them.
6. `status` shows UIThrottle's mode for the element; with UIThrottle on it must be `exempt`.
7. Clean up as above; on a build with the renderer switch `remove` also switches back to the renderer from before the
   run.

## Protocol: R2 cost (R-17)

R2's texts on Path R in the acceptance scene, each condition against `{ enabled = false }`. R-00 runs first in the
session: `probe` three times, keeping `call_costs.us`'s `text_*` values (S, one `Gui2.slug_text`).

1. Steps 1-3 of the acceptance scene, as host in the Psykhanium.
2. Three text settings, each applied with `settings_apply` between runs, never during one:
   - **R2 off:** step 4 of the acceptance scene (healthbar only);
   - **label only:** R2 off, then `{ show_armour_type = true, renegade_berzerker_show_info_label = true }`;
   - **texts on:** R2 off, then the texts' defaults, DoTs and debuffs still off:

     ```lua
     { op = "settings_apply", values = {
       show_damage_numbers = true, show_dps = true, show_armour_type = true,
       renegade_berzerker_show_damage_numbers = true, renegade_berzerker_show_dps = true,
       renegade_berzerker_show_info_label = true } }
     ```

3. Before each run: `{ op = "despawn" }`, `{ op = "spawn", count = 80, breed = "renegade_berzerker" }`, and wait until
   `status` shows 80 units and `numbers.live_units` 80, then about 5 s more; `{ op = "collect_garbage" }`, and
   `{ op = "install" }` once. Then, with D = 3 × the frame rate (480 at 160 fps), so that every bar has its number
   before a block records:

   ```lua
   { op = "start", repeats = 4, a = "num", drop = D,
     conditions = { num = { renderer = "r", visible = true, numbers = true }, off = { enabled = false } } }
   ```

   Poll `status` every few seconds until the run is done, then save `{ op = "results" }`; a run that stopped early gives
   its reason in `run.error`. A `num` block counts only with `numbers.late` and every skip 0, `stats.r_drawn.min` 78 or
   more (else run again with `los_clear = true` in `num`, as in the R1 gate) and, with texts on,
   `r_text_counters.numbers_live.min` 80 or more. Run it in each of the three settings; with R2 off once more with
   `vis = { renderer = "r", visible = true }` in place of `num` (`a = "vis"`, `drop` 60): R-03 again, without hits.
4. Numbered candidates (decision D1), texts on, in `{ renderer = "r" }` blocks, whose bars fade:
   - first Path R idle: `{ op = "start", pattern = { "idle" }, conditions = { idle = { renderer = "r" } } }`, and save
     `results`;
   - hit each Rager by hand, or have the harness hit each once with
     `{ op = "start", pattern = { "hit" }, conditions = { hit = { renderer = "r", numbers = true } }, frames = 1, drop = H }`,
     H being 2.5 s of frames: its last hit comes as the run ends, about 2.5 s after it is sent. Turn away within 0.5 s of
     the last hit;
   - wait at least 7 s, then, still looking away,
     `{ op = "start", pattern = { "away" }, conditions = { away = { renderer = "r" } }, drop = 30 }`, and save `results`:
     `r_text_counters.numbered_candidates.min` above 0 and `numbered_in_view.max` 0;
   - look back as you send `{ op = "start", pattern = { "back" }, conditions = { back = { renderer = "r" } }, frames = F, drop = 0 }`,
     F being 1.5 s of frames, and save `results`: `numbered_in_view.max` above 0.
5. Steps 3 and 4 with 8 and 30 Ragers (`count`, and the checks with 8 or 30 in place of 80, and of 78 all but two).
6. The world markers, for their cost per text (a build before R4): step 3 with
   `m = { renderer = "markers", visible = true, numbers = true }` in place of `num` (`a = "m"`), with R2 off and with
   texts on. The harness counts no texts for the world markers:
   take their texts per frame from the Path R run in the same settings and scene, which has the same hits, bars and
   labels.
7. Clean up as in the acceptance scene; `remove` also ends the hits.

## Protocol: allocation and settings mid-fight (R-19)

1. R-17's steps 1 and 2 (texts on), then the setup part of its step 3 with 30 Ragers: `despawn`, `spawn` 30, wait,
   `collect_garbage`, `install` once.
2. Allocation: `{ op = "collect_garbage" }`, then
   `{ op = "start", repeats = 4, a = "num", drop = D, conditions = { num = { renderer = "r", numbers = true }, off = { enabled = false } } }`.
   During the `num` blocks kill a Rager by hand now and then, for the DPS reports (an enemy the tester hurts leaves the
   harness's rotation). Save `results`: `stats.kb.median` of each block (0 expected) and `stats.kb.max` (the events: a
   DPS text per death, a bar's logic at a promotion). `numbers.kb_per_hit` is the game's own attack path, outside every
   timed section.
3. Settings mid-fight, during a run whose blocks are not used (see Rules): fresh enemies as in R-17's step 3, then
   `{ op = "start", pattern = { "num", "num", "num", "num" }, frames = 3000, drop = D, conditions = { num = { renderer = "r", numbers = true } } }`,
   about 87 s at 160 fps (4 × (3000 + D + 1) frames); with 850-health Ragers the floor stops it after about 72 s, so
   respawn and start it again for the remaining toggles, as when it ends or stops first. With numbers and labels
   showing, and a DPS report after a kill by hand, turn each of these off and on again with `settings_apply`, with
   `status` after each:
   - `show_damage_numbers`, `show_dps` and `show_armour_type`;
   - `renegade_berzerker_show_damage_numbers` and `renegade_berzerker_show_info_label`;
   - `renegade_berzerker_info_label_content` to `"enemy_name"`, then `"armour_type"`;
   - `psykhanium_healthbar_behavior` to `"full_debug"`, then `"normal"`;
   - and drag **DPS report duration** in the mod options by hand.

   Watch the log (`dt-cli logs`) for errors.
4. `{ op = "remove" }`, which ends the run and the hits, `{ op = "settings_restore" }`, then clean up as in the
   acceptance scene.

## Protocol: R3, the status grid (R-00b, R-17b, R-20 to R-26)

R3's DoT and debuff grid on Path R against the world markers, with R2's rows not run so far, in one session: R-16
folded into R-26's screenshots, R-07 with kills by hand in R-25, and the DPS report duration slider dragged by hand.
The regression tests' rows give what each must show. Steps 1-3 of the acceptance scene first, as host in the
Psykhanium. "Fresh Ragers" is `despawn`, `spawn` (80 unless a step says otherwise), a wait until `status` shows them
and `numbers.live_units`, then about 5 s; `collect_garbage`; `install` once. D is 3 × the frame rate (480 at 160 fps).
Settings change with `settings_apply` between runs, never during a measured one. Its world-marker runs
(`renderer = "markers"`) need a build before R4.

1. **R-00b:** `probe` three times, keeping `call_costs.us`'s `status_text_*`, `status_icon_*`, `vector2` and
   `scale_vector3`: the status texts' S and the icons' bitmaps. The performance report's R3 model is redone with them
   before any of R-21's numbers is judged.
2. **R-20, idle:** step 4 of the acceptance scene, then `renegade_berzerker_show_dots = true` and
   `renegade_berzerker_show_debuffs = true` (indicators on). Fresh Ragers, then
   `{ op = "start", repeats = 4, a = "idle", conditions = { idle = { renderer = "r" }, off = { enabled = false } } }`;
   again with both indicator settings off; then with 30 and 8 Ragers. Keep each `idle` block's
   `status_per_frame.polls` and `grid_counters.r_lane`.
3. **R-17b:** R-17's step 3 on this build, R2 off and texts on (protocol above): R2's halved per-text Lua in the game.
4. **R-21, the grid:** R2 off (the acceptance scene's step 4), indicators on. Three loads: (a) `free4` with
   `brittleness_indicator_display`, `skullcrusher_display` and `thunderstrike_display` set to `"icon_only"`; (b)
   `free4`; (c) `free6`. Each with 80, 30 and 8 fresh Ragers:

   ```lua
   { op = "start", repeats = 4, a = "r", b = "m", drop = D,
     conditions = { r = { renderer = "r", visible = true, status = "free4" },
                    m = { renderer = "markers", visible = true, status = "free4" } } }
   ```

   and once per Rager count the same run without `status`, on fresh Ragers (a run of its own: the debuffs take 10 s
   to run out). A block counts with `status_load.late` and `skipped_gone` 0 and, after the first, `adds` 0. Keep
   `stats.total_us`, `stats.r_us` and `grid_counters` (`r_grid_*` for Path R, `m_grid_*` for the world markers).
5. **R-23, visibility:** the defaults (`settings_restore`, then R-20's indicators on), 80 fresh Ragers, neither forced
   visible nor hit:
   `{ op = "start", pattern = { "on", "on", "end", "end" }, drop = D, frames = 600, conditions = { on = { renderer = "r", status = "free2" }, ["end"] = { renderer = "r" } } }`,
   then the same with `renderer = "markers"`. In the `on` blocks every Rager in view shows its bar, label and grid
   (`grid_counters.r_status_only`); record the screen through both `end` blocks (about 13.5 s at 160 fps): bar and label
   in full after the indicators' end, then one fade (the world markers also fade at the end and show again). The visits
   refresh the 5 s debuffs every 2 s, so each Rager's indicators end 3-5 s after the load stops, and its fade ends about
   5.35 s later (the 5 s window, then 0.35 s): 8.4-10.4 s after the load stops, past the first `end` block (about 6.8 s
   at 160 fps).
6. **R-24, indicators off:** `free4` on fresh Ragers as in R-21 with `r` alone (`pattern = { "r", "r" }`), then the
   same with each category off alone (`renegade_berzerker_show_dots`, then `renegade_berzerker_show_debuffs`), then with
   both on and every kind's toggle off (`bleed`, `chordclaw_bleed`, `burn`, `phosphor_burn`, `sanctification`,
   `warpfire`, `toxin`, `brittleness_indicator`, `melee_damage_taken`, `skullcrusher`, `thunderstrike`, `damage_taken`,
   `empyric_shock`, `electrocuted`, `weapon_malfunction`, `stagger`; `sanctification` since increment 13):
   `grid_counters.r_lane` 0 and `status_per_frame.polls` 0 with every indicator off, and Path R's time R1's for the
   same forced-visible bars (R-03, about 231-232 µs at 80 Ragers), not R-20's idle time.
7. **R-22, DoTs:** R2 off, indicators on, 80 fresh Ragers. First a warm-up run, whose blocks are not used, brings their
   health to 0 under the load:

   ```lua
   { op = "start", pattern = { "warm", "warm", "warm", "warm" }, drop = D,
     conditions = { warm = { renderer = "r", visible = true, status = "dots" } } }
   ```

   During its last block `status`'s `status_load.health_quiet_s` must be above 2 (no Rager's health changed for 2 s);
   if it is not, run it again. The measured run follows as a run of its own: the health the DoTs took stays taken, and
   its load makes every Rager unkillable again before its first DoT (see "The `dots` warm-up" above); its first visits
   put back the Bleed stacks that ran out in between and count one health change per Rager, all in its first block's
   drop:

   ```lua
   { op = "start", pattern = { "r", "m", "m", "r", "r", "m", "m", "r" }, drop = D,
     conditions = { r = { renderer = "r", visible = true, status = "dots" },
                    m = { renderer = "markers", visible = true, status = "dots" } } }
   ```

   A block counts with `status_load.health_changes` 0 and, after the first, `adds` 0 (a hitch can cost a Bleed stack).
   Keep `r_status_per_frame.reports` and `stats.ring` (the ticks' death reports) apart from the grid's time, against
   R-21 (c). Again with `dot_numbers_only = true`, a measured run on the same Ragers. End with `despawn`: the Ragers
   stay unkillable until their DoTs ran out.
8. **R-25, allocation and toggles:** `free6` on 30 fresh Ragers,
   `{ op = "start", repeats = 4, a = "r", drop = D, conditions = { r = { renderer = "r", status = "free6" }, off = { enabled = false } } }`:
   `stats.kb.median` 0 in every block. Then a run whose blocks are not used,
   `{ op = "start", pattern = { "r", "r", "r", "r" }, frames = 3000, drop = D, conditions = { r = { renderer = "r", status = "free6" } } }`:
   turn each of these off and on again with `settings_apply`, reading `status` 1.5 to 3 s after each: each kind's
   toggle; each category for the Ragers; `dot_numbers_only`; `dot_text_font_size` and `debuff_text_font_size`;
   `renegade_berzerker_show_info_label` (the rows move); `psykhanium_healthbar_behavior` to `"full_debug"` and back;
   since increment 14 every display dropdown that offers Time (s) to `"time"` and back (`bleed_display`,
   `chordclaw_bleed_display`, `burn_display`, `phosphor_burn_display`, `sanctification_display`, `toxin_display`,
   `brittleness_indicator_display`, `skullcrusher_display`, `thunderstrike_display`, `empyric_shock_display`), and
   `warpfire_display`, Warpfire's own (`"stacks"`, `"time"`, `"stacks"`).
   Drag the **DOT stack number size** slider by hand. R-07: with texts on, kill a few Ragers by hand (the `free*` loads
   leave them killable) and check the kill's number and the DPS report; drag **DPS report duration** by hand. Watch the
   log (`dt-cli logs`). For the frame data of a round by hand, on fresh Ragers, start its run, for example
   `{ op = "start", pattern = { "h", "h", "h", "h", "h", "h", "h", "h" }, frames = 9000, drop = 60, conditions = { h = { renderer = "r", status = "free6" } } }`
   (`renderer = "markers"` for the world markers' round), only once the tester is in the game and says they are
   ready, not at setup, and with blocks enough to cover everything the tester does. In R3's session a run started at
   setup had ended before the tester played, so its round has no data; the later rounds, each started on the tester's
   word, fell within the first of their eight blocks of 9,000 frames (about 9-15 minutes in all at that session's
   frame times).
9. **R-26, the look:** screenshots of each renderer at HUD scale 100 % and 75 %, with `visible = true` and `free6`,
   then with `dots`: the icons, stacks bottom right, centred percents, numbers only in colour (`dot_numbers_only`), two
   rows, the label's row (label on and off), Stagger with seconds (Stagger on, a shove by hand). With texts on, R-16's
   damage numbers, DPS reports and labels in the same shots.
10. Clean up: `remove`, `settings_restore`, `despawn`, `start_enemies_loop`; `remove` switches back to the renderer
    from before the run. Then a save of the mod settings, and the settings file checked against the maintainer's own
    values.

## Protocol: R4, the default renderer

Run on 2026-12-20 on `f902fb5`'s mod files with the harness at `f902fb5` (regression tests, "R4's session";
performance report 7.23): every step of part 1; part 2 as host, in missions with a solo-play mod, as a private
mission needs a second player (see "Rules"), so its client rows and the client parts of the rows run as host wait for
the plan's session D2. The lessons of the run are at the end of this protocol.

R4 makes Path R the only renderer. From the R4 commit that removes the renderer switch on, Healthbars has its runtime
(`_hb_runtime`) and neither `_renderer` nor `dev_set_renderer`. The harness counts such a Healthbars as Path R:
`{ renderer = "r" }` holds without a switch, so the conditions above keep working as written; `start` refuses
`{ renderer = "markers" }`; `probe`'s `healthbars_renderer` and `status`'s `renderer` read `"r"`; `remove` has nothing
to switch back. The world-marker probes (`upd`, `calc`, `fn`, `drw`, `m_grid_*`) stay for runs on older builds; on R4's
they time the game's world-marker element without Healthbars markers. The rows that compare the two renderers need an
older build for their world-marker half, which R4's session does not install: those halves are Not applicable there.

Set-up:

1. The build: R4's mod files installed in the game, `HealthbarMarker.lua` removed and `HealthbarsCore.lua` added.
2. A fresh game start in the minimal load order (DMF, Healthbars, LuaExec; see "Rules"), as step 14's reloads run only
   there and a load order changes only with a restart. With an extra mod, part 1 runs with it but for step 14, which
   then runs last, after a restart without it. UIThrottle only for its optional rows, after a restart.
3. Frame generation off (see "Rules").
4. Settings change through `settings_apply` and go back with `settings_restore`; at the end a save of the mod settings,
   and the settings file checked against the maintainer's own values.
5. Ask before any DMF reload; reloads only in the minimal load order, in the Psykhanium or the Mourningstar.

A: the harness or `dt-cli exec` does it; H: the maintainer by hand, with the harness recording frames where a number
is wanted. The regression tests' rows give what each must show.

**Part 1, the Psykhanium as host.**

1. **Smoke** (A): the log; then this `dt-cli exec` in the Mourningstar right after the fresh start (before the first
   mission HUD), and again in the Psykhanium:

   ```lua
   local hb = get_mod("Healthbars")
   local runtime = rawget(hb, "_hb_runtime")
   local hud = Managers.ui:get_hud()
   local markers = hud and hud:element("HudElementWorldMarkers")
   local info = debug.getinfo(CLASS.AttackReportManager.add_attack_result, "S")

   return {
     renderer = rawget(hb, "_renderer"),
     dev_set_renderer = rawget(hb, "dev_set_renderer") ~= nil,
     listening = runtime and runtime.listening,
     attached = runtime and runtime.attached ~= false,
     hud_warned = runtime and runtime.hud_warned,
     template = markers and markers._marker_templates.custom_healthbar ~= nil,
     markers = markers and markers._markers_by_type.custom_healthbar ~= nil,
     add_attack_result = info and info.source,
   }
   ```

   Expected: `renderer` absent, `dev_set_renderer` false, `listening` true in both places, `attached` false in the
   Mourningstar (no element in a hub) and true in the Psykhanium, `hud_warned` false, `template` and `markers` false,
   and `add_attack_result` the game's own `attack_report_manager.lua` (a hook's wrapper would name DMF's file; only
   Healthbars could hook it in the minimal load order) [expected]. No Healthbars warning in the log.
2. **R-03, PF-04's Path R part** (A): "Protocol: Path R (R1 gate)" on this build, steps 1-6, without step 4's world
   markers: forced visible at most 250 µs (207-232 µs before R4), idle about 11 µs.
3. **LC-01, LC-02, LC-03** (A): spawn, hits, an overkill, despawn: one bar per Rager from its first damage, none for
   Poxwalkers; the kill's number and DPS report; gone at despawn.
4. **LC-06, R-13, LC-05** (A): the player HUD destroyed and created three times mid-fight through `dt-cli exec`,
   as at checkpoint C (LC-06's Evidence, as `HumanGameplay.on_reload` does it,
   `scripts/managers/player/player_game_states/human_gameplay.lua:106-118`): one attach per HUD (`status`'s
   `path_r.counters.attaches`), damage kept, no fake kill numbers. Then a Crusher (`chaos_ogryn_executor`) with
   Bleed and Brittleness killed, and during its death animation the HUD rebuilt the same way and **Show health bar**
   toggled: no bar for the dying Crusher, its icons gone when its death is finalized, no "destroyed object" error.
5. **LC-10** (H): Healthbars off in the mod options mid-fight with 8 bars and the boss-bar setup, 10 s, then on:
   off, the game's own bars back on the Ragers and the boss indicators gone; on, one bar each.
6. **R-09, FT-18** (A sets, H looks): the range's own enemy loop on; each **Psykhanium Healthbar Behavior**; the full
   debug display: never two bars; `Vanilla Healthbars only` shows the game's bars only.
7. **LC-12** (A): settings changed mid-fight with `settings_apply`, then a reset: each change shows at the next update.
8. **R-06** (H): a Rager behind a pillar, hit by a bot, a DoT, an explosion; peeking: no bar through the wall.
9. **R-08, FT-10** (H): Vanguards and a Bulwark, shields worn down: the shield line follows the shield.
10. **R-12** (H): the tactical overlay and the system menu, 2-5 s each: timers stand; hits meanwhile show after.
11. **R-07 (DPS report off), R-16's enemy-name label** (H): post-kill 0 with the DPS report off, one-hit kills: no
    two-frame flash (I2); the label set to the enemy's name with a Rager in view: the localized name.
12. **R-15, R-16, R-26, Path R's side, at 1920×1080 and HUD scale 75 %** (H sets the resolution and the scale, A forces
    the bars visible): R3's R-26 step above with Path R alone (a fixed camera; full, damaged, animating and shielded
    bars; `free6`, then `dots`; R-16's hits and its Scab Mauler), with screenshots; then back to the maintainer's own
    resolution and scale. Expected: R3's screenshots at 2560×1440 and 100 %, scaled: bars and grid by the HUD scale,
    within a pixel; the damage numbers', DPS report's and label's places by the HUD scale, their font sizes by
    `RESOLUTION_LOOKUP.scale`, the world markers' rule (corrected after the run, regression tests, "R4's
    session").
13. **I15** (H): ping a Rager whose bar shows; a screenshot: which is on top is recorded, nothing else expected.
14. **R-10, LC-11, MEM-02, MEM-03** (A): 100 spawn-and-kill cycles, then Path R's caches and the HUD's
    `_widgets_by_name` read; then, asked first, `remove` and 10 reloads 20 s apart with 8 Ragers (minimal load order):
    entries only for live enemies, no Healthbars widget, one element and one attach per reload, icons after each.

Between the parts, **LC-09** (A sets, H looks): the full debug display in the Psykhanium, then the Mourningstar, then
the mission: the debug display only inside the Psykhanium.

**Part 2, a private Mission Board mission as a client** (all H; the harness passive, see "Rules"; on 2026-12-20 it ran
as host, in missions with a solo-play mod, see the lessons below):

15. **R-04, PF-16:** a 10-minute fight with bots: no error, no ring warning; bars follow damage from every source;
    the client's cost per bar reported.
16. **R-18, Path R's half:** own hits on body and head, critical hits, bursts, bots' hits, kills: white, yellow,
    orange; merges within 0.2 s.
17. **R-14, LC-13, LC-04:** die and spectate a bot for 60 s: no overhead bars; rescued: the bars back, also for enemies
    that spawned meanwhile, no fake kill numbers.
18. **LC-07:** finish the mission; start another and leave mid-fight: no error.
19. **LC-08, LC-14:** the Mourningstar for 5 minutes with the mod options open (no element, near-zero work); quit from
    the menu: a clean exit.

Optional, if the maintainer wants them: R-05 and CMP-08 (UIThrottle, after a restart). Clean up as in R3's protocol:
`remove`, `settings_restore`, `despawn`, `start_enemies_loop`, then the settings file checked.

**Lessons of the run** (2026-12-20):

- A run with neither the numbers nor the status condition outlives `despawn`: end it with `remove`, then `install`
  again (see "Commands").
- Hits, kills and buffs only from inside the frame (see "Rules").
- `settings_restore` before every DMF reload and every game-state change, which both save the settings (see "Rules").
- A Mission Board queue match is a public mission: no harness there. A private mission needs a second player; with a
  solo-play mod the tester hosts, and the rows run there are host results, in part where a row asks for a private
  mission (see "Rules").
- Spectating as host in a mission, as the 2026-12-16 session did it in a solo Expedition (regression tests,
  "Host: a solo Expedition"), with the tester's agreement and each step from inside the frame:
  - the game mode's failure check replaced on the running instance, not on its class, so that the mission does not
    end when the last human player dies, and put back afterwards; it returns three values [src
    `scripts/managers/game_mode/game_modes/game_mode_coop_complete_objective.lua:91, 230`]:

    ```lua
    local gm = rawget(Managers.state.game_mode, "_game_mode")
    local had_own = rawget(gm, "_failure_conditions_met")
    gm._failure_conditions_met = function () return false, false, false end
    -- afterwards: rawset(gm, "_failure_conditions_met", had_own)
    ```

  - the death through `PlayerDeath.die(unit, nil, nil, "damage")` (`scripts/utilities/player_death.lua`): with any
    other reason the function calls the telemetry first, which fails from an exec chunk;
  - the rescue of the hogtied player through the assist's forced path:
    `ScriptUnit.extension(unit, "unit_data_system"):write_component("assisted_state_input").force_assist = true`.

  The player was hogtied and spectating 21-27 s after the death. Keep Healthbars on through at least one death and
  rescue: the run's first death had it turned off while spectating, which tests an enable after a rescue, not the
  rescue.
- For screenshots against a reference, set every display mode the reference used, not only its load: step 12's first
  round missed the six-debuff scene with the label on, through a fault of the test driver and a label setting left
  off, and ran with the tester's display modes; the retakes set R3's.

## Protocol: increment 14, timers (D1)

Increment 14's in-game protocol (#157, #159; its design's section 8, decisions D9 (a) and D10 (a)): solo, the Psykhanium
as host, steps 1, 2 and 4 to 7 below, step 3 (the Mortis multiplier) as the maintainer likes. Run on 2026-12-21 on
`fd96d37`'s mod files, and in part again on 2026-12-22 on `f463c54`'s: timer sections on the host and by a client's
rules, and of step 6 R-20, R-25's measured runs, PF-07's Time (s) row and R-27 (what ran of each row: regression tests,
"Increment 14's sessions"; performance report 7.27). What the runs taught is in the steps below. The client's timing, a
hot join, real latency, the burning multiplier of a remote owner on a client and a dedicated server's frames need a
second player (the plan's checkpoint D2); the offline pair of tests/Healthbars/support/fake_buff_extension.lua and
step 7's census and shadow stand for them until then.

Set-up:

1. The build: increment 14's mod files installed in the game with the maintainer's go-ahead (LF line endings), and this
   harness.
2. A fresh game start, no reload; DMF, Healthbars, LuaExec and at most one unrelated mod; frame generation off and
   2560×1440 at HUD scale 100 % (see "Rules").
3. Settings change only through `settings_apply` and go back with `settings_restore` before any game-state change; the
   settings file is compared before and after: the tester's values plus only the settings the file did not have yet,
   which DMF saves at their defaults at the first load: `warpfire_display = "stacks"`,
   `show_time_estimate_symbol = true` on a build that has it, and increment 13's three
   Sanctification settings in a file from before it. Never a public mission.
4. The timer session's tools (see "Commands"): `timer_rec` and `timer_dump`, `hold`, `pause_kw`, `peer`, `glyphs`,
   `census` and the `dots7` load. All of them but `peer` and `glyphs` run as host in the Psykhanium, on the harness's
   own enemies. Every buff change and keyword runs inside the frame, at the start of the frame in the `UIManager.update`
   swap, never straight from `dt-cli exec` (see "Rules"); `install` first. The enemies the harness gives a DoT are
   unkillable first: never kill one by hand during a timer section (its buffs would go with it). Their damage still adds
   up, so such an enemy can be left at 0 health, and the next hit or shove kills it once it is killable again: `despawn`
   and spawn fresh enemies for each step after one with DoTs.
5. "Every timed display in Time (s)" is this `settings_apply`, with the breeds of step 2 shown with their DoTs and
   debuffs (Poxwalkers and monsters are off by default):

   ```lua
   { op = "settings_apply", values = {
     bleed_display = "time", chordclaw_bleed_display = "time", burn_display = "time", phosphor_burn_display = "time",
     sanctification_display = "time", warpfire_display = "time", toxin_display = "time",
     brittleness_indicator_display = "time", skullcrusher_display = "time", thunderstrike_display = "time",
     empyric_shock_display = "time", show_time_estimate_symbol = true,
     chaos_ogryn_executor_enabled = true, chaos_ogryn_executor_show_dots = true, chaos_ogryn_executor_show_debuffs = true,
     chaos_poxwalker_enabled = true, chaos_poxwalker_show_dots = true, chaos_poxwalker_show_debuffs = true,
     chaos_plague_ogryn_enabled = true, chaos_plague_ogryn_show_dots = true, chaos_plague_ogryn_show_debuffs = true } }
   ```

   `show_time_estimate_symbol` is for a tester who turned the `~` of estimates off: the reference model's texts have it,
   so without it `timer_check.lua` fails every estimate (`kind=model`, `shown=8 reference=~8`).

**Recording and checking.** A section is `{ op = "timer_rec", start = true, units = { 1, 2, 3 }, boss = 1 }` (the
harness's enemies by their index in its list, in spawn order, and the target of boss bar 1), the buffs driven with
`hold`, `pause_kw` and the tester's hits, then `{ op = "timer_rec", stop = true }`, whose summary is a smoke view: per
watch and indicator the frames in Time (s) that showed a text, and how many showed `0`, `""` or `?`. Then the rows:
`{ op = "timer_dump", part = "header" }` and `{ op = "timer_dump", from = 1 }`, `{ op = "timer_dump", from = 2001 }`
and so on while the reply's `more` is true, each reply's `lua` saved into a file of its own, for example

```sh
tests/Healthbars/bench/hb-bench.sh '{ op = "timer_dump", from = 1 }' |
  python -I -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["lua"])' > rows_0001.lua
```

and then, offline, `luajit tests/Healthbars/tools/timer_check.lua header.lua rows_*.lua` (add `--offsets` for a
section with the tester's own shotgun or flamer hits). It runs the reference timer model
(tests/Healthbars/support/timer_reference.lua) on the recorded fields, prints a line per watch and indicator and the
first failures, and exits with 1 on any. A section's columns hold `frames` frames (12,000 by default, about 75 s at
160 fps); a full one ends it (`full: frames`), so record each step's effects in sections of their own, and give a
section that waits for the tester (steps 5 and 7) more, such as `frames = 60000`.

What timer_rec records, per frame after the game's update: the gameplay time and the frame's length; per watched
indicator its slot's text (the state's shown baseline, what the writer last wrote into Path R's slot cache or the boss
bar's widget); per source when its buff appears and goes. At each poll of a watched state: the peer the engine followed,
each indicator's activity and value (`st.time`), and per buff its stacks, duration progress, `duration()`,
`_start_time`, `_next_interval_t`, `_finished` and `_infinite_duration_enabled`.

**Tolerances**, fixed before the run (the design's 3.5; `f` the recording's longest frame, `P` = 0.1 s, `rest` the
time until the effect the number counts goes: the indicator's last removal for a drain or a window of one source, and
for Brittleness, combined by the minimum, the removal of the source whose time is shown):

- **Model check**, every frame: the shown text equals the reference's text (`Ref.text`) on the fields recorded at the
  state's last poll, or did within one poll after a change; at each poll the engine's value equals the reference's.
- **Truth check**, from the first poll after the last add, refresh, `add_duration` or pause change of the judged
  sources, while none comes before the removal: a window `−(o + f) < shown − rest < 1 + P + f` (`o` 0.3 s after a
  shotgun special shell's hit, else 0: `hold` adds at the frame's time, so 0 in step 2); a drain after its window
  `−(n + 1)·f < shown − rest < 1 + P + f`, during it `−(j + n + 1)·f < shown − rest < 1 + P + f + I` (`n` the stacks
  and `j` the ticks still to come before the window's end, from the poll's `_next_interval_t` and the window's end);
  never `0`; `""` only for the grenade-only Brittleness and a host window's frame at its last instant; `?` only inside
  a `pause_kw` span. With `peer` client (step 5), a client's bounds (`Ref.client_bounds`, `--latency=0`).

Steps (A: the harness or `dt-cli exec` does it; H: the maintainer by hand):

1. **Smoke** (A, the Psykhanium as host): the settings file (set-up 3); no Healthbars line in the log; the engine's
   field check and the timer's flags clean and the time on the gameplay clock:

   ```lua
   local status = (rawget(get_mod("Healthbars"), "_hb_runtime").get_status())
   return { checks = status.field_check(), gameplay_minus_main = Managers.time:time("gameplay") - Managers.time:time("main") }
   ```

   Expected: `extension` and `buff` true (checked), every other flag false (`buffs_off`, `progress_off`,
   `keywords_off`, `switch_off`, `duration_fallback`, `ticks_off`, `peer_unknown`), `gameplay_minus_main` not 0,
   `probe`'s `is_server` true and `status`'s `timer.peer` absent. Then the flood check: 8 fresh Ragers (`spawn`,
   `count = 8`), every timed display in Time (s), `install`, a section on two of them (`units = { 1, 2 }`) and a run with
   the `dots7` load on all eight (`{ op = "start", pattern = { "d" }, frames = 1800, conditions = { d = { renderer = "r",
   status = "dots7" } } }`): the summary's frames for each DoT about the section's frames from its first visit on, `0`
   and `?` none, although the unkillable Ragers report a death at every tick (`stats.ring`).
2. **Host timers** (A drives, H watches; ISS-157-1, ST-CCB-H, ST-PHB-H, ST-SAN-H, ST-BRT-H, ST-HSB-H, ST-SKC-H,
   ST-THS-H, ST-EMP-H, ST-STG-H and the Time (s) parts of ST-BLD-H, ST-BRN-H, ST-WPF-H, ST-TOX-H): `stop_enemies_loop`,
   `despawn_all`; spawn one Crusher (`chaos_ogryn_executor`), one Poxwalker (`chaos_poxwalker`), one Plague Ogryn
   (`chaos_plague_ogryn`) and a second Crusher, in that order and side by side, then `show_boss_bars`. A harness
   `spawn` of one enemy always uses the same spot, so queue the four from an exec of your own, each with
   `queue_minion_to_spawn` at its own place on the nav mesh, `optional_aggro_state = "passive"` and, as
   `optional_on_spawned`, the harness's callback, which puts the enemy on the harness's list:
   `get_mod("LuaExec"):persistent_table("healthbars_bench").state.on_spawned`. The callback exists only once the
   harness's own `spawn` has run since the game start, so `spawn` one enemy and `despawn` it before. Then every timed
   display in Time (s) and a section on the two Crushers, the Poxwalker and boss bar 1 (`units = { 1, 2, 4 }, boss = 1`;
   Brittleness counts on armoured enemies only). Each effect with `hold` through its build-up, 3-5 s at its count
   (`seconds`), the release and its drain, then a mid-drain re-add (`add`):
   Chordclaw Bleed (`bleed_long`, 18, then `add = 6`), Phosphor Burn (`phosphor_burn`, re-added after 10 s),
   Sanctification (`holy`, 5, then 20), Brittleness (`rending_debuff`, `rending_debuff_medium`, `rending_burn_debuff`,
   `saw_rending_debuff` together; the grenade's
   `hordes_buff_grenade_explosion_applies_rending_debuff_effect` alone on the second Crusher, `add = 1`: a blank, no
   `0`), Skullcrusher and Thunderstrike (`increase_damage_received_while_staggered`,
   `increase_impact_received_while_staggered`, 8, then `add = 2`), Empyric Shock (`psyker_force_staff_quick_attack_debuff`,
   5, then `add = 2`), Bleed (`bleed`, 16, then `add = 4`), Burn (`flamer_assault`, 31, then `add = 5`), Warpfire
   (`warp_fire`, 31), Toxin (`neurotoxin_interval_buff`, `neurotoxin_interval_buff2`, `neurotoxin_interval_buff3`,
   `exploding_toxin_interval_buff`). `add_duration = 3` on `rending_debuff` and on `bleed_long` (the shown time 3 s
   longer); give the latter while its window still runs: in its tail a draining buff keeps `_finished`, so the game
   goes on dropping a stack a tick although its progress reads open again (`buff.lua:598-623, 680-700`), which no
   applier does (nothing calls `add_duration_of_stacking_buff` on a DoT) and the model does not follow. `pause_kw` on
   `holy` (`infinite_holy_debuff`) and on `flamer_assault` (`infinite_flamer_assault_debuff`) for 3 s each: `?`, then a
   number. Stagger: a shove by hand on a fresh enemy, its seconds as before. Each section stopped and dumped;
   `timer_check.lua`: no failure.
3. **Optional (D9): the Mortis multiplier** (ISS-157-1's multiplier): a fresh Crusher as the target and another as the
   owner, which gets `hordes_buff_burning_duration_increase` first (`hold`, `count = 6`; +0.5 a stack); then `holy` and
   `flamer_assault` on the target with `owner =` the owner's index (`hold`): the multiplier is fixed when the buff is
   made (`interval_buff.lua:17-28, 66-118`). The section's check as step 2; the shown windows 4 × the multiplier and
   1 × it. Only the harness gives that buff: no other game script names it. The boon Mortis offers,
   `hordes_buff_coherency_burning_duration`, adds 0.4 a stack up to 4 stacks, so at most × 2.6
   (`hordes_fire_family_buff_templates.lua:344-374`, `hordes_family_buffs_data.lua:179-190`).
4. **The settings page** (H; ISS-159-1's host half, UT-03's look): Bleed's, Burn's and Toxin's dropdowns end with Time
   (s) in their icon and colour; Warpfire's checkbox unfolds Warpfire display (Stacks, the default, and Time (s)) before
   its colour; every default as before. No tooltip on any dropdown (D4 (a)). Screenshots.
5. **The client's look** (H looks, A sets; D10 (a); FT-08's three-glyph part, ISS-157-2's display only), on fresh
   enemies as in step 2, with a section over it: `{ op = "peer", peer = "client" }`, then `~N` on healthbars and a boss
   bar with step 2's effects held and drained; Skullcrusher, Thunderstrike and Empyric Shock below their caps too (for
   example 7, 6 and 3), where they show a number without `~`; `?` with `pause_kw` on Burn and Sanctification; DOT
   numbers only (`dot_numbers_only = true`: `?` centred in the effect's colour keeps the slot); text sizes 14 and 24,
   for DoTs and debuffs, with two-digit estimates (`~16`), and `{ op = "glyphs" }` at 10-24 (input for #158). Judge a
   size by `glyphs`' `wraps`, not by its `fits`, as a text just narrower than the box can wrap too, and by `88` and
   `~88`, not by the number on screen, as a `10` can stay on one line where `88` wraps. Then `{ op = "peer" }`.
   Screenshots. The build of the runs above still showed `?` at an effect's maximum; increment 14b ended that.
6. **Cost** (A; R-20, R-24, R-25, PF-07, R-27), with frame generation off and fresh Ragers before each run. Set "the
   defaults" explicitly before each run that names them, as `settings_restore` brings back the tester's own display
   modes: `settings_restore`, the acceptance scene's step 4 with `renegade_berzerker_show_dots` and
   `renegade_berzerker_show_debuffs` on, then the mod's defaults:

   ```lua
   { op = "settings_apply", values = {
     bleed_display = "stacks", chordclaw_bleed_display = "stacks", burn_display = "stacks",
     phosphor_burn_display = "icon_only", sanctification_display = "stacks", warpfire_display = "stacks",
     toxin_display = "stacks", brittleness_indicator_display = "icon_text", skullcrusher_display = "stacks",
     thunderstrike_display = "stacks", melee_damage_taken_display = "icon_only", damage_taken_display = "icon_text",
     empyric_shock_display = "stacks", dot_numbers_only = false, show_time_estimate_symbol = true,
     dot_text_font_size = 14, debuff_text_font_size = 14 } }
   ```

   The runs in performance report 7.27 had `phosphor_burn_display = "time"` in these defaults, which gives every timed
   slot a text in both configurations; set it so to compare with them. A run's first block shows whether the settings
   are right: `grid_counters` gives per Rager the icons and texts of the load's row in "The status condition" (with
   `dots7` one text more when Phosphor Burn is in Time (s)). Keep `stats.frame_ms.median` with each result: a longer
   frame has more due polls, so compare per-frame numbers only between runs at about the same frame time, and two builds
   only when they were measured back to back.
   - R-20: "Protocol: R3"'s step 2 on this build with the defaults, then again with every timed display in Time (s)
     (applied between runs);
   - R-24: its step 6, each category off; every kind off, `sanctification` included; only Sanctification on; Show DoTs
     off with Sanctification on;
   - R-25: its step 8 with the defaults and with every timed display in Time (s), the toggles and the display changes,
     each display set back to its default by name; the DoTs' toggles and displays in a run with `dots7`, as `free6` has
     no DoT to show them. Note `stats.kb.min` and `max` as well: `kb` adds up the world-marker element's and Path R's
     updates and draws, so a step in a single frame can be placed only once the harness counts them apart;
   - PF-07: Sanctification's row with `dots7`; a Time (s) row with `free6` and with `dots7`, the defaults against every
     timed display in Time (s);
   - R-27 (new): 80 forced-visible Ragers, Path R alone, `{ op = "start", repeats = 4, a = "t", conditions = { t =
     { renderer = "r", visible = true, status = "free6" }, off = { enabled = false } } }` in four runs, the defaults,
     Time (s), Time (s), the defaults (an ABBA of runs, the settings applied between them; for `dots7` a warm-up run
     first, as R-22's), then the same with `dots7`. Δ`r_us` (the `t` blocks' median `stats.r_us.median`, Time (s) less
     defaults) over `status_per_frame.polls` is the cost per timed poll. Then the same over `dots7` in Time (s), with
     `{ op = "peer", peer = "client" }` against without, set between runs: the `~N` texts' draw cost
     (`grid_counters.r_grid_texts` and `r_grid_glyphs` give the count of all texts and characters). With `dots7` all
     seven texts of a Rager are `~N`, 560 of 80 Ragers; before increment 14b three of them (Burn's, Phosphor Burn's and
     Warpfire's) were `?`, with a bound of their own. The bound on the cost per timed poll covers
     this client run too: its `r_us` less that of the `dots7` runs with the defaults, over its own polls. Take that
     bound from the row of performance report 7.26 for the display Phosphor Burn had in the defaults.
7. **The census** (A, with the tester's own weapons; compat §7.4's silent points, D7's bounds): fresh harness enemies,
   side by side as in step 2, with a section on them, which keeps them unkillable under the hits (`timer_check.lua` with
   `--offsets` for it); `{ op = "census", on = true }`, then the tester hits them with at least a flamer or Purgatus
   (blessings and a Sister's Acts as they have them), no `hold` meanwhile (a hold's refreshes count too);
   `{ op = "census" }` gives per template the renewals and the stack counts they came at (`refreshed_at`): the
   appliers' maxima, against the registry's `silent_at` (`flamer_assault` 1, `warp_fire` 1,
   `rending_debuff_medium` 1) and tests/Healthbars/fixtures/renewal_sites.lua. `{ op = "census", on = false }`, then
   `{ op = "timer_dump", part = "census", from = 1 }` (and on while `more`) and `timer_check.lua` on those files: the
   would-be client's shadow, the reference client model on the stream of buff RPCs the host sent (a client at no
   latency), against the server's own removals: no failure; misses after a renewal the stream does not show are listed
   apart.

Pass bounds for the cost rows, fixed now: R-20 at most about 16.4 µs at 80 Ragers with the defaults, and equal within
the spread with every timed display in Time (s) (idle Ragers carry no buff); R-24 lane 0 and 0 polls with every kind
off; R-25 0 KB a frame (the median) both ways; PF-07's Time (s) row at most 2 µs a frame at 30 Ragers (derived for one
timed DoT per enemy, where `dots7` has seven); R-27's Δ`r_us` per timed poll at most 3 × the performance report's 7.26
offline cost per timed poll, on the host and with `peer` client; the client variant's draw at most 2.4 µs per `?` slot
and 0.43 µs per `~` glyph a frame, plus the spread (since increment 14b `dots7` shows no `?`). A row over its bound
fails and is investigated, not re-bounded; it stays failed when the maintainer accepts its cost.

Clean up: `remove` (it stops a section, releases every hold, ends every pause, stops the census and resets `peer`),
`settings_restore`, `despawn`, `start_enemies_loop`; then a save of the mod settings and the settings file checked.

## Protocol: increment 14b, the renewing hits

A client counts Time (s) from the hits it sees (`HealthbarsRenewals.lua`), as the server tells it of no renewal at the
stack cap or at an applier's own maximum. This protocol checks, solo in the Psykhanium as host and with the tester's own
weapons, that those hits are the server's renewals. The shown text can't: with `peer` client on a host the engine still
reads the host's buff, whose start moves at every renewal, so the number is right even if no hit matches. `renewals`
logs that start beside the hit.

Run on 2026-12-22 and 2026-12-23 on `ba04a1b`'s mod files, in the Psykhanium as host: scenes 1, 2, 5 (which covers 4),
6, 7, 14, 15 and 18, which these runs added. Of 390 renewals 388 had their hit. The two misses came in scene 7 and
every false hit in 15 and 18, on Skullcrusher and Thunderstrike, where the table expects them (regression tests,
"Increment 14b's sessions"). Not run: scenes 3, 8 to 13, 16 and 17, the cost in the game, and any mission
with the harness. Two public missions as a client followed on 2026-12-23, so without it, and were judged by eye and from a
recording (regression tests, "Two missions as a client"). What the
runs taught is in the steps and the notes below.

Real latency and a client's order of reports and buff messages need a mission on a server, and so do other players'
weapons, whose blessings Healthbars reads from the item in their hand; it logs nothing of one without traits, as the
game's own bots have none. `{ op = "renewals" }` shows there whether they can be read: ask for it a few times while the
teammates have blessed weapons in hand (a passive look, see "Rules"). `teammate, slot_primary: 2 traits` and a source or
`no source` says that they can; `0 traits` or `no item` of a teammate's blessed weapon that they can't, and that its
hits then renew nothing for Healthbars; `bot, ...: 0 traits` is as expected.

One log per scene, so that each gets its own verdict; the scenes below are in session order, by character. Per scene:

1. Set-up as increment 14's (above), with every timed display in Time (s) and the scene's breed shown with its DoTs and
   debuffs (off by default for the Dreg Bruiser of 14 and 16: `cultist_melee_enabled`, `cultist_melee_show_dots`,
   `cultist_melee_show_debuffs`): `despawn`, `spawn` (one enemy unless the scene says more, a Crusher unless it names
   another), `install`, `{ op = "peer", peer = "client" }`. Start the health loop below before the `spawn`, and tell the
   tester to wait until the log of step 2 is on: two Poxwalkers of the first go at scene 7 died before their section
   made them unkillable, as the tester was still attacking. No `hold` and no `pause_kw` meanwhile: a hold renews without
   a hit (all of it counts as missed) and a pause moves the start in every frame. No menu and no tactical overlay while
   the log is on: Healthbars reads no report then, and dates those it finds afterwards half-way into the pause, so they
   are judged missed or false.
2. A timer section on the enemies (`timer_rec` with `start` and a large `frames`), which keeps them unkillable, then
   `{ op = "census", on = true }` and `{ op = "renewals", on = true }`. Keep the enemies' health up with the loop below
   until the log is off. An unkillable enemy at 0 health reports each hit and each tick of a DoT as a death: a rule that
   needs damage then renews nothing and notes nothing, and a talent that acts on kills can renew an effect by itself. In
   the first go at scene 5 the Psyker's talent that adds Warpfire around an elite or special that dies
   (`psyker_elite_kills_add_warpfire`) kept a Crusher at 31 stacks for minutes, renewed 367 times without a hit.
3. The tester plays the scene's line, then leaves the enemy alone until the effect is gone. `{ op = "renewals" }`
   meanwhile shows whether both counts rise.
4. `{ op = "renewals", on = false }`, `{ op = "census", on = false }`, `{ op = "timer_rec", stop = true }`; then
   `{ op = "timer_dump", part = "renewals", from = 1 }` (and on while `more`), the census and the section as in
   increment 14's "Recording and checking", each reply's `lua` in a file of its own, a directory per scene. End the
   health loop.
5. Offline, `luajit tests/Healthbars/tools/timer_check.lua --renewals renewals_*.lua`, with the scene's `--expect` if
   the table names one. The first line is the result (`ok`, `FAILED` with the sources, or `nothing tested`), then a
   line per effect: `ok`, `ok, with expected misses`, `FAILED`, or `not tested` and why; an effect that a blessing of
   the weapon adds to the scene has a line of its own. The counts per source and enemy follow, then the failures and
   what was expected, with their gameplay times (the first 20, `--show=N`). It exits with 1 on a failure only; `nothing
   tested` exits with 0, so read the line.
6. Offline, `timer_check.lua` on the section's files together with the census's and the renewals log's
   (`header.lua rows_*.lua census_*.lua renewals_*.lua`, `--offsets` for flamers and shotguns): the section's rows hold
   the hits and the removals' waits, and the census's would-be client gets the log's hits. No failure for a source whose
   renewals all matched and whose hits were all right; a false hit fails here too, as its number is too high. So do hits
   above the maximum (nearly always) and beside a start (seldom), although `--renewals` passes them: many failures of
   the kinds `truth` and `shadow` from such a hit until a stack is gone, and exit code 1. For Burn and Warpfire with
   such hits in the log, and for the false hits a scene's `--expect=false` allows, that is the known, accepted reading;
   the watch lines' `model` and `engine` must have 0 failed even then. Only the numbers after the last add or renewal
   are judged, so false hits before a later renewal fail nothing: scene 15's section passed with 33 of them, while 18's
   failed in 163 frames for each of the two effects. The shadow's misses "after a renewal the stream does not show" are
   0 but for draining effects in a removal's wait, where no hit counts yet, and for the toxins.

The health loop, about twice a second from before the `spawn` until the log is off. It makes the harness's living
enemies unkillable and sets their health to full; the number it returns is the lowest share of health it found. The runs
from scene 5 on set the health with a script of their own, and from the recorded go at scene 7 on a second one in the
spawn's callback made the enemies unkillable; scenes 1 and 2 ran without either.

```lua
-- heal.lua
local state = get_mod("LuaExec"):persistent_table("healthbars_bench").state
local game_mode = Managers.state and Managers.state.game_mode

if not state or not game_mode or game_mode:game_mode_name() ~= "shooting_range" then
	return "off"
end

local lowest = 1

for _, unit in ipairs(state.units) do
	local health = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "health_system")

	if health then
		lowest = math.min(lowest, health:current_health_percent())
		health:set_unkillable(true)
		health:set_health_instant(health:max_health())
	end
end

return string.format("%.2f", lowest)
```

```sh
while sleep 0.5; do "$DTCLI" exec --stdin < heal.lua; done
```

It never returns: run it in a shell of its own, in the directory of `heal.lua` and with `DTCLI` set, and end it with
Ctrl+C.

A weak enemy can still touch 0 between two rounds, as the Poxwalkers of scene 7 and the Dreg Bruiser of 14 did, with no
effect seen there; take one with much health where the scene lets you. The loop leaves the enemies unkillable, so `despawn` them after each scene.

Bleed, Sanctification and the toxins have no slot, as no rule of Healthbars' names a hit that renews them: they are not
in the log, count from their stacks alone and are judged by increment 14's steps 2, 5 and 7. A toxin renewed at its
maximum (Hive Scum's spread, the toxin grenade's cloud, the needle pistol at 30) reads too low on a client, which the
census's shadow lists apart.

What counts, fixed before the run:

- **A hit** is only what Healthbars noted from an attack report. When a draining effect loses a stack, Healthbars moves
  its noted hit to the end of that window; that is no hit and is never judged.
- **Matched:** a hit at most 0.15 s before or after the new start; for an applier that starts its buff late (flamers up
  to 0.5 s, shotgun special shells up to 0.3 s) up to 0.05 s more than that before it, so 0.55 s for the flamers.
- **Matched in the wait:** the same, but every such hit came within the interval and 0.4 s after a removal, in which a
  client counts none. It counts as matched, not as missed: the hit is there, and a client's number restarts for it when
  the wait is over, so it reads too low for up to that long.
- **Missed:** no such hit, or the renewal came below the source's silent point K, where a running time counts from no
  hit.
- **False:** a hit that moved the shown window although nothing was renewed: a poll counted from it at K or more stacks,
  with no renewal and no stack gained within those times. One no poll counted from `moved nothing` and is not false: it
  came no later than the start in force, or in a removal's wait and the next removal or hit came before the wait ended.
- **Beside a start**, Burn and Warpfire only: a hit that would be false, but with a start at most 0.85 s before or after
  it. A flame deals damage and burns by clocks of their own: a burn comes every 0.31 to 0.53 s and starts up to 0.3 s
  later, and the damage begun on an enemy still comes when the flame has moved on. The number is too high by no more
  than that. Counted and listed, no failure. Incendiary shells, the maul and a gun's critical hits have no such
  clocks: there it should be 0.
- **Above the maximum**, Burn and Warpfire only: a hit that moved the window at one stack more than the most stacks a
  matched renewal came at in the log. A critical hit adds two stacks, so a flamer one below its maximum steps over it,
  and up there it renews nothing until a stack is gone. A client does not know another player's maximum, so the rule
  notes the hit; the number then reads too high, by up to the 4 or 8 s window. Counted and listed, no failure in
  `--renewals` (step 6 has the section's). When no renewal matched at all, the hits at the log's most stacks, 9 to 16,
  are taken for these, and the verdict is `not tested: a critical hit stepped over the flamer's maximum, repeat the
  scene`.
- Expected and no failure: under 5 % missed for Burn and Warpfire, whose damage and burns keep clocks of their own, and
  any misses with `--expect=missed`, each only if the source had a matched renewal; any false hits with
  `--expect=false`; both with `--expect=missed,false`.
- `not tested` says that no renewal came at K; with every hit `below K`, that the stacks never got there. Repeat the
  scene; if `not tested` counts false hits, no hit at K staggered the enemy, so take a weapon that does so more often.
  In a scene that is to renew one effect but not another the enemy must carry both, as a hit wrongly noted for an effect
  it lacks is only `below K`.
- Not judged: what an enemy started with, and what its death or the log's end leaves open.

| # | Scene | The tester | Expected |
|---|---|---|---|
| 1 | Skitarius, Phosphor Blast Pistol, a Crusher | Five single shots 3 s apart, five as fast as they go, then wait 25 s | `phosphor_burn` and `phosphor_rending_debuff` ok, 0 missed, 0 false |
| 2 | The same, a Bulwark and a second enemy 2 m beside it | One shot at the Bulwark's back and one directly at the other; within 15 s three on the shield, then three at the floor between them; one direct shot at each, within the 20 s of the first two | 0 missed, 0 false for both; on the shield and by the blast alone only the burn is renewed. If the pistol's Brittleness ran out before the last shots it is `not tested`, as in the run |
| 3 | Skitarius, Chordclaw with the talent for the quick combo of three stabs (only those bleed, 6 stacks each), its three charges ready (K 18) | Tap once: three stabs, 18 stacks. Tap again at once: three renewals. Wait until 14 stacks, about 11 s, and tap a third time: one stab back to 18, two renewals. All stabs must hit the one enemy; for a second go wait until the charges are back | `bleed_long` ok, 5 renewals matched, 0 missed, 0 false |
| 4 | Psyker with the Empyric Shock talent, any staff (K 5); with Purgatus together with 5 (below) | Ten quick attacks, two charged ones, five quick, then wait 12 s | `psyker_force_staff_quick_attack_debuff` ok, 0 missed, 0 false; the charged attacks renew nothing |
| 5 | Psyker, Purgatus | From at most 3 m, on one Crusher: charge fully, burn until the charge is empty (3 to 4 s), charge again at once; four charges, or more until `{ op = "renewals" }` counts five renewals. Leave it for 7 s, then the same once more | `warp_fire` ok, under 5 % missed, 0 false; after a critical hit some above the maximum |
| 6 | Zealot, flamer (or the Sister's flamer pistol) | As 5 with full clips (5 to 9 s; the pistol 3 to 5 s): two, with the pistol four, each reload done and the flame back on it before Burn's 4 s are over | `flamer_assault` as 5 |
| 7 | The same, six Poxwalkers in a row, `--expect=missed` | Sweep over all of them for 15 s, reloading as needed | Misses, counted; 0 false, some beside a start |
| 8 | Combat shotgun `shotgun_p1_m3`, incendiary shells (K 1, renewed at exactly 10) | Special shells at one Crusher until 10 stacks, three more | `flamer_assault` ok, 0 missed, 0 false, none beside a start |
| 9 | Combat sword p2, special attack (`rending_debuff_medium`, K 1) | Three specials 2 s apart, three ordinary hits, one special | ok, 0 missed, 0 false; the ordinary hits renew nothing |
| 10 | Sister, two-handed maul p1 (renewed at exactly 12), a second enemy apart from the Crusher | On the second enemy, hits until 40 special charges or more (a hit gives 1 to 6); then on the Crusher until 12 stacks and five more, without the special attack, which spends 40 | `flamer_assault` ok, 0 missed, 0 false, none beside a start. That 40 charges are the limit is left to the offline tests: only the special attack brings the charges below it, hardly in time while Burn still stands at 12 |
| 11 | Hive Scum, coated saw (K 15) | Coat it; light and heavy hits until 15 stacks and five more, one heavy with the rip, on a Crusher | `saw_rending_debuff` ok, 0 missed, 0 false |
| 12 | Arbitrator, shotgun `shotgun_p4_m2`, special shell (K 1) | A special shell, two ordinary ones 1 s apart, a special again; twice | `shotgun_special_rending_debuff` ok, 0 missed, 0 false; the start up to 0.3 s after the hit |
| 13 | Veteran, Infantry Lasgun with Infernus (renewed at exactly 3, 6, 9 or 12 stacks by its tier), a Plague Ogryn, as a lasgun hardly damages a Crusher and the blessing asks for damage | Single shots as fast as they go, reloading at once, until `{ op = "renewals" }` counts five renewals: three critical hits, each within 4 s of the last, reach the maximum, and the next ones renew | `flamer_assault` ok, 0 missed, 0 false, none beside a start; the ordinary shots renew nothing |
| 14 | Any weapon with Skullcrusher, best with Thunderstrike too (K 8 each, 1 to 4 stacks a hit by the tier); a Dreg Bruiser (`cultist_melee`), no Poxwalker | Light attacks without a pause, no special attack, until 8 stacks and five more; a second later, with the gun in hand, two shots and a bash if it has one | `increase_damage_received_while_staggered` and `increase_impact_received_while_staggered` ok, 0 missed, 0 false; the gun's hits renew nothing |
| 15 | Skullcrusher on a Crusher, `--expect=false`: a Thunder Hammer, the two-handed power maul, or an Ogryn's Power Maul or Bully Club | Heavy attacks without a pause until 8 stacks (two staggers at tier IV, eight at tier I), then for 20 s more | 0 missed; a quarter to nearly all of the hits false (33 of 115 in the run, by a power maul with a slab shield, with pushes between the heavy attacks): the server renews only on a staggered enemy, which a client cannot see. The number is then too high, by up to 5 s |
| 16 | Thunderstrike, if it was on no weapon of 14 and 15: any weapon with it as in 14, one of 15's as in 15, but no Bully Club, which can't have it | As 14 and 15 | As 14 and 15, for `increase_impact_received_while_staggered` |
| 17 | Ogryn, Ripper Gun with Can Opener (`rending_debuff`, K 16; its stab gives 10, 12, 14 or 16 stacks by the tier), a Crusher | Two stabs (special attack), then five more 2 s apart with one or two shots between them | `rending_debuff` ok, 0 missed, 0 false; the shots renew nothing. One stab alone below tier IV is `not tested` |
| 18 | Ogryn with the talent by which pushes bring Brittleness (`rending_debuff`, K 16, 4 stacks a push), a Crusher; `--expect=false` if the weapon has Skullcrusher or Thunderstrike | Pushes alone: four quickly, then one about every 2 s until `{ op = "renewals" }` counts five renewals of `rending_debuff` | `rending_debuff` all matched, 0 false. Read its own lines, as `--expect=false` lets false hits of every effect pass: only Skullcrusher and Thunderstrike may have them |

Scenes 4 and 5 with Purgatus are one recording: its quick attacks are short flames that renew Warpfire at its maximum
and Empyric Shock at 5 stacks. Charge once and burn it empty, so that the charged flame reaches the enemy at 5 stacks of
Empyric Shock, then quick attacks: in the run one charge and 16 quick attacks gave 13 and 11 renewals, and the nine
hits of the charged flame at 5 stacks renewed no Empyric Shock and were not noted for it.

`spawn` puts several enemies side by side with `min_distance` and `max_distance` the same, else one behind the other. It
takes one breed a call and centres each call ahead of the camera: for two breeds side by side (scenes 2 and 10) queue
them from an exec of your own, as in increment 14's step 2.

Scene 13 with another gun: not a Recon Lasgun, whose critical hits come in pairs 0.04 to 0.14 s apart. The second can
renew before Healthbars has looked at the stacks again (every 0.1 s) and is then missed, though the number is right.

Scenes 14 to 16 follow the stagger: a hit at 8 stacks on an enemy that is not staggered is false. Every light and heavy
attack of a weapon with either blessing staggers a Dreg Bruiser, and never leaves it immune for longer than staggered,
so each hit counts. One Bruiser alone, as a swing hits the next enemies more weakly. No Poxwalker: a chain of light
attacks can knock it down, as each stagger in a row and each stack of Thunderstrike makes the next one stronger, and it
is then immune for 2.25 s but staggered for no more than 1.5 s at worst. The hits in between are false, in up to 46 % of
the scenes by the weapon and its stats. A Crusher is always immune for longer than staggered, for 3 s and more: at 8
stacks a quarter to nearly all of the heavy attacks of 15 are false, fewest with Thunderstrike's stacks, and with poor
stats many of the weapons never get it to 8. [The game's stagger functions run offline with the weapons' own chains and
times, at power level 500 and every weapon stat, without talents or other blessings.]

How much too high the number then was in the runs is in the regression tests, "Increment 14b's sessions".

Scene 17 without an Ogryn: a Power Sword with Supercharge, 1 to 4 stacks a hit with its special on, hits without it
between them; not a Veteran whose talent makes repeated hits brittle, as those then renew it too. A Combat Axe or
another weapon with Thunderous renews with every hit, so it has none to leave out.

`rending_burn_debuff` (renewed at 20) has no scene of its own: 5 and 6 test it too if the weapon has Penetrating Flame,
and 10 if the maul has Burning Persecution. The rules that no scene tests rest on test_renewals.lua and
tools/blessings.lua alone: Burn by the servo skull, a Sister's melee hits, an Ogryn's explosions and shots in the
ranged stance and the maul's special attack; Warpfire by critical hits; Brittleness by the arc grenade, the drone, the
dog, a Veteran's repeated hits, a Skitarius's electrocutions, a bleed's ticks and the blessings that ask for another hit
than 17's, such as one on a weakspot (the combat sword p4's, with its blade blessed); explosions of a weapon with a
blessing, and pushes with one that brings Brittleness. A Veteran's hit counts where the order of the reports says that
his last two shots or swings hit the same enemy first; with a bolter, bolt pistol or plasma gun log it on one enemy
alone, as the blast of the shell can renew another one than the shot hit.

Scenes 5 and 6 test nothing while the stacks still rise: a flamer renews only at its own maximum, 8 to 16 stacks by its
burn stat, which one charge or clip often does not reach. The 3 m matter too: from about 0.8 of the flame's range on
(which is 7.5 m for a poor pistol), the first burn of each trigger pull can come before its first hit and is then
missed. In scene 7 only five renewals came in about 15 s, as the stacks of six enemies rise slowly: sweep on until
`{ op = "renewals" }` counts ten or more.

If time is short: 1, 2, 3, 5 with 4, 6, 14, 15, 17, 18, 11, then the rest. After the runs above 3, 17 and 11 come first.
Brittleness needs an armoured enemy to be of use, but its stacks and their renewals are the same on any. Two appliers on
one enemy, such as two flamers with different maxima, need a second player and cannot be tested here;
tests/Healthbars/test_bench.lua drives that case offline: while the first one's window runs, the second one's hits above
its own maximum are false.

Clean up: `remove` (it stops the log, the section and the census and resets `peer`), then as increment 14.

## Profiling in the game

The harness times whole spans. To see where inside a span the time goes, LuaJIT's sampling profiler, `jit.profile`,
works in the game as well (`probe` reports whether it loads); with the JIT off it samples the interpreter. D2's check
(performance report 7.19) ran it through `dt-cli exec` during a harness run, with nothing added to the harness:

- `jit.profile.start("li1", callback)`: samples at line level, one every 1 ms. The callback dumps the stack with
  `jit.profile.dumpstack(thread, fmt, depth)`.
- Mod files run as chunks without a file name, so a mod frame dumped with `l` reads `[string]:LINE` whatever its
  file. Dump the names too (`f`) and place a line in its file by the function it sits in.
- Count samples per function anywhere on the stack (inclusive) and per line of the sample's own frame (self), and set
  a function's share of the samples against the span the harness timed in the same run.
- In 7.19 the hot lines were those at or right after a first read of a per-enemy table, a cost that the offline
  bench, with every table in the cache, does not show.
- The callback runs inside the timed spans; in 7.19 `r_us` was about the same with the profiler on as without it.

## Reading the numbers

- **Healthbars' cost:** `conditions.on.total_us_median_of_medians - conditions.off.total_us_median_of_medians` (`total_us_median_of_medians` is, despite its name, the mean of the blocks' medians; the performance report's 7.17 takes the median of the blocks' `stats.total_us.median`, and of `stats.r_us.median`, per condition instead); the same difference of `total_us_mean`, with both `total_us_stderr`, shows how stable the run was.
- **Forced-visible cost:** the same with `vis`.
- **Path R per bar:** `r_us_per_drawn_bar` of a block, Path R's update and draw (block means) over the bars it drew.
  `total_us` already holds `r_upd` and `r_drw`, so `on - off` compares the two renderers the same way.
- **Path R per text:** `r_us_per_text`, the median of Path R's update and draw over the median of the texts it drew:
  its whole cost per text, bars included, beside `r_us_per_drawn_bar`.
- **R2's added time per text** (R-17): Δ = `num - off` (`total_us_median_of_medians`) of each run;
  (Δ texts on − Δ R2 off) over the texts-on `num` blocks' median `texts_drawn` (`r_text_counters`), minus S. The world
  markers' per text the same with step 6's Δ, over the same texts.
- **A number's own part** (R-17; at most about 1.3 µs since 2026-12-19): the median of the texts-on `num` blocks'
  `stats.r_us.median` less the label-only run's, over the numbers drawn (the two runs' difference in median
  `texts_drawn` while no DPS report shows), minus the probe's `text_number_17`, as R-17b took it (performance report
  7.17).
- **The grid's parts per slot** (R-21): per renderer, Δ = `total_us_median_of_medians` of a block with a load minus
  that of the same scene's run without one, fitted over the loads and Rager counts as
  `a × icons + b × texts + c × glyphs` with the block's `grid_counters` means (Path R's `r_grid_icons`, `r_grid_texts`,
  `r_grid_glyphs`; the world markers' `m_grid_*`). Each renderer's own part of a slot is its parts less the engine's
  draw calls priced by R-00b (`status_icon_*` for an icon, `status_text_*` for a text); the budget (D1) holds Path R's
  own part to half the world markers'.
- **Numbered candidates** (R-17): (`stats.r_us.median` of `away` − of `idle`) over `numbered_candidates`' median, and
  of `back` over its candidates in view.
- **World-marker floor** (gate R in the modernization plan): the cost of keeping the markers in the world-marker
  system once their own update returns at once.

  ```text
  floor ≈ (total(sleep) - total(off)) from step 7  -  fn(sleep) from step 8
  ```

  `fn` includes part of one clock read per call, so the true floor lies between this value and this value plus
  `fn_calls × qpc_mark_and_read_us`. Compare it with `on - off` of 26.10.24.
