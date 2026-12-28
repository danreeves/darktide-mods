-- HealthbarsLayout.lua: the status indicator slots' ids, positions and packing, against the code
-- they replace in ddf28d8's HealthbarMarker.lua (the oracle, fixtures/legacy/): the slot caches
-- (lines 300-333), the boss definition's positions (633-693), and the two packings (the marker's
-- in update_function, 2421-2450; the boss bar's in _pack_indicator_placements, 2067-2119). The
-- writers run through the files that load the layout: the boss bars' through the mod's core
-- (HealthbarsCore.lua), the marker's slots through 998ccc2's marker file, frozen
-- (fixtures/legacy/), the last with the world-marker template. Path R's slot cache
-- (Layout.write_overhead) is checked against the widget writer, its texts-only rewrite against its
-- own full write, and the shown baseline a write leaves against Status.mark_shown's. The warning before an
-- effect's end (#160): its way into the slot records on every path of that write, the icon's brightness
-- (Layout.pulse), and a boss bar's icons at it (Layout.pulse_boss).

local LAYOUT_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua"
local STATUS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"
local ORACLE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
local CORE_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua"
local FROZEN_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"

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
-- while it holds 8 or fewer, else ends at slot 16; the former starts at slot 1, shrunk or not (the
-- writer keeps the bar's left end from the widget's first write). Returns { slot_of = slot -> id,
-- first = the row's first slot, count = its ids, f = its scale, y = its y, above = whether it is
-- above the name }.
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
		first = 1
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

