-- Path R creates no table, closure or string per frame. With the garbage collector
-- stopped, 1,000 frames of steady fighting must not grow the Lua heap by a single byte.
--
-- Records part (HealthbarsRecords.lua): 80 records held visible plus 40 candidates, attack reports
-- every frame, the sweep, lane A and the read windows on a client, the watch list and shields.
-- Promotions, deaths and HudHealthBarLogic's animations allocate at event rate and are kept out of
-- the measured frames.
--
-- Element part (HudElementHealthbarsOverhead.lua through HealthbarsRuntime.lua): the same fight with
-- the whole element, updated and drawn by a UIHud: the ring, the records, the bars and the rays,
-- with a wall before every third enemy. The engine stand-ins hand out tables from a ring
-- (support/runtime_world.lua), as the engine's own values are not Lua tables.
--
-- Churn part, records and element: the paths the steady fight leaves out, as they run frame after
-- frame in a fight: windows that run out and fade, records that go back to the candidates and come
-- back, bars that animate and change their geometry, shield changes, and deaths with the post-kill
-- and DPS timers, removal, release and the same unit spawning again. HudHealthBarLogic is the game's
-- code and allocates at event rate (a new object, an animation table); the bytes inside it are
-- counted apart, and everything else must stay at zero.
--
-- The churn again with damage numbers and the info label on: hits that make and merge numbers in
-- the measured frames;
-- with the element, a camera that looks away for 10 s in every 20, so records go back to the
-- candidates with their numbers frozen, those numbered candidates are hit (and come back) or die,
-- and in view their numbers advance and run out. A number the pool makes is event-rate; the
-- element's pool must make none after the warm-up, as numbers there run out. The records alone
-- never draw, so their numbers never run out and the pool grows with every hit: those bytes are
-- counted apart.
--
-- The element's records make a DPS report's text at each death (the runtime's draws_dps), and so do
-- the records alone in the churn with numbers: a string per death, at event rate, also counted
-- apart; the deaths in the measured frames must have made some.

local FRAMES = 1000

local function world(t, options)
	local World = dofile(t.root .. "tests/Healthbars/support/records_world.lua")

	return World.new(t, options)
end

-- The same reports every frame: a 0-damage hit on each of a few records and candidates (a shield
-- block or a staggered hit), written into the ring without a table per call.
local REPORT = { attacker = "player", attack_type = "melee" }

local function steady_frames(w, units, frames)
	for frame = 1, frames do
		for i = 1, 4 do
			w:report(units[(frame * 7 + i * 13) % #units + 1], REPORT)
		end

		w:frame(1 / 144)
	end
end

local function heap_bytes()
	return collectgarbage("count") * 1024
end

-- A full collection also shrinks the Lua stack to what is in use, and a call chain deeper than any
-- before it grows it again by a few KB, once. That is not an allocation per frame (the game's own
-- call chains keep the stack large), but a rare path in the measured frames would count it. So the
-- stack is grown again right after the collection, while the collector is stopped.
local function grow_stack(depth)
	local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8

	if depth > 0 then
		grow_stack(depth - 1)
	end

	return a + b + c + d + e + f + g + h
end

local function measure(t, is_server)
	local w = world(t, {
		is_server = is_server,
		settings = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3 },
	})
	local units = {}

	for i = 1, 120 do
		units[i] = w:spawn({ shield = i % 10 == 0 and { 100, 100 } or nil })
	end

	-- Seed everything, then hit 80 of them and hold their windows open; the other 40 stay
	-- candidates.
	w:frames(10, 1 / 144)

	for i = 1, 80 do
		w:hit(units[i], 100)
	end

	w:run(0.5, 1 / 144)

	for i = 1, 80 do
		w:entry(units[i]).window = 1e9
	end

	-- Warm-up: HudHealthBarLogic's fields settle and the ring wraps a few times.
	steady_frames(w, units, 2500)
	t.eq(w.st.n_recs, 80)
	t.eq(w.st.n_cands, 40)

	-- A full collection shrinks the Lua stack and drops the nil-valued keys of tables; the first
	-- frames after it may allocate them back once, which is not a per-frame cost.
	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	steady_frames(w, units, 10)

	local before = heap_bytes()
	local probes = w.st.n_probes
	local reports = w.st.n_reports

	steady_frames(w, units, FRAMES)

	local after = heap_bytes()

	collectgarbage("restart")

	t.eq(w.st.n_recs, 80)
	t.ok(w.st.n_probes - probes > FRAMES, "the frames read health")
	t.eq(w.st.n_reports - reports, 4 * FRAMES, "the frames read reports")
	t.eq(after - before, 0, (is_server and "host" or "client") .. ": bytes allocated in " .. FRAMES .. " frames")
end

local function measure_element(t, is_server)
	local RWorld = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua")
	local w = RWorld.new(t, {
		is_server = is_server,
		natives = "reusing",
		settings = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3 },
	})
	local units = {}

	for i = 1, 120 do
		units[i] = w:spawn({ shield = i % 10 == 0 and { 100, 100 } or nil })
	end

	for i = 1, 120, 3 do
		w.blocked[units[i]] = true
	end

	w:create_hud()
	w:frames(10, 1 / 144)

	for i = 1, 80 do
		w:hit(units[i], 100)
	end

	w:run(0.5, 1 / 144)

	for i = 1, 80 do
		w:entry(units[i]).window = 1e9
	end

	steady_frames(w, units, 2500)
	t.eq(w.st.n_recs, 80)
	t.eq(w.st.n_cands, 40)

	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	steady_frames(w, units, 10)

	local before = heap_bytes()
	local gui_calls = w.n_gui
	local results = w.runtime.sight.n_results
	local reports = w.st.n_reports

	steady_frames(w, units, FRAMES)

	local after = heap_bytes()

	collectgarbage("restart")

	t.eq(w.st.n_recs, 80)
	t.eq(w.runtime.n_drawn, 80 - 27, "the bars without a wall in front are drawn")
	t.ok(w.n_gui - gui_calls >= FRAMES * 2 * (80 - 27), "the frames drew")
	t.ok(w.runtime.sight.n_results - results >= FRAMES, "the frames cast rays and took their results")
	t.eq(w.st.n_reports - reports, 4 * FRAMES, "the frames read reports")
	t.eq(after - before, 0, (is_server and "host" or "client") .. ": bytes allocated in " .. FRAMES .. " frames")
end

-- ---------------------------------------------------------------------------
-- Churn: the per-frame paths the steady frames leave out
-- ---------------------------------------------------------------------------

-- HudHealthBarLogic is the game's code, and it allocates at event rate: the object at an entry's
-- first promotion, and an animation table whenever a bar starts to animate
-- (scripts/ui/hud/elements/hud_health_bar_logic.lua:14-33, 116-125). These wrappers count the bytes
-- allocated inside it, so the test holds Path R's own code to zero. Returns the counter and a
-- function that puts the originals back.
local function count_bar_logic_bytes(HudHealthBarLogic)
	local counter = { bytes = 0 }
	local new, update = HudHealthBarLogic.new, HudHealthBarLogic.update

	HudHealthBarLogic.new = function(self, settings)
		local before = collectgarbage("count")
		local object = new(self, settings)

		counter.bytes = counter.bytes + (collectgarbage("count") - before) * 1024

		return object
	end

	HudHealthBarLogic.update = function(self, dt, t, bar_progress, bar_max_progress)
		local before = collectgarbage("count")

		update(self, dt, t, bar_progress, bar_max_progress)
		counter.bytes = counter.bytes + (collectgarbage("count") - before) * 1024
	end

	return counter, function()
		HudHealthBarLogic.new, HudHealthBarLogic.update = new, update
	end
end

local CHURN_DT = 1 / 30
-- With the texts on, the enemies' breed has an armour type and armour by hit zone, so their labels
-- show and follow the zone.
local LABEL_BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = { head = "headshot" },
	armor_type = "armored",
	hitzone_armor_override = { head = "super_armor" },
}
local HIT_REPORT = { attacker = "teammate", attack_type = "melee" }
local KILL = {}

