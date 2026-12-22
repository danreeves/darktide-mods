-- The status indicators (DoTs and debuffs on the marker and on the boss bars) against an oracle: the
-- marker file of ddf28d8, the last one before increment 6 moved the indicators into their own
-- modules (fixtures/legacy/HealthbarMarker_ddf28d8.lua, byte for byte
-- `git show ddf28d8:Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`; it is ddf28d8 =
-- 26.10.24 + #352 + increments 1-5 + R1). support/status_parity.lua runs it and the current side
-- side by side on one buff extension and compares both after every frame; see there for the frame,
-- the schedules and what is compared. The current side's marker is 998ccc2's marker file, frozen
-- (fixtures/legacy/HealthbarMarker_998ccc2.lua), which runs the mod's status engine and layout; its
-- boss bars are the mod's own HealthbarsCore.lua. support/status_scenarios.lua has the scenarios
-- and support/status_mutants.lua the planted defects that the scenarios must catch.
--
-- The seeded runs (group R) run 40 seeds of 600 frames; HB_PARITY_SEEDS=600 runs 600, as each
-- increment-6 commit from 6d on does before it is made.

local ORACLE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
-- Length and FNV-1a hash of the oracle's text with LF line ends.
local ORACLE_LENGTH, ORACLE_HASH = 90340, "06e0c647"
-- The current side's marker: 998ccc2's HealthbarMarker.lua, the last one with the world-marker
-- template, frozen as the overhead oracle of every test (byte for byte
-- `git show 998ccc2:Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`). The current side's
-- boss bars run the mod's own file (support/status_parity.lua). Pinned as the oracle is.
local FROZEN_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
local FROZEN_LENGTH, FROZEN_HASH = 61993, "4156d874"

-- Every buff template name the oracle's indicators read (its lists in HealthbarMarker.lua 909-1000
-- and DEBUFF_DEFS), and the two stat names among them that no template has.
local TRACKED = {
	"bleed", "bleed_long", "flamer_assault", "phosphor_burn", "warp_fire", "neurotoxin_interval_buff",
	"neurotoxin_interval_buff2", "neurotoxin_interval_buff3", "exploding_toxin_interval_buff", "rending_debuff",
	"rending_debuff_medium", "rending_burn_debuff", "phosphor_rending_debuff", "shotgun_special_rending_debuff",
	"saw_rending_debuff", "hordes_buff_grenade_explosion_applies_rending_debuff_effect",
	"ogryn_recieve_damage_taken_increase_debuff", "increase_damage_taken",
	"broker_passive_toxin_infected_enemies_take_increased_damage_debuff",
	"hordes_buff_broker_flash_grenade_increase_damage_taken_effect", "cryptic_servo_skull_debuff",
	"ogryn_taunt_increased_damage_taken_buff", "adamant_drone_enemy_debuff", "psyker_discharge_damage_debuff",
	"zealot_bled_enemies_take_more_damage_effect", "cryptic_overload_keystone_increase_damage_taken_debuff",
	"veteran_improved_tag_debuff", "psyker_protectorate_spread_chain_lightning_interval_improved",
	"psyker_protectorate_spread_charged_chain_lightning_interval_improved", "psyker_heavy_swings_shock_improved",
	"ogryn_staggering_damage_taken_increase", "adamant_staggering_enemies_take_more_damage",
	"increase_damage_received_while_staggered", "increase_impact_received_while_staggered",
	"psyker_force_staff_quick_attack_debuff",
}
local STAT_NAMES = { "damage_vs_staggered", "impact_modifier" }
-- The templates increment 7 added to the indicators, which the oracle reads only through its
-- intended corrections (support/oracle_corrections.lua).
local NEW_7 = { "adamant_whistle_electrocution", "hordes_buff_increase_next_hit_damage",
	"dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "broker_passive_ranged_apply_brittleness_stack",
	"broker_passive_melee_apply_brittleness_stack" }

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local function fixture(t, name)
	return dofile(t.root .. "tests/Healthbars/fixtures/" .. name .. ".lua")
end

local function new_fake(t, options)
	options = options or {}
	options.templates = fixture(t, "buff_templates").templates

	return support(t, "fake_buff_extension").new(options)
end

