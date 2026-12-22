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
--   Renewals.note(st, entry, t)     one attack report on the enemy of state `st` (false: it has none)
--   Renewals.BOSS_STATES            the boss bars' states by unit
--   Renewals.reset()                a game session's units and items are let go
--   Renewals.SOURCES, OWN_HITS, OTHER_HITS, BLESSING_HITS   the rules as written (for the tests)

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
-- renews at exactly 12 (burn_scaled_on_special_charges, weapon_buff_templates.lua:3278-3315;
-- buff_utils.lua:55-85). Only this maul has these profiles, so they name the weapon.
local MAUL_HIT = { DAMAGING_HIT, from = 12, to = 12, charges = 40 }
local SAW_HIT = { UNSHIELDED_HIT }

-- Blessings. One that applies a source does so at a hit made with its weapon while that is in hand
-- (on_item_match, check_proc_functions.lua:727-733; is_item_slot_wielded, conditional_functions.lua:43-60)
-- and renews it at its own maximum, or below that at the source's stack cap (buff_utils.lua:55-85;
-- buff_extension_base.lua:614-651): at exactly the lower of the two. read_item takes both from the game's
-- data, so `from` here only spares the look at the weapon.
--
-- Skullcrusher and Thunderstrike: every hit on a staggered enemy (on_stagger_hit, check_proc_functions.lua:
-- 537-541), at the cap. A client does not see whether the enemy is staggered, so a hit on one that is not
-- counts too: their time can then be too long, by their 5 s at most.
local STAGGERED = { ANY_HIT, from = 8, blessing = true }
-- Brittleness, at the cap.
local REND = { ANY_HIT, from = 16, blessing = true }
-- The flamers' and Purgatus's (on_direct_flamer_hit, base_weapon_trait_buff_templates.lua:580-595) and the
-- 2h maul's melee hits (weapon_traits_bespoke_maul_2h_p1_buff_templates.lua:38-54; it asks for a burning
-- enemy, which its special makes one), at the cap.
local REND_BURN = { ANY_HIT, from = 20, blessing = true }
-- Warpfire at a critical hit: the staffs at 6 stacks, the force swords at 3, 6, 9 or 12 by their tier.
local WARP_CRIT = { ANY_HIT, from = 3, crit = true, blessing = true }

-- Talents. Some of what they ask no report tells, so a hit can count that renews nothing: the time is then too
-- long, by the source's window at most (Brittleness 5 s, Burn 4 s), and only until its stacks go.
--
-- The Ogryn's shots in his ranged stance: each shot renews Burn once on every enemy it hits, from 16 stacks on
-- (ogryn_buff_templates.lua:2354-2410). The stance gives him a buff of the rule's name, but tells no other player
-- of it, nor of its keyword (buff_settings.lua:26-31). So a teammate's shots outside it count too, on an enemy with 16
-- stacks or more: mostly just after his stance, or where a flamer keeps it there.
local STANCE_SHOT = { ANY_HIT, from = 16, special_rule = "ogryn_ranged_stance_fire_shots",
	while_buff = "ogryn_ranged_stance_fire_shots" }
-- The Veteran's: a shot or swing renews Brittleness on the first enemy it hits, if the last one that hit had the
-- same enemy first (veteran_buff_templates.lua:2499-2547), which the order of the reports tells (first_again). A
-- melta's beam tells the talent of no shot (action_shoot_beam.lua), so its hits renew nothing. Where the shell of a
-- bolter, bolt pistol or plasma gun explodes, the talent hears of the blast's hits after the shot itself
-- (action_shoot_hit_scan.lua:242; weapon_system.lua:92-99): it renews the first enemy of the blast, which need not
-- be the one aimed at.
local REND_AGAIN = { ANY_HIT, from = 16, talent = "veteran_consecutive_hits_apply_rending", again = true,
	except = "default_meltagun_secondary" }
