# Healthbars modernization plan

**In short:** the healthbars above enemies are now drawn by a HUD element of the mod's own, damage numbers and effect times are corrected, and #157 to #160, #191, #192 and #370 are built. Every step ran in the game, some of them only in part. The version number, the changelog and the release are still to come. [Increments](#increments) lists every step with its commits, and [What is open](#what-is-open) what is left.

What was done to Healthbars after version 26.10.24, why, and what is left. State: 2026-12-28, after the final session in the Psykhanium, a recorded mission as a client, two changes that came after both and were looked at in the game, and two additions that ran in the Psykhanium and in a second recorded mission as a client: Healthbars' own listener for stagger animations and the boss numbers. The digits, the default of the boss numbers since 2026-12-28, were right the same day, in the Psykhanium and in a mission hosted for them with up to five bosses at once. The release is still to come.

**The final code is `8010269`.** The final session ran on `d016d17`, the "final build" below, and the mission on `38833b4`. "The mission" always means that one, not the second one on `4d19273`. What came after the session:

- `38833b4` changes only where the texts above enemies stand, and with the info label the rows of icons above it, below a HUD scale of 100 %. At 100 % every recorded draw call is identical, and a frame costs no more [measured, offline; source]. A look in the game at HUD scale 50 and 75 % was right [runtime].
- `ede91ee` and `8010269` fix two old flaws that the mission showed: a healthbar now fades only when its time is over, and damage numbers also run out while their enemy is out of view. Nothing else that is drawn changes [measured, offline].

So the results of the session and of the mission hold for the final code, apart from these two points and, at HUD scale 50 %, the places of those texts and rows.

**After the final code** came Healthbars' own listener for stagger animations (row 19b). No result of the final session or the mission covers it. In the Psykhanium, on 2026-12-27, the game's lookup was right, and so was the listener, with messages fed in as a server sends them [runtime, measured]. In the second mission, as a client on the same day, it brought the icon without any other mod and never with a number, but twice the icon went while an enemy still lay on the ground [measured, recording]. With **Show Stagger** off, the default, nothing is hooked for it, and every recorded draw call is identical [measured, offline].

Then came the numbers on the boss bars and on the bosses' enemy tags (row 19c). In the same session they were right as host on bars and tags, but most Greek letters on the bars were boxes [runtime]. A second font fixes this: in a look on `4d19273` there were letters and no boxes [runtime, screenshots]. In the second mission five bosses, one after the other, had the right number on bar and tag [measured, recording]. Two to five bosses at once were right on 2026-12-28, in a mission hosted with a solo-play mod ([the boss mission](healthbars-regression-tests.md#the-boss-mission)) [measured, recording]. The numbers are on by default. With **Boss healthbar numbering** `Off` every recorded draw call is identical [measured, offline].

On 2026-12-28 the digits `1` to `8` became a third style of these numbers and their default (row 19d). In the Psykhanium they were right the same day, with up to eight bosses at once, and so they were in that hosted mission: in a fight, with the Twins, through a rebuilt HUD, a death and a rescue, and with up to four tags on one boss [measured, recording]. As a client only `Roman` ran.

This is the short version. The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-modernization-plan.md) is the working log of every step. Tests and commit messages cite sections such as "performance report 7.21", "compatibility report 8.9" or "plan, R4 status": these numbers and names always mean the long versions at `cc00795`. Where the two differ, this one is right: the long table still says that increments 2 to 5 and #352 never ran in the game.

Companions: [performance](healthbars-performance-report.md), [compatibility](healthbars-compatibility-report.md), [regression tests](healthbars-regression-tests.md), and the [README](README.md) for players.

**Labels:** [source] read in the code, [runtime] seen in the running game, [measured] a number from the game, [measured, offline] a number from the bench or the unit tests, [inferred] follows from these but was not seen, [expected] not checked yet. The game's code is cited from Darktide 1.14.3, 26.10.24's from `fa6f02c`.

**Host and client:** as host your own game runs the enemies (the Psykhanium, solo play). In missions on Fatshark's servers, private ones too, the server does, and you are a client.

