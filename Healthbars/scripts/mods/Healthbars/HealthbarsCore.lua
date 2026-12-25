local mod = get_mod("Healthbars")

local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIFonts = require("scripts/managers/ui/ui_fonts")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local BuffSettings = require("scripts/settings/buff/buff_settings")
-- Loaded by the game's boot before any mod (state_game's require tree, through the talent layout
-- parser), so this returns the table the game uses.
local BuffTemplates = require("scripts/settings/buff/buff_templates")
-- The DoT and debuff indicators: which an enemy has and what each shows (the status engine, set up
-- below the Stagger source), and the slots' ids, positions, packing and writers (set up in the
-- layout section below). This file loads each once; Path R and Healthbars.lua get the same
-- instances from template.get_status.
local Status = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsStatus")
local Layout = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsLayout")
-- The hits that renew an effect, which a client's Time (s) counts from: the engine takes the sources,
-- Path R notes the hits.
local Renewals = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRenewals")

local table_clear = table.clear
local rawget = rawget
local type = type
local Color = Color
local Managers = Managers
local ScriptUnit_has_extension = ScriptUnit.has_extension
local Status_refresh = Status.refresh
local Status_new_state = Status.new_state
local Status_wrap_timer = Status.wrap_timer
local Status_poll = Status.poll
local Layout_apply_boss = Layout.apply_boss
local Layout_hide_boss = Layout.hide_boss
-- Filled in place by Status.refresh; they exist before Status.init.
local STATUS_ANY = Status.ANY
local STATUS_POLL_INTERVAL = Status.POLL_INTERVAL
local STATUS_VERSION = Status.VERSION
-- The engine's counters; the boss bars' settings key is its resolution count (resolves).
local STATUS_COUNTERS = Status.counters
-- The boss bars' states by unit, for the hits on them; emptied in place (Renewals.reset).
local BOSS_STATES = Renewals.BOSS_STATES

local template = {}

-- Settings are read many times per frame. They are cached here and the cache is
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

	-- The status engine resolves the settings again, and Path R rewrites its indicator slots, when
	-- this changes.
	settings_revision = settings_revision + 1
end

-- The key the status engine last resolved the settings with (Status.refresh): the settings revision
-- and the Psykhanium's full-debug flag, which changes without a revision. Every caller of the
-- engine passes this same key, so it resolves once per change.
local status_revision, status_debug = -1, nil

-- Resolves the settings of the indicators: the status engine's, and Outlined numbers, which the drawing
-- reads (Layout.OUTLINE).
local function resolve_settings(full_debug_display)
	Status_refresh(settings_revision, full_debug_display)
	Layout.OUTLINE = Layout.OUTLINES[_setting("outlined_numbers")] or 0
	status_revision, status_debug = settings_revision, full_debug_display
end

-- The soft shadow's texture (Layout.SOFT_MATERIAL) while it is loaded, else false. Asked each time, so that no
-- HUD without the texture ever draws it, whoever holds its package.
template.soft_shadow_material = function()
	return Application.can_get_resource("material", Layout.SOFT_MATERIAL) and Layout.SOFT_MATERIAL or false
end

-- The status engine, the slot layout and the renewing hits this file loaded, and the settings
-- revision, for Path R and Healthbars.lua. Handed out by functions, as get_bar_style is (see
-- there): table.clone, which the world-marker element used on the template, copies a function by
-- reference, not the engine.
template.get_status = function()
	return Status, Layout, Renewals
end

template.get_settings_revision = function()
	return settings_revision
end

-- The bar's look, in UI units before the HUD scale, with ARGB colours. Path R draws the bars with
-- it (HealthbarsDraw.lua), and the world-marker widget was built from it, so both look alike
-- (create_widget_defintion, tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua).
--
-- It is handed out by template.get_bar_style rather than kept on the template: the world-marker
-- element copied the template for every marker with table.clone, which copies every nested table
-- and only the reference of a function (hud_element_world_markers.lua:76-78, 118-119; table.lua:
-- 37-52), so a table here would have cost each spawn nine tables. The marker widget cloned its
-- style, so the colours were never written through it (ui_widget.lua:31-33).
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
template.unit_node = "j_head"
template.position_offset = { 0, 0, 0.4 }
template.max_distance = 25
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
local LABEL_DISPLAY_MODE_ENEMY_NAME = "enemy_name"

-- The look of the damage numbers, the DPS report and the info label: the logic pass's style, in UI
-- units before the HUD scale. Path R draws the texts with it (HealthbarsDraw.lua), and the marker
-- widget's logic pass was built from it (create_widget_defintion, in the frozen copy named above).
-- Handed out by functions, as get_bar_style is (see there), so no clone copies them.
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

template.fade_settings = {
	fade_to = 1,
	fade_from = 0.1,
	default_fade = 0.1,
	distance_max = template.max_distance,
	distance_min = template.max_distance * 0.5,
	easing_function = math.ease_out_quad,
}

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
	-- The info label takes the row above the bar, so the indicators sit this much higher.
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

