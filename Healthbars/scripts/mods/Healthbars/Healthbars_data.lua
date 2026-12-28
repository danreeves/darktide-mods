--- The mod's settings on DMF's options page, in the tabs General, DoT & Debuffs and Enemies.
local mod = get_mod("Healthbars")
local Breeds = require("scripts/settings/breed/breeds")
local EnemyFeatures = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures")
local enemy_feature_setting_id = EnemyFeatures.setting_id

local horde_and_roamers = {}
local elites = {}
local specials = {}
local monsters = {}
local ritualists = {}

local VANGUARD_BREEDS = {
	cultist_vanguard = true,
	renegade_vanguard = true,
}

local TAB_GENERAL = mod:localize("tab_general")
local TAB_DOT_DEBUFFS = mod:localize("tab_dot_debuffs")
local TAB_ENEMIES = mod:localize("tab_enemies")

local ICON_WARPFIRE = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_ember"
local ICON_BLEED = "content/ui/materials/icons/presets/preset_13"
local ICON_CHORDCLAW_BLEED = "content/ui/materials/icons/item_types/scars"
local ICON_BURN = "content/ui/materials/icons/presets/preset_20"
local ICON_PHOSPHOR_BURN = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_rotten_armor"
local ICON_SANCTIFICATION = "content/ui/materials/hud/interactions/icons/penances"
local ICON_TOXIN = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_nurgle"
local ICON_BRITTLENESS = "content/ui/materials/icons/presets/preset_04"
local ICON_STAGGER = "content/ui/materials/icons/throwables/hud/small/party_psyker"
local ICON_SKULLCRUSHER = "content/ui/materials/icons/presets/preset_05"
local ICON_THUNDERSTRIKE = "content/ui/materials/icons/presets/preset_18"
local ICON_MELEE_DAMAGE_TAKEN = "content/ui/materials/icons/presets/preset_01"
local ICON_DAMAGE_TAKEN = "content/ui/materials/icons/presets/preset_14"
local ICON_EMPYRIC_SHOCK = "content/ui/materials/icons/presets/preset_12"

local ICON_COLOUR_WHITE = { 255, 255, 255, 255 }
local ICON_COLOUR_BLEED = { 255, 255, 0, 0 }
local ICON_COLOUR_CHORDCLAW_BLEED = { 255, 255, 0, 0 }
local ICON_COLOUR_BURN = { 255, 255, 102, 0 }
local ICON_COLOUR_PHOSPHOR_BURN = { 255, 255, 130, 20 }
local ICON_COLOUR_SANCTIFICATION_ONE = { 255, 196, 195, 108 }
local ICON_COLOUR_SANCTIFICATION_TWO = { 255, 238, 232, 170 }
local ICON_COLOUR_SANCTIFICATION_THREE = { 255, 232, 188, 109 }
local ICON_COLOUR_TOXIN = { 255, 0, 255, 0 }
local ICON_COLOUR_STAGGER = { 255, 95, 152, 180 }
local ICON_COLOUR_WARPFIRE_ONE = { 255, 200, 255, 255 }
local ICON_COLOUR_WARPFIRE_TWO = { 255, 0, 230, 255 }
local ICON_COLOUR_WARPFIRE_THREE = { 255, 80, 160, 255 }
local ICON_COLOUR_WARPFIRE_FOUR = { 255, 45, 140, 255 }
local ICON_COLOUR_WARPFIRE_FIVE = { 255, 138, 43, 226 }

--- Builds a dropdown option with a coloured icon.
-- string: text localization key
-- string: value setting's value
-- string: icon icon's material
-- tab: icon_colour ARGB colour
-- treturn: tab
local function dropdown_option(text, value, icon, icon_colour)
	return {
		text = text,
		value = value,
		icon = icon,
		icon_colour = icon_colour,
		icon_style = {
			color = icon_colour,
			default_color = icon_colour,
			hover_color = icon_colour,
			selected_color = icon_colour,
		},
	}
end

--- Builds a text's size setting, in percent of its normal size.
-- string: setting_id setting id, which the tooltip's key starts with
-- treturn: tab
local function text_size(setting_id)
	return {
		setting_id = setting_id,
		type = "numeric",
		default_value = 100,
		range = { 50, 200 },
		step_size_value = 5,
		tooltip = setting_id .. "_tooltip",
	}
