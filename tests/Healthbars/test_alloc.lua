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
}
