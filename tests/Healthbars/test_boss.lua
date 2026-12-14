-- The DoT and debuff indicators on the boss health bars, run on the game's own HudElementBossHealth
-- (support/boss_world.lua: the element, its definitions and settings from a copy of the game's
-- source, with Healthbars loaded and its hooks dispatched as DMF does). Needs the game source; every
-- test is skipped without it.
--
-- After every frame, check_bars holds for every element of the world: each bar the element draws
-- (hud_element_boss_health.lua:391-405) shows its own target, and its indicator widget holds what a
-- fresh write of that target's status state gives (BossWorld:fresh_write: a new widget from the
-- same definition, written by the same Layout.apply_boss), or is hidden while the indicators are off.
-- Each boss carries its own effects (boss k has k stacks of Bleed), so a bar that shows another
-- boss's state fails.
--
-- The write rule (Layout.apply_boss, increment 8c): quiet frames write nothing, and each trigger writes
-- each bar it affects once, counted by the layout's counters around a frame (check_bars' own fresh
-- writes go through the same counters, so they are left out). The allocation test covers Healthbars'
-- update handler, called directly.
--
-- The top bars' adaptive layout (increment 8e): with the world's name_width option the boss names
-- have widths, and a top bar's fresh write uses the row key BossWorld:name_left gives from vanilla's
-- data; check_bars then also checks that no indicator meets the name, and that the indicators are
-- above the name only when the two rows would reach it. Without the option nothing measures, and
-- every top bar keeps its two rows.
--
-- Bars 3-6 (increment 8d): vanilla's on-demand groups 4 and up (Darktide 1.14) get an indicator
-- widget of Healthbars' own (Healthbars.lua's update hook), checked by check_bars as the static
-- groups' are, and on its bar's node and offset.
--
-- Nothing left out (8f): check_bars also checks that the fresh write placed every indicator of the
-- state and that the bar's rows fit it (check_rows): every icon within the bar's width, none on
-- another, full size while a row fits, else shrunk just enough; slot 1 where the definition has it.
--
-- Two rows on bars 3-6 (8g): an on-demand bar's fresh write uses the row key dynamic_row gives from
-- vanilla's data (the two rows on the centre anchor, one row off it), and check_rows also checks that
-- its boxes end 2 or more above its toughness bar's background.
--
-- Bars 3 and 4 below grudge marks (8h): check_bars also checks every on-demand group's place: its
-- health and toughness bars where vanilla's layout puts them, moved down by expected_push while the top
-- double bar above shows grudge marks (vanilla's own count), and Healthbars' indicator widget with them.
--
-- The last test runs the offline bench's boss scene (scripts/bench/healthbars, boss=N) as a script:
-- it runs, prints its boss numbers, and its recordings are the same in every process.

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local BossWorld

-- Names the widths() of a test had no width for (see widths).
local unknown_names = {}

local function world_of(t, options)
	BossWorld = BossWorld or support(t, "boss_world")

	for i = #unknown_names, 1, -1 do
		unknown_names[i] = nil
	end

	return BossWorld.new(t, options)
end

-- A name_width option for the world: each boss name's width by its breed. The drawn text is the
-- bytes EE 80 9E (a glyph), a space and the breed's display name, which the tests' Localize leaves
-- as "<unlocalized loc_breed_display_name_<breed>>" (support/env.lua; hud_element_boss_health.lua:
-- 138, 174). A breed without a width throws, which the mod takes as a failed measurement, so
-- check_bars fails the test on it (unknown_names).
local function widths(map)
	return function(text)
		local breed = type(text) == "string" and text:match("loc_breed_display_name_([%w_]+)")
		local width = breed and map[breed]

		if not width then
			unknown_names[#unknown_names + 1] = tostring(text)

			error("widths: no width for " .. tostring(text))
		end

		return width
	end
end

-- The drawn widths of the tests' boss names (in the game, from the compatibility report's
-- measurements: Plague Ogryn 137, renegade_captain 227, a named Pack Master 340).
local NARROW, WIDE = 137, 340

-- A top bar's name box in y: font 22 at line spacing 1.2 on one line, centred 48 above the bar.
local NAME_TOP, NAME_BOTTOM = -48 - 22 * 1.2 * 0.5, -48 + 22 * 1.2 * 0.5

-- Adds `count` bosses of `breed` (default Plague Ogryns), boss k with k stacks of Bleed plus
-- `extra(k)`'s buffs, and starts their encounters in order. Returns their units.
local function bosses(world, count, breed, first)
	local units = {}

	for k = 1, count do
		local index = (first or 1) + k - 1
		local unit = world:add_boss(breed or BossWorld.BREEDS.plague_ogryn)

		world:add_buff(unit, "bleed", index)

		if index % 3 == 0 then
			world:add_buff(unit, "rending_debuff", 2)
		end

		world:start(unit)
		units[k] = unit
	end

	return units
end

-- The text of the bleed slot of a boss indicator widget, or nil.
local function bleed_text(world, widget)
	local content = widget.content
	local icon = world.mod.textures.bleed

	for slot = 1, 16 do
		if content["boss_status_icon_" .. slot] == icon then
			return content["boss_status_stacks_" .. slot]
		end
	end

	return nil
end

-- Whether the mod shows the boss indicators now (the gates of update_vanilla_boss_indicator that do
-- not depend on the target).
local function indicators_on(world)
	local mod = world.mod

	return mod._enabled ~= false and world.env.settings.show_vanilla_boss_bar_indicators == true and
		not mod._inactive_outside_psykhanium and not mod._psykhanium_vanilla_only
end

-- Whether a boss indicator widget's slot shows something: an icon or a text.
local function occupied(widget, slot)
	local content = widget.content

	return content["boss_status_icon_" .. slot] ~= nil or (content["boss_status_stacks_" .. slot] or "") ~= ""
end

-- Whether a boss indicator widget shows its indicators in the row above the name (y -77).
local function above_name(widget)
	for slot = 1, 16 do
		if occupied(widget, slot) then
			return widget.style["boss_status_icon_" .. slot].offset[2] == -77
		end
	end

	return false
end

-- Debuffs of the fixtures' buff templates, each an indicator of its own on the world's bosses; with the
-- DoTs, every indicator they can show at once: 6 DoTs and 6 debuffs (Brittleness applies to armoured
-- breeds only, HealthbarsStatus.lua's relevance, and the world's breeds have no armour type).
local DEBUFFS = { "increase_damage_taken", "shock_effect", "increase_damage_received_while_staggered",
	"increase_impact_received_while_staggered", "psyker_force_staff_quick_attack_debuff",
	"adamant_staggering_enemies_take_more_damage" }
local ALL_EFFECTS = { "bleed", "flamer_assault", "warp_fire", "bleed_long", "phosphor_burn",
	"exploding_toxin_interval_buff" }

for i = 1, #DEBUFFS do
	ALL_EFFECTS[#ALL_EFFECTS + 1] = DEBUFFS[i]
end

-- The widget's slot styles against a fresh write's: a slot that shows something field for field; an
-- empty one only where it is and that it is transparent. An emptied slot keeps the colours, font size
-- and alignment of what it showed last (Layout.apply_boss empties a slot by its content and alpha), and
-- no pass draws it (each needs its content); since the top bars' slots move between the two rows and
-- the row above the name, a slot is often emptied that a fresh write never filled.
local function same_slot_styles(t, widget, fresh, where)
	local style, fresh_style = widget.style, fresh.style

	for id in pairs(style) do
		t.ok(fresh_style[id] ~= nil, where .. ": style " .. id .. " not in a fresh write")
	end

	for id, expected in pairs(fresh_style) do
		local slot = tonumber(id:match("^boss_status_[%a]+_(%d+)$"))
		local actual = style[id]

		if slot and not occupied(fresh, slot) then
			t.same(actual.offset, expected.offset, where .. ": empty " .. id .. " offset")
			t.same(actual.size, expected.size, where .. ": empty " .. id .. " size")
			t.eq((actual.color or actual.text_color)[1], (expected.color or expected.text_color)[1],
				where .. ": empty " .. id .. " alpha")
		else
			t.same(actual, expected, where .. ": style " .. id)
		end
	end
end

-- A top bar written with the boss name's left edge `row` (`width` wide): no indicator's box (25 x 25,
-- or smaller in a shrunk row) meets the name's, and the indicators are above the name only when the
-- two rows would reach it: the longer of the two rows that the state's indicators fill (with any
-- debuff, the DoTs over the bar and the debuffs by it; without, the DoTs by the bar) ends, at full
-- size, less than 4 units left of the name.
local function check_name_clear(t, world, widget, state, row, width, where)
	local Status = world:status()
	local style = widget.style
	local above = false

	for slot = 1, 16 do
		if occupied(widget, slot) then
			local icon = style["boss_status_icon_" .. slot]
			local x, y, half = icon.offset[1], icon.offset[2], icon.size[1] * 0.5

			t.ok(not (x - half < row + width and x + half > row and y - half < NAME_BOTTOM and y + half > NAME_TOP),
				string.format("%s: slot %d at %s, %s meets the name from %s, %s wide", where, slot, x, y, row, width))
			above = above or y == -77
		end
	end

	if above then
		local dots, debuffs = 0, 0

		for k = 1, state.n do
			if Status.IS_DOT[state.list[k]] then
				dots = dots + 1
			else
				debuffs = debuffs + 1
			end
		end

		local k = debuffs > 0 and math.max(dots, debuffs) or dots
		local left_x = world.definition_of[widget].style.boss_status_icon_1.offset[1]

		t.ok(left_x + 29 * (k - 1) + 16.5 > row, string.format("%s: above the name, though %d per row fit", where, k))
	end
end

-- The row key of an on-demand bar's indicator widget (bars 3-6), from vanilla's data alone: one row
-- (true) on another node than the centre anchor, else the two rows (false), under a top bar's grudge
-- marks too, as bars 3 and 4 then move down below them (expected_push).
local function dynamic_row(world, element, group)
	return group.health.scenegraph_id ~= "extra_anchor_center"
end

-- How far an on-demand group sits below vanilla's place (8h), from vanilla's data alone: on the centre
-- anchor, while Healthbars' own indicator widget is on the group and the indicators are shown, a group
-- under a top double bar moves down by 9, 26 or 43 for that bar's 1, 2 or 3 grudge marks (its target's
-- num_grudge_marks, vanilla's count), 0 otherwise. With three or more bosses the top bars are the
-- double ones, groups 2 and 3, 305 wide on either side of the 640 bar's centre (from -320 to -15 and
-- from 15 to 320; Settings.size and size_small); the on-demand bar's centre is its health widget's x
-- offset on the centred node. The sizes: at 1920x1080 and HUD scale 100 % the upper row's boxes start
-- at 109.5 (the node at 183, the row 61 above it, 25 high), and the k-th mark label's text ends at
-- about 116, 133 and 150 (FT-22's screenshots), so the row starts 2 or more below the last label.
local MARK_PUSH = { 9, 26, 43 }

local function expected_push(world, element, group)
	local health = group.health
	local widget = world:indicator(group)

	if health.scenegraph_id ~= "extra_anchor_center" or not widget or widget.content.healthbars_dynamic ~= true or
		not indicators_on(world) then
		return 0
	end

	local x = health.offset[1]
	local half, small = world.Settings.size[1] * 0.5, world.Settings.size_small[1]

	for _, bar in ipairs(world:mapping(element)) do
		if bar.index == 2 and x > -half and x < -half + small or bar.index == 3 and x < half and x > half - small then
			local marks = bar.target.num_grudge_marks or 0

			return marks > 0 and MARK_PUSH[math.min(marks, 3)] or 0
		end
	end

	return 0
end

-- A boss indicator widget's occupied slots against its bar: each icon's box within the bar, from its
-- left end L (the definition's slot 1 x - 12.5) to L + W (the widget's healthbars_row_width, the bar's
-- width; 228 without one, the writer's default); no two boxes of a row (the occupied slots on one y)
-- overlapping; a row of c boxes 25 exactly while c icons fit W at full size (29 c - 4 <= W), else
-- 25 W / (29 c - 4); and slot 1 where the definition has it, empty or not. On an on-demand bar on the
-- centre anchor (group: its widget group), every box ends 2 or more above the background of the
-- group's toughness bar, which vanilla places 14 above the health bar on the same node
-- (hud_element_boss_health.lua:479-480), both centred on it, whether the boss has toughness or not.
local function check_rows(t, world, widget, where, group)
	local style = widget.style
	local x1 = world.definition_of[widget].style.boss_status_icon_1.offset[1]
	local left, width = x1 - 12.5, widget.content.healthbars_row_width or 228
	local rows, ys = {}, {}
	local toughness = group and widget.content.healthbars_dynamic == true and
		widget.scenegraph_id == "extra_anchor_center" and group.toughness
	local background = toughness and toughness.style.background
	local toughness_top = toughness and
		toughness.offset[2] + background.offset[2] - widget.offset[2] - background.size[2] * 0.5

	-- The toughness background and the slots are centred on the same node, so their offsets compare.
	if toughness then
		t.eq(toughness.scenegraph_id, widget.scenegraph_id, where .. ": the toughness bar's node")
		t.eq(background.vertical_alignment, "center", where .. ": the toughness background's alignment")
		t.eq(style.boss_status_icon_1.vertical_alignment, "center", where .. ": the slots' alignment")
	end

	t.eq(style.boss_status_icon_1.offset[1], x1, where .. ": slot 1 where the definition has it")

	for slot = 1, 16 do
		if occupied(widget, slot) then
			local icon = style["boss_status_icon_" .. slot]
			local x, y, size = icon.offset[1], icon.offset[2], icon.size[1]

			t.ok(x - size * 0.5 > left - 1e-9 and x + size * 0.5 < left + width + 1e-9,
				string.format("%s: slot %d (%s wide at %s) outside the bar from %s, %s wide", where, slot, size, x, left,
					width))

			if toughness_top then
				t.ok(y + size * 0.5 <= toughness_top - 2 + 1e-9,
					string.format("%s: slot %d (%s high at %s) within 2 of the toughness bar from %s", where, slot, size, y,
						toughness_top))
			end

			if not rows[y] then
				rows[y] = {}
				ys[#ys + 1] = y
			end

			rows[y][#rows[y] + 1] = { slot = slot, x = x, size = size }
		end
	end

	for _, y in ipairs(ys) do
		local row = rows[y]
		local count = #row
		local size = 29 * count - 4 <= width and 25 or 25 * width / (29 * count - 4)

		for i, box in ipairs(row) do
			t.ok(size == 25 and box.size == 25 or size ~= 25 and math.abs(box.size - size) < 1e-9,
				string.format("%s: slot %d is %s wide in a row of %d over %s, expected %s", where, box.slot, box.size, count,
					width, size))

			if i > 1 then
				local before = row[i - 1]

				t.ok(before.x + before.size * 0.5 < box.x - box.size * 0.5 + 1e-9,
					string.format("%s: slots %d and %d overlap", where, before.slot, box.slot))
			end
		end
	end
end

-- After a frame: see the header. Each bar shows its boss's Bleed as the boss's fake counts it, unless
-- `unsettled` (a test changed the effects since the last poll, which the state shows until the next).
local function check_bars(t, world, element, label, unsettled)
	element = element or world.element
	label = label or ""

	t.eq(#unknown_names, 0, label .. "a boss name without a width: " .. tostring(unknown_names[1]))

	local G = world.G
	local mapping = world:mapping(element)
	local mapped = {}

	for i = 1, #mapping do
		local bar = mapping[i]
		local group, target = bar.group, bar.target
		local where = string.format("%sbar %d (group %d, %s)", label, i, bar.index, tostring(target.unit))

		mapped[group] = true
		t.ok(group, where .. ": no group")

		local widget = world:indicator(group)

		-- A widget that shows nothing is parked out of its group, so vanilla's draw does not walk its
		-- passes (Healthbars.lua, parked_boss_indicators).
		if widget then
			t.eq(group.healthbars_indicators == widget, widget.visible == true,
				where .. ": in its group exactly while shown")
		end

		if bar.index >= 4 and not world.options.recolor then
			-- Vanilla's on-demand groups (hud_element_boss_health.lua:493-513): health and toughness, and
			-- Healthbars' own indicator widget, made by the update hook while the indicators are shown. A
			-- group the draw made in a frame without an update (UIThrottle) has none until the next update,
			-- nor has any group without the definition (size_extra missing).
			t.ok(group.health and group.toughness, where)

			-- Vanilla's place for the group (hud_element_boss_health.lua:463-480): y 180 on the centre
			-- anchor, 250 + 70 (k - 1) on the others, the toughness bar 14 above it; plus the move below a
			-- top bar's grudge marks (8h).
			local base = group.health.scenegraph_id == "extra_anchor_center" and 180 or 250 + (bar.index - 4) * 70
			local push = expected_push(world, element, group)

			t.eq(group.health.offset[2], base + push, where .. ": the bar's y")
			t.eq(group.toughness.offset[2], base - 14 + push, where .. ": the toughness bar's y")

			if widget then
				local bar_offset = group.health.offset

				t.eq(widget.content.healthbars_dynamic, true, where .. ": an unmarked indicator widget")
				t.eq(widget.scenegraph_id, group.health.scenegraph_id, where .. ": node")
				t.same({ widget.offset[1], widget.offset[2] }, { bar_offset[1], bar_offset[2] }, where .. ": offset")
				t.ok(widget.offset ~= bar_offset, where .. ": the health widget's own offset table")
			else
				t.ok(not indicators_on(world) or not world.updated or world.options.size_extra == false or
					world.without_node, where .. ": no indicator widget")
			end
		else
			t.ok(widget, where .. ": no indicator widget")
		end

		if widget then
			-- Drawn while its boss is alive and it shows something; parked (not drawn) otherwise.
			t.eq(world:was_drawn(widget), G.ALIVE[target.unit] ~= nil and widget.visible == true, where .. ": drawn")

			if indicators_on(world) and G.ALIVE[target.unit] then
				local state = target.healthbars_vanilla_boss_indicator_state
				local offset = widget.offset
				local row, width

				if widget.content.healthbars_dynamic == true then
					row = dynamic_row(world, element, group)
				else
					row = offset ~= nil and offset[2] ~= 0

					if not row then
						row, width = world:name_left(group, widget, target)
					end
				end

				t.ok(state, where .. ": no state")

				local fresh, placed = world:fresh_write(world.definition_of[widget], state, row)

				t.eq(placed, state and state.n, where .. ": every indicator placed")
				t.eq(widget.visible, fresh.visible, where .. ": visible")
				t.same(widget.content, fresh.content, where .. ": content")
				same_slot_styles(t, widget, fresh, where)
				check_rows(t, world, widget, where, group)

				if type(row) == "number" then
					check_name_clear(t, world, widget, state, row, width, where)
				end

				local stacks = world:fake(target.unit):current_stacks("bleed")

				if stacks > 0 and world.env.settings.bleed == true and world.env.settings.bleed_display ~= "icon_only" and
					not unsettled then
					t.eq(bleed_text(world, widget), tostring(stacks), where .. ": its own boss's Bleed")
				end
			else
				t.eq(widget.visible, false, where .. ": shown while the indicators are off")
				t.eq(#BossWorld.drawn_passes(widget), 0, where .. ": passes drawn while the indicators are off")
			end
		end
	end

	-- Groups of no bar are not drawn.
	for index, group in pairs(element._widget_groups) do
		if not mapped[group] then
			for _, widget in pairs(group) do
				t.ok(not world:was_drawn(widget), label .. "group " .. index .. " is drawn without a bar")
			end
		end
	end

	return mapping
end

-- Frames with check_bars after each, for every element of the world.
local function run(t, world, count, label)
	for f = 1, count or 12 do
		world:frame()

		for _, element in ipairs(world:elements()) do
			check_bars(t, world, element, (label and label .. ", " or "") .. "frame " .. f .. ": ")
		end
	end
end

-- The units the bars show, in bar order.
local function shown_units(world, element)
	local list = {}

	for i, bar in ipairs(world:mapping(element)) do
		list[i] = bar.target.unit
	end

	return list
end

-- A Plague Ogryn whose effects stay as they are (`index` stacks of Bleed, no expiry), started.
local function steady_boss(world, index)
	local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

	world:add_buff(unit, "bleed", index)
	world:start(unit)

	return unit
end

-- One frame, with the boss writes in it and the bars (indexes into the mapping its update used) whose
-- target's state was written: its stamp moved, or it is a new state (always written; after a reload
-- the new load's stamps start again from 1).
local function counted_frame(world)
	local _, Layout = world:status()
	local counters = Layout.counters
	local mapping = world:mapping()
	local states, stamps = {}, {}

	for i, bar in ipairs(mapping) do
		local state = bar.target.healthbars_vanilla_boss_indicator_state

		states[i], stamps[i] = state or false, state and state.boss_stamp or false
	end

	local before = counters.boss_writes

	world:frame()

	local written = {}

	for i, bar in ipairs(mapping) do
		local state = bar.target.healthbars_vanilla_boss_indicator_state

		if state and (state ~= states[i] or state.boss_stamp ~= stamps[i]) then
			written[#written + 1] = i
		end
	end

	return counters.boss_writes - before, written
end

-- One frame that writes exactly the bars `bars`, each once; then check_bars.
local function expect_writes(t, world, bars, label)
	local writes, written = counted_frame(world)

	t.eq(writes, #bars, label .. ": writes")
	t.same(written, bars, label .. ": bars written")
	check_bars(t, world, nil, label .. ": ")
end

-- `count` frames that write nothing.
local function expect_quiet(t, world, count, label)
	for f = 1, count do
		expect_writes(t, world, {}, label .. ", quiet frame " .. f)
	end
end

-- `count` frames with check_bars, the effects changed before them (so the Bleed shown may lag the
-- fake's until a poll); returns their writes and the bars written, in order.
local function writes_over(t, world, count, label)
	local total, bars = 0, {}

	for f = 1, count do
		local writes, written = counted_frame(world)

		check_bars(t, world, nil, label .. ", frame " .. f .. ": ", true)
		total = total + writes

		for i = 1, #written do
			bars[#bars + 1] = written[i]
		end
	end

	return total, bars
end

-- An element and its indicator widgets in a table of weak values (by "element" and "group N"), and
-- how many of the widgets hold a write. A function of its own, so that no register of the caller
-- keeps one of them.
local function held_weakly(world, element)
	local held = setmetatable({ element = element }, { __mode = "v" })
	local written = 0

	for index, group in pairs(element._widget_groups) do
		local widget = world:indicator(group)

		if widget then
			held["group " .. index] = widget

			if widget.content.healthbars_indicator_active == true then
				written = written + 1
			end
		end
	end

	return held, written
end

-- Grows the Lua stack well past what the handler uses (as test_alloc.lua does), right after the
-- collector stops: nothing shrinks it again until the collector restarts. See the allocation test.
local function grow_stack(depth)
	local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8

	if depth > 0 then
		grow_stack(depth - 1)
	end

	return a + b + c + d + e + f + g + h
end

-- The bytes Healthbars' update handler allocates over `count` calls on the world's element, called
-- directly with the collector stopped, after 60 calls that are not counted (the collection before them
-- can shrink the Lua stack, which the handler's deepest frame would grow again; see the allocation
-- test).
local function handler_bytes(world, count)
	local handler, element = world:handler("update"), world.element
	local bytes = 0

	collectgarbage("collect")
	collectgarbage("stop")

	for f = 1, 60 + count do
		local before = collectgarbage("count")

		handler(element, 1 / 60)

		if f > 60 then
			bytes = bytes + (collectgarbage("count") - before) * 1024
		end
	end

	collectgarbage("restart")

	return bytes
end

-- The mod's log lines so far.
local function logged(world)
	local count = 0

	for _, call in ipairs(world.env.calls) do
		local kind = call.kind

		if kind == "echo" or kind == "info" or kind == "warning" or kind == "error" or kind == "notify" then
			count = count + 1
		end
	end

	return count
end

-- Runs a script of the offline bench with the interpreter that runs the tests; returns its output and
-- whether it exited with 0 (as test_compare.lua runs them).
local function bench_script(t, script, ...)
	local function quote(text)
		return '"' .. text:gsub('"', '\\"') .. '"'
	end

	local parts = { quote(t.interpreter), "-joff", quote(t.root .. script) }

	for i = 1, select("#", ...) do
		parts[#parts + 1] = quote((select(i, ...)))
	end

	-- The marker after the script says it exited with 0: io.popen's close gives no exit code here.
	local command = table.concat(parts, " ") .. " 2>&1 && echo EXIT_OK"

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	return (output:gsub("EXIT_OK%s*$", "")), output:find("EXIT_OK", 1, true) ~= nil
end

-- A file in the system's temporary folder, for a recording.
local function temp_path(name)
	local folder = (os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"):gsub("[/\\]+$", "")

	return string.format("%s/hb_boss_%d_%s", folder, os.time(), name)
end

-- The whole content of a file, which is removed.
local function take(path)
	local file = io.open(path, "rb")
	local content = file and file:read("*a")

	if file then
		file:close()
	end

	os.remove(path)

	return content
end

-- The quiet-frames test, with the world's options: see its entries.
local function quiet_frames(t, options)
	local world = world_of(t, options)
	local element = world.element
	local u = { steady_boss(world, 1) }

	run(t, world)
	expect_quiet(t, world, 30, "one boss")

	-- A second boss: the first moves from group 1 to group 2, the second is new.
	u[2] = steady_boss(world, 2)
	expect_writes(t, world, { 1, 2 }, "a second boss")
	-- Six polls of each in a second, none of which changes a state.
	expect_quiet(t, world, 60, "two bosses")

	-- A poll that finds another stack count: that bar, once, in the poll's frame.
	world:add_buff(u[2], "bleed", 1)

	local total, bars = writes_over(t, world, 12, "a changed poll")

	t.eq(total, 1, "a changed poll")
	t.same(bars, { 2 }, "a changed poll")

	-- The first boss changes on group 2; then the second ends, and the first goes back to group 1,
	-- which no update touched since it left (it still holds the first boss's older write): its
	-- state's stamp moved on, so group 1 is written once.
	world:add_buff(u[1], "bleed", 2)
	total, bars = writes_over(t, world, 12, "a change on group 2")
	t.same(bars, { 1 }, "a change on group 2")
	t.eq(world:indicator(element._widget_groups[1]).content.healthbars_indicator_active, true)
	world:finish(u[2])
	expect_writes(t, world, { 1 }, "back on group 1 after a change elsewhere")
	expect_quiet(t, world, 12, "back on group 1")

	u[2] = steady_boss(world, 2)
	expect_writes(t, world, { 1, 2 }, "two again")
	expect_quiet(t, world, 12, "two again")

	-- A setting: every bar once, at its next update; and back.
	world:set("bleed_display", "icon_only")
	expect_writes(t, world, { 1, 2 }, "a setting")
	expect_quiet(t, world, 12, "a setting")
	world:set("bleed_display", "stacks")
	expect_writes(t, world, { 1, 2 }, "a setting back")
	expect_quiet(t, world, 12, "a setting back")

	-- The Psykhanium's full-debug flag flipped without a settings revision: every bar once (the
	-- key is the engine's resolution count); and back.
	world.mod._psykhanium_full_debug_display = true
	expect_writes(t, world, { 1, 2 }, "full debug on")
	expect_quiet(t, world, 12, "full debug on")
	world.mod._psykhanium_full_debug_display = false
	expect_writes(t, world, { 1, 2 }, "full debug off")
	expect_quiet(t, world, 12, "full debug off")

	-- Another mod moves the first bar into a lower row, and back: that bar once each time.
	local offset = world:indicator(element._widget_groups[2]).offset

	offset[2] = 40
	expect_writes(t, world, { 1 }, "a lower row")
	expect_quiet(t, world, 12, "a lower row")
	offset[2] = 0
	expect_writes(t, world, { 1 }, "the row back")
	expect_quiet(t, world, 12, "the row back")

	-- A start of a higher priority re-sorts: every bar, the new target's, the bar the first boss
	-- moved to and the on-demand bar the second boss moved to (its widget made in this update).
	local twin = world:add_boss(BossWorld.BREEDS.twin, { expire = false })

	world:add_buff(twin, "bleed", 5)
	world:start(twin)
	expect_writes(t, world, { 1, 2, 3 }, "a re-sort")
	t.eq(world.created.healthbars_indicators_dynamic_1, 1)
	t.same(shown_units(world), { twin, u[1], u[2] })
	expect_quiet(t, world, 12, "a re-sort")

	-- BossHealthFix removes the twin: both bosses move.
	t.ok(world:prune(twin))
	expect_writes(t, world, { 1, 2 }, "a removal")
	expect_quiet(t, world, 12, "a removal")

	-- The setting off hides (no write), and on writes every bar once.
	world:set("show_vanilla_boss_bar_indicators", false)
	expect_quiet(t, world, 12, "the setting off")
	world:set("show_vanilla_boss_bar_indicators", true)
	expect_writes(t, world, { 1, 2 }, "the setting on")
	expect_quiet(t, world, 12, "the setting on")

	-- Disabled (hidden by on_disabled, no hook), then enabled: every bar once.
	world:disable()
	world:frames(6)
	world:enable()
	expect_writes(t, world, { 1, 2 }, "enabled")
	expect_quiet(t, world, 12, "enabled")

	-- A HUD rebuild: new widgets and new states, every bar once.
	world:rebuild()
	expect_writes(t, world, { 1, 2 }, "a new element")
	expect_quiet(t, world, 12, "a new element")
end

return {
	{ "one boss shows in group 1; two in groups 2 and 3, and group 1 is not drawn", function(t)
		local world = world_of(t)
		local u = bosses(world, 1)

		run(t, world)
		t.eq(world:mapping()[1].index, 1)
		t.eq(bleed_text(world, world:indicator(world.element._widget_groups[1])), "1")

		u[2] = bosses(world, 1, nil, 2)[1]
		run(t, world)
		t.same(shown_units(world), { u[1], u[2] })
		t.eq(world:mapping()[2].index, 3)

		for _, widget in pairs(world.element._widget_groups[1]) do
			t.ok(not world:was_drawn(widget), "group 1 drawn with two bosses")
		end

		t.eq(world.mod._boss_health_element, world.element, "the element is tracked")
	end },

	{ "a start of a higher priority re-sorts the bars", function(t)
		local world = world_of(t)
		local u = bosses(world, 2)

		run(t, world)

		local twin = bosses(world, 1, BossWorld.BREEDS.twin, 3)[1]

		run(t, world)
		t.same(shown_units(world), { twin, u[1], u[2] })
	end },

	{ "an end shifts the bars down and promotes the queued seventh boss", function(t)
		local world = world_of(t)
		local u = bosses(world, 7)

		run(t, world)
		t.eq(#world.element._queued_targets, 1)
		t.same(shown_units(world), { u[1], u[2], u[3], u[4], u[5], u[6] })

		world:finish(u[2])
		run(t, world)
		t.eq(#world.element._queued_targets, 0)
		t.same(shown_units(world), { u[1], u[3], u[4], u[5], u[6], u[7] })

		world:finish(u[1])
		run(t, world)
		t.same(shown_units(world), { u[3], u[4], u[5], u[6], u[7] })
	end },

	{ "a start of a higher priority with six bars evicts the first of the lowest", function(t)
		local world = world_of(t)
		local u = bosses(world, 6)

		run(t, world)

		local twin = bosses(world, 1, BossWorld.BREEDS.twin, 7)[1]

		run(t, world)
		-- swap_delete moved the sixth into the first's place; the sort put them back in start order.
		t.same(shown_units(world), { twin, u[2], u[3], u[4], u[5], u[6] })
		t.eq(world.element._queued_targets[1].unit, u[1], "the evicted boss is queued")
	end },

	{ "BossHealthFix's removal before the update: the bars follow in the same frame", function(t)
		local world = world_of(t)
		local u = bosses(world, 3)

		run(t, world)
		t.ok(world:prune(u[1]))
		run(t, world, 1, "pruned")
		t.same(shown_units(world), { u[2], u[3] })
		t.ok(world:prune(u[2]))
		run(t, world, 1, "pruned to one")
		t.same(shown_units(world), { u[3] })
		t.eq(world:mapping()[1].index, 1)
	end },

	{ "two bosses, then one, then two again", function(t)
		local world = world_of(t)
		local u = bosses(world, 2)

		run(t, world)
		world:finish(u[1])
		run(t, world)
		t.same(shown_units(world), { u[2] })
		t.eq(world:mapping()[1].index, 1)

		u[3] = bosses(world, 1, nil, 3)[1]
		run(t, world)
		t.same(shown_units(world), { u[2], u[3] })
	end },

	{ "Recolor-like groups, 12 bars: every bar its own boss, the lower rows in one row", function(t)
		local world = world_of(t, { recolor = { lines = 3, columns = 4 } })
		local u = bosses(world, 12)

		run(t, world)
		t.same(shown_units(world), u)

		local lower = 0

		for i, bar in ipairs(world:mapping()) do
			local widget = world:indicator(bar.group)

			t.eq(bleed_text(world, widget), tostring(i), "bar " .. i)

			if widget.offset[2] ~= 0 then
				lower = lower + 1

				for slot = 1, 8 do
					t.eq(widget.content["boss_status_icon_" .. slot], nil, "bar " .. i .. " slot " .. slot)
				end
			end
		end

		t.eq(lower, 8, "bars on the lower rows")
	end },

	{ "the setting off and on, and only active in the Psykhanium", function(t)
		local world = world_of(t)

		bosses(world, 2)
		run(t, world)
		world:set("show_vanilla_boss_bar_indicators", false)

		for _, bar in ipairs(world:mapping()) do
			t.eq(world:indicator(bar.group).visible, false, "hidden at once")
			t.eq(bar.group.healthbars_indicators, nil, "parked at once")
		end

		run(t, world, 12, "off")
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 12, "on")

		world:set("only_active_in_psykhanium", true)
		t.eq(world.mod._inactive_outside_psykhanium, true)
		run(t, world, 12, "inactive")
		world:set("only_active_in_psykhanium", false)
		run(t, world, 12, "active")
	end },

	{ "disable and enable", function(t)
		local world = world_of(t)

		bosses(world, 2)
		run(t, world)
		world:disable()
		run(t, world, 12, "disabled")
		world:enable()
		run(t, world, 12, "enabled")
	end },

	{ "a reload: hidden by the old load, written again by the new one", function(t)
		local world = world_of(t)

		bosses(world, 3)
		run(t, world)

		local old_template = world.MarkerTemplate
		local old_state = world:mapping()[1].target.healthbars_vanilla_boss_indicator_state

		world:reload()
		t.ok(world.MarkerTemplate ~= old_template, "the new load's marker file")

		-- Bar 3 is on an on-demand group, with Healthbars' own widget, which the teardown hides too.
		for i, bar in ipairs(world:mapping()) do
			local widget = world:indicator(bar.group)

			t.eq(widget.visible, false, "hidden by the teardown, bar " .. i)
			t.eq(widget.content.healthbars_indicator_active, false, "marked unwritten, bar " .. i)
			t.eq(widget.content.healthbars_dynamic, i == 3 or nil, "bar " .. i)
		end

		run(t, world, 12, "reloaded")
		t.ok(world:mapping()[1].target.healthbars_vanilla_boss_indicator_state ~= old_state,
			"the old load's state is replaced")
	end },

	{ "a HUD rebuild: a new element, the encounters started again; the old element's widgets go", function(t)
		local world = world_of(t)
		local u = bosses(world, 3)

		run(t, world)

		-- The old element and its indicator widgets, held weakly from here on. The writer's record of
		-- the widgets it wrote (HealthbarsLayout.lua's BOSS_WRITTEN) has weak keys and Healthbars keeps
		-- no other reference, so they go with the element; strong keys would keep every boss element's
		-- indicator widgets for the rest of the load.
		local old, written = held_weakly(world, world.element)

		t.eq(written, 3, "indicator widgets written: groups 2 and 3, and the on-demand group 4")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)

		-- Parked widgets too: the setting off parks the old element's widgets, and on again (no frame in
		-- between) leaves them parked. The parked table's weak keys let them go with their groups.
		local parked = rawget(world.mod, "_boss_parked_indicators")

		world:set("show_vanilla_boss_bar_indicators", false)
		t.ok(next(parked) ~= nil, "parked before the rebuild")
		world:set("show_vanilla_boss_bar_indicators", true)

		world:rebuild()
		t.ok(old.element.destroyed)
		run(t, world)
		t.same(shown_units(world), u)
		t.eq(world.mod._boss_health_element, world.element)
		-- The new element's on-demand group gets a widget of its own, under the same name.
		t.eq(world.created.healthbars_indicators_dynamic_1, 2, "a new on-demand widget")

		collectgarbage("collect")
		collectgarbage("collect")

		for name in pairs(old) do
			t.ok(false, "the old " .. name .. " is still referenced")
		end

		for group in pairs(parked) do
			local current = false

			for _, g in pairs(world.element._widget_groups) do
				current = current or g == group
			end

			t.ok(current, "an old element's group still parked")
		end
	end },

	{ "the spectator HUD's element: its own bars; destroying it forgets it", function(t)
		local world = world_of(t, { spectator = true })
		local u = bosses(world, 2)

		run(t, world)
		t.same(shown_units(world, world.spectator), u)
		-- The last element updated in a frame is the tracked one.
		t.eq(world.mod._boss_health_element, world.spectator)

		world:destroy_spectator()
		t.eq(world.mod._boss_health_element, nil)
		run(t, world, 1)
		t.eq(world.mod._boss_health_element, world.element)
	end },

	{ "an inactive element writes nothing and is not tracked", function(t)
		local world = world_of(t)
		local u = bosses(world, 2)
		local element = world.element

		run(t, world)

		local widgets, before, states, polls = {}, {}, {}, {}

		for i, bar in ipairs(world:mapping()) do
			local widget = world:indicator(bar.group)

			widgets[i] = widget
			before[i] = world.env.deep_clone({ visible = widget.visible, content = widget.content, style = widget.style })
			states[i] = bar.target.healthbars_vanilla_boss_indicator_state
			polls[i] = states[i].polls
		end

		-- Inactive with its targets still in the array (vanilla's update and draw return at once,
		-- hud_element_boss_health.lua:76-81, 259-264), while the bosses' effects change: the hook writes
		-- nothing, polls nothing and does not track the element.
		element._is_active = false
		world.mod._boss_health_element = nil
		world:add_buff(u[1], "rending_debuff", 3)
		world:add_buff(u[2], "bleed", 4)
		world:frames(30)

		for i = 1, #widgets do
			local widget = widgets[i]

			t.same({ visible = widget.visible, content = widget.content, style = widget.style }, before[i], "bar " .. i)
			t.eq(states[i].polls, polls[i], "bar " .. i .. " polled")
			t.ok(not world:was_drawn(widget), "bar " .. i .. " drawn")
		end

		t.eq(world.mod._boss_health_element, nil)

		-- Active again: written in the next update.
		element._is_active = true
		run(t, world, 12, "active again")
		t.eq(world.mod._boss_health_element, element)

		-- Both encounters end: inactive the game's way (:212-213), nothing drawn or written.
		world:finish(u[1])
		world:finish(u[2])
		t.eq(element._is_active, false)
		world.mod._boss_health_element = nil
		world:frames(12)
		t.eq(#world.drawn, 0)
		t.eq(world.mod._boss_health_element, nil)
	end },

	{ "quiet frames write nothing; each trigger writes each bar it affects, once", function(t)
		quiet_frames(t)
	end },

	-- The same with the boss names measured, so a top bar's row key is a number: the Plague Ogryns'
	-- name is too wide for the rows of a double bar (above it), the twin's narrow enough.
	{ "quiet frames write nothing and each trigger writes once, with the boss names measured", function(t)
		quiet_frames(t, { name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW }) })
	end },

	{ "shown again after a hide that changed no setting: each hidden bar once, by the hide's mark", function(t)
		local world = world_of(t)
		local element = world.element
		local u = { steady_boss(world, 1), steady_boss(world, 2) }
		local Status = world:status()

		run(t, world)
		expect_quiet(t, world, 12, "two bosses")

		-- Nothing below resolves the settings: the key stays, no state changes, so the only trigger is
		-- the mark Layout.hide_boss leaves on the widget.
		local resolves = Status.counters.resolves

		-- The Psykhanium flags as current_psykhanium_behavior() sets them without a settings revision
		-- (Healthbars.lua:531-545, called from the world-marker init, the resync and the marker checks):
		-- both bars hidden, then each written once.
		for _, flag in ipairs({ "_psykhanium_vanilla_only", "_inactive_outside_psykhanium" }) do
			world.mod[flag] = true
			expect_writes(t, world, {}, flag .. " on")
			expect_quiet(t, world, 6, flag .. " on")
			world.mod[flag] = false
			expect_writes(t, world, { 1, 2 }, flag .. " off")
			expect_quiet(t, world, 12, flag .. " off")
		end

		-- One bar's own gate: the second boss's buff extension is gone (ScriptUnit.has_extension nil;
		-- the element keeps the one it took at the start, hud_element_boss_health.lua:179), then back:
		-- that bar alone is hidden, then written once.
		local extensions = world.units[u[2]].extensions
		local buff_extension = extensions.buff_system
		local widget = world:indicator(element._widget_groups[3])

		extensions.buff_system = nil

		for f = 1, 6 do
			local writes, written = counted_frame(world)

			t.eq(writes, 0, "no buff extension, frame " .. f)
			t.same(written, {}, "no buff extension, frame " .. f)
			t.eq(widget.visible, false, "no buff extension, frame " .. f)
			t.eq(#BossWorld.drawn_passes(widget), 0, "no buff extension, frame " .. f)
		end

		extensions.buff_system = buff_extension
		expect_writes(t, world, { 2 }, "the buff extension back")
		expect_quiet(t, world, 12, "the buff extension back")
		t.eq(Status.counters.resolves, resolves, "the settings resolved")
	end },

	{ "the field check's resolution inside a poll writes every other bar once", function(t)
		local world = world_of(t)
		local Status = world:status()
		local plain = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

		-- A boss without effects: its polls find no buff, so no buff is checked yet.
		world:start(plain)
		run(t, world)
		expect_quiet(t, world, 12, "a boss without effects")

		-- A second boss whose Bleed has neither duration_progress() nor _duration_progress: its first
		-- poll checks the buff, turns Time (s) of the buff sources off and resolves the settings
		-- again (HealthbarsStatus.lua's resolve_again), after the first bar was written this frame.
		local odd = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false, variant = "raw_only" })

		world:add_buff(odd, "bleed", 2)
		rawset(world:fake(odd):instance("bleed"), "_duration_progress", nil)
		world:start(odd)

		local resolves = Status.counters.resolves

		expect_writes(t, world, { 1, 2 }, "the second boss")
		t.eq(Status.field_check().progress_off, true)
		t.eq(Status.counters.resolves, resolves + 1, "resolved again")
		expect_writes(t, world, { 1 }, "the key moved")
		expect_quiet(t, world, 12, "after the field check")
	end },

	{ "a write that throws leaves its bar drawing nothing, and the next frame writes it", function(t)
		local world = world_of(t, { protect = true })
		local u = { steady_boss(world, 1), steady_boss(world, 2) }
		local Status = world:status()
		local present = Status.present
		local armed = true

		run(t, world)
		expect_quiet(t, world, 6, "two bosses")

		Status.present = function(...)
			if armed then
				armed = false

				error("planted")
			end

			return present(...)
		end

		-- BossHealthFix removes the first boss: the second moves to group 1, whose write throws. Its
		-- state is not dirty (the trigger is the move), so only the widget's own mark brings the write
		-- back.
		t.ok(world:prune(u[1]))
		world:frame()
		Status.present = present

		local widget = world:indicator(world.element._widget_groups[1])

		t.eq(#world.errors, 1)
		t.ok(tostring(world.errors[1]):find("planted", 1, true), tostring(world.errors[1]))
		t.eq(widget.content.healthbars_indicator_active, false, "marked unwritten")
		t.ok(world:was_drawn(widget), "drawn by the element")
		t.eq(#BossWorld.drawn_passes(widget), 0, "a pass drawn")
		t.eq(world:mapping()[1].target.healthbars_vanilla_boss_indicator_state.dirty, false)

		expect_writes(t, world, { 1 }, "the next frame")
		expect_quiet(t, world, 12, "written")
		t.eq(#world.errors, 1)
	end },

	{ "the update handler allocates nothing in 1,000 frames after the whole schedule ran once", function(t)
		-- Healthbars' handler only, called directly: DMF's dispatch of the hook (a table and a closure
		-- per call, dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 125-139) is not Healthbars'
		-- code; the in-game harness measures it (boss_kb). The boss names have widths, and the handler
		-- gets the renderer, so the top bars' name rule runs: the Plague Ogryns' name is too wide for
		-- the rows of a double bar, the twin's is not.
		local world = world_of(t, { settings = { brittleness_indicator_display = "time" },
			name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW }) })
		local element = world.element
		local Status, Layout = world:status()
		local handler = world:handler("update")
		local units, bleeds, rendings = {}, {}, {}
		-- The target tables that were on a top bar (bars 1 and 2, groups 1-3) while the indicators were
		-- shown: the ones whose name the mod measures.
		local on_top = {}

		local function note_top()
			if indicators_on(world) then
				local array = element._active_targets_array

				for i = 1, math.min(#array, 2) do
					on_top[array[i]] = true
				end
			end
		end

		local function frames(count)
			for _ = 1, count do
				world:frame()
				note_top()
			end
		end

		-- Seven bosses, six bars and one queued, each with its own Bleed and a Brittleness in
		-- Time (s); every other one burns. Bosses 1 and 4 have every other effect too, 12 indicators,
		-- more than a double bar's row above the name (10) and the row of bars 3-6 (8) hold at full
		-- size, so the window shrinks rows as the targets move.
		for k = 1, 7 do
			local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

			world:add_buff(unit, "bleed", k)
			world:add_buff(unit, "rending_debuff", 1 + k % 3)

			if k % 2 == 0 then
				world:add_buff(unit, "flamer_assault", 2)
			end

			if k == 1 or k == 4 then
				for _, name in ipairs(ALL_EFFECTS) do
					if name ~= "bleed" then
						world:add_buff(unit, name, 2)
					end
				end
			end

			units[k] = unit
			bleeds[k] = world:fake(unit):instance("bleed")
			rendings[k] = world:fake(unit):instance("rending_debuff")
			world:start(unit)
		end

		-- The warm-up, through the element as the game runs it: the starts, a re-sort with an eviction,
		-- the evicted boss promoted, the setting off and on, a full-debug flip.
		frames(12)

		local twin = world:add_boss(BossWorld.BREEDS.twin, { expire = false })

		world:add_buff(twin, "bleed", 2)
		world:start(twin)
		frames(12)
		world:finish(twin)
		frames(12)
		world:set("show_vanilla_boss_bar_indicators", false)
		frames(6)
		world:set("show_vanilla_boss_bar_indicators", true)
		world.mod._psykhanium_full_debug_display = true
		frames(12)
		world.mod._psykhanium_full_debug_display = false
		frames(12)
		-- Grudge marks on the left top bar's boss, changed once and kept: bar 4 moves down below them, and
		-- in the window bars 3 and 4 move and move back as the targets do.
		local marked = element._active_targets_array[1].unit

		world:set_grudge_marks(marked, 1)
		frames(6)
		world:set_grudge_marks(marked, 2)
		frames(6)
		t.eq(element._widget_groups[5].health.offset[2], 206, "bar 4 below the marks after the warm-up")

		local array = element._active_targets_array
		local targets, states = {}, {}

		t.eq(#array, 6)

		for i = 1, #array do
			targets[i] = array[i]
		end

		local function by_encounter(a, b)
			return a.encounter_id < b.encounter_id
		end

		local bytes, creations, moved = 0, 0, 0

		-- The window: the bars move only through BossHealthFix-style removals and re-inserts of the
		-- six target tables (down to one bar and back, re-sorted), the effects' stacks and Time (s)
		-- change, the setting goes off and on, the full-debug flag flips. No new target table and no
		-- new widget.
		local function window(measure)
			for f = 1, 1000 do
				local phase = f % 200

				if phase == 20 or phase == 40 or phase == 45 or phase == 50 or phase == 60 then
					world:prune(array[1].unit)
				elseif phase == 80 then
					world:insert(targets[2], 1)
				elseif phase == 100 then
					-- Back to six, in another order, then re-sorted.
					for i = 1, #targets do
						if not element._active_targets_by_unit[targets[i].unit] then
							world:insert(targets[i], 1)
						end
					end
				elseif phase == 140 then
					table.sort(array, by_encounter)
				end

				if f % 30 == 0 then
					for k = 1, 7 do
						local stacks = 1 + (f / 30 + k) % 8
						local bleed = bleeds[k]

						bleed.__d.stacks, bleed._template_context.stack_count = stacks, stacks
					end
				end

				for k = 1, 7 do
					local progress = 1 - (f + 37 * k) % 300 / 300
					local rending = rendings[k]

					rending.__d.progress, rending._duration_progress = progress, progress
				end

				if f % 400 == 200 then
					world:set("show_vanilla_boss_bar_indicators", false)
				elseif f % 400 == 260 then
					world:set("show_vanilla_boss_bar_indicators", true)
				end

				if f % 500 == 300 then
					world.mod._psykhanium_full_debug_display = true
				elseif f % 500 == 360 then
					world.mod._psykhanium_full_debug_display = false
				end

				local before = collectgarbage("count")

				handler(element, 1 / 60, world.now, world.ui_renderer)

				if not measure then
					note_top()
				end

				if measure then
					bytes = bytes + (collectgarbage("count") - before) * 1024

					if element._widget_groups[4].health.offset[2] ~= 180 or element._widget_groups[5].health.offset[2] ~= 180 then
						moved = moved + 1
					end

					for i = 1, #targets do
						if (targets[i].healthbars_vanilla_boss_indicator_state or false) ~= states[i] then
							creations = creations + 1
						end
					end
				end
			end
		end

		-- The collector stops before the warm-up of the window and restarts after the window. A
		-- collection between them could shrink the Lua stack (LuaJIT halves a stack much larger than
		-- the part in use), and the handler's deepest frame would then grow it again inside the
		-- window: bytes the count shows that are not Healthbars' (about 1.2 KB, seen once in a full
		-- run). Whatever the collection freed is made again in the warm-up. The window's call also
		-- sits three slots above the warm-up's (the locals between them), so the stack is grown well
		-- past both first: a collection that left it just large enough for the warm-up would
		-- otherwise make the window grow it (test_draw's allocation test failed that way).
		collectgarbage("collect")
		collectgarbage("stop")
		grow_stack(200)
		window(false)

		-- Every target table's state after the warm-up: each was on a bar with an indicator widget,
		-- bars 3-6 included, whose on-demand widgets the warm-up's first frames made. The window makes
		-- none of either.
		for i = 1, #targets do
			states[i] = targets[i].healthbars_vanilla_boss_indicator_state or false
			t.ok(states[i], "target " .. i .. " has no state after the warm-up")
		end

		for k = 1, 4 do
			local name = "healthbars_indicators_dynamic_" .. k

			t.eq(world.created[name], 1, name)
			t.eq(world:indicator(element._widget_groups[k + 3]), element._widgets_by_name[name], name)
		end

		local widgets = 0

		for _ in pairs(element._widgets_by_name) do
			widgets = widgets + 1
		end

		-- Each target table on a top bar so far was measured once, and no other.
		local measured = 0

		for target in pairs(on_top) do
			measured = measured + 1
			t.ok(target.healthbars_name_width == WIDE or target.healthbars_name_width == NARROW,
				"a top bar's target not measured")
		end

		for i = 1, #targets do
			t.eq(targets[i].healthbars_name_text ~= nil, on_top[targets[i]] == true, "target " .. i .. " measured")
		end

		t.eq(#world.measures, measured, "measurements in the warm-up")

		local writes, polls = Layout.counters.boss_writes, Status.counters.polls
		local shrinks = Layout.counters.boss_shrinks
		local measures = #world.measures

		window(true)
		collectgarbage("restart")

		local widgets_after = 0

		for _ in pairs(element._widgets_by_name) do
			widgets_after = widgets_after + 1
		end

		t.eq(bytes, 0, "bytes allocated in the handler")
		t.eq(#world.measures, measures, "measurements in the window")
		t.eq(creations, 0, "states made in the window")
		t.ok(moved > 0, "bar 3 or 4 moved below grudge marks in the window")
		t.eq(widgets_after, widgets, "widgets")
		t.eq(world.created.healthbars_indicators_dynamic_5, nil, "on-demand widgets beyond group 7")
		t.eq(#array, 6)
		t.ok(Layout.counters.boss_writes - writes > 50, "writes: " .. Layout.counters.boss_writes - writes)
		t.ok(Status.counters.polls - polls > 150, "polls: " .. Status.counters.polls - polls)
		t.ok(Layout.counters.boss_shrinks - shrinks > 0, "shrunk rows: " .. Layout.counters.boss_shrinks - shrinks)
	end },

	{ "bars 3-6: an indicator widget of their own per on-demand group, made once, on its bar", function(t)
		local world = world_of(t)
		local element = world.element
		local u = {}

		for k = 1, 7 do
			u[k] = steady_boss(world, k)
		end

		run(t, world)

		local groups = element._widget_groups
		-- Vanilla's centre layout (hud_element_boss_health.lua:463-482): groups 4 and 5 at x 170 and
		-- -170, groups 6 and 7 at 510 and -510, all at y 180.
		local x = { 170, -170, 510, -510 }
		-- The geometry Healthbars.lua must give the definition, built here from the game's own numbers:
		-- the on-demand bar's width (hud_element_boss_health_settings.lua:20-23), centred on the node.
		-- The bar is drawn left-aligned at its style's offset on the extra_anchor_center node, which is
		-- as wide as the bar (hud_element_boss_health_definitions.lua:114-124, 664-679); the indicator
		-- slots are centre-aligned on the same node at the same widget offset.
		local width = world.Settings.size_extra[1]
		local reference = world.MarkerTemplate.create_vanilla_boss_indicator_definition(width, 0)
		local node_width = world.definitions.scenegraph_definition.extra_anchor_center.size[1]

		t.eq(#groups, 7, "groups 1-3 and the on-demand groups 4-7")

		for k = 1, 4 do
			local name = "healthbars_indicators_dynamic_" .. k
			local widget = world:indicator(groups[k + 3])

			t.ok(widget, name)
			t.eq(widget.name, name)
			t.eq(element._widgets_by_name[name], widget, name)
			t.eq(world.created[name], 1, name)
			t.eq(widget.content.healthbars_dynamic, true, name)
			t.eq(widget.scenegraph_id, "extra_anchor_center", name)
			t.same({ widget.offset[1], widget.offset[2] }, { x[k], 180 }, name)
			-- Its definition: the on-demand bars' node and the mark (Healthbars.lua's, one per load).
			t.eq(world.definition_of[widget].scenegraph_id, "extra_anchor_center", name)
			t.eq(world.definition_of[widget].content.healthbars_dynamic, true, name)
			t.eq(world.definition_of[widget], world.definition_of[world:indicator(groups[4])], name)
			-- Its geometry: every slot where a definition for the game's bar width, centred, puts it; the
			-- row's first slot (9, the single row's) starts at the bar's left end, its last (16) ends
			-- within the bar's full width (the fill's own size follows the boss's health,
			-- hud_element_boss_health.lua:421-425).
			local style = world.definition_of[widget].style
			local first, last, bar = style.boss_status_icon_9, style.boss_status_icon_16, groups[k + 3].health.style.bar
			local bar_left = bar.offset[1] - node_width * 0.5

			t.same(style, reference.style, name .. ": the slots' geometry")
			t.eq(bar.horizontal_alignment, "left", name .. ": the bar's alignment")
			t.eq(first.horizontal_alignment, "center", name .. ": the slots' alignment")
			t.eq(first.offset[1] - first.size[1] * 0.5, bar_left, name .. ": the row's left end at the bar's")
			t.ok(last.offset[1] + last.size[1] * 0.5 <= bar_left + width, name .. ": the row within the bar")
			-- One row, the nearest the bar (slots 9-16): the boss's Bleed first.
			t.eq(widget.visible, true, name)
			t.eq(widget.content.boss_status_icon_9, world.mod.textures.bleed, name)

			for slot = 1, 8 do
				t.eq(widget.content["boss_status_icon_" .. slot], nil, name .. " slot " .. slot)
			end
		end

		-- Once per group, not per frame: ends, a promotion and the setting off and on make no other.
		run(t, world, 60, "later")
		world:finish(u[1])
		world:finish(u[4])
		run(t, world, 12, "ends")
		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 3, "off")
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 12, "on")

		local made = 0

		for name, count in pairs(world.created) do
			if name:find("healthbars_indicators", 1, true) then
				made = made + count
			end
		end

		t.eq(made, 7, "indicator widgets made: the definitions' in groups 1-3, and groups 4-7")

		for k = 1, 4 do
			t.eq(world.created["healthbars_indicators_dynamic_" .. k], 1, "group " .. (k + 3))
		end
	end },

	{ "bars 3-6: two rows at full size, bars 3 and 4 below a top bar's grudge marks", function(t)
		-- Six steady bosses with every DoT and debuff of the fixtures (6 + 6), boss 3 with a toughness bar.
		local world = world_of(t)

		for k = 1, 6 do
			local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false, toughness = k == 3 })

			for _, name in ipairs(ALL_EFFECTS) do
				world:add_buff(unit, name, name == "bleed" and k or 2)
			end

			world:start(unit)
		end

		-- A bar's rows: how many indicators over the bar (y -61) and by it (y -32), and whether any box
		-- is smaller than full size.
		local function rows_of(i)
			local widget = world:indicator(world:mapping()[i].group)
			local upper, near, full = 0, 0, true

			for slot = 1, 16 do
				if occupied(widget, slot) then
					local icon = widget.style["boss_status_icon_" .. slot]

					if icon.offset[2] == -61 then
						upper = upper + 1
					elseif icon.offset[2] == -32 then
						near = near + 1
					end

					full = full and icon.size[1] == 25
				end
			end

			return string.format("%d over %d%s", upper, near, full and "" or " shrunk")
		end

		-- Bars 3-6's rows (none given: not checked), and their places: each health widget's y (vanilla's
		-- 180 on the centre anchor, plus the move below grudge marks; check_bars checks the toughness bar
		-- and the indicators with it).
		local function expect_bars(rows, ys, label)
			for i = 3, 6 do
				local bar = world:mapping()[i]

				if bar then
					if rows[i - 2] then
						t.eq(rows_of(i), rows[i - 2], label .. ": bar " .. i .. "'s rows")
					end

					t.eq(bar.group.health.offset[2], ys[i - 2], label .. ": bar " .. i .. "'s y")
				end
			end
		end

		local TWO = { "6 over 6", "6 over 6", "6 over 6", "6 over 6" }

		-- (a) The DoTs over the bar, the debuffs by it, all at full size (check_rows: 2 or more above the
		-- toughness bar, boss 3's drawn), every bar where vanilla puts it.
		run(t, world, 12, "six")
		expect_quiet(t, world, 6, "six")
		expect_bars(TWO, { 180, 180, 180, 180 }, "six")

		local left, right = world:mapping()[1].target.unit, world:mapping()[2].target.unit

		-- Another mod's widget in bar 3's group, which follows the bar when vanilla lays the bars out, as
		-- NumericUI's numbers do (its own hook on the anchor event): it moves with the group.
		local group = world:mapping()[3].group
		local numbers = world.element:_create_widget("numbers_dynamic_1",
			world.env.deep_clone(world.definitions.right_side_widget_template.toughness))

		numbers.scenegraph_id = group.health.scenegraph_id
		numbers.offset[1], numbers.offset[2] = group.health.offset[1], group.health.offset[2]
		group.numbers_test = numbers

		-- (b) Two marks on the left top bar's boss: bar 4 (group 5, under it) moves down 26 in the frame
		-- the element counts them, with its two rows; nothing is written.
		world:set_grudge_marks(left, 2)
		expect_writes(t, world, {}, "marks on the left")
		expect_bars(TWO, { 180, 206, 180, 180 }, "marks on the left")
		expect_quiet(t, world, 3, "marks on the left")

		-- From one move to another: three marks (43), one (9), two again (26), each in one frame, nothing
		-- written.
		for _, step in ipairs({ { 3, 223 }, { 1, 189 }, { 2, 206 } }) do
			world:set_grudge_marks(left, step[1])
			expect_writes(t, world, {}, step[1] .. " marks on the left")
			expect_bars(TWO, { 180, step[2], 180, 180 }, step[1] .. " marks on the left")
		end

		-- (b2) Bar 4's boss without effects: its indicator widget is parked out of the group (it shows
		-- nothing) and stays with the bar below the marks (check_bars: on the bar's offset); its effects
		-- back, the widget back in the group, still there.
		local quiet = world:mapping()[4].target.unit

		for _, name in ipairs(ALL_EFFECTS) do
			while world:fake(quiet):instance(name) do
				world:fake(quiet):remove(name)
			end
		end

		-- The state shows the effects until its next poll (0.1 s).
		world:frames(12)
		check_bars(t, world, nil, "bar 4 shows nothing: ")
		t.eq(world:indicator(world:mapping()[4].group).visible, false, "bar 4's widget parked")
		t.eq(world:mapping()[4].group.health.offset[2], 206, "bar 4 below the marks while it shows nothing")

		for _, name in ipairs(ALL_EFFECTS) do
			world:add_buff(quiet, name, 2)
		end

		world:frames(12)
		check_bars(t, world, nil, "bar 4 shows its effects again: ")
		expect_bars(TWO, { 180, 206, 180, 180 }, "bar 4 shows its effects again")

		-- (c) Three on the right top bar's boss: bar 3 (group 4) moves down 43, the other mod's widget with
		-- it.
		world:set_grudge_marks(right, 3)
		expect_writes(t, world, {}, "marks on the right")
		expect_bars(TWO, { 223, 206, 180, 180 }, "marks on the right")

		-- The sizes against vanilla's own layout of the marks: the right top bar's labels sit 11, 27.5 and
		-- 44 below their frame's place (hud_element_boss_health.lua:626-648), so each further mark needs at
		-- least the same more (the first size comes from FT-22's screenshots).
		local mark_style = world:mapping()[2].group.health.style

		for k = 2, 3 do
			local step = mark_style["grudge_mark_" .. k].offset[2] - mark_style.grudge_mark_1.offset[2]

			t.ok(step > 0 and MARK_PUSH[k] - MARK_PUSH[1] >= step,
				string.format("mark %d is %s below the first; the move grows by %s", k, step, MARK_PUSH[k] - MARK_PUSH[1]))
		end
		t.eq(numbers.offset[2], 223, "marks on the right: the other mod's widget")
		expect_quiet(t, world, 3, "marks on the right")

		-- (d) Vanilla lays the bars out again (its anchor event; its draw does when it makes a group): they
		-- are below the marks again at once, before any frame.
		world:update_anchors("center")
		expect_bars(TWO, { 223, 206, 180, 180 }, "laid out again")
		t.eq(numbers.offset[2], 223, "laid out again: the other mod's widget")

		-- The other mod puts its widget at vanilla's place on its own (a layout of its own, or its hook on
		-- the anchor event running before Healthbars'): it goes below the marks again in the next frame.
		numbers.offset[2] = 180
		expect_writes(t, world, {}, "the other mod at vanilla's place")
		t.eq(numbers.offset[2], 223, "the other mod's widget below the marks again")

		-- (e) The marks gone from the top bars: bars 3 and 4 and the other mod's widget back where vanilla
		-- put them; nothing is written.
		world:set_grudge_marks(left, 0)
		world:set_grudge_marks(right, 0)
		expect_writes(t, world, {}, "marks gone")
		expect_bars(TWO, { 180, 180, 180, 180 }, "marks gone")
		t.eq(numbers.offset[2], 180, "marks gone: the other mod's widget")
		expect_quiet(t, world, 3, "marks gone")
		-- Vanilla lays the bars out again: they stay where it puts them (nothing moved down from before).
		world:update_anchors("center")
		expect_bars(TWO, { 180, 180, 180, 180 }, "marks gone, laid out again")
		t.eq(numbers.offset[2], 180, "marks gone, laid out again: the other mod's widget")
		group.numbers_test = nil

		-- (f) A bar's own boss's marks, while no top bar shows any (bars 3-6 draw none, and nothing hangs
		-- over bars 5 and 6): nothing moves or is written; then gone again.
		for i = 3, 6 do
			world:set_grudge_marks(world:mapping()[i].target.unit, 3)
		end

		expect_quiet(t, world, 6, "marks on bars 3-6's own bosses")
		expect_bars(TWO, { 180, 180, 180, 180 }, "marks on bars 3-6's own bosses")

		for i = 3, 6 do
			world:set_grudge_marks(world:mapping()[i].target.unit, 0)
		end

		expect_quiet(t, world, 3, "bars 3-6's own marks gone")

		-- (g) The left top bar's boss ends while the right one has a mark: the bosses move up a bar, and the
		-- marked boss is now the left top bar's, over bar 4. Five bars.
		world:set_grudge_marks(right, 1)
		run(t, world, 3, "a mark on the right")
		expect_bars(TWO, { 189, 180, 180, 180 }, "a mark on the right")
		world:finish(left)
		run(t, world, 6, "the left ended")
		t.eq(world:mapping()[1].target.unit, right, "the marked boss on the left top bar")
		t.eq(#world:mapping(), 5, "five bars")
		expect_bars(TWO, { 180, 189, 180 }, "the left ended")

		-- (h) Another anchor (vanilla's event lays the bars out 70 apart on extra_anchor_left; 1.14.2's
		-- draw has no node for it, and the world draws without one): every on-demand bar in one row by
		-- the bar, where vanilla puts it, also under the mark; on the centre anchor again, two rows, and
		-- bar 4 below the mark again from the next update.
		world:update_anchors("left")
		expect_bars({}, { 250, 320, 390 }, "the left anchor, at once")
		expect_writes(t, world, { 3, 4, 5 }, "the left anchor")
		expect_bars({ "0 over 12 shrunk", "0 over 12 shrunk", "0 over 12 shrunk" }, { 250, 320, 390 }, "the left anchor")
		expect_quiet(t, world, 3, "the left anchor")
		world:update_anchors("center")
		expect_writes(t, world, { 3, 4, 5 }, "the centre anchor")
		expect_bars(TWO, { 180, 189, 180 }, "the centre anchor")
		expect_quiet(t, world, 3, "the centre anchor")

		-- (i) The indicators off: every bar back where vanilla puts it at once (the setting's handler);
		-- on again, bar 4 below the mark from the next update.
		world:set("show_vanilla_boss_bar_indicators", false)
		expect_bars({}, { 180, 180, 180 }, "indicators off")
		run(t, world, 3, "indicators off")
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 3, "indicators on")
		expect_bars(TWO, { 180, 189, 180 }, "indicators on")

		-- (j) The mod disabled (its teardown) puts the bars back at once; enabled, the next update moves bar
		-- 4 again. A reload: the old load's teardown puts it back, the new load moves it once (189, not
		-- 198).
		world:disable()
		expect_bars({}, { 180, 180, 180 }, "disabled")
		world:enable()
		run(t, world, 3, "enabled")
		expect_bars(TWO, { 180, 189, 180 }, "enabled")
		world:reload()
		expect_bars({}, { 180, 180, 180 }, "reloaded, at once")
		run(t, world, 3, "reloaded")
		expect_bars(TWO, { 180, 189, 180 }, "reloaded")

		-- A reload whose teardown misses the element (neither the HUD nor the tracked element holds it):
		-- bar 4 stays moved, and the new load finds the old load's records (persistent tables), so it
		-- moves it no further (189, not 198).
		world.hud._elements.HudElementBossHealth = nil
		world.mod._boss_health_element = nil
		world:reload()
		world.hud._elements.HudElementBossHealth = world.element
		t.eq(world:mapping()[4].group.health.offset[2], 189, "a reload that missed the element: bar 4 kept")
		run(t, world, 3, "reloaded past the element")
		expect_bars(TWO, { 180, 189, 180 }, "reloaded past the element")

		-- (k) A marked top boss dying: vanilla stops counting its marks once its health is dead
		-- (hud_element_boss_health.lua:280-283) but keeps drawing its bar and the marks last written
		-- while its unit is alive (:399-403), so bar 3 stays below them; once the dying boss is gone and the
		-- bars move up, its count no longer matters.
		local marked = world:mapping()[2].target.unit

		world:set_grudge_marks(marked, 2)
		run(t, world, 3, "marks on the right again")
		expect_bars(TWO, { 206, 189, 180 }, "marks on the right again")
		world:kill(marked)
		run(t, world, 6, "the marked boss dying")
		t.eq(world:mapping()[3].group.health.offset[2], 206, "the marked boss dying: bar 3")
		world:despawn(marked)
		world:finish(marked)
		run(t, world, 6, "the marked boss gone")
		t.eq(#world:mapping(), 4, "four bars")
		expect_bars(TWO, { 180, 189 }, "the marked boss gone")
	end },

	{ "bars 3 and 4 stay below grudge marks when vanilla's draw lays the bars out (UIThrottle)", function(t)
		-- Elements update every third frame and draw every frame. Four bosses, one mark on the left top
		-- bar's: bar 4 (group 5) below it.
		local world = world_of(t, { throttle = 3 })
		local units = {}

		for k = 1, 4 do
			units[k] = steady_boss(world, k)
		end

		world:set_grudge_marks(units[1], 1)
		-- Frames 3, 6 and 9 update (check_bars wants a state on every shown bar).
		world:frames(9)
		check_bars(t, world, nil, "four: ")
		t.eq(world:mapping()[4].group.health.offset[2], 189, "bar 4 below the mark")

		-- A fifth boss starts right after an update: the next frame only draws, which makes group 6 and
		-- lays every on-demand bar out again (:397, 508-510); bar 4 stays below the mark in that frame
		-- (check_bars, after each frame).
		repeat
			world:frame()
		until world.updated

		units[5] = steady_boss(world, 5)
		run(t, world, 1, "a fifth, drawn without an update")
		t.eq(world.updated, false, "the frame drew without an update")
		t.ok(world.element._widget_groups[6], "the draw made group 6")
		t.eq(world:mapping()[4].group.health.offset[2], 189, "bar 4 below the mark in the frame the draw laid out")
		run(t, world, 6, "five")
	end },

	{ "another mod's widget that copies a moved bar's place moves with it once (NumericUI's numbers)", function(t)
		-- NumericUI's update hook makes the numbers of an on-demand bar once, copying its bar's and
		-- toughness bar's offsets by value, and its hook on the anchor event copies them again
		-- (NumericUI/scripts/mods/NumericUI/BossHealth.lua:179-219, 223-260, 309-321). Its hooks run
		-- before or after Healthbars' by load order, and its numbers can be switched on while a bar is
		-- moved. Here a stand-in of both hooks.
		local function scenario(label, first, later)
			local world = world_of(t)
			local u = { steady_boss(world, 1), steady_boss(world, 2) }

			run(t, world, 12, label)
			world:set_grudge_marks(u[2], 2)
			run(t, world, 3, label)

			local on = not later

			local function follow(text, bar)
				text.scenegraph_id = bar.scenegraph_id
				text.offset[1], text.offset[2] = bar.offset[1], bar.offset[2]
			end

			local function make(self)
				if not on then
					return
				end

				local n = #self._active_targets_array

				for i = 1, math.min(n, self._max_health_bars) do
					local index = n > 1 and i + 1 or i
					local group = self._widget_groups[index]

					if group and index > 3 and not group.numbers_health then
						local definition = world.definitions.right_side_widget_template.toughness

						group.numbers_health = self:_create_widget("numbers_health_" .. index, world.env.deep_clone(definition))
						group.numbers_toughness = self:_create_widget("numbers_toughness_" .. index,
							world.env.deep_clone(definition))
						follow(group.numbers_health, group.health)
						follow(group.numbers_toughness, group.toughness)
					end
				end
			end

			local function relayout(self)
				for i = 4, #self._widget_groups do
					local group = self._widget_groups[i]

					if group.numbers_health then
						follow(group.numbers_health, group.health)
						follow(group.numbers_toughness, group.toughness)
					end
				end
			end

			local stand_in = {}

			for method, fn in pairs({ update = make, event_boss_hud_update_dynamic_bar_anchors = relayout }) do
				local hooks = world.hooks[method]
				local entry = { mod = stand_in, fn = fn, active = true }

				if first then
					table.insert(hooks, 1, entry)
				else
					hooks[#hooks + 1] = entry
				end
			end

			-- A third boss under the right top bar's two marks: bar 3 moves down 26, its numbers with it.
			u[3] = steady_boss(world, 3)
			run(t, world, 3, label .. ": a third boss")

			if later then
				on = true
				run(t, world, 3, label .. ": the numbers on")
			end

			local group = world:mapping()[3].group

			local function expect(y, where)
				t.eq(group.health.offset[2], y, label .. ", " .. where .. ": bar 3")
				t.eq(group.numbers_health.offset[2], y, label .. ", " .. where .. ": its numbers")
				t.eq(group.numbers_toughness.offset[2], y - 14, label .. ", " .. where .. ": its toughness numbers")
			end

			expect(206, "two marks")
			world:update_anchors("center")
			expect(206, "laid out again")
			run(t, world, 3, label .. ": laid out again")
			expect(206, "laid out again, three frames on")
			world:set_grudge_marks(u[2], 3)
			run(t, world, 1, label .. ": three marks")
			expect(223, "three marks")
			world:set_grudge_marks(u[2], 0)
			run(t, world, 1, label .. ": marks gone")
			expect(180, "marks gone")
			world:update_anchors("center")
			run(t, world, 3, label .. ": marks gone, laid out again")
			expect(180, "marks gone, laid out again")
		end

		scenario("after Healthbars", false, false)
		scenario("before Healthbars", true, false)
		scenario("switched on while moved, before Healthbars", true, true)
		scenario("switched on while moved, after Healthbars", false, true)
	end },

	{ "a new on-demand widget is parked until written, and made once whatever fails after", function(t)
		local world = world_of(t, { protect = true })
		local element = world.element
		local u = { steady_boss(world, 1), steady_boss(world, 2) }
		local Status = world:status()
		local present = Status.present
		local armed = true

		run(t, world)

		-- A third boss lands on the on-demand group 4: its widget is made, and its first write throws.
		Status.present = function(...)
			if armed then
				armed = false

				error("planted")
			end

			return present(...)
		end
		u[3] = steady_boss(world, 3)
		world:frame()
		Status.present = present

		local widget = world:indicator(element._widget_groups[4])

		t.eq(#world.errors, 1)
		t.ok(widget, "made")
		t.eq(element._widget_groups[4].healthbars_indicators, nil, "parked at creation, out of its group")
		t.eq(widget.visible, false, "hidden at creation")
		t.eq(widget.content.healthbars_indicator_active, false, "marked unwritten")
		t.eq(#BossWorld.drawn_passes(widget), 0, "a pass drawn")
		expect_writes(t, world, { 3 }, "the next frame")
		expect_quiet(t, world, 6, "written")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)
		t.eq(#world.errors, 1)

		-- A fourth boss, on group 5, whose health widget's offset cannot be read (vanilla read it only in
		-- the anchor event that came with the group): the widget is parked before that read fails, so
		-- later frames make no other, and they never read the health widget's offset (an on-demand bar's
		-- row rule reads only its own widget and the targets; vanilla's own draw reads that offset every
		-- frame, ui_widget.lua:718).
		u[4] = steady_boss(world, 4)

		local group = element:_get_or_create_widget_group(5)
		local health = group.health

		group.health = setmetatable({}, {
			__index = function(_, key)
				if key == "offset" then
					error("planted offset")
				end

				return health[key]
			end,
			__newindex = health,
		})
		world:frames(12)
		widget = world:indicator(group)
		t.eq(#world.errors, 1 + 1, "one planted-offset error, from the widget's creation only")

		for i = 2, #world.errors do
			t.ok(tostring(world.errors[i]):find("planted offset", 1, true), tostring(world.errors[i]))
		end

		t.ok(widget, "made")
		t.eq(world.created.healthbars_indicators_dynamic_2, 1)

		-- With the health widget back, the next anchor event places it.
		local errors = #world.errors

		group.health = health
		world:update_anchors()
		t.same({ widget.offset[1], widget.offset[2] }, { -170, 180 })
		t.eq(widget.scenegraph_id, "extra_anchor_center")
		run(t, world, 12, "placed")
		t.eq(#world.errors, errors)
	end },

	{ "vanilla's anchor event moves Healthbars' on-demand widgets with their bars, and no other", function(t)
		local world = world_of(t)
		local groups = world.element._widget_groups

		bosses(world, 4)
		run(t, world)

		-- A widget moved away: the event, through the event manager as vanilla's callers send it,
		-- puts it back on its bar.
		local widget = world:indicator(groups[4])

		widget.offset[1], widget.offset[2] = 0, 0
		widget.scenegraph_id = "health_bar"
		world:update_anchors()
		t.eq(widget.scenegraph_id, "extra_anchor_center")
		t.same({ widget.offset[1], widget.offset[2] }, { 170, 180 })
		run(t, world, 3, "laid out again")

		-- Another layout (the left anchor: vanilla's own draw has no node for it in 1.14.2, but the
		-- event lays the bars out): the widgets follow the node and the offset, copied.
		world:update_anchors("left")

		for k = 1, 2 do
			local group = groups[k + 3]
			local w = world:indicator(group)

			t.eq(w.scenegraph_id, "extra_anchor_left", "group " .. (k + 3))
			t.same({ w.offset[1], w.offset[2] }, { 0, 250 + (k - 1) * 70 }, "group " .. (k + 3))
			t.ok(w.offset ~= group.health.offset, "group " .. (k + 3) .. " shares the bar's offset table")
		end

		world:update_anchors("center")
		run(t, world, 3, "centre again")

		-- Recolor-like groups carry copies of the static widgets, without the mark: the event (which
		-- Recolor itself never sends) moves their health widgets but leaves their indicator widgets.
		local recolor = world_of(t, { recolor = { lines = 3, columns = 4 } })
		local recolor_groups = recolor.element._widget_groups
		local before = {}

		bosses(recolor, 12)
		run(t, recolor)

		-- A group 4 or up off vanilla's on-demand node without an indicator widget (copies made from
		-- definitions without Healthbars' own): Healthbars makes none for it.
		local copy = recolor:indicator(recolor_groups[5])

		recolor:remove_indicator(recolor_groups[5])
		recolor:frames(12)
		t.eq(recolor:indicator(recolor_groups[5]), nil, "a widget made off vanilla's on-demand node")
		t.eq(recolor.created.healthbars_indicators_dynamic_2, nil)
		recolor_groups[5].healthbars_indicators = copy

		for index = 4, #recolor_groups do
			local w = recolor:indicator(recolor_groups[index])

			before[index] = { w.scenegraph_id, w.offset[1], w.offset[2], w.offset[3] }
		end

		recolor:update_anchors()

		for index = 4, #recolor_groups do
			local w = recolor:indicator(recolor_groups[index])

			t.same({ w.scenegraph_id, w.offset[1], w.offset[2], w.offset[3] }, before[index], "group " .. index)
		end

		t.eq(recolor.created.healthbars_indicators_dynamic_1, nil, "an on-demand widget with Recolor")
	end },

	{ "no on-demand widget while the indicators are off; made at the first update once they are on", function(t)
		local world = world_of(t, { settings = { show_vanilla_boss_bar_indicators = false } })
		local element = world.element

		bosses(world, 4)
		run(t, world, 12, "off")
		t.eq(world:indicator(element._widget_groups[4]), nil)
		t.eq(world:indicator(element._widget_groups[5]), nil)
		t.eq(world.created.healthbars_indicators_dynamic_1, nil)

		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 1, "on")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)
		t.eq(world.created.healthbars_indicators_dynamic_2, 1)
		t.eq(world:indicator(element._widget_groups[4]).visible, true)

		-- Off again: they stay, hidden, until the HUD is rebuilt.
		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 12, "off again")
		t.ok(world:indicator(element._widget_groups[4]))
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 3, "on again")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)

		-- Each Psykhanium gate on a new element (only active in the Psykhanium, outside it; the
		-- Psykhanium's vanilla bars only): none made; made at the first update once it opens.
		for _, gate in ipairs({ "only_active_in_psykhanium", "_psykhanium_vanilla_only" }) do
			local before = world.created.healthbars_indicators_dynamic_1

			if gate == "only_active_in_psykhanium" then
				world:set(gate, true)
				t.eq(world.mod._inactive_outside_psykhanium, true)
			else
				world.mod[gate] = true
			end

			world:rebuild()
			run(t, world, 12, gate)
			t.eq(world:indicator(world.element._widget_groups[4]), nil, gate)
			t.eq(world.created.healthbars_indicators_dynamic_1, before, gate)

			if gate == "only_active_in_psykhanium" then
				world:set(gate, false)
			else
				world.mod[gate] = false
			end

			run(t, world, 1, gate .. " open")
			t.eq(world.created.healthbars_indicators_dynamic_1, before + 1, gate)
		end

		-- With the indicators off, the on-demand bars without a widget cost the handler no allocation.
		world:set("show_vanilla_boss_bar_indicators", false)
		world:rebuild()
		run(t, world, 12, "off on a new element")
		t.eq(handler_bytes(world, 600), 0, "bytes allocated in the handler")
		t.eq(world:indicator(world.element._widget_groups[4]), nil)
	end },

	{ "a widget that shows nothing is parked out of its group, so vanilla's draw never reaches it", function(t)
		local world = world_of(t)
		local element = world.element
		local u = {}

		-- Four bosses; the third (bar 3, the on-demand group 4) without an effect.
		for k = 1, 4 do
			u[k] = world:add_boss(BossWorld.BREEDS.plague_ogryn)

			if k ~= 3 then
				world:add_buff(u[k], "bleed", k)
			end

			world:start(u[k])
		end

		run(t, world, 12, "one boss without an effect")

		local bare = element._widget_groups[4]
		local widget = world:indicator(bare)

		t.ok(widget, "the bare boss's widget made")
		t.eq(bare.healthbars_indicators, nil, "parked")
		t.eq(world:was_drawn(widget), false, "not drawn")

		-- Vanilla's anchor event moves a parked widget with its bar too.
		widget.offset[1], widget.offset[2] = 0, 0
		widget.scenegraph_id = "health_bar"
		world:update_anchors()
		t.eq(widget.scenegraph_id, bare.health.scenegraph_id, "a parked widget follows its bar: node")
		t.same({ widget.offset[1], widget.offset[2] }, { bare.health.offset[1], bare.health.offset[2] },
			"a parked widget follows its bar: offset")
		t.ok(element._widget_groups[2].healthbars_indicators, "a widget that shows something in its group")

		-- An effect on the bare boss: in its group and drawn from its next poll (within 0.1 s).
		world:add_buff(u[3], "bleed", 1)
		writes_over(t, world, 7, "the bare boss bleeds")
		t.eq(bare.healthbars_indicators, widget, "back in its group")
		t.eq(world:was_drawn(widget), true, "drawn")

		-- The setting off: every widget parked and none drawn; on again: all back.
		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 3, "off")

		for index = 2, 5 do
			t.eq(element._widget_groups[index].healthbars_indicators, nil, "group " .. index .. " parked while off")
		end

		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 3, "on")

		for index = 2, 5 do
			t.ok(element._widget_groups[index].healthbars_indicators, "group " .. index .. " back")
		end

		-- Disabled: the teardown hides and parks them, and they stay parked; enabled: all back.
		world:disable()
		world:frames(3)

		for index = 2, 5 do
			t.eq(element._widget_groups[index].healthbars_indicators, nil, "group " .. index .. " parked while disabled")
		end

		world:enable()
		run(t, world, 3, "enabled")

		for index = 2, 5 do
			t.ok(element._widget_groups[index].healthbars_indicators, "group " .. index .. " back after enabling")
		end

		-- A reload while they are parked: the new load finds them, makes none, and shows them.
		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 3, "off before the reload")
		world:reload()
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 3, "after the reload")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)
		t.eq(world.created.healthbars_indicators_dynamic_2, 1)
		t.eq(world:indicator(bare), widget, "the same widget")
		t.eq(bare.healthbars_indicators, widget, "in its group")
	end },

	{ "under an update interval (UIThrottle), a group the draw made gets its widget at the next update", function(t)
		local world = world_of(t, { throttle = 3 })
		local element = world.element
		local u = { steady_boss(world, 1), steady_boss(world, 2) }

		-- Frames 3 and 6 update (check_bars wants a state on every shown bar).
		world:frames(6)
		check_bars(t, world, nil, "two bosses: ")

		-- Right after an update a third boss starts; the next frames only draw, and the draw makes its
		-- group (hud_element_boss_health.lua:397, 493-513).
		repeat
			world:frame()
		until world.updated

		u[3] = steady_boss(world, 3)
		run(t, world, 1, "drawn")
		t.eq(world.updated, false)

		local group = element._widget_groups[4]

		t.ok(group, "group 4 made by the draw")
		t.eq(world:indicator(group), nil, "a widget before an update")

		while not world.updated do
			run(t, world, 1, "until the update")
		end

		t.ok(world:indicator(group), "made at the update")
		t.eq(world:indicator(group).visible, true)
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)
		run(t, world, 12, "later")
		t.eq(world.created.healthbars_indicators_dynamic_1, 1)
	end },

	{ "a reload: the old load's on-demand widgets are hidden, kept and written by the new load", function(t)
		local world = world_of(t)
		local element = world.element
		local u = {}

		for k = 1, 5 do
			u[k] = steady_boss(world, k)
		end

		run(t, world)

		local old = {}

		for index = 4, 6 do
			old[index] = world:indicator(element._widget_groups[index])
			t.eq(old[index].visible, true, "group " .. index)
		end

		world:reload()

		for index = 4, 6 do
			t.eq(old[index].visible, false, "hidden by the teardown, group " .. index)
			t.eq(old[index].content.healthbars_indicator_active, false, "group " .. index)
		end

		-- The new load writes every bar once, the on-demand ones into the old load's widgets.
		expect_writes(t, world, { 1, 2, 3, 4, 5 }, "the new load")
		expect_quiet(t, world, 12, "the new load")

		for index = 4, 6 do
			local name = "healthbars_indicators_dynamic_" .. (index - 3)

			t.eq(world:indicator(element._widget_groups[index]), old[index], "group " .. index)
			t.eq(world.created[name], 1, name)
			t.eq(old[index].visible, true, "group " .. index)
		end

		-- The new load's anchor hook moves them: they carry the mark.
		old[4].offset[1] = 0
		world:update_anchors()
		t.eq(old[4].offset[1], 170)

		-- A sixth boss: group 7's widget, made by the new load.
		u[6] = steady_boss(world, 6)
		expect_writes(t, world, { 6 }, "a sixth boss")
		t.eq(world.created.healthbars_indicators_dynamic_4, 1)
	end },

	{ "without the on-demand bars' size or their node, nothing is made, and nothing fails or logs", function(t)
		-- No size_extra when Healthbars loads (hud_element_boss_health_settings.lua:20-23, new in 1.14).
		local world = world_of(t, { size_extra = false, protect = true })
		local logs = logged(world)

		-- Marks over bars 3 and 4: without Healthbars' widget on them, they stay where vanilla puts them
		-- (check_bars' place check).
		local u = bosses(world, 6)

		world:set_grudge_marks(u[1], 3)
		world:set_grudge_marks(u[2], 3)
		run(t, world, 30, "no size")

		for index = 4, 7 do
			t.eq(world:indicator(world.element._widget_groups[index]), nil, "group " .. index)
		end

		t.eq(world.created.healthbars_indicators_dynamic_1, nil)
		t.eq(#world.errors, 0)
		t.eq(logged(world), logs, "log lines")
		t.eq(handler_bytes(world, 300), 0, "bytes allocated in the handler without the size")

		-- No extra_anchor_center node in the element's scenegraph definition (the bars' node of a later
		-- patch): the element's own copy of its definitions, without it.
		local other = world_of(t, { protect = true })
		local element = other.element
		local definitions, scenegraph = {}, {}

		for k, v in pairs(element._definitions) do
			definitions[k] = v
		end

		for k, v in pairs(definitions.scenegraph_definition) do
			scenegraph[k] = v
		end

		scenegraph.extra_anchor_center = nil
		definitions.scenegraph_definition = scenegraph
		element._definitions = definitions
		other.without_node = true
		logs = logged(other)
		u = bosses(other, 6)
		other:set_grudge_marks(u[1], 3)
		other:set_grudge_marks(u[2], 3)
		run(t, other, 30, "no node")

		for index = 4, 7 do
			t.eq(other:indicator(element._widget_groups[index]), nil, "group " .. index)
		end

		t.eq(other.created.healthbars_indicators_dynamic_1, nil)
		t.eq(#other.errors, 0)
		t.eq(logged(other), logs, "log lines")
		t.eq(handler_bytes(other, 300), 0, "bytes allocated in the handler without the node")
	end },

	-- The top bars' adaptive layout (increment 8e). The bounds for a name centred over its bar: the two
	-- rows of k per row clear a name W wide while W <= 640 - 58 k on the single bar and W <= 305 - 58 k
	-- on a double bar.
	{ "a narrow boss name keeps the two rows; a wide one moves the indicators above the name", function(t)
		-- One Plague Ogryn (137) on the single bar: two rows with every DoT and debuff it can have (k = 6).
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = NARROW }) })
		local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

		world:start(unit)
		run(t, world, 3, "no effect")

		for _, name in ipairs(ALL_EFFECTS) do
			world:add_buff(unit, name, 1)
			writes_over(t, world, 7, name)
			t.eq(above_name(world:indicator(world:mapping()[1].group)), false, name)
		end

		t.eq(world:mapping()[1].target.healthbars_vanilla_boss_indicator_state.n, 12, "every effect shown")

		-- A wide name (340) on the single bar: two rows up to 5 debuffs, above the name from the sixth,
		-- in slots 1-6 from the bar's left end.
		world = world_of(t, { name_width = widths({ chaos_spawn = WIDE }) })
		unit = world:add_boss(BossWorld.BREEDS.chaos_spawn, { expire = false })
		world:start(unit)
		run(t, world, 3, "no effect")

		for k = 1, 6 do
			world:add_buff(unit, DEBUFFS[k], 1)
			writes_over(t, world, 7, DEBUFFS[k])

			local widget = world:indicator(world:mapping()[1].group)

			t.eq(above_name(widget), k == 6, k .. " debuffs")

			if k == 6 then
				for slot = 1, 16 do
					local style = widget.style["boss_status_icon_" .. slot]

					t.eq(occupied(widget, slot), slot <= 6, "slot " .. slot)
					t.same({ style.offset[1], style.offset[2] }, { -307.5 + 29 * (slot - 1), -77 }, "slot " .. slot)
				end
			end
		end

		-- Two Plague Ogryns: two rows with 2 debuffs each; a third moves that bar above the name in one
		-- write, and its end puts it back in one write.
		world = world_of(t, { name_width = widths({ chaos_plague_ogryn = NARROW }) })

		local u = {}

		for k = 1, 2 do
			u[k] = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
			world:add_buff(u[k], DEBUFFS[1], 1)
			world:add_buff(u[k], DEBUFFS[2], 1)
			world:start(u[k])
		end

		run(t, world, 12, "two debuffs each")

		for i, bar in ipairs(world:mapping()) do
			t.eq(above_name(world:indicator(bar.group)), false, "bar " .. i)
		end

		world:add_buff(u[2], DEBUFFS[3], 1)

		local total, bars = writes_over(t, world, 12, "a third debuff")

		t.eq(total, 1, "a third debuff")
		t.same(bars, { 2 }, "a third debuff")
		t.eq(above_name(world:indicator(world:mapping()[2].group)), true, "a third debuff")
		t.eq(above_name(world:indicator(world:mapping()[1].group)), false, "the other bar")

		world:fake(u[2]):remove(DEBUFFS[3], 1)
		total, bars = writes_over(t, world, 12, "the third debuff gone")
		t.eq(total, 1, "the third debuff gone")
		t.same(bars, { 2 }, "the third debuff gone")
		t.eq(above_name(world:indicator(world:mapping()[2].group)), false, "the third debuff gone")
	end },

	{ "the layout follows the bar: above the name on a double bar, two rows on the single bar", function(t)
		local world = world_of(t, { name_width = widths({ chaos_spawn = WIDE, chaos_plague_ogryn = NARROW }) })
		local spawn = world:add_boss(BossWorld.BREEDS.chaos_spawn, { expire = false })

		-- Three debuffs: k = 3, which a name 340 wide leaves room for on the single bar only.
		for k = 1, 3 do
			world:add_buff(spawn, DEBUFFS[k], 1)
		end

		world:start(spawn)

		local ogryn = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

		world:add_buff(ogryn, DEBUFFS[1], 1)
		world:start(ogryn)
		run(t, world, 12, "two bars")
		expect_quiet(t, world, 12, "two bars")

		local function spawn_above()
			return above_name(world:indicator(world:mapping()[1].group))
		end

		t.eq(spawn_above(), true, "the wide name on a double bar")
		t.eq(above_name(world:indicator(world:mapping()[2].group)), false, "the narrow name on a double bar")

		world:finish(ogryn)
		expect_writes(t, world, { 1 }, "one bar")
		t.eq(world:mapping()[1].index, 1)
		t.eq(spawn_above(), false, "the wide name on the single bar")
		expect_quiet(t, world, 12, "one bar")

		ogryn = steady_boss(world, 2)
		expect_writes(t, world, { 1, 2 }, "two bars again")
		t.eq(spawn_above(), true, "the wide name on a double bar again")
		expect_quiet(t, world, 12, "two bars again")
	end },

	{ "a boss name is measured once per target, text and font size, with the update's renderer", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW }) })
		-- The target tables that were on a top bar (bars 1 and 2) while the indicators were shown.
		local seen = {}

		local function frames(count, label)
			for f = 1, count do
				world:frame()
				check_bars(t, world, nil, label .. ", frame " .. f .. ": ")

				local array = world.element._active_targets_array

				if indicators_on(world) then
					for i = 1, math.min(#array, 2) do
						seen[array[i]] = true
					end
				end
			end
		end

		local function expect_measures(label)
			local count = 0

			for _ in pairs(seen) do
				count = count + 1
			end

			t.eq(#world.measures, count, label .. ": measurements")
		end

		local u = { steady_boss(world, 1), steady_boss(world, 2) }

		frames(12, "two bosses")
		expect_measures("two bosses")

		-- On bar 3 (an on-demand group, one row): not measured.
		u[3] = steady_boss(world, 3)
		frames(12, "a third")
		expect_measures("a third")
		t.eq(world:mapping()[3].target.healthbars_name_text, nil, "bar 3 measured")

		-- A re-sort: the twin first, the second boss onto bar 3 and back after BossHealthFix's removal and
		-- re-insert of the twin.
		local twin = world:add_boss(BossWorld.BREEDS.twin, { expire = false })
		local twin_target

		world:add_buff(twin, "bleed", 4)
		world:start(twin)
		frames(12, "the twin")
		expect_measures("the twin")
		twin_target = world:mapping()[1].target
		t.ok(world:prune(twin))
		frames(12, "the twin removed")
		world:insert(twin_target, 1)
		frames(12, "the twin back")
		expect_measures("the twin back")

		-- The setting off and on, and a reload: the measurements stay on the targets.
		world:set("show_vanilla_boss_bar_indicators", false)
		frames(3, "off")
		world:set("show_vanilla_boss_bar_indicators", true)
		frames(12, "on")
		world:reload()
		frames(12, "reloaded")
		expect_measures("reloaded")

		-- The first boss ends, the twin is removed: the third boss reaches a top bar, measured once.
		world:finish(u[1])
		frames(12, "an end")
		t.ok(world:prune(twin))
		frames(12, "the third on a top bar")
		expect_measures("the third on a top bar")
		t.ok(world:mapping()[2].target.healthbars_name_text ~= nil, "the third measured")

		-- A HUD rebuild: new target tables, measured again.
		world:rebuild()
		frames(12, "rebuilt")
		expect_measures("rebuilt")

		for i, measure in ipairs(world.measures) do
			t.eq(measure.font_size, 22, "measurement " .. i .. ": a top bar's font size")
			t.eq(measure.renderer, world.ui_renderer, "measurement " .. i .. ": the update's renderer")
		end
	end },

	{ "the name's font size changes on a top bar: measured again once, then quiet", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE }) })

		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world)
		expect_quiet(t, world, 6, "two bosses")
		t.eq(#world.measures, 2)

		local text_style = world:mapping()[1].group.health.style.text

		-- Another size, then the first again: the record holds one text and size, so each is measured.
		for k, size in ipairs({ 18, 22 }) do
			local label = "font " .. size

			text_style.font_size = size

			local writes = counted_frame(world)

			check_bars(t, world, nil, label .. ": ")
			t.ok(writes <= 1, label .. ": writes " .. writes)
			t.eq(#world.measures, 2 + k, label)
			t.eq(world.measures[2 + k].font_size, size, label)
			expect_quiet(t, world, 12, label)
			t.eq(#world.measures, 2 + k, label .. ", later")
		end
	end },

	{ "without a renderer the top bars keep their two rows; written once when the name is measured", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local handler, element = world:handler("update"), world.element
		local u = { steady_boss(world, 1), steady_boss(world, 2) }

		-- Healthbars' handler alone, as an update without a renderer would call it, before any frame.
		for _, unit in ipairs(u) do
			world:fake(unit):update(world.now)
		end

		for _ = 1, 12 do
			handler(element, 1 / 60)
		end

		t.eq(#world.measures, 0, "measured without a renderer")

		for i, bar in ipairs(world:mapping()) do
			local widget = world:indicator(bar.group)
			local definition = world.definition_of[widget]

			t.eq(widget.content.healthbars_indicator_active, true, "bar " .. i .. " written")
			t.ok(occupied(widget, 9), "bar " .. i .. ": its Bleed by the bar")

			for slot = 1, 16 do
				local id = "boss_status_icon_" .. slot

				t.same(widget.style[id].offset, definition.style[id].offset, "bar " .. i .. " slot " .. slot)
			end
		end

		-- The first frame with the renderer: each top bar once, above the name; then nothing.
		expect_writes(t, world, { 1, 2 }, "the renderer")
		t.eq(#world.measures, 2)

		for i, bar in ipairs(world:mapping()) do
			t.eq(above_name(world:indicator(bar.group)), true, "bar " .. i)
		end

		expect_quiet(t, world, 12, "measured")
	end },

	{ "a measurement that fails keeps the two rows and is not tried again", function(t)
		local function warnings(world)
			local count = 0

			for _, call in ipairs(world.env.calls) do
				if call.kind == "warning" and tostring(call.args[1]):find("Boss name not measured", 1, true) then
					count = count + 1
				end
			end

			return count
		end

		local cases = {
			{ "a throw", function()
				error("planted measurement")
			end, -1 },
			{ "NaN", function()
				return 0 / 0
			end, -1 },
			{ "nil", function()
				return nil
			end, -1 },
			{ "a negative width", function()
				return -3
			end, -1 },
			-- As wide as the name's box or wider: the name wraps.
			{ "a wrapped name", function()
				return 700
			end, 700 },
			{ "exactly the box's width", function()
				return 640
			end, 640 },
		}

		for _, case in ipairs(cases) do
			local label = case[1]
			local world = world_of(t, { name_width = case[2] })

			steady_boss(world, 1)
			steady_boss(world, 2)
			run(t, world, 60, label)
			t.eq(#world.measures, 2, label .. ": measurements")

			for i, bar in ipairs(world:mapping()) do
				local widget = world:indicator(bar.group)

				t.eq(bar.target.healthbars_name_width, case[3], label .. ": bar " .. i)
				t.eq(above_name(widget), false, label .. ": bar " .. i)
				t.ok(occupied(widget, 9), label .. ": bar " .. i .. " shows its Bleed by the bar")
			end

			t.eq(warnings(world), label == "a throw" and 1 or 0, label .. ": warnings")

			if label == "a throw" then
				-- A reload keeps the targets' records; a HUD rebuild's new targets are measured again, and
				-- the new load warns once.
				world:reload()
				run(t, world, 12, "reloaded")
				t.eq(#world.measures, 2, "measured again after a reload")
				t.eq(warnings(world), 1, "warnings after a reload")
				world:rebuild()
				run(t, world, 12, "rebuilt")
				t.eq(#world.measures, 4, "the new targets measured")
				t.eq(warnings(world), 2, "the new load's warning")
			end
		end
	end },

	{ "the name elsewhere, on another node or another widget offset: the two rows, or a new edge", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE }) })

		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world)
		expect_quiet(t, world, 6, "two bosses")

		local group = world:mapping()[1].group
		local health, widget = group.health, world:indicator(group)

		t.eq(above_name(widget), true, "a wide name")

		-- The name moved (a patch, or another mod that moves only the health widget): the two rows.
		health.style.text.offset[2] = -20
		expect_writes(t, world, { 1 }, "the name lower")
		t.eq(above_name(widget), false, "the name lower")
		expect_quiet(t, world, 12, "the name lower")
		health.style.text.offset[2] = -48
		expect_writes(t, world, { 1 }, "the name back")
		t.eq(above_name(widget), true, "the name back")

		-- The health widget on another node (as vanilla's anchor event can put a Recolor group): the two
		-- rows.
		local node = health.scenegraph_id

		health.scenegraph_id = "elsewhere"
		expect_writes(t, world, { 1 }, "another node")
		t.eq(above_name(widget), false, "another node")
		expect_quiet(t, world, 12, "another node")
		health.scenegraph_id = node
		expect_writes(t, world, { 1 }, "the node back")

		-- The health widget alone moved down (another mod that moves only it): its name is no longer 48
		-- above the indicators' centre, so the two rows.
		health.offset[2] = 30
		expect_writes(t, world, { 1 }, "the bar lower")
		t.eq(above_name(widget), false, "the bar lower")
		expect_quiet(t, world, 12, "the bar lower")
		health.offset[2] = 0
		expect_writes(t, world, { 1 }, "the bar back")
		t.eq(above_name(widget), true, "the bar back")

		-- The indicator widget alone moved right: the name's edge is 100 further left in its frame, a new
		-- key, written once.
		widget.offset[1] = health.offset[1] + 100
		expect_writes(t, world, { 1 }, "the indicators moved")
		t.eq(above_name(widget), true, "the indicators moved")
		expect_quiet(t, world, 12, "the indicators moved")
		widget.offset[1] = health.offset[1]
		expect_writes(t, world, { 1 }, "the indicators back")
		expect_quiet(t, world, 12, "the indicators back")

		-- An offset that is not a number (another mod's arithmetic gone wrong): no edge, the two rows,
		-- written once; a NaN key would never equal itself and be written in every frame.
		widget.offset[1] = 0 / 0
		expect_writes(t, world, { 1 }, "a NaN offset")
		t.eq(above_name(widget), false, "a NaN offset")
		expect_quiet(t, world, 12, "a NaN offset")
		widget.offset[1] = health.offset[1]
		expect_writes(t, world, { 1 }, "the offset back")
		t.eq(above_name(widget), true, "the offset back")
	end },

	{ "a two-row widget whose name is not at -48, or not on its node, is never measured", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local groups = world.element._widget_groups

		-- Before any frame measured them: the names moved, so nothing is measured.
		groups[2].health.style.text.offset[2] = -20
		groups[3].health.style.text.offset[2] = -20
		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world, 12, "names moved")
		t.eq(#world.measures, 0, "measured with the name elsewhere")
		groups[2].health.style.text.offset[2] = -48
		groups[3].health.style.text.offset[2] = -48
		run(t, world, 12, "names back")
		t.eq(#world.measures, 2, "measured once the names are back")

		-- With another font size (a miss in the cache), the name elsewhere or on another node: still
		-- nothing measured.
		local health = groups[2].health

		health.style.text.offset[2], health.style.text.font_size = 20, 16
		run(t, world, 12, "the name elsewhere, font 16")
		t.eq(#world.measures, 2, "nothing measured with the name elsewhere")
		health.style.text.offset[2], health.style.text.font_size = -48, 22
		run(t, world, 12, "the name back")

		local node = health.scenegraph_id

		health.scenegraph_id, health.style.text.font_size = "elsewhere", 16
		run(t, world, 12, "another node, font 16")
		t.eq(#world.measures, 2, "nothing measured on another node")
		health.scenegraph_id, health.style.text.font_size = node, 22
		run(t, world, 12, "the node back")
		t.eq(#world.measures, 2, "the node back")
	end },

	{ "a group another mod moves as a whole keeps its row key: no write, no measurement", function(t)
		local world = world_of(t, { name_width = widths({ chaos_plague_ogryn = NARROW }) })

		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world)
		expect_quiet(t, world, 6, "two bosses")

		-- The right bar's group (Literal Blight Marks moves whole groups through their offsets by amounts
		-- that need not be exact in binary).
		local group = world.element._widget_groups[3]
		local widget = world:indicator(group)
		local measures = #world.measures
		local before = world.env.deep_clone(widget.style)

		for _, x in ipairs({ 88.5001, -1234.5678, 0.1 }) do
			group.health.offset[1], widget.offset[1] = x, x
			expect_quiet(t, world, 6, "moved to " .. x)
			t.eq(#world.measures, measures, "moved to " .. x)
			t.same(widget.style, before, "moved to " .. x)
		end
	end },

	{ "a boss name's text changes: measured once, written once; the old text back, the same again", function(t)
		local base = widths({ chaos_plague_ogryn = NARROW })
		-- The longer text is 150 wider: over the double bar's rows.
		local world = world_of(t, { name_width = function(text, style)
			return base(text, style) + (text:sub(-2) == " X" and 150 or 0)
		end })

		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world)
		expect_quiet(t, world, 6, "two bosses")

		local target = world:mapping()[1].target
		local widget = world:indicator(world:mapping()[1].group)
		local text = target.localized_display_name
		local measures = #world.measures

		t.eq(above_name(widget), false, "the name")
		target.localized_display_name = text .. " X"
		expect_writes(t, world, { 1 }, "a longer name")
		t.eq(#world.measures, measures + 1, "a longer name")
		t.eq(above_name(widget), true, "a longer name")
		expect_quiet(t, world, 12, "a longer name")
		target.localized_display_name = text
		expect_writes(t, world, { 1 }, "the name back")
		t.eq(#world.measures, measures + 2, "the name back")
		t.eq(above_name(widget), false, "the name back")
		expect_quiet(t, world, 12, "the name back")
		t.eq(#world.measures, measures + 2, "the name back, later")
	end },

	{ "the spectator HUD's element measures its own targets once", function(t)
		local world = world_of(t, { spectator = true, name_width = widths({ chaos_plague_ogryn = WIDE }) })

		bosses(world, 2)
		run(t, world)
		t.eq(#world.measures, 4, "two targets of each element")

		for _, measure in ipairs(world.measures) do
			t.eq(measure.renderer, world.ui_renderer)
		end

		for _, element in ipairs(world:elements()) do
			for i, bar in ipairs(world:mapping(element)) do
				t.eq(above_name(world:indicator(bar.group)), true, "bar " .. i)
			end
		end

		run(t, world, 12, "later")
		t.eq(#world.measures, 4, "later")
	end },

	{ "Recolor-like groups with names: the top line adapts like the double bars, the lower lines one row", function(t)
		local world = world_of(t, { recolor = { lines = 3, columns = 4 }, name_width = widths({ chaos_plague_ogryn = WIDE }) })

		bosses(world, 12)
		run(t, world)

		local top, lower = 0, 0

		for i, bar in ipairs(world:mapping()) do
			local widget = world:indicator(bar.group)

			if widget.offset[2] == 0 then
				top = top + 1
				t.eq(above_name(widget), true, "bar " .. i)
			else
				lower = lower + 1
				t.eq(above_name(widget), false, "bar " .. i)

				for slot = 1, 8 do
					t.eq(occupied(widget, slot), false, "bar " .. i .. " slot " .. slot)
				end
			end
		end

		t.eq(top, 4, "bars on the top line: vanilla's groups 2 and 3 and Recolor's 4 and 5")
		t.eq(lower, 8, "bars on the lower lines")
	end },

	{ "15 indicators on every bar kind: none left out, shrunk only where a row does not fit", function(t)
		-- Every effect there is, on the stand-in jammed gunner (support/boss_world.lua): the fixtures'
		-- DoTs and debuffs (boss k with k stacks of Bleed), Brittleness, Weapon Malfunction and Stagger
		-- (its blackboard).
		local KEPT = { bleed = true, flamer_assault = true, increase_damage_taken = true }

		local function jammed(world, k)
			local unit = world:add_boss(BossWorld.BREEDS.jammed_gunner, { expire = false })

			for _, name in ipairs(ALL_EFFECTS) do
				world:add_buff(unit, name, name == "bleed" and k or 2)
			end

			world:add_buff(unit, "rending_debuff", 2)
			world:add_buff(unit, "minion_weapon_malfunction", 1)
			local blackboards = rawget(world.G, "BLACKBOARDS") or {}

			world.G.BLACKBOARDS = blackboards
			blackboards[unit] = { stagger = { num_triggered_staggers = 1 } }
			world:start(unit)

			return unit
		end

		-- A bar's widget holds its 15 indicators in one row from slot `first` on y, at `f` of full size
		-- from the bar's left end (f == 1: the definition's stride, bit for bit), each font the engine's
		-- times f (fresh_write shares the writer, so check_bars cannot tell a font left unscaled); every
		-- other slot is empty.
		local function holds(world, bar, first, y, f, label)
			local widget = world:indicator(bar.group)
			local state = bar.target.healthbars_vanilla_boss_indicator_state
			local Status = world:status()
			local x1 = world.definition_of[widget].style.boss_status_icon_1.offset[1]

			t.eq(state.n, 15, label .. ": every indicator")

			for slot = 1, 16 do
				local k = slot - first + 1
				local where = label .. ", slot " .. slot

				t.eq(occupied(widget, slot), k >= 1 and k <= 15, where)

				if k >= 1 and k <= 15 then
					local icon, text = widget.style["boss_status_icon_" .. slot], widget.style["boss_status_stacks_" .. slot]
					local font = Status.present(state, state.list[k]).font_size

					if f == 1 then
						t.ok(icon.offset[1] == x1 + 29 * (k - 1) and icon.offset[2] == y and icon.size[1] == 25 and
							text.font_size == font, string.format("%s: at %s, %s size %s font %s", where, icon.offset[1],
								icon.offset[2], icon.size[1], text.font_size))
					else
						t.ok(math.abs(icon.offset[1] - (x1 - 12.5 + (29 * (k - 1) + 12.5) * f)) < 1e-9 and icon.offset[2] == y and
							math.abs(icon.size[1] - 25 * f) < 1e-9 and math.abs(text.font_size - font * f) < 1e-12,
							string.format("%s: at %s, %s size %s font %s (%s x %s)", where, icon.offset[1], icon.offset[2],
								icon.size[1], text.font_size, font, f))
					end
				end
			end
		end

		-- A bar's widget holds its 15 indicators in the two rows: the 6 DoTs over the bar in slots 1-6
		-- where the definition has them, slot 7 empty, and the 9 debuffs by the bar in slots 8-16 at `f`
		-- of full size from the bar's left end, each font the engine's times f.
		local function holds_two(world, bar, f, label)
			local widget = world:indicator(bar.group)
			local state = bar.target.healthbars_vanilla_boss_indicator_state
			local Status = world:status()
			local definition = world.definition_of[widget]
			local x1 = definition.style.boss_status_icon_1.offset[1]

			t.eq(state.n, 15, label .. ": every indicator")

			for slot = 1, 16 do
				local where = label .. ", slot " .. slot

				t.eq(occupied(widget, slot), slot ~= 7, where)

				if slot ~= 7 then
					local k = slot < 7 and slot or slot - 1
					local icon, text = widget.style["boss_status_icon_" .. slot], widget.style["boss_status_stacks_" .. slot]
					local font = Status.present(state, state.list[k]).font_size

					if slot < 7 then
						local d = definition.style["boss_status_icon_" .. slot]

						t.ok(icon.offset[1] == d.offset[1] and icon.offset[2] == -61 and d.offset[2] == -61 and
							icon.size[1] == 25 and text.font_size == font, string.format("%s: at %s, %s size %s font %s", where,
								icon.offset[1], icon.offset[2], icon.size[1], text.font_size))
					else
						local j = slot - 7

						t.ok(math.abs(icon.offset[1] - (x1 - 12.5 + (29 * (j - 1) + 12.5) * f)) < 1e-9 and icon.offset[2] == -32 and
							math.abs(icon.size[1] - 25 * f) < 1e-9 and math.abs(text.font_size - font * f) < 1e-12,
							string.format("%s: at %s, %s size %s font %s (%s x %s)", where, icon.offset[1], icon.offset[2],
								icon.size[1], text.font_size, font, f))
					end
				end
			end
		end

		-- (a) Seven, six bars and one queued: the double bars above the wide name, shrunk to 305 from
		-- slot 2; bars 3-6 in the two rows, the 9 debuffs by the bar shrunk to 228.
		local world = world_of(t, { settings = { stagger = true }, name_width = widths({ renegade_gunner = WIDE }) })
		local units = {}

		for k = 1, 7 do
			units[k] = jammed(world, k)
		end

		run(t, world, 12, "seven")
		expect_quiet(t, world, 6, "seven")
		t.eq(#world:mapping(), 6, "six bars")

		for i, bar in ipairs(world:mapping()) do
			if i <= 2 then
				holds(world, bar, 2, -77, 305 / 431, "seven, bar " .. i .. " above the name")
			else
				holds_two(world, bar, 228 / 257, "seven, bar " .. i .. " two rows")
			end
		end

		-- (a2) A grudge mark on the right top bar's boss (group 3), whose marks hang over bar 3: bar 3
		-- moves down below the mark in the frame the element counts it and keeps its two rows, nothing
		-- written; without it, back.
		local right = world:mapping()[2]

		t.eq(right.index, 3, "the right top bar")
		world:set_grudge_marks(right.target.unit, 1)
		expect_writes(t, world, {}, "a mark over bar 3")
		t.eq(right.target.num_grudge_marks, 1, "the element counted the mark")
		t.eq(world:mapping()[3].group.health.offset[2], 189, "bar 3 below the mark")
		holds_two(world, world:mapping()[3], 228 / 257, "bar 3 under a mark")
		holds_two(world, world:mapping()[4], 228 / 257, "bar 4 beside it")
		expect_quiet(t, world, 6, "a mark over bar 3")
		world:set_grudge_marks(right.target.unit, 0)
		expect_writes(t, world, {}, "the mark gone")
		t.eq(world:mapping()[3].group.health.offset[2], 180, "bar 3 back")
		holds_two(world, world:mapping()[3], 228 / 257, "bar 3 without the mark")
		expect_quiet(t, world, 3, "the mark gone")

		-- (b) Down to one: the single bar above the name at full size (15 fit 640), slots 1-15.
		for k = 2, 7 do
			world:finish(units[k])
			run(t, world, 3, "finished " .. k)
			expect_quiet(t, world, 3, "finished " .. k)
		end

		t.eq(world:mapping()[1].index, 1, "the single bar")
		holds(world, world:mapping()[1], 1, -77, 1, "the single bar")

		-- (e) The single bar moved into a lower row by another mod: one row by the bar, at full size,
		-- ending at slot 16; and back.
		local offset = world:indicator(world:mapping()[1].group).offset

		offset[2] = 40
		expect_writes(t, world, { 1 }, "the single bar lower")
		holds(world, world:mapping()[1], 2, -32, 1, "the single bar lower")
		expect_quiet(t, world, 6, "the single bar lower")
		offset[2] = 0
		expect_writes(t, world, { 1 }, "the single bar back")
		holds(world, world:mapping()[1], 1, -77, 1, "the single bar back")

		-- (c) No name known, one boss: the two rows at full size, the DoTs in slots 1-6 over the bar and
		-- the nine debuffs by it from slot 8; slot 7 empty, where the definition has it.
		world = world_of(t, { settings = { stagger = true } })
		jammed(world, 1)
		run(t, world, 12, "no name")
		expect_quiet(t, world, 6, "no name")

		local widget = world:indicator(world:mapping()[1].group)
		local definition = world.definition_of[widget]
		local x1 = definition.style.boss_status_icon_1.offset[1]

		for slot = 1, 16 do
			local icon, d = widget.style["boss_status_icon_" .. slot], definition.style["boss_status_icon_" .. slot]
			local x, y = d.offset[1], d.offset[2]

			if slot >= 8 then
				x, y = x1 + 29 * (slot - 8), -32
			end

			t.eq(occupied(widget, slot), slot ~= 7, "no name, slot " .. slot)
			t.ok(icon.offset[1] == x and icon.offset[2] == y and icon.size[1] == 25,
				string.format("no name, slot %d at %s, %s size %s", slot, icon.offset[1], icon.offset[2], icon.size[1]))
		end

		-- (d) Recolor's 3 x 4 groups with names: its top-line copies above the name like the double
		-- bars, its lower lines one row by the bar, all shrunk to their 305.
		world = world_of(t, { recolor = { lines = 3, columns = 4 }, settings = { stagger = true },
			name_width = widths({ renegade_gunner = WIDE }) })
		units = {}

		for k = 1, 12 do
			units[k] = jammed(world, k)
		end

		run(t, world, 12, "Recolor")
		expect_quiet(t, world, 6, "Recolor")

		local top, lower = 0, 0

		for i, bar in ipairs(world:mapping()) do
			widget = world:indicator(bar.group)
			t.eq(widget.content.healthbars_row_width, 305, "Recolor bar " .. i .. ": the copy's width")

			if widget.offset[2] == 0 then
				top = top + 1
				holds(world, bar, 2, -77, 305 / 431, "Recolor bar " .. i .. " above the name")
			else
				lower = lower + 1
				holds(world, bar, 2, -32, 305 / 431, "Recolor bar " .. i .. " by the bar")
			end
		end

		t.eq(top, 4, "bars on the top line")
		t.eq(lower, 8, "bars on the lower lines")

		-- (g) Every boss down to 3: each bar written once, every slot where a fresh write of the 3 puts
		-- it (check_bars), then quiet.
		for _, unit in ipairs(units) do
			for _, name in ipairs(ALL_EFFECTS) do
				if not KEPT[name] then
					world:fake(unit):remove(name, 10)
				end
			end

			world:fake(unit):remove("rending_debuff", 10)
			world:fake(unit):remove("minion_weapon_malfunction", 10)
			rawget(world.G, "BLACKBOARDS")[unit] = nil
		end

		local total, bars = writes_over(t, world, 30, "down to 3")

		table.sort(bars)
		t.eq(total, 12, "down to 3: writes")
		t.same(bars, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 }, "down to 3: each bar once")

		for i, bar in ipairs(world:mapping()) do
			t.eq(bar.target.healthbars_vanilla_boss_indicator_state.n, 3, "down to 3, bar " .. i)
		end

		expect_quiet(t, world, 6, "down to 3")
	end },

	{ "under an update interval (UIThrottle) with names, every frame holds what a fresh write gives", function(t)
		local world = world_of(t, { throttle = 3, name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local u = { steady_boss(world, 1), steady_boss(world, 2), steady_boss(world, 3) }

		world:frames(6)
		check_bars(t, world, nil, "three bosses: ")
		run(t, world, 30, "throttled")
		world:add_buff(u[2], DEBUFFS[2], 1)
		writes_over(t, world, 30, "a debuff")
		t.eq(#world.measures, 2, "the top bars' names measured")
	end },

	{ "the offline bench's boss scene runs, prints its boss numbers and records the same in two processes", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local folder = t.root .. "Healthbars"
		local output, ok = bench_script(t, "scripts/bench/healthbars/bench.lua", source, folder, "heavy", "debuffs",
			"60", "count", "boss=2")

		t.ok(ok, "bench.lua boss=2:\n" .. output)
		t.ok(output:find("\tboss=2\t", 1, true), "boss=2 not in the output:\n" .. output)

		for _, field in ipairs({ "boss_us", "boss_update_us", "boss_draw_us", "boss_writes" }) do
			local value = tonumber(output:match("\t" .. field .. "=([%d%.]+)"))

			t.ok(value, field .. " not in the output:\n" .. output)
			t.ok(value > 0, field .. " is 0:\n" .. output)
		end

		-- The fight's bosses carry at most 6 effect types, which every row holds at full size.
		t.eq(tonumber(output:match("\tboss_shrinks=([%d%.]+)")), 0, "boss_shrinks:\n" .. output)

		-- 600 warm-up frames and 120 more (the first boss ends and a new one starts every 6 s),
		-- recorded twice with boss=2 and once without bosses. record.lua writes the boss element's draws of a frame sorted, so the
		-- string hash seed of each process does not change them.
		local recordings = {}

		for k, boss in ipairs({ "boss=2", "boss=2", "boss=0" }) do
			local path = temp_path(k .. ".txt")

			output, ok = bench_script(t, "scripts/bench/healthbars/record.lua", path, source, folder, "heavy", "debuffs",
				"120", boss)
			recordings[k] = take(path)
			t.ok(ok, "record.lua " .. boss .. ":\n" .. output)
			t.ok(recordings[k] and #recordings[k] > 0, "record.lua " .. boss .. " wrote nothing")
		end

		local _, with_bosses = recordings[1]:gsub("\n", "\n")
		local _, without = recordings[3]:gsub("\n", "\n")

		t.ok(recordings[1] == recordings[2], "two recordings with boss=2 differ")
		-- The boss bars' fill (hud_element_boss_health_definitions.lua:132, 153, 307), drawn only with
		-- bosses.
		t.ok(recordings[1]:find("boss_health_fill", 1, true), "no boss bar drawn with boss=2")
		t.ok(not recordings[3]:find("boss_health_fill", 1, true), "a boss bar drawn with boss=0")
		t.ok(with_bosses > without + 720, "the boss element's draws: " .. with_bosses .. " lines against " .. without)
	end },
}
