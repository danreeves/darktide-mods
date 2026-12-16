local mod = get_mod("Healthbars")

local HudHealthBarLogic = require("scripts/ui/hud/elements/hud_health_bar_logic")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local BuffSettings = require("scripts/settings/buff/buff_settings")
-- Loaded by the game's boot before any mod (state_game's require tree, through the talent layout
-- parser), so this returns the table the game uses.
local BuffTemplates = require("scripts/settings/buff/buff_templates")
-- The DoT and debuff indicators: which an enemy has and what each shows (the status engine, set up
-- below the Stagger source), and the slots' ids, positions, packing and writers (set up in the
-- layout section below). This file loads each once; other renderers get the same instances from
-- template.get_status.
local Status = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsStatus")
local Layout = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsLayout")

local math_abs = math.abs
local math_ceil = math.ceil
local math_clamp = math.clamp
local math_max = math.max
local math_min = math.min
local string_find = string.find
local string_format = string.format
local table_clear = table.clear
local table_remove = table.remove
local rawget = rawget
local type = type
local Color = Color
local Managers = Managers
local GameSession_game_object_field = GameSession.game_object_field
local ScriptUnit_extension = ScriptUnit.extension
local ScriptUnit_has_extension = ScriptUnit.has_extension
local UIRenderer_draw_text = UIRenderer.draw_text
local Status_refresh = Status.refresh
local Status_new_state = Status.new_state
local Status_next_phase = Status.next_phase
local Status_wrap_timer = Status.wrap_timer
local Status_step = Status.step
local Status_poll = Status.poll
local Status_clear = Status.clear
local Layout_apply_overhead = Layout.apply_overhead
local Layout_clear_overhead = Layout.clear_overhead
local Layout_apply_boss = Layout.apply_boss
local Layout_hide_boss = Layout.hide_boss
-- Filled in place by Status.refresh; they exist before Status.init.
local STATUS_ANY = Status.ANY
local STATUS_POLL_INTERVAL = Status.POLL_INTERVAL
local STATUS_VERSION = Status.VERSION
-- The engine's counters; the boss bars' settings key is its resolution count (resolves).
local STATUS_COUNTERS = Status.counters

local template = {}

-- Settings are read many times per marker and frame. They are cached here and the cache is
-- cleared by `template.on_settings_changed`, which Healthbars.lua calls from `on_setting_changed`.
local settings_cache = {}
local SETTING_UNSET = {}
local settings_revision = 0

local function _setting(setting_id)
	local value = settings_cache[setting_id]

	if value == nil then
		value = mod:get(setting_id)

		if value == nil then
			value = SETTING_UNSET
		end

		settings_cache[setting_id] = value
	end

	if value == SETTING_UNSET then
		return nil
	end

	return value
end

template.on_settings_changed = function()
	table_clear(settings_cache)

	-- The status engine resolves the settings again, and the markers rewrite their indicator slots,
	-- when this changes.
	settings_revision = settings_revision + 1
end

-- The key the status engine last resolved the settings with (Status.refresh): the settings revision
-- and the Psykhanium's full-debug flag, which changes without a revision. Every caller of the
-- engine passes this same key, so it resolves once per change.
local status_revision, status_debug = -1, nil

-- The status engine and the slot layout this file loaded, and the settings revision, for another
-- renderer. Handed out by functions, as get_bar_style is (see there): the world-marker element's
-- table.clone copies a function by reference, so no marker copies the engine.
template.get_status = function()
	return Status, Layout
end

template.get_settings_revision = function()
	return settings_revision
end

-- The bar's look, in UI units before the HUD scale, with ARGB colours. The marker widget is built
-- from it (create_widget_defintion), and a renderer that draws the bars without world markers can
-- read the same values, so both look alike.
--
-- It is handed out by template.get_bar_style rather than kept on the template: the world-marker
-- element copies the template for every marker with table.clone, which copies every nested table
-- and only the reference of a function (hud_element_world_markers.lua:76-78, 118-119; table.lua:
-- 37-52), so a table here would cost each spawn nine tables. The widget clones its style, so the
-- colours are never written through it (ui_widget.lua:31-33).
local BAR_WIDTH = 120
local BAR_HEIGHT = 6

local BAR_STYLE = {
	width = BAR_WIDTH,
	height = BAR_HEIGHT,
	-- Taken off the background's and the max-health marker's width, as a gap next to the fill.
	spacing = 2,
	shield_height = 2,
	cap_size = { 12, BAR_HEIGHT + 12 },
	cap_material = "content/ui/materials/bars/simple/end",
	colors = {
		background = UIHudSettings.color_tint_0,
		ghost = { 255, 220, 100, 100 },
		health_max = { 200, 255, 255, 255 },
		bar = { 255, 220, 20, 20 },
		shield = { 255, 255, 255, 255 },
		cap = { 255, 255, 255, 255 },
	},
}

template.get_bar_style = function()
	return BAR_STYLE
end

local size = { BAR_WIDTH, BAR_HEIGHT }
template.size = size
template.name = "custom_healthbar"
template.unit_node = "j_head"
template.position_offset = { 0, 0, 0.4 }
template.check_line_of_sight = true
template.max_distance = 25
template.screen_clamp = false
template.remove_on_death_duration = 0.5

template.damage_number_settings = {
	first_hit_size_scale = 1.2,
	crit_hit_size_scale = 1.5,
	visibility_delay = 5,
	expand_bonus_scale = 30,
	default_color = "white",
	has_taken_damage_timer_y_offset = 34,
	weakspot_color = "yellow",
	fade_delay = 0.35,
	add_numbers_together_timer = 0.2,
	shrink_duration = 1,
	duration = 3,
	x_offset_between_numbers = 38,
	expand_duration = 0.2,
	crit_color = "orange",
	hundreds_font_size = 14.4,
	default_font_size = 17,
	has_taken_damage_timer_remove_after_time = 5,
	max_float_y = 100,
	dps_font_size = 14.4,
	x_offset = 1,
	dps_y_offset = -24,
	y_offset = 15,
}

template.bar_settings = {
	animate_on_health_increase = true,
	bar_spacing = BAR_STYLE.spacing,
	duration_health_ghost = 0.2,
	health_animation_threshold = 0.1,
	alpha_fade_delay = 0.3,
	duration_health = 0.5,
	alpha_fade_min_value = 50,
	alpha_fade_duration = 0.4,
}

local armor_type_string_lookup = {
	disgustingly_resilient = "loc_weapon_stats_display_disgustingly_resilient",
	super_armor = "loc_weapon_stats_display_super_armor",
	armored = "loc_weapon_stats_display_armored",
	resistant = "loc_glossary_armour_type_resistant",
	berserker = "loc_weapon_stats_display_berzerker",
	unarmored = "loc_weapon_stats_display_unarmored",
}
local DEFAULT_HIT_ZONE_NAME = "center_mass"
local LABEL_DISPLAY_MODE_ARMOUR_TYPE = "armour_type"
local LABEL_DISPLAY_MODE_ENEMY_NAME = "enemy_name"
local DEFAULT_POST_KILL_DISPLAY_DURATION = 1
local MIN_POST_KILL_DISPLAY_DURATION = 0
local MAX_POST_KILL_DISPLAY_DURATION = 10
local DEFAULT_DPS_REPORT_DURATION = 3
local MIN_DPS_REPORT_DURATION = 0
local MAX_DPS_REPORT_DURATION = 10

-- The look of the damage numbers, the DPS report and the info label: the logic pass's style, in UI
-- units before the HUD scale. The marker widget's logic pass is built from it
-- (create_widget_defintion), and a renderer that draws the texts without world markers reads the
-- same values. Handed out by functions, as get_bar_style is (see there), so no marker copies them.
local TEXT_FONT_SETTINGS = UIFontSettings.nameplates
local TEXT_STYLE = {
	font_type = TEXT_FONT_SETTINGS.font_type,
	text_color = TEXT_FONT_SETTINGS.text_color,
	offset = { -size[1] * 0.5, -size[2], 2 },
	size = { 600, size[2] },
}

