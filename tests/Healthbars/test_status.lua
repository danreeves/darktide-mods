-- The status engine, HealthbarsStatus.lua, on its own (support/status_engine.lua) and next to the
-- status indicators' oracle (support/status_probe.lua), as before the marker file used it.
--
-- The registry against the buff template fixture and the settings (UT-09), values worked out by
-- hand (UT-10), how a poll reads the buff list and what it allocates and keeps (UT-11), the cached
-- texts and an estimate's "~" turned off (UT-15), the signature's percent guard over every reachable Increased damage taken value,
-- the change detection's two baselines, settings resolution, state reuse, Status.step, the poll's
-- short path for an enemy with nothing on it (D2: its guards with planted defects, and against the
-- full path), the schedule helpers (also through the marker file, support/marker_driver.lua), the
-- indicators on 30 markers (998ccc2's marker file) and 3 boss bars (the core) allocating nothing
-- over 1,000 frames (their poll ticks, slot writes and boss bar indicators, which the engine's own
-- allocation test does not run), and the core's function fields that hand out the engine. Then the
-- engine polled in the oracle's poll frames over the parity scenarios
-- (the oracle's entries, signature changes and slot contents), and planted defects in the engine
-- (support/status_mutants.lua, Mutants.ENGINE) that this must catch.
--
-- Increment 14's timer model (#157), on a host: Time (s) case by case against the reference model
-- (support/timer_reference.lua) and worked-out numbers (UT-12), with the game's buff timing (the
-- fake's timing = "game": a Phosphor Burn's drifting ticks, random fights against the removals the
-- game makes, within the host's bounds and never "0"), the gameplay clock read once per poll, the
-- peer (the extension's _is_server, Status.set_peer), the pause, the timer's own field check, the
-- off-costs-nothing twin against db47550's engine (fixtures/legacy/, pinned: the same bytecodes per
-- poll, states, calls and counters, and no read of a field only the timer reads), and the main
-- chunk's locals and Status.refresh's upvalues within LuaJIT's limits.
--
-- Bleed, Burn, Warpfire and Toxin (#159): the registry times them as support/timed_registry.lua did
-- for the client tests, and on a host their drains with the game's ticks, Burn's multiplier and
-- pause, Toxin's last template, Warpfire's stacks by default.
--
-- On a client (#157): Time (s) case by case against the reference (UT-12; Bleed, Burn, Warpfire and
-- Toxin timed as increment 14 gives them, support/timed_registry.lua), the silent points, a copy whose
-- removal does not come, the server's truth over the fake pair with latency, jitter and the
-- appliers' start offsets (the client's bounds, no "?" while a drain goes on), never "0" on either
-- peer with every event and hot joins, the hot-join mark (copies that came with a join unknown until
-- a stack add after it, with the pair and in a fuzz), one load hosting and then joining, a client's
-- polls allocating nothing, and the client mutants (Mutants.CLIENT).
--
-- The warning before an effect's end (#160): worked out by hand with its planted defects (Mutants.warning_check and
-- WARNING), each of its five effects in each display mode against what Time (s) gives, on against off in random
-- fights with the reference's times, off by default at no cost, and no allocation.

local ORACLE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

local function new_engine(t, options)
	return support(t, "status_engine").new(t, options)
end

local function scenarios_of(t)
	return support(t, "status_scenarios").load(t)
end

-- db47550's HealthbarsStatus.lua (increment 13), frozen (byte for byte
-- `git show db47550:Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua`): the engine before
-- increment 14's timer model, which S2's twin runs beside this one. Length and FNV-1a hash of its
-- text with LF line ends, pinned as test_status_parity.lua pins its oracles.
local DB47550_PATH = "tests/Healthbars/fixtures/legacy/HealthbarsStatus_db47550.lua"
local DB47550_LENGTH, DB47550_HASH = 84513, "8e0dc57a"

-- A file's text with LF line ends.
local function file_text(t, path)
	return support(t, "status_mutants").text(t, path)
end

local function fnv1a(text)
	local h = bit.tobit(2166136261)

	for i = 1, #text do
		h = bit.bxor(h, text:byte(i))
		h = bit.tobit(bit.lshift(h, 24) + h * 403)
	end

	return bit.tohex(h)
end

-- The upvalue `name` of function `fn`, or nil.
local function upvalue(fn, name)
	for k = 1, debug.getinfo(fn, "u").nups do
		local key, value = debug.getupvalue(fn, k)

		if key == name then
			return value
		end
	end

	return nil
end

-- The fields only the timer model reads, of a buff extension and of a buff.
local TIMER_FIELDS = { _is_server = true, _start_time = true, _next_interval_t = true, _infinite_duration_enabled = true }

-- A proxy of buff extension `fake` whose buffs are proxies too, each counting in `reads` every read of
-- a field only the timer model reads; every other read goes to the real one. Allocates.
local function proxy_of(fake, reads)
	local function proxy(real)
		return setmetatable({}, { __index = function(_, key)
			if TIMER_FIELDS[key] then
				reads[key] = (reads[key] or 0) + 1
			end

			return real[key]
		end })
	end

	local buffs = {}

	for k = 1, #fake._buffs do
		buffs[k] = proxy(fake._buffs[k])
	end

	local ext = proxy(fake)

	rawset(ext, "_buffs", buffs)

	return ext
end

-- The entries in placement order: 26.10.24's DOT_ORDER with Sanctification after Phosphor Burn
-- (increment 13), then its DEBUFF_ORDER.
local IDS = { "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire", "toxin", "stagger",
	"brittleness", "damage_taken", "melee_damage_taken", "skullcrusher", "thunderstrike", "empyric_shock",
	"electrocuted", "weapon_malfunction" }

-- Every template the indicators read, and which indicator reads it: the oracle's, without the two
-- stat names it also listed (damage_vs_staggered, impact_modifier), which no template has, and with
-- the sources increments 7 and 13 added (the oracle reads them through its corrections).
local TRACKED = {
	bleed = { "bleed" },
	bleed_long = { "chordclaw_bleed" },
	flamer_assault = { "burn" },
	phosphor_burn = { "phosphor_burn" },
	holy = { "sanctification" },
	warp_fire = { "warpfire" },
	neurotoxin_interval_buff = { "toxin" },
	neurotoxin_interval_buff2 = { "toxin" },
	neurotoxin_interval_buff3 = { "toxin" },
	exploding_toxin_interval_buff = { "toxin" },
	rending_debuff = { "brittleness" },
	rending_debuff_medium = { "brittleness" },
	rending_burn_debuff = { "brittleness" },
	phosphor_rending_debuff = { "brittleness" },
	shotgun_special_rending_debuff = { "brittleness" },
	saw_rending_debuff = { "brittleness" },
	hordes_buff_grenade_explosion_applies_rending_debuff_effect = { "brittleness" },
	broker_passive_ranged_apply_brittleness_stack = { "brittleness" },
	broker_passive_melee_apply_brittleness_stack = { "brittleness" },
	ogryn_recieve_damage_taken_increase_debuff = { "damage_taken" },
	increase_damage_taken = { "damage_taken" },
	broker_passive_toxin_infected_enemies_take_increased_damage_debuff = { "damage_taken" },
	hordes_buff_broker_flash_grenade_increase_damage_taken_effect = { "damage_taken" },
	cryptic_servo_skull_debuff = { "damage_taken" },
	hordes_buff_increase_next_hit_damage = { "damage_taken" },
	ogryn_taunt_increased_damage_taken_buff = { "damage_taken" },
	adamant_drone_enemy_debuff = { "damage_taken" },
	psyker_discharge_damage_debuff = { "damage_taken" },
	zealot_bled_enemies_take_more_damage_effect = { "damage_taken" },
	cryptic_overload_keystone_increase_damage_taken_debuff = { "damage_taken" },
	veteran_improved_tag_debuff = { "damage_taken" },
	psyker_protectorate_spread_chain_lightning_interval_improved = { "damage_taken" },
	psyker_protectorate_spread_charged_chain_lightning_interval_improved = { "damage_taken" },
	psyker_heavy_swings_shock_improved = { "damage_taken" },
	adamant_whistle_electrocution = { "damage_taken" },
	dauntless_ability_banner_vs_monsters_damage_taken_multiplier = { "damage_taken" },
	ogryn_staggering_damage_taken_increase = { "melee_damage_taken" },
	adamant_staggering_enemies_take_more_damage = { "melee_damage_taken" },
	increase_damage_received_while_staggered = { "skullcrusher" },
	increase_impact_received_while_staggered = { "thunderstrike" },
	psyker_force_staff_quick_attack_debuff = { "empyric_shock" },
}

local WHITE = { 255, 255, 255, 255 }
local YELLOW = { 255, 255, 255, 0 }
local ORANGE = { 255, 255, 165, 0 }
local RED = { 255, 255, 0, 0 }
local MAGENTA = { 255, 255, 0, 255 }

local function deep_copy(value)
	if type(value) ~= "table" then
		return value
	end

	local result = {}

	for k, v in pairs(value) do
		result[k] = deep_copy(v)
	end

	return result
end

local function contains(list, value)
	for i = 1, #list do
		if list[i] == value then
			return true
		end
	end

	return false
end

-- The index of the entry `id` in `registry` (an engine's own is engine.index), so a test names an
-- entry by id and an entry added later moves none.
local function index_of(registry, id)
	for i = 1, #registry do
		if registry[i].id == id then
			return i
		end
	end

	error("no registry entry " .. tostring(id))
end

-- Every toggle of the registry.
local function toggles(engine)
	local list = {}

	for i = 1, engine.Status.COUNT do
		list[#list + 1] = engine.Status.REGISTRY[i].toggle
	end

	return list
end

-- The bytes a call allocates with the collector stopped, in KB (0 when nothing is allocated).
local function allocated(fn)
	collectgarbage("collect")
	collectgarbage("stop")

	local before = collectgarbage("count")

	fn()

	local after = collectgarbage("count")

	collectgarbage("restart")

	return after - before
end

-- Every Increased damage taken percent the engine can show, computed as it does (additions from 0
-- in its list order with their caps, the Mortis next hit last, 1 + that, the five multipliers,
-- Focus Target's power, the three Enfeeble templates and Remote Detonation's shock, each x1.10, then
-- the Icon of Purity: none, x1.15 or x1.30), without the values below 0.01 %. The four x1.10 are
-- adjacent and equal, so k of them multiply the same doubles whichever they are.
local function damage_taken_values()
	local adds = { { 0.15, 1 }, { 0.10, 8 }, { 0.10, 1 }, { 2.00, 6 }, { 0.15, 1 }, { 2.50, 1 } }
	local multipliers = { 1.20, 1.15, 1.10, 1.15, 1.15 }
	local values = {}

	local function walk(k, add)
		if k > #adds then
			for mask = 0, 31 do
				local total = 1 + add

				for m = 1, 5 do
					if bit.band(mask, bit.lshift(1, m - 1)) ~= 0 then
						total = total * multipliers[m]
					end
				end

				for tag = 0, 6 do
					local value = tag > 0 and total * math.pow(1 + 0.05, tag) or total

					for shocks = 0, 4 do
						if shocks > 0 then
							value = value * 1.10
						end

						for banner = 0, 2 do
							local percent = ((banner == 0 and value or value * (banner == 1 and 1.15 or 1.30)) - 1) * 100

							if percent >= 0.01 then
								values[#values + 1] = percent
							end
						end
					end
				end
			end

			return
		end

		for stacks = 0, adds[k][2] do
			walk(k + 1, stacks > 0 and add + stacks * adds[k][1] or add)
		end
	end

	walk(1, 0)

	return values
end

-- Field by field, the arrays slot by slot (numbers bit for bit).
local function states_differ(a, b, skip_time)
	for key, value in pairs(a) do
		local other = b[key]

		if type(value) == "table" and type(other) == "table" and key ~= "version" then
			for i = 1, math.max(#value, #other) do
				local x, y = value[i], other[i]

				if key == "time" and skip_time and skip_time[i] then
					-- Left to the caller.
				elseif x ~= y or (x == 0 and 1 / x ~= 1 / y) then
					return string.format("%s[%d]: %s vs %s", key, i, tostring(x), tostring(y))
				end
			end
		elseif value ~= other then
			return string.format("%s: %s vs %s", key, tostring(value), tostring(other))
		end
	end

	for key in pairs(b) do
		if a[key] == nil then
			return key .. " only on one side"
		end
	end

	return nil
end

-- The fields of a state that hold one value per registry entry, and the one that holds entry indices.
local BY_ENTRY = { "relevance", "on", "stacks", "name", "sig_percent", "percent", "time", "shown_on", "shown_text",
	"shown_color" }
-- Per slot of the renewing hits instead (db47550's engine had none): the hits, which no poll without a
-- report writes, and what a client's polls keep of its copies.
local BY_SLOT = { hits = true, seen_n = true, seen_start = true, hit_wait = true }

-- The warnings before an effect's end (Status.warn_step), and the slots a boss bar write gave the entries: no poll
-- writes them, and db47550's engine had none.
local WARNINGS = { warn = true, warned = true, warn_slot = true }

-- The first of a state's warning fields that is not as a new state has it, or nil.
local function warning_left(st)
	for key in pairs(WARNINGS) do
		local value = st[key]

		for i = 1, type(value) == "table" and #value or 0 do
			if value[i] ~= false then
				return string.format("%s[%d]: %s", key, i, tostring(value[i]))
			end
		end

		if value and type(value) ~= "table" then
			return key .. ": " .. tostring(value)
		end
	end

	return nil
end

local function value_differs(x, y)
	if type(x) == "table" and type(y) == "table" then
		for k = 1, math.max(#x, #y) do
			if x[k] ~= y[k] then
				return true
			end
		end

		return false
	end

	return x ~= y or (x == 0 and 1 / x ~= 1 / y)
end

-- The difference between state `a` of engine `ea` and state `b` of engine `eb`, whose registry has a
-- subset of ea's entries: each of b's entries against a's entry of the same id (colours by value), a's
-- other entries as a new state of `breed` has them, the active list and the signature by id, the
-- rest as it is. a's hits and both sides' warnings are as a new state has them, as no poll writes them. Nil when
-- there is none.
local function states_differ_by_id(ea, a, eb, b, breed)
	local ids_a, ids_b, index_a = ea.Status.IDS, eb.Status.IDS, ea.index
	local fresh = ea.Status.new_state(breed, 0)
	local by_entry = {}

	for _, key in ipairs(BY_ENTRY) do
		local x, y = a[key], b[key]

		by_entry[key] = true

		for i = 1, eb.Status.COUNT do
			local ia = index_a[ids_b[i]]

			if value_differs(x[ia], y[i]) then
				return string.format("%s[%s]: %s vs %s", key, ids_b[i], tostring(x[ia]), tostring(y[i]))
			end
		end

		for i = 1, ea.Status.COUNT do
			if eb.index[ids_a[i]] == nil and value_differs(x[i], fresh[key][i]) then
				return string.format("%s[%s]: %s, a new state has %s", key, ids_a[i], tostring(x[i]),
					tostring(fresh[key][i]))
			end
		end
	end

	for k = 1, ea.Status.COUNT do
		local x, y = a.list[k], b.list[k]

		if (x and ids_a[x] or false) ~= (y and ids_b[y] or false) then
			return string.format("list[%d]: %s vs %s", k, tostring(x and ids_a[x]), tostring(y and ids_b[y]))
		end
	end

	for key in pairs(BY_SLOT) do
		if value_differs(a[key], b[key] or fresh[key]) then
			return key
		end
	end

	if value_differs(a.hits, fresh.hits) then
		return "a poll wrote hits"
	end

	local warning = warning_left(a) or warning_left(b)

	if warning then
		return "a poll wrote " .. warning
	end

	for key, value in pairs(a) do
		if not by_entry[key] and key ~= "list" and key ~= "version" and not BY_SLOT[key] and not WARNINGS[key] and
			value ~= b[key] then
			return string.format("%s: %s vs %s", key, tostring(value), tostring(b[key]))
		end
	end

	for key in pairs(b) do
		if a[key] == nil then
			return key .. " only on one side"
		end
	end

	return nil
end

-- The registry with Time (s) for Bleed, Burn, Warpfire and Toxin as increment 14 gives them
-- (support/timed_registry.lua), and every timed entry in Time (s) with it.
local function timed_registry(t)
	return support(t, "timed_registry").registry(new_engine(t).Status.DEFAULT_REGISTRY)
end

local function all_timed(t)
	return support(t, "timed_registry").SETTINGS
end

-- The reference model (support/timer_reference.lua) of `engine`'s timed entries: model.poll(st, fake,
-- peer, now, join_until), right after the engine polled `st` on `fake`, returns id -> the encoded time
-- the engine must give each active entry whose display is Time (s), at gameplay time `now` (default:
-- the engine's), with a client's hot-join mark `join_until` (false or nil: none; Status.set_join_anchor's
-- time plus Ref.JOIN_GRACE). model.note(st, report, t) gives the model an attack report on the enemy of
-- `st` (Ref.note), or on one without a state (st = false). With `warned` (a set of ids), the effects of the setting
-- Warn before effects end, and `every` given to model.poll, those are read in every display mode, as the engine does
-- with the setting on. model.poll's second result: id -> { { facts, reading }, ... }, the sources of each.
local function timer_model(t, engine, warned)
	local Ref = support(t, "timer_reference")
	local Status = engine.Status
	local facts = {}

	for name, template in pairs(engine.fixture.templates) do
		facts[name] = Ref.facts(template)
	end

	local model = { Ref = Ref, facts = facts, templates = engine.fixture.templates }
	local hits = setmetatable({}, { __mode = "k" })

	function model.note(st, report, t_report)
		if st then
			hits[st] = hits[st] or Ref.memory()
		end

		Ref.note(st and hits[st] or nil, report, t_report)
	end

	function model.poll(st, fake, peer, now, join_until, every)
		local expected, active, read = {}, {}, {}
		local seen = hits[st] or Ref.memory()

		-- now = false: no clock.
		if now == nil then
			now = engine.env:gameplay_time()
		end

		hits[st] = seen

		for k = 1, st.n do
			active[st.list[k]] = true
		end

		for i = 1, Status.COUNT do
			local entry = Status.REGISTRY[i]

			if entry.time then
				local id = entry.id
				local mode = entry.mode and (engine.mod:get(entry.mode[1]) or entry.mode[2])

				if active[i] and (every and warned[id] or (mode and entry.text[mode] or entry.text._) == "time") then
					local sources = {}

					read[id] = sources

					for _, source in ipairs(entry.sources) do
						local buff = fake:instance(source[1])
						local reading = buff and Ref.read(buff, now)

						if reading and reading.stacks > 0 then
							if peer == "client" then
								Ref.observe(seen, facts[source[1]], reading,
									join_until and reading.start and reading.start <= join_until)
							end

							sources[#sources + 1] = { facts[source[1]], reading }
						end
					end

					expected[id] = Ref.encode(Ref.entry(entry.time == "drain" and "max" or "min", sources, peer,
						join_until or false))
				end
			end
		end

		return expected, read
	end

	return model
end

-- Whether the icon of entry `id` pulses with the setting Warn before effects end at `within` seconds, after a poll in
-- which the reference `model` (timer_model) gave it the time `time` from `sources` (model.poll's results): at most so
-- many seconds are left and, for Brittleness, at least half of the percentage it shows goes with the sources that end
-- by then: each template's percent, of at most max_stacks stacks, and 100 % in all.
local function must_warn(model, id, time, sources, peer, join_until, within)
	if type(time) ~= "number" or math.abs(time) > within then
		return false
	elseif id ~= "brittleness" then
		return true
	end

	local Ref, all, stays = model.Ref, 0, 0

	for _, source in ipairs(sources) do
		local facts, reading = source[1], source[2]
		local template = model.templates[facts.name]
		local percent = math.min(reading.stacks, template.max_stacks) * template.stat_buffs.rending_multiplier * 100
		local class, seconds = Ref.source(facts, reading, peer, join_until)

		all = all + percent

		if class == Ref.NONE or seconds > within then
			stays = stays + percent
		end
	end

	local shown = math.min(all, 100)

	return shown - math.min(stays, 100) >= shown / 2 - 1e-9
end

-- How many entries a poll walks in each combo (1 to 3): HealthbarsStatus.lua's LIST_N, read through
-- Status.refresh, which fills it.
local function list_n(Status)
	local k = 1

	while true do
		local name, value = debug.getupvalue(Status.refresh, k)

		assert(name, "Status.refresh reads no LIST_N")

		if name == "LIST_N" then
			return value
		end

		k = k + 1
	end
end

-- ---------------------------------------------------------------------------
-- The indicators of 998ccc2's marker file and the core's boss bars over many frames, for their allocation test
-- ---------------------------------------------------------------------------

-- A full collection also shrinks the Lua stack to what is in use, and a call chain deeper than any
-- since grows it again by a few KB, once: no allocation per frame, but a rare path in the measured
-- frames would count it. So the stack is grown again right after the collection (as test_alloc.lua
-- does).
local function grow_stack(depth)
	local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8

	if depth > 0 then
		grow_stack(depth - 1)
	end

	return a + b + c + d + e + f + g + h
end

local MARKERS, BOSS_BARS = 30, 3

-- The frame times in turn: 60 fps with a 144, a 30 and a 90 fps frame, so the markers' polls move
-- between frames.
local MARKER_DTS = { 1 / 60, 1 / 60, 1 / 144, 1 / 60, 1 / 30, 1 / 60, 1 / 90, 1 / 60 }
local MARKER_DT_COUNT = 8

-- Chordclaw's countdown repeats every this many frames, the stacks every 240 and the Staggers every
-- 150, so two cycles of warm-up show every text the measured frames show (the engine makes a
-- number's text the first time it shows it, then keeps it).
local MARKER_CYCLE = 600

-- 30 markers of one template through support/marker_driver.lua (998ccc2's marker file, frozen),
-- Flak gunners with the DoTs and debuffs shown, the default settings with Stagger on, every entry
-- with Time (s) in it (the timer model; the markers' engine on the gameplay clock, which the frozen
-- marker file does not give it) and the boss bar indicators on, and three boss bars (the mod's core
-- file). A
-- third of the markers carry the 12 buffs of the performance report's heaviest poll (7.11), a third
-- two stacking buffs, a third none; every unit gets a Stagger, in Time (s), that comes and goes.
-- The boss bars: one with the 12 buffs in two rows, one with the two stacking buffs in one row
-- (another mod's offset), one with no buffs (only its Staggers show). The frames change the buffs
-- through their fields and the Stagger end times in the mod's cache, as the game writes them, so
-- they allocate nothing themselves. The cache holds every unit's key from the start, as one that has
-- seen them all: the core clears an expired entry, and a cleared key written again finds its old
-- slot, where a key new to the table would grow it once the live ones pass 16, and a later new key
-- shrink it again (each about 384 bytes, at frames that depend on the string hashes).
local function marker_world(t)
	local Driver = support(t, "marker_driver")
	local Fake = support(t, "fake_buff_extension")
	local Parity = support(t, "status_parity")
	local templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates

	local function extension(names)
		local fake = Fake.new({ templates = templates, expire = false })

		for i = 1, #names do
			fake:add(names[i], 0, 2)
		end

		fake:update(0.01)

		return fake
	end

	local heavy = extension({ "bleed", "bleed_long", "flamer_assault", "warp_fire", "neurotoxin_interval_buff",
		"rending_debuff", "increase_damage_taken", "adamant_drone_enemy_debuff",
		"increase_damage_received_while_staggered", "psyker_force_staff_quick_attack_debuff", "shock_effect", "taunted" })
	local light = extension({ "bleed", "rending_debuff" })
	local empty = extension({})
	local settings = {}

	for id, value in pairs(Parity.defaults(t)) do
		settings[id] = value
	end

	for _, id in ipairs({ "chordclaw_bleed_display", "phosphor_burn_display", "sanctification_display",
		"brittleness_indicator_display", "skullcrusher_display", "thunderstrike_display", "empyric_shock_display" }) do
		settings[id] = "time"
	end

	settings.stagger, settings.stagger_display = true, "time"
	settings.show_vanilla_boss_bar_indicators = true

	local d = Driver.new(t, { settings = settings, breed = Parity.BREEDS.gunner, buff_extension = heavy,
		features = { show_dots = true, show_debuffs = true } })
	local env, Status, Layout = d.env, d.module.get_status()

	Status.set_clock(function()
		return d.G.Managers.time:time("gameplay")
	end)
	local slots = Layout.SLOTS
	local markers, contents, units = { d.marker }, { d.content }, { d.unit }

	for k = 2, MARKERS do
		local unit = "enemy_" .. k

		markers[k], units[k] = d:add_marker(unit), unit
		contents[k] = markers[k].widget.content
		env.units[unit].buff_system = k % 3 == 1 and heavy or k % 3 == 2 and light or empty
	end

	-- Every enemy in sight, as the world-marker element finds after its first ray, so a marker shows
	-- while it has an indicator and fades out after its last.
	for k = 1, MARKERS do
		markers[k].raycast_initialized, markers[k].raycast_result = true, false
	end

	for k = 1, MARKERS do
		env.mod._stagger_end_times[units[k]] = -1
	end

	for b = 1, BOSS_BARS do
		env.mod._stagger_end_times["boss_" .. b] = -1
	end

	local boss_widgets = { d:boss_widget(305, 0), d:boss_widget(305, 0, { offset = { 0, 40 } }), d:boss_widget(305, 0) }
	-- The boss bars' status engine, the mod's core file's; the markers' (Status) is the driver's
	-- marker file's (998ccc2's, frozen). Each file loads its own in this environment.
	local BossStatus = d:boss_module().get_status()
	local boss_buffs = { heavy, light, empty }
	local boss_breeds = { Parity.BREEDS.plague_ogryn, Parity.BREEDS.captain, Parity.BREEDS.plague_ogryn }
	local boss_targets = {}

	for b = 1, BOSS_BARS do
		local unit = "boss_" .. b

		env.units[unit] = { buff_system = boss_buffs[b] }
		d.G.ALIVE[unit] = 1
		boss_targets[b] = { unit = unit, breed = boss_breeds[b] }
		contents[MARKERS + b] = boss_widgets[b].content
		units[MARKERS + b] = unit
	end

	-- Every widget's slots as the last frame left them, for slot_changes.
	local icons, texts = {}, {}

	for k = 1, MARKERS + BOSS_BARS do
		icons[k], texts[k] = {}, {}

		for s = 1, slots do
			icons[k][s], texts[k][s] = false, ""
		end
	end

	return {
		d = d,
		Status = Status,
		BossStatus = BossStatus,
		slots = slots,
		markers = markers,
		contents = contents,
		units = units,
		boss_widgets = boss_widgets,
		boss_targets = boss_targets,
		-- The buffs that change: Chordclaw's bleed counts down on `heavy`, the stacks of `light`'s two
		-- change.
		long = heavy:instance("bleed_long"),
		bleed = light:instance("bleed"),
		rending = light:instance("rending_debuff"),
		stagger_end_times = env.mod._stagger_end_times,
		icon_ids = Layout.ICON_IDS,
		text_ids = Layout.TEXT_IDS,
		boss_icon_ids = Layout.BOSS_ICON_IDS,
		boss_text_ids = Layout.BOSS_TEXT_IDS,
		icons = icons,
		texts = texts,
		frame = 0,
		-- Slots whose icon or text changed from one frame to the next, and the markers' frames hidden
		-- (fully transparent) and shown.
		marker_changes = 0,
		boss_changes = 0,
		hidden = 0,
		shown = 0,
	}
end

-- The slots of `content` whose icon or text differs from `icons` and `texts`, which then take them.
local function slot_changes(content, slots, icon_ids, text_ids, icons, texts)
	local changes = 0

	for s = 1, slots do
		local icon, text = content[icon_ids[s]], content[text_ids[s]]

		if icon ~= icons[s] or text ~= texts[s] then
			icons[s], texts[s] = icon, text
			changes = changes + 1
		end
	end

	return changes
end

-- tools/status_values.lua's result against the game's source (UT-30), run as a process of its own.
local function status_values_of_game(t)
	local function quote(text)
		return '"' .. text:gsub('"', '\\"') .. '"'
	end

	local command = table.concat({ quote(t.interpreter), quote(t.root .. "tests/Healthbars/tools/status_values.lua"),
		quote(t.Env.game_source()) }, " ") .. " 2>&1"

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	local chunk = loadstring(output, "=status_values")

	t.ok(chunk, output)

	return chunk()
end

local function marker_frame(w)
	local d = w.d
	local f = w.frame + 1

	w.frame = f

	-- Chordclaw's bleed counts down from 9.5 s over the cycle (Time (s): 10 to 1).
	local progress = 1 - f % MARKER_CYCLE / MARKER_CYCLE
	local long = w.long

	long.__d.progress, long._duration_progress = progress, progress

	-- Every 30 frames the Bleed's stacks go up by one, from 1 to 8, and the Brittleness's down.
	if f % 30 == 0 then
		local stacks = 1 + f / 30 % 8
		local bleed, rending = w.bleed, w.rending

		bleed.__d.stacks, bleed._template_context.stack_count = stacks, stacks
		rending.__d.stacks, rending._template_context.stack_count = 9 - stacks, 9 - stacks
	end

	-- Every unit is staggered for 1.25 s once every 150 frames, each in its own frame.
	local stagger_end_times, units = w.stagger_end_times, w.units

	for k = 1, MARKERS + BOSS_BARS do
		if (f + k * 7) % 150 == 0 then
			stagger_end_times[units[k]] = d.t + 1.25
		end
	end

	local dt = MARKER_DTS[f % MARKER_DT_COUNT + 1]
	local markers = w.markers

	d:update(dt)

	for k = 2, MARKERS do
		d:update_marker(markers[k], dt)
	end

	local boss_widgets, boss_targets = w.boss_widgets, w.boss_targets

	for b = 1, BOSS_BARS do
		d:update_boss(boss_widgets[b], boss_targets[b], dt)
	end

	local contents, icons, texts, slots = w.contents, w.icons, w.texts, w.slots
	local icon_ids, text_ids = w.icon_ids, w.text_ids
	local changes, hidden = 0, 0

	for k = 1, MARKERS do
		changes = changes + slot_changes(contents[k], slots, icon_ids, text_ids, icons[k], texts[k])

		if not markers[k].widget.visible then
			hidden = hidden + 1
		end
	end

	w.marker_changes = w.marker_changes + changes
	w.hidden, w.shown = w.hidden + hidden, w.shown + MARKERS - hidden
	icon_ids, text_ids, changes = w.boss_icon_ids, w.boss_text_ids, 0

	for b = MARKERS + 1, MARKERS + BOSS_BARS do
		changes = changes + slot_changes(contents[b], slots, icon_ids, text_ids, icons[b], texts[b])
	end

	w.boss_changes = w.boss_changes + changes
end

return {
	{ "the engine loads with Lua's built-ins only, and ANY, VERSION and POLL_INTERVAL exist before init", function(t)
		local chunk = assert(loadfile(t.root .. "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"))
		local G = {
			math = math, string = string, bit = bit, pairs = pairs, rawget = rawget, tostring = tostring, type = type,
			error = error, next = next,
			table = { clear = require("table.clear"), new = require("table.new"), sort = table.sort, concat = table.concat },
		}

		setfenv(chunk, setmetatable(G, { __index = function(_, key)
			error("read of the global " .. tostring(key), 2)
		end }))

		local Status = chunk()

		t.same(Status.ANY, { [0] = false, false, false, false })
		t.eq(type(Status.VERSION), "table")
		t.eq(Status.POLL_INTERVAL, 0.1)
		t.eq(Status.counters.resolves, 0)

		for _, name in ipairs({ "init", "refresh", "new_state", "reset_state", "poll", "step", "clear", "present",
			"mark_shown", "set_schedule", "get_schedule", "next_phase", "wrap_timer", "tracked_templates", "same_percent",
			"field_check", "source_values" }) do
			t.eq(type(Status[name]), "function", name)
		end

		local any, version = Status.ANY, Status.VERSION
		local engine = new_engine(t)

		t.ok(engine.Status ~= Status, "every load is its own engine")
		t.ok(engine.Status.VERSION ~= version)
		engine:refresh()
		t.ok(Status.ANY == any and Status.VERSION == version)
		t.same(engine.Status.ANY, { [0] = false, true, true, true }, "ANY with the default settings")
	end },

	{ "the registry: placement order, categories, and the templates each indicator reads (UT-09)", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local templates = engine.fixture.templates
		local oracle = support(t, "status_mutants").text(t, ORACLE_PATH)
		-- The oracle as the parity runs it, with increment 7's corrections: it reads the new sources too.
		local corrected = support(t, "oracle_corrections").text(t)

		t.same(Status.IDS, IDS)
		t.eq(Status.COUNT, #IDS)

		for i = 1, #IDS do
			t.eq(Status.IS_DOT[i], i <= 7, IDS[i])
			-- The one icon with a dark edge, for the layout's writers (Status.present's edge).
			t.eq(Status.EDGED[i], IDS[i] == "sanctification", IDS[i] .. "'s edge")
		end

		-- 26.10.24's DOT_ORDER and DEBUFF_ORDER, from the oracle's text, with Sanctification after
		-- Phosphor Burn; the corrected oracle's order is the registry's.
		local function order_of(text)
			local dot_order = text:match("local DOT_ORDER = (%b{})")
			local debuff_order = text:match("local DEBUFF_ORDER = (%b{})")
			local order = {}

			for id in (dot_order .. debuff_order):gmatch('"([%w_]+)"') do
				order[#order + 1] = id
			end

			return order
		end

		local order = order_of(oracle)

		t.eq(order[4], "phosphor_burn")
		table.insert(order, 5, "sanctification")
		t.same(order, IDS, "the oracle's order and Sanctification after Phosphor Burn")
		t.same(order_of(corrected), IDS, "the corrected oracle's order")
		t.same(Status.tracked_templates({}), TRACKED)

		local values = Status.source_values()
		local s = 0

		for i = 1, Status.COUNT do
			local entry = Status.REGISTRY[i]

			for _, source in ipairs(entry.sources or {}) do
				local name = source[1]
				local template = templates[name]

				s = s + 1
				t.eq(values[s].name, name)
				t.ok(corrected:find('"' .. name .. '"', 1, true), name .. " is not in the oracle")
				t.ok(template, name .. " is not in the fixture")
				t.ok(template.max_stacks, name .. ": every source stacks, so current_stacks reads it")
				t.eq(values[s].cap, template.max_stacks, name .. "'s cap")

				-- An indicator with Time (s) has each source's duration, none where it has none, and the
				-- timer model's kind for each timed source: a drain's sources drain, a window's do not.
				if entry.text.time == "time" then
					t.eq(values[s].duration, template.duration or false, name .. "'s duration")
					t.eq(values[s].kind, template.duration and entry.time or false, name .. "'s kind")
					t.eq(template.interval_stack_removal == true, entry.time == "drain" and template.duration ~= nil,
						name .. " drains")
				else
					t.eq(values[s].kind, false, name .. ": no Time (s)")
				end
			end

			-- No DoT comes from a keyword: Sanctification's holy, warp_fire and phosphor_burn share Burn's.
			if Status.IS_DOT[i] then
				t.ok(entry.rule ~= "keyword", entry.id)
			end
		end

		t.same(Status.REGISTRY[engine.index.burn].sources, { { "flamer_assault" } }, "Burn reads flamer_assault only")
		t.same(Status.tracked_templates({}).holy, { "sanctification" }, "holy counts for Sanctification alone")
	end },

	{ "the registry's display modes: every dropdown value has its own text, defaults as 26.10.24 (UT-09)", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local Settings = support(t, "settings")
		local described = {}

		for _, d in ipairs(Settings.describe(Settings.load(t.Env))) do
			described[d.id] = d
		end

		for i = 1, Status.COUNT do
			local entry = Status.REGISTRY[i]

			t.ok(described[entry.toggle] and described[entry.toggle].type == "checkbox", entry.id .. "'s toggle")

			for _, field in ipairs({ "mode", "layout", "dot_display" }) do
				local spec = entry[field]

				if spec then
					local d = described[spec[1]]

					t.ok(d and d.type == "dropdown", entry.id .. "." .. field)

					if field == "mode" then
						for _, value in ipairs(d.options) do
							t.ok(entry.text[value], entry.id .. ": no text for " .. value .. ", only the fallback")
						end
					end

					-- Melee damage taken's text falls back to the percent, as 26.10.24's text did, and
					-- everything else to the dropdown's default.
					if entry.id == "melee_damage_taken" and field == "mode" then
						t.eq(spec[2], "icon_text")
						t.eq(d.default, "icon_only")
					else
						t.eq(spec[2], d.default, entry.id .. "." .. field .. " default")
					end
				end
			end
		end

		-- The DoTs without a display rule: DoT numbers only hides their icons in every mode.
		t.eq(Status.REGISTRY[engine.index.chordclaw_bleed].dot_display, nil, "Chordclaw Bleed")
		t.eq(Status.REGISTRY[engine.index.warpfire].dot_display, nil, "Warpfire")
	end },

	{ "a registry entry that fails validation raises in tests, and otherwise only it is off and logged", function(t)
		local base = support(t, "status_engine")
		local defaults = new_engine(t).Status.DEFAULT_REGISTRY
		-- { name, the id of the entry the case breaks, the edit, the error }
		local cases = {
			{ "a second id", "chordclaw_bleed", function(e) e.id = "bleed" end, "a second entry with id bleed" },
			{ "a rule", "bleed", function(e) e.rule = "sum" end, "unknown rule sum" },
			{ "a text without _", "bleed", function(e) e.text._ = nil end, "text has no _" },
			{ "a text kind", "bleed", function(e) e.text.stacks = "count" end, "unknown text kind count" },
			{ "a stat", "brittleness", function(e) e.stat = nil end, "stat is not a stat name" },
			{ "a product's stats", "damage_taken", function(e) e.stat = "damage_taken_modifier" end,
				"stat is not a list of stat names" },
			{ "a stat on stacks", "bleed", function(e) e.stat = "rending_multiplier" end,
				"stacks and active read no stat" },
			{ "a literal", "brittleness", function(e) e.sources[1].per = 2.5 end,
				"source 1 has a field per; values come from BuffTemplates" },
			{ "a duration", "brittleness", function(e) e.sources[1].duration = 5 end, "source 1 has a field duration" },
			{ "a group", "damage_taken", function(e) e.sources[12].group = "enfeeble" end,
				"source 12 has a field group" },
			{ "a time text on product", "damage_taken", function(e) e.text.time = "time" end,
				"the product rule has no Time (s)" },
			{ "a keyword", "weapon_malfunction", function(e) e.keyword = "jammed" end, "no keyword for jammed" },
			{ "a provider", "stagger", function(e) e.provider = "sway" end, "no provider function sway" },
			{ "a ladder", "brittleness", function(e) e.color.ge[2] = "red" end, "colour ladder step 1" },
			{ "a time kind", "bleed", function(e) e.time = "per_stack" end, "time must be \"window\" or \"drain\"" },
			{ "a time on a keyword rule", "electrocuted", function(e) e.time = "window" end,
				"only a buff rule has a time" },
			{ "a time text on a keyword rule", "weapon_malfunction", function(e) e.text.time = "time" end,
				"a keyword rule has no Time (s), but mode time shows it" },
			{ "a time text without a time", "chordclaw_bleed", function(e) e.time = nil end,
				"mode time shows Time (s), which needs time = \"window\" or \"drain\"" },
			{ "no sources", "burn", function(e) e.sources = {} end, "a buff rule without sources" },
			{ "a silent point of another entry's source", "brittleness", function(e) e.silent_at = { bleed = 1 } end,
				"silent_at names bleed, which is not one of its sources" },
			{ "a silent point that is no stack count", "brittleness",
				function(e) e.silent_at = { rending_debuff_medium = 0.5 } end,
				"silent_at of rending_debuff_medium is not a stack count of 1 or more" },
			{ "silent points on a keyword rule", "electrocuted", function(e) e.silent_at = {} end,
				"silent_at is a buff rule's map of its sources to stack counts" },
		}

		for _, case in ipairs(cases) do
			local registry = deep_copy(defaults)
			-- From the default registry: a case may change the entry's id.
			local broken = index_of(defaults, case[2])

			case[3](registry[broken])
			t.raises(function()
				base.new(t, { registry = registry })
			end, case[4], case[1])

			local engine = base.new(t, { registry = registry, strict = false })

			t.eq(#engine.logs, 1, case[1] .. ": one line")
			t.ok(engine.logs[1]:find(case[4], 1, true), engine.logs[1])

			-- Every other entry still shows; the broken one never does.
			local fake = engine:fake()
			local st = engine:state(engine.BREEDS.gunner)

			for name in pairs(TRACKED) do
				fake:add(name, 0, 2)
			end

			fake:add("shock_effect", 0)
			fake:add("minion_weapon_malfunction", 0)
			fake:update(0.01)
			engine.stagger_active = true
			engine:set("stagger", true)
			engine:poll(st, fake)

			local active = {}

			for k = 1, st.n do
				active[st.list[k]] = true
			end

			t.eq(active[broken], nil, case[1] .. ": the broken entry is off")
			t.eq(st.n, engine.Status.COUNT - 1, case[1] .. ": every other entry is active")
		end
	end },

	{ "without the game's electrocuted keyword group, Electrocuted alone is off, with one log line", function(t)
		local base = support(t, "status_engine")
		local buff_settings = dofile(t.root .. "tests/Healthbars/fixtures/buff_settings.lua")({ enum = t.Env.enum })

		-- The plain electrocuted keyword is still there: it no longer stands in for the group.
		rawset(buff_settings.group_keywords, "electrocuted", nil)
		t.eq(rawget(buff_settings.keywords, "electrocuted"), "electrocuted")
		t.raises(function()
			base.new(t, { buff_settings = buff_settings })
		end, "no keyword for electrocuted")

		local engine = base.new(t, { buff_settings = buff_settings, strict = false })
		local fake = engine:fake()
		local st = engine:state(engine.BREEDS.gunner)

		t.same(engine.logs, { "Healthbars: status indicator " .. engine.index.electrocuted ..
			" (electrocuted) is disabled: no keyword for electrocuted" })
		fake:add("shock_effect", 0)
		fake:add("psyker_protectorate_spread_chain_lightning_interval", 0)
		fake:add("minion_weapon_malfunction", 0)
		fake:add("bleed", 0, 2)
		fake:update(0.01)
		engine:poll(st, fake)
		t.same(engine:active(st), { "bleed", "weapon_malfunction" })
		t.eq(#engine.logs, 1, "one line")
	end },

	{ "values from BuffTemplates: the registry against the fixture's templates equals the pinned values (UT-09)", function(t)
		local engine = new_engine(t)
		local values = engine.Status.source_values()

		t.same(engine.logs, {}, "the default registry logs nothing")
		t.same(values, dofile(t.root .. "tests/Healthbars/fixtures/status_values.lua"))

		-- 26.10.24's literals, read from the templates bit for bit: x 100 for a percent, the
		-- multiplier itself as a power's base (1.06 - 1 is not 0.06 in doubles).
		local by_name = {}

		for _, record in ipairs(values) do
			by_name[record.name] = record
		end

		t.ok(by_name.rending_debuff.per == 2.5 and by_name.rending_burn_debuff.per == 1.0)
		t.ok(by_name.ogryn_staggering_damage_taken_increase.per == 15.0)
		t.ok(by_name.increase_damage_received_while_staggered.per == 10.0, "read from conditional_stat_buffs")
		t.ok(by_name.veteran_improved_tag_debuff.base == 1 + 0.05)
		t.ok(by_name.psyker_force_staff_quick_attack_debuff.base == 1 + 0.06)
		t.ok(1.06 - 1 ~= 0.06, "why the base is the multiplier itself")
	end },

	{ "values from BuffTemplates: the registry against the game's own templates (UT-30, game source)", function(t)
		t.need_game_source()

		local result = status_values_of_game(t)

		t.ok(result.templates > 2000, "templates: " .. tostring(result.templates))
		t.same(result.logs, {}, "no source of the registry is off")
		t.same(result.failures, {}, "every game file loaded")
		t.same(result.sources, dofile(t.root .. "tests/Healthbars/fixtures/status_values.lua"))
	end },

	{ "values from BuffTemplates: the fixture's timing fields are the game's templates' (UT-30, game source)",
		function(t)
		t.need_game_source()

		local result = status_values_of_game(t)
		local templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates
		-- Flags left out of a template are false to the game's code.
		local FLAGS = { duration_per_stack = true, interval_stack_removal = true, refresh_duration_on_stack = true,
			refresh_start_time_on_stack = true, refresh_duration_on_stacks_increased = true,
			refresh_duration_on_remove_stack = true, start_interval_on_apply = true, start_with_frame_offset = true,
			conditional_infinite_duration_func = true }
		local FIELDS = { "class_name", "duration", "interval", "max_stacks", "max_stacks_cap" }
		local count, drains = 0, 0

		for name, template in pairs(templates) do
			if not template.synthetic then
				count = count + 1
			end
		end

		t.eq(#result.timing, count, "every template of the fixture that is not synthetic")

		for _, record in ipairs(result.timing) do
			local name = record.name
			local template = templates[name]

			t.ok(not record.missing, name .. " is not in the game's BuffTemplates")

			for field in pairs(FLAGS) do
				local mine = template[field]

				if field == "conditional_infinite_duration_func" then
					mine = mine ~= nil
				end

				t.eq(mine == true, record[field] == true, name .. "." .. field)
			end

			for _, field in ipairs(FIELDS) do
				local mine = template[field]

				-- The fixture leaves the implicit cap out (its header); BuffTemplates sets it at load
				-- (buff_templates.lua:15-17).
				if field == "max_stacks_cap" and mine == nil then
					mine = template.max_stacks
				end

				t.same(mine, record[field], name .. "." .. field)
			end

			if record.interval_stack_removal then
				drains = drains + 1
			end
		end

		t.eq(drains, 10, "the draining DoTs: Bleed, Chordclaw Bleed, Burn, Phosphor Burn, Warpfire, Toxin's four, holy")
	end },

	{ "values from BuffTemplates: a source whose template or stat is missing is off alone, with one log line (UT-09)",
		function(t)
		local base = support(t, "status_engine")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local settings = dofile(t.root .. "tests/Healthbars/fixtures/buff_settings.lua")
		local function brittleness(st, engine)
			return st.percent[engine.index.brittleness]
		end
		local function damage_taken(st, engine)
			return st.percent[engine.index.damage_taken]
		end
		local brittle_adds = { { "rending_debuff", 2 }, { "rending_debuff_medium", 2 } }
		local BANNER = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local taken_adds = { { "increase_damage_taken", 3 }, { "ogryn_recieve_damage_taken_increase_debuff", 1 } }
		-- { name, entry id, template, edit(templates, buff_settings), reason, adds, read, the value without the source }
		local cases = {
			{ "a template missing", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium = nil
			end, "it is not in BuffTemplates", brittle_adds, brittleness, 5 },
			{ "no max_stacks", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium.max_stacks = nil
			end, "it has no max_stacks", brittle_adds, brittleness, 5 },
			-- The game would count each instance (Buff.stat_buff_stacking_count), but a poll reads
			-- stacks only with max_stacks.
			{ "max_stat_stacks without max_stacks", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium.max_stacks = nil
				all.rending_debuff_medium.max_stat_stacks = 16
			end, "it has no max_stacks", brittle_adds, brittleness, 5 },
			{ "max_stat_stacks not a stack count", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium.max_stat_stacks = 0
			end, "its max_stat_stacks is not a stack count", brittle_adds, brittleness, 5 },
			-- The sources rule counts presence: a template counting 2 stacks would show 15 % for 30 %.
			{ "a Melee damage taken source that stacks", "melee_damage_taken", "ogryn_staggering_damage_taken_increase",
				function(all)
					all.ogryn_staggering_damage_taken_increase.max_stacks = 2
				end, "it counts up to 2 stacks, and the indicator counts each source once",
				{ { "ogryn_staggering_damage_taken_increase", 2 }, { "adamant_staggering_enemies_take_more_damage", 1 } },
				function(st, engine)
					return st.percent[engine.index.melee_damage_taken]
				end, 15 },
			{ "stacks offset", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium.stack_offset = -1
			end, "its stacks are offset (stack_offset)", brittle_adds, brittleness, 5 },
			{ "a value scaled at runtime", "damage_taken", "increase_damage_taken", function(all)
				all.increase_damage_taken.stat_buff_multiplier = 2
			end, "its value is scaled at runtime (stat_buff_multiplier)", taken_adds, damage_taken, 14.999999999999991 },
			{ "the stat missing", "damage_taken", "increase_damage_taken", function(all)
				all.increase_damage_taken.stat_buffs = { damage = 0.1 }
			end, "it carries none of damage_taken_modifier, damage_taken_multiplier", taken_adds, damage_taken,
				14.999999999999991 },
			{ "the stat not a number", "brittleness", "rending_debuff_medium", function(all)
				all.rending_debuff_medium.stat_buffs = { rending_multiplier = "0.1" }
			end, "rending_multiplier is not a number", brittle_adds, brittleness, 5 },
			{ "a stat the rules do not combine", "thunderstrike", "increase_impact_received_while_staggered",
				function(_, buff_settings)
					buff_settings.stat_buff_types.impact_modifier = "max_value"
				end, "impact_modifier is not an additive or multiplicative stat (max_value)",
				{ { "increase_impact_received_while_staggered", 3 } }, function(st, engine)
					return st.percent[engine.index.thunderstrike]
				end, false },
			{ "a switch on an additive stat", "damage_taken", BANNER, function(all)
				all[BANNER].conditional_switch_stat_buffs = { { damage_taken_modifier = 0.15 }, { damage_taken_modifier = 0.3 } }
			end, "damage_taken_modifier switches between values in a way the indicator does not support",
				{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { BANNER, 1 } }, damage_taken, 14.999999999999991 },
			{ "a switch without its function", "damage_taken", BANNER, function(all)
				all[BANNER].conditional_switch_stat_buffs_func = nil
			end, "damage_taken_multiplier switches between values in a way the indicator does not support",
				{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { BANNER, 1 } }, damage_taken, 14.999999999999991 },
		}

		for _, case in ipairs(cases) do
			local templates = deep_copy(fixture.templates)
			local buff_settings = settings({ enum = t.Env.enum })

			case[4](templates, buff_settings)

			-- Game data, not the registry: it never raises, also in strict mode.
			local engine = base.new(t, { buff_templates = templates, buff_settings = buff_settings })

			t.same(engine.logs, { string.format("Healthbars: the status indicator %s does not count %s: %s", case[2],
				case[3], case[5]) }, case[1])

			for _, record in ipairs(engine.Status.source_values()) do
				t.eq(record.off, record.name == case[3] and case[5] or false, case[1] .. ": " .. record.name)
			end

			local fake = engine:fake({ expire = false })
			local st = engine:state(engine.BREEDS.gunner)

			for _, add in ipairs(case[6]) do
				fake:add(add[1], 0, add[2])
			end

			fake:add("bleed", 0, 2)
			fake:update(0.01)
			engine:poll(st, fake)
			t.eq(case[7](st, engine), case[8], case[1] .. ": the other sources still count")
			t.eq(st.stacks[engine.index.bleed], 2, case[1] .. ": the other entries still show")
		end

		-- max_stat_stacks caps the counted stacks below max_stacks, as in the game: a Melee damage
		-- taken source with 3 stacks but a stat cap of 1 counts, once.
		do
			local templates = deep_copy(fixture.templates)

			templates.ogryn_staggering_damage_taken_increase.max_stacks = 3
			templates.ogryn_staggering_damage_taken_increase.max_stat_stacks = 1

			local engine = base.new(t, { buff_templates = templates })
			local fake = engine:fake({ expire = false })
			local st = engine:state(engine.BREEDS.gunner)

			t.same(engine.logs, {}, "a stat cap of 1 below max_stacks")
			fake:add("ogryn_staggering_damage_taken_increase", 0, 3)
			fake:add("adamant_staggering_enemies_take_more_damage", 0)
			engine:poll(st, fake)
			t.eq(st.percent[engine.index.melee_damage_taken], 30)
			t.eq(st.stacks[engine.index.melee_damage_taken], 2)
		end

		-- An entry none of whose sources counts is never enabled.
		local defaults = new_engine(t).Status.DEFAULT_REGISTRY
		local only = { deep_copy(defaults[index_of(defaults, "thunderstrike")]) }
		local buff_settings = settings({ enum = t.Env.enum })

		buff_settings.stat_buff_types.impact_modifier = "max_value"

		local off = base.new(t, { registry = only, buff_settings = buff_settings })

		off:refresh()
		t.same(off.Status.ANY, { [0] = false, false, false, false }, "Thunderstrike without a source")
		t.eq(#off.logs, 1)

		local on = base.new(t, { registry = only })

		on:refresh()
		t.same(on.Status.ANY, { [0] = false, true, false, true }, "Thunderstrike with its source")
	end },

	{ "the Icon of Purity's switch: its template's function, with the buff's own data and context, per poll", function(t)
		local base = support(t, "status_engine")
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local templates = deep_copy(fixture.templates)
		local calls = {}

		-- A spy in place of the stand-in: it records its arguments and picks the tier the test sets.
		templates[banner].conditional_switch_stat_buffs_func = function(template_data, template_context)
			calls[#calls + 1] = { template_data, template_context }

			return template_context.tier
		end

		local engine = base.new(t, { buff_templates = templates })
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		t.same(engine.logs, {})
		local record

		for _, value in ipairs(engine.Status.source_values()) do
			if value.name == banner then
				record = value
			end
		end

		t.same(record, { id = "damage_taken", name = banner, rule = "product", op = "switch", tiers = { 1.15, 1.3 }, cap = 1,
			duration = false, kind = false, interval = false, pause = false, silent = 1, off = false })
		fake:add(banner, 0)
		fake:add("bleed", 0, 2)
		engine:poll(st, fake)

		local buff = fake:instance(banner)

		t.eq(#calls, 1, "one call per poll")
		t.ok(calls[1][1] == buff._template_data and calls[1][2] == buff._template_context, "the instance's own tables")
		-- No index: no table's stats, as ConditionalSwitchStatBuff adds none.
		t.ok(not contains(engine:active(st), "damage_taken"), "no index")

		for _, case in ipairs({ { 2, "30.000000000000004" }, { 1, "14.999999999999991" }, { false, nil }, { 3, nil } }) do
			fake:set_context(banner, "tier", case[1])
			engine:poll(st, fake)

			if case[2] then
				t.eq(string.format("%.17g", st.percent[engine.index.damage_taken]), case[2], tostring(case[1]))
			else
				-- No index, or one without a table: nothing counts.
				t.ok(not contains(engine:active(st), "damage_taken"), tostring(case[1]))
			end
		end

		t.eq(#calls, 5)

		-- Without the buff, no call; added again, a new instance with its own context.
		fake:remove(banner)
		engine:poll(st, fake)
		t.eq(#calls, 5)
		fake:add(banner, 0)
		fake:set_context(banner, "tier", 1)
		engine:poll(st, fake)
		t.eq(#calls, 6)
		t.eq(string.format("%.17g", st.percent[engine.index.damage_taken]), "14.999999999999991")
	end },

	{ "values from BuffTemplates: without them every buff indicator is off, with one log line", function(t)
		local engine = new_engine(t, { buff_templates = false, settings = { stagger = true } })
		local fake = engine:fake()
		local st = engine:state(engine.BREEDS.gunner)

		t.same(engine.logs, { "Healthbars: BuffTemplates is missing; the DoT and debuff indicators that read buffs are off" })

		for _, record in ipairs(engine.Status.source_values()) do
			t.eq(record.off, "BuffTemplates is missing", record.name)
		end

		for _, name in ipairs({ "bleed", "rending_debuff", "increase_damage_taken", "shock_effect",
			"minion_weapon_malfunction" }) do
			fake:add(name, 0, 2)
		end

		fake:update(0.01)
		engine.stagger_active = true
		engine:poll(st, fake)
		t.same(engine:active(st), { "stagger", "electrocuted", "weapon_malfunction" }, "keywords and Stagger stay")
		t.same(engine.Status.ANY, { [0] = false, true, false, true }, "no DoT can show")
		t.eq(#engine.logs, 1)
		t.ok(engine.Status.tracked_templates({}).bleed, "the registry's templates are still tracked")
	end },

	{ "values worked out by hand (UT-10)", function(t)
		local engine = new_engine(t, { settings = { skullcrusher_display = "percent", empyric_shock_display = "percent" } })
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		local function show(adds)
			fake:clear()

			for _, add in ipairs(adds) do
				fake:add(add[1], 0, add[2])
			end

			fake:update(0.01)
			engine:poll(st, fake)
		end

		local function percent_of(id)
			return st.percent[engine.index[id]]
		end

		-- Soften Them Up.
		show({ { "ogryn_recieve_damage_taken_increase_debuff", 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "14.999999999999991")
		t.same(engine:present(st, "damage_taken"), { text = "15%", color = YELLOW, icon = engine.mod.textures.damage_taken,
			font_size = 11, centered = true, text_color = YELLOW })

		-- Soften Them Up and Valuable Distraction: 1.15 x 1.2.
		show({ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "ogryn_taunt_increased_damage_taken_buff", 1 } })
		t.eq(percent_of("damage_taken"), ((1 + 0.15) * 1.2 - 1) * 100)
		t.eq(engine:present(st, "damage_taken").text, "38%")
		t.same(engine:present(st, "damage_taken").color, ORANGE)

		-- Enfeeble: x1.10 per template present, as the game multiplies every instance's stat.
		local smite, charged, strike = "psyker_protectorate_spread_chain_lightning_interval_improved",
			"psyker_protectorate_spread_charged_chain_lightning_interval_improved", "psyker_heavy_swings_shock_improved"

		show({ { smite, 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "10.000000000000009")
		t.eq(engine:present(st, "damage_taken").text, "10%")
		t.same(engine:present(st, "damage_taken").color, WHITE)
		show({ { smite, 1 }, { strike, 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "21.000000000000018")
		t.eq(engine:present(st, "damage_taken").text, "21%")
		t.same(engine:present(st, "damage_taken").color, YELLOW)
		show({ { smite, 1 }, { charged, 1 }, { strike, 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "33.100000000000037")
		t.eq(engine:present(st, "damage_taken").text, "33%")
		t.same(engine:present(st, "damage_taken").color, ORANGE)
		-- One template from two Psykers is one instance at 2 stacks, its stat counted once (max_stacks 1).
		show({})
		fake:set_stacks(smite, 2, 0)
		engine:poll(st, fake)
		t.eq(string.format("%.17g", percent_of("damage_taken")), "10.000000000000009")
		t.eq(engine:present(st, "damage_taken").text, "10%")

		-- Remote Detonation's shock: x1.10, after Enfeeble.
		show({ { "adamant_whistle_electrocution", 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "10.000000000000009")
		t.same(engine:present(st, "damage_taken").color, WHITE)
		show({ { strike, 1 }, { "adamant_whistle_electrocution", 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "21.000000000000018")
		t.eq(engine:present(st, "damage_taken").text, "21%")
		show({ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "ogryn_taunt_increased_damage_taken_buff", 1 },
			{ "adamant_whistle_electrocution", 1 } })
		t.eq(string.format("%.17g", percent_of("damage_taken")), "51.800000000000004")
		t.eq(engine:present(st, "damage_taken").text, "52%")
		t.same(engine:present(st, "damage_taken").color, RED)

		-- The Mortis next hit: +2.5 after the other additions.
		show({ { "hordes_buff_increase_next_hit_damage", 1 } })
		t.eq(percent_of("damage_taken"), 250)
		-- Four characters: the centred text's smaller size.
		t.same(engine:present(st, "damage_taken"), { text = "250%", color = MAGENTA,
			icon = engine.mod.textures.damage_taken, font_size = 9, centered = true, text_color = YELLOW })
		show({ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "hordes_buff_increase_next_hit_damage", 1 } })
		t.eq(percent_of("damage_taken"), 265)
		t.eq(engine:present(st, "damage_taken").text, "265%")

		-- The Icon of Purity: x1.15, or x1.30 while its switch function picks the second table (the
		-- fixture's stand-in: source_unit "banner_near"), last of the multipliers.
		local banner, soften = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier",
			"ogryn_recieve_damage_taken_increase_debuff"

		local function banner_case(adds, near, percent, text, color)
			show(adds)

			if near then
				fake:set_context(banner, "source_unit", "banner_near")
				engine:poll(st, fake)
			end

			t.eq(string.format("%.17g", percent_of("damage_taken")), percent, text)
			t.eq(engine:present(st, "damage_taken").text, text)
			t.same(engine:present(st, "damage_taken").color, color, text)
		end

		banner_case({ { banner, 1 } }, false, "14.999999999999991", "15%", YELLOW)
		banner_case({ { banner, 1 } }, true, "30.000000000000004", "30%", ORANGE)
		banner_case({ { soften, 1 }, { banner, 1 } }, false, "32.249999999999979", "32%", ORANGE)
		-- 49.5 % in real numbers.
		banner_case({ { soften, 1 }, { banner, 1 } }, true, "49.499999999999986", "49%", RED)
		banner_case({ { "ogryn_taunt_increased_damage_taken_buff", 1 }, { banner, 1 } }, true, "56.000000000000007", "56%",
			RED)
		-- 26.5 % in real numbers.
		banner_case({ { "adamant_whistle_electrocution", 1 }, { banner, 1 } }, false, "26.499999999999989", "26%", YELLOW)
		banner_case({ { soften, 1 }, { "adamant_whistle_electrocution", 1 }, { banner, 1 } }, false, "45.47499999999998",
			"45%", RED)
		banner_case({ { "veteran_improved_tag_debuff", 6 }, { banner, 1 } }, true, "74.212433281250071", "74%", MAGENTA)
		banner_case({ { smite, 1 }, { strike, 1 }, { "adamant_whistle_electrocution", 1 }, { banner, 1 } }, true,
			"73.030000000000058", "73%", MAGENTA)

		-- Focus Target: 1.05 to the power of its stacks, at most 6.
		show({ { "veteran_improved_tag_debuff", 8 } })
		t.eq(percent_of("damage_taken"), (math.pow(1.05, 6) - 1) * 100)
		t.eq(engine:present(st, "damage_taken").text, "34%")

		-- Brittleness: capped per source, at most 100 % and 40 stacks.
		show({ { "rending_debuff", 20 }, { "rending_debuff_medium", 3 }, { "rending_burn_debuff", 25 },
			{ "phosphor_rending_debuff", 1 }, { "shotgun_special_rending_debuff", 1 } })
		t.eq(percent_of("brittleness"), 100)
		t.eq(st.stacks[engine.index.brittleness], 40)
		t.same(engine:present(st, "brittleness"), { text = "100%", color = MAGENTA, icon = engine.mod.textures.brittleness,
			font_size = 9, centered = true, text_color = YELLOW })

		-- The Hive Scum passives: 10 % a stack, at most 2 stacks each, in rending_debuff's 2.5 % units.
		local ranged = "broker_passive_ranged_apply_brittleness_stack"
		local melee = "broker_passive_melee_apply_brittleness_stack"

		show({ { ranged, 3 } })
		t.eq(percent_of("brittleness"), 20)
		t.eq(st.stacks[engine.index.brittleness], 8)
		t.same(engine:present(st, "brittleness").color, YELLOW)
		show({ { ranged, 3 }, { melee, 2 } })
		t.eq(percent_of("brittleness"), 40)
		t.eq(st.stacks[engine.index.brittleness], 16)
		t.same(engine:present(st, "brittleness").color, RED)
		show({ { ranged, 3 }, { melee, 2 }, { "rending_debuff", 8 } })
		t.eq(percent_of("brittleness"), 60)
		t.eq(st.stacks[engine.index.brittleness], 24)
		t.eq(engine:present(st, "brittleness").text, "60%")
		t.same(engine:present(st, "brittleness").color, MAGENTA)

		-- Empyric Shock: 1.06 to the power of 5 stacks, 33.82 %.
		show({ { "psyker_force_staff_quick_attack_debuff", 7 } })
		t.eq(st.stacks[engine.index.empyric_shock], 5)
		t.eq(percent_of("empyric_shock"), (math.pow(1.06, 5) - 1) * 100)
		t.eq(engine:present(st, "empyric_shock").text, "34%")
		t.same(engine:present(st, "empyric_shock").color, RED)

		-- Skullcrusher: 10 % a stack, coloured by stacks.
		show({ { "increase_damage_received_while_staggered", 3 } })
		t.eq(engine:present(st, "skullcrusher").text, "30%")
		t.same(engine:present(st, "skullcrusher").color, YELLOW)

		-- Melee damage taken: 15 % a source present, red from two.
		show({ { "ogryn_staggering_damage_taken_increase", 1 } })
		t.eq(percent_of("melee_damage_taken"), 15)
		t.same(engine:present(st, "melee_damage_taken").color, WHITE)
		show({ { "ogryn_staggering_damage_taken_increase", 1 }, { "adamant_staggering_enemies_take_more_damage", 1 } })
		t.eq(percent_of("melee_damage_taken"), 30)
		t.same(engine:present(st, "melee_damage_taken").color, RED)

		-- Toxin: the stacks of its four templates added up.
		show({ { "neurotoxin_interval_buff", 2 }, { "neurotoxin_interval_buff3", 3 }, { "exploding_toxin_interval_buff", 4 } })
		t.eq(st.stacks[engine.index.toxin], 9)
		t.eq(engine:present(st, "toxin").text, "9")
	end },

	{ "the strongest rule: the first source wins a tie; a drain's time on another entry's settings", function(t)
		local registry = {
			{ id = "skullcrusher", category = "debuff", toggle = "skullcrusher", rule = "strongest",
				stat = "damage_vs_staggered",
				sources = { { "increase_damage_received_while_staggered" }, { "fixture_staggered_20" } },
				text = { _ = "percent" }, color = { 255, 255, 255, 255 } },
			-- Sanctification's holy, on Bleed's settings: a drain (the timer model).
			{ id = "bleed", category = "dot", toggle = "bleed", rule = "stacks", sources = { { "holy" } },
				mode = { "bleed_display", "stacks" }, text = { time = "time", icon_only = "none", _ = "stacks" },
				time = "drain", color = "bleed" },
		}
		local engine = new_engine(t, { registry = registry })
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		t.same(engine.logs, {})
		fake:add("increase_damage_received_while_staggered", 0, 3)
		fake:add("fixture_staggered_20", 0, 3)
		engine:poll(st, fake)
		t.eq(st.percent[1], 30, "a tie keeps the first source's 10 %")
		fake:add("fixture_staggered_20", 0)
		engine:poll(st, fake)
		t.eq(st.percent[1], 80, "4 stacks at 20 %")

		fake:add("holy", 0, 4)
		engine:poll(st, fake)
		t.eq(st.time[2], false, "no time while the mode is stacks")
		t.eq(engine:present(st, "bleed").text, "4")
		engine:set("bleed_display", "time")
		engine:poll(st, fake)
		-- Polled at 0, its start: the window's 1 s ends with its first tick at 1 s, then 1 s a stack.
		t.eq(st.time[2], 4)
		t.eq(engine:present(st, "bleed").text, "4")
		fake:add("holy", 0, 3)
		engine:poll(st, fake)
		t.eq(st.time[2], 7)
		t.eq(engine:present(st, "bleed").text, "7")
	end },

	-- Increment 13: Sanctification, on the holy template ------------------------------------------

	{ "Sanctification is never Burn: Burn's sources, holy's reader, and each DoT over the 16 subsets (S4)", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local templates = engine.fixture.templates
		local rnd = scenarios_of(t).lcg(1313)
		-- The four templates with the burning keyword, and the DoT that reads each.
		local burning = { "flamer_assault", "holy", "warp_fire", "phosphor_burn" }
		local reader = { flamer_assault = "burn", holy = "sanctification", warp_fire = "warpfire",
			phosphor_burn = "phosphor_burn" }

		t.same(Status.REGISTRY[engine.index.burn].sources, { { "flamer_assault" } }, "Burn reads flamer_assault only")
		t.same(Status.REGISTRY[engine.index.sanctification].sources, { { "holy" } })

		for _, name in ipairs(burning) do
			t.ok(contains(templates[name].keywords, "burning"), name .. " has the burning keyword")
			t.same(Status.tracked_templates({})[name], { reader[name] }, name .. " counts for one DoT")
		end

		local subsets = 0

		for mask = 0, 15 do
			for _ = 1, 4 do
				local fake = engine:fake({ expire = false })
				local st = engine:state()
				local stacks = {}

				for k, name in ipairs(burning) do
					if bit.band(mask, bit.lshift(1, k - 1)) ~= 0 then
						stacks[name] = 1 + rnd(templates[name].max_stacks_cap)
						fake:add(name, 0, stacks[name])
					end
				end

				fake:update(0.01)
				engine:poll(st, fake)

				local active = {}

				for _, name in ipairs(burning) do
					local id = reader[name]
					local i = engine.index[id]
					local where = string.format("subset %d, %s", mask, id)

					t.eq(st.on[i], stacks[name] ~= nil, where .. ": shown")

					if stacks[name] then
						active[#active + 1] = id

						if id ~= "phosphor_burn" then
							t.eq(st.stacks[i], stacks[name], where .. ": its own template's stacks")
							t.eq(engine:present(st, id).text, tostring(stacks[name]), where .. ": its text")
						end
					end
				end

				t.eq(#engine:active(st), #active, "subset " .. mask .. ": nothing else shows")
				subsets = subsets + 1
			end
		end

		t.eq(subsets, 64)
	end },

	{ "Sanctification's gating: its toggle, the DoT combos only, and full debug with the toggle off (UT-09)", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		for _, id in ipairs(toggles(engine)) do
			engine:set(id, false)
		end

		engine:set("sanctification", true)
		engine:refresh()
		t.same(Status.ANY, { [0] = false, false, true, true }, "only its toggle on: the combos with DoTs")

		fake:add("holy", 0, 5)
		fake:add("flamer_assault", 0, 2)
		fake:update(0.01)

		for combo = 3, 0, -1 do
			engine:refresh()
			Status.step(st, fake, "unit", combo)
			t.same(engine:active(st), combo >= 2 and { "sanctification" } or {}, "combo " .. combo)
		end

		engine:set("sanctification", false)
		engine:poll(st, fake)
		t.same(engine:active(st), {}, "its toggle off")
		t.same(Status.ANY, { [0] = false, false, false, false })

		engine.full_debug = true
		engine:poll(st, fake)
		t.same(engine:active(st), { "burn", "sanctification" }, "full debug shows it with its toggle off")
		engine:poll(st, fake, 1)
		t.same(engine:active(st), {}, "never with the debuffs alone")
	end },

	-- Engine A has the default registry with Sanctification's toggle off; engine B the registry
	-- without the entry; engine C the default registry with the toggle on, whose enemies never carry
	-- holy. All three take the same steps: every fixture template (holy among them) added, removed and
	-- progressed, every other toggle and the display modes changed, combos, writes, Stagger. A's and
	-- C's states, mapped to B's by id, equal B's, and A's polls cost what B's do.
	{ "Sanctification off costs nothing: its polls equal a registry's without it, and read nothing of holy (S3)",
		function(t)
		local Scenarios = scenarios_of(t)
		local defaults = new_engine(t).Status.DEFAULT_REGISTRY
		local without = {}

		for i = 1, #defaults do
			if defaults[i].id ~= "sanctification" then
				without[#without + 1] = defaults[i]
			end
		end

		local settings = { sanctification = false, stagger = true, chordclaw_bleed_display = "time" }
		local a = new_engine(t, { settings = settings })
		local b = new_engine(t, { settings = settings, registry = without })
		local c = new_engine(t, { settings = { sanctification = true, stagger = true,
			chordclaw_bleed_display = "time" } })
		local names = a.fixture.names
		local breeds = { a.BREEDS.gunner, a.BREEDS.poxwalker }
		local variants = { {}, { variant = "methods_only" } }
		local fakes, states = { {}, {}, {} }, { {}, {}, {} }
		local engines = { a, b, c }
		local rnd = Scenarios.lcg(1303)
		local toggle_ids, modes = {}, {}
		local combo, now, carried, shown, changes = 3, 0, 0, 0, 0

		for _, id in ipairs(toggles(b)) do
			toggle_ids[#toggle_ids + 1] = id
		end

		for _, d in ipairs(support(t, "settings").describe(support(t, "settings").load(t.Env))) do
			if d.type == "dropdown" and d.id:find("_display$") and d.id ~= "sanctification_display" then
				modes[#modes + 1] = d
			end
		end

		for e = 1, 3 do
			for v = 1, #variants do
				fakes[e][v] = engines[e]:fake(variants[v])
			end

			for k = 1, #breeds do
				states[e][k] = engines[e]:state(breeds[k])
			end
		end

		-- C's enemies never carry holy.
		local function each_fake(fn, name)
			for e = 1, 3 do
				if not (e == 3 and name == "holy") then
					for v = 1, #variants do
						fn(fakes[e][v])
					end
				end
			end
		end

		for step = 1, 3000 do
			local roll = rnd(20)

			now = now + (1 + rnd(10)) / 100

			if roll < 6 then
				-- holy a third of the time: it lasts 1 s.
				local name = rnd(3) == 0 and "holy" or names[1 + rnd(#names)]
				local count = 1 + rnd(3)

				each_fake(function(fake)
					fake:add(name, now, count)
				end, name)
			elseif roll < 8 then
				local name = names[1 + rnd(#names)]

				each_fake(function(fake)
					fake:remove(name)
				end, name)
			elseif roll == 8 then
				local name = names[1 + rnd(#names)]
				local progress = rnd(101) / 100

				each_fake(function(fake)
					fake:set_progress(name, progress, now)
				end, name)
			elseif roll == 9 then
				local id, value = toggle_ids[1 + rnd(#toggle_ids)], rnd(3) ~= 0

				for e = 1, 3 do
					engines[e]:set(id, value)
				end
			elseif roll == 10 then
				local d = modes[1 + rnd(#modes)]
				local value = d.options[1 + rnd(#d.options)]

				for e = 1, 3 do
					engines[e]:set(d.id, value)
				end
			elseif roll == 11 then
				combo = rnd(4)
			end

			a.stagger_active = rnd(3) == 0
			a.stagger_left = rnd(4) > 0 and rnd(30) / 10 or nil

			for e = 1, 3 do
				engines[e].stagger_active, engines[e].stagger_left = a.stagger_active, a.stagger_left

				for v = 1, #variants do
					fakes[e][v]:update(now)
				end

				engines[e]:refresh()
			end

			-- A's polls walk B's entries: the switched-off entry is in no combo's list.
			t.same(list_n(a.Status), list_n(b.Status), "step " .. step .. ": the entries a poll walks, per combo")

			carried = carried + ((fakes[1][1]:current_stacks("holy") or 0) > 0 and 1 or 0)

			for v = 1, #variants do
				for k = 1, #breeds do
					local where = string.format("step %d, variant %d, %s, combo %d", step, v, breeds[k].name, combo)
					local s = k + (v - 1) * #breeds
					local sa, sb, sc = states[1][s], states[2][s], states[3][s]

					if not sa then
						for e = 1, 3 do
							states[e][s] = engines[e]:state(breeds[k])
						end

						sa, sb, sc = states[1][s], states[2][s], states[3][s]
					end

					local ra = a.Status.step(sa, fakes[1][v], "unit", combo)
					local rb = b.Status.step(sb, fakes[2][v], "unit", combo)
					local rc = c.Status.step(sc, fakes[3][v], "unit", combo)

					t.eq(ra, rb, where .. ": the result")
					t.eq(rc, rb, where .. ": C's result")
					t.eq(states_differ_by_id(a, sa, b, sb, breeds[k]), nil, where .. ": A's state")
					t.eq(states_differ_by_id(c, sc, b, sb, breeds[k]), nil, where .. ": C's state")

					if rnd(2) == 0 then
						for e = 1, 3 do
							engines[e].Status.mark_shown(states[e][s])
						end
					end

					shown = shown + (sb.n > 0 and 1 or 0)
					changes = changes + (rb and 1 or 0)
				end
			end

			t.eq(a.stagger_calls, b.stagger_calls, "step " .. step .. ": provider calls")
		end

		local ca, cb = a.Status.counters, b.Status.counters

		t.eq(ca.polls, cb.polls, "polls")
		t.eq(ca.buffs_scanned, cb.buffs_scanned, "buffs scanned")
		t.eq(ca.fallbacks, cb.fallbacks, "fallbacks")
		t.ok(carried > 2000 and shown > 6000 and changes > 1500 and ca.fallbacks > 0, string.format(
			"steps with holy %d, states with an indicator %d, changes %d, fallbacks %d", carried, shown, changes,
			ca.fallbacks))

		-- A's polls of an enemy carrying holy, with its toggle off, allocate nothing.
		local fake, st = fakes[1][1], states[1][1]

		fake:add("holy", now, 5)
		fake:update(now)
		a:refresh()
		a.Status.step(st, fake, "unit", 3)
		a.Status.step(st, fake, "unit", 3)
		t.eq(allocated(function()
			for _ = 1, 1000 do
				a.Status.step(st, fake, "unit", 3)
				a.Status.mark_shown(st)
			end
		end), 0, "KB allocated by 1,000 polls")

		-- Getters only: after one poll learns holy's keyword mask (Electrocuted is on), a poll calls
		-- none of holy's getters but its name with the toggle off, and its template and stack count
		-- with it on.
		local engine = new_engine(t, { settings = { sanctification = false } })
		local methods = engine:fake({ variant = "methods_only", expire = false })
		local methods_st = engine:state()

		methods:add("holy", 0, 5)
		methods:update(0.01)
		engine:poll(methods_st, methods)

		for _, on in ipairs({ false, true, false }) do
			engine:set("sanctification", on)
			engine:poll(methods_st, methods)
			methods:reset_calls()
			engine:poll(methods_st, methods)
			t.same(methods.calls, on and
				{ ["buff:template_name"] = 1, ["buff:template"] = 1, ["buff:stack_count"] = 1 } or
				{ ["buff:template_name"] = 1 }, "toggle " .. tostring(on))
		end
	end },

	{ "Sanctification's display modes: Stacks, Time (s) as its drain, Icon only and DoT numbers only", function(t)
		local engine = new_engine(t, { settings = { dot_text_font_size = 18 } })
		local fake = engine:fake({ expire = false })
		local st = engine:state()
		local i = engine.index.sanctification
		local textures, colors = engine.mod.textures, engine.mod.colors

		-- Stacks, the default: 1 to 20, the cap.
		for n = 1, 22 do
			fake:add("holy", 0)
			fake:update(0.01)
			engine:poll(st, fake)

			local stacks = math.min(n, 20)

			t.eq(st.stacks[i], stacks)
			t.eq(st.time[i], false, "no time in Stacks")
			t.same(engine:present(st, "sanctification"), { text = tostring(stacks), color = colors.sanctification,
				icon = textures.sanctification, font_size = 18, centered = false, text_color = YELLOW })
		end

		-- Time (s): a drain, as every DoT's (the timer model), polled at gameplay time 1: the window's
		-- end, which here is also its next tick (the fake keeps the tick an interval after the start),
		-- then 1 s a stack; never 0 while a stack is left. Its window ends at 1 + progress.
		engine:set("sanctification_display", "time")
		engine.env.t = 1

		for n = 20, 1, -1 do
			fake:set_progress("holy", n % 3 == 0 and 0 or n / 20, 1)
			engine:poll(st, fake)

			local tick = fake:instance("holy")._next_interval_t

			t.eq(st.time[i], math.max(tick - 1, 0.001) + (n - 1) * 1, n .. " stacks")
			t.eq(engine:present(st, "sanctification").text, tostring(n))
			fake:remove("holy")
		end

		engine:poll(st, fake)
		t.same(engine:active(st), {}, "gone with its last stack")

		-- Icon only, a value outside the dropdown (stacks) and none (the default, stacks).
		fake:add("holy", 0, 7)
		engine:set("sanctification_display", "icon_only")
		engine:poll(st, fake)
		t.same(engine:present(st, "sanctification"), { text = "", color = colors.sanctification,
			icon = textures.sanctification, font_size = 18, centered = false, text_color = YELLOW })
		engine:set("sanctification_display", "percent")
		engine:poll(st, fake)
		t.eq(engine:present(st, "sanctification").text, "7")
		t.eq(st.time[i], false)
		engine:set("sanctification_display", engine.UNSET)
		engine:poll(st, fake)
		t.eq(engine:present(st, "sanctification").text, "7")

		-- DoT numbers only: the number in Sanctification's colour without the icon in Stacks and Time (s),
		-- the icon in Icon only.
		engine:set("dot_numbers_only", true)

		for _, mode in ipairs({ "stacks", "time" }) do
			engine:set("sanctification_display", mode)
			engine:poll(st, fake)
			t.same(engine:present(st, "sanctification"), { text = "7", color = colors.sanctification, font_size = 18,
				centered = true, text_color = colors.sanctification }, mode)
		end

		engine:set("sanctification_display", "icon_only")
		engine:poll(st, fake)
		t.same(engine:present(st, "sanctification"), { text = "", color = colors.sanctification,
			icon = textures.sanctification, font_size = 18, centered = false, text_color = YELLOW }, "icon only")

		-- The colour option: read when presented.
		engine:set("sanctification_color_option", "sanctification_color_option_three")
		t.same(engine:present(st, "sanctification").color, { 255, 232, 188, 109 })
		t.ok(engine:present(st, "sanctification").color == engine.mod.colors.sanctification)

		-- With the field check's duration progress off, Time (s) of every buff entry shows nothing,
		-- Sanctification's as a timed DoT's (decision D5 of increment 14); the stacks stay.
		engine = new_engine(t, { settings = { sanctification_display = "time", chordclaw_bleed_display = "time" } })
		fake = engine:fake()
		st = engine:state()
		fake:add("bleed_long", 0, 4)
		fake:add("holy", 0, 3)
		fake:update(1)
		fake._buffs[1]._duration_progress, fake._buffs[1].duration_progress = nil, false
		engine:poll(st, fake)
		t.eq(engine.Status.field_check().progress_off, true)
		t.eq(engine:present(st, "chordclaw_bleed").text, "")
		t.eq(engine:present(st, "sanctification").text, "")
		t.eq(st.time[engine.index.sanctification], false)
		t.eq(st.stacks[engine.index.sanctification], 3)
	end },

	{ "Sanctification's Time (s) on a host: the window with extra_duration and its owner's multiplier, then 1 s a stack (D5)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { settings = { sanctification_display = "time" } })
		local facts = Ref.facts(engine.fixture.templates.holy)
		local i = engine.index.sanctification
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		-- A Sister whose burning_duration stat is 2.6 (Mortis' boons at their most): holy's 1 s window
		-- lasts 2.6 s (interval_buff.lua:66-118), 3.9 s with 0.5 s of extra_duration (buff.lua:579-596).
		-- At 0 the window ends at 3.9, the first tick after it at 4 (its ticks at 1, 2, 3, 4: the fake
		-- keeps the first tick an interval after the start), then 1 s for each of the other 4 stacks.
		-- The 26.10.24 rule of increment 13 showed its 5 stacks x 1 s.
		fake:add("holy", 0, 5, 2.6)
		fake:add_duration("holy", 0.5)

		for _, case in ipairs({ { 0, 8, "8" }, { 0.5, 7.5, "8" }, { 2.2, 5.8, "6" }, { 3.95, 4.05, "5" },
			{ 4.2, 4.001, "5" } }) do
			engine:at(case[1], fake)
			engine:poll(st, fake)

			local reading = Ref.read(fake:instance("holy"), case[1])

			t.eq(st.time[i], Ref.encode(Ref.source(facts, reading, "host")), "the reference at " .. case[1])
			t.ok(math.abs(st.time[i] - case[2]) < 1e-9, "at " .. case[1] .. ": " .. tostring(st.time[i]))
			t.eq(engine:present(st, "sanctification").text, case[3], "at " .. case[1])
			t.eq(reading.duration, (1 + 0.5) * 2.6)
		end

		-- Without its owner's stat, the 1.5 s window: the first tick at 2, then 4 more.
		fake:clear()
		fake:add("holy", 0, 5)
		fake:add_duration("holy", 0.5)
		engine:at(0, fake)
		engine:poll(st, fake)
		t.eq(st.time[i], 6)
	end },

	{ "Sanctification's Time (s) is a drain of holy's 1 s window and 1 s interval, also the game's (UT-09)", function(t)
		local engine = new_engine(t)
		local entry = engine.Status.REGISTRY[engine.index.sanctification]
		local holy = engine.fixture.templates.holy
		local record

		for _, value in ipairs(engine.Status.source_values()) do
			if value.name == "holy" then
				record = value
			end
		end

		-- Decision D5 of increment 14: a drain, as every DoT's; increment 13 counted stacks x 1 s.
		t.eq(entry.time, "drain")
		t.eq(entry.seconds_per_stack, nil)
		t.same({ record.kind, record.duration, record.interval, record.pause, record.silent },
			{ "drain", holy.duration, holy.interval, true, holy.max_stacks_cap },
			"the engine's reading of the fixture")
		t.eq(holy.duration, 1)
		t.eq(holy.interval, 1)

		for _, pinned in ipairs(dofile(t.root .. "tests/Healthbars/fixtures/status_values.lua")) do
			if pinned.name == "holy" then
				t.same(pinned, record, "the pinned values (UT-30 pins them to the game's)")
			end
		end

		-- The game's template: HOLY_MAX_DURATION / HOLY_MAX_STACKS for both (weapon_buff_templates.lua:
		-- 3120-3121, 3140-3141).
		local source = t.Env.game_source()

		if source then
			local file = assert(io.open(source .. "scripts/settings/buff/weapon_buff_templates.lua", "rb"))
			local text = file:read("*a"):gsub("\r\n", "\n")

			file:close()

			local block = text:match("\ntemplates%.holy = (%b{})")

			t.ok(block, "no holy template")

			for _, field in ipairs({ "duration", "interval" }) do
				local over, under = block:match("\n\t" .. field .. " = ([%w_]+) / ([%w_]+),")

				t.ok(over, "holy's " .. field)

				local value = tonumber(text:match("\nlocal " .. over .. " = ([%d%.]+)\n")) /
					tonumber(text:match("\nlocal " .. under .. " = ([%d%.]+)\n"))

				t.eq(record[field], value, "the game's " .. field)
			end
		end
	end },

	{ "Time (s): the soonest timed source, none at a window's end, none from untimed sources alone", function(t)
		local engine = new_engine(t, { settings = { brittleness_indicator_display = "time", chordclaw_bleed_display = "time",
			stagger = true } })
		local fake = engine:fake({ expire = false })
		local st = engine:state()
		local i = engine.index.brittleness

		fake:add("rending_debuff", 0, 2)
		fake:add("shotgun_special_rending_debuff", 0)
		fake:set_progress("rending_debuff", 0.5, 0)
		fake:set_progress("shotgun_special_rending_debuff", 0.25, 0)
		engine:poll(st, fake)
		t.eq(st.time[i], 2, "min(5 x 0.5, 8 x 0.25)")
		t.eq(engine:present(st, "brittleness").text, "2")
		t.eq(engine:present(st, "brittleness").font_size, 14, "the debuff font in Time (s)")

		-- Progress 0 with stacks left: on a host only in the frame at the window's end, before the
		-- removal; no time then.
		fake:set_progress("rending_debuff", 0, 0)
		fake:set_progress("shotgun_special_rending_debuff", 0, 0)
		engine:poll(st, fake)
		t.eq(st.time[i], false)
		t.eq(engine:present(st, "brittleness").text, "")

		-- A client: the shotgun special's single stack is its cap (K = 1), where a renewal is only seen as a
		-- hit, so its 2 s are an estimate, and the soonest before the 2.5 s of rending_debuff's two stacks.
		-- At 4 s it leaves the 2.5 s exact. A copy at progress 0 has run out, just now: about to end, then
		-- unknown, where a host shows nothing.
		fake._is_server = false
		fake:set_progress("rending_debuff", 0.5, 0)
		fake:set_progress("shotgun_special_rending_debuff", 0.25, 0)
		engine:poll(st, fake)
		t.eq(st.time[i], -2, "a client's 2.5 s against an estimate of 2 s")
		t.eq(engine:present(st, "brittleness").text, "~2")
		fake:set_progress("shotgun_special_rending_debuff", 0.5, 0)
		engine:poll(st, fake)
		t.eq(st.time[i], 2.5, "a client's 2.5 s against an estimate of 4 s")
		fake:set_progress("rending_debuff", 0, 0)
		fake:set_progress("shotgun_special_rending_debuff", 0, 0)
		engine:poll(st, fake)
		t.eq(st.time[i], -0.001, "a client's copies at 0")
		t.eq(engine:present(st, "brittleness").text, "~1")
		engine.env.t = 0.7
		engine:poll(st, fake)
		t.eq(st.time[i], true, "a client's copies 0.7 s over")
		t.eq(engine:present(st, "brittleness").text, "?")
		engine.env.t = 0
		fake._is_server = true

		-- The Mortis grenade's rending has no duration (it lasts until the enemy dies): alone it shows
		-- no number, where 26.10.24 showed "0".
		fake:clear()
		fake:add("hordes_buff_grenade_explosion_applies_rending_debuff_effect", 0)
		engine:poll(st, fake)
		t.eq(st.time[i], false)
		t.eq(engine:present(st, "brittleness").text, "", "the grenade's rending alone")
		t.eq(engine:present(st, "brittleness").icon, engine.mod.textures.brittleness, "its icon stays")

		-- Chordclaw Bleed is a drain: half its window gone at 0 (its start -4.75, its ticks every
		-- 0.375 s from -4.375), the window ends at 4.75 and the first tick after it, at 5, takes the
		-- stack: 5 s.
		fake:add("bleed_long", 0)
		fake:set_progress("bleed_long", 0.5, 0)
		engine:poll(st, fake)
		t.eq(st.time[engine.index.chordclaw_bleed], 5)
		t.eq(engine:present(st, "chordclaw_bleed").text, "5")

		-- Not computed outside Time (s): no duration_progress or duration() call.
		engine:set("chordclaw_bleed_display", "stacks")
		engine:set("brittleness_indicator_display", "icon_text")
		fake:reset_calls()
		engine:poll(st, fake)
		t.eq(fake.calls["buff:duration_progress"], nil)
		t.eq(fake.calls["buff:duration"], nil)
		t.eq(st.time[engine.index.chordclaw_bleed], false)

		-- Stagger's seconds come from its source, shown in Time (s) only.
		engine.stagger_active, engine.stagger_left = true, 1.2
		engine:poll(st, fake)
		t.eq(st.time[engine.index.stagger], 1.2)
		t.eq(engine:present(st, "stagger").text, "2")
		engine:set("stagger_display", "icon_only")
		t.eq(engine:present(st, "stagger").text, "")
		t.eq(engine:present(st, "stagger").font_size, 14)
	end },

	-- Increment 14: the timer model on a host (#157) ----------------------------------------------

	{ "Time (s) on a host, case by case: windows and their minimum, drains in every phase, the pause, no duration (UT-12)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
			sanctification_display = "time", brittleness_indicator_display = "time", skullcrusher_display = "time" } })
		local Status, templates = engine.Status, engine.fixture.templates
		local fake = engine:fake({ expire = false })
		local st = engine:state(engine.BREEDS.executor)
		local NOW = 100

		-- A buff's fields as the game's update leaves them at gameplay time NOW (buff.lua:29-62,
		-- interval_buff.lua:30-48): start S, next tick N, n stacks, extra_duration, the pause flag, and
		-- its progress from S and its duration() (or p, for a start in the future: held at 1).
		local function set(name, fields)
			local buff = fake:instance(name)

			if not buff then
				fake:add(name, NOW, 1, fields.stat)
				buff = fake:instance(name)
			end

			local d = buff.__d

			d.stacks, buff._template_context.stack_count = fields.n or 1, fields.n or 1
			d.start, buff._start_time = fields.S, fields.S
			d.data.extra_duration = fields.extra

			local D = Ref.read(buff, NOW).duration
			local p = fields.p or D and (D - (NOW - fields.S)) / D or 1

			p = p > 1 and 1 or p < 0 and 0 or p
			d.progress, buff._duration_progress = p, p

			if fields.N then
				buff._next_interval_t = fields.N
			end

			d.infinite, buff._infinite_duration_enabled = fields.paused == true, fields.paused == true

			return buff
		end

		-- The engine's time of entry `id` at NOW, which must be the reference model's for its sources
		-- (the soonest, for a window), bit for bit, and `value` (within 1e-9) with `text`.
		local function check(id, value, text, label)
			engine.env.t = NOW
			engine:poll(st, fake)

			local i = engine.index[id]
			local results = {}
			local entry = Status.REGISTRY[i]

			for _, source in ipairs(entry.sources) do
				local buff = fake:instance(source[1])

				if buff then
					local class, seconds, floor = Ref.source(Ref.facts(templates[source[1]]), Ref.read(buff, NOW), "host")

					results[#results + 1] = { class, seconds, floor }
				end
			end

			local expected = Ref.encode(Ref.combine(entry.time == "drain" and "max" or "min", results, false))

			t.eq(st.time[i], expected, label .. ": the reference model")

			if type(value) == "number" then
				t.ok(type(st.time[i]) == "number" and math.abs(st.time[i] - value) < 1e-9,
					label .. ": " .. tostring(st.time[i]) .. ", worked out " .. value)
			else
				t.eq(st.time[i], value, label)
			end

			t.eq(engine:present(st, id).text, text, label .. ": the text")
		end

		-- Chordclaw Bleed (9.5 s window, a tick every 0.375 s, interval_buff.lua:30-48).
		-- In the window: the first tick at or after the window's end (104.5) is 95.375 + 25 x 0.375 =
		-- 104.75, then 2 more stacks: 4.75 + 0.75.
		set("bleed_long", { S = 95, N = 95.375, n = 3 })
		check("chordclaw_bleed", 5.5, "6", "the window, its next tick before its end")
		-- After the window, before the next tick takes a stack: 100.25 - 100 + 2 x 0.375.
		set("bleed_long", { S = 90, N = 100.25, n = 3 })
		check("chordclaw_bleed", 1, "1", "after the window, the next tick ahead")
		-- A tick exactly at the window's end takes the first stack.
		set("bleed_long", { S = 90.75, N = 100.25, n = 2 })
		check("chordclaw_bleed", 0.625, "1", "the next tick at the window's end")
		-- A tick due before now but not yet run (it runs in the first frame past it): at least 0.001 s.
		set("bleed_long", { S = 90, N = 99.8, n = 1 })
		check("chordclaw_bleed", 0.001, "1", "the last stack's tick overdue: the minimum")
		set("bleed_long", { S = 90, N = 99.8, n = 4 })
		check("chordclaw_bleed", 0.001 + 3 * 0.375, "2", "the minimum, then 3 more ticks")
		-- A refresh during the drain moves the window, never the ticks (buff.lua:680-700): the first tick
		-- at or after 109.5 is 100.25 + 25 x 0.375 = 109.625.
		set("bleed_long", { S = 100, N = 100.25, n = 4 })
		check("chordclaw_bleed", 9.625 + 3 * 0.375, "11", "refreshed during the drain")
		fake:remove("bleed_long", 4)

		-- Phosphor Burn, new: 20 s window, a tick every 0.55 s from 100.55: the first at or after 120 is
		-- 100.55 + 36 x 0.55 (the oracle showed "20" for its 20 s window, the stack lasts 20.35 s).
		set("phosphor_burn", { S = 100, N = 100.55 })
		check("phosphor_burn", 20.35, "21", "a fresh Phosphor Burn")
		fake:remove("phosphor_burn")

		-- Sanctification of an owner whose burning_duration is 2.6, with 0.5 s of extra_duration: a window
		-- of (1 + 0.5) x 2.6 = 3.9 s (buff.lua:579-596, interval_buff.lua:50-54), ending at 103.9; the
		-- first tick after it at 104, then 4 more stacks, 1 s each. Without the stat 1.5 s (6), without
		-- the extra 2.6 s (7).
		set("holy", { S = 100, N = 101, n = 5, extra = 0.5, stat = 2.6 })
		check("sanctification", 8, "8", "the multiplier and extra_duration")
		-- Paused (its conditional_infinite_duration_func holds, buff.lua:36-50): unknown, "?" with its icon.
		set("holy", { S = 100, N = 101, n = 5, extra = 0.5, paused = true })
		check("sanctification", true, "?", "paused")
		t.eq(engine:present(st, "sanctification").icon, engine.mod.textures.sanctification, "the icon stays while paused")
		set("holy", { S = 100, N = 101, n = 5, extra = 0.5 })
		check("sanctification", 8, "8", "the pause over")
		fake:remove("holy", 5)

		-- Windows: progress x duration(), the soonest of Brittleness's sources.
		set("rending_debuff", { S = 97.5, n = 4 })
		check("brittleness", 2.5, "3", "a window half gone")
		set("saw_rending_debuff", { S = 96, n = 2 })
		check("brittleness", 1, "1", "the soonest of two")
		fake:remove("saw_rending_debuff", 2)
		set("rending_debuff", { S = 97.5, n = 4, extra = 3 })
		check("brittleness", 5.5, "6", "extra_duration lengthens the window")
		-- A shotgun special shell's start up to 0.3 s ahead (action_shoot_pellets.lua:766): its progress is
		-- held at 1 (buff.lua:57), 8 s shown where 8.3 are left.
		set("shotgun_special_rending_debuff", { S = 100.3, p = 1 })
		check("brittleness", 5.5, "6", "a start ahead, not the soonest")
		fake:remove("rending_debuff", 4)
		check("brittleness", 8, "8", "a start ahead: its whole duration")
		-- At the window's end, before the removal: no time from it; with nothing else timed, none.
		set("shotgun_special_rending_debuff", { S = 92, p = 0 })
		check("brittleness", false, "", "at the window's end")
		fake:remove("shotgun_special_rending_debuff")
		-- The Mortis grenade's has no duration: no time, the icon stays.
		fake:add("hordes_buff_grenade_explosion_applies_rending_debuff_effect", NOW, 2)
		check("brittleness", false, "", "without a duration")
		t.eq(engine:present(st, "brittleness").icon, engine.mod.textures.brittleness)
		set("rending_debuff", { S = 99, n = 1 })
		check("brittleness", 4, "4", "a timed source with it")
		fake:clear()

		set("increase_damage_received_while_staggered", { S = 100, n = 3 })
		check("skullcrusher", 5, "5", "Skullcrusher, new")

		-- Outside Time (s) nothing is read for it, and the time is no part of the visibility signature: a
		-- countdown changes the text, not the signature.
		set("bleed_long", { S = 95, N = 95.375, n = 3 })
		engine:poll(st, fake)

		for _, mode in ipairs({ "stacks", "time" }) do
			engine:set("chordclaw_bleed_display", mode)
			engine:set("skullcrusher_display", mode == "time" and "time" or "percent")
			engine:poll(st, fake)
			fake:reset_calls()

			local bleed_left, skullcrusher_left = math.huge, math.huge

			for k = 1, 10 do
				engine.env.t = NOW + k / 10
				fake:update(NOW + k / 10)
				t.eq(engine:poll(st, fake), false, mode .. ": no visibility change at " .. k)

				-- In Time (s) both timed sources are read in each poll: each gives a time, less than the
				-- last poll's.
				if mode == "time" then
					local bleed, skullcrusher = st.time[engine.index.chordclaw_bleed], st.time[engine.index.skullcrusher]

					t.ok(type(bleed) == "number" and bleed < bleed_left, "Chordclaw Bleed's time at " .. k .. ": " ..
						tostring(bleed))
					t.ok(type(skullcrusher) == "number" and skullcrusher < skullcrusher_left, "Skullcrusher's time at " ..
						k .. ": " .. tostring(skullcrusher))
					bleed_left, skullcrusher_left = bleed, skullcrusher
				end
			end

			if mode == "stacks" then
				t.eq(fake.calls["buff:duration"], nil, "no duration() outside Time (s)")
				t.eq(fake.calls["buff:duration_progress"], nil, "no progress outside Time (s)")
				t.eq(st.time[engine.index.chordclaw_bleed], false)
			else
				-- Both timed sources were read in each poll (above), from their buffs' fields: bleed_long
				-- (an interval buff) and increase_damage_received_while_staggered (a buff) have neither
				-- duration_func, inverse_duration_progress nor duration_per_stack, so their progress and
				-- duration() are the fields' (read_time). The methods are called only for a buff that lacks
				-- the fields (UT-11) or whose class or template the fields do not serve (UT-12, below).
				t.eq(fake.calls["buff:duration"], nil, "duration() from the fields")
				t.eq(fake.calls["buff:duration_progress"], nil, "the progress from its field")
			end
		end
	end },

	{ "Time (s) reads duration() from a Buff's and an IntervalBuff's fields as the methods compute it, and calls the methods without the fields (UT-12)",
		function(t)
		local engine = new_engine(t, { settings = { burn_display = "time", brittleness_indicator_display = "time" } })
		local fields, methods = engine:fake({ expire = false }), engine:fake({ variant = "methods_only", expire = false })
		local st, methods_st = engine:state(), engine:state()
		local burn, brittleness = engine.index.burn, engine.index.brittleness

		-- A client's rules: Burn (flamer_assault, an interval buff with a 4 s window and 0.5 s ticks) is an
		-- estimate, p x D + n x I, and Brittleness (rending_debuff, a buff below its cap) a window, p x D:
		-- both from D, and neither needs the ticks' fields the buffs without fields lack.
		engine.Status.set_peer("client")

		for _, fake in ipairs({ fields, methods }) do
			-- Burn of an owner whose burning_duration is 2.6, and 0.5 s of extra_duration on each.
			fake:add("flamer_assault", 0, 3, 2.6)
			fake:add("rending_debuff", 0, 2)
			fake:add_duration("flamer_assault", 0.5)
			fake:add_duration("rending_debuff", 0.5)
		end

		-- The methods' durations (buff.lua:579-596, interval_buff.lua:50-54): (4 + 0.5) x 2.6 and 5 + 0.5.
		local burn_duration = fields:instance("flamer_assault"):duration()
		local rending_duration = fields:instance("rending_debuff"):duration()

		t.ok(math.abs(burn_duration - 11.7) < 1e-12 and rending_duration == 5.5, burn_duration .. " " .. rending_duration)

		for k = 1, 5 do
			local p = k / 6

			for _, fake in ipairs({ fields, methods }) do
				fake:set_progress("flamer_assault", p, 0)
				fake:set_progress("rending_debuff", p, 0)
				fake:reset_calls()
			end

			engine:poll(st, fields)
			engine:poll(methods_st, methods)
			-- The same operands in the same order as the methods: bit for bit.
			t.eq(st.time[burn], -(p * burn_duration + 3 * 0.5), "the estimate, from the fields")
			t.eq(st.time[brittleness], p * rending_duration, "the window, from the fields")
			t.eq(fields.calls["buff:duration"], nil, "no duration() with the fields")
			t.eq(fields.calls["buff:duration_progress"], nil, "no duration_progress() with the field")
			-- Without the fields, the methods, for the two timed sources: the same times.
			t.eq(methods_st.time[burn], st.time[burn], "the estimate, from the methods")
			t.eq(methods_st.time[brittleness], st.time[brittleness], "the window, from the methods")
			t.eq(methods.calls["buff:duration"], 2, "duration() without the fields")
			t.eq(methods.calls["buff:duration_progress"], 2, "duration_progress() without the field")
		end
	end },

	{ "Time (s) calls the methods where the fields are not what they return: a proc buff, another class, duration_func, inverse_duration_progress, duration_per_stack (UT-12)",
		function(t)
		local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
		local Fake = support(t, "fake_buff_extension")
		local settings = { burn_display = "time", brittleness_indicator_display = "time" }

		local function counted(buff, name)
			local calls = buff.__d.calls

			calls[name] = (calls[name] or 0) + 1
		end

		-- Another class, as a later game could make one from IntervalBuff (synthetic: no class of 1.14.3
		-- is one): an interval buff's fields, the burning multiplier among them, but a duration_progress()
		-- and duration() of its own, half the progress and 7.25 s, which those fields do not give.
		local function another_class(buff)
			local Class = setmetatable({}, { __index = getmetatable(buff) })

			Class.__index = Class

			function Class:duration_progress()
				counted(self, "buff:duration_progress")

				return self.__d.progress * 0.5
			end

			function Class:duration()
				counted(self, "buff:duration")

				return 7.25
			end

			setmetatable(buff, Class)
			buff._duration_bonus_multiplier = 1.5
		end

		-- Each variant: its name, its change to a copy of the template, whether the progress and whether
		-- duration() must come from the methods (TIMER.source leaves them to the methods), and a change
		-- to the buff. Each makes those methods differ from what read_time computes from the buff's
		-- fields: the fake's proc buff keeps its raw progress at 1, and its Buff follows duration_func,
		-- inverse_duration_progress and duration_per_stack as buff.lua does.
		local variants = {
			{ "a proc buff", function(template)
				template.class_name = "proc_buff"
			end, true, true },
			{ "another class", function(template)
				template.class_name = "fixture_interval_subclass"
			end, true, true, another_class },
			{ "duration_func", function(template)
				template.duration_func = function()
					return 0.3
				end
			end, true, false },
			{ "inverse_duration_progress", function(template)
				template.inverse_duration_progress = true
			end, true, false },
			{ "duration_per_stack", function(template)
				template.duration_per_stack = true
			end, false, true },
		}

		-- Brittleness's rending_debuff, a Buff (a window: p x D), and Burn's flamer_assault, an
		-- IntervalBuff (a drain, on a client the estimate p x D + n x I) with a 2.6 burning multiplier;
		-- 0.5 s of extra_duration on each. A client's rules need no ticks' fields (as above).
		local sources = { { "rending_debuff", "brittleness", 2 }, { "flamer_assault", "burn", 3, 2.6 } }

		for _, source in ipairs(sources) do
			local name, stacks = source[1], source[3]

			for _, variant in ipairs(variants) do
				local label = name .. ", " .. variant[1]
				local templates = deep_copy(fixture.templates)

				variant[2](templates[name])

				local engine = new_engine(t, { settings = settings, buff_templates = templates })
				local fake = Fake.new({ templates = templates, expire = false })
				local st = engine:state()
				local i = engine.index[source[2]]

				engine.Status.set_peer("client")
				fake:add(name, 0, stacks, source[4])
				fake:add_duration(name, 0.5)

				local buff = fake:instance(name)
				local template = templates[name]

				if variant[5] then
					variant[5](buff)
				end

				local differ = 0

				for k = 1, 5 do
					fake:set_progress(name, k / 6, 0)

					-- The methods' values; then their calls are forgotten.
					local progress, duration = buff:duration_progress(), buff:duration()
					-- What read_time computes from the fields for a Buff or an IntervalBuff.
					local raw_duration = (template.duration + buff._template_data.extra_duration) *
						(rawget(buff, "_duration_bonus_multiplier") or 1)

					if variant[3] and rawget(buff, "_duration_progress") ~= progress or
						variant[4] and raw_duration ~= duration then
						differ = differ + 1
					end

					fake:reset_calls()
					engine:poll(st, fake)

					-- The same operands in the same order as read_time: bit for bit.
					local expected = progress * duration

					if i == engine.index.burn then
						expected = -(expected + stacks * template.interval)
					end

					t.eq(st.time[i], expected, label .. ": the time from the methods, poll " .. k)
					t.eq(fake.calls["buff:duration_progress"], variant[3] and 1 or nil, label ..
						": duration_progress() calls, poll " .. k)
					t.eq(fake.calls["buff:duration"], variant[4] and 1 or nil, label .. ": duration() calls, poll " .. k)
				end

				t.ok(differ >= 4, label .. ": polls whose fields are not what the methods give: " .. differ)
			end
		end
	end },

	{ "Time (s) on a host with the game's timing: a Phosphor Burn's ticks at 30 fps need the bound's window term (UT-12, S4)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { settings = { phosphor_burn_display = "time" } })
		local fake = engine:fake({ timing = "game" })
		local st = engine:state()
		local i = engine.index.phosphor_burn
		local I, f = 0.55, 1 / 30
		local polls, times, t_end = {}, {}, nil

		-- Its 36 ticks before the window's end each run in the first frame past them and schedule the
		-- next from there (interval_buff.lua:30-48): at 30 fps half a frame late each, 0.6 s in all.
		engine:at(0, fake)
		fake:add("phosphor_burn", 0)

		for frame = 1, 30 * 25 do
			local now = frame * f

			engine:at(now, fake)
			times[frame] = now

			local buff = fake:instance("phosphor_burn")

			if not buff then
				t_end = now

				break
			end

			if frame % 3 == 0 then
				engine:poll(st, fake)

				local W = buff._start_time + Ref.read(buff, now).duration

				t.eq(st.time[i], Ref.encode(Ref.source(Ref.facts(engine.fixture.templates.phosphor_burn),
					Ref.read(buff, now), "host")), "the reference at " .. now)
				polls[#polls + 1] = { frame = frame, v = st.time[i], n = buff.__d.stacks,
					j = Ref.ticks_before(buff._next_interval_t, W, I) }
			end
		end

		t.ok(t_end and t_end > 20, "removed after its window: " .. tostring(t_end))

		-- Shown (the text's number) - true (from that frame to the removal), from each poll to the next:
		-- within the host's bound (Ref.host_bounds), and below the bound without the window's ticks
		-- term, -(n + 1) f, in some frames of the window.
		local checked, old_fails, window = 0, 0, 0

		for k, p in ipairs(polls) do
			local last = k < #polls and polls[k + 1].frame - 1 or #times - 1
			local low, high = Ref.host_bounds("drain", p.n, p.j, f, I)
			local shown = math.ceil(p.v)

			for x = p.frame, last do
				local diff = shown - (t_end - times[x])

				checked = checked + 1
				t.ok(diff > low - 1e-9 and diff < high + 1e-9, string.format("shown %d at %.4f, removed at %.4f: %.4f " ..
					"outside (%.4f, %.4f), j %d", shown, times[x], t_end, diff, low, high, p.j))

				if p.j > 0 then
					window = window + 1

					if diff <= -(p.n + 1) * f then
						old_fails = old_fails + 1
					end
				end
			end
		end

		t.ok(checked > 550 and window > 500, "frames checked: " .. checked .. ", in the window: " .. window)
		t.ok(old_fails > 0, "frames below -(n + 1) f in the window: " .. old_fails)
	end },

	{ "Time (s) on a host against the game's timing: random fights, the reference model at every poll, every number within the bounds, never 0 (S4, S5)",
		function(t)
		local Ref = support(t, "timer_reference")
		local Scenarios = scenarios_of(t)
		local settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
			sanctification_display = "time", brittleness_indicator_display = "time", skullcrusher_display = "time",
			empyric_shock_display = "time" }
		-- Per entry: its sources here, and how they combine.
		local ENTRIES = {
			chordclaw_bleed = { "bleed_long" },
			phosphor_burn = { "phosphor_burn" },
			sanctification = { "holy" },
			brittleness = { "rending_debuff", "saw_rending_debuff", "shotgun_special_rending_debuff",
				"hordes_buff_grenade_explosion_applies_rending_debuff_effect" },
			skullcrusher = { "increase_damage_received_while_staggered" },
			empyric_shock = { "psyker_force_staff_quick_attack_debuff" },
		}
		local WINDOWS = { "rending_debuff", "saw_rending_debuff", "shotgun_special_rending_debuff",
			"increase_damage_received_while_staggered", "psyker_force_staff_quick_attack_debuff" }
		local NAMES = { "bleed_long", "phosphor_burn", "holy", "rending_debuff", "saw_rending_debuff",
			"shotgun_special_rending_debuff", "hordes_buff_grenade_explosion_applies_rending_debuff_effect",
			"increase_damage_received_while_staggered", "psyker_force_staff_quick_attack_debuff" }
		local totals = { polls = 0, checked = 0, numbers = 0, unknown = 0, none = 0, drains = 0, windows = 0 }

		for seed = 1, 10 do
			local engine = new_engine(t, { settings = settings })
			local templates = engine.fixture.templates
			local facts = {}

			for name, template in pairs(templates) do
				facts[name] = Ref.facts(template)
			end

			local fake = engine:fake({ timing = "game" })
			local st = engine:state(engine.BREEDS.executor)
			local rnd = Scenarios.lcg(7000 + seed)
			-- Polls kept per template since its last change, the frame times, the removals.
			local kept, times, dts, present = {}, {}, {}, {}
			local now, next_poll, frame = 0, 0.1, 0

			-- The polls kept for `name` (the entry's time came from it) checked against its removal at
			-- frame e.
			local function removed(name, e)
				local list = kept[name]

				kept[name] = nil

				for k = 1, list and #list or 0 do
					local p = list[k]
					local last = k < #list and list[k + 1].frame - 1 or e - 1
					local f = 0

					for x = p.frame + 1, e do
						f = math.max(f, dts[x])
					end

					local low, high = Ref.host_bounds(p.kind, p.n, p.j, f, p.I, p.o)
					local shown = math.ceil(p.v)

					for x = p.frame, last do
						local diff = shown - (times[e] - times[x])

						totals.checked = totals.checked + 1
						t.ok(diff > low - 1e-9 and diff < high + 1e-9, string.format("seed %d: %s shown %d at %.4f, " ..
							"removed at %.4f: %.4f outside (%.4f, %.4f), %s n %d j %d", seed, name, shown, times[x],
							times[e], diff, low, high, p.kind, p.n, p.j))
					end
				end
			end

			local function changed(name)
				kept[name] = nil
			end

			for _ = 1, 3000 do
				local dt = rnd(40) == 0 and 0.2 or (1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165))
				local roll = rnd(100)
				local name = NAMES[1 + rnd(#NAMES)]

				now = now + dt
				frame = frame + 1
				times[frame], dts[frame] = now, dt

				if roll < 6 then
					fake:add(name, now, 1 + rnd(3))
					changed(name)
				elseif roll < 8 and fake:instance(name) and templates[name].max_stacks then
					fake:refresh(name, now)
					changed(name)
				elseif roll < 9 then
					local window = WINDOWS[1 + rnd(#WINDOWS)]

					if fake:instance(window) then
						fake:add_duration(window, rnd(2) == 0 and 1.5 or -0.5)
						changed(window)
					end
				elseif roll < 10 then
					fake:set_keyword("infinite_holy_debuff", rnd(2) == 0)
					changed("holy")
				end

				engine:at(now, fake)

				-- Removals of this frame.
				for _, n in ipairs(NAMES) do
					local here = fake:instance(n) ~= nil

					if present[n] and not here then
						removed(n, frame)
					end

					present[n] = here
				end

				if now >= next_poll then
					next_poll = next_poll + 0.1
					engine:poll(st, fake)
					totals.polls = totals.polls + 1

					for id, sources in pairs(ENTRIES) do
						local i = engine.index[id]
						local active = false

						for k = 1, st.n do
							active = active or st.list[k] == i
						end

						if active then
							-- The model check: the reference's value, bit for bit.
							local results, by = {}, {}
							local drain = engine.Status.REGISTRY[i].time == "drain"

							for _, n in ipairs(sources) do
								local buff = fake:instance(n)

								if buff then
									local r = Ref.read(buff, now)
									local class, seconds, floor = Ref.source(facts[n], r, "host")

									results[#results + 1] = { class, seconds, floor }
									by[n] = { class, seconds, r }
								end
							end

							local value = st.time[i]
							local text = engine:present(st, id).text

							t.eq(value, Ref.encode(Ref.combine(drain and "max" or "min", results, false)),
								"seed " .. seed .. ", " .. id .. " at " .. now)
							-- Never 0: a number, "?" or nothing, and nothing only without a time to give.
							t.ok(text == "" or text == "?" or text:match("^[1-9]%d*$"), id .. ": " .. text)

							if value == false then
								totals.none = totals.none + 1
							elseif value == true then
								totals.unknown = totals.unknown + 1
							else
								totals.numbers = totals.numbers + 1
								t.ok(value > 0, id .. ": exact on a host")

								-- Keep the poll for the truth: the source whose time it is.
								for n, source in pairs(by) do
									if source[1] == Ref.EXACT and source[2] == value then
										local r = source[3]
										local list = kept[n] or {}

										kept[n] = list
										list[#list + 1] = { frame = frame, v = value, n = r.stacks,
											kind = drain and "drain" or "window", I = facts[n].interval or 0,
											o = facts[n].offset,
											j = drain and Ref.ticks_before(r.next, r.start + r.duration, facts[n].interval) or 0 }

										if drain then
											totals.drains = totals.drains + 1
										else
											totals.windows = totals.windows + 1
										end

										break
									end
								end
							end
						end
					end
				end
			end
		end

		-- 7,189 polls, 18,554 frames checked against a removal; 16,767 drain and 19,632 window times kept,
		-- 2,991 unknown (paused), 45 without a time.
		t.ok(totals.polls > 6000 and totals.checked > 15000, string.format("polls %d, frames checked %d", totals.polls,
			totals.checked))
		t.ok(totals.drains > 10000 and totals.windows > 10000 and totals.unknown > 1000 and totals.none > 20,
			string.format("drains %d, windows %d, unknown %d, none %d", totals.drains, totals.windows, totals.unknown,
				totals.none))
	end },

	{ "Time (s) reads the gameplay clock once per poll, only for a host's drain or a client's hits, own ticks and windows run out, and Status.init keeps a clock set before it",
		function(t)
		local calls = 0
		local engine

		engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
			sanctification_display = "time", brittleness_indicator_display = "time" }, clock = function()
			calls = calls + 1

			return engine.env.t
		end })

		local fake = engine:fake({ expire = false })
		local st = engine:state()

		fake:add("rending_debuff", 0, 2)
		engine:poll(st, fake)
		t.eq(calls, 0, "a window reads no clock")

		for _, name in ipairs({ "bleed_long", "phosphor_burn", "holy" }) do
			fake:add(name, 0, 2)
		end

		for k = 1, 5 do
			engine:at(k / 10, fake)
			engine:poll(st, fake)
			t.eq(calls, k, "one clock read for three drains, poll " .. k)
		end

		-- A client's rules read none without a hit, one for Sanctification's own ticks, one once a window has
		-- run out (the rending_debuff's 5 s), one for the hits of every source; any mode but Time (s) reads none.
		fake._is_server = false
		fake:add("phosphor_rending_debuff", 0)
		engine:set("sanctification_display", "icon_only")
		engine:poll(st, fake)
		t.eq(calls, 5, "a client")
		engine:set("sanctification_display", "time")
		engine:poll(st, fake)
		t.eq(calls, 6, "a client's own ticks")
		engine:at(5.3, fake)
		engine:poll(st, fake)
		t.eq(calls, 7, "a client's window run out")
		engine:note(st, { profile = "phosphor_pistol_m1_m1_dmg", damage = 10 }, 5.3)
		t.eq(st.hits[1] == 5.3 and st.hits[2] == 5.3, true, "both hits noted")

		for slot = 3, engine.Renewals.SLOTS do
			t.eq(st.hits[slot], false, "no hit of slot " .. slot)
		end

		engine:poll(st, fake)
		t.eq(calls, 8, "a client's window run out and two hits")
		fake._is_server = true

		for _, setting in ipairs({ "chordclaw_bleed_display", "phosphor_burn_display", "sanctification_display" }) do
			engine:set(setting, "icon_only")
		end

		engine:poll(st, fake)
		t.eq(calls, 8, "no drain in Time (s)")

		-- Without a clock a host's drain is its estimate (Status.set_clock(nil)); a clock set before an
		-- init without one stays (998ccc2's frozen marker file passes none).
		engine:set("chordclaw_bleed_display", "time")
		engine.Status.set_clock(nil)
		engine:poll(st, fake)
		t.ok(st.time[engine.index.chordclaw_bleed] < 0, "an estimate without a clock")

		local kept = new_engine(t, { settings = { chordclaw_bleed_display = "time" }, clock = false })
		local reads = 0

		kept.Status.set_clock(function()
			reads = reads + 1

			return 0
		end)
		kept.Status.init({
			setting = function(id)
				return kept.mod:get(id)
			end,
			mod = kept.mod,
			buff_settings = kept.env.G.require("scripts/settings/buff/buff_settings"),
			buff_templates = kept.env.G.require("scripts/settings/buff/buff_templates"),
		})

		local kept_fake = kept:fake({ expire = false })

		kept_fake:add("bleed_long", 0, 2)
		kept:poll(kept:state(), kept_fake)
		t.eq(reads, 1, "the clock set before an init without one")
	end },

	{ "HealthbarsCore.lua's gameplay clock reads the gameplay timer's _t, what TimeManager.time gives, and the methods without the fields",
		function(t)
		local env = t.Env.new()

		env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

		local Status = env:load("Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua").get_status()
		-- The clock the core gave the engine (Status.init's time), as Status.set_clock keeps it.
		local clock

		for k = 1, 255 do
			local name, value = debug.getupvalue(Status.set_clock, k)

			if name == "CLOCK" or name == nil then
				clock = value

				break
			end
		end

		t.eq(type(clock), "function", "the core's clock")

		-- A TimeManager and its Timers as the game's (scripts/foundation/managers/time/time_manager.lua,
		-- timer.lua): the timers by name in _timers, each with its time in _t, the main one from the
		-- start; register_timer, update, has_timer and time as there. The methods count their calls.
		local calls = {}
		local Timer = {}

		Timer.__index = Timer

		local function new_timer(name, parent, start_time, dt)
			return setmetatable({ _t = start_time or 0, _dt = dt, _name = name, _active = true, _local_scale = 1,
				_parent = parent, _children = {} }, Timer)
		end

		function Timer:update(dt)
			local local_dt = dt * self._local_scale

			for _, child in pairs(self._children) do
				child:update(local_dt)
			end

			self._dt = local_dt
			self._t = self._t + local_dt
		end

		function Timer:time()
			calls.timer_time = (calls.timer_time or 0) + 1

			return self._t
		end

		local TimeManager = {}

		TimeManager.__index = TimeManager

		function TimeManager:register_timer(name, parent_name, start_time)
			local parent = self._timers[parent_name]
			local timer = new_timer(name, parent, start_time, self._dt)

			parent._children[name] = timer
			self._timers[name] = timer
		end

		function TimeManager:update(dt)
			self._dt = dt
			self._timers.main:update(dt)
		end

		function TimeManager:has_timer(name)
			calls.has_timer = (calls.has_timer or 0) + 1

			return self._timers[name] and true or false
		end

		function TimeManager:time(name)
			calls.time = (calls.time or 0) + 1

			return self._timers[name]:time()
		end

		local time_manager = setmetatable({ _timers = { main = new_timer("main", nil, 0, 1 / 60) }, _dt = 1 / 60 },
			TimeManager)

		env.G.Managers.time = time_manager

		-- Before the client's clock sync registers the gameplay timer: nil, through has_timer.
		t.eq(clock(), nil, "no gameplay timer")
		t.same(calls, { has_timer = 1 }, "the methods without the timer")

		-- Registered at a server's time far from the main clock, then frames: the field, no call.
		time_manager:register_timer("gameplay", "main", 1000.25)

		for frame = 1, 30 do
			time_manager:update(frame % 3 == 0 and 1 / 30 or 1 / 165)

			for k in pairs(calls) do
				calls[k] = nil
			end

			local now = clock()

			t.same(calls, {}, "the field, no method, frame " .. frame)
			t.eq(now, time_manager:time("gameplay"), "TimeManager.time's number, frame " .. frame)
		end

		t.ok(time_manager._timers.gameplay._t > 1000.25 and time_manager._timers.main._t < 1, "the two clocks")

		-- A time manager without those fields (the tests' own stand-in, another implementation): the
		-- methods, with their result.
		env.G.Managers.time = {
			has_timer = function(_, name)
				return name == "gameplay"
			end,
			time = function(_, name)
				return name == "gameplay" and 77.5 or 1
			end,
		}
		t.eq(clock(), 77.5, "the methods without the fields")
		env.G.Managers.time.has_timer = function()
			return false
		end
		t.eq(clock(), nil, "the methods, no gameplay timer")
		env.G.Managers.time = nil
		t.eq(clock(), nil, "no time manager")
	end },

	{ "Time (s) follows the host's or a client's rules: the buff extension's _is_server, Status.set_peer, one load for both",
		function(t)
		local engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", sanctification_display = "time" } })
		local Status = engine.Status
		local chordclaw, holy = engine.index.chordclaw_bleed, engine.index.sanctification
		local host, client = engine:fake({ expire = false }), engine:fake({ expire = false, is_server = false })
		local st, client_st = engine:state(), engine:state()

		for _, fake in ipairs({ host, client }) do
			fake:add("bleed_long", 0, 3)
			fake:set_progress("bleed_long", 0.5, 0)
			fake:add("holy", 0, 4)
		end

		-- The host (Psykhanium, solo play): the drains, 5 + 2 x 0.375 for Chordclaw Bleed (its window ends
		-- at 4.75, the tick after it at 5), 1 + 3 x 1 for Sanctification. A client: their estimates, for
		-- Chordclaw Bleed the window and an interval per stack, 9.5 x 0.5 + 3 x 0.375, for Sanctification by
		-- its copy's own ticks the host's.
		local HOST, CLIENT = { 5.75, 4 }, { -5.875, -4 }

		local function check(state, fake, expected, label)
			engine:poll(state, fake)
			t.eq(state.time[chordclaw], expected[1], label .. ": Chordclaw Bleed")
			t.eq(state.time[holy], expected[2], label .. ": Sanctification")
		end

		check(st, host, HOST, "_is_server true")
		-- One load, a host's fight and a client's in turn: each poll reads its extension's.
		check(client_st, client, CLIENT, "_is_server false")
		check(st, host, HOST, "_is_server true again")

		-- Status.set_peer overrides it, until it is given nil; another name is refused.
		t.eq(Status.set_peer("client"), true)
		check(st, host, CLIENT, "set_peer client on a host")
		t.eq(Status.set_peer("host"), true)
		check(client_st, client, HOST, "set_peer host on a client")
		t.eq(Status.set_peer("server"), false)
		check(client_st, client, HOST, "an unknown name is ignored")
		t.eq(Status.set_peer(nil), true)
		check(st, host, HOST, "set_peer nil: the host's own")
		check(client_st, client, CLIENT, "set_peer nil: the client's own")
		t.same(engine.logs, {})

		-- One load as one game session: the Psykhanium as host, a fight of its own, then an official
		-- mission as a client with new enemies, which takes the client's rules from its first poll.
		local psykhanium, mission = engine:fake({ timing = "game" }), engine:fake({ expire = false, is_server = false })
		local psykhanium_st, mission_st = engine:state(), engine:state()

		engine:at(0, psykhanium)
		psykhanium:add("bleed_long", 0, 3)

		for k = 1, 30 do
			engine:at(k / 10, psykhanium)
			engine:poll(psykhanium_st, psykhanium)
			t.ok(psykhanium_st.time[chordclaw] > 0, "the Psykhanium: exact at " .. k / 10)
		end

		engine.env.t = 0
		mission:add("bleed_long", 0, 3)
		mission:set_progress("bleed_long", 0.5, 0)
		mission:add("holy", 0, 4)

		for _ = 1, 3 do
			check(mission_st, mission, CLIENT, "the mission after the Psykhanium")
		end

		-- Without _is_server: a client's rules, with one log line.
		host._is_server = nil
		check(st, host, CLIENT, "no _is_server")
		check(st, host, CLIENT, "no _is_server, again")
		t.same(engine.logs, { "Healthbars: the buff extension has no _is_server; Time (s) of the DoT and debuff " ..
			"indicators follows a client's rules" })
		t.eq(Status.field_check().peer_unknown, true)
		t.eq(Status.counters.resolves, 1, "nothing resolved again")
	end },

	{ "Time (s) is unknown while the game's pause holds Sanctification, a number again after (D6)", function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { settings = { sanctification_display = "time" } })
		local fake = engine:fake({ timing = "game" })
		local st = engine:state()
		local i = engine.index.sanctification
		local facts = Ref.facts(engine.fixture.templates.holy)
		local paused, counted = 0, 0

		engine:at(0, fake)
		fake:add("holy", 0, 6)

		for frame = 1, 360 do
			local now = frame / 60

			-- holy's conditional_infinite_duration_func holds while the extension has the keyword
			-- infinite_holy_debuff (the fixture's stand-in, as weapon_buff_templates.lua:3138); no game file
			-- grants it at 1.14.3.
			if frame == 30 then
				fake:set_keyword("infinite_holy_debuff", true)
			elseif frame == 150 then
				fake:set_keyword("infinite_holy_debuff", false)
			end

			engine:at(now, fake)

			if frame % 6 == 0 then
				engine:poll(st, fake)

				local buff = fake:instance("holy")
				local expected = buff and Ref.encode(Ref.source(facts, Ref.read(buff, now), "host"))

				if buff then
					t.eq(st.time[i], expected, "at " .. now)
				end

				if buff and buff._infinite_duration_enabled then
					t.eq(engine:present(st, "sanctification").text, "?", "paused at " .. now)
					paused = paused + 1
				elseif buff then
					t.ok(engine:present(st, "sanctification").text:match("^[1-9]%d*$"), "a number at " .. now)
					counted = counted + 1
				end
			end
		end

		t.ok(paused >= 18 and counted >= 20, "polls paused " .. paused .. ", counting " .. counted)
	end },

	{ "the timer's field check: without duration() and its fields, _next_interval_t or _is_server, a fallback and one log line each (UT-16)",
		function(t)
		local settings = { chordclaw_bleed_display = "time", brittleness_indicator_display = "time", stagger = true }

		-- Buffs without methods (bleed_long an interval buff, rending_debuff a buff), polled beside the
		-- reference engine's with methods; `strip` takes fields off the first. Returns the engine.
		local function without_methods(strip)
			local engine, reference = new_engine(t, { settings = settings }), new_engine(t, { settings = settings })
			local raw, fake = engine:fake({ variant = "raw_only", expire = false }), reference:fake({ expire = false })
			local st, reference_st = engine:state(), reference:state()

			for _, f in ipairs({ raw, fake }) do
				f:add("bleed_long", 0, 3)
				f:add("rending_debuff", 0, 2)
			end

			if strip then
				strip(raw)
			end

			for k = 1, 20 do
				engine:at(k / 10, raw)
				reference:at(k / 10, fake)
				engine:poll(st, raw)
				reference:poll(reference_st, fake)
				reference_st.version = st.version
				t.eq(states_differ(st, reference_st), nil, "poll " .. k)
			end

			t.ok(st.time[engine.index.chordclaw_bleed] > 0 and st.time[engine.index.brittleness] > 0)
			t.eq(engine.Status.counters.resolves, reference.Status.counters.resolves, "nothing resolved again")

			return engine
		end

		-- No duration(), but the fields it is computed from: Time (s) reads those (read_time), as for a
		-- buff with the method, so no fallback and no line for it.
		local engine = without_methods()

		t.same(engine.logs, {
			"Healthbars: the buff has no duration_progress(); the status indicators read _duration_progress instead",
		})
		t.eq(engine.Status.field_check().duration_fallback, false)

		-- No duration() and an interval buff's _duration_bonus_multiplier missing as well: bleed_long's
		-- duration is its template's, one line; still the reference engine's values, as the fixture's
		-- buffs have no extra_duration or multiplier.
		engine = without_methods(function(raw)
			raw:instance("bleed_long")._duration_bonus_multiplier = nil
		end)
		t.same(engine.logs, {
			"Healthbars: the buff has no duration_progress(); the status indicators read _duration_progress instead",
			"Healthbars: the buff has no duration(); Time (s) of the DoT and debuff indicators counts the templates' " ..
				"durations",
		})
		t.eq(engine.Status.field_check().duration_fallback, true)

		-- No _next_interval_t: a host's drains are their estimates, one line; the windows and everything
		-- else as before.
		engine = new_engine(t, { settings = settings })

		local fake = engine:fake({ expire = false })
		local st = engine:state()

		fake:add("bleed_long", 0, 3)
		fake:add("rending_debuff", 0, 2)
		fake:update(0.5)
		fake:instance("bleed_long")._next_interval_t = nil
		engine.env.t = 0.5
		engine.stagger_active, engine.stagger_left = true, 1.5
		engine:poll(st, fake)

		local long = fake:instance("bleed_long")

		t.eq(st.time[engine.index.chordclaw_bleed], -(long._duration_progress * 9.5 + 3 * 0.375), "the estimate")
		t.eq(engine:present(st, "chordclaw_bleed").text, "~" .. math.ceil(long._duration_progress * 9.5 + 3 * 0.375))
		t.eq(st.time[engine.index.brittleness], fake:instance("rending_debuff")._duration_progress * 5, "a window")
		t.eq(engine:present(st, "stagger").text, "2")
		t.same(engine:active(st), { "chordclaw_bleed", "stagger", "brittleness" })
		t.same(engine.logs, { "Healthbars: the buff has no _start_time or _next_interval_t; Time (s) of the DoT " ..
			"indicators shows an estimate" })
		t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = false,
			keywords_off = false, switch_off = false, duration_fallback = false, ticks_off = true, peer_unknown = false })
		t.eq(engine.Status.counters.resolves, 1, "nothing resolved again")
		engine:poll(st, fake)
		t.eq(#engine.logs, 1, "one line")

		-- No _is_server: a client's rules (Chordclaw Bleed's estimate, 9.5 x the progress + 3 x 0.375), one
		-- line.
		engine = new_engine(t, { settings = settings })
		fake = engine:fake({ expire = false })
		st = engine:state()
		fake:add("bleed_long", 0, 3)
		fake:set_progress("bleed_long", 0.5, 0)
		fake._is_server = nil
		engine:poll(st, fake)
		engine:poll(st, fake)
		t.eq(st.time[engine.index.chordclaw_bleed], -(9.5 * 0.5 + 3 * 0.375))
		t.same(engine.logs, { "Healthbars: the buff extension has no _is_server; Time (s) of the DoT and debuff " ..
			"indicators follows a client's rules" })
		t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = false,
			keywords_off = false, switch_off = false, duration_fallback = false, ticks_off = false, peer_unknown = true })
		t.eq(engine.Status.counters.resolves, 1, "nothing resolved again")
	end },

	-- Increment 14: the timer model on a client (#157) ---------------------------------------------

	{ "the registry times Bleed, Burn, Warpfire and Toxin as the client tests' timed registry did: drains, the silent points, Warpfire's display (#159)",
		function(t)
		local default = new_engine(t).Status.DEFAULT_REGISTRY

		-- support/timed_registry.lua applied increment 14's design (section 4.1) to the registry before
		-- the registry had it: on today's it changes nothing.
		t.same(timed_registry(t), default, "the registry is the timed registry")

		for _, id in ipairs({ "bleed", "burn", "warpfire", "toxin" }) do
			for _, entry in ipairs(default) do
				if entry.id == id then
					t.eq(entry.time, "drain", id)
					t.eq(entry.text.time, "time", id .. "'s Time (s) text")
					t.eq(entry.mode[2], "stacks", id .. "'s default display")
				end
			end
		end
	end },

	{ "Time (s) of Bleed, Burn, Warpfire and Toxin on a host: drains with the game's ticks, Burn's multiplier and pause, Toxin's last template, never 0 (UT-12, #159)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { settings = { bleed_display = "time", burn_display = "time", warpfire_display = "time",
			toxin_display = "time" } })
		local model = timer_model(t, engine)
		local fake = engine:fake({ timing = "game" })
		local st = engine:state(engine.BREEDS.executor)
		local now, next_poll, checks, paused = 0, 0, 0, 0
		local texts = {}

		-- Polls at gameplay time `now`: every timed entry against the reference model, its text.
		local function poll()
			engine:poll(st, fake)

			for id, time in pairs(model.poll(st, fake, "host", now)) do
				local text = engine:present(st, id).text

				t.eq(st.time[engine.index[id]], time, string.format("%s at %.4f", id, now))
				t.ok(text == "" or text == "?" or text:match("^[1-9]%d*$"), id .. ": " .. text)
				texts[id] = text
				checks = checks + 1
			end
		end

		-- Bleed at 4, Burn at 3 from an owner with Mortis' four burning-duration boons (x2.6), Warpfire
		-- at 2, Toxin's 4 s template at 2 and its 0.35 s one at 3, all at 0 s.
		fake:add("bleed", 0, 4)
		fake:add("flamer_assault", 0, 3, 2.6)
		fake:add("warp_fire", 0, 2)
		fake:add("neurotoxin_interval_buff", 0, 2)
		fake:add("neurotoxin_interval_buff2", 0, 3)
		now = 0.1
		engine:at(now, fake)
		poll()
		-- Worked out: the first tick at or after the window's end, then an interval a stack.
		-- Bleed: 1.5 s window, ticks every 0.5 s from 0.5 s: 1.5 - 0.1 + 3 x 0.5 = 2.9.
		-- Burn: 4 x 2.6 = 10.4 s, ticks from 0.5 s, the first after it at 10.5 s: 10.4 + 2 x 0.5 = 11.4.
		-- Warpfire: 8 s, ticks every 0.75 s from 0.75 s, the first after it at 8.25 s: 8.15 + 0.75 = 8.9.
		-- Toxin: its 4 s template's 3.9 + 0.5 = 4.4 against the 0.35 s one's 0.25 + 2 x 0.35 = 0.95.
		t.same(texts, { bleed = "3", burn = "12", warpfire = "9", toxin = "5" })

		-- Frames until every stack is gone; Burn paused by its infinite-duration keyword from 3 s to 4 s
		-- (flamer_assault's conditional_infinite_duration_func; no game file grants it at 1.14.3).
		while fake:instance("flamer_assault") or fake:instance("warp_fire") do
			now = now + 1 / 60
			fake:set_keyword("infinite_flamer_assault_debuff", now >= 3 and now < 4)
			engine:at(now, fake)

			if now >= next_poll then
				next_poll = next_poll + 0.1
				poll()

				if texts.burn == "?" then
					paused = paused + 1
				end
			end
		end

		t.ok(checks > 300, "times checked: " .. checks)
		t.ok(paused >= 9 and paused <= 11, "Burn unknown while paused, polls: " .. paused)

		-- Warpfire's display defaults to its stacks: nothing of its time is read.
		local plain = new_engine(t)
		local other = plain:fake()
		local plain_st = plain:state()

		other:add("warp_fire", 0, 2)
		other:reset_calls()
		plain:poll(plain_st, other)
		t.eq(plain:present(plain_st, "warpfire").text, "2", "Warpfire's stacks")
		t.eq(other.calls["buff:duration"], nil, "no duration() outside Time (s)")
	end },

	{ "Time (s) on a client, case by case: windows below and at their silent points, floors, drains, a copy run out, the pause (UT-12)",
		function(t)
		local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
		local model = timer_model(t, engine)
		local fake = engine:fake({ expire = false, is_server = false })
		local st = engine:state(engine.BREEDS.executor)
		local textures = engine.mod.textures

		-- A client's copy as its update leaves it: n stacks at progress p, the pause flag; at 0 its window
		-- ended a second ago.
		local function set(name, n, p, paused)
			local buff = fake:instance(name)

			if not buff then
				fake:add(name, 0)
				buff = fake:instance(name)
			end

			local d = buff.__d
			local start = -(1 - p) * (d.template.duration or 0) - (p == 0 and 1 or 0)

			d.stacks, buff._template_context.stack_count = n, n
			d.progress, buff._duration_progress = p, p
			d.start, buff._start_time = start, start
			d.infinite, buff._infinite_duration_enabled = paused == true, paused == true
		end

		-- A poll: every timed entry as the reference model gives it, and entry `id`'s `value` (within 1e-9)
		-- and text.
		local function check(id, value, text, label, now)
			engine:poll(st, fake)

			local expected = model.poll(st, fake, "client", now)

			for other, time in pairs(expected) do
				t.eq(st.time[engine.index[other]], time, label .. ": " .. other .. ", the reference model")
			end

			local time = st.time[engine.index[id]]

			if type(value) == "number" then
				t.ok(type(time) == "number" and math.abs(time - value) < 1e-9, label .. ": " .. tostring(time) ..
					", worked out " .. value)
			else
				t.eq(time, value, label)
			end

			t.eq(engine:present(st, id).text, text, label .. ": the text")
		end

		-- Windows: exact below the silent point (the stack cap here: 8 for Skullcrusher, 5 for Empyric
		-- Shock). At it, where the server renews without a message, an estimate, as the renewals are seen as
		-- hits; a copy run out for a second (progress 0) is unknown, as the server renewed it unseen (its
		-- copy stays until the removal arrives); up to 0.6 s after its end, when a removal is still on its
		-- way, it is about to end: a number below the silent point, an estimate at it.
		set("increase_damage_received_while_staggered", 7, 0.5)
		check("skullcrusher", 2.5, "3", "Skullcrusher at 7")
		set("increase_damage_received_while_staggered", 8, 0.5)
		check("skullcrusher", -2.5, "~3", "Skullcrusher at its cap")
		t.eq(engine:present(st, "skullcrusher").icon, textures.skullcrusher, "the icon stays")
		set("increase_damage_received_while_staggered", 3, 0)
		check("skullcrusher", true, "?", "Skullcrusher's copy run out")

		for _, case in ipairs({ { 0, 3, 0.001, "1" }, { 0.59, 3, 0.001, "1" }, { 0.61, 3, true, "?" },
			{ 0.3, 8, -0.001, "~1" }, { 0.61, 8, true, "?" } }) do
			local copy = fake:instance("increase_damage_received_while_staggered")

			set("increase_damage_received_while_staggered", case[2], 0)
			copy.__d.start, copy._start_time = -5 - case[1], -5 - case[1]
			check("skullcrusher", case[3], case[4], string.format("Skullcrusher at %d, over for %.2f s", case[2], case[1]))
		end

		fake:remove("increase_damage_received_while_staggered", 8)
		set("psyker_force_staff_quick_attack_debuff", 4, 0.3)
		check("empyric_shock", 3, "3", "Empyric Shock at 4")
		set("psyker_force_staff_quick_attack_debuff", 5, 0.3)
		check("empyric_shock", -3, "~3", "Empyric Shock at its cap")
		fake:remove("psyker_force_staff_quick_attack_debuff", 5)

		-- Brittleness, the soonest: rending_debuff_medium's applier renews it at 1 stack (silent_at), below
		-- its cap of 2, so its 2.5 s are an estimate, and at least that; rending_debuff's 2 s end before it
		-- (exact), 3 s may not, and at its own cap of 16 they are an estimate too.
		set("rending_debuff_medium", 1, 0.5)
		check("brittleness", -2.5, "~3", "rending_debuff_medium at its silent point 1")
		set("rending_debuff", 4, 0.4)
		check("brittleness", 2, "2", "2 s before an estimate of 2.5 s")
		set("rending_debuff", 4, 0.6)
		check("brittleness", -2.5, "~3", "3 s after an estimate of 2.5 s")
		set("rending_debuff", 16, 0.4)
		check("brittleness", -2, "~2", "an estimate of 2.5 s after one of 2 s")
		set("rending_debuff", 16, 0.6)
		check("brittleness", -2.5, "~3", "an estimate of 2.5 s before one of 3 s")
		set("rending_debuff", 4, 0.6)
		set("rending_debuff_medium", 1, 0.8)
		check("brittleness", 3, "3", "3 s before an estimate of 4 s")
		set("rending_debuff_medium", 1, 0)
		check("brittleness", true, "?", "3 s beside a copy run out for a second")
		fake:clear()

		-- Drains: an estimate, the window and an interval per stack, at the cap too: Bleed's 1.5 s at 16.
		set("bleed", 16, 0.5)
		check("bleed", -(0.75 + 16 * 0.5), "~9", "Bleed at its cap")

		-- Sanctification by the copy's own ticks, each case worked out by hand (support/status_mutants.lua).
		local Mutants = support(t, "status_mutants")

		for k, case in ipairs(Mutants.OWN_TICKS) do
			local now = nil

			if case[6] and case[6].no_clock then
				now = false
			end

			Mutants.set_own_ticks(engine, fake, case)
			check("sanctification", case[4], case[5], "Sanctification's own ticks, case " .. k, now)
			fake:remove("holy", 20)
		end

		Mutants.set_own_ticks(engine, fake, { 1, 0, 1 })
		fake:remove("holy", 20)
		-- Chordclaw Bleed's 9.5 s: the estimate, at its cap too, where its renewals are seen as hits; once the
		-- window is over its stacks still need 6.75 s, which hold however long nothing changes.
		set("bleed_long", 17, 0.5)
		check("chordclaw_bleed", -(4.75 + 17 * 0.375), "~12", "Chordclaw Bleed at 17")
		set("bleed_long", 18, 0.5)
		check("chordclaw_bleed", -(4.75 + 18 * 0.375), "~12", "Chordclaw Bleed at its cap, the window")
		set("bleed_long", 18, 0)

		for k = 1, 30 do
			check("chordclaw_bleed", -(18 * 0.375), "~7", "Chordclaw Bleed's window over, poll " .. k)
		end

		-- Phosphor Burn's cap is 1, but a client sees its renewals as hits (test_renewals.lua): its 20 s
		-- window counts. Once it is over, one stack needs nothing for certain: its last interval for as long
		-- as its removal can take, that interval and 0.4 s, then unknown.
		set("phosphor_burn", 1, 0.5)
		check("phosphor_burn", -10.55, "~11", "Phosphor Burn's window")

		for _, case in ipairs({ { 0, -0.55, "~1" }, { 0.94, -0.55, "~1" }, { 0.96, true, "?" } }) do
			local copy = fake:instance("phosphor_burn")

			set("phosphor_burn", 1, 0)
			copy.__d.start, copy._start_time = -20 - case[1], -20 - case[1]
			check("phosphor_burn", case[2], case[3], string.format("Phosphor Burn, over for %.2f s", case[1]))
		end

		fake:remove("phosphor_burn", 1)
		-- Burn and Warpfire: silent from 1 stack (silent_at), so always counted from the hits.
		set("flamer_assault", 5, 0.5)
		check("burn", -4.5, "~5", "Burn's window")
		set("flamer_assault", 5, 0)
		check("burn", -2.5, "~3", "Burn's window over")
		set("warp_fire", 3, 0.2)
		check("warpfire", -(1.6 + 2.25), "~4", "Warpfire's window")
		set("warp_fire", 3, 0)
		check("warpfire", -2.25, "~3", "Warpfire's window over")
		-- Toxin, the last to end: 3.5 s of neurotoxin_interval_buff over neurotoxin_interval_buff2's 1.925,
		-- then neurotoxin_interval_buff3 at 10 stacks.
		set("neurotoxin_interval_buff", 3, 0.5)
		set("neurotoxin_interval_buff2", 5, 0.5)
		check("toxin", -(2 + 3 * 0.5), "~4", "Toxin, the longest")
		set("neurotoxin_interval_buff3", 2, 0.5)
		check("toxin", -(2 + 3 * 0.5), "~4", "neurotoxin_interval_buff3 at 2")
		set("neurotoxin_interval_buff3", 10, 0.5)
		check("toxin", -(1.3 + 10 * 0.35), "~5", "neurotoxin_interval_buff3 at 10")

		-- Paused (D6): unknown on a client too.
		set("holy", 5, 0.5, true)
		check("sanctification", true, "?", "Sanctification paused")
		-- Half its window over, its next tick at 1 s.
		set("holy", 5, 0.5)
		check("sanctification", -5, "~5", "Sanctification's pause over")
		set("flamer_assault", 5, 0, true)
		check("burn", true, "?", "Burn paused in its tail")
		fake:clear()

		-- Outside Time (s) nothing is read; a time and its class are no part of the visibility signature.
		set("bleed_long", 18, 0.5)
		engine:poll(st, fake)
		engine:set("chordclaw_bleed_display", "stacks")
		fake:reset_calls()
		engine:poll(st, fake)
		t.eq(fake.calls["buff:duration"], nil, "no duration() outside Time (s)")
		t.eq(fake.calls["buff:duration_progress"], nil, "no progress outside Time (s)")
		engine:set("chordclaw_bleed_display", "time")
		engine:poll(st, fake)
		t.eq(engine:present(st, "chordclaw_bleed").text, "~12")
		set("bleed_long", 18, 0)
		t.eq(engine:poll(st, fake), false, "~12 to ~7: no visibility change")
		t.eq(engine:present(st, "chordclaw_bleed").text, "~7")
	end },

	{ "Sanctification on a client counts 2, 1 and goes after one hit of two stacks: every number from the stacks down to 1, never one more and never up again, both sides at their own frame rates (UT-12)",
		function(t)
		local Scenarios = scenarios_of(t)
		local seen, sevens = 0, 0

		for seed = 1, 120 do
			local rnd = Scenarios.lcg(9700 + seed)
			local engine = new_engine(t, { settings = { sanctification_display = "time" } })
			-- One message a stack, each up to 0.02 s later than the one before.
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = 0.03 + rnd(91) / 1000,
				jitter = rnd(21) / 1000, seed = seed })
			local st, i = engine:state(), engine.index.sanctification
			local n = 1 + rnd(6)
			-- Every fourth one the player's own, 1.4 times as long, which the copy knows: its window ends at
			-- 1.4 s and the tick after it comes at 2 s, a second later than the others' first.
			local own = seed % 4 == 0
			local first = own and n + 1 or n
			local server_dt, client_dt = 1 / (30 + rnd(31)), 1 / (60 + rnd(81))
			local server_t, client_t, next_poll = rnd(1000) / 1000 * server_dt, rnd(1000) / 1000 * client_dt, 0.1
			local numbers, last = {}, nil

			pair.now = 0
			pair:add("holy", 0, n, own and 1.4 or nil, own)

			for _ = 1, 5000 do
				if server_t <= client_t then
					pair.now = server_t
					pair.server:update(server_t, server_dt)
					server_t = server_t + server_dt * (0.85 + rnd(301) / 1000)
				else
					pair:_deliver(client_t)
					pair.client:update(client_t, client_dt)
					engine.env.t = client_t

					local copy = pair.client:instance("holy")

					if last and not copy then
						break
					end

					if client_t >= next_poll then
						next_poll = next_poll + 0.1
						engine:poll(st, pair.client)

						-- From the message of its last stack on.
						if copy and (last or copy.__d.stacks == n) then
							local shown = tonumber(engine:present(st, "sanctification").text:match("^~(%d+)$"))

							t.ok(shown and st.time[i] < 0, string.format("seed %d: an estimate at %.3f", seed, client_t))
							t.ok(shown <= (last or first), string.format("seed %d: %d after %s at %.3f, %d stacks", seed, shown,
								tostring(last), client_t, n))
							numbers[shown], last = true, shown
							seen = seen + 1
						end
					end

					client_t = client_t + client_dt * (0.85 + rnd(301) / 1000)
				end
			end

			for k = 1, first do
				t.ok(numbers[k], string.format("seed %d: %d of %d never shown", seed, k, first))
			end

			t.eq(last, 1, "seed " .. seed .. ": the last number")
			sevens = sevens + (numbers[7] and 1 or 0)
		end

		t.ok(seen > 3000, "polls: " .. seen)
		t.ok(sevens > 0, "an own one of 6 stacks")
	end },

	{ "Sanctification on a client after a series of hits: the number is right far more often than the window and an interval per stack, and within the client's bounds (UT-12)",
		function(t)
		local Ref = support(t, "timer_reference")
		local Scenarios = scenarios_of(t)
		-- Of the polls while the last hit's window ran: all, those with the right number, and those whose
		-- number the window and an interval per stack would have made right.
		local polls, right, right_before = 0, 0, 0

		for seed = 1, 150 do
			local rnd = Scenarios.lcg(9900 + seed)
			local engine = new_engine(t, { settings = { sanctification_display = "time" } })
			local latency, jitter = 0.03 + rnd(91) / 1000, rnd(41) / 1000
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = latency, jitter = jitter,
				seed = seed })
			local st, i = engine:state(), engine.index.sanctification
			local server_dt, client_dt = 1 / (30 + rnd(31)), 1 / (60 + rnd(81))
			local server_t, client_t, next_poll = 0.001, 0, 0.1
			local next_hit, last_hit = 0, 2 + rnd(6000) / 1000
			local kept, ended = {}, nil

			for _ = 1, 9000 do
				if server_t <= client_t then
					pair.now = server_t

					-- One or two stacks a hit, 0.2 to 1.5 s apart, as melee hits add them.
					if server_t >= next_hit and next_hit <= last_hit then
						pair:add("holy", server_t, 1 + rnd(2))
						next_hit = server_t + 0.2 + rnd(1301) / 1000

						if next_hit > last_hit then
							last_hit = server_t
						end
					end

					pair.server:update(server_t, server_dt)
					server_t = server_t + server_dt * (0.85 + rnd(301) / 1000)
				else
					pair:_deliver(client_t)
					pair.client:update(client_t, client_dt)
					engine.env.t = client_t

					local copy = pair.client:instance("holy")

					if not copy and next_hit > last_hit and #kept > 0 then
						ended = client_t

						break
					end

					if client_t >= next_poll then
						next_poll = next_poll + 0.1
						engine:poll(st, pair.client)

						-- After the last hit's message, so that the end is this one's.
						if copy and next_hit > last_hit and client_t > last_hit + latency + jitter + 0.04 then
							local r = Ref.read(copy, client_t)

							kept[#kept + 1] = { t = client_t, value = st.time[i], n = r.stacks, window = r.progress > 0,
								before = r.progress * r.duration + r.stacks * 1 }
						end
					end

					client_t = client_t + client_dt * (0.85 + rnd(301) / 1000)
				end
			end

			t.ok(ended, "seed " .. seed .. ": the end")

			for _, p in ipairs(kept) do
				local rest = ended - p.t
				local low, high = Ref.client_bounds("drain", p.n, server_dt * 1.15 + client_dt * 1.15, 1, 0,
					latency + jitter, 0, p.window and 1 or 0)
				local shown = math.ceil(-p.value)

				t.ok(shown - rest > low and shown - rest < high, string.format("seed %d: %d shown, %.3f s left", seed, shown,
					rest))

				if p.window then
					polls = polls + 1
					right = right + (shown == math.ceil(rest) and 1 or 0)
					right_before = right_before + (math.ceil(p.before) == math.ceil(rest) and 1 or 0)
				end
			end
		end

		-- 1,429 polls: 83.8 % right, 56.6 % by the window and an interval per stack.
		t.ok(polls > 1000 and right / polls > 0.8 and right_before / polls < 0.65, string.format(
			"%d polls: %.3f right, %.3f before", polls, right / polls, right_before / polls))
	end },

	{ "the drains counted by a client's own ticks are the reference's, and their window is their interval (UT-12)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t)
		local seen = {}

		for _, entry in ipairs(engine.Status.DEFAULT_REGISTRY) do
			if entry.own_ticks ~= nil then
				t.eq(entry.own_ticks, true, entry.id)
				t.eq(entry.time, "drain", entry.id .. " drains")

				for _, source in ipairs(entry.sources) do
					local template = engine.fixture.templates[source[1]]

					-- Were the window longer, an interval too much would show less, and the ticks drift further.
					t.eq(template.duration, template.interval, source[1])
					seen[source[1]] = true
				end
			end
		end

		t.same(seen, Ref.OWN_TICKS)
	end },

	{ "the silent points: the registry's silent_at is the reference's, at most the cap, of the entry's own sources (UT-12)",
		function(t)
		local Ref = support(t, "timer_reference")
		local templates = new_engine(t).fixture.templates
		local engine = new_engine(t, { registry = timed_registry(t) })
		local owners = { flamer_assault = "burn", warp_fire = "warpfire", rending_debuff_medium = "brittleness" }
		local seen = 0

		-- The appliers' maxima below the caps, but Toxin's, which has no hits to count from (increment 14's
		-- design, section 3.1).
		t.same(Ref.SILENT_AT, { flamer_assault = 1, warp_fire = 1, rending_debuff_medium = 1 })

		for _, registry in ipairs({ engine.Status.DEFAULT_REGISTRY, engine.Status.REGISTRY }) do
			for _, entry in ipairs(registry) do
				for name, k in pairs(entry.silent_at or {}) do
					t.eq(k, Ref.SILENT_AT[name], entry.id .. "'s " .. name)
					t.eq(entry.id, owners[name], name .. "'s entry")
					seen = seen + 1
				end
			end
		end

		t.eq(seen, 3 + 3, "the registry's three (Burn, Warpfire, Brittleness), and timed_registry's")

		for name, k in pairs(Ref.SILENT_AT) do
			local template = templates[name]

			t.ok(k >= 1 and k <= (template.max_stacks_cap or template.max_stacks), name .. " at most its cap")
		end

		-- The engine's silent point of every source: silent_at, else the cap.
		for _, record in ipairs(engine.Status.source_values()) do
			if not record.off then
				local template = templates[record.name]

				t.eq(record.silent, Ref.SILENT_AT[record.name] or template.max_stacks_cap or template.max_stacks, record.name)
			end
		end
	end },

	{ "a client's drain whose window is over: one stack is about to end for its interval and 0.4 s, then unknown until a hit, each enemy's by its own copy; several stacks hold (UT-12)",
		function(t)
		local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
		local model = timer_model(t, engine)
		local fakes, states = {}, {}

		for k = 1, 2 do
			fakes[k] = engine:fake({ expire = false, is_server = false })
			states[k] = engine:state()
		end

		-- Polls enemy k at `now` and returns entry id's text, after checking every time against the model.
		local function poll(now, k, id)
			engine:at(now, fakes[k])
			engine:poll(states[k], fakes[k])

			for other, time in pairs(model.poll(states[k], fakes[k], "client")) do
				t.eq(states[k].time[engine.index[other]], time, string.format("%s on enemy %d at %.1f", other, k, now))
			end

			return engine:present(states[k], id).text
		end

		-- Phosphor Burn's 20 s are over at 30 s on enemy 1 and at 30.3 s on enemy 2, whose polls come between
		-- the first one's.
		fakes[1]:add("phosphor_burn", 10)
		fakes[2]:add("phosphor_burn", 10.3)
		t.eq(poll(26, 1, "phosphor_burn"), "~5", "the window")

		for k = 1, 14 do
			local now = 30 + k / 10

			t.eq(poll(now, 1, "phosphor_burn"), k <= 9 and "~1" or "?", string.format("enemy 1 at %.1f", now))
			t.eq(poll(now, 2, "phosphor_burn"), k <= 12 and "~1" or "?", string.format("enemy 2 at %.1f", now))
		end

		-- Unknown for as long as nothing changes, also when it was out of Time (s) in between.
		engine:set("phosphor_burn_display", "icon_only")
		poll(31.5, 1, "phosphor_burn")
		engine:set("phosphor_burn_display", "time")
		t.eq(poll(31.6, 1, "phosphor_burn"), "?", "back in Time (s)")

		-- A hit ends it, on its own enemy; so does another copy.
		local blast = { profile = "phosphor_pistol_backblast_explosion", damage = 0, result = "damaged", type = "explosion" }

		engine:note(states[1], blast, 31.7)
		model.note(states[1], blast, 31.7)
		t.eq(poll(31.8, 1, "phosphor_burn"), "~21", "hit again")
		t.eq(poll(31.8, 2, "phosphor_burn"), "?", "the other enemy was not hit")
		fakes[2]:clear()
		poll(31.9, 2, "phosphor_burn")
		fakes[2]:add("phosphor_burn", 32)
		t.eq(poll(32.1, 2, "phosphor_burn"), "~21", "another copy")
		fakes[2]:clear()

		-- Toxin's and Chordclaw Bleed's stacks, their windows of 2.6 and 9.5 s over: what they still need,
		-- however long.
		fakes[2]:add("neurotoxin_interval_buff3", 40, 4)
		fakes[2]:add("bleed_long", 40, 5)

		for k = 1, 20 do
			local now = 49.5 + k / 10

			t.eq(poll(now, 2, "toxin"), "~2", string.format("4 stacks of Toxin at %.1f", now))
			t.eq(engine:present(states[2], "chordclaw_bleed").text, "~2", string.format("5 stacks of Chordclaw Bleed at %.1f",
				now))
		end
	end },

	{ "the sources in Time (s) without rules for their hits are the known ones (UT-12)", function(t)
		local engine = new_engine(t, { settings = all_timed(t) })
		local without = {}

		for _, record in ipairs(engine.Status.source_values()) do
			if not record.off and record.kind and not engine.Renewals.SLOT[record.name] then
				without[#without + 1] = record.name
			end
		end

		table.sort(without)
		-- Short windows; the toxins; two talents that no talent tree places. A new one needs its rules
		-- (HealthbarsRenewals.lua), or a reason to count from its stacks alone.
		t.same(without, { "bleed", "broker_passive_melee_apply_brittleness_stack",
			"broker_passive_ranged_apply_brittleness_stack", "exploding_toxin_interval_buff", "holy",
			"neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3" })
	end },

	{ "Phosphor Burn on a client is not unknown before its removal, with up to 0.3 s of jitter (UT-12)",
		function(t)
		local Scenarios = scenarios_of(t)
		local tails, longest = 0, 0

		for seed = 1, 100 do
			local rnd = Scenarios.lcg(9500 + seed)
			local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, jitter = 0.3, seed = seed })
			local st, i = engine:state(), engine.index.phosphor_burn
			local now, next_poll, dt = rnd(1000) / 1000 * 0.5, 0.1, 1 / (30 + rnd(16))
			local tail_start

			-- A burning-duration multiplier from 1 to 2.6, which the client's copy has too: the window is no
			-- multiple of the interval, so the first tick after it comes up to an interval late.
			pair:add("phosphor_burn", now, 1, 1 + rnd(1601) / 1000, true, 0)

			for _ = 1, 60 * 45 do
				now = now + dt
				engine.env.t = now
				pair:update(now, dt)

				local copy = pair.client:instance("phosphor_burn")

				if not copy and pair:pending() == 0 then
					break
				end

				local tail = copy ~= nil and copy._duration_progress == 0

				if tail then
					tail_start = tail_start or now
					longest = math.max(longest, now - tail_start)
				end

				if now >= next_poll then
					next_poll = next_poll + 0.1
					engine:poll(st, pair.client)

					if tail then
						tails = tails + 1
						t.ok(st.time[i] ~= true, string.format("seed %d: unknown at %.4f, %.3f s into its tail", seed, now,
							now - tail_start))
					end
				end
			end
		end

		t.ok(tails > 250, "tail polls: " .. tails)
		t.ok(longest > 0.7, "the longest tail: " .. longest)
	end },

	{ "Time (s) on a client that gets no report, against the server's truth: the pair with latency and jitter, the reference at every poll, numbers within the client's bounds, no ? while a drain goes on, never 0 (S4, S5)",
		function(t)
		local Ref = support(t, "timer_reference")
		local Scenarios = scenarios_of(t)
		local ENTRIES = {
			bleed = { "bleed" },
			chordclaw_bleed = { "bleed_long" },
			burn = { "flamer_assault" },
			phosphor_burn = { "phosphor_burn" },
			sanctification = { "holy" },
			warpfire = { "warp_fire" },
			toxin = { "neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3",
				"exploding_toxin_interval_buff" },
			brittleness = { "rending_debuff", "rending_debuff_medium", "shotgun_special_rending_debuff", "saw_rending_debuff" },
			skullcrusher = { "increase_damage_received_while_staggered" },
			empyric_shock = { "psyker_force_staff_quick_attack_debuff" },
		}
		local DRAIN = { bleed = true, chordclaw_bleed = true, burn = true, phosphor_burn = true, sanctification = true,
			warpfire = true, toxin = true }
		-- The templates that take their owner's burning-duration multiplier, and the pause keywords.
		local BURNING = { flamer_assault = true, warp_fire = true, phosphor_burn = true, holy = true }
		local PAUSES = { { "infinite_holy_debuff", "holy" }, { "infinite_flamer_assault_debuff", "flamer_assault" } }
		-- In a fixed order: pairs() over string keys differs from one process to the next.
		local IDS, NAMES, ENTRY_OF = {}, {}, {}

		for id, names in pairs(ENTRIES) do
			IDS[#IDS + 1] = id

			for _, name in ipairs(names) do
				NAMES[#NAMES + 1] = name
				ENTRY_OF[name] = id
			end
		end

		table.sort(IDS)
		table.sort(NAMES)

		local totals = { polls = 0, exact = 0, estimates = 0, checked = 0, unknown = 0, renewed_unseen = 0,
			unseen_window = 0, ending = 0, at_cap = 0 }

		for seed = 1, 8 do
			local rnd = Scenarios.lcg(9100 + seed)
			-- Latency 0-0.3 s, and each message 0-0.3 s more.
			local latency, jitter = rnd(301) / 1000, rnd(301) / 1000
			local L = latency + jitter
			local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
			local templates = engine.fixture.templates
			local model = timer_model(t, engine)
			local facts = model.facts
			local pair = engine.Fake.pair({ templates = templates, latency = latency, jitter = jitter, seed = seed })
			local host_st, client_st = engine:state(engine.BREEDS.executor), engine:state(engine.BREEDS.executor)
			-- Per template on the server: renewed without a message since the copy's last stack add (or
			-- held by a pause), whether its instance took a multiplier the client's copy has not, and
			-- whether its pause keyword is held.
			local stale, multiplied, held = {}, {}, {}
			-- Polls kept for the truth, per drain entry and per window template, and until when a message
			-- that changes them is in flight.
			local kept, hold = {}, {}
			local times, dts, poll_frames, poll_index = {}, {}, {}, {}
			local here_name, here_entry = {}, {}
			local now, next_poll, frame = 0, 0.1, 0

			local function key_of(name)
				local id = ENTRY_OF[name]

				return DRAIN[id] and id or name
			end

			-- A server event on `name`: the polls kept for it no longer see their end, and the messages it
			-- sends are due by `hold`.
			local function event(name, fn)
				local sent = #pair.sent
				local due = now

				fn()

				for k = sent + 1, #pair.sent do
					due = math.max(due, pair.sent[k].due)
				end

				local key = key_of(name)

				kept[key] = nil
				hold[key] = math.max(hold[key] or 0, due)
			end

			-- The polls kept for `key` against its end on the client at frame e.
			local function judge(key, e)
				local list = kept[key]

				kept[key] = nil

				for k = 1, list and #list or 0 do
					local p = list[k]
					local next_frame = poll_frames[poll_index[p.frame] + 1] or e
					local f = 0

					for x = p.frame + 1, e do
						f = math.max(f, dts[x])
					end

					local low, high = Ref.client_bounds(p.kind, p.n, f, p.I, p.o, L, p.unseen, p.slip)
					local shown = math.ceil(math.abs(p.v))

					for x = p.frame, math.min(next_frame, e) - 1 do
						local diff = shown - (times[e] - times[x])

						totals.checked = totals.checked + 1
						t.ok(diff > low - 1e-9 and diff < high + 1e-9, string.format("seed %d: %s shown %s%d at %.4f, " ..
							"gone at %.4f: %.4f outside (%.4f, %.4f), n %d, L %.3f", seed, key, p.v < 0 and "~" or "", shown,
							times[x], times[e], diff, low, high, p.n, L))
					end
				end
			end

			for _ = 1, 3000 do
				local dt = 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
				local roll = rnd(100)
				local name = NAMES[1 + rnd(#NAMES)]
				local template = templates[name]
				local f = facts[name]
				local buff = pair.server:instance(name)

				now = now + dt
				frame = frame + 1
				times[frame], dts[frame] = now, dt

				if roll < 5 then
					-- Applications as the appliers make them: a burn or a shotgun shell's start ahead, a
					-- multiplier from its owner (another player's only on Sanctification, whose bound counts
					-- its window: another player's longer burn reads short on a client, then "?").
					local count, own = 1 + rnd(3), rnd(2) == 0
					local stat = BURNING[name] and rnd(4) == 0 and (rnd(2) == 0 and 1.4 or 2.6) or nil
					local offset = f.offset > 0 and rnd(1001) / 1000 * f.offset or 0
					local before = buff and buff.__d.stacks or 0
					local cap = template.max_stacks_cap or template.max_stacks

					if stat and name ~= "holy" then
						own = true
					end

					event(name, function()
						pair:add(name, now, count, stat, own, offset)
					end)

					if before == 0 then
						multiplied[name] = stat ~= nil and not own
					end

					-- A stack added re-anchors the copy; an application at the cap renews the server's alone; a
					-- held pause moves each side's start in its own frames.
					stale[name] = before + count > cap or multiplied[name] or held[name] == true
				elseif roll < 7 and buff and buff.__d.stacks >= f.silent then
					-- An applier at its own maximum: no message (only from the silent point, as the game's).
					event(name, function()
						pair:refresh(name, now)
					end)
					stale[name] = true
				elseif roll < 8 and buff and f.drain and rnd(3) == 0 then
					-- A drain's stack taken (a window loses its stacks only all at once, so below its silent
					-- point it was never renewed unseen).
					event(name, function()
						pair:remove(name, 1, now)
					end)
				elseif roll < 9 and rnd(4) == 0 then
					local pause = PAUSES[1 + rnd(2)]
					local on = rnd(2) == 0

					event(pause[2], function()
						pair:set_keyword(pause[1], on, now)
					end)
					held[pause[2]] = on

					if pair.server:instance(pause[2]) then
						stale[pause[2]] = true
					end
				end

				engine.env.t = now
				pair:update(now, dt)

				-- The server's instances gone, and the client's copies.
				for _, n in ipairs(NAMES) do
					if not pair.server:instance(n) then
						stale[n], multiplied[n] = nil, nil
					end
				end

				for _, id in ipairs(IDS) do
					local any = false

					for _, n in ipairs(ENTRIES[id]) do
						local copy = pair.client:instance(n)
						local present = copy ~= nil

						any = any or present

						if not DRAIN[id] and here_name[n] and not present then
							judge(n, frame)
						end

						here_name[n] = present
					end

					if DRAIN[id] and here_entry[id] and not any then
						judge(id, frame)
					end

					here_entry[id] = any
				end

				if now >= next_poll then
					next_poll = next_poll + 0.1
					totals.polls = totals.polls + 1
					poll_frames[#poll_frames + 1] = frame
					poll_index[frame] = #poll_frames

					for _, side in ipairs({ { host_st, pair.server, "host" }, { client_st, pair.client, "client" } }) do
						local st, fake, peer = side[1], side[2], side[3]

						engine:poll(st, fake)

						local expected = model.poll(st, fake, peer, now)

						for _, id in ipairs(IDS) do
							local i = engine.index[id]

							if expected[id] ~= nil then
								t.eq(st.time[i], expected[id], string.format("seed %d, %s's %s at %.4f: the reference model",
									seed, peer, id, now))

								-- Never 0: a number, an estimate, "?" or nothing (where the model has none).
								local text = engine:present(st, id).text

								t.ok(text == "" or text == "?" or text:match("^~?[1-9]%d*$"), peer .. "'s " .. id .. ": " .. text)
								t.eq(text == "", st.time[i] == false, peer .. "'s " .. id .. ": nothing only without a time")
							end
						end
					end

					-- The client's numbers kept for the truth, while the copy is in step with the server's buff.
					for _, id in ipairs(IDS) do
						local i = engine.index[id]
						local value = client_st.time[i]
						local active = false

						for k = 1, client_st.n do
							active = active or client_st.list[k] == i
						end

						if active and value == true then
							totals.unknown = totals.unknown + 1

							-- A drain whose copies are in step (once the messages of its last change arrived) and not
							-- paused: its removals keep coming, so it must not be called unknown.
							if DRAIN[id] then
								local legit, in_step = false, true

								for _, n in ipairs(ENTRIES[id]) do
									local copy = pair.client:instance(n)

									if copy and copy.__d.stacks > 0 then
										legit = legit or facts[n].pause and Ref.read(copy).paused
										in_step = in_step and not stale[n]
									end
								end

								t.ok(legit or not in_step or now <= (hold[id] or 0), string.format("seed %d: %s unknown at " ..
									"%.4f while its removals keep coming", seed, id, now))
							end
						elseif active and type(value) == "number" and DRAIN[id] then
							t.ok(value < 0, "a client's drain is an estimate")

							local skip, n, I, o, unseen, slip = false, 0, 0, 0, 0, 0

							for _, name_ in ipairs(ENTRIES[id]) do
								local copy = pair.client:instance(name_)

								if copy and copy.__d.stacks > 0 then
									local fn = facts[name_]

									n, I, o = n + copy.__d.stacks, math.max(I, fn.interval), math.max(o, fn.offset)
									slip = math.max(slip, Ref.slip(fn, Ref.read(copy)))

									-- A window of 2 s or less renewed unseen hides at most itself.
									if stale[name_] and templates[name_].duration <= 2 then
										local server = pair.server:instance(name_)

										unseen = math.max(unseen, server and Ref.read(server).duration or 0)
									elseif stale[name_] then
										skip = true
									end
								end
							end

							if skip then
								totals.renewed_unseen = totals.renewed_unseen + 1
							elseif now > (hold[id] or 0) then
								local list = kept[id] or {}

								kept[id] = list
								list[#list + 1] = { frame = frame, v = value, kind = "drain", n = n, I = I, o = o,
									unseen = unseen, slip = slip }
								totals.estimates = totals.estimates + 1
								totals.unseen_window = totals.unseen_window + (unseen > 0 and 1 or 0)
							end
						elseif active and type(value) == "number" then
							-- The source whose time it is: a copy in step, exact below the silent point, an estimate
							-- from there on (as its last renewal is the copy's own) and once it has just run out.
							for _, name_ in ipairs(ENTRIES[id]) do
								local copy = pair.client:instance(name_)

								if copy and copy.__d.stacks > 0 then
									local class, seconds = Ref.source(facts[name_], Ref.read(copy, now), "client")

									if (class == Ref.EXACT or class == Ref.ESTIMATE) and seconds == math.abs(value) then
										if stale[name_] then
											t.ok(value < 0 or now <= (hold[name_] or 0), string.format("seed %d: a number for %s, renewed " ..
												"unseen", seed, name_))
											totals.renewed_unseen = totals.renewed_unseen + 1
										elseif now > (hold[name_] or 0) then
											-- Once the messages of its last change arrived.
											local list = kept[name_] or {}

											kept[name_] = list
											list[#list + 1] = { frame = frame, v = value, kind = "window", n = copy.__d.stacks, I = 0,
												o = facts[name_].offset, unseen = 0 }

											if math.abs(value) == Ref.MIN_LEFT then
												totals.ending = totals.ending + 1
											elseif value > 0 then
												totals.exact = totals.exact + 1
											else
												totals.at_cap = totals.at_cap + 1
											end
										end

										break
									end
								end
							end
						end
					end
				end
			end
		end

		-- 4,725 polls of each peer, 27,713 frames checked against the client's ends; 4,083 exact windows, 314
		-- at their silent points, 27 about to end and 13,392 estimated drains kept (686 with a short window
		-- renewed unseen), 8,864 unknown times, 7,599 polls of long windows renewed unseen.
		t.ok(totals.polls > 4000 and totals.checked > 15000, string.format("polls %d, frames checked %d",
			totals.polls, totals.checked))
		t.ok(totals.ending > 5, "windows about to end: " .. totals.ending)
		t.ok(totals.at_cap > 100, "windows at their silent points: " .. totals.at_cap)
		t.ok(totals.exact > 2000 and totals.estimates > 4000 and totals.unknown > 5000 and totals.renewed_unseen > 300 and
			totals.unseen_window > 300, string.format("exact %d, estimates %d, unknown %d, renewed unseen %d, " ..
			"with a short window renewed unseen %d", totals.exact, totals.estimates, totals.unknown, totals.renewed_unseen,
			totals.unseen_window))
	end },

	{ "Time (s) never shows 0 on either peer: the pair with every event, add_duration and hot joins included, the reference at every poll (S5)",
		function(t)
		local Scenarios = scenarios_of(t)
		local NAMES = { "bleed", "bleed_long", "exploding_toxin_interval_buff", "flamer_assault", "holy",
			"hordes_buff_grenade_explosion_applies_rending_debuff_effect", "increase_damage_received_while_staggered",
			"increase_impact_received_while_staggered", "neurotoxin_interval_buff", "neurotoxin_interval_buff2",
			"neurotoxin_interval_buff3", "phosphor_burn", "psyker_force_staff_quick_attack_debuff", "rending_debuff",
			"rending_debuff_medium", "saw_rending_debuff", "shotgun_special_rending_debuff", "warp_fire" }
		local KEYWORDS = { "infinite_holy_debuff", "infinite_flamer_assault_debuff" }
		local texts, joins = {}, 0

		for seed = 1, 6 do
			local rnd = Scenarios.lcg(9300 + seed)
			local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
			local model = timer_model(t, engine)
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = rnd(301) / 1000,
				jitter = rnd(301) / 1000, seed = seed })
			local states = { host = engine:state(engine.BREEDS.executor), client = engine:state(engine.BREEDS.executor) }
			local now, next_poll = 0, 0.1

			for _ = 1, 3000 do
				local dt = rnd(40) == 0 and 0.2 or 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
				local roll = rnd(100)
				local name = NAMES[1 + rnd(#NAMES)]
				local buff = pair.server:instance(name)

				now = now + dt

				if roll < 5 then
					pair:add(name, now, 1 + rnd(3), rnd(4) == 0 and 2.6 or nil, rnd(2) == 0,
						model.facts[name].offset * rnd(2))
				elseif roll < 7 and buff then
					pair:refresh(name, now)
				elseif roll < 8 and buff then
					pair:add_duration(name, rnd(2) == 0 and 1.5 or -0.5, now)
				elseif roll < 9 and buff then
					pair:remove(name, 1 + rnd(2), now)
				elseif roll < 10 then
					pair:set_keyword(KEYWORDS[1 + rnd(2)], rnd(2) == 0, now)
				elseif roll < 11 and rnd(10) == 0 then
					pair:hot_join(now)
					joins = joins + 1
				end

				engine.env.t = now
				pair:update(now, dt)

				if now >= next_poll then
					next_poll = next_poll + 0.1

					for peer, st in pairs(states) do
						local fake = peer == "host" and pair.server or pair.client

						engine:poll(st, fake)

						for id, time in pairs(model.poll(st, fake, peer, now)) do
							local text = engine:present(st, id).text

							t.eq(st.time[engine.index[id]], time, string.format("seed %d, %s's %s at %.4f", seed, peer, id, now))
							t.ok(text == "" or text == "?" or text:match("^~?[1-9]%d*$"), peer .. "'s " .. id .. ": " .. text)
							t.eq(text == "", time == false, peer .. "'s " .. id .. ": nothing only without a time")

							local kind = text == "" and "none" or text == "?" and "unknown" or text:sub(1, 1) == "~" and "estimate"
								or "exact"

							texts[peer .. " " .. kind] = (texts[peer .. " " .. kind] or 0) + 1
						end
					end
				end
			end
		end

		t.ok(joins >= 3, "hot joins: " .. joins)

		for _, key in ipairs({ "host exact", "host unknown", "host none", "client exact", "client estimate",
			"client unknown" }) do
			t.ok((texts[key] or 0) > 200, key .. ": " .. tostring(texts[key]))
		end
	end },

	{ "Time (s) on a client that sees the hits: the pair with a report stream of its own latency, jitter and losses, the reference at every poll, numbers within the server's truth",
		function(t)
		local Scenarios = scenarios_of(t)
		local BURN, SHRED = "phosphor_burn", "phosphor_rending_debuff"
		local SHOT, BLAST, TICK = "phosphor_pistol_m1_m1_dmg", "phosphor_pistol_backblast_explosion", "phosphor_burning"
		local totals = { polls = 0, checked = 0, at_cap = 0, lost = 0, joins = 0 }

		for seed = 1, 6 do
			local rnd = Scenarios.lcg(9700 + seed)
			local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
			local model = timer_model(t, engine)
			local L, J = rnd(151) / 1000, rnd(101) / 1000
			local RJ = rnd(301) / 1000
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = L, jitter = J,
				report_jitter = RJ, report_loss = seed % 2 == 0 and 0.1 or 0, seed = seed })
			local st = engine:state()
			local now, next_poll, join_until = 0, 0.1, false
			-- Per source: whether the client knows the server's last renewal (its report arrived), and the
			-- polls whose numbers wait for the end on the client.
			local heard, kept = {}, { [BURN] = {}, [SHRED] = {} }
			local renewed_at, last_hit = {}, 0

			pair.on_report = function(report, t_)
				engine:note(st, report, t_)
				model.note(st, report, t_)

				local damaging = report.damage > 0 and report.result == "damaged"

				for _, name in ipairs({ BURN, SHRED }) do
					local renews = report.profile == SHOT and damaging or report.profile == BLAST and name == BURN

					if renews and report.sent == renewed_at[name] then
						heard[name] = true
					end
				end
			end

			-- The server renews `name` with a hit: the numbers kept for its end no longer hold.
			local function renew(name)
				renewed_at[name], heard[name], kept[name] = now, false, {}
				pair:add(name, now)
			end

			for _ = 1, 9000 do
				local dt = 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
				local roll = rnd(1000)

				now = now + dt

				-- Shots in fights with pauses long enough for the burn to end; ticks and another source's
				-- Brittleness between them.
				if roll < 12 and now % 75 < 42 and now - last_hit > 0.5 then
					local shielded = rnd(4) == 0

					last_hit = now
					renew(BURN)

					if not shielded then
						renew(SHRED)
						pair:report(SHOT, now, 80, "damaged")
					else
						pair:report(SHOT, now, 0, "shield_blocked")
					end

					pair:report(BLAST, now, 0, "damaged")
				elseif roll < 30 then
					pair:report(TICK, now, 40, "damaged")
				elseif roll < 32 then
					pair:add("rending_debuff", now, 1)
				elseif roll < 33 and rnd(6) == 0 then
					pair:hot_join(now)
					st = engine:state()
					join_until = now + 0.3 + model.Ref.JOIN_GRACE
					engine.Status.set_join_anchor(now + 0.3)
					heard, kept = {}, { [BURN] = {}, [SHRED] = {} }
					totals.joins = totals.joins + 1
				end

				engine.env.t = now
				pair:update(now, dt)

				for name, list in pairs(kept) do
					if #list > 0 and not pair.client:instance(name) then
						local interval = name == BURN and model.facts[name].interval or 0

						-- Dated at its arrival, a hit is up to RJ later than its buff message would be, and the
						-- removal up to J later than that; the burn ends at a tick within its interval.
						for k = 1, #list do
							local diff = list[k][2] - (now - list[k][1])

							t.ok(diff > -J - 0.07 and diff < interval + RJ + 0.07, string.format("seed %d: %s %.3f at %.3f, " ..
								"gone at %.3f", seed, name, list[k][2], list[k][1], now))
							totals.checked = totals.checked + 1
						end

						kept[name] = {}
					end
				end

				if now >= next_poll then
					next_poll = next_poll + 0.1
					totals.polls = totals.polls + 1
					engine:poll(st, pair.client)

					for id, time in pairs(model.poll(st, pair.client, "client", now, join_until)) do
						t.eq(st.time[engine.index[id]], time, string.format("seed %d, %s at %.4f: the reference model", seed,
							id, now))
					end

					for _, case in ipairs({ { BURN, "phosphor_burn" }, { SHRED, "brittleness" } }) do
						local name, value = case[1], st.time[engine.index[case[2]]]
						local copy = pair.client:instance(name)
						local other = name == SHRED and pair.client:instance("rending_debuff")

						if copy and not other and heard[name] then
							t.ok(value ~= false, name .. " has a time")

							if type(value) == "number" and -value > 0.6 then
								t.ok(value < 0, name .. "'s time is an estimate")
								kept[name][#kept[name] + 1] = { now, -value }
								totals.at_cap = totals.at_cap + 1
							end
						elseif copy and renewed_at[name] and now - renewed_at[name] > L + J + RJ then
							totals.lost = totals.lost + 1
						end
					end
				end
			end
		end

		t.ok(totals.polls > 9000 and totals.at_cap > 5000 and totals.checked > 1500 and totals.lost > 100 and
			totals.joins > 5, string.format("polls %d, numbers %d, checked %d, polls without the last hit's report %d, joins %d",
			totals.polls, totals.at_cap, totals.checked, totals.lost, totals.joins))
	end },

	{ "Time (s) on a client, every source that has hits: random fights beside the server, the reference at every poll, the error inside the normal range with every report and inside the worst with losses, never 0, no plain number from the silent point on",
		function(t)
		local Scenarios = scenarios_of(t)
		local ZEALOT = { talents = { dauntless_passive_burn_on_melee_hit = 1 } }
		local OGRYN = { talents = { ogryn_explosions_burn = 1 } }
		local PSYKER = { talents = { psyker_force_staff_quick_attack_bonus = 1 } }
		local OTHER = { talents = {}, components = { slot_primary = { num_special_charges = 0 },
			weapon_action = { special_active_at_start = false } } }
		local ENEMY = { enemy = true }
		local MAUL = { talents = {}, components = { slot_primary = { num_special_charges = 80 } } }
		local SHELL = { talents = {}, components = { weapon_action = { special_active_at_start = true } } }
		local ORDER = { talents = {}, companions = { { buffs = { cryptic_servo_skull_temporary_buff = 1 } } } }
		local NO_ORDER = { talents = {}, companions = { { buffs = {} } } }
		local E = support(t, "status_engine")

		-- A player with a weapon of these blessings in hand (support/status_engine.lua's names).
		local function with(...)
			return E.wielding(E.item(...))
		end

		local AXE, HAMMER, BOLTER, BARE = with("skull"), with("thunder"), with("rend_ranged"), with("other")
		local LASGUN, SWORD, STAFF = with("burn_crit"), with("warp_sword"), with("warp_staff")
		-- Every blessing on the weapon that is not in hand.
		local HOLSTERED = E.wielding(E.item("other"), nil, E.item("skull", "rend"))
		-- A weakspot hit on an enemy with Sanctification, or on one without; and an enemy without a healthbar.
		local CRIT, WEAKSPOT = { crit = true }, { weakspot = true, enemy = { enemy = true, buffs = { holy = 2 } } }
		local UNHOLY, ELSEWHERE = { weakspot = true, enemy = { enemy = true, buffs = {} } }, { enemy = { enemy = true } }
		local DRONE = { talents = {}, rules = { dauntless_buff_drone_brittleness = true } }
		local VETERAN = { talents = { veteran_consecutive_hits_apply_rending = 1 } }
		local PUSHER = { talents = { ogryn_pushing_applies_brittleness = 1 } }
		local SKITARIUS = { talents = { cryptic_electrocution_applies_brittleness = 1 } }
		-- A teammate's stance, the own player's while it runs and after it; a sword whose blade is blessed or not.
		local RULE = { ogryn_ranged_stance_fire_shots = true }
		local MATE, AFTER = { talents = {}, rules = RULE }, { talents = {}, rules = RULE, buffs = {} }
		local STANCE = { talents = {}, rules = RULE, buffs = { ogryn_ranged_stance_fire_shots = 1 } }
		local BLESSED, DULL = with("rend_listed"), with("rend_listed")

		BLESSED.buffs, DULL.buffs = { melee_power_bonus_on_bless = 1 }, {}

		-- A blessed weapon that hits every `every` seconds with `profile`, one stack a hit up to `max`.
		local function blessed(player, max, every, profile, attack_type, more, adds)
			return { max = max, every = every, adds = adds, report = { profile, 40, "damaged", attack_type, player, more } }
		end

		local function flamer(max, every)
			return { max = max, every = every or 0.25, late = true, report = { "default_flamer_assault", 0, "damaged", "ranged", OTHER } }
		end

		local function staff(max)
			return { max = max, every = 0.25, late = true, report = { "default_warpfire_assault", 0, "damaged", "ranged", OTHER } }
		end

		-- Hits that renew nothing, beside every fight: a burn's tick, a shield, enemies and players
		-- without the talent, the charges, the shell or the servo skull's order.
		local OTHERS = { { "phosphor_burning", 20, "damaged", "buff", OTHER },
			{ "light_combatsword", 60, "damaged", "melee", OTHER }, { "light_combatsword", 60, "damaged", "melee", ENEMY },
			{ "light_combatsword", 0, "shield_blocked", "melee", ZEALOT }, { "powermaul_explosion", 60, "damaged", "explosion", OGRYN },
			{ "frag_grenade", 60, "damaged", "explosion", OTHER }, { "maul_2h_light_tank", 60, "damaged", "melee", OTHER },
			{ "force_staff_ball", 60, "damaged", "ranged", OTHER }, { "force_staff_ball", 60, "damaged", "buff", PSYKER },
			{ "saw_light_linesman_ap", 0, "shield_blocked", "melee", OTHER }, { "shotgun_p4_m2", 60, "damaged", "ranged", OTHER },
			{ "default_companion_servo_skull_lasgun_killshot", 60, "damaged", "ranged", NO_ORDER },
			{ "chordclaw_stab_bleed", 0, "damaged", "melee", OTHER }, { "phosphor_pistol_m1_m1_dmg", 0, "shield_absorbed", "ranged",
				OTHER }, { "light_combatsword", 60, "damaged", "melee", BARE, CRIT },
			{ "light_combatsword", 60, "damaged", "melee", HOLSTERED, CRIT }, { "zealot_dash_impact", 0, "damaged", "melee", AXE },
			{ "push_test", 0, "damaged", "push", HAMMER }, { "frag_grenade", 60, "damaged", "explosion", AXE },
			{ "light_combatsword", 60, "damaged", "melee", BOLTER }, { "krak_grenade_impact", 60, "damaged", "ranged", BOLTER },
			{ "default_lasgun_killshot", 60, "damaged", "ranged", LASGUN }, { "light_combatsword", 60, "damaged", "melee", SWORD },
			{ "light_combatsword", 60, "damaged", "melee", STAFF, CRIT }, { "dauntless_buff_drone", 0, "damaged", "buff", DRONE,
				{ enemy = { enemy = true } } }, { "ogryn_push", 0, "damaged", "push", VETERAN },
			{ "frag_grenade", 60, "damaged", "explosion", VETERAN }, { "light_combatsword", 60, "damaged", "melee", PUSHER },
			{ "light_combatsword", 60, "damaged", "melee", SKITARIUS }, { "ogryn_push", 0, "damaged", "push", SKITARIUS },
			{ "default_lasgun_killshot", 60, "damaged", "ranged", AFTER }, { "light_combatsword", 60, "damaged", "melee", STANCE },
			{ "light_combatsword", 60, "damaged", "melee", DULL, WEAKSPOT }, { "light_combatsword", 60, "damaged", "melee", BLESSED },
			{ "light_combatsword", 60, "damaged", "melee", with("rend_listed"), UNHOLY },
			{ "default_meltagun_secondary", 60, "damaged", "ranged", { talents = VETERAN.talents } } }

		-- Appliers: { max = the stacks at which a hit renews and up to which it adds, adds = stacks a hit adds
		-- (1), above = whether it renews above max too, every = seconds between its hits, late = its stacks
		-- start later than the hit, name = its own source in a case with `several`, whose time is the soonest's,
		-- idle = the share of its hits that do nothing on the server and which no client can tell, elsewhere = the
		-- share of its hits that reached another enemy first (the Veteran's talent then renews nothing, nor at the next
		-- one, whose first enemy is another than the last), report }.
		-- normal, worst: the lowest and the highest error in seconds (the shown time less the true one); p95:
		-- of its size, every report delivered.
		local CASES = {
			{ "one flamer", "burn", "flamer_assault", { flamer(15) }, normal = { -0.7, 0.9 }, p95 = 0.6, worst = { -5, 4.5 } },
			{ "a flamer at 8", "burn", "flamer_assault", { flamer(8) }, normal = { -0.7, 0.9 }, p95 = 0.6, worst = { -5, 4.5 } },
			{ "two flamers", "burn", "flamer_assault", { flamer(15), flamer(8) }, normal = { -5, 4.5 }, p95 = 2.5,
				worst = { -5, 4.5 } },
			{ "incendiary shells", "burn", "flamer_assault", { { max = 10, adds = 3, every = 0.7, late = true,
				report = { "shotgun_assault_burninating", 40, "damaged", "ranged", OTHER } } }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "a charged maul", "burn", "flamer_assault", { { max = 12, adds = 2, every = 0.6,
				report = { "maul_2h_heavy_tank", 40, "damaged", "melee", MAUL } } }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "a Zealot's melee hits", "burn", "flamer_assault", { { max = 12, adds = 2, every = 0.6,
				report = { "light_combatsword", 40, "damaged", "melee", ZEALOT } } }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "an Ogryn's explosions", "burn", "flamer_assault", { { max = 8, adds = 4, above = true, every = 1.1,
				report = { "frag_grenade", 40, "damaged", "explosion", OGRYN } } }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "the Ogryns' stances", "burn", "flamer_assault", { { max = 16, adds = 4, above = true, every = 0.5,
				report = { "default_lasgun_killshot", 40, "damaged", "ranged", STANCE } }, { max = 16, adds = 4, above = true,
				every = 1.3, report = { "ogryn_thumper_p1_m2_default", 40, "damaged", "explosion", MATE } } },
				normal = { -0.7, 0.9 }, p95 = 0.6, worst = { -5, 4.5 } },
			{ "a servo skull's order", "burn", "flamer_assault", { { max = 8, above = true, every = 0.7,
				report = { "default_companion_servo_skull_lasgun_killshot", 40, "damaged", "ranged", ORDER } } },
				normal = { -0.7, 0.9 }, p95 = 0.6, worst = { -5, 4.5 } },
			{ "a servo skull's flamer", "burn", "flamer_assault", { { max = 12, adds = 2, every = 0.375, late = true,
				report = { "companion_servo_skull_flamer", 40, "damaged", "ranged", OTHER } } }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "one Purgatus", "warpfire", "warp_fire", { staff(12) }, normal = { -0.9, 1.1 }, p95 = 0.8, worst = { -9.3, 8.8 } },
			{ "two Purgatus", "warpfire", "warp_fire", { staff(16), staff(8) }, normal = { -9.3, 8.8 }, p95 = 4.4,
				worst = { -9.3, 8.8 } },
			{ "the Chordclaw", "chordclaw_bleed", "bleed_long", { { max = 18, adds = 6, every = 0.8,
				report = { "chordclaw_stab_bleed", 40, "damaged", "melee", OTHER } } }, silent = 18, normal = { -0.6, 0.7 },
				p95 = 0.5, worst = { -9.5, 0.7 } },
			-- The spread that no hit tells of comes with the losses (`unseen`).
			{ "a toxin", "toxin", "neurotoxin_interval_buff3", { { max = 30, adds = 2, every = 0.6,
				report = { "light_combatsword", 40, "damaged", "melee", OTHER } } }, unseen = 2, silent = 2, normal = { -0.6, 0.7 },
				p95 = 0.5, worst = { -3, 0.7 } },
			{ "a Psyker's staff", "empyric_shock", "psyker_force_staff_quick_attack_debuff", { { max = 5, every = 0.6,
				report = { "force_staff_ball", 40, "damaged", "ranged", PSYKER } } }, silent = 5, normal = { -0.3, 0.3 }, p95 = 0.2,
				worst = { -10, 0.3 } },
			{ "the saw", "brittleness", "saw_rending_debuff", { { max = 15, adds = 3, every = 0.5,
				report = { "saw_heavy_sticky_ap", 0, "damaged", "melee", OTHER } } }, silent = 15, normal = { -0.3, 0.3 }, p95 = 0.2,
				worst = { -5, 5 } },
			{ "the combat sword's special", "brittleness", "rending_debuff_medium", { { max = 1, every = 0.8,
				report = { "light_combatsword_p2_special", 0, "shield_blocked", "melee", OTHER } } }, silent = 1,
				normal = { -0.3, 0.3 }, p95 = 0.2, worst = { -5, 5 } },
			{ "special shells", "brittleness", "shotgun_special_rending_debuff", { { max = 1, every = 0.9, late = true,
				report = { "shotgun_p4_m2", 0, "shield_blocked", "ranged", SHELL } } }, silent = 1, normal = { -0.4, 0.3 },
				p95 = 0.3, worst = { -8, 0.3 } },
			{ "Skullcrusher", "skullcrusher", "increase_damage_received_while_staggered",
				{ blessed(AXE, 8, 0.6, "light_combatsword", "melee") }, silent = 8, normal = { -0.3, 0.3 }, p95 = 0.2,
				worst = { -5, 0.3 } },
			-- Hits that did not stagger look the same to a client: up to the 5 s too long, never too short.
			{ "Skullcrusher, one hit in three without a stagger", "skullcrusher", "increase_damage_received_while_staggered",
				{ { max = 8, every = 0.9, idle = 1 / 3, report = { "light_combatsword", 40, "damaged", "melee", AXE } } },
				silent = 8, normal = { -0.3, 5 }, p95 = 3, worst = { -5, 5 } },
			{ "two with Thunderstrike", "thunderstrike", "increase_impact_received_while_staggered",
				{ blessed(HAMMER, 8, 0.7, "light_combatsword", "melee"), blessed(HAMMER, 8, 1.3, "powermaul_explosion", "explosion") },
				silent = 8, normal = { -0.3, 0.3 }, p95 = 0.2, worst = { -5, 0.3 } },
			{ "Brittleness by an axe, a bolter and a drone", "brittleness", "rending_debuff",
				{ blessed(with("rend"), 16, 0.6, "light_combatsword", "melee"), blessed(BOLTER, 16, 0.3, "default_lasgun_killshot",
					"ranged"), { max = 16, adds = 4, every = 2, report = { "dauntless_buff_drone", 0, "damaged", "buff", DRONE,
						{ enemy = { enemy = true, elite = true } } } } }, silent = 16, normal = { -0.3, 0.3 }, p95 = 0.2,
				worst = { -5, 0.3 } },
			{ "Brittleness by a Veteran's shots and an Ogryn's pushes", "brittleness", "rending_debuff",
				{ blessed(VETERAN, 16, 0.3, "default_lasgun_killshot", "ranged"), { max = 16, adds = 4, every = 1.7,
					report = { "ogryn_push", 0, "damaged", "push", PUSHER } } }, silent = 16, normal = { -0.3, 0.3 }, p95 = 0.2,
				worst = { -5, 0.3 } },
			{ "a Veteran's swings, one in three at another enemy first", "brittleness", "rending_debuff",
				{ { max = 16, adds = 4, every = 0.7, elsewhere = 1 / 3,
					report = { "light_combatsword", 40, "damaged", "melee", VETERAN } } }, silent = 16, normal = { -0.3, 0.3 },
				p95 = 0.2, worst = { -5, 5 } },
			{ "a Skitarius's arcs and power maul", "brittleness", "rending_debuff",
				{ { max = 16, adds = 3, every = 0.6, report = { "arc_rifle_arc_chain_lightning_link_damage", 40, "damaged", "arc",
					SKITARIUS } }, { max = 16, adds = 3, every = 0.9, report = { "powermaul_p3_heavy_tank", 0, "shield_blocked", "melee",
						SKITARIUS } } }, silent = 16, normal = { -0.3, 0.3 }, p95 = 0.2, worst = { -5, 0.3 } },
			{ "the combat sword p4's blessed blade", "brittleness", "rending_debuff",
				{ blessed(BLESSED, 16, 0.6, "light_combatsword", "melee", WEAKSPOT, 2) }, silent = 16, normal = { -0.3, 0.3 },
				p95 = 0.2, worst = { -5, 0.3 } },
			{ "Brittleness by a flamer", "brittleness", "rending_burn_debuff",
				{ blessed(with("rend_flame"), 20, 0.25, "default_flamer_assault", "ranged") }, silent = 20, normal = { -0.3, 0.3 },
				p95 = 0.2, worst = { -5, 0.3 } },
			{ "Brittleness of four sources", "brittleness", "rending_debuff",
				{ blessed(with("rend"), 16, 0.3, "light_combatsword", "melee"),
					{ name = "saw_rending_debuff", max = 15, adds = 3, every = 0.5,
						report = { "saw_heavy_sticky_ap", 0, "damaged", "melee", OTHER } },
					{ name = "rending_burn_debuff", max = 20, adds = 2, every = 0.25,
						report = { "default_flamer_assault", 0, "damaged", "ranged", with("rend_flame") } },
					{ name = "rending_debuff_medium", max = 1, every = 0.8,
						report = { "light_combatsword_p2_special", 0, "shield_blocked", "melee", OTHER } } }, several = true,
				normal = { -0.3, 0.3 }, p95 = 0.2, worst = { -5, 5 } },
			{ "a lasgun's critical shots", "burn", "flamer_assault",
				{ blessed(LASGUN, 12, 0.5, "default_lasgun_killshot", "ranged", CRIT, 3) }, normal = { -0.7, 0.9 }, p95 = 0.6,
				worst = { -5, 4.5 } },
			{ "two lasguns of other tiers", "burn", "flamer_assault",
				{ blessed(LASGUN, 12, 0.5, "default_lasgun_killshot", "ranged", CRIT, 3),
					blessed(with({ "burn_crit", 2 }), 6, 0.7, "default_lasgun_killshot", "ranged", CRIT, 3) },
				normal = { -5, 4.5 }, p95 = 2.5, worst = { -5, 4.5 } },
			{ "a force sword's critical hits", "warpfire", "warp_fire",
				{ blessed(SWORD, 12, 0.7, "light_combatsword", "melee", CRIT, 3) }, normal = { -0.9, 1.1 }, p95 = 0.8,
				worst = { -9.3, 8.8 } },
			{ "a staff's critical hits", "warpfire", "warp_fire",
				{ blessed(STAFF, 6, 0.8, "default_force_staff_demolition", "explosion", CRIT, 2) }, normal = { -0.9, 1.1 }, p95 = 0.8,
				worst = { -9.3, 8.8 } },
		}
		local spread, joins = {}, 0

		for c, case in ipairs(CASES) do
			local label, id, name, appliers = case[1], case[2], case[3], case[4]

			for _, lossy in ipairs({ false, true }) do
				local rnd = Scenarios.lcg(9900 + 2 * c + (lossy and 1 or 0))
				local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
				local model, entry = timer_model(t, engine), engine.index[id]
				local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = 0.02 + rnd(81) / 1000,
					jitter = 0.03, report_jitter = 0.1, report_loss = lossy and 0.3 or 0, seed = c })
				local st = engine:state()
				local now, next_poll, fight_ends, next_fight = 0, 0.1, 0, 0.5
				local cap = engine.fixture.templates[name].max_stacks_cap or engine.fixture.templates[name].max_stacks
				local next_hit, stops, kept, errors, join_until = {}, {}, {}, {}, false
				local lasts = engine.fixture.templates[name].duration + (model.facts[name].interval or 0) * appliers[1].max
				local where = label .. (lossy and ", 30 % of the reports lost" or "")

				pair.on_report = function(report, t_)
					local on = report.enemy ~= ELSEWHERE.enemy and st

					engine:note(on, report, t_)
					model.note(on, report, t_)
				end

				-- Whether the client's copy, or one of the `several`, ended in this frame.
				local here = {}

				local function ended()
					local gone = false

					for _, applier in ipairs(appliers) do
						local own = applier.name or name
						local present = pair.client:instance(own) ~= nil

						gone, here[own] = gone or here[own] and not present, present
					end

					return gone
				end

				local function hit(applier)
					local name = applier.name or name
					local report, buff = applier.report, pair.server:instance(name)
					local stacks = buff and buff.__d.stacks or 0
					local max = math.min(applier.max, applier.name and applier.max or cap)

					if applier.idle and stacks >= max and rnd(1000) < applier.idle * 1000 then
						pair:report(report[1], now, report[2], report[3], false, report[4], report[5], report[6])

						return
					end

					if applier.elsewhere then
						local first = stacks >= max and rnd(1000) < applier.elsewhere * 1000 and ELSEWHERE or st
						local last = applier.first

						applier.first = first

						if first == ELSEWHERE then
							pair:report(report[1], now, report[2], report[3], false, report[4], report[5], ELSEWHERE)
						end

						if stacks >= max and (first == ELSEWHERE or last ~= first) then
							pair:report(report[1], now, report[2], report[3], false, report[4], report[5], report[6])

							return
						end
					end

					-- A flamer's and a shell's stacks start up to 0.3 s after the hit.
					local offset = applier.late and rnd(301) / 1000 or 0

					if stacks < max then
						pair:add(name, now, math.min(applier.adds or 1, max - stacks), nil, false, offset)
						kept = {}
					elseif stacks == max or applier.above then
						pair:refresh(name, now + offset)
						pair.now = now
						kept = {}
					end

					pair:report(report[1], now, report[2], report[3], false, report[4], report[5], report[6])
				end

				for _ = 1, 9000 do
					local dt = 1 / 100 + rnd(1000) / 1000 * (1 / 30 - 1 / 100)

					now = now + dt

					if now >= next_fight then
						fight_ends = now

						for k = 1, #appliers do
							next_hit[k], stops[k] = now + rnd(1000) / 1000, now + 2 + rnd(6000) / 1000
							fight_ends = math.max(fight_ends, stops[k])
						end

						-- Most pauses outlast the effect.
						next_fight = fight_ends + lasts - 3 + rnd(8000) / 1000
					end

					for k = 1, #appliers do
						if next_hit[k] and now >= next_hit[k] and now < stops[k] then
							next_hit[k] = next_hit[k] + appliers[k].every
							hit(appliers[k])
						end
					end

					if rnd(12) == 0 then
						local other = OTHERS[1 + rnd(#OTHERS)]

						pair:report(other[1], now, other[2], other[3], false, other[4], other[5], other[6])
					end

					-- With the losses, a client that joins in a fight now and then.
					if lossy and now < fight_ends and rnd(500) == 0 then
						pair:hot_join(now)
						st, kept, joins = engine:state(), {}, joins + 1
						join_until = now + 0.2 + model.Ref.JOIN_GRACE
						engine.Status.set_join_anchor(now + 0.2)
					end

					local buff = pair.server:instance(name)

					if case.unseen and lossy and buff and buff.__d.stacks >= case.unseen and
						now < fight_ends + 2 and rnd(60) == 0 then
						pair:refresh(name, now)
						kept = {}
					end

					engine.env.t = now
					pair:update(now, dt)

					if ended() then
						for k = 1, #kept do
							errors[#errors + 1] = kept[k][2] - (now - kept[k][1])
						end

						kept = {}
					end

					if now >= next_poll then
						next_poll = next_poll + 0.1
						engine:poll(st, pair.client)

						for id_, time in pairs(model.poll(st, pair.client, "client", now, join_until)) do
							t.eq(st.time[engine.index[id_]], time, string.format("%s, %s at %.4f: the reference model", where, id_,
								now))
						end

						local copy, value = pair.client:instance(name), st.time[entry]

						if case.several and not copy then
							kept = {}
						elseif copy then
							local text = engine:present(st, id).text

							t.ok(text == "?" or text:match("^~?[1-9]%d*$"), where .. ": " .. text)

							if not case.several and copy.__d.stacks >= (case.silent or 1) then
								t.ok(value == true or value < 0, where .. ": a plain number at " .. copy.__d.stacks .. " stacks")
							end

							-- Never unknown while the effect lasts, but for a window whose last renewal was not heard
							-- and a copy from a join.
							t.ok(value ~= true or not pair.server:instance(name) or
								lossy and (not model.facts[name].drain or join_until and copy._start_time <= join_until),
								where .. ": ? at " .. now)

							-- A renewal's report and its stacks need up to 0.2 s to reach the client.
							if type(value) == "number" and pair.server:instance(name) and pair:pending() == 0 and
								#pair.reports == 0 then
								kept[#kept + 1] = { now, math.abs(value) }
							end
						end
					end
				end

				table.sort(errors)
				t.ok(#errors > 150, where .. ": numbers held to the end: " .. #errors)

				local sizes, range = {}, lossy and case.worst or case.normal

				for k = 1, #errors do
					sizes[k] = math.abs(errors[k])
				end

				table.sort(sizes)

				local p95 = sizes[math.ceil(0.95 * #sizes)]

				spread[#spread + 1] = string.format("%s: %.2f to %.2f, p95 %.2f, %d", where, errors[1], errors[#errors], p95, #errors)
				t.ok(errors[1] >= range[1] and errors[#errors] <= range[2], spread[#spread])
				t.ok(lossy or p95 <= case.p95, spread[#spread])
			end
		end

		t.ok(joins > 30, "joins: " .. joins)
	end },

	{ "Time (s) on a client after a hot join: copies that came with it are unknown until a stack add after the mark moves their start; a host keeps its numbers (UT-12, D8)",
		function(t)
		local Ref = support(t, "timer_reference")
		local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
		local model = timer_model(t, engine)
		local Status = engine.Status
		local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = 0.05 })
		local host, client = engine:state(), engine:state()
		local now, join_until = 0, false

		local function run_to(t_end)
			while now < t_end - 1e-9 do
				local dt = math.min(1 / 60, t_end - now)

				now = now + dt
				engine.env.t = now
				pair:update(now, dt)
			end
		end

		-- Polls both peers, checks every timed entry against the reference model (the client's with the
		-- mark), and returns the client's texts and the host's, by entry id.
		local function poll(label)
			local texts = { host = {}, client = {} }

			for peer, st in pairs({ host = host, client = client }) do
				local fake = peer == "host" and pair.server or pair.client

				engine:poll(st, fake)

				for id, time in pairs(model.poll(st, fake, peer, now, peer == "client" and join_until)) do
					t.eq(st.time[engine.index[id]], time, label .. ": " .. peer .. "'s " .. id .. ", the reference model")
					texts[peer][id] = engine:present(st, id).text
				end
			end

			return texts.client, texts.host
		end

		-- Before the join: Skullcrusher at 3, Chordclaw Bleed at 5, Bleed at 4 and Brittleness at 2
		-- (rending_debuff), applied at 3.5 s; the client joins at 4 s.
		run_to(3.5)
		pair:add("increase_damage_received_while_staggered", now, 3)
		pair:add("bleed_long", now, 5)
		pair:add("bleed", now, 4)
		pair:add("rending_debuff", now, 2)
		run_to(4)
		pair:hot_join(now)
		client = engine:state()

		local kinds = {}

		for _, message in ipairs(pair.sent) do
			if message.sent == now then
				kinds[message.name] = message.kind
			end
		end

		t.same(kinds, { increase_damage_received_while_staggered = "rpc_add_buff_with_stacks",
			bleed_long = "rpc_add_buff_with_stacks", bleed = "rpc_add_buff_with_stacks",
			rending_debuff = "rpc_add_buff_with_stacks" }, "every buff again, its stacks at once (hot_join_sync)")

		-- Without a mark the copies count a full window from their arrival: today's numbers, too long.
		run_to(4.3)

		local texts = poll("no mark yet")

		t.eq(texts.skullcrusher, "5", "Skullcrusher's copy counts its whole window from the join")
		t.eq(texts.brittleness, "5", "and so does Brittleness's")

		-- The client's first bind at 4.5 s marks it: every copy that started up to 2 s later is unknown,
		-- windows (one of which may end first, so Brittleness is unknown too) and drains.
		Status.set_join_anchor(4.5)
		join_until = 4.5 + Ref.JOIN_GRACE
		run_to(4.6)

		local host_texts

		texts, host_texts = poll("after the mark")
		t.same(texts, { skullcrusher = "?", chordclaw_bleed = "?", bleed = "?", brittleness = "?" }, "every copy unknown")
		t.eq(host_texts.skullcrusher, "4", "the host's own buff: 5 s from 3.5 s, at 4.6 s")
		t.eq(host_texts.brittleness, "4", "the host's Brittleness")
		t.eq(engine:present(client, "skullcrusher").icon, engine.mod.textures.skullcrusher, "the icon stays")

		-- A stack add inside the grace moves the copy's start to its arrival, still before the mark's end:
		-- unknown (an early hit of the joining client's own shares the mark until its next stack add).
		run_to(5.5)
		pair:add("increase_damage_received_while_staggered", now, 1)
		run_to(5.7)
		texts = poll("a stack add at 5.5 s")
		t.eq(texts.skullcrusher, "?", "renewed within the grace")

		-- A stack add after it: exact again (4 + 1 stacks, below the cap of 8). Bleed's instance ran out on
		-- the server (removed at its last tick) and a new one came after the mark: its estimate.
		run_to(7)
		pair:add("increase_damage_received_while_staggered", now, 1)
		t.eq(pair.server:instance("bleed"), nil, "the joined Bleed drained away on the server")
		pair:add("bleed", now, 2)
		pair:add("increase_impact_received_while_staggered", now, 2)
		run_to(7.2)
		texts = poll("stack adds at 7 s")
		t.eq(texts.skullcrusher, "5", "renewed after the mark: its own window again")
		t.eq(texts.bleed, "~3", "a new Bleed after the mark: its window and an interval a stack")
		t.eq(texts.thunderstrike, "5", "a debuff first applied after the mark")
		t.eq(texts.chordclaw_bleed, "?", "Chordclaw Bleed, never renewed, stays unknown")
		t.eq(texts.brittleness, "?", "and so does Brittleness")

		-- The mark cleared (a host's bind, a new session): the copies count again.
		Status.set_join_anchor(false)
		join_until = false
		run_to(7.3)
		texts = poll("the mark cleared")
		t.eq(texts.chordclaw_bleed, "~9", "Chordclaw Bleed's estimate: its window from 4.07 s and 5 intervals")
		t.eq(texts.brittleness, "2", "Brittleness's copy: 5 s from 4.07 s")
	end },

	{ "Time (s) after hot joins: the pair with every event and the mark at each joining client's bind, the reference at every poll, ? for every copy the join brought, never 0 (S5, D8)",
		function(t)
		local Ref = support(t, "timer_reference")
		local Scenarios = scenarios_of(t)
		local NAMES = { "bleed", "bleed_long", "exploding_toxin_interval_buff", "flamer_assault", "holy",
			"hordes_buff_grenade_explosion_applies_rending_debuff_effect", "increase_damage_received_while_staggered",
			"increase_impact_received_while_staggered", "neurotoxin_interval_buff", "neurotoxin_interval_buff2",
			"neurotoxin_interval_buff3", "phosphor_burn", "psyker_force_staff_quick_attack_debuff", "rending_debuff",
			"rending_debuff_medium", "saw_rending_debuff", "shotgun_special_rending_debuff", "warp_fire" }
		local KEYWORDS = { "infinite_holy_debuff", "infinite_flamer_assault_debuff" }
		local counts = { joins = 0, marked = 0, after = 0 }

		for seed = 1, 4 do
			local rnd = Scenarios.lcg(9400 + seed)
			local engine = new_engine(t, { registry = timed_registry(t), settings = all_timed(t) })
			local model = timer_model(t, engine)
			local Status = engine.Status
			local pair = engine.Fake.pair({ templates = engine.fixture.templates, latency = rnd(301) / 1000,
				jitter = rnd(301) / 1000, seed = seed })
			local host, client = engine:state(), engine:state()
			local now, next_poll, bind_at, join_until = 0, 0.1, false, false

			for _ = 1, 3000 do
				local dt = rnd(40) == 0 and 0.2 or 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
				local roll = rnd(100)
				local name = NAMES[1 + rnd(#NAMES)]
				local buff = pair.server:instance(name)

				now = now + dt

				if roll < 5 then
					pair:add(name, now, 1 + rnd(3), rnd(4) == 0 and 2.6 or nil, rnd(2) == 0,
						model.facts[name].offset * rnd(2))
				elseif roll < 7 and buff then
					pair:refresh(name, now)
				elseif roll < 8 and buff then
					pair:add_duration(name, rnd(2) == 0 and 1.5 or -0.5, now)
				elseif roll < 9 and buff then
					pair:remove(name, 1 + rnd(2), now)
				elseif roll < 10 then
					pair:set_keyword(KEYWORDS[1 + rnd(2)], rnd(2) == 0, now)
				elseif roll < 11 and rnd(3) == 0 then
					-- A new client joins: a new game's states, no mark until its first bind, 0 to 0.5 s later.
					pair:hot_join(now)
					client = engine:state()
					Status.set_join_anchor(false)
					bind_at, join_until = now + rnd(501) / 1000, false
					counts.joins = counts.joins + 1
				end

				engine.env.t = now
				pair:update(now, dt)

				if bind_at and now >= bind_at then
					Status.set_join_anchor(now)
					bind_at, join_until = false, now + Ref.JOIN_GRACE
				end

				if now >= next_poll then
					next_poll = next_poll + 0.1

					for peer, st in pairs({ host = host, client = client }) do
						local fake = peer == "host" and pair.server or pair.client
						local label = string.format("seed %d, %s at %.4f", seed, peer, now)

						engine:poll(st, fake)

						for id, time in pairs(model.poll(st, fake, peer, now, peer == "client" and join_until)) do
							local text = engine:present(st, id).text

							t.eq(st.time[engine.index[id]], time, label .. ": " .. id)
							t.ok(text == "" or text == "?" or text:match("^~?[1-9]%d*$"), label .. ": " .. id .. " " .. text)

							-- A copy the join brought (started up to the mark's end) makes its entry unknown.
							if peer == "client" and join_until then
								local joined = false

								for _, source in ipairs(Status.REGISTRY[engine.index[id]].sources) do
									local copy = fake:instance(source[1])

									if copy and copy._template_context.stack_count > 0 and copy._start_time <= join_until and
										Ref.facts(copy._template).timed then
										joined = true
									end
								end

								if joined then
									t.eq(text, "?", label .. ": " .. id .. " with a copy from the join")
									counts.marked = counts.marked + 1
								elseif text ~= "" then
									counts.after = counts.after + 1
								end
							end
						end
					end
				end
			end
		end

		t.ok(counts.joins >= 8, "hot joins: " .. counts.joins)
		t.ok(counts.marked > 100, "entries unknown for a copy from a join: " .. counts.marked)
		t.ok(counts.after > 200, "entries with a time while a mark holds: " .. counts.after)
	end },

	-- #160, the setting Warn before effects end: the icons of five effects pulse from Status.warn_step's st.warn on.
	{ "Warn before effects end, worked out by hand: which effects, the seconds, its start and what ends it, a client's estimates, Brittleness from several sources, the setting, the hits a client reads, a state reused; and every planted defect caught (#160)",
		function(t)
		local Mutants = support(t, "status_mutants")

		t.eq(Mutants.warning_check(t), nil, "the engine")
		t.ok(#Mutants.SHARES >= 19 and #Mutants.WARNING >= 30)

		for _, mutant in ipairs(Mutants.WARNING) do
			local problem = mutant.check(t, Mutants.sources(t, mutant))

			t.ok(problem, "survived: " .. mutant.name)
			t.eq(problem:find("^error: "), nil, mutant.name .. ": " .. problem)
		end
	end },

	-- `clock` is an engine with every timed effect in Time (s) and the setting off, on the same buffs: what Time (s)
	-- would show. Each effect runs down once, is renewed when it has warned for a while, and runs to its end: on a
	-- host in the game's timing, on a client below its silent point (its copy's own time) and at it (an estimate, which
	-- a hit renews), where the removal comes late or, at the silent point, so late that the time turns to "?" first.
	{ "Warn before effects end, each of the five in each of its display modes: on exactly while Time (s) would give at most 2, 3 or 4 s, from the first step of that on, and each change marks the slots once, on a host and a client (#160)",
		function(t)
		local Mutants, Settings, E = support(t, "status_mutants"), support(t, "settings"), support(t, "status_engine")
		local HITS = {
			phosphor_burn = { profile = "phosphor_pistol_m1_m1_dmg", damage = 60, type = "ranged" },
			brittleness = { profile = "light_combatsword", damage = 40, type = "melee", attacker = E.wielding(E.item("rend")) },
			skullcrusher = { profile = "light_combatsword", damage = 40, type = "melee", attacker = E.wielding(E.item("skull")) },
			thunderstrike = { profile = "light_combatsword", damage = 40, type = "melee",
				attacker = E.wielding(E.item("thunder")) },
			empyric_shock = { profile = "force_staff_ball", damage = 40, type = "ranged",
				attacker = { talents = { psyker_force_staff_quick_attack_bonus = 1 } } },
		}
		local engine = new_engine(t, { settings = { expiry_warning = true } })
		local clock = new_engine(t, { settings = all_timed(t) })
		local Status = engine.Status
		local modes, runs, polls = {}, 0, 0

		for _, d in ipairs(Settings.describe(Settings.load(t.Env))) do
			modes[d.id] = d.options
		end

		local function run(case, mode_setting, mode, within, peer)
			local i, name = engine.index[case.id], case.name
			local where = string.format("%s, %s, %d s, %s", case.id, mode, within, peer)
			local fake = engine:fake({ timing = "game", is_server = peer == "host" })
			local st, clock_st = engine:state(), clock:state()
			local stacks = peer == "client" and case.few or case.many
			local lasts = engine.fixture.templates[name].duration
			local since, warned_polls, starts, renewed_at, over_at = false, 0, 0, false, false
			local by_unknown, gone = false, false

			engine:set(mode_setting, mode)
			engine:set("expiry_warning_seconds", within)

			for frame = 0, 1000 do
				local now = frame / 20

				if frame == 0 then
					if peer == "host" then
						fake:add(name, now, stacks)
					else
						fake:rpc_add_buff_with_stacks(name, stacks, now)
					end
				elseif not renewed_at and warned_polls == 5 then
					renewed_at = now

					if peer == "host" then
						fake:refresh(name, now)
					elseif peer == "client" then
						fake:rpc_add_buff(name, now)
					else
						engine:note(st, HITS[case.id], now)
						clock:note(clock_st, HITS[case.id], now)
					end
				end

				-- The server's removal, late.
				local copy = fake:instance(name)

				if copy and peer ~= "host" and copy._duration_progress == 0 and
					(peer == "client" or type(clock_st.time[i]) == "boolean") then
					over_at = over_at or now

					if now - over_at > 0.25 then
						for _ = 1, copy.__d.stacks do
							fake:rpc_remove_buff(copy)
						end
					end
				end

				fake:update(now)
				engine.env.t, clock.env.t = now, now

				if frame % 2 == 1 then
					local hud = 5000 + now

					clock:poll(clock_st, fake)

					local left = clock_st.n > 0 and clock_st.time[i]
					local on = type(left) == "number" and math.abs(left) <= within
					local before = since

					since = on and (since or hud)
					starts = starts + (since and not before and 1 or 0)
					warned_polls = on and warned_polls + 1 or 0
					by_unknown = by_unknown or before and left == true

					local marked = Mutants.warn_step(engine, st, fake, 3, hud)

					t.eq(st.n > 0 and st.time[i], left, where .. ": the time at " .. now)
					t.eq(st.warn[i], since, where .. ": since when at " .. now .. " with " .. tostring(left))
					t.eq(st.warned, on, where .. ": st.warned at " .. now)
					t.eq(marked, since ~= before, where .. ": the slots marked at " .. now)
					t.eq(Mutants.warnings(engine, st), on and case.id or "", where .. ": the effects at " .. now)
					-- Another step without a poll between them changes nothing.
					Status.warn_step(st, hud + 0.01)
					t.eq(st.warn[i], since, where .. ": since when, again at " .. now)
					t.eq(st.dirty, false, where .. ": no change marks nothing at " .. now)
					polls = polls + 1

					if starts == 1 and since == hud and name ~= "phosphor_burn" then
						-- A window: the first poll with at most so many seconds left.
						t.ok(now >= lasts - within and now < lasts - within + 0.1 + 1e-9, where .. ": the first at " .. now)
					end

					gone = st.n == 0

					if gone then
						break
					end
				end
			end

			t.ok(gone and renewed_at, where .. ": ran to its end, renewed at " .. tostring(renewed_at))
			t.eq(starts, 2, where .. ": warnings, before the renewal and before the end")
			t.eq(by_unknown, peer == "client at its silent point", where .. ": ended by an unknown time")
			runs = runs + 1
		end

		for _, case in ipairs(Mutants.WARNED) do
			local mode_setting = Status.REGISTRY[engine.index[case.id]].mode[1]

			t.ok(#modes[mode_setting] >= 2, mode_setting)

			for _, mode in ipairs(modes[mode_setting]) do
				for within = 2, 4 do
					run(case, mode_setting, mode, within, "host")
					run(case, mode_setting, mode, within, "client at its silent point")

					if case.few then
						run(case, mode_setting, mode, within, "client")
					end
				end
			end
		end

		t.ok(runs >= 130 and polls > 15000, string.format("runs %d, polls %d", runs, polls))
	end },

	-- Fights of a server and a client with every tracked buff, beside each other on one pair: on each side an engine
	-- with the setting on and one with it off, whose indicators and everything they show must be the same. The warnings
	-- are held against the reference model's times (support/timer_reference.lua) and, for Brittleness, the templates'
	-- percents. The host's display modes and toggles change in the fight; a client's stay, as an engine that reads the
	-- hits for a warning knows more of them than one that starts to count when Time (s) is chosen.
	{ "Warn before effects end on against off, random fights on a host and on a client with hits, losses and joins: the same results, indicators, texts, colours, stacks and percents at every poll, and the reference's warnings (#160)",
		function(t)
		local Scenarios, Mutants, Settings = scenarios_of(t), support(t, "status_mutants"), support(t, "settings")
		local E = support(t, "status_engine")
		local FIVE, names, renewing = {}, new_engine(t).fixture.names, {}

		for _, case in ipairs(Mutants.WARNED) do
			FIVE[case.id] = true
		end

		local function with(blessing)
			return E.wielding(E.item(blessing))
		end

		-- { source, stacks a hit adds, its report }.
		for _, hit in ipairs({
			{ "phosphor_burn", 1, "phosphor_pistol_m1_m1_dmg", "ranged" },
			{ "phosphor_rending_debuff", 1, "phosphor_pistol_m1_m1_dmg", "ranged" },
			{ "rending_debuff", 4, "light_combatsword", "melee", with("rend") },
			{ "rending_debuff_medium", 1, "light_combatsword_p2_special", "melee" },
			{ "rending_burn_debuff", 5, "default_flamer_assault", "ranged", with("rend_flame") },
			{ "saw_rending_debuff", 3, "saw_heavy_sticky_ap", "melee" },
			{ "shotgun_special_rending_debuff", 1, "shotgun_p4_m2", "ranged",
				{ talents = {}, components = { weapon_action = { special_active_at_start = true } } } },
			{ "increase_damage_received_while_staggered", 3, "light_combatsword", "melee", with("skull") },
			{ "increase_impact_received_while_staggered", 3, "light_combatsword", "melee", with("thunder") },
			{ "psyker_force_staff_quick_attack_debuff", 2, "force_staff_ball", "ranged",
				{ talents = { psyker_force_staff_quick_attack_bonus = 1 } } },
			{ "bleed_long", 6, "chordclaw_stab_bleed", "melee" },
			{ "flamer_assault", 4, "default_flamer_assault", "ranged" },
		}) do
			renewing[#renewing + 1] = hit
		end

		local displays = {}

		for _, d in ipairs(Settings.describe(Settings.load(t.Env))) do
			if d.type == "dropdown" and d.id:find("_display$") then
				displays[#displays + 1] = d
			end
		end

		local totals = { polls = 0, held = 0, estimated = 0, exact = 0, unknown = 0, off = 0, joins = 0, timed = 0 }
		local starts = { host = {}, client = {} }

		-- What an entry presents, its colours by value.
		local function presented(engine, st, i)
			local p = engine.Status.present(st, i)

			return string.format("%s|%s|%s|%s|%s|%s|%s|%s", p.text, table.concat(p.color, ","), tostring(p.icon), p.font_size,
				tostring(p.centered), tostring(p.wide), table.concat(p.text_color, ","), tostring(p.edge))
		end

		for seed = 1, 20 do
			local rnd = Scenarios.lcg(16000 + seed)
			local settings = { stagger = true, warpfire_display = "stacks" }

			for _, d in ipairs(displays) do
				settings[d.id] = d.options[1 + rnd(#d.options)]
			end

			local function pick_seconds()
				return 2 + rnd(3)
			end

			local pair = E.new(t).Fake.pair({ templates = new_engine(t).fixture.templates, latency = rnd(101) / 1000,
				jitter = 0.05, report_jitter = 0.1, report_loss = seed % 3 == 0 and 0.2 or 0, seed = seed })
			local sides = {}

			for _, peer in ipairs({ "host", "client" }) do
				local on = new_engine(t, { settings = settings })
				local off = new_engine(t, { settings = settings })

				on:set("expiry_warning", true)
				on:set("expiry_warning_seconds", pick_seconds())
				sides[#sides + 1] = { peer = peer, on = on, off = off, on_st = on:state(), off_st = off:state(), combo = 3,
					model = timer_model(t, on, FIVE), since = {}, flipped = false, join_until = false }
			end

			local client = sides[2]

			-- A report is noted while an engine asks for the hits (HealthbarsRecords.lua's ring poll).
			pair.on_report = function(report, t_)
				if client.on.Status.report_time(false) then
					client.on:note(client.on_st, report, t_)
					client.model.note(client.on_st, report, t_)
				end

				if client.off.Status.report_time(false) then
					client.off:note(client.off_st, report, t_)
				end
			end

			local function poll(side, fake, now)
				local on, off, on_st, off_st = side.on, side.off, side.on_st, side.off_st
				local where = string.format("seed %d, %s at %.3f", seed, side.peer, now)
				local within = on.env.settings.expiry_warning == true and on.env.settings.expiry_warning_seconds
				local hud, combo = 5000 + now, side.combo
				local Status = on.Status

				on:refresh()
				off:refresh()

				local ra = Status.step(on_st, fake, "unit", combo)
				local rb = off.Status.step(off_st, fake, "unit", combo)

				t.eq(ra, rb, where .. ": the result")
				t.eq(on_st.dirty, off_st.dirty or side.flipped, where .. ": the slots to be written after the poll")
				t.eq(Status.warn_within, within, where .. ": within")

				-- The callers' condition.
				local before = Mutants.warnings(on, on_st)

				if Status.warn_within or on_st.warned then
					Status.warn_step(on_st, hud)
				else
					t.eq(before, "", where .. ": nothing left to end")
				end

				t.eq(off.Status.warn_within, false, where .. ": the setting off")
				t.eq(warning_left(off_st), nil, where .. ": the setting off")

				-- The reference: what each effect that is on has left, and so whether it warns.
				local expected, sources = {}, {}

				if combo > 0 then
					expected, sources = side.model.poll(on_st, fake, side.peer, now, side.join_until, within ~= false)
				end

				local any = false

				for i = 1, Status.COUNT do
					local id = Status.IDS[i]
					local time = expected[id]
					local must = FIVE[id] and within and
						must_warn(side.model, id, time, sources[id], side.peer, side.join_until, within) or false
					local since = side.since[id] or false

					if must ~= (since ~= false) then
						side.flipped = true
						since = must and hud
						side.since[id] = since

						if must then
							starts[side.peer][id] = (starts[side.peer][id] or 0) + 1
							totals[time < 0 and "estimated" or "exact"] = totals[time < 0 and "estimated" or "exact"] + 1
						elseif time == true then
							totals.unknown = totals.unknown + 1
						elseif not within then
							totals.off = totals.off + 1
						end
					end

					any = any or must
					t.eq(on_st.warn[i], since, where .. ": " .. id .. " warns, its time " .. tostring(time))

					if FIVE[id] and within and type(time) == "number" and math.abs(time) <= within and not must then
						totals.held = totals.held + 1
					end
				end

				t.eq(on_st.warned, any, where .. ": st.warned")
				t.eq(on_st.dirty, off_st.dirty or side.flipped, where .. ": the slots to be written")

				-- Everything else is the other engine's.
				for _, key in ipairs({ "n", "sig_n", "shown_n", "polls" }) do
					t.eq(on_st[key], off_st[key], where .. ": " .. key)
				end

				for i = 1, Status.COUNT do
					for _, key in ipairs({ "list", "on", "stacks", "name", "sig_percent", "percent", "shown_on", "shown_text",
						"shown_color" }) do
						if value_differs(on_st[key][i], off_st[key][i]) then
							t.fail(string.format("%s: %s[%s]: %s, with the setting off %s", where, key, Status.IDS[i],
								tostring(on_st[key][i]), tostring(off_st[key][i])))
						end
					end
				end

				for k = 1, on_st.n do
					local i = on_st.list[k]
					local id = Status.IDS[i]
					local mode = Status.REGISTRY[i].mode
					local shown = mode and Status.REGISTRY[i].text[on.mod:get(mode[1])] == "time"

					t.eq(presented(on, on_st, i), presented(off, off_st, i), where .. ": what " .. id .. " shows")

					if shown then
						t.eq(on_st.time[i], off_st.time[i], where .. ": " .. id .. " in Time (s)")
						totals.timed = totals.timed + 1
					elseif id ~= "stagger" then
						t.eq(off_st.time[i], false, where .. ": " .. id .. "'s time, the setting off")
					end

					if expected[id] ~= nil then
						t.eq(on_st.time[i], expected[id], where .. ": " .. id .. ", the reference model")
					else
						t.eq(on_st.time[i], off_st.time[i], where .. ": " .. id .. "'s time is not read")
					end
				end

				-- The writer, not after every poll.
				if rnd(4) ~= 0 then
					Status.mark_shown(on_st)
					off.Status.mark_shown(off_st)
					side.flipped = false
				end

				totals.polls = totals.polls + 1
			end

			local now, next_poll = 0, 0.1

			for _ = 1, 6500 do
				local dt = 1 / 100 + rnd(1000) / 1000 * (1 / 25 - 1 / 100)
				local roll = rnd(1000)

				now = now + dt

				-- Two fights of 9 s a minute, with pauses in which most effects run out, then Phosphor Burn too.
				local fighting = now % 60 < 29 and now % 20 < 9

				if roll < 60 and fighting then
					local hit = renewing[1 + rnd(#renewing)]
					local buff = pair.server:instance(hit[1])
					local template = pair.server._templates[hit[1]]
					local room = (template.max_stacks_cap or template.max_stacks) - (buff and buff.__d.stacks or 0)

					pair:add(hit[1], now, math.max(1, math.min(room, hit[2])))
					pair:report(hit[3], now, 40, "damaged", false, hit[4], hit[5])
				elseif roll < 75 and fighting then
					pair:add(names[1 + rnd(#names)], now, 1 + rnd(4))
				elseif roll < 80 then
					pair:remove(names[1 + rnd(#names)], 1 + rnd(3), now)
				elseif roll < 82 then
					pair:report("light_combatsword", now, 40, "damaged", false, "melee", with("other"))
				elseif roll == 82 and rnd(4) == 0 then
					pair:hot_join(now)
					client.on_st, client.off_st = client.on:state(), client.off:state()
					client.since, client.flipped = {}, false
					client.join_until = now + 0.2 + client.model.Ref.JOIN_GRACE
					client.on.Status.set_join_anchor(now + 0.2)
					client.off.Status.set_join_anchor(now + 0.2)
					totals.joins = totals.joins + 1
				elseif roll < 86 then
					-- The host's settings; both engines alike.
					local host = sides[1]
					local id, value

					if roll == 83 then
						local ids = toggles(host.on)

						id, value = ids[1 + rnd(#ids)], rnd(4) ~= 0
					else
						local d = displays[1 + rnd(#displays)]

						id, value = d.id, d.options[1 + rnd(#d.options)]
					end

					host.on:set(id, value)
					host.off:set(id, value)
				elseif roll < 89 then
					-- The warning's own settings; a change of any makes both engines' colours anew.
					local side = sides[1 + rnd(2)]

					side.off:set("expiry_warning", false)

					if roll == 86 then
						side.on:set("expiry_warning", not side.on.env.settings.expiry_warning)
					else
						side.on.env.settings.expiry_warning = true
						side.on:set("expiry_warning_seconds", pick_seconds())
					end
				elseif roll == 89 then
					local combo = rnd(4)

					sides[1].combo, sides[2].combo = combo, combo
				elseif roll == 90 then
					sides[1].combo, sides[2].combo = 3, 3
				end

				for _, side in ipairs(sides) do
					side.on.env.t, side.off.env.t = now, now
				end

				pair:update(now, dt)

				if now >= next_poll then
					next_poll = next_poll + 0.1

					local active, left = rnd(3) ~= 0, rnd(30) / 10 + 0.1

					for _, side in ipairs(sides) do
						for _, engine in ipairs({ side.on, side.off }) do
							engine.stagger_active, engine.stagger_left = active, active and left or nil
						end
					end

					poll(sides[1], pair.server, now)
					poll(sides[2], pair.client, now)
				end
			end
		end

		local counts, fewest = {}, math.huge

		for _, peer in ipairs({ "host", "client" }) do
			for id in pairs(FIVE) do
				local count = starts[peer][id] or 0

				counts[#counts + 1] = peer .. " " .. id .. " " .. count
				fewest = math.min(fewest, count)
			end
		end

		for key, value in pairs(totals) do
			counts[#counts + 1] = key .. " " .. value
		end

		counts = table.concat(counts, ", ")
		t.ok(fewest >= 5, "warnings of each effect: " .. counts)
		t.ok(totals.polls > 10000 and totals.timed > 5000, counts)
		t.ok(totals.estimated > 50 and totals.exact > 100, "of estimates and of exact times: " .. counts)
		t.ok(totals.held > 300, "polls in which Brittleness's soonest source holds less than half: " .. counts)
		t.ok(totals.unknown >= 5 and totals.off >= 5 and totals.joins >= 5, "ended by ? and by the setting: " .. counts)
	end },

	{ "Warn before effects end off, the default: no time of the five is read in any other display mode, no clock and no hit; turned off again it costs what it did before it was on (#160)",
		function(t)
		local Mutants, Settings = support(t, "status_mutants"), support(t, "settings")
		local clock_reads = 0
		local engine = new_engine(t, { clock = function()
			clock_reads = clock_reads + 1

			return 10
		end })
		local never = new_engine(t)
		local Status = engine.Status
		local displays = {}

		t.eq(engine.env.settings.expiry_warning, false, "the default")
		t.eq(engine.env.settings.expiry_warning_seconds, 2, "the default")

		for _, d in ipairs(Settings.describe(Settings.load(t.Env))) do
			displays[d.id] = d.options
		end

		-- One step's bytecodes, without the warnings' step.
		local function bytecodes(e, st, fake)
			local count = 0

			debug.sethook(function()
				count = count + 1
			end, "", 1)
			e.Status.step(st, fake, "unit", 3)
			debug.sethook()

			return count
		end

		for _, is_server in ipairs({ true, false }) do
			local peer = is_server and "host" or "client"
			local fake = engine:fake({ expire = false, is_server = is_server })
			local st, never_st = engine:state(), never:state()

			engine.env.t = 10

			for _, case in ipairs(Mutants.WARNED) do
				Mutants.set_left(engine, fake, case.name, case.many, 1)
			end

			for _, case in ipairs(Mutants.WARNED) do
				local i = engine.index[case.id]
				local setting = Status.REGISTRY[i].mode[1]

				for _, mode in ipairs(displays[setting]) do
					if mode ~= "time" then
						local where = peer .. ", " .. setting .. " " .. mode

						for _, on in ipairs({ false, true, false }) do
							local reads = {}

							engine:set(setting, mode)
							engine:set("expiry_warning", on)
							never:set(setting, mode)
							clock_reads = 0
							engine:refresh()
							Status.step(st, proxy_of(fake, reads), "unit", 3)
							Status.mark_shown(st)
							t.eq(reads._is_server ~= nil, on, where .. ": a time is read, the setting " .. tostring(on))
							t.eq(type(st.time[i]), on and "number" or "boolean", where .. ": its time")
							t.eq(clock_reads, on and is_server and 1 or 0, where .. ": the clock (a host's Phosphor Burn)")

							-- The clock is read for the hits too, only on a client and only for the setting.
							t.eq(Status.report_time(is_server), on and not is_server and 10 or nil, where .. ": the hits")

							if on then
								Status.warn_step(st, 100)
								t.eq(Mutants.warnings(engine, st), "phosphor_burn,brittleness,skullcrusher,thunderstrike,empyric_shock",
									where)
							else
								if st.warned then
									-- The step the callers make once more.
									Status.warn_step(st, 101)
								end

								t.eq(warning_left(st), nil, where .. ": nothing warns")
								Status.mark_shown(st)
								never:refresh()
								never.Status.step(never_st, fake, "unit", 3)
								never.Status.mark_shown(never_st)
								t.eq(bytecodes(engine, st, fake), bytecodes(never, never_st, fake), where .. ": a poll's bytecodes")
							end
						end
					end
				end
			end
		end
	end },

	{ "Warn before effects end: 1,000 polls with their warnings coming and going, Brittleness from several sources among them, allocate nothing, on a host and a client (#160)",
		function(t)
		local Mutants = support(t, "status_mutants")

		for _, is_server in ipairs({ true, false }) do
			local engine = new_engine(t, { settings = { expiry_warning = true, expiry_warning_seconds = 3 } })
			local Status = engine.Status
			local fake, st = engine:fake({ expire = false, is_server = is_server }), engine:state()
			local renewed, flips, shared = {}, 0, 0

			for k, case in ipairs(Mutants.WARNED) do
				fake:add(case.name, 0, case.many)
				renewed[k] = case.name
			end

			-- Beside the 40 % of rending_debuff, so Brittleness warns only near the end of that one.
			for _, name in ipairs({ "rending_debuff_medium", "rending_burn_debuff" }) do
				fake:add(name, 0)
				renewed[#renewed + 1] = name
			end

			fake:update(0)
			engine:refresh()

			local brittleness = engine.index.brittleness

			local function run(from, to)
				for k = from, to do
					local now = k / 10

					-- Each renewed at its own pace, all of them again and again near their ends.
					for n = 1, #renewed do
						if k % (30 + 7 * n) == 0 then
							fake:refresh(renewed[n], now)
						end
					end

					fake:update(now)
					engine.env.t = now
					Status.step(st, fake, "unit", 3)
					Status.mark_shown(st)

					local time = st.time[brittleness]

					Status.warn_step(st, now)
					flips = flips + (st.dirty and 1 or 0)
					shared = shared + (type(time) == "number" and math.abs(time) <= 3 and not st.warn[brittleness] and 1 or 0)
				end
			end

			run(1, 500)
			flips, shared = 0, 0

			local bytes = allocated(function()
				run(501, 1500)
			end)
			local where = is_server and "host" or "client"

			t.eq(bytes, 0, where .. ": KB allocated by 1,000 polls and their warnings")
			t.ok(flips > 60 and shared > 20, string.format("%s: polls with a change %d, Brittleness held back %d", where, flips,
				shared))
		end
	end },

	{ "off costs nothing: outside Time (s) a poll runs db47550's engine's bytecodes and calls, and reads no timer field (S2)",
		function(t)
		local Scenarios = scenarios_of(t)
		local legacy = { [support(t, "status_engine").STATUS_PATH] = file_text(t, DB47550_PATH) }
		local names = new_engine(t).fixture.names
		local breeds = { "gunner", "poxwalker" }
		-- Every display mode but Time (s); the toggles, the categories and the buffs at random.
		local modes = {}

		for _, d in ipairs(support(t, "settings").describe(support(t, "settings").load(t.Env))) do
			if d.type == "dropdown" and d.id:find("_display$") and d.id ~= "stagger_display" then
				local options = {}

				for _, value in ipairs(d.options) do
					if value ~= "time" then
						options[#options + 1] = value
					end
				end

				modes[#modes + 1] = { id = d.id, options = options }
			end
		end

		-- With Stagger off, then on in its default display (its time). There text_of runs its time branch
		-- for each active Stagger with seconds left in a poll's shown baseline: one test more (for true,
		-- the unknown time) and one MOV less (the rounded seconds go straight into int_text's call), so
		-- the same number of bytecodes as db47550's (luajit -bl).
		for _, stagger in ipairs({ false, true }) do
			local clock_reads = 0
			local settings = { stagger = stagger, stagger_display = "time" }

			for _, d in ipairs(modes) do
				settings[d.id] = d.options[1]
			end

			-- A: this engine; B: db47550's (fixtures/legacy/); C: this engine on a proxy of A's buffs.
			local function clock()
				clock_reads = clock_reads + 1

				return 0
			end

			local a = new_engine(t, { settings = settings, clock = clock })
			local b = new_engine(t, { settings = settings, sources = legacy })
			local c = new_engine(t, { settings = settings, clock = clock })
			local engines = { a, b, c }
			local text_of = upvalue(a.Status.present, "text_of")
			local stagger_i = a.index.stagger
			local fakes, states, proxy_states = { {}, {} }, { {}, {} }, {}
			local rnd = Scenarios.lcg(stagger and 2718 or 1414)
			local combo, now, compared, timed_texts = 3, 0, 0, 0
			local reads = {}

			t.ok(text_of, "text_of")

			for e = 1, 2 do
				for v = 1, 2 do
					fakes[e][v] = engines[e]:fake(v == 2 and { variant = "methods_only" } or nil)

					for k = 1, #breeds do
						states[e][k + (v - 1) * #breeds] = engines[e]:state(a.BREEDS[breeds[k]])
					end
				end
			end

			for k = 1, #breeds do
				proxy_states[k] = c:state(a.BREEDS[breeds[k]])
			end

			-- One Status.step: its bytecodes (a count hook), and on A the calls of text_of for Stagger with
			-- seconds left.
			local function step(engine, st, fake)
				local count, result = 0, nil

				debug.sethook(function(event)
					if event == "count" then
						count = count + 1
					elseif engine == a and debug.getinfo(2, "f").func == text_of then
						local _, s = debug.getlocal(2, 1)
						local _, i = debug.getlocal(2, 2)

						if i == stagger_i and type(s.time[i]) == "number" then
							timed_texts = timed_texts + 1
						end
					end
				end, "c", 1)
				result = engine.Status.step(st, fake, "unit", combo)
				debug.sethook()

				return result, count
			end

			for n = 1, 3000 do
				local roll = rnd(20)

				now = now + (1 + rnd(10)) / 100

				if roll < 6 or roll < 8 or roll == 8 then
					local name = names[1 + rnd(#names)]
					local count, progress = 1 + rnd(3), rnd(101) / 100

					for e = 1, 2 do
						for v = 1, 2 do
							if roll < 6 then
								fakes[e][v]:add(name, now, count)
							elseif roll < 8 then
								fakes[e][v]:remove(name)
							else
								fakes[e][v]:set_progress(name, progress, now)
							end
						end
					end
				elseif roll == 9 then
					local ids = toggles(a)
					local id, value = ids[1 + rnd(#ids)], rnd(3) ~= 0

					if id ~= "stagger" then
						for e = 1, 3 do
							engines[e]:set(id, value)
						end
					end
				elseif roll == 10 then
					local d = modes[1 + rnd(#modes)]
					local value = d.options[1 + rnd(#d.options)]

					for e = 1, 3 do
						engines[e]:set(d.id, value)
					end
				elseif roll == 11 then
					combo = rnd(4)
				end

				local active, left = stagger and rnd(3) ~= 0, rnd(30) / 10 + 0.1

				for e = 1, 3 do
					engines[e].stagger_active, engines[e].stagger_left = active, active and left or nil
					engines[e].env.t = now
				end

				for e = 1, 2 do
					for v = 1, 2 do
						fakes[e][v]:update(now)
					end
				end

				for e = 1, 3 do
					engines[e]:refresh()
				end

				for v = 1, 2 do
					for k = 1, #breeds do
						local s = k + (v - 1) * #breeds
						local where = string.format("Stagger %s, step %d, variant %d, %s, combo %d", tostring(stagger), n, v,
							breeds[k], combo)
						local before = timed_texts
						local ra, ca = step(a, states[1][s], fakes[1][v])
						local rb, cb = step(b, states[2][s], fakes[2][v])
						local sa, sb = states[1][s], states[2][s]

						t.eq(ra, rb, where .. ": the result")
						t.eq(ca, cb, where .. ": bytecodes (" .. timed_texts - before .. " texts of a Stagger's seconds)")
						t.eq(states_differ_by_id(a, sa, b, sb, a.BREEDS[breeds[k]]), nil, where .. ": the state")
						compared = compared + 1

						if rnd(2) == 0 then
							a.Status.mark_shown(sa)
							b.Status.mark_shown(sb)
						end
					end
				end

				t.eq(a.stagger_calls, b.stagger_calls, "step " .. n .. ": provider calls")
				-- C, on a proxy of A's extension that counts every read of a field only the timer reads.
				c.Status.step(proxy_states[1 + n % 2], proxy_of(fakes[1][1], reads), "unit", combo)
			end

			for _, key in ipairs({ "polls", "buffs_scanned", "fallbacks", "resolves", "percent_formats" }) do
				t.eq(a.Status.counters[key], b.Status.counters[key], key)
			end

			t.same(a.logs, b.logs, "no new log line")
			t.same(c.logs, {}, "no log line on the proxy")
			t.eq(clock_reads, 0, "no clock read")
			t.same(reads, {}, "no read of a field only the timer reads")

			for e = 1, 2 do
				for v = 1, 2 do
					t.eq(fakes[e][v].calls["buff:duration"], nil, "no duration() call")
					t.eq(fakes[e][v].calls["buff:start_time"], nil, "no start_time() call")
				end
			end

			t.ok(compared >= 12000, "polls compared: " .. compared)

			if stagger then
				t.ok(timed_texts > 1000, "texts of a Stagger with seconds left in the polls: " .. timed_texts)
			else
				t.eq(timed_texts, 0, "no Stagger, no time")
			end
		end
	end },

	{ "the engine stays within LuaJIT's limits: at most 199 locals in its main chunk, 59 upvalues in Status.refresh (S11)",
		function(t)
		local text = file_text(t, "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua")
		local head, last = text:match("^(.*\n)(return Status\n?)$")

		t.ok(head, "the file ends with return Status")

		-- One probe local more than the main chunk holds at its end must still compile.
		local probe, problem = loadstring(head .. "local __probe\n" .. last, "=HealthbarsStatus.lua")

		t.ok(probe, "a 200th local does not fit: " .. tostring(problem))

		local LIMIT = "main function has more than 200 local variables"

		-- The main chunk's locals active at its end: 200 less the probe locals that still compile there.
		-- Any error but the limit's own fails the test, so a broken probe never reads as a full chunk.
		local function active_at_end()
			for n = 1, 250 do
				local parts = { head }

				for k = 1, n do
					parts[#parts + 1] = "local __probe" .. k .. "\n"
				end

				parts[#parts + 1] = last

				local ok, problem = loadstring(table.concat(parts), "=probe")

				if not ok then
					t.ok(problem:find(LIMIT, 1, true), "the probe fails only at the limit: " .. problem)

					return 200 - (n - 1)
				end
			end

			return 0
		end

		local active = active_at_end()

		t.ok(active > 0 and active <= 199, "main chunk locals: " .. active)

		-- Every point of the main chunk must fit one more local, not only its end: a top-level block's
		-- (do, if, for, while) locals count while it runs, so the chunk peaks inside one. A scoped probe
		-- local goes in front of each code line at column 0 and of each code line inside a top-level
		-- block (one at a time, on the same line, so line numbers stay). A line where the probe is no
		-- statement (inside an expression or a table) fails with another error and is skipped; one inside
		-- a function measures that function's own locals. Only the main chunk's limit error counts.
		local lines = {}

		for line in text:gmatch("([^\n]*)\n") do
			lines[#lines + 1] = line
		end

		local probed, blocks, in_block, full = 0, 0, false, {}

		for i = 1, #lines do
			local line = lines[i]
			local top = line:find("^[^%s%-]") ~= nil

			if (top or in_block) and not line:find("^%s*$") and not line:find("^%s*%-%-") then
				lines[i] = "do local __probe end " .. line

				local ok, problem = loadstring(table.concat(lines, "\n") .. "\n", "=probe")

				lines[i] = line

				if ok then
					probed = probed + 1
				elseif problem:find(LIMIT, 1, true) then
					full[#full + 1] = i
				end
			end

			if top then
				if line:find("^do%f[%W]") or line:find("^if%f[%W]") or line:find("^for%f[%W]")
					or line:find("^while%f[%W]") then
					in_block, blocks = true, blocks + 1
				elseif line:find("^end%f[%W]") then
					in_block = false
				end
			end
		end

		t.same(full, {}, "lines before which no main chunk local fits")
		t.ok(blocks >= 4, "top-level blocks: " .. blocks)
		t.ok(probed >= 500, "points probed: " .. probed)

		local Status = new_engine(t).Status

		t.ok(debug.getinfo(Status.refresh, "u").nups <= 59, "Status.refresh's upvalues: " ..
			debug.getinfo(Status.refresh, "u").nups)
		t.ok(debug.getinfo(Status.poll, "u").nups <= 59, "Status.poll's upvalues: " .. debug.getinfo(Status.poll, "u").nups)
	end },

	{ "the off-cost twin's engine is db47550's HealthbarsStatus.lua", function(t)
		local text = file_text(t, DB47550_PATH)

		t.eq(#text, DB47550_LENGTH, "length")
		t.eq(fnv1a(text), DB47550_HASH, "FNV-1a hash")
	end },

	{ "keywords: active from the extension's keywords, named after the first buff with such a keyword", function(t)
		local engine = new_engine(t)
		local fake = engine:fake({ variant = "methods_only" })
		local st = engine:state(engine.BREEDS.gunner)
		local i = engine.index.electrocuted

		fake:add("psyker_protectorate_spread_chain_lightning_interval", 0)
		fake:add("shock_effect", 0)
		engine:poll(st, fake)
		t.eq(st.n, 0, "the keywords wait for the extension's update")
		fake:update(0.01)
		t.eq(engine:poll(st, fake), true)
		t.same(engine:active(st), { "electrocuted" })
		t.eq(st.name[i], "psyker_protectorate_spread_chain_lightning_interval")

		-- Each template's keywords are read once.
		local template_reads = fake.calls["buff:template"]

		engine:poll(st, fake)
		t.eq(fake.calls["buff:template"], template_reads)

		fake:remove("psyker_protectorate_spread_chain_lightning_interval")
		t.eq(engine:poll(st, fake), true, "another buff name is a visibility change")
		t.eq(st.name[i], "shock_effect")
		t.eq(engine:poll(st, fake), false)

		-- A conditional keyword: active, without a name.
		fake:clear()
		fake:add("fixture_conditional_electrocuted", 0)
		fake:set_condition("fixture_conditional_electrocuted", true)
		fake:update(0.02)
		engine:poll(st, fake)
		t.same(engine:active(st), { "electrocuted" })
		t.eq(st.name[i], false)

		-- Weapon Malfunction on the breeds it jams only.
		fake:add("minion_weapon_malfunction", 0)
		fake:update(0.03)
		engine:poll(st, fake)
		t.same(engine:active(st), { "electrocuted", "weapon_malfunction" })
		t.eq(st.name[engine.index.weapon_malfunction], "minion_weapon_malfunction")

		local executor = engine:state(engine.BREEDS.executor)

		engine:poll(executor, fake)
		t.same(engine:active(executor), { "electrocuted" })

		-- Without the raw fields the getters answer the same.
		local hidden = engine:fake({ hide_fields = true })
		local other = engine:state(engine.BREEDS.gunner)

		hidden:add("fixture_conditional_electrocuted", 0)
		hidden:set_condition("fixture_conditional_electrocuted", true)
		hidden:add("minion_weapon_malfunction", 0)
		hidden:add("bleed", 0, 2)
		hidden:update(0.03)
		engine:poll(other, hidden)
		t.same(engine:active(other), { "bleed", "electrocuted", "weapon_malfunction" })
		t.ok(hidden.calls.buffs > 0 and hidden.calls.has_any_keyword > 0)
	end },

	{ "relevance by breed: Brittleness on armoured enemies, Weapon Malfunction on the listed ones", function(t)
		local engine = new_engine(t)
		local BREEDS = engine.BREEDS
		local Status = engine.Status
		local fake = engine:fake()

		fake:add("rending_debuff", 0, 4)
		fake:add("minion_weapon_malfunction", 0)
		fake:add("bleed", 0)
		fake:update(0.01)

		local expected = {
			executor = { "bleed", "brittleness" },
			gunner = { "bleed", "brittleness", "weapon_malfunction" },
			poxwalker = { "bleed" },
			crusher = { "bleed", "brittleness" },
			plague_ogryn = { "bleed", "brittleness" },
		}

		for key, ids in pairs(expected) do
			local st = engine:state(BREEDS[key])

			engine:poll(st, fake)
			t.same(engine:active(st), ids, key)
			t.ok(st.relevance == engine:state(BREEDS[key]).relevance, key .. ": one relevance array per breed")
		end

		local none = engine:state(false)

		engine:poll(none, fake)
		t.eq(none.n, 0, "a state without a breed applies to nothing")
		t.ok(none.relevance == Status.reset_state(engine:state(), nil, 0).relevance)
	end },

	{ "categories and settings: combos, ANY filled in place, one resolution per key", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local any = Status.ANY
		local fake = engine:fake()
		local st = engine:state()

		fake:add("bleed", 0, 2)
		fake:add("rending_debuff", 0, 2)
		engine:poll(st, fake, 2)
		t.same(engine:active(st), { "bleed" })
		engine:poll(st, fake, 1)
		t.same(engine:active(st), { "brittleness" })
		engine:poll(st, fake, 3)
		t.same(engine:active(st), { "bleed", "brittleness" })

		for _, id in ipairs(toggles(engine)) do
			engine:set(id, false)
		end

		engine:refresh()
		t.same(any, { [0] = false, false, false, false })
		engine:set("bleed", true)
		engine:refresh()
		t.same(any, { [0] = false, false, true, true })
		t.ok(Status.ANY == any)
		engine.full_debug = true
		engine:refresh()
		t.same(any, { [0] = false, true, true, true }, "full debug shows every indicator")

		-- Two callers with the same key resolve once; a new revision or flag resolves again.
		local counters = Status.counters
		local before = counters.resolves

		Status.refresh(100, false)
		Status.refresh(100, false)
		t.eq(counters.resolves, before + 1)
		Status.refresh(100, true)
		Status.refresh(101, true)
		Status.refresh(101, true)
		t.eq(counters.resolves, before + 3)

		-- A slider drag resolves every frame without allocating.
		for k = 1, 10 do
			Status.refresh(200 + k, false)
		end

		t.eq(allocated(function()
			for k = 1, 200 do
				Status.refresh(300 + k, k % 2 == 0)
			end
		end), 0, "KB allocated by 200 resolutions")
	end },

	{ "a poll reads the buff list once and the raw fields, and getters only where a field is missing (UT-11)", function(t)
		local engine = new_engine(t)
		local fake = engine:fake()
		local st = engine:state(engine.BREEDS.gunner)
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local names = { "bleed", "taunted", "rending_debuff", "shock_effect", "minion_weapon_malfunction", "holy",
			"increase_damage_taken", "fixture_proc_buff", banner }

		for _, name in ipairs(names) do
			fake:add(name, 0, 2)
		end

		-- The Icon of Purity's switch reads the buff's raw template data and context.
		fake:set_context(banner, "source_unit", "banner_near")
		fake:update(0.01)

		local real, reads = fake._buffs, 0

		fake._buffs = setmetatable({}, { __index = function(_, k)
			reads = reads + 1

			return real[k]
		end })
		fake:reset_calls()
		engine:poll(st, fake)
		t.eq(reads, #real + 1, "each buff once and the end of the list")
		t.same(fake.calls, {}, "no getter")
		-- The counters, added once per poll.
		local counters = engine.Status.counters

		t.eq(counters.polls, 1)
		t.eq(counters.buffs_scanned, #real)
		t.eq(counters.fallbacks, 0)
		t.same(engine:active(st), { "bleed", "sanctification", "brittleness", "damage_taken", "electrocuted",
			"weapon_malfunction" })

		-- Time (s) reads the timed sources' progress and duration() (the timer model's): Brittleness's
		-- rending_debuff and Bleed's (increment 14 gave it Time (s)), not Increased damage taken's, which
		-- has none. Both are a Buff and an IntervalBuff without duration_func, inverse_duration_progress
		-- or duration_per_stack, so the raw fields give what the game's methods would (read_time): still
		-- no getter. A proc buff, whose class overrides duration_progress, another class and such a
		-- template are read through the methods (UT-12's test of where the fields are not what the
		-- methods return); so is a buff without the fields (below).
		engine:set("brittleness_indicator_display", "time")
		engine:set("bleed_display", "time")
		engine:set("damage_taken_display", "time")
		fake:reset_calls()
		engine:poll(st, fake)
		t.same(fake.calls, {}, "no getter in Time (s) either")
		t.ok(type(st.time[engine.index.brittleness]) == "number" and type(st.time[engine.index.bleed]) == "number",
			"both timed")

		-- Without the raw buff fields, the getters.
		local methods = engine:fake({ variant = "methods_only" })

		for _, name in ipairs(names) do
			methods:add(name, 0, 2)
		end

		methods:set_context(banner, "source_unit", "banner_near")
		methods:update(0.01)
		methods:reset_calls()

		local methods_st = engine:state(engine.BREEDS.gunner)

		engine:poll(methods_st, methods)
		t.eq(methods.calls["buff:template_name"], #methods._buffs, "one per buff")
		t.eq(methods.calls["buff:stack_count"], 5, "bleed, holy, rending_debuff, increase_damage_taken and the banner")
		t.eq(methods.calls["buff:template_data"], 1, "the banner's switch")
		t.eq(methods.calls["buff:template_context"], 1, "the banner's switch")
		t.eq(methods_st.percent[engine.index.damage_taken], st.percent[engine.index.damage_taken])
		-- Time (s) without the fields: the methods, for the two timed sources, and Brittleness's window
		-- as from the fields. (Bleed's drain, without _start_time and _next_interval_t, is the estimate:
		-- UT-16.)
		t.eq(methods.calls["buff:duration_progress"], 2, "rending_debuff and bleed")
		t.eq(methods.calls["buff:duration"], 2, "rending_debuff and bleed")
		t.eq(methods_st.time[engine.index.brittleness], st.time[engine.index.brittleness])
		-- Every getter read in place of a raw field is a fallback.
		t.eq(counters.polls, 3)
		t.eq(counters.buffs_scanned, 2 * #real + #methods._buffs)
		t.eq(counters.fallbacks, methods.calls["buff:template_name"] + methods.calls["buff:template"] +
			methods.calls["buff:stack_count"] + methods.calls["buff:template_data"] + methods.calls["buff:template_context"])

		-- With Sanctification's toggle off, holy is a buff nothing reads.
		engine:set("sanctification", false)
		methods:reset_calls()
		engine:poll(methods_st, methods)
		t.eq(methods.calls["buff:stack_count"], 4, "bleed, rending_debuff, increase_damage_taken and the banner")
		t.same(engine:active(methods_st),
			{ "bleed", "brittleness", "damage_taken", "electrocuted", "weapon_malfunction" })
	end },

	{ "raw fields only, getters only and hidden extension fields give the same states (UT-11)", function(t)
		local engine = new_engine(t)
		local Ref = support(t, "timer_reference")
		local Scenarios = scenarios_of(t)
		local names = engine.fixture.names
		local variants = { {}, { variant = "raw_only" }, { variant = "methods_only" }, { hide_fields = true } }
		local fakes, states = {}, {}
		local rnd = Scenarios.lcg(4242)
		local modes = { "brittleness_indicator_display", "skullcrusher_display", "chordclaw_bleed_display",
			"phosphor_burn_display", "empyric_shock_display" }

		for k, options in ipairs(variants) do
			fakes[k] = engine:fake(options)
			states[k] = engine:state(engine.BREEDS.gunner)
		end

		engine:set("stagger", true)

		-- A host's drain in Time (s) reads _start_time and _next_interval_t, which have no getter: the
		-- getters only buffs show its estimate (the timer model's fallback), p x D + n x I, marked "~",
		-- which the reference model reads from the raw buffs' fields; every other value is the same.
		local drains = {}

		for _, id in ipairs({ "chordclaw_bleed", "phosphor_burn", "sanctification" }) do
			drains[engine.index[id]] = engine.Status.REGISTRY[engine.index[id]].sources[1][1]
		end

		local estimates = 0

		for step = 1, 1500 do
			local now = step / 60
			local name = names[1 + rnd(#names)]
			local roll = rnd(10)

			engine.env.t = now

			for k = 1, #fakes do
				local fake = fakes[k]

				if roll < 4 then
					fake:add(name, now, 1 + step % 3)
				elseif roll < 6 then
					fake:remove(name)
				elseif roll == 6 then
					fake:set_condition("fixture_conditional_electrocuted", step % 2 == 0)
				elseif roll == 7 then
					-- The Icon of Purity's tier, read through each variant's fields or getters.
					fake:set_context("dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "source_unit",
						step % 3 == 0 and "banner_far" or "banner_near")
				end

				fake:update(now)
			end

			if step % 50 == 0 then
				engine:set(modes[1 + rnd(#modes)], rnd(2) == 0 and "time" or "stacks")
			end

			engine.stagger_active, engine.stagger_left = step % 7 < 3, step % 5 * 0.3

			for k = 1, #fakes do
				engine:poll(states[k], fakes[k])
			end

			for k = 2, #fakes do
				local problem = states_differ(states[k], states[1], k == 3 and drains or nil)

				if problem then
					t.fail(string.format("step %d, variant %d: %s", step, k, problem))
				end
			end

			for k = 1, states[1].n do
				local i = states[1].list[k]
				local name = drains[i]
				local exact, estimate = states[1].time[i], states[3].time[i]

				if not name then
					-- Not a drain.
				elseif exact then
					local r = Ref.read(fakes[1]:instance(name), now)

					r.start = nil
					t.eq(estimate, Ref.encode(Ref.source(Ref.facts(engine.fixture.templates[name]), r, "host")),
						"step " .. step .. ": " .. name .. "'s estimate")
					t.ok(exact > 0 and estimate < 0, "step " .. step .. ": " .. name)
					estimates = estimates + 1
				else
					t.eq(estimate, exact, "step " .. step .. ": " .. name)
				end
			end
		end

		t.ok(states[1].sig_n > 0)
		t.ok(estimates > 100, "polls with a drain's estimate: " .. estimates)
	end },

	{ "a poll allocates nothing, and keeps no buff or extension (UT-11)", function(t)
		-- Every entry with Time (s) in it, on a host (the timer model): the drains read the gameplay
		-- clock, which moves, Sanctification pauses now and then, the windows count down; then the
		-- drains' estimates without a clock. The text caches are warmed over the seconds and estimates
		-- a poll can show (1 to 60, ~1 to ~60) first: a text is made the first time its value shows.
		local timed = { chordclaw_bleed_display = "time", phosphor_burn_display = "time", sanctification_display = "time",
			brittleness_indicator_display = "time", skullcrusher_display = "time", thunderstrike_display = "time",
			empyric_shock_display = "time", stagger = true }
		local engine = new_engine(t, { settings = timed })
		local Status, Layout = engine.Status, engine.env:load("Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua")
		local fake = engine:fake({ expire = false })
		local st = engine:state(engine.BREEDS.gunner)
		local entries, slots = {}, {}

		for _, name in ipairs({ "bleed", "bleed_long", "flamer_assault", "warp_fire", "rending_debuff", "increase_damage_taken",
			"adamant_drone_enemy_debuff", "psyker_heavy_swings_shock_improved",
			"psyker_protectorate_spread_chain_lightning_interval_improved", "adamant_whistle_electrocution",
			"dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "increase_damage_received_while_staggered",
			"shock_effect", "minion_weapon_malfunction", "taunted", "holy", "phosphor_burn",
			"increase_impact_received_while_staggered", "psyker_force_staff_quick_attack_debuff" }) do
			fake:add(name, 0, 2)
		end

		local warm = engine:state(engine.BREEDS.gunner)

		engine:refresh()

		for _, id in ipairs({ "chordclaw_bleed", "phosphor_burn", "sanctification", "brittleness", "skullcrusher",
			"thunderstrike", "empyric_shock", "stagger" }) do
			local i = engine.index[id]

			for v = 1, 60 do
				for _, value in ipairs({ v, -v }) do
					warm.time[i] = value
					Status.present(warm, i)
				end
			end
		end

		-- The Icon of Purity near: each poll calls its switch.
		fake:set_context("dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "source_unit", "banner_near")
		fake:update(0.01)
		engine.stagger_active, engine.stagger_left = true, 2.5

		-- The buffs change through their fields, as the game writes them (the fake's helpers allocate).
		local bleed, rending, long = fake:instance("bleed"), fake:instance("rending_debuff"), fake:instance("bleed_long")
		local holy, skull = fake:instance("holy"), fake:instance("increase_damage_received_while_staggered")

		local function set_stacks(buff, stacks)
			buff.__d.stacks, buff._template_context.stack_count = stacks, stacks
		end

		local function run(polls)
			for k = 1, polls do
				local progress = 1 - (k % 100) / 100
				local paused = k % 50 < 10

				set_stacks(bleed, 1 + k % 8)
				set_stacks(rending, 1 + k % 5)
				set_stacks(holy, 1 + k % 20)
				long.__d.progress, long._duration_progress = progress, progress
				skull.__d.progress, skull._duration_progress = progress, progress
				holy.__d.infinite, holy._infinite_duration_enabled = paused, paused
				-- The gameplay clock runs from the buffs' start at 0 past their windows' ends and back.
				engine.env.t = k % 250 / 10
				engine.stagger_left = 3 - (k % 30) / 10
				engine:poll(st, fake)

				if st.dirty then
					local placed = Layout.pack_overhead(st.list, st.n, Status.IS_DOT, entries, slots)

					for p = 1, placed do
						Status.present(st, entries[p])
					end

					Status.mark_shown(st)
				end
			end
		end

		run(1000)
		t.eq(allocated(function()
			run(1000)
		end), 0, "KB allocated by 1,000 polls")

		-- The last poll: every timed entry with a time, exact on a host; Sanctification paused (? on
		-- poll 1000 % 50 < 10).
		for _, id in ipairs({ "chordclaw_bleed", "phosphor_burn", "brittleness", "skullcrusher", "thunderstrike",
			"empyric_shock" }) do
			t.ok(type(st.time[engine.index[id]]) == "number" and st.time[engine.index[id]] > 0, id .. "'s Time (s)")
		end

		t.eq(st.time[engine.index.sanctification], true, "Sanctification paused")

		-- Without the clock, a host's drains are their estimates ("~").
		Status.set_clock(nil)
		run(100)
		t.eq(allocated(function()
			run(1000)
		end), 0, "KB allocated by 1,000 polls of estimates")
		t.ok(st.time[engine.index.chordclaw_bleed] < 0, "Chordclaw Bleed's estimate")
		t.ok(st.time[engine.index.phosphor_burn] < 0, "Phosphor Burn's estimate")

		-- A client's rules (Status.set_peer): Skullcrusher below and at its silent point, Brittleness's
		-- minimum with rending_debuff_medium's estimate, the drains' estimates, and their windows over, where
		-- Phosphor Burn's time turns to "?" and back. Chordclaw Bleed loses and gains stacks
		-- with a hit in between, so a removal ends its hits and a stack its wait.
		local classes = { exact = 0, estimate = 0, unknown = 0 }

		fake:add("rending_debuff_medium", 0)

		local medium = fake:instance("rending_debuff_medium")
		local cycled = { long, skull, fake:instance("phosphor_burn") }
		local stab = { damage_profile = engine.damage_profiles.chordclaw_stab_bleed, damage = 50,
			attack_result = "damaged", attack_type = "melee" }
		local removals = 0

		Status.set_clock(function()
			return engine.env.t
		end)
		Status.set_peer("client")

		local function run_client(polls)
			for k = 1, polls do
				local progress = 1 - (k % 100) / 60

				progress = progress > 0 and progress or 0
				set_stacks(bleed, 1 + k % 8)
				set_stacks(rending, 1 + k % 5)
				set_stacks(skull, 6 + k % 4)
				set_stacks(holy, 1 + k % 20)

				for c = 1, 3 do
					local buff = cycled[c]

					buff.__d.progress, buff._duration_progress = progress, progress
				end

				medium.__d.progress, medium._duration_progress = progress * 0.5, progress * 0.5
				engine.env.t = k / 10
				set_stacks(long, 16 + k % 3)
				engine.Renewals.note(st, stab, k / 10 - 0.05)
				engine:poll(st, fake)
				removals = removals + (st.hit_wait[engine.Renewals.SLOT.bleed_long] and 1 or 0)

				if st.time[engine.index.phosphor_burn] == true then
					classes.unknown = classes.unknown + 1
				end

				if st.time[engine.index.chordclaw_bleed] < 0 then
					classes.estimate = classes.estimate + 1
				end

				if st.time[engine.index.skullcrusher] ~= true then
					classes.exact = classes.exact + 1
				end

				if st.dirty then
					local placed = Layout.pack_overhead(st.list, st.n, Status.IS_DOT, entries, slots)

					for p = 1, placed do
						Status.present(st, entries[p])
					end

					Status.mark_shown(st)
				end
			end
		end

		run_client(300)
		t.eq(allocated(function()
			run_client(1000)
		end), 0, "KB allocated by 1,000 polls of a client")
		t.ok(classes.exact > 100 and classes.estimate > 100 and classes.unknown > 100, string.format("Skullcrusher " ..
			"exact %d times; Chordclaw Bleed estimated %d, Phosphor Burn unknown %d", classes.exact, classes.estimate,
			classes.unknown))
		t.ok(removals > 300, "polls in a removal's wait: " .. removals)

		-- The same polls with a hot-join mark at 0 s (copies started up to 2 s count as the join's):
		-- Chordclaw Bleed's copy started after it, the others with it, so every read compares its start.
		long._start_time = 5
		Status.set_join_anchor(0)
		run_client(100)

		local estimates = classes.estimate

		t.eq(allocated(function()
			run_client(1000)
		end), 0, "KB allocated by 1,000 polls of a client with a hot-join mark")
		t.eq(st.time[engine.index.skullcrusher], true, "Skullcrusher's copy came with the join")
		t.ok(classes.estimate > estimates + 100, "Chordclaw Bleed's copy, started after the mark, estimated " ..
			classes.estimate - estimates .. " times")
		Status.set_join_anchor(false)
		long._start_time = 0
		Status.set_peer(nil)

		local weak = setmetatable({}, { __mode = "k" })
		local kept = engine:state(engine.BREEDS.gunner)

		engine.stagger_active = false

		local function poll_and_drop()
			local other = engine:fake()

			other:add("bleed", 0, 3)
			other:add("shock_effect", 0)
			other:add("bleed_long", 0)
			other:update(0.01)
			engine:poll(kept, other)
			weak[other] = true

			for i = 1, #other._buffs do
				weak[other._buffs[i]] = true
			end
		end

		poll_and_drop()
		collectgarbage("collect")
		collectgarbage("collect")
		t.eq(kept.n, 3)
		t.eq(next(weak), nil, "a buff or the extension survived")
	end },

	{ "the field check: a raw field missing is read through its getter, with one log line per field (UT-16)", function(t)
		local settings = { chordclaw_bleed_display = "time", stagger = true }
		local engine, reference = new_engine(t, { settings = settings }), new_engine(t, { settings = settings })
		local Ref = support(t, "timer_reference")
		local chordclaw = engine.index.chordclaw_bleed
		local hidden = engine:fake({ hide_fields = true, variant = "methods_only" })
		local fake = reference:fake()
		local st, reference_st = engine:state(engine.BREEDS.gunner), reference:state(engine.BREEDS.gunner)

		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"

		for _, name in ipairs({ "bleed", "bleed_long", "rending_debuff", "shock_effect", "minion_weapon_malfunction",
			banner }) do
			hidden:add(name, 0, 2)
			fake:add(name, 0, 2)
		end

		-- The Icon of Purity's switch through template_data() and template_context().
		hidden:set_context(banner, "source_unit", "banner_near")
		fake:set_context(banner, "source_unit", "banner_near")

		for k = 1, 30 do
			engine:at(k / 10, hidden)
			reference:at(k / 10, fake)
			engine.stagger_active, reference.stagger_active = k % 3 == 0, k % 3 == 0
			engine:poll(st, hidden)
			reference:poll(reference_st, fake)
			-- Each engine stamps its states with its own version.
			reference_st.version = st.version
			t.eq(states_differ(st, reference_st, { [chordclaw] = true }), nil, "poll " .. k)

			-- Chordclaw Bleed's drain without _start_time and _next_interval_t (no getter has them): the
			-- estimate, which the reference model reads from the other buff.
			local r = Ref.read(fake:instance("bleed_long"), k / 10)

			r.start = nil
			t.eq(st.time[chordclaw], Ref.encode(Ref.source(Ref.facts(engine.fixture.templates.bleed_long), r, "host")),
				"poll " .. k .. ": the estimate")
			t.ok(reference_st.time[chordclaw] > 0 and st.time[chordclaw] < 0, "poll " .. k)
		end

		t.ok(st.n >= 4, "indicators shown: " .. st.n)
		t.same(engine.logs, {
			"Healthbars: the buff extension has no _buffs field; the status indicators call buffs() instead",
			"Healthbars: the buff extension has no _keywords field; the status indicators call has_any_keyword() instead",
			"Healthbars: the buff has no _template_name field; the status indicators call template_name() instead",
			"Healthbars: the buff has no _template field; the status indicators call template() instead",
			"Healthbars: the buff has no _template_context.stack_count field; the status indicators call stack_count() " ..
				"instead",
			"Healthbars: the buff has no _template_data field; the status indicators call template_data() instead",
			"Healthbars: the buff has no _template_context field; the status indicators call template_context() instead",
			"Healthbars: the buff has no _start_time or _next_interval_t; Time (s) of the DoT indicators shows an " ..
				"estimate",
		})
		t.same(reference.logs, {})
		t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = false,
			keywords_off = false, switch_off = false, duration_fallback = false, ticks_off = true, peer_unknown = false })
		t.eq(st.percent[engine.index.damage_taken], (1.30 - 1) * 100, "the switch's second value")

		-- The counters, added once per poll: the getter reads are counted as fallbacks.
		t.eq(engine.Status.counters.polls, 30)
		t.eq(reference.Status.counters.polls, 30)
		t.ok(engine.Status.counters.buffs_scanned > 30, "buffs scanned: " .. engine.Status.counters.buffs_scanned)
		t.eq(engine.Status.counters.buffs_scanned, reference.Status.counters.buffs_scanned)

		t.ok(engine.Status.counters.fallbacks >= 30 * 8, "fallbacks: " .. engine.Status.counters.fallbacks)
		t.eq(reference.Status.counters.fallbacks, 0)
	end },

	{ "the field check: a field missing with its getter turns off only what reads it, and the poll commits (UT-16)", function(t)
		local function setup(settings)
			local engine = new_engine(t, { settings = settings or { stagger = true } })

			return engine, engine:fake(), engine:state(engine.BREEDS.gunner)
		end

		local function break_buff(buff, field, getter)
			buff[field], buff[getter] = nil, false
		end

		-- A buff without its name: every buff indicator is off with one log line. Stagger, shown
		-- before, stays right through the failed check, and goes when it ends in that same poll.
		local engine, fake, st = setup()

		engine.stagger_active = true
		engine:poll(st, fake)
		t.same(engine:active(st), { "stagger" })
		fake:add("bleed", 0, 3)
		fake:add("shock_effect", 0)
		fake:update(0.1)
		break_buff(fake._buffs[1], "_template_name", "template_name")
		t.eq(engine:poll(st, fake), true)
		t.same(engine:active(st), { "stagger", "electrocuted" }, "the keywords still work")
		t.same(engine.logs, { "Healthbars: the buff has neither _template_name nor template_name(); the DoT and debuff " ..
			"indicators that read buffs are off" })
		t.eq(engine.Status.field_check().buffs_off, true)
		t.eq(engine.Status.field_check().keywords_off, false)
		t.eq(engine.Status.ANY[2], false, "no DoT left to show")
		engine.stagger_active = false
		fake:remove("shock_effect")
		engine:poll(st, fake)
		t.eq(st.n, 0, "nothing stays shown")
		t.eq(#engine.logs, 1, "one line")

		-- The same with the check failing in the poll that ends Stagger.
		engine, fake, st = setup()
		engine.stagger_active = true
		engine:poll(st, fake)
		engine.stagger_active = false
		fake:add("bleed", 0, 3)
		fake:update(0.1)
		break_buff(fake._buffs[1], "_template", "template")
		t.eq(engine:poll(st, fake), true)
		t.eq(st.n, 0)
		t.eq(engine.Status.field_check().buffs_off, true)

		-- A buff without its stack count (its context missing, so the switch reads it through the getter).
		engine, fake, st = setup()
		fake:add("bleed", 0, 3)
		fake._buffs[1]._template_context = nil
		fake._buffs[1].stack_count = false
		engine:poll(st, fake)
		t.eq(st.n, 0)
		t.eq(engine.Status.field_check().buffs_off, true)
		t.same(engine.logs, {
			"Healthbars: the buff has neither _template_context.stack_count nor stack_count(); the DoT and debuff " ..
				"indicators that read buffs are off",
			"Healthbars: the buff has no _template_context field; the status indicators call template_context() instead",
		})

		-- A buff without its template data, or without its context, and their getters: a switch source
		-- counts its first value, the Icon of Purity x1.15 also near its banner; nothing else is off.
		local banner = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
		local SWITCH_OFF_TEXT = "a buff whose value switches counts its first value (the Icon of Purity x1.15)"

		for _, case in ipairs({
			{ "_template_data", "template_data", {
				"Healthbars: the buff has neither _template_data nor template_data(); " .. SWITCH_OFF_TEXT } },
			{ "_template_context", "template_context", {
				"Healthbars: the buff has no _template_context.stack_count field; the status indicators call " ..
					"stack_count() instead",
				"Healthbars: the buff has neither _template_context nor template_context(); " .. SWITCH_OFF_TEXT } },
		}) do
			engine, fake, st = setup()
			fake:add(banner, 0)
			fake:add("bleed", 0, 3)
			fake:set_context(banner, "source_unit", "banner_near")
			fake:update(0.1)
			break_buff(fake._buffs[1], case[1], case[2])
			engine:poll(st, fake)
			t.same(engine.logs, case[3], case[1])
			t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = false,
				keywords_off = false, switch_off = true, duration_fallback = false, ticks_off = false,
				peer_unknown = false }, case[1])
			t.same(engine:active(st), { "bleed", "damage_taken" }, case[1])
			t.eq(string.format("%.17g", st.percent[engine.index.damage_taken]), "14.999999999999991", case[1])
			t.eq(engine:present(st, "damage_taken").text, "15%", case[1])
			-- It stays at its first value in later polls, through refreshes too.
			fake:add(banner, 0)
			engine:set("damage_taken_display", "icon_text")
			engine:poll(st, fake)
			t.eq(engine:present(st, "damage_taken").text, "15%", case[1])
			t.eq(#engine.logs, #case[3], case[1])
		end

		-- An extension without a buff list: the buff indicators are off, the keywords still work.
		engine, fake, st = setup()
		fake:add("bleed", 0, 3)
		fake:add("shock_effect", 0)
		fake:update(0.1)
		fake._buffs, fake.buffs = nil, false
		engine:poll(st, fake)
		t.same(engine:active(st), { "electrocuted" })
		t.same(engine.logs, { "Healthbars: the buff extension has neither _buffs nor buffs(); the DoT and debuff " ..
			"indicators that read buffs are off" })

		-- An extension without keywords, at a first poll without buffs: no error, the keyword
		-- indicators are off and the buff indicators stay.
		engine, fake, st = setup()
		fake._keywords, fake.has_any_keyword = nil, false
		engine:poll(st, fake)
		t.same(engine.logs, { "Healthbars: the buff extension has neither _keywords nor has_any_keyword(); the keyword " ..
			"indicators (Electrocuted, Weapon Malfunction) are off" })
		fake:add("bleed", 0, 3)
		fake:add("shock_effect", 0)
		fake:update(0.1)
		engine:poll(st, fake)
		t.same(engine:active(st), { "bleed" })
		t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = false,
			keywords_off = true, switch_off = false, duration_fallback = false, ticks_off = false, peer_unknown = false })

		-- Without the _keywords field only, at a first poll without buffs: the getter, nothing off.
		engine, fake, st = setup()
		fake._keywords = nil
		engine:poll(st, fake)
		fake:add("bleed", 0, 3)
		fake:add("shock_effect", 0)
		fake:update(0.1)
		engine:poll(st, fake)
		t.same(engine:active(st), { "bleed", "electrocuted" })
		t.eq(#engine.logs, 1)
		t.eq(engine.Status.field_check().keywords_off, false)

		-- A buff without duration progress: Time (s) of buff sources shows nothing, the stacks stay,
		-- and Stagger's time (not a buff) too.
		engine, fake, st = setup({ stagger = true, chordclaw_bleed_display = "time", skullcrusher_display = "time" })
		engine.stagger_active, engine.stagger_left = true, 1.5
		fake:add("bleed_long", 0, 4)
		fake:add("increase_damage_received_while_staggered", 0, 2)
		fake:update(1)
		break_buff(fake._buffs[1], "_duration_progress", "duration_progress")
		engine:poll(st, fake)
		t.same(engine:active(st), { "chordclaw_bleed", "stagger", "skullcrusher" })
		t.eq(engine:present(st, "chordclaw_bleed").text, "")
		t.eq(engine:present(st, "skullcrusher").text, "")
		t.eq(engine:present(st, "stagger").text, "2")
		t.eq(st.stacks[engine.index.chordclaw_bleed], 4)
		t.same(engine.logs, { "Healthbars: the buff has neither duration_progress() nor _duration_progress; Time (s) of " ..
			"the DoT and debuff indicators that read buffs shows nothing" })
		t.same(engine.Status.field_check(), { extension = true, buff = true, buffs_off = false, progress_off = true,
			keywords_off = false, switch_off = false, duration_fallback = false, ticks_off = false, peer_unknown = false })

		-- The check runs once per load: a later extension is not checked again.
		local calls = engine.Status.counters.resolves

		engine:poll(st, engine:fake())
		t.eq(engine.Status.counters.resolves, calls)
	end },

	{ "the shown baseline: unchanged polls leave the slots, a countdown changes them once a second (UT-11)", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		t.eq(support(t, "status_mutants").shown_check(t), nil)

		fake:add("bleed", 0, 3)
		fake:add("rending_debuff", 0, 3)
		engine:poll(st, fake)
		Status.mark_shown(st)

		for _ = 1, 300 do
			engine:poll(st, fake)
			t.eq(st.dirty, false)
		end

		-- Chordclaw Bleed's 9.5 s in Time (s), polled every 0.1 s: a new text about once a second. With
		-- the game's timing (`game`) it drains: 18 stacks, a new text about once a second through its tail
		-- too, the 17 more ticks of 0.375 s after its window (the timer model), where 26.10.24 showed none.
		local function writes(mode, game, stacks, frames)
			local counted = engine:fake({ timing = game and "game" or nil })
			local state = engine:state()
			local count, changed = 0, 0

			engine:set("chordclaw_bleed_display", mode)
			engine:at(0)
			counted:add("bleed_long", 0, stacks)

			for frame = 1, frames do
				engine:at(frame / 60, counted)

				if frame % 6 == 0 then
					changed = changed + (engine:poll(state, counted) and 1 or 0)

					if state.dirty then
						count = count + 1
						Status.mark_shown(state)
					end
				end
			end

			return count, changed
		end

		local countdown, changed = writes("time", false, 2, 660)

		t.ok(countdown >= 10 and countdown <= 12, "writes in Time (s): " .. countdown)
		t.eq(changed, 2, "a visibility change as it appears and goes, none while it counts down")
		t.eq(writes("stacks", false, 2, 660), 2, "writes with a steady stack count: it appears and goes")

		-- 9.5 + 0.25 (the first tick after the window) + 17 x 0.375 = 16.125 s: a write a second and the
		-- one that removes it; in Stacks a write a stack, 18 and the removal.
		local drained, drain_changes = writes("time", true, 18, 1080)

		t.ok(drained >= 17 and drained <= 19, "writes in Time (s) through the drain: " .. drained)
		t.eq(drain_changes, 19, "visibility changes: one a stack and the removal, none for the time alone")
		t.eq(writes("stacks", true, 18, 1080), 19, "writes in Stacks: one a stack and the removal")

		-- On a client: Phosphor Burn's one stack in its copy's window, "~11", then at its end "~1", until its
		-- removal is overdue, "?": a write for each, and no visibility change, as its stack stays.
		engine = new_engine(t, { settings = { phosphor_burn_display = "time" } })
		Status = engine.Status

		local client, flips = engine:fake({ expire = false, is_server = false }), engine:state()
		local texts, visible = {}, 0

		client:add("phosphor_burn", 0)
		engine:at(10, client)
		t.eq(engine:poll(flips, client), true, "it appears")
		t.eq(engine:present(flips, "phosphor_burn").text, "~11")
		Status.mark_shown(flips)

		for k = 1, 20 do
			engine:at(19.6 + k / 10, client)
			visible = visible + (engine:poll(flips, client) and 1 or 0)

			if flips.dirty then
				texts[#texts + 1] = engine:present(flips, "phosphor_burn").text
				Status.mark_shown(flips)
			end
		end

		t.same(texts, { "~1", "?" }, "a write at each flip")
		t.eq(visible, 0, "no visibility change")
	end },

	{ "the signature: a clear keeps it, a stale one is reported gone, Status.step", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local fake = engine:fake({ expire = false })
		local st = engine:state()

		fake:add("bleed", 0, 2)
		t.eq(engine:poll(st, fake), true)
		Status.mark_shown(st)

		-- Categories off: the list empties, the signature stays; the same effects again are no
		-- visibility change, but the slots are written again.
		t.eq(Status.step(st, fake, "unit", 0), false)
		t.eq(st.n, 0)
		t.eq(st.sig_n, 1)
		t.eq(st.dirty, true)
		Status.mark_shown(st)
		t.eq(Status.step(st, fake, "unit", 3), false)
		t.eq(st.n, 1)
		t.eq(st.dirty, true)
		Status.mark_shown(st)

		-- No buff extension: the last result stays.
		fake:clear()
		t.eq(Status.step(st, nil, "unit", 3), false)
		t.eq(st.n, 1)

		-- Every toggle off with an indicator in the signature: the next poll reports it gone.
		fake:add("bleed", 0, 2)
		engine:poll(st, fake)

		for _, id in ipairs(toggles(engine)) do
			engine:set(id, false)
		end

		engine:refresh()
		t.eq(Status.ANY[3], false)
		t.eq(engine:poll(st, fake), true)
		t.eq(st.sig_n, 0)
		t.eq(engine:poll(st, fake), false)
	end },

	{ "an enemy with nothing on it: the short path through each of its guards, and every planted defect caught (D2)",
		function(t)
		local Mutants = support(t, "status_mutants")

		t.eq(Mutants.quiet_check(t), nil)
		t.ok(#Mutants.QUIET >= 13)

		for _, mutant in ipairs(Mutants.QUIET) do
			t.ok(mutant.check(t, Mutants.sources(t, mutant)), "survived: " .. mutant.name)
		end
	end },

	-- Engine A's enemy carries nothing, so its polls take the short path; engine B's carries a buff no
	-- entry reads, with a keyword no keyword entry reads (taunted), so its polls run the scan and the
	-- entry loop to the same result. Two breeds, Stagger and two provider entries of the tests' (a
	-- DoT, and one for armoured breeds only) coming and going, settings that turn the keyword and
	-- provider entries on and off, every combo (0 through Status.step's clear), writers that mark what
	-- they wrote or not, and now and then a flag cleared without a write. Which path a poll took shows
	-- in its reads of keywords the enemy lacks: the full path's keyword entries index _keywords, the
	-- short path only calls next() on it, which reads no metamethod.
	{ "an enemy with nothing on it: its polls give the full path's states, results, provider calls and counters (D2)",
		function(t)
		local Scenarios = scenarios_of(t)
		local registry = {}

		for i, entry in ipairs(new_engine(t).Status.DEFAULT_REGISTRY) do
			registry[i] = entry
		end

		registry[#registry + 1] = { id = "stagger_dot", category = "dot", toggle = "stagger", rule = "provider",
			provider = "stagger", text = { _ = "none" }, color = { 255, 95, 152, 180 } }
		registry[#registry + 1] = { id = "stagger_armoured", category = "debuff", toggle = "stagger",
			relevance = "armoured", rule = "provider", provider = "stagger", text = { _ = "none" },
			color = { 255, 95, 152, 180 } }

		local a, b = new_engine(t, { registry = registry }), new_engine(t, { registry = registry })
		local fake_a, fake_b = a:fake(), b:fake({ expire = false })
		local breeds = { a.BREEDS.gunner, a.BREEDS.poxwalker }
		local states_a, states_b = {}, {}
		local rnd = Scenarios.lcg(2219)
		local combo, shown, steps, changes = 3, 0, 0, 0

		fake_b:add("taunted", 0)
		fake_b:update(0.1)

		-- Reads of a keyword the enemy lacks, per engine.
		local misses = { 0, 0 }

		setmetatable(fake_a._keywords, { __index = function()
			misses[1] = misses[1] + 1
		end })
		setmetatable(fake_b._keywords, { __index = function()
			misses[2] = misses[2] + 1
		end })

		for k = 1, #breeds do
			states_a[k], states_b[k] = a:state(breeds[k]), b:state(breeds[k])
			-- Each engine stamps its states with its own version.
			states_b[k].version = states_a[k].version
		end

		for step = 1, 3000 do
			local roll = rnd(20)

			if roll == 0 then
				local id = ({ "electrocuted", "weapon_malfunction", "stagger" })[1 + rnd(3)]
				local value = rnd(2) == 0

				a:set(id, value)
				b:set(id, value)
			elseif roll == 1 then
				combo = rnd(4)
			end

			if rnd(3) == 0 then
				a.stagger_active = not a.stagger_active
			end

			a.stagger_left = rnd(4) > 0 and rnd(30) / 10 or nil
			b.stagger_active, b.stagger_left = a.stagger_active, a.stagger_left
			a:refresh()
			b:refresh()

			for k = 1, #breeds do
				local sa, sb = states_a[k], states_b[k]
				local where = string.format("step %d, %s, combo %d", step, breeds[k].name, combo)
				local ra = a.Status.step(sa, fake_a, "unit", combo)
				local rb = b.Status.step(sb, fake_b, "unit", combo)

				t.eq(ra, rb, where .. ": the result")
				t.eq(states_differ(sa, sb), nil, where .. ": the state")

				if rnd(2) == 0 then
					a.Status.mark_shown(sa)
					b.Status.mark_shown(sb)
				elseif rnd(25) == 0 then
					sa.dirty, sb.dirty = false, false
				end

				shown = shown + (sa.n > 0 and 1 or 0)
				changes = changes + (ra and 1 or 0)
				steps = steps + 1
			end

			t.eq(a.stagger_calls, b.stagger_calls, "step " .. step .. ": provider calls")
		end

		local ca, cb = a.Status.counters, b.Status.counters

		t.eq(ca.polls, cb.polls, "polls")
		t.eq(ca.fallbacks, cb.fallbacks, "fallbacks")
		t.eq(ca.buffs_scanned, 0, "A's polls scan no buff")
		t.eq(cb.buffs_scanned, cb.polls, "B's polls scan its one buff")
		t.eq(misses[1], 0, "A's polls read no keyword: all of them on the short path")
		t.ok(misses[2] > 0, "B's polls read keywords: the full path")
		t.ok(ca.polls > 3000 and shown > 1000 and changes > 300 and a.stagger_calls > 1500, string.format(
			"polls %d, states with an indicator %d of %d, changes %d, provider calls %d", ca.polls, shown, steps, changes,
			a.stagger_calls))

		-- The short path allocates nothing, Stagger coming and going with its commits and writes; with
		-- Electrocuted on, the full path would read the keywords.
		local st = states_a[1]

		a:set("electrocuted", true)
		a:refresh()
		t.eq(allocated(function()
			for k = 1, 1000 do
				a.stagger_active, a.stagger_left = k % 7 < 3, k % 5 * 0.3
				a.Status.step(st, fake_a, "unit", 3)
				a.Status.mark_shown(st)
			end
		end), 0, "KB allocated by 1,000 polls on the short path")
		t.eq(misses[1], 0, "no keyword read: all of them on the short path")
	end },

	{ "the cached texts equal tostring and string.format over their ranges (UT-15)", function(t)
		local engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", brittleness_indicator_display = "stacks" } })
		local Status = engine.Status
		local st = engine:state()

		local function text(id, field, value)
			local i = engine.index[id]

			st.n, st.list[1] = 1, i
			st[field][i] = value

			return engine:present(st, id).text
		end

		for v = 0, 124 do
			t.eq(text("bleed", "stacks", v), tostring(v))
		end

		-- Times (the timer model's encoding): exact seconds, rounded up; estimates of -value seconds with
		-- "~"; up to 60 s (a Phosphor Burn of Mortis' boons, about 53 s); never "0", as no time is.
		for k = 1, 6000 do
			local v = k / 100

			t.eq(text("chordclaw_bleed", "time", v), tostring(math.ceil(v)))
			t.eq(text("chordclaw_bleed", "time", -v), "~" .. tostring(math.ceil(v)))
		end

		t.eq(text("chordclaw_bleed", "time", 0.001), "1")
		t.eq(text("chordclaw_bleed", "time", -0.001), "~1")
		t.eq(text("chordclaw_bleed", "time", false), "")
		t.eq(text("chordclaw_bleed", "time", true), "?")

		for k = 0, 8452 * 8 do
			local v = k / 8

			t.eq(text("damage_taken", "percent", v), string.format("%d%%", math.floor(v + 0.5)))
		end

		for k = 1, 200 do
			local v = math.min(k * 0.5 / 2.5, 40)

			t.eq(text("brittleness", "stacks", v), string.format("%g", v))
		end

		t.eq(Status.counters.percent_formats, 0)
	end },

	{ "an estimate's ~ turned off and on: at once, for a DoT and a debuff, with and without the icon; ?, exact times and stacks stay; one write a change, no text made anew without one (UT-15)",
		function(t)
		local engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
			skullcrusher_display = "time", thunderstrike_display = "time", brittleness_indicator_display = "time" } })
		local Status = engine.Status
		local fake = engine:fake({ expire = false, is_server = false })
		local st = engine:state()
		-- Every entry's text with the "~", and without it where that differs.
		local ON = { bleed = "3", chordclaw_bleed = "~10", phosphor_burn = "?", skullcrusher = "~4", thunderstrike = "4",
			brittleness = "4" }
		local OFF = { chordclaw_bleed = "10", skullcrusher = "4" }

		t.eq(engine.env.settings.show_time_estimate_symbol, true, "on by default")

		-- A client's copies 1.2 s old: Chordclaw Bleed's 9.5 s and 4 x 0.375 s, an estimate as every DoT's;
		-- Skullcrusher at its maximum an estimate, Thunderstrike and Brittleness below theirs exact, 5 s
		-- each; Phosphor Burn's copy ran out at 0 s, unknown.
		fake:add("bleed", 0, 3)
		fake:add("bleed_long", 0, 4)
		fake:add("phosphor_burn", 0)
		fake:add("increase_damage_received_while_staggered", 0, 8)
		fake:add("increase_impact_received_while_staggered", 0, 3)
		fake:add("rending_debuff", 0, 2)
		engine:at(1.2, fake)
		fake:set_progress("phosphor_burn", 0, 0)
		engine:poll(st, fake)

		local function shown()
			local records = {}

			for id in pairs(ON) do
				records[id] = engine:present(st, id)
			end

			return records
		end

		-- The setting's text without a poll in between, both ways and without a saved value; nothing but
		-- the texts of the estimates differs (icon, colours, font size, alignment).
		for _, numbers_only in ipairs({ false, true }) do
			engine:set("dot_numbers_only", numbers_only)

			local expected = shown()

			for id, text in pairs(ON) do
				t.eq(expected[id].text, text, id)
			end

			for k, value in ipairs({ false, true, false, engine.UNSET, false, true }) do
				engine:set("show_time_estimate_symbol", value)

				for id, text in pairs(ON) do
					expected[id].text = value == false and OFF[id] or text
				end

				t.same(shown(), expected, "change " .. k .. ", numbers only " .. tostring(numbers_only))
			end
		end

		-- The shown baseline: a change makes the slots stale once, and is no visibility change; the same
		-- value again and further polls make nothing stale.
		Status.mark_shown(st)

		for _, value in ipairs({ false, true, false }) do
			engine:set("show_time_estimate_symbol", value)
			t.eq(engine:poll(st, fake), false, "no visibility change")
			t.eq(st.dirty, true, "the texts changed")
			Status.mark_shown(st)

			for _ = 1, 5 do
				engine:set("show_time_estimate_symbol", value)
				engine:poll(st, fake)
				t.eq(st.dirty, false, "nothing changed")
			end
		end

		-- Off: every time from 1 to 60 s as its number, an estimate's never "0".
		local i = engine.index.chordclaw_bleed

		for k = 1, 600 do
			st.time[i] = -k / 10
			t.eq(engine:present(st, "chordclaw_bleed").text, tostring(math.ceil(k / 10)))
		end

		st.time[i] = -0.001
		t.eq(engine:present(st, "chordclaw_bleed").text, "1")
		engine:poll(st, fake)

		-- A text is made once per choice: one planted in the cache stays through polls and other settings'
		-- changes, with a slider's every frame, and goes with the next change of this one.
		local cache = upvalue(upvalue(Status.mark_shown, "text_of"), "INT_TEXT")

		t.eq(cache[-10], "10", "the cached estimate")
		cache[-10] = "planted"

		for size = 10, 24 do
			engine:set("dot_text_font_size", size)
			engine:poll(st, fake)
			t.eq(engine:present(st, "chordclaw_bleed").text, "planted", "a text made anew")
		end

		engine:set("show_time_estimate_symbol", true)
		t.eq(engine:present(st, "chordclaw_bleed").text, "~10")
		engine:set("show_time_estimate_symbol", false)
		engine:poll(st, fake)
		t.eq(engine:present(st, "chordclaw_bleed").text, "10")

		-- Polls, the texts and resolutions allocate nothing with it off.
		Status.mark_shown(st)

		local revision = engine.revision

		t.eq(allocated(function()
			for k = 1, 1000 do
				Status.refresh(revision + k, false)
				Status.poll(st, fake, "unit", 3)
				Status.mark_shown(st)
			end
		end), 0, "KB allocated by 1,000 polls and resolutions")

		-- Saved as off before the load, as in every session after it was turned off.
		local saved = new_engine(t, { settings = { chordclaw_bleed_display = "time", skullcrusher_display = "time",
			show_time_estimate_symbol = false } })
		local first = saved:state()

		saved:at(1.2, fake)
		saved:poll(first, fake)
		t.eq(saved:present(first, "chordclaw_bleed").text, "10", "off from the load on")
		t.eq(saved:present(first, "skullcrusher").text, "4", "off from the load on")
	end },

	{ "the signature's percent guard prints like tostring over every reachable damage taken value", function(t)
		local engine = new_engine(t)
		local Status = engine.Status
		local values = damage_taken_values()

		t.eq(#values, 3386879)
		table.sort(values)

		local mismatches, formatted, outside = 0, 0, 0

		-- The guard's argument needs the percents below 1e4; the string caches' comment names the bound.
		for i = 1, #values do
			if not (values[i] == values[i] and values[i] < 8452) then
				outside = outside + 1
			end
		end

		t.eq(outside, 0, "values not finite or not below 8,452 %")
		t.ok(values[#values] > 8451, "the highest value: " .. values[#values])

		for i = 2, #values do
			for j = math.max(1, i - 3), i - 1 do
				local a, b = values[i], values[j]

				if Status.same_percent(a, b) ~= (tostring(a) == tostring(b)) then
					mismatches = mismatches + 1
				end

				if a ~= b and math.abs(a - b) <= 1e-9 then
					formatted = formatted + 1
				end
			end
		end

		t.eq(mismatches, 0)
		t.ok(formatted > 0, "pairs within the guard's band")
		t.eq(Status.same_percent(false, false), true)
		t.eq(Status.same_percent(false, 0.5), false)

		-- The engine's value for a composition is the one enumerated: the same operations in the same
		-- order.
		local fake = engine:fake({ expire = false })
		local st = engine:state()
		local rnd = scenarios_of(t).lcg(77)
		local adds = { "ogryn_recieve_damage_taken_increase_debuff", "increase_damage_taken",
			"broker_passive_toxin_infected_enemies_take_increased_damage_debuff",
			"hordes_buff_broker_flash_grenade_increase_damage_taken_effect", "cryptic_servo_skull_debuff",
			"hordes_buff_increase_next_hit_damage" }
		local caps = { 1, 8, 1, 6, 1, 1 }
		local multipliers = { "ogryn_taunt_increased_damage_taken_buff", "adamant_drone_enemy_debuff",
			"psyker_discharge_damage_debuff", "zealot_bled_enemies_take_more_damage_effect",
			"cryptic_overload_keystone_increase_damage_taken_debuff" }
		local factors = { 1.20, 1.15, 1.10, 1.15, 1.15 }

		for _ = 1, 400 do
			fake:clear()

			local add, total = 0, nil

			for k = 1, 6 do
				local stacks = rnd(caps[k] + 1)

				if stacks > 0 then
					fake:add(adds[k], 0, stacks)
					add = add + stacks * ({ 0.15, 0.10, 0.10, 2.00, 0.15, 2.50 })[k]
				end
			end

			total = 1 + add

			for k = 1, 5 do
				if rnd(2) == 1 then
					fake:add(multipliers[k], 0)
					total = total * factors[k]
				end
			end

			local tag = rnd(7)

			if tag > 0 then
				fake:add("veteran_improved_tag_debuff", 0, tag)
				total = total * math.pow(1 + 0.05, tag)
			end

			for _, name in ipairs({ "psyker_protectorate_spread_chain_lightning_interval_improved",
				"psyker_protectorate_spread_charged_chain_lightning_interval_improved", "psyker_heavy_swings_shock_improved",
				"adamant_whistle_electrocution" }) do
				if rnd(2) == 1 then
					fake:add(name, 0)
					total = total * 1.10
				end
			end

			local tier = rnd(3)

			if tier > 0 then
				fake:add("dauntless_ability_banner_vs_monsters_damage_taken_multiplier", 0)
				fake:set_context("dauntless_ability_banner_vs_monsters_damage_taken_multiplier", "source_unit",
					tier == 2 and "banner_near" or "banner_far")
				total = total * (tier == 2 and 1.30 or 1.15)
			end

			engine:poll(st, fake)

			local expected = (total - 1) * 100
			local i = engine.index.damage_taken

			t.eq(contains(engine:active(st), "damage_taken"), expected >= 0.01)

			if expected >= 0.01 then
				t.eq(st.percent[i], expected)
			end
		end

		-- Unchanged values never format.
		fake:clear()
		fake:add("adamant_drone_enemy_debuff", 0)
		fake:add("veteran_improved_tag_debuff", 0)
		fake:add("psyker_heavy_swings_shock_improved", 0)
		engine:poll(st, fake)

		local formats = Status.counters.percent_formats

		for _ = 1, 300 do
			engine:poll(st, fake)
		end

		t.eq(Status.counters.percent_formats, formats)
	end },

	{ "a reset state equals a new one, now and after the same polls and warnings, without allocating", function(t)
		local engine = new_engine(t, { settings = { stagger = true, brittleness_indicator_display = "time",
			expiry_warning = true, expiry_warning_seconds = 4 } })
		local Status = engine.Status
		local BREEDS = engine.BREEDS
		local names = engine.fixture.names
		local rnd = scenarios_of(t).lcg(9001)
		local fake = engine:fake()
		local warned = 0

		local function churn(states, steps, seed_time)
			for step = 1, steps do
				local now = seed_time + step / 30
				local name = names[1 + rnd(#names)]
				local roll = rnd(8)

				if roll < 3 then
					fake:add(name, now, 1 + rnd(3))
				elseif roll < 5 then
					fake:remove(name)
				end

				fake:update(now)
				engine.stagger_active, engine.stagger_left = roll == 7, roll * 0.25

				local combo = rnd(4)

				for k = 1, #states do
					Status.step(states[k], fake, "unit", combo)
					Status.warn_step(states[k], now)
					warned = warned + (states[k].warned and 1 or 0)

					if step % 3 == 0 then
						Status.mark_shown(states[k])
					end
				end

				if #states == 2 then
					local problem = states_differ(states[1], states[2])

					if problem then
						t.fail("step " .. step .. ": " .. problem)
					end
				end
			end
		end

		engine:refresh()

		local used = engine:state(BREEDS.executor, 0.25)

		churn({ used }, 400, 0)
		t.ok(states_differ(used, Status.new_state(BREEDS.gunner, 0.05)), "the history left something to reset")
		t.ok(warned > 20, "steps with a warning: " .. warned)
		-- A warning that is on, and the slot a boss bar write gave it.
		used.warn[engine.index.brittleness], used.warned = 12, true
		used.warn_slot[engine.index.brittleness] = 9
		used.polls, used.applied_revision, used.applied_label_row = 17, 4, true
		engine:state(BREEDS.gunner)

		t.eq(allocated(function()
			Status.reset_state(used, BREEDS.gunner, 0.05)
		end), 0, "KB allocated by a reset")

		local fresh = Status.new_state(BREEDS.gunner, 0.05)

		t.eq(states_differ(used, fresh), nil)
		t.eq(warning_left(used), nil)
		warned = 0
		churn({ used, fresh }, 600, 20)
		t.ok(warned > 20, "steps with a warning of both: " .. warned)

		Status.reset_state(used, nil, 0)

		for k = 1, Status.COUNT do
			t.eq(used.shown_text[k], false)
			t.eq(used.shown_color[k], false)
		end
	end },

	{ "present: fonts, alignment, DoT numbers only and icons", function(t)
		local engine = new_engine(t, { settings = { dot_numbers_only = true, dot_text_font_size = 18,
			debuff_text_font_size = 20, skullcrusher_display = "stacks" } })
		local fake = engine:fake({ expire = false })
		local st = engine:state()
		local textures, colors = engine.mod.textures, engine.mod.colors

		for _, name in ipairs({ "bleed", "phosphor_burn", "warp_fire", "increase_damage_received_while_staggered",
			"shock_effect" }) do
			fake:add(name, 0, 3)
		end

		fake:update(0.01)
		engine:poll(st, fake)

		t.same(engine:present(st, "bleed"), { text = "3", color = colors.bleed, font_size = 18, centered = true,
			text_color = colors.bleed }, "numbers only: no icon, the number in the effect's colour")
		t.same(engine:present(st, "phosphor_burn"), { text = "", color = colors.phosphor_burn, icon = textures.phosphor_burn,
			font_size = 18, centered = false, text_color = YELLOW }, "Phosphor Burn keeps its icon")
		t.same(engine:present(st, "skullcrusher"), { text = "3", color = YELLOW, icon = textures.skullcrusher, font_size = 20,
			centered = false, text_color = YELLOW })
		t.same(engine:present(st, "electrocuted"), { text = "", color = { 255, 255, 235, 245 }, icon = textures.electrocuted,
			font_size = 14, centered = false, text_color = YELLOW })

		engine:set("bleed_display", "icon_only")
		t.same(engine:present(st, "bleed"), { text = "", color = colors.bleed, icon = textures.bleed, font_size = 18,
			centered = false, text_color = YELLOW }, "icon only keeps the icon")

		-- The colours are read when presented: refresh_colors replaces mod.colors.
		engine:set("warpfire_color_option", "warpfire_color_option_five")
		t.same(engine:present(st, "warpfire").color, { 255, 138, 43, 226 })
		t.ok(engine:present(st, "warpfire").color == engine.mod.colors.warpfire)

		engine:set("skullcrusher_display", "percent")
		t.same(engine:present(st, "skullcrusher"), { text = "30%", color = YELLOW, icon = textures.skullcrusher, font_size = 11,
			centered = true, text_color = YELLOW })

		engine.mod.textures = nil
		t.eq(engine:present(st, "skullcrusher").icon, nil)
		engine.mod.colors = nil
		t.same(engine:present(st, "warpfire").color, WHITE)
	end },

	{ "the poll schedule: staggered phases by default, the legacy cadence on request", function(t)
		local Status = new_engine(t).Status
		local phases = {}

		t.eq(Status.get_schedule(), "staggered")
		t.eq(Status.set_schedule("lockstep"), false)
		t.eq(Status.get_schedule(), "staggered")

		-- The k-th state of a load starts at (k x the golden ratio) mod 1 of the interval, the first
		-- at 0; every load hands out the same phases.
		for k = 0, 99 do
			local phase = Status.next_phase()

			t.eq(phase, k * 0.6180339887498949 % 1 * 0.1)
			t.ok(phase >= 0 and phase < Status.POLL_INTERVAL, "phase " .. k)
			phases[k + 1] = phase
		end

		local again = new_engine(t).Status

		for k = 1, 100 do
			t.eq(again.next_phase(), phases[k])
		end

		-- A due tick keeps the overshoot; past twice the interval (a hitch), the overshoot modulo the
		-- interval, so a state polls once in that frame and keeps its phase.
		t.eq(Status.wrap_timer(0.1), 0)
		t.eq(Status.wrap_timer(0.13), 0.13 - 0.1)
		t.eq(Status.wrap_timer(0.199), 0.199 - 0.1)
		t.eq(Status.wrap_timer(0.37), (0.37 - 0.1) % 0.1)

		-- The legacy cadence: every state at 0, every due tick back to 0. The staggered phases go on
		-- where they stopped.
		t.eq(Status.set_schedule("legacy"), true)
		t.eq(Status.get_schedule(), "legacy")
		t.eq(Status.next_phase(), 0)
		t.eq(Status.next_phase(), 0)
		t.eq(Status.wrap_timer(0.13), 0)
		t.eq(Status.wrap_timer(0.37), 0)
		t.eq(Status.set_schedule("staggered"), true)
		t.eq(Status.next_phase(), 100 * 0.6180339887498949 % 1 * 0.1)
	end },

	{ "the poll schedule through the marker file: 30 markers made in one frame poll apart", function(t)
		local Driver = support(t, "marker_driver")
		local rnd = scenarios_of(t).lcg(4242)
		local COUNT = 30

		-- 30 markers with an indicator on, made in one frame; `dts` the frame times. Returns the most
		-- markers that polled in one frame of less than the interval, each marker's polls, and the
		-- frame of each marker's first poll with the time before that frame.
		local function run(schedule, dts)
			local d = Driver.new(t, { settings = { bleed = true }, features = { show_dots = true } })
			local Status = d.module.get_status()
			local markers = { d.marker }

			Status.set_schedule(schedule)

			for k = 2, COUNT do
				markers[k] = d:add_marker("enemy_" .. k)
			end

			local before, polls, first = {}, {}, {}
			local busiest = 0

			for k = 1, COUNT do
				before[k], polls[k] = 0, 0
			end

			for f = 1, #dts do
				local dt, time_before = dts[f], d.t

				d:update(dt)

				for k = 2, COUNT do
					d:update_marker(markers[k], dt)
				end

				local polled = 0

				for k = 1, COUNT do
					local status = markers[k].healthbars_status
					local count = status and status.polls or 0

					t.ok(count - before[k] <= 1, "a marker polls at most once a frame")

					if count > before[k] then
						polled = polled + 1

						if not first[k] then
							first[k] = { frame = f, time_before = time_before }
						end
					end

					before[k], polls[k] = count, count
				end

				if dt < Status.POLL_INTERVAL and polled > busiest then
					busiest = polled
				end
			end

			return busiest, polls, first
		end

		local function frames(n, dt_of)
			local dts = {}

			for f = 1, n do
				dts[f] = dt_of(f)
			end

			return dts
		end

		local steady = frames(1200, function()
			return 1 / 60
		end)

		-- 60 fps: 5 markers a frame on average, never more than 6. Every marker polls 10 times a
		-- second (200 in 20 s), within 0.1 s of the frame it was made in, and no later than the legacy
		-- cadence's first poll (the 7th frame).
		local busiest, polls, first = run("staggered", steady)

		t.ok(busiest <= 6, "busiest frame at 60 fps: " .. busiest)

		for k = 1, COUNT do
			t.ok(polls[k] >= 199 and polls[k] <= 200, "polls in 20 s: " .. polls[k])
			t.ok(first[k].time_before < 0.1 and first[k].frame <= 7, "first poll of marker " .. k)
		end

		-- The legacy cadence polls all 30 in the same frame, every 7th frame.
		busiest, polls, first = run("legacy", steady)
		t.eq(busiest, COUNT)
		t.eq(polls[1], math.floor(1200 / 7))
		t.eq(first[COUNT].frame, 7)

		-- 60 fps with 10 % jitter: at most 7 (a frame of 1.1 / 60 s holds at most 7 of the 30 phases).
		busiest = run("staggered", frames(1200, function()
			return 1 / 60 * (0.9 + rnd(1001) / 5000)
		end))
		t.ok(busiest <= 7, "busiest frame at 60 fps with 10 % jitter: " .. busiest)

		-- 165 to 30 fps with UIThrottle-like 1/30 s steps and 0.25-0.35 s hitches, in which every
		-- marker polls once: at most 12 in any other frame (a 1/30 s frame holds at most 12 of the 30
		-- phases), and the hitches do not bring them back into step.
		local hitches = 0

		busiest, polls = run("staggered", frames(1200, function()
			local r = rnd(100)

			if r < 2 then
				hitches = hitches + 1

				return 0.25 + rnd(101) / 1000
			elseif r < 25 then
				return 1 / 30
			end

			return 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
		end))
		t.ok(hitches >= 5, "hitches: " .. hitches)
		t.ok(busiest <= 12, "busiest frame with jitter and hitches: " .. busiest)
	end },

	{ "the poll schedule: a boss state polls in its first update, then every 0.1 s", function(t)
		local Driver = support(t, "marker_driver")
		local Parity = support(t, "status_parity")

		for _, schedule in ipairs({ "staggered", "legacy" }) do
			local d = Driver.new(t, { settings = { bleed = true, show_vanilla_boss_bar_indicators = true },
				buff_extension = support(t, "fake_buff_extension").new({ templates = dofile(t.root ..
					"tests/Healthbars/fixtures/buff_templates.lua").templates }) })
			local target = { unit = d.unit, breed = Parity.BREEDS.plague_ogryn }
			local widget = d:boss_widget(305, 0)
			local frame_of = {}

			d:boss_module().get_status().set_schedule(schedule)

			for f = 1, 71 do
				d:update_boss(widget, target, 1 / 60)

				local state = target.healthbars_vanilla_boss_indicator_state

				if not frame_of[state.polls] then
					frame_of[state.polls] = f
				end
			end

			t.eq(frame_of[1], 1, schedule .. ": the first update polls")
			-- Then every 0.1 s: every 6th frame at 60 fps when the overshoot is kept, every 7th frame
			-- on the legacy cadence.
			t.eq(frame_of[2], schedule == "staggered" and 7 or 8, schedule)
			t.eq(frame_of[11], schedule == "staggered" and 61 or 71, schedule)
		end
	end },

	{ "the indicators allocate nothing: 30 markers of 998ccc2's marker file and 3 boss bars of HealthbarsCore.lua over 1,000 frames", function(t)
		local w = marker_world(t)
		local Status, BossStatus, markers, boss_targets = w.Status, w.BossStatus, w.markers, w.boss_targets

		-- Status.poll calls on the markers' and the boss bars' engines, each counted once.
		local function engine_polls()
			return Status.counters.polls + (BossStatus ~= Status and BossStatus.counters.polls or 0)
		end

		-- Warm-up: two cycles, so every path has run and every text has been made.
		for _ = 1, 2 * MARKER_CYCLE do
			marker_frame(w)
		end

		collectgarbage("collect")
		collectgarbage("stop")
		grow_stack(200)

		for _ = 1, 10 do
			marker_frame(w)
		end

		local polls = {}

		for k = 1, MARKERS do
			polls[k] = markers[k].healthbars_status.polls
		end

		for b = 1, BOSS_BARS do
			polls[MARKERS + b] = boss_targets[b].healthbars_vanilla_boss_indicator_state.polls
		end

		local polls_before, start = engine_polls(), w.d.t
		local marker_changes, boss_changes, hidden, shown = w.marker_changes, w.boss_changes, w.hidden, w.shown
		local before = collectgarbage("count")

		for _ = 1, 1000 do
			marker_frame(w)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")

		-- Every marker and boss state polled every 0.1 s, each poll through Status.poll.
		local due = math.floor((w.d.t - start) / Status.POLL_INTERVAL)
		local total = 0

		for k = 1, MARKERS + BOSS_BARS do
			local state = k <= MARKERS and markers[k].healthbars_status or
				boss_targets[k - MARKERS].healthbars_vanilla_boss_indicator_state
			local n = state.polls - polls[k]

			t.ok(n >= due - 1 and n <= due + 1, "polls of " .. w.units[k] .. ": " .. n .. " for " .. due .. " due")
			total = total + n
		end

		t.eq(engine_polls() - polls_before, total, "Status.poll calls")

		-- The slots were written again (about 2,200 slot changes on the markers and 200 on the boss
		-- bars), and markers showed and were hidden.
		t.ok(w.marker_changes - marker_changes >= 1000, "marker slots changed: " .. w.marker_changes - marker_changes)
		t.ok(w.boss_changes - boss_changes >= 100, "boss bar slots changed: " .. w.boss_changes - boss_changes)
		t.ok(w.hidden > hidden and w.shown > shown, "markers hidden and shown")

		t.eq((after - before) * 1024, 0, "bytes allocated by 1,000 frames")

		-- The same frames by a client's rules (Status.set_peer on both engines): estimates and "?".
		Status.set_peer("client")
		BossStatus.set_peer("client")

		for _ = 1, 2 * MARKER_CYCLE do
			marker_frame(w)
		end

		collectgarbage("collect")
		collectgarbage("stop")
		grow_stack(200)

		for _ = 1, 10 do
			marker_frame(w)
		end

		marker_changes = w.marker_changes
		before = collectgarbage("count")

		for _ = 1, 1000 do
			marker_frame(w)
		end

		after = collectgarbage("count")
		collectgarbage("restart")
		Status.set_peer(nil)
		BossStatus.set_peer(nil)
		t.ok(w.marker_changes - marker_changes >= 1000, "a client's marker slots changed: " ..
			w.marker_changes - marker_changes)
		t.eq((after - before) * 1024, 0, "bytes allocated by 1,000 frames of a client")
	end },

	{ "HealthbarsCore.lua hands out the engine through functions only (template clone)", function(t)
		local templates = {}

		for i, path in ipairs({ ORACLE_PATH, "Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua" }) do
			local env = t.Env.new()

			env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")
			templates[i] = { env = env, template = env:load(path) }
		end

		local function table_fields(template)
			local keys = {}

			for k, v in pairs(template) do
				if type(v) == "table" then
					keys[#keys + 1] = k
				end
			end

			table.sort(keys)

			return keys
		end

		-- The world-marker element deep-cloned the template for every marker up to 998ccc2
		-- (hud_element_world_markers.lua:76-78, 118-119): the core's table fields stay those of ddf28d8.
		local env, template = templates[2].env, templates[2].template

		t.same(table_fields(template), table_fields(templates[1].template))

		local Status, Layout = template.get_status()

		t.eq(type(Status.poll), "function")
		t.eq(type(Layout.apply_overhead), "function")

		local clone = env.G.table.clone(template)
		local cloned_status, cloned_layout = clone.get_status()

		t.eq(cloned_status, Status, "a clone hands out the same engine")
		t.eq(cloned_layout, Layout)

		-- Nothing of the engine or the layout is reachable through the template's tables.
		local engine_tables = { [Status] = true, [Layout] = true, [Status.ANY] = true, [Status.IS_DOT] = true,
			[Status.counters] = true, [Layout.ICON_IDS] = true }
		local seen = {}

		local function walk(value, path)
			if type(value) ~= "table" or seen[value] then
				return
			end

			seen[value] = true
			t.ok(not engine_tables[value], path .. " is the engine's")

			for k, v in pairs(value) do
				walk(v, path .. "." .. tostring(k))
			end
		end

		walk(template, "template")

		local revision = template.get_settings_revision()

		template.on_settings_changed()
		t.eq(template.get_settings_revision(), revision + 1)
		t.eq(clone.get_settings_revision(), revision + 1, "a clone reads the same revision")
	end },

	-- The engine breaks a text in two when it is wider than its box. Measured in the game at HUD scale
	-- 100 % and 2560x1440 (2026-12-21, the harness's glyphs), the largest size at which each text stayed
	-- on one line in the slot's 25 units; widths grow with the size alone, so at size s it stays on one
	-- line in a box of at least 25 s / that size.
	{ "no text breaks into two lines at any size, and up to 14 its size and box are the slot's own", function(t)
		local ONE_LINE = { ["8"] = 24, ["?"] = 24, ["88"] = 20, ["~8"] = 22, ["~88"] = 14 }
		-- By number of characters: the widest text's.
		local WIDEST = { 24, 20, 14 }
		local engine = new_engine(t, { settings = { chordclaw_bleed_display = "time", brittleness_indicator_display = "stacks" } })
		local Status = engine.Status
		local st = engine:state()
		local dot, debuff, centred = engine.index.chordclaw_bleed, engine.index.brittleness, engine.index.damage_taken
		local int_text = upvalue(upvalue(Status.present, "text_of"), "INT_TEXT")
		local checked = 0

		local function shown(i, size, numbers_only)
			engine:set("dot_text_font_size", size)
			engine:set("debuff_text_font_size", size)
			engine:set("dot_numbers_only", numbers_only or false)
			engine:refresh()

			return Status.present(st, i)
		end

		for size = 10, 24 do
			for text, largest in pairs(ONE_LINE) do
				for _, numbers_only in ipairs({ false, true }) do
					-- The text itself under a time of 7 s, whatever it reads.
					st.time[dot], int_text[7] = 7, text

					local p = shown(dot, size, numbers_only)
					local where = text .. " at " .. size

					t.eq(p.text, text)
					t.eq(p.centered, numbers_only)
					t.ok(25 * p.font_size / largest <= (p.wide and 29 or 25), where .. ": breaks at " .. p.font_size)
					t.ok(p.font_size <= size, where)
					-- Never smaller, and never in the wide box, without need of the widest text of its length.
					t.ok(p.font_size == size or 25 * (p.font_size + 1) / WIDEST[#text] > 29,
						where .. ": " .. p.font_size .. " is too small")
					t.eq(p.wide, size > WIDEST[#text], where .. ": the box")
					t.ok(not p.wide or #text > 1, where)

					if size <= 14 then
						t.eq(p.font_size, size, where)
						t.eq(p.wide, false, where)
					end

					checked = checked + 1
				end
			end
		end

		t.eq(checked, 15 * 5 * 2)

		-- By length alone: { text, the size setting, the size and the box shown }.
		for _, case in ipairs({ { 9, 24, 24, false }, { 10, 20, 20, false }, { 10, 21, 21, true }, { 10, 24, 23, true },
			{ 0.2, 14, 14, false }, { 9.8, 15, 15, true }, { 9.8, 24, 16, true }, { 22.4, 10, 10, false },
			{ 22.4, 14, 12, true }, { 22.4, 24, 12, true } }) do
			st.stacks[debuff] = case[1]

			local p = shown(debuff, case[2])
			local where = p.text .. " at " .. case[2]

			t.eq(p.text, tostring(case[1]))
			t.eq(p.font_size, case[3], where)
			t.eq(p.wide, case[4], where)
		end

		-- Centred percentages keep 11 and 9 and the slot's own box; from 1000% on 8 and the wide one.
		for _, case in ipairs({ { 8, 11, false }, { 40, 11, false }, { 100, 9, false }, { 999, 9, false }, { 1280, 8, true } }) do
			st.percent[centred] = case[1]

			for _, size in ipairs({ 10, 14, 24 }) do
				local p = shown(centred, size)

				t.eq(p.text, case[1] .. "%")
				t.eq(p.font_size, case[2], p.text)
				t.eq(p.wide, case[3], p.text)
				t.eq(p.centered, true)
			end
		end

		-- The shared record keeps nothing of the last text.
		st.stacks[debuff] = 0.2
		t.eq(shown(debuff, 24).wide, true)
		st.time[dot] = 9
		t.eq(shown(dot, 24).wide, false)
	end },

	{ "before wiring: the engine against the oracle's polls, groups A to H", function(t)
		local Probe = support(t, "status_probe")
		local polls, shown = 0, 0

		for _, scenario in ipairs(scenarios_of(t).fixed(t)) do
			local problem, probe = Probe.run(t, scenario)

			if problem then
				t.fail(problem)
			end

			polls, shown = polls + probe.polls, shown + probe.shown_frames
		end

		t.ok(polls > 3000, "polls: " .. polls)
		t.ok(shown > 15000, "frames with an indicator: " .. shown)
	end },

	{ "before wiring: the engine against the oracle's polls, seeded random runs", function(t)
		local Probe = support(t, "status_probe")
		local seeds = tonumber(os.getenv("HB_PARITY_SEEDS") or "") or 40
		local polls = 0

		for _, scenario in ipairs(scenarios_of(t).fuzz(t, seeds, 600)) do
			local problem, probe = Probe.run(t, scenario)

			if problem then
				t.fail(problem)
			end

			polls = polls + probe.polls
		end

		t.ok(polls > seeds * 50, "polls: " .. polls)
	end },

	{ "an entry with one timed source takes the short path and gives what combine_time's loops give for every class, time, floor, stack count and stamp",
		function(t)
		local settings = {}

		for _, d in ipairs({ "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire", "toxin",
			"skullcrusher", "thunderstrike", "empyric_shock" }) do
			settings[d .. "_display"] = "time"
		end

		local engine = new_engine(t, { settings = settings })
		local Status = engine.Status
		local combine_time = upvalue(upvalue(Status.poll, "combine"), "combine_time")
		local E_SOLO, E_TIME_KIND = upvalue(combine_time, "E_SOLO"), upvalue(combine_time, "E_TIME_KIND")
		local S_GEN, S_STACKS = upvalue(combine_time, "S_GEN"), upvalue(combine_time, "S_STACKS")
		local S_Q, S_LEFT, S_FLOOR = upvalue(combine_time, "S_Q"), upvalue(combine_time, "S_LEFT"),
			upvalue(combine_time, "S_FLOOR")
		local nan, huge = 0 / 0, math.huge

		-- The poll's stamp, as read_time leaves it (T_GEN).
		local function set_upvalue(name, value)
			for k = 1, debug.getinfo(combine_time, "u").nups do
				if debug.getupvalue(combine_time, k) == name then
					debug.setupvalue(combine_time, k, value)

					return
				end
			end

			error("combine_time reads no " .. name)
		end

		local gen = 7

		set_upvalue("T_GEN", gen)

		-- Every combination of the stamp, stacks, class, seconds and floor of entry i's source s, through
		-- the short path and through the loops (E_SOLO false), which must agree; NaN equals NaN.
		local compared = 0

		local function compare(i, s)
			for _, stamp in ipairs({ gen, gen - 1 }) do
				for _, stacks in ipairs({ 1, 3, 0, -1, nan }) do
					for q = 0, 3 do
						for _, left in ipairs({ 2.5, 0.001, 0, -1, huge, nan }) do
							for _, floor in ipairs({ 0, 1, 3, huge }) do
								S_GEN[s], S_STACKS[s], S_Q[s], S_LEFT[s], S_FLOOR[s] = stamp, stacks, q, left, floor

								local short = combine_time(i, gen)

								E_SOLO[i] = false

								local loops = combine_time(i, gen)

								E_SOLO[i] = s

								if not (short == loops or short ~= short and loops ~= loops) then
									t.fail(string.format("%s: stamp %d, stacks %s, class %d, seconds %s, floor %s: %s, the loops %s",
										Status.IDS[i], stamp, tostring(stacks), q, tostring(left), tostring(floor), tostring(short),
										tostring(loops)))
								end

								compared = compared + 1
							end
						end
					end
				end
			end
		end

		local kinds = { 0, 0 }

		for i = 1, Status.COUNT do
			local s = E_SOLO[i]

			if s then
				kinds[E_TIME_KIND[i]] = kinds[E_TIME_KIND[i]] + 1
				compare(i, s)
			end
		end

		-- Drains (Bleed, Chordclaw Bleed, Burn, Phosphor Burn, Sanctification, Warpfire) and windows
		-- (Skullcrusher, Thunderstrike, Empyric Shock); Toxin and Brittleness have more sources.
		t.ok(kinds[2] >= 6 and kinds[1] >= 3, string.format("single-source drains %d, windows %d", kinds[2], kinds[1]))
		t.ok(compared > 8000, "compared: " .. compared)

		-- Which path runs, which the comparisons above cannot tell: E_SOLO[i] pointed at another entry's
		-- source x, which the loops never read (they walk E_FIRST[i] to E_LAST[i]), with other seconds
		-- than the entry's own source s. Through the short path the entry gives x's seconds, through the
		-- loops s's. A short path that found its source another way than through E_SOLO would fail here and
		-- need another probe.
		local E_FIRST, E_LAST = upvalue(combine_time, "E_FIRST"), upvalue(combine_time, "E_LAST")
		local solo_sources = {}

		for i = 1, Status.COUNT do
			if E_SOLO[i] then
				solo_sources[#solo_sources + 1] = E_SOLO[i]
			end
		end

		for i = 1, Status.COUNT do
			local s = E_SOLO[i]

			if s then
				local x = false

				for _, other in ipairs(solo_sources) do
					if not x and (other < E_FIRST[i] or other > E_LAST[i]) then
						x = other
					end
				end

				S_GEN[s], S_STACKS[s], S_Q[s], S_LEFT[s], S_FLOOR[s] = gen, 1, 1, 2.5, huge
				S_GEN[x], S_STACKS[x], S_Q[x], S_LEFT[x], S_FLOOR[x] = gen, 1, 1, 4.25, huge

				E_SOLO[i] = false

				local loops = combine_time(i, gen)

				E_SOLO[i] = x

				local through_x = combine_time(i, gen)

				E_SOLO[i] = s
				t.eq(loops, 2.5, Status.IDS[i] .. ": the loops read the entry's own source")
				t.eq(through_x, 4.25, Status.IDS[i] .. ": the short path")
			end
		end
	end },

	{ "every planted defect in the engine and the packing is caught", function(t)
		local Probe = support(t, "status_probe")
		local Mutants = support(t, "status_mutants")
		local Scenarios = scenarios_of(t)

		t.ok(#Mutants.ENGINE >= 13)

		for _, mutant in ipairs(Mutants.ENGINE) do
			t.ok(Mutants.probe(t, Probe, Scenarios, mutant), "survived: " .. mutant.name)
		end
	end },

	{ "every planted defect in a client's timer model is caught, and the engine passes the client check (UT-12)",
		function(t)
		local Mutants = support(t, "status_mutants")

		t.eq(Mutants.client_check(t), nil, "the engine")
		t.ok(#Mutants.CLIENT >= 21)

		for _, mutant in ipairs(Mutants.CLIENT) do
			t.ok(Mutants.client_check(t, Mutants.sources(t, mutant)), "survived: " .. mutant.name)
		end
	end },
}
