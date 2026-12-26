--- Which hits renew an effect on an enemy, so that a client can count Time (s) from them.
-- The server tells no client when it renews a buff at its stack cap or at an applier's own maximum, but it reports
-- every attack on a living enemy. So a hit that renews an effect restarts its countdown on a client.
-- HealthbarsRecords.lua hands the reports to Renewals.note, HealthbarsStatus.lua counts from the times noted.
-- HealthbarsCore.lua loads this file once; what it needs of the game comes through Renewals.init.

local Renewals = {}

local error = error
local math_huge = math.huge
local math_min = math.min
local pairs = pairs
local pcall = pcall
local rawget = rawget
local string_format = string.format
local table_clear = table.clear
local tostring = tostring
local type = type

--- What a hit must have done: reached the enemy; dealt damage with the result "damaged"; dealt damage; hit no shield.
local ANY_HIT, DAMAGING_HIT, DAMAGE, UNSHIELDED_HIT = 1, 2, 3, 4

--- The flamers and Purgatus renew at their own maximum: 8 to 16, by a weapon stat that a client doesn't know of another
-- player's.
local FLAME = { ANY_HIT, from = 8, to = 16 }
--- The shooting servo skull's shots, with its owner's talent or while it follows an order.
local SKULL_SHOT = { ANY_HIT, from = 8, talent = "cryptic_servo_skull_order",
	companion = "cryptic_servo_skull_temporary_buff" }
--- The 2h maul's melee hits add nothing below 40 special charges and renew at exactly 12. Only it has their profiles.
local MAUL_HIT = { DAMAGING_HIT, from = 12, to = 12, charges = 40 }
local SAW_HIT = { UNSHIELDED_HIT }

--- Blessings renew at exactly the lower of their own maximum and the source's stack cap, with their weapon in hand.
-- read_item takes both from the game's data; `from` only spares the look at the weapon.
-- Skullcrusher and Thunderstrike: a client sees no staggers, so every hit counts and a time can be 5 s too long.
local STAGGERED = { ANY_HIT, from = 8, blessing = true }
--- Brittleness.
local REND = { ANY_HIT, from = 16, blessing = true }
--- Brittleness by the flamers, Purgatus and the 2h maul's melee hits.
local REND_BURN = { ANY_HIT, from = 20, blessing = true }
--- Warpfire at a critical hit: the staffs at 6 stacks, the force swords at 3, 6, 9 or 12 by their tier.
local WARP_CRIT = { ANY_HIT, from = 3, crit = true, blessing = true }

--- Talents. What no report tells counts as given, so a time can be too long, by the source's window at most.
-- The Ogryn's shots in his ranged stance: a client isn't told of a teammate's, so his shots outside it count too.
local STANCE_SHOT = { ANY_HIT, from = 16, special_rule = "ogryn_ranged_stance_fire_shots",
	while_buff = "ogryn_ranged_stance_fire_shots" }
--- The Veteran's shot or swing whose first enemy was the last one's first too (first_again).
-- The talent hears of no shot from a melta's beam, so that renews nothing.
local REND_AGAIN = { ANY_HIT, from = 16, talent = "veteran_consecutive_hits_apply_rending", again = true,
	except = "default_meltagun_secondary" }
--- The Skitarius's hits that always come with an electrocution. The reports don't tell of his other ones.
local REND_SHOCK = { ANY_HIT, from = 16, talent = "cryptic_electrocution_applies_brittleness" }

