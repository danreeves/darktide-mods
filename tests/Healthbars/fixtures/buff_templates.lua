-- The buff templates the status indicators read, with the fields that decide how a minion's buff
-- extension holds them: class, stacking (max_stacks, max_stacks_cap), duration, interval, constant
-- and conditional keywords, refresh_duration_on_stack, and the timing fields of buff.lua and
-- interval_buff.lua (interval_stack_removal, start_interval_on_apply, start_with_frame_offset, and a
-- stand-in for conditional_infinite_duration_func); and the stat tables the status engine
-- reads its values from (stat_buffs, conditional_stat_buffs, conditional_switch_stat_buffs), with
-- the stat names as keys, as BuffSettings.stat_buffs names them. Each entry names the game file and
-- line it was copied from (game 1.14.1; these files are unchanged in 1.14.2). A value the game takes
-- from talent settings or Mortis (hordes) data is resolved here, and `from` names where.
--
-- Stack caps are as the template files write them. Since 1.14 BuffTemplates gives a template with
-- max_stacks and no max_stacks_cap a cap of max_stacks when it loads
-- (scripts/settings/buff/buff_templates.lua:15-17), but an externally controlled add passes the cap
-- (scripts/extension_systems/buff/minion_buff_extension.lua:285-311): Focus Target, the Smite targets
-- and the Icon of Purity's banner are added that way. Leaving the implicit cap out lets the tests push
-- stacks past max_stacks as those can; the game's stats, and the status engine, count at most
-- max_stacks of them (scripts/extension_systems/buff/buffs/buff.lua:455-462).
--
-- `decoy` marks a template that must not count for some indicator although it looks like it could
-- (a shared keyword, a similar name), with the reason. `synthetic` marks a stand-in for a buff class
-- or keyword source that no tracked template has today; it is not a game template.
--
-- Not here, on purpose: `damage_vs_staggered` and `impact_modifier`, stat names that the oracle's
-- indicators also listed as templates; no buff template has them.
--
-- support/fake_buff_extension.lua builds its buffs from these entries; each entry's `name` is the
-- template name.
--
-- The timing fields are the game's for every template that is not `synthetic` (test_status.lua's
-- UT-30 test compares them with the game's own templates, tools/status_values.lua): the refresh
-- flags (refresh_duration_on_stack, refresh_start_time_on_stack,
-- refresh_duration_on_stacks_increased, refresh_duration_on_remove_stack), duration_per_stack,
-- interval, interval_stack_removal, start_interval_on_apply and start_with_frame_offset, as set or
-- left out, and whether conditional_infinite_duration_func is there. INFINITE stands for the two
-- functions: like the game's, it holds while the buff's extension has the keyword
-- (weapon_buff_templates.lua:78-80, 3137-3139), which no game file grants at 1.14.3.

local W = "scripts/settings/buff/weapon_buff_templates.lua"
local ARCH = "scripts/settings/buff/archetype_buff_templates/"
local HORDES = "scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/"

local function INFINITE(keyword)
	return function(template, template_data, template_context, t, dt)
		local buff_extension = template_context.buff_extension

		return buff_extension and buff_extension:has_keyword(keyword) or false
	end
end

