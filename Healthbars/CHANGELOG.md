# Healthbars Changelog

## 26.12.28

Healthbars now needs a Darktide Mod Framework from August 2026 or later and doesn't load with an older one. If the game was running while you updated Healthbars, restart it before you reload mods.
Reduced Healthbars' performance impact, most of all with many enemies. Reported by belenbelen and Sonicbest222. Thanks to aftensleuken.
Added a Sanctification indicator for the Sister Novitiate's damage over time, on by default. Suggested by dontha3.
Added the DoT and debuff indicators to boss health bars 3 to 6.
Added `Warn before effects end`, on by default: the icons of Brittleness, Skullcrusher, Thunderstrike, Empyric Shock and Phosphor Burn pulse shortly before the effect ends.
Added `Boss healthbar numbering`, on by default: each boss has a number on its boss health bar and on its enemy tag, so you can tell which bar belongs to a tagged boss. Choose `Roman` or `Greek` for other symbols, or `Off` for no numbers.
Added `Fade healthbars behind other enemies`, off by default. Bosses, tagged enemies and enemies you just hit don't fade. Suggested by goob.
Added sizes and colors for damage numbers, the DPS report and the info label.
Added `Damage numbers per enemy` to limit how many damage numbers an enemy shows at once, and `Animation of new damage numbers`: with `Small` new numbers pop up less large, with `Off` they appear at their normal size at once. Suggested by Kara_Pabuc.
Added `Healthbar width (%)`, and `Own width` for single enemies. Suggested by goob.
Added `Outlined numbers`, off by default, to make the numbers on DoT and debuff icons easier to read: `Soft shadow` costs little performance, `Full edge` is the easiest to read but can cost noticeable performance in big fights.
Added `Time (s)` to the display options of Bleed, Burn, Toxin and Warpfire.
Added translations of the new settings for every language the game supports. They are partially AI-generated, because the game has no text for most of them.
Changed `Time (s)`, the display option that shows the seconds left on a DoT or debuff: it now counts until the effect is really gone, instead of running out too early. In missions it is often an estimate (`~8`), or `?` when the time isn't known. Turn off `Show ~ before estimated times` to hide the `~`.
Changed the boss health bars: in the top row, the boss's name and grudge marks are now under the bar, to make room for the DoT and debuff icons above it. All boss health bars move down while the Expedition compass or the "Awaiting Rescue" banner is shown.
Changed the Stagger icon (`Show Stagger`, off by default): in missions it no longer needs the Animation Events mod, so you can remove that mod if you only installed it for Healthbars. Hounds don't show the icon for some staggers. Thanks to aftensleuken.
Changed overlapping healthbars: the nearest enemy's is now on top, and icons and numbers are above all healthbars.
Changed the mod options: each enemy has its own heading, sorted by name, `DoT & Debuffs` has groups, and an enemy's switch is hidden while the same switch in `General` is off. Your settings are kept.
Changed what happens after an error in the healthbars above enemies: they turn off until you respawn or start the next mission, with a message in the chat, instead of crashing the game.
Fixed a crash when reloading mods during play. Reported by ddrtl. Thanks to aftensleuken.
Fixed duplicate healthbars after reloading mods.
Fixed wrong damage numbers and DPS reports on enemies that were already damaged when their healthbar appeared, for example after you respawned, and on enemies with more health than usual, for example in Havoc.
Fixed the DPS report being too high when the enemy was off screen or a menu was open during the fight.
Fixed healthbars blinking when the last DoT or debuff on an enemy ended.
Fixed old damage numbers popping up late when you looked back at an enemy.
Fixed the Increased damage taken indicator missing some effects of the Psyker, Arbitrator, Sister Novitiate and, in the Mortis Trials, Zealot.
Fixed indicators being left out when a boss health bar's row was full, for example with Recolor Boss Health Bars.
Fixed numbers on DoT and debuff icons breaking into two lines at larger text sizes.
Fixed damage numbers overlapping each other and the info label touching the healthbar at a small HUD scale.
Fixed the Stagger icon showing in missions on enemies that only flinched at a hit.
Fixed the game's own healthbars in the Psykhanium not coming back after you turned Healthbars off.
Fixed Healthbars using more memory with every enemy during a mission.

## 26.10.24

Improved Traditional Chinese (zh-tw) translations for DoT and debuff markers, boss health bars, display duration settings, enemy categories, and stagger information. Thanks to SyuanTsai for the translation improvements!
Animation Events is no longer a required mod. You only need it for the estimated stagger display when you're not the host.

## 26.09.29

Fixed the Increased damage taken debuff indicator counting Soften Them Up as +10% instead of its new +15% since the Darktide 1.13 update.
Fixed the Increased damage taken debuff indicator staying white at exactly 15%, such as with Soften Them Up or the Servo-Skull debuff alone.

## 26.08.25

Fixed DoT and debuff indicators no longer appearing on vanilla boss health bars when the matching enemy was disabled in the `Enemies` settings, by making that display independent from the per-enemy feature toggles again. The `Show DoT/debuff markers on vanilla boss health bars` setting is once again the only master switch for it, while the individual DoT and debuff settings decide which indicators appear.
Improved compatibility with mods that show more than the vanilla two boss health bars, such as Recolor Boss Health Bars. When another mod stacks the boss health bars into several rows, the DoT and debuff indicators no longer draw across the bar above them. Bars on the lower rows now show their indicators in a single row directly above their own bar, DoTs first and debuffs after. Bars on the top row and the vanilla one and two boss layouts are unchanged.

## 26.08.21

Overhauled per-enemy settings. Each enemy can now be configured individually with separate toggles for the healthbar, damage numbers, DPS report, info label, DoT indicators, and debuff indicators. This also allows combinations such as DoTs or debuffs without showing a healthbar. Existing enemy display settings are migrated automatically.
Modernized the settings menu for the current Darktide Mod Framework. Settings are now structured around DMF's native grouping and nested settings functionality, icon packages are managed through the mod definition, and settings icon handling has been updated. Compatibility with `Alfs_DMF_Extensions` is preserved.
Added a separate post-kill duration for DPS reports. The new `DPS report duration` setting controls how long the final DPS result remains visible after an enemy dies, independently from the normal post-kill healthbar and info label duration. It defaults to 3 seconds and can be configured from 0 to 10 seconds.

## 0.0.0

Empty changelog.
