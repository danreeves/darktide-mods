-- Mutants for the status indicator parity pair: a marker file with a small planted change, run as
-- the pair's current side through Env.new's `sources`. A mutant the scenarios do not tell apart
-- from the oracle shows a hole in them.
--
-- A mutant is { name, path = the file it changes (relative to the repository root), edits =
-- { { find, replace }, ... }, scenarios = function(t, Scenarios) -> the scenarios that must catch
-- it }. Each `find` is plain text that must occur exactly once in the file (with LF line ends), so
-- a mutant whose code moved fails loudly instead of testing nothing.

local Mutants = {}

-- The file's text with LF line ends (the checkout may have CRLF).
function Mutants.text(t, path)
	local file = assert(io.open(t.root .. path, "rb"))
	local text = file:read("*a")

	file:close()

	return (text:gsub("\r\n", "\n"))
end

local function occurrences(text, find)
	local count, from = 0, 1

	while true do
		local first, last = text:find(find, from, true)

		if not first then
			return count
		end

		count = count + 1
		from = last + 1
	end
end

-- The text with every edit applied; an edit whose `find` does not occur exactly once is an error.
function Mutants.apply(text, edits)
	for i = 1, #edits do
		local find, replace = edits[i][1], edits[i][2]
		local count = occurrences(text, find)

		if count ~= 1 then
			error(string.format("mutant edit %d: %q occurs %d times, not once", i, find, count), 2)
		end

		local first, last = text:find(find, 1, true)

		text = text:sub(1, first - 1) .. replace .. text:sub(last + 1)
	end

	return text
end

-- Env.new's `sources` for the mutant.
function Mutants.sources(t, mutant)
	return { [mutant.path] = Mutants.apply(Mutants.text(t, mutant.path), mutant.edits) }
end