end

--- Builds a text's colour and opacity setting.
-- string: setting_id setting id, which the tooltip's key starts with
-- tab: default_value ARGB colour
-- treturn: tab
local function text_color(setting_id, default_value)
	return {
		setting_id = setting_id,
		type = "color",
		default_value = default_value,
		has_alpha = true,
		tooltip = setting_id .. "_tooltip",
	}
end

--- Adds an enemy's settings to a group, under a heading with its name.
-- tab: tbl group's widgets
-- string: breed_name breed name
-- bool: default_enabled whether the enemy is on by default
local function add(tbl, breed_name, default_enabled)
	local enabled = {
		setting_id = enemy_feature_setting_id(breed_name, "enabled"),
		title = "enemy_enabled",
		type = "checkbox",
		default_value = default_enabled,
		sub_widgets = {
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_healthbar"),
				title = "show_bar",
				tooltip = "enemy_feature_global_setting_tooltip",
				type = "checkbox",
				default_value = true,
				sub_widgets = {
					{
						setting_id = enemy_feature_setting_id(breed_name, "own_width"),
						title = "own_width",
						tooltip = "own_width_tooltip",
						type = "checkbox",
						default_value = false,
						sub_widgets = {
							{
								setting_id = enemy_feature_setting_id(breed_name, "width"),
								title = "own_width_percent",
								tooltip = "own_width_percent_tooltip",
								type = "numeric",
								default_value = 100,
								range = { 50, 150 },
								step_size_value = 5,
							},
						},
					},
				},
			},
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_damage_numbers"),
				title = "show_damage_numbers",
				tooltip = "enemy_feature_global_setting_tooltip",
				type = "checkbox",
				default_value = true,
			},
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_dps"),
				title = "show_dps",
				tooltip = "enemy_feature_global_setting_tooltip",
				type = "checkbox",
				default_value = true,
			},
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_info_label"),
				title = "show_armour_type",
				tooltip = "enemy_feature_global_setting_tooltip",
				type = "checkbox",
				default_value = true,
				sub_widgets = {
					{
						setting_id = enemy_feature_setting_id(breed_name, "info_label_content"),
						title = "show_armour_type_display",
						type = "dropdown",
						default_value = "armour_type",
						options = {
							{ text = "display_armour_type", value = "armour_type" },
							{ text = "display_enemy_name", value = "enemy_name" },
						},
					},
				},
			},
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_dots"),
				title = "show_dots",
				type = "checkbox",
				default_value = true,
			},
			{
				setting_id = enemy_feature_setting_id(breed_name, "show_debuffs"),
				title = "show_debuffs",
				type = "checkbox",
				default_value = true,
			},
		},
	}

	tbl[#tbl + 1] = {
		setting_id = enemy_feature_setting_id(breed_name, "heading"),
		title = breed_name,
		type = "group",
		tab = TAB_ENEMIES,
		sub_widgets = { enabled },
	}
end

--- The plain letter that each accented Latin letter in the game's languages is sorted as.
local PLAIN_LETTERS = {}

for plain, accented in pairs({
	a = "ÀÁÂÃÄàáâãäĄą",
	c = "ÇçĆć",
	e = "ÈÉÊËèéêëĘę",
	i = "ÌÍÎÏìíîï",
	l = "Łł",
	n = "ÑñŃń",
	o = "ÒÓÔÕÖòóôõö",
	s = "Śś",
	u = "ÙÚÛÜùúûü",
	y = "Ÿÿ",
	z = "ŹźŻż",
}) do
	for letter in string.gmatch(accented, "[\195-\197][\128-\191]") do
		PLAIN_LETTERS[letter] = plain
	end
end

--- Sorts a group's enemies by the names on the page, whatever their case and accents.
-- Names in other scripts are sorted by their characters' codes.
-- tab: tbl group's widgets
local function sort_by_name(tbl)
	local names = {}

	for i = 1, #tbl do
		local name = string.gsub(mod:localize(tbl[i].title), "[\195-\197][\128-\191]", PLAIN_LETTERS)

		names[tbl[i]] = string.lower(name)
	end

	table.sort(tbl, function(a, b)
		if names[a] == names[b] then
			return a.title < b.title
		end

		return names[a] < names[b]
	end)
