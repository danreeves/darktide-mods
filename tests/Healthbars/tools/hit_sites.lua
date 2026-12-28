-- The game code behind the hits that restart a client's Time (s) (HealthbarsRenewals.lua): which hit
-- renews which buff is in the appliers' code, not in BuffTemplates, so the template audit cannot see it
-- change. This scan lists that code, and test_audit.lua pins the list (fixtures/hit_sites.lua): a game
-- patch that gives one of the damage profiles to another weapon, or changes an applier, fails there and
-- sends the maintainer to the rules.
--
-- One string per site, sorted, the file relative to the game source:
--   <file> profile <name> x<n>        how often the file names a damage profile of the rules
--   <file> name <name> x<n>            likewise a profile flag or a talent's buff the rules ask for, or one
--                                      of Sites.BUFFS or Sites.UNUSED
--                                      (not in the sound and UI settings, whose keys are weapon names)
--   <file> text <text> x<n>            likewise one of Sites.TEXTS
--   <file> code <definition> | <line>  a line of an applier's definition (Sites.APPLIERS) that says what
--                                      applies which buff when (TELLING), each once
--
-- The fixture holds no code of the game: Sites.digest makes one string of a definition's lines,
--   <file> code <definition> <n> lines <checksum>
--
-- As a script, from the repository root:
--   luajit tests/Healthbars/tools/hit_sites.lua <game source folder>
-- prints the list in the fixture's form. With `code` after the folder it prints every line instead: run it
-- so on the source of the version the fixture was made from and on the new one, and compare the two.

local bit = require("bit")

local Sites = {}

local WEAPON_BUFFS = "scripts/settings/buff/weapon_buff_templates.lua"
local CHECKS = "scripts/settings/buff/helper_functions/check_proc_functions.lua"
local PHOSPHOR_PISTOL = "scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/"
local TALENT_BUFFS = "scripts/settings/buff/archetype_buff_templates/"
local ACTIONS = "scripts/extension_systems/weapon/actions/"
local SHELLS = "scripts/settings/equipment/weapon_templates/shotguns/settings_templates/shotgun_shotshell_templates.lua"
local DRONE = "scripts/extension_systems/proximity/side_relation_gameplay_logic/proximity_dauntless_area_buff_drone.lua"
local FLAMER_GAS = "scripts/settings/projectile/flamer_gas_templates.lua"
local ARC_SOURCES = "scripts/settings/fx/effect_templates/arc_chain_lightning_source/"
local POWER_MAULS = "scripts/settings/equipment/weapon_templates/power_mauls/"
local BASE_EXTENSION = "scripts/extension_systems/buff/buff_extension_base.lua"
local MAUL_BLESSINGS = "scripts/settings/buff/weapon_traits_buff_templates/weapon_traits_bespoke_powermaul_p3_buff_templates.lua"

-- Names that no weapon or talent of the game uses, but that would need a rule if one did: the saw's
-- profile and coatings, the shells, the talents that apply a source or their buffs, the two Hive Scum
-- talents' Brittleness among them.
Sites.UNUSED = { "saw_heavy_smiter_ap", "saw_p1_coating_poison_burn_plus_brittleness",
	"saw_p1_coating_poison_bleed_plus_brittleness", "shotgun_p3_m1_hip_special", "shotgun_p3_m1_ads_special",
	"veteran_crits_apply_rending", "dauntless_passive_first_target_hit_gets_burn", "dauntless_ability_whip_brittleness",
	"broker_passive_melee_apply_brittleness_stack", "broker_passive_ranged_apply_brittleness_stack" }

-- Buffs that a rule or a blessing's function rests on without its table naming them: the electrocutions that the hits
-- of the Skitarius's rule come with, what applies them at every hit of his power maul, the stun of that maul's
-- blessings, which electrocutes without such a hit, and the blessed blade.
Sites.BUFFS = { "arc_spread_target", "arc_grenade_spread_target", "arc_ability_spread_target", "cryptic_discharge_shock",
	"cryptic_overload_keystone_increase_damage_taken_debuff", "powermaul_p3_shock_effect_long",
	"powermaul_always_shock_hit", "power_maul_sticky_tick", "power_maul_stun", "melee_power_bonus_on_bless" }