template.get_text_style = function()
	return TEXT_STYLE
end

-- The info label's loc key per armour type, the hit zone it assumes without one, and its name mode.
template.get_armor_type_loc_keys = function()
	return armor_type_string_lookup
end

template.default_hit_zone_name = DEFAULT_HIT_ZONE_NAME
template.LABEL_ENEMY_NAME = LABEL_DISPLAY_MODE_ENEMY_NAME

local function _feature_enabled(setting_id)
	return mod._psykhanium_full_debug_display == true or _setting(setting_id) == true
end

template.fade_settings = {
	fade_to = 1,
	fade_from = 0.1,
	default_fade = 0.1,
	distance_max = template.max_distance,
	distance_min = template.max_distance * 0.5,
	easing_function = math.ease_out_quad,
}

-- ---------------------------------------------------------------------------
-- UI helpers
-- ---------------------------------------------------------------------------

local function _set_rgb(dst, src)
	dst[2], dst[3], dst[4] = src[2], src[3], src[4]
end

local function _localize_or_fallback(loc_key, fallback)
	if not loc_key or loc_key == "" then
		return fallback or ""
	end

	local localized_text = Localize(loc_key)
	if not localized_text or localized_text == "" or string_find(localized_text, "<unlocalized") then
		return fallback or ""
	end

	return localized_text
end

local function _localized_breed_name(breed)
	if not breed then
		return ""
	end

	return _localize_or_fallback(breed.display_name, "")
end

local function _damage_label_enabled(ui_content)
	return ui_content and ui_content.healthbars_show_info_label == true or false
end

local function _damage_label_display_mode(ui_content)
	if mod._psykhanium_full_debug_display then
		return LABEL_DISPLAY_MODE_ARMOUR_TYPE
	end

	return ui_content and ui_content.healthbars_info_label_content or LABEL_DISPLAY_MODE_ARMOUR_TYPE
end

local function _damage_label_uses_hit_zone(ui_content)
	return _damage_label_enabled(ui_content) and
		_damage_label_display_mode(ui_content) == LABEL_DISPLAY_MODE_ARMOUR_TYPE
end

local function _damage_label_visible(ui_content)
	return ui_content.post_kill_ui_visible ~= false and
		(ui_content.damage_has_started or ui_content.has_active_debuff or ui_content.visibility_delay or
			ui_content.fade_delay)
end

local function _post_kill_display_duration()
	local duration = _setting("post_kill_display_duration") or DEFAULT_POST_KILL_DISPLAY_DURATION

	return math_clamp(duration, MIN_POST_KILL_DISPLAY_DURATION, MAX_POST_KILL_DISPLAY_DURATION)
end

local function _dps_report_duration()
	local duration = _setting("dps_report_duration") or DEFAULT_DPS_REPORT_DURATION

	return math_clamp(duration, MIN_DPS_REPORT_DURATION, MAX_DPS_REPORT_DURATION)
end

local function _damage_label_text(ui_content)
	local display_mode = _damage_label_display_mode(ui_content)

	if display_mode == LABEL_DISPLAY_MODE_ENEMY_NAME then
		return ui_content.enemy_name_text or _localized_breed_name(ui_content.breed)
	end

	local hit_zone_name = ui_content.last_hit_zone_name or DEFAULT_HIT_ZONE_NAME

	local breed = ui_content.breed
	local armor_type = breed and breed.armor_type

	if breed and breed.hitzone_armor_override and breed.hitzone_armor_override[hit_zone_name] then
		armor_type = breed.hitzone_armor_override[hit_zone_name]
	end

	local armor_type_loc_string = armor_type and armor_type_string_lookup[armor_type] or ""

	return _localize_or_fallback(armor_type_loc_string, "")
end

-- ---------------------------------------------------------------------------
-- Debuff layout
-- ---------------------------------------------------------------------------

local MAX_DEBUFF_SLOTS_ALLOC = 16 -- maximum number of slots

local ICON_SIZE = 25
local DEFAULT_DOT_TEXT_FONT_SIZE = 14
local GRID_COLS = 8
local GRID_GAP_X = 4
local GRID_GAP_Y = 4
local BAR_TO_DEBUFF_MARGIN_Y = 5
local COLOR_WHITE = { 255, 255, 255, 255 }
local COLOR_YELLOW = { 255, 255, 255, 0 }
local DEFAULT_STATUS_TEXT_COLOR = COLOR_YELLOW

Layout.init({
	slots = MAX_DEBUFF_SLOTS_ALLOC,
	cols = GRID_COLS,
	icon_size = ICON_SIZE,
	gap_x = GRID_GAP_X,
	gap_y = GRID_GAP_Y,
	bar_margin_y = BAR_TO_DEBUFF_MARGIN_Y,
	-- The info label takes the row below the bar, so the indicators sit this much lower.
	label_row_shift = 20,
	boss_base_y = -61,
	boss_z = 100,
	-- The top boss bars' name, centred 48 above the bar's centre since Darktide 1.14
	-- (hud_element_boss_health_definitions.lua:31-39).
	boss_name_y = -48,
	-- A top bar's two rows over a captain's Toughness bar. That bar's node is top-aligned at
	-- -13 - (8 + 6) = -27 from the health bar's node (hud_element_boss_health_definitions.lua:20-24,
	-- 107-113), 6 high with 4 more of background (hud_element_boss_toughness_settings.lua:11-14), so
	-- its background spans 68-78 at the top bars' 101: its top 33 above their centre. The row nearest
	-- the bar ends 2 above that, at -35: 15.5 higher than without the lift (-32 + 12.5).
	boss_lift = -15.5,
	-- The writers present the indicators through it.
	status = Status,
})

local STATUS_ICON_IDS, STATUS_TEXT_IDS = Layout.ICON_IDS, Layout.TEXT_IDS
local BOSS_STATUS_ICON_IDS, BOSS_STATUS_TEXT_IDS = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
local BOSS_NAME_Y = Layout.BOSS_NAME_Y
-- The slots' positions below the bar: x, and y or, with the info label's row, y_label.
local OVERHEAD_GRID = Layout.overhead_grid(template.size[1], template.size[2])

local function _hide_post_kill_ui(content, style, marker)
	content.post_kill_ui_visible = false
	content.has_active_debuff = false
	content.fade_delay = nil
	marker._had_active_debuff = false

	table_clear(content.damage_numbers)

	-- The indicators go, and their slots empty. The signature stays, as it did when this emptied
	-- the list of indicators.
	local status = marker.healthbars_status

	if status then
		Status_clear(status)
	end

	Layout_clear_overhead(content, status)

	style.bar.visible = false
	style.ghost_bar.visible = false
	style.health_max.visible = false
	style.bar_end.visible = false
	style.background.visible = false
	style.shield_bar.visible = false
end

-- The unit's own max health, read once while it is alive and kept in the marker. It is set when
-- the unit spawns and never changes afterwards; the breed's base value from the difficulty
-- manager is wrong under Havoc and other health modifiers, and on a client every read is a
-- game-session field (scripts/extension_systems/health/husk_health_extension.lua:81-83).
local function _unit_max_health(content, health_extension, is_dead)
	local max_health = content.unit_max_health

	if max_health == nil and health_extension and not is_dead then
		max_health = health_extension:max_health()
		content.unit_max_health = max_health
	end

	return max_health or Managers.state.difficulty:get_minion_max_health(content.breed.name)
end

