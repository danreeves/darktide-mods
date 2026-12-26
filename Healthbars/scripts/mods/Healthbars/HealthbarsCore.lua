--- The core: the cached settings, the bars' look, the Stagger source and the boss bars' indicators.
-- The other files read it through the returned table; get_status gives them the status engine, the slot layout and the
-- hits that renew an effect.

local mod = get_mod("Healthbars")

local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIFonts = require("scripts/managers/ui/ui_fonts")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local BuffSettings = require("scripts/settings/buff/buff_settings")
--- The game's own table: its boot loads the file before any mod.
local BuffTemplates = require("scripts/settings/buff/buff_templates")
--- io_dofile makes a new instance at every call, so only this file loads these three (see get_status).
local Status = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsStatus")
local Layout = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsLayout")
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
--- Filled in place by Status.refresh, so these references stay current.
local STATUS_ANY = Status.ANY
local STATUS_POLL_INTERVAL = Status.POLL_INTERVAL
local STATUS_VERSION = Status.VERSION
--- Its `resolves`, the number of settings resolutions, is the boss bars' settings key.
local STATUS_COUNTERS = Status.counters
--- The boss bars' states by unit, for the hits on them. Renewals.reset empties the table in place.
local BOSS_STATES = Renewals.BOSS_STATES

local template = {}

--- Settings are read many times per frame, so they are cached until template.on_settings_changed.
local settings_cache = {}
local SETTING_UNSET = {}
local settings_revision = 0

--- Reads a setting through the cache.
-- string: setting_id
-- treturn: ?param value, nil if it was never set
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

--- Drops the cached settings, and raises the revision by which the status engine and the records see the change.
template.on_settings_changed = function()
	table_clear(settings_cache)

	settings_revision = settings_revision + 1
end

--- The key of the status engine's last resolution: the settings revision and the Psykhanium's full-debug flag.
-- The flag changes without a revision. Every caller passes this same key, so it resolves once per change.
local status_revision, status_debug = -1, nil

--- Resolves the indicators' settings: the status engine's, and Outlined numbers for the drawing.
-- bool: full_debug_display the Psykhanium's full-debug flag
local function resolve_settings(full_debug_display)
	Status_refresh(settings_revision, full_debug_display)
	Layout.OUTLINE = Layout.OUTLINES[_setting("outlined_numbers")] or 0
	status_revision, status_debug = settings_revision, full_debug_display
end

--- Returns the soft shadow's texture while it is loaded.
-- Ask at each use: someone else can hold the texture's package and let it go, and nothing may draw a missing texture.
-- treturn: ?string material path, or false
template.soft_shadow_material = function()
	return Application.can_get_resource("material", Layout.SOFT_MATERIAL) and Layout.SOFT_MATERIAL or false
end

--- Returns the instances this file loaded.
-- treturn: tab HealthbarsStatus.lua
-- treturn: tab HealthbarsLayout.lua
-- treturn: tab HealthbarsRenewals.lua
template.get_status = function()
	return Status, Layout, Renewals
end

--- Returns the settings revision, which every call of on_settings_changed raises.
-- treturn: int
template.get_settings_revision = function()
	return settings_revision
end

local BAR_WIDTH = 120
local BAR_HEIGHT = 6

--- The bar's look, in UI units before the HUD scale, with ARGB colours.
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

--- Returns the bar's look.
-- treturn: tab BAR_STYLE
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

--- The look of the damage numbers, the DPS report and the info label, in UI units before the HUD scale.
local TEXT_FONT_SETTINGS = UIFontSettings.nameplates
local TEXT_STYLE = {
	font_type = TEXT_FONT_SETTINGS.font_type,
	text_color = TEXT_FONT_SETTINGS.text_color,
	offset = { -size[1] * 0.5, -size[2], 2 },
	size = { 600, size[2] },
}

--- Returns the look of the texts above an enemy.
-- treturn: tab TEXT_STYLE
template.get_text_style = function()
	return TEXT_STYLE
end

--- Returns the info label's loc keys.
-- treturn: tab loc key by armour type
template.get_armor_type_loc_keys = function()
	return armor_type_string_lookup
end

--- The hit zone the info label assumes without one, and its mode that shows the enemy's name.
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

local MAX_DEBUFF_SLOTS_ALLOC = 16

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
	-- The info label takes the row above the bar, so the indicators sit this much higher with it.
	label_row_shift = 20,
	boss_base_y = -61,
	boss_z = 100,
	-- Vanilla's height of the top boss bars' name over the bar's centre (hud_element_boss_health_definitions.lua).
	boss_name_y = -48,
	-- Lifts a top bar's two rows over a captain's Toughness bar, 2 clear of that bar's background.
	boss_lift = -15.5,
	status = Status,
})

local BOSS_STATUS_ICON_IDS, BOSS_STATUS_TEXT_IDS = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
local BOSS_NAME_Y = Layout.BOSS_NAME_Y

local named_colors = {}

