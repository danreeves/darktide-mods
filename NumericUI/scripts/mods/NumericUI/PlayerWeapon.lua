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
local TalentSettings = require("scripts/settings/talent/talent_settings")
local BreedActions = require("scripts/settings/breed/breed_actions")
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

-- Templates for the ammo-gained widget pool. Every HudElementPlayerWeapon gets its own copy,
-- because there is one element per weapon slot and each owns its own ammo_gained_* widgets.
local ammo_gained_widget_templates = {}

-- "ammo_text_" .. i built once instead of every frame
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

-- The buff the starter Servo-Skull's order gives the Skitarius while the skull is empowered. The Artificer
-- Servo-Skull stays empowered, so only Noospheric Command's faster fire after each order is timed for it, from the
-- buff that talent gives the skull itself.
local SERVO_SKULL_ORDER_BUFF = CompanionServoSkullSettings.buffs.base_order_ability_buff_name_player_dummy
local NOOSPHERIC_COMMAND_BUFF = CompanionServoSkullSettings.buffs.shooting_tagging_buff_name

-- The Purgator's flames run for a fixed time from when the skull is sent off, through the two states it shows then:
-- flying to its spot, and burning once there
local servo_skull_actions = BreedActions.companion_servo_skull
local purgator_flames_action = servo_skull_actions and servo_skull_actions.shoot_flames
local PURGATOR_DURATION = purgator_flames_action and purgator_flames_action.duration
local PURGATOR_SPECIAL_RULE = SpecialRulesSettings.special_rules.cryptic_servo_skull_flamethrower
local PURGATOR_FLAMES_STATE = CompanionServoSkullSettings.STATES.flamethrower
local PURGATOR_FLAMES_SHOOTING_STATE = CompanionServoSkullSettings.STATES.flamethrower_shooting

local adamant_blitz_settings = TalentSettings.adamant and TalentSettings.adamant.blitz_ability
local shock_mine_settings = adamant_blitz_settings and adamant_blitz_settings.shock_mine
local SHOCK_MINE_DURATION = shock_mine_settings and shock_mine_settings.duration

-- The pool each fire and chem grenade leaves, by the explosion it leaves it with
local POOL_GRENADE_PROJECTILES = { "fire_grenade", "broker_tox_grenade" }
local pool_liquid_area_by_explosion = {}

for i = 1, #POOL_GRENADE_PROJECTILES do
	local projectile_template = ProjectileTemplates[POOL_GRENADE_PROJECTILES[i]]
	local fuse = projectile_template and projectile_template.damage and projectile_template.damage.fuse

	if fuse and fuse.explosion_template and fuse.liquid_area_template then
		pool_liquid_area_by_explosion[fuse.explosion_template] = fuse.liquid_area_template
	end
end

-- A pool spawns on the nav mesh found closest to its grenade's explosion, which the game looks for this far away
local pool_pairing_reach = math_max(LiquidAreaSettings.nav_mesh_above, LiquidAreaSettings.nav_mesh_below)
	+ LiquidAreaSettings.nav_mesh_lateral
local POOL_PAIRING_DISTANCE_SQ = pool_pairing_reach * pool_pairing_reach
local POOL_PAIRING_TIME = 1

-- The Hive Scum's Stimm is the only pocketable with an ability, and the buff it gives whoever it is injected into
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

-- How long the Stimm must be seen without a charge before getting one back counts as a recharge. A client that
-- mispredicts a use, or a use the server turns down, can show the spent charge back until the server corrects it,
-- while a real recharge takes at least 15 seconds. A correction first seen later than this, behind a menu or after a
-- long frame, still reads as a recharge.
local STIMM_READY_MIN_EMPTY_TIME = 1
-- The Stimm ready notification's icon, the Havoc "Stimmed" mutator's. It has no package of its own, and the only HUD
-- package that has it is the tactical overlay's, which every HUD with a weapon HUD loads. The notification feed outlives
-- a HUD (death, hogtie, mission end), so NumericUI holds that package itself while the notification is turned on.
local STIMM_READY_ICON = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_stimmed_minions"
local STIMM_READY_ICON_PACKAGE = "packages/ui/hud/tactical_overlay/tactical_overlay"
local STIMM_READY_ICON_PACKAGE_REFERENCE = "NumericUI_stimm_ready_icon"
-- the notification feed's background behind a found Plasteel stash
local STIMM_READY_NOTIFICATION_COLOR = Color.terminal_grid_background(100, true)