local function get_minion_shield_health(unit)
	local shield_extension = ScriptUnit_has_extension(unit, "shield_system")

	if not shield_extension then
		return nil
	end

	local state_managers = Managers.state
	local game_session_manager = state_managers and state_managers.game_session
	local unit_spawner_manager = state_managers and state_managers.unit_spawner

	if not game_session_manager or not unit_spawner_manager then
		return nil
	end

	local game_session = game_session_manager:game_session()
	local game_object_id = unit_spawner_manager:game_object_id(unit)

	if not game_session or not game_object_id then
		return nil
	end

	local shield_health = GameSession_game_object_field(game_session, game_object_id, "shield_health")
	local shield_max_health = GameSession_game_object_field(game_session, game_object_id, "shield_max_health")

	if not shield_health or not shield_max_health or shield_max_health <= 0 then
		return nil
	end

	return shield_health, shield_max_health, shield_health / shield_max_health
end

-- ---------------------------------------------------------------------------
-- Damage number rendering (logic pass)
-- ---------------------------------------------------------------------------

-- UIRenderer.script_draw_text sets every field of its options table on each call and the text is
-- drawn at once, so the calls here share one table.
local TEXT_OPTIONS = {}
local DAMAGE_NUMBER_TEXT_COLOR = { 255, 255, 255, 255 }
local ADVANCE_ONLY_STYLE = {}
local ADVANCE_ONLY_POSITION = { 0, 0, 0 }
local named_colors = {}

local function _named_color(name)
	local color = named_colors[name]

	if not color then
		color = Color[name](255, true)
		named_colors[name] = color
	end

	return color
end

-- The damage numbers' colours by name (damage_number_settings' default_color, weakspot_color and
-- crit_color), for another renderer.
template.named_color = _named_color

local function _draw_damage_label(template, ui_renderer, ui_style, ui_content, position)
	if not _damage_label_enabled(ui_content) or not _damage_label_visible(ui_content) then
		return
	end

	local settings = template.damage_number_settings
	local scale = RESOLUTION_LOOKUP.scale
	local font_type = ui_style.font_type
	local font_size = settings.dps_font_size * scale
	local label_text = _damage_label_text(ui_content)

	if label_text == "" then
		return
	end

	local z0 = position[3]
	local x0 = position[1] + settings.x_offset
	local y0 = position[2] + settings.y_offset
	local label_pos = Vector3(x0, y0 - settings.has_taken_damage_timer_y_offset, z0)

	UIRenderer_draw_text(ui_renderer, label_text, font_size, font_type, label_pos, ui_style.size, ui_style.text_color,
		TEXT_OPTIONS)
end

-- With `advance_dt` nothing is drawn: only the damage number and DPS timers advance, by that
-- time. The update uses it for a marker that is fully transparent and skips its draw.
local function _draw_damage_numbers(template, ui_renderer, ui_style, ui_content, position, advance_dt)
	local settings = template.damage_number_settings
	local damage_numbers = ui_content.damage_numbers
	local num = ui_content.post_kill_ui_visible ~= false and ui_content.healthbars_show_damage_numbers == true and
		#damage_numbers or 0
	local show_dps = ui_content.damage_has_started and ui_content.healthbars_show_dps == true and
		(not ui_content.dead or (ui_content.dps_report_timer or 0) > 0)
	if num == 0 and not show_dps then
		return
	end

	local dt = advance_dt or ui_renderer.dt
	local scale = RESOLUTION_LOOKUP.scale

	local default_font_size = settings.default_font_size * scale
	local dps_font_size = settings.dps_font_size * scale
	local font_type = ui_style.font_type

	local original_x = position[1]
	local original_y = position[2]
	local original_z = position[3]
	local z0 = original_z
	local x0 = original_x + settings.x_offset
	local y0 = original_y + settings.y_offset

	if num > 0 then
		local hundreds_font_size = settings.hundreds_font_size * scale
		local default_color = _named_color(settings.default_color)
		local crit_color = _named_color(settings.crit_color)
		local weakspot_color = _named_color(settings.weakspot_color)
		local text_color = DAMAGE_NUMBER_TEXT_COLOR

		text_color[1], text_color[2], text_color[3], text_color[4] =
			default_color[1], default_color[2], default_color[3], default_color[4]

		for i = num, 1, -1 do
			local dn = damage_numbers[i]
			local progress = math_clamp(dn.time / dn.duration, 0, 1)

			if progress >= 1 then
				table_remove(damage_numbers, i)
			else
				dn.time = dn.time + dt
			end

			if dn.was_critical then
				_set_rgb(text_color, crit_color)
				dn.expand_duration = settings.expand_duration
			elseif dn.hit_weakspot then
				_set_rgb(text_color, weakspot_color)
			else
				_set_rgb(text_color, default_color)
			end

			local value = dn.value
			local font_size = (value <= 99) and default_font_size or hundreds_font_size

			-- Expand then shrink behavior (same timing logic as original)
			if dn.expand_duration then
				local expand_progress = math_clamp(dn.expand_time / dn.expand_duration, 0, 1)
				local anim_progress = 1 - expand_progress
				font_size = font_size + settings.expand_bonus_scale * anim_progress

				if expand_progress >= 1 then
					dn.expand_duration = nil
					dn.shrink_start_t = dn.duration - settings.shrink_duration
				else
					dn.expand_time = dn.expand_time + dt
				end
			elseif dn.shrink_start_t and dn.shrink_start_t < dn.time then
				local diff = dn.time - dn.shrink_start_t
				local percentage = diff / settings.shrink_duration
				local s = 1 - percentage
				font_size = font_size * s
				text_color[1] = text_color[1] * s
			end

			local current_order = num - i
			if current_order == 0 then
				local scale_size = dn.was_critical and settings.crit_hit_size_scale or settings.first_hit_size_scale
				font_size = font_size * scale_size
			end

			position[3] = z0 + current_order
			position[2] = y0
			position[1] = x0 + current_order * settings.x_offset_between_numbers

			if not advance_dt then
				UIRenderer_draw_text(ui_renderer, value, font_size, font_type, position, ui_style.size, text_color,
					TEXT_OPTIONS)
			end
		end
	end

	-- DPS report, shown after death. Its time span is set in the update when the unit dies.
	if show_dps then
		if ui_content.dead and not advance_dt then
			local dps_pos = Vector3(x0, y0 - settings.dps_y_offset, z0)
			local elapsed = ui_content.damage_has_started_timer
			-- Never below 0, should the damage at death come from the breed's base health
			-- (see _unit_max_health).
			local dealt = math_max(ui_content.damage_taken - (ui_content.damage_taken_at_enter or 0), 0)
			local dps = (elapsed and elapsed > 1) and (dealt / elapsed) or dealt
			local text = string_format("%d DPS", dps)

			UIRenderer_draw_text(ui_renderer, text, dps_font_size, font_type, dps_pos, ui_style.size, ui_style
				.text_color, TEXT_OPTIONS)
		end
	end

	-- restore values for any later pass that might use them
	ui_style.font_size = default_font_size
	position[3], position[2], position[1] = original_z, original_y, original_x
end

-- ---------------------------------------------------------------------------
-- Widget definition
-- ---------------------------------------------------------------------------

local ICON_DEFAULT_COLORS = {
	{ 255, 255, 0,   0 },
	{ 255, 255, 102, 0 },
	{ 255, 0,   255, 0 },
	{ 255, 120, 210, 255 },
	COLOR_WHITE,
}

-- hook_require definitions remain injected while DMF disables the mod's normal hooks.
local function _transparent_color(color)
	return { 0, color[2], color[3], color[4] }
end