--- The sources with hits, in slot order: the buff template, then its rules by damage profile, by a flag of the profile
-- (`flags`), by attack type (`types`) and for the profiles of OWN_HITS (`own`). One rule that takes the hit is enough.
-- A rule holds what the hit must have done, and
--   from, to                  the source's own stacks at the last poll (default: any)
--   crit, elite               it is a critical hit; the enemy is an elite
--   again                     it hit the same enemy first as the attacker's last shot or swing did
--   blessing                  a blessing of the weapon in hand renews at this many stacks and takes it (BLESSING_HITS)
--   talent, companion         a buff template from the attacker's talent, or else one that a companion of his has
--   special_rule, while_buff  a special rule from his talent, and a buff he has now (asked of the own player alone)
--   charges, shell            special charges on his melee weapon, at least; his shot is a special shell
--   buff                      the report has a buff's attack type, as a DoT's tick has
--   except                    a damage profile whose hits don't count (`types`), nor as shots for `again`
-- A client counts every other source, and every applier without a rule, from the stacks alone.
local SOURCES = {
	-- The Phosphor Blast Pistol's shot, and its backblast, which also renews with 0 damage and behind a shield.
	{ "phosphor_burn", {
		phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT },
		phosphor_pistol_backblast_explosion = { ANY_HIT },
	} },
	-- The same pistol's Brittleness, by the shot alone.
	{ "phosphor_rending_debuff", { phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT } } },
	-- Burn. The gauntlet's and thumper's explosions are shots too, as their profiles have count_as_ranged_attack.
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
	}, flags = { count_as_ranged_attack = STANCE_SHOT }, types = {
		-- The blessing for critical shots, at 3 to 15 stacks by its tier.
		ranged = { { DAMAGE, from = 3, crit = true, blessing = true }, STANCE_SHOT },
		melee = { { DAMAGE, from = 12, to = 12, talent = "dauntless_passive_burn_on_melee_hit" } },
		explosion = { { DAMAGE, from = 8, talent = "ogryn_explosions_burn", except = "powermaul_explosion" } },
	} },
	-- Warpfire, by Purgatus and by blessings.
	{ "warp_fire", { default_warpfire_assault = FLAME, default_warpfire_assault_burst = FLAME }, own = WARP_CRIT,
		types = { melee = { WARP_CRIT }, ranged = { WARP_CRIT } } },
	-- Chordclaw Bleed.
	{ "bleed_long", { chordclaw_stab_bleed = { DAMAGE } } },
	-- Empyric Shock: a Psyker's primary staff attack, with the talent.
	{ "psyker_force_staff_quick_attack_debuff", {}, flags = {
		force_staff_primary = { ANY_HIT, talent = "psyker_force_staff_quick_attack_bonus" },
	} },
	-- The coated saw. Only its hits have these profiles.
	{ "saw_rending_debuff", {
		saw_light_linesman_ap = SAW_HIT,
		saw_light_smiter_ap = SAW_HIT,
		saw_heavy_linesman_ap = SAW_HIT,
		saw_heavy_sticky_ap = SAW_HIT,
		saw_heavy_sticky_ap_rip = { DAMAGE },
	} },
	-- The combat sword's special.
	{ "rending_debuff_medium", { light_combatsword_p2_special = { ANY_HIT, from = 1, to = 1 } } },
	-- The shotgun's special shell. Its ordinary shells have the same profile.
	{ "shotgun_special_rending_debuff", { shotgun_p4_m2 = { ANY_HIT, shell = true } } },
	{ "increase_damage_received_while_staggered", {}, own = STAGGERED,
		types = { melee = { STAGGERED }, push = { STAGGERED } } },
	{ "increase_impact_received_while_staggered", {}, own = STAGGERED,
		types = { melee = { STAGGERED }, push = { STAGGERED } } },
	-- Brittleness, by blessings and by talents. A bleed's tick counts as a hit of the weapon that made it bleed.
	{ "rending_debuff", {
		arc_grenade_chain_jump_damage = { ANY_HIT, from = 16, special_rule = "cryptic_arc_grenade_gives_brittleness" },
		dauntless_buff_drone = { ANY_HIT, from = 16, special_rule = "dauntless_buff_drone_brittleness", elite = true,
			buff = true },
		bleeding = { ANY_HIT, from = 16, blessing = true, buff = true },
		powermaul_p3_light_linesman = REND_SHOCK,
		powermaul_p3_light_tank = REND_SHOCK,
		powermaul_p3_light_smiter = REND_SHOCK,
		powermaul_p3_light_smiter_pushfollow = REND_SHOCK,
		powermaul_p3_heavy_tank = REND_SHOCK,
		powermaul_p3_heavy_smiter = REND_SHOCK,
		powermaul_p3_pushfollow_special = REND_SHOCK,
		powermaul_weapon_special = REND_SHOCK,
		arc_grenade = REND_SHOCK,
		cryptic_discharge_explosion = REND_SHOCK,
		force_field_explosion_damage = REND_SHOCK,
		cryptic_overload_keystone_debuff_explosion = REND_SHOCK,
	}, own = REND, flags = {
		initial_pounce = { ANY_HIT, from = 16, talent = "adamant_dog_applies_brittleness" },
	}, types = {
		melee = { REND, REND_AGAIN },
		ranged = { REND, REND_AGAIN },
		push = { REND, { ANY_HIT, from = 16, talent = "ogryn_pushing_applies_brittleness" } },
		arc = { REND_SHOCK },
	} },
	{ "rending_burn_debuff", {}, types = { melee = { REND_BURN }, ranged = { REND_BURN } } },
}

