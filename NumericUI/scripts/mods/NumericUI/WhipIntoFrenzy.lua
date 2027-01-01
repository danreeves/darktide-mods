local mod = get_mod("NumericUI")

--- Tracks teammates' Whip Into Frenzy stacks for the team panels (#359) and the nameplates (#400).
-- A client never gets a teammate's buffs, so their count is rebuilt from the particle, sound and hit reaction of each
-- whip and shown as "~2". The server reads the real buffs and shows "2". "?" means stacks may have been missed.

local TEAM_PANEL_SETTING_ID = "team_whip_into_frenzy_stacks"
local NAMEPLATE_SETTING_ID = "nameplate_whip_into_frenzy_stacks"
local BUFF_NAME = "dauntless_ally_hit_by_whip"
local ALLY_BOOST_EVENT = "wwise/events/player/play_dauntless_ability_whip_ally_boost"
local ALLY_PARTICLE = "content/fx/particles/weapons/whip/whip_holy_impact_effect_allies"
local UNKNOWN_TEXT = "?"
local PART_MATCH_DISTANCE = 0.05
--- Seconds a particle waits for its sound, and a sound for its hit reaction, before the hit's target is guessed.
local PAIRING_TIMEOUT = 1
local FALLBACK_DISTANCE = 2
local HIPS_OFFSET = 0.35
--- The server drops a stack on the first tick after its time is up, and its messages take a moment to arrive.
local UNKNOWN_MARGIN = 0.5
--- Nobody can whip yet when a mission has run this long, so tracking that starts earlier has seen every hit.
local FRESH_START_TIME = 5
local PRESENCE_CHECK_INTERVAL = 1

local math_abs = math.abs
local math_sqrt = math.sqrt
local pairs = pairs
local rawget = rawget
local table_clear = table.clear

--- Whether the team panels or the nameplates show the stacks.
local tracking = false
local resolved = false
local ready = false
local ally_boost_event_id = nil
local ally_particle_id = nil
local whip_talent = nil
local max_stacks = nil
local duration = nil
local unknown_duration = nil
local buff_icon = nil
local buff_icon_gradient_map = nil
local estimate_texts = {}
local exact_texts = {}

--- State of the current mission. Tracking can start before the gameplay clock, so its start is kept in main time.
local tracking_started_main_t = nil
local mission_known = false
local in_hub = false
local is_server = false
local unknown_until = 0
local whip_present = false
local presence_check_t = 0

local counts = {}
local starts = {}
local uncertain_until = {}

local part_caster = nil
local part_x, part_y, part_z = 0, 0, 0
local part_main_t = 0
local awaiting_caster = nil
local awaiting_x, awaiting_y = 0, 0
local awaiting_main_t = 0

--- Looks up the whip's buff, talent, sound and particle, once.
-- Without one of them, tracking stays off.
local function resolve()
	resolved = true

	local sounds = NetworkLookup.player_character_sounds
	local particles = NetworkLookup.player_character_particles
	-- a missing key errors in NetworkLookup's own __index
	ally_boost_event_id = sounds and rawget(sounds, ALLY_BOOST_EVENT)
	ally_particle_id = particles and rawget(particles, ALLY_PARTICLE)

	local template = require("scripts/settings/buff/buff_templates")[BUFF_NAME]
	local related_talents = template and template.related_talents

	max_stacks = template and template.max_stacks
	duration = template and template.duration
	buff_icon = template and template.hud_icon
	buff_icon_gradient_map = template and template.hud_icon_gradient_map
	whip_talent = related_talents and related_talents[1]
	ready = ally_boost_event_id ~= nil
		and ally_particle_id ~= nil
		and type(whip_talent) == "string"
		and type(max_stacks) == "number"
		and max_stacks >= 1
		and type(duration) == "number"
		and duration > 0

	if not ready then
		mod:info("Whip Into Frenzy stacks are off: the game no longer has the whip's buff, talent, sound or particle")

		return
	end

	unknown_duration = max_stacks * duration + UNKNOWN_MARGIN

	for i = 1, max_stacks do
		estimate_texts[i] = "~" .. i
		exact_texts[i] = tostring(i)
	end
end

--- Returns the gameplay time.
-- treturn: ?number nil outside a mission
local function gameplay_time()
	local time_manager = Managers.time

	return time_manager and time_manager:has_timer("gameplay") and time_manager:time("gameplay") or nil
end

--- Returns the main time, which also runs outside a mission.
-- treturn: number
local function main_time()
	return Managers.time:time("main")
end

--- Returns a unit's horizontal position.
-- ?param: unit unit
-- treturn: ?number x, nil if the unit is gone
-- treturn: ?number y
local function unit_xy(unit)
	if unit and ALIVE[unit] and Unit.alive(unit) then
		local x, y = Vector3.to_elements(Unit.world_position(unit, 1))

		return x, y
	end

	return nil
end

