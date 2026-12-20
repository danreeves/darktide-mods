-- The status indicators (DoTs and debuffs on the marker and on the boss bars) against an oracle: the
-- marker file of ddf28d8, the last one before increment 6 moved the indicators into their own
-- modules (fixtures/legacy/HealthbarMarker_ddf28d8.lua, byte for byte
-- `git show ddf28d8:Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`; it is ddf28d8 =
-- 26.10.24 + #352 + increments 1-5 + R1). support/status_parity.lua runs it and the current side
-- side by side on one buff extension and compares both after every frame; see there for the frame,
-- the schedules and what is compared. The current side's marker is 998ccc2's marker file, frozen
-- (fixtures/legacy/HealthbarMarker_998ccc2.lua), which runs the mod's status engine and layout; its
-- boss bars are the mod's own HealthbarsCore.lua. support/status_scenarios.lua has the scenarios
-- and support/status_mutants.lua the planted defects that the scenarios must catch.
--
-- The seeded runs (group R) run 40 seeds of 600 frames; HB_PARITY_SEEDS=600 runs 600, as each
-- increment-6 commit from 6d on does before it is made.

local ORACLE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
-- Length and FNV-1a hash of the oracle's text with LF line ends.
local ORACLE_LENGTH, ORACLE_HASH = 90340, "06e0c647"
-- The current side's marker: 998ccc2's HealthbarMarker.lua, the last one with the world-marker
-- template, frozen as the overhead oracle of every test (byte for byte
-- `git show 998ccc2:Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`). The current side's
-- boss bars run the mod's own file (support/status_parity.lua). Pinned as the oracle is.
local FROZEN_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
local FROZEN_LENGTH, FROZEN_HASH = 61993, "4156d874"

-- Every buff template name the oracle's indicators read (its lists in HealthbarMarker.lua 909-1000
-- and DEBUFF_DEFS), and the two stat names among them that no template has.
local TRACKED = {
	"bleed", "bleed_long", "flamer_assault", "phosphor_burn", "warp_fire", "neurotoxin_interval_buff",
	"neurotoxin_interval_buff2", "neurotoxin_interval_buff3", "exploding_toxin_interval_buff", "rending_debuff",
	"rending_debuff_medium", "rending_burn_debuff", "phosphor_rending_debuff", "shotgun_special_rending_debuff",
	"saw_rending_debuff", "hordes_buff_grenade_explosion_applies_rending_debuff_effect",
	"ogryn_recieve_damage_taken_increase_debuff", "increase_damage_taken",
	"broker_passive_toxin_infected_enemies_take_increased_damage_debuff",
	"hordes_buff_broker_flash_grenade_increase_damage_taken_effect", "cryptic_servo_skull_debuff",
	"ogryn_taunt_increased_damage_taken_buff", "adamant_drone_enemy_debuff", "psyker_discharge_damage_debuff",
	"zealot_bled_enemies_take_more_damage_effect", "cryptic_overload_keystone_increase_damage_taken_debuff",
	"veteran_improved_tag_debuff", "psyker_protectorate_spread_chain_lightning_interval_improved",
	"psyker_protectorate_spread_charged_chain_lightning_interval_improved", "psyker_heavy_swings_shock_improved",
	"ogryn_staggering_damage_taken_increase", "adamant_staggering_enemies_take_more_damage",
	"increase_damage_received_while_staggered", "increase_impact_received_while_staggered",
	"psyker_force_staff_quick_attack_debuff",
}
local STAT_NAMES = { "damage_vs_staggered", "impact_modifier" }
-- The templates increment 7 added to the indicators, which the oracle reads only through its
-- intended corrections (support/oracle_corrections.lua).
local NEW_7 = { "adamant_whistle_electrocution", "hordes_buff_increase_next_hit_damage",
	"dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "broker_passive_ranged_apply_brittleness_stack",
	"broker_passive_melee_apply_brittleness_stack" }

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local function fixture(t, name)
	return dofile(t.root .. "tests/Healthbars/fixtures/" .. name .. ".lua")
end

local function new_fake(t, options)
	options = options or {}
	options.templates = fixture(t, "buff_templates").templates

	return support(t, "fake_buff_extension").new(options)
end

local function hash(text)
	local h = bit.tobit(2166136261)

	for i = 1, #text do
		h = bit.bxor(h, text:byte(i))
		h = bit.tobit(bit.lshift(h, 24) + h * 403)
	end

	return bit.tohex(h)
