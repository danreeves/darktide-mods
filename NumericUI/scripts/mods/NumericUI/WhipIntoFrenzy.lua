local mod = get_mod("NumericUI")

-- Teammates' Whip Into Frenzy stacks (#359), kept apart from the HUD: the team panel only asks for the text to show.
--
-- The buff only reaches the whipped player's own game, so a teammate's count is rebuilt from what every client receives
-- for each ally a whip hits (action_dauntless_whip.lua, server only), in this order on the one ordered channel to the
-- server: the impact particle on the caster's unit, sent to everyone but the whipped player, then the ally-boost sound,
-- sent to everyone, then the whipped player's first- and third-person hit reactions, sent to everyone but that player.
-- Only this sound means "an ally was whipped", and the first first-person hit reaction after it names who. A sound
-- without its particle was a hit on this client's own player, whose panel isn't a team panel. The count follows the
-- game's rules (buff_extension_base.lua): one counter per player whoever whipped them, a hit adds a stack without
-- touching the timer, a hit at the cap changes nothing, and once the timer runs out one stack drops and the timer
-- restarts. That makes it an estimate, shown as "~2". When this machine is the server, every player's real buff is read
-- instead and shown as "2".
--
-- Stacks can be missed: whips from before tracking started, or a whip that couldn't be paired with its hit reaction.
-- Those show "?" for as long as the missed stacks could last, max_stacks * duration, so the counts never claim to be
-- complete while they might not be. When tracking starts later than a fresh mission start (joining a mission in
-- progress, a mods reload, turning the setting or the mod on), every teammate shows "?" that long, as long as a Sister
-- with the talent is in the mission. A teammate whipped meanwhile, or credited a hit by a guess, keeps the "?" until that
-- long after their last such hit, as it may have landed on stacks that weren't seen.

local SETTING_ID = "team_whip_into_frenzy_stacks"
local BUFF_NAME = "dauntless_ally_hit_by_whip"
local ALLY_BOOST_EVENT = "wwise/events/player/play_dauntless_ability_whip_ally_boost"
local ALLY_PARTICLE = "content/fx/particles/weapons/whip/whip_holy_impact_effect_allies"
local UNKNOWN_TEXT = "?"
-- the particle and the sound are sent with the same position; a network position differs by far less than this
local PART_MATCH_DISTANCE = 0.05
-- All four messages normally arrive in the same frame. A particle waits this long for its sound, and a paired sound this
-- long for its hit reaction; without one by then the hit goes to the teammate closest to where it landed, within reach
-- of the whip's impact effect, and shows "?"
local PAIRING_TIMEOUT = 1
local FALLBACK_DISTANCE = 2
-- the sound sits 0.35 m from the whipped player's hips, towards the caster
local HIPS_OFFSET = 0.35
-- the server drops a stack on the first tick after its time is up, and its messages take a moment to arrive
local UNKNOWN_MARGIN = 0.5
-- nobody can whip yet when a mission has run this long, so tracking that starts earlier has seen every hit
local FRESH_START_TIME = 5
local PRESENCE_CHECK_INTERVAL = 1

local math_abs = math.abs
local math_sqrt = math.sqrt
local pairs = pairs
local rawget = rawget
local table_clear = table.clear

-- resolved once in gameplay, where the buff templates and network lookups are loaded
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

-- per mission. Tracking (re)starts at a mission start, a mods reload or when the setting or the mod is turned on, often
-- before the gameplay clock runs, so that moment is kept in main time and turned into gameplay time on first use
local tracking_started_main_t = nil
local mission_known = false
local in_hub = false
local is_server = false
local unknown_until = 0
local whip_present = false
local presence_check_t = 0

-- per whipped unit
local counts = {}
local starts = {}
local uncertain_until = {}

-- the impact particle waiting for its sound, and the hit waiting for its hit reaction
local part_caster = nil
local part_x, part_y, part_z = 0, 0, 0
local part_main_t = 0
local awaiting_caster = nil
local awaiting_x, awaiting_y = 0, 0
local awaiting_main_t = 0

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

local function gameplay_time()
	local time_manager = Managers.time

	return time_manager and time_manager:has_timer("gameplay") and time_manager:time("gameplay") or nil
end

local function main_time()
	return Managers.time:time("main")
end

local function unit_xy(unit)
	if unit and ALIVE[unit] and Unit.alive(unit) then
		local x, y = Vector3.to_elements(Unit.world_position(unit, 1))

		return x, y
	end

	return nil
end

-- The count after the stacks that ran out by now have dropped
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

local function credit(caster, unit, guessed)
	local now = gameplay_time()

	if not now or not unit then
		return
	end

	-- a hit can arrive before any panel has asked since tracking (re)started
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

-- The hit reaction never came: the hit goes to the teammate closest to the whip's impact, if one is within reach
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

local function check_pairing_timeout()
	if awaiting_caster and main_time() - awaiting_main_t > PAIRING_TIMEOUT then
		credit_without_pairing()
	end
end

-- A client handles RPCs before GameplayStateRun.update refreshes POSITION_LOOKUP, which then still holds last frame's
-- stale vectors, so positions come from the RPCs' own arguments and from the engine, never from POSITION_LOOKUP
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
	if not mod.setting(SETTING_ID) then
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

local function on_sound(self, _channel_id, _game_object_id, event_id, sound_position)
	if not mod.setting(SETTING_ID) then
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

-- The first first-person reaction after a paired sound is the whipped player's own, however late it comes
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

-- Only once the setting is first turned on, so players who leave it off don't pay for the hooks. Turned off again, the
-- handlers return at once
local function install_hooks()
	if hooks_installed then
		return
	end

	hooks_installed = true

	mod:hook_safe("PlayerUnitFxExtension", "rpc_spawn_player_particles", on_particles)
	mod:hook_safe("PlayerUnitFxExtension", "rpc_play_player_sound_with_position", on_sound)
	mod:hook_safe("AnimationSystem", "rpc_player_anim_event", on_anim)
end

-- Forgets every count and starts tracking over from now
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

mod.on_whip_setting_changed = function()
	if mod.setting(SETTING_ID) then
		install_hooks()
	end

	mod.reset_whip_tracker()
end

-- Whether a Sister with the talent is in the mission, checked once a second while unseen stacks are possible. From the
-- profiles, so a dead Sister counts too, and once seen it stays for the mission, as her stacks outlast her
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

-- The buff's icon and gradient map, for the team panel's definition. Nil if the game no longer has them
mod.whip_buff_icon = function()
	if not resolved then
		resolve()
	end

	return buff_icon, buff_icon_gradient_map
end

-- The text a teammate's panel shows, or nil to hide it: "~2" counted from whips seen, "2" read from the real buff while
-- hosting, "?" when stacks may have been missed. Second, the share of the current stack's time left, from 1 down to 0,
-- the way vanilla's buff bar gets it from Buff.duration_progress: each dropped stack restarts the timer, so it runs down
-- to the next drop. Nil while the stacks are unknown. buff_extension is only read on the server
mod.whip_stacks_text = function(unit, buff_extension)
	if not mod.setting(SETTING_ID) then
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

		return exact_texts[buff:stack_count()], buff:duration_progress()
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

	-- current_count has dropped the stacks whose time is up, so this is between 0 and 1
	return estimate_texts[count], (starts[unit] + duration - now) / duration
end

-- a mods reload starts tracking here, in the middle of a mission
mod.reset_whip_tracker()

if mod:get(SETTING_ID) then
	install_hooks()
end
