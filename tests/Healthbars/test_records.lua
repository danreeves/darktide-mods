-- HealthbarsRecords.lua on its own, in a small game (support/records_world.lua): which enemies are
-- tracked, when health is read, the attack report ring, deaths, the pool and the containers. The
-- twin driver (test_r_parity.lua) checks what a record shows against the marker.

local World

local function world(t, options)
	World = World or dofile(t.root .. "tests/Healthbars/support/records_world.lua")

	return World.new(t, options)
end

local DEFAULT_SETTINGS = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3 }

local function settings(overrides)
	local result = {}

	for k, v in pairs(DEFAULT_SETTINGS) do
		result[k] = v
	end

	for k, v in pairs(overrides or {}) do
		result[k] = v
	end

	return result
end

local function keys(tbl)
	local result = {}

	for k in pairs(tbl) do
		result[#result + 1] = tostring(k)
	end

	table.sort(result)

	return table.concat(result, ",")
end

local function count_live(st)
	local count = 0

	for _ in pairs(st.by_unit) do
		count = count + 1
	end

	return count
end

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

-- ---------------------------------------------------------------------------
-- Gates and seeding
-- ---------------------------------------------------------------------------

test("nothing is tracked while detached, inactive or for a disabled or unknown breed", function(t)
	local w = world(t, { settings = settings() })
	local Records = w.Records

	w:detach()
	w:spawn()
	t.eq(w.st.n_cands, 0, "detached")

	w:attach()
	w.env.mod._inactive_outside_psykhanium = true
	Records.read_settings(w.cfg, w.env.mod)
	w:spawn()
	t.eq(w.st.n_cands, 0, "only active in the Psykhanium")

	w.env.mod._inactive_outside_psykhanium = nil
	w.env.mod._psykhanium_vanilla_only = true
	Records.read_settings(w.cfg, w.env.mod)
	w:spawn()
	t.eq(w.st.n_cands, 0, "Psykhanium vanilla only")

	w.env.mod._psykhanium_vanilla_only = nil
	Records.read_settings(w.cfg, w.env.mod)
	w:spawn({ features = { enabled = false } })
	t.eq(w.st.n_cands, 0, "breed disabled")

	local unit = w:spawn({ no_hook = true })

	t.eq(Records.spawn(w.st, unit, w.units[unit].extension, nil), nil, "breed without features")

	w:spawn()
	t.eq(w.st.n_cands, 1, "an enabled breed")
end)

test("a new enemy is read at the next update, and damage before that is not a hit", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()
	local e = w:entry(unit)

	t.eq(e.seeded, false)
	t.eq(w.st.n_seed, 1)

	w:hit(unit, 250)
	w:frame()
	t.eq(e.seeded, true)
	t.eq(e.max_health, 1000)
	t.eq(e.damage, 250)
	t.eq(e.state, w.Records.CAND, "no window for damage before the first read")
	t.eq(e.window, -1)
	t.eq(w.st.n_seed, 0)
end)

test("a horde spawned in one frame is seeded at the next update, so a hit after it shows on every enemy", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, { settings = settings(), is_server = is_server })
		local units = {}

		w:frame()

		-- More enemies than any per-frame budget, all from the init hook between two updates.
		for i = 1, 200 do
			units[i] = w:spawn()
		end

		-- Damage before the first read is the baseline, as for every marker.
		w:hit(units[200], 100)
		w:frame()
		t.eq(w.st.n_seed, 0, where .. ": every enemy was seeded")

		for i = 1, 200 do
			t.eq(w:entry(units[i]).seeded, true, where .. ": seeded " .. i)
		end

		t.eq(w:entry(units[200]).state, w.Records.CAND, where .. ": damage before the first read")

		-- A grenade hits all of them before the next update: every one opens its window, as every
		-- marker took its baseline at its first update. The watch list reads 32 reported enemies a
		-- frame, so the last ones open theirs a few frames later.
		for i = 1, 200 do
			w:hit(units[i], 100)
		end

		w:frames(8)

		for i = 1, 200 do
			local e = w:entry(units[i])

			t.eq(e.state, w.Records.REC, where .. ": record " .. i)
			t.ok(e.window >= 0, where .. ": window of " .. i)
		end

		w:check_invariants(t, { after_update = true })
	end
end)

test("a client reads max health once and the host's seeding makes no engine read", function(t)
	local host = world(t, { settings = settings() })

	host:spawn({ shield = { 100, 100 } })
	host.reads.field = 0
	host:frame()
	t.eq(host.reads.field, 2, "only the shield's two fields")

	local client = world(t, { settings = settings(), is_server = false })
	local unit = client:spawn()

	client:frame()
	t.eq(client.reads.max_health, 1)
	t.eq(client.reads.damage_taken, 1)
	client:hit(unit, 100)
	client:frames(120)
	t.eq(client.reads.max_health, 1, "max health is read once")
end)

test("an enemy the scan or the resync tracks is read at once, so a hit before the next update shows", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, { settings = settings(), is_server = is_server })

		-- A new HUD in a running game.
		w.t = 1000
		w:detach()
		w:attach()

		-- Damage from before is the baseline, as a re-created marker takes it in on_enter.
		local scanned = w:spawn({ seed_now = true, damage = 200 })
		local e = w:entry(scanned)

		t.eq(e.seeded, true, where .. ": read at once")
		t.eq(e.damage, 200)
		t.eq(w.st.n_seed, 0)

		-- A hit before the first update, with its report: the change shows.
		w:hit(scanned, 100)
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.eq(e.damage, 300)
		t.ok(e.window > 4.9, where .. ": the window is open")

		-- An enemy from the init hook still takes over what it got before its first read.
		local spawned = w:spawn()

		w:hit(spawned, 100)
		w:frame()
		t.eq(w:entry(spawned).state, w.Records.CAND, where .. ": the init hook's enemy")

		-- A client never reads an extension that is not the unit's own.
		if not is_server then
			local other = w:spawn({ no_hook = true })

			t.eq(w.Records.spawn(w.st, other, {}, w.features, true), nil)
			t.eq(w:entry(other), nil)
		end
	end
