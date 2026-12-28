# Healthbars bench

Offline tools for working on what Healthbars costs per frame and what it draws. Nothing here ships with the mod, and none of them needs the game running.

- `bench.lua` measures the Lua time and the engine calls Healthbars adds to a frame in a seeded fight, drawn by Path R's HUD element or, in a tree before R4, by the world markers.
- `record.lua` writes every visible draw call of that fight to a file, so two versions of the mod can be compared: the same file means they draw the same.
- `compare.lua` compares two recordings frame by frame with a tolerance, for drawings that may differ in order and layers: Path R against an older tree's world markers.
- `parity.lua` checks that Path R's draw (`HealthbarsDraw.lua`) makes the same calls as the world-marker element for the same bars, texts and DoT and debuff slots, over a grid of render settings, with a marker file that holds the world-marker template as the oracle: since R4, `998ccc2`'s, frozen as the tests' oracle.

It is a model, not an in-game measurement. Read "What it is not" before quoting a number.

## What you need

- LuaJIT 2.1 on your `PATH`.
- A copy of the game's Lua source: the folder that holds the game's `scripts` folder, for example the `../Darktide-Source-Code/` checkout that `.luarc.json` mentions. No file of the game is in this repository.

## What runs

- **Real code:** the mod's own files, unmodified, and the game's own HUD code from your source copy (`HudElementBase`, `HudElementWorldMarkers`, `UIWidget`, `UIPasses`, `UIRenderer`, `UIScenegraph`, `HuskHealthExtension`, `HudHealthBarLogic`, `class`; with `boss=N` also `HudElementBossHealth` with its definitions and settings).
- **Stand-ins:** every engine native (`Unit`, `Camera`, `Vector3`, `Gui2`, ...) is a small Lua function in `natives.lua` that can count its calls. DMF, the managers, the camera, the buff extension and the fight are fakes in `bench.lua`. The fake's buff templates also stand in for the game's `BuffTemplates`, from which the mod's status engine reads its values, stack caps and durations at load: they hold the debuffs the fight applies (Brittleness's `rending_debuff` with the game's value and 5 s), and the indicators' other sources are off. `parity.lua` hands the mod no templates at all.
- **The HUD:** the world-marker element, then the HUD elements the mod registers, as DMF injects them into a new HUD: each one's validation, then its file (run again for every HUD, as DMF's `require` does), then the class's `new` with the draw layer and the scale. The HUD updates and draws its elements as `UIHud` does, `begin_update` and `end_update` only where an element has them.
- **Interpreter:** LuaJIT with the JIT off (`-joff`), as the game runs Lua.

## The fight

Seeded, so every run and every version of the mod sees the same one. Enemies stand within 40 m, three in four in a 100 degree arc ahead, and the camera sweeps 40 degrees to each side. Elites and specials are hit every 4 s on average, horde enemies every 3 s, for 5 to 30% of their health; the dead are replaced.

| Scenario | Elites and specials | Horde enemies |
| --- | --- | --- |
| `light` | 8 | 40 |
| `heavy` | 30 | 120 |
| `extreme` | 80 | 200 |

Every hit can leave debuffs, whether or not the mod shows them: bleed (50%), brittleness (50%), burn (30%), soulblaze (15%), toxin (15%) and electrocution (15%), lasting 4 to 8 s unless applied again.

What the game hands a HUD element is there too: every hit writes an attack report into the attack report manager's ring as the game's `add_attack_result` does, before the mod's attack-report hooks run (a tree from R4 on has none); a death triggers `unit_died` before `HEALTH_ALIVE` is cleared, as the health system does for a client's enemy; and the health system's map of extensions holds every enemy from its spawn until it is removed.

With `boss=N` there are boss health bars too (see "Boss bars").

The session says it is a client (`is_server` is false), so health is read from game objects. By default a hit still records on the enemy's health extension what only the host knows, the attacker, hit zone and critical hit, as the recordings of the world markers have always had it; `peer=client` takes that away (see "Options").

## The configs

Every config starts from the defaults in `Healthbars_data.lua`.

| Config | What is on |
| --- | --- |
| `bars` | Only the health bars. |
| `debuffs` | The bars with the DoT and debuff indicators. |
| `full` | The defaults: bars, indicators, damage numbers, DPS reports and info labels. |
| `full_alt` | The same with the settings that take the other branches: a 2 s post-kill display, a 1 s DPS report, "numbers only" DoTs, brittleness as time left, bleed as icon only, enemy names as labels. |
| `text` | The texts without the DoT and debuff indicators: the defaults with every enemy's DoTs and debuffs off, so bars, damage numbers, DPS reports and armour-type labels. |
| `text_alt` | `full_alt`'s settings with every enemy's DoTs and debuffs off: enemy names as labels, a 2 s post-kill display, a 1 s DPS report. |
| `status` | `full`'s settings without walls, with tags (below). |
| `status_alt` | `full_alt`'s settings without walls, with tags. |

In `full`, `full_alt`, `text`, `text_alt`, `status` and `status_alt` every third hit is a weakspot hit and every fifth a critical one. In `full` and `full_alt` a wall also blocks the line of sight of a changing third of the bars: for the world markers every third marker by its id, moving on every 40 rounds of rays; for Path R, which casts fewer rays, every third enemy, moving on every 40 frames. In `bars`, `debuffs`, `text`, `text_alt`, `status` and `status_alt` nothing blocks the view, so the two renderers' bars and texts can pair in `text` and `text_alt`, and their status grids in `status` and `status_alt` (see "Path R against an older tree"); that a text hides behind a wall with its bar is checked by `parity.lua` and `tests/Healthbars/test_r_parity.lua` instead.