-- The game's own Buff and IntervalBuff classes (scripts/extension_systems/buff/buffs/buff.lua and
-- interval_buff.lua), loaded in an environment of their own with stand-ins for what buff.lua requires
-- (lines 3-8), and a minion's buff extension on a server around them, for the conformance test. The
-- extension holds buffs as buff_extension_base.lua and minion_buff_extension.lua do: an application
-- is _check_max_stacks_cap (:614-644) and _add_buff (:484-565); refresh and add_duration are
-- refresh_duration_of_stacking_buff and add_duration_of_stacking_buff (:646-657); update is the
-- minion's (minion_buff_extension.lua:100-105): every buff's update, then _remove_finished_buffs
-- (:221-234) with _remove_buff (:689-752), one index per stack. The templates are the fixture's,
-- each with the interval_func the game's interval buffs have (here doing nothing) and the stack cap
-- BuffTemplates gives a template without one (buff_templates.lua:15-17). Owners for the burning
-- multiplier are units with a buff extension whose stats hold burning_duration
-- (interval_buff.lua:72-118); the minion is on the villains' side.
local function game_buff_world(t)
	t.need_game_source()

	local MINION = { name = "minion" }
	local env
	local fixed = { t = 0 }

	env = t.Env.new({
		modules = {
			-- buff_args.lua:66-87 for what the tests pass: each name and value into the context.
			["scripts/extension_systems/buff/utility/buff_args"] = {
				add_args_to_context = function(context, added, ...)
					for i = 1, select("#", ...), 2 do
						local name, value = select(i, ...)

						context[name] = value
						added[name] = value
					end
				end,
			},
			["scripts/settings/buff/buff_settings"] = { stat_buff_types = {}, stat_buff_base_values = {} },
			["scripts/settings/buff/helper_functions/conditional_functions"] = {},
			["scripts/backend/master_items"] = {},
			["scripts/settings/equipment/weapon_traits/weapon_trait_templates"] = {},
			["scripts/utilities/fixed_frame"] = {
				get_latest_fixed_frame = function()
					return 0
				end,
				get_latest_fixed_time = function()
					return fixed.t
				end,
			},
		},
		game_modules = { "scripts/extension_systems/buff/buffs/buff",
			"scripts/extension_systems/buff/buffs/interval_buff" },
	})

	local G = env.G

	-- scripts/foundation/utilities/table.lua:468-474, 1073-1080.
	G.table.find = function(list, element)
		for key, value in pairs(list) do
			if value == element then
				return key
			end
		end
	end
	G.table.swap_delete = function(list, index)
		local length = #list

		list[index] = list[length]
		list[length] = nil

		return length
	end

	local side = {
		name = function()
			return "villains"
		end,
	}

	G.Managers.state.extension = {
		system = function(_, name)
			assert(name == "side_system", name)

			return { side_by_unit = { [MINION] = side } }
		end,
	}

	local Buff = G.require("scripts/extension_systems/buff/buffs/buff")
	local IntervalBuff = G.require("scripts/extension_systems/buff/buffs/interval_buff")
	local templates = {}

	for name, template in pairs(fixture(t, "buff_templates").templates) do
		local copy = {}

		for k, v in pairs(template) do
			copy[k] = v
		end

		if copy.class_name == "interval_buff" then
			copy.interval_func = function() end
		end

		if copy.max_stacks and not copy.max_stacks_cap then
			copy.max_stacks_cap = copy.max_stacks
		end

		templates[name] = copy
	end

	local owners = {}

	local function owner(stat)
		if stat == nil then
			return nil
		end

		local unit = owners[stat]

		if not unit then
			unit = { owner = stat }
			owners[stat] = unit
			env.units[unit] = {
				buff_system = {
					stat_buffs = function()
						return { burning_duration = stat }
					end,
				},
			}
		end

		return unit
	end

	local Ext = {}

	Ext.__index = Ext

	function Ext:has_keyword(keyword)
		return self.keywords[keyword] ~= nil
	end

	function Ext:add(name, t_, count, stat)
		local template = templates[name]

		fixed.t = t_

		for _ = 1, count or 1 do
			local existing = template.max_stacks and self.stacking[name]

			if existing and existing:stack_count() == existing:max_stacks_cap() then
				if template.refresh_duration_on_stack or template.refresh_start_time_on_stack then
					existing:set_start_time(t_)
				end
			elseif existing then
				existing:add_stack()

				if template.refresh_duration_on_stack or template.refresh_start_time_on_stack or
					template.refresh_duration_on_stacks_increased then
					existing:set_start_time(t_)
				end
			else
				local class = template.class_name == "interval_buff" and IntervalBuff or Buff

				self.ids = self.ids + 1

				local buff = class:new(self.context, template, t_, self.ids, "owner_unit", owner(stat))

				self.buffs[#self.buffs + 1] = buff

				if template.max_stacks then
					self.stacking[name] = buff
				end
			end
		end
	end

	function Ext:refresh(name, t_)
		self.stacking[name]:set_start_time(t_)
	end

	function Ext:add_duration(name, amount)
		self.stacking[name]:add_duration(amount)
	end

	function Ext:set_keyword(keyword, on)
		self.keywords[keyword] = on and true or nil
	end

	local function remove_stack(self, buff)
		if buff:stack_count() > 1 then
			buff:remove_stack()

			return false
		end

		local buffs = self.buffs

		for i = 1, #buffs do
			if buffs[i] == buff then
				table.remove(buffs, i)

				break
			end
		end

		local name = buff:template_name()

		if self.stacking[name] == buff then
			self.stacking[name] = nil
		end

		return true
	end

	function Ext:update(t_, dt)
		local buffs = self.buffs

		fixed.t = t_

		for i = 1, #buffs do
			buffs[i]:update(dt, t_)
		end

		local i = 1

		while buffs[i] do
			local buff = buffs[i]
			local removed = false

			if buff:finished() then
				repeat
					removed = remove_stack(self, buff)
				until removed
			else
				local flagged, last = buff:should_remove_stack()

				if flagged then
					removed = remove_stack(self, buff)

					if not last then
						buff:removed_stack_by_request()
					end
				end
			end

			if not removed then
				i = i + 1
			end
		end
	end

	local function new_ext()
		local ext = setmetatable({ buffs = {}, stacking = {}, keywords = {}, ids = 0 }, Ext)

		ext.context = { unit = MINION, buff_extension = ext, is_server = true, fixed_time_step = 1 / 52 }

		return ext
	end

	return { env = env, Buff = Buff, IntervalBuff = IntervalBuff, templates = templates, new_ext = new_ext }
end

-- Park-Miller, as Scenarios.lcg: rnd(n) is in [0, n).
local function lcg(seed)
	local state = seed % 2147483646 + 1

	return function(n)
		state = state * 48271 % 2147483647

		return state % n
	end
end

-- The templates a conformance run applies: the fixture's that the game makes as a Buff or an
-- IntervalBuff with a fixed interval (a {min, max} interval and a frame offset are drawn from
-- math.random, which the two sides cannot share), synthetic ones aside; sorted.
local function conformance_names(templates)
	local names = {}

	for name, template in pairs(templates) do
		local class = template.class_name

		local fixed = class == "buff" or class == "interval_buff" and type(template.interval) == "number"

		if fixed and not template.synthetic then
			names[#names + 1] = name
		end
	end

	table.sort(names)

	return names
end

local CONFORMANCE_FIELDS = { "_start_time", "_finished", "_duration_progress", "_infinite_duration_enabled",
	"_next_interval_t", "_duration_bonus_multiplier" }

-- The instances in `buffs` by template name, in order.
local function instances_by_name(buffs)
	local by_name = {}

	for i = 1, #buffs do
		local name = buffs[i]._template_name
		local list = by_name[name]

		if not list then
			list = {}
			by_name[name] = list
		end

		list[#list + 1] = buffs[i]
	end

	return by_name
end

-- Runs `count` frames of `script` on the game's buffs and on the game-timing fake from time t0:
-- script(i, game) returns frame i's dt and its events ({ "add", name, count, stat } |
-- { "refresh", name } | { "add_duration", name, amount } | { "keyword", keyword, on }), applied to
-- both before their update at the frame's time. After every frame it compares every instance's
-- stacks, fields and duration(), bit for bit. At every 0.1 s poll the reference's host time of every
-- stacking timed template (Ref.read and Ref.source on the game's buff) is kept; when the template's
-- last stack goes, each poll kept since its last change (an application, a refresh, add_duration, a
-- keyword change for a template that pauses) is held to Ref.host_bounds at every frame it shows, f
-- the longest frame from the poll to the removal. An add_duration in a drain's tail opens the window
-- again but leaves _finished set, which only a new start clears (buff.lua:598-623, 680-700), so the
-- drain goes on as if the window were over: no poll is kept until the next start. No game file calls
-- add_duration_of_stacking_buff. Returns a problem or nil, and the run's numbers: checked (frames
-- checked), windows, drains, phase (frames of drains during their window), old_fails (of those,
-- frames below the bound without the window term, -(n + 1) f), polls and removals.
local function conformance_run(t, world, script, count, t0)
	local Ref = support(t, "timer_reference")
	local fixture_templates = fixture(t, "buff_templates").templates
	local game = world.new_ext()
	local fake = support(t, "fake_buff_extension").new({ templates = fixture_templates, timing = "game" })
	local facts = {}

	for name, template in pairs(world.templates) do
		facts[name] = Ref.facts(template)
	end

	local stats = { checked = 0, windows = 0, drains = 0, phase = 0, old_fails = 0, polls = 0, removals = 0 }
	local times, dts = {}, {}
	-- Per template the polls kept since its last change (false: none to check until the next one).
	local polls, present = {}, {}
	local next_poll = t0
	local reading = {}
	local now = t0

	local function bump(name)
		polls[name] = nil
	end

	local function check_removal(name, e)
		local list = polls[name]

		polls[name] = nil

		if not list then
			return nil
		end

		stats.removals = stats.removals + 1

		local t_end = times[e]

		for k = 1, #list do
			local p = list[k]
			local last = k < #list and list[k + 1].i - 1 or e - 1
			local f = 0

			for x = p.i + 1, e do
				f = math.max(f, dts[x])
			end

			local low, high = Ref.host_bounds(p.kind, p.n, p.j, f, p.I, 0)
			local shown = math.ceil(p.v)

			for x = p.i, last do
				local diff = shown - (t_end - times[x])

				stats.checked = stats.checked + 1

				if p.kind == "window" then
					stats.windows = stats.windows + 1
				else
					stats.drains = stats.drains + 1

					if p.j > 0 then
						stats.phase = stats.phase + 1

						if diff <= -(p.n + 1) * f then
							stats.old_fails = stats.old_fails + 1
						end
					end
				end

				if not (diff > low - 1e-9 and diff < high + 1e-9) then
					return string.format("%s: shown %d at %.4f, removed at %.4f: shown - true %.4f outside " ..
						"(%.4f, %.4f) (polled at %.4f: %s, value %.4f, n %d, j %d, f %.4f)", name, shown, times[x],
						t_end, diff, low, high, times[p.i], p.kind, p.v, p.n, p.j, f)
				end
			end
		end

		return nil
	end

	for i = 1, count do
		local dt, events = script(i, game)

		now = now + dt
		times[i], dts[i] = now, dt

		for _, event in ipairs(events or {}) do
			local kind, name = event[1], event[2]

			if kind == "add" then
				game:add(name, now, event[3], event[4])
				fake:add(name, now, event[3], event[4])
				bump(name)
			elseif kind == "refresh" then
				game:refresh(name, now)
				fake:refresh(name, now)
				bump(name)
			elseif kind == "add_duration" then
				local finished = game.stacking[name]._finished

				game:add_duration(name, event[3])
				fake:add_duration(name, event[3])
				bump(name)

				if finished then
					polls[name] = false
				end
			elseif kind == "keyword" then
				game:set_keyword(name, event[3])
				fake:set_keyword(name, event[3])

				for template_name, f in pairs(facts) do
					if f.pause then
						bump(template_name)
					end
				end
			else
				error("unknown event " .. tostring(kind))
			end
		end

		game:update(now, dt)
		fake:update(now, dt)

		-- Both sides alike, bit for bit.
		local game_lists, fake_lists = instances_by_name(game.buffs), instances_by_name(fake._buffs)

		for name in pairs(fake_lists) do
			if not game_lists[name] then
				return string.format("frame %d (t %.4f): %s only in the fake", i, now, name), stats
			end
		end

		for name, a in pairs(game_lists) do
			local b = fake_lists[name] or {}

			if #a ~= #b then
				return string.format("frame %d (t %.4f): %s has %d instances in the game, %d in the fake", i, now, name,
					#a, #b), stats
			end

			for k = 1, #a do
				local x, y = a[k], b[k]

				if x:stack_count() ~= y:stack_count() then
					return string.format("frame %d (t %.4f): %s stacks %d in the game, %d in the fake", i, now, name,
						x:stack_count(), y:stack_count()), stats
				end

				if x:duration() ~= y:duration() then
					return string.format("frame %d (t %.4f): %s duration() %s in the game, %s in the fake", i, now,
						name, tostring(x:duration()), tostring(y:duration())), stats
				end

				if x:finished() ~= y:finished() then
					return string.format("frame %d (t %.4f): %s finished() %s in the game, %s in the fake", i, now,
						name, tostring(x:finished()), tostring(y:finished())), stats
				end

				for _, field in ipairs(CONFORMANCE_FIELDS) do
					if rawget(x, field) ~= rawget(y, field) then
						return string.format("frame %d (t %.4f): %s.%s %s in the game, %s in the fake", i, now, name,
							field, tostring(rawget(x, field)), tostring(rawget(y, field))), stats
					end
				end
			end
		end

		-- The truth: a stacking template whose instance went.
		for name in pairs(present) do
			if not game.stacking[name] then
				present[name] = nil

				local problem = check_removal(name, i)

				if problem then
					return problem, stats
				end
			end
		end

		for name in pairs(game.stacking) do
			present[name] = true
		end

		-- A poll.
		if now >= next_poll then
			next_poll = now + Ref.POLL
			stats.polls = stats.polls + 1

			for name, buff in pairs(game.stacking) do
				local f = facts[name]

				if f.timed then
					Ref.read(buff, now, reading)

					local class, value = Ref.source(f, reading, "host")

					if class == Ref.EXACT then
						local kind, j = f.drain and "drain" or "window", 0

						if f.drain then
							j = Ref.ticks_before(reading.next, reading.start + reading.duration, f.interval)
						end

						local list = polls[name]

						if list == nil then
							list = {}
							polls[name] = list
						end

						if list then
							list[#list + 1] = { i = i, v = value, kind = kind, n = reading.stacks, j = j,
								I = f.interval or 0 }
						end
					else
						-- Paused (unknown) or at its last frame (none): the kept polls stop here.
						polls[name] = false
					end
				end
			end
		end
	end

	return nil, stats
end

local INFINITE_KEYWORDS = { "infinite_flamer_assault_debuff", "infinite_holy_debuff" }

-- A conformance run's random frames: frame times from 1/165 to 1/30 s, 1/30 s in about a fifth of
-- them and a 0.25-0.35 s hitch in 3 in 100 (as the seeded fights'); applications, three in four of a
-- timed stacking template, with a burning owner's stat for an interval buff with the burning keyword;
-- refreshes and add_duration of a template the game has an instance of; the infinite keywords on and
-- off.
local function random_script(seed, names, templates)
	local rnd = lcg(seed)
	local timed, stacking, burning = {}, {}, {}

	for _, name in ipairs(names) do
		local template = templates[name]

		if template.max_stacks then
			stacking[#stacking + 1] = name

			if template.duration then
				timed[#timed + 1] = name
			end
		end

		for _, keyword in ipairs(template.class_name == "interval_buff" and template.keywords or {}) do
			burning[name] = burning[name] or keyword == "burning"
		end
	end

	local on = {}

	return function(_, game)
		local events = {}

		if rnd(5) == 0 then
			local name = rnd(4) == 0 and names[1 + rnd(#names)] or timed[1 + rnd(#timed)]
			local stat = burning[name] and ({ false, 1.4, 2.6 })[1 + rnd(3)] or nil

			events[#events + 1] = { "add", name, 1 + rnd(3), stat or nil }
		end

		if rnd(30) == 0 then
			local name = stacking[1 + rnd(#stacking)]

			if game.stacking[name] then
				events[#events + 1] = { "refresh", name }
			end
		end

		if rnd(50) == 0 then
			local name = stacking[1 + rnd(#stacking)]

			if game.stacking[name] then
				events[#events + 1] = { "add_duration", name, ({ 0.5, 1, 3 })[1 + rnd(3)] }
			end
		end

		if rnd(150) == 0 then
			local keyword = INFINITE_KEYWORDS[1 + rnd(2)]

			on[keyword] = not on[keyword]
			events[#events + 1] = { "keyword", keyword, on[keyword] }
		end

		local r = rnd(100)
		local dt

		if r < 3 then
			dt = 0.25 + rnd(101) / 1000
		elseif r < 25 then
			dt = 1 / 30
		else
			dt = 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
		end

		return dt, events
	end
end

-- Frames at a steady rate between `low` and `high` fps, with `events` (frame -> events) at the start.
local function steady_script(seed, low, high, events)
	local rnd = lcg(seed)

	return function(i)
		return 1 / (low + rnd(1001) / 1000 * (high - low)), events[i]
	end
end

local function hash(text)
	local h = bit.tobit(2166136261)

	for i = 1, #text do
		h = bit.bxor(h, text:byte(i))
		h = bit.tobit(bit.lshift(h, 24) + h * 403)
	end

	return bit.tohex(h)
end

-- A value written out the same in every process: tables with their keys sorted (numbers before
-- strings), numbers with 17 digits, strings quoted. pairs() alone would not do: the order of string
-- keys changes with each process's string hashes.
local function key_less(a, b)
	local ta, tb = type(a), type(b)

	if ta ~= tb then
		return ta < tb
	end

	return a < b
end

local function canonical(value, out)
	local kind = type(value)

	if kind == "number" then
		out[#out + 1] = string.format("%.17g", value)
	elseif kind == "string" then
		out[#out + 1] = string.format("%q", value)
	elseif kind == "table" then
		local keys = {}

		for k in pairs(value) do
			keys[#keys + 1] = k
		end

		table.sort(keys, key_less)
		out[#out + 1] = "{"

		for i = 1, #keys do
			canonical(keys[i], out)
			out[#out + 1] = "="
			canonical(value[keys[i]], out)
			out[#out + 1] = ","
		end

		out[#out + 1] = "}"
	else
		out[#out + 1] = tostring(value)
	end
end

-- Runs every scenario of a group; fails at the first difference. Returns the frames that showed
-- an indicator, the frames in which a boss widget took the reduced check (the oracle left
-- indicators out) and those of them in which the current boss widget held an indicator that draws
-- nothing (a numbers-only DoT without a value), per scenario name.
local function run_all(t, scenarios)
	local Parity = support(t, "status_parity")
	local shown, overflow, blank = {}, {}, {}

	t.ok(#scenarios > 0, "no scenarios")

	for i = 1, #scenarios do
		local problem, pair = Parity.run(t, scenarios[i])

		if problem then
			t.fail(problem)
		end

		local name = scenarios[i].name .. (scenarios[i].seed and " " .. scenarios[i].seed or "")

		shown[name], overflow[name], blank[name] = pair.shown_frames, pair.boss_overflow_frames,
			pair.boss_overflow_blank_frames
	end

	return shown, overflow, blank
end

local function scenarios_of(t)
	return support(t, "status_scenarios").load(t)
end

-- Every scenario shows an indicator in some frame, except those named in `empty`. A call passes
-- run_all's first result alone, in parentheses: its second (the overflow counts, one for every
-- scenario) would become `empty` and exempt them all.
local function all_shown(t, shown, empty)
	for name, frames in pairs(shown) do
		if not (empty and empty[name]) then
			t.ok(frames > 0, name .. " never showed an indicator")
		end
	end
end

return {
	{ "the oracle is ddf28d8's HealthbarMarker.lua", function(t)
		local text = support(t, "status_mutants").text(t, ORACLE_PATH)

		t.eq(#text, ORACLE_LENGTH, "length")
		t.eq(hash(text), ORACLE_HASH, "FNV-1a hash")
	end },

	{ "the current side's marker is 998ccc2's HealthbarMarker.lua, also the driver's by default", function(t)
		local Parity = support(t, "status_parity")
		local text = support(t, "status_mutants").text(t, FROZEN_PATH)
		local d = support(t, "marker_driver").new(t)

		t.eq(#text, FROZEN_LENGTH, "length")
		t.eq(hash(text), FROZEN_HASH, "FNV-1a hash")
		t.eq(Parity.FROZEN_PATH, FROZEN_PATH, "the pair's current marker")
		t.eq(d.template_path, FROZEN_PATH, "the driver's marker")
		t.eq(d.boss_path, Parity.LIVE_PATH, "the driver's boss bars: the mod's")
	end },

	{ "the icon and colour fixture is what Healthbars.lua builds", function(t)
		local colors = fixture(t, "status_colors")
		local options = { false, "warpfire_color_option_one", "warpfire_color_option_two", "warpfire_color_option_three",
			"warpfire_color_option_four", "warpfire_color_option_five", "not_an_option" }
		local sanctification_options = { false, "sanctification_color_option_one", "sanctification_color_option_two",
			"sanctification_color_option_three", "not_an_option" }

		local function check(warpfire, sanctification)
			local env = t.Env.new({ settings = { warpfire_color_option = warpfire or nil,
				sanctification_color_option = sanctification or nil } })
			local label = tostring(warpfire) .. ", " .. tostring(sanctification)

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
			env:load("Healthbars/scripts/mods/Healthbars/Healthbars.lua")
			t.same(env.mod.textures, colors.textures, "mod.textures")
			t.same(env.mod.colors, colors.colors(warpfire or nil, sanctification or nil), "mod.colors with " .. label)
		end

		for _, option in ipairs(options) do
			check(option, false)
		end

		for _, option in ipairs(sanctification_options) do
			check(false, option)
			check("warpfire_color_option_one", option)
		end

		-- Each option is its own colour: the fixture's three differ.
		local seen = {}

		for _, option in ipairs(sanctification_options) do
			if option and option ~= "not_an_option" then
				local color = colors.colors(nil, option).sanctification
				local key = table.concat(color, ",")

				t.eq(seen[key], nil, option)
				seen[key] = true
			end
		end
	end },

	{ "the buff template fixture holds every template the oracle reads", function(t)
		local templates = fixture(t, "buff_templates").templates
		local oracle = support(t, "status_mutants").text(t, ORACLE_PATH)
		local count = 0

		for _, name in ipairs(TRACKED) do
			local template = templates[name]

			t.ok(oracle:find('"' .. name .. '"', 1, true), name .. " is not in the oracle")
			t.ok(template, name .. " is not in the fixture")
			t.eq(template.name, name)
			t.ok(template.max_stacks, name .. " has no max_stacks")
			t.ok(not template.synthetic, name)
			count = count + 1
		end

		t.eq(count, 35)

		local corrected = support(t, "oracle_corrections").text(t)

		for _, name in ipairs(NEW_7) do
			local template = templates[name]

			t.eq(oracle:find('"' .. name .. '"', 1, true), nil, name .. " is in ddf28d8's oracle")
			t.ok(corrected:find('"' .. name .. '"', 1, true), name .. " is not in the corrected oracle")
			t.ok(template and template.name == name and template.max_stacks and not template.synthetic, name)
		end

		for _, name in ipairs(STAT_NAMES) do
			t.ok(oracle:find('"' .. name .. '"', 1, true), name .. " is not in the oracle")
			t.eq(templates[name], nil, name .. " is a stat name, not a template")
		end

		for name, template in pairs(templates) do
			t.eq(type(template.class_name), "string", name .. ".class_name")
			t.ok(template.synthetic or type(template.source) == "string", name .. " has no source")

			if template.max_stacks_cap then
				t.ok(template.max_stacks and template.max_stacks_cap <= template.max_stacks, name .. ".max_stacks_cap")
			end

			if template.duration then
				t.ok(template.duration > 0, name .. ".duration")
			end
		end
	end },

	{ "the buff template fixture cites the game's lines (game source)", function(t)
		t.need_game_source()

		local source = t.Env.game_source()
		local templates = fixture(t, "buff_templates").templates

		for name, template in pairs(templates) do
			if not template.synthetic then
				local path, line = template.source:match("^(.-):(%d+)$")
				local file = assert(io.open(source .. path, "rb"), path)
				local n, text = 0, nil

				for l in file:lines() do
					n = n + 1

					if n == tonumber(line) then
						text = l

						break
					end
				end

				file:close()
				t.ok(text and text:find("templates." .. name .. " = ", 1, true) == 1,
					string.format("%s: line %s is %q", template.source, line, tostring(text)))
			end
		end
	end },

	{ "the fake buff extension stacks, caps, refreshes and removes like a minion's", function(t)
		local fake = new_fake(t)

		-- A stacking template: one instance, a stack per application up to max_stacks_cap, the start
		-- time refreshed.
		fake:add("bleed", 1, 20)
		t.eq(#fake._buffs, 1)
		t.eq(fake:current_stacks("bleed"), 16)
		t.eq(fake._buffs[1]._template_context.stack_count, 16)
		t.eq(fake._buffs[1]._start_time, 1)
		t.eq(fake._buffs[1]:start_time(), 1)

		-- No cap: stacks count past max_stacks.
		fake:add("increase_damage_taken", 1, 11)
		t.eq(fake:current_stacks("increase_damage_taken"), 11)

		-- At the cap an application only refreshes the start time.
		fake:add("bleed", 1.2)
		t.eq(fake:current_stacks("bleed"), 16)
		t.eq(fake._buffs[1]._start_time, 1.2)

		-- Progress from the start time; a finished buff is removed.
		fake:update(1.95)
		t.near(fake:buff_duration_progress("bleed"), 0.5, 1e-12)
		t.near(fake._buffs[1]._duration_progress, 0.5, 1e-12)
		fake:update(2.75)
		t.eq(fake:current_stacks("bleed"), 0)
		t.eq(fake._stacking_buffs.bleed, nil)

		-- A template without max_stacks gets an instance per application.
		fake:add("minion_weapon_malfunction", 3, 3)
		t.eq(#fake._buffs, 4)
		t.eq(fake:current_stacks("minion_weapon_malfunction"), 0)
		fake:remove("minion_weapon_malfunction")
		t.eq(#fake._buffs, 3)

		-- A removal takes one stack, the last one the instance.
		fake:remove("increase_damage_taken", 10)
		t.eq(fake:current_stacks("increase_damage_taken"), 1)
		fake:remove("increase_damage_taken")
		t.eq(fake._stacking_buffs.increase_damage_taken, nil)
		t.eq(#fake._buffs, 2)

		-- set_progress moves the start time; without expiry a buff stays at 0.
		local held = new_fake(t, { expire = false })

		held:add("rending_debuff", 10, 3)
		held:set_progress("rending_debuff", 0.25, 10)
		t.near(held._buffs[1]._start_time, 10 - 0.75 * 5, 1e-12)
		held:update(30)
		t.eq(held:current_stacks("rending_debuff"), 3)
		t.eq(held:buff_duration_progress("rending_debuff"), 0)
	end },

	{ "the fake buff extension's keywords: constant, conditional, one update late, rebuilt on removal", function(t)
		local fake = new_fake(t)

		fake:add("shock_effect", 0)
		t.eq(fake:has_keyword("electrocuted"), false, "an added buff's keywords wait for the update")
		fake:update(0.1)
		t.eq(fake:has_keyword("electrocuted"), true)
		fake:remove("shock_effect")
		t.eq(fake:has_keyword("electrocuted"), false, "a removal rebuilds the keywords at once")

		fake:add("fixture_conditional_electrocuted", 0.2)
		fake:update(0.2)
		t.eq(fake:has_any_keyword({ "electrocuted", "electrocuted_arc" }), false)
		fake:set_condition("fixture_conditional_electrocuted", true)
		fake:update(0.3)
		t.eq(fake:has_any_keyword({ "electrocuted", "electrocuted_arc" }), true)

		local late = new_fake(t, { delay_keywords = true })

		late:add("warp_fire", 0)
		late:update(0.1)
		t.eq(late:has_keyword("warpfire_burning"), false, "one update late")
		late:update(0.2)
		t.eq(late:has_keyword("warpfire_burning"), true)
		t.ok(late.calls.has_keyword == 2)
	end },

	{ "the fake buff extension's variants: methods only, raw only, hidden fields, a proc buff", function(t)
		local methods = new_fake(t, { variant = "methods_only" })

		methods:add("bleed", 0, 2)

		local buff = methods._buffs[1]

		t.eq(rawget(buff, "_template_name"), nil)
		t.eq(rawget(buff, "_template_context"), nil)
		t.eq(rawget(buff, "_duration_progress"), nil)
		t.eq(buff:template_name(), "bleed")
		t.eq(buff:stack_count(), 2)
		t.eq(methods.calls["buff:template_name"], 1)

		local raw = new_fake(t, { variant = "raw_only" })

		raw:add("bleed", 0, 2)
		t.eq(raw._buffs[1].template_name, nil)
		t.eq(raw._buffs[1]._template_name, "bleed")
		t.eq(raw._buffs[1]._template_context.stack_count, 2)
		t.eq(raw:current_stacks("bleed"), 2)

		local hidden = new_fake(t, { hide_fields = true })

		hidden:add("bleed", 0)
		t.eq(hidden._buffs, nil)
		t.eq(hidden._keywords, nil)
		t.eq(#hidden:buffs(), 1)

		local proc = new_fake(t)

		proc:add("fixture_proc_buff", 0)
		proc:update(2.5)
		t.near(proc._buffs[1]:duration_progress(), 0.5, 1e-12)
		t.eq(proc._buffs[1]._duration_progress, 1, "the raw field is not what a proc buff's method returns")
	end },

	{ "the fake buff extension's template data and context: the raw fields, the getters, set_context", function(t)
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local fake = new_fake(t)

		fake:add("bleed", 0, 3)
		fake:add(banner, 0)

		local bleed, buff = fake:instance("bleed"), fake:instance(banner)

		-- One context and one data table per instance: the raw fields are what the getters return.
		t.ok(buff._template_context == buff:template_context())
		t.ok(buff._template_data == buff:template_data())
		t.ok(buff._template_context ~= bleed._template_context and buff._template_data ~= bleed._template_data)
		t.eq(fake.calls["buff:template_context"], 1)
		t.eq(fake.calls["buff:template_data"], 1)
		t.eq(bleed._template_context.stack_count, 3)
		fake:remove("bleed")
		t.eq(bleed:template_context().stack_count, 2, "the stack count is in the context")

		-- set_context writes a key of every instance's context, which the banner's switch reads.
		local switch = buff._template.conditional_switch_stat_buffs_func

		t.eq(switch(buff._template_data, buff._template_context), 1)
		fake:set_context(banner, "source_unit", "banner_near")
		t.eq(buff._template_context.source_unit, "banner_near")
		t.eq(bleed._template_context.source_unit, nil, "another template's context")
		t.eq(switch(buff:template_data(), buff:template_context()), 2)
		fake:set_context(banner, "source_unit", "banner_far")
		t.eq(switch(buff._template_data, buff._template_context), 1)
		fake:update(1)
		t.eq(buff._template_context.source_unit, "banner_far", "an update keeps the context")
		t.eq(buff._template_context.stack_count, 1)

		-- Without the raw fields, the getters still answer, and set_context reaches them.
		local methods = new_fake(t, { variant = "methods_only" })

		methods:add(banner, 0)
		buff = methods._buffs[1]
		t.eq(rawget(buff, "_template_context"), nil)
		t.eq(rawget(buff, "_template_data"), nil)
		methods:set_context(banner, "source_unit", "banner_near")
		t.eq(buff:template_context().source_unit, "banner_near")
		t.same(buff:template_data(), {})

		local raw = new_fake(t, { variant = "raw_only" })

		raw:add(banner, 0)
		raw:set_context(banner, "source_unit", "banner_near")
		t.eq(raw._buffs[1].template_context, nil)
		t.eq(raw._buffs[1]._template_context.source_unit, "banner_near")
		t.same(raw._buffs[1]._template_data, {})
	end },

	{ "the fake buff extension's default timing: _is_server, duration(), finished(), _next_interval_t not ticking",
		function(t)
		local fake = new_fake(t, { expire = false })

		t.eq(fake._is_server, true, "a host by default")
		t.eq(new_fake(t, { is_server = false })._is_server, false)

		fake:add("bleed_long", 10, 6)

		local bleed = fake:instance("bleed_long")

		-- The template's duration, bit for bit; the first tick an interval after the start, kept with it.
		t.eq(bleed:duration(), 9.5)
		t.eq(fake.calls["buff:duration"], 1)
		t.eq(bleed._duration_bonus_multiplier, 1)
		t.eq(bleed._next_interval_t, 10 + 0.375)
		fake:set_progress("bleed_long", 0.5, 20)
		t.eq(bleed._start_time, 20 - 0.5 * 9.5)
		t.eq(bleed._next_interval_t, 20 - 0.5 * 9.5 + 0.375)

		for k = 1, 40 do
			fake:update(20 + k * 0.1)
		end

		t.eq(bleed._next_interval_t, 20 - 0.5 * 9.5 + 0.375, "never ticks")
		t.eq(bleed:stack_count(), 6, "never drains")
		t.eq(bleed._finished, false)
		fake:update(30)
		t.eq(bleed._finished, true)
		t.eq(bleed:finished(), false, "a draining template is never finished() (interval_buff.lua:56-64)")
		t.eq(bleed:stack_count(), 6)

		-- A plain buff: no interval fields; finished() is _finished.
		fake:add("rending_debuff", 30, 2)

		local rending = fake:instance("rending_debuff")

		t.eq(rawget(rending, "_next_interval_t"), nil)
		t.eq(rawget(rending, "_duration_bonus_multiplier"), nil)
		fake:update(36)
		t.eq(rending:finished(), true)
		fake:add("rending_debuff", 37)
		t.eq(rending._finished, false, "a refresh clears _finished (buff.lua:680-700)")

		-- extra_duration and a burning owner's multiplier in duration() and the progress.
		fake:add_duration("rending_debuff", 3)
		t.eq(rending:duration(), 8)
		t.eq(rending._template_data.extra_duration, 3)
		fake:add_duration("rending_debuff", -3)
		t.eq(rending._template_data.extra_duration, nil, "0 is nil again (buff.lua:598-605)")
		fake:add("holy", 40, 1, 2.6)
		t.eq(fake:instance("holy")._duration_bonus_multiplier, 1 + (2.6 - 1))
		t.eq(fake:instance("holy"):duration(), 1 * (1 + (2.6 - 1)))
		fake:add("bleed", 40, 1, 2.6)
		t.eq(fake:instance("bleed")._duration_bonus_multiplier, 1, "bleed has no burning keyword")
		fake:update(40.65)
		t.near(fake:instance("holy")._duration_progress, 1 - 0.65 / 2.6, 1e-12)

		-- The table interval's mean; 0 with start_interval_on_apply.
		fake:add("psyker_heavy_swings_shock_improved", 41)
		t.eq(fake:instance("psyker_heavy_swings_shock_improved")._next_interval_t, 41, "start_interval_on_apply")

		-- refresh and add_duration need an instance, as the game's.
		t.ok(not pcall(fake.refresh, fake, "warp_fire", 41))
		t.ok(not pcall(fake.add_duration, fake, "warp_fire", 1))
		fake:refresh("bleed_long", 42)
		t.eq(bleed._start_time, 42)
		t.eq(bleed._finished, false)
		t.eq(bleed._next_interval_t, 42 + 0.375, "kept with the start in the default timing")
	end },

	{ "the fake buff extension's game timing: ticks with drift, the drain, the cap, the pause, a client's copy",
		function(t)
		local fake = new_fake(t, { timing = "game" })

		-- Bleed (1.5 s, a tick each 0.5 s) at 3 stacks from t = 0, frames of 0.125 s: the first tick in
		-- the first frame after 0.5, the next 0.5 after that frame; the window ends after 1.5, and from
		-- then each tick takes a stack in its frame.
		fake:add("bleed", 0, 3)

		local bleed = fake:instance("bleed")

		t.eq(bleed._next_interval_t, 0.5)

		local stacks, ticks = {}, {}

		for k = 1, 30 do
			fake:update(k * 0.125, 0.125)
			stacks[k] = fake:current_stacks("bleed")

			if fake:instance("bleed") then
				ticks[k] = bleed._next_interval_t
			end
		end

		t.eq(ticks[4], 0.5, "0.5 < 0.5 is no tick")
		t.eq(ticks[5], 0.625 + 0.5)
		t.eq(ticks[10], 1.25 + 0.5)
		t.eq(bleed._finished, true)
		t.eq(stacks[14], 3, "finished at 1.625, the tick at 1.875")
		t.eq(stacks[15], 2)
		t.eq(stacks[19], 2)
		t.eq(stacks[20], 1, "the next tick at 2.375 + 0.125")
		t.eq(stacks[24], 1)
		t.eq(stacks[25], 0, "the last stack at 3.125, its instance gone")
		t.eq(fake._stacking_buffs.bleed, nil)

		-- A refresh during the drain clears _finished: the drain waits for the new window.
		fake:add("bleed_long", 10, 3)
		fake:update(20, 10)
		t.eq(fake:instance("bleed_long")._finished, true)
		t.eq(fake:current_stacks("bleed_long"), 2, "the first tick after the window")
		fake:update(20.4, 0.4)
		t.eq(fake:current_stacks("bleed_long"), 1)
		fake:refresh("bleed_long", 20.4)
		t.eq(fake:instance("bleed_long")._finished, false)
		fake:update(21, 0.6)
		t.eq(fake:current_stacks("bleed_long"), 1, "no stack goes inside the new window")

		-- At the cap an application renews the start and adds no stack; the implicit cap of a template
		-- without max_stacks_cap (buff_templates.lua:15-17).
		fake:add("rending_debuff", 30, 20)
		t.eq(fake:current_stacks("rending_debuff"), 16)
		fake:add("rending_debuff", 31)
		t.eq(fake:instance("rending_debuff")._start_time, 31)
		fake:add("rending_burn_debuff", 30, 25)
		t.eq(fake:current_stacks("rending_burn_debuff"), 20)

		-- A finished plain buff goes in the update that finishes it, every stack.
		fake:update(36.01, 0.01)
		t.eq(fake._stacking_buffs.rending_debuff, nil)

		-- The pause: flamer_assault while its extension has infinite_flamer_assault_debuff. The first
		-- frame steps the start back to 0.1 s before now, later frames move it by dt.
		fake:add("flamer_assault", 40, 2)
		fake:update(41, 1)
		fake:reset_calls()
		fake:set_keyword("infinite_flamer_assault_debuff", true)
		fake:update(41.5, 0.5)

		local burn = fake:instance("flamer_assault")

		t.eq(burn._infinite_duration_enabled, true)
		t.eq(burn._start_time, 41.5 - (1.5 - 0.1))
		fake:update(41.75, 0.25)
		t.eq(burn._start_time, 41.5 - (1.5 - 0.1) + 0.25)
		t.eq(burn._duration_progress, (4 - (41.75 - burn._start_time)) / 4)
		t.eq(fake.calls.has_keyword, nil, "the template's check is not a getter call the engine's counts see")
		t.eq(fake:has_keyword("infinite_flamer_assault_debuff"), true, "held through the rebuilds")
		t.eq(fake:has_keyword("burning"), true)
		fake:set_keyword("infinite_flamer_assault_debuff", false)
		fake:update(42, 0.25)
		t.eq(burn._infinite_duration_enabled, false)

		-- A client adds nothing itself, and never removes: its copy stays finished.
		local client = new_fake(t, { timing = "game", is_server = false })

		client:add("bleed", 0, 3)
		t.eq(#client._buffs, 0)
		client:rpc_add_buff("rending_debuff", 0)
		client:rpc_add_buff("bleed", 0)
		client:rpc_add_buff("bleed", 0.2)
		t.eq(client:current_stacks("bleed"), 2)
		t.eq(client:instance("bleed")._start_time, 0.2)

		for k = 1, 80 do
			client:update(k * 0.125, 0.125)
		end

		t.eq(client:current_stacks("bleed"), 2)
		t.eq(client:instance("rending_debuff"):finished(), true)
		client:rpc_remove_buff(client:instance("bleed"))
		t.eq(client:current_stacks("bleed"), 1)
		client:rpc_remove_buff(client:instance("rending_debuff"))
		t.eq(client:instance("rending_debuff"), nil)
	end },

	{ "the fake pair: an RPC per stack added or removed, none for renewals, latency and jitter in order, a hot join",
		function(t)
		local Fake = support(t, "fake_buff_extension")
		local templates = fixture(t, "buff_templates").templates
		local pair = Fake.pair({ templates = templates, latency = 0.1 })

		local function kinds(from)
			local list = {}

			for k = from or 1, #pair.sent do
				list[#list + 1] = pair.sent[k].kind
			end

			return table.concat(list, " ")
		end

		pair:add("bleed", 1, 3)
		t.eq(kinds(), "rpc_add_buff rpc_add_buff rpc_add_buff")
		t.eq(pair.sent[1].due, 1 + 0.1)
		pair:update(1, 0)
		t.eq(#pair.client._buffs, 0, "not arrived")
		pair:update(1.1, 0.1)
		t.eq(pair.client:current_stacks("bleed"), 3)
		t.eq(pair.client:instance("bleed")._start_time, 1.1, "the copy starts at the arrival")

		-- To the cap: one message per stack added; the cap's renewals, refresh and add_duration none.
		pair:add("bleed", 1.2, 20)
		t.eq(#pair.sent, 16)
		pair:refresh("bleed", 1.3)
		pair:add_duration("bleed", 2, 1.3)
		t.eq(#pair.sent, 16)
		t.eq(pair.server:instance("bleed")._start_time, 1.3)

		-- Removals: one message per stack; the client keeps its copy until they come.
		local now, removed_at = 1.3, nil

		while pair.server:instance("bleed") or pair:pending() > 0 do
			now = now + 1 / 60
			pair:update(now, 1 / 60)

			if not removed_at and not pair.server:instance("bleed") then
				removed_at = now
				t.ok(pair.client:instance("bleed"), "the client's copy stays until its removal arrives")
			end
		end

		t.eq(select(2, kinds(17):gsub("rpc_remove_buff", "")), 16)
		t.eq(pair.client:instance("bleed"), nil)
		t.ok(now < 20, "the drain's end")

		-- The client's copy of another player's burn has no multiplier; of its own player's, the same.
		pair:add("holy", 20, 1, 2.6)
		pair:add("warp_fire", 20, 1, 1.4, true)
		pair:update(20.1, 0.1)
		t.eq(pair.server:instance("holy"):duration(), 1 + (2.6 - 1))
		t.eq(pair.client:instance("holy"):duration(), 1)
		t.eq(pair.client:instance("warp_fire"):duration(), 8 * (1 + (1.4 - 1)))

		-- Renewed at the cap on the server alone, a plain buff's copy finishes and stays, finished, until
		-- the server's removals arrive.
		pair:add("rending_debuff", 21, 16)
		pair:update(21.1, 0.1)

		local copy, lingered = pair.client:instance("rending_debuff"), 0

		for k = 1, 90 do
			if k == 29 then
				pair:add("rending_debuff", 21.1 + k * 0.1)
				t.eq(pair:pending(), 0, "the cap's renewal sends nothing")
			end

			pair:update(21.1 + k * 0.1, 0.1)

			if pair.server:instance("rending_debuff") and copy:finished() then
				lingered = lingered + 1
				t.eq(pair.client:instance("rending_debuff"), copy)
				t.eq(copy:stack_count(), 16)
			end
		end

		t.ok(lingered >= 25, "frames the copy lingered finished: " .. lingered)
		t.eq(pair.client:instance("rending_debuff"), nil)

		-- A hot join: a new client, each instance in one message, every copy starting at its arrival.
		pair:add("bleed_long", 31, 5)
		pair:add("shock_effect", 31)
		pair:set_keyword("infinite_holy_debuff", true, 31)
		pair:update(31.1, 0.1)

		local old = pair.client
		local sent = #pair.sent

		t.eq(pair.server:instance("warp_fire"), pair.server._buffs[1], "Warpfire burns on (8 x 1.4 s)")
		pair:add("bleed_long", 31.2)
		pair:hot_join(31.2)
		t.ok(pair.client ~= old)
		t.eq(#pair.client._buffs, 0)
		t.eq(kinds(sent + 2), "keyword rpc_add_buff rpc_add_buff_with_stacks rpc_add_buff")
		pair:update(31.3, 0.1)
		t.eq(pair.client:current_stacks("bleed_long"), 6, "the stack in flight is in the join's message")
		t.eq(pair.client:instance("bleed_long")._start_time, 31.3)
		t.eq(pair.client:instance("shock_effect")._start_time, 31.3)
		t.eq(pair.client:has_keyword("infinite_holy_debuff"), true)

		-- Jitter: each message due latency plus up to jitter after it is sent, never before an earlier one.
		local jittered = Fake.pair({ templates = templates, latency = 0.05, jitter = 0.3, seed = 7 })
		local spread, held = false, false

		for k = 1, 200 do
			jittered:add("minion_weapon_malfunction", k * 0.01)
		end

		t.eq(#jittered.sent, 200, "a template without stacks: a message per instance")

		for k = 1, #jittered.sent do
			local m = jittered.sent[k]
			local earlier = k > 1 and jittered.sent[k - 1].due or -math.huge

			t.ok(m.due >= m.sent + 0.05 and m.due >= earlier, "in order")
			t.ok(m.due <= m.sent + 0.35 + 1e-12 or m.due == earlier, "latency plus its draw, or held behind")
			spread = spread or m.due - m.sent > 0.2
			held = held or m.due == earlier
		end

		t.ok(spread and held, "the jitter shows, and holds messages back")
	end },

	{ "the game-timing fake against the game's buff.lua and interval_buff.lua, and the host bounds pinned to them (game source)",
		function(t)
		local world = game_buff_world(t)
		local names = conformance_names(world.templates)
		local totals = { checked = 0, windows = 0, drains = 0, phase = 0, old_fails = 0, removals = 0 }

		t.ok(#names >= 30, "templates: " .. #names)

		-- Random fights: every frame equal, every kept poll within the bounds.
		for seed = 1, 12 do
			local problem, stats = conformance_run(t, world, random_script(seed, names, world.templates), 1500, 100)

			if problem then
				t.fail("seed " .. seed .. ": " .. problem)
			end

			for k in pairs(totals) do
				totals[k] = totals[k] + stats[k]
			end
		end

		t.ok(totals.windows > 1000 and totals.drains > 1000 and totals.removals > 100,
			string.format("windows %d, drains %d, removals %d", totals.windows, totals.drains, totals.removals))

		-- The window phase at a steady 28-32 fps: Phosphor Burn's 36 window ticks and Chordclaw Bleed's
		-- 25 at 18 stacks drift a frame each. Their times hold the bounds with the window term, and
		-- fall below -(n + 1) f, the bound without it.
		for _, case in ipairs({ { "phosphor_burn", 1 }, { "bleed_long", 18 } }) do
			local script = steady_script(3, 28, 32, { { { "add", case[1], case[2] } } })
			local problem, stats = conformance_run(t, world, script, 720, 100)

			if problem then
				t.fail(case[1] .. ": " .. problem)
			end

			t.eq(stats.removals, 1, case[1] .. " ran out")
			t.ok(stats.phase > 200, case[1] .. ": frames in the window phase " .. stats.phase)

			if case[1] == "phosphor_burn" then
				t.ok(stats.old_fails > 0, "the bound without the window term holds, so the run does not pin it")
			end
		end
	end },

	{ "the timer reference: the facts, classes per peer, the combines, the stall counter, the encoding and the bounds",
		function(t)
		local Ref = support(t, "timer_reference")
		local templates = fixture(t, "buff_templates").templates
		local facts = {}

		for name, template in pairs(templates) do
			facts[name] = Ref.facts(template)
		end

		-- Short windows (2 s or less) and the silent points.
		t.eq(facts.bleed.short, true)
		t.eq(facts.holy.short, true)
		t.eq(facts.neurotoxin_interval_buff2.short, true)
		t.eq(facts.bleed_long.short, false)
		t.eq(facts.neurotoxin_interval_buff3.short, false)
		t.eq(facts.rending_debuff.drain, false)
		t.eq(facts.hordes_buff_grenade_explosion_applies_rending_debuff_effect.timed, false)
		t.eq(facts.bleed_long.silent, 18)
		t.eq(facts.flamer_assault.silent, 1)
		t.eq(facts.warp_fire.silent, 1)
		t.eq(facts.neurotoxin_interval_buff3.silent, 2)
		t.eq(facts.rending_debuff_medium.silent, 1)
		t.eq(facts.rending_burn_debuff.silent, 20, "the implicit cap")
		t.eq(facts.increase_damage_received_while_staggered.silent, 8)
		t.eq(facts.psyker_force_staff_quick_attack_debuff.silent, 5)
		t.eq(facts.flamer_assault.pause and facts.holy.pause and not facts.bleed.pause, true)

		-- The sources whose renewals are seen as hits or as stacks alone, the mod's own list, and which hits
		-- those are.
		local own_slots = 0

		for name, slot in pairs(t.Env.new():load("Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua").SLOT) do
			own_slots = own_slots + 1
			t.eq(facts[name] and facts[name].hits, true, name .. "'s hits, slot " .. slot)
		end

		for name, f in pairs(facts) do
			own_slots = own_slots - (f.hits and 1 or 0)
		end

		t.eq(own_slots, 0, "as many as the mod's")
		t.eq(facts.phosphor_burn.single and facts.phosphor_rending_debuff.single and not facts.bleed_long.single, true)

		-- The hits a client heard, by source, after one poll with each source at `stacks`.
		local function heard(stacks, reports)
			local memory, hits = Ref.memory(), {}

			for name in pairs(Ref.RENEWS) do
				Ref.observe(memory, facts[name], { stacks = stacks, start = 0, duration = 5, now = 0 }, false)
			end

			for i, report in ipairs(reports) do
				report.damage, report.result = report.damage or 0, report.result or "damaged"
				Ref.note(memory, report, i)
			end

			for name, own in pairs(memory) do
				hits[name] = own.hit
			end

			return hits
		end

		t.same(heard(1, { { profile = "phosphor_pistol_m1_m1_dmg" },
			{ profile = "phosphor_pistol_m1_m1_dmg", damage = 90, result = "shield_absorbed" },
			{ profile = "phosphor_burning", damage = 90, type = "buff" },
			{ profile = "phosphor_pistol_m1_m1_dmg", damage = 90, type = "buff" } }), {},
			"no damage, a shield, a burn's own tick")
		t.same(heard(1, { { profile = "phosphor_pistol_m1_m1_dmg", damage = 90 },
			{ profile = "phosphor_pistol_backblast_explosion", result = "shield_blocked" } }),
			{ phosphor_burn = 2, phosphor_rending_debuff = 1 }, "a shot, then a backblast on a shield")

		local zealot = { talents = { dauntless_passive_burn_on_melee_hit = 1 } }

		for stacks, expected in pairs({ [7] = {}, [8] = { flamer_assault = 1 }, [10] = { flamer_assault = 2 },
			[12] = { flamer_assault = 3 }, [13] = { flamer_assault = 1 } }) do
			t.same(heard(stacks, { { profile = "default_flamer_assault" }, { profile = "shotgun_assault_burninating" },
				{ profile = "light_combatsword", damage = 1, type = "melee", attacker = zealot },
				{ profile = "light_combatsword", damage = 1, type = "melee" },
				{ profile = "light_combatsword", type = "melee", attacker = zealot } }), expected, "Burn at " .. stacks)
		end

		-- A removal: what was heard before ended by then; what comes after waits an interval and 0.4 s;
		-- another start ends the wait.
		local memory, r_ = Ref.memory(), { stacks = 9, start = 0, duration = 4, now = 1, paused = false }

		Ref.observe(memory, facts.flamer_assault, r_, false)
		Ref.note(memory, { profile = "default_flamer_assault", damage = 0, result = "damaged" }, 1.5)
		r_.now = 2
		Ref.observe(memory, facts.flamer_assault, r_, false)
		t.eq(r_.hit, 1.5)
		r_.stacks, r_.now = 8, 6
		Ref.observe(memory, facts.flamer_assault, r_, false)
		t.eq(r_.hit, nil, "a removal")
		Ref.note(memory, { profile = "default_flamer_assault", damage = 0, result = "damaged" }, 6.1)
		r_.now = 6.8
		Ref.observe(memory, facts.flamer_assault, r_, false)
		t.eq(r_.hit, nil, "0.8 s after it")
		Ref.observe(memory, facts.flamer_assault, r_, true)
		t.ok(math.abs(r_.hit - 2.8) < 1e-9, "0.8 s after it, joined: its window is over")
		r_.now = 7
		Ref.observe(memory, facts.flamer_assault, r_, false)
		t.eq(r_.hit, 6.1, "1 s after it")

		-- Each silent point is at most its template's cap.
		for name, k in pairs(Ref.SILENT_AT) do
			local template = templates[name]

			t.ok(k >= 1 and k <= (template.max_stacks_cap or template.max_stacks), name)
		end

		-- The stall budgets: the largest long-window interval, the start offset and 0.4 s, in polls.
		local function budget(...)
			local list = {}

			for i, name in ipairs({ ... }) do
				list[i] = facts[name]
			end

			return Ref.stall_budget(list)
		end

		t.eq(budget("bleed_long"), 8)
		t.eq(budget("neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3",
			"exploding_toxin_interval_buff"), 9)
		t.eq(budget("phosphor_burn"), 10)
		t.eq(budget("flamer_assault"), 14)
		t.eq(budget("warp_fire"), 17)
		t.eq(budget("bleed"), false, "a short window has none")

		-- With the default fake's N = S + I, T1 - W is 0.35 s for Phosphor Burn and 0.25 s for
		-- Chordclaw Bleed: at progress 1 Phosphor Burn shows 21 (26.10.24 showed 20), at 0.5 11 (10),
		-- and Chordclaw Bleed at 6 stacks and progress 0.5 shows 7 (5).
		local fake = new_fake(t, { expire = false })
		local reading = {}

		local function host(name, now)
			return Ref.text(Ref.encode(Ref.source(facts[name], Ref.read(fake:instance(name), now, reading), "host")))
		end

		fake:add("phosphor_burn", 10)
		fake:set_progress("phosphor_burn", 1, 10)
		t.eq(host("phosphor_burn", 10), "21")
		fake:set_progress("phosphor_burn", 0.5, 30)
		t.eq(host("phosphor_burn", 30), "11")
		fake:add("bleed_long", 10, 6)
		fake:set_progress("bleed_long", 0.5, 40)
		t.eq(host("bleed_long", 40), "7", "4.75 + 0.25 + 5 x 0.375")
		t.eq(fake.calls["buff:duration"], nil, "the reference reads the raw fields")

		-- Host: a window's p x D, nothing at p = 0; a drain without a clock is an estimate; paused.
		local r = { stacks = 3, progress = 0.5, duration = 5, start = 0, next = 0.5, now = 2.5, paused = false }

		t.same({ Ref.source(facts.rending_debuff, r, "host") }, { Ref.EXACT, 2.5 })
		r.progress = 0
		t.same({ Ref.source(facts.rending_debuff, r, "host") }, { Ref.NONE })
		r.progress, r.duration, r.next = 0.5, 4, 3.25
		t.same({ Ref.source(facts.flamer_assault, r, "host") }, { Ref.EXACT, (4.25 - 2.5) + 2 * 0.5 },
			"T1 = 3.25 + ceil(0.75 / 0.5) x 0.5 = 4.25")
		r.next = 4.75
		t.same({ Ref.source(facts.flamer_assault, r, "host") }, { Ref.EXACT, (4.75 - 2.5) + 2 * 0.5 }, "N after W")
		r.now, r.next = 4.7499, 4.7499
		t.same({ Ref.source(facts.flamer_assault, r, "host") }, { Ref.EXACT, Ref.MIN_LEFT + 2 * 0.5 }, "the minimum")
		r.now = nil
		t.same({ Ref.source(facts.flamer_assault, r, "host") }, { Ref.ESTIMATE, 0.5 * 4 + 3 * 0.5 }, "no clock")
		r.paused = true
		t.same({ Ref.source(facts.flamer_assault, r, "host") }, { Ref.UNKNOWN, nil, 0 })
		t.same({ Ref.source(facts.hordes_buff_grenade_explosion_applies_rending_debuff_effect, r, "host") },
			{ Ref.NONE }, "no duration")

		-- Client: a window below K exact, at K unknown with its floor; run out, the least estimate for
		-- 0.6 s, then unknown; a hot-join copy.
		r = { stacks = 7, progress = 0.5, duration = 5, start = 10, now = 12.5, paused = false }
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client") }, { Ref.EXACT, 2.5 })
		r.stacks = 8
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client") }, { Ref.UNKNOWN, nil, 2.5 })
		r.stacks, r.progress, r.now = 1, 0, 15.5
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client") },
			{ Ref.ESTIMATE, Ref.MIN_LEFT, 0 })
		r.stacks = 8
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client") }, { Ref.UNKNOWN, nil, 0 },
			"run out at K, without hits")
		r.stacks, r.now = 1, 15.7
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client") }, { Ref.UNKNOWN, nil, 0 })
		r.progress, r.now = 0.5, 12.5
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client", 10) }, { Ref.UNKNOWN, nil, 0 })
		t.same({ Ref.source(facts.increase_damage_received_while_staggered, r, "client", 9.9) }, { Ref.EXACT, 2.5 })

		-- Client drains: short always an estimate; long below K an estimate, at K unknown, in the tail.
		r = { stacks = 16, progress = 0.5, duration = 1.5, start = 0, now = 1, paused = false }
		t.same({ Ref.source(facts.bleed, r, "client") }, { Ref.ESTIMATE, 0.75 + 16 * 0.5 })
		r.duration, r.stacks = 9.5, 17
		t.same({ Ref.source(facts.bleed_long, r, "client") }, { Ref.ESTIMATE, 4.75 + 17 * 0.375 })
		r.stacks = 18
		t.same({ Ref.source(facts.bleed_long, r, "client") }, { Ref.ESTIMATE, 4.75 + 18 * 0.375 }, "at K with hits")

		local without_hits = {}

		for _, name in ipairs({ "bleed_long", "flamer_assault" }) do
			local copy = {}

			for k, v in pairs(facts[name]) do
				copy[k] = v
			end

			copy.hits, without_hits[name] = false, copy
		end

		t.same({ Ref.source(without_hits.bleed_long, r, "client") }, { Ref.UNKNOWN, nil, 0 })
		r.progress = 0
		t.same({ Ref.source(without_hits.bleed_long, r, "client") }, { Ref.TAIL, 18 * 0.375 })
		r.duration, r.stacks, r.progress = 4, 1, 0.5
		t.same({ Ref.source(without_hits.flamer_assault, r, "client") }, { Ref.UNKNOWN, nil, 0 }, "Burn's K is 1")

		-- Client, a source with hits, at K: from the later of the copy's start and the hit; after a hot join
		-- from a hit alone; run out, the debuff as above, the burn of one stack in its tail, a drain with
		-- room for more (Burn) at what its stacks still need.
		r = { stacks = 1, progress = 0.25, duration = 20, start = 0, now = 15, paused = false }
		t.same({ Ref.source(facts.phosphor_burn, r, "client") }, { Ref.ESTIMATE, 5.55 }, "the copy's own start")
		t.same({ Ref.source(facts.phosphor_rending_debuff, r, "client") }, { Ref.ESTIMATE, 5, 5 })
		r.hit = 12
		t.same({ Ref.source(facts.phosphor_burn, r, "client") }, { Ref.ESTIMATE, 17.55 }, "a hit at 12 s")
		t.same({ Ref.source(facts.phosphor_rending_debuff, r, "client") }, { Ref.ESTIMATE, 17, 5 })
		t.same({ Ref.source(facts.phosphor_rending_debuff, r, "client", 1) }, { Ref.ESTIMATE, 17, 0 }, "a join")
		r.hit = nil
		t.same({ Ref.source(facts.phosphor_burn, r, "client", 1) }, { Ref.UNKNOWN, nil, 0 }, "a join without a hit")
		r.hit, r.start = 12, 13
		r.progress = 0.9
		t.same({ Ref.source(facts.phosphor_burn, r, "client") }, { Ref.ESTIMATE, 18.55 }, "a hit before the start")
		r.hit, r.start, r.progress, r.now = 12, 0, 0, 32.5
		t.same({ Ref.source(facts.phosphor_burn, r, "client") }, { Ref.TAIL, 0.55 })
		t.same({ Ref.source(facts.phosphor_rending_debuff, r, "client") }, { Ref.ESTIMATE, Ref.MIN_LEFT, 0 })
		r.now = 32.7
		t.same({ Ref.source(facts.phosphor_rending_debuff, r, "client") }, { Ref.UNKNOWN, nil, 0 })

		r = { stacks = 12, progress = 0, duration = 4, start = 0, now = 9, hit = 2, paused = false }
		t.same({ Ref.source(facts.flamer_assault, r, "client") }, { Ref.ESTIMATE, 6 }, "12 stacks still need 6 s")

		-- Combines: the minimum with floors, the maximum.
		local E, U, N, X, T = Ref.EXACT, Ref.UNKNOWN, Ref.NONE, Ref.ESTIMATE, Ref.TAIL

		t.same({ Ref.combine("min", { { E, 3 }, { U, nil, 4 } }) }, { E, 3 })
		t.same({ Ref.combine("min", { { E, 5 }, { U, nil, 4 } }) }, { U })
		t.same({ Ref.combine("min", { { N }, { E, 2 } }) }, { E, 2 })
		t.same({ Ref.combine("min", { { E, 3 }, { X, 9, 4 } }) }, { E, 3 }, "before the estimate's least")
		t.same({ Ref.combine("min", { { E, 3 }, { X, 9, 2 } }) }, { X, 3 }, "perhaps after it")
		t.same({ Ref.combine("min", { { E, 3 }, { X, 2, 1 } }) }, { X, 2 })
		t.same({ Ref.combine("min", { { X, 2, 1 }, { U, nil, 2.5 } }) }, { X, 2 })
		t.same({ Ref.combine("min", { { X, 3, 1 }, { U, nil, 2.5 } }) }, { U })
		t.same({ Ref.combine("min", { { N } }) }, { N })
		t.same({ Ref.combine("max", { { E, 3 }, { E, 7 } }) }, { E, 7 })
		t.same({ Ref.combine("max", { { X, 3 }, { E, 7 } }) }, { X, 7 })
		t.same({ Ref.combine("max", { { T, 3 }, { E, 7 } }, false) }, { X, 7 })
		t.same({ Ref.combine("max", { { T, 3 }, { E, 7 } }, true) }, { U })
		t.same({ Ref.combine("max", { { U }, { E, 7 } }) }, { U })

		-- The stall counter: set at the first tail poll, down to 0 (unknown), again on a change, false
		-- outside the tail; an inactive entry starts it again.
		local state, seen = Ref.new_stall(), {}

		for k = 1, 10 do
			seen[k] = Ref.stall(state, true, 5, 3)
		end

		t.same(seen, { false, false, false, true, true, true, true, true, true, true })
		t.eq(Ref.stall(state, true, 4, 3), false, "the sum changed")
		t.eq(state.counter, 3)
		Ref.stall(state, false, 4, 3)
		t.eq(state.counter, false)
		Ref.stall(state, true, 4, 3)
		Ref.stall(state, true, 4, 3)
		Ref.stall_inactive(state)
		t.eq(Ref.stall(state, true, 4, 3), false)
		t.eq(state.counter, 3)

		-- The encoding and its text: never "0".
		t.eq(Ref.text(Ref.encode(N)), "")
		t.eq(Ref.text(Ref.encode(U)), "?")
		t.eq(Ref.text(Ref.encode(E, 0.0001)), "1")
		t.eq(Ref.text(Ref.encode(E, 2)), "2")
		t.eq(Ref.text(Ref.encode(X, 2.01)), "~3")
		t.eq(Ref.text(Ref.encode(X, Ref.MIN_LEFT)), "~1")

		-- The host bounds.
		t.same({ Ref.host_bounds("window", 1, 0, 0.02, 0, 0.3) }, { -0.32, 1 + 0.1 + 0.02 })
		t.same({ Ref.host_bounds("drain", 3, 0, 0.02, 0.5) }, { -4 * 0.02, 1 + 0.1 + 0.02 })
		t.same({ Ref.host_bounds("drain", 3, 5, 0.02, 0.5) }, { -9 * 0.02, 1 + 0.1 + 0.02 + 0.5 })

		-- The truth log: the frame a template's last stack went.
		local log = Ref.log()
		local server = new_fake(t, { timing = "game" })

		server:add("bleed", 0, 2)

		for k = 1, 40 do
			server:update(k * 0.125, 0.125)
			log:frame(k * 0.125, server._buffs)
		end

		t.eq(log:end_after("bleed", 0), 2.5, "1.875 and 2.5 at 0.125 s frames")
		t.eq(log:end_after("bleed", 2.5), nil)
	end },

	{ "the pair's context event sets a key of a buff's template context", function(t)
		local Parity = support(t, "status_parity")
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local pair = Parity.new(t, { fake = { expire = false } })

		t.eq(pair:step(1 / 60, { { "add", banner }, { "add", "ogryn_recieve_damage_taken_increase_debuff" } }), nil)
		t.eq(pair:step(1 / 60, { { "context", banner, "source_unit", "banner_near" } }), nil)
		t.eq(pair.fake:instance(banner)._template_context.source_unit, "banner_near")
		t.eq(pair:step(1 / 60, { { "context", banner, "source_unit", false } }), nil)
		t.eq(pair.fake:instance(banner)._template_context.source_unit, false)

		for _ = 1, 20 do
			t.eq(pair:step(1 / 60), nil)
		end

		t.ok(pair:replay():find('{ "context", "' .. banner .. '", "source_unit", false }', 1, true), pair:replay())
	end },

	{ "the oracle's intended corrections apply in order, each exactly once, and one can be left out", function(t)
		local Corrections = support(t, "oracle_corrections")
		local Mutants = support(t, "status_mutants")
		local oracle = Mutants.text(t, ORACLE_PATH)

		t.eq(Corrections.LEGACY_PATH, ORACLE_PATH)
		t.ok(Corrections.text(t) == Corrections.apply(t, oracle, Corrections.LIST), "Corrections.text")

		for _, correction in ipairs(Corrections.LIST) do
			t.eq(type(correction.name), "string")
			t.eq(type(correction.commit), "string", correction.name)
			t.eq(type(correction.scenarios), "string", correction.name)
			t.ok(type(correction.edits) == "table" and #correction.edits > 0, correction.name)
		end

		-- A list of two: in order (the second edits the first's text), one left out by name.
		local list = {
			{ name = "first", commit = "x", scenarios = "B", edits = { { "local DEBUFF_DEFS = {\n", "local DEBUFF_DEFS = {\n-- one\n" } } },
			{ name = "second", commit = "x", scenarios = "B", edits = { { "-- one\n", "-- one\n-- two\n" } } },
		}

		t.ok(Corrections.apply(t, oracle, list):find("local DEBUFF_DEFS = {\n-- one\n-- two\n", 1, true))
		t.ok(Corrections.apply(t, oracle, list, "second") == Corrections.apply(t, oracle, { list[1] }))
		t.raises(function()
			Corrections.apply(t, oracle, list, "first")
		end, "oracle correction second")
		t.raises(function()
			Corrections.apply(t, oracle, list, "third")
		end, "no oracle correction third")
		t.raises(function()
			Corrections.apply(t, oracle, { { name = "twice", edits = { { "local ", "local  " } } } })
		end, "oracle correction twice")
	end },

	{ "each intended correction applies exactly once and is needed: without it its scenarios fail", function(t)
		local Corrections = support(t, "oracle_corrections")
		local Parity = support(t, "status_parity")
		local fixed = scenarios_of(t).fixed(t)
		local names = {}

		t.eq(type(Corrections.text(t)), "string", "every correction applies exactly once")

		for _, correction in ipairs(Corrections.LIST) do
			t.eq(names[correction.name], nil, "a second correction named " .. correction.name)
			names[correction.name] = true

			local scenarios = {}

			for _, scenario in ipairs(fixed) do
				if scenario.name:sub(1, #correction.scenarios) == correction.scenarios then
					scenarios[#scenarios + 1] = scenario
				end
			end

			t.ok(#scenarios > 0, correction.name .. ": no scenarios named " .. correction.scenarios)

			-- With the correction they pass (groups A to H run them); without it one of them fails.
			local failed = false

			for _, scenario in ipairs(scenarios) do
				if Parity.run(t, scenario, { skip_correction = correction.name }) then
					failed = true

					break
				end
			end

			t.ok(failed, correction.name .. " is not needed: its scenarios pass without it")
		end
	end },

	{ "the test env: ScriptUnit.extension returns nil, and sources replace a file", function(t)
		local env = t.Env.new({ sources = { ["Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures.lua"] =
			"return 'replaced'" } })

		t.eq(env.G.ScriptUnit.extension("nobody", "buff_system"), nil)
		t.eq(env.G.ScriptUnit.has_extension("nobody", "buff_system"), nil)
		t.eq(env:load("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures.lua"), "replaced")
		t.eq(env.mod:io_dofile("Healthbars/scripts/mods/Healthbars/HealthbarsEnemyFeatures"), "replaced")
	end },

	{ "the test env's clocks: every timer, a gameplay clock of its own (an offset and a pause), none", function(t)
		local env = t.Env.new()
		local time = env.G.Managers.time

		env.t = 5
		t.eq(time:has_timer("gameplay"), true)
		t.eq(time:has_timer("main"), true)
		t.eq(time:time("gameplay"), 5)
		t.eq(time:time("main"), 5)

		env:set_gameplay_clock({ offset = 100, pause_from = 10, pause_to = 12 })
		t.eq(time:time("gameplay"), 105)
		t.eq(time:time("main"), 5)
		t.eq(time:time("ui"), 5)
		env.t = 11
		t.eq(time:time("gameplay"), 110, "held in the pause")
		env.t = 13
		t.eq(time:time("gameplay"), 111, "behind by the pause after it")
		t.eq(env:gameplay_time(), 111)

		env:set_gameplay_clock(false)
		t.eq(time:has_timer("gameplay"), false)
		t.eq(time:has_timer("main"), true)
		t.ok(not pcall(time.time, time, "gameplay"))
		t.eq(time:time("main"), 13)

		env:set_gameplay_clock(nil)
		t.eq(time:time("gameplay"), 13)
	end },

	{ "the marker driver changes settings in Healthbars.lua's order", function(t)
		local Driver = support(t, "marker_driver")
		local colors = fixture(t, "status_colors")
		local d = Driver.new(t, { settings = { bleed_display = "stacks" }, full_debug = true })
		local mod = d.env.mod
		local before = mod.colors
		local stagger_cache = mod._stagger_end_times

		t.same(mod.textures, colors.textures)
		t.same(mod.colors.warpfire, { 255, 80, 160, 255 })

		d:set("warpfire_color_option", "warpfire_color_option_five")
		t.ok(mod.colors ~= before, "refresh_colors builds a new table")
		t.same(mod.colors.warpfire, { 255, 138, 43, 226 })
		t.eq(mod._psykhanium_full_debug_display, true, "the Psykhanium flags after the colours")
		t.eq(mod._stagger_end_times, stagger_cache)

		d:set("stagger", true)
		t.ok(mod._stagger_end_times ~= stagger_cache, "fresh Stagger caches")

		d:set_full_debug(false)
		t.eq(mod._psykhanium_full_debug_display, false)
	end },

	{ "the marker driver advances the gameplay clock the Stagger source reads", function(t)
		local Driver = support(t, "marker_driver")
		local Parity = support(t, "status_parity")
		local d = Driver.new(t, { template_path = ORACLE_PATH, breed = Parity.BREEDS.executor,
			buff_extension = new_fake(t), settings = { stagger = true, stagger_display = "time" },
			features = { show_debuffs = true } })

		d:frames(3, 1 / 60)
		d:stagger("end", 0.5)
		d:frames(12, 1 / 60)
		t.eq(d.content.status_icon_1, d.env.mod.textures.stagger)
		t.eq(d.content.status_stacks_1, "1")
		d:frames(30, 1 / 60)
		t.eq(d.content.status_icon_1, nil, "Stagger ends with the clock")
		t.eq(d.env.mod._stagger_end_times[d.unit], nil)
	end },

	{ "the pair leaves out only the dead content keys the oracle still writes", function(t)
		local Parity = support(t, "status_parity")
		local pair = Parity.new(t)

		t.same(Parity.LEGACY_ONLY_CONTENT, { brittleness_show_icon = true, brittleness_show_text = true,
			brittleness_icon = true, brittleness_text = true })
		t.same(pair.exclude, Parity.LEGACY_ONLY_CONTENT)
		t.eq(pair.legacy.content.brittleness_text, "")
		t.eq(pair.legacy.content.brittleness_show_icon, false)

		for key in pairs(Parity.LEGACY_ONLY_CONTENT) do
			t.eq(pair.new.content[key], nil, key)
		end

		t.eq(pair:step(1 / 60), nil)
	end },

	{ "group A: every indicator in every display mode", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_a(t))))
	end },

	{ "group B: combinations", function(t)
		local shown, overflow = run_all(t, scenarios_of(t).group_b(t))

		all_shown(t, shown)

		-- The jammed gunner's single row of 15 on the second boss bar, which the oracle cut at 8.
		for _, numbers_only in ipairs({ "false", "true" }) do
			local name = "B everything at once, numbers_only=" .. numbers_only

			t.ok((overflow[name] or 0) > 0, name .. ": frames beyond the oracle's slots: " .. tostring(overflow[name]))
		end
	end },

	{ "group C: settings timing", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_c(t))))
	end },

	{ "group D: lifecycle", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_d(t))))
	end },

	{ "group E: breeds", function(t)
		-- Neither Brittleness nor Weapon Malfunction applies to a Poxwalker.
		all_shown(t, run_all(t, scenarios_of(t).group_e(t)), { ["E breed chaos_poxwalker"] = true })
	end },

	{ "group F: Stagger", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_f(t))))
	end },

	{ "group G: boss bars", function(t)
		all_shown(t, (run_all(t, scenarios_of(t).group_g(t))))
	end },

	{ "group H: boss targets of their own trading the boss bars", function(t)
		local Parity = support(t, "status_parity")
		local scenarios = scenarios_of(t).group_h(t)

		t.ok(#scenarios >= 4)

		local on_demand_shown = 0

		for _, scenario in ipairs(scenarios) do
			local problem, pair = Parity.run(t, scenario)

			if problem then
				t.fail(problem)
			end

			t.eq(#pair.unit_fakes, scenario.options.boss_units, scenario.name)
			t.ok(pair.boss_shown_frames > scenario.frames / 2, scenario.name .. " showed its boss bars in " ..
				pair.boss_shown_frames .. " frames")

			-- The 228-wide bars at the on-demand bars' offsets: on the current side the definition
			-- Healthbars.lua makes for them (its node), on the oracle's its own.
			for i, spec in ipairs(scenario.options.bosses) do
				local boss = pair.bosses[i]

				t.eq(boss.new.scenegraph_id, spec.scenegraph or "health_bar", scenario.name .. ", boss " .. i)
				t.eq(boss.legacy.scenegraph_id, "health_bar", scenario.name .. ", boss " .. i)

				if spec.scenegraph then
					on_demand_shown = on_demand_shown + boss.shown_frames
				end
			end
		end

		t.ok(on_demand_shown > 100, "frames the on-demand bars' widgets showed: " .. on_demand_shown)
	end },

	{ "the pair's boss units: each target on its own unit, events reach only theirs", function(t)
		local Parity = support(t, "status_parity")
		local pair = Parity.new(t, { bosses = { { 640, 0 }, { 305, -167.5 } }, boss_units = 2,
			boss_targets = { Parity.BREEDS.plague_ogryn, Parity.BREEDS.captain }, fake = { expire = false } })

		t.eq(pair.targets.legacy[1].unit, "boss_unit_1")
		t.eq(pair.targets.new[2].unit, "boss_unit_2")
		t.eq(pair.new.env.units.boss_unit_2.buff_system, pair.unit_fakes[2])
		t.eq(pair.legacy.env.units.boss_unit_1.unit_data_system.breed(), Parity.BREEDS.plague_ogryn)

		t.eq(pair:step(1 / 60, { { "add", "bleed", 3, unit = 2 } }), nil)
		t.eq(pair.unit_fakes[2]:current_stacks("bleed"), 3)
		t.eq(pair.unit_fakes[1]:current_stacks("bleed"), 0)
		t.eq(pair.fake:current_stacks("bleed"), 0, "the marker's unit")

		t.eq(pair:step(1 / 60, { { "despawn", unit = 1 } }), nil)
		t.eq(pair.new.G.ALIVE.boss_unit_1, nil)
		t.eq(pair.legacy.G.ALIVE.boss_unit_1, nil)
		t.eq(pair.new.G.ALIVE.boss_unit_2, 1)
		t.ok(pair:replay():find("unit = 1", 1, true), "the replay names the unit")
		t.raises(function()
			pair:apply({ "set", "bleed", true, unit = 1 })
		end, "takes no unit")
	end },

	{ "group R: seeded random runs", function(t)
		local seeds = tonumber(os.getenv("HB_PARITY_SEEDS") or "") or 40
		local scenarios = scenarios_of(t)
		local runs = scenarios.fuzz(t, seeds, 600)

		-- Seed 176 blanks a numbers-only DoT on a lower row while the oracle's row of 8 overflows.
		if seeds < 176 then
			runs[#runs + 1] = scenarios.fuzz(t, 1, 600, 176)[1]
		end

		local shown, overflow, blank = run_all(t, runs)
		local frames = 0

		all_shown(t, shown)

		-- The even seeds move their boss bar into a lower row, whose single row the oracle cut at 8.
		for _, count in pairs(overflow) do
			frames = frames + count
		end

		t.ok(frames > 0, "frames beyond the oracle's slots: " .. frames)

		-- Pinned (increment 13's 331 and 5, which increment 14's timer model keeps, and two more from its
		-- third generator's draws): frames 379 to 383, where Chordclaw Bleed's display has just switched
		-- to Time (s) (frame 379) and the boss state, whose next poll is in frame 384, holds no time for it
		-- yet; and frames 81 and 82 the same for Bleed's, which the third generator switches to Time (s)
		-- at frame 81. They are not drains' tails, which now always count their stacks down on a host.
		t.eq(overflow["R fuzz 176"], 331, "seed 176: frames beyond the oracle's slots")
		t.eq(blank["R fuzz 176"], 7, "seed 176: frames of them with a numbers-only DoT that draws nothing")
	end },

	-- S10: increment 14's display values come from a third generator of their own, so every seeded
	-- run keeps the draws of the first generator and of increment 13's second (Sanctification's). One
	-- FNV-1a hash over every seeded run the tests make (group R's 40 seeds and seed 176, the forced
	-- schedule's 12, the R3 twin's 40 host and 40 client runs): its options (the breed by name), its
	-- frame times and its events, those of the third generator left out. db47550 and 34ab331 give the
	-- same hash over all their events.
	{ "the seeded runs keep their draws: options, frame times and the first two generators' events as db47550's (S10)",
		function(t)
		local Scenarios = scenarios_of(t)
		local parts, runs, events, added = {}, 0, 0, 0

		for _, spec in ipairs({ { 40, 600, 1 }, { 1, 600, 176 }, { 12, 300, 1001 }, { 40, 400, 4001 },
			{ 40, 400, 5001 } }) do
			for _, run in ipairs(Scenarios.fuzz(t, spec[1], spec[2], spec[3])) do
				local options = {}

				for k, v in pairs(run.options) do
					options[k] = v
				end

				options.breed = run.options.breed.name
				runs = runs + 1
				parts[#parts + 1] = "R " .. run.seed .. " " .. run.frames .. " "
				canonical(options, parts)
				parts[#parts + 1] = "\n"

				for f = 1, run.frames do
					local list = run.events[f]

					parts[#parts + 1] = string.format("%d %.17g", f, run.dt(f))

					for i = 1, list and #list or 0 do
						local event = list[i]

						if run.added_events[event] then
							-- The third generator draws after every other event of its frame.
							t.eq(i, #list, "seed " .. run.seed .. ", frame " .. f .. ": the third generator's last")
							t.ok(event[1] == "set" and event[2]:find("_display$"), "a display setting")
							added = added + 1
						else
							parts[#parts + 1] = " "
							canonical(event, parts)
							events = events + 1
						end
					end

					parts[#parts + 1] = "\n"
				end
			end
		end

		t.eq(runs, 133, "seeded runs")
		t.eq(events, 29253, "events of the first two generators")
		t.ok(added > 1000, "events of the third: " .. added)
		t.eq(hash(table.concat(parts)), "f3ed9685", "FNV-1a hash")
	end },

	{ "the forced schedule makes the oracle poll in the frames the current side polled", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local scheduled = Mutants.scheduled(false)
		local sources = Mutants.sources(t, scheduled)
		local runs = Scenarios.fuzz(t, 12, 300, 1001)

		for _, scenario in ipairs(Scenarios.group_b(t)) do
			runs[#runs + 1] = scenario
		end

		for _, scenario in ipairs(Scenarios.group_g(t)) do
			runs[#runs + 1] = scenario
		end

		local forced_polls, free_differences = 0, 0

		for i, scenario in ipairs(runs) do
			local function setup(pair)
				local rnd = Scenarios.lcg(i * 31)
				local first = setmetatable({}, { __mode = "k" })

				pair.new.G.HB_TEST_SCHEDULE = function()
					return rnd(10) < 3
				end
				pair.new.G.HB_TEST_BOSS_SCHEDULE = function(state)
					if not first[state] then
						first[state] = true

						return true
					end

					return rnd(10) < 3
				end
			end

			local problem, pair = Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources,
				setup = setup })

			if problem then
				t.fail(problem)
			end

			t.eq(pair.forced, true, "auto switches to the forced schedule")
			forced_polls = forced_polls + pair.polls

			-- Without the forcing the same runs differ: the schedule is what makes them equal.
			if Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources, setup = setup,
				schedule = "free" }) then
				free_differences = free_differences + 1
			end
		end

		t.ok(forced_polls > 1000, "forced polls: " .. forced_polls)
		t.ok(free_differences > #runs / 2, "free runs that differ: " .. free_differences .. " of " .. #runs)
	end },

	{ "the forced schedule catches a poll the current side did not count", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local scheduled = Mutants.scheduled(true)
		local sources = Mutants.sources(t, scheduled)
		local caught = false

		for i, scenario in ipairs(Scenarios.group_b(t)) do
			local function setup(pair)
				local rnd = Scenarios.lcg(i * 31)

				pair.new.G.HB_TEST_SCHEDULE = function()
					return rnd(10) < 3
				end
				pair.new.G.HB_TEST_BOSS_SCHEDULE = function()
					return true
				end
			end

			if Parity.run(t, scenario, { new_path = scheduled.path, new_sources = sources, setup = setup }) then
				caught = true

				break
			end
		end

		t.ok(caught, "a miscounted poll went unnoticed")
	end },

	{ "every planted defect in the oracle is caught", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)

		for _, mutant in ipairs(Mutants.LEGACY) do
			t.ok(Mutants.run(t, Parity, Scenarios, mutant), "survived: " .. mutant.name)
		end
	end },

	{ "every planted defect in the engine, the layout and their use by 998ccc2's marker file and HealthbarsCore.lua is caught", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local mutants = {}

		for _, list in ipairs({ Mutants.ENGINE, Mutants.MARKER, Mutants.BOSS }) do
			for _, mutant in ipairs(list) do
				mutants[#mutants + 1] = mutant
			end
		end

		t.ok(#Mutants.MARKER >= 4)
		t.ok(#Mutants.BOSS >= 2)

		for _, mutant in ipairs(mutants) do
			t.ok(Mutants.run(t, Parity, Scenarios, mutant), "survived: " .. mutant.name)
		end
	end },

	{ "the reduced boss check's count catches a boss bar that leaves indicators out, and only the count", function(t)
		local Parity = support(t, "status_parity")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)
		local mutant = Mutants.DROPPING

		local problem = Mutants.run(t, Parity, Scenarios, mutant)

		t.ok(problem and problem:find("occupied, %d+ active %(overflow%)") ~= nil,
			"the count catches it: " .. tostring(problem))

		Parity.overflow_count = false
		problem = Mutants.run(t, Parity, Scenarios, mutant)
		Parity.overflow_count = true
		t.eq(problem, nil, "without the count it survives")
	end },

	{ "a mutant whose code is not there exactly once is an error", function(t)
		local Mutants = support(t, "status_mutants")

		t.raises(function()
			Mutants.apply("a b a", { { "a", "c" } })
		end, "occurs 2 times")
		t.raises(function()
			Mutants.apply("a b", { { "x", "c" } })
		end, "occurs 0 times")
		t.eq(Mutants.apply("a b", { { "b", "c" } }), "a c")
	end },
}
