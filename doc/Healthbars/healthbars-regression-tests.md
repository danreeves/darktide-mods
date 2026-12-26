# Healthbars: regression tests

What was tested on the overhauled Healthbars, how, with which result, and what never ran. State: 2026-12-26, before the final session.

This is the short version. The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-regression-tests.md) has the full steps and every run with its numbers. **Row IDs are the same in both.** Tests, code comments and commit messages cite sections such as "performance report 7.21" or "compatibility report 8.9", and names such as "checkpoint A", "D2", "R4" or "Path R": these always mean the long versions. Where a status differs, this one counts.

Other documents: [README](README.md) for players, [performance report](healthbars-performance-report.md), [compatibility report](healthbars-compatibility-report.md), [modernization plan](healthbars-modernization-plan.md).

**In short:** of 218 rows 66 passed, 42 passed in part, 2 failed and were accepted, 47 wait for a last session in the Psykhanium, 9 for a mission, and 6 need a second player. 25 were never run and are not planned, 4 no longer apply, and 17 are merged into others. The unit tests all pass. **In the game no row has passed on the final code yet:** every result comes from an earlier build of this work or covers only part of a row. No session after 2026-12-20 logged a Healthbars error [runtime].

- [How to use it](#how-to-use-it)
- [Test conditions](#test-conditions)
- [The sessions that ran](#the-sessions-that-ran)
- [Counts](#counts)
- [Never run](#never-run)
- [What is still to come](#what-is-still-to-come)
- The rows: [LC](#lc-loading-hud-missions-reloads), [MP](#mp-playing-with-others), [FT](#ft-features), [ST](#st-status-icons), [ISS](#iss-the-seven-github-issues), [PF](#pf-cost), [MEM](#mem-memory-and-packages), [CMP](#cmp-other-mods-old-settings), [R](#r-the-new-drawing-of-the-healthbars), [UT](#ut-unit-tests-offline)
- [The session with a second player](#the-session-with-a-second-player)

## How to use it

One table row is one check: what is done, when it is right, how it stands, on which build that was seen, and the evidence in a few words. To run a row again, take its exact steps from the long version.

| Status | Meaning |
|---|---|
| Passed | Every step ran and was right, on the build in the row |
| Passed in part | What ran was right, or the whole row passed before its code changed again. The evidence names what is missing. No run is planned for it alone |
| Failed (accepted) | It missed a bound that was set before the run, and the maintainer accepted that |
| Waits for the final session | A step is planned in the last session in the Psykhanium. The evidence says what ran before |
| Waits for the mission | A step is planned in one ordinary mission as a client |
| Needs a second player | Can only run in a private mission with two people. No date |
| Not run | Never ran as written, and no run is planned. The evidence gives the reason, or what is known from elsewhere |
| Not applicable | What it checks no longer exists or can't matter |
| Merged into (ID) | The same check as that row, whose status counts for both |

**Older builds.** A result belongs to the build in its row. "older" in the column Build means that the code changed after it. Such a row still says Passed where the maintainer let the result stand because the later changes were compared offline.

**Labels:** [runtime] seen in the running game, [measured] a number from the game, from a screenshot or from a recording, [measured, offline] a number from a test outside the game, [source] read in the code, [inferred] follows from the others, [expected] not checked. Words after a label say where it comes from: a recording, screenshots, or "client's rules" (see below). "Not counted" marks what was seen in public missions before the maintainer decided that a mission may count.

**After a run:** put status, build and evidence into the row. A Healthbars error or warning in the game's log fails the row that caused it. IDs are never renamed or reused.

## Test conditions

| | |
|---|---|
| Game | Darktide 1.14.3 (Steam build 27321032) from 2026-12-15 on, 1.14.2 (27237733) before. 1.14.3 changed six of the game's script files, none that the builds tested on 1.14.2 use [source] |
| Final code | `d016d17`: `29445e6` with the safety switch (`a1b3898`) and shorter comments. Later commits change documents only |
| Compared with | Healthbars 26.10.24 (`fa6f02c`) and pull request #352 (`3b5b42c`) |
| Place | The Psykhanium, unless a row says otherwise. There your own game is the **host**: it runs the enemies and knows every value |
| As a **client** | On Fatshark's servers, private missions included. Your game knows only what the server sends |
| By a client's rules | The [test tool](../../tests/Healthbars/bench/README.md) makes a host work out its times as a client does. It checks the arithmetic, not a real connection |
| Missions as host | With a solo-play mod, on 2026-12-16 and 2026-12-20. They say nothing about a client |
| Enemies | Put there by the test tool: they stand still and can't die, unless a row needs a fight. Mostly Scab Ragers ("Ragers") and Crushers |
| Mods | DMF, Healthbars and LuaExec (through which the test tool runs in the game), and up to 2026-12-22 mostly one or two others. Later sessions had more mods loaded, also while the outlines, the warning and the fade were measured |
| Screen | 2560x1440 at HUD scale 100 %; boss bars mostly 1920x1080. HUD scale 50 and 75 % only where a row says so. Always 16:9 |
| Frame generation | Off for the cost of healthbars, texts, icons and times; on for the outlines, the warning and the fade |
| Settings | Set by the test tool and put back; the saved settings were compared before and after |
| Mod reloads | Only with DMF, Healthbars and LuaExec, in the Psykhanium or the Mourningstar. Exceptions are in the long version |
| Unit tests | `luajit tests/Healthbars/run.lua` and `luajit tests/Healthbars/check_globals.lua`, with a copy of the game's Lua code ([how](../../tests/Healthbars/README.md)) |

**Public missions.** Until 2026-12-26 they never counted, as nothing can be set up in them and the server's values are unknown. For the coming one the maintainer decided that it counts for rows that need none of the server's values. The earlier ones still change no status. One exception: FT-26 asks for a mission of any kind, so its mission step counts.

## The sessions that ran

All in December 2026. "Right" means as the rows expected.

| Date | Build | What | Result |
|---|---|---|---|
| 11 | 26.10.24, #352 | First measurements, boss bars, #252 | 6,129 and 1,928 µs a frame with 80 idle enemies. One reload crashed 26.10.24 as reported. An own HUD element was chosen for the healthbars |
| 11 to 12 | `761a85c`, `8ea556e` | That element for the first time | 310 µs with 80 visible healthbars, over the bound of 250; 232 after changes |
| 12 | `306816e` | Status icons as host; many effects; 2 reloads | Values, colors and stacks right |
| 13 | `017dbe2` | Boss bars with up to 7 bosses; 6 reloads | Every bar showed its own boss's icons |
| 14 | `de1d18d`, `8957019` | Boss bars with 14 icons | Right; that layout was replaced the next day |
| 15 to 16 | `62f7b5d`, `c1e3b2b`, `ce0e349` | Today's boss bars, the compass, spectating, four other mods that touch the boss bars | Right. Two faults found and fixed: a jump after a rescue, and too small a gap between a boss's name and its first mark |
| 17 | `b3a3e78` | Damage numbers, DPS report, label: cost, memory | 1,127 µs with 80 enemies and 176 texts; no memory per frame |
| 19 | `1d94c6a`, `71965fb`, `a7da46b` | Status icons in the new element: look and cost | Same look, a third of the old cost per icon. One bound missed (R-17b), two raised after a miss (R-20, R-21) |
| 20 | `f902fb5`, `720294c` | The new element as the only one: 13 reloads, HUD rebuilds, deaths, missions as host | 218 µs with 80 visible healthbars, 12 idle. One fault found: an error when another mod rebuilds the HUD, fixed and checked the same day |
| 21 | `b1048ed` | Sanctification; 15 effects on three bosses | Right; two-digit numbers broke at text size 24, fixed in `9f08d2a` |
| 21 and 22 | `fd96d37`, `f463c54` | `Time (s)` as host and by a client's rules; cost | Every time within its bounds. Three cost checks missed theirs (R-27 twice, PF-07) |
| 22 to 23 | `ba04a1b` | Which hits renew an effect, with four classes' own weapons, by a client's rules | 388 of 390 renewals had their hit. 9 of 18 planned scenes ran |
| 23 | `ba04a1b`, `8fa8973`, `397adb9` | Ten public missions as a client by the game's logs. Four were looked at, three of them recorded | Times counted down right, but Sanctification read one second too high at first; fixed in `397adb9`, right in the fourth. Not counted |
| 24 | `4b293a3` | Healthbar widths; the options page | Right; the page in English only |
| 24 | `c4bb1ca`, `2a888e5` | **Outlined numbers**: drafts, then as built | Right; `Soft shadow` was too weak, made larger and seen the next day |
| 25 | `cc4e706` | **Warn before effects end** | Right; about 0.01 ms a frame |
| 25 | `7d05e3e` | The nearest healthbar on top; a test version of the fade | The maintainer found the order right and had the fade built |
| 26 | `cbe70b4` | **Fade healthbars behind other enemies** | The maintainer: "All looked right". No tag is on record, nor whether their hits landed on covered enemies |
| 26 | `29445e6` | Size, color, animation and limit of the texts (18b) | The maintainer: "All looked right". That counts only for what showed up, see below |
| up to 25 | `c4bb1ca`, `dd04c7b`, `7d05e3e` | Ten more public missions, known only from the game's logs | No script error and no Healthbars error. Nobody noted how they looked. The builds are [inferred]. Not counted |

**What the 18b session did not show.** Critical numbers were seen only at 150 % and in orange. No enemy died in the scenes with 50 % and with other colors, so the DPS report was not seen there. Not looked at: a picture from before beside one at the defaults; the other texts at 150 %; opacity 0 for critical hits, DPS report and label; a change, a slider or a reset with enemies in view; HUD scale 50 %; 1080p; tooltips and a second language; a mission; the cost in the game.

**Unit tests** [measured, offline]: on 2026-12-26 all 849 passed on the final code, with the game's code of 1.14.3.

## Counts

Counted by script from the tables below.

| Kind | Rows | Passed | Passed in part | Failed (accepted) | Waits for the final session | Waits for the mission | Needs a second player | Not run | Not applicable | Merged |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| LC: Loading, HUD, missions, reloads | 14 | 7 | 3 | 0 | 3 | 0 | 1 | 0 | 0 | 0 |
| MP: Playing with others | 8 | 0 | 0 | 0 | 0 | 3 | 2 | 2 | 0 | 1 |
| FT: Features | 28 | 3 | 6 | 0 | 13 | 1 | 0 | 3 | 1 | 1 |
| ST: Status icons | 44 | 7 | 12 | 0 | 12 | 1 | 0 | 11 | 1 | 0 |
| ISS: The seven GitHub issues | 22 | 6 | 1 | 0 | 8 | 1 | 1 | 1 | 1 | 3 |
| PF: Cost | 18 | 4 | 3 | 0 | 6 | 0 | 1 | 2 | 0 | 2 |
| MEM: Memory and packages | 6 | 1 | 1 | 0 | 2 | 1 | 0 | 0 | 0 | 1 |
| CMP: Other mods, old settings | 14 | 0 | 4 | 0 | 1 | 1 | 0 | 5 | 0 | 3 |
| R: The new drawing of the healthbars | 30 | 6 | 10 | 2 | 2 | 1 | 1 | 1 | 1 | 6 |
| UT: Unit tests (offline) | 34 | 32 | 2 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| **All** | **218** | **66** | **42** | **2** | **47** | **9** | **6** | **25** | **4** | **17** |

**The 66 that passed:**
- 32 are unit tests, on the final code.
- 30 ran in the game, all on older builds: 12 on `f902fb5`, 6 on `017dbe2`, 5 on `306816e`, 2 on `7d05e3e`, and one each on `b3a3e78`, `1d94c6a`, `f463c54`, `a7da46b`, `fd96d37`.
- 2 compare recordings of draw calls offline (ISS-160-1, ISS-191-1), 1 shows the old crash on 26.10.24 (ISS-252-1), and 1 was a reading (ISS-157-3).
- The oldest 11 are from before the new element and today's layout of the boss bars: FT-11, FT-15, ST-STG-H, ST-DMT-H, ST-RDT-H, ST-NXH-H, ST-MDT-H, ST-WMF-H, ST-REG-H, PF-17, MEM-06.

**The 62 that wait** (final session, mission, second player): for 41 something ran before and was right. These 21 never had a run that counts, though parts of some were seen in other rows: MP-02, MP-03, MP-04, MP-05, MP-08, FT-01, FT-02, FT-03, FT-04, ST-STG-C, PF-01, PF-05, PF-08, PF-11, PF-13, PF-16, MEM-01, MEM-05, CMP-02, CMP-04, R-04.

**Three cost bounds were missed and accepted by the maintainer.** None was measured again since.

| Row | What | Bound | Measured | Accepted |
|---|---|---:|---:|---|
| R-17b | A damage number's own part, above the engine's text call, `1d94c6a` | 0.5 µs | 1.0 to 1.1 µs [inferred from measured] | 2026-12-19 |
| R-27 | `Time (s)` with seven DoTs on 80 enemies, per look at an enemy, `f463c54` | 2.5 µs as host, 3.4 by a client's rules | 10.8 and 27.6 µs [measured] | 2026-12-22 |
| PF-07, one part | The same on 30 enemies, per frame, `f463c54` | 2 µs | 37.2 µs [measured] | 2026-12-22 |

Three more rows have a bound that was raised after a first miss, also by the maintainer's decision: R-17 and R-21 (work per text) and R-20 (icons on idle enemies). The rows name both values.

**Changed against the long version:** 9 rows from Not run to Passed (ISS-157-3, UT-06, UT-07, UT-08, UT-10, UT-14, UT-23, UT-25, UT-29: they pass offline or were a reading), R-27 from Not run to Failed (accepted), FT-22 and ISS-252-7 to Not applicable, and 17 rows merged.

## Never run

Nothing in this work shows how Healthbars does here:

- **With a second player:** both players' effects on one enemy, joining a mission in progress, a rescue as a client, the cost on a client, and the shown times beside the server's own.
- **In large fights:** more than 35 enemies that attack, 150 or more at all, a Havoc-like fight. Never measured on any build: every feature on at once.
- **Over a long time:** memory over a whole mission or several.
- **On other screens:** anything but 16:9, a zooming scope, upscaling below 100 %.
- **In the game with** Alf's DMF Extensions, Animation Events, BossHealthFix, HUDTweaker, Literal Blight Marks 1.1.2 with several bosses, and UIThrottle with many healthbars.
- **Only active in Psykhanium** in a mission, two bosses at once as a client, and a first start on settings saved by 26.10.24 as a test of its own.
- **In another language:** the game with Healthbars ran in English, once in Japanese for the boss names.

On a client these were never on: damage numbers, DPS report, label, the fade and the text settings. They wait for the mission.

The rows that say Not run: MP-06, MP-07, FT-05, FT-09, FT-17, ST-CCB-C, ST-TOX-C, ST-SAN-C, ST-DMT-C, ST-ENF-C, ST-RDT-C, ST-IOP-C, ST-NXH-C, ST-MDT-C, ST-ELC-C, ST-WMF-C, ISS-252-6, PF-09, PF-15, CMP-01, CMP-03, CMP-08, CMP-10, CMP-11, R-11.

## What is still to come

**The final session**, about 50 minutes in the Psykhanium as host, on the final code:

| Part | Rows |
|---|---|
| Cost and memory | PF-01, PF-05, PF-07, PF-08, PF-11, PF-13, R-17, R-19, MEM-02 |
| Mod reloads | ISS-252-2, ISS-252-4 |
| HUD rebuilt, Healthbars off and on | LC-06, LC-10, MEM-05 |
| Boss bars | FT-12, FT-13, FT-14, FT-21, FT-23, FT-24 |
| Looks | FT-01, FT-02, FT-03, FT-04, FT-08, FT-28, ISS-158-1, ISS-158-2, ISS-191-2, ISS-192-2, ISS-192-4 |
| Options page | FT-27, CMP-04 |
| Times as host | ISS-157-1, ST-BLD-H, ST-CCB-H, ST-BRN-H, ST-PHB-H, ST-WPF-H, ST-TOX-H, ST-SAN-H, ST-BRT-H, ST-HSB-H, ST-SKC-H, ST-THS-H, ST-EMP-H |
| The end | LC-14 |

It is also to measure PF-02, PF-03, PF-04, R-03 and R-20 again. PF-08 and PF-13 get only a short stand-in, so as written they stay open. CMP-04 takes one more start of the game with that mod.

**The safety switch** is new and has no row: after an error in the drawing the healthbars above enemies are off until the next HUD, and the log says why. Its tests are in `test_element.lua`; about 9,400 runs with an error planted at each executed line of a fight found nothing left over in the next HUD [measured, offline]. In the game: waits for the final session.

**The mission**, an ordinary one as a client, recorded, without the test tool, with damage numbers, DPS report, label, the fade, the warning and **Show Stagger** on and Animation Events installed: MP-02, MP-03, MP-05, FT-06, ST-STG-C, ISS-160-2, MEM-01, CMP-02, R-18. It is also the second half of ISS-192-4.

**A second player:** LC-04, MP-04, MP-08, ISS-157-2, PF-16, R-04. The steps are at the [end](#the-session-with-a-second-player).

## The rows

Ragers are Scab Ragers. "Look" means one reading of an enemy's effects, ten times a second. "The bounds" of a time are about one second, as whole seconds are shown; the exact ones are in ISS-157-1 of the long version. Dates and builds: see [the sessions](#the-sessions-that-ran).

### LC: loading, HUD, missions, reloads

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| LC-01 | 8 Ragers (on by default) and 8 Poxwalkers (off) spawned and hit once | One healthbar per Rager from its first damage, none for the Poxwalkers | Passed | older: `f902fb5` 2026-12-20 | As expected [runtime] |
| LC-02 | A Rager killed by a heavy hit, with 0 and with 2 s of display after the kill | The last number is the health it had left; the total never passes its maximum; DPS report for 3 s | Passed | older: `f902fb5` 2026-12-20 | 2,500 of 2,500 damage; report 3.0 s; healthbar gone in the death frame or after 2.0 s [runtime, measured] |
| LC-03 | 8 Ragers with healthbars and DoTs despawned at once | Every healthbar gone in the same frame, nothing kept | Passed | older: `f902fb5` 2026-12-20 | As expected [runtime] |
| LC-04 | Private mission as a client: die, watch while enemies come and die, get rescued | One healthbar per living enemy at once, no false kill numbers | Needs a second player | older: `f902fb5` 2026-12-20 | As host two deaths, one with Healthbars on throughout: right [runtime]. Never as a client |
| LC-05 | A Crusher dies with effects on it; during its death animation the HUD is rebuilt and **Show health bar** switched | No healthbar for the dying enemy, its icons go with it, no error | Passed | older: `f902fb5` 2026-12-20 | As expected [runtime] |
| LC-06 | The HUD destroyed and built again three times with 8 Ragers, and with 6 bosses | One healthbar per enemy with its damage kept, all boss icons back, nothing left of the old HUD | Waits for the final session | older: `62f7b5d` 2026-12-16, `f902fb5` 2026-12-20, `720294c` 2026-12-20 | Right with 6 bosses, with 8 Ragers, and with the way another mod rebuilds the HUD [runtime]. Not since the fade and the text settings |
| LC-07 | Private mission as a client: finish one, leave one through the menu | No error at the start, the end or on leaving; no work once the HUD is gone | Passed in part | older: `f902fb5` 2026-12-20 | As host one mission left midway: right [runtime]. Finished missions were public ones, with no error in the logs |
| LC-08 | Mourningstar for 5 minutes, mod options opened | No healthbars, no work per frame, no error | Passed | older: `f902fb5` 2026-12-20 | 400 s, as expected [runtime] |
| LC-09 | Full debug display on; Mourningstar, Psykhanium, Mourningstar, mission | Debug display in the Psykhanium only | Passed in part | older: `f902fb5` 2026-12-20 | Right in the Psykhanium and the Mourningstar [runtime]. The mission is not on record; tests cover the switch |
| LC-10 | Healthbars off for 10 s and on again, with 8 healthbars and 2 boss bars up | Off: nothing of it left, hooks off, no package let go. On: one healthbar per enemy | Waits for the final session | older: `f902fb5` 2026-12-20 | What is on screen was right [runtime]. Hooks and packages were not read while it was off |
| LC-11 | DMF, Healthbars and LuaExec only: 3 mod reloads in the Mourningstar, 10 in the Psykhanium with 8 Ragers | No crash; one healthbar per enemy and its icons after each | Passed | older: `f902fb5` 2026-12-20 | 13 of 13 reloads right [runtime]. Not repeated since; Healthbars holds two more packages now |
| LC-12 | Settings changed in a fight, then a reset | Each change shows within 0.1 s on enemies that are there; the reset gives the defaults | Passed | older: `f902fb5` 2026-12-20 | Six changes on 8 Ragers, each at the next frame or within 95 ms; reset right [runtime, measured] |
| LC-13 | Die with a boss bar up, watch another player for 60 s, Healthbars off and on, get rescued | No healthbars above enemies meanwhile; the boss bar keeps its icons, below the banner | Passed in part | older: `62f7b5d` 2026-12-16, `c1e3b2b` 2026-12-16, `f902fb5` 2026-12-20 | Right as host with one boss bar [runtime]. Not run: three bosses, a client |
| LC-14 | Quit through the menu in the Psykhanium with healthbars up | A clean end in the log | Waits for the final session | older: `f902fb5` 2026-12-20 | Clean from the Mourningstar [runtime]. Not from the Psykhanium |

### MP: playing with others

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| MP-01 | Psykhanium as host, everything on, four kinds of enemies, every effect | Everything as the README says | Merged into FT-08 | older: `b1048ed` 2026-12-21; `29445e6` 2026-12-26 | All effects and all texts were right, but not at once [runtime] |
| MP-02 | A mission as a client with everything on, played through | Healthbars on every enemy that is on; health, shields and stacks right; no error | Waits for the mission | none | About twenty public missions without a Healthbars error in the logs, none of them on `cbe70b4` or later [runtime, not counted] |
| MP-03 | As a client: others damage enemies while the tester watches, then a horde | Healthbars and numbers follow everybody's damage; colors only for hits the game reports | Waits for the mission | none | In recordings the healthbars follow others' hits [not counted]. Damage numbers were always off |
| MP-04 | Two players put Bleed, Burn, Brittleness and Skullcrusher on one Crusher | One icon per effect with the stacks of both | Needs a second player | none | Never run. The game keeps one stack count per effect, whoever adds to it [source] |
| MP-05 | As a client: others kill damaged elites, one dies of a DoT | The last number is at most the health last seen; report and healthbar end as set | Waits for the mission | none | No error in the logs [not counted]. Last number and DPS report were always off |
| MP-06 | As a client: bodies removed after a horde, enemies the server takes away | Healthbars go, nothing is kept, no error | Not run | none | No error in about twenty public missions [not counted]; tests remove enemies in every order [measured, offline] |
| MP-07 | As a client: two bosses at once, one dies | Each boss bar shows its own boss's icons | Not run | none | No mission brings two bosses on request. As host up to six were right (FT-15) |
| MP-08 | The tester joins a mission in progress, with effects on enemies and a boss bar up | Healthbars start at the present damage; times show `?` until a stack or hit comes | Needs a second player | none | Only tested offline |

### FT: features

"Marks" are the Grudge Marks below a boss's name.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| FT-01 | Only healthbars on; 8 Ragers with Bleed | Healthbars only; no effect is read, no memory allocated per frame | Waits for the final session | none | Never looked at alone. The cost runs used these settings without a fault (R-03) |
| FT-02 | Only debuffs on; effects without damage | Debuff icons only, at once; Bleed is not read | Waits for the final session | none | Never alone. 80 Ragers showed their healthbar through debuffs only (R-23) |
| FT-03 | Only DoTs on | DoT icons only, in the first row | Waits for the final session | none | Never alone. Six DoTs were right in R-22 |
| FT-04 | Only damage numbers on; normal, critical and weakspot hits | White, orange, yellow | Waits for the final session | none | Never alone. All three colors were right in R-16 |
| FT-05 | DPS report at 3 s; look away while Bleed ticks, look back, kill; then off for that enemy | Shown for 3 s, counted from first damage to death also out of view; none when off | Not run | none | Not as one run. The 3 s and the start of the clock were right in LC-02; the rest is in the tests |
| FT-06 | Label with the armour type: head and body hits, in the Psykhanium and in a mission | Host: the part that was hit. Client: the body's armour when the part is not known | Waits for the mission | older: `1d94c6a` 2026-12-19 | Host right (R-16) [measured, recording]. Client only offline |
| FT-07 | Label with the enemy's name, also through a debuff alone | The name in the game's language, never an internal id | Passed in part | older: `b3a3e78` 2026-12-17, `f902fb5` 2026-12-20 | Three names right [runtime]. Through a debuff alone: not looked at |
| FT-08 | Every effect on one Crusher, text sizes 10 to 24 | Two rows of eight, debuffs first; no overlap; every number on one line | Waits for the final session | older: `b1048ed` 2026-12-21, `2a888e5` 2026-12-24 | 15 effects in the right order; one line at 16, 21 and 24 [runtime, screenshots]. The drawing got a new order and new sizes since |
| FT-09 | Global switches and an enemy's own ones changed with enemies in view | An enemy shows what is on in both; at once; what is off is not read | Not run | none | Not as one run. Switches worked in LC-12, FT-19 and ISS-191-3; the combinations are in the tests |
| FT-10 | Shields of Vanguards worn down in steps; a Bulwark | A thin white line follows the shield; a blocked hit shows the healthbar; no line on the Bulwark | Passed | older: `f902fb5` 2026-12-20 | Right at every step [runtime, measured] |
| FT-11 | A boss that is off in the settings; then the setting for boss bars off, with 6 bosses | First icons on the boss bar only; then none on any bar | Passed | older: `017dbe2` 2026-12-13 | As expected [runtime], before the present layout |
| FT-12 | One boss with DoTs and debuffs; then a captain; also with an objective's bar | Two rows above the bar, DoTs on top, clear of the name, the marks and the Toughness bar | Waits for the final session | older: `017dbe2` 2026-12-13, `62f7b5d` 2026-12-15, `cc4e706` 2026-12-25 | Right on a Plague Ogryn; the captain in this layout only on `62f7b5d` (FT-24) [runtime, screenshots] |
| FT-13 | Two bosses with different effects | Each bar shows its own boss's icons in two rows | Waits for the final session | older: `ce0e349` 2026-12-16, `b1048ed` 2026-12-21 | Right with marks (FT-24), and with 15 effects each [runtime]. Not since the numbers' edges and the warning |
| FT-14 | Three bosses, 1 to 3 marks on the right top bar | The third bar shows all its icons below the marks | Waits for the final session | older: `62f7b5d` 2026-12-15 to 16, `b1048ed` 2026-12-21 | Right with marks (FT-23), and with 15 effects without marks [runtime]. With marks the bar sits 7 lower since |
| FT-15 | 6 bosses and a 7th that waits; they die one by one, one is pushed out by another | Every bar shows its own boss's icons all the time | Passed | older: `017dbe2` 2026-12-13 | 996 changes logged, every bar right [runtime, measured], before the present layout |
| FT-16 | 0, 2 and 10 s of display after a kill; DPS report at 3 and 0 s and off | The longer of the two times counts; all ends with the body | Passed in part | older: `f902fb5` 2026-12-20, `4b293a3` 2026-12-24, `cc4e706` 2026-12-25; `29445e6` 2026-12-26 | 0, 2, 3, 4 and 10 s right [runtime]. Report at 0 s and the end with the body: only in the tests |
| FT-17 | **Show DOT numbers only** on, above enemies and on a boss bar | DoT icons gone, numbers in the DoT's color; `Icon only` keeps its icon | Not run | none | Not as one run. Right above enemies in R-22, and in FT-19 also on a boss bar |
| FT-18 | Each **Psykhanium Healthbar Behavior**; then **Only active in Psykhanium** and a mission | Never two healthbars on one enemy; in the mission nothing | Passed in part | older: `f902fb5` 2026-12-20, `b1048ed` 2026-12-21 | The three modes right [runtime]. **Only active in Psykhanium** was never tried in a mission |
| FT-19 | Burn and Sanctification on one Crusher and one boss bar; then in a mission | Two icons, each with its own count, color and switch | Passed in part | older: `b1048ed` 2026-12-21 | Right in the Psykhanium [runtime, measured]. In a public mission both were on a boss bar [not counted] |
| FT-20 | The earlier layout of the top boss bars: one row above the name when two do not fit | No icon on the name | Merged into CMP-05 | older: `62f7b5d` 2026-12-16 | Now only the fallback with Recolor Boss Health Bars and five or more bosses; seen there [runtime] |
| FT-21 | 14 or 15 effects on each of 1, 2 and 4 bosses; HUD scale 100 and 50 % | Every icon is shown, at full size | Waits for the final session | older: `b1048ed` 2026-12-21 | 15 at full size on one, two and three bars [runtime, measured]. Open: a fourth bar, 50 % |
| FT-22 | Bars 3 to 6 in the first layout with two rows | Two full rows, one row below marks | Not applicable | older: `8957019` 2026-12-14 | That layout was replaced by the one FT-23 checks |
| FT-23 | Bars 3 and 4 with 0 to 3 marks on the bar above; captains; NumericUI | They sit 12, 32, 49 or 66 lower and keep two rows | Waits for the final session | older: `62f7b5d` 2026-12-15 to 16 | All steps right with that build's distances [runtime, measured]. With marks 7 lower since, checked offline only |
| FT-24 | Name and marks below the top bars: one and two bosses, a captain, a second language | Icons at full size above the bar; at least 8 px between name and first mark | Waits for the final session | older: `62f7b5d` 2026-12-15, `ce0e349` 2026-12-16 | One and two bosses right in English and Japanese; the captain only on the older build [runtime, measured] |
| FT-25 | The boss HUD below the compass, a progress bar, the tactical overlay and the rescue banner | It moves down clear of them and back, without a jump | Passed in part | older: `62f7b5d` 2026-12-15 to 16, `c1e3b2b` 2026-12-16 | Right, read frame by frame [runtime, measured]. The compass never went away while a boss bar was up |
| FT-26 | **Show ~ before estimated times** off and on, in the Psykhanium and in a mission | `~5` becomes `5` at once; `?` and exact times stay | Passed in part | older: `8fa8973` 2026-12-23, `397adb9` 2026-12-23 | Both states right in public missions as a client [measured, recording]. The change with an enemy in view was not seen |
| FT-27 | The options page: groups, headings, switches that hide others, search, reset, a second language | Every setting once; hidden with its feature and back with its value; no title over two lines | Waits for the final session | older: `4b293a3` 2026-12-24, `2a888e5` 2026-12-24; `29445e6` 2026-12-26 | What was opened was right, in English [runtime, screenshots]. Open: search, reset, three switches, another language |
| FT-28 | Size, color, animation and limit of damage numbers, DPS report and label | As before at the defaults; else as set; texts keep their distance | Waits for the final session | `29445e6` 2026-12-26 | What showed up was right, and rows kept the limit [runtime, measured]. Open: the list under "The sessions that ran", 18b |

### ST: status icons

`-H` is as host, with effects added by the test tool to a Crusher that can't die. `-C` is as a client, with real weapons and talents. As a client `12` is exact, `~12` an estimate and `?` unknown.

**The twelve rows of times as host** (`-H`, waiting) stand on two sessions: stacks, icons and colors mostly on `306816e`, times on `fd96d37` or `f463c54`. How a time is read changed after that; offline the times are the same.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| ST-BLD-H | Bleed to 16 stacks and 4 more, then left alone; all displays | Never over 16; after 1.5 s one less every 0.5 s; the time ends with the last stack | Waits for the final session | older: `306816e` 2026-12-12, `f463c54` 2026-12-22 | Stacks right; 1,407 frames of the time, all within the bounds [measured] |
| ST-BLD-C | Bleed kept at its maximum, then stopped | Stacks as on the server; always `~N` | Passed in part | older: `ba04a1b` 2026-12-23 | `~N` in all 2,537 frames, no `?` [measured, client's rules] |
| ST-CCB-H | Chordclaw Bleed to 18 stacks, then left alone | After 9.5 s one less every 0.375 s; the time is never blank | Waits for the final session | older: `306816e` 2026-12-12, `fd96d37` 2026-12-21 | Stacks right; 2,522 frames of the time, all within the bounds [measured] |
| ST-CCB-C | Chordclaw hits on an elite | `~N`, started again by each damaging stab at 18 stacks | Not run | none | Never run in the game. The hits that renew it are checked against the game's code [measured, offline] |
| ST-BRN-H | Burn to 31 stacks and 5 more, then left alone | Never over 31; after 4 s one less every 0.5 s | Waits for the final session | older: `306816e` 2026-12-12, `f463c54` 2026-12-22 | Stacks right; 2,856 frames of the time, all within the bounds [measured] |
| ST-BRN-C | A flamer on an elite, then stopped | Drains to zero; no other effect counts as Burn; always `~N` | Passed in part | older: `ba04a1b` 2026-12-23 | 55 of 57 renewals had their hit, both misses expected [measured, client's rules] |
| ST-PHB-H | Phosphor Burn, again after 10 s | An icon only by default; the time starts again and ends with the effect | Waits for the final session | older: `306816e` 2026-12-12, `fd96d37` 2026-12-21 | Icon right; 3,191 frames of the time, all within the bounds [measured] |
| ST-PHB-C | Phosphor Blast Pistol, a second hit after 10 s | `~21`, again after the second hit; `?` only after a hit that went unseen | Passed in part | older: `ba04a1b` 2026-12-22 | 22 of 22 renewals had their hit [measured, client's rules]. Never seen in a mission |
| ST-WPF-H | Warpfire to 31 stacks; all five colors | After 8 s one less every 0.75 s; the chosen color on healthbar and boss bar | Waits for the final session | older: `017dbe2` 2026-12-13, `f463c54` 2026-12-22 | Stacks and colors right; 4,845 frames of the time, all within the bounds [measured] |
| ST-WPF-C | A Psyker's Soulblaze on an elite | Drains to zero; always `~N` | Passed in part | older: `ba04a1b` 2026-12-22 | 13 of 13 renewals had their hit [measured, client's rules] |
| ST-TOX-H | Four kinds of Toxin at once | One icon with the sum; each kind drains by itself; the time runs to the last one's end | Waits for the final session | older: `306816e` 2026-12-12, `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Stacks right; 3,012 frames of the time, all within the bounds [measured] |
| ST-TOX-C | A Hive Scum's toxin on an elite | `~N`; up to 2.6 s too low while some sources renew it | Not run | none | Never seen on a client |
| ST-SAN-H | Sanctification to 5, then 20 stacks; all displays; its switch | A gold wreath after Phosphor Burn; one less every second; gone with the switch | Waits for the final session | older: `b1048ed` 2026-12-21, `f463c54` 2026-12-22 | Passed on `b1048ed`; later 1,571 frames of the time, all within the bounds [measured] |
| ST-SAN-C | A Sister Novitiate's sources on an elite | `~N`: the stacks after a fresh hit, one more at most between ticks; never 0 | Not run | none | Only a public mission on `397adb9`: about 20,000 numbers, each step down by one, gone at `1` 19 times [measured, recording, not counted] |
| ST-STG-H | A Rager staggered, and again meanwhile | The game's time left; starts again; the icon goes with the stagger | Passed | older: `306816e` 2026-12-12 | 3, 2, 1, back to 3; gone in time [runtime] |
| ST-STG-C | Stagger, without and with Animation Events | Without: no icon. With: an icon without a time, for 5 s at most | Waits for the mission | none | Never run |
| ST-BRT-H | Brittleness from four sources on a Crusher and a Poxwalker | 20, 35, 60, at most 100 %, color by strength; nothing on the Poxwalker; the time of the source that ends first | Waits for the final session | older: `306816e` 2026-12-12, `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Values and colors right; 783 frames of the time, all within the bounds [measured] |
| ST-BRT-C | A Brittleness blessing or talent on an armoured elite | The same total as on a host; exact below the maximum, `~N` at it | Passed in part | older: `ba04a1b` 2026-12-22 to 23 | 111 of 111 renewals by three sources had their hit [measured, client's rules]. Other sources not tried |
| ST-HSB-H | A Hive Scum's two Brittleness effects, then a third source | 20, 40, 60 %; the shortest time left | Waits for the final session | older: `306816e` 2026-12-12 | Passed then [runtime]. No talent tree places these talents today, so no player can see it |
| ST-HSB-C | The same as a client | - | Not applicable | none | No talent tree places these talents [source] |
| ST-DMT-H | Increased damage taken from three sources on a boss | 15, 38, 85 %, color by strength, less as each source ends | Passed | older: `017dbe2` 2026-12-13 | Right on the healthbar and two boss bars [runtime] |
| ST-DMT-C | The same from real sources on a monster | The value fits the sources; no time | Not run | none | Never run as such. The values come from the game's templates, as on a host [source] |
| ST-ENF-H | Enfeeble from up to three effects, on a Crusher and a boss | 10, 21, 33 % and back as each ends | Passed in part | older: `306816e` 2026-12-12, `017dbe2` 2026-12-13 | Right on both enemies on `306816e`, on the boss again on `017dbe2` [runtime]. The Crusher not since |
| ST-ENF-C | A Psyker's Smite, then a heavy attack | 10 %, then 21 % for 2 s | Not run | none | Never run |
| ST-RDT-H | Remote Detonation's shock, alone and with two other sources | 10 % for 2 s; 52 %, then 38 %; the Electrocuted icon until the shock ends | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-RDT-C | An Arbitrator's Remote Detonation next to an elite | 10 % for about 2 s | Not run | none | Never run |
| ST-IOP-H | Icon of Purity on a boss, within and beyond 10 m | 30 %, beyond 10 m 15 %, within 0.1 s of crossing | Passed in part | older: `306816e` 2026-12-12 | Right at nine crossings with a scripted icon [runtime]. A real one beyond 10 m was not logged |
| ST-IOP-C | A real Icon of Purity on a monster | 15 % at any distance | Not run | none | Never run; read in the game's code [source] |
| ST-NXH-H | The Mortis boon that adds 250 % to the next hit | 250 %, unchanged by Bleed, gone after one hit | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-NXH-C | The same boon in the Mortis Trials | The value includes the 250 % until the next hit | Not run | none | Can't be tested on request: the boon comes by chance |
| ST-MDT-H | Melee damage taken from two sources | 15 % white, 30 % red; each ends after 5 s; on boss bars too | Passed | older: `017dbe2` 2026-12-13 | As expected [runtime] |
| ST-MDT-C | Ogryn and Arbitrator talents on one elite | Icon and percentage fit; no time | Not run | none | Never run |
| ST-SKC-H | Skullcrusher to 8 stacks and 2 more; all displays | 10 % per stack; more hits start the 5 s again; all stacks end together | Waits for the final session | older: `306816e` 2026-12-12, `f463c54` 2026-12-22 | Values right; 780 frames of the time, all within the bounds [measured] |
| ST-SKC-C | A weapon with the blessing, hits go on at 8 stacks | Exact below 8, then `~N` from each hit; up to 5 s too high on an enemy that is not staggered | Passed in part | older: `ba04a1b` 2026-12-23 | 88 of 88 renewals had their hit; on a Crusher too high 28 % of the time, by up to 2.5 s, with pushes alone 2.9 [measured, client's rules] |
| ST-THS-H | Thunderstrike to 8 stacks and 2 more | As Skullcrusher | Waits for the final session | older: `306816e` 2026-12-12, `fd96d37` 2026-12-21 | Values right; 774 frames of the time, all within the bounds [measured] |
| ST-THS-C | A weapon with the blessing, hits go on at 8 stacks | As Skullcrusher | Passed in part | older: `ba04a1b` 2026-12-23 | The same hits and figures as ST-SKC-C, by a weapon with both blessings |
| ST-EMP-H | Empyric Shock to 5 stacks and 2 more | 34 % at 5; more hits start the 10 s again | Waits for the final session | older: `306816e` 2026-12-12, `f463c54` 2026-12-22 | Values right; 1,562 frames of the time, all within the bounds [measured] |
| ST-EMP-C | A Psyker's quick staff attacks | Exact below 5, then `~N` from each quick attack | Passed in part | older: `ba04a1b` 2026-12-22 | 11 of 11 renewals had their hit, with one staff [measured, client's rules] |
| ST-ELC-H | Two shocks added, then a Psyker's lightning | An icon without text while any of them is active | Passed in part | older: `306816e` 2026-12-12 | Right with added effects [runtime]. A Psyker's own lightning was not tried |
| ST-ELC-C | Real sources: lightning, shock maul, Remote Detonation, whip | The icon follows the effect; no time | Not run | none | The icon showed in a public mission, its source unknown [not counted] |
| ST-WMF-H | Weapon Malfunction on a Gunner and a Rager | An icon on the Gunner only | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-WMF-C | A Skitarius jams gunners' weapons | The icon follows the effect | Not run | none | Never run |
| ST-REG-H | The values Healthbars reads from the game after a fresh start | Equal to the tests' stored values; no warning | Passed | older: `306816e` 2026-12-12 | All 40 sources of that build equal [runtime] |
| ST-NIC-H | Healthbars and boss bars of enemies without effects | No icon, no text, no placeholder | Passed in part | older: `306816e` 2026-12-12, `017dbe2` 2026-12-13 | Right [runtime]. Healthbars above enemies have no such slots any more; only the boss bars' part is left |

### ISS: the seven GitHub issues

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| ISS-252-1 | #252: 26.10.24 with icons shown, one mod reload | The game crashes as reported | Passed | 26.10.24 2026-12-11 | Crashed half a second later: `refcount == 0` for one of the icon packages [runtime] |
| ISS-252-2 | #252: 10 reloads with every kind of icon on screen | No crash, every icon back, one reference of Healthbars' own to each package | Waits for the final session | older: `306816e` 2026-12-12, `f902fb5` 2026-12-20 | 2 and 10 reloads without a crash [runtime]. Not with every kind of icon, and none since the sixth package |
| ISS-252-3 | #252: 5 reloads with three boss bars | No crash, icons back on every bar | Merged into ISS-252-2 | older: `017dbe2` 2026-12-13 | 6 reloads, no crash, references steady [runtime] |
| ISS-252-4 | #252: package references after loading, reloads, off and on, and a mission | Exactly one of Healthbars' own to each package; none let go | Waits for the final session | older: `b1048ed` 2026-12-21, `2a888e5` 2026-12-24 | Right after loading [runtime]. The other three were not read |
| ISS-252-5 | #252: Healthbars off and on | Icons drawn again; no package loaded or let go | Merged into LC-10 | older: `f902fb5` 2026-12-20 | Icons back [runtime]; packages not read |
| ISS-252-6 | #252: update from 26.10.24, restart, 2 reloads | Reloads are safe; the changelog asks for the restart | Not run | none | Not as written. Every session began with a restart on new files, and reloads after it were fine (LC-11) |
| ISS-252-7 | #252: Healthbars first and last in the load order | As ISS-252-2 | Not applicable | none | The order can't matter: Healthbars takes its own references whatever loads before it [inferred] |
| ISS-157-1 | #157: every time as host, through build-up, renewal, pause and end | Off by no more than the bounds set before; never `0` or blank | Waits for the final session | older: `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | 0 failures with eleven effects, then with eight (6,908 frames) [measured]. The code that reads a time changed after both |
| ISS-157-2 | #157: every time as a client, with a second player's effects and a join in progress | Exact, `~N` or `?` as the README says | Needs a second player | older: `ba04a1b` 2026-12-22 to 23 | 388 of 390 renewals had their hit [measured, client's rules]. Delay, a second player and a join: never tested |
| ISS-157-3 | #157: read what the documents say about a client's times | They explain `12`, `~12` and `?`, and how far off a time can be | Passed | `cc00795` 2026-12-26 | README and compatibility report hold it all (read) |
| ISS-159-1 | #159: `Time (s)` for Bleed, Burn, Toxin and Warpfire, and its options | As ISS-157-1 and ISS-157-2; defaults unchanged | Merged into ISS-157-1 | older: `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Times and options right as host [measured; runtime, screenshots] |
| ISS-158-1 | #158: **Outlined numbers** in all values and colors, on healthbars and boss bars, at 1080p and HUD scale 50 % | Numbers readable, the colors behind them still told apart; a change shows at once | Waits for the final session | older: `2a888e5` 2026-12-24, `cc4e706` 2026-12-25 | All three values right at 1440p; `Soft shadow` was made larger after the first look [runtime, screenshots] |
| ISS-158-2 | #158: numbers of one to four characters at sizes 14 to 24 | None breaks into two lines | Waits for the final session | older: `2a888e5` 2026-12-24 | 14, 16, 21 and 24 right [runtime, screenshots]. Open: HUD scale 50 % |
| ISS-160-1 | #160: **Warn before effects end** off | Nothing of it runs, no draw call changes | Passed | older: `cc4e706` 2026-12-25, `dd04c7b` 2026-12-25 | 19 recordings and 4 logs byte-identical [measured, offline] |
| ISS-160-2 | #160: the warning for all five effects, on enemies and bosses, with renewals and kills; then a mission | The icon pulses in the last seconds and stops at a renewal or a death | Waits for the mission | older: `cc4e706` 2026-12-25 | Right as host [runtime; measured, recording]. On in eight public missions since; nobody wrote down how it looked |
| ISS-191-1 | #191: **Healthbar width (%)** at 100 | Everything drawn as before | Passed | older: `d02e67e` 2026-12-23 | 19 recordings and 4 logs byte-identical [measured, offline] |
| ISS-191-2 | #191: 50, 75, 100 and 150 %, with shields, texts, icons, boss bars and HUD scale 50 % | Only the width changes; what is longer goes on past the right end | Waits for the final session | older: `4b293a3` 2026-12-24 | 79, 121, 159 and 239 px where 80, 120, 160 and 240 are due [measured, screenshots]. Open: HUD scale 50 %, a HUD rebuild |
| ISS-191-3 | #191: an enemy's own width beside the general one | Each keeps its own; texts start at its own left end | Passed in part | older: `4b293a3` 2026-12-24 | Right at 100 and 150 % beside 50 % [runtime, screenshots]. Some switches back on: only in the tests |
| ISS-192-1 | #192: does the ray that looks for walls stop at other enemies? | An answer, written down | Passed | older: `7d05e3e` 2026-12-25 | Not at a Mauler: none of 74 rays [runtime]. Other enemies were not tried |
| ISS-192-2 | #192: the nearest healthbar on top, with a horde and with elites | No bar covers a nearer one, an icon or a number; no flicker | Waits for the final session | older: `7d05e3e` 2026-12-25 | Right with both [runtime]; no bar over an icon or number in ten stills [measured, recording]. Open: texts on, a ping |
| ISS-192-3 | #192: a test version of the fade | The maintainer decides | Passed | older: `7d05e3e` 2026-12-25 | They had it built, off by default. Kept as history |
| ISS-192-4 | #192: **Fade healthbars behind other enemies** off and at 40, 0 and 90 %; hits, tags, bosses; then a mission | Covered enemies fade within about a second; hit or tagged ones and bosses stay | Waits for the final session | older: `cbe70b4` 2026-12-26 | Right with a horde and elites at 40 %, with elites at 0 [runtime]. Open: a tag on record, a client (the mission) |

### PF: cost

µs a frame of Healthbars' own work, as host. More in the [performance report](healthbars-performance-report.md).

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| PF-01 | No enemies | Next to nothing | Waits for the final session | none | Never measured. 8 idle enemies take 7 µs |
| PF-02 | 8 idle enemies, healthbars only | At most 30 µs a frame | Passed | older: `f902fb5` 2026-12-20 | 7 µs [measured] |
| PF-03 | 30 idle enemies | At most 100 µs | Passed | older: `f902fb5` 2026-12-20 | 10 µs [measured] |
| PF-04 | 80 idle enemies | At most 250 µs and 75 % below 26.10.24 | Passed | older: `f902fb5` 2026-12-20 | 12 µs [measured], 99.8 % below 6,129 [inferred from measured] |
| PF-05 | 150 enemies | No more per healthbar than with 80 | Waits for the final session | none | Never run; 80 is the most that was measured |
| PF-06 | 80 enemies all in view, then half of them out of view | Healthbars that are not drawn cost less | Passed in part | older: `f902fb5` 2026-12-20 | All in view: 218 µs (R-03) [measured]. Half out of view: not measured, and no claim rests on it |
| PF-07 | Each feature by itself with 30 enemies | Its cost is known; off costs nothing; `Time (s)` at most 2 µs | Waits for the final session | older: `f463c54` 2026-12-22, `2a888e5` 2026-12-24, `cc4e706` 2026-12-25, `cbe70b4` 2026-12-26 | **Its `Time (s)` part failed and was accepted:** 37.2 µs with seven DoTs. The outlines, the warning and the fade are measured [measured]; the order on top is not |
| PF-08 | 80 enemies with everything on; 10 minutes of combat | Below 26.10.24; no growth in memory | Waits for the final session | none | Never run. The session is to measure it with enemies that stand still; the 10 minutes stay open |
| PF-09 | 200 attacking Poxwalkers for 3 minutes | No error; the slowest frames no worse than with 26.10.24 | Not run | none | Never run. At most 35 enemies attacked at once in a test |
| PF-10 | 30 enemies with 12 effects each, renewed every 2 s | The work is spread over the frames, no spikes | Passed in part | older: `306816e` 2026-12-12 | Slowest update 666 µs instead of 1,152 [measured]. Nothing left to compare |
| PF-11 | 30 enemies come at once and go, 20 times | Peaks known; everything back to its size before | Waits for the final session | none | Never timed. 100 cycles of 10 ran without a fault (MEM-02) |
| PF-12 | 15 minutes of continuous combat; a whole mission | Memory does not rise | Merged into MEM-01 | none | Never measured |
| PF-13 | A Havoc-like fight: 193 enemies, everything on, 5 minutes | No error; no new pauses for memory clean-up | Waits for the final session | none | Never run. Only a short stand-in with 150 enemies is planned; the full scene stays open |
| PF-14 | Five missions in a row, ten changes of place | Cost and memory at the end as at the start | Merged into MEM-01 | none | Never measured |
| PF-15 | The cost before and after 10 reloads | The same | Not run | none | Not measured. After each reload there was one element, nothing twice (LC-11) |
| PF-16 | Private mission as a client: ten minutes measured | Its cost per healthbar; no error | Needs a second player | none | Never measured. The test tool may only run in a private mission |
| PF-17 | 0, 1, 2 and 6 bosses with 12 effects each | Healthbars writes only what changed; bounds set before | Passed | older: `017dbe2` 2026-12-13 | Its share of the boss bars' update with 6 bosses about 4 µs [measured], before the present layout |
| PF-18 | Two ways to draw the healthbars, and a lightweight mod as reference | The choice follows the rule set before | Passed in part | 26.10.24 2026-12-11; #352 2026-12-11 | Chosen: an own HUD element [measured]. The reference mod was never measured; nothing else is left |

### MEM: memory and packages

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| MEM-01 | Memory after each of five missions, read in the Mourningstar | No rise | Waits for the mission | none | Never measured. One mission gives a first reading, not the five |
| MEM-02 | 100 times 10 Ragers come and go or die | No dead enemy in any table | Waits for the final session | older: `f902fb5` 2026-12-20 | Right after all 90 despawns [runtime]. Not read after the last kill; the fade has tables of its own since |
| MEM-03 | The game's own list of world markers after 100 cycles and a mission | Nothing of Healthbars in it | Passed in part | older: `f902fb5` 2026-12-20 | Right as host [runtime]. Healthbars makes no world markers any more, so nothing is left to test |
| MEM-04 | Package references after loading, 10 reloads, off and on, 3 changes of place | One of Healthbars' own to each package, no growth | Merged into ISS-252-4 | older: `017dbe2` 2026-12-13, `b1048ed` 2026-12-21, `2a888e5` 2026-12-24 | Right after loading, and steady over 6 reloads with fewer packages [runtime] |
| MEM-05 | What Healthbars still holds after a HUD rebuild, a death and a mission's end | No old HUD element | Waits for the final session | none | Never read in the game; right in the tests [measured, offline] |
| MEM-06 | 6 bosses killed one by one | What was kept for a boss goes with it | Passed | older: `017dbe2` 2026-12-13 | Nothing left 5 s after the last one [runtime] |

### CMP: other mods, old settings

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| CMP-01 | **Show Stagger** on without Animation Events, as host and as a client | Works as host; no icon and no warning as a client | Not run | none | The host's half is ST-STG-H. In the missions **Show Stagger** was off |
| CMP-02 | The same with Animation Events | As a client an icon without a time; registered once, removed when Healthbars is off | Waits for the mission | none | Never run in the game |
| CMP-03 | The options page with DMF alone | Every setting with title, tooltip and icon | Not run | none | Not as one check. Every picture of the page was taken so (FT-27, FT-28) |
| CMP-04 | The options page with Alf's DMF Extensions | The same settings in the right tabs | Waits for the final session | none | Never run. It takes one start of the game with that mod |
| CMP-05 | Recolor Boss Health Bars: 1 to 12 bosses | Every bar shows its own icons; Recolor's own overlaps only | Passed in part | older: `62f7b5d` 2026-12-16 | 1 to 6 and 12 bosses right [runtime, screenshots]. The marks sit 7 lower since, checked offline |
| CMP-06 | Boss bars without Recolor | The game's layout, bars 3 to 6 with icons | Merged into FT-12 | none | The normal case: FT-12 to FT-15 |
| CMP-07 | 30 enemies at 30 and 60 fps without UIThrottle | The reference for CMP-08 | Merged into CMP-08 | none | No result of its own |
| CMP-08 | The same with UIThrottle at its defaults | No error, no lag; cost compared | Not run | none | Never measured. UIThrottle leaves Healthbars' element alone [source]; it was loaded in ten public missions without an error |
| CMP-09 | NumericUI: 1, 2, 3 and 6 bosses, and a HUD rebuild | Its numbers and Healthbars' icons side by side on every bar; right after the rebuild | Passed in part | older: `62f7b5d` 2026-12-16 | Right [runtime, screenshots]. One distance changed since, checked offline |
| CMP-10 | BossHealthFix: 3 of 6 bosses die within 2 s | Icons follow the bosses it keeps; no error | Not run | none | Never run in the game. The tests remove a boss as it does [measured, offline] |
| CMP-11 | Every setting of 26.10.24 changed, then the new version started | Every value kept | Not run | none | Not as written. A script compared all settings [measured, offline]; a real settings file went through every build and only gained new entries [runtime] |
| CMP-12 | Settings from before the per-enemy switches | Turned into today's as 26.10.24 does it | Merged into UT-06 | none | - |
| CMP-13 | UIThrottle: 1, 3 and 6 bosses, bars that change places | Icons follow at once; no error | Passed in part | older: `62f7b5d` 2026-12-16 | 1, 3 and 6 bosses right with version 1.5 [runtime, measured]. Bars that change places: not tried |
| CMP-14 | Literal Blight Marks: 1 to 6 bosses with marks, a reload | Its lines below the name, clear of the icons | Passed in part | older: `62f7b5d` 2026-12-16 | Passed with version 1.1.1 [runtime, measured]. The marks moved since; 1.1.2 was tried with several bosses offline only. It was loaded in ten public missions without an error [not counted] |

### R: the new drawing of the healthbars

Since 2026-12-20 Healthbars draws the healthbars with its own HUD element instead of the game's world markers. These rows compared the two ("Path R" in the long version); seven of them had a half that can't run any more, as the old drawing is gone.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| R-00 | The game's drawing calls timed by the test tool | Every call has a cost; nothing left out | Passed | older: `b3a3e78` 2026-12-17 | For example 2.2 to 2.3 µs for the text of a number [measured] |
| R-00b | The same for icons and texts of the indicators | As R-00, near the model's values | Passed | older: `1d94c6a` 2026-12-19 | For example 0.28 µs for an icon, 2.9 for a two-digit number [measured] |
| R-01 | The old and the new drawing switched in a fight, five times | One healthbar per enemy after each switch | Not applicable | none | The switch and the old drawing were removed on 2026-12-20 (`ca4ac56`) |
| R-02 | Healthbars at the edges of the screen, at other resolutions, screen shapes, zoom and upscaling | Shown, hidden and placed as the world markers did | Passed in part | older: `8ea556e` 2026-12-12 | 969,978 checks agree with the engine at 2560x1440 [measured]. No wide screen, zoom or upscaling |
| R-03 | 80 healthbars forced on screen, healthbars only | At most 250 µs a frame; no memory allocated | Passed | older: `f902fb5` 2026-12-20 | 218 µs, median 0 KB [measured] |
| R-04 | Private mission as a client: ten minutes with the test tool listening | No error; healthbars follow all damage; the delay between a hit's report and the health change | Needs a second player | none | Never run. The counter for the delay was never built |
| R-05 | UIThrottle at 30, 60 and 144 fps, 30 Ragers in combat | Healthbars follow every frame | Merged into CMP-08 | none | Never run |
| R-06 | A Rager behind a pillar, hit by a DoT, a grenade, a bot; looks around the pillar | No healthbar through the wall; it fades within 0.1 s | Passed in part | older: `f902fb5` 2026-12-20 | Right for own hits, a grenade and a DoT [runtime, measured]. A bot's hit was not tried |
| R-07 | Kills with 0 and 2 s of display, each with and without the DPS report | No flash on a one-hit kill; else as before | Merged into FT-16 | older: `f902fb5` 2026-12-20 | Two of the four combinations right [runtime]; the tests have all four |
| R-08 | Shields as host and as a client | As FT-10 | Passed in part | older: `f902fb5` 2026-12-20 | Right as host (FT-10) [runtime, measured]. Never looked at as a client |
| R-09 | The Psykhanium's modes | As FT-18 | Merged into FT-18 | older: `f902fb5` 2026-12-20 | As FT-18 |
| R-10 | 100 cycles of enemies, then 10 reloads | Exactly the living enemies are tracked; one element after each reload | Merged into MEM-02 | older: `f902fb5` 2026-12-20 | Right [runtime]; the reading after the last kill is missing. Reloads: LC-11 |
| R-11 | Damage or healing that the game does not report | The healthbar follows within about 0.2 s | Not run | none | Never run in the game; right in the tests [measured, offline] |
| R-12 | The HUD hidden by the tactical overlay and the menu in a fight | Timers stand still; hits taken meanwhile show afterwards | Passed in part | older: `f902fb5` 2026-12-20 | Right as host, five times [runtime, measured]. Not as a client |
| R-13 | A new HUD after a rescue, a cinematic, a mission's end and a rebuild | One element per HUD, nothing held from the old one | Merged into LC-06 | older: `f902fb5` 2026-12-20 | Right for rebuilds and a rescue as host [runtime]. No cinematic |
| R-14 | Private mission: die, watch for 60 s, get rescued | No healthbars while watching, back afterwards | Merged into LC-04 | older: `f902fb5` 2026-12-20 | Right as host [runtime]. As a client 38 s without a healthbar in a recording, no rescue [not counted] |
| R-15 | Screenshots of healthbars at 1440p and at 1080p with HUD scale 75 % | The same as with the world markers | Passed in part | older: `f902fb5` 2026-12-20 | Both sizes agree within 1 px [measured, screenshots]. The old drawing is gone, nothing left to compare |
| R-16 | All texts, compared with the world markers | The same colors, sizes, merging and places | Passed in part | older: `1d94c6a` 2026-12-19, `f902fb5` 2026-12-20 | The same [measured, recording]. The old drawing is gone; the texts' new settings are FT-28 |
| R-17 | 80 enemies with all texts, no indicators | A number's own part at most 1.3 µs (first 0.5); nothing when off | Waits for the final session | older: `b3a3e78` 2026-12-17 | 1,127 µs with 176 texts [measured]. The texts got settings since |
| R-17b | The same after halving the work per text | A number's own part at most 0.5 µs | Failed (accepted) | older: `1d94c6a` 2026-12-19 | **1.0 to 1.1 µs** [inferred from measured]. The maintainer accepted it on 2026-12-19 |
| R-18 | As a client: colors and merging of damage numbers | Yellow for the head, orange for critical, white else; hits within 0.2 s merge | Waits for the mission | older: `f902fb5` 2026-12-20 | Right as host, 1,311 numbers [runtime]. As a client the numbers were never on |
| R-19 | Memory per frame with all texts; settings changed in a fight | 0 KB; each change shows at once | Waits for the final session | older: `b3a3e78` 2026-12-17 | Right [runtime, measured], without a death in that run |
| R-20 | 80 Ragers without effects, indicators on and off | The indicators add at most 16.4 µs (first set at about 10, raised after a miss) | Passed | older: `f463c54` 2026-12-22 | 15 µs [measured] |
| R-21 | The cost of icons and their texts against the world markers | At most half per icon with its text; a text's own part at most 0.95 µs (first 0.5) | Passed | older: `a7da46b` 2026-12-19 | About a third: 1.0 against 3.3 µs; a text's own part 0.53 [inferred from measured] |
| R-22 | 80 Ragers with six DoTs, both ways to draw; **Show DOT numbers only** | The same picture at less cost | Passed in part | older: `1d94c6a` 2026-12-19, `a7da46b` 2026-12-19 | Right: 1,703 against 4,737 µs in all with numbers only [measured]. The old drawing is gone |
| R-23 | 80 Ragers that show their healthbar through debuffs alone | Healthbar, label and icons; they fade once the effects end | Passed in part | older: `1d94c6a` 2026-12-19 | Passed as a whole then [measured, recording]. Later changes were compared offline only |
| R-24 | Indicators off one by one | What is off costs nothing | Passed | older: `fd96d37` 2026-12-21 | With all off no work, and the time of the healthbars alone [measured] |
| R-25 | Memory per frame with six debuffs; every switch | 0 KB; each switch shows at once | Passed in part | older: `1d94c6a` 2026-12-19, `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Passed as a whole on `1d94c6a`, the automated part again later [runtime, measured]. The sliders by hand not since |
| R-26 | Screenshots of the icons at 1440p and at 1080p with HUD scale 75 % | The same as with the world markers | Passed in part | older: `1d94c6a` 2026-12-19, `f902fb5` 2026-12-20 | The same [measured, screenshots]. The old drawing is gone |
| R-27 | `Time (s)` on 80 enemies: six debuffs, seven DoTs, also by a client's rules | At most 2.5 µs more per look at an enemy as host, 3.4 by a client's rules | Failed (accepted) | older: `f463c54` 2026-12-22 | **10.8 and 27.6 µs with seven DoTs** [measured]; six debuffs passed. Accepted on 2026-12-22. The code changed since, not measured again |

### UT: unit tests (offline)

All [measured, offline] with the game's code of 1.14.3.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| UT-01 | `test_load.lua`: every file loads | Files, texts, options, hooks and the HUD element as designed | Passed | older: `d016d17` 2026-12-26 | 12 tests |
| UT-02 | `check_globals.lua` | No global read or written outside a list; two of LuaJIT's limits kept | Passed | older: `d016d17` 2026-12-26 | ok |
| UT-03 | `test_settings.lua`: settings against those of 26.10.24 | Each keeps its id, type, default, values and range; every one has a text | Passed | older: `d016d17` 2026-12-26 | 28 tests |
| UT-04 | Three offline fights: every draw call recorded and compared with the build before | Identical where nothing visible should change | Passed | older: `d016d17` 2026-12-26 | 19 recordings and 4 logs identical at the default settings, with the old order and without the warning |
| UT-05 | `test_packages.lua`: package references over several loads | One of Healthbars' own to each of six packages; a reload takes none and lets none go | Passed | older: `d016d17` 2026-12-26 | 5 tests |
| UT-06 | Settings saved by 26.10.24 and by older versions | Changed exactly as 26.10.24 changes them | Passed | older: `d016d17` 2026-12-26 | `test_settings.lua`. The same 128 combinations gave the same results with 26.10.24's own files |
| UT-07 | A changed setting, a reset, turning on, a change of place | Each empties the settings cache | Passed | older: `d016d17` 2026-12-26 | `test_settings.lua` |
| UT-08 | `test_hooks.lua`, `test_lifecycle.lua`: features and the mod off and on | Each optional hook once, active only while needed; attack reports are never hooked | Passed | older: `d016d17` 2026-12-26 | 5 and 23 tests |
| UT-09 | `test_status.lua`, `test_status_parity.lua`: which effects count for which icon | Each effect listed, in 26.10.24's order; Sanctification never as Burn | Passed | older: `d016d17` 2026-12-26 | 82 and 39 tests |
| UT-10 | `test_status.lua`: values worked out by hand | For example 15, 38 and 85 % increased damage taken | Passed | older: `d016d17` 2026-12-26 | Among the 82 |
| UT-11 | `test_status.lua`: reading the effects | Each effect read once per look; nothing allocated; icons rewritten only on a change | Passed | older: `d016d17` 2026-12-26 | Among the 82 |
| UT-12 | `test_status.lua`: times in random fights as host and as a client, against a model from the game's code | Every text equals the model; never `0` | Passed | older: `d016d17` 2026-12-26 | Among the 82 |
| UT-13 | `test_layout.lua`: places of the icons for every set of effects | Two rows of eight, debuffs first, bosses in their rows | Passed | older: `d016d17` 2026-12-26 | 33 tests |
| UT-14 | `test_records.lua`, `test_r_parity.lua`: damage and DPS | Never above maximum health; the DPS clock from first damage to death | Passed | older: `d016d17` 2026-12-26 | 89 and 36 tests |
| UT-15 | `test_status.lua`: the texts of numbers | As the game would write them; no new text per frame | Passed | older: `d016d17` 2026-12-26 | Among the 82 |
| UT-16 | `test_status.lua`: a field of the game's effects is missing | Another way to read it, or only the icons that need it go; one line in the log | Passed | older: `d016d17` 2026-12-26 | Among the 82 |
| UT-17 | `test_audit.lua` and `audit_buffs.lua`: the game's effects that Healthbars does not show | Each is reviewed; every place that renews a time is known | Passed in part | older: `d016d17` 2026-12-26 | 13 tests on 1.14.3: 41 shown, 108 others reviewed. Its mode for the running game was never used |
| UT-18 | The warning before effects end | On only for the five effects and known times, only in the last seconds | Passed | older: `d016d17` 2026-12-26 | Tests in nine of the files |
| UT-19 | `test_draw.lua` and others: the nearest healthbar on top | Every farther healthbar lies below; no swap at equal distances | Passed | older: `d016d17` 2026-12-26 | 82 tests in `test_draw.lua` |
| UT-20 | `test_settings.lua`: texts in 12 languages, enemies' names | Every new setting has all 12; no internal id as a name | Passed in part | older: `d016d17` 2026-12-26 | Among the 28. A change of the language is not tested |
| UT-21 | `test_bench.lua`: the test tool itself | It measures what it should and removes itself | Passed | older: `d016d17` 2026-12-26 | 79 tests; two of them fail in a checkout with Windows line endings |
| UT-22 | `test_lifecycle.lua`: HUDs, off and on, reloads, spectating | One element per HUD; nothing left behind | Passed | older: `d016d17` 2026-12-26 | 23 tests |
| UT-23 | `test_records.lua`: which enemies are tracked, health, reports, deaths | As designed, as host and as a client | Passed | older: `d016d17` 2026-12-26 | 89 tests |
| UT-24 | `test_r_parity.lua`: one scripted fight, old and new drawing | Equal in every frame | Passed | older: `d016d17` 2026-12-26 | 36 tests |
| UT-25 | `test_sight.lua`: line of sight | The game's own filter; at most 8 first rays a frame; late answers ignored | Passed | older: `d016d17` 2026-12-26 | 20 tests |
| UT-26 | `test_draw.lua`: every draw call against the old drawing | Equal but for the differences meant | Passed | older: `d016d17` 2026-12-26 | 82 tests |
| UT-27 | `test_element.lua`: the HUD element | It comes and goes with the HUD and holds nothing of an old one | Passed | older: `d016d17` 2026-12-26 | 51 tests |
| UT-28 | `test_alloc.lua`: 1,000 frames each of steady and of busy fights | No memory allocated | Passed | older: `d016d17` 2026-12-26 | 28 tests |
| UT-29 | `test_compare.lua`: the comparison tool | It finds differences in size, color, place and presence, and nothing else | Passed | older: `d016d17` 2026-12-26 | 26 tests |
| UT-30 | `test_status.lua`: values against the game's own templates | Equal | Passed | older: `d016d17` 2026-12-26 | Among the 82, on 1.14.3 |
| UT-31 | `test_boss.lua`: the icons on the game's own boss HUD | Every bar shows its own boss's icons in every frame, with other mods' ways too | Passed | older: `d016d17` 2026-12-26 | 92 tests |
| UT-32 | `test_renewals.lua`: which hits renew which effect | As in the game's code; no other hit counts | Passed | older: `d016d17` 2026-12-26 | 14 tests |
| UT-33 | `test_cover.lua`: the fade behind other enemies | Fades at 75 % covered, back below 40 %; nothing runs when off | Passed | older: `d016d17` 2026-12-26 | 49 tests |
| UT-34 | `test_texts.lua`: size, color, animation and limit of the texts | As designed at every size; at the defaults as before | Passed | older: `d016d17` 2026-12-26 | 26 tests |

## The session with a second player

One private mission of about 35 minutes, on the released version. It has no date. The second player needs no mods and no knowledge of Healthbars.

A private mission runs on Fatshark's server, so **both players are clients** [source]. As host nothing more is needed: there the values come from the game itself, and the final session covers them.

**Before it**

- Both are in one strike team; a private mission can't be started alone [source].
- Both bring something that burns and something with Skullcrusher, for example a flamer and a blessed maul. A Sister Novitiate with Sanctification, a Psyker with Enfeeble or a Skitarius would answer more `-C` rows.
- A difficulty with Crushers that both can hold easily.
- The tester turns on: damage numbers, DPS report, label (**Armour type**), the fade, the warning, `Time (s)` wherever it exists, **Show ~**, and **Show Stagger** with Animation Events. Own settings are copied first.
- The test tool only listens: it measures and counts, and changes nothing. The tester records a video.

**The steps** (their order can change; most begin with a call)

| # | Min | The tester | The second player | Right when | Rows |
|---|---:|---|---|---|---|
| 1 | 4 | Starts the mission, looks at the first enemies | Joins the strike team | Healthbars from the first damage on, no debug display | LC-09 |
| 2 | 12 | Plays; for one minute only watches; once holds the tactical overlay for 3 s in a fight. The tool measures ten minutes | Plays; in that minute fights elites, some of them behind others | Colors fit the hits; healthbars follow everybody's damage; a covered enemy that only the other player hits stays faded; the cost per healthbar is known | R-04, PF-16; again MP-02, MP-03, MP-05, FT-06, R-08, R-12, R-18, ISS-160-2, ISS-192-4, CMP-02, ST-STG-C |
| 3 | 5 | Finds a Crusher; watches first, then burns and hammers it too; says "stop" and looks until every icon is gone. Twice, if possible | Burns and hammers it alone for ten seconds, goes on when the tester joins, stops at "stop" | One icon per effect with the stacks of both; `~` numbers start again with the hits of either and end at `1`, never `0` | MP-04, ISS-157-2; `-C` rows of Burn, Skullcrusher, Brittleness |
| 4 | 5 | Dies, watches the other one for 60 s, is rescued, fights on | Helps only once the tester is dead; fights in view; then frees them | No healthbars above enemies while watching; after the rescue at once, also on enemies that came meanwhile; no false kill numbers | LC-04, R-14, LC-13 |
| 5 | 6 | Leaves the mission in a fight, up to the main menu, and takes the offer to reconnect | Keeps one big enemy burning and alive meanwhile | Healthbars with the damage so far; effects from before show `?` until a stack or hit comes, then `~` | MP-08, ISS-157-2, LC-07 |
| 6 | 3 | Ends the mission, goes back to the Mourningstar | The same | No error; memory noted | LC-07, MEM-01 |
| any | | If two bosses come at once: a screenshot | Keeps them alive for a minute | Each bar shows its own boss's icons | MP-07 |

That the main menu offers to reconnect while the other player is still in the mission is read in the game's code, not tried [expected]. If it does not, the second player invites the tester from inside the mission.

**What stays open even then:** the server's own times beside the shown ones, which a client can't read. That would take a second player who hosts with the test tool, through a mod that lets others join a local game; it was never tried.

**Afterwards** the settings are put back and compared, the log is read, and the results go into the rows, without anybody's name.