In the fight debuffs come only with hits, which show an enemy's bar first. `status` and `status_alt` add tags: every 2 s (120 frames) one elite or special that was never hit, carries no buff and was never tagged gets Brittleness (`rending_debuff`, 2 to 6 stacks) for its template's 5 s, which deals no damage, chosen by a generator of its own. So an indicator appears on an enemy that only a poll of its buffs finds, and its bar and label show through it alone. A tagged enemy is not hit until 5.7 s after its tag ends (its hit rolls are still drawn), so when the tag ends nothing else keeps the bar: Path R shows it in full for the 5 s window the end opened and then fades it over 0.35 s; the world markers also fade it at the end of the tag, and then show it again for the rest of the window. The fight is the same as without tags up to the first hit a tag holds off; from there the hits draw other numbers. The other configs have no tags.

In `full`, `full_alt`, `status` and `status_alt` the bench's breeds have no weak spots and no armour by hit zone (`hit_zone_weakspot_types`, `hitzone_armor_override`), and a hit's critical flag on the health extension is cleared at the end of the fight's step, before the HUD reads it. So where the damage numbers take their colours from the health extension (the host's way, which the bench's default peer takes) they stay white, and the labels show the body armour. In `text` and `text_alt` every breed has a weak spot and super armour on the head, and the critical flag is cleared at the start of the step, as the game clears it at the start of a frame: on the host's way a head hit's number is yellow, a critical hit's is orange and starts a number of its own, and after a head hit the armour label shows super armour. With `peer=client` the numbers take their colours from the attack reports instead, which carry them only with `reports=full` (see "Options").

The render configs are `bars`, drawn with one of the HUD's render settings changed, for both renderers:

| Config | Setting |
| --- | --- |
| `hudscale` | HUD scale 1.3333 (the render settings' scale, and the elements' start scale) |
| `alpha` | Render settings alpha 0.6 |
| `intensity` | Colour intensity 0.8 |
| `snap` | Pixel snap on |
| `renderpass` | The renderer's base render pass and render pass flag set, with hdr: the `_hdr` pass name and the render pass layer in the material flags |
| `layer7` | Draw layer 7 for the elements, so their start layer is 7 |

## Options

Options are `key=value` arguments anywhere after the Healthbars folder; the other arguments keep their order.