-- The Skitarius's: every electrocution he applies or renews makes brittle (cryptic_buff_templates.lua:2513-2553).
-- With one come every hit of his own power maul (p3; powermaul_always_shock_hit, weapon_buff_templates.lua:986-1012)
-- and of the other one's special (action_sweep.lua:792-814; powermaul_p1_m1.lua:49-63), the explosions of his arc
-- grenade, Discharge, the force field and the Overload keystone (player_grenade_explosion_templates.lua:484-493,
-- player_explosion_templates.lua:255-309; weapon_system.lua:335-339, 451-479), and every arc, whose attack type no
-- other hit has: each enemy an arc of the arc rifle, the power maul p3, the grenade, Discharge or the force field
-- reaches is electrocuted and then hit (chain_lightning_action.lua:78-88, action_shoot_hit_scan.lua:288-303,
-- action_sweep.lua:1860-1873, arc_chain_lightning_source_utils.lua:191-195).
--
-- Without a rule, as no report says that they electrocuted: his hits while Discharge charges his weapon, the first
-- enemy of a critical swing, a push, the enemies around one that hit him (cryptic_buff_templates.lua:801-838,
-- 2450-2468, 3437-3466, 2267-2331), the other power maul's staggering hits (power_maul_shock_hit, weapon_buff_
-- templates.lua:649-677), and the 3 s after a perfect block or a staggering hit with one of the power maul p3's
-- blessings, whose every tick electrocutes anew (weapon_traits_bespoke_powermaul_p3_buff_templates.lua:22-60, 75-100;
-- power_maul_stun, weapon_buff_templates.lua:876-920): other electrocutions tick with the same profile. And an
-- electrocution that two Skitarii keep up tells the first one's talents alone (buff_extension_base.lua:1437-1451).
local REND_SHOCK = { ANY_HIT, from = 16, talent = "cryptic_electrocution_applies_brittleness" }