## Goals and targets

In order: (1) no crash and nothing left over after reloads, deaths, HUD rebuilds or turning the mod off; (2) less CPU time and garbage, so that players pay only for the features they use; (3) Darktide 1.14; (4) correct health, damage, DPS, DoT and debuff values; (5) no feature or setting lost; (6) the issues that were open then: #252 (closed on 2026-12-27 with #361), #157, #158, #159, #160, #191 and #192; (7) easy to keep up with game patches.

Targets with healthbars alone, in µs a frame. They come from a benchmark that another mod's author shared on 2026-11-18, from another PC and fights whose details are not known. The local numbers are from the Psykhanium as host with passive enemies [measured]. "Idle": nobody was hit yet, so no healthbar shows. "Shown": every healthbar was forced visible.

| Enemies | Published: 26.10.24 | Target (stretch) | Here: 26.10.24, idle / shown | Here: `f902fb5` of 2026-12-20, idle / shown | Final build, 2026-12-27, idle / shown |
|---:|---:|---:|---:|---:|---|
| 8 | 144 | 30 (15) | not measured | 7 / 40 | 7 / **41** |
| 30 | 577 | 100 (40) | not measured | 10 / 92 | 9 / 97 |
| 80 | 1,765 | 250 (100) | 6,129 / 5,936 | 12 / 218 | 12 / 229 |

The main goal was at least 75 % less than 26.10.24 with 80 enemies. The final build reached 99.8 % idle and 96 % shown [inferred from measured]. **With 8 shown healthbars it missed the target,** 41 against 30, which the maintainer accepted; with 30 and 80 it met it. With 80 shown healthbars it took about 5 % more than the build of 2026-12-20, 229 against 218 µs [measured, two sessions], which is within the scatter between sessions. The new order of overlapping healthbars alone added 8 µs [measured].

## Where 26.10.24 stood

**Inventory** [source]: 5 Lua files with 5,271 lines, half of them in `HealthbarMarker.lua`; 9 hooks; 4 packages for the icons. Healthbars, damage numbers, DPS report, info label and 15 DoT and debuff indicators above enemies, the indicators on up to two boss bars too, switches per enemy, three modes for the Psykhanium, 12 languages. Every enemy had one of the game's world markers with a widget of 39 parts.