-- A fight that runs every per-frame path of a record, with constant tables for the reports and
-- health written directly, so the world itself allocates nothing:
-- - every 4th frame one of 60 enemies is hit, each one every 8 s: its window runs out, fades, and
--   the record goes back to the candidates a second later, then comes back with the next hit;
-- - the hits take 15 % (the ghost animates) until the next would kill, then heal 50 % (the fill
--   animates), so the bar logic animates and the geometry changes;
-- - every 45th frame a shielded enemy's shield changes;
-- - every 90th frame an enemy dies, with the post-kill and DPS timers, and its record is removed
--   and released; 300 frames later the same unit handle spawns again into an entry from the pool.
-- `revive(unit)` runs the health extension's init hook for a unit that spawns again.
--
-- With `look_away`, the camera looks away from every enemy for 300 frames in every 600, and a second
-- hit two frames after each hit merges into its number.
local function new_churn(w, units, shielded, revive, look_away)
	local churn = {
		w = w,
		units = units,
		shielded = shielded,
		revive = revive,
		look_away = look_away,
		frame = 0,
		dead_at = {},
		-- Frames in which some record was fading, dying or animating its bar.
		fading = 0,
		dying = 0,
		animating = 0,
		-- Bars and texts drawn and numbered candidates advanced in view, over the frames.
		bars = 0,
		texts = 0,
		nc_view = 0,
	}

	for i = 1, #units do
		churn.dead_at[i] = false
	end

	return churn