| Option | Values | Meaning |
| --- | --- | --- |
| `renderer` | `markers`, `r` | Which renderer draws the bars: the world-marker template, or Path R's HUD element (`HudElementHealthbarsOverhead`), through the mod's session flag (`persistent_table("dev").renderer`) set before the mod loads. Without it the tree draws with its own default, which the bench reads once the mod has loaded: the renderer switch's choice (`mod._renderer`) in a tree with the switch, Path R in a tree with Path R's runtime (`mod._hb_runtime`) and no switch (from R4 on), the world markers in a tree without the runtime (before Path R). A renderer the tree does not draw with is refused: `markers` in a tree without the world markers, `r` in a tree without the runtime, and either one where the tree's switch chooses the other. From `ca4ac56` (R4-4) on, a tree has Path R alone, so `markers` is for older trees and refused in this one. Name it in every command whose result depends on it. |
| `los` | `default`, `assume_clear` | `assume_clear`: new bars start in clear view. Path R's new records start at line of sight 1 (its `los_assume_clear` knob) instead of hiding until their first ray's result ("settle"); a new marker starts as if its first ray had come back clear. By default a marker's line of sight stays at 0 until the world-marker element casts its first ray, which it does only once the marker is in view, and then fades in over 0.1 s. Use it to compare the two renderers' drawing apart from their first line of sight. |
| `peer` | `default`, `client` | `client`: hits record nothing on the enemy's health extension (only the host sets the last damaging unit), a killing blow's attack report names no unit (the host leaves it out, `attack_report_manager.lua:211-226`), and one in ten other reports names none either, a stand-in for reports that come late or not at all, so that Path R has to find those changes with its sweep. |
| `boss` | `0` (default) to `12` | `N` Plague Ogryns with boss health bars, drawn by the game's own boss health element (see "Boss bars"). `0` runs exactly as before the option existed. |
| `occupant` | `compass` | With `boss=N`: a stand-in for the Expedition compass in the HUD's element maps, shown and hidden every 3 s, so that a boss HUD that moves out of the compass's way moves in the measured frames (see "Boss bars"). Without it the HUD has no element maps, as before the option existed. |
| `marks` | `0` (default) to `3` | With `boss=N`: every boss carries as many grudge marks as `marks` gives (`marks=3`: three), which the boss element shows under its bar and rewrites in every update (see "Boss bars"). `0` runs exactly as before the option existed. |
| `reports` | `default`, `full` | `full`: every attack report carries the hit's weakspot (a head hit) and critical hit, and with `peer=client` only a killing blow's report leaves out its unit, as the game's does; every other report names its unit. A client's damage numbers then take their weakspot and critical colours from the reports (the world markers through the mod's attack-report hook, in a tree before R4; Path R from the manager's ring). `default` runs exactly as before the option existed. |
| `warning` | `default`, `off` | `off` turns **Warn before effects end** off, which is on by default since the commit after `cc4e706`: an icon that pulses has another colour in every frame, so a recording compares with one of a tree before the setting (or with the world markers) only with `warning=off` on this side. A tree without the setting ignores it. |
| `order` | `default`, `spawn` | How overlapping bars lie on each other. By default the nearest enemy's is on top, and icons and texts lie above all bars. `spawn` is the order before that: the one in which the enemies appeared, as the world markers' (the runtime's development knob `spawn_order`). Only the layers differ between the two. To compare with an older tree or the world markers, use `order=spawn` on this side; `compare.lua` cannot read the new layers. A tree without the knob ignores the option. |
| `cover` | `default`, `on` | `on` turns **Fade healthbars behind other enemies** (#192) on, which is off by default, at its default opacity, with stand-ins for what the setting reads of the game: the list of the side's enemies (the fight's, with the bodies of the dead), a tag on one enemy in 16, and `Camera.vertical_fov` as the angle of the camera that draws. A teammate then hits two of three enemies in place of the player, whose own hits keep a healthbar at full strength for 3 s; the hits themselves are the same. The line that comes back has `r_faded`, the healthbars in view that are faded or on the way there or back, per frame, and `r_looks`, the looks of the whole run (one every 0.2 s). `default` runs exactly as before the option existed. A tree without the setting ignores it, but for the teammate's hits. |
| `numbers` | `default`, `off` | With `boss=N`: `off` turns **Boss healthbar numbering** (#370) off, whose digits stand in the bosses' names by default. A recording compares with one of a tree before the setting only with `numbers=off` on this side; without it the names are all that differs. The bench has no enemy tags, so it does not reach the numbers on them. A tree without the setting ignores it. |
| `schedule` | `staggered` (default), `legacy` | The DoT and debuff indicators' poll schedule, through the mod's session flag (`persistent_table("dev").status_schedule`) set before the mod loads. `staggered` gives each marker its own poll phase and polls every 0.1 s exactly; `legacy` is the cadence from before the status engine: every marker's timer starts at 0 and goes back to 0 at each poll, so a marker polls in the first frame that ends 0.1 s or more after its last poll, which is every 7th frame at 60 fps, and markers made in the same frame poll together. With `legacy` the status engine records the same `debuffs`, `full` and `full_alt` draw calls as the code before it, so the default schedule changes only the frames in which the indicators update. A tree without the flag ignores it. |

## Boss bars

With `boss=N` the game's `HudElementBossHealth` (from your source copy) is required before the mod loads, so the fake DMF hooks the game's class and the mod's `hook_require` finds its definitions loaded, and the element is added to the HUD after the world markers, with the HUD scale, updated (with its `begin_update` and `end_update`) and drawn as `UIHud` does. Healthbars' boss bar indicators run on it as in the game.

- **The scene:** `N` Plague Ogryns start boss encounters in the first frame. They stand outside the fight: no world marker, no Path R record, no place in the hordes' count, and their own random generator, so the rest of the fight is the same as without them. Each is hit like an elite, with the same debuff schedule, and loses 1 to 4% of its health per hit down to 10%. From `N = 2` on, every 6 s the first boss ends (it dies and leaves) and a new one starts: the bars shift down and the new boss comes last. With `N = 7` the seventh waits in the element's queue and is promoted at each end; up to 6 bars show, bars 3 to 6 on vanilla's on-demand groups 4 to 7 of Darktide 1.14, each with Healthbars' own indicator widget (its rows above the bar).
- **Stand-ins:** the event manager, the game mode without Havoc (`game_mode():extension()` is nil), the difficulty's max health for the breed (the bosses have the same, so no name is "weakened"), each boss's breed, boss extension (display name, `is_empowered` false, `boss_is_depleted_interrupter` false), health (max and current), the bench's buff extension (with `has_buff_using_buff_template`) and no Toughness; 35 grudge mark templates no buff uses, so the element's grudge mark scan costs what it costs in a mission without grudge marks; `Localize`.
- **Grudge marks (`marks=N`):** every boss carries, from its start to its end, the buffs of the first `N` of those 35 templates, which never expire. The element's scan then finds `N` marks: it shows their names (the templates' loc keys, as the bench's `Localize` returns them) under the bar, and in every update it writes their texts and, on the two top bars of 2 or more bosses, their offset y (`hud_element_boss_health.lua:277-283, 584-649`). With `boss=3` or more, Healthbars then moves bars 3 and 4 below the marks of the top bar above them. The marks are buffs of the bench's own kind with no keyword or stat, so the fight's debuffs and the indicators stay the same.
- **The compass (`occupant=compass`):** the bench's HUD gets the element maps a `UIHud` keeps, its elements by class name and which are visible (`ui_hud.lua:20, 41, 263-266, 293-306`), with every element of the bench's HUD and a stand-in for the Expedition compass (`HudElementPlayerCompass`, visible). The stand-in is neither updated nor drawn: it starts with `_show_compass` true, the flag the compass shows and hides itself with (`hud_element_player_compass.lua:347`), and flips it every 3 s (180 frames), outside the timed span. A Healthbars that moves the boss HUD down below the shown compass (8i) moves it down and back up about ten times a minute, so its eases and the scenegraph updates they need run in the measured frames. A Healthbars without that move does not read the maps and runs as without the option.
- **Output:** `boss` (N), `boss_us`, `boss_update_us` and `boss_draw_us`: Lua microseconds per measured frame, the mean, of the boss element's update and draw (Healthbars' hook on the update included; also part of `mean_us` and the other frame numbers); `boss_update_median_us`, `boss_update_p99_us`, `boss_draw_median_us` and `boss_draw_p99_us`: the median and the 99th percentile of the same update and draw times over the measured frames, which show what a few frames cost (an ease of the moving boss HUD, a grudge mark rewrite) where the mean hides it; `occupant` and `marks` when given; `boss_writes`: the boss bar indicator widgets written per frame, from the layout's counters (`HealthbarsLayout.lua`'s `Layout.counters`, the second value of the same `get_status` as `status_polls`, so with either renderer), left out for a tree without them; `boss_shrinks`: the writes per frame whose row of indicators was shrunk to fit its bar (since 8f), left out for a tree without the counter.
- **Recordings:** `record.lua` passes the option to the bench and records the boss element's draw calls with the rest, each frame's boss draw calls sorted: the element draws a bar's widgets in `pairs` order, and current LuaJIT 2.1 builds seed their string hashes in every process, so that order can change from one run to the next. Sorted, a recording with `boss=N` is the same in every run (`tests/Healthbars/test_boss.lua` runs the bench and two recordings with `boss=2`). `boss=0` records exactly what the bench recorded before the option existed, and so do `boss=N` recordings without `occupant` and `marks`.
- The fight applies at most 6 effect types (bleed, brittleness, burn, soulblaze, toxin, electrocution), so no boss row in a recording holds more than fit at full size (8 on bars 3-6, 10 above a double bar's name) and none shrinks (`boss_shrinks` is 0); `test_layout.lua`, `test_boss.lua` and the parity scenarios (group B's "everything at once" and the seeded runs, with boss bars) cover the rows that shrink. The overhead markers' cap (a ninth debuff) is not reached either.

```sh
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy debuffs 3600 time boss=6
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy debuffs 3600 time boss=6 marks=3
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy debuffs 3600 time boss=2 occupant=compass
```

## Measure

From the repository root:

```sh
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy debuffs
```

```sh
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy bars 3600 time renderer=r
```

Arguments: the game source, the Healthbars folder to measure, then optionally the scenario (`heavy`), the config (`bars`), the number of measured frames (`3600`, after 600 warm-up frames), the mode (`time` or `count`) and the options. The folder `none` measures the empty HUD.

One line comes back:

- `renderer`, the renderer that drew (see "Options"); `los` and `peer` when they are not `default`, and `schedule` when it is given.
- `mean_us`, `median_us`, `p95_us`, `p99_us`: Lua microseconds per frame for the mod's attack-report hooks and the update and draw of the HUD's elements (the world markers' and Path R's).
- `markers`, `markers_drawn`: markers alive, and markers the game drew (in view and in reach, also when transparent), per frame.
- With `renderer=r`: `r_records`, `r_candidates` and `r_bars_drawn`, per frame, from Path R's counters (`dev_snapshot`): enemies with a bar that may show, enemies tracked without one, and bars drawn. Also `r_texts`, the texts drawn (damage numbers, DPS reports and info labels), `r_numbers_live`, the damage numbers Path R keeps (drawn or not), `r_numbered`, the numbered candidates (candidates that kept their damage numbers when their bar went), and `r_dps`, the DPS reports drawn, each per frame. And the DoT and debuff indicators: `r_status_only`, the records visible through an indicator alone, with no hit since the enemy came (in view or not); `r_grid_records`, the records whose slots were drawn; `r_grid_icons` and `r_grid_texts`, their icons and texts; `r_grid_glyphs`, the texts' characters; each per frame, and left out for a tree whose runtime does not count them.
- `truth_*`: what the fight held per frame (elites and specials on screen within 25 m, how many of them damaged, how many with debuffs, how many debuffs), and `shown_debuff_bars` and `shown_debuffs`: what the mod showed. Compare them before trusting a number: they prove the display was on.
- With `status` and `status_alt`: `tags`, the tags of the whole run; `tag_active_frames` and `tag_window_frames`, the markers of tagged enemies never hit drawn with an alpha above 0 in the whole run, with the tag's indicator active and after the tag's end (its fade, the rest of its window and the last fade), summed over the frames; and `shown_status_only_bars`, the world markers drawn per measured frame with an active indicator on an enemy that was never hit, whose bar only the indicator shows. All but `tags` are 0 with `renderer=r`, which draws no marker.
- `status_polls`, `status_buffs`: the status engine's polls and the buffs they read, per measured frame, from its counters (`HealthbarsStatus.lua`, through the `get_status` Path R's runtime hands out, the core's own function (`HealthbarsCore.lua`; the marker template's before R4), so the same engine with either renderer; in a tree without the runtime, or whose runtime does not hand it out, through a world marker's template); left out for a tree without the engine.
- With `boss=N`: `boss`, `boss_us`, `boss_update_us`, `boss_draw_us`, their medians and 99th percentiles (`boss_update_median_us`, `boss_update_p99_us`, `boss_draw_median_us`, `boss_draw_p99_us`), `boss_writes` and `boss_shrinks`, and `occupant` and `marks` when given (see "Boss bars").
- `raycasts`: line-of-sight rays cast in the whole run.
- With `count`: `natives_per_frame`, and every engine call by name per frame. Draw calls are `Gui2.rect`, `Gui2.bitmap` and `Gui2.slug_text` (text). `bars_shown` is the bars on screen per frame (end caps drawn with an alpha above 0, either renderer), and `natives_per_bar` is the engine calls per frame for each of them. Both include the world-marker element's own calls, which it makes with no marker at all: subtract `natives_per_frame` of the `none` run (11) from the total before dividing for what the mod's bars cost. In `status` and `status_alt` the two renderers draw the same end caps, status icons and texts per frame, but for the frame in which a world marker's fade at an indicator's end reaches 0 and the old damage numbers of the world markers (heavy, 3,600 frames, `los=assume_clear`: `status` 29.29 `Gui2.bitmap` and 37.76 `Gui2.slug_text` a frame with the world markers, 29.30 and 35.03 with Path R; 1,501.8 engine calls a frame and 402.8).