end)

test("lane B reads at most 32 candidates a frame after a HUD is created and after it was hidden", function(t)
	local dt = 1 / 60
	local w = world(t, { settings = settings(), is_server = false })

	-- A new HUD in a running game: the attach scan reads 150 enemies at once.
	w.t = 1000
	w:detach()
	w:attach()

	for _ = 1, 150 do
		w:spawn({ seed_now = true })
	end

	t.eq(w.reads.damage_taken, 150)

	local function reads_in_frame()
		local before = w.reads.damage_taken

		w:frame(dt)

		return w.reads.damage_taken - before
	end

	-- The first update reads them at the sweep's rate, not all again as overdue.
	t.ok(reads_in_frame() <= math.ceil(150 * dt / 0.2), "the first frame")
	w:run(0.5, dt)

	for i = 1, w.st.n_cands do
		t.ok(w.t - w.st.cands[i].probe_t <= 0.25, "every candidate read within 0.25 s")
	end

	-- The HUD was hidden for 0.3 s (the tactical overlay): every candidate is overdue, and they are
	-- read 32 a frame.
	local hidden_at = w.t

	w.t = w.t + 0.3

	local most = 0

	for _ = 1, 5 do
		local reads = reads_in_frame()

		most = reads > most and reads or most
	end

	t.eq(most, 32)

	for i = 1, w.st.n_cands do
		t.ok(w.st.cands[i].probe_t > hidden_at, "every candidate read within 5 frames")
	end

	-- Enemies from the init hook before a new HUD's first update are all seeded in it, as each
	-- marker reads its unit at its first update; lane B then reads at its rate.
	w:detach()
	w:attach()

	for _ = 1, 100 do
		w:spawn()
	end

	local seeds = w.st.n_seeds
	local before = w.reads.damage_taken

	w:frame(dt)
	t.eq(w.st.n_seeds - seeds, 100, "seeds in the first frame")
	t.eq(w.st.n_seed, 0)
	t.ok(w.reads.damage_taken - before <= 100 + math.ceil(100 * dt / 0.2), "reads in the first frame")
end)

-- ---------------------------------------------------------------------------
-- The attack report ring
-- ---------------------------------------------------------------------------

test("a report on a candidate reads it at once on the host and promotes it on a change", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()

	local e = w:entry(unit)

	w:hit(unit, 100)
	w:frame()
	t.eq(e.state, w.Records.REC)
	t.eq(e.damage, 100)
	t.eq(e.window, 5 - 1 / 60)
	t.eq(w.st.n_watch, 0, "off the watch list")

	-- A report without a change: one read, then off the list.
	local other = w:spawn()

	w:frame()
	w:report(other)
	w:frame()
	t.eq(w:entry(other).state, w.Records.CAND)
	t.eq(w.st.n_watch, 0)
end)

test("a client watches a reported candidate at +0, +0.1 and +0.3 s", function(t)
	local w = world(t, { settings = settings(), is_server = false })
	local unit = w:spawn()

	w:frame()
	w.reads.damage_taken = 0

	w:report(unit)
	w:frame(0.05)
	t.eq(w.reads.damage_taken, 1, "+0")
	t.eq(w.st.n_watch, 1)
	w:frame(0.08)
	t.eq(w.reads.damage_taken, 1)
	w:frame(0.03)
	t.eq(w.reads.damage_taken, 2, "+0.1")
	t.eq(w.st.n_watch, 1, "still watched for +0.3")
	w:frame(0.1)
	t.eq(w.reads.damage_taken, 2)

	-- The health field arrives after the report: the +0.3 s checkpoint finds it.
	w:health(unit).damage = 300
	w:frame(0.1)
	t.eq(w:entry(unit).state, w.Records.REC, "+0.3")
	t.eq(w.st.n_watch, 0)
end)

test("a client reads a reported record every frame for 0.35 s, 0.1 s after the change", function(t)
	local w = world(t, { settings = settings(), is_server = false })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	t.eq(e.state, w.Records.REC)

	-- Past lane A's first read.
	w:run(0.5)
	w:report(unit)
	w:frame()
	t.near(e.read_until, w.t + 0.35, 1e-9)

	local start = w.reads.damage_taken

	w:health(unit).damage = 200
	w:frame()
	t.eq(w.reads.damage_taken, start + 1)
	t.near(e.read_until, w.t + 0.1, 1e-9, "shortened once the change is seen")
	t.eq(e.damage, 200)

	-- Reads go on every frame until the shortened window ends, then every 0.1 s.
	w:frames(5)
	t.eq(w.reads.damage_taken, start + 6)

	local before = w.reads.damage_taken

	w:run(1)
	t.ok(w.reads.damage_taken - before >= 9 and w.reads.damage_taken - before <= 11,
		"lane A reads every 0.1 s: " .. (w.reads.damage_taken - before))
end)

test("reports without a tracked unit are ignored, and the local player's own hits are marked", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:report(nil)
	w:report("someone_else")
	w:frame()
	t.eq(w.st.n_reports, 0)

	w:report(unit, { attacker = "player", attack_type = "explosion" })
	w:frame()
	t.eq(w:entry(unit).rep_local, false, "an explosion is not a melee or ranged hit")
	w:report(unit, { attacker = "teammate", attack_type = "melee" })
	w:frame()
	t.eq(w:entry(unit).rep_local, false)
	w:report(unit, { attacker = "player", attack_type = "ranged", weakspot = true, critical = true })
	w:frame()

	local e = w:entry(unit)

	t.eq(e.rep_local, true)
	t.eq(e.hit_ws, true)
	t.eq(e.hit_crit, true)
	t.eq(e.hit_t, w.t)
end)

