-- HealthbarsLayout.lua: the status indicator slots' ids, positions and packing, against the code
-- they replace in ddf28d8's HealthbarMarker.lua (the oracle, fixtures/legacy/): the slot caches
-- (lines 300-333), the boss definition's positions (633-693), and the two packings (the marker's
-- in update_function, 2421-2450; the boss bar's in _pack_indicator_placements, 2067-2119).

local LAYOUT_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua"
local ORACLE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
local MARKER_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua"

local function load_layout(t)
	return t.Env.new():load(LAYOUT_PATH)
end

-- Bit for bit: -0 is not 0.
local function same_number(a, b)
	return a == b and (a ~= 0 or 1 / a == 1 / b)
end

-- The oracle's overhead slot positions (lines 300-319) for a bar of this size.
local function oracle_overhead(width, height)
	local base = -((height * 0.5) + 5 + (25 * 0.5))
	local armour_base = base - 20
	local x, y, y_label = {}, {}, {}

	for i = 1, 16 do
		local col = (i - 1) % 8
		local row = math.floor((i - 1) / 8)
		local row_y_offset = row * (25 + 4)

		x[i] = -(width * 0.5) + (25 * 0.5) + col * (25 + 4)
		y[i] = base - row_y_offset
		y_label[i] = armour_base - row_y_offset
	end

	return x, y, y_label
end

-- The oracle's boss slot positions (lines 637-646).
local function oracle_boss(width, center_x)
	local left_x = center_x - width * 0.5 + 25 * 0.5
	local x, y = {}, {}

	for i = 1, 16 do
		x[i] = left_x + ((i - 1) % 8) * (25 + 4)
		y[i] = -61 + math.floor((i - 1) / 8) * (25 + 4)
	end

	return x, y
end

-- Entry ids in placement order: the DoTs of ddf28d8's DOT_ORDER (1-6), then the debuffs of its
-- DEBUFF_ORDER (7-15).
local ENTRIES = 15
local DOTS = 6

-- Park-Miller, as the parity scenarios' generator.
local function lcg(seed)
	local state = seed % 2147483646 + 1

	return function(n)
		state = state * 48271 % 2147483647

		return state % n
	end
end

