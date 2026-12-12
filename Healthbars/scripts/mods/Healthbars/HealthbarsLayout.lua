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
--
-- The writers put a status state (HealthbarsStatus.lua) into a widget's slots, what each placed
-- indicator shows coming from Status.present: a marker's (Layout.apply_overhead, written again only
-- when Status.mark_shown's record of the last write is out of date) and a boss bar's
-- (Layout.apply_boss, called every frame and written again only when the widget does not hold its
-- state's last write with the current settings and row mode; Layout.hide_boss). They allocate
-- nothing either, apart from a boss widget's first entry in the boss writer's record.

local math_floor = math.floor

local Layout = {}

-- The passes' layers: a marker's icons and their texts above the bar's own layers (0 to 5), and a
-- boss bar's row above the boss health element's widgets.
Layout.ICON_Z = 10
Layout.TEXT_Z = 11
Layout.BOSS_Z = 100

local SLOTS, COLS, ICON_SIZE, STRIDE_X, STRIDE_Y, BAR_MARGIN_Y, LABEL_ROW_SHIFT, BOSS_BASE_Y
local ICON_IDS, TEXT_IDS, BOSS_ICON_IDS, BOSS_TEXT_IDS

-- The status engine the writers present through (deps.status). Its IS_DOT, present and mark_shown
-- are read when a writer runs: Status.init, which builds IS_DOT, runs after Layout.init.
local STATUS

-- overhead_grid's results by bar width, then height.
local OVERHEAD_GRIDS = {}

-- The writers' placements (entry, slot), filled by the packers on every write.
local PLACE_ENTRY, PLACE_SLOT = {}, {}

-- deps (all optional; the defaults are the layout of 26.10.24):
--   slots = 16, cols = 8, icon_size = 25 (the icon and its text box), gap_x = 4, gap_y = 4 (between
--   slots), bar_margin_y = 5 (between the bar and the first row), label_row_shift = 20 (how much
--   lower the rows sit when the info label takes the row below the bar), boss_base_y = -61 (the
--   boss row farther from the bar), boss_z = 100;
--   status = the status engine, for the writers (without it only the ids, grids and packers work).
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
	STATUS = deps.status
	Layout.BOSS_Z = deps.boss_z or 100
	Layout.SLOTS, Layout.COLS, Layout.ICON_SIZE = SLOTS, COLS, ICON_SIZE

	local icon_ids, text_ids, boss_icon_ids, boss_text_ids = {}, {}, {}, {}

	PLACE_ENTRY, PLACE_SLOT = {}, {}

	for i = 1, slots do
		icon_ids[i] = "status_icon_" .. i
		text_ids[i] = "status_stacks_" .. i
		boss_icon_ids[i] = "boss_status_icon_" .. i
		boss_text_ids[i] = "boss_status_stacks_" .. i
		PLACE_ENTRY[i], PLACE_SLOT[i] = 0, 0
	end

	ICON_IDS, TEXT_IDS, BOSS_ICON_IDS, BOSS_TEXT_IDS = icon_ids, text_ids, boss_icon_ids, boss_text_ids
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

-- ---------------------------------------------------------------------------
-- Writers
-- ---------------------------------------------------------------------------

local pack_overhead, pack_boss = Layout.pack_overhead, Layout.pack_boss

local function copy_color(destination, source)
	destination[1], destination[2], destination[3], destination[4] = source[1], source[2], source[3], source[4]
end

-- A placed slot's text style as 26.10.24 left it: the 25 x 25 box, the alignment (centred, or right
-- and bottom), the font size and the text colour.
local function write_text_style(text_style, p)
	local size = text_style.size

	size[1], size[2] = ICON_SIZE, ICON_SIZE

	if p.centered then
		text_style.text_horizontal_alignment = "center"
		text_style.text_vertical_alignment = "center"
	else
		text_style.text_horizontal_alignment = "right"
		text_style.text_vertical_alignment = "bottom"
	end

	text_style.font_size = p.font_size
	copy_color(text_style.text_color, p.text_color)
