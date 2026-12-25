-- Mutants for the status indicator parity pair: a marker or core file with a small planted change,
-- run as the pair's current side through Env.new's `sources`. A mutant the scenarios do not tell
-- apart from the oracle shows a hole in them.
--
-- A mutant is { name, path = the file it changes (relative to the repository root), edits =
-- { { find, replace }, ... }, scenarios = function(t, Scenarios) -> the scenarios that must catch
-- it }. Each `find` is plain text that must occur exactly once in the file (with LF line ends), so
-- a mutant whose code moved fails loudly instead of testing nothing.
--
-- Mutants of the status engine and the slot layout (Mutants.ENGINE, `engine = true`) change
-- HealthbarsStatus.lua or HealthbarsLayout.lua instead; the marker file loads them, so the pair runs
-- them with the current marker file. support/status_probe.lua also runs them against the engine
-- alone (Mutants.probe); there a mutant with `check = function(t, sources) -> problem or nil` is
-- caught by that check instead of by its scenarios. Mutants.MARKER change the current marker file's
-- use of the engine (in the current side's marker, 998ccc2's marker file, frozen), and Mutants.BOSS
-- the boss bar indicators (in the mod's core file, the current side's boss bars); only the pair
-- runs those.
-- Mutants.QUIET change the poll's short path for an enemy with nothing on it (D2); quiet_check
-- catches them on the engine alone (test_status.lua), the twin those marked `twin` on both
-- renderers (test_r_parity.lua). Mutants.CLIENT change the timer model's client rules
-- (increment 14), which the pair's host rules never run: client_check catches them on the engine
-- alone (test_status.lua). Mutants.WARNING change the warning before an effect's end (#160), which no
-- scenario turns on: warning_check catches them on the engine alone (test_status.lua).

local Mutants = {}

local LEGACY = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
-- The current side's marker and its boss bars (support/status_parity.lua).
local FROZEN = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
local LIVE = "Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua"
local STATUS = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"
local LAYOUT = "Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua"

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

-- Env.new's `sources` for the mutant. A mutant of the oracle changes the oracle as the parity pair
-- runs it, with the intended corrections (support/oracle_corrections.lua), so no correction can
-- catch it.
function Mutants.sources(t, mutant)
	local text

	if mutant.path == LEGACY then
		text = dofile(t.root .. "tests/Healthbars/support/oracle_corrections.lua").text(t)
	else
		text = Mutants.text(t, mutant.path)
	end

	return { [mutant.path] = Mutants.apply(text, mutant.edits) }
end

