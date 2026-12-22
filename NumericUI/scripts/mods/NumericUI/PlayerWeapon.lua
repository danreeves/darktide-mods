-- Show maximum ammo
-- Description: Adds your max ammo to your HUD
-- Author: groundskeeper Willie, raindish

local mod = get_mod("NumericUI")
local PLAYER_WEAPON_HUD_DEF_PATH = "scripts/ui/hud/elements/player_weapon/hud_element_player_weapon_definitions"

local backups = mod:persistent_table("player_weapon_hud_backups")

local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local HudElementTeamPlayerPanelSettings =
	require("scripts/ui/hud/elements/team_player_panel/hud_element_team_player_panel_settings")
local HudElementPlayerWeaponHandlerSettings =
	require("scripts/ui/hud/elements/player_weapon_handler/hud_element_player_weapon_handler_settings")
local HudElementPlayerWeaponSettings =
	require("scripts/ui/hud/elements/player_weapon/hud_element_player_weapon_settings")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local FixedFrame = require("scripts/utilities/fixed_frame")
local Hud = require("scripts/utilities/ui/hud")
local MasterItems = require("scripts/backend/master_items")
local TalentSettings = require("scripts/settings/talent/talent_settings")
local BreedActions = require("scripts/settings/breed/breed_actions")
local CharacterStateAssistSettings = require("scripts/settings/character_state/character_state_assist_settings")
local CompanionServoSkullSettings = require("scripts/settings/companion/companion_servo_skull_settings")
local Explosion = require("scripts/utilities/attack/explosion")
local LiquidAreaSettings = require("scripts/settings/liquid_area/liquid_area_settings")
local ProjectileTemplates = require("scripts/settings/projectile/projectile_templates")
local SpecialRulesSettings = require("scripts/settings/ability/special_rules_settings")

local math_abs = math.abs
local math_clamp = math.clamp
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_round = math.round
local pairs = pairs
local rawget = rawget
local string_format = string.format
local table_clone = table.clone
local table_concat = table.concat
local table_insert = table.insert
local table_merge_recursive = table.merge_recursive
local table_remove = table.remove

local AMMO_ICON_MATERIAL = "content/ui/materials/hud/icons/party_ammo"

local ammo_gained_cumulative = false --When true, will use a single widget to show multiple ammo increments
local ammo_gained_data = {
	widget_name = "ammo_gained_1",
	amount = 0,
	display_t = 0,
	offset = { -100.0, 10.0, 10.0 },
	offset_mod = { 0.1, 0.25 },
	offset_slow_mod = { 0.04, 0.2 },
	alpha_multiplier = 1,
}

local ammo_gained_widget_templates = {}
local _ammo_text_widget_names = {}

local AMMO_TEXT_FONT_SIZE_DEFAULT = 16
local AMMO_TEXT_OFFSET_X_DEFAULT = 80
local AMMO_TEXT_OFFSET_Y_DEFAULT = -16
local AMMO_TEXT_COLOR_DEFAULT = { 255, 113, 126, 103 } -- ARGB, the game's spare ammo colour

local BLITZ_COOLDOWN_FONT_SIZE_DEFAULT = 30
local BLITZ_COOLDOWN_X_OFFSET_DEFAULT = -80
local BLITZ_COOLDOWN_Y_OFFSET_DEFAULT = 0
local BLITZ_BUFF_SCAN_INTERVAL = 0.5
local BLITZ_TEXT_COLOR_DEFAULT = { 255, 216, 237, 190 } -- ARGB, the game's HUD text colour

local SERVO_SKULL_ORDER_BUFF = CompanionServoSkullSettings.buffs.base_order_ability_buff_name_player_dummy
local NOOSPHERIC_COMMAND_BUFF = CompanionServoSkullSettings.buffs.shooting_tagging_buff_name
--- Special rule of the skull that shoots, since the Purgator and Medicae are companions too.
local SHOOTING_SKULL_SPECIAL_RULE = SpecialRulesSettings.special_rules.cryptic_servo_skull_hack

--- Duration of the Purgator's flames, and the states its skull shows while flying to its spot and burning there.
local servo_skull_actions = BreedActions.companion_servo_skull
local purgator_flames_action = servo_skull_actions and servo_skull_actions.shoot_flames
local PURGATOR_DURATION = purgator_flames_action and purgator_flames_action.duration
local PURGATOR_SPECIAL_RULE = SpecialRulesSettings.special_rules.cryptic_servo_skull_flamethrower
local PURGATOR_FLAMES_STATE = CompanionServoSkullSettings.STATES.flamethrower
local PURGATOR_FLAMES_SHOOTING_STATE = CompanionServoSkullSettings.STATES.flamethrower_shooting

--- Seconds from the Medicae reaching an ally until they are up, and the effect that runs meanwhile.
local medicae_action = servo_skull_actions and servo_skull_actions.inject_ally
local MEDICAE_RESCUE_DURATION = medicae_action
	and medicae_action.delay_before_reviving + CharacterStateAssistSettings.force_assist_duration
local MEDICAE_EFFECT_NAME = medicae_action and medicae_action.syringe_effect_template_name
local MEDICAE_SPECIAL_RULE = SpecialRulesSettings.special_rules.cryptic_servo_skull_inject_ally

local adamant_blitz_settings = TalentSettings.adamant and TalentSettings.adamant.blitz_ability
local shock_mine_settings = adamant_blitz_settings and adamant_blitz_settings.shock_mine
local SHOCK_MINE_DURATION = shock_mine_settings and shock_mine_settings.duration

local POOL_GRENADE_PROJECTILES = { "fire_grenade", "broker_tox_grenade" }
local pool_liquid_area_by_explosion = {}

for i = 1, #POOL_GRENADE_PROJECTILES do
	local projectile_template = ProjectileTemplates[POOL_GRENADE_PROJECTILES[i]]
	local fuse = projectile_template and projectile_template.damage and projectile_template.damage.fuse

	if fuse and fuse.explosion_template and fuse.liquid_area_template then
		pool_liquid_area_by_explosion[fuse.explosion_template] = fuse.liquid_area_template
	end
end

--- How far from its grenade's explosion a pool can spawn, as the game searches the nav mesh for a spot.
local pool_pairing_reach = math_max(LiquidAreaSettings.nav_mesh_above, LiquidAreaSettings.nav_mesh_below)
	+ LiquidAreaSettings.nav_mesh_lateral
local POOL_PAIRING_DISTANCE_SQ = pool_pairing_reach * pool_pairing_reach
local POOL_PAIRING_TIME = 1

local STIMM_ABILITY_TYPE = "pocketable_ability"
local STIMM_ABILITY_GROUP = "broker_syringe"
local STIMM_BUFF = "syringe_broker_buff"

local STIMM_COOLDOWN_FONT_SIZE_DEFAULT = 30
local STIMM_COOLDOWN_X_OFFSET_DEFAULT = -80
local STIMM_COOLDOWN_Y_OFFSET_DEFAULT = 0
local STIMM_READY_ICON_COLOR_DEFAULT = { 255, 169, 191, 153 } -- ARGB, the game's icon colour
local STIMM_ACTIVE_ICON_COLOR_DEFAULT = { 255, 226, 216, 0 } -- ARGB, ui_terminal_highlight
local STIMM_COOLDOWN_ICON_COLOR_DEFAULT = { 255, 246, 69, 69 } -- ARGB, the game's alert red
local STIMM_TEXT_COLOR_DEFAULT = { 255, 216, 237, 190 } -- ARGB, the game's HUD text colour

--- Seconds the Stimm must be seen empty before a charge counts as recharged, not as a corrected misprediction.
local STIMM_READY_MIN_EMPTY_TIME = 1
--- Icon of the Stimm ready notification, and the package that has it.
-- NumericUI holds the package itself, since the notification feed outlives the HUD that loads it.
local STIMM_READY_ICON = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_stimmed_minions"
local STIMM_READY_ICON_PACKAGE = "packages/ui/hud/tactical_overlay/tactical_overlay"
local STIMM_READY_ICON_PACKAGE_REFERENCE = "NumericUI_stimm_ready_icon"
local STIMM_READY_NOTIFICATION_COLOR = Color.terminal_grid_background(100, true)

local PICKUP_STIMM_SETTING_ID = "show_pickup_stimm_active_timer"
local PICKUP_STIMMS = {
	syringe_power_boost_buff = {
		item_name = "content/items/pocketable/syringe_power_boost_pocketable",
		weapon_template_name = "syringe_power_boost_pocketable",
		color_setting_id = "pickup_stimm_combat_color",
		default_color = { 255, 205, 51, 26 }, -- ARGB
	},
	syringe_speed_boost_buff = {
		item_name = "content/items/pocketable/syringe_speed_boost_pocketable",
		weapon_template_name = "syringe_speed_boost_pocketable",
		color_setting_id = "pickup_stimm_celerity_color",
		default_color = { 255, 0, 127, 218 }, -- ARGB
	},
	syringe_ability_boost_buff = {
		item_name = "content/items/pocketable/syringe_ability_boost_pocketable",
		weapon_template_name = "syringe_ability_boost_pocketable",
		color_setting_id = "pickup_stimm_concentration_color",
		default_color = { 255, 230, 192, 13 }, -- ARGB
	},
	syringe_heal_corruption_buff = {
		item_name = "content/items/pocketable/syringe_corruption_pocketable",
		weapon_template_name = "syringe_corruption_pocketable",
		color_setting_id = "pickup_stimm_med_color",
		default_color = { 255, 38, 205, 26 }, -- ARGB
	},
}
local PICKUP_STIMM_LIST = {}

