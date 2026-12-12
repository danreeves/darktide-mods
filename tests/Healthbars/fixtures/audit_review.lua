-- The buff audit's candidates on 1.14.2, each reviewed (increment 7): every template that
-- tools/audit_buffs.lua lists as carrying a DoT keyword, a damage-taken stat or a rending stat
-- without being read by the status engine, with why it is not. test_audit.lua checks (with the
-- game source) that the audit lists exactly these, in these categories, so after a game patch a new
-- candidate fails the test until someone reviews it and adds it here, or the registry takes it.
--
-- Classes:
--   2  a DoT source left for later: it needs a display decision (no duration, no stacks, a liquid
--      area) or is Sanctification (increment 13); an open item of the compatibility report (6.1)
--   3  type-specific: a stat that counts for one damage type only (compatibility report, section 10)
--   4  not on enemies: a player, ally or bot buff, a player state, a Mortis player buff, an enemy
--      attack's effect on players, or an audit false positive (a keyword list the audit misreads)
--   5  on enemies but not a player debuff, or never applied: enemy resistances and event
--      vulnerabilities (grudge marks, Havoc, the Saints-grudge live event), Havoc's burning aura,
--      and a clone that only other templates are made from
-- The five candidates of class 1 (a debuff on enemies with an indicator's stat and meaning) are
-- tracked since increment 7 and are no longer candidates.
--
-- name = { class, category as the audit prints it, reason }.

return {
	-- Class 2: DoT sources left for later.
	cultist_flamer_in_fire_liquid = { 2, "dot",
		"enemy flamer pool; templates without buff_target_side_relation hit every side " ..
		"(liquid_area_extension.lua:61-77), so minions burn too" },
	dauntless_holy_grenade_dot = { 2, "dot",
		"bleeding interval DoT with minion VFX; no applier by name in the 1.14.2 Lua" },
	fire_burninating = { 2, "dot",
		"player fire grenade's leaving-liquid burn (player_liquid_area_templates.lua:7-11, relation enemy) and " ..
		"expedition traps" },
	fire_trap_liquid_area = { 2, "dot",
		"expedition fire trap pool, relation enemy (expeditions_liquid_area_templates.lua:6-11)" },
	flame_grenade_liquid_area = { 2, "dot",
		"player fire grenade pool, relation enemy (player_liquid_area_templates.lua:7-10)" },
	hit_by_common_enemy_flame_no_duration = { 2, "dot",
		"AutoEvent adds it to the remaining minions to kill them (auto_event.lua:384-399)" },
	holy = { 2, "dot", "Sanctification, minion-only interval DoT; increment 13" },
	hordes_ailment_infinite_minion_bleed = { 2, "dot", "Mortis Veteran shout, 20 stacks, no duration" },
	hordes_ailment_minion_bleed = { 2, "dot",
		"Mortis minion bleed; only the clone base of the infinite bleed, no applier by name" },
	hordes_ailment_minion_burning = { 2, "dot", "Mortis minion burn; no applier by name" },
	hordes_buff_bleeding_and_burning_on_melee_hit_ailment = { 2, "dot",
		"Mortis bleed+burn ailment, interval 0.5 s, no duration" },
	hordes_buff_broker_self_propagating_toxin_debuff = { 2, "dot",
		"Mortis Hive Scum spreading toxin, damage every 0.85 s (server update_func)" },
	promethium_liquid_area = { 2, "dot",
		"expedition promethium pool, relation enemy (expeditions_liquid_area_templates.lua:41-46)" },
	prop_in_liquid_fire_burning_movement_slow = { 2, "dot",
		"burning-barrel pool, every side (prop_liquid_area_templates.lua:6-9)" },
	renegade_flamer_in_fire_liquid = { 2, "dot",
		"enemy flamer pool; templates without buff_target_side_relation hit every side " ..
		"(liquid_area_extension.lua:61-77), so minions burn too" },
	renegade_grenadier_in_fire_liquid = { 2, "dot",
		"enemy flamer pool; templates without buff_target_side_relation hit every side " ..
		"(liquid_area_extension.lua:61-77), so minions burn too" },

	-- Class 3: type-specific.
	psyker_smite_vulnerable_debuff = { 3, "damage_taken",
		"non_warp_damage_taken_multiplier 1.25 on the smitten enemy; applied only by psyker_2_tier_3_name_3, a " ..
		"talent no tree layout places" },

	-- Class 4: not on enemies.
	adamant_damage_reduction_after_elite_kill = { 4, "damage_taken", "player buff (own talent or ability)" },
	adamant_forceful_stacks = { 4, "damage_taken", "player buff (own talent or ability)" },
	adamant_hunt_stance = { 4, "damage_taken", "player buff (own talent or ability)" },
	adamant_hunt_stance_linger_dr = { 4, "damage_taken", "player buff (own talent or ability)" },
	adamant_staggers_reduce_damage_taken_buff = { 4, "damage_taken", "player buff (own talent or ability)" },
	bot_high_buff = { 4, "damage_taken",
		"bot difficulty buff (revive conditional reads the interactor); no applier by name in the Lua" },
	bot_medium_buff = { 4, "damage_taken",
		"bot difficulty buff (revive conditional reads the interactor); no applier by name in the Lua" },
	broker_passive_dr_damage_tradeoff_on_stamina = { 4, "damage_taken", "player buff (own talent or ability)" },
	broker_punk_rage_exhaustion = { 4, "damage_taken", "player buff (own talent or ability)" },
	broker_punk_rage_stance = { 4, "damage_taken", "player buff (own talent or ability)" },
	cryptic_assisted_allies_defense_buff = { 4, "damage_taken", "ally buff (added to other players)" },
	cryptic_disabled_allies_defense = { 4, "damage_taken", "player buff (own talent or ability)" },
	cryptic_dr_on_toughness_break = { 4, "damage_taken", "player buff (own talent or ability)" },
	cryptic_mobile_defense = { 4, "damage_taken", "player buff (own talent or ability)" },
	cryptic_revive_speed_and_dr = { 4, "damage_taken", "player buff (own talent or ability)" },
	cryptic_stun_dr_power = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_aura_corruption_benefits = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_keystone_radiance_stacks_linger = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_passive_dr_on_elite_specialist_kill = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_passive_melee_faith_scaling = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_passive_power_level_and_damage_reduction_on_corruption_damage_effect = { 4, "damage_taken",
		"player buff (own talent or ability)" },
	dauntless_passive_ranged_defense_while_sprinting = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_passive_reduced_damage_taken_based_on_current_ability_resource = { 4, "damage_taken",
		"player buff (own talent or ability)" },
	dauntless_passive_wound_bonus = { 4, "damage_taken", "player buff (own talent or ability)" },
	dauntless_prayer = { 4, "damage_taken", "ally buff (added to other players)" },
	hordes_buff_coherency_damage_taken_close_to_electrocuted_enemy_effect = { 4, "damage_taken",
		"Mortis player buff (mission buffs)" },
	hordes_buff_damage_reduction_on_critical_hit = { 4, "damage_taken", "Mortis player buff (mission buffs)" },
	hordes_buff_damage_taken_close_to_electrocuted_enemy = { 4, "damage_taken", "Mortis player buff (mission buffs)" },
	hordes_buff_psyker_overcharge_reduced_damage_taken = { 4, "damage_taken", "Mortis player buff (mission buffs)" },
	hordes_buff_reduce_damage_taken_on_disabled_allies = { 4, "damage_taken", "Mortis player buff (mission buffs)" },
	hordes_buff_uninterruptible_more_damage_taken = { 4, "damage_taken", "Mortis player buff (mission buffs)" },
	knocked_down_damage_immunity_linger = { 4, "damage_taken", "player state buff (knock-down, spawn grace)" },
	knocked_down_damage_reduction = { 4, "damage_taken", "player state buff (knock-down, spawn grace)" },
	knocked_down_damage_reduction_linger = { 4, "damage_taken", "player state buff (knock-down, spawn grace)" },
	ogryn_base_lunge_toughness_and_damage_resistance = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_base_passive_tank = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_bracing_reduces_damage_taken = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_damage_reduction_after_elite_kill = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_damage_reduction_on_high_stamina = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_melee_attacks_give_mtdr_stacking_buff = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_movement_boost_on_ranged_damage = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_ranged_damage_immunity = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_reduce_damage_taken_on_disabled_allies = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_reduce_damage_taken_per_bleed = { 4, "damage_taken", "player buff (own talent or ability)" },
	ogryn_windup_reduces_damage_taken = { 4, "damage_taken", "player buff (own talent or ability)" },
	player_spawn_grace = { 4, "damage_taken", "player state buff (knock-down, spawn grace)" },
	psyker_damage_resistance_stun_immunity = { 4, "damage_taken", "player buff (own talent or ability)" },
	psyker_damage_to_peril_conversion = { 4, "damage_taken", "player buff (own talent or ability)" },
	veteran_reduced_damage_taken = { 4, "damage_taken", "player buff (own talent or ability)" },
	zealot_damage_reduction_after_dodge = { 4, "damage_taken", "player buff (own talent or ability)" },
	zealot_leaving_stealth_restores_toughness = { 4, "damage_taken", "player buff (own talent or ability)" },
	zealot_multihits_reduce_damage_of_next_attack_effect = { 4, "damage_taken", "player buff (own talent or ability)" },
	zealot_preacher_ally_defensive_buff = { 4, "damage_taken", "ally buff (added to other players)" },
	zealot_reduced_damage_from_ranged = { 4, "damage_taken", "player buff (own talent or ability)" },
	zealot_weakspot_damage_reduction_effect = { 4, "damage_taken", "player buff (own talent or ability)" },
	cultist_flamer_hit_by_flame = { 4, "dot",
		"enemy flamer hit: bt_shoot_liquid_beam_action.lua:733-739 adds it only to units the flamer's side counts " ..
		"as enemy (players)" },
	grudge_mark_combustion_burn = { 4, "dot",
		"grudge-mark combustion: the marked minion's hits burn the attacked unit (players), " ..
		"grudge_marks_buff_templates.lua:2469-2525" },
	hit_by_common_enemy_flame = { 4, "dot",
		"added by a burning Havoc minion to its enemies (players), havoc_minion_buff_templates.lua:420-440" },
	hit_by_sand_vortex = { 4, "dot",
		"no applier in the 1.14.2 Lua; the sand vortex is a chaos living prop (sand_vortex_breed.lua:24, 41)" },
	live_event_leftover_buff_faction_b = { 4, "dot", "live-event player reward with the burning keyword" },
	live_event_saints_buff_saint_red = { 4, "dot", "live-event player reward with the burning keyword" },
	renegade_flamer_hit_by_flame = { 4, "dot",
		"enemy flamer hit: bt_shoot_liquid_beam_action.lua:733-739 adds it only to units the flamer's side counts " ..
		"as enemy (players)" },
	weapon_trait_bespoke_flamer_p1_chance_to_explode_elites_on_kill = { 4, "dot",
		"player weapon-trait proc buff; burning/warpfire_burning sit in proc_data.validation_keywords, an audit " ..
		"false positive" },
	weapon_trait_bespoke_forcestaff_p2_chance_to_explode_elites_on_kill = { 4, "dot",
		"player weapon-trait proc buff; burning/warpfire_burning sit in proc_data.validation_keywords, an audit " ..
		"false positive" },
	weapon_trait_bespoke_meltagun_p1_chance_to_explode_elites_on_kill = { 4, "dot",
		"player weapon-trait proc buff; burning/warpfire_burning sit in proc_data.validation_keywords, an audit " ..
		"false positive" },
	weapon_trait_bespoke_phosphor_pistol_p1_chance_to_explode_elites_on_kill = { 4, "dot",
		"player weapon-trait proc buff; burning/warpfire_burning sit in proc_data.validation_keywords, an audit " ..
		"false positive" },
	adamant_execution_order_rending = { 4, "rending", "player buff (own talent or ability)" },
	cryptic_aura_weapon_improved = { 4, "rending", "player buff (own talent or ability)" },
	cryptic_redline = { 4, "rending", "player buff (own talent or ability)" },
	dauntless_keystone_magic_shield_stack = { 4, "rending", "player buff (own talent or ability)" },
	hordes_buff_rending_increase = { 4, "rending", "Mortis player-buff category; no applier by name in the Lua" },
	hordes_buff_rending_on_ranged_critical_hit = { 4, "rending", "Mortis player buff (mission buffs)" },
	ogryn_rending_on_elite_kills = { 4, "rending", "player buff (own talent or ability)" },
	player_armor_pen_node_buff_low_1 = { 4, "rending", "player stat node (talent tree)" },
	player_armor_pen_node_buff_low_2 = { 4, "rending", "player stat node (talent tree)" },
	player_armor_pen_node_buff_low_3 = { 4, "rending", "player stat node (talent tree)" },
	player_armor_pen_node_buff_low_4 = { 4, "rending", "player stat node (talent tree)" },
	player_armor_pen_node_buff_low_5 = { 4, "rending", "player stat node (talent tree)" },
	syringe_power_boost_buff = { 4, "rending", "player stimm" },
	veteran_rending_bonus = { 4, "rending", "player buff (own talent or ability)" },
	veteran_snipers_focus_rending_buff = { 4, "rending", "player buff (own talent or ability)" },

	-- Class 5: on enemies, not a player debuff, or never applied.
	grudge_mark_houndmaster_pack_alpha = { 5, "damage_taken",
		"grudge-mark resistance on the marked enemy (damage taken x0.5 lerped by hounds alive)" },
	grudge_mark_ranged_damage_immunity = { 5, "damage_taken",
		"grudge-mark ranged immunity on the marked enemy (ranged x0), also type-specific" },
	grudge_mark_sacrificial_link = { 5, "damage_taken", "grudge-mark link on the marked enemy (x0.5 while linked)" },
	grudge_mark_shared_flesh = { 5, "damage_taken", "grudge-mark twin link (x0.5 while the partner lives)" },
	havoc_toughened_skin = { 5, "damage_taken",
		"Havoc mutator resistance on minions, ranged only, value set at start from the Havoc rank" },
	live_event_grudge_mark_reckless_buff = { 5, "damage_taken",
		"Saints-grudge live event: the marked minion takes x1.1 and deals +25 %" },
	live_event_grudge_mark_resistant_buff = { 5, "damage_taken",
		"Saints-grudge live event: the marked minion takes x0.7" },
	live_event_reckless_minion_buff = { 5, "damage_taken",
		"Saints-grudge live event: minions near the mark take x1.1 (4 s, refreshed)" },
	live_event_resistant_buff = { 5, "damage_taken",
		"Saints-grudge live event: minions (and players) near the mark take x0.7" },
	psyker_protectorate_spread_chain_lightning_interval_temporary_improved = { 5, "damage_taken",
		"Enfeeble clone (x1.1, 2 s) never applied by name: only the base of psyker_heavy_swings_shock_improved " ..
		"and adamant_whistle_electrocution" },
	common_minion_on_fire = { 5, "dot",
		"Havoc 'on fire' minion modifier: its interval burns the minion's enemies (players) with " ..
		"hit_by_common_enemy_flame, no damage to its host" },
}
