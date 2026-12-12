-- The buff templates the status indicators read, with the fields that decide how a minion's buff
-- extension holds them: class, stacking (max_stacks, max_stacks_cap), duration, interval, constant
-- and conditional keywords, and refresh_duration_on_stack. Each entry names the game file and line
-- it was copied from (game 1.14.1; these files are unchanged in 1.14.2). A value the game takes from
-- talent or Havoc settings is resolved here, and `from` names where.
--
-- `decoy` marks a template that must not count for some indicator although it looks like it could
-- (a shared keyword, a similar name), with the reason. `synthetic` marks a stand-in for a buff class
-- or keyword source that no tracked template has today; it is not a game template.
--
-- Not here, on purpose: `damage_vs_staggered` and `impact_modifier`, which are stat names that the
-- indicators also list but no buff template has.
--
-- support/fake_buff_extension.lua builds its buffs from these entries; each entry's `name` is the
-- template name.

local W = "scripts/settings/buff/weapon_buff_templates.lua"
local ARCH = "scripts/settings/buff/archetype_buff_templates/"
local HORDES = "scripts/settings/buff/hordes_buffs/hordes_legendary_buff_templates/"

local templates = {
	-- DoTs ----------------------------------------------------------------------------------------
	bleed = { class_name = "interval_buff", duration = 1.5, interval = 0.5, max_stacks = 16, max_stacks_cap = 16,
		refresh_duration_on_stack = true, keywords = { "bleeding" }, source = W .. ":253" },
	bleed_long = { class_name = "interval_buff", duration = 9.5, interval = 0.375, max_stacks = 18,
		max_stacks_cap = 18, refresh_duration_on_stack = true, keywords = { "bleeding" }, source = W .. ":293" },
	flamer_assault = { class_name = "interval_buff", duration = 4, interval = 0.5, max_stacks = 31,
		max_stacks_cap = 31, refresh_duration_on_stack = true, keywords = { "burning" }, source = W .. ":65" },
	phosphor_burn = { class_name = "interval_buff", duration = 20, interval = 0.55, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, keywords = { "burning" }, source = W .. ":2482",
		decoy = "burning keyword: Phosphor Burn, never Burn" },
	warp_fire = { class_name = "interval_buff", duration = 8, interval = 0.75, max_stacks = 31, max_stacks_cap = 31,
		refresh_duration_on_stack = true, keywords = { "burning", "warpfire_burning" }, source = W .. ":119",
		decoy = "burning keyword: Warpfire, never Burn" },
	neurotoxin_interval_buff = { class_name = "interval_buff", duration = 4, interval = 0.5, max_stacks = 30,
		max_stacks_cap = 30, refresh_duration_on_stack = true, keywords = { "toxin" }, source = W .. ":1467" },
	neurotoxin_interval_buff2 = { class_name = "interval_buff", duration = 0.35, interval = 0.35, max_stacks = 30,
		max_stacks_cap = 30, refresh_duration_on_stack = true, keywords = { "toxin" }, source = W .. ":1493" },
	neurotoxin_interval_buff3 = { class_name = "interval_buff", duration = 2.6, interval = 0.35, max_stacks = 30,
		max_stacks_cap = 30, refresh_duration_on_stack = true, keywords = { "toxin" }, source = W .. ":1524" },
	-- No keyword: only the template list finds it.
	exploding_toxin_interval_buff = { class_name = "interval_buff", duration = 4, interval = 0.5, max_stacks = 31,
		max_stacks_cap = 31, refresh_duration_on_stack = true, source = W .. ":1615" },
	-- Sanctification (HOLY_MAX_DURATION / HOLY_MAX_STACKS = 20 / 20, lines 3120-3121). Its duration
	-- turns infinite while the unit has the infinite_holy_debuff keyword (line 3137).
	holy = { class_name = "interval_buff", duration = 1, interval = 1, max_stacks = 20, max_stacks_cap = 20,
		refresh_duration_on_stack = true, keywords = { "burning" }, source = W .. ":3125",
		decoy = "burning keyword: Sanctification, never Burn" },

	-- Brittleness (rending) -------------------------------------------------------------------------
	rending_debuff = { class_name = "buff", duration = 5, max_stacks = 16, max_stacks_cap = 16,
		refresh_duration_on_stack = true, source = W .. ":384" },
	rending_debuff_medium = { class_name = "buff", duration = 5, max_stacks = 2, max_stacks_cap = 2,
		refresh_duration_on_stack = true, source = W .. ":395" },
	-- No max_stacks_cap: stacks keep counting past max_stacks.
	rending_burn_debuff = { class_name = "buff", duration = 5, max_stacks = 20, refresh_duration_on_stack = true,
		source = W .. ":406" },
	phosphor_rending_debuff = { class_name = "buff", duration = 20, max_stacks = 1, refresh_duration_on_stack = true,
		source = W .. ":2472" },
	shotgun_special_rending_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		refresh_duration_on_stack = true, source = W .. ":976" },
	saw_rending_debuff = { class_name = "buff", duration = 5, max_stacks = 15, max_stacks_cap = 15,
		refresh_duration_on_stack = true, keywords = { "toxin" }, source = W .. ":416",
		decoy = "toxin keyword: Brittleness, never Toxin" },
	-- No duration.
	hordes_buff_grenade_explosion_applies_rending_debuff_effect = { class_name = "buff", max_stacks = 6,
		max_stacks_cap = 6, source = HORDES .. "hordes_legendary_grenade_buff_templates.lua:342" },

	-- Increased damage taken ------------------------------------------------------------------------
	ogryn_recieve_damage_taken_increase_debuff = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, source = ARCH .. "ogryn_buff_templates.lua:781" },
	increase_damage_taken = { class_name = "buff", duration = 5, max_stacks = 8, refresh_duration_on_stack = true,
		source = W .. ":333" },
	broker_passive_toxin_infected_enemies_take_increased_damage_debuff = { class_name = "buff", duration = 5,
		max_stacks = 1, refresh_duration_on_stack = true, source = ARCH .. "broker_buff_templates.lua:3237" },
	hordes_buff_broker_flash_grenade_increase_damage_taken_effect = { class_name = "buff", duration = 30,
		max_stacks = 6, max_stacks_cap = 6, refresh_duration_on_stack = true,
		source = HORDES .. "hordes_legendary_broker_buff_templates.lua:353",
		from = "duration: scripts/settings/buff/hordes_buffs/hordes_buffs_data/hordes_legendary_broker_buffs_data.lua:86-101" },
	cryptic_servo_skull_debuff = { class_name = "buff", duration = 5, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, source = ARCH .. "cryptic_buff_templates.lua:1194",
		from = "duration: scripts/settings/talent/talent_settings_cryptic.lua:50-56" },
	ogryn_taunt_increased_damage_taken_buff = { class_name = "buff", duration = 15, max_stacks = 1,
		refresh_duration_on_stack = true, source = ARCH .. "ogryn_buff_templates.lua:465" },
	-- No duration.
	adamant_drone_enemy_debuff = { class_name = "buff", max_stacks = 1, source = ARCH .. "adamant_buff_templates.lua:462" },
	psyker_discharge_damage_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		source = ARCH .. "psyker_buff_templates.lua:442",
		from = "duration: scripts/settings/talent/talent_settings_psyker.lua:128-132" },
	zealot_bled_enemies_take_more_damage_effect = { class_name = "buff", duration = 5, max_stacks = 1,
		max_stacks_cap = 1, refresh_duration_on_stack = true, source = ARCH .. "zealot_buff_templates.lua:2213",
		from = "duration and stacks: scripts/settings/talent/talent_settings_zealot.lua:70-74" },
	cryptic_overload_keystone_increase_damage_taken_debuff = { class_name = "buff", duration = 8, max_stacks = 1,
		max_stacks_cap = 1, refresh_duration_on_stack = true, keywords = { "electrocuted" },
		source = ARCH .. "cryptic_buff_templates.lua:1803",
		from = "duration: scripts/settings/talent/talent_settings_cryptic.lua:267",
		decoy = "electrocuted keyword: also names the Electrocuted indicator's buff" },
	-- No duration.
	veteran_improved_tag_debuff = { class_name = "buff", max_stacks = 6, source = ARCH .. "veteran_buff_templates.lua:3460",
		from = "max_stacks: scripts/settings/talent/talent_settings_veteran.lua:40-45" },
	-- Enfeeble: three clones of the chain lightning interval buff (lines 1117-1142) with a damage
	-- taken multiplier; only the last has a duration (line 1157).
	psyker_protectorate_spread_chain_lightning_interval_improved = { class_name = "interval_buff", max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, keywords = { "electrocuted_chain_lightning" }, source = W .. ":1143" },
	psyker_protectorate_spread_charged_chain_lightning_interval_improved = { class_name = "interval_buff",
		max_stacks = 1, max_stacks_cap = 1, interval = { 0.1, 0.3 }, keywords = { "electrocuted_chain_lightning" },
		source = W .. ":1150" },
	psyker_heavy_swings_shock_improved = { class_name = "interval_buff", duration = 2, max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, keywords = { "electrocuted_chain_lightning" }, source = W .. ":1160" },

	-- Melee damage taken ----------------------------------------------------------------------------
	ogryn_staggering_damage_taken_increase = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, source = ARCH .. "ogryn_buff_templates.lua:3180",
		from = "duration: scripts/settings/talent/talent_settings_ogryn.lua:124-127" },
	adamant_staggering_enemies_take_more_damage = { class_name = "buff", duration = 5, max_stacks = 1,
		refresh_duration_on_stack = true, source = ARCH .. "adamant_buff_templates.lua:3665",
		from = "duration: scripts/settings/talent/talent_settings_adamant.lua:400-403" },

	-- Skullcrusher, Thunderstrike, Empyric Shock ----------------------------------------------------
	increase_damage_received_while_staggered = { class_name = "buff", duration = 5, max_stacks = 8,
		refresh_duration_on_stack = true, source = W .. ":353" },
	increase_impact_received_while_staggered = { class_name = "buff", duration = 5, max_stacks = 8,
		refresh_duration_on_stack = true, source = W .. ":343" },
	psyker_force_staff_quick_attack_debuff = { class_name = "buff", duration = 10, max_stacks = 5,
		refresh_duration_on_stack = true, source = ARCH .. "psyker_buff_templates.lua:3566" },

	-- Keyword sources (Electrocuted, Weapon Malfunction) and other decoys ----------------------------
	-- The generator's body is at lines 1166-1199.
	shock_effect = { class_name = "buff", duration = 2, max_stacks = 1, max_stacks_cap = 1,
		refresh_duration_on_stack = true, keywords = { "electrocuted" }, source = W .. ":1201" },
	psyker_protectorate_spread_chain_lightning_interval = { class_name = "interval_buff", max_stacks = 1,
		max_stacks_cap = 1, interval = { 0.1, 0.3 }, keywords = { "electrocuted_chain_lightning" }, source = W .. ":1117",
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
