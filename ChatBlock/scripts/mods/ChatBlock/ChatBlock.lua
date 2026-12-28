local mod = get_mod("ChatBlock")
local WeaponTemplate = require("scripts/utilities/weapon/weapon_template")
local PlayerUnitVisualLoadout = require("scripts/extension_systems/visual_loadout/utilities/player_unit_visual_loadout")

local MELEE_WIELD_INPUT = PlayerUnitVisualLoadout.wield_input_from_slot_name("slot_primary")

mod.input_blocked = false
mod.chat_opening = false
mod.cinematic_active = false
mod.auto_melee_swap_blocked = false
mod.auto_melee_swap_requested = false
mod.auto_melee_swap_deferred = false

local auto_melee_swap = false
local auto_melee_swap_wait_for_reload = false
local auto_melee_swap_missions_only = false

--- Caches the settings at load and whenever one changes, as the input hook needs them several times per frame.
local function cache_settings()
	auto_melee_swap = mod:get("auto_melee_swap")
	auto_melee_swap_wait_for_reload = mod:get("auto_melee_swap_wait_for_reload")
	auto_melee_swap_missions_only = mod:get("auto_melee_swap_missions_only")
end

cache_settings()
mod.on_setting_changed = cache_settings

--- Game modes that aren't missions, besides the hubs, which never swap.
-- Any other mode counts as a mission: the prologue, mission types added later, and
-- Mortis Trials (survival), although those are played in the Psykhanium.
local NON_MISSION_GAME_MODES = {
	shooting_range = true,
	training_grounds = true,
}

--- Checks whether the swap to melee may happen here: never in the hubs, and only in missions if that option is on.
-- treturn: ?bool whether it may, nil while there is no game mode
local function auto_melee_swap_allowed()
	local game_mode_manager = Managers.state.game_mode

	return game_mode_manager
		and game_mode_manager:default_player_orientation() ~= "HubPlayerOrientation"
		and not (auto_melee_swap_missions_only and NON_MISSION_GAME_MODES[game_mode_manager:game_mode_name()])
end

--- Checks whether you alt-tabbed or have the Steam overlay open.
-- treturn: bool whether the game has lost the focus
local function focus_lost()
	return (IS_WINDOWS and not Window.has_focus()) or (HAS_STEAM and Managers.steam:is_overlay_active())
end

--- Checks whether the held weapon has a block action.
-- param: unit player unit
-- treturn: bool whether it can block
local function holding_block_weapon(unit)
	local unit_data = ScriptUnit.has_extension(unit, "unit_data_system")
	if not unit_data then
		return false
	end

	local weapon_action_component = unit_data:read_component("weapon_action")
	local weapon_template = WeaponTemplate.current_weapon_template(weapon_action_component)

	return weapon_template ~= nil and weapon_template.actions.action_block ~= nil
end

--- Checks whether a reload is running, by the action kinds vanilla treats as one.
-- Reloading shell by shell chains straight into the next shell, so this stays true until the last one.
-- tab: unit_data unit data extension of the player
-- treturn: bool whether a reload is running
local function ranged_reload_active(unit_data)
	local weapon_action_component = unit_data:read_component("weapon_action")
	local weapon_template = WeaponTemplate.current_weapon_template(weapon_action_component)
	local action_settings = weapon_template and weapon_template.actions[weapon_action_component.current_action_name]
	local action_kind = action_settings and action_settings.kind

	return action_kind == "reload_state" or action_kind == "reload_shotgun" or action_kind == "ranged_load_special"
end

