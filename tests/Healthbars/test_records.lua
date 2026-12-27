-- HealthbarsRecords.lua on its own, in a small game (support/records_world.lua): which enemies are
-- tracked, when health is read, the attack report ring, deaths, the pool and the containers. The
-- twin driver (test_r_parity.lua) checks what a record shows against the marker. HM and
-- HealthbarMarker.lua:n cite 998ccc2's marker file, frozen as
-- fixtures/legacy/HealthbarMarker_998ccc2.lua.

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
	w:report(unit, { attacker = "player", attack_type = "ranged", weakspot = true, critical = true, damage = 50 })
	w:frame()

	local e = w:entry(unit)

	t.eq(e.rep_local, true)
	-- The host keeps no colours from the reports: its damage numbers take them from the health
	-- extension, as 998ccc2's attack-report hook for the markers was off on the host.
	t.eq(e.hit_t, -1)
	t.eq(e.hit_ws, false)
	t.eq(e.hit_crit, false)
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

	-- Once the renderer draws the report (the runtime's draws_dps), the candidate is kept for the
	-- report's time, without the bar. The killing blow is its first damage, one frame before the
	-- death, so the report is the whole health.
	w.st.draws_dps = true

	local e = killed_candidate()

	t.eq(e.state, w.Records.REC)
	t.eq(e.pk_visible, false)
	t.eq(e.bar_on, false)
	t.ok(e.dps_t > 0)
	t.eq(e.dps_text, "1000 DPS", "the whole health, in the death frame")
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

	-- With the bar off but the damage numbers on (and drawn), the kill number shows for the post-kill
	-- time; not without the post-kill time, nor without the numbers.
	local numbers_on = { enabled = true, show_healthbar = false, show_damage_numbers = true }

	w.st.draws_numbers = true
	w:set("show_damage_numbers", true)
	e = killed_candidate({ features = numbers_on })
	t.eq(e.state, w.Records.REC, "kept for its kill number")
	t.eq(e.bar_on, false)
	t.eq(e.n_num, 1)
	t.eq(e.num_head.value, 1000, "the health that was left")
	w:set("post_kill_display_duration", 0)
	w:set("show_dps", false)
	t.eq(killed_candidate({ features = numbers_on }), nil, "post-kill 0")
	w:set("post_kill_display_duration", 2)
	w:set("show_damage_numbers", false)
	t.eq(killed_candidate({ features = numbers_on }), nil, "numbers off")
	w:set("show_damage_numbers", true)
	t.eq(killed_candidate({ features = { enabled = true, show_healthbar = false, show_damage_numbers = false } }), nil,
		"the breed's numbers off")
	w.st.draws_numbers = false
	t.eq(killed_candidate({ features = numbers_on }), nil, "numbers not drawn")
	w:set("show_dps", true)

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

test("a quiet record with an old result hides until a new one when its window opens; a fading one is in full at once", function(t)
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
	t.eq(f.alpha, 1, "in full in the hit's frame")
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

	-- The bars' width: 100 % while no bar can show; unset 100, a typed value as it is, a fraction rounded,
	-- the rest within the slider's range.
	w:set("healthbar_width_scale", 50)
	t.eq(cfg.width_percent, 100, "no bars: the hidden slider does nothing")
	w:set("show_bar", true)
	t.eq(cfg.width_percent, 50)

	for _, case in ipairs({ { nil, 100 }, { 100, 100 }, { 83, 83 }, { 85.4, 85 }, { 25, 50 }, { 400, 150 }, { 150, 150 } }) do
		w:set("healthbar_width_scale", case[1])
		t.eq(cfg.width_percent, case[2], "saved " .. tostring(case[1]))
	end

	w:set("healthbar_width_scale", 75)
	w:set("show_bar", false)
	t.eq(cfg.width_percent, 100)

	-- What a healthbar behind other enemies keeps (#192): false unless the switch is on, whatever the slider has;
	-- unset 40 %, a typed value as it is, the rest within 0 to 90, anything but a number 40. Bars off change nothing:
	-- the texts and indicators fade too.
	t.eq(cfg.cover_opacity, false, "unset")
	w:set("covered_healthbar_opacity", 70)

	for _, value in ipairs({ false, "true", 1 }) do
		w:set("fade_covered_healthbars", value)
		t.eq(cfg.cover_opacity, false, "saved " .. tostring(value))
	end

	w:set("fade_covered_healthbars", true)
	t.eq(cfg.cover_opacity, 0.7)

	for _, case in ipairs({ { nil, 0.4 }, { 40, 0.4 }, { 0, 0 }, { 90, 0.9 }, { 91, 0.9 }, { 100, 0.9 }, { -5, 0 }, { 33.3, 0.333 },
		{ "20", 0.4 }, { false, 0.4 }, { {}, 0.4 } }) do
		w:set("covered_healthbar_opacity", case[1])
		t.near(cfg.cover_opacity, case[2], 1e-12, "saved " .. tostring(case[1]))
	end

	w:set("fade_covered_healthbars", false)
	t.eq(cfg.cover_opacity, false)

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
	t.eq(cfg.width_percent, 75, "full debug shows the bars, at their width")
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
-- Damage numbers and numbered candidates
-- ---------------------------------------------------------------------------

-- A world whose records make damage numbers: the global and the breed's switches on, and the
-- renderer's draws_numbers.
local function numbers_world(t, options)
	options = options or {}

	local features = { show_damage_numbers = true }

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	return world(t, {
		settings = settings(options.settings or { show_damage_numbers = true }),
		features = features,
		is_server = options.is_server,
		draws_numbers = options.draws_numbers ~= false,
		draws_dps = options.draws_dps,
	})
end

-- An entry's numbers, newest first.
local function numbers_of(e)
	local list = {}
	local number = e.num_head

	while number do
		list[#list + 1] = number
		number = number.next
	end

	return list
end

local function values_of(e)
	local values = {}
	local list = numbers_of(e)

	for i = 1, #list do
		values[i] = list[i].value
	end

	return values
end

-- Frames until the record went back to the candidates: its 5 s window, the 0.35 s fade and the
-- quiet second.
local function run_until_demoted(t, w, e)
	local frames = 0

	while e.state ~= w.Records.CAND do
		w:frame()
		frames = frames + 1
		t.ok(frames < 1000, "the record is demoted")
	end
end

local WEAKSPOT_BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = { head = "headshot" },
}

test("a damage increase makes a number of the increase, rounded up; a heal makes none", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local unit = w:spawn()

		w:frame()
		w:hit(unit, 10.2)
		w:frame()

		local e = w:entry(unit)

		t.eq(e.state, w.Records.REC, where)
		t.eq(e.nums_on, true, where)
		t.eq(e.n_num, 1, where)

		local number = e.num_head

		t.eq(number.value, 11, where .. ": math.ceil of the increase")
		t.eq(number.time, 0)
		t.eq(number.start_t, w.t)
		t.eq(number.etime, 0)
		t.eq(number.expanding, true)
		t.eq(number.shrink, -1)
		t.eq(number.next, false)

		-- A heal opens the window and makes no number.
		w:run(1)
		w:heal(unit, 5)
		w:run(0.1)
		t.near(e.damage, 5.2, 1e-9, where)
		t.eq(e.n_num, 1, where .. ": no number for a heal")
		t.ok(e.window > 4.8, where .. ": the heal opened the window")

		-- The next increase counts from the healed value.
		w:hit(unit, 3.3)
		w:run(0.1)
		t.same(values_of(e), { 4, 11 }, where)
		w:check_invariants(t, { after_update = true })
	end
end)

test("hits less than 0.2 s apart merge into the newest, whose window rolls, capped at max health", function(t)
	local w = numbers_world(t)
	local unit = w:spawn()
	local dt = 0.05

	w:frame(dt)
	w:hit(unit, 100)
	w:frame(dt)

	local e = w:entry(unit)
	local first = e.num_head
	local start = w.t

	-- The newest has expanded a little and its time ran (as the draw will write them); a merge keeps
	-- the expand state and starts the time again.
	first.time = 0.15
	first.etime = 0.15

	-- 0.15 s after the newest's start, three times.
	for _ = 1, 3 do
		w:frames(2, dt)
		w:hit(unit, 50, { critical = false })
		w:frame(dt)
	end

	t.eq(e.n_num, 1, "every hit came within 0.2 s of the last one's start")
	t.eq(e.num_head, first)
	t.eq(first.value, 250)
	t.eq(first.time, 0)
	t.eq(first.etime, 0.15, "the expand state stays")
	t.eq(first.expanding, true)
	t.ok(first.start_t > start + 0.4, "the window rolled with every merge")
	t.eq(w.st.num_pool.n_merged, 3)

	-- 0.2 s after the newest's start: a new number, newest first.
	w:frames(3, dt)
	w:frame(dt)
	w:hit(unit, 30)
	w:frame(dt)
	t.ok(w.t - first.start_t >= 0.2)
	t.same(values_of(e), { 30, 250 })

	-- A heal between two hits lowers the damage, not the number; the merge is capped at max
	-- health.
	w:hit(unit, 600)
	w:frame(dt)
	t.same(values_of(e), { 630, 250 }, "merged")
	w:heal(unit, 700)
	w:frame(dt)
	w:hit(unit, 900)
	w:frame(dt)
	t.eq(e.damage, 1000)
	t.same(values_of(e), { 1000, 250 }, "630 + 820, capped")
	w:check_invariants(t, { after_update = true })
end)

test("a critical hit starts a new number, and so does the hit after it; the host colours from the health extension", function(t)
	local w = numbers_world(t)
	local unit = w:spawn({ breed = WEAKSPOT_BREED })
	local dt = 0.05

	w:frame(dt)
	w:hit(unit, 100, { zone = "head" })
	w:frame(dt)

	local e = w:entry(unit)
	local head = e.num_head

	t.eq(head.ws, true, "a hit on a weak spot's zone")
	t.eq(head.crit, false)
	t.eq(e.zone, "head", "the zone is kept")
	t.eq(e.num_next, false)

	-- Within 0.2 s: a critical hit is a new number, and the hit after it too.
	w:hit(unit, 40, { critical = true })
	w:frame(dt)
	t.eq(e.n_num, 2, "a critical hit")
	t.eq(e.num_head.crit, true)
	t.eq(e.num_head.ws, false, "no zone: the default one, no weak spot")
	t.eq(e.zone, false)
	t.eq(e.num_next, true)
	w:hit(unit, 20)
	w:frame(dt)
	t.eq(e.n_num, 3, "the hit after a critical one")
	t.eq(e.num_head.crit, false, "the critical flag held for its frame only")
	t.eq(e.num_next, false)
	w:hit(unit, 5)
	w:frame(dt)
	t.eq(e.n_num, 3, "and the next one merges again")
	t.same(values_of(e), { 25, 40, 100 })

	-- On the host the attack reports give no colour, as the markers' hook is off there.
	local fresh = w:spawn({ breed = WEAKSPOT_BREED })

	w:frame(dt)
	w:hit(fresh, 10, { owner = false, no_report = true })
	w:report(fresh, { weakspot = true, critical = true, damage = 10 })
	w:frame(dt)

	local f = w:entry(fresh)

	t.eq(f.n_num, 1)
	t.eq(f.num_head.ws, false, "white")
	t.eq(f.num_head.crit, false)
	w:check_invariants(t, { after_update = true })
end)

test("a client colours its numbers from the attack reports since the last health change", function(t)
	local w = numbers_world(t, { is_server = false })
	local unit = w:spawn({ breed = WEAKSPOT_BREED })

	w:frame()

	local e = w:entry(unit)

	-- A report without damage leaves the colours.
	w:report(unit, { critical = true, weakspot = true, damage = 0 })
	w:frame()
	t.eq(e.hit_t, -1, "only reports with damage")

	-- The report's weak spot, whatever the zone: a client's zone is never set.
	w:hit(unit, 100, { weakspot = true })
	w:frame()
	t.eq(e.n_num, 1)
	t.eq(e.num_head.ws, true)
	t.eq(e.num_head.crit, false)
	t.eq(e.zone, false)
	t.eq(e.hit_t, -1, "the change used them up")

	-- Critical hits OR'd within one poll; the weak spot is the last report's.
	w:run(0.5)
	w:report(unit, { critical = true, weakspot = true, damage = 10 })
	w:hit(unit, 10, { critical = false, weakspot = false })
	w:frame()
	t.eq(e.n_num, 2)
	t.eq(e.num_head.crit, true, "a critical hit in the same poll")
	t.eq(e.num_head.ws, false, "the last report's weak spot")

	-- Not across polls: a report without a change, then one with it.
	w:run(0.5)
	w:report(unit, { critical = true, damage = 5 })
	w:frame()
	t.eq(e.hit_crit, true)
	t.eq(e.hit_t, w.t)
	w:hit(unit, 5, { critical = false })
	w:frame()
	t.eq(e.n_num, 3)
	t.eq(e.num_head.crit, false, "an earlier poll's critical hit is not OR'd")

	-- A heal uses the colours up too.
	w:run(0.5)
	w:report(unit, { weakspot = true, damage = 5 })
	w:frame()
	t.eq(e.hit_ws, true)
	w:heal(unit, 50)
	w:frame()
	t.eq(e.hit_t, -1, "a heal")
	w:hit(unit, 20, { no_report = true })
	w:run(0.1)
	t.eq(e.n_num, 4)
	t.eq(e.num_head.ws, false, "white")

	-- An extension that names a last damaging unit gives the colours whatever the peer, as HM's
	-- update splits on it: the offline bench's husks are told their hits.
	w:run(0.5)
	w:hit(unit, 10, { husk = true, zone = "head", critical = true, weakspot = false, report_critical = false })
	w:frame()
	t.eq(e.n_num, 5)
	t.eq(e.num_head.ws, true, "the zone's weak spot, not the report's")
	t.eq(e.num_head.crit, true, "the extension's critical flag, not the report's")
	t.eq(e.zone, "head")
	w:check_invariants(t, { after_update = true })
end)

test("the kill number is the health that was left; the post-kill hide clears every number", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local unit = w:spawn({ breed = WEAKSPOT_BREED })

		w:frame()
		w:hit(unit, 300)
		w:run(0.5)
		-- The killing blow's colours: the host reads them from the extension after the kill, which
		-- keeps it; a client's killing blow brings no report here, so it is white.
		w:kill(unit, { hit = { zone = "head", critical = true } })
		w:frame()

		local e = w:entry(unit)

		t.eq(e.dying, true, where)
		t.same(values_of(e), { 700, 300 }, where .. ": never the overkill")
		t.eq(e.nums_on, true, where)
		t.eq(e.num_head.ws, is_server, where)
		t.eq(e.num_head.crit, is_server, where)

		-- Post-kill 0 with a DPS report: the kill number is made and cleared in the same update.
		w:set("post_kill_display_duration", 0)

		local other = w:spawn()

		w:frame()
		w:hit(other, 300)
		w:run(0.5)

		local o = w:entry(other)

		t.eq(o.n_num, 1, where)
		w:kill(other)
		w:frame()
		t.eq(o.dying, true, where)
		t.eq(o.pk_visible, false, where .. ": hidden")
		t.eq(o.n_num, 0, where .. ": every number cleared")
		t.eq(o.nums_on, false, where)
		t.eq(o.num_head, false)
		t.ok(o.dps_t > 0)
		t.ok(w.st.num_pool.n_added >= 4, where .. ": the kill numbers were made")
		w:check_invariants(t, { after_update = true })

		-- The refresh after a settings change keeps a hidden record's numbers off.
		w:set("show_dps", true)
		w:frame()
		t.eq(o.nums_on, false, where)
	end
end)

-- ---------------------------------------------------------------------------
-- The DPS report
-- ---------------------------------------------------------------------------

-- Counts the calls of the records' format_dps.
local function counting_format(st)
	local counter = { calls = 0 }
	local format_dps = st.format_dps

	st.format_dps = function(dps)
		counter.calls = counter.calls + 1

		return format_dps(dps)
	end

	return counter
end

test("the DPS report: made once at the death, per second after 1 s, the total within it, %d truncates", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, { settings = settings(), is_server = is_server, draws_dps = true })
		local calls = counting_format(w.st)
		local dt = 1 / 60

		-- 100 taken before the first read is left out (HM's damage_taken_at_enter). The clock runs
		-- from the frame before the one that saw the first damage (HM's t - dt) to the death frame.
		local function fight(seconds)
			local unit = w:spawn({ damage = 100 })

			w:frame()
			w:hit(unit, 300)
			w:frame()

			local e = w:entry(unit)
			local started = w.t - dt

			t.eq(e.damage_started_t, started, where)
			w:run(seconds)
			w:kill(unit)
			w:frame()
			t.eq(e.dying, true, where)

			return e, w.t - started
		end

		local before = calls.calls
		local e, elapsed = fight(2.5)
		local dps = (1000 - 100) / elapsed

		t.ok(dps ~= math.floor(dps), where .. ": a rate with a fraction")
		t.eq(e.dps_text, string.format("%d DPS", math.floor(dps)), where .. ": per second, truncated")
		t.eq(calls.calls, before + 1, where .. ": made at the death")

		-- Kept while its timer runs, made no more; gone in the frame the timer reaches 0, which HM no
		-- longer draws (HealthbarMarker.lua:503-504).
		local text = e.dps_text
		local frames = 0

		while e.dps_t > 0 do
			t.eq(e.dps_text, text, where)
			w:frame()
			frames = frames + 1
			t.ok(frames < 400)
		end

		t.eq(e.dps_text, false, where .. ": not in the frame its timer reached 0")
		t.eq(calls.calls, before + 1, where .. ": made once")

		-- 1 s or less from the first damage to the death: the total.
		e, elapsed = fight(0.5)
		t.ok(elapsed <= 1, where)
		t.eq(e.dps_text, "900 DPS", where .. ": the total")

		-- The report off for the breed or by the setting: no timer, no text.
		w:set("show_dps", false)
		before = calls.calls
		e = fight(2)
		t.eq(e.dps_t, 0, where)
		t.eq(e.dps_text, false, where)
		t.eq(calls.calls, before, where)

		-- Turned off during the report: gone at the next update.
		w:set("show_dps", true)
		e = fight(2)
		t.ok(e.dps_text, where)
		w:set("show_dps", false)
		w:frame()
		t.eq(e.dps_t, 0, where)
		t.eq(e.dps_text, false, where)
		w:set("show_dps", true)

		-- Released with its text.
		w:run(4)
		t.eq(e.state, w.Records.FREE, where)
		t.eq(e.dps_text, false, where)
		w:check_invariants(t, { after_update = true })
	end
end)

test("no DPS report's text until the renderer draws it (draws_dps)", function(t)
	local w = world(t, { settings = settings() })
	local calls = counting_format(w.st)
	local unit = w:spawn()

	w:frame()
	w:hit(unit, 300)
	w:run(2)
	w:kill(unit)
	w:frame()

	local e = w:entry(unit)

	t.ok(e.dps_t > 0, "the timer runs, as R1's")
	t.eq(e.dps_text, false)
	t.eq(calls.calls, 0)
end)

test("a numbered candidate killed at post-kill 0 with the DPS report on is kept for the report", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, {
			is_server = is_server,
			draws_dps = true,
			settings = { show_damage_numbers = true, post_kill_display_duration = 0 },
		})
		local unit = w:spawn()
		local pool = w.st.num_pool

		w:frame()
		w:hit(unit, 100)
		w:frame()

		local e = w:entry(unit)
		local started = w.t - 1 / 60

		run_until_demoted(t, w, e)
		t.ok(e.ni > 0, where)

		local added = pool.n_added

		-- No unit_died: the numbered step reads the death in its update. death_draws keeps it for the
		-- report; its kill number is made, then cleared by the post-kill hide in the same update, as
		-- HM's (HealthbarMarker.lua:1606-1608, 372-380).
		w:kill(unit, { no_event = true })
		w:frame()
		t.eq(e.state, w.Records.REC, where .. ": promoted for its report")
		t.eq(e.dying, true, where)
		t.eq(pool.n_added, added + 1, where .. ": the kill number was made")
		t.eq(e.n_num, 0, where .. ": and cleared by the hide")
		t.eq(e.pk_visible, false, where)
		t.eq(e.ni, 0, where)
		t.eq(e.dps_text, string.format("%d DPS", 1000 / (w.t - started)), where .. ": from the first hit")
		t.eq(pool.n_live, 0, where)
		t.eq(e.bar_on, false, where)
		t.eq(w.st.n_want, 1, where .. ": the report alone keeps the record wanted")
		w:check_invariants(t, { after_update = true })
	end
end)

test("numbers turned off are cleared at the next update and nothing comes back", function(t)
	local w = numbers_world(t)
	local unit = w:spawn()
	local Records = w.Records

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	local function hit_and_count(label, expected)
		w:run(0.3)
		w:hit(unit, 10)
		w:frame()
		t.eq(e.n_num, expected, label)
	end

	-- The global switch.
	w:set("show_damage_numbers", false)
	t.eq(e.n_num, 1, "not before the update")
	w:frame()
	t.eq(e.n_num, 0, "the global switch")
	t.eq(e.nums_on, false)
	hit_and_count("none while off", 0)
	w:set("show_damage_numbers", true)
	w:frame()
	t.eq(e.n_num, 0, "nothing comes back")
	hit_and_count("a new hit", 1)

	-- The breed's switch, as Healthbars.lua's on_setting_changed applies it.
	w.features.show_damage_numbers = false
	Records.read_settings(w.cfg, w.env.mod)
	w:frame()
	t.eq(e.n_num, 0, "the breed's switch")
	w.features.show_damage_numbers = true
	Records.read_settings(w.cfg, w.env.mod)
	hit_and_count("on again", 1)

	-- Full debug turns them on whatever the switches; turned off it clears them.
	w:set("show_damage_numbers", false)
	w.features.show_damage_numbers = false
	w.env.mod._psykhanium_full_debug_display = true
	Records.read_settings(w.cfg, w.env.mod)
	w:frame()
	t.eq(e.nums_on, true, "full debug")
	t.eq(e.n_num, 1, "kept")
	hit_and_count("full debug", 2)
	w.env.mod._psykhanium_full_debug_display = false
	Records.read_settings(w.cfg, w.env.mod)
	w:frame()
	t.eq(e.n_num, 0, "full debug off")

	-- Until the renderer draws them, no entry makes any.
	w:set("show_damage_numbers", true)
	w.features.show_damage_numbers = true
	Records.read_settings(w.cfg, w.env.mod)
	hit_and_count("on", 1)
	w.st.draws_numbers = false
	Records.read_settings(w.cfg, w.env.mod)
	w:frame()
	t.eq(e.n_num, 0, "draws_numbers off")
	hit_and_count("none", 0)
	w:check_invariants(t, { after_update = true })
end)

test("a record demoted with live numbers keeps them as a numbered candidate, and a hit brings them back", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local unit = w:spawn()
		local st = w.st

		w:frame()
		w:hit(unit, 100)
		w:frame()
		w:run(0.5)
		w:hit(unit, 50, { critical = true })
		w:frame()

		local e = w:entry(unit)
		local crit = e.num_head

		t.eq(crit.crit, true, where)
		t.eq(e.num_next, true, where)
		run_until_demoted(t, w, e)
		t.eq(e.ni, 1, where .. ": a numbered candidate")
		t.eq(st.n_numc, 1)
		t.eq(st.numc[1], e)
		t.eq(st.n_numbered, 1)
		t.eq(e.num_head, crit, where .. ": the numbers stay")
		t.same(values_of(e), { 50, 100 })
		t.eq(crit.time, 0, "only the draw counts them down, and none runs here")
		t.eq(e.num_next, true, where .. ": num_next stays")
		w:check_invariants(t, { after_update = true })

		-- It stays one while it waits; the sweep reads it as any candidate.
		w:run(2)
		t.eq(e.ni, 1)
		w:check_invariants(t, { after_update = true })

		-- A hit makes it a record again, with its numbers, the new one newest: more than 6.35 s
		-- after the newest's start it is a new number whatever num_next says.
		w:hit(unit, 30)
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.eq(e.ni, 0, where .. ": off the list")
		t.eq(st.n_numc, 0)
		t.same(values_of(e), { 30, 50, 100 }, where)
		t.eq(e.num_head.next, crit)
		t.eq(e.num_next, false, where .. ": the new number's flag")
		w:check_invariants(t, { after_update = true })
	end
end)

test("a heal or a shield change brings a numbered candidate back without a number", function(t)
	local w = numbers_world(t)
	local healed = w:spawn()
	local shielded = w:spawn({ shield = { 100, 100 } })

	w:frame()
	w:hit(healed, 100)
	w:hit(shielded, 100)
	w:frame()

	local h, s = w:entry(healed), w:entry(shielded)

	run_until_demoted(t, w, h)
	run_until_demoted(t, w, s)
	t.eq(w.st.n_numc, 2)

	-- Neither comes with a report: the sweep finds them within 0.25 s.
	w:heal(healed, 50)
	w:set_shield(shielded, 60)
	w:run(0.25)
	t.eq(h.state, w.Records.REC, "the heal")
	t.eq(s.state, w.Records.REC, "the shield change")
	t.same(values_of(h), { 100 }, "no number for a heal")
	t.same(values_of(s), { 100 }, "none for a shield change")
	t.eq(h.ni + s.ni, 0)
	t.eq(w.st.n_numc, 0)
	w:check_invariants(t, { after_update = true })
end)

test("numbers turned off clear numbered candidates at the next update, and nothing comes back", function(t)
	local w = numbers_world(t)
	local Records = w.Records
	local st = w.st
	local features_a = { enabled = true, show_healthbar = true, show_damage_numbers = true, show_dps = true }
	local features_b = { enabled = true, show_healthbar = true, show_damage_numbers = true, show_dps = true }
	local a = w:spawn({ features = features_a })
	local b = w:spawn({ features = features_b })

	w:frame()

	local ea, eb = w:entry(a), w:entry(b)

	local function make_numbered()
		for _, unit in ipairs({ a, b }) do
			w:hit(unit, 10)
		end

		w:frame()
		run_until_demoted(t, w, ea)
		run_until_demoted(t, w, eb)
	end

	local function read_settings()
		Records.read_settings(w.cfg, w.env.mod)
	end

	make_numbered()
	t.eq(st.n_numc, 2)

	-- One breed's switch: its candidate is cleared and leaves the list; the other keeps its numbers.
	features_a.show_damage_numbers = false
	read_settings()
	w:frame()
	t.eq(ea.n_num, 0, "the breed's switch")
	t.eq(ea.ni, 0, "off the list in the same update")
	t.eq(eb.n_num, 1, "the other breed keeps its numbers")
	t.eq(eb.ni, 1)
	t.eq(st.n_numc, 1)
	features_a.show_damage_numbers = true
	read_settings()
	w:frame()
	t.eq(ea.n_num, 0, "nothing comes back")
	w:check_invariants(t, { after_update = true })

	-- The global switch.
	w:set("show_damage_numbers", false)
	w:frame()
	t.eq(eb.n_num, 0, "the global switch")
	t.eq(st.n_numc, 0)
	w:set("show_damage_numbers", true)
	w:frame()
	t.eq(eb.n_num, 0, "nothing comes back")

	-- Full debug on keeps them (numbers stay on); off, with the switches off, clears them.
	make_numbered()
	t.eq(st.n_numc, 2)
	w.env.settings.show_damage_numbers = false
	w.env.mod._psykhanium_full_debug_display = true
	read_settings()
	w:frame()
	t.eq(st.n_numc, 2, "full debug on")
	w.env.mod._psykhanium_full_debug_display = false
	read_settings()
	w:frame()
	t.eq(st.n_numc, 0, "full debug off")
	t.eq(ea.n_num + eb.n_num, 0)

	-- The renderer's draws_numbers.
	w:set("show_damage_numbers", true)
	make_numbered()
	st.draws_numbers = false
	read_settings()
	w:frame()
	t.eq(st.n_numc, 0, "draws_numbers off")
	t.eq(ea.n_num + eb.n_num, 0)
	w:check_invariants(t, { after_update = true })
end)

test("a candidate takes the settings changed while it was one at its promotion", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server, settings = { show_damage_numbers = false } })
		local unit = w:spawn()

		w:frame()
		w:hit(unit, 100)
		w:frame()

		local e = w:entry(unit)

		t.eq(e.nums_on, false, where)
		run_until_demoted(t, w, e)
		t.eq(e.ni, 0, where .. ": a plain candidate")

		-- Turned on while it is a candidate: the revision pass takes only the records' flags, so
		-- the promotion has to.
		w:set("show_damage_numbers", true)
		w:frame()
		t.ok(e.trev ~= w.cfg.rev, where .. ": not taken while a candidate")
		w:hit(unit, 10)
		w:frame()
		t.eq(e.nums_on, true, where .. ": taken at its promotion")
		t.same(values_of(e), { 10 }, where)

		-- Turned off while it is a numbered candidate: cleared, and a hit makes none.
		run_until_demoted(t, w, e)
		t.eq(e.ni, 1, where)
		w:set("show_damage_numbers", false)
		w:frame()
		t.eq(e.ni, 0, where)
		t.ok(e.trev ~= w.cfg.rev, where .. ": a numbered candidate's flags are not taken either")
		w:hit(unit, 10)
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.eq(e.nums_on, false, where)
		t.eq(e.n_num, 0, where .. ": no number while off")
		w:check_invariants(t, { after_update = true })
	end
end)

-- The resync's ensure (HealthbarsRuntime.lua): a unit without an entry gets one, read at once.
local function ensure(w, unit)
	if not w.Records.has(w.st, unit) then
		w.Records.spawn(w.st, unit, w.units[unit].extension, w.features, true, w:breed(unit))
	end
end

test("a breed turned off lets go of its candidates at the next update; turned on again, they start afresh", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server, draws_dps = true })
		local Records = w.Records
		local st = w.st
		-- A numbered candidate, a candidate whose numbers ran out, and one never hit; each took 50
		-- before its first read.
		local numbered, spent, quiet = w:spawn({ damage = 50 }), w:spawn({ damage = 50 }), w:spawn({ damage = 50 })

		w:frame()
		w:hit(numbered, 100)
		w:hit(spent, 100)
		w:frame()

		local e, s, q = w:entry(numbered), w:entry(spent), w:entry(quiet)

		run_until_demoted(t, w, e)
		run_until_demoted(t, w, s)

		while s.num_head do
			w.Numbers.drop(st.num_pool, s, false, s.num_head)
		end

		-- Right after the sweep read the numbered candidate, so its next read is 0.2 s away.
		local frames = 0

		repeat
			w:frame()
			frames = frames + 1
			t.ok(frames < 100)
		until e.probe_t == w.t

		t.ok(e.ni > 0 and s.damage_started, where)

		-- Off and on again with no update in between: HM's markers ran no update either, so they
		-- stay, and so do the entries.
		local gens = { e.gen, s.gen, q.gen }

		w.features.enabled = false
		Records.read_settings(w.cfg, w.env.mod)
		w.features.enabled = true
		Records.read_settings(w.cfg, w.env.mod)
		w:frame()
		t.same({ e.gen, s.gen, q.gen }, gens, where .. ": kept without an update between")
		t.eq(w:entry(numbered), e)

		-- Off, with an update: every one goes at once, as HM removes the markers in that update
		-- (HealthbarMarker.lua:1308-1318), not when the sweep comes; the numbers back in the pool.
		w.features.enabled = false
		Records.read_settings(w.cfg, w.env.mod)
		w:frame()
		t.eq(e.gen, gens[1] + 1, where .. ": the numbered candidate")
		t.eq(s.gen, gens[2] + 1, where .. ": the candidate whose numbers ran out")
		t.eq(q.gen, gens[3] + 1, where .. ": the quiet candidate")
		t.eq(st.n_cands, 0, where)
		t.eq(st.n_numc, 0, where)
		t.eq(st.num_pool.n_live, 0, where)
		w:check_invariants(t, { after_update = true })

		-- On again: the resync gives each unit a new entry, read at once, as 998ccc2's gave a new marker
		-- (HealthbarMarker.lua:866-888): the damage so far is the baseline,
		-- no number, no DPS clock.
		w.features.enabled = true
		Records.read_settings(w.cfg, w.env.mod)
		ensure(w, numbered)
		ensure(w, spent)
		ensure(w, quiet)

		local fresh = w:entry(numbered)

		t.eq(fresh.damage0, 150, where .. ": the new baseline")
		t.eq(fresh.damage_started, false, where)
		t.eq(fresh.n_num, 0, where)
		w:frame()

		-- The next hit shows only its own number, and the DPS report counts from it.
		w:hit(numbered, 40)
		w:frame()

		local first_t = w.t
		local dt = 1 / 60

		t.same(values_of(fresh), { 40 }, where .. ": only the new number, as on HM's new marker")
		t.eq(fresh.damage_started_t, first_t - dt, where .. ": the clock starts at the new hit")
		w:run(2)
		w:kill(numbered)
		w:frame()
		t.eq(fresh.dying, true, where)
		t.eq(fresh.dps_text, string.format("%d DPS", (1000 - 150) / (w.t - (first_t - dt))), where)
		w:check_invariants(t, { after_update = true })
	end