--- Returns a unit's stacks after dropping those that have run out.
-- param: unit whipped unit
-- number: now gameplay time
-- treturn: int
local function current_count(unit, now)
	local count = counts[unit]

	if not count then
		return 0
	end

	local start = starts[unit]

	if now <= start + duration then
		return count
	end

	repeat
		count = count - 1
		start = start + duration
	until count == 0 or now <= start + duration

	if count == 0 then
		counts[unit] = nil
		starts[unit] = nil

		return 0
	end

	counts[unit] = count
	starts[unit] = start

	return count
end

--- Reads the current mission's state, and works out until when earlier stacks may have been missed.
-- number: now gameplay time
local function start_mission(now)
	mission_known = true

	local game_mode_manager = Managers.state.game_mode
	local game_session = Managers.state.game_session

	in_hub = game_mode_manager ~= nil and game_mode_manager:game_mode_name() == "hub"
	is_server = game_session ~= nil and game_session:is_server() or false

	-- the gameplay time tracking started at. Stacks from before then last at most unknown_duration after it, as every
	-- dropped stack restarts the timer
	local since = now

	if tracking_started_main_t then
		since = now - (main_time() - tracking_started_main_t)
	end

	unknown_until = since < FRESH_START_TIME and 0 or since + unknown_duration
	whip_present = false
	presence_check_t = 0
end

--- Adds a stack to a teammate.
-- param: caster unit that whipped, not used
-- ?param: unit whipped unit
-- bool: guessed whether the teammate was only the closest one
local function credit(caster, unit, guessed)
	local now = gameplay_time()

	if not now or not unit then
		return
	end

	-- a hit can arrive before any panel or nameplate has asked since tracking (re)started
	if not mission_known then
		start_mission(now)
	end

	local count = current_count(unit, now)

	if count == 0 then
		counts[unit] = 1
		starts[unit] = now
	elseif count < max_stacks then
		counts[unit] = count + 1
	end

	-- a hit while earlier stacks can't be known, a guessed one, or one on a teammate whose count is already unsure may
	-- have landed on stacks that weren't seen, which last at most unknown_duration after it
	local deadline = uncertain_until[unit]

	if guessed or now < unknown_until or deadline and now < deadline then
		uncertain_until[unit] = now + unknown_duration
	end
end

--- Credits a hit without a hit reaction to the teammate closest to the whip's impact, if one is within reach.
local function credit_without_pairing()
	local caster = awaiting_caster
	local x, y = awaiting_x, awaiting_y

	awaiting_caster = nil

	local caster_x, caster_y = unit_xy(caster)

	if caster_x then
		local dx, dy = x - caster_x, y - caster_y
		local length = math_sqrt(dx * dx + dy * dy)

		if length > 0.001 then
			x = x + HIPS_OFFSET * dx / length
			y = y + HIPS_OFFSET * dy / length
		end
	end

	local local_player = Managers.player:local_player(1)
	local local_unit = local_player and local_player.player_unit
	local best_unit, best_distance = nil, FALLBACK_DISTANCE

	for _, player in pairs(Managers.player:players()) do
		local unit = player.player_unit

		if unit ~= caster and unit ~= local_unit then
			local unit_x, unit_y = unit_xy(unit)

			if unit_x then
				local dx, dy = unit_x - x, unit_y - y
				local distance = math_sqrt(dx * dx + dy * dy)

				if distance < best_distance then
					best_unit, best_distance = unit, distance
				end
			end
		end
	end

	if best_unit then
		credit(caster, best_unit, true)
	end
end

--- Credits a hit whose hit reaction hasn't arrived in time.
local function check_pairing_timeout()
	if awaiting_caster and main_time() - awaiting_main_t > PAIRING_TIMEOUT then
		credit_without_pairing()
	end
end

--- Handles a whip's impact particle.
-- Never reads POSITION_LOOKUP, which still holds last frame's vectors while a client handles RPCs.
-- tab: self RPC receiver
-- int: particle_name_id network id of the particle
-- param: position_offset position of the particle
local function on_particles(
	self,
	_channel_id,
	_game_object_id,
	particle_name_id,
	_particle_spawner_id,
	_attachment_id,
	_link,
	position_offset
)
	if not tracking then
		return
	end

	if not resolved then
		resolve()
	end

	if not ready or particle_name_id ~= ally_particle_id or not position_offset then
		return
	end

	part_caster = self._unit
	part_x, part_y, part_z = Vector3.to_elements(position_offset)
	part_main_t = main_time()
end

--- Handles a whip's sound, and pairs it with the particle sent just before it.
-- tab: self RPC receiver
-- int: event_id network id of the sound
-- param: sound_position position of the sound
local function on_sound(self, _channel_id, _game_object_id, event_id, sound_position)
	if not tracking then
		return
	end

	if not resolved then
		resolve()
	end

	if not ready or event_id ~= ally_boost_event_id or not sound_position then
		return
	end

	-- the previous hit's reaction should have come first
	if awaiting_caster then
		credit_without_pairing()
	end

	local caster = self._unit
	local x, y, z = Vector3.to_elements(sound_position)
	local now_main = main_time()

	-- without its particle, this client's own player was hit
	if
		part_caster ~= caster
		or now_main - part_main_t > PAIRING_TIMEOUT
		or math_abs(part_x - x) > PART_MATCH_DISTANCE
		or math_abs(part_y - y) > PART_MATCH_DISTANCE
		or math_abs(part_z - z) > PART_MATCH_DISTANCE
	then
		return
	end

	part_caster = nil
	awaiting_caster = caster
	awaiting_x, awaiting_y = x, y
	awaiting_main_t = now_main
