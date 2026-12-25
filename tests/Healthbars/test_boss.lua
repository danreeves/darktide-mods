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
-- another, full size while a row fits, else shrunk just enough; the bar's left end, which the widget
-- keeps from its first write (increment 13), at the definition's slot 1 x, and slot 1 there while it
-- is empty.
--
-- Two rows on bars 3-6 (8g): an on-demand bar's fresh write uses the row key dynamic_row gives from
-- vanilla's data (the two rows on the centre anchor, one row off it), and check_rows also checks that
-- its boxes end 2 or more above its toughness bar's background.
--
-- Bars 3 and 4 below grudge marks (8h): check_bars also checks every on-demand group's place: its
-- health and toughness bars where vanilla's layout puts them, moved down by expected_push below the
-- name and grudge marks of the top bars over them, and Healthbars' indicator widget with them.
--
-- The top bars in the classic layout: the two rows above the bar, the boss name and grudge marks
-- under it; and the move of the boss HUD (8i). A top bar's fresh write uses the row key of the world's
-- oracle (BossWorld:top_mode, from the world's structure and what a test planted, as of the element's
-- last update): false or "lift" for a bar in the classic layout, else 8e's key (the fallback). After
-- each frame, check_top checks the drawn top bars' names, marks and rows against vanilla's geometry
-- and FT-21/FT-22's measured ink, and check_push the boss HUD's nodes and recomputes against the push
-- oracle: a small state machine that replays the move's decisions (increment 8i's design) at each of
-- the element's updates, from the occupant stand-ins, the settings' kinds and the oracle's own rows,
-- never from Healthbars' fields. expected_push follows the stand-ins' geometry: a bar of 3-6 under
-- every top bar whose ink spans it.
--
-- The warning before effects end (#160): after a frame, the icons of the effects a boss's state warns of are
-- as bright as their pulse at the time of the element's last update, and at full brightness while the boss is
-- dying (pulse_fresh); everything else of the widget is what a fresh write gives.
--
-- The 8e and 8h tests that pin the fallback run with the world's mark_mover = false (the name pass
-- without Healthbars' change function, as with a definition another mod replaced); several run in
-- both layouts, the classic layout and the fallback.
--
-- The last test runs the offline bench's boss scene (scripts/bench/healthbars, boss=N) as a script:
-- it runs, prints its boss numbers, and its recordings are the same in every process.

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local BossWorld

-- Names the widths() of a test had no width for (see widths).
local unknown_names = {}

-- The oracles of 8i that follow a world from its making (below: the push oracle's state machine and
-- the snapshots it needs).
local install_oracles

-- A function's upvalue by name, nil without one.
local function upvalue(fn, name)
	for i = 1, 255 do
		local key, value = debug.getupvalue(fn, i)

		if key == nil then
			return nil
		elseif key == name then
			return value
		end
	end

	return nil
end

local function world_of(t, options)
	BossWorld = BossWorld or support(t, "boss_world")

	for i = #unknown_names, 1, -1 do
		unknown_names[i] = nil
	end

	local world = BossWorld.new(t, options)

	install_oracles(world)

	return world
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
-- (true) on another node than the centre anchor, else the two rows (false), under a top bar's name and
-- grudge marks too, as bars 3 and 4 then move down below them (expected_push).
local function dynamic_row(world, element, group)
	return group.health.scenegraph_id ~= "extra_anchor_center"
end

-- ---------------------------------------------------------------------------------------------------
-- The oracles of increment 8i: the name and the grudge marks under the top bars, and the move of the
-- boss HUD. Units are UI units of the 1920x1080 layout at HUD scale 100 %, y down; "rel" is relative
-- to the top bars' centre (the health_bar node's, 101 at rest).
-- ---------------------------------------------------------------------------------------------------

-- Measured on FT-21's and FT-22's screenshots (the game draws text the tests cannot): the boss name's
-- ink (the skull glyph) ends 9.9 below its centre at font 22, scaled with its font size; a mark
-- label's ink starts 0.375 x its font size above its centre (6 at font 16), and the labels at
-- vanilla's places end 4, 4.5 and 5 below their centres at font 16 (at 116, 133 and 150, the centres
-- 112, 128.5 and 145).
local NAME_INK_BELOW, NAME_FONT = 9.9, 22
local MARK_INK_ABOVE = 0.375
local MARK_INK_BELOW = { 4, 4.5, 5 }
-- FT-24's pixel rows at 1920x1080 and HUD scale 100 % (2026-12-15/16, steps 1, 3 and 6) [measured]:
-- the name's last ink row under the bar (118 in English and in Japanese), and the first mark label's
-- first ink row with the marks moved `dy` (13 on the single bar, 16 on the double bars: a gap of 3
-- then), in English (`en`) and in Japanese (`ja`, whose labels start 1-2 rows higher). The
-- maintainer's minimum of empty rows between the two in both languages (2026-12-16).
local FT24_NAME_LAST_ROW = 118
local FT24_FIRST_ROW = { single = { dy = 13, en = 122, ja = 120 }, double = { dy = 16, en = 122, ja = 121 } }
local MIN_INK_GAP = 8
-- Increment 8i's design: the name's centre under the bar, the gap a mark's visible top keeps below
-- the name's ink, one for every language: the minimum plus the most the Japanese labels start higher
-- than the measured Latin ink (the move is the smallest integer that keeps it, so the gap is from 10
-- to under 11), and the gap an on-demand bar's upper row keeps below the ink over it.
local NAME_Y_UNDER, BARS_GAP = 8, 2
local MARK_GAP = MIN_INK_GAP + math.max(FT24_FIRST_ROW.single.en - FT24_FIRST_ROW.single.ja,
	FT24_FIRST_ROW.double.en - FT24_FIRST_ROW.double.ja)
-- Vanilla's Vertical layout of a double bar's marks: label k at this fraction of the spacing below
-- its frame's place (hud_element_boss_health.lua:542-572, 626-649).
local MARK_LAYOUT = { 0.1, 0.25, 0.4 }
-- Vanilla's y of the on-demand bars on the centre anchor (hud_element_boss_health.lua:463-480).
local EXTRA_BASE_Y = 180
-- The occupants' bottoms, absolute: the Expedition compass (its bounding box at 15, its background
-- 5 below, the aquila from 7 above that and 68 high: hud_element_player_compass_definitions.lua:11-40,
-- 101-118; hud_element_player_compass_settings.lua:4); the objective progress bar (its title centred
-- at 40, font 22, with its shadow: hud_element_objective_progress_bar_definitions.lua:8-45); the
-- spectator's banner (its node at 15, 40 high, its frame 19 taller, 5.5 to 64.5:
-- hud_element_spectator_text_definitions.lua:23-33, 140-152), in units without the HUD scale
-- (hud_elements_spectator.lua:22-29). The rows keep OCCUPANT_GAP below them; PUSH_CAP is the design's
-- guard.
local COMPASS_BOTTOM, PROGRESS_BOTTOM, BANNER_BOTTOM = 81, 53, 64.5
local OCCUPANT_GAP, PUSH_CAP = 4, 128
-- The move's timing (increment 8i's design): a larger push starts at once and eases over EASE_DOWN, a
-- smaller one waits FALL_DELAY of the push below its target and eases over EASE_UP (smoothstep); an
-- update snaps after SNAP_GAP of time its own dt does not cover.
local EASE_DOWN, EASE_UP, FALL_DELAY, SNAP_GAP = 0.2, 0.45, 1, 0.05
-- Literal Blight Marks 1.1.1's line box: the spacing of its bars less this gap, as the world's stand-in
-- has it (Literal Blight Marks.lua:7-26, 420-434).
local LBM_BAR_GAP = 10

-- The world's boss HUD geometry from vanilla's own data (the world's definitions and settings) and
-- the static indicator definition's grid, once per world.
local function geometry(world)
	local g = world.test_geometry

	if g then
		return g
	end

	local definitions, Settings = world.definitions, world.Settings
	local scenegraph = definitions.scenegraph_definition
	local background, health_bar = scenegraph.background, scenegraph.health_bar
	local toughness_bar, extra = scenegraph.toughness_bar, scenegraph.extra_anchor_center
	local single = definitions.single_target_widget_definitions
	local left = definitions.left_double_target_widget_definitions
	local right = definitions.right_double_target_widget_definitions
	local bar_background = single.health.style.background
	local slots = single.healthbars_indicators.style
	-- The toughness bar's node is top-aligned in the health bar's node, at its position
	-- (hud_element_boss_health_definitions.lua:20-24, 107-113): its centre, rel.
	local toughness_center = -health_bar.size[2] * 0.5 + toughness_bar.position[2] + toughness_bar.size[2] * 0.5
	local far_y, near_y, half = slots.boss_status_icon_1.offset[2], slots.boss_status_icon_9.offset[2],
		slots.boss_status_icon_1.size[2] * 0.5

	assert(background.vertical_alignment == "top" and health_bar.vertical_alignment == "center" and
		toughness_bar.vertical_alignment == "top" and extra.vertical_alignment == "top")

	g = {
		-- Absolute: the background top-aligned at its y, the health bar's node centred in it; the
		-- on-demand bars' node top-aligned at its y.
		center = background.position[2] + background.size[2] * 0.5 + health_bar.position[2],
		extra_center = extra.position[2] + extra.size[2] * 0.5,
		-- The top bars' background's top (82 absolute), rel; the single bar's Toughness background's
		-- top (68), rel.
		bar_top = bar_background.offset[2] - bar_background.size[2] * 0.5,
		toughness_center = toughness_center,
		toughness_top_single = toughness_center + single.toughness.style.background.offset[2] -
			single.toughness.style.background.size[2] * 0.5,
		name_y = single.health.style.text.offset[2],
		-- The double bars' centres at a zero widget offset (their names', definitions:57-58, 392-394).
		top_x = { [2] = left.health.style.text.offset[1], [3] = right.health.style.text.offset[1] },
		top_half = Settings.size_small[1] * 0.5,
		extra_half = Settings.size_extra[1] * 0.5,
		mark_spacing = left.health.style.grudge_mark_1.grudge_mark_spacing,
		mark_font = left.health.style.grudge_mark_1.font_size,
		-- The indicator rows of the static definition: the row farther from the bar, the row nearest
		-- it, half a box.
		far_y = far_y,
		near_y = near_y,
		half = half,
	}

	-- The rows' tops, rel: the two rows, one row, and the lift over a captain's Toughness bar (the row
	-- nearest the bar 2 above its background); the fallback's row above the name, one stride above it.
	g.top_two, g.top_one = far_y - half, near_y - half
	g.lift = (g.toughness_top_single - 2) - (near_y + half)
	g.top_fallback = g.name_y - (near_y - far_y) - half
	world.test_geometry = g

	return g
end

-- The y of an on-demand bar's upper row's top at rest (its widget's definition's slot 1), rel.
local function extra_row_top(world, widget)
	local g = geometry(world)
	local slot = world.definition_of[widget].style.boss_status_icon_1

	return g.extra_center + EXTRA_BASE_Y + slot.offset[2] - slot.size[2] * 0.5 - g.center
end

-- The lowest ink of a top double bar over the bars below it, rel, with vanilla's marks: `marks` of
-- vanilla's count; `under`: the name and the marks moved under the bar (8i), the move the smallest
-- integer that keeps the first label's ink MARK_GAP below the name's at font 22; nil for no ink below
-- the bar (the fallback without marks).
local function vanilla_lowest_ink(g, marks, under)
	local k = math.min(marks or 0, 3)
	local lowest, dy = nil, 0

	if under then
		lowest = NAME_Y_UNDER + NAME_INK_BELOW

		local base1 = MARK_LAYOUT[1] * g.mark_spacing

		dy = math.ceil(lowest + MARK_GAP - (base1 - MARK_INK_ABOVE * g.mark_font))
	end

	if k > 0 then
		local bottom = MARK_LAYOUT[k] * g.mark_spacing + dy + MARK_INK_BELOW[k]

		lowest = lowest and math.max(lowest, bottom) or bottom
	end

	return lowest
end

-- The push that puts a row whose top is at `row_top` BARS_GAP or more below `lowest` (both rel): the
-- smallest integer, 0 without ink.
local function push_below(lowest, row_top)
	return lowest and math.max(0, math.ceil(lowest + BARS_GAP - row_top)) or 0
end

-- What a top bar (`bar`, of the mapping) needs from a bar of 3-6 under it, whose upper row's top is at
-- `row_top`: below its name and marks when the oracle has it in the classic layout at the element's
-- last update (with `now`, as the structure is now: for a handler called directly), Literal Blight
-- Marks' lines as the last draw before that update left them (the stand-in's geometry), else
-- vanilla's marks; in the fallback below vanilla's marks at their places.
local function top_need(world, element, bar, row_top, now)
	local under

	if now then
		under = world:top_mode_now(element, bar.index)
	else
		under = world:top_mode(element, bar.index)
	end

	local lbm = under and world.lbm_ink_used[bar.group.health]

	if lbm then
		return push_below(lbm, row_top)
	end

	return push_below(vanilla_lowest_ink(geometry(world), bar.target.num_grudge_marks, under), row_top)
end

-- How far an on-demand group sits below vanilla's place, from the stand-ins' geometry: on the centre
-- anchor, while Healthbars' own indicator widget is on the group and the indicators are shown, with
-- three or more bars, the largest need of the top bars (groups 2 and 3) whose ink spans the bar: a top
-- bar's span is its bar (305 wide at its centre) or, with the Literal Blight Marks stand-in, its line
-- box (the stand-in's spacing less 10, centred there; the spacing is the distance between the two top
-- bars, whose ranks are adjacent in every row it lays out); the on-demand bar's 228 at its health
-- widget's x offset on the centred node. 0 otherwise. At vanilla's places bar 3 is under the right top
-- bar, bar 4 under the left one, bars 5 and 6 under neither. The top bars' centres are where they were
-- when Healthbars' hook ran in the element's last update (world.top_x_seen): with the stand-in's hook
-- after Healthbars', its placement of this update shows only in the next. `now`: see top_need (the
-- centres as they are).
local function expected_push(world, element, group, now)
	local health = group.health
	local widget = world:indicator(group)

	if health.scenegraph_id ~= "extra_anchor_center" or not widget or widget.content.healthbars_dynamic ~= true or
		not indicators_on(world) then
		return 0
	end

	-- With every DoT and debuff kind off the indicators show nothing, so no bar moves.
	local _, dots, debuffs = world:boss_kinds()

	if not dots and not debuffs then
		return 0
	end

	local mapping = world:mapping(element)

	if #mapping < 3 then
		return 0
	end

	local g = geometry(world)
	local seen = not now and world.top_x_seen[element]
	local centres = {}

	for i = 1, 2 do
		local bar = mapping[i]

		centres[i] = g.top_x[bar.index] + (seen and seen[bar.index] or bar.group.health.offset[1])
	end

	local lbm = world.lbm_hook and world.lbm_hook.active
	local half = lbm and (math.abs(centres[2] - centres[1]) - LBM_BAR_GAP) * 0.5 or g.top_half
	local x = health.offset[1]
	local row_top = extra_row_top(world, widget)
	local push = 0

	for i = 1, 2 do
		if math.abs(x - centres[i]) < half + g.extra_half then
			push = math.max(push, top_need(world, element, mapping[i], row_top, now))
		end
	end

	return push
end

-- The push oracle's view of what the top line reserves at an element's update: the top of its rows,
-- rel (nil: nothing reserved, so no move), from the world's top_state snapshot of that update: the
-- indicators shown with a kind enabled (two rows with a DoT and a debuff kind, else one), and per bar
-- on the top line its rows in the classic layout (lifted over a Toughness bar) or the fallback's row
-- above the name.
local function reserved_top(world, state)
	if not state or state.error or not state.active or not state.shown or state.rows == 0 then
		return nil
	end

	local g = geometry(world)
	local top

	for _, mode in pairs(state.modes) do
		if mode.top then
			local rel

			if mode.under then
				rel = (state.rows == 2 and g.top_two or g.top_one) + (mode.key == "lift" and g.lift or 0)
			else
				rel = g.top_fallback
			end

			if top == nil or rel < top then
				top = rel
			end
		end
	end

	return top
end

-- The lowest bottom of the occupants over an element (absolute, its units; 0 for none), from the
-- stand-ins in its HUD as they are now: the compass while it shows and is visible, the banner always
-- (converted from units without the HUD scale), the progress bar while it is active. A compass that
-- has not updated yet (a new HUD's, no _show_compass) shows as its first update will decide: from the
-- navigation handler, shown while active or when there is none (hud_element_player_compass.lua:
-- 303-314, 347).
local function occupant_bottom(world, element, render_settings)
	local hud = element == world.spectator and world.spectator_hud or world.hud
	local elements = hud and hud._elements or {}
	local visible = hud and hud._currently_visible_elements or {}
	local bottom = 0
	local compass = elements[BossWorld.COMPASS]
	local shows = compass and compass._show_compass

	if compass and shows == nil then
		shows = world.navigation == nil or world.navigation:is_active() == true
	end

	if shows == true and visible[BossWorld.COMPASS] == true then
		bottom = COMPASS_BOTTOM
	end

	if elements[BossWorld.BANNER] and render_settings and render_settings.scale then
		bottom = math.max(bottom, BANNER_BOTTOM * world.G.RESOLUTION_LOOKUP.scale / render_settings.scale)
	end

	local progress = elements[BossWorld.PROGRESS]

	if progress and progress._is_active == true then
		bottom = math.max(bottom, PROGRESS_BOTTOM)
	end

	return bottom
end

-- The push oracle's record of an element (made at its first step): the push applied, its target, the
-- ease (from, its time, its duration), the time below the target, the last update's time and rows'
-- top, and what check_push reads: the last want, bottom and rows' top, the updates counted, the ease's
-- start and the last ease completed.
local function push_record(world, element)
	local records = world.push_oracle
	local record = records[element]

	if not record then
		record = { applied = 0, target = 0, from = 0, ease = 0, duration = EASE_DOWN, fall = 0, last_t = nil,
			last_rel = nil, want = 0, bottom = 0, updates = 0, pending = false }
		records[element] = record
	end

	return record
end

-- The oracle's push change: a recompute of the element's scenegraph whenever the push changes.
local function oracle_set(world, record, push)
	if push ~= record.applied then
		record.applied = push
		world.predicted_scenegraph_updates = world.predicted_scenegraph_updates + 1
	end
end

-- One step of the push oracle at an element's update, after Healthbars' hook (8i's design, the
-- decisions replayed): only while Healthbars' hook runs (the mod enabled, the element active).
local function push_step(world, element, dt, t, render_settings)
	if world.mod._enabled == false or element._is_active == false then
		return
	end

	local record = push_record(world, element)
	local top_rel = reserved_top(world, world:top_state(element))
	local bottom = occupant_bottom(world, element, render_settings)
	local want = 0

	if top_rel ~= nil and bottom > 0 then
		want = math.min(math.max(math.ceil(bottom + OCCUPANT_GAP - (geometry(world).center + top_rel)), 0), PUSH_CAP)
	end

	record.updates = record.updates + 1
	record.want, record.bottom, record.top_rel = want, bottom, top_rel

	local last_t, last_rel = record.last_t, record.last_rel

	record.last_t, record.last_rel = t, top_rel

	if want == record.target and record.applied == record.target then
		record.fall = 0

		return
	end

	-- An update of UIThrottle's bypass (the world's record of it): the time since the last update is
	-- its own, as the frames' dt it dropped belong to UIThrottle's gap.
	local info = world.update_info[element]

	if info and info.reset and t ~= nil and last_t ~= nil then
		dt = t - last_t
	end

	-- Snaps: off; the first update or no time; missed updates; rows newly reserved or higher, where
	-- the push grows past the applied one (a fall waiting or an ease up goes on).
	if top_rel == nil or t == nil or last_t == nil or t - last_t - dt > SNAP_GAP or last_rel == nil or
		top_rel < last_rel and want > record.applied then
		record.target, record.fall, record.easing = want, 0, nil

		return oracle_set(world, record, want)
	end

	local function start(to)
		record.target, record.fall, record.from, record.ease = to, 0, record.applied, 0
		record.duration = to > record.applied and EASE_DOWN or EASE_UP
		record.easing = { from = record.applied, to = to, start = record.updates, grow = to > record.applied, dts = {} }
	end

	if want > record.target then
		start(want)
	elseif want < record.target then
		local fall = record.fall + dt

		if fall < FALL_DELAY then
			record.fall = fall
		else
			start(want)
		end
	else
		record.fall = 0
	end

	if record.applied == record.target then
		record.easing = nil

		return
	end

	local ease = record.ease + dt

	record.ease = ease

	if record.easing then
		local dts = record.easing.dts

		dts[#dts + 1] = dt
	end

	local f = ease / record.duration

	if f >= 1 then
		record.completed, record.easing = record.easing, nil

		if record.completed then
			record.completed.updates = record.updates - record.completed.start + 1
		end

		return oracle_set(world, record, record.target)
	end

	local from, to = record.from, record.target

	return oracle_set(world, record, from + (to - from) * f * f * (3 - 2 * f))
end

-- A restore of the boss HUD's move (8i's design) on each element the teardown reaches: the HUD's,
-- the spectator HUD's and the tracked one (Healthbars.lua's hide_existing_boss_indicators). A push
-- applied goes back with a recompute, and vanilla's own flag makes the element's next
-- HudElementBase.update recompute once more; the next update decides afresh.
local function push_restore(world, tracked)
	local reached = {}
	local spectator_hud = world.spectator_hud

	for _, element in ipairs({ world.hud._elements.HudElementBossHealth,
		spectator_hud and spectator_hud._elements.HudElementBossHealth or false, tracked or false }) do
		if element and not reached[element] then
			reached[element] = true
			-- The names and marks are back at vanilla's places too, until the element's next update.
			world.top_restored[element] = true

			local record = world.push_oracle[element]

			if record then
				if record.applied ~= 0 then
					world.predicted_scenegraph_updates = world.predicted_scenegraph_updates + 1
					record.pending = true
				end

				record.applied, record.target, record.fall, record.easing = 0, 0, 0, nil
				record.last_t, record.last_rel = nil, nil
			end

			-- The restore takes Healthbars' record of Literal Blight Marks' lines with it (8i's design):
			-- the next update reads none, and the draw after it records them again, so bars 3-6 under the
			-- lines follow them one update late, as when the lines change.
			for _, group in pairs(element._widget_groups) do
				if group.health then
					world.lbm_ink_at_draw[group.health] = nil
				end
			end
		end
	end
end

-- Literal Blight Marks' lowest ink on a top bar after a draw, rel (for expected_push): the moved name's
-- and each non-empty line's icon box, at the observer's base plus the move that keeps the first icon's
-- top MARK_GAP below the name's ink; nil without its lines' sizes (before its first measure) or for a
-- group not in the classic layout at the element's last update or restored since.
local function lbm_lowest_ink(world, element, index, health)
	local style, content = health.style, health.content
	local first, icon1 = style.grudge_mark_1, style.lbm_icon_1

	if not icon1 or not first or first.size == nil or world.top_restored[element] or
		not world:top_mode(element, index) then
		return nil
	end

	local name = style.text
	local name_bottom = NAME_Y_UNDER + NAME_INK_BELOW / NAME_FONT * name.font_size
	local base1 = world:mark_base(element, index, "lbm_icon_1")

	if type(base1) ~= "number" then
		return nil
	end

	local dy = math.max(0, math.ceil(name_bottom + MARK_GAP - (base1 - icon1.size[2] * 0.5)))
	local lowest = name_bottom

	for i = 1, 3 do
		local icon = style["lbm_icon_" .. i]
		local base = world:mark_base(element, index, "lbm_icon_" .. i)

		if icon and type(base) == "number" and (content["grudge_mark_" .. i] or "") ~= "" then
			lowest = math.max(lowest, base + dy + icon.size[2] * 0.5)
		end
	end

	return lowest
end

install_oracles = function(world)
	world.push_oracle = setmetatable({}, { __mode = "k" })
	world.top_restored = setmetatable({}, { __mode = "k" })
	world.predicted_scenegraph_updates = 0
	world.scenegraph_updates_base = world.scenegraph_updates
	world.lbm_ink_at_draw = setmetatable({}, { __mode = "k" })
	world.lbm_ink_used = setmetatable({}, { __mode = "k" })
	world.top_x_before = setmetatable({}, { __mode = "k" })
	world.top_x_seen = setmetatable({}, { __mode = "k" })

	-- The top double bars' x offsets (groups 2 and 3) of an element into `into`.
	local function top_offsets(element, into)
		for index = 2, 3 do
			local group = element._widget_groups[index]

			into[index] = group and group.health and group.health.offset[1] or nil
		end

		return into
	end

	-- Whether Healthbars' hook on the update runs before the Literal Blight Marks stand-in's (the hook
	-- list's order; a reload appends Healthbars' after it).
	local function healthbars_first(self)
		local hooks, lbm = self.hooks.update, self.lbm_hook

		if not lbm or not lbm.active then
			return false
		end

		for i = 1, #hooks do
			if hooks[i] == lbm then
				return false
			elseif hooks[i].mod == self.mod then
				return true
			end
		end

		return false
	end

	-- Each update: the world's own record, then the oracle's step; Literal Blight Marks' ink as the
	-- last draw left it is what Healthbars' hook read in this update.
	world.after_update = function(self, element, dt, t, ui_renderer, render_settings, ...)
		BossWorld.after_update(self, element, dt, t, ui_renderer, render_settings, ...)

		if self.mod._enabled ~= false and element._is_active ~= false then
			self.top_restored[element] = nil

			for _, group in pairs(element._widget_groups) do
				local health = group.health

				if health then
					self.lbm_ink_used[health] = self.lbm_ink_at_draw[health]
				end
			end

			-- The top bars' centres as Healthbars' hook saw them: as they were before the update's hooks
			-- when its hook runs before the stand-in's (vanilla's update does not move them), else as
			-- they are now.
			local before = self.top_x_before[element]

			if healthbars_first(self) and before then
				self.top_x_seen[element] = { [2] = before[2], [3] = before[3] }
			else
				self.top_x_seen[element] = top_offsets(element, {})
			end
		end

		push_step(self, element, dt, t, render_settings)
	end

	world.observe_marks = function(self, element, after)
		BossWorld.observe_marks(self, element, after)

		if after and self.options.lbm then
			for index, group in pairs(element._widget_groups) do
				local health = group.health

				if health and health.scenegraph_id == "health_bar" then
					self.lbm_ink_at_draw[health] = lbm_lowest_ink(self, element, index, health)
				end
			end
		end
	end

	-- The restores: the indicators' setting off, only active in the Psykhanium outside it, disable and
	-- reload reach the HUDs' elements and the tracked one (Healthbars.lua's on_setting_changed,
	-- on_disabled and on_unload).
	world.set = function(self, setting_id, value)
		local tracked = self.mod._boss_health_element

		BossWorld.set(self, setting_id, value)

		if self.mod._enabled ~= false and (setting_id == "show_vanilla_boss_bar_indicators" and value ~= true or
			setting_id == "only_active_in_psykhanium" and self.mod._inactive_outside_psykhanium) then
			push_restore(self, tracked)
		end
	end

	world.disable = function(self)
		local tracked = self.mod._boss_health_element

		BossWorld.disable(self)
		push_restore(self, tracked)
	end

	world.reload = function(self)
		local tracked = self.mod._boss_health_element

		push_restore(self, tracked)
		BossWorld.reload(self)
	end

	-- Vanilla's recompute after a restore runs in the element's next HudElementBase.update (in its
	-- update, or on a throttled frame), hud_element_base.lua:214-220.
	world:base_update_hook(function(element)
		-- Also the top bars' centres before the update's hooks (HudElementBase.update ends vanilla's
		-- update, hud_element_boss_health.lua:385).
		world.top_x_before[element] = top_offsets(element, world.top_x_before[element] or {})

		local record = world.push_oracle[element]

		if record and record.pending then
			record.pending = false
			world.predicted_scenegraph_updates = world.predicted_scenegraph_updates + 1
		end
	end)
end

-- A boss indicator widget's occupied slots against its bar: the bar's left end the widget keeps from
-- its first write (content.healthbars_left_x, Layout.apply_boss) the definition's slot 1 x; each
-- icon's box within the bar, from its left end L (that x - 12.5) to L + W (the widget's
-- healthbars_row_width, the bar's width; 228 without one, the writer's default); no two boxes of a row
-- (the occupied slots on one y) overlapping; a row of c boxes 25 exactly while c icons fit W at full
-- size (29 c - 4 <= W), else 25 W / (29 c - 4); and slot 1, while empty, where the definition has it
-- (a row may start at slot 1). On an on-demand bar on the centre anchor (group: its widget group),
-- every box ends 2 or more above the background of the group's toughness bar, which vanilla places
-- 14 above the health bar on the same node (hud_element_boss_health.lua:479-480), both centred on it,
-- whether the boss has toughness or not.
local function check_rows(t, world, widget, where, group)
	local style = widget.style
	local x1 = world.definition_of[widget].style.boss_status_icon_1.offset[1]
	local left_x = widget.content.healthbars_left_x

	t.eq(left_x, x1, where .. ": the bar's left end kept at the definition's slot 1 x")

	local left, width = left_x - 12.5, widget.content.healthbars_row_width or 228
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

	if not occupied(widget, 1) then
		t.eq(style.boss_status_icon_1.offset[1], x1, where .. ": slot 1, empty, where the definition has it")
	end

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

