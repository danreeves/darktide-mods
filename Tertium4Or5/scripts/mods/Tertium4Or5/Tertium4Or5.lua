local mod = get_mod("Tertium4Or5")
local WeaponTemplates = require("scripts/settings/equipment/weapon_templates/weapon_templates")
local ProfileUtils = require("scripts/utilities/profile_utils")
local profiles = mod:persistent_table("profiles")
local Personalities = require("scripts/settings/character/personalities")
local BotSpawning = require("scripts/managers/bot/bot_spawning")
local Overheat = require("scripts/utilities/overheat")

local VANILLA_NUM_BOTS = 3
local NUM_VANILLA_BOT_PROFILES = 6

-- The "Enable 4 bots" checkbox became the num_bots slider
if mod:get("four_bots") ~= nil then
	if mod:get("four_bots") then
		mod:set("num_bots", 4)
	end
	mod:set("four_bots", nil)
end

for _, weapon_template in pairs(WeaponTemplates) do
	if table.array_contains(weapon_template.keywords, "ranged") then
		local attack_meta_data = {}
		for action_name, config in pairs(weapon_template.actions) do
			-- Plasma Guns start with shoot_charge, which fires by itself once fully charged
			if
				config.start_input == "shoot"
				or config.start_input == "shoot_pressed"
				or config.start_input == "shoot_charge"
			then
				attack_meta_data.fire_action_name = action_name
			end

			if config.start_input == "zoom" or config.start_input == "charge" then
				attack_meta_data.aim_action_name = action_name
			end

			if
				config.start_input == "zoom_shoot"
				or config.start_input == "zoom_shoot_pressed"
				or config.start_input == "shoot_pressed"
			then
				attack_meta_data.aim_fire_action_name = action_name
			end

			if config.start_input == "vent" or config.start_input == "zoom_release" then
				attack_meta_data.unaim_action_name = action_name
			end
		end
		weapon_template.attack_meta_data = attack_meta_data
	end
end

--- Builds an operative's dropdown text: name, gender, personality and class.
-- tab: profile operative profile with original_name set
-- treturn: string
local function character_option_text(profile)
	local gender_text = mod:localize("gender_female_abbreviation")
	if profile.gender == "male" then
		gender_text = mod:localize("gender_male_abbreviation")
	end

	local text = profile.original_name .. " " .. gender_text

	local lore = profile.lore
	local backstory = lore and lore.backstory
	local personality = backstory and Personalities[backstory.personality]
	if personality and personality.display_name then
		text = text .. " " .. Localize(personality.display_name)
	end

	local archetype = profile.archetype
	if archetype and archetype.archetype_name then
		local archetype_raw_name = Localize(archetype.archetype_name)
		text = text .. " " .. archetype_raw_name:sub(1, 1):upper() .. archetype_raw_name:sub(2)
	end

	return text
end