--- Returns one of the game's named colours, opaque. Cached, as Color.<name> makes a new table on every call.
-- string: name
-- treturn: tab ARGB colour
local function _named_color(name)
	local color = named_colors[name]

	if not color then
		color = Color[name](255, true)
		named_colors[name] = color
	end

	return color
end

template.named_color = _named_color

local ICON_DEFAULT_COLORS = {
	{ 255, 255, 0,   0 },
	{ 255, 255, 102, 0 },
	{ 255, 0,   255, 0 },
	{ 255, 120, 210, 255 },
	COLOR_WHITE,
}

--- Returns a colour with alpha 0, as the definitions stay injected while the mod is disabled and must show nothing.
-- tab: color ARGB colour
-- treturn: tab new ARGB colour
local function _transparent_color(color)
	return { 0, color[2], color[3], color[4] }
end

--- Logic pass: draws the dark edge of a boss bar's icon, four black copies of it that lie under the icon.
-- Follows the icon's own style, which another mod may move or hide after the write.
-- script_draw_bitmap adds the start layer to the position it is given, so each copy needs a new Vector3.
-- tab: pass
-- tab: ui_renderer
-- tab: style the edge's own; its `parent` holds all styles of the widget
-- tab: content of the widget
-- param: position Vector3 in UI units
-- param: size in UI units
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

--- Logic pass: draws the soft shadows or dark edges behind the numbers of a boss bar (Outlined numbers).
-- One pass for all slots. It reads the numbers' own styles and leaves out a number that another mod hid.
-- tab: pass
-- tab: ui_renderer
-- tab: style the outline's own; its `parent` holds all styles of the widget
-- tab: content of the widget
-- param: position Vector3 in UI units
-- param: size in UI units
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

--- Makes the definition of a boss bar's indicator widget.
-- number: bar_width also the most a row of indicators spans (Layout.apply_boss shrinks a longer row)
-- number: center_x the bar's centre on its node
-- ?string: scenegraph_id the bar's node, by default "health_bar", that of the static bars
-- ?tab: content_overrides merged into the widget's content
-- treturn: tab widget definition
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
			--- Shows the icon of a filled slot.
			-- tab: content of the widget
			-- tab: style
			-- treturn: bool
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
			--- Shows the text of a slot that has one.
			-- tab: content of the widget
			-- tab: style
			-- treturn: bool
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
		--- Draws the dark edge while an icon has one.
		-- tab: content of the widget
		-- tab: style
		-- treturn: bool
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
		--- Draws the outlines while Outlined numbers is on.
		-- tab: content of the widget
		-- tab: style
		-- treturn: bool
		visibility_function = function(content, style)
			return content.healthbars_indicator_active == true and (content.healthbars_outline or 0) ~= 0
		end,
	}

	-- Set on the definition's own content, so the caller's content_overrides stay as they were.
	local definition = UIWidget.create_definition(passes, scenegraph_id or "health_bar", content_overrides)

	definition.content.healthbars_row_width = bar_width

	return definition
end

--- Seconds after the stagger's animation event: when the animation state is read, and when the estimate ends.
local ESTIMATED_STAGGER_CAPTURE_DELAY = 0.05
local ESTIMATED_STAGGER_MAX_DURATION = 5

--- Forgets a unit's estimated stagger.
-- param: unit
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

--- Checks whether a unit still seems staggered, by the animation event that started it.
-- The estimate ends when the base layer's animation state changes, or at the cap.
-- param: unit
-- ?number: t gameplay time
-- treturn: bool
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

--- The status engine's Stagger source, as Stagger is not a buff.
-- ?param: unit
-- treturn: bool whether the unit is staggered
-- treturn: ?number seconds left, only in the "time" display mode and while the host's end time is known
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

	-- Public clients don't receive the stagger state, so it is estimated from the Animation Events mod's events.
	return _estimated_stagger_status(unit, t)
end

--- Returns the gameplay time, in which the game's buffs keep theirs (the HUD is given the main time).
-- TimeManager.time raises without the timer, which a client registers only once its clock is synced. The timer's
-- own field is read first, as every poll with a time comes here.
-- treturn: ?number nil without the gameplay timer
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

--- Logs a warning. The "%s" keeps a "%" in the message from being read as a format.
-- string: message
local function log_warning(message)
	mod:warning("%s", message)
end

Renewals.init({
	has_extension = ScriptUnit_has_extension,
	--- Returns the game's damage profiles, which BuffTemplates has already loaded.
	-- treturn: tab
	damage_profiles = function()
		return require("scripts/settings/damage/damage_profile_templates")
	end,
	--- Returns what names a weapon's blessings. The weapons have already loaded the trait templates.
	-- treturn: tab WeaponTraitTemplates
	-- treturn: tab MasterItems
	-- treturn: tab BuffTemplates
	blessing_data = function()
		return require("scripts/settings/equipment/weapon_traits/weapon_trait_templates"),
			require("scripts/backend/master_items"), BuffTemplates
	end,
	log = log_warning,
})

--- A source that fails validation, or that the game's data no longer has, is left out with one log line.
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

--- Checks whether a breed is one of those with a vanilla boss bar.
-- ?tab: breed
-- treturn: bool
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