for _, pickup_stimm in pairs(PICKUP_STIMMS) do
	PICKUP_STIMM_LIST[#PICKUP_STIMM_LIST + 1] = pickup_stimm
end

local NUM_PICKUP_STIMMS = #PICKUP_STIMM_LIST
local PICKUP_STIMM_ICON_PACKAGE_REFERENCE = "NumericUI_pickup_stimm_icon"
local POCKETABLE_SMALL_SLOT = "slot_pocketable_small"
local POCKETABLE_SMALL_ORDER_INDEX =
	HudElementPlayerWeaponHandlerSettings.slots_settings[POCKETABLE_SMALL_SLOT].order_index
local SLOT_NOT_EQUIPPED = "not_equipped"
--- Width of a slot's text box for a line of timers, which would wrap in the default box.
local TIMER_LINE_BOX_WIDTH = 800
local COLOR_RESET = "{#reset()}"

--- Blinder's talent buff, and the buff whose stacks are its kills towards the next grenade.
local BLITZ_KILL_COUNTER_BUFF = "broker_passive_blitz_charge_on_kill"
local BLITZ_KILL_STACK_BUFF = "broker_passive_blitz_charge_on_kill_stack"

local broker_talent_settings = TalentSettings.broker
local flash_grenade_settings = broker_talent_settings
	and broker_talent_settings.blitz
	and broker_talent_settings.blitz.flash_grenade
local blitz_kills_per_charge = flash_grenade_settings and flash_grenade_settings.num_kills

local blitz_kill_texts = {}

for i = 1, blitz_kills_per_charge or 0 do
	blitz_kill_texts[i] = string_format("%d", i)
end

local ammo_offsets_icon = HudElementPlayerWeaponHandlerSettings.ammo_offsets_icon
local AMMO_OFFSET_X_DEFAULT = ammo_offsets_icon.default[1]
local AMMO_OFFSET_X_SHRINK = ammo_offsets_icon.small[1] - AMMO_OFFSET_X_DEFAULT
local AMMO_FONT_SIZE_DEFAULT = HudElementPlayerWeaponSettings.ammo_font_size_default
local AMMO_FONT_SIZE_GROWTH = HudElementPlayerWeaponSettings.ammo_font_size_focused - AMMO_FONT_SIZE_DEFAULT
--- Size and right edge of the upgrade icon per point of the count's font size, measured in game.
local DEPLOYABLE_UPGRADE_ICON_SIZE = 0.716 * 128 / 78
local DEPLOYABLE_UPGRADE_ICON_X = DEPLOYABLE_UPGRADE_ICON_SIZE * 40 / 128 - 0.034
--- Middle of the count's digits below the slot's middle, and how far it rises per point of font size.
local DEPLOYABLE_UPGRADE_ICON_Y = 9.7
local DEPLOYABLE_UPGRADE_ICON_Y_PER_FONT_SIZE = -0.309
--- How much further left a wielded crate's upgrade icon stays than a Blitz's count, measured in game.
local DEPLOYABLE_UPGRADE_ICON_WIELDED_SHIFT = 7.3

local blitz_icon_size = HudElementPlayerWeaponHandlerSettings.icon_size
local blitz_cooldown_style = table_clone(UIFontSettings.hud_body)

blitz_cooldown_style.horizontal_alignment = "right"
blitz_cooldown_style.vertical_alignment = "center"
blitz_cooldown_style.text_horizontal_alignment = "center"
blitz_cooldown_style.text_vertical_alignment = "center"
blitz_cooldown_style.size = { blitz_icon_size[1], blitz_icon_size[2] }
blitz_cooldown_style.font_size = BLITZ_COOLDOWN_FONT_SIZE_DEFAULT
-- drawn above the blitz icon (z 4) and the vanilla cooldown gradient (z 3)
blitz_cooldown_style.offset = { 0, 0, 11 }

local directional_magnitude = 200
for i = 1, 4 do
	directional_magnitude = directional_magnitude * -1

	table_insert(ammo_gained_widget_templates, table_clone(ammo_gained_data))
	ammo_gained_widget_templates[i].widget_name = "ammo_gained_" .. i
	ammo_gained_widget_templates[i].offset_mod[1] = ammo_gained_data.offset_mod[1] + 5 * (i / directional_magnitude)
	ammo_gained_widget_templates[i].offset_mod[2] =
		math_abs(ammo_gained_data.offset_mod[2] + (i / directional_magnitude))
	ammo_gained_widget_templates[i].offset_slow_mod[1] = ammo_gained_data.offset_slow_mod[1]
		+ 5 * (i / directional_magnitude)
	ammo_gained_widget_templates[i].offset_slow_mod[2] =
		math_abs(ammo_gained_data.offset_slow_mod[2] + (i / directional_magnitude))
end

mod:hook_require(PLAYER_WEAPON_HUD_DEF_PATH, function(instance)
	backups.definitions = backups.definitions or table_clone(instance)

	instance.widget_definitions.ammo_icon = UIWidget.create_definition({
		{
			value_id = "ammo_icon",
			style_id = "ammo_icon",
			pass_type = "texture",
			-- this gets set later because it's a retained UI and there would be a static copy otherwise
			-- value = "content/ui/materials/hud/icons/party_ammo",
			value = "content/ui/materials/hud/icons/weapon_icon_container",
			retained_mode = false,
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "right",
				size = HudElementTeamPlayerPanelSettings.ammo_size,
				color = UIHudSettings.color_tint_main_1,
				offset = {
					0,
					0,
					6,
				},
			},
		},
	}, "background")

	instance.widget_definitions.ammo_gained_1 = UIWidget.create_definition({
		{
			value_id = "ammo_gained",
			style_id = "ammo_gained",
			pass_type = "text",
			value = "",
			retained_mode = false,
			style = {
				size = { 100, 20 },
				font_size = 35,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				default_font_size = UIHudSettings.color_tint_main_1,
				text_color = UIHudSettings.player_status_colors["hogtied"], -- AKA green
				offset = { -100, 10, 10 },
			},
		},
	}, "weapon")

	instance.widget_definitions.ammo_gained_2 = UIWidget.create_definition({
		{
			value_id = "ammo_gained",
			style_id = "ammo_gained",
			pass_type = "text",
			value = " ",
			retained_mode = false,
			style = {
				size = { 100, 20 },
				font_size = 35,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				default_font_size = UIHudSettings.color_tint_main_1,
				text_color = UIHudSettings.player_status_colors["hogtied"], -- AKA green
				offset = { -100, 10, 10 },
			},
		},
	}, "weapon")

	instance.widget_definitions.ammo_gained_3 = UIWidget.create_definition({
		{
			value_id = "ammo_gained",
			style_id = "ammo_gained",
			pass_type = "text",
			value = " ",
			retained_mode = false,
			style = {
				size = { 100, 20 },
				font_size = 35,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				default_font_size = UIHudSettings.color_tint_main_1,
				text_color = UIHudSettings.player_status_colors["hogtied"], -- AKA green
				offset = { -100, 10, 10 },
			},
		},
	}, "weapon")

	instance.widget_definitions.ammo_gained_4 = UIWidget.create_definition({
		{
			value_id = "ammo_gained",
			style_id = "ammo_gained",
			pass_type = "text",
			value = " ",
			retained_mode = false,
			style = {
				size = { 100, 20 },
				font_size = 35,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				default_font_size = UIHudSettings.color_tint_main_1,
				text_color = UIHudSettings.player_status_colors["hogtied"], -- AKA green
				offset = { -100, 10, 10 },
			},
		},
	}, "weapon")

	instance.widget_definitions.grenade_gained = UIWidget.create_definition({
		{
			value_id = "grenade_gained",
			style_id = "grenade_gained",
			pass_type = "text",
			value = "",
			retained_mode = false,
			style = {
				size = { 100, 20 },
				font_size = 35,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				default_font_size = UIHudSettings.color_tint_main_1,
				text_color = UIHudSettings.player_status_colors["hogtied"], -- AKA green
				offset = { 120, -110, 10 },
			},
		},
	}, "weapon")

	instance.widget_definitions.blitz_cooldown = UIWidget.create_definition({
		{
			value_id = "blitz_cooldown",
			style_id = "blitz_cooldown",
			pass_type = "text",
			value = "",
			style = blitz_cooldown_style,
		},
	}, "background")

	local icon_definition = backups.definitions.widget_definitions.icon
	local icon_style = icon_definition and icon_definition.style.icon

	if
		icon_style
		and mod.setting("highlight_improved_deployables")
		and mod.setting("improved_deployables_annotation")
	then
		-- the update sizes and places it like a Blitz's count, and gives it the icon's colour
		instance.widget_definitions.deployable_upgrade_icon = UIWidget.create_definition({
			{
				value_id = "texture",
				style_id = "texture",
				pass_type = "texture",
				style = {
					horizontal_alignment = "right",
					vertical_alignment = "center",
					size = { 0, 0 },
					offset = { 0, 0, icon_style.offset[3] + 1 },
					color = { 255, 255, 255, 255 },
				},
			},
		}, "background", {
			-- hidden until the update shows it: a texture pass without a value draws the engine's placeholder texture
			visible = false,
		})
	else
		instance.widget_definitions.deployable_upgrade_icon = nil
	end

	local spare_ammo_style = table_clone(backups.definitions.widget_definitions.ammo_text_1.style.ammo_spare_1)
	local modifier = 0.8

	for i = 1, NetworkConstants.clips_in_use.max_size do
		_ammo_text_widget_names[i] = "ammo_text_" .. i

		local ammo_text_widget_orig = backups.definitions.widget_definitions["ammo_text_" .. i]
		if ammo_text_widget_orig then
			local ammo_text_widget = table_clone(ammo_text_widget_orig)
			UIWidget.add_definition_pass(ammo_text_widget, {
				value_id = "max_ammo",
				style_id = "max_ammo",
				pass_type = "text",
				value = "",
				style = table_merge_recursive(spare_ammo_style, {
					font_size = spare_ammo_style.font_size * modifier,
					default_font_size = spare_ammo_style.default_font_size * modifier,
					focused_font_size = spare_ammo_style.focused_font_size * modifier,
				}),
			})
			instance.widget_definitions["ammo_text_" .. i] = ammo_text_widget
		end
	end
end)

--- Moves and fades the grenades gained text, which shows for 2.5 seconds.
-- number: dt seconds since the last frame
-- tab: widget grenades gained widget
-- tab: data amount shown and how long it has been
-- treturn: bool whether the text has just gone
local function display_grenade_gained(dt, widget, data)
	if data.amount == 0 then
		return false
	end

	local display_t = data.display_t
	local widget_cleared = false

	if display_t < 1.5 then
		widget.style.grenade_gained.offset[2] = widget.style.grenade_gained.offset[2] - (0.1 / display_t)
		widget.style.grenade_gained.offset[1] = widget.style.grenade_gained.offset[1] - (0.2 / display_t)
		data.display_t = display_t + dt
	elseif display_t < 2.5 then
		widget.style.grenade_gained.offset[2] = widget.style.grenade_gained.offset[2] - (0.1 / display_t)
		widget.style.grenade_gained.offset[1] = widget.style.grenade_gained.offset[1] - (0.15 / display_t)
		widget.alpha_multiplier = 2.5 - display_t
		data.display_t = display_t + dt
	else
		widget.style.grenade_gained.offset = { 120, -110, 10 }
		data.display_t = 0
		data.amount = 0
		widget.alpha_multiplier = 1
		widget.content.grenade_gained = " "
		widget_cleared = true
	end

	widget.dirty = true
	return widget_cleared
end

--- Moves and fades an ammo gained text, which shows for 2.5 seconds.
-- number: dt seconds since the last frame
-- tab: widget ammo gained widget
-- tab: data the text's state, described below
-- treturn: bool whether the widget is free again
local function display_ammo_gained(dt, widget, data)
	--[[
	Display an ammo_gained widget based on the information in data, as it is manipulated by the delta time.
	Will display an ammo gained widget for 1.5s, then an additional 1s as it fades. Returns true if the
	widget is no longer displayed, and false if it still requires additional display cycles.

	dt: time since previous update loop
	widget: The ammo_gained widget you wish to update
	data: A block of data containing information about the widget and how it should be updated. Formatted as follows:
	{
		widget_name = string, --The name of the widget
		amount = number, --The amount of ammo to be displayed
		display_t = number, --How long the widget has already been displayed
		offset = {number, number, number}, --The default offset the widget should reset to and start from
		offset_mod = {number, number}, --How the widget offset should be modified in the first 1.5s
		offset_slow_mod = {number, number}, --How the widget offset should be modified in the last 1s
		alpha_multiplier = number --The widget's alpha multiplier (i.e, how visible it should be)
	}
	]]

	if data.amount == 0 then
		return true
	end

	local display_t = data.display_t
	local widget_cleared = false

	if display_t < 1.5 then
		widget.style.ammo_gained.offset[2] = widget.style.ammo_gained.offset[2] - (data.offset_mod[2] / display_t)
		widget.style.ammo_gained.offset[1] = widget.style.ammo_gained.offset[1] - (data.offset_mod[1] / display_t)
		data.display_t = display_t + dt
	elseif display_t < 2.5 then
		widget.style.ammo_gained.offset[2] = widget.style.ammo_gained.offset[2] - (data.offset_slow_mod[2] / display_t)
		widget.style.ammo_gained.offset[1] = widget.style.ammo_gained.offset[1] - (data.offset_slow_mod[1] / display_t)
		data.alpha_multiplier = 2.5 - display_t
		data.display_t = display_t + dt
	else
		widget.style.ammo_gained.offset = table_clone(data.offset)
		data.display_t = 0
		data.amount = 0
		data.alpha_multiplier = 1
		widget.content.ammo_gained = " "
		widget_cleared = true
	end

	widget.alpha_multiplier = data.alpha_multiplier
	widget.dirty = true
	return widget_cleared
end

--- Gives a weapon HUD element its own state for the ammo and grenades gained texts, once.
-- tab: self weapon HUD element
local function _element_state(self)
	if self._numericui_ammo_available then
		return
	end

	local available = {}

	for i = 1, #ammo_gained_widget_templates do
		available[i] = table_clone(ammo_gained_widget_templates[i])
	end

	self._numericui_ammo_available = available
	self._numericui_ammo_active = {}
	self._numericui_ammo_cumulative = table_clone(ammo_gained_data)
	self._numericui_grenade = {
		amount = 0,
		display_t = 0,
	}
end

local setting_colors = {}
local setting_color_sources = {}

--- Returns a colour setting with its channels clamped, or the default for anything but an ARGB table.
-- string: setting_id colour setting
-- tab: default_color ARGB colour
-- treturn: tab ARGB colour, reused for every call with this setting
local function _setting_color(setting_id, default_color)
	local color_setting = mod.setting(setting_id)
	local color = setting_colors[setting_id]

	if not color or color_setting ~= setting_color_sources[setting_id] then
		if not color then
			color = {}
			setting_colors[setting_id] = color
		end

		setting_color_sources[setting_id] = color_setting

		-- anything but an ARGB table keeps the game's colour
		local source = default_color

		if type(color_setting) == "table" then
			source = color_setting

			for i = 1, 4 do
				if type(color_setting[i]) ~= "number" then
					source = default_color
					break
				end
			end
		end

		for i = 1, 4 do
			color[i] = math_clamp(source[i], 0, 255)
		end
	end

	return color
