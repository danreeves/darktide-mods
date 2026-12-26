## Healthbars

**Healthbars** brings Psykhanium-style enemy healthbars into regular missions and expands them with optional combat readouts. The mod can show enemy health bars, floating damage numbers, a DPS readout, a configurable info label, and a set of DoT and debuff indicators above the bar.

### What it includes
- **Enemy healthbars** for selected enemy types in regular game modes
- **Per-enemy feature controls** for healthbars, damage numbers, DPS reports, info labels, DoTs, and debuffs
- **Vanguard enemy support**
- **Shield healthbars** for enemies with shield health
- **Damage numbers** when tracked enemies take damage
- **DPS report** for tracked targets after the damage window ends
- **Independent post-kill durations** for the normal Healthbars UI and the DPS report
- **Info label** above the bar
  - **Armour type**
  - **Enemy name**
- **Localized enemy names** using the game's normal display names
- **Safe localization fallback** that avoids showing internal ids or `<unlocalized ...>` text
- **DoT indicators**
  - **Bleed** stacks, remaining time, or icon-only display
  - **Chordclaw Bleed** stacks or remaining time
  - **Burn** stacks, remaining time, or icon-only display
  - **Phosphor Burn** icon or remaining time
  - **Sanctification** stacks, remaining time, or icon-only display
  - **Warpfire / Soulblaze** stacks or remaining time
  - **Toxin** stacks, remaining time, or icon-only display
- **Debuff indicators**
  - **Brittleness indicator** (combined enemy-side rending, shown as equivalent stacks, total %, time, or icon-only)
  - **Electrocuted** (presence indicator covering the complete electrocution keyword group)
  - **Weapon Malfunction** (breed-gated presence indicator)
  - **Stagger** (authoritative icon or remaining time where available, with optional icon-only estimates for public non-host games)
  - **Skullcrusher** (damage vs staggered, stacks / % / time)
  - **Thunderstrike** (impact modifier, stacks / % / time)
  - **Melee damage taken** (from multiple sources, icon-only or %)
  - **Increased total damage taken** (combined from several buffs, including the Skitarii Servo-Skull debuff, icon-only or %)
  - **Empyric Shock** (warp damage taken, stacks / % / time)
- **Optional DoT/debuff indicators on vanilla boss health bars**, using the same status settings as the Healthbars marker

---

## Configuration

Open the Healthbars page in the mod options.

Healthbars uses the current Darktide Mod Framework settings system and organizes its options into three main sections:
- **General** - general feature toggles, the healthbars' width, Psykhanium behavior, post-kill timing, and damage-number settings
- **DoT & Debuffs** - in three groups: **General** (text sizes, **Outlined numbers**, **DOT numbers only**, the `~` of estimated times, **Warn before effects end**), **DoTs** (each DoT's switch and display mode, and the Warpfire and Sanctification colors) and **Debuffs** (each debuff's switch and, where it has one, its display mode)
- **Enemies** - the enemies by group and name, each under its own heading with a switch and its feature controls

The settings use native DMF groups and nested `sub_widgets`, so child settings are shown only when their parent option is enabled where applicable. An enemy's switch for a feature that is turned off in the **General** tab is hidden too (see [Enemy selection and per-enemy features](#enemy-selection-and-per-enemy-features)).

If **Alf's DMF Mod Settings Extensions** is installed, the same settings and semantic tab structure are presented through ALF's interface. The extension is optional. Healthbars uses the same settings definition and functionality with standard DMF and does not require an ALF-specific configuration path.

There are currently two presentation-only compatibility issues when ALF's settings extension is installed and its tabbed settings interface is enabled:

- Healthbars' current DMF dropdown icon styling overrides ALF's extension-specific dropdown icon coloring. The configured status icons still display, but ALF's own coloring treatment is not applied as intended.
- ALF restores the previously active Healthbars tab when reopening Mod Options, but does not restore that tab's previous scroll position. The tab opens at its initial scroll position instead. Native DMF restores the scroll position correctly when ALF's tabbed interface is not active.

Neither issue affects Healthbars gameplay behavior or the saved feature settings themselves.

### Global toggles (on/off)
- Only active in Psykhanium
- Show health bar
- Fade healthbars behind other enemies
- Show DoT/debuff markers on vanilla boss health bars
- Show damage numbers
- Show DPS report
- Show info label
- Show Bleed
- Show Chordclaw Bleed
- Show Burn
- Show Phosphor Burn
- Show Sanctification
- Show warpfire (Soulblaze) stacks
- Show Toxin
- Show brittleness indicator
- Show electrocution debuff
- Show Weapon Malfunction debuff
- Show Stagger
- Show Skullcrusher debuff
- Show Thunderstrike debuff
- Show Melee damage taken debuff
- Show Increased damage taken debuff
- Show Empyric Shock debuff

The global healthbar, damage-number, DPS, and info-label settings act as master switches. Their corresponding per-enemy setting must also be enabled for the feature to appear on that enemy. While a master switch is off, that setting is hidden for every enemy.

### Enemy selection and per-enemy features

Enemies are organized into these groups:
- **Horde/Roamer**
- **Elite**
- **Special**
- **Monster/Captain**
- **Ritualist**

The Horde/Roamer group includes the Cultist and Renegade Vanguard enemies.

In each group the enemies are sorted by name, each under its own heading, for example **Enemies** > **Elite** > **Crusher**. The **Enabled** switch below the heading turns Healthbars on or off for that enemy; off, it also hides the enemy's other settings. On, the following features can be configured independently. If one of the first four is missing, it is turned off for all enemies in the **General** tab: turn it on there and the enemy's setting comes back with the value it had.

- **Show health bar**
  - **Own width**: a width for this enemy's healthbar instead of the one set in the **General** tab. Off by default. On, **Width (%)** below it sets it: `50-150`, default `100`, as a percentage of the normal width, not of the one in the **General** tab.
- **Show damage numbers**
- **Show DPS report**
- **Show info label**
  - **Label text**: `Armour type` / `Enemy name`
- **Show DoTs**
- **Show debuffs**

This allows combinations that were not possible with the old display-mode dropdowns, including DoTs only, debuffs only, DoTs + debuffs without a healthbar, or an info label without damage numbers.

The per-enemy feature switches are combined with the corresponding global settings. For example:

```text
effective healthbar visibility =
    global Show health bar
    AND enemy Enabled
    AND enemy Show health bar
```

The same principle applies to damage numbers, DPS reports, and info labels. The per-enemy **Show DoTs** and **Show debuffs** switches gate their respective categories, while the individual DoT/debuff settings still determine which effects are displayed.

