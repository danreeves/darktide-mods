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

-- The row above a top boss bar's name, from the rectangles alone: the two rows of slot_of (slot ->
-- id, oracle_pack_boss_all's two-row packing: the row farther from the bar in slots 1 to `upper`, the
-- row nearest it from slot `first`), each at full size from x1, the definition's slot 1, stay unless
-- an occupied slot's icon ends less than 4 units left of name_left; then every id, upper row first
-- and each row from the left, moves into slots 1.. of `out` (slot -> id; cleared first). Returns
-- whether they moved. Independent of the layout's longer-row count.
local function oracle_place_name(slot_of, upper, first, x1, name_left, out)
	local above = false

	for slot = 1, 16 do
		out[slot] = nil

		if slot_of[slot] ~= nil and x1 + 29 * (slot <= upper and slot - 1 or slot - first) + 12.5 + 4 > name_left then
			above = true
		end
	end

	if not above then
		for slot = 1, 16 do
			out[slot] = slot_of[slot]
		end

		return false
	end

	local j = 0

	for slot = 1, 16 do
		if slot_of[slot] ~= nil then
			j = j + 1
			out[j] = slot_of[slot]
		end
	end

	return true
end

-- The name's left edge at which two rows of `upper` and `near` indicators still stay over a bar whose
-- slot 1 is at left_x: the longer row's last icon ends 4 units left of it. nil for no rows.
local function name_edge(upper, near, left_x)
	local k = math.max(upper, near)

	return k > 0 and left_x + (k - 1) * 29 + 12.5 + 4 or nil
end