-- Blinder's talent buff, and the buff whose stacks count its kills towards the next grenade. The server adds a stack
-- for every kill it counts and sends it to the owner, so the stack count is the game's own count on every client.
local BLITZ_KILL_COUNTER_BUFF = "broker_passive_blitz_charge_on_kill"
local BLITZ_KILL_STACK_BUFF = "broker_passive_blitz_charge_on_kill_stack"

local broker_talent_settings = TalentSettings.broker
local flash_grenade_settings = broker_talent_settings
	and broker_talent_settings.blitz
	and broker_talent_settings.blitz.flash_grenade
local blitz_kills_per_charge = flash_grenade_settings and flash_grenade_settings.num_kills

-- "20" .. "1" built once instead of every frame
local blitz_kill_texts = {}

for i = 1, blitz_kills_per_charge or 0 do
	blitz_kill_texts[i] = string_format("%d", i)
end

-- The upgrade icon of an improved Ammo or Medical Crate stands where a Blitz shows its charge count: its chevrons as
-- tall as a digit of the count, at the digit's right edge and middle. Vanilla places the count's right edge just inside
-- the slot's icon and grows its font from the default to the focused size as the slot is wielded.
local ammo_offsets_icon = HudElementPlayerWeaponHandlerSettings.ammo_offsets_icon
local AMMO_OFFSET_X_DEFAULT = ammo_offsets_icon.default[1]
local AMMO_OFFSET_X_SHRINK = ammo_offsets_icon.small[1] - AMMO_OFFSET_X_DEFAULT
local AMMO_FONT_SIZE_DEFAULT = HudElementPlayerWeaponSettings.ammo_font_size_default
local AMMO_FONT_SIZE_GROWTH = HudElementPlayerWeaponSettings.ammo_font_size_focused - AMMO_FONT_SIZE_DEFAULT
-- Per point of the count's font size, measured against a count in game: the icon's size, and how far its right edge
-- lies from the count's right edge. A digit is 0.716 tall and ends 0.034 inside the count's right edge; the chevrons
-- fill 48 x 78 of the icon's 128 x 128, centred.
local DEPLOYABLE_UPGRADE_ICON_SIZE = 0.716 * 128 / 78
local DEPLOYABLE_UPGRADE_ICON_X = DEPLOYABLE_UPGRADE_ICON_SIZE * 40 / 128 - 0.034
-- The digit's middle, measured in game with the slot wielded and not: this far below the slot's middle, moving up by
-- this much per point of font size
local DEPLOYABLE_UPGRADE_ICON_Y = 9.7
local DEPLOYABLE_UPGRADE_ICON_Y_PER_FONT_SIZE = -0.309
-- As the slot is wielded, vanilla moves the count 10 further into the icon, which a Blitz icon leaves room for. The
-- crates fill more of their icon, so a wielded crate's upgrade icon stays this much further left, which leaves it the
-- gap a wielded Blitz's count leaves to its icon (measured in game).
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

-- Each colour setting's channels. mod.setting hands out a new table after every settings change, so a setting is
-- only validated again when its table changes.
local setting_colors = {}
local setting_color_sources = {}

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

-- Copies a colour's channels from first_channel on (1 with alpha, 2 without), returning whether any changed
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

-- the reserve as vanilla's _set_ammo_amount draws it: the total minus the clips in use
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

local function _update_blitz_cooldown_style(self, widget)
	_update_cooldown_text_style(
		self,
		widget,
		mod.setting("blitz_cooldown_font_size") or BLITZ_COOLDOWN_FONT_SIZE_DEFAULT,
		(mod.setting("blitz_cooldown_x_offset") or BLITZ_COOLDOWN_X_OFFSET_DEFAULT) - _blitz_counter_extra_width(self),
		mod.setting("blitz_cooldown_y_offset") or BLITZ_COOLDOWN_Y_OFFSET_DEFAULT
	)
