local mod = get_mod("NumericUI")
local HudElementPlayerAbilitySettings =
	require("scripts/ui/hud/elements/player_ability/hud_element_player_ability_settings")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local FixedFrame = require("scripts/utilities/fixed_frame")
local ProjectileTemplates = require("scripts/settings/projectile/projectile_templates")
local StimmFieldCrateUnitTemplate =
	require("scripts/extension_systems/unit_templates/broker_stimm_field_crate_deployable_unit_template")
local TalentSettings = require("scripts/settings/talent/talent_settings")

local math_floor = math.floor
local next = next
local pairs = pairs
local rawget = rawget
local string_format = string.format
local table_clear = table.clear
local table_clone = table.clone
local type = type

local ABILITY_COOLDOWN_FONT_SIZE_DEFAULT = 30
local ACTIVE_BUFF_SCAN_INTERVAL = 0.1
local CHORUS_ACTION_NAME = "action_zealot_channel"
local COMBAT_ABILITY_TYPE = "combat_ability"
local GRENADE_ABILITY_TYPE = "grenade_ability"
local BANNER_NETWORK_SPECIAL_RULE = "dauntless_banner_network"
local HOLY_FOG_UNIT_NAME = "content/characters/player/human/attachments_combat/smoke_fog/smoke_fog_volume_holy_grenade"

--- Settings each ability icon follows. Only a Sister Novitiate's Act of Faith puts an icon in the Blitz slot.
local ABILITY_SETTING_IDS = {
	cooldown_format = "ability_cooldown_format",
	disable_background_progress = "disable_ability_background_progress",
	font_size = "ability_cooldown_font_size",
	show_active_timer = "show_ability_active_timer",
}
local BLITZ_SETTING_IDS = {
	cooldown_format = "blitz_cooldown_format",
	disable_background_progress = "disable_blitz_background_progress",
	font_size = "blitz_cooldown_font_size",
	show_active_timer = "show_blitz_active_timer",
}

local ACTIVE_TIMER_ABILITY_TYPES = { COMBAT_ABILITY_TYPE, GRENADE_ABILITY_TYPE }
local NUM_ACTIVE_TIMER_ABILITY_TYPES = #ACTIVE_TIMER_ABILITY_TYPES
local active_timer_elements = {}

mod._ability_active_timer_elements = active_timer_elements

--- Buffs of combat abilities whose action code adds them, so the ability settings don't name them.
-- The Skitarius' Chordclaw is left out, as its buff only caps how long the claw can stay out.
local ACTIVE_BUFFS_BY_ABILITY = {
	veteran_combat_ability_stance = {
		"veteran_combat_ability_stance_master",
		"veteran_combat_ability_stance_master_increased_duration",
	},
	veteran_combat_ability_stance_improved = {
		"veteran_combat_ability_stance_master",
		"veteran_combat_ability_stance_master_increased_duration",
	},
	veteran_combat_ability_stealth = { "veteran_invisibility" },
	-- An allied Sister's Prayer counts too. The 10 s talent versions are left out, as only the first match is timed.
	dauntless_prayer = { "dauntless_prayer" },
}

local style = table_clone(UIFontSettings.hud_body)
style.text_horizontal_alignment = "center"
style.text_vertical_alignment = "center"

style.font_size = mod:get("ability_cooldown_font_size") or ABILITY_COOLDOWN_FONT_SIZE_DEFAULT

--- Vanilla loads these definitions with dofile, which hook_require doesn't see.
-- selene: allow(global_usage)
mod:hook(_G, "dofile", function(func, path)
	local instance = func(path)
	if path == "scripts/ui/hud/elements/player_ability/hud_element_player_ability_vertical_definitions" then
		instance.scenegraph_definition.cooldown = {
			parent = "slot",
			vertical_alignment = "center",
			horizontal_alignment = "center",
			size = HudElementPlayerAbilitySettings.ability_size,
			position = {
				0,
				0,
				10,
			},
		}
		instance.widget_definitions.cooldown_timer = UIWidget.create_definition({
			{
				value_id = "text",
				style_id = "text",
				pass_type = "text",
				-- A Sister Novitiate's empty Ability or Blitz slot never reaches the hooks below, so it shows this value for
				-- good. Without one, vanilla fills in "placeholder_text"
				value = "",
				style = style,
			},
		}, "cooldown")
	end
	return instance
end)