-- The sources with hits, in slot order: the buff template, then which hits renew it by their damage
-- profile (its name in DamageProfileTemplates), by a flag of their profile (`flags`) and by their
-- attack type (`types`, each a list of rules, for the talents and blessings any weapon's hit can carry); `own`
-- is a rule for the profiles of OWN_HITS. A hit renews a source if one of its rules takes it. A rule: what the
-- hit must have done, and
--   from, to   the source's own stacks at the last poll, where an applier renews at its own maximum
--              (default: any)
--   crit       it is a critical hit
--   again      it is on the enemy that this shot or swing of the attacker's and his last one hit first
--   blessing   a blessing of the weapon in the attacker's hand applies the source, renews it at this many
--              stacks and takes such a hit (BLESSING_HITS)
--   talent     a buff template that a talent of the attacker's gives
--   companion  or, without that talent, a buff template that one of the attacker's companions has
--   charges    special charges on the attacker's melee weapon, at least
--   shell      the attacker's shot is a special shell
--   special_rule   a special rule that a talent of the attacker's gives
--   while_buff and with it a buff he has at that moment, asked of the own player alone, as a client is told
--              nothing of a teammate's
--   elite      the enemy is an elite
--   buff       its report has the attack type of a buff's damage, as a DoT's tick has
--   except     a damage profile whose hits do not count (`types`), nor as shots for `again`
-- Game data from the appliers' code, which test_audit.lua pins. Not here, so that a client counts them from
-- their stacks alone: Bleed and Sanctification, whose windows are short; the toxins, which Hive Scum's spread
-- and the toxin grenade's cloud (at exactly 6 stacks, weapon_buff_templates.lua:1555-1593) renew without a hit,
-- while the needle pistol's hits (needlepistol_damage_profile_templates.lua:238-249) do so only at their cap of
-- 30, where the time is then at most the window of 2.6 s too short; and the Brittleness of Hive Scum's two
-- talents that no talent tree places. Appliers without a rule are named at their source: a client does not see
-- them renew it.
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
	-- (weapon_buff_templates.lua:3316-3338), and two talents: a melee hit at exactly 12
	-- (dauntless_buff_templates.lua:3436-3462) and an explosion from 8 (ogryn_buff_templates.lua:2412-2446).
	-- The Ogryn's shots in his ranged stance are those of attack type ranged and the gauntlet's and thumper's
	-- explosions, whose profiles count as ranged (CheckProcFunctions.on_ranged_hit, check_proc_functions.lua:
	-- 362-366). Without a rule: the Zealot's hits while he cannot die (zealot_buff_templates.lua:5018-5059), the
	-- Dauntless's push, once in its cooldown (dauntless_buff_templates.lua:5183-5220), live events and Mortis.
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
		-- The lasguns', the Laspistol's, the Ogryn heavy stubber's and the Phosphor Blast Pistol's blessing:
		-- a critical shot with damage, at 3 to 15 stacks by its tier.
		ranged = { { DAMAGE, from = 3, crit = true, blessing = true }, STANCE_SHOT },
		melee = { { DAMAGE, from = 12, to = 12, talent = "dauntless_passive_burn_on_melee_hit" } },
		explosion = { { DAMAGE, from = 8, talent = "ogryn_explosions_burn", except = "powermaul_explosion" } },
	} },
	-- Warpfire, by Purgatus (flamer_gas_templates.lua:97-126) and by blessings (base_weapon_trait_buff_
	-- templates.lua:2242-2340).
	{ "warp_fire", { default_warpfire_assault = FLAME, default_warpfire_assault_burst = FLAME }, own = WARP_CRIT,
		types = { melee = { WARP_CRIT }, ranged = { WARP_CRIT } } },
	-- Chordclaw Bleed: the stab's own buff, with its damage (cryptic_damage_profile_templates.lua:340-344;
	-- attack.lua:732-767).
	{ "bleed_long", { chordclaw_stab_bleed = { DAMAGE } } },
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
	{ "increase_damage_received_while_staggered", {}, own = STAGGERED,
		types = { melee = { STAGGERED }, push = { STAGGERED } } },
	{ "increase_impact_received_while_staggered", {}, own = STAGGERED,
		types = { melee = { STAGGERED }, push = { STAGGERED } } },
	-- Brittleness by blessings, and by six talents: the Skitarius's arc grenade at each enemy its arcs reach
	-- (arc_grenade_chain_lightning_source.lua:66-84, 123) and his electrocutions (REND_SHOCK), the Dauntless's drone
	-- at an elite with each pulse (proximity_dauntless_area_buff_drone.lua:327-392), the Arbitrator's dog where it
	-- pounces first (adamant_buff_templates.lua:2735-2759), the Veteran's repeated shots and swings (REND_AGAIN), and
	-- the Ogryn's push, on every enemy pushed (ogryn_buff_templates.lua:3377-3398; push_attack.lua:93-108, which alone
	-- makes hits of this attack type but for a Psyker's shield). A bleed's ticks are hits of the weapon that made it
	-- (weapon_buff_templates.lua:262-276), which the chainaxe's blessing takes like its others; the other
	-- weapons that bleed ask for more than a hit.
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

-- The blessed weapons' own hits of another attack type than melee, push and ranged: explosions, the power
-- maul p3's shout and arcs, and the power maul shield's special, whose report has no attack type
-- (action_weapon_shout.lua). Every other explosion, a grenade's or an ability's, is no hit of the weapon in
-- hand.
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

-- The melee, push and ranged hits of a player that are none of the weapon in hand, so no blessing takes them:
-- of the body and of abilities, which name no weapon (player_character_state_lunging.lua:810-817,
-- player_character_state_sliding.lua:312, action_dauntless_whip.lua:212, ogryn_buff_templates.lua:3064,
-- psyker_buff_templates.lua:2521, zealot_buff_templates.lua:574-623), of the servo skull, which name its owner,
-- and of what was thrown, which lands when the weapon is back in hand.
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

-- What Renewals.init was given.
local DAMAGE_PROFILES, BLESSING_DATA, HAS_EXTENSION, LOG

-- Whether the attacker `unit` can have the buff `name`. A client knows its own player's buffs; of a teammate's
-- it is told nothing, and their extension raises for current_stacks and lacks the other method asked for here
-- (player_husk_buff_extension.lua), so he counts as having it.
local function may_have_buff(unit, name)
	local buffs = HAS_EXTENSION(unit, "buff_system")

	return not (buffs and buffs.has_buff_using_buff_template) or buffs:current_stacks(name) > 0
