# Healthbars bench

Offline tools for working on what Healthbars costs per frame and what it draws. Nothing here ships with the mod, and none of them needs the game running.

- `bench.lua` measures the Lua time and the engine calls Healthbars adds to a frame in a seeded fight.
- `record.lua` writes every visible draw call of that fight to a file, so two versions of the mod can be compared: the same file means they draw the same.
- `parity.lua` checks that Path R's draw (`HealthbarsDraw.lua`) makes the same calls as the world-marker element for the same bars, over a grid of render settings.

It is a model, not an in-game measurement. Read "What it is not" before quoting a number.

## What you need

- LuaJIT 2.1 on your `PATH`.
- A copy of the game's Lua source: the folder that holds the game's `scripts` folder, for example the `../Darktide-Source-Code/` checkout that `.luarc.json` mentions. No file of the game is in this repository.

## What runs

- **Real code:** the mod's own files, unmodified, and the game's own HUD code from your source copy (`HudElementBase`, `HudElementWorldMarkers`, `UIWidget`, `UIPasses`, `UIRenderer`, `UIScenegraph`, `HuskHealthExtension`, `class`).
- **Stand-ins:** every engine native (`Unit`, `Camera`, `Vector3`, `Gui2`, ...) is a small Lua function in `natives.lua` that can count its calls. DMF, the managers, the camera, the buff extension and the fight are fakes in `bench.lua`.
- **Interpreter:** LuaJIT with the JIT off (`-joff`), as the game runs Lua.

## The fight

Seeded, so every run and every version of the mod sees the same one. Enemies stand within 40 m, three in four in a 100 degree arc ahead, and the camera sweeps 40 degrees to each side. Elites and specials are hit every 4 s on average, horde enemies every 3 s, for 5 to 30% of their health; the dead are replaced.

| Scenario | Elites and specials | Horde enemies |
| --- | --- | --- |
| `light` | 8 | 40 |
| `heavy` | 30 | 120 |
| `extreme` | 80 | 200 |

Every hit can leave debuffs, whether or not the mod shows them: bleed (50%), brittleness (50%), burn (30%), soulblaze (15%), toxin (15%) and electrocution (15%), lasting 4 to 8 s unless applied again.

## The configs

Every config starts from the defaults in `Healthbars_data.lua`.

| Config | What is on |
| --- | --- |
| `bars` | Only the health bars. |
| `debuffs` | The bars with the DoT and debuff indicators. |
| `full` | The defaults: bars, indicators, damage numbers, DPS reports and info labels. |
| `full_alt` | The same with the settings that take the other branches: a 2 s post-kill display, a 1 s DPS report, "numbers only" DoTs, brittleness as time left, bleed as icon only, enemy names as labels. |

In `full` and `full_alt` every third hit is a weakspot hit and every fifth a critical one, and a wall blocks the line of sight of a changing third of the markers. In `bars` and `debuffs` nothing blocks the view.

## Measure

From the repository root:

```sh
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy debuffs
```

Arguments: the game source, the Healthbars folder to measure, then optionally the scenario (`heavy`), the config (`bars`), the number of measured frames (`3600`, after 600 warm-up frames) and the mode (`time` or `count`). The folder `none` measures the empty HUD.

One line comes back:

- `mean_us`, `median_us`, `p95_us`, `p99_us`: Lua microseconds per frame for the mod's attack-report hooks and the update and draw of the world markers element.
- `markers`, `markers_drawn`: markers alive, and markers the game drew, per frame.
- `truth_*`: what the fight held per frame (elites and specials on screen within 25 m, how many of them damaged, how many with debuffs, how many debuffs), and `shown_debuff_bars` and `shown_debuffs`: what the mod showed. Compare them before trusting a number: they prove the display was on.
- With `count`: `natives_per_frame`, and every engine call by name per frame. Draw calls are `Gui2.rect`, `Gui2.bitmap` and `Gui2.slug_text` (text).

Time a cell three times or more and take the median; close other programs first. The line `[dmf] placeholder hook target HudElementBossHealth` is expected: the bench has no boss bar.

## Compare two versions

To check that a change draws exactly what the code before it drew, record both on the same scenario and config and compare the files:

```sh
git worktree add ../healthbars-main main
luajit -joff scripts/bench/healthbars/record.lua before.txt ../Darktide-Source-Code ../healthbars-main/Healthbars heavy full 1500
luajit -joff scripts/bench/healthbars/record.lua after.txt ../Darktide-Source-Code Healthbars heavy full 1500
cmp before.txt after.txt
```

`record.lua` takes the output file and then the arguments of `bench.lua` up to the frame count. Each line of the file is one `Gui2.rect`, `Gui2.bitmap`, `Gui2.bitmap_uv` or `Gui2.slug_text` call with all its arguments: position with layer, size, colour, text, font size and options. Calls that cannot show anything are left out (a colour with alpha 0, an empty text) and counted as `left_out`, so a change that only stops drawing invisible things leaves the file as it was.

Run `full` and `full_alt` as well as `debuffs`: between them they cover the damage numbers, the DPS report, the labels, the post-kill display, blocked sight lines and both DoT layouts. A recording of 1,500 frames is about 35 MB.

## Path R's draw against the world markers

```sh
luajit -joff scripts/bench/healthbars/parity.lua ../Darktide-Source-Code Healthbars
```

`parity.lua` runs the game's own `HudElementWorldMarkers` with Healthbars' marker template (its update, the template's update function writing each bar's styles, the distance fade, the layers, `UIWidget.draw`, `UIPasses` and `UIRenderer`) and `HealthbarsDraw.lua` with records that carry the bar each widget got, from the same camera, and captures every `Gui2` draw call of both. Each frame holds 40 bars over health fractions, ghosts, shields, line of sight, places in and out of view and reach, the screen's edges and the 1-px floor; each of its 1,152 frames has its own render settings (HUD scale, HUD and renderer alpha, colour intensity, pixel snap, render pass and hdr, start layer, material flags, render pass flag). The call lists must be equal, number for number, once calls that cannot show anything (0 wide or high, alpha 0) are left out on both sides, and both must agree on which bars are in view. The last line is `parity: ... differences=0 view_differences=0`; the exit code is 1 on a difference, and the first differences are printed.

The unit tests run it too: `test_draw.lua` starts it when they find a copy of the game's source, named by the `HB_GAME_SOURCE` environment variable (the folder that holds the game's `scripts` folder) or else `../Darktide-Source-Code`, and skip it otherwise (see `tests/Healthbars/README.md`).

That `HealthbarsRecords.lua` gives each record the same bar the template's update function gives its widget is `test_r_parity.lua`'s job; together the two cover the bar from the health read to the draw call.

## What it is not

- **Not engine time.** The renderer, text layout, raycasts and every other native cost nothing here. A change that removes engine calls saves more in the game than the Lua time says.
- **Not a frame rate.** It says how many microseconds of Lua the mod adds to a frame on your PC, not what the game's FPS becomes.
- **Not the whole mod.** There is no boss bar, so the vanilla boss bar indicators do not run. Nothing staggers, so the stagger indicator never shows. Animation Events is absent.
- **Not every setting.** One fight shape, one resolution (1920x1080), no HUD scaling, and the four configs above.
- **Not proof of what the player sees.** The same draw calls mean the same picture only as far as the stand-ins carry the arguments. Look at a change in the game as well.

## After a game patch

The bench loads the game's HUD code from your source copy, so a patch that changes that code changes what is measured, and one that adds a new engine call or manager to it can stop the bench with an error that names what is missing. Add the stand-in to `natives.lua` or the fake to `bench.lua`. Last run on Darktide 1.14.1.