--- Returns the settings an ability icon follows.
-- tab: self ability HUD element
-- treturn: tab setting ids by purpose
local function _setting_ids(self)
	return self._ability_type == GRENADE_ABILITY_TYPE and BLITZ_SETTING_IDS or ABILITY_SETTING_IDS
end

--- Returns one of the extensions of the player an ability icon belongs to.
-- tab: self ability HUD element
-- string: system_name extension system
-- treturn: ?tab
local function _player_extension(self, system_name)
	local parent = self._parent
	local player = self._data and self._data.player

	if not parent or not player then
		return
	end

	return parent:get_player_extension(player, system_name)
end

--- Returns the seconds until an ability's next charge.
-- tab: self ability HUD element
-- treturn: ?number nil while no charge regenerates
local function _remaining_cooldown(self)
	local ability_extension = _player_extension(self, "ability_system")

	if not ability_extension then
		return
	end

	local buff_extension = _player_extension(self, "buff_system")

	return mod.ability_charge_time_remaining(ability_extension, buff_extension, self._ability_type)
end

--- Returns the regen progress of the next charge.
-- tab: self ability HUD element
-- treturn: ?number nil while regen is paused
local function _recharging_charge_progress(self)
	local ability_extension = _player_extension(self, "ability_system")
	local regen_progress_func = ability_extension and ability_extension.get_ability_resource_regen_progress
	local ability_type = self._ability_type

	if not regen_progress_func or ability_extension:is_ability_resource_regen_paused(ability_type) then
		return
	end

	return regen_progress_func(ability_extension, ability_type)
end

--- Names of the buffs that carry each ability's active effect, by ability name, or false without any.
local active_buff_names_by_ability = {}

--- Returns the buffs that carry an ability's active effect, collected once per ability.
-- tab: ability ability settings
-- treturn: tab|bool buff names as keys, or false without any
local function _active_buff_names(ability)
	local ability_name = ability.name
	local buff_names = active_buff_names_by_ability[ability_name]

	if buff_names ~= nil then
		return buff_names
	end

	buff_names = {}

	-- the buff a stance-like ability applies, and the buff whose duration vanilla's own ability HUD tracks
	local tweak_data = ability.ability_template_tweak_data
	local buff_to_add = tweak_data and tweak_data.buff_to_add

	if buff_to_add then
		buff_names[buff_to_add] = true
	end

	-- pause_resource_regen_settings was named pause_cooldown_settings before Darktide 1.14.0
	local pause_settings = ability.pause_resource_regen_settings or ability.pause_cooldown_settings
	local duration_tracking_buff = pause_settings and pause_settings.duration_tracking_buff

	if type(duration_tracking_buff) == "table" then
		for i = 1, #duration_tracking_buff do
			buff_names[duration_tracking_buff[i]] = true
		end
	elseif duration_tracking_buff then
		buff_names[duration_tracking_buff] = true
	end

	local extra_buff_names = ACTIVE_BUFFS_BY_ABILITY[ability_name]

	if extra_buff_names then
		for i = 1, #extra_buff_names do
			buff_names[extra_buff_names[i]] = true
		end
	end

	if next(buff_names) == nil then
		buff_names = false
	end

	active_buff_names_by_ability[ability_name] = buff_names

	return buff_names
end

--- Returns the running buff that carries an ability's active effect.
-- tab: self ability HUD element
-- treturn: ?tab
local function _find_active_buff(self)
	local buff_extension = _player_extension(self, "buff_system")

	if not buff_extension then
		return
	end

	local buff_names = self._numericui_active_buff_names
	local buffs = buff_extension:buffs()

	for i = 1, #buffs do
		local buff = buffs[i]

		if buff_names[buff:template_name()] then
			return buff
		end
	end
end

--- Returns the seconds left on the ability's live buff.
-- tab: self ability HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _buff_time_remaining(self, t)
	local buff = self._numericui_active_buff

	-- a deleted buff ended early or was replaced by a recast, so look for its successor straight away
	if buff and rawget(buff, "__deleted") then
		buff = nil
		self._numericui_active_buff = nil
		self._numericui_active_buff_scan_t = nil
	end

	if not buff then
		local scan_t = self._numericui_active_buff_scan_t

		if scan_t and t < scan_t then
			return
		end

		buff = _find_active_buff(self)
		self._numericui_active_buff = buff
		self._numericui_active_buff_scan_t = t + ACTIVE_BUFF_SCAN_INTERVAL

		if not buff then
			return
		end
	end

	-- Scrier's Gaze and Precision Stance have no duration; they end on peril or when their resource runs out
	local duration = buff:duration()

	if duration then
		return buff:start_time() + duration - t
	end
