-- The hits that restart a client's Time (s) (HealthbarsRenewals.lua, the timer model of
-- HealthbarsStatus.lua, the ring poll of HealthbarsRecords.lua and the boss bars of HealthbarsCore.lua).
-- The scripted checks and their planted defects are in support/renewal_checks.lua; here: those, a
-- burn from its first hit to its end value by value, a client beside its server with reports of their
-- own latency, jitter and losses, against the reference model (support/timer_reference.lua), and the
-- cost. And the same hits for the warning before an effect's end (#160), which needs no Time (s).

local function support(t, name)
	return dofile(t.root .. "tests/Healthbars/support/" .. name .. ".lua")
end

-- A full collection also shrinks the Lua stack, and a deeper call chain grows it again by a KB or so,
-- once. That is no allocation per frame or report, so the stack is grown again before measuring.
local function grow_stack(depth)
	local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8

	if depth > 0 then
		grow_stack(depth - 1)
	end

	return a + b + c + d + e + f + g + h
end

return {
	{ "which hits renew what, the countdown from a hit, a window's end, the hot join, the soonest source, who needs reports",
		function(t)
		t.eq(support(t, "renewal_checks").engine(t), nil)
	end },

	{ "each source's hits: profile, flag, attack type, damage, shield, stacks, and the attacker's talent, charges, shell or blessing",
		function(t)
		t.eq(support(t, "renewal_checks").rules(t), nil)
	end },

	{ "a Veteran's shot or swing counts on the first enemy it hits, if the one before had the same first: by the reports' order and times alone",
		function(t)
		t.eq(support(t, "renewal_checks").order(t), nil)
	end },

	{ "a blessing's weapon is read once and only for a hit that fits, by the slot in hand, its maximum by tier, a missing part applies nothing",
		function(t)
		t.eq(support(t, "renewal_checks").blessings(t), nil)
	end },

	{ "an error of the game's own functions ends the questions about attackers with one log line; every other rule goes on",
		function(t)
		t.eq(support(t, "renewal_checks").errors(t), nil)
	end },

	{ "each effect's text from a hit, the hold, two flamers, the wait after a removal, the effect again, a reused state, the hot join",
		function(t)
		t.eq(support(t, "renewal_checks").drains(t), nil)
	end },

	{ "the ring poll notes each report for the enemy's entry and its boss bar, half-way since the last frame, and no unit outlives its HUD",
		function(t)
		t.eq(support(t, "renewal_checks").records(t), nil)
	end },

	{ "a hit restarts the countdown on a boss bar without a healthbar, also after the records let every unit go",
		function(t)
		t.need_game_source()
		t.eq(support(t, "renewal_checks").boss(t), nil)
	end },

	{ "every planted defect in the hits and what counts from them is caught", function(t)
		local Checks, Mutants = support(t, "renewal_checks"), support(t, "status_mutants")

		for _, mutant in ipairs(Checks.MUTANTS) do
			-- The boss bars run in the game's own element.
			if mutant.check ~= Checks.boss or t.Env.game_source() then
				local problem = mutant.check(t, Mutants.sources(t, mutant))

				t.ok(problem, "survived: " .. mutant.name)
				t.eq(problem:find("^error: ") ~= nil or problem:find(Checks.ERROR_LINE, 1, true) ~= nil, mutant.raises == true,
					mutant.name .. ": " .. problem)
			end
		end
	end },

	-- The Phosphor Blast Pistol on one enemy: hits at 0, 8 and 15 s, then none. The client is told of the
	-- stack at 0 s alone, and the server's burn ends at its first tick after 35 s.
	{ "a burn with three hits, from the first to the removal", function(t)
		local Fake, Checks = support(t, "fake_buff_extension"), support(t, "renewal_checks")
		local Engine, SETTINGS = support(t, "status_engine"), support(t, "timed_registry").SETTINGS
		local templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates
		local DT = 1 / 60
		local STEPS = { [0] = "~21", [5] = "~16", [7.8] = "~13", [8.2] = "~21", [14.8] = "~14", [15.2] = "~21",
			[20.2] = "~16", [25.2] = "~11", [34.2] = "~2", [35.2] = "~1", [35.4] = "~1" }

		for _, case in ipairs({ "heard", "the last report lost" }) do
			local lost = case ~= "heard"
			local engine = Engine.new(t, { settings = SETTINGS })
			local pair = Fake.pair({ templates = templates, latency = 0.05 })
			local st = engine:state()
			local entry = engine.index.phosphor_burn
			local ended, unknown_from, checked = nil, nil, 0

			pair.on_report = function(report, t_)
				engine:note(st, report, t_)
			end

			for frame = 0, 36.5 / DT do
				local now = frame * DT

				for _, hit in ipairs({ 0, 8, 15 }) do
					if math.abs(now - hit) < DT / 2 then
						-- The blast on every one, the shot's damage too but for a shield at 8 s.
						pair:add("phosphor_burn", now)
						pair:report(Checks.BLAST, now, 0, "damaged", lost and hit == 15)

						if hit ~= 8 then
							pair:report(Checks.SHOT, now, 90, "damaged", lost and hit == 15)
						end
					end
				end

				pair:update(now, DT)
				engine:at(now, pair.client)

				if frame % 6 == 5 then
					engine:poll(st, pair.client)

					-- `now` is up to 0.05 s past the tenth asked for, the message's latency.
					local text = engine:present(st, "phosphor_burn").text
					local at = STEPS[math.floor(now * 10 + 0.01) / 10]

					if at and (not lost or now < 15) then
						t.eq(text, at, case .. ": at " .. now)
						checked = checked + 1
					end

					if lost and now > 15.2 and now < 27.9 then
						t.eq(text, "~" .. math.ceil(8.05 + 20 + 0.55 - now), case .. ": counts on from 8 s, at " .. now)
						checked = checked + 1
					elseif st.time[entry] == true and not unknown_from then
						unknown_from = now
					end

					if not ended and st.n == 0 and now > 1 then
						ended = now
					end
				end
			end

			t.ok(checked >= (lost and 100 or 10), case .. ": values checked: " .. checked)
			t.ok(ended and ended > 35 and ended < 35.75, case .. ": ended at " .. tostring(ended))

			-- Without the last report the countdown ends 7 s early: ~1 for 0.95 s, then unknown.
			if lost then
				t.ok(unknown_from and unknown_from > 28.9 and unknown_from < 29.4, "unknown from " .. tostring(unknown_from))
			else
				t.eq(unknown_from, nil, "never unknown")
			end
		end
	end },

	-- The pistol again, with Phosphor Burn in Icon only, its default: no timer is shown, and the setting Warn before
	-- effects end alone has the client count from the hits (#160). Hits at 0, 19 and 30 s, 50 ms on their way; a stack
	-- goes with the first tick after its 20 s, for a client within 20.55 s. So the icon warns from 18.6 s until the
	-- second hit is heard at 19.05 s, not in the third's place, and from 48.6 s to the end. Without the third hit's
	-- report from 37.6 s on, until the removal that does not come leaves the time unknown at 40 s.
	{ "the warning before a burn's end counts from the hits a client sees, without Time (s), and a host's from its buff (#160)",
		function(t)
		local Fake, Checks = support(t, "fake_buff_extension"), support(t, "renewal_checks")
		local Engine, Mutants = support(t, "status_engine"), support(t, "status_mutants")
		local templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates
		local DT = 1 / 60
		-- Frames.
		local HITS = { [0] = true, [19 * 60] = true, [30 * 60] = true }

		for _, case in ipairs({ { "heard", false, { { 18.6, 19.05 }, { 48.6, 50.6 } } },
			{ "the last report lost", true, { { 18.6, 19.05 }, { 37.6, 40 } } } }) do
			local where = case[1]
			local pair = Fake.pair({ templates = templates, latency = 0.05 })
			local sides = {}

			for _, peer in ipairs({ "client", "host" }) do
				local engine = Engine.new(t, { settings = { expiry_warning = true } })

				engine:refresh()
				t.eq(engine:present(engine:state(), "phosphor_burn").text, "", "Icon only")
				sides[peer] = { engine = engine, st = engine:state(), on = false, times = {} }
			end

			local client, host = sides.client, sides.host

			pair.on_report = function(report, t_)
				t.eq(client.engine.Status.report_time(false), t_, where .. ": the client reads the hits")
				t.eq(host.engine.Status.report_time(true), nil, where .. ": a host does not")
				client.engine:note(client.st, report, t_)
			end

			for frame = 0, 52 * 60 do
				local now = frame * DT

				client.engine.env.t, host.engine.env.t = now, now

				if HITS[frame] then
					pair:add("phosphor_burn", now)
					pair:report(Checks.BLAST, now, 0, "damaged", case[2] and frame == 30 * 60)
				end

				pair:update(now, DT)

				if frame % 6 == 0 then
					for peer, side in pairs(sides) do
						Mutants.warn_step(side.engine, side.st, peer == "host" and pair.server or pair.client)

						if side.st.warned ~= side.on then
							side.on = side.st.warned
							side.times[#side.times + 1] = now
						end
					end
				end
			end

			-- Each change within a poll, a frame and, at the end, the ticks' drift.
			local function check(peer, expected)
				local times = sides[peer].times

				t.eq(#times, 2 * #expected, where .. ", " .. peer .. ": changes at " .. table.concat(times, ", "))

				for k = 1, #times do
					t.near(times[k], expected[math.ceil(k / 2)][2 - k % 2], k == #times and 0.65 or 0.15,
						where .. ", " .. peer .. ": change " .. k)
				end
			end

			check("client", case[3])
			-- A host knows each renewal: 2 s before the tick at 20.35 s, and before the first one after 50 s, by when
			-- they have drifted.
			check("host", { { 18.4, 19 }, { 48.3, 50.4 } })
		end
	end },

	-- The same through the records: the ring poll reads the hits, the enemy's poll makes the warning, and its slot has
	-- it, though no text changes. Phosphor Burn in Icon only and 3 stacks of Skullcrusher as stacks, their defaults.
	{ "a client's hit ends the warning on the healthbar, through the ring poll, the enemy's poll and its slot; the setting turned off ends one too (#160)",
		function(t)
		local Checks, World = support(t, "renewal_checks"), support(t, "records_world")
		local w = World.new(t, { logic = "stand_in", is_server = false, buffs = true, polls_status = true, draws_status = true,
			draws_grid = true, features = { show_dots = true, show_debuffs = true },
			settings = { phosphor_burn = true, skullcrusher = true, expiry_warning = true } })
		local Status = w.st.Status
		local unit = w:spawn({ buff_options = { expire = false, is_server = false } })
		local start, index = w.t, {}

		for i = 1, Status.COUNT do
			index[Status.IDS[i]] = i
		end

		-- Runs to `seconds` after the start and checks since when each of the two warns there (false: it does not; a
		-- poll and a frame at most after the time given), in the state and in its slot.
		local function at(seconds, burn, skullcrusher)
			w:run(start + seconds - w.t)

			local e = w:entry(unit)
			local where = "at " .. seconds .. " s"
			local slots = 0

			for id, since in pairs({ phosphor_burn = burn, skullcrusher = skullcrusher }) do
				local i = index[id]
				local warn = e.status.warn[i]

				if since then
					t.near(warn, start + since + 0.06, 0.07, where .. ": " .. id .. " since")
				else
					t.eq(warn, false, where .. ": " .. id)
				end

				for j = 1, e.g_n do
					if e.grid.slots[j].e == i then
						slots = slots + 1
						t.eq(e.grid.slots[j].warn, warn, where .. ": the slot of " .. id)
					end
				end
			end

			t.eq(slots, 2, where .. ": slots")
			t.eq(e.status.warned, burn ~= false or skullcrusher ~= false, where .. ": st.warned")
		end

		w:add_buff(unit, "phosphor_burn")
		w:report(unit, { profile = Checks.BLAST })
		w:run(15)
		w:add_buff(unit, "increase_damage_received_while_staggered", 3)
		at(17.9, false, false)
		-- Skullcrusher's 5 s end at 20 s, Phosphor Burn's within 20.55 s.
		at(18.3, false, 18)
		at(18.9, 18.55, 18)
		w:report(unit, { profile = Checks.BLAST })
		at(19.1, false, 18)
		w:add_buff(unit, "increase_damage_received_while_staggered")
		at(19.3, false, false)
		-- 18.9 and 20.55 s, less 2; then the setting off and on.
		w:remove_buff(unit, "increase_damage_received_while_staggered", 4)
		w:add_buff(unit, "increase_damage_received_while_staggered", 3)
		at(22.6, false, 22.3)
		w:set("expiry_warning", false)
		at(22.8, false, false)
		w:set("expiry_warning", true)
		at(23, false, 22.8)
		w:add_buff(unit, "increase_damage_received_while_staggered")
		at(23.2, false, false)
	end },

	{ "a noted report allocates nothing, a profile the game no longer has turns its row off with one log line", function(t)
		local Checks = support(t, "renewal_checks")
		local Engine, SETTINGS = support(t, "status_engine"), support(t, "timed_registry").SETTINGS
		local engine = Engine.new(t, { settings = SETTINGS })
		local st, note = engine:state(), engine.Renewals.note
		local entries = {}

		for i, profile in ipairs({ Checks.TICK, Checks.SHOT, Checks.BLAST, "light_combatsword" }) do
			entries[i] = { damage_profile = engine.damage_profiles[profile], damage = 10, attack_result = "damaged" }
			note(st, entries[i], 1)
		end

		-- A profile the mod has no rule for, and none at all.
		note(st, { damage = 10, attack_result = "damaged" }, 2)

		-- Hits whose attacker is asked for a talent, charges and a shell, at 12 stacks of Burn; then a special
		-- rule, an elite and the weapon in hand: with two matching blessings, with one, with none, with one whose
		-- sources are a list; then the talents at a swing, a shot, a push and an electrocution, and at 16 stacks of
		-- Burn the Ogryn's stance. Each at a time of its own, as a source renewed at that time asks no more.
		local SLOT = engine.Renewals.SLOT
		local BURN, SPECIAL = SLOT.flamer_assault, SLOT.shotgun_special_rending_debuff
		local two, one = Engine.wielding(Engine.item("skull", "rend", "other")), Engine.wielding(Engine.item("warp_sword"))
		local none, elite = Engine.wielding(Engine.item("unrelated")), { enemy = true, elite = true }
		local listed, talents = Engine.wielding(Engine.item("rend_listed")), Engine.wielding(Engine.item("unrelated"))

		two.rules = { cryptic_arc_grenade_gives_brittleness = true, dauntless_buff_drone_brittleness = true }
		listed.buffs = { melee_power_bonus_on_bless = 1 }
		talents.talents = { veteran_consecutive_hits_apply_rending = 1, ogryn_pushing_applies_brittleness = 1,
			cryptic_electrocution_applies_brittleness = 1 }
		talents.rules, talents.buffs = { ogryn_ranged_stance_fire_shots = true }, { ogryn_ranged_stance_fire_shots = 1 }

		local ASKED = { { "light_combatsword", "melee" }, { "maul_2h_light_tank", "melee" }, { "shotgun_p4_m2", "ranged" },
			{ "frag_grenade", "explosion" }, { "force_staff_ball", "ranged" }, { "default_flamer_assault", "ranged" },
			{ "default_companion_servo_skull_lasgun_killshot", "ranged" }, { "light_combatsword", "melee", two },
			{ "light_combatsword", "melee", one }, { "light_combatsword", "melee", none }, { "bleeding", "buff", two },
			{ "bleeding", "buff", none }, { "arc_grenade_chain_jump_damage", "explosion", two },
			{ "dauntless_buff_drone", "buff", two }, { "light_combatsword", "melee", listed },
			{ "light_combatsword", "melee", talents }, { "default_lasgun_killshot", "ranged", talents },
			{ "default_meltagun_secondary", "ranged", talents }, { "ogryn_push", "push", talents }, { "arc_rifle_arc_chain_lightning_link_damage", "arc", talents },
			{ "powermaul_p3_heavy_tank", "melee", talents }, { "ogryn_thumper_p1_m2_default", "explosion", talents } }
		local attacker = { talents = { dauntless_passive_burn_on_melee_hit = 1, ogryn_explosions_burn = 1,
			psyker_force_staff_quick_attack_bonus = 1 }, components = { slot_primary = { num_special_charges = 40 },
			weapon_action = { special_active_at_start = true } },
			companions = { { buffs = { cryptic_servo_skull_temporary_buff = 1 } } } }

		st.seen_n[BURN] = 12
		st.seen_n[SLOT.increase_damage_received_while_staggered], st.seen_n[SLOT.rending_debuff] = 8, 16
		st.seen_n[SLOT.warp_fire] = 12

		for i, hit in ipairs(ASKED) do
			entries[4 + i] = { damage_profile = engine.damage_profiles[hit[1]], damage = 10, attack_result = "damaged",
				attack_type = hit[2], attacking_unit = hit[3] or attacker, attacked_unit = elite, is_critical_strike = true,
				hit_weakspot = true }
			note(st, entries[4 + i], 1 + i)
		end

		for slot = 1, engine.Renewals.SLOTS do
			t.eq(st.hits[slot] ~= false, slot <= 2 or slot == BURN or slot == SPECIAL or
				slot == SLOT.psyker_force_staff_quick_attack_debuff or slot == SLOT.warp_fire or slot == SLOT.rending_debuff or
				slot == SLOT.increase_damage_received_while_staggered, "slot " .. slot)
		end

		local function reports(from, to)
			for i = from, to do
				st.seen_n[BURN] = i % 200 < 100 and 12 or 16
				engine.Status.report_time(false)
				note(st, entries[i % #entries + 1], i)
				-- An enemy without a state.
				note(false, entries[i % #entries + 1], i)
			end
		end

		-- Every item and extension once.
		reports(100, 299)
		collectgarbage("collect")
		collectgarbage("stop")
		grow_stack(200)

		local before = collectgarbage("count")

		reports(300, 2299)

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "KB allocated by 2,000 reports")
		t.eq(st.hits[SLOT.rending_debuff] > 2200 and st.hits[BURN] > 2200, true, "renewed to the end")
		t.eq(#engine.logs, 0, "no error of an attacker's")

		-- Without the backblast's profile, any with the staffs' flag, one of the weapons' own hits and one that
		-- is none of theirs: the shot still counts, one line for each names what is off.
		local fewer, GONE = {}, { [Checks.BLAST] = true, powermaul_explosion = true, push_test = true }

		for name, profile in pairs(engine.damage_profiles) do
			if not GONE[name] and not profile.force_staff_primary then
				fewer[name] = profile
			end
		end

		local gone = Engine.new(t, { settings = SETTINGS, damage_profiles = fewer })
		local gone_st = gone:state()

		t.eq(#gone.logs, 0, "nothing looked up before the first report")
		gone:note(gone_st, { profile = Checks.BLAST, damage = 0 }, 1)
		gone:note(gone_st, { profile = Checks.SHOT, damage = 10 }, 2)
		t.eq(gone_st.hits[1] == 2 and gone_st.hits[2] == 2, true, "the shot counts")
		table.sort(gone.logs)
		t.same(gone.logs, { "Healthbars: the game has no damage profile default_warpfire_assault_burst; Time (s) does " ..
			"not see its hits renew warp_fire",
			"Healthbars: the game has no damage profile " .. Checks.BLAST .. "; Time (s) does not see its hits renew " ..
				"phosphor_burn",
			"Healthbars: the game has no damage profile powermaul_explosion; Time (s) does not take its hits for the " ..
				"weapon's in hand",
			"Healthbars: the game has no damage profile push_test; Time (s) takes its hits for the weapon's in hand",
			"Healthbars: the game has no damage profile with force_staff_primary; Time (s) does not see its hits renew " ..
				"psyker_force_staff_quick_attack_debuff" })
	end },

	{ "1,000 frames of the ring poll allocate nothing: a client that counts from hits for Time (s) or for a warning, one without either, a host",
		function(t)
		local Checks, World = support(t, "renewal_checks"), support(t, "records_world")
		local TIME = { phosphor_burn = true, phosphor_burn_display = "time" }

		local WARN = { phosphor_burn = true, expiry_warning = true }

		-- { what, a host, its settings, whether the hits are noted }.
		for _, case in ipairs({ { "a client", false, TIME, true }, { "no Time (s)", false, { phosphor_burn = true }, false },
			{ "a host", true, TIME, false }, { "a client's warning", false, WARN, true }, { "a host's warning", true, WARN, false } }) do
			local w = World.new(t, { logic = "stand_in", is_server = case[2], buffs = true, polls_status = true,
				features = { show_dots = true, show_debuffs = true }, settings = case[3] })
			local Renewals = select(3, w.template.get_status())
			local options = { { profile = Checks.BLAST, attacker = "player" },
				{ profile = Checks.SHOT, damage = 0, attacker = "player" }, { profile = Checks.TICK, attacker = "player" } }
			local units = {}

			for i = 1, 20 do
				units[i] = w:spawn({ buff_options = { expire = false, is_server = case[2] } })
				w:add_buff(units[i], "phosphor_burn")
			end

			Renewals.BOSS_STATES[units[1]] = w.template.get_status().new_state(nil, 0)

			local function frames(count)
				for frame = 1, count do
					for i = 1, 4 do
						w:report(units[(frame * 7 + i * 13) % 20 + 1], options[(frame + i) % 3 + 1])
					end

					w:frame(1 / 144)
				end
			end

			-- The burns once through their 20 s, so every second's text is made, then renewed.
			frames(3000)

			for i = 1, 20 do
				w:add_buff(units[i], "phosphor_burn")
			end

			collectgarbage("collect")
			collectgarbage("stop")
			grow_stack(200)
			frames(20)

			local before, reports = collectgarbage("count"), w.st.n_reports

			frames(1000)

			local after = collectgarbage("count")

			collectgarbage("restart")
			t.eq(w.st.n_reports - reports, 4000, case[1] .. ": reports read")
			t.eq(w:entry(units[1]).status.hits[1] ~= false, case[4], case[1] .. ": hits noted")
			t.eq(after - before, 0, case[1] .. ": KB allocated")
		end
	end },
}