-- Entry ids in placement order: the DoTs of ddf28d8's DOT_ORDER with Sanctification after Phosphor
-- Burn (1-7), then the debuffs of its DEBUFF_ORDER (8-16), as the registry has them (test "ids, sizes
-- and layers").
local ENTRIES = 16
local DOTS = 7

-- Park-Miller, as the parity scenarios' generator.
local function lcg(seed)
	local state = seed % 2147483646 + 1

	return function(n)
		state = state * 48271 % 2147483647

		return state % n
	end
end

-- A stand-in status engine for the layout alone, over the entry ids 1..entries, the first `dots` of
-- them DoTs: what each id shows follows from the id alone (its font size: stand_in_font).
local STAND_IN_FONTS = { 14, 24, 10, 11, 9 }

local function stand_in_font(id)
	return STAND_IN_FONTS[(id - 1) % #STAND_IN_FONTS + 1]
end

local function stand_in_status(entries, dots)
	local is_dot = {}
	local record = { color = { 255, 1, 2, 3 }, text_color = { 255, 4, 5, 6 } }

	for id = 1, entries do
		is_dot[id] = id <= dots
	end

	return {
		IS_DOT = is_dot,
		present = function(_, id)
			record.text, record.icon = tostring(7 * id), "icon_" .. id
			record.font_size, record.centered = stand_in_font(id), id % 3 == 0

			return record
		end,
		mark_shown = function(st)
			st.dirty = false
		end,
	}
end

-- A boss widget as the definition builds it, over a bar `width` wide centred at `centre`, its
-- content's healthbars_row_width `row_width` (nil: `width`; false: none). Returns the widget and its
-- slots (Layout.boss_grid's).
local function stand_in_boss_widget(Layout, width, centre, row_width)
	local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
	local grid = Layout.boss_grid(width, centre)
	local content, style = {}, {}

	if row_width ~= false then
		content.healthbars_row_width = row_width or width
	end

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

-- A stand-in state of d DoTs (ids 1..d) and b debuffs (ids dots + 1 .. dots + b), always due a
-- write; `st` is filled again when given.
local function stand_in_state(dots, d, b, st)
	st = st or {}
	st.n, st.list, st.dirty, st.boss_stamp, st.applied_revision = 0, st.list or {}, true, 0, -1
	st.warn, st.warn_slot, st.warned = st.warn or {}, st.warn_slot or {}, false

	for id = 1, d do
		st.n = st.n + 1
		st.list[st.n] = id
	end

	for id = dots + 1, dots + b do
		st.n = st.n + 1
		st.list[st.n] = id
	end

	return st
end

-- A copy of a boss widget's content and styles, to compare a later write with.
local function copy_boss_widget(widget)
	local function copy(value)
		if type(value) ~= "table" then
			return value
		end

		local result = {}

		for k, v in pairs(value) do
			result[k] = copy(v)
		end

		return result
	end

	return { visible = widget.visible, content = copy(widget.content), style = copy(widget.style) }
end

-- The first difference between two boss widgets' writes, slot by slot and bit for bit: each slot's
-- icon and text, both its offsets and boxes, and its colours, font size and alignment (an empty slot:
-- its colours' alpha only, as it keeps the rest of what it last showed, which nothing draws); then the
-- bar's left end and the visible flag. nil for none.
local function boss_write_differs(Layout, a, b)
	for slot = 1, 16 do
		local icon_id, text_id = Layout.BOSS_ICON_IDS[slot], Layout.BOSS_TEXT_IDS[slot]
		local where = "slot " .. slot .. " "
		local empty = a.content[icon_id] == nil and a.content[text_id] == ""

		if a.content[icon_id] ~= b.content[icon_id] or a.content[text_id] ~= b.content[text_id] then
			return where .. "content"
		end

		for _, id in ipairs({ icon_id, text_id }) do
			local sa, sb = a.style[id], b.style[id]

			for i = 1, 2 do
				if not same_number(sa.offset[i], sb.offset[i]) or not same_number(sa.size[i], sb.size[i]) then
					return where .. id .. " offset or size"
				end
			end

			local ca, cb = sa.color or sa.text_color, sb.color or sb.text_color

			for i = 1, empty and 1 or 4 do
				if ca[i] ~= cb[i] then
					return where .. id .. " colour"
				end
			end
		end

		local ta, tb = a.style[text_id], b.style[text_id]

		if not empty and (not same_number(ta.font_size, tb.font_size) or
			ta.text_horizontal_alignment ~= tb.text_horizontal_alignment or
			ta.text_vertical_alignment ~= tb.text_vertical_alignment) then
			return where .. "font size or alignment"
		end
	end

	if not same_number(a.content.healthbars_left_x, b.content.healthbars_left_x) then
		return "the bar's left end"
	elseif a.visible ~= b.visible then
		return "visible"
	end

	return nil
end

-- The boss writer's rule before it kept the bar's left end (720294c's Layout.apply_boss, from the
-- packing to place_boss_slots), the reference for the picture the kept left end must not change:
-- per placement k, in placement order, out[k] = { slot, x, y, size, f } (f: the font's scale, 1 for
-- none), and out.entries[k] its entry. left_x is the definition's slot 1 x, which that rule read
-- from slot 1 at every write and so never moved: a shrunk row above the name started at slot 2. The
-- packing, the name rule and the scale are the layout's own, which the change left as they were.
-- Returns the number of placements and whether they are above the name.
local function old_boss_rule(Layout, list, n, is_dot, row, width, left_x, out)
	local entries, slots = out.entries, out.slots
	local lift = row == Layout.ROW_LIFT
	local placed, upper, row_first = Layout.pack_boss(list, n, is_dot, row == true, entries, slots)
	local above = false

	if row ~= true and not lift and row and width then
		above = Layout.boss_name_mode(slots, placed, upper, left_x, row)
	end

	if above then
		row_first, upper = 1, 0
	end

	local scale = Layout.boss_row_scale(placed - upper, width or 228)

	if scale ~= 1 and above then
		row_first = 2

		for p = 1, placed do
			slots[p] = p + 1
		end
	end

	local row_y = above and -77 or lift and -32 + -15.5 or -32

	for k = 1, placed do
		local slot = slots[k]
		local x, y, size

		if slot < row_first then
			x = left_x + (slot - 1) % 8 * 29
			y = (lift and -61 + -15.5 or -61) + math.floor((slot - 1) / 8) * 29
			size = 25
		elseif scale == 1 then
			x, y, size = left_x + (slot - row_first) * 29, row_y, 25
		else
			x, y, size = (left_x - 12.5) + ((slot - row_first) * 29 + 12.5) * scale, row_y, 25 * scale
		end

		out[k] = { slot = slot, x = x, y = y, size = size, f = slot >= row_first and scale or 1 }
	end

	return placed, above
end

-- A marker file or the mod's core (`path`, default HealthbarsCore.lua) in its own environment, with
-- the mod's default settings and the fixtures' icons and colours, and the status engine and layout
-- it loaded (template.get_status).
local function load_marker(t, path)
	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local colors = dofile(t.root .. "tests/Healthbars/fixtures/status_colors.lua")
	local settings = {}

	for id, value in pairs(Parity.defaults(t)) do
		settings[id] = value
	end

	local env = t.Env.new({ settings = settings })

	env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
	env.mod.textures = colors.textures
	env.mod.colors = colors.colors(settings.warpfire_color_option, settings.sanctification_color_option)

	for _, name in ipairs({ "_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
		env.mod[name] = {}
	end

	local template = env:load(path or CORE_PATH)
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
				-- The wide text box at the slot's scale (size / 25): 29, 2 further left unless centred.
				text_x = P.wide and not P.centered and x - 2 * (size / 25) or x,
				text_w = P.wide and 29 * (size / 25) or size,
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
			elseif not (near_number(text_style.size[1], c.text_w or size, exact) and
				near_number(text_style.size[2], size, exact)) then
				return where .. "text box " .. text_style.size[1] .. " vs " .. (c.text_w or size)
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
				near_number(icon_style.offset[2], c.y, exact) and near_number(text_style.offset[1], c.text_x or c.x, exact) and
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

-- Layout.write_overhead's texts-only rewrite against its full write. A status engine
-- (support/status_engine.lua) with `settings`, and the layout over it; `sources` (path -> text), when
-- given, runs instead of the layout's or the engine's file (a planted defect).
local function write_side(t, sources, settings)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local engine = Engine.new(t, { settings = settings, sources = sources })
	local Layout = engine.env:load(LAYOUT_PATH)

	Layout.init({ status = engine.Status })

	return engine, engine.Status, Layout
end

-- A slot record's fields the renderer reads (HealthbarsDraw.lua).
local SLOT_FIELDS = { "slot", "x", "y", "mat", "ia", "ir", "ig", "ib", "txt", "fs", "cen", "wx", "ty", "ta", "tr", "tg", "tb",
	"warn" }

-- Two slot caches' drawn contents, bit for bit: the counts and every drawn record's fields. nil when
-- they are equal.
local function slot_caches_differ(a, b)
	local na, nb = a and a.n or 0, b and b.n or 0

	if na ~= nb then
		return "slots " .. na .. " vs " .. nb
	end

	for _, field in ipairs({ "ni", "nt", "gl", "edge" }) do
		if na > 0 and a[field] ~= b[field] then
			return field .. " " .. tostring(a[field]) .. " vs " .. tostring(b[field])
		end
	end

	for j = 1, na do
		local x, y = a.slots[j], b.slots[j]

		for _, field in ipairs(SLOT_FIELDS) do
			local u, v = x[field], y[field]
			local same = u == v

			if type(u) == "number" and type(v) == "number" then
				same = same_number(u, v)
			end

			if not same then
				return string.format("record %d (slot %d) %s: %s vs %s", j, x.slot, field, tostring(u), tostring(v))
			end
		end
	end

	return nil
end

-- Two states' shown baselines and write keys. nil when they are equal.
local function baselines_differ(a, b, count)
	for _, field in ipairs({ "n", "dirty", "shown_n", "applied_revision", "applied_label_row" }) do
		if a[field] ~= b[field] then
			return string.format("state %s: %s vs %s", field, tostring(a[field]), tostring(b[field]))
		end
	end

	for i = 1, count do
		if a.shown_on[i] ~= b.shown_on[i] or a.shown_on[i] and (a.shown_text[i] ~= b.shown_text[i] or
			a.shown_color[i] ~= b.shown_color[i]) then
			return "the shown baseline of entry " .. i
		end
	end

	return nil
end

-- Counts the full writes per state: Status.unmark is their first step, which the texts-only rewrite
-- never takes. Returns the counts, by state.
local function count_full_writes(Status)
	local unmark, counts = Status.unmark, {}

	Status.unmark = function(st)
		counts[st] = (counts[st] or 0) + 1

		return unmark(st)
	end

	return counts
end

-- Watches a full write's marking, by state: `presented`, the entries Status.present_marked presented
-- since the last Status.unmark; `left`, the active entries Status.mark_unplaced found unmarked; and
-- `texts`, the texts mark_unplaced read for that state (text_of, the engine's local, which
-- Status.mark_shown shares, counted while mark_unplaced runs). write_twins empties `left` and `texts`
-- before each write. present_marked marks each entry it presents, so after a full write `left` is the
-- active entries it did not present (a ninth debuff), never more, and mark_unplaced reads a text for
-- each of them alone: one that marked the others again would read a second text and colour each.
local function watch_marking(Status)
	local unmark, present_marked, mark_unplaced = Status.unmark, Status.present_marked, Status.mark_unplaced
	local marking = { presented = {}, left = {}, texts = {} }
	local inside = false
	local mark_shown, slot = Status.mark_shown, false

	for k = 1, debug.getinfo(mark_shown, "u").nups do
		if debug.getupvalue(mark_shown, k) == "text_of" then
			slot = k
		end
	end

	assert(slot, "Status.mark_shown reads no text_of")

	local _, text_of = debug.getupvalue(mark_shown, slot)

	debug.setupvalue(mark_shown, slot, function(st, i)
		if inside == st then
			marking.texts[st] = marking.texts[st] + 1
		end

		return text_of(st, i)
	end)

	Status.unmark = function(st)
		marking.presented[st], marking.left[st] = 0, nil

		return unmark(st)
	end

	Status.present_marked = function(st, i)
		marking.presented[st] = (marking.presented[st] or 0) + 1

		return present_marked(st, i)
	end

	Status.mark_unplaced = function(st)
		local shown_on, list, left = st.shown_on, st.list, 0

		for k = 1, st.n do
			if not shown_on[list[k]] then
				left = left + 1
			end
		end

		marking.left[st], marking.texts[st] = left, 0
		inside = st
		mark_unplaced(st)
		inside = false
	end

	return marking
end

-- One write of a tested cache and its twin under the writer's condition: the tested one as Path R
-- writes it, the twin in full (its key emptied first, so the texts-only rewrite cannot run). Returns
-- the tested cache's path ("texts", "full" or "none" for nothing active) and the first difference
-- between the two caches or the two states, of a full write's marking from watch_marking's rule, or of a
-- record's warning from its entry's (nil for none). The caller polled both states alike.
local function write_twins(Layout, Status, w, rev)
	local st, ref = w.st, w.ref

	if not w.cache and st.n > 0 then
		w.cache, w.ref_cache = Layout.new_overhead_cache(), Layout.new_overhead_cache()
	end

	local before = w.fulls[st] or 0
	local n = st.n
	local marking = w.marking

	marking.left[st], marking.texts[st] = nil, nil

	local m = Layout.write_overhead(w.cache, st, w.grid, w.row, rev)

	if w.ref_cache then
		w.ref_cache.cn = 0
	end

	local m_ref = Layout.write_overhead(w.ref_cache, ref, w.grid, w.row, rev)
	local path = n == 0 and "none" or (w.fulls[st] or 0) > before and "full" or "texts"

	if m ~= m_ref then
		return path, "returned " .. m .. " vs " .. m_ref
	end

	local presented, left, texts = marking.presented[st] or 0, marking.left[st], marking.texts[st]

	if path == "full" then
		-- Every drawn record was presented through present_marked (a placed entry without an icon or a
		-- text draws none), and only the entries it did not present are left to mark_unplaced.
		if presented < m or presented > n then
			return path, string.format("%d entries presented and marked for %d records of %d active entries", presented, m, n)
		elseif left ~= n - presented then
			return path, string.format("mark_unplaced found %s of %d active entries unmarked, against %d not presented",
				tostring(left), n, n - presented)
		elseif texts ~= left then
			return path, string.format("mark_unplaced read %s texts for %s unmarked entries", tostring(texts), tostring(left))
		end
	elseif left ~= nil then
		return path, "mark_unplaced ran in a " .. path .. " write"
	end

	for j = 1, m do
		local s = w.cache.slots[j]

		if s.warn ~= st.warn[s.e] then
			return path, string.format("record %d's warning: %s, %s's: %s", j, tostring(s.warn), Status.IDS[s.e],
				tostring(st.warn[s.e]))
		end
	end

	return path, slot_caches_differ(w.cache, w.ref_cache) or baselines_differ(st, ref, Status.COUNT)
end

-- One poll of a state at the HUD's time `now` with its warnings, as the records poll (poll_due of
-- HealthbarsRecords.lua). Returns whether the signature changed.
local function poll_warned(Status, st, fake, combo, now)
	local changed = Status.step(st, fake, "unit", combo)

	if Status.warn_within or st.warned then
		Status.warn_step(st, now)
	end

	return changed
end

-- Layout.write_overhead's paths, one change at a time on one enemy (twin states on the same buffs,
-- written by write_twins): per case its name, the path it must take, the path it took, and the
-- first difference from the full write (nil for none). A case changes the buffs or the states, then
-- both states are polled, then `after_poll` runs (another writer marking the polled states), then
-- they are written under the writer's condition.
local function write_cases(t, sources)
	local engine, Status, Layout = write_side(t, sources, { phosphor_burn_display = "time", stagger = true })
	local fake = engine:fake({ expire = false })
	local grids = { Layout.overhead_grid(120, 6), Layout.overhead_grid(200, 10) }
	local w = { st = engine:state(), ref = engine:state(), cache = false, ref_cache = false, grid = grids[1], row = false,
		fulls = count_full_writes(Status), marking = false }
	local results = {}

	w.marking = watch_marking(Status)

	local now = 0

	-- A poll of both states.
	local function poll()
		engine:refresh()
		fake:update(now)
		Status.step(w.st, fake, "unit", 3)
		Status.step(w.ref, fake, "unit", 3)
	end

	-- Another writer (a widget writer sharing the states, a test) marks both as shown.
	local function marked_elsewhere()
		Status.mark_shown(w.st)
		Status.mark_shown(w.ref)
	end

	local function case(name, expected, change, after_poll)
		now = now + 0.05
		engine.env.t = now

		if change then
			change()
		end

		poll()

		if after_poll then
			after_poll()
		end

		local rev = engine.revision
		local st = w.st
		local path, problem = "none", "nothing to write"

		if st.dirty or st.applied_revision ~= rev or st.applied_label_row ~= w.row then
			path, problem = write_twins(Layout, Status, w, rev)
		end

		-- What the tested cache's records draw: text and font size, in slot order.
		local drawn = {}

		for j = 1, w.cache and w.cache.n or 0 do
			local s = w.cache.slots[j]

			drawn[j] = tostring(s.txt) .. ":" .. s.fs .. (s.wx and "w" or "")
		end

		results[#results + 1] = { name = name, expected = expected, path = path, problem = problem,
			drawn = table.concat(drawn, " ") }
	end

	local function stagger(left)
		engine.stagger_active, engine.stagger_left = true, left
	end

	-- Bleed's stacks, Phosphor Burn's seconds, Stagger's seconds and Brittleness's percent (centred;
	-- 78%, magenta from 60% on).
	case("the first write", "full", function()
		fake:add("bleed", now, 3)
		fake:add("phosphor_burn", now, 1)

		for _, name in ipairs({ "rending_debuff", "rending_debuff_medium", "saw_rending_debuff",
			"shotgun_special_rending_debuff" }) do
			fake:add(name, now, name == "rending_debuff" and 16 or 1)
		end

		stagger(2.3)
	end)
	case("a text", "texts", function()
		fake:add("bleed", now, 1)
	end)
	case("texts of the same length", "texts", function()
		fake:add("bleed", now, 1)
		stagger(1.3)
	end)
	case("a text of another length", "texts", function()
		fake:add("bleed", now, 6)
	end)
	case("a written state, unchanged", "texts", function()
		w.st.dirty, w.ref.dirty = true, true
	end)
	-- 78% to 94%, then to 100%: magenta all along, so the centred text's font size follows its length
	-- alone.
	case("a centred text of the same colour", "texts", function()
		fake:add("phosphor_rending_debuff", now, 1)
		fake:add("rending_burn_debuff", now, 1)
	end)
	case("a centred text of another length, its font size", "texts", function()
		fake:add("hordes_buff_grenade_explosion_applies_rending_debuff_effect", now, 1)
	end)
	case("a centred text of another length, back", "texts", function()
		fake:remove("hordes_buff_grenade_explosion_applies_rending_debuff_effect")
	end)
	-- To 50%, red.
	case("a colour on the ladder", "full", function()
		for _, name in ipairs({ "saw_rending_debuff", "shotgun_special_rending_debuff", "phosphor_rending_debuff",
			"rending_burn_debuff" }) do
			fake:remove(name)
		end
	end)
	case("a mod colour replaced without a revision", "full", function()
		engine.mod.colors.bleed = { 255, 200, 10, 10 }
	end)
	case("a text emptied", "full", function()
		stagger(nil)
	end)
	case("an empty text filled", "full", function()
		stagger(0.4)
	end)
	case("an entry more", "full", function()
		fake:add("flamer_assault", now, 2)
	end)
	case("an entry less", "full", function()
		fake:remove("flamer_assault", 2)
	end)
	case("the font size setting", "full", function()
		engine:set("debuff_text_font_size", 20)
	end)
	case("the label row", "full", function()
		w.row = true
	end)
	case("a written state on another grid", "full", function()
		w.grid = grids[2]
		w.st.dirty, w.ref.dirty = true, true
	end)
	case("another writer marked the state, a text", "texts", function()
		Status.mark_shown(w.st)
		Status.mark_shown(w.ref)
		fake:add("bleed", now, 1)
	end)
	case("the post-kill hide, then the same entries", "full", function()
		Status.clear(w.st)
		Layout.clear_overhead_cache(w.cache, w.st)
		Status.clear(w.ref)
		Layout.clear_overhead_cache(w.ref_cache, w.ref)
	end)
	case("a text after it", "texts", function()
		fake:add("bleed", now, 1)
	end)
	-- Another writer marked the states while other entries were active, then the cache's entries are
	-- back: the shown baseline is not what the cache's last full write left, so Status.remark_shown
	-- declines. Marked with an entry more (the shown count differs)...
	case("another writer marked an entry more, then the cache's entries", "full", function()
		fake:add("flamer_assault", now, 2)
		poll()
		marked_elsewhere()
		fake:remove("flamer_assault", 2)
	end)
	-- ... and with as many entries, one of them another (an active entry is not shown).
	case("another writer marked as many entries, one of them another, then the cache's entries", "full", function()
		local left = engine.stagger_left

		engine.stagger_active = false
		fake:add("flamer_assault", now, 2)
		poll()
		marked_elsewhere()
		fake:remove("flamer_assault", 2)
		stagger(left)
	end)
	-- Another writer wrote the states on another revision, or with the other label row, and a text
	-- changed: the cache's key still holds, so the text alone is rewritten, and the write records its
	-- revision and row.
	case("another writer wrote the state on another revision, a text", "texts", function()
		marked_elsewhere()
		w.st.applied_revision, w.ref.applied_revision = engine.revision - 1, engine.revision - 1
		fake:add("bleed", now, 1)
	end)
	case("another writer wrote the state with the other label row, a text", "texts", function()
		marked_elsewhere()
		w.st.applied_label_row, w.ref.applied_label_row = not w.row, not w.row
		fake:add("bleed", now, 1)
	end)
	-- Stagger alone without its seconds: an icon without a text, so no record has a text to check it
	-- by. The post-kill hide, and a write with nothing active, empty the cache, and its key with it,
	-- although another writer then marks the same entries shown.
	case("an icon alone", "full", function()
		fake:clear()
		stagger(nil)
	end)
	case("the post-kill hide of an icon alone, then another writer marked it", "full", function()
		Status.clear(w.st)
		Layout.clear_overhead_cache(w.cache, w.st)
		Status.clear(w.ref)
		Layout.clear_overhead_cache(w.ref_cache, w.ref)
	end, function()
		marked_elsewhere()
		w.st.dirty, w.ref.dirty = true, true
	end)
	case("nothing active", "none", function()
		engine.stagger_active = false
	end)
	case("an icon alone again, then another writer marked it", "full", function()
		stagger(nil)
	end, function()
		marked_elsewhere()
		w.st.dirty, w.ref.dirty = true, true
	end)
	-- The largest size: another length changes the size and the box, one digit in the slot's own box at
	-- 24, two in the wide one at 23, and back.
	case("a DoT at the largest size", "full", function()
		engine:set("dot_text_font_size", 24)
		fake:add("bleed", now, 9)
	end)
	case("two digits at the largest size, the wide box", "texts", function()
		fake:add("bleed", now, 1)
	end)
	case("one digit again, the slot's own box", "texts", function()
		fake:remove("bleed", 1)
	end)

	return results
end

-- A malfunction breed's ninth debuff, which gets no slot (Layout.pack_overhead places at most 8
-- debuffs): a gunner with every entry active, 9 debuffs among them, of which the last in the list
-- (Weapon Malfunction) is left out. Besides the twin states written by write_twins, a third state
-- polled alike whose baseline only Status.mark_shown sets, under the writer's condition and with
-- its revision and row, as the writer's own marking did before it presented and marked in one pass:
-- the baseline a write must leave. Each step changes the buffs, polls the three states (the dirty
-- flags compared after the poll) and writes them under the writer's condition. The steps: every
-- entry at once (the ninth debuff was never presented), 200 polls with nothing changed, Stagger off
-- (the ninth debuff gets a slot) and back (its record goes to another entry), then Stagger's
-- seconds (texts only, past the record the ninth debuff no longer holds). Returns { steps = { name,
-- expected, path, problem, left: the active entries the write left to Status.mark_unplaced, nil when
-- it did not run }, active, drawn: the first step's active entries and drawn slots, writes, marks,
-- quiet: the tested state's writes, the marked state's markings and the first difference over the
-- 200 polls, stale: whether the ninth debuff's last record holds another entry before the last step }.
local function ninth_debuff(t, sources)
	local engine, Status, Layout = write_side(t, sources, { stagger = true })
	local fake = engine:fake({ expire = false })
	local gunner = engine.BREEDS.gunner
	local w = { st = Status.new_state(gunner, 0), ref = Status.new_state(gunner, 0), cache = false, ref_cache = false,
		grid = Layout.overhead_grid(120, 6), row = false, fulls = count_full_writes(Status), marking = false }
	local marked = Status.new_state(gunner, 0)

	w.marking = watch_marking(Status)

	local result = { steps = {}, active = 0, drawn = 0, writes = 0, marks = 0, stale = false }
	local writes, marks = 0, 0
	local now = 0

	local function step(change)
		now = now + 0.1
		engine.env.t = now

		if change then
			change()
		end

		engine:refresh()
		fake:update(now)
		Status.step(w.st, fake, "unit", 3)
		Status.step(w.ref, fake, "unit", 3)
		Status.step(marked, fake, "unit", 3)

		local rev, row = engine.revision, w.row
		local path, problem, left = "none", nil, nil

		if w.st.dirty ~= marked.dirty then
			problem = string.format("dirty after the poll: %s vs %s", tostring(w.st.dirty), tostring(marked.dirty))
		end

		if w.st.dirty or w.st.applied_revision ~= rev or w.st.applied_label_row ~= row then
			local twin_problem

			path, twin_problem = write_twins(Layout, Status, w, rev)
			problem = problem or twin_problem
			writes = writes + 1

			left = w.marking.left[w.st]
		end

		if marked.dirty or marked.applied_revision ~= rev or marked.applied_label_row ~= row then
			marked.applied_revision, marked.applied_label_row = rev, row
			Status.mark_shown(marked)
			marks = marks + 1
		end

		return path, problem or baselines_differ(w.st, marked, Status.COUNT), left
	end

	local function case(name, expected, change)
		local path, problem, left = step(change)

		result.steps[#result.steps + 1] = { name = name, expected = expected, path = path, problem = problem, left = left }
	end

	case("every entry at once, the ninth debuff without a slot", "full", function()
		for _, name in ipairs(engine.fixture.names) do
			fake:add(name, now, 2)
		end

		engine.stagger_active, engine.stagger_left = true, 2.5
	end)
	result.active, result.drawn = w.st.n, w.cache and w.cache.n or 0
	writes, marks = 0, 0

	for _ = 1, 200 do
		local _, problem = step()

		result.quiet = result.quiet or problem
	end

	result.writes, result.marks = writes, marks

	case("Stagger off: the ninth debuff gets a slot", "full", function()
		engine.stagger_active = false
	end)
	case("Stagger back: the ninth debuff without a slot again", "full", function()
		engine.stagger_active = true
	end)

	local weapon_malfunction = 0

	for i = 1, Status.COUNT do
		if Status.IDS[i] == "weapon_malfunction" then
			weapon_malfunction = i
		end
	end

	local j = w.cache.at[weapon_malfunction]
	local holder = j and j > 0 and j <= w.cache.n and w.cache.slots[j]

	result.stale = holder and holder.e ~= weapon_malfunction or false

	case("Stagger's seconds, past the ninth debuff's last record, now another entry's", "texts", function()
		engine.stagger_left = 1.3
	end)

	return result
end

-- Layout.write_overhead with the setting Warn before effects end on, one change at a time as in
-- write_cases: which records hold a warning, and from when, after each poll and write. Phosphor Burn and
-- Skullcrusher are icons alone (Icon only), so their warning is all that ever changes on them; Bleed and
-- Thunderstrike have stacks. 2 s and less warn, which set_progress brings on: Skullcrusher and
-- Thunderstrike last 5 s, Phosphor Burn 20 s and a tick of 0.55 s. The cases are 0.1 s apart. Returns
-- write_cases' results, each with `warns`: the records with a warning as "id@start", in slot order (the
-- debuffs' row first).
local function warning_cases(t, sources)
	local engine, Status, Layout = write_side(t, sources, { expiry_warning = true, phosphor_burn_display = "icon_only",
		skullcrusher_display = "icon_only", thunderstrike_display = "stacks", empyric_shock_display = "stacks" })
	local fake = engine:fake({ expire = false })
	local w = { st = engine:state(), ref = engine:state(), cache = false, ref_cache = false,
		grid = Layout.overhead_grid(120, 6), row = false, fulls = count_full_writes(Status), marking = false }
	local SKULLCRUSHER, THUNDERSTRIKE = "increase_damage_received_while_staggered", "increase_impact_received_while_staggered"
	local results = {}
	local now = 0

	w.marking = watch_marking(Status)

	local function case(name, expected, warns, change)
		now = now + 0.1
		engine.env.t = now

		if change then
			change()
		end

		engine:refresh()
		fake:update(now)
		poll_warned(Status, w.st, fake, 3, now)
		poll_warned(Status, w.ref, fake, 3, now)

		local rev, st = engine.revision, w.st
		local path, problem = "none", nil

		if st.dirty or st.applied_revision ~= rev or st.applied_label_row ~= w.row then
			path, problem = write_twins(Layout, Status, w, rev)
		end

		local shown, drawn = {}, {}

		for j = 1, w.cache and w.cache.n or 0 do
			local s = w.cache.slots[j]

			drawn[j] = Status.IDS[s.e] .. ":" .. tostring(s.txt)

			if s.warn then
				shown[#shown + 1] = string.format("%s@%.1f", Status.IDS[s.e], s.warn)
			end
		end

		results[#results + 1] = { name = name, expected = expected, path = path, problem = problem,
			warns = table.concat(shown, " "), expected_warns = warns, drawn = table.concat(drawn, " ") }
	end

	-- `seconds` of a buff's `duration` left.
	local function left(name, seconds, duration)
		fake:set_progress(name, seconds / duration, now)
	end

	case("the first write", "full", "", function()
		fake:add("bleed", now, 3)
		fake:add("phosphor_burn", now, 1)
		fake:add(SKULLCRUSHER, now, 8)
		fake:add(THUNDERSTRIKE, now, 3)
	end)
	case("an icon alone about to end", "texts", "skullcrusher@0.2", function()
		left(SKULLCRUSHER, 1.9, 5)
	end)
	case("nothing changed", "none", "skullcrusher@0.2")
	case("a text beside it", "texts", "skullcrusher@0.2", function()
		fake:add("bleed", now, 1)
	end)
	case("renewed at its maximum, only its warning changes", "texts", "", function()
		fake:add(SKULLCRUSHER, now, 1)
	end)
	case("two icons alone about to end", "texts", "skullcrusher@0.6 phosphor_burn@0.6", function()
		left(SKULLCRUSHER, 1.9, 5)
		left("phosphor_burn", 1.4, 20)
	end)
	case("one of the two renewed", "texts", "skullcrusher@0.6", function()
		fake:add("phosphor_burn", now, 1)
	end)
	-- The texts-only path visits the DoTs first: it has written Phosphor Burn's warning when
	-- Thunderstrike's colour sends it to the full write.
	case("a warning, then a colour further on", "full", "skullcrusher@0.6 phosphor_burn@0.8", function()
		left("phosphor_burn", 1.4, 20)
		fake:add(THUNDERSTRIKE, now, 5)
	end)
	case("a warning's end, then a colour further on", "full", "skullcrusher@0.6", function()
		fake:add("phosphor_burn", now, 1)
		fake:remove(THUNDERSTRIKE, 5)
	end)
	case("a DoT more: other records", "full", "skullcrusher@0.6", function()
		fake:add("flamer_assault", now, 2)
	end)
	case("the label row", "full", "skullcrusher@0.6", function()
		w.row = true
	end)
	case("a number about to end", "texts", "skullcrusher@0.6 thunderstrike@1.2", function()
		left(THUNDERSTRIKE, 1.9, 5)
	end)
	case("its record taken by another effect", "full", "thunderstrike@1.2", function()
		fake:remove(SKULLCRUSHER, 9)
		fake:add("psyker_force_staff_quick_attack_debuff", now, 2)
	end)
	case("the setting off", "full", "", function()
		engine:set("expiry_warning", false)
	end)
	case("the setting off, a text", "texts", "", function()
		fake:add("bleed", now, 1)
	end)
	case("the setting on again", "full", "thunderstrike@1.6", function()
		engine:set("expiry_warning", true)
	end)
	case("nothing active", "none", "", function()
		fake:clear()
	end)
	case("an effect again", "full", "", function()
		fake:add(THUNDERSTRIKE, now, 3)
	end)

	return results
end

-- What is wrong with the results of write_cases or warning_cases: the names of the cases with another path,
-- warning or content than they must have.
local function wrong_cases(results)
	local names = {}

	for _, r in ipairs(results) do
		if r.problem or r.path ~= r.expected or r.warns ~= r.expected_warns then
			names[#names + 1] = r.name
		end
	end

	return names
end

-- Random sequences on four enemies, each with twin states polled from the same buffs and written by
-- write_twins whenever the writer's condition holds or after another writer marked both: buffs
-- added (now and then many stacks, so centred percents reach four characters), removed and their
-- progress set; the display, font, colour and numbers-only settings, the warning before effects end and
-- Stagger; the peer; the label row, the grid and the categories shown; post-kill hides, releases and
-- reuse; mod colours replaced without a revision. Returns the first difference (nil for none), then the
-- counts of the tested caches' texts-only and full writes, of their texts-only writes in which a text
-- changed length, and of those after a poll that turned the state's first warning on or its last off.
local function write_fuzz(t, sources, seed, steps)
	local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local engine, Status, Layout = write_side(t, sources, { phosphor_burn_display = "time", expiry_warning = true })
	local rnd = lcg(seed)
	local names = engine.fixture.names
	local fulls = count_full_writes(Status)
	local marking = watch_marking(Status)
	local grids = { Layout.overhead_grid(120, 6), Layout.overhead_grid(200, 10) }
	local choices = { { "dot_numbers_only", { true, false } }, { "dot_text_font_size", { 10, 14, 24 } },
		{ "debuff_text_font_size", { 10, 14, 24 } }, { "stagger", { true, false } },
		{ "expiry_warning", { true, true, false } }, { "expiry_warning_seconds", { 2, 3, 4 } } }

	for _, d in ipairs(Settings.describe(Settings.load(t.Env))) do
		if d.options and (d.id:find("_display$") or d.id:find("_color_option$")) then
			choices[#choices + 1] = { d.id, d.options }
		end
	end

	local breeds = { Parity.BREEDS.executor, Parity.BREEDS.gunner, Parity.BREEDS.poxwalker, Parity.BREEDS.crusher }
	local peers = { false, "host", "client" }
	local enemies = {}
	local texts, full, lengths, warnings = 0, 0, 0, 0
	local now = 0

	for k = 1, 4 do
		local game = k % 2 == 0
		-- Mostly its own few buffs, so that most changes are of stacks and seconds, not of entries.
		local own = {}

		for j = 1, 8 do
			own[j] = names[1 + rnd(#names)]
		end

		enemies[k] = { fake = engine:fake({ timing = game and "game" or nil, expire = game or k == 1 }), game = game,
			st = Status.new_state(breeds[k], 0), ref = Status.new_state(breeds[k], 0), cache = false, ref_cache = false,
			grid = grids[1], row = false, combo = 3, fulls = fulls, marking = marking, own = own }
	end

	local function pick(w)
		if rnd(10) == 0 then
			return names[1 + rnd(#names)]
		end

		return w.own[1 + rnd(#w.own)]
	end

	for step = 1, steps do
		now = now + (1 + rnd(12)) / 100

		local roll = rnd(200)

		if roll < 3 then
			local choice = choices[1 + rnd(#choices)]

			engine:set(choice[1], choice[2][1 + rnd(#choice[2])])
		elseif roll < 4 then
			Status.set_peer(peers[1 + rnd(#peers)] or nil)
		elseif roll < 24 then
			engine.stagger_active = rnd(3) == 0
			engine.stagger_left = engine.stagger_active and rnd(3) > 0 and (rnd(30) + 1) / 10 or nil
		end

		engine.env.t = now
		engine:refresh()

		for k = 1, #enemies do
			local w = enemies[k]
			local r = rnd(100)

			if r < 22 then
				w.fake:add(pick(w), now, 1 + rnd(4))
			elseif r < 25 then
				w.fake:add(pick(w), now, 8 + rnd(16))
			elseif r < 33 then
				w.fake:remove(pick(w), 1 + rnd(3))
			elseif r < 43 and not w.game then
				local name = pick(w)

				if w.fake:instance(name) then
					w.fake:set_progress(name, rnd(101) / 100, now)
				end
			elseif r < 45 then
				w.row = not w.row
			elseif r < 46 then
				w.grid = w.grid == grids[1] and grids[2] or grids[1]
			elseif r < 48 then
				w.combo = rnd(4)
			elseif r < 49 then
				Status.clear(w.st)
				Layout.clear_overhead_cache(w.cache, w.st)
				Status.clear(w.ref)
				Layout.clear_overhead_cache(w.ref_cache, w.ref)
			elseif r < 50 then
				-- A release, and the state reused for another breed.
				Layout.clear_overhead_cache(w.cache, nil)
				Layout.clear_overhead_cache(w.ref_cache, nil)

				local breed = breeds[1 + rnd(#breeds)]

				Status.reset_state(w.st, breed, 0)
				Status.reset_state(w.ref, breed, 0)
			elseif r < 51 then
				w.fake:clear()
			elseif r < 53 then
				-- Another writer marks the state (a widget writer sharing it, a test).
				Status.mark_shown(w.st)
				Status.mark_shown(w.ref)
			elseif r < 54 then
				-- A mod colour replaced without a settings revision.
				local colors, keys = engine.mod.colors, {}

				for key in pairs(colors) do
					keys[#keys + 1] = key
				end

				table.sort(keys)
				colors[keys[1 + rnd(#keys)]] = { 255, rnd(256), rnd(256), rnd(256) }
			end

			w.fake:update(now)

			local warned = w.st.warned

			if rnd(10) < 8 and poll_warned(Status, w.st, w.fake, w.combo, now) ~=
				poll_warned(Status, w.ref, w.fake, w.combo, now) then
				return string.format("seed %d step %d enemy %d: the polls' results", seed, step, k), texts, full, lengths,
					warnings
			end

			local rev, st = engine.revision, w.st
			-- A widget writer sharing the state wrote it after the poll (parity.lua --grid's order): the
			-- cache is written anyway.
			local forced = rnd(100) < 4

			if forced then
				Status.mark_shown(st)
				Status.mark_shown(w.ref)
			end

			local problem

			if forced or st.dirty or st.applied_revision ~= rev or st.applied_label_row ~= w.row then
				local gl = w.cache and w.cache.gl
				local path

				path, problem = write_twins(Layout, Status, w, rev)

				if path == "texts" then
					texts = texts + 1

					if gl ~= w.cache.gl then
						lengths = lengths + 1
					end

					if st.warned ~= warned then
						warnings = warnings + 1
					end
				elseif path == "full" then
					full = full + 1
				end
			else
				problem = baselines_differ(st, w.ref, Status.COUNT)
			end

			if problem then
				return string.format("seed %d step %d enemy %d: %s", seed, step, k, problem), texts, full, lengths, warnings
			end
		end
	end

	return nil, texts, full, lengths, warnings
end

-- A planted defect for write_side: the file at `path` (the layout or the status engine) with `find`
-- (once in it) replaced. Returns the sources.
local function planted(t, path, find, replace)
	local file = assert(io.open(t.root .. path, "rb"))
	local text = file:read("*a"):gsub("\r\n", "\n")

	file:close()

	local first, last = text:find(find, 1, true)

	t.ok(first and not text:find(find, last + 1, true), "the planted defect's text occurs once: " .. find)

	return { [path] = text:sub(1, first - 1) .. replace .. text:sub(last + 1) }
end

-- The planted defects of the texts-only rewrite the write tests must catch.
local WRITE_DEFECTS = {
	{ "no colour check", "if shown_color[i] ~= s.col then\n\t\t\t\t\t\tbreak\n\t\t\t\t\telseif old then", "if old then" },
	{ "no font size update", "\t\t\t\t\t\t\t\ts.fs = p.font_size\n", "" },
	{ "no box update", "\t\t\t\t\t\t\t\ts.wx = p.wide and (p.centered and s.x or s.x - WIDE_SHIFT) or false\n", "" },
	{ "no warning update", "\t\t\t\t\ts.warn = warn[i]\n\n", "" },
	{ "the warnings left out of the full write", "i, p.color, warn[i]", "i, p.color, false" },
}

-- The planted defects of the texts-only rewrite's guards and of the full write's marking that only
-- the cases which need them catch (write_cases' and ninth_debuff's): each guard is planted alone.
local GUARD_DEFECTS = {
	{ "the record lookup without its entry check", LAYOUT_PATH, "if s and j <= m and s.e == i then",
		"if s and j <= m then" },
	{ "clear_overhead_cache keeping the key", LAYOUT_PATH,
		"cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0\n\t\tcache.cn = 0\n\tend\n\n\tif state then",
		"cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0\n\tend\n\n\tif state then" },
	{ "a write with nothing active keeping the key", LAYOUT_PATH,
		"cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0\n\t\t\tcache.cn = 0\n",
		"cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0\n" },
	{ "the texts-only rewrite not recording its revision and row", LAYOUT_PATH,
		"cache.gl = gl\n\t\t\t\t\tstate.applied_revision, state.applied_label_row = revision, label_row\n",
		"cache.gl = gl\n" },
	{ "Status.remark_shown without its count check", STATUS_PATH,
		"\tif n ~= st.shown_n then\n\t\treturn false\n\tend\n\n\tlocal shown_on, shown_text, shown_color, list",
		"\tlocal shown_on, shown_text, shown_color, list" },
	{ "Status.remark_shown without its shown check", STATUS_PATH,
		"\t\tif not shown_on[i] then\n\t\t\treturn false\n\t\tend\n\n\t\tshown_text[i] = text_of(st, i)",
		"\t\tshown_text[i] = text_of(st, i)" },
	{ "Status.mark_unplaced marking no unplaced entry", STATUS_PATH,
		"\t\tif not shown_on[i] then\n\t\t\tshown_on[i] = true\n", "\t\tif false then\n\t\t\tshown_on[i] = true\n" },
	{ "Status.mark_unplaced without the unplaced entries' texts", STATUS_PATH,
		"\t\t\tshown_on[i] = true\n\t\t\tst.shown_text[i] = text_of(st, i)\n", "\t\t\tshown_on[i] = true\n" },
	{ "Status.present_marked not marking the entries it presents", STATUS_PATH,
		"\tst.shown_on[i] = true\n\tst.shown_text[i] = p.text\n", "\tst.shown_text[i] = p.text\n" },
}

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

		-- The registry against the slots, through the core's engine and layout. A row of every
		-- indicator, above the name or nearest the bar, takes slots 1 to COUNT: the boss writer keeps the
		-- bar's left end from a widget's first write, so slot 1 may hold an indicator. The DoTs, which the
		-- row farther from a boss bar holds from slot 1, end before the row nearest it starts: at slot 9
		-- (COLS DoTs at most), or at 17 minus the debuffs, past the DoTs while COUNT is at most SLOTS. And
		-- they fit the narrowest bar a two-row widget has (228) at full size, so the writer never scales
		-- that row.
		local _, _, Status, MarkerLayout = load_marker(t)
		local dots = 0

		for i = 1, Status.COUNT do
			dots = dots + (Status.IS_DOT[i] and 1 or 0)
		end

		t.ok(Status.COUNT <= MarkerLayout.SLOTS, "a row of every indicator from slot 1: " .. Status.COUNT)
		t.ok(dots <= MarkerLayout.COLS, "the DoTs fit the row farther from the bar: " .. dots)
		t.ok(MarkerLayout.boss_row_scale(dots, 228) == 1, "the DoTs at full size over 228: " .. dots)
		-- The stand-ins of these tests have the registry's shape.
		t.eq(Status.COUNT, ENTRIES, "the entries")
		t.eq(dots, DOTS, "the DoTs")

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

		-- The core's: the lift puts the row nearest a top bar 2 above a captain's Toughness bar.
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

		local sizes = { { 120, 6 }, { 60, 6 }, { 200, 10 }, { 121.5, 7 } }

		-- healthbar_width_scale: every whole percent, the slider's steps among them.
		for percent = 50, 150 do
			sizes[#sizes + 1] = { 120 * percent / 100, 6 }
		end

		for _, size in ipairs(sizes) do
			local grid = Layout.overhead_grid(size[1], size[2])
			local x, y, y_label = oracle_overhead(size[1], size[2])

			t.eq(x[1] - 12.5, -size[1] / 2, "the first slot starts at the bar's left end")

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

		-- ddf28d8 left out the ninth debuff in two rows (2^7 masks) and every indicator past 8 in one
		-- (the sum of C(16, n) for n = 9 to 16).
		t.eq(dropped[false], 128, "two-row masks beyond ddf28d8's slots")
		t.eq(dropped[true], 26333, "one-row masks beyond ddf28d8's slots")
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

		-- A stand-in status engine: what each id shows follows from the id alone.
		Layout.init({ status = stand_in_status(ENTRIES, DOTS) })

		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS

		-- A widget as the definition builds it, over a bar `width` wide centred at `centre`.
		local function widget_for(width, centre)
			return stand_in_boss_widget(Layout, width, centre)
		end

		-- d DoTs (ids 1..d) and b debuffs (ids DOTS + 1..DOTS + b), always due a write.
		local function state(d, b, st)
			return stand_in_state(DOTS, d, b, st)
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

							-- The slot Layout.pulse_boss finds the entry's icon in.
							if id then
								t.eq(st.warn_slot[id], slot, label .. ": the slot kept for " .. id)
							end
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
								local font = stand_in_font(id)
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

						-- The bar's left end, kept from the widget's first write: the definition's slot 1 x, where
						-- slot 1 also is while it is empty.
						t.ok(same_number(content.healthbars_left_x, x1), label .. ": the bar's left end kept: " ..
							tostring(content.healthbars_left_x))

						if not m.slot_of[1] then
							t.ok(same_number(style[icon_ids[1]].offset[1], x1), label .. ": slot 1, empty, at the definition's x")
						end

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

		t.eq(writes, 1600, "writes: 5 bars, 4 row keys, 0-7 DoTs and 0-9 debuffs")
		t.ok(shrunk > 300, "shrunk rows: " .. shrunk)
		t.eq(Layout.counters.boss_shrinks - shrinks_before, shrunk, "the writer's count of shrunk rows")
	end },

	-- The boss writer keeps the bar's left end from a widget's first write (content.healthbars_left_x),
	-- so a row may start at slot 1 (increment 13). That must draw the picture of the rule before it, which
	-- read slot 1 at every write and kept it unmoved (old_boss_rule). With 16 kinds, as the registry
	-- with Sanctification: 7 DoTs and 9 debuffs, from a stand-in engine.
	{ "the kept left end draws the old rule's boss picture for every row shape, row key and width, and again the same", function(t)
		local Layout = load_layout(t)
		local entries, dots = 16, 7
		local status = stand_in_status(entries, dots)

		Layout.init({ status = status })

		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
		local reference = { entries = {}, slots = {} }
		local st, slot_of = {}, {}
		local writes, shrunk, above_shrunk, sixteen_shrunk, slot_1_moved = 0, 0, 0, 0, 0

		-- Each bar: its width, its centre, and its content's width (nil: the bar's; false: none, the
		-- writer's default 228 without the name rule).
		for _, bar in ipairs({ { 640, 0 }, { 305, -167.5 }, { 305, 167.5 }, { 228, 38.5 }, { 54, 0 },
			{ 305, 0, false } }) do
			local width, centre, row_width = bar[1], bar[2], bar[3]
			local x1 = Layout.boss_grid(width, centre).x[1]

			if row_width == nil then
				row_width = width
			end

			for d = 0, dots do
				for b = 0, entries - dots do
					-- Every row key: two rows, one row by the bar, the lifted two rows, a name the rows always
					-- clear and one they always reach, and the two rows' own edge (kept) and half a unit less
					-- (above the name).
					local rows = { false, true, Layout.ROW_LIFT, 1e9, -1e9 }
					local edge = b > 0 and name_edge(d, b, x1) or name_edge(0, d, x1)

					if edge then
						rows[6], rows[7] = edge, edge - 0.5
					end

					for _, row in ipairs(rows) do
						local label = string.format("bar %d at %s (row width %s), row %s, %d DoTs and %d debuffs", width,
							centre, tostring(row_width), tostring(row), d, b)
						local widget = stand_in_boss_widget(Layout, width, centre, row_width)
						local content, style = widget.content, widget.style

						stand_in_state(dots, d, b, st)

						local placed = Layout.apply_boss(widget, st, row, 1)
						local count, above = old_boss_rule(Layout, st.list, st.n, status.IS_DOT, row, row_width or nil, x1,
							reference)

						writes = writes + 1
						t.eq(placed, count, label .. ": placements")
						t.ok(same_number(content.healthbars_left_x, x1), label .. ": the bar's left end kept: " ..
							tostring(content.healthbars_left_x))

						-- The slot of each placed id, and every other slot empty.
						local occupied = 0

						for id = 1, entries do
							slot_of[id] = nil
						end

						for slot = 1, 16 do
							local icon = content[icon_ids[slot]]

							if icon ~= nil then
								occupied = occupied + 1
								slot_of[tonumber(icon:match("^icon_(%d+)$"))] = slot
							end
						end

						t.eq(occupied, placed, label .. ": occupied slots")

						-- Each placement, in placement order, where the old rule put it, as large, with its font
						-- scaled as there: bit for bit.
						local row_shrunk = false

						for k = 1, placed do
							local r, id = reference[k], reference.entries[k]
							local slot = slot_of[id]
							local where = string.format("%s, placement %d (id %d) in slot %s, the old rule's %d", label, k, id,
								tostring(slot), r.slot)

							row_shrunk = row_shrunk or r.size ~= 25
							t.ok(slot, where .. ": placed")

							for _, s in ipairs({ style[icon_ids[slot]], style[text_ids[slot]] }) do
								t.ok(same_number(s.offset[1], r.x) and same_number(s.offset[2], r.y) and
									same_number(s.size[1], r.size) and same_number(s.size[2], r.size),
									string.format("%s: at %s, %s size %s; the old rule's %s, %s, %s", where, s.offset[1], s.offset[2],
										s.size[1], r.x, r.y, r.size))
							end

							t.ok(same_number(style[text_ids[slot]].font_size, stand_in_font(id) * r.f),
								string.format("%s: font %s, the old rule's %s x %s", where, style[text_ids[slot]].font_size,
									stand_in_font(id), r.f))
						end

						if row_shrunk then
							shrunk = shrunk + 1
							above_shrunk = above_shrunk + (above and 1 or 0)
							sixteen_shrunk = sixteen_shrunk + (placed == 16 and 1 or 0)
						end

						if content[icon_ids[1]] ~= nil and not same_number(style[icon_ids[1]].offset[1], x1) then
							slot_1_moved = slot_1_moved + 1
						end

						-- Written again: the same, slot for slot, bit for bit.
						local first = copy_boss_widget(widget)

						Layout.apply_boss(widget, stand_in_state(dots, d, b, st), row, 1)

						local differs = boss_write_differs(Layout, first, widget)

						t.ok(not differs, label .. ": written again, " .. tostring(differs))
					end
				end
			end
		end

		-- 80 shapes on 6 bars: 5 row keys each, and the edge and half a unit less for all but no
		-- indicators. The writes with a shrunk row, those above the name and those of 16; and those
		-- that moved slot 1: the shrunk rows above the name and the one rows of 16 by the bar on the
		-- five bars narrower than 460.
		t.eq(writes, 6 * (80 * 5 + 79 * 2), "writes")
		t.eq(shrunk, 816, "shrunk rows")
		t.eq(above_shrunk, 304, "shrunk rows above the name")
		t.eq(sixteen_shrunk, 27, "shrunk rows of 16")
		t.eq(slot_1_moved, 304 + 5, "writes that moved slot 1")
	end },

	-- A row of 16 starts at slot 1, by the bar (the row nearest it ends at slot 16) and above the name,
	-- where the writer once started a shrunk row at slot 2 and so needed a 17th slot. The writer keeps
	-- the bar's left end from its first write, so the second write, which reads it, is the same.
	{ "a row of 16 from slot 1, by the bar and above the name: from the bar's left end, written again the same", function(t)
		local Layout = load_layout(t)

		-- 7 DoTs and 9 debuffs, as the registry with Sanctification.
		Layout.init({ status = stand_in_status(16, 7) })

		local icon_ids, text_ids = Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS
		local st = {}

		-- Row key, bar width, the row's y: one row by the bar on 305, 228 (bars 3-6 off the centre
		-- anchor, Recolor's lower lines) and 640; above the name on a 305 bar (a double bar in the
		-- fallback) and 640.
		for _, case in ipairs({ { true, 305, -32 }, { true, 228, -32 }, { true, 640, -32 }, { -1e9, 305, -77 },
			{ -1e9, 640, -77 } }) do
			local row, width, y = case[1], case[2], case[3]
			local widget, grid = stand_in_boss_widget(Layout, width, 0)
			local content, style = widget.content, widget.style
			local x1, left = grid.x[1], grid.x[1] - 12.5
			local f = Layout.boss_row_scale(16, width)
			local label = string.format("16 on %d, row %s", width, tostring(row))

			t.eq(content.healthbars_left_x, nil, label .. ": no left end before the first write")
			t.eq(Layout.apply_boss(widget, stand_in_state(7, 7, 9, st), row, 1), 16, label)
			t.eq(content.healthbars_left_x, x1, label .. ": the bar's left end, the definition's slot 1")

			for slot = 1, 16 do
				local id = st.list[slot]
				local where = label .. ", slot " .. slot
				local text_style = style[text_ids[slot]]

				t.eq(content[icon_ids[slot]], "icon_" .. id, where)

				for _, s in ipairs({ style[icon_ids[slot]], text_style }) do
					if f == 1 then
						t.ok(same_number(s.offset[1], x1 + 29 * (slot - 1)) and s.offset[2] == y and s.size[1] == 25 and
							s.size[2] == 25, string.format("%s: at %s, %s size %s", where, s.offset[1], s.offset[2], s.size[1]))
					else
						t.ok(math.abs(s.offset[1] - (left + (29 * (slot - 1) + 12.5) * f)) < 1e-9 and s.offset[2] == y and
							math.abs(s.size[1] - 25 * f) < 1e-12 and math.abs(s.size[2] - 25 * f) < 1e-12,
							string.format("%s: at %s, %s size %s", where, s.offset[1], s.offset[2], s.size[1]))
					end
				end

				t.ok(math.abs(text_style.font_size - stand_in_font(id) * f) < 1e-12,
					string.format("%s: font %s, expected %s x %s", where, text_style.font_size, stand_in_font(id), f))
			end

			-- Shrunk, the row spans the bar: slot 1 from its left end, slot 16 to its right end.
			if f ~= 1 then
				local s1, s16 = style[icon_ids[1]], style[icon_ids[16]]

				t.ok(math.abs(s1.offset[1] - s1.size[1] / 2 - left) < 1e-9, label .. ": slot 1 from the left end")
				t.ok(math.abs(s16.offset[1] + s16.size[1] / 2 - (left + width)) < 1e-9, label .. ": slot 16 to the right end")
			end

			-- Written again: the same, slot for slot, bit for bit.
			local first = copy_boss_widget(widget)

			t.eq(Layout.apply_boss(widget, stand_in_state(7, 7, 9, st), row, 1), 16, label .. ", again")

			local differs = boss_write_differs(Layout, first, widget)

			t.ok(not differs, label .. ", written again: " .. tostring(differs))

			-- Then one DoT and one debuff: every slot where a fresh widget's first write of them puts it,
			-- slot 1 at the definition's x again.
			local fresh = stand_in_boss_widget(Layout, width, 0)

			Layout.apply_boss(widget, stand_in_state(7, 1, 1, st), row, 1)
			Layout.apply_boss(fresh, stand_in_state(7, 1, 1, {}), row, 1)
			differs = boss_write_differs(Layout, fresh, widget)
			t.ok(not differs, label .. ", then two: " .. tostring(differs))
			t.ok(same_number(style[icon_ids[1]].offset[1], x1), label .. ": slot 1 back at the definition's x")
		end

		-- The two rows of 7 and 9: the DoTs over the bar in slots 1-7 at the definition's numbers, the 9
		-- debuffs by it from slot 8, at full size on 305 and shrunk on 228 (228 / 257); nothing empty.
		for _, width in ipairs({ 305, 228 }) do
			local widget, grid = stand_in_boss_widget(Layout, width, 0)
			local style = widget.style
			local f = Layout.boss_row_scale(9, width)
			local label = "7 and 9 on " .. width

			t.eq(Layout.apply_boss(widget, stand_in_state(7, 7, 9, st), false, 1), 16, label)
			t.eq(widget.content.healthbars_left_x, grid.x[1], label .. ": the bar's left end")

			for slot = 1, 16 do
				local s = style[icon_ids[slot]]
				local where = label .. ", slot " .. slot

				t.eq(widget.content[icon_ids[slot]], "icon_" .. st.list[slot], where)

				if slot <= 7 then
					t.ok(same_number(s.offset[1], grid.x[slot]) and s.offset[2] == -61 and s.size[1] == 25, where)
				elseif f == 1 then
					t.ok(same_number(s.offset[1], grid.x[1] + 29 * (slot - 8)) and s.offset[2] == -32 and s.size[1] == 25,
						where)
				else
					t.ok(math.abs(s.offset[1] - (grid.x[1] - 12.5 + (29 * (slot - 8) + 12.5) * f)) < 1e-9 and
						s.offset[2] == -32 and math.abs(s.size[1] - 25 * f) < 1e-12, where)
				end
			end
		end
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
		-- reach the row nearest the bar) and 16 in all (the registry, test "ids, sizes and layers"). Then
		-- each count of DoTs over nine debuffs, the row nearest the bar from slot 8.
		local shapes = {}

		for k = 1, 9 do
			for _, shape in ipairs({ { k, 0 }, { 0, k }, { k, k - 1 }, { k - 1, k }, { k, k } }) do
				if shape[1] <= 8 and shape[1] + shape[2] <= ENTRIES then
					shapes[#shapes + 1] = shape
				end
			end
		end

		for d = 1, DOTS do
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

		t.eq(#shapes, 48, "the shapes")

		-- Nothing placed: the two rows, empty, wherever the name is.
		t.eq(Layout.boss_name_mode(out_slot, 0, 0, -307.5, -1e9), false)

		-- Seven DoTs and nine debuffs, more than any boss shows: above the name, slots 1-16, none left out.
		local placed = rows(7, 9)

		t.eq(placed, 16)
		t.eq(Layout.boss_name_mode(out_slot, placed, 7, -307.5, -1e9), true)

		for p = 1, 16 do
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
		local env, template, Status, Layout = load_marker(t, FROZEN_PATH)

		-- What Layout.write_overhead put into the cache against what apply_overhead wrote into the widget.
		local overhead_cache_differs = dofile(t.root .. "tests/Healthbars/support/overhead_cache.lua").differs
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
		local env, template, Status, Layout = load_marker(t, FROZEN_PATH)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates })
		local grid = Layout.overhead_grid(120, 6)
		local state = Status.new_state(Parity.BREEDS.gunner, 0)
		local cache = Layout.new_overhead_cache()

		-- Every fixture buff at once: the 7 DoTs and 8 debuffs, a ninth debuff without a slot.
		for _, name in ipairs(fixture.names) do
			fake:add(name, 0, 3)
		end

		fake:update(0)
		Status.refresh(template.get_settings_revision(), false)
		Status.step(state, fake, "enemy", 3)
		t.ok(state.n > 9, "active entries: " .. state.n)

		local first = Layout.write_overhead(cache, state, grid, false, 1)

		t.ok(first >= 9 and cache.made == first and cache.made <= 15, "slot records: " .. cache.made)
		t.ok(cache.slots[first].slot > 8, "a DoT in the second row comes last")

		-- Texts only, as a countdown's seconds change them: the same revision and row, Bleed's stacks set
		-- in the state to 12 (another length), 3 and 4 (the same length), their texts made once before.
		local bleed, fulls, unmark = nil, 0, Status.unmark

		for i = 1, Status.COUNT do
			if Status.IDS[i] == "bleed" then
				bleed = i
			end
		end

		Status.unmark = function(st)
			fulls = fulls + 1

			return unmark(st)
		end

		local function texts_only(count, label_row, revision)
			for r = 1, count do
				state.stacks[bleed] = r % 3 == 0 and 12 or r % 3 == 1 and 3 or 4
				state.dirty = true
				Layout.write_overhead(cache, state, grid, label_row, revision)
			end
		end

		texts_only(3, false, 1)
		t.eq(fulls, 0, "texts-only rewrites")
		collectgarbage("stop")

		local before = collectgarbage("count")

		for i = 1, 1000 do
			Layout.write_overhead(cache, state, grid, i % 2 == 0, i)
		end

		texts_only(1000, true, 1000)

		local full_writes = fulls

		Status.unmark = unmark
		Status.clear(state)
		Layout.write_overhead(cache, state, grid, false, 0)
		Layout.clear_overhead_cache(cache, state)

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "KB allocated")
		-- A full write per revision and row but the first, which has the earlier rewrites' (texts only).
		t.eq(full_writes, 999, "full writes, then texts only")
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

	{ "Layout.write_overhead rewrites only the texts that changed while nothing else did, else writes in full",
		function(t)
		local results = write_cases(t)
		local by_name = {}

		t.eq(#results, 31, "cases")

		for _, r in ipairs(results) do
			by_name[r.name] = r
			t.eq(r.problem, nil, r.name .. ": the cache and the state against a full write")
			t.eq(r.path, r.expected, r.name .. ": the path")
		end

		-- Brittleness's centred percent, its font size from its length (11, 9 from four characters).
		t.ok(by_name["a centred text of the same colour"].drawn:find("94%:11", 1, true),
			by_name["a centred text of the same colour"].drawn)
		t.ok(by_name["a centred text of another length, its font size"].drawn:find("100%:9", 1, true),
			by_name["a centred text of another length, its font size"].drawn)
		t.ok(by_name["a centred text of another length, back"].drawn:find("94%:11", 1, true),
			by_name["a centred text of another length, back"].drawn)
		-- Stagger's record (slot 1) keeps its icon without a text, then draws one again.
		t.ok(by_name["a text emptied"].drawn:find("^false:"), by_name["a text emptied"].drawn)
		t.ok(by_name["an empty text filled"].drawn:find("^1:"), by_name["an empty text filled"].drawn)
		-- The size and the box follow the length in a texts-only write too.
		t.ok(by_name["a DoT at the largest size"].drawn:find("9:24$"), by_name["a DoT at the largest size"].drawn)
		t.ok(by_name["two digits at the largest size, the wide box"].drawn:find("10:23w$"),
			by_name["two digits at the largest size, the wide box"].drawn)
		t.ok(by_name["one digit again, the slot's own box"].drawn:find("9:24$"),
			by_name["one digit again, the slot's own box"].drawn)
	end },

	{ "Layout.write_overhead's texts-only rewrites leave its cache and state as its full write does (random sequences)",
		function(t)
		local texts, full, lengths, warnings = 0, 0, 0, 0

		for seed = 1, 3 do
			local problem, a, b, c, d = write_fuzz(t, nil, seed * 977, 2000)

			t.eq(problem, nil, "seed " .. seed)
			texts, full, lengths, warnings = texts + a, full + b, lengths + c, warnings + d
		end

		t.ok(texts > 1000 and full > 2000 and lengths > 100 and warnings > 50, string.format(
			"texts-only writes %d (a text of another length in %d, the warnings on or off in %d), full writes %d", texts,
			lengths, warnings, full))
	end },

	{ "Layout.write_overhead leaves a ninth debuff, which gets no slot, shown as Status.mark_shown does", function(t)
		local r = ninth_debuff(t)

		t.eq(#r.steps, 4, "steps")

		for _, s in ipairs(r.steps) do
			t.eq(s.problem, nil, s.name .. ": against a full write and the marked state")
			t.eq(s.path, s.expected, s.name .. ": the path")
		end

		t.eq(r.active, 16, "active entries")
		t.eq(r.drawn, 15, "drawn slots: every entry but the ninth debuff")
		-- Only the ninth debuff is left to Status.mark_unplaced: present_marked marked every other entry.
		t.eq(r.steps[1].left, 1, "left to mark_unplaced with the ninth debuff without a slot")
		t.eq(r.steps[2].left, 0, "left to mark_unplaced with every entry in a slot")
		t.eq(r.steps[3].left, 1, "left to mark_unplaced with the ninth debuff without a slot again")
		t.eq(r.steps[4].left, nil, "no mark_unplaced in a texts-only rewrite")
		t.eq(r.quiet, nil, "200 polls with nothing changed: against the marked state")
		t.eq(r.writes, 0, "200 polls with nothing changed: writes")
		t.eq(r.marks, 0, "200 polls with nothing changed: the marked state's")
		t.ok(r.stale, "the ninth debuff's last record holds another entry")
	end },

	{ "a warning before an effect's end reaches its slot record, and its end too, on the texts-only path and in a full write (#160)",
		function(t)
		local results = warning_cases(t)
		local by_name = {}

		t.eq(#results, 18, "cases")

		for _, r in ipairs(results) do
			by_name[r.name] = r
			t.eq(r.problem, nil, r.name .. ": the cache and the state against a full write")
			t.eq(r.path, r.expected, r.name .. ": the path")
			t.eq(r.warns, r.expected_warns, r.name .. ": the records with a warning")
		end

		-- Skullcrusher and Phosphor Burn were icons alone all along, so their texts told the writer nothing.
		t.eq(by_name["an icon alone about to end"].drawn, "skullcrusher:false thunderstrike:3 bleed:3 phosphor_burn:false")
		t.eq(by_name["two icons alone about to end"].drawn,
			"skullcrusher:false thunderstrike:3 bleed:4 phosphor_burn:false")
	end },

	{ "a warning and its end change nothing else in the slot cache, and writing them allocates nothing (#160)", function(t)
		local engine, Status, Layout = write_side(t, nil, { expiry_warning = true, skullcrusher_display = "icon_only" })
		local fake = engine:fake({ expire = false })
		local st, cache, grid = engine:state(), Layout.new_overhead_cache(), Layout.overhead_grid(120, 6)
		local fulls = count_full_writes(Status)
		local skullcrusher, rev = engine.index.skullcrusher, engine.revision

		fake:add("bleed", 0, 3)
		fake:add("flamer_assault", 0, 12)
		fake:add("increase_damage_received_while_staggered", 0, 8)
		fake:add("increase_impact_received_while_staggered", 0, 2)
		engine:refresh()
		fake:update(0)
		Status.step(st, fake, "unit", 3)
		t.eq(Layout.write_overhead(cache, st, grid, false, rev), 4, "slots")

		local j = cache.at[skullcrusher]

		local function snapshot()
			local copy = engine.env.deep_clone(cache)

			copy.slots[j].warn = nil

			return copy
		end

		local without = snapshot()

		-- Skullcrusher's time in the state set by hand, so every step is a warning or its end.
		local function flip(i)
			st.time[skullcrusher] = i % 2 == 0 and 5 or 1.5
			Status.warn_step(st, i)
			t.ok(st.dirty, "due a write")
			Layout.write_overhead(cache, st, grid, false, rev)
		end

		fulls[st] = 0

		for i = 1, 4 do
			flip(i)
			t.eq(cache.slots[j].warn, i % 2 == 1 and i, "flip " .. i)
			t.eq(st.dirty, false, "written")
			t.same(snapshot(), without, "everything else, flip " .. i)
		end

		collectgarbage("collect")
		collectgarbage("stop")
		flip(1)
		flip(2)

		local before = collectgarbage("count")

		for i = 1, 1000 do
			flip(i)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 rewrites")
		t.eq(fulls[st], 0, "full writes")
	end },

	{ "the icon of an effect about to end pulses from full brightness down to 45 % and back once a second (#160)", function(t)
		local pulse = load_layout(t).pulse

		t.eq(pulse(0), 1, "at its start, exactly")
		t.near(pulse(0.25), 0.725, 1e-12)
		t.near(pulse(0.5), 0.45, 1e-12, "the darkest")
		t.near(pulse(0.75), 0.725, 1e-12)
		t.near(pulse(1), 1, 1e-12)
		-- Barely seen at the first poll after its start, 0.1 s on, when a hit may already have ended it.
		t.ok(pulse(0.05) > 0.98 and pulse(0.1) > 0.94, "the first 0.1 s: " .. pulse(0.1))

		local before = 1

		for i = 1, 40000 do
			local age = i / 1000
			local light = pulse(age)

			t.ok(light >= 0.45 - 1e-12 and light <= 1, "at " .. age .. ": " .. light)
			-- No jump: a frame at 30 fps changes it by 6 % at most.
			t.ok(math.abs(light - before) < 0.06 / 33, "a jump at " .. age)
			t.near(light, pulse(age + 1), 1e-9, "a second later")
			before = light
		end
	end },

	{ "the write tests catch a texts-only rewrite without its colour check, its font size update or its warnings",
		function(t)
		for _, defect in ipairs(WRITE_DEFECTS) do
			local sources = planted(t, LAYOUT_PATH, defect[2], defect[3])
			local caught = #wrong_cases(write_cases(t, sources)) + #wrong_cases(warning_cases(t, sources)) > 0

			t.ok(caught, "the step-by-step cases catch " .. defect[1])
			t.ok(write_fuzz(t, sources, 977, 2000) ~= nil, "the random sequences catch " .. defect[1])
		end
	end },

	{ "the write tests catch each texts-only guard removed alone, and a full write leaving entries unmarked", function(t)
		for _, defect in ipairs(GUARD_DEFECTS) do
			local sources = planted(t, defect[2], defect[3], defect[4])
			local caught = wrong_cases(write_cases(t, sources))
			local ninth = ninth_debuff(t, sources)

			for _, s in ipairs(ninth.steps) do
				if s.problem or s.path ~= s.expected then
					caught[#caught + 1] = s.name
				end
			end

			if ninth.quiet or ninth.writes > 0 then
				caught[#caught + 1] = "200 polls with nothing changed"
			end

			t.ok(#caught > 0, "caught: " .. defect[1])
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
		local placed_slots, writes, skipped, moved_up, crowded, wide_texts = 0, 0, 0, 0, 0, 0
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
			local model = { { layout = DEFINITION_LAYOUT, boxes = {} }, { layout = DEFINITION_LAYOUT, boxes = {} } }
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
					-- At 24 two characters or more take the wide box.
					env.settings.dot_text_font_size = step % 2 == 0 and 24 or 14
					env.settings.debuff_text_font_size = step % 3 == 0 and 24 or 14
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
							m.boxes = {}

							for slot = 1, 16 do
								local c = cache[slot]

								m.boxes[slot] = c and { x = c.text_x, w = c.text_w }
							end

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

					-- Every slot, empty ones included, where the last write's layout puts it, at its size; a text
					-- that needs the wide box in that, an empty slot's back in the slot's own.
					local style = widget.style

					for slot = 1, 16 do
						local x, y, size, exact = model_slot(m.layout, slot, grid, 305)
						-- The last write's text boxes: a hide empties the slots and leaves them.
						local c = m.boxes[slot]

						for j, id in ipairs({ Layout.BOSS_ICON_IDS[slot], Layout.BOSS_TEXT_IDS[slot] }) do
							local offset, box = style[id].offset, style[id].size
							local at, width = x, size

							if j == 2 and c then
								at, width = c.x, c.w
								wide_texts = wide_texts + (c.w ~= size and 1 or 0)
							end

							if not (near_number(offset[1], at, exact) and near_number(offset[2], y, exact) and
								near_number(box[1], width, exact) and near_number(box[2], size, exact)) then
								t.fail(string.format("seed %d step %d widget %d: %s at %s, %s size %s; expected %s, %s, %s", seed,
									step, i, id, offset[1], offset[2], box[1], at, y, width))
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
		t.ok(wide_texts > 1000, "texts in the wide box: " .. wide_texts)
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

	{ "the boss bars take no notice of the healthbars' width setting: the same definitions, rows and shrunk rows", function(t)
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")

		-- A widget of a bar `width` wide, written with enough effects that the narrowest one's row shrinks.
		local function written(percent, width)
			local env, template, Status, Layout = load_marker(t)

			env.settings.show_bar = true
			env.settings.healthbar_width_scale = percent

			local definition = template.create_vanilla_boss_indicator_definition(width, 0)
			local widget = new_widget(env, definition)
			local fake = Fake.new({ templates = fixture.templates, expire = false })
			local st = Status.new_state(Parity.BREEDS.plague_ogryn, 0)

			for _, name in ipairs({ "bleed", "flamer_assault", "holy", "warp_fire", "bleed_long", "phosphor_burn",
				"increase_damage_received_while_staggered" }) do
				fake:add(name, 0, 1)
			end

			Status.refresh(template.get_settings_revision(), false)
			Status.step(st, fake, nil, 3)
			-- One row, as a lower row of another mod's boss bars has it.
			Layout.apply_boss(widget, st, true, Status.counters.resolves)

			return definition, widget, Layout.counters.boss_shrinks
		end

		for _, width in ipairs({ 640, 305, 90 }) do
			local definition, widget, shrinks = written(100, width)

			t.eq(shrinks, width == 90 and 1 or 0, width .. " wide")

			for _, percent in ipairs({ 50, 150 }) do
				local other_definition, other_widget = written(percent, width)

				same_definition(t, definition, other_definition, "definition")
				same_definition(t, widget.content, other_widget.content, "content")
				same_definition(t, widget.style, other_widget.style, "style")
			end
		end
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
		-- number f, that row shrunk by f from slot 1, from the bar's left end (-152.5) within 1e-9. And
		-- the bar's left end the widget keeps: the definition's slot 1 x.
		local function at(label, above)
			t.eq(content.healthbars_left_x, -140, label .. ": the bar's left end kept")

			for slot = 1, 16 do
				for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
					local offset, box = style[id].offset, style[id].size
					local x, y, size = definition.style[id].offset[1], definition.style[id].offset[2], 25
					local ok

					if above == true then
						x, y = -140 + 29 * (slot - 1), -77
					elseif above then
						x, y, size = -152.5 + (29 * (slot - 1) + 12.5) * above, -77, 25 * above
					end

					if type(above) == "number" then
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
		-- to it (54 / 83) in slots 1-3, from the bar's left end. Without a width, the two rows stay.
		content.healthbars_row_width = 54
		t.same(write(-1e9), { 3, 1 }, "a width of 54")
		at("a width of 54", 54 / 83)
		t.same({ shown()[1].slot, shown()[2].slot, shown()[3].slot, #shown() }, { 1, 2, 3, 3 }, "a width of 54")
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
		-- A gunner, armoured and a Weapon Malfunction breed (no 1.14.2 boss is one; the registry's 16
		-- need it): every DoT, the debuffs of test_boss, Brittleness, Weapon Malfunction and Stagger.
		local st = Status.new_state(Parity.BREEDS.gunner, 0)
		local effects = { "bleed", "flamer_assault", "warp_fire", "bleed_long", "phosphor_burn", "holy",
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
		t.eq(st.n, 16, "every indicator there is")

		for _, width in ipairs({ 305, 228 }) do
			local definition = template.create_vanilla_boss_indicator_definition(width, 0)
			local x1 = definition.style[icon_ids[1]].offset[1]
			local left = x1 - 12.5

			for _, row in ipairs({ -1e9, true }) do
				local widget = new_widget(env, definition)
				local style = widget.style
				local f = width / 460
				local y = row == true and -32 or -77

				for _, choice in ipairs({ { 10, 24, true }, { 14, 14, false }, { 24, 10, true }, { 14, 14, true } }) do
					settings({ dot_text_font_size = choice[1], debuff_text_font_size = choice[2], dot_numbers_only = choice[3] })

					local label = string.format("bar %d, row %s, fonts %d/%d, numbers only %s", width, tostring(row),
						choice[1], choice[2], tostring(choice[3]))

					-- The 16 fill slots 1-16, by the bar (the row nearest it ends at slot 16) and above the name.
					t.eq(Layout.apply_boss(widget, st, row, key), 16, label)
					t.eq(widget.content.healthbars_left_x, x1, label .. ": the bar's left end kept")

					for slot = 1, 16 do
						local P = Status.present(st, st.list[slot])
						local where = label .. ", slot " .. slot

						t.eq(widget.content[text_ids[slot]], P.text, where)
						t.ok(math.abs(style[text_ids[slot]].font_size - P.font_size * f) < 1e-12,
							string.format("%s: font %s, expected %s x %s", where, style[text_ids[slot]].font_size, P.font_size, f))

						for _, id in ipairs({ icon_ids[slot], text_ids[slot] }) do
							local s = style[id]

							t.ok(math.abs(s.offset[1] - (left + (29 * (slot - 1) + 12.5) * f)) < 1e-9 and s.offset[2] == y and
								math.abs(s.size[1] - 25 * f) < 1e-12 and math.abs(s.size[2] - 25 * f) < 1e-12,
								string.format("%s: %s at %s, %s size %s", where, id, s.offset[1], s.offset[2], s.size[1]))
						end
					end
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
				t.eq(st.n, 16, "every indicator again")
			end
		end
	end },

	{ "the writers allocate nothing", function(t)
		-- The marker's writer through 998ccc2's file (frozen), the boss bars' through the mod's: in one
		-- environment two engines and two layouts (mod:io_dofile loads each file anew), each side with
		-- its own, from its own state to its own widget.
		local env, template, Status, Layout = load_marker(t, FROZEN_PATH)
		local boss_module = env:load(CORE_PATH)
		local BossStatus, BossLayout = boss_module.get_status()
		local Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
		local fake = Fake.new({ templates = fixture.templates, expire = false })
		local widget = new_widget(env, template.create_widget_defintion(template, "pivot"))
		local st = Status.new_state(Parity.BREEDS.gunner, 0)
		local boss_st = BossStatus.new_state(Parity.BREEDS.gunner, 0)
		local grid = Layout.overhead_grid(120, 6)

		for _, name in ipairs({ "bleed", "flamer_assault", "warp_fire", "rending_debuff", "increase_damage_taken",
			"increase_damage_received_while_staggered", "shock_effect", "minion_weapon_malfunction" }) do
			fake:add(name, 0, 3)
		end

		fake:update(0)
		env.settings.dot_numbers_only = true
		template.on_settings_changed()
		boss_module.on_settings_changed()

		local revision = template.get_settings_revision()
		local boss_revision = boss_module.get_settings_revision()

		local boss = new_widget(env, boss_module.create_vanilla_boss_indicator_definition(305, 0))
		local empty = BossStatus.new_state(Parity.BREEDS.plague_ogryn, 0)
		-- Every row key: two rows, one row, a name the rows reach (above it) and one they clear. A bar
		-- 83 wide holds 3 at full size, so the writer shrinks the rows in every one of them.
		local rows = { false, true, -1000, 1000 }
		-- The boss write's count of indicators, for the frame after the window.
		local written_n = 0

		boss.content.healthbars_row_width = 83

		local function frame(i)
			local target = i % 5 == 0 and empty or boss_st

			Status.refresh(revision, false)
			Status.poll(st, fake, "enemy", 3)
			Layout.apply_overhead(widget.content, widget.style, st, grid, i % 2 == 0, revision)
			BossStatus.refresh(boss_revision, false)
			BossStatus.poll(boss_st, fake, "enemy", 3)
			written_n = target.n
			BossLayout.apply_boss(boss, target, rows[i % 4 + 1], BossStatus.counters.resolves)

			if i % 3 == 0 then
				Status.clear(st)
				Layout.clear_overhead(widget.content, st)
				BossStatus.clear(boss_st)
			end

			if i % 7 == 0 then
				BossLayout.hide_boss(boss)
			end
		end

		collectgarbage("collect")
		collectgarbage("stop")

		for i = 1, 10 do
			frame(i)
		end

		local before = collectgarbage("count")
		local shrinks = BossLayout.counters.boss_shrinks

		for i = 1, 1000 do
			frame(i)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.ok(st.n >= 7, "indicators: " .. st.n)
		t.eq(after - before, 0, "KB allocated")
		t.ok(BossLayout.counters.boss_shrinks > shrinks, "shrunk rows in the window: " ..
			(BossLayout.counters.boss_shrinks - shrinks))

		-- A frame of the window's kind with the name the rows reach: every indicator above it, shrunk to
		-- the bar from slot 1, from the bar's left end the widget kept (the definition's slot 1, -140).
		frame(1002)

		local n = written_n
		local f = 83 / (29 * n - 4)

		-- An icon or a number ("numbers only" DoTs have no icon).
		local function occupied(slot)
			return boss.content["boss_status_icon_" .. slot] ~= nil or boss.content["boss_status_stacks_" .. slot] ~= ""
		end

		t.ok(n >= 7, "indicators above the name: " .. n)
		t.eq(boss.content.healthbars_left_x, -140, "the bar's left end kept")

		for slot = 1, 16 do
			local s = boss.style["boss_status_icon_" .. slot]

			t.eq(occupied(slot), slot <= n, "slot " .. slot)
			t.ok(math.abs(s.offset[1] - (-152.5 + (29 * (slot - 1) + 12.5) * f)) < 1e-9 and s.offset[2] == -77 and
				math.abs(s.size[1] - 25 * f) < 1e-12, string.format("slot %d at %s, %s size %s, expected size %s", slot,
					s.offset[1], s.offset[2], s.size[1], 25 * f))
		end
	end },

	{ "the widget definitions of 998ccc2's marker file and HealthbarsCore.lua are the oracle's", function(t)
		local definitions = {}

		-- Each side's marker from its marker file and its boss bars from its boss file: the oracle's
		-- both from ddf28d8's; the current side's marker from 998ccc2's (frozen), its boss bars from
		-- the mod's. Each file in an environment of its own.
		local function load_file(path)
			local env = t.Env.new()

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

			return env:load(path)
		end

		for i, paths in ipairs({ { ORACLE_PATH }, { FROZEN_PATH, CORE_PATH } }) do
			local template = load_file(paths[1])
			local boss = paths[2] and load_file(paths[2]) or template

			definitions[i] = {
				marker = template.create_widget_defintion(template, "pivot"),
				single = boss.create_vanilla_boss_indicator_definition(305, 0),
				left = boss.create_vanilla_boss_indicator_definition(228, -38.5),
				right = boss.create_vanilla_boss_indicator_definition(228, 38.5),
			}
		end

		-- The boss definitions' one field of their own: the bar's width, which a row of indicators spans
		-- at most, and which the oracle's file did not have.
		local row_width = { single = 305, left = 228, right = 228 }
		local BossAdditions = dofile(t.root .. "tests/Healthbars/support/boss_additions.lua")

		for _, name in ipairs({ "marker", "single", "left", "right" }) do
			local oracle, current = definitions[1][name], definitions[2][name]
			local content = {}

			-- Issue 158's two passes, the boss definitions' additions.
			if name ~= "marker" then
				t.eq(BossAdditions.definition_problem(current), nil, name)
				current = BossAdditions.without(current)
			end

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

	{ "Outlined numbers on a boss bar: the layers and the numbers' own shadow follow the setting with each write, back to the definition's, and a widget without the pass keeps them (#158)",
		function(t)
		local env = t.Env.new()

		env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

		local definition = env:load(CORE_PATH).create_vanilla_boss_indicator_definition(305, 0)
		local Layout = load_layout(t)
		local ENTRIES, DOTS = 14, 7

		Layout.init({ status = stand_in_status(ENTRIES, DOTS) })

		-- The widget's layers and shadows that are not the ones given, and whether its numbers' pass draws.
		local function problem(widget, icon_z, edge_z, shadow, drawn)
			local style = widget.style

			for slot = 1, 16 do
				local icon, text = style[Layout.BOSS_ICON_IDS[slot]], style[Layout.BOSS_TEXT_IDS[slot]]

				if icon.offset[3] ~= icon_z then
					return "icon " .. slot .. " at " .. icon.offset[3]
				elseif text.offset[3] ~= 101 then
					return "number " .. slot .. " at " .. text.offset[3]
				elseif text.drop_shadow ~= shadow then
					return "number " .. slot .. "'s shadow: " .. tostring(text.drop_shadow)
				end
			end

			local edge, pass = style[Layout.BOSS_EDGE_ID], widget.passes[34]

			if edge and edge.offset[3] ~= edge_z then
				return "the edge at " .. edge.offset[3]
			end

			local draws = pass and pass.visibility_function(widget.content, style[Layout.BOSS_OUTLINE_ID] or {}) or false

			return draws ~= drawn and "the numbers' pass draws: " .. tostring(draws) or nil
		end

		local plain = new_widget(env, definition).style[Layout.BOSS_TEXT_IDS[1]].drop_shadow
		local widget, st = new_widget(env, definition), {}

		local function write(target, outline)
			Layout.OUTLINE = outline
			Layout.apply_boss(target, stand_in_state(DOTS, 3, 4, st), false, 1)
		end

		-- Off from the start: nothing is touched, and nothing is kept in the content.
		write(widget, 0)
		t.eq(problem(widget, 100, 99, plain, false), nil)
		t.eq(widget.content.healthbars_outline, nil)

		for _, case in ipairs({ { 1, 99, 98, true, true }, { 2, 99, 98, false, true }, { 1, 99, 98, true, true },
			{ 0, 100, 99, true, false }, { 2, 99, 98, false, true }, { 0, 100, 99, true, false } }) do
			write(widget, case[1])
			t.eq(problem(widget, case[2], case[3], case[4], case[5]), nil, "setting " .. case[1])
		end

		-- Hidden: the numbers' pass draws nothing either.
		write(widget, 2)
		Layout.hide_boss(widget)
		t.eq(widget.passes[34].visibility_function(widget.content, {}), false, "hidden")

		-- A widget from a load before the pass: its layers and shadows stay, and it draws as before.
		local old = new_widget(env, definition)

		old.style[Layout.BOSS_OUTLINE_ID] = nil
		write(old, 2)
		t.eq(problem(old, 100, 99, plain, false), nil, "without the pass")
	end },

	{ "a boss bar's drawing of the wreath's edge and Outlined numbers: no shadow while its texture is not loaded, one from the frame it is, no table made (#158)",
		function(t)
		local SOFT = "content/ui/materials/masks/gradient_radial"
		local env = t.Env.new({ missing_resources = { [SOFT] = true } })
		local G = env.G
		local asked, bitmaps, texts, last = 0, 0, 0, nil
		local is_loaded = G.Application.can_get_resource

		-- Vectors that reuse their tables, as the engine's own cost Lua nothing.
		local ring, at = {}, 0

		for i = 1, 64 do
			ring[i] = { 0, 0, 0 }
		end

		local function vector(x, y, z)
			at = at % 64 + 1

			local v = ring[at]

			v[1], v[2], v[3] = x, y, z

			return v
		end

		G.Vector3 = setmetatable({ to_elements = G.Vector3.to_elements }, { __call = function(_, x, y, z)
			return vector(x, y, z)
		end })
		G.Gui.scale_vector3 = function(v, scale)
			return vector(v[1] * scale, v[2] * scale, v[3] or 0)
		end
		G.Application.can_get_resource = function(kind, name)
			asked = asked + 1
			t.eq(kind, "material")

			return is_loaded(kind, name)
		end

		local UIRenderer = G.require("scripts/managers/ui/ui_renderer")

		UIRenderer.script_draw_bitmap = function(_, material)
			bitmaps, last = bitmaps + 1, material
		end
		UIRenderer.script_draw_text = function()
			texts = texts + 1
		end
		env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

		local core = env:load(CORE_PATH)
		local _, Layout = core.get_status()
		local widget = new_widget(env, core.create_vanilla_boss_indicator_definition(305, 0))
		local content, style = widget.content, widget.style
		local ui_renderer, position, size = { scale = 1 }, { 640, 101, 100 }, { 25, 25 }
		local edge, outline = style[Layout.BOSS_EDGE_ID], style[Layout.BOSS_OUTLINE_ID]

		-- As UIWidget draws a pass; three numbers, the others' slots empty.
		edge.parent, outline.parent = style, style
		content.healthbars_edge_icon, content.healthbars_edge_slot = "wreath", 1

		for slot = 1, 16 do
			content[Layout.BOSS_TEXT_IDS[slot]] = slot <= 3 and "16" or ""
		end

		local function draw(value)
			bitmaps, texts = 0, 0
			content.healthbars_outline = value
			content.healthbars_draw_outline(nil, ui_renderer, outline, content, position, size)
		end

		draw(1)
		t.same({ bitmaps, texts }, { 0, 0 }, "the texture is not loaded: neither a shadow nor an edge")
		draw(2)
		t.same({ bitmaps, texts }, { 0, 12 }, "the edge needs none")
		t.eq(core.soft_shadow_material(), false)

		-- Loaded: asked for in every frame, so a HUD without the texture never draws it.
		env.missing_resources[SOFT] = nil
		asked = 0
		draw(1)
		draw(1)
		t.same({ bitmaps, texts, last, asked }, { 3, 0, SOFT, 2 }, "a shadow per number")

		-- Another mod's hand on a slot after the write: a hidden number or icon takes its shadow or edge with it,
		-- and a moved icon its edge.
		local count_bitmap, places = UIRenderer.script_draw_bitmap, {}

		UIRenderer.script_draw_bitmap = function(self, material, place)
			count_bitmap(self, material)
			places[bitmaps] = { place[1], place[2], place[3] }
		end
		style[Layout.BOSS_TEXT_IDS[2]].visible = false
		draw(1)
		t.eq(bitmaps, 2, "a hidden number's shadow")
		draw(2)
		t.eq(texts, 8, "a hidden number's edge")
		style[Layout.BOSS_TEXT_IDS[2]].visible = true

		local icon = style[Layout.BOSS_ICON_IDS[1]]

		local function edges()
			bitmaps = 0
			content.healthbars_draw_edge(nil, ui_renderer, edge, content, position, size)

			return bitmaps
		end

		t.eq(edges(), 4)

		local x, y = places[1][1], places[1][2]

		icon.offset[1], icon.offset[2] = icon.offset[1] + 30, icon.offset[2] - 90
		t.eq(edges(), 4)
		t.near(places[1][1], x + 30, 1e-9)
		t.near(places[1][2], y - 90, 1e-9)
		icon.visible = false
		t.eq(edges(), 0, "a hidden icon's edge")
		icon.visible = true
		UIRenderer.script_draw_bitmap = count_bitmap

		local function frames(count)
			for i = 1, count do
				draw(1 + i % 2)
				content.healthbars_draw_edge(nil, ui_renderer, edge, content, position, size)
			end
		end

		frames(20)
		collectgarbage("collect")
		collectgarbage("stop")
		frames(20)

		local before = collectgarbage("count")

		frames(300)

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq((after - before) * 1024, 0, "bytes allocated in 300 frames")
		t.eq(bitmaps, 3 + 4, "the last frame drew three shadows and the edge")
	end },

	-- test_boss.lua has the same through the game's boss element.
	{ "Layout.pulse_boss puts the icons of the effects about to end at their brightness, in the slots of the last write, and nothing else (#160)",
		function(t)
		local Layout = load_layout(t)

		Layout.init({ status = stand_in_status(ENTRIES, DOTS) })

		local icon_ids = Layout.BOSS_ICON_IDS
		local st = {}

		-- Each entry's own colour, as the write would leave it in the shown baseline.
		st.shown_color = {}

		for id = 1, ENTRIES do
			st.shown_color[id] = { 255, 10 * id, 200 - 10 * id, 5 * id }
		end

		-- The row by the bar and the two rows at full size, a shrunk row, and the row above the name.
		for _, case in ipairs({ { 640, true }, { 305, false }, { 228, true }, { 228, false }, { 305, -1e9 } }) do
			local width, row = case[1], case[2]
			local label = "bar " .. width .. ", row " .. tostring(row)
			local widget = stand_in_boss_widget(Layout, width, 0)

			t.eq(Layout.apply_boss(widget, stand_in_state(DOTS, 6, 6, st), row, 1), 12, label)

			local slots, from = {}, copy_boss_widget(widget)

			for slot = 1, 16 do
				local icon = widget.content[icon_ids[slot]]

				if icon then
					slots[tonumber(icon:match("%d+$"))] = slot
				end
			end

			-- A DoT's and a debuff's, 0.3 s apart.
			st.warn[4], st.warn[DOTS + 3], st.warned = 20, 20.3, true

			for _, age in ipairs({ 0, 0.3, 0.55, 0.8, 1, 7.4 }) do
				for _, alive in ipairs({ true, false }) do
					local expected = copy_boss_widget(from)

					for id, start in pairs({ [4] = 20, [DOTS + 3] = 20.3 }) do
						local base = st.shown_color[id]
						local light = alive and 0.725 + 0.275 * math.cos(2 * math.pi * (20 + age - start)) or 1
						local color = expected.style[icon_ids[slots[id]]].color
						local actual = widget.style[icon_ids[slots[id]]].color

						Layout.pulse_boss(widget, st, 20 + age, alive)

						for c = 2, 4 do
							t.near(actual[c], base[c] * light, 1e-9, string.format("%s, entry %d, %.2f s, alive %s", label, id, age,
								tostring(alive)))
							color[c] = actual[c]
						end
					end

					t.same(copy_boss_widget(widget), expected, label .. ": everything else at " .. age)
				end
			end

			-- One of them over: its icon stays as it is (the write that follows gives it its colour back).
			st.warn[4] = false

			local before = copy_boss_widget(widget)

			Layout.pulse_boss(widget, st, 20.7, true)
			t.same(widget.style[icon_ids[slots[4]]], before.style[icon_ids[slots[4]]], label .. ": no warning any more")

			-- A widget without that icon's style (another HUD's stand-in): the others still pulse.
			st.warn[4] = 20
			widget.style[icon_ids[slots[4]]] = nil
			Layout.pulse_boss(widget, st, 20.8, true)
			t.near(widget.style[icon_ids[slots[DOTS + 3]]].color[2], st.shown_color[DOTS + 3][2] * 0.45, 1e-9, label)
			t.eq(widget.style[icon_ids[slots[4]]], nil)
			st.warn[4], st.warn[DOTS + 3], st.warned = false, false, false
		end

		-- In every frame, so without a table.
		local widget = stand_in_boss_widget(Layout, 305, 0)

		Layout.apply_boss(widget, stand_in_state(DOTS, 6, 6, st), false, 1)
		st.warn[4], st.warn[DOTS + 3] = 1, 2
		collectgarbage("collect")
		collectgarbage("stop")
		Layout.pulse_boss(widget, st, 3, true)

		local before = collectgarbage("count")

		for i = 1, 1000 do
			Layout.pulse_boss(widget, st, 3 + i / 60, i % 10 ~= 0)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 frames")
	end },

	{ "the on-demand boss bars' definition: the oracle's 228-wide one, on their node, marked", function(t)
		local definitions = {}

		for i, path in ipairs({ ORACLE_PATH, CORE_PATH }) do
			local env = t.Env.new()

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

			local overrides = { healthbars_dynamic = true }

			definitions[i] = env:load(path).create_vanilla_boss_indicator_definition(228, 0,
				"extra_anchor_center", overrides)
			t.same(overrides, { healthbars_dynamic = true }, "the caller's overrides as they were")
		end

		-- Healthbars.lua's arguments for Darktide 1.14's bars 3-6 (the oracle's file takes two), without
		-- issue 158's two passes.
		local BossAdditions = dofile(t.root .. "tests/Healthbars/support/boss_additions.lua")

		t.eq(BossAdditions.definition_problem(definitions[2]), nil)

		local oracle, current = definitions[1], BossAdditions.without(definitions[2])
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