Existing per-enemy display-mode settings are migrated automatically into the new feature settings. Previously configured enabled/disabled states and healthbar/DoT/debuff combinations are preserved, while the newly added per-enemy controls for damage numbers, DPS, and info labels receive defaults that preserve the previous global behavior.

Changing per-enemy settings updates enemies already present in the world; they do not need to be respawned. Indicator categories disabled for an enemy are not polled for that enemy.

### Psykhanium behavior

**Psykhanium Healthbar Behavior** controls which healthbars are used inside the Psykhanium:
- **Use normal breed settings** - applies each enemy's configured enable state and per-feature settings
- **Vanilla Healthbars only** - uses Darktide's standard Psykhanium healthbars without custom Healthbars markers
- **Full Healthbars debug display** - displays custom Healthbars markers for every supported enemy and enables all supported Healthbars features, DoTs, and debuffs

Full debug mode still respects **Show DoT/debuff markers on vanilla boss health bars**. Other existing Psykhanium settings continue to apply normally.

When **Only active in Psykhanium** is enabled, custom Healthbars markers and Healthbars indicators on vanilla boss bars are hidden outside the Psykhanium.

### Color selection
- **Warpfire**: `Warp-Core` / `Soulblaze Cyan` / `Sanctified Cerulean` (default) / `Ethereal Blue` / `Peril Purple`
- **Sanctification**: `Old Gold` (default) / `Pale Gold` / `Amber Gold`

### Damage numbers, DPS report and info label: sizes and colors
The settings stand under **Show damage numbers**, **Show DPS report** and **Show info label** in the **General** tab and apply to all enemies. Everything is as before until you change it. The healthbars are hidden while the options are open, so a change shows once you close them.

- **Size (%)**: one each for **Normal hits**, **Critical hits**, **Weakspot hits**, the **DPS report** and the **Info label**. Range: `50-200`, default: `100`, in steps of `5`. The distances grow and shrink with the texts, and the indicators above the info label move with it.
- **Color**: one each for the same five texts, with an opacity (A). Defaults: white for normal hits, orange for critical hits, yellow for weakspot hits, white for the DPS report and the info label. At opacity `0` a text is hidden and takes no room, so you can show only critical hits, for example. A critical hit on a weakspot counts as a critical hit.
- **Animation of new damage numbers**: `Full` (default) lets each new number appear much larger and shrink to its size within 0.2 seconds, `Small` makes this much weaker, `Off` shows it at its size at once. The newest number stays a little larger than older ones of the same size.
- **Damage numbers per enemy**: how many an enemy shows at most, `All` (default), `1` to `6`, `8` or `10`. When a new one comes, the oldest disappears. Useful when many DoTs make the row very long.

**For a calmer screen** set **Animation of new damage numbers** to `Off`, **Damage numbers per enemy** to `3` and all five sizes to about `70`.

Damage numbers show everyone's damage to the enemy, not only yours. Their size follows the screen's resolution, not the game's HUD scale.

### Shield healthbars

Enemies with shield health display a thin white shield layer over the main healthbar. Its width follows the remaining shield percentage. Shield damage triggers the same temporary marker-visibility window as health damage.

### Display duration

Healthbars uses separate timers for the normal post-kill marker UI and the final DPS report:

- **Post-kill display duration**: controls how long the normal Healthbars UI remains visible after an enemy dies. This includes the healthbar, info label, damage numbers, and status indicators. Range: `0-10` seconds, default: `0`, adjustable in `0.2` second steps. Set it to `0` to hide the normal post-kill UI immediately.
- **DPS report duration**: controls how long the final DPS result remains visible after an enemy dies. Range: `0-10` seconds, default: `3.0`, adjustable in `0.2` second steps. This setting is shown below **Show DPS report**.

The two timers are independent. For example, with **Post-kill display duration** set to `0` and **DPS report duration** set to `3`, the normal marker UI disappears immediately while the DPS result remains visible for up to three seconds.

The marker remains alive for the longer active timer. The DPS duration does not extend marker lifetime when DPS is disabled globally or for that enemy.

Both durations only apply while the enemy unit still exists in the world. Healthbars are anchored to the enemy unit's head node, so when the game removes the body, the marker loses its world anchor and cannot continue rendering in the current implementation.