mod:hook("ProfilesService", "fetch_all_profiles", function(func, ...)
	local profiles_promise = func(...)

	profiles_promise:next(function(data)
		table.clear(mod.character_options)
		table.insert(mod.character_options, {
			text = mod:localize("none_option"),
			value = "none",
		})
		for _, profile in pairs(data.profiles) do
			profile.original_name = profile.name
			profiles[profile.character_id] = profile

			local success, text = mod:pcall(character_option_text, profile)
			if not success then
				text = tostring(profile.original_name or profile.character_id)
			end

			table.insert(mod.character_options, {
				text = text,
				value = profile.character_id,
			})
		end
		mod:info("Listed %d of %d operatives in the bot dropdowns", #mod.character_options - 1, #data.profiles)
	end)

	return profiles_promise
end)

mod:hook(ProfileUtils, "bot_character_name", function(func, profile)
	if profile.original_name then
		return profile.original_name
	end
	return func(profile)
end)

mod:hook("BotSynchronizerHost", "add_bot", function(func, self, local_player_id, player_profile)
	local num_bots = self:num_bots()
	local char_setting = "character_" .. num_bots + 1
	local char_id_or_none = mod:get(char_setting)

	if char_id_or_none == "none" then
		return func(self, local_player_id, player_profile)
	end

	local profile = profiles[char_id_or_none]

	if profile then
		return func(self, local_player_id, profile)
	end

	-- fallback
	return func(self, local_player_id, player_profile)
end)

--- DMF event: fetches the operatives again whenever the game enters StateLoading.
-- The ProfilesService hook above lists the result in the dropdowns.
-- string: status "enter" or "exit"
-- string: state game state class name
function mod.on_game_state_changed(status, state)
	if status == "enter" and state == "StateLoading" then
		local data_service = Managers.data_service
		if data_service then
			local profiles_service = data_service.profiles
			if profiles_service then
				profiles_service:fetch_all_profiles()
			end
		end
	end
end

-- mod.on_game_state_changed("enter", "StateLoading")

mod:hook("PlayerUnitSpawnManager", "_num_available_bot_slots", function(func, self, ...)
	return func(self, ...) + mod:get("num_bots") - VANILLA_NUM_BOTS
end)

--- Number of initial bots past 6, held back because vanilla and SoloPlay error on the 7th.
-- The next two hooks take them out of the queue before _handle_initial_bot_spawning and put them back after it,
-- so SoloPlay can replace that function whatever the hook order.
local num_overflow_bots = 0

--- Only init calls this, right before it spawns the initial bots.
mod:hook("PlayerUnitSpawnManager", "_validate_bot_backfill", function(func, self)
	func(self)
	num_overflow_bots = math.max(self._queued_bots_n - NUM_VANILLA_BOT_PROFILES, 0)
	self._queued_bots_n = self._queued_bots_n - num_overflow_bots
end)

--- Queues the extra bots for _handle_bot_spawning, which spawns one per frame.
mod:hook("PlayerUnitSpawnManager", "init", function(func, self, ...)
	num_overflow_bots = 0
	func(self, ...)
	if num_overflow_bots > 0 then
		self._queued_bots_n = self._queued_bots_n + num_overflow_bots
		num_overflow_bots = 0
	end
end)

--- _handle_bot_spawning passes nil once all 6 vanilla bot profiles are in use; reuse one of them.
mod:hook(BotSpawning, "spawn_bot_character", function(func, profile_name)
	if not profile_name then
		profile_name = BotSpawning.get_bot_config_identifier() .. "_bot_" .. math.random(NUM_VANILLA_BOT_PROFILES)
	end
	return func(profile_name)
end)

--- Names in overheat_configuration.thresholds for the top-level keys that vanilla looks up.
-- The Plasma Guns only have the nested names, so vanilla divides by nil and crashes when bot AI asks.
local NESTED_THRESHOLD_NAMES = {
	low_threshold = "low",
	high_threshold = "high",
	critical_threshold = "critical",
}

--- NaN fails every comparison, so bots neither fire nor vent a weapon whose heat can't be judged.
local UNKNOWN_HEAT = 0 / 0

--- Checks that a heat threshold is safe to divide by.
-- ?number: threshold value from the weapon template, possibly of another type
-- treturn: bool whether it is a positive, finite number
local function is_usable_threshold(threshold)
	return type(threshold) == "number" and threshold > 0 and threshold < math.huge
end

mod:hook(Overheat, "slot_percentage", function(func, unit, slot_name, threshold_type)
	local nested_name = NESTED_THRESHOLD_NAMES[threshold_type]
	local visual_loadout_extension = nested_name and ScriptUnit.has_extension(unit, "visual_loadout_system")
	local unit_data_extension = visual_loadout_extension and ScriptUnit.has_extension(unit, "unit_data_system")
	local configuration = unit_data_extension and Overheat.configuration(visual_loadout_extension, slot_name)

	if not configuration or is_usable_threshold(configuration[threshold_type]) then
		return func(unit, slot_name, threshold_type)
	end

	local thresholds = configuration.thresholds
	local threshold = type(thresholds) == "table" and thresholds[nested_name]
	local heat = unit_data_extension:read_component(slot_name).overheat_current_percentage

	if is_usable_threshold(threshold) and type(heat) == "number" then
		return heat / threshold
	end

	return UNKNOWN_HEAT
end)

mod:hook_require(
	"scripts/ui/hud/elements/team_panel_handler/hud_element_team_panel_handler_settings",
	function(settings)
		-- Sized for the num_bots maximum: this runs once per game launch, and slots without a player draw nothing
		settings.max_panels = mod.max_bots + 1
	end
)