--- The blessed weapons' own hits of another attack type than melee, push and ranged.
-- Any other explosion, a grenade's or an ability's, is no hit of the weapon in hand.
local OWN_HITS = {
	"powermaul_explosion", "powermaul_explosion_outer", "powermaul_explosion_m2", "powermaul_explosion_outer_m2",
	"ogryn_powermaul_explosion", "ogryn_powermaul_explosion_outer",
	"powermaul_shield_block_special", "powermaul_p3_pushfollow_special", "powermaul_p3_arc_chain_lightning_link_damage",
	"close_gauntlet_demolitions", "close_special_gauntlet_demolitions", "default_gauntlet_demolitions",
	"ogryn_thumper_p1_m2_close", "ogryn_thumper_p1_m2_close_instant", "ogryn_thumper_p1_m2_default",
	"ogryn_thumper_p1_m2_default_instant",
	"close_force_staff_demolition", "default_force_staff_demolition",
	"close_force_staff_p4_demolition", "force_staff_p4_demolition",
}

--- A player's melee, push and ranged hits that aren't of the weapon in hand, so no blessing takes them: of the body,
-- of abilities, of the servo skull, and of what was thrown.
local OTHER_HITS = {
	"zealot_dash_impact", "ogryn_charge_impact", "ogryn_charge_impact_damage", "adamant_charge_impact",
	"slide_knockdown", "ogryn_dodge_impact", "push_test", "psyker_shield_stagger", "dauntless_whip",
	"dauntless_whip_flay",
	"hordes_buff_damage_reflection_hit", "hordes_buff_high_damage_reflection_hit",
	"default_companion_servo_skull_lasgun_killshot", "improved_companion_servo_skull_lasgun_killshot",
	"companion_servo_skull_flamer",
	"zealot_throwing_knives", "psyker_throwing_knives", "psyker_throwing_knives_pierce", "psyker_throwing_knives_aimed",
	"psyker_throwing_knives_aimed_pierce", "psyker_throwing_knives_psychic_fortress",
	"frag_grenade_impact", "krak_grenade_impact", "fire_grenade_impact", "adamant_grenade_impact",
	"ogryn_grenade_impact", "ogryn_grenade_box_impact", "ogryn_grenade_box_cluster_impact",
	"ogryn_friendly_rock_impact",
	"broker_flash_grenade_impact", "broker_missile_launcher_impact",
}

--- What Renewals.init was given.
local DAMAGE_PROFILES, BLESSING_DATA, HAS_EXTENSION, LOG

--- Checks whether an attacker can have a buff. A teammate counts as having it, as a client isn't told of his.
-- His extension raises for current_stacks, so ask for has_buff_using_buff_template first, which it lacks.
-- param: unit
-- string: name buff template
-- treturn: bool
local function may_have_buff(unit, name)
	local buffs = HAS_EXTENSION(unit, "buff_system")

	return not (buffs and buffs.has_buff_using_buff_template) or buffs:current_stacks(name) > 0
end

--- Checks whether an enemy or a companion has a buff. Every client is told of theirs.
-- param: unit
-- string: name buff template
-- treturn: bool
local function has_buff(unit, name)
	local buffs = HAS_EXTENSION(unit, "buff_system")

	return buffs ~= nil and buffs:current_stacks(name) > 0
end

--- Blessing check: a ranged hit, or one whose profile counts as ranged.
-- tab: entry attack report
-- treturn: bool
local function ranged_hit(entry)
	return entry.attack_type == "ranged" or entry.damage_profile.count_as_ranged_attack == true
end

--- Blessing check: a ranged hit or an explosion.
-- tab: entry attack report
-- treturn: bool
local function ranged_or_explosion_hit(entry)
	return entry.attack_type == "explosion" or ranged_hit(entry)
end

