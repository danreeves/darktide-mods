# NumericUI Changelog

## 26.12.22

Added a timer for the Skitarius' Medicae Servo-Skull to `Show Blitz duration while active`: counts down the seconds until the ally it is rescuing is back up.
Added `Purgator Servo-Skull text colour` (orange by default) and `Medicae Servo-Skull text colour` (green by default) to the `Blitz Cooldown HUD`.
Added translations of the two new settings for every language the game supports. They are partially AI-generated, because the game only has text for the Servo-Skulls' names.
Changed `Show Blitz duration while active` to show the timers of all active Servo-Skulls next to each other: Noospheric Command, Medicae and Purgator.
Fixed `Show Blitz duration while active` not showing Noospheric Command's timer with the Purgator or Medicae Servo-Skull equipped.

## 26.12.20

Added `Show team's Whip Into Frenzy stacks` to the `Team HUD`, off by default: shows how many Whip Into Frenzy stacks each teammate has, next to the buff's icon, which runs down the time until the next stack drops. "~2" is an estimate, exact ("2") only when your own game hosts the mission, as with SoloPlay, and "?" means some whips may have been missed, for example after joining a mission in progress. Suggested by MaxxJubblies.
Added `Show pickup Stimm duration while active` to the `Stimm Cooldown HUD`, off by default: for every class, the Stimm slot counts down the Combat, Celerity, Concentration and Med Stimms injected into you, each in its own colour, and shows the running Stimm's icon while the slot is empty. Each Stimm's colour and the timer's size and position can be changed. Suggested by Conceptual69.
Added `Show Stimm ready notification` to the `Stimm Cooldown HUD`, on by default: shows a "Cartel Special is ready!" notification when your Cartel Special has recharged. Suggested by Lenser.
Added `Show Gilded Health text` to the `Team HUD`: teammates' Gilded Health ("+N") no longer needs `Show health text`. Your `Show health text` setting is copied to it. Suggested by r4ul0r.
Added `Show proportional Gilded Health bar` to the `Team HUD`, off by default: a bar over the top half of your own and your teammates' health bars shows how much Gilded Health is left, instead of colouring the whole bar gold. Its `Gilded Health colour`, also used for the Gilded Health text, can be the game's gold, a darker gold, a warm gold (default) or a custom colour. Suggested by r4ul0r.
Added `Hide unused Acts of Faith` to the `Ability Cooldown HUD`, on by default: when you play a Sister Novitiate, hides your empty Ability or Blitz slot. Suggested by r4ul0r.
Added translations of the new settings and the Stimm ready notification for every language the game supports. They are partially AI-generated, because the game has no text for most of them.
Fixed the team panels' coherency icon staying out of place after turning off both `Show health text` and `Show toughness text`, until the game was restarted.
Fixed possible errors in other mods while NumericUI rebuilds the HUD, for example after a mods reload or a settings change.

## 26.12.09.1

Changed the Acts of Faith half circle on Sister Novitiate teammates' panels to light the Act in her Ability slot yellow, like her Faith bar, and the one in her Blitz slot white.

## 26.12.09

Added a Faith bar and number to Sister Novitiate teammates' panels, in place of the ability cooldown bar and counter. The number shows her Faith as her own HUD does. Turn off `Show team's Faith as absolute value` to show it as a percentage of her max Faith.
Added a half circle to Sister Novitiate teammates' panels that shows which Acts of Faith she has equipped, in place of the Blitz icon. Turn off `Show team's Acts of Faith` to keep the Blitz icon.
Added duration timers for Shield of Aversion, the Sanctification Grenade's holy vapour and Icon of Purity to `Show ability duration while active` and `Show Blitz duration while active`.
Added Gilded Health ("+N") to teammates' health text.
Added `Show Sister Novitiate tag skull`. The Sister's tag skull no longer follows `Show Veteran tag skull`.
Fixed "placeholder_text" showing over a Sister Novitiate's empty Ability or Blitz slot. Reported by nonamemaddox.
Fixed the dodge reset bar starting part empty with talents that speed up dodge recovery.

## 26.12.08

Fixed errors and missing boss health numbers when three or more bosses have health bars. Reported by gleve0112.
Fixed the ability timer of the Sister Novitiate's Acts of Faith counting to a full Faith pool instead of the Act's cost.
Fixed the Sister Novitiate's Act of Faith in the Blitz slot ignoring the `Blitz Cooldown HUD` settings and losing its Faith fill.
Fixed a Sister Novitiate teammate's ability bar staying full; it now shows how many uses of her Act her Faith pays for.
Fixed ammo pickup notifications saying "rounds" for the Hand Flamer and Meltagun, which now say fuel, and the Stakethrower, which now says stakes.

## 26.11.29

Added `Improved Deployables`, on by default: Ammo Crates and Medical Crates that would give their improved effect, such as from a Veteran's Field Improvisation, show an upgrade icon and a colour on your weapon HUD and on your teammates' panels.