end

--- Returns the seconds left on Chorus, which lasts as long as its channel action.
-- tab: self ability HUD element
-- number: t fixed time
-- treturn: number zero or less while it isn't running
local function _chorus_time_remaining(self, t)
	local unit_data_extension = _player_extension(self, "unit_data_system")
	local weapon_action_component = unit_data_extension and unit_data_extension:read_component("weapon_action")

	if weapon_action_component and weapon_action_component.current_action_name == CHORUS_ACTION_NAME then
		return weapon_action_component.end_t - t
	end
end

--- Returns the seconds left on the Telekine Shield that runs out first.
-- tab: self ability HUD element
-- treturn: ?number nil while it isn't running
local function _telekine_shield_time_remaining(self)
	local extension_manager = Managers.state.extension
	local force_field_system = extension_manager and extension_manager:system("force_field_system")
	local player = self._data.player
	local player_unit = player and player.player_unit

	if not force_field_system or not player_unit then
		return
	end

	local remaining

	for _, extension in pairs(force_field_system:unit_to_extension_map()) do
		if extension.owner_unit == player_unit then
			local shield_remaining = extension:remaining_duration()

			if shield_remaining and shield_remaining > 0 and (not remaining or shield_remaining < remaining) then
				remaining = shield_remaining
			end
		end
	end

	return remaining
end

--- End times of the local player's Nuncio-Aquila drones and Stimm Field crates, by unit.
-- Both lifetimes run on the server only, so a client's timers are estimates.
local drone_end_times = {}
local stimm_field_end_times = {}

--- Returns the local player's unit if they own a unit.
-- param: unit placed unit
-- treturn: ?param nil for any other owner
local function _local_player_owner_unit(unit)
	local owner = Managers.state.player_unit_spawn:owner(unit)

	if owner and owner == Managers.player:local_player(1) then
		return owner.player_unit
	end
end

--- Returns the seconds until the first of the tracked units runs out.
-- Units the local player no longer owns are dropped.
-- tab: end_times end time by unit
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _tracked_time_remaining(end_times, t)
	-- a ready Act of Faith is watched every frame, mostly with nothing placed
	if next(end_times) == nil then
		return
	end

	local player_unit_spawn_manager = Managers.state.player_unit_spawn
	local local_player = Managers.player:local_player(1)
	local remaining

	for unit, end_t in pairs(end_times) do
		local unit_remaining = end_t - t

		if
			unit_remaining <= 0
			or not player_unit_spawn_manager
			or player_unit_spawn_manager:owner(unit) ~= local_player
		then
			end_times[unit] = nil
		elseif not remaining or unit_remaining < remaining then
			remaining = unit_remaining
		end
	end

	return remaining
end

--- Returns the seconds left on the Nuncio-Aquila that runs out first.
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _drone_time_remaining(_self, t)
	return _tracked_time_remaining(drone_end_times, t)
end

--- Returns the seconds left on the Stimm Field that runs out first.
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _stimm_field_time_remaining(_self, t)
	return _tracked_time_remaining(stimm_field_end_times, t)
end

local area_buff_drone = ProjectileTemplates.area_buff_drone
local area_buff_drone_deployable = area_buff_drone and area_buff_drone.deployable

if area_buff_drone_deployable and area_buff_drone_deployable.deploy_func then
	-- the server registers the drone's lifetime job here, and clients run the same function when they see it deploy
	mod:hook_safe(area_buff_drone_deployable, "deploy_func", function(_world, _physics_world, unit)
		if mod.setting("show_ability_active_timer") and _local_player_owner_unit(unit) then
			drone_end_times[unit] = FixedFrame.get_latest_fixed_time()
				+ TalentSettings.adamant.blitz_ability.drone.duration
		end
	end)
end