end

local function churn_frame(churn)
	local w, units = churn.w, churn.units
	local n = #units
	local health_alive = w.G.HEALTH_ALIVE
	local f = churn.frame + 1

	churn.frame = f

	if f % 4 == 0 then
		local unit = units[(f / 4 * 7) % n + 1]

		if health_alive[unit] then
			local health = w:health(unit)

			if health.damage + 150 < health.max then
				health.damage = health.damage + 150
			else
				health.damage = math.max(0, health.damage - 500)
			end

			-- With the texts on, the host's extension names the hit's owner and zone, every second hit
			-- the head, so the labels follow it.
			if churn.look_away ~= nil then
				health.last_unit = "teammate"
				health.zone = f % 8 == 0 and "head" or nil
			end

			w:report(unit, HIT_REPORT)
		end
	elseif f % 4 == 2 and churn.look_away ~= nil then
		local unit = units[((f - 2) / 4 * 7) % n + 1]

		if health_alive[unit] then
			local health = w:health(unit)

			if health.damage + 20 < health.max then
				health.damage = health.damage + 20
				w:report(unit, HIT_REPORT)
			end
		end
	end

	if churn.look_away and f % 300 == 0 then
		w.camera.pos[2] = (f / 300) % 2 == 1 and 100 or 0
	end

	if f % 45 == 0 then
		local shielded = churn.shielded
		local unit = shielded[(f / 45) % #shielded + 1]

		if health_alive[unit] then
			w:set_shield(unit, 40 + f % 50)
			w:report(unit, HIT_REPORT)
		end
	end

	local dead_at = churn.dead_at

	if f % 90 == 0 then
		local i = (f / 90 * 11) % n + 1

		if health_alive[units[i]] and not dead_at[i] then
			w:kill(units[i], KILL)
			dead_at[i] = f
		end
	end

	for i = 1, n do
		local at = dead_at[i]

		if at and f - at >= 300 then
			dead_at[i] = false

			local unit = units[i]
			local info = w.units[unit]

			info.health.damage = 0
			info.health.dead = false
			health_alive[unit] = true
			churn.revive(unit, info.extension)
		end
	end

	w:frame(CHURN_DT)

	local st = w.st
	local fading, dying, animating = false, false, false

	for i = 1, st.n_recs do
		local e = st.recs[i]

		fading = fading or e.fade >= 0
		dying = dying or e.dying
		animating = animating or not e.settled
	end

	churn.fading = churn.fading + (fading and 1 or 0)
	churn.dying = churn.dying + (dying and 1 or 0)
	churn.animating = churn.animating + (animating and 1 or 0)

	local runtime = w.runtime

	if runtime then
		churn.bars = churn.bars + runtime.n_drawn
		churn.texts = churn.texts + runtime.n_texts
		churn.nc_view = churn.nc_view + runtime.n_nc_view
	end
end

local function churn_frames(churn, frames)
	for _ = 1, frames do
		churn_frame(churn)
	end
end

-- Spawns 60 enemies (every 10th with a shield) and builds the churn. `element` runs the whole
-- element through a HUD (support/runtime_world.lua) instead of the records alone; `numbers` turns
-- the damage numbers on.
local function churn_world(t, is_server, element, numbers)
	local options = {
		is_server = is_server,
		settings = {
			show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3,
			show_damage_numbers = numbers == true, show_armour_type = numbers == true,
		},
		features = numbers and { show_damage_numbers = true, show_info_label = true } or nil,
		draws_numbers = numbers == true,
		draws_dps = numbers == true,
		draws_labels = numbers == true,
		localize = { loc_weapon_stats_display_armored = "Flak Armour" },
	}
	local w

	if element then
		options.natives = "reusing"
		w = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua").new(t, options)
	else
		w = world(t, options)
	end

	local units, shielded = {}, {}

	for i = 1, 60 do
		units[i] = w:spawn({ shield = i % 10 == 0 and { 100, 100 } or nil, breed = numbers and LABEL_BREED or nil })

		if i % 10 == 0 then
			shielded[#shielded + 1] = units[i]
		end
	end

	local revive

	if element then
		w:create_hud()
		revive = function(unit, extension)
			w.runtime.on_health_extension(unit, extension)
		end
	else
		revive = function(unit, extension)
			w.Records.spawn(w.st, unit, extension, w.features, false, w:breed(unit))
		end
	end

	-- With numbers, the second hit that merges; with the element also the camera that looks away.
	local look_away = nil

	if numbers then
		look_away = element == true
	end

	return w, new_churn(w, units, shielded, revive, look_away)
end

-- Numbers.add makes a number when the pool has none free, at event rate. This wrapper counts the
-- bytes of the adds that made one. Returns the counter and a function that puts the original back.
local function count_number_bytes(Numbers)
	local counter = { bytes = 0 }
	local add = Numbers.add

	Numbers.add = function(pool, e, diff, t, ws, crit, max_health)
		local before, created = collectgarbage("count"), pool.n_created

		add(pool, e, diff, t, ws, crit, max_health)

		if pool.n_created > created then
			counter.bytes = counter.bytes + (collectgarbage("count") - before) * 1024
		end
	end

	return counter, function()
		Numbers.add = add
	end
end

-- The DPS report's text is made once per death (HealthbarsRecords.lua's death_step, through
-- st.format_dps). This wrapper counts the bytes and the calls. Returns the counter and a function
-- that puts the original back.
local function count_dps_bytes(st)
	local counter = { bytes = 0, calls = 0 }
	local format_dps = st.format_dps

	st.format_dps = function(dps)
		local before = collectgarbage("count")
		local text = format_dps(dps)

		counter.bytes = counter.bytes + (collectgarbage("count") - before) * 1024
		counter.calls = counter.calls + 1

		return text
	end

	return counter, function()
		st.format_dps = format_dps
	end
end

local function measure_churn(t, is_server, element, numbers)
	local w, churn = churn_world(t, is_server, element, numbers)
	local st = w.st
	local bar_logic, restore = count_bar_logic_bytes(st.HudHealthBarLogic)
	local number_bytes, restore_numbers = count_number_bytes(st.Numbers)
	local dps, restore_dps = count_dps_bytes(st)
	local pool = st.num_pool

	-- Warm-up: every path runs, the pool and the containers reach their sizes.
	churn_frames(churn, 1500)

	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	churn_frames(churn, 300)

	local before = heap_bytes()
	local logic_before, numbers_before = bar_logic.bytes, number_bytes.bytes
	local dps_before, dps_calls = dps.bytes, dps.calls
	local localized = w.n_localize
	local promotions, demotions, releases = st.n_promotions, st.n_demotions, st.n_releases
	local fading, dying, animating = churn.fading, churn.dying, churn.animating
	local added, merged, created = pool.n_added, pool.n_merged, pool.n_created
	local numbered, nc_view, bars, texts = st.n_numbered, churn.nc_view, churn.bars, churn.texts

	churn_frames(churn, FRAMES)

	local after = heap_bytes()
	local logic_bytes = bar_logic.bytes - logic_before
	local made_bytes = number_bytes.bytes - numbers_before
	local dps_bytes = dps.bytes - dps_before

	collectgarbage("restart")
	restore()
	restore_numbers()
	restore_dps()

	local where = (element and "element, " or "records, ") .. (is_server and "host" or "client") ..
		(numbers and ", numbers" or "")

	if numbers then
		-- Every label the churn shows was localized in the warm-up: no cache miss in the measured
		-- frames.
		t.ok(localized > 0, where .. ": labels localized")
		t.eq(w.n_localize, localized, where .. ": no label localized in the measured frames")
		t.ok(pool.n_added - added >= 50, where .. ": numbers made")
		t.ok(pool.n_merged - merged >= 50, where .. ": numbers merged")
		t.eq(pool.n_free + pool.n_live, pool.n_created, where .. ": the pool's count")

		if element then
			t.ok(st.n_numbered - numbered >= 5, where .. ": numbered candidates")
			t.ok(churn.nc_view - nc_view > 0, where .. ": numbered candidates advanced in view")
			t.ok(churn.texts - texts > 0, where .. ": texts drawn in the measured frames")
			t.eq(pool.n_created, created, where .. ": no number made after the warm-up")
			t.eq(made_bytes, 0)
		end
	else
		t.eq(pool.n_added, 0, where .. ": no numbers")
	end

	-- The frames ran the paths this test is about.
	t.ok(st.n_promotions - promotions >= 5, where .. ": promotions")
	t.ok(st.n_demotions - demotions >= 5, where .. ": demotions after the hysteresis second")
	t.ok(st.n_releases - releases >= 5, where .. ": records removed after their death")
	t.ok(churn.fading - fading >= 100, where .. ": frames with a fading record")
	t.ok(churn.dying - dying >= 100, where .. ": frames with a dying record")
	t.ok(churn.animating - animating >= 100, where .. ": frames with an animating bar")

	if element then
		t.ok(churn.bars - bars > 0, where .. ": bars drawn")
	end

	-- The runtime's records make the DPS reports; the records alone with the numbers' churn only.
	if element or numbers then
		t.ok(dps.calls - dps_calls >= 5, where .. ": DPS reports made")
	else
		t.eq(dps.calls, 0, where .. ": no DPS report made without the renderer's draws_dps")
	end

	t.eq(after - before - logic_bytes - made_bytes - dps_bytes, 0, where .. ": bytes allocated in " .. FRAMES ..
		" frames outside HudHealthBarLogic (" .. logic_bytes .. " inside it), the numbers the pool made (" ..
		made_bytes .. ") and the DPS reports' texts (" .. dps_bytes .. ")")
end

return {
	{ "records: 1,000 steady frames allocate nothing on the host", function(t)
		measure(t, true)
	end },

	{ "records: 1,000 steady frames allocate nothing on a client", function(t)
		measure(t, false)
	end },

	{ "element: 1,000 steady frames of update and draw with 80 records allocate nothing on the host", function(t)
		measure_element(t, true)
	end },

	{ "element: 1,000 steady frames of update and draw with 80 records allocate nothing on a client", function(t)
		measure_element(t, false)
	end },

	{ "records: windows, fades, demotions, animations and deaths allocate nothing of their own (host)", function(t)
		measure_churn(t, true, false)
	end },

	{ "records: windows, fades, demotions, animations and deaths allocate nothing of their own (client)", function(t)
		measure_churn(t, false, false)
	end },

	{ "element: the same churn, updated and drawn, allocates nothing of its own (host)", function(t)
		measure_churn(t, true, true)
	end },

	{ "element: the same churn, updated and drawn, allocates nothing of its own (client)", function(t)
		measure_churn(t, false, true)
	end },

	{ "records: the churn with damage numbers allocates nothing of its own (host)", function(t)
		measure_churn(t, true, false, true)
	end },

	{ "records: the churn with damage numbers allocates nothing of its own (client)", function(t)
		measure_churn(t, false, false, true)
	end },

	{ "element: the churn with damage numbers and numbered candidates allocates nothing (host)", function(t)
		measure_churn(t, true, true, true)
	end },

	{ "element: the churn with damage numbers and numbered candidates allocates nothing (client)", function(t)
		measure_churn(t, false, true, true)
	end },
}