end

--- Copies a colour's channels into another colour.
-- tab: target colour to write to
-- tab: color colour to copy
-- int: first_channel 1 to include alpha, 2 for RGB only
-- treturn: bool whether any channel changed
local function _set_color_channels(target, color, first_channel)
	local changed = false

	for i = first_channel, 4 do
		if target[i] ~= color[i] then
			target[i] = color[i]
			changed = true
		end
	end

	return changed
end

--- Applies the maximum ammo text's size, position and colour settings.
-- tab: self weapon HUD element
local function _update_max_ammo_style(self)
	if not mod.setting("max_ammo_text") then
		return
	end

	local max_ammo_font_size = mod.setting("ammo_text_font_size") or AMMO_TEXT_FONT_SIZE_DEFAULT
	local max_ammo_offset_x = mod.setting("ammo_text_offset_x") or AMMO_TEXT_OFFSET_X_DEFAULT
	local max_ammo_offset_y = mod.setting("ammo_text_offset_y") or AMMO_TEXT_OFFSET_Y_DEFAULT
	local color = _setting_color("ammo_text_color", AMMO_TEXT_COLOR_DEFAULT)
	local widgets_by_name = self._widgets_by_name

	for i = 1, NetworkConstants.clips_in_use.max_size do
		local ammo_text_widget = widgets_by_name[_ammo_text_widget_names[i]]

		if ammo_text_widget then
			local style = ammo_text_widget.style
			local max_ammo_style = style.max_ammo
			local base_y = style.ammo_amount_4.offset[2]

			-- only touch the style when a setting or the clip counter position changes
			if
				max_ammo_style._numericui_font_size ~= max_ammo_font_size
				or max_ammo_style._numericui_offset_x ~= max_ammo_offset_x
				or max_ammo_style._numericui_offset_y ~= max_ammo_offset_y
				or max_ammo_style._numericui_base_y ~= base_y
			then
				max_ammo_style._numericui_font_size = max_ammo_font_size
				max_ammo_style._numericui_offset_x = max_ammo_offset_x
				max_ammo_style._numericui_offset_y = max_ammo_offset_y
				max_ammo_style._numericui_base_y = base_y
				max_ammo_style.font_size = max_ammo_font_size
				max_ammo_style.default_font_size = max_ammo_font_size
				max_ammo_style.focused_font_size = max_ammo_font_size
				max_ammo_style.drop_shadow = true
				-- anchor from the default font size so changing the font size
				-- only resizes the text instead of also moving it
				max_ammo_style.offset[1] = AMMO_TEXT_FONT_SIZE_DEFAULT * 2
					+ (max_ammo_offset_x - AMMO_TEXT_OFFSET_X_DEFAULT)
				max_ammo_style.offset[2] = base_y
					+ AMMO_TEXT_FONT_SIZE_DEFAULT * 1.1
					+ (max_ammo_offset_y - AMMO_TEXT_OFFSET_Y_DEFAULT)
				ammo_text_widget.dirty = true
			end

			local text_color = max_ammo_style.text_color

			if
				text_color[1] ~= color[1]
				or text_color[2] ~= color[2]
				or text_color[3] ~= color[3]
				or text_color[4] ~= color[4]
			then
				text_color[1] = color[1]
				text_color[2] = color[2]
				text_color[3] = color[3]
				text_color[4] = color[4]
				ammo_text_widget.dirty = true
			end
		end
	end
end

--- Updates the text next to the ammo count: the maximum reserve, or the share of all ammo left in percent.
-- tab: self weapon HUD element
-- number: total_current ammo in the clips and the reserve
-- number: total_max maximum of both
local function _update_max_ammo_text(self, total_current, total_max)
	local slot_component = self._slot_component
	local max_reserve = slot_component and slot_component.max_ammunition_reserve
	local show_max_ammo_text = mod.setting("max_ammo_text")
	local show_as_percent = show_max_ammo_text and mod.setting("show_max_ammo_as_percent")
	local widgets_by_name = self._widgets_by_name

	_update_max_ammo_style(self)

	for i = 1, NetworkConstants.clips_in_use.max_size do
		local ammo_text_widget = widgets_by_name[_ammo_text_widget_names[i]]

		if ammo_text_widget then
			local content = ammo_text_widget.content

			if show_max_ammo_text and max_reserve then
				local max_ammo_value

				if show_as_percent then
					if total_max and total_max > 0 then
						max_ammo_value = math_floor(math_min(total_current / total_max * 100, 100))
					else
						max_ammo_value = 0
					end
				else
					max_ammo_value = max_reserve
				end

				-- only rebuild the string when the displayed value changes
				if content._numericui_max_ammo_value ~= max_ammo_value then
					content._numericui_max_ammo_value = max_ammo_value

					if show_as_percent then
						content.max_ammo = string_format("%d%%", max_ammo_value)
					else
						content.max_ammo = string_format("/%d", max_ammo_value)
					end

					ammo_text_widget.dirty = true
				end
			elseif content.max_ammo ~= "" then
				content._numericui_max_ammo_value = nil
				content.max_ammo = ""
				ammo_text_widget.dirty = true
			end
		end
	end

	self._numericui_max_reserve = max_reserve
end

--- Colours the ammo icon by how much ammo is left.
-- tab: self weapon HUD element
-- number: total_current ammo in the clips and the reserve
-- number: total_max maximum of both
local function _update_ammo_icon_color(self, total_current, total_max)
	if not mod.setting("show_ammo_icon") then
		return
	end

	local icon_widget = self._widgets_by_name.ammo_icon

	if not icon_widget then
		return
	end

	if icon_widget.content.ammo_icon ~= AMMO_ICON_MATERIAL then
		icon_widget.content.ammo_icon = AMMO_ICON_MATERIAL
		icon_widget.dirty = true
	end

	local weapon_ammo_fraction = 0

	if total_max and total_max > 0 then
		weapon_ammo_fraction = total_current / total_max
	end

	local color

	if weapon_ammo_fraction > 0.66 then
		color = UIHudSettings.color_tint_main_1
	elseif weapon_ammo_fraction > 0.33 then
		color = UIHudSettings.color_tint_ammo_low
	elseif weapon_ammo_fraction > 0 then
		color = UIHudSettings.color_tint_ammo_medium
	else
		color = UIHudSettings.color_tint_ammo_high
	end

	if color ~= icon_widget.style.ammo_icon.color then
		icon_widget.style.ammo_icon.color = color
		icon_widget.dirty = true
	end
end

--- Returns how many digits an ammo count has, 4 at most.
-- number: value ammo count
-- treturn: int
local function _digit_count(value)
	if value >= 1000 then
		return 4
	elseif value >= 100 then
		return 3
	elseif value >= 10 then
		return 2
	end

	return 1
end

--- Returns the reserve ammo the way vanilla draws it, without the clips in use.
-- tab: self weapon HUD element
-- tab: slot_component weapon slot component
-- number: amount total ammo
-- treturn: number
local function _spare_ammo(self, slot_component, amount)
	local clips_in_use = slot_component.current_ammunition_clips_in_use
	local current_clips = self._current_ammunition_clips
	local spare = amount

	for i = 1, NetworkConstants.clips_in_use.max_size do
		if clips_in_use[i] then
			spare = spare - (current_clips[i] or 0)
		end
	end

	return spare
end

--- Runs only when the ammo or the Blitz's charges change, so gains are worked out here and shown by the update.
mod:hook_safe("HudElementPlayerWeapon", "_set_ammo_amount", function(self, amount, total_max_amount)
	-- called once from init with (nil, nil), before any clip data exists
	if not amount then
		return
	end

	local uses_ammo = self._uses_ammo and not self._infinite_ammo

	if not uses_ammo or self._uses_weapon_special_charges then
		return
	end

	_element_state(self)

	local show_munitions_gained = mod.setting("show_munitions_gained")

	if self._ability and self._ability_type then
		-- grenades and other ability charges
		local prev_charges = self._numericui_prev_grenade or amount

		if show_munitions_gained and amount > prev_charges then
			local grenade = self._numericui_grenade

			grenade.pending = (grenade.pending or 0) + (amount - prev_charges)
		end

		self._numericui_prev_grenade = amount

		return
	end

	local slot_component = self._slot_component
	local max_reserve = slot_component and slot_component.max_ammunition_reserve

	if not max_reserve or max_reserve <= 0 then
		return
	end

	self._numericui_total_current = amount
	self._numericui_total_max = total_max_amount

	local max_clip = self._max_ammunition_clips[1] or 0
	self._numericui_ammo_len = max_clip >= 10 and 3 or 2

	-- the retained reserve digits can keep a stale leading digit when the reserve gains or loses a digit (100 -> 99),
	-- so ammo_text_1 is rebuilt then, as reopening the HUD does
	local spare_digits = _digit_count(_spare_ammo(self, slot_component, amount))

	if self._numericui_spare_digits and self._numericui_spare_digits ~= spare_digits then
		self._numericui_rebuild_ammo_text = true
	end

	self._numericui_spare_digits = spare_digits

	_update_max_ammo_text(self, amount, total_max_amount)
	_update_ammo_icon_color(self, amount, total_max_amount)

	mod._pickup_preview_dirty = true

	local prev_ammo = self._numericui_prev_ammo or amount

	if show_munitions_gained and amount > prev_ammo then
		self._numericui_pending_ammo_gain = (self._numericui_pending_ammo_gain or 0) + (amount - prev_ammo)
	end

	self._numericui_prev_ammo = amount
end)

--- Vanilla places the ammo text here, so everything placed next to it follows.
mod:hook_safe("HudElementPlayerWeapon", "set_wield_anim_progress", function(self, _progress, ui_renderer)
	if self._numericui_rebuild_ammo_text and ui_renderer then
		self._numericui_rebuild_ammo_text = nil

		local ammo_text_widget = self._widgets_by_name.ammo_text_1

		if ammo_text_widget then
			-- the next draw creates the retained text again from the current digits
			UIWidget.destroy(ui_renderer, ammo_text_widget)
			ammo_text_widget.dirty = true
		end
	end

	_update_max_ammo_style(self)

	local ammo_len = self._numericui_ammo_len

	if not ammo_len or not mod.setting("show_ammo_icon") then
		return
	end

	local widgets_by_name = self._widgets_by_name
	local icon_widget = widgets_by_name.ammo_icon
	local ammo_text_widget = widgets_by_name.ammo_text_1

	if not icon_widget or not ammo_text_widget then
		return
	end

	local amount_style = ammo_text_widget.style.ammo_amount_1
	local font_size = amount_style.font_size
	local anchor_x = ammo_text_widget.offset[1]
	local anchor_y = ammo_text_widget.offset[2]

	if
		ammo_len == self._numericui_icon_len
		and font_size == self._numericui_icon_font_size
		and anchor_x == self._numericui_icon_anchor_x
		and anchor_y == self._numericui_icon_anchor_y
	then
		return
	end

	self._numericui_icon_len = ammo_len
	self._numericui_icon_font_size = font_size
	self._numericui_icon_anchor_x = anchor_x
	self._numericui_icon_anchor_y = anchor_y

	local text_width, text_height = UIRenderer.text_size(ui_renderer, "0", amount_style.font_type, font_size)
	local gap_size = font_size * 0.25
	local icon_size = 12
	local char_gap = (ammo_len - 1) * gap_size

	icon_widget.offset[1] = anchor_x - ((text_width * ammo_len) + char_gap)
	icon_widget.offset[2] = anchor_y - text_height + icon_size
	icon_widget.dirty = true
end)

--- Shows ammo just gained, and moves the texts already showing.
-- tab: self weapon HUD element
-- number: dt seconds since the last frame
-- ?number: gained ammo gained since the last call
local function _step_ammo_gained(self, dt, gained)
	local widgets_by_name = self._widgets_by_name

	if ammo_gained_cumulative then
		local data = self._numericui_ammo_cumulative

		if gained then
			data.amount = data.amount + gained
			widgets_by_name.ammo_gained_1.content.ammo_gained = "+" .. data.amount
			data.display_t = (data.display_t + dt) / 2
		end

		display_ammo_gained(dt, widgets_by_name.ammo_gained_1, data)

		return
	end

	local available = self._numericui_ammo_available
	local active = self._numericui_ammo_active

	if gained then
		local widget_data

		if #available > 0 then
			widget_data = table_remove(available)
		else
			-- If more than 4 widgets are already being shown, we reset and use the oldest one.
			widget_data = table_remove(active, 1)
			widget_data.alpha_multiplier = 1
			widgets_by_name[widget_data.widget_name].style.ammo_gained.offset = table_clone(widget_data.offset)
		end

		widget_data.display_t = dt
		widget_data.amount = gained
		table_insert(active, widget_data)
		widgets_by_name[widget_data.widget_name].content.ammo_gained = "+" .. widget_data.amount
	end

	for i = #active, 1, -1 do
		local widget_data = active[i]

		if display_ammo_gained(dt, widgets_by_name[widget_data.widget_name], widget_data) then
			table_insert(available, table_remove(active, i))
		end
	end