--- Blessing check: an explosion.
-- tab: entry attack report
-- treturn: bool
local function explosion_hit(entry)
	return entry.attack_type == "explosion"
end

--- Blessing check: a weakspot hit.
-- tab: entry attack report
-- treturn: bool
local function weakspot_hit(entry)
	return entry.hit_weakspot == true
end

--- Blessing check: a weakspot hit of the combat sword p4 while its blade is blessed.
-- A client isn't told of a teammate's blade, but blessed hits add Sanctification, so an enemy without it had none.
-- tab: entry attack report
-- treturn: bool
local function blessed_swing(entry)
	return entry.attack_type == "melee" and entry.hit_weakspot == true and
		may_have_buff(entry.attacking_unit, "melee_power_bonus_on_bless") and has_buff(entry.attacked_unit, "holy")
end

--- Blessing check: a hit whose profile is a weapon's special.
-- tab: entry attack report
-- treturn: bool
local function special_hit(entry)
	return entry.damage_profile.weapon_special == true
end

--- Blessing check: a melee hit.
-- tab: entry attack report
-- treturn: bool
local function melee_hit(entry)
	return entry.attack_type == "melee"
end

--- Blessing check: a hit of the crowbar with its special on, but not its push follow-up, whose damage is blunt.
-- tab: entry attack report
-- tab: unit_data the attacker's unit data extension
-- string: slot_name the weapon's slot
-- treturn: bool
local function active_melee_hit(entry, unit_data, slot_name)
	return entry.attack_type == "melee" and entry.damage_profile.name ~= "light_crowbar_tank" and
		unit_data:read_component(slot_name).special_active == true
end

--- Blessing check: a force sword's hit or slash with damage.
-- tab: entry attack report
-- treturn: bool
local function sword_hit(entry)
	return (entry.attack_type == "melee" or entry.damage_profile.warp_slice == true) and (entry.damage or 0) > 0
end

--- What a blessing asks of a hit beyond its rule, by its buff template. One not listed takes all that its rule takes.
-- The charged lasgun's asks for a charge, which its every shot has and its stab has not.
local BLESSING_HITS = {
	weapon_trait_bespoke_bolter_p1_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_plasmagun_p1_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_ogryn_gauntlet_p1_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_ogryn_thumper_p2_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_lasgun_p2_targets_receive_rending_debuff_on_charged_shots = ranged_hit,
	-- The flames alone, no bash: only the 2h maul's renews at a melee hit.
	weapon_trait_bespoke_flamer_p1_burned_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_flamer_pistol_p1_burned_targets_receive_rending_debuff = ranged_hit,
	weapon_trait_bespoke_forcestaff_p2_burned_targets_receive_rending_debuff = ranged_hit,
	-- The charged attack's explosion alone.
	weapon_trait_bespoke_forcestaff_p1_rend_armor_on_aoe_charge = explosion_hit,
	weapon_trait_bespoke_combataxe_p3_stacking_rending_on_weakspot_parent = weakspot_hit,
	weapon_trait_bespoke_combatknife_p1_stacking_rending_on_weakspot_parent = weakspot_hit,
	weapon_trait_bespoke_combatsword_p3_stacking_rending_on_weakspot_parent = weakspot_hit,
	weapon_trait_bespoke_dual_shivs_p1_stacking_rending_on_weakspot_parent = weakspot_hit,
	weapon_trait_bespoke_forcesword_p1_stacking_rending_on_weakspot_parent = weakspot_hit,
	weapon_trait_bespoke_combatsword_p4_targets_receive_holy_dot_and_rending_debuff_on_weakspot_hit = blessed_swing,
	weapon_trait_bespoke_ogryn_powermaul_p1_targets_receive_rending_debuff_on_weapon_special_attacks = special_hit,
	weapon_trait_bespoke_powersword_p1_targets_receive_rending_debuff_on_weapon_special_attacks = special_hit,
	weapon_trait_bespoke_powersword_p3_targets_receive_rending_debuff_on_weapon_special_attacks = special_hit,
	weapon_trait_bespoke_ogryn_rippergun_p1_targets_receive_rending_debuff_on_weapon_special = melee_hit,
	weapon_trait_bespoke_crowbar_p1_targets_receive_rending_debuff_on_weapon_special = active_melee_hit,
	-- The staffs' blessing asks for no damage.
	weapon_trait_bespoke_forcestaff_p1_warp_burninating_on_crits = ranged_or_explosion_hit,
	weapon_trait_bespoke_forcestaff_p4_warp_burninating_on_crits = ranged_or_explosion_hit,
	weapon_trait_bespoke_forcesword_p1_warp_burninating_on_crit = sword_hit,
	weapon_trait_bespoke_forcesword_2h_p1_warp_burninating_on_crit = sword_hit,
}

