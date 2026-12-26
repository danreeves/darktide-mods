# Healthbars performance report

What Healthbars costs per frame, before and after the overhaul of December 2026, how that was measured, and what is still open.

- **The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-performance-report.md)** holds every session, table and cost model. Tests, code comments and commit messages cite sections such as "performance report 7.21": **these numbers mean the long version**, and so does every section number below. The headings here have no numbers.
- **Where the two differ, this one is right.** The long version's tables 7.2 to 7.7 still say "Pending" where later sections have the number, it still calls [#352](https://github.com/danreeves/darktide-mods/pull/352) "not yet run in the game", and 7.23's "every target and stretch met" is true only while no healthbar is visible.
- **Open numbers** read "waits for the final session": one last session in the Psykhanium on the final build. "Not measured" means never measured.

Words used here:

| Word | Meaning |
|---|---|
| µs | A millionth of a second. At 144 frames a second a frame has about 6,900 µs. |
| Healthbars alone | Damage numbers, DPS report, info label and all DoT and debuff icons are off. |
| Idle | Enemies stand in view and none has been hit, so no healthbar is visible. |
| Every healthbar visible | The test tool forces all of them on screen: a hard case, not a usual fight. |
| World marker | The game's system for icons that follow a unit. Healthbars used it up to 26.10.24 and in #352. |
| Look | One reading of an enemy's effects for the icons, every 0.1 s. |
| Own HUD element | What replaced it: one element that watches the enemies and draws the visible healthbars itself. The long version calls it "Path R", its steps R1 to R4, and the sessions "checkpoints". |

Labels: [measured] in the running game; [measured, offline] outside it, Lua time only; [source] read in the code; [runtime] seen in the running game; [inferred] worked out from the others; [expected] not measured.

## Final results

- **80 idle enemies: 6,129 µs a frame with 26.10.24, 12 µs with the build of 2026-12-20**, 99.8 % less. **80 visible healthbars: 5,936 µs, then 218 µs**, 96 % less [measured, percentages inferred]. The goal was at least 75 %.
- With 80 visible healthbars a frame took 13 to 15 ms with 26.10.24 and about 7 ms with it switched off [measured, six samples]. In the same scene the frames of 2026-12-20 took 7.0 ms [measured].
- **The final build has not run these scenes yet.** The features after 2026-12-20 made a frame with visible healthbars dearer: 7 to 8 % more instructions, 8 to 11 % more time in the offline runs [measured, offline].
- **Everything measured in the game was measured as host.** The cost as a client, the usual case in missions, was never measured there.

| Build | Commit | Measured in the game |
|---|---|---|
| 26.10.24, the last release before the overhaul | `fa6f02c` | 2026-12-11, Darktide 1.14.2 |
| #352, the pull request this work builds on | `3b5b42c` | 2026-12-11, Darktide 1.14.2 |
| Build of 20 December, the new element with everything it replaces | `f902fb5` | 2026-12-20, Darktide 1.14.3 |
| Final build: `29445e6` with a safety switch and shorter comments | `d016d17` | waits for the final session |

### Healthbars alone, in the game

µs a frame, medians [measured]. The enemies are Ragers, an elite, 10 to 20 m ahead.

| Scene | Enemies | 26.10.24 | #352 | 20 December | Final build | Target (stretch) |
|---|---:|---:|---:|---:|---|---:|
| Idle | 8 | not measured | not measured | 7 | waits for the final session (about 7 [expected]) | 30 (15) |
| Idle | 30 | not measured | not measured | 10 | waits for the final session (about 10 [expected]) | 100 (40) |
| **Idle** | **80** | **6,129** | **1,928** | **12** | waits for the final session (about 12 [expected]) | 250 (100) |
| Idle | 150 | not measured | not measured | not measured | waits for the final session | none |
| Every healthbar visible | 8 | not measured | not measured | 40 | waits for the final session (about 42 to 46 [expected]) | 30 (15) |
| Every healthbar visible | 30 | not measured | not measured | 92 | waits for the final session (about 97 to 106 [expected]) | 100 (40) |
| **Every healthbar visible** | **80** | **5,936** | **2,681** | **218** | waits for the final session (about 230 to 250 [expected]) | 250 (100) |

