-- The buff audit, tools/audit_buffs.lua (regression test UT-17): its scan of the game's buff
-- template files, and the list of templates with a DoT keyword, a damage-taken stat or a rending
-- stat that the status engine does not track, each of which must be reviewed in
-- fixtures/audit_review.lua. Its live mode (dt-cli, in the game) runs here only against stand-ins,
-- for where it finds the status engine.
--
-- Increment 14: the renewal call sites of the timed templates (tools/renewal_sites.lua), the appliers
-- whose maxima the registry's silent points stand for, pinned to the game's (fixtures/renewal_sites.lua),
-- and the scan itself on texts of its own; and the hits that restart a client's Time (s) (tools/hit_sites.lua):
-- the uses of their damage profiles and their appliers' code (fixtures/hit_sites.lua).

local function audit(t)
	return dofile(t.root .. "tests/Healthbars/tools/audit_buffs.lua")
end

local function quote(text)
	return '"' .. text:gsub('"', '\\"') .. '"'
end

local function count(set)
	local n = 0

	for _ in pairs(set) do
		n = n + 1
	end

	return n
end

-- What the audit lists, by name: a set of categories.
local function listed(list)
	local by_name = {}

	for _, candidate in ipairs(list) do
		by_name[candidate.name] = by_name[candidate.name] or {}
		by_name[candidate.name][candidate.category] = true
	end

	return by_name
end

-- A game file's text, without its byte order mark and with LF line ends.
local function game_text(t, path)
	local file = assert(io.open(t.Env.game_source() .. path, "rb"))
	local text = file:read("*a"):gsub("^\239\187\191", ""):gsub("\r\n", "\n")

	file:close()

	return text
end

-- How often a Lua pattern matches in a text, a match counted at each position it starts at.
local function matches(text, pattern)
	local n, at = 0, 1

	while true do
		local found = text:find(pattern, at)

		if not found then
			return n
		end

		n, at = n + 1, found + 1
	end
end

-- How many definitions of `Class.name` a game file's text holds: an assignment (`Class.name =` or
-- `Class["name"] =`) or a function statement (`function Class.name(` or `function Class:name(`) at
-- the start of a line, indented or not (the decompiler indents a redefinition inside an `if`), or
-- after a `;`, with any spacing around the names. An alias of the class or rawset is not counted.
local function definitions(text, name)
	local class, method = name:match("^(.*)%.([^.]+)$")
	local c, m = class:gsub("%p", "%%%0"), method:gsub("%p", "%%%0")

	text = "\n" .. text

	return matches(text, "[\n;][ \t]*" .. c .. "%s*%.%s*" .. m .. "%s*=[^=]")
		+ matches(text, "[\n;][ \t]*" .. c .. "%s*%[%s*[\"']" .. m .. "[\"']%s*%]%s*=[^=]")
		+ matches(text, "[\n;][ \t]*function%s+" .. c .. "%s*[.:]%s*" .. m .. "%s*%(")
end

-- A function's definition in a game file's text (`Class.name = function (...)`), from its first line
-- to its `end` at column 0. It must be the file's only one: Lua runs the last definition, so another
-- one (definitions) would replace it unseen.
local function definition(t, text, name)
	local first = text:find("\n" .. name .. " = function (", 1, true)

	t.ok(first, name .. " is defined")
	t.eq(definitions(text, name), 1, name .. " is defined once")

	local last = text:find("\nend\n", first + 1, true)

	return text:sub(first + 1, last + 3)
end