end

-- Runs every scenario of a group; fails at the first difference. Returns the frames that showed
-- an indicator, the frames in which a boss widget took the reduced check (the oracle left
-- indicators out) and those of them in which the current boss widget held an indicator that draws
-- nothing (a numbers-only DoT without a value), per scenario name.
local function run_all(t, scenarios)
	local Parity = support(t, "status_parity")
	local shown, overflow, blank = {}, {}, {}

	t.ok(#scenarios > 0, "no scenarios")

	for i = 1, #scenarios do
		local problem, pair = Parity.run(t, scenarios[i])

		if problem then
			t.fail(problem)
		end

		local name = scenarios[i].name .. (scenarios[i].seed and " " .. scenarios[i].seed or "")

		shown[name], overflow[name], blank[name] = pair.shown_frames, pair.boss_overflow_frames,
			pair.boss_overflow_blank_frames
	end

	return shown, overflow, blank
end

local function scenarios_of(t)
	return support(t, "status_scenarios").load(t)
end

-- Every scenario shows an indicator in some frame, except those named in `empty`. A call passes
-- run_all's first result alone, in parentheses: its second (the overflow counts, one for every
-- scenario) would become `empty` and exempt them all.
local function all_shown(t, shown, empty)
	for name, frames in pairs(shown) do
		if not (empty and empty[name]) then
			t.ok(frames > 0, name .. " never showed an indicator")
		end
	end
end

