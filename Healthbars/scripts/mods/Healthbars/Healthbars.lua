-- Healthbars
-- Description: Show healthbars from the Psykanium in regular game modes
-- Author: raindish
local mod = get_mod("Healthbars")
local Breeds = require("scripts/settings/breed/breeds")
local BreedActions = require("scripts/settings/breed/breed_actions")
require("scripts/extension_systems/health/health_extension_base")
require("scripts/extension_systems/health/health_extension")
require("scripts/extension_systems/behavior/nodes/actions/bt_stagger_action")
local EnemyFeatures = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures")
local enemy_feature_setting_id = EnemyFeatures.setting_id
local MarkerTemplate = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarMarker")
-- Path R: a HUD element that draws the bars without world markers (HealthbarsRuntime.lua), the default
-- renderer. The world markers draw them only after mod.dev_set_renderer("markers"), for the session.
local HealthbarsRecords = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRecords")
local HealthbarsNumbers = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsNumbers")
local HealthbarsSight = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsSight")
local HealthbarsDraw = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsDraw")
local HealthbarsRuntime = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRuntime")
-- HealthbarMarker.lua requires it too, so it is loaded by now.
local HudHealthBarLogic = require("scripts/ui/hud/elements/hud_health_bar_logic")

-- Which renderer draws the bars: "r" (Path R, the default) or "markers" (the world-marker template,
-- only after mod.dev_set_renderer("markers")). The choice lives in a persistent table: it outlasts a
-- hot reload, but it is never saved, so a restart always comes back to Path R.
local dev_flags = mod:persistent_table("dev")

mod._renderer = dev_flags.renderer == "markers" and "markers" or "r"

