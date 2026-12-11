-- Path R creates no table, closure or string per frame. With the garbage collector
-- stopped, 1,000 frames of steady fighting must not grow the Lua heap by a single byte.
--
-- Records part (HealthbarsRecords.lua): 80 records held visible plus 40 candidates, attack reports
-- every frame, the sweep, lane A and the read windows on a client, the watch list and shields.
-- Promotions, deaths and HudHealthBarLogic's animations allocate at event rate and are kept out of
-- the measured frames. Update and draw of the HUD element join this file with the runtime.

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

return {
	{ "records: 1,000 steady frames allocate nothing on the host", function(t)
		measure(t, true)
	end },

	{ "records: 1,000 steady frames allocate nothing on a client", function(t)
		measure(t, false)
	end },
}