end

--- Handles a hit reaction. The first first-person one after a paired sound is the whipped player's own.
-- int: unit_id game object id of the unit
-- bool: is_first_person whether it is a first-person reaction
local function on_anim(_self, _channel_id, unit_id, _event_index, is_first_person)
	if not awaiting_caster then
		return
	end

	if not is_first_person then
		credit_without_pairing()

		return
	end

	local unit_spawner = Managers.state.unit_spawner
	local unit = unit_spawner and unit_spawner:unit(unit_id)
	local caster = awaiting_caster

	awaiting_caster = nil
	credit(caster, unit, false)
end

local hooks_installed = false

--- Installs the hooks once, when tracking is first turned on.
local function install_hooks()
	if hooks_installed then
		return
	end

	hooks_installed = true

	mod:hook_safe("PlayerUnitFxExtension", "rpc_spawn_player_particles", on_particles)
	mod:hook_safe("PlayerUnitFxExtension", "rpc_play_player_sound_with_position", on_sound)
	mod:hook_safe("AnimationSystem", "rpc_player_anim_event", on_anim)
end

--- Forgets every count and starts tracking over from now.
mod.reset_whip_tracker = function()
	local time_manager = Managers.time

	tracking_started_main_t = time_manager and time_manager:time("main")
	mission_known = false
	table_clear(counts)
	table_clear(starts)
	table_clear(uncertain_until)
	part_caster = nil
	awaiting_caster = nil
end

--- Turns tracking on while the team panels or the nameplates show the stacks.
-- Only starts counting over when it was off before, so the second of the two takes over the counts.
mod.on_whip_setting_changed = function()
	local was_tracking = tracking

	tracking = mod.setting(TEAM_PANEL_SETTING_ID) or mod.setting(NAMEPLATE_SETTING_ID) ~= "off"

	if tracking and not was_tracking then
		install_hooks()
		mod.reset_whip_tracker()
	end
end

--- Returns whether a Sister with the talent is or was in the mission, checked once a second.
-- number: now gameplay time
-- treturn: bool
local function update_whip_present(now)
	if whip_present or now < presence_check_t then
		return whip_present
	end

	presence_check_t = now + PRESENCE_CHECK_INTERVAL

	for _, player in pairs(Managers.player:players()) do
		local profile = player:profile()
		local talents = profile and profile.talents

		if talents and talents[whip_talent] then
			whip_present = true

			break
		end
	end

	return whip_present
end

--- Returns the buff's icon and gradient map for the team panels and the nameplates.
-- treturn: ?string icon
-- treturn: ?string gradient map
mod.whip_buff_icon = function()
	if not resolved then
		resolve()
	end

	return buff_icon, buff_icon_gradient_map
end

--- Returns what a teammate's panel and nameplate show for their stacks.
-- param: unit teammate's unit
-- ?tab: buff_extension teammate's buff extension, only read on the server
-- bool: show_symbol whether to mark counted stacks with "~"
-- treturn: ?string "~2" counted, "2" read on the server or without show_symbol, "?" if stacks may have been missed, nil
-- for none
-- treturn: ?number share of the current stack's time left, nil while the stacks are unknown
-- treturn: ?int number of stacks, nil while they are unknown
-- treturn: ?bool whether to mark the stacks with "~"
mod.whip_stacks_text = function(unit, buff_extension, show_symbol)
	if not tracking then
		return nil
	end

	if not resolved then
		resolve()
	end

	if not ready then
		return nil
	end

	local now = gameplay_time()

	if not now then
		return nil
	end

	if not mission_known then
		start_mission(now)
	end

	if in_hub then
		return nil
	end

	if is_server then
		local stacking_buffs = buff_extension and rawget(buff_extension, "_stacking_buffs")
		local buff = stacking_buffs and stacking_buffs[BUFF_NAME]

		if not buff then
			return nil
		end

		local stack_count = buff:stack_count()

		return exact_texts[stack_count], buff:duration_progress(), stack_count, false
	end

	check_pairing_timeout()

	local count = current_count(unit, now)
	local deadline = uncertain_until[unit]

	if deadline then
		if now < deadline then
			return UNKNOWN_TEXT
		end

		uncertain_until[unit] = nil
	end

	if now < unknown_until and update_whip_present(now) then
		return UNKNOWN_TEXT
	end

	if count == 0 then
		return nil
	end

	local text = show_symbol and estimate_texts[count] or exact_texts[count]

	-- current_count has dropped the stacks whose time is up, so the share is between 0 and 1
	return text, (starts[unit] + duration - now) / duration, count, show_symbol
end

-- a mods reload starts tracking here, in the middle of a mission
mod.on_whip_setting_changed()
