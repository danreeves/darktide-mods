-- Mutants for the status indicator parity pair: a marker file with a small planted change, run as
-- the pair's current side through Env.new's `sources`. A mutant the scenarios do not tell apart
-- from the oracle shows a hole in them.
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
-- use of the engine, and Mutants.BOSS the boss bar indicators; only the pair runs those.

local Mutants = {}

local LEGACY = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
local LIVE = "Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua"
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
-- one fails. Returns that failure, or nil if the mutant survived all of them.
function Mutants.run(t, Parity, Scenarios, mutant, options)
	local sources = Mutants.sources(t, mutant)
	local overrides = { new_path = not mutant.engine and mutant.path or nil, new_sources = sources }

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
-- and for each source increment 7 corrects or adds, the source not counted or counted wrong.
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
		edits = { { "WANT_TIME[i] = kind == K_TIME", "WANT_TIME[i] = true" } },
		scenarios = named("C mode switches between polls"),
	},
}

-- Mutants of the marker file's use of the engine and the writers: the slots of a new marker, the
-- rewrite when the info label moves the rows, the poll gate that reports a stale signature as gone,
-- and the post-kill hide.
Mutants.MARKER = {
	{
		name = "marker: a new marker's slots keep the game's placeholder material",
		path = LIVE,
		edits = { { "\tLayout_clear_overhead(content, nil)\n", "" } },
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "marker: the slots stay in their row when the info label moves the rows",
		path = LIVE,
		edits = { { " or\n\t\t\tstatus.applied_label_row ~= use_armour_slot_offset then", " then" } },
		scenarios = named("A bleed bleed_display=stacks"),
	},
	{
		name = "marker: the poll timer stops while only a stale signature is left",
		path = LIVE,
		edits = { { "if status.n > 0 or combo > 0 and (STATUS_ANY[combo] or status.sig_n > 0) then",
			"if status.n > 0 or combo > 0 and STATUS_ANY[combo] then" } },
		scenarios = named("C every toggle off, categories on with a stale signature"),
	},
	{
		name = "marker: the post-kill hide leaves the indicators active",
		path = LIVE,
		edits = { { "\tif status then\n\t\tStatus_clear(status)\n\tend\n", "" } },
		scenarios = named("D death with effects, post-kill 0 s, DPS true"),
	},
}

-- Mutants of the boss bar indicators, which only the pair runs (the probe has no boss bars): the
-- boss packing, the poll that clears a boss bar's indicators once every indicator is off, and the
-- boss writer's rule (increment 8c: each condition of Layout.apply_boss's early return dropped, the
-- stamp not moved on, and the marker's settings key read before the refresh or constant).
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
				"\t\tStatus_refresh(settings_revision, full_debug_display)\n" ..
				"\t\tstatus_revision, status_debug = settings_revision, full_debug_display\n\tend\n\n" ..
				"\t-- A state made by an older load",
				"\tlocal full_debug_display = mod._psykhanium_full_debug_display == true\n" ..
				"\tlocal key = STATUS_COUNTERS.resolves\n\n" ..
				"\tif status_revision ~= settings_revision or status_debug ~= full_debug_display then\n" ..
				"\t\tStatus_refresh(settings_revision, full_debug_display)\n" ..
				"\t\tstatus_revision, status_debug = settings_revision, full_debug_display\n\tend\n\n" ..
				"\t-- A state made by an older load" },
			{ "STATUS_COUNTERS.resolves)\nend", "key)\nend" },
		},
		scenarios = named("H settings and full debug while the boss bars resolve them"),
	},
	{
		name = "marker: the boss bars' settings key is a constant",
		path = LIVE,
		edits = { { "STATUS_COUNTERS.resolves)\nend", "0)\nend" } },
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