Time a cell three times or more and take the median; close other programs first. Without `boss=N` the line `[dmf] placeholder hook target HudElementBossHealth` is expected: the bench then has no boss bar.

## Compare two versions

To check that a change draws exactly what the code before it drew, record both on the same scenario, config and renderer, and compare the files:

```sh
git worktree add ../healthbars-before HEAD~1
luajit -joff scripts/bench/healthbars/record.lua before.txt ../Darktide-Source-Code ../healthbars-before/Healthbars heavy full 1500 renderer=r
luajit -joff scripts/bench/healthbars/record.lua after.txt ../Darktide-Source-Code Healthbars heavy full 1500 renderer=r
cmp before.txt after.txt
```

Name the renderer: a tree from R4 on draws with Path R alone, a tree before Path R (`main`'s 26.10.24 among them) with the world markers alone, and the trees in between with their switch's default (see "Options"). Two trees that draw with different renderers are compared with `compare.lua` (next section), not with `cmp`.

When the older tree is from before one of these, switch it off on this side: the pulse of **Warn before effects end** with `warning=off` (configs with indicators), the nearest healthbar on top with `order=spawn` (every config), and the numbers of the boss bars with `numbers=off` (with `boss=N`). **Fade healthbars behind other enemies** needs nothing: it is off without `cover=on`.

`record.lua` takes the output file and then the arguments of `bench.lua` up to the frame count, and the options. Each line of the file is one `Gui2.rect`, `Gui2.bitmap`, `Gui2.bitmap_uv` or `Gui2.slug_text` call with all its arguments: position with layer, size, colour, text, font size and options. Calls that cannot show anything are left out (a colour with alpha 0, an empty text) and counted as `left_out`, so a change that only stops drawing invisible things leaves the file as it was.

Run `full` and `full_alt` as well as `debuffs`: between them they cover the damage numbers, the DPS report, the labels, the post-kill display, blocked sight lines and both DoT layouts. A recording of 1,500 frames is about 35 MB. `text` and `text_alt` draw the same texts without the DoT and debuff indicators and without walls; `status` and `status_alt` draw everything without walls, with the tags' indicators on enemies never hit.

## Path R against an older tree

Since R4 this tree draws with Path R alone. The world markers come from an older tree: `998ccc2` holds the last code before R4, and its `HealthbarMarker.lua` is the one the tests keep frozen. It is a commit of this work's pull request, which reaches `main` as one squashed commit, so fetch it first. This bench draws its world markers byte for byte as its own bench does [measured, offline: `heavy bars 600 renderer=markers`]. The two renderers draw the same bars with different calls in a different order: the world markers draw rects 0 wide or high (`health_max` always, the ghost and background often) and count every marker in view for the layers, Path R does neither. `record.lua --compare` writes a file for `compare.lua`: a header line with the renderer, config and draw layer, a `# frame N` line before each frame's calls, and rects and bitmaps 0 wide or high left out too. Without `--compare` the file is as before, so the recordings above keep comparing with `cmp`.

```sh
git fetch origin 998ccc2f8b31331e940e87a996cb846cbea58f62
git worktree add ../healthbars-998ccc2 998ccc2
luajit -joff scripts/bench/healthbars/record.lua --compare m.txt ../Darktide-Source-Code ../healthbars-998ccc2/Healthbars heavy bars 1500 renderer=markers los=assume_clear
luajit -joff scripts/bench/healthbars/record.lua --compare r.txt ../Darktide-Source-Code Healthbars heavy bars 1500 renderer=r los=assume_clear order=spawn warning=off
luajit scripts/bench/healthbars/compare.lua m.txt r.txt --bars-only
```

`compare.lua <a> <b> [--bars-only] [--tol 1e-3] [--show 10]` compares the files frame by frame. Within a frame the order of the calls does not count, and each rect's and bitmap's layer becomes its pass's place in the bar (`(z - start - 3) % 10` below `start + 303`, `z - start - 303` from there on, with the start layer from the header), a bitmap's taken modulo 10: a status icon is drawn 10 layers above its bar's first pass, so it lands on place 10 at the cap and 0 below it, and one renderer can be at the cap where the other is not. A bitmap pairs by its material, flags and options without the colour, and its place. Numbers compare within the tolerance. A text (`slug_text`: a damage number, DPS report, label or status text) pairs by its text, font, box, options without the colour, and its pass's place, the same way (2 for the DPS report and the label, `(2 + order) % 10` for a damage number, whose order is 0 for the newest and can pass the 10 places of a bar's layers, 1 for a status text, drawn 11 layers above); its position, font size and colour compare within the tolerance, its font size as a rect's size does. A status text's box (25 × 25) and options (its alignments, line spacing 1.2 and the shadow) keep it apart from the logic pass's texts (600 × 6, none of these), so a stack count "16" never pairs with a damage number 16. The text is read from the end of the line, so it may hold spaces, and a number (written with five decimals) does not pair with the same digits as a string. A call with no equal one on the other side is paired with the closest kind of difference: a LOS transition (the same call at the same place, only the alpha differs), size or colour (at the same place), position (the same size and colour within 20 px), or presence (`only_a`, `only_b`). Other calls (`bitmap_uv`) compare as whole lines; `--bars-only` keeps only the rects and the bars' end cap. The last line has the counts; the exit code is 1 when there is any difference but LOS transitions, or the frames differ, and the first `--show` differences are printed.

What to expect [measured offline, heavy, 1,500 frames after 600 warm-up], measured while one tree held both renderers (R1 to R3); Path R's recordings had not changed since `998ccc2` at R4 (its offline gate). This tree needs `order=spawn`, and `warning=off` for configs with indicators, for the same [inferred; `heavy bars` run for 120 frames against `998ccc2` with increment 18: all 18,171 lines equal with `order=spawn`], but for two rules of this tree's own, the healthbar's fade and the damage numbers' countdown:

- An indicator's end, and a hit during the fade-out: the world markers fade the bar although its window is open and then show it again; this tree shows it in full. Until that fade is over the calls differ in their alpha alone (LOS transitions), and in the frame in which it reaches 0 the marker's are missing (`only_b`), one frame an end. Heavy, 600 frames, `los=assume_clear`, with the numbers' edit (below) alone: `status` and `status_alt` 739 transitions in 170 frames and 34 missing calls in 9, `debuffs` 588 in 182 and 27 in 9, `text` and `text_alt` none; `bars` in 1,500 frames 12 in 4 and 3 in 1.
- Damage numbers count down out of view too, where the world markers' stand still and come back old. Heavy, 600 frames, `los=assume_clear`, with the fade's edit alone: the world markers draw 2,738 old numbers more in `text`, 3,331 in `text_alt`, 2,149 in `status` and 2,935 in `status_alt`, and 637, 713, 957 and 1,036 at another size or alpha.
- With both edits of `tests/Healthbars/support/oracle_corrections.lua`'s `MARKER_LIST` (`fade_after_window` and `numbers_out_of_view`) made in a copy of the old tree's `HealthbarMarker.lua`, every line of these pairs is equal but the dead bar's (next), at both schedules and in `status` and `text peer=client reports=full` too [measured, offline]. The counts below are with them.
- `bars` and every render config, both with `los=assume_clear`: every line equal except one enemy killed by one hit while its bar was not showing. The world markers show its dead bar for two frames, Path R shows nothing (difference I2 of the modernization plan's "R2 status", `doc/Healthbars/healthbars-modernization-plan.md`, which lists I1 to I12; its "R3 status" adds I13 and I14, neither of which the bench shows).
- Both at their default line of sight: also the bars that come into view on one side earlier: the world markers fade in a marker that never cast a ray, Path R's new records wait for their first ray ("settle", difference I8).
- `peer=client`: also the bars that Path R updates up to 0.1 s later (records) or about 0.2 s later (candidates) when a report names no unit (differences I4 and I3).
- `full` and `full_alt` differ by design: the two renderers' walls and line-of-sight schedules differ. `debuffs` has no walls: with `los=assume_clear` every line pairs, the bars and the indicators' grid calls alike (heavy, 600 frames, `schedule=staggered`: 89,777 lines equal, 51,520 of them grid calls, 27,682 icons and 23,838 texts; `legacy`: 89,588, 51,340 grid calls); the bars that indicators keep visible pair.
- `status` and `status_alt`, with `los=assume_clear`, have no walls, so every line pairs, the grid's included (heavy, 600 frames, `schedule=staggered`): `status` 109,775 lines equal, 48,523 of them grid calls (25,661 icons, 22,862 texts); `status_alt` 101,717, 37,003 grid calls (17,446 icons, 19,557 texts); nothing else, also at `schedule=legacy` (`status` 109,607 with 48,356 grid calls, `status_alt` 101,628 with 36,915) and in `status peer=client reports=full` (109,819 with 48,523). The bars, labels and numbers that indicators keep visible pair, through an indicator's end too: the rest of the window the end opened, and the fade. In both the 9 tags of the run's 1,200 frames give `tag_active_frames` 851 and `tag_window_frames` 864 (860 without the fade's edit). `tests/Healthbars/test_compare.lua` runs Path R alone: it checks that every grid call of a `status` recording is parsed and pairs with a slightly moved copy of itself.
- `text` and `text_alt`, with `los=assume_clear`: they have no walls, so every line pairs, bars and texts alike, with nothing else (heavy, 600 frames: `text` 55,233 lines equal, 10,513 of them damage numbers, 482 DPS reports and 11,025 armour labels, 3,958 of them super armour; `text_alt` 57,098 with 11,174 numbers, 240 reports and 11,507 enemy names; `text peer=client reports=full` 55,233, its labels all body armour, as a client's hit zone is never named).

### The indicators' polls

Path R polls the DoT and debuff indicators of every tracked enemy in the frames its world marker would (R3). `polls.lua` runs `bench.lua` with the same arguments as `record.lua` and writes, before every frame, warm-up included, the status engine's poll count so far and every tracked enemy's status state by its game object id: its poll timer (`%.17g`), due ticks, active indicators and signature's count. The world markers' states are their markers', Path R's its records' and candidates', whose timer is read from Path R's poll lane while the state is in it (`HealthbarsRecords.lua`'s `Records.status_timer`).

```sh
luajit -joff scripts/bench/healthbars/polls.lua m.txt ../Darktide-Source-Code ../healthbars-998ccc2/Healthbars heavy status 600 renderer=markers los=assume_clear
luajit -joff scripts/bench/healthbars/polls.lua r.txt ../Darktide-Source-Code Healthbars heavy status 600 renderer=r los=assume_clear
cmp m.txt r.txt
```

What to expect [measured offline, heavy, 600 frames after 600 warm-up, `los=assume_clear`]: `status` gives the same file for both renderers, byte for byte, at `schedule=staggered` and `legacy` (5,997 and 5,126 polls). `debuffs` gives the same file too, at both schedules (5,997 and 5,128 polls). Until R3 kept records visible through their indicators, it differed by one enemy killed by one hit, whose marker kept its state for two frames after Path R let it go (I2). That enemy is now a record at its death, because the window its last indicator's end opened still runs. `tests/Healthbars/test_compare.lua` compares both configs at both schedules over 120 frames, enemy for enemy.

## Path R's draw against the world-marker element

This comparison draws in the old order of overlapping healthbars, the world markers'; `tests/Healthbars/test_draw.lua` checks the new one.

```sh
luajit -joff scripts/bench/healthbars/parity.lua ../Darktide-Source-Code Healthbars --oracle tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua
```

`parity.lua` runs the game's own `HudElementWorldMarkers` with a Healthbars marker template, the oracle (its update, the template's update function writing each bar's styles, the distance fade, the layers, `UIWidget.draw`, `UIPasses` and `UIRenderer`) and `HealthbarsDraw.lua` with records that carry the bar each widget got, from the same camera, and captures every `Gui2` draw call of both. Each frame holds 40 bars over health fractions, ghosts, shields, line of sight, places in and out of view and reach, the screen's edges and the 1-px floor; each of its 1,152 frames has its own render settings (HUD scale, HUD and renderer alpha, colour intensity, pixel snap, render pass and hdr, start layer, material flags, render pass flag). The call lists must be equal, number for number, once calls that cannot show anything (0 wide or high, alpha 0) are left out on both sides, and both must agree on which bars are in view. The last line is `parity: ... differences=0 view_differences=0`; the exit code is 1 on a difference, and the first differences are printed.

The oracle is the marker file `--oracle <file>` names, which loads the folder's own `HealthbarsStatus.lua` and `HealthbarsLayout.lua` as the mod's marker file did, and whose constants and status engine Path R's draw is handed as well. Since R4 the mod's folder holds no marker file (its core is `HealthbarsCore.lua`), so the oracle is `998ccc2`'s, frozen as the tests' oracle, as above. Without `--oracle` it is the folder's own `HealthbarMarker.lua` while that file holds the world-marker template (its `update_function`), as in a tree before R4:

```sh
luajit -joff scripts/bench/healthbars/parity.lua ../Darktide-Source-Code ../healthbars-998ccc2/Healthbars
```

A folder without one, as this one, is refused with a message that names `--oracle`.

`--width <percent>` compares another width of the healthbars (`healthbar_width_scale`), with any of the modes: the oracle runs with its one `BAR_WIDTH` replaced in memory, and Path R's draw gets the released template and the width as its records hand it over.

With `--boss` it runs a boss bar's indicator widget instead: the mod's definition against the oracle's, written by the mod's own update from the same boss and drawn by the game's `UIWidget`, `UIPasses` and `UIRenderer`, over the 1,152 cells. The two lists are compared without their order, as the layers are in the calls. The oracle's calls get Sanctification's dark edge first, in `--grid` too, as the frozen marker file has none. `--outline soft_shadow` or `--outline full_edge` runs `--grid` or `--boss` with that value of **Outlined numbers**; the shadows or copies are worked out from the oracle's own calls, and numbers may then differ by a millionth. The last line of `--boss` is `parity-boss: ...`.

The unit tests run it too: `test_draw.lua` starts it, with `--oracle` named, when they find a copy of the game's source, named by the `HB_GAME_SOURCE` environment variable (the folder that holds the game's `scripts` folder) or else `../Darktide-Source-Code`, and skip it otherwise (see `tests/Healthbars/README.md`).

```sh
luajit -joff scripts/bench/healthbars/parity.lua ../Darktide-Source-Code Healthbars --texts --oracle tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua
```

With `--texts` it runs the texts instead: 432 frames of damage numbers, DPS reports and info labels, each with its own cell of `RESOLUTION_LOOKUP.scale` (1, 4/3, 2), the game's HUD scale (100, 80, 50 %; below 100 % the oracle's markers get the wider steps and the higher label that Healthbars draws there), renderer alpha, pixel snap, render pass and hdr, render pass flag and start layer, the render settings' alpha, colour intensity and material flags alternating, and a frame time from a seeded generator that goes to the element's update, its draw and Path R's draw. Every frame each of the 40 markers gets a new list of numbers (times around the expand, the shrink and the removal, expanding or not, values on both sides of 99, weak spots, critical hits; one marker with 9, so a number's order reaches 8). Markers 1 to 32 draw (a bar with 0 to 4 numbers, or only numbers with the bar off); 33 and 34 are transparent records with numbers, 35 a visible record with nothing to draw, and 36 to 40 numbered candidates (transparent, Path R's `numc` list); the markers that draw nothing come last, as the world markers count every marker in view for their layers and Path R only the records it draws. Markers 2 to 32 are dead in some frames, as the template's death branch leaves them: with the post-kill bar and a DPS report, the report alone after the post-kill hide, the report's timer reaching 0, or the post-kill bar alone; their reports cover a time from the first damage to the death of 0.5, 1, 1.0001 and 7.3 s and baselines of 0, 250 and the whole health, and Path R's text comes from `HealthbarsRecords.lua`. The info label is on for the markers that draw, in either mode, which alternates; their breeds have a body armour, super armour on the head and a torso whose armour localizes to an empty text, and names with a space, unlocalized or empty, and each unit names no last hit, a hit without a zone, the head or the torso in turn; text-only markers sometimes have no number and show their label alone. Path R's label comes from `HealthbarsRecords.lua` (`label_text`) for the marker's breed, mode and zone. The font manager's data has a path array and render flags that are not 0. Compared: the call lists, whether each marker Path R projects is in view (it projects no numbered candidate, and no record for its numbers alone), and after the draw every number list field by field. The oracle that `--oracle` names runs with the tests' intended differences from it (`tests/Healthbars/support/oracle_corrections.lua`'s `MARKER_LIST`): damage numbers count down out of view too, where the world markers' stood still, and the healthbar does not fade under an open window, which changes nothing here, as Path R's records take the marker's visibility; a folder's own marker file, without `--oracle`, runs as it is. The last line is `parity-texts: ...` with the counts of each number, DPS report and label state reached, `differences`, `view_differences` and `list_differences`.

```sh
luajit -joff scripts/bench/healthbars/parity.lua ../Darktide-Source-Code Healthbars --grid --oracle tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua
```

With `--grid` it runs the DoT and debuff slots instead: 300 frames, each at a HUD scale of 100 % on a screen of its own scale, in which the template's own update polls each marker's indicators from a buff extension of its own (the test fixtures' minion buff extension and buff templates, `tests/Healthbars/support/fake_buff_extension.lua` and `tests/Healthbars/fixtures/buff_templates.lua`; every marker's poll timer is set just under the interval, so every update polls) and writes the slots into the widget, which `UIWidget.draw`, the texture and text passes and `UIRenderer` draw after the bar. Path R's records get the same bars, labels and DPS reports as in the other runs, and a slot cache written by `HealthbarsLayout.lua`'s `Layout.write_overhead` from each marker's own status state, with the template's settings revision and the label row the update chose. The 40 markers have roles: DoTs only, DoTs and debuffs with the label's row on and an empty label, nine debuffs on a gunner (Stagger from its end time the ninth, which gets no slot, with DoTs in the second row in every second frame), the bar off (the slots alone), debuffs with a label drawn, debuffs only, no buff, dead in the post-kill time; four dead with a DPS report, the post-kill hide applied by the update in every second frame; and four transparent at line of sight 0 in every second frame (last, as for the texts). Each frame refills the buffs with stacks and duration progresses of their own (Time (s) down to "0"); the display settings change every three frames through four groups (the defaults; DoT numbers only with fonts 10 and the percent modes; fonts 24 and the time modes; numbers only with fonts 14 and 24 and the icon-only modes), each change a settings revision. The cells are the HUD scale, the HUD's and the renderer's alpha, colour intensity, pixel snap, render pass and hdr and start layer (288 frames), with the material flags and the render pass flag alternating, then 12 frames at a HUD scale of 0.05, where places and font sizes reach the 1-px floor. Compared: the call lists in order (texts, bar, then each slot's icon and text) and whether each marker Path R projects is in view. The last line is `parity-grid: ...` with the counts of the slot states reached (icons, the copies of the wreath's edge, the shadows or copies behind the numbers, texts, centred texts, numbers-only slots, the label's row, two rows, a ninth debuff, slots alone, dead, transparent, places and font sizes on the floor, frames past the last layer), `differences` and `view_differences`.

That `HealthbarsRecords.lua` gives each record the same bar the template's update function gives its widget is `test_r_parity.lua`'s job; together the two cover the bar from the health read to the draw call. The twin also compares the damage numbers' lists and every text, damage numbers, DPS reports and labels, with Path R's own draw.

## What it is not

- **Not engine time.** The renderer, text layout, raycasts and every other native cost nothing here. A change that removes engine calls saves more in the game than the Lua time says.
- **Not a frame rate.** It says how many microseconds of Lua the mod adds to a frame on your PC, not what the game's FPS becomes.
- **Not the whole mod.** Without `boss=N` there is no boss bar, so the vanilla boss bar indicators do not run. Nothing staggers, so the stagger indicator never shows.
- **Not DMF's dispatch.** The fake DMF calls a hook's handler directly. DMF itself allocates on every call of a hooked function a table for its return values and, while no mod has a normal hook on the function, a forwarding closure, the boss element's update included; the bench does not count that.
- **Not every setting.** One fight shape, one resolution (1920x1080), and the configs above.
- **Not proof of what the player sees.** The same draw calls mean the same picture only as far as the stand-ins carry the arguments. Look at a change in the game as well.

## After a game patch

The bench loads the game's HUD code from your source copy, so a patch that changes that code changes what is measured, and one that adds a new engine call or manager to it can stop the bench with an error that names what is missing. Add the stand-in to `natives.lua` or the fake to `bench.lua`. Last run on Darktide 1.14.2.
