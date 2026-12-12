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
-- What this pins of today's behaviour: vanilla's on-demand bars 4 and up (Darktide 1.14) carry no
-- indicator widget, and nothing errors with them.

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local BossWorld

local function world_of(t, options)
	BossWorld = BossWorld or support(t, "boss_world")

	return BossWorld.new(t, options)
end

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

-- After a frame: see the header. `expect` = { [unit] = bleed stacks } names the bosses whose bars must
-- show their Bleed (default: each started boss's own count, from its unit's fake).
local function check_bars(t, world, element, label)
	element = element or world.element
	label = label or ""

	local G = world.G
	local mapping = world:mapping(element)
	local mapped = {}

	for i = 1, #mapping do
		local bar = mapping[i]
		local group, target = bar.group, bar.target
		local where = string.format("%sbar %d (group %d, %s)", label, i, bar.index, tostring(target.unit))

		mapped[group] = true
		t.ok(group, where .. ": no group")

		local widget = group.healthbars_indicators

		if bar.index >= 4 and not world.options.recolor then
			-- Vanilla's on-demand groups (hud_element_boss_health.lua:493-513): health and toughness only.
			t.eq(widget, nil, where .. ": an on-demand group with an indicator widget")
			t.ok(group.health and group.toughness, where)
		else
			t.ok(widget, where .. ": no indicator widget")
		end

		if widget then
			t.eq(world:was_drawn(widget), G.ALIVE[target.unit] ~= nil, where .. ": drawn")

			if indicators_on(world) and G.ALIVE[target.unit] then
				local state = target.healthbars_vanilla_boss_indicator_state
				local offset = widget.offset
				local single_row = offset ~= nil and offset[2] ~= 0

				t.ok(state, where .. ": no state")

				local fresh = world:fresh_write(world.definition_of[widget], state, single_row)

				t.eq(widget.visible, fresh.visible, where .. ": visible")
				t.same(widget.content, fresh.content, where .. ": content")
				t.same(widget.style, fresh.style, where .. ": style")

				local stacks = world:fake(target.unit):current_stacks("bleed")

				if stacks > 0 and world.env.settings.bleed == true then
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

return {
	{ "one boss shows in group 1; two in groups 2 and 3, and group 1 is not drawn", function(t)
		local world = world_of(t)
		local u = bosses(world, 1)

		run(t, world)
		t.eq(world:mapping()[1].index, 1)
		t.eq(bleed_text(world, world.element._widget_groups[1].healthbars_indicators), "1")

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
			local widget = bar.group.healthbars_indicators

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
			t.eq(bar.group.healthbars_indicators.visible, false, "hidden at once")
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

		for i, bar in ipairs(world:mapping()) do
			local widget = bar.group.healthbars_indicators

			if i < 3 then
				t.eq(widget.visible, false, "hidden by the teardown, bar " .. i)
			else
				t.eq(widget, nil, "bar " .. i .. " is on an on-demand group")
			end
		end

		run(t, world, 12, "reloaded")
		t.ok(world:mapping()[1].target.healthbars_vanilla_boss_indicator_state ~= old_state,
			"the old load's state is replaced")
	end },

	{ "a HUD rebuild: a new element, the encounters started again", function(t)
		local world = world_of(t)
		local u = bosses(world, 3)

		run(t, world)

		local old = world.element

		world:rebuild()
		t.ok(old.destroyed)
		run(t, world)
		t.same(shown_units(world), u)
		t.eq(world.mod._boss_health_element, world.element)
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
			local widget = bar.group.healthbars_indicators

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

	{ "groups 4 and up carry no indicator widget today, and nothing errors", function(t)
		local world = world_of(t)
		local u = bosses(world, 7)

		run(t, world)

		local groups = world.element._widget_groups

		t.eq(#groups, 7, "groups 1-3 and the on-demand groups 4-7")

		for index = 4, 7 do
			t.eq(groups[index].healthbars_indicators, nil, "group " .. index)
			t.ok(groups[index].health and groups[index].toughness, "group " .. index)
		end

		world:set("show_vanilla_boss_bar_indicators", false)
		run(t, world, 3, "off")
		world:set("show_vanilla_boss_bar_indicators", true)
		world:finish(u[1])
		world:finish(u[4])
		run(t, world, 12, "ends")
		world:reload()
		run(t, world, 12, "reloaded")
	end },
}
