-- The renewals a client can only see as hits. The server tells no client when it renews a buff at its
-- stack cap or at an applier's own maximum (the timer model, HealthbarsStatus.lua), but it reports
-- every attack on a living enemy to every client (attack.lua:391-396; attack_report_manager.lua:
-- 147-158, 211-242), so a hit that renews an effect restarts its countdown there. This file holds
-- which hit renews which source and notes those hits in the enemies' status states;
-- HealthbarsStatus.lua counts from them, HealthbarsRecords.lua reads the reports.
--
-- Like the status engine it reads only Lua's built-ins; what it needs arrives through Renewals.init.
-- HealthbarsCore.lua loads it once and hands it to the engine and to Path R.
--
--   Renewals.SLOT, Renewals.SLOTS   a source's place in a state's `hits` (by buff template), their number
--   Renewals.HEARD                  by slot: true when hits renew the source, so a client needs the reports
--   Renewals.note(st, entry, t)     one attack report on the enemy of state `st`
--   Renewals.BOSS_STATES            the boss bars' states by unit
--   Renewals.reset()                a game session's units are let go
--   Renewals.SOURCES                the rules as written (for the tests)

local Renewals = {}

local error = error
local math_huge = math.huge
local next = next
local pairs = pairs
local rawget = rawget
local string_format = string.format
local table_clear = table.clear
local type = type

-- What a hit must have done to renew:
--   ANY_HIT         nothing: it reached the enemy
--   DAMAGING_HIT    damage, with the result "damaged" (CheckProcFunctions.on_damaging_attack_result,
--                   check_proc_functions.lua:469-471)
--   DAMAGE          damage, whatever the result (on_damaging_hit, check_proc_functions.lua:465-467, and
--                   the on_damage_dealt procs, attack.lua:732)
--   UNSHIELDED_HIT  not hit a shield
local ANY_HIT, DAMAGING_HIT, DAMAGE, UNSHIELDED_HIT = 1, 2, 3, 4

-- The flamers and Purgatus renew at exactly their own maximum. It follows from the weapon's burn stat,
-- which a client does not know of another player's: 4 stacks plus 0.25 to 0.75 of 14 or 16 more,
-- rounded up, so 8 to 16 (action_shoot_flamer_gas.lua:81, 396-404; weapon_burninating_templates.lua:4-46;
-- burninating_trait_templates.lua:5-46, whose perk no weapon gets, weapon_tweak_templates.lua:85-143).
local FLAME = { ANY_HIT, from = 8, to = 16 }
-- The shooting servo skull's shots renew from 8 on while its owner has cryptic_servo_skull_order
-- (cryptic_buff_templates.lua:1145-1193): for good by a talent (cryptic_talents.lua:662-665), else while
-- the skull follows an order, with a buff of its own (cryptic_buff_templates.lua:1057-1103).
local SKULL_SHOT = { ANY_HIT, from = 8, talent = "cryptic_servo_skull_order",
	companion = "cryptic_servo_skull_temporary_buff" }
-- The 2h maul: a melee hit adds floor(charges x 0.025) stacks, none below 40 special charges, and
-- renews at exactly 12 (burn_scaled_on_special_charges, weapon_buff_templates.lua:3278-3317;
-- buff_utils.lua:55-85). Only this maul has these profiles, so they name the weapon.
local MAUL_HIT = { DAMAGING_HIT, from = 12, to = 12, charges = 40 }
local SAW_HIT = { UNSHIELDED_HIT }