--- Starts the timer of a Stimm Field crate the local player placed.
-- param: unit crate unit
local function _track_stimm_field(unit)
	if not mod.setting("show_ability_active_timer") then
		return
	end

	local owner_unit = _local_player_owner_unit(unit)

	if not owner_unit then
		return
	end

	-- the life time ProximityBrokerStimmField.init picks
	local settings = TalentSettings.broker.combat_ability.stimm_field
	local talent_extension = ScriptUnit.has_extension(owner_unit, "talent_system")
	local life_time = talent_extension
			and talent_extension:has_special_rule("broker_stimm_field_linger")
			and settings.sub_1_life_time
		or settings.life_time

	stimm_field_end_times[unit] = FixedFrame.get_latest_fixed_time() + life_time
end

--- As the server, which registers the field's lifetime job when the crate has spawned.
mod:hook_safe(StimmFieldCrateUnitTemplate, "local_unit_spawned", _track_stimm_field)

--- As a client.
mod:hook_safe(StimmFieldCrateUnitTemplate, "husk_init", _track_stimm_field)

--- Returns the seconds left on the smoke cloud of the Sister Novitiate's Holy Grenade.
-- tab: self ability HUD element
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _holy_fog_time_remaining(self, t)
	return mod.smoke_fog_time_remaining(self._data.player, t, HOLY_FOG_UNIT_NAME)
end

local dauntless_talent_settings = TalentSettings.dauntless
local banner_settings = dauntless_talent_settings
	and dauntless_talent_settings.abilities
	and dauntless_talent_settings.abilities.banner
local banner_end_times = {}

--- Starts the timer of a Banner the local player placed, and updates the timers of their earlier ones.
-- tab: extension placed unit's predicted unit extension
local function _track_banner(extension)
	if not mod.setting("show_ability_active_timer") and not mod.setting("show_blitz_active_timer") then
		return
	end

	local unit = extension._unit

	-- the Buff Drone is placed the same way; only a banner carries this unit data, on the server and on clients
	if not unit or banner_end_times[unit] or not Unit.has_data(unit, "is_dauntless_banner") then
		return
	end

	local owner_unit = _local_player_owner_unit(unit)

	if not owner_unit then
		return
	end

	local t = FixedFrame.get_latest_fixed_time()
	local talent_extension = ScriptUnit.has_extension(owner_unit, "talent_system")

	if talent_extension and talent_extension:has_special_rule(BANNER_NETWORK_SPECIAL_RULE) then
		-- Banner Network keeps the other banners up and adds to the time they have left
		local extra_time = banner_settings.network_life_time_restored

		for banner_unit, end_t in pairs(banner_end_times) do
			if end_t > t then
				banner_end_times[banner_unit] = end_t + extra_time
			end
		end
	else
		-- otherwise placing a banner takes down the earlier ones
		table_clear(banner_end_times)
	end

	banner_end_times[unit] = t + banner_settings.unit_settings.life_time
end

--- Returns the seconds left on the Banner that runs out first.
-- number: t fixed time
-- treturn: ?number nil while it isn't running
local function _banner_time_remaining(_self, t)
	return _tracked_time_remaining(banner_end_times, t)
end

if banner_settings then
	-- As the server, which starts the banner's lifetime job here
	mod:hook_safe("PredictedUnitExtension", "server_consumed", _track_banner)

	-- As a client, told of the placement by the server
	mod:hook_safe("PredictedUnitExtension", "resolve_transform", _track_banner)
end

--- Timer functions of abilities whose effect is no buff on the player, by ability name.
local ACTIVE_TIME_FUNCS = {
	zealot_relic = _chorus_time_remaining,
	psyker_force_field = _telekine_shield_time_remaining,
	psyker_force_field_improved = _telekine_shield_time_remaining,
	psyker_force_field_dome = _telekine_shield_time_remaining,
	adamant_area_buff_drone = _drone_time_remaining,
	broker_ability_stimm_field = _stimm_field_time_remaining,
	dauntless_holy_grenade = _holy_fog_time_remaining,
	dauntless_banner = banner_settings and _banner_time_remaining,
}

--- Returns the function that reads the equipped ability's active time, cached on the element.
-- tab: self ability HUD element
-- treturn: ?func|bool false without a timed effect, nil until the ability extension is ready
local function _active_time_func(self)
	local time_func = self._numericui_active_time_func

	if time_func ~= nil then
		return time_func
	end

	local ability_extension = _player_extension(self, "ability_system")
	local ability = ability_extension and ability_extension:ability_is_equipped(self._ability_type)

	if not ability then
		return
	end

	-- the same test vanilla's ability icon uses for an Act of Faith's shared Faith pool
	self._numericui_is_act = ability.show_ability_resource_bar and ability.usage_cost_type == "resource" or false

	time_func = ACTIVE_TIME_FUNCS[ability.name]

	if not time_func then
		local buff_names = _active_buff_names(ability)

		self._numericui_active_buff_names = buff_names
		time_func = buff_names and _buff_time_remaining or false
	end

	self._numericui_active_time_func = time_func

	return time_func
