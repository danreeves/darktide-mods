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
		end
	end },
}