--- A source's place in a state's `hits`, by buff template.
local SLOT = {}

for slot = 1, #SOURCES do
	SLOT[SOURCES[slot][1]] = slot
end

Renewals.SOURCES = SOURCES
Renewals.OWN_HITS = OWN_HITS
Renewals.OTHER_HITS = OTHER_HITS
Renewals.BLESSING_HITS = BLESSING_HITS
Renewals.SLOT = SLOT
Renewals.SLOTS = #SOURCES

--- The boss bars' status states by unit, as a boss normally has no healthbar entry whose state could take the hit.
-- HealthbarsCore.lua enters a state at each of its polls.
local BOSS_STATES = {}

Renewals.BOSS_STATES = BOSS_STATES

--- The compiled rules by damage profile and by attack type, each a list { n =, again = the rule with `again` or nil }.
-- NO_PROC: the profiles without an on_hit proc, on which the talents and blessings behind `types` rest.
-- OTHER: those of OTHER_HITS. BUFF_HITS: those of the rules with `buff`, a shortcut for the many ticks of DoTs.
-- BY_PROFILE is false until a client looks up its first report, so a host compiles nothing.
local BY_PROFILE, BY_TYPE, NO_PROC, OTHER, BUFF_HITS = false, nil, nil, nil, nil
--- Whether a question about an attacker raised in this load (attacker_fits).
local ATTACKERS_OFF = false

--- What a weapon's blessings apply, by item: { [slot] = { n = stacks at which it renews, takes = check or false } },
-- with bleeds = true if one makes the enemy bleed; NOTHING if none applies any. An item's traits never change.
local ITEMS, NOTHING = {}, {}
--- From Renewals.init's blessing_data, at the first item read.
local TRAIT_TEMPLATES, MASTER_ITEMS, BUFF_TEMPLATES = false, nil, nil

--- Each player's last shot or swing: { enemy = the first it hit, began = when, again = the one before had the same }.
local SHOTS = {}
--- Seconds after its first hit in which another hit is still of the same swing or shot.
-- The next swing's hits come at least 0.25 s later, the next shot's 0.059 s. One shot's can arrive in two frames.
local SWING, SHOT = 0.25, 0.05

--- Adds a rule with all its fields set to the list for a key, which it makes if needed.
-- tab: lists BY_PROFILE or BY_TYPE
-- param: key damage profile or attack type
-- int: slot the source's slot
-- tab: rule one of SOURCES
-- ?tab: except damage profile whose hits don't count
local function add_rule(lists, key, slot, rule, except)
	local list = lists[key]

	if not list then
		list = { n = 0 }
		lists[key] = list
	end

	local n = list.n + 1

	list[n] = {
		slot = slot,
		when = rule[1],
		from = rule.from or 0,
		to = rule.to or math_huge,
		crit = rule.crit or false,
		attacker = rule.blessing or rule.talent ~= nil or rule.special_rule ~= nil or rule.charges ~= nil or
			rule.shell ~= nil,
		blessing = rule.blessing or false,
		talent = rule.talent or false,
		special_rule = rule.special_rule or false,
		again = rule.again or false,
		while_buff = rule.while_buff or false,
		elite = rule.elite or false,
		companion = rule.companion or false,
		charges = rule.charges or false,
		except = except or false,
	}
	list.n = n

	if rule.again then
		list.again = list[n]
	end
end

--- Logs a message, if Renewals.init was given a log.
-- string: message
local function report(message)
	if LOG then
		LOG(message)
	end
end

--- Returns one of the game's damage profiles, or nil with one log line.
-- tab: profiles
-- string: name
-- string: off what doesn't work without it, for the log
-- treturn: ?tab
local function profile_of(profiles, name, off)
	local profile = rawget(profiles, name)

	if not profile then
		report(string_format("Healthbars: the game has no damage profile %s; Time (s) %s", name, off))
	end

	return profile