local BOSS_STATUS_ICON_IDS, BOSS_STATUS_TEXT_IDS = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
local BOSS_NAME_Y = Layout.BOSS_NAME_Y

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
-- crit_color), for Path R (HealthbarsDraw.lua).
template.named_color = _named_color

-- ---------------------------------------------------------------------------
-- Boss bar indicator widget definition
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

-- The dark edge of a boss bar's icon (Layout.BOSS_EDGE_ID, which Layout.apply_boss puts under it): four
-- copies of the icon in the style's black, as HealthbarsDraw.lua's icon_edge draws them above an enemy. It
-- follows the icon's own style, which another mod may move or hide after the write (UIWidget gives every
-- style its widget's styles as `parent` before it draws the pass).
-- script_draw_bitmap adds the start layer to the position it gets, so each copy needs its own.
local function draw_boss_edge(pass, ui_renderer, style, content, position, size)
	local styles = style.parent
	local icon_style = styles and styles[BOSS_STATUS_ICON_IDS[content.healthbars_edge_slot]]

	if not icon_style or icon_style.visible == false then
		return
	end

	local scale = ui_renderer.scale
	local icon, color = content.healthbars_edge_icon, style.color
	local gui_size = Gui.scale_vector3(size, scale)
	local x, y, z = Vector3.to_elements(position)
	local offset, own = icon_style.offset, style.offset
	local d = math.max(gui_size[1] * Layout.EDGE_SHARE, 0.75)

	x, y = (x + (offset[1] - own[1])) * scale, (y + (offset[2] - own[2])) * scale

	UIRenderer.script_draw_bitmap(ui_renderer, icon, Vector3(x - d, y - d, z), gui_size, color)
	UIRenderer.script_draw_bitmap(ui_renderer, icon, Vector3(x + d, y - d, z), gui_size, color)
	UIRenderer.script_draw_bitmap(ui_renderer, icon, Vector3(x - d, y + d, z), gui_size, color)
	UIRenderer.script_draw_bitmap(ui_renderer, icon, Vector3(x + d, y + d, z), gui_size, color)
end

local BLACK = { 255, 0, 0, 0 }
local BOSS_EDGE_OPTIONS = Script.new_map(16)

-- The soft shadows or dark edges behind the numbers of a boss bar's indicators (the setting Outlined
-- numbers, Layout.OUTLINE), as HealthbarsDraw.lua's soft_shadow and number_edge draw them above an enemy: one
-- pass for all slots, in the middle of the widget's node, that reads the numbers' own styles, and leaves out a
-- number another mod hid with its style's `visible`.
local function draw_boss_outline(pass, ui_renderer, style, content, position, size)
	local styles, outline = style.parent, content.healthbars_outline
	local soft = outline == 1 and template.soft_shadow_material()

	if not styles or outline == 1 and not soft then
		return
	end

	local scale = ui_renderer.scale
	local x, y, z = Vector3.to_elements(position)

	x, y = x + size[1] * 0.5, y + size[2] * 0.5

	for i = 1, MAX_DEBUFF_SLOTS_ALLOC do
		local text_id = BOSS_STATUS_TEXT_IDS[i]
		local text = content[text_id]
		local text_style = text and text ~= "" and styles[text_id]

		if text_style and text_style.visible ~= false then
			local offset, box, font_size = text_style.offset, text_style.size, text_style.font_size
			local w, h = box[1], box[2]
			local left, top = x + offset[1] - w * 0.5, y + offset[2] - h * 0.5

			if soft then
				-- Layout.SOFT_PAD is for a slot at full size; a shrunk row's shrinks with its boxes.
				local pad = Layout.SOFT_PAD * h / ICON_SIZE
				local text_w = Layout.SOFT_CHAR * font_size * #text
				local box_w = Layout.SOFT_SIZE * (text_w + pad)
				local box_h = Layout.SOFT_SIZE * (Layout.SOFT_HEIGHT * font_size + pad)
				local centre_x, centre_y

				if text_style.text_horizontal_alignment == "center" then
					centre_x, centre_y = left + w * 0.5, top + h * 0.5
				else
					centre_x, centre_y = left + w - text_w * 0.5, top + h - Layout.SOFT_RISE * font_size
				end

				UIRenderer.script_draw_bitmap(ui_renderer, soft, Vector3((centre_x - box_w * 0.5) * scale,
					(centre_y - box_h * 0.5) * scale, z), Vector3(box_w * scale, box_h * scale, 0), style.color)
			else
				local options = BOSS_EDGE_OPTIONS
				local font, px_size = text_style.font_type, math.max(font_size * scale, 1)
				local gui_size = Vector3(w * scale, h * scale, 0)
				local px, py = left * scale, top * scale
				local d = math.max(Layout.EDGE_SHARE * h * scale, 0.75)

				for corner = 1, 4 do
					table_clear(options)
					UIFonts.get_font_options_by_style(text_style, options)
					UIRenderer.script_draw_text(ui_renderer, text, px_size, font,
						Vector3(px + (corner % 2 == 0 and d or -d), py + (corner > 2 and d or -d), z), gui_size, BLACK, options)
				end
			end
		end
	end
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

	passes[#passes + 1] = {
		pass_type = "logic",
		style_id = Layout.BOSS_EDGE_ID,
		value_id = "healthbars_draw_edge",
		value = draw_boss_edge,
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { grid.x[1], grid.y[1], icon_z - 1 },
			size = { ICON_SIZE, ICON_SIZE },
			color = { 0, 0, 0, 0 },
		},
		visibility_function = function(content, style)
			return content.healthbars_indicator_active == true and content.healthbars_edge_icon ~= nil
		end,
	}

	passes[#passes + 1] = {
		pass_type = "logic",
		style_id = Layout.BOSS_OUTLINE_ID,
		value_id = "healthbars_draw_outline",
		value = draw_boss_outline,
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 0, icon_z },
			size = { ICON_SIZE, ICON_SIZE },
			color = { Layout.SOFT_ALPHA, 0, 0, 0 },
		},
		visibility_function = function(content, style)
			return content.healthbars_indicator_active == true and (content.healthbars_outline or 0) ~= 0
		end,
	}

	-- Set on the definition's own content, which create_definition merged the overrides into
	-- (ui_widget.lua:106-110), so the caller's table stays as it was.
	local definition = UIWidget.create_definition(passes, scenegraph_id or "health_bar", content_overrides)

	definition.content.healthbars_row_width = bar_width

	return definition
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