--- Requests the swap to melee once when input becomes blocked, or defers it until a running reload is done.
-- Called on every input check while the swap is allowed. A swap still waiting when input is free again is dropped.
-- bool: blocked whether chat, a menu, the Steam overlay or an alt-tab blocks the input
local function auto_melee_swap_on_blocked(blocked)
	if not blocked then
		-- The block ended before the swap went through, so don't swap afterwards
		mod.auto_melee_swap_requested = false
		mod.auto_melee_swap_deferred = false
	elseif not mod.auto_melee_swap_blocked and auto_melee_swap then
		local player = Managers.player:local_player(1)
		if player then
			local unit = player.player_unit
			if unit then
				local unit_data = ScriptUnit.extension(unit, "unit_data_system")
				local inventory_component = unit_data:read_component("inventory")
				local wielded_slot = inventory_component.wielded_slot

				if wielded_slot ~= "slot_primary" then
					if auto_melee_swap_wait_for_reload and ranged_reload_active(unit_data) then
						-- The swap would cancel the reload, so hold it until the reload is done
						mod.auto_melee_swap_deferred = true
					else
						-- Use the normal wield input, as the server would correct a swap that is only made locally
						mod.auto_melee_swap_requested = true
					end
				end
			end
		end
	elseif mod.auto_melee_swap_deferred then
		-- Still blocked: hand over to the normal swap request once the reload is done
		local player = Managers.player:local_player(1)
		local unit = player and player.player_unit
		local unit_data = unit and ScriptUnit.has_extension(unit, "unit_data_system")

		if not (unit_data and ranged_reload_active(unit_data)) then
			mod.auto_melee_swap_deferred = false
			mod.auto_melee_swap_requested = true
		end
	end

	mod.auto_melee_swap_blocked = blocked
end

--- Drops a pending or deferred swap, so it can't go through after re-enabling the mod or in the next mission.
local function clear_auto_melee_swap_request()
	mod.auto_melee_swap_requested = false
	mod.auto_melee_swap_deferred = false
end

mod.on_disabled = clear_auto_melee_swap_request
mod.on_game_state_changed = clear_auto_melee_swap_request

mod:hook("HumanGameplay", "_input_active", function(func, ...)
	local input_active = func(...)

	mod.input_blocked = not input_active

	-- Chat only takes the input after this frame's gameplay input was sampled, so its opening frame counts as blocked
	local ui_manager = Managers.ui
	mod.chat_opening = input_active and ui_manager ~= nil and ui_manager:input_service():get("show_chat")

	mod.cinematic_active = Managers.state.cinematic:cinematic_active()

	if not auto_melee_swap or not auto_melee_swap_allowed() or mod.cinematic_active then
		mod.auto_melee_swap_blocked = false
		mod.auto_melee_swap_requested = false
		mod.auto_melee_swap_deferred = false
	elseif mod.input_blocked then
		-- Chat/menu block already implies the combined blocked state,
		-- so no focus/overlay polling is needed on this path.
		auto_melee_swap_on_blocked(true)
	else
		-- Input is otherwise active: only an alt-tab or Steam overlay
		-- transition can mean blocked here.
		auto_melee_swap_on_blocked(focus_lost())
	end

	-- While chat or a menu takes the input, the game samples the null input service, so typing doesn't move you.
	-- The _parse_input hook writes the block and the swap in afterwards.
	return input_active and not mod.chat_opening
end)

--- Writes the melee wield and the held block into the input buffer that is sent to the server.
-- Runs once per fixed frame, after the game sampled its input. That is cheaper than hooking every input lookup.
mod:hook_safe("HumanInputHandler", "_parse_input", function(self, input_cache, _input_service, index)
	local action_lookup = self._action_lookup

	if mod.auto_melee_swap_requested then
		-- The game drops a press that the running action doesn't allow in time, so keep pressing until melee is out
		local unit = self._player.player_unit
		local unit_data = unit and ScriptUnit.has_extension(unit, "unit_data_system")

		if unit_data and unit_data:read_component("inventory").wielded_slot ~= "slot_primary" then
			input_cache[action_lookup[MELEE_WIELD_INPUT]][index] = true
		else
			mod.auto_melee_swap_requested = false
		end
	end

	if mod.cinematic_active then
		return
	end

	-- Chat or some other menu is open, or you alt tabbed
	if not (mod.input_blocked or mod.chat_opening or focus_lost()) then
		return
	end

	-- Keep blocking if the current held weapon has a block action
	local unit = self._player.player_unit
	if unit and holding_block_weapon(unit) then
		input_cache[action_lookup.action_two_hold][index] = true
	end
end)