--- Hides and empties a bar's indicator widget, also when the mod is disabled. Takes nil too.
template.hide_vanilla_boss_indicator = Layout_hide_boss

--- Checks whether the boss bars show their indicators now: the setting is on and neither Psykhanium flag is set.
-- Healthbars.lua makes an on-demand bar's widget by the same rule.
-- treturn: bool
local function boss_indicators_shown()
	if mod._inactive_outside_psykhanium or mod._psykhanium_vanilla_only then
		return false
	end

	return _setting("show_vanilla_boss_bar_indicators") == true
end

template.boss_indicators_shown = boss_indicators_shown

--- Returns what is enabled, after resolving the settings if they or the full-debug flag changed.
-- Healthbars.lua calls it before it places the top bars, so those never follow old flags.
-- treturn: tab Status.ANY: [1] a debuff kind, [2] a DoT kind, [3] either
local function refresh_boss_status()
	local full_debug_display = mod._psykhanium_full_debug_display == true

	if status_revision ~= settings_revision or status_debug ~= full_debug_display then
		resolve_settings(full_debug_display)
	end

	return STATUS_ANY
end

template.refresh_boss_status = refresh_boss_status

--- Width of the boss name's node, which is its box. A wider name wraps and would meet the row above it.
-- Used only for a top bar that Healthbars.lua can't give the layout with the name under the bar.
local BOSS_NAME_BOX_WIDTH = 640
local boss_name_warned = false

--- Measures a boss name and caches the width on vanilla's target table, once per text and font size.
-- Measured in a box 1920 wide, so as one line; the draw wraps it at BOSS_NAME_BOX_WIDTH. Unscaled, as the draw scales
-- the font and the position alike.
-- tab: target the boss bar's target; gets healthbars_name_text, healthbars_name_size and healthbars_name_width
-- string: text the name
-- tab: name_style style of the name's pass
-- tab: ui_renderer
-- treturn: number width, -1 without a usable measurement
local function measure_boss_name(target, text, name_style, ui_renderer)
	local font_size = name_style.font_size

	-- Recorded first, so a measurement that throws is not tried again for this text and size.
	target.healthbars_name_text, target.healthbars_name_size, target.healthbars_name_width = text, font_size, -1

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

--- Returns the left edge of a top bar's name in the indicator widget's frame, a row key for Layout.apply_boss.
-- tab: widget the bar's indicator widget
-- tab: target the bar's target
-- tab: health the bar's health widget, which draws the name
-- ?tab: ui_renderer measures the name; without it only a name measured before counts
-- treturn: ?number false, so the two rows stay, for a name that is missing, moved, wrapped or not measured
local function boss_name_left(widget, target, health, ui_renderer)
	local name_style = health.style
	name_style = name_style and name_style.text
	local text = target.localized_display_name

	if not name_style or text == nil or health.scenegraph_id ~= widget.scenegraph_id then
		return false
	end

	local name_offset, bar_offset, offset = name_style.offset, health.offset, widget.offset

	-- The widgets' offsets are subtracted first, so a group moved as a whole gives the same exact value.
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

	local left = (bar_offset[1] - offset[1]) + name_offset[1] - width * 0.5

	-- A NaN key never equals itself, so the widget would be written in every frame.
	return left == left and left
end

--- Polls a boss's status state every 0.1 s and writes it into the bar's indicator widget when that is out of date.
-- Called every frame for every bar that the boss element updates.
-- ?tab: widget the bar's indicator widget
-- ?tab: target the bar's target, which keeps the state
-- number: dt
-- ?tab: ui_renderer the boss element's update renderer, which measures a name
-- ?tab: health the bar's health widget, whose name the rows must keep clear of
-- param: top_key row key of a top bar with its name under it: false, or Layout.ROW_LIFT over a Toughness bar; else nil
-- ?number: t the HUD's time, for the icons that pulse before an effect ends; without it none does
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

	-- A state from an older load of this file (a hot reload) is replaced.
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

		-- The settings per enemy don't count here. With every indicator off, a state that still shows some is polled
		-- once more to clear them.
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
		row = top_key
	elseif widget.content.healthbars_dynamic == true then
		-- Bars 3 to 6. Two rows fit only on the centre anchor: on another node the bars stack 70 apart.
		row = widget.scenegraph_id ~= "extra_anchor_center"
	else
		-- Another mod moved this bar into a lower row, where only the row nearest the bar keeps clear of the one above.
		local widget_offset = widget.offset

		row = widget_offset ~= nil and widget_offset[2] ~= 0

		-- A top bar with its name above it: two rows while they end left of the name, else one row above it.
		if not row and health then
			row = boss_name_left(widget, target, health, ui_renderer)
		end
	end

	-- Read `resolves` last: the refresh and the poll above can raise it, and the widget must be written again then.
	Layout_apply_boss(widget, state, row, STATUS_COUNTERS.resolves)

	if t and state.warned then
		Layout.pulse_boss(widget, state, t, HEALTH_ALIVE[unit])
	end
end

return template
