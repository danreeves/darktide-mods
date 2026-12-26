--- Where the DoT and debuff indicators go above an enemy's bar and around a boss bar, and what fills their slots.
-- HealthbarsCore.lua loads this file once, as every mod:io_dofile makes a separate instance, and builds the boss bars'
-- widgets from it. What an indicator shows comes from HealthbarsStatus.lua (Status.present).
-- Above an enemy's bar, slot 1 starts the row nearest the bar and slot 9 the row above it. Around a boss bar, slot 9
-- starts the row nearest the bar and slot 1 the one farther from it.

local math_floor = math.floor

local Layout = {}

--- Layers: an enemy's icons and texts lie above its bar's (0 to 5), a boss bar's above the boss element's widgets.
Layout.ICON_Z = 10
Layout.TEXT_Z = 11
Layout.BOSS_Z = 100

--- The dark edge under some icons (Status.EDGED): four black copies, moved to the corners by EDGE_SHARE of its size.
-- A boss bar's widget has a single pass for it, BOSS_EDGE_ID, which the writer puts under the icon.
Layout.EDGE_Z = 9
Layout.EDGE_SHARE = 0.03
Layout.BOSS_EDGE_ID = "healthbars_icon_edge"

--- The setting Outlined numbers: 0 off, 1 a soft shadow behind each number, 2 a dark edge around each.
-- HealthbarsCore.lua sets it. With 1 and 2 the icons and their dark edge go one layer down to make room for it.
Layout.OUTLINE = 0
Layout.OUTLINES = { soft_shadow = 1, full_edge = 2 }

--- The soft shadow: SOFT_CHAR (per character) and SOFT_HEIGHT are the number's size as shares of its font size.
-- SOFT_PAD units go on top both ways, then all of it times SOFT_SIZE, as the spot fades out towards its rim.
-- SOFT_RISE is how far a bottom-aligned number's middle is above the slot's lower edge, also a share (measured).
Layout.SOFT_MATERIAL = "content/ui/materials/masks/gradient_radial"
Layout.SOFT_ALPHA = 255
Layout.SOFT_CHAR = 0.6
Layout.SOFT_HEIGHT = 0.72
Layout.SOFT_PAD = 14
Layout.SOFT_SIZE = 1.4
Layout.SOFT_RISE = 0.66

--- Returns the brightness of an icon whose effect is about to end: down to 45 % and back once a second.
-- It starts at full brightness, so a warning that only lasts a poll or two isn't seen.
-- number: age seconds since the warning began
-- treturn: number factor for the icon's RGB, as a fading healthbar already changes the alpha
Layout.pulse = function(age)
	return 0.725 + 0.275 * math.cos(age * 6.283185307179586)
end

--- A boss bar's indicator widget has one pass that draws the shadows or edges of all its numbers.
Layout.BOSS_OUTLINE_ID = "healthbars_number_outline"

local SLOTS, COLS, ICON_SIZE, STRIDE_X, STRIDE_Y, BAR_MARGIN_Y, LABEL_ROW_SHIFT, BOSS_BASE_Y
local BOSS_NAME_Y, BOSS_ABOVE_Y, NAME_MARGIN

--- DEFAULT_ROW_WIDTH is for a boss widget without its own healthbars_row_width: COLS slots at full size.
local GAP_X, BOSS_NEAR_Y, DEFAULT_ROW_WIDTH

