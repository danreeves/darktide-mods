-- The status indicator parity pair: the marker file of ddf28d8 (fixtures/legacy/, the oracle) and the
-- current side, each in its own environment (support/marker_driver.lua), on one shared buff
-- extension (support/fake_buff_extension.lua), driven by the same events and compared after every
-- frame. The oracle runs with the intended corrections of support/oracle_corrections.lua applied to
-- its text in memory (the file on disk is ddf28d8's). The current side's marker is 998ccc2's marker
-- file, frozen (fixtures/legacy/HealthbarMarker_998ccc2.lua, Parity.FROZEN_PATH), the last with the
-- world-marker template, which runs the mod's status engine and layout; its boss bars are the mod's
-- own (Parity.LIVE_PATH), loaded in the same environment with an engine of their own.
--
-- A frame (Pair:step):
--   1. the time advances and the events apply to the shared buff extension and to both sides;
--   2. the buff extension updates (durations, expiry, keywords);
--   3. the current marker updates;
--   4. in the forced schedule, the oracle is made to poll in exactly the frames the current marker
--      polled: its timer is set to 1e9 (it polls) or -1e9 (it does not) before its update;
--   5. the oracle updates;
--   6. the same for every boss bar indicator widget;
--   7. both sides are compared: the marker widget's content and style (deep, numbers bit for bit),
--      its visible and alpha_multiplier, marker.remove, and what every pass's visibility function
--      returns; the same for every boss widget.
--
-- Schedules:
--   "free"   -- both run their own poll timers (for a current marker that still polls like the
--               oracle, as up to increment 6c);
--   "forced" -- step 4. The current marker reports a poll by counting it in
--               marker.healthbars_status.polls, a boss bar's in its state's `polls`
--               (target.healthbars_vanilla_boss_indicator_state; each side has its own targets).
--               A current boss state without `polls` (boss bars that still poll like the
--               oracle's, as in increment 6d) leaves the oracle's boss timer free;
--   "auto"   -- free until the current marker file shows a status engine (template.get_status) or
--               a marker gets a healthbars_status, forced from then on (the default).
-- The forced schedule proves that both show the same for any poll schedule, the staggered one
-- included: content parity, not timing parity. The current side runs the status engine's default
-- schedule, the staggered one, whose phases (options.phases) and kept overshoot make it poll in
-- other frames than the oracle would. A boss state polls in its first update on both sides, since
-- the oracle's state does not exist before it.
--
-- Time (s) is read in gameplay time. The oracle's intended corrections of increment 14 call the
-- reference model (support/timer_reference.lua) through the global hb_timer, which every side's
-- environment gets with that environment's gameplay clock; the current side's marker, 998ccc2's
-- frozen file, gives its engine no clock, so the pair sets it (Status.set_clock, again after a
-- reload), and its boss bars' engine has HealthbarsCore.lua's. So a host's drain (the default buff
-- extension is a host's) is exact on both sides.
--
-- The forcing cannot see a marker whose poll timer stops when it should run: the oracle is then
-- not polled either. So in every frame in which the current marker's timer stood still (no state,
-- or its timer and poll count unchanged), the oracle's poll is run dry (a function added to the
-- oracle's text in memory; the file on disk is the oracle) with the categories its update saw,
-- and it must change nothing: no indicator to clear, the same number found and the same
-- signature.
--
-- Pair.new(t, options):
--   breed        = a breed table (default Parity.BREEDS.executor)
--   features     = per-enemy features over the defaults below (DoTs and debuffs shown)
--   settings     = settings over the mod's defaults; Parity.UNSET leaves one unset
--   full_debug   = the Psykhanium's full-debug flag
--   new_path     = the current side's marker file, for its marker and its boss bars (default the
--                  frozen copy for the marker and the mod's file for the boss bars)
--   new_sources  = text that runs instead of a file on the current side (mutants: the frozen copy's
--                  text for the marker, the mod's file's for the boss bars)
--   legacy_sources = the same for the oracle's side (support/status_probe.lua)
--   skip_correction = the name of an oracle correction (support/oracle_corrections.lua) to leave
--                  out, to show that the current side needs it
--   single       = true: the oracle's side only, without boss widgets (support/status_probe.lua
--                  runs it next to a standalone status engine); Pair:apply works, Pair:step does not
--   schedule     = "auto" (default) | "free" | "forced"
--   phases       = n: the current side's status engine hands out n poll phases before the
--                  marker's state takes one, so the state starts at the (n + 1)-th phase of the
--                  staggered schedule instead of 0 (Status.next_phase)
--   fake         = options of the buff extension (variant, delay_keywords)
--   before       = function(fake) that adds buffs before the markers exist
--   no_buffs     = true: the unit starts without a buff extension
--   max_health, damage, shield = as the driver's
--   bosses       = { { width, center_x, offset = , styles = false, scenegraph = }, ... } boss
--                  indicator widgets (scenegraph: the current side's node, Healthbars.lua's on-demand
--                  bars; the oracle's definition has no such argument)
--   boss_targets = { breed, ... } the boss targets (default one Plague Ogryn); widget i shows
--                  target i at first (Pair:apply's "boss_target" moves them)
--   boss_units   = k: k units of their own (each side has them, named "boss_unit_<j>"), each with a
--                  buff extension of its own (the same fake options); boss target j is on unit j
--                  instead of the marker's unit, so targets with different effects can trade
--                  widgets. An event with `unit = j` (add, remove, stacks, progress, condition,
--                  context, clear, kill, despawn, buff_extension) applies to unit j and its
--                  extension instead of the marker's
--   exclude      = { content_key = true } content keys left out of the comparison, each with a
--                  reason where it is set; always with LEGACY_ONLY_CONTENT
--   setup        = function(pair) called once the pair exists, before its first frame
--
-- pair:step(dt, events) returns nil, or a description of the first difference with the frame,
-- the path, both values, both sides' status lists and the replayable event log. In a frame the
-- current marker or a current boss state polled, the status engine's indicators are first compared
-- with the oracle's list (stacks, percent, seconds left, a keyword's buff name), so a difference
-- there is named as the engine's before the widgets are compared.

local Parity = {}

Parity.LEGACY_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"

-- The oracle's poll run dry: what its list and signature would be after a poll now, with nothing
-- of the marker's written. Added to the oracle's text in memory, after the functions it calls.
local DRY_POLL_PATCH = {
	"template.update_vanilla_boss_indicator = function(widget, target, dt)\n",
	"template.hb_dry_poll = function(content, buff_extension, unit, show_dots, show_debuffs)\n" ..
	"\tlocal debuffs = {}\n\n" ..
	"\t_poll_status_indicators(debuffs, content, buff_extension, unit, show_dots, show_debuffs)\n\n" ..
	"\treturn debuffs, _debuff_signature(debuffs)\nend\n\n" ..
	"template.update_vanilla_boss_indicator = function(widget, target, dt)\n",
}
-- The current side: the marker from 998ccc2's marker file (frozen), the boss bars from the mod's.
Parity.FROZEN_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
Parity.LIVE_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua"
-- The marker content keys only the oracle writes, left out of every comparison: its on_enter sets
-- brittleness_show_icon, brittleness_show_text and brittleness_text (and brittleness_icon to nil),
-- which no pass, visibility function or update reads; increment 6 removed them.
local LEGACY_ONLY_CONTENT = { brittleness_show_icon = true, brittleness_show_text = true, brittleness_icon = true,
	brittleness_text = true }

Parity.LEGACY_ONLY_CONTENT = LEGACY_ONLY_CONTENT

-- A setting value that leaves the setting unset (mod:get returns nil). A string, so every copy of
-- this file (each dofile) agrees on it.
Parity.UNSET = "<unset>"

local function breed(name, armor_type, tags, extra)
	local result = { name = name, display_name = "loc_breed_display_name_" .. name, armor_type = armor_type,
		tags = tags, hit_zone_weakspot_types = {} }

	for k, v in pairs(extra or {}) do
		result[k] = v
	end

	return result
end

-- Armour types from scripts/settings/breed/breeds/ (game 1.14.1).
Parity.BREEDS = {
	-- Flak; not a Weapon Malfunction breed.
	executor = breed("renegade_executor", "armored", { minion = true, elite = true }),
	-- Flak; a Weapon Malfunction breed (HealthbarMarker.lua's WEAPON_MALFUNCTION_BREEDS).
	gunner = breed("renegade_gunner", "armored", { minion = true, elite = true }),
	-- Infested: Brittleness does not apply.
	poxwalker = breed("chaos_poxwalker", "disgustingly_resilient", { minion = true, horde = true }),
	-- Carapace.
	crusher = breed("chaos_ogryn_executor", "super_armor", { minion = true, elite = true }),
	-- Unyielding; a monster, so it has a boss bar.
	plague_ogryn = breed("chaos_plague_ogryn", "resistant", { minion = true, monster = true }),
	-- A captain without armour type data here.
	captain = breed("renegade_captain", "resistant", { minion = true, captain = true }),
	-- Monsters, for boss targets of their own (group H).
	beast_of_nurgle = breed("chaos_beast_of_nurgle", "resistant", { minion = true, monster = true }),
	chaos_spawn = breed("chaos_spawn", "resistant", { minion = true, monster = true }),
	-- A stand-in for a boss bar on a Weapon Malfunction breed, which 1.14.2 does not have; the only way
	-- to reach 16 indicators on one (HealthbarMarker.lua:1012-1024, HealthbarsStatus.lua:269-285).
	jammed_gunner = breed("renegade_gunner", "armored", { minion = true, elite = true },
		{ trigger_boss_health_bar_on_aggro = true }),
}

local DEFAULT_FEATURES = {
	enabled = true,
	show_healthbar = true,
	show_damage_numbers = false,
	show_dps = false,
	show_info_label = false,
	info_label_content = "armour_type",
	show_dots = true,
	show_debuffs = true,
}

-- The mod's settings with their defaults (DMF saves every default on first load), read once. But for Warn
-- before effects end, which is on by default: off here, as in the oracles and the older engines these worlds
-- are compared with, which have no such warning. The tests of the warning turn it on.
local DEFAULTS

local function defaults(t)
	if not DEFAULTS then
		local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
		local data = Settings.load(t.Env)

		DEFAULTS = {}

		for _, d in ipairs(Settings.describe(data)) do
			if d.default ~= nil then
				DEFAULTS[d.id] = d.default
			end
		end

		DEFAULTS.expiry_warning = false
	end

	return DEFAULTS
end

Parity.defaults = defaults

-- Issue 158's two passes, which the oracle's boss widgets do not have (boss_additions.lua, loaded by
-- Parity.new): the edge is checked against the current widget's own icons, and both are left out of the
-- comparison.
local BossAdditions

-- Numbers bit for bit (-0 is not 0; NaN equals NaN), tables deep, functions by kind only (each
-- side has its own closures). Returns nil or the path below `a` where they differ.
local function differ(a, b, exclude)
	if a == b then
		if a == 0 and 1 / a ~= 1 / b then
			return ""
		end

		return nil
	end

	local ta = type(a)

	if ta ~= type(b) then
		return ""
	end

	if ta == "number" then
		if a ~= a and b ~= b then
			return nil
		end

		return ""
	elseif ta == "function" then
		return nil
	elseif ta ~= "table" then
		return ""
	end

	for k, v in pairs(a) do
		if not (exclude and exclude[k]) then
			local where = differ(v, b[k])

			if where then
				return "." .. tostring(k) .. where
			end
		end
	end

	for k, v in pairs(b) do
		if a[k] == nil and not (exclude and exclude[k]) then
			return "." .. tostring(k)
		end
	end

	return nil
end

local function value_at(root, path)
	local value = root

	for key in path:gmatch("[^.]+") do
		if type(value) ~= "table" then
			return value
		end

		local number = tonumber(key)
		local next_value = value[key]

		if next_value == nil and number then
			next_value = value[number]
		end

		value = next_value
	end

	return value
end

local function describe(value)
	if type(value) == "number" then
		return string.format("%.17g", value)
	elseif type(value) == "string" then
		return string.format("%q", value)
	elseif type(value) == "table" then
		local parts = {}

		for k, v in pairs(value) do
			if type(v) ~= "table" then
				parts[#parts + 1] = tostring(k) .. "=" .. describe(v)
			end
		end

		table.sort(parts)

		return "{" .. table.concat(parts, ",") .. "}"
	end

	return tostring(value)
end

local function passes_differ(lw, nw)
	local lp, np = lw.passes, nw.passes

	if #lp ~= #np then
		return "passes: " .. #lp .. " vs " .. #np
	end

	for i = 1, #lp do
		local lf, nf = lp[i].visibility_function, np[i].visibility_function

		if (lf == nil) ~= (nf == nil) then
			return "pass " .. i .. " (" .. tostring(lp[i].style_id) .. "): visibility function on one side only"
		end

		if lf then
			local lv, nv = lf(lw.content, lw.style), nf(nw.content, nw.style)

			if (not lv) ~= (not nv) then
				return string.format("pass %d (%s) visible: %s vs %s", i, tostring(lp[i].style_id), tostring(lv),
					tostring(nv))
			end
		end
	end

	return nil
end

local function widget_differs(label, lw, nw, exclude)
	local where = differ(lw.content, nw.content, exclude)

	if where then
		local path = "content" .. where

		return label .. "." .. path .. ": " .. describe(value_at(lw, path)) .. " vs " .. describe(value_at(nw, path))
	end

	where = differ(lw.style, nw.style)

	if where then
		local path = "style" .. where

		return label .. "." .. path .. ": " .. describe(value_at(lw, path)) .. " vs " .. describe(value_at(nw, path))
	end

	if lw.visible ~= nw.visible then
		return label .. ".visible: " .. tostring(lw.visible) .. " vs " .. tostring(nw.visible)
	end

	if differ(lw.alpha_multiplier, nw.alpha_multiplier) then
		return label .. ".alpha_multiplier: " .. describe(lw.alpha_multiplier) .. " vs " .. describe(nw.alpha_multiplier)
	end

	local pass = passes_differ(lw, nw)

	return pass and label .. " " .. pass or nil
end

-- One side's status list, for the failure report: the oracle's marker.debuffs, or the status
-- engine's state.
local function status_list(marker)
	local debuffs = marker.debuffs

	if type(debuffs) == "table" then
		local parts = {}

		for i = 1, #debuffs do
			local d = debuffs[i]

			parts[i] = string.format("%s(stacks=%s,percent=%s,time=%s,name=%s)", tostring(d.type), describe(d.stacks),
				describe(d.percent), describe(d.time_left), tostring(d.template_name))
		end

		return "debuffs {" .. table.concat(parts, " ") .. "}"
	end

	local status = marker.healthbars_status

	if type(status) == "table" then
		local get_status = marker.template and marker.template.get_status
		local Status = type(get_status) == "function" and get_status() or nil
		local parts = {}

		if Status and type(status.list) == "table" then
			for k = 1, status.n do
				local i = status.list[k]

				parts[k] = string.format("%s(stacks=%s,percent=%s,time=%s,name=%s)", tostring(Status.IDS[i]),
					describe(status.stacks[i]), describe(status.percent[i]), describe(status.time[i]),
					tostring(status.name[i]))
			end
		end

		return "healthbars_status " .. describe(status) .. " {" .. table.concat(parts, " ") .. "}"
	end

	return "no status"
end

-- Nil and false alike (the oracle's nil is the engine's false); numbers bit for bit.
local function same_value(a, b)
	if a == nil then
		a = false
	end

	if b == nil then
		b = false
	end

	if a ~= b then
		return false
	end

	return not (a == 0 and 1 / a ~= 1 / b)
end

-- In a frame the current side polled, after both updates: the status engine's active indicators
-- (`status`, a state of the engine `get_status` hands out) against the oracle's list (`debuffs`, a
-- marker's or a boss state's), field by field, so a failure tells the engine from the slot writer.
-- Returns nil, or the difference. Only for a current side with a status engine.
local function entries_differ(debuffs, status, get_status, label)
	if type(get_status) ~= "function" or type(status) ~= "table" or type(status.list) ~= "table" or
		type(debuffs) ~= "table" then
		return nil
	end

	local Status = get_status()
	local by_type = {}

	if #debuffs ~= status.n then
		return string.format("%s: %d active indicators, the oracle has %d", label, status.n, #debuffs)
	end

	for k = 1, #debuffs do
		by_type[debuffs[k].type] = debuffs[k]
	end

	for k = 1, status.n do
		local i = status.list[k]
		local id = Status.IDS[i]
		local d = by_type[id]

		if not d then
			return label .. ": " .. tostring(id) .. " is active, the oracle has no " .. tostring(id)
		end

		for _, field in ipairs({ { "stacks", "stacks" }, { "percent", "percent" }, { "time", "time_left" } }) do
			local value = status[field[1]][i]

			if not same_value(value, d[field[2]]) then
				return string.format("%s: %s.%s is %s, the oracle has %s", label, id, field[1], describe(value),
					describe(d[field[2]]))
			end
		end

		-- Only a keyword indicator's buff name can change; the oracle also named the constant
		-- template of Chordclaw Bleed and Phosphor Burn, which the engine leaves out.
		if Status.REGISTRY[i].rule == "keyword" and not same_value(status.name[i], d.template_name) then
			return string.format("%s: %s.name is %s, the oracle has %s", label, id, describe(status.name[i]),
				describe(d.template_name))
		end
	end

	return nil
end

local Pair = {}

Pair.__index = Pair

-- A side's gameplay clock: for the reference model the oracle's corrections call (the global
-- hb_timer), and for the status engine of its marker file, if it has one (template.get_status), which
-- 998ccc2's frozen marker file runs without a clock.
local function give_clock(side)
	local env = side.env
	local function clock()
		return env.G.Managers.time:time("gameplay")
	end

	env.G.hb_timer = dofile(env.root .. "tests/Healthbars/support/timer_reference.lua").oracle(clock)

	local get_status = rawget(side.module, "get_status")
	local Status = type(get_status) == "function" and get_status() or nil

	if Status and Status.set_clock then
		Status.set_clock(clock)
	end
end

local function merge(base, over)
	local result = {}

	for k, v in pairs(base) do
		result[k] = v
	end

	for k, v in pairs(over or {}) do
		result[k] = v
	end

	return result
end

function Parity.new(t, options)
	options = options or {}

	local Driver = dofile(t.root .. "tests/Healthbars/support/marker_driver.lua")
	local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
	local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")

	BossAdditions = BossAdditions or dofile(t.root .. "tests/Healthbars/support/boss_additions.lua")

	local fake_options = merge(options.fake or {}, { templates = fixture.templates })
	local fake = Fake.new(fake_options)

	if options.before then
		options.before(fake)
		fake:update(0)
	end

	local settings = merge(defaults(t), {})

	for k, v in pairs(options.settings or {}) do
		if v == Parity.UNSET then
			settings[k] = nil
		else
			settings[k] = v
		end
	end

	local breed_ = options.breed or Parity.BREEDS.executor

	local function side(path, boss_path, sources)
		return Driver.new(t, {
			template_path = path,
			boss_path = boss_path,
			sources = sources,
			settings = merge(settings, {}),
			features = merge(DEFAULT_FEATURES, options.features),
			breed = breed_,
			buff_extension = not options.no_buffs and fake or nil,
			full_debug = options.full_debug,
			max_health = options.max_health,
			damage = options.damage,
			shield = options.shield,
		})
	end

	local Mutants = dofile(t.root .. "tests/Healthbars/support/status_mutants.lua")
	local Corrections = dofile(t.root .. "tests/Healthbars/support/oracle_corrections.lua")
	local legacy_sources = merge(options.legacy_sources or {}, {})

	legacy_sources[Parity.LEGACY_PATH] = Mutants.apply(legacy_sources[Parity.LEGACY_PATH] or
		Corrections.text(t, options.skip_correction), { DRY_POLL_PATCH })

	local legacy = side(Parity.LEGACY_PATH, Parity.LEGACY_PATH, legacy_sources)
	local new = not options.single and side(options.new_path or Parity.FROZEN_PATH,
		options.new_path or Parity.LIVE_PATH, options.new_sources) or nil

	give_clock(legacy)

	if new then
		give_clock(new)
	end
	local pair = setmetatable({
		t = 0,
		frame = 0,
		fake = fake,
		fixture = fixture,
		legacy = legacy,
		new = new,
		sides = new and { legacy, new } or { legacy },
		schedule = options.schedule or "auto",
		forced = options.schedule == "forced",
		-- The current side is the oracle itself (a framework test, Mutants.scheduled): it leaves out what
		-- the oracle leaves out, so its boss widgets are compared in full, never by the reduced check.
		oracle_layout = options.new_path == Parity.LEGACY_PATH,
		exclude = merge(LEGACY_ONLY_CONTENT, options.exclude),
		log = {},
		bosses = {},
		targets = { legacy = {}, new = {} },
		polls = 0,
		shown_frames = 0,
		boss_shown_frames = 0,
		-- Frames in which a boss widget took the reduced check (Pair:compare): the oracle left
		-- indicators out.
		boss_overflow_frames = 0,
		-- Those of them in which the current widget holds an indicator that draws nothing: a
		-- numbers-only DoT without a value (no icon, text "").
		boss_overflow_blank_frames = 0,
		-- Frames in which a boss widget drew Sanctification's dark edge.
		boss_edge_frames = 0,
	}, Pair)

	-- A later poll phase for the current marker's state, which takes the next one when it is made.
	if new and options.phases and type(new.module.get_status) == "function" then
		local Status = new.module.get_status()

		for _ = 1, options.phases do
			Status.next_phase()
		end
	end

	-- Units of their own for the boss targets, each with its own buff extension.
	pair.unit_fakes, pair.unit_names = {}, {}

	for j = 1, options.boss_units or 0 do
		local unit_fake = Fake.new(fake_options)
		local unit = "boss_unit_" .. j

		pair.unit_fakes[j], pair.unit_names[j] = unit_fake, unit
	end

	for i, target_breed in ipairs(options.boss_targets or { Parity.BREEDS.plague_ogryn }) do
		local unit = pair.unit_names[i]

		assert(unit or not options.boss_units, "status_parity: boss target " .. i .. " has no unit of its own")

		for _, side_ in ipairs(pair.sides) do
			if unit then
				side_:add_unit(unit, target_breed, pair.unit_fakes[i])
			end
		end

		pair.targets.legacy[i] = { unit = unit or legacy.unit, breed = target_breed }
		pair.targets.new[i] = new and { unit = unit or new.unit, breed = target_breed } or nil
	end

	for i, spec in ipairs(not options.single and options.bosses or {}) do
		local widget_options = { offset = spec.offset, styles = spec.styles }

		pair.bosses[i] = {
			legacy = legacy:boss_widget(spec[1], spec[2], widget_options),
			new = new:boss_widget(spec[1], spec[2], {
				offset = spec.offset and { spec.offset[1], spec.offset[2], spec.offset[3] },
				styles = spec.styles,
				scenegraph = spec.scenegraph,
			}),
			target = pair.targets.legacy[i] and i or false,
			shown_frames = 0,
		}
	end

	if options.setup then
		options.setup(pair)
	end

	return pair
end

-- Applies one event to the shared buff extension and to both sides; with `unit = j`, to boss unit
-- j's buff extension or to that unit on both sides.
function Pair:apply(event)
	local kind = event[1]
	local fake, t = self.fake, self.t
	local sides = self.sides
	local unit_index = event.unit

	if unit_index then
		local unit = assert(self.unit_names[unit_index], "status_parity: no boss unit " .. tostring(unit_index))

		fake = self.unit_fakes[unit_index]

		if kind == "kill" or kind == "despawn" or kind == "buff_extension" then
			for i = 1, #sides do
				sides[i]:unit_event(unit, kind, event[2] and fake or nil)
			end

			return
		end

		assert(kind == "add" or kind == "remove" or kind == "stacks" or kind == "progress" or kind == "condition" or
			kind == "context" or kind == "clear", "status_parity: event " .. tostring(kind) .. " takes no unit")
	end

	if kind == "add" then
		-- { "add", template name, count, burning_duration }: the owner's stat for a new interval buff.
		fake:add(event[2], t, event[3], event[4])
	elseif kind == "add_duration" then
		-- { "add_duration", template name, seconds }: the game's add_duration_of_stacking_buff.
		fake:add_duration(event[2], event[3])
	elseif kind == "keyword" then
		-- { "keyword", keyword, on }: held in the extension's keywords (an infinite-duration keyword).
		fake:set_keyword(event[2], event[3])
	elseif kind == "remove" then
		fake:remove(event[2], event[3])
	elseif kind == "stacks" then
		fake:set_stacks(event[2], event[3], t)
	elseif kind == "progress" then
		fake:set_progress(event[2], event[3], t)
	elseif kind == "condition" then
		fake:set_condition(event[2], event[3])
	elseif kind == "context" then
		-- { "context", template name, key, value }: a key of its instances' template context.
		fake:set_context(event[2], event[3], event[4])
	elseif kind == "clear" then
		fake:clear()
	elseif kind == "set" then
		local value = event[3]

		if value == Parity.UNSET then
			value = nil
		end

		for i = 1, #sides do
			sides[i]:set(event[2], value)
		end
	elseif kind == "revision" then
		-- A settings revision without a setting change: Healthbars.lua's on_settings_reset and
		-- on_game_state_changed.
		for i = 1, #sides do
			sides[i]:revision()
		end
	elseif kind == "feature" then
		for i = 1, #sides do
			sides[i]:set_feature(event[2], event[3])
		end
	elseif kind == "full_debug" then
		for i = 1, #sides do
			sides[i]:set_full_debug(event[2])
		end
	elseif kind == "stagger" then
		for i = 1, #sides do
			sides[i]:stagger(event[2], event[3])
		end
	elseif kind == "damage" then
		for i = 1, #sides do
			sides[i]:damage(event[2])
		end
	elseif kind == "shield" then
		for i = 1, #sides do
			sides[i]:set_shield(event[2])
		end
	elseif kind == "kill" then
		for i = 1, #sides do
			sides[i]:kill()
		end
	elseif kind == "despawn" then
		for i = 1, #sides do
			sides[i]:despawn()
		end
	elseif kind == "buff_extension" then
		for i = 1, #sides do
			sides[i]:set_buff_extension(event[2] and fake or nil)
		end
	elseif kind == "reload" then
		for i = 1, #sides do
			sides[i]:reload_module()
			give_clock(sides[i])
		end
	elseif kind == "boss_offset" or kind == "boss_hide" or kind == "boss_target" then
		-- A single side has no boss widgets.
		local boss = self.bosses[event[2]]

		if not boss then
			assert(not self.new, "status_parity: no boss widget " .. tostring(event[2]))
		elseif kind == "boss_offset" then
			local offset = event[3]

			boss.legacy.offset = offset and { offset[1], offset[2], offset[3] } or nil
			boss.new.offset = offset and { offset[1], offset[2], offset[3] } or nil
		elseif kind == "boss_hide" then
			self.legacy:boss_module().hide_vanilla_boss_indicator(boss.legacy)
			self.new:boss_module().hide_vanilla_boss_indicator(boss.new)
		else
			boss.target = event[3]
		end
	else
		error("status_parity: unknown event " .. tostring(kind), 2)
	end
end

-- The state's poll count after an update, against the state and count before it: a new state (a
-- first one, or one rebuilt after a reload) polled if it counted a poll.
local function polled(state_before, polls_before, state_after)
	if state_after == nil then
		return false
	end

	if state_after ~= state_before then
		return (state_after.polls or 0) > 0
	end

	return state_after.polls ~= polls_before
end

function Pair:step(dt, events)
	self.frame = self.frame + 1
	self.t = self.t + dt

	if events and #events > 0 then
		self.log[#self.log + 1] = { frame = self.frame, t = self.t, events = events }

		for i = 1, #events do
			self:apply(events[i])
		end
	end

	self.fake:update(self.t)

	for j = 1, #self.unit_fakes do
		self.unit_fakes[j]:update(self.t)
	end

	local legacy, new = self.legacy, self.new
	local marker_done = legacy.marker.remove == true and new.marker.remove == true

	-- A removed marker is not updated any more (hud_element_world_markers.lua removes it).
	if marker_done then
		legacy:skip(dt)
		new:skip(dt)
	else
		local state = new.marker.healthbars_status
		local polls, timer = state and state.polls, state and state.timer
		-- The categories the oracle's update sees, before its post-kill hide can change them.
		local features, visible = legacy.features, legacy.content.post_kill_ui_visible ~= false
		local full_debug = legacy.env.mod._psykhanium_full_debug_display == true
		local show_dots = visible and (full_debug or features.show_dots == true)
		local show_debuffs = visible and (full_debug or features.show_debuffs == true)

		new:update(dt)

		local after = new.marker.healthbars_status
		local still = after == nil or after == state and after.timer == timer and after.polls == polls

		if self.schedule == "auto" and not self.forced and
			(type(new.module.get_status) == "function" or new.marker.healthbars_status ~= nil) then
			self.forced = true
		end

		local due = false

		if self.forced then
			due = polled(state, polls, new.marker.healthbars_status)
			legacy.marker.debuff_check_timer = due and 1e9 or -1e9

			if due then
				self.polls = self.polls + 1
			end
		end

		legacy:update(dt)

		local problem = due and entries_differ(legacy.marker.debuffs, new.marker.healthbars_status,
			new.marker.template.get_status, "engine")

		if not problem and still and self.forced and type(new.marker.template.get_status) == "function" then
			problem = self:dry_poll_differs(show_dots, show_debuffs)
		end

		if problem then
			return self:report(problem)
		end
	end

	for i = 1, #self.bosses do
		local boss = self.bosses[i]
		local index = boss.target
		local legacy_target = index and self.targets.legacy[index] or nil
		local new_target = index and self.targets.new[index] or nil
		local state = new_target and new_target.healthbars_vanilla_boss_indicator_state
		local polls = state and state.polls

		new:update_boss(boss.new, new_target, dt)

		local new_state = new_target and new_target.healthbars_vanilla_boss_indicator_state

		-- Only a boss state that counts its polls is followed; one that does not (a current file
		-- whose boss bars still poll like the oracle's) runs free, like the oracle's.
		local boss_due = false

		if self.forced and legacy_target and new_state and new_state.polls ~= nil then
			local legacy_state = legacy_target.healthbars_vanilla_boss_indicator_state

			boss_due = polled(state, polls, new_state)

			if legacy_state then
				legacy_state.debuff_check_timer = boss_due and 1e9 or -1e9
			end
		end

		legacy:update_boss(boss.legacy, legacy_target, dt)

		local legacy_state = boss_due and legacy_target.healthbars_vanilla_boss_indicator_state
		local problem = legacy_state and entries_differ(legacy_state.debuffs, new_state, new:boss_module().get_status,
			"engine, boss " .. i)

		if problem then
			return self:report(problem)
		end
	end

	local problem = self:compare()

	if problem then
		return self:report(problem)
	end

	-- What was on show, so a test can tell a run that showed its indicators from one that compared
	-- empty slots.
	local content = legacy.widget.content

	for i = 1, 16 do
		if content["status_icon_" .. i] ~= nil or (content["status_stacks_" .. i] or "") ~= "" then
			self.shown_frames = self.shown_frames + 1

			break
		end
	end

	local boss_shown = false

	for i = 1, #self.bosses do
		local boss = self.bosses[i]

		if boss.legacy.visible == true then
			boss.shown_frames = boss.shown_frames + 1
			boss_shown = true
		end
	end

	if boss_shown then
		self.boss_shown_frames = self.boss_shown_frames + 1
	end

	return nil
end

-- In a frame the current marker's poll timer stood still: whether a poll of the oracle, with the
-- categories its update saw, would have changed its list or its signature. Returns nil or the
-- difference.
function Pair:dry_poll_differs(show_dots, show_debuffs)
	local legacy = self.legacy
	local marker = legacy.marker
	local debuffs = marker.debuffs

	if not show_dots and not show_debuffs then
		if #debuffs > 0 then
			return string.format("gate: the poll timer stood still, and a poll would clear the oracle's %d indicators",
				#debuffs)
		end

		return nil
	end

	local extension = legacy.env.units[legacy.unit].buff_system

	if not extension then
		return nil
	end

	local found, signature = marker.template.hb_dry_poll(legacy.content, extension, legacy.unit, show_dots,
		show_debuffs)

	if #found ~= #debuffs or signature ~= marker._debuff_sig then
		return string.format("gate: the poll timer stood still, and a poll would change the oracle's %d indicators " ..
			"(signature %q) to %d (signature %q)", #debuffs, tostring(marker._debuff_sig), #found, signature)
	end

	return nil
end

-- The bar's width, a field the oracle's definition does not have (the current file's
-- create_vanilla_boss_indicator_definition), and the bar's left end, which the current boss writer
-- keeps in a widget's content from its first write (Layout.apply_boss); the oracle's writer has
-- neither. The full comparison compares the styles, so there every position the current writer takes
-- from that left end is the oracle's.
local BOSS_EXCLUDE = { healthbars_row_width = true, healthbars_left_x = true }

local BOSS_ICONS, BOSS_TEXTS = {}, {}

for slot = 1, 16 do
	BOSS_ICONS[slot], BOSS_TEXTS[slot] = "boss_status_icon_" .. slot, "boss_status_stacks_" .. slot
end

-- Whether the reduced check counts the current side's indicators against the oracle's active ones;
-- test_status_parity turns it off once to show that the count is what catches a boss bar that
-- leaves indicators out.
Parity.overflow_count = true

local function deep_copy(value)
	if type(value) ~= "table" then
		return value
	end

	local copy = {}

	for k, v in pairs(value) do
		copy[k] = deep_copy(v)
	end

	return copy
end

-- A boss slot the last write gave an indicator: an icon, a number ("numbers only" DoTs have no icon),
-- or a colour. An indicator both sides place can draw nothing (a numbers-only DoT without a value:
-- no icon, text ""), but its write still colours the slot, while both writers empty a slot with
-- alpha 0 and the definition's slots start at alpha 0.
local function boss_occupied(widget, slot)
	local content, style = widget.content, widget.style
	local icon_color = style[BOSS_ICONS[slot]].color
	local text_color = style[BOSS_TEXTS[slot]].text_color

	return content[BOSS_ICONS[slot]] ~= nil or (content[BOSS_TEXTS[slot]] or "") ~= "" or
		(icon_color ~= nil and icon_color[1] ~= 0) or (text_color ~= nil and text_color[1] ~= 0)
end

-- The oracle's count of active indicators when it left some of them out of a shown boss widget (its
-- single row holds 8, its debuff row 8), else nil: its widget is then no oracle for this frame's
-- layout. It packs only in a shown update, and its hide keeps the lists, so a hidden widget's
-- lists may be stale and never count.
local function boss_overflow(boss, legacy_target)
	local state = boss.legacy.visible == true and legacy_target and
		legacy_target.healthbars_vanilla_boss_indicator_state

	if not state then
		return nil
	end

	local active = #state._active_dots + #state._active_debuffs

	return active > #state._placement_slots and active or nil
end

-- Whether a boss widget holds an indicator that draws nothing: an occupied slot without an icon or
-- a text, which only a numbers-only DoT without a value can be.
local function boss_blank(widget)
	for slot = 1, 16 do
		if boss_occupied(widget, slot) and widget.content[BOSS_ICONS[slot]] == nil and
			(widget.content[BOSS_TEXTS[slot]] or "") == "" then
			return true
		end
	end

	return false
end

-- The reduced check of a frame in which the oracle left indicators out: both widgets shown alike; the
-- current one shows exactly the oracle's active count; and the first of its occupied slots, in slot
-- order, show what the oracle's occupied slots show in slot order: icon, text, every channel of the
-- icon's and the text's colour, the text's alignment. Font sizes, offsets and sizes are not compared:
-- the current side's row starts earlier and may shrink.
local function overflow_differs(label, lw, nw, active)
	if lw.visible ~= nw.visible then
		return label .. ".visible: " .. tostring(lw.visible) .. " vs " .. tostring(nw.visible)
	end

	local occupied = {}

	for slot = 1, 16 do
		if boss_occupied(nw, slot) then
			occupied[#occupied + 1] = slot
		end
	end

	if Parity.overflow_count and #occupied ~= active then
		return string.format("%s: %d occupied, %d active (overflow)", label, #occupied, active)
	end

	local k = 0

	for slot = 1, 16 do
		if boss_occupied(lw, slot) then
			k = k + 1

			local new_slot = occupied[k]

			if not new_slot then
				return string.format("%s: the oracle's slot %d has no counterpart (overflow)", label, slot)
			end

			local li, ni = BOSS_ICONS[slot], BOSS_ICONS[new_slot]
			local lt, nt = BOSS_TEXTS[slot], BOSS_TEXTS[new_slot]
			local where = differ(lw.content[li], nw.content[ni]) and "icon" or
				differ(lw.content[lt], nw.content[nt]) and "text" or
				differ(lw.style[li].color, nw.style[ni].color) and "icon colour" or
				differ(lw.style[lt].text_color, nw.style[nt].text_color) and "text colour" or
				lw.style[lt].text_horizontal_alignment ~= nw.style[nt].text_horizontal_alignment and "alignment" or
				lw.style[lt].text_vertical_alignment ~= nw.style[nt].text_vertical_alignment and "alignment" or nil

			if where then
				return string.format("%s: the oracle's slot %d against slot %d, %s (overflow)", label, slot, new_slot,
					where)
			end
		end
	end

	return nil
end

-- After an overflow the current side has emptied slots the oracle never wrote; they keep the RGB,
-- font size and alignment of what they showed last (Layout.apply_boss empties a slot by its content
-- and alpha) and draw nothing. A copy of the current widget in which every slot empty on both sides
-- takes the oracle's fields, apart from what decides the draw: offset, size and alpha.
local function settled(lw, nw)
	local style = deep_copy(nw.style)

	for slot = 1, 16 do
		if not boss_occupied(lw, slot) and not boss_occupied(nw, slot) then
			for _, id in ipairs({ BOSS_ICONS[slot], BOSS_TEXTS[slot] }) do
				local from, to = lw.style[id], style[id]

				if from and to then
					for k, v in pairs(from) do
						if k ~= "offset" and k ~= "size" and k ~= "color" and k ~= "text_color" then
							to[k] = deep_copy(v)
						end
					end

					for _, key in ipairs({ "color", "text_color" }) do
						if from[key] and to[key] then
							to[key][2], to[key][3], to[key][4] = from[key][2], from[key][3], from[key][4]
						end
					end
				end
			end
		end
	end

	return { content = nw.content, style = style, visible = nw.visible, alpha_multiplier = nw.alpha_multiplier,
		passes = nw.passes }
end

-- The marker widget, then each boss pair: in a frame in which the oracle left indicators out, the
-- reduced check (and the pair diverged for the rest of the run); after one, the full comparison
-- with the slots empty on both sides settled; else the full comparison. With the oracle on both
-- sides, always the full comparison.
function Pair:compare()
	local legacy, new = self.legacy, self.new
	local problem = widget_differs("marker", legacy.widget, new.widget, self.exclude)

	if problem then
		return problem
	end

	if legacy.marker.remove ~= new.marker.remove then
		return "marker.remove: " .. tostring(legacy.marker.remove) .. " vs " .. tostring(new.marker.remove)
	end

	for i = 1, #self.bosses do
		local boss = self.bosses[i]
		local label = "boss " .. i
		local active = not self.oracle_layout and boss_overflow(boss, boss.target and self.targets.legacy[boss.target])
		local edge_problem, edge_drawn = BossAdditions.edge_problem(boss.new)
		local current = BossAdditions.without(boss.new)

		if not self.oracle_layout then
			if edge_problem then
				return label .. ": " .. edge_problem
			elseif edge_drawn and boss.new.visible then
				self.boss_edge_frames = self.boss_edge_frames + 1
			end
		end

		if active then
			boss.diverged = true
			self.boss_overflow_frames = self.boss_overflow_frames + 1

			if boss_blank(boss.new) then
				self.boss_overflow_blank_frames = self.boss_overflow_blank_frames + 1
			end

			problem = overflow_differs(label, boss.legacy, current, active)
		elseif boss.diverged then
			problem = widget_differs(label, boss.legacy, settled(boss.legacy, current), BOSS_EXCLUDE)
		else
			problem = widget_differs(label, boss.legacy, current, BOSS_EXCLUDE)
		end

		if problem then
			return problem
		end
	end

	return nil
end

-- The event log in a form that can be pasted into a scenario's `events`.
function Pair:replay()
	local lines = {}

	for i = 1, #self.log do
		local entry = self.log[i]
		local parts = {}

		for j = 1, #entry.events do
			local event = entry.events[j]
			local fields = {}

			for k = 1, #event do
				local v = event[k]

				fields[k] = type(v) == "string" and string.format("%q", v) or type(v) == "table" and describe(v) or
					tostring(v)
			end

			if event.unit then
				fields[#fields + 1] = "unit = " .. tostring(event.unit)
			end

			parts[j] = "{ " .. table.concat(fields, ", ") .. " }"
		end

		lines[#lines + 1] = string.format("[%d] = { %s }, -- t=%.6f", entry.frame, table.concat(parts, ", "), entry.t)
	end

	return table.concat(lines, "\n")
end

function Pair:report(problem)
	return string.format("frame %d (t=%.6f, %s schedule): %s\n  oracle:  %s\n  current: %s\n  events:\n%s",
		self.frame, self.t, self.forced and "forced" or "free", problem, status_list(self.legacy.marker),
		status_list(self.new.marker), self:replay())
end

Parity.Pair = Pair

-- Runs a scenario { name, options, frames, dt = number or function(frame), events = { [frame] =
-- { event, ... } } } with `overrides` over its options. Returns nil or the failure text, and the
-- pair.
function Parity.run(t, scenario, overrides)
	local options = merge(scenario.options or {}, overrides)
	local pair = Parity.new(t, options)
	local dt = scenario.dt or 1 / 60
	local events = scenario.events or {}

	for frame = 1, scenario.frames do
		local problem = pair:step(type(dt) == "function" and dt(frame) or dt, events[frame])

		if problem then
			return scenario.name .. (scenario.seed and " (seed " .. scenario.seed .. ")" or "") .. ", " .. problem, pair
		end
	end

	return nil, pair
end

return Parity
