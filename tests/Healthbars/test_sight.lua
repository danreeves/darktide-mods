-- HealthbarsSight.lua: which records get a line-of-sight ray, the rays and their results. Most tests
-- drive it with hand-made entries and a fake game mode manager that hands results back when the
-- test says so; the last ones run it with the records of support/records_world.lua (they need a
-- copy of the game's source).

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local CAMERA = { "camera position" }

-- The filter the world-marker element casts with (hud_element_world_markers.lua:54-55).
local RAYCAST_ARGS = { "all", "types", "both", "collision_filter", "filter_interactable_line_of_sight_marker_check" }

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

-- A game mode manager with GameModeManager's safe raycast interface (game_mode_manager.lua:95-118):
-- rays are queued, and the test hands their results back.
local function fake_game_mode()
	local game_mode = { rays = {}, n_rays = 0, objects = {} }

	function game_mode:create_safe_raycast_object(...)
		if self.fail then
			error("no physics world")
		end

		local object = { args = { ... } }

		self.objects[#self.objects + 1] = object

		return object
	end

	function game_mode:add_safe_raycast(object, position, direction, length, cb, ...)
		self.n_rays = self.n_rays + 1
		self.rays[self.n_rays] = {
			object = object,
			position = position,
			direction = direction,
			length = length,
			cb = cb,
			args = { ... },
		}
	end

	-- Hands the result of ray i back, as GameModeManager does: the extra arguments in a buffer
	-- that is cleared after the call (game_mode_manager.lua:70-93).
	function game_mode:resolve(i, hits)
		local ray = self.rays[i]
		local data = { ray.args[1], ray.args[2] }

		ray.cb(i, data, hits)
		data[1], data[2] = nil, nil
	end

	return game_mode
end

local function new_sight(t, options)
	options = options or {}

	local env = t.Env.new()
	local Sight = env:load(MOD_DIR .. "HealthbarsSight.lua")
	local warnings = {}
	local st = Sight.new({
		Actor_unit = function(actor)
			return actor.unit
		end,
		Vector3 = options.Vector3 or function(x, y, z)
			return { x, y, z }
		end,
		new_array = function(n)
			return env.G.table.new(n, 0)
		end,
		warning = function(text)
			warnings[#warnings + 1] = text
		end,
	})
	local game_mode = options.game_mode

	if game_mode == nil then
		game_mode = fake_game_mode()
	end

	Sight.attach(st, game_mode or nil)

	return Sight, st, game_mode, warnings
end

-- An entry with the fields HealthbarsRecords.lua gives a record (reset_entry), in view at distance
-- `distance` straight ahead along +y.
local function entry(seq, fields)
	local distance = fields and fields.distance or seq
	local e = {
		seq = seq, gen = 3, unit = "enemy_" .. seq, state = 2, vis = 1, bar_on = true, rep_local = false,
		los = 0, los_on = false, los_blocked = false, los_age = 0, los_pend = false, los_pend_t = 0, los_t = -1,
		los_stale = false, ax = 0, ay = distance, az = 0, d2 = distance * distance,
	}

	for k, v in pairs(fields or {}) do
		e[k] = v
	end

	e.d2 = e.ax * e.ax + e.ay * e.ay + e.az * e.az

	return e
end

-- An entry that already has a result: the refresh rays' business.
local function seen(seq, fields)
	local e = entry(seq, fields)

	if not (fields and fields.los_t) then
		e.los_t = 0
	end

	if not (fields and fields.los) then
		e.los = 1
	end

	e.los_on = true

	return e
end

local function dispatch(Sight, st, list)
	Sight.dispatch(st, list, #list, CAMERA, 0, 0, 0)
end

-- The entries that got a ray since ray index `from`.
local function rayed(game_mode, from)
	local result = {}

	for i = (from or 0) + 1, game_mode.n_rays do
		result[#result + 1] = game_mode.rays[i].args[1]
	end

	return result
end

local function seqs(entries)
	local result = {}

	for i = 1, #entries do
		result[i] = entries[i].seq
	end

	table.sort(result)

	return table.concat(result, ",")
end

-- ---------------------------------------------------------------------------
-- Rays
-- ---------------------------------------------------------------------------

test("one raycast object per HUD, with the world-marker element's filter", function(t)
	local Sight, st, game_mode = new_sight(t)

	t.eq(#game_mode.objects, 1)
	t.same(game_mode.objects[1].args, RAYCAST_ARGS)
	t.eq(st.enabled, true)

	Sight.attach(st, game_mode)
	t.eq(#game_mode.objects, 2, "a new HUD gets its own")
end)

test("a ray goes from the camera towards the anchor, as long as the distance, with the entry and its generation", function(t)
	local Sight, st, game_mode = new_sight(t)
	local e = entry(1, { ax = 3, ay = 4, az = 12 })

	Sight.set_time(st, 7.5)
	Sight.dispatch(st, { e }, 1, CAMERA, 0, 0, 0)

	local ray = game_mode.rays[1]

	t.eq(game_mode.n_rays, 1)
	t.eq(ray.object, game_mode.objects[1])
	t.eq(ray.position, CAMERA)
	t.near(ray.length, 13, 1e-12)
	t.near(ray.direction[1], 3 / 13, 1e-15)
	t.near(ray.direction[2], 4 / 13, 1e-15)
	t.near(ray.direction[3], 12 / 13, 1e-15)
	t.eq(ray.args[1], e)
	t.eq(ray.args[2], 3, "the generation")
	t.eq(#ray.args, 2)
	t.eq(e.los_pend, true)
	t.eq(e.los_pend_t, 7.5)

	-- From a camera that is not at the origin.
	local f = entry(2, { ax = 11, ay = 2, az = 1 })

	f.d2 = 100
	Sight.dispatch(st, { f }, 1, CAMERA, 1, 2, 1)
	t.same(game_mode.rays[2].direction, { 1, 0, 0 })
	t.eq(game_mode.rays[2].length, 10)
end)

test("at most 8 first rays per frame, in spawn order", function(t)
	local Sight, st, game_mode = new_sight(t)
	local list = {}

	for i = 1, 20 do
		list[i] = entry(i)
	end

	dispatch(Sight, st, list)
	t.eq(seqs(rayed(game_mode)), "1,2,3,4,5,6,7,8")
	t.eq(st.n_first_rays, 8)

	dispatch(Sight, st, list)
	t.eq(seqs(rayed(game_mode, 8)), "9,10,11,12,13,14,15,16", "the ones in flight wait")

	dispatch(Sight, st, list)
	t.eq(seqs(rayed(game_mode, 16)), "17,18,19,20")

	dispatch(Sight, st, list)
	t.eq(game_mode.n_rays, 20, "nothing while every ray is in flight")
end)

test("the local player's own hits get their first ray before the others", function(t)
	local Sight, st, game_mode = new_sight(t)
	local list = {}

	for i = 1, 12 do
		list[i] = entry(i, { rep_local = i == 10 or i == 12 })
	end

	dispatch(Sight, st, list)
	t.eq(seqs(rayed(game_mode)), "1,2,3,4,5,6,10,12")
	t.eq(list[10].rep_local, false, "the mark is used up")
	t.eq(list[12].rep_local, false)

	-- More own hits than rays: spawn order among them.
	local Sight2, st2, game_mode2 = new_sight(t)
	local list2 = {}

	for i = 1, 12 do
		list2[i] = entry(i, { rep_local = i > 2 })
	end

	dispatch(Sight2, st2, list2)
	t.eq(seqs(rayed(game_mode2)), "3,4,5,6,7,8,9,10")
end)

test("one refresh ray per frame with 5 or fewer records that have a result, two with more", function(t)
	for count = 1, 9 do
		local Sight, st, game_mode = new_sight(t)
		local list = {}

		for i = 1, count do
			list[i] = seen(i)
		end

		dispatch(Sight, st, list)
		t.eq(game_mode.n_rays, count > 5 and 2 or 1, count .. " records")
		t.eq(st.n_refresh_rays, game_mode.n_rays)
	end

	-- Records whose ray is in flight still count.
	local Sight, st, game_mode = new_sight(t)
	local list = {}

	for i = 1, 6 do
		list[i] = seen(i, { los_pend = i <= 4 })
	end

	dispatch(Sight, st, list)
	t.eq(seqs(rayed(game_mode)), "5,6")
end)

test("first and refresh rays together: at most 10 per frame", function(t)
	local Sight, st, game_mode = new_sight(t)
	local list = {}

	for i = 1, 30 do
		list[i] = i % 2 == 0 and seen(i) or entry(i)
	end

	dispatch(Sight, st, list)
	t.eq(st.n_first_rays, 8)
	t.eq(st.n_refresh_rays, 2)
	t.eq(game_mode.n_rays, 10)
end)

test("refresh: the most frames in view since the last result first, the nearer one on a tie", function(t)
	local Sight, st, game_mode = new_sight(t)
	local list = {
		seen(1, { los_age = 3, distance = 5 }),
		seen(2, { los_age = 9, distance = 20 }),
		seen(3, { los_age = 9, distance = 7 }),
		seen(4, { los_age = 4, distance = 1 }),
		seen(5, { los_age = 9, distance = 8 }),
		seen(6, { los_age = 1, distance = 2 }),
	}

	dispatch(Sight, st, list)
	t.eq(game_mode.rays[1].args[1].seq, 3)
	t.eq(game_mode.rays[2].args[1].seq, 5)
	t.eq(list[1].los_age, 4, "every listed record counts the frame")
	t.eq(list[3].los_age, 10)
end)

test("a record with a ray in flight gets no other; once the records drop a lost ray it gets a new one", function(t)
	local Sight, st, game_mode = new_sight(t)
	local e = entry(1)

	dispatch(Sight, st, { e })
	dispatch(Sight, st, { e })
	t.eq(game_mode.n_rays, 1)

	-- HealthbarsRecords clears los_pend after 0.5 s without a result.
	e.los_pend = false
	dispatch(Sight, st, { e })
	t.eq(game_mode.n_rays, 2)
end)

test("a stale record gets a first ray and keeps its value until the result", function(t)
	local Sight, st, game_mode = new_sight(t)
	local list = {}

	for i = 1, 6 do
		list[i] = seen(i, { los_age = 50 })
	end

	local stale = seen(7, { los_stale = true, los_blocked = true, los = 0.3 })

	list[7] = stale
	dispatch(Sight, st, list)
	t.eq(game_mode.rays[1].args[1], stale, "the first ray")
	t.eq(game_mode.n_rays, 3, "and the two refresh rays")
	t.eq(stale.los, 0.3)
	t.eq(stale.los_stale, true)

	game_mode:resolve(1, nil)
	t.eq(stale.los_stale, false)
	t.eq(stale.los_blocked, false)
	t.eq(stale.los, 0.3, "the records fade it from there")
end)

-- ---------------------------------------------------------------------------
-- The refresh period against the world-marker element's
-- ---------------------------------------------------------------------------

-- The world-marker element's schedule for E markers drawn every frame: every 5th frame
-- (raycasts_frame_delay) the drawn markers are sorted by frames since their last result, the
-- nearer first on a tie, and the first 10 (raycasts_per_frame) get a ray; the result resets the
-- count (hud_element_world_markers.lua:11-23, 246-249, 485-492, 783-829, 832-859;
-- hud_element_world_markers_settings.lua:6-7). Results come `latency` frames after the ray. Returns
-- the longest gap between two results of one marker after `warm` frames.
local function vanilla_longest_gap(count, latency, frames, warm)
	local counts, last, due, order = {}, {}, {}, {}
	local longest = 0
	local frame_counter = 0

	for i = 1, count do
		counts[i] = 0
		last[i] = false
		due[i] = false
	end

	for frame = 1, frames do
		for i = 1, count do
			if due[i] == frame then
				due[i] = false
				counts[i] = 0

				if last[i] and frame > warm then
					longest = math.max(longest, frame - last[i])
				end

				last[i] = frame
			end
		end

		local allowed = frame_counter == 0

		frame_counter = (frame_counter + 1) % 5

		for i = 1, count do
			counts[i] = counts[i] + 1
			order[i] = i
		end

		if allowed then
			table.sort(order, function(a, b)
				if counts[a] == counts[b] then
					return a < b
				end

				return counts[a] > counts[b]
			end)

			for j = 1, math.min(count, 10) do
				due[order[j]] = frame + latency
			end
		end
	end

	return longest
end

-- The same for Sight: E records in view, each at distance = its seq.
local function sight_longest_gap(t, count, latency, frames, warm)
	local Sight, st, game_mode = new_sight(t)
	local list = {}
	local last = {}
	local resolved = 0
	local longest = 0
	local cast_frame = {}

	for i = 1, count do
		list[i] = entry(i)
	end

	for frame = 1, frames do
		Sight.set_time(st, frame)

		for i = resolved + 1, game_mode.n_rays do
			if cast_frame[i] + latency > frame then
				break
			end

			local e = game_mode.rays[i].args[1]

			game_mode:resolve(i, nil)

			if last[e] and frame > warm then
				longest = math.max(longest, frame - last[e])
			end

			last[e] = frame
			resolved = i
		end

		local before = game_mode.n_rays

		dispatch(Sight, st, list)

		for i = before + 1, game_mode.n_rays do
			cast_frame[i] = frame
		end
	end

	return longest
end

test("no record with a result waits longer for a new one than its world marker would", function(t)
	local latency = 2

	for count = 1, 40 do
		local vanilla = vanilla_longest_gap(count, latency, 400, 100)
		local sight = sight_longest_gap(t, count, latency, 400, 100)
		local rays = count > 5 and 2 or 1

		t.ok(sight <= vanilla, string.format("%d records: %d frames, world markers %d", count, sight, vanilla))
		t.ok(sight <= math.max(math.ceil(count / rays), latency),
			string.format("%d records: %d frames", count, sight))
	end
end)

-- ---------------------------------------------------------------------------
-- Results
-- ---------------------------------------------------------------------------

test("a result: blocked by another unit's actor, clear for the unit's own actors or no hits", function(t)
	local Sight, st, game_mode = new_sight(t)
	local e = entry(1)
	local own = { unit = e.unit }
	local wall = { unit = "wall" }

	Sight.set_time(st, 4)

	local cases = {
		{ nil, false },
		{ {}, false },
		{ { { nil, nil, nil, own } }, false },
		{ { { nil, nil, nil, own }, { nil, nil, nil, wall } }, true },
		{ { { nil, nil, nil, nil }, { nil, nil, nil, wall } }, true },
		{ { { nil, nil, nil, nil } }, false },
	}

	for i = 1, #cases do
		e.los_pend = false
		e.los_age = 9
		e.los_stale = true
		dispatch(Sight, st, { e })
		game_mode:resolve(game_mode.n_rays, cases[i][1])
		t.eq(e.los_blocked, cases[i][2], "case " .. i)
		t.eq(e.los_pend, false)
		t.eq(e.los_age, 0)
		t.eq(e.los_stale, false)
		t.eq(e.los_t, 4)
	end

	t.eq(st.n_results, #cases)
end)

test("settle: the first result sets the line of sight to 0 or 1, later ones leave it to the fade", function(t)
	local Sight, st, game_mode = new_sight(t)
	local clear, blocked = entry(1), entry(2)

	dispatch(Sight, st, { clear, blocked })
	game_mode:resolve(1, nil)
	game_mode:resolve(2, { { nil, nil, nil, { unit = "wall" } } })
	t.eq(clear.los_on, true)
	t.eq(clear.los, 1)
	t.eq(blocked.los_on, true)
	t.eq(blocked.los, 0)

	-- A later result does not jump.
	clear.los_stale = true
	dispatch(Sight, st, { clear })
	game_mode:resolve(3, { { nil, nil, nil, { unit = "wall" } } })
	t.eq(clear.los_blocked, true)
	t.eq(clear.los, 1)

	-- The "fade" policy and los_assume_clear start a record with los_on: no jump either.
	local faded = entry(3, { los_on = true, los = 0.25 })

	dispatch(Sight, st, { faded })
	game_mode:resolve(4, nil)
	t.eq(faded.los, 0.25)
	t.eq(faded.los_blocked, false)
end)

test("los_clear: every result counts as clear while it is set", function(t)
	local env = t.Env.new()
	local Sight = env:load(MOD_DIR .. "HealthbarsSight.lua")
	local dev = { los_clear = true }
	local st = Sight.new({
		Actor_unit = function(actor)
			return actor.unit
		end,
		Vector3 = function(x, y, z)
			return { x, y, z }
		end,
		new_array = function(n)
			return env.G.table.new(n, 0)
		end,
		dev = dev,
	})
	local game_mode = fake_game_mode()
	local wall = { { nil, nil, nil, { unit = "wall" } } }
	local new, held = entry(1), seen(2, { los_blocked = true, los = 0 })

	Sight.attach(st, game_mode)
	held.los_stale = true
	dispatch(Sight, st, { new, held })
	t.eq(game_mode.n_rays, 2, "the rays go out as without it")
	game_mode:resolve(1, wall)
	game_mode:resolve(2, wall)
	t.eq(new.los_blocked, false)
	t.eq(new.los, 1, "a new record settles in clear view")
	t.eq(held.los_blocked, false, "a record with a value fades in from it")
	t.eq(st.n_results, 2)

	dev.los_clear = false
	new.los_stale = true
	dispatch(Sight, st, { new })
	game_mode:resolve(3, wall)
	t.eq(new.los_blocked, true, "off again")
end)

test("a result is ignored after the entry was released, and after the HUD went", function(t)
	local Sight, st, game_mode = new_sight(t)
	local released, kept = entry(1), entry(2)

	dispatch(Sight, st, { released, kept })
	released.gen = released.gen + 1
	game_mode:resolve(1, nil)
	t.eq(released.los_on, false)
	t.eq(released.los_t, -1)
	t.eq(st.n_ignored, 1)

	-- Detach, then a new HUD: the old rays' results are ignored, the new ones count.
	Sight.detach(st)
	game_mode:resolve(2, nil)
	t.eq(kept.los_on, false)
	t.eq(st.n_ignored, 2)

	Sight.attach(st, game_mode)
	kept.los_pend = false
	dispatch(Sight, st, { kept })
	game_mode:resolve(2, nil)
	t.eq(kept.los_on, false, "an old ray of the same entry")
	game_mode:resolve(3, nil)
	t.eq(kept.los_on, true)
	t.eq(st.n_ignored, 3)
end)

test("without a raycast object: one warning, and every listed bar counts as in clear view", function(t)
	local game_mode = fake_game_mode()

	game_mode.fail = true

	local Sight, st, _, warnings = new_sight(t, { game_mode = game_mode })
	local e = entry(1, { rep_local = true })
	local f = seen(2, { los_blocked = true, los = 0.2 })

	t.eq(st.enabled, false)
	t.eq(#warnings, 1)
	dispatch(Sight, st, { e, f })
	t.eq(game_mode.n_rays, 0)
	t.eq(e.los_on, true)
	t.eq(e.los, 1)
	t.eq(f.los_blocked, false)
	t.eq(f.los, 1)
	t.eq(e.rep_local, false)

	Sight.attach(st, game_mode)
	t.eq(#warnings, 1, "warned once")

	-- No game mode manager at all.
	local _, st2, _, warnings2 = new_sight(t, { game_mode = false })

	t.eq(st2.enabled, false)
	t.eq(#warnings2, 1)
end)

-- ---------------------------------------------------------------------------
-- Allocation
-- ---------------------------------------------------------------------------

test("picking, casting and taking results allocates nothing per frame", function(t)
	-- Engine stand-ins that reuse their tables: Vector3 values from a ring, the game mode manager's
	-- queue in fixed slots, one data buffer.
	local vectors = {}

	for i = 1, 16 do
		vectors[i] = { 0, 0, 0 }
	end

	local next_vector = 0
	local function Vector3(x, y, z)
		next_vector = next_vector % 16 + 1

		local v = vectors[next_vector]

		v[1], v[2], v[3] = x, y, z

		return v
	end

	local slots = {}

	for i = 1, 64 do
		slots[i] = { cb = false, e = false, gen = 0 }
	end

	local game_mode = { n = 0, done = 0 }

	function game_mode:create_safe_raycast_object()
		return {}
	end

	function game_mode:add_safe_raycast(_, _, _, _, cb, e, gen)
		self.n = self.n + 1

		local slot = slots[(self.n - 1) % 64 + 1]

		slot.cb, slot.e, slot.gen = cb, e, gen
	end

	local data = { false, false }
	local hits = { { nil, nil, nil, { unit = "wall" } } }

	function game_mode:resolve_all()
		for i = self.done + 1, self.n do
			local slot = slots[(i - 1) % 64 + 1]

			data[1], data[2] = slot.e, slot.gen
			slot.cb(i, data, i % 3 == 0 and hits or nil)
		end

		self.done = self.n
	end

	local Sight, st = new_sight(t, { Vector3 = Vector3, game_mode = game_mode })
	local list = {}

	for i = 1, 80 do
		list[i] = entry(i, { rep_local = false })
	end

	local function frames(count)
		for frame = 1, count do
			Sight.set_time(st, frame / 144)
			game_mode:resolve_all()
			list[frame % 80 + 1].los_stale = true
			list[(frame * 7) % 80 + 1].rep_local = true
			dispatch(Sight, st, list)
		end
	end

	frames(200)
	collectgarbage("collect")
	collectgarbage("stop")
	frames(10)

	local before = collectgarbage("count")

	frames(1000)

	local after = collectgarbage("count")

	collectgarbage("restart")
	t.ok(st.n_results > 1000, "results came back")
	t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 frames")
end)

-- ---------------------------------------------------------------------------
-- With the records (needs the game source)
-- ---------------------------------------------------------------------------

local World

local function world(t, options)
	World = World or dofile(t.root .. "tests/Healthbars/support/records_world.lua")

	return World.new(t, options)
end

local SETTINGS = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3 }

-- One frame of records and sight: results whose ray is two frames old come back first, then the
-- records' update, then the records that would be drawn go to Sight (all in view, 10 m ahead).
local function sight_world(t, options)
	local w = world(t, options)
	local Sight, st, game_mode = new_sight(t)
	local list = {}
	local cast_frame = {}
	local frame_no = 0
	local resolved = 0

	w.sight = st
	w.game_mode = game_mode
	w.blocked = {}

	function w:sight_frame(dt)
		frame_no = frame_no + 1

		for i = resolved + 1, game_mode.n_rays do
			if cast_frame[i] + 2 > frame_no then
				break
			end

			local e = game_mode.rays[i].args[1]

			game_mode:resolve(i, self.blocked[e.unit] and { { nil, nil, nil, { unit = "wall" } } } or nil)
			resolved = i
		end

		self:frame(dt)
		Sight.set_time(st, self.t)

		local n = 0

		for i = 1, self.st.n_recs do
			local e = self.st.recs[i]

			if e.vis > 0 and e.bar_on then
				e.ax, e.ay, e.az, e.d2 = 0, 10, 0, 100
				n = n + 1
				list[n] = e
			end
		end

		local before = game_mode.n_rays

		Sight.dispatch(st, list, n, CAMERA, 0, 0, 0)

		for i = before + 1, game_mode.n_rays do
			cast_frame[i] = frame_no
		end
	end

	function w:sight_frames(count, dt)
		for _ = 1, count do
			self:sight_frame(dt)
		end
	end

	return w, Sight
end

test("records: a new bar stays hidden until its first result, then shows or stays hidden", function(t)
	local w = sight_world(t, { settings = SETTINGS })
	local clear, walled = w:spawn(), w:spawn()

	w.blocked[walled] = true
	w:sight_frame()
	w:hit(clear, 100)
	w:hit(walled, 100)
	w:sight_frame()

	local e, f = w:entry(clear), w:entry(walled)

	t.eq(e.state, w.Records.REC)
	t.eq(e.alpha, 0, "no result yet")
	t.eq(e.los_pend, true)

	w:sight_frame()
	t.eq(e.alpha, 0)

	-- The result arrives at the start of the next frame; that frame's records pass shows it.
	w:sight_frame()
	t.eq(e.los, 1)
	t.eq(e.alpha, 1)
	t.eq(f.los, 0)
	t.eq(f.alpha, 0)

	-- The wall goes: the next refresh fades the bar in at 10/s.
	w.blocked[walled] = nil
	w:sight_frames(4)
	t.ok(f.los > 0 and f.los < 1, "fading in, at " .. f.los)
	w:sight_frames(10)
	t.eq(f.los, 1)
end)

test("records: a bar that comes back after a quiet spell waits for a new result, behind a wall or not", function(t)
	local w = sight_world(t, { settings = SETTINGS })
	local walled, freed = w:spawn(), w:spawn()

	-- The first starts in clear view, the second behind a wall.
	w.blocked[freed] = true
	w:sight_frame()
	w:hit(walled, 100)
	w:hit(freed, 100)
	w:sight_frames(4)

	local a, b = w:entry(walled), w:entry(freed)

	t.eq(a.alpha, 1)
	t.eq(b.alpha, 0)

	-- Window, fade and the hysteresis second: both are candidates again, with no rays since.
	w:sight_frames(400)
	t.eq(a.state, w.Records.CAND)
	t.eq(b.state, w.Records.CAND)

	-- Meanwhile a wall went up before the first, and the second came out. A teammate hits both.
	w.blocked[walled] = true
	w.blocked[freed] = nil
	w:hit(walled, 100)
	w:hit(freed, 100)

	local walled_shown, freed_hidden = 0, 0

	for _ = 1, 20 do
		w:sight_frame()

		if a.alpha > 0 then
			walled_shown = walled_shown + 1
		end

		if b.alpha < 1 then
			freed_hidden = freed_hidden + 1
		end
	end

	t.eq(walled_shown, 0, "the bar behind the new wall never shows")
	t.eq(freed_hidden, 2, "the bar out of cover shows with its result, two frames after the ray")
end)

test("records: the local player's own hit gets the first ray even behind others", function(t)
	local w = sight_world(t, { settings = SETTINGS })
	local units = {}

	for i = 1, 12 do
		units[i] = w:spawn()
	end

	w:sight_frame()

	for i = 1, 12 do
		w:hit(units[i], 100, i == 12 and { attacker = w.player, attack_type = "ranged" } or nil)
	end

	w:sight_frame()

	local own = w:entry(units[12])
	local first = {}

	for i = 1, w.game_mode.n_rays do
		first[w.game_mode.rays[i].args[1]] = true
	end

	t.eq(w.game_mode.n_rays, 8)
	t.ok(first[own], "the own hit is in the first batch")
	t.eq(own.rep_local, false)
	t.eq(own.alpha, 0, "and gets no head start beyond the ray")
end)

test("records: a ray lost for 0.5 s is cast again", function(t)
	local w = sight_world(t, { settings = SETTINGS })
	local unit = w:spawn()

	w:sight_frame()
	w:hit(unit, 100)

	-- The game mode manager never answers.
	w.game_mode.resolve = function() end
	w:sight_frame()
	t.eq(w.game_mode.n_rays, 1)
	w:run(0.45)
	w:sight_frame()
	t.eq(w.game_mode.n_rays, 1)
	w:run(0.1)
	w:sight_frame()
	t.eq(w.game_mode.n_rays, 2)
end)

return tests
