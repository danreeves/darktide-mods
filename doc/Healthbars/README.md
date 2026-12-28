# Healthbars

Healthbars shows healthbars above enemies in missions, like the ones in the Psykhanium, and adds what you want to know about them: damage numbers, a DPS report, the armour type or name, and icons for the damage over time (DoTs) and debuffs on them. The icons also show on the game's boss health bars. Everything can be turned on and off, most of it for each enemy on its own.

- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Settings](#settings)
- [How it works](#how-it-works)
- [The indicators](#the-indicators)
- [Known issues](#known-issues)
- [Reporting a problem](#reporting-a-problem)
- [Other mods](#other-mods)
- [New since 26.10.24](#new-since-261024)
- [For maintainers](#for-maintainers)

## Requirements

- [Darktide Mod Framework](https://www.nexusmods.com/warhammer40kdarktide/mods/8) (DMF) **from August 2026 or later**. With an older one Healthbars does not load at all.

After updating from 26.10.24 or older, restart the game once before you reload mods in it.

## Getting started

Without changing anything you get healthbars, damage numbers, a DPS report and the armour type on **elites, specials and ritualists**, and all indicators but **Stagger** there and on boss health bars. Each boss with a boss health bar also has a number, on the bar and on its enemy tag. Hordes, roamers, monsters and captains have no healthbar until you turn them on in the **Enemies** settings.

**When you see a healthbar:** it appears once an enemy takes damage, from you or anyone else, or gets a DoT or debuff that is shown (**Stagger** too, if you turned it on). It stays as long as such an effect lasts, and for 5 seconds after the last hit or the end of the last effect. Healthbars reach 25 m, get fainter from about half of that on, and hide behind walls. Where they overlap, the nearest enemy's lies on top.

| You want | Do this |
|---|---|
| Healthbars on hordes, monsters or captains | **Enemies**: turn on **Enabled** for each of them |
| **A calmer screen** | Set **Animation of new damage numbers** to `Off`, **Damage numbers per enemy** to `3` and all five text sizes to about `70`. In crowds, **Fade healthbars behind other enemies** helps too |
| Only effects, no healthbars | **General**: turn off **Show health bar**, **Show damage numbers**, **Show DPS report** and **Show info label** |
| Only healthbars | **General**: turn off damage numbers, DPS report and info label. **DoT & Debuffs**: turn off the effects |
| How long an effect still lasts | **DoT & Debuffs**: set its display to `Time (s)` |
| Numbers on the icons easier to read | **Outlined numbers**, or a larger text size |
| Only critical hits as numbers | Set the opacity (A) of the normal and the weakspot color to `0` |
| Healthbars that stay for a moment after a kill | **Post-kill display duration (s)** |

## Settings

The options page has three parts, **General**, **DoT & Debuffs** and **Enemies**; the marks at the top of the page jump to them. A setting with others below it hides them while it is off. The healthbars are hidden while the page is open, so you see a change once you close it. Settings from older versions are kept.

### General

| Toggle features | Default | |
|---|---|---|
| **Only active in Psykhanium** | Off | Nothing of Healthbars shows outside the Psykhanium. |
| **Psykhanium Healthbar Behavior** | `Use normal breed settings` | See [In the Psykhanium](#in-the-psykhanium). |
| **Show health bar** | On | For all enemies. |
| &emsp;**Healthbar width (%)** | `100` | `50-150`. Only the width changes: texts and indicators keep their size, start at the healthbar's left end and can reach past the end of a narrow one. Boss health bars stay as they are. |
| **Fade healthbars behind other enemies** | Off | See [Fading in crowds](#fading-in-crowds). |
| &emsp;**Opacity (%)** | `40` | `0-90`: how visible a faded healthbar stays. At `0` it is hidden. |
| **Show DoT/debuff markers on vanilla boss health bars** | On | The only switch for the indicators on boss health bars. The **Enemies** settings don't change them. |
| **Boss healthbar numbering** | `Numbers (1, 2, 3)` | Or `Roman (I, II, III)`, `Greek (Α, Β, Γ)` or `Off`. See [Boss numbers](#boss-numbers). |
| **Post-kill display duration (s)** | `0` | `0-10`: how long everything but the DPS report stays after a kill. |

| Damage Numbers, DPS & Info Label | Default | |
|---|---|---|
| **Show damage numbers** | On | For all enemies. |
| &emsp;**Animation of new damage numbers** | `Full` | `Full`: a new number appears much larger and shrinks to its size within 0.2 seconds. `Small`: much weaker. `Off`: at its size at once. |
| &emsp;**Damage numbers per enemy** | `All` | `1` to `6`, `8` or `10`: when a new number comes, the oldest disappears. Useful when many DoTs make the row very long. |
| &emsp;**Normal**, **Critical** and **Weakspot hits: size (%)** | `100` | `50-200` |
| &emsp;**Normal**, **Critical** and **Weakspot hits: color** | White, orange, yellow | With an opacity (A). At `0` these numbers are hidden and take no room. |
| **Show DPS report** | On | For all enemies. |
| &emsp;**DPS report duration (s)** | `3` | `0-10`: how long it stays after a kill, whatever the **Post-kill display duration (s)** is. |
| &emsp;**DPS report size (%)**, **DPS report color** | `100`, white | As above. |
| **Show info label** | On | The armour type or the name of the enemy, above the healthbar, for all enemies. |
| &emsp;**Info label size (%)**, **Info label color** | `100`, white | As above. |

### DoT & Debuffs

These settings count for healthbars and boss health bars alike.

| General | Default | |
|---|---|---|
| **DOT stack number size** | `14` | `10-24`, for stacks and times of DoTs. Numbers stay on one line: one that is too wide gets a little smaller, so three characters such as `~12` are at most `16`. |
| **Debuff stack/time text size** | `14` | `10-24`, for stacks and times of debuffs. Percentages have a small size of their own. |
| **Outlined numbers** | `Off` | `Soft shadow` puts a soft dark shadow behind each number and costs little. `Full edge` draws a dark edge around it: the easiest to read, but it can cost noticeable performance in big fights. With 180 numbers on 30 enemies, as host on the test PC, the shadow took about 0.1 ms more per frame and the edge 2.3 ms. |
| **Show DOT numbers only** | Off | Hides the icons of DoTs and shows only their number, in the effect's color. Phosphor Burn and effects set to `Icon only` keep their icon. |
| **Show ~ before estimated times** | On | See [Time (s)](#time-s-in-the-psykhanium-and-in-missions). Off, an estimate looks like an exact time. |
| **Warn before effects end** | On | See [The warning before an effect ends](#the-warning-before-an-effect-ends). |
| &emsp;**Seconds before the end** | `2` | `2-4`, in steps of `0.1`. Most of these effects last 5 seconds after the last hit, so with a high value the icons also pulse while you keep attacking. |

The three choices of **Outlined numbers**, and below them healthbars at 50, 100 and 150 % of the normal width (**Own width** under [Enemies](#enemies)):

![The same four debuff icons with Outlined numbers Off, Soft shadow and Full edge, and three enemies with a narrow, a normal and a wide healthbar](images/outlines_and_width.png)

Each effect has a switch and, where it can show more than its icon, a display setting. The default comes first:

| DoTs | Display |
|---|---|
| **Bleed**, **Burn**, **Toxin** | `Stacks`, `Icon only`, `Time (s)` |
| **Chordclaw Bleed** | `Stacks`, `Time (s)` |
| **Phosphor Burn** | `Icon only`, `Time (s)` |
| **Sanctification** | `Stacks`, `Time (s)`, `Icon only`; three colors |
| **Warpfire (Soulblaze)** | `Stacks`, `Time (s)`; five colors |

| Debuffs | Display |
|---|---|
| **Brittleness** | `Icon + text %`, `Stacks`, `Icon only`, `Time (s)` |
| **Electrocuted**, **Weapon Malfunction** | Always the icon alone |
| **Stagger** (off by default) | `Time (s)`, `Icon only` |
| **Skullcrusher**, **Thunderstrike** | `Stacks`, `Percent %`, `Icon only`, `Time (s)` |
| **Melee damage taken** | `Icon only`, `Icon + text %` |
| **Increased damage taken** | `Icon + text %`, `Icon only` |
| **Empyric Shock** | `Stacks`, `Percent %`, `Time (s)` |

### Enemies

The enemies stand in five groups, sorted by name, each under its own heading:

| Group | Enabled by default |
|---|---|
| **Horde/Roamer** (Vanguards included) | Off |
| **Elite** | On |
| **Special** | On |
| **Monster/Captain** | Off |
| **Ritualist** | On |

**Enabled** turns Healthbars on or off for that enemy. Below it are switches, all on by default, for what the enemy shows:

- **Show health bar**, with **Own width** (off by default) and its **Width (%)**: `50-150`, a percentage of the normal width, not of the one in **General**
- **Show damage numbers**
- **Show DPS report**
- **Show info label**, with **Label text**: `Armour type` (default) or `Enemy name`
- **Show DoTs** and **Show debuffs**

The first four also need their switch in **General**. While that is off, the enemy's own switch is hidden and keeps its value. A change also counts for enemies that are already there.

## How it works

### Damage numbers, DPS report and info label

The same hits twice: at the default settings, and with the settings for [a calmer screen](#getting-started):

![Damage numbers on a Crusher: a long row with a large newest number at the default settings, and three small numbers with the calmer settings](images/damage_numbers.gif)

- **Damage numbers** show everyone's damage to the enemy, not only yours. Each number shows for 3 seconds after its last hit, and that time also runs while you look away. The newest number stays a little larger than the older ones.
- **Hits that add up:** hits within 0.2 seconds of each other become one number; a critical hit starts a new one. A critical hit on a weakspot counts as a critical hit. The number takes the color of its last hit, so a yellow one can turn white when a normal hit is added.
- **The DPS report** shows after the enemy's death: all damage it took, from everyone, divided by the time from the first hit to its death. A faster kill than one second shows the damage itself.
- **The armour type** is that of the part last hit in the Psykhanium and in games you host. In missions on Fatshark's servers it is always the armour of the enemy's body.
- **At a small HUD scale:** the letters of these texts follow the screen's resolution, not the game's HUD scale. At every HUD scale the numbers have the same room and the label stays clear of the healthbar, but at a small one the texts look large beside it. Smaller text sizes in the settings help. Numbers of four and more digits, critical ones above all, can reach into the next number, at a HUD scale of 100 % too.
- **Shields:** an enemy with shield health has a thin white line over the healthbar, as wide as what is left of the shield. A hit on the shield shows the healthbar too.
- **After a kill** everything goes with the enemy's body, whatever the durations say.
- While you spectate there are no healthbars above enemies, only the indicators on boss health bars.

### Fading in crowds

With **Fade healthbars behind other enemies** on, the healthbar of an enemy that nearer enemies cover to about three quarters becomes fainter, with its numbers, label and indicators.

![A crowd of enemies with the setting off and on: with it on, the healthbars of enemies that stand behind others are fainter](images/crowds.png)

- An enemy you hit with a melee or ranged attack comes back at once and stays fully visible for 3 seconds. Explosions, damage over time and companions' attacks don't count.
- Tagged enemies, monsters, captains and other bosses never fade, and boss health bars don't change.
- Enemies without a healthbar cover others too: an elite behind a horde fades even if the horde shows no healthbars.
- It is worked out from the enemies' positions five times a second, so a healthbar fades or comes back a moment late. In a crowd that moves healthbars keep changing.

### Where the indicators sit

**Above an enemy:** rows of up to eight icons from the healthbar's left end, debuffs next to the healthbar and DoTs above them. Without debuffs the DoTs take the lower row. More than four icons reach past the end of a healthbar of normal width. There is no room for a ninth debuff, so with all nine at once the last one in the order below is not shown.

**On boss health bars:**

![Four boss health bars at once, each with rows of DoT and debuff icons above it and the name of its boss below](images/boss_bars.png)

- Each of the game's up to six bars shows the effects of its own boss, in two rows right above it: debuffs in the lower row and DoTs in the upper one, or DoTs in the lower row while there is no debuff. On a captain's bar they sit above the Toughness bar.
- No effect is ever left out. When a row is longer than the bar (more than 10 icons with two bars side by side, more than 8 on the smaller bars from the third boss on), its icons and numbers get smaller until all fit.
- The boss's name and grudge marks (the names of its special traits) move under the top bars, as the game puts the name where the indicators are. With three or more bosses, bars 3 and 4 sit a little lower to stay clear of them.
- All boss health bars move down together while the Expedition compass or the "Awaiting Rescue" banner is there, and back up a second after it is gone.
- With **Show DoT/debuff markers on vanilla boss health bars** or every effect off, all of this stays where the game puts it.

**Order:** Bleed, Chordclaw Bleed, Burn, Phosphor Burn, Sanctification, Warpfire, Toxin; Stagger, Brittleness, Increased damage taken, Melee damage taken, Skullcrusher, Thunderstrike, Empyric Shock, Electrocuted, Weapon Malfunction.

### Boss numbers

With **Boss healthbar numbering** every boss that has a boss health bar gets a number or letter. It stands in front of the name on the bar, and it replaces the icon of the enemy tag on that boss. So when somebody tags a boss, you see which bar is its own, even with three Plague Ogryns at once.

![Three Plague Ogryns with the numbers 1, 2 and 3 on their boss health bars and on their enemy tags](images/boss_numbers.gif)

| Setting | In front of the name on the bar | On the tag | Goes up to |
|---|---|---|---|
| `Numbers (1, 2, 3)` | The game's skull, then the number | The number | `8` |
| `Roman (I, II, III)` | The numeral instead of the skull | The numeral | `V` |
| `Greek (Α, Β, Γ)` | The letter instead of the skull | The letter | `Ω`, the 24th |
| `Off` | The game's skull | The game's icon | |

With `Numbers` the skull stays on the bar, as "3 Plague Ogryn" would read like three of them. The Greek letters on the bars come from another of the game's fonts, so they are a bit wider and thinner than the name.

- **Which number:** a new boss gets the lowest free one, so the first boss is `1`. It keeps its number as long as it lives. Once it is dead and its bar is gone, the next boss can get it.
- **When the tag shows it:** as soon as the boss has its bar. Most monsters and the Twins get theirs with the first damage, other captains and Daemonhosts when they notice a player. Until then the tag shows the game's own icon, and then it changes. If a Daemonhost has its bar while it is still passive, its tag shows the number instead of the game's eye icon. The Psykhanium has no boss health bars, so there are no numbers there unless a mod adds such bars.
- **Several tags on one boss:** only the first one shows the number, as two `1` side by side would look like `11`. The others keep the game's icons. When the first tag ends, the next one shows the number. The color of a tag is always the game's.
- **More bosses than numbers:** any further boss has only the game's skull on the bar and the game's icon on the tag. With `Roman` that begins with the sixth boss. The game itself shows up to six boss health bars at once.
- **A boss can lose its bar** to one of the Twins while six bars are full. Its tag still shows its number, and it has the same one when its bar comes back.
- **What other players see:** players with Healthbars usually see the same number, as each game counts the bosses in the order in which the server starts their bars. `3`, `III` and `Γ` are the same number. A boss's number can differ for a player who joined or turned the numbers on during the fight, when two bosses get their bars at almost the same moment, and with more than six bosses. Once no boss with a number is left, everyone starts at `1` again. Players without Healthbars see no numbers, so add the boss's name in the chat.

A change of the setting shows at once, and every boss keeps its number.

### Time (s) in the Psykhanium and in missions

`Time (s)` counts whole seconds until the effect is really gone, and never shows `0`. DoTs first run for their duration, which every new stack starts again, and then lose their stacks one by one; the time runs until the last is gone. With several effects behind one icon, **Toxin** counts to the end of the last, **Brittleness** to the end of the first.

| You see | Meaning |
|---|---|
| `8` | Known. In the Psykhanium and in games you host every time comes from the game itself. While hits keep a DoT up, its last stack can go up to one tick sooner (a tick is the time in which it loses a stack). |
| `~8` | An estimate, usually right within about one tick. You see it in all missions on Fatshark's servers, private ones too: the server does not tell your game every time an effect is renewed, so Healthbars works it out from the hits, your teammates' included. |
| `?` | Not known, which is rare: for effects that were on enemies before you joined a mission in progress (or within two seconds after), and when an effect outlasts its time. The next hit or stack that renews it brings the number back. |
| No number | Brittleness from the Mortis Trials grenade alone, which lasts until the enemy dies. |

On Fatshark's servers all DoTs show estimates. **Skullcrusher** and **Thunderstrike** are known below 8 stacks and **Empyric Shock** below 5; **Brittleness** is known until an effect at its maximum could end first. How far an estimate can be off is under [Known issues](#known-issues).

**Electrocuted**, **Weapon Malfunction**, **Increased damage taken** and **Melee damage taken** have no `Time (s)`: each stands for several effects that end at different times, or for one whose end your game is not told.

### The warning before an effect ends

With **Warn before effects end** on, the icons of **Brittleness**, **Skullcrusher**, **Thunderstrike**, **Empyric Shock** and **Phosphor Burn** get darker and brighter once a second shortly before the effect ends. These lose everything at once, and a stack number doesn't tell when. It works with every display, `Icon only` included. The other DoTs lose their stacks one by one, which their number shows.

![Icons with their time in seconds above two enemies: in the last 2 seconds they get darker and brighter](images/effect_ending.gif)

- Brittleness from several sources warns only when at least half of its percentage is about to go.
- On Fatshark's servers the warning follows the same estimates as `Time (s)`, so it can come too early, too late or not at all. There is none while the time is `?`.

### In the Psykhanium

**Psykhanium Healthbar Behavior**:

- `Use normal breed settings`: as in missions. Enemies you turned off keep the game's own Psykhanium healthbar.
- `Vanilla Healthbars only`: the game's own healthbars, and no indicators or numbers on boss health bars.
- `Full Healthbars debug display`: every enemy that is **Enabled** shows everything, with all effects on (**Stagger** only if its own switch is on) and the armour type as its label. The switch for boss health bars still counts.

## The indicators

All numbers are those of Darktide 1.14.3.

| | Effect | What it shows |
|---|---|---|
| <img src="icons/bleed.png" width="50" alt=""> | **Bleed** | Up to 16 stacks. Lasts 1.5 seconds after the last stack, then loses one every 0.5. |
| <img src="icons/chordclaw_bleed.png" width="50" alt=""> | **Chordclaw Bleed** | The Bleed of the Skitarius's Chordclaw, counted apart from the other: up to 18 stacks, 9.5 seconds, then one every 0.375. |
| <img src="icons/burn.png" width="50" alt=""> | **Burn** | Burning from flamers, burning shells, blessings and talents, companions included: up to 31 stacks, 4 seconds, then one every 0.5. Warpfire, Phosphor Burn and Sanctification are not in it. |
| <img src="icons/phosphor_burn.png" width="50" alt=""> | **Phosphor Burn** | The burn of the Phosphor Blast Pistol: one stack, 20 seconds. |
| <img src="icons/sanctification_color_option_one.png" width="50" alt=""> | **Sanctification** | The Sister Novitiate's damage over time: up to 20 stacks. From about a second after the last hit on it loses one per second. |
| <img src="icons/warpfire_color_option_three.png" width="50" alt=""> | **Warpfire (Soulblaze)** | Up to 31 stacks, 8 seconds, then one every 0.75. |
| <img src="icons/toxin.png" width="50" alt=""> | **Toxin** | The toxins of Hive Scum's weapons, grenades and talents on the enemy, added up. |
| <img src="icons/stagger.png" width="50" alt=""> | **Stagger** | The enemy is staggered, in the Psykhanium and in games you host with the time left. In other missions it is an estimate from the enemy's animations, always as an icon without a time: it goes when the animation changes, five seconds after the last stagger at the latest. It can go too early (see [Known issues](#other)). It needs no other mod. Hounds don't show it for some staggers, for example those by electricity. |
| <img src="icons/brittleness_white.png" width="50" alt=""> | **Brittleness** | The Brittleness on the enemy from all sources, added up, at most 100 %. One stack stands for 2.5 %. Only on enemies with Flak, Carapace, Maniac or Unyielding armour, where it matters. |
| <img src="icons/damage_taken_white.png" width="50" alt=""> | **Increased damage taken** | What makes the enemy take more damage of every kind, worked out as the game does (list below). |
| <img src="icons/melee_damage_taken_white.png" width="50" alt=""> | **Melee damage taken** | +15 % each from the Ogryn's Hard Knocks and the Arbitrator's Target the Weak. |
| <img src="icons/skullcrusher_white.png" width="50" alt=""> | **Skullcrusher** | +10 % damage per stack while the enemy is staggered, up to 8 stacks, 5 seconds. |
| <img src="icons/thunderstrike_white.png" width="50" alt=""> | **Thunderstrike** | +10 % impact per stack, up to 8 stacks, 5 seconds. |
| <img src="icons/empyric_shock_white.png" width="50" alt=""> | **Empyric Shock** | +6 % warp damage per stack, multiplied, up to 5 stacks, 10 seconds. |
| <img src="icons/electrocuted.png" width="50" alt=""> | **Electrocuted** | Any electrocution: chain lightning, the Skitarius's arc weapons and grenades, shock mines and others. |
| <img src="icons/weapon_malfunction.png" width="50" alt=""> | **Weapon Malfunction** | The enemy's gun is jammed. Only on enemies it affects: Reapers, Gunners, Plasma Gunners, Shotgunners, Stalkers, Shooters, Snipers, Flamers, Trappers and Radio Operators. |

**Increased damage taken** first adds these up:

- Soften Them Up +15 %, Servo-Skull +15 %, Virulent Strain +10 %, and +10 % per stack (up to 8) from a blessing of the Ogryn's pickaxe
- In the Mortis Trials: Blinding Weakness +200 % per stack (up to 6), and +250 % for the next hit after a Zealot's stun grenade

and then multiplies by these:

- Valuable Distraction +20 %; Nuncio-Aquila, Blinded by Blood and Critical Power Overload +15 % each
- Warp Rupture, Remote Detonation and each effect of Enfeeble +10 %; Focus Target! +5 % per stack (up to 6)
- Fear The God-Emperor, against monsters and captains, +15 %. Within 10 m of the Icon of Purity it is +30 %, which shows only when you host.

What raises only one kind of damage is not in it.

### Colors

The icons of these debuffs change color with their strength. The table shows from which value on:

| | White | Yellow | Orange | Red | Magenta |
|---|---|---|---|---|---|
| **Brittleness** | <img src="icons/brittleness_white.png" width="25" alt=""> below 20 % | <img src="icons/brittleness_yellow.png" width="25" alt=""> 20 % | <img src="icons/brittleness_orange.png" width="25" alt=""> 30 % | <img src="icons/brittleness_red.png" width="25" alt=""> 40 % | <img src="icons/brittleness_magenta.png" width="25" alt=""> 60 % |
| **Increased damage taken** | <img src="icons/damage_taken_white.png" width="25" alt=""> below 15 % | <img src="icons/damage_taken_yellow.png" width="25" alt=""> 15 % | <img src="icons/damage_taken_orange.png" width="25" alt=""> 30 % | <img src="icons/damage_taken_red.png" width="25" alt=""> 45 % | <img src="icons/damage_taken_magenta.png" width="25" alt=""> 60 % |
| **Skullcrusher** | <img src="icons/skullcrusher_white.png" width="25" alt=""> 1 stack | <img src="icons/skullcrusher_yellow.png" width="25" alt=""> 3 | <img src="icons/skullcrusher_orange.png" width="25" alt=""> 5 | <img src="icons/skullcrusher_red.png" width="25" alt=""> 7 | |
| **Thunderstrike** | <img src="icons/thunderstrike_white.png" width="25" alt=""> 1 stack | <img src="icons/thunderstrike_yellow.png" width="25" alt=""> 3 | <img src="icons/thunderstrike_orange.png" width="25" alt=""> 5 | <img src="icons/thunderstrike_red.png" width="25" alt=""> 7 | |
| **Empyric Shock** | <img src="icons/empyric_shock_white.png" width="25" alt=""> 1 stack | <img src="icons/empyric_shock_yellow.png" width="25" alt=""> 3 | <img src="icons/empyric_shock_orange.png" width="25" alt=""> 4 | <img src="icons/empyric_shock_red.png" width="25" alt=""> 5 | |
| **Melee damage taken** | <img src="icons/melee_damage_taken_white.png" width="25" alt=""> 15 % | | | <img src="icons/melee_damage_taken_red.png" width="25" alt=""> 30 % | |

For two effects you choose the color:

- **Warpfire**: <img src="icons/warpfire_color_option_one.png" width="25" alt=""> Warp-Core, <img src="icons/warpfire_color_option_two.png" width="25" alt=""> Soulblaze Cyan, <img src="icons/warpfire_color_option_three.png" width="25" alt=""> Sanctified Cerulean (default), <img src="icons/warpfire_color_option_four.png" width="25" alt=""> Ethereal Blue, <img src="icons/warpfire_color_option_five.png" width="25" alt=""> Peril Purple
- **Sanctification**: <img src="icons/sanctification_color_option_one.png" width="25" alt=""> Old Gold (default), <img src="icons/sanctification_color_option_two.png" width="25" alt=""> Pale Gold, <img src="icons/sanctification_color_option_three.png" width="25" alt=""> Amber Gold

## Known issues

### Estimated times on Fatshark's servers

When an effect ends its icon goes, whatever the number said. These are the most common cases in which `Time (s)` is off by more than a tick:

| Effect | When | The number is |
|---|---|---|
| **Skullcrusher**, **Thunderstrike** at 8 stacks | On large enemies such as Crushers, which not every hit staggers. Your game cannot see whether one did | Too high, by up to 5 seconds. In a test on a Crusher under heavy attacks: 28 % of the time, by at most 2.5 seconds |
| **Burn**, **Warpfire** | Two players burn one enemy, or after a critical hit with the flame. For Burn at 16 or more stacks also when a teammate Ogryn with Light 'em Up shoots the enemy after their Point-Blank Barrage | Too high, by up to about 4 (Burn) or 8 seconds (Warpfire) |
| | Enemies the flame only brushes when you sweep it over a group | Too low, by as much |
| **Toxin** | In the cloud of a Chem Grenade, when the toxin spreads, or held at 30 stacks by the needle pistol | Too low, by up to 2.6 seconds |
| **Bleed** | Held at 16 stacks | Too low, by up to 1.5 seconds |
| **Sanctification** | Held at 20 stacks (10 or 12 by some sources), or after 20 to 30 seconds of hits without a break | Too low, by about 1 second |
| **Brittleness** at 16 stacks | A Veteran with Onslaught fires a bolter, bolt pistol or plasma gun into a group, or only a Skitarius's electrocutions without a hit keep it up, such as a push with System Shock | Off by up to 5 seconds, then `?` |
| All | On boss health bars while you spectate; after a respawn, or after you turned `Time (s)` on during a fight, until the next hit renews the effect | Too low, or `?` |

Rarer: teammates' burns and Sanctification read too low when Mortis Trials boons or a live event make them longer, and hits that land while a menu or the tactical overlay is open are placed in time only roughly.

### Boss health bars

The game shows other things at the top of the screen. With many bosses, or while the bars are moved down, they can meet:

- With five or six bosses, the indicators of the outer small bars can meet a long objective list on the right, long kill messages on the left or a very long boss name above them.
- While the bars are moved down, the names and grudge marks can reach the box of a new objective or the name of a new area for the few seconds it shows. A marked icon on the compass can shade the top edge of the indicators.
- In the Mortis Trials, a boss's name can meet the titles near the top of the screen.
- Indicators and texts of enemies near the top of the screen can overlap the boss health bars and the names and grudge marks there. With **Literal Blight Marks** it happens more often, as its lines take more room.

### Other

- At a small HUD scale, damage numbers, DPS report and info label look large beside the healthbar (see [Damage numbers, DPS report and info label](#damage-numbers-dps-report-and-info-label)).
- In the Psykhanium and in games you host, the **Stagger** icon can show without a time at first, until the enemy goes into its stagger: for up to 0.9 seconds in a test. On a Beast of Nurgle it can stay without one: the game counts a stagger there that this boss does not carry out. Both were the same in 26.10.24.
- In missions you don't host, the **Stagger** icon is an estimate, so it can show on an enemy that hardly looks staggered. It can also go too early: on an enemy that was knocked to the ground and still lies there, and after an explosion, as that stagger can last longer than the icon's five seconds. Hounds don't show it for some staggers, such as those by electricity or by a chain weapon that saws into them: the game uses the same animations for a short flinch at a normal hit.
- With **Outlined numbers** off, percentages can be hard to read on light icons and bright backgrounds.
- Some effects have no indicator: fire on the ground, such as a fire grenade's, and three effects of Mortis Trials boons, two that bleed without an end and a toxin that spreads by itself.
- With many effects and enemies turned on, big fights put a lot on the screen at once (see [a calmer screen](#getting-started)).

## Reporting a problem

If an error happens in the healthbars above enemies, for example after a game patch, they switch off until you respawn or start the next mission, instead of crashing the game. A message in the chat and in the game's console log says so and names the error.

Please report that message on [Nexus Mods](https://www.nexusmods.com/warhammer40kdarktide/mods/16) or [GitHub](https://github.com/danreeves/darktide-mods/issues), best with the lines that follow it in the log: they show where the error came from.

## Other mods

None of these is needed.

| Mod | With Healthbars |
|---|---|
| **Alf's DMF Extensions** | Shows the same settings in its own tabs. With its tabs on, its colors for the icons in the lists are not used, and a tab opens at its top instead of where you left it. |
| **Recolor Boss Health Bars** | Every bar shows the indicators of its own boss. Bars below its top row (from the fifth boss at its defaults) have a single row of indicators, DoTs first, which can overlap the boss's name and the grudge marks above. In Expeditions its rightmost bar can reach the objective list. |
| **Literal Blight Marks** 1.1.2 | Every bar shows the indicators of its own boss. With up to four bosses, its lines move under the boss's name as the grudge marks do. From the fifth boss on it adds a second row of bars, with a single row of indicators that can overlap the boss's name. With three or more bosses its rightmost bar stands where the objective list is, and in Expeditions and while you spectate its lines can reach the box of a new objective. With two bosses at once it looked right in a mission; with more it was tested almost only outside the game. Version 1.1.1 logs an error of its own in every frame with three or more bosses, so update it. |
| **Compass Range Finder** | Its distance boxes can sit on the boss health bars in Expeditions. Set its **Vertical Position** to at least 0.19; with a captain 0.21, with Literal Blight Marks 0.27, with both 0.28. |
| **NumericUI** | If you hide the skull of a kind of enemy tag with it, the boss's number on these tags is hidden too. The number on the boss health bar stays. |
| Mods that change the icon of enemy tags or the names of bosses | The mod that writes last wins, so the tag or the bar can show its icon or name instead of the number. None of them was tried. |

Healthbars leaves the names and grudge marks of the top bars in place if a mod moves the boss's name, changes how it is drawn, or stacks the bars in rows, as Recolor Boss Health Bars and Literal Blight Marks do from the fifth boss on. The indicators of the top bars then stay in two rows left of the name while they fit there, else they move into one row above it, smaller when there are many. They can switch between the two as effects come and go.

## New since 26.10.24

Your settings are kept. This looks different without changing any:

- There is an indicator for **Sanctification**, and icons pulse shortly before some effects end.
- Boss health bars 3 to 6 have indicators too. The boss's name and grudge marks now sit under the top bars, and the bars make room for the Expedition compass and the "Awaiting Rescue" banner.
- Bosses have a number, also when there is only one boss. It stands between the skull and the name on the boss health bar, and it replaces the icon of the first enemy tag on the boss. **Boss healthbar numbering** also offers Roman numerals and Greek letters. At `Off` bar and tag are the game's again.
- `Time (s)` counts until the effect is really gone. In missions it is often an estimate (`~8`).
- Where healthbars overlap, the nearest enemy's lies on top, and no healthbar covers a number.
- A healthbar stays steady until it goes. Before, it could fade out and jump back when the last effect on the enemy ended.
- The time of damage numbers also runs while you look away, so old ones no longer pop up when you look back.
- At a small HUD scale, damage numbers now have as much room as at 100 %, and the info label no longer touches the healthbar.
- The options are sorted into groups, every enemy has its own heading, and switches that have no effect are hidden.
- Healthbars needs much less CPU time. With healthbars only, no texts or indicators, 80 of them on screen took about 0.23 ms per frame, instead of about 6 ms with 26.10.24. Damage numbers, labels and icons cost more: with all of them and six debuffs on each of the 80 enemies it was about 2.6 ms. All of this was measured as host in the Psykhanium on the test PC. Missions you don't host were not measured.

![Time per frame with only healthbars on: 80 healthbars in view took 5.9 ms with 26.10.24 and take 0.23 ms now, 80 enemies without a healthbar in view took 6.1 ms and take 0.01 ms now](images/performance.png)

These are new and change nothing until you use them: **Healthbar width (%)** and **Own width**, sizes and colors for the texts, **Animation of new damage numbers**, **Damage numbers per enemy**, **Fade healthbars behind other enemies**, **Outlined numbers**, and `Time (s)` for **Bleed**, **Burn**, **Toxin** and **Warpfire**.

If you use **Stagger**: in missions you don't host it no longer needs the mod Animation Events. If you installed that mod only for Healthbars, you can remove it. The icon can show less often than before, as a hit that only makes an enemy flinch no longer counts.

The [changelog](../../Healthbars/CHANGELOG.md) has the full list, with everything that was fixed.

## For maintainers

| Document | What it holds |
|---|---|
| [Modernization plan](healthbars-modernization-plan.md) | What was built, what was decided and why, what is left |
| [Compatibility report](healthbars-compatibility-report.md) | What Healthbars relies on in the game and in other mods |
| [Performance report](healthbars-performance-report.md) | The measurements and how they were made |
| [Regression tests](healthbars-regression-tests.md) | What was tested, with which result, and what never ran |
| [Unit tests](../../tests/Healthbars/README.md) | How to run and extend the tests that need no game |

The first four are summaries. Each links to its long version, written during the work. Section numbers in tests and commit messages, such as "performance report 7.21", mean the long versions.

- **After a game patch,** run `HB_GAME_SOURCE=<game source> luajit tests/Healthbars/run.lua` with a copy of the new game source. The tests name changed durations, stack limits and renewals, and effects that are new. `luajit tests/Healthbars/tools/status_values.lua <game source>` lists every effect with its values, and what no longer counts. The tests can't tell whether the game still has the function that **Stagger** needs in missions: turn **Show Stagger** on and look for a warning of Healthbars in the log.
- **Settings,** defaults and ranges are in `Healthbars_data.lua`, their texts in the game's 12 languages in `Healthbars_localization.lua`.
- **What each indicator reads,** how it is combined and its colors: `REGISTRY` in `HealthbarsStatus.lua`. Values, stack limits and durations come from the game's buff templates at load. A source the game no longer has only turns itself off.
- **Boss numbers** are in `HealthbarsBossNumbers.lua`. `STYLES` at its top has the text for the bar and the icon for the tag of every number, in all three styles. The digits and the Greek letters are icons of the game's scanner. They are small and not in the middle of their square, so each of these two styles has a size and a place of its own on the tag, `DIGIT_FIT` and `GREEK_FIT`, worked out from pictures. Both were right in the game. The scanner has no icon for 9 and the game's presets have none for VI, so the digits end at 8 and the Roman numerals at V. The font of the bosses' names has only two of the Greek letters, so `Greek` adds a second font of the game to it (`GREEK_FONT`).
- **The healthbars** are drawn by a HUD element of the mod's own, not with the game's world markers. In the Psykhanium Healthbars takes the game's healthbars away from the enemies it draws, and gives them back when it is turned off.
- **Safety switch:** the element's `update` and `draw` each run in one protected call per frame (`HudElementHealthbarsOverhead.lua`). After an error the healthbars above enemies are off until the next HUD, with one error message, and the call stack in the log. It catches Lua errors only: the engine can still stop the game, for example over an icon that is gone (inferred). The two calls take 0.005 µs a frame and make no garbage (measured in the game). An error caused on purpose in the Psykhanium did what is described here, and the next HUD had its healthbars back.
- **Packages:** Healthbars holds those of its icons for the whole game session, so that a mod reload never unloads an icon the HUD may still draw.
- **Boss names:** the function that moves them stays in the game's definition until a restart. It does nothing while Healthbars is off.
- **The pictures** on this page are in `images/`. The scenes were staged in the Psykhanium with a test script, which also showed the boss health bars there.