end)

test("a numbered candidate whose numbers ran out leaves the list at the next update, keeping num_next", function(t)
	local w = numbers_world(t)
	local unit = w:spawn()
	local st = w.st

	w:frame()
	w:hit(unit, 100, { critical = true })
	w:frame()

	local e = w:entry(unit)

	run_until_demoted(t, w, e)
	t.eq(e.num_next, true)

	-- As the draw drops each expired number.
	while e.num_head do
		w.Numbers.drop(st.num_pool, e, false, e.num_head)
	end

	t.eq(e.n_num, 0)
	t.eq(e.ni, 1, "still listed until the update")
	w:check_invariants(t)
	w:frame()
	t.eq(e.ni, 0, "off the list")
	t.eq(st.n_numc, 0)
	t.eq(e.num_next, true, "num_next stays, as add_on_next_number")
	t.eq(e.state, w.Records.CAND)
	w:check_invariants(t, { after_update = true })
end)

test("a numbered candidate's death is read in its update, also past the watch's 32 a frame", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local st = w.st
		local units = {}

		w:frame()

		for i = 1, 40 do
			units[i] = w:spawn()
		end

		w:frame()

		for i = 1, 40 do
			w:hit(units[i], 100)
		end

		w:frames(4)

		local entries = {}

		for i = 1, 40 do
			entries[i] = w:entry(units[i])
			t.eq(entries[i].state, w.Records.REC, where)
		end

		for i = 1, 40 do
			run_until_demoted(t, w, entries[i])
		end

		for i = 1, 40 do
			t.eq(entries[i].state, w.Records.CAND, where)
			t.ok(entries[i].ni > 0, where .. ": numbered " .. i)
		end

		-- 40 deaths in one frame, half of them without unit_died: every one is read in this update.
		for i = 1, 40 do
			w:kill(units[i], { no_event = i % 2 == 0 })
		end

		w:frame()

		for i = 1, 40 do
			local e = entries[i]

			t.eq(e.dying, true, where .. ": dying " .. i)
			t.eq(e.state, w.Records.REC)
			t.same(values_of(e), { 900, 100 }, where .. ": the kill number newest, the old one kept")
		end

		t.eq(st.n_numc, 0)
		w:check_invariants(t, { after_update = true })

		-- 80 numbers live grew the pool past its own 64; a detach trims it back.
		t.ok(st.num_pool.n_created >= 80, where .. ": the pool grew")
		w:detach()
		t.eq(st.num_pool.n_free, 64, where .. ": trimmed")
		t.eq(st.num_pool.n_created, 64)
		w:check_invariants(t)
		w:attach()

		-- Post-kill 0 without a DPS report: nothing to draw, so it is released, its numbers back in the
		-- pool.
		w:set("post_kill_display_duration", 0)
		w:set("show_dps", false)

		local unit = w:spawn()

		w:frame()
		w:hit(unit, 100)
		w:frame()

		local e = w:entry(unit)

		run_until_demoted(t, w, e)
		t.eq(st.n_numc, 1)
		w:kill(unit, { no_event = true })
		w:frame()
		t.eq(w:entry(unit), nil, where .. ": released")
		t.eq(e.n_num, 0)
		t.eq(e.num_head, false)
		t.eq(st.n_numc, 0)
		w:check_invariants(t, { after_update = true })
	end
end)