-- The marker file in its own environment, with the mod's default settings and the fixtures' icons
-- and colours, and the status engine and layout it loaded (template.get_status).
local function load_marker(t)
	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local colors = dofile(t.root .. "tests/Healthbars/fixtures/status_colors.lua")
	local settings = {}

	for id, value in pairs(Parity.defaults(t)) do
		settings[id] = value
	end

	local env = t.Env.new({ settings = settings })

	env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
	env.mod.textures = colors.textures
	env.mod.colors = colors.colors(settings.warpfire_color_option)

	for _, name in ipairs({ "_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
		env.mod[name] = {}
	end

	local template = env:load(MARKER_PATH)
	local Status, Layout = template.get_status()

	return env, template, Status, Layout, colors
end

-- A widget built from a definition, as the world markers' and the boss element's do.
local function new_widget(env, definition)
	return {
		visible = true,
		content = env.deep_clone(definition.content),
		style = env.deep_clone(definition.style),
		passes = definition.passes,
	}
end

local function copy4(color)
	return { color[1], color[2], color[3], color[4] }
end

-- A renderer without widgets, as Path R's will be: it reads a state through the engine's and the
-- layout's API alone (the amendment's 2.5, points 1 to 6) and keeps what it would draw per slot in
-- `cache` (false: an empty slot), refilled only when the state says the slots are out of date.
local function headless_overhead(cache, st, Status, Layout, grid, label_row, revision, entries, slots)
	if not (st.dirty or st.applied_revision ~= revision or st.applied_label_row ~= label_row) then
		return
	end

	st.applied_revision, st.applied_label_row = revision, label_row

	if st.n == 0 and st.shown_n == 0 then
		st.dirty = false

		return
	end

	for slot = 1, Layout.SLOTS do
		cache[slot] = false
	end

	local placed = Layout.pack_overhead(st.list, st.n, Status.IS_DOT, entries, slots)
	local ys = label_row and grid.y_label or grid.y

	for k = 1, placed do
		local slot = slots[k]
		local P = Status.present(st, entries[k])

		cache[slot] = {
			icon = P.icon,
			color = copy4(P.color),
			text = P.text,
			font_size = P.font_size,
			h = P.centered and "center" or "right",
			v = P.centered and "center" or "bottom",
			text_color = copy4(P.text_color),
			x = grid.x[slot],
			y = ys[slot],
		}
	end

	Status.mark_shown(st)
end

-- The same for a boss bar: what a write of the state would draw per slot, from the packing and
-- Status.present, computed afresh on every call. Returns the number of placed slots.
local function headless_boss(cache, st, Status, Layout, single_row, entries, slots)
	for slot = 1, Layout.SLOTS do
		cache[slot] = false
	end

	if st.n == 0 then
		return 0
	end

	local placed = Layout.pack_boss(st.list, st.n, Status.IS_DOT, single_row, entries, slots)

	for k = 1, placed do
		local P = Status.present(st, entries[k])

		cache[slots[k]] = {
			icon = P.icon,
			color = copy4(P.color),
			text = P.text,
			font_size = P.font_size,
			h = P.centered and "center" or "right",
			v = P.centered and "center" or "bottom",
			text_color = copy4(P.text_color),
		}
	end

	return placed
end

-- The widget's slots against the headless cache; with `offsets`, the positions too; with
-- `empty_alpha`, an empty slot's colours must have alpha 0 (a boss bar's).
local function cache_differs(widget, cache, icon_ids, text_ids, offsets, empty_alpha)
	local content, style = widget.content, widget.style

	for slot = 1, #icon_ids do
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local c = cache[slot]
		local where = "slot " .. slot .. " "

		if not c then
			if content[icon_id] ~= nil or content[text_id] ~= "" then
				return where .. "is empty headless, the widget has " .. tostring(content[icon_id]) .. " " ..
					tostring(content[text_id])
			elseif empty_alpha and (style[icon_id].color[1] ~= 0 or style[text_id].text_color[1] ~= 0) then
				return where .. "is empty, but its colours are not transparent"
			end
		else
			local icon_style, text_style = style[icon_id], style[text_id]

			if content[icon_id] ~= c.icon then
				return where .. "icon " .. tostring(c.icon) .. " vs " .. tostring(content[icon_id])
			elseif content[text_id] ~= c.text then
				return where .. "text " .. c.text .. " vs " .. tostring(content[text_id])
			elseif text_style.font_size ~= c.font_size then
				return where .. "font size " .. c.font_size .. " vs " .. tostring(text_style.font_size)
			elseif text_style.text_horizontal_alignment ~= c.h or text_style.text_vertical_alignment ~= c.v then
				return where .. "alignment " .. c.h .. "/" .. c.v
			elseif text_style.size[1] ~= 25 or text_style.size[2] ~= 25 then
				return where .. "text box"
			end

			for i = 1, 4 do
				if icon_style.color[i] ~= c.color[i] then
					return where .. "icon colour"
				elseif text_style.text_color[i] ~= c.text_color[i] then
					return where .. "text colour"
				end
			end

			if offsets and not (same_number(icon_style.offset[1], c.x) and same_number(icon_style.offset[2], c.y) and
				same_number(text_style.offset[1], c.x) and same_number(text_style.offset[2], c.y)) then
				return where .. "offset"
			end
		end
	end

	return nil
end