end

-- Writes a marker's status state into its widget: every slot's content is emptied, the active
-- indicators are packed, and each placed slot gets its icon, text, colours, font size, alignment and
-- position (grid.x, and grid.y_label with the info label's row, else grid.y). The other slots'
-- styles are left as they are; they draw nothing. Returns the number of placed slots.
--
-- Call it only when the slots can be out of date:
--   state.dirty or state.applied_revision ~= revision or state.applied_label_row ~= label_row
-- that is, a poll or a clear changed what they would show, the settings changed, or the label row
-- moved. It records the revision and the row, and Status.mark_shown what it wrote. With nothing
-- active and nothing shown the slots are empty already, and nothing is written.
function Layout.apply_overhead(content, style, state, grid, label_row, revision)
	state.applied_revision, state.applied_label_row = revision, label_row

	local n = state.n

	if n == 0 and state.shown_n == 0 then
		state.dirty = false

		return 0
	end

	local icon_ids, text_ids = ICON_IDS, TEXT_IDS

	for slot = 1, SLOTS do
		content[icon_ids[slot]] = nil
		content[text_ids[slot]] = ""
	end

	local status = STATUS
	local place_entry, place_slot = PLACE_ENTRY, PLACE_SLOT
	local placed = pack_overhead(state.list, n, status.IS_DOT, place_entry, place_slot)
	local present = status.present
	local xs, ys = grid.x, label_row and grid.y_label or grid.y

	for k = 1, placed do
		local slot = place_slot[k]
		local p = present(state, place_entry[k])
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local icon_style, text_style = style[icon_id], style[text_id]
		local x, y = xs[slot], ys[slot]

		if icon_style then
			local offset = icon_style.offset

			offset[1], offset[2] = x, y
			copy_color(icon_style.color, p.color)
		end

		if text_style then
			local offset = text_style.offset

			offset[1], offset[2] = x, y
			write_text_style(text_style, p)
		end

		content[icon_id] = p.icon
		content[text_id] = p.text
	end

	status.mark_shown(state)

	return placed
end

-- The post-kill hide: every slot of a marker's widget emptied. With a state, which the caller has
-- cleared (Status.clear) first, the shown baseline becomes that: nothing shown.
function Layout.clear_overhead(content, state)
	local icon_ids, text_ids = ICON_IDS, TEXT_IDS

	for slot = 1, SLOTS do
		content[icon_ids[slot]] = nil
		content[text_ids[slot]] = ""
	end

	if state then
		STATUS.mark_shown(state)
	end
end

-- The boss writer's counters over the life of this load, for the tests, the offline bench and the
-- in-game harness (the marker template's get_status hands out this module):
--   boss_writes   boss bar indicator widgets written (Layout.apply_boss calls that wrote)
local counters = { boss_writes = 0 }

Layout.counters = counters

-- The stamp of the last boss write, unique within this load, and the stamp of the write each boss
-- widget holds. Weak keys: a widget the game drops leaves the table, and a new load starts empty, so
-- every widget is written again after a reload. A number per widget keeps no state of a dead boss.
local boss_stamp = 0
local BOSS_WRITTEN = setmetatable({}, { __mode = "k" })

-- A boss bar widget's slots emptied: no icon, no text, and the icon's and the text's colour at alpha
-- 0. A widget may lack its styles (a stand-in of another HUD).
local function clear_boss_slots(content, style)
	local icon_ids, text_ids = BOSS_ICON_IDS, BOSS_TEXT_IDS

	for slot = 1, SLOTS do
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local icon_style = style and style[icon_id]
		local icon_color = icon_style and icon_style.color
		local text_style = style and style[text_id]
		local text_color = text_style and text_style.text_color

		content[icon_id] = nil
		content[text_id] = ""

		if icon_color then
			icon_color[1] = 0
		end

		if text_color then
			text_color[1] = 0
		end
	end
end

-- Writes a boss target's status state into a boss bar's indicator widget, unless the widget holds
-- that state's last write with the current settings and row mode already. The slots are emptied,
-- and each placed indicator gets its icon, text, colours, font size and alignment (the positions are
-- the definition's). single_row: another mod moved the bar into a lower row, so only the row nearest
-- it is used. key: the settings key (HealthbarMarker.lua passes the status engine's resolution count,
-- which moves on every resolution). Returns false when nothing was written, else the number of placed
-- slots; the writer sets widget.visible to whether that is above 0.
--
-- Nothing is written while all of these hold:
--   not state.dirty                                  no poll or clear changed what the state shows
--   content.healthbars_indicator_active == true      a write is complete in the widget: a new widget
--                                                    and a hide (Layout.hide_boss) leave it unset or false
--   BOSS_WRITTEN[widget] == state.boss_stamp         the widget holds this state's last write: a target
--                                                    that moved to another widget (a re-sort, an end, a
--                                                    promotion, another mod's removal, 1 <-> 2 bars), or
--                                                    came back after it changed elsewhere, fails it
--   state.applied_revision == key                    written with the current settings
--   state.applied_label_row == single_row            in the current row mode
-- A new state (Status.new_state, applied_revision -1) is always written.
--
-- The record comes last: the widget is marked unwritten first, so a write that throws leaves it
-- drawing nothing (every pass needs the flag, HealthbarMarker.lua) and the next frame writes it again.
function Layout.apply_boss(widget, state, single_row, key)
	local content = widget.content

	if not state.dirty and content.healthbars_indicator_active == true and BOSS_WRITTEN[widget] == state.boss_stamp and
		state.applied_revision == key and state.applied_label_row == single_row then
		return false
	end

	content.healthbars_indicator_active = false

	local style = widget.style
	local n = state.n
	local placed = 0

	clear_boss_slots(content, style)

	if n > 0 then
		local status = STATUS
		local place_entry, place_slot = PLACE_ENTRY, PLACE_SLOT
		local present = status.present
		local icon_ids, text_ids = BOSS_ICON_IDS, BOSS_TEXT_IDS

		placed = pack_boss(state.list, n, status.IS_DOT, single_row, place_entry, place_slot)

		for k = 1, placed do
			local slot = place_slot[k]
			local p = present(state, place_entry[k])
			local icon_id, text_id = icon_ids[slot], text_ids[slot]
			local icon_style, text_style = style[icon_id], style[text_id]

			if text_style then
				write_text_style(text_style, p)
			end

			if icon_style then
				copy_color(icon_style.color, p.color)
			end

			content[icon_id] = p.icon
			content[text_id] = p.text
		end
	end

	local stamp = boss_stamp + 1

	boss_stamp = stamp
	state.boss_stamp, BOSS_WRITTEN[widget] = stamp, stamp
	state.applied_revision, state.applied_label_row = key, single_row
	content.healthbars_indicator_active = true
	STATUS.mark_shown(state)
	widget.visible = placed > 0
	counters.boss_writes = counters.boss_writes + 1

	return placed
end

-- Hides a boss bar's indicator widget and empties its slots; nil, or a widget without content, is
-- left as it is (but hidden). Returns at once when the widget is hidden and marked inactive already:
-- the last call hid it, or a boss write threw (Layout.apply_boss marks the widget inactive first) on
-- a widget that was hidden before, which may leave slots written. Either way no pass draws (every
-- pass needs the mark), and the next write empties the slots first. The mark makes Layout.apply_boss
-- write the widget again.
function Layout.hide_boss(widget)
	if not widget then
		return
	end

	local content = widget.content

	if not content then
		widget.visible = false

		return
	end

	if widget.visible == false and content.healthbars_indicator_active == false then
		return
	end

	widget.visible = false
	content.healthbars_indicator_active = false
	clear_boss_slots(content, widget.style)
end

return Layout.init()
