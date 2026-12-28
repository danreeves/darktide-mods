# Healthbars performance report

What Healthbars costs per frame, before and after the overhaul of December 2026, how that was measured, and what is still open.

- **The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-performance-report.md)** holds every session, table and cost model. Tests and commit messages cite sections such as "performance report 7.21": **these numbers mean the long version**, and so does every section number below. The headings here have no numbers.
- **Where the two differ, this one is right.** The long version's tables 7.2 to 7.7 still say "Pending" where later sections have the number, it still calls [#352](https://github.com/danreeves/darktide-mods/pull/352) "not yet run in the game", and 7.23's "every target and stretch met" is true only while no healthbar is visible.
- **The final build** was measured in the final session, on 2026-12-27 in the Psykhanium, as `d016d17`. The bounds were fixed before it. "Not measured" means never measured.
- **Three changes came after the session.** The final code is `8010269`, and the results here hold for it. The cost of the three changes was not measured in the game.
  - `38833b4` gives the texts above enemies more room, only below a HUD scale of 100 %. At 100 %, where all costs were measured, every recorded draw call is identical, and at any scale a frame costs no more, as the places are worked out only after a change of a setting or a scale [measured, offline; source].
  - `ede91ee` lets a healthbar fade only when its time is over, and `8010269` lets damage numbers run out while their enemy is out of view. With enemies in view a frame runs slightly fewer instructions than before; numbers out of view now cost a little (see [What each change saved or cost](#what-each-change-saved-or-cost)) [measured, offline].
- **Healthbars' own listener for stagger animations** came after the final code, and nothing below covers it. It ran in the Psykhanium and, as a client, in a mission, but its cost was not measured in either. With **Show Stagger** off, the default, nothing is hooked for it. With it on, each animation event of an enemy costs a client about 0.5 µs of Lua, about half of it for the hook itself [measured, offline]. How many such events a second a large fight has is not known.
- **The boss numbers** came after it, and nothing below covers them. In the Psykhanium as host, with three bosses and a tag on each, `Roman` cost nothing that shows: the boss bars' update took 1.0 µs a frame with it and with `Off`, and all markers of the HUD 173 µs with it and 178 with `Off`, which is scatter [measured, with about 70 other mods and frame generation on]. `Greek` was not measured in the game. Offline they cost something only while a boss is there: about 1.6 µs a frame for each tag on a numbered boss with `Greek`, whose two icons have styles of their own that the game scales too, less than 0.2 with `Roman`, and about 0.1 for the bar of a boss that is dying [measured, offline, with the game running beside it]. The digits, the default since 2026-12-28, have styles of their own like the Greek letters, so the same cost is expected [inferred]; it was not measured. No table and no string is made per frame [measured, offline]. With **Boss healthbar numbering** `Off` nothing is hooked for them.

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

Labels: [measured] in the running game; [measured, offline] outside it, Lua time only; [source] read in the code; [runtime] seen in the running game; [inferred] worked out from the others; [hypothesis] a likely reason that no measurement shows; [expected] not measured.

## Final results

- **80 idle enemies: 6,129 µs a frame with 26.10.24, 12 µs with the final build**, 99.8 % less. **80 visible healthbars: 5,936 µs, then 229 µs**, 96 % less [measured, percentages inferred]. The goal was at least 75 %.
- With 80 visible healthbars a frame took 13 to 15 ms with 26.10.24 and about 7 ms with it switched off [measured, six samples]. In the same scene the frames of the final build took 6.4 ms [measured].
- **Three bounds were missed, and the maintainer accepted that on 2026-12-27:** 8 visible healthbars took 41 µs instead of at most 30, a visible healthbar costs more with 150 enemies than with 80, and `Time (s)` with seven DoTs adds 111 µs with 30 enemies instead of at most 2 [measured]. See [Bounds that were missed](#bounds-that-were-missed).
- With 80 visible healthbars the final build took about 5 % more than the build of 2026-12-20: 229 instead of 218 µs [measured, two sessions]. That is within the scatter between sessions. The new order of overlapping healthbars alone added 8 µs in one session [measured]. Offline the features after 2026-12-20 are 7 to 8 % more instructions and 8 to 11 % more time [measured, offline].
- **With everything on at its default and six debuffs on each of 80 enemies** the final build took 2,621 µs a frame, less than half of what 26.10.24 took for its healthbars alone [measured, comparison inferred].
- **Everything measured in the game was measured as host.** The cost as a client, the usual case in missions, was never measured there.

| Build | Commit | Measured in the game |
|---|---|---|
| 26.10.24, the last release before the overhaul | `fa6f02c` | 2026-12-11, Darktide 1.14.2 |
| #352, the pull request this work builds on | `3b5b42c` | 2026-12-11, Darktide 1.14.2 |
| Build of 20 December, the new element with everything it replaces | `f902fb5` | 2026-12-20, Darktide 1.14.3 |
| Final build as measured: `29445e6` with a safety switch and shorter comments | `d016d17` | 2026-12-27, Darktide 1.14.3 |

### Healthbars alone, in the game

µs a frame, medians [measured]. The enemies are Ragers, an elite, 10 to 20 m ahead.

| Scene | Enemies | 26.10.24 | #352 | 20 December | Final build | Target (stretch) |
|---|---:|---:|---:|---:|---|---:|
| Idle | 8 | not measured | not measured | 7 | 7 | 30 (15) |
| Idle | 30 | not measured | not measured | 10 | 9 | 100 (40) |
| **Idle** | **80** | **6,129** | **1,928** | **12** | **12** | 250 (100) |
| Idle | 150 | not measured | not measured | not measured | 16.5 | none |
| Every healthbar visible | 8 | not measured | not measured | 40 | 41, **missed**, accepted | 30 (15) |
| Every healthbar visible | 30 | not measured | not measured | 92 | 97 | 100 (40) |
| **Every healthbar visible** | **80** | **5,936** | **2,681** | **218** | **229** | 250 (100) |
| Every healthbar visible | 150 | not measured | not measured | not measured | 556.5, **missed**, accepted | 3.0 per healthbar (2.86 as with 80, plus 5 %) |
| No enemies | 0 | not measured | not measured | not measured | 5 | none |

- **Slow frames** (P95 / P99, the slowest 5 % and 1 %, 80 enemies; for the old builds on less off) [measured]: idle 6,420 / 6,599 µs with 26.10.24, 2,109 / 2,169 with #352, 15 / 20.5 with the build of 20 December, 15 / 31.5 with the final one. Every healthbar visible: 6,246 / 6,443, then 2,916 / 3,076, then 275.5 / 340, then 337 / 391.5.
- **Between sessions** the new element took 11 to 16 µs with 80 idle enemies and no icons. With 80 visible healthbars it took, after its first optimizations, 207 to 235 µs in sessions with frames of about 7 ms, and 250 in one with 10.4 ms [measured]. In the final session the same scene gave 229, 227.5 and 235 µs over 17 minutes [measured].
- **150 enemies.** With 150 visible healthbars the mod took 556.5 µs a frame, 3.71 µs per healthbar against 2.86 with 80, so the bound (the cost with 80 and 5 %) is missed [measured].
  - The work per healthbar did not grow: offline it runs 1.6 % fewer instructions and 2 % fewer engine calls than with 80 [measured, offline], and in the game the fastest frames cost the same per healthbar in both scenes (2.24 and 2.23 µs) [measured].
  - The same work took longer in most frames. The likely reason is waiting for memory: with 150 enemies the game does more between two frames (9.1 ms a frame against 6.4, also while no healthbar shows), so more of the healthbars' data has to be fetched again [hypothesis].
  - With every feature on, an enemy cost about the same with 150 as with 80 (32.4 and 32.8 µs), but the update's part grew there as well, from 2.0 to 2.8 µs [measured].
- **The results lie at or just below the lower end of what was expected** before the session from the offline runs: 41, 97 and 229 µs, where 42 to 46, 97 to 106 and 230 to 250 were expected for 8, 30 and 80 visible healthbars [measured].
- **The safety switch** is in the numbers of the final build. The new element's update and draw each run in one protected call per frame: after an error the healthbars above enemies stay off until the next HUD instead of stopping the game [source; runtime, with an error caused on purpose]. The two calls take 0.005 µs a frame and allocate nothing [measured]; offline it was 0.01 to 0.03.

### With texts and icons, in the game

As host, every healthbar visible unless noted, µs a frame [measured]. The world markers are those of the same build in the same session, so they already have #352's savings; about 100 to 165 µs of the game's own work is in their numbers.

| What shows | 80 enemies | 30 | 8 | World markers (80 / 30 / 8) | Build |
|---|---:|---:|---:|---|---|
| Damage numbers and info labels, with hits | 1,127 | 443.5 | 149 | 4,270 / not measured / not measured | `b3a3e78` |
| The same | 1,097 | not measured | not measured | removed by then | final |
| Six debuffs on every enemy | 1,882.5 | 678 | 213.5 | 5,403 / 2,009 / 630 | `a7da46b` |
| Seven DoTs on every enemy, with Phosphor Burn's time on | 2,246.8 | 827.5 | not measured | removed by then | `f463c54` |
| Seven DoTs on every enemy, the mod's default displays | not measured | 779.5 | not measured | removed by then | final |
| Seven DoTs on every enemy, all in `Time (s)` | not measured | 890.5 | not measured | removed by then | final |
| Six debuffs and the label, shown by the debuffs alone | not measured | 895 | not measured | not measured | `1d94c6a` |
| **Every feature at its default at once**, with hits and six debuffs on every enemy | 2,621 | 988.5 | 301 | not measured, 26.10.24 neither | final |
| The same with Stagger, the fade and `Soft shadow` on | 2,883 | not measured | not measured | removed by then | final |

- **Everything at once** drew 480 icons with 400 numbers on them and 176 other texts with 80 enemies, in frames of 8.9 ms, and 900 icons with 750 numbers and 331 other texts with 150, where it took 4,853 µs in frames of 14.9 ms [measured]. That is 2.6 and 4.9 ms of Healthbars' own work: a worst case, as every enemy is in view, hurt and full of effects.
- **The cost is in the drawing.** A damage number takes about 3.2 to 3.4 µs, an info label about 7, an icon about 0.8, and the number on it about 2.5 plus 0.4 a character. Most of what a text costs is the engine's own call [inferred from measured]. In the final session a damage number took 3.19 µs, 0.89 of it Healthbars' own part if the engine's call still takes the 2.3 measured before [inferred from measured].

**Boss health bars,** 12 effects on each boss, µs a frame, the game's own part included [measured]:

| Bosses | 2026-12-13 (`017dbe2`), with Healthbars' icons | Without | Final build, with Healthbars' icons | Without |
|---:|---:|---:|---:|---:|
| 1 | 155 | 88 | 200 | 91 |
| 2 | 281 | 153 | 351 | 148 |
| 6 | 745 | 398 | 882.5 | 327 |

- **Six bosses without icons are cheaper now** because hidden icon widgets are no longer drawn [source]. A trial on 2026-12-13 showed about 100 µs less for that [measured]. Here 71 are left, so the rest took about 29 longer in this session [inferred from measured].
- **With the icons, six bosses cost more** partly because bars 3 to 6 now show all twelve icons instead of eight, roughly 64 to 100 µs of the 137.5 [hypothesis].
- **The rest, and most of the growth with one and two bosses, is not explained.** The fastest frames grew much less than the median ones (12, 16 and 28 µs against 45, 71 and 138), and without icons the bars' update also took 8 to 10 % longer than on 2026-12-13, but their draw did not [measured]. So the same work running slower in most frames is likelier than more work in the mod [hypothesis]. The frames as a whole were not longer: 6.2 to 6.4 ms against 6.5 to 7.0 [measured].

### The build of 26 December against the old builds, offline

A simulated fight outside the game, on 2026-12-26, all builds in turn on one PC, five runs of 3,600 frames each. The newest build in it is `29445e6`: the final code without the safety switch and without the three changes made after the final session. Medians in µs a frame, less the empty HUD's [measured, offline]. This is Lua time only, so compare the columns, not the numbers with those above.

| Fight (elites and specials / horde) | What shows | 26.10.24 | #352 | 26 December (`29445e6`) | Against 26.10.24 | Against #352 |
|---|---|---:|---:|---:|---:|---:|
| Light (8 / 40) | healthbars | 180 | 80 | 18 | −90 % | −77 % |
| | the defaults | 252 | 116 | 33 | −87 % | −72 % |
| Heavy (30 / 120) | healthbars | 724 | 284 | 42 | −94 % | −85 % |
| | the defaults | 1,048 | 449 | 87 | −92 % | −81 % |
| Extreme (80 / 200) | healthbars | 2,445 | 827 | 99 | −96 % | −88 % |
| | the defaults | 3,856 | 1,393 | 212 | −95 % | −85 % |

- **Slowest 1 % of the frames** with the defaults: heavy 3,775, 1,500 and 368 µs; extreme 12,781, 4,823 and 877, the empty HUD's 30 or so included.
- **Engine calls a frame:** heavy 2,679, 1,181 and 197 with healthbars alone, 3,077, 1,452 and 364 with the defaults; extreme 7,949, 3,711 and 889 with the defaults. The empty HUD makes 11 of them.
- **Spread:** the runs lie within 6 % of their median for the build of 26 December, 17 % for #352 and 28 % for 26.10.24, as other programs ran.

The new element alone with standing enemies, healthbars alone, µs a frame [measured, offline]:

| Enemies | Idle, 20 December | Idle, 26 December | Visible, 20 December | Visible, 26 December |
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
| At most 30, 100 and 250 µs with 8, 30 and 80 enemies, healthbars alone; stretch 15, 40 and 100 | **Met while idle**, stretch included: 7, 9 and 12 µs. **With every healthbar visible: missed with 8** (41 µs), accepted on 2026-12-27; met with 30 (97) and 80 (229), no stretch met [measured, final build] |
| Per visible healthbar at most 5 % more with 150 enemies than with 80 | **Missed, accepted** on 2026-12-27: 3.71 against 2.86 µs [measured, final build]. The work per healthbar did not grow [measured, offline] |
| At least 75 % less than 26.10.24 with 80 enemies, better 85 % | **Met:** 99.8 % idle, 96 % visible [inferred from measured, final build] |
| No allocation in steady frames with healthbars alone | **Met:** 0 KB a frame, the median of every run, the final build's included [measured]; 0 bytes in the final code [measured, offline] |
| No new garbage collection spikes, no memory growth with everything on | **Met for the usual and the slowest 1 % of the frames, open for single peaks and long runs.** With everything on the collector took 0.5 ms a frame as always and at most 0.8 in the slowest 1 %. The longest single frame had 3.4 ms with 80 enemies and 4.1 with 150. With Healthbars off it was 2.7 with 80; everything on was never compared with Healthbars off, and 150 enemies were not measured without it [measured, final build]. Growth: see [Allocation and memory](#allocation-and-memory) |
| A feature that is off costs close to nothing | **Met** for texts, icons and **Outlined numbers** [measured on their builds]. For `Time (s)`, the warning, the fade and the text sizes and colors only [source; measured, offline] |
| Any slowdown above 5 % has a reason | In the game 80 visible healthbars took 5 % more than on 20 December, within the scatter between sessions [measured]. Since then the offline fights run 4 to 5 % more instructions with healthbars alone and 7 % more with the defaults. With the defaults about 3.5 points are **Warn before effects end**, 2 the new order of overlapping healthbars, the rest widths, sizes and colors; with healthbars alone about four fifths are the order [measured, offline]. The warning and the order are on for everyone by the maintainer's decision |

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
| Frame generation | Off, in the final session too; not written down for 2026-12-11, whose frames of about 7 ms fit that. With it on, the game ran half as many frames of its own, each with twice the work that comes every 0.1 s |
| Mods | DMF, Healthbars, LuaExec and at most two others; in the final session none besides these three |
| Lua | The game's LuaJIT 2.1 with its compiler off, as the game runs it |
| Runs | For the main results 8 blocks of 300 frames with Healthbars on and 8 off, in turn, 60 frames dropped after each switch. A result is the median of the blocks' medians. Some feature runs had fewer blocks. In the final session only the main runs with 80 enemies had blocks with Healthbars off; the others had two blocks to warm up and eight that count, the boss bars one and six, and the 30 enemies that come and go three blocks of 1,100 frames |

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
| `Time (s)` counts to the real end, for every DoT | `f463c54` | Not used: no cost (offline). Six debuffs: −39.5 with 80 enemies, −13.8 with 30, as fewer digits show. Seven DoTs on 30 enemies: **+111.2** on the final build. The +37.2 of 2026-12-22 was too low, and so is the +87.2 with 80 [inferred], see [Bounds that were missed](#bounds-that-were-missed) | 7.25 to 7.27 |
| A client's times estimated from hits | `ba04a1b` | Host: nothing that stands out. Client in `Time (s)`: up to +11 on average, +49 in the slowest 1 % of the frames (offline) | 7.28 |
| Healthbar width, also per enemy | `d02e67e`, `4b293a3` | About one instruction more per enemy with texts [source]; not measured in the game | 6 |
| **Outlined numbers** | `2a888e5` | 180 numbers on 30 enemies: `Off` nothing, `Soft shadow` +79, `Full edge` +2,305. The shadow became larger later, with the same calls | 7.29 |
| **Warn before effects end** | `cc4e706` | 30 enemies with six debuffs: +10, with 120 icons pulsing at once +25 | 7.30 |
| The nearest healthbar on top | `7d05e3e` | About +1, +3 and +4 with 8, 30 and 80 visible (offline). In the game +8 with 80: 219.5 with the old order, 227.5 with the new | none |
| **Fade healthbars behind other enemies** | `cbe70b4` | Off: not measurable (offline). On: about +7 with a horde of 35, +2 with 11 elites, the update alone [inferred from measured] | 7.31 |
| Sizes, colors and a limit for the texts | `29445e6` | At most 0.007 more per text (offline). In the game all texts with 80 enemies took 1,097, not more than the 1,127 of `b3a3e78` | 6 |
| Safety switch | `a1b3898` | 0.005; 0.01 to 0.03 offline | none |
| A healthbar that fades only when its time is over; damage numbers that also run out while their enemy is out of view | `ede91ee`, `8010269` | In instructions a frame with 40 healthbars (offline): all in view −0.8 %, with about three numbers each −0.3 %. With all 40 out of view and three numbers each about 3,200 instructions more, a seventh of what 40 healthbars in view take. Engine calls as before | none |

## Allocation and memory

- **The new element allocates nothing per frame:** a median of 0 KB in every run since 2026-12-11, also with texts, icons and `Time (s)` [measured]. The unit tests hold it to 0 bytes over 1,000 frames, as host and as client [measured, offline]. With healthbars alone the world markers of 26.10.24 showed 0 KB too; the gain is in the texts, the looks and the hooks.
- **Not every single frame is at 0.** With effects on the enemies, some frames show about +0.78 KB and others about −0.75, which cancel out [measured, `f463c54`]. The cause is not known.
- **What still allocates:** DMF's call around the boss HUD hook, 0.16 KB a frame, with or without a boss [measured, the cause inferred]. That is about 10 KB a second at 60 frames.
- **Garbage collection** took 0.5 ms a frame with Healthbars on and off, on 26.10.24, #352, the build of 20 December and the final one; in the slowest 1 % of the frames 0.5 to 0.9 ms, on and off alike [measured, healthbars alone].
- **After an enemy is gone:** in 100 rounds of spawning and removing or killing 10 enemies, the game's element held no Healthbars widget, and after each removal no table of Healthbars held a removed enemy. Killed ones stayed for their DPS report and were gone by the next reading; after the last kills nothing was read [runtime, `f902fb5`]. An enemy whose icons are looked for has about 3.5 KB of data [measured, offline].
- **Memory left per enemy that came and went,** final build: 0.020 KB with Healthbars on and 0.017 with it off, so 0.004 KB from Healthbars, where 0.25 was allowed [measured, 640 enemies with it on, 480 with it off]. No table held an enemy that was gone, also not after twice ten that died of Bleed [runtime]; the fade was off. For 26.10.24: not measured.
- **Many at once:** 30 unhurt enemies that came and went 20 times, so without a healthbar on the screen, cost 17 µs a frame, 38 in the slowest 1 % and 122 at most; the slowest frame took 15.4 ms [measured, final build].
- **Growth over a long fight or several missions:** not measured, on any build. For the mission of 2026-12-27 there is only the reading before it, as the game crashed on the way back to the Mourningstar, with only its own code on the stack [runtime].

## Bounds that were missed

**In the final session,** on the final build. The bounds were fixed before it and not changed afterwards. The maintainer accepted all three results for the release on 2026-12-27.

| What | Bound | Measured |
|---|---:|---:|
| 8 visible healthbars | 30 µs | 41; it was 40 on 20 December |
| One visible healthbar with 150 enemies (test PF-05) | 3.0 µs (2.86, the cost with 80, plus 5 %) | 3.71 |
| `Time (s)` with seven DoTs on each of 30 visible enemies, per frame (test PF-07) | 2 µs | 111.2 |

- **`Time (s)`: the old value was wrong.** On 2026-12-22 the same test gave 37.2 µs, and the maintainer accepted that. In that comparison the side with the defaults already showed Phosphor Burn's time. The mod's default is and was `Icon only`. With every time on, both sessions drew the same 210 texts and took nearly the same, 865 µs then and 890.5 now; the defaults take 779.5 [measured]. So 111.2 µs is the right difference. Most of it is drawing: 30 more texts and 120 more characters. The update takes only 10.5 µs of it [measured].
- By a client's rules, forced on the host, the times cost 80.5 µs more than as host, as estimates show more characters [measured].

**Before it,** accepted by the maintainer. These bounds were not changed. For later runs of three other tests (R-17, R-20, R-21) the bounds were raised to about what had been accepted, plus the scatter between runs.

| What | Limit | Measured | Accepted | Why |
|---|---:|---:|---|---|
| Healthbars' own part of a damage number, above the engine's text call (test R-17b, `1d94c6a`) | 0.5 µs | about 1.0 to 1.1 [inferred from measured]; 0.89 on the final build | 2026-12-19 | Halving its Lua brought nothing measurable in the game; the engine's call for the same number takes about 2.3 |
| `Time (s)` with seven DoTs on each of 80 visible enemies, per look at an enemy (test R-27, `f463c54`) | 2.5 µs as host, 3.4 by a client's rules (three times the offline cost) | 10.8 as host, 27.6 by a client's rules; both too low, as they were compared in the same way [inferred] | 2026-12-22 | By the numbers of that day about two thirds of it, as host, are more digits to draw, which no timer code can save, and it was 87 µs of a 10.1 ms frame. The real difference is larger [inferred] |

- `Time (s)` for seven DoTs at once is a worst case, and not the default. R-27 was not measured again.
- Two smaller marks were exceeded and accepted as well: 10 µs for the icons with 80 idle enemies (15 measured) and 0.5 µs of Lua for the number on an icon (0.56, later about 0.5).

## What the numbers do not show

- **A client's cost.** Health is read through the engine there, 0.17 to 0.24 µs a read [measured], and with `Time (s)` every attack report is read too. A measurement needs a private mission with a second player, as the harness stays out of public ones. So the mission of 2026-12-27, a Havoc one as a client, gave no cost either.
- **Every feature by itself on the final build.** Many feature costs come from older builds and can't simply be added.
- **A long fight, a dense horde, Havoc-like stress, several missions in a row.** The timed runs lasted less than a minute or a few minutes, and except for the fade's the enemies stood still, the 150 of the final session too. The one mission in the numbers, hosted with a solo-play mod, had 272 µs as the median of its busiest part, with 7.5 healthbars and 47.5 texts on screen [measured, `f902fb5`].
- **Small old scenes.** 26.10.24 and #352 ran in the game with 80 enemies and healthbars alone only, on an older game version and another day than the build of 20 December and the final one.
- **Single features:** Stagger's icon and the DPS report were never timed by themselves while on screen. UIThrottle was never timed beside Healthbars.
- **The graphics card's work**, and work outside the update and draw: the line-of-sight rays (mostly one or two a frame, at most 10), and what happens once when an enemy appears or dies.
- **Differences of a few µs.** The clock's resolution is about 1 µs, and nearly the same code varied by 10 % and more between sessions. Longer frames make everything dearer, as the data has left the CPU's caches by the next frame [inferred].
- **Game time from offline time.** The game took 1.5 to 4.5 times as long for the same Lua, and savings seen offline twice hardly showed in the game (the halved text Lua, the short way for idle enemies).

## What is left to optimize

| Where | What could be done | Worth it when |
|---|---|---|
| Texts, most of the cost with the defaults | Only fewer or shorter texts help, as the engine's call takes about 2.3 µs for two digits and 4.5 for ten letters. **Damage numbers per enemy** already limits them | Players report slow fights with many numbers |
| The nearest healthbar on top, about 7 % of a visible healthbar's Lua | Less work for the order; no way was worked out yet | Not needed now: the final build takes 229 µs with 80 visible healthbars, under the 250 |
| 150 visible healthbars, 3.71 µs each | Nothing for now: the mod does no more work per healthbar than with 80 | Crowds of that size with healthbars are common |
| A client's attack reports | Look up each attacker's weapon once per frame: up to 5 to 11 µs less in the slowest frames of the largest scenes [measured, offline, prototype] | A client's cost matters once it is measured |
| Icons on idle enemies, 15 µs with 80 | Keep what each due look needs in one list, as the timers. Decided against on 2026-12-20 | Larger crowds than 80 are common |
| Boss HUD hook, 0.16 KB a frame | Update the icons without a DMF hook | Garbage collection shows in long missions |
| `Time (s)` | Two more shortcuts, about 2 to 4 µs of 2,334 [expected] | Not worth it |
| `Full edge` | Nothing known: it draws each number four more times, and the engine's own outline option draws nothing with the game's fonts [runtime] | Not needed while `Soft shadow` is enough |