end

-- Whether an enemy or a companion, `unit`, has the buff `name`: every client is told of theirs
-- (minion_buff_extension.lua:403-441). One that is gone has no extension.
local function has_buff(unit, name)
	local buffs = HAS_EXTENSION(unit, "buff_system")

	return buffs ~= nil and buffs:current_stacks(name) > 0
end

-- What a blessing asks of the hit `entry` beyond its rule, as its buff template's check_proc_func does;
-- `unit_data` and `slot_name`: the attacker's unit data and the weapon's slot.
local function ranged_hit(entry)
	return entry.attack_type == "ranged" or entry.damage_profile.count_as_ranged_attack == true
end

local function ranged_or_explosion_hit(entry)
	return entry.attack_type == "explosion" or ranged_hit(entry)
end

local function explosion_hit(entry)
	return entry.attack_type == "explosion"
end

local function weakspot_hit(entry)
	return entry.hit_weakspot == true
end

-- The combat sword p4's, while its blade is blessed: a buff of 40 s that its special gives
-- (weapon_traits_bespoke_combatsword_p4_buff_templates.lua:185-228). A client does not see a teammate's, but each of
-- the blessed hits also adds Sanctification (:253-277), so an enemy without it was hit by none. While that lasts, his
-- hits with the blade no longer blessed count too, which makes the time too long as a talent's do.
local function blessed_swing(entry)
	return entry.attack_type == "melee" and entry.hit_weakspot == true and
		may_have_buff(entry.attacking_unit, "melee_power_bonus_on_bless") and has_buff(entry.attacked_unit, "holy")
end

local function special_hit(entry)
	return entry.damage_profile.weapon_special == true
end

local function melee_hit(entry)
	return entry.attack_type == "melee"
end

-- The crowbar's hit with its special on, but not its push follow-up, whose damage is blunt
-- (weapon_traits_bespoke_crowbar_p1_buff_templates.lua:110-122; crowbar_p1_m1.lua:1753-1832): with the special on
-- no other hit has this profile.
local function active_melee_hit(entry, unit_data, slot_name)
	return entry.attack_type == "melee" and entry.damage_profile.name ~= "light_crowbar_tank" and
		unit_data:read_component(slot_name).special_active == true
end

-- A force sword's, or the 2h one's slash.
local function sword_hit(entry)
	return (entry.attack_type == "melee" or entry.damage_profile.warp_slice == true) and (entry.damage or 0) > 0
end

-- By a blessing's buff template; one that is not here takes every hit of its weapon that its rule takes. The
-- charged lasgun's asks for a charge, which its every shot has and its stab has not: below the lowest threshold
-- a shot applies that threshold's stacks (base_weapon_trait_buff_templates.lua:596-650; action_shoot.lua:430-434).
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
	-- The staffs' asks for no damage.
	weapon_trait_bespoke_forcestaff_p1_warp_burninating_on_crits = ranged_or_explosion_hit,
	weapon_trait_bespoke_forcestaff_p4_warp_burninating_on_crits = ranged_or_explosion_hit,
	weapon_trait_bespoke_forcesword_p1_warp_burninating_on_crit = sword_hit,
	weapon_trait_bespoke_forcesword_2h_p1_warp_burninating_on_crit = sword_hit,
}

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

-- The status states of the boss bars' targets, by unit: a boss normally has no healthbar entry whose
-- state could take the hit. HealthbarsCore.lua enters a state at each of its polls; reset empties the
-- table.
local BOSS_STATES = {}

Renewals.BOSS_STATES = BOSS_STATES

-- The rules as compile resolves them: by damage profile (the table a client's report holds,
-- attack_report_manager.lua:154-155) and by attack type, each a list of rules { n =, again = the one with `again` or
-- nil }. NO_PROC: the profiles whose hits fire no on_hit proc (skip_on_hit_proc, attack.lua:600), which the talents
-- and the blessings behind `types` are; the Ogryn's talent at a push and the Skitarius's at an arc rest on no such
-- proc, but each profile of a push or an arc fires one. OTHER: the profiles of OTHER_HITS. BUFF_HITS: the profiles of
-- the rules with `buff`, which note asks first as a shortcut for the most common report, a DoT's tick: the game gives
-- no other profile of the rules a buff's attack type. BY_PROFILE is false until the first report a client looks up,
-- so a host builds none of them.
local BY_PROFILE, BY_TYPE, NO_PROC, OTHER, BUFF_HITS = false, nil, nil, nil, nil
-- Whether a question about an attacker raised in this load (attacker_fits).
local ATTACKERS_OFF = false

