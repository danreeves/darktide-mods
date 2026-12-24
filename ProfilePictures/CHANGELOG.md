# ProfilePictures Changelog

## 26.12.24

Fixed an error when another mod, such as WeaponHunter, shows a notification with a character's portrait. Reported by SloughMonster.
Fixed profile pictures being requested over and over in the Party Finder while a member of your group is in the character selection.
Fixed profile pictures sometimes staying missing until a restart after a connection error.
Fixed profile pictures that failed to load once staying missing until a restart.
Fixed a profile picture still appearing in the player HUD if the mod was turned off while it was loading.
Fixed profile pictures being stretched or missing when the `Image proxy URL` can't be reached.
Fixed an `Image proxy URL` of only `http://` not counting as empty.

## 26.10.14

Changed profile pictures of downed or dead players in the player HUD to darken and keep their colours instead of turning grey.
Fixed profile pictures in the player HUD having their edges cut off. Reported by CobaltNinja.
Fixed profile pictures sometimes missing from the player HUD during missions with ShowInsignias installed. Reported by CobaltNinja.
Fixed profile pictures in the Party Finder briefly switching back to the character portrait while scrolling.

## 26.09.29

Added a "Portrait frames" setting to hide the portrait frames in the player HUD, for square, borderless profile pictures.
Added support for hiding the portrait frame and moving or resizing the profile picture separately with HUD Tweaker.
Changed profile pictures in the player HUD to fill the portrait frame, so they appear slightly larger.
Changed "Profile picture size" and "Profile picture background" to apply to the player HUD straight away.
Fixed profile pictures being tinted green on your own player panel during missions.
Fixed profile pictures in the player HUD being stretched when the resized picture couldn't be loaded.

## 26.09.25

Added profile pictures for PlayStation players.
Added a Profile picture size setting to make profile pictures smaller inside the portrait frame.
Added a Profile picture background setting to choose the colour around smaller profile pictures and behind transparent avatars.
Added advanced settings to point the Steam, Xbox and PlayStation profile lookups at your own copy or a mirror of their worker, so pictures keep working if a built-in worker goes down.
Fixed profile pictures being stretched to fit the portrait.
Fixed profile pictures sometimes disappearing in the pre-mission lobby, most often your own.
Fixed profile pictures taking up more memory with every player seen during a session.

## 26.08.24

Fixed an error that could appear when inspecting a player from the Party Finder, by ignoring preview players the profile image loader cannot read a platform from.
Added profile pictures to Party Finder inspect paths that only carry an account ID, by resolving it through the social service the way the Party Finder entries already do.
Fixed Social Menu roster entries falling back to the default portrait frame instead of the equipped one, by restoring the frame texture that the unload of a superseded frame icon resets.

## 26.08.23.1

Fixed an error that prevented profile pictures from loading on the loadout screen when inspecting a player from the Party Finder or the social menu.

## 26.08.23

Improved profile image loading reliability by normalizing problematic Steam CDN URLs, loading public avatar textures without backend authentication, adding graceful fallbacks, and introducing an optional image proxy for Linux/Proton users.
Fixed profile pictures being silently skipped when player presence data is not ready yet and re-enabled profile pictures in the pre-mission lobby with safe handling of reassigned player slots.
Added profile picture support to Find Player search results, including correct portrait frame handling and protection against stale image requests.
Added profile picture support to Party Finder player entries and group previews, including safe cleanup when switching groups, recycling entries, or closing the view.
Added profile picture support to the Social Menu player popup and the character loadout screen when viewing players.
Added separate settings for Player HUD, Social Menu, Lobby, End Screen, Party Finder, and Inventory / Character View, and localized all existing and new settings into all 12 supported Darktide languages.
Added profile pictures to Heretical Idol destruction notifications, controlled by the existing Player HUD setting.

## 0.0.0

Empty changelog.
