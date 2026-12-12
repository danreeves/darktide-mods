-- Where the DoT and debuff indicators go: the slots' content and style ids, their positions below a
-- marker's bar and around a boss bar, and how the active indicators are packed into the slots.
-- HealthbarMarker.lua loads it once (mod:io_dofile runs the file again on every call, so a second
-- load would be a second, separate instance) and builds both widget definitions from it.
--
-- It reads only Lua's built-ins and requires nothing; what it needs arrives through Layout.init.
--
-- Slots: 16, 8 to a row. Below a marker's bar, slot 1 is the left end of the row nearest the bar
-- and slot 9 the left end of the row below it; around a boss bar, slot 1 starts the row farther
-- from the bar (61 units above its centre) and slot 9 the row nearest it.
--
-- Packing, the rules of 26.10.24:
-- * Below a marker's bar: with any debuff, the debuffs fill slots 1-8 and the DoTs 9-16; with none,
--   the DoTs fill 1-8. A ninth debuff has no slot.
-- * Around a boss bar: the DoTs fill 1-8 and the debuffs 9-16; without debuffs the DoTs take 9-16,
--   the row nearest the bar. When another mod moved the bar into a lower row (single_row), only
--   9-16 are used: the DoTs first, then the debuffs.
-- The packers take the active indicators as entry ids in placement order (the DoTs, then the
-- debuffs, each in their fixed order), with is_dot[id] telling them apart, and write the placements
-- into the caller's arrays. They allocate nothing.

local math_floor = math.floor

local Layout = {}

-- The passes' layers: a marker's icons and their texts above the bar's own layers (0 to 5), and a
-- boss bar's row above the boss health element's widgets.
Layout.ICON_Z = 10
Layout.TEXT_Z = 11
Layout.BOSS_Z = 100

local SLOTS, COLS, ICON_SIZE, STRIDE_X, STRIDE_Y, BAR_MARGIN_Y, LABEL_ROW_SHIFT, BOSS_BASE_Y

-- overhead_grid's results by bar width, then height.
local OVERHEAD_GRIDS = {}

-- deps (all optional; the defaults are the layout of 26.10.24):
--   slots = 16, cols = 8, icon_size = 25 (the icon and its text box), gap_x = 4, gap_y = 4 (between
--   slots), bar_margin_y = 5 (between the bar and the first row), label_row_shift = 20 (how much
--   lower the rows sit when the info label takes the row below the bar), boss_base_y = -61 (the
--   boss row farther from the bar), boss_z = 100.
function Layout.init(deps)
	deps = deps or {}

	local slots = deps.slots or 16

	SLOTS = slots
	COLS = deps.cols or 8
	ICON_SIZE = deps.icon_size or 25
	STRIDE_X = ICON_SIZE + (deps.gap_x or 4)
	STRIDE_Y = ICON_SIZE + (deps.gap_y or 4)
	BAR_MARGIN_Y = deps.bar_margin_y or 5
	LABEL_ROW_SHIFT = deps.label_row_shift or 20
	BOSS_BASE_Y = deps.boss_base_y or -61
	Layout.BOSS_Z = deps.boss_z or 100
	Layout.SLOTS, Layout.COLS, Layout.ICON_SIZE = SLOTS, COLS, ICON_SIZE

	local icon_ids, text_ids, boss_icon_ids, boss_text_ids = {}, {}, {}, {}

	for i = 1, slots do
		icon_ids[i] = "status_icon_" .. i
		text_ids[i] = "status_stacks_" .. i
		boss_icon_ids[i] = "boss_status_icon_" .. i
		boss_text_ids[i] = "boss_status_stacks_" .. i
	end

	Layout.ICON_IDS, Layout.TEXT_IDS = icon_ids, text_ids
	Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS = boss_icon_ids, boss_text_ids
	OVERHEAD_GRIDS = {}

	return Layout
end

