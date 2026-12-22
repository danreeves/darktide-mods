-- The timer model of increment 14 (#157, #159) as a reference for the tests: what Time (s) shows
-- for a buff on a host and on a client, and how far the shown time may be from the moment the
-- effect really goes. It is written from the game's code (game 1.14.3,
-- scripts/extension_systems/buff/) and the increment's rules, not from HealthbarsStatus.lua, so the
-- tests can hold the engine against it; test_status_parity.lua's conformance test holds its host
-- values against the game's own buff.lua and interval_buff.lua.
--
-- The game's facts it rests on:
-- * duration() (buff.lua:579-596, interval_buff.lua:50-54): the template's duration (times the stacks
--   with duration_per_stack) plus _template_data.extra_duration, times the interval buff's
--   _duration_bonus_multiplier, fixed at its creation from the owner's burning_duration stat
--   (interval_buff.lua:66-118).
-- * The window (buff.lua:29-62): progress p = clamp01((D - (t - S)) / D) at the buffs' update, which
--   runs before the HUD's in the same frame (state_game.lua:383, 426-431); _finished once t > S + D.
--   A template with conditional_infinite_duration_func moves S while it holds and sets
--   _infinite_duration_enabled: the time is then unknown.
-- * The drain (interval_buff.lua:30-48): a tick in the first frame with _next_interval_t (N) < t
--   schedules the next at t + I, so each tick fires up to a frame late and the delays add up; a tick
--   of a finished template with interval_stack_removal removes one stack in that frame
--   (buff_extension_base.lua:221-234). Refreshes move S, never N.
-- * Renewals a client does not hear of (buff_extension_base.lua:614-651; buff_utils.lua:37-86): at
--   the stack cap, and when an applier at its own maximum calls refresh_duration_of_stacking_buff, the
--   server moves its start and sends nothing. A client's copy starts when rpc_add_buff arrives, never
--   removes a stack itself and keeps a finished copy until rpc_remove_buff (minion_buff_extension.lua:
--   393-441; buff_extension_base.lua:1468-1515). After a hot join every copy starts at its arrival
--   (minion_buff_extension.lua:33-74).
--
-- * Hits (attack.lua:391-396; attack_report_manager.lua:147-158, 211-242): the server reports every
--   attack on a living enemy to every client, so a renewal by a hit is seen there as a report
--   (Ref.RENEWS: which one; Ref.note). The reports are an input of the model, r.hit: the time of the
--   last that renewed the source and counts (Ref.observe).
--
-- Values (seconds) and classes, per source (Ref.source) and per entry (Ref.combine; Ref.entry runs
-- both with a client's stall counter):
--   NONE      no time: no duration, a host window at progress 0 (only the frame with t = S + D)
--   EXACT     a time the reader can know: a host's window p x D and drain (below); a client's window
--             below its silent point K while p > 0
--   ESTIMATE  a client's drain: the window plus one interval per stack; a client's window at or above K,
--             counted from the later of its copy's start and its last hit (Ref.RENEWS), and one that ran
--             out at most RUN_OUT ago; a host drain without the fields or the clock it needs
--   TAIL      (source only) a client's drain of one stack at most and a long window, that window over:
--             an estimate until the stall counter (Ref.stall) runs out. Several stacks still need their
--             intervals, so their estimate holds
--   UNKNOWN   paused; a client's window that ran out longer ago; a hot-join copy without a hit; a
--             stalled tail
-- The host drain: W = S + D; T1 = N if N >= W, else N + ceil((W - N) / I) x I (the first tick at or
-- after W if none drifts); left = max(T1 - t, MIN_LEFT) + (n - 1) x I.
--
-- Encoding (Ref.encode, as HealthbarsStatus.lua's st.time will hold it): false no time, true unknown,
-- a positive number exact seconds, a negative number an estimate of -value seconds. Text (Ref.text):
-- "", "?", ceil(value), "~" .. ceil(-value).
--
-- Truth (Ref.log): the frames at which a server's copy loses its last stack of a template; the time
-- left at a poll is that frame's time minus the poll's. Bounds (Ref.host_bounds, Ref.client_bounds):
-- how far a shown time may be from that truth on a host, and on a client from its copy's removal,
-- with f the longest frame between the poll and the removal.
--
-- Ref.oracle: the host model as the ddf28d8 oracle's intended corrections of increment 14 call it
-- (support/oracle_corrections.lua), on a buff extension's instance of a template.

local Ref = {}

-- The engine's poll interval (HealthbarsStatus.lua's POLL_INTERVAL).
Ref.POLL = 0.1
-- Every model time is at least this, so its text is never "0".
Ref.MIN_LEFT = 0.001
-- A drain whose template duration is at most this is short: a renewal the client does not hear of
-- hides at most its window, so it always shows an estimate.
Ref.SHORT_WINDOW = 2
-- Latency jitter a client's tail allows for before its stall counter calls the time unknown.
Ref.STALL_SLACK = 0.4
-- How long after a client's first bind a copy's start still counts as a hot join's.
Ref.JOIN_GRACE = 2
-- How long a client's window that has run out still counts as about to end.
Ref.RUN_OUT = 0.6
-- How long after a drain's removal its hits do not count, beyond an interval (Ref.observe).
Ref.REMOVAL_SLACK = 0.4

-- Which hits renew a source, by its template: a function of one report and the source's stacks at the
-- last poll. A report: { profile = its damage profile's name, damage, result, type = its attack type or
-- nil, crit, weakspot, attacker = support/status_engine.lua's attacker or nil, enemy = the one hit, likewise }.
-- Written from the appliers:
-- * Phosphor: weapon_buff_templates.lua:2440-2471; phosphor_pistol_explosion_templates.lua:12-22;
--   weapon_system.lua:335-339; check_proc_functions.lua:469-471.
-- * Burn: the flamers at maxima of 8 to 16 (action_shoot_flamer_gas.lua:396-404,
--   action_shoot_flamer_gas_burst.lua:340-347; weapon_burninating_templates.lua:4-36), the servo skull's
--   flamer at 12 (bt_shoot_flames_action.lua:369-374), the shooting servo skull from 8 with its talent or
--   during its order (cryptic_buff_templates.lua:1057-1103, 1145-1193); incendiary shells
--   at 10 (action_shoot_pellets.lua:746-767); the 2h maul's hits at 12, from 40 charges on, and its shout
--   (weapon_buff_templates.lua:3278-3335); two talents (dauntless_buff_templates.lua:3436-3462;
--   ogryn_buff_templates.lua:2412-2446), whose procs a profile with skip_on_hit_proc does not fire
--   (attack.lua:602).
-- * Warpfire: Purgatus at 8 to 16. Chordclaw Bleed: the stab's damage
--   (cryptic_damage_profile_templates.lua:340-344). Toxins, and two
--   talents of Hive Scum in no talent tree: none.
-- * Empyric Shock: psyker_buff_templates.lua:3548-3565. The saw: weapon_buff_templates.lua:1909-1993; the
--   combat sword's special at 1: :860-875; the shotgun's special shell: action_shoot_pellets.lua:700-767.
-- * Blessings (Ref.BLESSINGS), and three talents' Brittleness from its cap: the arc grenade
--   (arc_grenade_chain_lightning_source.lua:66-84), the Dauntless's drone on elites
--   (proximity_dauntless_area_buff_drone.lua:377-392), the Arbitrator's dog
--   (adamant_buff_templates.lua:2735-2759). A weapon that applies it with every hit and makes the enemy
--   bleed (the chainaxe) also with the bleed's ticks, whose item it is (weapon_buff_templates.lua:273-276).
local FLAMERS = { default_flamer_assault = true, default_flamer_assault_burst = true,
	default_flamer_pistol_assault = true, default_flamer_pistol_assault_double = true,
	default_flamer_pistol_assault_burst = true, default_flamer_pistol_assault_burst_double = true }
local SKULL_SHOTS = { default_companion_servo_skull_lasgun_killshot = true,
	improved_companion_servo_skull_lasgun_killshot = true }
local MAUL_SWINGS = { maul_2h_light_tank = true, maul_2h_light_pushfollow = true, maul_2h_heavy_tank = true,
	maul_2h_light_smiter = true, maul_2h_heavy_smiter = true }
local SAW_SWINGS = { saw_light_linesman_ap = true, saw_light_smiter_ap = true, saw_heavy_linesman_ap = true,
	saw_heavy_sticky_ap = true }
local PRIMARY_STAFF_ATTACKS = { force_staff_ball = true, default_warpfire_assault_burst = true }

local function damaged(report)
	return report.damage > 0 and report.result == "damaged"
end

local function has_talent(report, name)
	local attacker = report.attacker

	return attacker ~= nil and attacker.talents ~= nil and attacker.talents[name] ~= nil
end

local function skull_burns(report)
	if has_talent(report, "cryptic_servo_skull_order") then
		return true
	end

	for _, companion in ipairs(report.attacker and report.attacker.companions or {}) do
		if (companion.buffs or {}).cryptic_servo_skull_temporary_buff then
			return true
		end
	end

	return false
end

local function component(report, name, field)
	local components = report.attacker and report.attacker.components

	return components and components[name] and components[name][field]
end

local function set_of(names)
	local set = {}

	for name in names:gmatch("%S+") do
		set[name] = true
	end

	return set
end

-- Which hits are made with the weapon in hand: a melee attack, a push or a shot that is none of these (the
-- body's, an ability's, a companion's, something thrown), or one of the weapons' own blasts and waves.
local NOT_THE_WEAPON = set_of([[zealot_dash_impact ogryn_charge_impact ogryn_charge_impact_damage
	adamant_charge_impact slide_knockdown ogryn_dodge_impact push_test psyker_shield_stagger dauntless_whip
	dauntless_whip_flay hordes_buff_damage_reflection_hit hordes_buff_high_damage_reflection_hit
	default_companion_servo_skull_lasgun_killshot improved_companion_servo_skull_lasgun_killshot
	companion_servo_skull_flamer zealot_throwing_knives psyker_throwing_knives krak_grenade_impact]])
local SHOT_BLASTS = set_of([[close_gauntlet_demolitions close_special_gauntlet_demolitions
	default_gauntlet_demolitions ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant
	ogryn_thumper_p1_m2_default ogryn_thumper_p1_m2_default_instant]])
local BLASTS = set_of([[powermaul_explosion powermaul_explosion_outer powermaul_explosion_m2
	powermaul_explosion_outer_m2 ogryn_powermaul_explosion ogryn_powermaul_explosion_outer
	powermaul_shield_block_special powermaul_p3_pushfollow_special powermaul_p3_arc_chain_lightning_link_damage
	close_force_staff_demolition default_force_staff_demolition close_force_staff_p4_demolition
	force_staff_p4_demolition]])
-- The profiles of a weapon's special attack (weapon_special) and those without an on_hit proc that the
-- tests use.
local SPECIALS = set_of("heavy_powersword_active light_combatsword_p2_special maul_2h_p1_m1_special_shout")
local NO_PROCS = set_of("saw_heavy_sticky_ap_rip powermaul_weapon_special")

local function by_weapon(report)
	local kind, profile = report.type, report.profile

	return (kind == "melee" or kind == "push" or kind == "ranged") and not NOT_THE_WEAPON[profile] and
		not NO_PROCS[profile] or BLASTS[profile] == true or SHOT_BLASTS[profile] == true
end

local function by_shot(report)
	return report.type == "ranged" or SHOT_BLASTS[report.profile] == true
end

-- The blessings support/status_engine.lua's items carry (Engine.BLESSINGS), by its names: the source, the
-- stacks at which a hit renews it by tier (its own maximum, or the source's stack cap when that is lower) and
-- what the hit must be beyond one by the weapon.
-- No weapon with Skullcrusher or Thunderstrike shoots.
local function no_shot(report)
	return report.type ~= "ranged"
end

Ref.BLESSINGS = {
	skull = { "increase_damage_received_while_staggered", 8, no_shot },
	thunder = { "increase_impact_received_while_staggered", 8, no_shot },
	rend = { "rending_debuff", 16 },
	rend_ranged = { "rending_debuff", 16, by_shot },
	rend_charged = { "rending_debuff", 16, by_shot },
	rend_weakspot = { "rending_debuff", 16, function(report)
		return report.weakspot == true
	end },
	rend_special = { "rending_debuff", 16, function(report)
		return SPECIALS[report.profile] == true
	end },
	rend_bash = { "rending_debuff", 16, function(report)
		return report.type == "melee"
	end },
	-- The push follow-up is blunt.
	rend_crowbar = { "rending_debuff", 16, function(report)
		return report.type == "melee" and report.profile ~= "light_crowbar_tank" and component(report, "slot_primary", "special_active") == true
	end },
	rend_blast = { "rending_debuff", 16, function(report)
		return report.type == "explosion"
	end },
	rend_flame = { "rending_burn_debuff", 20, function(report)
		return FLAMERS[report.profile] == true or report.profile:find("^default_warpfire_assault") ~= nil
	end },
	rend_maul = { "rending_burn_debuff", 20, function(report)
		return report.type == "melee"
	end },
	burn_crit = { "flamer_assault", { 3, 6, 9, 12 }, function(report)
		return report.crit == true and report.damage > 0 and by_shot(report)
	end },
	burn_pistol = { "flamer_assault", { 4, 9, 12, 15 }, function(report)
		return report.crit == true and report.damage > 0 and by_shot(report)
	end },
	warp_staff = { "warp_fire", 6, function(report)
		return report.crit == true and (report.type == "explosion" or by_shot(report))
	end },
	warp_sword = { "warp_fire", { 3, 6, 9, 12 }, function(report)
		return report.crit == true and report.damage > 0 and
			(report.type == "melee" or report.profile:find("^forcesword_force_slash_") ~= nil)
	end },
}

-- The blessings of the weapon in the attacker's hand.
local function in_hand(report)
	local slot = component(report, "inventory", "wielded_slot")
	local item = slot and report.attacker.items and report.attacker.items[slot]

	return item and item.traits or {}
end

-- Whether that weapon has the blessing `name` of support/status_engine.lua's.
local function carries(report, name)
	for _, trait in ipairs(in_hand(report)) do
		if trait.id:match("[^/]+$") == name then
			return true
		end
	end

	return false
end

-- Whether it has a blessing that renews `source` at `stacks` with this hit.
local function blessed(report, source, stacks)
	for _, trait in ipairs(in_hand(report)) do
		local blessing = Ref.BLESSINGS[trait.id:match("[^/]+$")]

		if blessing and blessing[1] == source and by_weapon(report) then
			local at = blessing[2]

			if stacks == (type(at) == "table" and at[trait.rarity] or at) and (not blessing[3] or blessing[3](report)) then
				return true
			end
		end
	end

	return false
end

local function has_rule(report, name)
	local attacker = report.attacker

	return attacker ~= nil and attacker.talents ~= nil and attacker.rules ~= nil and attacker.rules[name] == true
end

Ref.RENEWS = {
	phosphor_burn = function(report)
		return report.profile == "phosphor_pistol_backblast_explosion" or
			report.profile == "phosphor_pistol_m1_m1_dmg" and damaged(report)
	end,
	phosphor_rending_debuff = function(report)
		return report.profile == "phosphor_pistol_m1_m1_dmg" and damaged(report)
	end,
	flamer_assault = function(report, stacks)
		local profile = report.profile

		if stacks == 12 then
			if profile == "maul_2h_p1_m1_special_shout" or profile == "companion_servo_skull_flamer" or
				MAUL_SWINGS[profile] and damaged(report) and
				(component(report, "slot_primary", "num_special_charges") or 0) >= 40 then
				return true
			elseif report.type == "melee" and report.damage > 0 and profile ~= "saw_heavy_sticky_ap_rip" and
				has_talent(report, "dauntless_passive_burn_on_melee_hit") then
				return true
			end
		end

		return stacks == 10 and profile == "shotgun_assault_burninating" or
			stacks >= 8 and stacks <= 16 and FLAMERS[profile] == true or
			stacks >= 8 and SKULL_SHOTS[profile] == true and skull_burns(report) or
			stacks >= 8 and report.type == "explosion" and report.damage > 0 and profile ~= "powermaul_explosion" and
				has_talent(report, "ogryn_explosions_burn") or blessed(report, "flamer_assault", stacks)
	end,
	warp_fire = function(report, stacks)
		return stacks >= 8 and stacks <= 16 and
			(report.profile == "default_warpfire_assault" or report.profile == "default_warpfire_assault_burst") or
			blessed(report, "warp_fire", stacks)
	end,
	bleed_long = function(report)
		return report.profile == "chordclaw_stab_bleed" and report.damage > 0
	end,
	psyker_force_staff_quick_attack_debuff = function(report)
		return PRIMARY_STAFF_ATTACKS[report.profile] == true and
			has_talent(report, "psyker_force_staff_quick_attack_bonus")
	end,
	saw_rending_debuff = function(report)
		if report.profile == "saw_heavy_sticky_ap_rip" then
			return report.damage > 0
		end

		return SAW_SWINGS[report.profile] == true and not report.result:find("^shield_")
	end,
	rending_debuff_medium = function(report, stacks)
		return report.profile == "light_combatsword_p2_special" and stacks == 1
	end,
	shotgun_special_rending_debuff = function(report)
		return report.profile == "shotgun_p4_m2" and component(report, "weapon_action", "special_active_at_start") == true
	end,
	increase_damage_received_while_staggered = function(report, stacks)
		return blessed(report, "increase_damage_received_while_staggered", stacks)
	end,
	increase_impact_received_while_staggered = function(report, stacks)
		return blessed(report, "increase_impact_received_while_staggered", stacks)
	end,
	rending_debuff = function(report, stacks)
		local profile = report.profile

		return stacks == 16 and (profile == "arc_grenade_chain_jump_damage" and
			has_rule(report, "cryptic_arc_grenade_gives_brittleness") or profile == "dauntless_buff_drone" and
			has_rule(report, "dauntless_buff_drone_brittleness") and report.enemy ~= nil and report.enemy.elite == true or
			profile == "adamant_companion_initial_pounce" and has_talent(report, "adamant_dog_applies_brittleness") or
			profile == "bleeding" and carries(report, "rend") and carries(report, "other")) or
			blessed(report, "rending_debuff", stacks)
	end,
	rending_burn_debuff = function(report, stacks)
		return blessed(report, "rending_burn_debuff", stacks)
	end,
}
-- The largest start offset an applier gives a template (seconds the server's copy starts after the
-- application): flamers up to 0.3 s and burst flamers up to 0.5 s (action_shoot_flamer_gas.lua:398,
-- action_shoot_flamer_gas_burst.lua:340), incendiary shells (shotgun_shotshell_templates.lua:137,
-- 165) through flamer_assault, the warpfire flamers (flamer_gas_templates.lua:97, 112) through
-- warp_fire, shotgun special shells up to 0.3 s (action_shoot_pellets.lua:766).
Ref.START_OFFSET = { flamer_assault = 0.5, warp_fire = 0.5, shotgun_special_rending_debuff = 0.3 }
-- The silent point K of a template whose appliers renew it below its cap: an applier at its own
-- maximum calls refresh_duration_of_stacking_buff, which the server sends to no client
-- (buff_extension_base.lua:646-651). flamer_assault: the flamers at 8-20 stacks
-- (action_shoot_flamer_gas.lua:79-82, 381-415), Immortal Flame at 2 (dauntless_buff_templates.lua:
-- 2577-2611), the leftover live event from 1 (live_event_leftover_buff_templates.lua:102, 146-156);
-- warp_fire: Purgatus at 8-16 (weapon_burninating_templates.lua:37-47) and blessings from 3
-- (burninating_trait_templates.lua); neurotoxin_interval_buff3: Hive Scum's toxin spread from 2
-- (broker_buff_templates.lua:3026-3033, 3049-3072); rending_debuff_medium: the combat sword's
-- special at 1 (weapon_buff_templates.lua:867-868). Burn and Warpfire take 1 also because a client's
-- copy of another player's burn has no burning-duration multiplier (player_husk_buff_extension.lua:
-- 88-90). Every other template's K is its cap.
Ref.SILENT_AT = { flamer_assault = 1, warp_fire = 1, neurotoxin_interval_buff3 = 2, rending_debuff_medium = 1 }

Ref.NONE, Ref.EXACT, Ref.ESTIMATE, Ref.TAIL, Ref.UNKNOWN = "none", "exact", "estimate", "tail", "unknown"

local NONE, EXACT, ESTIMATE, TAIL, UNKNOWN = Ref.NONE, Ref.EXACT, Ref.ESTIMATE, Ref.TAIL, Ref.UNKNOWN

-- What the model needs of a template (a BuffTemplates entry): whether it has a duration, its interval
-- (the mean of a {min, max} pair), whether it drains, whether its window is short, its silent point
-- K (`silent_at[name]`, else its cap: max_stacks_cap, or max_stacks as BuffTemplates gives it,
-- buff_templates.lua:15-17), whether it can pause, its appliers' start offset, whether it has hits
-- (Ref.RENEWS) and whether it holds one stack at most. `silent_at` defaults to Ref.SILENT_AT.
function Ref.facts(template, silent_at)
	local interval = template.interval

	if type(interval) == "table" then
		interval = (interval[1] + interval[2]) * 0.5
	end

	if type(interval) ~= "number" or interval <= 0 then
		interval = false
	end

	local duration = template.duration
	local timed = type(duration) == "number" and duration > 0
	local drain = timed and interval ~= false and template.interval_stack_removal == true
	local name = template.name

	silent_at = silent_at or Ref.SILENT_AT

	return {
		name = name,
		timed = timed,
		interval = interval,
		drain = drain,
		short = drain and duration <= Ref.SHORT_WINDOW,
		silent = silent_at[name] or template.max_stacks_cap or template.max_stacks or 1,
		pause = template.conditional_infinite_duration_func ~= nil,
		offset = Ref.START_OFFSET[name] or 0,
		hits = Ref.RENEWS[name] ~= nil,
		single = (template.max_stacks_cap or template.max_stacks or 1) == 1,
	}
end

-- What a client remembers of one enemy, per source (Ref.note, Ref.observe): its stacks and its copy's
-- start at the last poll, the last hit that renewed it, and when a removal's quiet time ends.
function Ref.memory()
	return {}
end

local function remembered(memory, name)
	local own = memory[name]

	if not own then
		own = { stacks = 0 }
		memory[name] = own
	end

	return own
end

-- One attack report (above) on the enemy that a client read at `t`. A DoT's tick is no hit but a bleed's, and
-- the drone's pulse comes as one.
function Ref.note(memory, report, t)
	if report.type == "buff" and report.profile ~= "dauntless_buff_drone" and report.profile ~= "bleeding" then
		return
	end

	for name, renews in pairs(Ref.RENEWS) do
		local own = remembered(memory, name)

		if renews(report, own.stacks) then
			own.hit = t
		end
	end
end

-- One poll of a source with stacks (facts `f`, reading `r`) by a client: puts into r.hit the hit its
-- window counts from, or nil. A stack lost by a drain whose copy did not start again says that the server's
-- window has ended: a hit heard before began one that is over by now, and the hits after it do not
-- count for an interval and REMOVAL_SLACK, in which the next removal comes if they renewed nothing.
-- `joined`: the copy came with a hot join, so only a hit ever heard makes its window known.
function Ref.observe(memory, f, r, joined)
	local own = remembered(memory, f.name)
	local now = r.now

	if f.pause and r.paused then
		return
	end

	if r.start == nil or r.start ~= own.start then
		own.quiet_until = nil
	elseif f.drain and r.stacks < own.stacks then
		own.hit = own.hit and now - r.duration
		own.quiet_until = now + f.interval + Ref.REMOVAL_SLACK
	end

	own.start, own.stacks = r.start, r.stacks
	r.hit = own.hit

	if own.hit and own.quiet_until and now < own.quiet_until then
		r.hit = joined and now - r.duration or nil
	end
end

-- What a reader of `buff` has at a poll at gameplay time `now` (nil: no clock), from its raw fields
-- only, so the fake's call counts stay the engine's: stacks, progress, duration (worked out as
-- duration() does), start, N, and the pause flag. A buff without the raw fields (the fake's
-- methods_only variant) is read through its getters, duration() included, and has no start, N or
-- pause flag, as the engine finds it. `out` is filled and returned.
function Ref.read(buff, now, out)
	out = out or {}

	local template = buff._template
	local context = buff._template_context
	local stacks, progress, duration

	if template ~= nil then
		local data = buff._template_data

		stacks = context and context.stack_count or 0
		progress = buff._duration_progress
		duration = template.duration

		if duration and template.duration_per_stack then
			duration = duration * stacks
		end

		local extra = data and data.extra_duration

		if extra then
			duration = (duration or 0) + extra
		end

		local multiplier = rawget(buff, "_duration_bonus_multiplier")

		if duration and multiplier then
			duration = duration * multiplier
		end
	else
		stacks, progress, duration = buff:stack_count() or 0, buff:duration_progress(), buff:duration()
	end

	out.stacks = stacks
	out.progress = progress
	out.duration = duration
	out.start = rawget(buff, "_start_time")
	out.next = rawget(buff, "_next_interval_t")
	out.paused = rawget(buff, "_infinite_duration_enabled") == true
	out.now = now

	return out
end

-- The first tick that removes a stack if no tick drifts, and the ticks still to come before W.
function Ref.first_removal(N, W, I)
	if N >= W then
		return N
	end

	return N + math.ceil((W - N) / I) * I
end

function Ref.ticks_before(N, W, I)
	if N >= W then
		return 0
	end

	return math.ceil((W - N) / I)
end

-- One source at one poll: facts `f` (Ref.facts), reading `r` (Ref.read) with stacks > 0, `peer`
-- "host" or "client", `join_until` the hot-join mark (false or a time; client only), r.hit the last
-- renewing hit a client saw (nil: none). Returns class, seconds (EXACT, ESTIMATE, TAIL) and, for a
-- client's ESTIMATE window, its floor: how long the source lasts at least, which a minimum's
-- combine needs (a client's copy runs at most as long as the server's).
function Ref.source(f, r, peer, join_until)
	if not f.timed then
		return NONE
	end

	if f.pause and r.paused then
		return UNKNOWN
	end

	local p, D, n = r.progress, r.duration, r.stacks

	if peer == "host" then
		if not f.drain then
			if p > 0 then
				return EXACT, p * D
			end

			return NONE
		end

		local S, N, t = r.start, r.next, r.now

		if type(S) ~= "number" or type(N) ~= "number" or type(t) ~= "number" then
			return ESTIMATE, p * D + n * f.interval
		end

		local I = f.interval
		local T1 = Ref.first_removal(N, S + D, I)

		return EXACT, math.max(T1 - t, Ref.MIN_LEFT) + (n - 1) * I
	end

	-- What the copy alone tells: its window's end, nothing after a hot join.
	local t = r.now
	local joined = join_until and type(r.start) == "number" and r.start <= join_until
	local copy_left = not joined and p * D or 0
	-- What a hit adds: below K a renewal is a stack gained, which moves the copy's own start; but the stacks of
	-- a window that ended at K go one by one. Without a start nobody knows whether the hit is this copy's.
	local hit = f.hits and (n >= f.silent or joined or not f.drain and copy_left <= 0) and t and r.hit or nil

	if hit and not joined and not (r.start and hit > r.start) then
		hit = nil
	end

	if joined and not hit then
		return UNKNOWN
	end

	local left = hit and math.max(hit + D - t, 0) or copy_left

	if not f.drain then
		if left > 0 then
			if n < f.silent and not hit then
				return EXACT, left
			end

			return ESTIMATE, left, copy_left
		end

		local ended = hit and hit + D or r.start and r.start + D

		if ended and t and t - ended <= Ref.RUN_OUT then
			return ESTIMATE, Ref.MIN_LEFT, 0
		end

		return UNKNOWN
	end

	-- One stack alone, its window over, needs nothing for certain.
	return left <= 0 and f.single and not f.short and TAIL or ESTIMATE, left + n * f.interval
end

-- The stall counter's budget for an entry: the smallest whole number of polls covering the interval of its
-- drain that holds one stack at most, plus STALL_SLACK; false without one. `facts` is an array of Ref.facts.
-- A sum a hair above a whole number of polls does not add one.
function Ref.stall_budget(facts)
	local interval = false

	for i = 1, #facts do
		local f = facts[i]

		if f.drain and f.single and not f.short then
			interval = math.max(interval or 0, f.interval)
		end
	end

	return interval and math.ceil((interval + Ref.STALL_SLACK) / Ref.POLL - 1e-9)
end

-- A new stall counter for one entry on one enemy.
function Ref.new_stall()
	return { counter = false, active = false }
end

-- One poll of an entry's stall counter, for a client: `tail`: a single stack's window is over, so its
-- removal comes within an interval and the jitter, unless the server renewed it unseen; `budget`:
-- Ref.stall_budget. The counter starts at the budget when it was false or the entry was not active at the
-- last poll; otherwise it counts down to 0, where the time is unknown. Outside the tail it is false. Returns
-- whether the time is unknown. Call Ref.stall_inactive for a poll where the entry is not active.
function Ref.stall(state, tail, budget)
	if not tail then
		state.counter = false
	elseif state.counter == false or not state.active then
		state.counter = budget
	elseif state.counter > 0 then
		state.counter = state.counter - 1
	end

	state.active = true

	return state.counter == 0
end

function Ref.stall_inactive(state)
	state.counter = false
	state.active = false
end

-- An entry from its sources' results at one poll: `kind` "min" (windows: the soonest to end, as
-- 26.10.24's Brittleness) or "max" (drains: until the last ends), `results` an array of
-- { class, seconds, floor } for its sources with stacks, `stalled` from Ref.stall. Returns class and
-- seconds.
function Ref.combine(kind, results, stalled)
	if kind == "max" then
		local best, class, any = 0, EXACT, false

		for i = 1, #results do
			local r = results[i]
			local c = r[1]

			if c == UNKNOWN or (c == TAIL and stalled) then
				return UNKNOWN
			elseif c ~= NONE then
				any = true

				if r[2] > best then
					best = r[2]
				end

				if c ~= EXACT then
					class = ESTIMATE
				end
			end
		end

		if not any then
			return NONE
		end

		return class, best
	end

	-- The soonest number, exact or not; the least an estimated source lasts. An unknown one may end first.
	local best_exact, best, estimate_floor = math.huge, math.huge, math.huge

	for i = 1, #results do
		local r = results[i]
		local c = r[1]

		if c == EXACT then
			best_exact, best = math.min(best_exact, r[2]), math.min(best, r[2])
		elseif c == ESTIMATE then
			best = math.min(best, r[2])
			estimate_floor = math.min(estimate_floor, r[3] or 0)
		elseif c == UNKNOWN then
			return UNKNOWN
		elseif c ~= NONE then
			error("timer_reference: a " .. c .. " source in a minimum's entry")
		end
	end

	if best_exact ~= math.huge and best_exact <= estimate_floor then
		return EXACT, best_exact
	elseif best ~= math.huge then
		return ESTIMATE, best
	end

	return NONE
end

-- An entry at one poll: `kind` "min" or "max", `sources` an array of { facts, reading } for its
-- sources with stacks, `peer` and `join_until` as Ref.source; for a client's "max" entry `stall` its
-- stall state (Ref.new_stall) and `budget` (Ref.stall_budget): the counter runs while a source is in its
-- TAIL. Returns class and seconds, as Ref.combine.
function Ref.entry(kind, sources, peer, join_until, stall, budget)
	local results, tail = {}, false

	for k = 1, #sources do
		local f, r = sources[k][1], sources[k][2]
		local class, seconds, floor = Ref.source(f, r, peer, join_until)

		results[k], tail = { class, seconds, floor }, tail or class == TAIL
	end

	local stalled = false

	if kind == "max" and peer == "client" and stall then
		stalled = Ref.stall(stall, tail, budget)
	end

	return Ref.combine(kind, results, stalled)
end

-- The encoding of a class and its seconds, and its text.
function Ref.encode(class, seconds)
	if class == NONE then
		return false
	elseif class == UNKNOWN then
		return true
	elseif class == EXACT then
		return seconds
	end

	return -seconds
end

function Ref.text(value)
	if value == false then
		return ""
	elseif value == true then
		return "?"
	elseif value > 0 then
		return tostring(math.ceil(value))
	end

	return "~" .. tostring(math.ceil(-value))
end

-- Host bounds of shown - true, shown the text's number at any frame until the next poll
-- and true the time from that frame to the removal: a window (o the start offset) or a drain after
-- its window (j = 0) or during it (j ticks still to come before W, Ref.ticks_before); n stacks, f the
-- longest frame, I the interval. Each tick fires up to a frame late and schedules the next from that
-- frame (interval_buff.lua:35-46), so the delays of the ticks still to come add up, and during the
-- window the last of them can carry a tick past W, which then removes the stack up to an interval
-- before T1. Returns the open interval (low, high).
function Ref.host_bounds(kind, n, j, f, I, o)
	if kind == "window" then
		return -((o or 0) + f), 1 + Ref.POLL + f
	elseif j == 0 then
		return -(n + 1) * f, 1 + Ref.POLL + f
	end

	return -(j + n + 1) * f, 1 + Ref.POLL + f + I
end

-- Client bounds of shown - true, shown the text's number at any frame until the next poll and true
-- the time from that frame until the client's copy loses the shown window, or the entry's last
-- stack (a drain): `kind` "window" (exact) or "drain" (an estimate), n the entry's stacks on the
-- client, f the longest frame, I the longest interval of the entry's sources, o the largest start
-- offset of their appliers, L the longest delay of a message, and `unseen` the longest server window
-- of a short source the server renewed without a message (0: none). A copy starts when its message
-- arrives, so it lags the server's buff by a message's delay, less a start offset; the estimate
-- counts the first removal a full interval after the copy's window, and the server's first tick
-- after its window comes within I + f, every later one within I + f of the one before
-- (interval_buff.lua:30-48); removals arrive a delay after the server's. These hold while the copy is
-- in step with the server's buff. Returns the open interval (low, high).
function Ref.client_bounds(kind, n, f, I, o, L, unseen)
	if kind == "window" then
		return -((o or 0) + f + L), 1 + Ref.POLL + f + L
	end

	return -((o or 0) + n * f + L + (unseen or 0)), 1 + Ref.POLL + f + I + L
end

-- The truth: when a server's copy loses its last stack of each template. log:frame(t, buffs) after
-- the server's update of each frame (buffs: its _buffs); log:end_after(name, t) is the time of the
-- first frame after t in which the template had no stack (nil while it still has some).
local Log = {}

Log.__index = Log

function Ref.log()
	return setmetatable({ ends = {}, present = {}, seen = {} }, Log)
end

function Log:frame(t, buffs)
	local seen = self.seen

	for k in pairs(seen) do
		seen[k] = nil
	end

	for i = 1, #buffs do
		local buff = buffs[i]
		local name = buff._template_name or buff._template.name

		seen[name] = true
	end

	for name in pairs(self.present) do
		if not seen[name] then
			local ends = self.ends[name]

			if not ends then
				ends = {}
				self.ends[name] = ends
			end

			ends[#ends + 1] = t
			self.present[name] = nil
		end
	end

	for name in pairs(seen) do
		self.present[name] = true
	end
end

function Log:end_after(name, t)
	local ends = self.ends[name]

	for i = 1, ends and #ends or 0 do
		if ends[i] > t then
			return ends[i]
		end
	end

	return nil
end

-- What the ddf28d8 oracle's intended corrections of increment 14 call (support/oracle_corrections.lua,
-- through the global hb_timer that support/status_parity.lua gives the oracle's environment): the
-- model on a host, read from a buff extension's instance of a template at the gameplay time `time()`
-- returns, so the oracle shows what the engine must:
--   duration(buff_extension, name)  the instance's duration() (Ref.read), for a window
--   drain(buff_extension, name)     the encoded host time of a draining instance (Ref.source): the
--                                   drain, or its estimate without the fields; the pause left out,
--                                   which is a rule of its own
--   last(buff_extension, ...)       the same for an entry of several drains (Toxin's): the encoded
--                                   time of the last of the named templates' instances to end
--                                   (Ref.combine's "max"); nil without one
--   paused(buff_extension, name)    true while the instance's pause flag is set
--   text(value)                     Ref.text, and "" for nil (the oracle's no time)
-- Without an instance: nil.
function Ref.oracle(time)
	local helpers, reading, facts = {}, {}, {}

	local function instance(buff_extension, name)
		local buffs = buff_extension._buffs or buff_extension:buffs()

		for i = 1, #buffs do
			local buff = buffs[i]
			local template = buff._template or buff:template()

			if template.name == name then
				return buff, template
			end
		end

		return nil
	end

	function helpers.duration(buff_extension, name)
		local buff = instance(buff_extension, name)

		return buff and Ref.read(buff, nil, reading).duration
	end

	function helpers.drain(buff_extension, name)
		local buff, template = instance(buff_extension, name)

		if not buff then
			return nil
		end

		local f = facts[name]

		if not f then
			f = Ref.facts(template)
			facts[name] = f
		end

		local r = Ref.read(buff, time(), reading)

		r.paused = false

		local value = Ref.encode(Ref.source(f, r, "host"))

		if value == false then
			return nil
		end

		return value
	end

	function helpers.last(buff_extension, ...)
		local results = {}

		for k = 1, select("#", ...) do
			local name = select(k, ...)
			local buff, template = instance(buff_extension, name)

			if buff then
				local f = facts[name]

				if not f then
					f = Ref.facts(template)
					facts[name] = f
				end

				local r = Ref.read(buff, time(), reading)

				r.paused = false

				if r.stacks > 0 then
					local class, seconds, floor = Ref.source(f, r, "host")

					results[#results + 1] = { class, seconds, floor }
				end
			end
		end

		local value = Ref.encode(Ref.combine("max", results))

		if value == false then
			return nil
		end

		return value
	end

	function helpers.paused(buff_extension, name)
		local buff = instance(buff_extension, name)

		return buff ~= nil and rawget(buff, "_infinite_duration_enabled") == true
	end

	function helpers.text(value)
		if value == nil then
			return ""
		end

		return Ref.text(value)
	end

	return helpers
end

return Ref