end

--- Resolves the rules against the game's damage profiles. One whose profile or flag is gone is off, with a log line.
-- treturn: tab BY_PROFILE
local function compile()
	local ok, profiles = pcall(DAMAGE_PROFILES)

	BY_PROFILE, BY_TYPE, NO_PROC, OTHER, BUFF_HITS = {}, {}, {}, {}, {}

	if not ok or type(profiles) ~= "table" then
		report("Healthbars: the game's damage profiles were not found; Time (s) sees no hit renew an effect")

		return BY_PROFILE
	end

	for _, profile in pairs(profiles) do
		if profile.skip_on_hit_proc then
			NO_PROC[profile] = true
		end
	end

	for i = 1, #OTHER_HITS do
		local profile = profile_of(profiles, OTHER_HITS[i], "takes its hits for the weapon's in hand")

		if profile then
			OTHER[profile] = true
		end
	end

	local own_hits, n_own = {}, 0

	for i = 1, #OWN_HITS do
		local profile = profile_of(profiles, OWN_HITS[i], "does not take its hits for the weapon's in hand")

		if profile then
			n_own = n_own + 1
			own_hits[n_own] = profile
		end
	end

	for slot = 1, #SOURCES do
		local source = SOURCES[slot]
		local off = "does not see its hits renew " .. source[1]

		for name, rule in pairs(source[2]) do
			local profile = profile_of(profiles, name, off)

			if profile then
				add_rule(BY_PROFILE, profile, slot, rule)

				if rule.buff then
					BUFF_HITS[profile] = true
				end
			end
		end

		if source.own then
			for i = 1, n_own do
				add_rule(BY_PROFILE, own_hits[i], slot, source.own)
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
					report(string_format("Healthbars: the game has no damage profile with %s; Time (s) %s", flag, off))
				end
			end
		end

		if source.types then
			for attack_type, rules in pairs(source.types) do
				for i = 1, #rules do
					local rule = rules[i]

					add_rule(BY_TYPE, attack_type, slot, rule, rule.except and rawget(profiles, rule.except))
				end
			end
		end
	end

	return BY_PROFILE
end

--- Takes what the file needs of the game.
-- tab: deps
--   damage_profiles()            the game's damage profiles; called once, at a client's first report
--   blessing_data()              WeaponTraitTemplates, MasterItems and BuffTemplates; called once, at the first item
--   has_extension(unit, system)  ScriptUnit.has_extension
--   log(message)                 optional, for a profile the game no longer has and for errors
function Renewals.init(deps)
	if type(deps) ~= "table" or type(deps.damage_profiles) ~= "function" or type(deps.blessing_data) ~= "function" or
			type(deps.has_extension) ~= "function" then
		error("Renewals.init: deps.damage_profiles, deps.blessing_data and deps.has_extension (functions) are " ..
			"required", 2)
	end

	DAMAGE_PROFILES, BLESSING_DATA = deps.damage_profiles, deps.blessing_data
	HAS_EXTENSION, LOG = deps.has_extension, deps.log
end

--- Returns a blessing's value for its kth source.
-- param: value a list with one entry per source, or one value for all
-- int: k
-- treturn: ?param
local function nth(value, k)
	if type(value) == "table" then
		return value[k]
	end

	return value
end

