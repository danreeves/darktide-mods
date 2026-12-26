--- Shows the Psykhanium's healthbars in regular game modes.
-- Author: raindish
-- Loads the other files and connects them to the game and DMF: settings, hooks, staggers and the Psykhanium's own bars.
-- It also places the indicators on the vanilla boss bars. HealthbarsRuntime.lua draws the bars above enemies.
local mod = get_mod("Healthbars")
local Breeds = require("scripts/settings/breed/breeds")
local BreedActions = require("scripts/settings/breed/breed_actions")
require("scripts/extension_systems/health/health_extension_base")
require("scripts/extension_systems/health/health_extension")
require("scripts/extension_systems/behavior/nodes/actions/bt_stagger_action")
local EnemyFeatures = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures")
local enemy_feature_setting_id = EnemyFeatures.setting_id
local Core = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsCore")
local HealthbarsRecords = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRecords")
local HealthbarsNumbers = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsNumbers")
local HealthbarsSight = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsSight")
local HealthbarsCover = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsCover")
local HealthbarsDraw = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsDraw")
local HealthbarsRuntime = mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsRuntime")
local HudHealthBarLogic = require("scripts/ui/hud/elements/hud_health_bar_logic")

--- Development flags. They outlast a hot reload but are never saved, so a restart clears them.
local dev_flags = mod:persistent_table("dev")

-- The "legacy" poll schedule is only for comparisons. The flag is read here, so a change needs a reload
Core.get_status().set_schedule(dev_flags.status_schedule == "legacy" and "legacy" or "staggered")