end

--- Shows grenades just gained, and moves the text while it shows.
-- tab: self weapon HUD element
-- number: dt seconds since the last frame
local function _step_grenade_gained(self, dt)
	local grenade = self._numericui_grenade
	local widget = self._widgets_by_name.grenade_gained

	if grenade.pending then
		grenade.amount = grenade.amount + grenade.pending
		grenade.pending = nil
		widget.content.grenade_gained = "+" .. grenade.amount
		grenade.display_t = (grenade.display_t + dt) / 2
	end

	display_grenade_gained(dt, widget, grenade)
end

--- Returns how much wider the Blitz's charge count is than a single digit.
-- tab: self weapon HUD element
-- treturn: number
local function _blitz_counter_extra_width(self)
	local max_ammunition_clips = self._max_ammunition_clips
	local max_charges = max_ammunition_clips and max_ammunition_clips[1]

	if not max_charges or max_charges < 10 then
		return 0
	end

	local ammo_text_widget = self._widgets_by_name[_ammo_text_widget_names[1]]
	local amount_style = ammo_text_widget and ammo_text_widget.style.ammo_amount_1

	if not amount_style then
		return 0
	end

	local extra_digits = max_charges < 100 and 1 or 2
	local digit_width = math_round(amount_style.font_size * 0.55)

	return extra_digits * digit_width
end

--- Applies a slot text's font size and position, and redraws it only when one changes.
-- tab: self weapon HUD element
-- tab: widget slot text widget
-- number: font_size font size
-- number: x_offset horizontal position
-- number: y_offset vertical position
local function _update_cooldown_text_style(self, widget, font_size, x_offset, y_offset)
	local height_offset = (self._height_offset or 0) + y_offset
	local offset = widget.offset
	local style = widget.style.blitz_cooldown

	if style._numericui_font_size ~= font_size then
		style._numericui_font_size = font_size
		style.font_size = font_size
		widget.dirty = true
	end

	if offset[1] ~= x_offset then
		offset[1] = x_offset
		widget.dirty = true
	end

	if offset[2] ~= height_offset then
		offset[2] = height_offset
		widget.dirty = true
	end
end

--- Widens a slot's text box once, around the same middle, so a line of timers doesn't wrap.
-- tab: widget slot text widget
-- treturn: tab text style
local function _widen_text_box(widget)
	local style = widget.style.blitz_cooldown

	if not style._numericui_widened then
		style._numericui_widened = true
		style.offset[1] = style.offset[1] + (TIMER_LINE_BOX_WIDTH - style.size[1]) * 0.5
		style.size[1] = TIMER_LINE_BOX_WIDTH
		widget.dirty = true
	end

	return style
end

--- Returns how far a centred line moves left so its right edge stays where the line without its tail would end.
-- The measured widths are cached until the tail or the font size changes.
-- tab: content widget content, which holds the cache
-- param: ui_renderer UI renderer, nil for no shift
-- tab: style text style
-- number: font_size font size
-- ?string: tail added part of the line, without colours
-- treturn: number
local function _text_shift(content, ui_renderer, style, font_size, tail)
	if not tail or not ui_renderer then
		return 0
	end

	if content._numericui_shift_tail ~= tail or content._numericui_shift_font_size ~= font_size then
		local font_type = style.font_type

		if content._numericui_shift_font_size ~= font_size then
			content._numericui_shift_font_size = font_size
			content._numericui_shift_anchor_width = UIRenderer.text_size(ui_renderer, "00", font_type, font_size)
		end

		content._numericui_shift_tail = tail
		content._numericui_shift = (
			UIRenderer.text_size(ui_renderer, "0" .. tail .. "0", font_type, font_size)
			- content._numericui_shift_anchor_width
		) * 0.5
	end

	return content._numericui_shift
end

--- Returns the text markup that colours a timer, rebuilt when its colour changes.
-- tab: timer_color colour setting and default, which also holds the cached markup
-- treturn: string
local function _timer_color_prefix(timer_color)
	local color = _setting_color(timer_color.color_setting_id, timer_color.default_color)
	local r, g, b = color[2], color[3], color[4]

	if timer_color.prefix_r ~= r or timer_color.prefix_g ~= g or timer_color.prefix_b ~= b then
		timer_color.prefix_r = r
		timer_color.prefix_g = g
		timer_color.prefix_b = b
		timer_color.prefix = string_format("{#color(%d,%d,%d)}", math_floor(r), math_floor(g), math_floor(b))
	end

	return timer_color.prefix
end

--- Applies the Blitz text's font size and position.
-- tab: self weapon HUD element
-- tab: widget Blitz text widget
-- number: shift distance to the left, to make room for more timers
local function _update_blitz_cooldown_style(self, widget, shift)
	_update_cooldown_text_style(
		self,
		widget,
		mod.setting("blitz_cooldown_font_size") or BLITZ_COOLDOWN_FONT_SIZE_DEFAULT,
		(mod.setting("blitz_cooldown_x_offset") or BLITZ_COOLDOWN_X_OFFSET_DEFAULT)
			- _blitz_counter_extra_width(self)
			- shift,
		mod.setting("blitz_cooldown_y_offset") or BLITZ_COOLDOWN_Y_OFFSET_DEFAULT
	)
end

--- Applies the Cartel Special text's font size and position.
-- tab: self weapon HUD element
-- tab: widget Stimm text widget
-- number: shift distance to the left, to make room for pickup Stimm timers
local function _update_stimm_cooldown_style(self, widget, shift)
	_update_cooldown_text_style(
		self,
		widget,
		mod.setting("stimm_cooldown_font_size") or STIMM_COOLDOWN_FONT_SIZE_DEFAULT,
		(mod.setting("stimm_cooldown_x_offset") or STIMM_COOLDOWN_X_OFFSET_DEFAULT) - shift,
		mod.setting("stimm_cooldown_y_offset") or STIMM_COOLDOWN_Y_OFFSET_DEFAULT
	)
end

--- Returns a running buff by its name.
-- tab: buff_extension player's buff extension
-- string: buff_name buff template name
-- treturn: ?tab
local function _find_buff(buff_extension, buff_name)
	local buffs = buff_extension:buffs()

	for i = 1, #buffs do
		local buff = buffs[i]

		if buff:template_name() == buff_name then
			return buff
		end
	end
end

--- Returns the talent buff that restores Blitz charges on its own timer.
-- tab: buff_extension player's buff extension
-- treturn: ?tab
local function _find_blitz_replenishment_buff(buff_extension)
	local buffs = buff_extension:buffs()

	for i = 1, #buffs do
		local buff = buffs[i]
		local template_data = buff._template_data

		if template_data and template_data.missing_charges then
			return buff
		end
	end
end

--- Returns the recharge of a Blitz that a talent buff restores.
-- A buff that was found is kept for half a second before the next search.
-- tab: self weapon HUD element
-- number: dt seconds since the last frame
-- treturn: ?number seconds until the next charge, nil while none is coming
-- treturn: ?number share of the recharge time left
local function _blitz_replenishment_cooldown(self, dt)
	local buff = self._numericui_blitz_buff
	local scan_delay = (self._numericui_blitz_buff_scan or 0) - dt

	if not buff or scan_delay <= 0 then
		local buff_extension = self._parent:get_player_extension(self._data.player, "buff_system")

		buff = buff_extension and _find_blitz_replenishment_buff(buff_extension)
		scan_delay = BLITZ_BUFF_SCAN_INTERVAL
		self._numericui_blitz_buff = buff
	end

	self._numericui_blitz_buff_scan = scan_delay

	local template_data = buff and buff._template_data
	local next_charge_t = template_data and (template_data.next_grenade_t or template_data.next_knife_t)

	if not next_charge_t then
		return
	end

	local remaining = next_charge_t - FixedFrame.get_latest_fixed_time()

	if remaining <= 0 then
		return
	end

	local total = template_data.grenade_replenishment_cooldown
		or template_data.ability_charge_regen_time
		or template_data.cooldown

	return remaining, total and total > 0 and remaining / total or nil
end

--- Returns the kills left until Blinder restores a grenade.
-- Stacks at the threshold are about to be removed by the server, so they count as a new cycle.
-- ?tab: buff_extension player's buff extension
-- treturn: ?number nil without the talent
local function _blitz_kills_remaining(buff_extension)
	if
		not blitz_kills_per_charge
		or not buff_extension
		or buff_extension:current_stacks(BLITZ_KILL_COUNTER_BUFF) == 0
	then
		return
	end

	local kills = buff_extension:current_stacks(BLITZ_KILL_STACK_BUFF)

	if kills >= blitz_kills_per_charge then
		kills = 0
	end

	return blitz_kills_per_charge - kills
end

--- Returns what a Blitz still needs for its next charge, or nothing at full charges.
-- tab: self weapon HUD element
-- number: dt seconds since the last frame
-- treturn: ?number seconds left
-- treturn: ?number progress
-- treturn: ?number kills left, only without a timed recharge
local function _blitz_remaining_cooldown(self, dt)
	local ability_extension = self._ability_extension
	local ability_type = self._ability_type

	if not ability_type or not ability_extension then
		return
	end

	if
		ability_extension:remaining_ability_charges(ability_type)
		>= ability_extension:max_ability_charges(ability_type)
	then
		return
	end

	local buff_extension = self._parent:get_player_extension(self._data.player, "buff_system")
	local remaining = mod.ability_charge_time_remaining(ability_extension, buff_extension, ability_type)

	if remaining then
		return remaining, self._charge_regen_progress
	end

	local progress

	remaining, progress = _blitz_replenishment_cooldown(self, dt)

	if remaining then
		return remaining, progress
	end

	-- a timed recharge takes precedence over Blinder's kill count
	return nil, nil, _blitz_kills_remaining(buff_extension)
end

--- Returns the seconds left on the Refraction Emitter's field, which lasts as long as its activation action.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: number zero or less while it isn't running
local function _refraction_emitter_time_remaining(self, t)
	local unit_data_extension = self._parent:get_player_extension(self._data.player, "unit_data_system")
	local action_component = unit_data_extension and unit_data_extension:read_component("grenade_ability_action")

	if action_component and action_component.current_action_name ~= "none" then
		return action_component.end_t - t
	end
end

--- Returns the seconds left on a Servo-Skull buff.
-- The instance is cached on the element, which has a single Blitz.
-- tab: self weapon HUD element
-- ?tab: buff_extension buff extension of the player or the skull
-- string: buff_name buff template name
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _skull_buff_time_remaining(self, buff_extension, buff_name, t)
	-- the buff has max_stacks, so whether it runs is a stack count instead of a search through every buff
	if not buff_extension or buff_extension:current_stacks(buff_name) == 0 then
		self._numericui_blitz_active_buff = nil

		return
	end

	local buff = self._numericui_blitz_active_buff

	-- a deleted buff ended, or was replaced by a newer order
	if not buff or rawget(buff, "__deleted") then
		buff = _find_buff(buff_extension, buff_name)
		self._numericui_blitz_active_buff = buff

		if not buff then
			return
		end
	end

	local duration = buff:duration()

	if duration then
		return buff:start_time() + duration - t
	end
end

--- Returns the seconds left on the starter Servo-Skull's order, from its buff on the Skitarius.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _servo_skull_order_time_remaining(self, t)
	return _skull_buff_time_remaining(
		self,
		self._parent:get_player_extension(self._data.player, "buff_system"),
		SERVO_SKULL_ORDER_BUFF,
		t
	)
end