test("more than 256 new reports are skipped and the sweep is boosted", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()

	for _ = 1, 300 do
		w:report(unit)
	end

	w:frame()
	t.eq(w.st.n_ring_skips, 1)
	t.eq(w.st.n_reports, 0)
	t.eq(w.st.ring_idx, w.attack_report._write_index)
	t.eq(w.st.n_boosts, 1)

	-- Exactly 256 are read.
	for _ = 1, 256 do
		w:report(unit)
	end

	w:frame()
	t.eq(w.st.n_reports, 256)

	-- One per frame, past the ring's end.
	for _ = 1, 1800 do
		w:report(unit)
		w:frame()
	end

	t.eq(w.st.n_reports, 256 + 1800)
	t.eq(w.st.n_ring_skips, 1)
end)

test("a gap of more than 0.5 s between updates boosts the sweep", function(t)
	local w = world(t, { settings = settings() })

	for _ = 1, 20 do
		w:spawn()
	end

	w:frame()
	w:frame()
	t.eq(w.st.n_boosts, 0)
	w.t = w.t + 0.6
	w:frame()
	t.eq(w.st.n_boosts, 1)
end)

test("a new attack report manager starts at its write index", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:report(unit)
	w.attack_report = { _ring_buffer = w.ring, _write_index = 1000 }
	w:frame()
	t.eq(w.st.ring_idx, 1000)
	t.eq(w.st.n_reports, 0, "the old manager's report is not read from the new one")
end)

