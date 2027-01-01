local mod = get_mod("NumericUI")

local color_options = {}
for _, color_name in ipairs(Color.list) do
	table.insert(color_options, {
		text = color_name,
		value = color_name,
	})
end
table.sort(color_options, function(a, b)
	return a.text < b.text
end)

--- Returns a copy of the colour options, so no two dropdowns share a table.
-- treturn: tab
local function get_color_options()
	return table.clone(color_options)
end

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	allow_rehooking = true, -- Hooking objects in hook_require
	options = {
		widgets = {
			{
				setting_id = "team_hud_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "health_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "golden_health_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "proportional_golden_health_bar",
						type = "checkbox",
						default_value = false,
						sub_widgets = {
							{
								setting_id = "golden_health_bar_color",
								type = "dropdown",
								default_value = "warm",
								options = {
									{ text = "golden_health_bar_color_vanilla", value = "vanilla" },
									{ text = "golden_health_bar_color_darker", value = "darker" },
									{ text = "golden_health_bar_color_warm", value = "warm" },
									{ text = "golden_health_bar_color_custom", value = "custom", show_widgets = { 1 } },
								},
								sub_widgets = {
									{
										-- no alpha, like the game's gold
										setting_id = "golden_health_bar_custom_color",
										type = "color",
										default_value = { 255, 218, 165, 32 }, -- ARGB, golden_rod, the warm gold
										has_alpha = false,
									},
								},
							},
						},
					},
					{
						setting_id = "toughness_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "level",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "ammo_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "peril_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "peril_icon",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "ammo_as_percent",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "ability_cd_bar",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "ability_cd_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "faith_as_absolute",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "blitz_charges_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "blitz_hud_icon",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "acts_of_faith_arc",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "team_whip_into_frenzy_stacks",
						type = "checkbox",
						default_value = false,
						sub_widgets = {
							{
								setting_id = "team_whip_into_frenzy_estimate_symbol",
								type = "checkbox",
								default_value = true,
								title = "whip_into_frenzy_estimate_symbol",
								tooltip = "whip_into_frenzy_estimate_symbol_tooltip",
							},
						},
					},
					{
						-- no alpha: the percent after the ammo count is coloured with RGB-only text markup
						setting_id = "peril_color_settings",
						type = "group",
						sub_widgets = {
							{
								setting_id = "peril_color_low",
								type = "color",
								default_value = { 255, 169, 191, 153 }, -- ARGB, terminal_text_body
								has_alpha = false,
							},
							{
								setting_id = "peril_color_moderate",
								type = "color",
								default_value = { 255, 251, 195, 86 }, -- ARGB, ui_hud_warp_charge_low
								has_alpha = false,
							},
							{
								setting_id = "peril_color_high",
								type = "color",
								default_value = { 255, 245, 121, 21 }, -- ARGB, ui_hud_warp_charge_medium
								has_alpha = false,
							},
							{
								setting_id = "peril_color_critical",
								type = "color",
								default_value = { 255, 246, 69, 69 }, -- ARGB, ui_hud_warp_charge_high
								has_alpha = false,
							},
						},
					},
				},
			},
			{
				setting_id = "dodge_count_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "dodge_count",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "dodges_count_up",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "show_efficient_dodges",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "fade_out_max_dodges",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "show_dodge_count_for_infinite_dodge",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "dodge_count_x_offset",
						type = "numeric",
						default_value = 0,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "dodge_count_y_offset",
						type = "numeric",
						default_value = 0,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "debug_dodge_count",
						type = "checkbox",
						default_value = false,
					},
				},
			},
			{
				setting_id = "dodge_count_timer_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "dodge_timer",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "color_start",
						type = "dropdown",
						default_value = "ui_orange_light",
						options = get_color_options(),
					},
					{
						setting_id = "color_end",
						type = "dropdown",
						default_value = "ui_red_light",
						options = get_color_options(),
					},
					{
						setting_id = "dodge_timer_x_offset",
						type = "numeric",
						default_value = 0,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "dodge_timer_y_offset",
						type = "numeric",
						default_value = 30,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "dodge_timer_width",
						type = "numeric",
						default_value = 208,
						range = { 0, 500 },
						step_size_value = 4,
					},
					{
						setting_id = "dodge_timer_height",
						type = "numeric",
						default_value = 9,
						range = { 0, 20 },
					},
					{
						setting_id = "dodge_timer_hide_full",
						type = "checkbox",
						default_value = false,
					},
				},
			},
			{
				setting_id = "player_ammo_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "max_ammo_text",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "ammo_text_font_size",
						type = "numeric",
						default_value = 16,
						range = { 10, 150 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("ammo_text_font_size", new_value)
						end,
						get = function()
							return mod:get("ammo_text_font_size") or 16
						end,
					},
					{
						setting_id = "ammo_text_offset_y",
						type = "numeric",
						default_value = -16,
						range = { -500, 500 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("ammo_text_offset_y", new_value)
						end,
						get = function()
							return mod:get("ammo_text_offset_y") or -16
						end,
					},
					{
						setting_id = "ammo_text_offset_x",
						type = "numeric",
						default_value = 80,
						range = { -500, 500 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("ammo_text_offset_x", new_value)
						end,
						get = function()
							return mod:get("ammo_text_offset_x") or 80
						end,
					},
					{
						setting_id = "ammo_text_color",
						type = "color",
						default_value = { 255, 113, 126, 103 }, -- ARGB, the game's spare ammo colour
						has_alpha = true,
					},
					{
						setting_id = "show_ammo_icon",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_max_ammo_as_percent",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "show_munitions_gained",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_ammo_amount_from_packs",
						type = "checkbox",
						default_value = true,
					},
				},
			},
			{
				setting_id = "ability_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "ability_cooldown_format",
						type = "dropdown",
						default_value = "time",
						options = {
							{ text = "timer", value = "time" },
							{ text = "percent", value = "percent" },
							{ text = "none", value = "none" },
						},
					},
					{
						setting_id = "show_ability_active_timer",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "disable_ability_background_progress",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "hide_empty_faith_abilities",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "ability_cooldown_font_size",
						type = "numeric",
						default_value = 30,
						range = { 20, 50 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("ability_cooldown_font_size", new_value)
						end,
						get = function()
							return mod:get("ability_cooldown_font_size") or 30
						end,
					},
				},
			},
			{
				setting_id = "blitz_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "blitz_cooldown_format",
						type = "dropdown",
						default_value = "none",
						options = {
							{ text = "timer", value = "time" },
							{ text = "percent", value = "percent" },
							{ text = "none", value = "none" },
						},
					},
					{
						setting_id = "show_blitz_active_timer",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "disable_blitz_background_progress",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "blitz_cooldown_font_size",
						type = "numeric",
						default_value = 30,
						range = { 20, 50 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("blitz_cooldown_font_size", new_value)
						end,
						get = function()
							return mod:get("blitz_cooldown_font_size") or 30
						end,
					},
					{
						setting_id = "blitz_cooldown_x_offset",
						type = "numeric",
						default_value = -80,
						range = { -2000, 2000 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("blitz_cooldown_x_offset", new_value)
						end,
						get = function()
							return mod:get("blitz_cooldown_x_offset") or -80
						end,
					},
					{
						setting_id = "blitz_cooldown_y_offset",
						type = "numeric",
						default_value = 0,
						range = { -2000, 2000 },
						step_size_value = 1,
						change = function(new_value)
							mod:set("blitz_cooldown_y_offset", new_value)
						end,
						get = function()
							return mod:get("blitz_cooldown_y_offset") or 0
						end,
					},
					{
						setting_id = "blitz_active_text_color",
						type = "color",
						default_value = { 255, 246, 69, 69 }, -- ARGB, the game's HUD text colour
						has_alpha = true,
					},
					{
						-- no alpha: the text markup that colours each of these timers only takes the other channels
						setting_id = "blitz_purgator_text_color",
						type = "color",
						default_value = { 255, 255, 165, 0 }, -- ARGB
						has_alpha = false,
					},
					{
						setting_id = "blitz_medicae_text_color",
						type = "color",
						default_value = { 255, 38, 205, 26 }, -- ARGB, the Med Stimm's
						has_alpha = false,
					},
					{
						setting_id = "blitz_cooldown_text_color",
						type = "color",
						default_value = { 255, 216, 237, 190 }, -- ARGB, the game's HUD text colour
						has_alpha = true,
					},
				},
			},
			{
				setting_id = "stimm_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "stimm_cooldown_format",
						type = "dropdown",
						default_value = "none",
						options = {
							{ text = "timer", value = "time" },
							{ text = "percent", value = "percent" },
							{ text = "none", value = "none" },
						},
					},
					{
						setting_id = "show_stimm_active_timer",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "disable_stimm_background_progress",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "show_stimm_ready_notification",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "stimm_cooldown_font_size",
						type = "numeric",
						default_value = 30,
						range = { 20, 50 },
						step_size_value = 1,
					},
					{
						setting_id = "stimm_cooldown_x_offset",
						type = "numeric",
						default_value = -80,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "stimm_cooldown_y_offset",
						type = "numeric",
						default_value = 0,
						range = { -2000, 2000 },
						step_size_value = 1,
					},
					{
						setting_id = "stimm_active_text_color",
						type = "color",
						default_value = { 255, 216, 237, 190 }, -- ARGB, the game's HUD text colour
						has_alpha = true,
					},
					{
						setting_id = "stimm_cooldown_text_color",
						type = "color",
						default_value = { 255, 216, 237, 190 }, -- ARGB, the game's HUD text colour
						has_alpha = true,
					},
					{
						setting_id = "stimm_icon_state_colors",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "stimm_ready_icon_color",
						type = "color",
						default_value = { 255, 169, 191, 153 }, -- ARGB, the game's icon colour
						has_alpha = false,
					},
					{
						setting_id = "stimm_active_icon_color",
						type = "color",
						default_value = { 255, 226, 216, 0 },
						has_alpha = false,
					},
					{
						setting_id = "stimm_cooldown_icon_color",
						type = "color",
						default_value = { 255, 246, 69, 69 },
						has_alpha = false,
					},
					{
						setting_id = "show_pickup_stimm_active_timer",
						type = "checkbox",
						default_value = false,
						sub_widgets = {
							{
								setting_id = "pickup_stimm_font_size",
								type = "numeric",
								default_value = 30,
								range = { 20, 50 },
								step_size_value = 1,
							},
							{
								setting_id = "pickup_stimm_x_offset",
								type = "numeric",
								default_value = -80,
								range = { -2000, 2000 },
								step_size_value = 1,
							},
							{
								setting_id = "pickup_stimm_y_offset",
								type = "numeric",
								default_value = 0,
								range = { -2000, 2000 },
								step_size_value = 1,
							},
							{
								-- no alpha: the colours tint the recreated Stimm slot's icon, whose alpha the game owns
								setting_id = "pickup_stimm_combat_color",
								type = "color",
								default_value = { 255, 205, 51, 26 }, -- ARGB, StimmsPickupIcon's
								has_alpha = false,
							},
							{
								setting_id = "pickup_stimm_celerity_color",
								type = "color",
								default_value = { 255, 0, 127, 218 }, -- ARGB, StimmsPickupIcon's
								has_alpha = false,
							},
							{
								setting_id = "pickup_stimm_concentration_color",
								type = "color",
								default_value = { 255, 230, 192, 13 }, -- ARGB, StimmsPickupIcon's
								has_alpha = false,
							},
							{
								setting_id = "pickup_stimm_med_color",
								type = "color",
								default_value = { 255, 38, 205, 26 }, -- ARGB, StimmsPickupIcon's
								has_alpha = false,
							},
						},
					},
				},
			},
			{
				setting_id = "mission_timer",
				type = "group",
				sub_widgets = {
					{
						setting_id = "show_mission_timer",
						type = "checkbox",
						default_value = true,
					},

					{
						setting_id = "mission_timer_in_overlay",
						type = "checkbox",
						default_value = true,
					},
				},
			},
			{
				setting_id = "nameplates",
				type = "group",
				sub_widgets = {
					{
						setting_id = "archetype_icons_in_nameplates",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "color_nameplate",
						type = "checkbox",
						default_value = false,
					},
					{
						setting_id = "nameplate_whip_into_frenzy_stacks",
						type = "dropdown",
						default_value = "off",
						options = {
							{ text = "nameplate_whip_into_frenzy_stacks_off", value = "off" },
							{
								text = "nameplate_whip_into_frenzy_stacks_above",
								value = "above",
								show_widgets = { 1, 2 },
							},
							{
								text = "nameplate_whip_into_frenzy_stacks_before",
								value = "before",
								show_widgets = { 1, 2 },
							},
							{
								text = "nameplate_whip_into_frenzy_stacks_after",
								value = "after",
								show_widgets = { 1, 2 },
							},
						},
						sub_widgets = {
							{
								setting_id = "nameplate_whip_into_frenzy_style",
								type = "dropdown",
								default_value = "icon",
								options = {
									{ text = "nameplate_whip_into_frenzy_style_icon", value = "icon" },
									{
										text = "nameplate_whip_into_frenzy_style_marks",
										value = "marks",
										show_widgets = { 1, 2 },
									},
								},
								sub_widgets = {
									{
										setting_id = "nameplate_whip_into_frenzy_mark_color",
										type = "color",
										default_value = { 255, 216, 237, 190 }, -- ARGB, the game's HUD text colour
										has_alpha = true,
									},
									{
										setting_id = "nameplate_whip_into_frenzy_mark_background_color",
										type = "color",
										default_value = { 200, 91, 121, 82 }, -- ARGB, ui_hud_green_light
										has_alpha = true,
									},
								},
							},
							{
								setting_id = "nameplate_whip_into_frenzy_estimate_symbol",
								type = "checkbox",
								default_value = true,
								title = "whip_into_frenzy_estimate_symbol",
								tooltip = "whip_into_frenzy_estimate_symbol_tooltip",
							},
						},
					},
					{
						setting_id = "companion_nameplates_icon",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "companion_nameplates_name",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "companion_nameplates_screen_clamp",
						type = "checkbox",
						default_value = true,
					},
				},
			},
			{
				setting_id = "pickup_settings",
				type = "group",
				sub_widgets = {
					{
						setting_id = "show_medical_crate_radius",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_ammo_pickup_notifications",
						type = "dropdown",
						default_value = "off",
						options = {
							{ text = "ammo_pickup_notifications_all", value = "all" },
							{ text = "ammo_pickup_notifications_teammates", value = "teammates" },
							{ text = "ammo_pickup_notifications_off", value = "off" },
						},
					},
				},
			},
			{
				setting_id = "improved_deployables_items",
				type = "group",
				sub_widgets = {
					{
						setting_id = "highlight_improved_deployables",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "improved_deployables_annotation",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "improved_deployables_recolor",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "improved_deployables_team_panels",
						type = "checkbox",
						default_value = true,
					},
					{
						-- no alpha: the icon's alpha stays the game's
						setting_id = "improved_ammo_crate_color",
						type = "color",
						default_value = { 255, 144, 238, 144 }, -- ARGB, light_green
						has_alpha = false,
					},
					{
						setting_id = "improved_medical_crate_color",
						type = "color",
						default_value = { 255, 144, 238, 144 }, -- ARGB, light_green
						has_alpha = false,
					},
				},
			},
			{
				setting_id = "boss_health_settings",
				type = "group",
				sub_widgets = {
					{
						setting_id = "show_boss_health_numbers",
						type = "checkbox",
						default_value = true,
					},
				},
			},
			{
				setting_id = "marker_settings",
				type = "group",
				sub_widgets = {
					{
						setting_id = "show_ping_skull",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_vet_ping_skull",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_arb_ping_skull",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_skit_ping_skull",
						type = "checkbox",
						default_value = true,
					},
					{
						setting_id = "show_dauntless_ping_skull",
						type = "checkbox",
						default_value = true,
					},
				},
			},
		},
	},
}