end

for breed_name, breed in pairs(Breeds) do
	if breed.tags.minion and not string.match(breed_name, "mutator") then
		local default_value = false
		if breed.tags.elite or breed.tags.special or breed.tags.ritualist then
			default_value = true
		end

		if breed.tags.horde or breed.tags.roamer or VANGUARD_BREEDS[breed_name] then
			add(horde_and_roamers, breed_name, default_value)
		elseif breed.tags.elite then
			add(elites, breed_name, default_value)
		elseif breed.tags.special then
			add(specials, breed_name, default_value)
		elseif breed.tags.monster or breed.tags.captain or breed.tags.cultist_captain then
			add(monsters, breed_name, default_value)
		elseif breed.tags.ritualist then
			add(ritualists, breed_name, default_value)
		end
	end
end

sort_by_name(horde_and_roamers)
sort_by_name(elites)
sort_by_name(specials)
sort_by_name(monsters)
sort_by_name(ritualists)

local widgets = {
	{
		setting_id = "general_settings",
		title = "tab_general",
		type = "group",
		tab = TAB_GENERAL,
		sub_widgets = {
			{
				setting_id = "feature_toggles",
				type = "group",
				tab = TAB_GENERAL,
				sub_widgets = {
					{
						setting_id = "only_active_in_psykhanium",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "psykhanium_healthbar_behavior",
						type = "dropdown",
						default_value = "normal",
						tooltip = "psykhanium_healthbar_behavior_tooltip",
						options = {
							{ text = "psykhanium_healthbar_behavior_normal", value = "normal" },
							{ text = "psykhanium_healthbar_behavior_vanilla_only", value = "vanilla_only" },
							{ text = "psykhanium_healthbar_behavior_full_debug", value = "full_debug" },
						},
					},
					{
						setting_id = "show_bar",
						type = "checkbox",
						default_value = true,
						tooltip = "global_feature_setting_tooltip",
						sub_widgets = {
							{
								setting_id = "healthbar_width_scale",
								type = "numeric",
								default_value = 100,
								range = { 50, 150 },
								step_size_value = 5,
								tooltip = "healthbar_width_scale_tooltip",
							},
						},
					},
					{
						setting_id = "fade_covered_healthbars",
						type = "checkbox",
						default_value = false,
						tooltip = "fade_covered_healthbars_tooltip",
						sub_widgets = {
							{
								setting_id = "covered_healthbar_opacity",
								type = "numeric",
								default_value = 40,
								range = { 0, 90 },
								step_size_value = 5,
								tooltip = "covered_healthbar_opacity_tooltip",
							},
						},
					},
					{
						setting_id = "show_vanilla_boss_bar_indicators",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "boss_healthbar_numbering",
						type = "dropdown",
						default_value = "digits",
						tooltip = "boss_healthbar_numbering_tooltip",
						options = {
							{ text = "boss_healthbar_numbering_digits", value = "digits" },
							{ text = "boss_healthbar_numbering_roman", value = "roman" },
							{ text = "boss_healthbar_numbering_greek", value = "greek" },
							{ text = "boss_healthbar_numbering_off", value = "off" },
						},
					},
					{
						setting_id = "post_kill_display_duration",
						type = "numeric",
						default_value = 0,
						range = { 0, 10 },
						decimals_number = 1,
						step_size_value = 0.2,
						tooltip = "post_kill_display_duration_tooltip",
					},
				},
			},
			{
				setting_id = "damage_number_settings",
				type = "group",
				tab = TAB_GENERAL,
				sub_widgets = {
					{
						setting_id = "show_damage_numbers",
						type = "checkbox",
						default_value = true,
						tooltip = "global_feature_setting_tooltip",
						sub_widgets = {
							{
								setting_id = "damage_number_animation",
								type = "dropdown",
								default_value = "full",
								tooltip = "damage_number_animation_tooltip",
								options = {
									{ text = "damage_number_animation_full", value = "full" },
									{ text = "damage_number_animation_small", value = "small" },
									{ text = "damage_number_animation_off", value = "off" },
								},
							},
							{
								setting_id = "damage_number_limit",
								type = "dropdown",
								default_value = "all",
								tooltip = "damage_number_limit_tooltip",
								options = {
									{ text = "damage_number_limit_all", value = "all" },
									{ text = "damage_number_limit_1", value = 1 },
									{ text = "damage_number_limit_2", value = 2 },
									{ text = "damage_number_limit_3", value = 3 },
									{ text = "damage_number_limit_4", value = 4 },
									{ text = "damage_number_limit_5", value = 5 },
									{ text = "damage_number_limit_6", value = 6 },
									{ text = "damage_number_limit_8", value = 8 },
									{ text = "damage_number_limit_10", value = 10 },
								},
							},
							text_size("damage_number_normal_size"),
							text_color("damage_number_normal_color", { 255, 255, 255, 255 }),
							text_size("damage_number_critical_size"),
							text_color("damage_number_critical_color", { 255, 255, 165, 0 }),
							text_size("damage_number_weakspot_size"),
							text_color("damage_number_weakspot_color", { 255, 255, 255, 0 }),
						},
					},
					{
						setting_id = "show_dps",
						type = "checkbox",
						default_value = true,
						tooltip = "global_feature_setting_tooltip",
						sub_widgets = {
							{
								setting_id = "dps_report_duration",
								type = "numeric",
								default_value = 3.0,
								range = { 0, 10 },
								decimals_number = 1,
								step_size_value = 0.2,
							},
							text_size("dps_report_size"),
							text_color("dps_report_color", { 255, 255, 255, 255 }),
						},
					},
					{
						setting_id = "show_armour_type",
						type = "checkbox",
						default_value = true,
						tooltip = "global_feature_setting_tooltip",
						sub_widgets = {
							text_size("info_label_size"),
							text_color("info_label_color", { 255, 255, 255, 255 }),
						},
					},
				},
			},
		},
	},
	{
		setting_id = "dot_debuff_settings",
		type = "group",
		tab = TAB_DOT_DEBUFFS,
		sub_widgets = {
			{
				setting_id = "dot_debuff_general_settings",
				title = "tab_general",
				type = "group",
				tab = TAB_DOT_DEBUFFS,
				sub_widgets = {
					{
						setting_id = "dot_text_font_size",
						type = "numeric",
						default_value = 14,
						range = { 10, 24 },
						step_size_value = 1,
					},
					{
						setting_id = "debuff_text_font_size",
						type = "numeric",
						default_value = 14,
						range = { 10, 24 },
						step_size_value = 1,
					},
					{
						setting_id = "outlined_numbers",
						type = "dropdown",
						default_value = "off",
						tooltip = "outlined_numbers_tooltip",
						options = {
							{ text = "display_outline_off", value = "off" },
							{ text = "display_outline_soft_shadow", value = "soft_shadow" },
							{ text = "display_outline_full_edge", value = "full_edge" },
						},
					},
					{
						setting_id = "dot_numbers_only",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "show_time_estimate_symbol",
						type = "checkbox",
						default_value = true,
						tooltip = "show_time_estimate_symbol_tooltip",
					},
					{
						setting_id = "expiry_warning",
						type = "checkbox",
						default_value = true,
						tooltip = "expiry_warning_tooltip",
						sub_widgets = {
							{
								setting_id = "expiry_warning_seconds",
								type = "numeric",
								default_value = 2,
								range = { 2, 4 },
								decimals_number = 1,
								step_size_value = 0.1,
								tooltip = "expiry_warning_seconds_tooltip",
							},
						},
					},
				},
			},
			{
				setting_id = "dot_settings",
				type = "group",
				tab = TAB_DOT_DEBUFFS,
				sub_widgets = {
					{
						setting_id = "bleed",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "bleed_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_BLEED, ICON_COLOUR_BLEED),
									dropdown_option("display_icon_only", "icon_only", ICON_BLEED, ICON_COLOUR_BLEED),
									dropdown_option("display_time", "time", ICON_BLEED, ICON_COLOUR_BLEED),
								},
							},
						},
					},
					{
						setting_id = "chordclaw_bleed",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "chordclaw_bleed_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_CHORDCLAW_BLEED,
										ICON_COLOUR_CHORDCLAW_BLEED),
									dropdown_option("display_time", "time", ICON_CHORDCLAW_BLEED,
										ICON_COLOUR_CHORDCLAW_BLEED),
								},
							},
						},
					},
					{
						setting_id = "burn",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "burn_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_BURN, ICON_COLOUR_BURN),
									dropdown_option("display_icon_only", "icon_only", ICON_BURN, ICON_COLOUR_BURN),
									dropdown_option("display_time", "time", ICON_BURN, ICON_COLOUR_BURN),
								},
							},
						},
					},
					{
						setting_id = "phosphor_burn",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "phosphor_burn_display",
								type = "dropdown",
								default_value = "icon_only",
								options = {
									dropdown_option("display_icon_only", "icon_only", ICON_PHOSPHOR_BURN,
										ICON_COLOUR_PHOSPHOR_BURN),
									dropdown_option("display_time", "time", ICON_PHOSPHOR_BURN,
										ICON_COLOUR_PHOSPHOR_BURN),
								},
							},
						},
					},
					{
						setting_id = "sanctification",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "sanctification_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_SANCTIFICATION,
										ICON_COLOUR_SANCTIFICATION_ONE),
									dropdown_option("display_time", "time", ICON_SANCTIFICATION,
										ICON_COLOUR_SANCTIFICATION_ONE),
									dropdown_option("display_icon_only", "icon_only", ICON_SANCTIFICATION,
										ICON_COLOUR_SANCTIFICATION_ONE),
								},
							},
							{
								setting_id = "sanctification_color_option",
								type = "dropdown",
								default_value = "sanctification_color_option_one",
								options = {
									dropdown_option("sanctification_color_option_one", "sanctification_color_option_one",
										ICON_SANCTIFICATION, ICON_COLOUR_SANCTIFICATION_ONE),
									dropdown_option("sanctification_color_option_two", "sanctification_color_option_two",
										ICON_SANCTIFICATION, ICON_COLOUR_SANCTIFICATION_TWO),
									dropdown_option("sanctification_color_option_three", "sanctification_color_option_three",
										ICON_SANCTIFICATION, ICON_COLOUR_SANCTIFICATION_THREE),
								},
							},
						},
					},
					{
						setting_id = "warpfire",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "warpfire_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_WARPFIRE, ICON_COLOUR_WARPFIRE_THREE),
									dropdown_option("display_time", "time", ICON_WARPFIRE, ICON_COLOUR_WARPFIRE_THREE),
								},
							},
							{
								setting_id = "warpfire_color_option",
								type = "dropdown",
								default_value = "warpfire_color_option_three",
								options = {
									dropdown_option("warpfire_color_option_one", "warpfire_color_option_one", ICON_WARPFIRE,
										ICON_COLOUR_WARPFIRE_ONE),
									dropdown_option("warpfire_color_option_two", "warpfire_color_option_two", ICON_WARPFIRE,
										ICON_COLOUR_WARPFIRE_TWO),
									dropdown_option("warpfire_color_option_three", "warpfire_color_option_three", ICON_WARPFIRE,
										ICON_COLOUR_WARPFIRE_THREE),
									dropdown_option("warpfire_color_option_four", "warpfire_color_option_four", ICON_WARPFIRE,
										ICON_COLOUR_WARPFIRE_FOUR),
									dropdown_option("warpfire_color_option_five", "warpfire_color_option_five", ICON_WARPFIRE,
										ICON_COLOUR_WARPFIRE_FIVE),
								},
							},
						},
					},
					{
						setting_id = "toxin",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "toxin_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_TOXIN, ICON_COLOUR_TOXIN),
									dropdown_option("display_icon_only", "icon_only", ICON_TOXIN, ICON_COLOUR_TOXIN),
									dropdown_option("display_time", "time", ICON_TOXIN, ICON_COLOUR_TOXIN),
								},
							},
						},
					},
				},
			},
			{
				setting_id = "debuff_settings",
				type = "group",
				tab = TAB_DOT_DEBUFFS,
				sub_widgets = {
					{
						setting_id = "brittleness_indicator",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "brittleness_indicator_display",
								type = "dropdown",
								default_value = "icon_text",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_BRITTLENESS, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_text", "icon_text", ICON_BRITTLENESS, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_only", "icon_only", ICON_BRITTLENESS, ICON_COLOUR_WHITE),
									dropdown_option("display_time", "time", ICON_BRITTLENESS, ICON_COLOUR_WHITE),
								},
							},
						},
					},
					{
						setting_id = "electrocuted",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "weapon_malfunction",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "stagger",
						type = "checkbox",
						default_value = false,
						tooltip = "stagger_tooltip",

						sub_widgets = {
							{
								setting_id = "stagger_display",
								type = "dropdown",
								default_value = "time",
								options = {
									dropdown_option("display_icon_only", "icon_only", ICON_STAGGER, ICON_COLOUR_STAGGER),
									dropdown_option("display_time", "time", ICON_STAGGER, ICON_COLOUR_STAGGER),
								},
							},
						},
					},
					{
						setting_id = "skullcrusher",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "skullcrusher_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_SKULLCRUSHER, ICON_COLOUR_WHITE),
									dropdown_option("display_percent", "percent", ICON_SKULLCRUSHER, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_only", "icon_only", ICON_SKULLCRUSHER, ICON_COLOUR_WHITE),
									dropdown_option("display_time", "time", ICON_SKULLCRUSHER, ICON_COLOUR_WHITE),
								},
							}
						},
					},
					{
						setting_id = "thunderstrike",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "thunderstrike_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_THUNDERSTRIKE, ICON_COLOUR_WHITE),
									dropdown_option("display_percent", "percent", ICON_THUNDERSTRIKE, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_only", "icon_only", ICON_THUNDERSTRIKE, ICON_COLOUR_WHITE),
									dropdown_option("display_time", "time", ICON_THUNDERSTRIKE, ICON_COLOUR_WHITE),
								},
							},
						},
					},
					{
						setting_id = "melee_damage_taken",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "melee_damage_taken_display",
								type = "dropdown",
								default_value = "icon_only",
								options = {
									dropdown_option("display_icon_text", "icon_text", ICON_MELEE_DAMAGE_TAKEN, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_only", "icon_only", ICON_MELEE_DAMAGE_TAKEN, ICON_COLOUR_WHITE),
								},
							}
						},
					},
					{
						setting_id = "damage_taken",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "damage_taken_display",
								type = "dropdown",
								default_value = "icon_text",
								options = {
									dropdown_option("display_icon_text", "icon_text", ICON_DAMAGE_TAKEN, ICON_COLOUR_WHITE),
									dropdown_option("display_icon_only", "icon_only", ICON_DAMAGE_TAKEN, ICON_COLOUR_WHITE),
								},
							},
						},
					},
					{
						setting_id = "empyric_shock",
						type = "checkbox",
						default_value = true,

						sub_widgets = {
							{
								setting_id = "empyric_shock_display",
								type = "dropdown",
								default_value = "stacks",
								options = {
									dropdown_option("display_stacks", "stacks", ICON_EMPYRIC_SHOCK, ICON_COLOUR_WHITE),
									dropdown_option("display_percent", "percent", ICON_EMPYRIC_SHOCK, ICON_COLOUR_WHITE),
									dropdown_option("display_time", "time", ICON_EMPYRIC_SHOCK, ICON_COLOUR_WHITE),
								},
							},
						},
					},
				},
			},
		},
	},
	{
		setting_id = "enemy_settings",
		title = "tab_enemies",
		type = "group",
		tab = TAB_ENEMIES,
		sub_widgets = {
			{
				setting_id = "horde_breeds",
				type = "group",
				tab = TAB_ENEMIES,
				sub_widgets = horde_and_roamers,
			},
			{
				setting_id = "elite_breeds",
				type = "group",
				tab = TAB_ENEMIES,
				sub_widgets = elites,
			},
			{
				setting_id = "special_breeds",
				type = "group",
				tab = TAB_ENEMIES,
				sub_widgets = specials,
			},
			{
				setting_id = "monster_breeds",
				type = "group",
				tab = TAB_ENEMIES,
				sub_widgets = monsters,
			},
			{
				setting_id = "ritualist_breeds",
				type = "group",
				tab = TAB_ENEMIES,
				sub_widgets = ritualists,
			},
		},
	},
}

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	options = {
		widgets = widgets,
	},
}