-- The DoT and debuff indicators' poll schedule (HealthbarsStatus.lua): "staggered" spreads the
-- markers' polls over frames. A session flag of "legacy" brings back the cadence from before the
-- status engine, for comparisons only (the offline bench's schedule=legacy, an in-game A/B). It is
-- read at load, so a change takes effect at the next reload.
MarkerTemplate.get_status().set_schedule(dev_flags.status_schedule == "legacy" and "legacy" or "staggered")

-- The packages declared in Healthbars.mod, held once more for the whole session.
-- The HUD's gui keeps a material for every icon it has drawn by name until the gui itself is
-- destroyed, and the HUD lives through a DMF hot reload. DMF releases the declared packages on a
-- reload before it loads them again, so a package that nobody else holds would start to unload
-- while the HUD still references its materials, which the engine answers with a failed assert.
-- These references live in a persistent table, so a reload neither releases nor repeats them.
local HELD_PACKAGES = {
	"packages/ui/hud/player_weapon/player_weapon",
	"packages/ui/views/inventory_background_view/inventory_background_view",
	"packages/ui/views/character_appearance_view/character_appearance_view",
	"packages/ui/material_sets/circumstances",
}
local held_packages = mod:persistent_table("held_packages")

for i = 1, #HELD_PACKAGES do
	local package_name = HELD_PACKAGES[i]

	if not held_packages[package_name] and Application.can_get_resource("package", package_name) then
		held_packages[package_name] = Managers.package:load(package_name, "Healthbars")
	end
end

mod.textures = {
	bleed = "content/ui/materials/icons/presets/preset_13",
	chordclaw_bleed = "content/ui/materials/icons/item_types/scars",
	burn = "content/ui/materials/icons/presets/preset_20",
	phosphor_burn = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_rotten_armor",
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
local WARPFIRE_COLOR_OPTIONS = {
	warpfire_color_option_one = { 255, 200, 255, 255 },
	warpfire_color_option_two = { 255, 0, 230, 255 },
	warpfire_color_option_three = { 255, 80, 160, 255 },
	warpfire_color_option_four = { 255, 45, 140, 255 },
	warpfire_color_option_five = { 255, 138, 43, 226 },
}

local ScriptUnit = ScriptUnit
local Managers = Managers
local pairs = pairs
local math_min = math.min
local math_ceil = math.ceil
local math_abs = math.abs
local rawget = rawget
local setmetatable = setmetatable
local table_remove = table.remove
local type = type
local string_find = string.find
local string_match = string.match

local function copy_color(color)
	return { color[1], color[2], color[3], color[4] }
end

local function new_marker_cache()
	return setmetatable({}, { __mode = "k" })
end

local function is_unit_alive(unit)
	local alive = rawget(_G, "ALIVE")
	return alive and alive[unit] or false
end

local function reset_unit_caches()
	mod._custom_marker_units = new_marker_cache()
	mod._last_hit_time = new_marker_cache()
	mod._last_hit_weakspot = new_marker_cache()
	mod._last_hit_was_critical = new_marker_cache()
	mod._stagger_end_times = new_marker_cache()
	mod._estimated_stagger_start_times = new_marker_cache()
	mod._estimated_stagger_states = new_marker_cache()
end

reset_unit_caches()
mod._animation_events_available = false

local stagger_setting_enabled = false

-- Settings read per event (staggers, animation callbacks), refreshed with the settings.
local function refresh_cached_settings()
	stagger_setting_enabled = mod:get("stagger") == true
end

refresh_cached_settings()

-- The stagger hooks, the Animation Events registration and the estimates' start follow the setting
-- alone, whatever the renderer: both poll the indicators through the marker template's status
-- engine (Path R in HealthbarsRecords.lua's status step), whose Stagger source reads what they
-- record (HealthbarMarker.lua's _stagger_status). With the setting off a stagger costs nothing.
local function stagger_feature_enabled()
	return stagger_setting_enabled
end

local STAGGER_ANIMATION_EVENT_PACK = "healthbars_stagger"
local stagger_animation_events = {}
local stagger_animation_event_lookup = {}

local function collect_stagger_animation_events(value)
	local value_type = type(value)

	if value_type == "string" then
		if not stagger_animation_event_lookup[value] then
			stagger_animation_event_lookup[value] = true
			stagger_animation_events[#stagger_animation_events + 1] = value
		end
	elseif value_type == "table" then
		for _, child in pairs(value) do
			collect_stagger_animation_events(child)
		end
	end
end

for _, breed_actions in pairs(BreedActions) do
	for _, action_data in pairs(breed_actions) do
		if type(action_data) == "table" then
			collect_stagger_animation_events(action_data.stagger_anims)
			collect_stagger_animation_events(action_data.running_stagger_anim_left)
			collect_stagger_animation_events(action_data.running_stagger_anim_right)
		end
	end
end

local function clear_estimated_stagger(unit)
	mod._estimated_stagger_start_times[unit] = nil
	mod._estimated_stagger_states[unit] = nil
end

local function on_stagger_animation_started(_event_name, _event_index, unit, _first_person, context)
	if context == "minion" and unit and stagger_feature_enabled() then
		local time_manager = Managers.time

		mod._estimated_stagger_start_times[unit] = time_manager and time_manager:time("gameplay") or true
		mod._estimated_stagger_states[unit] = nil
	end
end

local function on_stagger_animation_finished(_event_name, _event_index, unit, _first_person, context)
	if context == "minion" and unit then
		mod._stagger_end_times[unit] = nil
		clear_estimated_stagger(unit)
	end
end

local animation_events_pack_definition = {
	[STAGGER_ANIMATION_EVENT_PACK] = stagger_animation_events,
}
local animation_events_callback_definition = {
	[STAGGER_ANIMATION_EVENT_PACK] = on_stagger_animation_started,
	stagger_finished = on_stagger_animation_finished,
}

local function contains_reference(array, wanted)
	if array then
		for i = 1, #array do
			if array[i] == wanted then
				return true
			end
		end
	end

	return false
end

local function remove_reference(array, wanted)
	if array then
		for i = #array, 1, -1 do
			if array[i] == wanted then
				table_remove(array, i)
			end
		end
	end
end

local function animation_event_still_registered(animation_events, wanted)
	for _, pack_definition in pairs(animation_events.packs) do
		for _, event_names in pairs(pack_definition) do
			for i = 1, #event_names do
				if event_names[i] == wanted then
					return true
				end
			end
		end
	end

	for _, callback_definition in pairs(animation_events.events) do
		if callback_definition[wanted] then
			return true
		end
	end

	for i = 1, #animation_events.callbacks do
		if animation_events.callbacks[i].event_name == wanted then
			return true
		end
	end

	return false
end

local function has_callback(callbacks, event_name, callback)
	for i = 1, #callbacks do
		local entry = callbacks[i]

		if entry.event_name == event_name and entry.callback == callback then
			return true
		end
	end

	return false
end

-- Registers the stagger pack and callbacks directly, once. They are not added to
-- animation_events.events, because its initialize() registers every callback listed there
-- again, and nothing is published for its collect_mod_definitions() for the same reason.
local function register_animation_events_definitions(animation_events)
	local changed = false

	if not contains_reference(animation_events.packs, animation_events_pack_definition) then
		animation_events.packs[#animation_events.packs + 1] = animation_events_pack_definition
		changed = true
	end

	for i = 1, #stagger_animation_events do
		animation_events.all_events[stagger_animation_events[i]] = true
	end

	for event_name, callback in pairs(animation_events_callback_definition) do
		animation_events.all_events[event_name] = true

		if not has_callback(animation_events.callbacks, event_name, callback) then
			animation_events:register_callback(event_name, callback)
			changed = true
		end
	end

	if changed and type(animation_events.clear_indices) == "function" then
		animation_events:clear_indices()
	end
end

local function unregister_animation_events_definitions(animation_events)
	if not animation_events or type(animation_events.packs) ~= "table" then
		return
	end

	remove_reference(animation_events.packs, animation_events_pack_definition)
	-- Older Healthbars versions also listed the callbacks there.
	remove_reference(animation_events.events, animation_events_callback_definition)

	local callbacks = animation_events.callbacks

	for i = #callbacks, 1, -1 do
		local callback = callbacks[i].callback

		if callback == on_stagger_animation_started or callback == on_stagger_animation_finished then
			table_remove(callbacks, i)
		end
	end

	for event_name in pairs(stagger_animation_event_lookup) do
		if not animation_event_still_registered(animation_events, event_name) then
			animation_events.all_events[event_name] = nil
		end
	end

	for event_name in pairs(animation_events_callback_definition) do
		if not animation_event_still_registered(animation_events, event_name) then
			animation_events.all_events[event_name] = nil
		end
	end

	if type(animation_events.clear_indices) == "function" then
		animation_events:clear_indices()
	end
end

local function refresh_animation_events_availability()
	local animation_events = get_mod("animation_events")
	local available = animation_events and type(animation_events.minion_handle_event) == "function" and
		type(animation_events.handle_callbacks) == "function" and type(animation_events.register_callback) == "function" and
		type(animation_events.packs) == "table" and type(animation_events.events) == "table" and
		type(animation_events.callbacks) == "table" and type(animation_events.all_events) == "table"

	mod._animation_events_available = available == true

	if not available then
		mod._estimated_stagger_start_times = new_marker_cache()
		mod._estimated_stagger_states = new_marker_cache()
	end

	return available == true
end

-- Registers the stagger estimates with animation_events while Healthbars and the Stagger
-- indicator are on, and removes them otherwise.
local function sync_animation_events()
	if not refresh_animation_events_availability() then
		return
	end

	local animation_events = get_mod("animation_events")

	if mod:is_enabled() and stagger_feature_enabled() then
		register_animation_events_definitions(animation_events)
	else
		unregister_animation_events_definitions(animation_events)
	end
end

local COLOR_BLEED = { 255, 255, 0, 0 }
local COLOR_BURN = { 255, 255, 102, 0 }
local COLOUR_PHOSPHOR_BURN = { 255, 255, 130, 20 }
local COLOR_TOXIN = { 255, 0, 255, 0 }
local COLOR_ELECTROCUTED = { 255, 255, 235, 245 }
local COLOR_WEAPON_MALFUNCTION = { 255, 255, 245, 80 }

local function refresh_colors()
	local warpfire_key = mod:get("warpfire_color_option") or "warpfire_color_option_three"

	mod.colors = {
		bleed = COLOR_BLEED,
		chordclaw_bleed = COLOR_BLEED,
		burn = COLOR_BURN,
		phosphor_burn = COLOUR_PHOSPHOR_BURN,
		warpfire = copy_color(WARPFIRE_COLOR_OPTIONS[warpfire_key] or WARPFIRE_COLOR_OPTIONS.warpfire_color_option_three),
		toxin = COLOR_TOXIN,
		electrocuted = COLOR_ELECTROCUTED,
		weapon_malfunction = COLOR_WEAPON_MALFUNCTION,
		-- brittleness, skullcrusher, thunderstrike and damage taken debuffs are calculated by applied stacks
	}
end

refresh_colors()

function mod.on_all_mods_loaded()
	sync_animation_events()
end

local breed_features_by_breed = {}
local breed_features_by_setting_breed = {}
local enemy_enabled_setting_ids = {}
local MUTATOR_BREED_SETTING_OVERRIDES = {
	chaos_mutator_ritualist = "cultist_ritualist",
}
local PSYKHANIUM_BEHAVIOR_NORMAL = "normal"
local PSYKHANIUM_BEHAVIOR_VANILLA_ONLY = "vanilla_only"
local PSYKHANIUM_BEHAVIOR_FULL_DEBUG = "full_debug"
local INFO_LABEL_CONTENT_ARMOUR_TYPE = "armour_type"
local INFO_LABEL_CONTENT_ENEMY_NAME = "enemy_name"

local LEGACY_DISPLAY_MODE_FEATURES = {
	full = {
		enabled = true,
		show_healthbar = true,
		show_dots = true,
		show_debuffs = true,
	},
	disabled = {
		enabled = false,
		show_healthbar = true,
		show_dots = true,
		show_debuffs = true,
	},
	healthbar_only = {
		enabled = true,
		show_healthbar = true,
		show_dots = false,
		show_debuffs = false,
	},
	healthbar_dots = {
		enabled = true,
		show_healthbar = true,
		show_dots = true,
		show_debuffs = false,
	},
	healthbar_debuffs = {
		enabled = true,
		show_healthbar = true,
		show_dots = false,
		show_debuffs = true,
	},
}

local function canonical_breed_setting_name(breed_name)
	local setting_breed_name = MUTATOR_BREED_SETTING_OVERRIDES[breed_name]

	if setting_breed_name then
		return setting_breed_name
	elseif string_match(breed_name, "mutator") then
		return (breed_name):gsub("_mutator", "")
	end

	return breed_name
end

local function set_migrated_breed_features(breed_name, legacy_features, info_label_content)
	mod:set(enemy_feature_setting_id(breed_name, "enabled"), legacy_features.enabled, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_healthbar"), legacy_features.show_healthbar, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_damage_numbers"), true, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_dps"), true, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_info_label"), true, false)
	mod:set(enemy_feature_setting_id(breed_name, "info_label_content"), info_label_content, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_dots"), legacy_features.show_dots, false)
	mod:set(enemy_feature_setting_id(breed_name, "show_debuffs"), legacy_features.show_debuffs, false)
end

local function migrate_enemy_feature_settings()
	local schema_version = mod:get(EnemyFeatures.schema_setting_id)

	if type(schema_version) ~= "number" then
		schema_version = 0
	elseif schema_version >= EnemyFeatures.schema_version then
		return
	end

	if schema_version < 1 then
		local info_label_content = mod:get("show_armour_type_display")

		if info_label_content ~= INFO_LABEL_CONTENT_ENEMY_NAME then
			info_label_content = INFO_LABEL_CONTENT_ARMOUR_TYPE
		end

		for breed_name in pairs(Breeds) do
			if not string_match(breed_name, "mutator") and
				mod:get(enemy_feature_setting_id(breed_name, "enabled")) ~= nil then
				local legacy_value = mod:get(breed_name)

				if legacy_value == true then
					legacy_value = "full"
				elseif legacy_value == false then
					legacy_value = "disabled"
				end

				local legacy_features = LEGACY_DISPLAY_MODE_FEATURES[legacy_value]

				if legacy_features then
					set_migrated_breed_features(breed_name, legacy_features, info_label_content)
				end
			end
		end
	end

	-- DPS used to be implicitly gated by Show Damage Numbers. Preserve that
	-- effective state when making the two global settings independent.
	if schema_version < 2 and mod:get("show_damage_numbers") ~= true then
		mod:set("show_dps", false, false)
	end

	mod:set(EnemyFeatures.schema_setting_id, EnemyFeatures.schema_version, false)
end

local function cache_breed_features()
	for breed_name in pairs(Breeds) do
		local setting_breed_name = canonical_breed_setting_name(breed_name)
		local enabled_setting_id = enemy_feature_setting_id(setting_breed_name, "enabled")
		local enabled = mod:get(enabled_setting_id)

		if enabled == nil then
			breed_features_by_breed[breed_name] = nil
		else
			local features = breed_features_by_setting_breed[setting_breed_name]

			if not features then
				features = {}
				breed_features_by_setting_breed[setting_breed_name] = features
			end

			local info_label_content = mod:get(enemy_feature_setting_id(setting_breed_name, "info_label_content"))

			features.enabled = enabled == true
			features.show_healthbar = mod:get(enemy_feature_setting_id(setting_breed_name, "show_healthbar")) == true
			features.show_damage_numbers =
				mod:get(enemy_feature_setting_id(setting_breed_name, "show_damage_numbers")) == true
			features.show_dps = mod:get(enemy_feature_setting_id(setting_breed_name, "show_dps")) == true
			features.show_info_label = mod:get(enemy_feature_setting_id(setting_breed_name, "show_info_label")) == true
			features.info_label_content = info_label_content == INFO_LABEL_CONTENT_ENEMY_NAME and
				INFO_LABEL_CONTENT_ENEMY_NAME or INFO_LABEL_CONTENT_ARMOUR_TYPE
			features.show_dots = mod:get(enemy_feature_setting_id(setting_breed_name, "show_dots")) == true
			features.show_debuffs = mod:get(enemy_feature_setting_id(setting_breed_name, "show_debuffs")) == true

			breed_features_by_breed[breed_name] = features
			enemy_enabled_setting_ids[enabled_setting_id] = true
		end
	end
end

local function is_psykhanium()
	local game_mode_manager = Managers.state and Managers.state.game_mode
	return game_mode_manager and game_mode_manager:game_mode_name() == "shooting_range"
end

local function current_psykhanium_behavior()
	local behavior = nil
	local in_psykhanium = is_psykhanium()

	if in_psykhanium then
		behavior = mod:get("psykhanium_healthbar_behavior") or PSYKHANIUM_BEHAVIOR_NORMAL
	end

	mod._active_psykhanium_healthbar_behavior = behavior
	mod._psykhanium_full_debug_display = behavior == PSYKHANIUM_BEHAVIOR_FULL_DEBUG
	mod._psykhanium_vanilla_only = behavior == PSYKHANIUM_BEHAVIOR_VANILLA_ONLY
	mod._inactive_outside_psykhanium = not in_psykhanium and mod:get("only_active_in_psykhanium") == true

	return behavior
end

local function healthbar_breed(unit)
	if not is_unit_alive(unit) then
		return nil
	end

	local unit_data_extension = ScriptUnit.has_extension(unit, "unit_data_system")
	if not unit_data_extension then
		return nil
	end

	return unit_data_extension:breed()
end

local function should_enable_marker(unit, psykhanium_behavior)
	local breed = healthbar_breed(unit)
	if not breed then
		return false
	end

	local behavior = psykhanium_behavior
	if behavior == nil then
		behavior = current_psykhanium_behavior()
	end

	if mod._inactive_outside_psykhanium then
		return false
	end

	if behavior == PSYKHANIUM_BEHAVIOR_VANILLA_ONLY then
		return false
	end

	local features = breed_features_by_breed[breed.name]

	return features and features.enabled == true or false
end

local function add_custom_healthbar_marker(unit)
	if not mod:is_enabled() then
		return false
	end

	if not should_enable_marker(unit) then
		return false
	end

	local event_manager = Managers.event
	if not event_manager then
		return false
	end

	local custom_marker_units = mod._custom_marker_units
	if custom_marker_units[unit] then
		return false
	end

	custom_marker_units[unit] = true
	event_manager:trigger("add_world_marker_unit", MarkerTemplate.name, unit)

	return true
end

-- The engine functions Path R calls, read once, when its element is first created: the world-marker
-- renderer never reads them.
local function path_r_natives()
	return {
		Gui2_rect = Gui2.rect,
		Gui2_bitmap = Gui2.bitmap,
		Gui2_slug_text = Gui2.slug_text,
		-- The flag UIRenderer adds to a text's font flags with a render pass flag
		-- (scripts/managers/ui/ui_renderer.lua:423-425).
		Gui_RenderPass = Gui.RenderPass,
		-- The engine's constructor, which Color(...) calls through its metatable (color.lua:5-21).
		Color_create = Color.create,
		Vector3 = Vector3,
		Vector3_to_elements = Vector3.to_elements,
		Unit_world_position = Unit.world_position,
		Unit_has_node = Unit.has_node,
		Unit_node = Unit.node,
		Camera_local_position = Camera.local_position,
		Camera_local_rotation = Camera.local_rotation,
		Quaternion_forward = Quaternion.forward,
		Camera_near_range = Camera.near_range,
		Camera_inside_frustum = Camera.inside_frustum,
		Camera_world_to_screen = Camera.world_to_screen,
		Actor_unit = Actor.unit,
		has_extension = ScriptUnit.has_extension,
		game_object_field = GameSession.game_object_field,
		RENDER_PASS_LAYER = GuiMaterialFlag.GUI_RENDER_PASS_LAYER,
		bor = bit.bor,
		resolution = RESOLUTION_LOOKUP,
		new_array = Script.new_array,
		new_map = Script.new_map,
		-- The info label's texts, as the marker template localizes them (HealthbarMarker.lua:249-260).
		Localize = Localize,
		-- A font's path array and render flags, as UIRenderer reads them for a text
		-- (scripts/managers/ui/ui_fonts.lua:11-13).
		font_data = function(font_type)
			return Managers.font:data_by_type(font_type)
		end,
		-- The font options of a status slot's text, for its alignments: the text pass's style is
		-- DefaultPassStyles.text with the slot's style merged over a clone of it
		-- (scripts/managers/ui/ui_widget.lua:180-196), and the pass takes its options through
		-- UIFonts.get_font_options_by_style (scripts/managers/ui/ui_passes.lua:746-747), here into a
		-- map of the caller's own (scripts/managers/ui/ui_fonts.lua:55-79). The slot's style adds no key
		-- that the options read but the alignments (HealthbarMarker.lua's create_widget_defintion,
		-- HealthbarsLayout.lua's write_text_style). Both files come with ui_widget.lua, which
		-- HealthbarMarker.lua requires (ui_widget.lua:3, 6; ui_passes.lua:6). Returns the options and
		-- the merged style.
		status_text_options = function(horizontal, vertical)
			local style = table.clone(require("scripts/ui/default_pass_styles").text)
			local UIFonts = require("scripts/managers/ui/ui_fonts")

			style.text_horizontal_alignment = horizontal
			style.text_vertical_alignment = vertical

			return UIFonts.get_font_options_by_style(style, Script.new_map(16)), style
		end,
	}
end

-- Path R's runtime. Its HUD element reads it from mod._hb_runtime.
local runtime = HealthbarsRuntime.new({
	mod = mod,
	Records = HealthbarsRecords,
	Numbers = HealthbarsNumbers,
	Sight = HealthbarsSight,
	Draw = HealthbarsDraw,
	HudHealthBarLogic = HudHealthBarLogic,
	template = MarkerTemplate,
	features_of = function(unit)
		local breed = healthbar_breed(unit)

		if not breed then
			return nil
		end

		return breed_features_by_breed[breed.name], breed
	end,
	refresh_behavior = current_psykhanium_behavior,
	natives = path_r_natives,
})

mod._hb_runtime = runtime

-- Calls visitor(unit) for every unit the health system tracks whose health is still alive, and
-- returns how many calls returned true. A dying unit stays in the map until its extensions are
-- removed, so HEALTH_ALIVE keeps the resync from giving it a fresh marker.
local function visit_live_health_units(health_system, visitor)
	local unit_to_extension_map = health_system._unit_to_extension_map
	local health_alive = rawget(_G, "HEALTH_ALIVE")

	if not unit_to_extension_map or not health_alive then
		return 0
	end

	local count = 0

	for unit in pairs(unit_to_extension_map) do
		if health_alive[unit] and visitor(unit) then
			count = count + 1
		end
	end

	return count
end

local function usable_element(element)
	return element ~= nil and not element.destroyed
end

local function current_world_markers()
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()
	local world_markers = hud and hud:element("HudElementWorldMarkers")

	return usable_element(world_markers) and world_markers or nil
end

-- Remembers the HUD's world-marker element. Both renderers need it: the markers live in it, and in
-- the Psykhanium it holds the vanilla bars that Healthbars takes away and gives back.
local function track_world_markers(world_markers)
	if not usable_element(world_markers) then
		return false
	end

	mod._world_markers = world_markers

	return true
end

-- Gives a unit the vanilla Psykhanium healthbar back, through that element. The vanilla
-- template starts at 0 damage in on_enter, which runs before the callback
-- (scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:126-134), so the
-- callback sets the damage already taken; otherwise all of it would show as one hit.
local function add_vanilla_damage_indicator(world_markers, unit)
	world_markers:event_add_world_marker_unit("damage_indicator", unit, function(id)
		local markers_by_id = world_markers._markers_by_id
		local marker = markers_by_id and markers_by_id[id]
		local health_extension = marker and ScriptUnit.has_extension(unit, "health_system")

		if health_extension then
			marker.widget.content.damage_taken = health_extension:total_damage_taken()
		end
	end)
end

-- Removes every Healthbars marker from one world-marker element, through that element. The
-- units of the removed markers are appended to `removed_units` when it is given.
local function remove_custom_healthbar_markers(world_markers, removed_units)
	if not usable_element(world_markers) then
		return 0
	end

	local markers_by_type = world_markers._markers_by_type
	local custom_markers = markers_by_type and markers_by_type[MarkerTemplate.name]

	if not custom_markers then
		return 0
	end

	local custom_marker_units = mod._custom_marker_units
	local removed = 0

	for i = #custom_markers, 1, -1 do
		local marker = custom_markers[i]

		if marker then
			if custom_marker_units then
				custom_marker_units[marker.unit] = nil
			end

			if removed_units then
				removed_units[#removed_units + 1] = marker.unit
			end

			world_markers:_unregister_marker(marker)
			removed = removed + 1
		end
	end

	return removed
end

-- Brings the bars in line with the live enemies and the settings: after a HUD was created, a setting
-- that decides which enemies have a bar changed, the mod was enabled or the renderer switched. Each
-- renderer gets the same three operations: whether a unit has a bar, give it one, take it away
-- (markers: its custom marker; Path R: its entry in the runtime). The vanilla half, in the
-- Psykhanium, is the same for both.
local function resync_existing_healthbars()
	if not mod:is_enabled() then
		return 0
	end

	local state_manager = Managers.state
	local extension_manager = state_manager and state_manager.extension
	if not extension_manager then
		return 0
	end

	local health_system = extension_manager:system("health_system")
	if not health_system then
		return 0
	end

	local behavior = current_psykhanium_behavior()
	local path_r = mod._renderer == "r"

	if path_r then
		-- No template registration tracks the element for Path R.
		track_world_markers(current_world_markers())
	end

	local world_markers = mod._world_markers

	if not usable_element(world_markers) then
		world_markers = nil
	end

	if path_r then
		-- The snapshot follows the flags just read; an inactive one leaves the runtime no entry.
		runtime.refresh_cfg()

		if mod._inactive_outside_psykhanium then
			return 0
		end
	elseif mod._inactive_outside_psykhanium then
		return remove_custom_healthbar_markers(world_markers)
	end

	if path_r and (not behavior or not world_markers) then
		return visit_live_health_units(health_system, runtime.ensure)
	end

	if not behavior or not world_markers then
		-- Units that already have a Healthbars marker, for example after a mod reload whose old
		-- instance could not remove its own.
		local existing_markers = world_markers and world_markers._markers_by_type and
			world_markers._markers_by_type[MarkerTemplate.name]
		local has_marker = {}

		for i = 1, existing_markers and #existing_markers or 0 do
			has_marker[existing_markers[i].unit] = true
		end

		local custom_marker_units = mod._custom_marker_units

		return visit_live_health_units(health_system, function(unit)
			if has_marker[unit] then
				custom_marker_units[unit] = true

				return false
			end

			return add_custom_healthbar_marker(unit)
		end)
	end

	local markers_by_type = world_markers._markers_by_type
	local custom_markers = markers_by_type and markers_by_type[MarkerTemplate.name]
	local vanilla_markers = markers_by_type and markers_by_type.damage_indicator
	local custom_by_unit = {}
	local vanilla_by_unit = {}

	if custom_markers and not path_r then
		for i = 1, #custom_markers do
			local marker = custom_markers[i]
			custom_by_unit[marker.unit] = marker.id
		end
	end

	if vanilla_markers then
		for i = 1, #vanilla_markers do
			local marker = vanilla_markers[i]
			vanilla_by_unit[marker.unit] = marker.id
		end
	end

	local marker_ids_to_remove = {}
	local custom_units_to_add = {}
	local vanilla_units_to_add = {}
	local custom_marker_units = mod._custom_marker_units

	local function reconcile_unit(unit)
		local breed = healthbar_breed(unit)
		if not breed or breed_features_by_breed[breed.name] == nil then
			return false
		end

		if should_enable_marker(unit, behavior) then
			local vanilla_marker_id = vanilla_by_unit[unit]
			if vanilla_marker_id then
				marker_ids_to_remove[#marker_ids_to_remove + 1] = vanilla_marker_id
				vanilla_by_unit[unit] = nil
			end

			if path_r then
				if not runtime.has(unit) then
					custom_units_to_add[#custom_units_to_add + 1] = unit
				end
			elseif not custom_by_unit[unit] then
				custom_marker_units[unit] = nil
				custom_units_to_add[#custom_units_to_add + 1] = unit
			end
		else
			local custom_marker_id = custom_by_unit[unit]

			if path_r then
				runtime.drop(unit)
			elseif custom_marker_id then
				marker_ids_to_remove[#marker_ids_to_remove + 1] = custom_marker_id
				custom_by_unit[unit] = nil
				custom_marker_units[unit] = nil
			end

			if not vanilla_by_unit[unit] then
				vanilla_units_to_add[#vanilla_units_to_add + 1] = unit
			end
		end

		return true
	end

	visit_live_health_units(health_system, reconcile_unit)

	for i = 1, #marker_ids_to_remove do
		world_markers:event_remove_world_marker(marker_ids_to_remove[i])
	end

	local added = 0

	for i = 1, #custom_units_to_add do
		local unit = custom_units_to_add[i]

		if path_r then
			if runtime.ensure(unit) then
				added = added + 1
			end
		elseif add_custom_healthbar_marker(unit) then
			added = added + 1
		end
	end

	for i = 1, #vanilla_units_to_add do
		add_vanilla_damage_indicator(world_markers, vanilla_units_to_add[i])
		added = added + 1
	end

	return added
end

-- A boss bar's indicator widget that shows nothing is kept out of its bar's widget group. Vanilla's
-- draw calls UIWidget.draw for every widget of a drawn bar's group
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:388-407), and UIWidget.draw works
-- out a hidden widget's position and walks all its passes, only not drawing them
-- (scripts/managers/ui/ui_widget.lua:324-484, 712-749): about 17 µs per widget and frame in the game
-- (performance report 7.14). A shown widget sits in its group under healthbars_indicators, a hidden
-- one here under its group; only Healthbars reads either. Weak keys, so a group goes with its
-- element; a persistent table, so the next load (a reload) and the mod enabled again find the
-- widgets their teardown parked. Only the update hook and the teardown park, so only while the mod
-- is enabled: a boss element made while it is disabled keeps its built-in widgets in their groups
-- (UIWidget.init makes them visible, and the hook_require that adds their definitions runs while
-- the mod is disabled too), and vanilla walks them as before, until the mod is enabled again.
local parked_boss_indicators = mod:persistent_table("parked_boss_indicators")

if getmetatable(parked_boss_indicators) == nil then
	setmetatable(parked_boss_indicators, { __mode = "k" })
end

-- For the in-game harness (tests/Healthbars/bench).
mod._boss_parked_indicators = parked_boss_indicators

-- A group's indicator widget, in the group or parked; nil without one.
local function boss_indicator_of(widget_group)
	return widget_group.healthbars_indicators or parked_boss_indicators[widget_group]
end

-- Puts a group's indicator widget into the group while it is visible and parks it while it is not,
-- writing only when that changes.
local function place_boss_indicator(widget_group, widget)
	if widget.visible then
		if widget_group.healthbars_indicators ~= widget then
			widget_group.healthbars_indicators = widget
			parked_boss_indicators[widget_group] = nil
		end
	elseif widget_group.healthbars_indicators == widget then
		widget_group.healthbars_indicators = nil
		parked_boss_indicators[widget_group] = widget
	end
end

-- Bars 3 and 4 move down while the top bar above them shows grudge marks at vanilla's place, so their
-- two indicator rows stay clear of the marks: under a top bar in the fallback, where the name and
-- the marks stay where vanilla put them (a top bar with the name under it has its own table,
-- UNDER_MARK_PUSH below). Vanilla stacks a double bar's marks in a column of 16-px text below it: the
-- k-th label's offset y is 110 x (0.1, 0.25, 0.4)[k] = 11, 27.5 and 44 in the double bar's frame,
-- the one its name's -48 is in (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:
-- 543-571, 626-648; hud_element_boss_health_definitions.lua:34-56), so at 1920x1080 and HUD scale
-- 100 % the k-th label's text ends at about y 116, 133 and 150 (FT-22's screenshots). Bars 3 and 4's
-- upper row starts at 109.5 (their node centred at 183, the row 61 above it), so the push for the
-- bar's count of marks is what puts that row 2 below the last label. UI units, so the HUD scale
-- applies.
local BOSS_MARK_PUSH = { 9, 26, 43 }

-- The push applied to a widget's offset y, and the y it left there: a widget whose y differs has
-- been laid out again since (vanilla's anchor event, :438-491, or a mod that follows the bar, such
-- as NumericUI's numbers), and its y is a base again, unless it is the moved bar's (below). Weak
-- keys; persistent, so the next load (a reload) undoes what the last one applied.
local boss_push_of = mod:persistent_table("boss_push_of")
local boss_push_y = mod:persistent_table("boss_push_y")
-- The widget groups with a push applied, and its size: the update hook keeps checking them until the
-- push is undone, and the anchor event's hook applies it again after vanilla's layout.
local boss_pushed_groups = mod:persistent_table("boss_pushed_groups")

for _, map in ipairs({ boss_push_of, boss_push_y, boss_pushed_groups }) do
	if getmetatable(map) == nil then
		setmetatable(map, { __mode = "k" })
	end
end

-- A bar widget's y while it carries the group's push `carried` as recorded, else nil.
local function moved_boss_y(widget, carried)
	local offset = widget and widget.offset
	local y = offset and offset[2]

	if y ~= nil and boss_push_of[widget] == carried and boss_push_y[widget] == y then
		return y
	end

	return nil
end

-- Moves one widget so that `push` is applied to its offset y (0 undoes it). `carried` is the push
-- the group carries so far (nil for none), and moved_health and moved_toughness the y of its health
-- and toughness bars while they carry it: a widget without a valid record that sits at one of these
-- has copied the moved bar's y (another mod's widget made or laid out since the move, as NumericUI's
-- numbers are when it makes them, or when its own hook on the anchor event runs after Healthbars'),
-- so it carries that push already and is not moved by it a second time.
local function push_boss_widget(widget, push, carried, moved_health, moved_toughness)
	local offset = widget.offset

	if not offset then
		return
	end

	local y = offset[2]
	local applied = boss_push_of[widget]

	if applied and boss_push_y[widget] ~= y then
		applied = nil
	end

	if not applied and carried and (y == moved_health or y == moved_toughness) then
		applied = carried
	end

	if push == (applied or 0) then
		if not applied then
			boss_push_of[widget], boss_push_y[widget] = nil, nil
		end

		return
	end

	y = y + push - (applied or 0)
	offset[2] = y

	if push == 0 then
		boss_push_of[widget], boss_push_y[widget] = nil, nil
	else
		boss_push_of[widget], boss_push_y[widget] = push, y
	end
end

-- Moves a bar's whole widget group, every widget vanilla draws for it (:402-404; its health and
-- toughness, Healthbars' indicators and other mods' widgets alike), and its parked indicator widget,
-- so that `push` is applied (0 undoes it).
local function push_boss_group(widget_group, push)
	local carried = boss_pushed_groups[widget_group]
	local moved_health, moved_toughness

	if carried then
		moved_health = moved_boss_y(widget_group.health, carried)
		moved_toughness = moved_boss_y(widget_group.toughness, carried)
	end

	for _, widget in pairs(widget_group) do
		push_boss_widget(widget, push, carried, moved_health, moved_toughness)
	end

	local parked = parked_boss_indicators[widget_group]

	if parked then
		push_boss_widget(parked, push, carried, moved_health, moved_toughness)
	end

	local recorded = push ~= 0 and push or nil

	if carried ~= recorded then
		boss_pushed_groups[widget_group] = recorded
	end
end

-- ---------------------------------------------------------------------------
-- Top boss bars: the name and grudge marks under the bar, and the move of the boss HUD
-- ---------------------------------------------------------------------------
--
-- On a top-line boss bar (the 640 single bar, the two 305 double bars and other mods' copies of them
-- on the same line) Healthbars uses the classic layout: the two rows above the bar, the boss name and
-- grudge marks under it. The indicators take the two rows of 26.10.24 directly above the bar, at full
-- size, and the boss name and the grudge marks move under the bar, the marks under the name. A
-- captain's Toughness bar lifts that bar's rows (Layout.ROW_LIFT). The update hook decides per bar
-- (boss_top_mode); the name and the marks move at draw time, through a change function on vanilla's
-- name pass, after every update-time writer and also on frames that draw without an update
-- (move_boss_top). Bars 3-6 move down below the top bar whose name and marks are over them
-- (top_group_need), and the whole boss HUD moves down while the Expedition compass, the spectator's
-- "waiting to be rescued" banner or the large objective progress bar sits where the rows are
-- (update_boss_push). The fallback, for a top bar the classic layout cannot apply to, is the earlier
-- layout around the name (HealthbarMarker.lua's boss_name_left), with the name and the marks where
-- vanilla put them. Everything is undone when the indicators go off (hide_boss_indicators_of; with
-- every kind off or a Psykhanium flag, the update hook's restore and update_boss_push), and on
-- disable, unload and reload (hide_boss_indicators_of), apart from the inert change function in
-- vanilla's definitions.

local boss_marks, install_top_mover, boss_top_mode, boss_lower_line, top_group_need, boss_push_record
local update_boss_push, restore_boss_top_group, restore_boss_push, move_boss_top
-- The top double bars' centres at a zero widget offset, the left one's and the right one's: half of
-- their width and the 30 between them, (305 + 30) / 2 (hud_element_boss_health_definitions.lua:9,
-- 57-58; hud_element_boss_health_settings.lua:16-19). Half the width of bars 3-6, floor(228.75) / 2
-- (hud_element_boss_health_settings.lua:20-23). The update hook places bars 3-6 under the top bars
-- with them.
local TOP_X_LEFT, TOP_X_RIGHT, EXTRA_HALF = -167.5, 167.5, 114

do
	local _, BossLayout = MarkerTemplate.get_status()
	local ROW_LIFT = BossLayout.ROW_LIFT
	local ICON_HALF = BossLayout.ICON_SIZE * 0.5

	-- The name's offset y: vanilla's (hud_element_boss_health_definitions.lua:31-39), and under the
	-- bar, where its ink (from 10.25 above its centre at font 22, FT-21's screenshots) starts 4.75
	-- under the bar's background (82-94 at the top bars' centre 101, :136-140, 187-209).
	local NAME_Y_VANILLA = BossLayout.BOSS_NAME_Y
	local NAME_Y_UNDER = 8
	-- The name's ink below its centre per unit of its font size: 9.9 at font 22 (FT-21), scaled by the
	-- live font size, which another mod may change. A mark's visible top keeps MARK_GAP below it, one
	-- gap for every language: with a MARK_GAP of 3 the gap was exactly 3 px in English, and Japanese
	-- labels start 1-2 px higher than Latin capitals at both mark font sizes, 18 and 16 (FT-24 (6),
	-- 2026-12-16), so 10 keeps 10 px in English and 8 or more in Japanese.
	local NAME_INK_PER_FONT = 0.45
	local MARK_GAP = 10
	-- A vanilla mark label's ink above its centre per unit of its font size: 6 at font 16 (FT-22).
	local MARK_INK_ABOVE = 0.375
	-- Literal Blight Marks' line box: its icon (1.2 x the line's size) and this gap
	-- (Literal Blight Marks.lua:11, 347-350); half the icon is the line's visible half.
	local LBM_LINE_GAP = 4
	-- The top of the rows a top bar reserves, relative to its centre: the two rows (the upper row's
	-- top), the row nearest the bar alone, each lifted over a captain's Toughness bar, and the
	-- fallback's row above the name (Layout.boss_name_mode).
	local TOP_REL_TWO = BossLayout.BOSS_BASE_Y - ICON_HALF
	local TOP_REL_TWO_LIFT = TOP_REL_TWO + BossLayout.BOSS_LIFT
	local TOP_REL_ONE = BossLayout.BOSS_NEAR_Y - ICON_HALF
	local TOP_REL_ONE_LIFT = TOP_REL_ONE + BossLayout.BOSS_LIFT
	local TOP_REL_FALLBACK = BossLayout.BOSS_ABOVE_Y - ICON_HALF
	-- Bars 3 and 4's upper row top at rest, relative to the top bars' centre at 101 (36 + 130 / 2,
	-- hud_element_boss_health_definitions.lua:86-106): their node's centre 3 (:114-124) plus vanilla's
	-- 180 (hud_element_boss_health.lua:466-467), the row's top 73.5 above: 109.5, so 8.5. The margin
	-- below the ink over them, as BOSS_MARK_PUSH keeps.
	local BARS34_ROW_TOP = 3 + 180 - 101 + TOP_REL_TWO
	local BARS34_MARGIN = 2
	-- The push of a bar under a top bar with the name under it, by that bar's count of vanilla's marks:
	-- the bar's upper row BARS34_MARGIN below the moved name's ink (to 118.9) or the last label's ink
	-- (at vanilla's place to 116, 133 and 150, FT-22; moved 23, the move that keeps the first label's
	-- ink, from 6 above its centre at 112 (11 below the bars' centre), MARK_GAP below the name's: to
	-- 139, 156 and 173), from 109.5: ceil(ink + 2 - 109.5).
	local UNDER_MARK_PUSH = { [0] = 12, 32, 49, 66 }

	-- The occupants' bottoms, in the boss element's UI units (absolute y), and the margin the rows
	-- keep below them:
	-- * the Expedition compass: its bounding box at 15, its background 5 below, its aquila from 7
	--   above that and 68 high (hud_element_player_compass_definitions.lua:11-40, 101-118;
	--   hud_element_player_compass_settings.lua:4);
	-- * the large objective progress bar: its title centred at 40, font 22, with its shadow
	--   (hud_element_objective_progress_bar_definitions.lua:8-45);
	-- * the spectator's banner: its node at 15, 40 high, its frame 19 taller (5.5 to 64.5;
	--   hud_element_spectator_text_definitions.lua:23-33, 140-152), in units without the HUD scale
	--   (the element has no use_hud_scale, hud_elements_spectator.lua:22-29).
	local COMPASS_BOTTOM = 81
	local PROGRESS_BOTTOM = 53
	local BANNER_BOTTOM = 64.5
	local OCCUPANT_MARGIN = 4
	-- A guard for future occupants: the HUD scale stops at 50 % (interface_settings.lua:744-752), where
	-- 1.14.2's occupants need at most 122.
	local PUSH_MAX = 128
	-- The move's timing in seconds: a fall (the push shrinking) waits FALL_DELAY; the push grows
	-- (the HUD moves down) over EASE_DOWN and shrinks over EASE_UP; SNAP_EPS is the time between two
	-- updates that the later update's dt may leave uncovered before the move snaps.
	local FALL_DELAY, EASE_DOWN, EASE_UP, SNAP_EPS = 1, 0.2, 0.45, 0.05

	-- The vanilla mark styles of a top bar's health widget (hud_element_boss_health_definitions.lua:
	-- 60-80, 218-220) and Literal Blight Marks' icon styles beside them, with the content flags its
	-- icons show by (Literal Blight Marks.lua:58-66, 135-137).
	local MARK_TEXT_IDS = { "grudge_mark_1", "grudge_mark_2", "grudge_mark_3" }
	local MARK_ICON_IDS = { "lbm_icon_1", "lbm_icon_2", "lbm_icon_3" }
	local MARK_SHOW_IDS = { "lbm_icon_1_on", "lbm_icon_2_on", "lbm_icon_3_on" }

	-- .trampoline: the change function on the name pass, made by the first load of the game session;
	-- .move: this load's mover (move_boss_top), nil while disabled or unloaded; .failed: true after a
	-- mover error in this load, and .error that error (for marks_movable's warning).
	boss_marks = mod:persistent_table("boss_marks")

	-- Per boss element (weak keys; persistent, so a reload carries on from what is applied): its
	-- record (boss_push_record).
	local boss_push_records = mod:persistent_table("boss_push_records")

	if getmetatable(boss_push_records) == nil then
		setmetatable(boss_push_records, { __mode = "k" })
	end

	-- A record's references to HUD elements are weak: LuaJIT has no ephemerons, and the compass's
	-- parent (the HUD) holds the boss element, the record's key, which strong values would keep alive.
	local RECORD_META = { __mode = "v" }
	local RECORD_VERSION = 1

	-- Per health widget, whether its name pass carries the trampoline (marks_movable).
	local boss_mark_ready = setmetatable({}, { __mode = "k" })

	-- The change function vanilla's draw calls on every draw of a top bar's health widget whose name
	-- pass is visible, unprotected (ui_widget.lua:427-454). It reaches only the persistent store, so
	-- widgets made under an older load call the current load's mover; nothing replaces it within a game
	-- session, so its code is the first load's: keep it to these lines.
	local MARK_TRAMPOLINE = boss_marks.trampoline

	if type(MARK_TRAMPOLINE) ~= "function" then
		local store, pcall = boss_marks, pcall

		MARK_TRAMPOLINE = function(content, style)
			local move = store.move

			if move ~= nil then
				local ok, err = pcall(move, content, style)

				if not ok then
					store.move, store.failed, store.error = nil, true, err
				end
			end
		end
		boss_marks.trampoline = MARK_TRAMPOLINE
	end

	-- Puts the trampoline on a top bar health definition's name pass (style_id "text": after the bar,
	-- ghost, max and background passes, before the three grudge-mark passes,
	-- hud_element_boss_health_definitions.lua:128-220), only where the pass has no change function:
	-- another mod's stays, and that bar keeps the fallback. Vanilla's boss passes have none, so the
	-- name pass's runs on every draw of the widget (ui_widget.lua:427-453). UIWidget.init copies each
	-- pass with it (ui_widget.lua:14-28, 231), and so does a mod's clone of the definition. Runs inside
	-- require(), so it checks every table it touches.
	install_top_mover = function(definition)
		local passes = type(definition) == "table" and definition.passes

		if type(passes) ~= "table" then
			return
		end

		for i = 1, #passes do
			local pass = passes[i]

			if type(pass) == "table" and pass.style_id == "text" then
				if pass.change_function == nil then
					pass.change_function = MARK_TRAMPOLINE
				end

				return
			end
		end
	end

	local mover_failed_warned = false

	-- Whether the mover can place a top bar's name and marks: it has not failed in this load, and the
	-- health widget's name pass carries the trampoline (not a widget made before this version's first
	-- load, nor one from a definition another mod replaced or gave its own change function). Looked
	-- up once per widget.
	local function marks_movable(health)
		if boss_marks.failed then
			if not mover_failed_warned then
				mover_failed_warned = true
				-- DMF formats the message (dmf/scripts/mods/dmf/modules/core/logging.lua:71-79), so the
				-- error goes in as an argument.
				mod:warning("Boss grudge marks could not be moved (%s); the top boss bars keep vanilla's name position",
					tostring(boss_marks.error))
			end

			return false
		end

		local ready = boss_mark_ready[health]

		if ready == nil then
			local passes = health.passes

			ready = false

			if type(passes) == "table" then
				for i = 1, #passes do
					local pass = passes[i]

					if type(pass) == "table" and pass.style_id == "text" then
						ready = pass.change_function == MARK_TRAMPOLINE

						break
					end
				end
			end

			boss_mark_ready[health] = ready
		end

		return ready
	end

	-- Applies `dy` to a mark style's offset y, from its base: vanilla's (or another mod's) value written
	-- since, or the value under Healthbars' own move (healthbars_y, the y Healthbars wrote, carrying
	-- healthbars_dy). dy 0 takes Healthbars' move off. Returns the y now, or nil without a style.
	local function move_mark(entry, dy)
		local offset = entry and entry.offset

		if not offset then
			return nil
		end

		local y = offset[2]
		local written = entry.healthbars_y

		if written ~= nil and y == written then
			local applied = entry.healthbars_dy

			-- Steady: nothing to do (the common case).
			if applied == dy then
				return y
			end

			-- The base under Healthbars' move.
			y = y - applied
		end

		if dy == 0 then
			if written ~= nil then
				offset[2] = y
				entry.healthbars_y, entry.healthbars_dy = nil, nil
			end

			return y
		end

		y = y + dy
		offset[2] = y
		entry.healthbars_y, entry.healthbars_dy = y, dy

		return y
	end

	-- The move that puts the first mark's visible top at clear_y or below: its base less its visible
	-- half, which is Literal Blight Marks' icon's half where it sized the line (its line box less the
	-- gap) and vanilla's label ink above its centre otherwise. Never upwards: 0 for a mark that is low
	-- enough. nil when the style holds no number.
	local function boss_marks_dy(style1, clear_y)
		local offset = style1 and style1.offset
		local base = offset and offset[2]

		if type(base) ~= "number" then
			return nil
		end

		local applied = style1.healthbars_dy

		if applied ~= nil and base == style1.healthbars_y then
			base = base - applied
		end

		local size = style1.size
		local half

		if size == nil then
			half = style1.font_size

			if type(half) ~= "number" then
				return nil
			end

			half = half * MARK_INK_ABOVE
		else
			half = size[2]

			if type(half) ~= "number" then
				return nil
			end

			half = (half - LBM_LINE_GAP) * 0.5
		end

		local dy = math_ceil(clear_y - (base - half))

		-- Also 0 for NaN.
		if dy > 0 then
			return dy
		end

		return 0
	end

	-- The mover, store.move: called by the trampoline from vanilla's draw of a top bar's health widget,
	-- on its name pass, which is drawn before the mark passes and Literal Blight Marks' icon passes
	-- after them (Literal Blight Marks.lua:139-175), so every style it moves draws moved in this draw.
	-- Vanilla sets style.parent just before the call (ui_widget.lua:422-426). It moves only a group the
	-- update hook put into the layout (content.healthbars_marks_under):
	-- * the name from vanilla's -48 (or a re-writer's) to NAME_Y_UNDER; any other value is a foreign
	--   writer's, and nothing is touched (the next update puts the bar into the fallback);
	-- * the marks and Literal Blight Marks' shown icons by one dy, from their bases (move_mark): vanilla
	--   writes a double bar's mark y in every update (hud_element_boss_health.lua:626-649), Literal
	--   Blight Marks every line's and icon's in its own hook on the update (Literal Blight
	--   Marks.lua:332-381, 383-437), and a HUDTweaker tweak in every HudElementBase.update; the draw
	--   comes after all of them, in any hook order, also on UIThrottle's frames without an update;
	-- * the bottom of Literal Blight Marks' non-empty lines, for bars 3-6 under them
	--   (content.healthbars_marks_bottom).
	-- The flags that the restore keys on are set before the write they record, so a mover that throws
	-- part way leaves a record the restore finds.
	move_boss_top = function(content, name)
		if content.healthbars_marks_under ~= true then
			return
		end

		local name_offset = name.offset
		local y = name_offset and name_offset[2]

		if y ~= NAME_Y_UNDER then
			if y ~= NAME_Y_VANILLA then
				return
			end

			if not content.healthbars_name_moved then
				content.healthbars_name_moved = true
			end

			name_offset[2] = NAME_Y_UNDER
		elseif not content.healthbars_name_moved then
			-- At +8, but not by Healthbars: a foreign writer's.
			return
		end

		local style = name.parent

		if style == nil then
			return
		end

		local ink = NAME_Y_UNDER + NAME_INK_PER_FONT * (name.font_size or 22)
		local first = style.grudge_mark_1
		local dy = boss_marks_dy(first, ink + MARK_GAP)

		if dy == nil then
			return
		end

		if not content.healthbars_marks_moved then
			content.healthbars_marks_moved = true
		end

		local lbm = first.size ~= nil
		local bottom = ink

		for i = 1, 3 do
			local text_id = MARK_TEXT_IDS[i]
			local text_style = style[text_id]
			local mark_y = move_mark(text_style, dy)
			local icon_style = style[MARK_ICON_IDS[i]]

			-- An icon moves only while it shows, and a hidden one goes back to its base: Literal Blight
			-- Marks writes an icon's y only when it shows it (Literal Blight Marks.lua:216-239, 372-379),
			-- and a write equal to the y a move left on a hidden icon would read as no write (move_mark),
			-- so for one draw the icon would be moved from its old base instead of its new one (a double
			-- bar's first icon, moved 11 from 0 without lines, then written at 11: drawn at 30, not 41).
			if icon_style ~= nil then
				move_mark(icon_style, content[MARK_SHOW_IDS[i]] and dy or 0)
			end

			-- Literal Blight Marks writes a line's size only for lines up to its count (Literal Blight
			-- Marks.lua:352-379); an empty one draws nothing and does not count.
			if lbm and mark_y and content[text_id] ~= "" then
				local box = text_style.size

				if box then
					local line_bottom = mark_y + (box[2] - LBM_LINE_GAP) * 0.5

					if line_bottom > bottom then
						bottom = line_bottom
					end
				end
			end
		end

		if lbm and content.healthbars_marks_bottom ~= bottom then
			content.healthbars_marks_bottom = bottom
		end
	end

	-- Takes the mover's move off a group's marks and icons, and its records. From the update hook and
	-- the teardown, never from the draw.
	local function restore_boss_marks(content, style)
		if style then
			for i = 1, 3 do
				move_mark(style[MARK_TEXT_IDS[i]], 0)
				move_mark(style[MARK_ICON_IDS[i]], 0)
			end
		end

		content.healthbars_marks_moved = nil
		content.healthbars_marks_bottom = nil
	end

	-- The name back at vanilla's -48 if it is where the mover put it.
	local function restore_boss_name(health)
		local name = health.style and health.style.text
		local name_offset = name and name.offset

		if name_offset and name_offset[2] == NAME_Y_UNDER then
			name_offset[2] = NAME_Y_VANILLA
		end

		health.content.healthbars_name_moved = nil
	end

	-- A top bar's health widget as vanilla left it: the name and the marks back, no record left.
	restore_boss_top_group = function(health)
		local content = health.content

		if not content then
			return
		end

		if content.healthbars_name_moved then
			restore_boss_name(health)
		end

		if content.healthbars_marks_moved then
			restore_boss_marks(content, health.style)
		end

		if content.healthbars_marks_under ~= nil then
			content.healthbars_marks_under = nil
		end
	end

	-- Whether a target's bar shows a Toughness bar, vanilla's own test (hud_element_boss_health.lua:171,
	-- 324-328; the extensions are set at the boss's init, boss_extension.lua:27-31, 226-228), computed
	-- once per target. Not the toughness widget's visible flag: vanilla clears it when the boss's health
	-- dies while its bar is still drawn (:374-380), which would move the rows in the death animation.
	-- Vanilla asks the boss extension only while the boss's health is alive (:275-277, 312, 325); this
	-- asks it at any time, so it skips an extension that is gone: a target that never ended (its boss
	-- started itself again from the queue in its own end event, :219-224, fired from its destroy,
	-- boss_extension.lua:101-102) keeps an extension that class.lua's delete left raising on any read
	-- of a method (scripts/foundation/utilities/class.lua:5-11, 86-94). Vanilla draws such a bar
	-- without a Toughness bar.
	local function boss_toughness_bar(target)
		local has = target.healthbars_toughness_bar

		if has == nil then
			local boss_extension = target.boss_extension

			if boss_extension and rawget(boss_extension, "__deleted") then
				has = false
			else
				has = target.toughness_extension and
					not (boss_extension and boss_extension:boss_is_depleted_interrupter()) and true or false
			end
			target.healthbars_toughness_bar = has
		end

		return has
	end

	-- Whether another mod drew a bar below the top line: a group of bar 3 or later on the top bars'
	-- node with a widget offset y above 0, lower on the screen (Recolor Boss Health Bars' lower lines,
	-- RecolorBossHealthBars.lua:292-374; Literal Blight Marks' second row, Literal Blight
	-- Marks.lua:17-18, 242-249, 433). Vanilla's bars 3-6 are on their own node. Empty with 1-2 bars.
	boss_lower_line = function(widget_groups, num_bars)
		for i = 3, num_bars do
			local widget_group = widget_groups[i + 1]
			local health = widget_group and widget_group.health

			-- The node first: vanilla's bars 3-6 fail it without a read of their offset.
			if health and health.scenegraph_id == "health_bar" then
				local offset = health.offset

				if offset and offset[2] > 0 then
					return true
				end
			end
		end

		return false
	end

	-- A drawn group's layout on the top line, decided in every update: the row key for its indicator
	-- widget (false or ROW_LIFT when its name and marks go under the bar, nil otherwise) and the top of
	-- the rows it reserves relative to the bars' centre (nil off the top line or with the indicators
	-- off). The name and the marks go under the bar while all of these hold: the indicators shown with
	-- a kind enabled (under_on); the group on the top bars' node at offset y 0 and no lower line
	-- (another mod's line below would meet the moved names); its indicator widget Healthbars' copy of
	-- the static definition there; its name at vanilla's -48, or at NAME_Y_UNDER by the mover's record;
	-- and its name pass carrying the trampoline. Otherwise anything moved is put back here, at update
	-- time: move_mark puts back every mark and icon still at the y the mover wrote (a double bar's
	-- slots beyond vanilla's count, any slot of a dying boss, the single bar's), and only drops the
	-- record where vanilla or another mod rewrote it (vanilla writes a double bar's marks up to its
	-- count while the boss's health is alive, hud_element_boss_health.lua:277-284, 631-647). A frame
	-- that draws before the next update draws the name at -48 already, as the mover leaves a group
	-- without healthbars_marks_under alone.
	boss_top_mode = function(widget_group, widget, target, under_on, lower, two_rows)
		local health = widget_group.health

		if not health then
			return nil, nil
		end

		local content = health.content

		if health.scenegraph_id ~= "health_bar" then
			-- Bars 3-6. Should a group with a moved name have been moved there, it is put back.
			if content.healthbars_name_moved then
				restore_boss_name(health)
			end

			if content.healthbars_marks_moved then
				restore_boss_marks(content, health.style)
			end

			if content.healthbars_marks_under then
				content.healthbars_marks_under = nil
			end

			return nil, nil
		end

		local offset = health.offset
		local top = offset ~= nil and offset[2] == 0
		local name = health.style.text
		local name_offset = name and name.offset
		local name_y = name_offset and name_offset[2]

		if under_on and top and not lower and widget ~= nil and widget.content.healthbars_dynamic ~= true and
			widget.scenegraph_id == "health_bar" and widget.offset[2] == 0 and
			(name_y == NAME_Y_VANILLA or name_y == NAME_Y_UNDER and content.healthbars_name_moved) and
			marks_movable(health) then
			-- The mover writes the name and the marks at draw time; this only decides.
			if content.healthbars_marks_under ~= true then
				content.healthbars_marks_under = true
			end

			if boss_toughness_bar(target) then
				return ROW_LIFT, two_rows and TOP_REL_TWO_LIFT or TOP_REL_ONE_LIFT
			end

			return false, two_rows and TOP_REL_TWO or TOP_REL_ONE
		end

		if content.healthbars_name_moved then
			restore_boss_name(health)
		end

		if content.healthbars_marks_under then
			content.healthbars_marks_under = nil
		end

		if content.healthbars_marks_moved then
			restore_boss_marks(content, health.style)
		end

		if under_on and top then
			return nil, TOP_REL_FALLBACK
		end

		return nil, nil
	end

	-- What one top bar needs from a bar of 3-6 under it: the push that puts that bar's upper row
	-- BARS34_MARGIN below the top bar's lowest ink. `marks`: the top bar's target's num_grudge_marks,
	-- vanilla's own count (0 from the target's start, at most 3, hud_element_boss_health.lua:169, 282).
	-- * In the fallback (not `under`): BOSS_MARK_PUSH below vanilla's marks, none without marks.
	-- * With Literal Blight Marks' lines, the mover's recorded bottom of them (a frame late when they
	--   change).
	-- * Otherwise below the moved name, or the last of vanilla's marks under it.
	top_group_need = function(widget_group, marks, under)
		if not under then
			return marks and marks ~= 0 and BOSS_MARK_PUSH[marks < 3 and marks or 3] or 0
		end

		local health = widget_group.health
		local first = health.style.grudge_mark_1
		local bottom = health.content.healthbars_marks_bottom

		if first and first.size ~= nil and type(bottom) == "number" then
			return math_ceil(bottom + BARS34_MARGIN - BARS34_ROW_TOP)
		end

		if marks and marks > 0 then
			return UNDER_MARK_PUSH[marks < 3 and marks or 3]
		end

		return UNDER_MARK_PUSH[0]
	end

	-- The record of a boss element: the push of the HUD (the nodes' moves, their timing and what was
	-- written) and the layout state the update hook keeps per element (under, top_rel). Made at the
	-- element's first active update. HUD elements are all made before any update (ui_hud.lua:56,
	-- 208-212), so the siblings it caches are all there. Kept outside the element: UIThrottle scans an
	-- element's fields when it wraps the element and at its first update (UIThrottle.lua:182-207,
	-- 602, 693-698).
	-- * health_bar_y, extra_y, center: the nodes' y in the element's scenegraph definition and the top
	--   bars' centre (hud_element_base.lua:10-11; hud_element_boss_health_definitions.lua:86-124);
	--   without them the record is blocked: it never moves a node;
	-- * compass, progress, banner: the HUD's elements of those classes, false without (only the
	--   expedition game mode's HUD has the compass, hud_elements_player.lua:129-142; only the spectator
	--   HUD the banner); visible: the HUD's _currently_visible_elements (ui_hud.lua:20, 41, 263-306);
	--   the HUD is the element's _parent (hud_element_base.lua:13);
	-- * applied (the push on the nodes now), target, from, ease, duration, fall, last_t, scale.
	-- A record of an older version (`old`) is replaced, keeping what it applied, so the new one can
	-- undo it.
	local function new_boss_push_record(self, old)
		local definitions = self._definitions
		local scenegraph_definition = type(definitions) == "table" and definitions.scenegraph_definition
		local blocked, health_bar_y, extra_y, center = true, nil, nil, nil

		if type(scenegraph_definition) == "table" then
			local background = scenegraph_definition.background
			local health_bar = scenegraph_definition.health_bar
			local extra = scenegraph_definition.extra_anchor_center
			local background_position = type(background) == "table" and background.position
			local background_size = type(background) == "table" and background.size
			local health_bar_position = type(health_bar) == "table" and health_bar.position
			local extra_position = type(extra) == "table" and extra.position

			if type(background_position) == "table" and type(background_position[2]) == "number" and
				type(background_size) == "table" and type(background_size[2]) == "number" and
				type(health_bar_position) == "table" and type(health_bar_position[2]) == "number" then
				health_bar_y = health_bar_position[2]
				center = background_position[2] + background_size[2] * 0.5 + health_bar_y
				extra_y = type(extra_position) == "table" and type(extra_position[2]) == "number" and
					extra_position[2] or nil
				blocked = false
			end
		end

		local parent = rawget(self, "_parent")
		local elements = type(parent) == "table" and rawget(parent, "_elements")
		local visible = type(parent) == "table" and rawget(parent, "_currently_visible_elements")

		if type(elements) ~= "table" then
			elements = nil
		end

		local record = setmetatable({
			version = RECORD_VERSION,
			applied = old and old.applied or 0,
			target = 0,
			from = 0,
			ease = 0,
			duration = EASE_DOWN,
			fall = 0,
			last_t = nil,
			scale = old and old.scale or nil,
			blocked = blocked,
			under = old and old.under or false,
			top_rel = nil,
			health_bar_y = health_bar_y,
			extra_y = extra_y,
			center = center,
			compass = elements and elements.HudElementPlayerCompass or false,
			progress = elements and elements.HudElementObjectiveProgressBar or false,
			banner = elements and elements.HudElementSpectatorText or false,
			visible = type(visible) == "table" and visible or false,
		}, RECORD_META)

		boss_push_records[self] = record

		return record
	end

	-- The record of a boss element, made at its first active update (new_boss_push_record).
	boss_push_record = function(self)
		local record = boss_push_records[self]

		if record ~= nil and record.version == RECORD_VERSION then
			return record
		end

		return new_boss_push_record(self, record)
	end

	-- The lowest bottom of the occupants over the boss bars now (0 for none), in the boss element's
	-- units. The common case first: in a mission without the compass or the banner both are false,
	-- and the progress bar is inactive.
	-- * The compass while it shows (_show_compass, hud_element_player_compass.lua:303-314, 347) and is
	--   visible in the HUD: the boss element is visible when the player is dead and the compass is not
	--   (hud_elements_player.lua:42-47, 134-138), and _show_compass keeps its last value meanwhile.
	-- * The banner whenever the spectator HUD has it, without a visibility check: holding the
	--   communication wheel hides the banner and not the boss bars (hud_elements_spectator.lua:22-54),
	--   which would move the boss HUD up and back for a banner that returns at once. Its units have no
	--   HUD scale: RESOLUTION_LOOKUP.scale over the render scale converts them (ui_hud.lua:317-324).
	-- * The progress bar while it is active (hud_element_objective_progress_bar.lua:76-110, 178-180).
	-- UIHud updates its elements in an order its unstable sort leaves open (ui_hud.lua:12-14, 54), so
	-- a flag can be a frame old.
	-- A new HUD's compass (a HUD made again after a rescue or by another mod) has no _show_compass until
	-- its first update, which can come after the boss element's first update in the same frame. Read as
	-- hidden, that frame would put the boss HUD at its place and the next ease it down over the compass
	-- (seen in the game after a rescue). Until the compass has decided, Healthbars decides as its first
	-- update will: the game mode's navigation handler, shown while that is active or when there is none
	-- (hud_element_player_compass.lua:303-314, 319-331, 347). The compass exists in Expeditions only
	-- (hud_elements_player.lua:129-142), whose game mode has the handler. Visibility is decided before
	-- any element updates (ui_hud.lua:351), so it needs no such care.
	local function compass_first_show()
		local state = Managers.state
		local game_mode_manager = state and state.game_mode
		local game_mode = game_mode_manager and game_mode_manager:game_mode()

		if game_mode == nil then
			return false
		end

		local get_navigation_handler = game_mode.get_navigation_handler
		local navigation_handler = get_navigation_handler and get_navigation_handler(game_mode)

		if navigation_handler and navigation_handler.is_active then
			return navigation_handler:is_active() == true
		end

		return true
	end

	local function boss_occupant_bottom(record, render_settings)
		local bottom = 0
		local visible = record.visible
		local compass = record.compass

		if compass then
			local show = compass._show_compass

			if show == nil then
				show = compass_first_show()
			end

			if show == true and (not visible or visible.HudElementPlayerCompass == true) then
				bottom = COMPASS_BOTTOM
			end
		end

		local banner = record.banner

		if banner then
			local lookup = rawget(_G, "RESOLUTION_LOOKUP")
			local scale = render_settings and render_settings.scale

			if scale and scale > 0 then
				local banner_bottom = BANNER_BOTTOM * (lookup and lookup.scale or 1) / scale

				if banner_bottom > bottom then
					bottom = banner_bottom
				end
			end
		end

		local progress = record.progress

		if progress and progress._is_active == true and bottom < PROGRESS_BOTTOM then
			bottom = PROGRESS_BOTTOM
		end

		return bottom
	end

	-- The game's scenegraph module, required at its first use in a load (a restore can be the first).
	local UIScenegraph

	local function get_scenegraph()
		local scenegraph_module = UIScenegraph

		if scenegraph_module == nil then
			scenegraph_module = require("scripts/managers/ui/ui_scenegraph")
			UIScenegraph = scenegraph_module
		end

		return scenegraph_module
	end

	local push_blocked_logged = false

	-- Another writer moved one of the nodes: Healthbars takes its own push off once, as a delta (for a
	-- writer that added its own move after Healthbars', the node ends at its definition plus that
	-- move), and never moves this element's nodes again. Vanilla never writes them
	-- (hud_element_boss_health.lua:1-664), and the scenegraph is built once, at the element's init
	-- (hud_element_base.lua:15).
	local function block_boss_push(record, scenegraph, health_bar_position, extra_position, scale)
		local applied = record.applied
		local wrote = false

		if applied ~= 0 then
			if health_bar_position and type(health_bar_position[2]) == "number" then
				health_bar_position[2] = health_bar_position[2] - applied
				wrote = true
			end

			if extra_position and record.extra_y and type(extra_position[2]) == "number" then
				extra_position[2] = extra_position[2] - applied
				wrote = true
			end

			if wrote then
				get_scenegraph().update_scenegraph(scenegraph, scale or record.scale)
			end
		end

		record.blocked, record.applied, record.target, record.fall = true, 0, 0, 0

		if not push_blocked_logged then
			push_blocked_logged = true
			mod:info("Another mod moves the boss health bars; Healthbars no longer moves them in that HUD")
		end
	end

	-- Moves both nodes, health_bar (the top bars, their names and marks and everything on them) and
	-- extra_anchor_center (bars 3-6), to their definition's y plus `push`, written absolute so no
	-- rounding builds up; only while each holds what Healthbars last wrote (else block_boss_push). A
	-- node's position is its local_position (ui_scenegraph.lua:47-48, 71); the scenegraph is strict
	-- (ui_scenegraph.lua:116), so its nodes are read raw. The scenegraph is computed again at once, as
	-- vanilla's own recompute does (hud_element_base.lua:214-219), at the update's render scale, the
	-- HUD scale (ui_hud.lua:317-324, 380-390): vanilla's update recomputes only on its
	-- _update_scenegraph flag (hud_element_base.lua:132-134), so the move would otherwise not show.
	local function set_boss_push(self, record, push, render_settings)
		local applied = record.applied

		if push == applied then
			return
		end

		local scenegraph = self._ui_scenegraph
		local health_bar = type(scenegraph) == "table" and rawget(scenegraph, "health_bar")
		local health_bar_position = health_bar and health_bar.position
		local extra = type(scenegraph) == "table" and rawget(scenegraph, "extra_anchor_center")
		local extra_position = extra and extra.position
		local extra_y = record.extra_y
		local scale = render_settings and render_settings.scale

		if not health_bar_position or health_bar_position[2] ~= record.health_bar_y + applied or
			extra_position and extra_y and extra_position[2] ~= extra_y + applied then
			return block_boss_push(record, scenegraph, health_bar_position, extra_position, scale)
		end

		health_bar_position[2] = record.health_bar_y + push

		if extra_position and extra_y then
			extra_position[2] = extra_y + push
		end

		record.applied = push
		record.scale = scale
		get_scenegraph().update_scenegraph(scenegraph, scale)
	end

	-- The move of the boss HUD, once per update after the bars: `top_rel`, the top of the rows the top
	-- line reserves (nil with none), against the occupants' bottom gives the push it needs. A larger
	-- need starts at once and eases down over EASE_DOWN; a smaller one waits FALL_DELAY (the wait
	-- starts again whenever the need is back) and eases up over EASE_UP; smoothstep. dt is the update's
	-- own, which UIThrottle sums over the frames it skips (UIThrottle.lua:71-96, 209-213, 245-247), so
	-- the timing is real time at any rate. Its bypass (chat, the cursor, a view, its toggle key) and
	-- its rate 0 drop that sum instead and run the update with the frame's dt alone, after setting its
	-- timer's fps to false (pacing_reset, UIThrottle.lua:66-69, 234-243): in such an update the time
	-- since the last update stands for dt. The HUD's t is the main timer, which advances with dt
	-- (state_game.lua:375-383, 513; ui_manager.lua:1155-1161).
	update_boss_push = function(self, record, dt, t, render_settings, top_rel)
		local want = 0

		if top_rel ~= nil and not record.blocked then
			local bottom = boss_occupant_bottom(record, render_settings)

			if bottom > 0 then
				want = math_ceil(bottom + OCCUPANT_MARGIN - (record.center + top_rel))

				if want < 0 then
					want = 0
				elseif want > PUSH_MAX then
					want = PUSH_MAX
				end
			end
		end

		local last_t = record.last_t

		record.last_t = t

		local last_rel = record.top_rel

		if top_rel ~= last_rel then
			record.top_rel = top_rel
		end

		local target = record.target

		-- Steady, the common case.
		if want == target and record.applied == target then
			if record.fall ~= 0 then
				record.fall = 0
			end

			return
		end

		-- UIThrottle's bypass or rate 0 (see above): the time it dropped is its own gap, not a missed
		-- update. Read only here, off the steady path; without UIThrottle the field is nil.
		if t ~= nil and last_t ~= nil then
			local throttle = rawget(self, "_ui_throttle_timer")

			if type(throttle) == "table" and throttle.fps == false then
				dt = t - last_t
			end
		end

		-- The move snaps:
		-- * off (the indicators or every kind off): at once, vanilla's look;
		-- * at the element's first update, or without a time (direct calls);
		-- * after missed updates: time between two updates that this update's dt does not cover. The
		--   hook returns before the record while the element is inactive, so an encounter's first
		--   frame after a pause snaps, and so does the HUD after being hidden (the Tab overlay, a
		--   view); UIThrottle's gaps never snap (its summed dt, or the time since the last update in
		--   its bypass, which steps the move through a hidden period before a bypass update instead
		--   of snapping it), and a hitch is one long dt;
		-- * when rows are newly reserved on the top line (none before, or higher: a captain's bar
		--   joining, a kind enabled), whose bar appears at once, and the push must grow past the
		--   applied one. Rows freed take the normal fall, and so does a push that shrinks meanwhile (a
		--   fall waiting or an ease up goes on).
		if top_rel == nil or t == nil or last_t == nil or t - last_t - dt > SNAP_EPS or last_rel == nil or
			top_rel < last_rel and want > record.applied then
			record.target, record.fall = want, 0

			return set_boss_push(self, record, want, render_settings)
		end

		if want > target then
			record.target, record.fall, record.from, record.ease = want, 0, record.applied, 0
			-- Down (the push growing) over EASE_DOWN; a want above a falling target and still below the
			-- applied push moves the HUD up, so it takes EASE_UP.
			record.duration = want > record.applied and EASE_DOWN or EASE_UP
		elseif want < target then
			local fall = record.fall + dt

			if fall < FALL_DELAY then
				record.fall = fall
			else
				record.target, record.fall, record.from, record.ease = want, 0, record.applied, 0
				record.duration = want > record.applied and EASE_DOWN or EASE_UP
			end
		elseif record.fall ~= 0 then
			record.fall = 0
		end

		target = record.target

		if record.applied == target then
			return
		end

		local ease = record.ease + dt

		record.ease = ease

		local from = record.from
		local f = ease / record.duration

		if f >= 1 then
			return set_boss_push(self, record, target, render_settings)
		end

		return set_boss_push(self, record, from + (target - from) * f * f * (3 - 2 * f), render_settings)
	end

	-- The nodes back at their definition's y, and the record ready to decide afresh at the element's
	-- next active update. Through block_boss_push on a node another writer moved. Vanilla's own flag
	-- makes its next update compute the scenegraph again at the live scale
	-- (hud_element_base.lua:132-134, 214-220).
	restore_boss_push = function(element)
		local record = boss_push_records[element]

		if record == nil then
			return
		end

		record.last_t, record.top_rel, record.under = nil, nil, false

		local applied = record.applied

		if applied ~= 0 then
			local scenegraph = element._ui_scenegraph
			local health_bar = type(scenegraph) == "table" and rawget(scenegraph, "health_bar")
			local health_bar_position = health_bar and health_bar.position
			local extra = type(scenegraph) == "table" and rawget(scenegraph, "extra_anchor_center")
			local extra_position = extra and extra.position
			local extra_y = record.extra_y

			if not health_bar_position or health_bar_position[2] ~= record.health_bar_y + applied or
				extra_position and extra_y and extra_position[2] ~= extra_y + applied then
				block_boss_push(record, scenegraph, health_bar_position, extra_position, nil)
			else
				health_bar_position[2] = record.health_bar_y

				if extra_position and extra_y then
					extra_position[2] = extra_y
				end

				get_scenegraph().update_scenegraph(scenegraph, record.scale)
			end

			element._update_scenegraph = true
		end

		record.applied, record.target, record.fall = 0, 0, 0
	end

	-- For the in-game harness (tests/Healthbars/bench).
	mod._boss_push_records = boss_push_records
	mod._boss_occupant_bottom = boss_occupant_bottom

	-- This load's mover: set here, as the tests and the bench never call on_enabled, and again in
	-- mod.on_enabled; the teardown takes it away.
	boss_marks.move, boss_marks.failed, boss_marks.error = move_boss_top, nil, nil
end

local function hide_boss_indicators_of(boss_health)
	local widget_groups = usable_element(boss_health) and boss_health._widget_groups
	local hide_indicator = MarkerTemplate.hide_vanilla_boss_indicator

	if not widget_groups or not hide_indicator then
		return
	end

	for i = 1, #widget_groups do
		local widget_group = widget_groups[i]
		local widget = widget_group and boss_indicator_of(widget_group)

		if widget then
			hide_indicator(widget)
			place_boss_indicator(widget_group, widget)
		end

		-- Vanilla's bars back where vanilla put them.
		if widget_group and boss_pushed_groups[widget_group] then
			push_boss_group(widget_group, 0)
		end

		-- A top bar's name and marks back where vanilla put them, drawn now or not.
		if widget_group and widget_group.health then
			restore_boss_top_group(widget_group.health)
		end
	end

	-- The boss HUD's nodes back at their definition's place.
	restore_boss_push(boss_health)
end

-- The live HUDs: the player's own and, while spectating, the spectator HUD.
local function hud_elements(element_name)
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()
	local spectator_hud = ui_manager and rawget(ui_manager, "_spectator_hud")

	return hud and hud:element(element_name), spectator_hud and spectator_hud:element(element_name)
end

local function hide_existing_boss_indicators()
	local own, spectator = hud_elements("HudElementBossHealth")

	hide_boss_indicators_of(own)
	hide_boss_indicators_of(spectator)

	local tracked = mod._boss_health_element

	if tracked ~= own and tracked ~= spectator then
		hide_boss_indicators_of(tracked)
	end
end

local function register_world_marker_template(world_markers)
	local marker_templates = world_markers and world_markers._marker_templates

	if not marker_templates then
		return false
	end

	marker_templates[MarkerTemplate.name] = MarkerTemplate
	mod._world_markers = world_markers

	return true
end

-- The world-marker renderer's part of the teardown: the custom markers and the template go from the
-- HUDs' world-marker elements. With `restore_vanilla_bars`, Psykhanium enemies that had a Healthbars
-- marker get the vanilla healthbar back.
local function teardown_markers(restore_vanilla_bars)
	local own, spectator = hud_elements("HudElementWorldMarkers")
	local tracked = mod._world_markers
	local elements = { own, spectator }
	local restore = restore_vanilla_bars and is_psykhanium()
	local health_alive = rawget(_G, "HEALTH_ALIVE")

	if tracked ~= own and tracked ~= spectator then
		elements[#elements + 1] = tracked
	end

	for i = 1, 3 do
		local world_markers = elements[i]

		if usable_element(world_markers) then
			local removed_units = restore and {} or nil

			remove_custom_healthbar_markers(world_markers, removed_units)

			local marker_templates = world_markers._marker_templates

			if marker_templates and marker_templates[MarkerTemplate.name] == MarkerTemplate then
				marker_templates[MarkerTemplate.name] = nil
			end

			if removed_units and #removed_units > 0 and health_alive then
				local vanilla_markers = world_markers._markers_by_type and world_markers._markers_by_type.damage_indicator
				local has_vanilla_marker = {}

				for j = 1, vanilla_markers and #vanilla_markers or 0 do
					has_vanilla_marker[vanilla_markers[j].unit] = true
				end

				for j = 1, #removed_units do
					local unit = removed_units[j]

					if health_alive[unit] and not has_vanilla_marker[unit] then
						add_vanilla_damage_indicator(world_markers, unit)
					end
				end
			end
		end
	end
end

-- Path R's part. DMF removes its element before it disables or reloads the mod, which detaches the
-- runtime (custom_hud_elements.lua:40-86; toggling.lua:19-21; dmf_loader.lua:89-92); detaching here
-- too leaves an element DMF lost track of doing nothing. Path R keeps no world markers to find the
-- units by, so with `restore_vanilla_bars` every live Psykhanium enemy of a breed Healthbars draws
-- that has no vanilla bar gets it back, found through the health system.
local function teardown_r(restore_vanilla_bars)
	runtime.detach(runtime.attached)
	runtime.listen_hud(false)

	if not restore_vanilla_bars or not is_psykhanium() then
		return
	end

	local world_markers = current_world_markers()

	if not world_markers and usable_element(mod._world_markers) then
		world_markers = mod._world_markers
	end

	local extension_manager = Managers.state and Managers.state.extension
	local health_system = extension_manager and extension_manager:system("health_system")

	if not world_markers or not health_system then
		return
	end

	local vanilla_markers = world_markers._markers_by_type and world_markers._markers_by_type.damage_indicator
	local has_vanilla_marker = {}

	for i = 1, vanilla_markers and #vanilla_markers or 0 do
		has_vanilla_marker[vanilla_markers[i].unit] = true
	end

	local behavior = current_psykhanium_behavior()

	visit_live_health_units(health_system, function(unit)
		if has_vanilla_marker[unit] or not should_enable_marker(unit, behavior) then
			return false
		end

		add_vanilla_damage_indicator(world_markers, unit)

		return true
	end)
end

-- Removes Healthbars from the HUDs and from animation_events. Used when the mod is disabled and
-- before a mod reload, so the old instance leaves no markers, template, element, indicators or
-- callbacks behind for the new one (or for a disabled mod).
-- With `restore_vanilla_bars`, Psykhanium enemies that had a Healthbars bar get the vanilla
-- healthbar back, which Healthbars kept them from having. A reload doesn't need that: the new
-- instance takes them over again.
local function teardown(restore_vanilla_bars)
	teardown_markers(restore_vanilla_bars)
	teardown_r(restore_vanilla_bars and mod._renderer == "r")

	mod._world_markers = nil
	reset_unit_caches()
	unregister_animation_events_definitions(get_mod("animation_events"))
	hide_existing_boss_indicators()
	mod._boss_health_element = nil
	-- The name pass's trampoline stays in vanilla's definitions (it persists through hook_require, as
	-- the indicator definitions do) and does nothing without a mover.
	boss_marks.move = nil
end

local function setting_requires_marker_resync(setting_id)
	if setting_id == "only_active_in_psykhanium" or setting_id == "psykhanium_healthbar_behavior" or
		enemy_enabled_setting_ids[setting_id] then
		return true
	end

	return false
end

migrate_enemy_feature_settings()
cache_breed_features()
mod._healthbar_breed_features = breed_features_by_breed
current_psykhanium_behavior()

local function on_stagger_enter(_self, unit, _breed, _blackboard, scratchpad)
	local stagger_time = scratchpad and scratchpad.stagger_time

	if unit and stagger_feature_enabled() and type(stagger_time) == "number" then
		mod._stagger_end_times[unit] = stagger_time
	end
end

local function on_stagger_leave(_self, unit)
	if unit then
		mod._stagger_end_times[unit] = nil
		clear_estimated_stagger(unit)
	end
end

local function on_attack_result(_self, _damage_profile, attacked_unit, _attacking_unit, _attack_direction,
	_hit_world_position, hit_weakspot, damage, _attack_result, _attack_type, _damage_efficiency, is_critical_strike)
	if attacked_unit and damage > 0 and mod._custom_marker_units[attacked_unit] then
		local hit_time = Managers.time:time("gameplay")
		local same_frame = mod._last_hit_time[attacked_unit] == hit_time

		mod._last_hit_time[attacked_unit] = hit_time
		mod._last_hit_weakspot[attacked_unit] = hit_weakspot == true
		mod._last_hit_was_critical[attacked_unit] =
			same_frame and mod._last_hit_was_critical[attacked_unit] == true or is_critical_strike == true
	end
end

-- Attack reports give a client's damage numbers their weakspot and critical colours. The host
-- reads both from the health extension (HealthbarMarker's update_function, last_damaging_unit),
-- and the armour-type info label gains nothing: a client's hit zone is never set
-- (scripts/extension_systems/health/husk_health_extension.lua:105-118, set only by the server)
-- and the label's default zone is the same "center_mass". Path R reads the attack reports from
-- the manager's own ring and keeps the same colours there (HealthbarsRecords.lua, on_report), so
-- it needs no hook.
local function attack_report_hook_needed()
	if mod._renderer ~= "markers" then
		return false
	end

	if mod:get("show_damage_numbers") ~= true then
		return false
	end

	local game_session = Managers.state and Managers.state.game_session

	if game_session and game_session:is_server() then
		return false
	end

	for _, features in pairs(breed_features_by_breed) do
		if features.enabled and features.show_damage_numbers then
			return true
		end
	end

	return false
end

-- Hooks that only some features need. Every call through a DMF hook costs a dispatch and an
-- allocation, and DMF can't remove a hook, so each is registered the first time its feature is
-- on and then switched with it. `active` mirrors DMF's own state for the hook.
local OPTIONAL_HOOKS = {
	{
		needed = attack_report_hook_needed,
		targets = { { "AttackReportManager", "add_attack_result", on_attack_result } },
	},
	{
		needed = stagger_feature_enabled,
		targets = { { "BtStaggerAction", "enter", on_stagger_enter }, { "BtStaggerAction", "leave", on_stagger_leave } },
	},
}

local function sync_optional_hooks()
	local mod_enabled = mod:is_enabled()

	for i = 1, #OPTIONAL_HOOKS do
		local optional_hook = OPTIONAL_HOOKS[i]
		local needed = mod_enabled and optional_hook.needed() == true
		local targets = optional_hook.targets

		if needed and not optional_hook.registered then
			for j = 1, #targets do
				local target = targets[j]

				mod:hook_safe(target[1], target[2], target[3])
			end

			optional_hook.registered = true
			optional_hook.active = true
		elseif optional_hook.registered and optional_hook.active ~= needed then
			for j = 1, #targets do
				local target = targets[j]

				if needed then
					mod:hook_enable(target[1], target[2])
				else
					mod:hook_disable(target[1], target[2])
				end
			end

			optional_hook.active = needed
		end
	end
end

-- DMF switches all of the mod's hooks when it enables or disables the mod.
local function set_optional_hooks_active(active)
	for i = 1, #OPTIONAL_HOOKS do
		local optional_hook = OPTIONAL_HOOKS[i]

		if optional_hook.registered then
			optional_hook.active = active
		end
	end
end

mod.on_setting_changed = function(setting_id)
	MarkerTemplate.on_settings_changed()
	refresh_cached_settings()
	cache_breed_features()
	refresh_colors()
	current_psykhanium_behavior()

	if not mod:is_enabled() then
		return
	end

	if mod._renderer == "r" then
		runtime.refresh_cfg()
	end

	sync_optional_hooks()

	if setting_id == "stagger" then
		mod._stagger_end_times = new_marker_cache()
		mod._estimated_stagger_start_times = new_marker_cache()
		mod._estimated_stagger_states = new_marker_cache()
		sync_animation_events()
	end

	if setting_id == "show_vanilla_boss_bar_indicators" then
		if mod:get("show_vanilla_boss_bar_indicators") ~= true then
			hide_existing_boss_indicators()
		end

		return
	end

	if setting_id == "only_active_in_psykhanium" and mod._inactive_outside_psykhanium then
		hide_existing_boss_indicators()
	end

	if setting_requires_marker_resync(setting_id) then
		resync_existing_healthbars()
	end
end

-- DMF disables the mod's hooks before this (dmf/scripts/mods/dmf/modules/core/toggling.lua:19-21),
-- so the vanilla healthbars handed back here are not blocked by Healthbars' own hook.
mod.on_disabled = function()
	set_optional_hooks_active(false)
	teardown(true)
end

-- DMF calls this before a mod reload (exit_game false) and when the game closes (true). On
-- exit the HUDs are destroyed anyway.
mod.on_unload = function(exit_game)
	if not exit_game then
		teardown(false)
	end
end

-- DMF injects the mod's HUD elements before this (toggling.lua:12-17), so where a mission's player
-- HUD exists Path R's element is already attached when it runs. At a game start there is no HUD yet:
-- the HUD-created check registered here sees the first one, whose element attaches and scans the
-- enemies itself. On a reload the world-marker element is tracked in both renderers, so the resync
-- can reconcile the Psykhanium's vanilla bars.
mod.on_enabled = function()
	-- The top bars' mover back (the teardown took it away), unless it failed in this load.
	boss_marks.move = not boss_marks.failed and move_boss_top or nil
	MarkerTemplate.on_settings_changed()
	refresh_cached_settings()
	current_psykhanium_behavior()
	set_optional_hooks_active(true)
	sync_optional_hooks()
	sync_animation_events()

	local world_markers = current_world_markers()

	track_world_markers(world_markers)

	if mod._renderer == "r" then
		runtime.listen_hud(true)
		resync_existing_healthbars()
	elseif register_world_marker_template(world_markers) then
		current_psykhanium_behavior()
		resync_existing_healthbars()
	end
end

-- DMF applies every default with the usual notification before this
-- (dmf/scripts/mods/dmf/modules/ui/options/dmf_options_view.lua:355-376), so only the marker's
-- cache needs a reset here.
mod.on_settings_reset = function()
	MarkerTemplate.on_settings_changed()

	if mod._renderer == "r" then
		runtime.refresh_cfg()
	end
end

-- Settings changed without a notification are picked up at the next game state at the latest.
mod.on_game_state_changed = function()
	MarkerTemplate.on_settings_changed()
	refresh_cached_settings()

	if mod._renderer == "r" then
		runtime.refresh_cfg()
	end
end

-- Runs before Path R's element is created in the same HUD (it is added after the game's elements,
-- custom_hud_elements.lua:218-232), so Path R's part of the resync finds nothing attached yet; the
-- element's attach scans the enemies itself.
mod:hook_safe("HudElementWorldMarkers", "init", function(self)
	track_world_markers(self)

	if mod._renderer == "markers" then
		register_world_marker_template(self)
	end

	reset_unit_caches()
	current_psykhanium_behavior()
	-- Entering or leaving the Psykhanium changes what its full debug display needs.
	sync_optional_hooks()
	resync_existing_healthbars()
end)

-- Element references must not outlive their HUD.
mod:hook_safe("HudElementWorldMarkers", "destroy", function(self)
	if mod._world_markers == self then
		mod._world_markers = nil
	end
end)

mod:hook_safe("HudElementBossHealth", "destroy", function(self)
	if mod._boss_health_element == self then
		mod._boss_health_element = nil
	end
end)

-- Runs inside require() and can't be disabled, so it checks every table it touches.
mod:hook_require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions", function(instance)
	-- The top bars' name passes get the trampoline first, with checks of their own, so the settings'
	-- sizes below do not gate it.
	if type(instance) == "table" then
		local single = instance.single_target_widget_definitions
		local left = instance.left_double_target_widget_definitions
		local right = instance.right_double_target_widget_definitions

		install_top_mover(type(single) == "table" and single.health)
		install_top_mover(type(left) == "table" and left.health)
		install_top_mover(type(right) == "table" and right.health)
	end

	local HudElementBossHealthSettings = require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings")
	local size = HudElementBossHealthSettings and HudElementBossHealthSettings.size
	local size_small = HudElementBossHealthSettings and HudElementBossHealthSettings.size_small

	if type(instance) ~= "table" or not size or not size_small then
		return
	end

	local health_bar_width = size[1]
	local health_bar_width_small = size_small[1]
	local small_bar_center_offset = (health_bar_width - health_bar_width_small) * 0.5
	local single = instance.single_target_widget_definitions
	local left = instance.left_double_target_widget_definitions
	local right = instance.right_double_target_widget_definitions

	if single then
		single.healthbars_indicators = MarkerTemplate.create_vanilla_boss_indicator_definition(health_bar_width, 0)
	end

	if left then
		left.healthbars_indicators =
			MarkerTemplate.create_vanilla_boss_indicator_definition(health_bar_width_small, -small_bar_center_offset)
	end

	if right then
		right.healthbars_indicators =
			MarkerTemplate.create_vanilla_boss_indicator_definition(health_bar_width_small, small_bar_center_offset)
	end
end)

-- A boss bar's indicators. HealthbarMarker.lua is loaded once per load of this file (at its top) and
-- nothing replaces its functions within a load (a reload runs this file again, so the new hook gets
-- the new load's function), so the hook reads them from upvalues instead of the template per bar.
local update_vanilla_boss_indicator = MarkerTemplate.update_vanilla_boss_indicator
local boss_indicators_shown = MarkerTemplate.boss_indicators_shown
local refresh_boss_status = MarkerTemplate.refresh_boss_status

-- Bars 3-6 of Darktide 1.14. Vanilla makes their widget groups on demand, each with only a health and
-- a toughness widget (hud_element_boss_health.lua:493-513), and lays them out on its extra_anchor_*
-- node (:438-491; 1.14.2 defines the centre one, hud_element_boss_health_definitions.lua:114-124).
-- Each such group gets an indicator widget of Healthbars' own, made by the update hook below once
-- for the life of the element while the indicators are shown, and placed where the group's health
-- widget is. Groups that already carry one (Recolor's copies of the static definitions) are left
-- alone.
--
-- The widget's definition, one per load, so a widget made after a reload uses the new load's: the
-- on-demand bar's width (hud_element_boss_health_settings.lua:20-23), centred on the node, its slots
-- the two rows above the bar, 8 to a row at full size; and the mark healthbars_dynamic in its
-- content, which tells Healthbars' widgets from other mods' and gives them their own row rule
-- (HealthbarMarker.lua's update_vanilla_boss_indicator: the two rows on vanilla's centre anchor, one
-- row by the bar on another node) and, on vanilla's centre anchor, the move below the name and the
-- grudge marks of a top bar over it (the update hook: bars 3 and 4 at vanilla's places, bars 5 and 6
-- too where another mod spaced the top bars out). nil when the settings lack the width: no on-demand
-- bar gets a widget then, and nothing is logged.
local function dynamic_boss_indicator_definition()
	local HudElementBossHealthSettings = require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings")
	local size_extra = type(HudElementBossHealthSettings) == "table" and HudElementBossHealthSettings.size_extra
	local width = type(size_extra) == "table" and size_extra[1]

	if type(width) ~= "number" then
		return nil
	end

	return MarkerTemplate.create_vanilla_boss_indicator_definition(width, 0, "extra_anchor_center",
		{ healthbars_dynamic = true })
end

local DYNAMIC_BOSS_INDICATOR_DEFINITION = dynamic_boss_indicator_definition()

-- The on-demand widgets' names: healthbars_indicators_dynamic_<k> in group k + 3, as vanilla names
-- the group's own health_dynamic_<k> and toughness_dynamic_<k> (:500-505).
local DYNAMIC_BOSS_INDICATOR_NAMES = {
	"healthbars_indicators_dynamic_1",
	"healthbars_indicators_dynamic_2",
	"healthbars_indicators_dynamic_3",
	"healthbars_indicators_dynamic_4",
	"healthbars_indicators_dynamic_5",
	"healthbars_indicators_dynamic_6",
	"healthbars_indicators_dynamic_7",
	"healthbars_indicators_dynamic_8",
}

-- An on-demand widget follows its bar: the health widget's node and offset, copied by value (the
-- anchor event writes into the health widget's own offset table, :479-482).
local function follow_boss_bar(widget, health)
	local offset, bar_offset = widget.offset, health.offset

	widget.scenegraph_id = health.scenegraph_id

	if offset and bar_offset then
		offset[1], offset[2] = bar_offset[1], bar_offset[2]
	end
end

-- Makes the indicator widget of an on-demand group (index 4 and up) that has none, and returns it.
-- nil, and nothing made, unless the group is one of vanilla's on-demand groups, the indicators are
-- shown, and the definition and the element's node exist. The update hook comes here every frame for
-- such a group only while it has no widget: while the indicators are off, or without the definition
-- or the node, these checks are the whole cost. The indicators off, the usual reason to come here,
-- is tested first.
local function add_dynamic_boss_indicator(element, widget_group, widget_group_index)
	local definition = DYNAMIC_BOSS_INDICATOR_DEFINITION

	if not definition or not boss_indicators_shown() then
		return nil
	end

	local health = widget_group.health
	local scenegraph_id = health and health.scenegraph_id

	if type(scenegraph_id) ~= "string" or string_find(scenegraph_id, "extra_anchor_", 1, true) ~= 1 then
		return nil
	end

	-- The node in the element's scenegraph definition (HudElementBase.init keeps the definitions,
	-- hud_element_base.lua:11, 24).
	local definitions = element._definitions
	local scenegraph_definition = type(definitions) == "table" and definitions.scenegraph_definition

	if type(scenegraph_definition) ~= "table" or scenegraph_definition[scenegraph_id] == nil then
		return nil
	end

	local k = widget_group_index - 3
	local widget = element:_create_widget(DYNAMIC_BOSS_INDICATOR_NAMES[k] or "healthbars_indicators_dynamic_" .. k,
		definition)

	-- UIWidget.init makes a widget visible (ui_widget.lua:31-53); this one shows from its first write
	-- with something to show, and until then it is parked. Parked first: should anything below fail,
	-- the next frame makes no second widget.
	widget.visible = false
	parked_boss_indicators[widget_group] = widget
	follow_boss_bar(widget, health)

	return widget
end

-- The boss bars' indicators, layout and move, after vanilla's update of the element (render_settings:
-- vanilla's fifth argument, hud_element_boss_health.lua:259, with the HUD scale, ui_hud.lua:317-324):
-- * what the top line reserves: the classic layout (the name and marks under the bars) while the
--   indicators are shown with a kind enabled (refresh_boss_status: the flags current in this frame),
--   two rows with a DoT kind and a debuff kind enabled, else one; never with another mod's line
--   below the top line;
-- * per drawn bar, its layout (boss_top_mode) and its indicator widget's write and place;
-- * bars 3-6 under the top bar whose name and marks are over them (top_group_need), each top bar's
--   ink spanning half the distance between the two top bars (another mod may space them out: Literal
--   Blight Marks places them by its own ranks, Literal Blight Marks.lua:409-436) plus half the bar
--   below; at vanilla's places bar 3 (x +170, :466-482) sits under the right top bar, bar 4 (x -170)
--   under the left one, and bars 5 and 6 (x +/-510) under neither;
-- * the boss HUD's move below the occupants over it (update_boss_push).
-- Groups 2 and 3 come before groups 4-7 in the loop, so bars 3-6 read the top bars' needs of this
-- frame.
mod:hook_safe("HudElementBossHealth", "update", function(self, dt, t, ui_renderer, render_settings)
	-- An inactive element shows no bar: vanilla's update returned at once and its draw draws nothing
	-- (hud_element_boss_health.lua:76-81, 259-264). It is inactive from its init and after its last
	-- target ended, active from a start (:37, 161, 213). Compared with false, so the indicators keep
	-- working should a patch rename the field.
	if self._is_active == false then
		return
	end

	-- The element the teardown also reaches (hide_existing_boss_indicators): the last active one
	-- updated, which an inactive element never replaces. Written only when it changes.
	if mod._boss_health_element ~= self then
		mod._boss_health_element = self
	end

	local widget_groups = self._widget_groups
	local active_targets_array = self._active_targets_array

	if not widget_groups or not active_targets_array then
		return
	end

	local num_active_targets = #active_targets_array
	local num_bars = math_min(num_active_targets, self._max_health_bars or 2)
	local shown = boss_indicators_shown()
	local any = shown and refresh_boss_status()
	local under_on = any and any[3] == true
	local two_rows = under_on and any[1] == true and any[2] == true
	local lower = under_on and num_bars > 2 and boss_lower_line(widget_groups, num_bars)
	local record = boss_push_record(self)

	if not under_on and record.under then
		-- The classic layout just went off (every kind off, or a Psykhanium flag, which do not pass
		-- through hide_existing_boss_indicators): every group back, drawn now or not, once.
		for k = 1, #widget_groups do
			local widget_group = widget_groups[k]

			if widget_group and widget_group.health then
				restore_boss_top_group(widget_group.health)
			end
		end
	end

	if record.under ~= under_on then
		record.under = under_on
	end

	-- The top of the rows the top line reserves (the lowest value); the top bars' needs from bars 3-6
	-- under them and their centres; how far a top bar's ink reaches to the side.
	local top_rel, need2, need3, x2, x3, reach

	for i = 1, num_bars do
		local widget_group_index = num_active_targets > 1 and i + 1 or i
		local widget_group = widget_groups[widget_group_index]
		local widget = widget_group and boss_indicator_of(widget_group)

		-- Vanilla's update has made the group of every bar it shows by now (:272, 493-513); bars 3-6
		-- get their indicator widget here.
		if widget == nil and widget_group_index > 3 and widget_group then
			widget = add_dynamic_boss_indicator(self, widget_group, widget_group_index)
		end

		local target = active_targets_array[i]
		local top_key, rel

		if widget_group then
			top_key, rel = boss_top_mode(widget_group, widget, target, under_on, lower, two_rows)

			if rel ~= nil and (top_rel == nil or rel < top_rel) then
				top_rel = rel
			end
		end

		if widget then
			-- The update's renderer (hud_element_boss_health.lua:259, from UIHud.update) measures a top
			-- bar's boss name once in the fallback; the group's health widget holds the name.
			update_vanilla_boss_indicator(widget, target, dt, ui_renderer, widget_group.health, top_key)
			-- After the write, before vanilla's draw: in the group if it shows something, parked if not.
			place_boss_indicator(widget_group, widget)
		end

		if widget_group_index == 2 or widget_group_index == 3 then
			-- The top double bars with three or more bosses (:271): what a bar under each needs, from its
			-- target's count of marks (target.num_grudge_marks, updated by vanilla's update before this
			-- hook, :282, while the boss's health is alive), and where each is. Only bars 3-6 read them.
			if num_bars > 2 and widget_group and widget_group.health then
				local need = top_group_need(widget_group, target and target.num_grudge_marks, top_key ~= nil)
				local x = widget_group.health.offset[1]

				if widget_group_index == 2 then
					need2, x2 = need, TOP_X_LEFT + x
				else
					need3, x3 = need, TOP_X_RIGHT + x
				end
			end
		elseif widget_group_index > 3 and widget_group then
			-- Bars 3-6: below the top bars whose ink spans them, while Healthbars' own indicators are
			-- shown on them with a kind enabled (with every kind off they show nothing, so nothing moves),
			-- on vanilla's centre anchor; the largest need of those top bars. The bar's x
			-- is read from its indicator widget, which copies it (follow_boss_bar), so this path reads
			-- of the bar's health widget only its node, as 8h's did.
			local push = 0
			local health = widget_group.health

			if under_on and x2 and x3 and widget and widget.content.healthbars_dynamic == true and health and
				health.scenegraph_id == "extra_anchor_center" then
				reach = reach or math_abs(x3 - x2) * 0.5 + EXTRA_HALF

				local x = widget.offset[1]

				-- The right top bar first: bars 3 and 5, and 3 bosses, the usual case.
				if math_abs(x - x3) < reach then
					push = need3
				end

				if math_abs(x - x2) < reach and need2 > push then
					push = need2
				end
			end

			if push ~= 0 or boss_pushed_groups[widget_group] then
				push_boss_group(widget_group, push)
			end
		end
	end

	update_boss_push(self, record, dt, t, render_settings, under_on and top_rel or nil)
end)

-- Vanilla lays out its on-demand bars again whenever it adds one (:508-510). The method is also
-- registered as an event (:36), which Managers.event would call by name (event_manager.lua:60-66),
-- though no 1.14.2 script sends it. Healthbars' own indicator widgets follow their bars. Widgets
-- without the mark (Recolor's copies) stay where their mod put them. A bar moved below a top bar's
-- name and grudge marks (the update hook's push, recorded per group: bars 3 and 4 under a top bar,
-- and bars 5 and 6 where another mod spaced the top bars out) is back at vanilla's place now (the
-- event sets its offsets), so it moves down again at once: vanilla's draw can lay the bars out too
-- (:397, 508-510), in a frame without an update (UIThrottle), and the update hook would only move it
-- back in the next.
-- Off the centre anchor it stays where vanilla put it.
mod:hook_safe("HudElementBossHealth", "event_boss_hud_update_dynamic_bar_anchors", function(self)
	local widget_groups = self._widget_groups

	if type(widget_groups) ~= "table" then
		return
	end

	for i = 4, #widget_groups do
		local widget_group = widget_groups[i]
		local widget = widget_group and boss_indicator_of(widget_group)
		local health = widget_group and widget_group.health
		local content = widget and widget.content

		if health and content and content.healthbars_dynamic == true then
			follow_boss_bar(widget, health)
		end

		local push = widget_group and boss_pushed_groups[widget_group]

		if push then
			push_boss_group(widget_group, health and health.scenegraph_id == "extra_anchor_center" and push or 0)
		end
	end
end)

-- A new unit with health, on the host and on clients. The health system has set ALIVE,
-- HEALTH_ALIVE and the unit data by now (health_system.lua:47-51), and `self` is the extension.
mod:hook_safe(
	"HealthExtension",
	"init",
	function(self, _extension_init_context, unit, _extension_init_data, _game_object_data)
		if mod._renderer == "markers" then
			add_custom_healthbar_marker(unit)
		else
			runtime.on_health_extension(unit, self)
		end
	end
)

mod:hook_safe(
	"HuskHealthExtension",
	"init",
	function(self, _extension_init_context, unit, _extension_init_data, _game_session, _game_object_id, _owner_id)
		if mod._renderer == "markers" then
			add_custom_healthbar_marker(unit)
		else
			runtime.on_health_extension(unit, self)
		end
	end
)


mod:hook("HudElementWorldMarkers", "event_add_world_marker_unit", function(func, self, marker_type, unit, callback, data)
	-- Only the world-marker renderer adds Healthbars markers.
	if marker_type == MarkerTemplate.name then
		if mod._renderer ~= "markers" or not register_world_marker_template(self) then
			mod._custom_marker_units[unit] = nil

			return
		end
	end

	if marker_type == "damage_indicator" then
		local behavior = current_psykhanium_behavior()

		if behavior and should_enable_marker(unit, behavior) then
			return
		end
	end

	return func(self, marker_type, unit, callback, data)
end)

-- Development only: switches the renderer for this session, also mid-fight: "markers" brings back the
-- world markers until a restart, "r" returns to Path R, the default. Nothing in the mod calls this;
-- the in-game harness or a console does. Returns whether it switched.
-- Both renderers keep the same units' vanilla bars away, so none come back in between.
function mod.dev_set_renderer(name)
	if name ~= "markers" and name ~= "r" or name == mod._renderer then
		return false
	end

	if mod._renderer == "markers" then
		teardown_markers(false)
	else
		runtime.detach(runtime.attached)
		runtime.listen_hud(false)
	end

	dev_flags.renderer = name
	mod._renderer = name

	-- Remove, then inject. DMF marks the element injected for every HUD it was offered to, also when
	-- its validation said no, and injects only an element that is not marked; removing it resets the
	-- mark and destroys a live element, which detaches it (custom_hud_elements.lua:40-111, 244-265).
	local dmf = get_mod("DMF")

	if dmf and type(dmf.remove_injected_hud_elements) == "function" and type(dmf.inject_hud_elements) == "function" then
		dmf.remove_injected_hud_elements(mod)
		dmf.inject_hud_elements(mod)
	else
		mod:info("Healthbars: the renderer switch takes effect at the next HUD")
	end

	if name == "markers" then
		register_world_marker_template(current_world_markers())
	else
		runtime.listen_hud(true)
	end

	-- The attack-report hook follows the renderer (attack_report_hook_needed); the stagger hooks and
	-- Animation Events follow the setting alone (stagger_feature_enabled), so they stay as they are,
	-- and what they recorded goes, as when the setting changes: the new renderer's states start
	-- without it.
	sync_optional_hooks()
	mod._stagger_end_times = new_marker_cache()
	mod._estimated_stagger_start_times = new_marker_cache()
	mod._estimated_stagger_states = new_marker_cache()
	sync_animation_events()
	resync_existing_healthbars()

	return true
end

-- Path R's element, registered whatever the renderer: its validation keeps it out of every HUD while
-- the world markers draw the bars, which they do only after dev_set_renderer("markers").
mod:register_hud_element(runtime.element_settings)