-- A boss bar's indicator widget for a bar `bar_width` wide whose centre is at `center_x` on the node
-- `scenegraph_id` (default "health_bar", the static bars' node), with `content_overrides` merged into
-- its content (UIWidget.create_definition's own argument). Its content's healthbars_row_width is the
-- bar's width, which a row of indicators spans at most (Layout.apply_boss shrinks a longer row).
template.create_vanilla_boss_indicator_definition = function(bar_width, center_x, scenegraph_id, content_overrides)
	local header_font_setting_name = "nameplates"
	local header_font_settings = UIFontSettings[header_font_setting_name]
	local passes = {}
	local grid = Layout.boss_grid(bar_width, center_x)
	local icon_z = Layout.BOSS_Z

	for i = 1, MAX_DEBUFF_SLOTS_ALLOC do
		local icon_id = BOSS_STATUS_ICON_IDS[i]
		local stacks_id = BOSS_STATUS_TEXT_IDS[i]
		local x, y = grid.x[i], grid.y[i]

		passes[#passes + 1] = {
			pass_type = "texture",
			style_id = icon_id,
			value_id = icon_id,
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "center",
				offset = { x, y, icon_z },
				size = { ICON_SIZE, ICON_SIZE },
				color = _transparent_color(ICON_DEFAULT_COLORS[i] or COLOR_WHITE),
			},
			visibility_function = function(content, style)
				return content.healthbars_indicator_active == true and content[icon_id] ~= nil
			end,
		}

		passes[#passes + 1] = {
			pass_type = "text",
			style_id = stacks_id,
			value_id = stacks_id,
			value = "",
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "center",
				text_vertical_alignment = "bottom",
				text_horizontal_alignment = "right",
				offset = { x, y, icon_z + 1 },
				size = { ICON_SIZE, ICON_SIZE },
				font_type = header_font_settings.font_type,
				font_size = DEFAULT_DOT_TEXT_FONT_SIZE,
				text_color = {
					0,
					DEFAULT_STATUS_TEXT_COLOR[2],
					DEFAULT_STATUS_TEXT_COLOR[3],
					DEFAULT_STATUS_TEXT_COLOR[4],
				},
			},
			visibility_function = function(content, style)
				return content.healthbars_indicator_active == true and content[stacks_id] ~= nil and
					content[stacks_id] ~= ""
			end,
		}
	end

	-- Set on the definition's own content, which create_definition merged the overrides into
	-- (ui_widget.lua:106-110), so the caller's table stays as it was.
	local definition = UIWidget.create_definition(passes, scenegraph_id or "health_bar", content_overrides)

	definition.content.healthbars_row_width = bar_width

	return definition
end

template.create_widget_defintion = function(template, scenegraph_id)
	local header_font_setting_name = "nameplates"
	local header_font_settings = UIFontSettings[header_font_setting_name]

	local bar_style = template.get_bar_style()
	local colors = bar_style.colors
	local bar_size = { bar_style.width, bar_style.height }
	local bar_offset = { -bar_style.width * 0.5, 0, 0 }
	-- The logic pass's style takes the text style's values into tables of its own.
	local text_style = template.get_text_style()
	local text_offset = text_style.offset
	local text_size = text_style.size

	local passes = {
		{
			pass_type = "logic",
			value = function(pass, ui_renderer, ui_style, ui_content, position, size)
				_draw_damage_numbers(template, ui_renderer, ui_style, ui_content, position)
				_draw_damage_label(template, ui_renderer, ui_style, ui_content, position)
			end,
			style = {
				horizontal_alignment = "left",
				font_size = 30,
				text_vertical_alignment = "bottom",
				text_horizontal_alignment = "left",
				vertical_alignment = "center",
				offset = { text_offset[1], text_offset[2], text_offset[3] },
				font_type = text_style.font_type,
				text_color = text_style.text_color,
				size = { text_size[1], text_size[2] },
			},
		},
		{
			value = "content/ui/materials/backgrounds/default_square",
			style_id = "background",
			pass_type = "rect",
			style = {
				vertical_alignment = "center",
				offset = bar_offset,
				size = bar_size,
				color = colors.background,
			},
		},
		{
			value = "content/ui/materials/backgrounds/default_square",
			style_id = "ghost_bar",
			pass_type = "rect",
			style = {
				vertical_alignment = "center",
				offset = { bar_offset[1], bar_offset[2], 2 },
				size = bar_size,
				color = colors.ghost,
			},
		},
		{
			value = "content/ui/materials/backgrounds/default_square",
			style_id = "health_max",
			pass_type = "rect",
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "center",
				offset = { bar_offset[1], bar_offset[2], 1 },
				size = bar_size,
				color = colors.health_max,
			},
		},
		{
			value = "content/ui/materials/backgrounds/default_square",
			style_id = "bar",
			pass_type = "rect",
			style = {
				vertical_alignment = "center",
				offset = { bar_offset[1], bar_offset[2], 3 },
				size = bar_size,
				color = colors.bar,
			},
		},
		{
			value = "content/ui/materials/backgrounds/default_square",
			style_id = "shield_bar",
			pass_type = "rect",
			style = {
				vertical_alignment = "center",
				offset = {
					bar_offset[1],
					bar_offset[2] - (bar_size[2] - bar_style.shield_height) * 0.5,
					5,
				},
				size = { bar_size[1], bar_style.shield_height },
				color = colors.shield,
				visible = false,
			},
		},
		{
			value = bar_style.cap_material,
			style_id = "bar_end",
			pass_type = "texture",
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "right",
				offset = { bar_offset[1], bar_offset[2], 4 },
				size = { bar_style.cap_size[1], bar_style.cap_size[2] },
				color = colors.cap,
			},
		},
	}

	-- Debuff slots (1..MAX_DEBUFF_SLOTS_ALLOC) in a centered grid (max 8 per row)
	local icon_z, text_z = Layout.ICON_Z, Layout.TEXT_Z

	for i = 1, MAX_DEBUFF_SLOTS_ALLOC do
		local icon_id = STATUS_ICON_IDS[i]
		local stacks_id = STATUS_TEXT_IDS[i]
		local x, y = OVERHEAD_GRID.x[i], OVERHEAD_GRID.y[i]

		passes[#passes + 1] = {
			pass_type = "texture",
			style_id = icon_id,
			value_id = icon_id,
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "center",
				offset = { x, y, icon_z },
				size = { ICON_SIZE, ICON_SIZE },
				color = ICON_DEFAULT_COLORS[i] or COLOR_WHITE,
			},
			visibility_function = function(content, style)
				return content[icon_id] ~= nil
			end,
		}

		passes[#passes + 1] = {
			pass_type = "text",
			style_id = stacks_id,
			value_id = stacks_id,
			value = "",
			style = {
				vertical_alignment = "center",
				horizontal_alignment = "center",
				text_vertical_alignment = "bottom",
				text_horizontal_alignment = "right",
				offset = { x, y, text_z },
				size = { ICON_SIZE, ICON_SIZE },

				font_type = header_font_settings.font_type,
				font_size = DEFAULT_DOT_TEXT_FONT_SIZE,
				text_color = {
					DEFAULT_STATUS_TEXT_COLOR[1],
					DEFAULT_STATUS_TEXT_COLOR[2],
					DEFAULT_STATUS_TEXT_COLOR[3],
					DEFAULT_STATUS_TEXT_COLOR[4],
				},
			},
			-- An unused slot holds an empty text, which would still go through the text renderer.
			visibility_function = function(content, style)
				return content[stacks_id] ~= ""
			end,
		}
	end

	return UIWidget.create_definition(passes, scenegraph_id)
end

-- ---------------------------------------------------------------------------
-- Marker lifecycle
-- ---------------------------------------------------------------------------