test("a manager without the ring fields warns once and doubles the sweep", function(t)
	local w = world(t, { settings = settings(), ring = false })

	for _ = 1, 60 do
		w:spawn()
	end

	w:frames(3, 1 / 30)
	t.eq(#w.warnings, 1)
	t.eq(w.st.ring_ok, false)

	-- 60 candidates in 0.1 s: half a sweep at the normal rate, a full one doubled.
	local probes = w.st.n_probes

	w:frames(3, 1 / 30)
	t.eq(w.st.n_probes - probes, 60)

	w:detach()
	w:attach()
	w:frames(2)
	t.eq(#w.warnings, 1, "one warning per records state")
end)

-- ---------------------------------------------------------------------------
-- The sweep (lane B)
-- ---------------------------------------------------------------------------

test("a change without a report is found within 0.25 s", function(t)
	for _, dt in ipairs({ 1 / 30, 1 / 60, 1 / 144 }) do
		local w = world(t, { settings = settings() })
		local units = {}

		for i = 1, 100 do
			units[i] = w:spawn()
		end

		w:frame(dt)
		w:run(0.5, dt)

		for i = 1, 100, 7 do
			w:hit(units[i], 50, { no_report = true })
		end

		w:run(0.25, dt)

		for i = 1, 100, 7 do
			t.eq(w:entry(units[i]).state, w.Records.REC, "dt " .. dt .. ", enemy " .. i)
		end
	end
end)

test("the sweep reads each candidate about once per 0.2 s on a client", function(t)
	local w = world(t, { settings = settings(), is_server = false })

	for _ = 1, 80 do
		w:spawn()
	end

	w:frame()
	w:run(1)

	local reads = w.reads.damage_taken

	w:run(2)

	-- 80 candidates, 10 sweeps.
	local per_second = (w.reads.damage_taken - reads) / 2

	t.ok(per_second >= 390 and per_second <= 410, "reads per second " .. per_second)
end)

test("the sweep visits every candidate within 0.25 s while candidates come and go", function(t)
	for _, dt in ipairs({ 1 / 30, 1 / 144 }) do
		local w = world(t, { settings = settings() })
		local units = {}
		local rng = 99

		local function random(n)
			rng = rng * 16807 % 2147483647

			return rng % n + 1
		end

		for i = 1, 60 do
			units[i] = w:spawn()
		end

		w:frame(dt)

		for _ = 1, math.floor(3 / dt) do
			if random(4) == 1 then
				units[#units + 1] = w:spawn()
			end

			if random(5) == 1 then
				local unit = units[random(#units)]

				if w.G.ALIVE[unit] then
					w:delete(unit)
				end
			end

			w:frame(dt)

			local st = w.st

			for i = 1, st.n_cands do
				local e = st.cands[i]

				t.ok(w.t - e.probe_t <= 0.25, string.format("dt %.4f: unvisited for %.3f s", dt, w.t - e.probe_t))
			end
		end
	end
end)

-- ---------------------------------------------------------------------------
-- Deaths, removals and reused unit handles
-- ---------------------------------------------------------------------------

test("a host death: unit_died, post-kill and DPS timers, removal and release", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 300)
	w:frame()

	local e = w:entry(unit)

	w:run(0.5)
	w:kill(unit)
	w:frame()
	t.eq(e.dying, true)
	t.eq(e.pk_t, 2)
	t.eq(e.dps_t, 3)
	t.eq(e.remove_t, 3)
	t.eq(e.damage, 1000)

	w:run(2.95)
	t.eq(e.remove, false)

	local frames = 0

	while not e.remove do
		w:frame()
		frames = frames + 1
		t.ok(frames < 10)
	end

	t.eq(w:entry(unit), e, "drawn once more in the frame it is removed")
	w:frame()
	t.eq(w:entry(unit), nil, "released the frame after")
	t.eq(e.state, w.Records.FREE)
end)

test("a client death with the extension stripped and no unit_died is still a death", function(t)
	local w = world(t, { settings = settings(), is_server = false })
	local record = w:spawn()
	local candidate = w:spawn()

	w:frame()
	w:hit(record, 300)
	w:frame()
	w:run(0.2)

	local e_record = w:entry(record)
	local e_candidate = w:entry(candidate)

	w:kill(record, { strip = true })
	w:kill(candidate, { strip = true })
	w:run(0.3)

	t.eq(e_record.dying, true, "the record")
	t.eq(e_record.state, w.Records.REC)
	t.ok(e_record.pk_t > 0 and e_record.dps_t > 0)
	t.eq(e_candidate.dying, true, "the candidate is promoted to show its post-kill bar")
	t.eq(e_candidate.state, w.Records.REC)
	t.ok(e_candidate.pk_t > 0 and e_candidate.dps_t > 0)
end)

test("a death that unit_died did not name is still a death while the extension stays", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { settings = settings(), is_server = is_server })
		local record, candidate = w:spawn(), w:spawn()

		w:frame()
		w:hit(record, 300)
		w:frame()
		w:kill(record, { no_event = true })
		w:kill(candidate, { no_event = true })
		w:run(0.3)
		t.eq(w:entry(record).dying, true)
		t.ok(w:entry(record).pk_t > 0)
		t.eq(w:entry(candidate).dying, true, "the candidate shows its post-kill bar")
		t.eq(w:entry(candidate).state, w.Records.REC)
	end
end)

test("a client never reads a health extension that is no longer the unit's", function(t)
	local w = world(t, { settings = settings(), is_server = false })
	local record, candidate = w:spawn(), w:spawn()

	w:frame()
	w:hit(record, 300)
	w:frame()

	-- Another extension in place without an init hook; the world's getters of the tracked one
	-- now fail the test.
	for _, unit in ipairs({ record, candidate }) do
		w.env.units[unit].health_system = { damage_taken = function() return 0 end }
	end

	w:run(0.5)
	t.eq(w:entry(record), nil)
	t.eq(w:entry(candidate), nil)
end)

test("no health getter runs once HEALTH_ALIVE is cleared", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { settings = settings(), is_server = is_server })
		local a, b, c = w:spawn(), w:spawn(), w:spawn()

		w:frame()
		w:hit(a, 100)
		w:frame()
		-- The world's extensions raise an error on a read after this.
		w:kill(a)
		w:kill(b)
		w:kill(c, { no_event = true })
		w:report(b)
		w:run(4)
		t.eq(w.st.n_recs + w.st.n_cands, 0)
	end
end)

test("a candidate death that would draw nothing is released at once", function(t)
	local w = world(t, { settings = settings({ post_kill_display_duration = 0, show_dps = false }) })

	local function killed_candidate(options)
		local unit = w:spawn(options)

		w:frame()
		w:kill(unit)
		w:frame()

		return w:entry(unit)
	end

	t.eq(killed_candidate(), nil, "post-kill 0, no DPS report")

	-- R1 draws no DPS report: a record kept for it would draw nothing for its 3 s.
	w:set("show_dps", true)
	t.eq(killed_candidate(), nil, "post-kill 0, DPS report on")

	-- Once the renderer draws the report (R2), the candidate is kept for the report's time, without
	-- the bar.
	w.st.draws_dps = true

	local e = killed_candidate()

	t.eq(e.state, w.Records.REC)
	t.eq(e.pk_visible, false)
	t.eq(e.bar_on, false)
	t.ok(e.dps_t > 0)
	w.st.draws_dps = false

	-- A post-kill bar draws nothing while the bar is off, by the setting or for the breed.
	w:set("post_kill_display_duration", 2)
	w:set("show_bar", false)
	t.eq(killed_candidate(), nil, "show_bar off")
	w:set("show_bar", true)
	t.eq(killed_candidate({ features = { enabled = true, show_healthbar = false, show_dps = true } }), nil,
		"the breed's bar off")

	-- With the bar on, the dead bar shows for the post-kill time.
	e = killed_candidate()
	t.eq(e.state, w.Records.REC)
	t.eq(e.bar_on, true)
	t.eq(e.pk_t, 2)

	-- A record keeps its death as before: its timers run whatever R1 draws.
	w:set("post_kill_display_duration", 0)

	local unit = w:spawn()

	w:frame()
	w:hit(unit, 100)
	w:frame()
	w:kill(unit)
	w:frame()
	t.eq(w:entry(unit).dying, true)
	t.ok(w:entry(unit).dps_t > 0)
end)

test("a unit deleted or left without a death is released, with no getter", function(t)
	local w = world(t, { settings = settings() })
	local a, b, c, d = w:spawn(), w:spawn(), w:spawn(), w:spawn()

	w:frame()
	w:hit(a, 100)
	w:hit(c, 100)
	w:frame()
	w:delete(a)
	w:delete(b)
	w:remove_extension(c)
	w:remove_extension(d)
	w:frame()
	t.eq(w:entry(a), nil, "a deleted record")
	t.eq(w:entry(c), nil, "a record whose extension went without a death")
	w:run(0.25)
	t.eq(w:entry(b), nil, "a deleted candidate")
	t.eq(w:entry(d), nil, "a candidate whose extension went")
end)

test("a reused unit handle gets a fresh entry, also for a disabled breed", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn({ unit = "handle" })

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local old = w:entry(unit)
	local gen = old.gen

	-- The engine reuses the handle for a new enemy; its init hook runs before anything else.
	w:spawn({ unit = "handle" })
	t.eq(old.gen, gen + 1, "the stale entry was released")

	local fresh = w:entry(unit)

	t.ok(fresh ~= nil)
	t.eq(fresh.seeded, false)
	t.eq(fresh.damage, 0)

	-- Again, with a breed that is not shown: the stale entry still goes and no getter runs.
	w:frame()
	w:spawn({ unit = "handle", features = { enabled = false } })
	t.eq(w:entry(unit), nil)
	w:frames(30)
end)

-- ---------------------------------------------------------------------------
-- Records: hysteresis, order, shields, line of sight
-- ---------------------------------------------------------------------------

test("a record goes back to the candidates after a second with nothing to show", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	w:run(5.2)
	t.eq(e.state, w.Records.REC, "fading")
	t.ok(e.fade > 0)
	w:run(0.2)
	t.eq(e.window, -1)
	t.eq(e.fade, -1)
	w:run(0.9)
	t.eq(e.state, w.Records.REC, "not yet")
	w:run(0.2)
	t.eq(e.state, w.Records.CAND)
	t.ok(e.logic ~= false, "the bar logic stays for the next promotion")
	t.eq(e.alpha, 0)
end)

test("a record that comes back trails the ghost from its health before the hit", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 200)
	w:frame()
	w:run(7)

	local e = w:entry(unit)

	t.eq(e.state, w.Records.CAND)

	w:hit(unit, 400)
	w:frame()
	t.eq(e.state, w.Records.REC)
	t.near(e.fh, 0.4, 1e-12, "health jumps down")
	t.ok(e.fg > 0.7 and e.fg <= 0.8, "the ghost starts at 0.8: " .. e.fg)
	t.ok(e.w_g > 0, "the ghost is drawn")
	w:run(0.1)
	t.near(e.fg, 0.4, 1e-12, "and drains over 0.08 s")
end)

-- Counts the updates of the bar logic, the world's own copy of the game's class. Returns a function
-- that runs one frame and returns the updates in it.
local function counting_logic_updates(w)
	local Logic = w.st.HudHealthBarLogic
	local update = Logic.update
	local calls = 0

	Logic.update = function(self, dt, t_, bar_progress, bar_max_progress)
		calls = calls + 1

		return update(self, dt, t_, bar_progress, bar_max_progress)
	end

	return function()
		calls = 0
		w:frame()

		return calls
	end
end

test("a settled bar logic is updated again only when the health changes", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()
	local e
	local step = counting_logic_updates(w)

	-- One update per frame while the logic gives fractions, until it settles.
	local function settle(what)
		local frames = 0

		while not e.settled do
			t.eq(step(), 1, what .. ": one update per frame while animating")
			frames = frames + 1
			t.ok(frames < 300, what .. ": settles")
		end
	end

	-- No update for `frames` frames, and the same geometry.
	local function quiet(what, frames)
		local fh, fg, w_h, w_g, off_cap = e.fh, e.fg, e.w_h, e.w_g, e.off_cap

		for _ = 1, frames do
			t.eq(step(), 0, what .. ": settled at the same health")
		end

		t.eq(e.settled, true, what)
		t.same({ e.fh, e.fg, e.w_h, e.w_g, e.off_cap }, { fh, fg, w_h, w_g, off_cap }, what)
	end

	w:frame()
	w:hit(unit, 300)
	t.eq(step(), 2, "promotion: the new logic's first update, then the records pass's")
	e = w:entry(unit)
	t.eq(e.state, w.Records.REC)
	t.eq(e.settled, false)
	settle("the first hit")
	quiet("after the first hit", 60)

	w:hit(unit, 100)
	t.eq(step(), 1, "a hit")
	t.eq(e.settled, false)
	settle("the second hit")
	quiet("after the second hit", 60)

	w:heal(unit, 50)
	t.eq(step(), 1, "a heal")
	settle("the heal")
	quiet("after the heal", 60)
	t.near(e.fh, 0.65, 1e-12)

	-- Back to the candidates; the logic stays and is given the new health at the next promotion.
	w:run(7)
	t.eq(e.state, w.Records.CAND)
	w:hit(unit, 150)
	t.eq(step(), 1, "a promotion with the logic kept")
	t.eq(e.state, w.Records.REC)
	settle("the hit that promoted")
	quiet("after the hit that promoted", 30)

	-- A death takes the health to 0.
	w:kill(unit)
	t.eq(step(), 1, "the death")
	t.eq(e.dying, true)
	settle("the death")
	quiet("while dying", 30)
	t.eq(e.fh, 0)
end)

test("a record promoted without a hit updates its new bar logic once more, then leaves it", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()
	local step = counting_logic_updates(w)

	w:frame()
	w.dev.force_visible = true
	t.eq(step(), 2, "the new logic's first update, then the records pass's")

	local e = w:entry(unit)

	t.eq(e.state, w.Records.REC)
	t.eq(e.settled, true, "the second update gave no fractions")
	t.eq(e.fh, 1)

	for _ = 1, 60 do
		t.eq(step(), 0)
	end
end)

test("records stay in spawn order through promotions and demotions", function(t)
	local w = world(t, { settings = settings() })
	local units = {}
	local rng = 5

	for i = 1, 40 do
		units[i] = w:spawn()
	end

	w:frame()

	for _ = 1, 800 do
		rng = rng * 16807 % 2147483647

		if rng % 3 == 0 then
			w:hit(units[rng % 40 + 1], 1)
		end

		w:frame(0.05)

		local recs = w.st.recs

		for i = 2, w.st.n_recs do
			t.ok(recs[i - 1].seq < recs[i].seq)
		end
	end

	t.ok(w.st.n_demotions > 0)
	t.ok(w.st.n_promotions > w.st.n_demotions)
end)

test("a shield change promotes, and an invalid shield read hides the shield line", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn({ shield = { 100, 100 } })

	w:frame()

	local e = w:entry(unit)

	t.eq(e.shielded, true)
	t.eq(e.shield_frac, 1)

	w:set_shield(unit, 60)
	w:report(unit)
	w:frame()
	t.eq(e.state, w.Records.REC)
	t.eq(e.window, 5 - 1 / 60)
	t.eq(e.w_s, 120 * 0.6)

	w:set_shield(unit, nil)
	w:frame()
	t.eq(e.shield_frac, 0)
	t.eq(e.w_s, 0)
	t.eq(e.shield, 60, "the value is kept for the next comparison")

	-- Back with the same value: no new trigger.
	local window = e.window

	w:set_shield(unit, 60)
	w:frame()
	t.near(e.window, window - 1 / 60, 1e-12)
end)

test("a shield's maximum is read once, its current value at every read", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, { settings = settings(), is_server = is_server })
		local unit = w:spawn({ shield = { 100, 100 } })

		w:frame()
		w:set_shield(unit, 60)
		w:report(unit)
		w:frame()

		local e = w:entry(unit)

		t.eq(e.state, w.Records.REC)
		t.eq(e.shield_frac, 0.6)

		-- The host reads a record's shield every frame, a client in lane A and report windows: one
		-- field each time.
		w.reads.field = 0

		local reads = 0

		for _ = 1, 30 do
			local probes = w.st.n_probes

			w:frame()
			reads = reads + w.st.n_probes - probes
		end

		t.eq(w.reads.field, reads, where .. ": one field per read")
		t.ok(reads >= 3, where .. ": the shield was read")

		-- A maximum that could not be read is read again, and the shield line waits for it.
		local late = w:spawn({ shield = { 100, nil } })

		w:frame()
		t.eq(w:entry(late).shield_frac, 0, where .. ": no shield line without a maximum")
		w.env.game_objects[w.game_object_ids[late]].shield_max_health = 200
		w:run(0.25)
		t.eq(w:entry(late).shield_frac, 0.5, where)
	end
end)

