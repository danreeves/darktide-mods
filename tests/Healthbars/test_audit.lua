-- The buff audit, tools/audit_buffs.lua (regression test UT-17): its scan of the game's buff
-- template files, and the list of templates with a DoT keyword, a damage-taken stat or a rending
-- stat that the status engine does not track, each of which must be reviewed in
-- fixtures/audit_review.lua. Its live mode (dt-cli, in the game) is not run here.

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

	{ "the audit of the game's templates lists the known untracked sources and no tracked one (game source)", function(t)
		t.need_game_source()

		local Audit = audit(t)
		local templates, files = Audit.scan(t.Env.game_source())
		local engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t)
		local tracked = Audit.tracked(engine.Status)
		local by_name = listed(Audit.candidates(templates, tracked))

		t.ok(files > 100, "files: " .. files)
		t.ok(count(templates) > 2000, "templates: " .. count(templates))
		-- The registry's 40 templates.
		t.eq(count(tracked), 40)

		for name in pairs(tracked) do
			t.eq(by_name[name], nil, name .. " is tracked and listed")
		end

		-- The scan sees what makes the tracked ones count.
		t.ok(templates.bleed.keywords.bleeding)
		t.ok(templates.flamer_assault.keywords.burning)
		t.ok(templates.rending_debuff.stats.rending_multiplier)
		t.ok(templates.ogryn_recieve_damage_taken_increase_debuff.stats.damage_taken_modifier)
		t.ok(templates.psyker_protectorate_spread_charged_chain_lightning_interval_improved.stats.damage_taken_multiplier)

		-- The sources the compatibility report (section 6) names as missing, and Sanctification
		-- (increment 13).
		for name, category in pairs({
			holy = "dot",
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
		t.ok(output:find("\ndot\tholy\tscripts/settings/buff/weapon_buff_templates.lua:%d+\tkeyword burning\n"), output)
		t.ok(output:find("\naudit: files=%d+ templates=%d+ tracked=40 candidates=109 dot=28 damage_taken=66 rending=15\n"),
			output)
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

		t.eq(count(review), 109)
		t.same(classes, { [2] = 16, [3] = 1, [4] = 81, [5] = 11 })
	end },
}