template.on_enter = function(widget, marker, template)
	local content = widget.content
	local existing_health_extension = HEALTH_ALIVE[marker.unit] and ScriptUnit_has_extension(marker.unit, "health_system")
	local damage_before_marker = existing_health_extension and existing_health_extension:total_damage_taken() or 0

	content.spawn_progress_timer = 0
	content.damage_taken = damage_before_marker
	-- The DPS report counts only damage dealt while this marker existed.
	content.damage_taken_at_enter = damage_before_marker
	-- A marker created inside the health extension's own init sees no extension yet, so its
	-- first update takes over damage the unit got right after spawning (the Karnak twins come
	-- back already damaged) instead of showing it as one hit.
	content.seed_damage_on_update = not existing_health_extension or nil
	content.unit_max_health = existing_health_extension and existing_health_extension:max_health() or nil
	content.damage_numbers = {}
	content.has_active_debuff = false
	content.shield_health = nil
	content.post_kill_display_timer = nil
	content.dps_report_timer = nil
	content.post_kill_ui_visible = true

	local bar_settings = template.bar_settings
	marker.bar_logic = HudHealthBarLogic:new(bar_settings)

	local unit = marker.unit
	local unit_data_extension = ScriptUnit_extension(unit, "unit_data_system")
	local breed = unit_data_extension:breed()

	content.header_text = breed.name
	content.breed = breed
	content.enemy_name_text = _localized_breed_name(breed)
	content.weakspots = breed.hit_zone_weakspot_types

	-- The marker's status state (marker.healthbars_status) is made by its first update that has an
	-- indicator to look for, so a marker without any never holds one. Its slots start empty: the
	-- game gives a texture pass without a value its placeholder material (ui_widget.lua:203-224,
	-- default_pass_values.lua), which would draw while no state writes them.
	Layout_clear_overhead(content, nil)
	marker._had_active_debuff = false
end

-- ---------------------------------------------------------------------------
-- Stagger
-- ---------------------------------------------------------------------------

-- Stagger is not a buff. _stagger_status is the status engine's Stagger provider: whether the unit
-- is staggered, and in the "time" display mode the seconds left when the host's end time is known.

local ESTIMATED_STAGGER_CAPTURE_DELAY = 0.05
local ESTIMATED_STAGGER_MAX_DURATION = 5

local function _clear_estimated_stagger(unit)
	local start_times = mod._estimated_stagger_start_times

	if start_times then
		start_times[unit] = nil
	end

	local states = mod._estimated_stagger_states

	if states then
		states[unit] = nil
	end
end

local function _estimated_stagger_status(unit, t)
	if mod._animation_events_available ~= true then
		return false
	end

	local start_times = mod._estimated_stagger_start_times
	local started_at = start_times and start_times[unit]

	if not started_at then
		return false
	end

	if type(started_at) ~= "number" or not t then
		_clear_estimated_stagger(unit)

		return false
	end

	local elapsed = t - started_at

	if elapsed >= ESTIMATED_STAGGER_MAX_DURATION then
		_clear_estimated_stagger(unit)

		return false
	elseif elapsed < ESTIMATED_STAGGER_CAPTURE_DELAY then
		return true
	end

	if not Unit.has_animation_state_machine(unit) then
		_clear_estimated_stagger(unit)

		return false
	end

	local animation_states, num_layers = Unit.animation_get_state(unit)
	local current_state = num_layers and num_layers > 0 and animation_states[1]

	if current_state == nil then
		_clear_estimated_stagger(unit)

		return false
	end

	local estimated_states = mod._estimated_stagger_states
	local initial_state = estimated_states and estimated_states[unit]

	if initial_state == nil then
		estimated_states[unit] = current_state

		return true
	elseif initial_state ~= current_state then
		_clear_estimated_stagger(unit)

		return false
	end

	return true
end

local function _stagger_status(unit)
	if not unit or _setting("stagger") ~= true then
		return false
	end

	local stagger_end_times = mod._stagger_end_times
	local stagger_end_time = stagger_end_times and stagger_end_times[unit]
	local time_manager = Managers.time
	local t = time_manager and time_manager:time("gameplay")

	if stagger_end_time then
		if t and stagger_end_time > t then
			-- The seconds left only in the "time" display mode, as the text shows them only there.
			local mode = _setting("stagger_display") or "time"

			return true, mode == "time" and stagger_end_time - t or nil
		elseif t then
			stagger_end_times[unit] = nil
			_clear_estimated_stagger(unit)
		end
	end

	local blackboards = rawget(_G, "BLACKBOARDS")
	local blackboard = blackboards and blackboards[unit]
	local stagger_component = blackboard and blackboard.stagger
	local num_triggered_staggers = stagger_component and stagger_component.num_triggered_staggers

	if num_triggered_staggers and num_triggered_staggers > 0 then
		return true
	end

	-- Public clients do not receive authoritative stagger state. Animation Events
	-- provides the start; a base-layer state change or a short cap ends the estimate.
	return _estimated_stagger_status(unit, t)
end

-- ---------------------------------------------------------------------------
-- Status engine
-- ---------------------------------------------------------------------------

-- The indicators read the settings through the cache above; Stagger is not a buff and comes from
-- the source above; each source's value, stack cap and duration come from the game's buff
-- templates. A registry entry that fails validation is left out with one log line, and so is a
-- source whose buff template or stat the game no longer has.
Status.init({
	setting = _setting,
	mod = mod,
	buff_settings = BuffSettings,
	buff_templates = BuffTemplates,
	providers = { stagger = _stagger_status },
	log = function(message)
		mod:warning("%s", message)
	end,
})

-- ---------------------------------------------------------------------------
-- Vanilla boss health bar indicator support
-- ---------------------------------------------------------------------------

local function _is_vanilla_boss_indicator_breed(breed)
	if not breed then
		return false
	end

	local tags = breed.tags

	if tags and (tags.monster or tags.captain or tags.cultist_captain or tags.ritualist) then
		return true
	end

	return breed.trigger_boss_health_bar_on_aggro == true or breed.trigger_boss_health_bar_on_damaged == true
end

-- The indicator widget is hidden and emptied by Layout.hide_boss, also from Healthbars.lua when the
-- mod is disabled; it takes a nil widget and one without content.
template.hide_vanilla_boss_indicator = Layout_hide_boss

-- Whether the boss bars show their indicators now: the setting, and neither Psykhanium flag. The
-- first gate of update_vanilla_boss_indicator, and Healthbars.lua makes an on-demand bar's indicator
-- widget only while it holds, so both follow one rule.
local function boss_indicators_shown()
	if mod._inactive_outside_psykhanium or mod._psykhanium_vanilla_only then
		return false
	end

	return _setting("show_vanilla_boss_bar_indicators") == true
end

template.boss_indicators_shown = boss_indicators_shown

-- The status engine's flags of what is enabled (Status.ANY: [1] a debuff kind, [2] a DoT kind, [3]
-- either), resolved first if the settings or the Psykhanium's full-debug flag changed since: the
-- same check update_vanilla_boss_indicator makes before its poll. Healthbars.lua's update hook calls
-- it once per frame, after boss_indicators_shown, so it decides a top bar's layout and the boss HUD's
-- move from current flags, also in the first frame of a session or after a settings change.
local function refresh_boss_status()
	local full_debug_display = mod._psykhanium_full_debug_display == true

	if status_revision ~= settings_revision or status_debug ~= full_debug_display then
		Status_refresh(settings_revision, full_debug_display)
		status_revision, status_debug = settings_revision, full_debug_display
	end

	return STATUS_ANY
end

template.refresh_boss_status = refresh_boss_status

-- The fallback's name rule (top bars Healthbars cannot put into the layout with the name under the
-- bar, Healthbars.lua): the two functions below run only there.
--
-- The boss name's box: its text pass has no size, so the box is its node, the 640-wide health_bar
-- (hud_element_boss_health_settings.lua:12-15; hud_element_boss_health_definitions.lua:13-17,
-- 211-217). A name at least as wide wraps into two lines, which the row above the name would meet.
local BOSS_NAME_BOX_WIDTH = 640
local boss_name_warned = false

