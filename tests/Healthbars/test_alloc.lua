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
local function new_churn(w, units, shielded, revive)
	local churn = {
		w = w,
		units = units,
		shielded = shielded,
		revive = revive,
		frame = 0,
		dead_at = {},
		-- Frames in which some record was fading, dying or animating its bar.
		fading = 0,
		dying = 0,
		animating = 0,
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

			w:report(unit, HIT_REPORT)
		end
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
end

local function churn_frames(churn, frames)
	for _ = 1, frames do
		churn_frame(churn)
	end
end

-- Spawns 60 enemies (every 10th with a shield) and builds the churn. `element` runs the whole
-- element through a HUD (support/runtime_world.lua) instead of the records alone.
local function churn_world(t, is_server, element)
	local options = {
		is_server = is_server,
		settings = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3 },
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
		units[i] = w:spawn({ shield = i % 10 == 0 and { 100, 100 } or nil })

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

	return w, new_churn(w, units, shielded, revive)
end

local function measure_churn(t, is_server, element)
	local w, churn = churn_world(t, is_server, element)
	local st = w.st
	local bar_logic, restore = count_bar_logic_bytes(st.HudHealthBarLogic)

	-- Warm-up: every path runs, the pool and the containers reach their sizes.
	churn_frames(churn, 1500)

	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	churn_frames(churn, 300)

	local before = heap_bytes()
	local logic_before = bar_logic.bytes
	local promotions, demotions, releases = st.n_promotions, st.n_demotions, st.n_releases
	local fading, dying, animating = churn.fading, churn.dying, churn.animating

	churn_frames(churn, FRAMES)

	local after = heap_bytes()
	local logic_bytes = bar_logic.bytes - logic_before

	collectgarbage("restart")
	restore()

	local where = (element and "element, " or "records, ") .. (is_server and "host" or "client")

	-- The frames ran the paths this test is about.
	t.ok(st.n_promotions - promotions >= 5, where .. ": promotions")
	t.ok(st.n_demotions - demotions >= 5, where .. ": demotions after the hysteresis second")
	t.ok(st.n_releases - releases >= 5, where .. ": records removed after their death")
	t.ok(churn.fading - fading >= 100, where .. ": frames with a fading record")
	t.ok(churn.dying - dying >= 100, where .. ": frames with a dying record")
	t.ok(churn.animating - animating >= 100, where .. ": frames with an animating bar")

	if element then
		t.ok(w.runtime.n_drawn > 0, where .. ": bars drawn")
	end

	t.eq(after - before - logic_bytes, 0, where .. ": bytes allocated in " .. FRAMES ..
		" frames outside HudHealthBarLogic (" .. logic_bytes .. " inside it)")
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
}
