-- The buff audit, tools/audit_buffs.lua (regression test UT-17): its scan of the game's buff
-- template files, and the list of templates with a DoT keyword, a damage-taken stat or a rending
-- stat that the status engine does not track, each of which must be reviewed in
-- fixtures/audit_review.lua. Its live mode (dt-cli, in the game) runs here only against stand-ins,
-- for where it finds the status engine.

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
}