-- The sources with hits, in slot order: the buff template, then which hits renew it by their damage
-- profile (its name in DamageProfileTemplates), by a flag of their profile (`flags`) and by their
-- attack type (`types`, for a talent any weapon's hit can carry). A rule: what the hit must have done,
-- and
--   from, to   the source's own stacks at the last poll, where an applier renews at its own maximum
--              (default: any)
--   talent     a buff template that a talent of the attacker's gives
--   companion  or, without that talent, a buff template that one of the attacker's companions has
--   charges    special charges on the attacker's melee weapon, at least
--   shell      the attacker's shot is a special shell
--   except     a damage profile that does not count (`types`)
-- Game data from the appliers' code, which test_audit.lua pins. A source without rules has a slot too:
-- all its renewals a client can see are stacks, and it counts like the others at its silent point.
local SOURCES = {
	-- Only the Phosphor Blast Pistol applies it. A shot renews it on a target it damages, a proc of
	-- phosphor_burn_on_ranged (weapon_buff_templates.lua:2440-2455; its other conditions follow from the
	-- profile, which only that pistol's shots have, phosphor_pistol_hitscan_templates.lua:18, 40); the
	-- shot's backblast renews it on every living enemy it reaches, whatever the damage, which is 0 by
	-- design, and also behind a shield (phosphor_pistol_explosion_templates.lua:12-22;
	-- weapon_system.lua:335-339, 451-479).
	{ "phosphor_burn", {
		phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT },
		phosphor_pistol_backblast_explosion = { ANY_HIT },
	} },
	-- The same pistol's Brittleness: the shot alone (phosphor_rending_on_ranged,
	-- weapon_buff_templates.lua:2456-2471).
	{ "phosphor_rending_debuff", { phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT } } },
	-- Burn, by the flamers (flamer_gas_templates.lua:17-92), the servo skull's flamer at exactly 12
	-- (companion_servo_skull_flamer_gas_templates.lua:7, bt_shoot_flames_action.lua:369-374), the shooting
	-- servo skull, the incendiary shells at exactly 10 (shotgun_shotshell_templates.lua:137-169,
	-- action_shoot_pellets.lua:752-764), the 2h maul, its shout by burn_on_special_hit
	-- (weapon_buff_templates.lua:3318-3335), and two talents: a melee hit at exactly 12
	-- (dauntless_buff_templates.lua:3436-3462) and an explosion from 8 (ogryn_buff_templates.lua:2412-2446).
	{ "flamer_assault", {
		default_flamer_assault = FLAME,
		default_flamer_assault_burst = FLAME,
		default_flamer_pistol_assault = FLAME,
		default_flamer_pistol_assault_double = FLAME,
		default_flamer_pistol_assault_burst = FLAME,
		default_flamer_pistol_assault_burst_double = FLAME,
		companion_servo_skull_flamer = { ANY_HIT, from = 12, to = 12 },
		default_companion_servo_skull_lasgun_killshot = SKULL_SHOT,
		improved_companion_servo_skull_lasgun_killshot = SKULL_SHOT,
		shotgun_assault_burninating = { ANY_HIT, from = 10, to = 10 },
		maul_2h_light_tank = MAUL_HIT,
		maul_2h_light_pushfollow = MAUL_HIT,
		maul_2h_heavy_tank = MAUL_HIT,
		maul_2h_light_smiter = MAUL_HIT,
		maul_2h_heavy_smiter = MAUL_HIT,
		maul_2h_p1_m1_special_shout = { ANY_HIT, from = 12, to = 12 },
	}, types = {
		melee = { DAMAGE, from = 12, to = 12, talent = "dauntless_passive_burn_on_melee_hit" },
		explosion = { DAMAGE, from = 8, talent = "ogryn_explosions_burn", except = "powermaul_explosion" },
	} },
	-- Warpfire, by Purgatus (flamer_gas_templates.lua:97-126).
	{ "warp_fire", { default_warpfire_assault = FLAME, default_warpfire_assault_burst = FLAME } },
	-- Chordclaw Bleed: the stab's own buff, with its damage (cryptic_damage_profile_templates.lua:340-344;
	-- attack.lua:732-767).
	{ "bleed_long", { chordclaw_stab_bleed = { DAMAGE } } },
	-- Toxins: no hit tells of a renewal (Hive Scum's spread, the toxin grenade's cloud at exactly 6 stacks,
	-- weapon_buff_templates.lua:1555-1593, and the needle pistol at 30).
	{ "neurotoxin_interval_buff", {} },
	{ "neurotoxin_interval_buff2", {} },
	{ "neurotoxin_interval_buff3", {} },
	{ "exploding_toxin_interval_buff", {} },
	-- Empyric Shock: a Psyker's primary staff attack, with the talent
	-- (psyker_buff_templates.lua:3548-3565).
	{ "psyker_force_staff_quick_attack_debuff", {}, flags = {
		force_staff_primary = { ANY_HIT, talent = "psyker_force_staff_quick_attack_bonus" },
	} },
	-- The coated saw: its hits but for those on a shield, and the rip's damage
	-- (saw_p1_coating_poison_brittleness, weapon_buff_templates.lua:1909-1993); only the coated saw's
	-- hits have these profiles (saw_p1_m1.lua).
	{ "saw_rending_debuff", {
		saw_light_linesman_ap = SAW_HIT,
		saw_light_smiter_ap = SAW_HIT,
		saw_heavy_linesman_ap = SAW_HIT,
		saw_heavy_sticky_ap = SAW_HIT,
		saw_heavy_sticky_ap_rip = { DAMAGE },
	} },
	-- The combat sword's special, at exactly 1 (weapon_buff_templates.lua:860-875).
	{ "rending_debuff_medium", { light_combatsword_p2_special = { ANY_HIT, from = 1, to = 1 } } },
	-- The shotgun's special shell, whose profile its ordinary shells have too
	-- (shotgun_shotshell_templates.lua:283-339, shotshell_templates.lua:299, 322).
	{ "shotgun_special_rending_debuff", { shotgun_p4_m2 = { ANY_HIT, shell = true } } },
}

