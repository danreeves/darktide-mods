-- The icons Healthbars draws from a package its .mod file does not declare, each with the package
-- that holds its material in the game's bundles. test_packages.lua checks that Healthbars holds each
-- of these packages for the whole session.
--
-- Sanctification's icon, the Penances wreath (the game draws it for the Penances interaction,
-- scripts/settings/interaction/interaction_templates.lua:178). Measured on build 27321032 (1.14.3):
-- the MurmurHash64A (seed 0) of the material's name, 95b220a7d7238591, against every name_hash in a
-- limn package dump of the game's UI packages: only packages/ui/hud/world_markers/world_markers holds
-- it, of 185 (the same check of presets/preset_13 found inventory_background_view, as known). The
-- player HUDs load that package for the world markers (scripts/ui/hud/hud_elements_player.lua:278);
-- the spectator HUD does not.
return {
	["content/ui/materials/hud/interactions/icons/penances"] = "packages/ui/hud/world_markers/world_markers",
}