- **Slow frames** (P95 / P99, the slowest 5 % and 1 %, 80 enemies; for the old builds on less off) [measured]: idle 6,420 / 6,599 µs with 26.10.24, 2,109 / 2,169 with #352, 15 / 20.5 with the build of 20 December. Every healthbar visible: 6,246 / 6,443, then 2,916 / 3,076, then 275.5 / 340.
- **Between sessions** the new element took 11 to 16 µs with 80 idle enemies and no icons. With 80 visible healthbars it took, after its first optimizations, 207 to 235 µs in sessions with frames of about 7 ms, and 250 in one with 10.4 ms [measured].
- **The expected values** start from the build of 20 December. Offline the final code adds 1.4, 3.0 and 7.3 µs with 8, 30 and 80 visible healthbars (the median difference of runs side by side), and the game has taken 1.5 to 4.5 times as long as the offline runs for such Lua. So the results with 30 and 80 can land on either side of their target.
- **The safety switch** came last and is in none of these numbers. The new element's update and draw now each run in one protected call per frame: after an error the healthbars above enemies stay off until the next HUD instead of stopping the game [source; not yet run in the game]. The two calls take about 0.01 to 0.03 µs a frame and allocate nothing [measured, offline].

### With texts and icons, in the game

As host, every healthbar visible unless noted, µs a frame [measured]. The world markers are those of the same build in the same session, so they already have #352's savings; about 100 to 165 µs of the game's own work is in their numbers.

| What shows | 80 enemies | 30 | 8 | World markers (80 / 30 / 8) | Build |
|---|---:|---:|---:|---|---|
| Damage numbers and info labels, with hits | 1,127 | 443.5 | 149 | 4,270 / not measured / not measured | `b3a3e78` |
| Six debuffs on every enemy | 1,882.5 | 678 | 213.5 | 5,403 / 2,009 / 630 | `a7da46b` |
| Seven DoTs on every enemy | 2,246.8 | 827.5 | not measured | removed by then | `f463c54` |
| Six debuffs and the label, shown by the debuffs alone | not measured | 895 | not measured | not measured | `1d94c6a` |
| **Every feature at its default at once** | waits for the final session | waits for the final session | waits for the final session | not measured, 26.10.24 neither | final |

- **The cost is in the drawing.** A damage number takes about 3.2 to 3.4 µs, an info label about 7, an icon about 0.8, and the number on it about 2.5 plus 0.4 a character. Most of what a text costs is the engine's own call [inferred from measured].
- **Boss health bars**, 1 / 2 / 6 bosses with 12 effects each, the game's own part included: 155 / 281 / 745 µs; without Healthbars' icons 88 / 153 / 398 [measured, `017dbe2`]. The bars changed since. The final build: waits for the final session.

### The final code against the old builds, offline

A simulated fight outside the game, on 2026-12-26, all builds in turn on one PC, five runs of 3,600 frames each. Medians in µs a frame, less the empty HUD's [measured, offline]. This is Lua time only, so compare the columns, not the numbers with those above.

| Fight (elites and specials / horde) | What shows | 26.10.24 | #352 | Final code (`29445e6`) | Against 26.10.24 | Against #352 |
|---|---|---:|---:|---:|---:|---:|
| Light (8 / 40) | healthbars | 180 | 80 | 18 | −90 % | −77 % |
| | the defaults | 252 | 116 | 33 | −87 % | −72 % |
| Heavy (30 / 120) | healthbars | 724 | 284 | 42 | −94 % | −85 % |
| | the defaults | 1,048 | 449 | 87 | −92 % | −81 % |
| Extreme (80 / 200) | healthbars | 2,445 | 827 | 99 | −96 % | −88 % |
| | the defaults | 3,856 | 1,393 | 212 | −95 % | −85 % |

- **Slowest 1 % of the frames** with the defaults: heavy 3,775, 1,500 and 368 µs; extreme 12,781, 4,823 and 877, the empty HUD's 30 or so included.
- **Engine calls a frame:** heavy 2,679, 1,181 and 197 with healthbars alone, 3,077, 1,452 and 364 with the defaults; extreme 7,949, 3,711 and 889 with the defaults. The empty HUD makes 11 of them.
- **Spread:** the runs lie within 6 % of their median for the final code, 17 % for #352 and 28 % for 26.10.24, as other programs ran.

The new element alone with standing enemies, healthbars alone, µs a frame [measured, offline]:

| Enemies | Idle, 20 December | Idle, final code | Visible, 20 December | Visible, final code |
|---:|---:|---:|---:|---:|
| 8 | 0.9 | 0.9 | 13.3 | 14.8 |
| 30 | 1.2 | 1.2 | 35.3 | 38.6 |
| 80 | 1.8 | 1.8 | 87.6 | 94.9 |
| 150 | 2.5 | 2.7 | 164.4 | 178.2 |

- An idle frame runs 2 VM instructions more than on 20 December, a frame with visible healthbars 7 to 8 % more. Most of that is the new order, the nearest enemy's healthbar on top.
- 150 visible healthbars cost no more each than 80 (1.19 µs both). No scene allocated a byte.

## Goals

| Goal | Result |
|---|---|
| At most 30, 100 and 250 µs with 8, 30 and 80 enemies, healthbars alone; stretch 15, 40 and 100 | **Met while idle**, stretch included: 7, 10 and 12 µs. **With every healthbar visible** 40 µs with 8 (missed), 92 with 30 and 218 with 80 (met), no stretch met [measured, 20 December]. Final build: waits for the final session |
| At least 75 % less than 26.10.24 with 80 enemies, better 85 % | **Met** by the build of 20 December: 99.8 % idle, 96 % visible. Even 300 µs would be 95 % less [inferred from measured]. Final build: waits for the final session |
| No allocation in steady frames with healthbars alone | **Met:** 0 KB a frame, the median of every run so far [measured]; 0 bytes in the final code [measured, offline] |
| No new garbage collection spikes, no memory growth with everything on | **Open.** The collector's time did not change with healthbars alone [measured]. Growth: see [Allocation and memory](#allocation-and-memory) |
| A feature that is off costs close to nothing | **Met** for texts, icons and **Outlined numbers** [measured on their builds]. For `Time (s)`, the warning, the fade and the text sizes and colors only [source; measured, offline] |
| Any slowdown above 5 % has a reason | Since 20 December the offline fights run 4 to 5 % more instructions with healthbars alone and 7 % more with the defaults. With the defaults about 3.5 points are **Warn before effects end**, 2 the new order of overlapping healthbars, the rest widths, sizes and colors; with healthbars alone about four fifths are the order [measured, offline]. The warning and the order are on for everyone by the maintainer's decision |

The targets come from a benchmark that another modder published on 2026-11-18: Healthbars 144, 577 and 1,765 µs with 8, 30 and 80 enemies, on another PC, in fights whose details are not known. The local scene gave 26.10.24 3.5 times as much with 80 enemies, so only the relative goal compares. No other healthbar mod was measured here, so this report does not rank mods.

## Method

**What is counted.** The Lua and engine-call time of Healthbars' own work on the CPU, per frame.

- *26.10.24 and #352:* the time of the game's world markers, boss HUD and attack reports with Healthbars on, less the same with it off.
- *The new element:* the time of its own update and draw. The boss health bars are timed by themselves. "On less off" stopped working in the Psykhanium, as the game's own healthbars now come back there when Healthbars is off.
- *Do the two ways agree?* Everything else that is timed took 108 µs with the new element on, and 109 to 125 µs in the runs with the old builds switched off [measured].

**Scene and conditions.**

| | |
|---|---|
| Where | The Psykhanium as host, its own enemies stopped |
| Enemies | Ragers that stand still and don't fight, in a grid ahead of a fixed camera |
| Screen | 2560×1440, HUD scale 100 % |
| Frame generation | Off, not written down for 2026-12-11, whose frames of about 7 ms fit that. With it on, the game ran half as many frames of its own, each with twice the work that comes every 0.1 s |
| Mods | DMF, Healthbars, LuaExec and at most two others |
| Lua | The game's LuaJIT 2.1 with its compiler off, as the game runs it |
| Runs | For the main results 8 blocks of 300 frames with Healthbars on and 8 off, in turn, 60 frames dropped after each switch. A result is the median of the blocks' medians. Some feature runs had fewer blocks |

The cost of outlined numbers, the warning and the fade was measured with frame generation on and other mods loaded.