-- What the blessings on a weapon apply of SOURCES, by its item: { [slot] = { n = the stacks at which it
-- renews the source, takes = its BLESSING_HITS or false }, bleeds = true when one makes the enemy bleed },
-- NOTHING when none does. An item's traits never change: another weapon, or the same one changed, is another
-- item. Emptied with the game session.
local ITEMS, NOTHING = {}, {}
-- The game's WeaponTraitTemplates, MasterItems and BuffTemplates (false until the first item is read).
local TRAIT_TEMPLATES, MASTER_ITEMS, BUFF_TEMPLATES = false, nil, nil

-- The last shot or swing of each player (first_again): { enemy = the first it hit, began = when, again = whether
-- the one before it hit the same enemy first }. Emptied with the game session.
local SHOTS = {}
-- For how long after its first hit another one is still of the same swing or shot, in seconds. A swing's hits come
-- within its damage window, mostly of 0.1 to 0.2 s, and the next swing's begins 0.25 s after it at the earliest,
-- mostly 0.35 s or more (damage_window_start, damage_window_end and chain_time in the weapon templates). A shot's
-- come in one frame, but can reach a client in two; the fastest gun shoots every 0.059 s
-- (weapon_handling_templates.lua:654-656).
local SWING, SHOT = 0.25, 0.05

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

	if rule.again then
		list.again = list[n]
	end
end

local function report(message)
	if LOG then
		LOG(message)
	end
end

-- The game's damage profile `name`, or nil with one log line that says what is off without it.
local function profile_of(profiles, name, off)
	local profile = rawget(profiles, name)

	if not profile then
		report(string_format("Healthbars: the game has no damage profile %s; Time (s) %s", name, off))
	end

	return profile
end

-- Resolves the rules against the game's profiles. One the game no longer has, or a flag none of them has,
-- turns off the rules that name it, with one log line for each list or source that does.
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

-- deps:
--   damage_profiles()   returns the game's DamageProfileTemplates; called once, at the first report a
--                       client looks up
--   blessing_data()     returns the game's WeaponTraitTemplates, MasterItems and BuffTemplates; called once,
--                       at the first hit whose weapon a client looks at
--   has_extension(unit, system)   ScriptUnit.has_extension
--   log(message)        where a damage profile the game no longer has, and an error of its functions, is
--                       reported (optional)
function Renewals.init(deps)
	if type(deps) ~= "table" or type(deps.damage_profiles) ~= "function" or type(deps.blessing_data) ~= "function" or
			type(deps.has_extension) ~= "function" then
		error("Renewals.init: deps.damage_profiles, deps.blessing_data and deps.has_extension (functions) are " ..
			"required", 2)
	end

	DAMAGE_PROFILES, BLESSING_DATA = deps.damage_profiles, deps.blessing_data
	HAS_EXTENSION, LOG = deps.has_extension, deps.log
end

-- The `k`th of a blessing's list, or its one value.
local function nth(value, k)
	if type(value) == "table" then
		return value[k]
	end

	return value
end

-- Reads into ITEMS what the blessings on `item` apply, as the game does when it makes their buffs
-- (weapon_tweak_templates.lua:167-211; buff.lua:194-241): each trait's master item names its template, whose
-- buffs hold what they change of the buff template by tier, the highest up to the trait's. A teammate's item
-- is made from the profile the server syncs, traits and tiers included (profile_utils.lua:366-434). An item
-- without traits is no fault (weapon.lua:73): the game's own bots' have none (ingame_bot_profiles.lua:31-32).
-- What is missing applies nothing. One blessing, the combat sword p4's, names its sources and their maxima by lists,
-- of which a tier can change an entry alone (weapon_traits_bespoke_combatsword_p4_buff_templates.lua:229-255).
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