--- Returns the seconds left on Noospheric Command's faster fire, from its buff on the skull.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _noospheric_command_time_remaining(self, t)
	local player_unit = self._data.player.player_unit
	local companion_spawner_extension = player_unit
		and ScriptUnit.has_extension(player_unit, "companion_spawner_system")
	local skull_unit = companion_spawner_extension
		and companion_spawner_extension:spawned_unit_lookup(SHOOTING_SKULL_SPECIAL_RULE)

	return _skull_buff_time_remaining(
		self,
		skull_unit and ALIVE[skull_unit] and ScriptUnit.has_extension(skull_unit, "buff_system"),
		NOOSPHERIC_COMMAND_BUFF,
		t
	)
end

--- Returns the seconds left on the Purgator's flames, timed from the skull's state.
-- A flame state seen before the skull was seen idle has an unknown start, so it gets no timer.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _purgator_time_remaining(self, t)
	local player_unit = self._data.player.player_unit
	local companion_spawner_extension = player_unit
		and ScriptUnit.has_extension(player_unit, "companion_spawner_system")
	local skull_unit = companion_spawner_extension
		and companion_spawner_extension:spawned_unit_lookup(PURGATOR_SPECIAL_RULE)
	local state

	if skull_unit and ALIVE[skull_unit] then
		local game_session = Managers.state.game_session:game_session()
		local game_object_id = Managers.state.unit_spawner:game_object_id(skull_unit)

		if game_object_id and GameSession.game_object_exists(game_session, game_object_id) then
			state = GameSession.game_object_field(game_session, game_object_id, "state")
		end
	end

	if state ~= PURGATOR_FLAMES_STATE and state ~= PURGATOR_FLAMES_SHOOTING_STATE then
		-- false: the skull was seen idle, so its next flames are timed from their start
		self._numericui_purgator_end_t = false

		return
	end

	local end_t = self._numericui_purgator_end_t

	if end_t == false then
		end_t = t + PURGATOR_DURATION
		self._numericui_purgator_end_t = end_t
	end

	return end_t and end_t - t
end

--- Returns the seconds left on the Medicae's rescue, from its arrival at the ally until they are up.
-- An effect already running when first seen has an unknown start, so it gets no timer.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number
local function _medicae_time_remaining(self, t)
	local player_unit = self._data.player.player_unit
	local companion_spawner_extension = player_unit
		and ScriptUnit.has_extension(player_unit, "companion_spawner_system")
	local skull_unit = companion_spawner_extension
		and companion_spawner_extension:spawned_unit_lookup(MEDICAE_SPECIAL_RULE)
	local reviving = false

	if skull_unit and ALIVE[skull_unit] then
		reviving = Managers.state.extension
			:system("fx_system")
			:has_running_template_of_name(skull_unit, MEDICAE_EFFECT_NAME)
	end

	local end_t = self._numericui_medicae_end_t
	local was_reviving = self._numericui_medicae_reviving

	if reviving ~= was_reviving then
		self._numericui_medicae_reviving = reviving

		end_t = reviving and was_reviving == false and t + MEDICAE_RESCUE_DURATION or nil
		self._numericui_medicae_end_t = end_t
	end

	return end_t and end_t - t
end

--- Returns the timers of an Artificer Servo-Skull with the Purgator, the Medicae or both.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number Purgator
-- treturn: ?number Medicae
-- treturn: ?number Noospheric Command
local function _upgraded_servo_skull_time_remaining(self, t)
	return PURGATOR_DURATION and _purgator_time_remaining(self, t),
		MEDICAE_RESCUE_DURATION and _medicae_time_remaining(self, t),
		_noospheric_command_time_remaining(self, t)
end

--- Returns the seconds left on the Veteran's smoke clouds, the only kind a Veteran owns.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _smoke_time_remaining(self, t)
	return mod.smoke_fog_time_remaining(self._data.player, t)
end

--- End times of the local player's fire and chem pools, by liquid area unit.
-- A pool's owner is only known to the server, so each pool is paired with the explosion that left it.
local pool_end_times = {}
local pending_pool_area_template
local pending_pool_t
local pending_pool_position = Vector3Box()

--- Runs for every explosion on clients, and on the server when it isn't dedicated.
mod:hook_safe(
	Explosion,
	"create_husk_explosion",
	function(_world, _physics_world, _wwise_world, owner_unit, explosion_template, position)
		local liquid_area_template = pool_liquid_area_by_explosion[explosion_template]

		if not liquid_area_template or not owner_unit then
			return
		end

		local local_player = Managers.player:local_player(1)

		if local_player and owner_unit == local_player.player_unit then
			pending_pool_area_template = liquid_area_template
			pending_pool_t = FixedFrame.get_latest_fixed_time()
			pending_pool_position:store(position)
		end
	end
)

--- Returns the seconds left on the local player's fire or chem pool that runs out first.
-- Also pairs a new pool with the explosion that left it.
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _pool_time_remaining(_self, t)
	local extension_manager = Managers.state.extension
	local liquid_area_system = extension_manager and extension_manager:system("liquid_area_system")

	if not liquid_area_system then
		return
	end

	local liquid_areas = liquid_area_system:unit_to_extension_map()
	local pending_t = pending_pool_t

	if pending_t then
		-- an explosion from an earlier mission's clock is dropped as well
		if t < pending_t or t - pending_t > POOL_PAIRING_TIME then
			pending_pool_t = nil
		else
			local template_name = pending_pool_area_template.name
			local explosion_position = pending_pool_position:unbox()

			for unit, extension in pairs(liquid_areas) do
				if
					not pool_end_times[unit]
					and extension._area_template_name == template_name
					and Vector3.distance_squared(Unit.world_position(unit, 1), explosion_position)
						<= POOL_PAIRING_DISTANCE_SQ
				then
					pool_end_times[unit] = pending_t + pending_pool_area_template.life_time
					pending_pool_t = nil

					break
				end
			end
		end
	end

	local remaining

	for unit, end_t in pairs(pool_end_times) do
		local unit_remaining = end_t - t

		-- a pool that is gone was removed by the server
		if unit_remaining <= 0 or not liquid_areas[unit] then
			pool_end_times[unit] = nil
		elseif not remaining or unit_remaining < remaining then
			remaining = unit_remaining
		end
	end

	return remaining
end

--- End times of the local player's Shock Mines, by unit, counted from each mine's first link to a target.
local shock_mine_end_times = {}

-- The hook waits for the game to load this component itself. Required too early, it fails and later crashes the game.
if SHOCK_MINE_DURATION then
	mod:hook_require("scripts/components/shock_mine", function(ShockMineComponent)
		if not ShockMineComponent._play_target_vfx then
			return
		end

		mod:hook_safe(ShockMineComponent, "_play_target_vfx", function(_self, _world, unit)
			if shock_mine_end_times[unit] then
				return
			end

			local owner = Managers.state.player_unit_spawn:owner(unit)

			if owner and owner == Managers.player:local_player(1) then
				shock_mine_end_times[unit] = FixedFrame.get_latest_fixed_time() + SHOCK_MINE_DURATION
			end
		end)
	end)
end

--- Returns the seconds left on the Shock Mine that runs out first.
-- tab: self weapon HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _shock_mine_time_remaining(self, t)
	local player_unit_spawn_manager = Managers.state.player_unit_spawn
	local player = self._data.player
	local remaining

	for unit, end_t in pairs(shock_mine_end_times) do
		if not player_unit_spawn_manager or player_unit_spawn_manager:owner(unit) ~= player then
			shock_mine_end_times[unit] = nil
		else
			local unit_remaining = end_t - t

			if unit_remaining > 0 and (not remaining or unit_remaining < remaining) then
				remaining = unit_remaining
			end
		end
	end

	return remaining
end

local BLITZ_ACTIVE_TIME_FUNCS = {
	cryptic_force_field = _refraction_emitter_time_remaining,
	cryptic_servo_skull_order_base = _servo_skull_order_time_remaining,
	cryptic_servo_skull_order_base_inactive = _noospheric_command_time_remaining,
	cryptic_servo_skull_order = _upgraded_servo_skull_time_remaining,
	veteran_smoke_grenade = _smoke_time_remaining,
	zealot_fire_grenade = _pool_time_remaining,
	broker_tox_grenade = _pool_time_remaining,
	adamant_shock_mine = SHOCK_MINE_DURATION and _shock_mine_time_remaining,
}

--- Colours of the timers that have their own, by ability name, in the order the Blitz's timer function returns them.
local BLITZ_TIMER_COLORS = {
	cryptic_servo_skull_order = {
		{
			color_setting_id = "blitz_purgator_text_color",
			default_color = { 255, 255, 165, 0 }, -- ARGB
		},
		{
			color_setting_id = "blitz_medicae_text_color",
			default_color = { 255, 38, 205, 26 }, -- ARGB, the Med Stimm's
		},
	},
}

--- Returns the seconds left on each of the equipped Blitz's timed effects, always in the same order.
-- The timer function is cached on the element, as false for a Blitz without a timed effect.
-- tab: self weapon HUD element
-- treturn: ?number first timer
-- treturn: ?number second timer
-- treturn: ?number third timer
local function _blitz_active_time_remaining(self)
	local time_func = self._numericui_blitz_active_time_func

	if time_func == nil then
		time_func = BLITZ_ACTIVE_TIME_FUNCS[self._ability.name] or false
		self._numericui_blitz_active_time_func = time_func
	end

	if not time_func then
		return
	end

	local first, second, third = time_func(self, FixedFrame.get_latest_fixed_time())

	return first and first > 0 and first or nil,
		second and second > 0 and second or nil,
		third and third > 0 and third or nil
end

--- Adds a timer on the left of a line of timers.
-- ?string: line line so far
-- ?string: tail line so far without its rightmost timer and without colours
-- ?int: tenths timer in tenths of a second, nil to leave the line as it is
-- ?string: color_prefix colour markup, nil for the text's own colour
-- treturn: ?string line
-- treturn: ?string tail
local function _add_timer(line, tail, tenths, color_prefix)
	if not tenths then
		return line, tail
	end

	local text = string_format("%.1f", tenths / 10)

	if line then
		tail = text .. " " .. (tail or "")
	end

	if color_prefix then
		text = color_prefix .. text .. COLOR_RESET
	end

	return line and text .. " " .. line or text, tail
end

--- Returns the recharge as a countdown or a percentage.
-- tab: content widget content, which caches the last shown value
-- string: cooldown_format format setting
-- ?number: remaining seconds until the next charge
-- ?number: progress vanilla's progress
-- treturn: ?string nil while the shown value is unchanged
local function _cooldown_text(content, cooldown_format, remaining, progress)
	if cooldown_format == "percent" then
		if progress then
			local percent = math_floor((1 - progress) * 100)

			if content._numericui_last_value ~= percent then
				content._numericui_last_value = percent

				return string_format("%d%%", percent)
			end
		else
			content._numericui_last_value = nil

			return " "
		end
	elseif remaining <= 1 then
		content._numericui_last_value = nil

		return string_format("%.1f", remaining)
	else
		local seconds = math_floor(remaining)

		if content._numericui_last_value ~= seconds then
			content._numericui_last_value = seconds

			return string_format("%d", seconds)
		end
	end
end

--- Applies the Blitz text's position and colour, alpha included.
-- tab: self weapon HUD element
-- tab: widget Blitz text widget
-- string: color_setting_id colour setting
-- number: shift distance to the left, to make room for more timers
local function _update_blitz_text_style(self, widget, color_setting_id, shift)
	_update_blitz_cooldown_style(self, widget, shift)

	local text_color = _setting_color(color_setting_id, BLITZ_TEXT_COLOR_DEFAULT)

	if _set_color_channels(widget.style.blitz_cooldown.text_color, text_color, 1) then
		widget.dirty = true
	end
end