## 26.11.25.2

Fixed the game crashing at startup when NumericUI is near the top of the mod load order. Reported by Ch4do.

## 26.11.25

Added `Show ammo and grenade pickup notifications`, off by default: shows the Ammo Tins, Ammo Stashes and Grenades you and your teammates pick up in the combat feed with the ammo gained, in rounds, shells, grenades, fuel, energy or needles depending on the weapon, and how much ammo each Ammo Crate refills. Grenades show the Blitz charges gained, and so do ammo pickups and Ammo Crates that also refill a Blitz, such as Blades of Faith. Suggested by sindau.
Added `Show Blitz duration while active`, off by default: while your Blitz's effect lasts, its text counts down the seconds it has left. Covers the Refraction Emitter, Servo-Skull orders, Smoke, Immolation and Chem Grenades, and the Voltaic Shock Mine. Suggested by DScrafted.
Added `Active Blitz text colour` and `Blitz cooldown text colour` to the `Blitz Cooldown HUD`.
Added a `Peril Colours` group to the `Team HUD`, with a colour each for low, moderate, high and critical peril, used for a Psyker teammate's peril percent and skull. Suggested by gregghiggins321.
Changed the `Horizontal offset` and `Vertical offset` settings of the `Blitz Cooldown HUD` and `Stimm Cooldown HUD` to go up to ±2000 instead of ±500. Suggested by Larzox.

## 26.10.14

Fixed a crash when a player joins mid-mission and takes over a bot, or a teammate leaves, while `Show detailed team Blitz icons` is on. Reported by Runegorger.
Fixed bots that replace a leaving player showing the peril percent and skull even when they aren't a Psyker.

## 26.10.13

Added `Show team's Blitz charges`, on by default: each teammate's Blitz icon shows how many charges they have left. Thanks to Omerside.
Added `Show detailed team Blitz icons`, off by default, which replaces the small Blitz icons on the team panel with the detailed ones from the weapon HUD.
Changed the ability, Blitz and Stimm cooldown timers to start at the full cooldown and count down faster with recharge speed bonuses such as Augmented Power-Cycle and Static Capacitor Drain, instead of starting lower. Reported by kuli.

## 26.10.12

Added `Show ability duration while active`, on by default: while your combat ability is active, its text counts down the seconds it has left. Suggested by QueriousKelpie.
Added a kill counter to the Blitz cooldown text for Blinder, showing the kills left until your next grenade. Suggested by KarmasBad.
Added a `Stimm Cooldown HUD` for the Hive Scum, with a Stimm cooldown timer, the Stimm's remaining duration, and optional icon and text colours for ready, active and on cooldown. Suggested by thelemming27.
Changed the `Blitz Cooldown HUD` settings to no longer affect the Hive Scum's Stimm. Your current Blitz settings are copied to the new Stimm settings. Reported by Samuel23816.
Fixed `Show peril icon` and `Show peril percent text` not showing anything for Psykers. Reported by bobrock1.
Fixed the reserve ammo counter keeping a leftover digit when dropping below 100, for example showing 199 instead of 99. Reported by benji102491.
Fixed dead and hogtied teammates still showing their health, toughness, ammo, peril and ability cooldown numbers, and ammo sometimes showing as `<ammo_count>`.
Fixed `Show ammo amount from packs and tins` showing nothing at full ammo for a Zealot with Blades of Faith who can still pick up ammo to refill their knives. Reported by ryetart.
Improved the Traditional Chinese translation. Thanks to SyuanTsai.

## 26.10.05

Added an `Ammo text colour` setting to change the colour and opacity of the max ammo text.
NumericUI now requires an up-to-date Darktide Mod Framework.
Fixed `Ability text font size` only taking effect after reloading mods or restarting the game.
Fixed the `Ability cooldown format` and `Blitz cooldown format` timers jumping back up when a temporary recharge speed boost ends, such as Redline Capacitors or leaving a Stimm Field.
Fixed the `Ability cooldown format` timer showing a large, rising number during the Skitarius' Precision Stance. It now stays blank while the stance is active.
Fixed the teammate ability cooldown progress bar and counter being off when a teammate's ability cost is changed, for example by Seer's Presence.
Changed the German names of the max ammo settings.

## 26.09.29.1

Fixed `Ability cooldown format` showing nothing while the second charge of Fury of the Faithful, or of any other ability with more than one charge, recharges.
Changed the teammate ability cooldown progress bar to split into one segment per ability charge, so you can see how many charges a teammate has left and how far the next one has recharged.
Changed the teammate ability cooldown counter to also count down to a teammate's next charge while they still have one left, shown dimmed until they have none.

## 26.09.29

