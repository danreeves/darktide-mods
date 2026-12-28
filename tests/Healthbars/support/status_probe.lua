-- The status engine (HealthbarsStatus.lua) next to the status indicators' oracle, before the marker
-- file uses the engine: the oracle marker (support/status_parity.lua's oracle side, run alone) and
-- a standalone engine read one buff extension, and in every frame in which the oracle polled, the
-- engine polls too, with the same categories (Status.step). After every frame:
--   * the engine's active entries equal the oracle's marker.debuffs: the same indicators, and per
--     indicator the same stacks, percent (bit for bit), seconds left and, for the keyword
--     indicators, buff name; and has_active_debuff agrees;
--   * the poll reported a visibility change exactly when the oracle's signature changed;
--   * HealthbarsLayout's packing of the engine's list and Status.present give, slot by slot, what
--     the oracle wrote into its widget: icon, text, icon colour, font size, alignment, text colour,
--     text box size and both offsets; and the other slots are empty.
--
-- The engine reads the settings through mod:get, the oracle's Stagger source through a function
-- the probe adds to the oracle's template (its text is patched in memory, not on disk), the
-- Psykhanium's full-debug flag, and the gameplay clock the oracle's corrections read
-- (Status.set_clock); the probe keeps its own settings revision, one per setting change. A time is
-- compared in the engine's encoding (true: unknown, a negative number: an estimate), which the
-- oracle's corrections of increment 14 give too.
-- The oracle's post-kill hide empties its list without a poll; the probe then clears the engine's
-- state (Status.clear), as 998ccc2's marker file does.
--
-- Probe.new(t, options) takes status_parity's options (boss widgets are left out) and:
--   status_sources = { path = text }  text that runs instead of HealthbarsStatus.lua or
--                                      HealthbarsLayout.lua (engine mutants)
-- probe:step(dt, events) returns nil or a description of the first difference.

local Probe = {}

Probe.__index = Probe

local STATUS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"
local LAYOUT_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua"

-- The oracle hands out its Stagger source (a field on its template, copied by reference to the
-- marker's template copy).
local STAGGER_PATCH = {
	"local DEBUFF_DEFS = {\n",
	"template.hb_probe_stagger_status = _stagger_status\n\nlocal DEBUFF_DEFS = {\n",
}

local function merge(base, over)
	local result = {}

	for k, v in pairs(base or {}) do
		result[k] = v
	end

	for k, v in pairs(over or {}) do
		result[k] = v
	end

	return result
end

local function describe(value)
	if type(value) == "number" then
		return string.format("%.17g", value)
	elseif type(value) == "string" then
		return string.format("%q", value)
	elseif type(value) == "table" then
		local parts = {}

		for i = 1, #value do
			parts[i] = describe(value[i])
		end

		return "{" .. table.concat(parts, ",") .. "}"
	end

	return tostring(value)
end

-- Numbers bit for bit (also -0 against 0); nil and false alike (the oracle's nil is the engine's
-- false).
local function same(a, b)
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

local function finite(value)
	return value == false or type(value) == "number" and value == value and value ~= math.huge and
		value ~= -math.huge
end

-- A time may also be true (unknown).
local function finite_time(value)
	return value == true or finite(value)
end

function Probe.new(t, options)
	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local Mutants = dofile(t.root .. "tests/Healthbars/support/status_mutants.lua")
	local Corrections = dofile(t.root .. "tests/Healthbars/support/oracle_corrections.lua")
	-- The oracle with the intended corrections, as the pair runs it.
	local oracle_text = Mutants.apply(Corrections.text(t), { STAGGER_PATCH })
	local pair = Parity.new(t, merge(options, { single = true, legacy_sources = { [Parity.LEGACY_PATH] = oracle_text } }))
	local driver = pair.legacy
	local env = driver.env

	for path, text in pairs(options and options.status_sources or {}) do
		env.sources[path] = text
	end

	local mod = env.mod
	local Status = env:load(STATUS_PATH)
	local Layout = env:load(LAYOUT_PATH)
	local probe = setmetatable({
		pair = pair,
		driver = driver,
		env = env,
		Status = Status,
		Layout = Layout,
		grid = Layout.overhead_grid(120, 6),
		revision = 0,
		place_entry = {},
		place_slot = {},
		polls = 0,
		shown_frames = 0,
	}, Probe)

	Status.init({
		setting = function(id)
			return mod:get(id)
		end,
		mod = mod,
		buff_settings = env.G.require("scripts/settings/buff/buff_settings"),
		buff_templates = env.G.require("scripts/settings/buff/buff_templates"),
		providers = {
			-- The marker runs its template copy's functions, also after a reload of the module.
			stagger = function(unit)
				local data = driver.marker.template.hb_probe_stagger_status(unit)

				if data then
					return true, data.time_left
				end

				return false
			end,
		},
		strict = true,
	})
	Status.set_clock(function()
		return env.G.Managers.time:time("gameplay")
	end)

	probe.state = Status.new_state(driver.content.breed, 0)

	return probe
end

-- The engine's entries against the oracle's marker.debuffs.
function Probe:compare_entries()
	local Status, st = self.Status, self.state
	local marker = self.driver.marker
	local debuffs = marker.debuffs
	local by_type = {}

	for k = 1, #debuffs do
		by_type[debuffs[k].type] = debuffs[k]
	end

	if #debuffs ~= st.n then
		return string.format("%d active indicators, the oracle has %d", st.n, #debuffs)
	end

	for k = 1, st.n do
		local i = st.list[k]
		local id = Status.IDS[i]
		local d = by_type[id]

		if not d then
			return id .. " is active, the oracle has no " .. id
		end

		for _, field in ipairs({ { "stacks", "stacks" }, { "percent", "percent" }, { "time", "time_left" } }) do
			local value = st[field[1]][i]

			if not same(value, d[field[2]]) then
				return string.format("%s.%s: %s, the oracle has %s", id, field[1], describe(value), describe(d[field[2]]))
			end

			if not (field[1] == "time" and finite_time or finite)(value) then
				return string.format("%s.%s is not finite: %s", id, field[1], describe(value))
			end
		end

		if Status.REGISTRY[i].rule == "keyword" then
			if not same(st.name[i], d.template_name) then
				return string.format("%s.name: %s, the oracle has %s", id, describe(st.name[i]), describe(d.template_name))
			end
		elseif d.template_name ~= nil and d.template_name ~= Status.REGISTRY[i].sources[1][1] then
			return string.format("%s: the oracle names %s, not its constant template", id, describe(d.template_name))
		end
	end

	local content = self.driver.content

	if content.has_active_debuff ~= (st.n > 0) then
		return "has_active_debuff: " .. tostring(content.has_active_debuff) .. ", the engine has " .. st.n
	end

	return nil
end

local function color_differs(a, b)
	for c = 1, 4 do
		if not same(a[c], b[c]) then
			return true
		end
	end

	return false
end

-- What the engine would write into the slots against the oracle's widget.
function Probe:compare_slots()
	local Status, Layout, st = self.Status, self.Layout, self.state
	local content, style = self.driver.content, self.driver.widget.style
	local placed = Layout.pack_overhead(st.list, st.n, Status.IS_DOT, self.place_entry, self.place_slot)
	local label_row = content.healthbars_show_info_label == true
	local xs, ys = self.grid.x, label_row and self.grid.y_label or self.grid.y
	local used = {}

	for p = 1, placed do
		local slot, i = self.place_slot[p], self.place_entry[p]
		local P = Status.present(st, i)
		local icon_id, text_id = Layout.ICON_IDS[slot], Layout.TEXT_IDS[slot]
		local icon_style, text_style = style[icon_id], style[text_id]
		local where = string.format("slot %d (%s)", slot, Status.IDS[i])
		local h, v = P.centered and "center" or "right", P.centered and "center" or "bottom"

		used[slot] = true

		if content[icon_id] ~= P.icon then
			return where .. " icon: " .. describe(P.icon) .. ", the oracle has " .. describe(content[icon_id])
		elseif content[text_id] ~= P.text then
			return where .. " text: " .. describe(P.text) .. ", the oracle has " .. describe(content[text_id])
		elseif color_differs(P.color, icon_style.color) then
			return where .. " colour: " .. describe(P.color) .. ", the oracle has " .. describe(icon_style.color)
		elseif text_style.font_size ~= P.font_size then
			return where .. " font size: " .. P.font_size .. ", the oracle has " .. describe(text_style.font_size)
		elseif text_style.text_horizontal_alignment ~= h or text_style.text_vertical_alignment ~= v then
			return where .. " alignment: " .. h .. "/" .. v .. ", the oracle has " ..
				tostring(text_style.text_horizontal_alignment) .. "/" .. tostring(text_style.text_vertical_alignment)
		elseif color_differs(P.text_color, text_style.text_color) then
			return where .. " text colour: " .. describe(P.text_color) .. ", the oracle has " ..
				describe(text_style.text_color)
		elseif text_style.size[1] ~= (P.wide and 29 or Layout.ICON_SIZE) or text_style.size[2] ~= Layout.ICON_SIZE then
			return where .. " text box: " .. (P.wide and "wide" or "the slot's") .. ", the oracle has " ..
				describe(text_style.size)
		elseif not same(icon_style.offset[1], xs[slot]) or not same(icon_style.offset[2], ys[slot]) or
			not same(text_style.offset[1], P.wide and not P.centered and xs[slot] - 2 or xs[slot]) or
			not same(text_style.offset[2], ys[slot]) then
			return where .. " offset: " .. describe(xs[slot]) .. "," .. describe(ys[slot]) .. ", the oracle has " ..
				describe(icon_style.offset)
		end
	end

	for slot = 1, Layout.SLOTS do
		if not used[slot] and (content[Layout.ICON_IDS[slot]] ~= nil or content[Layout.TEXT_IDS[slot]] ~= "") then
			return string.format("slot %d: empty for the engine, the oracle has %s %s", slot,
				describe(content[Layout.ICON_IDS[slot]]), describe(content[Layout.TEXT_IDS[slot]]))
		end
	end

	return nil
end

function Probe:step(dt, events)
	local pair, driver, Status, st = self.pair, self.driver, self.Status, self.state

	pair.frame = pair.frame + 1
	pair.t = pair.t + dt

	if events and #events > 0 then
		pair.log[#pair.log + 1] = { frame = pair.frame, t = pair.t, events = events }

		for i = 1, #events do
			local kind = events[i][1]

			pair:apply(events[i])

			if kind == "set" or kind == "revision" then
				self.revision = self.revision + 1
			end
		end
	end

	pair.fake:update(pair.t)

	local marker, content = driver.marker, driver.content

	if marker.remove == true then
		driver:skip(dt)

		return nil
	end

	-- What the update function reads before its status block.
	local mod = self.env.mod
	local full_debug = mod._psykhanium_full_debug_display == true
	local visible = content.post_kill_ui_visible ~= false
	local features = driver.features
	local show_dots = visible and (full_debug or features.show_dots == true)
	local show_debuffs = visible and (full_debug or features.show_debuffs == true)
	local timer, signature = marker.debuff_check_timer, marker._debuff_sig

	driver:update(dt)

	-- The oracle's timer is 0 after an update only when it polled (dt is never 0).
	local due = marker.debuff_check_timer == 0 and (timer ~= 0 or timer + dt >= 0.1)
	local problem

	Status.refresh(self.revision, full_debug)

	if due then
		local combo = (show_dots and 2 or 0) + (show_debuffs and 1 or 0)
		local extension = self.env.units[driver.unit].buff_system
		local changed = Status.step(st, extension, driver.unit, combo)

		st.polls = st.polls + 1
		self.polls = self.polls + 1

		if changed ~= (marker._debuff_sig ~= signature) then
			problem = string.format("visibility change: the engine says %s, the oracle's signature %q -> %q",
				tostring(changed), tostring(signature), tostring(marker._debuff_sig))
		end
	end

	-- The post-kill hide in this update.
	if visible and content.post_kill_ui_visible == false then
		Status.clear(st)
	end

	problem = problem or self:compare_entries() or self:compare_slots()

	if problem then
		return string.format("frame %d (t=%.6f): %s\n  oracle: %s\n  events:\n%s", pair.frame, pair.t, problem,
			describe(marker._debuff_sig), pair:replay())
	end

	if st.n > 0 then
		self.shown_frames = self.shown_frames + 1
	end

	return nil
end

-- Runs a scenario of support/status_scenarios.lua with `overrides` over its options. Returns nil or
-- the failure text, and the probe.
function Probe.run(t, scenario, overrides)
	local probe = Probe.new(t, merge(scenario.options, overrides))
	local dt = scenario.dt or 1 / 60
	local events = scenario.events or {}

	for frame = 1, scenario.frames do
		local problem = probe:step(type(dt) == "function" and dt(frame) or dt, events[frame])

		if problem then
			return scenario.name .. (scenario.seed and " (seed " .. scenario.seed .. ")" or "") .. ", " .. problem, probe
		end
	end

	return nil, probe
end

return Probe