--- Packages held for the whole session. Healthbars.mod declares the first four too, but not the last two.
-- The HUD outlives a hot reload and keeps the material of every icon it has drawn. DMF releases the declared packages
-- on a reload, so without these references they could unload while in use, which fails an engine assert.
local HELD_PACKAGES = {
	"packages/ui/hud/player_weapon/player_weapon",
	"packages/ui/views/inventory_background_view/inventory_background_view",
	"packages/ui/views/character_appearance_view/character_appearance_view",
	"packages/ui/material_sets/circumstances",
	-- Sanctification's icon is only in this one, and the spectator HUD doesn't load it
	"packages/ui/hud/world_markers/world_markers",
	-- The soft shadow of Outlined numbers. A mission's HUD loads it, the Psykhanium's doesn't
	"packages/ui/hud/player_compass/player_compass",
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
local WARPFIRE_COLOR_OPTIONS = {
	warpfire_color_option_one = { 255, 200, 255, 255 },
	warpfire_color_option_two = { 255, 0, 230, 255 },
	warpfire_color_option_three = { 255, 80, 160, 255 },
	warpfire_color_option_four = { 255, 45, 140, 255 },
	warpfire_color_option_five = { 255, 138, 43, 226 },
}
--- The game's Gilded Health gold, pale_golden_rod and citadel_auric_armour_gold.
local SANCTIFICATION_COLOR_OPTIONS = {
	sanctification_color_option_one = { 255, 196, 195, 108 },
	sanctification_color_option_two = { 255, 238, 232, 170 },
	sanctification_color_option_three = { 255, 232, 188, 109 },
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

--- Copies an ARGB colour.
-- tab: color colour to copy
-- treturn: tab
local function copy_color(color)
	return { color[1], color[2], color[3], color[4] }
end

--- Returns an empty table with weak keys.
-- treturn: tab
local function new_marker_cache()
	return setmetatable({}, { __mode = "k" })
end

--- Returns whether a unit is alive.
-- param: unit unit to check
-- treturn: bool
local function is_unit_alive(unit)
	local alive = rawget(_G, "ALIVE")
	return alive and alive[unit] or false
end

--- Forgets every stagger, known or estimated.
local function reset_unit_caches()
	mod._stagger_end_times = new_marker_cache()
	mod._estimated_stagger_start_times = new_marker_cache()
	mod._estimated_stagger_states = new_marker_cache()
end

reset_unit_caches()
mod._animation_events_available = false

local stagger_setting_enabled = false

--- Caches the Stagger setting, which every stagger and animation event asks for.
local function refresh_cached_settings()
	stagger_setting_enabled = mod:get("stagger") == true
end

refresh_cached_settings()

--- Returns whether staggers are tracked, which follows the Stagger setting alone.
-- treturn: bool
local function stagger_feature_enabled()
	return stagger_setting_enabled
end

local STAGGER_ANIMATION_EVENT_PACK = "healthbars_stagger"
local stagger_animation_events = {}
local stagger_animation_event_lookup = {}

--- Adds the event names in a stagger action's data to the list of stagger events, each only once.
-- ?param: value event name or table of them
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

--- Drops a unit's estimated stagger.
-- param: unit enemy unit
local function clear_estimated_stagger(unit)
	mod._estimated_stagger_start_times[unit] = nil
	mod._estimated_stagger_states[unit] = nil
end

--- Animation Events callback: an enemy's stagger animation started, so the estimate starts.
-- string: _event_name unused
-- ?int: _event_index unused
-- param: unit animated unit
-- bool: _first_person unused
-- string: context "minion" for enemies
local function on_stagger_animation_started(_event_name, _event_index, unit, _first_person, context)
	if context == "minion" and unit and stagger_feature_enabled() then
		local time_manager = Managers.time

		mod._estimated_stagger_start_times[unit] = time_manager and time_manager:time("gameplay") or true
		mod._estimated_stagger_states[unit] = nil
	end
end

--- Animation Events callback: an enemy's stagger is over.
-- string: _event_name unused
-- ?int: _event_index unused
-- param: unit animated unit
-- bool: _first_person unused
-- string: context "minion" for enemies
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

--- Returns whether an array holds a value.
-- ?tab: array array to search
-- param: wanted value to find
-- treturn: bool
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

--- Removes a value from an array wherever it occurs.
-- ?tab: array array to change
-- param: wanted value to remove
local function remove_reference(array, wanted)
	if array then
		for i = #array, 1, -1 do
			if array[i] == wanted then
				table_remove(array, i)
			end
		end
	end
end

--- Returns whether anything registered with Animation Events still uses an event.
-- tab: animation_events Animation Events mod
-- string: wanted event name
-- treturn: bool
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

--- Returns whether a callback is already registered for an event.
-- tab: callbacks callbacks registered with Animation Events
-- string: event_name event name
-- func: callback callback to find
-- treturn: bool
local function has_callback(callbacks, event_name, callback)
	for i = 1, #callbacks do
		local entry = callbacks[i]

		if entry.event_name == event_name and entry.callback == callback then
			return true
		end
	end

	return false
end

--- Registers the stagger pack and callbacks with Animation Events, each only once.
-- Don't list them in animation_events.events, as its initialize() registers every callback there again.
-- tab: animation_events Animation Events mod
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

--- Removes the stagger pack and callbacks from Animation Events, with the events nobody else uses.
-- ?tab: animation_events Animation Events mod
local function unregister_animation_events_definitions(animation_events)
	if not animation_events or type(animation_events.packs) ~= "table" then
		return
	end

	remove_reference(animation_events.packs, animation_events_pack_definition)
	-- Older Healthbars versions also listed the callbacks there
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

--- Checks whether Animation Events has everything the stagger estimates need, and drops the estimates if not.
-- treturn: bool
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

--- Registers the stagger estimates while the mod and the Stagger indicator are on, and removes them otherwise.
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

--- Builds the indicator colours, with the chosen ones for Warpfire and Sanctification.
local function refresh_colors()
	local warpfire_key = mod:get("warpfire_color_option") or "warpfire_color_option_three"
	local sanctification_key = mod:get("sanctification_color_option") or "sanctification_color_option_one"

	mod.colors = {
		bleed = COLOR_BLEED,
		chordclaw_bleed = COLOR_BLEED,
		burn = COLOR_BURN,
		phosphor_burn = COLOUR_PHOSPHOR_BURN,
		sanctification = copy_color(SANCTIFICATION_COLOR_OPTIONS[sanctification_key] or
			SANCTIFICATION_COLOR_OPTIONS.sanctification_color_option_one),
		warpfire = copy_color(WARPFIRE_COLOR_OPTIONS[warpfire_key] or WARPFIRE_COLOR_OPTIONS.warpfire_color_option_three),
		toxin = COLOR_TOXIN,
		electrocuted = COLOR_ELECTROCUTED,
		weapon_malfunction = COLOR_WEAPON_MALFUNCTION,
		-- Stagger's colour and those that follow the stacks or percent are in HealthbarsStatus.lua
	}
end

refresh_colors()

--- DMF event: every mod is loaded, so Animation Events can be found now.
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

--- Returns the name of the breed whose settings a breed uses. Mutator breeds share their normal breed's.
-- string: breed_name breed name
-- treturn: string
local function canonical_breed_setting_name(breed_name)
	local setting_breed_name = MUTATOR_BREED_SETTING_OVERRIDES[breed_name]

	if setting_breed_name then
		return setting_breed_name
	elseif string_match(breed_name, "mutator") then
		return (breed_name):gsub("_mutator", "")
	end

	return breed_name
end

--- Writes an enemy's feature settings from the display mode of older versions.
-- string: breed_name breed name
-- tab: legacy_features entry of LEGACY_DISPLAY_MODE_FEATURES
-- string: info_label_content "armour_type" or "enemy_name"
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

--- Carries settings of older versions over to the enemy feature settings, once per schema version.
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

	-- DPS used to need Show Damage Numbers as well, so it stays off for players who had that off
	if schema_version < 2 and mod:get("show_damage_numbers") ~= true then
		mod:set("show_dps", false, false)
	end

	mod:set(EnemyFeatures.schema_setting_id, EnemyFeatures.schema_version, false)
end

--- Reads the feature settings of every enemy. Breeds without settings get none.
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
			-- In percent. false for the General tab's width, and with the healthbar off, as the page hides it then
			features.width_percent = features.show_healthbar and
				mod:get(enemy_feature_setting_id(setting_breed_name, "own_width")) == true and
				HealthbarsRecords.width_percent(mod:get(enemy_feature_setting_id(setting_breed_name, "width"))) or false

			breed_features_by_breed[breed_name] = features
			enemy_enabled_setting_ids[enabled_setting_id] = true
		end
	end
end

--- Returns whether the player is in the Psykhanium's shooting range.
-- treturn: ?bool nil without a game mode
local function is_psykhanium()
	local game_mode_manager = Managers.state and Managers.state.game_mode
	return game_mode_manager and game_mode_manager:game_mode_name() == "shooting_range"
end

--- Reads the Psykhanium settings again and updates the mod's flags for them.
-- treturn: ?string behaviour in the Psykhanium, nil elsewhere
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

--- Returns the breed of a living unit.
-- param: unit unit to look up
-- treturn: ?tab breed, nil for a dead unit or one without unit data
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

--- Returns whether Healthbars draws a bar for a unit.
-- param: unit enemy unit
-- ?string: psykhanium_behavior current behaviour, looked up when nil
-- treturn: bool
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

--- Returns the engine functions the runtime uses.
-- It asks when its HUD element is first created, and for the next HUD after an error turned the healthbars off.
-- treturn: tab
local function path_r_natives()
	return {
		Gui2_rect = Gui2.rect,
		Gui2_bitmap = Gui2.bitmap,
		Gui2_slug_text = Gui2.slug_text,
		Gui_RenderPass = Gui.RenderPass,
		Color_create = Color.create,
		Vector3 = Vector3,
		Vector3_to_elements = Vector3.to_elements,
		Unit_world_position = Unit.world_position,
		Unit_has_node = Unit.has_node,
		Unit_node = Unit.node,
		Camera_local_position = Camera.local_position,
		Camera_local_rotation = Camera.local_rotation,
		Camera_vertical_fov = Camera.vertical_fov,
		Quaternion_right = Quaternion.right,
		Quaternion_up = Quaternion.up,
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
		Localize = Localize,
		--- Returns a font's path array and render flags.
		-- string: font_type font name
		-- treturn: tab
		font_data = function(font_type)
			return Managers.font:data_by_type(font_type)
		end,
		--- Returns a status slot's font options, built from the default text style as the game's text pass does it.
		-- string: horizontal horizontal text alignment
		-- string: vertical vertical text alignment
		-- treturn: tab font options
		-- treturn: tab style they come from
		status_text_options = function(horizontal, vertical)
			local style = table.clone(require("scripts/ui/default_pass_styles").text)
			local UIFonts = require("scripts/managers/ui/ui_fonts")

			style.text_horizontal_alignment = horizontal
			style.text_vertical_alignment = vertical

			return UIFonts.get_font_options_by_style(style, Script.new_map(16)), style
		end,
	}
end

--- Tracks the enemies and draws their bars. Its HUD element reads it from mod._hb_runtime.
local runtime = HealthbarsRuntime.new({
	mod = mod,
	Records = HealthbarsRecords,
	Numbers = HealthbarsNumbers,
	Sight = HealthbarsSight,
	Cover = HealthbarsCover,
	Draw = HealthbarsDraw,
	HudHealthBarLogic = HudHealthBarLogic,
	template = Core,
	--- Returns a unit's feature settings and breed.
	-- param: unit enemy unit
	-- treturn: ?tab features, nil without a breed or settings
	-- treturn: ?tab breed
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

--- Calls a function for every unit with health that is still alive.
-- A dying unit stays in the health system for a while. HEALTH_ALIVE keeps it from getting a fresh bar.
-- tab: health_system health system
-- func: visitor called with the unit, returns whether it counts
-- treturn: int units that counted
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

--- Returns whether a HUD element exists and isn't destroyed.
-- ?tab: element HUD element
-- treturn: bool
local function usable_element(element)
	return element ~= nil and not element.destroyed
end

--- Returns a HUD unless it is destroyed.
-- Mods that rebuild the player HUD leave the destroyed one in get_hud() for a while, and its element() errors.
-- rawget, as a deleted object errors on every field read.
-- ?tab: hud player or spectator HUD
-- treturn: ?tab
local function live_hud(hud)
	if hud and rawget(hud, "_elements") ~= nil then
		return hud
	end

	return nil
end

--- Returns the world marker element of the player's HUD.
-- treturn: ?tab nil without a live one
local function current_world_markers()
	local ui_manager = Managers.ui
	local hud = live_hud(ui_manager and ui_manager:get_hud())
	local world_markers = hud and hud:element("HudElementWorldMarkers")

	return usable_element(world_markers) and world_markers or nil
end

--- Remembers the world marker element, which holds the vanilla bars in the Psykhanium.
-- ?tab: world_markers world marker element
-- treturn: bool whether it is usable
local function track_world_markers(world_markers)
	if not usable_element(world_markers) then
		return false
	end

	mod._world_markers = world_markers

	return true
end

--- Gives an enemy in the Psykhanium its vanilla healthbar back.
-- The vanilla template starts at 0 damage. Without the callback, all damage taken so far would show as one hit.
-- tab: world_markers world marker element
-- param: unit enemy unit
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

--- Matches the bars to the living enemies and the settings, after a new HUD, a changed setting or enabling the mod.
-- In the Psykhanium, enemies Healthbars draws lose their vanilla bar and the others get it back.
-- treturn: int bars added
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

	-- The HUD is only the fallback. In the element's init hook, UIManager hasn't assigned the new HUD yet, so get_hud()
	-- returns nil, an older HUD or a destroyed one
	if not usable_element(mod._world_markers) then
		track_world_markers(current_world_markers())
	end

	local world_markers = mod._world_markers

	if not usable_element(world_markers) then
		world_markers = nil
	end

	-- Before the return: while Healthbars is inactive, this takes away the bars it still has
	runtime.refresh_cfg()

	if mod._inactive_outside_psykhanium then
		return 0
	end

	if not behavior or not world_markers then
		return visit_live_health_units(health_system, runtime.ensure)
	end

	local markers_by_type = world_markers._markers_by_type
	local vanilla_markers = markers_by_type and markers_by_type.damage_indicator
	local vanilla_by_unit = {}

	if vanilla_markers then
		for i = 1, #vanilla_markers do
			local marker = vanilla_markers[i]
			vanilla_by_unit[marker.unit] = marker.id
		end
	end

	local marker_ids_to_remove = {}
	local custom_units_to_add = {}
	local vanilla_units_to_add = {}

	--- Sorts a unit into the lists of bars to add and remove. An own bar it must not have goes at once.
	-- param: unit enemy unit
	-- treturn: bool whether Healthbars has settings for its breed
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

			if not runtime.has(unit) then
				custom_units_to_add[#custom_units_to_add + 1] = unit
			end
		else
			runtime.drop(unit)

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

		if runtime.ensure(unit) then
			added = added + 1
		end
	end

	for i = 1, #vanilla_units_to_add do
		add_vanilla_damage_indicator(world_markers, vanilla_units_to_add[i])
		added = added + 1
	end

	return added
end

--- Indicator widgets of boss bars that show nothing, by widget group. One that shows something is in its group.
-- Vanilla walks every pass of a group's widgets even while they are hidden, about 17 µs per widget and frame.
-- Persistent, so the next load finds the parked ones. Weak keys, so a group goes with its element.
local parked_boss_indicators = mod:persistent_table("parked_boss_indicators")

if getmetatable(parked_boss_indicators) == nil then
	setmetatable(parked_boss_indicators, { __mode = "k" })
end

-- For the in-game tests
mod._boss_parked_indicators = parked_boss_indicators

--- Returns a group's indicator widget, in the group or parked.
-- tab: widget_group a boss bar's widgets
-- treturn: ?tab
local function boss_indicator_of(widget_group)
	return widget_group.healthbars_indicators or parked_boss_indicators[widget_group]
end

--- Puts an indicator widget into its group while it is visible, and parks it while it isn't.
-- tab: widget_group a boss bar's widgets
-- tab: widget indicator widget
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

--- How far bars 3 and 4 move down for 1, 2 or 3 grudge marks under the top bar above them, in the fallback layout.
-- Their upper indicator row then starts about 2 below the last mark, which ends at y 116, 133 or 150.
local BOSS_MARK_PUSH = { 9, 26, 43 }

--- The push applied to each widget, and the y it left there. At any other y, the widget was laid out again since.
-- Persistent, so the next load can undo what the last one moved.
local boss_push_of = mod:persistent_table("boss_push_of")
local boss_push_y = mod:persistent_table("boss_push_y")
local boss_pushed_groups = mod:persistent_table("boss_pushed_groups")

for _, map in ipairs({ boss_push_of, boss_push_y, boss_pushed_groups }) do
	if getmetatable(map) == nil then
		setmetatable(map, { __mode = "k" })
	end
end

--- Returns a bar widget's y while it still carries its group's push.
-- ?tab: widget health or toughness widget
-- number: carried the group's push
-- treturn: ?number
local function moved_boss_y(widget, carried)
	local offset = widget and widget.offset
	local y = offset and offset[2]

	if y ~= nil and boss_push_of[widget] == carried and boss_push_y[widget] == y then
		return y
	end

	return nil
end

--- Moves a widget so that a push is applied to its y.
-- A widget without a record that sits at the moved bar's y has copied it from there, so it carries the push already.
-- tab: widget widget to move
-- number: push push to apply, 0 to undo it
-- ?number: carried push the group carries so far
-- ?number: moved_health y of its moved health bar
-- ?number: moved_toughness y of its moved toughness bar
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

--- Moves all widgets of a boss bar, also other mods' and a parked indicator, so that a push is applied.
-- tab: widget_group a boss bar's widgets
-- number: push push to apply, 0 to undo it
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

--- Top boss bars: the indicators take the two rows above the bar, the name and grudge marks move under it.
-- The update hook decides that per bar. A change function on vanilla's name pass moves them in the draw, after every
-- other mod has written its places. Bars 3 to 6 make room, and the whole boss HUD moves down for HUD elements over the
-- rows. The fallback, for bars where that isn't possible, leaves the name and marks at vanilla's place.

local boss_marks, install_top_mover, boss_top_mode, boss_lower_line, top_group_need, boss_push_record
local update_boss_push, restore_boss_top_group, restore_boss_push, move_boss_top
--- Centres of the two top bars, half of 305 + 30 to each side, and half the width of bars 3 to 6 (228).
local TOP_X_LEFT, TOP_X_RIGHT, EXTRA_HALF = -167.5, 167.5, 114

do
	local _, BossLayout = Core.get_status()
	local ROW_LIFT = BossLayout.ROW_LIFT
	local ICON_HALF = BossLayout.ICON_SIZE * 0.5

	--- The name's offset y: vanilla's, and under the bar, where its letters start 4.75 below the bar's background.
	local NAME_Y_VANILLA = BossLayout.BOSS_NAME_Y
	local NAME_Y_UNDER = 8
	--- How far the name reaches below its centre per unit of font size, and the gap between it and the first mark.
	-- Japanese letters start 1-2 px higher than Latin capitals, so a gap of 10 leaves at least 8 there.
	local NAME_INK_PER_FONT = 0.45
	local MARK_GAP = 10
	--- How far a vanilla mark reaches above its centre per unit of font size.
	local MARK_INK_ABOVE = 0.375
	--- Literal Blight Marks makes a line this much higher than its icon.
	local LBM_LINE_GAP = 4
	--- Top of the rows a top bar reserves, from its centre: two rows or one, each also lifted over a Toughness bar,
	-- and the fallback's row above the name.
	local TOP_REL_TWO = BossLayout.BOSS_BASE_Y - ICON_HALF
	local TOP_REL_TWO_LIFT = TOP_REL_TWO + BossLayout.BOSS_LIFT
	local TOP_REL_ONE = BossLayout.BOSS_NEAR_Y - ICON_HALF
	local TOP_REL_ONE_LIFT = TOP_REL_ONE + BossLayout.BOSS_LIFT
	local TOP_REL_FALLBACK = BossLayout.BOSS_ABOVE_Y - ICON_HALF
	--- Top of bars 3 and 4's upper row, from the top bars' centre at y 101, and the margin kept above it.
	local BARS34_ROW_TOP = 3 + 180 - 101 + TOP_REL_TWO
	local BARS34_MARGIN = 2
	--- Push of a bar under a top bar with its name below it, by that bar's number of vanilla marks.
	-- ceil(ink + 2 - 109.5) for a name or last mark that ends at y 118.9, 139, 156 or 173.
	local UNDER_MARK_PUSH = { [0] = 12, 32, 49, 66 }

	--- Where the Expedition compass, the large progress bar and the spectator's banner end (y), and the margin below.
	-- The banner's is without the HUD scale.
	local COMPASS_BOTTOM = 81
	local PROGRESS_BOTTOM = 53
	local BANNER_BOTTOM = 64.5
	local OCCUPANT_MARGIN = 4
	--- A limit for elements a patch may add. The present ones need at most 122, at a HUD scale of 50 %.
	local PUSH_MAX = 128
	--- In seconds: the wait before the push shrinks, the move down, the move up, and the missed time that makes it snap.
	local FALL_DELAY, EASE_DOWN, EASE_UP, SNAP_EPS = 1, 0.2, 0.45, 0.05

	--- Styles of vanilla's marks and of Literal Blight Marks' icons, and the content flags those icons show by.
	local MARK_TEXT_IDS = { "grudge_mark_1", "grudge_mark_2", "grudge_mark_3" }
	local MARK_ICON_IDS = { "lbm_icon_1", "lbm_icon_2", "lbm_icon_3" }
	local MARK_SHOW_IDS = { "lbm_icon_1_on", "lbm_icon_2_on", "lbm_icon_3_on" }

	--- What the change function on the name pass (trampoline) shares with each load, as it outlives a reload.
	-- move: this load's mover, nil while disabled or after an error. failed, error: whether it raised one, and which.
	boss_marks = mod:persistent_table("boss_marks")

	--- Each boss element's record (new_boss_push_record). Persistent, so a reload knows what is applied.
	local boss_push_records = mod:persistent_table("boss_push_records")

	if getmetatable(boss_push_records) == nil then
		setmetatable(boss_push_records, { __mode = "k" })
	end

	--- Weak values, as the HUD elements in a record lead back to its key and would keep the boss element alive.
	local RECORD_META = { __mode = "v" }
	local RECORD_VERSION = 1

	--- Whether each health widget's name pass carries the trampoline.
	local boss_mark_ready = setmetatable({}, { __mode = "k" })

	--- The change function that vanilla's draw calls, unprotected, whenever it draws a top bar's name.
	-- The first load's stays in use for the whole game session, so keep it to calling the current load's mover.
	local MARK_TRAMPOLINE = boss_marks.trampoline

	if type(MARK_TRAMPOLINE) ~= "function" then
		local store, pcall = boss_marks, pcall

		--- Calls the current load's mover, and stops it at its first error.
		-- tab: content health widget's content
		-- tab: style name pass's style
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

	--- Puts the trampoline on the name pass of a top bar's health definition.
	-- Another mod's change function stays, and that bar keeps the fallback. This runs inside require(), so it checks
	-- every table it touches.
	-- param: definition health widget definition, nil or false without one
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

	--- Returns whether the mover can place a top bar's name and marks.
	-- It can't after an error, or on a widget whose name pass lacks the trampoline, which is looked up once per widget.
	-- tab: health health widget
	-- treturn: bool
	local function marks_movable(health)
		if boss_marks.failed then
			if not mover_failed_warned then
				mover_failed_warned = true
				-- DMF formats the message, so the error goes in as an argument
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

	--- Moves a mark or icon by `dy` from its base, the y that vanilla or another mod wrote last.
	-- healthbars_y and healthbars_dy hold Healthbars' move, so any other y is a new base.
	-- ?tab: entry pass style
	-- number: dy move, 0 to take it off
	-- treturn: ?number y now, nil without a style
	local function move_mark(entry, dy)
		local offset = entry and entry.offset

		if not offset then
			return nil
		end

		local y = offset[2]
		local written = entry.healthbars_y

		if written ~= nil and y == written then
			local applied = entry.healthbars_dy

			if applied == dy then
				return y
			end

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

	--- Returns how far the marks move down so that the first one starts at clear_y or below. They never move up.
	-- The first mark's icon counts with Literal Blight Marks, otherwise its text.
	-- ?tab: style1 first mark's style
	-- number: clear_y smallest y it may start at
	-- treturn: ?int nil when the style holds no number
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

		-- Also 0 for NaN
		if dy > 0 then
			return dy
		end

		return 0
	end

	--- The mover: puts a top bar's name under the bar and its marks below the name, for bars the update hook marked.
	-- Vanilla draws the name before the marks, so they move in the same draw. A name at any other y is another mod's,
	-- and then nothing moves. Set the moved flags before the writes they record, so an error can still be undone.
	-- tab: content health widget's content
	-- tab: name name pass's style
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
			-- Another mod put it there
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

			-- A hidden icon goes back to its base. Literal Blight Marks writes an icon's y only when it shows it, and a
			-- new y equal to the moved one would look unchanged
			if icon_style ~= nil then
				move_mark(icon_style, content[MARK_SHOW_IDS[i]] and dy or 0)
			end

			-- Literal Blight Marks only sizes the lines it uses, so an empty one doesn't count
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

	--- Takes the mover's move off a bar's marks and icons. Only for the update hook and the teardown, not the draw.
	-- tab: content health widget's content
	-- ?tab: style health widget's styles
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

	--- Puts the name back at vanilla's place if it is where the mover put it.
	-- tab: health health widget
	local function restore_boss_name(health)
		local name = health.style and health.style.text
		local name_offset = name and name.offset

		if name_offset and name_offset[2] == NAME_Y_UNDER then
			name_offset[2] = NAME_Y_VANILLA
		end

		health.content.healthbars_name_moved = nil
	end

	--- Puts a top bar's name and marks back where vanilla had them.
	-- tab: health health widget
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

	--- Returns whether a boss has a Toughness bar, by vanilla's own test, once per target.
	-- Not from the widget's visible flag: vanilla clears it when the boss dies, which would move the rows. A deleted boss
	-- extension is skipped, as it errors on every method read.
	-- tab: target boss element's target
	-- treturn: bool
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

	--- Returns whether another mod drew a boss bar in a line below the top one.
	-- Vanilla's bars 3 to 6 don't count, as they are on their own node.
	-- tab: widget_groups boss element's widget groups
	-- int: num_bars number of bars shown
	-- treturn: bool
	boss_lower_line = function(widget_groups, num_bars)
		for i = 3, num_bars do
			local widget_group = widget_groups[i + 1]
			local health = widget_group and widget_group.health

			if health and health.scenegraph_id == "health_bar" then
				local offset = health.offset

				if offset and offset[2] > 0 then
					return true
				end
			end
		end

		return false
	end

	--- Decides, in every update, whether a bar's name and marks go under it, and puts back what was moved if not.
	-- They go there on the top line without a line below, with the indicators on, an untouched name and a working mover.
	-- tab: widget_group a boss bar's widgets
	-- ?tab: widget indicator widget
	-- tab: target boss element's target
	-- bool: under_on whether the indicators are shown with a kind enabled
	-- bool: lower whether another mod has a line below the top one
	-- bool: two_rows whether a DoT kind and a debuff kind are enabled
	-- treturn: ?param row key, false or ROW_LIFT with the name under the bar, nil otherwise
	-- treturn: ?number top of the reserved rows from the bar's centre, nil if it reserves none
	boss_top_mode = function(widget_group, widget, target, under_on, lower, two_rows)
		local health = widget_group.health

		if not health then
			return nil, nil
		end

		local content = health.content

		if health.scenegraph_id ~= "health_bar" then
			-- Bars 3 to 6: only puts back a group that moved here with a moved name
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

	--- Returns the push that a bar under a top bar needs to clear its name and marks.
	-- With Literal Blight Marks it uses the bottom the mover recorded, which is a frame late after a change.
	-- tab: widget_group top bar's widgets
	-- ?int: marks number of grudge marks of its boss
	-- bool: under whether its name and marks are under the bar
	-- treturn: int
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

	--- Makes a boss element's record: its nodes' places, the HUD elements that can cover the rows, and the push.
	-- Without the nodes' places it is blocked and never moves them. It is kept outside the element because UIThrottle
	-- scans an element's fields.
	-- tab: self boss element
	-- ?tab: old record of an older version, whose push is kept so it can be undone
	-- treturn: tab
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

	--- Returns a boss element's record, made at its first active update.
	-- tab: self boss element
	-- treturn: tab
	boss_push_record = function(self)
		local record = boss_push_records[self]

		if record ~= nil and record.version == RECORD_VERSION then
			return record
		end

		return new_boss_push_record(self, record)
	end

	--- Returns whether the compass will show, decided as its own first update will.
	-- That can come after the boss element's first update. If the compass counted as hidden there, the boss bars' rows
	-- would cover it for a moment before they move down.
	-- treturn: bool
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

	--- Returns how far down other HUD elements reach over the boss bars.
	-- A hidden compass keeps its last value, so its visibility counts too. The banner always counts, as the communication
	-- wheel hides it only for a moment.
	-- tab: record boss element's record
	-- ?tab: render_settings render settings of the update
	-- treturn: number y in the boss element's units, 0 for none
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

	local UIScenegraph

	--- Returns the game's scenegraph module, required at its first use.
	-- treturn: tab
	local function get_scenegraph()
		local scenegraph_module = UIScenegraph

		if scenegraph_module == nil then
			scenegraph_module = require("scripts/managers/ui/ui_scenegraph")
			UIScenegraph = scenegraph_module
		end

		return scenegraph_module
	end

	local push_blocked_logged = false

	--- Takes Healthbars' push off the nodes and never moves them again, because another mod moved one.
	-- The push is subtracted, so the other mod's move stays.
	-- tab: record boss element's record
	-- tab: scenegraph boss element's scenegraph
	-- ?tab: health_bar_position position of the top bars' node
	-- ?tab: extra_position position of the node of bars 3 to 6
	-- ?number: scale render scale, nil for the last move's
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

	--- Moves the boss HUD's two nodes to their definition's y plus the push, while they are where Healthbars left them.
	-- Vanilla only recomputes the scenegraph on its own flag, so do it here. It errors on unknown nodes, so read raw.
	-- tab: self boss element
	-- tab: record boss element's record
	-- number: push push to apply
	-- ?tab: render_settings render settings of the update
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

	--- Moves the boss HUD down while another HUD element is over the top bars' rows, once per update.
	-- A larger push starts at once. A smaller one waits FALL_DELAY, which starts over when the larger one comes back.
	-- tab: self boss element
	-- tab: record boss element's record
	-- number: dt seconds since the last update, including those UIThrottle skipped
	-- ?number: t HUD time
	-- ?tab: render_settings render settings of the update
	-- ?number: top_rel top of the reserved rows from the bars' centre, nil for none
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

		if want == target and record.applied == target then
			if record.fall ~= 0 then
				record.fall = 0
			end

			return
		end

		-- UIThrottle's bypass and rate 0 set fps to false and leave the skipped time out of dt
		if t ~= nil and last_t ~= nil then
			local throttle = rawget(self, "_ui_throttle_timer")

			if type(throttle) == "table" and throttle.fps == false then
				dt = t - last_t
			end
		end

		-- Snap with the indicators off, at the first update, after missed updates (element inactive or HUD hidden), and
		-- when a bar newly reserves rows, or higher ones that need a larger push, as the bar appears at once
		if top_rel == nil or t == nil or last_t == nil or t - last_t - dt > SNAP_EPS or last_rel == nil or
			top_rel < last_rel and want > record.applied then
			record.target, record.fall = want, 0

			return set_boss_push(self, record, want, render_settings)
		end

		if want > target then
			record.target, record.fall, record.from, record.ease = want, 0, record.applied, 0
			-- Below the applied push, a larger target still moves the HUD up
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

	--- Puts the boss HUD's nodes back and lets the next active update decide afresh.
	-- tab: element boss element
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

			-- Vanilla's next update then computes the scenegraph again, at the scale of that moment
			element._update_scenegraph = true
		end

		record.applied, record.target, record.fall = 0, 0, 0
	end

	-- For the in-game tests
	mod._boss_push_records = boss_push_records
	mod._boss_occupant_bottom = boss_occupant_bottom

	-- This load's mover, as in mod.on_enabled, which the tests never call
	boss_marks.move, boss_marks.failed, boss_marks.error = move_boss_top, nil, nil
end

--- Hides a boss element's indicators and puts everything Healthbars moved there back.
-- ?tab: boss_health boss element
local function hide_boss_indicators_of(boss_health)
	local widget_groups = usable_element(boss_health) and boss_health._widget_groups
	local hide_indicator = Core.hide_vanilla_boss_indicator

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

		if widget_group and boss_pushed_groups[widget_group] then
			push_boss_group(widget_group, 0)
		end

		if widget_group and widget_group.health then
			restore_boss_top_group(widget_group.health)
		end
	end

	restore_boss_push(boss_health)
end

--- Returns an element of the player's HUD and of the spectator HUD.
-- string: element_name element's class name
-- treturn: ?tab from the player's HUD
-- treturn: ?tab from the spectator HUD
local function hud_elements(element_name)
	local ui_manager = Managers.ui
	local hud = live_hud(ui_manager and ui_manager:get_hud())
	local spectator_hud = live_hud(ui_manager and rawget(ui_manager, "_spectator_hud"))

	return hud and hud:element(element_name), spectator_hud and spectator_hud:element(element_name)
end

--- Hides the indicators on the boss elements of both HUDs and on the last one updated.
local function hide_existing_boss_indicators()
	local own, spectator = hud_elements("HudElementBossHealth")

	hide_boss_indicators_of(own)
	hide_boss_indicators_of(spectator)

	local tracked = mod._boss_health_element

	if tracked ~= own and tracked ~= spectator then
		hide_boss_indicators_of(tracked)
	end
end

--- Stops the healthbars above enemies.
-- DMF has already removed the HUD element. Detaching here too covers one it lost track of.
-- bool: restore_vanilla_bars whether the Psykhanium's enemies get their vanilla bars back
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

--- Removes Healthbars from the HUDs and Animation Events, when the mod is disabled and before a reload.
-- bool: restore_vanilla_bars as in teardown_r. Not for a reload, where the new load takes the enemies over
local function teardown(restore_vanilla_bars)
	teardown_r(restore_vanilla_bars)

	mod._world_markers = nil
	reset_unit_caches()
	unregister_animation_events_definitions(get_mod("animation_events"))
	hide_existing_boss_indicators()
	mod._boss_health_element = nil
	-- The trampoline stays in vanilla's definitions and does nothing without a mover
	boss_marks.move = nil
end

--- Returns whether a setting decides which enemies have a bar.
-- string: setting_id changed setting
-- treturn: bool
local function setting_requires_marker_resync(setting_id)
	if setting_id == "only_active_in_psykhanium" or setting_id == "psykhanium_healthbar_behavior" or
		enemy_enabled_setting_ids[setting_id] then
		return true
	end

	return false
end

migrate_enemy_feature_settings()
cache_breed_features()
current_psykhanium_behavior()

--- Notes when a stagger ends, for the Stagger indicator. Behaviour trees only run on the host.
-- tab: _self unused
-- param: unit enemy unit
-- tab: _breed unused
-- tab: _blackboard unused
-- ?tab: scratchpad stagger action's scratchpad
local function on_stagger_enter(_self, unit, _breed, _blackboard, scratchpad)
	local stagger_time = scratchpad and scratchpad.stagger_time

	if unit and stagger_feature_enabled() and type(stagger_time) == "number" then
		mod._stagger_end_times[unit] = stagger_time
	end
end

--- Forgets a stagger that is over.
-- tab: _self unused
-- param: unit enemy unit
local function on_stagger_leave(_self, unit)
	if unit then
		mod._stagger_end_times[unit] = nil
		clear_estimated_stagger(unit)
	end
end

--- Hooks that are registered when their feature is first on, and then switched with it.
-- Every call through a DMF hook costs time and memory, and DMF can't remove one. `active` mirrors DMF's state.
local OPTIONAL_HOOKS = {
	{
		needed = stagger_feature_enabled,
		targets = { { "BtStaggerAction", "enter", on_stagger_enter }, { "BtStaggerAction", "leave", on_stagger_leave } },
	},
}

--- Registers, enables or disables the optional hooks as their features need them.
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

--- Notes that DMF switched all of the mod's hooks, which it does when it enables or disables the mod.
-- bool: active whether they are on now
local function set_optional_hooks_active(active)
	for i = 1, #OPTIONAL_HOOKS do
		local optional_hook = OPTIONAL_HOOKS[i]

		if optional_hook.registered then
			optional_hook.active = active
		end
	end
end

--- DMF event: a setting changed.
-- string: setting_id changed setting
mod.on_setting_changed = function(setting_id)
	Core.on_settings_changed()
	refresh_cached_settings()
	cache_breed_features()
	refresh_colors()
	current_psykhanium_behavior()

	if not mod:is_enabled() then
		return
	end

	runtime.refresh_cfg()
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

--- On the options page, an enemy's switch for a feature that is off in the General tab is hidden.
-- DMF calls the hooked function when the page opens, a switch with settings below it changes or settings are reset.
local options_page = get_mod("DMF")

if options_page and type(options_page.update_mod_options_visibility) == "function" then
	--- Reads one of Healthbars' settings.
	-- string: setting_id setting
	-- treturn: param
	local function get(setting_id)
		return mod:get(setting_id)
	end

	mod:hook(options_page, "update_mod_options_visibility", function(func, self, options_templates, mod_name)
		local changed = func(self, options_templates, mod_name)

		if mod_name and mod_name ~= "Healthbars" then
			return changed
		end

		local widget_sets = options_templates and options_templates.dynamic_widget_sets

		return EnemyFeatures.hide_unavailable(widget_sets and widget_sets.Healthbars, "Healthbars", get) or changed
	end)
else
	options_page = nil
end

--- DMF event: the mod was disabled. Its hooks are off by now, so they don't block the vanilla bars given back.
mod.on_disabled = function()
	set_optional_hooks_active(false)
	teardown(true)

	-- The page can be open, and it shows a disabled mod's settings too
	if options_page then
		mod:hook_enable(options_page, "update_mod_options_visibility")
	end
end

--- DMF event: runs before a mods reload and when the game closes. Closing destroys the HUDs anyway.
-- bool: exit_game whether the game closes
mod.on_unload = function(exit_game)
	if not exit_game then
		teardown(false)
	end
end

--- DMF event: the mod was enabled. In a mission its HUD element is attached by now.
-- Without a HUD, at a game start, the first HUD's element scans the enemies itself.
mod.on_enabled = function()
	boss_marks.move = not boss_marks.failed and move_boss_top or nil
	Core.on_settings_changed()
	refresh_cached_settings()
	current_psykhanium_behavior()
	set_optional_hooks_active(true)
	sync_optional_hooks()
	sync_animation_events()

	local world_markers = current_world_markers()

	track_world_markers(world_markers)
	runtime.listen_hud(true)
	resync_existing_healthbars()
end

--- DMF event: the settings were reset. on_setting_changed has run for each one, so only the caches are left.
mod.on_settings_reset = function()
	Core.on_settings_changed()
	runtime.refresh_cfg()
end

--- DMF event: picks up settings that changed without a notification.
mod.on_game_state_changed = function()
	Core.on_settings_changed()
	refresh_cached_settings()
	runtime.refresh_cfg()
end

--- Runs before Healthbars' element of the same HUD is created, which then scans the enemies itself.
mod:hook_safe("HudElementWorldMarkers", "init", function(self)
	track_world_markers(self)
	reset_unit_caches()
	current_psykhanium_behavior()
	-- on_game_state_changed may have read a changed setting without switching these
	sync_optional_hooks()
	resync_existing_healthbars()
end)

--- Element references must not outlive their HUD.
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

--- Runs inside require() and can't be disabled, so it checks every table it touches.
mod:hook_require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions", function(instance)
	-- The trampolines go in first, with their own checks, so a missing size below doesn't stop them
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
		single.healthbars_indicators = Core.create_vanilla_boss_indicator_definition(health_bar_width, 0)
	end

	if left then
		left.healthbars_indicators =
			Core.create_vanilla_boss_indicator_definition(health_bar_width_small, -small_bar_center_offset)
	end

	if right then
		right.healthbars_indicators =
			Core.create_vanilla_boss_indicator_definition(health_bar_width_small, small_bar_center_offset)
	end
end)

local update_vanilla_boss_indicator = Core.update_vanilla_boss_indicator
local boss_indicators_shown = Core.boss_indicators_shown
local refresh_boss_status = Core.refresh_boss_status

--- Returns the definition of the indicator widget for bars 3 to 6, which vanilla only makes once it needs them.
-- The mark healthbars_dynamic in its content tells these widgets from other mods' copies of the static ones.
-- treturn: ?tab nil when the game's settings lack the bar width
local function dynamic_boss_indicator_definition()
	local HudElementBossHealthSettings = require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings")
	local size_extra = type(HudElementBossHealthSettings) == "table" and HudElementBossHealthSettings.size_extra
	local width = type(size_extra) == "table" and size_extra[1]

	if type(width) ~= "number" then
		return nil
	end

	return Core.create_vanilla_boss_indicator_definition(width, 0, "extra_anchor_center",
		{ healthbars_dynamic = true })
end

local DYNAMIC_BOSS_INDICATOR_DEFINITION = dynamic_boss_indicator_definition()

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

--- Places an indicator widget where its bar's health widget is.
-- By value, as vanilla writes into the health widget's own offset table.
-- tab: widget indicator widget
-- tab: health health widget
local function follow_boss_bar(widget, health)
	local offset, bar_offset = widget.offset, health.offset

	widget.scenegraph_id = health.scenegraph_id

	if offset and bar_offset then
		offset[1], offset[2] = bar_offset[1], bar_offset[2]
	end
end

--- Makes the indicator widget of a bar in groups 4 and up. The update hook asks every frame while there is none.
-- tab: element boss element
-- tab: widget_group a boss bar's widgets
-- int: widget_group_index index of the group
-- treturn: ?tab nil with the indicators off, for another mod's bar, or without the definition or node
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

	local definitions = element._definitions
	local scenegraph_definition = type(definitions) == "table" and definitions.scenegraph_definition

	if type(scenegraph_definition) ~= "table" or scenegraph_definition[scenegraph_id] == nil then
		return nil
	end

	local k = widget_group_index - 3
	local widget = element:_create_widget(DYNAMIC_BOSS_INDICATOR_NAMES[k] or "healthbars_indicators_dynamic_" .. k,
		definition)

	-- Parked before anything else can fail, so the next frame makes no second widget
	widget.visible = false
	parked_boss_indicators[widget_group] = widget
	follow_boss_bar(widget, health)

	return widget
end

--- Updates the boss bars' indicators and layout and the move of the boss HUD, after vanilla's own update.
-- Groups 2 and 3, the top bars, come first in the loop, so bars 3 to 6 read their needs of the same frame.
mod:hook_safe("HudElementBossHealth", "update", function(self, dt, t, ui_renderer, render_settings)
	-- Compared with false, so the indicators keep working if a patch renames the field
	if self._is_active == false then
		return
	end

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
		-- Every kind just went off, or a Psykhanium setting took the indicators away: put every group back, once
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

	-- Top of the reserved rows, the top bars' needs and centres, and how near to one a bar below needs its push
	local top_rel, need2, need3, x2, x3, reach

	for i = 1, num_bars do
		local widget_group_index = num_active_targets > 1 and i + 1 or i
		local widget_group = widget_groups[widget_group_index]
		local widget = widget_group and boss_indicator_of(widget_group)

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
			update_vanilla_boss_indicator(widget, target, dt, ui_renderer, widget_group.health, top_key, t)
			-- After the write, which shows or hides the widget
			place_boss_indicator(widget_group, widget)
		end

		if widget_group_index == 2 or widget_group_index == 3 then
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
			-- Bars 3 to 6: the larger need of the top bars near them, only on vanilla's centre node
			local push = 0
			local health = widget_group.health

			if under_on and x2 and x3 and widget and widget.content.healthbars_dynamic == true and health and
				health.scenegraph_id == "extra_anchor_center" then
				reach = reach or math_abs(x3 - x2) * 0.5 + EXTRA_HALF

				local x = widget.offset[1]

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

--- Vanilla lays out bars 3 and up again whenever it adds one, so their indicators follow and pushes go back on.
-- Not left to the update hook, as vanilla's draw can do this in a frame without an update.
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

--- A new unit with health, on the host and on clients. ALIVE, HEALTH_ALIVE and the unit data are set by now.
mod:hook_safe(
	"HealthExtension",
	"init",
	function(self, _extension_init_context, unit, _extension_init_data, _game_object_data)
		runtime.on_health_extension(unit, self)
	end
)

mod:hook_safe(
	"HuskHealthExtension",
	"init",
	function(self, _extension_init_context, unit, _extension_init_data, _game_session, _game_object_id, _owner_id)
		runtime.on_health_extension(unit, self)
	end
)


mod:hook("HudElementWorldMarkers", "event_add_world_marker_unit", function(func, self, marker_type, unit, callback, data)
	if marker_type == "damage_indicator" then
		local behavior = current_psykhanium_behavior()

		if behavior and should_enable_marker(unit, behavior) then
			return
		end
	end

	return func(self, marker_type, unit, callback, data)
end)

-- Its validation keeps the element out of the spectator HUD and the hubs (HealthbarsRuntime.lua)
mod:register_hud_element(runtime.element_settings)