test("every release lets go of a numbered candidate and its numbers", function(t)
	local w = numbers_world(t)
	local st = w.st

	local function numbered(options)
		local unit = w:spawn(options)

		w:frame()
		w:hit(unit, 100)
		w:frame()

		local e = w:entry(unit)

		run_until_demoted(t, w, e)
		t.ok(e.ni > 0)

		return unit, e
	end

	local function released(label, e)
		t.eq(e.state, w.Records.FREE, label)
		t.eq(e.ni, 0, label)
		t.eq(e.n_num, 0, label)
		t.eq(e.num_head, false, label .. ": no number on a pooled entry")
		t.eq(st.n_numc, 0, label)
		w:check_invariants(t)
	end

	-- The unit is deleted: the numbered step reads it at once.
	local unit, e = numbered()

	w:delete(unit)
	w:frame()
	released("unit gone", e)

	-- The breed turned off without a settings read: the sweep releases it.
	local features = { enabled = true, show_healthbar = true, show_damage_numbers = true }

	unit, e = numbered({ features = features })
	features.enabled = false
	w:run(0.25)
	released("breed off", e)

	-- The resync drops it.
	unit, e = numbered()
	w.Records.drop(st, unit)
	released("Records.drop", e)

	-- The handle comes back as a new unit: the pool hands the released entry out again at once.
	unit, e = numbered({ unit = "handle" })

	local gen = e.gen

	w:spawn({ unit = "handle" })
	t.eq(e.gen, gen + 1, "a spawn on the same handle released it")
	t.eq(w:entry("handle").seeded, false, "a fresh entry")
	t.eq(w:entry("handle").n_num, 0)
	t.eq(w:entry("handle").ni, 0)
	t.eq(st.n_numc, 0)
	w:check_invariants(t)
	w:delete("handle")
	w:frame()

	-- The HUD goes, and a second bind.
	local _, first = numbered()
	local _, second = numbered()

	w:detach()
	released("wipe", first)
	released("wipe", second)
	t.eq(st.num_pool.n_live, 0)
	t.eq(st.num_pool.n_free, 64, "the pool trimmed to its own")
	w:attach()
	_, e = numbered()
	w:attach()
	released("a second bind", e)
end)

test("no getter runs on a removed extension: deaths read after the extension went, with numbers on", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local member_unit, record_unit = w:spawn(), w:spawn()

		w:frame()
		w:hit(member_unit, 100)
		w:hit(record_unit, 100)
		w:frame()

		local member, record = w:entry(member_unit), w:entry(record_unit)

		run_until_demoted(t, w, member)
		run_until_demoted(t, w, record)
		w:hit(record_unit, 50)
		w:frame()
		t.eq(member.ni, 1, where)
		t.eq(record.state, w.Records.REC, where)
		-- Past the merge window, so the kill number is a number of its own.
		w:run(0.5)

		-- The extensions go before the deaths are read; the world's extensions raise an error on any
		-- getter now. A client's unit loses it before the is_dead field arrives, and the report of the
		-- killing blow comes in that frame; on the host unit_died names the unit first.
		for _, unit in ipairs({ member_unit, record_unit }) do
			if is_server then
				w:kill(unit)
				w:remove_extension(unit)
			else
				w:kill(unit, { strip = true })
				w:report(unit, { critical = true, damage = 900 })
			end
		end

		w:frame()

		for _, e in ipairs({ member, record }) do
			t.eq(e.dying, true, where .. ": promoted as dying")
			t.eq(e.ni, 0)
			t.eq(e.num_head.crit, not is_server, where .. ": a client's reports colour it, the host's is white")
		end

		t.same(values_of(member), { 900, 100 }, where)
		t.same(values_of(record), { 850, 50, 100 }, where)
		w:run(0.5)
		w:check_invariants(t, { after_update = true })
	end
end)

-- ---------------------------------------------------------------------------
-- The info label
-- ---------------------------------------------------------------------------

-- A breed with an armour type, super armour on the head, and a name.
local LABEL_BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = { head = "headshot" },
	armor_type = "armored",
	hitzone_armor_override = { head = "super_armor" },
}

local LOCALIZE = {
	loc_weapon_stats_display_armored = "Flak Armour",
	loc_weapon_stats_display_super_armor = "Carapace",
	loc_breed_display_name_renegade_berzerker = "Scab Rager",
}

-- A world whose records keep the info label: the setting and the breed's switch on, in the armour
-- type mode, and the renderer's draws_labels. options: is_server, settings, features (added to),
-- localize, draws_numbers, draws_dps.
local function label_world(t, options)
	options = options or {}

	local features = { show_info_label = true, info_label_content = "armour_type" }
	local overrides = { show_armour_type = true }

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	for k, v in pairs(options.settings or {}) do
		overrides[k] = v
	end

	return world(t, {
		settings = settings(overrides),
		features = features,
		is_server = options.is_server,
		draws_labels = true,
		draws_numbers = options.draws_numbers,
		draws_dps = options.draws_dps,
		localize = options.localize or LOCALIZE,
	})
end