### Readability options
- **Healthbar width (%)**: how wide the healthbars above enemies are, as a percentage of the normal width. Range: `50-150`, default: `100`, in steps of `5`; a typed number may be in between. Only the width changes: damage numbers, info labels, DPS reports and indicators keep their size, start at the healthbar's left end as before, and can reach past the end of a narrow healthbar. To make the display smaller still, turn off the info label or single indicators. The setting is shown below **Show health bar** and does nothing while that is off, except in the Psykhanium's **Full Healthbars debug display**, which always shows the healthbars. The healthbars are hidden while the options are open, so the new width shows once you close them. An enemy can have a width of its own in the **Enemies** tab (**Own width**). Boss health bars at the top of the screen stay the same.
- **Fade healthbars behind other enemies**: the healthbar of an enemy that nearer enemies cover to about three quarters becomes fainter, with its numbers, label and indicators, so that crowds look less cluttered. Off by default. **Opacity (%)** below it sets how visible a faded healthbar stays: `0-90`, default `40`; at `0` it is hidden. An enemy you hit with a melee or ranged attack comes back at once and stays fully visible for 3 seconds. Explosions, damage over time and companions' attacks don't count. Enemies without a healthbar cover others too: an elite behind a horde fades even if the horde shows no healthbars. Tagged enemies, monsters, captains and other bosses never fade, and boss health bars at the top of the screen don't change. Which enemies are covered is worked out from their positions five times a second, so a healthbar fades or returns a moment after its enemy is hidden or free. In a crowd that moves, healthbars keep changing, and the numbers of a faded one are harder to read.
- **DOT stack number size**: adjusts the font size for Bleed, Chordclaw Bleed, Burn, Phosphor Burn, Sanctification, Warpfire / Soulblaze, and Toxin status text. Range: `10-24`, default: `14`. A number always stays on one line: one that would be too wide for its slot is drawn a little smaller, so three characters such as `~12` are at most size `16`.
- **Debuff stack/time text size**: adjusts the font size for debuff `Stacks` and `Time (s)` display modes. Range: `10-24`, default: `14`. Numbers stay on one line here too.
- **Outlined numbers**: makes the numbers on the DoT and debuff indicators easier to read on light icons and in front of bright backgrounds, on healthbars and boss health bars. `Off` (default) leaves them as they are. `Soft shadow` puts a soft dark shadow behind each number and costs little performance. `Full edge` draws a dark edge around each number: the easiest to read, but it can cost noticeable performance in big fights, as every number is drawn five times. Damage numbers, DPS reports and info labels don't change.
- **DOT numbers only**: hides eligible DOT icons and shows only their number, tinted with the DOT effect color. Effects explicitly configured as `Icon only`, and Phosphor Burn, retain their icon.
- **Show ~ before estimated times**: in missions on Fatshark's servers, most `Time (s)` values are estimates, shown as `~8`. Turn this off to show only the number, `8`; an estimate then looks like an exact time. `?` stays either way. Default: on.
- **Warn before effects end**: the icons of **Brittleness**, **Skullcrusher**, **Thunderstrike**, **Empyric Shock** and **Phosphor Burn** pulse, darker and brighter once a second, shortly before the effect ends, on healthbars and boss health bars. These effects lose everything at once, and a number of stacks or a percentage doesn't tell when. It works with every display option, `Icon only` included, and the number stays as it is. Default: on.
  - **Seconds before the end**: how early the icons start to pulse. Range: `2-4`, in steps of `0.1`, default: `2`. Most of these effects last 5 seconds after the last hit, so with a high value the icons also pulse while you keep attacking.
  - Other DoTs lose their stacks one by one, which their number shows, and don't get the warning. The other debuffs don't get it either: **Electrocuted**, **Weapon Malfunction**, **Increased damage taken** and **Melee damage taken** have no `Time (s)`, and **Stagger** has one only in the Psykhanium, solo play and games you host.
  - Brittleness from several sources gives the warning only when at least half of the shown percentage is about to go.
  - In missions the warning follows the same estimates as `Time (s)`, whatever the setting for `~`, so it can come too early, late or not at all where an estimate is off (see [Known issues](#known-issues)). The most common case: Skullcrusher and Thunderstrike at 8 stacks on large enemies such as Crushers, which not every hit staggers. There is no warning while the time is unknown (`?`).

### Stagger indicator

The optional **Show Stagger** setting is disabled by default. It indicates when an enemy is currently staggered and offers two display modes:
- **Icon only**
- **Time (s)**

In the Psykhanium, solo play, and games where the player is the host, Healthbars uses the authoritative stagger state and can show the remaining stagger time.

Public non-host clients do not receive the authoritative stagger timer. If the optional **Animation Events** mod is installed, Healthbars can instead show an estimated stagger indicator in public non-host games. Estimates are always icon-only, even when **Time (s)** is selected, so the mod never presents a speculative countdown. The estimate clears when the enemy's animation state changes, when `stagger_finished` is received, or after the five-second safety timeout.

Animation Events is optional; authoritative local tracking works without it. The stagger icon uses the fixed blue color `{95, 152, 180}`, matching the weapon inspection UI.

### Vanilla boss health bar indicators

When enabled, Healthbars can also draw the configured DoT and debuff indicators on the game's normal boss health bars.

This is independent from the **Enemies** settings, so players can disable an enemy's custom overhead healthbar, or that enemy entirely, and still see its DoTs and debuffs on the vanilla boss UI. **Show DoT/debuff markers on vanilla boss health bars** is the only master switch for this display.

The vanilla boss indicators reuse the existing status settings:
- Per-effect toggles
- Display modes such as stacks, percent, time, icon-only, and icon + text
- DOT stack number size
- Debuff stack/time text size
- Outlined numbers
- DOT numbers only
- Show ~ before estimated times
- Warn before effects end
- Warpfire and Sanctification colors

### Display modes (per effect)
Some effects have a display dropdown:
- **Info label**: `Armour type` / `Enemy name`
- **Bleed**: `Stacks` / `Icon only` / `Time (s)`
- **Chordclaw Bleed**: `Stacks` / `Time (s)`
- **Burn**: `Stacks` / `Icon only` / `Time (s)`
- **Phosphor Burn**: `Icon only` / `Time (s)` (defaults to `Icon only`)
- **Sanctification**: `Stacks` / `Time (s)` / `Icon only`
- **Warpfire**: `Stacks` / `Time (s)`
- **Toxin**: `Stacks` / `Icon only` / `Time (s)`
- **Brittleness**: `Stacks` / `Icon + text %` / `Icon only` / `Time (s)`
- **Stagger**: `Icon only` / `Time (s)` (defaults to `Time (s)`; the feature itself is disabled by default)
- **Skullcrusher**: `Stacks` / `Percent %` / `Icon only` / `Time (s)`
- **Thunderstrike**: `Stacks` / `Percent %` / `Icon only` / `Time (s)`
- **Melee damage taken**: `Icon + text %` / `Icon only`
- **Increased damage taken**: `Icon + text %` / `Icon only`
- **Empyric Shock**: `Stacks` / `Percent %` / `Time (s)`

With **Alf's DMF Mod Settings Extensions**, the Warpfire and Sanctification color dropdowns and the DoT/debuff display dropdowns include matching colored status icons. Dynamic-color debuffs use their base active color in the dropdown. These icons are a settings-menu enhancement only and do not change indicator behavior.

### Text placement behavior
- `Percent` and `Icon + text %` modes render the text **centered and smaller** inside the icon.
- `Stacks` and `Time (s)` render a **bigger number** in the **bottom-right** of the icon.
- DOT stack numbers use the configured **DOT stack number size**.
- Debuff `Stacks` and `Time (s)` modes use the configured **Debuff stack/time text size**.
- When **DOT numbers only** is enabled, DOT icons are hidden and the stack number or time is centered using the DOT effect color.
- `Time (s)` counts whole seconds, rounded up, until the effect really ends, and never shows `0`. `~8` is an estimate (`8` with **Show ~ before estimated times** off) and `?` means the time is not known; the icon stays with both (see [Time (s) in the Psykhanium and in missions](#time-s-in-the-psykhanium-and-in-missions)). Brittleness from the Mortis Trials grenade alone has no duration, so it shows no number.

### Time (s) in the Psykhanium and in missions

A DoT first runs for its duration, which every new stack starts again, and then loses its stacks one by one. Its time runs until the last stack is gone. **Toxin** counts to the end of the last of its toxins, **Brittleness** to the end of the first of its effects.

How well Healthbars knows a time depends on where the game runs:

- **On your own PC**: the Psykhanium, and missions you host with a solo-play mod. Every time comes from the game itself, longer burns from Mortis Trials boons included. Debuff times are exact. DoT times are exact once the stacks wear off; before that, the last stack can go up to one tick earlier than the number says.
- **On Fatshark's servers**: every official mission, private ones too. The server tells your game when an effect gains or loses a stack, but not every time it is renewed, for example at its maximum. It does tell your game about every hit, your teammates' included, so Healthbars works out from the hits when an effect was renewed. The text says how much is known: `8` is exact, `~8` is an estimate, usually within about one tick, and `?`, which is rare, means that the time is not known. With **Show ~ before estimated times** off, an estimate shows as `8` too.

In missions on Fatshark's servers you see:

| Effect | `Time (s)` shows |
|---|---|
| **Skullcrusher**, **Thunderstrike** | A number below 8 stacks, an estimate (`~5`) at 8 |
| **Empyric Shock** | A number below 5 stacks, an estimate at 5 |
| **Brittleness** | A number, or an estimate when an effect at its maximum could end first, as with phosphor or a shotgun's special shell from the first hit |
| **Burn**, **Warpfire**, **Phosphor Burn**, **Chordclaw Bleed** | An estimate, which starts again with every new stack and every hit that renews the effect |
| **Bleed**, **Sanctification**, **Toxin** | An estimate, which starts again with every new stack |
| **Stagger** | No time (see [Stagger indicator](#stagger-indicator)) |

While hits keep renewing an effect at its maximum, its estimate starts again each time; it counts down once they stop. Where an estimate can be further off is under [Known issues](#known-issues).

You still see `?` in two cases:

- **After joining a mission in progress**: the server does not say how long the effects already on enemies have been there. They show `?` until they gain a stack, end or, except for **Bleed**, **Sanctification** and **Toxin**, are renewed by a hit. So do effects applied in the first two seconds after your HUD appears.
- **When the time of Phosphor Burn or of a debuff has run out but the effect is still there**: it was renewed in a way your game could not see. The next hit that renews it brings the number back. The other DoTs then show the time their remaining stacks still need.

Four effects have no `Time (s)`. **Weapon Malfunction** ends at a moment only the server knows. **Electrocuted** and **Increased damage taken** each combine many effects that end at different times. For **Melee damage taken**, Healthbars does not count the hits that renew it.

---

## Layout rules: overhead Healthbars marker

- Indicators are displayed in an **8-column grid** with up to **2 rows**.
- If any debuff is active:
  - **Debuffs** occupy the first visual row.
  - **DoTs** shift into the second visual row.
- If no debuff is active:
  - **DoTs** occupy the first visual row.
- Both rows start at the healthbar's left end, whatever its width. A row that is longer than the healthbar (more than 4 indicators at the normal width, more than 2 at 50 %) goes on past its right end.

## Layout rules: vanilla boss health bar indicators

- Darktide 1.14 shows up to six boss health bars: one or two side by side at the top of the screen, and from the third boss on smaller bars below them. Every bar shows the indicators of its own boss.
- On the top bars, the indicators sit in two rows directly above the vanilla boss health bar, at full size.
- DoTs use the upper row when any tracked debuff is active.
- Debuffs use the lower row.
- If no tracked debuff is active, DoTs move to the lower row so they sit closer to the boss health bar.
- With only DoT indicators or only debuff indicators turned on, the top bars keep a single row directly above the bar.
- While the indicators are on, the boss's name sits under its top bar and its grudge marks under the name. Since Darktide 1.14 the game puts the name above the bar, between the indicator rows. With **Show DoT/debuff markers on vanilla boss health bars** off, or every DoT and debuff indicator off, the name and the grudge marks stay where the game puts them.
- A captain's top bar shows a Toughness bar above its health bar. On that bar the two rows sit higher, above the Toughness bar.
- On the smaller bars from the third boss on, the indicators sit in two rows directly above the bar, arranged as on the top bars: DoTs in the upper row and debuffs in the lower one, or DoTs in the lower row when no tracked debuff is active. Those bars show the boss's name below the bar.
- With three or more bosses, the smaller bars 3 and 4 sit a little lower than the game puts them, below the name of the top bar above them, and lower still for each grudge mark that top bar shows. They move back up when the marks go, and their indicators keep their two rows. Bars 5 and 6 stay where the game puts them. With the boss bar indicators off, or every DoT and debuff indicator off, all bars stay where the game puts them.
- The whole boss health display (every bar with its name, grudge marks and indicators) moves down while something else is shown at the top of the screen where the indicator rows would be: the compass in Expeditions, or the "Awaiting Rescue" banner while you spectate. It moves down at once, smoothly over 0.2 s, and back up 1 s after that is gone, over about half a second. It jumps instead of moving smoothly when a boss fight starts, when the HUD comes back after being hidden (the tactical overlay, a menu), and when it needs more room at once (a captain's bar joining the top bars, the indicators turned on, or DoT and debuff indicators both turned on where only one kind was). It also moves for a mission objective's large progress bar at the top of the screen, though no mission of Darktide 1.14.2 shows one.
- A top bar that cannot use this layout keeps the earlier one: the name and the grudge marks stay where the game puts them, and the indicators keep their two rows while those end left of the name, or else move into one row above the name, DoTs first and debuffs after. That happens when a mod that stacks the boss bars into several rows shows more bosses than its top row holds (**Recolor Boss Health Bars** from the fifth boss at its defaults), when another mod moves the boss name, and when another mod already changes how the boss name is drawn.
- No indicator is ever left out on a boss bar. When a row holds more indicators than fit the bar's width at full size (more than 10 over a bar beside another, more than 8 on the bars from the third boss on), its icons and their numbers get smaller, just enough for all of them to fit, from the bar's left end. With fewer, they look exactly as before.
- A boss beyond the shown bars (a seventh, or beyond another mod's bar count) waits without a bar; it can still use the regular head-anchored Healthbars marker when enabled.
- Mods that display more boss health bars, such as **Recolor Boss Health Bars**, are supported. Every displayed bar receives the indicators of its own boss, and Healthbars does not change the number or colors of the bars. It moves no single bar of Recolor Boss Health Bars; the move of the whole boss health display described above takes all of its rows along.
- When such a mod stacks the boss health bars into several rows, bars below the top row use a single indicator row placed directly above their own bar, DoTs first and debuffs after, with all of them (smaller beyond 10), so the indicators do not draw across the bar above them. Bars on the top row follow the same rules as the game's top bars, the earlier layout included.
- With **Literal Blight Marks**, which shows grudge marks as lines of icons and text, its lines move under the boss's name like the game's grudge marks. It spaces the top bars out by its own rules; with three or more bosses every smaller bar under a top bar's name or lines moves down below them, bars 5 and 6 included.

### Ordering
- DoTs: `Bleed` -> `Chordclaw Bleed` -> `Burn` -> `Phosphor Burn` -> `Sanctification` -> `Warpfire` -> `Toxin`
- Debuffs: `Stagger` -> `Brittleness` -> `Damage Taken` -> `Melee Damage Taken` -> `Skullcrusher` -> `Thunderstrike` -> `Empyric Shock` -> `Electrocuted` -> `Weapon Malfunction`

---

## Status reference table (icons + color/state progression)

| Status | Icon | What it detects / measures | Text display options | Color/state progression |
|---|---:|---|---|---|
| **Bleed** | <img src="icons/bleed.png" width="50"> | Regular DoT stacks from `bleed` | `Stacks` / `Icon only` / `Time (s)` | Fixed color, blood red tint. |
| **Chordclaw Bleed** | <img src="icons/chordclaw_bleed.png" width="50" alt="Chordclaw Bleed icon"> | Skitarii Chordclaw `bleed_long`: **9.5s** duration, **18** maximum stacks | `Stacks` / `Time (s)` | Fixed color, blood red tint. Tracked separately from regular Bleed. |
| **Burn** | <img src="icons/burn.png" width="50"> | Regular burn stacks from `flamer_assault`, including compatible companion-applied burn | `Stacks` / `Icon only` / `Time (s)` | Fixed color, orange flame tint. |
| **Phosphor Burn** | <img src="icons/phosphor_burn.png" width="50" alt="Phosphor Burn icon"> | Phosphor Blast Pistol `phosphor_burn`: **20s** duration, maximum **1** stack | `Icon only` / `Time (s)` | Fixed Phosphor-orange tint. Tracked separately from regular Burn and defaults to icon-only. |
| **Sanctification** | <img src="icons/sanctification_color_option_one.png" width="50" alt="Sanctification icon"> | Sister Novitiate's Sanctification stacks from `holy`: maximum **20** stacks. They wear off one per second, starting about a second after the last hit, so `Time (s)` is about one second per stack, and up to one more after further hits. Tracked separately from Burn, although the game treats it as burning. On by default. | `Stacks` / `Time (s)` / `Icon only` | <img src="icons/sanctification_color_option_one.png" width="25"> **Old Gold** (default)<br/><img src="icons/sanctification_color_option_two.png" width="25"> **Pale Gold**<br/><img src="icons/sanctification_color_option_three.png" width="25"> **Amber Gold** |
| **Warpfire (Soulblaze)** | <img src="icons/warpfire_color_option_three.png" width="50"> | DoT stacks from `warp_fire` | `Stacks` / `Time (s)` | <img src="icons/warpfire_color_option_one.png" width="25"> **Warp-Core**<br/><img src="icons/warpfire_color_option_two.png" width="25"> **Soulblaze Cyan**<br/><img src="icons/warpfire_color_option_three.png" width="25"> **Sanctified Cerulean** (default)<br/><img src="icons/warpfire_color_option_four.png" width="25"> **Ethereal Blue**<br/><img src="icons/warpfire_color_option_five.png" width="25"> **Peril Purple** |
| **Toxin** | <img src="icons/toxin.png" width="50"> | Combined DoT stacks from the tracked neurotoxin and exploding toxin interval buffs | `Stacks` / `Icon only` / `Time (s)` | Fixed color, toxic green tint. |
| **Stagger** | <img src="icons/stagger.png" width="50" alt="Stagger icon"> | Authoritative active stagger state and remaining time in the Psykhanium, solo play, and host games; optional Animation Events estimate for public non-host clients | `Icon only` / `Time (s)` | Fixed weapon-inspection blue `{95, 152, 180}`. Public non-host estimates are always icon-only. |
| **Brittleness** | <img src="icons/brittleness_white.png" width="50"> | Combined enemy-side rending from `rending_debuff`, `rending_debuff_medium`, `rending_burn_debuff`, `phosphor_rending_debuff`, `shotgun_special_rending_debuff`, `saw_rending_debuff`, and the supported Horde grenade rending effect. Percentage is converted to equivalent **2.5% stacks**, with caps of **40 stacks** and **100%** total. **Only shown for armor types:** Flak, Carapace, Maniac, Unyielding. | `Stacks` / `Icon + %` / `Icon only` / `Time (s)` | <img src="icons/brittleness_white.png" width="25"> **Below 20%**<br/><img src="icons/brittleness_yellow.png" width="25"> **20-29.9%**<br/><img src="icons/brittleness_orange.png" width="25"> **30-39.9%**<br/><img src="icons/brittleness_red.png" width="25"> **40-59.9%**<br/><img src="icons/brittleness_magenta.png" width="25"> **>=60%** |
| **Electrocuted** | <img src="icons/electrocuted.png" width="50"> | Presence of any keyword in Darktide's electrocution group, including regular electrocution, chain lightning, Arc, Arc Ability, Arc Grenade, and Shock Mine variants | No text | Fixed color, pale electrocuted tint. Presence-only because some arc buffs mark targeting state rather than a ticking DoT. |
| **Weapon Malfunction** | <img src="icons/weapon_malfunction.png" width="50" alt="Weapon Malfunction icon"> | Presence of the `weapon_malfunction` keyword on an enemy breed whose behavior is actually affected: supported shotgunners, stalkers, flamers, gunners, Reaper, Scab Shooter, Radio Operator, Sniper, and Trapper variants | No text | Fixed pale yellow-green tint. Breed-gated to avoid displaying a behavior debuff on enemies where it has no effect. |
| **Skullcrusher** | <img src="icons/skullcrusher_white.png" width="50"> | Stagger damage taken debuff: `increase_damage_received_while_staggered` with fallback `damage_vs_staggered`. **10% per stack**, cap **8**. | `Stacks` / `Percent %` / `Icon only` / `Time (s)` | <img src="icons/skullcrusher_white.png" width="25"> **1-2** / 10-20%<br/><img src="icons/skullcrusher_yellow.png" width="25"> **3-4** / 30-40%<br/><img src="icons/skullcrusher_orange.png" width="25"> **5-6** / 50-60%<br/><img src="icons/skullcrusher_red.png" width="25"> **7-8** / 70-80% |
| **Thunderstrike** | <img src="icons/thunderstrike_white.png" width="50"> | Impact modifier debuff: `increase_impact_received_while_staggered` with fallback `impact_modifier`. **10% per stack**, cap **8**. | `Stacks` / `Percent %` / `Icon only` / `Time (s)` | <img src="icons/thunderstrike_white.png" width="25"> **1-2** / 10-20%<br/><img src="icons/thunderstrike_yellow.png" width="25"> **3-4** / 30-40%<br/><img src="icons/thunderstrike_orange.png" width="25"> **5-6** / 50-60%<br/><img src="icons/thunderstrike_red.png" width="25"> **7-8** / 70-80% |
| **Melee damage taken** | <img src="icons/melee_damage_taken_white.png" width="50"> | Counts active sources: `ogryn_staggering_damage_taken_increase` and `adamant_staggering_enemies_take_more_damage`. Each source adds **+15%** additively. | `Icon + %` / `Icon only` | <img src="icons/melee_damage_taken_white.png" width="25"> **1 source (15%)**<br/><img src="icons/melee_damage_taken_red.png" width="25"> **2 sources (30%)** |
| **Increased damage taken (total)** | <img src="icons/damage_taken_white.png" width="50"> | Computes the combined increase from all supported sources:<br/><br/>**Additive modifiers:**<br/>`ogryn_recieve_damage_taken_increase_debuff` - Soften Them Up, **+15%**<br/>`increase_damage_taken` - Pickaxe weapon special, **+10% per stack**, cap **8**<br/>`broker_passive_toxin_infected_enemies_take_increased_damage_debuff` - Virulent Strain, **+10%**<br/>`hordes_buff_broker_flash_grenade_increase_damage_taken_effect` - Blinding Weakness, **+200% per stack**, cap **6**<br/>`cryptic_servo_skull_debuff` - Servo-Skull attack, **+15%**<br/><br/>**Multipliers:**<br/>`ogryn_taunt_increased_damage_taken_buff` - Valuable Distraction, **+20%**<br/>`adamant_drone_enemy_debuff` - Nuncio-Aquila, **+15%**<br/>`psyker_discharge_damage_debuff` - Warp Rupture, **+10%**<br/>`zealot_bled_enemies_take_more_damage_effect` - Blinded by Blood, **+15%**<br/>`cryptic_overload_keystone_increase_damage_taken_debuff` - Critical Power Overload, **+15%**<br/><br/>**Stacked multiplier:**<br/>`veteran_improved_tag_debuff` - Focus Target, **+5% per stack**, cap **6**<br/><br/>**Enfeeble, +10% while active:**<br/>`psyker_protectorate_spread_chain_lightning_interval_improved`<br/>`psyker_protectorate_spread_charged_chain_lightning_interval_improved`<br/>`psyker_heavy_swings_shock_improved` | `Icon + %` / `Icon only` | <img src="icons/damage_taken_white.png" width="25"> **0-14.9%**<br/><img src="icons/damage_taken_yellow.png" width="25"> **15-29.9%**<br/><img src="icons/damage_taken_orange.png" width="25"> **30-44.9%**<br/><img src="icons/damage_taken_red.png" width="25"> **45-59.9%**<br/><img src="icons/damage_taken_magenta.png" width="25"> **>=60%** |
| **Empyric Shock** | <img src="icons/empyric_shock_white.png" width="50"> | Psyker debuff `psyker_force_staff_quick_attack_debuff`: **+6% warp damage taken per stack**, cap **5**, combined multiplicatively | `Stacks` / `Percent %` / `Time (s)` | <img src="icons/empyric_shock_white.png" width="25"> **1-2** / 6-12%<br/><img src="icons/empyric_shock_yellow.png" width="25"> **3** / 19%<br/><img src="icons/empyric_shock_orange.png" width="25"> **4** / 26%<br/><img src="icons/empyric_shock_red.png" width="25"> **5** / 34% |

---

## Notes / Implementation details
- Healthbars are anchored natively to the enemy **head node** instead of relying on custom world-position logic, which helps prevent the occasional bar-at-the-feet issue.
- Debuff changes trigger the same visibility window as damage, so indicators can appear when a debuff is applied even if the enemy has not taken direct damage yet.
- Debuff-only visibility also supports the **info label**, so armour type or enemy name can appear when a debuff is applied without direct damage.
- **Post-kill display duration** and **DPS report duration** are independent. The normal post-kill UI uses the first timer, the final DPS result uses the second, and the marker remains alive for the longer active timer.
- Neither post-kill timer detaches healthbars from enemy units. The current implementation relies on Fatshark's world marker anchoring to the enemy unit and its head node; once the game despawns that unit/body, there is no valid source transform for the healthbar to follow. Keeping a marker alive past that point would require a different fallback marker system, so Healthbars lets the marker disappear with the body instead of inventing a disconnected position.
- The mod supports **per-enemy feature controls**, grouped by Horde/Roamer, Elite, Special, Monster/Captain, and Ritualist.
- **Healthbar**, **damage numbers**, **DPS**, **info label**, **DoTs**, and **debuffs** can be gated independently for each enemy.
- The existing global healthbar, damage-number, DPS, and info-label settings remain master switches over the corresponding per-enemy options.
- **Enemy name** mode uses the game's localized `breed.display_name`.
- If localization data is missing or broken, the mod hides the label instead of showing internal names or `<unlocalized ...>` placeholders.
- **Armour type** uses the exact last hit zone when that data is available.
- In regular missions, the game does not always provide exact hit-zone data for networked enemies on the client, so armour type may fall back to the enemy's default/body armour instead of a more specific head or limb result.
- **Brittleness** combines separately stacking rending debuffs into one indicator so the player does not have to add multiple percentages mentally. Stack display uses one equivalent stack per **2.5%** rending.
- **Brittleness** is intentionally suppressed on armor types where it is not meaningful.
- **Chordclaw Bleed**, **Phosphor Burn** and **Sanctification** are independent from the regular Bleed and Burn indicators.
- **Electrocuted** uses Darktide's full electrocution keyword group and is **presence-only**.
- **Weapon Malfunction** is **presence-only** and restricted to enemy breeds whose behavior can be changed by the debuff.
- **Stagger** uses authoritative game state where available. Public non-host estimates are deliberately icon-only and require the optional Animation Events mod.
- Companion-applied effects are read from the target's active buffs, so Servo-Skull burn and damage-taken debuffs do not require a normal player weapon source.
- **Warpfire** uses a player-selectable icon tint, with **Sanctified Cerulean** as the default option; **Sanctification** too, with **Old Gold** as the default.
- **Increased damage taken (total)** is a **combined value**, so it can jump between color tiers quickly depending on team debuffs.
- Vanilla Psykhanium damage indicators are suppressed only in the **Psykhanium**, which avoids duplicate bars there while keeping regular mission behavior intact.
- Healthbars uses native DMF nested settings and declares four of its icon packages in its `.mod` file; two more it loads itself, the game's world markers package with the Sanctification icon and the compass's with the soft shadow of **Outlined numbers**. It holds its own reference to each of these packages for the whole game session, so reloading mods never unloads an icon the HUD may still be drawing. After updating from 26.10.24 or older, restart the game once before reloading mods.
- Healthbars places the boss name and grudge marks under the top boss bars while the game draws them, through a small function on the game's boss name. That function stays in place, doing nothing, while Healthbars is disabled, until the game restarts. Boss bars already on screen when a mod reload first brings this layout in keep the earlier layout until the HUD is rebuilt.

## Known issues
- With **Alf's DMF Mod Settings Extensions** and its tabbed settings interface enabled, Healthbars' DMF dropdown icon styling currently overrides ALF's extension-specific dropdown icon coloring. This is a settings-menu presentation issue only.
- With **Alf's DMF Mod Settings Extensions** and its tabbed settings interface enabled, the active Healthbars tab is restored when reopening Mod Options, but the previous scroll position within that tab is not. Native DMF restores the scroll position correctly without ALF's tabbed interface.
- In missions on Fatshark's servers, a `Time (s)` estimate (`~8`) can be off by more than a tick (see [Time (s) in the Psykhanium and in missions](#time-s-in-the-psykhanium-and-in-missions)). The most common cases:
  - **Skullcrusher** and **Thunderstrike** at 8 stacks can read too high on large enemies: only a hit on a staggered enemy renews them, and your game cannot see whether the enemy is staggered. In a test in the Psykhanium, on a Crusher under heavy attacks, the number was too high 28 % of the time, by at most 2.5 seconds; up to 5 is possible.
  - **Burn** and **Warpfire** can read too high, by up to about 4 seconds for Burn and 8 for Warpfire, when two players burn one enemy or after a critical hit with the flame. When you sweep it over a group, they can read too low by as much on the enemies it only brushes.
  - **Toxin** can read up to 2.6 seconds too low in the cloud of Hive Scum's Chem Grenade, when the toxin spreads, or while the needle pistol holds it at 30 stacks. **Bleed** held at 16 stacks and **Sanctification** held at 20, or by some of its sources at 10 or 12, can read too low by up to about 1.5 seconds and 1 second (2.6 with Mortis Trials boons). **Sanctification** can also read 1 second too low after about 20 seconds of hits on one enemy without a break, and by more when a teammate's lasts longer through Mortis Trials boons or a live event.
  - **Brittleness** at 16 stacks can be off by up to 5 seconds in two cases. When a Veteran with Onslaught fires a bolter, bolt pistol or plasma gun into a group, it can read too high on the enemy aimed at and too low, then `?`, on the one the blast reaches first. When only electrocutions that no hit tells of keep it up, such as those of a push by a Skitarius with System Shock, it reads too low, then `?`. Most of a Skitarius's electrocutions are counted.
  - **Burn** on an enemy with 16 or more stacks can read up to 4 seconds too high when a teammate Ogryn with Light 'em Up shoots it after their Point-Blank Barrage has ended.
  - Times count from the last new stack alone on the boss bars while you spectate, and, after you respawn or turn `Time (s)` on during a fight, for effects renewed before that, until the next hit renews them. They then read too low, or show `?`.
  - Rarer: teammates' burns that last longer through Mortis Trials boons or a live event read too low, and hits that land while a menu or the tactical overlay is open are placed in time only roughly.
- **Armour type** in normal missions may reflect the enemy's default/body armour when exact hit-zone data is unavailable on the client.
- With **Outlined numbers** off (the default), percentage text can be hard to read depending on icon color and background contrast; `Soft shadow` or `Full edge` helps.
- Very dense fights can produce a lot of simultaneous information if many status toggles are enabled at once.
- When another mod stacks the vanilla boss health bars into several rows, indicators on the lower rows can overlap their own boss's name, more of its width the more indicators the row holds, and the grudge marks of the bar above. There is not enough room between the rows for the icons to clear them entirely.
- With five or six bosses, the indicators of the outer smaller bars can meet a long mission objective list on the right or long kill messages on the left.
- On top bars that keep the earlier layout (see the layout rules), the indicators can switch between the two rows and the row above the name as effects come and go, when a boss's row length sits at the limit.
- On top bars that keep the earlier layout, a very long boss name on the left bar (for example a weakened Pack Master) can reach the right bar's indicators when those stay in two rows.
- On top bars that keep the earlier layout, many effects on one boss make the indicators small: with 15 at once, about 18 px icons with 10 px numbers above the name on two bars side by side (1080p, HUD scale 100 %), and with 14 about 19 px icons with 11 px numbers. With the name under the bar, all of them show at full size.
- While the boss health display is moved down with three or more bosses, the names of bars 3 and 4 can reach the box in which the game announces a new mission objective below the boss bars, for the few seconds it shows. With **Literal Blight Marks** and five or six bosses, bars 5 and 6 can too, and below the Expedition compass so can the third row of **Recolor Boss Health Bars** (nine or more bosses).
- In Expeditions, the rightmost bar of **Recolor Boss Health Bars**' top row and its name can reach the mission objective list at the top right while the boss health display is moved down below the compass (seen with six bosses). Without the move they would reach the list's top line instead.
- While the boss health display is moved down below the Expedition compass, the name and grudge marks under a top bar can reach the area name the game shows when you enter a new area. While spectating at a reduced HUD scale, or below the compass with a captain's bar, **Literal Blight Marks**' lines under a top bar can reach the box in which a new mission objective is announced, and so can the game's third grudge mark while spectating at HUD scale 50 % with a captain's bar. Below the compass without a captain's bar, and while spectating with one at HUD scale 100 %, its icons beside those lines can reach that box too, which version 1.1.1 does not show.
- In the Mortis Trials, the boss name under a top bar can meet the trials' titles near the top of the screen, as the game's own grudge marks already could.
- With **Compass Range Finder**, its distance boxes below the compass can sit on the moved boss bar, its name and its grudge marks. Set its **Vertical Position** to at least 0.19 at 16:9 or 21:9 (0.21 with a captain's bar, 0.27 with **Literal Blight Marks**, 0.28 with both; the same values are enough at 16:10 and 4:3). Each further target it shows adds a box lower down.
- In Expeditions, the glow of a marked icon on the compass can shade the top few pixels of the boss indicators' upper row.
- Markers in the world, such as objective and ping markers, can pass under the boss health bars, which reach further down the screen while the display is moved.
- With five or six bosses, a top bar's boss name wider than about 457 px could reach the indicator rows of the outer smaller bar 5 or 6. No English boss name is that wide; a weakened Pack Master in some languages may be.
- A boss name 640 px wide or wider would wrap into two lines under its bar and reach the bar and the first grudge mark. No Darktide 1.14.2 boss name is that wide.
- With **Literal Blight Marks** and three or more bosses, Literal Blight Marks logs an error of its own in every frame (the mod framework catches it) and places the top bars by its own spacing; Healthbars follows those places. After a mod reload, after Healthbars is disabled and enabled, or after the boss bar indicators are switched off and on, the smaller bars under a top bar (bars 3 and 4, and 5 and 6 with five or six bosses) sit below where the game's grudge marks would be instead of below Literal Blight Marks' lines for one update.

## Recent additions
- Added sizes and colors for damage numbers (normal, critical and weakspot hits), the DPS report and the info label, a smaller or no animation for new damage numbers, and a limit for the damage numbers of an enemy.
- Healthbars now needs an up-to-date Darktide Mod Framework, from August 2026 or later, for the color settings.
- Added **Fade healthbars behind other enemies**: healthbars of enemies mostly hidden behind other enemies become fainter, for less clutter in crowds. Off by default.
- Where healthbars overlap, the nearest enemy's now lies on top, and icons and numbers lie above all healthbars, so no healthbar covers a number any more. Before, the enemy that had appeared last lay on top, however far away it was.
- Added **Warn before effects end**: the icons of Brittleness, Skullcrusher, Thunderstrike, Empyric Shock and Phosphor Burn pulse shortly before the effect ends. On by default.
- Added **Outlined numbers**: a soft shadow or a dark edge that makes the numbers on the DoT and debuff indicators easier to read. Off by default.
- Numbers on the indicators no longer break into two lines at text sizes above the default `14`.
- Added `Time (s)` to the display options of **Bleed**, **Burn** and **Toxin**, and a display setting for **Warpfire** with `Stacks` (as before) and `Time (s)`.
- `Time (s)` now counts down until an effect really ends, the wearing off of a DoT's last stacks included. In missions, where your game is not told of every renewal, it shows an estimate (`~8`) that starts again with the hits that renew an effect, instead of a countdown that runs out too early, and `?` only when it cannot tell.
- Added **Show ~ before estimated times**, on by default: turned off, an estimate shows only its number, without the `~`.
- Added **Healthbar width (%)**, from 50 to 150, for narrower or wider healthbars above enemies, and **Own width** for single enemies. Damage numbers, labels and indicators keep their size, and boss health bars stay the same.
- Gave each enemy its own heading in the **Enemies** settings and sorted the enemies of each group by name.
- Sorted the **DoT & Debuffs** settings into **General**, **DoTs** and **Debuffs**, and hid each enemy's setting for a feature that is turned off for all enemies in the **General** tab.
- Added support for mods that display more boss health bars, such as **Recolor Boss Health Bars**, including a compact single-row indicator layout for bars that are stacked into additional rows.
- Overhauled the **Enemies** settings with a master enable switch and independent per-enemy controls for healthbars, damage numbers, DPS reports, info labels, DoTs, and debuffs, including automatic migration from the previous display-mode settings.
- Modernized the settings structure for the current DMF release, including native grouping/nested settings and `.mod` package declarations for settings icons while preserving compatibility with **Alf's DMF Mod Settings Extensions**.
- Added a separate **DPS report duration** so the final DPS result can remain visible independently from the normal post-kill healthbar and info-label duration.
- Added an optional **Stagger** indicator with `Icon only` and `Time (s)` modes, authoritative local tracking, and optional Animation Events estimates for public non-host games.
- Added configurable **Psykhanium Healthbar Behavior** and **Only active in Psykhanium** settings.
- Added **Vanguard enemies** and **shield healthbars**.
- Corrected live-mission damage-number colors: critical hits are orange and weakspot hits are yellow.
- Added Darktide 1.12 Skitarii/Cryptic support for **Chordclaw Bleed**, **Phosphor Burn**, grouped **Electrocution**, **Servo-Skull damage taken**, and **Weapon Malfunction**.
- Added independent settings and display modes for **Chordclaw Bleed** and **Phosphor Burn**.
- Added `Stacks` / `Icon only` display choices for regular **Bleed**, **Burn**, and **Toxin**.
- Combined Phosphor and other separately stacking enemy-side rending debuffs into the existing **Brittleness** indicator, using **2.5% per equivalent stack** with **40 stack / 100%** caps.
- Added optional support for **Alf's DMF Mod Settings Extensions**, including localized tabs and colored DoT/debuff dropdown icons.
- Reduced the minimum **Post-kill display duration** to `0`, changed the default to `0`, and added `0.2` second adjustment steps.
- Added optional DoT/debuff indicators for vanilla boss health bars, independent from the custom overhead healthbar.
- Added **Post-kill display duration** to keep the healthbar and info label visible for longer after an enemy dies.
- Improved info-label visibility so armour type or enemy name can appear from debuff-only marker visibility, even before direct damage is dealt.
- Added a configurable **info label** that can show either **armour type** or **enemy name**.
- Added safe localized enemy-name handling to prevent `<unlocalized ...>` strings or internal breed ids from appearing in the HUD.
- Decoupled the info label from damage-number rendering so the label can still display when damage numbers are disabled.
- Added a fallback for **armour type** in regular missions when exact hit-zone data is not available on the client.
- Added support for a broader status suite, including **Bleed**, **Burn**, **Warpfire**, **Toxin**, **Brittleness**, **Electrocuted**, **Skullcrusher**, **Thunderstrike**, **Melee damage taken**, **Increased damage taken**, and **Empyric Shock**.
- Added `Time (s)` display mode for **Skullcrusher** and **Thunderstrike**.
- Added readability options for status text: separate DOT and debuff font sizes, plus an optional DOT numbers-only mode.
- Increased the indicator layout to an **8-column / 2-row** grid.
- Switched healthbar anchoring to the native head node.
- Added a resync path so healthbars can recover more reliably for already-existing enemies when settings or marker state change.

## Future features
- Additional layout and readability options for players who prefer a cleaner or denser HUD.
