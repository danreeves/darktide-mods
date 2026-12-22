-- The hits that restart a client's Time (s) (HealthbarsRenewals.lua): scripted checks and the planted
-- defects they must catch. A check runs the mod with `sources` (Env.new's: text that runs instead of a
-- mod file; nil: the real files) and returns nil or the first problem; an error is a problem too.
-- Values worked out by hand.
--   Checks.engine   the rules, the countdown from a hit and a client's window entries, on the engine
--                   alone (support/status_engine.lua)
--   Checks.records  the ring poll: which reports go where, dated when (support/records_world.lua)
--   Checks.boss     the boss bars' states in the core file (support/boss_world.lua; game source)
-- Checks.MUTANTS: { name, check, path, edits } as support/status_mutants.lua's; test_renewals.lua runs
-- them.

local Checks = {}

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local SHOT, BLAST, TICK = "phosphor_pistol_m1_m1_dmg", "phosphor_pistol_backblast_explosion", "phosphor_burning"

Checks.SHOT, Checks.BLAST, Checks.TICK = SHOT, BLAST, TICK

-- Runs fn(expect), expect(what, actual, expected): numbers within 1e-9.
local function checked(fn)
	local problem

	local function expect(what, actual, expected)
		local same = actual == expected or type(actual) == "number" and type(expected) == "number" and
			math.abs(actual - expected) < 1e-9

		if not same and not problem then
			problem = string.format("%s: expected %s, got %s", what, tostring(expected), tostring(actual))
		end
	end

	local ok, err = pcall(fn, expect)

	return problem or not ok and "error: " .. tostring(err) or nil
end

