-- The status indicators' icons and colours as Healthbars.lua sets them: `mod.textures` (lines 56-73)
-- and the table `refresh_colors` builds into `mod.colors` on load and on every setting change
-- (lines 357-383; the Warpfire tints at 74-80, Sanctification's at 83-87). test_status_parity.lua
-- checks that the loaded Healthbars.lua builds the same tables, so a change there shows up as a
-- failed test here.

local textures = {
	bleed = "content/ui/materials/icons/presets/preset_13",
	chordclaw_bleed = "content/ui/materials/icons/item_types/scars",
	burn = "content/ui/materials/icons/presets/preset_20",
	phosphor_burn = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_rotten_armor",
	sanctification = "content/ui/materials/hud/interactions/icons/penances",
	warpfire = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_ember",
	toxin = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_nurgle",
	electrocuted = "content/ui/materials/icons/presets/preset_11",
	weapon_malfunction = "content/ui/materials/icons/circumstances/darkness_01",
	brittleness = "content/ui/materials/icons/presets/preset_04",
	stagger = "content/ui/materials/icons/throwables/hud/small/party_psyker",
	skullcrusher = "content/ui/materials/icons/presets/preset_05",
	thunderstrike = "content/ui/materials/icons/presets/preset_18",
	melee_damage_taken = "content/ui/materials/icons/presets/preset_01",
	damage_taken = "content/ui/materials/icons/presets/preset_14",
	empyric_shock = "content/ui/materials/icons/presets/preset_12",
}

local warpfire_options = {
	warpfire_color_option_one = { 255, 200, 255, 255 },
	warpfire_color_option_two = { 255, 0, 230, 255 },
	warpfire_color_option_three = { 255, 80, 160, 255 },
	warpfire_color_option_four = { 255, 45, 140, 255 },
	warpfire_color_option_five = { 255, 138, 43, 226 },
}

local sanctification_options = {
	sanctification_color_option_one = { 255, 196, 195, 108 },
	sanctification_color_option_two = { 255, 238, 232, 170 },
	sanctification_color_option_three = { 255, 232, 188, 109 },
}

local COLOR_BLEED = { 255, 255, 0, 0 }
local COLOR_BURN = { 255, 255, 102, 0 }
local COLOR_PHOSPHOR_BURN = { 255, 255, 130, 20 }
local COLOR_TOXIN = { 255, 0, 255, 0 }
local COLOR_ELECTROCUTED = { 255, 255, 235, 245 }
local COLOR_WEAPON_MALFUNCTION = { 255, 255, 245, 80 }

-- A new table each call, like refresh_colors, for the Warpfire option `warpfire_key` and the
-- Sanctification option `sanctification_key` (the settings' values; nil or an unknown value give the
-- default, Warpfire's option three and Sanctification's option one). The constant colours are shared
-- between calls, as there.
local function colors(warpfire_key, sanctification_key)
	local warpfire = warpfire_options[warpfire_key or "warpfire_color_option_three"] or
		warpfire_options.warpfire_color_option_three
	local sanctification = sanctification_options[sanctification_key or "sanctification_color_option_one"] or
		sanctification_options.sanctification_color_option_one

	return {
		bleed = COLOR_BLEED,
		chordclaw_bleed = COLOR_BLEED,
		burn = COLOR_BURN,
		phosphor_burn = COLOR_PHOSPHOR_BURN,
		sanctification = { sanctification[1], sanctification[2], sanctification[3], sanctification[4] },
		warpfire = { warpfire[1], warpfire[2], warpfire[3], warpfire[4] },
		toxin = COLOR_TOXIN,
		electrocuted = COLOR_ELECTROCUTED,
		weapon_malfunction = COLOR_WEAPON_MALFUNCTION,
	}
end

return {
	textures = textures,
	warpfire_options = warpfire_options,
	sanctification_options = sanctification_options,
	colors = colors,
}