end

--- Returns the seconds left on the ability's active effect.
-- tab: self ability HUD element
-- treturn: ?number nil while it isn't running
local function _active_time_remaining(self)
	local time_func = _active_time_func(self)
	local remaining = time_func and time_func(self, FixedFrame.get_latest_fixed_time())

	if remaining and remaining > 0 then
		return remaining
	end
end

--- Returns whether an ability's regeneration is paused.
-- tab: self ability HUD element
-- treturn: bool
local function _is_regen_paused(self)
	local ability_extension = _player_extension(self, "ability_system")

	return ability_extension ~= nil and ability_extension:is_ability_resource_regen_paused(self._ability_type)
end

--- Updates an ability icon's text: the active timer while its effect runs, otherwise the cooldown.
-- tab: self ability HUD element
local function _update_cooldown_text(self)
	local text_widget = self._widgets_by_name.cooldown_timer

	if not text_widget then
		return
	end

	local setting_ids = _setting_ids(self)

	-- the definition above reads the font size only when this file loads, so a changed setting is applied to the
	-- live widget here
	local font_size = mod.setting(setting_ids.font_size) or ABILITY_COOLDOWN_FONT_SIZE_DEFAULT
	local text_style = text_widget.style.text

	if text_style._numericui_font_size ~= font_size then
		text_style._numericui_font_size = font_size
		text_style.font_size = font_size
		text_widget.dirty = true
	end

	local content = text_widget.content

	if mod.setting(setting_ids.show_active_timer) then
		local active_time_remaining = _active_time_remaining(self)
		local time_func = self._numericui_active_time_func
		local needs_update_tick

		-- Vanilla only calls _set_progress while its progress moves, so mod.update keeps a running timer counting.
		-- It also waits for an effect that starts after its pause, and watches a ready Act that has a timed one.
		if active_time_remaining then
			needs_update_tick = (self._ability_progress or 0) >= 1 or _is_regen_paused(self)
		elseif time_func then
			needs_update_tick = self._numericui_is_act and (self._ability_progress or 0) >= 1
				or time_func ~= _buff_time_remaining and _is_regen_paused(self)
		end

		-- one element per slot, since a Sister Novitiate's Acts of Faith in both slots can run a timer at once
		local ability_type = self._ability_type

		if needs_update_tick then
			active_timer_elements[ability_type] = self
		elseif active_timer_elements[ability_type] == self then
			active_timer_elements[ability_type] = nil
		end

		if active_time_remaining then
			-- tenths of a second, so a running ability reads differently from the whole-second cooldown after it
			local tenths = math_floor(active_time_remaining * 10)

			-- the cooldown text below must be rebuilt once the ability ends
			content._numericui_last_value = nil

			if content._numericui_last_active_value ~= tenths then
				content._numericui_last_active_value = tenths
				content.text = string_format("%.1f", tenths / 10)
				text_widget.dirty = true
			end

			return
		end

		content._numericui_last_active_value = nil
	end

	local progress = self._ability_progress
	local on_cooldown = self._on_cooldown
	-- new_text stays nil while the displayed value is unchanged, so the
	-- retained widget is only re-rendered when the text actually changes
	local new_text

	-- since Darktide 1.13.0 vanilla reports a multi-charge ability as ready while it has a
	-- charge left, so read the progress of the recharging charge from the ability itself
	if not on_cooldown and self._has_more_than_one_charge and self._has_charges_left then
		progress = _recharging_charge_progress(self)
		on_cooldown = progress ~= nil
	end

	if not on_cooldown or not progress or progress >= 1 then
		content._numericui_last_value = nil
		new_text = " "
	else
		local cooldown_format = mod.setting(setting_ids.cooldown_format)

		if cooldown_format == "percent" then
			local percent = math_floor(progress * 100)
			if content._numericui_last_value ~= percent then
				content._numericui_last_value = percent
				new_text = string_format("%d%%", percent)
			end
		elseif cooldown_format == "time" then
			local time_remaining = _remaining_cooldown(self)

			if not time_remaining then
				content._numericui_last_value = nil
				new_text = " "
			elseif time_remaining <= 1 then
				content._numericui_last_value = nil
				new_text = string_format("%.1f", time_remaining)
			else
				local seconds = math_floor(time_remaining)
				if content._numericui_last_value ~= seconds then
					content._numericui_last_value = seconds
					new_text = string_format("%d", seconds)
				end
			end
		else
			content._numericui_last_value = nil
			new_text = " "
		end
	end

	if new_text and content.text ~= new_text then
		content.text = new_text
		text_widget.dirty = true
	end