| Main finding | Source |
|---|---|
| Every marker was updated in every frame, also out of reach and with nothing to show | game: `hud_element_world_markers.lua:505-518` [source] |
| An enemy in view that nobody had hit was drawn fully transparent, with about 178 engine calls a frame, 128 of them for empty texts | `HealthbarMarker.lua:587-738, 2630-2635` [source, counted] |
| Up to 15 separate polls per enemy every 0.1 s, in the same frame for enemies that spawned together | `HealthbarMarker.lua:1860-1883, 2187-2209` [source] |
| Every enemy's widget stayed in memory until the HUD was destroyed | game: `hud_element_world_markers.lua:190-227`, `hud_element_base.lua:46-60` [source] |
| No clean-up on a mod reload, so in missions every followed enemy got a second healthbar | no `on_unload` in `Healthbars.lua` [source] |
| A reload could stop the game (#252): DMF, the Darktide Mod Framework, let go of an icon package while the HUD still held an icon from it | DMF: `dmf_loader.lua:89-98` [source]; reproduced on 2026-12-11 [runtime] |
| Kills were counted with the enemy type's usual health, not the enemy's own, so wrong in Havoc | `HealthbarMarker.lua:2171, 2375` [source] |
| `Time (s)` ran out too early (#157): fixed durations, and a server does not tell clients when an effect at its maximum is renewed | `HealthbarMarker.lua:786-826`; game: `buff_extension_base.lua:614-651` [source] |
| Darktide 1.14 added boss bars 3 to 6, put the boss's name between the indicators, and added Sanctification, which shares the keyword `burning` with Burn | game: `weapon_buff_templates.lua:3128-3144` [source]; long compatibility report 5 |

## Architecture now

All files are in `Healthbars/scripts/mods/Healthbars/`.

| File | Does |
|---|---|
| `Healthbars.lua` | The entry: hooks, settings changes, on, off and reload, held packages, stagger, where the boss bars and their names stand |
| `HealthbarsCore.lua` | The settings cache, the shared look, the indicators on boss bars: what was left of `HealthbarMarker.lua` |
| `HealthbarsBossNumbers.lua` | The numbers on boss bars and on the bosses' enemy tags |
| `HudElementHealthbarsOverhead.lua` | The HUD element for everything above enemies. It only passes calls on, inside the safety switch |
| `HealthbarsRuntime.lua` | The start and end of the element in each HUD, and the order of work in a frame |
| `HealthbarsRecords.lua` | Which enemies are followed, when their health is read, what they show and for how long |
| `HealthbarsNumbers.lua`, `HealthbarsSight.lua`, `HealthbarsCover.lua` | Damage numbers; line of sight; the fade behind other enemies |
| `HealthbarsDraw.lua`, `HealthbarsLayout.lua` | Draws healthbars, texts and icons; where the icons go, above enemies and on boss bars |
| `HealthbarsStatus.lua`, `HealthbarsRenewals.lua` | The status registry with values, texts, colors and times; which hits renew an effect, for a client's times |
| `HealthbarsEnemyFeatures.lua`, `Healthbars_data.lua`, `Healthbars_localization.lua` | The settings page and its texts |

**A frame** [source]:

1. *Update:* the element reads the attack reports since the last frame. An enemy that was hit or died is read at once. One with nothing to show is otherwise read about every 0.2 s, one with a healthbar in every frame as host, and every 0.1 s and after hits as a client.
2. *Indicators:* an enemy with an indicator turned on is polled every 0.1 s, spread over the frames.
3. *Draw:* only what is within 25 m, in view and has something to show is drawn. Damage numbers count down whether they are drawn or not. Then at most 10 line-of-sight rays go out.
4. *Boss bars* are the game's own. A hook after their update polls the boss every 0.1 s and writes only what changed.

A steady frame with healthbars alone makes no table, function or string [measured; measured, offline].

**Why a HUD element and no world markers.** The rule was agreed before measuring: keep the markers only if they can meet the target. With 80 shown healthbars #352, which had already removed much of the waste, took 2,681 µs against 250, about 28 µs of it for drawing each marker through the game's general widget code [measured; source]. The element keeps the game's rules for reach, position, line of sight and animation, and an offline check compares its draw calls with those of the game's marker code. It shows when world markers do, and so not while spectating, as before.

**The status registry.** `REGISTRY` lists 7 DoTs and 9 debuffs as data: buff templates by name, how they combine, the text per display mode, color, time. Going by name keeps Sanctification and Burn apart. Strengths, stack limits and durations come from the game's templates at load. A poll goes over an enemy's buffs once for all indicators. If a patch removes a template, that source alone turns off, with one log line.

**Times.** As host, `Time (s)` counts to the real end: a debuff's duration, or a DoT's last lost stack. As a client a debuff's number is exact while the server announces every new stack. Once it renews the effect without a word, the time counts from the hits that renew it, which the server does report, and is marked as an estimate (`~8`). A DoT's time is always an estimate on a client. What is not known shows `?`. It never shows `0` while the effect lasts [measured, as host]. No client's time was ever compared with the server's.

**Packages (#252).** `Healthbars.lua` takes a reference of its own to six packages: the four that `Healthbars.mod` declares, one for Sanctification's icon and one for the soft shadow. They sit in a table that outlasts a reload and are never released, so a reload unloads nothing the HUD still uses. The icons of the boss numbers are in two of them.

**The safety switch.** The game calls a HUD element's update and draw without protection (`ui_hud.lua:392, 445` [source]), so an error there would stop the game [inferred]. Each now runs in one protected call per frame, and so does the element's start. After an error everything above enemies is off until the next HUD (respawn or next mission), with one message and the call stack in the log. Boss bars go on. It costs 0.005 µs and 0 bytes a frame [measured]. It catches Lua errors only: an icon the engine does not have would still stop the game [inferred]. In the final session an error was caused on purpose: the game went on, the healthbars were gone, one message came, the boss bar kept its icons, and the next HUD had its healthbars back [runtime].

**Why features that are off cost next to nothing.** Settings are read when they change, not per frame. With the texts off none is made, with all indicators off no enemy is polled [measured]. The stagger hooks, one of them for clients, come with **Show Stagger**, and the one for the boss numbers with **Boss healthbar numbering**. The fade's file runs only while it is on, and **Outlined numbers** at `Off` costs one comparison per number [source]. One hook runs in every frame, on the boss display, and returns at once without a boss.

## Decisions

All by the maintainer. "Brief" is the project's written assignment.

| Decision | Reason |
|---|---|
| A HUD element instead of world markers (2026-12-11), with no second way to draw (2026-12-20) | See above. Two renderers would have to be kept right. The old one lives on in the tests as the reference |
| Cost limits for damage numbers, idle indicators and `Time (s)` that were missed are accepted (2026-12-19 to 2026-12-22) | Limits, results and reasons are in the performance report |
| The three cost bounds missed in the final session are accepted for the release (2026-12-27): 8 shown healthbars (41 µs, not 30), a shown healthbar with 150 enemies (3.71 µs, where 2.86 and 5 % more were allowed), `Time (s)` with seven DoTs on 30 enemies (111 µs, not 2) [measured] | Reasons are in the [performance report](healthbars-performance-report.md#bounds-that-were-missed). The 37 µs accepted on 2026-12-22 for `Time (s)` were too low, as the side with the defaults already showed Phosphor Burn's time in that comparison |
| Sanctification is on by default (2026-12-20) | Like every other DoT |
| `Time (s)` for all DoTs, but not for four debuffs (2026-12-21) | No time that can be trusted exists for those four (see "Left out") |
| Estimates from hits instead of `?` in missions (2026-12-22), and a switch for the `~` (2026-12-23) | Most times in missions were `?`, and now most are estimates |
| A boss bar leaves no indicator out: a row that is too full shrinks | The maintainer's rule: nothing is dropped for lack of room |
| The boss's name and grudge marks go under the top bars, and the boss display moves below the Expedition compass | Two full rows of indicators fit above the bar again |
| The boss bar tests with Recolor Boss Health Bars, NumericUI and Literal Blight Marks were not repeated after the grudge marks moved 7 units lower (2026-12-16) | One changed number, checked offline. A repeat was not worth its risk |
| Texts and icons keep their size at every width and start at the healthbar's left end (2026-12-23). An enemy's own width is a plain percentage, not a share of the general one (2026-12-24) | Readable on narrow healthbars. "All at 50 %, bosses at 100 %" becomes possible |
| **Outlined numbers** is a setting and off by default (2026-12-24) | An edge for everyone was the first choice. Then it cost 2.3 ms a frame with 180 numbers [measured] |
| **Warn before effects end** is **on** by default (2026-12-25), for five effects | The brief asked for off. The maintainer turned it on after seeing it. About 0.01 ms a frame with 30 enemies [measured]. Those five end all at once; other DoTs lose stack after stack, which their number shows |
| The nearest enemy's healthbar is on top, for everyone (2026-12-25) | Before, the order of spawning decided, so a farther one could cover a nearer one |
| The fade behind other enemies is built, off by default (2026-12-25) | Against the advice to leave it out, after a test version in the game |
| Sizes, colors, animation and a limit for the texts (2026-12-26) | A player's cluttered screen. The color pickers need a DMF from August 2026 |
| The safety switch (2026-12-26) | A patch should cost the healthbars, not the game. The brief warns of broad protection; this is two calls a frame, and an error is reported, not hidden |
| One public mission with a recording counts as evidence for what needs none of the server's values (2026-12-26) | A private mission needs a second player. It was played on 2026-12-27, a Havoc one |
| At a small HUD scale the texts above enemies get the room they have at 100 %, and their letters keep their size (2026-12-27) | In the final session, at HUD scale 50 %, long damage numbers overlapped and the info label touched the healthbar [runtime], as in 26.10.24 [source] |
| A healthbar fades only when nothing keeps it any more (2026-12-27) | It faded out and jumped back when the last effect ended, at four moments in the recorded mission [measured], as in 26.10.24 [source]. With **Show Stagger** on that is frequent |
| Damage numbers also run out while their enemy is out of view (2026-12-27) | Their time stood still there, as in 26.10.24 [source], so old ones came up late, one about 23 s after the damage [measured] |
| Healthbars listens to the stagger animations itself, the idea of pull request #366 (2026-12-27) | **Stagger** then works in missions without the mod Animation Events. A teammate's hit that only makes an enemy flinch no longer shows the icon, and the code that wrote into the other mod's tables is gone. The pull request plays each stagger animation on a live enemy once to learn its number. This code doesn't, as the game's program has a function for that which the game's own scripts don't use [source] |
| The boss numbers of #370 go into the coming release, `Roman` by default, for a single boss too (2026-12-27; the default was changed a day later, see below) | The issue asks for this default. It changes the look of every boss bar and of the tags on bosses, so the changelog says it |
| `Roman` uses the game's presets 21 to 25, and a sixth boss keeps the skull on bar and tag (2026-12-27) | The issue names these pictures. The game also has pictures of the numerals 1 to 50, but each tag would leave two materials behind [measured, offline] |
| `Greek` comes together with `Roman` (2026-12-27) | It is in the issue. Its letters need a size and place of their own on a tag. On the bars they need a second font, as that of the names has only two of them; it is the one the game itself adds in Russian |
| The number replaces the tag's icon, on the first tag of a boss alone (2026-12-27) | Tags of one boss stand 30 units apart, so two `I` would read as `II` [inferred]. The colors still tell the kinds of tags apart. A passive Daemonhost that has a bar loses the game's eye for its number |
| The digits `1` to `8` are a third style and the default, in place of `Roman` (2026-12-28) | After a player's feedback: a callout such as "ogryn 3" should work for everyone. It is done before the release, because DMF saves the defaults at the first start, so a later change would not reach players who have the old default saved. On the bar the game's skull stays in front of the digit, as "3 Plague Ogryn" alone reads like three of them. The scanner, whose icons they are, has no 9 |
| #352 and #361 were merged into main on 2026-12-27, ahead of this work, and #252 was closed with #361 | This work contains both |
| One squashed pull request, short reports, short comments in the code (2026-12-26) | Few would read 1.6 MB of log. The long reports and comments stay readable at `cc00795` |

## Increments

"In the game" means the Psykhanium as host unless it says more, on the build of that day. On 2026-12-27 the final build ran much of it again (row 19). Every step has unit tests: 865 at `8010269`, 886 with row 19b, 930 with row 19c, 931 with row 19d and 932 with the preparation of the release, none failing [measured, offline].

| # | What | Issue or pull request | State | Main commits |
|---|---|---|---|---|
| 0 | First documents and unit tests | | done | `78c1ef4` |
| 1 | Bench in the game, offline bench with a recorder of draw calls | #360, merged | done | `d210d56`, `bdd96e9` |
| - | Base: less waste per frame, still with world markers | #352, merged 2026-12-27 | in the branch; in the game 2026-12-11 | `3b5b42c` |
| 2 | Hold the icon packages through a reload | #361, merged 2026-12-27; #252, closed with it | in the game: 24 test reloads without a crash, the last three on 2026-12-27 with all six packages, on the final build | `6b24bd6` |
| 3 | One clean-up for reload, off and on | | in the game 2026-12-20 | `7948b99` |
| 4 | Kills with the enemy's own health, the DPS report's clock | | in the game 2026-12-20, and in Havoc as a client 2026-12-27 | `f3a86b9`, `c18e634` |
| 5 | Settings cache, hooks only when needed | | in the game within later builds | `13ca026` |
| 6 | Status registry and layout | | in the game 2026-12-12 | `6094604`, `9be1943`, `cbedf5d` |
| 7 | Values from the game's templates, missing sources of Increased damage taken | | in the game 2026-12-12 | `607420e`, `277d1ce` to `50ea4dd` |
| 8 | Boss bars: write only changes, bars 3 to 6, nothing left out, name under the bar, clear of the compass | | in the game 2026-12-16, and on the final build 2026-12-27 | `a01ea4e`, `f416cd6`, `de1d18d`, `62f7b5d`, `ce0e349` |
| 9 | HUD element: healthbars and line of sight | | in the game 2026-12-12 | `6acea7a` to `bc2e0d6`, `bc5daa8` |
| 10 | HUD element: damage numbers, DPS report, info label | | in the game 2026-12-17 | `a37be90` to `6f14e2f`, `d0bb171` |
| 11 | HUD element: DoT and debuff icons | | in the game 2026-12-19 | `1a08b93`, `15e7785`, `b594cc1` |
| 12 | World markers removed | | in the game 2026-12-20, also in hosted missions | `e35c909`, `ca4ac56`, `9d59ecd`, `9868c35` |
| 13 | Sanctification | | in the game 2026-12-21 | `db47550` |
| 14 | Times to the real end, `Time (s)` for every DoT | #157, #159 | in the game 2026-12-22 | `27db658`, `1029327`, `694b562`, `6b53d6d` |
| 14b | A client's times from the hits, the switch for the `~` | #157 | in the game 2026-12-23, also seen in public missions | `32a9119` to `ba04a1b`, `8fa8973`, `397adb9` |
| 15 | Width, own width, a tidier options page | #191 | in the game 2026-12-24 | `d02e67e`, `3c07707`, `4b293a3`, `c4bb1ca` |
| 16 | Outlined numbers, numbers on one line | #158 | in the game 2026-12-25 | `9f08d2a`, `2a888e5`, `09ee7b2` |
| 17 | Warning before effects end | #160 | in the game 2026-12-25, before it was on by default. As a client 2026-12-27, for three of the five effects | `cc4e706`, `dd04c7b` |
| 18 | Nearest on top, fade behind other enemies | #192 | in the game 2026-12-26, as a client 2026-12-27 | `7d05e3e`, `cbe70b4` |
| 18b | Sizes, colors, animation and limit of the texts | | in the game in part 2026-12-26. As a client 2026-12-27, at the default sizes and colors | `29445e6` |
| 19 | Safety switch, short comments, README and reports, the texts' room at a small HUD scale, two fixes after the mission | | in the game 2026-12-27. The final session: most of it right, three cost bounds missed and accepted. The look at the texts' room: right. The mission: right in what showed up, but for two old flaws. Their fixes, the last two commits: right in a look with three Ragers | `a1b3898`, `d016d17`, `38833b4`, `ede91ee`, `8010269` |
| 19b | A client's **Stagger** without the mod Animation Events | #366 | in the game 2026-12-27: the lookup, the listener with messages fed in as a server sends them, and then as a client in the second mission. Right, but the icon can go early on an enemy on the ground | `06683ad` |
| 19c | Numbers on the boss bars and on the bosses' enemy tags; then a second font for the Greek letters on the bars | #370 | in the game in part 2026-12-27: right, but for the Greek letters on the bars; these right the same day in their second font. As a client in the second mission, one boss at a time: right. As host in the boss mission, 2026-12-28, up to five at once: right | `d49cedc`, `4d19273` |
| 19d | The digits `1` to `8` as a third style of the boss numbers and as their default; the Greek letters on the tags two units higher | #370 | in the game 2026-12-28: in the Psykhanium with two and with eight bosses, then in the boss mission with one to five: right | `7c64ba2` |
| 20 | Release: main merged into the branch, checksums in the tests where code of the game stood; then the pull request, and after it version and changelog in one of their own | | begun 2026-12-28; no code of the mod changed | the last commits |

**What depended on what:** 1 came first, as the choice of the renderer needed measurements. 11, 13 and 14 build on 6 and 7; 14b on 14 and on the attack reports that 9 reads; 17 on the times of 14 and 14b; 18 and 18b on 9 to 12.

## What is open

| Open | Where it stands |
|---|---|
| Left over from the final session: seven of the ten reloads the test asks for, and any reload with the icons of Stagger or Weapon Malfunction; the search on the options page, and the **Enemies** settings there while a switch is off; single features and texts looked at only at HUD scale 50 % | no run is planned; the [regression tests](healthbars-regression-tests.md#the-final-session) have the list |
| Left over from the mission as a client: the warning for Thunderstrike and Empyric Shock; tagged enemies and covered bosses with the fade; other sizes and colors of the texts; memory after a mission, as the game crashed on the way back | no run is planned; the [regression tests](healthbars-regression-tests.md#the-mission) have the list and the crash |
| A client's times against the server's, joining a mission in progress, a client's cost, a rescue as a client | needs a second player in a private mission |
| Never measured: more than 35 attacking enemies at once, more than 150 standing ones, a fight like those in Havoc, memory over a mission or several. Never run: screens other than 16:9 | open; nothing is claimed about them. The mission was a Havoc one without a Healthbars error, but no cost was measured in it |
| #157 and #158: close or keep open? | not decided. #157 asks for exact times or none and got marked estimates; #158 is met only with a setting that is off by default |
| #366: **Stagger** as a client without the mod Animation Events | decided and built (row 19b), right in the Psykhanium and as a client in the second mission. The pull request was closed on 2026-12-28 with a comment that names what was built and credits its author |
| A client's **Stagger** icon goes too early on some enemies. Twice in the second mission it went while an enemy still lay on the ground, once about 1 s after the throw [measured, recording], most likely because the enemy's animation changes then [inferred]. And its limit of 5 s is shorter than the stagger of an explosion, which lasts 5.5 to 8.3 s on most human-sized enemies [source] | not decided. The README says it. The icon could end only with the game's own event for the end of a stagger, which Healthbars already follows. That needs a test with an explosion in the Psykhanium, with the estimate beside the host's real time |
| #370: the boss numbers | decided and built (rows 19c and 19d). All three styles were right in the Psykhanium and in a mission hosted with a solo-play mod, with up to five bosses at once, and `Roman` as a client in the second mission, with one boss at a time. Open: two or more bosses at once as a client, a boss that loses its bar to a Twin, one that gets its bar while a dead one's is still there, a mod reload, and the Greek letters in a game in another language. No run is planned |
| 15 damage-over-time sources without an indicator, such as burning ground | not decided. They have no duration or stacks, or belong to the ground |

## Left out on purpose

| Not done | Why |
|---|---|
| Indicators for the Novitiate's taunt, shield blessings, hit mass, double tags | None is a DoT, Brittleness or more damage taken |
| A sixth Roman numeral, from two pictures or from the game's own pictures of numerals; a boss's number on Healthbars' own healthbar | Two pictures would need an animation of their own, the numerals leave materials behind. The issue rules the last one out, and bosses have no healthbar by default |
| Damage by type (melee, warp and so on) in **Increased damage taken** | It is one number for every hit, and would be wrong for the other types |
| `Time (s)` for Electrocuted, Weapon Malfunction, Melee damage taken and Increased damage taken | Many effects with different ends, no duration, or an end or renewal only the server knows |
| Rays between enemies for the fade; a fade for bosses and tagged enemies | The game's rays passed through the one enemy they were tried on, a Mauler [runtime], and one per enemy would cost too much [expected]; bosses and tagged enemies are what players look for |
| Boss bars that follow the healthbar width; healthbars while spectating | The setting is for healthbars above enemies; there were none while spectating before |
| Releasing packages while their icons are off, or trusting `has_loaded()` | The first is the crash of #252 again. The second only says that a package is there, not that Healthbars holds it |
| Protection around every enemy; a check of every game field at start | It hides errors and costs time. Checked is what would show wrong values without a sign: buffs, times, attack reports |
| Healing in damage numbers and the DPS report | They show how much health is gone, so a boss that heals reads low |
| Changes to DMF or to other mods | Not this project's to make. DMF pull request 66, open since 2026-12-07, would fix the reload crash for every mod |
| Code from other healthbar mods | The brief rules it out without permission. None was copied |

## After a game patch

`<folder>` is a copy of the game's Lua source, the folder that holds `scripts`.

1. **Unit tests:** `HB_GAME_SOURCE=<folder> luajit tests/Healthbars/run.lua`. They fail on a changed duration, stack limit, renewal or blessing and on new effects nobody has reviewed. Refresh the lists in `tests/Healthbars/fixtures/` only after checking the rules in `HealthbarsRenewals.lua` against the change.
2. **Values:** `luajit tests/Healthbars/tools/status_values.lua <folder>`. `logs` names the sources that no longer count.
3. **New effects:** `luajit tests/Healthbars/tools/audit_buffs.lua <folder>`. Note each verdict in `tests/Healthbars/fixtures/audit_review.lua`.
4. **Icons:** compare `mod.textures` in `Healthbars.lua` with the packages of the new build. A moved icon can stop the game [inferred], and the safety switch does not catch it. The boss numbers (`STYLES` in `HealthbarsBossNumbers.lua`) check their icons themselves: a boss whose number's icon is gone keeps the skull.
5. **The stagger lookup:** a client's **Stagger** needs `Unit.index_by_animation_event`. It is a function of the game's program that the game's own scripts don't use, so the source can't show whether a patch removed it. Turn **Show Stagger** on and look in the log: a warning names the function if it is gone. Then the icon is missing in missions you don't host, and nothing else changes. The unit tests check the names of the staggers and flinches.
6. **A short look in the Psykhanium:** healthbars, each kind of text, a boss bar, one reload, then the log. "The healthbars above enemies are off" there means that the safety switch acted.

## Conventions for new settings

- The id follows the existing style and is permanent once released. The settings version (2) goes up only if an old setting changes its meaning.
- The default keeps the look of the version before. Exceptions are the maintainer's decision and stand in the changelog.
- Title and tooltip in all 12 languages, with the game's own terms where it has them. Dropdowns use `dropdown_option`, colors DMF's picker, and what depends on a switch stands under it.
- Read, check and clamp values when settings change, never per frame: DMF saves a typed number as it is.
- Off costs nothing: no poll, no text, no hook. With the defaults the offline bench records the same draw calls as before (`scripts/bench/healthbars/README.md`, "Compare two versions").
- A new indicator needs an entry in `REGISTRY`, an icon in `mod.textures` and, if none of the held packages has it, the icon's package in `HELD_PACKAGES`.

## Corrections to commit messages

The messages are not reworded, as tests and reports cite the commits. More than 100 say "Not run in game" or "Not yet tested in game". **That describes the day of the commit only.** Most of that code ran later (see "Increments").

| Commit | Says | Right is |
|---|---|---|
| `5f6be4d` | Tests R-21 to R-25 still describe the build | They went back to Not run too (`45f8395`) |
| `b594cc1` | The bench with empty caches shows about four fifths of the game's cost | From four fifths to about all of it (performance report 7.20) |
| `736a554` | A client that joins dead first gets a spectator HUD | It gets no HUD until a respawn beacon brings its character back, then that one (`35ff3a1`) |
| `a74f112`, `0fe9aac` | "23 of 23 recordings byte-identical", which reads like proof | The recordings never reached the new code. The unit tests are the proof |
| `fce0a74` | Two shared text helpers are "otherwise unchanged" | One now also finds functions with other parameters |
| `43feb1e`, `4b9da6c` | A test covers `mark_unplaced`, and the source the loops read | Neither could fail before `8c86082` and `f463c54` |
| `c18138a`, `ba04a1b` | Every timed effect has an estimate; `?` showed 13 to 76 % of the time | Some renewals were missing until `ba04a1b`; up to 92 % (plan, Increment 14b status) |

**Words in tests and commits:** *Path R* is the HUD element, built in steps *R1* to *R4* (increments 9 to 12); *Path M* the world markers, tuned, which was not built; *gate R* the choice between them. *Checkpoint A, B, C* and *D1* are sessions in the game, *D2* the one with a second player, which never ran. *8e* to *8j* are steps of the boss bars' layout. *Record* and *candidate* are an enemy that may show something and one that is only watched. The *oracle* is the old marker code, frozen in the tests.
