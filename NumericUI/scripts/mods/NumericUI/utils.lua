local mod = get_mod("NumericUI")

local Ammo = require("scripts/utilities/ammo")
local PlayerCharacterConstants = require("scripts/settings/player_character/player_character_constants")

local table_clear = table.clear

--- Names of the weapon slots, from the constants, as a teammate's loadout doesn't list them by type.
local weapon_slot_names = {}

for slot_name in pairs(PlayerCharacterConstants.slot_configuration_by_type.weapon) do
	weapon_slot_names[#weapon_slot_names + 1] = slot_name
end

local num_weapon_slots = #weapon_slot_names

--- Returns whether the player is in the Mourningstar.
-- treturn: bool
mod._is_in_hub = function()
	local game_mode_name = Managers.state.game_mode:game_mode_name()
	local is_in_hub = game_mode_name == "hub"

	return is_in_hub
end

local setting_values = {}
local setting_cached = {}

--- Returns a setting's value, read from DMF once until flush_settings.
-- string: setting_id setting
-- treturn: param setting value
mod.setting = function(setting_id)
	if not setting_cached[setting_id] then
		setting_values[setting_id] = mod:get(setting_id)
		setting_cached[setting_id] = true
	end

	return setting_values[setting_id]
end

--- Forgets the cached settings, so each is read again.
mod.flush_settings = function()
	table_clear(setting_values)
	table_clear(setting_cached)
end

--- Returns the seconds until the Faith pool can pay for an Act of Faith.
-- tab: ability_extension local player's ability extension
-- string: ability_type slot of the Act
-- treturn: ?number nil when it already can, never can or isn't regenerating
local function _act_of_faith_time_remaining(ability_extension, ability_type)
	local resource_pool = ability_extension:get_target_ability_resource_pool(ability_type)
	local cost = ability_extension:get_ability_resource_cost_per_use(ability_type)
	local missing_resource = cost - ability_extension:remaining_ability_resource(resource_pool)

	if missing_resource <= 0 or ability_extension:is_ability_resource_regen_paused(resource_pool) then
		return
	end

	local max_resource = ability_extension:max_ability_resource(resource_pool)
	local pool_ability = ability_extension:ability_is_equipped(resource_pool)

	if cost > max_resource or not pool_ability then
		return
	end

	local regen_per_second = (pool_ability.resource_regen_per_second or 0)
		+ max_resource * (pool_ability.resource_regen_percent_per_second or 0)
		- ability_extension:get_ability_resource_cost_per_second(resource_pool)

	if regen_per_second <= 0 then
		return
	end

	return missing_resource / regen_per_second
end

--- Returns the seconds until an ability's next charge at its base recharge speed.
-- Only for the local player, as a teammate's extension errors on get_ability_resource_cost_per_second.
-- tab: ability_extension local player's ability extension
-- ?tab: buff_extension unused, keeps the callers' argument order
-- string: ability_type ability slot
-- treturn: ?number nil while no charge regenerates
mod.ability_charge_time_remaining = function(ability_extension, buff_extension, ability_type)
	local missing_resource_func = ability_extension.missing_ability_resource_until_next_charge

	if not missing_resource_func or not ability_type then
		return
	end

	local ability = ability_extension:ability_is_equipped(ability_type)

	if not ability then
		return
	end

	-- the same test vanilla's ability icon uses for an Act's shared Faith pool
	if ability.show_ability_resource_bar and ability.usage_cost_type == "resource" then
		return _act_of_faith_time_remaining(ability_extension, ability_type)
	end

	local missing_resource = missing_resource_func(ability_extension, ability_type)

	if
		not missing_resource
		or missing_resource <= 0
		or ability_extension:is_ability_resource_regen_paused(ability_type)
	then
		return
	end

	local max_resource = ability_extension:max_ability_resource(ability_type)
	local regen_per_second = (ability.resource_regen_per_second or 0)
		+ max_resource * (ability.resource_regen_percent_per_second or 0)
	local resource_cost_per_second = ability_extension:get_ability_resource_cost_per_second(ability_type)

	-- an active ability draining its own resource, like the Skitarius' Precision Stance, is spending its charge
	-- rather than recharging it, so there is nothing to count down, just as while regen is paused
	if resource_cost_per_second > 0 and ability_extension:is_ability_active(ability_type) then
		return
	end

	regen_per_second = regen_per_second - resource_cost_per_second

	if regen_per_second <= 0 then
		return
	end

	return missing_resource / regen_per_second
end

--- Returns the seconds until the first of a player's smoke clouds fades.
-- Clouds that a Mortis Trials boon keeps up for good are skipped.
-- tab: player owner of the clouds
-- number: t fixed time
-- ?string: unit_name unit of the only kind of cloud to count
-- treturn: ?number nil without one
mod.smoke_fog_time_remaining = function(player, t, unit_name)
	local extension_manager = Managers.state.extension
	local smoke_fog_system = extension_manager and extension_manager:system("smoke_fog_system")
	local player_unit_spawn_manager = Managers.state.player_unit_spawn

	if not smoke_fog_system or not player_unit_spawn_manager then
		return
	end

	local remaining

	for unit, extension in pairs(smoke_fog_system:unit_to_extension_map()) do
		if
			player_unit_spawn_manager:owner(unit) == player
			and not extension._is_infinite
			and (not unit_name or Unit.is_a(unit, unit_name))
		then
			local smoke_remaining = extension:remaining_duration(t)

			if smoke_remaining > 0 and (not remaining or smoke_remaining < remaining) then
				remaining = smoke_remaining
			end
		end
	end

	return remaining
end

--- Returns Havoc's ammo pickup modifier, read once per mission.
-- treturn: number
local function _havoc_ammo_modifier()
	local cached = mod._havoc_ammo_modifier

	if cached then
		return cached
	end

	local modifier = 1
	local game_mode_manager = Managers.state.game_mode
	local game_mode = game_mode_manager and game_mode_manager:game_mode()
	local havoc_extension = game_mode and game_mode.extension and game_mode:extension("havoc")

	if havoc_extension then
		modifier = havoc_extension:get_modifier_value("ammo_pickup_modifier") or 1
	end

	mod._havoc_ammo_modifier = modifier

	return modifier
end

--- Returns the ammo of the first weapon a player or teammate has that uses ammo.
-- param: unit player unit
-- treturn: ?number reserve, nil without such a weapon or before its ammo has synced
-- treturn: ?number maximum reserve
-- treturn: ?number ammo in the clips
-- treturn: ?number maximum in the clips
-- treturn: ?string weapon slot
mod.weapon_ammo_totals = function(unit)
	local unit_data_extension = ScriptUnit.has_extension(unit, "unit_data_system")

	if not unit_data_extension then
		return
	end

	for i = 1, num_weapon_slots do
		local slot_name = weapon_slot_names[i]
		local wieldable_component = unit_data_extension:read_component(slot_name)
		local max_ammo_reserve = wieldable_component and wieldable_component.max_ammunition_reserve

		if max_ammo_reserve and max_ammo_reserve > 0 then
			return Ammo.current_ammo_in_reserve(wieldable_component),
				max_ammo_reserve,
				Ammo.current_ammo_in_clips(wieldable_component),
				Ammo.max_ammo_in_clips(wieldable_component),
				slot_name
		end
	end
end

--- Returns the rounds an ammo pickup offers a weapon, with Havoc's modifier.
-- tab: pickup_data pickup settings
-- number: max_ammo_reserve weapon's maximum reserve
-- number: max_ammo_clip weapon's maximum in the clips
-- treturn: number
mod.pickup_ammo_amount = function(pickup_data, max_ammo_reserve, max_ammo_clip)
	local previous_modifier = pickup_data.modifier

	pickup_data.modifier = _havoc_ammo_modifier()

	local amount = pickup_data.ammo_amount_func(max_ammo_reserve, max_ammo_clip, pickup_data)

	pickup_data.modifier = previous_modifier

	return amount
end

--- Splits the rounds a pickup offers into rounds gained and wasted.
-- number: pickup_amount rounds offered
-- number: current_ammo rounds in the reserve and the clips
-- number: max_ammo maximum of both
-- treturn: number rounds gained
-- treturn: number rounds wasted
mod.split_pickup_ammo = function(pickup_amount, current_ammo, max_ammo)
	local missing_ammo = max_ammo - current_ammo

	if missing_ammo >= pickup_amount then
		return pickup_amount, 0
	elseif missing_ammo > 0 then
		return missing_ammo, pickup_amount - missing_ammo
	end

	return 0, pickup_amount
end