--- Reads into ITEMS what the blessings on an item apply, as the game does when it makes their buffs.
-- A tier may hold only what it changes of the buff template. The combat sword p4's blessing has several sources, in
-- lists. The game's own bots' items have no traits.
-- tab: item
-- treturn: tab the entry in ITEMS
local function read_item(item)
	local blessings = NOTHING
	local traits = item.traits or NOTHING

	if not TRAIT_TEMPLATES then
		TRAIT_TEMPLATES, MASTER_ITEMS, BUFF_TEMPLATES = BLESSING_DATA()
	end

	local definitions = MASTER_ITEMS.get_cached() or NOTHING

	for i = 1, #traits do
		local trait = traits[i]
		local trait_item = trait.id and rawget(definitions, trait.id)
		local template = trait_item and rawget(TRAIT_TEMPLATES, trait_item.trait)

		for name, tiers in pairs(template and template.buffs or NOTHING) do
			local buff_template = rawget(BUFF_TEMPLATES, name)
			local base, own = buff_template and buff_template.target_buff_data or NOTHING, nil

			for tier = trait.rarity or 1, 1, -1 do
				if tiers[tier] then
					own = tiers[tier].target_buff_data

					break
				end
			end

			own = own or NOTHING

			local sources = base.internal_buff_name or own.internal_buff_name

			for k = 1, type(sources) == "table" and #sources or 1 do
				local source = nth(own.internal_buff_name, k) or nth(base.internal_buff_name, k)
				local slot = source and SLOT[source]
				local target = slot and rawget(BUFF_TEMPLATES, source)

				if blessings == NOTHING and (target or source == "bleed") then
					blessings = {}
				end

				if source == "bleed" then
					blessings.bleeds = true
				elseif target then
					blessings[slot] = {
						n = math_min(nth(own.max_stacks, k) or nth(base.max_stacks, k) or math_huge,
							target.max_stacks_cap or target.max_stacks or math_huge),
						takes = BLESSING_HITS[name] or false,
					}
				end
			end
		end
	end

	ITEMS[item] = blessings

	return blessings
end

--- Checks whether a blessing of the weapon in the attacker's hand renews a source with this hit.
-- Every client knows the wielded slot and its item, also a teammate's and a bot's.
-- tab: entry attack report
-- int: slot the source's slot
-- int: n the source's stacks at the last poll
-- treturn: bool
local function blessed(entry, slot, n)
	if OTHER[entry.damage_profile] then
		return false
	end

	local unit = entry.attacking_unit
	local unit_data = HAS_EXTENSION(unit, "unit_data_system")
	local loadout = unit_data and unit_data.read_component and HAS_EXTENSION(unit, "visual_loadout_system")

	if not loadout then
		return false
	end

	local inventory = unit_data:read_component("inventory")
	local slot_name = inventory and inventory.wielded_slot
	local item = loadout:item_from_slot(slot_name)

	if not item then
		return false
	end

	local blessings = ITEMS[item] or read_item(item)
	local blessing = blessings[slot]

	if not blessing or blessing.n ~= n then
		return false
	end

	-- A bleed's tick does not say what made it: the weapon in hand, when it can.
	if entry.attack_type == "buff" and not blessings.bleeds then
		return false
	end

	local takes = blessing.takes

	return not takes or takes(entry, unit_data, slot_name)
end

--- Checks whether one of a unit's companions has a buff.
-- param: unit
-- string: name buff template
-- treturn: bool
local function companion_has(unit, name)
	local spawner = HAS_EXTENSION(unit, "companion_spawner_system")

	if spawner then
		local companions = spawner:companion_units()

		for i = 1, #companions do
			if has_buff(companions[i], name) then
				return true
			end
		end
	end

	return false
end

--- Checks whether a hit's attacker has what a rule asks: a talent, a special rule, special charges or a special shell.
-- For a companion's hit the attacker is its owner. Nothing of a unit is kept, so this is read at every such hit.
-- tab: rule
-- ?param: unit nil when the report names no attacker, or one that is gone
-- treturn: ?bool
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

	local special_rule = rule.special_rule

	if special_rule then
		local extension = HAS_EXTENSION(unit, "talent_system")
		local has_special_rule = extension and extension.has_special_rule

		return has_special_rule and has_special_rule(extension, special_rule) == true and
			(not rule.while_buff or may_have_buff(unit, rule.while_buff))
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

	-- This stays set until the next action, while the slot's own flag ends with the shot.
	return action ~= nil and action.special_active_at_start == true
end

--- Checks whether an enemy is an elite.
-- param: unit
-- treturn: ?bool
local function is_elite(unit)
	local extension = HAS_EXTENSION(unit, "unit_data_system")
	local breed = extension and extension:breed()
	local tags = breed and breed.tags

	return tags and tags.elite == true
end

--- Asks the questions of attacker_fits, which calls it protected.
-- tab: rule
-- tab: entry attack report
-- int: n the source's stacks at the last poll
-- treturn: ?bool
local function asked(rule, entry, n)
	if rule.blessing then
		return blessed(entry, rule.slot, n)
	end

	return attacker_has(rule, entry.attacking_unit) and (not rule.elite or is_elite(entry.attacked_unit))
end