function Checks.engine(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local SETTINGS = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua").SETTINGS

	return checked(function(expect)
		local engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		local Status = engine.Status
		-- A client's copies stay when they run out, until the server's removal.
		local fake, st = engine:fake({ expire = false, is_server = false }), engine:state()
		local burn, brittleness = engine.index.phosphor_burn, engine.index.brittleness

		-- An entry's time after a poll; false while it is not active, too.
		local function time_of(state, i)
			for k = 1, state.n do
				if state.list[k] == i then
					return state.time[i]
				end
			end

			return false
		end

		-- The times at `now`, after a poll.
		local function times(now, burn_time, brittleness_time, what)
			engine:at(now, fake)
			engine:poll(st, fake)
			expect(what .. " at " .. now .. ": Phosphor Burn", time_of(st, burn), burn_time)
			expect(what .. " at " .. now .. ": Brittleness", time_of(st, brittleness), brittleness_time)
		end

		local function hit(profile, damage, result, now)
			engine:note(st, { profile = profile, damage = damage, result = result }, now)
		end

		-- 20 s each; the burn needs its tick too, 0.55 s.
		fake:add("phosphor_burn", 10)
		fake:add("phosphor_rending_debuff", 10)
		times(15, -15.55, -15, "from the copies' own start")
		expect("the burn's text", engine:present(st, "phosphor_burn").text, "~16")
		expect("the debuff's text", engine:present(st, "brittleness").text, "~15")
		hit(SHOT, 0, "shield_blocked", 15)
		hit(SHOT, 60, "shield_absorbed", 15)
		hit(SHOT, 0, "damaged", 15)
		hit(TICK, 60, "damaged", 15)
		hit("light_combatsword", 60, "damaged", 15)
		times(16, -14.55, -14, "a shield, no damage, a burn's tick, another weapon")
		hit(BLAST, 0, "damaged", 16)
		times(17, -19.55, -13, "a backblast alone")
		hit(SHOT, 60, "damaged", 17)
		times(18, -19.55, -19, "a shot")
		hit(BLAST, 0, "shield_blocked", 18)
		times(18, -20.55, -19, "a backblast on a shield")

		-- Run out: the burn at its last tick for 10 polls, the debuff for 0.6 s after its end at 37 s;
		-- then unknown, until the next hit.
		times(37.9, -0.65, true, "the debuff 0.9 s over")
		times(37.5, -1.05, -0.001, "the debuff 0.5 s over")
		expect("the debuff's text, about to end", engine:present(st, "brittleness").text, "~1")

		for k = 1, 10 do
			times(38 + k / 10, -0.55, true, "the burn's tail, poll " .. k)
		end

		times(39.1, true, true, "the burn's tail, poll 11")
		hit(SHOT, 60, "damaged", 39.5)
		times(40.5, -19.55, -19, "hit again")

		-- A copy that started after the hit counts from its own start; a hit on it from the hit. The
		-- duration is the copy's own, here 5 s longer.
		fake:clear()
		engine:poll(st, fake)
		fake:add("phosphor_burn", 50)
		fake:add("phosphor_rending_debuff", 50)
		times(51, -19.55, -19, "a new copy after the hit")
		fake:instance("phosphor_burn")._template_data.extra_duration = 5
		fake:instance("phosphor_rending_debuff")._template_data.extra_duration = 5
		hit(SHOT, 60, "damaged", 52)
		times(53, -24.55, -24, "25 s from the hit")

		-- Another enemy's state from the same table.
		Status.reset_state(st, engine.BREEDS.executor, 0)
		times(54, -21.55, -21, "a reused state")

		-- A hot join: unknown until a hit, then from the hit. Another source of Brittleness that ends
		-- first is only an estimate then, as nobody knows how long the joined one lasts.
		fake:clear()
		engine:poll(st, fake)
		Status.set_join_anchor(59.5)
		fake:add("phosphor_burn", 60)
		fake:add("phosphor_rending_debuff", 60)
		times(63, true, true, "from a join")
		hit(SHOT, 60, "damaged", 63)
		times(64, -19.55, -19, "hit after the join")
		fake:add("rending_debuff", 64, 4)
		times(65, -18.55, -4, "a shorter source beside a joined one")
		Status.set_join_anchor(false)

		-- Brittleness's soonest source: exact while it ends before the least the phosphor one lasts (its
		-- copy's own 20 s), else an estimate; unknown when an unknown one may end first.
		fake:clear()
		engine:poll(st, fake)
		fake:add("phosphor_rending_debuff", 70)
		fake:add("rending_debuff", 85, 4)
		times(86, false, 4, "4 s before a least of 4 s")
		hit(SHOT, 60, "damaged", 86)
		times(86.5, false, 3.5, "3.5 s before a least of 3.5 s, renewed")
		fake:add("rending_debuff", 87, 1)
		times(88, false, -4, "4 s, a least of 2 s")
		fake:add("rending_debuff_medium", 86, 1)
		times(88, false, true, "4 s, an unknown one of at least 3 s")
		fake:add("rending_debuff", 83.5, 1)
		times(88, false, 0.5, "0.5 s, before the least of both")
		fake:clear()
		engine:poll(st, fake)
		fake:add("phosphor_rending_debuff", 100)
		fake:add("rending_debuff_medium", 119, 1)
		times(119.5, false, -0.5, "an estimate that ends before an unknown one's least")

		-- The most ordinary end: one shot and no renewal, so the hits held (at 86 s) are older than the
		-- copy, and its window counts from its own start. About to end for 0.6 s, then unknown.
		fake:clear()
		engine:poll(st, fake)
		fake:add("phosphor_rending_debuff", 130)
		times(149, false, -1, "one shot")
		times(150.5, false, -0.001, "one shot, 0.5 s over")
		expect("one shot's text, about to end", engine:present(st, "brittleness").text, "~1")
		times(150.7, false, true, "one shot, 0.7 s over")

		-- A joined enemy hit before its buffs arrived: they count from that hit, to the same end.
		fake:clear()
		Status.reset_state(st, engine.BREEDS.executor, 0)
		Status.set_join_anchor(159.5)
		hit(SHOT, 60, "damaged", 159.8)
		fake:add("phosphor_burn", 160)
		fake:add("phosphor_rending_debuff", 160)
		times(161, -19.35, -18.8, "joined, hit before the copies came")
		times(180.3, -0.55, -0.001, "joined, 0.5 s over")
		times(180.5, -0.55, true, "joined, 0.7 s over")
		Status.set_join_anchor(false)

		-- Without _start_time nobody knows whether a hit is this copy's: it counts from its own progress.
		fake:clear()
		engine:poll(st, fake)
		hit(SHOT, 60, "damaged", 185)
		fake:add("phosphor_burn", 190)
		fake:add("phosphor_rending_debuff", 190)
		fake:instance("phosphor_burn")._start_time = nil
		fake:instance("phosphor_rending_debuff")._start_time = nil
		times(191, -19.55, -19, "no start, an earlier hit")

		-- Who needs the reports: a client while a timer counts from hits.
		engine.env.t = 200
		expect("a client", Status.report_time(false), 200)
		expect("a host", Status.report_time(true), nil)
		Status.set_peer("client")
		expect("a host by a client's rules", Status.report_time(true), 200)
		Status.set_peer("host")
		expect("a client by a host's rules", Status.report_time(false), nil)
		Status.set_peer(nil)
		engine:set("phosphor_burn_display", "icon_only")
		engine:refresh()
		expect("Brittleness alone in Time (s)", Status.report_time(false), 200)
		engine:set("brittleness_indicator_display", "icon_text")
		engine:refresh()
		expect("no timer with hits shown", Status.report_time(false), nil)
		engine:set("phosphor_burn_display", "time")
		engine:set("phosphor_burn", false)
		engine:refresh()
		expect("its indicator off", Status.report_time(false), nil)

		-- Sources that hold several stacks, given a slot: Burn (0.5 s a stack, its silent point 1) and
		-- Skullcrusher (8).
		engine = Engine.new(t, { sources = sources, settings = SETTINGS,
			renewals = { SLOT = { flamer_assault = 1, increase_damage_received_while_staggered = 2 }, SLOTS = 2 } })
		fake, st = engine:fake({ expire = false, is_server = false }), engine:state()

		local skullcrusher = engine.index.skullcrusher

		burn = engine.index.burn

		local function stacks(now, burn_time, skull_time, what)
			engine:at(now, fake)
			engine:poll(st, fake)
			expect(what .. " at " .. now .. ": Burn", time_of(st, burn), burn_time)
			expect(what .. " at " .. now .. ": Skullcrusher", time_of(st, skullcrusher), skull_time)
		end

		fake:add("flamer_assault", 10, 12)
		fake:add("increase_damage_received_while_staggered", 10, 8)
		stacks(11, -9, -4, "at their silent points")
		st.hits[1], st.hits[2] = 12, 12
		stacks(13, -9, -4, "renewed by a hit")

		-- Burn's 12 stacks still need 6 s, however long its window is over; one stack less, 5.5 s.
		for k = 1, 30 do
			stacks(18 + k / 10, -6, true, "12 stacks hold, poll " .. k)
		end

		fake:instance("flamer_assault").__d.stacks = 11
		stacks(21.1, -5.5, true, "11 stacks")

		-- Below the silent point a renewal is a stack gained: its hit moves nothing.
		fake:clear()
		engine:poll(st, fake)
		fake:add("increase_damage_received_while_staggered", 30, 7)
		st.hits[2] = 31
		stacks(32, false, 3, "7 stacks, exact")

		-- But not after a join, when the 7 stacks may have been renewed at any time before: from the hit
		-- then, as an estimate.
		fake:clear()
		engine:poll(st, fake)
		engine.Status.set_join_anchor(39.5)
		fake:add("increase_damage_received_while_staggered", 40, 7)
		stacks(41, false, true, "7 stacks from a join")
		st.hits[2] = 41
		stacks(42, false, -4, "7 joined stacks, hit")

		-- Two estimated sources of Brittleness beside an exact one: the one that may end first decides,
		-- also when it comes first in the registry.
		engine = Engine.new(t, { sources = sources, settings = SETTINGS,
			renewals = { SLOT = { rending_debuff = 1, phosphor_rending_debuff = 2 }, SLOTS = 2 } })
		fake, st = engine:fake({ expire = false, is_server = false }), engine:state()
		fake:add("rending_debuff", 50, 16)
		fake:add("phosphor_rending_debuff", 50)
		fake:add("rending_burn_debuff", 52, 1)
		st.hits[1] = 52.5
		engine:at(52.5, fake)
		engine:poll(st, fake)
		expect("4.5 s, leasts of 2.5 and 17.5 s", time_of(st, engine.index.brittleness), -4.5)
	end)
end

function Checks.records(t, sources)
	local World = dofile(t.root .. "tests/Healthbars/support/records_world.lua")
	local DT = 1 / 60

	local function world(is_server, settings)
		local w = World.new(t, { logic = "stand_in", is_server = is_server, buffs = true, polls_status = true,
			sources = sources, features = { show_dots = true, show_debuffs = true }, settings = settings or
				{ phosphor_burn = true, phosphor_burn_display = "time" } })

		-- The gameplay clock is not the main one the HUD updates with.
		w.env:set_gameplay_clock({ offset = 1000 })

		return w
	end

	local function spawn(w, unit)
		return w:spawn({ unit = unit, buff_options = { expire = false, is_server = w.is_server } })
	end

	return checked(function(expect)
		local w = world(false)
		local Status, _, Renewals = w.template.get_status()
		local unit = spawn(w)

		w:frames(3)

		local st = w:entry(unit).status

		-- A report is dated in gameplay time, half a frame before the frame that reads it.
		w:report(unit, { profile = BLAST })
		w:frame()
		expect("a backblast", st.hits[1], 1000 + w.t - DT / 2)
		expect("the pistol's Brittleness", st.hits[2], false)
		w:report(unit, { profile = SHOT, damage = 50 })
		w:report(unit, { profile = TICK, damage = 5 })
		w:report(unit, { damage = 5 })
		w:report(nil, { profile = SHOT, damage = 50 })
		w:frame()
		expect("a shot, among others", st.hits[1], 1000 + w.t - DT / 2)
		expect("its Brittleness", st.hits[2], 1000 + w.t - DT / 2)

		-- It restarts the countdown.
		w:buff_ext(unit):add("phosphor_burn", 1000 + w.t)
		w:run(8)
		w:report(unit, { profile = BLAST })
		w:run(0.2)

		local time = st.time[4]

		expect("Phosphor Burn's entry", Status.IDS[4], "phosphor_burn")
		expect("restarted", type(time) == "number" and time < -20.2 and time > -20.55, true)

		-- The HUD hidden for 3 s: the reports came at some time in them.
		w:report(unit, { profile = BLAST })
		w.t = w.t + 3
		w:frame()
		expect("a report from a pause", st.hits[1], 1000 + w.t - (3 + DT) / 2)

		-- More reports than a frame reads are skipped, and so is a hit among them; the next one counts.
		local before = st.hits[1]

		for _ = 1, 299 do
			w:report("enemy_other", { damage = 5 })
		end

		w:report(unit, { profile = BLAST })
		w:frame()
		expect("300 reports in a frame: skipped", w.st.n_ring_skips, 1)
		expect("300 reports in a frame: the hit", st.hits[1], before)
		w:report(unit, { profile = BLAST })
		w:frame()
		expect("the next hit", st.hits[1], 1000 + w.t - DT / 2)

		-- The ring lapped: the 52 newest of 2,100 are read.
		for _ = 1, 2099 do
			w:report("enemy_other", { damage = 5 })
		end

		w:report(unit, { profile = BLAST })
		w:frame()
		expect("a lapped ring", st.hits[1], 1000 + w.t - DT / 2)

		-- A boss bar's state, without and beside an entry of the enemy.
		local alone, beside = Status.new_state(nil, 0), Status.new_state(nil, 0)

		Renewals.BOSS_STATES.boss, Renewals.BOSS_STATES[unit] = alone, beside
		w:report("boss", { profile = BLAST })
		w:frame()
		expect("a boss without an entry", alone.hits[1], 1000 + w.t - DT / 2)
		expect("no other enemy's", beside.hits[1], false)
		w:report(unit, { profile = SHOT, damage = 50 })
		w:frame()
		expect("a boss with an entry: its bar", beside.hits[2], 1000 + w.t - DT / 2)
		expect("a boss with an entry: its entry", st.hits[2], 1000 + w.t - DT / 2)

		-- The enemy tracked anew: its state, reused or new, has no hit of the last one.
		w.Records.drop(w.st, unit)
		spawn(w, unit)
		w:frames(2)
		st = w:entry(unit).status
		expect("tracked anew", st.hits[1] or st.hits[2], false)

		-- A new report manager (another game session) is read from its write index on.
		w:report(unit, { profile = BLAST })
		w.attack_report = { _ring_buffer = w.ring, _write_index = w.attack_report._write_index }
		w:frame()
		w:frame()
		expect("another session's reports", st.hits[1], false)

		-- The HUD destroyed, a spectator's boss bar polled without one, and a HUD again: no unit of
		-- before is left, and no hit.
		w:report(unit, { profile = BLAST })
		w:frame()
		w:detach()
		expect("no unit kept by a wipe", next(Renewals.BOSS_STATES), nil)
		Renewals.BOSS_STATES.boss = alone
		w:attach()
		expect("no unit kept by a bind", next(Renewals.BOSS_STATES), nil)
		spawn(w, unit)
		w:frames(2)
		expect("no hit kept by a new HUD", w:entry(unit).status.hits[1], false)

		-- Before a new HUD's first frame no pause is known: a report read in it is dated at that frame.
		w:detach()
		w:attach()
		Renewals.BOSS_STATES.boss = alone
		w:report("boss", { profile = BLAST })
		w:frame()
		expect("a report in a new HUD's first frame", alone.hits[1], 1000 + w.t)

		-- A host and a client without such a timer read no profile.
		for _, case in ipairs({ { "a host", true }, { "no Time (s)", false, { phosphor_burn = true } } }) do
			local plain = world(case[2], case[3])
			local other = spawn(plain)
			local PlainStatus, _, PlainRenewals = plain.template.get_status()
			local note, calls = PlainRenewals.note, 0

			PlainRenewals.note = function(...)
				calls = calls + 1

				return note(...)
			end

			plain:frames(2)
			plain:report(other, { profile = BLAST })
			plain:frame()
			expect(case[1] .. ": reports noted", calls, 0)
			expect(case[1] .. ": reports read", plain.st.n_reports, 1)

			-- A host shown by a client's rules (the harness).
			if case[2] then
				PlainStatus.set_peer("client")
				plain:report(other, { profile = BLAST })
				plain:frame()
				expect("a host by a client's rules", plain:entry(other).status.hits[1], 1000 + plain.t - DT / 2)
			end
		end
	end)
end

function Checks.boss(t, sources)
	local BossWorld = dofile(t.root .. "tests/Healthbars/support/boss_world.lua")

	return checked(function(expect)
		local world = BossWorld.new(t, { sources = sources, settings = { phosphor_burn = true,
			phosphor_burn_display = "time" } })
		local _, _, Renewals = world:status()
		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local entry = { damage_profile = world.G.require("scripts/settings/damage/damage_profile_templates")[BLAST],
			damage = 0, attack_result = "damaged" }

		local function text()
			local content = world:indicator(world:mapping()[1].group).content

			for slot = 1, 16 do
				if content["boss_status_icon_" .. slot] == world.mod.textures.phosphor_burn then
					return content["boss_status_stacks_" .. slot]
				end
			end

			return nil
		end

		fake._is_server = false
		fake:add("phosphor_burn", world.now)
		world:start(unit)
		world:frames(60 * 8)
		expect("the boss's burn", text(), "~13")

		-- The records let every unit go (a bind while the boss HUD stays): the next poll enters it again.
		Renewals.reset()
		world:frames(12)

		local state = Renewals.BOSS_STATES[unit]

		expect("the boss's state is entered", state ~= nil, true)
		Renewals.note(state, entry, world.now)
		world:frames(12)
		expect("the hit restarts the boss bar's countdown", text(), "~21")

		-- The encounter starts again, so the unit gets another target with a state of its own: the hits go
		-- to that one.
		world:finish(unit)
		world:start(unit)
		world:frames(12)
		expect("another target counts from the copy's start", text(), "~13")
		expect("another target's state", Renewals.BOSS_STATES[unit] ~= state, true)
		Renewals.note(Renewals.BOSS_STATES[unit], entry, world.now)
		world:frames(12)
		expect("a hit on another target", text(), "~21")
	end)
end

-- Planted defects -------------------------------------------------------------------------------------

local RENEWALS, STATUS = MOD_DIR .. "HealthbarsRenewals.lua", MOD_DIR .. "HealthbarsStatus.lua"
local RECORDS, CORE = MOD_DIR .. "HealthbarsRecords.lua", MOD_DIR .. "HealthbarsCore.lua"

Checks.MUTANTS = {
	{ name = "the backblast needs damage", check = Checks.engine, path = RENEWALS,
		edits = { { "phosphor_pistol_backblast_explosion = ANY_HIT", "phosphor_pistol_backblast_explosion = DAMAGING_HIT" } } },
	{ name = "a shot on a shield renews", check = Checks.engine, path = RENEWALS,
		edits = { { "entry.attack_result == \"damaged\" and (entry.damage or 0) > 0", "(entry.damage or 0) > 0" } } },
	{ name = "a shot without damage renews", check = Checks.engine, path = RENEWALS,
		edits = { { "entry.attack_result == \"damaged\" and (entry.damage or 0) > 0", "entry.attack_result == \"damaged\"" } } },
	{ name = "the backblast renews the pistol's Brittleness", check = Checks.engine, path = RENEWALS,
		edits = { { "{ \"phosphor_rending_debuff\", { phosphor_pistol_m1_m1_dmg = DAMAGING_HIT } }",
			"{ \"phosphor_rending_debuff\", { phosphor_pistol_m1_m1_dmg = DAMAGING_HIT, " ..
				"phosphor_pistol_backblast_explosion = ANY_HIT } }" } } },
	{ name = "a burn's tick renews it", check = Checks.engine, path = RENEWALS,
		edits = { { "\t\tphosphor_pistol_backblast_explosion = ANY_HIT,\n",
			"\t\tphosphor_pistol_backblast_explosion = ANY_HIT,\n\t\tphosphor_burning = ANY_HIT,\n" } } },
	{ name = "reset keeps the units", check = Checks.records, path = RENEWALS,
		edits = { { "\ttable_clear(BOSS_STATES)\n", "" } } },

	{ name = "a hit is not read", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\thit = st.hits[slot]\n", "\t\t\t\thit = false\n" } } },
	{ name = "a hit counts although the copy started later", check = Checks.engine, path = STATUS,
		edits = { { "if now and (joined or start and hit > start) then", "if now then" } } },
	{ name = "a hit counts below the silent point", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\tif slot and (silent or joined) then\n", "\t\t\tif slot then\n" } } },
	{ name = "the template's duration instead of the copy's own", check = Checks.engine, path = STATUS,
		edits = { { "window = hit + duration - now", "window = hit + S_DURATION[s] - now" } } },
	{ name = "a joined copy stays unknown after a hit", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tif not hit then\n\t\t\t\t\tS_Q[s], S_FLOOR[s] = 3, 0\n",
			"\t\t\t\tif true then\n\t\t\t\t\tS_Q[s], S_FLOOR[s] = 3, 0\n" } } },
	{ name = "a joined copy is counted from its arrival", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tif not hit then\n\t\t\t\t\tS_Q[s], S_FLOOR[s] = 3, 0\n",
			"\t\t\t\tif false then\n\t\t\t\t\tS_Q[s], S_FLOOR[s] = 3, 0\n" } } },
	{ name = "a joined copy is said to last its own window", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tleast = 0\n", "" } } },
	{ name = "a window at its silent point stays unknown", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\t\telseif slot then\n", "\t\t\t\t\telseif false then\n" } } },
	{ name = "an estimated window without its ~", check = Checks.engine, path = STATUS,
		edits = { { "S_Q[s], S_LEFT[s], S_FLOOR[s] = 2, window, least", "S_Q[s], S_LEFT[s], S_FLOOR[s] = 1, window, least" } } },
	{ name = "a drain at its silent point stays unknown", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\telseif silent and not slot then\n", "\t\t\telseif silent then\n" } } },
	{ name = "one stack run out holds its last tick", check = Checks.engine, path = STATUS,
		edits = { { "S_STALLS[s] = not S_SLOT[s] or cap == 1", "S_STALLS[s] = not S_SLOT[s]" } } },
	{ name = "several stacks stall instead of holding", check = Checks.engine, path = STATUS,
		edits = { { "S_STALLS[s] = not S_SLOT[s] or cap == 1", "S_STALLS[s] = true" } } },
	{ name = "a hit's window run out is about to end for good", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\t\tago = -window\n", "\t\t\t\t\tago = 0\n" } } },
	{ name = "a hit's window run out is unknown at once", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\t\tago = -window\n", "" } } },
	{ name = "an exact source hides that an estimated one may end first", check = Checks.engine, path = STATUS,
		edits = { { "best <= floor and best <= least then", "best <= floor then" } } },
	{ name = "an estimate hides that an unknown source may end first", check = Checks.engine, path = STATUS,
		edits = { { "\t\tif soonest ~= math_huge and soonest <= floor then\n", "\t\tif soonest ~= math_huge then\n" } } },
	{ name = "the soonest estimate leaves out the exact sources", check = Checks.engine, path = STATUS,
		edits = { { "\t\tif best < soonest then\n", "\t\tif false then\n" } } },
	{ name = "a reused state keeps its hits", check = Checks.engine, path = STATUS,
		edits = { { "\tfor slot = 1, TIMER.slots do\n", "\tfor slot = 1, 0 do\n" } } },
	{ name = "a host's reports are noted", check = Checks.engine, path = STATUS,
		edits = { { "(PEER or is_server and \"host\" or \"client\") == \"client\"", "PEER ~= \"host\"" } } },
	{ name = "the peer switch does not reach the reports", check = Checks.engine, path = STATUS,
		edits = { { "(PEER or is_server and \"host\" or \"client\") == \"client\"", "not is_server" } } },
	{ name = "the reports are noted without a timer", check = Checks.engine, path = STATUS,
		edits = { { "\t\tHITS_WANTED = false\n", "\t\tHITS_WANTED = true\n" } } },
	{ name = "the reports are noted for an indicator that is off", check = Checks.engine, path = STATUS,
		edits = { { "if want and S_SLOT[s] and ENABLED[i] then", "if want and S_SLOT[s] then" } } },
	{ name = "a hit counts for a copy without a start", check = Checks.engine, path = STATUS,
		edits = { { "if now and (joined or start and hit > start) then",
			"if now and (joined or not start or hit > start) then" } } },
	{ name = "a hit before a joined copy came is left out", check = Checks.engine, path = STATUS,
		edits = { { "if now and (joined or start and hit > start) then",
			"if now and start and hit > start then" } } },
	{ name = "a joined copy's hit is read only at its silent point", check = Checks.engine, path = STATUS,
		edits = { { "if slot and (silent or joined) then",
			"if slot and silent then" } } },
	{ name = "a joined copy hit below its silent point is exact", check = Checks.engine, path = STATUS,
		edits = { { "if not silent and not hit then",
			"if not silent then" } } },
	{ name = "a joined copy run out is timed from its arrival", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tif hit then\n\t\t\t\t\tago = -window\n",
			"\t\t\t\tif hit and not joined then\n\t\t\t\t\tago = -window\n" } } },
	{ name = "a window without a hit run out is unknown at once", check = Checks.engine, path = STATUS,
		edits = { { "elseif start and (slot or not silent) then",
			"elseif start and not silent then" } } },
	{ name = "the last estimated source's least instead of the smallest", check = Checks.engine, path = STATUS,
		edits = { { "if own < least then",
			"if true then" } } },

	{ name = "a hit is dated on the main clock", check = Checks.records, path = RECORDS,
		edits = { { "\t\t\thit_t = hit_t - (t - last_t) * 0.5\n", "\t\t\thit_t = t - (t - last_t) * 0.5\n" } } },
	{ name = "a report from a pause is dated at its end", check = Checks.records, path = RECORDS,
		edits = { { "\t\t\thit_t = hit_t - (t - last_t) * 0.5\n", "" } } },
	{ name = "a new HUD's first frame counts as a pause", check = Checks.records, path = RECORDS,
		edits = { { "if last_t >= 0 then\n\t\t\thit_t",
			"if true then\n\t\t\thit_t" } } },
	{ name = "the healthbars' states get no hits", check = Checks.records, path = RECORDS,
		edits = { { "\t\t\tif status then\n\t\t\t\tnote(status, entry, hit_t)\n\t\t\tend\n", "" } } },
	{ name = "a boss without a healthbar gets no hits", check = Checks.records, path = RECORDS,
		edits = { { "\t\tif note and unit then\n", "\t\tif note and e then\n" } } },
	{ name = "a boss bar gets no hits beside a healthbar", check = Checks.records, path = RECORDS,
		edits = { { "\t\t\tif boss then\n", "\t\t\tif boss and not status then\n" } } },
	{ name = "a bind keeps an earlier HUD's boss bars", check = Checks.records, path = RECORDS,
		edits = { { "\tst.Renewals.reset()\n\tbind_ring", "\tbind_ring" } } },
	{ name = "a wipe keeps the session's boss bars", check = Checks.records, path = RECORDS,
		edits = { { "\tst.Renewals.reset()\n\n\tst.bound = false\n", "\n\tst.bound = false\n" } } },

	{ name = "a boss bar's state is never entered", check = Checks.boss, path = CORE,
		edits = { { "\t\t\tBOSS_STATES[unit] = state\n", "" } } },
	{ name = "a unit keeps its first target's state", check = Checks.boss, path = CORE,
		edits = { { "BOSS_STATES[unit] = state\n",
			"BOSS_STATES[unit] = BOSS_STATES[unit] or state\n" } } },
	{ name = "a boss bar's state is entered once", check = Checks.boss, path = CORE,
		edits = { { "\t\t\tBOSS_STATES[unit] = state\n", "\t\t\tBOSS_STATES[unit] = state.polls == 1 and state or nil\n" } } },
}

return Checks