local SLOT, HEARD = {}, {}

for slot = 1, #SOURCES do
	local source = SOURCES[slot]

	SLOT[source[1]] = slot
	HEARD[slot] = next(source[2]) ~= nil or source.flags ~= nil or source.types ~= nil
end

Renewals.SOURCES = SOURCES
Renewals.SLOT = SLOT
Renewals.SLOTS = #SOURCES
Renewals.HEARD = HEARD

-- The status states of the boss bars' targets, by unit: a boss normally has no healthbar entry whose
-- state could take the hit. HealthbarsCore.lua enters a state at each of its polls; reset empties the
-- table.
local BOSS_STATES = {}

Renewals.BOSS_STATES = BOSS_STATES

-- The rules as compile resolves them: by damage profile (the table a client's report holds,
-- attack_report_manager.lua:154-155) and by attack type, each a list of rules { n = }. NO_PROC: the
-- profiles whose hits fire no on_hit proc (skip_on_hit_proc, attack.lua:602), which the talents behind
-- `types` are. BY_PROFILE is false until the first report a client looks up, so a host builds none of
-- them.
local BY_PROFILE, BY_TYPE, NO_PROC = false, nil, nil
local DAMAGE_PROFILES, HAS_EXTENSION, LOG

local function add_rule(lists, key, slot, rule, except)
	local list = lists[key]

	if not list then
		list = { n = 0 }
		lists[key] = list
	end

	local n = list.n + 1

	list.n = n
	list[n] = {
		slot = slot,
		when = rule[1],
		from = rule.from or 0,
		to = rule.to or math_huge,
		attacker = rule.talent ~= nil or rule.charges ~= nil or rule.shell ~= nil,
		talent = rule.talent or false,
		companion = rule.companion or false,
		charges = rule.charges or false,
		except = except or false,
	}
end

local function report_missing(what, name, template)
	if LOG then
		LOG(string_format("Healthbars: the game has no damage profile %s%s; Time (s) does not see its hits renew %s",
			what, name, template))
	end
end

-- Resolves SOURCES against the game's profiles. One the game no longer has, or a flag none of them
-- has: its row is off, with one log line.
local function compile()
	local profiles = DAMAGE_PROFILES()

	profiles = type(profiles) == "table" and profiles or {}
	BY_PROFILE, BY_TYPE, NO_PROC = {}, {}, {}

	for _, profile in pairs(profiles) do
		if profile.skip_on_hit_proc then
			NO_PROC[profile] = true
		end
	end

	for slot = 1, #SOURCES do
		local source = SOURCES[slot]
		local template = source[1]

		for name, rule in pairs(source[2]) do
			local profile = rawget(profiles, name)

			if profile then
				add_rule(BY_PROFILE, profile, slot, rule)
			else
				report_missing("", name, template)
			end
		end

		if source.flags then
			for flag, rule in pairs(source.flags) do
				local found = false

				for _, profile in pairs(profiles) do
					if profile[flag] then
						found = true
						add_rule(BY_PROFILE, profile, slot, rule)
					end
				end

				if not found then
					report_missing("with ", flag, template)
				end
			end
		end

		if source.types then
			for attack_type, rule in pairs(source.types) do
				add_rule(BY_TYPE, attack_type, slot, rule, rule.except and rawget(profiles, rule.except))
			end
		end
	end

	return BY_PROFILE
end

-- deps:
--   damage_profiles()   returns the game's DamageProfileTemplates; called once, at the first report a
--                       client looks up
--   has_extension(unit, system)   ScriptUnit.has_extension
--   log(message)        where a damage profile the game no longer has is reported (optional)
function Renewals.init(deps)
	if type(deps) ~= "table" or type(deps.damage_profiles) ~= "function" or type(deps.has_extension) ~= "function" then
		error("Renewals.init: deps.damage_profiles and deps.has_extension (functions) are required", 2)
	end

	DAMAGE_PROFILES, HAS_EXTENSION, LOG = deps.damage_profiles, deps.has_extension, deps.log
	BY_PROFILE = false
