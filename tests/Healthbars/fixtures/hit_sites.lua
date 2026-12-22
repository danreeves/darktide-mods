-- The game code behind the hits that restart a client's Time (s), as tools/hit_sites.lua finds it in
-- the game source (1.14.3); test_audit.lua pins its scan to this list. A difference is a game patch
-- that uses one of the damage profiles elsewhere or changes an applier: check the rules of
-- HealthbarsRenewals.lua against it, then write the list again:
--   luajit tests/Healthbars/tools/hit_sites.lua <game source> > tests/Healthbars/fixtures/hit_sites.lua

return {
	"scripts/settings/buff/helper_functions/check_proc_functions.lua code CheckProcFunctions.on_damaging_attack_result | return params.damage > 0 and params.attack_result == attack_results.damaged",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | [buff_proc_events.on_hit] = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | check_proc_func = CheckProcFunctions.all(CheckProcFunctions.on_item_match, CheckProcFunctions.on_ranged_hit, CheckProcFunctions.on_damaging_attack_result),",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | class_name = \"proc_buff\",",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | conditional_proc_func = ConditionalFunctions.is_item_slot_wielded,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | internal_buff_name = \"phosphor_burn\",",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | max_stacks = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | num_stacks_on_proc = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | proc_events = {",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_burn_on_ranged | proc_func = BuffUtils.add_debuff_on_hit_proc,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | [buff_proc_events.on_hit] = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | check_proc_func = CheckProcFunctions.all(CheckProcFunctions.on_item_match, CheckProcFunctions.on_ranged_hit, CheckProcFunctions.on_damaging_attack_result),",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | class_name = \"proc_buff\",",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | conditional_proc_func = ConditionalFunctions.is_item_slot_wielded,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | internal_buff_name = \"phosphor_rending_debuff\",",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | max_stacks = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | num_stacks_on_proc = 1,",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | proc_events = {",
	"scripts/settings/buff/weapon_buff_templates.lua code templates.phosphor_rending_on_ranged | proc_func = BuffUtils.add_debuff_on_hit_proc,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_damage_profile_templates.lua profile phosphor_pistol_backblast_explosion x1",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_damage_profile_templates.lua profile phosphor_pistol_m1_m1_dmg x1",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_explosion_templates.lua code explosion_templates.phosphor_pistol_backblast | close_damage_profile = DamageProfileTemplates.phosphor_pistol_backblast_explosion,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_explosion_templates.lua code explosion_templates.phosphor_pistol_backblast | damage_profile = DamageProfileTemplates.phosphor_pistol_backblast_explosion,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_explosion_templates.lua code explosion_templates.phosphor_pistol_backblast | on_hit_buff_template_name = \"phosphor_burn\",",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_explosion_templates.lua profile phosphor_pistol_backblast_explosion x2",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua code hitscan_templates.phosphor_pistol_p1_m1_hitscan | damage_profile = DamageProfileTemplates.phosphor_pistol_m1_m1_dmg,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua code hitscan_templates.phosphor_pistol_p1_m1_hitscan | explode_on_minion_hit = true,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua code hitscan_templates.phosphor_pistol_p1_m1_hitscan | explode_once = true,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua code hitscan_templates.phosphor_pistol_p1_m1_hitscan | explosion_template = ExplosionTemplates.phosphor_pistol_backblast,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua code hitscan_templates.phosphor_pistol_p1_m2_hitscan | damage_profile = DamageProfileTemplates.phosphor_pistol_m1_m1_dmg,",
	"scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/phosphor_pistol_hitscan_templates.lua profile phosphor_pistol_m1_m1_dmg x2",
}