end

local function _update_stimm_cooldown_style(self, widget)
	_update_cooldown_text_style(
		self,
		widget,
		mod.setting("stimm_cooldown_font_size") or STIMM_COOLDOWN_FONT_SIZE_DEFAULT,
		mod.setting("stimm_cooldown_x_offset") or STIMM_COOLDOWN_X_OFFSET_DEFAULT,
		mod.setting("stimm_cooldown_y_offset") or STIMM_COOLDOWN_Y_OFFSET_DEFAULT
	)
end

local function _find_buff(buff_extension, buff_name)
	local buffs = buff_extension:buffs()

	for i = 1, #buffs do
		local buff = buffs[i]

		if buff:template_name() == buff_name then
			return buff
		end
	end
end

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

-- Kills left until Blinder restores a grenade, or nil without the talent. The kill that restores it can leave the
-- stacks at or above the threshold until the server's removal of them all arrives, which already starts a new cycle.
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

-- The Refraction Emitter's field lasts as long as its activation action, which ends early only when a Daemonhost
-- grabs the Skitarius or a Beast of Nurgle swallows them. Its buff has no duration of its own.
local function _refraction_emitter_time_remaining(self, t)
	local unit_data_extension = self._parent:get_player_extension(self._data.player, "unit_data_system")
	local action_component = unit_data_extension and unit_data_extension:read_component("grenade_ability_action")

	if action_component and action_component.current_action_name ~= "none" then
		return action_component.end_t - t
	end
end

-- Seconds left on a Servo-Skull buff. The instance is cached on the element, which has a single Blitz.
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

-- The starter Servo-Skull's order, read from its buff on the Skitarius
local function _servo_skull_order_time_remaining(self, t)
	return _skull_buff_time_remaining(
		self,
		self._parent:get_player_extension(self._data.player, "buff_system"),
		SERVO_SKULL_ORDER_BUFF,
		t
	)
end

-- Noospheric Command's faster fire after an order to the Artificer Servo-Skull, read from its buff on the skull. The
-- server syncs the skull's buffs to every client, and a new order restarts the buff.
local function _noospheric_command_time_remaining(self, t)
	local player_unit = self._data.player.player_unit
	local companion_spawner_extension = player_unit
		and ScriptUnit.has_extension(player_unit, "companion_spawner_system")
	-- the skull is the Skitarius' only companion
	local skull_unit = companion_spawner_extension and companion_spawner_extension:companion_units()[1]

	return _skull_buff_time_remaining(
		self,
		skull_unit and ALIVE[skull_unit] and ScriptUnit.has_extension(skull_unit, "buff_system"),
		NOOSPHERIC_COMMAND_BUFF,
		t
	)
end

-- The Purgator's flames are timed on the server alone. Every machine sees the skull's state, though, so the clock
-- starts when it turns to flames and stops when it turns back. The skull reaching its spot only switches between the
-- two flame states, so it leaves the clock running. A flame state seen before the skull was seen idle has an unknown
-- start, so it gets no timer. A client sees the state slightly later than the server, so its timer is an estimate.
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

-- The Veteran's smoke clouds, the only kind a Veteran owns
local function _smoke_time_remaining(self, t)
	return mod.smoke_fog_time_remaining(self._data.player, t)
end

-- The local player's fire and chem pools by liquid area unit, with the fixed time each one ends. Only the server
-- knows whose pool is whose, so each pool is paired with the explosion that left it: every machine sees who threw
-- the grenade that exploded, and its pool spawns next to the explosion straight after. A client sees both slightly
-- later than the server, so its timer is an estimate.
local pool_end_times = {}
local pending_pool_area_template
local pending_pool_t
local pending_pool_position = Vector3Box()

-- Runs for every explosion on clients, and on the server when it isn't dedicated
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

-- The local player's Shock Mines by unit, with the fixed time each one ends. A mine starts its time when the first
-- enemy triggers it, on the server alone. Its script component, which every machine runs, links the first target
-- straight after, so the clock starts there. A client sees the link slightly later than the server, so its timer is
-- an estimate. A mine keeps its entry until it is destroyed, so later links never start it again.
local shock_mine_end_times = {}