-- Whether a blessing of the weapon in the attacker's hand renews the source in `slot`, at `n` stacks, with the
-- hit `entry`. Every client knows a player's wielded slot (player_husk_data_component_config.lua:86-91) and
-- the item in it (item_from_slot, player_husk_visual_loadout_extension.lua:310-315 and
-- player_unit_visual_loadout_extension.lua:921-926), a bot's too. An enemy has no components.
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

-- Whether one of `unit`'s companions has the buff `name`: every client knows a player's companions, also
-- after a hot join (minion_companion_servo_skull_unit_template.lua:215-220).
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

-- Whether `unit`, a hit's attacker (a companion's hits name its owner, attack.lua:391-396), has what
-- `rule` asks of it: its talent (buff_template_tier and has_special_rule answer for a teammate too,
-- player_husk_talent_extension.lua:74-76, 99-103) or its companion's buff, its melee weapon's charges or its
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

	-- Whether the shell in the running shot is a special one: it stays set until the next action
	-- (action_handler.lua:319-327), while the slot's own flag ends with the shot.
	return action ~= nil and action.special_active_at_start == true
end

local function is_elite(unit)
	local extension = HAS_EXTENSION(unit, "unit_data_system")
	local breed = extension and extension:breed()
	local tags = breed and breed.tags

	return tags and tags.elite == true
end

local function asked(rule, entry, n)
	if rule.blessing then
		return blessed(entry, rule.slot, n)
	end

	return attacker_has(rule, entry.attacking_unit) and (not rule.elite or is_elite(entry.attacked_unit))
end

-- Whether the attacker, and the enemy hit, are what `rule` asks. These questions call the game's functions:
-- a component raises for a field that a patch took away (player_husk_data_extension.lua:248-251), and nobody
-- between the HUD's update and the game catches it (ui_hud.lua:392). So the first error, with one log line,
-- ends them for this load: the rules with an attacker are off, the others go on.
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

-- Whether the melee or ranged hit `entry` is on the first enemy of its attacker's shot or swing, and the one before
-- had the same enemy first, as the Veteran's talent keeps it (its current_unit and new_shot). A hit that kills does
-- not count for the talent, nor, but after a miss, does one that no shot or swing makes: what the rule leaves out
-- and OTHER_HITS.
local function first_again(rule, entry, attack_type, t)
	local attacker, enemy, profile = entry.attacking_unit, entry.attacked_unit, entry.damage_profile

	if entry.attack_result == "died" or profile == rule.except or OTHER[profile] then
		return false
	end

	local shot = SHOTS[attacker]

	if not shot then
		-- Players alone have talents. The others are enemies, whose hits on players have reports too, or nobody.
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

-- The hit `entry` against each rule of the list `rules`: the stacks first, the attacker last; `again`: what
-- first_again says of it. A source that this hit, or another of the frame, has renewed already asks no more.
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

-- One attack report `entry` (AttackReportManager's ring) on the enemy of status state `st`, dated
-- gameplay time `t`: writes st.hits[slot] for every source it renews. The stacks are those of the last
-- poll (st.seen_n, the timer model), so a hit on an enemy without the source can count too. That does no
-- harm, nor does a report that arrives before the stack it applied: a hit older than the buff's own
-- start counts for nothing (the timer model). `st` is false or nil for an enemy without a state: its report then
-- says only which enemy a shot or swing hit first.
function Renewals.note(st, entry, t)
	local attack_type, profile = entry.attack_type, entry.damage_profile
	local by_profile = BY_PROFILE or compile()

	-- Most reports: the DoTs' own ticks, which renew nothing but by the rules with `buff`.
	if attack_type == "buff" and not BUFF_HITS[profile] then
		return
	end

	-- A report without an attack type has none of these.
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

-- Lets every unit and item of the game session go (HealthbarsRecords.lua's bind and wipe).
function Renewals.reset()
	table_clear(BOSS_STATES)
	table_clear(ITEMS)
	table_clear(SHOTS)
end

return Renewals