test("line of sight at promotion: settle, a fresh result, an old one, fade, assume clear", function(t)
	-- settle: hidden until the first result.
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	t.eq(e.los, 0)
	t.eq(e.los_on, false)
	t.eq(e.alpha, 0)

	-- A result (HealthbarsSight's job) snaps it; then it fades at 10/s.
	e.los_on = true
	e.los_blocked = false
	e.los = 1
	e.los_t = w.t
	w:frame()
	t.eq(e.alpha, 1)
	e.los_blocked = true
	w:frame(0.05)
	t.near(e.los, 0.5, 1e-12)

	-- A fresh result (< 1 s) is kept when the record comes back.
	w:run(6.5)
	t.eq(e.state, w.Records.CAND)
	e.los_t = w.t - 0.5
	e.los = 0.25
	w:hit(unit, 100)
	w:frame()
	t.eq(e.los_blocked, true)
	t.eq(e.los_stale, false)
	t.near(e.los, 0.25 - 10 / 60, 1e-12)

	-- An old result is no better than none: hidden until a new one, which the stale flag asks for.
	w:run(7)
	t.eq(e.state, w.Records.CAND)
	e.los_blocked = false
	e.los = 1
	w:hit(unit, 100)
	w:frame()
	t.eq(e.los_stale, true)
	t.eq(e.los_on, false)
	t.eq(e.los, 0)
	t.eq(e.alpha, 0)

	-- fade: a new record fades in from 0.
	local fw = world(t, { settings = settings(), los_policy = "fade" })
	local fu = fw:spawn()

	fw:frame()
	fw:hit(fu, 100)
	fw:frame()
	t.near(fw:entry(fu).los, 10 / 60, 1e-12)

	-- fade: an old result is held until the new one, as a marker keeps its value.
	local fe = fw:entry(fu)

	fe.los_t = fw.t
	fw:run(7)
	t.eq(fe.state, fw.Records.CAND)
	t.eq(fe.los, 1)
	fw:hit(fu, 100)
	fw:frame()
	t.eq(fe.los_stale, true)
	t.eq(fe.los_on, true)
	t.eq(fe.los, 1)

	-- los_assume_clear: a new record starts at 1.
	local cw = world(t, { settings = settings() })
	local cu = cw:spawn()

	cw.dev.los_assume_clear = true
	cw:frame()
	cw:hit(cu, 100)
	cw:frame()
	t.eq(cw:entry(cu).los, 1)
	t.eq(cw:entry(cu).alpha, 1)
end)

test("a quiet record with an old result hides until a new one when its window opens; a fading one does not", function(t)
	local w = world(t, { settings = settings() })
	local quiet, fading = w:spawn(), w:spawn()

	w:frame()
	w:hit(quiet, 100)
	w:frame()

	local q = w:entry(quiet)

	-- Its first result: clear (HealthbarsSight's job).
	q.los_on, q.los_blocked, q.los, q.los_t = true, false, 1, w.t

	-- The window and the fade run out; within its hysteresis second it shows nothing.
	w:run(5.5)
	t.eq(q.state, w.Records.REC)
	t.eq(q.vis, 0)

	w:hit(quiet, 100)
	w:frame()
	t.eq(q.los_stale, true)
	t.eq(q.los_on, false, "hidden until the new result")
	t.eq(q.alpha, 0)

	-- A record fading out was in the ray lists while it showed: it keeps its value.
	w:hit(fading, 100)
	w:frame()

	local f = w:entry(fading)

	f.los_on, f.los_blocked, f.los, f.los_t = true, false, 1, w.t
	w:run(5.1)
	t.ok(f.fade >= 0 and f.vis > 0, "fading")
	w:hit(fading, 100)
	w:frame()
	t.eq(f.los_stale, true)
	t.eq(f.los_on, true)
	t.eq(f.los, 1)
	-- The hit during the fade-out keeps it fading (Q1), still drawn.
	t.ok(f.alpha > 0)
end)

test("a ray without a result for 0.5 s is no longer pending", function(t)
	local w = world(t, { settings = settings() })
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	e.los_pend = true
	e.los_pend_t = w.t
	w:run(0.49)
	t.eq(e.los_pend, true)
	w:run(0.03)
	t.eq(e.los_pend, false)
end)

test("force_visible promotes every seeded candidate and holds the window open", function(t)
	local w = world(t, { settings = settings() })

	for _ = 1, 10 do
		w:spawn()
	end

	w:frame()
	w.dev.force_visible = true
	w:frame()
	t.eq(w.st.n_recs, 10)
	t.eq(w.st.n_cands, 0)
	w:run(10)
	t.eq(w.st.n_recs, 10)
	t.eq(w.st.n_want, 10)

	for i = 1, 10 do
		t.ok(w.st.recs[i].window >= 0.9)
	end

	w.dev.force_visible = false
	w:run(3)
	t.eq(w.st.n_recs, 0)
end)

test("a disabled breed's records and candidates are released", function(t)
	local w = world(t, { settings = settings() })
	local a, b = w:spawn(), w:spawn()

	w:frame()
	w:hit(a, 100)
	w:frame()
	w.features.enabled = false
	w:frame()
	t.eq(w:entry(a), nil, "the record, in the next records pass")
	w:run(0.25)
	t.eq(w:entry(b), nil, "the candidate, in the sweep")
end)

test("the settings snapshot follows the marker's rules", function(t)
	local w = world(t, { settings = {} })
	local cfg = w.cfg

	t.eq(cfg.active, true)
	t.eq(cfg.full_debug, false)
	t.eq(cfg.show_bar, false)
	t.eq(cfg.show_dps, false)
	t.eq(cfg.post_kill, 1, "an unset post-kill time is 1 s, as the marker's")
	t.eq(cfg.dps_dur, 3)
	t.eq(cfg.show_numbers, false)
	t.eq(cfg.show_label, false)
	t.eq(cfg.text, false, "no text can show")

	w:set("post_kill_display_duration", 25)
	t.eq(cfg.post_kill, 10)
	w:set("dps_report_duration", -1)
	t.eq(cfg.dps_dur, 0)

	-- Each text's global switch, and any of them makes cfg.text.
	for _, case in ipairs({
		{ "show_damage_numbers", "show_numbers" },
		{ "show_armour_type", "show_label" },
		{ "show_dps", "show_dps" },
	}) do
		local setting_id, field = case[1], case[2]

		w:set(setting_id, true)
		t.eq(cfg[field], true, setting_id)
		t.eq(cfg.text, true, setting_id .. " makes a text possible")
		w:set(setting_id, 1)
		t.eq(cfg[field], false, setting_id .. ": only true counts, as _feature_enabled")
		t.eq(cfg.text, false)
	end

	-- Every read moves the settings revision.
	local rev = cfg.rev

	w.Records.read_settings(cfg, w.env.mod)
	t.eq(cfg.rev, rev + 1)

	w.env.mod._psykhanium_full_debug_display = true
	w.Records.read_settings(cfg, w.env.mod)
	t.eq(cfg.full_debug, true)
	t.eq(cfg.show_bar, true)
	t.eq(cfg.show_dps, true)
	t.eq(cfg.show_numbers, true, "full debug turns every text on")
	t.eq(cfg.show_label, true)
	t.eq(cfg.text, true)
	t.eq(cfg.rev, rev + 2)
end)

test("an entry keeps its unit's breed and the damage of its first read, from the init hook and from the scan", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, { settings = settings(), is_server = is_server })
		local breed = { name = "chaos_ogryn_executor", hit_zone_weakspot_types = { head = "headshot" } }

		-- The init hook: read at the next update, with what the unit took before it.
		local hooked = w:spawn({ breed = breed, damage = 50 })
		local e = w:entry(hooked)

		t.eq(e.breed, breed, where .. ": the breed, from spawn")
		t.eq(e.damage0, 0, where .. ": not read yet")
		w:hit(hooked, 120)
		w:frame()
		t.eq(e.damage0, 170, where .. ": the damage at the first read")
		t.eq(e.damage, 170)

		-- Later damage does not move it.
		w:hit(hooked, 100)
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.eq(e.damage, 270)
		t.eq(e.damage0, 170, where .. ": kept")

		-- The scan and the resync read at once; the default breed.
		local scanned = w:spawn({ seed_now = true, damage = 300 })
		local s = w:entry(scanned)

		t.eq(s.breed, World.BREED, where)
		t.eq(s.damage0, 300, where .. ": the damage at the scan")

		-- Capped at max health, as the damage is.
		local capped = w:spawn({ seed_now = true, max = 200, damage = 500 })

		t.eq(w:entry(capped).damage0, 200, where .. ": capped")

		-- A released entry lets go of both.
		w:kill(hooked)
		w:delete(hooked)
		w:frame()
		t.eq(e.state, w.Records.FREE)
		t.eq(e.breed, false)
		t.eq(e.damage0, 0)
		w:check_invariants(t, { after_update = true })
	end
end)

-- ---------------------------------------------------------------------------
-- Pool and containers
-- ---------------------------------------------------------------------------

test("a reused entry has the shape of a new one", function(t)
	local w = world(t, { settings = settings() })
	local fresh = w.st.pool[1]
	local blank = { gen = 0 }

	w.Records.reset_entry(blank)
	t.eq(keys(blank), keys(fresh))
end)

test("10,000 spawns and deaths keep the pool at 64 plus the peak", function(t)
	local w = world(t, { settings = settings({ post_kill_display_duration = 0, show_dps = false }) })
	local alive = {}

	for i = 1, 10000 do
		alive[#alive + 1] = w:spawn()

		if #alive > 50 or i % 7 == 0 then
			w:kill(table.remove(alive, 1))
		end

		w:frame()
	end

	w:run(1)
	t.eq(w.st.n_created, 64, "no entry beyond the pool's own")

	-- A peak of 150 at once grows the pool; a detach trims it back.
	for _ = 1, 150 do
		w:spawn()
	end

	local live = count_live(w.st)

	t.eq(w.st.n_created, live, "the pool grew to the peak")
	w:detach()
	t.eq(w.st.n_pool, 64)
	t.eq(next(w.st.by_unit), nil)
	t.eq(w.st.n_cands + w.st.n_recs + w.st.n_watch + w.st.n_seed, 0)
end)

-- ---------------------------------------------------------------------------
-- Property test
-- ---------------------------------------------------------------------------

-- Random spawns, hits, heals, shield changes, deaths, deletions, HUD rebuilds, setting changes
-- and reloads; the container invariants after every frame, every candidate visited within 0.25 s
-- and every host record read every frame. The world's extensions fail the test on a health read
-- after HEALTH_ALIVE was cleared.
local function property_run(t, seed, dt, is_server)
	local w = world(t, { settings = settings(), is_server = is_server })
	local rng = seed
	local units = {}

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local function pick()
		if #units == 0 then
			return nil
		end

		local index = random(#units)
		local unit = units[index]

		if not w.G.ALIVE[unit] then
			table.remove(units, index)

			return nil
		end

		return unit
	end

	-- The runtime's attach scan.
	local function rescan()
		for i = 1, #units do
			local unit = units[i]

			if w.G.HEALTH_ALIVE[unit] then
				w.Records.spawn(w.st, unit, w.units[unit].extension, w.features, false, w:breed(unit))
			end
		end
	end

	local seen = { promotions = 0, demotions = 0, deaths = 0, rebuilds = 0, reloads = 0 }
	local next_op = 0
	local rebuilt, reloaded = false, false
	local enable_at

	-- 30 s of fight, ten events per second whatever the frame rate; about half of them change
	-- something. A HUD rebuild at 10 s and a reload at 20 s for sure; the last 8 s bring only
	-- spawns, so records go back to the candidates.
	for step = 1, math.floor(30 / dt) do
		local op = 0

		if w.t >= next_op then
			next_op = w.t + 0.1

			if not rebuilt and w.t >= 10 then
				op = 107
				rebuilt = true
			elseif not reloaded and w.t >= 20 then
				op = 109
				reloaded = true
			else
				op = random(200)

				if w.t >= 22 and op > 24 then
					op = 0
				end
			end
		end

		if op == 0 then
			-- No event this frame.
		elseif op <= 24 then
			units[#units + 1] = w:spawn({ shield = random(4) == 1 and { 100, 100 } or nil,
				damage = random(3) == 1 and 100 or 0 })
		elseif op <= 70 then
			local unit = pick()

			if unit and w.G.HEALTH_ALIVE[unit] then
				w:hit(unit, random(200), { no_report = random(5) == 1, attacker = random(3) == 1 and "player" or nil })
			end
		elseif op <= 78 then
			local unit = pick()

			if unit and w.G.HEALTH_ALIVE[unit] then
				w:heal(unit, random(300))
			end
		elseif op <= 84 then
			local unit = pick()

			if unit and w.game_object_ids[unit] then
				w:set_shield(unit, random(3) ~= 1 and random(100) or nil)
			end
		elseif op <= 96 then
			local unit = pick()

			if unit and w.G.HEALTH_ALIVE[unit] then
				w:kill(unit, { strip = not is_server and random(3) == 1, no_event = random(4) == 1 })
				seen.deaths = seen.deaths + 1
			end
		elseif op <= 104 then
			local unit = pick()

			if unit then
				w:delete(unit)
			end
		elseif op <= 106 then
			local unit = pick()

			if unit and w.G.HEALTH_ALIVE[unit] then
				w:remove_extension(unit)
			end
		elseif op == 107 then
			-- The HUD is destroyed and created again: everything is dropped and rescanned.
			w:detach()
			t.eq(next(w.st.by_unit), nil, "nothing tracked after a detach")
			t.eq(w.st.n_cands + w.st.n_recs + w.st.n_watch + w.st.n_seed, 0, "empty containers after a detach")
			w:attach()
			rescan()
			seen.rebuilds = seen.rebuilds + 1
		elseif op == 108 then
			w:set("post_kill_display_duration", random(3) - 1)
			w:set("show_dps", random(2) == 1)
		elseif op == 109 then
			-- A reload: a new records state from a fresh load of the file.
			seen.promotions = seen.promotions + w.st.n_promotions
			seen.demotions = seen.demotions + w.st.n_demotions
			w:detach()
			w.Records = w.env:load("Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua")
			w.st = w.Records.new(w.deps)
			w:attach()
			rescan()
			seen.reloads = seen.reloads + 1
		elseif op == 110 and w.features.enabled then
			-- The breed is switched off for a second; the runtime's resync tracks its enemies again.
			w.features.enabled = false
			enable_at = w.t + 1
		elseif enable_at and w.t >= enable_at then
			w.features.enabled = true
			enable_at = nil
			rescan()
		end

		w:frame(dt)

		local live = w:check_invariants(t, { after_update = true })
		local st = w.st

		t.eq(live + st.n_pool, st.n_created, "every entry is live or pooled")

		for i = 1, st.n_cands do
			local e = st.cands[i]

			t.ok(w.t - e.probe_t <= 0.25 + 1e-9, string.format("step %d: a candidate unvisited for %.3f s", step,
				w.t - e.probe_t))
		end

		if is_server then
			for i = 1, st.n_recs do
				local e = st.recs[i]

				t.ok(e.dying or e.probe_t == w.t, "a host record is read every frame")
			end
		end
	end

	seen.promotions = seen.promotions + w.st.n_promotions
	seen.demotions = seen.demotions + w.st.n_demotions

	for name, count in pairs(seen) do
		t.ok(count > 0, "the run had " .. name)
	end
end

test("property: the containers stay consistent through a random fight (host, 30 and 144 fps)", function(t)
	property_run(t, 17, 1 / 30, true)
	property_run(t, 23, 1 / 144, true)
end)

test("property: the containers stay consistent through a random fight (client, 30 and 144 fps)", function(t)
	property_run(t, 31, 1 / 30, false)
	property_run(t, 37, 1 / 144, false)
end)

return tests