test("the info label: the armour type, by the hit zone on the host; the enemy's name; full debug's armour type", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = label_world(t, { is_server = is_server })
		local unit = w:spawn({ breed = LABEL_BREED })

		w:frame()

		local e = w:entry(unit)

		t.eq(e.label, false, where .. ": a candidate takes its label at its promotion")
		w:hit(unit, 100)
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.eq(e.label, "Flak Armour", where .. ": the body armour, no zone named yet")
		t.eq(e.label_zoned, true, where)

		-- A client's zone is never named (husk_health_extension.lua:105-126): its label stays the body
		-- armour, as HM's "center_mass".
		w:hit(unit, 50, { zone = "head" })
		w:frame()
		t.eq(e.label, is_server and "Carapace" or "Flak Armour", where .. ": the head's armour")
		w:hit(unit, 50, { zone = "torso" })
		w:frame()
		t.eq(e.label, "Flak Armour", where .. ": no armour by zone for the torso")
		-- A hit without a health change names a zone too: read at its report, on the host only (a
		-- client's reads nothing of the extension).
		local hit_info = w.reads.hit_info

		w:hit(unit, 0, { zone = "head" })
		w:frame()
		t.eq(e.damage, 200, where)
		t.eq(e.label, is_server and "Carapace" or "Flak Armour", where .. ": read at the report")
		t.eq(w.reads.hit_info > hit_info, is_server, where .. ": the last hit's getters")

		-- The enemy-name mode follows no zone.
		w.features.info_label_content = "enemy_name"
		w:set("show_armour_type", true)
		w:frame()
		t.eq(e.label, "Scab Rager", where)
		t.eq(e.label_zoned, false, where)

		-- Full debug takes the armour type, whatever the mode.
		w.env.mod._psykhanium_full_debug_display = true
		w.Records.read_settings(w.cfg, w.env.mod)
		w:frame()
		t.eq(e.label, is_server and "Carapace" or "Flak Armour", where .. ": full debug")
		t.eq(e.label_zoned, true, where)
		w.env.mod._psykhanium_full_debug_display = nil
		w.features.info_label_content = "armour_type"

		-- Off by the setting or the breed's switch, and not kept while the renderer does not draw it.
		w:set("show_armour_type", false)
		w:frame()
		t.eq(e.label, false, where .. ": the setting off")
		t.eq(e.label_zoned, false, where)
		w:set("show_armour_type", true)
		w:frame()
		t.ok(e.label, where)
		w.features.show_info_label = false
		w:set("show_armour_type", true)
		w:frame()
		t.eq(e.label, false, where .. ": the breed's switch off")
		w.features.show_info_label = true
		w.st.draws_labels = false
		w:set("show_armour_type", true)
		w:frame()
		t.eq(e.label, false, where .. ": not drawn")
		w:check_invariants(t, { after_update = true })
	end
end)

test("the label's texts: Localize once per key and HUD, none for an empty or unlocalized text", function(t)
	local w = label_world(t, {
		localize = {
			loc_weapon_stats_display_armored = "Flak Armour",
			loc_weapon_stats_display_unarmored = "",
			loc_breed_display_name_renegade_berzerker = "Scab Rager",
		},
	})

	local function label_of(breed, mode)
		w.features.info_label_content = mode or "armour_type"
		w:set("show_armour_type", true)

		local unit = w:spawn({ breed = breed })

		w:frame()
		w:hit(unit, 10)
		w:frame()

		return w:entry(unit).label
	end

	t.eq(label_of(LABEL_BREED), "Flak Armour")

	local calls = w.n_localize

	for _ = 1, 5 do
		t.eq(label_of(LABEL_BREED), "Flak Armour")
	end

	t.eq(w.n_localize, calls, "localized once for the HUD")
	-- HM's _localize_or_fallback with "" (HealthbarMarker.lua:249-260, 305-324).
	t.eq(label_of({ name = "a", armor_type = "berserker" }), false, "unlocalized")
	t.eq(label_of({ name = "b", armor_type = "unarmored" }), false, "an empty text")
	t.eq(label_of({ name = "c", armor_type = "no_such_type" }), false, "an armour type without a loc key")
	t.eq(label_of({ name = "d" }), false, "no armour type")
	t.eq(label_of({ name = "e", display_name = "" }, "enemy_name"), false, "an empty name key")
	t.eq(label_of({ name = "f" }, "enemy_name"), false, "no name")
	t.eq(label_of({ name = "g", display_name = "loc_x" }, "enemy_name"), false, "an unlocalized name")
	t.eq(label_of(LABEL_BREED, "enemy_name"), "Scab Rager")

	-- A second HUD localizes again (I11: a language change shows from the next HUD on).
	calls = w.n_localize
	w:attach()
	t.eq(label_of(LABEL_BREED, "enemy_name"), "Scab Rager")
	t.eq(w.n_localize, calls + 1, "the next HUD localizes again")
end)

test("the post-kill hide takes the label away for good; a dying candidate is kept for its label", function(t)
	local w = label_world(t, { settings = { post_kill_display_duration = 0, show_dps = true }, draws_dps = true })
	local unit = w:spawn({ breed = LABEL_BREED })

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	t.eq(e.label, "Flak Armour")
	w:kill(unit)
	w:frame()
	t.eq(e.dying, true)
	t.eq(e.pk_visible, false)
	t.eq(e.label, false, "hidden with the bar")
	t.eq(e.label_zoned, false)
	w:set("show_armour_type", true)
	w:frame()
	t.eq(e.label, false, "the refresh keeps it off")

	-- A candidate killed with only its label to show for the post-kill time is kept for it, and
	-- shows it (HealthbarMarker.lua:1329-1330, 472-494); without the label it is released.
	w:set("post_kill_display_duration", 2)
	w:set("show_dps", false)

	local quiet = { enabled = true, show_healthbar = false, show_info_label = true, info_label_content = "armour_type" }
	local labelled = w:spawn({ breed = LABEL_BREED, features = quiet })

	w:frame()
	w:kill(labelled)
	w:frame()

	local l = w:entry(labelled)

	t.eq(l.state, w.Records.REC, "kept for its label")
	t.eq(l.bar_on, false)
	t.eq(l.label, "Flak Armour")
	t.eq(w.st.n_want, 1, "wanted for its label")

	quiet.show_info_label = false

	local bare = w:spawn({ breed = LABEL_BREED, features = quiet })

	w:frame()
	w:kill(bare)
	w:frame()
	t.eq(w:entry(bare), nil, "nothing to show: released")
	w:check_invariants(t, { after_update = true })
end)

test("no getter runs on a removed extension with a zoned label: reports, settings and deaths after it went", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = label_world(t, { is_server = is_server })
		local record_unit, candidate_unit = w:spawn({ breed = LABEL_BREED }), w:spawn({ breed = LABEL_BREED })

		w:frame()
		w:hit(record_unit, 100, { zone = "head" })
		w:hit(candidate_unit, 100)
		w:frame()

		local record, candidate = w:entry(record_unit), w:entry(candidate_unit)

		run_until_demoted(t, w, candidate)
		w:hit(record_unit, 50, { zone = "head" })
		w:frame()
		t.eq(record.label_zoned, true, where)
		t.eq(candidate.label_zoned, true, where)

		-- The extensions go before the deaths are read (the world's extensions now raise an error on
		-- any getter): reports on both, a settings change (every record's flags again), and the
		-- deaths with their killing blows.
		for _, unit in ipairs({ record_unit, candidate_unit }) do
			if is_server then
				w:kill(unit, { hit = { zone = "torso" } })
				w:remove_extension(unit)
				w:report(unit, { damage = 0 })
			else
				w:kill(unit, { strip = true })
				w:report(unit, { damage = 900 })
			end
		end

		w:set("show_armour_type", true)
		w:frame()
		t.eq(record.dying, true, where)
		t.eq(candidate.dying, true, where .. ": promoted as dying")
		t.eq(candidate.label, "Flak Armour", where .. ": the label of its last read zone")
		w:report(record_unit, { damage = 0 })
		w:set("show_armour_type", true)
		w:run(0.5)
		w:check_invariants(t, { after_update = true })
	end
end)

test("a numbered candidate keeps its label through the revision pass; a promotion takes the label anew", function(t)
	local w = label_world(t, { draws_numbers = true, settings = { show_damage_numbers = true },
		features = { show_damage_numbers = true } })
	local unit = w:spawn({ breed = LABEL_BREED })

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	run_until_demoted(t, w, e)
	t.ok(e.ni > 0)
	t.eq(e.label, "Flak Armour")

	local trev = e.trev

	-- The revision pass clears only a member's numbers that are off; its label, zone flag and
	-- revision stay until it is a record again.
	w:set("show_armour_type", false)
	w:frame()
	t.eq(e.ni > 0 and e.n_num > 0, true, "still a numbered candidate")
	t.eq(e.label, "Flak Armour")
	t.eq(e.label_zoned, true)
	t.eq(e.trev, trev)
	w:hit(unit, 30)
	w:frame()
	t.eq(e.state, w.Records.REC)
	t.eq(e.label, false, "the promotion takes the settings of now")
	t.eq(e.trev, w.cfg.rev)

	-- And the other way: the label turned on while it is a numbered candidate shows at its promotion.
	run_until_demoted(t, w, e)
	t.ok(e.ni > 0)
	w:set("show_armour_type", true)
	w:frame()
	t.eq(e.label, false)
	w:hit(unit, 30)
	w:frame()
	t.eq(e.label, "Flak Armour")
	w:check_invariants(t, { after_update = true })
end)

test("a candidate whose flags wait for its promotion reads no zone at a report; the promotion reads it", function(t)
	local w = label_world(t, { is_server = true })
	local unit = w:spawn({ breed = LABEL_BREED })

	w:frame()
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)

	run_until_demoted(t, w, e)
	t.eq(e.label_zoned, true)

	-- Every text off: the candidate keeps the flags of its demotion until it is a record again.
	w:set("show_armour_type", false)
	w:set("show_dps", false)
	w:set("show_damage_numbers", false)
	w:frame()
	t.eq(e.label_zoned, true, "the flags of its demotion")
	t.ok(e.trev ~= w.cfg.rev, "its flags wait")

	local hit_info, localized = w.reads.hit_info, w.n_localize

	w:hit(unit, 0, { zone = "head" })
	w:frame()
	t.eq(e.state, w.Records.CAND)
	t.eq(w.reads.hit_info, hit_info, "no zone read at the report")
	t.eq(w.n_localize, localized, "nothing localized")
	t.eq(e.label, "Flak Armour", "the label of its demotion")

	-- The label on again: the promotion reads the zone the report named.
	w:set("show_armour_type", true)
	w:heal(unit, 50)
	w:report(unit, { damage = 0 })

	local frames = 0

	while e.state ~= w.Records.REC and frames < 100 do
		w:frame()
		frames = frames + 1
	end

	t.eq(e.state, w.Records.REC, "the heal brings it back")
	t.eq(e.label, "Carapace", "the zone read at the promotion")
	w:check_invariants(t, { after_update = true })
end)

-- ---------------------------------------------------------------------------
-- Pool and containers
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- R3: the DoT and debuff indicators
-- ---------------------------------------------------------------------------

test("the records take the template's status engine, slot places and key check; R3's switches start off", function(t)
	local w = world(t, { settings = settings() })
	local st, template = w.st, w.template
	local Status, Layout = template.get_status()

	t.eq(st.Status, Status)
	t.eq(st.Layout, Layout)
	t.eq(st.ANY, Status.ANY, "the engine's flags, filled in place")
	t.eq(st.refresh_status, template.refresh_boss_status, "the template's own key check")
	t.eq(st.get_settings_revision, template.get_settings_revision)
	t.eq(st.next_phase, Status.next_phase, "the engine's phases by default")
	t.eq(st.wrap_timer, Status.wrap_timer)

	-- The template's own grid: Layout.overhead_grid keeps one table per bar size, and the marker
	-- widget is built from it (998ccc2's marker file, frozen, the last with the widget, in the same
	-- environment with its own layout).
	local grid = Layout.overhead_grid(template.size[1], template.size[2])
	local frozen = w.env:load("tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua")
	local definition = frozen.create_widget_defintion(frozen, "pivot")

	for i = 1, Layout.SLOTS do
		local icon, text = definition.style[Layout.ICON_IDS[i]], definition.style[Layout.TEXT_IDS[i]]

		t.eq(icon.offset[1], grid.x[i], "slot " .. i)
		t.eq(icon.offset[2], grid.y[i], "slot " .. i)
		t.eq(text.offset[1], grid.x[i], "slot " .. i)
		t.eq(text.offset[2], grid.y[i], "slot " .. i)
	end

	t.eq(st.polls_status, false)
	t.eq(st.draws_status, false)
	t.eq(st.draws_grid, false)
	t.eq(st.n_lane + st.n_born + st.n_had + st.n_gdraw, 0)

	-- Another phase counter, as the twin gives it.
	local function counter()
		return 0
	end

	w.deps.next_phase = counter
	w.deps.polls_status = true
	t.eq(w.Records.new(w.deps).next_phase, counter)
	t.eq(w.Records.new(w.deps).polls_status, true)
	w.deps.next_phase, w.deps.polls_status = nil, nil

	-- The status step's tick takes the poll interval as a literal.
	local interval = Status.POLL_INTERVAL

	Status.POLL_INTERVAL = 0.2
	t.raises(function()
		w.Records.new(w.deps)
	end, "poll interval")
	Status.POLL_INTERVAL = interval
end)

-- HM's flags against grid_flags over every switch that reaches them: the marker's own update
-- (998ccc2's marker file, frozen) runs with a line added after its combo (HealthbarMarker.lua:1385)
-- that keeps it in the content, and its label row is content.healthbars_show_info_label
-- (use_armour_slot_offset, HM:1339-1342).
test("grid_flags gives HM's categories and label row over every switch, full debug and the post-kill hide", function(t)
	local Driver = dofile(t.root .. "tests/Healthbars/support/marker_driver.lua")
	local path = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
	local file = assert(io.open(t.root .. path, "rb"))
	local text = file:read("*a"):gsub("\r\n", "\n")

	file:close()

	local line = "\tlocal combo = (show_dots and 2 or 0) + (show_debuffs and 1 or 0)\n"
	local at = text:find(line, 1, true)

	t.ok(at, "the combo's line")
	text = text:sub(1, at + #line - 1) .. "\tcontent.hb_test_combo = combo\n" .. text:sub(at + #line)

	local d = Driver.new(t, { template_path = path, sources = { [path] = text } })
	local Records = d.env:load("Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua")
	local cfg = {}
	local st = { cfg = cfg }
	local e = { features = d.features, pk_visible = true, combo = -1, g_row = -1 }
	local cases, combos, rows = 0, {}, { [true] = 0, [false] = 0 }

	for _, full_debug in ipairs({ false, true }) do
		for _, armour in ipairs({ true, false, "unset" }) do
			for mask = 0, 7 do
				for _, pk_visible in ipairs({ true, false }) do
					d:set_feature("show_dots", mask % 2 == 1)
					d:set_feature("show_debuffs", math.floor(mask / 2) % 2 == 1)
					d:set_feature("show_info_label", mask >= 4)
					d:set("show_armour_type", armour ~= "unset" and armour or nil)
					d:set_full_debug(full_debug)
					d.content.post_kill_ui_visible = pk_visible
					d:update(1 / 60)
					Records.read_settings(cfg, d.env.mod)
					e.pk_visible = pk_visible
					Records.grid_flags(st, e)

					local where = string.format("full debug %s, label %s, features %d, post-kill UI %s", tostring(full_debug),
						tostring(armour), mask, tostring(pk_visible))

					t.eq(e.combo, d.content.hb_test_combo, where .. ": combo")
					t.eq(e.g_row, d.content.healthbars_show_info_label, where .. ": label row")
					cases = cases + 1
					combos[e.combo] = true
					rows[e.g_row] = rows[e.g_row] + 1
				end
			end
		end
	end

	t.eq(cases, 96)
	t.ok(combos[0] and combos[1] and combos[2] and combos[3], "every combo")
	t.ok(rows[true] > 0 and rows[false] > 0, "both rows")

	-- Path R reads the settings in Records.read_settings alone, and in read_texts, which only it calls.
	local source = assert(io.open(t.root .. "Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua", "rb"))
	local records_text = source:read("*a"):gsub("\r\n", "\n")
	local reads = 0

	source:close()

	for _ in records_text:gmatch(":get%(") do
		reads = reads + 1
	end

	local read_settings = records_text:match("function Records%.read_settings.-\nend\n")
	local read_texts = records_text:match("\nlocal function read_texts.-\nend\n")
	local inside, calls = 0, 0

	for _ in (read_settings .. read_texts):gmatch(":get%(") do
		inside = inside + 1
	end

	for _ in records_text:gmatch("read_texts%(") do
		calls = calls + 1
	end

	t.ok(reads > 0 and reads == inside, "mod:get outside Records.read_settings and read_texts")
	t.ok(calls == 2 and read_settings:find("= read_texts(cfg, mod)", 1, true), "read_texts called by Records.read_settings alone")
end)

test("the indicators' flags are taken at the spawn, in the revision step and at the post-kill hide", function(t)
	local w = world(t, {
		settings = settings({ show_armour_type = true, post_kill_display_duration = 0, dps_report_duration = 3 }),
		features = { show_dots = true, show_info_label = true },
	})
	local cand, rec = w:spawn(), w:spawn()
	local seeded = w:spawn({ seed_now = true })

	for _, unit in ipairs({ cand, rec, seeded }) do
		t.eq(w:entry(unit).combo, 2, "at the spawn")
		t.eq(w:entry(unit).g_row, true)
	end

	w:frame()
	w:hit(rec, 100)
	w:frame()
	t.eq(w:entry(rec).state, w.Records.REC)

	-- A feature and the label switch: every candidate and record takes them at the next update.
	w.features.show_debuffs = true
	w.features.show_dots = false
	w:set("show_armour_type", false)

	for _, unit in ipairs({ cand, rec, seeded }) do
		t.eq(w:entry(unit).combo, 2, "not before the update")
	end

	w:frame()

	for _, unit in ipairs({ cand, rec, seeded }) do
		t.eq(w:entry(unit).combo, 1, "after the revision")
		t.eq(w:entry(unit).g_row, false)
	end

	-- Full debug turns everything on.
	w.env.mod._psykhanium_full_debug_display = true
	w:set("show_armour_type", false)
	w:frame()
	t.eq(w:entry(cand).combo, 3)
	t.eq(w:entry(cand).g_row, true)
	w.env.mod._psykhanium_full_debug_display = false
	w:set("show_armour_type", true)
	w:frame()

	-- The post-kill hide (post-kill 0 with a DPS report) turns them off for good.
	w:kill(rec)
	w:frame()

	local e = w:entry(rec)

	t.eq(e.dying, true)
	t.eq(e.pk_visible, false, "hidden")
	t.eq(e.combo, 0)
	t.eq(e.g_row, false)
	w:set("show_dps", true)
	w:frame()
	t.eq(e.combo, 0, "a revision keeps them off")
	t.eq(w:entry(cand).combo, 1)
end)

-- A world whose records poll the indicators, every enemy with a buff extension. Bleed (a DoT) and
-- Skullcrusher and Damage taken (debuffs) are on; the categories per breed come from `features`.
local STATUS_SETTINGS = { bleed = true, skullcrusher = true, damage_taken = true, stagger = true }

local function status_world(t, options)
	options = options or {}

	local over = {}

	for k, v in pairs(STATUS_SETTINGS) do
		over[k] = v
	end

	for k, v in pairs(options.settings or {}) do
		over[k] = v
	end

	local features = { show_dots = true, show_debuffs = true }

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	return world(t, { settings = settings(over), features = features, polls_status = true, buffs = true,
		is_server = options.is_server, next_phase = options.next_phase, draws_numbers = options.draws_numbers,
		draws_status = options.draws_status, draws_grid = options.draws_grid })
end

-- The poll timer of `unit`'s state, the poll lane's while the state is in it.
local function timer_of(w, unit)
	return w.Records.status_timer(w.st, w:entry(unit))
end

-- Runs frames until the state of `unit`'s entry polls in the next frame of `dt`.
local function until_due(t, w, unit, dt)
	for _ = 1, 100 do
		if timer_of(w, unit) + dt >= 0.1 then
			return
		end

		w:frame(dt)
	end

	t.fail("the state never became due")
end

test("states are born in seq order with the markers' phases: spawn and revision births, burns", function(t)
	local phases = 0
	local w = status_world(t, {
		next_phase = function()
			phases = phases + 1

			return phases * 1e-3
		end,
	})
	-- Breed A shows no category yet; breed B both.
	local a = { enabled = true, show_healthbar = true, show_dots = false, show_debuffs = false }
	local b = { enabled = true, show_healthbar = true, show_dots = true, show_debuffs = true }
	local units = {}

	for i = 1, 20 do
		units[i] = w:spawn({ features = a })
	end

	w:frames(3)
	t.eq(w.st.n_states, 0, "no category: no state")
	t.eq(phases, 0)

	-- Some candidates go, so the rest are out of seq order in the candidates' array.
	for _, i in ipairs({ 3, 7, 11 }) do
		w:delete(units[i])
	end

	w:run(0.3)
	t.eq(w.st.n_cands, 17)

	-- In one frame: breed A's debuffs come on (a revision: 17 births in the candidates' order) and 20
	-- enemies of breed B spawn (20 births in spawn order, queued first).
	for i = 21, 40 do
		units[i] = w:spawn({ features = b })
	end

	a.show_debuffs = true
	w:set("show_bar", true)
	t.eq(w.st.n_born, 20, "the spawns' births, before the update")

	local dt = 1 / 60

	w:frame(dt)
	t.eq(w.st.n_born, 0)
	t.eq(phases, 37, "one phase per state")
	t.eq(w.st.n_states, 37)

	local last_seq, last_timer = -1, -1

	for i = 1, 40 do
		local e = w:entry(units[i])

		if e then
			t.ok(e.seq > last_seq)
			t.ok(e.status and timer_of(w, units[i]) > last_timer, "enemy " .. i .. ": its phase after the earlier ones'")
			last_seq, last_timer = e.seq, timer_of(w, units[i])
		end
	end

	t.eq(timer_of(w, units[1]), 1e-3 + dt, "the first enemy's phase, ticked in its birth frame")

	-- Burns: in one frame A, B and C spawn, B dies before its first read (its marker made its state at
	-- its first update, before its death branch), D is deleted (no marker update), E's breed goes off
	-- (removed before its update).
	local e_features = { enabled = true, show_healthbar = true, show_dots = true, show_debuffs = true }
	local ua, ub, uc = w:spawn({ features = b }), w:spawn({ features = b }), w:spawn({ features = b })
	local ud, ue = w:spawn({ features = b }), w:spawn({ features = e_features })

	w:kill(ub, { no_event = true })
	w:delete(ud)
	e_features.enabled = false
	w:frame(dt)
	t.eq(w:entry(ub), nil)
	t.eq(w:entry(ud), nil)
	t.eq(w:entry(ue), nil)
	t.eq(w.st.n_burns, 1, "B's burn")
	t.eq(phases, 40, "A, B's burn and C")
	t.eq(timer_of(w, ua), 38e-3 + dt)
	t.eq(timer_of(w, uc), 40e-3 + dt, "C after B's burn")
	w:check_invariants(t, { after_update = true })

	-- The resync takes a marker away before its first update (Records.drop): the marker made no state,
	-- so the birth goes with the entry, no burn.
	local dropped = w:spawn({ features = b })

	t.eq(w.st.n_born, 1)
	w.Records.drop(w.st, dropped)
	w:frame(dt)
	t.eq(w:entry(dropped), nil)
	t.eq(w.st.n_burns, 1, "a dropped birth: no burn")
	t.eq(phases, 40, "a dropped birth: no phase")
	w:check_invariants(t, { after_update = true })
	w:delete(dropped)

	-- A birth that no longer qualifies when the status step comes makes no state and takes no phase,
	-- as its marker makes none. (a) An entry read at once (the attach scan, the resync) whose unit is
	-- deleted before the next update: no seed read releases it first.
	local states = w.st.n_states
	local gone = w:spawn({ features = b, seed_now = true })

	t.ok(w:entry(gone).bi > 0, "its birth is queued")
	w:delete(gone)
	w:frame(dt)
	t.eq(phases, 40, "a unit outside ALIVE: no phase")
	t.eq(w.st.n_states, states)
	t.eq(w.st.n_burns, 1, "a unit outside ALIVE: no burn")
	w:check_invariants(t, { after_update = true })

	-- (b) A record of a breed with no category, whose debuffs come on in the revision that turns the
	-- breed off: the revision step queues its birth, the records pass lets it go.
	local c = { enabled = true, show_healthbar = true, show_dots = false, show_debuffs = false }
	local rec_off = w:spawn({ features = c })

	w:frame(dt)
	w:hit(rec_off, 100)
	w:frame(dt)
	t.eq(w:entry(rec_off).state, w.Records.REC)
	c.show_debuffs = true
	c.enabled = false
	w:set("show_bar", true)
	w:frame(dt)
	t.eq(w:entry(rec_off), nil, "a breed off: released in the records pass")
	t.eq(phases, 40, "a breed off: no phase")
	t.eq(w.st.n_states, states)
	w:check_invariants(t, { after_update = true })

	-- (c) A record whose death timers ran out in the last update (flagged for removal; without a DPS
	-- report no post-kill hide turned its categories off for good), its DoTs turned on before the next.
	local dead_features = { enabled = true, show_healthbar = true, show_dots = false, show_debuffs = false }
	local dead = w:spawn({ features = dead_features })

	w:frame(dt)
	w:hit(dead, 100)
	w:frame(dt)

	local de = w:entry(dead)

	t.eq(de.state, w.Records.REC)
	w:kill(dead)

	for _ = 1, 600 do
		w:frame(dt)

		if de.remove then
			break
		end
	end

	t.eq(de.remove, true, "the death timers ran out")
	t.eq(de.pk_visible, true, "no post-kill hide")
	dead_features.show_dots = true
	w:set("show_bar", true)
	w:frame(dt)
	t.eq(w:entry(dead), nil, "flagged for removal: released in the records pass")
	t.eq(phases, 40, "flagged for removal: no phase")
	t.eq(w.st.n_states, states)
	w:check_invariants(t, { after_update = true })

	-- (d) A burn (killed before its first read) in the window in which every indicator kind goes off,
	-- its breed's categories still on: Status.ANY is all false at the status step, so no phase.
	local burnt = w:spawn({ features = b })

	t.eq(w.st.n_born, 1)
	w:kill(burnt, { no_event = true })

	for kind in pairs(STATUS_SETTINGS) do
		w:set(kind, false)
	end

	w:frame(dt)
	t.eq(w:entry(burnt), nil)
	t.eq(w.st.n_burns, 1, "every kind off: no burn")
	t.eq(phases, 40, "every kind off: no phase")
	t.eq(w.st.n_states, states)
	w:check_invariants(t, { after_update = true })

	for kind in pairs(STATUS_SETTINGS) do
		w:set(kind, true)
	end

	w:frame(dt)

	-- A detach empties the births first: no burn.
	w:spawn({ features = b })
	t.eq(w.st.n_born, 1)
	w:detach()
	t.eq(w.st.n_born, 0)
	t.eq(w.st.n_burns, 1, "no burn at a detach")
	t.eq(w.st.n_lane, 0, "the lane is empty")
end)

-- The marker's gate opens and closes only at the events that change its inputs.
test("the poll lane follows the marker's gate: a kind off, the categories off, a kind on, the hide, release", function(t)
	local w = status_world(t, { settings = { post_kill_display_duration = 0, dps_report_duration = 3 } })
	local unit = w:spawn()

	w:frame()

	local e = w:entry(unit)
	local status = e.status

	t.ok(status, "a state")
	t.ok(e.li > 0, "enabled kinds: in the lane")

	-- Bleed: a poll finds it, its slots are written.
	w:add_buff(unit, "bleed", 2)
	w:run(0.15)
	t.eq(status.n, 1)
	t.eq(e.g_act, true)
	t.eq(e.g_n, 1)
	t.ok(e.grid.slots[1].mat and e.grid.slots[1].txt == "2", "the bleed's icon and stacks")
	w:check_invariants(t, { after_update = true })

	-- Every kind off: the gate stays open while Bleed shows, the next poll empties it, and then
	-- closes it (no indicator enabled, the signature empty).
	for kind in pairs(STATUS_SETTINGS) do
		w:set(kind, false)
	end

	w:frame()
	t.ok(e.li > 0, "open while an indicator shows")
	w:run(0.12)
	t.eq(status.n, 0)
	t.eq(e.g_n, 0)
	t.eq(e.li, 0, "closed")

	local polls = status.polls

	w:run(0.5)
	t.eq(status.polls, polls, "the timer stands")
	w:check_invariants(t, { after_update = true })

	-- A kind back on: the resolution opens the gate in the revision step.
	w:set("bleed", true)
	w:frame()
	t.ok(e.li > 0, "a kind on")
	w:run(0.15)
	t.eq(status.n, 1)

	-- Both categories off with Bleed showing: the next due tick clears it (the signature stays) and
	-- the gate closes.
	w.features.show_dots = false
	w.features.show_debuffs = false
	w:set("show_bar", true)
	w:frame()
	t.eq(e.combo, 0)
	t.ok(e.li > 0, "open while an indicator shows")
	w:run(0.12)
	t.eq(status.n, 0)
	t.ok(status.sig_n > 0, "the clear keeps the signature")
	t.eq(e.li, 0)
	w:check_invariants(t, { after_update = true })

	-- On again; then the hide: post-kill 0 with a DPS report.
	w.features.show_dots = true
	w.features.show_debuffs = true
	w:set("show_bar", true)
	w:run(0.15)
	t.eq(status.n, 1)
	w:hit(unit, 100)
	w:frame()
	w:kill(unit)
	w:frame()
	t.eq(e.pk_visible, false, "hidden")
	t.eq(status.n, 0)
	t.eq(e.g_n, 0)
	t.eq(e.g_act, false)
	t.eq(e.li, 0, "the hide closes the gate")
	t.eq(e.grid.n, 0)
	w:check_invariants(t, { after_update = true })
	w:run(1)
	t.eq(w:entry(unit) ~= nil, true, "the report keeps it")

	-- Release: the state goes into spare, reset.
	w:delete(unit)
	w:frame()
	t.eq(w:entry(unit), nil)
	t.eq(e.status, false)
	t.eq(e.spare, status, "kept for the entry's next life")
	t.eq(status.n + status.sig_n + status.polls, 0)
	w:check_invariants(t, { after_update = true })
end)

-- The lane keeps its members' timers in st.lane_t. Against the marker's arithmetic on a timer of
-- the test's own: each timer joins with its state's value, runs in the array while the state's
-- field stands, moves with its entry when a swap-remove fills a gap, and goes back into the field
-- when it leaves, where it stands until it joins again.
test("the lane's timers: seeded at the join, ticked as the marker's, moved by a swap-remove, written back", function(t)
	local phases = 0
	local w = status_world(t, {
		next_phase = function()
			phases = phases + 1

			return phases * 7 % 100 * 1e-3
		end,
	})
	local st, Status = w.st, w.st.Status
	-- Every third enemy is of breed B, so B's leaving takes entries out of the lane's middle.
	local a = { enabled = true, show_healthbar = true, show_dots = true, show_debuffs = true }
	local b = { enabled = true, show_healthbar = true, show_dots = true, show_debuffs = true }
	local n = 12
	local units, entries, joined, ref = {}, {}, {}, {}

	for i = 1, n do
		units[i] = w:spawn({ features = i % 3 == 0 and b or a })
	end

	-- Frame times with hitches, two of them past two poll intervals (the wrap's second branch).
	local dts = { 1 / 60, 1 / 144, 0.05, 1 / 30, 0.23, 1 / 165, 0.27, 1 / 60, 0.1 }
	local step = 0

	local function all()
		return true
	end

	local function in_a(i)
		return i % 3 ~= 0
	end

	-- One frame; the test's timers of the enemies in the lane during its tick follow.
	local function frame(in_lane)
		step = step % #dts + 1

		local dt = dts[step]

		w:frame(dt)

		for i = 1, n do
			if ref[i] and in_lane(i) then
				local timer = ref[i] + dt

				if timer < Status.POLL_INTERVAL then
					ref[i] = timer
				else
					ref[i] = Status.wrap_timer(timer)
				end
			end
		end
	end

	local function check(where, in_lane)
		for i = 1, n do
			local e = entries[i]

			if w:entry(units[i]) == e then
				local at = where .. ", enemy " .. i

				t.eq(w.Records.status_timer(st, e), ref[i], at .. ": the timer")
				t.eq(e.li > 0, in_lane(i), at .. ": in the lane")

				if e.li > 0 then
					t.eq(e.status.timer, joined[i], at .. ": the state's field stands while it is in the lane")
				else
					t.eq(e.status.timer, ref[i], at .. ": written back to the state")
				end
			end
		end

		t.eq(st.lane_t[st.n_lane + 1] or 0, 0, where .. ": nothing past the lane")
		w:check_invariants(t, { after_update = true })
	end

	-- The births, in seq order: each state takes its phase, joins and ticks in its birth frame.
	for i = 1, n do
		ref[i] = i * 7 % 100 * 1e-3
		joined[i] = ref[i]
	end

	frame(all)
	t.eq(phases, n)

	for i = 1, n do
		entries[i] = w:entry(units[i])
	end

	check("births", all)

	for f = 1, 20 do
		frame(all)
		check("frame " .. f, all)
	end

	-- B's categories off: B leaves in the revision step, before the tick. A's entries that filled
	-- the gaps took their timers along.
	local li = {}

	for i = 1, n do
		li[i] = entries[i].li
	end

	b.show_dots, b.show_debuffs = false, false
	w:set("show_bar", true)
	frame(in_a)

	local moved = 0

	for i = 1, n do
		if in_a(i) and entries[i].li ~= li[i] then
			moved = moved + 1
		end
	end

	t.ok(moved > 0, "a swap-remove moved an entry of A")
	check("B left", in_a)

	for f = 1, 15 do
		frame(in_a)
		check("B out, frame " .. f, in_a)
	end

	-- B again: it joins with the timer it left with.
	for i = 1, n do
		if not in_a(i) then
			joined[i] = ref[i]
		end
	end

	b.show_dots, b.show_debuffs = true, true
	w:set("show_bar", true)
	frame(all)
	check("B back", all)

	for f = 1, 15 do
		frame(all)
		check("B back, frame " .. f, all)
	end

	-- A release from the lane's front (the sweep finds the unit gone): the last member fills its
	-- slot.
	local last = st.lane_e[st.n_lane]

	t.eq(entries[1].li, 1, "the first enemy at the lane's front")
	w:delete(units[1])

	for f = 1, 60 do
		frame(all)
		check("deleted, frame " .. f, all)

		if not w:entry(units[1]) then
			break
		end
	end

	t.eq(w:entry(units[1]), nil, "released")
	t.eq(last.li, 1, "the last member in the front slot")

	for f = 1, 10 do
		frame(all)
		check("after the release, frame " .. f, all)
	end
end)

test("a reused entry takes its spare state and slot cache again; a detach trims the pool", function(t)
	local w = status_world(t)
	local units = {}

	for i = 1, 70 do
		units[i] = w:spawn()
	end

	w:frame()

	for i = 1, 70 do
		w:add_buff(units[i], "bleed", 1)
		w:add_buff(units[i], "increase_damage_received_while_staggered", 1)
	end

	w:run(0.15)

	local e = w:entry(units[1])
	local status, grid = e.status, e.grid

	t.ok(status and grid and e.g_n == 2, "a state and two slots")

	w:delete(units[1])
	w:run(0.3)
	t.eq(e.status, false)
	t.eq(e.spare, status)
	t.eq(e.grid, grid, "the cache stays with the entry")
	t.eq(grid.n, 0)
	t.ok(not grid.slots[1].mat and not grid.slots[1].txt, "its slot records keep no string")

	-- The pool hands out its last entry first: the released one.
	local states = w.st.n_states
	local unit = w:spawn()

	t.eq(w:entry(unit), e)
	w:frame()
	t.eq(e.status, status, "the spare state, not a new one")
	t.eq(e.spare, false)
	t.eq(w.st.n_states, states + 1)
	t.eq(status.relevance, w.st.Status.new_state(w.BREED, 0).relevance, "the breed's relevance")
	w:add_buff(unit, "bleed", 3)
	w:run(0.15)
	t.eq(e.grid, grid, "the same cache")
	t.eq(e.g_n, 1)
	w:check_invariants(t, { after_update = true })

	-- A spare of another load of the engine (a reload) is not reused.
	w:delete(unit)
	w:run(0.3)
	t.eq(e.spare, status)
	status.version = {}

	local again = w:spawn()

	t.eq(w:entry(again), e)
	w:frame()
	t.ok(e.status and e.status ~= status, "a new state")
	t.eq(e.status.version, w.st.Status.VERSION)
	t.eq(e.spare, false, "the old one let go")

	-- A detach: 71 entries were made; 64 stay in the pool, each with nothing of R3 that shows.
	w:detach()
	t.eq(w.st.n_pool, 64)
	t.eq(w.st.n_lane, 0)
	t.eq(w.st.n_gdraw, 0)
	w:check_invariants(t)
end)

-- The setting Warn before effects end (#160): the step after each poll (Status.warn_step). test_element.lua has
-- the icons it makes pulse.
test("a warning before an effect's end is decided after each poll or clear alone: kept without the buff extension, gone with the categories and in the entry's next life (#160)",
	function(t)
	local w = status_world(t, { settings = { expiry_warning = true, expiry_warning_seconds = 2 } })
	local Status = w.st.Status
	local units, steps = {}, 0
	local warn_step = Status.warn_step
	local skullcrusher

	for i = 1, Status.COUNT do
		if Status.IDS[i] == "skullcrusher" then
			skullcrusher = i
		end
	end

	Status.warn_step = function(status, now)
		steps = steps + 1

		return warn_step(status, now)
	end

	for i = 1, 3 do
		units[i] = w:spawn()
	end

	w:frame()

	for i = 1, 3 do
		w:add_buff(units[i], "increase_damage_received_while_staggered", 3)
		w:add_buff(units[i], "increase_damage_taken", 1)
	end

	-- `unit`'s entry, its state's warning for Skullcrusher and the one in its slot record.
	local function warning_of(unit)
		local e = w:entry(unit)
		local j = e.grid.at[skullcrusher]
		local s = j <= e.grid.n and e.grid.slots[j]

		return e.status.warn[skullcrusher], s and s.e == skullcrusher and s.warn, e
	end

	w:run(2.8)
	t.same({ warning_of(units[1]) }, { false, false, w:entry(units[1]) }, "2.2 s left")
	t.ok(steps > 60, "a step after each poll: " .. steps)
	w:run(0.5)

	for i = 1, 3 do
		local since, drawn, e = warning_of(units[i])

		t.ok(type(since) == "number" and since >= 3 - 1e-6 and since < 3.15, "enemy " .. i .. " warned from " .. tostring(since))
		t.eq(drawn, since, "in its slot record")
		t.eq(e.status.warned, true)
	end

	w:check_invariants(t, { after_update = true })

	-- The first loses its buff extension: its polls read nothing, so its warning stays with its last result.
	-- The others' polls go on.
	local since = warning_of(units[1])

	w:remove_buff_extension(units[1])
	steps = 0

	local before = w:entry(units[1]).status.polls + w:entry(units[2]).status.polls + w:entry(units[3]).status.polls

	w:run(0.5)
	t.eq(warning_of(units[1]), since, "without its buff extension")
	t.eq(w:entry(units[1]).status.warned, true)

	local polls = w:entry(units[1]).status.polls + w:entry(units[2]).status.polls + w:entry(units[3]).status.polls - before

	t.ok(steps > 0 and steps < polls, steps .. " steps in " .. polls .. " ticks: none for the enemy without one")

	-- The categories off: the clear, which needs no extension, ends it.
	w.features.show_dots, w.features.show_debuffs = false, false
	w:set("show_bar", true)
	w:run(0.12)

	for i = 1, 3 do
		local status = w:entry(units[i]).status

		t.same({ status.n, status.warned, status.warn[skullcrusher] }, { 0, false, false }, "enemy " .. i .. ", cleared")
		t.eq(w:entry(units[i]).grid.n, 0)
	end

	w:check_invariants(t, { after_update = true })

	-- An enemy goes while it warns: the entry's next enemy starts with nothing of it.
	w.features.show_debuffs = true
	w:set("show_bar", true)
	w:add_buff(units[2], "increase_damage_received_while_staggered", 1)
	w:run(3.3)

	local _, _, e = warning_of(units[2])
	local status = e.status

	t.eq(status.warned, true, "warns again")
	w:delete(units[2])
	w:run(0.3)
	t.eq(e.spare, status, "let go")

	local again = w:spawn()

	w:frame()
	t.eq(w:entry(again), e, "the same entry")
	t.eq(e.status, status, "the same state")
	t.eq(status.warned, false)
	w:add_buff(again, "increase_damage_received_while_staggered", 3)
	w:run(0.15)
	t.same({ warning_of(again) }, { false, false, e }, "its own effect, just applied")
	w:check_invariants(t, { after_update = true })
end)

test("the slider storm: a revision every frame resolves the engine once a frame and rewrites the lane's slots", function(t)
	local w = status_world(t)
	local units = {}

	for i = 1, 10 do
		units[i] = w:spawn()
	end

	w:frame()

	for i = 1, 10 do
		w:add_buff(units[i], "bleed", i)
	end

	w:run(0.2)

	local counters = w.st.Status.counters
	local resolves, repacks = counters.resolves, w.st.n_repacks

	for frame = 1, 120 do
		-- Bleed held at full duration: the stacks stay, the slots change by the font size alone.
		for i = 1, 10 do
			w:buff_ext(units[i]):set_progress("bleed", 1, w.t)
		end

		w:set("dot_text_font_size", 10 + frame % 7)
		w:frame()
	end

	t.eq(counters.resolves - resolves, 120, "one resolution a frame")
	t.ok(w.st.n_repacks - repacks >= 1200, "every lane member written in every frame")
	t.eq(w:entry(units[5]).g_n, 1)
	t.eq(w:entry(units[5]).grid.slots[1].txt, "5")
	t.eq(w:entry(units[5]).grid.slots[1].fs, 10 + 120 % 7, "the last font size")
	w:check_invariants(t, { after_update = true })
end)

test("polls run through deaths, buff extensions removed first, deleted units and corpses with buffs; " ..
	"none for a record flagged for removal or of a breed turned off", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = status_world(t, { is_server = is_server, settings = { post_kill_display_duration = 2 } })
		local corpse, stripped, deleted = w:spawn(), w:spawn(), w:spawn()

		w:frame()

		for _, unit in ipairs({ corpse, stripped, deleted }) do
			w:add_buff(unit, "bleed", 2)
			w:hit(unit, 10)
		end

		w:run(0.3)

		-- A corpse with buffs polls through its post-kill time.
		local e = w:entry(corpse)
		local before = e.status.polls

		w:kill(corpse)
		w:run(1)
		t.eq(e.dying, true, where)
		t.ok(e.status.polls >= before + 9, where .. ": the corpse polls")
		t.eq(e.status.n, 1, where .. ": its bleed")

		-- The buff extension goes first: the last result stays, the removed one is never read.
		local s = w:entry(stripped)

		w:remove_buff_extension(stripped)
		w:run(0.5)
		t.eq(s.status.n, 1, where .. ": the last result stays")
		w:kill(stripped, { strip = not is_server })
		w:run(0.5)

		-- A record whose unit left ALIVE, its extensions still there, in the frame its state is due: not
		-- polled, as its marker runs no update; the Stagger estimate would call Unit functions on it,
		-- which raise outside ALIVE.
		local d = w:entry(deleted)
		local dt = 1 / 60

		until_due(t, w, deleted, dt)
		w.env.mod._animation_events_available = true
		w.env.mod._estimated_stagger_start_times[deleted] = w.t - 1
		w.G.ALIVE[deleted] = nil
		w:frame(dt)
		t.eq(w:entry(deleted), nil, where .. ": released in the records pass")
		t.eq(d.status, false)
		w:delete(deleted)
		w:check_invariants(t, { after_update = true })

		-- The guard's two other terms, each alone, in a world of its own so that no other state polls: a
		-- record whose death timers ran out in the last update (flagged for removal, its unit still in
		-- ALIVE with its buffs; no DPS report, so no post-kill hide closes its gate) and a record whose
		-- breed goes off in the frame its state is due. Neither marker runs that update: the tick counts
		-- the due state, the engine polls nothing, the records pass lets the entry go.
		for _, removal in ipairs({ true, false }) do
			local case = where .. (removal and ": a record flagged for removal" or ": a record whose breed went off")
			local v = status_world(t, { is_server = is_server, settings = { post_kill_display_duration = 0.5,
				show_dps = false } })
			local unit = v:spawn()

			v:frame(dt)
			v:add_buff(unit, "bleed", 2)
			v:hit(unit, 10)
			v:run(0.3, dt)

			local r = v:entry(unit)

			t.eq(r.state, v.Records.REC, case)
			t.eq(r.status.n, 1, case .. ": its bleed")

			local step = dt

			if removal then
				v:kill(unit)

				for _ = 1, 300 do
					v:frame(dt)

					if r.remove then
						break
					end
				end

				t.eq(r.remove, true, case .. ": the death timers ran out")
				-- A frame of 0.1 s makes any state due.
				step = 0.1
			else
				until_due(t, v, unit, dt)
				v.features.enabled = false
				v:set("show_bar", true)
			end

			t.ok(r.li > 0, case .. ": in the lane")

			local counters = v.st.Status.counters
			local polls, ticks = counters.polls, v.st.n_sticks

			v:frame(step)
			t.eq(v.st.n_sticks, ticks + 1, case .. ": its due tick counted")
			t.eq(counters.polls, polls, case .. ": not polled")
			t.eq(v:entry(unit), nil, case .. ": released in the records pass")
			v:check_invariants(t, { after_update = true })
		end
	end
end)

test("with every indicator off from the start no state, birth, lane member or poll is made", function(t)
	for _, case in ipairs({
		{ "every kind off", { bleed = false, skullcrusher = false, damage_taken = false, stagger = false }, {} },
		{ "both categories off", {}, { show_dots = false, show_debuffs = false } },
	}) do
		local w = status_world(t, { settings = case[2], features = case[3] })
		local polls = w.st.Status.counters.polls
		local units = {}

		for i = 1, 20 do
			units[i] = w:spawn()
		end

		w:frame()

		for i = 1, 20 do
			w:add_buff(units[i], "bleed", 2)
			w:hit(units[i], 10)
		end

		w:run(2)
		w:kill(units[1])
		w:run(2)
		t.eq(w.st.n_states, 0, case[1])
		t.eq(w.st.n_lane + w.st.n_born + w.st.n_sticks, 0, case[1])
		t.eq(w.st.Status.counters.polls, polls, case[1] .. ": no poll")
	end
end)

test("a reused entry has the shape of a new one", function(t)
	local w = world(t, { settings = settings() })
	local fresh = w.st.pool[1]
	local blank = { gen = 0 }

	w.Records.reset_entry(blank)
	t.eq(keys(blank), keys(fresh))
end)

test("an entry starts its next life with a new one's values, also of what the draw keeps on it", function(t)
	local w = world(t, { settings = settings() })
	local fresh, st = {}, w.st

	for k, v in pairs(st.pool[1]) do
		fresh[k] = v
	end

	-- The projection's fields, the pivot and alpha of the last draw, the place among the drawn ones and whether it
	-- waits for one (HealthbarsDraw.lua).
	local drawn = { node = 7, in_view = true, ax = 1, ay = 2, az = 3, d2 = 14, px = 960, py = 540, pa = 0.5, place = 28, unlisted = true }
	local unit = w:spawn()
	local e = w:entry(unit)

	for k, v in pairs(drawn) do
		t.ok(fresh[k] ~= nil and fresh[k] ~= v, k .. " is a field of a new entry")
		e[k] = v
	end

	-- The same handle for another enemy: its entry is released and taken again.
	w:spawn({ unit = unit })
	t.eq(w:entry(unit), e, "the same entry")

	for k in pairs(drawn) do
		t.eq(e[k], fresh[k], k)
	end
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

-- Runs frames of `dt` until the record is hidden: it may only ever get fainter. Returns for how long it
-- showed in full from now on, and when it was gone.
local function watch_fade(t, w, e, dt, where)
	local from, full, vis = w.t, 0, e.vis

	for _ = 1, math.floor(12 / dt) do
		w:frame(dt)
		t.ok(e.vis <= vis, string.format("%s: back from %.3f to %.3f after %.3f s", where, vis, e.vis, w.t - from))
		vis = e.vis

		if vis == 1 then
			full = w.t - from
		elseif vis == 0 then
			return full, w.t - from
		end
	end

	t.fail(where .. ": never hidden")
end

-- The indicators keep records visible (draws_status). An enemy never hit gets Focus Target (no
-- duration): the poll that finds it promotes the candidate and opens the window, which stands while
-- the debuff is active; the record stays, whatever the time. Its end: the poll opens the window
-- again, the bar shows in full until it is over and fades once, and after the quiet second the entry
-- is a candidate again.
local function debuff_only(t, is_server)
	local w = status_world(t, { draws_status = true, is_server = is_server })
	local Records, st = w.Records, w.st
	local dt = 1 / 60
	local unit = w:spawn()

	w:run(0.5, dt)

	local e = w:entry(unit)

	t.eq(e.state, Records.CAND)
	w:add_buff(unit, "veteran_improved_tag_debuff", 1)
	until_due(t, w, unit, dt)
	w:frame(dt)
	t.eq(e.state, Records.REC, "the poll that found the debuff promoted it")
	t.eq(st.n_spromotions, 1)
	t.eq(st.n_swindows, 1)
	t.eq(e.window, 5, "the window opened and stands")
	t.eq(e.vis, 1)
	t.eq(e.had, true)
	t.eq(st.n_had, 1)
	t.eq(st.n_gonly, 1, "visible through the debuff alone")
	t.eq(e.damage_started, false)

	w:run(8, dt)
	t.eq(e.state, Records.REC, "kept while the debuff is active")
	t.eq(e.window, 5)
	t.eq(e.vis, 1)
	t.eq(e.quiet_t, 0)

	w:remove_buff(unit, "veteran_improved_tag_debuff", 1)
	until_due(t, w, unit, dt)
	w:frame(dt)

	local t_end = w.t

	t.eq(e.g_act, false)
	t.eq(e.had, false)
	t.eq(st.n_had, 0)
	t.eq(st.n_gonly, 0)
	t.eq(st.n_swindows, 2, "the end's poll opened the window")
	t.eq(e.vis, 1, "in full in the end's frame")

	local tol = 2 * dt + 1e-9
	local full, gone = watch_fade(t, w, e, dt, "after the end")

	t.near(full, 5, tol, "in full for the window")
	t.near(gone, 5.35, tol, "gone after one fade")

	while e.state == Records.REC and w.t < t_end + 8 do
		w:frame(dt)
		t.ok(e.state ~= Records.REC or e.vis == 0, "hidden from then on")
	end

	t.eq(e.state, Records.CAND, "a candidate after the quiet second")
	-- The quiet second counts from the frame the fade ended in.
	t.near(w.t - t_end - gone + dt, 1, tol, "demoted after the quiet second")
	t.eq(st.n_demotions, 1)
end

test("a debuff on an enemy never hit keeps a record; its end leaves the bar in full for the window, then it fades once", function(t)
	for _, is_server in ipairs({ true, false }) do
		debuff_only(t, is_server)
	end
end)

-- A category off and on with the same debuff: the clear kept the signature, so the debuff found again
-- is no change. The clear empties the lane, and the bar stays in full for its open window. The poll
-- promotes the candidate through the active debuff alone, with no window, and the record is not demoted
-- while the debuff is active; a hit opens the window, which then stands.
test("an active indicator alone keeps a record, with no window, and holds off its demotion", function(t)
	local w = status_world(t, { draws_status = true, features = { show_dots = false } })
	local Records, st = w.Records, w.st
	local dt = 1 / 60
	local unit = w:spawn()

	w:add_buff(unit, "veteran_improved_tag_debuff", 1)
	w:run(0.3, dt)

	local e = w:entry(unit)

	t.eq(e.state, Records.REC)
	w.features.show_debuffs = false
	w:set("show_bar", true)
	w:run(0.2, dt)
	t.eq(e.status.n, 0, "the categories' clear")
	t.eq(e.status.sig_n, 1, "keeps the signature")
	t.eq(st.n_lane, 0)
	t.eq(e.had, false)
	t.eq(st.n_had, 0)
	t.eq(e.vis, 1, "in full: its window is open")
	t.eq(e.fade, -1)

	for _ = 1, 600 do
		if e.state == Records.CAND then
			break
		end

		w:frame(dt)
	end

	t.eq(e.state, Records.CAND)

	w.features.show_debuffs = true
	w:set("show_bar", true)
	w:frame(dt)
	until_due(t, w, unit, dt)
	w:frame(dt)
	t.eq(e.state, Records.REC, "the active debuff promoted it")
	t.eq(st.n_spromotions, 2)
	t.eq(st.n_swindows, 1, "no window")
	t.eq(e.window, -1)
	t.eq(e.vis, 1)
	w:run(5, dt)
	t.eq(e.state, Records.REC, "not demoted while the debuff is active")
	t.eq(e.quiet_t, 0)
	t.eq(st.n_demotions, 1)
	t.eq(st.n_gonly, 1)
	-- A hit: the record shows through the hit too, and its window stands while the debuff is active.
	w:hit(unit, 10)
	w:run(1, dt)
	t.eq(st.n_gonly, 0, "no longer through the debuff alone")
	t.eq(e.window, 5)
end)

-- A record with Focus Target found, whose window then stands at `left` s (-1: over). Returns the world, the
-- record, its unit and a function that ends the indicator as the categories' switch does, which opens no
-- window: it runs until the frame of the end.
local function record_with_window(t, is_server, left, dt, options)
	options = options or {}
	options.draws_status = true
	options.is_server = is_server
	options.features = options.features or {}
	options.features.show_dots = false

	local w = status_world(t, options)
	local unit = w:spawn()

	w:add_buff(unit, "veteran_improved_tag_debuff", 1)
	w:run(0.3, dt)

	local e = w:entry(unit)

	t.ok(e.state == w.Records.REC and e.g_act and e.window == 5, "found, its window open")
	e.window = left
	w:run(1, dt)
	t.eq(e.window, left, "the window stands while the indicator is active")
	t.eq(e.vis, 1)

	local function last_ends()
		w.features.show_debuffs = false
		w:set("show_bar", true)

		for _ = 1, 20 do
			w:frame(dt)

			if not e.had then
				return
			end
		end

		t.fail("the indicator never ended")
	end

	return w, e, unit, last_ends
end

test("after the last indicator's end the bar shows in full for what is left of the window, then fades once: gone after the rest and 0.35 s", function(t)
	for _, is_server in ipairs({ true, false }) do
		for _, dt in ipairs({ 1 / 30, 1 / 144 }) do
			for _, left in ipairs({ 5, 2, 0.35, 0.2, 0, -1 }) do
				local where = string.format("%s, %.4f s a frame, %.2f s left", is_server and "host" or "client", dt, left)
				local w, e, _, last_ends = record_with_window(t, is_server, left, dt)
				local windows = w.st.n_swindows

				last_ends()

				if left > dt then
					t.eq(e.vis, 1, where .. ": in full in the end's frame")
				else
					t.ok(e.vis < 1 and e.vis >= 1 - dt / 0.35 - 1e-9, where .. ": the fade begins in the end's frame, at " .. e.vis)
				end

				-- The end's frame counts too.
				local full, gone = watch_fade(t, w, e, dt, where)
				local rest = math.max(left, 0)

				if left > dt then
					t.near(full + dt, rest, dt + 1e-9, where .. ": in full")
				end

				t.near(gone + dt, rest + 0.35, 2 * dt + 1e-9, where .. ": gone")
				t.eq(w.st.n_swindows, windows, where .. ": the end opened no window")
				w:check_invariants(t, { after_update = true })
			end
		end
	end
end)

-- Everything that opens the window, during the fade-out: a host reads its health every frame; a client in
-- the frames after a report, and else every 0.1 s, so there a heal without one is seen up to that later.
test("a hit, a heal, a shield change or a new debuff during the fade-out shows the bar in full in the frame that sees it", function(t)
	local dt = 1 / 60

	for _, is_server in ipairs({ true, false }) do
		local w = status_world(t, { draws_status = true, is_server = is_server })
		local unit = w:spawn({ shield = { 100, 100 } })

		w:run(0.3, dt)
		w:hit(unit, 500)
		w:frame(dt)

		local e = w:entry(unit)

		for _, event in ipairs({ "hit", "hit without a report", "heal", "shield", "debuff" }) do
			local where = (is_server and "host, " or "client, ") .. event

			for _ = 1, 400 do
				if e.vis < 0.7 then
					break
				end

				w:frame(dt)
			end

			t.ok(e.vis > 0.6 and e.vis < 0.7 and e.window == -1, where .. ": fading")

			local damage, shield = e.damage, e.shield_frac

			if event == "hit" then
				w:hit(unit, 50)
			elseif event == "hit without a report" then
				w:hit(unit, 50, { no_report = true })
			elseif event == "heal" then
				w:heal(unit, 80)
			elseif event == "shield" then
				w:set_shield(unit, 40)
				w:report(unit)
			else
				w:add_buff(unit, "veteran_improved_tag_debuff", 1)
			end

			local vis, frames = e.vis, 0

			repeat
				w:frame(dt)
				frames = frames + 1

				local seen = e.damage ~= damage or e.shield_frac ~= shield or e.g_act

				t.ok(seen or e.vis < vis, where .. ": fading until it is seen")
				vis = e.vis
			until seen or frames == 20

			t.eq(e.vis, 1, where .. ": in full in the frame that sees it")
			t.ok(frames == 1 or frames * dt <= 0.1 + 2 * dt and (event == "debuff" or not is_server and event ~= "hit" and
				event ~= "shield"), where .. ": seen after " .. frames .. " frames")

			if event ~= "debuff" then
				t.near(e.window, 5 - dt, 1e-9, where .. ": a whole window")

				local full, gone = 0, false

				-- In full for the whole window, up to the next event.
				while not gone do
					w:frame(dt)
					full = full + dt
					gone = e.vis < 1
				end

				t.near(full, 5, 2 * dt, where .. ": in full for it")
			end
		end
	end
end)

-- The bar and every text off: the record shows its indicators alone.
test("a record that shows only its indicators never draws one below full strength, whatever ended before", function(t)
	local dt = 1 / 60

	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = status_world(t, { draws_status = true, draws_grid = true, is_server = is_server,
			features = { show_healthbar = false } })
		local unit = w:spawn()

		w:run(0.3, dt)

		local e = w:entry(unit)
		local drawn = 0

		local function run(seconds)
			for _ = 1, math.floor(seconds / dt + 0.5) do
				w:frame(dt)

				if e.g_n > 0 then
					drawn = drawn + 1
					t.eq(e.vis, 1, where .. ": an indicator in full")
					t.eq(w.st.n_want, 1, where .. ": drawn")
				end
			end
		end

		w:add_buff(unit, "veteran_improved_tag_debuff", 1)
		run(1)
		w:remove_buff(unit, "veteran_improved_tag_debuff", 1)
		run(0.2)
		t.ok(not e.g_act and e.vis == 1 and not e.bar_on, where .. ": in full after the end")
		t.eq(w.st.n_want, 0, where .. ": nothing to draw")

		-- Another one 0.2 s after the end, under the open window, then one during the fade-out.
		w:add_buff(unit, "bleed", 1)
		run(1)
		w:remove_buff(unit, "bleed", 1)
		w:run(0.15, dt)

		local full = watch_fade(t, w, e, dt, where)

		t.near(0.15 + full, 5, 0.1, where .. ": in full for the window")
		w:add_buff(unit, "veteran_improved_tag_debuff", 1)
		run(0.5)
		w:remove_buff(unit, "veteran_improved_tag_debuff", 1)
		w:run(5.3, dt)
		t.ok(e.vis > 0 and e.vis < 1, where .. ": fading")
		w:add_buff(unit, "bleed", 1)
		run(0.5)
		t.ok(e.g_act and drawn > 2.5 / dt, where .. ": indicators drawn in " .. drawn .. " frames")
	end
end)

test("forced visible: in full through the end of the last indicator and from the middle of a fade, then 1 s and one fade", function(t)
	local dt = 1 / 60

	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w, e, _, last_ends = record_with_window(t, is_server, -1, dt)

		last_ends()
		w:run(0.15, dt)
		t.ok(e.vis > 0.3 and e.vis < 0.7, where .. ": fading")
		w.dev.force_visible = true
		w:frame(dt)
		t.eq(e.vis, 1, where .. ": in full in the first forced frame")
		w.features.show_debuffs = true
		w:set("show_bar", true)
		w:run(0.5, dt)
		t.ok(e.g_act, where .. ": the indicator again")
		last_ends()

		for _ = 1, 480 do
			t.eq(e.vis, 1, where .. ": in full while forced")
			w:frame(dt)
		end

		w.dev.force_visible = false

		local full, gone = watch_fade(t, w, e, dt, where)

		t.near(full, 1, 2 * dt, where .. ": the second its window had left")
		t.near(gone, 1.35, 3 * dt, where .. ": then one fade")
	end
end)

test("a dying record shows in full until it goes: its last indicator's end, a kill during the fade-out", function(t)
	local dt = 1 / 60

	for _, is_server in ipairs({ true, false }) do
		for _, case in ipairs({ { 2, false, 2 }, { 0, true, 3 }, { 8, false, 8 }, { 0, false, 0 } }) do
			for _, ends in ipairs({ "before the kill", "in the kill's frame", "after the kill", "never" }) do
				local where = string.format("%s, post-kill %d, DPS report %s, the indicator's end %s", is_server and "host" or "client",
					case[1], tostring(case[2]), ends)
				local w, e, unit, last_ends = record_with_window(t, is_server, -1, dt,
					{ settings = { post_kill_display_duration = case[1], show_dps = case[2], dps_report_duration = 3 } })

				w:hit(unit, 100)
				w:frame(dt)
				e.window = -1

				if ends == "before the kill" then
					last_ends()
					w:run(0.1, dt)
					t.ok(e.vis > 0 and e.vis < 1, where .. ": fading")
				end

				w:kill(unit)

				if ends == "in the kill's frame" then
					w:remove_buff(unit, "veteran_improved_tag_debuff", 1)
				end

				local from, frames = w.t, 0

				while w:entry(unit) and w.t - from < 10 do
					w:frame(dt)

					if w:entry(unit) then
						frames = frames + 1
						t.ok(e.dying and e.vis == 1, where .. ": in full, " .. e.vis .. " after " .. w.t - from)
						w:check_invariants(t, { after_update = true })
					end

					if ends == "after the kill" and frames == 10 then
						w:remove_buff(unit, "veteran_improved_tag_debuff", 1)
					end
				end

				t.ok(frames >= 1, where .. ": it showed")
				t.near(w.t - from, case[3], 0.25, where .. ": gone")
			end
		end
	end
end)

-- A candidate killed with the bar, the numbers, the label and the DPS report off, while one of its
-- categories has an indicator enabled: the marker polls the corpse and shows it for the post-kill
-- time, so the candidate becomes a dying record (death_draws); with the indicators off it goes.
test("a candidate killed with only its indicators to show is kept for the post-kill time", function(t)
	for _, on in ipairs({ true, false }) do
		local w = status_world(t, {
			draws_status = true,
			settings = { post_kill_display_duration = 2, show_dps = false, show_damage_numbers = false,
				show_armour_type = false, bleed = on, skullcrusher = on, damage_taken = on, stagger = on },
			features = { show_healthbar = false },
		})
		local unit = w:spawn()

		w:run(0.3)
		w:kill(unit)
		w:frame()

		local e = w:entry(unit)

		if on then
			t.ok(e and e.state == w.Records.REC and e.dying, "kept as a dying record")
			w:add_buff(unit, "veteran_improved_tag_debuff", 1)
			w:run(0.3)
			t.eq(e.g_act, true, "the corpse is polled")
			w:run(2)
			t.eq(w:entry(unit), nil, "removed after the post-kill time")
		else
			t.eq(e, nil, "nothing to show: released")
		end
	end
end)

-- The warnings before effects end (#160) in a random fight's records, after a frame: a state's flag says whether
-- one is on, a drawn slot record has its effect's (so an effect with one is active), and a state kept for an
-- entry's next life has none. Returns how many slots' icons pulse.
local function check_warnings(t, w)
	local Status, count = w.st.Status, 0

	for _, e in pairs(w.st.by_unit) do
		local status, grid = e.status, e.grid

		if status then
			local any = false

			for i = 1, Status.COUNT do
				any = any or status.warn[i] ~= false
			end

			t.eq(status.warned, any, "a state's flag for its warnings")

			for j = 1, grid and grid.n or 0 do
				local s = grid.slots[j]

				t.eq(s.warn, status.warn[s.e], "a slot record's warning, " .. Status.IDS[s.e])
				count = count + (s.warn and 1 or 0)
			end
		end
	end

	for i = 1, w.st.n_pool do
		local spare = w.st.pool[i].spare

		for k = 1, spare and Status.COUNT or 0 do
			t.eq(spare.warn[k], false, "a spare state's warning")
		end

		t.ok(not spare or spare.warned == false, "a spare state's flag")
	end

	return count
end

-- Random spawns, hits, heals, shield changes, deaths, deletions, HUD rebuilds, setting changes
-- and reloads, with damage numbers on; the container invariants after every frame (numbered
-- candidates and the numbers' pool included), every candidate visited within 0.25 s and every host
-- record read every frame. The world's extensions fail the test on a health read after
-- HEALTH_ALIVE was cleared, and on any read of a removed extension.
-- With `status`, the DoT and debuff indicators are polled too (R3), every enemy has a buff
-- extension, and the fight also adds and removes buffs, switches the categories per breed, a kind,
-- the label and the warning before effects end, turns full debug on and off, and on a client takes a
-- unit's buff extension away before its death; the indicators keep records visible (draws_status); R3's
-- invariants (records_world's check_status, G9 among them, and check_warnings) hold after every frame,
-- and no removed buff extension is read. Returns how many pulsing icons its frames had together.
local BUFF_NAMES = { "bleed", "flamer_assault", "rending_debuff", "increase_damage_received_while_staggered",
	"psyker_force_staff_quick_attack_debuff", "veteran_improved_tag_debuff", "warp_fire", "neurotoxin_interval_buff",
	"ogryn_staggering_damage_taken_increase" }

local function property_run(t, seed, dt, is_server, status)
	local w = world(t, { settings = settings({ show_damage_numbers = true, bleed = status, brittleness_indicator = status, skullcrusher = status, empyric_shock = status, damage_taken = status, burn = status,
		warpfire = status, toxin = status, melee_damage_taken = status, show_armour_type = status,
		expiry_warning = status, expiry_warning_seconds = 4 }),
		features = { show_damage_numbers = true, show_dots = status, show_debuffs = status, show_info_label = status },
		is_server = is_server, draws_numbers = true, polls_status = status, draws_status = status, buffs = status })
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

	local seen = { promotions = 0, demotions = 0, numbered = 0, deaths = 0, rebuilds = 0, reloads = 0 }

	if status then
		seen.states, seen.ticks, seen.repacks, seen.buffs, seen.extensions_removed = 0, 0, 0, 0, 0
		seen.poll_promotions, seen.poll_windows, seen.status_only = 0, 0, 0
	end

	local pulsing = 0

	local function count_status()
		if status then
			seen.states = seen.states + w.st.n_states
			seen.ticks = seen.ticks + w.st.n_sticks
			seen.repacks = seen.repacks + w.st.n_repacks
			seen.poll_promotions = seen.poll_promotions + w.st.n_spromotions
			seen.poll_windows = seen.poll_windows + w.st.n_swindows
		end
	end
	local next_op = 0
	local rebuilt, reloaded = false, false
	local enable_at

	-- 30 s of fight, ten events per second whatever the frame rate; about half of them change
	-- something. A HUD rebuild at 10 s and a reload at 20 s for sure; from 14 to 20 s and in the
	-- last 8 s only spawns come, so records go back to the candidates, those with damage numbers as
	-- numbered candidates (6.35 s after their last hit), and the reload lets go of those left.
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

				if (w.t >= 14 and w.t < 20 or w.t >= 22) and op > 24 then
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
			w:set("show_damage_numbers", random(4) ~= 1)
		elseif op == 109 then
			-- A reload: a new records state from a fresh load of the file.
			seen.promotions = seen.promotions + w.st.n_promotions
			seen.demotions = seen.demotions + w.st.n_demotions
			seen.numbered = seen.numbered + w.st.n_numbered
			count_status()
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
		elseif status and op >= 111 and op <= 140 then
			local unit = pick()

			if unit and w:buff_ext(unit) then
				w:add_buff(unit, BUFF_NAMES[random(#BUFF_NAMES)], random(4))
				seen.buffs = seen.buffs + 1
			end
		elseif status and op >= 141 and op <= 150 then
			local unit = pick()

			if unit and w:buff_ext(unit) then
				w:remove_buff(unit, BUFF_NAMES[random(#BUFF_NAMES)], random(3))
			end
		elseif status and op == 151 then
			w.features.show_dots = not w.features.show_dots
			w:set("show_bar", true)
		elseif status and op == 152 then
			w.features.show_debuffs = not w.features.show_debuffs
			w:set("show_bar", true)
		elseif status and op == 153 then
			w:set("bleed", random(2) == 1)
		elseif status and op == 154 then
			w:set("show_armour_type", random(2) == 1)
		elseif status and op == 155 then
			w.env.mod._psykhanium_full_debug_display = random(3) == 1
			w:set("show_bar", true)
		elseif status and op >= 156 and op <= 160 and not is_server then
			local unit = pick()

			if unit and w:buff_ext(unit) then
				w:remove_buff_extension(unit)
				seen.extensions_removed = seen.extensions_removed + 1
			end
		end

		-- The healthbars' width goes through the slider's steps, whatever the fight does.
		if step % 40 == 0 then
			-- Now and then the enemies have a width of their own, and lose it again.
			w.features.width_percent = step % 200 == 80 and 50 + step % 101 or step % 200 ~= 160 and w.features.width_percent
			w:set("healthbar_width_scale", 45 + 5 * (step / 40 % 21 + 1))
		end

		-- The warning before effects end goes off for a while now and then, and through its slider's values.
		if status and step % 150 == 0 then
			w:set("expiry_warning", step % 600 ~= 0)
			w:set("expiry_warning_seconds", 2 + step / 150 % 3)
		end

		w:frame(dt)

		local live = w:check_invariants(t, { after_update = true })
		local st = w.st

		if status then
			if st.n_gonly > 0 then
				seen.status_only = seen.status_only + 1
			end

			pulsing = pulsing + check_warnings(t, w)
		end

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
	seen.numbered = seen.numbered + w.st.n_numbered
	count_status()

	if status and is_server then
		seen.extensions_removed = nil
	end

	for name, count in pairs(seen) do
		t.ok(count > 0, "the run had " .. name)
	end

	return pulsing
end

-- R2's fields of an entry: what the texts add, with the client's hit colours.
local TEXT_FIELDS = {
	breed = true, damage0 = true, ni = true, hit_ws = true, hit_crit = true, hit_t = true, nums_on = true,
	num_head = true, n_num = true, num_next = true, label = true, label_zoned = true, zone = true, trev = true,
	dps_text = true,
}

-- The reads an event on the entry may make with every text off: trigger_damage's numbers flag and
-- label zone flag, on_report's colours on a client and label zone flag on the host, promote's list
-- index and settings revision (and the numbers count of refresh_text when that is stale), and the
-- numbers count and list index of demote, release and the post-kill hide.
local EVENT_READS = { nums_on = true, label_zoned = true, hit_t = true, hit_crit = true, ni = true, trev = true,
	n_num = true }

for _, is_server in ipairs({ true, false }) do
	local where = is_server and "host" or "client"

	test("with every text off, no frame without an event on an entry reads its text fields (" .. where .. ")", function(t)
		local w = world(t, {
			is_server = is_server,
			draws_numbers = true,
			settings = settings({ show_dps = false, show_damage_numbers = false, show_armour_type = false }),
		})
		local others = {}

		for i = 1, 6 do
			others[i] = w:spawn()
		end

		local unit = w:spawn()

		w:frame()

		-- The entry's fields move into a shadow table behind a metatable that counts the reads of R2's.
		local e = w:entry(unit)
		local shadow, reads = {}, {}

		for k, v in pairs(e) do
			shadow[k] = v
		end

		for k in pairs(shadow) do
			e[k] = nil
		end

		setmetatable(e, {
			__index = function(_, key)
				if TEXT_FIELDS[key] then
					reads[#reads + 1] = key
				end

				return shadow[key]
			end,
			__newindex = function(_, key, value)
				shadow[key] = value
			end,
		})

		-- 1,000 frames: quiet frames as a candidate (the sweep reads it), hits on it every 10 s and on
		-- the others, 0-damage reports, a heal, its window, fade and demotion, and finally its death.
		local events, quiet, demoted = 0, 0, false

		for frame = 1, 1000 do
			local touched = false

			if frame % 600 == 50 then
				w:hit(unit, 50)
				touched = true
			elseif frame % 600 == 60 then
				w:report(unit, { damage = 0 })
				touched = true
			elseif frame % 600 == 70 then
				w:heal(unit, 20, { no_report = true })
			elseif frame == 990 then
				w:kill(unit)
				touched = true
			end

			if frame % 7 == 0 then
				w:hit(others[frame % 6 + 1], 10)
			end

			local before = { state = shadow.state, damage = shadow.damage, dying = shadow.dying, gen = shadow.gen }

			for i = #reads, 1, -1 do
				reads[i] = nil
			end

			w:frame()

			local event = touched or shadow.state ~= before.state or shadow.damage ~= before.damage or
				shadow.dying ~= before.dying or shadow.gen ~= before.gen

			demoted = demoted or before.state == w.Records.REC and shadow.state == w.Records.CAND

			if event then
				events = events + 1

				for i = 1, #reads do
					t.ok(EVENT_READS[reads[i]], where .. ", frame " .. frame .. ": an event read " .. reads[i])
				end
			else
				quiet = quiet + 1
				t.eq(#reads, 0, where .. ", frame " .. frame .. ": a frame without an event read " .. tostring(reads[1]))
			end
		end

		t.ok(events >= 8 and quiet > 900, events .. " frames with an event, " .. quiet .. " without")
		t.ok(demoted, "the entry went back to the candidates")
		t.eq(shadow.n_num, 0)
	end)
end

-- R3's fields of an entry, and the reads an event may make of them with every indicator off: the
-- spawn's birth check and the revision step's (combo; status and bi), the post-kill hide's (status,
-- had) and a release's (li, bi, had, g_n, grid, status).
local R3_FIELDS = { status = true, spare = true, grid = true, g_n = true, g_act = true, had = true, combo = true,
	g_row = true, li = true, bi = true }
local R3_EVENT_READS = { combo = true, status = true, bi = true, li = true, had = true, g_n = true, grid = true }

for _, case in ipairs({ { true, true }, { false, true }, { true, false }, { false, false } }) do
	local is_server, bar = case[1], case[2]
	-- With the bar off, the entry's damage numbers keep it visible, so the records pass reaches the
	-- grid's term of what the draw has to see.
	local where = (is_server and "host" or "client") .. (bar and "" or ", bar off, numbers")

	test("with the indicators polled but every one off, no frame without an event reads R3's fields (" ..
		where .. ")", function(t)
		local w = world(t, {
			is_server = is_server,
			polls_status = true,
			draws_status = true,
			draws_grid = true,
			draws_numbers = not bar,
			buffs = true,
			features = { show_dots = true, show_debuffs = true, show_healthbar = bar },
			settings = settings({ show_dps = false }),
		})
		local others = {}

		for i = 1, 6 do
			others[i] = w:spawn()
		end

		local unit = w:spawn()

		w:add_buff(unit, "bleed", 2)
		w:frame()

		local e = w:entry(unit)
		local shadow, reads = {}, {}

		for k, v in pairs(e) do
			shadow[k] = v
		end

		for k in pairs(shadow) do
			e[k] = nil
		end

		setmetatable(e, {
			__index = function(_, key)
				if R3_FIELDS[key] then
					reads[#reads + 1] = key
				end

				return shadow[key]
			end,
			__newindex = function(_, key, value)
				shadow[key] = value
			end,
		})

		-- Hits on it and on the others, a revision now and then, its window, fade, demotion and death.
		local events, quiet = 0, 0

		for frame = 1, 1000 do
			local touched = false

			if frame % 600 == 50 then
				w:hit(unit, 50)
				touched = true
			elseif frame % 300 == 100 then
				w:set("show_bar", true)
				touched = true
			elseif frame == 990 then
				w:kill(unit)
				touched = true
			end

			if frame % 7 == 0 then
				w:hit(others[frame % 6 + 1], 10)
			end

			local before = { state = shadow.state, damage = shadow.damage, dying = shadow.dying, gen = shadow.gen }

			for i = #reads, 1, -1 do
				reads[i] = nil
			end

			w:frame()

			local event = touched or shadow.state ~= before.state or shadow.damage ~= before.damage or
				shadow.dying ~= before.dying or shadow.gen ~= before.gen

			if event then
				events = events + 1

				for i = 1, #reads do
					t.ok(R3_EVENT_READS[reads[i]], where .. ", frame " .. frame .. ": an event read " .. reads[i])
				end
			else
				quiet = quiet + 1
				t.eq(#reads, 0, where .. ", frame " .. frame .. ": a frame without an event read " .. tostring(reads[1]))
			end
		end

		t.ok(events >= 8 and quiet > 900, events .. " frames with an event, " .. quiet .. " without")
		t.eq(w.st.n_states + w.st.n_lane, 0, "nothing of R3 made")
	end)
end

test("property: the containers stay consistent through a random fight (host, 30 and 144 fps)", function(t)
	property_run(t, 17, 1 / 30, true)
	property_run(t, 23, 1 / 144, true)
end)

test("property: the containers stay consistent through a random fight (client, 30 and 144 fps)", function(t)
	property_run(t, 31, 1 / 30, false)
	property_run(t, 37, 1 / 144, false)
end)

test("property: R3's states, poll lane and slots stay consistent through a random fight with buffs", function(t)
	local host = property_run(t, 41, 1 / 30, true, true) + property_run(t, 43, 1 / 144, true, true)
	local client = property_run(t, 47, 1 / 60, false, true) + property_run(t, 53, 1 / 144, false, true)

	t.ok(host > 100 and client > 30, string.format("pulsing icons: %d on the host, %d on a client", host, client))
end)

return tests
