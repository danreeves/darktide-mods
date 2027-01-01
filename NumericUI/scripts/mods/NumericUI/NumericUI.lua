-- NumericUI
-- Description: Adds numbers to your HUD
-- Author: raindish
local mod = get_mod("NumericUI")

local table_find_by_key = table.find_by_key
local table_insert = table.insert
local ipairs = ipairs
local next = next
local pairs = pairs

local SETTINGS_SCHEMA_VERSION_ID = "settings_schema_version"
local SETTINGS_SCHEMA_VERSION = 2

local STIMM_SETTINGS_FROM_BLITZ = {
	blitz_cooldown_format = "stimm_cooldown_format",
	blitz_cooldown_font_size = "stimm_cooldown_font_size",
	blitz_cooldown_x_offset = "stimm_cooldown_x_offset",
	blitz_cooldown_y_offset = "stimm_cooldown_y_offset",
	disable_blitz_background_progress = "disable_stimm_background_progress",
}

--- Copies settings that a release moved, once, so the HUD looks the same after updating.
local function migrate_settings()
	local schema_version = mod:get(SETTINGS_SCHEMA_VERSION_ID)

	if type(schema_version) ~= "number" then
		schema_version = 0
	elseif schema_version >= SETTINGS_SCHEMA_VERSION then
		return
	end

	if schema_version < 1 then
		for blitz_setting_id, stimm_setting_id in pairs(STIMM_SETTINGS_FROM_BLITZ) do
			local value = mod:get(blitz_setting_id)

			if value ~= nil then
				mod:set(stimm_setting_id, value, false)
			end
		end
	end

	-- the team panels' golden health text came with the health text until it got a setting of its own
	if schema_version < 2 then
		local health_text = mod:get("health_text")

		if health_text ~= nil then
			mod:set("golden_health_text", health_text, false)
		end
	end

	mod:set(SETTINGS_SCHEMA_VERSION_ID, SETTINGS_SCHEMA_VERSION, false)
end

mod:io_dofile("NumericUI/scripts/mods/NumericUI/utils")

migrate_settings()
mod:io_dofile("NumericUI/scripts/mods/NumericUI/ImprovedDeployables")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/WhipIntoFrenzy")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/TeamPlayerPanel")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/PlayerAbility")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/PlayerWeapon")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/Interactions")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/AmmoPickupNotifications")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/Nameplates")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/MedicalCrate")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/BossHealth")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/PingMarkers")
mod:io_dofile("NumericUI/scripts/mods/NumericUI/CompanionNameplates")

local hud_elements = {
	{
		filename = "NumericUI/scripts/mods/NumericUI/HudElementDodgeCount",
		class_name = "HudElementDodgeCount",
		visibility_groups = {
			"tactical_overlay",
			"alive",
			"communication_wheel",
		},
	},
	{
		filename = "NumericUI/scripts/mods/NumericUI/HudElementMissionTimer",
		class_name = "HudElementMissionTimer",
		visibility_groups = {
			"tactical_overlay",
			"alive",
			"communication_wheel",
		},
	},
}

for _, hud_element in ipairs(hud_elements) do
	mod:add_require_path(hud_element.filename)
end

--- Adds NumericUI's own HUD elements before the HUD creates its elements.
mod:hook("UIHud", "init", function(func, self, elements, visibility_groups, params)
	for _, hud_element in ipairs(hud_elements) do
		if not table_find_by_key(elements, "class_name", hud_element.class_name) then
			table_insert(elements, {
				class_name = hud_element.class_name,
				filename = hud_element.filename,
				use_hud_scale = true,
				visibility_groups = hud_element.visibility_groups or {
					"alive",
				},
			})
		end
	end

	func(self, elements, visibility_groups, params)

	-- caught, since an error here would stop the HUD from being created
	mod:pcall(mod.preload_pickup_stimm_icons, self)
end)

