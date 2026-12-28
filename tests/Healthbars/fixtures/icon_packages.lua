-- The icons Healthbars draws from a package its .mod file does not declare, and those of the boss
-- numbers, each with the package that holds its material in the game's bundles. test_packages.lua checks
-- that Healthbars holds each of these packages for the whole session, test_boss_numbers.lua that every
-- icon of the boss numbers is here.
--
-- Sanctification's icon, the Penances wreath (the game draws it for the Penances interaction,
-- scripts/settings/interaction/interaction_templates.lua:178). Measured on build 27321032 (1.14.3):
-- the MurmurHash64A (seed 0) of the material's name, 95b220a7d7238591, against every name_hash in a
-- limn package dump of the game's UI packages: only packages/ui/hud/world_markers/world_markers holds
-- it, of 185 (the same check of presets/preset_13 found inventory_background_view, as known). The
-- player HUDs load that package for the world markers (scripts/ui/hud/hud_elements_player.lua:278);
-- the spectator HUD does not.
--
-- The boss numbers' icons (#370), looked up the same way: the presets 21 to 25 are only in
-- inventory_background_view, the scanner's Greek letters 01 to 24 and its digits 1 and 2 in player_compass
-- and in packages/ui/views/scanner_display_view/scanner_display_view. The digits 3 to 8 were not looked
-- up. The compass, whose HUD element loads player_compass, draws all from 0 to 8
-- (scripts/ui/hud/elements/player_compass/hud_element_player_compass.lua:140).
local packages = {
	["content/ui/materials/hud/interactions/icons/penances"] = "packages/ui/hud/world_markers/world_markers",
}

for i = 21, 25 do
	packages["content/ui/materials/icons/presets/preset_" .. i] =
		"packages/ui/views/inventory_background_view/inventory_background_view"
end

for i = 1, 8 do
	packages["content/ui/materials/backgrounds/scanner/scanner_map_" .. i] =
		"packages/ui/hud/player_compass/player_compass"
end

for i = 1, 24 do
	packages[("content/ui/materials/backgrounds/scanner/scanner_map_greek_%02d"):format(i)] =
		"packages/ui/hud/player_compass/player_compass"
end

return packages
