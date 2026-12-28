-- What must hold for overlapping healthbars with the nearest on top (HealthbarsDraw.lua's st.nearest), for
-- test_draw.lua and test_element.lua: which record each draw call of a frame belongs to, how the records'
-- layers lie on each other, and what the draw's list of drawn records may hold. Nothing here reads a layer or
-- a constant from the draw: the calls are told apart by their number and kind per record, worked out from the
-- record's fields, the order comes from the distances the caller gives, and a record's share of the layers from
-- how many are drawn.

local Stacking = {}

-- The HUD's panels start at this layer [src ui_hud_settings.lua:3].
Stacking.PANELS = 301
-- Records with a place of their own; with more drawn, the farthest ones share the lowest.
Stacking.PLACES = 29
-- The bars start at this layer, and one takes this many (parts_of: its background at 0 to its shield line at 5).
Stacking.FIRST, Stacking.BAR = 3, 6
-- The most layers a record gets for its texts and slots.
Stacking.MOST = 12

-- The layers each record has for its texts and slots in a frame that draws m records: as many as leave all of
-- them, over all the bars, below the HUD's panels, at most 12. As a damage number lies a layer above the next
-- newer one, it is also how many of a record's damage numbers stay below the next nearer record.
function Stacking.share(m)
	local places = math.min(m, Stacking.PLACES)
	local share = Stacking.MOST

	while Stacking.FIRST + places * (Stacking.BAR + share) > Stacking.PANELS do
		share = share - 1
	end

	return share
end

-- The calls record `e` makes when it is drawn, in their order: each one's kind (as support/draw_stubs.lua
-- names it), its group (bar, texts or slots), its layer over the record's pivot (0 at the pivot) in the order
-- of the records, and for a damage number its age (0 = the newest). To be taken before the frame, as a number
-- that runs out is drawn once more and then gone; or after it, with the damage numbers it drew (`n_num`).
-- options: text, grid (as Draw.draw gets them), no_font (the state has no font: icons only), outline (0, 1, 2:
-- Outlined numbers; 0 while the soft shadow's texture is not loaded).
function Stacking.parts_of(e, options, n_num)
	local parts, n = {}, 0

	local function add(kind, group, layer, age)
		n = n + 1
		parts[n] = { kind = kind, group = group, layer = layer, age = age or false }
	end

	if options.text and not options.no_font then
		for age = 0, (n_num or e.n_num) - 1 do
			add("text", "texts", 2 + age, age)
		end

		if e.dps_text then
			add("text", "texts", 2)
		end

		if e.label then
			add("text", "texts", 2)
		end
	end

	if e.bar_on then
		if e.w_b > 0 then
			add("rect", "bar", 0)
		end

		if e.w_g > 0 then
			add("rect", "bar", 2)
		end

		if e.w_h > 0 then
			add("rect", "bar", 3)
		end

		if e.w_s > 0 then
			add("rect", "bar", 5)
		end

		add("bitmap", "bar", 4)
	end

	if options.grid then
		local outline = options.outline or 0
		local icon = outline == 0 and 10 or 9

		for j = 1, e.g_n do
			local slot = e.grid.slots[j]

			if slot.mat then
				for _ = 1, e.grid.edge == j and 4 or 0 do
					add("bitmap", "slots", icon - 1)
				end

				add("bitmap", "slots", icon)
			end

			if slot.txt and not options.no_font then
				if outline == 1 then
					add("bitmap", "slots", 10)
				elseif outline == 2 then
					for _ = 1, 4 do
						add("text", "slots", 10)
					end
				end

				add("text", "slots", 11)
			end
		end
	end

	return parts
end

-- Whether a record in view with those fields is drawn at a HUD alpha of `hud_alpha`.
function Stacking.shows(e, options, hud_alpha)
	return e.vis > 0 and e.alpha * hud_alpha > 0 and
		(e.bar_on or options.text and not options.no_font and (e.n_num > 0 or e.dps_text or e.label) or options.grid and e.g_n > 0) and true or false
end

-- The frame's calls, record after record: calls[k] is the list of records[k]'s, each { part, z }, with the
-- start layer taken off. `records` are those drawn, in the order of the draw's list of records, each with its
-- `parts` (parts_of).
function Stacking.split(t, draws, records, start_layer, where)
	local calls, at = {}, 0

	for k = 1, #records do
		local parts, own = records[k].parts, {}

		for i = 1, #parts do
			at = at + 1

			local draw = draws[at]

			if not draw or draw.kind ~= parts[i].kind then
				t.fail(string.format("%s: call %d, part %d of record %d: a %s expected, got %s", where, at, i, k,
					parts[i].kind, draw and draw.kind or "none"))
			end

			own[i] = { part = parts[i], z = draw.pos[3] - start_layer }
		end

		calls[k] = own
	end

	t.eq(#draws, at, where .. ": the frame's calls")

	return calls
end

-- The frame drawn in the order of the records, as the world markers' were: 10 layers a record, at most 300,
-- from 3 on. It also shows that parts_of is right.
function Stacking.check_spawn_order(t, draws, records, start_layer, where)
	local calls = Stacking.split(t, draws, records, start_layer, where)

	for k = 1, #records do
		for i, call in ipairs(calls[k]) do
			local expected = 3 + math.min(10 * (k - 1), 300) + call.part.layer

			if call.z ~= expected then
				t.fail(string.format("%s: part %d of record %d: layer %s expected, got %s", where, i, k, expected, call.z))
			end
		end
	end
end

-- The frame drawn with the nearest on top. `records`: those drawn, each with `parts` and `d2`, its squared
-- distance from the camera. Checked:
--   the parts of a record's bar, its texts among themselves and its slots among themselves keep their layers to
--     each other;
--   a record's bar lies below every nearer record's bar, and its texts and slots below every nearer record's,
--     with as many damage numbers as fit its share (Stacking.share), for all pairs of records with a place of
--     their own; the others lie below those and share their layers;
--   every bar lies below every text and slot, whoever they belong to;
--   nothing reaches the HUD's panels but damage numbers beyond the share;
--   every layer is a whole number.
-- Two records at the same distance may lie either way, but one of them whole on the other.
-- Returns the records from the nearest to the farthest (their numbers in `records`), and the calls (split).
function Stacking.check(t, draws, records, start_layer, where)
	local calls = Stacking.split(t, draws, records, start_layer, where)
	local m = #records
	local share = Stacking.share(m)
	local ranks, layers = {}, {}
	local top_of_bars, bottom_of_rest = -math.huge, math.huge

	for k = 1, m do
		local own = { bar_low = math.huge, bar_high = -math.huge, low = math.huge, high = -math.huge }
		local pivots = {}

		for i, call in ipairs(calls[k]) do
			local part, z = call.part, call.z
			local pivot = z - part.layer
			local beyond = part.age and part.age >= share

			if z % 1 ~= 0 then
				t.fail(string.format("%s: record %d, part %d at layer %s", where, k, i, z))
			end

			if pivots[part.group] == nil then
				pivots[part.group] = pivot
			elseif pivots[part.group] ~= pivot then
				t.fail(string.format("%s: record %d, part %d: its %s are not in their order", where, k, i, part.group))
			end

			if part.group == "bar" then
				own.bar_low, own.bar_high = math.min(own.bar_low, z), math.max(own.bar_high, z)
			else
				own.low = math.min(own.low, z)
				bottom_of_rest = math.min(bottom_of_rest, z)

				if not beyond then
					own.high = math.max(own.high, z)
				end
			end

			if not beyond and z >= Stacking.PANELS then
				t.fail(string.format("%s: record %d, part %d reaches layer %s, the HUD's panels", where, k, i, z))
			end
		end

		top_of_bars = math.max(top_of_bars, own.bar_high)
		own.pivots = pivots
		layers[k], ranks[k] = own, k
	end

	if m > 0 and not (top_of_bars < bottom_of_rest) then
		t.fail(string.format("%s: a bar at layer %s, a text or slot at %s", where, top_of_bars, bottom_of_rest))
	end

	table.sort(ranks, function(a, b)
		local da, db = records[a].d2, records[b].d2
		local pivot_a, pivot_b = layers[a].pivots, layers[b].pivots

		if da ~= db then
			return da < db
		end

		-- Equally near: the one on top first, by the bars when both have one.
		local band = pivot_a.bar and pivot_b.bar and "bar" or pivot_a.texts and pivot_b.texts and "texts" or "slots"

		pivot_a, pivot_b = pivot_a[band] or 0, pivot_b[band] or 0

		if pivot_a ~= pivot_b then
			return pivot_a > pivot_b
		end

		return a < b
	end)

	-- The lowest layer of each band so far, from the nearest record on: every farther one lies below it.
	local own_places = m <= Stacking.PLACES and m or Stacking.PLACES - 1
	local bar_floor, floor = math.huge, math.huge
	local shared = {}

	for rank = 1, m do
		local own = layers[ranks[rank]]

		if not (own.bar_high < bar_floor) or not (own.high < floor) then
			t.fail(string.format("%s: the %d. nearest of %d (record %d): its bar reaches layer %s, its texts and slots, up to %d numbers, %s; the nearer ones' start at %s and %s",
				where, rank, m, ranks[rank], own.bar_high, share, own.high, bar_floor, floor))
		end

		if rank <= own_places then
			bar_floor, floor = math.min(bar_floor, own.bar_low), math.min(floor, own.low)
		else
			for group, pivot in pairs(own.pivots) do
				shared[group] = shared[group] or pivot
				t.eq(pivot, shared[group], where .. ": the " .. group .. " of the farthest ones share their layers")
			end
		end
	end

	return ranks, calls
end

-- What of a record a farther one's damage numbers may not cover: its label, DPS report, icons and stack numbers.
-- For each record with a place of its own but the nearest, by its number in `records`: which of its damage numbers
-- is the first at or over any of those of a nearer record, whatever its share (1 = its newest number; false =
-- none). `ranks` and `calls` as Stacking.check returns them.
function Stacking.first_over(ranks, calls)
	local m = #ranks
	local own_places = m <= Stacking.PLACES and m or Stacking.PLACES - 1
	local floor, first = math.huge, {}

	for rank = 1, own_places do
		local k = ranks[rank]
		local low = math.huge

		if rank > 1 then
			first[k] = false
		end

		for _, call in ipairs(calls[k]) do
			local age = call.part.age

			if age then
				-- The newest comes first, so the first one found is it.
				if call.z >= floor and not first[k] then
					first[k] = age + 1
				end
			elseif call.part.group ~= "bar" then
				low = math.min(low, call.z)
			end
		end

		floor = math.min(floor, low)
	end

	return first
end

-- The draw state's list after a frame that drew `entries` (in the order of its records): each of them once,
-- the nearest first, and nothing else, neither in the list nor in the frame's own array, and nothing past
-- `peak`, the most records drawn in one frame so far.
function Stacking.check_list(t, st, entries, peak, where)
	local n = #entries
	local expected, seen = {}, {}

	for i = 1, n do
		expected[entries[i]] = i
	end

	if st.n_order ~= n then
		t.fail(string.format("%s: %d records drawn, %s in the list", where, n, st.n_order))
	end

	for i = 1, n do
		local e = st.order[i]

		if not expected[e] then
			t.fail(string.format("%s: number %d of the list was not drawn", where, i))
		elseif seen[e] then
			t.fail(string.format("%s: number %d of the list is number %d again", where, i, seen[e]))
		elseif i > 1 and st.order[i - 1].d2 > e.d2 then
			t.fail(string.format("%s: number %d of the list is nearer than the one before it", where, i))
		elseif st.drawn[i] ~= entries[i] then
			t.fail(string.format("%s: number %d of the frame's records", where, i))
		end

		seen[e] = i
	end

	Stacking.check_rest(t, st, n, peak, where)
end

-- Nothing is kept past the first n of both arrays, and they never held more than `peak`.
function Stacking.check_rest(t, st, n, peak, where)
	for _, name in ipairs({ "order", "drawn" }) do
		for i, e in pairs(st[name]) do
			if i > n and e or i > peak then
				t.fail(string.format("%s: %s[%s] = %s with %d records drawn, at most %d so far", where, name, tostring(i),
					tostring(e), n, peak))
			end
		end
	end
end

return Stacking