--- Rebuilds the player HUD, so it picks up changed settings.
-- treturn: bool false while the HUD or the player isn't ready
local function recreate_hud()
	local ui_manager = Managers.ui

	if not ui_manager or not ui_manager._hud then
		-- UI manager or HUD is not ready, waiting...
		return false
	end
	local player_manager = Managers.player
	local player = player_manager:local_player(1)
	if not player then
		-- Local player is not ready, waiting...
		return false
	end
	local hud = ui_manager._hud
	local peer_id = player:peer_id()
	local local_player_id = player:local_player_id()
	local elements = hud._element_definitions
	local visibility_groups = hud._visibility_groups

	hud:destroy()
	-- as UIManager.destroy_player_hud does: element inits in the new HUD that ask for the current HUD
	-- (other mods' hooks) get nil, not the destroyed one, whose element lookups error
	ui_manager._hud = nil
	ui_manager:create_player_hud(peer_id, local_player_id, elements, visibility_groups)
	return true
end

local live_applied_settings = {
	dodge_count_x_offset = true,
	dodge_count_y_offset = true,
	dodge_timer_x_offset = true,
	dodge_timer_y_offset = true,
	dodge_timer_width = true,
	dodge_timer_height = true,
}

--- Settings read every frame, which need no HUD rebuild when they change.
local pickup_stimm_live_settings = {
	pickup_stimm_font_size = true,
	pickup_stimm_x_offset = true,
	pickup_stimm_y_offset = true,
	pickup_stimm_combat_color = true,
	pickup_stimm_celerity_color = true,
	pickup_stimm_concentration_color = true,
	pickup_stimm_med_color = true,
}

local RECREATE_HUD_DELAY = 0.25

local initialized = false
local recreate_hud_delay = 0
local ability_active_timer_elements = mod._ability_active_timer_elements
local pickup_stimms = mod._pickup_stimms

--- Updates the timers that run without a HUD update, and rebuilds the HUD once a requested rebuild is due.
-- number: dt seconds since the last frame
mod.update = function(dt)
	if ability_active_timer_elements and next(ability_active_timer_elements) then
		mod.update_ability_active_timer()
	end

	if pickup_stimms and pickup_stimms.active then
		mod.update_pickup_stimms()
	end

	if initialized then
		return
	end

	if recreate_hud_delay > 0 then
		recreate_hud_delay = recreate_hud_delay - dt
		return
	end

	initialized = recreate_hud()
end

--- Rebuilds the HUD after the mods have loaded or reloaded.
mod.on_all_mods_loaded = function()
	mod.flush_settings()

	initialized = false
	recreate_hud_delay = 0
	-- a reload during a pickup Stimm starts without it
	mod.rescan_pickup_stimms()
	if mod:get("show_medical_crate_radius") then
		local package_name = "content/levels/training_grounds/missions/mission_tg_basic_combat_01"
		Managers.package:load(package_name, "NumericUI")
	end
end

--- Applies a changed setting, with a HUD rebuild unless it is read live.
-- string: setting_id changed setting
mod.on_setting_changed = function(setting_id)
	mod.flush_settings()

	if live_applied_settings[setting_id] then
		mod._dodge_hud_dirty = true
		return
	end

	if pickup_stimm_live_settings[setting_id] then
		return
	end

	-- turned on, it looks for the Stimms already running; turned off, it takes its timers and slot away
	if setting_id == "show_pickup_stimm_active_timer" then
		mod.rescan_pickup_stimms()
	end

	-- the first of the two turned on starts tracking, and the second one takes over the counts
	if setting_id == "team_whip_into_frenzy_stacks" or setting_id == "nameplate_whip_into_frenzy_stacks" then
		mod.on_whip_setting_changed()
	end

	initialized = false
	recreate_hud_delay = RECREATE_HUD_DELAY
end

--- Catches up with the pickup Stimms and whips that were missed while NumericUI was turned off.
mod.on_enabled = function()
	mod.rescan_pickup_stimms()
	mod.reset_whip_tracker()
end

--- Clears what must not outlive a mission.
-- string: status "enter" or "exit"
-- string: state game state
mod.on_game_state_changed = function(status, state)
	if state == "GameplayStateRun" then
		-- Mission-scoped caches (Havoc modifiers, ammo pickup preview and notifications, the team's improved crates)
		-- must not survive a mission.
		mod._havoc_ammo_modifier = nil
		mod._pickup_preview_dirty = false
		mod.clear_ammo_pickup_notifications()
		mod.reset_improved_deployables()
		mod.reset_pickup_stimms()
		mod.reset_whip_tracker()
	end
end