return {
	{ "the oracle is ddf28d8's HealthbarMarker.lua", function(t)
		local text = support(t, "status_mutants").text(t, ORACLE_PATH)

		t.eq(#text, ORACLE_LENGTH, "length")
		t.eq(hash(text), ORACLE_HASH, "FNV-1a hash")
	end },

	{ "the current side's marker is 998ccc2's HealthbarMarker.lua, also the driver's by default", function(t)
		local Parity = support(t, "status_parity")
		local text = support(t, "status_mutants").text(t, FROZEN_PATH)
		local d = support(t, "marker_driver").new(t)

		t.eq(#text, FROZEN_LENGTH, "length")
		t.eq(hash(text), FROZEN_HASH, "FNV-1a hash")
		t.eq(Parity.FROZEN_PATH, FROZEN_PATH, "the pair's current marker")
		t.eq(d.template_path, FROZEN_PATH, "the driver's marker")
		t.eq(d.boss_path, Parity.LIVE_PATH, "the driver's boss bars: the mod's")
	end },

	{ "the icon and colour fixture is what Healthbars.lua builds", function(t)
		local colors = fixture(t, "status_colors")
		local options = { false, "warpfire_color_option_one", "warpfire_color_option_two", "warpfire_color_option_three",
			"warpfire_color_option_four", "warpfire_color_option_five", "not_an_option" }
		local sanctification_options = { false, "sanctification_color_option_one", "sanctification_color_option_two",
			"sanctification_color_option_three", "not_an_option" }

		local function check(warpfire, sanctification)
			local env = t.Env.new({ settings = { warpfire_color_option = warpfire or nil,
				sanctification_color_option = sanctification or nil } })
			local label = tostring(warpfire) .. ", " .. tostring(sanctification)

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
			env:load("Healthbars/scripts/mods/Healthbars/Healthbars.lua")
			t.same(env.mod.textures, colors.textures, "mod.textures")
			t.same(env.mod.colors, colors.colors(warpfire or nil, sanctification or nil), "mod.colors with " .. label)
		end

		for _, option in ipairs(options) do
			check(option, false)
		end

		for _, option in ipairs(sanctification_options) do
			check(false, option)
			check("warpfire_color_option_one", option)
		end

		-- Each option is its own colour: the fixture's three differ.
		local seen = {}

		for _, option in ipairs(sanctification_options) do
			if option and option ~= "not_an_option" then
				local color = colors.colors(nil, option).sanctification
				local key = table.concat(color, ",")

				t.eq(seen[key], nil, option)
				seen[key] = true
			end
		end
	end },

	{ "the buff template fixture holds every template the oracle reads", function(t)
		local templates = fixture(t, "buff_templates").templates
		local oracle = support(t, "status_mutants").text(t, ORACLE_PATH)
		local count = 0

		for _, name in ipairs(TRACKED) do
			local template = templates[name]

			t.ok(oracle:find('"' .. name .. '"', 1, true), name .. " is not in the oracle")
			t.ok(template, name .. " is not in the fixture")
			t.eq(template.name, name)
			t.ok(template.max_stacks, name .. " has no max_stacks")
			t.ok(not template.synthetic, name)
			count = count + 1
		end

		t.eq(count, 35)

		local corrected = support(t, "oracle_corrections").text(t)

		for _, name in ipairs(NEW_7) do
			local template = templates[name]

			t.eq(oracle:find('"' .. name .. '"', 1, true), nil, name .. " is in ddf28d8's oracle")
			t.ok(corrected:find('"' .. name .. '"', 1, true), name .. " is not in the corrected oracle")
			t.ok(template and template.name == name and template.max_stacks and not template.synthetic, name)
		end

		for _, name in ipairs(STAT_NAMES) do
			t.ok(oracle:find('"' .. name .. '"', 1, true), name .. " is not in the oracle")
			t.eq(templates[name], nil, name .. " is a stat name, not a template")
		end

		for name, template in pairs(templates) do
			t.eq(type(template.class_name), "string", name .. ".class_name")
			t.ok(template.synthetic or type(template.source) == "string", name .. " has no source")

			if template.max_stacks_cap then
				t.ok(template.max_stacks and template.max_stacks_cap <= template.max_stacks, name .. ".max_stacks_cap")
			end

			if template.duration then
				t.ok(template.duration > 0, name .. ".duration")
			end
		end
	end },

	{ "the buff template fixture cites the game's lines (game source)", function(t)
		t.need_game_source()

		local source = t.Env.game_source()
		local templates = fixture(t, "buff_templates").templates

		for name, template in pairs(templates) do
			if not template.synthetic then
				local path, line = template.source:match("^(.-):(%d+)$")
				local file = assert(io.open(source .. path, "rb"), path)
				local n, text = 0, nil

				for l in file:lines() do
					n = n + 1

					if n == tonumber(line) then
						text = l

						break
					end
				end

				file:close()
				t.ok(text and text:find("templates." .. name .. " = ", 1, true) == 1,
					string.format("%s: line %s is %q", template.source, line, tostring(text)))
			end
		end
	end },

	{ "the fake buff extension stacks, caps, refreshes and removes like a minion's", function(t)
		local fake = new_fake(t)

		-- A stacking template: one instance, a stack per application up to max_stacks_cap, the start
		-- time refreshed.
		fake:add("bleed", 1, 20)
		t.eq(#fake._buffs, 1)
		t.eq(fake:current_stacks("bleed"), 16)
		t.eq(fake._buffs[1]._template_context.stack_count, 16)
		t.eq(fake._buffs[1]._start_time, 1)
		t.eq(fake._buffs[1]:start_time(), 1)

		-- No cap: stacks count past max_stacks.
		fake:add("increase_damage_taken", 1, 11)
		t.eq(fake:current_stacks("increase_damage_taken"), 11)

		-- At the cap an application only refreshes the start time.
		fake:add("bleed", 1.2)
		t.eq(fake:current_stacks("bleed"), 16)
		t.eq(fake._buffs[1]._start_time, 1.2)

		-- Progress from the start time; a finished buff is removed.
		fake:update(1.95)
		t.near(fake:buff_duration_progress("bleed"), 0.5, 1e-12)
		t.near(fake._buffs[1]._duration_progress, 0.5, 1e-12)
		fake:update(2.75)
		t.eq(fake:current_stacks("bleed"), 0)
		t.eq(fake._stacking_buffs.bleed, nil)

		-- A template without max_stacks gets an instance per application.
		fake:add("minion_weapon_malfunction", 3, 3)
		t.eq(#fake._buffs, 4)
		t.eq(fake:current_stacks("minion_weapon_malfunction"), 0)
		fake:remove("minion_weapon_malfunction")
		t.eq(#fake._buffs, 3)

		-- A removal takes one stack, the last one the instance.
		fake:remove("increase_damage_taken", 10)
		t.eq(fake:current_stacks("increase_damage_taken"), 1)
		fake:remove("increase_damage_taken")
		t.eq(fake._stacking_buffs.increase_damage_taken, nil)
		t.eq(#fake._buffs, 2)

		-- set_progress moves the start time; without expiry a buff stays at 0.
		local held = new_fake(t, { expire = false })

		held:add("rending_debuff", 10, 3)
		held:set_progress("rending_debuff", 0.25, 10)
		t.near(held._buffs[1]._start_time, 10 - 0.75 * 5, 1e-12)
		held:update(30)
		t.eq(held:current_stacks("rending_debuff"), 3)
		t.eq(held:buff_duration_progress("rending_debuff"), 0)
	end },

	{ "the fake buff extension's keywords: constant, conditional, one update late, rebuilt on removal", function(t)
		local fake = new_fake(t)

		fake:add("shock_effect", 0)
		t.eq(fake:has_keyword("electrocuted"), false, "an added buff's keywords wait for the update")
		fake:update(0.1)
		t.eq(fake:has_keyword("electrocuted"), true)
		fake:remove("shock_effect")
		t.eq(fake:has_keyword("electrocuted"), false, "a removal rebuilds the keywords at once")

		fake:add("fixture_conditional_electrocuted", 0.2)
		fake:update(0.2)
		t.eq(fake:has_any_keyword({ "electrocuted", "electrocuted_arc" }), false)
		fake:set_condition("fixture_conditional_electrocuted", true)
		fake:update(0.3)
		t.eq(fake:has_any_keyword({ "electrocuted", "electrocuted_arc" }), true)

		local late = new_fake(t, { delay_keywords = true })

		late:add("warp_fire", 0)
		late:update(0.1)
		t.eq(late:has_keyword("warpfire_burning"), false, "one update late")
		late:update(0.2)
		t.eq(late:has_keyword("warpfire_burning"), true)
		t.ok(late.calls.has_keyword == 2)
	end },

	{ "the fake buff extension's variants: methods only, raw only, hidden fields, a proc buff", function(t)
		local methods = new_fake(t, { variant = "methods_only" })

		methods:add("bleed", 0, 2)

		local buff = methods._buffs[1]

		t.eq(rawget(buff, "_template_name"), nil)
		t.eq(rawget(buff, "_template_context"), nil)
		t.eq(rawget(buff, "_duration_progress"), nil)
		t.eq(buff:template_name(), "bleed")
		t.eq(buff:stack_count(), 2)
		t.eq(methods.calls["buff:template_name"], 1)

		local raw = new_fake(t, { variant = "raw_only" })

		raw:add("bleed", 0, 2)
		t.eq(raw._buffs[1].template_name, nil)
		t.eq(raw._buffs[1]._template_name, "bleed")
		t.eq(raw._buffs[1]._template_context.stack_count, 2)
		t.eq(raw:current_stacks("bleed"), 2)

		local hidden = new_fake(t, { hide_fields = true })

		hidden:add("bleed", 0)
		t.eq(hidden._buffs, nil)
		t.eq(hidden._keywords, nil)
		t.eq(#hidden:buffs(), 1)

		local proc = new_fake(t)

		proc:add("fixture_proc_buff", 0)
		proc:update(2.5)
		t.near(proc._buffs[1]:duration_progress(), 0.5, 1e-12)
		t.eq(proc._buffs[1]._duration_progress, 1, "the raw field is not what a proc buff's method returns")
	end },

	{ "the fake buff extension's template data and context: the raw fields, the getters, set_context", function(t)
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local fake = new_fake(t)

		fake:add("bleed", 0, 3)
		fake:add(banner, 0)

		local bleed, buff = fake:instance("bleed"), fake:instance(banner)

		-- One context and one data table per instance: the raw fields are what the getters return.
		t.ok(buff._template_context == buff:template_context())
		t.ok(buff._template_data == buff:template_data())
		t.ok(buff._template_context ~= bleed._template_context and buff._template_data ~= bleed._template_data)
		t.eq(fake.calls["buff:template_context"], 1)
		t.eq(fake.calls["buff:template_data"], 1)
		t.eq(bleed._template_context.stack_count, 3)
		fake:remove("bleed")
		t.eq(bleed:template_context().stack_count, 2, "the stack count is in the context")

		-- set_context writes a key of every instance's context, which the banner's switch reads.
		local switch = buff._template.conditional_switch_stat_buffs_func

		t.eq(switch(buff._template_data, buff._template_context), 1)
		fake:set_context(banner, "source_unit", "banner_near")
		t.eq(buff._template_context.source_unit, "banner_near")
		t.eq(bleed._template_context.source_unit, nil, "another template's context")
		t.eq(switch(buff:template_data(), buff:template_context()), 2)
		fake:set_context(banner, "source_unit", "banner_far")
		t.eq(switch(buff._template_data, buff._template_context), 1)
		fake:update(1)
		t.eq(buff._template_context.source_unit, "banner_far", "an update keeps the context")
		t.eq(buff._template_context.stack_count, 1)

		-- Without the raw fields, the getters still answer, and set_context reaches them.
		local methods = new_fake(t, { variant = "methods_only" })

		methods:add(banner, 0)
		buff = methods._buffs[1]
		t.eq(rawget(buff, "_template_context"), nil)
		t.eq(rawget(buff, "_template_data"), nil)
		methods:set_context(banner, "source_unit", "banner_near")
		t.eq(buff:template_context().source_unit, "banner_near")
		t.same(buff:template_data(), {})

		local raw = new_fake(t, { variant = "raw_only" })

		raw:add(banner, 0)
		raw:set_context(banner, "source_unit", "banner_near")
		t.eq(raw._buffs[1].template_context, nil)
		t.eq(raw._buffs[1]._template_context.source_unit, "banner_near")
		t.same(raw._buffs[1]._template_data, {})
	end },

	{ "the pair's context event sets a key of a buff's template context", function(t)
		local Parity = support(t, "status_parity")
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local pair = Parity.new(t, { fake = { expire = false } })

		t.eq(pair:step(1 / 60, { { "add", banner }, { "add", "ogryn_recieve_damage_taken_increase_debuff" } }), nil)
		t.eq(pair:step(1 / 60, { { "context", banner, "source_unit", "banner_near" } }), nil)
		t.eq(pair.fake:instance(banner)._template_context.source_unit, "banner_near")
		t.eq(pair:step(1 / 60, { { "context", banner, "source_unit", false } }), nil)
		t.eq(pair.fake:instance(banner)._template_context.source_unit, false)

		for _ = 1, 20 do
			t.eq(pair:step(1 / 60), nil)
		end

		t.ok(pair:replay():find('{ "context", "' .. banner .. '", "source_unit", false }', 1, true), pair:replay())
	end },

	{ "the oracle's intended corrections apply in order, each exactly once, and one can be left out", function(t)
		local Corrections = support(t, "oracle_corrections")
		local Mutants = support(t, "status_mutants")
		local oracle = Mutants.text(t, ORACLE_PATH)

		t.eq(Corrections.LEGACY_PATH, ORACLE_PATH)
		t.ok(Corrections.text(t) == Corrections.apply(t, oracle, Corrections.LIST), "Corrections.text")

		for _, correction in ipairs(Corrections.LIST) do
			t.eq(type(correction.name), "string")
			t.eq(type(correction.commit), "string", correction.name)
			t.eq(type(correction.scenarios), "string", correction.name)
			t.ok(type(correction.edits) == "table" and #correction.edits > 0, correction.name)
		end

		-- A list of two: in order (the second edits the first's text), one left out by name.
		local list = {
			{ name = "first", commit = "x", scenarios = "B", edits = { { "local DEBUFF_DEFS = {\n", "local DEBUFF_DEFS = {\n-- one\n" } } },
			{ name = "second", commit = "x", scenarios = "B", edits = { { "-- one\n", "-- one\n-- two\n" } } },
		}

		t.ok(Corrections.apply(t, oracle, list):find("local DEBUFF_DEFS = {\n-- one\n-- two\n", 1, true))
		t.ok(Corrections.apply(t, oracle, list, "second") == Corrections.apply(t, oracle, { list[1] }))
		t.raises(function()
			Corrections.apply(t, oracle, list, "first")
		end, "oracle correction second")
		t.raises(function()
			Corrections.apply(t, oracle, list, "third")
		end, "no oracle correction third")
		t.raises(function()
			Corrections.apply(t, oracle, { { name = "twice", edits = { { "local ", "local  " } } } })
		end, "oracle correction twice")
	end },

	{ "each intended correction applies exactly once and is needed: without it its scenarios fail", function(t)
		local Corrections = support(t, "oracle_corrections")
		local Parity = support(t, "status_parity")
		local fixed = scenarios_of(t).fixed(t)
		local names = {}

		t.eq(type(Corrections.text(t)), "string", "every correction applies exactly once")

		for _, correction in ipairs(Corrections.LIST) do
			t.eq(names[correction.name], nil, "a second correction named " .. correction.name)
			names[correction.name] = true

			local scenarios = {}

			for _, scenario in ipairs(fixed) do
				if scenario.name:sub(1, #correction.scenarios) == correction.scenarios then
					scenarios[#scenarios + 1] = scenario
				end
			end

			t.ok(#scenarios > 0, correction.name .. ": no scenarios named " .. correction.scenarios)

			-- With the correction they pass (groups A to H run them); without it one of them fails.
			local failed = false

			for _, scenario in ipairs(scenarios) do
				if Parity.run(t, scenario, { skip_correction = correction.name }) then
					failed = true

					break
				end
			end

			t.ok(failed, correction.name .. " is not needed: its scenarios pass without it")
		end
	end },

	{ "the test env: ScriptUnit.extension returns nil, and sources replace a file", function(t)
		local env = t.Env.new({ sources = { ["Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures.lua"] =
			"return 'replaced'" } })

		t.eq(env.G.ScriptUnit.extension("nobody", "buff_system"), nil)
		t.eq(env.G.ScriptUnit.has_extension("nobody", "buff_system"), nil)
		t.eq(env:load("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures.lua"), "replaced")
		t.eq(env.mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures"), "replaced")
	end },

	{ "the marker driver changes settings in Healthbars.lua's order", function(t)
		local Driver = support(t, "marker_driver")
		local colors = fixture(t, "status_colors")
		local d = Driver.new(t, { settings = { bleed_display = "stacks" }, full_debug = true })
		local mod = d.env.mod
		local before = mod.colors
		local stagger_cache = mod._stagger_end_times

		t.same(mod.textures, colors.textures)
		t.same(mod.colors.warpfire, { 255, 80, 160, 255 })

		d:set("warpfire_color_option", "warpfire_color_option_five")
		t.ok(mod.colors ~= before, "refresh_colors builds a new table")
		t.same(mod.colors.warpfire, { 255, 138, 43, 226 })
		t.eq(mod._psykhanium_full_debug_display, true, "the Psykhanium flags after the colours")
		t.eq(mod._stagger_end_times, stagger_cache)

		d:set("stagger", true)
		t.ok(mod._stagger_end_times ~= stagger_cache, "fresh Stagger caches")

		d:set_full_debug(false)
		t.eq(mod._psykhanium_full_debug_display, false)
	end },

	{ "the marker driver advances the gameplay clock the Stagger source reads", function(t)
		local Driver = support(t, "marker_driver")
		local Parity = support(t, "status_parity")
		local d = Driver.new(t, { template_path = ORACLE_PATH, breed = Parity.BREEDS.executor,
			buff_extension = new_fake(t), settings = { stagger = true, stagger_display = "time" },
			features = { show_debuffs = true } })

		d:frames(3, 1 / 60)
		d:stagger("end", 0.5)
		d:frames(12, 1 / 60)
		t.eq(d.content.status_icon_1, d.env.mod.textures.stagger)
		t.eq(d.content.status_stacks_1, "1")
		d:frames(30, 1 / 60)
		t.eq(d.content.status_icon_1, nil, "Stagger ends with the clock")
		t.eq(d.env.mod._stagger_end_times[d.unit], nil)
	end },

	{ "the pair leaves out only the dead content keys the oracle still writes", function(t)
		local Parity = support(t, "status_parity")
		local pair = Parity.new(t)

		t.same(Parity.LEGACY_ONLY_CONTENT, { brittleness_show_icon = true, brittleness_show_text = true,
			brittleness_icon = true, brittleness_text = true })
		t.same(pair.exclude, Parity.LEGACY_ONLY_CONTENT)
		t.eq(pair.legacy.content.brittleness_text, "")
		t.eq(pair.legacy.content.brittleness_show_icon, false)

		for key in pairs(Parity.LEGACY_ONLY_CONTENT) do
			t.eq(pair.new.content[key], nil, key)
		end

		t.eq(pair:step(1 / 60), nil)
	end },

	{ "group A: every indicator in every display mode", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_a(t))))
	end },

	{ "group B: combinations", function(t)
		local shown, overflow = run_all(t, scenarios_of(t).group_b(t))

		all_shown(t, shown)

		-- The jammed gunner's single row of 15 on the second boss bar, which the oracle cut at 8.
		for _, numbers_only in ipairs({ "false", "true" }) do
			local name = "B everything at once, numbers_only=" .. numbers_only

			t.ok((overflow[name] or 0) > 0, name .. ": frames beyond the oracle's slots: " .. tostring(overflow[name]))
		end
	end },

	{ "group C: settings timing", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_c(t))))
	end },

	{ "group D: lifecycle", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_d(t))))
	end },

	{ "group E: breeds", function(t)
		-- Neither Brittleness nor Weapon Malfunction applies to a Poxwalker.
		all_shown(t, run_all(t, scenarios_of(t).group_e(t)), { ["E breed chaos_poxwalker"] = true })
	end },

	{ "group F: Stagger", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_f(t))))
	end },

	{ "group G: boss bars", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_g(t))))
	end },

	{ "group H: boss targets of their own trading the boss bars", function(t)
		local Parity = support(t, "status_parity")
		local scenarios = scenarios_of(t).group_h(t)

		t.ok(#scenarios >= 4)

		local on_demand_shown = 0

		for _, scenario in ipairs(scenarios) do
			local problem, pair = Parity.run(t, scenario)

			if problem then
				t.fail(problem)
			end

			t.eq(#pair.unit_fakes, scenario.options.boss_units, scenario.name)
			t.ok(pair.boss_shown_frames > scenario.frames / 2, scenario.name .. " showed its boss bars in " ..
				pair.boss_shown_frames .. " frames")

			-- The 228-wide bars at the on-demand bars' offsets: on the current side the definition
			-- Healthbars.lua makes for them (its node), on the oracle's its own.
			for i, spec in ipairs(scenario.options.bosses) do
				local boss = pair.bosses[i]

				t.eq(boss.new.scenegraph_id, spec.scenegraph or "health_bar", scenario.name .. ", boss " .. i)
				t.eq(boss.legacy.scenegraph_id, "health_bar", scenario.name .. ", boss " .. i)

				if spec.scenegraph then
					on_demand_shown = on_demand_shown + boss.shown_frames
				end
			end
		end

		t.ok(on_demand_shown > 100, "frames the on-demand bars' widgets showed: " .. on_demand_shown)
	end },

	{ "the pair's boss units: each target on its own unit, events reach only theirs", function(t)
		local Parity = support(t, "status_parity")
		local pair = Parity.new(t, { bosses = { { 640, 0 }, { 305, -167.5 } }, boss_units = 2,
			boss_targets = { Parity.BREEDS.plague_ogryn, Parity.BREEDS.captain }, fake = { expire = false } })

		t.eq(pair.targets.legacy[1].unit, "boss_unit_1")
		t.eq(pair.targets.new[2].unit, "boss_unit_2")
		t.eq(pair.new.env.units.boss_unit_2.buff_system, pair.unit_fakes[2])
		t.eq(pair.legacy.env.units.boss_unit_1.unit_data_system.breed(), Parity.BREEDS.plague_ogryn)

		t.eq(pair:step(1 / 60, { { "add", "bleed", 3, unit = 2 } }), nil)
		t.eq(pair.unit_fakes[2]:current_stacks("bleed"), 3)
		t.eq(pair.unit_fakes[1]:current_stacks("bleed"), 0)
		t.eq(pair.fake:current_stacks("bleed"), 0, "the marker's unit")

		t.eq(pair:step(1 / 60, { { "despawn", unit = 1 } }), nil)
		t.eq(pair.new.G.ALIVE.boss_unit_1, nil)
		t.eq(pair.legacy.G.ALIVE.boss_unit_1, nil)
		t.eq(pair.new.G.ALIVE.boss_unit_2, 1)
		t.ok(pair:replay():find("unit = 1", 1, true), "the replay names the unit")
		t.raises(function()
			pair:apply({ "set", "bleed", true, unit = 1 })
		end, "takes no unit")
	end },

	{ "group R: seeded random runs", function(t)
		local seeds = tonumber(os.getenv("HB_PARITY_SEEDS") or "") or 40
		local scenarios = scenarios_of(t)
		local runs = scenarios.fuzz(t, seeds, 600)

		-- Seed 176 blanks a numbers-only DoT on a lower row while the oracle's row of 8 overflows.
		if seeds < 176 then
			runs[#runs + 1] = scenarios.fuzz(t, 1, 600, 176)[1]
		end

		local shown, overflow, blank = run_all(t, runs)
		local frames = 0

		all_shown(t, shown)

		-- The even seeds move their boss bar into a lower row, whose single row the oracle cut at 8.
		for _, count in pairs(overflow) do
			frames = frames + count
		end

		t.ok(frames > 0, "frames beyond the oracle's slots: " .. frames)
		t.ok(overflow["R fuzz 176"] > 0, "seed 176: frames beyond the oracle's slots: " .. overflow["R fuzz 176"])
		t.ok(blank["R fuzz 176"] > 0, "seed 176: frames of them with a numbers-only DoT that draws nothing: " ..
			blank["R fuzz 176"])
	end },

	{ "the forced schedule makes the oracle poll in the frames the current side polled", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local scheduled = Mutants.scheduled(false)
		local sources = Mutants.sources(t, scheduled)
		local runs = Scenarios.fuzz(t, 12, 300, 1001)

		for _, scenario in ipairs(Scenarios.group_b(t)) do
			runs[#runs + 1] = scenario
		end

		for _, scenario in ipairs(Scenarios.group_g(t)) do
			runs[#runs + 1] = scenario
		end

		local forced_polls, free_differences = 0, 0

		for i, scenario in ipairs(runs) do
			local function setup(pair)
				local rnd = Scenarios.lcg(i * 31)
				local first = setmetatable({}, { __mode = "k" })

				pair.new.G.HB_TEST_SCHEDULE = function()
					return rnd(10) < 3
				end
				pair.new.G.HB_TEST_BOSS_SCHEDULE = function(state)
					if not first[state] then
						first[state] = true

						return true
					end

					return rnd(10) < 3
				end
			end

			local problem, pair = Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources,
				setup = setup })

			if problem then
				t.fail(problem)
			end

			t.eq(pair.forced, true, "auto switches to the forced schedule")
			forced_polls = forced_polls + pair.polls

			-- Without the forcing the same runs differ: the schedule is what makes them equal.
			if Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources, setup = setup,
				schedule = "free" }) then
				free_differences = free_differences + 1
			end
		end

		t.ok(forced_polls > 1000, "forced polls: " .. forced_polls)
		t.ok(free_differences > #runs / 2, "free runs that differ: " .. free_differences .. " of " .. #runs)
	end },

	{ "the forced schedule catches a poll the current side did not count", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local scheduled = Mutants.scheduled(true)
		local sources = Mutants.sources(t, scheduled)
		local caught = false

		for i, scenario in ipairs(Scenarios.group_b(t)) do
			local function setup(pair)
				local rnd = Scenarios.lcg(i * 31)

				pair.new.G.HB_TEST_SCHEDULE = function()
					return rnd(10) < 3
				end
				pair.new.G.HB_TEST_BOSS_SCHEDULE = function()
					return true
				end
			end

			if Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources, setup = setup }) then
				caught = true

				break
			end
		end

		t.ok(caught, "a miscounted poll went unnoticed")
	end },

	{ "every planted defect in the oracle is caught", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)

		for _, mutant in ipairs(Mutants.LEGACY) do
			t.ok(Mutants.run(t, Parity, Scenarios, mutant), "survived: " .. mutant.name)
		end
	end },

	{ "every planted defect in the engine, the layout and their use by 998ccc2's marker file and HealthbarsCore.lua is caught", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local mutants = {}

		for _, list in ipairs({ Mutants.ENGINE, Mutants.MARKER, Mutants.BOSS }) do
			for _, mutant in ipairs(list) do
				mutants[#mutants + 1] = mutant
			end
		end

		t.ok(#Mutants.MARKER >= 4)
		t.ok(#Mutants.BOSS >= 2)

		for _, mutant in ipairs(mutants) do
			t.ok(Mutants.run(t, Parity, Scenarios, mutant), "survived: " .. mutant.name)
		end
	end },

	{ "the reduced boss check's count catches a boss bar that leaves indicators out, and only the count", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local mutant = Mutants.DROPPING

		local problem = Mutants.run(t, Parity, Scenarios, mutant)

		t.ok(problem and problem:find("occupied, %d+ active %(overflow%)") ~= nil,
			"the count catches it: " .. tostring(problem))

		Parity.overflow_count = false
		problem = Mutants.run(t, Parity, Scenarios, mutant)
		Parity.overflow_count = true
		t.eq(problem, nil, "without the count it survives")
	end },

	{ "a mutant whose code is not there exactly once is an error", function(t)
		local Mutants = support(t, "status_mutants")

		t.raises(function()
			Mutants.apply("a b a", { { "a", "c" } })
		end, "occurs 2 times")
		t.raises(function()
			Mutants.apply("a b", { { "x", "c" } })
		end, "occurs 0 times")
		t.eq(Mutants.apply("a b", { { "b", "c" } }), "a c")
	end },
}
