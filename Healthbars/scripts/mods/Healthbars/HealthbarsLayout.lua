-- Where the DoT and debuff indicators go: the slots' content and style ids, their positions above a
-- marker's bar and around a boss bar, and how the active indicators are packed into the slots.
-- HealthbarsCore.lua loads it once (mod:io_dofile runs the file again on every call, so a second
-- load would be a second, separate instance) and builds the boss bars' widget definition from it.
--
-- It reads only Lua's built-ins and requires nothing; what it needs arrives through Layout.init.
--
-- Slots: 16, 8 to a row. Above a marker's bar, slot 1 is the left end of the row nearest the bar
-- and slot 9 the left end of the row above it; around a boss bar, slot 1 starts the row farther
-- from the bar (61 units above its centre) and slot 9 the row nearest it.
--
-- Packing:
-- * Above a marker's bar, the rule of 26.10.24: with any debuff, the debuffs fill slots 1-8 and the
--   DoTs 9-16; with none, the DoTs fill 1-8. A ninth debuff has no slot.
-- * Around a boss bar nothing is left out. The DoTs fill the row farther from the bar from slot 1
--   and the debuffs the row nearest it; without debuffs the DoTs take the row nearest it. When
--   another mod moved the bar into a lower row, or an on-demand bar (3-6) is off vanilla's centre
--   anchor (single_row), only the row nearest it is used: the DoTs first, then the debuffs.
--   The row nearest the bar starts at slot 9 while it holds 8 or fewer (the slots of 26.10.24),
--   else it ends at slot 16.
-- * A top boss bar's layout is the two rows directly above the bar, with the boss name and grudge
--   marks moved under the bar (Healthbars.lua decides it per bar and moves them); over a captain's
--   Toughness bar both rows sit BOSS_LIFT higher (the row key ROW_LIFT).
-- * The fallback for a top bar Healthbars cannot move the name of (Layout.boss_name_mode): Darktide
--   1.14 draws the name between the two rows. While the longer row ends NAME_MARGIN or more left of
--   the name, the two rows stay; otherwise every placement, in the same order (the DoTs first), moves
--   into one row one stride above the name, from slot 1 at the rows' left end.
-- * A boss row that holds more indicators than fit the widget's healthbars_row_width (the bar's
--   width) at full size is shrunk just enough, its icons, gaps and numbers alike, to span the bar
--   from its left end (Layout.boss_row_scale). The writer takes that left end from slot 1's x at the
--   widget's first write and keeps it in the widget's content (healthbars_left_x), so any row,
--   shrunk or not, may start at slot 1.
-- The packers take the active indicators as entry ids in placement order (the DoTs, then the
-- debuffs, each in their fixed order), with is_dot[id] telling them apart, and write the placements
-- into the caller's arrays. They allocate nothing.
--
-- The writers put a status state (HealthbarsStatus.lua) into a widget's slots, what each placed
-- indicator shows coming from Status.present: a marker's (Layout.apply_overhead, written again only
-- when Status.mark_shown's record of the last write is out of date) and a boss bar's
-- (Layout.apply_boss, called every frame and written again only when the widget does not hold its
-- state's last write with the current settings and row key, a write setting every slot's position
-- and box size; Layout.hide_boss). They allocate nothing either, apart from a boss widget's first
-- entry in the boss writer's record and the bar's left end its first write keeps in the widget's
-- content. For a renderer without widgets, Layout.write_overhead writes what apply_overhead would
-- into a slot cache instead (Path R, HealthbarsRecords.lua).

local math_floor = math.floor

local Layout = {}