-- The gameplay time, which the game's buffs keep their time in (the HUD gets the main time,
-- scripts/game_states/state_game.lua:383, 426-431), for the status engine's Time (s); nil without
-- the gameplay timer, which a client registers only once the server's clock reaches it
-- (scripts/game_states/game/gameplay_sub_states/gameplay_init_step_states/
-- gameplay_init_step_timer.lua:28-40;
-- scripts/managers/player/player_game_states/utilities/adaptive_clock_handler_client.lua:59-73).
-- TimeManager.time has no guard (scripts/foundation/managers/time/time_manager.lua:40-42, 82-84).
-- Read at most once per poll with a time that needs it, and once per frame with new attack
-- reports while a client counts from hits (Status.report_time), so straight from the timer: the time
-- manager keeps its timers by name in _timers, and Timer.time returns the timer's _t
-- (time_manager.lua:40-42, 82-84; timer.lua:37-39), the number TimeManager.time("gameplay") gives.
-- Without those fields (another time manager), the methods.
local function gameplay_time()
	local time_manager = Managers.time
	local timers = time_manager and time_manager._timers
	local timer = timers and timers.gameplay
	local t = timer and timer._t

	if t ~= nil then
		return t
	end

	if time_manager and time_manager:has_timer("gameplay") then
		return time_manager:time("gameplay")
	end

	return nil
end

-- ---------------------------------------------------------------------------
-- Status engine
-- ---------------------------------------------------------------------------

local function log_warning(message)
	mod:warning("%s", message)
end

Renewals.init({
	has_extension = ScriptUnit_has_extension,
	-- Loaded with BuffTemplates (buff_utils.lua:5), so nothing new loads.
	damage_profiles = function()
		return require("scripts/settings/damage/damage_profile_templates")
	end,
	-- Loaded with the weapons (weapon_tweak_templates.lua:3-20).
	blessing_data = function()
		return require("scripts/settings/equipment/weapon_traits/weapon_trait_templates"),
			require("scripts/backend/master_items"), BuffTemplates
	end,
	log = log_warning,
})

-- The indicators read the settings through the cache above; Stagger is not a buff and comes from
-- the source above; each source's value, stack cap and duration come from the game's buff
-- templates, and Time (s) reads the gameplay clock. A registry entry that fails validation is left
-- out with one log line, and so is a source whose buff template or stat the game no longer has.
Status.init({
	setting = _setting,
	mod = mod,
	buff_settings = BuffSettings,
	buff_templates = BuffTemplates,
	providers = { stagger = _stagger_status },
	time = gameplay_time,
	renewals = Renewals,
	log = log_warning,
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
		resolve_settings(full_debug_display)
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
-- t: the HUD's time, from which the icons of effects about to end pulse (Layout.pulse_boss); without it
-- (a direct call of the hook's handler) none does.
template.update_vanilla_boss_indicator = function(widget, target, dt, ui_renderer, health, top_key, t)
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
		resolve_settings(full_debug_display)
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
			-- At every poll, so a bar that outlives a reset of the records takes its hits again.
			BOSS_STATES[unit] = state
			Status_poll(state, buff_extension, unit, 3)

			if t and (Status.warn_within or state.warned) then
				Status.warn_step(state, t)
			end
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

	if t and state.warned then
		Layout.pulse_boss(widget, state, t, HEALTH_ALIVE[unit])
	end
end

return template
