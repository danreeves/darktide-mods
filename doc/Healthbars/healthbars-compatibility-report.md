# Healthbars: compatibility report

What the overhauled Healthbars relies on in Darktide, in the Darktide Mod Framework (DMF) and in other mods, how that was checked, and what is still open. Written on 2026-12-26 for Darktide 1.14.3, with the results of the final session, the mission, a session with two additions and a second mission with them, all of 2026-12-27, and of three runs on 2026-12-28: a look at the digits of the boss numbers, the options page with Alf's DMF Extensions, and a mission hosted for the boss numbers (the boss mission). This is the short report.

The [long version](https://github.com/danreeves/darktide-mods/blob/cc00795/doc/Healthbars/healthbars-compatibility-report.md) has the reasoning, the places in the source and the history of each step. **Section numbers in tests and commit messages, such as "compatibility report 8.9", mean the long version.** Parts of it are out of date, above all 3.4 (it calls the fix for #252 untested), 8.9 (an older Literal Blight Marks) and the tables in 9.2 and 9.3. Where the two differ, this one counts. Its sections: 2, 8.8 and 9 the final code; 3 the crash #252; 4 damage and DPS; 5 Darktide 1.14; 6 the tracked effects; 7 times; 8 other mods.

Other documents: the [README](README.md) for players, the [performance report](healthbars-performance-report.md), the [regression tests](healthbars-regression-tests.md) (IDs such as LC-11 are rows there) and the [modernization plan](healthbars-modernization-plan.md).

- **Host:** the computer that runs the game's rules. That is yours in the Psykhanium and in a game you host. In missions on Fatshark's servers, private ones too, it is the server, and your game is a **client**: it only knows what the server tells it.
- **Final code:** `8010269` on the branch `healthbars-modernization`, with the safety switch described below. The final session ran on `d016d17`, the mission on `38833b4`. Three changes lie between the session and the final code:
  - `38833b4` gives the texts above enemies more room below a HUD scale of 100 %. At 100 % every recorded draw call is identical, and a frame costs no more [measured, offline; source].
  - `ede91ee` lets a healthbar fade only when its time is over.
  - `8010269` lets damage numbers run out while their enemy is out of view. The last two change nothing else that is drawn [measured, offline].
- **After the final code** came two more changes. No result from the final session or the mission covers them. Both ran on 2026-12-27, on `d49cedc` in the Psykhanium as host and on `4d19273` in a second mission as a client, each time with about 70 other mods and without an error of Healthbars in the log [runtime]:
  - Healthbars' own listener for stagger animations (see [Other mods](#other-mods)). With **Show Stagger** off, the default, nothing is hooked for it, and every recorded draw call is identical [measured, offline].
  - The numbers of the boss bars and of the enemy tags on bosses (see [Boss numbers](#boss-numbers-370)). With **Boss healthbar numbering** `Off` every recorded draw call is identical; with `Roman`, the default then, only the start of the bosses' names differs [measured, offline; the recordings have no enemy tags]. The second font for the Greek letters on the bars came later, with `4d19273`. A look in the Psykhanium showed letters and no boxes [runtime, screenshots]. The digits `1` to `8` came on 2026-12-28, as a third style and the new default. They were right the same day in the Psykhanium, and as host in the boss mission with up to five bosses at once [measured; runtime, screenshots].
- **The results of the session and the mission** hold for the final code, apart from the last two changes and, at HUD scale 50 %, the places of the texts and of the icons above the label. This report counts them for it.
- **The last two changes in the game:** right in a look on the final code, with three Ragers. Each healthbar stayed in full for 5 s after its last effect or hit and then faded once, and nine damage numbers had run out by the time the player looked back [runtime, measured].
- **Labels:** [source] read in the code; [runtime] seen in the running game; [measured] measured in the game or in a recording; [measured, offline] by a test or script outside the game; [inferred] follows from the code, not observed; [expected] not checked.
- **The final session** ran on 2026-12-27 in the Psykhanium as host, with only DMF, Healthbars and LuaExec.
- **The mission** ran on the same day: a Havoc mission as a client, about 23 minutes, recorded, with Animation Events and about 70 other mods, frame generation on. The log has no error and no warning of Healthbars [runtime]. On the way back to the Mourningstar the game crashed: the tester left the session with another mod's key while the level was still loading; only the game's own code was on the stack [runtime]. "The mission" always means this one.
- **The second mission** ran on the same day on `4d19273`: a public mission as a client, challenge 5 and resistance 5, about 28 minutes, 27 of them recorded, with about 70 other mods but without Animation Events, frame generation on. **Show Stagger** was on and the numbering `Roman`; damage numbers, DPS report and info label were off. The log has no error and no warning of Healthbars [runtime].

## In short

| Topic | State |
|---|---|
| Darktide 1.14.3 | Every game function that Healthbars hooks is there, with the parameters it uses [source] |
| Crash on a mod reload (#252) | Reproduced on 26.10.24 and fixed: at least 24 reloads without a crash, three of them on the final code [runtime] |
| Boss health bars 3 to 6 and Sanctification, new in 1.14 | Supported. Sanctification never counts as Burn [source; measured, offline; runtime] |
| Settings of 26.10.24 | All kept, with the same meaning [measured, offline] |
| Times on a client | Known, or an estimate with `~`, or `?`. Never compared with a server's own values, and no test with two players has run |

## Supported versions

- **Darktide 1.14.3** (Steam build 27321032). Earlier builds of this work also ran on 1.14.2 (27237733); none of the six script files that 1.14.3 changed holds anything Healthbars relies on [source]. 1.14.1 and older were only read in the source.
- **DMF from August 2026** (commit `ec8d04f5`, 2026-08-19), which brought the color setting. An older DMF does not load Healthbars at all [source].

## The final code

**How it draws.** 26.10.24 put its healthbars on the game's world markers, the system behind pings and objective icons. The final code draws them in one HUD element of its own, which DMF adds to the player's HUD in missions and in the Psykhanium. If DMF cannot create it, one warning says so and there are no healthbars above enemies. The indicators on boss health bars are widgets in the game's own boss element.

### Hooks

Fourteen, where 26.10.24 had nine. Only one runs in every frame. Healthbars learns of hits from the game's own list of attack reports, without a hook [source].

| Hooked | Runs | DMF catches an error |
|---|---|---|
| `HudElementBossHealth.update` | Every frame; returns at once without a boss bar | yes |
| `HudElementBossHealth.event_boss_hud_update_dynamic_bar_anchors` | When the game adds one of the boss bars 3 to 6 | yes |
| `HudElementBossHealth.event_boss_encounter_start` | When a boss's bar starts, and again for each boss in a new HUD; only once **Boss healthbar numbering** has been on in a mission | yes |
| `HudElementBossHealth.destroy`, `HudElementWorldMarkers.init` and `.destroy` | Once per HUD | yes |
| `HealthExtension.init`, `HuskHealthExtension.init` | Once per unit with health, on a host or a client | yes |
| `BtStaggerAction.enter` and `.leave` | Each stagger, on a host; only once **Show Stagger** has been on | yes |
| `AnimationSystem.rpc_minion_anim_event` | Each animation event of an enemy, on a client; only once **Show Stagger** has been on, and only while the game has the lookup it needs (see below) | yes |
| `HudElementWorldMarkers.event_add_world_marker_unit` | Each marker on a unit; keeps the Psykhanium's own healthbars off the enemies Healthbars draws, and puts a boss's number on a new tag | no |
| The definitions file of the boss bars | When a script loads it, also while Healthbars is off | no |
| DMF's `update_mod_options_visibility` | When the options page opens or changes; hides switches that have no effect | no |

### Errors and the safety switch

The game calls a HUD element's `update` and `draw` without protection, so an error there, for example after a game patch, would stop the game [inferred]. The old markers had the same risk. Now:

- Each of the two runs in one protected call per frame, not one per enemy. Together they cost 0.005 microseconds a frame and no memory [measured]. The element's start in a new HUD is protected as well.
- After an error the healthbars above enemies are off until the next HUD: a respawn or the next mission. One error message appears as a notification, in the chat and in the log (DMF's default), and the log also gets the call stack. Boss bars keep their indicators.
- An error was planted at every line that runs in the update and draw of a simulated fight, about 6,800 runs as host and 2,600 as a client. Each time the next HUD drew exactly what it draws without an error before it [measured, offline; the script is not in the repository, the cases it found are unit tests].
- **In the game** one error was caused on purpose in the drawing, in the final session. The game went on, the healthbars were gone, one message and the call stack came, and the boss bar kept its indicators. A new enemy and a changed setting did no harm meanwhile. After a HUD rebuild the healthbars were back, without a second message [runtime].
- In the Psykhanium the game's own healthbars stay away meanwhile. They come back when Healthbars is turned off [measured, offline].
- Still unprotected [source]: the three hooks marked "no", three small event functions (an enemy's death, a new HUD, the result of a line-of-sight ray), the element's clean-up when a HUD ends, the two functions that draw the dark edge and the outlines on boss bars, which the game's own boss element calls, and the two small functions that choose the icon of a numbered tag, which the game calls when it draws the tag. The function that moves a boss's name has its own protection.

### Game fields that are not a public interface

There is no general check. What happens if a patch renames one [source, unless labelled]:

| Fields | Without them |
|---|---|
| Buffs: lists, stacks, durations, ticks | Checked. The public method is used where there is one, else only what needs the field turns off, mostly with one log line |
| The list of attack reports | Checked. Healthbars looks at every enemy's health twice as often instead, with one warning. A renamed field inside a report is not noticed |
| The boss element: bars, targets, positions | Partly checked. No indicators or no move, without a log line |
| The skull in front of a boss's name | Checked. The name stays as the game wrote it, while the tag still shows the number. No log line |
| The game's list of fonts for the bosses' names | Checked, and whether the game still has the second font. Without either, most Greek letters on the bars are boxes. No log line |
| Enemy tags: the markers' list, their unit and data, the icon passes, the mark of the first tag | Checked. The tag keeps the game's icon; without the mark every tag of a boss shows its number. No log line |
| The boss extension, `boss_system` | No boss gets a number. No log line |
| The health system's list of units | Enemies that are there before the HUD get no healthbar, new ones do. No log line |
| The world markers' lists | In the Psykhanium the game's healthbars are not taken away or given back. No log line |
| The list of the player's enemies | No fade behind other enemies, with one warning |
| Renderer, camera, health and the game's healthbar animation, used in every frame | The safety switch acts. Tests break the camera and the health [measured, offline], not each field |
| The engine's lookup of an animation event's number, `Unit.index_by_animation_event`, which the game's own scripts don't use | Checked once **Show Stagger** is on. No **Stagger** icon as a client, with one warning. As host nothing changes |
| The names of the icons | Only those of the boss numbers are checked, once each: a number whose icon is missing keeps the skull on bar and tag. For the others the engine stops the game over an icon it does not have [inferred]. 26.10.24 had this risk too |

### Reload, rebuilt HUD, enemies that are gone

- **One clean-up** serves a mod reload and turning Healthbars off: it removes the element and its events, hides the boss indicators, puts moved names, marks and bars back, gives numbered names and tags the game's skull and icon again, and in the Psykhanium gives enemies the game's healthbars back [source]. Two things stay in the game's boss bar definitions until it restarts, without an effect on the screen.
- **In the game as host,** on 2026-12-20: 13 reloads with one element and one healthbar per enemy after each, off and on again, and HUDs rebuilt in a fight that kept each enemy's damage, also the way some other mods rebuild them (LC-11, LC-10, LC-06) [runtime]. **On the final code,** on 2026-12-27: 3 reloads, 3 HUDs rebuilt with 8 enemies and 6 boss bars, off and on again, all with the same result, and one reference of its own to each package at every reading [runtime]. While Healthbars is off one hook stays on on purpose, the one for the options page [source].
- **Deleted objects.** Healthbars uses an enemy's health extension only while the game says that the enemy and its health are alive, and fetches buffs again for every look. A boss bar can outlive its boss, so it tests for the deleted object first [source]. As host an enemy that died in the frame of a HUD rebuild, 90 removals (and 1,240 on the final code), and two deaths with spectating and a rescue gave no error (LC-05, MEM-02, R-14) [runtime]. No such test has run as a client.
- **Memory over reloads** was not measured. DMF issue 67 lists ways in which a reload keeps old mods in memory; Healthbars removes its event listener, and its HUD class holds no reference to the mod [source].

### Settings of 26.10.24

- **All kept.** A script compared the options of both versions: every old setting has the same name, type, default, range and step, and every old choice is still there. The step that converts settings from before 26.08.21 is unchanged and gave 26.10.24's result in 128 cases [measured, offline].
- **New:** 24 settings, and two for each enemy. DMF saves their defaults at the first start. The indicators and the enemies only got groups and headings on the page.
- **What changes for a player who touches nothing:** Sanctification; **Warn before effects end**; indicators on boss bars 3 to 6; a number after the skull on every boss bar and in place of the icon on the first enemy tag of its boss, with a single boss too; the names and grudge marks of the top boss bars under the bar; boss bars that make room for the Expedition compass; the nearest enemy's healthbar on top; times that count to the real end; more room for the texts above enemies below a HUD scale of 100 %; a healthbar that stays steady when the last effect on the enemy ends; damage numbers that also run out while you look away. Everything else that is new starts at the old look.
- The maintainer's own settings went through the builds of this work, and each first start only added new ones [runtime]. A separate test that starts the final code on saved settings of 26.10.24 has not run (CMP-11).

## The crash on a mod reload (#252)

**Cause.** The HUD keeps a material for every icon it has drawn, even after the icon is gone. On a reload DMF releases the packages that every mod declares and loads them again some frames later. If nobody else holds such a package, the game unloads it while the HUD still uses a material from it, and the engine stops the game [source; runtime].

**Fix** (from pull request #361). Healthbars takes one reference of its own to each package, once per game session, and never lets go of it:

| Package | Needed for |
|---|---|
| `player_weapon` | Stagger |
| `inventory_background_view` | Nine icons, Bleed, Burn and Brittleness among them, and the Roman numerals of the boss numbers |
| `character_appearance_view` | Chordclaw Bleed |
| `material_sets/circumstances` | Phosphor Burn, Warpfire, Toxin, Weapon Malfunction [inferred] |
| `world_markers`, not declared in `Healthbars.mod` | Sanctification |
| `player_compass`, not declared in `Healthbars.mod` | The soft shadow of **Outlined numbers**, and the digits and Greek letters of the boss numbers |

**Evidence,** with only DMF, Healthbars and LuaExec loaded (the mod through which the [test tool](../../tests/Healthbars/bench/README.md) runs in the game) unless named:

| Reloads | Result |
|---|---|
| 26.10.24, one on 2026-12-11 (ISS-252-1) | The crash, about half a second later. The effects had ended before, so an icon does not have to be on the screen [runtime] |
| With the fix: 2 on 2026-12-12, 6 with three boss bars on 2026-12-13, 13 on 2026-12-20 | No crash [runtime] |
| With all six packages, on the final code: 3 on 2026-12-27, with 8 enemies and 3 boss bars that showed every kind of icon but Stagger and Weapon Malfunction | No crash, every icon back, no white square [runtime, screenshots]. The test (ISS-252-2) asks for ten |
| With other mods, Radar among them, or straight from 26.10.24 to this version | Not run as a test |

**Restart the game once after updating.** The first reload still releases what 26.10.24 had declared, so it can crash one last time [source; expected]. Every mod that draws icons from packages it only declares can crash this way; it happened once with Radar during this work [runtime]. DMF issue 65 describes it, and DMF pull request 66, open since 2026-12-07, would fix it for all mods by keeping the old references until every mod has loaded again. It was read, not run. Healthbars works with and without it [source].

## What Darktide 1.14 changed

### Boss health bars

The game now shows up to six bars instead of two and makes bars 3 to 6 only when they are needed; 26.10.24 showed no indicators on them. It also moved the boss's name above the bar, right where the indicators are, and put the grudge marks (the names of a boss's special traits) in its old place. Healthbars gives the new bars their own widgets, and while its indicators are on it moves things as follows (pixels at 1080p and HUD scale 100 %) [source]:

| What | Where |
|---|---|
| Name of a top bar | 8 below the bar's centre instead of 48 above it; the grudge marks follow 10 below its text |
| The two rows of indicators | 61 and 32 above the centre, 15.5 higher over a captain's Toughness bar |
| Bars 3 and 4, under a top bar with 0, 1, 2 or 3 marks | 12, 32, 49 or 66 lower |
| The whole display, with both DoTs and debuffs turned on | 58 lower under the Expedition compass (73 with a captain), 41 lower under the "Awaiting Rescue" banner (57 with a captain) |

This ran as host on 2026-12-15 and 2026-12-16 with one to six bosses [runtime]. Afterwards the marks, and bars 3 and 4 with them, moved 7 pixels lower. The final code showed one to four bosses with up to three marks, a captain and an objective's bar among them, at the places above, with nothing covered [runtime, screenshots]. Not run with these places: a captain on bar 3. On a client two bosses at once were seen three times in the mission: each bar had its own boss's icons, also after one of the two had died [measured, recording].

### Boss numbers (#370)

With **Boss healthbar numbering** at `Numbers`, the default, at `Roman` or at `Greek` a boss's number stands on its bar and on its enemy tag. In the Psykhanium, on `d49cedc`, `Roman` and `Greek` were right in every step, with up to seven bosses whose bars the test tool showed. Only the Greek letters on the bars were mostly boxes (see below). In 2,307 frames no two bars had the same number, and in two single frames a bar and its tag differed [runtime, measured]. The digits were right there on `7c64ba2`, with up to eight bosses, and in 4,754 frames no bar differed from its tag [runtime, measured].

**In the boss mission,** on `7c64ba2`, hosted with a solo-play mod, two to five bosses were there at once. No bar had a wrong number in 12,357 frames and no tag in 11,123. In one more frame the bars had just moved up and still showed the numbers and names from before (see UIThrottle under [Other mods](#other-mods)) [measured]. A killed boss's number went to the next one, on bar and tag. A dead Beast of Nurgle kept its own on its empty bar for 3.3 s, also after the bar had moved. The Twins had theirs beside an Ogryn's. A rebuilt HUD, the player's death, the HUD of the dead and the rescue changed none. With three and four tags on one boss only the first had it, and it passed on to the next [measured, recording]. The [regression tests](healthbars-regression-tests.md#the-boss-mission) have the parts.

In the second mission, as a client on `4d19273`, five bosses came one after the other, a captain and the final boss among them. Each was `I` on its bar from the first picture to the last, and on its first tag while it had a bar, with about 25 tags by teammates and the tester. The one exception is a single picture in which no tag had the number (see UIThrottle under [Other mods](#other-mods)). Three were tagged before they had a bar, a passive Daemonhost among them: each time the tag changed to `I` in the same picture in which the bar came. Three dead bosses kept number and name until their empty bars went, 3.4 to 4.6 s later [measured, recording].

**Not run in the game:** two or more bosses at once as a client, a boss that loses its bar to a Twin, one that gets its bar while a dead one's is still there, and a reload.

What follows is [source; measured, offline] unless labeled: the unit tests run the game's own boss element and its enemy tags, with stand-ins for the engine.

- **The number** belongs to the boss, not to a bar. It is the lowest free one when the boss gets a bar, and it stays through a changed order of the bars, a bar lost to one of the Twins, a rebuilt HUD, spectating, a mod reload and Healthbars off and on. It counts only while the unit has its boss extension, so an enemy that gets a gone boss's unit has none. 490,000 random steps against a simple model gave no missing, double or changed number of a living boss.
- **On the bar** a Roman numeral or a Greek letter takes the place of the skull, in the string that the game keeps for that bar. A digit comes right after the skull instead, as "3 Plague Ogryn" alone reads like three of them. Nothing else in that string changes. The boss's name elsewhere is untouched, so kill feeds and scoreboards don't show the number.
- **A dying boss's bar** can show another boss's name in the unmodded game, when the bars move during its death. With the numbers on, Healthbars writes the right name there. When they go off, it also gives the skull back to the bars that no boss has at that moment, as a dying boss's bar can move there later.
- **On the tag** the game's marker, its colors, sizes, entry animation, arrow and distance text stay. Only the picture is another one, taken from a field of Healthbars' own, and only on the first of up to four tags. A digit stands there alone, without the skull. So a passive Daemonhost that has a bar shows its number and not the game's eye; the color still tells it. The three kinds of enemy tags need no code of their own. No tag leaves a material behind.
- **The pictures** are the scanner's digits 1 to 8, the game's presets 21 to 25 and the scanner's Greek letters 01 to 24. There is no preset for VI and no digit 9. The scanner's pictures are small and sit off the middle of their square, the digits at the lower right and the letters at the upper left. So each of the two styles has a size and place of its own, worked out from a picture of the digits beside the letters. The square of a digit is 112 units wide and moved by -21 and -18, that of a letter 98 and moved by 13 and 7 (right and down), where the game's icon has 64. Both then end less than a unit below the skull, just above the distance text. For the letters that is two units higher than before 2026-12-28, when one could touch this text on a tag you aim at, from about 30 m on. Now a letter reaches it by at most a quarter of a unit, from about 48 m on, and a digit stays just clear [measured, offline]. In two pictures from the game 4 to 6 px were free between an aimed digit and its distance, at 2560x1440 [measured, screenshots].
- **Where the digits are.** 1 and 2 were looked up in the package `player_compass`. That 3 to 8 are in it too follows from the game's compass, which draws them all and loads this package [inferred]. In the Psykhanium all eight were drawn, with about 70 other mods loaded [runtime, screenshots]. If one is missing, that boss keeps the skull.
- **The pictures in the game.** Those of `Roman` and `Greek`, 29 in all, were there [runtime], and at 10 and 32 m the numbers were easy to read: Greek letters 49 units tall and Roman numerals 45, with the same lower edge and within 3 units of the middle [measured, screenshots]. In the second mission `I` was easy to read from 2 to 36 m, also in the first second: 55 to 57 px tall at full size, where the skull has 47, in the same place. It was weak only in amber on yellow or golden ground and in red on magenta smoke, and the color is the game's. At the edge of the screen a teammate's icon can lie on it [measured, recording]. In the boss mission every measured number that was drawn on a tag had the size and place meant for its style: the digits from 1 to 19 m away, `I` to `V` and, at HUD scale 50 %, `Α` to `Ε` from 10 to 19 m, in red, amber and magenta and beside skulls [measured]. They were easy to read, but for a red `Α` on orange smoke and a magenta `Δ` on orange ground, both at 50 %. With several tags on one boss the next tag's icon can lie on an upper corner of the number, as the game puts them close together [runtime, screenshots].
- **The font of the Greek letters on the bar.** The names are in the game's font `machine_medium`, which has only Delta and Omega of the 24 capitals [measured]. A missing one shows as a box: in the Psykhanium, on 2026-12-27, `Α`, `Β`, `Γ`, `Ε` and `Ζ` did [runtime, screenshots]. With the game's fonts for Japanese, Korean and both kinds of Chinese at least 21 are missing too [measured]. For Russian the game itself adds the font `proxima_nova_bold`, which has all 24 and needs no package [source; measured]. With `Greek` Healthbars now adds it in every language, before the last font of the game's list, that of its symbols. `Off`, the other two styles, Healthbars off and a reload take it out again. The game fills the list anew when it loads a language's fonts, and so can a mod that adds fonts. So Healthbars looks again at each start of a boss's bar, at each changed setting and in each new HUD; until then the letters can be boxes. A mod that gives the names another font has its own list, which Healthbars leaves alone [source]. **Every text in `machine_medium` shares this list,** the game's and other mods' alike; only characters that the fonts before it lack can change, from a box to a letter [inferred]. **In the game** it was right on `4d19273`, in the Psykhanium: the letters on two and on six bars, `Α` to `Ζ` among them, were readable, without a box [runtime, screenshots]. They are a bit wider and thinner than the name, as they come from another font. None of the 24 was missing, with the list as it was, in English with another mod that adds Chinese, Japanese and Korean fonts, and with the lists for English, Russian, Japanese, Korean and both kinds of Chinese [measured].
- **What a client knows** is enough: the start and the end of a boss's bar come through the same events as on a host [source].
- **What other players see.** Only the server starts a boss's bar, and it tells every player's game in the same order [source; that the messages also arrive in this order is inferred]. Each game counts for itself, so players with Healthbars usually have the same number for a boss. A boss that is alone from its start to its end is `1` for everyone. The numbers can differ in these cases [source]:
  - *A player joins, or comes back, during a fight.* Their game gets all running bars at once and counts them without gaps. Where the others see `2`, as `1` is dead, they see `1`. This is probably the most common case [inferred].
  - *A player turns the numbers or Healthbars on during a fight.* The same happens.
  - *Two bosses start at almost the same moment:* in one frame of the server, or in one frame of a player's game, for example after a hitch. The order is then each game's own. The same goes for a new boss that starts in the frame in which a dead one's bar ends.
  - *More than six bosses.* A boss that waits for a bar has no number yet. A rebuilt HUD, or a mod that shows more bars, can give it one earlier than in the other games.

  Once no boss with a number is left, everyone starts at `1` again. `3`, `III` and `Γ` are the same number, but with `Roman` a sixth boss has the skull where others see `6`.
- **More than six bosses:** if a boss is removed while it is alive and a waiting one takes its bar in that moment, the waiting one gets the next number and not the one that is about to be free. With `Roman` and six bars that is mostly a number above `V`, so this boss keeps the skull as long as it lives.
- **Not known:** how the digits, `II` to `V` and the Greek letters look on bright ground. How the Greek letters look with the game itself in another language, and whether the options page has them for the name of the option. Healthbars can't tell whether a font has a letter, so nothing falls back to the skull for a missing one.

### Sister Novitiate

- **Sanctification** has a new indicator (below).
- **Fear The God-Emperor** is in **Increased damage taken**: +15 % for monsters and captains. Within 10 m of the Icon of Purity it is +30 %, which only a host can know [source].
- The whip's shock and Brittleness, and the class's new sources of Burn, show in the indicators that were there already [source].
- The taunt, the blade-and-shield blessings, the maul's hit mass blessing and the double-tag marks are not shown: none is damage over time, Brittleness or more damage taken.

### Sanctification is never Burn

The game calls Sanctification `holy` and gives it the same keyword, `burning`, as Burn, Warpfire and Phosphor Burn [source]. A mod that looks for the keyword counts it as Burn. Healthbars looks for the names of the effects instead: Burn reads only the stacks of `flamer_assault`, Sanctification only those of `holy`, and both can be on one enemy at once [source]. 26.10.24 did not count it as Burn either; it did not show it at all [source].

| Evidence | |
|---|---|
| Every combination of the four burning effects with random stacks: each indicator shows exactly its own | [measured, offline] |
| 8 stacks of each on a Crusher and on a boss: two icons, each with `8`. With either one switched off only the other is left (FT-19) | [runtime, host] |
| A recorded mission: both at once on a monster's boss bar, each with its own number | [measured, recording, client] |

## Which effects are tracked

A script lists every effect in the game's files that is damage over time, Brittleness or more damage taken. At 1.14.3 the indicators read 41 of them. 108 more look alike; each was reviewed, and none is a player's debuff that an existing indicator should show and does not [measured, offline]:

| Not tracked | | Why |
|---|---|---|
| Buffs of players and allies, and effects that never reach an enemy | 81 | Nothing to show on an enemy |
| Enemies' own resistances and event marks, or never used | 11 | The indicators show what players put on an enemy |
| More damage of one kind only | 1 | **Increased damage taken** is one number for every hit; it would be wrong for the others |
| Damage over time without a decision yet | 15 | 8 are fire on the ground, such as a fire grenade's, 3 come from the Mortis Trials, 3 are never applied by name in the game's scripts, and 1 is what the game uses to clear enemies. They have no duration or no stacks, or belong to the ground, so how to show them is a design question |

- **Values, stack limits and durations come from the game's files at load.** An effect that a patch removes turns off only itself, with one log line [source]. A new one fails a test until somebody has looked at it. The script can miss effects that the game puts together in code; a second look at all loaded effects found no missing debuff [measured, offline].
- **In the game** every indicator showed the expected values as host, on 2026-12-12 and 2026-12-13, Sanctification on 2026-12-21 [runtime]. As a client they were not checked one by one. In the mission the stacks of Burn, Bleed and Sanctification, the time of Phosphor Burn and the percentages and colors of Brittleness followed the game's rules [measured, recording].

## Times on a host and on a client (#157, #159)

**Why a client cannot simply count.** The server tells a client about every new and every lost stack, but it sends no start time and no duration, and it does not say when an effect at its maximum is renewed [source]. The client's copy then runs out while the effect goes on. 26.10.24 showed nothing then. **What `Time (s)` shows now:** whole seconds until the effect is really gone, never `0`. `8` is known, `~8` an estimate, `?` not known.

| Effect | Lasts after the last stack | Then | Client; a host knows every time |
|---|---|---|---|
| Bleed | 1.5 s | one stack per 0.5 s | `~`, from its stacks |
| Chordclaw Bleed | 9.5 s | one per 0.375 s | `~`, at 18 stacks from the hits |
| Burn | 4 s | one per 0.5 s | `~`, from the hits |
| Phosphor Burn | 20 s | gone within 0.55 s | `~`, from the hits |
| Sanctification | 1 s | one per 1 s | `~`, from its stacks |
| Warpfire | 8 s | one per 0.75 s | `~`, from the hits |
| Toxin, until the last of four effects ends | 0.35 to 4 s | one per 0.35 or 0.5 s | `~`, from its stacks |
| Brittleness, until the first of its effects ends | 5, 8 or 20 s | all at once | Known until an effect at its maximum could end first, then `~` |
| Skullcrusher, Thunderstrike | 5 s | all at once | Known below 8 stacks, `~` at 8 |
| Empyric Shock | 10 s | all at once | Known below 5 stacks, `~` at 5 |
| Stagger | | | An icon without a time |

There is no time for **Melee damage taken**, **Weapon Malfunction** and **Electrocuted**, whose end a client cannot always know, or for **Increased damage taken**, one number for 17 effects.

**Known limit of Stagger:** as host its icon can stay on a Beast of Nurgle without a time, because the game counts a stagger there that this boss does not carry out; as in 26.10.24 [source]. It was seen in the final session [runtime, screenshots].

**Known gap of Stagger:** as a client the three kinds of Hounds show no icon for staggers of the types `electrocuted`, `blinding` and `sticky`. The game uses the same four animations when a hit only makes an enemy flinch (`impact_effect.lua:50-86`), so the animation doesn't tell which of the two it was [source].

**Known limit of Stagger as a client:** the icon can go before the stagger ends. Healthbars ends its estimate with the game's message for the end of a stagger, or before that when the enemy's animation changes, and after 5 s at the latest [source].

- *On the ground:* twice in the second mission it went while a thrown shield-bearer still lay there, once about 1 s after the throw [measured, recording]. Most likely the animation changes between flying, lying and getting up [inferred]. The rule was the same in the first mission.
- *After an explosion:* the game staggers most human-sized enemies for 6.3 to 6.4 s, a Rager for 5.5, a Poxwalker for 8.3 and a shield-bearer behind its shield for 8.1 [source], so the icon must end before that. One icon was gone 5.1 s after a throw, on an enemy that was still doubled over. That fits, but other hits lie in between [measured, recording].

**How renewals are counted.** The server reports every attack on a living enemy to every client, those of teammates and bots included [source]. So the hit that renews an effect starts its countdown again. For 13 effects Healthbars has rules that say which hits do that: by weapon, special ammunition, the attacker's talent, or a blessing on the weapon in their hand. An effect that outlasts its time, or that was there before you joined a mission in progress, shows `?` until the next hit or stack. Tests hold 1,448 places in the game's files on which this rests; a patch that changes one fails a test [measured, offline].

**Checked in the game** on 2026-12-22 and 2026-12-23: as host in the Psykhanium, with a client's rules forced on, each renewal the server would not report was compared with the hits Healthbars had counted. **388 of 390 matched** [measured]:

| Effect | Matched |
|---|---|
| Burn; Warpfire; Phosphor Burn | 55 of 57; 13 of 13; 22 of 22 |
| Skullcrusher; Thunderstrike; Empyric Shock | 88 of 88; 88 of 88; 11 of 11 |
| Brittleness from a flamer's blessing; an Ogryn's pushes; the Phosphor Blast Pistol | 62 of 62; 42 of 42; 7 of 7 |
| Chordclaw Bleed; Brittleness from the saw, a combat sword's special and the shotgun's special shell | Not played |

**How far off the numbers are,** rounding up included:

| | Result |
|---|---|
| Host, every effect but Stagger, 2026-12-21 and 2026-12-22 | At most 0.14 s low and 1.29 s high [measured] |
| The same on the final code, 2026-12-27, eleven effects | At most 0.15 s low and 1.09 s high, never `0` or blank, `?` only while the game held an effect still [measured] |
| A client's rules on the host | 0.11 s low to 1.55 s high; Skullcrusher and Thunderstrike up to 3.9 s high after a hit that renewed nothing [measured] |
| A real client, recorded missions of 2026-12-23 | Numbers count down by one a second, start again at hits and end at `1`; never `?` or `0` [measured, recording]. A recording cannot show whether a number was right in between |
| A real client, the mission of 2026-12-27 on `38833b4`: the end that Healthbars had worked out, by the start of its warning, against the end of the effect on a living enemy | Right within 0.1 s for Brittleness (twice) and Skullcrusher (once), about 0.4 s too late for Phosphor Burn (once). Brittleness at 16 stacks once lasted about 4 s longer than worked out, which fits the case below [measured, recording] |

**Known errors of an estimate,** the largest ones; sizes are [inferred] unless labelled. The icon goes when the effect ends, whatever the number said. The list for players is in the [README](README.md#known-issues).

| Case | The number is |
|---|---|
| Skullcrusher and Thunderstrike at 8 stacks: only hits on a staggered enemy renew them, which a client cannot see | Up to 5 s too high. On a Crusher under heavy attacks for 28 % of the time, by at most 2.5 s [measured] |
| Two flamers or staffs with different maximums on one enemy; an enemy that the flame only brushes | Burn up to 4 s, Warpfire up to 8 s too high; as much too low |
| Toxin renewed by its spread, by a cloud, or at 30 stacks | Up to 2.6 s too low |
| Bleed at 16 stacks; Sanctification at its maximum, or after 20 to 30 s of hits without a break | Up to 1.5 s; about 1 s too low |
| Brittleness at 16 stacks, beside a Veteran with Onslaught or kept up only by a Skitarius's electrocutions without a hit | Off by up to 5 s, then `?` |
| Warpfire at 31 stacks, renewed by the Psyker's talent that spreads it from dying elites and specials | Up to 8 s too low |
| Teammates' burns made longer by Mortis Trials boons or live events | Up to 6.4 s (Burn) and 12.8 s (Warpfire) too low |
| Boss bars while spectating; after a respawn until the next hit | Too low, or `?` |

## Damage, health and DPS

- **Health** is each enemy's own maximum. At a kill 26.10.24 used the standard maximum of its kind, so numbers and DPS were wrong for enemies with more or less, as in Havoc [source]. In the mission, a Havoc one, the reports of kills within a second showed exactly the enemy's raised health [measured, recording].
- **Damage numbers** show the health an enemy lost, from everyone. Hits within 0.2 s add up; a critical hit starts a new number. The colors come from the enemy's last hit on a host and from the attack reports on a client, and both were right (R-16, R-18) [measured, recording]. A number takes the color of its last hit, as the game's own do. Its 3 seconds also run while the enemy is out of view; in 26.10.24 they stood still there [source].
- **The DPS report** is all damage since Healthbars began to follow the enemy, divided by the time from the first damage to the death; at 1 s or less it is the damage itself. The time also runs while the enemy is out of view, which 26.10.24 left out. A 1.14 grudge mark can heal a boss, and the report then reads low [source].
- **Enemies that were hurt before** start from the damage they have. 26.10.24 could turn it into one huge number, for example after a respawn [source].
- **Texts at a small HUD scale.** Their letters follow the screen's resolution. Up to `d016d17` their places followed the HUD scale, as in 26.10.24 [source]. In the final session, at 1920x1080 and HUD scale 50 %, long damage numbers overlapped and the info label touched the healthbar [runtime]. Since `38833b4` the places of damage numbers, DPS report and label follow the letters: at every HUD scale the numbers have the room they have at 100 %, and the label stays clear of the healthbar [measured, offline]. The letters keep their size. A look at HUD scale 50 and 75 % showed the numbers as far apart as at 100 %, and the label clear of the healthbar [measured, screenshots].
- **The armour type** is that of the part last hit on a host, and always the body's on a client, which is not told where a hit landed [source]. In the mission it was right for about 20 kinds of enemies [measured, recording].
- **Increased damage taken** is (1 + all additions) x all multipliers, as in the game's own calculation. Rounding can make it differ by 1 % [source; measured, offline].

## Multiplayer

- **As host:** most tests, in the Psykhanium and in a few missions hosted with a solo-play mod, the boss mission among them, compared with the game's own values.
- **As a client:** about twenty public missions between 2026-12-23 and 2026-12-25, on earlier builds. The logs have no script error and no error or warning of Healthbars [runtime]. The recordings showed one mistake, Sanctification one second too high at its start, which was fixed and is right in a later one [measured, recording]. Nothing could be compared with the server.
- **The mission of 2026-12-27 on `38833b4`** had all displays, the fade and the warning on. It is the only evidence for damage numbers, DPS report, info label and the fade as a client. Damage numbers and healthbars agreed, also for teammates' hits and DoTs. The fade reached the opacity that was set within about 0.3 s, and enemies the tester hit came back as fast [measured, recording]. Not seen as a client: other sizes and colors of the texts, a tagged enemy that comes back from the fade.
- **The warning in that mission** began and stopped as built for Brittleness and Skullcrusher, and in the one case of Phosphor Burn. Once it came too early, for Brittleness at 16 stacks. Thunderstrike and Empyric Shock did not occur [measured, recording].
- **The second mission,** on `4d19273`, is the evidence for the boss numbers (see [Boss numbers](#boss-numbers-370)) and for Healthbars' own stagger listener as a client (see [Other mods](#other-mods)).
- **Never run:** two players in one test, a join in progress, a rescue as a client, and any measurement of the cost on a client. All of these need a second player: a private mission does not start alone, and nobody can join a game that a solo-play mod hosts [source].

## Other mods

None of these is needed. The versions are those that this report is about.

- **Animation Events** (Nexus mod 21). No longer needed and no longer used: a client gets the **Stagger** icon without it. Both can be installed, as Healthbars registers nothing with it and plays no animation on an enemy [source]. In the mission on `38833b4` the events still came from it: the icon never had a time, and where it was followed closely, it came with a visible stagger and went when the enemy recovered. It is an estimate from animations: one of 28 enemies with the icon stood upright, and that it ends after 5 s at the latest is not proven, as every new stagger starts it again [measured, recording; source]. In the second mission it was not installed, and the icon showed all the same. Both mods together have not run since Healthbars has its own listener.
- **Pull request #366 of this repository** brought the idea that Healthbars listens to the stagger animations itself. It was written for the released version, so the listener was built anew on 2026-12-27; the setting's tooltips are the pull request's. It differs mainly in three points [source]. No animation is played on an enemy to learn its number, as the game's program has a function for that which the game's own scripts don't use. Animations of a flinch don't count, so a teammate's ordinary hit no longer shows the icon. And it is hooked only once **Show Stagger** is on. It has unit tests, one of them with the staggers of every enemy of 1.14.3 [measured, offline]. In the Psykhanium that function was right for all 264 names asked, on five kinds of enemies, and played nothing. With messages fed in as a server sends them, the icon came and went within 0.1 s, and a flinch showed none [measured]. In the second mission, as a client, the icon was found in about 670 crops of healthbars and never had a number. Of 40 picked at random 30 fit a stagger and 10 couldn't be judged; of 25 healthbars without it 16 belonged to enemies that plainly were not staggered, and 9 couldn't be judged. Followed closely, it came within about 0.1 s, and its length fit the game's stagger times [measured, recording; source]. It can go too early (see [Times on a host and on a client](#times-on-a-host-and-on-a-client-157-159)).
- **Alf's DMF Extensions** 3.2.0. Shows the settings in tabs of its own. On 2026-12-28 all rows of the three tabs, headings included, were there in the right order, with the saved values and Healthbars' own colors for the icons in the lists, and the log had no error [measured, recording; runtime]. A changed setting, the reset of one tab and its own color picker were not tried. It was also loaded in both missions of 2026-12-27 and in the last look, without an error [runtime].
- **Recolor Boss Health Bars** 2.4. Ran together with 1 to 6 and with 12 bosses on 2026-12-16 [runtime], before the marks moved 7 pixels lower. From the fifth boss on, at its defaults, the names stay where the game puts them, and its lower lines have one row of indicators each. Under the Expedition compass its rightmost bar can reach the objective list [measured]. In the boss mission its color was on every name, the number included [measured; runtime, screenshots]. The bars stood where Literal Blight Marks puts them, so its own places were not seen there [measured, screenshots; source].
- **Literal Blight Marks** 1.1.2. Makes every boss bar after the second one itself, up to 12, in the size of the double bars [source]. With this rule in the tests' boss display every bar had its indicators, whichever mod ran first; the names are under the bars with up to four bosses and stay above from the fifth on; no error [measured, offline].
  - *In the game:* it was loaded in the public missions of 2026-12-23 to 2026-12-25 without an error [runtime]. In the mission on `38833b4` its bars were right with two bosses at once. For about 2.5 s there were three bars, one of them of a boss that was already dead; the third lay on the objective text, as its place is there [measured, recording]. The indicators of more than two living bosses were not checked with this version in the game. In the session with the boss numbers up to seven had their bars and numbers with it, without effects on them [runtime], in the second mission five, one at a time [measured, recording], and in the boss mission up to five at once, together with Recolor Boss Health Bars. Some indicators showed there on the bars of three and of five living bosses [runtime, recording], but only the numbers were checked [measured]. It put up to four bars in the top row there, and with three or more bosses the last one of that row lay on the objective text [runtime, screenshots].
  - *Version 1.1.1* ran together on 2026-12-16 [runtime]; the cause of its own error with three or more bosses is gone in 1.1.2 [source].
- **NumericUI** 26.12.22. Its numbers sit beside every boss bar, move with it and come back after a rebuilt HUD: run on 2026-12-16 with 26.12.09.1 [runtime]. Its boss bar code has changed only in comments since [source]. It has a switch for the skull of each kind of enemy tag. With one off, the icons of these tags have no size, and a boss's number there has none either [source; measured, offline]. In the boss mission the one for red tags was off for a part: they had neither skull nor number, while amber and magenta ones kept their number [measured; runtime, screenshots]. With all of them on, the tags showed their numbers in both missions with the boss numbers [measured, recording].
- **UIThrottle** 1.6. Updates HUD elements less often. For the boss bars it ran at 30 and at 3 updates a second, in version 1.5 [runtime]; what Healthbars relies on is the same in 1.6 [source]. The healthbars above enemies are marked as exempt from it [source]. It was loaded in ten public missions before 2026-12-27 and in both missions of that day, all as a client and without an error [runtime]; how smoothly they move with it was not tested. It wraps the update of enemy tags, which the boss numbers don't touch [source]. In the second mission it was set to 30 updates a second for the boss bars and to 60 for the enemy tags. Twice a new boss's bar showed the last boss's effect icons for one picture, and once, when the first of two tags ended, no tag had the number for one picture [measured, recording]. Very likely these come from UIThrottle, as the game alone updates the HUD before it draws it [source]; nobody tried it without the mod. Bar and name had the right number even then. In the boss mission, at the same rates, it left out the boss bars' update once just as they moved up: for one frame each bar still showed the number and name of the boss that stood there before [measured; inferred].
- **BossHealthFix** 1.0.2. Takes bosses that are gone off the list, from which Healthbars works out the bars anew in every frame [source; measured, offline]. A bar that a boss leaves behind when it is removed alive, which this mod takes away, holds no boss number [measured, offline]. Not run together.
- **Radar** 4.1.0. Declares 23 packages and holds none itself, so it can crash a reload as described under #252 [source; runtime: once]. Healthbars' references protect the three packages that both use, not the other 20 [source].
- **Mods that change the icon of enemy tags,** such as Remove Tag Skulls, Better Enemy Tag and CustomEnemyTag, and **BossNameFix,** which renames bosses. Not installed, and their code was not read. Expected: whoever writes last wins, so the bar and the tag of a boss may not match; no error [expected]. An icon with a function of another mod is left alone, and a mod that puts its function over Healthbars' can call that at any time, also after the numbers went off [measured, offline].
- **HUDTweaker** 26.09.05. A boss name that it moves stays where it puts it, and the indicators make room for it [source; measured, offline]. Not run together.
- **Compass Range Finder** 1.3.3 and **PingMonitor** 26.11.02. Can draw over the boss bars at the top of the screen. Both have settings for their place [source].

## Open uncertainties

| Open | What closes it |
|---|---|
| On the final code in the game: a reload with Stagger or Weapon Malfunction on the screen, the packages and what is left of the old HUD after a mission, a captain on boss bar 3, the search on the options page | A look by one player; no run is planned |
| As a client: the warning for Thunderstrike and Empyric Shock, tagged enemies with the fade, other sizes and colors of the texts | A look by one player in a mission; none is planned |
| The boss numbers: two or more bosses at once as a client, a bar lost to a Twin, a boss that gets its bar while a dead one's is still there, a reload, another language | Partly one player, partly luck: nobody can arrange two bosses at once in a public mission. No run is planned; all of it but the language is right offline |
| How often a client's **Stagger** icon goes too early on an enemy on the ground or after an explosion, and why | One player: an explosion in the Psykhanium, with the estimate beside the host's real time. Whether the rule changes is not decided |
| How a client's estimates compare with the server's real times, what network delay does to them, and whether teammates' blessings always reach a client. A join in progress (Healthbars allows two seconds for the effects it brings), a rescue and spectating as a client | A second player |
| Mods not looked at together: BossHealthFix, HUDTweaker, the indicators of Literal Blight Marks 1.1.2 with more than two living bosses | A look at each by one player |
| 15 effects without an indicator | A design decision |

**After a game patch:** run the [unit tests](../../tests/Healthbars/README.md) with the new game source; they name each changed duration, stack limit, renewal and blessing, and each new effect. Compare the icons with the game's packages, which no test does. The lookup that **Stagger** needs is not in the game's scripts, so no test notices when it goes: with **Show Stagger** on, a warning in the log does. Then look in the Psykhanium at healthbars, each kind of text, a boss bar and one reload, and in the log for Healthbars warnings or the safety switch's error.