end

--- Updates the active timers of ability icons whose progress stands still, called from mod.update.
-- A destroyed element errors on missing fields, so its setting is picked by its slot.
mod.update_ability_active_timer = function()
	for i = 1, NUM_ACTIVE_TIMER_ABILITY_TYPES do
		local ability_type = ACTIVE_TIMER_ABILITY_TYPES[i]
		local element = active_timer_elements[ability_type]

		if element then
			local setting_ids = ability_type == GRENADE_ABILITY_TYPE and BLITZ_SETTING_IDS or ABILITY_SETTING_IDS

			if rawget(element, "destroyed") or not mod.setting(setting_ids.show_active_timer) then
				active_timer_elements[ability_type] = nil
			else
				_update_cooldown_text(element)
			end
		end
	end
end

--- Shows an ability with a charge left as ready while regen is paused, which vanilla draws as empty.
-- tab: self ability HUD element
local function _update_paused_ready_progress(self)
	if self._ability_progress ~= 0 then
		return
	end

	local widget = self._widgets_by_name.ability
	local content = widget.content
	local duration_progress = not self._on_cooldown and _is_regen_paused(self) and 1 or 0

	if content.duration_progress ~= duration_progress then
		content.duration_progress = duration_progress
		widget.dirty = true
	end
end

--- Runs only while the icon's progress changes, so a timer beside a still icon is updated from mod.update.
mod:hook_safe("HudElementPlayerAbility", "_set_progress", function(self)
	local progress = self._ability_progress

	if mod.setting(_setting_ids(self).disable_background_progress) and progress < 1.0 then
		self._widgets_by_name.ability.content.duration_progress = 0.0
	end

	_update_paused_ready_progress(self)
	_update_cooldown_text(self)
end)

--- Vanilla updates the charge state only after _set_progress, so the text is updated again here.
mod:hook_safe("HudElementPlayerAbility", "_set_widget_state_colors", function(self)
	_update_paused_ready_progress(self)
	_update_cooldown_text(self)
end)

--- Hides the icon of a Sister Novitiate's empty slot by taking its widgets off the drawn list.
-- Vanilla only calls _set_empty before the icon's first draw, so nothing retained is left behind.
mod:hook_safe("HudElementPlayerAbility", "_set_empty", function(self)
	if not mod.setting("hide_empty_faith_abilities") then
		return
	end

	self._data._numericui_hidden = true

	table_clear(self._widgets)
end)

local shown_instance_data_tables = {}

--- Lays out the ability icons without a hidden empty one.
-- A lone Act by the crosshair takes the Ability's place.
mod:hook("HudElementPlayerAbilityHandler", "_align_abilities", function(func, self)
	local instance_data_tables = self._instance_data_tables
	local has_hidden = false

	for _, data in pairs(instance_data_tables) do
		if data._numericui_hidden then
			has_hidden = true

			break
		end
	end

	if not has_hidden then
		return func(self)
	end

	local num_shown = 0
	local shown_data

	for id, data in pairs(instance_data_tables) do
		if not data._numericui_hidden then
			shown_instance_data_tables[id] = data
			num_shown = num_shown + 1
			shown_data = data
		end
	end

	self._instance_data_tables = shown_instance_data_tables

	func(self)

	self._instance_data_tables = instance_data_tables

	table_clear(shown_instance_data_tables)

	if
		num_shown ~= 1
		or shown_data.scenegraph_id == "slot_combat_ability"
		or self:_is_showing_bottom_resource_bar()
	then
		return
	end

	local scenegraph = self._ui_scenegraph.slot_combat_ability

	if scenegraph then
		local position = scenegraph.position

		shown_data.instance:set_scenegraph_position(
			"slot",
			position[1],
			position[2],
			nil,
			scenegraph.horizontal_alignment,
			scenegraph.vertical_alignment
		)
	end
end)