--- Updates the Blitz's text: its active timers while an effect runs, otherwise its recharge or Blinder's kills.
-- tab: self weapon HUD element
-- number: dt seconds since the last frame
-- param: ui_renderer UI renderer
local function _update_blitz_cooldown_text(self, dt, ui_renderer)
	local widget = self._widgets_by_name.blitz_cooldown

	if not widget then
		return
	end

	local content = widget.content
	local first_remaining, second_remaining, third_remaining, new_text

	if mod.setting("show_blitz_active_timer") then
		first_remaining, second_remaining, third_remaining = _blitz_active_time_remaining(self)
	end

	if first_remaining or second_remaining or third_remaining then
		-- tenths of a second, so a running effect reads differently from the whole-second recharge after it
		local first_tenths = first_remaining and math_floor(first_remaining * 10)
		local second_tenths = second_remaining and math_floor(second_remaining * 10)
		local third_tenths = third_remaining and math_floor(third_remaining * 10)
		local timer_colors = BLITZ_TIMER_COLORS[self._ability.name]
		local first_prefix = timer_colors and _timer_color_prefix(timer_colors[1])
		local second_prefix = timer_colors and _timer_color_prefix(timer_colors[2])

		-- the recharge text below must be rebuilt once the effect ends
		content._numericui_last_value = nil

		if
			not content._numericui_active_line
			or content._numericui_first_tenths ~= first_tenths
			or content._numericui_second_tenths ~= second_tenths
			or content._numericui_third_tenths ~= third_tenths
			or content._numericui_first_prefix ~= first_prefix
			or content._numericui_second_prefix ~= second_prefix
		then
			content._numericui_first_tenths = first_tenths
			content._numericui_second_tenths = second_tenths
			content._numericui_third_tenths = third_tenths
			content._numericui_first_prefix = first_prefix
			content._numericui_second_prefix = second_prefix

			local line, tail = _add_timer(nil, nil, first_tenths, first_prefix)

			line, tail = _add_timer(line, tail, second_tenths, second_prefix)
			content._numericui_active_line, content._numericui_active_tail = _add_timer(line, tail, third_tenths)
			new_text = content._numericui_active_line
		end

		local tail = content._numericui_active_tail
		local shift = 0

		-- further timers go on the left, away from the charge count, and the rightmost one stays where it is
		if tail then
			local font_size = mod.setting("blitz_cooldown_font_size") or BLITZ_COOLDOWN_FONT_SIZE_DEFAULT

			shift = _text_shift(content, ui_renderer, _widen_text_box(widget), font_size, tail)
		end

		_update_blitz_text_style(self, widget, "blitz_active_text_color", shift)
	else
		content._numericui_active_line = nil

		local cooldown_format = mod.setting("blitz_cooldown_format")

		if cooldown_format ~= "time" and cooldown_format ~= "percent" then
			content._numericui_last_value = nil
			new_text = " "
		else
			local remaining, progress, kills_remaining = _blitz_remaining_cooldown(self, dt)

			if kills_remaining then
				_update_blitz_text_style(self, widget, "blitz_cooldown_text_color", 0)

				-- a timer or percent value equal to the kill count must still be rebuilt once the timer is back
				content._numericui_last_value = nil
				new_text = blitz_kill_texts[kills_remaining]
			elseif not remaining then
				content._numericui_last_value = nil
				new_text = " "
			else
				_update_blitz_text_style(self, widget, "blitz_cooldown_text_color", 0)

				new_text = _cooldown_text(content, cooldown_format, remaining, progress)
			end
		end
	end

	if new_text and content.blitz_cooldown ~= new_text then
		content.blitz_cooldown = new_text
		widget.dirty = true
	end
end

--- Hides the slot's recharge glow when a setting turns it off.
-- tab: self weapon HUD element
-- string: setting_id setting that turns it off
local function _update_background_progress(self, setting_id)
	if not mod.setting(setting_id) then
		return
	end

	local background_widget = self._widgets_by_name.background
	local glow_style = background_widget and background_widget.style.background_glow

	if glow_style and glow_style.scale[2] ~= 0 then
		glow_style.uvs[2][2] = 0
		glow_style.scale[2] = 0
		background_widget.dirty = true
	end
end

--- Returns whether this slot holds the Hive Scum's Stimm, cached on the element.
-- tab: self weapon HUD element
-- treturn: bool
local function _is_stimm(self)
	local is_stimm = self._numericui_is_stimm

	if is_stimm == nil then
		is_stimm = self._ability_type == STIMM_ABILITY_TYPE and self._ability.ability_group == STIMM_ABILITY_GROUP
		self._numericui_is_stimm = is_stimm
	end

	return is_stimm
end

--- Returns the seconds left on the Hive Scum's own Stimm.
-- Its buff is only looked for while the recharge is paused, so Stimms for or from teammates don't count.
-- tab: self weapon HUD element
-- tab: ability_extension player's ability extension
-- tab: buff_extension player's buff extension
-- treturn: ?number nil while it isn't running
local function _stimm_active_time_remaining(self, ability_extension, buff_extension)
	if not ability_extension:is_ability_resource_regen_paused(STIMM_ABILITY_TYPE) then
		self._numericui_stimm_buff = nil

		return
	end

	local buff = self._numericui_stimm_buff

	-- a deleted buff ended, or was replaced by a newer Stimm
	if not buff or rawget(buff, "__deleted") then
		buff = buff_extension and _find_buff(buff_extension, STIMM_BUFF)
		self._numericui_stimm_buff = buff

		if not buff then
			return
		end
	end

	local duration = buff:duration()

	if not duration then
		return
	end

	local remaining = buff:start_time() + duration - FixedFrame.get_latest_fixed_time()

	if remaining > 0 then
		return remaining
	end
end

--- The pickup Stimms running on the local player, oldest first, and which Stimm each is.
local pickup_stimm_buffs = {}
local pickup_stimm_defs = {}
local num_pickup_stimm_buffs = 0

--- Returns the seconds left on a pickup Stimm, slightly too few on clients.
-- tab: buff buff instance
-- number: t fixed time
-- treturn: ?number nil without a duration
local function _pickup_stimm_time_remaining(buff, t)
	local duration = buff:duration()

	return duration and buff:start_time() + duration - t
end

--- Returns the timers of the running pickup Stimms, oldest first, each in its Stimm's colour.
-- tab: content widget content, which caches the line
-- treturn: ?string line, nil while none runs
-- treturn: ?string line without colours
-- treturn: ?string that line from its second timer on, nil for a single timer
local function _pickup_stimm_line(content)
	local extension_manager = num_pickup_stimm_buffs > 0 and Managers.state.extension

	if not extension_manager then
		return
	end

	local t = extension_manager:latest_fixed_t()
	local cache = content._numericui_pickup_stimm_line

	if not cache then
		cache = {
			count = 0,
			buffs = {},
			tenths = {},
			prefixes = {},
			plain = {},
			markup = {},
		}
		content._numericui_pickup_stimm_line = cache
	end

	local buffs = cache.buffs
	local tenths_shown = cache.tenths
	local prefixes = cache.prefixes
	local plain = cache.plain
	local markup = cache.markup
	local count = 0
	local changed = false

	for i = 1, num_pickup_stimm_buffs do
		local buff = pickup_stimm_buffs[i]
		-- a buff that ended may be deleted before mod.update forgets it
		local remaining = not rawget(buff, "__deleted") and _pickup_stimm_time_remaining(buff, t)

		if remaining and remaining > 0 then
			count = count + 1

			-- tenths of a second, like the Cartel Special's running Stimm
			local tenths = math_floor(remaining * 10)
			local prefix = _timer_color_prefix(pickup_stimm_defs[i])

			if buffs[count] ~= buff or tenths_shown[count] ~= tenths or prefixes[count] ~= prefix then
				local text = string_format("%.1f", tenths / 10)

				buffs[count] = buff
				tenths_shown[count] = tenths
				prefixes[count] = prefix
				plain[count] = text
				markup[count] = prefix .. text .. COLOR_RESET
				changed = true
			end
		end
	end

	local previous_count = cache.count

	if count ~= previous_count then
		for i = count + 1, previous_count do
			buffs[i] = nil
			tenths_shown[i] = nil
			prefixes[i] = nil
			plain[i] = nil
			markup[i] = nil
		end

		cache.count = count
		changed = true
	end

	if count == 0 then
		return
	end

	if changed then
		cache.line = table_concat(markup, " ", 1, count)
		cache.plain_line = table_concat(plain, " ", 1, count)
		cache.tail = count > 1 and " " .. table_concat(plain, " ", 2, count) or nil
	end

	return cache.line, cache.plain_line, cache.tail
end

--- Joins the Cartel Special's text with the pickup Stimm timers on its right.
-- tab: content widget content, which caches the joined text
-- param: ui_renderer UI renderer
-- tab: widget Stimm text widget
-- number: font_size font size
-- ?string: text Cartel Special's text
-- treturn: ?string line
-- treturn: number distance the line moves left
local function _append_pickup_stimm_line(content, ui_renderer, widget, font_size, text)
	local line, plain_line, tail = _pickup_stimm_line(content)

	if not line then
		return text, 0
	end

	local style = _widen_text_box(widget)

	if not text or text == " " or text == "" then
		return line, _text_shift(content, ui_renderer, style, font_size, tail)
	end

	if content._numericui_join_text_base ~= text or content._numericui_join_line ~= line then
		content._numericui_join_text_base = text
		content._numericui_join_line = line
		content._numericui_join_text = text .. " " .. line
	end

	if content._numericui_join_plain_line ~= plain_line then
		content._numericui_join_plain_line = plain_line
		content._numericui_join_tail = " " .. plain_line
	end

	return content._numericui_join_text,
		_text_shift(content, ui_renderer, style, font_size, content._numericui_join_tail)
end

--- Applies the Cartel Special text's position and colour, alpha included.
-- tab: self weapon HUD element
-- tab: widget Stimm text widget
-- string: color_setting_id colour setting
-- number: shift distance to the left, to make room for pickup Stimm timers
local function _update_stimm_text_style(self, widget, color_setting_id, shift)
	_update_stimm_cooldown_style(self, widget, shift)

	local text_color = _setting_color(color_setting_id, STIMM_TEXT_COLOR_DEFAULT)

	if _set_color_channels(widget.style.blitz_cooldown.text_color, text_color, 1) then
		widget.dirty = true
	end
end

--- Updates the Cartel Special's icon colour and text, with pickup Stimm timers after it.
-- tab: self weapon HUD element
-- param: ui_renderer UI renderer
local function _update_stimm(self, ui_renderer)
	local widget = self._widgets_by_name.blitz_cooldown

	if not widget then
		return
	end

	local content = widget.content
	local cooldown_format = mod.setting("stimm_cooldown_format")
	local show_cooldown = cooldown_format == "time" or cooldown_format == "percent"
	local show_active = mod.setting("show_stimm_active_timer")
	local state_colors = mod.setting("stimm_icon_state_colors")
	local active_remaining, remaining

	if show_cooldown or show_active or state_colors then
		local ability_extension = self._ability_extension
		local buff_extension = self._parent:get_player_extension(self._data.player, "buff_system")

		active_remaining = _stimm_active_time_remaining(self, ability_extension, buff_extension)

		local recharging = not active_remaining
			and ability_extension:remaining_ability_charges(STIMM_ABILITY_TYPE)
				< ability_extension:max_ability_charges(STIMM_ABILITY_TYPE)

		if state_colors then
			local icon_color

			if active_remaining then
				icon_color = _setting_color("stimm_active_icon_color", STIMM_ACTIVE_ICON_COLOR_DEFAULT)
			elseif recharging then
				icon_color = _setting_color("stimm_cooldown_icon_color", STIMM_COOLDOWN_ICON_COLOR_DEFAULT)
			else
				icon_color = _setting_color("stimm_ready_icon_color", STIMM_READY_ICON_COLOR_DEFAULT)
			end

			local icon_widget = self._widgets_by_name.icon

			-- Only the RGB: vanilla dims the icon through its alpha while no charge is left. Vanilla rewrites the RGB
			-- while the slot's wield animation runs, which is always before this update in the same frame.
			if _set_color_channels(icon_widget.style.icon.color, icon_color, 2) then
				icon_widget.dirty = true
			end
		end

		if recharging and show_cooldown then
			remaining = mod.ability_charge_time_remaining(ability_extension, buff_extension, STIMM_ABILITY_TYPE)
		end
	end

	local new_text
	-- the colour of the Stimm's own text, nil while it is blank
	local text_color_setting_id

	if active_remaining and show_active then
		text_color_setting_id = "stimm_active_text_color"

		-- tenths of a second, so a running Stimm reads differently from the whole-second recharge after it
		local tenths = math_floor(active_remaining * 10)

		-- the recharge text below must be rebuilt once the Stimm ends
		content._numericui_last_value = nil

		if content._numericui_last_active_value ~= tenths then
			content._numericui_last_active_value = tenths
			new_text = string_format("%.1f", tenths / 10)
		end
	elseif remaining then
		text_color_setting_id = "stimm_cooldown_text_color"

		content._numericui_last_active_value = nil
		new_text = _cooldown_text(content, cooldown_format, remaining, self._charge_regen_progress)
	else
		content._numericui_last_value = nil
		content._numericui_last_active_value = nil
		new_text = " "
	end

	-- new_text is nil while the Stimm's own text is unchanged, so that text is kept for the pickup Stimm timers that a
	-- teammate's Stimm puts on its right
	local stimm_text = new_text or content._numericui_stimm_text
	local text, shift = stimm_text, 0

	content._numericui_stimm_text = stimm_text

	if num_pickup_stimm_buffs > 0 then
		text, shift = _append_pickup_stimm_line(
			content,
			ui_renderer,
			widget,
			mod.setting("stimm_cooldown_font_size") or STIMM_COOLDOWN_FONT_SIZE_DEFAULT,
			stimm_text
		)
	end

	if text_color_setting_id or text ~= stimm_text then
		_update_stimm_text_style(self, widget, text_color_setting_id or "stimm_active_text_color", shift)
	end

	if text and content.blitz_cooldown ~= text then
		content.blitz_cooldown = text
		widget.dirty = true
	end