-- The attack types that are rules of their own, as the game's code writes them: a new hit of one needs the rule to
-- hold for it too.
Sites.TEXTS = { "attack_types.arc", "attack_types.push" }

-- The definitions the rules follow from: { file, the definition's first line, plain text; all = true for
-- each of its lines instead of the telling ones }.
Sites.APPLIERS = {
	{ WEAPON_BUFFS, "templates.phosphor_burn_on_ranged = {" },
	{ WEAPON_BUFFS, "templates.phosphor_rending_on_ranged = {" },
	{ CHECKS, "CheckProcFunctions.on_damaging_attack_result = function (params, template_data, template_context, t)" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_explosion_templates.lua",
		"explosion_templates.phosphor_pistol_backblast = {" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_hitscan_templates.lua",
		"hitscan_templates.phosphor_pistol_p1_m1_hitscan = {" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_hitscan_templates.lua",
		"hitscan_templates.phosphor_pistol_p1_m2_hitscan = {" },
	-- Whose hits a report names, and which fire no on_hit proc.
	{ "scripts/utilities/attack/attack.lua", "function _handle_buffs(is_server, triggered_proc_events_or_nil, " ..
		"damage_profile, attacker_owner_buff_extension_or_nil, target_buff_extension_or_nil, attacked_unit, damage, " ..
		"damage_absorbed, actual_damage_dealt, attack_result, stagger_result, was_staggered_before_attack, " ..
		"hit_zone_name, is_critical_strike, is_backstab, hit_weakspot, one_hit_kill, attack_type, attacking_unit, " ..
		"attacking_owner_unit, attack_direction, damage_efficiency, target_index, target_number, " ..
		"attacker_owner_breed_or_nil, attacker_breed_or_nil, target_breed_or_nil, damage_type, charge_level, " ..
		"hit_world_position_or_nil, attacking_item_or_nil, attacking_slot_name_or_nil, close_explosion_hit, " ..
		"instakill, attacked_unit_target_unit)" },
	{ CHECKS, "CheckProcFunctions.on_melee_hit = function (params, template_data, template_context, t)" },
	{ CHECKS, "CheckProcFunctions.on_explosion_hit = function (params, template_data, template_context, t)" },
	{ CHECKS, "CheckProcFunctions.on_damaging_hit = function (params, template_data, template_context, t)" },
	{ "scripts/settings/buff/buff_utils.lua",
		"BuffUtils.add_proc_debuff = function (t, params, template_data, template_context)" },
	-- Burn and Warpfire.
	{ ACTIONS .. "action_shoot_flamer_gas.lua",
		"ActionShootFlamerGas._burn_targets = function (self, dt, t, force_burn)" },
	{ ACTIONS .. "action_shoot_flamer_gas_burst.lua",
		"ActionShootFlamerGasBurst._burn_target = function (self, t, target_unit)" },
	{ "scripts/settings/projectile/companion_servo_skull_flamer_gas_templates.lua",
		"companion_servo_skull_flamer_gas_templates.auto = {" },
	{ FLAMER_GAS, "flamer_gas_templates.burst = {" },
	{ FLAMER_GAS, "flamer_gas_templates.pistol_burst = {" },
	{ FLAMER_GAS, "flamer_gas_templates.pistol_burst_double = {" },
	{ FLAMER_GAS, "flamer_gas_templates.auto = {" },
	{ FLAMER_GAS, "flamer_gas_templates.pistol_auto = {" },
	{ FLAMER_GAS, "flamer_gas_templates.pistol_auto_double = {" },
	{ FLAMER_GAS, "flamer_gas_templates.warp_fire_burst = {" },
	{ FLAMER_GAS, "flamer_gas_templates.warp_fire_auto = {" },
	{ "scripts/extension_systems/behavior/nodes/actions/bt_shoot_flames_action.lua",
		"BtShootFlamesAction._burn_target = function (self, dt, t, force_burn, attacking_unit, action_data, scratchpad)" },
	{ TALENT_BUFFS .. "cryptic_buff_templates.lua", "templates.cryptic_servo_skull_order = {" },
	{ TALENT_BUFFS .. "cryptic_buff_templates.lua", "templates.cryptic_servo_skull_temporary_buff = {" },
	{ "scripts/utilities/companion/companion_servo_skull_ability.lua", "CompanionServoSkullAbility.start_order_ability_base " ..
		"= function (target_finder_component, position_finder_component, player_unit, is_server)" },
	{ TALENT_BUFFS .. "cryptic_buff_templates.lua",
		"local max_burn_stacks = talent_settings.servo_skull_shooting_base.max_burn_stacks" },
	{ WEAPON_BUFFS, "templates.burn_scaled_on_special_charges = {" },
	{ WEAPON_BUFFS, "templates.burn_on_special_hit = {" },
	{ TALENT_BUFFS .. "dauntless_buff_templates.lua", "templates.dauntless_passive_burn_on_melee_hit = {" },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "templates.ogryn_explosions_burn = {" },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "local ogryn_explosions_burn_blacklist = {", all = true },
	{ CHECKS, "CheckProcFunctions.on_ranged_hit = function (params, template_data, template_context, t)" },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "templates.ogryn_ranged_stance = {" },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "local max_burn_stacks = talent_settings_1.combat_ability_1.max_stacks" },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "templates.ogryn_ranged_stance_fire_shots = {", all = true },
	-- The shotguns' shells.
	{ ACTIONS .. "action_shoot_pellets.lua", "ActionShootPellets._add_shotshell_buff = function (self, t, buff_name, " ..
		"shotshell_template, hit_unit, player_unit, damage_config, weapon_item, number_of_hits)" },
	{ SHELLS, "shotshell_templates.shotgun_burninating_special = {" },
	{ SHELLS, "shotshell_templates.shotgun_burninating_special_killshot = {" },
	{ SHELLS, "shotshell_templates.shotgun_p4_m2_hip_special = {" },
	{ SHELLS, "shotshell_templates.shotgun_p4_m2_ads_special = {" },
	{ "scripts/utilities/action/action_handler.lua", "ActionHandler.start_action = function (self, id, action_objects, " ..
		"action_name, action_params, action_settings, used_input, t, transition_type, condition_func_params, " ..
		"automatic_input, reset_combo_override)" },
	-- Empyric Shock, the saw, the combat sword's special.
	{ TALENT_BUFFS .. "psyker_buff_templates.lua", "templates.psyker_force_staff_quick_attack_bonus = {" },
	{ WEAPON_BUFFS, "templates.saw_p1_coating_poison_brittleness = {" },
	{ WEAPON_BUFFS, "templates.combatsword_p2_weapon_special_debuff = {" },
	-- Brittleness by a bleed's ticks and by talents (the blessings: tools/blessings.lua).
	{ WEAPON_BUFFS, "templates.bleed = {" },
	{ ARC_SOURCES .. "arc_grenade_chain_lightning_source.lua", "local arc_chain_damage_settings = {" },
	{ ARC_SOURCES .. "arc_grenade_chain_lightning_source.lua", "local function _on_chain_node_add_func(node, context)" },
	{ DRONE, "ProximityDauntlessAreaBuffDrone._trigger_pulse = function (self, t, progress)" },
	{ DRONE, "ProximityDauntlessAreaBuffDrone._add_buff_to_unit = function (self, t, unit)" },
	{ TALENT_BUFFS .. "adamant_buff_templates.lua", "templates.adamant_dog_applies_brittleness = {" },
	{ TALENT_BUFFS .. "veteran_buff_templates.lua", "templates.veteran_consecutive_hits_apply_rending = {", all = true },
	{ TALENT_BUFFS .. "ogryn_buff_templates.lua", "templates.ogryn_pushing_applies_brittleness = {", all = true },
	{ "scripts/utilities/attack/push_attack.lua", "PushAttack.push = function (physics_world, push_position, " ..
		"push_direction, rewind_ms, power_level, push_settings, attacking_unit, is_predicted, optional_weapon_item, weak_push)",
		all = true },
	-- The Skitarius's electrocutions, whose owner's talents are told of each, a renewal at the cap or by its time alone
	-- too: with every arc, each hit of his power maul, the other power maul's special and four explosions. Without a
	-- hit: the stun of his power maul's blessings.
	{ BASE_EXTENSION, "BuffExtensionBase._proc_on_buff_event = function (self, template_name, buff_instance, " ..
		"proc_event_name)", all = true },
	{ BASE_EXTENSION, "BuffExtensionBase._check_max_stacks_cap = function (self, template, t)", all = true },
	{ BASE_EXTENSION, "BuffExtensionBase.refresh_duration_of_stacking_buff = function (self, buff_name, t)", all = true },
	{ TALENT_BUFFS .. "cryptic_buff_templates.lua", "templates.cryptic_electrocution_applies_brittleness = {", all = true },
	{ ACTIONS .. "utilities/chain_lightning_action.lua", "ChainLightningAction.make_chain_from_target = function " ..
		"(chain_lightning_action_data, root_target_unit, t)", all = true },
	{ ACTIONS .. "action_shoot_hit_scan.lua", "function _on_chain_node_add_func(node, context)", all = true },
	{ ACTIONS .. "action_sweep.lua", "function _on_chain_node_add_func(node, context)", all = true },
	{ ARC_SOURCES .. "arc_chain_lightning_source_utils.lua", "ChainLightningSourceUtils.start_chain_from_unit = function " ..
		"(chain_lightning_data, is_server, player_unit, chain_source_unit, attack_origin_pos, attack_direction, " ..
		"chain_settings, t)", all = true },
	{ ARC_SOURCES .. "discharge_ability_arc_chain_lightning_source.lua", "local arc_chain_damage_settings = {" },
	{ ARC_SOURCES .. "discharge_ability_arc_chain_lightning_source.lua",
		"local function _on_chain_node_add_func(node, context)" },
	{ ARC_SOURCES .. "force_field_arc_chain_lightning_source.lua", "local arc_chain_damage_settings = {" },
	{ ARC_SOURCES .. "force_field_arc_chain_lightning_source.lua", "local function _on_chain_node_add_func(node, context)" },
	{ WEAPON_BUFFS, "templates.powermaul_always_shock_hit = {", all = true },
	{ WEAPON_BUFFS, "templates.power_maul_stun = {" },
	{ MAUL_BLESSINGS, "templates.weapon_trait_bespoke_powermaul_p3_block_has_chance_to_stun = {" },
	{ MAUL_BLESSINGS, "templates.weapon_trait_bespoke_powermaul_p3_staggering_hits_has_chance_to_stun = {" },
	{ WEAPON_BUFFS, "local function _shock_effect_buff_generator(duration, optional_particle_effect_name, " ..
		"optional_looping_wwise_event_start, optional_looping_wwise_event_stop)" },
	{ WEAPON_BUFFS, "templates.shockmaul_stun_interval = {" },
	{ WEAPON_BUFFS, "templates.arc_spread_target.keywords = {" },
	{ WEAPON_BUFFS, "templates.arc_grenade_spread_target.keywords = {" },
	{ WEAPON_BUFFS, "templates.arc_ability_spread_target.keywords = {" },
	{ WEAPON_BUFFS, "templates.cryptic_discharge_shock = {" },
	{ TALENT_BUFFS .. "cryptic_buff_templates.lua", "templates.cryptic_overload_keystone_increase_damage_taken_debuff = {" },
	{ ACTIONS .. "action_sweep.lua",
		"ActionSweep._update_hit_stickyness = function (self, dt, t, action_sweep_component, hit_stickyness_settings)" },
	{ POWER_MAULS .. "powermaul_p1_m1.lua", "local hit_stickyness_settings_light = {" },
	{ POWER_MAULS .. "powermaul_p1_m2.lua", "local hit_stickyness_settings_light = {" },
	{ "scripts/extension_systems/weapon/weapon_system.lua", "WeaponSystem._handle_explosion_on_hit_buffs = function (self, " ..
		"explosion_template, attacking_unit_owner_unit, hit_unit, item_or_nil, t, optional_attacking_unit_owner_unit)" },
	{ WEAPON_BUFFS, "templates.melee_power_bonus_on_bless = {" },
	-- How a weapon's blessings become buffs.
	{ "scripts/extension_systems/weapon/utilities/weapon_tweak_templates.lua", "WeaponTweakTemplates.extract_trait_buffs " ..
		"= function (weapon_template, buffs, traits)", all = true },
}