local templates = {
	-- DoTs ----------------------------------------------------------------------------------------
	bleed = { class_name = "interval_buff", duration = 1.5, interval = 0.5, interval_stack_removal = true,
		max_stacks = 16, max_stacks_cap = 16, refresh_duration_on_stack = true, keywords = { "bleeding" },
		source = W .. ":253" },
	bleed_long = { class_name = "interval_buff", duration = 9.5, interval = 0.375, interval_stack_removal = true,
		max_stacks = 18, max_stacks_cap = 18, refresh_duration_on_stack = true, keywords = { "bleeding" },
		source = W .. ":293" },
	flamer_assault = { class_name = "interval_buff", duration = 4, interval = 0.5, interval_stack_removal = true,
		max_stacks = 31, max_stacks_cap = 31, refresh_duration_on_stack = true, keywords = { "burning" },
		conditional_infinite_duration_func = INFINITE("infinite_flamer_assault_debuff"), source = W .. ":65" },
	phosphor_burn = { class_name = "interval_buff", duration = 20, interval = 0.55, interval_stack_removal = true,
		max_stacks = 1, max_stacks_cap = 1, refresh_duration_on_stack = true, keywords = { "burning" },
		stat_buffs = { hit_mass_multiplier_vs_melee = 0.55, hit_mass_multiplier_vs_ranged = 0.55 }, source = W .. ":2482",
		decoy = "burning keyword: Phosphor Burn, never Burn" },
	warp_fire = { class_name = "interval_buff", duration = 8, interval = 0.75, interval_stack_removal = true,
		max_stacks = 31, max_stacks_cap = 31, refresh_duration_on_stack = true,
		keywords = { "burning", "warpfire_burning" }, source = W .. ":119",
		decoy = "burning keyword: Warpfire, never Burn" },
	neurotoxin_interval_buff = { class_name = "interval_buff", duration = 4, interval = 0.5,
		interval_stack_removal = true, max_stacks = 30, max_stacks_cap = 30, refresh_duration_on_stack = true,
		keywords = { "toxin" }, source = W .. ":1467" },
	neurotoxin_interval_buff2 = { class_name = "interval_buff", duration = 0.35, interval = 0.35,
		interval_stack_removal = true, max_stacks = 30, max_stacks_cap = 30, refresh_duration_on_stack = true,
		keywords = { "toxin" }, source = W .. ":1493" },
	neurotoxin_interval_buff3 = { class_name = "interval_buff", duration = 2.6, interval = 0.35,
		interval_stack_removal = true, max_stacks = 30, max_stacks_cap = 30, refresh_duration_on_stack = true,
		keywords = { "toxin" }, source = W .. ":1524" },
	-- No keyword: only the template list finds it.
	exploding_toxin_interval_buff = { class_name = "interval_buff", duration = 4, interval = 0.5,
		interval_stack_removal = true, max_stacks = 31, max_stacks_cap = 31, refresh_duration_on_stack = true,
		source = W .. ":1615" },
	-- Sanctification (HOLY_MAX_DURATION / HOLY_MAX_STACKS = 20 / 20, lines 3120-3121). Its duration
	-- turns infinite while the unit has the infinite_holy_debuff keyword (line 3137).
	holy = { class_name = "interval_buff", duration = 1, interval = 1, interval_stack_removal = true, max_stacks = 20,
		max_stacks_cap = 20, refresh_duration_on_stack = true, keywords = { "burning" },
		conditional_infinite_duration_func = INFINITE("infinite_holy_debuff"), source = W .. ":3125",
		decoy = "burning keyword: Sanctification, never Burn" },

	-- Brittleness (rending) -------------------------------------------------------------------------
	rending_debuff = { class_name = "buff", duration = 5, max_stacks = 16, max_stacks_cap = 16,
		refresh_duration_on_stack = true, stat_buffs = { rending_multiplier = 0.025 }, source = W .. ":384" },
	rending_debuff_medium = { class_name = "buff", duration = 5, max_stacks = 2, max_stacks_cap = 2,
		refresh_duration_on_stack = true, stat_buffs = { rending_multiplier = 0.1 }, source = W .. ":395" },
	-- No max_stacks_cap in the file (see the header): the fake counts its stacks past max_stacks.
	rending_burn_debuff = { class_name = "buff", duration = 5, max_stacks = 20, refresh_duration_on_stack = true,
		stat_buffs = { rending_multiplier = 0.01 }, source = W .. ":406" },
	phosphor_rending_debuff = { class_name = "buff", duration = 20, max_stacks = 1, refresh_duration_on_stack = true,
		stat_buffs = { rending_multiplier = 0.15 }, source = W .. ":2472" },
	shotgun_special_rending_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		refresh_duration_on_stack = true, stat_buffs = { rending_multiplier = 0.25 }, source = W .. ":976" },
	saw_rending_debuff = { class_name = "buff", duration = 5, max_stacks = 15, max_stacks_cap = 15,
		refresh_duration_on_stack = true, keywords = { "toxin" }, stat_buffs = { rending_multiplier = 0.025 },
		source = W .. ":416", decoy = "toxin keyword: Brittleness, never Toxin" },
	-- No duration.
	hordes_buff_grenade_explosion_applies_rending_debuff_effect = { class_name = "buff", max_stacks = 6,
		max_stacks_cap = 6, stat_buffs = { rending_multiplier = 0.75 },
		source = HORDES .. "hordes_legendary_grenade_buff_templates.lua:342",
		from = "rending_multiplier: scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_buffs_data.lua:272-285" },
	-- Hive Scum's Crack Shot and Structural Damage (no talent tree of 1.14.2 places them).
	broker_passive_ranged_apply_brittleness_stack = { class_name = "buff", duration = 5, max_stacks = 2,
		refresh_duration_on_stack = true, stat_buffs = { rending_multiplier = 0.1 },
		source = ARCH .. "broker_buff_templates.lua:3111" },
	broker_passive_melee_apply_brittleness_stack = { class_name = "buff", duration = 5, max_stacks = 2,
		refresh_duration_on_stack = true, stat_buffs = { rending_multiplier = 0.1 },
		source = ARCH .. "broker_buff_templates.lua:3142" },

	-- Increased damage taken ------------------------------------------------------------------------
	ogryn_recieve_damage_taken_increase_debuff = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, stat_buffs = { damage_taken_modifier = 0.15 },
		source = ARCH .. "ogryn_buff_templates.lua:781" },
	increase_damage_taken = { class_name = "buff", duration = 5, max_stacks = 8, refresh_duration_on_stack = true,
		stat_buffs = { damage_taken_modifier = 0.1 }, source = W .. ":333" },
	broker_passive_toxin_infected_enemies_take_increased_damage_debuff = { class_name = "buff", duration = 5,
		max_stacks = 1, refresh_duration_on_stack = true, stat_buffs = { damage_taken_modifier = 0.1 },
		source = ARCH .. "broker_buff_templates.lua:3237" },
	hordes_buff_broker_flash_grenade_increase_damage_taken_effect = { class_name = "buff", duration = 30,
		max_stacks = 6, max_stacks_cap = 6, refresh_duration_on_stack = true, stat_buffs = { damage_taken_modifier = 2 },
		source = HORDES .. "hordes_legendary_broker_buff_templates.lua:353",
		from = "damage_taken_modifier and duration: " ..
			"scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_broker_buffs_data.lua:86-102" },
	cryptic_servo_skull_debuff = { class_name = "buff", duration = 5, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, stat_buffs = { damage_taken_modifier = 0.15 },
		source = ARCH .. "cryptic_buff_templates.lua:1194",
		from = "damage_taken_modifier and duration: scripts/settings/talent/talent_settings_cryptic.lua:50-59" },
	-- The Mortis Zealot's stun grenade boon ("Weak to greatness"): until the enemy's next hit that is
	-- not buff damage (its proc ends it on the server, lines 235-246).
	hordes_buff_increase_next_hit_damage = { class_name = "server_only_proc_buff", max_stacks = 1, max_stacks_cap = 1,
		stat_buffs = { damage_taken_modifier = 2.5 }, source = HORDES .. "hordes_legendary_zealot_buff_templates.lua:220",
		from = "damage_taken_modifier: " ..
			"scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_zealot_buffs_data.lua:22-34" },
	ogryn_taunt_increased_damage_taken_buff = { class_name = "buff", duration = 15, max_stacks = 1,
		refresh_duration_on_stack = true, stat_buffs = { damage_taken_multiplier = 1.2 },
		source = ARCH .. "ogryn_buff_templates.lua:465" },
	-- No duration.
	adamant_drone_enemy_debuff = { class_name = "buff", max_stacks = 1, stat_buffs = { damage_taken_multiplier = 1.15 },
		source = ARCH .. "adamant_buff_templates.lua:462",
		from = "damage_taken_multiplier: scripts/settings/talent/talent_settings_adamant.lua:68-71" },
	-- Its `damage` is the enemy's own damage, which no indicator shows.
	psyker_discharge_damage_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		stat_buffs = { damage = -0.1, damage_taken_multiplier = 1.1 }, source = ARCH .. "psyker_buff_templates.lua:442",
		from = "stat_buffs and duration: scripts/settings/talent/talent_settings_psyker.lua:128-132" },
	zealot_bled_enemies_take_more_damage_effect = { class_name = "buff", duration = 5, max_stacks = 1,
		max_stacks_cap = 1, refresh_duration_on_stack = true, stat_buffs = { damage_taken_multiplier = 1.15 },
		source = ARCH .. "zealot_buff_templates.lua:2213",
		from = "damage_taken_multiplier, duration and stacks: scripts/settings/talent/talent_settings_zealot.lua:70-74" },
	cryptic_overload_keystone_increase_damage_taken_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		max_stacks_cap = 1, refresh_duration_on_stack = true, keywords = { "electrocuted" },
		stat_buffs = { damage_taken_multiplier = 1.15 }, source = ARCH .. "cryptic_buff_templates.lua:1803",
		from = "damage_taken_multiplier and duration: scripts/settings/talent/talent_settings_cryptic.lua:266-267",
		decoy = "electrocuted keyword: also names the Electrocuted indicator's buff" },
	-- No duration. The template's multiplier is the expression 1 + damage.
	veteran_improved_tag_debuff = { class_name = "buff", max_stacks = 6, stat_buffs = { damage_taken_multiplier = 1 + 0.05 },
		source = ARCH .. "veteran_buff_templates.lua:3460",
		from = "damage_taken_multiplier and max_stacks: scripts/settings/talent/talent_settings_veteran.lua:40-45" },
	-- Enfeeble: three clones of the chain lightning interval buff (lines 1117-1142) with a damage
	-- taken multiplier (lines 1144-1146, 1151-1153); only the last has a duration (line 1157).
	psyker_protectorate_spread_chain_lightning_interval_improved = { class_name = "interval_buff", max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, start_interval_on_apply = true,
		start_with_frame_offset = true, keywords = { "electrocuted_chain_lightning" },
		stat_buffs = { damage_taken_multiplier = 1.1 }, source = W .. ":1143" },
	psyker_protectorate_spread_charged_chain_lightning_interval_improved = { class_name = "interval_buff",
		max_stacks = 1, max_stacks_cap = 1, interval = { 0.1, 0.3 }, start_interval_on_apply = true,
		start_with_frame_offset = true, keywords = { "electrocuted_chain_lightning" },
		stat_buffs = { damage_taken_multiplier = 1.1 }, source = W .. ":1150" },
	psyker_heavy_swings_shock_improved = { class_name = "interval_buff", duration = 2, max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, start_interval_on_apply = true,
		start_with_frame_offset = true, keywords = { "electrocuted_chain_lightning" },
		stat_buffs = { damage_taken_multiplier = 1.1 }, source = W .. ":1160" },
	-- The Arbitrator's Remote Detonation: a clone of Enfeeble's temporary template (lines 1156-1157),
	-- so duration 2 and no refresh on stack.
	adamant_whistle_electrocution = { class_name = "interval_buff", duration = 2, max_stacks = 1, max_stacks_cap = 1,
		interval = { 0.1, 0.3 }, start_interval_on_apply = true,
		start_with_frame_offset = true, keywords = { "electrocuted_chain_lightning" },
		stat_buffs = { damage_taken_multiplier = 1.1 }, source = W .. ":1162" },
	-- The Icon of Purity against monsters and captains with Fear The God-Emperor. The game's switch
	-- function (lines 239-254) picks the second table while the banner (template_context.source_unit)
	-- and the enemy are alive and their root nodes within 10 m; this stand-in picks it while
	-- source_unit is "banner_near". The game adds it externally controlled (proximity_buff.lua:148).
	dauntless_ability_banner_vs_monsters_damage_taken_multiplier = { class_name = "conditional_switch_stat_buff",
		max_stacks = 1, max_stacks_cap = 1,
		conditional_switch_stat_buffs = { { damage_taken_multiplier = 1.15 }, { damage_taken_multiplier = 1.3 } },
		conditional_switch_stat_buffs_func = function(template_data, template_context)
			return template_context.source_unit == "banner_near" and 2 or 1
		end,
		source = ARCH .. "dauntless_buff_templates.lua:223",
		from = "conditional_switch_stat_buffs: scripts/settings/talent/talent_settings_dauntless.lua:203-207" },

	-- Melee damage taken ----------------------------------------------------------------------------
	ogryn_staggering_damage_taken_increase = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, stat_buffs = { melee_damage_taken_modifier = 0.15 },
		source = ARCH .. "ogryn_buff_templates.lua:3180",
		from = "melee_damage_taken_modifier and duration: scripts/settings/talent/talent_settings_ogryn.lua:124-127" },
	adamant_staggering_enemies_take_more_damage = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, stat_buffs = { melee_damage_taken_modifier = 0.15 },
		source = ARCH .. "adamant_buff_templates.lua:3665",
		from = "melee_damage_taken_modifier and duration: scripts/settings/talent/talent_settings_adamant.lua:400-403" },

	-- Skullcrusher, Thunderstrike, Empyric Shock ----------------------------------------------------
	-- A conditional stat: it counts while the enemy is staggered (lines 362-366).
	increase_damage_received_while_staggered = { class_name = "buff", duration = 5, max_stacks = 8,
		refresh_duration_on_stack = true, conditional_stat_buffs = { damage_vs_staggered = 0.1 }, source = W .. ":353" },
	increase_impact_received_while_staggered = { class_name = "buff", duration = 5, max_stacks = 8,
		refresh_duration_on_stack = true, stat_buffs = { impact_modifier = 0.1 }, source = W .. ":343" },
	psyker_force_staff_quick_attack_debuff = { class_name = "buff", duration = 10, max_stacks = 5,
		refresh_duration_on_stack = true, stat_buffs = { warp_damage_taken_multiplier = 1.06 },
		source = ARCH .. "psyker_buff_templates.lua:3566" },

	-- Keyword sources (Electrocuted, Weapon Malfunction) and other decoys ----------------------------
	-- The generator's body is at lines 1166-1199.
	shock_effect = { class_name = "buff", duration = 2, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, keywords = { "electrocuted" }, source = W .. ":1201" },
	psyker_protectorate_spread_chain_lightning_interval = { class_name = "interval_buff", max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, start_interval_on_apply = true,
		start_with_frame_offset = true, keywords = { "electrocuted_chain_lightning" }, source = W .. ":1117",
		decoy = "electrocuted keyword without Enfeeble's damage taken (not the _improved clone)" },
	-- Not stacking: every application is its own instance.
	minion_weapon_malfunction = { class_name = "buff", keywords = { "weapon_malfunction" }, source = W .. ":2523" },
	-- Not stacking, tracked by no indicator.
	taunted = { class_name = "buff", duration = 15, keywords = { "taunted" }, source = W .. ":1203",
		decoy = "a buff no indicator tracks" },

	-- Stand-ins ------------------------------------------------------------------------------------
	-- A proc buff overrides duration_progress (scripts/extension_systems/buff/buffs/proc_buff.lua:
	-- 107-118), so its raw _duration_progress is not what the method returns.
	fixture_proc_buff = { class_name = "proc_buff", duration = 5, max_stacks = 3, max_stacks_cap = 3,
		refresh_duration_on_stack = true, synthetic = true },
	-- A second Skullcrusher source worth 20 % a stack, for the strongest rule's tie-break.
	fixture_staggered_20 = { class_name = "buff", duration = 5, max_stacks = 8, refresh_duration_on_stack = true,
		conditional_stat_buffs = { damage_vs_staggered = 0.2 }, synthetic = true },
	-- An electrocuted keyword that holds only while the buff's condition does (buffs/buff.lua:
	-- 869-902, conditional_keywords).
	fixture_conditional_electrocuted = { class_name = "buff", duration = 5, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, conditional_keywords = { "electrocuted_arc" }, synthetic = true },
}

local names = {}

for name, template in pairs(templates) do
	template.name = name
	names[#names + 1] = name
end

table.sort(names)

return {
	templates = templates,
	-- Every name, sorted, for seeded runs that pick templates by index.
	names = names,
}