return {
	{ "the scan reads template tables, copies and field assignments, keywords and stats only from their tables", function(t)
		local Audit = audit(t)
		local templates = {}

		Audit.scan_text("scripts/settings/buff/example_buff_templates.lua", table.concat({
			"local templates = {}",
			"templates.dot = {",
			"\tclass_name = \"interval_buff\",",
			"\tkeywords = {",
			"\t\tbuff_keywords.bleeding,",
			"\t},",
			"}",
			"templates.copy = table.clone(templates.dot)",
			"templates.copy.duration = 2",
			"templates.later = {",
			"\tclass_name = \"buff\",",
			"}",
			"templates.later.stat_buffs = {",
			"\t[stat_buffs.rending_multiplier] = 0.1,",
			"}",
			"templates.single = table.clone(templates.later)",
			"templates.single.stat_buffs[stat_buffs.damage_taken_multiplier] = 1.1",
			"local function helper()",
			"\treturn stat_buffs.damage_taken_modifier",
			"end",
			"templates.tester = {",
			"\tclass_name = \"buff\",",
			"\tcheck = function (template_data)",
			"\t\treturn has_keyword(buff_keywords.burning) and stat_buffs.damage_taken_modifier",
			"\tend,",
			"}",
			"templates[\"quoted\"] = {",
			"\tconditional_keywords = {",
			"\t\tbuff_keywords.toxin,",
			"\t},",
			"}",
			"templates.merged = table.merge({ duration = 1 }, templates.quoted)",
			"templates.tracked = {",
			"\tstat_buffs = {",
			"\t\t[buff_stat_buffs.damage_taken_modifier] = 0.15,",
			"\t},",
			"}",
			"return templates",
		}, "\r\n"), templates)
		Audit.finish(templates)

		t.eq(templates.dot.source, "scripts/settings/buff/example_buff_templates.lua:2")
		t.eq(templates.copy.base, "dot")
		t.eq(templates.later.source, "scripts/settings/buff/example_buff_templates.lua:10")
		t.same(templates.later.stats, { rending_multiplier = true })
		t.same(templates.tester.keywords, {}, "a keyword only tested in a function")
		t.same(templates.tester.stats, {}, "a stat outside a stat table")
		t.eq(templates.merged.base, "quoted")

		local lines = {}

		for _, candidate in ipairs(Audit.candidates(templates, { tracked = true })) do
			lines[#lines + 1] = candidate.category .. " " .. candidate.name .. " " .. candidate.why
		end

		t.same(lines, {
			"damage_taken single stat damage_taken_multiplier (via later)",
			"dot copy keyword bleeding (via dot)",
			"dot dot keyword bleeding",
			"dot merged keyword toxin (via quoted)",
			"dot quoted keyword toxin",
			"rending later stat rending_multiplier",
			"rending single stat rending_multiplier (via later)",
		})
	end },

	-- The live mode, as dt-cli runs the file in the game (Managers set, no arg): the live templates,
	-- and the engine from the world markers' Healthbars template, or else from Path R's runtime, which
	-- hands out the same function. Stand-ins: the templates, the HUD's world-marker element, and two
	-- engines that track different templates, so the result shows which one was asked.
	{ "the live mode takes the engine from the world markers' template, else from Path R's runtime", function(t)
		local BuffTemplates = {
			bleed = { keywords = { "bleeding" } },
			flames = { keywords = { "burning" } },
			brittle = { stat_buffs = { rending_multiplier = 0.1 } },
			plain = { stat_buffs = { max_health_modifier = 0.1 } },
		}

		local function engine(...)
			local names = { ... }

			return {
				tracked_templates = function(out)
					for i = 1, #names do
						out[names[i]] = true
					end

					return out
				end,
			}
		end

		local marker_engine, runtime_engine = engine("bleed", "flames"), engine("bleed")

		local function live(marker_templates, healthbars)
			local env = setmetatable({}, { __index = _G })
			local element = { _marker_templates = marker_templates }

			env._G = env
			env.Managers = {
				ui = {
					get_hud = function()
						return {
							element = function(_, name)
								return name == "HudElementWorldMarkers" and element or nil
							end,
						}
					end,
				},
			}
			env.get_mod = function(name)
				return name == "Healthbars" and healthbars or nil
			end
			env.require = function(path)
				return path == "scripts/settings/buff/buff_templates" and BuffTemplates or require(path)
			end

			local chunk = assert(loadfile(t.root .. "tests/Healthbars/tools/audit_buffs.lua"))

			setfenv(chunk, env)

			return chunk()
		end

		local function names(result)
			local list = {}

			for i, candidate in ipairs(result.candidates or {}) do
				list[i] = candidate[1] .. " " .. candidate[2]
			end

			return list
		end

		local function get_status_of(Status)
			return function()
				return Status, {}
			end
		end

		-- The world markers hold Healthbars' template: its engine, even with a runtime.
		local result = live({ custom_healthbar = { get_status = get_status_of(marker_engine) } },
			{ _hb_runtime = { get_status = get_status_of(runtime_engine) } })

		t.eq(result.error, nil)
		t.eq(result.templates, 4)
		t.eq(result.tracked, 2)
		t.same(names(result), { "rending brittle" })

		-- No Healthbars template in the world markers (Path R draws, or a Healthbars without the world
		-- markers): Path R's runtime's engine.
		result = live({}, { _hb_runtime = { get_status = get_status_of(runtime_engine) } })
		t.eq(result.error, nil)
		t.eq(result.tracked, 1)
		t.same(names(result), { "dot flames", "rending brittle" })

		-- Neither: an error, no candidates.
		for _, healthbars in ipairs({ {}, { _hb_runtime = {} }, false }) do
			result = live({}, healthbars or nil)
			t.ok(result.error and result.error:find("no Healthbars status engine", 1, true), tostring(result.error))
			t.eq(result.candidates, nil)
		end
	end },

	{ "the audit of the game's templates lists the known untracked sources and no tracked one (game source)", function(t)
		t.need_game_source()

		local Audit = audit(t)
		local templates, files = Audit.scan(t.Env.game_source())
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local tracked = Audit.tracked(engine.Status)
		local by_name = listed(Audit.candidates(templates, tracked))

		t.ok(files > 100, "files: " .. files)
		t.ok(count(templates) > 2000, "templates: " .. count(templates))
		-- The registry's 41 templates, Sanctification's holy among them since increment 13.
		t.eq(count(tracked), 41)
		t.ok(tracked.holy, "holy is tracked")

		for name in pairs(tracked) do
			t.eq(by_name[name], nil, name .. " is tracked and listed")
		end

		-- The scan sees what makes the tracked ones count.
		t.ok(templates.bleed.keywords.bleeding)
		t.ok(templates.flamer_assault.keywords.burning)
		t.ok(templates.rending_debuff.stats.rending_multiplier)
		t.ok(templates.ogryn_recieve_damage_taken_increase_debuff.stats.damage_taken_modifier)
		t.ok(templates.psyker_protectorate_spread_charged_chain_lightning_interval_improved.stats.damage_taken_multiplier)

		-- The sources the compatibility report (section 6) names as missing.
		for name, category in pairs({
			fire_burninating = "dot",
			flame_grenade_liquid_area = "dot",
			hordes_ailment_minion_bleed = "dot",
			hordes_ailment_infinite_minion_bleed = "dot",
			hordes_buff_bleeding_and_burning_on_melee_hit_ailment = "dot",
			hordes_buff_broker_self_propagating_toxin_debuff = "dot",
		}) do
			t.ok(by_name[name] and by_name[name][category], name .. " is not listed as " .. category)
		end
	end },

	{ "the audit runs as a script from the repository root (game source)", function(t)
		t.need_game_source()

		local command = table.concat({ quote(t.interpreter), quote(t.root .. "tests/Healthbars/tools/audit_buffs.lua"),
			quote(t.Env.game_source()) }, " ") .. " 2>&1 && echo EXIT_OK"

		-- cmd.exe drops the outer quotes of a command line that starts with one.
		if package.config:sub(1, 1) == "\\" then
			command = '"' .. command .. '"'
		end

		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")

		pipe:close()
		t.ok(output:find("EXIT_OK", 1, true), output)
		t.ok(output:find("\ndot\tflame_grenade_liquid_area\tscripts/settings/buff/[%w_/]+%.lua:%d+" ..
			"\tkeyword burning\n"), output)
		t.eq(output:find("\tholy\t", 1, true), nil, "holy, tracked since increment 13, is no candidate")
		t.ok(output:find("\naudit: files=%d+ templates=%d+ tracked=41 candidates=108 dot=27 damage_taken=66 " ..
			"rending=15\n"), output)
	end },

	{ "every candidate of the audit is reviewed, and every reviewed one is still a candidate (game source)", function(t)
		t.need_game_source()

		local Audit = audit(t)
		local templates = Audit.scan(t.Env.game_source())
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local review = dofile(t.root .. "tests/Healthbars/fixtures/audit_review.lua")
		local by_name = listed(Audit.candidates(templates, Audit.tracked(engine.Status)))
		local classes = {}

		for name, categories in pairs(by_name) do
			local reviewed = review[name]

			t.ok(reviewed, name .. " is a new candidate: review it in fixtures/audit_review.lua (or track it)")

			if reviewed then
				t.same(categories, { [reviewed[2]] = true }, name .. "'s category")
			end
		end

		for name, reviewed in pairs(review) do
			t.ok(by_name[name], name .. " is reviewed but no longer a candidate")
			t.ok(reviewed[1] >= 2 and reviewed[1] <= 5 and type(reviewed[3]) == "string" and #reviewed[3] > 0, name)
			classes[reviewed[1]] = (classes[reviewed[1]] or 0) + 1
		end

		t.eq(count(review), 108)
		t.same(classes, { [2] = 15, [3] = 1, [4] = 81, [5] = 11 })
	end },

	{ "the damage profiles, flags and talents whose hits renew a source, and the code that makes them, are the pinned ones (game source)",
		function(t)
		t.need_game_source()

		local Sites = dofile(t.root .. "tests/Healthbars/tools/hit_sites.lua")
		local files = dofile(t.root .. "tests/Healthbars/tools/renewal_sites.lua").files(t.Env.game_source())
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local profiles, others = Sites.names(engine.Renewals)
		local pinned = dofile(t.root .. "tests/Healthbars/fixtures/hit_sites.lua")

		-- The fixture names each profile where the game defines it.
		t.same(others, { "adamant_dog_applies_brittleness", "arc_ability_spread_target", "arc_grenade_spread_target",
			"arc_spread_target", "broker_passive_melee_apply_brittleness_stack",
			"broker_passive_ranged_apply_brittleness_stack", "count_as_ranged_attack",
			"cryptic_arc_grenade_gives_brittleness", "cryptic_discharge_shock", "cryptic_electrocution_applies_brittleness",
			"cryptic_overload_keystone_increase_damage_taken_debuff", "cryptic_servo_skull_order",
			"cryptic_servo_skull_temporary_buff", "dauntless_ability_whip_brittleness", "dauntless_buff_drone_brittleness",
			"dauntless_passive_burn_on_melee_hit", "dauntless_passive_first_target_hit_gets_burn", "force_staff_primary",
			"initial_pounce", "melee_power_bonus_on_bless", "ogryn_explosions_burn", "ogryn_pushing_applies_brittleness",
			"ogryn_ranged_stance_fire_shots", "power_maul_sticky_tick", "power_maul_stun", "powermaul_always_shock_hit",
			"powermaul_p3_shock_effect_long", "psyker_force_staff_quick_attack_bonus", "saw_heavy_smiter_ap",
			"saw_p1_coating_poison_bleed_plus_brittleness", "saw_p1_coating_poison_burn_plus_brittleness",
			"shotgun_p3_m1_ads_special", "shotgun_p3_m1_hip_special", "veteran_consecutive_hits_apply_rending",
			"veteran_crits_apply_rending" })
		t.eq(table.concat(Sites.digest(Sites.scan_texts(files, profiles, others)), "\n"), table.concat(pinned, "\n"),
			"the game's appliers changed; check the rules of HealthbarsRenewals.lua, then write " ..
			"fixtures/hit_sites.lua again")

		-- Each source is a template that something in the game applies, and every profile has a definition.
		for _, source in ipairs(engine.Renewals.SOURCES) do
			t.ok(engine.fixture.templates[source[1]], source[1])
		end

		local text, sources = table.concat(pinned, "\n"), {}

		for _, file in ipairs(files) do
			if file[1]:find("damage_profile_templates.lua", 1, true) then
				sources[#sources + 1] = file[2]
			end

			sources[file[1]] = file[2]
		end

		local definitions = "\n" .. table.concat(sources, "\n")

		local function definition(name)
			local clone_of = definitions:match("\ndamage_templates%." .. name .. " = table%.clone%(damage_templates%.([%w_]+)%)") or
				definitions:match("\nlocal " .. name .. " = table%.clone%(damage_templates%.([%w_]+)%)")

			return definitions:match("\ndamage_templates%." .. (clone_of or name) .. " = (%b{})") or
				definitions:match("\noverrides%." .. name .. " = (%b{})")
		end

		for _, profile in ipairs(profiles) do
			t.ok(definition(profile), profile)
		end

		-- What the rules read of a profile and an attacker, in the game's code; the tests' stand-ins have
		-- the same flags, and a profile of the rules without a stand-in has none.
		for _, name in ipairs(profiles) do
			local block, profile = definition(name), engine.damage_profiles[name] or {}

			for _, flag in ipairs({ "force_staff_primary", "skip_on_hit_proc", "weapon_special", "warp_slice",
				"count_as_ranged_attack", "initial_pounce" }) do
				-- As a field, as an override of a parent's, or set afterwards.
				t.eq(profile[flag] == true, (block:find("\n\t" .. flag .. " = true", 1, true) or
					block:find("{%s+\"" .. flag .. "\",%s+true,%s+}") or
					definitions:find("\n" .. name .. "." .. flag .. " = true", 1, true)) ~= nil, name .. "'s " .. flag)
			end
		end

		local config = sources["scripts/extension_systems/unit_data/player_husk_data_component_config.lua"]

		t.ok(config:match("\n\tweapon_action = (%b{})"):find("\"special_active_at_start\"", 1, true), "the special shell")
		t.ok(config:match("\n\tslot_primary = (%b{})"):find("\"num_special_charges\"", 1, true), "the special charges")

		t.ok(config:match("\n\tinventory = (%b{})"):find("\"wielded_slot\"", 1, true), "the weapon in hand")
		t.ok(config:match("\n\tslot_primary = (%b{})"):find("\"special_active\"", 1, true), "an active special")

		for _, role in ipairs({ "husk", "unit" }) do
			t.ok(sources["scripts/extension_systems/visual_loadout/player_" .. role .. "_visual_loadout_extension.lua"]
				:find("%.item_from_slot = function %(self, slot_name%)\n\tlocal slot = self%._equipment%[slot_name%]\n" ..
					"\tlocal item = slot and slot%.item\n\n\treturn item\n"), role .. "'s weapon")
			t.ok(sources["scripts/extension_systems/talent/player_" .. role .. "_talent_extension.lua"]
				:find("%.has_special_rule = function %(self, special_rule_name%)\n\tlocal active_special_rules = " ..
					"self%._active_special_rules\n\n\treturn active_special_rules%[special_rule_name%]\n"), role .. "'s special rules")
			t.ok(sources["scripts/extension_systems/talent/player_" .. role .. "_talent_extension.lua"]
				:find("%.buff_template_tier = function %(self, buff_template_name%)\n\treturn self%._buff_template_tiers%[" ..
					"buff_template_name%]\n"), role .. "'s talents")
		end

		-- The stacks at which the talents renew, and the chordclaw's stab.
		local settings = "scripts/settings/talent/talent_settings_"

		for _, case in ipairs({ { "dauntless", "dauntless_passive_burn_on_melee_hit", "max_stacks = 12" },
			{ "ogryn", "explosions_burn", "max_stacks = 8" }, { "ogryn", "combat_ability_1", "max_stacks = 16" },
			{ "cryptic", "servo_skull_shooting_base", "max_burn_stacks = 8" } }) do
			t.ok(sources[settings .. case[1] .. ".lua"]:match("\n\t\t" .. case[2] .. " = (%b{})"):find("\t" .. case[3] .. ",", 1,
				true), case[2])
		end

		-- The stacks at which the flamers and Purgatus renew: their maximum, at the lowest and the highest burn
		-- stat; nothing else changes it (calculate_lerp_values leaves the perks out).
		local burns = sources["scripts/settings/equipment/weapon_handling_templates/weapon_burninating_templates.lua"]
		local traits = sources["scripts/settings/equipment/weapon_templates/weapon_trait_templates/" ..
			"burninating_trait_templates.lua"]
		local tweaks = sources["scripts/extension_systems/weapon/utilities/weapon_tweak_templates.lua"]
		local lowest, highest = math.huge, 0

		for _, case in ipairs({ { "flamer_p1_m1", "flamer_p1_m1" }, { "flamer_pistol_p1_m1", "flamer_p1_m1" },
			{ "flamer_pistol_p1_m1_double", "flamer_p1_m1" }, { "forcestaff_p2_m1", "forcestaff_p2_m1" } }) do
			local basic, perfect = burns:match("\n\t" .. case[1] ..
				" = {.-max_stacks = {%s+lerp_basic = (%d+),%s+lerp_perfect = (%d+),")
			local max, min = traits:match("%." .. case[2] ..
				"_burninating_stat = {%s+{%s+\"max_stacks\",%s+{%s+max = ([%d%.]+),%s+min = ([%d%.]+),")

			lowest = math.min(lowest, math.ceil(basic + (perfect - basic) * min))
			highest = math.max(highest, math.ceil(basic + (perfect - basic) * max))
		end

		t.same({ lowest, highest }, { 8, 16 }, "the flamers' maxima")

		local _, perks = tweaks:match("\nWeaponTweakTemplates%.calculate_lerp_values = (.-)\nend\n"):gsub("perks", "")

		t.eq(perks, 1, "the perks are a parameter alone")

		-- The servo skull's order: a talent gives it for good, and a client knows the companions.
		t.ok(sources["scripts/settings/ability/archetype_talents/talents/cryptic_talents.lua"]
			:find("passive = {%s+buff_template_name = \"cryptic_servo_skull_order\","), "the servo skull's talent")
		t.ok(sources["scripts/extension_systems/companion_spawner/companion_spawner_extension.lua"]
			:find("%.companion_units = function %(self%)\n\treturn self%._spawned_units\n"), "the companions")
		t.ok(sources["scripts/extension_systems/unit_templates/minion_companion_servo_skull_unit_template.lua"]
			:match("\n\thusk_init = (.-)\n\tend,"):find(":register_spawned_companion_unit(unit)", 1, true),
			"a client's companions")
		t.ok(sources["scripts/extension_systems/buff/buff_extension_base.lua"]
			:find("%.current_stacks = function %(self, buff_name%)\n\tlocal buff_instance = self%._stacking_buffs%[buff_name%]" ..
				"\n\n\treturn buff_instance and buff_instance:stack_count%(%) or 0\n"), "a companion's buffs")

		-- The own player's buffs, asked for his stance and his blessed blade, and a teammate's, which a client does not
		-- know: his extension lacks the method by which the mod tells them apart.
		local buffs = "scripts/extension_systems/buff/"

		t.ok(sources[buffs .. "player_unit_buff_extension.lua"]:find("class(\"PlayerUnitBuffExtension\", " ..
			"\"BuffExtensionBase\")", 1, true), "the own player's buffs")
		t.ok(sources[buffs .. "buff_extension_base.lua"]:find("BuffExtensionBase.has_buff_using_buff_template = ", 1, true),
			"has_buff_using_buff_template")
		t.ok(sources[buffs .. "player_husk_buff_extension.lua"]:find("class(\"PlayerHuskBuffExtension\")", 1, true) and
			not sources[buffs .. "player_husk_buff_extension.lua"]:find("has_buff_using_buff_template", 1, true),
			"a teammate's buffs")
		t.ok(not sources["scripts/settings/buff/buff_settings.lua"]:match("network_synced_keywords = (%b{})")
			:find("ogryn_combat_ability_stance", 1, true), "a teammate's stance")

		-- The keywords by which the Skitarius's talent knows an electrocution, the arcs' among them.
		local electrocuted = {}

		for keyword in sources["scripts/settings/buff/buff_settings.lua"]
			:match("%[group_keywords%.electrocuted%] = (%b{})"):gmatch("%[buff_settings%.keywords%.([%w_]+)%] = true,") do
			electrocuted[#electrocuted + 1] = keyword
		end

		table.sort(electrocuted)
		t.same(electrocuted, { "electrocuted", "electrocuted_arc", "electrocuted_arc_ability", "electrocuted_arc_grenade",
			"electrocuted_chain_lightning", "electrocuted_shock_mine" })

		-- What begins a shot or swing for the Veteran's talent: these actions tell it. A melta's beam does not, whose
		-- hits all have the profile that the rule leaves out.
		local begins, beams = {}, {}

		for _, file in ipairs(files) do
			for event in file[2]:gmatch("add_proc_event%(proc_events%.(on_s[%w_]+),") do
				if event == "on_shoot" or event == "on_sweep_start" then
					begins[#begins + 1] = event .. " " .. file[1]:match("([%w_]+)%.lua$")
				end
			end

			if file[1]:find("/weapon_templates/", 1, true) then
				for beam in file[2]:gmatch("beam_template = BeamTemplates%.([%w_]+)") do
					beams[#beams + 1] = sources["scripts/settings/projectile/beam_templates.lua"]
						:match("\nbeam_templates%." .. beam .. " = (%b{})"):match("damage_profile = DamageProfileTemplates%.([%w_]+)")
				end
			end
		end

		table.sort(begins)
		t.same(begins, { "on_shoot action_shoot_flamer_gas", "on_shoot action_shoot_flamer_gas_burst",
			"on_shoot action_shoot_hit_scan", "on_shoot action_shoot_pellets", "on_sweep_start action_sweep" })
		t.same(beams, { "default_meltagun_secondary", "default_meltagun_secondary" }, "the melta's beams")

		-- A push and an arc renew without an on_hit proc (NO_PROC), which each of their profiles has all the same.
		local made = {}

		for _, file in ipairs(files) do
			for _, pattern in ipairs({ "er_damage_profile = DamageProfileTemplates%.([%w_]+)",
				"damage_profile = DamageProfileTemplates%.([%w_]+),%s+damage_type = damage_types%.arc_chain" }) do
				for name in file[2]:gmatch(pattern) do
					made[name] = true
				end
			end
		end

		t.ok(made.light_push and made.ogryn_push and made.arc_rifle_arc_chain_lightning_link_damage and
			made.force_field_chain_jump_damage, "the pushes and arcs")

		for name in pairs(made) do
			t.eq(t.ok(definition(name), name):find("skip_on_hit_proc", 1, true) or
				definitions:find("\n" .. name .. ".skip_on_hit_proc", 1, true), nil, name)
		end

		t.ok(definitions:match("\ndamage_templates%.chordclaw_stab_bleed = (%b{})")
			:find("on_damage_dealt = {%s+bleed_long = 6,"), "the stab's own buff")

		t.ok(not text:find("not found", 1, true), "an applier is gone")
		t.eq(#engine.logs, 0)
	end },

	-- The offline bench has damage profiles of its own (scripts/bench/healthbars/bench.lua): one it lacks turns a
	-- rule off in the client recordings with no more than a log line.
	{ "the offline bench's damage profiles are the rules' ones, with the flags of the tests' stand-ins", function(t)
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local file = assert(io.open(t.root .. "scripts/bench/healthbars/bench.lua", "rb"))
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		local first = text:find("\nlocal DAMAGE_PROFILES = {}\n", 1, true)
		local last = first and text:find("\npackage.preload[\"scripts/settings/damage/damage_profile_templates\"]", first, true)

		t.ok(last, "the bench's profiles")

		local bench = assert(loadstring(text:sub(first, last) .. "return DAMAGE_PROFILES"))()
		local Sites = dofile(t.root .. "tests/Healthbars/tools/hit_sites.lua")

		for _, name in ipairs((Sites.names(engine.Renewals))) do
			t.same(bench[name], engine.damage_profiles[name], name)
		end
	end },

	-- Every blessing that applies a source, its stacks by tier and its hits, by the game's own trait, buff
	-- templates and functions (tools/blessings.lua, a process of its own).
	{ "the blessings that renew a source are the pinned ones, and their rules take the hits the game takes (game source)",
		function(t)
		t.need_game_source()

		local command = table.concat({ quote(t.interpreter), quote(t.root .. "tests/Healthbars/tools/blessings.lua"),
			quote(t.Env.game_source()) }, " ") .. " 2>&1"

		-- cmd.exe drops the outer quotes of a command line that starts with one.
		if package.config:sub(1, 1) == "\\" then
			command = '"' .. command .. '"'
		end

		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")

		pipe:close()

		local chunk = loadstring(output, "=blessings")

		t.ok(chunk, output)

		local pinned = dofile(t.root .. "tests/Healthbars/fixtures/blessings.lua")

		t.eq(table.concat(chunk(), "\n"), table.concat(pinned, "\n"), "the game's blessings or the mod's rules for them " ..
			"changed; check BLESSING_HITS in HealthbarsRenewals.lua, then write fixtures/blessings.lua again")

		-- The list is of blessings alone: no hit on which the game and the mod differ, no file that did not load.
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local sources, seen = {}, {}

		for _, line in ipairs(pinned) do
			local source, blessing = line:match("^([%w_]+) (weapon_trait_[%w_]+) at %d+/%d+/%d+/%d+$")

			t.ok(source, line)
			sources[source] = (sources[source] or 0) + 1
			seen[blessing] = true
		end

		t.same(sources, { flamer_assault = 6, warp_fire = 4, increase_damage_received_while_staggered = 11,
			increase_impact_received_while_staggered = 10, rending_debuff = 26, rending_burn_debuff = 4 })

		for blessing in pairs(engine.Renewals.BLESSING_HITS) do
			t.ok(seen[blessing], blessing .. " applies no source")
		end
	end },

	{ "the scan of the hits' appliers on texts of its own", function(t)
		local Sites = dofile(t.root .. "tests/Healthbars/tools/hit_sites.lua")
		local files = {
			{ "a.lua", "templates.one = {\n\tmax_stacks = 2,\n\tsfx = nil,\n\tproc = {\n\t\tmax_stacks = 2,\n\t},\n}\n" ..
				"templates.two = {\n\tmax_stacks = 9,\n}\n" },
			{ "b.lua", "x.damage_profile = P.shot_dmg\ny = P.shot_dmg_2\nz = \"shot_dmg\"\nlocal most = s.max_stacks\n" ..
				"local list = {\n\tpowermaul = true,\n}\n" },
			{ "c.lua", "a = attack_types.arc\nb = attack_types.arcs\nc = { attack_types.push, attack_types.arc }" },
			{ "scripts/settings/sound/a.lua", "shot_dmg = 1\n" },
		}

		t.same(Sites.scan_texts(files, { "shot_dmg" }, { "powermaul" }, { { "a.lua", "templates.one = {" },
			{ "a.lua", "templates.three = {" }, { "b.lua", "local most = s.max_stacks" }, { "b.lua", "local list = {", all = true } }), {
			"a.lua code templates.one | max_stacks = 2,",
			"a.lua code templates.one | max_stacks = 2,",
			"a.lua code templates.one | proc = {",
			"a.lua code templates.three | not found",
			"b.lua code list | powermaul = true,",
			"b.lua code most | local most = s.max_stacks",
			"b.lua name powermaul x1",
			"b.lua profile shot_dmg x2",
			"c.lua text attack_types.arc x2",
			"c.lua text attack_types.push x1",
		})
	end },

	{ "the list of the hits' appliers holds a checksum of a definition's lines, and one changed line changes it", function(t)
		local Sites = dofile(t.root .. "tests/Healthbars/tools/hit_sites.lua")

		-- FNV-1a's published values for "a" and "foobar".
		t.same(Sites.digest({ "a.lua code one | a", "a.lua code two | foobar" }),
			{ "a.lua code one 1 lines e40c292c", "a.lua code two 1 lines bf9cf968" })

		local sites = { "a.lua code f | if x then", "a.lua code f | return", "a.lua code g | not found", "a.lua code h | return",
			"a.lua name f x2", "b.lua code f | return" }
		local digest = Sites.digest(sites)

		t.eq(#digest, 5)
		t.ok(digest[1]:find("^a%.lua code f 2 lines %x%x%x%x%x%x%x%x$"), digest[1])
		t.eq(digest[2], "a.lua code g | not found")
		t.eq(digest[4], "a.lua name f x2")
		t.eq(digest[3]:match("%x+$"), digest[5]:match("%x+$"), "the same line")

		sites[1] = "a.lua code f | if y then"

		local changed = Sites.digest(sites)

		t.ok(changed[1] ~= digest[1], "a changed line")

		for i = 2, 5 do
			t.eq(changed[i], digest[i])
		end

		-- The fixture has a checksum for every definition and none of its lines.
		for _, site in ipairs(dofile(t.root .. "tests/Healthbars/fixtures/hit_sites.lua")) do
			t.ok(not site:find(" code ", 1, true) or site:find("^%S+ code %S+ %d+ lines %x%x%x%x%x%x%x%x$"), site)
		end
	end },

	-- Increment 14: the appliers that renew a timed template without telling a client (UT-12).
	{ "the game's renewal call sites of the timed templates are the pinned ones (game source)", function(t)
		t.need_game_source()

		local Sites = dofile(t.root .. "tests/Healthbars/tools/renewal_sites.lua")
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local names = Sites.names(engine.Status.DEFAULT_REGISTRY)
		local sites = Sites.scan(t.Env.game_source(), names)
		local pinned = dofile(t.root .. "tests/Healthbars/fixtures/renewal_sites.lua")
		local count_of = {}
		local differences = {}

		-- Every DoT's templates and every timed debuff's, Brittleness's nine among them.
		t.eq(#names, 22)

		for _, site in ipairs(sites) do
			count_of[site] = (count_of[site] or 0) + 1
		end

		for _, site in ipairs(pinned) do
			count_of[site] = (count_of[site] or 0) - 1
		end

		for site, n in pairs(count_of) do
			if n ~= 0 then
				differences[#differences + 1] = (n > 0 and "new: " or "gone: ") .. site
			end
		end

		table.sort(differences)
		t.eq(#differences, 0, "the game's renewal sites changed; check them against the rules of HealthbarsRenewals.lua (a " ..
			"rule's from and to, a new applier's rule), and a source with hits that is renewed below its cap also against " ..
			"silent_at (HealthbarsStatus.lua), as a hit below that is not read, then write fixtures/renewal_sites.lua again:\n" .. table.concat(differences, "\n"))

		-- The sites behind the maxima below a cap: the combat sword p2's special at 1, the flamers'
		-- renewals and their burns' start up to 0.3 s and 0.5 s ahead, the Hive Scum spread from 2.
		for _, site in ipairs({
			"scripts/settings/buff/weapon_buff_templates.lua max rending_debuff_medium 1",
			"scripts/extension_systems/weapon/actions/action_shoot_flamer_gas.lua local local max_stacks = self._dot_max_stacks",
			"scripts/extension_systems/weapon/actions/action_shoot_flamer_gas_burst.lua local local max_stacks = " ..
				"self._dot_max_stacks",
			"scripts/settings/buff/archetype_buff_templates/broker_buff_templates.lua refresh " ..
				"templates.broker_passive_toxin_spread_on_kills.proc_func | elseif max_stacks_to_add <= current_stacks then",
			"scripts/settings/buff/weapon_traits_buff_templates/base_weapon_trait_buff_templates.lua max warp_fire 6",
		}) do
			t.ok(count_of[site] ~= nil, "a pinned site: " .. site)
		end

		for _, game_file in ipairs({ "scripts/extension_systems/weapon/actions/action_shoot_flamer_gas.lua",
			"scripts/extension_systems/weapon/actions/action_shoot_flamer_gas_burst.lua" }) do
			local file = assert(io.open(t.Env.game_source() .. game_file, "rb"))
			local text = file:read("*a")

			file:close()
			t.ok(text:find("local start_time_with_offset = t + math.random() * 0.", 1, true), game_file ..
				": the burn's start offset")
		end
	end },

	-- Increment 14: what Time (s) reads in place of the game's buff methods (HealthbarsStatus.lua's
	-- read_time), pinned as the game has them. A patch that changes one of them fails here: check what
	-- read_time computes from the buff's fields against the new code, then pin it again.
	{ "the game's Buff.duration, Buff.duration_progress and IntervalBuff.duration are the ones Time (s) computes from the fields (game source)",
		function(t)
		t.need_game_source()

		local buff = game_text(t, "scripts/extension_systems/buff/buffs/buff.lua")
		local interval_buff = game_text(t, "scripts/extension_systems/buff/buffs/interval_buff.lua")
		local classes = game_text(t, "scripts/settings/buff/buff_classes.lua")

		-- buff.lua:579-596: the template's duration (times the stacks with duration_per_stack, which
		-- read_time leaves to the method), plus _template_data.extra_duration.
		t.eq(definition(t, buff, "Buff.duration"), table.concat({
			"Buff.duration = function (self)",
			"\tlocal template = self._template",
			"\tlocal duration = template.duration",
			"",
			"\tif duration and template.duration_per_stack then",
			"\t\tlocal stack_count = self:stack_count()",
			"",
			"\t\tduration = duration * stack_count",
			"\tend",
			"",
			"\tlocal extra_duration = self._template_data.extra_duration",
			"",
			"\tif extra_duration then",
			"\t\tduration = (duration or 0) + extra_duration",
			"\tend",
			"",
			"\treturn duration",
			"end",
		}, "\n"))
		-- buff.lua:637-648: _duration_progress, unless the template has duration_func or
		-- inverse_duration_progress (both left to the method).
		t.eq(definition(t, buff, "Buff.duration_progress"), table.concat({
			"Buff.duration_progress = function (self)",
			"\tlocal template = self._template",
			"\tlocal inverse_duration_progress = template.inverse_duration_progress",
			"\tlocal duration_progress = self._duration_progress",
			"\tlocal custom_duration_func = template.duration_func",
			"",
			"\tif custom_duration_func then",
			"\t\tduration_progress = custom_duration_func(self._template_data, self._template_context)",
			"\tend",
			"",
			"\treturn inverse_duration_progress and 1 - duration_progress or duration_progress",
			"end",
		}, "\n"))
		-- interval_buff.lua:50-54: Buff.duration times the burning-duration multiplier.
		t.eq(definition(t, interval_buff, "IntervalBuff.duration"), table.concat({
			"IntervalBuff.duration = function (self)",
			"\tlocal base_duration = IntervalBuff.super.duration(self)",
			"",
			"\treturn base_duration and base_duration * self._duration_bonus_multiplier or nil",
			"end",
		}, "\n"))
		-- IntervalBuff inherits Buff's duration_progress, and the class names read_time keys on are
		-- those classes (buff_extension_base.lua:520-521 takes the class by the template's class_name).
		t.ok(interval_buff:find('\nlocal IntervalBuff = class("IntervalBuff", "Buff")\n', 1, true), "IntervalBuff is a Buff")
		t.eq(interval_buff:find("IntervalBuff.duration_progress", 1, true), nil, "IntervalBuff's own duration_progress")
		t.eq(definitions(interval_buff, "IntervalBuff.duration_progress"), 0, "IntervalBuff defines no duration_progress")
		t.ok(classes:find('\n\tbuff = _require_buff_class("buff"),\n', 1, true), "class_name buff")
		t.ok(classes:find('\n\tinterval_buff = _require_buff_class("interval_buff"),\n', 1, true),
			"class_name interval_buff")
	end },

	-- What HealthbarsCore.lua's gameplay_time reads in place of TimeManager.time("gameplay"): the
	-- gameplay timer's _t, as Managers.time keeps it in _timers. Pinned as the game has it: the time
	-- manager keeps its timers by name in _timers (init, register_timer) and drops one with
	-- unregister_timer, has_timer tests that table, time is the timer's time(), and Timer.time is its
	-- _t. So _timers.gameplay._t is the number time("gameplay") gives whenever has_timer("gameplay")
	-- holds, and nothing once the timer is gone. A patch that changes one of them fails here: check
	-- gameplay_time against the new code, then pin it again.
	{ "the game's TimeManager keeps its timers by name in _timers and Timer.time returns _t, which the gameplay clock reads (game source)",
		function(t)
		t.need_game_source()

		local manager = game_text(t, "scripts/foundation/managers/time/time_manager.lua")
		local timer = game_text(t, "scripts/foundation/managers/time/timer.lua")

		-- time_manager.lua:3, 6-15: the timers are the timer.lua class's, by name, the main one from the
		-- start.
		t.ok(manager:find('\nlocal Timer = require("scripts/foundation/managers/time/timer")\n', 1, true),
			"the timers are timer.lua's")
		t.eq(definition(t, manager, "TimeManager.init"), table.concat({
			"TimeManager.init = function (self, dt)",
			"\tself._timers = {",
			"\t\tmain = Timer:new(\"main\", nil, 0, dt),",
			"\t}",
			"\tself._dt_stack = {}",
			"\tself._dt_stack_max_size = 10",
			"\tself._dt_stack_index = self._dt_stack_max_size",
			"\tself._mean_dt = 0",
			"\tself._dt = dt",
			"end",
		}, "\n"))
		-- :17-25: a timer registered under its name.
		t.eq(definition(t, manager, "TimeManager.register_timer"), table.concat({
			"TimeManager.register_timer = function (self, name, parent_name, start_time)",
			"\tlocal timers = self._timers",
			"\tlocal parent_timer = timers[parent_name]",
			"\tlocal new_timer = Timer:new(name, parent_timer, start_time, self._dt)",
			"",
			"\tparent_timer:add_child(new_timer)",
			"",
			"\ttimers[name] = new_timer",
			"end",
		}, "\n"))
		-- :27-38: and dropped by unregister_timer, so no timer of an earlier session is read.
		t.eq(definition(t, manager, "TimeManager.unregister_timer"), table.concat({
			"TimeManager.unregister_timer = function (self, name)",
			"\tlocal timer = self._timers[name]",
			"\tlocal parent = timer:parent()",
			"",
			"\tif parent then",
			"\t\tparent:remove_child(timer)",
			"\tend",
			"",
			"\ttimer:destroy()",
			"",
			"\tself._timers[name] = nil",
			"end",
		}, "\n"))
		-- :40-42: has_timer tests that table.
		t.eq(definition(t, manager, "TimeManager.has_timer"), table.concat({
			"TimeManager.has_timer = function (self, name)",
			"\treturn self._timers[name] and true or false",
			"end",
		}, "\n"))
		-- :82-84: time is the timer's time().
		t.eq(definition(t, manager, "TimeManager.time"), table.concat({
			"TimeManager.time = function (self, name)",
			"\treturn self._timers[name]:time()",
			"end",
		}, "\n"))
		-- timer.lua:37-39: Timer.time is _t.
		t.eq(definition(t, timer, "Timer.time"), table.concat({
			"Timer.time = function (self)",
			"\treturn self._t",
			"end",
		}, "\n"))
	end },

	{ "the renewal call sites' scan: refresh calls, procs' maxima, named templates, local and talent maxima", function(t)
		local Sites = dofile(t.root .. "tests/Healthbars/tools/renewal_sites.lua")
		local files = {
			{ "scripts/settings/buff/example_buff_templates.lua", table.concat({
				"local talent_settings = TalentSettings.example",
				"local local_max_stacks = 3",
				"local templates = {}",
				"templates.burner = {",
				"\ttarget_buff_data = {",
				"\t\tinternal_buff_name = \"flamer_assault\",",
				"\t\tmax_stacks = 6,",
				"\t},",
				"\tproc_func = function (params, template_data, template_context, t)",
				"\t\tlocal max_stacks = talent_settings.example_burn.max_stacks",
				"\t\tif current_stacks < max_stacks then",
				"\t\t\tbuff_extension:add_internally_controlled_buff(\"flamer_assault\", t)",
				"\t\telseif current_stacks == max_stacks then",
				"\t\t\tbuff_extension:refresh_duration_of_stacking_buff(\"flamer_assault\", t)",
				"\t\tend",
				"\tend,",
				"}",
				"templates.other = { max_stacks = 1 }",
				"return templates",
			}, "\n") },
			{ "scripts/settings/talent/talent_settings_example.lua", table.concat({
				"local talent_settings = {",
				"\texample_burn = {",
				"\t\tmax_stacks = 4,",
				"\t},",
				"}",
				"return talent_settings",
			}, "\n") },
		}

		local sites = Sites.scan_texts(files, { "flamer_assault" })

		t.same(sites, {
			"scripts/settings/buff/example_buff_templates.lua local local local_max_stacks = 3",
			"scripts/settings/buff/example_buff_templates.lua local local max_stacks = talent_settings.example_burn.max_stacks",
			"scripts/settings/buff/example_buff_templates.lua max flamer_assault 6",
			"scripts/settings/buff/example_buff_templates.lua name flamer_assault x3",
			"scripts/settings/buff/example_buff_templates.lua refresh templates.burner.proc_func | elseif current_stacks == " ..
				"max_stacks then",
			"scripts/settings/buff/example_buff_templates.lua talent example_burn.max_stacks = 4",
		})
		t.same(Sites.names({ { id = "a", category = "dot", sources = { { "b" }, { "a" } } },
			{ id = "c", category = "debuff", sources = { { "c" } } }, { id = "d", category = "debuff", time = "window",
			sources = { { "d" } } } }), { "a", "b", "d" })
	end },
}