-- What such a line contains, plain text; the rest is effects, sounds, ranges and brackets.
local TELLING = { "buff_name", "buff_template_name", "damage_profile", "proc", "stacks", "explosion_template", "explode_",
	"return", "buff_to_add", "buff_extension:", "special_active", "special_charges", "modifier_per_charge", "weapon_special",
	"_debuff\",", "== \"shield\"", "sticky_attack", "initial_pounce", "special_rule", "attack_type",
	"keywords.electrocuted" }

local function telling(line)
	for i = 1, #TELLING do
		if line:find(TELLING[i], 1, true) then
			return true
		end
	end

	return false
end

-- The sites in `files`, a list of { path relative to the game source, text }, for the damage profile
-- names `profiles` and the other `names` (lists), with `appliers` (default Sites.APPLIERS), and Sites.TEXTS.
-- Returns the sorted list of strings.
function Sites.scan_texts(files, profiles, names, appliers)
	local sites, tracked, text_of = {}, {}, {}

	for i = 1, #profiles do
		tracked[profiles[i]] = "profile"
	end

	for i = 1, #names do
		tracked[names[i]] = "name"
	end

	for _, file in ipairs(files) do
		local counts = {}

		text_of[file[1]] = file[2]

		if not file[1]:find("^scripts/settings/sound/") and not file[1]:find("^scripts/settings/ui/") then
			for word in file[2]:gmatch("[%a_][%w_]*") do
				if tracked[word] then
					counts[word] = (counts[word] or 0) + 1
				end
			end
		end

		for name, n in pairs(counts) do
			sites[#sites + 1] = string.format("%s %s %s x%d", file[1], tracked[name], name, n)
		end

		for _, text in ipairs(Sites.TEXTS) do
			local _, n = (file[2] .. "\n"):gsub(text:gsub("%.", "%%.") .. "[^%w_]", "")

			if n > 0 then
				sites[#sites + 1] = string.format("%s text %s x%d", file[1], text, n)
			end
		end
	end

	for _, applier in ipairs(appliers or Sites.APPLIERS) do
		local path, first = applier[1], applier[2]
		local name = first:match("^function ([%w_]+)") or first:match("^local function ([%w_]+)") or
			first:match("^local ([%w_]+)") or first:match("^(%S+)")
		local inside, seen = false, {}

		for line in ((text_of[path] or "") .. "\n"):gmatch("([^\n]*)\n") do
			if line == first then
				inside = true

				-- A definition of one line.
				if not line:find("[{)]$") then
					sites[#sites + 1] = string.format("%s code %s | %s", path, name, line)

					break
				end
			elseif inside and line:find("^%S") then
				break
			elseif inside and line ~= "" and (applier.all or telling(line)) and not seen[line] then
				seen[line] = true
				sites[#sites + 1] = string.format("%s code %s | %s", path, name, (line:gsub("^%s+", "")))
			end
		end

		if not inside then
			sites[#sites + 1] = string.format("%s code %s | not found", path, name)
		end
	end

	table.sort(sites)

	return sites
end

-- The 32-bit FNV-1a checksum of `text`, as eight hex digits.
local function checksum(text)
	local hash = bit.tobit(0x811c9dc5)

	for i = 1, #text do
		hash = bit.bxor(hash, text:byte(i))
		-- Times the prime 2^24 + 403, in two parts, as the product would not fit a double.
		hash = bit.tobit(hash * 403 + bit.lshift(hash, 24))
	end

	return bit.tohex(hash)
end

-- The sites of scan_texts with a definition's lines as one string: how many there are and their checksum. A
-- definition that was not found stays as it is.
function Sites.digest(sites)
	local digest, last, lines = {}, nil, nil

	local function close()
		if last then
			digest[#digest + 1] = string.format("%s %d lines %s", last, #lines, checksum(table.concat(lines, "\n")))
		end

		last, lines = nil, nil
	end

	for i = 1, #sites do
		local definition, line = sites[i]:match("^(%S+ code %S+) | (.*)$")

		if definition ~= last then
			close()
		end

		if not definition or line == "not found" then
			digest[#digest + 1] = sites[i]
		else
			last, lines = definition, lines or {}
			lines[#lines + 1] = line
		end
	end

	close()

	return digest
end

-- What the mod's rules (Renewals.SOURCES, OWN_HITS, OTHER_HITS) name, each once, sorted: the damage
-- profiles, the exceptions among them, and the profile flags, the talents', companions' and players' buffs and the
-- special rules with Sites.BUFFS and Sites.UNUSED.
function Sites.names(Renewals)
	local lists, seen = { profiles = {}, others = {} }, {}

	local function add(list, name)
		if name and not seen[name] then
			seen[name] = true
			list[#list + 1] = name
		end
	end

	local function add_rule(rule)
		add(lists.profiles, rule.except)
		add(lists.others, rule.talent)
		add(lists.others, rule.companion)
		add(lists.others, rule.special_rule)
		add(lists.others, rule.while_buff)
	end

	for _, source in ipairs(Renewals.SOURCES) do
		for name, rule in pairs(source[2]) do
			add(lists.profiles, name)
			add_rule(rule)
		end

		for flag, rule in pairs(source.flags or {}) do
			add(lists.others, flag)
			add_rule(rule)
		end

		for _, rules in pairs(source.types or {}) do
			for _, rule in ipairs(rules) do
				add_rule(rule)
			end
		end
	end

	for _, list in ipairs({ Renewals.OWN_HITS, Renewals.OTHER_HITS }) do
		for _, name in ipairs(list) do
			add(lists.profiles, name)
		end
	end

	for _, list in ipairs({ Sites.BUFFS, Sites.UNUSED }) do
		for _, name in ipairs(list) do
			add(lists.others, name)
		end
	end

	table.sort(lists.profiles)
	table.sort(lists.others)

	return lists.profiles, lists.others
end

local HEADER = [[
-- The game code behind the hits that restart a client's Time (s), as tools/hit_sites.lua finds it in
-- the game source (1.14.3): where it is, not what it says, with a checksum of the lines that matter.
-- test_audit.lua pins its scan to this list. A difference is a game patch that uses one of the damage
-- profiles or talents elsewhere or changes an applier: check the rules of HealthbarsRenewals.lua against it
-- (the tool prints the code of a game version with `code` after the folder), then write the list again:
--   luajit tests/Healthbars/tools/hit_sites.lua <game source> > tests/Healthbars/fixtures/hit_sites.lua
]]

-- The fixture's text for a list of strings.
function Sites.fixture(sites)
	local lines = { HEADER .. "\nreturn {" }

	for i = 1, #sites do
		lines[#lines + 1] = string.format("\t%q,", sites[i])
	end

	lines[#lines + 1] = "}"

	return table.concat(lines, "\n") .. "\n"
end

if arg and arg[0] and arg[0]:match("hit_sites%.lua$") and arg[1] then
	local root = arg[0]:gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]hit_sites%.lua$", "")

	root = root == "" and "" or root .. "/"
	-- The game's table.clear, which the mod file takes at load.
	table.clear = table.clear or require("table.clear")

	local Renewals = dofile(root .. "Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua")
	local files = dofile(root .. "tests/Healthbars/tools/renewal_sites.lua").files(arg[1])

	local sites = Sites.scan_texts(files, Sites.names(Renewals))

	io.stdout:setvbuf("full")
	io.write(arg[2] == "code" and table.concat(sites, "\n") .. "\n" or Sites.fixture(Sites.digest(sites)))
end

return Sites