-- The passes' layers: a marker's icons and their texts above the bar's own layers (0 to 5), and a
-- boss bar's row above the boss health element's widgets.
Layout.ICON_Z = 10
Layout.TEXT_Z = 11
Layout.BOSS_Z = 100
-- The dark edge of an icon that has one (Status.EDGED: Sanctification's thin wreath): four copies of it
-- in black, one layer below the icons, each moved EDGE_SHARE of the icon's size (0.75 units at 25), at
-- least 0.75 px, towards one of its corners. A boss bar's indicator widget has one pass for it
-- (BOSS_EDGE_ID), which the writer puts under the icon's slot.
Layout.EDGE_Z = 9
Layout.EDGE_SHARE = 0.03
Layout.BOSS_EDGE_ID = "healthbars_icon_edge"

-- The setting Outlined numbers (outlined_numbers) as the drawing reads it: 0 off, 1 a soft dark shadow
-- behind each of the indicators' numbers, 2 a dark edge around each. HealthbarsCore.lua sets it with the
-- settings. With 1 and 2 a slot's icon, and the dark edge under it, sit one layer lower, so that the shadow
-- or the edge fits between the icon and the number.
Layout.OUTLINE = 0
Layout.OUTLINES = { soft_shadow = 1, full_edge = 2 }
-- The soft shadow: a round dark spot (the one the game's compass draws behind its icons) over the number's
-- estimated size, SOFT_CHAR of the font size per character and SOFT_HEIGHT of it high, and SOFT_PAD units
-- more in both directions, all of it SOFT_SIZE times as large: the spot fades out towards its rim, so at its
-- bare size it leaves a number's outer characters without a shadow. The digits of a number at the slot's
-- bottom have their middle SOFT_RISE of the font size above the slot's lower edge [measured, screenshots]; a
-- centred one's is the slot's.
Layout.SOFT_MATERIAL = "content/ui/materials/masks/gradient_radial"
Layout.SOFT_ALPHA = 255
Layout.SOFT_CHAR = 0.6
Layout.SOFT_HEIGHT = 0.72
Layout.SOFT_PAD = 14
Layout.SOFT_SIZE = 1.4
Layout.SOFT_RISE = 0.66
-- The brightness of the icon of an effect that is about to end (the setting Warn before effects end), `age`
-- seconds after its warning began: once a second down to 45 % and back, from full brightness on, so a
-- warning of a poll or two is not seen. The icon's RGB, never its alpha: a fading healthbar's icons look
-- different, and the dark point is as clear before a bright wall as before a dark one.
Layout.pulse = function(age)
	return 0.725 + 0.275 * math.cos(age * 6.283185307179586)
end
-- A boss bar's indicator widget has one pass that draws the shadows or edges of all its numbers.
Layout.BOSS_OUTLINE_ID = "healthbars_number_outline"

local SLOTS, COLS, ICON_SIZE, STRIDE_X, STRIDE_Y, BAR_MARGIN_Y, LABEL_ROW_SHIFT, BOSS_BASE_Y
local BOSS_NAME_Y, BOSS_ABOVE_Y, NAME_MARGIN
-- The gap between two slots; the row nearest a boss bar; the row width a boss widget without its
-- own (content.healthbars_row_width) gets: COLS slots at full size, 228, the row of 8 of 26.10.24.
local GAP_X, BOSS_NEAR_Y, DEFAULT_ROW_WIDTH
-- The width of the box of a text that needs more than the slot's (Status.present's wide): the slot and
-- the gap beside it. A pass is centred on its offset, so a right-aligned text, whose right edge stays
-- the slot's, sits WIDE_SHIFT further left; a centred one stays centred, half the gap to each side.
local TEXT_WIDE, WIDE_SHIFT
-- How much higher a top bar's two rows sit over a captain's Toughness bar, and the two rows' y there.
local BOSS_LIFT, BOSS_BASE_Y_LIFTED, BOSS_NEAR_Y_LIFTED
local ICON_IDS, TEXT_IDS, BOSS_ICON_IDS, BOSS_TEXT_IDS

-- The row key of a top bar's two rows lifted by BOSS_LIFT (Layout.apply_boss).
local ROW_LIFT = "lift"

Layout.ROW_LIFT = ROW_LIFT

-- The status engine the writers present through (deps.status). Its IS_DOT, present and mark_shown
-- (and write_overhead's remark_shown, unmark, present_marked and mark_unplaced, and COUNT when a
-- slot cache is made) are read when a writer runs: Status.init, which builds IS_DOT, runs after
-- Layout.init.
local STATUS

-- overhead_grid's results by bar width, then height.
local OVERHEAD_GRIDS = {}

-- The writers' placements (entry, slot), filled by the packers on every write.
local PLACE_ENTRY, PLACE_SLOT = {}, {}

-- Layout.write_overhead's own: its placements, and the entry placed in each slot (0: none), which it
-- empties again as it reads it.
local W_ENTRY, W_SLOT, W_BY = {}, {}, {}

-- The boss writer's own, per slot: how far left of the slot's x its text's wide box is centred, at full
-- size (WIDE_SHIFT, or 0 for a centred text), false for a text in the slot's own box. clear_boss_slots
-- empties it, Layout.apply_boss fills it and place_boss_slots reads it, all in one write.
local BOSS_WIDE = {}

-- deps (all optional; the defaults are the layout of 26.10.24):
--   slots = 16, cols = 8, icon_size = 25 (the icon and its text box), gap_x = 4, gap_y = 4 (between
--   slots), bar_margin_y = 5 (between the bar and the first row), label_row_shift = 20 (how much
--   higher the rows sit when the info label takes the row above the bar), boss_base_y = -61 (the
--   boss row farther from the bar), boss_z = 100, boss_name_y = -48 (the centre of a top boss bar's
--   name; the row above it sits one row stride higher), name_margin = gap_x (the least gap between
--   a boss row's last icon and the name), boss_lift = -15.5 (how much higher a top bar's two rows
--   sit over a captain's Toughness bar, the row key ROW_LIFT);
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
	BOSS_NAME_Y = deps.boss_name_y or -48
	BOSS_ABOVE_Y = BOSS_NAME_Y - STRIDE_Y
	NAME_MARGIN = deps.name_margin or (deps.gap_x or 4)
	GAP_X = deps.gap_x or 4
	TEXT_WIDE = ICON_SIZE + GAP_X
	WIDE_SHIFT = GAP_X * 0.5
	-- BOSS_BASE_Y + 1 * STRIDE_Y, the definition's expression for slots 9-16, as one number.
	BOSS_NEAR_Y = BOSS_BASE_Y + STRIDE_Y
	BOSS_LIFT = deps.boss_lift or -15.5
	BOSS_BASE_Y_LIFTED = BOSS_BASE_Y + BOSS_LIFT
	BOSS_NEAR_Y_LIFTED = BOSS_NEAR_Y + BOSS_LIFT
	DEFAULT_ROW_WIDTH = COLS * STRIDE_X - GAP_X
	STATUS = deps.status
	Layout.BOSS_Z = deps.boss_z or 100
	Layout.SLOTS, Layout.COLS, Layout.ICON_SIZE = SLOTS, COLS, ICON_SIZE
	Layout.TEXT_WIDE, Layout.WIDE_SHIFT = TEXT_WIDE, WIDE_SHIFT
	Layout.BOSS_NAME_Y, Layout.BOSS_ABOVE_Y, Layout.NAME_MARGIN = BOSS_NAME_Y, BOSS_ABOVE_Y, NAME_MARGIN
	Layout.BOSS_BASE_Y, Layout.BOSS_NEAR_Y, Layout.BOSS_LIFT = BOSS_BASE_Y, BOSS_NEAR_Y, BOSS_LIFT

	local icon_ids, text_ids, boss_icon_ids, boss_text_ids = {}, {}, {}, {}

	PLACE_ENTRY, PLACE_SLOT = {}, {}
	W_ENTRY, W_SLOT, W_BY = {}, {}, {}
	BOSS_WIDE = {}

	for i = 1, slots do
		icon_ids[i] = "status_icon_" .. i
		text_ids[i] = "status_stacks_" .. i
		boss_icon_ids[i] = "boss_status_icon_" .. i
		boss_text_ids[i] = "boss_status_stacks_" .. i
		PLACE_ENTRY[i], PLACE_SLOT[i] = 0, 0
		W_ENTRY[i], W_SLOT[i], W_BY[i] = 0, 0, 0
		BOSS_WIDE[i] = false
	end

	ICON_IDS, TEXT_IDS, BOSS_ICON_IDS, BOSS_TEXT_IDS = icon_ids, text_ids, boss_icon_ids, boss_text_ids
	Layout.ICON_IDS, Layout.TEXT_IDS = icon_ids, text_ids
	Layout.BOSS_ICON_IDS, Layout.BOSS_TEXT_IDS = boss_icon_ids, boss_text_ids
	OVERHEAD_GRIDS = {}

	return Layout
end

-- The slots above a marker's bar, relative to the bar's centre: { x = {}, y = {}, y_label = {} },
-- y_label for a marker whose info label takes the row above the bar. Built once per bar size; the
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

-- The scale of a boss bar's row of `count` indicators (1 or more) over a bar `width` wide: exactly 1
-- while the row fits at full size (count icons and the gaps between them), else the factor that makes
-- it exactly `width` wide, its icons, gaps and numbers alike. For the writer and the tests.
function Layout.boss_row_scale(count, width)
	local needed = count * STRIDE_X - GAP_X

	if needed <= width then
		return 1
	end

	return width / needed
end

-- Packs the n active entries list[1..n] above a marker's bar. Writes the k-th placement's entry and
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

-- Packs the n active entries list[1..n] around a boss bar; single_row when only the row nearest the
-- bar has room (Layout.apply_boss's row key true). Every entry gets a slot. Two rows: with any
-- debuff the DoTs fill the row farther from the bar from slot 1 and the debuffs the row nearest it;
-- with none the DoTs the row nearest it.
-- single_row: every entry in the row nearest the bar, the DoTs first. The row nearest the bar starts
-- at slot COLS + 1 while it holds COLS or fewer (26.10.24's slots), else at SLOTS + 1 - its count, so
-- it ends at slot SLOTS (the registry has at most COLS DoTs and at most SLOTS entries, test_layout).
-- Returns the number of placements, how many of them are in the row farther from the bar, and the
-- first slot of the row nearest it.
function Layout.pack_boss(list, n, is_dot, single_row, out_entry, out_slot)
	local debuffs = 0

	for k = 1, n do
		if not is_dot[list[k]] then
			debuffs = debuffs + 1
		end
	end

	local upper = (single_row or debuffs == 0) and 0 or n - debuffs
	local near = n - upper
	local first = near > COLS and SLOTS + 1 - near or COLS + 1
	local placed = 0

	if single_row then
		local slot = first - 1

		for k = 1, n do
			local entry = list[k]

			if is_dot[entry] then
				slot = slot + 1
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, slot
			end
		end

		for k = 1, n do
			local entry = list[k]

			if not is_dot[entry] then
				slot = slot + 1
				placed = placed + 1
				out_entry[placed], out_slot[placed] = entry, slot
			end
		end

		return placed, 0, first
	end

	local next_dot = debuffs > 0 and 1 or first
	local next_debuff = first

	for k = 1, n do
		local entry = list[k]

		placed = placed + 1

		if is_dot[entry] then
			out_entry[placed], out_slot[placed] = entry, next_dot
			next_dot = next_dot + 1
		else
			out_entry[placed], out_slot[placed] = entry, next_debuff
			next_debuff = next_debuff + 1
		end
	end

	return placed, upper, first
end

-- A top boss bar's layout after pack_boss's two rows (out_slot[1..placed]; the first `upper` in the row
-- farther from the bar, the rest in the row nearest it): they stay while the longer row, at full size,
-- ends NAME_MARGIN or more left of name_left, the boss name's left edge (left_x: the rows' first x).
-- Otherwise every placement, in its order (the DoTs first), moves into one row, out_slot[p] = p.
-- Returns whether they moved.
function Layout.boss_name_mode(out_slot, placed, upper, left_x, name_left)
	local k = placed - upper

	if upper > k then
		k = upper
	end

	if k == 0 or left_x + (k - 1) * STRIDE_X + ICON_SIZE * 0.5 + NAME_MARGIN <= name_left then
		return false
	end

	for p = 1, placed do
		out_slot[p] = p
	end

	return true
end

-- ---------------------------------------------------------------------------
-- Writers
-- ---------------------------------------------------------------------------

local pack_overhead, pack_boss, boss_name_mode = Layout.pack_overhead, Layout.pack_boss, Layout.boss_name_mode
local boss_row_scale = Layout.boss_row_scale

local function copy_color(destination, source)
	destination[1], destination[2], destination[3], destination[4] = source[1], source[2], source[3], source[4]
end

-- A placed slot's text style: the 25 x 25 box, or the wide one of 29 x 25, the alignment (centred, or
-- right and bottom), the font size and the text colour, as 26.10.24 left them but for the wide box.
-- The caller places the box.
local function write_text_style(text_style, p)
	local size = text_style.size

	size[1], size[2] = p.wide and TEXT_WIDE or ICON_SIZE, ICON_SIZE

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

			offset[1], offset[2] = p.wide and not p.centered and x - WIDE_SHIFT or x, y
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

-- The slot cache of a renderer without widgets (Path R, HealthbarsRecords.lua), which
-- Layout.write_overhead fills: slots[1..n], the placed slots that draw something, in slot order;
-- made, the slot records made so far, which it keeps (at most the 8 debuffs' slots and one per DoT
-- kind, the slots that can draw); ni, nt and gl, the icons, the texts and the texts' characters among
-- the n; edge, the index among the n of the icon with a dark edge (Status.EDGED), false for none.
-- For the texts-only rewrite, the key of its last full write: cn, the number of active
-- entries it wrote (0: no valid key), list[1..cn], those entries in the state's order, rev, row and
-- grid, its revision, label row and grid; and at[i], the slot record entry i got at a full write.
function Layout.new_overhead_cache()
	local list, at = {}, {}

	-- A write that an error cut short leaves entries here, and the first write after it comes with a new cache
	for slot = 1, SLOTS do
		W_BY[slot] = 0
	end

	-- Every entry of the engine (Status.COUNT): the most the list holds, and at's keys. Filled here,
	-- so a write grows no table.
	for i = 1, STATUS and STATUS.COUNT or SLOTS do
		list[i], at[i] = 0, 0
	end

	return { slots = {}, made = 0, n = 0, ni = 0, nt = 0, gl = 0, edge = false, cn = 0, list = list, at = at, rev = false,
		row = false, grid = false }
end

-- The post-kill hide (with a state) and a release (without) for a slot cache, as clear_overhead is
-- for a widget: no slot draws, and no slot record keeps a material or a text. A state, which the
-- caller has cleared (Status.clear) first, gets nothing shown as its baseline.
function Layout.clear_overhead_cache(cache, state)
	if cache then
		local slots = cache.slots

		for j = 1, cache.made do
			local s = slots[j]

			s.mat, s.txt = false, false
		end

		cache.edge = false
		cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0
		cache.cn = 0
	end

	if state then
		STATUS.mark_shown(state)
	end
end

-- A slot record: the slot's index and place (UI units from the bar's centre: grid.x and grid.y or
-- grid.y_label), its icon (a material, false for none) and the icon's colour, its text (false for
-- none), font size, alignment (cen: centred, else right and bottom), wx, the place across of its box
-- when that is the wide one (else false), and colour, ARGB, copied as
-- apply_overhead copies them into the styles; ty: the text colour is the status yellow
-- { 255, 255, 255, 0 }; warn: the HUD's time from which the icon pulses, or false (Status.warn_step). For
-- the texts-only rewrite: e, the entry it holds, and col, the colour table
-- (Status.present's color) it was written with. The renderer reads none of these two.
local function new_slot()
	return { slot = 0, x = 0, y = 0, mat = false, ia = 0, ir = 0, ig = 0, ib = 0, txt = false, fs = 0, cen = false,
		wx = false, ty = false, ta = 0, tr = 0, tg = 0, tb = 0, warn = false, e = 0, col = false }
end

-- Writes a marker's status state as Layout.apply_overhead writes it into a widget, for a renderer
-- without widgets: into `cache` (Layout.new_overhead_cache, or false while nothing was ever placed,
-- which needs state.n == 0 and state.shown_n == 0) the placed slots that draw something, in slot
-- order, which is the order of the widget's passes, each copied from Status.present. A placed slot
-- with no icon and an empty text is left out: its passes draw nothing. Call it under
-- apply_overhead's condition; it records the revision and the row, and leaves the shown baseline as
-- Status.mark_shown does, as apply_overhead does. When only texts changed since the cache's last
-- full write it rewrites only those (see below); the cache then holds what the full write would
-- have written. Returns the number of slots in the cache. It allocates nothing once the cache has
-- made the slot records a write needs.
function Layout.write_overhead(cache, state, grid, label_row, revision)
	local n = state.n
	local status = STATUS

	-- Texts only, the rewrite a countdown's whole seconds cause. Under the key of the cache's last full
	-- write (its revision, label row and grid) and with the same active list, a full write would
	-- place the same entries in the same slots with the same icons, places and styles: they follow
	-- from the settings, the list and IS_DOT. Status.remark_shown gives the baseline every active
	-- entry's text and colour now, what mark_shown leaves while the shown set is the active one. While
	-- every drawn record's colour is the table it was written with (a mod colour replaced without a
	-- revision is caught here) and every text that changed went from one non-empty text to another
	-- (no record starts or stops drawing a text, no entry without a record gains one), only those
	-- texts, the font size and the box (with another length), the characters' count and the warnings
	-- (Status.warn_step) change.
	-- Any other case breaks to the full write below, which rewrites every record a break left
	-- patched. The check is against the cache's own records, never the state's baseline alone,
	-- which another writer (Layout.apply_overhead, a test) may also mark.
	if n > 0 and cache and n == cache.cn and cache.rev == revision and cache.row == label_row and cache.grid == grid then
		local list, c_list = state.list, cache.list
		local k = 1

		while k <= n and list[k] == c_list[k] do
			k = k + 1
		end

		if k > n and status.remark_shown(state) then
			local slots, at, shown_text, shown_color = cache.slots, cache.at, state.shown_text, state.shown_color
			local warn = state.warn
			local m, gl = cache.n, cache.gl

			for k2 = 1, n do
				local i = list[k2]
				local text, j = shown_text[i], at[i]
				-- Entry i's record: at[i] is set by every full write that draws i and never emptied, so
				-- it counts only while it is one of the last full write's records (j <= m) and still
				-- holds i. 0 (or nil, for an entry the cache was not made for) finds no record.
				local s = slots[j]

				if s and j <= m and s.e == i then
					local old = s.txt

					s.warn = warn[i]

					if shown_color[i] ~= s.col then
						break
					elseif old then
						if text ~= old then
							if text == "" then
								break
							end

							local length = #text

							-- Only another length can change the font size and the box.
							if length ~= #old then
								local p = status.present(state, i)

								s.fs = p.font_size
								s.wx = p.wide and (p.centered and s.x or s.x - WIDE_SHIFT) or false
								gl = gl + length - #old
							end

							s.txt = text
						end
					elseif text ~= "" then
						-- A record with an icon alone would draw a text.
						break
					end
				elseif text ~= "" then
					-- A placed slot that drew nothing would draw, or an entry without a slot has a text.
					break
				end

				-- The last entry passed: the cache holds what a full write would write.
				if k2 == n then
					cache.gl = gl
					state.applied_revision, state.applied_label_row = revision, label_row

					return m
				end
			end
		end
	end

	state.applied_revision, state.applied_label_row = revision, label_row

	-- Nothing to place: no slot draws. With nothing shown either, apply_overhead writes nothing.
	if n == 0 then
		if cache then
			cache.edge = false
			cache.n, cache.ni, cache.nt, cache.gl = 0, 0, 0, 0
			cache.cn = 0
		end

		if state.shown_n == 0 then
			state.dirty = false
		else
			status.mark_shown(state)
		end

		return 0
	end

	-- The placements are in placement order (the DoTs first), the passes in slot order: with a debuff
	-- the DoTs take the second row, so the slots are read back through `by`.
	local placed = pack_overhead(state.list, n, status.IS_DOT, W_ENTRY, W_SLOT)
	local by = W_BY

	for k = 1, placed do
		by[W_SLOT[k]] = W_ENTRY[k]
	end

	-- Each placed entry is presented and marked shown in one call (Status.present_marked, after
	-- Status.unmark); Status.mark_unplaced marks the others at the end.
	local present_marked = status.present_marked
	local xs, ys = grid.x, label_row and grid.y_label or grid.y
	local slots, made, at, warn = cache.slots, cache.made, cache.at, state.warn
	local m, ni, nt, gl = 0, 0, 0, 0
	local edge = false

	status.unmark(state)

	for slot = 1, SLOTS do
		local i = by[slot]

		if i ~= 0 then
			by[slot] = 0

			-- One shared record, valid until the next call: copied.
			local p = present_marked(state, i)
			local icon, text = p.icon, p.text

			if icon or text ~= "" then
				m = m + 1

				if m > made then
					made = m
					slots[m] = new_slot()
				end

				local s = slots[m]

				s.slot, s.x, s.y, s.e, s.col, s.warn = slot, xs[slot], ys[slot], i, p.color, warn[i]
				at[i] = m

				if icon then
					local color = p.color

					s.mat, s.ia, s.ir, s.ig, s.ib = icon, color[1], color[2], color[3], color[4]
					ni = ni + 1

					if p.edge then
						edge = m
					end
				else
					s.mat = false
				end

				if text ~= "" then
					local color = p.text_color
					local a, r, g, b = color[1], color[2], color[3], color[4]

					s.txt, s.fs, s.cen = text, p.font_size, p.centered
					s.wx = p.wide and (p.centered and s.x or s.x - WIDE_SHIFT) or false
					s.ta, s.tr, s.tg, s.tb = a, r, g, b
					s.ty = a == 255 and r == 255 and g == 255 and b == 0
					nt = nt + 1
					-- A string's length is O(1).
					gl = gl + #text
				else
					s.txt = false
				end
			end
		end
	end

	cache.made, cache.n, cache.ni, cache.nt, cache.gl = made, m, ni, nt, gl
	cache.edge = edge

	-- This write's key and active list, for the texts-only path.
	local list, c_list = state.list, cache.list

	for k = 1, n do
		c_list[k] = list[k]
	end

	cache.cn, cache.rev, cache.row, cache.grid = n, revision, label_row, grid
	-- Every active entry was written, placed or not (a ninth debuff has no slot): the baseline is
	-- what mark_shown leaves.
	status.mark_unplaced(state)

	return m