-- The oracle's packing of the active entries (active[id] = true) into slot_of[slot] = id; both
-- clear slot_of first.
local function oracle_pack_overhead(active, slot_of)
	local debuffs, dots = {}, {}

	for id = DOTS + 1, ENTRIES do
		if active[id] then
			debuffs[#debuffs + 1] = id
		end
	end

	for id = 1, DOTS do
		if active[id] then
			dots[#dots + 1] = id
		end
	end

	local placements = {}

	if #debuffs > 0 then
		for i = 1, #debuffs do
			if i > 8 then
				break
			end

			placements[#placements + 1] = { slot = i, debuff = debuffs[i] }
		end

		for i = 1, #dots do
			if i > 8 then
				break
			end

			placements[#placements + 1] = { slot = 8 + i, debuff = dots[i] }
		end
	else
		for i = 1, #dots do
			if i > 8 then
				break
			end

			placements[#placements + 1] = { slot = i, debuff = dots[i] }
		end
	end

	for p = 1, #placements do
		if placements[p].slot <= 16 then
			slot_of[placements[p].slot] = placements[p].debuff
		end
	end
end

local function oracle_pack_boss(active, single_row, slot_of)
	local debuffs, dots = {}, {}

	for id = DOTS + 1, ENTRIES do
		if active[id] then
			debuffs[#debuffs + 1] = id
		end
	end

	for id = 1, DOTS do
		if active[id] then
			dots[#dots + 1] = id
		end
	end

	local slots, entries = {}, {}

	if single_row then
		local last_slot = 16
		local slot = 8

		for i = 1, #dots do
			if slot >= last_slot then
				break
			end

			slot = slot + 1
			slots[#slots + 1] = slot
			entries[#entries + 1] = dots[i]
		end

		for i = 1, #debuffs do
			if slot >= last_slot then
				break
			end

			slot = slot + 1
			slots[#slots + 1] = slot
			entries[#entries + 1] = debuffs[i]
		end
	else
		local dot_slot_offset = #debuffs > 0 and 0 or 8

		for i = 1, #dots do
			if i > 8 then
				break
			end

			slots[#slots + 1] = dot_slot_offset + i
			entries[#entries + 1] = dots[i]
		end

		if #debuffs > 0 then
			for i = 1, #debuffs do
				if i > 8 then
					break
				end

				slots[#slots + 1] = 8 + i
				entries[#entries + 1] = debuffs[i]
			end
		end
	end

	for p = 1, #slots do
		if slots[p] <= 16 then
			slot_of[slots[p]] = entries[p]
		end
	end
end

-- Deep comparison that fails on the first difference, numbers bit for bit, functions skipped.
local function same_definition(t, a, b, path)
	if type(a) == "number" and type(b) == "number" then
		t.ok(same_number(a, b), path .. ": " .. string.format("%.17g vs %.17g", a, b))

		return
	end

	if type(a) ~= "table" or type(b) ~= "table" then
		if type(a) ~= "function" then
			t.eq(b, a, path)
		end

		return
	end

	for k, v in pairs(a) do
		same_definition(t, v, b[k], path .. "." .. tostring(k))
	end

	for k in pairs(b) do
		t.ok(a[k] ~= nil, path .. "." .. tostring(k) .. " only in the current file")
	end
end

return {
	{ "ids, sizes and layers", function(t)
		local Layout = load_layout(t)

		t.eq(Layout.SLOTS, 16)
		t.eq(Layout.COLS, 8)
		t.eq(Layout.ICON_SIZE, 25)
		t.eq(Layout.ICON_Z, 10)
		t.eq(Layout.TEXT_Z, 11)
		t.eq(Layout.BOSS_Z, 100)

		for i = 1, 16 do
			t.eq(Layout.ICON_IDS[i], "status_icon_" .. i)
			t.eq(Layout.TEXT_IDS[i], "status_stacks_" .. i)
			t.eq(Layout.BOSS_ICON_IDS[i], "boss_status_icon_" .. i)
			t.eq(Layout.BOSS_TEXT_IDS[i], "boss_status_stacks_" .. i)
		end

		t.eq(#Layout.ICON_IDS, 16)
		t.eq(Layout.init({ slots = 4, boss_z = 7 }), Layout)
		t.eq(#Layout.ICON_IDS, 4)
		t.eq(Layout.BOSS_Z, 7)
	end },

	{ "the grids are the oracle's positions, bit for bit", function(t)
		local Layout = load_layout(t)

		for _, size in ipairs({ { 120, 6 }, { 60, 6 }, { 200, 10 }, { 121.5, 7 } }) do
			local grid = Layout.overhead_grid(size[1], size[2])
			local x, y, y_label = oracle_overhead(size[1], size[2])

			for i = 1, 16 do
				t.ok(same_number(grid.x[i], x[i]), "x " .. i)
				t.ok(same_number(grid.y[i], y[i]), "y " .. i)
				t.ok(same_number(grid.y_label[i], y_label[i]), "y_label " .. i)
			end
		end

		for _, bar in ipairs({ { 305, 0 }, { 228, -38.5 }, { 228, 38.5 }, { 600, 0 } }) do
			local grid = Layout.boss_grid(bar[1], bar[2])
			local x, y = oracle_boss(bar[1], bar[2])

			for i = 1, 16 do
				t.ok(same_number(grid.x[i], x[i]), "boss x " .. i)
				t.ok(same_number(grid.y[i], y[i]), "boss y " .. i)
			end
		end

		-- The marker's own bar: the first slot sits 12.5 units right of the bar's left end, its row
		-- 5 units below the bar.
		local grid = Layout.overhead_grid(120, 6)

		t.eq(grid.x[1], -47.5)
		t.eq(grid.y[1], -20.5)
		t.eq(grid.y_label[9], -69.5)
	end },

	{ "x follows the bar's width; a grid is built once per size", function(t)
		local Layout = load_layout(t)
		local narrow, wide = Layout.overhead_grid(120, 6), Layout.overhead_grid(180, 6)

		for i = 1, 16 do
			t.eq(wide.x[i] - narrow.x[i], -30)
			t.eq(wide.y[i], narrow.y[i])
		end

		t.eq(Layout.overhead_grid(120, 6), narrow)
		t.ok(Layout.overhead_grid(120, 8) ~= narrow)
	end },

	{ "the packers place every set of active indicators as the oracle did", function(t)
		local Layout = load_layout(t)
		local is_dot, list, active = {}, {}, {}
		local out_entry, out_slot = {}, {}
		local expected, got = {}, {}

		for id = 1, ENTRIES do
			is_dot[id] = id <= DOTS
		end

		local function check(placed, mask, label)
			for slot = 1, 16 do
				got[slot] = nil
			end

			for p = 1, placed do
				t.ok(got[out_slot[p]] == nil, label .. ": slot " .. out_slot[p] .. " twice, mask " .. mask)
				got[out_slot[p]] = out_entry[p]
			end

			for slot = 1, 16 do
				if got[slot] ~= expected[slot] then
					t.fail(string.format("%s, mask %d: slot %d holds %s, the oracle %s", label, mask, slot,
						tostring(got[slot]), tostring(expected[slot])))
				end
			end
		end

		for mask = 0, 2 ^ ENTRIES - 1 do
			local n = 0

			for id = 1, ENTRIES do
				local on = bit.band(mask, bit.lshift(1, id - 1)) ~= 0

				active[id] = on

				if on then
					n = n + 1
					list[n] = id
				end
			end

			for slot = 1, 16 do
				expected[slot] = nil
			end

			oracle_pack_overhead(active, expected)
			check(Layout.pack_overhead(list, n, is_dot, out_entry, out_slot), mask, "marker")

			for _, single_row in ipairs({ false, true }) do
				for slot = 1, 16 do
					expected[slot] = nil
				end

				oracle_pack_boss(active, single_row, expected)
				check(Layout.pack_boss(list, n, is_dot, single_row, out_entry, out_slot), mask,
					single_row and "boss, one row" or "boss")
			end
		end
	end },

	{ "the packers allocate nothing", function(t)
		local Layout = load_layout(t)
		local is_dot = { true, true, true, true, true, true }
		local list = { 1, 3, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
		local out_entry, out_slot = {}, {}

		-- A full collection shrinks the Lua stack, which the first calls after it grow again once
		-- (see test_alloc.lua), so the warm-up calls come after it.
		collectgarbage("collect")
		collectgarbage("stop")

		for _ = 1, 10 do
			Layout.pack_overhead(list, #list, is_dot, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, true, out_entry, out_slot)
			Layout.overhead_grid(120, 6)
		end

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			Layout.pack_overhead(list, #list, is_dot, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, true, out_entry, out_slot)
			Layout.overhead_grid(120, 6)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "KB allocated")
	end },

	{ "a renderer without widgets gets what the slot writer writes, through the engine's API alone", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local descriptions = Settings.describe(Settings.load(t.Env))
		local choices = { { "dot_numbers_only", { true, false } }, { "dot_text_font_size", { 10, 14, 24 } },
			{ "debuff_text_font_size", { 10, 14, 24 } }, { "stagger", { true, false } } }

		for _, d in ipairs(descriptions) do
			if d.options and d.id:find("_display$") then
				choices[#choices + 1] = { d.id, d.options }
			end
		end

		local names = fixture.names
		local grid = Layout.overhead_grid(120, 6)
		local entries, slots = {}, {}
		local placed_slots = 0

		for _, breed in ipairs({ Parity.BREEDS.gunner, Parity.BREEDS.executor, Parity.BREEDS.poxwalker }) do
			for seed = 1, 4 do
				local rnd = lcg(seed * 131 + #breed.name)
				local fake = Fake.new({ templates = fixture.templates })
				local widget = new_widget(env, template.create_widget_defintion(template, "pivot"))
				local with_widget, headless = Status.new_state(breed, 0), Status.new_state(breed, 0)
				local cache = {}
				local revision, label_row = template.get_settings_revision(), false
				local now = 0

				for slot = 1, Layout.SLOTS do
					cache[slot] = false
				end

				Layout.clear_overhead(widget.content, nil)

				for step = 1, 400 do
					now = now + 0.05
					env.t = now

					if rnd(3) == 0 then
						fake:add(names[1 + rnd(#names)], now, 1 + rnd(4))
					end

					if rnd(6) == 0 then
						fake:remove(names[1 + rnd(#names)], 1 + rnd(3))
					end

					if rnd(10) == 0 then
						fake:set_progress(names[1 + rnd(#names)], rnd(101) / 100, now)
					end

					if rnd(25) == 0 then
						env.mod._stagger_end_times.enemy = now + rnd(30) / 10
					end

					if rnd(12) == 0 then
						local choice = choices[1 + rnd(#choices)]

						env.settings[choice[1]] = choice[2][1 + rnd(#choice[2])]
						template.on_settings_changed()
						revision = template.get_settings_revision()
					end

					if rnd(15) == 0 then
						label_row = not label_row
					end

					fake:update(now)
					Status.refresh(revision, false)

					if rnd(2) == 0 then
						local combo = rnd(8) == 0 and 0 or 1 + rnd(3)

						Status.step(with_widget, fake, "enemy", combo)
						Status.step(headless, fake, "enemy", combo)
					end

					if rnd(40) == 0 then
						Status.clear(with_widget)
						Layout.clear_overhead(widget.content, with_widget)
						Status.clear(headless)

						for slot = 1, Layout.SLOTS do
							cache[slot] = false
						end

						Status.mark_shown(headless)
					end

					if with_widget.dirty or with_widget.applied_revision ~= revision or
						with_widget.applied_label_row ~= label_row then
						placed_slots = placed_slots + Layout.apply_overhead(widget.content, widget.style, with_widget, grid,
							label_row, revision)
					end

					headless_overhead(cache, headless, Status, Layout, grid, label_row, revision, entries, slots)

					local problem = cache_differs(widget, cache, Layout.ICON_IDS, Layout.TEXT_IDS, true)

					if problem then
						t.fail(string.format("%s seed %d step %d: %s", breed.name, seed, step, problem))
					end

					for _, field in ipairs({ "n", "shown_n", "dirty", "applied_revision", "applied_label_row" }) do
						t.eq(headless[field], with_widget[field], field)
					end
				end
			end
		end

		t.ok(placed_slots > 2000, "slots written: " .. placed_slots)
	end },

	{ "a renderer without widgets gets what the boss bar writer writes, through the engine's API alone", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local names = fixture.names
		local entries, slots = {}, {}
		local counters = Layout.counters
		local placed_slots, writes, skipped = 0, 0, 0

		for seed = 1, 6 do
			local rnd = lcg(seed * 977)
			local fakes = { Fake.new({ templates = fixture.templates }), Fake.new({ templates = fixture.templates }) }
			-- Two widgets and two targets whose states trade them, as the boss element re-sorts its
			-- groups; a target may also be on no widget for a while.
			local widgets = {
				new_widget(env, template.create_vanilla_boss_indicator_definition(305, 0)),
				new_widget(env, template.create_vanilla_boss_indicator_definition(305, 0)),
			}
			local states = { Status.new_state(Parity.BREEDS.plague_ogryn, 0), Status.new_state(Parity.BREEDS.captain, 0) }
			local shown = { 1, 2 }
			local single_row = { false, false }
			local caches = { {}, {} }
			local revision, full_debug = template.get_settings_revision(), false
			-- The test's own model of when a write is due, without the layout's stamps: per widget the
			-- state it last wrote, that state's write count then, the key and the row, and whether it
			-- was hidden since; per state its write count.
			local model = { {}, {} }
			local state_writes = { [states[1]] = 0, [states[2]] = 0 }
			local now = 0

			for step = 1, 400 do
				now = now + 0.05
				env.t = now

				for j = 1, 2 do
					local fake = fakes[j]

					if rnd(3) == 0 then
						fake:add(names[1 + rnd(#names)], now, 1 + rnd(4))
					end

					if rnd(5) == 0 then
						fake:remove(names[1 + rnd(#names)], 1 + rnd(4))
					end

					if rnd(40) == 0 then
						fake:clear()
					end

					fake:update(now)
				end

				if rnd(10) == 0 then
					env.settings.dot_numbers_only = rnd(2) == 0
					env.settings.skullcrusher_display = rnd(2) == 0 and "percent" or "stacks"
					template.on_settings_changed()
					revision = template.get_settings_revision()
				end

				-- The Psykhanium's full-debug flag: a resolution without a revision.
				if rnd(30) == 0 then
					full_debug = not full_debug
				end

				for i = 1, 2 do
					if rnd(20) == 0 then
						single_row[i] = not single_row[i]
					end
				end

				if rnd(12) == 0 then
					shown[1], shown[2] = shown[2], shown[1]
				end

				if rnd(25) == 0 then
					shown[1 + rnd(2)] = false
				elseif rnd(25) == 0 then
					shown[1], shown[2] = 1, 2
				end

				Status.refresh(revision, full_debug)

				local key = Status.counters.resolves

				if rnd(2) == 0 then
					Status.poll(states[1], fakes[1], "boss", 3)
					Status.poll(states[2], fakes[2], "boss", 3)
				end

				for i = 1, 2 do
					local widget, cache, m = widgets[i], caches[i], model[i]
					local st = shown[i] and states[shown[i]]

					if not st or rnd(30) == 0 then
						Layout.hide_boss(widget)
						m.hidden = true

						for slot = 1, Layout.SLOTS do
							cache[slot] = false
						end
					else
						local due = st.dirty or m.hidden ~= false or m.state ~= st or m.state_writes ~= state_writes[st] or
							m.key ~= key or m.row ~= single_row[i]
						local before = counters.boss_writes
						local placed = Layout.apply_boss(widget, st, single_row[i], key)
						local headless = headless_boss(cache, st, Status, Layout, single_row[i], entries, slots)

						if placed == false then
							skipped = skipped + 1
							t.eq(counters.boss_writes, before, "a write counted without one")
						else
							writes = writes + 1
							placed_slots = placed_slots + placed
							t.eq(placed, headless, "placed")
							t.eq(counters.boss_writes, before + 1, "writes counted")
							state_writes[st] = state_writes[st] + 1
							m.state, m.state_writes, m.key, m.row, m.hidden = st, state_writes[st], key, single_row[i], false
							t.eq(st.dirty, false, "the shown baseline recorded")
						end

						t.eq(placed ~= false, due and true or false,
							string.format("seed %d step %d widget %d: written when due", seed, step, i))
						t.eq(widget.visible, headless > 0, "visible")
						t.eq(widget.content.healthbars_indicator_active, true)
					end

					local problem = cache_differs(widget, cache, Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS, false, true)

					if problem then
						t.fail(string.format("seed %d step %d widget %d: %s", seed, step, i, problem))
					end
				end
			end
		end

		t.ok(placed_slots > 2000, "slots written: " .. placed_slots)
		t.ok(writes > 500, "writes: " .. writes)
		t.ok(skipped > 1000, "nothing written: " .. skipped)
	end },

	{ "the boss bar writer writes a widget once per change and the hide once, and takes one without content", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local widget = new_widget(env, template.create_vanilla_boss_indicator_definition(305, 0))
		local other = new_widget(env, template.create_vanilla_boss_indicator_definition(305, 0))
		local content = widget.content
		local st = Status.new_state(Parity.BREEDS.plague_ogryn, 0)
		local st2 = Status.new_state(Parity.BREEDS.plague_ogryn, 0)
		local counters = Layout.counters

		t.eq(st.boss_stamp, 0, "a new state's stamp")
		Status.refresh(template.get_settings_revision(), false)

		local key = Status.counters.resolves
		local writes = counters.boss_writes

		-- Written: a sentinel in a slot that every write empties.
		local function written(label)
			local was = content.boss_status_stacks_3 ~= "sentinel"

			content.boss_status_stacks_3 = "sentinel"

			return was, label
		end

		-- A new widget holds the game's placeholder material until the first write empties it.
		t.eq(content.boss_status_icon_1, "content/ui/materials/base/ui_default_base")
		t.eq(Layout.apply_boss(widget, st, false, key), 0)
		t.eq(widget.visible, false, "the writer hides a widget with nothing to show")
		t.eq(content.boss_status_icon_1, nil)
		t.eq(content.healthbars_indicator_active, true)
		t.eq(counters.boss_writes, writes + 1)
		t.ok(st.boss_stamp > 0, "the stamp recorded")
		t.eq(st.applied_revision, key)
		t.eq(st.applied_label_row, false)
		written()

		-- Nothing changed: nothing written, whatever the widget's visible flag says.
		t.eq(Layout.apply_boss(widget, st, false, key), false)
		widget.visible = true
		t.eq(Layout.apply_boss(widget, st, false, key), false)
		t.eq(content.boss_status_stacks_3, "sentinel", "no write")
		t.eq(counters.boss_writes, writes + 1)
		widget.visible = false

		-- Each trigger writes once: another key, another row mode, a hide (the mark), a new widget,
		-- another state, the state back after it was written elsewhere.
		t.eq(Layout.apply_boss(widget, st, false, key + 1), 0)
		t.ok(written(), "a new key")
		t.eq(Layout.apply_boss(widget, st, false, key + 1), false)
		t.eq(Layout.apply_boss(widget, st, true, key + 1), 0)
		t.ok(written(), "another row mode")
		t.eq(Layout.apply_boss(widget, st, true, key + 1), false)
		content.healthbars_indicator_active = false
		t.eq(Layout.apply_boss(widget, st, true, key + 1), 0)
		t.ok(written(), "marked unwritten")
		t.eq(Layout.apply_boss(widget, st, true, key + 1), false)
		t.eq(Layout.apply_boss(other, st, true, key + 1), 0, "a new widget with the same state")
		t.eq(Layout.apply_boss(widget, st, true, key + 1), 0)
		t.ok(written(), "the state was written elsewhere since")
		t.eq(Layout.apply_boss(widget, st2, true, key + 1), 0)
		t.ok(written(), "another state")
		t.eq(Layout.apply_boss(widget, st2, true, key + 1), false)
		t.eq(Layout.apply_boss(widget, st, true, key + 1), 0)
		t.ok(written(), "the first state back")
		t.eq(Layout.apply_boss(widget, st, true, key + 1), false)
		t.ok(not written(), "nothing written since")
		t.eq(counters.boss_writes, writes + 8)

		-- Something to show: a poll that changed the state marks it; written once, then up to date.
		fake:add("bleed", 0, 3)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.dirty, true)
		t.eq(Layout.apply_boss(widget, st, false, key + 1), 1)
		t.eq(content.boss_status_stacks_9, "3", "a DoT alone takes the row nearest the bar")
		t.eq(widget.visible, true)
		t.eq(st.dirty, false, "the write is the shown baseline")
		t.eq(st.shown_n, 1)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.dirty, false, "an unchanged poll")
		t.eq(Layout.apply_boss(widget, st, false, key + 1), false)

		-- A hide empties the slots and marks the widget inactive; a second hide writes nothing.
		Layout.hide_boss(widget)
		t.eq(widget.visible, false)
		t.eq(content.healthbars_indicator_active, false)
		t.eq(content.boss_status_stacks_9, "")
		t.eq(widget.style.boss_status_stacks_9.text_color[1], 0)
		content.boss_status_stacks_9 = "sentinel"
		Layout.hide_boss(widget)
		t.eq(content.boss_status_stacks_9, "sentinel", "no write")

		-- Healthbars.lua hides the widgets of the boss element's groups, which may be missing or a
		-- stand-in: nil, one without content, and one without styles.
		Layout.hide_boss(nil)

		local bare = { visible = true }

		Layout.hide_boss(bare)
		t.eq(bare.visible, false)

		local stub = { visible = true, content = { healthbars_indicator_active = true }, style = {} }

		Layout.hide_boss(stub)
		t.eq(stub.visible, false)
		t.eq(stub.content.healthbars_indicator_active, false)
		t.eq(stub.content.boss_status_stacks_1, "")
		t.eq(template.hide_vanilla_boss_indicator, Layout.hide_boss)
	end },

	{ "the writers allocate nothing", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local widget = new_widget(env, template.create_widget_defintion(template, "pivot"))
		local st = Status.new_state(Parity.BREEDS.gunner, 0)
		local grid = Layout.overhead_grid(120, 6)

		for _, name in ipairs({ "bleed", "flamer_assault", "warp_fire", "rending_debuff", "increase_damage_taken",
			"increase_damage_received_while_staggered", "shock_effect", "minion_weapon_malfunction" }) do
			fake:add(name, 0, 3)
		end

		fake:update(0)
		env.settings.dot_numbers_only = true
		template.on_settings_changed()

		local revision = template.get_settings_revision()

		local boss = new_widget(env, template.create_vanilla_boss_indicator_definition(305, 0))
		local empty = Status.new_state(Parity.BREEDS.plague_ogryn, 0)

		local function frame(i)
			Status.refresh(revision, false)
			Status.poll(st, fake, "enemy", 3)
			Layout.apply_overhead(widget.content, widget.style, st, grid, i % 2 == 0, revision)
			Layout.apply_boss(boss, i % 5 == 0 and empty or st, i % 2 == 0, Status.counters.resolves)

			if i % 3 == 0 then
				Status.clear(st)
				Layout.clear_overhead(widget.content, st)
			end

			if i % 7 == 0 then
				Layout.hide_boss(boss)
			end
		end

		collectgarbage("collect")
		collectgarbage("stop")

		for i = 1, 10 do
			frame(i)
		end

		local before = collectgarbage("count")

		for i = 1, 1000 do
			frame(i)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.ok(st.n >= 7, "indicators: " .. st.n)
		t.eq(after - before, 0, "KB allocated")
	end },

	{ "the marker file's widget definitions are the oracle's", function(t)
		local definitions = {}

		for i, path in ipairs({ ORACLE_PATH, MARKER_PATH }) do
			local env = t.Env.new()

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

			local template = env:load(path)

			definitions[i] = {
				marker = template.create_widget_defintion(template, "pivot"),
				single = template.create_vanilla_boss_indicator_definition(305, 0),
				left = template.create_vanilla_boss_indicator_definition(228, -38.5),
				right = template.create_vanilla_boss_indicator_definition(228, 38.5),
			}
		end

		for _, name in ipairs({ "marker", "single", "left", "right" }) do
			local oracle, current = definitions[1][name], definitions[2][name]

			same_definition(t, oracle.content, current.content, name .. ".content")
			same_definition(t, oracle.style, current.style, name .. ".style")
			t.eq(#current.passes, #oracle.passes, name .. " passes")

			for p = 1, #oracle.passes do
				t.eq(current.passes[p].pass_type, oracle.passes[p].pass_type, name .. " pass " .. p)
				t.eq(current.passes[p].style_id, oracle.passes[p].style_id, name .. " pass " .. p)
				t.eq(current.passes[p].value_id, oracle.passes[p].value_id, name .. " pass " .. p)
			end

			t.eq(current.scenegraph_id, oracle.scenegraph_id, name .. " node")
		end
	end },

	{ "the on-demand boss bars' definition: the oracle's 228-wide one, on their node, marked", function(t)
		local definitions = {}

		for i, path in ipairs({ ORACLE_PATH, MARKER_PATH }) do
			local env = t.Env.new()

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
			definitions[i] = env:load(path).create_vanilla_boss_indicator_definition(228, 0,
				"extra_anchor_center", { healthbars_dynamic = true })
		end

		-- Healthbars.lua's arguments for Darktide 1.14's bars 3-6 (the oracle's file takes two).
		local oracle, current = definitions[1], definitions[2]
		local content = {}

		for k, v in pairs(current.content) do
			content[k] = v
		end

		t.eq(oracle.scenegraph_id, "health_bar")
		t.eq(current.scenegraph_id, "extra_anchor_center")
		t.eq(content.healthbars_dynamic, true, "the mark")
		content.healthbars_dynamic = nil
		same_definition(t, oracle.content, content, "content")
		same_definition(t, oracle.style, current.style, "style")
		t.eq(#current.passes, #oracle.passes, "passes")
	end },
}
