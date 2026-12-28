# Healthbars: regression tests

What was tested on the overhauled Healthbars, how, with which result, and what never ran. State: 2026-12-28, after the final session in the Psykhanium, a recorded mission as a client, two changes that came after both, and two additions that ran in the Psykhanium and in a second recorded mission as a client: Healthbars' own listener for stagger animations and the boss numbers. The digits, the default of the boss numbers since 2026-12-28, were right the same day, in the Psykhanium and in a mission hosted for them with up to five bosses at once.

This is the short version. The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-regression-tests.md) has the full steps and every run with its numbers. **Row IDs are the same in both;** the rows ISS-370-1 to ISS-370-11 came later and are only here. Tests and commit messages cite sections such as "performance report 7.21" or "compatibility report 8.9", and names such as "checkpoint A", "D2", "R4" or "Path R": these always mean the long versions. Where a status differs, this one counts.

Other documents: [README](README.md) for players, [performance report](healthbars-performance-report.md), [compatibility report](healthbars-compatibility-report.md), [modernization plan](healthbars-modernization-plan.md).

**In short:** of 229 rows 102 passed, 72 passed in part, 4 missed a bound and were accepted, and 6 need a second player. 24 were never run (none of these is planned), 4 no longer apply, and 17 are merged into others. The unit tests all pass.

- **The final session** ran on 2026-12-27 on `d016d17`. Of the 47 rows that waited for it 23 passed, 19 passed in part and 2 missed a bound, which the maintainer accepted. FT-28 failed at HUD scale 50 %; that was fixed in `38833b4`, and a look at 50 and 75 % was right. CMP-04 did not run then; it passed on 2026-12-28.
- **The mission** ran the same day on `38833b4`. Of the 10 rows that waited for it 4 passed and 5 passed in part, MEM-01 was not measured, and MP-07 passed as well. It showed two old flaws, which the final code, `8010269`, fixes. "The mission" always means this one.
- **The session with the two additions** ran the same day on `d49cedc`, in the Psykhanium. Both were right, but most Greek letters on the boss bars were boxes. A second font fixes this: in a look on `4d19273` there were letters and no boxes.
- **The second mission** ran the same day on `4d19273`, as a client, for the two additions. The **Stagger** icon came without any other mod, and five bosses, one after the other, had the right number on bar and tag. Of the rows with new evidence from it, CMP-01 and ISS-370-4 passed and 7 passed in part. It never had two bosses at once.
- **The digits** `1` to `8` became the default of the boss numbers on 2026-12-28. In the Psykhanium they were right the same day, on `7c64ba2`, with up to eight bosses at once.
- **The boss mission** ran the same day on the same build, hosted with a solo-play mod, for what the numbers had not shown yet: two to five bosses at once, one of which dies, the Twins, a rebuilt HUD, death and rescue, up to four tags on one boss, and four other mods that touch the bars or tags. Nothing was wrong. Of the six rows that waited for it 3 passed and 3 passed in part.
- **The other results** in the game come from earlier builds of this work. No session after 2026-12-20 logged a Healthbars error, except the one that the final session caused on purpose [runtime].

Contents:

- [How to use it](#how-to-use-it)
- [Test conditions](#test-conditions)
- [The sessions that ran](#the-sessions-that-ran)
- [Counts](#counts)
- [The final session](#the-final-session)
- [The mission](#the-mission)
- [The boss mission](#the-boss-mission)
- [Never run](#never-run)
- [What is still to come](#what-is-still-to-come)
- The rows: [LC](#lc-loading-hud-missions-reloads), [MP](#mp-playing-with-others), [FT](#ft-features), [ST](#st-status-icons), [ISS](#iss-the-github-issues), [PF](#pf-cost), [MEM](#mem-memory-and-packages), [CMP](#cmp-other-mods-old-settings), [R](#r-the-new-drawing-of-the-healthbars), [UT](#ut-unit-tests-offline)
- [The session with a second player](#the-session-with-a-second-player)

## How to use it

One table row is one check: what is done, when it is right, how it stands, on which build that was seen, and the evidence in a few words. To run a row again, take its exact steps from the long version.

| Status | Meaning |
|---|---|
| Passed | Every step ran and was right, on the build in the row |
| Passed in part | What ran was right, or the whole row passed before its code changed again. The evidence names what is missing. No run is planned for that unless it says "Planned" |
| Failed (accepted) | It missed a bound that was set before the run, and the maintainer accepted that |
| Needs a second player | Can only run in a private mission with two people. No date |
| Not run | Never ran as written. No run is planned unless the evidence starts with "Planned". Otherwise it gives the reason, or what is known from elsewhere |
| Not applicable | What it checks no longer exists or can't matter |
| Merged into (ID) | The same check as that row, whose status counts for both |

**Older builds.** A result belongs to the build in its row. "older" in the column Build means that the code changed after it. Such a row still says Passed where the maintainer let the result stand because the later changes were compared offline. Where a row names an older build beside `d016d17` or `38833b4`, the final session or the mission ran a part of its steps, and the rest counts from the older build.

**`d016d17` and `38833b4` count as the final code.** The final session ran on the first, the mission on the second. The final code, `8010269`, came the same day after both. Three changes lie between `d016d17` and it:

- `38833b4` changes only the places of the damage numbers, the DPS report and the label, with the rows of icons above the label, and only below a HUD scale of 100 %. At 100 % the 19 recordings of draw calls and 4 logs are byte-identical, and a frame costs no more [measured, offline; source]. The session's pictures at HUD scale 50 % show those texts and rows at their old places; FT-28 has the new look.
- `ede91ee`: a healthbar stays in full until its time is over and then fades once. Before, it faded out and jumped back when the last effect on the enemy ended, or when a hit came during the fade.
- `8010269`: the 3 seconds of a damage number also run while its enemy is out of view. Before, they stood still there, so old numbers came up late. While the whole HUD is hidden they still stand still.

The last two change nothing else that is drawn: `38833b4` with both rules added by hand gives the same recordings as the final code [measured, offline]. So what the session and the mission showed holds for the final code, apart from these two points and, at HUD scale 50 %, the places of the texts and rows named above. A look on `8010269` itself showed these two points right.

**After the final code** came Healthbars' own listener for stagger animations, so that a client's **Stagger** needs no other mod. It ran in [the session with the two additions](#the-sessions-that-ran) and, as a client, in the second mission. It concerns three rows: ST-STG-C, CMP-01 and CMP-02. For the first and the last `38833b4` is therefore an older build. With **Show Stagger** off, the default, nothing is hooked for it, and the 19 recordings of draw calls and 4 logs are byte-identical [measured, offline].

Then came **the boss numbers** (#370), on the bosses' bars and enemy tags. They ran in the same session, in the second mission with one boss at a time, and on 2026-12-28 in [the boss mission](#the-boss-mission) with up to five at once. They are on by default, so the boss bars in the rows of older builds looked different from today's in one point: only the skull stood in front of the name. Their own rows are ISS-370-1 to ISS-370-11. The numbers change nothing else: with **Boss healthbar numbering** `Off` the recordings are byte-identical too [measured, offline]. After the session, with `4d19273`, they only got a second font for their Greek letters on the bars. So `d49cedc` and `4d19273` both count as today's code for them, but only the second one for those letters. The same goes for the listener, which has not changed since `d49cedc`.

**On 2026-12-28 the digits came,** as a third style, `Numbers (1, 2, 3)`, and as the default in place of `Roman`. They ran in the Psykhanium the same day, on `7c64ba2`, see [the look at the digits](#the-sessions-that-ran), and their row is ISS-370-11. Later that day they ran in the boss mission. The other rows name `I`, `II` or `Α`, as they first ran with these styles; what the boss mission added at the default shows `1` for `I`. The Greek letters on the tags moved up two units at the same time, so for their exact place `4d19273` is an older build. At the new place they were right in the look at the digits [measured] and in the boss mission [measured, screenshots]. Nothing else of `Roman` and `Greek` changed.

**Labels:** [runtime] seen in the running game, [measured] a number from the game, from a screenshot or from a recording, [measured, offline] a number from a test outside the game, [source] read in the code, [inferred] follows from the others, [expected] not checked. Words after a label say where it comes from: a recording, screenshots, or "client's rules" (see below). "Not counted" marks what was seen in public missions before the maintainer decided that a mission may count.

**After a run:** put status, build and evidence into the row. A Healthbars error or warning in the game's log fails the row that caused it. IDs are never renamed or reused.

## Test conditions

| | |
|---|---|
| Game | Darktide 1.14.3 (Steam build 27321032) from 2026-12-15 on, 1.14.2 (27237733) before. 1.14.3 changed six of the game's script files, none that the builds tested on 1.14.2 use [source] |
| Final code | `8010269`: `29445e6` with the safety switch (`a1b3898`), shorter comments (`d016d17`), more room for the texts at a small HUD scale (`38833b4`), a healthbar that fades only once (`ede91ee`), and numbers whose time also runs while their enemy is out of view. The final session ran on `d016d17` and the mission on `38833b4`, see "Older builds" above |
| Compared with | Healthbars 26.10.24 (`fa6f02c`) and pull request #352 (`3b5b42c`) |
| Place | The Psykhanium, unless a row says otherwise. There your own game is the **host**: it runs the enemies and knows every value |
| As a **client** | On Fatshark's servers, private missions included. Your game knows only what the server sends |
| By a client's rules | The [test tool](../../tests/Healthbars/bench/README.md) makes a host work out its times as a client does. It checks the arithmetic, not a real connection |
| Missions as host | With a solo-play mod, on 2026-12-16, 2026-12-20 and 2026-12-28 (the boss mission). They say nothing about a client |
| Enemies | Put there by the test tool: they stand still and can't die, unless a row needs a fight. Mostly Scab Ragers ("Ragers") and Crushers |
| Mods | DMF, Healthbars and LuaExec (through which the test tool runs in the game), and up to 2026-12-22 mostly one or two others. Later sessions had more mods loaded, also while the outlines, the warning and the fade were measured. The final session had the minimal load order: these three and nothing else. The look at small HUD scales, the mission, the last look and the session with the two additions had about 70 other mods, in the mission with Animation Events among them, in that session without it. The look at the Greek letters, the second mission, the look at the digits, the options page with Alf's DMF Extensions and the boss mission had about 70 other mods too, without Animation Events |
| Screen | 2560x1440 at HUD scale 100 %; boss bars mostly 1920x1080. HUD scale 50 and 75 % only where a row says so. In the final session boss bars at 2560x1440 and 100 %, and all nine pictures of the looks (single features, texts, outlines and four boss bars) at 1920x1080 and 50 %. The two looks, the mission, the session with the two additions, the look at the Greek letters, the second mission, the look at the digits, the options page with Alf's DMF Extensions and the boss mission at 2560x1440, the last one for a part at HUD scale 50 %. Always 16:9 |
| Frame generation | Off for the cost of healthbars, texts, icons and times, in the whole final session, in the look at the digits and in the boss mission; on for the outlines, the warning and the fade, in the mission, in the last look, in the session with the two additions, in the look at the Greek letters and in the second mission |
| Settings | Set by the test tool and put back; the saved settings were compared before and after |
| Mod reloads | Only with DMF, Healthbars and LuaExec, in the Psykhanium or the Mourningstar. Exceptions are in the long version |
| Unit tests | `luajit tests/Healthbars/run.lua` and `luajit tests/Healthbars/check_globals.lua`, with a copy of the game's Lua code ([how](../../tests/Healthbars/README.md)) |

**Public missions.** Until 2026-12-26 they never counted, as nothing can be set up in them and the server's values are unknown. For the one of 2026-12-27 on `38833b4` the maintainer decided that it counts for rows that need none of the server's values. The second one of that day, on `4d19273`, counts by the same rule. The earlier ones still change no status. One exception: FT-26 asks for a mission of any kind, so its mission step counts.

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
| 27 | `d016d17` | **The final session** in the Psykhanium: cost, HUD rebuilds, the safety switch, times, boss bars, looks, a fight with the fade, many enemies, memory, 3 reloads | Most of it right. Missed, and accepted the same day: the cost of 8 and of 150 visible healthbars and of `Time (s)`. Texts overlapped at HUD scale 50 %, fixed afterwards in `38833b4`. See [the final session](#the-final-session) |
| 27 | `38833b4` | A look at the texts at HUD scale 50 and 75 %. Then **the mission**: a Havoc mission as a client, about 23 minutes, recorded, with Animation Events and about 70 other mods, frame generation on | The texts right. Of the 10 rows that waited for the mission 4 passed and 5 passed in part. Two old flaws found and fixed afterwards. See [the mission](#the-mission) |
| 27 | `8010269` | A look at the two changes made after the mission, on the final code | Both right, see below |
| 27 | `d49cedc` | **The session with the two additions** in the Psykhanium: the stagger lookup and listener, and the boss numbers | Right, but most Greek letters on the bars were boxes. A second font was added afterwards. See below |
| 27 | `4d19273` | **A look at the Greek letters** in their second font, in the Psykhanium | Letters and no boxes. None of the 24 is missing. See below |
| 27 | `4d19273` | **The second mission**: a public one as a client, challenge 5 and resistance 5, about 28 minutes, 27 of them recorded, with about 70 other mods but without Animation Events, frame generation on | The **Stagger** icon by Healthbars' own listener: right, but it went early on two enemies that lay on the ground. The boss numbers: right on five bosses, one at a time. See below |
| 28 | `7c64ba2` | **A look at the digits** in the Psykhanium, on two and on eight bosses, then the other styles | Right on every bar and tag. See below |
| 28 | `7c64ba2` | **The options page with Alf's DMF Extensions** 3.2.0, in the Mourningstar, recorded | Every setting in the right tab. See below |
| 28 | `7c64ba2` | **The boss mission**, hosted with a solo-play mod, recorded: two to five bosses at once, the Twins, a rebuilt HUD, death and rescue, a fight, up to four tags on one boss | Nothing wrong; two small cases did not come up. See [the boss mission](#the-boss-mission) |
| up to 25 | `c4bb1ca`, `dd04c7b`, `7d05e3e` | Ten more public missions, known only from the game's logs | No script error and no Healthbars error. Nobody noted how they looked. The builds are [inferred]. Not counted |

**The look at the two changes made after the mission** (`ede91ee`, `8010269`), with three Ragers on the final code [runtime, measured]:

- **Healthbars.** In 801 updates each of the three stood in full whenever an effect or its 5 s were on. They stayed for 4.98 s after the last Bleed, 5.00 s after the last Brittleness and 5.00 s after the last hit, and then faded once, in 0.34 s. One was hit in the middle of a fade, at 67 %, and stood in full at the next update.
- **Damage numbers.** Nine ran out while the player looked away, and none was left when they looked back. After one more hit on each enemy only the new numbers were drawn. The oldest number drawn was 3.00 s old.
- **Not part of it:** a client, more than three enemies, and the cost.

**The session with the two additions** (`d49cedc`), as host, in three parts of about half a minute, with no error of Healthbars in the log and all settings back [runtime, measured]:

- **The stagger lookup** gave a number for all 264 animation names of a Rager, a Poxwalker, a Hound, a Crusher and a Bulwark. In the game's own messages, 4 or 5 kinds per enemy, the numbers were the same. An unknown name gave none, and asking played nothing.
- **The listener,** with messages fed in as a server sends them, on the Rager, the Hound and the Crusher: the icon came without a time within 0.08 s and went within 0.10 s after the message for the end. An ordinary animation brought no icon, and a flinch of the Hound and the Crusher neither. **Show Stagger** and Healthbars off and on were right.
- **Stagger as host,** on all five: the icon came within 0.10 s and went within 0.08 s after the end, and its numbers were at most 1.0 s off. On the Rager, the Crusher and the Bulwark the icon first stood without a number for 0.2 to 0.9 s (see the [README](README.md#other)). Three checks failed over that alone, as they did not allow for it.
- **The boss numbers** were right on every bar and tag, with three and with seven Plague Ogryns whose bars the test tool showed. Two tags were the player's, the others the test tool's. In 2,307 frames no two bars had the same number, and in two single frames a bar and its tag differed.
- **The Greek letters** were right on the tags. On the bars most were boxes, as the font of the names has only Delta and Omega. The [compatibility report](healthbars-compatibility-report.md#boss-numbers-370) has the cause and the fix.
- **Two minutes later the game crashed,** and the test tool was the cause: it had turned Healthbars on inside a Lua coroutine. The engine calls the result of a line-of-sight ray in the Lua thread that asked for it, and that one was gone when the next healthbar came up [measured, crash dump]. Players turn mods on in the main thread, where this can't happen, and the game's own HUD has the same rule [source]. The tool now does so too.
- **Not part of it:** a client, a mission, teammates' tags, a boss that dies, a rebuilt HUD, a reload, the Twins, Daemonhosts, another language than English, HUD scale 50 %, and the options page.

**The look at the Greek letters** (`4d19273`), as host in the Psykhanium with `Greek` on, at 2560x1440 and HUD scale 100 %:

- **On the bars** there was no box. The letters on two bars and those on six, `Α` to `Ζ`, were readable. They are a bit wider and thinner than the name, as they come from another font [runtime, screenshots]. The tags were as before.
- **None of the 24 is missing.** The drawn size of each was compared with that of a character no font has. That was right with the list of fonts as it was, in English with another mod that adds Chinese, Japanese and Korean fonts, and with the lists for English, Russian, Japanese, Korean and both kinds of Chinese [measured].
- **The log** was clean, the settings were as before, and the game ran on for more than four minutes [runtime].
- **Not part of it:** the game itself in another language, long names there, the name of the option on the options page, and HUD scale 50 %.

**The second mission** (`4d19273`), with **Show Stagger** on and its display at `Time (s)`, the numbering at `Roman`, and damage numbers, DPS report and info label off. The evidence is [measured, recording] unless labeled:

- **The log** has no error and no warning of Healthbars, and no script error. Its other messages are the same as in older missions [runtime].
- **The Stagger icon** was found in about 670 of 4,000 crops of healthbars, cut out of two pictures a second, and never had a number. Of 40 of them picked at random 30 fit a stagger and 10 couldn't be judged. Of 25 crops without the icon 16 showed enemies that plainly were not staggered, and 9 couldn't be judged. Mistakes as rare as a few in a hundred would not show in such a sample.
- **Its times.** Followed closely, it came within about 0.1 s. Where start and end were in view, its length fit the game's own staggers: 0.4 to 0.5 s on a Mauler, where the game has 0.5, and 4.2 s on a captain, where it has 4 [measured, recording; source]. On a few enemies that already stood upright it stayed for up to about 0.6 s, as a stagger lasts a fixed time in the game [source].
- **Two early ends.** Two shield-bearers that were thrown to the ground lost the icon while they still lay there, one of them about 1 s after the throw. Most likely the animation changed, which ends the estimate [inferred]. The rule was the same in the first mission.
- **The limit of 5 s** is shorter than the game's longest staggers: an explosion staggers most human-sized enemies for 6.3 to 6.4 s [source]. One icon was gone 5.1 s after a throw, on an enemy that was still doubled over. That fits the limit, but other hits lie in between.
- **The boss numbers.** Five bosses came one after the other, a captain and the final boss among them. Each was `I` on its bar from the first picture to the last, and on its first tag while it had a bar, with about 25 tags by teammates and the tester. The one exception is in the next point.
- **For one picture** a new boss's bar showed the last boss's effect icons, twice, and once no tag had the number after the first of two ended. Very likely that comes from UIThrottle, which was set to 30 updates a second for the boss bars and to 60 for the enemy tags [inferred]; it was not tried without that mod.
- **Also seen:** the bar of a dead boss keeps its effect icons for about 4 s, and their numbers count down. The cause was not looked for.
- **Not part of it:** two bosses at once, so no number above `I`; the tester's death, spectating, a changed setting, a reload; magenta tags; another mission right after it.

**The look at the digits** (`7c64ba2`), as host in the Psykhanium on 2026-12-28, 37 seconds, with Plague Ogryns whose bars and tags the test tool showed:

- **The numbers.** Two bosses had `1` and `2`, then eight had `1` to `8`, each the same on its bar and its tag. The game shows six bars at once; another mod allowed the other two. When the second boss was taken away the others kept their numbers, and a new one got `2` [runtime].
- **Frame by frame.** In 4,754 frames a bar and its tag never differed. In one frame six of the eight new bars had no name yet and so no number, and nothing else was wrong [measured].
- **The styles.** `Roman`, `Greek`, `Off` and the digits again came at once on all bars and tags. The sixth to eighth boss had the skull with `Roman` and `Ζ`, `Η` and `Θ` with `Greek`. With `Off` nothing of Healthbars was left on the tags [runtime, measured].
- **On the bars** the digit starts 1.3 to 3.9 px to the right of the skull, without touching it [measured, with letter widths from the game]. All were easy to read [runtime, screenshots].
- **On the tags** the digits were 47 to 58 px tall, from 13 to about 27 m away, and the skull is 47 at its full size. With eight bosses their middle was at most 6 px from the worked-out place. On the two tags that were aimed at, `1` at 13 m and `7` at 21 m, 4 to 6 px were free above the distance [measured, screenshots]. The maintainer: "Looks right".
- **The log** was clean and the settings were as before [runtime].
- **Not part of it:** a mission, a client, a boss that dies, amber and magenta tags, bright ground, HUD scale 50 %, another language, the options page, and the cost.

**The options page with Alf's DMF Extensions** (`7c64ba2`, CMP-04): the tester scrolled through all three tabs once. A list of the rows was made from the mod's file, the saved settings and the game's own enemies and names, and the recording was compared with it row by row [measured, recording]:

- **All rows are there,** in the right tab, in the right order and with the saved value: 28 under General, 43 under DoT & Debuffs and 308 under Enemies, headings included. The icons in the lists have the mod's colors.
- **The enemies:** all 47 in their five groups, each under a heading of its own and sorted by name. The 21 that were off show only their switch.
- **The log** has no script error and no error or warning of a mod [runtime].
- **Not part of it:** a changed setting, the search, a reset of one tab or of everything, the other mod's own color picker (it was off), the page in the main menu, and another language.

**What the 18b session did not show.** Critical numbers were seen only at 150 % and in orange. No enemy died in the scenes with 50 % and with other colors, so the DPS report was not seen there. Not looked at: a picture from before beside one at the defaults; the other texts at 150 %; opacity 0 for critical hits, DPS report and label; a change, a slider or a reset with enemies in view; a second language; a mission. The final session added 50, 100 and 200 % at 1080p and HUD scale 50 %, and the cost of all texts at their defaults (R-17). The mission added the default sizes and colors as a client, critical numbers and DPS reports among them, with a limit of four numbers (R-18, FT-28).

**Unit tests** [measured, offline]: on 2026-12-27 all 865 passed on the final code, `8010269`, with the game's code of 1.14.3. With the listener for stagger animations it was all 886: 22 new ones in `test_stagger.lua`, and one less in `test_lifecycle.lua`, whose subject is gone. With the boss numbers it was all 927: 41 new ones in `test_boss_numbers.lua`. With the second font for their Greek letters it was all 930: three new ones there. With the digits, on 2026-12-28, it is all 931: one new one there, for a value of the setting that this version doesn't know, and the others now cover the digits too. 77 mistakes were planted in that change, and the tests caught all but two, which change nothing. After main was merged in, the same day, it is all 932: one new one in `test_audit.lua`, for the checksums that took the place of code of the game in its list.

## Counts

Counted by script from the tables below.

| Kind | Rows | Passed | Passed in part | Failed (accepted) | Needs a second player | Not run | Not applicable | Merged |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| LC: Loading, HUD, missions, reloads | 14 | 9 | 4 | 0 | 1 | 0 | 0 | 0 |
| MP: Playing with others | 8 | 3 | 1 | 0 | 2 | 1 | 0 | 1 |
| FT: Features | 28 | 9 | 14 | 0 | 0 | 3 | 1 | 1 |
| ST: Status icons | 44 | 19 | 13 | 0 | 0 | 11 | 1 | 0 |
| ISS: The GitHub issues | 33 | 13 | 14 | 0 | 1 | 1 | 1 | 3 |
| PF: Cost | 18 | 5 | 6 | 2 | 1 | 2 | 0 | 2 |
| MEM: Memory and packages | 6 | 2 | 2 | 0 | 0 | 1 | 0 | 1 |
| CMP: Other mods, old settings | 14 | 2 | 5 | 0 | 0 | 4 | 0 | 3 |
| R: The new drawing of the healthbars | 30 | 8 | 11 | 2 | 1 | 1 | 1 | 6 |
| UT: Unit tests (offline) | 34 | 32 | 2 | 0 | 0 | 0 | 0 | 0 |
| **All** | **229** | **102** | **72** | **4** | **6** | **24** | **4** | **17** |

**The 102 that passed:**
- 32 are unit tests, on the final code.
- 65 ran in the game: 34 on `d016d17` or `38833b4`, which count as the final code (29 in the final session, 5 in the mission), 19 of them with some steps from older builds, 8 on `d49cedc`, `4d19273` or `7c64ba2` (ST-STG-H, CMP-01, CMP-04, ISS-370-3, ISS-370-4, ISS-370-6, ISS-370-9, ISS-370-11), and 23 on older builds only: 8 on `f902fb5`, 5 on `017dbe2`, 4 on `306816e`, 2 on `7d05e3e`, and one each on `b3a3e78`, `1d94c6a`, `a7da46b`, `fd96d37`.
- 3 compare recordings of draw calls offline (ISS-160-1, ISS-191-1, ISS-370-1), 1 shows the old crash on 26.10.24 (ISS-252-1), and 1 was a reading (ISS-157-3).
- The oldest 9 are from before the new element and today's layout of the boss bars: FT-11, FT-15, ST-DMT-H, ST-RDT-H, ST-NXH-H, ST-MDT-H, ST-WMF-H, ST-REG-H, MEM-06.

**The 6 that need a second player:** for 2 something ran before and was right. These 4 never had a run that counts, though parts of some were seen in other rows: MP-04, MP-08, PF-16, R-04.

**The 4 rows that missed a cost bound.** The maintainer accepted all of them.

| Row | What | Bound | Measured | Accepted |
|---|---|---:|---:|---|
| PF-05 | One visible healthbar with 150 enemies, `d016d17` | 3.0 µs (2.86, the cost with 80, plus 5 %) | 3.71 µs [measured] | 2026-12-27 |
| PF-07, one part | `Time (s)` with seven DoTs on 30 enemies, per frame, `d016d17` | 2 µs | 111.2 µs [measured] | 2026-12-27 |
| R-17b | A damage number's own part, above the engine's text call, `1d94c6a` | 0.5 µs | 1.0 to 1.1 µs [inferred from measured]; 0.89 on the final code | 2026-12-19 |
| R-27 | `Time (s)` with seven DoTs on 80 enemies, per look at an enemy, `f463c54` | 2.5 µs as host, 3.4 by a client's rules | 10.8 and 27.6 µs [measured], too low as said below | 2026-12-22 |

One more target was missed, and it has no row: 8 visible healthbars took 41 µs, not 30 [measured]. On 2026-12-20 it was 40. This was accepted on 2026-12-27 too.

- **PF-05:** the work per healthbar did not grow: offline it runs 1.6 % fewer instructions with 150 than with 80 [measured, offline], and in the game the fastest frames cost the same per healthbar in both scenes [measured]. The same work took longer in most frames. The [performance report](healthbars-performance-report.md) says what the likely reason is.
- **PF-07:** this part failed on 2026-12-22 too, with 37.2 µs, and that was accepted. The number was too low. In that comparison the side with the defaults already showed Phosphor Burn's time, which the mod's defaults do not. With every time on, both sessions drew the same and took nearly the same, 865 and 890.5 µs [measured]; the difference to the real defaults is 111.2 µs. R-27 was compared in the same way, so both its values for seven DoTs are too low as well [inferred].

Three more rows have a bound that was raised after a first miss, also by the maintainer's decision: R-17 and R-21 (work per text) and R-20 (icons on idle enemies). The rows name both values.

**FT-28 failed in the final session and was fixed after it.**

- *What was found:* below a HUD scale of 100 % the texts kept their size while the distances shrank with the HUD [source]. Healthbars 26.10.24 behaves the same, so it was not a regression [source]. At HUD scale 50 % long damage numbers overlapped, and the label touched the healthbar [runtime, screenshots]. There up to 21, 39 and 54 % of a newest normal number of two, three and four digits lay over the next number, and up to 37, 51 and 63 % of a critical one. At 75 % it was less: 8 and 31 % of a normal number of three and four digits and 26 and 45 % of a critical one, and the label was clear of the healthbar [measured, offline, with letter widths measured in the game].
- *What was built* (`38833b4`): the texts' places follow the letters, so at every HUD scale the numbers have the room they have at 100 %, and the label stays clear of the healthbar (by 5.6 px at 1920x1080 and 50 %, 11.4 at 100 %). The letters keep their size. As at 100 % before, settled numbers up to 999 stand free, apart from critical ones, which can touch by under 1 px; a newest four-digit number lies up to 8 % over the next one, a critical one up to 27 % [measured, offline, with letter widths measured in the game].
- *What the look showed* (four pictures at 2560x1440): at HUD scale 50 and 75 % the numbers stood as far apart as at 100 %, the label was clear of the healthbar (by 8 to 9 px at 50 %) and of the icons above it, and the DPS report stood below the numbers. Settled three-digit numbers stood free, apart from an orange one that just touched the next. The newest four-digit numbers touched the next one or reached a little into it, and a number that just came lay over the next for a moment. The numbers do the same at 100 % [measured, screenshots].

**Changed against the long version:** 23 rows from Not run to Passed through the final session, 5 through the mission (MP-03, MP-05, MP-07, FT-06, R-18), CMP-01 through the second one, CMP-04 through the look at the options page, 9 more (ISS-157-3, UT-06, UT-07, UT-08, UT-10, UT-14, UT-23, UT-25, UT-29) because they pass offline or were a reading, PF-05, PF-07 and R-27 from Not run to Failed (accepted), FT-22 and ISS-252-7 to Not applicable, and 17 rows merged.

## The final session

On 2026-12-27, about 50 minutes in the Psykhanium as host, on `d016d17`, with the minimal load order (DMF, Healthbars, LuaExec), frame generation off. The bounds were fixed before it.

| Part | Passed | In part, or open | Missed a bound, accepted |
|---|---|---|---|
| Cost and memory | PF-11, R-17, MEM-02 | PF-01, PF-08, PF-13, R-19 | PF-05, PF-07 |
| Mod reloads | - | ISS-252-2, ISS-252-4 | - |
| HUD rebuilt, Healthbars off and on | LC-06 | LC-10, MEM-05 | - |
| Boss bars | FT-12, FT-13, FT-14 | FT-21, FT-23, FT-24 | - |
| Looks | FT-01, FT-03 | FT-02, FT-04, FT-08, ISS-158-1, ISS-158-2, ISS-191-2, ISS-192-2, FT-28 (failed, fixed since), ISS-192-4 (as host only; the client's half in the mission) | - |
| Options page | - | FT-27, CMP-04 (did not run) | - |
| Times as host | ISS-157-1, ST-BLD-H, ST-CCB-H, ST-BRN-H, ST-PHB-H, ST-WPF-H, ST-TOX-H, ST-SAN-H, ST-BRT-H, ST-HSB-H, ST-SKC-H, ST-THS-H, ST-EMP-H | - | - |
| The end | LC-14 | - | - |

PF-02, PF-03, PF-04, R-03 and R-20 were measured again and passed again, and so was PF-17 without its bounds. After every part the saved settings were as before. The log has no Healthbars error but the planned one, and the game closed as it should [runtime].

**The safety switch** has no row: after an error in the drawing the healthbars above enemies are off until the next HUD, and the log says why.
- *In the game* an error was caused on purpose in the drawing. The game went on (251 frames in the next 1.5 s), one message came, the call stack was in the log, the healthbars were gone, and the boss bar kept its icons. A new enemy and a changed setting did no harm meanwhile. A HUD rebuild brought the healthbars back, with new data and no second message [runtime].
- *Its cost:* the two protected calls take 0.005 µs a frame and no memory [measured].
- *Offline* its tests are in `test_element.lua`; about 9,400 runs with an error planted at each executed line of a fight found nothing left over in the next HUD [measured, offline].

**What did not go as planned:**
- **3 reloads, where the row asks for 10.** The icons of Stagger and Weapon Malfunction were not on the screen.
- **All nine pictures of the looks were taken at 1920x1080 and HUD scale 50 %.** Five were meant for 2560x1440 and 100 %. For texts it is the harder case, but this session has no such picture at 100 %.
- **The options page:** the pictures show the **General** settings only. There is no evidence for the search and for the **Enemies** settings.
- **CMP-04 did not run.** It ran on 2026-12-28, see [the sessions](#the-sessions-that-ran).
- **The first try with 150 enemies** stopped before it measured anything, as there was no ground for ten of them. The second one, from another place, is the one that counts.
- **One check of the script expected the wrong thing:** with Healthbars off it wanted every hook off, and one of the nine it counted was on. (Healthbars had twelve then. The two for Stagger did not exist, as **Show Stagger** was off, and the one on the boss bars' definitions file is not in the list that the script reads [source].) That is on purpose: the hook on the options page stays, so that the page goes on hiding switches without an effect [source]. The row's words were older than that hook, which came with `3c07707`; they are corrected now. The script counted the hooks and did not read which one it was, so LC-10 passed only in part.

## The mission

On 2026-12-27, on `38833b4`: a Havoc mission as a client, about 23 minutes, recorded, with Animation Events and about 70 other mods, frame generation on. All displays, the fade and the warning were on. It ended in a defeat. The second mission is under [The sessions that ran](#the-sessions-that-ran).

| Result | Rows |
|---|---|
| Passed | MP-03, MP-05, FT-06, R-18, and MP-07, which was not planned |
| Passed in part | MP-02, ST-STG-C, ISS-160-2, ISS-192-4, CMP-02 |
| Not measured | MEM-01 |
| Counts in part for these rows too | FT-19, FT-28, ST-BLD-C, ST-BRN-C, ST-PHB-C, ST-BRT-C, ST-SKC-C, CMP-14, R-08 |
| Some evidence for these too, but not enough for a new status | LC-07, MP-06, FT-05, ST-SAN-C, ST-DMT-C, ST-MDT-C, ST-ELC-C, PF-13 |

- **The log** has no error and no warning of Healthbars, and no script error during the mission [runtime].
- **The crash.** On the way back to the Mourningstar the game crashed: the tester left the session with another mod's key while the level was still loading. Only the game's own code was on the stack, and Healthbars' HUD was gone by then [runtime]. So the second reading for MEM-01 is missing.
- **Two flaws, both also in 26.10.24** [measured, recording; source], and both fixed since:
  - When the last effect on an enemy ended, the whole healthbar faded out within 0.35 s and jumped back in full. It was seen on at least six healthbars at four moments, and with **Show Stagger** on it is frequent. Fixed in `ede91ee`.
  - Damage numbers waited while their enemy was out of view and came up together later, one of them about 23 s after the damage. Fixed in `8010269`.
- **Left as they are,** and in the README now: a number that hits add up in takes the color of the last one, and icons and texts of enemies near the top of the screen can overlap the boss health bars.
- **Not explained:** one DPS report of 4 for an enemy that lost most of its health in about 3.5 s. A first hit about ten minutes earlier, out of view, would explain it; the recording can't show that.
- **What it can't show:** whether each value is exact, as there was nothing to compare with. With frame generation about every second picture is computed from two others, so single pictures are no evidence. DoTs showed their stacks, not their time, apart from Phosphor Burn.

## The boss mission

On 2026-12-28, on `7c64ba2`: a mission at challenge 2, hosted with a solo-play mod, with three bots and about 70 other mods, frame generation off, recorded. The test tool brought the bosses and most of the tags. In every frame it compared the number on each bar and tag with the boss it belongs to.

| Part | What ran | Result |
|---|---|---|
| Looks, 39 s | Five Plague Ogryns and a Rager that stand still. Digits on red, amber and magenta tags, three tags on one boss and four on another, a first tag that ends; then `Roman`, then `Greek` and the digits at HUD scale 50 % | Every check right |
| HUD, 47 s | A Plague Ogryn and both Twins; the HUD built again; the player's death, about 4 s of spectating, the rescue | Every check right |
| Fight, 71 s | Plague Ogryns that attack: one, then three; the second dies, and a new one comes. Then a Beast of Nurgle dies among five bosses. The player did both kills and, for every boss but one Ogryn, the hit that started the bar and the first tag; the test tool did the rest | Nothing wrong, two cases not seen |
| Looks again, 50 s | The first part, with NumericUI's **Show tag skull** off | Every check right |

| Result | Rows |
|---|---|
| Passed | ISS-370-3, ISS-370-6, ISS-370-9 |
| Passed in part | ISS-370-2, ISS-370-5, ISS-370-7 |
| Counts in part for these rows too | LC-13, CMP-13, CMP-14 |

- **The numbers.** No bar had a wrong number in 12,357 frames and no tag in 11,123, no two bars had the same one, and no boss changed its own [measured]. The recording shows the same at the moments that were looked at.
- **In one more frame** the bars had moved up, but each still showed the number and name of the boss that stood there before. The update of that frame was left out by UIThrottle, which was set to 30 a second for the boss bars [measured; inferred].
- **The fight.** Three Ogryns had `1` to `3` on bar and tag. When the `2` was dead, the others kept theirs and the next one got `2`. The dead Beast's empty bar stayed for 3.3 s, in 246 frames with its own number and name, although it moved from the second place to the first meanwhile [measured, recording].
- **The HUD.** After the rebuild all three bars were back one frame later. After the death the HUD stayed for 5 s, then there was none for 20 s: the game lets the dead watch only other human players, not bots, until their own character waits for a rescue [measured; source]. Then the HUD of the dead and, after the rescue, the player's own had every bar with its number from the first frame on. New tags had the right number each time [measured, recording].
- **The looks.** Every measured tag had the size and place that were worked out for its style, also at HUD scale 50 %. All numbers were easy to read in the pictures but for a red `Α` on orange smoke and a magenta `Δ` on orange ground, both at HUD scale 50 %. With several tags on one boss the game puts them so close that the next tag's icon can lie on an upper corner of the number [measured; runtime, screenshots].
- **The log** has no script error and no error or warning of Healthbars, the settings were as before, and the game closed as it should [runtime].
- **What did not go as planned.** The HUD part had to run twice: the first time the test tool left the death out, as it took the mission's own choice of a rescue place for none. The fight had to run twice too: the first time the player fell off a ledge. That run was stopped, and its frames are not counted here. In the second one the player was downed once between two steps, and a bot helped them up.
- **Not seen:** a boss that gets its bar while a dead one's empty bar is still there, and one right after it. All Ogryns had been hit before. Both are right offline [measured, offline].
- **Not part of it:** a client, a boss that loses its bar to a Twin, a mod reload, grudge marks, bright ground, and the cost.

## Never run

Nothing in this work shows how Healthbars does here:

- **With a second player:** both players' effects on one enemy, joining a mission in progress, a rescue as a client, the cost on a client, and the shown times beside the server's own.
- **In large fights, measured:** more than 35 enemies that attack, more than 150 at all, a fight like those in Havoc. The 150 stood still. The mission was a Havoc one, but no cost was measured in it.
- **Over a long time:** memory over a whole mission or several. The one try ended with the crash after the mission.
- **On other screens:** anything but 16:9, a zooming scope, and a HUD scale between 50 and 100 % with the texts' new settings.
- **In the game with** BossHealthFix, HUDTweaker, the indicators of Literal Blight Marks 1.1.2 with more than two living bosses (in the boss mission there were up to five, but only their numbers were checked), and UIThrottle with many healthbars as a test.
- **Only active in Psykhanium** in a mission, and a first start on settings saved by 26.10.24 as a test of its own.
- **In another language:** the game with Healthbars ran in English, once in Japanese for the boss names.
- **The boss numbers** as a client with two or more bosses at once, through a mod reload, on a boss that loses its bar to one of the Twins, on one that comes while a dead boss's bar is still there, and with the game in a language other than English. The digits as a client.

On a client the texts were only seen at their default sizes and colors, and the fade at 40 %.

The rows that say Not run: MP-06, FT-05, FT-09, FT-17, ST-CCB-C, ST-TOX-C, ST-SAN-C, ST-DMT-C, ST-ENF-C, ST-RDT-C, ST-IOP-C, ST-NXH-C, ST-MDT-C, ST-ELC-C, ST-WMF-C, ISS-252-6, PF-09, PF-15, MEM-01, CMP-03, CMP-08, CMP-10, CMP-11, R-11.

## What is still to come

**One player:** no run is planned any more. What is open in ISS-370-10 needs a mission as a client in which two bosses come at once, and nobody can arrange that.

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
| LC-06 | The HUD destroyed and built again three times with 8 Ragers, and with 6 bosses | One healthbar per enemy with its damage kept, all boss icons back, nothing left of the old HUD | Passed | older: `720294c` 2026-12-20; `d016d17` 2026-12-27 | Three rebuilds with 8 Ragers and 6 boss bars together, the fade on and healthbars at 75 %: all right, no false kill number [runtime]. Another mod's way to rebuild the HUD only on `720294c` |
| LC-07 | Private mission as a client: finish one, leave one through the menu | No error at the start, the end or on leaving; no work once the HUD is gone | Passed in part | older: `f902fb5` 2026-12-20 | As host one mission left midway: right [runtime]. Finished missions were public ones, with no error of Healthbars in the logs. On the way back from that on `38833b4` the game crashed, with only its own code on the stack (see [The mission](#the-mission)) |
| LC-08 | Mourningstar for 5 minutes, mod options opened | No healthbars, no work per frame, no error | Passed | older: `f902fb5` 2026-12-20 | 400 s, as expected [runtime] |
| LC-09 | Full debug display on; Mourningstar, Psykhanium, Mourningstar, mission | Debug display in the Psykhanium only | Passed in part | older: `f902fb5` 2026-12-20 | Right in the Psykhanium and the Mourningstar [runtime]. The mission is not on record; tests cover the switch |
| LC-10 | Healthbars off for 10 s and on again, with 8 healthbars and 2 boss bars up | Off: nothing of it left, hooks off (but the one for the options page, since `3c07707`), no package let go. On: one healthbar per enemy | Passed in part | older: `f902fb5` 2026-12-20; `d016d17` 2026-12-27 | Right with 8 Ragers and 6 boss bars; no package let go; 8 of 9 hooks off [runtime]. **The words in brackets were added after the session:** the row asked for every hook off, which is older than the hook for the options page. That one stays on on purpose, as the page also shows the settings of a mod that is off [source], and a unit test proves that it is this one [measured, offline]. Open: which one it was, was not read in the game |
| LC-11 | DMF, Healthbars and LuaExec only: 3 mod reloads in the Mourningstar, 10 in the Psykhanium with 8 Ragers | No crash; one healthbar per enemy and its icons after each | Passed | older: `f902fb5` 2026-12-20 | 13 of 13 reloads right [runtime]. With the two packages added since: three more reloads (ISS-252-2) |
| LC-12 | Settings changed in a fight, then a reset | Each change shows within 0.1 s on enemies that are there; the reset gives the defaults | Passed | older: `f902fb5` 2026-12-20 | Six changes on 8 Ragers, each at the next frame or within 95 ms; reset right [runtime, measured] |
| LC-13 | Die with a boss bar up, watch another player for 60 s, Healthbars off and on, get rescued | No healthbars above enemies meanwhile; the boss bar keeps its icons, below the banner | Passed in part | older: `62f7b5d` 2026-12-16, `c1e3b2b` 2026-12-16, `f902fb5` 2026-12-20; `7c64ba2` 2026-12-28 | Right as host with one boss bar [runtime]. In the boss mission three bars stood below the banner and kept their numbers, for about 4 s and without an effect on them [measured, recording]. Not run: three bosses with effects, a client |
| LC-14 | Quit through the menu in the Psykhanium with healthbars up | A clean end in the log | Passed | `d016d17` 2026-12-27 | The log ends as it should, no script error, settings as before [runtime] |

### MP: playing with others

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| MP-01 | Psykhanium as host, everything on, four kinds of enemies, every effect | Everything as the README says | Merged into FT-08 | older: `b1048ed` 2026-12-21; `29445e6` 2026-12-26 | All effects and all texts were right, but not at once [runtime] |
| MP-02 | A mission as a client with everything on, played through | Healthbars on every enemy that is on; health, shields and stacks right; no error | Passed in part | `38833b4` 2026-12-27 | One Havoc mission of about 23 minutes with all displays on, until the team was defeated: no error and no warning of Healthbars in the log [runtime]. Numbers and healthbars agreed in 6 cases, stacks and percentages followed the game's rules, and in four crowded pictures no enemy with visible damage was without a healthbar [measured, recording]. Open: nothing to compare the values with; whether every enemy that is on had a healthbar can't be told from pictures; Toxin, Warpfire, Thunderstrike and Empyric Shock were not seen. Two flaws it showed are fixed since, see [The mission](#the-mission) |
| MP-03 | As a client: others damage enemies while the tester watches, then a horde | Healthbars and numbers follow everybody's damage; colors only for hits the game reports | Passed | `38833b4` 2026-12-27 | In 6 cases checked frame by frame a teammate or a DoT did the damage, and the healthbar shrank by what the numbers showed, to within 2 px. Teammates' hits had yellow and orange numbers too; none of 96 colored numbers picked at random was a DoT tick [measured, recording]. That colors come only from hits the game reports is read in the code [source]; a recording can't show it for a single hit. The horde was waves of elites and specials, as the ordinary one had its healthbars off |
| MP-04 | Two players put Bleed, Burn, Brittleness and Skullcrusher on one Crusher | One icon per effect with the stacks of both | Needs a second player | none | Never run. The game keeps one stack count per effect, whoever adds to it [source] |
| MP-05 | As a client: others kill damaged elites, one dies of a DoT | The last number is at most the health last seen; report and healthbar end as set | Passed | `38833b4` 2026-12-27 | In 8 kills the last number was never larger than the health shown before it. The healthbar went in the frame in which the report came, and four timed reports stayed 2.95 to 3.1 s [measured, recording]. Two of the enemies almost certainly died of a DoT [inferred]. The deadly hit's own number never shows with 0 s of display after a kill [source] |
| MP-06 | As a client: bodies removed after a horde, enemies the server takes away | Healthbars go, nothing is kept, no error | Not run | none | Not checked by itself. In 32 pictures of the mission no healthbar was on a body or stuck [measured, recording]; tests remove enemies in every order [measured, offline] |
| MP-07 | As a client: two bosses at once, one dies | Each boss bar shows its own boss's icons | Passed | `38833b4` 2026-12-27 | Two bosses at once three times in the mission, a captain among them each time: each bar had its own boss's icons with different stacks, and when one boss died, the other's icons moved with its bar and stayed right [measured, recording] |
| MP-08 | The tester joins a mission in progress, with effects on enemies and a boss bar up | Healthbars start at the present damage; times show `?` until a stack or hit comes | Needs a second player | none | Only tested offline |

### FT: features

"Marks" are the Grudge Marks below a boss's name.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| FT-01 | Only healthbars on; 8 Ragers with Bleed | Healthbars only; no effect is read, no memory allocated per frame | Passed | `d016d17` 2026-12-27 | Six enemies with up to 14 effects, Bleed among them: healthbars only, no effect read in 3.8 s [runtime, screenshots]. Memory in the cost runs with 8, 30 and 80 Ragers, which had no effects on them: 0 KB a frame, the median [measured] |
| FT-02 | Only debuffs on; effects without damage | Debuff icons only, at once; Bleed is not read | Passed in part | `d016d17` 2026-12-27 | Debuff icons only, seven kinds in one row [runtime, screenshots]. Open: the enemies had been hurt before, and nobody read whether Bleed is asked for |
| FT-03 | Only DoTs on | DoT icons only, in the first row | Passed | `d016d17` 2026-12-27 | All seven DoTs in one row and nothing else, on six enemies [runtime, screenshots] |
| FT-04 | Only damage numbers on; normal, critical and weakspot hits | White, orange, yellow | Passed in part | older: `1d94c6a` 2026-12-19; `d016d17` 2026-12-27 | Alone: only numbers, all white [runtime, screenshots]. Open: critical and weakspot hits with nothing else on; their colors were right in R-16 |
| FT-05 | DPS report at 3 s; look away while Bleed ticks, look back, kill; then off for that enemy | Shown for 3 s, counted from first damage to death also out of view; none when off | Not run | none | Not as one run. The 3 s were right in LC-02 and MP-05, the start of the clock in LC-02; the rest is in the tests |
| FT-06 | Label with the armour type: head and body hits, in the Psykhanium and in a mission | Host: the part that was hit. Client: the body's armour when the part is not known | Passed | older: `1d94c6a` 2026-12-19; `38833b4` 2026-12-27 | Host right (R-16) [measured, recording]. Client: right for about 20 kinds of enemies, compared with the game's files, and unchanged after a hit on the head, one case [measured, recording]. Not checked: Dreg Gunners, Dreg Shotgunners, bombers |
| FT-07 | Label with the enemy's name, also through a debuff alone | The name in the game's language, never an internal id | Passed in part | older: `b3a3e78` 2026-12-17, `f902fb5` 2026-12-20 | Three names right [runtime]. Through a debuff alone: not looked at |
| FT-08 | Every effect on one Crusher, text sizes 10 to 24 | Two rows of eight, debuffs first; no overlap; every number on one line | Passed in part | older: `b1048ed` 2026-12-21, `2a888e5` 2026-12-24; `d016d17` 2026-12-27 | 15 effects at size 24 and HUD scale 50 %: two rows, each number on one line [runtime, screenshots]. On the older builds one line at 16, 21 and 24 too [runtime, screenshots]. Open: size 10, and times of three characters on this build |
| FT-09 | Global switches and an enemy's own ones changed with enemies in view | An enemy shows what is on in both; at once; what is off is not read | Not run | none | Not as one run. Switches worked in LC-12, FT-19 and ISS-191-3; the combinations are in the tests |
| FT-10 | Shields of Vanguards worn down in steps; a Bulwark | A thin white line follows the shield; a blocked hit shows the healthbar; no line on the Bulwark | Passed | older: `f902fb5` 2026-12-20 | Right at every step [runtime, measured] |
| FT-11 | A boss that is off in the settings; then the setting for boss bars off, with 6 bosses | First icons on the boss bar only; then none on any bar | Passed | older: `017dbe2` 2026-12-13 | As expected [runtime], before the present layout |
| FT-12 | One boss with DoTs and debuffs; then a captain; also with an objective's bar | Two rows above the bar, DoTs on top, clear of the name, the marks and the Toughness bar | Passed | `d016d17` 2026-12-27 | 15 effects on a Plague Ogryn, then on a captain beside one, then on a Plague Ogryn under an objective's bar: every place as set before, nothing covered [runtime, screenshots] |
| FT-13 | Two bosses with different effects | Each bar shows its own boss's icons in two rows | Passed | older: `017dbe2` 2026-12-13; `d016d17` 2026-12-27 | On the final code the same 15 effects with 8 stacks on one and 5 on the other: each bar shows its own, in two rows [runtime, screenshots]. Different effects on the two only on `017dbe2`, before the present layout [runtime] |
| FT-14 | Three bosses, 1 to 3 marks on the right top bar | The third bar shows all its icons below the marks | Passed | `d016d17` 2026-12-27 | 15 icons on the third bar, 32, 49 and 66 lower with 1, 2 and 3 marks; looked at with 3 [runtime, screenshots] |
| FT-15 | 6 bosses and a 7th that waits; they die one by one, one is pushed out by another | Every bar shows its own boss's icons all the time | Passed | older: `017dbe2` 2026-12-13 | 996 changes logged, every bar right [runtime, measured], before the present layout |
| FT-16 | 0, 2 and 10 s of display after a kill; DPS report at 3 and 0 s and off | The longer of the two times counts; all ends with the body | Passed in part | older: `f902fb5` 2026-12-20, `4b293a3` 2026-12-24, `cc4e706` 2026-12-25; `29445e6` 2026-12-26 | 0, 2, 3, 4 and 10 s right [runtime]. Report at 0 s and the end with the body: only in the tests |
| FT-17 | **Show DOT numbers only** on, above enemies and on a boss bar | DoT icons gone, numbers in the DoT's color; `Icon only` keeps its icon | Not run | none | Not as one run. Right above enemies in R-22, and in FT-19 also on a boss bar |
| FT-18 | Each **Psykhanium Healthbar Behavior**; then **Only active in Psykhanium** and a mission | Never two healthbars on one enemy; in the mission nothing | Passed in part | older: `f902fb5` 2026-12-20, `b1048ed` 2026-12-21 | The three modes right [runtime]. **Only active in Psykhanium** was never tried in a mission |
| FT-19 | Burn and Sanctification on one Crusher and one boss bar; then in a mission | Two icons, each with its own count, color and switch | Passed in part | older: `b1048ed` 2026-12-21; `38833b4` 2026-12-27 | Right in the Psykhanium on `b1048ed` [runtime, measured]. In the mission both were on boss bars at once, each with its own count [measured, recording]. Open there: both on one ordinary enemy |
| FT-20 | The earlier layout of the top boss bars: one row above the name when two do not fit | No icon on the name | Merged into CMP-05 | older: `62f7b5d` 2026-12-16 | Now only the fallback with Recolor Boss Health Bars and five or more bosses; seen there [runtime] |
| FT-21 | 14 or 15 effects on each of 1, 2 and 4 bosses; HUD scale 100 and 50 % | Every icon is shown, at full size | Passed in part | `d016d17` 2026-12-27 | 15 at full size on one, two, three and four bars at 100 %, and on four at 50 % [runtime, screenshots]. Open: one or two bosses alone at 50 % |
| FT-22 | Bars 3 to 6 in the first layout with two rows | Two full rows, one row below marks | Not applicable | older: `8957019` 2026-12-14 | That layout was replaced by the one FT-23 checks |
| FT-23 | Bars 3 and 4 with 0 to 3 marks on the bar above; captains; NumericUI | They sit 12, 32, 49 or 66 lower and keep two rows | Passed in part | older: `62f7b5d` 2026-12-15 to 16; `d016d17` 2026-12-27 | Bar 3 with 0 to 3 marks and bar 4 with 3: right [runtime]. Open with the present distances: a captain on bar 3, bar 4 with 1 or 2 marks, NumericUI |
| FT-24 | Name and marks below the top bars: one and two bosses, a captain, a second language | Icons at full size above the bar; at least 8 px between name and first mark | Passed in part | older: `ce0e349` 2026-12-16; `d016d17` 2026-12-27 | One and two bosses and a captain with 3 marks each: names, marks and rows where they belong [runtime, screenshots]. Open: another language on this build (Japanese was right on `ce0e349`) |
| FT-25 | The boss HUD below the compass, a progress bar, the tactical overlay and the rescue banner | It moves down clear of them and back, without a jump | Passed in part | older: `62f7b5d` 2026-12-15 to 16, `c1e3b2b` 2026-12-16 | Right, read frame by frame [runtime, measured]. The compass never went away while a boss bar was up |
| FT-26 | **Show ~ before estimated times** off and on, in the Psykhanium and in a mission | `~5` becomes `5` at once; `?` and exact times stay | Passed in part | older: `8fa8973` 2026-12-23, `397adb9` 2026-12-23 | Both states right in public missions as a client [measured, recording]. The change with an enemy in view was not seen |
| FT-27 | The options page: groups, headings, switches that hide others, search, reset, a second language | Every setting once; hidden with its feature and back with its value; no title over two lines | Passed in part | older: `4b293a3` 2026-12-24, `2a888e5` 2026-12-24; `29445e6` 2026-12-26; `d016d17` 2026-12-27; `7c64ba2` 2026-12-28 | Three switches off and on: the settings below each go and come back, and the saved settings stay the same [runtime, screenshots]. Every row is there once, with a heading for each enemy, sorted by name (CMP-04) [measured, recording]. No evidence for the search and for the **Enemies** settings while a switch is off. Open: reset, another language |
| FT-28 | Size, color, animation and limit of damage numbers, DPS report and label | As before at the defaults; else as set; texts keep their distance | Passed in part | `29445e6` 2026-12-26; `d016d17` 2026-12-27; `38833b4` 2026-12-27 | **Failed on `d016d17` at HUD scale 50 %, fixed since in `38833b4`.** Damage numbers of three and four digits overlapped, and the label touched the healthbar [runtime, screenshots]. In a look at 50 and 75 % on `38833b4` the numbers stood as far apart as at 100 %, the label was clear of the healthbar, and the DPS report stood below the numbers [measured, screenshots]. At 100 % they were right in the mission, at the default sizes and with at most four numbers per enemy [measured, recording]. Open: the list under [The sessions that ran](#the-sessions-that-ran), 18b. More under [Counts](#counts) |

### ST: status icons

`-H` is as host, with effects added by the test tool to a Crusher that can't die. `-C` is as a client, with real weapons and talents. As a client `12` is exact, `~12` an estimate and `?` unknown. In the mission **Show ~ before estimated times** was off, so the numbers seen there have no `~`.

**The twelve rows of times as host** (`-H`) stand on two sessions: stacks, icons, colors and the other displays mostly on `306816e`, the times on the final code.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| ST-BLD-H | Bleed to 16 stacks and 4 more, then left alone; all displays | Never over 16; after 1.5 s one less every 0.5 s; the time ends with the last stack | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Stacks right on `306816e`. 1,465 frames of the time on the final code, all within the bounds [measured] |
| ST-BLD-C | Bleed kept at its maximum, then stopped | Stacks as on the server; always `~N` | Passed in part | older: `ba04a1b` 2026-12-23; `38833b4` 2026-12-27 | `~N` in all 2,537 frames, no `?` [measured, client's rules]. In the mission 8 stacks ran out at one per 0.5 s [measured, recording] |
| ST-CCB-H | Chordclaw Bleed to 18 stacks, then left alone | After 9.5 s one less every 0.375 s; the time is never blank | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Stacks right on `306816e`. 4,595 frames of the time on the final code, all within the bounds [measured] |
| ST-CCB-C | Chordclaw hits on an elite | `~N`, started again by each damaging stab at 18 stacks | Not run | none | Never run in the game. The hits that renew it are checked against the game's code [measured, offline] |
| ST-BRN-H | Burn to 31 stacks and 5 more, then left alone | Never over 31; after 4 s one less every 0.5 s | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Stacks right on `306816e`. 3,516 frames of the time on the final code, all within the bounds [measured] |
| ST-BRN-C | A flamer on an elite, then stopped | Drains to zero; no other effect counts as Burn; always `~N` | Passed in part | older: `ba04a1b` 2026-12-23; `38833b4` 2026-12-27 | 55 of 57 renewals had their hit, both misses expected [measured, client's rules]. In the mission 16 stacks ran out at one per 0.5 s [measured, recording] |
| ST-PHB-H | Phosphor Burn, again after 10 s | An icon only by default; the time starts again and ends with the effect | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Icon right on `306816e`. 3,313 frames of the time on the final code, all within the bounds [measured] |
| ST-PHB-C | Phosphor Blast Pistol, a second hit after 10 s | `~21`, again after the second hit; `?` only after a hit that went unseen | Passed in part | older: `ba04a1b` 2026-12-22; `38833b4` 2026-12-27 | 22 of 22 renewals had their hit [measured, client's rules]. In the mission it counted from 21 to its end, 20.8 s later [measured, recording]. Open there: the second hit |
| ST-WPF-H | Warpfire to 31 stacks; all five colors | After 8 s one less every 0.75 s; the chosen color on healthbar and boss bar | Passed | older: `017dbe2` 2026-12-13; `d016d17` 2026-12-27 | Stacks and colors right on `017dbe2`. 4,961 frames of the time on the final code, all within the bounds [measured] |
| ST-WPF-C | A Psyker's Soulblaze on an elite | Drains to zero; always `~N` | Passed in part | older: `ba04a1b` 2026-12-22 | 13 of 13 renewals had their hit [measured, client's rules] |
| ST-TOX-H | Four kinds of Toxin at once | One icon with the sum; each kind drains by itself; the time runs to the last one's end | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Stacks right on `306816e`. 3,103 frames of the time on the final code, all within the bounds [measured] |
| ST-TOX-C | A Hive Scum's toxin on an elite | `~N`; up to 2.6 s too low while some sources renew it | Not run | none | Never seen on a client |
| ST-SAN-H | Sanctification to 5, then 20 stacks; all displays; its switch | A gold wreath after Phosphor Burn; one less every second; gone with the switch | Passed | older: `b1048ed` 2026-12-21; `d016d17` 2026-12-27 | Everything but the time right on `b1048ed`. 4,505 frames of the time on the final code, all within the bounds [measured] |
| ST-SAN-C | A Sister Novitiate's sources on an elite | `~N`: the stacks after a fresh hit, one more at most between ticks; never 0 | Not run | none | Not as written. In the mission it showed its stacks: 8 ran out at one per second [measured, recording]. Its time only in a public mission on `397adb9`: about 20,000 numbers, each step down by one, gone at `1` 19 times [measured, recording, not counted] |
| ST-STG-H | A Rager staggered, and again meanwhile | The game's time left; starts again; the icon goes with the stagger | Passed | older: `306816e` 2026-12-12; `d49cedc` 2026-12-27 | 3, 2, 1, back to 3; gone in time [runtime]. The same on `d49cedc`: gone 0.08 s after the end, the number at most 1.0 s off [measured]. There the icon first stood without a number for 0.4 s [measured], as with 26.10.24 [source] |
| ST-STG-C | **Stagger** as a client | An icon without a time, for 5 s at most; none for a hit that only makes an enemy flinch | Passed in part | older: `38833b4` 2026-12-27; `d49cedc` 2026-12-27, `4d19273` 2026-12-27 | By Healthbars' own listener in the second mission: the icon in about 670 crops of healthbars, never with a number. Of 40 picked at random 30 fit a stagger and 10 couldn't be judged; of 25 crops without it none showed a plainly staggered enemy. Followed closely, it came within about 0.1 s, and where start and end were in view, its length fit the game's stagger times [measured, recording; source]. Twice it went while a thrown enemy still lay on the ground, most likely because the animation changes [measured, recording; inferred]. With messages fed in as a server sends them it was right on three enemies in the Psykhanium, and a flinch showed none [measured]. In the mission, with the events from the mod Animation Events, it had no number either, in 120 rows of icons, and one of 28 enemies with it stood upright [measured, recording]. Open: the 5 s. One icon was gone 5.1 s after a throw, which fits, but other hits lie in between. A new stagger starts them again [source], as on boss bars in the mission, where the icon stayed for up to 10.9 s [measured, recording]. A flinch in a mission: one likely case, without the icon |
| ST-BRT-H | Brittleness from four sources on a Crusher and a Poxwalker | 20, 35, 60, at most 100 %, color by strength; nothing on the Poxwalker; the time of the source that ends first | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Values and colors right on `306816e`. With those of ST-HSB-H 2,701 frames of the time on the final code, all within the bounds [measured] |
| ST-BRT-C | A Brittleness blessing or talent on an armoured elite | The same total as on a host; exact below the maximum, `~N` at it | Passed in part | older: `ba04a1b` 2026-12-22 to 23; `38833b4` 2026-12-27 | 111 of 111 renewals by three sources had their hit [measured, client's rules]. In the mission the percentages rose in the game's steps with the right colors, and the parts of two sources ended separately [measured, recording]. Other sources not tried |
| ST-HSB-H | A Hive Scum's two Brittleness effects, then a third source | 20, 40, 60 %; the shortest time left | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Values right on `306816e`. The times of the two effects among the 2,701 frames, all within the bounds, and never blank [measured]. No talent tree places these talents today |
| ST-HSB-C | The same as a client | - | Not applicable | none | No talent tree places these talents [source] |
| ST-DMT-H | Increased damage taken from three sources on a boss | 15, 38, 85 %, color by strength, less as each source ends | Passed | older: `017dbe2` 2026-12-13 | Right on the healthbar and two boss bars [runtime] |
| ST-DMT-C | The same from real sources on a monster | The value fits the sources; no time | Not run | none | Not as such. In the mission 15 and 30 % showed on boss bars, their sources were not checked [measured, recording]. The values come from the game's templates, as on a host [source] |
| ST-ENF-H | Enfeeble from up to three effects, on a Crusher and a boss | 10, 21, 33 % and back as each ends | Passed in part | older: `306816e` 2026-12-12, `017dbe2` 2026-12-13 | Right on both enemies on `306816e`, on the boss again on `017dbe2` [runtime]. The Crusher not since |
| ST-ENF-C | A Psyker's Smite, then a heavy attack | 10 %, then 21 % for 2 s | Not run | none | Never run |
| ST-RDT-H | Remote Detonation's shock, alone and with two other sources | 10 % for 2 s; 52 %, then 38 %; the Electrocuted icon until the shock ends | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-RDT-C | An Arbitrator's Remote Detonation next to an elite | 10 % for about 2 s | Not run | none | Never run |
| ST-IOP-H | Icon of Purity on a boss, within and beyond 10 m | 30 %, beyond 10 m 15 %, within 0.1 s of crossing | Passed in part | older: `306816e` 2026-12-12 | Right at nine crossings with a scripted icon [runtime]. A real one beyond 10 m was not logged |
| ST-IOP-C | A real Icon of Purity on a monster | 15 % at any distance | Not run | none | Never run; read in the game's code [source] |
| ST-NXH-H | The Mortis boon that adds 250 % to the next hit | 250 %, unchanged by Bleed, gone after one hit | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-NXH-C | The same boon in the Mortis Trials | The value includes the 250 % until the next hit | Not run | none | Can't be tested on request: the boon comes by chance |
| ST-MDT-H | Melee damage taken from two sources | 15 % white, 30 % red; each ends after 5 s; on boss bars too | Passed | older: `017dbe2` 2026-12-13 | As expected [runtime] |
| ST-MDT-C | Ogryn and Arbitrator talents on one elite | Icon and percentage fit; no time | Not run | none | Not as such. The icon showed in the mission, its sources were not checked [measured, recording] |
| ST-SKC-H | Skullcrusher to 8 stacks and 2 more; all displays | 10 % per stack; more hits start the 5 s again; all stacks end together | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Values right on `306816e`. 797 frames of the time on the final code, all within the bounds [measured] |
| ST-SKC-C | A weapon with the blessing, hits go on at 8 stacks | Exact below 8, then `~N` from each hit; up to 5 s too high on an enemy that is not staggered | Passed in part | older: `ba04a1b` 2026-12-23; `38833b4` 2026-12-27 | 88 of 88 renewals had their hit; on a Crusher too high 28 % of the time, by up to 2.5 s, with pushes alone 2.9 [measured, client's rules]. In the mission only as an icon, without its stacks: the one end in view came when it was due [measured, recording] |
| ST-THS-H | Thunderstrike to 8 stacks and 2 more | As Skullcrusher | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Values right on `306816e`. 797 frames of the time on the final code, all within the bounds [measured] |
| ST-THS-C | A weapon with the blessing, hits go on at 8 stacks | As Skullcrusher | Passed in part | older: `ba04a1b` 2026-12-23 | The same hits and figures as ST-SKC-C, by a weapon with both blessings |
| ST-EMP-H | Empyric Shock to 5 stacks and 2 more | 34 % at 5; more hits start the 10 s again | Passed | older: `306816e` 2026-12-12; `d016d17` 2026-12-27 | Values right on `306816e`. 1,616 frames of the time on the final code, all within the bounds [measured] |
| ST-EMP-C | A Psyker's quick staff attacks | Exact below 5, then `~N` from each quick attack | Passed in part | older: `ba04a1b` 2026-12-22 | 11 of 11 renewals had their hit, with one staff [measured, client's rules] |
| ST-ELC-H | Two shocks added, then a Psyker's lightning | An icon without text while any of them is active | Passed in part | older: `306816e` 2026-12-12 | Right with added effects [runtime]. A Psyker's own lightning was not tried |
| ST-ELC-C | Real sources: lightning, shock maul, Remote Detonation, whip | The icon follows the effect; no time | Not run | none | Not as such. The icon showed in the mission above enemies and on boss bars, its sources were not checked [measured, recording] |
| ST-WMF-H | Weapon Malfunction on a Gunner and a Rager | An icon on the Gunner only | Passed | older: `306816e` 2026-12-12 | As expected [runtime] |
| ST-WMF-C | A Skitarius jams gunners' weapons | The icon follows the effect | Not run | none | Never run, and not seen in the mission |
| ST-REG-H | The values Healthbars reads from the game after a fresh start | Equal to the tests' stored values; no warning | Passed | older: `306816e` 2026-12-12 | All 40 sources of that build equal [runtime] |
| ST-NIC-H | Healthbars and boss bars of enemies without effects | No icon, no text, no placeholder | Passed in part | older: `306816e` 2026-12-12, `017dbe2` 2026-12-13 | Right [runtime]. Healthbars above enemies have no such slots any more; only the boss bars' part is left |

### ISS: the GitHub issues

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| ISS-252-1 | #252: 26.10.24 with icons shown, one mod reload | The game crashes as reported | Passed | 26.10.24 2026-12-11 | Crashed half a second later: `refcount == 0` for one of the icon packages [runtime] |
| ISS-252-2 | #252: 10 reloads with every kind of icon on screen | No crash, every icon back, one reference of Healthbars' own to each package | Passed in part | older: `f902fb5` 2026-12-20; `d016d17` 2026-12-27 | **3** reloads, not 10, with 8 Ragers and 3 boss bars: no crash, all 154 icons back, one reference to each of the six packages [runtime, screenshots]. Open: seven more, and the icons of Stagger and Weapon Malfunction. 10 reloads with two effects on `f902fb5` |
| ISS-252-3 | #252: 5 reloads with three boss bars | No crash, icons back on every bar | Merged into ISS-252-2 | older: `017dbe2` 2026-12-13 | 6 reloads, no crash, references steady [runtime] |
| ISS-252-4 | #252: package references after loading, reloads, off and on, and a mission | Exactly one of Healthbars' own to each package; none let go | Passed in part | `d016d17` 2026-12-27 | One each after loading, after three reloads, while off and on again [runtime]. Open: after a mission |
| ISS-252-5 | #252: Healthbars off and on | Icons drawn again; no package loaded or let go | Merged into LC-10 | older: `f902fb5` 2026-12-20 | Icons back [runtime]; packages not read |
| ISS-252-6 | #252: update from 26.10.24, restart, 2 reloads | Reloads are safe; the changelog asks for the restart | Not run | none | Not as written. Every session began with a restart on new files, and reloads after it were fine (LC-11) |
| ISS-252-7 | #252: Healthbars first and last in the load order | As ISS-252-2 | Not applicable | none | The order can't matter: Healthbars takes its own references whatever loads before it [inferred] |
| ISS-157-1 | #157: every time as host, through build-up, renewal, pause and end | Off by no more than the bounds set before; never `0` or blank | Passed | `d016d17` 2026-12-27 | Eleven effects, 0 failures: 58,522 frames with a number, 31,369 of them judged against the real end, 0.15 s too low to 1.09 s too high; `?` only while held still [measured] |
| ISS-157-2 | #157: every time as a client, with a second player's effects and a join in progress | Exact, `~N` or `?` as the README says | Needs a second player | older: `ba04a1b` 2026-12-22 to 23 | 388 of 390 renewals had their hit [measured, client's rules]. Delay, a second player and a join: never tested |
| ISS-157-3 | #157: read what the documents say about a client's times | They explain `12`, `~12` and `?`, and how far off a time can be | Passed | `cc00795` 2026-12-26 | README and compatibility report hold it all (read) |
| ISS-159-1 | #159: `Time (s)` for Bleed, Burn, Toxin and Warpfire, and its options | As ISS-157-1 and ISS-157-2; defaults unchanged | Merged into ISS-157-1 | older: `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Times and options right as host [measured; runtime, screenshots] |
| ISS-158-1 | #158: **Outlined numbers** in all values and colors, on healthbars and boss bars, at 1080p and HUD scale 50 % | Numbers readable, the colors behind them still told apart; a change shows at once | Passed in part | older: `2a888e5` 2026-12-24, `cc4e706` 2026-12-25; `d016d17` 2026-12-27 | All three values right at 1440p on the older builds [runtime, screenshots]. At 1080p and 50 %, on `d016d17`: `Full edge` on healthbars and four boss bars, `Soft shadow` on healthbars, each behind its number [runtime, screenshots]. Open: `Soft shadow` on boss bars there, and numbers over fire and gas |
| ISS-158-2 | #158: numbers of one to four characters at sizes 14 to 24 | None breaks into two lines | Passed in part | older: `2a888e5` 2026-12-24; `d016d17` 2026-12-27 | 14, 16, 21 and 24 right at 100 %. At HUD scale 50 %: one digit at 24, two at 14, percentages [runtime, screenshots]. Open: two and more characters at large sizes there, and four at any |
| ISS-160-1 | #160: **Warn before effects end** off | Nothing of it runs, no draw call changes | Passed | older: `cc4e706` 2026-12-25, `dd04c7b` 2026-12-25 | 19 recordings and 4 logs byte-identical [measured, offline] |
| ISS-160-2 | #160: the warning for all five effects, on enemies and bosses, with renewals and kills; then a mission | The icon pulses in the last seconds and stops at a renewal or a death | Passed in part | older: `cc4e706` 2026-12-25; `38833b4` 2026-12-27 | Right as host [runtime; measured, recording]. As a client 20 warnings in the mission, 10 of Brittleness, 9 of Skullcrusher and 1 of Phosphor Burn: down to about 45 % brightness and back once a second, over at once at 7 renewals and 2 deaths [measured, recording]. One came too early, for Brittleness at its maximum, which fits a known issue in the README. Open as a client: Thunderstrike and Empyric Shock, which did not occur, and a renewal or a death during Phosphor Burn's warning, which was seen once and ran to its end |
| ISS-191-1 | #191: **Healthbar width (%)** at 100 | Everything drawn as before | Passed | older: `d02e67e` 2026-12-23 | 19 recordings and 4 logs byte-identical [measured, offline] |
| ISS-191-2 | #191: 50, 75, 100 and 150 %, with shields, texts, icons, boss bars and HUD scale 50 % | Only the width changes; what is longer goes on past the right end | Passed in part | older: `4b293a3` 2026-12-24; `d016d17` 2026-12-27 | At 100 %: 79, 121, 159 and 239 px where 80, 120, 160 and 240 are due. At HUD scale 50 % about 30 where 30 are due, with a shield [measured, screenshots]; 75 % kept over three HUD rebuilds [runtime]. Open: the slider on the page and a reset |
| ISS-191-3 | #191: an enemy's own width beside the general one | Each keeps its own; texts start at its own left end | Passed in part | older: `4b293a3` 2026-12-24 | Right at 100 and 150 % beside 50 % [runtime, screenshots]. Some switches back on: only in the tests |
| ISS-192-1 | #192: does the ray that looks for walls stop at other enemies? | An answer, written down | Passed | older: `7d05e3e` 2026-12-25 | Not at a Mauler: none of 74 rays [runtime]. Other enemies were not tried |
| ISS-192-2 | #192: the nearest healthbar on top, with a horde and with elites | No bar covers a nearer one, an icon or a number; no flicker | Passed in part | older: `7d05e3e` 2026-12-25; `d016d17` 2026-12-27 | With all texts on and five tags the order of eleven elites was right in all 262 readings [runtime]. Horde and elites right on `7d05e3e`, no bar over an icon or number in ten stills [measured, recording]. Open: a picture with damage numbers on that shows whether a healthbar covers one, as the readings only give the order |
| ISS-192-3 | #192: a test version of the fade | The maintainer decides | Passed | older: `7d05e3e` 2026-12-25 | They had it built, off by default. Kept as history |
| ISS-192-4 | #192: **Fade healthbars behind other enemies** off and at 40, 0 and 90 %; hits, tags, bosses; then a mission | Covered enemies fade within about a second; hit or tagged ones and bosses stay | Passed in part | older: `cbe70b4` 2026-12-26; `d016d17` 2026-12-27; `38833b4` 2026-12-27 | As host at 40 %: three hits and one tag on faded enemies, back after 0.31 and 0.40 s at most, none faded again within 3 s of a hit [measured]. A horde, and elites at 0, on `cbe70b4`. As a client at 40 %: 7 enemies followed frame by frame faded to 35 to 41 % in about 0.3 s, two that the tester hit were back in 0.3 s, and two beside them stayed faint; boss bars never faded [measured, recording]. Open: tags and a covered boss as a client, 90 % |
| ISS-370-1 | #370: **Boss healthbar numbering** `Off` | Nothing of it is hooked or drawn | Passed | `d49cedc` | 19 recordings and 4 logs byte-identical, four of them with two to seven bosses [measured, offline]. With `Roman` only the start of the bosses' names differs in those four |
| ISS-370-2 | #370: a tagged boss with `Roman` and `Greek`, near and far, in red, amber and magenta, on dark and bright ground, at HUD scale 100 and 50 % | The number is easy to read, as large as the skull and in its place, also in the first second | Passed in part | `d49cedc` 2026-12-27, `4d19273` 2026-12-27, `7c64ba2` 2026-12-28 | As a client in the second mission: `I` in red, in amber and in the orange of a passive Daemonhost, 2 to 36 m away, beside ordinary skulls. Easy to read, also in the first second; 55 to 57 px tall at full size, the skull 47, in the same place. Weak only in amber on yellow or golden ground and in red on magenta smoke, and at the edge of the screen a teammate's icon can cover it [measured, recording]. In the Psykhanium, in red on a dark background, 10 and 32 m away, Greek letters 49 units tall, Roman numerals 45, with the same lower edge and within 3 units of the middle [measured, screenshots]; the letters stand two units higher since. In the boss mission, 10 to 19 m away: `I` to `V` at HUD scale 100 % and `Α` to `Ε` at 50 %, in all three colors and beside skulls, each with its worked-out size and place [measured] and easy to read, but for a red `Α` on orange smoke and a magenta `Δ` on orange ground [runtime, screenshots]. Open: `II` to `V` and Greek letters in the first second and on bright ground |
| ISS-370-3 | #370, in a mission hosted with a solo-play mod: one boss, then three of a kind, each tagged; the second dies and another comes | `I`, then `I` to `III`, the same on bar and tag; the new one gets `II`, the others keep theirs | Passed | `d49cedc` 2026-12-27, `4d19273` 2026-12-27, `7c64ba2` 2026-12-28 | In the boss mission, with the digits: one Plague Ogryn, then three, each hit and tagged by the player, had `1`, then `1` to `3` on bar and tag. The player killed the `2`, the others kept theirs, and the next one got `2` on both [measured, recording]. As a client in the second mission: five bosses one after the other, each alone. Each was `I` on bar and tag from the first picture to the last, and the next one was `I` again. Three stayed on their empty bars for 3.4 to 4.6 s after their death and kept `I` and their name [measured, recording]. In the Psykhanium, with bars shown by the test tool: `I` to `III` on bar and tag; the second was taken away, a new one got `II`, the others kept theirs [runtime]. The rules hold in 490,000 random steps against a model, with the game's own code for bars and tags [measured, offline] |
| ISS-370-4 | #370: a boss tagged before its first damage | The skull on the tag changes to the number when the bar comes | Passed | `d49cedc` 2026-12-27, `4d19273` 2026-12-27 | As a client in the second mission: two bosses that get their bar with the first damage were tagged by a teammate before it. The skull, and once the game's amber icon, changed to `I` in the same picture in which the bar came, at 54 pictures a second, and the entry animation went on without a restart [measured, recording]. On a tag of the player, in the Psykhanium: the skull, and `II` in the frame in which the test tool showed the bar [runtime]. Right offline on the tags of all classes [measured, offline] |
| ISS-370-5 | #370: six bosses, with `Roman` and `Greek`, and one of the Twins; bars that move while a boss dies | The sixth has the skull on both with `Roman` and `Ζ` with `Greek`; the boss that lost its bar keeps its number and has it again with its next bar; no bar shows another boss's number | Passed in part | `d49cedc` 2026-12-27, `4d19273` 2026-12-27, `7c64ba2` 2026-12-28 | With seven bosses in the Psykhanium, all with a bar through another mod: the sixth and seventh had the skull with `Roman`, `Ζ` and `Η` with `Greek` (on the bars as boxes then, ISS-370-8). When the second was taken away, the others kept theirs [runtime]. As a client in the second mission, with single bosses only: three dead ones kept their own name and number on the bar, and each new one had its own from the first picture, even where the rest of the bar still showed the last boss for one picture [measured, recording]. In the boss mission both Twins had `2` and `3` beside an Ogryn's `1`, with full shields. With five bosses a Beast of Nurgle died: its empty bar kept its number and name for 3.3 s and moved meanwhile [measured, recording]. Only in the one frame in which the bars moved up did each still show the number and name of the boss that stood there before, very likely because of UIThrottle (ISS-370-9) [measured; inferred]. All of it right offline, also with 12 and 26 bars [measured, offline]. Open: a lost bar, and a boss that gets its bar while a dead one's is still there |
| ISS-370-6 | #370: up to four tags on one boss, from different classes; the first one ends; the boss tagged again; tags on an ordinary enemy and on a passive Daemonhost without a bar | Only the first shows the number, then the next one, and a new tag the same number; arrow, distance, colors and entry animation as without Healthbars; the other two have the game's icons | Passed | `d49cedc` 2026-12-27, `4d19273` 2026-12-27, `7c64ba2` 2026-12-28 | As a client in the second mission, about 25 tags on bosses: with two tags on one boss only the first had `I`, and it passed on twice, once after one picture without a number. New and amber tags had `I` too, and a passive Daemonhost had the game's eye until its bar came. Arrow, distance and entry animation were as on ordinary enemies, which kept the game's icons [measured, recording]. The same with two tags in the Psykhanium [runtime]. In the boss mission, with three and with four tags in red, amber and magenta on one boss, only the first had the number. When it ended, the second had it, and a new tag got the game's icon; a Rager's tag kept the skull [measured; runtime, screenshots]. Offline a numbered tag draws the same as another one but for its picture [measured, offline] |
| ISS-370-7 | #370: with bars and tags there, `Greek`, `Off` and `Roman`; Healthbars off and on; a rebuilt HUD; death and spectating; one mod reload | The change shows at once, the game's skull and icon come back, and every boss keeps its number | Passed in part | `d49cedc` 2026-12-27, `7c64ba2` 2026-12-28 | The setting, and Healthbars off and on: right on three bars and four tags, nothing left on the tags [runtime]. In the boss mission, with a Plague Ogryn and the Twins: after a rebuilt HUD all bars were back one frame later; the player's death, spectating and the rescue changed no number, and new tags had the right one each time [measured, recording]. All of it right offline [measured, offline]. Open: a reload |
| ISS-370-8 | #370: `Greek` in each of the game's languages, in the bosses' names and in the name of the option on the options page; long names in Japanese, Russian and German with both | Letters and no boxes; no new line break and no new overlap | Passed in part | `4d19273` 2026-12-27 | In the Psykhanium, with the second font: no boxes; the letters on two and on six bars, `Α` to `Ζ` among them, were readable [runtime, screenshots]. None of the 24 is missing, with the fonts of an English game to which another mod adds some, and with the lists for English, Russian, Japanese, Korean and both kinds of Chinese [measured]. Offline the font is in the list of every kind of language [measured, offline]. Without it, on `d49cedc`, most were boxes. Open: the game itself in another language, the name of the option on the options page, long names |
| ISS-370-9 | #370: together with NumericUI's hidden tag skull, UIThrottle, Recolor Boss Health Bars and Literal Blight Marks | No error; bar and tag agree where both can be seen | Passed | `d49cedc` 2026-12-27, `4d19273` 2026-12-27, `7c64ba2` 2026-12-28 | In the boss mission all four ran together, with up to five bosses: bar and tag agreed in every frame but one, Recolor's color was on every name, no error [measured; runtime, screenshots]. In that one frame the bars had just moved up and still had the numbers and names from before, so one bar showed `4` and its tag `5`: UIThrottle had left out the bars' update [measured; inferred]. With NumericUI's **Show tag skull** off, the red tags had neither skull nor number, and amber and magenta ones kept their number [measured; runtime, screenshots]. As a client in the second mission with NumericUI, UIThrottle 1.6 and Literal Blight Marks loaded: bar and tag agreed on five bosses, no error [measured, recording; runtime]. UIThrottle was set to 30 updates a second for the boss bars. Very likely for that reason a new bar showed the last boss's effect icons for one picture, twice [measured, recording; inferred]. The number was right even then. In the Psykhanium with the same three and up to seven bosses: right, no error [runtime]. NumericUI's option and up to 26 bars are right offline [measured, offline] |
| ISS-370-10 | #370: a mission as a client with two or more bosses and teammates who tag, and a second one right after it; if it comes about, one joined while a boss has its bar | As ISS-370-3 to ISS-370-6; the second starts with `I` again; no error or warning in the log | Passed in part | `4d19273` 2026-12-27 | The second mission: five bosses one after the other, about 25 tags by teammates and the tester, all with the right number once the boss had its bar. No error or warning of Healthbars in the log [measured, recording; runtime]. Open: two or more bosses at once, a second mission right after it that starts with `I` again, joining while a boss has its bar |
| ISS-370-11 | #370: the digits as the default: two and then eight bosses with a tag each, near and far, one of the tags aimed at; then `Roman`, `Greek`, `Off` and the digits again | `1` to `8`. On the bar the skull and right after it the digit, without a space but not touching; on the tag the digit alone, at least as large as the skull, in its place and clear of the distance text. Bar and tag change at once and together | Passed | `7c64ba2` 2026-12-28 | Right on two and on eight bosses, 13 to about 27 m away. On the bars 1.3 to 3.9 px lie between skull and digit; on the tags the digits were 47 to 58 px tall, the skull is 47 at its full size, and 4 to 6 px were free above the distance on two aimed tags [measured, screenshots, letter widths from the game]. The styles changed at once, in 731 frames without a wrong one [measured]. Before the run the row asked for one to eight bosses and for every change between the four values. Four of these twelve changes ran; the others are right offline [measured, offline]. Seven and eight needed another mod, as the game shows six bars at once |

### PF: cost

µs a frame of Healthbars' own work, as host. More in the [performance report](healthbars-performance-report.md).

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| PF-01 | No enemies | Next to nothing | Passed in part | `d016d17` 2026-12-27 | 5 µs, healthbars only, 0 KB [measured]. Open: the same with every feature on |
| PF-02 | 8 idle enemies, healthbars only | At most 30 µs a frame | Passed | `d016d17` 2026-12-27 | 7 µs [measured], as on `f902fb5` |
| PF-03 | 30 idle enemies | At most 100 µs | Passed | `d016d17` 2026-12-27 | 9 µs [measured]; 10 on `f902fb5` |
| PF-04 | 80 idle enemies | At most 250 µs and 75 % below 26.10.24 | Passed | `d016d17` 2026-12-27 | 12 µs [measured], 99.8 % below 6,129 [inferred from measured] |
| PF-05 | 150 enemies | No more per healthbar than with 80 | Failed (accepted) | `d016d17` 2026-12-27 | **3.71 µs per visible healthbar, 2.86 with 80; at most 5 % more was allowed** [measured]. 556.5 µs in all, 16.5 idle. Offline the work per healthbar does not grow [measured, offline]. Accepted on 2026-12-27 |
| PF-06 | 80 enemies all in view, then half of them out of view | Healthbars that are not drawn cost less | Passed in part | older: `f902fb5` 2026-12-20 | All in view: 218 µs (R-03) [measured]. Half out of view: not measured, and no claim rests on it |
| PF-07 | Each feature by itself with 30 enemies | Its cost is known; off costs nothing; `Time (s)` at most 2 µs | Failed (accepted) | older: `2a888e5` 2026-12-24, `cc4e706` 2026-12-25, `cbe70b4` 2026-12-26; `d016d17` 2026-12-27 | **`Time (s)` with seven DoTs: 111.2 µs** [measured], accepted on 2026-12-27. The 37.2 accepted on 2026-12-22 were too low (see [Counts](#counts)). The outlines, the warning and the fade are measured; the order on top only with 80: 8 µs [measured] |
| PF-08 | 80 enemies with everything on; 10 minutes of combat | Below 26.10.24; no growth in memory | Passed in part | `d016d17` 2026-12-27 | Standing enemies, half a minute: 2,621 µs, 0 KB a frame [measured], less than 26.10.24's healthbars alone (5,936) [inferred from measured]. Open: the 10 minutes of combat |
| PF-09 | 200 attacking Poxwalkers for 3 minutes | No error; the slowest frames no worse than with 26.10.24 | Not run | none | Never run. At most 35 enemies attacked at once in a test |
| PF-10 | 30 enemies with 12 effects each, renewed every 2 s | The work is spread over the frames, no spikes | Passed in part | older: `306816e` 2026-12-12 | Slowest update 666 µs instead of 1,152 [measured]. Nothing left to compare |
| PF-11 | 30 enemies come at once and go, 20 times | Peaks known; everything back to its size before | Passed | `d016d17` 2026-12-27 | Unhurt enemies, so no healthbar on the screen: 17 µs median, 38 in the slowest 1 %, 122 at most; slowest frame 15.4 ms [measured]; no enemy left in a table, no widget more than before [runtime]. 26.10.24 was never timed here |
| PF-12 | 15 minutes of continuous combat; a whole mission | Memory does not rise | Merged into MEM-01 | none | Never measured |
| PF-13 | A Havoc-like fight: 193 enemies, everything on, 5 minutes | No error; no new pauses for memory clean-up | Passed in part | `d016d17` 2026-12-27 | Only a stand-in: 150 standing Ragers, half a minute: 4,853 µs in frames of 14.9 ms, no error, the longest clean-up 4.1 ms [measured]. Not compared with Healthbars off (2.7 ms at most with 80 enemies). The mission was a Havoc one without a Healthbars error (MP-02), but nothing was measured in it. Open: a fight like that, measured |
| PF-14 | Five missions in a row, ten changes of place | Cost and memory at the end as at the start | Merged into MEM-01 | none | Never measured |
| PF-15 | The cost before and after 10 reloads | The same | Not run | none | Not measured. After each reload there was one element, nothing twice (LC-11) |
| PF-16 | Private mission as a client: ten minutes measured | Its cost per healthbar; no error | Needs a second player | none | Never measured. The test tool may only run in a private mission |
| PF-17 | 0, 1, 2 and 6 bosses with 12 effects each | Healthbars writes only what changed; bounds set before | Passed | older: `017dbe2` 2026-12-13; `d016d17` 2026-12-27 | Again with 1, 2 and 6 bosses: nothing written while nothing changed; the boss bars take 200, 351 and 882.5 µs, the game's part included [measured]. The bounds were only checked on `017dbe2` |
| PF-18 | Two ways to draw the healthbars, and a lightweight mod as reference | The choice follows the rule set before | Passed in part | 26.10.24 2026-12-11; #352 2026-12-11 | Chosen: an own HUD element [measured]. The reference mod was never measured; nothing else is left |

### MEM: memory and packages

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| MEM-01 | Memory after each of five missions, read in the Mourningstar | No rise | Not run | none | Not measured. There is one reading from before the mission, but the game crashed on the way back, before the second (see [The mission](#the-mission)) |
| MEM-02 | 100 times 10 Ragers come and go or die | No dead enemy in any table | Passed | older: `f902fb5` 2026-12-20; `d016d17` 2026-12-27 | The 100 rounds on `f902fb5`. On the final code 8 times 80 and 20 times 30 that come and go, and twice ten that die of Bleed: nobody left in any table [runtime]; 0.004 KB kept per enemy [measured]. The fade was off meanwhile, so its own tables were not tested |
| MEM-03 | The game's own list of world markers after 100 cycles and a mission | Nothing of Healthbars in it | Passed in part | older: `f902fb5` 2026-12-20 | Right as host [runtime]. Healthbars makes no world markers any more, so nothing is left to test |
| MEM-04 | Package references after loading, 10 reloads, off and on, 3 changes of place | One of Healthbars' own to each package, no growth | Merged into ISS-252-4 | older: `017dbe2` 2026-12-13, `b1048ed` 2026-12-21, `2a888e5` 2026-12-24 | Right after loading, and steady over 6 reloads with fewer packages [runtime] |
| MEM-05 | What Healthbars still holds after a HUD rebuild, a death and a mission's end | No old HUD element | Passed in part | `d016d17` 2026-12-27 | After three HUD rebuilds: detached, no enemy kept, then on the new HUD only. After a fourth, which followed the planned error: new data on the new HUD [runtime]. Open: after a death and a mission's end |
| MEM-06 | 6 bosses killed one by one | What was kept for a boss goes with it | Passed | older: `017dbe2` 2026-12-13 | Nothing left 5 s after the last one [runtime] |

### CMP: other mods, old settings

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| CMP-01 | **Show Stagger** on without Animation Events, as host and as a client | Works as host; an icon without a time as a client | Passed | `d49cedc` 2026-12-27, `4d19273` 2026-12-27 | As a client: the second mission, without the other mod. The icon showed on healthbars and boss bars, always without a time, and the log has no error or warning of Healthbars [measured, recording; runtime]. As host: ST-STG-H, on `d49cedc` without the other mod. How well the icon fits the staggers is in ST-STG-C |
| CMP-02 | The same with Animation Events | As a client the same icon; Healthbars registers nothing with the other mod | Passed in part | older: `38833b4` 2026-12-27 | In the mission the icon came without a time (ST-STG-C), and neither mod logged an error [measured, recording; runtime]. Its events then came from Animation Events. Open: both mods together since Healthbars has its own listener |
| CMP-03 | The options page with DMF alone | Every setting with title, tooltip and icon | Not run | none | Not as one check. Every screenshot of the page was taken so (FT-27, FT-28), but not the recording of CMP-04 |
| CMP-04 | The options page with Alf's DMF Extensions | The same settings in the right tabs | Passed | `7c64ba2` 2026-12-28 | With version 3.2.0 and its tabs on: all 379 rows of the three tabs, headings included, are there in the right order with the saved values [measured, recording], see [the sessions](#the-sessions-that-ran). No error [runtime]. The page was only looked at |
| CMP-05 | Recolor Boss Health Bars: 1 to 12 bosses | Every bar shows its own icons; Recolor's own overlaps only | Passed in part | older: `62f7b5d` 2026-12-16 | 1 to 6 and 12 bosses right [runtime, screenshots]. The marks sit 7 lower since, checked offline |
| CMP-06 | Boss bars without Recolor | The game's layout, bars 3 to 6 with icons | Merged into FT-12 | none | The normal case: FT-12 to FT-15 |
| CMP-07 | 30 enemies at 30 and 60 fps without UIThrottle | The reference for CMP-08 | Merged into CMP-08 | none | No result of its own |
| CMP-08 | The same with UIThrottle at its defaults | No error, no lag; cost compared | Not run | none | Never measured. UIThrottle leaves Healthbars' element alone [source]; it was loaded in ten public missions without an error |
| CMP-09 | NumericUI: 1, 2, 3 and 6 bosses, and a HUD rebuild | Its numbers and Healthbars' icons side by side on every bar; right after the rebuild | Passed in part | older: `62f7b5d` 2026-12-16 | Right [runtime, screenshots]. One distance changed since, checked offline |
| CMP-10 | BossHealthFix: 3 of 6 bosses die within 2 s | Icons follow the bosses it keeps; no error | Not run | none | Never run in the game. The tests remove a boss as it does [measured, offline] |
| CMP-11 | Every setting of 26.10.24 changed, then the new version started | Every value kept | Not run | none | Not as written. A script compared all settings [measured, offline]; a real settings file went through every build and only gained new entries [runtime] |
| CMP-12 | Settings from before the per-enemy switches | Turned into today's as 26.10.24 does it | Merged into UT-06 | none | - |
| CMP-13 | UIThrottle: 1, 3 and 6 bosses, bars that change places | Icons follow at once; no error | Passed in part | older: `62f7b5d` 2026-12-16; `7c64ba2` 2026-12-28 | 1, 3 and 6 bosses right with version 1.5 [runtime, measured]. Bars that change places: in the boss mission, with 1.6, their numbers followed, but for one frame that UIThrottle left out [measured; inferred]; the icons were not compared |
| CMP-14 | Literal Blight Marks: 1 to 6 bosses with marks, a reload | Its lines below the name, clear of the icons | Passed in part | older: `62f7b5d` 2026-12-16; `38833b4` 2026-12-27; `7c64ba2` 2026-12-28 | Passed with version 1.1.1 [runtime, measured]. The marks moved since. With 1.1.2 two bosses at once were right in the mission, three times (MP-07). For about 2.5 s there were three bars, one of them of a boss that was already dead; the third lay on the objective text, as the README says [measured, recording]. In the boss mission up to five living bosses were right with 1.1.2, but without marks, and only their numbers were checked [measured]. Marks on more than two living bosses with 1.1.2 only offline |

### R: the new drawing of the healthbars

Since 2026-12-20 Healthbars draws the healthbars with its own HUD element instead of the game's world markers. These rows compared the two ("Path R" in the long version); seven of them had a half that can't run any more, as the old drawing is gone.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| R-00 | The game's drawing calls timed by the test tool | Every call has a cost; nothing left out | Passed | older: `b3a3e78` 2026-12-17 | For example 2.2 to 2.3 µs for the text of a number [measured] |
| R-00b | The same for icons and texts of the indicators | As R-00, near the model's values | Passed | older: `1d94c6a` 2026-12-19 | For example 0.28 µs for an icon, 2.9 for a two-digit number [measured] |
| R-01 | The old and the new drawing switched in a fight, five times | One healthbar per enemy after each switch | Not applicable | none | The switch and the old drawing were removed on 2026-12-20 (`ca4ac56`) |
| R-02 | Healthbars at the edges of the screen, at other resolutions, screen shapes, zoom and upscaling | Shown, hidden and placed as the world markers did | Passed in part | older: `8ea556e` 2026-12-12 | 969,978 checks agree with the engine at 2560x1440 [measured]. No wide screen, zoom or upscaling |
| R-03 | 80 healthbars forced on screen, healthbars only | At most 250 µs a frame; no memory allocated | Passed | `d016d17` 2026-12-27 | 229 µs, median 0 KB; 227.5 and 235 later in the session [measured]. 218 on `f902fb5` |
| R-04 | Private mission as a client: ten minutes with the test tool listening | No error; healthbars follow all damage; the delay between a hit's report and the health change | Needs a second player | none | Never run. The counter for the delay was never built |
| R-05 | UIThrottle at 30, 60 and 144 fps, 30 Ragers in combat | Healthbars follow every frame | Merged into CMP-08 | none | Never run |
| R-06 | A Rager behind a pillar, hit by a DoT, a grenade, a bot; looks around the pillar | No healthbar through the wall; it fades within 0.1 s | Passed in part | older: `f902fb5` 2026-12-20 | Right for own hits, a grenade and a DoT [runtime, measured]. A bot's hit was not tried |
| R-07 | Kills with 0 and 2 s of display, each with and without the DPS report | No flash on a one-hit kill; else as before | Merged into FT-16 | older: `f902fb5` 2026-12-20 | Two of the four combinations right [runtime]; the tests have all four |
| R-08 | Shields as host and as a client | As FT-10 | Passed in part | older: `f902fb5` 2026-12-20; `38833b4` 2026-12-27 | Right as host (FT-10) [runtime, measured]. As a client in the mission: a blow halved a Vanguard's line while its health stayed, and a Bulwark had no line [measured, recording]. Open: a healthbar that comes with a blocked hit, as a client |
| R-09 | The Psykhanium's modes | As FT-18 | Merged into FT-18 | older: `f902fb5` 2026-12-20 | As FT-18 |
| R-10 | 100 cycles of enemies, then 10 reloads | Exactly the living enemies are tracked; one element after each reload | Merged into MEM-02 | older: `f902fb5` 2026-12-20 | Right [runtime]; the reading after the last kill is missing. Reloads: LC-11 |
| R-11 | Damage or healing that the game does not report | The healthbar follows within about 0.2 s | Not run | none | Never run in the game; right in the tests [measured, offline] |
| R-12 | The HUD hidden by the tactical overlay and the menu in a fight | Timers stand still; hits taken meanwhile show afterwards | Passed in part | older: `f902fb5` 2026-12-20 | Right as host, five times [runtime, measured]. Not as a client |
| R-13 | A new HUD after a rescue, a cinematic, a mission's end and a rebuild | One element per HUD, nothing held from the old one | Merged into LC-06 | older: `f902fb5` 2026-12-20 | Right for rebuilds and a rescue as host [runtime]. No cinematic |
| R-14 | Private mission: die, watch for 60 s, get rescued | No healthbars while watching, back afterwards | Merged into LC-04 | older: `f902fb5` 2026-12-20 | Right as host [runtime]. As a client 38 s without a healthbar in a recording, no rescue [not counted] |
| R-15 | Screenshots of healthbars at 1440p and at 1080p with HUD scale 75 % | The same as with the world markers | Passed in part | older: `f902fb5` 2026-12-20 | Both sizes agree within 1 px [measured, screenshots]. The old drawing is gone, nothing left to compare |
| R-16 | All texts, compared with the world markers | The same colors, sizes, merging and places | Passed in part | older: `1d94c6a` 2026-12-19, `f902fb5` 2026-12-20; `8010269` 2026-12-27 | The same [measured, recording]. The old drawing is gone; the texts' new settings are FT-28. On purpose the texts sit elsewhere below a HUD scale of 100 % since `38833b4`, and numbers run out while their enemy is out of view since `8010269`, right in the game with nine of them [runtime, measured] |
| R-17 | 80 enemies with all texts, no indicators | A number's own part at most 1.3 µs (first 0.5); nothing when off | Passed | older: `b3a3e78` 2026-12-17; `d016d17` 2026-12-27 | 1,097 µs with 176 texts [measured]; a number's own part 0.89 [inferred from measured]. Off, no text is drawn [measured] |
| R-17b | The same after halving the work per text | A number's own part at most 0.5 µs | Failed (accepted) | older: `1d94c6a` 2026-12-19 | **1.0 to 1.1 µs** [inferred from measured]. The maintainer accepted it on 2026-12-19. On the final code 0.89 (R-17) |
| R-18 | As a client: colors and merging of damage numbers | Yellow for the head, orange for critical, white else; hits within 0.2 s merge | Passed | older: `f902fb5` 2026-12-20; `38833b4` 2026-12-27 | Right as host, 1,311 numbers [runtime]. As a client in the mission: five of the tester's own hits had the right color; in 7 bursts hits within 0.2 s became one number and later ones a new one; a critical hit and the hit after it always had their own [measured, recording]. A number takes the color of its last hit, so a yellow one can turn white, as with the game's own numbers |
| R-19 | Memory per frame with all texts; settings changed in a fight | 0 KB; each change shows at once | Passed in part | older: `b3a3e78` 2026-12-17; `d016d17` 2026-12-27 | 0 KB, the median, with 80 enemies and 176 texts; six switches off and on, each seen 0.3 s later [measured, runtime]. Open: a death in such a run, **Show DPS report** |
| R-20 | 80 Ragers without effects, indicators on and off | The indicators add at most 16.4 µs (first set at about 10, raised after a miss) | Passed | `d016d17` 2026-12-27 | 15 µs [measured], as on `f463c54` |
| R-21 | The cost of icons and their texts against the world markers | At most half per icon with its text; a text's own part at most 0.95 µs (first 0.5) | Passed | older: `a7da46b` 2026-12-19 | About a third: 1.0 against 3.3 µs; a text's own part 0.53 [inferred from measured] |
| R-22 | 80 Ragers with six DoTs, both ways to draw; **Show DOT numbers only** | The same picture at less cost | Passed in part | older: `1d94c6a` 2026-12-19, `a7da46b` 2026-12-19 | Right: 1,703 against 4,737 µs in all with numbers only [measured]. The old drawing is gone |
| R-23 | 80 Ragers that show their healthbar through debuffs alone | Healthbar, label and icons. When the last effect ends, its icon goes; healthbar and label stay in full for 5 s more and then fade once | Passed in part | older: `1d94c6a` 2026-12-19; `8010269` 2026-12-27 | Passed as a whole then [measured, recording], by the old rule: healthbar and label faded as the effects ended, jumped back and faded again after the 5 s. The rule here is that of `ede91ee`. In the game it was right with one Rager with Bleed and one with Brittleness: in full for 4.98 and 5.00 s more, then one fade [runtime, measured]. Not with 80, and the label not looked at |
| R-24 | Indicators off one by one | What is off costs nothing | Passed | older: `fd96d37` 2026-12-21 | With all off no work, and the time of the healthbars alone [measured] |
| R-25 | Memory per frame with six debuffs; every switch | 0 KB; each switch shows at once | Passed in part | older: `1d94c6a` 2026-12-19, `fd96d37` 2026-12-21, `f463c54` 2026-12-22 | Passed as a whole on `1d94c6a`, the automated part again later [runtime, measured]. The sliders by hand not since |
| R-26 | Screenshots of the icons at 1440p and at 1080p with HUD scale 75 % | The same as with the world markers | Passed in part | older: `1d94c6a` 2026-12-19, `f902fb5` 2026-12-20 | The same [measured, screenshots]. The old drawing is gone. Below a HUD scale of 100 % the rows above a label sit higher on purpose since `38833b4` |
| R-27 | `Time (s)` on 80 enemies: six debuffs, seven DoTs, also by a client's rules | At most 2.5 µs more per look at an enemy as host, 3.4 by a client's rules | Failed (accepted) | older: `f463c54` 2026-12-22 | **10.8 and 27.6 µs with seven DoTs** [measured]; six debuffs passed. Accepted on 2026-12-22. Not measured again with 80 enemies. With DoTs the real difference is larger, for the reason given for PF-07 [inferred] |

### UT: unit tests (offline)

All [measured, offline] with the game's code of 1.14.3. The tests of the listener for stagger animations came after `8010269` and have no row: 22 in `test_stagger.lua`, and `test_lifecycle.lua` has 22 since, not 23. The 45 tests of the boss numbers in `test_boss_numbers.lua` have none either.

| ID | What is done | Right when | Status | Build | Evidence |
|---|---|---|---|---|---|
| UT-01 | `test_load.lua`: every file loads | Files, texts, options, hooks and the HUD element as designed | Passed | `8010269` 2026-12-27 | 12 tests |
| UT-02 | `check_globals.lua` | No global read or written outside a list; two of LuaJIT's limits kept | Passed | `8010269` 2026-12-27 | ok |
| UT-03 | `test_settings.lua`: settings against those of 26.10.24 | Each keeps its id, type, default, values and range; every one has a text | Passed | `8010269` 2026-12-27 | 30 tests |
| UT-04 | Three offline fights: every draw call recorded and compared with the build before | Identical where nothing visible should change | Passed | `8010269` 2026-12-27 | Against `38833b4`, at a HUD scale of 100 %: the recording with healthbars alone and the 4 logs identical. The other 18 recordings differ only by the two changes made after the mission: the old code with both rules added by hand gives the same files |
| UT-05 | `test_packages.lua`: package references over several loads | One of Healthbars' own to each of six packages; a reload takes none and lets none go | Passed | `8010269` 2026-12-27 | 5 tests |
| UT-06 | Settings saved by 26.10.24 and by older versions | Changed exactly as 26.10.24 changes them | Passed | `8010269` 2026-12-27 | `test_settings.lua`. The same 128 combinations gave the same results with 26.10.24's own files |
| UT-07 | A changed setting, a reset, turning on, a change of place | Each empties the settings cache | Passed | `8010269` 2026-12-27 | `test_settings.lua` |
| UT-08 | `test_hooks.lua`, `test_lifecycle.lua`: features and the mod off and on | Each optional hook once, active only while needed; attack reports are never hooked | Passed | `8010269` 2026-12-27 | 5 and 23 tests |
| UT-09 | `test_status.lua`, `test_status_parity.lua`: which effects count for which icon | Each effect listed, in 26.10.24's order; Sanctification never as Burn | Passed | `8010269` 2026-12-27 | 82 and 39 tests |
| UT-10 | `test_status.lua`: values worked out by hand | For example 15, 38 and 85 % increased damage taken | Passed | `8010269` 2026-12-27 | Among the 82 |
| UT-11 | `test_status.lua`: reading the effects | Each effect read once per look; nothing allocated; icons rewritten only on a change | Passed | `8010269` 2026-12-27 | Among the 82 |
| UT-12 | `test_status.lua`: times in random fights as host and as a client, against a model from the game's code | Every text equals the model; never `0` | Passed | `8010269` 2026-12-27 | Among the 82 |
| UT-13 | `test_layout.lua`: places of the icons for every set of effects | Two rows of eight, debuffs first, bosses in their rows | Passed | `8010269` 2026-12-27 | 33 tests |
| UT-14 | `test_records.lua`, `test_r_parity.lua`: damage and DPS | Never above maximum health; the DPS clock from first damage to death | Passed | `8010269` 2026-12-27 | 94 and 41 tests |
| UT-15 | `test_status.lua`: the texts of numbers | As the game would write them; no new text per frame | Passed | `8010269` 2026-12-27 | Among the 82 |
| UT-16 | `test_status.lua`: a field of the game's effects is missing | Another way to read it, or only the icons that need it go; one line in the log | Passed | `8010269` 2026-12-27 | Among the 82 |
| UT-17 | `test_audit.lua` and `audit_buffs.lua`: the game's effects that Healthbars does not show | Each is reviewed; every place that renews a time is known | Passed in part | `8010269` 2026-12-27 | 13 tests on 1.14.3: 41 shown, 108 others reviewed. Its mode for the running game was never used |
| UT-18 | The warning before effects end | On only for the five effects and known times, only in the last seconds | Passed | `8010269` 2026-12-27 | Tests in nine of the files |
| UT-19 | `test_draw.lua` and others: the nearest healthbar on top | Every farther healthbar lies below; no swap at equal distances | Passed | `8010269` 2026-12-27 | 85 tests in `test_draw.lua` |
| UT-20 | `test_settings.lua`: texts in 12 languages, enemies' names | Every new setting has all 12; no internal id as a name | Passed in part | `8010269` 2026-12-27 | Among the 30. A change of the language is not tested |
| UT-21 | `test_bench.lua`: the test tool itself | It measures what it should and removes itself | Passed | `8010269` 2026-12-27 | 80 tests; two of them fail in a checkout with Windows line endings |
| UT-22 | `test_lifecycle.lua`: HUDs, off and on, reloads, spectating | One element per HUD; nothing left behind | Passed | `8010269` 2026-12-27 | 23 tests |
| UT-23 | `test_records.lua`: which enemies are tracked, health, reports, deaths | As designed, as host and as a client | Passed | `8010269` 2026-12-27 | 94 tests |
| UT-24 | `test_r_parity.lua`: one scripted fight, old and new drawing | Equal in every frame, with the two rules made after the mission put into the old drawing too | Passed | `8010269` 2026-12-27 | 41 tests |
| UT-25 | `test_sight.lua`: line of sight | The game's own filter; at most 8 first rays a frame; late answers ignored | Passed | `8010269` 2026-12-27 | 20 tests |
| UT-26 | `test_draw.lua`: every draw call against the old drawing | Equal but for the differences meant | Passed | `8010269` 2026-12-27 | 85 tests |
| UT-27 | `test_element.lua`: the HUD element | It comes and goes with the HUD and holds nothing of an old one | Passed | `8010269` 2026-12-27 | 64 tests |
| UT-28 | `test_alloc.lua`: 1,000 frames each of steady and of busy fights | No memory allocated | Passed | `8010269` 2026-12-27 | 28 tests |
| UT-29 | `test_compare.lua`: the comparison tool | It finds differences in size, color, place and presence, and nothing else | Passed | `8010269` 2026-12-27 | 26 tests |
| UT-30 | `test_status.lua`: values against the game's own templates | Equal | Passed | `8010269` 2026-12-27 | Among the 82, on 1.14.3 |
| UT-31 | `test_boss.lua`: the icons on the game's own boss HUD | Every bar shows its own boss's icons in every frame, with other mods' ways too | Passed | `8010269` 2026-12-27 | 92 tests |
| UT-32 | `test_renewals.lua`: which hits renew which effect | As in the game's code; no other hit counts | Passed | `8010269` 2026-12-27 | 14 tests |
| UT-33 | `test_cover.lua`: the fade behind other enemies | Fades at 75 % covered, back below 40 %; nothing runs when off | Passed | `8010269` 2026-12-27 | 49 tests |
| UT-34 | `test_texts.lua`: size, color, animation and limit of the texts | As designed at every size and HUD scale; at the defaults and a HUD scale of 100 % as before | Passed | `8010269` 2026-12-27 | 26 tests |

## The session with a second player

One private mission of about 35 minutes, on the released version. It has no date. The second player needs no mods and no knowledge of Healthbars.

A private mission runs on Fatshark's server, so **both players are clients** [source]. As host nothing more is needed: there the values come from the game itself, and the final session covered them.

**Before it**

- Both are in one strike team; a private mission can't be started alone [source].
- Both bring something that burns and something with Skullcrusher, for example a flamer and a blessed maul. A Sister Novitiate with Sanctification, a Psyker with Enfeeble or a Skitarius would answer more `-C` rows.
- A difficulty with Crushers that both can hold easily.
- The tester turns on: damage numbers, DPS report, label (**Armour type**), the fade, the warning, `Time (s)` wherever it exists, **Show ~**, and **Show Stagger**, without the mod Animation Events. Own settings are copied first.
- The test tool only listens: it measures and counts, and changes nothing. The tester records a video.

**The steps** (their order can change; most begin with a call)

| # | Min | The tester | The second player | Right when | Rows |
|---|---:|---|---|---|---|
| 1 | 4 | Starts the mission, looks at the first enemies | Joins the strike team | Healthbars from the first damage on, no debug display | LC-09 |
| 2 | 12 | Plays; for one minute only watches; once holds the tactical overlay for 3 s in a fight. The tool measures ten minutes | Plays; in that minute fights elites, some of them behind others | Colors fit the hits; healthbars follow everybody's damage; a covered enemy that only the other player hits stays faded; the cost per healthbar is known | R-04, PF-16; again MP-02, MP-03, MP-05, FT-06, R-08, R-12, R-18, ISS-160-2, ISS-192-4, ST-STG-C, CMP-01 |
| 3 | 5 | Finds a Crusher; watches first, then burns and hammers it too; says "stop" and looks until every icon is gone. Twice, if possible | Burns and hammers it alone for ten seconds, goes on when the tester joins, stops at "stop" | One icon per effect with the stacks of both; `~` numbers start again with the hits of either and end at `1`, never `0` | MP-04, ISS-157-2; `-C` rows of Burn, Skullcrusher, Brittleness |
| 4 | 5 | Dies, watches the other one for 60 s, is rescued, fights on | Helps only once the tester is dead; fights in view; then frees them | No healthbars above enemies while watching; after the rescue at once, also on enemies that came meanwhile; no false kill numbers | LC-04, R-14, LC-13 |
| 5 | 6 | Leaves the mission in a fight, up to the main menu, and takes the offer to reconnect | Keeps one big enemy burning and alive meanwhile | Healthbars with the damage so far; effects from before show `?` until a stack or hit comes, then `~` | MP-08, ISS-157-2, LC-07 |
| 6 | 3 | Ends the mission, goes back to the Mourningstar | The same | No error; memory noted | LC-07, MEM-01 |
| any | | If two bosses come at once: a screenshot | Keeps them alive for a minute | Each bar shows its own boss's icons | again MP-07 |

That the main menu offers to reconnect while the other player is still in the mission is read in the game's code, not tried [expected]. If it does not, the second player invites the tester from inside the mission.

**What stays open even then:** the server's own times beside the shown ones, which a client can't read. That would take a second player who hosts with the test tool, through a mod that lets others join a local game; it was never tried.

**Afterwards** the settings are put back and compared, the log is read, and the results go into the rows, without anybody's name.