**In the game: how to repeat it.** The harness in `tests/Healthbars/bench/` never ships with the mod. It runs through [LuaExec](https://www.nexusmods.com/warhammer40kdarktide/mods/1016), puts timers around the functions, spawns the enemies, changes the settings and restores them. Its README has the full steps under "Protocol: the acceptance scene" and the rules: never in a public mission, no mods reload while it is installed.

```sh
export DTCLI="<game>/mods/LuaExec/bin/dt-cli.exe"
tests/Healthbars/bench/hb-bench.sh '{ op = "spawn", count = 80, breed = "renegade_berzerker" }'
tests/Healthbars/bench/hb-bench.sh '{ op = "install" }'
tests/Healthbars/bench/hb-bench.sh '{ op = "start", repeats = 4 }'
tests/Healthbars/bench/hb-bench.sh '{ op = "results" }'
```

**Offline: how to repeat it.** The bench in `scripts/bench/healthbars/` (from [#360](https://github.com/danreeves/darktide-mods/pull/360)) runs the mod's files and the game's own HUD code in a seeded fight, with small Lua functions in place of the engine. It needs LuaJIT and a copy of the game's Lua source. It also records every draw call. For steps meant to change nothing on screen the recordings stayed identical, as far as its fights reach.

```sh
git worktree add ../healthbars-26.10.24 fa6f02c
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code Healthbars heavy bars 3600 time
luajit -joff scripts/bench/healthbars/bench.lua ../Darktide-Source-Code ../healthbars-26.10.24/Healthbars heavy bars 3600 time
```

`full` in place of `bars` runs the defaults, `count` in place of `time` counts the engine calls, `none` in place of the mod's folder gives the empty HUD. The runs with standing enemies and the instruction counts came from scripts outside the repository.

## Where 26.10.24 spent its time

With 80 idle enemies about 590 µs went into updating the world markers and 5,560 into drawing them, although nothing was visible [measured]. The causes [source, sections 3 and 5]:

1. **Invisible healthbars were drawn.** An enemy that had not been hit was only made transparent. Within 25 m and on screen it still cost about 178 engine calls a frame, 128 of them for the 16 empty texts of its icon slots.
2. **Every enemy had a world marker, all the time.** The game looked up its position, distance and place on screen in every frame, and Healthbars then worked out its healthbar, with 5 to 7 settings read through DMF and all 16 icon slots emptied each time.
3. **Effects were searched by name.** With the icons on, each enemy was asked every 0.1 s for up to 32 effects one by one, with new tables and a text to compare. Enemies that appeared together were all asked in the same frame.
4. **Texts made garbage.** Damage numbers, reports and labels built new color and option tables in every frame. Even with #352's savings the world markers' texts allocated 4.4 KB a frame with 80 enemies [measured].
5. **Every enemy left its widget behind.** The game's element kept it after the enemy was gone. After the first test session, on #352, 1,071 of its 1,188 widgets belonged to healthbars that no longer existed [measured].
6. **Hooks ran for everyone:** for each attack, each stagger and each frame of the boss HUD, also with the feature off. Every call through a DMF hook allocates.

Now an enemy with nothing to show costs a few reads now and then, a visible healthbar is drawn directly, effects are found in one pass over what the enemy carries, and only the boss HUD still has a hook that runs in every frame.

## What each change saved or cost

µs a frame. "Offline" is [measured, offline], everything else [measured] in the game unless labelled.

| Change | Build | Effect | Section |
|---|---|---|---|
| #352: no empty texts, no drawing of transparent healthbars, settings kept in memory | `3b5b42c` | 80 enemies: idle 6,129 to 1,928 (−69 %), visible 5,936 to 2,681 (−55 %) | 7.2, 7.4 |
| Crash fixes, correct kill numbers, hooks only where needed | `6b24bd6` to `c18e634` | No Lua time more than #352, about 90 engine calls a frame fewer (offline) | 7.8 |
| Effects read in one pass, enemies asked at different times | `90bf9c7`, `306816e` | One look at an enemy with 12 effects 23.8 to 5.2 (offline). 30 enemies with 12 effects each: slowest 1 % of the updates 971 to 536, the median frame 63 more | 7.11, 7.12 |
| Healthbars drawn by the new element | `761a85c`, `8ea556e` | 80 visible: 310, after a round of optimizations 232, where the world markers took about 2,950. Idle 11 | 7.10 |
| Boss health bars: icons written only when they change, icons on bars 3 to 6 | `017dbe2` | One boss 184 to 155, two 330 to 281, six 516 to 745, as four more bars show icons | 7.12, 7.14 |
| Icon widgets that show nothing taken off the boss bars | `a84dd64` | About 17 less for each, by a trial in the game before it was built; offline −9 to −11 with six bosses | 7.13, 7.14 |
| Boss names under the bars, the boss HUD moves out of the way | `62f7b5d` | One or two bosses about +2.4, six about +6 to +10 (offline) | 7.15 |
| Texts drawn by the new element | `b3a3e78` | 80 enemies with hits: 1,127, the world markers 4,270. A text about 4.9 instead of 9.6 [inferred from measured] | 7.16 |
| The texts' Lua halved | `d0bb171` | Offline a number 0.17-0.21 to 0.09-0.10. **No gain in the game:** 1,127 before, 1,155 after | 6, 7.17 |
| DoT and debuff icons drawn by the new element | `1d94c6a` | 80 enemies with six debuffs: 2,104 in all, the world markers 5,822 | 7.17 |
| A short way for enemies without effects | `5f6be4d` | 7 to 12 less expected, about 1 less measured (80 idle enemies, icons on) | 7.18, 7.19 |
| Their timers kept in one list | `b594cc1` | About 11 less: the icons now add 15 with about 80 idle enemies, 26 before | 7.20, 7.21 |
| World markers removed | `f902fb5` | No change for the new element: 218 visible, 12 idle | 7.22, 7.23 |
| Sanctification | `db47550` | 30 enemies that all have it: +85.5. Off: the same instructions as before (offline) | 7.24, 7.27 |
| `Time (s)` counts to the real end, for every DoT | `f463c54` | Not used: no cost (offline). Six debuffs: −39.5 with 80 enemies, −13.8 with 30, as fewer digits show. Seven DoTs: +87.2 and +37.2 | 7.25 to 7.27 |
| A client's times estimated from hits | `ba04a1b` | Host: nothing that stands out. Client in `Time (s)`: up to +11 on average, +49 in the slowest 1 % of the frames (offline) | 7.28 |
| Healthbar width, also per enemy | `d02e67e`, `4b293a3` | About one instruction more per enemy with texts [source]; not measured in the game | 6 |
| **Outlined numbers** | `2a888e5` | 180 numbers on 30 enemies: `Off` nothing, `Soft shadow` +79, `Full edge` +2,305. The shadow became larger later, with the same calls | 7.29 |
| **Warn before effects end** | `cc4e706` | 30 enemies with six debuffs: +10, with 120 icons pulsing at once +25 | 7.30 |
| The nearest healthbar on top | `7d05e3e` | About +1, +3 and +4 with 8, 30 and 80 visible (offline). In the game: waits for the final session | none |
| **Fade healthbars behind other enemies** | `cbe70b4` | Off: not measurable (offline). On: about +7 with a horde of 35, +2 with 11 elites, the update alone [inferred from measured] | 7.31 |
| Sizes, colors and a limit for the texts | `29445e6` | At most 0.007 more per text (offline); not measured in the game | 6 |
| Safety switch | `a1b3898` | 0.01 to 0.03 (offline) | none |

## Allocation and memory

- **The new element allocates nothing per frame:** a median of 0 KB in every run since 2026-12-11, also with texts, icons and `Time (s)` [measured]. The unit tests hold it to 0 bytes over 1,000 frames, as host and as client [measured, offline]. With healthbars alone the world markers of 26.10.24 showed 0 KB too; the gain is in the texts, the looks and the hooks.
- **Not every single frame is at 0.** With effects on the enemies, some frames show about +0.78 KB and others about −0.75, which cancel out [measured, `f463c54`]. The cause is not known.
- **What still allocates:** DMF's call around the boss HUD hook, 0.16 KB a frame, with or without a boss [measured, the cause inferred]. That is about 10 KB a second at 60 frames.
- **Garbage collection** took 0.5 ms a frame with Healthbars on and off, on 26.10.24, #352 and the build of 20 December; in the slowest 1 % of the frames 0.5 to 0.7 ms, on and off alike [measured, healthbars alone].
- **After an enemy is gone:** in 100 rounds of spawning and removing or killing 10 enemies, the game's element held no Healthbars widget, and after each removal no table of Healthbars held a removed enemy. Killed ones stayed for their DPS report and were gone by the next reading; after the last kills nothing was read [runtime, `f902fb5`]. An enemy whose icons are looked for has about 3.5 KB of data [measured, offline].
- **Memory left per spawned enemy** on the final build: waits for the final session. For 26.10.24: not measured.
- **Growth over a long fight or several missions:** not measured, on any build.

## Limits that were missed and accepted

Three cost limits were missed. The maintainer accepted each result, and these limits were not changed. The target for 8 visible healthbars, 40 instead of 30 µs, was missed as well; it stands under [Goals](#goals). For later runs of three other tests (R-17, R-20, R-21) the bounds were raised to about what had been accepted, plus the scatter between runs.

| What | Limit | Measured | Accepted | Why |
|---|---:|---:|---|---|
| Healthbars' own part of a damage number, above the engine's text call (test R-17b, `1d94c6a`) | 0.5 µs | about 1.0 to 1.1 [inferred from measured] | 2026-12-19 | Halving its Lua brought nothing measurable in the game; the engine's call for the same number takes about 2.3 |
| `Time (s)` with seven DoTs on each of 80 visible enemies, per look at an enemy (test R-27, `f463c54`) | 2.5 µs as host, 3.4 by a client's rules (three times the offline cost) | 10.8 as host, 27.6 by a client's rules | 2026-12-22 | As host about two thirds are more digits to draw, which no timer code can save. It is 87 µs of a 10.1 ms frame |
| `Time (s)` with seven DoTs on each of 30 visible enemies, per frame (test PF-07, `f463c54`) | 2 µs | 37.2 | 2026-12-22 | The same |

- The two `Time (s)` rows are a worst case, and not the default. A client's rules were forced on the host; the estimates added later show more characters, so a new run would read higher [expected].
- Two smaller marks were exceeded and accepted as well: 10 µs for the icons with 80 idle enemies (15 measured) and 0.5 µs of Lua for the number on an icon (0.56, later about 0.5).

## What the numbers do not show

- **A client's cost.** Health is read through the engine there, 0.17 to 0.24 µs a read [measured], and with `Time (s)` every attack report is read too. A measurement needs a private mission with a second player, as the harness stays out of public ones.
- **The final build as a whole**, until the final session. The feature costs come from different builds and can't simply be added.
- **A long fight, a dense horde, Havoc-like stress, several missions in a row.** The timed runs lasted less than a minute or a few minutes, and except for the fade's the enemies stood still. The one mission in the numbers, hosted with a solo-play mod, had 272 µs as the median of its busiest part, with 7.5 healthbars and 47.5 texts on screen [measured, `f902fb5`].
- **Small old scenes.** 26.10.24 and #352 ran in the game with 80 enemies and healthbars alone only, on an older game version and another day than the build of 20 December.
- **Single features:** Stagger's icon and the DPS report were never timed by themselves while on screen. UIThrottle was never timed beside Healthbars.
- **The graphics card's work**, and work outside the update and draw: the line-of-sight rays (mostly one or two a frame, at most 10), and what happens once when an enemy appears or dies.
- **Differences of a few µs.** The clock's resolution is about 1 µs, and nearly the same code varied by 10 % and more between sessions. Longer frames make everything dearer, as the data has left the CPU's caches by the next frame [inferred].
- **Game time from offline time.** The game took 1.5 to 4.5 times as long for the same Lua, and savings seen offline twice hardly showed in the game (the halved text Lua, the short way for idle enemies).

## What is left to optimize

| Where | What could be done | Worth it when |
|---|---|---|
| Texts, most of the cost with the defaults | Only fewer or shorter texts help, as the engine's call takes about 2.3 µs for two digits and 4.5 for ten letters. **Damage numbers per enemy** already limits them | Players report slow fights with many numbers |
| The nearest healthbar on top, about 7 % of a visible healthbar's Lua | Less work for the order; no way was worked out yet | The final session shows more than 250 µs with 80 visible healthbars |
| A client's attack reports | Look up each attacker's weapon once per frame: up to 5 to 11 µs less in the slowest frames of the largest scenes [measured, offline, prototype] | A client's cost matters once it is measured |
| Icons on idle enemies, 15 µs with 80 | Keep what each due look needs in one list, as the timers. Decided against on 2026-12-20 | Larger crowds than 80 are common |
| Boss HUD hook, 0.16 KB a frame | Update the icons without a DMF hook | Garbage collection shows in long missions |
| `Time (s)` | Two more shortcuts, about 2 to 4 µs of 2,334 [expected] | Not worth it |
| `Full edge` | Nothing known: it draws each number four more times, and the engine's own outline option draws nothing with the game's fonts [runtime] | Not needed while `Soft shadow` is enough |