-- Runs the mutant's scenarios with the mutant as the current side (and `options` over theirs) until
-- one fails. Returns that failure, or nil if the mutant survived all of them. A mutant of the oracle
-- is the whole current side; one of the current side's own files (its marker, its boss bars, the
-- engine or the layout) replaces only that file's text.
function Mutants.run(t, Parity, Scenarios, mutant, options)
	local sources = Mutants.sources(t, mutant)
	local overrides = { new_path = mutant.path == LEGACY and LEGACY or nil, new_sources = sources }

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
-- per-stack value, Enfeeble per stack, Chordclaw's display rule, rounding, packing, the rebuild after
-- a poll, keyword names and printed percents in the signature, the order of the additions), written
-- against the oracle's code as the pair runs it, with the intended corrections. The engine's own
-- mutants come with the engine.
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
		name = "Enfeeble counts each stack of a template",
		path = LEGACY,
		edits = { { "total_multiplier * 1.10 -- increment 7: each Enfeeble template",
			"total_multiplier * math_pow(1.10, buff_extension:current_stacks(ENFEEBLE_SMITE_TARGET_BUFFS[hb_k])) " ..
			"-- increment 7: each Enfeeble template" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "the oracle's banner ignores its tier",
		path = LEGACY,
		edits = { { "hb_tier == 2 and 1.30 or 1.15", "1.15" } },
		scenarios = named("B Icon of Purity tiers"),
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
	-- In increment 13's correction.
	{
		name = "the oracle's Sanctification shows stacks in Icon only",
		path = LEGACY,
		edits = { { '\t\t\tlocal mode = _setting("sanctification_display") or "stacks"\n\n' ..
			'\t\t\tif mode == "icon_only" then\n\t\t\t\treturn ""\n',
			'\t\t\tlocal mode = _setting("sanctification_display") or "stacks"\n\n' ..
			'\t\t\tif mode == "icon_only" then\n\t\t\t\treturn tostring(data.stacks or "")\n' } },
		scenarios = named("A sanctification sanctification_display=icon_only"),
	},
}

-- The shown baseline of an engine loaded with `sources` (nil: the real one): a poll that changes what
-- an entry shows, and a clear, mark the slots for writing; an unchanged poll does not. Returns nil or
-- the first problem.
function Mutants.shown_check(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local engine = Engine.new(t, { sources = sources })
	local Status = engine.Status
	local fake = engine:fake()
	local st = engine:state()

	fake:add("bleed", 0, 2)
	engine:poll(st, fake)

	if not st.dirty then
		return "a first poll that found an indicator did not mark the slots"
	end

	Status.mark_shown(st)
	engine:poll(st, fake)

	if st.dirty then
		return "an unchanged poll marked the slots"
	end

	fake:add("bleed", 0)
	engine:poll(st, fake)

	if not st.dirty then
		return "a poll with another stack count did not mark the slots"
	end

	Status.mark_shown(st)
	Status.clear(st)

	if not st.dirty then
		return "a clear did not mark the slots"
	end

	Status.mark_shown(st)
	engine:poll(st, fake)

	if not st.dirty then
		return "the poll after a clear did not mark the slots"
	end

	return nil
end

-- Mutants of the status engine and the slot packing: the defects the increment-6 design lists
-- (a colour threshold, Chordclaw's display rule, rounding, the DoT row, the shown baseline, keyword
-- names and printed percents in the signature, the order of the additions), a few more (Melee
-- damage taken's unset text, a clear that does not mark the slots, Time (s) computed in every
-- mode), since the values come from BuffTemplates the ways of reading them wrong (a percent per
-- stack without the x 100, only stat_buffs, no stack cap, a power's base as 1 + its multiplier),
-- and for each source increment 7 corrects or adds, the source not counted or counted wrong;
-- increment 14's timer model on a host read wrong (a window's or a drain's arithmetic, the pause, a
-- time without a duration).
Mutants.ENGINE = {
	{
		name = "engine: Increased damage taken turns yellow at 16 % instead of 15 %",
		path = STATUS,
		engine = true,
		edits = { { "ge = { 60, MAGENTA, 45, RED, 30, ORANGE, 15, YELLOW }", "ge = { 60, MAGENTA, 45, RED, 30, ORANGE, 16, YELLOW }" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: a percent per stack is the template's value, not x100",
		path = STATUS,
		engine = true,
		edits = { { "S_PER[s] = value * 100", "S_PER[s] = value" } },
		scenarios = named("A brittleness brittleness_indicator_display=icon_text"),
	},
	{
		name = "engine: values are read from stat_buffs only",
		path = STATUS,
		engine = true,
		edits = { { "\t\t\tif value == nil and conditional then\n\t\t\t\tvalue = conditional[key]\n\t\t\tend\n", "" } },
		scenarios = named("A skullcrusher skullcrusher_display=stacks"),
	},
	{
		name = "engine: a source's cap is not read",
		path = STATUS,
		engine = true,
		edits = { { "S_CAP[s] = cap\n", "S_CAP[s] = 1e9\n" } },
		-- The fake counts Skullcrusher's stacks past its max_stacks of 8 (fixtures/buff_templates.lua's
		-- header). Brittleness's rending_burn_debuff passes 20 too, but only while the grenade's rending
		-- holds the total at its 100 % cap.
		scenarios = named("A skullcrusher skullcrusher_display=stacks"),
	},
	{
		name = "engine: a power's base is 1 + the template's value",
		path = STATUS,
		engine = true,
		edits = { { "S_OP[s], S_BASE[s] = OP_POW, value", "S_OP[s], S_BASE[s] = OP_POW, 1 + value" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: Enfeeble counts once (two of its templates are left out of the registry)",
		path = STATUS,
		engine = true,
		edits = { { '\t\t\t{ "psyker_protectorate_spread_charged_chain_lightning_interval_improved" },\n' ..
			'\t\t\t{ "psyker_heavy_swings_shock_improved" },\n', "" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: a multiplier counts each of its stacks",
		path = STATUS,
		engine = true,
		edits = { { "total = total * S_VALUE[s]", "total = total * math_pow(S_VALUE[s], s_stacks[s])" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: Remote Detonation's shock is not counted",
		path = STATUS,
		engine = true,
		edits = { { '\t\t\t{ "adamant_whistle_electrocution" },\n', "" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: the Mortis next hit is not counted",
		path = STATUS,
		engine = true,
		edits = { { '\t\t\t{ "hordes_buff_increase_next_hit_damage" },\n', "" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: the Icon of Purity always counts its first value",
		path = STATUS,
		engine = true,
		edits = { { "local index = S_SWITCH_FUNC[s](data, context)", "local index = 1" } },
		scenarios = named("B Icon of Purity tiers"),
	},
	{
		name = "engine: the Hive Scum stacks are not counted",
		path = STATUS,
		engine = true,
		edits = { { '\t\t\t{ "broker_passive_ranged_apply_brittleness_stack" }, ' ..
			'{ "broker_passive_melee_apply_brittleness_stack" },\n', "" } },
		scenarios = named("B Hive Scum Brittleness"),
	},
	{
		name = "engine: Chordclaw Bleed reads a display setting and keeps its icon with DoT numbers only",
		path = STATUS,
		engine = true,
		edits = { { '{ id = "chordclaw_bleed", category = "dot", toggle = "chordclaw_bleed", rule = "stacks",',
			'{ id = "chordclaw_bleed", category = "dot", toggle = "chordclaw_bleed", rule = "stacks", ' ..
			'dot_display = { "chordclaw_bleed_display", "stacks" },' } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=icon_only"),
	},
	{
		name = "engine: percents round down",
		path = STATUS,
		engine = true,
		edits = { { "local rounded = math_floor((st.percent[i] or 0) + 0.5)", "local rounded = math_floor(st.percent[i] or 0)" } },
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "layout: DoTs below the debuffs start in slot 8 instead of 9",
		path = LAYOUT,
		engine = true,
		edits = { { "local next_dot = debuffs > 0 and cols + 1 or 1", "local next_dot = debuffs > 0 and cols or 1" } },
		scenarios = named("B rows"),
	},
	{
		name = "engine: the shown baseline is gone",
		path = STATUS,
		engine = true,
		edits = { { "\tif not st.dirty then\n\t\tif n ~= st.shown_n then", "\tif false then\n\t\tif n ~= st.shown_n then" } },
		check = Mutants.shown_check,
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "engine: the signature leaves out the keyword's buff name",
		path = STATUS,
		engine = true,
		edits = { { "if not on[i] or new_stacks[i] ~= stacks[i] or new_name[i] ~= name[i] or",
			"if not on[i] or new_stacks[i] ~= stacks[i] or" } },
		scenarios = named("B Electrocuted keywords, late=false"),
	},
	{
		name = "engine: the signature compares percents exactly instead of as printed",
		path = STATUS,
		engine = true,
		edits = { { "not same_percent(new_percent[i], sig_percent[i]) then", "new_percent[i] ~= sig_percent[i] then" } },
		scenarios = named("B equal-printing damage taken swap"),
	},
	{
		name = "engine: Increased damage taken sums its additions starting from 1",
		path = STATUS,
		engine = true,
		edits = {
			{ "\t\tlocal add = 0\n", "\t\tlocal add = 1\n" },
			{ "local total = 1 + add", "local total = add" },
		},
		scenarios = named("B damage taken values, icon_text"),
	},
	{
		name = "engine: Melee damage taken's text falls back to icon only when unset",
		path = STATUS,
		engine = true,
		edits = { { 'mode = { "melee_damage_taken_display", "icon_text" },', 'mode = { "melee_damage_taken_display", "icon_only" },' } },
		scenarios = named("A melee_damage_taken melee_damage_taken_display=<unset>"),
	},
	{
		name = "engine: a clear does not mark the slots for writing",
		path = STATUS,
		engine = true,
		edits = { { "local function clear(st)\n\tif st.n > 0 then\n\t\tst.n = 0\n\t\tst.dirty = true\n",
			"local function clear(st)\n\tif st.n > 0 then\n\t\tst.n = 0\n" } },
		check = Mutants.shown_check,
		scenarios = named("C categories off and on with steady values"),
	},
	{
		name = "engine: Time (s) is computed in every mode",
		path = STATUS,
		engine = true,
		edits = { { "WANT_TIME[i] = TEXT_KIND[i] == K_TIME", "WANT_TIME[i] = true" } },
		scenarios = named("C mode switches between polls"),
	},
	-- Increment 13: Sanctification.
	{
		name = "engine: Sanctification counts as Burn",
		path = STATUS,
		engine = true,
		edits = { { 'rule = "stacks", sources = { { "flamer_assault" } },',
			'rule = "stacks", sources = { { "flamer_assault" }, { "holy" } },' } },
		scenarios = named("A burn burn_display=stacks"),
	},
	{
		name = "engine: Sanctification's Time (s) is its stacks x 1 s on a host",
		path = STATUS,
		engine = true,
		edits = { { "\t\tif S_PAUSE[s] and buff._infinite_duration_enabled == true then\n",
			"\t\tif S_NAME[s] == \"holy\" then\n\t\t\tS_Q[s], S_LEFT[s] = 1, stacks * S_INTERVAL[s]\n\n\t\t\treturn fallbacks\n" ..
				"\t\tend\n\n\t\tif S_PAUSE[s] and buff._infinite_duration_enabled == true then\n" } },
		scenarios = named("A sanctification sanctification_display=time"),
	},
	{
		name = "engine: Sanctification is a debuff",
		path = STATUS,
		engine = true,
		edits = { { '{ id = "sanctification", category = "dot",', '{ id = "sanctification", category = "debuff",' } },
		scenarios = named("B Sanctification"),
	},
	-- Increment 14: the timer model on a host.
	{
		name = "engine: a window counts its template's duration, not the buff's duration()",
		path = STATUS,
		engine = true,
		edits = { { "\t\t\t\tS_Q[s], S_LEFT[s] = 1, progress * duration\n",
			"\t\t\t\tS_Q[s], S_LEFT[s] = 1, progress * S_DURATION[s]\n" } },
		scenarios = named("A timer window"),
	},
	{
		name = "engine: a drain counts its window alone",
		path = STATUS,
		engine = true,
		edits = { { "S_Q[s], S_LEFT[s] = 1, left + (stacks - 1) * interval", "S_Q[s], S_LEFT[s] = 1, progress * duration" } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=time"),
	},
	{
		name = "engine: a drain's tail counts an interval for every stack",
		path = STATUS,
		engine = true,
		edits = { { "S_LEFT[s] = 1, left + (stacks - 1) * interval", "S_LEFT[s] = 1, left + stacks * interval" } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=time"),
	},
	{
		name = "engine: a drain's first removal is the last tick before the window's end",
		path = STATUS,
		engine = true,
		edits = { { "math_ceil((window_end - next_t) / interval)", "math_floor((window_end - next_t) / interval)" } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=time"),
	},
	{
		name = "engine: a drain's first removal is its window's end, not its next tick",
		path = STATUS,
		engine = true,
		edits = { { "\t\t\tlocal first = next_t\n\n\t\t\tif next_t < window_end then\n",
			"\t\t\tlocal first = window_end\n\n\t\t\tif false then\n" } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=time"),
	},
	{
		name = "engine: a drain's time has no minimum",
		path = STATUS,
		engine = true,
		edits = { { "\n\t\t\tif left < 0.001 then\n", "\n\t\t\tif false then\n" } },
		scenarios = named("A chordclaw_bleed chordclaw_bleed_display=time"),
	},
	{
		name = "engine: the pause is not read",
		path = STATUS,
		engine = true,
		edits = { { "\t\tif S_PAUSE[s] and buff._infinite_duration_enabled == true then\n", "\t\tif false then\n" } },
		scenarios = named("B timer paused"),
	},
	{
		name = "engine: Brittleness from the grenade alone shows 0",
		path = STATUS,
		engine = true,
		edits = { { "\t\t\t-- No timed source was read in this poll.\n\t\t\treturn false\n",
			"\t\t\t-- No timed source was read in this poll.\n\t\t\treturn 0\n" } },
		scenarios = named("A timer no duration"),
	},
}

-- A client's Time (s) on an engine loaded with `sources` (nil: the real one), with Bleed, Burn,
-- Warpfire and Toxin timed (support/timed_registry.lua): windows below and at their silent points,
-- a copy run out, silent_at, Brittleness's floors, drains, Toxin's maximum, how long Phosphor Burn's one
-- stack is about to end (each enemy's by its own copy), the texts, the hot-join mark, the peer read per
-- poll, and an estimate's "~" turned off and on. No hit is noted; those are support/renewal_checks.lua's.
-- Values worked out by hand. Returns nil or the first problem; an error is a problem too.
function Mutants.client_check(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local Timed = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua")
	local problem

	local function run()
		local default = Engine.new(t, { sources = sources }).Status.DEFAULT_REGISTRY
		local engine = Engine.new(t, { sources = sources, registry = Timed.registry(default), settings = Timed.SETTINGS })
		local fake = engine:fake({ expire = false, is_server = false })
		local st = engine:state()

		local function set(f, name, n, p)
			local buff = f:instance(name)

			if not buff then
				f:add(name, 0)
				buff = f:instance(name)
			end

			local start = -(1 - p) * (buff.__d.template.duration or 0) - (p == 0 and 1 or 0)

			buff.__d.stacks, buff._template_context.stack_count = n, n
			buff.__d.progress, buff._duration_progress = p, p
			buff.__d.start, buff._start_time = start, start
		end

		-- Polls `state` on `f` and checks entry `id`'s time (within 1e-9) and, if given, its text.
		local function expect(state, f, id, value, text, label)
			engine:poll(state, f)

			local time = state.time[engine.index[id]]
			local same = time == value or type(time) == "number" and type(value) == "number" and math.abs(time - value) < 1e-9

			if not same then
				problem = problem or string.format("%s: %s's time %s, expected %s", label, id, tostring(time), tostring(value))
			elseif text and engine:present(state, id).text ~= text then
				problem = problem or string.format("%s: %s's text %q, expected %q", label, id,
					engine:present(state, id).text, text)
			end
		end

		-- Windows: Skullcrusher's silent point is its cap, 8; a copy at progress 0 has run out, a second ago
		-- (unknown) or just now (about to end).
		set(fake, "increase_damage_received_while_staggered", 7, 0.5)
		expect(st, fake, "skullcrusher", 2.5, "3", "Skullcrusher at 7")
		set(fake, "increase_damage_received_while_staggered", 8, 0.5)
		expect(st, fake, "skullcrusher", -2.5, "~3", "Skullcrusher at 8")
		set(fake, "increase_damage_received_while_staggered", 3, 0)
		expect(st, fake, "skullcrusher", true, "?", "Skullcrusher run out")
		fake:instance("increase_damage_received_while_staggered")._start_time = -5.5
		expect(st, fake, "skullcrusher", 0.001, "1", "Skullcrusher just run out")
		set(fake, "increase_damage_received_while_staggered", 8, 0)
		fake:instance("increase_damage_received_while_staggered")._start_time = -5.5
		expect(st, fake, "skullcrusher", -0.001, "~1", "Skullcrusher just run out at 8")
		fake:clear()

		-- Brittleness: rending_debuff_medium silent from 1 (silent_at), its floor against rending_debuff.
		set(fake, "rending_debuff_medium", 1, 0.5)
		expect(st, fake, "brittleness", -2.5, "~3", "rending_debuff_medium at 1")
		set(fake, "rending_debuff", 4, 0.6)
		expect(st, fake, "brittleness", -2.5, "~3", "3 s after an estimate of 2.5 s")
		set(fake, "rending_debuff", 4, 0.4)
		expect(st, fake, "brittleness", 2, "2", "2 s before an estimate of 2.5 s")
		set(fake, "rending_debuff_medium", 1, 0)
		expect(st, fake, "brittleness", true, "?", "2 s beside a copy run out")
		fake:clear()

		-- Sanctification by the copy's own ticks (Mutants.OWN_TICKS).
		for k, case in ipairs(Mutants.OWN_TICKS) do
			Mutants.set_own_ticks(engine, fake, case)
			expect(st, fake, "sanctification", case[4], case[5], "Sanctification's own ticks, case " .. k)
			fake:clear()
		end

		Mutants.set_own_ticks(engine, fake, { 1, 0, 1 })
		fake:clear()

		-- The same with a window and an interval of 1.5 s, as a later game could have them: three stacks go at
		-- 1.5, 3 and 4.5 s.
		local templates = {}

		for name, template in pairs(engine.fixture.templates) do
			templates[name] = template
		end

		templates.holy = setmetatable({ duration = 1.5, interval = 1.5 }, { __index = engine.fixture.templates.holy })

		local slow = Engine.new(t, { sources = sources, buff_templates = templates, settings = Timed.SETTINGS })
		local slow_fake, slow_st = slow.Fake.new({ templates = templates, expire = false, is_server = false }), slow:state()

		slow_fake:add("holy", 0, 3)
		slow:poll(slow_st, slow_fake)

		if slow_st.time[slow.index.sanctification] ~= -4.5 then
			problem = problem or "Sanctification's own ticks of 1.5 s: " ..
				tostring(slow_st.time[slow.index.sanctification]) .. ", expected -4.5"
		end

		-- Drains: estimated at their caps too; Toxin the longest of its templates.
		set(fake, "neurotoxin_interval_buff", 3, 0.5)
		set(fake, "neurotoxin_interval_buff2", 5, 0.5)
		expect(st, fake, "toxin", -3.5, "~4", "Toxin")
		fake:clear()

		-- Several stacks still need their intervals, however long nothing changes.
		set(fake, "bleed_long", 5, 0.2)
		expect(st, fake, "chordclaw_bleed", -(1.9 + 1.875), "~4", "the window")
		set(fake, "bleed_long", 5, 0)

		for k = 1, 20 do
			expect(st, fake, "chordclaw_bleed", -1.875, "~2", "5 stacks in the tail, poll " .. k)
		end

		fake:clear()

		-- Phosphor Burn's one stack after its window, on two enemies whose copies started 0.3 s apart: ~1 for its
		-- interval and 0.4 s, 0.95 s, then ?.
		local other, other_st = engine:fake({ expire = false, is_server = false }), engine:state()

		set(fake, "phosphor_burn", 1, 0.2)
		expect(st, fake, "phosphor_burn", -4.55, "~5", "the window")
		set(fake, "phosphor_burn", 1, 0)
		set(other, "phosphor_burn", 1, 0)

		for k = 0, 14 do
			fake:instance("phosphor_burn")._start_time = -20 - k / 10
			other:instance("phosphor_burn")._start_time = -19.7 - k / 10
			expect(st, fake, "phosphor_burn", k <= 9 and -0.55 or true, k <= 9 and "~1" or "?", "over for " .. k / 10)

			if k >= 3 then
				expect(other_st, other, "phosphor_burn", k <= 12 and -0.55 or true, nil, "the other's, over for " .. k / 10 - 0.3)
			end
		end

		fake:clear()

		-- A hot join, the mark at 0 s: a copy that started by its end (2 s) is unknown, a window and a
		-- drain alike, until its start moves past it; with the mark cleared the copies count again.
		fake:clear()
		engine.Status.set_join_anchor(0)
		set(fake, "increase_damage_received_while_staggered", 3, 0.5)
		set(fake, "bleed", 4, 0.5)
		expect(st, fake, "skullcrusher", true, "?", "Skullcrusher from the join")
		expect(st, fake, "bleed", true, "?", "Bleed from the join")

		local renewed = fake:instance("increase_damage_received_while_staggered")

		renewed.__d.start, renewed._start_time = 2.5, 2.5
		expect(st, fake, "skullcrusher", 2.5, "3", "Skullcrusher renewed after the mark")
		engine.Status.set_join_anchor(false)
		expect(st, fake, "bleed", -2.75, "~3", "Bleed without the mark")
		fake:clear()

		-- The peer per poll: a host's extension first, then the client's again.
		local host = engine:fake({ expire = false })

		set(host, "increase_damage_received_while_staggered", 8, 0.5)
		expect(engine:state(), host, "skullcrusher", 2.5, "3", "a host at 8")
		set(fake, "increase_damage_received_while_staggered", 8, 0.5)
		expect(st, fake, "skullcrusher", -2.5, "~3", "the client after a host")

		-- The "~" turned off, on again, off, and without a saved value: an estimate's alone, for a debuff and
		-- a DoT, also one whose text is cached already.
		fake:clear()
		set(fake, "increase_damage_received_while_staggered", 8, 0.5)
		set(fake, "rending_debuff", 4, 0.4)
		set(fake, "bleed_long", 5, 0.2)
		set(fake, "phosphor_burn", 1, 0)

		for k, case in ipairs({ { false, "" }, { true, "~" }, { false, "" }, { engine.UNSET, "~" } }) do
			local label = "the ~ setting, change " .. k

			engine:set("show_time_estimate_symbol", case[1])
			expect(st, fake, "skullcrusher", -2.5, case[2] .. "3", label)
			expect(st, fake, "chordclaw_bleed", -(1.9 + 1.875), case[2] .. "4", label)
			expect(st, fake, "brittleness", 2, "2", label)
			expect(st, fake, "phosphor_burn", true, "?", label)
		end
	end

	local ok, err = pcall(run)

	if not ok then
		return "error: " .. tostring(err)
	end

	return problem
end

-- Sanctification on a client at 0 s, a window and an interval of 1 s: { stacks, the copy's start, its next
-- tick (false: the field is missing), the time worked out by hand, its text, more }, more = { now = the poll's
-- time instead of 0, progress = the copy's instead of the one its start gives, multiplier = its owner's
-- burning-duration multiplier instead of 1, no_start = the field is missing, no_clock = no gameplay clock }.
Mutants.OWN_TICKS = {
	-- Just applied: the first stack goes with the tick at the window's end, 1 s from now.
	{ 1, 0, 1, -1, "~1" },
	{ 2, 0, 1, -2, "~2" },
	{ 20, 0, 1, -20, "~20" },
	{ 2, -0.4, 0.6, -1.6, "~2" },
	-- Renewed between two ticks: the tick at 0.3 s is in the window, the one at 1.3 s takes the first stack.
	{ 2, 0, 0.3, -2.3, "~3" },
	{ 5, -0.5, 0.75, -4.75, "~5" },
	-- A tick 40 ms before the window's end counts as at it, one 60 ms before does not.
	{ 2, 0, 0.96, -1.96, "~2" },
	{ 2, 0, 0.94, -2.94, "~3" },
	-- The window's last 40 ms, its tick fired just now, and the window over: what the stacks still need.
	{ 2, -0.96, 0.999, -2, "~2" },
	{ 2, -1.2, 0.8, -2, "~2" },
	-- Without the tick, the start or the clock: the window and an interval per stack.
	{ 2, 0, false, -3, "~3" },
	{ 2, -0.5, false, -2.5, "~3" },
	{ 2, -0.5, 0.5, -2.5, "~3", { no_start = true } },
	{ 2, -0.5, 0.5, -2.5, "~3", { no_clock = true } },
	-- A longer window of the player's own: 1.03 and 1.4 s end between the ticks at 1 and 2 s, 2 s with one,
	-- also when the ticks came 20 ms early.
	{ 2, 0, 1, -3, "~3", { multiplier = 1.03 } },
	{ 2, 0, 1, -3, "~3", { multiplier = 1.4 } },
	{ 2, 0, 1, -3, "~3", { multiplier = 2 } },
	{ 2, 0, 0.98, -2.98, "~3", { multiplier = 2 } },
	-- The buffs' update has not come for 3 s: never 0 or less.
	{ 2, 0, 1, -1.001, "~2", { now = 3, progress = 0.5 } },
}

-- Puts case `case` of Mutants.OWN_TICKS on `fake`, a client's copy as its update leaves it, and sets the
-- clock of `engine`.
function Mutants.set_own_ticks(engine, fake, case)
	local more = case[6] or {}
	local copy = fake:instance("holy")

	if not copy then
		fake:add("holy", 0)
		copy = fake:instance("holy")
	end

	local d = copy.__d
	local duration = 1 * (more.multiplier or 1)

	d.stacks, copy._template_context.stack_count = case[1], case[1]
	d.multiplier, copy._duration_bonus_multiplier = more.multiplier or 1, more.multiplier or 1
	d.start = case[2]
	copy._start_time = not more.no_start and case[2] or nil
	copy._next_interval_t = case[3] or nil
	d.progress = more.progress or math.max(0, (duration + case[2]) / duration)
	copy._duration_progress = d.progress
	engine.env.t = more.now or 0
	engine.Status.set_clock(not more.no_clock and function()
		return engine.env.t
	end or nil)
end

-- Mutants of the timer model on a client (increment 14): Mutants.client_check catches them, and
-- test_status.lua's case and pair tests too.
Mutants.CLIENT = {
	{
		name = "client: a window is exact at its silent point",
		edits = { { "\t\t\telseif silent or joined or hit and", "\t\t\telseif joined or hit and" } },
	},
	{
		name = "client: a window is exact at its silent point (off by one)",
		edits = { { "local slot, silent, join = S_SLOT[s], stacks >= S_SILENT[s], JOIN_UNTIL",
			"local slot, silent, join = S_SLOT[s], stacks > S_SILENT[s], JOIN_UNTIL" } },
	},
	{
		name = "client: silent_at is not read",
		edits = { { "S_SILENT[s] = template ~= nil and silent_at and silent_at[name] or cap", "S_SILENT[s] = cap" } },
	},
	{
		name = "client: a window run out shows its 0 s",
		edits = { { "window, least = kind == 1 and 0.001 or 0, 0", "window, least = 0, 0" } },
	},
	{
		name = "client: a window run out below its silent point is an estimate",
		edits = { { "\t\t\t\tS_Q[s], S_LEFT[s] = 1, window\n\t\t\tend\n\n\t\t\treturn fallbacks\n",
			"\t\t\t\tS_Q[s], S_LEFT[s], S_FLOOR[s] = window == 0.001 and 2 or 1, window, least\n\t\t\tend\n\n" ..
				"\t\t\treturn fallbacks\n" } },
	},
	{
		name = "client: a copy run out stays about to end",
		edits = { { "\t\t\t\t\tif ago > run_out then\n", "\t\t\t\t\tif false then\n" } },
	},
	{
		name = "client: a copy run out is unknown at once",
		edits = { { "\t\t\t\t\tif ago > run_out then\n", "\t\t\t\t\tif true then\n" } },
	},
	{
		name = "client: a window run out at its silent point is unknown at once",
		edits = { { "local now = not hit and start and poll_time()", "local now = not hit and not silent and start and poll_time()" } },
	},
	{
		name = "client: one stack run out holds its last interval",
		edits = { { "S_RUN_OUT[s] = kind == 1 and RUN_OUT or kind == 2 and cap == 1 and interval + REMOVAL_SLACK",
			"S_RUN_OUT[s] = kind == 1 and RUN_OUT" } },
	},
	{
		name = "client: one stack is unknown before its last interval is over",
		edits = { { "and cap == 1 and interval + REMOVAL_SLACK", "and cap == 1 and REMOVAL_SLACK" } },
	},
	{
		name = "client: several stacks turn unknown",
		edits = { { "kind == 2 and cap == 1 and interval + REMOVAL_SLACK", "kind == 2 and interval + REMOVAL_SLACK" } },
	},
	{
		name = "client: a drain entry takes its soonest source",
		edits = { { "\t\t\t\t\t\tif left > best then\n", "\t\t\t\t\t\tif best == 0 or left < best then\n" } },
	},
	{
		name = "client: Brittleness's minimum leaves out an unknown source",
		edits = { { "\t\t\t\telseif q == 3 then\n\t\t\t\t\treturn true\n", "" } },
	},
	{
		name = "client: an estimate without its ~",
		edits = { { "\t\t\ttext = TIMER.prefix .. -key\n", "\t\t\ttext = tostring(-key)\n" } },
	},
	{
		name = "client: an estimate keeps its ~ when it is turned off",
		edits = { { "\t\t\ttext = TIMER.prefix .. -key\n", "\t\t\ttext = \"~\" .. -key\n" } },
	},
	{
		name = "client: no ~ without a saved value",
		edits = { { "SETTING(\"show_time_estimate_symbol\") == false and \"\" or \"~\"",
			"SETTING(\"show_time_estimate_symbol\") and \"~\" or \"\"" } },
	},
	{
		name = "client: the cached estimates outlive a change of the ~",
		edits = { { "\t\t\ttable_clear(INT_TEXT)\n", "" } },
	},
	{
		name = "client: Sanctification does not count its own ticks",
		edits = { { "E_OWN_TICKS[i] = valid and entry.own_ticks == true", "E_OWN_TICKS[i] = false" } },
	},
	{
		name = "client: every drain counts its own ticks",
		edits = { { "S_OWN_TICKS[s] = kind == 2 and E_OWN_TICKS[i]", "S_OWN_TICKS[s] = kind == 2" } },
	},
	{
		name = "client: the first own tick is the last one in the window",
		edits = { { "math_ceil((window_end - first) / interval)", "math_floor((window_end - first) / interval)" } },
	},
	{
		name = "client: the first own tick is the next one, in the window or not",
		edits = { { "\t\t\t\t\t\tif first < window_end then\n", "\t\t\t\t\t\tif false then\n" } },
	},
	{
		name = "client: own ticks count an interval for every stack",
		edits = { { "left = left + (stacks - 1) * interval", "left = left + stacks * interval" } },
	},
	{
		name = "client: an own tick just before the window's end does not count",
		edits = { { "local window_end = start + duration - slack", "local window_end = start + duration" } },
	},
	{
		name = "client: an own tick near the end of a window that ends between two ticks counts",
		edits = { { "local slack = duration % interval == 0 and TICK_SLACK or 0", "local slack = TICK_SLACK" } },
	},
	{
		name = "client: only a window without a multiplier may end with an own tick",
		edits = { { "local slack = duration % interval == 0 and TICK_SLACK or 0",
			"local slack = duration == interval and TICK_SLACK or 0" } },
	},
	{
		name = "client: own ticks take an interval for a second",
		edits = { { "left = left + (stacks - 1) * interval", "left = left + stacks - 1" } },
	},
	{
		name = "client: own ticks without the copy's start",
		edits = { { "elseif first and start and now then", "elseif first and now then" } },
	},
	{
		name = "client: own ticks without the clock",
		edits = { { "elseif first and start and now then", "elseif first and start then" } },
	},
	{
		name = "client: the window's last moment waits for another own tick",
		edits = { { "\t\t\t\t\tif window <= slack then\n", "\t\t\t\t\tif false then\n" } },
	},
	{
		name = "client: own ticks have no minimum",
		edits = { { "\t\t\t\t\t\tif left < 0.001 then\n", "\t\t\t\t\t\tif false then\n" } },
	},
	{
		name = "client: own ticks without the tick's field",
		edits = { { "elseif first and start and now then", "elseif start and now then" } },
	},
	{
		name = "client: an unknown time shows nothing",
		edits = { { "\t\telseif time == true then\n\t\t\treturn \"?\"\n", "\t\telseif time == true then\n\t\t\treturn \"\"\n" } },
	},
	{
		name = "client: a copy from a hot join counts",
		edits = { { "local joined, hit = join and start and start <= join, false", "local joined, hit = false, false" } },
	},
	{
		name = "client: the peer inverted",
		edits = { { "\t\t\t\tT_SERVER = is_server == true\n", "\t\t\t\tT_SERVER = is_server ~= true\n" } },
	},
	{
		name = "client: the peer kept from the load's first poll",
		edits = { { "\t\t\t\tlocal is_server = ext._is_server\n",
			"\t\t\t\tlocal is_server = TIMER.first_peer\n\n\t\t\t\tif is_server == nil then\n" ..
				"\t\t\t\t\tis_server = ext._is_server\n\t\t\t\t\tTIMER.first_peer = is_server\n\t\t\t\tend\n" } },
	},
}

for _, mutant in ipairs(Mutants.CLIENT) do
	mutant.path = STATUS
	mutant.check = Mutants.client_check
end

-- A poll's short path for an enemy with nothing on it (D2; HealthbarsStatus.lua's poll) on an engine
-- loaded with `sources` (nil: the real one), through each of its guards: what the full path gives,
-- with the same calls and counters. Returns nil or the first problem; an error is a problem too.
function Mutants.quiet_check(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local problem

	local function new(settings, options)
		options = options or {}
		options.sources = sources
		options.settings = settings

		return Engine.new(t, options)
	end

	local function expect(what, actual, expected)
		if problem == nil and actual ~= expected then
			problem = string.format("%s: expected %s, got %s", what, tostring(expected), tostring(actual))
		end
	end

	local function active(engine, st)
		return table.concat(engine:active(st), ",")
	end

	local function counted(Status, where, polls, fallbacks, scanned)
		local c = Status.counters

		expect(where .. ": polls counted", c.polls, polls)
		expect(where .. ": fallbacks counted", c.fallbacks, fallbacks)
		expect(where .. ": buffs scanned", c.buffs_scanned, scanned)
	end

	local ok, err = pcall(function()
		-- 1. The first poll of a load checks the extension's fields, also with nothing on the enemy;
		-- without the _buffs field each poll reads the list through buffs(), one fallback. A buff
		-- without keywords (Skullcrusher's) is found at the next poll, which checks the buff's fields,
		-- and its end at the poll after it; with the keyword entries on and off.
		for _, keyword_entries in ipairs({ true, false }) do
			local where = keyword_entries and "keyword entries on" or "keyword entries off"
			local engine = new({ stagger = true, electrocuted = keyword_entries, weapon_malfunction = keyword_entries })
			local Status, fake, st = engine.Status, engine:fake(), engine:state(engine.BREEDS.gunner)

			fake._buffs = nil
			expect(where .. ": an empty poll's result", engine:poll(st, fake), false)
			expect(where .. ": the extension checked at the first poll", Status.field_check().extension, true)
			expect(where .. ": the check's log", engine.logs[1],
				"Healthbars: the buff extension has no _buffs field; the status indicators call buffs() instead")
			expect(where .. ": no buff checked without a buff", Status.field_check().buff, false)
			expect(where .. ": buffs() calls", fake.calls.buffs, 1)
			counted(Status, where .. ", empty", 1, 1, 0)
			fake:add("increase_damage_received_while_staggered", 0, 2)
			fake:update(0.1)
			expect(where .. ": a buff appears", engine:poll(st, fake), true)
			expect(where .. ": its indicator", active(engine, st), "skullcrusher")
			expect(where .. ": the buff checked at the poll that found it", Status.field_check().buff, true)
			counted(Status, where .. ", a buff", 2, 2, 1)
			fake:remove("increase_damage_received_while_staggered", 2)
			expect(where .. ": the buff ends", engine:poll(st, fake), true)
			expect(where .. ": nothing left", st.n + st.sig_n, 0)
			counted(Status, where .. ", the end", 3, 3, 1)
		end

		-- 2. A keyword without a buff (the extension's keywords, read in every poll): Electrocuted,
		-- without a name, also right after a buff had named it; then without the _keywords field,
		-- through has_any_keyword(), one fallback per keyword entry read (a gunner: both).
		do
			local engine = new({ stagger = true })
			local fake, st = engine:fake(), engine:state(engine.BREEDS.gunner)
			local electrocuted = engine.index.electrocuted

			fake:add("shock_effect", 0)
			fake:update(0.1)
			engine:poll(st, fake)
			expect("a named keyword", st.name[electrocuted], "shock_effect")
			fake:remove("shock_effect")
			fake.__keywords.electrocuted = true
			expect("a keyword without a buff, after a named one", engine:poll(st, fake), true)
			expect("its indicator", active(engine, st), "electrocuted")
			expect("its name", st.name[electrocuted], false)
			fake.__keywords.electrocuted = nil
			expect("the keyword ends", engine:poll(st, fake), true)
			expect("nothing left", st.n + st.sig_n, 0)

			engine = new({ stagger = true })
			fake, st = engine:fake(), engine:state(engine.BREEDS.gunner)
			fake._keywords = nil
			engine:poll(st, fake)
			expect("without _keywords: has_any_keyword() calls", fake.calls.has_any_keyword, 2)
			counted(engine.Status, "without _keywords, empty", 1, 2, 0)
			fake.__keywords.electrocuted = true
			expect("without _keywords: a keyword without a buff", engine:poll(st, fake), true)
			expect("without _keywords: its indicator", active(engine, st), "electrocuted")
			counted(engine.Status, "without _keywords, a keyword", 2, 4, 0)
		end

		-- 3. Stagger without buffs in each combo (only the debuffs show it), its time, its end; and
		-- each due poll asks the provider once while the debuffs show.
		do
			local engine = new({ stagger = true })
			local stagger = engine.index.stagger

			for combo = 1, 3 do
				local where = "Stagger, combo " .. combo
				local shown = combo ~= 2
				local fake, st = engine:fake(), engine:state()
				local calls = engine.stagger_calls

				engine.stagger_active, engine.stagger_left = true, 1.5
				expect(where .. ": the result", engine:poll(st, fake, combo), shown)
				expect(where .. ": the indicators", active(engine, st), shown and "stagger" or "")
				expect(where .. ": provider calls", engine.stagger_calls - calls, shown and 1 or 0)

				if shown then
					expect(where .. ": its time", st.time[stagger], 1.5)
					engine.stagger_left = 0.5
					expect(where .. ": another time is no visibility change", engine:poll(st, fake, combo), false)
					expect(where .. ": the new time", st.time[stagger], 0.5)
				end

				engine.stagger_active = false
				expect(where .. ": its end", engine:poll(st, fake, combo), shown)
				expect(where .. ": nothing left", st.n + st.sig_n, 0)
			end

			-- 4. A poll that finds nothing marks slots that still show something (commit's rule), here
			-- after the flag was cleared without a write.
			local fake, st = engine:fake(), engine:state()

			engine.stagger_active = true
			engine:poll(st, fake)
			engine.Status.mark_shown(st)
			engine.stagger_active = false
			engine:poll(st, fake)
			st.dirty = false
			engine:poll(st, fake)
			expect("the slots still show Stagger: marked", st.dirty, true)
		end

		-- 5. A provider entry that applies to armoured breeds only (a registry of the tests'): asked
		-- for those only.
		do
			local registry = {}

			for i, entry in ipairs(new({}).Status.DEFAULT_REGISTRY) do
				registry[i] = entry
			end

			registry[#registry + 1] = { id = "stagger_armoured", category = "debuff", toggle = "stagger",
				relevance = "armoured", rule = "provider", provider = "stagger", text = { _ = "none" },
				color = { 255, 95, 152, 180 } }

			local engine = new({ stagger = true }, { registry = registry })

			engine.stagger_active = true

			for _, case in ipairs({ { "poxwalker", "stagger", 1 }, { "executor", "stagger,stagger_armoured", 2 } }) do
				local st, calls = engine:state(engine.BREEDS[case[1]]), engine.stagger_calls

				engine:poll(st, engine:fake())
				expect(case[1] .. ": the indicators", active(engine, st), case[2])
				expect(case[1] .. ": provider calls", engine.stagger_calls - calls, case[3])
			end
		end

		-- 6. Without a buff list and its getter the buff indicators go off at the first poll, and no
		-- poll reads the list again; Stagger and the keywords still work. A buff without its name
		-- turns them off too, and later polls read no buff.
		do
			local engine = new({ stagger = true })
			local fake, st = engine:fake(), engine:state(engine.BREEDS.gunner)

			fake._buffs, fake.buffs = nil, false
			engine:poll(st, fake)
			expect("no buff list: buffs off", engine.Status.field_check().buffs_off, true)
			engine.stagger_active = true
			engine:poll(st, fake)
			fake.__keywords.electrocuted = true
			engine:poll(st, fake)
			expect("no buff list: Stagger and a keyword", active(engine, st), "stagger,electrocuted")
			engine.stagger_active = false
			fake.__keywords.electrocuted = nil
			engine:poll(st, fake)
			expect("no buff list: their end", st.n + st.sig_n, 0)

			engine = new({ stagger = true })
			fake, st = engine:fake(), engine:state(engine.BREEDS.gunner)
			fake:add("bleed", 0, 3)
			fake:update(0.1)
			fake._buffs[1]._template_name, fake._buffs[1].template_name = nil, false
			engine:poll(st, fake)
			expect("a buff without its name: buffs off", engine.Status.field_check().buffs_off, true)
			engine.stagger_active = true

			for _ = 1, 3 do
				engine:poll(st, fake)
			end

			expect("a buff without its name: Stagger alone", active(engine, st), "stagger")
			counted(engine.Status, "a buff without its name", 4, 0, 0)
		end
	end)

	if problem == nil and not ok then
		return "raised: " .. tostring(err)
	end

	return problem
end

-- Mutants of a poll's short path for an enemy with nothing on it (D2): each of its guards dropped
-- or turned, and the parts of the poll the short path moved. quiet_check catches every one on the
-- engine alone; `twin` marks those the R3 twin (tests/Healthbars/test_r_parity.lua) catches too:
-- "both" in each renderer's states, "counters" in the engine's counters, which they share.
Mutants.QUIET = {
	{ name = "short path: taken with a buff on the enemy", twin = "both",
		edits = { { "\tif buff == nil then\n\t\tlocal quiet = true\n", "\tif true then\n\t\tlocal quiet = true\n" } } },
	{ name = "short path: the keywords are not looked at", twin = "both",
		edits = { { "\t\tif WANT_NAMES[combo] then\n\t\t\tlocal keywords = ext._keywords\n",
			"\t\tif false then\n\t\t\tlocal keywords = ext._keywords\n" } } },
	{ name = "short path: an extension without the _keywords field counts as without keywords", twin = "both",
		edits = { { "quiet = keywords ~= nil and next(keywords) == nil", "quiet = keywords == nil or next(keywords) == nil" } } },
	{ name = "short path: the providers do not run", twin = "both",
		edits = { { "for k = 1, P_N[combo] do", "for k = 1, 0 do" } } },
	{ name = "short path: a provider entry's relevance is ignored",
		edits = { { "\t\t\t\tif relevance[i] then\n\t\t\t\t\tlocal active, seconds_left = E_PROVIDER[i](unit)\n",
			"\t\t\t\tdo\n\t\t\t\t\tlocal active, seconds_left = E_PROVIDER[i](unit)\n" } } },
	{ name = "short path: the provider lists are not the combo's own", twin = "both",
		edits = { { "ROUTE_NEXT[combo], P_LIST[combo]", "ROUTE_NEXT[combo], P_LIST[1]" } } },
	{ name = "short path: an effect's end is not committed", twin = "both",
		edits = { { "if n > 0 or st.sig_n > 0 then", "if n > 0 then" } } },
	{ name = "short path: slots that still show something are not marked",
		edits = { { "\t\t\tif st.shown_n ~= 0 then\n\t\t\t\tst.dirty = true\n\t\t\tend\n", "" } } },
	{ name = "short path: the poll is not counted", twin = "counters",
		edits = { { "\t\t\tc.polls = c.polls + 1\n\t\t\tc.fallbacks = c.fallbacks + fallbacks\n",
			"\t\t\tc.fallbacks = c.fallbacks + fallbacks\n" } } },
	{ name = "short path: the getter's read of the buff list is not counted", twin = "counters",
		edits = { { "\t\t\tc.fallbacks = c.fallbacks + fallbacks\n\n\t\t\tif n > 0", "\n\t\t\tif n > 0" } } },
	{ name = "short path: before the extension's field check",
		edits = {
			{ "\tif not EXT_CHECKED then\n\t\tcheck_extension(ext)\n\tend\n\n\t-- Added to the counters once, at the end.\n",
				"\t-- Added to the counters once, at the end.\n" },
			{ "\tlocal g_name = G_NAME\n\n\tfor g = 1, NUM_GROUPS do",
				"\tif not EXT_CHECKED then\n\t\tcheck_extension(ext)\n\tend\n\n\tlocal g_name = G_NAME\n\n\tfor g = 1, NUM_GROUPS do" },
		} },
	{ name = "the buff list is read with the buff indicators off",
		edits = { { "\tif not BUFFS_OFF then\n\t\tbuffs = ext._buffs\n", "\tif true then\n\t\tbuffs = ext._buffs\n" } } },
	{ name = "the keyword names are not reset without a buff", twin = "both",
		edits = { { "\tlocal g_name = G_NAME\n\n\tfor g = 1, NUM_GROUPS do\n\t\tg_name[g] = false\n\tend\n\n\tif buff ~= nil then\n",
			"\tlocal g_name = G_NAME\n\n\tif buff ~= nil then\n\t\tfor g = 1, NUM_GROUPS do\n\t\t\tg_name[g] = false\n\t\tend\n\n" } } },
}

for _, mutant in ipairs(Mutants.QUIET) do
	mutant.path, mutant.engine, mutant.check = STATUS, true, Mutants.quiet_check
end

-- The five effects the setting Warn before effects end is for (#160): the entry, a source of it with a stack
-- count below its silent point (false: it has none) and at it, and the setting that turns it off.
Mutants.WARNED = {
	{ id = "phosphor_burn", name = "phosphor_burn", few = false, many = 1, toggle = "phosphor_burn" },
	{ id = "brittleness", name = "rending_debuff", few = 4, many = 16, toggle = "brittleness_indicator" },
	{ id = "skullcrusher", name = "increase_damage_received_while_staggered", few = 3, many = 8, toggle = "skullcrusher" },
	{ id = "thunderstrike", name = "increase_impact_received_while_staggered", few = 3, many = 8,
		toggle = "thunderstrike" },
	{ id = "empyric_shock", name = "psyker_force_staff_quick_attack_debuff", few = 2, many = 5,
		toggle = "empyric_shock" },
}

-- Brittleness from several sources, `within` the slider's seconds: { what, within, { { source, stacks, seconds
-- left }, ... }, whether it warns }. The percent of a stack (fixtures/buff_templates.lua): rending_debuff and the
-- saw's 2.5, rending_debuff_medium 10, rending_burn_debuff 1, the phosphor pistol's 15, the shotgun's 25, the Mortis
-- grenade's 75 without an end.
do
	local REND, MEDIUM, FLAME, SAW = "rending_debuff", "rending_debuff_medium", "rending_burn_debuff", "saw_rending_debuff"
	local PHOSPHOR, SHELL = "phosphor_rending_debuff", "shotgun_special_rending_debuff"
	local GRENADE = "hordes_buff_grenade_explosion_applies_rending_debuff_effect"

	Mutants.SHARES = {
		{ "40 % that end beside 15 % that last", 2, { { REND, 16, 1 }, { PHOSPHOR, 1, 15 } }, true },
		{ "1 % that ends beside 40 % that last", 2, { { FLAME, 1, 1 }, { REND, 16, 4.5 } }, false },
		{ "40 % in their last frame beside 1 % that ends after them", 2, { { REND, 16, 0 }, { FLAME, 1, 1 } }, true },
		{ "15 % that end beside 40 % that last", 2, { { REND, 16, 4.5 }, { PHOSPHOR, 1, 1 } }, false },
		{ "exactly half, 20 of 40 %", 2, { { REND, 8, 1 }, { MEDIUM, 2, 4 } }, true },
		{ "a little less than half, 17.5 of 37.5 %", 2, { { REND, 7, 1 }, { MEDIUM, 2, 4 } }, false },
		{ "a little more than half, 22.5 of 42.5 %", 2, { { REND, 9, 1 }, { MEDIUM, 2, 4 } }, true },
		-- Untimed: the Mortis grenade's 75 % stay.
		{ "20 % that end beside the grenade's 75 %", 2, { { REND, 8, 1 }, { GRENADE, 1 } }, false },
		{ "the grenade's 75 % alone", 4, { { GRENADE, 1 } }, false },
		-- Above 100 % in sum, of which 100 show: 177.5 % that show as 100 and then as 75, 137.5 % that go down to 35
		-- and to 55, 170 % of which 100 stay.
		{ "102.5 % that end beside the grenade's 75 %", 2, { { REND, 16, 1 }, { SAW, 15, 1.5 }, { SHELL, 1, 0.5 },
			{ GRENADE, 1 } }, false },
		{ "102.5 % that end beside 35 % that last", 2, { { REND, 16, 1 }, { SAW, 15, 1.5 }, { SHELL, 1, 0.5 },
			{ PHOSPHOR, 1, 9 }, { MEDIUM, 2, 4 } }, true },
		{ "82.5 % that end beside 55 % that last", 2, { { REND, 16, 4.5 }, { PHOSPHOR, 1, 9 }, { SAW, 15, 1.5 },
			{ SHELL, 1, 0.5 }, { MEDIUM, 2, 1 } }, false },
		{ "20 % that end beside the grenade's 150 %", 2, { { MEDIUM, 2, 1 }, { GRENADE, 2 } }, false },
		-- Stacks past the most that count (20 of the flame's).
		{ "20 % of 40 stacks that end beside 30 % that last", 2, { { FLAME, 40, 1 }, { REND, 12, 4 } }, false },
		{ "20 % that end beside 20 % of 40 stacks that last", 2, { { REND, 8, 1 }, { FLAME, 40, 4 } }, true },
		-- Several that end, one after another.
		{ "40 of 65 % within 2 s", 2, { { REND, 8, 1 }, { MEDIUM, 2, 1.9 }, { SHELL, 1, 2.5 } }, true },
		{ "20 of 45 % within 2 s", 2, { { REND, 4, 1 }, { SAW, 4, 1.9 }, { SHELL, 1, 2.5 } }, false },
		{ "all 45 % within 3 s", 3, { { REND, 4, 1 }, { SAW, 4, 1.9 }, { SHELL, 1, 2.5 } }, true },
		{ "20 of 60 % within 3 s", 3, { { MEDIUM, 2, 2.9 }, { REND, 16, 3.1 } }, false },
		{ "all 60 % within 4 s", 4, { { MEDIUM, 2, 2.9 }, { REND, 16, 3.1 } }, true },
	}
end

-- One step of state `st` as the callers make it (HealthbarsRecords.lua's poll_due): Status.step, then
-- Status.warn_step at the HUD's time `hud` (default: 5,000 s after the engine's) while the setting is on or a warning
-- is. The slots are written after each. Returns whether warn_step marked them.
function Mutants.warn_step(engine, st, fake, combo, hud)
	local Status = engine.Status

	engine:refresh()
	Status.step(st, fake, "unit", combo or 3)
	Status.mark_shown(st)

	if Status.warn_within or st.warned then
		Status.warn_step(st, hud or engine.env.t + 5000)
	end

	local marked = st.dirty

	Status.mark_shown(st)

	return marked
end

-- The ids of the entries of `st` that warn, in registry order.
function Mutants.warnings(engine, st)
	local ids = {}

	for i = 1, engine.Status.COUNT do
		if st.warn[i] then
			ids[#ids + 1] = engine.Status.IDS[i]
		end
	end

	return table.concat(ids, ",")
end

-- `stacks` stacks of `name` on `fake` with `left` seconds until they are gone at the engine's time (nil: a
-- template without a duration; below 0: over for so long, on a client), in the fake's own timing: a drain with one
-- stack goes with its first tick after the window.
function Mutants.set_left(engine, fake, name, stacks, left)
	local now, template = engine.env.t, engine.fixture.templates[name]

	fake:set_stacks(name, stacks, now)

	local buff = fake:instance(name)
	local lasts = template.duration

	if lasts then
		if template.interval_stack_removal then
			lasts = math.ceil(lasts / template.interval) * template.interval
		end

		buff.__d.start = now - (lasts - left)
	end

	fake:update(now)
end

-- The warning before an effect's end (the setting Warn before effects end, #160) of an engine loaded with `sources`
-- (nil: the real one), worked out by hand: which effects have it, the seconds (exactly at them it is on), its start,
-- what ends it and which of it marks the slots, a client's estimates and unknown times, Brittleness from several
-- sources (Mutants.SHARES), the setting turned on, off and moved, whose hits a client reads for it, a state reused.
-- Returns nil or the first problem; an error is a problem too.
function Mutants.warning_check(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local put = Mutants.set_left
	local SKULL = "increase_damage_received_while_staggered"
	local problem

	local function new(settings, options)
		options = options or {}
		options.sources, options.settings = sources, settings or { expiry_warning = true }

		return Engine.new(t, options)
	end

	local function expect(what, actual, expected)
		if problem == nil and actual ~= expected then
			problem = string.format("%s: expected %s, got %s", what, tostring(expected), tostring(actual))
		end
	end

	-- One step: the effects that warn after it, whether warn_step marked the slots and, for one of them (`id`), the
	-- HUD's time its warning began.
	local function step(engine, st, fake, what, warned, marked, id, since)
		local did = Mutants.warn_step(engine, st, fake)

		expect(what .. ": warns", Mutants.warnings(engine, st), warned)
		expect(what .. ": st.warned", st.warned, warned ~= "")
		expect(what .. ": marks the slots", did, marked)

		if id then
			expect(what .. ": since", st.warn[engine.index[id]], since)
		end
	end

	local function run()
		-- 1. Which effects have it, and each at 2, 3 and 4 s: on with exactly so many seconds left, off with a little
		-- more, on a host.
		do
			local engine = new()
			local ids = {}

			for _, entry in ipairs(engine.Status.REGISTRY) do
				ids[#ids + 1] = entry.warn and entry.id or nil
			end

			expect("the effects with a warning", table.concat(ids, ","),
				"phosphor_burn,brittleness,skullcrusher,thunderstrike,empyric_shock")

			for _, case in ipairs(Mutants.WARNED) do
				for within = 2, 4 do
					local fake, st = engine:fake({ expire = false }), engine:state()
					local what = case.id .. " at " .. within .. " s"

					engine:set("expiry_warning_seconds", within)
					put(engine, fake, case.name, case.many, within + 0.01)
					step(engine, st, fake, what .. ", a little more left", "", false)
					-- Phosphor Burn's ticks are no exact binary fractions.
					put(engine, fake, case.name, case.many, case.id == "phosphor_burn" and within - 0.01 or within)
					step(engine, st, fake, what .. ", as much left", case.id, true, case.id, 5000)
					put(engine, fake, case.name, case.many, 0.05)
					step(engine, st, fake, what .. ", nearly over", case.id, false, case.id, 5000)
				end
			end
		end

		-- 2. Skullcrusher on a host, second by second: its start stays, a renewal, the end, a clear, its category or
		-- its indicator off and the setting off end it, each once; a step without a change marks nothing.
		do
			local engine = new()
			local fake, st = engine:fake(), engine:state()

			local function at(now, what, ...)
				engine:at(now, fake)
				step(engine, st, fake, what .. " (" .. now .. " s)", ...)
			end

			for _, key in ipairs({ "warn", "warn_slot" }) do
				expect("a new state's " .. key, #st[key], engine.Status.COUNT)
			end

			expect("a new state's warned", st.warned, false)
			at(0, "nothing on the enemy", "", false)
			fake:add(SKULL, 0, 3)
			at(0, "just applied", "", false)
			at(2.9, "2.1 s left", "", false)
			at(3, "2 s left", "skullcrusher", true, "skullcrusher", 5003)
			at(3.1, "still on", "skullcrusher", false, "skullcrusher", 5003)
			at(4.9, "to the end", "skullcrusher", false, "skullcrusher", 5003)
			fake:refresh(SKULL, 4.9)
			at(5, "renewed", "", true)
			at(5.1, "still renewed", "", false)
			at(8, "again", "skullcrusher", true, "skullcrusher", 5008)
			fake:add(SKULL, 8)
			at(8.1, "a stack gained", "", true)
			at(11.5, "again", "skullcrusher", true, "skullcrusher", 5011.5)
			at(13.1, "over", "", true)
			at(13.2, "still over", "", false)
			fake:add(SKULL, 20, 2)
			at(23.5, "another", "skullcrusher", true, "skullcrusher", 5023.5)

			-- Beside another indicator, so the list does not empty.
			fake:add("bleed", 23.5, 3)
			at(23.6, "Bleed with it", "skullcrusher", false, "skullcrusher", 5023.5)
			fake:remove(SKULL, 2)
			at(23.7, "Bleed alone", "", true)
			fake:add(SKULL, 20, 2)

			-- The categories: none shown (Status.step clears), the DoTs alone, both.
			at(23.8, "back", "skullcrusher", true, "skullcrusher", 5023.8)
			engine:at(23.9, fake)
			expect("no category marks the slots", Mutants.warn_step(engine, st, fake, 0), true)
			expect("no category", Mutants.warnings(engine, st) .. tostring(st.warned), "false")
			expect("still no category marks nothing", Mutants.warn_step(engine, st, fake, 0), false)
			at(24, "both categories", "skullcrusher", true, "skullcrusher", 5024)
			expect("the DoTs alone mark the slots", Mutants.warn_step(engine, st, fake, 2), true)
			expect("the DoTs alone", Mutants.warnings(engine, st) .. tostring(st.warned), "false")
			at(24.1, "both again", "skullcrusher", true, "skullcrusher", 5024.1)

			-- Its indicator off and on.
			engine:set("skullcrusher", false)
			at(24.2, "its indicator off", "", true)
			at(24.3, "still off", "", false)
			engine:set("skullcrusher", true)
			at(24.4, "its indicator on", "skullcrusher", true, "skullcrusher", 5024.4)

			-- The setting off while it warns: st.warned stays until the next step, which ends it.
			engine:set("expiry_warning", false)
			engine:refresh()
			expect("the setting off: within", engine.Status.warn_within, false)
			expect("the setting off, before a step", st.warned, true)
			at(24.5, "the setting off", "", true)
			at(24.6, "still off", "", false)
			expect("no time read", st.time[engine.index.skullcrusher], false)
			engine:set("expiry_warning", engine.UNSET)
			at(24.7, "without a saved value", "", false)
			engine:set("expiry_warning", true)
			at(24.8, "the setting on", "skullcrusher", true, "skullcrusher", 5024.8)

			-- A state reused is as new.
			st.warn_slot[engine.index.skullcrusher] = 9
			engine.Status.reset_state(st, engine.BREEDS.executor, 0)
			expect("a state reused", Mutants.warnings(engine, st) .. tostring(st.warned), "false")
			expect("a state reused: its slot", st.warn_slot[engine.index.skullcrusher], false)
			at(24.9, "another enemy", "skullcrusher", true, "skullcrusher", 5024.9)

			-- The slider, and its default without a saved value.
			fake:refresh(SKULL, 30)
			at(31.5, "3.5 s left, the slider at 2", "", true)
			engine:set("expiry_warning_seconds", 4)
			at(31.6, "the slider at 4", "skullcrusher", true, "skullcrusher", 5031.6)
			engine:set("expiry_warning_seconds", 3)
			at(31.7, "the slider at 3", "", true)
			at(32.1, "2.9 s left", "skullcrusher", true, "skullcrusher", 5032.1)
			-- Its steps are 0.1 s; the page saves 2 + 7 x 0.1, not quite 2.7.
			engine:set("expiry_warning_seconds", 2 + 7 * 0.1)
			at(32.25, "2.75 s left, the slider at 2.7", "", true)
			at(32.35, "2.65 s left, the slider at 2.7", "skullcrusher", true, "skullcrusher", 5032.35)
			engine:set("expiry_warning_seconds", engine.UNSET)
			at(32.4, "the slider without a saved value", "", true)
			engine:set("expiry_warning_seconds", "4")
			at(32.5, "a damaged saved value", "", false)
			at(33, "2 s left without a saved value", "skullcrusher", true, "skullcrusher", 5033)
		end

		-- 3. On a client: an estimate counts, at the cap from the copy and from a hit, which renews it; a copy just
		-- run out is about to end; a time that turned to "?" ends it, and so does a copy that came with a hot join.
		do
			local engine = new()
			local fake, st = engine:fake({ expire = false, is_server = false }), engine:state()
			local skullcrusher, phosphor = engine.index.skullcrusher, engine.index.phosphor_burn
			local AXE = Engine.wielding(Engine.item("skull"))

			engine:at(10, fake)
			put(engine, fake, SKULL, 8, 2.5)
			step(engine, st, fake, "an estimate of 2.5 s", "", false)
			expect("an estimate", st.time[skullcrusher], -2.5)
			engine:at(11, fake)
			step(engine, st, fake, "an estimate of 1.5 s", "skullcrusher", true, "skullcrusher", 5011)
			engine:note(st, { profile = "light_combatsword", damage = 40, type = "melee", attacker = AXE }, 11.5)
			step(engine, st, fake, "renewed by a hit", "", true)
			engine:at(15, fake)
			step(engine, st, fake, "1.5 s of the hit's 5", "skullcrusher", true, "skullcrusher", 5015)
			engine:at(17, fake)
			step(engine, st, fake, "over for 0.5 s", "skullcrusher", false, "skullcrusher", 5015)
			engine:at(17.2, fake)
			step(engine, st, fake, "over for 0.7 s, unknown", "", true)
			expect("unknown", st.time[skullcrusher], true)
			fake:clear()
			engine:poll(st, fake)

			-- Below its cap the copy's own window.
			put(engine, fake, SKULL, 3, 1)
			step(engine, st, fake, "3 stacks with 1 s left", "skullcrusher", true, "skullcrusher", 5017.2)
			engine.Status.set_join_anchor(engine.env.t)
			step(engine, st, fake, "from a hot join", "", true)
			engine.Status.set_join_anchor(false)
			fake:clear()
			engine:poll(st, fake)

			-- Phosphor Burn: its window and an interval of 0.55 s, then 0.55 s for up to 0.95 s.
			fake:add("phosphor_burn", 81.4)
			engine:at(100, fake)
			step(engine, st, fake, "Phosphor Burn, 1.4 s of its window left", "phosphor_burn", true, "phosphor_burn", 5100)
			expect("Phosphor Burn's estimate", math.abs(st.time[phosphor] + 1.95) < 1e-9, true)
			engine:at(102.2, fake)
			step(engine, st, fake, "Phosphor Burn, over for 0.8 s", "phosphor_burn", false, "phosphor_burn", 5100)
			engine:at(102.4, fake)
			step(engine, st, fake, "Phosphor Burn, unknown", "", true)
		end

		-- 4. Brittleness from several sources (Mutants.SHARES), on a host and on a client; each on an enemy of its
		-- own, polled after another whose 40 % have 4.5 s left.
		for _, is_server in ipairs({ true, false }) do
			local engine = new()
			local other, other_st = engine:fake({ expire = false, is_server = is_server }), engine:state()

			put(engine, other, "rending_debuff", 15, 4.5)

			for _, case in ipairs(Mutants.SHARES) do
				local fake, st = engine:fake({ expire = false, is_server = is_server }), engine:state()

				engine:set("expiry_warning_seconds", case[2])

				for _, source in ipairs(case[3]) do
					put(engine, fake, source[1], source[2], source[3])
				end

				step(engine, other_st, other, "the other enemy", "", false)
				step(engine, st, fake, case[1] .. (is_server and ", host" or ", client"), case[4] and "brittleness" or "",
					case[4])
			end

			-- What the enemy no longer has counts for nothing.
			local fake, st = engine:fake({ expire = false, is_server = is_server }), engine:state()

			engine:set("expiry_warning_seconds", 2)
			put(engine, fake, "rending_burn_debuff", 1, 1)
			put(engine, fake, "rending_debuff", 15, 4)
			step(engine, st, fake, "1 % beside 37.5 %", "", false)
			fake:remove("rending_debuff", 15)
			step(engine, st, fake, "1 % alone", "brittleness", true)
		end

		-- 5. A client reads the hits for it, a host none; only for an indicator that is on.
		do
			local engine = new({})
			local Status = engine.Status

			engine.env.t = 70

			for _, case in ipairs({ { "off", false, nil }, { "on", true, 70 }, { "off again", false, nil } }) do
				engine:set("expiry_warning", case[2])
				engine:refresh()
				expect("the hits with the setting " .. case[1], Status.report_time(false), case[3])
				expect("a host's hits with the setting " .. case[1], Status.report_time(true), nil)
			end

			engine:set("expiry_warning", true)

			for _, case in ipairs(Mutants.WARNED) do
				engine:set(case.toggle, false)
			end

			engine:refresh()
			expect("the hits with the five off", Status.report_time(false), nil)

			for _, case in ipairs(Mutants.WARNED) do
				engine:set(case.toggle, true)
				engine:refresh()
				expect("the hits with " .. case.id .. " alone", Status.report_time(false), 70)
				engine:set(case.toggle, false)
			end
		end

		-- The Psykhanium's full debug display shows effects whose indicators are off: they warn too, and need the hits.
		do
			local settings = { expiry_warning = true }

			for _, case in ipairs(Mutants.WARNED) do
				settings[case.toggle] = false
			end

			for _, full_debug in ipairs({ true, false }) do
				local engine = new(settings, { full_debug = full_debug })
				local fake, st = engine:fake({ expire = false }), engine:state()
				local what = full_debug and "full debug" or "every indicator off"

				for _, case in ipairs(Mutants.WARNED) do
					put(engine, fake, case.name, case.many, 1)
				end

				step(engine, st, fake, what, full_debug and "phosphor_burn,brittleness,skullcrusher,thunderstrike,empyric_shock" or
					"", full_debug)
				expect(what .. ": the hits", engine.Status.report_time(false), full_debug and 0 or nil)
			end
		end

		-- 6. Every other effect with half a second left, in Time (s), never warns; nor does a registry's entry that
		-- asks for a warning without a time of the timer model's (Stagger, a keyword, Increased damage taken).
		do
			local default = new().Status.DEFAULT_REGISTRY
			local asking = {}

			for i, entry in ipairs(default) do
				asking[i] = entry

				if not entry.time then
					asking[i] = setmetatable({}, { __index = entry })

					for key, value in pairs(entry) do
						asking[i][key] = value
					end

					asking[i].warn = true
				end
			end

			local settings = { expiry_warning = true, expiry_warning_seconds = 4, stagger = true, bleed_display = "time",
				chordclaw_bleed_display = "time", burn_display = "time", sanctification_display = "time",
				warpfire_display = "time", toxin_display = "time" }

			for _, registry in ipairs({ default, asking }) do
				local engine = new(settings, { registry = registry })
				local fake, st = engine:fake({ expire = false }), engine:state(engine.BREEDS.gunner)
				local own, timed = {}, 0

				for _, case in ipairs(Mutants.WARNED) do
					for _, source in ipairs(engine.Status.REGISTRY[engine.index[case.id]].sources) do
						own[source[1]] = true
					end
				end

				for _, name in ipairs(engine.fixture.names) do
					if not own[name] then
						fake:add(name, 0)

						if engine.fixture.templates[name].duration then
							fake:set_progress(name, 0.5 / engine.fixture.templates[name].duration, 0)
						end
					end
				end

				fake:update(0)
				engine.stagger_active, engine.stagger_left = true, 0.5
				step(engine, st, fake, "every other effect", "", false)

				for i = 1, engine.Status.COUNT do
					local time = st.on[i] and st.time[i]

					timed = timed + (type(time) == "number" and math.abs(time) <= 4 and 1 or 0)
				end

				-- Bleed, Chordclaw Bleed, Burn, Sanctification, Warpfire, Toxin and Stagger.
				expect("other effects about to end", timed, 7)
				expect("other effects shown", st.n, 11)
			end
		end

		-- 7. Without the buffs' progress (the field check) no time is known, so nothing warns.
		do
			local engine = new()
			local fake, st = engine:fake({ expire = false }), engine:state()

			put(engine, fake, SKULL, 3, 1)
			put(engine, fake, "phosphor_burn", 1, 1)

			for _, buff in ipairs(fake._buffs) do
				local class = getmetatable(buff)

				buff._duration_progress = nil
				setmetatable(buff, { __index = function(_, key)
					return key ~= "duration_progress" and class[key] or nil
				end })
			end

			step(engine, st, fake, "without the progress", "", false)
			expect("without the progress: shown", st.n, 2)
			expect("without the progress: the setting stays on", engine.Status.warn_within, 2)
		end
	end

	local ok, err = pcall(run)

	if problem == nil and not ok then
		return "error: " .. tostring(err)
	end

	return problem
end

-- Mutants of the warning before an effect's end (#160): Mutants.warning_check catches them on the engine alone.
Mutants.WARNING = {
	{ name = "warning: off with exactly the slider's seconds left",
		edits = { { "left ~= true and left <= within and", "left ~= true and left < within and" } } },
	{ name = "warning: a client's estimates do not count",
		edits = { { "left <= within and left >= -within and", "left <= within and left > 0 and" } } },
	{ name = "warning: every estimate is about to end",
		edits = { { "left <= within and left >= -within and", "left <= within and" } } },
	{ name = "warning: an unknown time is about to end",
		edits = { { "local left = active and on[i] and time[i]\n",
			"local left = active and on[i] and (time[i] == true and 0.001 or time[i])\n" } } },
	{ name = "warning: its start moves on",
		edits = { { "\t\t\t\tif not warn[i] then\n\t\t\t\t\twarn[i] = t\n",
			"\t\t\t\tif warn[i] ~= t then\n\t\t\t\t\twarn[i] = t\n" } } },
	{ name = "warning: its start does not mark the slots",
		edits = { { "\t\t\t\t\twarn[i] = t\n\t\t\t\t\tst.dirty = true\n", "\t\t\t\t\twarn[i] = t\n" } } },
	{ name = "warning: its end does not mark the slots",
		edits = { { "\t\t\t\twarn[i] = false\n\t\t\t\tst.dirty = true\n", "\t\t\t\twarn[i] = false\n" } } },
	{ name = "warning: every step marks the slots",
		edits = { { "\t\tst.warned = warned\n", "\t\tst.warned, st.dirty = warned, st.dirty or warned\n" } } },
	{ name = "warning: a clear leaves it on",
		edits = { { "local active = within and st.n > 0\n", "local active = within\n" } } },
	{ name = "warning: an effect that is gone leaves it on",
		edits = { { "local left = active and on[i] and time[i]\n", "local left = active and time[i]\n" } } },
	{ name = "warning: the setting turned off leaves it on",
		edits = { { "\t\tlocal active = within and st.n > 0\n", "\t\tif not within then\n\t\t\treturn\n\t\tend\n\n" ..
			"\t\tlocal active = st.n > 0\n" } } },
	{ name = "warning: st.warned stays",
		edits = { { "\t\tst.warned = warned\n", "\t\tst.warned = st.warned or warned\n" } } },
	{ name = "warning: Brittleness warns for its soonest source, whatever it holds",
		edits = { { "(E_SOLO[i] or half_ends(i, within))", "true" } } },
	{ name = "warning: exactly half of Brittleness is too little",
		edits = { { "math_min(stays, most) * 2 <= math_min(all, most)", "math_min(stays, most) * 2 < math_min(all, most)" } } },
	{ name = "warning: Brittleness's share of the sum above 100 %",
		edits = { { "math_min(stays, most) * 2 <= math_min(all, most)", "stays * 2 <= all" } } },
	{ name = "warning: what stays of Brittleness above 100 %",
		edits = { { "math_min(stays, most) * 2 <= math_min(all, most)", "math_min(stays, most) * 2 <= all" } } },
	{ name = "warning: Brittleness's stacks past the most that count",
		edits = { { "local percent = (stacks > cap and cap or stacks) * S_PER[s]\n",
			"local percent = stacks * S_PER[s]\n" } } },
	{ name = "warning: Brittleness's sources of an earlier poll count",
		edits = { { "\t\tfor s = E_FIRST[i], E_LAST[i] do\n\t\t\tif S_GEN[s] == gen then\n\t\t\t\tlocal stacks = S_STACKS[s]\n",
			"\t\tfor s = E_FIRST[i], E_LAST[i] do\n\t\t\tif gen then\n\t\t\t\tlocal stacks = S_STACKS[s]\n" } } },
	{ name = "warning: the grenade's Brittleness ends",
		edits = { { "if not (S_KIND[s] > 0 and (S_Q[s] == 0 or S_LEFT[s] <= within)) then",
			"if not (S_LEFT[s] <= within) then" } } },
	{ name = "warning: Brittleness's sources that end after the slider's seconds go too",
		edits = { { "if not (S_KIND[s] > 0 and (S_Q[s] == 0 or S_LEFT[s] <= within)) then",
			"if not (S_KIND[s] > 0) then" } } },
	{ name = "warning: the times are read in Time (s) alone",
		edits = { { "\t\t\t\tif ENABLED[i] then\n\t\t\t\t\tWANT_TIME[i] = true\n",
			"\t\t\t\tif false then\n\t\t\t\t\tWANT_TIME[i] = true\n" } } },
	{ name = "warning: an effect that only the full debug display shows never warns",
		edits = { { "\t\t\t\tif ENABLED[i] then\n\t\t\t\t\tWANT_TIME[i] = true\n",
			"\t\t\t\tif SETTING(E_TOGGLE[i]) == true then\n\t\t\t\t\tWANT_TIME[i] = true\n" } } },
	{ name = "warning: a client's hits are read for Time (s) alone",
		edits = { { "if want and S_SLOT[s] and ENABLED[i] then",
			"if want and S_SLOT[s] and ENABLED[i] and TEXT_KIND[i] == K_TIME then" } } },
	{ name = "warning: the times are read without the buffs' progress",
		edits = { { "\t\tif within and not PROGRESS_OFF then\n", "\t\tif within then\n" } } },
	{ name = "warning: the slider's decimals are dropped",
		edits = { { '(type(seconds) == "number" and seconds or 2)', '(type(seconds) == "number" and math_floor(seconds) or 2)' } } },
	{ name = "warning: the slider is not read",
		edits = { { '(type(seconds) == "number" and seconds or 2)', "2" } } },
	{ name = "warning: on without a saved value",
		edits = { { 'SETTING("expiry_warning") == true and', 'SETTING("expiry_warning") ~= false and' } } },
	{ name = "warning: an entry without a time can warn",
		edits = { { "if E_WARN[i] and E_TIME_KIND[i] > 0 then", "if E_WARN[i] then" } } },
	{ name = "warning: Bleed has it",
		edits = { { 'dot_display = { "bleed_display", "stacks" }, time = "drain", color = "bleed" }',
			'dot_display = { "bleed_display", "stacks" }, time = "drain", warn = true, color = "bleed" }' } } },
	{ name = "warning: a state reused keeps it",
		edits = { { "\t\twarn[i], warn_slot[i] = false, false\n", "" } } },
	{ name = "warning: a state reused keeps st.warned",
		edits = { { "st.dirty, st.warned = false, false", "st.dirty = false" } } },
}

for _, mutant in ipairs(Mutants.WARNING) do
	mutant.path, mutant.check = STATUS, Mutants.warning_check
end

-- Mutants of the marker file's use of the engine and the writers: the slots of a new marker, the
-- rewrite when the info label moves the rows, the poll gate that reports a stale signature as gone,
-- and the post-kill hide. In the current side's marker, 998ccc2's marker file (frozen).
Mutants.MARKER = {
	{
		name = "marker: a new marker's slots keep the game's placeholder material",
		path = FROZEN,
		edits = { { "\tLayout_clear_overhead(content, nil)\n", "" } },
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "marker: the slots stay in their row when the info label moves the rows",
		path = FROZEN,
		edits = { { " or\n\t\t\tstatus.applied_label_row ~= use_armour_slot_offset then", " then" } },
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "marker: the poll timer stops while only a stale signature is left",
		path = FROZEN,
		edits = { { "if status.n > 0 or combo > 0 and (STATUS_ANY[combo] or status.sig_n > 0) then",
			"if status.n > 0 or combo > 0 and STATUS_ANY[combo] then" } },
		scenarios = named("C every toggle off, categories on with a stale signature"),
	},
	{
		name = "marker: the post-kill hide leaves the indicators active",
		path = FROZEN,
		edits = { { "\tif status then\n\t\tStatus_clear(status)\n\tend\n", "" } },
		scenarios = named("D death with effects, post-kill 0 s, DPS true"),
	},
}

-- Mutants of the boss bar indicators, which only the pair runs (the probe has no boss bars): the
-- boss packing, the poll that clears a boss bar's indicators once every indicator is off, and the
-- boss writer's rule (increment 8c: each condition of Layout.apply_boss's early return dropped, the
-- stamp not moved on, and the core's settings key read before the refresh or constant). Those
-- outside the layout are in the mod's core file, the current side's boss bars.
Mutants.BOSS = {
	{
		name = "layout: a boss bar's DoTs stay in the upper row without debuffs",
		path = LAYOUT,
		engine = true,
		edits = { { "local next_dot = debuffs > 0 and 1 or first", "local next_dot = 1" } },
		scenarios = named("G one bar, offset nil"),
	},
	{
		name = "marker: a boss bar stops polling once every indicator is off",
		path = LIVE,
		edits = { { "if STATUS_ANY[3] or state.n > 0 then", "if STATUS_ANY[3] then" } },
		scenarios = named("C full debug without a settings revision"),
	},
	{
		name = "layout: the boss writer ignores a moved target",
		path = LAYOUT,
		engine = true,
		edits = { { "content.healthbars_indicator_active == true and BOSS_WRITTEN[widget] == state.boss_stamp and\n",
			"content.healthbars_indicator_active == true and\n" } },
		scenarios = named("H six targets trade the bars every 20 frames"),
	},
	{
		name = "layout: the boss writer ignores a poll's change",
		path = LAYOUT,
		engine = true,
		edits = { { "if not state.dirty and content.healthbars_indicator_active == true and",
			"if content.healthbars_indicator_active == true and" } },
		scenarios = named("G one bar, offset nil"),
	},
	{
		name = "layout: the boss writer ignores the settings key",
		path = LAYOUT,
		engine = true,
		edits = { { "state.applied_revision == key and state.applied_label_row == row then",
			"state.applied_label_row == row then" } },
		scenarios = named("H a hide, a target away while settings change, moved bars"),
	},
	{
		name = "layout: the boss writer ignores the row mode",
		path = LAYOUT,
		engine = true,
		edits = { { "state.applied_revision == key and state.applied_label_row == row then",
			"state.applied_revision == key then" } },
		scenarios = named("G one bar, offset nil"),
	},
	{
		name = "layout: the boss writer ignores a hide",
		path = LAYOUT,
		engine = true,
		edits = { { "if not state.dirty and content.healthbars_indicator_active == true and",
			"if not state.dirty and" } },
		scenarios = named("G one bar, offset nil"),
	},
	{
		name = "layout: the boss writer's stamp is not moved on",
		path = LAYOUT,
		engine = true,
		edits = { { "local stamp = boss_stamp + 1", "local stamp = 1" } },
		scenarios = named("H six targets trade the bars every 20 frames"),
	},
	{
		name = "marker: the boss bars' settings key is read before the refresh",
		path = LIVE,
		edits = {
			{ "\tlocal full_debug_display = mod._psykhanium_full_debug_display == true\n\n" ..
				"\tif status_revision ~= settings_revision or status_debug ~= full_debug_display then\n" ..
				"\t\tresolve_settings(full_debug_display)\n\tend\n\n" ..
				"\t-- A state made by an older load",
				"\tlocal full_debug_display = mod._psykhanium_full_debug_display == true\n" ..
				"\tlocal key = STATUS_COUNTERS.resolves\n\n" ..
				"\tif status_revision ~= settings_revision or status_debug ~= full_debug_display then\n" ..
				"\t\tresolve_settings(full_debug_display)\n\tend\n\n" ..
				"\t-- A state made by an older load" },
			{ "Layout_apply_boss(widget, state, row, STATUS_COUNTERS.resolves)", "Layout_apply_boss(widget, state, row, key)" },
		},
		scenarios = named("H settings and full debug while the boss bars resolve them"),
	},
	{
		name = "marker: the boss bars' settings key is a constant",
		path = LIVE,
		edits = { { "Layout_apply_boss(widget, state, row, STATUS_COUNTERS.resolves)",
			"Layout_apply_boss(widget, state, row, 0)" } },
		scenarios = named("H settings and full debug while the boss bars resolve them"),
	},
}

-- The boss packing with the caps of 26.10.24: the row nearest the bar always from slot 9, so it
-- stops at slot 16, and the single row at 8 placements; the rest left out. Only the reduced check's
-- count (support/status_parity.lua) tells it from the oracle, which left the same indicators out;
-- test_status_parity runs it with and without the count.
Mutants.DROPPING = {
	name = "layout: a boss bar leaves out what 26.10.24's slots do not hold",
	path = LAYOUT,
	engine = true,
	edits = {
		{ "local first = near > COLS and SLOTS + 1 - near or COLS + 1", "local first = COLS + 1" },
		{ "\t\t\tif is_dot[entry] then\n\t\t\t\tslot = slot + 1", "\t\t\tif is_dot[entry] and slot < SLOTS then\n\t\t\t\tslot = slot + 1" },
		{ "\t\t\tif not is_dot[entry] then\n\t\t\t\tslot = slot + 1",
			"\t\t\tif not is_dot[entry] and slot < SLOTS then\n\t\t\t\tslot = slot + 1" },
		{ "\t\tplaced = placed + 1\n\n\t\tif is_dot[entry] then\n",
			"\t\tplaced = placed + 1\n\n\t\tif not is_dot[entry] and next_debuff > SLOTS then\n" ..
			"\t\t\tplaced = placed - 1\n\t\telseif is_dot[entry] then\n" },
	},
	scenarios = named("B everything at once, numbers_only="),
}

-- Runs an engine mutant through the probe (support/status_probe.lua) on its scenarios, or its
-- check. Returns the first failure, or nil if the mutant survived.
function Mutants.probe(t, Probe, Scenarios, mutant)
	local sources = Mutants.sources(t, mutant)

	if mutant.check then
		return mutant.check(t, sources)
	end

	local scenarios = mutant.scenarios(t, Scenarios)

	assert(#scenarios > 0, mutant.name .. ": no scenarios")

	for i = 1, #scenarios do
		local problem = Probe.run(t, scenarios[i], { status_sources = sources })

		if problem then
			return problem
		end
	end

	return nil
end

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