end

-- Whether one of `unit`'s companions has the buff `name`: every client knows a player's companions, also
-- after a hot join (minion_companion_servo_skull_unit_template.lua:215-220), and is told of their buffs
-- (minion_buff_extension.lua:403-441). A companion that is gone has no extension.
local function companion_has(unit, name)
	local spawner = HAS_EXTENSION(unit, "companion_spawner_system")

	if spawner then
		local companions = spawner:companion_units()

		for i = 1, #companions do
			local buffs = HAS_EXTENSION(companions[i], "buff_system")

			if buffs and buffs:current_stacks(name) > 0 then
				return true
			end
		end
	end

	return false
end

-- Whether `unit`, a hit's attacker (a companion's hits name its owner, attack.lua:391-396), has what
-- `rule` asks of it: its talent (buff_template_tier answers for a teammate too,
-- player_husk_talent_extension.lua:74-76) or its companion's buff, its melee weapon's charges or its
-- special shell (synced to every client, player_husk_data_component_config.lua). Read at every such
-- hit, so nothing of a unit is kept. No unit, or one without the extension or the component, an enemy or
-- one that left, has none of it.
local function attacker_has(rule, unit)
	local talent = rule.talent

	if talent then
		local extension = HAS_EXTENSION(unit, "talent_system")
		local tier_of = extension and extension.buff_template_tier

		if tier_of and tier_of(extension, talent) ~= nil then
			return true
		end

		local companion = rule.companion

		return companion and companion_has(unit, companion)
	end

	local extension = HAS_EXTENSION(unit, "unit_data_system")
	-- An enemy's has no components.
	local read_component = extension and extension.read_component

	if not read_component then
		return false
	end

	local charges = rule.charges

	if charges then
		local weapon = read_component(extension, "slot_primary")

		return weapon ~= nil and (weapon.num_special_charges or 0) >= charges
	end

	local action = read_component(extension, "weapon_action")

	-- Whether the shell in the running shot is a special one: it stays set until the next action
	-- (action_handler.lua:319-327), while the slot's own flag ends with the shot.
	return action ~= nil and action.special_active_at_start == true
end

-- The hit `entry` against each rule of the list `rules`: the stacks first, the attacker last.
local function apply(st, entry, t, rules)
	local hits, hit_n = st.hits, st.hit_n
	local damage, result = entry.damage or 0, entry.attack_result

	for k = 1, rules.n do
		local rule = rules[k]
		local slot = rule.slot
		local n = hit_n[slot]

		if n >= rule.from and n <= rule.to then
			local when = rule.when
			local renews

			if when == ANY_HIT then
				renews = true
			elseif when == UNSHIELDED_HIT then
				renews = result ~= "shield_blocked" and result ~= "shield_absorbed"
			else
				renews = damage > 0 and (when == DAMAGE or result == "damaged") and
					entry.damage_profile ~= rule.except
			end

			if renews and (not rule.attacker or attacker_has(rule, entry.attacking_unit)) then
				hits[slot] = t
			end
		end
	end
end

-- One attack report `entry` (AttackReportManager's ring) on the enemy of status state `st`, dated
-- gameplay time `t`: writes st.hits[slot] for every source it renews. The stacks are those of the last
-- poll (st.hit_n, the timer model), so a hit on an enemy without the source can count too. That does no
-- harm, nor does a report that arrives before the stack it applied: a hit older than the buff's own
-- start counts for nothing (the timer model).
function Renewals.note(st, entry, t)
	local attack_type = entry.attack_type

	-- Most reports: the DoTs' own ticks, which renew nothing.
	if attack_type == "buff" then
		return
	end

	local profile = entry.damage_profile
	local rules = (BY_PROFILE or compile())[profile]

	if rules then
		apply(st, entry, t, rules)
	end

	-- A report can come without an attack type.
	rules = attack_type and BY_TYPE[attack_type]

	if rules and not NO_PROC[profile] then
		apply(st, entry, t, rules)
	end
end

-- Lets every unit of the game session go (HealthbarsRecords.lua's bind and wipe).
function Renewals.reset()
	table_clear(BOSS_STATES)
end

return Renewals