-- Component scripts need the component() function from scripts/components/components.lua, which the game first loads
-- when the title screen spawns its level. That can be after NumericUI loads, and a component required before then fails
-- and makes the game crash when it requires the component itself, so the hook waits for the game's own load.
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

-- With two mines running, the one triggered first runs out first. The game releases a mine's ownership when the mine
-- is destroyed, and every mission starts with a new spawn manager, so mines from an earlier mission are dropped too.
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

-- Blitzes with a timed effect of their own, by ability name. The Artificer Servo-Skull's lasting bonuses, the
-- Medicae Servo-Skull's healing, enemy debuffs and talent buffs are left out, apart from Noospheric Command, which
-- times the Artificer Servo-Skull's orders.
local BLITZ_ACTIVE_TIME_FUNCS = {
	cryptic_force_field = _refraction_emitter_time_remaining,
	cryptic_servo_skull_order_base = _servo_skull_order_time_remaining,
	cryptic_servo_skull_order_base_inactive = _noospheric_command_time_remaining,
	cryptic_servo_skull_order = PURGATOR_DURATION and _purgator_time_remaining,
	veteran_smoke_grenade = _smoke_time_remaining,
	zealot_fire_grenade = _pool_time_remaining,
	broker_tox_grenade = _pool_time_remaining,
	adamant_shock_mine = SHOCK_MINE_DURATION and _shock_mine_time_remaining,
}

-- Seconds left on the equipped Blitz's timed effect, or nil when none is running. How it is read is cached on the
-- element, which keeps the ability it was created with; false for Blitzes without a timed effect.
local function _blitz_active_time_remaining(self)
	local time_func = self._numericui_blitz_active_time_func

	if time_func == nil then
		time_func = BLITZ_ACTIVE_TIME_FUNCS[self._ability.name] or false
		self._numericui_blitz_active_time_func = time_func
	end

	if not time_func then
		return
	end

	local remaining = time_func(self, FixedFrame.get_latest_fixed_time())

	if remaining and remaining > 0 then
		return remaining
	end
end

-- The recharge as a countdown or as a percentage of the vanilla progress, or nil while the shown value is unchanged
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

-- Vanilla never colours this text, so all four channels are the player's
local function _update_blitz_text_style(self, widget, color_setting_id)
	_update_blitz_cooldown_style(self, widget)

	local text_color = _setting_color(color_setting_id, BLITZ_TEXT_COLOR_DEFAULT)

	if _set_color_channels(widget.style.blitz_cooldown.text_color, text_color, 1) then
		widget.dirty = true
	end
end

local function _update_blitz_cooldown_text(self, dt)
	local widget = self._widgets_by_name.blitz_cooldown

	if not widget then
		return
	end

	local content = widget.content
	local active_remaining = mod.setting("show_blitz_active_timer") and _blitz_active_time_remaining(self)
	local new_text

	if active_remaining then
		_update_blitz_text_style(self, widget, "blitz_active_text_color")

		-- tenths of a second, so a running effect reads differently from the whole-second recharge after it
		local tenths = math_floor(active_remaining * 10)

		-- the recharge text below must be rebuilt once the effect ends
		content._numericui_last_value = nil

		if content._numericui_last_active_value ~= tenths then
			content._numericui_last_active_value = tenths
			new_text = string_format("%.1f", tenths / 10)
		end
	else
		content._numericui_last_active_value = nil

		local cooldown_format = mod.setting("blitz_cooldown_format")

		if cooldown_format ~= "time" and cooldown_format ~= "percent" then
			content._numericui_last_value = nil
			new_text = " "
		else
			local remaining, progress, kills_remaining = _blitz_remaining_cooldown(self, dt)

			if kills_remaining then
				_update_blitz_text_style(self, widget, "blitz_cooldown_text_color")

				-- a timer or percent value equal to the kill count must still be rebuilt once the timer is back
				content._numericui_last_value = nil
				new_text = blitz_kill_texts[kills_remaining]
			elseif not remaining then
				content._numericui_last_value = nil
				new_text = " "
			else
				_update_blitz_text_style(self, widget, "blitz_cooldown_text_color")

				new_text = _cooldown_text(content, cooldown_format, remaining, progress)
			end
		end
	end

	if new_text and content.blitz_cooldown ~= new_text then
		content.blitz_cooldown = new_text
		widget.dirty = true
	end