end

--- Load id of the notification's icon package, or false when the package doesn't exist.
local stimm_ready_icon_load_id = nil
local stimm_ready_notification_data = nil

--- Posts the Stimm ready notification, without its icon when that isn't loaded.
local function _post_stimm_ready_notification()
	local data = stimm_ready_notification_data

	if not data then
		data = {
			line_1 = mod:localize("stimm_ready_notification"),
			icon = false,
			icon_size = "medium",
			icon_color = false,
			color = STIMM_READY_NOTIFICATION_COLOR,
		}
		stimm_ready_notification_data = data
	end

	local load_id = stimm_ready_icon_load_id

	data.icon = load_id
			and Managers.package:has_loaded_id(load_id)
			and Application.can_get_resource("material", STIMM_READY_ICON)
			and STIMM_READY_ICON
		or false
	-- the feed copies the colour, so the setting's own table can go
	data.icon_color = _setting_color("stimm_ready_icon_color", STIMM_READY_ICON_COLOR_DEFAULT)

	Managers.event:trigger("event_add_notification_message", "custom", data)
end

--- Posts a notification when the Hive Scum's own Stimm gets a charge back.
-- A new element starts from what it reads first, silently.
-- tab: self weapon HUD element
-- number: t HUD time
local function _update_stimm_ready_notification(self, t)
	if not mod.setting("show_stimm_ready_notification") then
		self._numericui_stimm_charged = nil

		if stimm_ready_icon_load_id ~= nil then
			if stimm_ready_icon_load_id then
				Managers.package:release(stimm_ready_icon_load_id)
			end

			stimm_ready_icon_load_id = nil
		end

		return
	end

	if stimm_ready_icon_load_id == nil then
		stimm_ready_icon_load_id = Application.can_get_resource("package", STIMM_READY_ICON_PACKAGE)
				and Managers.package:load(STIMM_READY_ICON_PACKAGE, STIMM_READY_ICON_PACKAGE_REFERENCE)
			or false
	end

	local charged = self._ability_extension:remaining_ability_charges(STIMM_ABILITY_TYPE) > 0
	local was_charged = self._numericui_stimm_charged

	if charged == was_charged then
		return
	end

	self._numericui_stimm_charged = charged

	if not charged then
		-- how long a Stimm first seen empty has been empty is unknown, so its next charge counts straight away
		self._numericui_stimm_ready_after_t = was_charged == nil and t or t + STIMM_READY_MIN_EMPTY_TIME

		return
	end

	-- not for a charge that came back too soon to be a recharge, nor for one gained on a corpse
	if
		was_charged == false
		and t >= self._numericui_stimm_ready_after_t
		and HEALTH_ALIVE[self._data.player.player_unit]
	then
		_post_stimm_ready_notification()
	end
end

local pickup_stimm_scan_pending = false
local pickup_stimm_handler = nil
local pickup_stimm_phantom = nil
local pickup_stimms = {
	active = false,
}

mod._pickup_stimms = pickup_stimms

local HudElementPlayerWeaponClass = nil
local WeaponTemplates = nil

--- Pickup Stimm icons each HUD holds until it has destroyed its renderer, kept across mod reloads.
-- hud -> { load_ids = icon -> load id, ready = icon -> whether it was there once loaded }
local held_pickup_stimm_icons = mod:persistent_table("held_pickup_stimm_icons")

--- Returns the icon the weapon HUD shows for a pickup Stimm.
-- tab: pickup_stimm pickup Stimm definition
-- treturn: string|bool false without one
local function _pickup_stimm_icon_name(pickup_stimm)
	local icon = pickup_stimm.icon

	if icon == nil then
		local item_name = pickup_stimm.item_name
		local item = MasterItems.item_exists(item_name) and MasterItems.get_item(item_name)

		icon = item and item.hud_icon or false
		pickup_stimm.icon = icon
	end

	return icon
end

--- Loads the pickup Stimm icons for a HUD, unless it already holds them.
-- tab: hud player HUD
-- treturn: tab the HUD's load ids and which icons are ready
local function _hold_pickup_stimm_icons(hud)
	local held = held_pickup_stimm_icons[hud]

	if held then
		return held
	end

	local load_ids = {}

	held = {
		load_ids = load_ids,
		ready = {},
	}
	held_pickup_stimm_icons[hud] = held

	for i = 1, NUM_PICKUP_STIMMS do
		local icon = _pickup_stimm_icon_name(PICKUP_STIMM_LIST[i])

		if icon and not load_ids[icon] and Application.can_get_resource("package", icon) then
			load_ids[icon] = Managers.package:load(icon, PICKUP_STIMM_ICON_PACKAGE_REFERENCE)
		end
	end

	return held
end

--- Returns a pickup Stimm's icon once this HUD has it loaded.
-- tab: hud player HUD
-- tab: pickup_stimm pickup Stimm definition
-- treturn: ?string nil until then, and for good if it can't load
local function _pickup_stimm_icon(hud, pickup_stimm)
	local icon = _pickup_stimm_icon_name(pickup_stimm)

	if not icon then
		return
	end

	local held = _hold_pickup_stimm_icons(hud)
	local ready = held.ready[icon]

	if ready == nil then
		local load_id = held.load_ids[icon]

		if load_id and not Managers.package:has_loaded_id(load_id) then
			return
		end

		ready = load_id ~= nil and Application.can_get_resource("material", icon)
		held.ready[icon] = ready
	end

	return ready and icon or nil
end

--- Releases a HUD's pickup Stimm icons, once it has destroyed its elements and its renderer.
-- tab: hud player HUD
mod.release_pickup_stimm_icons = function(hud)
	local held = held_pickup_stimm_icons[hud]

	if not held then
		return
	end

	held_pickup_stimm_icons[hud] = nil

	for _, load_id in pairs(held.load_ids) do
		Managers.package:release(load_id)
	end
end

--- Loads the pickup Stimm icons for a new HUD, and releases those of destroyed HUDs.
-- tab: hud player HUD
mod.preload_pickup_stimm_icons = function(hud)
	for held_hud in pairs(held_pickup_stimm_icons) do
		if rawget(held_hud, "_elements") == nil then
			mod.release_pickup_stimm_icons(held_hud)
		end
	end

	if mod.setting(PICKUP_STIMM_SETTING_ID) and hud:element("HudElementPlayerWeaponHandler") then
		_hold_pickup_stimm_icons(hud)
	end
end

--- Tracks a pickup Stimm, keeping the order the Stimms were injected in.
-- tab: buff buff instance
-- tab: pickup_stimm pickup Stimm definition
local function _track_pickup_stimm(buff, pickup_stimm)
	for i = 1, num_pickup_stimm_buffs do
		if pickup_stimm_buffs[i] == buff then
			return
		end
	end

	local start_time = buff:start_time()
	local position = num_pickup_stimm_buffs + 1

	for i = num_pickup_stimm_buffs, 1, -1 do
		local tracked_buff = pickup_stimm_buffs[i]

		if rawget(tracked_buff, "__deleted") or tracked_buff:start_time() <= start_time then
			break
		end

		position = i
	end

	for i = num_pickup_stimm_buffs, position, -1 do
		pickup_stimm_buffs[i + 1] = pickup_stimm_buffs[i]
		pickup_stimm_defs[i + 1] = pickup_stimm_defs[i]
	end

	pickup_stimm_buffs[position] = buff
	pickup_stimm_defs[position] = pickup_stimm
	num_pickup_stimm_buffs = num_pickup_stimm_buffs + 1
	pickup_stimms.active = true
end

--- Tracks the pickup Stimms injected into the local player, by themselves or by a teammate.
-- On a host, this also runs for every other player and bot.
mod:hook_safe("PlayerUnitBuffExtension", "_on_add_buff", function(self, buff_instance)
	local pickup_stimm = PICKUP_STIMMS[buff_instance:template_name()]

	if
		pickup_stimm
		and mod.setting(PICKUP_STIMM_SETTING_ID)
		and self._buff_context.player == Managers.player:local_player(1)
	then
		_track_pickup_stimm(buff_instance, pickup_stimm)
	end
end)

--- Tracks the pickup Stimms already running on the local player.
local function _scan_pickup_stimms()
	pickup_stimm_scan_pending = false

	if not Managers.state.extension then
		return
	end

	local player = Managers.player:local_player(1)
	local unit = player and player.player_unit
	local buff_extension = unit and ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")

	if not buff_extension then
		return
	end

	local buffs = buff_extension:buffs()

	for i = 1, #buffs do
		local buff = buffs[i]
		local pickup_stimm = PICKUP_STIMMS[buff:template_name()]

		if pickup_stimm then
			_track_pickup_stimm(buff, pickup_stimm)
		end
	end
end

--- Returns the local player's weapon HUD, forgetting the recreated slot when the HUD was rebuilt.
-- treturn: ?tab
local function _pickup_stimm_handler()
	local handler = pickup_stimm_handler

	if handler and not rawget(handler, "destroyed") then
		return handler
	end

	pickup_stimm_handler = nil
	pickup_stimm_phantom = nil

	local hud = Managers.ui and Managers.ui:get_hud()
	local player = Managers.player:local_player(1)

	if not hud or not player or hud:player() ~= player then
		return
	end

	handler = hud:element("HudElementPlayerWeaponHandler")

	if handler and not rawget(handler, "destroyed") then
		pickup_stimm_handler = handler

		return handler
	end
end

--- Takes the recreated Stimm slot out of the weapon HUD, and moves the other slots back.
-- tab: handler weapon HUD
-- tab: phantom recreated slot's data
local function _remove_pickup_stimm_phantom(handler, phantom)
	pickup_stimm_phantom = nil

	local player_weapons = handler._player_weapons

	if player_weapons.slot_pocketable_small ~= phantom then
		return
	end

	player_weapons.slot_pocketable_small = nil

	local player_weapons_array = handler._player_weapons_array

	for i = 1, #player_weapons_array do
		if player_weapons_array[i] == phantom then
			table_remove(player_weapons_array, i)

			break
		end
	end

	phantom.hud_element_player_weapon:destroy(handler._parent:ui_renderer())
	handler:_update_weapon_count(handler._num_weapons - 1, true)
end

--- Recreates the empty Stimm slot in the weapon HUD for a running pickup Stimm.
-- Its data names the slot as empty, so vanilla replaces it once a Stimm is picked up.
-- tab: handler weapon HUD
-- tab: pickup_stimm pickup Stimm definition
local function _create_pickup_stimm_phantom(handler, pickup_stimm)
	local hud = handler._parent
	local player = hud:player()
	local unit = player and player.player_unit
	local extensions = hud:player_extensions()

	if not unit or not ALIVE[unit] or not extensions then
		return
	end

	local unit_data_extension = extensions.unit_data
	local ability_extension = extensions.ability
	local inventory_component = unit_data_extension:read_component("inventory")

	-- a Stimm in the slot, picked up before the weapon HUD has seen it, or the Cartel Special
	if
		inventory_component.slot_pocketable_small ~= SLOT_NOT_EQUIPPED
		or ability_extension:ability_is_equipped(STIMM_ABILITY_TYPE)
	then
		return
	end

	WeaponTemplates = WeaponTemplates or require("scripts/settings/equipment/weapon_templates/weapon_templates")

	local weapon_template = WeaponTemplates[pickup_stimm.weapon_template_name]
	local icon = weapon_template and _pickup_stimm_icon(hud, pickup_stimm)

	if not icon then
		return
	end

	HudElementPlayerWeaponClass = HudElementPlayerWeaponClass
		or require("scripts/ui/hud/elements/player_weapon/hud_element_player_weapon")

	local data = {
		synced = true,
		player = player,
		slot_id = POCKETABLE_SMALL_SLOT,
		icon = icon,
		ammo_template = weapon_template.ammo_template,
		inventory_component = inventory_component,
		ability_extension = ability_extension,
		slot_component = unit_data_extension:read_component(POCKETABLE_SMALL_SLOT),
		weapon_template = weapon_template,
		weapon_name = SLOT_NOT_EQUIPPED,
		index = POCKETABLE_SMALL_ORDER_INDEX,
		numericui_pickup_stimm = pickup_stimm,
	}

	-- the element first, so the weapon HUD never sees the slot without one
	data.hud_element_player_weapon = HudElementPlayerWeaponClass:new(hud, handler._draw_layer, Hud.hud_scale(), data)

	local player_weapons_array = handler._player_weapons_array
	local num_weapons = #player_weapons_array
	local position = num_weapons + 1

	-- the weapon HUD stacks its slots in the order of this array
	for i = 1, num_weapons do
		if player_weapons_array[i].index > POCKETABLE_SMALL_ORDER_INDEX then
			position = i

			break
		end
	end

	handler._player_weapons.slot_pocketable_small = data
	table_insert(player_weapons_array, position, data)
	pickup_stimm_phantom = data
	handler:_update_weapon_count(handler._num_weapons + 1, true)