-- A boss bar's layout from the rectangles alone, for the ids (or placements) of two rows: `upper`, the
-- row farther from the bar at the definition's slots 1.., and `near`, the row nearest it. With a number
-- `row` (the boss name's left edge) they move into one row above the name when an icon of the two rows
-- at full size from x1 (the definition's slot 1) ends less than 4 units left of it. The one row that
-- may shrink is the row above the name, else the row nearest the bar: the latter starts at slot 9
-- while it holds 8 or fewer, else ends at slot 16; the former starts at slot 1, or at 2 when it does
-- not fit the bar's `width` at full size, so slot 1 stays where the definition has it. Returns
-- { slot_of = slot -> id, first = the row's first slot, count = its ids, f = its scale, y = its y,
-- above = whether it is above the name }.
local function boss_model(upper, near, row, width, x1)
	local above = false

	if type(row) == "number" then
		for _, list in ipairs({ upper, near }) do
			for j = 1, #list do
				if x1 + 29 * (j - 1) + 12.5 + 4 > row then
					above = true
				end
			end
		end
	end

	local ids, first = near, #near > 8 and 17 - #near or 9

	if above then
		ids = {}

		for _, list in ipairs({ upper, near }) do
			for _, id in ipairs(list) do
				ids[#ids + 1] = id
			end
		end
	end

	local count = #ids
	local f = (count == 0 or 29 * count - 4 <= width) and 1 or width / (29 * count - 4)
	local slot_of = {}

	if above then
		first = f == 1 and 1 or 2
	else
		for j, id in ipairs(upper) do
			slot_of[j] = id
		end
	end

	for j, id in ipairs(ids) do
		slot_of[first + j - 1] = id
	end

	return { slot_of = slot_of, first = first, count = count, f = f, y = above and -77 or -32, above = above }
end

-- The layout of a widget no write has changed, nor one with nothing placed: the definition's.
local DEFINITION_LAYOUT = { slot_of = {}, first = 9, count = 0, f = 1, y = -32, above = false }

-- Where a boss_model layout puts a slot, occupied or empty, over a bar `width` wide whose definition
-- has the slots of `grid` (Layout.boss_grid's): x, y, the box size, and whether these are the
-- definition's own numbers, to compare bit for bit (else within 1e-9). The slots before the row at
-- the definition's grid; the row and the slots after it from x1 at full size, or, shrunk, with icons
-- s = 25 W / (29 c - 4) and gaps g = 4 W / (29 c - 4) from the bar's left end L = x1 - 12.5.
local function model_slot(m, slot, grid, width)
	if slot < m.first then
		return grid.x[slot], grid.y[slot], 25, true
	end

	local j = slot - m.first

	if m.f == 1 then
		return grid.x[1] + 29 * j, m.y, 25, true
	end

	local needed = 29 * m.count - 4
	local s, g = 25 * width / needed, 4 * width / needed

	return grid.x[1] - 12.5 + j * (s + g) + s / 2, m.y, s, false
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

-- What Layout.write_overhead put into a slot cache (Path R's, a renderer without widgets) against
-- what Layout.apply_overhead wrote into the widget: the cache's slots in ascending slot order, each
-- drawing something, with what the widget's passes for that slot draw (the icon, its colour and
-- place; the text, its font size, alignment, colour and place, in the 25 x 25 box; ty for the
-- status yellow), bit for bit, and every slot not in the cache drawing nothing in the widget (no
-- icon and an empty text). The cache's counts of icons, texts and their characters too. A cache of
-- false is one never written with an indicator: the widget draws no slot.
local function overhead_cache_differs(widget, cache, Layout)
	local content, style = widget.content, widget.style
	local icon_ids, text_ids = Layout.ICON_IDS, Layout.TEXT_IDS
	local by_slot, last = {}, 0
	local n = cache and cache.n or 0

	if cache and (cache.made < n or cache.made > 14) then
		return "slot records made: " .. cache.made .. " for " .. n
	end

	for j = 1, n do
		local s = cache.slots[j]

		if s.slot <= last then
			return "slot record " .. j .. " out of slot order"
		elseif not s.mat and not s.txt then
			return "slot record " .. j .. " draws nothing"
		end

		last = s.slot
		by_slot[s.slot] = s
	end

	local ni, nt, gl = 0, 0, 0

	for slot = 1, Layout.SLOTS do
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local icon, text = content[icon_id], content[text_id]
		local s = by_slot[slot]
		local where = "slot " .. slot .. " "

		if not s then
			if icon ~= nil or text ~= "" then
				return where .. "is not in the cache, the widget has " .. tostring(icon) .. " " .. tostring(text)
			end
		elseif (s.mat or nil) ~= icon then
			return where .. "icon " .. tostring(s.mat) .. " vs " .. tostring(icon)
		elseif (s.txt or "") ~= text then
			return where .. "text " .. tostring(s.txt) .. " vs " .. tostring(text)
		else
			local icon_style, text_style = style[icon_id], style[text_id]

			if s.mat then
				local c = icon_style.color

				ni = ni + 1

				if not (s.ia == c[1] and s.ir == c[2] and s.ig == c[3] and s.ib == c[4]) then
					return where .. "icon colour"
				elseif not (same_number(s.x, icon_style.offset[1]) and same_number(s.y, icon_style.offset[2])) then
					return where .. "icon offset"
				end
			end

			if s.txt then
				local c = text_style.text_color
				local h = s.cen and "center" or "right"
				local v = s.cen and "center" or "bottom"

				nt = nt + 1
				gl = gl + #s.txt

				if s.fs ~= text_style.font_size then
					return where .. "font size " .. s.fs .. " vs " .. tostring(text_style.font_size)
				elseif text_style.text_horizontal_alignment ~= h or text_style.text_vertical_alignment ~= v then
					return where .. "alignment"
				elseif text_style.size[1] ~= 25 or text_style.size[2] ~= 25 then
					return where .. "text box"
				elseif not (s.ta == c[1] and s.tr == c[2] and s.tg == c[3] and s.tb == c[4]) then
					return where .. "text colour"
				elseif s.ty ~= (c[1] == 255 and c[2] == 255 and c[3] == 255 and c[4] == 0) then
					return where .. "yellow flag"
				elseif not (same_number(s.x, text_style.offset[1]) and same_number(s.y, text_style.offset[2])) then
					return where .. "text offset"
				end
			end
		end
	end

	if cache and (ni ~= cache.ni or nt ~= cache.nt or gl ~= cache.gl) then
		return string.format("counts %d %d %d vs the widget's %d %d %d", cache.ni, cache.nt, cache.gl, ni, nt, gl)
	end

	return nil
end

-- The same for a boss bar: what a write of the state would draw per slot, from the packing and
-- Status.present, computed afresh on every call. The rows are pack_boss's (the first `upper`
-- placements farther from the bar, the rest nearest it), and boss_model, not the writer's slot
-- numbers, says where each goes for the row key `row` and how large it is: a number, the boss name's
-- left edge, may move them above the name, and a row that does not fit the bar shrinks, its fonts
-- with it. The test's widgets are 305 wide and centred (the literal: a writer that ignores the
-- widget's own width fails). Returns the number of placed slots and the layout (nil: none placed).
local function headless_boss(cache, st, Status, Layout, row, entries, slots, grid)
	for slot = 1, Layout.SLOTS do
		cache[slot] = false
	end

	if st.n == 0 then
		return 0, nil
	end

	local placed, upper = Layout.pack_boss(st.list, st.n, Status.IS_DOT, row == true, entries, slots)
	local upper_row, near_row = {}, {}

	for k = 1, placed do
		local list = k <= upper and upper_row or near_row

		list[#list + 1] = k
	end

	local m = boss_model(upper_row, near_row, row, 305, grid.x[1])
	local count = 0

	for slot = 1, 16 do
		local k = m.slot_of[slot]

		if k then
			local P = Status.present(st, entries[k])
			local x, y, size, exact = model_slot(m, slot, grid, 305)

			count = count + 1
			cache[slot] = {
				icon = P.icon,
				color = copy4(P.color),
				text = P.text,
				font_size = slot >= m.first and m.f ~= 1 and P.font_size * (305 / (29 * m.count - 4)) or P.font_size,
				h = P.centered and "center" or "right",
				v = P.centered and "center" or "bottom",
				text_color = copy4(P.text_color),
				x = x,
				y = y,
				size = size,
				exact = exact,
			}
		end
	end

	return count, m
end

-- Within 1e-9, or, with `exact`, bit for bit.
local function near_number(a, b, exact)
	if exact then
		return same_number(a, b)
	end

	return math.abs(a - b) < 1e-9
end

-- The widget's slots against the headless cache; with `offsets`, the positions too; with
-- `empty_alpha`, an empty slot's colours must have alpha 0 (a boss bar's). A cached slot's box size
-- is c.size (a boss bar's, which also checks the icon's box) or 25; its numbers are compared bit for
-- bit unless c.exact is false (a shrunk boss row: within 1e-9, and its font within 1e-12).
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
			local exact, size = c.exact ~= false, c.size or 25
			local font_ok = exact and text_style.font_size == c.font_size or
				not exact and math.abs(text_style.font_size - c.font_size) < 1e-12

			if content[icon_id] ~= c.icon then
				return where .. "icon " .. tostring(c.icon) .. " vs " .. tostring(content[icon_id])
			elseif content[text_id] ~= c.text then
				return where .. "text " .. c.text .. " vs " .. tostring(content[text_id])
			elseif not font_ok then
				return where .. "font size " .. c.font_size .. " vs " .. tostring(text_style.font_size)
			elseif text_style.text_horizontal_alignment ~= c.h or text_style.text_vertical_alignment ~= c.v then
				return where .. "alignment " .. c.h .. "/" .. c.v
			elseif not (near_number(text_style.size[1], size, exact) and near_number(text_style.size[2], size, exact)) then
				return where .. "text box " .. text_style.size[1] .. " vs " .. size
			elseif c.size and not (near_number(icon_style.size[1], size, exact) and
				near_number(icon_style.size[2], size, exact)) then
				return where .. "icon box " .. icon_style.size[1] .. " vs " .. size
			end

			for i = 1, 4 do
				if icon_style.color[i] ~= c.color[i] then
					return where .. "icon colour"
				elseif text_style.text_color[i] ~= c.text_color[i] then
					return where .. "text colour"
				end
			end

			if offsets and not (near_number(icon_style.offset[1], c.x, exact) and
				near_number(icon_style.offset[2], c.y, exact) and near_number(text_style.offset[1], c.x, exact) and
				near_number(text_style.offset[2], c.y, exact)) then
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

-- Every active indicator around a boss bar, as rows: the DoTs and the debuffs in their order; two rows
-- (DoTs over the debuffs, or the DoTs alone by the bar) or, single_row, one row by the bar, DoTs first.
-- The row by the bar from slot 9 while it holds 8 or fewer, else ending at slot 16. Fills slot_of;
-- returns the upper row's count and the near row's first slot.
local function oracle_pack_boss_all(active, single_row, slot_of)
	local dots, debuffs = {}, {}

	for id = 1, DOTS do
		if active[id] then
			dots[#dots + 1] = id
		end
	end

	for id = DOTS + 1, ENTRIES do
		if active[id] then
			debuffs[#debuffs + 1] = id
		end
	end

	local upper, near = {}, {}

	if single_row then
		for _, id in ipairs(dots) do
			near[#near + 1] = id
		end

		for _, id in ipairs(debuffs) do
			near[#near + 1] = id
		end
	elseif #debuffs > 0 then
		upper, near = dots, debuffs
	else
		near = dots
	end

	local first = #near > 8 and 17 - #near or 9

	for i, id in ipairs(upper) do
		slot_of[i] = id
	end

	for i, id in ipairs(near) do
		slot_of[first + i - 1] = id
	end

	return #upper, first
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

		-- A top boss bar's name (the game's definitions put it 48 above the bar's centre), the row above
		-- it one row stride higher, and the gap kept from it.
		t.eq(Layout.BOSS_NAME_Y, -48)
		t.eq(Layout.BOSS_ABOVE_Y, -77)
		t.eq(Layout.NAME_MARGIN, 4)

		-- A top bar's two rows (increment 8i): the row farther from the bar and the row nearest it, and
		-- both lifted over a captain's Toughness bar by the row key ROW_LIFT.
		t.eq(Layout.BOSS_BASE_Y, -61)
		t.eq(Layout.BOSS_NEAR_Y, -32)
		t.eq(Layout.BOSS_LIFT, -15.5)
		t.eq(Layout.ROW_LIFT, "lift")

		-- A boss row's scale: exactly 1 while the row fits its bar at full size, else the factor that
		-- makes it the bar's width.
		t.ok(Layout.boss_row_scale(8, 228) == 1, "8 over 228")
		t.ok(Layout.boss_row_scale(10, 305) == 1, "10 over 305")
		t.ok(Layout.boss_row_scale(15, 640) == 1, "15 over 640")
		t.eq(Layout.boss_row_scale(11, 305), 305 / 315, "11 over 305")
		t.eq(Layout.boss_row_scale(9, 228), 228 / 257, "9 over 228")

		-- The registry against the slots, through the marker file's engine and layout. A shrunk row
		-- above the name takes slots 2 to COUNT + 1, so that slot 1 keeps the definition's x, where every
		-- boss write reads the bar's left end. The DoTs, which the row farther from a boss bar holds from
		-- slot 1, end before the row nearest it starts: at slot 9 (COLS DoTs at most), or at 17 minus the
		-- debuffs, past the DoTs while COUNT is below SLOTS. And they fit the narrowest bar a two-row
		-- widget has (228) at full size, so the writer never scales that row.
		local _, _, Status, MarkerLayout = load_marker(t)
		local dots = 0

		for i = 1, Status.COUNT do
			dots = dots + (Status.IS_DOT[i] and 1 or 0)
		end

		t.ok(Status.COUNT + 1 <= MarkerLayout.SLOTS, "a shrunk row above the name from slot 2: " .. Status.COUNT)
		t.ok(dots <= MarkerLayout.COLS, "the DoTs fit the row farther from the bar: " .. dots)
		t.ok(MarkerLayout.boss_row_scale(dots, 228) == 1, "the DoTs at full size over 228: " .. dots)

		t.eq(#Layout.ICON_IDS, 16)
		t.eq(Layout.init({ slots = 4, boss_z = 7 }), Layout)
		t.eq(#Layout.ICON_IDS, 4)
		t.eq(Layout.BOSS_Z, 7)

		-- In instances of their own: init sets the whole module's state again.
		local other = load_layout(t)

		other.init({ boss_name_y = -40 })
		t.eq(other.BOSS_NAME_Y, -40)
		t.eq(other.BOSS_ABOVE_Y, -69)
		other = load_layout(t)
		other.init({ gap_x = 6 })
		t.eq(other.NAME_MARGIN, 6, "the gap between the slots, by default")
		other = load_layout(t)
		other.init({ gap_y = 2, name_margin = 1 })
		t.eq(other.NAME_MARGIN, 1)
		t.eq(other.BOSS_ABOVE_Y, -75)
		other = load_layout(t)
		other.init({ boss_lift = -10, boss_base_y = -60 })
		t.eq(other.BOSS_LIFT, -10)
		t.eq(other.BOSS_BASE_Y, -60)
		t.eq(other.BOSS_NEAR_Y, -31)
		t.eq(other.ROW_LIFT, "lift")

		-- The marker file's: the lift puts the row nearest a top bar 2 above a captain's Toughness bar.
		-- That bar's node is top-aligned 13 + (8 + 6) = 27 above the top of the health bar's node, which
		-- is 4 above the bar's centre; it is 6 high, centred 3 below its top, with a background 4 taller
		-- (hud_element_boss_health_definitions.lua:20-24, 107-113, 222-300;
		-- hud_element_boss_toughness_settings.lua:11-14): the background's top at -4 - 27 + 3 - 5 = -33.
		-- The row nearest the bar ends half a box below its centre.
		t.eq(MarkerLayout.BOSS_LIFT, -15.5)
		t.eq(MarkerLayout.BOSS_NEAR_Y + MarkerLayout.BOSS_LIFT + MarkerLayout.ICON_SIZE * 0.5, -33 - 2)
		t.eq(MarkerLayout.ROW_LIFT, "lift")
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

	{ "the packers place every set of active indicators as the oracle did, and around a boss bar all of them", function(t)
		local Layout = load_layout(t)
		local is_dot, list, active = {}, {}, {}
		local out_entry, out_slot = {}, {}
		local expected, got, legacy = {}, {}, {}
		-- The masks where ddf28d8 left indicators out around a boss bar, per row mode.
		local dropped = { [false] = 0, [true] = 0 }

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
				local label = single_row and "boss, one row" or "boss"

				for slot = 1, 16 do
					expected[slot], legacy[slot] = nil, nil
				end

				local upper, first = oracle_pack_boss_all(active, single_row, expected)
				local placed, got_upper, got_first = Layout.pack_boss(list, n, is_dot, single_row, out_entry, out_slot)

				if placed ~= n or got_upper ~= upper or got_first ~= first then
					t.fail(string.format("%s, mask %d: %s placed, %s above, the row by the bar from %s; expected %d, %d, %d",
						label, mask, tostring(placed), tostring(got_upper), tostring(got_first), n, upper, first))
				end

				check(placed, mask, label)

				-- ddf28d8's packing, the reference for every count it placed in full: the same slots.
				oracle_pack_boss(active, single_row, legacy)

				local legacy_placed = 0

				for slot = 1, 16 do
					legacy_placed = legacy_placed + (legacy[slot] ~= nil and 1 or 0)
				end

				if legacy_placed < n then
					dropped[single_row] = dropped[single_row] + 1
				else
					for slot = 1, 16 do
						if legacy[slot] ~= expected[slot] then
							t.fail(string.format("%s, mask %d: slot %d, ddf28d8 %s, all %s", label, mask, slot,
								tostring(legacy[slot]), tostring(expected[slot])))
						end
					end
				end
			end
		end

		-- ddf28d8 left out the ninth debuff in two rows (2^6 masks) and every indicator past 8 in one
		-- (the sum of C(15, n) for n = 9 to 15).
		t.eq(dropped[false], 64, "two-row masks beyond ddf28d8's slots")
		t.eq(dropped[true], 9949, "one-row masks beyond ddf28d8's slots")
	end },

	{ "a boss row shrinks just enough: exactly the bar's width, from its left end", function(t)
		local Layout = load_layout(t)

		for _, width in ipairs({ 640, 305, 228, 54, 25 }) do
			local last = 1

			for count = 1, 16 do
				local needed = 29 * count - 4
				local f = Layout.boss_row_scale(count, width)
				local label = string.format("%d over %d", count, width)

				if needed <= width then
					t.ok(same_number(f, 1), label .. ": full size, the literal 1: " .. f)
				else
					t.ok(f < 1, label .. ": shrunk")
					t.ok(math.abs(needed * f - width) < 1e-9, label .. ": exactly the bar's width")
					t.ok(f < last, label .. ": smaller than one fewer")
				end

				last = f
			end
		end

		-- The geometry the design names: above a double bar's name (305) and on bars 3-6 (228).
		for _, case in ipairs({ { 11, 305, 0.9683 }, { 12, 305, 0.8866 }, { 13, 305, 0.8177 }, { 14, 305, 0.7587 },
			{ 15, 305, 0.7077 }, { 9, 228, 0.8872 }, { 10, 228, 0.7972 }, { 11, 228, 0.7238 }, { 12, 228, 0.6628 },
			{ 13, 228, 0.6113 }, { 14, 228, 0.5672 }, { 15, 228, 0.5290 } }) do
			t.ok(math.abs(Layout.boss_row_scale(case[1], case[2]) - case[3]) < 1e-4,
				string.format("%d over %d: %s", case[1], case[2], Layout.boss_row_scale(case[1], case[2])))
		end
	end },

	{ "every boss row shape on every bar: nothing left out, sizes per the rectangles, and back bit for bit", function(t)
		local Layout = load_layout(t)
		local FONTS = { 14, 24, 10, 11, 9 }
		local is_dot = {}
		local record = { color = { 255, 1, 2, 3 }, text_color = { 255, 4, 5, 6 } }

		for id = 1, ENTRIES do
			is_dot[id] = id <= DOTS
		end

		-- A stand-in status engine: what each id shows follows from the id alone.
		local stub = {
			IS_DOT = is_dot,
			present = function(_, id)
				record.text, record.icon = tostring(7 * id), "icon_" .. id
				record.font_size, record.centered = FONTS[(id - 1) % #FONTS + 1], id % 3 == 0

				return record
			end,
			mark_shown = function(st)
				st.dirty = false
			end,
		}

		Layout.init({ status = stub })

		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS

		-- A widget as the definition builds it, over a bar `width` wide centred at `centre`.
		local function widget_for(width, centre)
			local grid = Layout.boss_grid(width, centre)
			local content, style = { healthbars_row_width = width }, {}

			for slot = 1, 16 do
				local x, y = grid.x[slot], grid.y[slot]

				style[icon_ids[slot]] = { offset = { x, y, 100 }, size = { 25, 25 }, color = { 0, 255, 255, 255 } }
				style[text_ids[slot]] = { offset = { x, y, 101 }, size = { 25, 25 }, text_color = { 0, 255, 255, 255 },
					font_size = 14, text_horizontal_alignment = "right", text_vertical_alignment = "bottom" }
				content[icon_ids[slot]] = "content/ui/materials/base/ui_default_base"
				content[text_ids[slot]] = ""
			end

			return { visible = true, content = content, style = style }, grid
		end

		-- d DoTs (ids 1..d) and b debuffs (ids 7..6 + b), always due a write.
		local function state(d, b, st)
			st = st or {}
			st.n, st.list, st.dirty, st.boss_stamp, st.applied_revision = 0, st.list or {}, true, 0, -1

			for id = 1, d do
				st.n = st.n + 1
				st.list[st.n] = id
			end

			for id = DOTS + 1, DOTS + b do
				st.n = st.n + 1
				st.list[st.n] = id
			end

			return st
		end

		-- Every slot's offset and both boxes, bit for bit against another widget's.
		local function same_geometry(a, b)
			for slot = 1, 16 do
				for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
					local sa, sb = a.style[id], b.style[id]

					if not (same_number(sa.offset[1], sb.offset[1]) and same_number(sa.offset[2], sb.offset[2]) and
						same_number(sa.size[1], sb.size[1]) and same_number(sa.size[2], sb.size[2])) then
						return id
					end
				end
			end
		end

		local writes, shrunk = 0, 0
		local shrinks_before = Layout.counters.boss_shrinks
		local st = {}

		for _, bar in ipairs({ { 640, 0 }, { 305, -167.5 }, { 305, 167.5 }, { 228, 0 }, { 54, 0 } }) do
			local width = bar[1]

			for _, row in ipairs({ false, true, 1e9, -1e9 }) do
				for d = 0, DOTS do
					for b = 0, ENTRIES - DOTS do
						local label = string.format("bar %d at %s, row %s, %d DoTs and %d debuffs", width, bar[2],
							tostring(row), d, b)
						local widget, grid = widget_for(width, bar[2])
						local x1, left = grid.x[1], grid.x[1] - 12.5
						local upper, near = {}, {}

						for id = 1, d do
							local list = (row == true or b == 0) and near or upper

							list[#list + 1] = id
						end

						for id = DOTS + 1, DOTS + b do
							near[#near + 1] = id
						end

						local m = boss_model(upper, near, row, width, x1)
						local placed = Layout.apply_boss(widget, state(d, b, st), row, 1)

						writes = writes + 1
						shrunk = shrunk + (m.f ~= 1 and 1 or 0)
						t.eq(placed, d + b, label .. ": every indicator placed")

						local seen, content, style = {}, widget.content, widget.style

						for slot = 1, 16 do
							local id = m.slot_of[slot]
							local icon_style, text_style = style[icon_ids[slot]], style[text_ids[slot]]
							local x, y, size, exact = model_slot(m, slot, grid, width)
							local where = label .. ", slot " .. slot

							for _, s in ipairs({ icon_style, text_style }) do
								if exact then
									t.ok(same_number(s.offset[1], x) and same_number(s.offset[2], y) and s.size[1] == 25 and
										s.size[2] == 25, string.format("%s: at %s, %s size %s; expected %s, %s, 25", where,
											s.offset[1], s.offset[2], s.size[1], x, y))
								else
									t.ok(math.abs(s.offset[1] - x) < 1e-9 and s.offset[2] == y and
										math.abs(s.size[1] - size) < 1e-12 and math.abs(s.size[2] - size) < 1e-12,
										string.format("%s: at %s, %s size %s; expected %s, %s, %s", where, s.offset[1],
											s.offset[2], s.size[1], x, y, size))
								end
							end

							if id then
								local font = FONTS[(id - 1) % #FONTS + 1]
								local scaled = slot >= m.first and m.f ~= 1

								t.eq(content[icon_ids[slot]], "icon_" .. id, where)
								t.eq(content[text_ids[slot]], tostring(7 * id), where)
								t.ok(scaled and math.abs(text_style.font_size - font * m.f) < 1e-12 or
									not scaled and text_style.font_size == font, string.format("%s: font %s, expected %s x %s",
										where, text_style.font_size, font, scaled and m.f or 1))
								t.eq(text_style.text_horizontal_alignment, id % 3 == 0 and "center" or "right", where)
								t.eq(icon_style.color[1], 255, where)
								t.ok(not seen[id], where .. ": id " .. id .. " twice")
								seen[id] = true
							else
								t.eq(content[icon_ids[slot]], nil, where .. ": empty")
								t.eq(content[text_ids[slot]], "", where .. ": empty")
								t.eq(icon_style.color[1], 0, where .. ": empty")
							end
						end

						for id = 1, d do
							t.ok(seen[id], label .. ": DoT " .. id .. " left out")
						end

						for id = DOTS + 1, DOTS + b do
							t.ok(seen[id], label .. ": debuff " .. id .. " left out")
						end

						t.ok(same_number(style[icon_ids[1]].offset[1], x1), label .. ": slot 1 at the definition's x")

						-- A shrunk row spans the bar exactly: its first box from the left end, its last to the
						-- right end; every box of the row (occupied or not) within the bar.
						if m.f ~= 1 then
							local s = style[icon_ids[m.first]]
							local e = style[icon_ids[m.first + m.count - 1]]

							t.ok(math.abs(s.offset[1] - s.size[1] / 2 - left) < 1e-9, label .. ": the row from the left end")
							t.ok(math.abs(e.offset[1] + e.size[1] / 2 - (left + width)) < 1e-9,
								label .. ": the row to the right end")
						end

						if m.count > 0 then
							for slot = m.first, m.first + m.count - 1 do
								local s = style[icon_ids[slot]]

								t.ok(s.offset[1] - s.size[1] / 2 > left - 1e-9 and s.offset[1] + s.size[1] / 2 < left + width + 1e-9,
									label .. ": slot " .. slot .. " within the bar")
							end
						end

						-- The restore: a write of one DoT and one debuff puts every slot where a fresh widget's
						-- first write of them does.
						local fresh = widget_for(width, bar[2])

						Layout.apply_boss(widget, state(1, 1, st), row, 1)
						Layout.apply_boss(fresh, state(1, 1, {}), row, 1)

						local differs = same_geometry(widget, fresh)

						t.ok(not differs, label .. ": back to a fresh write's " .. tostring(differs))
					end
				end
			end
		end

		t.eq(writes, 1400, "writes")
		t.ok(shrunk > 300, "shrunk rows: " .. shrunk)
		t.eq(Layout.counters.boss_shrinks - shrinks_before, shrunk, "the writer's count of shrunk rows")
	end },

	{ "the boss name rule at its edges: the longer row's last icon ends 4 units left of the name, or above", function(t)
		local Layout = load_layout(t)
		local out_slot = {}

		-- The first slot of a row of `lower` nearest the bar: 9 while it holds 8 or fewer, else it ends at 16.
		local function near_first(lower)
			return lower > 8 and 17 - lower or 9
		end

		-- `upper` placements in slots 1.. and `lower` in the row nearest the bar, in pack_boss's order
		-- (upper row first).
		local function rows(upper, lower)
			local placed, first = 0, near_first(lower)

			for j = 1, upper do
				placed = placed + 1
				out_slot[placed] = j
			end

			for j = 1, lower do
				placed = placed + 1
				out_slot[placed] = first + j - 1
			end

			return placed
		end

		-- The longer row of k: the upper, the lower, or both; up to 8 above (more DoTs than that would
		-- reach the row nearest the bar) and 15 in all (the registry, test "ids, sizes and layers"). Then
		-- each count of DoTs over nine debuffs, the row nearest the bar from slot 8.
		local shapes = {}

		for k = 1, 9 do
			for _, shape in ipairs({ { k, 0 }, { 0, k }, { k, k - 1 }, { k - 1, k }, { k, k } }) do
				if shape[1] <= 8 and shape[1] + shape[2] <= 15 then
					shapes[#shapes + 1] = shape
				end
			end
		end

		for d = 1, 6 do
			shapes[#shapes + 1] = { d, 9 }
		end

		-- The single and left bars' slot 1 (640 and 305 wide, the left one centred at -167.5), and the
		-- right bar's.
		for _, left_x in ipairs({ -307.5, 27.5 }) do
			for _, shape in ipairs(shapes) do
				local k = math.max(shape[1], shape[2])
				local label = string.format("left_x %s, rows %d/%d", left_x, shape[1], shape[2])
				local edge = left_x + 29 * (k - 1) + 16.5
				local placed = rows(shape[1], shape[2])

				t.eq(Layout.boss_name_mode(out_slot, placed, shape[1], left_x, edge), false, label .. ": at the edge")

				for p = 1, placed do
					t.eq(out_slot[p], p <= shape[1] and p or near_first(shape[2]) + p - shape[1] - 1,
						label .. ": the two rows' slots")
				end

				t.eq(Layout.boss_name_mode(out_slot, placed, shape[1], left_x, edge - 0.5), true,
					label .. ": half a unit over")

				for p = 1, placed do
					t.eq(out_slot[p], p, label .. ": slot " .. p .. " above the name")
				end
			end
		end

		t.eq(#shapes, 46, "the shapes")

		-- Nothing placed: the two rows, empty, wherever the name is.
		t.eq(Layout.boss_name_mode(out_slot, 0, 0, -307.5, -1e9), false)

		-- Six DoTs and nine debuffs, more than any boss shows: above the name, slots 1-15, none left out.
		local placed = rows(6, 9)

		t.eq(placed, 15)
		t.eq(Layout.boss_name_mode(out_slot, placed, 6, -307.5, -1e9), true)

		for p = 1, 15 do
			t.eq(out_slot[p], p, "slot " .. p)
		end
	end },

	{ "the boss name rule places every set of active indicators as the rectangles say", function(t)
		local Layout = load_layout(t)
		local is_dot, list, active = {}, {}, {}
		local out_entry, out_slot = {}, {}
		local slot_of, expected, got = {}, {}, {}
		-- A bar 305 wide centred on its node: slot 1 at -140.
		local left_x = oracle_boss(305, 0)[1]
		local moved, kept = 0, 0

		for id = 1, ENTRIES do
			is_dot[id] = id <= DOTS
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
				slot_of[slot] = nil
			end

			local upper, first = oracle_pack_boss_all(active, false, slot_of)
			local edge = name_edge(upper, n - upper, left_x)

			for _, name_left in ipairs({ edge or 0, (edge or 0) - 0.5, -1e9, 1e9 }) do
				local above = oracle_place_name(slot_of, upper, first, left_x, name_left, expected)
				local placed, placed_upper = Layout.pack_boss(list, n, is_dot, false, out_entry, out_slot)
				local moved_up = Layout.boss_name_mode(out_slot, placed, placed_upper, left_x, name_left)

				if moved_up ~= above then
					t.fail(string.format("mask %d, name at %s: above %s, the rectangles %s", mask, name_left,
						tostring(moved_up), tostring(above)))
				end

				for slot = 1, 16 do
					got[slot] = nil
				end

				for p = 1, placed do
					if got[out_slot[p]] ~= nil then
						t.fail(string.format("mask %d: slot %d twice", mask, out_slot[p]))
					end

					got[out_slot[p]] = out_entry[p]
				end

				for slot = 1, 16 do
					if got[slot] ~= expected[slot] then
						t.fail(string.format("mask %d, name at %s: slot %d holds %s, the oracle %s", mask, name_left, slot,
							tostring(got[slot]), tostring(expected[slot])))
					end
				end

				if above then
					moved = moved + 1
				else
					kept = kept + 1
				end
			end
		end

		t.ok(moved > 50000 and kept > 50000, "moved " .. moved .. ", kept " .. kept)
	end },

	{ "the packers allocate nothing", function(t)
		local Layout = load_layout(t)
		local is_dot = { true, true, true, true, true, true }
		local list = { 1, 3, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
		local out_entry, out_slot = {}, {}

		-- The boss name rule after the two-row packing it rewrites (nine debuffs: the row nearest the bar
		-- from slot 8): both outcomes; and a boss row's scale, shrunk and at full size.
		local function name_rule()
			local placed, upper = Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)

			Layout.boss_name_mode(out_slot, placed, upper, -140, 1e9)
			placed, upper = Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)
			Layout.boss_name_mode(out_slot, placed, upper, -140, -1e9)
			Layout.boss_row_scale(12, 54)
			Layout.boss_row_scale(3, 305)
		end

		-- A full collection shrinks the Lua stack, which the first calls after it grow again once
		-- (see test_alloc.lua), so the warm-up calls come after it.
		collectgarbage("collect")
		collectgarbage("stop")

		for _ = 1, 10 do
			Layout.pack_overhead(list, #list, is_dot, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, true, out_entry, out_slot)
			Layout.overhead_grid(120, 6)
			name_rule()
		end

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			Layout.pack_overhead(list, #list, is_dot, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, false, out_entry, out_slot)
			Layout.pack_boss(list, #list, is_dot, true, out_entry, out_slot)
			Layout.overhead_grid(120, 6)
			name_rule()
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "KB allocated")
	end },

	{ "Layout.write_overhead gives a renderer without widgets what the slot writer writes, through the engine's API alone", function(t)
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
		local IS_DOT = Status.IS_DOT
		local placed_slots, written, mixed, hidden = 0, 0, 0, 0

		for _, breed in ipairs({ Parity.BREEDS.gunner, Parity.BREEDS.executor, Parity.BREEDS.poxwalker }) do
			for seed = 1, 4 do
				local rnd = lcg(seed * 131 + #breed.name)
				local fake = Fake.new({ templates = fixture.templates })
				local widget = new_widget(env, template.create_widget_defintion(template, "pivot"))
				local with_widget, headless = Status.new_state(breed, 0), Status.new_state(breed, 0)
				-- Made at the first write with an indicator, as Path R makes it.
				local cache = false
				local revision, label_row = template.get_settings_revision(), false
				local now = 0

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
						Layout.clear_overhead_cache(cache, headless)
						t.eq(cache and cache.n or 0, 0, "the hide empties the cache")

						for _, field in ipairs({ "n", "shown_n", "dirty" }) do
							t.eq(headless[field], with_widget[field], "the hide: " .. field)
						end
					end

					if with_widget.dirty or with_widget.applied_revision ~= revision or
						with_widget.applied_label_row ~= label_row then
						placed_slots = placed_slots + Layout.apply_overhead(widget.content, widget.style, with_widget, grid,
							label_row, revision)
					end

					-- Path R writes under the slot writer's condition.
					if headless.dirty or headless.applied_revision ~= revision or headless.applied_label_row ~= label_row then
						if not cache and headless.n > 0 then
							cache = Layout.new_overhead_cache()
						end

						local count = Layout.write_overhead(cache, headless, grid, label_row, revision)

						t.eq(count, cache and cache.n or 0, "the count written")
						written = written + 1

						-- A DoT and a debuff: the DoT goes into the second row, after the debuffs it is placed before.
						local dots, debuffs = 0, 0

						for k = 1, headless.n do
							if IS_DOT[headless.list[k]] then
								dots = dots + 1
							else
								debuffs = debuffs + 1
							end
						end

						if dots > 0 and debuffs > 0 then
							mixed = mixed + 1
						end

						if count < headless.n then
							hidden = hidden + 1
						end
					end

					local problem = overhead_cache_differs(widget, cache, Layout)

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
		t.ok(written > 1000 and mixed > 200 and hidden > 10, string.format(
			"cache writes %d, with DoTs and debuffs %d, with an active entry that draws nothing %d", written, mixed, hidden))
	end },

	{ "Layout.write_overhead allocates nothing once its cache has its slot records", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates })
		local grid = Layout.overhead_grid(120, 6)
		local state = Status.new_state(Parity.BREEDS.gunner, 0)
		local cache = Layout.new_overhead_cache()

		-- Every fixture buff at once: DoTs and debuffs, a ninth debuff without a slot.
		for _, name in ipairs(fixture.names) do
			fake:add(name, 0, 3)
		end

		fake:update(0)
		Status.refresh(template.get_settings_revision(), false)
		Status.step(state, fake, "enemy", 3)
		t.ok(state.n > 9, "active entries: " .. state.n)

		local first = Layout.write_overhead(cache, state, grid, false, 1)

		t.ok(first >= 9 and cache.made == first and cache.made <= 14, "slot records: " .. cache.made)
		t.ok(cache.slots[first].slot > 8, "a DoT in the second row comes last")

		collectgarbage("stop")

		local before = collectgarbage("count")

		for i = 1, 1000 do
			Layout.write_overhead(cache, state, grid, i % 2 == 0, i)
		end

		Status.clear(state)
		Layout.write_overhead(cache, state, grid, false, 0)
		Layout.clear_overhead_cache(cache, state)

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "KB allocated")
		t.eq(cache.n, 0)
		t.eq(cache.made, first, "the slot records are kept")

		-- ty marks the status yellow alone: Chordclaw Bleed with DoT numbers only, its number in its own
		-- colour (it has no icon mode), white and then the yellow.
		env.settings.dot_numbers_only = true
		template.on_settings_changed()
		Status.refresh(template.get_settings_revision(), false)
		fake:clear()
		fake:add("bleed_long", 1, 2)
		fake:update(1)
		Status.step(state, fake, "enemy", 3)

		for _, case in ipairs({ { { 255, 255, 255, 255 }, false }, { { 255, 255, 255, 0 }, true } }) do
			env.mod.colors.chordclaw_bleed = case[1]
			Status.mark_shown(state)
			t.eq(Layout.write_overhead(cache, state, grid, false, 2), 1)

			local s = cache.slots[1]

			t.eq(s.mat, false, "numbers only")
			t.eq(s.txt, "2")
			t.eq(s.ty, case[2], "yellow")
			t.eq(s.cen, true, "centred")
		end
	end },

	{ "a renderer without widgets gets what the boss bar writer writes, through the engine's API alone", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local names = fixture.names
		local entries, slots = {}, {}
		local counters = Layout.counters
		local placed_slots, writes, skipped, moved_up, crowded = 0, 0, 0, 0, 0
		local ROW_MODES = { "two", "one", "fits", "moving", "edge", "over" }
		local xs, ys = oracle_boss(305, 0)
		local grid = { x = xs, y = ys }
		local edge_entries, edge_slots = {}, {}

		-- The name's left edge at which the state's two rows still fit (0 with none).
		local function edge_of(st)
			if st.n == 0 then
				return 0
			end

			local placed, upper = Layout.pack_boss(st.list, st.n, Status.IS_DOT, false, edge_entries, edge_slots)

			return name_edge(upper, placed - upper, xs[1]) or 0
		end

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
			-- Each widget's row key: false (two rows), true (one row near the bar), or the boss name's left
			-- edge: one the rows always clear, one that moves now and then, the edge of the shown state's
			-- longer row, or half a unit less.
			local row_mode, moving = { "two", "two" }, { 0, 0 }
			local caches = { {}, {} }
			local revision, full_debug = template.get_settings_revision(), false
			-- The test's own model of when a write is due, without the layout's stamps: per widget the
			-- state it last wrote, that state's write count then, the key and the row, whether it was
			-- hidden since, and the layout of its last write (boss_model's: above the name or not, the
			-- row's first slot and scale; a hide keeps the positions and sizes, and a widget never written
			-- has the definition's); per state its write count.
			local model = { { layout = DEFINITION_LAYOUT }, { layout = DEFINITION_LAYOUT } }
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

					-- Now and then every effect at once: more indicators than a row above the name holds.
					if rnd(60) == 0 then
						for _, name in ipairs(names) do
							fake:add(name, now, 1)
						end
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
						row_mode[i] = ROW_MODES[1 + rnd(#ROW_MODES)]
					end

					if rnd(3) == 0 then
						moving[i] = -150 + rnd(250)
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
						local mode = row_mode[i]
						local row = mode == "one" or (mode ~= "two" and (mode == "fits" and 100 or mode == "moving" and moving[i] or
							edge_of(st) - (mode == "over" and 0.5 or 0)))
						local due = st.dirty or m.hidden ~= false or m.state ~= st or m.state_writes ~= state_writes[st] or
							m.key ~= key or m.row ~= row
						local before = counters.boss_writes
						local placed = Layout.apply_boss(widget, st, row, key)
						local headless, layout = headless_boss(cache, st, Status, Layout, row, entries, slots, grid)

						layout = layout or DEFINITION_LAYOUT

						if placed == false then
							skipped = skipped + 1
							t.eq(counters.boss_writes, before, "a write counted without one")

							for _, field in ipairs({ "above", "first", "f" }) do
								t.eq(layout[field], m.layout[field], "the layout of the last write: " .. field)
							end
						else
							writes = writes + 1
							placed_slots = placed_slots + placed
							t.eq(placed, headless, "placed")
							t.eq(placed, st.n, "nothing left out")
							t.eq(counters.boss_writes, before + 1, "writes counted")
							state_writes[st] = state_writes[st] + 1
							m.state, m.state_writes, m.key, m.row, m.hidden = st, state_writes[st], key, row, false
							m.layout = layout
							moved_up = moved_up + (layout.above and 1 or 0)
							crowded = crowded + (layout.f ~= 1 and 1 or 0)
							t.eq(st.dirty, false, "the shown baseline recorded")
						end

						t.eq(placed ~= false, due and true or false,
							string.format("seed %d step %d widget %d: written when due", seed, step, i))
						t.eq(widget.visible, headless > 0, "visible")
						t.eq(widget.content.healthbars_indicator_active, true)
					end

					local problem = cache_differs(widget, cache, Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS, true, true)

					if problem then
						t.fail(string.format("seed %d step %d widget %d: %s", seed, step, i, problem))
					end

					-- Every slot, empty ones included, where the last write's layout puts it, at its size.
					local style = widget.style

					for slot = 1, 16 do
						local x, y, size, exact = model_slot(m.layout, slot, grid, 305)

						for _, id in ipairs({ Layout.BOSS_ICON_IDS[slot], Layout.BOSS_TEXT_IDS[slot] }) do
							local offset, box = style[id].offset, style[id].size

							if not (near_number(offset[1], x, exact) and near_number(offset[2], y, exact) and
								near_number(box[1], size, exact) and near_number(box[2], size, exact)) then
								t.fail(string.format("seed %d step %d widget %d: %s at %s, %s size %s; expected %s, %s, %s", seed,
									step, i, id, offset[1], offset[2], box[1], x, y, size))
							end
						end
					end
				end
			end
		end

		t.ok(placed_slots > 2000, "slots written: " .. placed_slots)
		t.ok(writes > 500, "writes: " .. writes)
		t.ok(skipped > 1000, "nothing written: " .. skipped)
		t.ok(moved_up > 100, "writes above the name: " .. moved_up)
		t.ok(crowded > 10, "writes with a row of more than fit the bar, shrunk: " .. crowded)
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

	{ "the boss bar writer writes once per row key, and every write puts every slot where its layout has it", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local definition = template.create_vanilla_boss_indicator_definition(305, 0)
		local widget = new_widget(env, definition)
		local content, style = widget.content, widget.style
		local st = Status.new_state(Parity.BREEDS.plague_ogryn, 0)
		local counters = Layout.counters
		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS

		Status.refresh(template.get_settings_revision(), false)

		local key = Status.counters.resolves

		-- A write with the row key `row`: what apply_boss returned, and the writes it counted.
		local function write(row)
			local before = counters.boss_writes
			local placed = Layout.apply_boss(widget, st, row, key)

			return { placed, counters.boss_writes - before }
		end

		-- Every slot, the empty ones too, where it is and both its boxes: the definition's two rows, bit
		-- for bit, or (above) the row above the name from the bar's left end at full size; above as a
		-- number f, that row shrunk by f from slot 2, from the bar's left end (-152.5) within 1e-9, and
		-- slot 1 where the definition has it.
		local function at(label, above)
			for slot = 1, 16 do
				for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
					local offset, box = style[id].offset, style[id].size
					local x, y, size = definition.style[id].offset[1], definition.style[id].offset[2], 25
					local ok

					if above == true then
						x, y = -140 + 29 * (slot - 1), -77
					elseif above and slot > 1 then
						x, y, size = -152.5 + (29 * (slot - 2) + 12.5) * above, -77, 25 * above
					end

					if type(above) == "number" and slot > 1 then
						ok = math.abs(offset[1] - x) < 1e-9 and offset[2] == y and math.abs(box[1] - size) < 1e-9 and
							math.abs(box[2] - size) < 1e-9
					else
						ok = same_number(offset[1], x) and same_number(offset[2], y) and box[1] == 25 and box[2] == 25
					end

					t.ok(ok, string.format("%s: %s at %s, %s size %s, expected %s, %s, %s", label, id, offset[1], offset[2],
						box[1], x, y, size))
				end
			end
		end

		-- What the occupied slots hold, in slot order.
		local function shown()
			local list = {}

			for slot = 1, 16 do
				if content[icon_ids[slot]] ~= nil then
					list[#list + 1] = { slot = slot, icon = content[icon_ids[slot]], text = content[text_ids[slot]] }
				end
			end

			return list
		end

		-- Two DoTs over the bar (slots 1 and 2) and a debuff by it (slot 9): the longer row holds 2, so
		-- the rows end at -140 + 29 + 12.5, and a name from 4 units right of that keeps them.
		fake:add("bleed", 0, 3)
		fake:add("flamer_assault", 0, 2)
		fake:add("rending_debuff", 0, 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)

		local edge = -140 + 29 + 16.5

		t.same(write(false), { 3, 1 }, "no name known")
		at("no name known", false)

		local two_rows = shown()

		t.same({ two_rows[1].slot, two_rows[2].slot, two_rows[3].slot }, { 1, 2, 9 })
		t.same(write(false), { false, 0 }, "the same key")

		-- false -> a number: written once, the rows kept; the same number: nothing.
		t.same(write(edge), { 3, 1 }, "the name's edge known")
		t.eq(st.applied_label_row, edge)
		at("a name the rows clear", false)
		t.same(shown(), two_rows, "a name the rows clear")
		t.same(write(edge), { false, 0 }, "the same number")

		-- Another number, half a unit too far left: the same three indicators above the name, the DoTs
		-- first.
		t.same(write(edge - 0.5), { 3, 1 }, "another number")
		at("a name the rows reach", true)
		t.same(shown(), {
			{ slot = 1, icon = two_rows[1].icon, text = two_rows[1].text },
			{ slot = 2, icon = two_rows[2].icon, text = two_rows[2].text },
			{ slot = 3, icon = two_rows[3].icon, text = two_rows[3].text },
		}, "above the name")
		t.same(write(edge - 0.5), { false, 0 }, "the same number")

		-- Number -> true -> number: the row nearest the bar at the definition's positions, then above
		-- the name again.
		t.same(write(true), { 3, 1 }, "a lower row")
		at("a lower row", false)
		t.same({ shown()[1].slot, shown()[2].slot, shown()[3].slot }, { 9, 10, 11 })
		t.same(write(true), { false, 0 }, "a lower row")
		t.same(write(edge - 0.5), { 3, 1 }, "the top row again")
		at("the top row again", true)

		-- A poll that lengthens the longer row across the edge (the state dirty): the slots move above
		-- the name in that write; a poll that shortens it again puts every slot back where the
		-- definition has it, whatever the writes before.
		t.same(write(edge), { 3, 1 }, "the edge")
		at("the edge", false)
		fake:add("warp_fire", 0, 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.dirty, true, "a third DoT")
		t.same(write(edge), { 4, 1 }, "a third DoT")
		at("a third DoT", true)
		t.same(write(edge), { false, 0 }, "a third DoT")
		fake:remove("warp_fire", 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.dirty, true, "the third DoT gone")
		t.same(write(edge), { 3, 1 }, "the third DoT gone")
		at("the third DoT gone", false)
		t.same(shown(), two_rows, "the third DoT gone")
		t.same(write(edge), { false, 0 }, "the third DoT gone")

		-- The row above the name spans the widget's own width: 54 holds 2 at full size, so the 3 shrink
		-- to it (54 / 83) in slots 2-4, slot 1 empty where the definition has it. Without a width, the
		-- two rows stay.
		content.healthbars_row_width = 54
		t.same(write(-1e9), { 3, 1 }, "a width of 54")
		at("a width of 54", 54 / 83)
		t.same({ shown()[1].slot, shown()[2].slot, shown()[3].slot, #shown() }, { 2, 3, 4, 3 }, "a width of 54")
		content.healthbars_row_width = nil
		t.same(write(-1e8), { 3, 1 }, "no width")
		at("no width", false)
		t.same(shown(), two_rows, "no width")

		-- A hide keeps the positions; the next write sets every one.
		content.healthbars_row_width = 305
		t.same(write(-1e9), { 3, 1 }, "above before a hide")
		Layout.hide_boss(widget)
		at("hidden", true)
		t.same(write(false), { 3, 1 }, "written after the hide")
		at("written after the hide", false)

		-- Without a width, the row nearest the bar shrinks beyond 228, the row of 8 of 26.10.24: 9 from
		-- slot 8, their boxes and numbers by 228 / 257; 8 at full size from slot 9, the definition's.
		content.healthbars_row_width = nil

		for _, name in ipairs({ "warp_fire", "bleed_long", "phosphor_burn", "exploding_toxin_interval_buff",
			"increase_damage_taken", "shock_effect" }) do
			fake:add(name, 0, 1)
		end

		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.n, 9, "nine indicators")
		t.same(write(true), { 9, 1 }, "nine without a width")

		local f = 228 / 257

		for slot = 1, 16 do
			local icon_style, text_style = style[icon_ids[slot]], style[text_ids[slot]]
			local label = "nine without a width, slot " .. slot

			if slot < 8 then
				t.eq(content[icon_ids[slot]], nil, label)
				t.ok(same_number(icon_style.offset[1], definition.style[icon_ids[slot]].offset[1]) and
					icon_style.offset[2] == -61 and icon_style.size[1] == 25, label)
			else
				local font = Status.present(st, st.list[slot - 7]).font_size

				t.ok(content[icon_ids[slot]] ~= nil or content[text_ids[slot]] ~= "", label)

				for _, s in ipairs({ icon_style, text_style }) do
					t.ok(math.abs(s.offset[1] - (-152.5 + (29 * (slot - 8) + 12.5) * f)) < 1e-9 and s.offset[2] == -32 and
						math.abs(s.size[1] - 25 * f) < 1e-12 and math.abs(s.size[2] - 25 * f) < 1e-12,
						string.format("%s: at %s, %s size %s", label, s.offset[1], s.offset[2], s.size[1]))
				end

				t.ok(math.abs(text_style.font_size - font * f) < 1e-12, label .. ": font " .. text_style.font_size)
			end
		end

		fake:remove("shock_effect", 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.eq(st.n, 8, "eight indicators")
		t.same(write(true), { 8, 1 }, "eight without a width")
		at("eight without a width", false)
		t.eq(#shown(), 8, "eight without a width")
		t.eq(shown()[1].slot, 9, "eight without a width")
	end },

	{ "the lifted rows: the two rows 15.5 higher, packed as the two rows, never by the name rule", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local definition = template.create_vanilla_boss_indicator_definition(305, 0)
		local widget = new_widget(env, definition)
		local content, style = widget.content, widget.style
		local st = Status.new_state(Parity.BREEDS.plague_ogryn, 0)
		local counters = Layout.counters
		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
		local lift = Layout.ROW_LIFT

		Status.refresh(template.get_settings_revision(), false)

		local key = Status.counters.resolves

		-- The name rule, spied on: apply_boss's own upvalue, put back at the end.
		local index, original
		local name_rule_calls = 0

		for i = 1, 200 do
			local name, value = debug.getupvalue(Layout.apply_boss, i)

			if name == nil then
				break
			elseif name == "boss_name_mode" then
				index, original = i, value
			end
		end

		t.ok(index, "apply_boss's name rule")
		debug.setupvalue(Layout.apply_boss, index, function(...)
			name_rule_calls = name_rule_calls + 1

			return original(...)
		end)

		local function write(row)
			local before = counters.boss_writes
			local placed = Layout.apply_boss(widget, st, row, key)

			return { placed, counters.boss_writes - before }
		end

		-- Every slot, the empty ones too, at the definition's x and full size, at the definition's y
		-- (bit for bit) or that y plus the lift.
		local function at(label, dy)
			for slot = 1, 16 do
				for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
					local offset, box = style[id].offset, style[id].size
					local d = definition.style[id].offset
					local y = dy and d[2] + dy or d[2]

					t.ok(same_number(offset[1], d[1]) and same_number(offset[2], y) and box[1] == 25 and box[2] == 25,
						string.format("%s: %s at %s, %s size %s, expected %s, %s", label, id, offset[1], offset[2], box[1],
							d[1], y))
				end
			end
		end

		local function occupied_slots()
			local list = {}

			for slot = 1, 16 do
				if content[icon_ids[slot]] ~= nil then
					list[#list + 1] = slot
				end
			end

			return list
		end

		-- Two DoTs and a debuff: the DoTs over the bar (slots 1 and 2, y -76.5), the debuff by it (slot 9,
		-- y -47.5), with the widget's width known (which the name rule needs).
		content.healthbars_row_width = 305
		fake:add("bleed", 0, 3)
		fake:add("flamer_assault", 0, 2)
		fake:add("rending_debuff", 0, 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)

		t.same(write(lift), { 3, 1 }, "lifted")
		at("lifted", -15.5)
		t.eq(style.boss_status_icon_1.offset[2], -76.5)
		t.eq(style.boss_status_icon_9.offset[2], -47.5)
		t.same(occupied_slots(), { 1, 2, 9 }, "lifted")
		t.eq(st.applied_label_row, lift)
		t.same(write(lift), { false, 0 }, "the same key")

		-- false <-> lift: one write each way; false is the definition's grid, bit for bit.
		t.same(write(false), { 3, 1 }, "not lifted")
		at("not lifted", nil)
		t.same(occupied_slots(), { 1, 2, 9 }, "not lifted")
		t.same(write(false), { false, 0 }, "not lifted again")
		t.same(write(lift), { 3, 1 }, "lifted again")
		at("lifted again", -15.5)
		t.same(write(lift), { false, 0 }, "lifted again, the same key")

		-- DoTs only: the row nearest the bar, lifted (-47.5), from slot 9.
		fake:remove("rending_debuff", 1)
		fake:update(0)
		Status.poll(st, fake, "boss", 3)
		t.same(write(lift), { 2, 1 }, "DoTs only")
		at("DoTs only", -15.5)
		t.same(occupied_slots(), { 9, 10 }, "DoTs only")
		t.eq(style.boss_status_icon_9.offset[2], -47.5)

		-- A number (the fallback's name edge) still goes through the name rule; the lift never did.
		t.eq(name_rule_calls, 0, "the name rule with the lift")
		t.same(write(-1e9), { 2, 1 }, "a name edge")
		t.eq(name_rule_calls, 1, "the name rule with a number")
		debug.setupvalue(Layout.apply_boss, index, original)
	end },

	{ "a boss row's boxes and numbers shrink with it, through the engine, and come back", function(t)
		local env, template, Status, Layout = load_marker(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
		-- A gunner, armoured and a Weapon Malfunction breed (no 1.14.2 boss is one; the registry's 15
		-- need it): every DoT, the debuffs of test_boss, Brittleness, Weapon Malfunction and Stagger.
		local st = Status.new_state(Parity.BREEDS.gunner, 0)
		local effects = { "bleed", "flamer_assault", "warp_fire", "bleed_long", "phosphor_burn",
			"exploding_toxin_interval_buff", "increase_damage_taken", "shock_effect",
			"increase_damage_received_while_staggered", "increase_impact_received_while_staggered",
			"psyker_force_staff_quick_attack_debuff", "adamant_staggering_enemies_take_more_damage", "rending_debuff",
			"minion_weapon_malfunction" }

		for _, name in ipairs(effects) do
			fake:add(name, 0, 2)
		end

		fake:update(0)
		env.G.BLACKBOARDS = { boss = { stagger = { num_triggered_staggers = 1 } } }
		env.settings.stagger = true

		local key

		local function settings(changes)
			for id, value in pairs(changes) do
				env.settings[id] = value
			end

			template.on_settings_changed()
			Status.refresh(template.get_settings_revision(), false)
			Status.poll(st, fake, "boss", 3)
			key = Status.counters.resolves
		end

		settings({})
		t.eq(st.n, 15, "every indicator there is")

		for _, width in ipairs({ 305, 228 }) do
			local definition = template.create_vanilla_boss_indicator_definition(width, 0)
			local x1 = definition.style[icon_ids[1]].offset[1]
			local left = x1 - 12.5

			for _, row in ipairs({ -1e9, true }) do
				local widget = new_widget(env, definition)
				local style = widget.style
				local f = width / 431
				local y = row == true and -32 or -77

				for _, choice in ipairs({ { 10, 24, true }, { 14, 14, false }, { 24, 10, true }, { 14, 14, true } }) do
					settings({ dot_text_font_size = choice[1], debuff_text_font_size = choice[2], dot_numbers_only = choice[3] })

					local label = string.format("bar %d, row %s, fonts %d/%d, numbers only %s", width, tostring(row),
						choice[1], choice[2], tostring(choice[3]))

					t.eq(Layout.apply_boss(widget, st, row, key), 15, label)

					for slot = 2, 16 do
						local P = Status.present(st, st.list[slot - 1])
						local where = label .. ", slot " .. slot

						t.eq(widget.content[text_ids[slot]], P.text, where)
						t.ok(math.abs(style[text_ids[slot]].font_size - P.font_size * f) < 1e-12,
							string.format("%s: font %s, expected %s x %s", where, style[text_ids[slot]].font_size, P.font_size, f))

						for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
							local s = style[id]

							t.ok(math.abs(s.offset[1] - (left + (29 * (slot - 2) + 12.5) * f)) < 1e-9 and s.offset[2] == y and
								math.abs(s.size[1] - 25 * f) < 1e-12 and math.abs(s.size[2] - 25 * f) < 1e-12,
								string.format("%s: %s at %s, %s size %s", where, id, s.offset[1], s.offset[2], s.size[1]))
						end
					end

					t.eq(widget.content[icon_ids[1]], nil, label .. ": slot 1 empty")
					t.ok(same_number(style[icon_ids[1]].offset[1], x1) and style[icon_ids[1]].size[1] == 25,
						label .. ": slot 1 where the definition has it")
				end

				-- Down to 3: the row nearest the bar at the definition's numbers; above the name at full
				-- size from slot 1. Either way, bit for bit.
				for i = 4, #effects do
					fake:remove(effects[i], 2)
				end

				fake:update(0)
				env.G.BLACKBOARDS = nil
				settings({})
				t.eq(st.n, 3, "three left")
				t.eq(Layout.apply_boss(widget, st, row, key), 3)

				for slot = 1, 16 do
					for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
						local s, d = style[id], definition.style[id]
						local x, y = d.offset[1], d.offset[2]

						if row ~= true then
							x, y = x1 + 29 * (slot - 1), -77
						end

						t.ok(same_number(s.offset[1], x) and same_number(s.offset[2], y) and s.size[1] == 25 and s.size[2] == 25,
							string.format("bar %d, row %s, three: %s at %s, %s size %s", width, tostring(row), id, s.offset[1],
								s.offset[2], s.size[1]))
					end
				end

				for k = 1, 3 do
					t.eq(style[text_ids[row == true and 8 + k or k]].font_size, Status.present(st, st.list[k]).font_size,
						"three: the font at full size")
				end

				for i = 4, #effects do
					fake:add(effects[i], 0, 2)
				end

				fake:update(0)
				env.G.BLACKBOARDS = { boss = { stagger = { num_triggered_staggers = 1 } } }
				settings({})
				t.eq(st.n, 15, "every indicator again")
			end
		end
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
		-- Every row key: two rows, one row, a name the rows reach (above it) and one they clear. A bar
		-- 83 wide holds 3 at full size, so the writer shrinks the rows in every one of them.
		local rows = { false, true, -1000, 1000 }
		-- The boss write's count of indicators, for the frame after the window.
		local written_n = 0

		boss.content.healthbars_row_width = 83

		local function frame(i)
			local target = i % 5 == 0 and empty or st

			Status.refresh(revision, false)
			Status.poll(st, fake, "enemy", 3)
			Layout.apply_overhead(widget.content, widget.style, st, grid, i % 2 == 0, revision)
			written_n = target.n
			Layout.apply_boss(boss, target, rows[i % 4 + 1], Status.counters.resolves)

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
		local shrinks = Layout.counters.boss_shrinks

		for i = 1, 1000 do
			frame(i)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.ok(st.n >= 7, "indicators: " .. st.n)
		t.eq(after - before, 0, "KB allocated")
		t.ok(Layout.counters.boss_shrinks > shrinks, "shrunk rows in the window: " ..
			(Layout.counters.boss_shrinks - shrinks))

		-- A frame of the window's kind with the name the rows reach: every indicator above it, shrunk to
		-- the bar from slot 2; slot 1 empty, where the definition has it.
		frame(1002)

		local n = written_n
		local size = 25 * 83 / (29 * n - 4)

		-- An icon or a number ("numbers only" DoTs have no icon).
		local function occupied(slot)
			return boss.content["boss_status_icon_" .. slot] ~= nil or boss.content["boss_status_stacks_" .. slot] ~= ""
		end

		t.ok(n >= 7, "indicators above the name: " .. n)
		t.ok(not occupied(1) and boss.style.boss_status_icon_1.offset[2] == -61, "slot 1 empty, where it was")

		for slot = 2, 16 do
			local s = boss.style["boss_status_icon_" .. slot]

			t.eq(occupied(slot), slot <= n + 1, "slot " .. slot)
			t.ok(s.offset[2] == -77 and math.abs(s.size[1] - size) < 1e-12, string.format("slot %d at y %s size %s, expected %s",
				slot, s.offset[2], s.size[1], size))
		end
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

		-- The boss definitions' one field of their own: the bar's width, which a row of indicators spans
		-- at most, and which the oracle's file did not have.
		local row_width = { single = 305, left = 228, right = 228 }

		for _, name in ipairs({ "marker", "single", "left", "right" }) do
			local oracle, current = definitions[1][name], definitions[2][name]
			local content = {}

			for k, v in pairs(current.content) do
				content[k] = v
			end

			t.eq(content.healthbars_row_width, row_width[name], name .. ": the bar's width")
			content.healthbars_row_width = nil
			same_definition(t, oracle.content, content, name .. ".content")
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

			local overrides = { healthbars_dynamic = true }

			definitions[i] = env:load(path).create_vanilla_boss_indicator_definition(228, 0,
				"extra_anchor_center", overrides)
			t.same(overrides, { healthbars_dynamic = true }, "the caller's overrides as they were")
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
		t.eq(content.healthbars_row_width, 228, "the bar's width")
		content.healthbars_dynamic, content.healthbars_row_width = nil, nil
		same_definition(t, oracle.content, content, "content")
		same_definition(t, oracle.style, current.style, "style")
		t.eq(#current.passes, #oracle.passes, "passes")
	end },
}