end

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

-- Whether this slot holds the Hive Scum's Stimm. An element keeps the ability it was created with.
local function _is_stimm(self)
	local is_stimm = self._numericui_is_stimm

	if is_stimm == nil then
		is_stimm = self._ability_type == STIMM_ABILITY_TYPE and self._ability.ability_group == STIMM_ABILITY_GROUP
		self._numericui_is_stimm = is_stimm
	end

	return is_stimm
end

-- Seconds left on the Hive Scum's own Stimm, or nil when it isn't running. The Stimm holds its recharge until its buff
-- ends, so the buff is only looked for while that recharge is paused: a Stimm injected into a teammate starts the
-- recharge straight away, and one a teammate injects into you leaves your own Stimm as it was.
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

-- Vanilla never colours this text, so all four channels are the player's
local function _update_stimm_text_style(self, widget, color_setting_id)
	_update_stimm_cooldown_style(self, widget)

	local text_color = _setting_color(color_setting_id, STIMM_TEXT_COLOR_DEFAULT)

	if _set_color_channels(widget.style.blitz_cooldown.text_color, text_color, 1) then
		widget.dirty = true
	end
end

local function _update_stimm(self)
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

	if active_remaining and show_active then
		_update_stimm_text_style(self, widget, "stimm_active_text_color")

		-- tenths of a second, so a running Stimm reads differently from the whole-second recharge after it
		local tenths = math_floor(active_remaining * 10)

		-- the recharge text below must be rebuilt once the Stimm ends
		content._numericui_last_value = nil

		if content._numericui_last_active_value ~= tenths then
			content._numericui_last_active_value = tenths
			new_text = string_format("%.1f", tenths / 10)
		end
	elseif remaining then
		_update_stimm_text_style(self, widget, "stimm_cooldown_text_color")

		content._numericui_last_active_value = nil
		new_text = _cooldown_text(content, cooldown_format, remaining, self._charge_regen_progress)
	else
		content._numericui_last_value = nil
		content._numericui_last_active_value = nil
		new_text = " "
	end

	if new_text and content.blitz_cooldown ~= new_text then
		content.blitz_cooldown = new_text
		widget.dirty = true
	end
end

-- The package reference that keeps the notification's icon loaded while the notification is turned on, or false when
-- the package is gone after a game update
local stimm_ready_icon_load_id = nil
-- The notification feed's data for the message, built the first time it shows
local stimm_ready_notification_data = nil

-- Posts the Stimm ready notification, its icon in the ready Stimm icon colour. The icon only goes with it once the game
-- has it loaded, in case a game update moves it out of the package, so the feed never draws a material that isn't
-- there.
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

-- Posts a notification when the Hive Scum's own Stimm gets a charge back. Only a change this element sees counts: a new
-- one (mission start, respawn, rescue, HUD recreation, mod reload, turning the setting on) starts from what it reads
-- first, silently.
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

-- The keyword that improves this slot's Ammo or Medical Crate, or false. An element keeps the item it was created with.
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

-- Marks the slot's Ammo or Medical Crate while placing it would give its improved effect: colours its icon and shows
-- the upgrade icon next to it, in the icon's colour. Vanilla only colours the icon in set_wield_anim_progress, which
-- always runs before this update in the same frame, so the colour written here is the one drawn.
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
			_update_stimm(self)
			_update_stimm_ready_notification(self, t)
			_update_background_progress(self, "disable_stimm_background_progress")
		else
			_update_blitz_cooldown_text(self, dt)
			_update_background_progress(self, "disable_blitz_background_progress")
		end
	end

	local deployable_keyword = _improvable_keyword(self)

	if deployable_keyword then
		_update_improved_deployable(self, deployable_keyword, t, ui_renderer)
	end
end)