--- Checks whether the attacker and the enemy are what a rule asks.
-- A component raises for a field that a patch took away. The first error turns off the rules with an attacker for this
-- load, with one log line, so it doesn't reach the HUD element, which would turn off the healthbars.
-- tab: rule
-- tab: entry attack report
-- int: n the source's stacks at the last poll
-- treturn: ?bool
local function attacker_fits(rule, entry, n)
	if ATTACKERS_OFF then
		return false
	end

	local ok, fits = pcall(asked, rule, entry, n)

	if ok then
		return fits
	end

	ATTACKERS_OFF = true
	report("Healthbars: Time (s) no longer sees the hits of talents and blessings renew an effect: " .. tostring(fits))

	return false
end

--- Checks whether a hit is on the first enemy of its attacker's shot or swing, and the one before had the same first.
-- As the Veteran's talent keeps it: a hit that kills doesn't count, nor one that no shot or swing makes.
-- tab: rule the one with `again`
-- tab: entry attack report
-- string: attack_type
-- number: t gameplay time
-- treturn: bool
local function first_again(rule, entry, attack_type, t)
	local attacker, enemy, profile = entry.attacking_unit, entry.attacked_unit, entry.damage_profile

	if entry.attack_result == "died" or profile == rule.except or OTHER[profile] then
		return false
	end

	local shot = SHOTS[attacker]

	if not shot then
		-- Only players have talents. Enemies' hits on players have reports too.
		if not HAS_EXTENSION(attacker, "talent_system") then
			return false
		end

		shot = { enemy = false, began = -math_huge, again = false }
		SHOTS[attacker] = shot
	end

	if t - shot.began > (attack_type == "melee" and SWING or SHOT) then
		shot.again = shot.enemy == enemy
		shot.enemy, shot.began = enemy, t
	end

	return shot.again and shot.enemy == enemy
end

--- Checks a hit against each rule of a list, the stacks first and the attacker last, and dates what it renews.
-- tab: st status state
-- tab: entry attack report
-- number: t gameplay time
-- tab: rules
-- ?bool: again what first_again says of the hit
local function apply(st, entry, t, rules, again)
	local hits, seen_n = st.hits, st.seen_n
	local damage, result = entry.damage or 0, entry.attack_result

	for k = 1, rules.n do
		local rule = rules[k]
		local slot = rule.slot
		local n = seen_n[slot]

		if n >= rule.from and n <= rule.to and hits[slot] ~= t and (not rule.crit or entry.is_critical_strike) and
				(not rule.again or again) and entry.damage_profile ~= rule.except then
			local when = rule.when
			local renews

			if when == ANY_HIT then
				renews = true
			elseif when == UNSHIELDED_HIT then
				renews = result ~= "shield_blocked" and result ~= "shield_absorbed"
			else
				renews = damage > 0 and (when == DAMAGE or result == "damaged")
			end

			if renews and (not rule.attacker or attacker_fits(rule, entry, n)) then
				hits[slot] = t
			end
		end
	end
end

--- Takes one attack report on an enemy and writes its time to st.hits for every source that the hit renews.
-- The stacks are those of the last poll, so a hit can count for a source that the enemy doesn't have. That does no
-- harm, as a hit older than the buff's own start counts for nothing.
-- ?tab: st the enemy's status state; without one the report only says which enemy a shot or swing hit first
-- tab: entry attack report
-- number: t gameplay time
function Renewals.note(st, entry, t)
	local attack_type, profile = entry.attack_type, entry.damage_profile
	local by_profile = BY_PROFILE or compile()

	-- Most reports: the DoTs' own ticks, which renew nothing but by the rules with `buff`.
	if attack_type == "buff" and not BUFF_HITS[profile] then
		return
	end

	local by_type = not NO_PROC[profile] and BY_TYPE[attack_type]
	local again = by_type and by_type.again and first_again(by_type.again, entry, attack_type, t)

	if not st then
		return
	end

	local rules = by_profile[profile]

	if rules then
		apply(st, entry, t, rules)
	end

	if by_type then
		apply(st, entry, t, by_type, again)
	end
end

--- Lets go of every unit and item of the game session.
function Renewals.reset()
	table_clear(BOSS_STATES)
	table_clear(ITEMS)
	table_clear(SHOTS)
end

return Renewals