--- The box of a text that is too wide for its slot (Status.present's wide): the slot and the gap beside it.
-- A pass is centred on its offset, so a right-aligned text moves WIDE_SHIFT left to keep its right edge.
local TEXT_WIDE, WIDE_SHIFT

--- How much higher a top bar's two rows sit over a captain's Toughness bar, and the two rows' y there.
local BOSS_LIFT, BOSS_BASE_Y_LIFTED, BOSS_NEAR_Y_LIFTED
local ICON_IDS, TEXT_IDS, BOSS_ICON_IDS, BOSS_TEXT_IDS

--- The row key of a top bar's two rows lifted by BOSS_LIFT (Layout.apply_boss).
local ROW_LIFT = "lift"

Layout.ROW_LIFT = ROW_LIFT

--- The status engine (deps.status). Read its IS_DOT and COUNT only on use, as Status.init runs after Layout.init.
local STATUS

--- overhead_grid's results by bar width, then height.
local OVERHEAD_GRIDS = {}

--- The writers' placements (entry, slot), filled by the packers on every write.
local PLACE_ENTRY, PLACE_SLOT = {}, {}

--- write_overhead's placements, and in W_BY the entry of each slot (0: none), emptied again as it is read.
local W_ENTRY, W_SLOT, W_BY = {}, {}, {}

--- Per slot, how far left of it a wide text's box is centred at full size, or false for the slot's own box.
-- clear_boss_slots, Layout.apply_boss and place_boss_slots empty, fill and read it within one write.
local BOSS_WIDE = {}

--- Sets the measures and the slots' ids. This file calls it with the defaults, HealthbarsCore.lua with its own.
-- In UI units, negative y up. label_row_shift raises the rows for an info label, boss_base_y is the boss row farther
-- from the bar, boss_name_y the middle of a top boss's name and name_margin the least gap between a row and that name.
-- ?tab: deps measures that differ from the defaults, and `status`, the status engine, which the writers need
-- treturn: tab Layout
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

--- Returns the slots' places above an enemy's bar, from the bar's centre.
-- Made once per bar size and shared, so never write to it.
-- number: bar_width bar's width in UI units
-- number: bar_height bar's height in UI units
-- treturn: tab arrays x, y and y_label, the y while the info label takes the row above the bar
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

--- Returns the slots' places around a boss bar for a widget definition, in a new table each time.
-- number: bar_width bar's width in UI units
-- number: center_x x of the bar's centre
-- treturn: tab arrays x and y
function Layout.boss_grid(bar_width, center_x)
	local left_x = center_x - bar_width * 0.5 + ICON_SIZE * 0.5
	local x, y = {}, {}

	for i = 1, SLOTS do
		x[i] = left_x + (i - 1) % COLS * STRIDE_X
		y[i] = BOSS_BASE_Y + math_floor((i - 1) / COLS) * STRIDE_Y
	end

	return { x = x, y = y }
end

--- Returns the scale that fits a boss bar's row to its bar: 1 while it fits at full size, else as small as needed.
-- int: count indicators in the row, at least 1
-- number: width bar's width in UI units
-- treturn: number
function Layout.boss_row_scale(count, width)
	local needed = count * STRIDE_X - GAP_X

	if needed <= width then
		return 1
	end

	return width / needed
end

--- Gives the active entries their slots above an enemy's bar: debuffs 1-8 and DoTs 9-16, or DoTs 1-8 without debuffs.
-- A ninth debuff or DoT gets no slot.
-- tab: list active entries, the DoTs first
-- int: n number of active entries
-- tab: is_dot whether an entry is a DoT, by entry
-- tab: out_entry takes the entry of each placement
-- tab: out_slot takes the slot of each placement
-- treturn: int number of placements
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

--- Gives the active entries their slots around a boss bar. Every entry gets one.
-- DoTs go to the row farther from the bar and debuffs to the nearer one. Without debuffs the DoTs take the nearer one.
-- The nearer row starts at slot 9 while it holds up to 8, else it ends at slot 16.
-- tab: list active entries
-- int: n number of active entries, at most 16
-- tab: is_dot whether an entry is a DoT, by entry
-- bool: single_row whether only the nearer row has room, which then holds the DoTs and after them the debuffs
-- tab: out_entry takes the entry of each placement
-- tab: out_slot takes the slot of each placement
-- treturn: int number of placements
-- treturn: int how many of them are in the farther row
-- treturn: int first slot of the nearer row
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

--- Moves a top boss bar's two rows into one row above the boss's name, if the longer one would reach the name.
-- Only for a name that Healthbars couldn't move under the bar: the game draws it between the two rows.
-- tab: out_slot slots from pack_boss, on a move rewritten to 1, 2, 3 and so on
-- int: placed number of placements
-- int: upper how many of them are in the row farther from the bar
-- number: left_x x of the rows' first slots
-- number: name_left x of the name's left edge
-- treturn: bool whether they moved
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

local pack_overhead, pack_boss, boss_name_mode = Layout.pack_overhead, Layout.pack_boss, Layout.boss_name_mode
local boss_row_scale = Layout.boss_row_scale

--- Copies an ARGB colour's channels into another colour.
-- tab: destination colour to write to
-- tab: source colour to copy
local function copy_color(destination, source)
	destination[1], destination[2], destination[3], destination[4] = source[1], source[2], source[3], source[4]
end

--- Writes the box's size, the alignment, the font size and the colour of a slot's text, but not its place.
-- tab: text_style style of the text pass
-- tab: p what Status.present returned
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

--- Writes a status state into the slots of a world marker's widget.
-- Only the tests still use it, to check Layout.write_overhead against.
-- Call it when the state is dirty, or when the revision or the label row differs from the state's last write.
-- tab: content widget's content
-- tab: style widget's styles
-- tab: state status state
-- tab: grid slots' places from Layout.overhead_grid
-- bool: label_row whether the info label takes the row above the bar
-- number: revision settings revision
-- treturn: int number of placed indicators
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

--- Empties the slots of a world marker's widget. Only the tests still use it.
-- tab: content widget's content
-- ?tab: state status state to mark as showing nothing, cleared by the caller first (Status.clear)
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

--- Makes an empty slot cache, which Layout.write_overhead fills and HealthbarsDraw.lua draws from.
-- slots[1..n] draw something, in slot order; ni, nt and gl count their icons, texts and characters.
-- edge is the index of the icon with a dark edge, or false. made counts the slot records, which are kept for reuse.
-- cn, list, rev, row and grid are the key of the last full write, and at[i] is the index of entry i's record in it.
-- treturn: tab
function Layout.new_overhead_cache()
	local list, at = {}, {}

	-- A write that an error cut short leaves entries here, and the first write after it comes with a new cache
	for slot = 1, SLOTS do
		W_BY[slot] = 0
	end

	-- As long as they can get, so a write grows no table
	for i = 1, STATUS and STATUS.COUNT or SLOTS do
		list[i], at[i] = 0, 0
	end

	return { slots = {}, made = 0, n = 0, ni = 0, nt = 0, gl = 0, edge = false, cn = 0, list = list, at = at, rev = false,
		row = false, grid = false }
end

--- Empties a slot cache. Its records stay for reuse, but keep no material or text.
-- ?tab: cache slot cache, nil or false for none
-- ?tab: state status state to mark as showing nothing, cleared by the caller first (Status.clear)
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

--- Makes an empty slot record for a slot cache: a placed indicator's icon and text.
-- mat and txt are false for none, ia to ib and ta to tb their ARGB, wx the x of the text's wide box or false, and warn
-- the HUD's time from which the icon pulses or false. e and col are only for write_overhead's texts-only rewrite,
-- ty (the text is the status yellow) only for the tests.
-- treturn: tab
local function new_slot()
	return { slot = 0, x = 0, y = 0, mat = false, ia = 0, ir = 0, ig = 0, ib = 0, txt = false, fs = 0, cen = false,
		wx = false, ty = false, ta = 0, tr = 0, tg = 0, tb = 0, warn = false, e = 0, col = false }
end

--- Writes a status state into a slot cache for the draw. Call it under Layout.apply_overhead's condition.
-- If only texts changed since the last full write, as a countdown does every second, it rewrites only those.
-- ?tab: cache slot cache, nil or false only while nothing is active
-- tab: state status state
-- tab: grid slots' places from Layout.overhead_grid
-- bool: label_row whether the info label takes the row above the bar
-- number: revision settings revision
-- treturn: int number of slots that draw something
function Layout.write_overhead(cache, state, grid, label_row, revision)
	local n = state.n
	local status = STATUS

	-- Texts only: with the same key and active list a full write would put the same icons into the same slots. A break
	-- goes on to the full write, which also repairs records changed until then. Compare with the cache's own records, not
	-- the state's shown ones alone, as another writer may have marked those.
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
				-- at[i] is never emptied, so it counts only for a record of the last full write that still holds entry i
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

				if k2 == n then
					cache.gl = gl
					state.applied_revision, state.applied_label_row = revision, label_row

					return m
				end
			end
		end
	end

	state.applied_revision, state.applied_label_row = revision, label_row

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

	-- Placed with the DoTs first but drawn in slot order, so the slots are read back through `by`
	local placed = pack_overhead(state.list, n, status.IS_DOT, W_ENTRY, W_SLOT)
	local by = W_BY

	for k = 1, placed do
		by[W_SLOT[k]] = W_ENTRY[k]
	end

	-- Keep the order: unmark, present_marked for each placed entry, mark_unplaced at the end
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
					gl = gl + #text
				else
					s.txt = false
				end
			end
		end
	end

	cache.made, cache.n, cache.ni, cache.nt, cache.gl = made, m, ni, nt, gl
	cache.edge = edge

	local list, c_list = state.list, cache.list

	for k = 1, n do
		c_list[k] = list[k]
	end

	cache.cn, cache.rev, cache.row, cache.grid = n, revision, label_row, grid
	status.mark_unplaced(state)

	return m
end

--- Boss bar widgets written, and how many of them with a shrunk row. For the tests and benches.
local counters = { boss_writes = 0, boss_shrinks = 0 }

Layout.counters = counters

--- The number of the last boss write, and of the write that each boss widget holds.
-- It tells whether a widget still shows its boss's last write after the boss was on another bar in between.
local boss_stamp = 0
local BOSS_WRITTEN = setmetatable({}, { __mode = "k" })

--- Empties a boss widget's slots: no icons and texts, and their colours at alpha 0.
-- tab: content widget's content
-- ?tab: style widget's styles, which another HUD's stand-in may lack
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

--- Sets every slot's place and box size in a boss widget, so its layout follows from the last write alone.
-- Slots before row_first get the definition's places. Those from it on form the row that scales, from the bar's left end.
-- tab: style widget's styles
-- number: left_x slot 1's x in the definition
-- bool: above whether that row goes above the boss's name instead of nearest the bar
-- int: row_first that row's first slot
-- number: scale that row's scale, 1 for full size
-- bool: lift whether the rows sit BOSS_LIFT higher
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

--- Gives a boss widget's dark edge the place, size, material and alpha of the icon it belongs to.
-- Call it after place_boss_slots. Without an icon it only goes back to slot 1, as clear_boss_slots has hidden it.
-- tab: content widget's content
-- tab: style widget's styles
-- ?int: slot icon's slot, false for none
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

--- Gives a boss widget the layers and the drop shadows for Layout.OUTLINE, if it has those of another value.
-- The numbers' own drop shadow is off under a dark edge, which replaces it.
-- tab: content widget's content
-- tab: style widget's styles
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

--- Writes a boss's status state into its bar's indicator widget, unless the widget already holds just that.
-- The widget is marked inactive first, which hides all its passes, so a write that throws is made again next frame.
-- Row keys: false for both rows, true for only the row nearest the bar, ROW_LIFT for both over a captain's Toughness
-- bar, or the left edge of a boss name that couldn't be moved under the bar (Layout.boss_name_mode).
-- tab: widget indicator widget
-- tab: state boss's status state
-- param: row row key
-- number: key settings key, which changes each time the status engine resolves the settings
-- treturn: ?int number of placed indicators, false if nothing was written
function Layout.apply_boss(widget, state, row, key)
	local content = widget.content

	if not state.dirty and content.healthbars_indicator_active == true and BOSS_WRITTEN[widget] == state.boss_stamp and
		state.applied_revision == key and state.applied_label_row == row then
		return false
	end

	content.healthbars_indicator_active = false

	local style = widget.style
	-- Slot 1's x at the first write: keep it, as a row that starts at slot 1 can move that slot
	local left_x = content.healthbars_left_x

	if left_x == nil then
		local slot1 = style and style[BOSS_ICON_IDS[1]]

		left_x = slot1 and slot1.offset and slot1.offset[1]
		content.healthbars_left_x = left_x
	end

	local n = state.n
	local lift = row == ROW_LIFT
	local placed, above = 0, false
	-- First slot and scale of the row that may shrink
	local row_first, scale = COLS + 1, 1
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

		if row ~= true and row ~= ROW_LIFT and row and left_x and width then
			above = boss_name_mode(place_slot, placed, upper, left_x, row)
		end

		if above then
			row_first, upper = 1, 0
		end

		-- The farther row never shrinks: it holds at most 8 DoTs, which fit even the narrowest bar with two rows (228)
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

--- Pulses a boss bar's icons whose effects are about to end. Call it every frame, after Layout.apply_boss.
-- The write that a warning's end causes gives the icon its colour back.
-- tab: widget indicator widget, which holds the state's last write
-- tab: state boss's status state
-- number: t HUD's time
-- ?bool: alive whether the boss is alive; the icons of a dying one stay at full brightness, as nobody renews its effects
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

--- Hides a boss bar's indicator widget and empties its slots. The next Layout.apply_boss then writes it again.
-- ?tab: widget indicator widget, possibly without content
function Layout.hide_boss(widget)
	if not widget then
		return
	end

	local content = widget.content

	if not content then
		widget.visible = false

		return
	end

	-- A failed write may have left slots filled here, but no pass draws them and the next write empties them first
	if widget.visible == false and content.healthbars_indicator_active == false then
		return
	end

	widget.visible = false
	content.healthbars_indicator_active = false
	clear_boss_slots(content, widget.style)
end

return Layout.init()