-- Measures a boss name and caches it on vanilla's target table, keyed by the text and the font size:
-- healthbars_name_text, healthbars_name_size, healthbars_name_width (-1: no usable measurement).
-- In a 1920 x 1080 box (styled_text_size makes one for vertically centred text,
-- ui_renderer.lua:1161-1166), so a name up to 1920 wide is measured as one line; the draw wraps at
-- the node's 640, which boss_name_left checks. With the style's own font, size and text options;
-- unscaled, so in the widget frame's units at every HUD scale (the text pass scales font and
-- position alike, ui_passes.lua:779-791). Once per name text and font size: about five engine
-- calls, a text layout and one table (ui_renderer.lua:1152-1179).
local function measure_boss_name(target, text, name_style, ui_renderer)
	local font_size = name_style.font_size

	-- Recorded first, so a measurement that throws is not tried again for this text and size.
	target.healthbars_name_text, target.healthbars_name_size, target.healthbars_name_width = text, font_size, -1

	-- Read at call time: a stand-in renderer without it keeps the two rows.
	local styled_text_size = UIRenderer.styled_text_size

	if type(text) ~= "string" or type(styled_text_size) ~= "function" then
		return -1
	end

	local ok, width = pcall(styled_text_size, ui_renderer, text, name_style)

	if not ok then
		if not boss_name_warned then
			boss_name_warned = true
			mod:warning("Boss name not measured; the boss bar indicators keep their two rows: %s", tostring(width))
		end

		return -1
	end

	-- NaN fails the second test too.
	if type(width) ~= "number" or not (width >= 0) then
		return -1
	end

	target.healthbars_name_width = width

	return width
end

-- A top bar's row key for Layout.apply_boss: the boss name's left edge in the indicator widget's
-- frame, or false (the two rows stay) without a usable name: none, on another node, not at
-- BOSS_NAME_Y, unmeasured (no renderer yet), not measurable, or wrapped. The text is
-- target.localized_display_name, the name vanilla draws for this target while its health is alive
-- (hud_element_boss_health.lua:174, 277-280); while the boss is dying the group may still show an
-- older name, and the rule keeps using this boss's own. Allocates nothing once the name is cached.
local function boss_name_left(widget, target, health, ui_renderer)
	local name_style = health.style
	name_style = name_style and name_style.text
	local text = target.localized_display_name

	if not name_style or text == nil or health.scenegraph_id ~= widget.scenegraph_id then
		return false
	end

	local name_offset, bar_offset, offset = name_style.offset, health.offset, widget.offset

	-- Where the name is relative to this widget. The two widgets' offsets are subtracted first, so a
	-- group that another mod moved as a whole gives the same exact value.
	if not name_offset or not bar_offset or not offset or
		(bar_offset[2] - offset[2]) + name_offset[2] ~= BOSS_NAME_Y then
		return false
	end

	local width

	if target.healthbars_name_text == text and target.healthbars_name_size == name_style.font_size then
		width = target.healthbars_name_width
	elseif ui_renderer then
		width = measure_boss_name(target, text, name_style, ui_renderer)
	else
		return false
	end

	if not (width >= 0 and width < BOSS_NAME_BOX_WIDTH) then
		return false
	end

	-- The name is centred in its box (no size, centred text alignment), so on the node's centre plus
	-- its offsets.
	local left = (bar_offset[1] - offset[1]) + name_offset[1] - width * 0.5

	-- A NaN key never equals itself, so the widget would be written in every frame.
	return left == left and left
end