-- The slots below a marker's bar, relative to the bar's centre: { x = {}, y = {}, y_label = {} },
-- y_label for a marker whose info label takes the row below the bar. Built once per bar size; the
-- result is shared, so it is read, never written.
function Layout.overhead_grid(bar_width, bar_height)
	local by_height = OVERHEAD_GRIDS[bar_width]
	local grid = by_height and by_height[bar_height]

	if grid then
		return grid
	end

	if not by_height then
		by_height = {}
		OVERHEAD_GRIDS[bar_width] = by_height
	end

	local base_y = -((bar_height * 0.5) + BAR_MARGIN_Y + (ICON_SIZE * 0.5))
	local label_base_y = base_y - LABEL_ROW_SHIFT
	local x, y, y_label = {}, {}, {}

	for i = 1, SLOTS do
		local col = (i - 1) % COLS
		local row_offset = math_floor((i - 1) / COLS) * STRIDE_Y

		x[i] = -(bar_width * 0.5) + (ICON_SIZE * 0.5) + col * STRIDE_X
		y[i] = base_y - row_offset
		y_label[i] = label_base_y - row_offset
	end

	grid = { x = x, y = y, y_label = y_label }
	by_height[bar_height] = grid

	return grid
end

-- The slots around a boss bar `bar_width` wide whose centre is at `center_x`: { x = {}, y = {} }.
-- For the widget definitions, so a new table each call.
function Layout.boss_grid(bar_width, center_x)
	local left_x = center_x - bar_width * 0.5 + ICON_SIZE * 0.5
	local x, y = {}, {}

	for i = 1, SLOTS do
		x[i] = left_x + (i - 1) % COLS * STRIDE_X
		y[i] = BOSS_BASE_Y + math_floor((i - 1) / COLS) * STRIDE_Y
	end

	return { x = x, y = y }
end

-- Packs the n active entries list[1..n] below a marker's bar. Writes the k-th placement's entry and
-- slot to out_entry[k] and out_slot[k]; returns the number of placements.
function Layout.pack_overhead(list, n, is_dot, out_entry, out_slot)
	local cols = COLS
	local debuffs = 0

	for k = 1, n do
		if not is_dot[list[k]] then
			debuffs = debuffs + 1
		end
	end

	local placed, next_debuff = 0, 1
	local next_dot = debuffs > 0 and cols + 1 or 1
	local last_dot = next_dot + cols - 1

	for k = 1, n do
		local entry = list[k]

		if is_dot[entry] then
			if next_dot <= last_dot then
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, next_dot
				next_dot = next_dot + 1
			end
		elseif next_debuff <= cols then
			placed = placed + 1
			out_entry[placed], out_slot[placed] = entry, next_debuff
			next_debuff = next_debuff + 1
		end
	end

	return placed
end

-- Packs the n active entries list[1..n] around a boss bar, as pack_overhead does; single_row when
-- another mod moved the bar into a lower row.
function Layout.pack_boss(list, n, is_dot, single_row, out_entry, out_slot)
	local cols = COLS
	local last = cols + cols
	local placed = 0

	if single_row then
		local slot = cols

		for k = 1, n do
			local entry = list[k]

			if is_dot[entry] and slot < last then
				slot = slot + 1
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, slot
			end
		end

		for k = 1, n do
			local entry = list[k]

			if not is_dot[entry] and slot < last then
				slot = slot + 1
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, slot
			end
		end

		return placed
	end

	local debuffs = 0

	for k = 1, n do
		if not is_dot[list[k]] then
			debuffs = debuffs + 1
		end
	end

	local next_dot = debuffs > 0 and 1 or cols + 1
	local last_dot, next_debuff = next_dot + cols - 1, cols + 1

	for k = 1, n do
		local entry = list[k]

		if is_dot[entry] then
			if next_dot <= last_dot then
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, next_dot
				next_dot = next_dot + 1
			end
		elseif next_debuff <= last then
			placed = placed + 1
			out_entry[placed], out_slot[placed] = entry, next_debuff
			next_debuff = next_debuff + 1
		end
	end

	return placed
end

return Layout.init()