Fixed a crash after the Darktide 1.13.0 update when your combat ability went on cooldown.
Fixed the teammate ability cooldown counter and progress bar, the "timer" option of `Ability cooldown format`, and `Blitz cooldown format` not working after the Darktide 1.13.0 update.
Fixed `Show amount of ammo and grenades gained` not showing picked-up grenades after the Darktide 1.13.0 update.
Fixed an error when placing a medical crate after the Darktide 1.13.0 update, which stopped `Show medical crate radius` from drawing the radius correctly.
Changed teammate ability cooldown timers to count down faster while something speeds up their ability recharge. They still reach zero exactly when the ability is ready.
Changed the teammate ability cooldown bar to show empty while a teammate's cooldown is paused, as the game's own ability icon does.

## 26.08.26

Cut the amount of work NumericUI does every frame. It previously re-derived your ammo, dodge count, ability cooldown, teammate ammo and boss health from scratch on every rendered frame, repeating work the game had already done. Ammo readouts now update from the game's own ammo events, the ammo pickup preview is worked out when you look at a new pickup instead of continuously, Havoc's reduced ammo pickup capacity is read once per mission instead of being re-parsed every frame, ability cooldowns come from the game's ability system rather than NumericUI's own bookkeeping, and the mission timer, dodge count and boss numbers only rebuild their text when the number on screen actually changes. Teammate ammo numbers now refresh ten times a second rather than every frame; everything else updates exactly as immediately as before. Measured over two full missions, NumericUI's own HUD work dropped from 39.4 to 14.2 microseconds per frame, a 64% reduction, with the ammo readout down 92% per call and the ammo pickup preview down 89%.
Fixed the teammate ability cooldown bar and timer being wrong for anyone who was already on cooldown when you joined. NumericUI guessed the full cooldown length from the first value it happened to see, so a player joining part-way through a cooldown got a bar that filled at the wrong rate. It now reads the real cooldown length from the game.
Fixed an error when a teammate panel was removed while the ability cooldown bar was enabled.
Fixed the max ammo text, the ammo icon and the floating "+N" ammo pickup numbers being shared between your weapon slots instead of tracked per weapon. This could place the ammo icon using another weapon's clip size, or show an ammo pickup on the wrong slot.
Fixed the ammo pickup preview permanently overwriting the game's own pickup data with Havoc's reduced ammo capacity, which left it applied to every ammo pickup for the rest of the session.
Completed the translations. Every mod setting is now localized into all 12 languages Darktide supports, filling in the German, Italian, Spanish, Polish, Brazilian Portuguese, Japanese and Korean entries that were missing entirely along with the remaining Russian, French and Chinese gaps.
Fixed severe frame rate drops while dragging the sliders in the mod settings. Changing any setting rebuilt every HUD element from scratch, and a slider commits a new value on every frame of a drag, so a single drag could rebuild the whole HUD hundreds of times. The dodge count and reset timer position and size settings are now applied straight to the existing widgets without any rebuild, and the rebuild that other settings still need waits until you stop changing them.
Added an optional numeric recharge timer to the Blitz HUD, for Blitzes that regenerate their charges over time, such as the Skitarii Integrated Refraction Emitter, the Ogryn Big Friendly Rock, Assail, and grenades replenished by Demolition Stockpile or Lone Wolf. While you are below your maximum number of charges it shows the time until the next charge arrives, restarts for the following charge as each one lands, and disappears once you are back at full. The remaining time is read from the game's own state rather than from hardcoded durations, so talents, buffs and future balance changes are reflected automatically, and effects that instantly hand you a charge are picked up straight away. Blitzes that recharge through the ability itself and Blitzes that recharge through a talent are both covered, even though the game tracks the two in completely different places. It is off by default; the new `Blitz Cooldown HUD` settings turn it on as either a countdown or a percentage, set its font size, move it horizontally and vertically, and can hide the vanilla background gradient behind it. It is placed to the left of the Blitz icon by default so it does not sit on top of the icon or run into the charge counter.
Added `Horizontal offset` and `Vertical offset` settings to the Dodge Count HUD, so the dodge count number can be repositioned to follow the reset timer bar instead of staying in the middle of the screen. Both default to `0`, which keeps the number exactly where it was before. The debug dodge info readout follows the same offsets and stays below the count.
Added a `Horizontal offset` setting to the Dodge Count Reset Timer HUD, so the timer bar can now be moved sideways as well as up and down. It defaults to `0`, which keeps the bar exactly where it was before. This is mainly useful on ultrawide resolutions, where the bar sat too far towards the middle of the screen with no way to move it back next to the rest of the HUD.
Widened the range of the Dodge Count Reset Timer offsets and made them adjustable in steps of one, so the bar can be placed anywhere on screen instead of being limited to a small vertical nudge.
Separated the Dodge Count Reset Timer from the dodge count itself. The timer bar previously only appeared while `Show dodge count` was also enabled; each can now be turned on without the other, and the timer is no longer calculated at all while it is hidden.

## 0.0.0

Empty changelog.