end

--- Keeps the recreated Stimm slot showing the newest pickup Stimm, or takes it away.
-- ?tab: newest_pickup_stimm pickup Stimm definition, nil while none runs
local function _update_pickup_stimm_phantom(newest_pickup_stimm)
	local handler = (newest_pickup_stimm or pickup_stimm_phantom) and _pickup_stimm_handler()

	if not handler then
		pickup_stimm_phantom = nil

		return
	end

	local phantom = pickup_stimm_phantom

	-- vanilla replaced it with a Stimm that was picked up, or another mod cleared the weapon HUD
	if phantom and handler._player_weapons.slot_pocketable_small ~= phantom then
		phantom = nil
		pickup_stimm_phantom = nil
	end

	if not newest_pickup_stimm then
		if phantom then
			_remove_pickup_stimm_phantom(handler, phantom)
		end

		return
	end

	if not phantom then
		if handler._player_weapons.slot_pocketable_small == nil then
			_create_pickup_stimm_phantom(handler, newest_pickup_stimm)
		end

		return
	end

	if phantom.numericui_pickup_stimm ~= newest_pickup_stimm then
		local icon = _pickup_stimm_icon(handler._parent, newest_pickup_stimm)

		if icon then
			phantom.numericui_pickup_stimm = newest_pickup_stimm
			phantom.hud_element_player_weapon:_set_icon(icon)
		end
	end
end

--- Forgets every pickup Stimm and takes the recreated slot away.
mod.reset_pickup_stimms = function()
	local handler = pickup_stimm_handler
	local phantom = pickup_stimm_phantom

	if phantom and handler and not rawget(handler, "destroyed") then
		_remove_pickup_stimm_phantom(handler, phantom)
	end

	pickup_stimm_handler = nil
	pickup_stimm_phantom = nil

	for i = 1, num_pickup_stimm_buffs do
		pickup_stimm_buffs[i] = nil
		pickup_stimm_defs[i] = nil
	end

	num_pickup_stimm_buffs = 0
	pickup_stimm_scan_pending = false
	pickup_stimms.active = false
end

--- Requests a search for pickup Stimms that started while the timer couldn't see them.
mod.rescan_pickup_stimms = function()
	pickup_stimm_scan_pending = true
	pickup_stimms.active = true
end

--- Updates the tracked pickup Stimms and the recreated slot.
-- Called from mod.update, which runs while NumericUI is turned off too.
mod.update_pickup_stimms = function()
	if not mod:is_enabled() or not mod.setting(PICKUP_STIMM_SETTING_ID) then
		mod.reset_pickup_stimms()

		return
	end

	if pickup_stimm_scan_pending then
		_scan_pickup_stimms()
	end

	-- forget the Stimms that ended; the newest one still running owns the recreated slot
	local extension_manager = Managers.state.extension
	local t = extension_manager and extension_manager:latest_fixed_t()
	local count = 0
	local newest_pickup_stimm

	for i = 1, num_pickup_stimm_buffs do
		local buff = pickup_stimm_buffs[i]

		if not rawget(buff, "__deleted") then
			local pickup_stimm = pickup_stimm_defs[i]

			count = count + 1
			pickup_stimm_buffs[count] = buff
			pickup_stimm_defs[count] = pickup_stimm

			local remaining = t and _pickup_stimm_time_remaining(buff, t)

			if remaining and remaining > 0 then
				newest_pickup_stimm = pickup_stimm
			end
		end
	end

	for i = count + 1, num_pickup_stimm_buffs do
		pickup_stimm_buffs[i] = nil
		pickup_stimm_defs[i] = nil
	end

	num_pickup_stimm_buffs = count

	_update_pickup_stimm_phantom(newest_pickup_stimm)

	pickup_stimms.active = count > 0 or pickup_stimm_phantom ~= nil or pickup_stimm_scan_pending
end

--- Updates the Stimm slot without the Cartel Special, which shows the pickup Stimm timers.
-- tab: self weapon HUD element
-- param: ui_renderer UI renderer
local function _update_pickup_stimm_slot(self, ui_renderer)
	local widget = self._widgets_by_name.blitz_cooldown

	if not widget then
		return
	end

	local content = widget.content
	local line, _, tail = _pickup_stimm_line(content)

	if line then
		local font_size = mod.setting("pickup_stimm_font_size") or STIMM_COOLDOWN_FONT_SIZE_DEFAULT
		local style = _widen_text_box(widget)

		_update_cooldown_text_style(
			self,
			widget,
			font_size,
			(mod.setting("pickup_stimm_x_offset") or STIMM_COOLDOWN_X_OFFSET_DEFAULT)
				- _text_shift(content, ui_renderer, style, font_size, tail),
			mod.setting("pickup_stimm_y_offset") or STIMM_COOLDOWN_Y_OFFSET_DEFAULT
		)

		if content.blitz_cooldown ~= line then
			content.blitz_cooldown = line
			widget.dirty = true
		end
	elseif content.blitz_cooldown ~= "" and content.blitz_cooldown ~= " " then
		content.blitz_cooldown = " "
		widget.dirty = true
	end

	local pickup_stimm = self._data.numericui_pickup_stimm

	if not pickup_stimm then
		return
	end

	local icon_widget = self._widgets_by_name.icon

	-- Only the RGB, like the Cartel Special's state colours. Vanilla rewrites the RGB while the slot's wield animation
	-- runs, which is always before this update in the same frame.
	if
		_set_color_channels(
			icon_widget.style.icon.color,
			_setting_color(pickup_stimm.color_setting_id, pickup_stimm.default_color),
			2
		)
	then
		icon_widget.dirty = true
	end

	-- the recreated slot can't be used, so it shows no key to use it
	if self._widgets_by_name.input_text.content.text ~= "" then
		self:set_input_text("", true)
	end
end

--- Returns the keyword that improves this slot's Ammo or Medical Crate, cached on the element.
-- tab: self weapon HUD element
-- treturn: string|bool false for any other item
local function _improvable_keyword(self)
	local keyword = self._numericui_improvable_keyword

	if keyword == nil then
		keyword = mod.setting("highlight_improved_deployables")
				and mod.improved_deployable_keyword(self._slot_name, self._weapon_template)
			or false
		self._numericui_improvable_keyword = keyword
	end

	return keyword
end

--- Marks the slot's Ammo or Medical Crate while placing it would give its improved effect.
-- Vanilla colours the icon earlier in the same frame, so the colour written here is the one drawn.
-- tab: self weapon HUD element
-- string: keyword keyword that improves the crate
-- number: t HUD time
-- param: ui_renderer UI renderer
local function _update_improved_deployable(self, keyword, t, ui_renderer)
	local improved = mod.is_deployable_improved(keyword, t)
	local widgets_by_name = self._widgets_by_name
	local icon_widget = widgets_by_name.icon
	local tint = improved and mod.setting("improved_deployables_recolor") and mod.improved_deployable_tint(keyword)

	if tint then
		-- only the RGB: vanilla owns the icon's alpha
		if _set_color_channels(icon_widget.style.icon.color, tint, 2) then
			icon_widget.dirty = true
		end

		self._numericui_icon_tinted = true
	elseif self._numericui_icon_tinted then
		self._numericui_icon_tinted = nil

		-- vanilla colours the icon again for its current wield progress
		self:set_wield_anim_progress(self._wield_anim_progress or 0, ui_renderer)
		icon_widget.dirty = true
	end

	local upgrade_widget = widgets_by_name.deployable_upgrade_icon

	if not upgrade_widget then
		return
	end

	local upgrade_icon = nil

	if improved then
		upgrade_icon = mod.upgrade_icon(self._parent)
	end

	local content = upgrade_widget.content
	local visible = upgrade_icon ~= nil

	if visible and content.texture ~= upgrade_icon then
		content.texture = upgrade_icon
		upgrade_widget.dirty = true
	end

	if content.visible ~= visible then
		content.visible = visible
		upgrade_widget.dirty = true
	end

	if not visible then
		return
	end

	-- where a Blitz's count would stand at the slot's wield progress, at the icon's height and opacity
	local icon_style = icon_widget.style.icon
	local progress = self._wield_anim_progress or 0
	local font_size = AMMO_FONT_SIZE_DEFAULT + AMMO_FONT_SIZE_GROWTH * progress
	local upgrade_size = font_size * DEPLOYABLE_UPGRADE_ICON_SIZE
	local x = AMMO_OFFSET_X_DEFAULT + AMMO_OFFSET_X_SHRINK * (1 - progress) - icon_style.size[1]
		+ font_size * DEPLOYABLE_UPGRADE_ICON_X
		- DEPLOYABLE_UPGRADE_ICON_WIELDED_SHIFT * progress
	local y = DEPLOYABLE_UPGRADE_ICON_Y + font_size * DEPLOYABLE_UPGRADE_ICON_Y_PER_FONT_SIZE
	local style = upgrade_widget.style.texture
	local size = style.size
	local style_offset = style.offset
	local offset = upgrade_widget.offset
	local icon_offset_y = icon_widget.offset[2]
	local alpha_multiplier = icon_widget.alpha_multiplier

	if size[1] ~= upgrade_size or style_offset[1] ~= x or style_offset[2] ~= y then
		size[1] = upgrade_size
		size[2] = upgrade_size
		style_offset[1] = x
		style_offset[2] = y
		upgrade_widget.dirty = true
	end

	if offset[2] ~= icon_offset_y or upgrade_widget.alpha_multiplier ~= alpha_multiplier then
		offset[2] = icon_offset_y
		upgrade_widget.alpha_multiplier = alpha_multiplier
		upgrade_widget.dirty = true
	end

	if _set_color_channels(style.color, icon_style.color, 1) then
		upgrade_widget.dirty = true
	end
end

mod:hook_safe("HudElementPlayerWeapon", "update", function(self, dt, t, ui_renderer)
	local cached_max_reserve = self._numericui_max_reserve

	if cached_max_reserve then
		local slot_component = self._slot_component

		if slot_component and slot_component.max_ammunition_reserve ~= cached_max_reserve then
			_update_max_ammo_text(self, self._numericui_total_current, self._numericui_total_max)
		end
	end

	local gained = self._numericui_pending_ammo_gain
	local active = self._numericui_ammo_active

	if gained or (active and #active > 0) then
		self._numericui_pending_ammo_gain = nil
		_step_ammo_gained(self, dt, gained)
	end

	local grenade = self._numericui_grenade

	if grenade and (grenade.pending or grenade.amount ~= 0) then
		_step_grenade_gained(self, dt)
	end

	if self._ability then
		if _is_stimm(self) then
			_update_stimm(self, ui_renderer)
			_update_stimm_ready_notification(self, t)
			_update_background_progress(self, "disable_stimm_background_progress")
		else
			_update_blitz_cooldown_text(self, dt, ui_renderer)
			_update_background_progress(self, "disable_blitz_background_progress")
		end
	elseif self._slot_name == POCKETABLE_SMALL_SLOT then
		_update_pickup_stimm_slot(self, ui_renderer)
	end

	local deployable_keyword = _improvable_keyword(self)

	if deployable_keyword then
		_update_improved_deployable(self, deployable_keyword, t, ui_renderer)
	end
end)
