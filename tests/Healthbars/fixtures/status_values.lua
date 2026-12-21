-- What the status engine reads from BuffTemplates, as Status.source_values() returns it: every
-- source of the registry in registry order (HealthbarsStatus.lua). test_status.lua pins it twice:
-- against the buff template fixture (UT-09), and against the game's own templates through
-- tools/status_values.lua (UT-30, with the game source).
--
-- The numbers are written as 26.10.24's registry wrote them where it had a literal (per, value,
-- base, a cap or a duration), so the pin shows that reading them from the templates changes no
-- value: those must not change unless a value changes on purpose. The rest are the templates'
-- values (the caps of the DoTs and of the multipliers, and the durations no 26.10.24 indicator
-- showed).
--
-- per: a percent per stack (rending, strongest, sources) or the value per stack (product's add);
-- base: the base of a power (product's pow, compound); value: a multiplier (product's mul); tiers:
-- the values a switch picks from (product's switch); cap: the stacks counted at most; duration:
-- seconds, or false. The timer model's (increment 14): kind, what Time (s) counts for the source
-- ("window", "drain", or false: the entry has no Time (s), or the source no duration); interval
-- (seconds, or false); drain (the template loses a stack per interval once its window is over);
-- short (a drain whose window is 2 s or less); pause (the template can pause its window,
-- conditional_infinite_duration_func); silent (its silent point: the stack count from which a client
-- may not hear of a renewal, the registry's silent_at, else the template's stack cap). Increment 7
-- changed how some of them count, not their values: the three Enfeeble templates are each a mul
-- (26.10.24 counted x1.10 once while any was there). The sources increment 7 added carry their
-- templates' values.

return {
	-- DoTs: every one's duration shows in Time (s), as a drain (increment 14: Chordclaw Bleed's, Phosphor
	-- Burn's and Sanctification's, then Bleed's, Burn's, Warpfire's and Toxin's).
	{ id = "bleed", name = "bleed", rule = "stacks", cap = 16, duration = 1.5,
		kind = "drain", interval = 0.5, drain = true, short = true, pause = false, silent = 16, off = false },
	{ id = "chordclaw_bleed", name = "bleed_long", rule = "stacks", cap = 18, duration = 9.5,
		kind = "drain", interval = 0.375, drain = true, short = false, pause = false, silent = 18, off = false },
	{ id = "burn", name = "flamer_assault", rule = "stacks", cap = 31, duration = 4,
		kind = "drain", interval = 0.5, drain = true, short = false, pause = true, silent = 1, off = false },
	{ id = "phosphor_burn", name = "phosphor_burn", rule = "active", cap = 1, duration = 20,
		kind = "drain", interval = 0.55, drain = true, short = false, pause = false, silent = 1, off = false },
	{ id = "sanctification", name = "holy", rule = "stacks", cap = 20, duration = 1,
		kind = "drain", interval = 1, drain = true, short = true, pause = true, silent = 20, off = false },
	{ id = "warpfire", name = "warp_fire", rule = "stacks", cap = 31, duration = 8,
		kind = "drain", interval = 0.75, drain = true, short = false, pause = false, silent = 1, off = false },
	{ id = "toxin", name = "neurotoxin_interval_buff", rule = "stacks", cap = 30, duration = 4,
		kind = "drain", interval = 0.5, drain = true, short = false, pause = false, silent = 30, off = false },
	{ id = "toxin", name = "neurotoxin_interval_buff2", rule = "stacks", cap = 30, duration = 0.35,
		kind = "drain", interval = 0.35, drain = true, short = true, pause = false, silent = 30, off = false },
	{ id = "toxin", name = "neurotoxin_interval_buff3", rule = "stacks", cap = 30, duration = 2.6,
		kind = "drain", interval = 0.35, drain = true, short = false, pause = false, silent = 2, off = false },
	{ id = "toxin", name = "exploding_toxin_interval_buff", rule = "stacks", cap = 31, duration = 4,
		kind = "drain", interval = 0.5, drain = true, short = false, pause = false, silent = 31, off = false },

	-- Brittleness.
	{ id = "brittleness", name = "rending_debuff", rule = "rending", per = 2.5, cap = 16, duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 16, off = false },
	{ id = "brittleness", name = "rending_debuff_medium", rule = "rending", per = 10.0, cap = 2, duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "brittleness", name = "rending_burn_debuff", rule = "rending", per = 1.0, cap = 20, duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 20, off = false },
	{ id = "brittleness", name = "phosphor_rending_debuff", rule = "rending", per = 15.0, cap = 1, duration = 20,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "brittleness", name = "shotgun_special_rending_debuff", rule = "rending", per = 25.0, cap = 1, duration = 8,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "brittleness", name = "saw_rending_debuff", rule = "rending", per = 2.5, cap = 15, duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 15, off = false },
	{ id = "brittleness", name = "hordes_buff_grenade_explosion_applies_rending_debuff_effect", rule = "rending",
		per = 75.0, cap = 6, duration = false,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 6, off = false },
	-- Increment 7: the Hive Scum passives' stacks.
	{ id = "brittleness", name = "broker_passive_ranged_apply_brittleness_stack", rule = "rending", per = 10, cap = 2,
		duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 2, off = false },
	{ id = "brittleness", name = "broker_passive_melee_apply_brittleness_stack", rule = "rending", per = 10, cap = 2,
		duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 2, off = false },

	-- Increased damage taken.
	{ id = "damage_taken", name = "ogryn_recieve_damage_taken_increase_debuff", rule = "product", op = "add", per = 0.15,
		cap = 1, duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "increase_damage_taken", rule = "product", op = "add", per = 0.10, cap = 8, duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 8, off = false },
	{ id = "damage_taken", name = "broker_passive_toxin_infected_enemies_take_increased_damage_debuff", rule = "product",
		op = "add", per = 0.10, cap = 1, duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "hordes_buff_broker_flash_grenade_increase_damage_taken_effect", rule = "product",
		op = "add", per = 2.00, cap = 6, duration = 30,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 6, off = false },
	{ id = "damage_taken", name = "cryptic_servo_skull_debuff", rule = "product", op = "add", per = 0.15, cap = 1,
		duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	-- Increment 7: the Mortis next-hit debuff.
	{ id = "damage_taken", name = "hordes_buff_increase_next_hit_damage", rule = "product", op = "add", per = 2.5,
		cap = 1, duration = false,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "ogryn_taunt_increased_damage_taken_buff", rule = "product", op = "mul", value = 1.20,
		cap = 1, duration = 15,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "adamant_drone_enemy_debuff", rule = "product", op = "mul", value = 1.15, cap = 1,
		duration = false,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "psyker_discharge_damage_debuff", rule = "product", op = "mul", value = 1.10, cap = 1,
		duration = 8,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "zealot_bled_enemies_take_more_damage_effect", rule = "product", op = "mul",
		value = 1.15, cap = 1, duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "cryptic_overload_keystone_increase_damage_taken_debuff", rule = "product", op = "mul",
		value = 1.15, cap = 1, duration = 8,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "veteran_improved_tag_debuff", rule = "product", op = "pow", base = 1 + 0.05, cap = 6,
		duration = false,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 6, off = false },
	{ id = "damage_taken", name = "psyker_protectorate_spread_chain_lightning_interval_improved", rule = "product",
		op = "mul", value = 1.10, cap = 1, duration = false,
		kind = false, interval = 0.2, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "psyker_protectorate_spread_charged_chain_lightning_interval_improved",
		rule = "product", op = "mul", value = 1.10, cap = 1, duration = false,
		kind = false, interval = 0.2, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "damage_taken", name = "psyker_heavy_swings_shock_improved", rule = "product", op = "mul", value = 1.10,
		cap = 1, duration = 2,
		kind = false, interval = 0.2, drain = false, short = false, pause = false, silent = 1, off = false },
	-- Increment 7: Remote Detonation's shock.
	{ id = "damage_taken", name = "adamant_whistle_electrocution", rule = "product", op = "mul", value = 1.1, cap = 1,
		duration = 2,
		kind = false, interval = 0.2, drain = false, short = false, pause = false, silent = 1, off = false },
	-- Increment 7: the Icon of Purity against monsters and captains, x1.15 or x1.30 by its switch.
	{ id = "damage_taken", name = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier", rule = "product",
		op = "switch", tiers = { 1.15, 1.3 }, cap = 1, duration = false,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },

	-- Melee damage taken, Skullcrusher, Thunderstrike, Empyric Shock.
	{ id = "melee_damage_taken", name = "ogryn_staggering_damage_taken_increase", rule = "sources", per = 15.0, cap = 1,
		duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "melee_damage_taken", name = "adamant_staggering_enemies_take_more_damage", rule = "sources", per = 15.0,
		cap = 1, duration = 5,
		kind = false, interval = false, drain = false, short = false, pause = false, silent = 1, off = false },
	{ id = "skullcrusher", name = "increase_damage_received_while_staggered", rule = "strongest", per = 10.0, cap = 8,
		duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 8, off = false },
	{ id = "thunderstrike", name = "increase_impact_received_while_staggered", rule = "strongest", per = 10.0, cap = 8,
		duration = 5,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 8, off = false },
	{ id = "empyric_shock", name = "psyker_force_staff_quick_attack_debuff", rule = "compound", base = 1 + 0.06, cap = 5,
		duration = 10,
		kind = "window", interval = false, drain = false, short = false, pause = false, silent = 5, off = false },
}