-- The brightness of an icon `age` seconds after its warning began: full, 45 % half a second later, and back.
local function pulse_at(age)
	return 0.725 + 0.275 * math.cos(2 * math.pi * age)
end

-- The slot of a boss indicator widget that shows effect `id`'s icon, or nil.
local function slot_of(world, widget, id)
	local material = world.mod.textures[id]

	for slot = 1, 16 do
		if widget.content["boss_status_icon_" .. slot] == material then
			return slot
		end
	end

	return nil
end

-- A fresh write with the icons that pulse in `widget` (its boss's `state`, `unit`): each effect the state warns
-- of, in the slot of its icon, at its brightness at the element's last update, or at full brightness when
-- the boss's health was gone by then. Checked within float error, and then taken from the widget, so that the
-- comparison that follows is exact for everything else.
local function pulse_fresh(t, world, element, widget, state, unit, fresh, where)
	local Status = world:status()
	local now, alive = world.updated_at[element], world.G.HEALTH_ALIVE[unit]

	for i = 1, Status.COUNT do
		local since = state.warn[i]

		if since then
			local id = Status.IDS[i]
			local slot = slot_of(world, fresh, id)

			t.ok(slot, where .. ": no icon for the warning of " .. id)

			local color = fresh.style["boss_status_icon_" .. slot].color
			local shown = widget.style["boss_status_icon_" .. slot].color
			local light = alive and pulse_at(now - since) or 1

			for c = 2, 4 do
				t.near(shown[c], color[c] * light, 1e-9, string.format("%s: %s's icon in slot %d, %.3f s after its warning",
					where, id, slot, now - since))
				color[c] = shown[c]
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
					-- A top bar with its name under it (8i): the oracle's key, false or "lift" over a
					-- Toughness bar; otherwise the fallback's: one row on a lower line, else the name's edge.
					local under, key = world:top_mode(element, bar.index)

					if under then
						row = key
					else
						row = offset ~= nil and offset[2] ~= 0

						if not row then
							row, width = world:name_left(group, widget, target)
						end
					end
				end

				t.ok(state, where .. ": no state")

				local fresh, placed = world:fresh_write(world.definition_of[widget], state, row)

				pulse_fresh(t, world, element, widget, state, target.unit, fresh, where)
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

-- The style ids of a top bar's marks the observer follows, per slot: vanilla's label and Literal
-- Blight Marks' icon beside it.
local MARK_TEXT_IDS = { "grudge_mark_1", "grudge_mark_2", "grudge_mark_3" }
local MARK_ICON_IDS = { "lbm_icon_1", "lbm_icon_2", "lbm_icon_3" }

-- After a frame (8i): each drawn top-line bar of the element against the oracle (BossWorld:top_mode,
-- as of the element's last update):
-- * the name at NAME_Y_UNDER in the classic layout, else vanilla's -48, or the foreign y a test
--   planted;
-- * the marks whose text is not empty: in the classic layout all moved by one dy from the observer's
--   bases, the first one's visible top (vanilla's label ink, or Literal Blight Marks' icon box)
--   MARK_GAP to under MARK_GAP + 1 below the name's ink (at least MARK_GAP where no move is needed);
--   otherwise at their bases; Literal Blight Marks' icons moved with them while shown, at their bases
--   while hidden;
-- * in the classic layout the indicator rows directly above the bar: the row nearest it ends 0.5
--   above the bar's background, or 2 above the single bar's Toughness background with the lift (and 2
--   or more above this bar's), the row farther from it one stride higher; one row while the settings
--   enable only one category; full size.
local function check_top(t, world, element, label)
	label = label or ""

	local state = world:top_state(element)

	if not state then
		return
	end

	t.ok(not state.error, label .. "the top oracle: " .. tostring(state.error))

	local g = geometry(world)
	-- A restore since the last update (the setting off, disable, reload; under UIThrottle a frame can
	-- draw before the next update) put every group back.
	local restored = world.top_restored[element]

	for index, oracle in pairs(state.modes) do
		local group = element._widget_groups[index]
		local health = group and group.health
		local mode = restored and { under = false, reason = "restored" } or oracle

		if health and health.scenegraph_id == "health_bar" and world:was_drawn(health) then
			local where = string.format("%sgroup %d (%s)", label, index, mode.under and "the classic layout" or
				tostring(mode.reason))
			local style, content = health.style, health.content
			local name = style.text
			local planted = world:planted_name_y(element, index)
			local name_y = mode.under and NAME_Y_UNDER or planted or g.name_y

			t.eq(name.offset[2], name_y, where .. ": the name's y")

			-- The marks.
			local first = style.grudge_mark_1
			local base1 = world:mark_base(element, index, "grudge_mark_1")
			local dy = mode.under and first and base1 and first.offset[2] - base1 or 0

			if mode.under and first and (content.grudge_mark_1 or "") ~= "" then
				local name_bottom = name.offset[2] + NAME_INK_BELOW / NAME_FONT * name.font_size
				local icon = style.lbm_icon_1
				local top

				if icon and content.lbm_icon_1_on then
					top = icon.offset[2] - icon.size[2] * 0.5
				else
					top = first.offset[2] - MARK_INK_ABOVE * first.font_size
				end

				local gap = top - name_bottom

				t.ok(gap >= MARK_GAP - 1e-9 and (gap < MARK_GAP + 1 or dy == 0),
					string.format("%s: the first mark's top %s is %s below the name's ink (moved %s)", where, top, gap, dy))
			end

			for i = 1, 3 do
				local text_id, icon_id = MARK_TEXT_IDS[i], MARK_ICON_IDS[i]
				local text, icon = style[text_id], style[icon_id]
				local text_base = world:mark_base(element, index, text_id)
				local icon_base = world:mark_base(element, index, icon_id)

				if (content[text_id] or "") ~= "" and text and text.offset and text_base then
					t.eq(text.offset[2], text_base + dy, string.format("%s: %s at its base %s + %s", where, text_id, text_base,
						dy))
				end

				-- Literal Blight Marks' icon moved while it shows, at its base while hidden.
				if icon and icon.offset and icon_base then
					local shown = content[icon_id .. "_on"] == true
					local y = shown and icon_base + dy or icon_base

					t.eq(icon.offset[2], y, string.format("%s: %s (%s) at %s, its base %s", where, icon_id,
						shown and "shown" or "hidden", y, icon_base))
				end
			end

			-- The rows.
			local widget = world:indicator(group)

			if mode.under and widget and widget.visible then
				local slots = world.definition_of[widget].style
				local half = slots.boss_status_icon_9.size[2] * 0.5
				local stride = slots.boss_status_icon_9.offset[2] - slots.boss_status_icon_1.offset[2]
				local near_bottom = mode.key == "lift" and g.toughness_top_single - 2 or g.bar_top - 0.5
				local near_y = near_bottom - half
				local far_y = near_y - stride

				-- A self-check of the geometry, not of Healthbars (both sides come from the definitions):
				-- the lift keeps the rows 2 or more above this bar's own Toughness bar. The slots' y below
				-- is what checks Healthbars' rows.
				if mode.key == "lift" then
					local tough = (world.definition_of[group.toughness] or group.toughness).style.background
					local toughness_top = g.toughness_center + tough.offset[2] - tough.size[2] * 0.5

					t.ok(toughness_top - near_bottom >= 2,
						where .. ": the geometry's self-check: the lifted rows 2 above the Toughness bar")
				end

				t.eq(far_y + half + 4, near_y - half, where .. ": the far row 4 above the near one")

				for slot = 1, 16 do
					if occupied(widget, slot) then
						local icon = widget.style["boss_status_icon_" .. slot]
						local y = icon.offset[2]

						t.ok(y == near_y or y == far_y and state.rows == 2,
							string.format("%s: slot %d at %s, the rows at %s and %s (%d reserved)", where, slot, y, far_y, near_y,
								state.rows))
						t.eq(icon.size[2], 25, where .. ": slot " .. slot .. " at full size")
					end
				end
			end
		end
	end
end

-- After a frame (8i): the element's nodes against the push oracle's P as of its last update, the
-- scenegraph recomputes against the oracle's count, and, settled with an occupant, the reserved rows'
-- top 4 to under 5 below it.
local function check_push(t, world, element, label)
	label = label or ""

	local record = world.push_oracle[element]
	local definition = world.definitions.scenegraph_definition
	local applied = record and record.applied or 0

	t.eq(world.scenegraph_updates - world.scenegraph_updates_base, world.predicted_scenegraph_updates,
		label .. "scenegraph recomputes")

	if world.options.scenegraph == false then
		return
	end

	for _, id in ipairs({ "health_bar", "extra_anchor_center" }) do
		local node = world:node(element, id)
		local push = node and node.position[2] - definition[id].position[2]
		local easing = record and record.easing

		if node then
			if easing and applied ~= easing.to then
				local low, high = math.min(easing.from, easing.to), math.max(easing.from, easing.to)

				t.ok(push > low and push < high and math.abs(push - applied) < 1e-9,
					string.format("%s%s: pushed %s while easing from %s to %s (the oracle: %s)", label, id, push, easing.from,
						easing.to, applied))
			else
				t.eq(push, applied, label .. id .. ": the push")
			end
		end
	end

	-- A self-check of the oracle, not of Healthbars: its own ease, at a steady 60 fps, takes 12 or 27
	-- updates (EASE_DOWN, EASE_UP). The node check above holds Healthbars to the oracle in every frame,
	-- so Healthbars' eases take as long; follow_push (tests 9, 10, 12) counts them on the node.
	if record and record.completed then
		local done = record.completed
		local steady = true

		for i = 2, #done.dts do
			steady = steady and done.dts[i] == done.dts[1]
		end

		if steady and #done.dts > 0 and math.abs(done.dts[1] - 1 / 60) < 1e-12 then
			local expected = done.grow and 12 or 27

			t.ok(math.abs(done.updates - expected) <= 1,
				string.format("%sthe oracle's self-check: an ease from %s to %s in %d updates at 60 fps", label, done.from,
					done.to, done.updates))
		end
	end

	if record and record.want > 0 and record.want < PUSH_CAP and applied == record.want and record.top_rel then
		local center = world:node_center(element, "health_bar")
		local top = center + record.top_rel

		t.ok(top >= record.bottom + OCCUPANT_GAP and top < record.bottom + OCCUPANT_GAP + 1,
			string.format("%sthe rows' top %s under the occupants' bottom %s", label, top, record.bottom))
	end
end

-- After a frame: check_bars, check_top and check_push.
local function check_frame(t, world, element, label, unsettled)
	check_bars(t, world, element, label, unsettled)
	check_top(t, world, element or world.element, label)
	check_push(t, world, element or world.element, label)
end

-- Frames with check_frame after each, for every element of the world.
local function run(t, world, count, label)
	for f = 1, count or 12 do
		world:frame()

		for _, element in ipairs(world:elements()) do
			check_frame(t, world, element, (label and label .. ", " or "") .. "frame " .. f .. ": ")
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
	check_frame(t, world, nil, label .. ": ")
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

		check_frame(t, world, nil, label .. ", frame " .. f .. ": ", true)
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

-- The texts a mark label shows (any; vanilla's are its templates' localized names), made once.
local MARK_TEXTS = { "mark one", "mark two", "mark three" }

-- The allocation test, in the classic layout (`classic`) or in the fallback (the world's mark_mover =
-- false, the names measured). Healthbars' handler only, called directly: DMF's dispatch of the hook (a table and
-- a closure per call, dmf/scripts/mods/dmf/modules/core/hooks.lua:97-100, 125-139) is not
-- Healthbars' code; the in-game harness measures it (boss_kb). The boss names have widths, and the
-- handler gets the renderer, so in the fallback the top bars' name rule runs: the Plague Ogryns' name
-- is too wide for the rows of a double bar, the twin's and the captain's are not. The Expedition
-- compass and the objective progress bar come and go, and a captain is among the bosses, so the boss
-- HUD's move eases (the scenegraph recomputes in the handler) and a top bar's rows lift. Two bosses'
-- Skullcrusher runs down to its end again and again, so its icon's warning (#160) begins, pulses and ends too.
local function allocation_test(t, classic)
	local options = { settings = { brittleness_indicator_display = "time", expiry_warning = true },
		name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW, renegade_captain = NARROW }),
		compass = true, progress = true }

	if not classic then
		options.mark_mover = false
	end

	local world = world_of(t, options)
	local element = world.element
	local Status, Layout = world:status()
	local handler = world:handler("update")
	local units, bleeds, rendings = {}, {}, {}
	-- The target tables that were on a top bar (bars 1 and 2, groups 1-3) while the indicators were
	-- shown: the ones whose name the mod measures in the fallback.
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
	-- Time (s); every other one burns; the second a captain with a Toughness bar. Bosses 1 and 4 have
	-- every other effect too, 12 indicators, more than a double bar's row above the name (10) holds at
	-- full size, so the fallback's window shrinks rows as the targets move.
	for k = 1, 7 do
		local unit = world:add_boss(k == 2 and BossWorld.BREEDS.captain or BossWorld.BREEDS.plague_ogryn,
			{ expire = false, toughness = k == 2 })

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
	-- in the window bars 3 and 4 move and move back as the targets and their marks do.
	local marked = element._active_targets_array[1].unit

	world:set_grudge_marks(marked, 1)
	frames(6)
	world:set_grudge_marks(marked, 2)
	frames(6)
	t.eq(element._widget_groups[5].health.offset[2], classic and 229 or 206, "bar 4 below the marks after the warm-up")
	-- The compass over the bars all along: the boss HUD moved down, by the oracle.
	check_push(t, world, element, "after the warm-up: ")
	t.ok(world:node(element, "health_bar").position[2] > world.definitions.scenegraph_definition.health_bar.position[2],
		"the boss HUD below the compass after the warm-up")

	local array = element._active_targets_array
	local targets, states = {}, {}
	local groups = element._widget_groups
	local move = world:mover()
	local spacing = geometry(world).mark_spacing

	t.eq(#array, 6)
	t.eq(type(move), "function", "the mover")

	for i = 1, #array do
		targets[i] = array[i]
	end

	local function by_encounter(a, b)
		return a.encounter_id < b.encounter_id
	end

	local bytes, creations, moved, differed, recomputes = 0, 0, 0, 0, 0
	-- The measured frames in which a boss warned of its Skullcrusher, and in which it did not.
	local pulsing, steady = 0, 0
	local skullcrusher

	for i = 1, Status.COUNT do
		if Status.IDS[i] == "skullcrusher" then
			skullcrusher = i
		end
	end

	-- The window: the bars move only through BossHealthFix-style removals and re-inserts of the
	-- six target tables (down to one bar and back, re-sorted), the effects' stacks and Time (s)
	-- change, the setting goes off and on, the full-debug flag flips; the compass shows and hides
	-- every 90 frames, the progress bar opens and closes every 200. No new target table and no new
	-- widget. Before each call, what vanilla's update writes: the top bars' targets' counts of marks
	-- (each its own cycle of 0 to 3), their labels' texts and, on a double bar, the labels' y
	-- (hud_element_boss_health.lua:584-649). After it, the mover on each top bar's name, as vanilla's
	-- draw calls it, inside the measured span: its writes are measured, not only its early return.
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

			for k = 1, 4, 3 do
				world:fake(units[k]):set_progress("increase_damage_received_while_staggered", 1 - (f + 37 * k) % 300 / 300,
					world.now)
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

			if f % 90 == 0 then
				world:set_compass(not world.compass._show_compass)
			end

			if f % 200 == 0 then
				world:set_progress(not world.progress._is_active)
			end

			local count = #array
			local tops = math.min(count, 2)

			for i = 1, tops do
				local target = array[i]
				local index = count > 1 and i + 1 or i
				local health = groups[index].health
				local marks = (math.floor(f / 25) + i) % 4

				target.num_grudge_marks = marks

				for k = 1, 3 do
					health.content["grudge_mark_" .. k] = k <= marks and MARK_TEXTS[k] or ""

					if index > 1 and k <= marks then
						health.style["grudge_mark_" .. k].offset[2] = MARK_LAYOUT[k] * spacing
					end
				end
			end

			local scenegraph_updates = world.scenegraph_updates
			local before = collectgarbage("count")

			handler(element, 1 / 60, world.now, world.ui_renderer, world.render_settings)

			for i = 1, tops do
				local health = groups[count > 1 and i + 1 or i].health

				move(health.content, health.style.text)
			end

			if not measure then
				note_top()
			end

			if measure then
				bytes = bytes + (collectgarbage("count") - before) * 1024
				recomputes = recomputes + world.scenegraph_updates - scenegraph_updates

				if groups[4].health.offset[2] ~= 180 or groups[5].health.offset[2] ~= 180 then
					moved = moved + 1
				end

				-- Bars 3 and 4 against the stand-ins' geometry, as the handler just decided.
				for i = 3, math.min(count, 4) do
					local group = world:mapping()[i].group
					local push = expected_push(world, element, group, true)

					t.eq(group.health.offset[2], 180 + push, "window frame " .. f .. ": bar " .. i .. "'s y")

					if push ~= 12 then
						differed = differed + 1
					end
				end

				for i = 1, #targets do
					local state = targets[i].healthbars_vanilla_boss_indicator_state or false

					if state ~= states[i] then
						creations = creations + 1
					elseif state.warn[skullcrusher] then
						pulsing = pulsing + 1
					elseif state.on[skullcrusher] then
						steady = steady + 1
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

	-- In the fallback each target table on a top bar so far was measured once, and no other; with the
	-- name under the bar (the classic layout) nothing is measured.
	local measured = 0

	if classic then
		t.eq(#world.measures, 0, "measurements with the names under the bars")
	else
		for target in pairs(on_top) do
			measured = measured + 1
			t.ok(target.healthbars_name_width == WIDE or target.healthbars_name_width == NARROW,
				"a top bar's target not measured")
		end

		for i = 1, #targets do
			t.eq(targets[i].healthbars_name_text ~= nil, on_top[targets[i]] == true, "target " .. i .. " measured")
		end

		t.eq(#world.measures, measured, "measurements in the warm-up")
	end

	local writes, polls = Layout.counters.boss_writes, Status.counters.polls
	local shrinks = Layout.counters.boss_shrinks
	local measures = #world.measures

	window(true)
	collectgarbage("restart")

	local widgets_after = 0

	for _ in pairs(element._widgets_by_name) do
		widgets_after = widgets_after + 1
	end

	t.eq(bytes, 0, "bytes allocated in the handler and the mover")
	t.eq(#world.measures, measures, "measurements in the window")
	t.eq(creations, 0, "states made in the window")
	t.ok(recomputes > 0, "the boss HUD's move recomputed in the window: " .. recomputes)
	t.eq(widgets_after, widgets, "widgets")
	t.eq(world.created.healthbars_indicators_dynamic_5, nil, "on-demand widgets beyond group 7")
	t.eq(#array, 6)
	t.ok(Layout.counters.boss_writes - writes > 50, "writes: " .. Layout.counters.boss_writes - writes)
	t.ok(Status.counters.polls - polls > 150, "polls: " .. Status.counters.polls - polls)
	t.ok(pulsing > 100 and steady > 100, string.format("frames with a warning %d, without %d", pulsing, steady))

	if classic then
		-- Bars 3 and 4 always at least 12 below vanilla's place under a top bar's moved name, more under
		-- its marks; the top bars keep their two rows at full size, and so do bars 3-6.
		t.ok(differed > 0, "bar 3 or 4 below grudge marks in the window")
		t.eq(Layout.counters.boss_shrinks - shrinks, 0, "shrunk rows")
	else
		t.ok(moved > 0, "bar 3 or 4 moved below grudge marks in the window")
		t.ok(Layout.counters.boss_shrinks - shrinks > 0, "shrunk rows: " .. Layout.counters.boss_shrinks - shrinks)
	end
end

-- Bars 3 and 4's y on the centre anchor under a top bar with 0 to 3 grudge marks (vanilla's count):
-- below the name and the marks moved under it (8i), or below vanilla's marks in the fallback (8h).
-- expected_push gives the same from the stand-ins' geometry (check_bars). With the gap of 8 px or more
-- under the name (MARK_GAP 10) the marks sit 7 lower than in FT-23's run (205, 222 and 239, with a gap
-- of 3), and so do the bars under them.
local function bars34_y(classic)
	if classic then
		return { [0] = 192, 212, 229, 246 }
	end

	return { [0] = 180, 189, 206, 223 }
end

-- Bars 3-6's rows and places with marks over them, in the classic layout (`classic`) or the fallback.
local function bars36_marks_test(t, classic)
	-- Six steady bosses with every DoT and debuff of the fixtures (6 + 6), boss 3 with a toughness bar.
	local world = world_of(t, classic and {} or { mark_mover = false })
	local Y = bars34_y(classic)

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
	expect_bars(TWO, { Y[0], Y[0], 180, 180 }, "six")

	-- The y for 0 to 3 marks against the oracle (vanilla's layout of the marks, FT-21's and FT-22's ink,
	-- the stand-ins' geometry: expected_push's), and Healthbars' own tables of them (top_group_need's
	-- UNDER_MARK_PUSH in the classic layout, BOSS_MARK_PUSH in the fallback).
	local row_top = extra_row_top(world, world:indicator(world:mapping()[3].group))
	local need = upvalue(world:handler("update"), "top_group_need")
	local table_of = upvalue(need, classic and "UNDER_MARK_PUSH" or "BOSS_MARK_PUSH")

	t.eq(row_top, 8.5, "bars 3 and 4's upper row 109.5 at rest")

	for m = 0, 3 do
		local push = push_below(vanilla_lowest_ink(geometry(world), m, classic), row_top)

		t.eq(180 + push, Y[m], m .. " marks: the oracle")
		t.eq(table_of[m] or 0, push, m .. " marks: Healthbars' table")
	end

	local left, right = world:mapping()[1].target.unit, world:mapping()[2].target.unit

	-- Another mod's widget in bar 3's group, which follows the bar when vanilla lays the bars out, as
	-- NumericUI's numbers do (its own hook on the anchor event): it moves with the group.
	local group = world:mapping()[3].group
	local numbers = world.element:_create_widget("numbers_dynamic_1",
		world.env.deep_clone(world.definitions.right_side_widget_template.toughness))

	numbers.scenegraph_id = group.health.scenegraph_id
	numbers.offset[1], numbers.offset[2] = group.health.offset[1], group.health.offset[2]
	group.numbers_test = numbers

	-- (b) Two marks on the left top bar's boss: bar 4 (group 5, under it) moves down to Y[2] in the
	-- frame the element counts them, with its two rows; nothing is written.
	world:set_grudge_marks(left, 2)
	expect_writes(t, world, {}, "marks on the left")
	expect_bars(TWO, { Y[0], Y[2], 180, 180 }, "marks on the left")
	expect_quiet(t, world, 3, "marks on the left")

	-- From one move to another: three marks, one, two again, each in one frame, nothing written.
	for _, step in ipairs({ { 3, Y[3] }, { 1, Y[1] }, { 2, Y[2] } }) do
		world:set_grudge_marks(left, step[1])
		expect_writes(t, world, {}, step[1] .. " marks on the left")
		expect_bars(TWO, { Y[0], step[2], 180, 180 }, step[1] .. " marks on the left")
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
	check_frame(t, world, nil, "bar 4 shows nothing: ")
	t.eq(world:indicator(world:mapping()[4].group).visible, false, "bar 4's widget parked")
	t.eq(world:mapping()[4].group.health.offset[2], Y[2], "bar 4 below the marks while it shows nothing")

	for _, name in ipairs(ALL_EFFECTS) do
		world:add_buff(quiet, name, 2)
	end

	world:frames(12)
	check_frame(t, world, nil, "bar 4 shows its effects again: ")
	expect_bars(TWO, { Y[0], Y[2], 180, 180 }, "bar 4 shows its effects again")

	-- (c) Three on the right top bar's boss: bar 3 (group 4) moves down to Y[3], the other mod's widget
	-- with it.
	world:set_grudge_marks(right, 3)
	expect_writes(t, world, {}, "marks on the right")
	expect_bars(TWO, { Y[3], Y[2], 180, 180 }, "marks on the right")

	-- The sizes against vanilla's own layout of the marks: the right top bar's labels sit 11, 27.5 and
	-- 44 below their frame's place (hud_element_boss_health.lua:626-648), so each further mark needs at
	-- least the same more (the first size comes from FT-22's screenshots).
	local mark_style = world:mapping()[2].group.health.style

	for k = 2, 3 do
		local step = mark_style["grudge_mark_" .. k].offset[2] - mark_style.grudge_mark_1.offset[2]

		t.ok(step > 0 and Y[k] - Y[1] >= step,
			string.format("mark %d is %s below the first; the move grows by %s", k, step, Y[k] - Y[1]))
	end
	t.eq(numbers.offset[2], Y[3], "marks on the right: the other mod's widget")
	expect_quiet(t, world, 3, "marks on the right")

	-- (d) Vanilla lays the bars out again (its anchor event; its draw does when it makes a group): they
	-- are below the marks again at once, before any frame.
	world:update_anchors("center")
	expect_bars(TWO, { Y[3], Y[2], 180, 180 }, "laid out again")
	t.eq(numbers.offset[2], Y[3], "laid out again: the other mod's widget")

	-- The other mod puts its widget at vanilla's place on its own (a layout of its own, or its hook on
	-- the anchor event running before Healthbars'): it goes below the marks again in the next frame.
	numbers.offset[2] = 180
	expect_writes(t, world, {}, "the other mod at vanilla's place")
	t.eq(numbers.offset[2], Y[3], "the other mod's widget below the marks again")

	-- (e) The marks gone from the top bars: bars 3 and 4 and the other mod's widget back where vanilla
	-- put them (in the classic layout, below the top bars' moved names); nothing is written.
	world:set_grudge_marks(left, 0)
	world:set_grudge_marks(right, 0)
	expect_writes(t, world, {}, "marks gone")
	expect_bars(TWO, { Y[0], Y[0], 180, 180 }, "marks gone")
	t.eq(numbers.offset[2], Y[0], "marks gone: the other mod's widget")
	expect_quiet(t, world, 3, "marks gone")
	-- Vanilla lays the bars out again: they stay where it puts them (nothing moved down from before).
	world:update_anchors("center")
	expect_bars(TWO, { Y[0], Y[0], 180, 180 }, "marks gone, laid out again")
	t.eq(numbers.offset[2], Y[0], "marks gone, laid out again: the other mod's widget")
	group.numbers_test = nil

	-- (f) A bar's own boss's marks, while no top bar shows any (bars 3-6 draw none, and nothing hangs
	-- over bars 5 and 6): nothing moves or is written; then gone again.
	for i = 3, 6 do
		world:set_grudge_marks(world:mapping()[i].target.unit, 3)
	end

	expect_quiet(t, world, 6, "marks on bars 3-6's own bosses")
	expect_bars(TWO, { Y[0], Y[0], 180, 180 }, "marks on bars 3-6's own bosses")

	for i = 3, 6 do
		world:set_grudge_marks(world:mapping()[i].target.unit, 0)
	end

	expect_quiet(t, world, 3, "bars 3-6's own marks gone")

	-- (g) The left top bar's boss ends while the right one has a mark: the bosses move up a bar, and the
	-- marked boss is now the left top bar's, over bar 4. Five bars.
	world:set_grudge_marks(right, 1)
	run(t, world, 3, "a mark on the right")
	expect_bars(TWO, { Y[1], Y[0], 180, 180 }, "a mark on the right")
	world:finish(left)
	run(t, world, 6, "the left ended")
	t.eq(world:mapping()[1].target.unit, right, "the marked boss on the left top bar")
	t.eq(#world:mapping(), 5, "five bars")
	expect_bars(TWO, { Y[0], Y[1], 180 }, "the left ended")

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
	expect_bars(TWO, { Y[0], Y[1], 180 }, "the centre anchor")
	expect_quiet(t, world, 3, "the centre anchor")

	-- (i) The indicators off: every bar back where vanilla puts it at once (the setting's handler);
	-- on again, bar 4 below the mark from the next update.
	world:set("show_vanilla_boss_bar_indicators", false)
	expect_bars({}, { 180, 180, 180 }, "indicators off")
	run(t, world, 3, "indicators off")
	world:set("show_vanilla_boss_bar_indicators", true)
	run(t, world, 3, "indicators on")
	expect_bars(TWO, { Y[0], Y[1], 180 }, "indicators on")

	-- (j) The mod disabled (its teardown) puts the bars back at once; enabled, the next update moves bar
	-- 4 again. A reload: the old load's teardown puts it back, the new load moves it once (not twice).
	world:disable()
	expect_bars({}, { 180, 180, 180 }, "disabled")
	world:enable()
	run(t, world, 3, "enabled")
	expect_bars(TWO, { Y[0], Y[1], 180 }, "enabled")
	world:reload()
	expect_bars({}, { 180, 180, 180 }, "reloaded, at once")
	run(t, world, 3, "reloaded")
	expect_bars(TWO, { Y[0], Y[1], 180 }, "reloaded")

	-- A reload whose teardown misses the element (neither the HUD nor the tracked element holds it):
	-- bar 4 stays moved, and the new load finds the old load's records (persistent tables), so it
	-- moves it no further.
	world.hud._elements.HudElementBossHealth = nil
	world.mod._boss_health_element = nil
	world:reload()
	world.hud._elements.HudElementBossHealth = world.element
	t.eq(world:mapping()[4].group.health.offset[2], Y[1], "a reload that missed the element: bar 4 kept")
	run(t, world, 3, "reloaded past the element")
	expect_bars(TWO, { Y[0], Y[1], 180 }, "reloaded past the element")

	-- (k) A marked top boss dying: vanilla stops counting its marks once its health is dead
	-- (hud_element_boss_health.lua:280-283) but keeps drawing its bar and the marks last written
	-- while its unit is alive (:399-403), so bar 3 stays below them; once the dying boss is gone and the
	-- bars move up, its count no longer matters.
	local marked = world:mapping()[2].target.unit

	world:set_grudge_marks(marked, 2)
	run(t, world, 3, "marks on the right again")
	expect_bars(TWO, { Y[2], Y[1], 180 }, "marks on the right again")
	world:kill(marked)
	run(t, world, 6, "the marked boss dying")
	t.eq(world:mapping()[3].group.health.offset[2], Y[2], "the marked boss dying: bar 3")
	world:despawn(marked)
	world:finish(marked)
	run(t, world, 6, "the marked boss gone")
	t.eq(#world:mapping(), 4, "four bars")
	expect_bars(TWO, { Y[0], Y[1] }, "the marked boss gone")
end

-- Bars 3 and 4 under UIThrottle while vanilla's draw lays the bars out, in the classic layout or the
-- fallback.
local function bars34_throttle_test(t, classic)
	-- Elements update every third frame and draw every frame. Four bosses, one mark on the left top
	-- bar's: bar 4 (group 5) below it.
	local world = world_of(t, classic and { throttle = 3 } or { throttle = 3, mark_mover = false })
	local Y = bars34_y(classic)
	local units = {}

	for k = 1, 4 do
		units[k] = steady_boss(world, k)
	end

	world:set_grudge_marks(units[1], 1)
	-- Frames 3, 6 and 9 update (check_bars wants a state on every shown bar).
	world:frames(9)
	check_frame(t, world, nil, "four: ")
	t.eq(world:mapping()[4].group.health.offset[2], Y[1], "bar 4 below the mark")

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
	t.eq(world:mapping()[4].group.health.offset[2], Y[1], "bar 4 below the mark in the frame the draw laid out")
	run(t, world, 6, "five")
end

-- NumericUI's numbers on a moved bar, in the classic layout or the fallback.
local function numbers_test(t, classic)
	-- NumericUI's update hook makes the numbers of an on-demand bar once, copying its bar's and
	-- toughness bar's offsets by value, and its hook on the anchor event copies them again
	-- (NumericUI/scripts/mods/NumericUI/BossHealth.lua:179-219, 223-260, 309-321). Its hooks run
	-- before or after Healthbars' by load order, and its numbers can be switched on while a bar is
	-- moved. Here a stand-in of both hooks.
	local Y = bars34_y(classic)

	local function scenario(label, first, later)
		local world = world_of(t, classic and {} or { mark_mover = false })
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

		-- A third boss under the right top bar's two marks: bar 3 moves down below them, its numbers with it.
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

		expect(Y[2], "two marks")
		world:update_anchors("center")
		expect(Y[2], "laid out again")
		run(t, world, 3, label .. ": laid out again")
		expect(Y[2], "laid out again, three frames on")
		world:set_grudge_marks(u[2], 3)
		run(t, world, 1, label .. ": three marks")
		expect(Y[3], "three marks")
		world:set_grudge_marks(u[2], 0)
		run(t, world, 1, label .. ": marks gone")
		expect(Y[0], "marks gone")
		world:update_anchors("center")
		run(t, world, 3, label .. ": marks gone, laid out again")
		expect(Y[0], "marks gone, laid out again")
	end

	scenario("after Healthbars", false, false)
	scenario("before Healthbars", true, false)
	scenario("switched on while moved, before Healthbars", true, true)
	scenario("switched on while moved, after Healthbars", false, true)
end

-- A new on-demand widget parked until written, in the classic layout or the fallback.
local function parked_dynamic_test(t, classic)
	local world = world_of(t, classic and { protect = true } or { protect = true, mark_mover = false })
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
	-- later frames make no other. In the fallback, without marks over it, they never read the health
	-- widget's offset (an on-demand bar's row rule reads only its own widget and the targets; vanilla's
	-- own draw reads that offset every frame, ui_widget.lua:718). With the names under the top bars
	-- (8i) bar 4 is pushed below the left top bar's name in every frame, which moves the health widget:
	-- each of the 11 frames after the widget's creation reads it.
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
	t.eq(#world.errors, 1 + 1 + (classic and 11 or 0), classic and
		"one planted-offset error from the widget's creation, one from each later frame's push" or
		"one planted-offset error, from the widget's creation only")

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
end

-- The registry's 16 indicators on every bar kind, in the classic layout (`classic`: the top bars' two
-- rows at full size) or the fallback (8e's row above the name).
local function sixteen_test(t, classic)
	-- Every effect there is, on the stand-in jammed gunner (support/boss_world.lua): the fixtures'
	-- DoTs and debuffs (boss k with k stacks of Bleed), Sanctification, Brittleness, Weapon Malfunction
	-- and Stagger (its blackboard).
	local KEPT = { bleed = true, flamer_assault = true, increase_damage_taken = true }

	local function jammed(world, k)
		local unit = world:add_boss(BossWorld.BREEDS.jammed_gunner, { expire = false })

		for _, name in ipairs(ALL_EFFECTS) do
			world:add_buff(unit, name, name == "bleed" and k or 2)
		end

		world:add_buff(unit, "holy", 2)
		world:add_buff(unit, "rending_debuff", 2)
		world:add_buff(unit, "minion_weapon_malfunction", 1)
		local blackboards = rawget(world.G, "BLACKBOARDS") or {}

		world.G.BLACKBOARDS = blackboards
		blackboards[unit] = { stagger = { num_triggered_staggers = 1 } }
		world:start(unit)

		return unit
	end

	-- A bar's widget holds its 16 indicators in one row from slot `first` on y, at `f` of full size
	-- from the bar's left end (f == 1: the definition's stride, bit for bit), each font the engine's
	-- times f (fresh_write shares the writer, so check_bars cannot tell a font left unscaled); every
	-- other slot is empty.
	local function holds(world, bar, first, y, f, label)
		local widget = world:indicator(bar.group)
		local state = bar.target.healthbars_vanilla_boss_indicator_state
		local Status = world:status()
		local x1 = world.definition_of[widget].style.boss_status_icon_1.offset[1]

		t.eq(state.n, 16, label .. ": every indicator")

		for slot = 1, 16 do
			local k = slot - first + 1
			local where = label .. ", slot " .. slot

			t.eq(occupied(widget, slot), k >= 1 and k <= 16, where)

			if k >= 1 and k <= 16 then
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

	-- A bar's widget holds its 16 indicators in the two rows: the 7 DoTs over the bar in slots 1-7
	-- where the definition has them, and the 9 debuffs by the bar in slots 8-16 at `f` of full size
	-- from the bar's left end, each font the engine's times f.
	local function holds_two(world, bar, f, label)
		local widget = world:indicator(bar.group)
		local state = bar.target.healthbars_vanilla_boss_indicator_state
		local Status = world:status()
		local definition = world.definition_of[widget]
		local x1 = definition.style.boss_status_icon_1.offset[1]

		t.eq(state.n, 16, label .. ": every indicator")

		for slot = 1, 16 do
			local where = label .. ", slot " .. slot

			local icon, text = widget.style["boss_status_icon_" .. slot], widget.style["boss_status_stacks_" .. slot]
			local font = Status.present(state, state.list[slot]).font_size

			t.eq(occupied(widget, slot), true, where)

			if slot <= 7 then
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

	-- (a) Seven, six bars and one queued: the double bars in the two rows at full size (9 fit 305) with
	-- the names under them (8i), or in the fallback above the wide name, shrunk to 305 from slot 1;
	-- bars 3-6 in the two rows, the 7 DoTs at full size (199 fit 228), the 9 debuffs by the bar shrunk
	-- to 228.
	local function options(o)
		if not classic then
			o.mark_mover = false
		end

		return o
	end

	local Y = bars34_y(classic)
	local world = world_of(t, options({ settings = { stagger = true }, name_width = widths({ renegade_gunner = WIDE }) }))
	local units = {}

	for k = 1, 7 do
		units[k] = jammed(world, k)
	end

	run(t, world, 12, "seven")
	expect_quiet(t, world, 6, "seven")
	t.eq(#world:mapping(), 6, "six bars")

	for i, bar in ipairs(world:mapping()) do
		if i <= 2 and classic then
			holds_two(world, bar, 1, "seven, bar " .. i .. " two rows above the bar")
		elseif i <= 2 then
			holds(world, bar, 1, -77, 305 / 460, "seven, bar " .. i .. " above the name")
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
	t.eq(world:mapping()[3].group.health.offset[2], Y[1], "bar 3 below the mark")
	holds_two(world, world:mapping()[3], 228 / 257, "bar 3 under a mark")
	holds_two(world, world:mapping()[4], 228 / 257, "bar 4 beside it")
	expect_quiet(t, world, 6, "a mark over bar 3")
	world:set_grudge_marks(right.target.unit, 0)
	expect_writes(t, world, {}, "the mark gone")
	t.eq(world:mapping()[3].group.health.offset[2], Y[0], "bar 3 back")
	holds_two(world, world:mapping()[3], 228 / 257, "bar 3 without the mark")
	expect_quiet(t, world, 3, "the mark gone")

	-- (b) Down to one: the single bar in the two rows (8i), or above the name (the fallback), at full
	-- size (16 fit 640).
	for k = 2, 7 do
		world:finish(units[k])
		run(t, world, 3, "finished " .. k)
		expect_quiet(t, world, 3, "finished " .. k)
	end

	t.eq(world:mapping()[1].index, 1, "the single bar")
	if classic then
		holds_two(world, world:mapping()[1], 1, "the single bar")
	else
		holds(world, world:mapping()[1], 1, -77, 1, "the single bar")
	end

	-- (e) The single bar moved into a lower row by another mod: one row by the bar, at full size,
	-- ending at slot 16, so from slot 1; and back.
	local offset = world:indicator(world:mapping()[1].group).offset

	offset[2] = 40
	expect_writes(t, world, { 1 }, "the single bar lower")
	holds(world, world:mapping()[1], 1, -32, 1, "the single bar lower")
	expect_quiet(t, world, 6, "the single bar lower")
	offset[2] = 0
	expect_writes(t, world, { 1 }, "the single bar back")
	if classic then
		holds_two(world, world:mapping()[1], 1, "the single bar back")
	else
		holds(world, world:mapping()[1], 1, -77, 1, "the single bar back")
	end

	-- (c) No name known, one boss: the two rows at full size, the DoTs in slots 1-7 over the bar and
	-- the nine debuffs by it from slot 8.
	world = world_of(t, options({ settings = { stagger = true } }))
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

		t.eq(occupied(widget, slot), true, "no name, slot " .. slot)
		t.ok(icon.offset[1] == x and icon.offset[2] == y and icon.size[1] == 25,
			string.format("no name, slot %d at %s, %s size %s", slot, icon.offset[1], icon.offset[2], icon.size[1]))
	end

	-- (d) Recolor's 3 x 4 groups with names: its top-line copies above the name like the double
	-- bars, its lower lines one row by the bar, all shrunk to their 305.
	world = world_of(t, options({ recolor = { lines = 3, columns = 4 }, settings = { stagger = true },
		name_width = widths({ renegade_gunner = WIDE }) }))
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
			holds(world, bar, 1, -77, 305 / 460, "Recolor bar " .. i .. " above the name")
		else
			lower = lower + 1
			holds(world, bar, 1, -32, 305 / 460, "Recolor bar " .. i .. " by the bar")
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

		world:fake(unit):remove("holy", 10)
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
end

-- ---------------------------------------------------------------------------------------------------
-- Increment 8i's own tests (the twenty before the bench's at the end of the list): the name and the
-- grudge marks under the top bars, and the move of the boss HUD. Each says which of the increment's
-- planted defects (its mutant list, numbered) it is there to catch; every expected value comes from
-- the oracles above (vanilla's data, FT-21's and FT-22's measured ink, the stand-ins' geometry), and
-- the design's numbers are pinned against them.
-- ---------------------------------------------------------------------------------------------------

-- The move of an element's boss HUD now: its health_bar node's y and its extra_anchor_center node's,
-- each less the definition's.
local function node_pushes(world, element)
	local definition = world.definitions.scenegraph_definition

	return world:node(element, "health_bar").position[2] - definition.health_bar.position[2],
		world:node(element, "extra_anchor_center").position[2] - definition.extra_anchor_center.position[2]
end

-- The move of an element's boss HUD, both nodes moved alike.
local function push_now(t, world, element, label)
	local bar, extra = node_pushes(world, element or world.element)

	t.eq(extra, bar, (label or "") .. "the on-demand bars' node moved as the top bars' node")

	return bar
end

-- The design's move for reserved rows whose top is `top_rel` (rel) under occupants that end at
-- `bottom` (absolute): the smallest integer that puts the rows OCCUPANT_GAP below them, 0 to PUSH_CAP.
local function design_push(world, bottom, top_rel)
	local push = math.ceil(bottom + OCCUPANT_GAP - (geometry(world).center + top_rel))

	return math.min(math.max(push, 0), PUSH_CAP)
end

-- The move of a top bar's marks: the smallest integer that puts the first mark's visible top (its base
-- `base1` less `half`) MARK_GAP below the ink of the name under the bar at font `font` (default 22);
-- never upwards.
local function marks_dy(base1, half, font)
	local name_bottom = NAME_Y_UNDER + NAME_INK_BELOW / NAME_FONT * (font or NAME_FONT)

	return math.max(0, math.ceil(name_bottom + MARK_GAP - (base1 - half)))
end

-- A vanilla mark label's ink above its centre, at its style's font size.
local function label_half(style)
	return MARK_INK_ABOVE * style.font_size
end

-- Every DoT kind (`dots`) and every debuff kind (`debuffs`) on or off: the status registry's switches,
-- each changed as DMF changes a setting.
local function set_kinds(world, dots, debuffs)
	local registry = world:status().DEFAULT_REGISTRY

	for i = 1, #registry do
		local entry = registry[i]
		local on = debuffs

		if entry.category == "dot" then
			on = dots
		end

		if world.env.settings[entry.toggle] ~= on then
			world:set(entry.toggle, on)
		end
	end
end

-- A boss with every DoT and debuff of the fixtures (6 + 6, `index` stacks of Bleed) that never expire,
-- started. `breed` defaults to a Plague Ogryn; `toughness`: a Toughness bar (a captain's); `depleted`:
-- its boss extension says it starts depleted (add_boss's option).
local function full_boss(world, index, breed, toughness, depleted)
	local unit = world:add_boss(breed or BossWorld.BREEDS.plague_ogryn,
		{ expire = false, toughness = toughness, depleted = depleted })

	for _, name in ipairs(ALL_EFFECTS) do
		world:add_buff(unit, name, name == "bleed" and index or 2)
	end

	world:start(unit)

	return unit
end

-- The occupied slots of an indicator widget, counted per y: { [y] = count }.
local function slot_rows(widget)
	local rows = {}

	for slot = 1, 16 do
		if occupied(widget, slot) then
			local y = widget.style["boss_status_icon_" .. slot].offset[2]

			rows[y] = (rows[y] or 0) + 1
		end
	end

	return rows
end

-- The fields of the layout with the name under the bar left on an element's health widgets, by
-- Healthbars' names for them (8i's design): "group N: field", sorted.
local TOP_CONTENT_FIELDS = { "healthbars_name_moved", "healthbars_marks_under", "healthbars_marks_moved",
	"healthbars_marks_bottom" }

local function left_fields(element)
	local list = {}

	for index, group in pairs(element._widget_groups) do
		local health = group.health

		if health then
			for _, key in ipairs(TOP_CONTENT_FIELDS) do
				if health.content[key] ~= nil then
					list[#list + 1] = "group " .. index .. ": " .. key
				end
			end

			for i = 1, 3 do
				for _, id in ipairs({ MARK_TEXT_IDS[i], MARK_ICON_IDS[i] }) do
					local entry = health.style[id]

					if entry and (entry.healthbars_y ~= nil or entry.healthbars_dy ~= nil) then
						list[#list + 1] = "group " .. index .. ": " .. id .. "'s healthbars_y or healthbars_dy"
					end
				end
			end
		end
	end

	table.sort(list)

	return list
end

-- The element's updates so far (the world's count).
local function updates_of(world, element)
	local info = world.update_info[element]

	return info and info.count or 0
end

-- Frames with check_frame (every element) after a change that moves the element's push from `from` to
-- `to`: it may hold `from` for some updates, and then lies strictly between the two until it is `to`
-- (at most `limit` frames). Returns the updates it held and the updates of the ease, the first that
-- moved it to the one that reached `to` (a snap: 0 and 1).
local function follow_push(t, world, element, from, to, limit, label)
	local start = updates_of(world, element)
	local low, high = math.min(from, to), math.max(from, to)
	local moved_at

	for f = 1, limit do
		run(t, world, 1, label .. ", " .. f)

		local push = push_now(t, world, element, label .. ": ")
		local n = updates_of(world, element) - start

		if push ~= from and not moved_at then
			moved_at = n
		end

		if push == to then
			return moved_at - 1, n - moved_at + 1
		end

		t.ok(push == from and not moved_at or push > low and push < high,
			string.format("%s, frame %d: pushed %s on the way from %s to %s", label, f, push, from, to))
	end

	t.fail(string.format("%s: not at %s after %d frames", label, to, limit))
end

-- Frames with check_frame (every element), the effects or the settings changed before them, so the
-- Bleed a bar shows may lag the fake's until a poll.
local function run_unsettled(t, world, count, label)
	for f = 1, count do
		world:frame()

		for _, element in ipairs(world:elements()) do
			check_frame(t, world, element, label .. ", frame " .. f .. ": ", true)
		end
	end
end

-- Frames with check_frame (every element) in which the element's push stays `at`.
local function hold_push(t, world, element, at, count, label)
	for f = 1, count do
		run(t, world, 1, label)
		t.eq(push_now(t, world, element, label .. ": "), at, label .. ", frame " .. f .. ": the push")
	end
end

-- The name's y of an element's groups `first` to `last` (each a drawn top bar's).
local function expect_names(t, world, element, first, last, y, label)
	for index = first, last do
		t.eq(element._widget_groups[index].health.style.text.offset[2], y, label .. ": group " .. index .. "'s name")
	end
end

-- A double bar's vanilla marks (group `index`, `count` of them) moved by `dy` from vanilla's places.
local function expect_double_marks(t, world, element, index, count, dy, label)
	local style = element._widget_groups[index].health.style

	for k = 1, count do
		t.eq(style["grudge_mark_" .. k].offset[2], MARK_LAYOUT[k] * geometry(world).mark_spacing + dy,
			string.format("%s: group %d's mark %d", label, index, k))
	end
end

-- The single bar's vanilla marks (`count` of them) moved by `dy` from their definition's place.
local function expect_single_marks(t, world, element, count, dy, label)
	local style = element._widget_groups[1].health.style
	local defined = world.definitions.single_target_widget_definitions.health.style

	for k = 1, count do
		t.eq(style["grudge_mark_" .. k].offset[2], defined["grudge_mark_" .. k].offset[2] + dy,
			string.format("%s: the single bar's mark %d", label, k))
	end
end

-- The move of a double bar's vanilla marks, from vanilla's place of the first (font 22 for the name
-- unless `font`).
local function double_marks_dy(world, font)
	local g = geometry(world)

	return marks_dy(MARK_LAYOUT[1] * g.mark_spacing, MARK_INK_ABOVE * g.mark_font, font)
end

-- The move of the single bar's vanilla marks, from their definition's place.
local function single_marks_dy(world)
	local first = world.definitions.single_target_widget_definitions.health.style.grudge_mark_1

	return marks_dy(first.offset[2], label_half(first))
end

-- The empty pixel rows between the name's ink and the first mark label's, in English and in Japanese,
-- with the marks of the single bar or of a double bar (`bar`) moved `dy`: FT-24's measured rows moved
-- by the difference from that run's move, at 1920x1080 and HUD scale 100 % (one UI unit a pixel).
-- Pinned to `en` and `ja`, and MIN_INK_GAP or more in both.
local function expect_ft24_gaps(t, bar, dy, en, ja)
	local run = FT24_FIRST_ROW[bar]
	local gaps = {
		en = run.en + dy - run.dy - FT24_NAME_LAST_ROW - 1,
		ja = run.ja + dy - run.dy - FT24_NAME_LAST_ROW - 1,
	}

	t.same(gaps, { en = en, ja = ja }, bar .. ": the empty rows under the name in English and in Japanese")
	t.ok(gaps.en >= MIN_INK_GAP and gaps.ja >= MIN_INK_GAP,
		string.format("%s: %d and %d empty rows under the name, %d or more", bar, gaps.en, gaps.ja, MIN_INK_GAP))
end

-- An element of the world held weakly (`key`: the world's field that holds it), in a function of its own
-- so that no register of the caller keeps it.
local function hold_element(world, key)
	return setmetatable({ element = world[key] }, { __mode = "v" })
end

-- How many of Healthbars' records of boss elements are for another element than the world's own.
local function other_records(world)
	local count = 0

	for element in pairs(world.mod._boss_push_records) do
		if element ~= world.element then
			count = count + 1
		end
	end

	return count
end

-- 8i (7): one way of undoing everything, from the names and the marks under the bars and the boss HUD
-- moved below the compass, with `count` bosses (two marks each) at HUD scale 0.75: `action(world)`
-- undoes it at once (`immediate`) or in the next update, which then runs at HUD scale 0.5. After it:
-- the names at vanilla's -48, the marks at vanilla's places (the single bar's at its definition's),
-- both nodes at the definition, bars 3-6 where vanilla puts them (`bars36`: else their push in the
-- fallback below the top bars' marks), none of Healthbars' fields left, one recompute for the restore,
-- and vanilla's own recompute (the flag Healthbars sets) in the next update at the live scale.
-- `back(world)`: the layout and the move again, from the next update on (a snap, no double move).
local function undo_case(t, label, count, action, immediate, back, bars36)
	local world = world_of(t, { compass = true })
	local element = world.element
	local g = geometry(world)
	local units = {}
	local first, last = count > 1 and 2 or 1, count > 1 and 3 or 1

	world:set_hud_scale(0.75)

	for k = 1, count do
		units[k] = full_boss(world, k)
		world:set_grudge_marks(units[k], 2)
	end

	run(t, world, 12, label .. ", before")

	local pushed = design_push(world, COMPASS_BOTTOM, g.top_two)

	t.eq(push_now(t, world, element, label .. ": "), pushed, label .. ": the boss HUD below the compass")
	expect_names(t, world, element, first, last, NAME_Y_UNDER, label .. ", before")

	local recomputes = world.scenegraph_updates

	action(world)

	if not immediate then
		world:set_hud_scale(0.5)
		world:frame()
	end

	t.same(left_fields(element), {}, label .. ": fields left")
	expect_names(t, world, element, first, last, g.name_y, label)

	if count == 1 then
		expect_single_marks(t, world, element, 3, 0, label)
	else
		for index = 2, 3 do
			for k = 1, 3 do
				local base = world:mark_base(element, index, "grudge_mark_" .. k)

				t.eq(element._widget_groups[index].health.style["grudge_mark_" .. k].offset[2], base,
					string.format("%s: group %d's mark %d at vanilla's place", label, index, k))
			end
		end
	end

	local bar, extra = node_pushes(world, element)

	t.eq(bar, 0, label .. ": the top bars' node at its definition")
	t.eq(extra, 0, label .. ": the on-demand bars' node at its definition")

	for i = 3, count do
		local group = world:mapping(element)[i].group
		local y = EXTRA_BASE_Y

		if not bars36 then
			y = y + expected_push(world, element, group, true)
		end

		t.eq(group.health.offset[2], y, label .. ": bar " .. i .. "'s y")
	end

	t.eq(world.scenegraph_updates, recomputes + 1, label .. ": one recompute for the restore")

	if immediate then
		t.eq(world.last_scenegraph, element._ui_scenegraph, label .. ": the restore's recompute")
		t.eq(world.last_scenegraph_scale, 0.75, label .. ": the restore's recompute at the scale of the push")
		t.eq(element._update_scenegraph, true, label .. ": vanilla's own recompute asked for")
		world:set_hud_scale(0.5)
		world:frame()
		t.eq(element._update_scenegraph, nil, label .. ": vanilla's recompute done")
	end

	t.eq(world.last_scenegraph, element._ui_scenegraph, label .. ": the last recompute")
	t.eq(world.last_scenegraph_scale, 0.5, label .. ": the last recompute at the live HUD scale")

	if back then
		back(world)
	end

	run_unsettled(t, world, 12, label .. ", again")
	t.eq(push_now(t, world, element, label .. ", again: "), pushed, label .. ", again: below the compass")
	expect_names(t, world, element, first, last, NAME_Y_UNDER, label .. ", again")

	if count == 1 then
		expect_single_marks(t, world, element, 2, single_marks_dy(world), label .. ", again")
	else
		for index = 2, 3 do
			expect_double_marks(t, world, element, index, 2, double_marks_dy(world), label .. ", again")
		end
	end
end

-- 8i (8): the drawn lines of the Literal Blight Marks stand-in on an element's top bars: per drawn
-- group on the top bars' node, the name's y and every line whose text is not empty (its text, place,
-- font and box, and its icon's).
local function lbm_drawn(world, element)
	local lines = {}

	for index, group in pairs(element._widget_groups) do
		local health = group.health

		if health and health.scenegraph_id == "health_bar" and world:was_drawn(health) then
			local style, content = health.style, health.content
			local entry = { name = style.text.offset[2] }

			for i = 1, 3 do
				local text = content[MARK_TEXT_IDS[i]]

				if (text or "") ~= "" then
					local line, icon = style[MARK_TEXT_IDS[i]], style[MARK_ICON_IDS[i]]

					entry[i] = { text = text, x = line.offset[1], y = line.offset[2], font = line.font_size,
						height = line.size and line.size[2], icon = content[MARK_ICON_IDS[i] .. "_on"] == true,
						icon_x = icon.offset[1], icon_y = icon.offset[2], icon_size = icon.size[2] }
				end
			end

			lines[index] = entry
		end
	end

	return lines
end

-- The move of a top bar's Literal Blight Marks lines against the oracle: each non-empty line and its
-- icon at the observer's base plus the move that puts the first icon's top MARK_GAP below the name's
-- ink. Returns the move.
local function expect_lbm_moved(t, world, element, index, label)
	local health = element._widget_groups[index].health
	local style = health.style
	local base1 = world:mark_base(element, index, "lbm_icon_1")
	local dy = marks_dy(base1, style.lbm_icon_1.size[2] * 0.5, style.text.font_size)

	for i = 1, 3 do
		if (health.content[MARK_TEXT_IDS[i]] or "") ~= "" then
			for _, id in ipairs({ MARK_TEXT_IDS[i], MARK_ICON_IDS[i] }) do
				t.eq(style[id].offset[2], world:mark_base(element, index, id) + dy,
					string.format("%s: group %d's %s at its base + %s", label, index, id, dy))
			end
		end
	end

	return dy
end

-- Where Healthbars' hook on the update runs against the Literal Blight Marks stand-in's: true when
-- before it.
local function healthbars_before_lbm(world)
	local hooks = world.hooks.update

	for i = 1, #hooks do
		if hooks[i] == world.lbm_hook then
			return false
		elseif hooks[i].mod == world.mod then
			return true
		end
	end

	return false
end

-- The pushes of bars 3-6 under Literal Blight Marks' lines at full size, by the lines over them (0 to
-- 3): the bar's upper row 2 below the moved name, or the last line's icon box (the stand-in's line of
-- font 16 x 4 / 3, its icon 1.2 times that, 4 between lines, the first from 11, moved 30; CMP-14's
-- 41, 70 and 100 in the game were with a gap of 3 under the name, 7 less).
local LBM_BAR_PUSH = { [0] = 12, 48, 77, 107 }

-- 8i (8): 3, 4 or 6 bosses under the stand-in in `order`: its places of the top bars, bars 3-6 below
-- the lines of the top bar over them (the right one's count may be anything), its error each frame.
local function lbm_bars_test(t, order, count)
	local world = world_of(t, { lbm = order, protect = true })
	local element = world.element
	local g = geometry(world)
	local u = {}

	for k = 1, count do
		u[k] = full_boss(world, k)
	end

	run(t, world, 12, order .. ", " .. count)

	-- Its places (Literal Blight Marks.lua:409-436): 3 bars x 0 and +640, 4-6 bars -240 and +240.
	local centres = count == 3 and { 0, 640 } or { -240, 240 }

	for i = 1, 2 do
		local index = i + 1

		t.eq(g.top_x[index] + element._widget_groups[index].health.offset[1], centres[i],
			string.format("%s, %d: top bar %d's centre", order, count, i))
	end

	-- The left top bar's lines from 0 to 3, the right one's two more or fewer. With 3 bosses bar 3
	-- (x +170) is under the left one's line box (-315 to 315) and not under the right one's (325 to
	-- 955); with 4-6, bars 3 and 5 under the right one's (5 to 475), bars 4 and 6 under the left one's.
	for m = 0, 3 do
		local other = (m + 2) % 4

		world:set_grudge_marks(u[1], m)
		world:set_grudge_marks(u[2], other)
		run(t, world, 4, string.format("%s, %d, lines %d and %d", order, count, m, other))

		for i = 3, count do
			local group = world:mapping()[i].group
			local lines = (count == 3 or i % 2 == 0) and m or other
			local where = string.format("%s, %d, lines %d and %d: bar %d", order, count, m, other, i)

			t.eq(group.health.offset[2], EXTRA_BASE_Y + LBM_BAR_PUSH[lines], where .. "'s y")
			t.eq(expected_push(world, element, group), LBM_BAR_PUSH[lines], where .. ": the oracle")
		end
	end

	-- A top bar's name 400 wide (a long name) on the right top bar, with 6 bosses, spans bar 5; its ink
	-- ends 2 or more above bar 5's upper row.
	if count == 6 then
		local name_x = g.top_x[3] + element._widget_groups[3].health.offset[1]
		local group = world:mapping()[5].group
		local widget = world:indicator(group)
		local row_top = extra_row_top(world, widget) + group.health.offset[2] - EXTRA_BASE_Y

		t.ok(math.abs(group.health.offset[1] - name_x) < 400 * 0.5 + g.extra_half, "the wide name spans bar 5")
		t.ok(row_top >= NAME_Y_UNDER + NAME_INK_BELOW + BARS_GAP,
			string.format("bar 5's upper row from %s, the name's ink to %s", row_top, NAME_Y_UNDER + NAME_INK_BELOW))
	end

	-- Its error at bar 3 in every update (its line 433), and no other.
	t.eq(#world.errors, updates_of(world, element), order .. ", " .. count .. ": its error in every update")

	for _, err in ipairs(world.errors) do
		t.ok(tostring(err):find("grudge_mark_1", 1, true), "another error: " .. tostring(err))
	end
end

-- 8i (16): the spectator HUD with a compass-like stand-in and the banner, each with the HUD as its
-- parent, its element updated so its record caches them; the HUD destroyed. With `strong`, the record's
-- metatable (Healthbars' RECORD_META) without its weak values: the cycle record -> stand-in -> HUD ->
-- boss element keeps the element. Returns whether the element is still held and the records of other
-- elements than the own one.
local function spectator_garbage(t, strong)
	local world = world_of(t, { spectator = true })

	world:add_occupant(world.spectator_hud, BossWorld.COMPASS, { _show_compass = true })

	if strong then
		local record = upvalue(upvalue(world:handler("update"), "boss_push_record"), "new_boss_push_record")
		local meta = upvalue(record, "RECORD_META")

		t.eq(meta and meta.__mode, "v", "the record's metatable")
		meta.__mode = nil
	end

	full_boss(world, 1)
	run(t, world, 1, strong and "strong" or "weak")

	local function cached()
		local record = world.mod._boss_push_records[world.spectator]

		return record and record.compass and record.banner and true or false
	end

	t.ok(cached(), "the spectator element's record holds its HUD's stand-ins")

	local held = hold_element(world, "spectator")

	world:destroy_spectator()
	run(t, world, 3, "destroyed")
	collectgarbage("collect")
	collectgarbage("collect")

	return held.element ~= nil, other_records(world)
end

-- ---------------------------------------------------------------------------------------------------
-- Increment 13: the bar's left end, which the boss writer keeps from a widget's first write.
-- ---------------------------------------------------------------------------------------------------

-- Every kind of boss indicator widget keeps its definition's slot 1 x as the bar's left end from its
-- first write on (content.healthbars_left_x, Layout.apply_boss), also when that write is a row of 16,
-- which starts at slot 1 and moves it: the top bars' widgets (groups 1-3), bars 3-6's own
-- (made by the update hook) and, with `recolor`, Recolor-like copies of the double bars' definitions.
-- The rows of 16 come from a stand-in status engine with 7 DoTs and 9 debuffs, the registry's shape,
-- which the layout's writer takes for those writes only (its upvalue STATUS); no frame runs
-- meanwhile.
-- * Before the first frame, each widget the element made gets its first write from the stand-in: one
--   row of 16 by the bar.
-- * Then the bosses, and frames with check_bars (check_rows: the kept left end).
-- * Then each drawn bar's widget, bars 3-6's included, as a load before this rule leaves it (no left
--   end kept, slot 1 where the definition has it), gets a row of 16 by the bar, above the name and by
--   the bar again, and a fresh widget from its definition (UIWidget.init, as the element makes them)
--   its first write; then frames again.
local function left_end_test(t, recolor)
	local world = world_of(t, { recolor = recolor and { lines = 3, columns = 4 } or nil,
		settings = { stagger = true } })
	local element = world.element
	local UIWidget = world.G.require("scripts/managers/ui/ui_widget")
	local _, Layout = world:status()
	local apply_boss = Layout.apply_boss
	local index, original

	for i = 1, 255 do
		local name, value = debug.getupvalue(apply_boss, i)

		if name == nil then
			break
		elseif name == "STATUS" then
			index, original = i, value
		end
	end

	t.ok(index, "the writer's status engine")

	-- The stand-in: ids 1-7 DoTs, 8-16 debuffs, each showing its id.
	local record = { color = { 255, 1, 2, 3 }, text_color = { 255, 255, 255, 0 }, font_size = 14, centered = false }
	local is_dot, list = {}, {}

	for id = 1, 16 do
		is_dot[id], list[id] = id <= 7, id
	end

	local stand_in = {
		IS_DOT = is_dot,
		present = function(_, id)
			record.icon, record.text = "icon_" .. id, tostring(id)

			return record
		end,
		mark_shown = function(st)
			st.dirty = false
		end,
	}

	-- A row of 16 written into `widget` with the row key `row`, through the stand-in.
	local function write16(widget, row)
		local state = { n = 16, list = list, dirty = true, boss_stamp = 0, applied_revision = -1, warn = {},
			warn_slot = {}, warned = false }

		debug.setupvalue(apply_boss, index, stand_in)

		local ok, placed = pcall(apply_boss, widget, state, row, -1)

		debug.setupvalue(apply_boss, index, original)

		if not ok then
			error(placed, 0)
		end

		return placed
	end

	-- The widget holds the 16 in slots 1-16 at y, from the bar's left end x1 (the widget keeps it),
	-- shrunk to the widget's width where 16 do not fit it (29 * 16 - 4 = 460).
	local function holds16(widget, x1, y, label)
		local width = widget.content.healthbars_row_width or 228
		local f = width >= 460 and 1 or width / 460

		t.eq(widget.content.healthbars_left_x, x1, label .. ": the bar's left end")

		for slot = 1, 16 do
			local icon = widget.style["boss_status_icon_" .. slot]
			local x = f == 1 and x1 + 29 * (slot - 1) or x1 - 12.5 + (29 * (slot - 1) + 12.5) * f

			t.eq(widget.content["boss_status_icon_" .. slot], "icon_" .. slot, label .. ", slot " .. slot)
			t.ok(math.abs(icon.offset[1] - x) < 1e-9 and icon.offset[2] == y and math.abs(icon.size[1] - 25 * f) < 1e-12,
				string.format("%s, slot %d: at %s, %s size %s; expected %s, %s, %s", label, slot, icon.offset[1],
					icon.offset[2], icon.size[1], x, y, 25 * f))
		end
	end

	-- Before the first frame: each widget the element made, its first write a row of 16 by the bar.
	local made = 0

	for group_index, group in pairs(element._widget_groups) do
		local widget = world:indicator(group)

		if widget then
			local label = "group " .. group_index .. " before the first frame"

			t.eq(widget.content.healthbars_left_x, nil, label .. ": no left end before the first write")
			t.eq(write16(widget, true), 16, label)
			holds16(widget, world.definition_of[widget].style.boss_status_icon_1.offset[1], -32, label)
			made = made + 1
		end
	end

	-- The single bar's and the double bars' widgets, and Recolor's copies (bars 3-12).
	t.eq(made, recolor and 13 or 3, "the widgets the element made")

	local count = recolor and 12 or 7

	for k = 1, count do
		full_boss(world, k)
	end

	run(t, world, 12, "the bosses")
	expect_quiet(t, world, 3, "the bosses")

	local top, dynamic, copies = 0, 0, 0

	for i, bar in ipairs(world:mapping()) do
		local widget = world:indicator(bar.group)
		local definition = world.definition_of[widget]
		local x1 = definition.style.boss_status_icon_1.offset[1]
		local label = "bar " .. i .. " (group " .. bar.index .. ")"

		t.eq(widget.content.healthbars_left_x, x1, label .. ": the bar's left end kept")
		-- A load before this rule never moved slot 1, nor did these writes: no row above the name.
		t.eq(widget.style.boss_status_icon_1.offset[1], x1, label .. ": slot 1 where the definition has it")
		widget.content.healthbars_left_x = nil
		t.eq(write16(widget, true), 16, label)
		holds16(widget, x1, -32, label .. ", 16 by the bar")
		t.eq(write16(widget, -1e9), 16, label)
		holds16(widget, x1, -77, label .. ", 16 above the name")
		t.eq(write16(widget, true), 16, label)
		holds16(widget, x1, -32, label .. ", 16 by the bar again")

		-- A fresh widget from the same definition, its first write a row of 16 by the bar.
		local fresh = UIWidget.init("fresh", definition)

		t.eq(write16(fresh, true), 16, label .. ", a fresh widget")
		holds16(fresh, x1, -32, label .. ", a fresh widget")

		if widget.content.healthbars_dynamic == true then
			dynamic = dynamic + 1
		elseif bar.index <= 3 then
			top = top + 1
		else
			copies = copies + 1
		end
	end

	t.eq(top, 2, "the double bars")
	t.eq(dynamic, recolor and 0 or 4, "bars 3-6's own widgets")
	t.eq(copies, recolor and 10 or 0, "Recolor's copies")

	-- The next frames write each bar's own boss again, from the kept left end.
	run(t, world, 6, "after the rows of 16")
	expect_quiet(t, world, 3, "after the rows of 16")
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

		local old_template = world.Core
		local old_state = world:mapping()[1].target.healthbars_vanilla_boss_indicator_state

		world:reload()
		t.ok(world.Core ~= old_template, "the new load's core file")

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

	{ "Outlined numbers changed on the options page reaches the bars that are shown, with nothing else changed, and outlives a reload (#158)", function(t)
		local world = world_of(t)

		bosses(world, 2)
		run(t, world)

		local function frames()
			for _ = 1, 12 do
				world:frame()
			end
		end

		-- Every shown bar's widget: its setting, its icons' layer, the numbers' own shadow, the numbers' pass.
		local function check(value, icon_z, shadow, label)
			local _, Layout = world.Core.get_status()

			t.eq(Layout.OUTLINE, value or 0, label .. ": the drawing above enemies")

			for i, bar in ipairs(world:mapping()) do
				local widget = world:indicator(bar.group)
				local style = widget.style
				local pass = widget.passes[34]

				t.same({ widget.visible, widget.content.healthbars_outline or 0, style[Layout.BOSS_ICON_IDS[1]].offset[3],
					style[Layout.BOSS_TEXT_IDS[16]].drop_shadow,
					pass.visibility_function(widget.content, style[pass.style_id]) },
					{ true, value, icon_z, shadow, value ~= 0 }, label .. ", bar " .. i)
			end
		end

		for _, case in ipairs({ { "full_edge", 2, 99, false }, { "soft_shadow", 1, 99, true }, { "off", 0, 100, true },
			{ "full_edge", 2, 99, false } }) do
			world:set("outlined_numbers", case[1])
			frames()
			check(case[2], case[3], case[4], case[1])
		end

		world:reload()
		frames()
		check(2, 99, false, "after a reload")
	end },

	-- One engine, one key. A file load of HealthbarsStatus.lua is an engine of its own (its header),
	-- and mod:io_dofile runs a file again on every call, so a load of Healthbars.lua must run it and
	-- HealthbarsLayout.lua once, through HealthbarsCore.lua, and the boss bars and Path R must take
	-- that engine and layout from the core with its settings key check (Healthbars.lua's update hook;
	-- HealthbarsRecords.lua's Records.new), so that one settings change resolves once for both. A
	-- reload's load does the same with its own.
	{ "a load runs the status engine and the layout once; the boss bars and Path R share them", function(t)
		local world = world_of(t)
		local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
		local previous

		bosses(world, 2)
		run(t, world)

		for _, where in ipairs({ "the load", "the reload" }) do
			local Core = world.Core
			local Status, Layout = Core.get_status()
			local loads, results = world.io_dofiles, world.io_dofile_results

			t.ok(Core ~= previous, where .. ": its own core")
			t.eq(loads[MOD_DIR .. "HealthbarsCore"], 1, where .. ": the core")
			t.eq(loads[MOD_DIR .. "HealthbarsStatus"], 1, where .. ": the status engine")
			t.eq(loads[MOD_DIR .. "HealthbarsLayout"], 1, where .. ": the layout")
			t.eq(results[MOD_DIR .. "HealthbarsStatus"], Status, where .. ": the engine the core hands out")
			t.eq(results[MOD_DIR .. "HealthbarsLayout"], Layout, where .. ": the layout the core hands out")
			t.eq(upvalue(world:handler("update"), "refresh_boss_status"), Core.refresh_boss_status,
				where .. ": the boss bars' key check")

			-- Path R: the runtime's engine getter, and the records its element's first attach builds.
			local runtime = world.mod._hb_runtime
			local element = {}

			t.eq(runtime.get_status, Core.get_status, where .. ": the runtime's engine")
			runtime.attach(element, {})

			local records = runtime.records

			t.eq(records.Status, Status, where .. ": Path R's engine")
			t.eq(records.Layout, Layout, where .. ": Path R's layout")
			t.eq(records.refresh_status, Core.refresh_boss_status, where .. ": Path R's key check")
			t.eq(records.get_settings_revision, Core.get_settings_revision, where .. ": Path R's revision")

			-- A settings change resolved by Path R's check is resolved for the boss bars, and the other
			-- way round.
			local resolves = Status.counters.resolves

			Core.on_settings_changed()
			records.refresh_status()
			run(t, world, 3, where)
			t.eq(Status.counters.resolves, resolves + 1, where .. ": Path R's resolution, also the boss bars'")
			Core.on_settings_changed()
			run(t, world, 3, where)
			t.eq(Status.counters.resolves, resolves + 2, where .. ": the boss bars' resolution")
			records.refresh_status()
			t.eq(Status.counters.resolves, resolves + 2, where .. ": also Path R's")
			runtime.detach(element)
			previous = Core

			if where == "the load" then
				world:reload()
			end
		end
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
	-- name is too wide for the rows of a double bar (above it), the twin's narrow enough. Names are
	-- measured only in the fallback (8i), so the name passes carry no change function here.
	{ "quiet frames write nothing and each trigger writes once, with the boss names measured", function(t)
		quiet_frames(t, { name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW }),
			mark_mover = false })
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
		-- (Healthbars.lua:528-542, called from the world-marker init, the resync and the marker checks):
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
		allocation_test(t, true)
	end },

	{ "the update handler allocates nothing in 1,000 frames, in the fallback (the names measured)", function(t)
		allocation_test(t, false)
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
		-- -170, groups 6 and 7 at 510 and -510, all at y 180; bars 3 and 4 (groups 4 and 5) 12 lower,
		-- below the top bars' names moved under them (8i).
		local x = { 170, -170, 510, -510 }
		local y = { 192, 192, 180, 180 }
		-- The geometry Healthbars.lua must give the definition, built here from the game's own numbers:
		-- the on-demand bar's width (hud_element_boss_health_settings.lua:20-23), centred on the node.
		-- The bar is drawn left-aligned at its style's offset on the extra_anchor_center node, which is
		-- as wide as the bar (hud_element_boss_health_definitions.lua:114-124, 664-679); the indicator
		-- slots are centre-aligned on the same node at the same widget offset.
		local width = world.Settings.size_extra[1]
		local reference = world.Core.create_vanilla_boss_indicator_definition(width, 0)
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
			t.same({ widget.offset[1], widget.offset[2] }, { x[k], y[k] }, name)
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
		bars36_marks_test(t, true)
	end },

	{ "bars 3-6: two rows at full size, bars 3 and 4 below a top bar's grudge marks (fallback)", function(t)
		bars36_marks_test(t, false)
	end },

	{ "bars 3 and 4 stay below grudge marks when vanilla's draw lays the bars out (UIThrottle)", function(t)
		bars34_throttle_test(t, true)
	end },

	{ "bars 3 and 4 stay below grudge marks when vanilla's draw lays the bars out (UIThrottle) (fallback)", function(t)
		bars34_throttle_test(t, false)
	end },

	{ "another mod's widget that copies a moved bar's place moves with it once (NumericUI's numbers)", function(t)
		numbers_test(t, true)
	end },

	{ "another mod's widget that copies a moved bar's place moves with it once (NumericUI's numbers) (fallback)", function(t)
		numbers_test(t, false)
	end },

	{ "a new on-demand widget is parked until written, and made once whatever fails after", function(t)
		parked_dynamic_test(t, true)
	end },

	{ "a new on-demand widget is parked until written, and made once whatever fails after (fallback)", function(t)
		parked_dynamic_test(t, false)
	end },

	{ "vanilla's anchor event moves Healthbars' on-demand widgets with their bars, and no other", function(t)
		local world = world_of(t)
		local groups = world.element._widget_groups

		bosses(world, 4)
		run(t, world)

		-- A widget moved away: the event, through the event manager as vanilla's callers send it,
		-- puts it back on its bar, which is 12 below vanilla's place under the right top bar's moved
		-- name (8i), as the anchor hook puts it again.
		local widget = world:indicator(groups[4])

		widget.offset[1], widget.offset[2] = 0, 0
		widget.scenegraph_id = "health_bar"
		world:update_anchors()
		t.eq(widget.scenegraph_id, "extra_anchor_center")
		t.same({ widget.offset[1], widget.offset[2] }, { 170, 192 })
		t.eq(groups[4].health.offset[2], 192, "the bar")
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
		check_frame(t, world, nil, "two bosses: ")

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

	-- The top bars' adaptive layout (increment 8e), the fallback since 8i: these tests run with the
	-- world's mark_mover = false (no change function on the name passes), and a test that moves a name
	-- plants it (BossWorld:plant_name_y). The bounds for a name centred over its bar: the two rows of k
	-- per row clear a name W wide while W <= 640 - 58 k on the single bar and W <= 305 - 58 k on a
	-- double bar.
	{ "a narrow boss name keeps the two rows; a wide one moves the indicators above the name", function(t)
		-- One Plague Ogryn (137) on the single bar: two rows with every DoT and debuff it can have (k = 6).
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = NARROW }) })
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
		world = world_of(t, { mark_mover = false, name_width = widths({ chaos_spawn = WIDE }) })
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
		world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = NARROW }) })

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
		local world = world_of(t, { mark_mover = false,
			name_width = widths({ chaos_spawn = WIDE, chaos_plague_ogryn = NARROW }) })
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
		local world = world_of(t, { mark_mover = false,
			name_width = widths({ chaos_plague_ogryn = WIDE, renegade_twin_captain = NARROW }) })
		-- The target tables that were on a top bar (bars 1 and 2) while the indicators were shown.
		local seen = {}

		local function frames(count, label)
			for f = 1, count do
				world:frame()
				check_frame(t, world, nil, label .. ", frame " .. f .. ": ")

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
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = WIDE }) })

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

			check_frame(t, world, nil, label .. ": ")
			t.ok(writes <= 1, label .. ": writes " .. writes)
			t.eq(#world.measures, 2 + k, label)
			t.eq(world.measures[2 + k].font_size, size, label)
			expect_quiet(t, world, 12, label)
			t.eq(#world.measures, 2 + k, label .. ", later")
		end
	end },

	{ "without a renderer the top bars keep their two rows; written once when the name is measured", function(t)
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = WIDE }) })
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
			local world = world_of(t, { mark_mover = false, name_width = case[2] })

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
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = WIDE }) })

		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world)
		expect_quiet(t, world, 6, "two bosses")

		local group = world:mapping()[1].group
		local health, widget = group.health, world:indicator(group)

		t.eq(above_name(widget), true, "a wide name")

		-- The name moved (a patch, or another mod that moves only the health widget): the two rows.
		world:plant_name_y(nil, 2, -20)
		expect_writes(t, world, { 1 }, "the name lower")
		t.eq(above_name(widget), false, "the name lower")
		expect_quiet(t, world, 12, "the name lower")
		world:plant_name_y(nil, 2, -48)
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
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local groups = world.element._widget_groups

		-- Before any frame measured them: the names moved, so nothing is measured.
		world:plant_name_y(nil, 2, -20)
		world:plant_name_y(nil, 3, -20)
		steady_boss(world, 1)
		steady_boss(world, 2)
		run(t, world, 12, "names moved")
		t.eq(#world.measures, 0, "measured with the name elsewhere")
		world:plant_name_y(nil, 2, -48)
		world:plant_name_y(nil, 3, -48)
		run(t, world, 12, "names back")
		t.eq(#world.measures, 2, "measured once the names are back")

		-- With another font size (a miss in the cache), the name elsewhere or on another node: still
		-- nothing measured.
		local health = groups[2].health

		world:plant_name_y(nil, 2, 20)
		health.style.text.font_size = 16
		run(t, world, 12, "the name elsewhere, font 16")
		t.eq(#world.measures, 2, "nothing measured with the name elsewhere")
		world:plant_name_y(nil, 2, -48)
		health.style.text.font_size = 22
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
		local world = world_of(t, { mark_mover = false, name_width = widths({ chaos_plague_ogryn = NARROW }) })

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
		local world = world_of(t, { mark_mover = false, name_width = function(text, style)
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
		local world = world_of(t, { mark_mover = false, spectator = true,
			name_width = widths({ chaos_plague_ogryn = WIDE }) })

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
		local world = world_of(t, { mark_mover = false, recolor = { lines = 3, columns = 4 },
			name_width = widths({ chaos_plague_ogryn = WIDE }) })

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

	{ "16 indicators on every bar kind: none left out, shrunk only where a row does not fit", function(t)
		sixteen_test(t, true)
	end },

	{ "16 indicators on every bar kind: none left out, shrunk only where a row does not fit (fallback)", function(t)
		sixteen_test(t, false)
	end },

	{ "the top bars' and bars 3-6's widgets keep their definition's slot 1 x as the bar's left end, also when their first write is a row of 16", function(t)
		left_end_test(t, false)
	end },

	{ "Recolor-like copies keep their definition's slot 1 x as the bar's left end, also when their first write is a row of 16", function(t)
		left_end_test(t, true)
	end },

	-- Increment 13: Sanctification (holy) on a real boss. After Phosphor Burn in the DoT row, in its
	-- icon and colour, in each display mode; the boss bar setting and its own switch hide and show it.
	-- check_frame holds every frame to a fresh write; a change writes the bar, quiet frames nothing.
	{ "Sanctification on a Plague Ogryn: after Phosphor Burn in the DoT row, each mode, its colour, the setting and its switch", function(t)
		local world = world_of(t)
		local mod = world.mod
		local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

		world:add_buff(unit, "holy", 5)
		world:start(unit)
		run(t, world, 12, "holy")
		expect_quiet(t, world, 6, "holy")

		local bar = world:mapping()[1]
		local state = bar.target.healthbars_vanilla_boss_indicator_state

		-- The slot that shows `id`'s icon, or nil.
		local function slot_of(id)
			local content = world:indicator(bar.group).content

			for slot = 1, 16 do
				if content["boss_status_icon_" .. slot] == mod.textures[id] then
					return slot
				end
			end

			return nil
		end

		-- What Sanctification's slot shows: its text and its icon's colour.
		local function shown(label)
			local widget = world:indicator(bar.group)
			local slot = slot_of("sanctification")

			t.ok(slot, label .. ": no Sanctification slot")

			return widget.content["boss_status_stacks_" .. slot], widget.style["boss_status_icon_" .. slot].color
		end

		t.eq(state.n, 1, "Sanctification alone")

		local text, color = shown("alone")

		t.eq(text, "5")
		t.same(color, { 255, 196, 195, 108 }, "the Gilded Health gold")
		t.same(mod.colors.sanctification, { 255, 196, 195, 108 })

		-- A stack more: one write.
		world:add_buff(unit, "holy", 1)

		local total = writes_over(t, world, 12, "a stack more")

		t.eq(total, 1, "a stack more: one write")
		t.eq((shown("a stack more")), "6")
		expect_quiet(t, world, 6, "a stack more")

		-- With Burn and Phosphor Burn, and a debuff: Sanctification right after Phosphor Burn, Burn before.
		world:add_buff(unit, "flamer_assault", 3)
		world:add_buff(unit, "phosphor_burn", 1)
		world:add_buff(unit, "warp_fire", 2)
		world:add_buff(unit, "increase_damage_taken", 1)
		writes_over(t, world, 12, "with Burn")
		expect_quiet(t, world, 6, "with Burn")
		t.eq(state.n, 5, "with Burn")

		local burn, phosphor, sanctification, warpfire = slot_of("burn"), slot_of("phosphor_burn"),
			slot_of("sanctification"), slot_of("warpfire")

		t.ok(burn and phosphor and sanctification and warpfire, "every DoT shown")
		t.eq(phosphor, burn + 1, "Phosphor Burn after Burn")
		t.eq(sanctification, phosphor + 1, "Sanctification after Phosphor Burn")
		t.eq(warpfire, sanctification + 1, "Warpfire after Sanctification")
		t.ok(sanctification <= 8, "in the DoT row, over the bar")
		t.eq((shown("with Burn")), "6", "its own stacks")
		t.eq(world:indicator(bar.group).content["boss_status_stacks_" .. burn], "3", "Burn's own stacks")

		-- The display modes: Time (s) the stacks as seconds, Icon only no text, a value outside the
		-- dropdown the stacks.
		for _, case in ipairs({ { "time", "6" }, { "icon_only", "" }, { "percent", "6" }, { "stacks", "6" } }) do
			world:set("sanctification_display", case[1])
			writes_over(t, world, 12, case[1])
			expect_quiet(t, world, 6, case[1])
			t.eq((shown(case[1])), case[2], case[1])
		end

		-- The colour options, each its own.
		for _, case in ipairs({ { "sanctification_color_option_two", { 255, 238, 232, 170 } },
			{ "sanctification_color_option_three", { 255, 232, 188, 109 } },
			{ "sanctification_color_option_one", { 255, 196, 195, 108 } } }) do
			world:set("sanctification_color_option", case[1])
			writes_over(t, world, 12, case[1])
			expect_quiet(t, world, 6, case[1])
			t.same(select(2, shown(case[1])), case[2], case[1])
		end

		-- Its switch: hidden, the other indicators stay; and back.
		world:set("sanctification", false)
		writes_over(t, world, 12, "its switch off")
		expect_quiet(t, world, 6, "its switch off")
		t.eq(slot_of("sanctification"), nil, "its switch off: not shown")
		t.eq(state.n, 4, "its switch off: the others")
		world:set("sanctification", true)
		writes_over(t, world, 12, "its switch on")
		t.eq(slot_of("sanctification"), sanctification, "its switch on: back in its slot")

		-- The boss bar setting.
		world:set("show_vanilla_boss_bar_indicators", false)
		t.eq(world:indicator(bar.group).visible, false, "the setting off: hidden at once")
		run(t, world, 12, "the setting off")
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 12, "the setting on")
		t.eq(slot_of("sanctification"), sanctification, "the setting on: back in its slot")

		-- The last stacks gone: one write, then quiet.
		world:fake(unit):remove("holy", 10)
		total = writes_over(t, world, 12, "holy gone")
		t.eq(total, 1, "holy gone: one write")
		t.eq(slot_of("sanctification"), nil, "holy gone")
		expect_quiet(t, world, 6, "holy gone")
	end },

	-- Increment 13 (research-tests' Finding C): Sanctification's switch is on by default, so with every
	-- other DoT switch off a DoT kind is still on, and the top bars keep the classic layout's two
	-- reserved rows. With it off too, one row (the debuffs); with every kind off, no classic layout and
	-- nothing moved; with only it on, its one row.
	{ "Sanctification on by default keeps a DoT kind: two rows reserved with every other DoT off, one without it, none with no kind", function(t)
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local Status = world:status()
		local registry = Status.DEFAULT_REGISTRY
		local two, one = design_push(world, COMPASS_BOTTOM, g.top_two), design_push(world, COMPASS_BOTTOM, g.top_one)

		t.eq(world.env.settings.sanctification, true, "on by default")
		full_boss(world, 1)

		for i = 1, #registry do
			if registry[i].category == "dot" and registry[i].id ~= "sanctification" then
				world:set(registry[i].toggle, false)
			end
		end

		run(t, world, 1, "every other DoT off")
		t.same(Status.ANY, { [0] = false, true, true, true }, "every other DoT off: a DoT kind")
		hold_push(t, world, element, two, 90, "every other DoT off: two rows")

		world:set("sanctification", false)
		follow_push(t, world, element, two, one, 200, "no DoT kind")
		t.same(Status.ANY, { [0] = false, true, false, true }, "no DoT kind")
		hold_push(t, world, element, one, 30, "no DoT kind: one row")

		set_kinds(world, false, false)
		follow_push(t, world, element, one, 0, 200, "no kind")
		t.same(Status.ANY, { [0] = false, false, false, false }, "no kind")
		hold_push(t, world, element, 0, 30, "no kind: no classic layout")

		world:set("sanctification", true)
		run(t, world, 1, "only Sanctification")
		t.same(Status.ANY, { [0] = false, false, true, true }, "only Sanctification")
		t.eq(push_now(t, world, element, "only Sanctification: "), one, "only Sanctification: its row, at once")
	end },

	-- In the fallback, where the names are measured (8e), and with the names under the top bars (8i),
	-- where nothing is measured.
	{ "under an update interval (UIThrottle) with names, every frame holds what a fresh write gives", function(t)
		local world = world_of(t, { throttle = 3, name_width = widths({ chaos_plague_ogryn = WIDE }), mark_mover = false })
		local u = { steady_boss(world, 1), steady_boss(world, 2), steady_boss(world, 3) }

		world:frames(6)
		check_frame(t, world, nil, "three bosses: ")
		run(t, world, 30, "throttled")
		world:add_buff(u[2], DEBUFFS[2], 1)
		writes_over(t, world, 30, "a debuff")
		t.eq(#world.measures, 2, "the top bars' names measured")
	end },

	{ "under an update interval (UIThrottle) with the names under the bars, every frame holds a fresh write", function(t)
		local world = world_of(t, { throttle = 3, name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local u = { steady_boss(world, 1), steady_boss(world, 2), steady_boss(world, 3) }

		world:frames(6)
		check_frame(t, world, nil, "three bosses: ")
		run(t, world, 30, "throttled")
		world:add_buff(u[2], DEBUFFS[2], 1)
		writes_over(t, world, 30, "a debuff")
	end },

	-- 8i (1). Planted defects #1 (the name not moved), #4 (the mover returning at once: the marks not
	-- moved) and #7 (one move of 23 for every kind of mark: the single bar's labels need 20); the gap
	-- of 8 or more under the name in both languages (FT-24 (6)).
	{ "one boss: the name and the grudge marks under the bar, its two rows above it at full size", function(t)
		local world = world_of(t)
		local element = world.element
		local g = geometry(world)
		local unit = full_boss(world, 1)
		local health = element._widget_groups[1].health
		local dy = single_marks_dy(world)

		-- The rows from the static definition's grid, the move from the single bar's labels (font 18 at
		-- the definition's y 15, vanilla writes only their x) and the name's measured ink.
		t.eq(g.far_y, -61, "the row farther from the bar")
		t.eq(g.near_y, -32, "the row nearest the bar")
		t.eq(dy, 20, "the single bar's marks move 20")
		expect_ft24_gaps(t, "single", dy, 10, 8)

		for m = 0, 3 do
			local label = m .. " marks"

			world:set_grudge_marks(unit, m)
			run(t, world, 6, label)
			t.eq(health.style.text.offset[2], NAME_Y_UNDER, label .. ": the name under the bar")
			expect_single_marks(t, world, element, m, dy, label)

			for k = 1, m do
				t.ok((health.content["grudge_mark_" .. k] or "") ~= "", label .. ": mark " .. k .. " shows a text")
			end

			-- The DoTs over the bar, the debuffs by it, all at full size (check_top: 25 each).
			t.same(slot_rows(world:indicator(element._widget_groups[1])), { [g.far_y] = 6, [g.near_y] = 6 },
				label .. ": the two rows")
		end

		-- One category of kinds enabled: one row, by the bar; the name and the marks stay under it.
		for _, case in ipairs({ { "DoTs only", true, false }, { "debuffs only", false, true } }) do
			set_kinds(world, case[2], case[3])
			run(t, world, 12, case[1])
			t.same(slot_rows(world:indicator(element._widget_groups[1])), { [g.near_y] = 6 }, case[1] .. ": one row")
			t.eq(health.style.text.offset[2], NAME_Y_UNDER, case[1] .. ": the name under the bar")
			expect_single_marks(t, world, element, 3, dy, case[1])
		end
	end },

	-- 8i (2). Planted defect #8 (the "lift" key taken as false: the captain's rows on its Toughness bar).
	{ "a captain's Toughness bar lifts its own bar's rows only, also while it dies, until its bar goes", function(t)
		local world = world_of(t)
		local element = world.element
		local g = geometry(world)
		local ogryn = full_boss(world, 1)
		local captain = full_boss(world, 2, BossWorld.BREEDS.captain, true)
		local lifted = { [g.far_y + g.lift] = 6, [g.near_y + g.lift] = 6 }

		-- The lift from the Toughness bar's background (its node 27 above the bar's, 6 high with 4 more
		-- of background): the row nearest the bar ends 2 above it.
		t.eq(g.lift, -15.5, "the lift")
		t.same(lifted, { [-76.5] = 6, [-47.5] = 6 }, "the lifted rows")
		run(t, world, 12, "two")

		local left, right = world:mapping()[1], world:mapping()[2]

		t.eq(left.target.unit, ogryn, "the Plague Ogryn on the left top bar")
		t.eq(right.target.unit, captain, "the captain on the right top bar")
		t.same(slot_rows(world:indicator(left.group)), { [g.far_y] = 6, [g.near_y] = 6 }, "the Plague Ogryn's rows")
		t.same(slot_rows(world:indicator(right.group)), lifted, "the captain's rows")
		expect_names(t, world, element, 2, 3, NAME_Y_UNDER, "two")

		-- Vanilla's marks on both double bars, moved 23 (from 11, font 16, below the name's ink), 8 or
		-- more under the name in both languages (FT-24 (6)).
		local dy = double_marks_dy(world)

		t.eq(dy, 23, "a double bar's marks move 23")
		expect_ft24_gaps(t, "double", dy, 10, 9)
		world:set_grudge_marks(ogryn, 3)
		world:set_grudge_marks(captain, 3)
		run(t, world, 6, "marks")
		expect_double_marks(t, world, element, 2, 3, dy, "marks")
		expect_double_marks(t, world, element, 3, 3, dy, "marks")

		-- The captain's health dies: vanilla keeps drawing its bar (its Toughness bar hidden,
		-- hud_element_boss_health.lua:374-380) while its unit is alive; its rows stay lifted.
		world:kill(captain)

		for f = 1, 30 do
			run(t, world, 1, "dying")

			for y in pairs(slot_rows(world:indicator(right.group))) do
				t.ok(lifted[y], "dying, frame " .. f .. ": a slot of the captain's at " .. y)
			end
		end

		t.ok(next(slot_rows(world:indicator(right.group))), "the dying captain's indicators shown")

		-- Gone: one boss, on the single bar, without the lift.
		world:despawn(captain)
		world:finish(captain)
		run(t, world, 12, "gone")
		t.eq(world:mapping()[1].index, 1, "one bar")
		t.same(slot_rows(world:indicator(element._widget_groups[1])), { [g.far_y] = 6, [g.near_y] = 6 }, "gone")

		-- A captain whose void shield starts depleted (a mission circumstance's mutator,
		-- player_journey_circumstance_template.lua:24, minion_spawn_manager.lua:171-178;
		-- boss_extension.lua:27-31) has a toughness extension, but vanilla draws no Toughness bar for it
		-- (hud_element_boss_health.lua:324-328): its rows are not lifted, on the single bar and on a
		-- double bar. Only where the HUD's machine hosts the mission: a husk's BossExtension has no
		-- start_depleted (minion_unit_template.lua:466-470).
		world = world_of(t)
		element = world.element

		local depleted = full_boss(world, 1, BossWorld.BREEDS.captain, true, true)

		run(t, world, 12, "a depleted captain")
		t.same(slot_rows(world:indicator(element._widget_groups[1])), { [g.far_y] = 6, [g.near_y] = 6 },
			"a depleted captain's rows")
		full_boss(world, 2)
		run(t, world, 12, "a depleted captain and a Plague Ogryn")

		for bar = 1, 2 do
			t.same(slot_rows(world:indicator(world:mapping()[bar].group)), { [g.far_y] = 6, [g.near_y] = 6 },
				"a depleted captain and a Plague Ogryn: bar " .. bar .. "'s rows")
		end

		t.eq(world:mapping()[1].target.unit == depleted or world:mapping()[2].target.unit == depleted, true,
			"the depleted captain on a top bar")
	end },

	-- 8i, after review. A boss that started itself again from the queue in its own end event (vanilla's
	-- end event starts the queue's first health-alive target, hud_element_boss_health.lua:219-224, and
	-- BossExtension.destroy sends that event, boss_extension.lua:101-102, before a client's health
	-- system clears HEALTH_ALIVE): its target never ends and outlives its extensions (BossHealthFix's
	-- ghost). Healthbars' Toughness bar test asked the deleted boss extension, which raises, once that
	-- target reached the top line: an error in every update, and the rest of the hook (bars 3-6, the
	-- move) skipped. Planted defect f1.
	{ "a target that outlives its boss extension (it started itself again): no error, no lift, the hook runs to its end", function(t)
		local world = world_of(t, { protect = true, compass = true })
		local element = world.element
		local g = geometry(world)
		local two = design_push(world, COMPASS_BOTTOM, g.top_two)
		local ogryns = {}

		local function frames(count, label)
			for f = 1, count do
				run(t, world, 1, label)
				t.eq(#world.errors, 0, label .. ", frame " .. f .. ": no error")
				t.eq(world.mod._boss_push_records[element].last_t, world.now,
					label .. ", frame " .. f .. ": the update hook ran to its end")
			end
		end

		for i = 1, 6 do
			ogryns[i] = full_boss(world, i)
		end

		-- A seventh boss waits in the queue and its extensions go there: its end event starts it again
		-- (still health-alive), and with the bars full it is queued again, dead.
		local queued = full_boss(world, 7)

		frames(2, "seven")
		world:remove_extensions(queued)

		-- A captain waits behind it. An Ogryn ends: the dead entry leaves the queue (vanilla starts only
		-- a health-alive one), and a bar is free.
		local captain = full_boss(world, 8, BossWorld.BREEDS.captain, true)

		frames(2, "a captain queued")
		t.eq(#element._queued_targets, 2, "two queued")
		world:despawn(ogryns[1])
		world:finish(ogryns[1])
		frames(2, "five bars")
		t.eq(#element._queued_targets, 1, "the captain queued")

		-- The captain's extensions go while it waits first in the queue: its own end event starts it.
		world:remove_extensions(captain)
		t.ok(element._active_targets_by_unit[captain] ~= nil, "the captain's target started again")
		t.eq(#element._active_targets_array, 6, "six bars")
		frames(12, "the captain's target among six")

		-- The others end: the captain's target on a top bar, then alone on the single bar. No lift (vanilla
		-- draws no Toughness bar for it), so under the compass the move is the two rows' 58.
		for i = 2, 6 do
			world:despawn(ogryns[i])
			world:finish(ogryns[i])
			frames(12, "Plague Ogryn " .. i .. " gone")
		end

		t.eq(#element._active_targets_array, 1, "the captain's target alone")
		t.eq(element._is_active, true, "the element stays active")
		t.eq(world:mapping()[1].index, 1, "on the single bar")
		t.eq(world:top_mode(element, 1), true, "the single bar in the classic layout")
		t.eq(select(2, world:top_mode(element, 1)), false, "without the lift")
		t.eq(push_now(t, world, element, "alone: "), two, "alone: the two rows' move")
		frames(12, "alone")
	end },

	-- 8i (3). Planted defect #5 (move_mark without its record: the move added on every draw).
	{ "the grudge marks stay moved once under an update interval (UIThrottle), on the single and the double bars", function(t)
		local world = world_of(t, { throttle = 3 })
		local element = world.element
		local u = { steady_boss(world, 1) }
		local single, double = single_marks_dy(world), double_marks_dy(world)

		world:set_grudge_marks(u[1], 3)
		world:frames(3)

		for f = 1, 300 do
			world:frame()
			check_top(t, world, element, "one boss, frame " .. f .. ": ")
			expect_single_marks(t, world, element, 3, single, "one boss, frame " .. f)

			if f % 30 == 0 then
				check_frame(t, world, element, "one boss, frame " .. f .. ": ")
			end
		end

		u[2] = steady_boss(world, 2)
		world:set_grudge_marks(u[2], 3)
		world:frames(3)

		for f = 1, 300 do
			world:frame()
			check_top(t, world, element, "two bosses, frame " .. f .. ": ")

			for index = 2, 3 do
				expect_double_marks(t, world, element, index, 3, double, "two bosses, frame " .. f)
			end

			if f % 30 == 0 then
				check_frame(t, world, element, "two bosses, frame " .. f .. ": ")
			end
		end
	end },

	-- 8i (4). Planted defects #11 (the on-demand bars' node not moved), #16 (bars 3 and 4 pushed by 8h's
	-- table under the names) and #37 (8h's gate on marks kept: no push without marks under a name).
	{ "bars 3-6: bars 3 and 4 below the names and marks over them (192 to 246), across the anchor event and a top bar in the fallback", function(t)
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local u = {}

		world:set_compass(false)

		for k = 1, 6 do
			u[k] = full_boss(world, k)
		end

		run(t, world, 12, "six")

		local row_top = extra_row_top(world, world:indicator(world:mapping()[3].group))
		local under, fallback = {}, {}

		-- Below the name and the marks under a top bar, or below vanilla's marks in the fallback.
		for m = 0, 3 do
			under[m] = EXTRA_BASE_Y + push_below(vanilla_lowest_ink(g, m, true), row_top)
			fallback[m] = EXTRA_BASE_Y + push_below(vanilla_lowest_ink(g, m, false), row_top)
		end

		t.same(under, bars34_y(true), "under the names: the oracle")
		t.same(fallback, bars34_y(false), "in the fallback: the oracle")

		-- Bar 4 (x -170) under the left top bar, bar 3 (x +170) under the right one, bars 5 and 6 under
		-- neither; each set of marks, then vanilla's anchor event, which lays the bars out again.
		local function expect(left, right, label)
			local mapping = world:mapping()

			t.eq(mapping[3].group.health.offset[2], right, label .. ": bar 3's y")
			t.eq(mapping[4].group.health.offset[2], left, label .. ": bar 4's y")
			t.eq(mapping[5].group.health.offset[2], EXTRA_BASE_Y, label .. ": bar 5's y")
			t.eq(mapping[6].group.health.offset[2], EXTRA_BASE_Y, label .. ": bar 6's y")

			for i = 3, 6 do
				t.same(slot_rows(world:indicator(mapping[i].group)), { [g.far_y] = 6, [g.near_y] = 6 },
					label .. ": bar " .. i .. "'s two rows")
			end
		end

		expect(under[0], under[0], "no marks")

		for _, step in ipairs({ { 0, 1 }, { 2, 3 }, { 3, 0 }, { 1, 2 }, { 0, 0 } }) do
			local label = step[1] .. " and " .. step[2] .. " marks"

			world:set_grudge_marks(u[1], step[1])
			world:set_grudge_marks(u[2], step[2])
			run(t, world, 3, label)
			expect(under[step[1]], under[step[2]], label)
			world:update_anchors("center")
			expect(under[step[1]], under[step[2]], label .. ", laid out again")
			run(t, world, 2, label .. ", laid out again")
			expect(under[step[1]], under[step[2]], label .. ", laid out again, two frames on")
		end

		-- The compass: both nodes move (bars 3-6 on extra_anchor_center with the top bars).
		world:set_grudge_marks(u[1], 2)
		world:set_compass(true)
		run(t, world, 20, "the compass")

		local pushed = design_push(world, COMPASS_BOTTOM, g.top_two)

		t.eq(push_now(t, world, element, "the compass: "), pushed, "the compass")
		t.eq(world:node_center(element, "extra_anchor_center"), g.extra_center + pushed, "the on-demand bars' node")
		expect(under[2], under[0], "the compass")

		-- Another mod's name on the right top bar: that bar in the fallback (its row above the name
		-- reserved, so the move grows to the fallback's), bar 3 under it by 8h's table, bar 4 under the
		-- left one, still with the name under the bar.
		world:plant_name_y(element, 3, -40)
		run(t, world, 3, "a foreign name")
		t.eq(push_now(t, world, element, "a foreign name: "), design_push(world, COMPASS_BOTTOM, g.top_fallback),
			"a foreign name: the move")
		t.eq(push_now(t, world, element, "a foreign name: "), 74, "a foreign name: the move")

		for m = 0, 3 do
			local label = "a foreign name, " .. m .. " marks"

			world:set_grudge_marks(u[1], m)
			world:set_grudge_marks(u[2], m)
			run(t, world, 3, label)
			expect(under[m], fallback[m], label)
			world:update_anchors("center")
			expect(under[m], fallback[m], label .. ", laid out again")
			t.eq(element._widget_groups[3].health.style.text.offset[2], -40, label .. ": the foreign name")
			t.eq(element._widget_groups[2].health.style.text.offset[2], NAME_Y_UNDER, label .. ": the left top bar's name")
		end
	end },

	-- 8i (5). Planted defects #3 (the names left under the bars when a lower line appears) and #21
	-- (boss_lower_line always false).
	{ "Recolor-like lines: four on the top line with the names under; a fifth on a line below, the top line in the fallback in that frame, and back", function(t)
		local world = world_of(t, { recolor = { lines = 3, columns = 4 }, name_width = widths({ chaos_plague_ogryn = WIDE }) })
		local element = world.element
		local g = geometry(world)
		local dy = double_marks_dy(world)
		local u = {}

		for k = 1, 4 do
			u[k] = full_boss(world, k)
			world:set_grudge_marks(u[k], 1)
		end

		local function expect_top(under, label)
			for index = 2, 5 do
				local group = element._widget_groups[index]

				t.eq(group.health.offset[2], 0, label .. ": group " .. index .. " on the top line")
				t.eq(group.health.style.text.offset[2], under and NAME_Y_UNDER or g.name_y, label .. ": group " .. index .. "'s name")
				t.eq(above_name(world:indicator(group)), not under, label .. ": group " .. index .. "'s row above the name")
				expect_double_marks(t, world, element, index, 1, under and dy or 0, label)
			end
		end

		run(t, world, 12, "four")
		expect_top(true, "four")

		-- A fifth boss: Recolor's group 6 on its second line (y 55). In the frame it starts, the top line
		-- goes back to vanilla's names and marks and to the earlier layout (the Plague Ogryns' names too
		-- wide for the two rows of a double bar: the row above the name).
		u[5] = full_boss(world, 5)
		world:set_grudge_marks(u[5], 1)
		run(t, world, 1, "a fifth")
		t.ok(element._widget_groups[6].health.offset[2] > 0, "group 6 on a lower line")
		expect_top(false, "a fifth")
		run(t, world, 11, "five")
		expect_top(false, "five")

		world:despawn(u[5])
		world:finish(u[5])
		run(t, world, 1, "four again")
		expect_top(true, "four again")
		run(t, world, 11, "four again")
	end },

	-- 8i (6). Planted defects #2 (the name moved without the -48 check: another mod's -40 moved), #20
	-- (the installer replacing another mod's change function), and after review f5 (a name at +8 that
	-- Healthbars did not move taken for its own: by the mover, f5a, or by the decision too, f5b) and f6
	-- (a group with a moved name moved off the top bars' node keeps it).
	{ "the fallback by structure: no change function, another mod's, a name another mod placed, a group another mod moved", function(t)
		local g

		-- (a) The name passes without the change function (a definition another mod replaced).
		local world = world_of(t, { mark_mover = false })
		local element = world.element

		g = geometry(world)
		full_boss(world, 1)
		full_boss(world, 2)
		run(t, world, 12, "no change function")
		expect_names(t, world, element, 2, 3, g.name_y, "no change function")
		t.same(left_fields(element), {}, "no change function: fields")

		for index = 1, 3 do
			local pass = element._widget_groups[index].health.passes

			for _, p in ipairs(pass) do
				t.eq(p.change_function, nil, "no change function: group " .. index)
			end
		end

		-- (b) Another mod's change function on the name passes: it stays, not wrapped, and is called by
		-- vanilla's draw alone.
		world = world_of(t, { mark_mover = "foreign" })
		element = world.element
		full_boss(world, 1)
		full_boss(world, 2)
		run(t, world, 12, "another mod's function")
		expect_names(t, world, element, 2, 3, g.name_y, "another mod's function")

		for _, key in ipairs({ "single_target_widget_definitions", "left_double_target_widget_definitions",
			"right_double_target_widget_definitions" }) do
			for _, p in ipairs(world.definitions[key].health.passes) do
				if p.style_id == "text" then
					t.eq(p.change_function, world.foreign_mover, "another mod's function in " .. key)
				end
			end
		end

		for index = 1, 3 do
			for _, p in ipairs(element._widget_groups[index].health.passes) do
				if p.style_id == "text" then
					t.eq(p.change_function, world.foreign_mover, "another mod's function on group " .. index)
				end
			end
		end

		local calls = world.foreign_calls

		run(t, world, 1, "another mod's function")
		t.eq(world.foreign_calls, calls + 2, "another mod's function called once per drawn top bar")
		t.eq(type(world:boss_marks().trampoline), "function", "Healthbars' own function made")

		-- (c) Another mod's name y (-40) on the left top bar: never moved; that bar in the fallback, whose
		-- name rule needs vanilla's -48, so its rows stay two (the Plague Ogryn's name is wide) and no
		-- name is measured; the right top bar's name under it. The same on the right one mid-fight.
		world = world_of(t, { name_width = widths({ chaos_plague_ogryn = WIDE }) })
		element = world.element
		full_boss(world, 1)
		full_boss(world, 2)
		world:plant_name_y(element, 2, -40)

		for f = 1, 12 do
			run(t, world, 1, "a foreign name")
			t.eq(element._widget_groups[2].health.style.text.offset[2], -40, "a foreign name, frame " .. f)
			t.eq(element._widget_groups[3].health.style.text.offset[2], NAME_Y_UNDER, "a foreign name, frame " .. f)
		end

		t.same(slot_rows(world:indicator(element._widget_groups[2])), { [g.far_y] = 6, [g.near_y] = 6 },
			"a foreign name: two rows")
		t.eq(#world.measures, 0, "a foreign name: nothing measured")

		world:plant_name_y(element, 3, -40)

		for f = 1, 12 do
			run(t, world, 1, "a foreign name on both")
			expect_names(t, world, element, 2, 3, -40, "a foreign name on both, frame " .. f)
		end

		t.same(left_fields(element), {}, "a foreign name on both: fields")

		-- Another mod's hook on the update after Healthbars' writes the right top bar's name: in that
		-- frame Healthbars has decided the layout with the name under, and its draw leaves the other
		-- mod's -40 (and the marks) alone; from the next update that bar is in the fallback.
		world = world_of(t)
		element = world.element
		full_boss(world, 1)
		full_boss(world, 2)

		local written = nil
		local hooks = world.hooks.update

		hooks[#hooks + 1] = { mod = { _name = "a name writer" }, active = true, fn = function(self)
			if written and self == world.element then
				world:plant_name_y(self, 3, written)
			end
		end }
		run(t, world, 12, "before the other mod's write")
		written = -40

		for f = 1, 12 do
			run(t, world, 1, "the other mod's write after Healthbars'")
			t.eq(element._widget_groups[3].health.style.text.offset[2], -40, "the other mod's write, frame " .. f)
			t.eq(element._widget_groups[2].health.style.text.offset[2], NAME_Y_UNDER, "the other mod's write, frame " .. f)
		end

		for _, field in ipairs(left_fields(element)) do
			t.ok(not field:find("^group 3:"), "the other mod's write: " .. field .. " left")
		end

		-- Another mod's name at +8, where Healthbars puts it, before the first frame: not Healthbars'
		-- (no record of its move), so that bar is in the fallback and its marks stay at their bases.
		world = world_of(t)
		element = world.element
		world:set_grudge_marks(full_boss(world, 1), 3)
		world:set_grudge_marks(full_boss(world, 2), 3)
		world:plant_name_y(element, 2, NAME_Y_UNDER)

		for f = 1, 12 do
			run(t, world, 1, "a foreign +8")
			t.eq(element._widget_groups[2].health.style.text.offset[2], NAME_Y_UNDER, "a foreign +8, frame " .. f)
			t.eq(element._widget_groups[3].health.style.text.offset[2], NAME_Y_UNDER, "a foreign +8, frame " .. f)
			t.eq(select(3, world:top_mode(element, 2)), "foreign_name", "a foreign +8, frame " .. f .. ": the fallback")
		end

		for _, field in ipairs(left_fields(element)) do
			t.ok(not field:find("^group 2:"), "a foreign +8: " .. field .. " left")
		end

		-- The same written by another mod's hook after Healthbars' from the first frame: Healthbars has
		-- decided on vanilla's -48 in each update, and its draw leaves the +8 it did not write, and the
		-- marks, alone (check_top: the marks at their bases).
		world = world_of(t)
		element = world.element
		world:set_grudge_marks(full_boss(world, 1), 3)
		world:set_grudge_marks(full_boss(world, 2), 3)
		hooks = world.hooks.update
		hooks[#hooks + 1] = { mod = { _name = "a name writer" }, active = true, fn = function(self)
			if self == world.element then
				world:plant_name_y(self, 3, NAME_Y_UNDER)
			end
		end }

		for f = 1, 12 do
			run(t, world, 1, "a foreign +8 after Healthbars'")
			t.eq(element._widget_groups[3].health.style.text.offset[2], NAME_Y_UNDER,
				"a foreign +8 after Healthbars', frame " .. f)
			expect_double_marks(t, world, element, 3, 3, 0, "a foreign +8 after Healthbars', frame " .. f)
		end

		-- (d) Another mod moves a top bar's group as a whole, below the line (widget offset y 40): its
		-- name is never moved; the right one's, moved, goes back once that group is moved too.
		world = world_of(t)
		element = world.element
		full_boss(world, 1)
		full_boss(world, 2)

		for _, widget in pairs(element._widget_groups[2]) do
			widget.offset[2] = 40
		end

		for f = 1, 12 do
			run(t, world, 1, "a group moved")
			t.eq(element._widget_groups[2].health.style.text.offset[2], g.name_y, "a group moved, frame " .. f)
			t.eq(element._widget_groups[3].health.style.text.offset[2], NAME_Y_UNDER, "a group moved, frame " .. f)
		end

		for _, widget in pairs(element._widget_groups[3]) do
			widget.offset[2] = 40
		end

		run(t, world, 1, "both groups moved")
		expect_names(t, world, element, 2, 3, g.name_y, "both groups moved")
		t.same(left_fields(element), {}, "both groups moved: fields")
		run(t, world, 11, "both groups moved")

		-- (e) Another mod moves a top bar's group, its name moved under it, to another node: put back at
		-- once, with its marks, and no field left.
		world = world_of(t)
		element = world.element
		world:set_grudge_marks(full_boss(world, 1), 2)
		world:set_grudge_marks(full_boss(world, 2), 2)
		run(t, world, 12, "under the bars")
		expect_names(t, world, element, 2, 3, NAME_Y_UNDER, "under the bars")

		for _, widget in pairs(element._widget_groups[3]) do
			widget.scenegraph_id = "extra_anchor_center"
		end

		world:frame()
		t.eq(element._widget_groups[3].health.style.text.offset[2], g.name_y, "moved off the node: the name back")
		expect_double_marks(t, world, element, 3, 2, 0, "moved off the node")

		for _, field in ipairs(left_fields(element)) do
			t.ok(not field:find("^group 3:"), "moved off the node: " .. field .. " left")
		end
	end },

	-- 8i (7). Planted defects #14 (the teardown without restore_boss_push), #15 (the teardown leaving
	-- the single bar's marks moved), #25 (the classic layout with every kind off) and #38 (no restore of
	-- every group when the classic layout goes off: an undrawn group keeps its move).
	{ "everything undone: the setting off, every kind off, disable, reload, the Psykhanium flag, a rebuild; a group not drawn", function(t)
		local cases = {
			{ "the setting off", function(world)
				world:set("show_vanilla_boss_bar_indicators", false)
			end, true, function(world)
				world:set("show_vanilla_boss_bar_indicators", true)
			end, true },
			-- Every kind off restores in the next update (no setting handler hides the bars); bars 3 and 4
			-- go back to vanilla's place too, as the indicators show nothing.
			{ "every kind off", function(world)
				set_kinds(world, false, false)
			end, false, function(world)
				set_kinds(world, true, true)
			end, true },
			{ "disabled", function(world)
				world:disable()
			end, true, function(world)
				world:enable()
			end, true },
			{ "a reload", function(world)
				world:reload()
			end, true, nil, true },
			-- As current_psykhanium_behavior sets it, without hide_existing_boss_indicators: the next update.
			{ "only active in the Psykhanium, outside it", function(world)
				world.mod._inactive_outside_psykhanium = true
			end, false, function(world)
				world.mod._inactive_outside_psykhanium = false
			end, true },
		}

		for _, case in ipairs(cases) do
			for _, count in ipairs({ 1, 4 }) do
				undo_case(t, case[1] .. ", " .. count .. " bosses", count, case[2], case[3], case[4], case[5])
			end
		end

		-- A HUD rebuild: the new element starts where vanilla puts everything and moves at its first
		-- update; the old element's record goes with it.
		local world = world_of(t, { compass = true })
		local g = geometry(world)

		for k = 1, 4 do
			world:set_grudge_marks(full_boss(world, k), 2)
		end

		run(t, world, 12, "before the rebuild")

		local old = hold_element(world, "element")

		world:rebuild()

		local element = world.element

		expect_names(t, world, element, 2, 3, g.name_y, "rebuilt, before its first frame")
		t.same(left_fields(element), {}, "rebuilt: fields")
		t.same({ node_pushes(world, element) }, { 0, 0 }, "rebuilt: the nodes")
		run(t, world, 1, "rebuilt")
		t.eq(push_now(t, world, element, "rebuilt: "), design_push(world, COMPASS_BOTTOM, g.top_two), "rebuilt: the move")
		run(t, world, 11, "rebuilt")
		expect_names(t, world, element, 2, 3, NAME_Y_UNDER, "rebuilt")
		collectgarbage("collect")
		collectgarbage("collect")
		t.eq(old.element, nil, "the old element kept")
		t.eq(other_records(world), 0, "the old element's record kept")

		-- A group not drawn when the layout goes off: one boss (group 1 under the layout), then two
		-- (group 1 not drawn), then every kind off: group 1 is put back in that update. Then one boss
		-- again, under UIThrottle, drawn first in a frame without an update: vanilla's name and marks.
		world = world_of(t)
		element = world.element

		local first = full_boss(world, 1)
		local health = element._widget_groups[1].health

		world:set_grudge_marks(first, 2)
		run(t, world, 12, "one boss")
		t.eq(health.style.text.offset[2], NAME_Y_UNDER, "one boss: the name")

		local second = full_boss(world, 2)

		run(t, world, 12, "two bosses")
		t.ok(not world:was_drawn(health), "group 1 not drawn")
		t.eq(health.style.text.offset[2], NAME_Y_UNDER, "group 1, not drawn, as the mover left it")
		set_kinds(world, false, false)
		run(t, world, 1, "every kind off")
		t.eq(health.style.text.offset[2], g.name_y, "every kind off: group 1's name")
		expect_single_marks(t, world, element, 3, 0, "every kind off")
		t.same(left_fields(element), {}, "every kind off: fields")

		world.options.throttle = 3

		repeat
			world:frame()
		until world.updated

		world:finish(second)
		world:frame()
		t.eq(world.updated, false, "a frame without an update")
		t.ok(world:was_drawn(health), "group 1 drawn")
		t.eq(health.style.text.offset[2], g.name_y, "group 1 drawn before an update: its name")
		expect_single_marks(t, world, element, 3, 0, "group 1 drawn before an update")
	end },

	-- 8i (8). Planted defects #6 (Literal Blight Marks' icons not moved), #7 (one move of 23 for every
	-- kind of mark: its lines need 28 and 30) and #36 (bars 3-6 under the top bar of 8h's fixed mapping
	-- rather than the ones whose lines span them); with MARK_GAP 10, a hidden icon moved (check_top:
	-- the left top bar's first icon, moved 11 from 0 without lines, took its line's first write at 11
	-- for no write and was drawn at 30, its top 0.7 into the name's ink, for one draw).
	{ "Literal Blight Marks (stand-in): its lines under the names in both hook orders, bars 3-6 below the lines over them, a reload that flips the order", function(t)
		-- 1 and 2 bosses, 0-3 lines, in both orders side by side: the same lines drawn in every frame.
		local worlds = { world_of(t, { lbm = "before" }), world_of(t, { lbm = "after" }) }
		local units = { {}, {} }

		local function each(fn)
			for w = 1, 2 do
				fn(worlds[w], units[w])
			end
		end

		local function step(label, count)
			for f = 1, count do
				for w = 1, 2 do
					run(t, worlds[w], 1, label .. " (" .. worlds[w].options.lbm .. ")")
				end

				t.same(lbm_drawn(worlds[2], worlds[2].element), lbm_drawn(worlds[1], worlds[1].element),
					label .. ", frame " .. f .. ": the lines drawn in both orders")
			end
		end

		local function moves(index, label)
			local dy

			for w = 1, 2 do
				local moved = expect_lbm_moved(t, worlds[w], worlds[w].element, index, label)

				t.ok(dy == nil or moved == dy, label .. ": the same move in both orders")
				dy = moved
			end

			return dy
		end

		each(function(world, u)
			u[1] = full_boss(world, 1)
		end)

		for m = 0, 3 do
			each(function(world, u)
				world:set_grudge_marks(u[1], m)
			end)
			step("one boss, " .. m .. " lines", 6)

			if m > 0 then
				t.eq(moves(1, "one boss, " .. m .. " lines"), 28, "one boss, " .. m .. " lines: the move")
			end
		end

		each(function(world, u)
			u[2] = full_boss(world, 2)
		end)

		for m = 0, 3 do
			each(function(world, u)
				world:set_grudge_marks(u[1], m)
				world:set_grudge_marks(u[2], 3 - m)
			end)
			step("two bosses, " .. m .. " and " .. 3 - m .. " lines", 6)

			if m > 0 then
				t.eq(moves(2, "two bosses, " .. m .. " lines"), 30, "two bosses: the left top bar's move")
			end

			if m < 3 then
				t.eq(moves(3, "two bosses, " .. 3 - m .. " lines"), 30, "two bosses: the right top bar's move")
			end
		end

		-- Long texts: the stand-in shrinks its lines (the left top bar's three), and the move with them.
		each(function(world)
			for name in pairs(BossWorld.LBM_TEXTS) do
				world.lbm_texts[name] = string.rep("x", 120)
			end
		end)
		step("two bosses, long texts", 6)

		local small = moves(2, "two bosses, long texts")

		t.ok(small < 30 and small > 0, "two bosses, long texts: a smaller move " .. small)
		each(function(world, u)
			world:despawn(u[2])
			world:finish(u[2])
			world:set_grudge_marks(u[1], 3)
		end)
		step("one boss, long texts", 6)
		small = moves(1, "one boss, long texts")
		t.ok(small < 28 and small > 0, "one boss, long texts: a smaller move " .. small)

		-- 3, 4 and 6 bosses, in both orders.
		for _, order in ipairs({ "before", "after" }) do
			for _, count in ipairs({ 3, 4, 6 }) do
				lbm_bars_test(t, order, count)
			end
		end

		-- A reload flips "after" to "before" (the new load's hooks after every hook there): the same lines
		-- drawn in every frame across it, each line and icon moved once, bars 3 and 4 where they were.
		-- Only in the first frame after it bars 3 and 4 sit by vanilla's count of marks: the old load's
		-- teardown took the mover's record of the lines away (8i's restore), and the new load reads it
		-- again from that frame's draw on (8i's design: one update late, as when the lines change).
		local world = world_of(t, { lbm = "after", protect = true })
		local element = world.element
		local g = geometry(world)
		local u = {}

		for k = 1, 4 do
			u[k] = full_boss(world, k)
		end

		world:set_grudge_marks(u[1], 2)
		world:set_grudge_marks(u[2], 3)
		run(t, world, 12, "before the reload")
		t.ok(healthbars_before_lbm(world), "Healthbars' hook before the stand-in's")

		local drawn = lbm_drawn(world, element)
		local y3, y4 = world:mapping()[3].group.health.offset[2], world:mapping()[4].group.health.offset[2]

		t.eq(y3, EXTRA_BASE_Y + LBM_BAR_PUSH[3], "bar 3 below the right top bar's three lines")
		t.eq(y4, EXTRA_BASE_Y + LBM_BAR_PUSH[2], "bar 4 below the left top bar's two lines")
		world:reload()
		t.ok(not healthbars_before_lbm(world), "Healthbars' hook after the stand-in's")

		local row_top = extra_row_top(world, world:indicator(world:mapping()[3].group))

		for f = 1, 12 do
			local label = "after the reload, frame " .. f
			local expect3, expect4 = y3, y4

			if f == 1 then
				expect3 = EXTRA_BASE_Y + push_below(vanilla_lowest_ink(g, 3, true), row_top)
				expect4 = EXTRA_BASE_Y + push_below(vanilla_lowest_ink(g, 2, true), row_top)
			end

			run(t, world, 1, "after the reload")
			t.same(lbm_drawn(world, element), drawn, label .. ": the lines drawn")
			expect_lbm_moved(t, world, element, 2, label)
			expect_lbm_moved(t, world, element, 3, label)
			t.eq(world:mapping()[3].group.health.offset[2], expect3, label .. ": bar 3's y")
			t.eq(world:mapping()[4].group.health.offset[2], expect4, label .. ": bar 4's y")
		end
	end },

	-- 8i (9). Planted defects #10 (no snap at the element's first update), #18 (the compass read without
	-- its visibility: no move back while the player is dead) and #26 (the status not refreshed before the
	-- decisions: the first frame, and the frame after a kind is enabled, decide on old flags).
	{ "the Expedition compass: the boss HUD below it from the first frame (58; 73 over a captain; 29 with one row), back up 1 s after it hides", function(t)
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local two = design_push(world, COMPASS_BOTTOM, g.top_two)

		t.eq(two, 58, "two rows")
		full_boss(world, 1)
		run(t, world, 1, "the first frame")
		t.eq(push_now(t, world, element, "the first frame: "), two, "the first frame")
		hold_push(t, world, element, two, 30, "two rows")

		-- The player down: the HUD hides the compass (its _show_compass kept): 1 s, then an ease up over
		-- 0.45 s (27 updates at 60 fps, the oracle's float sums one more).
		world:set_compass(true, false)

		local held, eased = follow_push(t, world, element, two, 0, 200, "the compass hidden")

		t.ok(math.abs(held - 59) <= 1, "the compass hidden: held for " .. held .. " updates")
		t.ok(math.abs(eased - 27) <= 1, "the compass hidden: eased in " .. eased .. " updates")

		-- A captain: its rows lifted, the move 15.5 more.
		world = world_of(t, { compass = true })
		full_boss(world, 1, BossWorld.BREEDS.captain, true)
		run(t, world, 1, "a captain, the first frame")
		t.eq(push_now(t, world, world.element, "a captain: "), design_push(world, COMPASS_BOTTOM, g.top_two + g.lift),
			"a captain")
		t.eq(push_now(t, world, world.element, "a captain: "), 73, "a captain")

		-- A captain whose void shield starts depleted: vanilla draws no Toughness bar, so no lift (test 2),
		-- and the move is the two rows' 58.
		world = world_of(t, { compass = true })
		full_boss(world, 1, BossWorld.BREEDS.captain, true, true)
		run(t, world, 1, "a depleted captain, the first frame")
		t.eq(push_now(t, world, world.element, "a depleted captain: "), two, "a depleted captain")
		hold_push(t, world, world.element, two, 11, "a depleted captain")

		-- One row (no debuff kind): the move from that row; a debuff kind enabled: the rows newly reserved
		-- snap in the next update.
		world = world_of(t, { compass = true })
		set_kinds(world, true, false)
		full_boss(world, 1)
		run(t, world, 1, "one row, the first frame")
		t.eq(push_now(t, world, world.element, "one row: "), design_push(world, COMPASS_BOTTOM, g.top_one), "one row")
		t.eq(push_now(t, world, world.element, "one row: "), 29, "one row")
		run(t, world, 11, "one row")
		set_kinds(world, true, true)
		run(t, world, 1, "a debuff kind enabled")
		t.eq(push_now(t, world, world.element, "a debuff kind enabled: "), two, "a debuff kind enabled: the next frame")
	end },

	-- 8i (9b), after the in-game run (FT-25 (5), LC-13: after a rescue the new HUD's boss HUD started at
	-- its place and eased down over the compass). A new HUD's compass has no _show_compass before its
	-- first update, which can come after the boss element's in the same frame. Planted defects: the
	-- fallback removed (the first frame at 0, then an ease down), the fallback without the visibility
	-- check (a move while the player is dead), the fallback also for a compass that decided it hides;
	-- and a fallback decided once and kept for every later new HUD (the navigation is switched on and
	-- off within a mission, game_mode_expedition.lua:1139-1140, 1573-1574, 1645-1646), so each world
	-- makes a second new HUD with the navigation the other way.
	{ "a new HUD's compass before its first update: the boss HUD in place from the new HUD's first frame", function(t)
		local world = world_of(t, { compass = true })
		local g = geometry(world)
		local two = design_push(world, COMPASS_BOTTOM, g.top_two)

		full_boss(world, 1)
		run(t, world, 30, "the old own HUD")
		t.eq(push_now(t, world, world.element, "the old own HUD: "), two, "the old own HUD")

		-- The rescue: a new own HUD, whose compass has not decided in that HUD's first frame.
		world:new_own_hud()
		t.eq(world.compass._show_compass, nil, "the new compass before its first update")
		run(t, world, 1, "the new HUD's first frame")
		t.eq(push_now(t, world, world.element, "the new HUD's first frame: "), two,
			"the new HUD's first frame: in place at once")
		world:compass_update()
		hold_push(t, world, world.element, two, 30, "after the compass's first update")

		-- The navigation off, then another new HUD: its compass will hide, so it moves nothing.
		world:set_navigation_active(false)
		world:compass_update()
		run(t, world, 200, "the navigation off")
		t.eq(push_now(t, world, world.element, "the navigation off: "), 0, "the navigation off: back at its place")
		world:new_own_hud()
		t.eq(world.compass._show_compass, nil, "the second new compass before its first update")
		run(t, world, 1, "the second new HUD's first frame")
		t.eq(push_now(t, world, world.element, "the second new HUD: "), 0, "the second new HUD moves nothing")
		world:compass_update()
		hold_push(t, world, world.element, 0, 30, "the second new HUD: after the compass's first update")

		-- In the safe zone the navigation is off: the new compass will hide, so a new HUD moves nothing.
		world = world_of(t, { compass = true })
		full_boss(world, 1)
		run(t, world, 5, "the safe zone: before")
		world:set_navigation_active(false)
		world:compass_update()
		run(t, world, 200, "the safe zone: the compass hidden")
		t.eq(push_now(t, world, world.element, "the safe zone: "), 0, "the safe zone: back at its place")
		world:new_own_hud()
		run(t, world, 1, "the safe zone: the new HUD's first frame")
		t.eq(push_now(t, world, world.element, "the safe zone, new HUD: "), 0, "the safe zone: a new HUD moves nothing")
		world:compass_update()
		hold_push(t, world, world.element, 0, 30, "the safe zone: after the compass's first update")

		-- The navigation on again, then another new HUD: its compass will show, so it is in place at once.
		world:set_navigation_active(true)
		world:compass_update()
		run(t, world, 200, "the navigation on again")
		t.eq(push_now(t, world, world.element, "the navigation on again: "), two, "the navigation on again: moved")
		world:new_own_hud()
		t.eq(world.compass._show_compass, nil, "the safe zone's second new compass before its first update")
		run(t, world, 1, "the navigation on, the second new HUD's first frame")
		t.eq(push_now(t, world, world.element, "the navigation on, second new HUD: "), two,
			"the navigation on: the second new HUD in place at once")
		world:compass_update()
		hold_push(t, world, world.element, two, 30, "the navigation on: after the compass's first update")

		-- A new HUD while the player is dead: the compass not visible, so no move with the navigation on.
		world = world_of(t, { compass = true })
		full_boss(world, 1)
		run(t, world, 5, "dead: before")
		world:new_own_hud()
		world.hud._currently_visible_elements[BossWorld.COMPASS] = false
		run(t, world, 1, "dead: the new HUD's first frame")
		t.eq(push_now(t, world, world.element, "dead: "), 0, "dead: no move for a compass the HUD hides")

		-- A compass that decided it hides keeps that, also while the navigation is on.
		world = world_of(t, { compass = true })
		world:set_compass(false)
		full_boss(world, 1)
		run(t, world, 1, "a hidden compass")
		t.eq(push_now(t, world, world.element, "a hidden compass: "), 0, "a hidden compass's own decision wins")
	end },

	-- 8i (10). Planted defects #9 (no fall delay), #28 (a snap instead of an ease), #29 (the wait not
	-- started again when the need is back, when steady or within an ease), #30 (EASE_DOWN and EASE_UP
	-- swapped) and #31 (a rise below the applied move eased over EASE_DOWN); also the progress bar's
	-- bottom taking the place of the compass's lower one.
	{ "the objective progress bar: down over 0.2 s, back up 1 s after it closes over 0.45 s, flickers that never move it", function(t)
		local world = world_of(t, { progress = true })
		local element = world.element
		local g = geometry(world)
		local open = design_push(world, PROGRESS_BOTTOM, g.top_two)

		t.eq(open, 30, "the progress bar's move")
		full_boss(world, 1)
		hold_push(t, world, element, 0, 30, "mid-fight")

		-- Opened: an ease down over 0.2 s (12 updates at 60 fps; the oracle's float sums one more).
		world:set_progress(true)

		local held, eased = follow_push(t, world, element, 0, open, 60, "opened")

		t.eq(held, 0, "opened: at once")
		t.ok(math.abs(eased - 12) <= 1, "opened: eased in " .. eased .. " updates")
		hold_push(t, world, element, open, 30, "open")

		-- Closed: 1 s at the move, then an ease up over 0.45 s.
		world:set_progress(false)
		held, eased = follow_push(t, world, element, open, 0, 200, "closed")
		t.ok(math.abs(held - 59) <= 1, "closed: held for " .. held .. " updates")
		t.ok(math.abs(eased - 27) <= 1, "closed: eased in " .. eased .. " updates")

		world:set_progress(true)
		run(t, world, 30, "open again")

		-- Closed for 0.5 s and open again: never moved. Closed 0.5 s, open 0.1 s, closed 0.5 s: never
		-- moved either (the wait starts again whenever the need is back).
		for _, steps in ipairs({ { 30 }, { 30, 6, 30 } }) do
			for i, count in ipairs(steps) do
				world:set_progress(i % 2 == 0)
				hold_push(t, world, element, open, count, "a flicker of " .. #steps .. ", step " .. i)
			end

			world:set_progress(true)
			hold_push(t, world, element, open, 90, "after a flicker of " .. #steps)
		end

		-- Closed for 4 updates inside the ease down and open again before it ends, then closed once it is
		-- done: the full 1 s from that close, as the wait starts again when the need is back in an ease too.
		world:set_progress(false)
		follow_push(t, world, element, open, 0, 200, "closed before the ease")
		world:set_progress(true)
		run(t, world, 3, "opened, the ease begun")
		world:set_progress(false)
		run(t, world, 4, "closed in the ease")
		world:set_progress(true)

		for f = 1, 20 do
			run(t, world, 1, "open again in the ease")

			if push_now(t, world, element, "open again in the ease: ") == open then
				break
			end
		end

		t.eq(push_now(t, world, element, "the ease done: "), open, "the ease done")
		world:set_progress(false)
		held, eased = follow_push(t, world, element, open, 0, 200, "closed after the ease")
		t.ok(math.abs(held - 59) <= 1, "closed after the ease: held for " .. held .. " updates")
		t.ok(math.abs(eased - 27) <= 1, "closed after the ease: eased in " .. eased .. " updates")

		-- Open again while the move falls from the compass's: from about 40 to 30, above the falling
		-- target 0 but up, so over 0.45 s.
		world = world_of(t, { progress = true, compass = true })
		element = world.element
		full_boss(world, 1)
		run(t, world, 12, "the compass")

		-- Opened under the compass for 2 s, longer than a fall's wait and ease: the lowest bottom, the
		-- compass's, keeps its move.
		local compass = design_push(world, COMPASS_BOTTOM, g.top_two)

		world:set_progress(true)
		hold_push(t, world, element, compass, 120, "the compass and the progress bar")
		world:set_progress(false)
		hold_push(t, world, element, compass, 6, "the compass, the progress bar closed")
		world:set_compass(false)

		local push

		for f = 1, 200 do
			run(t, world, 1, "falling")
			push = push_now(t, world, element, "falling: ")

			if push <= 40 then
				break
			end
		end

		t.ok(push <= 40 and push > open, "falling: at " .. push)
		world:set_progress(true)
		held, eased = follow_push(t, world, element, push, open, 60, "open while falling")
		t.eq(held, 0, "open while falling: at once")
		t.ok(math.abs(eased - 27) <= 1, "open while falling: eased in " .. eased .. " updates")
	end },

	-- 8i (11). Planted defects #17 (the banner's bottom without the scale conversion: one move at every
	-- HUD scale; or without RESOLUTION_LOOKUP.scale: a smaller move at 1440p) and #35 (the banner read
	-- through its visibility: the HUD moving up while the communication wheel is held).
	{ "spectating: the boss HUD below the rescue banner at HUD 100 / 75 / 50 % (41 / 63 / 106), not moved by the communication wheel; its record goes with the HUD; the same moves at 1440p", function(t)
		local world = world_of(t, { spectator = true })
		local g = geometry(world)

		full_boss(world, 1)

		-- In a function of its own, so that no register of the test keeps the spectator element.
		local function banner()
			for _, step in ipairs({ { 1, 41 }, { 0.75, 63 }, { 0.5, 106 } }) do
				local scale = step[1]
				local push = design_push(world, BANNER_BOTTOM * world.G.RESOLUTION_LOOKUP.scale /
					(world.G.RESOLUTION_LOOKUP.scale * scale), g.top_two)

				world:set_hud_scale(scale)
				t.eq(push, step[2], "HUD " .. scale .. ": the oracle")
				run(t, world, 30, "HUD " .. scale)
				t.eq(push_now(t, world, world.spectator, "HUD " .. scale .. ": "), push, "HUD " .. scale .. ": spectating")
				t.eq(push_now(t, world, world.element, "HUD " .. scale .. ": "), 0, "HUD " .. scale .. ": the own HUD")
			end

			-- The communication wheel hides the banner, not the boss bars: no move for 2 s.
			world:set_banner_visible(false)

			for f = 1, 120 do
				run(t, world, 1, "the wheel")
				t.eq(push_now(t, world, world.spectator, "the wheel: "), 106, "the wheel, frame " .. f)
			end

			world:set_banner_visible(true)
			t.ok(world.mod._boss_push_records[world.spectator], "the spectator element's record")
		end

		banner()

		local held = hold_element(world, "spectator")

		world:destroy_spectator()
		run(t, world, 3, "destroyed")
		collectgarbage("collect")
		collectgarbage("collect")
		t.eq(held.element, nil, "the destroyed spectator element kept")
		t.eq(other_records(world), 0, "its record kept")

		-- At 1440p (RESOLUTION_LOOKUP.scale 4/3, which the render scale carries too): the banner ends where
		-- it does at 1080p in the boss element's units, so the moves are the same. Catches the banner's
		-- bottom divided by the render scale alone, without RESOLUTION_LOOKUP.scale (25 at HUD 100 %).
		world = world_of(t, { spectator = true })

		local lookup = world.G.RESOLUTION_LOOKUP

		lookup.scale, lookup.width, lookup.height = 4 / 3, 2560, 1440
		full_boss(world, 1)

		for _, step in ipairs({ { 1, 41 }, { 0.5, 106 } }) do
			local scale = step[1]

			world:set_hud_scale(scale)
			t.eq(design_push(world, BANNER_BOTTOM * lookup.scale / (lookup.scale * scale), g.top_two), step[2],
				"1440p, HUD " .. scale .. ": the oracle")
			run(t, world, 30, "1440p, HUD " .. scale)
			t.eq(push_now(t, world, world.spectator, "1440p, HUD " .. scale .. ": "), step[2],
				"1440p, HUD " .. scale .. ": spectating")
			t.eq(push_now(t, world, world.element, "1440p, HUD " .. scale .. ": "), 0, "1440p, HUD " .. scale .. ": the own HUD")
		end
	end },

	-- 8i (12). Planted defects #32 (the snap rule without the update's dt: every gap of a 3 fps
	-- UIThrottle snaps), #33 (no snap when rows are newly reserved: a captain joining eases), f2 (rows
	-- newly reserved snap a shrinking push) and f3 (UIThrottle's bypass taken for missed updates).
	{ "snaps and eases: hidden HUDs snap, UIThrottle's gaps never do (nor its bypass), rows newly reserved snap a growing push, the indicators on snap, direct calls", function(t)
		-- (a) The element hidden (the Tab overlay) for 0.3 s and for 0.1 s while the need changes: the
		-- first update after it snaps.
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local two = design_push(world, COMPASS_BOTTOM, g.top_two)

		full_boss(world, 1)
		run(t, world, 12, "the compass")
		world:set_compass(false)
		world:frames(18, nil, { hidden = { element } })
		run(t, world, 1, "shown after 0.3 s")
		t.eq(push_now(t, world, element), 0, "shown after 0.3 s hidden: snapped")
		world:set_compass(true)
		world:frames(6, nil, { hidden = { element } })
		run(t, world, 1, "shown after 0.1 s")
		t.eq(push_now(t, world, element), two, "shown after 0.1 s hidden: snapped")

		-- (b) UIThrottle at 20 updates a second (every 3rd frame, the dt summed): an ease down in 0.2 s,
		-- the fall after 1 s over 0.45 s.
		world = world_of(t, { compass = true, throttle = 3 })
		element = world.element
		world:set_compass(false)
		full_boss(world, 1)
		world:frames(3)
		run(t, world, 12, "throttle 3")
		world:set_compass(true)

		local held, eased = follow_push(t, world, element, 0, two, 60, "throttle 3, the compass")

		t.eq(held, 0, "throttle 3: at once")
		t.ok(math.abs(eased - 4) <= 1, "throttle 3: eased in " .. eased .. " updates (0.2 s)")
		world:set_compass(false)
		held, eased = follow_push(t, world, element, two, 0, 300, "throttle 3, hidden")
		t.ok(math.abs(held - 19) <= 1, "throttle 3, hidden: held for " .. held .. " updates (1 s)")
		t.ok(math.abs(eased - 9) <= 1, "throttle 3, hidden: eased in " .. eased .. " updates (0.45 s)")

		-- At 3 updates a second (every 20th frame, 1/3 s apart): the compass hidden still waits 1 s and
		-- eases over two updates.
		world = world_of(t, { compass = true, throttle = 20 })
		element = world.element
		full_boss(world, 1)
		world:frames(20)
		run(t, world, 40, "throttle 20")
		t.eq(push_now(t, world, element), two, "throttle 20")
		world:set_compass(false)
		held, eased = follow_push(t, world, element, two, 0, 200, "throttle 20, hidden")
		t.ok(held >= 2, "throttle 20, hidden: held for " .. held .. " updates")
		t.eq(eased, 2, "throttle 20, hidden: eased over two updates")

		-- The compass flickering at 3 updates a second: hidden 0.5 s (at most two updates see it), shown
		-- 0.35 s (one update at least sees it): never moved.
		world:set_compass(true)
		run(t, world, 40, "throttle 20, shown")

		for cycle = 1, 8 do
			world:set_compass(false)
			hold_push(t, world, element, two, 30, "throttle 20, flicker " .. cycle .. ", hidden")
			world:set_compass(true)
			hold_push(t, world, element, two, 21, "throttle 20, flicker " .. cycle .. ", shown")
		end

		-- (c) A captain joins under the compass: its lifted rows snap in that update; gone, the move falls
		-- after 1 s over 0.45 s.
		world = world_of(t, { compass = true })
		element = world.element
		full_boss(world, 1)
		run(t, world, 12, "one boss")

		local captain = full_boss(world, 2, BossWorld.BREEDS.captain, true)
		local lifted = design_push(world, COMPASS_BOTTOM, g.top_two + g.lift)

		held, eased = follow_push(t, world, element, two, lifted, 30, "a captain joins")
		t.eq(held, 0, "a captain joins: at once")
		t.eq(eased, 1, "a captain joins: snapped")
		run(t, world, 12, "with the captain")
		world:despawn(captain)
		world:finish(captain)
		held, eased = follow_push(t, world, element, lifted, two, 200, "the captain gone")
		t.ok(math.abs(held - 59) <= 1, "the captain gone: held for " .. held .. " updates")
		t.ok(math.abs(eased - 27) <= 1, "the captain gone: eased in " .. eased .. " updates")

		-- (d) The indicators on under the compass: the rows newly reserved snap.
		world:set("show_vanilla_boss_bar_indicators", false)
		t.eq(push_now(t, world, element), 0, "the indicators off: at once")
		hold_push(t, world, element, 0, 12, "the indicators off")
		world:set("show_vanilla_boss_bar_indicators", true)
		held, eased = follow_push(t, world, element, 0, two, 30, "the indicators on")
		t.eq(held, 0, "the indicators on: at once")
		t.eq(eased, 1, "the indicators on: snapped")

		-- (e) Direct calls of the handler without a time (and without render settings): a snap, no error.
		local handler = world:handler("update")

		world:set_compass(false)
		handler(element, 1 / 60, nil, world.ui_renderer, world.render_settings)
		t.eq(push_now(t, world, element), 0, "a direct call without a time: snapped")
		world:set_compass(true)
		handler(element, 1 / 60)
		t.eq(push_now(t, world, element), two, "a direct call without a time or render settings: snapped")

		-- (f) Rows newly reserved while the push shrinks (the compass gone): a captain joining while the
		-- fall waits, or during the ease up, neither snaps nor starts the wait again; the move goes on
		-- (planted defect f2: the snap whatever the push). 59 + 27 updates from the compass hiding to 0.
		for _, case in ipairs({ { "during the wait", 12 }, { "during the ease", 70 } }) do
			local label = "a captain joins " .. case[1]

			world = world_of(t, { compass = true })
			element = world.element
			full_boss(world, 1)
			run(t, world, 12, label .. ": one boss")
			world:set_compass(false)
			run(t, world, case[2], label .. ": the compass gone")

			local before = push_now(t, world, element)

			full_boss(world, 2, BossWorld.BREEDS.captain, true)
			run(t, world, 1, label)

			local now = push_now(t, world, element, label .. ": ")

			if case[2] < 59 then
				t.eq(now, two, label .. ": still waiting")
			else
				t.ok(now > 0 and now < before and before < two,
					string.format("%s: easing on, %s after %s", label, now, before))
			end

			held, eased = follow_push(t, world, element, now, 0, 200, label)
			t.ok(math.abs(case[2] + 1 + held + eased - (59 + 27)) <= 2,
				string.format("%s: at 0 after %d updates", label, case[2] + 1 + held + eased))
		end

		-- (g) UIThrottle at 10 updates a second (every 6th frame) and its bypass (chat, the cursor, a view):
		-- a bypass update gets the frame's dt alone and the dt summed since the last update is dropped
		-- (pacing_reset, UIThrottle.lua:66-69, 234-237); its timer's fps is false then. A bypass that
		-- starts 4 frames after an update, while the fall waits and again during the ease up: the wait
		-- still ends about 1 s after the compass hid, and the ease goes on; the move never jumps (planted
		-- defect f3: the dropped time taken for missed updates, a snap).
		world = world_of(t, { compass = true, throttle = 6 })
		element = world.element
		full_boss(world, 1)
		world:frames(6)
		run(t, world, 30, "throttle 6")
		t.eq(push_now(t, world, element), two, "throttle 6")

		while world.frame_index % 6 ~= 0 do
			run(t, world, 1, "throttle 6")
		end

		world:set_compass(false)

		local hid_at, last = world.now, two

		local function step(label)
			run(t, world, 1, label)

			local now = push_now(t, world, element, label .. ": ")

			t.ok(math.abs(now - last) < 20, string.format("%s: moved from %s to %s in one frame", label, last, now))
			last = now

			return now
		end

		for f = 1, 16 do
			step("throttle 6, the compass gone, " .. f)
		end

		world:set_throttle_bypass(true)

		for f = 1, 30 do
			t.eq(step("the bypass while the fall waits, " .. f), two, "the bypass while the fall waits, " .. f)
		end

		world:set_throttle_bypass(false)

		local moved_at

		for f = 1, 60 do
			if step("after the bypass, " .. f) < two then
				moved_at = world.now

				break
			end
		end

		t.ok(moved_at and moved_at - hid_at > 0.95 and moved_at - hid_at < 1.15,
			"the fall starts about 1 s after the compass hid: " .. tostring(moved_at and moved_at - hid_at))

		for f = 1, 4 do
			step("the ease, " .. f)
		end

		t.eq(world.frame_index % 6, 4, "4 frames after an update")
		world:set_throttle_bypass(true)

		local first = step("the bypass during the ease")

		t.ok(first > 0 and first < two, "the bypass during the ease: easing on at " .. first)

		for f = 1, 40 do
			if step("the bypass during the ease, " .. f) == 0 then
				break
			end
		end

		t.eq(last, 0, "the bypass during the ease: at 0")
		world:set_throttle_bypass(false)
		run(t, world, 12, "the bypass over")
	end },

	-- 8i (13). Planted defects #24 (no guard on the nodes: another mod's value written over) and #34 (a
	-- mismatch that blocks without taking Healthbars' own move off).
	{ "another mod's write to the boss HUD's nodes: Healthbars never writes them again, after taking its own move off", function(t)
		local function nodes(world)
			local element = world.element

			return world:node(element, "health_bar").position, world:node(element, "extra_anchor_center").position
		end

		local function blocked(world)
			return world.mod._boss_push_records[world.element].blocked
		end

		local function info_lines(world)
			local count = 0

			for _, call in ipairs(world.env.calls) do
				if call.kind == "info" and tostring(call.args[1]):find("Another mod moves the boss health bars", 1, true) then
					count = count + 1
				end
			end

			return count
		end

		-- (a) Before any move: health_bar's y set to 7. The compass then: no write, no recompute; the
		-- restores leave it.
		local world = world_of(t, { compass = true })
		local definition = world.definitions.scenegraph_definition
		local hp, ep = nodes(world)

		world:set_compass(false)
		full_boss(world, 1)
		run(t, world, 12, "no move")
		hp[2] = 7

		local recomputes = world.scenegraph_updates

		world:set_compass(true)

		for f = 1, 30 do
			world:frame()
			check_bars(t, world, nil, "the compass, frame " .. f .. ": ")
			check_top(t, world, world.element, "the compass, frame " .. f .. ": ")
			t.eq(hp[2], 7, "the compass, frame " .. f .. ": health_bar")
			t.eq(ep[2], definition.extra_anchor_center.position[2], "the compass, frame " .. f .. ": extra_anchor_center")
		end

		t.eq(world.scenegraph_updates, recomputes, "no recompute")
		t.eq(blocked(world), true, "blocked")
		t.eq(info_lines(world), 1, "one info line")
		world:set("show_vanilla_boss_bar_indicators", false)
		world:set("show_vanilla_boss_bar_indicators", true)
		world:frames(12)
		world:disable()
		t.eq(hp[2], 7, "after the restores: health_bar")
		t.eq(ep[2], definition.extra_anchor_center.position[2], "after the restores: extra_anchor_center")

		-- (b) After the move (58): both nodes 5 lower by another mod. At the next change (a captain's rows
		-- reserved: a snap), and separately at disable, Healthbars takes its 58 off: each node at its
		-- definition + 5, and blocked.
		for _, next_change in ipairs({ "a captain joins", "disabled" }) do
			world = world_of(t, { compass = true })
			hp, ep = nodes(world)
			full_boss(world, 1)
			run(t, world, 12, next_change .. ", the compass")
			t.eq(hp[2], definition.health_bar.position[2] + 58, next_change .. ": moved")
			hp[2], ep[2] = hp[2] + 5, ep[2] + 5

			if next_change == "disabled" then
				world:disable()
			else
				full_boss(world, 2, BossWorld.BREEDS.captain, true)
				world:frame()
			end

			t.eq(hp[2], definition.health_bar.position[2] + 5, next_change .. ": health_bar")
			t.eq(ep[2], definition.extra_anchor_center.position[2] + 5, next_change .. ": extra_anchor_center")
			t.eq(blocked(world), true, next_change .. ": blocked")
			t.eq(info_lines(world), 1, next_change .. ": one info line")

			if next_change == "disabled" then
				world:enable()
			end

			for f = 1, 30 do
				world:set_compass(f % 10 < 5)
				world:frame()
				t.eq(hp[2], definition.health_bar.position[2] + 5, next_change .. ", frame " .. f .. ": health_bar")
				t.eq(ep[2], definition.extra_anchor_center.position[2] + 5, next_change .. ", frame " .. f .. ": extra")
			end
		end
	end },

	-- 8i (14). Planted defect #23 (no cap).
	{ "the cap: the boss HUD moves 128 at most (the rescue banner at HUD 40 % over a captain)", function(t)
		local world = world_of(t, { spectator = true })
		local g = geometry(world)
		local uncapped = math.ceil(BANNER_BOTTOM / 0.4 + OCCUPANT_GAP - (g.center + g.top_two + g.lift))

		t.eq(uncapped, 154, "the need")
		t.eq(PUSH_CAP, 128, "the cap")
		world:set_hud_scale(0.4)
		full_boss(world, 1, BossWorld.BREEDS.captain, true)
		run(t, world, 12, "HUD 40 %")
		t.eq(push_now(t, world, world.spectator, "HUD 40 %: "), PUSH_CAP, "HUD 40 %")
	end },

	-- 8i (15). Planted defects #13 (a recompute in every update) and #22 (the reserved rows from the
	-- boss's effects rather than the settings).
	{ "the reserved rows come from the settings: effects coming and going for 5 s move nothing", function(t)
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local unit = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local fake = world:fake(unit)

		world:add_buff(unit, "bleed", 1)
		world:start(unit)
		run(t, world, 12, "a Bleed")

		local push = design_push(world, COMPASS_BOTTOM, g.top_two)
		local recomputes = world.scenegraph_updates

		t.eq(push_now(t, world, element, "a Bleed: "), push, "a Bleed")

		-- Every 0.5 s another set: nothing, a debuff alone, a DoT and a debuff, a DoT alone.
		for f = 1, 300 do
			local phase = f % 120

			if phase == 30 then
				fake:remove("bleed", 10)
			elseif phase == 60 then
				world:add_buff(unit, "increase_damage_taken", 1)
			elseif phase == 90 then
				world:add_buff(unit, "bleed", 2)
			elseif phase == 0 then
				fake:remove("increase_damage_taken", 10)
			end

			run_unsettled(t, world, 1, "effects " .. f)
			t.eq(push_now(t, world, element, "effects: "), push, "effects, frame " .. f)
		end

		t.eq(world.scenegraph_updates, recomputes, "no recompute in 5 s")
	end },

	-- 8i (16). Planted defect #19 (the record's references to HUD elements strong). The planted copy
	-- runs here too: the record then keeps the destroyed spectator HUD's element.
	{ "a destroyed spectator HUD goes with its stand-ins: the record holds them weakly", function(t)
		local kept, records = spectator_garbage(t, false)

		t.eq(kept, false, "the destroyed spectator element kept")
		t.eq(records, 0, "its record kept")

		kept, records = spectator_garbage(t, true)
		t.eq(kept, true, "with strong values the cycle keeps the element (the test can fail)")
		t.eq(records, 1, "with strong values the record stays")
	end },

	-- 8i (17). Planted defect #27 (the moved flag set after the writes: a mover that fails after its
	-- first write leaves a mark moved that no restore finds).
	{ "a mover that fails: caught in the draw, one warning, the top bars in the fallback with their marks back", function(t)
		-- (a) A mover that throws: no error out of the draw; the next update puts both top bars back.
		local world = world_of(t)
		local element = world.element
		local g = geometry(world)
		local u = { full_boss(world, 1), full_boss(world, 2) }

		-- The count of warnings so far, and the last one as DMF writes it (its format and arguments).
		local function warnings()
			local count, text = 0, nil

			for _, call in ipairs(world.env.calls) do
				if call.kind == "warning" then
					count = count + 1
					text = string.format(unpack(call.args))
				end
			end

			return count, text
		end

		world:set_grudge_marks(u[1], 2)
		world:set_grudge_marks(u[2], 3)
		run(t, world, 12, "under the bars")
		expect_names(t, world, element, 2, 3, NAME_Y_UNDER, "under the bars")

		local before = warnings()

		world:plant_thrower("planted mover error")
		world:frame()
		t.eq(world:mover(), nil, "the mover taken away by the trampoline")
		t.eq(world:boss_marks().failed, true, "the failure recorded")
		run(t, world, 30, "after the failure")
		expect_names(t, world, element, 2, 3, g.name_y, "after the failure")
		expect_double_marks(t, world, element, 2, 2, 0, "after the failure")
		expect_double_marks(t, world, element, 3, 3, 0, "after the failure")
		t.same(left_fields(element), {}, "after the failure: fields")

		local count, text = warnings()

		t.eq(count, before + 1, "one warning")
		t.ok(text and text:find("(planted mover error)", 1, true), "the warning names the error: " .. tostring(text))
		t.eq(world:boss_marks().error, "planted mover error", "the error kept")
		world:reload()
		t.eq(world:boss_marks().failed, nil, "a new load: no failure")
		t.eq(world:boss_marks().error, nil, "a new load: no error")

		-- (b) A throw after the first write: the single bar's second mark style holds no number, so the
		-- mover moves the name and mark 1, then raises. The next update, or the teardown, puts all back.
		for _, after in ipairs({ "the next update", "the teardown" }) do
			world = world_of(t)
			element = world.element

			local unit = full_boss(world, 1)
			local health = element._widget_groups[1].health
			local single = world.definitions.single_target_widget_definitions.health.style

			world:set_grudge_marks(unit, 1)
			health.style.grudge_mark_2.offset[2] = "not a number"
			world:note_mover_failure()
			world:frame()
			t.eq(world:boss_marks().failed, true, after .. ": the failure recorded")
			t.ok(tostring(world:boss_marks().error):find("arithmetic", 1, true),
				after .. ": the error kept: " .. tostring(world:boss_marks().error))
			t.eq(health.style.text.offset[2], NAME_Y_UNDER, after .. ": the name moved before the throw")
			t.eq(health.style.grudge_mark_1.offset[2], single.grudge_mark_1.offset[2] + single_marks_dy(world),
				after .. ": mark 1 moved before the throw")

			if after == "the teardown" then
				world:disable()
			else
				world:frame()
			end

			t.eq(health.style.grudge_mark_1.offset[2], single.grudge_mark_1.offset[2], after .. ": mark 1 back")
			t.eq(health.style.text.offset[2], g.name_y, after .. ": the name back")
			t.same(left_fields(element), {}, after .. ": fields")
		end
	end },

	-- 8i (18). No planted defect of the list targets it: it pins that the layout needs the change function
	-- on each health widget's own name pass (marks_movable), not only in the definitions.
	{ "a mid-mission upgrade: an element made without the change function stays in the fallback until the HUD is rebuilt", function(t)
		local world = world_of(t, { mark_mover = false })
		local g = geometry(world)

		full_boss(world, 1)
		full_boss(world, 2)
		run(t, world, 12, "the older version's element")
		expect_names(t, world, world.element, 2, 3, g.name_y, "the older version's element")

		-- The new version loaded (a reload whose hook_require installs the change function).
		world:set_mark_mover(true)
		world:reload()

		local trampoline = world:boss_marks().trampoline

		for _, key in ipairs({ "single_target_widget_definitions", "left_double_target_widget_definitions",
			"right_double_target_widget_definitions" }) do
			for _, p in ipairs(world.definitions[key].health.passes) do
				if p.style_id == "text" then
					t.eq(p.change_function, trampoline, "the change function in " .. key)
				end
			end
		end

		run(t, world, 30, "reloaded")
		expect_names(t, world, world.element, 2, 3, g.name_y, "reloaded")
		t.same(left_fields(world.element), {}, "reloaded: fields")

		world:rebuild()
		run(t, world, 12, "rebuilt")
		expect_names(t, world, world.element, 2, 3, NAME_Y_UNDER, "rebuilt")
	end },

	-- 8i (19). Planted defects #39 (the name written only in the update hook: frames without an update
	-- show the writer's -48) and #40 (the marks' clearance not scaled by the name's font size).
	{ "a writer of the name in every HudElementBase.update (HUDTweaker) under UIThrottle: the name stays under, a foreign y wins, its font size moves the marks", function(t)
		local world = world_of(t, { throttle = 3 })
		local element = world.element
		local g = geometry(world)
		local u = { steady_boss(world, 1), steady_boss(world, 2) }
		local write_y, write_font = g.name_y, nil

		world:set_grudge_marks(u[1], 3)
		world:set_grudge_marks(u[2], 3)
		-- A user's saved tweak written on every call, also on UIThrottle's frames without an update
		-- (HUDTweaker.lua:34-58): the top bars' name y, and later its font size.
		world:base_update_hook(function(self)
			if self == world.element then
				for index = 2, 3 do
					world:plant_name_y(self, index, write_y)

					if write_font then
						self._widget_groups[index].health.style.text.font_size = write_font
					end
				end
			end
		end)
		world:frames(3)

		local function frames(count, label, name_y, dy)
			for f = 1, count do
				world:frame()
				check_top(t, world, element, label .. ", frame " .. f .. ": ")
				expect_names(t, world, element, 2, 3, name_y, label .. ", frame " .. f)

				for index = 2, 3 do
					expect_double_marks(t, world, element, index, 3, dy, label .. ", frame " .. f)
				end

				if f % 10 == 0 then
					check_frame(t, world, element, label .. ", frame " .. f .. ": ")
				end
			end
		end

		-- Switched right before an update, as a test changes what the writer writes between frames.
		local function before_update()
			while (world.frame_index + 1) % 3 ~= 0 do
				world:frame()
			end
		end

		frames(60, "the writer at -48", NAME_Y_UNDER, double_marks_dy(world))
		before_update()
		write_y = -40
		frames(60, "the writer at -40", -40, 0)
		before_update()
		write_y, write_font = g.name_y, 26

		local dy = double_marks_dy(world, 26)

		t.eq(dy, 25, "the move at font 26")
		frames(60, "the writer at -48, font 26", NAME_Y_UNDER, dy)
	end },

	-- 8i (20). Planted defect #41 (the scenegraph module required only where a move is set: a new load
	-- whose first move action is a restore indexes nil).
	{ "a new load whose first action is a restore: the old load's move taken off, without an error", function(t)
		local world = world_of(t, { compass = true })
		local element = world.element
		local g = geometry(world)
		local pushed = design_push(world, COMPASS_BOTTOM, g.top_two)

		full_boss(world, 1)
		run(t, world, 12, "the compass")
		t.eq(push_now(t, world, element), pushed, "the compass")

		-- A reload whose teardown misses the element (neither the HUD nor the tracked element holds it):
		-- the move stays, its record with it.
		world.hud._elements.HudElementBossHealth = nil
		world.mod._boss_health_element = nil
		world:reload()
		world.hud._elements.HudElementBossHealth = element
		t.eq(push_now(t, world, element), pushed, "reloaded: the old load's move kept")
		t.eq(world.mod._boss_push_records[element].applied, pushed, "reloaded: its record")

		-- The new load's first action: disable, before any frame.
		local recomputes = world.scenegraph_updates

		world:disable()
		t.eq(push_now(t, world, element), 0, "disabled: the move taken off")
		t.eq(world.scenegraph_updates, recomputes + 1, "disabled: one recompute")
		expect_names(t, world, element, 1, 1, g.name_y, "disabled")
		expect_single_marks(t, world, element, 3, 0, "disabled")
		t.same(left_fields(element), {}, "disabled: fields")
		world:enable()
		run(t, world, 12, "enabled")
		t.eq(push_now(t, world, element), pushed, "enabled")
	end },

	-- 8i, after review. The in-game harness (tests/Healthbars/bench/hb_bench.lua, boss_dump) reads
	-- Healthbars' record of the move and its fields on the widgets by name; test_bench gives it hand-made
	-- ones. Here it reads a real element's, and every value is checked against the design, not against
	-- Healthbars' fields, so a field Healthbars renames fails here (planted defects f7).
	{ "the in-game harness's boss_dump reads Healthbars' own record and fields: the move, the names and marks, Literal Blight Marks' lines", function(t)
		-- The harness run as LuaExec runs it, in the world's globals, with stand-ins for what it reads
		-- at its load (LuaExec's persistent table, the clock) and an encoder that keeps the table.
		local function dump_of(world)
			local persistent = {}
			local G = setmetatable({
				get_mod = function(name)
					if name == "LuaExec" then
						return { persistent_table = function(_, table_name)
							persistent[table_name] = persistent[table_name] or {}

							return persistent[table_name]
						end }
					elseif name == "Healthbars" then
						return world.mod
					end
				end,
				Application = {
					query_performance_counter = function()
						return 0
					end,
					time_since_query = function()
						return 0
					end,
				},
				cjson = {
					encode = function(value)
						return value
					end,
				},
			}, { __index = world.G })
			local chunk = assert(loadfile(t.root .. "tests/Healthbars/bench/hb_bench.lua"))

			G._G = G
			setfenv(chunk, G)

			return chunk({ op = "boss_dump" })
		end

		local function mark_of(entry, id)
			for _, mark in ipairs(entry.marks or {}) do
				if mark.id == id then
					return mark
				end
			end
		end

		-- Three bosses under the compass, the objective progress bar closed, marks on the top bars.
		local world = world_of(t, { compass = true, progress = true })
		local element = world.element
		local g = geometry(world)
		local two = design_push(world, COMPASS_BOTTOM, g.top_two)

		world:set_grudge_marks(full_boss(world, 1), 2)
		world:set_grudge_marks(full_boss(world, 2), 3)
		full_boss(world, 3)
		run(t, world, 30, "three bosses under the compass")

		local dump = dump_of(world)
		local own = dump.own

		t.eq(dump.tracked, "own", "the tracked element")
		t.same(own.push, {
			recorded = true,
			applied = two,
			target = two,
			blocked = false,
			top_rel = g.top_two,
			under = true,
			occupants = { compass = { show = true, visible = true }, progress = { active = false }, banner = false },
			bottom = COMPASS_BOTTOM,
		}, "the move")

		local dy = double_marks_dy(world)

		for bar = 1, 2 do
			local index = world:mapping()[bar].index
			local entry = own.groups[index]
			local label = "top bar " .. bar

			t.eq(entry.node, "health_bar", label .. ": its node")
			t.eq(entry.name_y, NAME_Y_UNDER, label .. ": the name under the bar")
			t.eq(entry.under, true, label .. ": in the classic layout")

			local marks = world:mapping()[bar].target.num_grudge_marks

			for k = 1, marks do
				local mark = mark_of(entry, "grudge_mark_" .. k)

				t.ok(mark ~= nil, label .. ": mark " .. k .. " described")
				t.eq(mark and mark.dy, dy, label .. ": mark " .. k .. "'s move")
				t.eq(mark and mark.y, MARK_LAYOUT[k] * g.mark_spacing + dy, label .. ": mark " .. k .. "'s y")
				t.eq(mark and mark.written, mark and mark.y, label .. ": mark " .. k .. ": the y Healthbars wrote")
			end
		end

		-- Bar 3, at vanilla's 180 (hud_element_boss_health.lua:466-467), pushed below the top bar over it.
		local bar3 = world:mapping()[3]

		t.eq(own.groups[bar3.index].node, "extra_anchor_center", "bar 3's node")
		t.ok(own.groups[bar3.index].push > 0, "bar 3 pushed")
		t.eq(own.groups[bar3.index].push, bar3.group.health.offset[2] - 180, "bar 3's push")

		-- Literal Blight Marks' lines on two top bars: the bottom of the lines the mover recorded, and its
		-- icons moved with the lines.
		world = world_of(t, { lbm = "after" })
		element = world.element
		world:set_grudge_marks(full_boss(world, 1), 3)
		world:set_grudge_marks(full_boss(world, 2), 3)
		run(t, world, 12, "Literal Blight Marks")
		own = dump_of(world).own

		for bar = 1, 2 do
			local index = world:mapping()[bar].index
			local entry = own.groups[index]
			local health = element._widget_groups[index].health
			local label = "Literal Blight Marks, top bar " .. bar
			local ink = world.lbm_ink_at_draw[health]

			t.eq(entry.under, true, label .. ": in the classic layout")
			t.ok(type(entry.marks_bottom) == "number" and type(ink) == "number" and math.abs(entry.marks_bottom - ink) < 1e-9,
				string.format("%s: the lines' bottom %s, the oracle's %s", label, tostring(entry.marks_bottom), tostring(ink)))

			for k = 1, 3 do
				local icon = mark_of(entry, "lbm_icon_" .. k)
				local base = world:mark_base(element, index, "lbm_icon_" .. k)

				t.ok(icon ~= nil and icon.shown == true, label .. ": icon " .. k .. " described and shown")
				t.ok(icon and icon.dy and icon.dy > 0 and icon.y == base + icon.dy and icon.written == icon.y,
					string.format("%s: icon %d moved from its base %s: %s", label, k, tostring(base),
						icon and string.format("y %s, dy %s, written %s", tostring(icon.y), tostring(icon.dy),
							tostring(icon.written)) or "none"))
			end
		end
	end },

	-- With Path R (renderer=r), which registers no world-marker template: the bench reads the layout's
	-- counters through Path R's runtime's get_status (bench.lua, engine_getter).
	{ "the offline bench's boss scene runs, prints its boss numbers and records the same in two processes", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local folder = t.root .. "Healthbars"
		local output, ok = bench_script(t, "scripts/bench/healthbars/bench.lua", source, folder, "heavy", "debuffs",
			"60", "count", "renderer=r", "boss=2")

		t.ok(ok, "bench.lua boss=2:\n" .. output)
		t.ok(output:find("\trenderer=r\t", 1, true), "renderer=r not in the output:\n" .. output)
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
				"120", "renderer=r", boss)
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
	-- Increment 14: the timer model (#157) on a boss bar, through HealthbarsCore.lua's own clock.
	{ "Time (s) of drains on a Plague Ogryn's bar: the gameplay clock's time (ahead, then paused), a write per changed text, never 0",
		function(t)
		local Ref = support(t, "timer_reference")
		local world = world_of(t, { settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
			sanctification_display = "time", skullcrusher_display = "time" }, buffs_on_gameplay_time = true })
		local Status, Layout = world:status()
		local env = world.env
		local templates = world.buff_templates

		-- The gameplay clock 100 s ahead of the main time the HUD gets, and held from main time 3 to 4
		-- (state_game.lua:383, 426-431): the buffs and the engine's clock (HealthbarsCore.lua's
		-- gameplay_time) on it, the main time elsewhere.
		env:set_gameplay_clock({ offset = 100, pause_from = 3, pause_to = 4 })

		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { timing = "game" })
		local now = env:gameplay_time()

		fake:add("bleed_long", now, 4)
		fake:add("holy", now, 3)
		fake:add("phosphor_burn", now)
		fake:add("increase_damage_received_while_staggered", now, 2)
		world:start(unit)

		local SOURCES = { chordclaw_bleed = "bleed_long", sanctification = "holy", phosphor_burn = "phosphor_burn",
			skullcrusher = "increase_damage_received_while_staggered" }
		local last, polls, checks, changes, writes, held = nil, nil, 0, 0, 0, 0

		for _ = 1, 60 * 24 do
			local before = Layout.counters.boss_writes
			local paused_before = env:gameplay_time()

			world:frame()

			local bar = world:mapping()[1]
			local widget = bar and world:indicator(bar.group)
			local state = bar and bar.target.healthbars_vanilla_boss_indicator_state

			writes = writes + Layout.counters.boss_writes - before

			if env:gameplay_time() == paused_before then
				held = held + 1
			end

			if state and state.polls ~= polls then
				polls = state.polls

				-- The engine's times are the reference model's at the gameplay clock.
				for id, name in pairs(SOURCES) do
					local index

					for k = 1, Status.COUNT do
						if Status.IDS[k] == id then
							index = k
						end
					end

					local buff = fake:instance(name)
					local active = false

					for k = 1, state.n do
						active = active or state.list[k] == index
					end

					if buff and active then
						t.eq(state.time[index], Ref.encode(Ref.source(Ref.facts(templates[name]),
							Ref.read(buff, env:gameplay_time()), "host")), id .. " at " .. world.now)
						checks = checks + 1
					end
				end
			end

			-- The slots' texts: never "0"; a write exactly when one changes.
			local texts = {}

			for slot = 1, 16 do
				local text = widget and widget.content["boss_status_stacks_" .. slot] or ""

				t.ok(text == "" or text:match("^[1-9]%d*$"), "a slot's text: " .. text)
				texts[slot] = text
			end

			local snapshot = table.concat(texts, "|")

			if last ~= nil and snapshot ~= last then
				changes = changes + 1
			end

			last = snapshot
		end

		-- The first write showed them; every later one changed a text, and every change was written.
		t.eq(writes, changes + 1, "writes: one per changed text, after the first")
		t.ok(changes >= 20, "texts changed: " .. changes)
		t.ok(checks >= 400, "times checked: " .. checks)
		t.ok(held >= 55, "frames with the gameplay clock held: " .. held)
		t.eq(fake:instance("bleed_long"), nil, "Chordclaw Bleed drained")
	end },

	-- HealthbarsCore.lua's clock asks for the gameplay timer first: TimeManager.time indexes a missing
	-- timer without a guard (time_manager.lua:82-84), a client registers it only at its clock sync
	-- (adaptive_clock_handler_client.lua:59-73), and a mission's cleanup unregisters it
	-- (mission_cleanup_utilities.lua:238-249, adaptive_clock_handler_client.lua:51-57).
	{ "Time (s) of a drain on a host's boss bar without the gameplay timer: the estimate, no error, no log line; the exact time once the timer is back",
		function(t)
		local Ref = support(t, "timer_reference")
		local world = world_of(t, { settings = { chordclaw_bleed_display = "time" } })
		local Status = world:status()
		local env = world.env
		local facts = Ref.facts(world.buff_templates.bleed_long)
		local index

		for k = 1, Status.COUNT do
			if Status.IDS[k] == "chordclaw_bleed" then
				index = k
			end
		end

		env:set_gameplay_clock(false)

		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { timing = "game" })

		fake:add("bleed_long", world.now, 4)
		world:start(unit)

		local logs = logged(world)
		local polls, estimates, exact, seen = nil, 0, 0, {}

		for frame = 1, 60 * 4 do
			-- The timer back after a second: the gameplay time is then the main time, which the buffs keep.
			if frame == 61 then
				env:set_gameplay_clock(nil)
			end

			world:frame()

			local bar = world:mapping()[1]
			local widget = bar and world:indicator(bar.group)
			local state = bar and bar.target.healthbars_vanilla_boss_indicator_state
			local buff = fake:instance("bleed_long")

			if state and buff and state.polls ~= polls then
				polls = state.polls

				local now = frame > 60 and env:gameplay_time() or nil
				local time = state.time[index]

				-- Without a clock the reference's host drain is its estimate, p x D + n x I.
				t.eq(time, Ref.encode(Ref.source(facts, Ref.read(buff, now), "host")), "frame " .. frame)

				if now then
					t.ok(time > 0, "exact at frame " .. frame .. ": " .. tostring(time))
					exact = exact + 1
				else
					t.ok(time < 0, "an estimate at frame " .. frame .. ": " .. tostring(time))
					estimates = estimates + 1
				end
			end

			-- The slots' texts: estimates, then numbers from the first poll with the timer on.
			for slot = 1, 16 do
				local text = widget and widget.content["boss_status_stacks_" .. slot] or ""

				if text ~= "" then
					local kind = text:match("^~[1-9]%d*$") and "estimate" or text:match("^[1-9]%d*$") and "number" or text

					t.ok(kind == "number" or kind == "estimate" and not seen.number, "frame " .. frame .. ": " .. text)
					seen[kind] = true
				end
			end
		end

		t.eq(logged(world), logs, "no log line")
		t.ok(estimates >= 5, "polls without the timer: " .. estimates)
		t.ok(exact >= 5, "polls with it: " .. exact)
		t.same(seen, { estimate = true, number = true }, "~N without the timer, then N")
	end },

	{ "Time (s) of Bleed, Burn, Warpfire and Toxin on a Plague Ogryn's bar: the host's drains, Toxin's last template, a write per changed text, never 0 (#159)",
		function(t)
		local Ref = support(t, "timer_reference")
		local world = world_of(t, { settings = { bleed_display = "time", burn_display = "time", warpfire_display = "time",
			toxin_display = "time" }, buffs_on_gameplay_time = true })
		local Status, Layout = world:status()
		local env = world.env
		local templates = world.buff_templates
		local SOURCES = { bleed = { "bleed" }, burn = { "flamer_assault" }, warpfire = { "warp_fire" },
			toxin = { "neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3",
				"exploding_toxin_interval_buff" } }
		local index = {}

		for k = 1, Status.COUNT do
			index[Status.IDS[k]] = k
		end

		-- The buffs and the engine's clock on gameplay time, 50 s ahead of the HUD's main time.
		env:set_gameplay_clock({ offset = 50 })

		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { timing = "game" })
		local now = env:gameplay_time()

		-- Bleed at 6, Burn at 4 from an owner with Mortis' four burning-duration boons (x2.6), Warpfire
		-- at 3, Toxin's 4 s template at 2 and its 0.35 s one at 5.
		fake:add("bleed", now, 6)
		fake:add("flamer_assault", now, 4, 2.6)
		fake:add("warp_fire", now, 3)
		fake:add("neurotoxin_interval_buff", now, 2)
		fake:add("neurotoxin_interval_buff2", now, 5)
		world:start(unit)

		local last, polls, checks, changes, writes, seen = nil, nil, 0, 0, 0, {}

		for _ = 1, 60 * 16 do
			local before = Layout.counters.boss_writes

			world:frame()

			local bar = world:mapping()[1]
			local widget = bar and world:indicator(bar.group)
			local state = bar and bar.target.healthbars_vanilla_boss_indicator_state

			writes = writes + Layout.counters.boss_writes - before

			if state and state.polls ~= polls then
				polls = state.polls

				-- The engine's times are the reference model's at the gameplay clock: a drain each, Toxin's
				-- the last of its templates to end.
				for id, names in pairs(SOURCES) do
					local active = false

					for k = 1, state.n do
						active = active or state.list[k] == index[id]
					end

					if active then
						local results = {}

						for _, name in ipairs(names) do
							local buff = fake:instance(name)

							if buff then
								local class, seconds, floor = Ref.source(Ref.facts(templates[name]),
									Ref.read(buff, env:gameplay_time()), "host")

								results[#results + 1] = { class, seconds, floor }
							end
						end

						t.eq(state.time[index[id]], Ref.encode(Ref.combine("max", results)), id .. " at " .. world.now)
						checks = checks + 1
						seen[id] = true
					end
				end
			end

			-- The slots' texts: never "0"; a write exactly when one changes.
			local texts = {}

			for slot = 1, 16 do
				local text = widget and widget.content["boss_status_stacks_" .. slot] or ""

				t.ok(text == "" or text:match("^[1-9]%d*$"), "a slot's text: " .. text)
				texts[slot] = text
			end

			local snapshot = table.concat(texts, "|")

			if last ~= nil and snapshot ~= last then
				changes = changes + 1
			end

			last = snapshot
		end

		t.eq(writes, changes + 1, "writes: one per changed text, after the first")
		t.ok(changes >= 20, "texts changed: " .. changes)
		t.ok(checks >= 300, "times checked: " .. checks)
		t.same(seen, { bleed = true, burn = true, warpfire = true, toxin = true })
		t.eq(fake:instance("flamer_assault"), nil, "Burn drained")
	end },

	{ "Time (s) on a client's boss bar: a number below a silent point, an estimate at it, ? for a copy run out, a write per changed text, never 0",
		function(t)
		local world = world_of(t, { settings = { skullcrusher_display = "time", phosphor_burn_display = "time" } })
		local _, Layout = world:status()
		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local seen, last, changes, writes = {}, nil, 0, 0

		-- A client's copies: its rules (the extension's _is_server), and copies that stay when they run
		-- out, until the server's removal arrives.
		fake._is_server = false
		fake:add("increase_damage_received_while_staggered", world.now, 7)
		fake:add("phosphor_burn", world.now)
		world:start(unit)

		for frame = 1, 60 * 8 do
			-- Skullcrusher reaches its cap, 8, at 1.5 s, where a renewal is not sent: an estimate, unknown
			-- 0.6 s after its end at 6.5 s. Phosphor Burn's copy ends its window at 2.5 s: its last interval,
			-- then unknown once its removal is overdue, 0.95 s on.
			if frame == 90 then
				fake:add("increase_damage_received_while_staggered", world.now)
			elseif frame == 150 then
				fake:set_progress("phosphor_burn", 0, world.now)
			end

			local before = Layout.counters.boss_writes

			world:frame()

			local bar = world:mapping()[1]
			local widget = bar and world:indicator(bar.group)
			local texts = {}

			writes = writes + Layout.counters.boss_writes - before

			for slot = 1, 16 do
				local text = widget and widget.content["boss_status_stacks_" .. slot] or ""

				t.ok(text == "" or text == "?" or text:match("^~?[1-9]%d*$"), "a slot's text: " .. text)
				texts[slot] = text
				seen[text] = (seen[text] or 0) + 1
			end

			local snapshot = table.concat(texts, "|")

			if last ~= nil and snapshot ~= last then
				changes = changes + 1
			end

			last = snapshot
		end

		t.eq(writes, changes + 1, "writes: one per changed text, after the first")
		t.ok(seen["5"] and seen["~5"] and seen["~21"] and seen["?"], "the texts: a number, estimates and ?")
		t.ok(seen["?"] > 200, "frames with ?: " .. tostring(seen["?"]))
	end },

	-- The setting Warn before effects end (#160): check_frame (pulse_fresh) holds every frame of these tests
	-- against the pulse; what they check besides is when it begins and ends, and that its frames write nothing.
	{ "an effect about to end pulses its icon on a boss bar in every frame, also when a write moves it to another slot, and is as before from the poll after a hit (#160)",
		function(t)
		local SKULLCRUSHER = "increase_damage_received_while_staggered"
		-- The buffs run on the gameplay clock, far from the HUD's time, which the pulse runs on.
		local world = world_of(t, { settings = { expiry_warning = true }, buffs_on_gameplay_time = true })
		local env = world.env

		env:set_gameplay_clock({ offset = 50.37 })

		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local dt = 1 / 60

		fake:add("bleed", env:gameplay_time(), 2)
		fake:add(SKULLCRUSHER, env:gameplay_time(), 8)
		world:start(unit)

		local added = world.now

		-- Skullcrusher's slot, its icon's red (its colour at 8 stacks is 255, 0, 0) and its number, on the bar now.
		local function shown()
			local widget = world:indicator(world:mapping()[1].group)
			local slot = slot_of(world, widget, "skullcrusher")
			local color = widget.style["boss_status_icon_" .. slot].color

			t.same({ color[1], color[3], color[4] }, { 255, 0, 0 }, "its alpha, and no other colour")
			t.ok(world:was_drawn(widget), "drawn")

			return slot, color[2] / 255, widget.content["boss_status_stacks_" .. slot]
		end

		-- Frames until the icon is darker than before, from which it follows when it began: the frame before.
		local function until_pulse(label)
			for _ = 1, 600 do
				world:frame()
				check_frame(t, world, nil, label .. ": ")

				if select(2, shown()) < 1 - 1e-7 then
					return world.now - dt
				end
			end

			t.fail(label .. ": no pulse")
		end

		-- `count` frames, none of which writes the bar, with the icon at its age's brightness since `start` (nil:
		-- full) in `slot`. Returns the darkest.
		local function steady(count, start, slot, label)
			local darkest = 1

			for f = 1, count do
				expect_writes(t, world, {}, label .. ", frame " .. f)

				local at, light, text = shown()

				t.eq(at, slot, label .. ": its slot")
				t.near(light, start and pulse_at(world.now - start) or 1, 1e-6, label .. ": its brightness")
				t.eq(text, "8", label .. ": its number")
				darkest = math.min(darkest, light)
			end

			return darkest
		end

		run(t, world, 12, "applied")

		local slot = shown()
		local start = until_pulse("3 s after the hit")

		t.ok(start >= added + 3 - 1e-6 and start <= added + 3.1 + dt + 1e-6, "began " .. start - added .. " s after the hit")
		t.near(steady(65, start, slot, "about to end"), 0.45, 0.01, "its darkest")

		-- Another debuff before it moves it one slot on: the pulse goes on there, and its old slot has the new
		-- one's colour.
		fake:add("increase_damage_taken", env:gameplay_time(), 1)
		t.eq(writes_over(t, world, 9, "a debuff more"), 1, "a debuff more: writes")

		local widget = world:indicator(world:mapping()[1].group)

		t.eq(shown(), slot + 1, "the next slot")
		t.eq(slot_of(world, widget, "damage_taken"), slot, "the new one before it")
		steady(12, start, slot + 1, "in its new slot")

		-- A hit: from the next poll on the icon has its colour back, with one write, and nothing more is written
		-- until the warning's next start.
		local hit = world.now

		fake:refresh(SKULLCRUSHER, env:gameplay_time())
		t.eq(writes_over(t, world, 7, "a hit"), 1, "a hit: writes")
		t.eq(select(2, shown()), 1, "full brightness again")
		steady(60, nil, slot + 1, "renewed")
		start = until_pulse("3 s after the second hit")
		t.ok(start >= hit + 3 - 1e-6 and start <= hit + 3.1 + dt + 1e-6, "began " .. start - hit .. " s after the hit")
		steady(40, start, slot + 1, "about to end again")

		-- The effect's end: its slot is empty, and another effect in it later has its own colour.
		fake:remove(SKULLCRUSHER, 8)
		writes_over(t, world, 9, "its end")
		t.eq(slot_of(world, widget, "skullcrusher"), nil, "its end")
		fake:add("increase_impact_received_while_staggered", env:gameplay_time(), 8)
		run(t, world, 12, "another effect")
		t.eq(slot_of(world, widget, "thunderstrike"), slot + 1)
		t.same(widget.style["boss_status_icon_" .. slot + 1].color, { 255, 255, 0, 0 }, "another effect in its slot")
	end },

	{ "a boss that dies while an icon pulses: full brightness from that frame on, also when its effects are written again (#160)",
		function(t)
		local world = world_of(t, { settings = { expiry_warning = true, expiry_warning_seconds = 4 } })
		local units = {}

		-- Two bosses, so the dying one's bar stays beside another's.
		for k = 1, 2 do
			local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

			world:add_buff(unit, "increase_damage_received_while_staggered", 8)
			world:add_buff(unit, "phosphor_burn", 1)
			fake:set_progress("increase_damage_received_while_staggered", 0.79 - k / 100, world.now)
			world:start(unit)
			units[k] = unit
		end

		-- The brightness of a boss's Skullcrusher.
		local function light(k)
			for _, bar in ipairs(world:mapping()) do
				if bar.target.unit == units[k] then
					local widget = world:indicator(bar.group)

					return widget.style["boss_status_icon_" .. slot_of(world, widget, "skullcrusher")].color[2] / 255
				end
			end
		end

		run(t, world, 40, "both alive")
		t.ok(light(1) < 0.6 and light(2) < 0.6, "both pulse")
		world:kill(units[1])

		local darkest = 1

		for f = 1, 70 do
			world:frame()
			check_frame(t, world, nil, "dying, frame " .. f .. ": ")
			t.eq(light(1), 1, "the dying boss, frame " .. f)
			darkest = math.min(darkest, light(2))

			if f == 30 then
				-- A change of its effects while it dies: written again.
				world:add_buff(units[1], "increase_damage_taken", 1)
			end
		end

		t.near(darkest, 0.45, 0.01, "the other pulses on")
		world:despawn(units[1])
		world:finish(units[1])
		run(t, world, 20, "the other alone")
		t.ok(light(2) < 0.95, "the other still pulses, on the single bar")
	end },

	{ "every bar of three and of two bosses pulses its own icons, in full-size and in shrunk rows, across an end, a hidden HUD, the setting for boss bars and a reload (#160)",
		function(t)
		local world = world_of(t, { settings = { stagger = true, expiry_warning = true, expiry_warning_seconds = 4 } })
		local _, Layout = world:status()
		local WARNED = { { "rending_debuff", 5 }, { "increase_damage_received_while_staggered", 5 },
			{ "increase_impact_received_while_staggered", 5 }, { "psyker_force_staff_quick_attack_debuff", 10 },
			{ "phosphor_burn", 20 } }
		local units, fakes = {}, {}

		world.G.BLACKBOARDS = rawget(world.G, "BLACKBOARDS") or {}

		-- Every effect there is on each, so bar 3 (228 wide) shrinks its row of nine debuffs.
		for k = 1, 3 do
			local unit, fake = world:add_boss(BossWorld.BREEDS.jammed_gunner, { expire = false })

			for _, name in ipairs(ALL_EFFECTS) do
				world:add_buff(unit, name, name == "bleed" and k or 2)
			end

			world:add_buff(unit, "holy", 2)
			world:add_buff(unit, "rending_debuff", 2)
			world:add_buff(unit, "minion_weapon_malfunction", 1)
			world.G.BLACKBOARDS[unit] = { stagger = { num_triggered_staggers = 1 } }
			world:start(unit)
			units[k], fakes[k] = unit, fake
		end

		local shrinks = Layout.counters.boss_shrinks

		run(t, world, 6, "three bosses")
		t.ok(Layout.counters.boss_shrinks > shrinks, "a shrunk row")

		-- The icons that pulse on each bar, in bar order.
		local function pulsing()
			local counts = {}

			for i, bar in ipairs(world:mapping()) do
				local state = bar.target.healthbars_vanilla_boss_indicator_state
				local n = 0

				for k = 1, state.n do
					n = n + (state.warn[state.list[k]] and 1 or 0)
				end

				counts[i] = n
			end

			return counts
		end

		t.same(pulsing(), { 0, 0, 0 }, "nothing about to end")

		-- Each boss's five effects come to their last 4 s 0.05 s apart, each boss 0.3 s after the one before.
		for k = 1, 3 do
			for j, effect in ipairs(WARNED) do
				local left = 4 + 0.05 * j + 0.3 * (k - 1) - (effect[1] == "phosphor_burn" and 0.55 or 0)

				fakes[k]:set_progress(effect[1], left / effect[2], world.now)
			end
		end

		run(t, world, 40, "their ends come")
		run(t, world, 70, "about to end")
		t.same(pulsing(), { 5, 5, 5 }, "five effects on each bar")

		-- The first boss goes: its bar's place is taken by the second's, whose icons pulse on there.
		world:despawn(units[1])
		world:finish(units[1])
		run(t, world, 20, "two bosses")
		t.same(pulsing(), { 5, 5 }, "two bosses")

		-- The HUD hidden for a second (Tab), then back at the brightness of its time.
		world:frames(60, 1 / 60, { hidden = { world.element } })
		run(t, world, 3, "back from hidden")

		-- The boss bars' own setting off and on.
		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 10, "the indicators off")
		world:set("show_vanilla_boss_bar_indicators", true)
		run(t, world, 10, "the indicators on")
		t.same(pulsing(), { 5, 5 }, "the indicators on again")

		-- A reload: new states, which warn from their first poll on.
		world:reload()
		run(t, world, 12, "after a reload")
		t.same(pulsing(), { 5, 5 }, "after a reload")
	end },

	{ "Warn before effects end turned off while a boss's icon pulses: full brightness at the next poll; while off no step and no pulse runs, on again it starts anew (#160)",
		function(t)
		local world = world_of(t, { settings = { expiry_warning = true } })
		local Status, Layout = world:status()
		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local warn_step, pulse_boss, pulse = Status.warn_step, Layout.pulse_boss, Layout.pulse
		local steps, frames, pulses = 0, 0, 0

		Status.warn_step = function(state, now)
			steps = steps + 1
			t.eq(now, world.now, "the HUD's time at a poll")

			return warn_step(state, now)
		end
		Layout.pulse_boss = function(widget, state, now, alive)
			frames = frames + 1
			t.eq(now, world.now, "the HUD's time in a frame")

			return pulse_boss(widget, state, now, alive)
		end
		Layout.pulse = function(age)
			pulses = pulses + 1

			return pulse(age)
		end

		world:add_buff(unit, "increase_damage_received_while_staggered", 8)
		world:start(unit)

		local function color()
			local widget = world:indicator(world:mapping()[1].group)

			return widget.style["boss_status_icon_" .. slot_of(world, widget, "skullcrusher")].color
		end

		run(t, world, 30, "just applied")
		t.ok(steps >= 5, "a step per poll: " .. steps)
		t.eq(frames, 0, "nothing pulses yet")
		fake:set_progress("increase_damage_received_while_staggered", 0.39, world.now)
		run(t, world, 40, "about to end")
		t.ok(frames > 30 and pulses >= frames, "a pulse per frame")
		t.ok(color()[2] < 200, "pulsing")

		-- A direct call of the handler without a time, due a poll: no step, no pulse and no error.
		local element, counts, held = world.element, { steps, frames }, color()[2]

		world:handler("update")(element, 0.1, nil, world.ui_renderer, world.render_settings)
		t.same({ steps, frames }, counts, "a direct call without a time")
		t.eq(color()[2], held)
		world:set("expiry_warning", false)
		run(t, world, 7, "turned off")
		t.same(color(), { 255, 255, 0, 0 }, "its colour back")
		steps, frames, pulses = 0, 0, 0
		expect_quiet(t, world, 60, "off")
		t.same({ steps, frames, pulses }, { 0, 0, 0 }, "nothing of it runs while it is off")
		t.same(color(), { 255, 255, 0, 0 }, "its colour")
		world:set("expiry_warning", true)
		-- At the next poll, from full brightness.
		world:frame()

		local before = color()[2]

		for f = 1, 12 do
			world:frame()
			check_frame(t, world, nil, "on again, frame " .. f .. ": ")
			t.ok(color()[2] <= before + 1e-9, "darker by the frame")
			before = color()[2]
		end

		t.ok(before < 255 and before > 150, "just begun: " .. before)

		-- Never on: from the first frame to past the effect's end.
		world = world_of(t)
		Status, Layout = world:status()
		steps, frames = 0, 0
		Status.warn_step = function()
			steps = steps + 1
		end
		Layout.pulse_boss = function()
			frames = frames + 1
		end
		unit = world:add_boss(BossWorld.BREEDS.plague_ogryn)
		world:add_buff(unit, "increase_damage_received_while_staggered", 8)
		world:start(unit)
		run(t, world, 60 * 5 + 20, "never on")
		t.same({ steps, frames }, { 0, 0 }, "nothing of it runs with the setting off")
	end },

	{ "under an update interval (UIThrottle) a boss bar's icons pulse at its updates, and a hit ends it there (#160)", function(t)
		local world = world_of(t, { throttle = 3, settings = { expiry_warning = true } })
		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local darkest, values, last = 255, 0, nil

		world:add_buff(unit, "increase_damage_received_while_staggered", 8)
		world:start(unit)
		-- The bar has nothing of it before the first update.
		world:frames(3)
		run(t, world, 12, "applied")
		fake:set_progress("increase_damage_received_while_staggered", 0.39, world.now)

		local function red()
			local widget = world:indicator(world:mapping()[1].group)

			return widget.style["boss_status_icon_" .. slot_of(world, widget, "skullcrusher")].color[2]
		end

		for f = 1, 66 do
			run(t, world, 1, "about to end, frame " .. f)

			local value = red()

			values = values + (value ~= last and 1 or 0)
			darkest, last = math.min(darkest, value), value
		end

		t.ok(darkest < 0.46 * 255, "pulsed down to " .. darkest)
		t.ok(values >= 18 and values <= 23, "a brightness per update: " .. values)
		fake:refresh("increase_damage_received_while_staggered", world.now)
		run(t, world, 9, "a hit")
		t.eq(red(), 255, "full brightness after the hit")
	end },

	{ "a pulsing icon on a boss bar leaves the wreath's edge, the numbers and their shadow or edge as they are (#160)",
		function(t)
		local Additions = support(t, "boss_additions")

		for _, outline in ipairs({ "off", "soft_shadow", "full_edge" }) do
			local world = world_of(t, { settings = { expiry_warning = true, outlined_numbers = outline } })
			local clone = world.env.deep_clone
			local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

			world:add_buff(unit, "holy", 5)
			world:add_buff(unit, "phosphor_burn", 1)
			world:add_buff(unit, "increase_damage_received_while_staggered", 8)
			world:add_buff(unit, "increase_impact_received_while_staggered", 3)
			world:start(unit)
			run(t, world, 12, outline)

			local widget = world:indicator(world:mapping()[1].group)
			local passes = BossWorld.drawn_passes(widget)
			local before = { content = clone(widget.content), style = clone(widget.style) }
			local icons = {}

			for _, id in ipairs({ "phosphor_burn", "skullcrusher" }) do
				icons["boss_status_icon_" .. slot_of(world, widget, id)] = true
			end

			fake:set_progress("increase_damage_received_while_staggered", 0.39, world.now)
			fake:set_progress("phosphor_burn", 0.05, world.now)
			run(t, world, 7, outline .. ", the warnings begin")

			local darkest = 255

			for f = 1, 60 do
				world:frame()

				local where = outline .. ", frame " .. f

				for id in pairs(icons) do
					local color, was = widget.style[id].color, before.style[id].color

					darkest = math.min(darkest, color[2])
					t.eq(color[1], was[1], where .. ": the icon's alpha")
					t.ok(color[2] < was[2] + 1e-9, where .. ": the icon's brightness")
				end

				-- Everything else as before the warnings: the other icons, the texts' styles, the edge, the numbers' pass.
				local now = { content = clone(widget.content), style = clone(widget.style) }

				for id in pairs(icons) do
					now.style[id].color = before.style[id].color
				end

				t.same(now, before, where)
				t.same(BossWorld.drawn_passes(widget), passes, where .. ": the passes drawn")
				t.eq(Additions.edge_problem(widget), nil, where .. ": the wreath's edge")
			end

			t.ok(darkest < 0.46 * 255, outline .. ": pulsed down to " .. darkest)
		end
	end },

	{ "an estimate's ~ turned off and on changes a boss bar's texts in the next frame, with one write; ? and exact times stay",
		function(t)
		for _, numbers_only in ipairs({ false, true }) do
			local world = world_of(t, { settings = { skullcrusher_display = "time", thunderstrike_display = "time",
				burn_display = "time", phosphor_burn_display = "time", dot_numbers_only = numbers_only } })
			local _, Layout = world:status()
			local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })

			-- A client's copies: estimates of a DoT and of a debuff at its maximum, an exact time, and a
			-- Phosphor Burn that ran out.
			fake._is_server = false
			fake:add("flamer_assault", world.now, 12)
			fake:add("increase_damage_received_while_staggered", world.now, 8)
			fake:add("increase_impact_received_while_staggered", world.now, 3)
			fake:add("phosphor_burn", world.now)
			world:start(unit)
			world:frames(30)
			fake:set_progress("phosphor_burn", 0, world.now - 1)
			world:frames(36)

			-- The bar's texts after the next frame, sorted, and the bar writes in it.
			local function shown()
				local before = Layout.counters.boss_writes

				world:frame()

				local content = world:indicator(world:mapping()[1].group).content
				local texts = {}

				for slot = 1, 16 do
					local text = content["boss_status_stacks_" .. slot]

					if text and text ~= "" then
						texts[#texts + 1] = text
					end
				end

				table.sort(texts)

				return texts, Layout.counters.boss_writes - before
			end

			-- 1.1 s after the hits: Burn 4 + 12 x 0.5 s, Skullcrusher and Thunderstrike 5 s.
			local ON, OFF = { "4", "?", "~4", "~9" }, { "4", "4", "9", "?" }
			local where = numbers_only and "numbers only" or "icons"

			t.eq(world.env.settings.show_time_estimate_symbol, true, "on by default")
			t.same({ shown() }, { ON, 0 }, where)

			for k, value in ipairs({ false, true, false }) do
				world:set("show_time_estimate_symbol", value)
				t.same({ shown() }, { value and ON or OFF, 1 }, where .. ", change " .. k)
				t.same({ shown() }, { value and ON or OFF, 0 }, where .. ", the frame after change " .. k)
			end
		end
	end },
}
