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
-- Path R: a HUD element that draws the bars without world markers (HealthbarsRuntime.lua). It is in
-- development and used only after mod.dev_set_renderer("r"); the world markers stay the default.
local HealthbarsRecords = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRecords")
local HealthbarsSight = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsSight")
local HealthbarsDraw = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsDraw")
local HealthbarsRuntime = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRuntime")
-- HealthbarMarker.lua requires it too, so it is loaded by now.
local HudHealthBarLogic = require("scripts/ui/hud/elements/hud_health_bar_logic")

-- Which renderer draws the bars: "markers" (the world-marker template) or "r" (Path R). The choice
-- lives in a persistent table: it outlasts a hot reload, but it is never saved, so a restart always
-- comes back to the world markers.
local dev_flags = mod:persistent_table("dev")

mod._renderer = dev_flags.renderer == "r" and "r" or "markers"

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

-- Only the world-marker template shows the stagger state; Path R draws no status before R3. So
-- while Path R draws the bars, the stagger hooks and the Animation Events registration stay off and
-- a stagger costs nothing.
local function stagger_feature_enabled()
	return stagger_setting_enabled and mod._renderer == "markers"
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
	}
end

-- Path R's runtime. Its HUD element reads it from mod._hb_runtime.
local runtime = HealthbarsRuntime.new({
	mod = mod,
	Records = HealthbarsRecords,
	Sight = HealthbarsSight,
	Draw = HealthbarsDraw,
	HudHealthBarLogic = HudHealthBarLogic,
	template = MarkerTemplate,
	features_of = function(unit)
		local breed = healthbar_breed(unit)

		return breed and breed_features_by_breed[breed.name] or nil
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

-- Bars 3 and 4 move down while the top bar above them shows grudge marks, so their two indicator
-- rows stay clear of the marks. Vanilla stacks a double bar's marks in a column of 16-px text below
-- it: the k-th label's offset y is 110 x (0.1, 0.25, 0.4)[k] = 11, 27.5 and 44 in the double bar's
-- frame, the one its name's -48 is in
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:543-571, 626-648;
-- hud_element_boss_health_definitions.lua:34-56), so at 1920x1080 and HUD scale 100 % the k-th
-- label's text ends at about y 116, 133 and 150 (FT-22's screenshots). Bars 3 and 4's upper row
-- starts at 109.5 (their node centred at 183, the row 61 above it), so the push for the bar's
-- count of marks is what puts that row 2 below the last label. UI units, so the HUD scale applies.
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
	end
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
-- the manager's own ring (HealthbarsRecords.lua) and needs no hook.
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

-- DMF injects the mod's HUD elements before this (toggling.lua:12-17), so Path R's element is
-- already attached when it runs. On a reload the world-marker element is tracked in both renderers,
-- so the resync can reconcile the Psykhanium's vanilla bars.
mod.on_enabled = function()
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
-- row by the bar on another node) and, on bars 3 and 4, the move below a top bar's grudge marks (the
-- update hook). nil when the settings lack the width: no on-demand bar gets a widget then, and
-- nothing is logged.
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

mod:hook_safe("HudElementBossHealth", "update", function(self, dt, t, ui_renderer)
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
	local num_health_bars_to_update = math_min(num_active_targets, self._max_health_bars or 2)

	for i = 1, num_health_bars_to_update do
		local widget_group_index = num_active_targets > 1 and i + 1 or i
		local widget_group = widget_groups[widget_group_index]
		local widget = widget_group and boss_indicator_of(widget_group)

		-- Vanilla's update has made the group of every bar it shows by now (:272, 493-513); bars 3-6
		-- get their indicator widget here.
		if widget == nil and widget_group_index > 3 and widget_group then
			widget = add_dynamic_boss_indicator(self, widget_group, widget_group_index)
		end

		if widget then
			-- The update's renderer (hud_element_boss_health.lua:259, from UIHud.update) measures a top
			-- bar's boss name once; the group's health widget holds the name.
			update_vanilla_boss_indicator(widget, active_targets_array[i], dt, ui_renderer, widget_group.health)
			-- After the write, before vanilla's draw: in the group if it shows something, parked if not.
			place_boss_indicator(widget_group, widget)
		end

		-- Bars 3 and 4 (groups 4 and 5) sit under the top double bars, which with three or more bosses
		-- are groups 2 and 3 (:271): bar 3 (x +170) under the right one, the second target's, and bar 4
		-- (x -170) under the left one, the first target's (:468-476). While that bar shows grudge marks,
		-- bar 3 or 4 moves down below them (BOSS_MARK_PUSH), while Healthbars' own indicators are shown
		-- on it, on vanilla's centre anchor. The count is target.num_grudge_marks: 0 from the target's
		-- start (:169), at most 3, updated by vanilla's update before this hook runs (:282, while the
		-- boss's health is alive; a dying boss keeps showing its last marks). Bars 5 and 6 sit under
		-- neither top bar. No marks, the usual case, is tested first.
		if widget_group_index == 4 or widget_group_index == 5 then
			local above = active_targets_array[widget_group_index == 4 and 2 or 1]
			local marks = above and above.num_grudge_marks
			local push = 0

			if marks and marks ~= 0 and widget and widget.content.healthbars_dynamic == true and
				widget_group.health and widget_group.health.scenegraph_id == "extra_anchor_center" and
				boss_indicators_shown() then
				push = BOSS_MARK_PUSH[marks < 3 and marks or 3] or 0
			end

			if push ~= 0 or boss_pushed_groups[widget_group] then
				push_boss_group(widget_group, push)
			end
		end
	end
end)

-- Vanilla lays out its on-demand bars again whenever it adds one (:508-510). The method is also
-- registered as an event (:36), which Managers.event would call by name (event_manager.lua:60-66),
-- though no 1.14.2 script sends it. Healthbars' own indicator widgets follow their bars. Widgets without the mark (Recolor's copies) stay where their
-- mod put them. A bar moved below grudge marks is back at vanilla's place now (the event sets its
-- offsets), so it moves down again at once: vanilla's draw can lay the bars out too (:397, 508-510),
-- in a frame without an update (UIThrottle), and the update hook would only move it back in the next.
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

-- Development only: switches the renderer for this session, also mid-fight. Path R is unfinished, so
-- nothing in the mod calls this; the in-game harness or a console does. Returns whether it switched.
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

	-- The stagger hooks and Animation Events follow the renderer (stagger_feature_enabled); what
	-- they recorded before the switch goes, as when the setting changes.
	sync_optional_hooks()
	mod._stagger_end_times = new_marker_cache()
	mod._estimated_stagger_start_times = new_marker_cache()
	mod._estimated_stagger_states = new_marker_cache()
	sync_animation_events()
	resync_existing_healthbars()

	return true
end

-- Path R's element, registered whatever the renderer: its validation keeps it out of every HUD while
-- the world markers draw the bars.
mod:register_hud_element(runtime.element_settings)