end

-- The boss writer's counters over the life of this load, for the tests, the offline bench and the
-- in-game harness (HealthbarsCore.lua's get_status hands out this module):
--   boss_writes   boss bar indicator widgets written (Layout.apply_boss calls that wrote)
--   boss_shrinks  boss writes whose row of placements was shrunk
local counters = { boss_writes = 0, boss_shrinks = 0 }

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
	local boss_wide = BOSS_WIDE

	local edge_style = style and style[Layout.BOSS_EDGE_ID]

	content.healthbars_edge_icon, content.healthbars_edge_slot = nil, nil

	if edge_style then
		edge_style.color[1] = 0
	end

	for slot = 1, SLOTS do
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local icon_style = style and style[icon_id]
		local icon_color = icon_style and icon_style.color
		local text_style = style and style[text_id]
		local text_color = text_style and text_style.text_color

		content[icon_id] = nil
		content[text_id] = ""
		boss_wide[slot] = false

		if icon_color then
			icon_color[1] = 0
		end

		if text_color then
			text_color[1] = 0
		end
	end
end

-- Every slot's position and box size in a boss bar's indicator widget. Slots before row_first: the
-- definition's two rows at full size (the expressions of Layout.boss_grid, so the same numbers bit for
-- bit), or with `lift` the same two rows BOSS_LIFT higher. From row_first on: one row, at BOSS_ABOVE_Y
-- with `above`, else the row nearest the bar (lifted with `lift`); at scale 1 from left_x at the full
-- stride (the definition's numbers again), else scaled from the bar's left end
-- (Layout.boss_row_scale). A text with a wide box (BOSS_WIDE) gets that at the same scale. Set on
-- every write, so a widget's layout follows from its last write alone.
-- left_x: the definition's slot 1 x, which Layout.apply_boss keeps in the widget's content from its
-- first write on, as a row from slot 1 moves slot 1.
local function place_boss_slots(style, left_x, above, row_first, scale, lift)
	local icon_ids, text_ids = BOSS_ICON_IDS, BOSS_TEXT_IDS
	local row_y = above and BOSS_ABOVE_Y or lift and BOSS_NEAR_Y_LIFTED or BOSS_NEAR_Y
	local half = ICON_SIZE * 0.5
	local row_left, row_size = left_x - half, ICON_SIZE * scale
	local boss_wide = BOSS_WIDE

	for slot = 1, SLOTS do
		local x, y, size

		if slot < row_first then
			x, y, size = left_x + (slot - 1) % COLS * STRIDE_X, lift and
				BOSS_BASE_Y_LIFTED + math_floor((slot - 1) / COLS) * STRIDE_Y or
				BOSS_BASE_Y + math_floor((slot - 1) / COLS) * STRIDE_Y, ICON_SIZE
		elseif scale == 1 then
			x, y, size = left_x + (slot - row_first) * STRIDE_X, row_y, ICON_SIZE
		else
			x, y, size = row_left + ((slot - row_first) * STRIDE_X + half) * scale, row_y, row_size
		end

		local icon_style, text_style = style[icon_ids[slot]], style[text_ids[slot]]

		if icon_style then
			local offset, box = icon_style.offset, icon_style.size

			offset[1], offset[2] = x, y

			if box then
				box[1], box[2] = size, size
			end
		end

		if text_style then
			local offset, box = text_style.offset, text_style.size
			local shift = boss_wide[slot]

			if shift then
				local s = slot < row_first and 1 or scale

				offset[1], offset[2] = x - shift * s, y

				if box then
					box[1], box[2] = TEXT_WIDE * s, size
				end
			else
				offset[1], offset[2] = x, y

				if box then
					box[1], box[2] = size, size
				end
			end
		end
	end
end

-- The dark edge under the icon in `slot` (false: no icon of this write has one), after place_boss_slots
-- put the slots into their places: the edge pass takes the icon's place, size, material and alpha, and
-- without one slot 1's place and alpha 0, so that it follows from the last write alone, as the slots do.
-- A widget without the pass (made by a load before it) gets no edge.
local function place_boss_edge(content, style, slot)
	local icon_id = BOSS_ICON_IDS[slot or 1]
	local edge_style, icon_style = style[Layout.BOSS_EDGE_ID], style[icon_id]

	if edge_style and icon_style then
		local offset, box, from, from_box = edge_style.offset, edge_style.size, icon_style.offset, icon_style.size

		offset[1], offset[2] = from[1], from[2]
		box[1], box[2] = from_box[1], from_box[2]

		if slot then
			edge_style.color[1] = icon_style.color[1]
			content.healthbars_edge_icon = content[icon_id]
			content.healthbars_edge_slot = slot
		end
	end
end

-- Puts a boss bar's widget into the look of Layout.OUTLINE, when it has another: with a shadow or an edge
-- behind the numbers the icons and the dark edge go one layer down, and the numbers' own shadow is off under
-- a dark edge, which replaces it. A widget that never had one keeps its definition's layers and shadows. A
-- widget without the pass (made by a load before it) gets neither.
local function set_boss_outline(content, style)
	local outline = Layout.OUTLINE

	if (content.healthbars_outline or 0) == outline or not style[Layout.BOSS_OUTLINE_ID] then
		return
	end

	local icon_z = outline == 0 and Layout.BOSS_Z or Layout.BOSS_Z - 1
	local edge_style = style[Layout.BOSS_EDGE_ID]

	for slot = 1, SLOTS do
		local icon_style, text_style = style[BOSS_ICON_IDS[slot]], style[BOSS_TEXT_IDS[slot]]

		if icon_style then
			icon_style.offset[3] = icon_z
		end

		if text_style then
			text_style.drop_shadow = outline ~= 2
		end
	end

	if edge_style then
		edge_style.offset[3] = icon_z - 1
	end

	content.healthbars_outline = outline
end

-- Writes a boss target's status state into a boss bar's indicator widget, unless the widget holds
-- that state's last write with the current settings and row key already. The slots are emptied,
-- each placed indicator gets its icon, text, colours, font size and alignment, and every slot its
-- position. key: the settings key (HealthbarsCore.lua passes the status engine's resolution count,
-- which moves on every resolution). Returns false when nothing was written, else the number of placed
-- slots; the writer sets widget.visible to whether that is above 0.
--
-- Every placed indicator gets a slot; a row that does not fit its bar's width at full size is shrunk
-- (Layout.boss_row_scale); every write sets every slot's position and box size, and each placed
-- slot's font size. The positions start from the bar's left end, slot 1's x at the widget's first
-- write, which the writer keeps in content.healthbars_left_x.
--
-- row, the row key:
--   true      only the row nearest the bar is used: another mod moved the bar into a lower row, or an
--             on-demand bar is off vanilla's centre anchor
--   false     the two rows: a top bar with its name and marks under the bar (Healthbars.lua), bars 3-6
--             on the centre anchor, and, in the fallback, a top bar without a known boss name
--   ROW_LIFT  ("lift") the two rows BOSS_LIFT higher: a top bar with its name under the bar over a
--             captain's Toughness bar; packed as the two rows, never by the name rule
--   a number  the fallback only: the boss name's left edge in the widget's frame; a top bar keeps the
--             two rows while they end left of it, else moves the indicators into one row above the
--             name (Layout.boss_name_mode); without the widget's healthbars_row_width, the two rows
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
--   state.applied_label_row == row                   with the current row key, compared by value
-- A new state (Status.new_state, applied_revision -1) is always written.
--
-- The record comes last: the widget is marked unwritten first, so a write that throws leaves it
-- drawing nothing (every pass needs the flag, HealthbarsCore.lua) and the next frame writes it again.
function Layout.apply_boss(widget, state, row, key)
	local content = widget.content

	if not state.dirty and content.healthbars_indicator_active == true and BOSS_WRITTEN[widget] == state.boss_stamp and
		state.applied_revision == key and state.applied_label_row == row then
		return false
	end

	content.healthbars_indicator_active = false

	local style = widget.style
	-- The bar's left end: slot 1's x at the widget's first write, kept in its content, as a row from
	-- slot 1 moves slot 1 afterwards. No write before that one moved it: a load before this rule (a hot
	-- reload keeps the widgets) started a shrunk row above the name at slot 2, so slot 1 stayed where
	-- the definition has it.
	local left_x = content.healthbars_left_x

	if left_x == nil then
		local slot1 = style and style[BOSS_ICON_IDS[1]]

		left_x = slot1 and slot1.offset and slot1.offset[1]
		content.healthbars_left_x = left_x
	end

	local n = state.n
	local lift = row == ROW_LIFT
	local placed, above = 0, false
	-- The row the placements may shrink in: its first slot (the row nearest the bar's, or the row above
	-- the name's) and its scale (1: full size, the definition's numbers).
	local row_first, scale = COLS + 1, 1
	-- The slot of the icon with a dark edge.
	local edge_slot = false

	clear_boss_slots(content, style)

	if n > 0 then
		local status = STATUS
		local place_entry, place_slot = PLACE_ENTRY, PLACE_SLOT
		local present = status.present
		local icon_ids, text_ids = BOSS_ICON_IDS, BOSS_TEXT_IDS
		local width = content.healthbars_row_width
		local boss_wide, warn_slot = BOSS_WIDE, state.warn_slot
		local upper

		placed, upper, row_first = pack_boss(state.list, n, status.IS_DOT, row == true, place_entry, place_slot)

		-- The name rule takes a number only (the fallback): true and ROW_LIFT never reach it.
		if row ~= true and row ~= ROW_LIFT and row and left_x and width then
			above = boss_name_mode(place_slot, placed, upper, left_x, row)
		end

		if above then
			row_first, upper = 1, 0
		end

		-- The row farther from the bar holds the DoTs, at most COLS, which fit the narrowest bar with two
		-- rows (228) at full size, so it never shrinks (test_layout).
		scale = boss_row_scale(placed - upper, width or DEFAULT_ROW_WIDTH)

		if scale ~= 1 then
			counters.boss_shrinks = counters.boss_shrinks + 1
		end

		for k = 1, placed do
			local slot, i = place_slot[k], place_entry[k]
			local p = present(state, i)
			local icon_id, text_id = icon_ids[slot], text_ids[slot]
			local icon_style, text_style = style[icon_id], style[text_id]

			warn_slot[i] = slot

			if text_style then
				write_text_style(text_style, p)

				if scale ~= 1 and slot >= row_first then
					text_style.font_size = p.font_size * scale
				end

				if p.wide then
					boss_wide[slot] = p.centered and 0 or WIDE_SHIFT
				end
			end

			if icon_style then
				copy_color(icon_style.color, p.color)
			end

			content[icon_id] = p.icon
			content[text_id] = p.text

			if p.edge and p.icon then
				edge_slot = slot
			end
		end
	end

	if left_x then
		place_boss_slots(style, left_x, above, row_first, scale, lift)
		place_boss_edge(content, style, edge_slot)
		set_boss_outline(content, style)
	end

	local stamp = boss_stamp + 1

	boss_stamp = stamp
	state.boss_stamp, BOSS_WRITTEN[widget] = stamp, stamp
	state.applied_revision, state.applied_label_row = key, row
	content.healthbars_indicator_active = true
	STATUS.mark_shown(state)
	widget.visible = placed > 0
	counters.boss_writes = counters.boss_writes + 1

	return placed
end

-- The icons of a boss bar's effects that are about to end (state.warned) at their brightness at the HUD's
-- time `t` (Layout.pulse), from the colours of the state's last write, which widget holds: call it after
-- Layout.apply_boss, in every frame. Without `alive`, a dying boss, at full brightness, as nobody renews
-- its effects. When a warning ends, the write it causes gives the icon its colour back.
function Layout.pulse_boss(widget, state, t, alive)
	local style, list, warn, warn_slot, colors = widget.style, state.list, state.warn, state.warn_slot, state.shown_color

	for k = 1, state.n do
		local i = list[k]
		local since = warn[i]

		if since then
			local icon_style, base = style[BOSS_ICON_IDS[warn_slot[i]]], colors[i]

			if icon_style and base then
				local color, light = icon_style.color, alive and Layout.pulse(t - since) or 1

				color[2], color[3], color[4] = base[2] * light, base[3] * light, base[4] * light
			end
		end
	end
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