-- Runs the mutant's scenarios with the mutant as the current side (and `options` over theirs) until
-- one fails. Returns that failure, or nil if the mutant survived all of them.
function Mutants.run(t, Parity, Scenarios, mutant, options)
	local sources = Mutants.sources(t, mutant)
	local overrides = { new_path = mutant.path, new_sources = sources }

	for k, v in pairs(options or {}) do
		overrides[k] = v
	end

	local scenarios = mutant.scenarios(t, Scenarios)

	assert(#scenarios > 0, mutant.name .. ": no scenarios")

	for i = 1, #scenarios do
		local problem = Parity.run(t, scenarios[i], overrides)

		if problem then
			return problem
		end
	end

	return nil
end

local LEGACY = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"

local function named(prefix)
	return function(t, Scenarios)
		local list = {}

		for _, scenario in ipairs(Scenarios.fixed(t)) do
			if scenario.name:sub(1, #prefix) == prefix then
				list[#list + 1] = scenario
			end
		end

		return list
	end
end

-- Mutants of the oracle itself, so the framework and the scenarios are proven before the status
-- engine exists: the same kinds of defect the design lists for the engine (a colour threshold, a
-- per-stack value, Enfeeble once, Chordclaw's display rule, rounding, packing, the rebuild after a
-- poll, keyword names and printed percents in the signature, the order of the additions), written
-- against the oracle's code. The engine's own mutants come with the engine.
Mutants.LEGACY = {
	{
		name = "Increased damage taken turns yellow at 16 % instead of 15 %",
		path = LEGACY,
		edits = { { "\telseif percent >= 15 then", "\telseif percent >= 16 then" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "rending_debuff counts 2.4 % per stack instead of 2.5 %",
		path = LEGACY,
		edits = { { '{ name = "rending_debuff",                 \t\t\t\t\t\t\t\tper_stack = 2.5,',
			'{ name = "rending_debuff",                 \t\t\t\t\t\t\t\tper_stack = 2.4,' } },
		scenarios = named("A brittleness brittleness_indicator_display=icon_text"),
	},
	{
		name = "Enfeeble multiplies once per buff instead of once",
		path = LEGACY,
		edits = { { "\t\ttotal_multiplier = total_multiplier * 1.10 -- enfeeble electrocuted damage taken multiplier",
			"\t\tfor _, name in ipairs(ENFEEBLE_SMITE_TARGET_BUFFS) do if buff_extension:current_stacks(name) > 0 then " ..
			"total_multiplier = total_multiplier * 1.10 end end" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "Chordclaw Bleed reads a display setting and keeps its icon with DoT numbers only",
		path = LEGACY,
		edits = { { '\t\tid = "chordclaw_bleed",\n',
			'\t\tid = "chordclaw_bleed",\n\t\tdisplay_setting = "chordclaw_bleed_display",\n\t\tdisplay_default = "stacks",\n' } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=icon_only"),
	},
	{
		name = "percents round down",
		path = LEGACY,
		edits = { { "local rounded = math_floor((value or 0) + 0.5)", "local rounded = math_floor(value or 0)" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "DoTs below the debuffs start in slot 8 instead of 9",
		path = LEGACY,
		edits = { { "placements[#placements + 1] = { slot = GRID_COLS + i, debuff = active_dots[i] }",
			"placements[#placements + 1] = { slot = GRID_COLS + i - 1, debuff = active_dots[i] }" } },
		scenarios = named("B rows"),
	},
	{
		name = "a boss bar's DoTs stay in the upper row without debuffs",
		path = LEGACY,
		edits = { { "local dot_slot_offset = #active_debuffs > 0 and 0 or GRID_COLS",
			"local dot_slot_offset = 0" } },
		scenarios = named("G one bar, offset nil"),
	},
	{
		name = "the slots are not rebuilt after a poll",
		path = LEGACY,
		edits = { { "\t\tmarker.debuff_check_timer = 0\n\t\tmarker._slots_dirty = true\n",
			"\t\tmarker.debuff_check_timer = 0\n" } },
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "the signature leaves out the keyword's buff name",
		path = LEGACY,
		edits = { { 'd.type or "?", d.template_name or "",', 'd.type or "?", "",' } },
		scenarios = named("B Electrocuted keywords, late=false"),
	},
	{
		name = "the signature compares percents exactly instead of as printed",
		path = LEGACY,
		edits = { { 'tostring(d.stacks or ""), tostring(d.percent or ""))',
			'tostring(d.stacks or ""), string_format("%.17g", d.percent or 0))' } },
		scenarios = named("B equal-printing damage taken swap"),
	},
	{
		name = "Increased damage taken sums its additions starting from 1",
		path = LEGACY,
		edits = {
			{ "\tlocal additive_modifier = 0\n", "\tlocal additive_modifier = 1\n" },
			{ "\tlocal total_multiplier = 1 + additive_modifier\n", "\tlocal total_multiplier = additive_modifier\n" },
		},
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "Melee damage taken's text falls back to icon only when unset",
		path = LEGACY,
		edits = { { 'local mode = _setting("melee_damage_taken_display") or "icon_text"',
			'local mode = _setting("melee_damage_taken_display") or "icon_only"' } },
		scenarios = named("A melee_damage_taken melee_damage_taken_display=<unset>"),
	},
}

-- The oracle with its poll timer replaced by a schedule the test sets (the env's global
-- HB_TEST_SCHEDULE(marker) and HB_TEST_BOSS_SCHEDULE(state), true to poll), counting its polls
-- where the status engine will: marker.healthbars_status.polls and the boss state's `polls`. Run
-- as the current side, it lets the forced schedule be checked against an oracle that polls on any
-- schedule. `miscount` drops every fifth marker poll from the count, which the forcing must turn
-- into a difference.
function Mutants.scheduled(miscount)
	local count = miscount and
		"hb_test_status.calls = (hb_test_status.calls or 0) + 1\n\t\tif hb_test_status.calls % 5 ~= 0 then " ..
		"hb_test_status.polls = hb_test_status.polls + 1 end\n" or
		"hb_test_status.polls = hb_test_status.polls + 1\n"

	return {
		name = miscount and "the oracle on a set schedule, miscounting its polls" or "the oracle on a set schedule",
		path = LEGACY,
		edits = {
			{ "\tmarker.debuff_check_timer = marker.debuff_check_timer + dt\n\n" ..
				"\tif marker.debuff_check_timer >= 0.1 then\n\t\tmarker.debuff_check_timer = 0\n",
				"\tlocal hb_test_status = marker.healthbars_status\n\n" ..
				"\tif hb_test_status == nil then\n\t\thb_test_status = { polls = 0 }\n" ..
				"\t\tmarker.healthbars_status = hb_test_status\n\tend\n\n" ..
				"\tif HB_TEST_SCHEDULE(marker) then\n\t\t" .. count },
			{ "\tstate.debuff_check_timer = state.debuff_check_timer + dt\n\n" ..
				"\tif state.debuff_check_timer >= 0.1 then\n\t\tstate.debuff_check_timer = 0\n",
				"\tstate.polls = state.polls or 0\n\n" ..
				"\tif HB_TEST_BOSS_SCHEDULE(state) then\n\t\tstate.polls = state.polls + 1\n" },
		},
	}
end

return Mutants