-- A boss bar's indicators: the target's status state (target.healthbars_vanilla_boss_indicator_state)
-- polled every 0.1 s, from the first update on, and written into the bar's widget when the widget
-- does not hold the state's last write with the current settings and row key (Layout.apply_boss,
-- which also shows or hides the widget). Called every frame for every bar the boss element updates.
-- top_key: a top bar's row key when Healthbars.lua put it into the layout with the name and marks
-- under the bar (false, or Layout.ROW_LIFT over a captain's Toughness bar); nil otherwise, and then
-- the rules below decide: bars 3-6's, another mod's lower line, or the fallback's name rule.
-- health: the bar's health widget (the group's), whose name the fallback's rows keep clear of;
-- ui_renderer: the boss element's update renderer, which measures the name once in the fallback.
template.update_vanilla_boss_indicator = function(widget, target, dt, ui_renderer, health, top_key)
	if not widget or not target or not boss_indicators_shown() then
		Layout_hide_boss(widget)

		return
	end

	local unit = target.unit
	local breed = target.breed

	if not unit or not ALIVE[unit] or not _is_vanilla_boss_indicator_breed(breed) then
		Layout_hide_boss(widget)

		return
	end

	local buff_extension = ScriptUnit_has_extension(unit, "buff_system")

	if not buff_extension then
		Layout_hide_boss(widget)

		return
	end

	local full_debug_display = mod._psykhanium_full_debug_display == true

	if status_revision ~= settings_revision or status_debug ~= full_debug_display then
		Status_refresh(settings_revision, full_debug_display)
		status_revision, status_debug = settings_revision, full_debug_display
	end

	-- A state made by an older load of this file (a hot reload), or by a version before the status
	-- engine, is replaced.
	local state = target.healthbars_vanilla_boss_indicator_state

	if state == nil or state.version ~= STATUS_VERSION then
		state = Status_new_state(breed, STATUS_POLL_INTERVAL)
		target.healthbars_vanilla_boss_indicator_state = state
	end

	local timer = state.timer + dt

	if timer < STATUS_POLL_INTERVAL then
		state.timer = timer
	else
		state.timer = Status_wrap_timer(timer)
		state.polls = state.polls + 1

		-- Vanilla boss indicators ignore the per-enemy Healthbars feature settings; only
		-- `show_vanilla_boss_bar_indicators` and the individual DoT/debuff toggles gate what appears
		-- here. With every indicator off, a state that still shows some is polled once more to
		-- clear them.
		if STATUS_ANY[3] or state.n > 0 then
			Status_poll(state, buff_extension, unit, 3)
		end
	end

	local row

	if top_key ~= nil then
		-- A top bar with its name and marks under the bar (Healthbars.lua decided it, and moves them):
		-- the two rows directly above the bar at full size, lifted over a captain's Toughness bar.
		row = top_key
	elseif widget.content.healthbars_dynamic == true then
		-- Bars 3-6, Healthbars' own widgets on vanilla's on-demand groups (Healthbars.lua): the two rows
		-- of 26.10.24 above the bar, 8 to a row filling its 228 at full size, the row nearest the bar
		-- 2 units clear of a toughness bar's background. Bars under a top bar keep them below that bar's
		-- name and grudge marks, as Healthbars.lua moves those bars down. One row, the row nearest the
		-- bar, only on another node than the centre anchor, whose bars (a patch's left or right anchor)
		-- stack 70 apart (:466-467), too close for two rows.
		row = widget.scenegraph_id ~= "extra_anchor_center"
	else
		-- A non-zero widget Y offset means another mod moved this bar into a lower row, where
		-- only the indicator row nearest the bar fits without covering the bar above it.
		local widget_offset = widget.offset

		row = widget_offset ~= nil and widget_offset[2] ~= 0

		-- The fallback for a top bar (two rows): the boss name's left edge is the row key, and
		-- Layout.apply_boss keeps the two rows while they end left of the name, else moves the
		-- indicators into one row above it.
		if not row and health then
			row = boss_name_left(widget, target, health, ui_renderer)
		end
	end

	-- The settings key: the status engine's resolution count, read after the refresh above and the
	-- poll, so it has moved on every resolution so far (a new revision, the Psykhanium's full-debug
	-- flag flipped without one, the field check's from inside a poll) and the widget is written again
	-- with the current settings.
	Layout_apply_boss(widget, state, row, STATUS_COUNTERS.resolves)
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------
template.update_function = function(parent, ui_renderer, widget, marker, template, dt, t)
	local content = widget.content
	local style = widget.style
	local unit = marker.unit
	local breed_features = mod._healthbar_breed_features
	local breed = content.breed
	local features = breed_features and breed and breed_features[breed.name]

	if mod._inactive_outside_psykhanium or mod._psykhanium_vanilla_only or
		not features or features.enabled ~= true then
		local custom_marker_units = mod._custom_marker_units
		if custom_marker_units then
			custom_marker_units[unit] = nil
		end

		marker.remove = true

		return
	end

	local full_debug_display = mod._psykhanium_full_debug_display == true
	local post_kill_ui_visible = content.post_kill_ui_visible ~= false
	local show_healthbar = post_kill_ui_visible and (full_debug_display or features.show_healthbar == true)
	local show_dots = post_kill_ui_visible and (full_debug_display or features.show_dots == true)
	local show_debuffs = post_kill_ui_visible and (full_debug_display or features.show_debuffs == true)
	local global_damage_numbers_enabled = _feature_enabled("show_damage_numbers")
	local show_damage_numbers = post_kill_ui_visible and (full_debug_display or
		global_damage_numbers_enabled and features.show_damage_numbers == true)
	local show_dps = full_debug_display or features.show_dps == true and _feature_enabled("show_dps")
	local show_info_label = post_kill_ui_visible and (full_debug_display or features.show_info_label == true and
		_feature_enabled("show_armour_type"))
	local info_label_content = full_debug_display and LABEL_DISPLAY_MODE_ARMOUR_TYPE or features.info_label_content

	if not show_damage_numbers and content.healthbars_show_damage_numbers ~= false then
		table_clear(content.damage_numbers)
	end

	content.healthbars_show_damage_numbers = show_damage_numbers
	content.healthbars_show_dps = show_dps
	content.healthbars_show_info_label = show_info_label
	content.healthbars_info_label_content = info_label_content

	local use_armour_slot_offset = show_info_label
	local needs_last_hit_zone = show_damage_numbers or _damage_label_uses_hit_zone(content)
	local needs_hit_reaction_data = show_damage_numbers

	local health_extension = ScriptUnit_has_extension(unit, "health_system")
	local is_dead = not health_extension or not health_extension:is_alive()
	local max_health = _unit_max_health(content, health_extension, is_dead)
	-- One health read per frame. On a client every health getter reads game-session fields, two
	-- for the percentage and two for the capped total
	-- (scripts/extension_systems/health/husk_health_extension.lua:6-11, 47-55, 75-79). With the
	-- unit's own max health kept, damage_taken() gives both, computed as those getters do.
	local damage_taken = is_dead and max_health or math_min(max_health, health_extension:damage_taken())
	local health_percent = is_dead and 0 or max_health > 0 and math_max(0, 1 - damage_taken / max_health) or 0
	local shield_health, _, shield_fraction = get_minion_shield_health(unit)

	if content.seed_damage_on_update then
		content.seed_damage_on_update = nil

		if not is_dead then
			content.damage_taken = damage_taken
			content.damage_taken_at_enter = damage_taken
		end
	end

	if shield_health ~= nil then
		local old_shield_health = content.shield_health

		if old_shield_health ~= nil and shield_health ~= old_shield_health then
			content.visibility_delay = template.damage_number_settings.visibility_delay
		end

		content.shield_health = shield_health
	end

	-- ----------------------------
	-- DoTs and debuffs (HealthbarsStatus.lua, HealthbarsLayout.lua)
	-- ----------------------------
	if status_revision ~= settings_revision or status_debug ~= full_debug_display then
		Status_refresh(settings_revision, full_debug_display)
		status_revision, status_debug = settings_revision, full_debug_display
	end

	-- The categories shown on this enemy: 2 for the DoTs plus 1 for the debuffs.
	local combo = (show_dots and 2 or 0) + (show_debuffs and 1 or 0)
	local status = marker.healthbars_status

	if status == nil and STATUS_ANY[combo] then
		status = Status_new_state(breed, Status_next_phase())
		marker.healthbars_status = status
	end

	if status ~= nil then
		-- The poll timer runs while an indicator shows, one is enabled in the shown categories, or
		-- the last signature still holds indicators to report as gone (Status.ANY). A due tick polls
		-- the buffs, or clears the indicators when neither category is shown; without a buff
		-- extension the last result stays.
		if status.n > 0 or combo > 0 and (STATUS_ANY[combo] or status.sig_n > 0) then
			local timer = status.timer + dt

			if timer < STATUS_POLL_INTERVAL then
				status.timer = timer
			else
				status.timer = Status_wrap_timer(timer)
				status.polls = status.polls + 1

				-- An indicator came, went or changed its value: open the visibility window, as
				-- damage does.
				if Status_step(status, combo > 0 and ScriptUnit_has_extension(unit, "buff_system") or nil, unit,
					combo) then
					content.visibility_delay = template.damage_number_settings.visibility_delay
				end
			end
		end

		-- The slots are written again only when what they show changed, the settings changed or the
		-- info label moved the rows.
		if status.dirty or status.applied_revision ~= settings_revision or
			status.applied_label_row ~= use_armour_slot_offset then
			Layout_apply_overhead(content, style, status, OVERHEAD_GRID, use_armour_slot_offset, settings_revision)
		end
	end

	-- ----------------------------
	-- Damage & hit info
	-- ----------------------------
	if health_extension and (needs_last_hit_zone or needs_hit_reaction_data) then
		local last_damaging_unit = health_extension:last_damaging_unit()
		local replicated_critical_hit = mod._last_hit_was_critical[unit]

		if needs_hit_reaction_data then
			content.hit_weakspot = false
			content.was_critical = false
		end

		if last_damaging_unit or replicated_critical_hit ~= nil then
			if needs_last_hit_zone then
				content.last_hit_zone_name = health_extension:last_hit_zone_name() or "center_mass"
			end

			if needs_hit_reaction_data then
				if last_damaging_unit then
					local weakspots = content.weakspots
					content.hit_weakspot = weakspots and weakspots[content.last_hit_zone_name] and true or false
					content.was_critical = health_extension:was_hit_by_critical_hit_this_render_frame()
				else
					content.hit_weakspot = mod._last_hit_weakspot[unit] == true
					content.was_critical = replicated_critical_hit
				end
			end
		end
	end

	-- ----------------------------
	-- Damage number bookkeeping
	-- ----------------------------
	local old_damage_taken = content.damage_taken
	local dns = template.damage_number_settings

	if damage_taken and damage_taken ~= old_damage_taken then
		content.visibility_delay = dns.visibility_delay
		content.damage_taken = damage_taken

		if old_damage_taken < damage_taken and show_damage_numbers then
			local damage_numbers = content.damage_numbers
			local damage_diff = math_ceil(damage_taken - old_damage_taken)
			local latest = damage_numbers[#damage_numbers]
			local was_critical = content.was_critical

			local should_add = true
			if latest and (t - latest.start_time) < dns.add_numbers_together_timer then
				should_add = false
			end

			if content.add_on_next_number or was_critical or should_add then
				local dn = {
					expand_time = 0,
					time = 0,
					start_time = t,
					duration = dns.duration,
					value = damage_diff,
					expand_duration = dns.expand_duration,
				}

				dn.hit_weakspot = content.hit_weakspot
				dn.was_critical = was_critical

				damage_numbers[#damage_numbers + 1] = dn

				if content.add_on_next_number then
					content.add_on_next_number = nil
				end
				if was_critical then
					content.add_on_next_number = true
				end
			else
				latest.value = math_clamp(latest.value + damage_diff, 0, max_health)
				latest.time = 0
				latest.y_position = nil
				latest.start_time = t

				latest.hit_weakspot = content.hit_weakspot
				latest.was_critical = was_critical
			end
		end

		if not content.damage_has_started then
			content.damage_has_started = true
			-- The DPS report spans the first damage to death. It is measured in main time,
			-- which also runs while the HUD hides the world markers (tactical overlay, menus,
			-- cutscenes, spectating) and this update isn't called.
			content.damage_started_t = t - dt
		end

		content.last_damage_taken_time = t
		mod._last_hit_time[unit] = nil
		mod._last_hit_weakspot[unit] = nil
		mod._last_hit_was_critical[unit] = nil
	end


	-- ----------------------------
	-- Health bar animation/layout
	-- ----------------------------
	content.t = t

	local bar_logic = marker.bar_logic
	bar_logic:update(dt, t, health_percent)

	local health_fraction, health_ghost_fraction, health_max_fraction = bar_logic:animated_health_fractions()

	if health_fraction and health_ghost_fraction then
		local bar_settings = template.bar_settings
		local spacing = bar_settings.bar_spacing
		local bar_width = template.size[1]
		local default_width_offset = -bar_width * 0.5

		local health_width = bar_width * health_fraction
		style.bar.size[1] = health_width

		local ghost_bar_width = math_max(bar_width * health_ghost_fraction - health_width, 0)
		style.ghost_bar.offset[1] = default_width_offset + health_width
		style.ghost_bar.size[1] = ghost_bar_width

		local background_width = math_max(bar_width - ghost_bar_width - health_width, 0)
		background_width = math_max(background_width - spacing, 0)
		style.background.offset[1] = default_width_offset + bar_width - background_width
		style.background.size[1] = background_width

		local health_max_width = bar_width - math_max(bar_width * health_max_fraction, 0)
		health_max_width = math_max(health_max_width - spacing, 0)
		style.health_max.offset[1] = default_width_offset + bar_width - health_max_width * 0.5
		style.health_max.size[1] = health_max_width

		style.bar_end.offset[1] = -(bar_width - bar_width * health_fraction) + 6 + math_abs(default_width_offset)

		marker.health_fraction = health_fraction
	end

	local show_bar = show_healthbar and _feature_enabled("show_bar")
	local show_shield_bar = show_bar and shield_fraction ~= nil and shield_fraction > 0 or false

	if show_shield_bar then
		style.shield_bar.size[1] = template.size[1] * math_clamp(shield_fraction, 0, 1)
	end

	style.bar.visible = show_bar
	style.ghost_bar.visible = show_bar
	style.health_max.visible = show_bar
	style.bar_end.visible = show_bar
	style.background.visible = show_bar
	style.shield_bar.visible = show_shield_bar

	-- ----------------------------
	-- LOS fade + removal timing
	-- ----------------------------
	local line_of_sight_progress = content.line_of_sight_progress or 0

	if marker.raycast_initialized then
		local raycast_result = marker.raycast_result
		local speed = 10

		if raycast_result then
			line_of_sight_progress = math_max(line_of_sight_progress - dt * speed, 0)
		else
			line_of_sight_progress = math_min(line_of_sight_progress + dt * speed, 1)
		end
	end

	if not HEALTH_ALIVE[unit] then
		if not content.remove_timer then
			content.dead = true

			if content.damage_has_started then
				content.damage_has_started_timer = t - (content.damage_started_t or t)

				local post_kill_display_duration = _post_kill_display_duration()
				local dps_report_duration = show_dps and _dps_report_duration() or 0
				local remove_duration = math_max(post_kill_display_duration, dps_report_duration)

				content.post_kill_display_timer = post_kill_display_duration
				content.dps_report_timer = dps_report_duration
				content.remove_timer = remove_duration
				content.visibility_delay = math_max(content.visibility_delay or 0, remove_duration)

				if post_kill_display_duration <= 0 and dps_report_duration > 0 then
					_hide_post_kill_ui(content, style, marker)
				end
			else
				content.remove_timer = template.remove_on_death_duration
			end
		else
			local post_kill_display_timer = content.post_kill_display_timer

			if post_kill_display_timer ~= nil then
				post_kill_display_timer = math_max(post_kill_display_timer - dt, 0)
				content.post_kill_display_timer = post_kill_display_timer

				local dps_report_timer = content.dps_report_timer
				if show_dps and dps_report_timer > 0 then
					dps_report_timer = math_max(dps_report_timer - dt, 0)
				else
					dps_report_timer = 0
				end

				content.dps_report_timer = dps_report_timer
				content.remove_timer = math_max(post_kill_display_timer, dps_report_timer)

				if post_kill_display_timer <= 0 and dps_report_timer > 0 and
					content.post_kill_ui_visible ~= false then
					_hide_post_kill_ui(content, style, marker)
				end
			else
				content.remove_timer = content.remove_timer - dt
			end

			if content.remove_timer <= 0 and (not marker.health_fraction or marker.health_fraction == 0) then
				marker.remove = true
			end
		end
	end

	-- ----------------------------
	-- Visibility / Fade rules
	-- Show while: (damage visibility window) OR (active debuff)
	-- Also show when debuff is applied/changed (handled via content.visibility_delay above)
	-- ----------------------------
	local alpha_multiplier = line_of_sight_progress
	content.line_of_sight_progress = line_of_sight_progress

	local has_active_debuff = status ~= nil and status.n > 0
	content.has_active_debuff = has_active_debuff
	local dps_report_visible = (content.dps_report_timer or 0) > 0
	local post_kill_display_active = (content.post_kill_display_timer or 0) > 0

	if post_kill_display_active or dps_report_visible then
		-- The widget-wide alpha must remain visible while either post-kill timer is active.
		content.fade_delay = nil
		marker._had_active_debuff = has_active_debuff
	elseif has_active_debuff then
		-- Hard-visible as long as any debuff is active
		content.fade_delay = nil
		-- keep visibility_delay untouched (damage numbers may use it), but it doesn't matter for alpha now
		marker._had_active_debuff = true
	else
		-- If we *just* lost the last debuff, start fade-out
		if marker._had_active_debuff then
			content.fade_delay = template.damage_number_settings.fade_delay
			marker._had_active_debuff = false
		end

		local dns = template.damage_number_settings

		local visibility_delay = content.visibility_delay
		if visibility_delay then
			visibility_delay = visibility_delay - dt
			content.visibility_delay = (visibility_delay >= 0) and visibility_delay or nil
			if not content.visibility_delay then
				content.fade_delay = dns.fade_delay
			end
		end

		local fade_delay = content.fade_delay
		if fade_delay then
			fade_delay = fade_delay - dt
			content.fade_delay = (fade_delay >= 0) and fade_delay or nil
			local progress = math_clamp(fade_delay / dns.fade_delay, 0, 1)
			alpha_multiplier = alpha_multiplier * progress
		elseif not visibility_delay then
			alpha_multiplier = 0
		end
	end

	widget.alpha_multiplier = alpha_multiplier

	-- A fully transparent widget shows nothing, so its passes are skipped. The marker itself
	-- stays in the draw list, which keeps the draw layer of every other marker as it was. The
	-- damage number and DPS timers advance in the logic pass of a drawn marker, so they are
	-- advanced here instead.
	local transparent = alpha_multiplier <= 0

	widget.visible = not transparent

	if transparent and marker.draw then
		_draw_damage_numbers(template, ui_renderer, ADVANCE_ONLY_STYLE, content, ADVANCE_ONLY_POSITION, dt)
	end
end

return template
