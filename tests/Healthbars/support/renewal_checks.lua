-- The hits that restart a client's Time (s) (HealthbarsRenewals.lua): scripted checks and the planted
-- defects they must catch. A check runs the mod with `sources` (Env.new's: text that runs instead of a
-- mod file; nil: the real files) and returns nil or the first problem; an error is a problem too.
-- Values worked out by hand.
--   Checks.engine   the rules, the countdown from a hit and a client's window entries, on the engine
--                   alone (support/status_engine.lua)
--   Checks.rules    which hit renews which source, at which stacks, by whose attack
--   Checks.blessings  the weapon in the attacker's hand: read once, late, and let go
--   Checks.errors   an error of the game's own functions: one log line, the other rules go on
--   Checks.drains   each source's texts from a hit, and what a removal does to a drain's hits
--   Checks.records  the ring poll: which reports go where, dated when (support/records_world.lua)
--   Checks.boss     the boss bars' states in the core file (support/boss_world.lua; game source)
-- Checks.MUTANTS: { name, check, path, edits, raises } as support/status_mutants.lua's (raises: the
-- defect is an error, which ends the check or, in a question about an attacker, is a log line);
-- test_renewals.lua runs them. A defect listed again, also there, shows that another check catches it too.

local Checks = {}

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local SHOT, BLAST, TICK = "phosphor_pistol_m1_m1_dmg", "phosphor_pistol_backblast_explosion", "phosphor_burning"

Checks.SHOT, Checks.BLAST, Checks.TICK = SHOT, BLAST, TICK

-- The log line of an error in a question about an attacker, but for the error.
local ERROR_LINE = "Healthbars: Time (s) no longer sees the hits of talents and blessings renew an effect: "

Checks.ERROR_LINE = ERROR_LINE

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

		-- Run out: the burn at its last interval for 0.95 s after its end at 38 s, the debuff about to end for
		-- 0.6 s after its own at 37 s; then unknown, until the next hit.
		times(37.9, -0.65, true, "the debuff 0.9 s over")
		times(37.5, -1.05, -0.001, "the debuff 0.5 s over")
		expect("the debuff's text, about to end", engine:present(st, "brittleness").text, "~1")

		for k = 0, 9 do
			times(38 + k / 10, -0.55, true, "the burn over")
		end

		times(39, true, true, "the burn over for 1 s")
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

		-- The short DoTs, which need no hits, stay in Time (s).
		for _, setting in ipairs({ "phosphor_burn_display", "burn_display", "warpfire_display", "chordclaw_bleed_display",
			"toxin_display", "empyric_shock_display", "skullcrusher_display", "thunderstrike_display" }) do
			engine:set(setting, "icon_only")
		end

		engine:refresh()
		expect("Brittleness alone with hits in Time (s)", Status.report_time(false), 200)
		engine:set("brittleness_indicator_display", "icon_text")
		engine:refresh()
		expect("no timer with hits shown", Status.report_time(false), nil)

		-- Each of the others alone; no hit tells of a Toxin's renewal, so its Time (s) needs none.
		for _, case in ipairs({ { "burn_display", 200 }, { "warpfire_display", 200 }, { "chordclaw_bleed_display", 200 },
			{ "empyric_shock_display", 200 }, { "skullcrusher_display", 200 }, { "thunderstrike_display", 200 },
			{ "toxin_display", nil } }) do
			engine:set(case[1], "time")
			engine:refresh()
			expect(case[1] .. " alone in Time (s)", Status.report_time(false), case[2])
			engine:set(case[1], "icon_only")
		end

		engine:set("phosphor_burn_display", "time")
		engine:set("phosphor_burn", false)
		engine:refresh()
		expect("its indicator off", Status.report_time(false), nil)

		-- Sources that hold several stacks: Burn (0.5 s a stack, its silent point 1) and Skullcrusher (8).
		engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		fake, st = engine:fake({ expire = false, is_server = false }), engine:state()

		local SLOT, skullcrusher = engine.Renewals.SLOT, engine.index.skullcrusher
		local BURN, SKULL_BUFF, REND = SLOT.flamer_assault, SLOT.increase_damage_received_while_staggered,
			SLOT.rending_debuff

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
		st.hits[BURN], st.hits[SKULL_BUFF] = 12, 12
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
		st.hits[SKULL_BUFF] = 31
		stacks(32, false, 3, "7 stacks, exact")
		st.hits[SKULL_BUFF] = false
		stacks(35.5, false, 0.001, "7 stacks, 0.5 s over")
		expect("their text, about to end", engine:present(st, "skullcrusher").text, "1")
		stacks(35.7, false, true, "7 stacks, 0.7 s over")

		-- But not after a join, when the 7 stacks may have been renewed at any time before: from the hit
		-- then, as an estimate.
		fake:clear()
		engine:poll(st, fake)
		engine.Status.set_join_anchor(39.5)
		fake:add("increase_damage_received_while_staggered", 40, 7)
		stacks(41, false, true, "7 stacks from a join")
		st.hits[SKULL_BUFF] = 41
		stacks(42, false, -4, "7 joined stacks, hit")

		-- Two estimated sources of Brittleness beside an exact one: the one that may end first decides,
		-- also when it comes first in the registry.
		engine.Status.set_join_anchor(false)
		fake, st = engine:fake({ expire = false, is_server = false }), engine:state()
		fake:add("rending_debuff", 50, 16)
		fake:add("phosphor_rending_debuff", 50)
		fake:add("rending_burn_debuff", 52, 1)
		st.hits[REND] = 52.5
		engine:at(52.5, fake)
		engine:poll(st, fake)
		expect("4.5 s, leasts of 2.5 and 17.5 s", time_of(st, engine.index.brittleness), -4.5)

		local function stacks_of(now, name, n, value, what)
			local buff = fake:instance(name)

			buff.__d.stacks, buff._template_context.stack_count = n, n
			engine:at(now, fake)
			engine:poll(st, fake)
			expect(what .. " at " .. now, time_of(st, engine.index.brittleness), value)
		end

		-- A window's removals that come in two polls: with 14 of its 16 stacks left it is as over as with all.
		-- A hit of the last fight says nothing about a new copy that ran out.
		fake:clear()
		engine:poll(st, fake)
		fake:add("rending_debuff", 60, 16)
		stacks_of(62, "rending_debuff", 16, -3, "16 stacks")
		st.hits[REND] = 63
		stacks_of(67.9, "rending_debuff", 16, -0.1, "16 stacks, hit")
		stacks_of(68.1, "rending_debuff", 14, -0.001, "14 stacks left")
		stacks_of(68.5, "rending_debuff", 3, -0.001, "3 stacks left")
		stacks_of(68.7, "rending_debuff", 3, true, "3 stacks left for 0.7 s")
		fake:clear()
		engine:poll(st, fake)
		fake:add("rending_debuff", 70, 3)
		stacks_of(72, "rending_debuff", 3, 3, "3 stacks, a hit before them")
		stacks_of(75.7, "rending_debuff", 3, true, "3 stacks run out, a hit before them")

		-- The report of the last stack can be read after its message: the time stays exact to its end.
		fake:clear()
		engine:poll(st, fake)
		fake:add("saw_rending_debuff", 80, 3)
		st.hits[SLOT.saw_rending_debuff] = 80.02
		stacks_of(84.9, "saw_rending_debuff", 3, 0.1, "3 stacks of the saw")
		stacks_of(85.1, "saw_rending_debuff", 3, 0.001, "3 stacks of the saw, over")
	end)
end

-- Attackers (support/status_engine.lua): a player with one talent, one with a weapon in hand, nobody's
-- unit any more.
local function talented(name)
	return { talents = { [name] = 1 }, components = {} }
end

local ZEALOT, OGRYN = talented("dauntless_passive_burn_on_melee_hit"), talented("ogryn_explosions_burn")
local PSYKER = talented("psyker_force_staff_quick_attack_bonus")
local ENEMY, GONE = { enemy = true }, {}

local function armed(charges, shell)
	return { talents = {}, components = { slot_primary = { num_special_charges = charges },
		weapon_action = { special_active_at_start = shell } } }
end

-- A player with two companions, the first gone, the second with `buffs`.
local function led(buffs)
	return { talents = {}, components = {}, companions = { {}, { buffs = buffs } } }
end

-- A hit: its profile, attack type, damage, result and attacker, and what `more` adds (crit, weakspot, enemy).
local function report(profile, attack_type, damage, result, attacker, more)
	local hit = { profile = profile, type = attack_type, damage = damage or 60, result = result or "damaged",
		attacker = attacker }

	for key, value in pairs(more or {}) do
		hit[key] = value
	end

	return hit
end

local SKULL = "default_companion_servo_skull_lasgun_killshot"

-- Which hits renew which source: { template, hit, from, to, also }, at `from` to `to` of its stacks and at
-- one less and one more not (from = 1 or to = false: no such bound; from = false: never, tried at 1 to
-- 20). No hit counts for another source, but for `also`.
local RULES = {
	{ "phosphor_burn", report(SHOT, "ranged"), 1, false, "phosphor_rending_debuff" },
	{ "phosphor_burn", report(SHOT, "ranged", 60, "shield_absorbed"), false },
	{ "phosphor_burn", report(SHOT, "ranged", 0), false },
	{ "phosphor_burn", report(BLAST, "explosion", 0, "shield_blocked"), 1, false },
	{ "phosphor_burn", report(SHOT, "buff"), false },
	{ "phosphor_rending_debuff", report(SHOT, "ranged"), 1, false, "phosphor_burn" },
	{ "phosphor_rending_debuff", report(BLAST, "explosion", 0), false, nil, "phosphor_burn" },

	{ "flamer_assault", report("default_flamer_assault", "ranged", 0, "shield_blocked"), 8, 16 },
	{ "flamer_assault", report("default_flamer_assault_burst", "ranged"), 8, 16 },
	{ "flamer_assault", report("default_flamer_pistol_assault", "ranged"), 8, 16 },
	{ "flamer_assault", report("default_flamer_pistol_assault_double", "ranged"), 8, 16 },
	{ "flamer_assault", report("default_flamer_pistol_assault_burst", "ranged"), 8, 16 },
	{ "flamer_assault", report("default_flamer_pistol_assault_burst_double", "ranged"), 8, 16 },
	{ "flamer_assault", report("companion_servo_skull_flamer", "ranged"), 12, 12 },
	{ "flamer_assault", report(SKULL, "ranged", 60, nil, talented("cryptic_servo_skull_order")), 8, false },
	{ "flamer_assault", report(SKULL, "ranged", 0, "shield_blocked", led({ cryptic_servo_skull_temporary_buff = 1 })), 8,
		false },
	{ "flamer_assault", report("improved_companion_servo_skull_lasgun_killshot", "ranged", 60, nil,
		led({ cryptic_servo_skull_temporary_buff = 1 })), 8, false },
	{ "flamer_assault", report(SKULL, "ranged", 60, nil, led({ cryptic_servo_skull_tagging_buff = 1 })), false },
	{ "flamer_assault", report(SKULL, "ranged", 60, nil, talented("dauntless_passive_burn_on_melee_hit")), false },
	{ "flamer_assault", report(SKULL, "ranged", 60, nil, ENEMY), false },
	{ "flamer_assault", report(SKULL, "ranged", 60, nil, GONE), false },
	{ "flamer_assault", report(SKULL, "ranged"), false },
	{ "flamer_assault", report("default_flamer_assault", "buff"), false },
	{ "flamer_assault", report("shotgun_assault_burninating", "ranged", 0), 10, 10 },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, armed(40)), 12, 12 },
	{ "flamer_assault", report("maul_2h_light_pushfollow", "melee", 60, nil, armed(120)), 12, 12 },
	{ "flamer_assault", report("maul_2h_heavy_tank", "melee", 60, nil, armed(120)), 12, 12 },
	{ "flamer_assault", report("maul_2h_light_smiter", "melee", 60, nil, armed(120)), 12, 12 },
	{ "flamer_assault", report("maul_2h_heavy_smiter", "melee", 60, nil, armed(120)), 12, 12 },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, armed(39)), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, "shield_absorbed", armed(120)), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 0, nil, armed(120)), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, ENEMY), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, GONE), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, { talents = {}, components = {} }), false },
	{ "flamer_assault", report("maul_2h_light_tank", "melee"), false },
	{ "flamer_assault", report("maul_2h_p1_m1_special_shout", nil, 0), 12, 12 },
	{ "flamer_assault", report("light_combatsword", "melee", 60, "shield_absorbed", ZEALOT), 12, 12 },
	{ "flamer_assault", report("light_combatsword_p2_special", "melee", 60, nil, ZEALOT), 12, 12 },
	{ "flamer_assault", report("saw_light_linesman_ap", "melee", 60, nil, ZEALOT), 12, 12, "saw_rending_debuff" },
	{ "flamer_assault", report("maul_2h_light_tank", "melee", 60, nil, { talents = ZEALOT.talents, components = {
		slot_primary = { num_special_charges = 39 } } }), 12, 12 },
	{ "flamer_assault", report("light_combatsword", "push", 60, nil, ZEALOT), false },
	{ "flamer_assault", report("light_combatsword", "melee", 0, nil, ZEALOT), false },
	{ "flamer_assault", report("light_combatsword", "ranged", 60, nil, ZEALOT), false },
	{ "flamer_assault", report("light_combatsword", nil, 60, nil, ZEALOT), false },
	{ "flamer_assault", report("light_combatsword", "melee", 60, nil, OGRYN), false },
	{ "flamer_assault", report("light_combatsword", "melee", 60, nil, ENEMY), false },
	{ "flamer_assault", report("light_combatsword", "melee", 60, nil, GONE), false },
	{ "flamer_assault", report("light_combatsword", "melee"), false },
	{ "flamer_assault", report("saw_heavy_sticky_ap_rip", "melee", 60, nil, ZEALOT), false, nil, "saw_rending_debuff" },
	{ "flamer_assault", report("frag_grenade", "explosion", 60, nil, OGRYN), 8, false },
	{ "flamer_assault", report("frag_grenade", "explosion", 60, "shield_absorbed", OGRYN), 8, false },
	{ "flamer_assault", report("frag_grenade", "explosion", 0, nil, OGRYN), false },
	{ "flamer_assault", report("powermaul_explosion", "explosion", 60, nil, OGRYN), false },
	{ "flamer_assault", report("frag_grenade", "explosion", 60, nil, ZEALOT), false },

	{ "warp_fire", report("default_warpfire_assault", "ranged", 0, "shield_blocked"), 8, 16 },
	{ "warp_fire", report("default_warpfire_assault_burst", "ranged", 0), 8, 16 },
	{ "warp_fire", report("default_flamer_assault", "ranged"), false },

	{ "bleed_long", report("chordclaw_stab_bleed", "melee", 60, "shield_absorbed"), 1, false },
	{ "bleed_long", report("chordclaw_stab_bleed", "melee", 0), false },

	{ "psyker_force_staff_quick_attack_debuff", report("force_staff_ball", "ranged", 0, "shield_blocked", PSYKER), 1, false },
	{ "psyker_force_staff_quick_attack_debuff", report("default_warpfire_assault_burst", "ranged", 60, nil, PSYKER), 1,
		false },
	{ "psyker_force_staff_quick_attack_debuff", report("default_warpfire_assault", "ranged", 60, nil, PSYKER), false },
	{ "psyker_force_staff_quick_attack_debuff", report("force_staff_ball", "ranged", 60, nil, ZEALOT), false },
	{ "psyker_force_staff_quick_attack_debuff", report("force_staff_ball", "ranged", 60, nil, ENEMY), false },
	{ "psyker_force_staff_quick_attack_debuff", report("force_staff_ball", "ranged"), false },

	{ "saw_rending_debuff", report("saw_light_linesman_ap", "melee", 0), 1, false },
	{ "saw_rending_debuff", report("saw_light_smiter_ap", "melee"), 1, false },
	{ "saw_rending_debuff", report("saw_heavy_linesman_ap", "melee"), 1, false },
	{ "saw_rending_debuff", report("saw_heavy_sticky_ap", "melee"), 1, false },
	{ "saw_rending_debuff", report("saw_light_linesman_ap", "melee", 0, "shield_blocked"), false },
	{ "saw_rending_debuff", report("saw_light_linesman_ap", "melee", 60, "shield_absorbed"), false },
	{ "saw_rending_debuff", report("saw_heavy_sticky_ap_rip", "melee", 60, "shield_absorbed"), 1, false },
	{ "saw_rending_debuff", report("saw_heavy_sticky_ap_rip", "melee", 0), false },

	{ "rending_debuff_medium", report("light_combatsword_p2_special", "melee", 0, "shield_blocked"), 1, 1 },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged", 0, "shield_blocked", armed(0, true)), 1, false },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged", 60, nil, armed(0, false)), false },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged", 60, nil, ENEMY), false },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged", 60, nil, GONE), false },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged", 60, nil, { talents = {}, components = {} }), false },
	{ "shotgun_special_rending_debuff", report("shotgun_p4_m2", "ranged"), false },
}

-- The blessings' rows of RULES, and the three talents' Brittleness; E: support/status_engine.lua.
local function blessing_rules(E)
	local SKULL_BUFF, THUNDER_BUFF = "increase_damage_received_while_staggered", "increase_impact_received_while_staggered"
	local REND, REND_BURN, BURN, WARP = "rending_debuff", "rending_burn_debuff", "flamer_assault", "warp_fire"
	local rows = {}

	local function add(...)
		rows[#rows + 1] = { ... }
	end

	-- A player with a weapon of these blessings in hand.
	local function with(...)
		return E.wielding(E.item(...))
	end

	-- A hit with the weapon in hand, or not, renews `source` from `from` stacks on.
	local function counts(source, from, attacker, profile, attack_type, damage, more, also)
		add(source, report(profile, attack_type, damage, nil, attacker, more), from, false, also)
	end

	local function never(source, attacker, profile, attack_type, damage, more, also)
		add(source, report(profile, attack_type, damage, nil, attacker, more), false, nil, also)
	end

	-- Skullcrusher and Thunderstrike: every melee hit, push and wave of the weapon, whatever the damage.
	for _, case in ipairs({ { "skull", SKULL_BUFF, THUNDER_BUFF }, { "thunder", THUNDER_BUFF, SKULL_BUFF } }) do
		local name, source, other = case[1], case[2], case[3]
		local player = with(name)

		counts(source, 8, player, "light_combatsword", "melee")
		add(source, report("light_combatsword", "melee", 0, "shield_blocked", player), 8, false)
		counts(source, 8, player, "light_combatsword", "push", 0)
		counts(source, 8, player, "powermaul_explosion", "explosion", 0)
		counts(source, 8, player, "powermaul_shield_block_special", nil, 0)
		counts(source, 8, player, "powermaul_p3_pushfollow_special", "shout", 0)
		counts(source, 8, with("other", name), "light_combatsword", "melee")
		counts(source, 8, with({ name, 1 }), "light_combatsword", "melee")
		counts(source, 8, E.wielding(E.item(name), "slot_secondary", E.item()), "light_combatsword", "melee")
		never(other, player, "light_combatsword", "melee")
		never(source, player, "light_combatsword", "ranged")
		never(source, player, "light_combatsword", "buff")
		never(source, player, "light_combatsword", nil)
		never(source, player, "frag_grenade", "explosion")
		-- No on_hit proc.
		never(source, player, "saw_heavy_sticky_ap_rip", "melee", 60, nil, "saw_rending_debuff")
		never(source, player, "powermaul_weapon_special", "melee")

		-- Hits of the body and of abilities.
		for _, profile in ipairs({ "zealot_dash_impact", "push_test", "psyker_shield_stagger", "dauntless_whip" }) do
			never(source, player, profile, "melee")
			never(source, player, profile, "push")
		end

		-- The weapon in hand is another one, or none, or has no such blessing; whoever is no player, or gone.
		never(source, E.wielding(E.item(), nil, E.item(name)), "light_combatsword", "melee")
		never(source, E.wielding(E.item("rend", "other"), nil, E.item(name)), "light_combatsword", "melee")
		never(source, E.wielding(nil, nil, E.item(name)), "light_combatsword", "melee")
		never(source, E.wielding(E.item(name), "none"), "light_combatsword", "ranged")
		never(source, E.wielding({ name = "no traits" }), "light_combatsword", "melee")
		never(source, E.wielding({ traits = { { id = "a trait the game no longer has", rarity = 4 }, {} } }),
			"light_combatsword", "melee")
		never(source, with("listed"), "light_combatsword", "melee")
		never(source, ENEMY, "light_combatsword", "melee")
		never(source, GONE, "light_combatsword", "melee")
		never(source, nil, "light_combatsword", "melee")
		never(source, { talents = {}, items = player.items }, "light_combatsword", "melee")
		never(source, { talents = {}, components = player.components }, "light_combatsword", "melee")
		never(source, { talents = {}, components = {}, items = player.items }, "light_combatsword", "melee")
	end

	-- The weapons' own explosions, shout, arcs and special, each by its name; and what is made without the
	-- weapon in hand.
	for name in ([[powermaul_explosion powermaul_explosion_outer powermaul_explosion_m2
		powermaul_explosion_outer_m2 ogryn_powermaul_explosion ogryn_powermaul_explosion_outer
		powermaul_shield_block_special powermaul_p3_pushfollow_special powermaul_p3_arc_chain_lightning_link_damage
		close_gauntlet_demolitions close_special_gauntlet_demolitions default_gauntlet_demolitions
		ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant ogryn_thumper_p1_m2_default
		ogryn_thumper_p1_m2_default_instant close_force_staff_demolition default_force_staff_demolition
		close_force_staff_p4_demolition force_staff_p4_demolition]]):gmatch("%S+") do
		counts(REND, 16, with("rend"), name, "explosion")
	end

	for name in ([[zealot_dash_impact ogryn_charge_impact ogryn_charge_impact_damage adamant_charge_impact
		slide_knockdown ogryn_dodge_impact push_test psyker_shield_stagger dauntless_whip dauntless_whip_flay
		hordes_buff_damage_reflection_hit hordes_buff_high_damage_reflection_hit
		default_companion_servo_skull_lasgun_killshot improved_companion_servo_skull_lasgun_killshot
		companion_servo_skull_flamer zealot_throwing_knives psyker_throwing_knives psyker_throwing_knives_pierce
		psyker_throwing_knives_aimed psyker_throwing_knives_aimed_pierce psyker_throwing_knives_psychic_fortress
		frag_grenade_impact krak_grenade_impact fire_grenade_impact adamant_grenade_impact ogryn_grenade_impact
		ogryn_grenade_box_impact ogryn_grenade_box_cluster_impact ogryn_friendly_rock_impact
		broker_flash_grenade_impact broker_missile_launcher_impact]]):gmatch("%S+") do
		never(REND, with("rend"), name, "ranged")
	end

	-- Brittleness: any hit of the weapon, or what the blessing asks.
	for _, case in ipairs({
		{ "rend", "light_combatsword", "melee" }, { "rend", "light_combatsword", "push" },
		{ "rend", "default_lasgun_killshot", "ranged" }, { "rend", "powermaul_p3_arc_chain_lightning_link_damage", nil },
		{ "rend_ranged", "default_lasgun_killshot", "ranged" }, { "rend_ranged", "close_gauntlet_demolitions", "explosion" },
		{ "rend_ranged", "ogryn_thumper_p1_m2_default", "explosion" },
		{ "rend_charged", "default_lasgun_killshot", "ranged" },
		{ "rend_weakspot", "light_combatsword", "melee", { weakspot = true } },
		{ "rend_special", "heavy_powersword_active", "melee" }, { "rend_bash", "light_combatsword", "melee" },
		{ "rend_blast", "default_force_staff_demolition", "explosion" } }) do
		counts(REND, 16, with(case[1]), case[2], case[3], 0, case[4])
	end

	for _, case in ipairs({
		{ "rend", "frag_grenade", "explosion" }, { "rend", "dauntless_whip", "melee" },
		{ "rend", "zealot_throwing_knives", "ranged" }, { "rend", "krak_grenade_impact", "ranged" },
		{ "rend", SKULL, "ranged" }, { "rend", "companion_servo_skull_flamer", "ranged" },
		{ "rend_ranged", "light_combatsword", "melee" }, { "rend_ranged", "light_combatsword", "push" },
		{ "rend_charged", "light_combatsword", "melee" }, { "rend_ranged", "powermaul_explosion", "explosion" },
		{ "rend_weakspot", "light_combatsword", "melee" }, { "rend_special", "light_combatsword", "melee" },
		{ "rend_special", "powermaul_weapon_special", "melee" }, { "rend_bash", "default_lasgun_killshot", "ranged" },
		{ "rend_blast", "default_lasgun_killshot", "ranged" }, { "rend_blast", "frag_grenade", "explosion" },
		{ "rend_flame", "default_flamer_assault", "ranged" }, { "skull", "light_combatsword", "melee" } }) do
		never(REND, with(case[1]), case[2], case[3])
	end

	counts(REND, 16, E.wielding(E.item("rend_crowbar"), nil, nil, true), "light_combatsword", "melee")
	never(REND, E.wielding(E.item("rend_crowbar")), "light_combatsword", "melee")
	never(REND, E.wielding(E.item("rend_crowbar"), nil, nil, true), "light_combatsword", "push")
	-- Its push follow-up, which the special does not change.
	never(REND, E.wielding(E.item("rend_crowbar"), nil, nil, true), "light_crowbar_tank", "melee")

	-- A bleed's ticks, for a weapon that takes every hit and makes the enemy bleed.
	counts(REND, 16, with("rend", "other"), "bleeding", "buff")
	counts(REND, 16, with("other", "rend"), "bleeding", "buff", 0)
	counts(REND, 16, with("other", "rend"), "light_combatsword", "melee")
	never(REND, with("rend"), "bleeding", "buff")
	never(REND, with("other"), "bleeding", "buff")
	never(REND, with("other", "skull"), "bleeding", "buff")
	never(REND, with("rend", "other"), "phosphor_burning", "buff")
	never(REND, E.wielding(E.item("rend"), nil, E.item("other")), "bleeding", "buff")
	never(REND, ENEMY, "bleeding", "buff")
	never(REND, nil, "bleeding", "buff")

	for _, name in ipairs({ "rend_ranged", "rend_weakspot", "rend_special", "rend_bash", "rend_blast" }) do
		never(REND, with(name, "other"), "bleeding", "buff")
	end

	-- The three talents, each with its own hit alone.
	local ELITE = { enemy = { enemy = true, elite = true } }

	local function ruled(name)
		return { talents = {}, rules = { [name] = true } }
	end

	for _, case in ipairs({
		{ "arc_grenade_chain_jump_damage", "explosion", ruled("cryptic_arc_grenade_gives_brittleness") },
		{ "dauntless_buff_drone", "buff", ruled("dauntless_buff_drone_brittleness"), ELITE },
		{ "adamant_companion_initial_pounce", "companion_dog", talented("adamant_dog_applies_brittleness") } }) do
		counts(REND, 16, case[3], case[1], case[2], 0, case[4])
		never(REND, ruled("another"), case[1], case[2], 60, case[4])
		never(REND, talented("another"), case[1], case[2], 60, case[4])
		never(REND, ENEMY, case[1], case[2], 60, case[4])
		never(REND, GONE, case[1], case[2], 60, case[4])
		never(REND, nil, case[1], case[2], 60, case[4])
		never(REND, case[3], "frag_grenade", case[2], 60, case[4])
	end

	for _, enemy in ipairs({ { enemy = true }, {} }) do
		never(REND, ruled("dauntless_buff_drone_brittleness"), "dauntless_buff_drone", "buff", 0, { enemy = enemy })
	end

	never(REND, ruled("dauntless_buff_drone_brittleness"), "dauntless_buff_drone", "buff", 0)

	-- The flamers' and Purgatus's Brittleness, and the 2h maul's.
	for _, profile in ipairs({ "default_flamer_assault", "default_flamer_assault_burst", "default_flamer_pistol_assault",
		"default_flamer_pistol_assault_double", "default_flamer_pistol_assault_burst",
		"default_flamer_pistol_assault_burst_double", "default_warpfire_assault", "default_warpfire_assault_burst" }) do
		counts(REND_BURN, 20, with("rend_flame"), profile, "ranged", 0)
	end

	never(REND_BURN, with("rend"), "default_flamer_assault", "ranged")
	never(REND_BURN, ENEMY, "default_flamer_assault", "ranged")
	never(REND_BURN, with("rend_flame"), "light_combatsword", "melee")
	counts(REND_BURN, 20, with("rend_maul"), "maul_2h_light_tank", "melee", 0)
	never(REND_BURN, with("rend_maul"), "maul_2h_light_tank", "push")
	never(REND_BURN, with("rend"), "maul_2h_light_tank", "melee")

	-- Burn and Warpfire at a critical hit, at the blessing's own maximum for its tier.
	local CRIT, ORDINARY = { crit = true }, { crit = false }

	for tier, n in ipairs({ 3, 6, 9, 12 }) do
		add(BURN, report("default_lasgun_killshot", "ranged", 60, "shield_absorbed", with({ "burn_crit", tier }), CRIT), n, n)
		add(WARP, report("light_combatsword", "melee", 60, nil, with({ "warp_sword", tier }), CRIT), n, n)
		add(WARP, report("forcesword_force_slash_middle", "ranged", 60, nil, with({ "warp_sword", tier }), CRIT), n, n)
		n = ({ 4, 9, 12, 15 })[tier]
		add(BURN, report("default_lasgun_killshot", "ranged", 60, nil, with({ "burn_pistol", tier }), CRIT), n, n)
	end

	add(WARP, report("default_lasgun_killshot", "ranged", 0, nil, with("warp_staff"), CRIT), 6, 6)
	add(WARP, report("default_force_staff_demolition", "explosion", 0, nil, with("warp_staff"), CRIT), 6, 6)

	for _, case in ipairs({ { BURN, "burn_crit", "default_lasgun_killshot", "ranged", 60, ORDINARY },
		{ BURN, "burn_crit", "default_lasgun_killshot", "ranged", 0, CRIT },
		{ BURN, "burn_crit", "light_combatsword", "melee", 60, CRIT },
		{ BURN, "burn_crit", "frag_grenade", "explosion", 60, CRIT },
		{ BURN, "burn_crit", "krak_grenade_impact", "ranged", 60, CRIT },
		{ BURN, "warp_staff", "default_lasgun_killshot", "ranged", 60, CRIT },
		{ WARP, "warp_staff", "default_lasgun_killshot", "ranged", 60, ORDINARY },
		{ WARP, "warp_staff", "light_combatsword", "melee", 60, CRIT },
		{ WARP, "warp_staff", "frag_grenade", "explosion", 60, CRIT },
		{ WARP, "warp_sword", "light_combatsword", "melee", 60, ORDINARY },
		{ WARP, "warp_sword", "light_combatsword", "melee", 0, CRIT },
		{ WARP, "warp_sword", "default_lasgun_killshot", "ranged", 60, CRIT },
		{ WARP, "warp_sword", "light_combatsword", "push", 60, CRIT },
		{ WARP, "burn_crit", "light_combatsword", "melee", 60, CRIT } }) do
		never(case[1], with(case[2]), case[3], case[4], case[5], case[6])
	end

	return rows
end

-- Each rule of RULES, and the blessings', in the engine's own states.
function Checks.rules(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local SETTINGS = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua").SETTINGS

	return checked(function(expect)
		local engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		local SLOT = engine.Renewals.SLOT
		local rules = blessing_rules(Engine)

		for i = #RULES, 1, -1 do
			table.insert(rules, 1, RULES[i])
		end

		for i, rule in ipairs(rules) do
			local template, hit, from, to = rule[1], rule[2], rule[3], rule[4]
			local cap = engine.fixture.templates[template].max_stacks_cap or engine.fixture.templates[template].max_stacks

			for _, n in ipairs(from and { from - 1, from, from + 1, to or cap, to and to + 1 or cap } or
				{ 1, 2, 3, 4, 5, 6, 8, 9, 10, 12, 15, 16, 20, 31 }) do
				if n >= 1 and n <= cap then
					local fake, st = engine:fake({ expire = false, is_server = false }), engine:state()

					fake:add(template, 10, n)
					engine:at(11, fake)
					engine:poll(st, fake)
					engine:note(st, hit, 11.5)

					local where = string.format("rule %d, %s at %d, %s, %s, %s, %s", i, template, n, hit.profile,
						tostring(hit.type), hit.damage, hit.result)

					expect(where .. ": log", engine.logs[1], nil)

					for other, slot in pairs(SLOT) do
						if other ~= template then
							expect(where .. ": " .. other, st.hits[slot], other == rule[5] and 11.5)
						end
					end

					expect(where, st.hits[SLOT[template]], from ~= false and n >= from and n <= (to or n) and 11.5)
				end
			end
		end

		-- Before the first poll of an enemy, and of another one in its state: no stacks known.
		local fake, st = engine:fake({ expire = false, is_server = false }), engine:state()

		engine:note(st, report("default_flamer_assault"), 11)
		expect("before the first poll", st.hits[SLOT.flamer_assault], false)
		fake:add("flamer_assault", 10, 12)
		engine:at(11, fake)
		engine:poll(st, fake)
		engine.Status.reset_state(st, engine.BREEDS.executor, 0)
		engine:note(st, report("default_flamer_assault"), 11)
		expect("a reused state before its first poll", st.hits[SLOT.flamer_assault], false)
	end)
end

-- The weapon in an attacker's hand: looked at after the stacks and the hit fit, read from the game's data
-- once, and let go with the game session.
function Checks.blessings(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local SETTINGS = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua").SETTINGS

	return checked(function(expect)
		-- A trait table whose reads count.
		local reads = 0

		local function counted(item)
			local traits = item.traits

			item.traits = nil

			return setmetatable(item, { __index = function(_, key)
				if key == "traits" then
					reads = reads + 1

					return traits
				end
			end })
		end

		local engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		local st, SLOT = engine:state(), engine.Renewals.SLOT
		local SKULL_SLOT, REND_SLOT, WARP_SLOT = SLOT.increase_damage_received_while_staggered, SLOT.rending_debuff,
			SLOT.warp_fire
		local axe, sword = counted(Engine.item("skull")), counted(Engine.item("rend_weakspot", { "warp_sword", 2 }))
		local player = Engine.wielding(axe, nil, sword)

		local function hit(now, attacker, more, profile, attack_type)
			engine:note(st, report(profile or "light_combatsword", attack_type or "melee", 60, nil, attacker or player, more), now)
		end

		local function hits(what, skull, rend, warp)
			expect(what .. ": Skullcrusher", st.hits[SKULL_SLOT], skull)
			expect(what .. ": Brittleness", st.hits[REND_SLOT], rend)
			expect(what .. ": Warpfire", st.hits[WARP_SLOT], warp)
		end

		-- Nothing is loaded or read for a hit that does not fit.
		st.seen_n[SKULL_SLOT] = 7
		hit(1)
		st.seen_n[SKULL_SLOT], st.seen_n[WARP_SLOT] = 8, 6
		hit(1, nil, nil, "frag_grenade", "explosion")
		hit(1, nil, nil, "zealot_dash_impact")
		hit(1, nil, nil, "light_combatsword", "buff")
		hit(1, ENEMY)
		expect("loads before a fitting hit", engine.blessing_loads, 0)
		expect("items read before a fitting hit", reads, 0)
		hits("no fitting hit", false, false, false)

		-- Once per item, however many hits and sources ask.
		st.seen_n[REND_SLOT] = 16

		for k = 1, 5 do
			hit(1 + k, nil, { weakspot = true, crit = true })
		end

		expect("log", engine.logs[1], nil)
		hits("the axe", 6, false, false)
		expect("loads", engine.blessing_loads, 1)
		expect("items read", reads, 1)

		-- Another item in the slot, and the other slot in hand.
		player.items.slot_primary = sword
		hit(7, nil, { weakspot = true, crit = true })
		hits("the sword", 6, 7, 7)
		player.items.slot_primary, player.items.slot_secondary = axe, sword
		hit(8, nil, { weakspot = true, crit = true })
		hits("the axe again", 8, 7, 7)
		player.components.inventory.wielded_slot = "slot_secondary"
		hit(9, nil, { weakspot = true, crit = true })
		hits("the other slot", 8, 9, 9)
		expect("two items read", reads, 2)
		expect("loaded once", engine.blessing_loads, 1)

		-- One without a matching blessing, the most common, likewise.
		reads = 0
		player.items.slot_secondary = counted(Engine.item("listed"))

		for k = 1, 5 do
			hit(9, nil, { weakspot = true, crit = true })
		end

		expect("a weapon without a matching blessing read", reads, 1)
		player.items.slot_secondary = sword

		-- Let go with the session.
		engine.Renewals.reset()
		hit(10, nil, { weakspot = true })
		expect("read again after a reset", reads, 2)
		expect("not loaded again", engine.blessing_loads, 1)
		hits("after a reset", 8, 10, 9)

		-- An item without traits applies nothing, and is no fault: a bot's weapon, a grenade, bare hands.
		player.items.slot_secondary = { name = "a bot's weapon" }
		hit(11, nil, { weakspot = true, crit = true })
		expect("log", engine.logs[1], nil)
		hits("weapons without traits", 8, 10, 9)

		-- What a tier changes: the trait's own, or the highest below it; the buff template's without one; at
		-- most the source's stack cap. An unknown trait, item or buff applies nothing.
		local buffs = { warp_fire = { max_stacks = 31 }, rending_debuff = { max_stacks = 16 },
			rending_debuff_medium = { max_stacks = 5, max_stacks_cap = 2 },
			crit = { target_buff_data = { internal_buff_name = "warp_fire", max_stacks = 5 } },
			named = {}, none = { target_buff_data = {} } }
		local items = { crit = { trait = "crit" }, partly = { trait = "partly" }, named = { trait = "named" },
			none = { trait = "none" }, plain = { trait = "plain" }, gone = { trait = "a trait nobody has" }, odd = {} }
		local traits = { crit = { buffs = { crit = { { target_buff_data = { max_stacks = 3 } },
			{ target_buff_data = { max_stacks = 4 } }, { target_buff_data = { max_stacks = 7 } },
			{ target_buff_data = { max_stacks = 8 } } } } },
			partly = { buffs = { crit = { {}, { target_buff_data = { max_stacks = 4 } } } } },
			named = { buffs = { named = { { target_buff_data = { internal_buff_name = "warp_fire", max_stacks = 6 } } } } },
			none = { buffs = { none = { {} }, a_buff_nobody_has = { {} } } }, plain = {} }

		for _, case in ipairs({ { "crit", 1, 3 }, { "crit", 2, 4 }, { "crit", 3, 7 }, { "crit", 4, 8 }, { "crit", nil, 3 },
			{ "partly", 1, 5 }, { "partly", 2, 4 }, { "partly", 4, 4 }, { "named", 3, 6 }, { "none", 4 }, { "plain", 4 },
			{ "gone", 4 }, { "odd", 4 }, { "an item nobody has", 4 } }) do
			engine = Engine.new(t, { sources = sources, settings = SETTINGS, blessing_data = function()
				return traits, { get_cached = function()
					return items
				end }, buffs
			end })

			for n = 1, 12 do
				st = engine:state()
				st.seen_n[WARP_SLOT] = n
				hit(20, Engine.wielding({ traits = { { id = case[1], rarity = case[2] } } }), { crit = true })
				expect(string.format("%s, tier %s, at %d", case[1], tostring(case[2]), n), st.hits[WARP_SLOT],
					n == case[3] and 20)
			end
		end

		-- The master items not there yet.
		engine = Engine.new(t, { sources = sources, settings = SETTINGS, blessing_data = function()
			return traits, { get_cached = function()
				return nil
			end }, buffs
		end })
		st = engine:state()
		st.seen_n[WARP_SLOT] = 3
		hit(20, Engine.wielding({ traits = { { id = "crit", rarity = 1 } } }), { crit = true })
		expect("no master items: log", engine.logs[1], nil)
		expect("no master items", st.hits[WARP_SLOT], false)
	end)
end

-- An error of the game's own functions, as a patch can bring one: it ends the questions about attackers with
-- one log line, and every other rule goes on.
function Checks.errors(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local SETTINGS = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua").SETTINGS

	return checked(function(expect)
		-- A component without the field the rule reads raises, as the game's do.
		local engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		local st, SLOT = engine:state(), engine.Renewals.SLOT
		local BURN, BLED, PHOSPHOR = SLOT.flamer_assault, SLOT.bleed_long, SLOT.phosphor_burn
		local maul = { talents = {}, components = { slot_primary = { charges = 40 } } }

		st.seen_n[BURN] = 12
		engine:note(st, report("maul_2h_light_tank", "melee", 60, nil, maul), 1)
		expect("one log line", #engine.logs, 1)
		expect("the log line", engine.logs[1] and engine.logs[1]:sub(1, #ERROR_LINE), ERROR_LINE)
		expect("it names the field", engine.logs[1] and engine.logs[1]:find("num_special_charges", 1, true) ~= nil, true)
		expect("the hit whose question raised", st.hits[BURN], false)
		engine:note(st, report("maul_2h_light_tank", "melee", 60, nil, maul), 2)
		engine:note(st, report("maul_2h_light_tank", "melee", 60, nil, armed(40)), 3)
		engine:note(st, report("light_combatsword", "melee", 60, nil, ZEALOT), 4)
		expect("no question after it", st.hits[BURN], false)
		engine:note(st, report("maul_2h_p1_m1_special_shout", nil, 0, nil, maul), 5)
		engine:note(st, report("chordclaw_stab_bleed", "melee"), 6)
		engine:note(st, report(BLAST, "explosion", 0), 7)
		expect("a rule without an attacker: Burn", st.hits[BURN], 5)
		expect("a rule without an attacker: Chordclaw Bleed", st.hits[BLED], 6)
		expect("a rule without an attacker: Phosphor Burn", st.hits[PHOSPHOR], 7)
		expect("still one log line", #engine.logs, 1)

		-- Damage profiles that cannot be loaded, or are none: no hit counts, with one log line.
		for what, profiles in pairs({ ["profiles that raise"] = function()
			error("no such file")
		end, ["no profiles"] = function()
			return nil
		end }) do
			engine = Engine.new(t, { sources = sources, settings = SETTINGS })
			st = engine:state()
			engine.Renewals.init({ damage_profiles = profiles, blessing_data = profiles, has_extension = engine.has_extension,
				log = function(message)
					engine.logs[#engine.logs + 1] = message
				end })
			engine:note(st, report(BLAST, "explosion", 0), 1)
			engine:note(st, report("light_combatsword", "melee", 60, nil, ZEALOT), 2)
			expect(what .. ": a hit", st.hits[PHOSPHOR], false)
			expect(what .. ": log lines", #engine.logs, 1)
			expect(what .. ": the log line", engine.logs[1],
				"Healthbars: the game's damage profiles were not found; Time (s) sees no hit renew an effect")
		end
	end)
end

-- What a client shows for the sources of several stacks: their texts at chosen times, and what a
-- removal does to the hits.
function Checks.drains(t, sources)
	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local SETTINGS = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua").SETTINGS

	return checked(function(expect)
		local engine = Engine.new(t, { sources = sources, settings = SETTINGS })
		local Status, index = engine.Status, engine.index
		local fake, st = engine:fake({ expire = false, is_server = false }), engine:state()
		local FLAME = report("default_flamer_assault", "ranged")

		local function poll(now)
			engine:at(now, fake)
			engine:poll(st, fake)
		end

		local function time_at(now, id, expected, what)
			poll(now)
			expect(string.format("%s at %.1f: %s", what, now, id), st.time[index[id]], expected)
		end

		local function text_at(now, id, expected, what)
			poll(now)
			expect(string.format("%s at %.1f: %s's text", what, now, id), engine:present(st, id).text, expected)
		end

		-- One removal by the server: the copy's start stays.
		local function lose(name)
			local d = fake:instance(name).__d

			d.stacks = d.stacks - 1
			fake:instance(name)._template_context.stack_count = d.stacks
		end

		local function again()
			fake:clear()
			engine:poll(st, fake)
			Status.reset_state(st, engine.BREEDS.executor, 0)
		end

		-- Each effect at its silent point, from its copy's start and from a hit: the window that is left
		-- and an interval a stack.
		for _, case in ipairs({ { "burn", "flamer_assault", 12, FLAME, "~9", "~10" },
			{ "warpfire", "warp_fire", 16, report("default_warpfire_assault", "ranged"), "~19", "~20" },
			{ "chordclaw_bleed", "bleed_long", 18, report("chordclaw_stab_bleed", "melee"), "~16", "~17" },
			{ "toxin", "neurotoxin_interval_buff3", 10, report("light_combatsword", "melee"), "~5", "~4" },
			{ "empyric_shock", "psyker_force_staff_quick_attack_debuff", 5, report("force_staff_ball", "ranged", 60, nil, PSYKER),
				"~9", "~10" },
			{ "brittleness", "saw_rending_debuff", 15, report("saw_light_linesman_ap", "melee"), "~4", "~5" },
			{ "skullcrusher", "increase_damage_received_while_staggered", 8, report("light_combatsword", "melee", 0, nil,
				Engine.wielding(Engine.item("skull"))), "~4", "~5" },
			{ "thunderstrike", "increase_impact_received_while_staggered", 8, report("light_combatsword", "push", 0, nil,
				Engine.wielding(Engine.item("thunder"))), "~4", "~5" },
			{ "brittleness", "rending_debuff", 16, report("default_lasgun_killshot", "ranged", 60, nil,
				Engine.wielding(Engine.item("rend_ranged"), "slot_secondary")), "~4", "~5" },
			{ "brittleness", "rending_burn_debuff", 20, report("default_flamer_assault", "ranged", 0, nil,
				Engine.wielding(Engine.item("rend_flame"), "slot_secondary")), "~4", "~5" },
			{ "brittleness", "rending_debuff_medium", 1, report("light_combatsword_p2_special", "melee"), "~4", "~5" },
			{ "brittleness", "shotgun_special_rending_debuff", 1, report("shotgun_p4_m2", "ranged", 60, nil, armed(0, true)),
				"~7", "~8" } }) do
			local id, name = case[1], case[2]

			fake:add(name, 10, case[3])
			text_at(11.1, id, case[5], name)
			engine:note(st, case[4], 12.8)
			text_at(12.9, id, case[6], name .. ", hit at 12.8")
			again()
		end

		-- Burn at 12 whose last renewal was not seen: the copy's 4 s are over at 24 s, the server's at 27.
		-- The 12 stacks still need their 6 s until the first is gone; then on from there.
		fake:add("flamer_assault", 20, 12)
		time_at(21, "burn", -9, "the last renewal unseen")

		for k = 0, 29 do
			time_at(24 + k / 10, "burn", -6, "the last renewal unseen, held")
		end

		expect("its text", engine:present(st, "burn").text, "~6")
		lose("flamer_assault")
		time_at(27, "burn", -5.5, "the last renewal unseen, the first removal")
		time_at(27.4, "burn", -5.5, "the last renewal unseen, 0.4 s on")
		lose("flamer_assault")
		time_at(27.5, "burn", -5, "the last renewal unseen, the next one")
		again()

		-- Two flamers with maxima of 15 and 8. The first stops at 33 s, the second goes on, so the hits count
		-- until the server's first removal, at 37 s; from there on only down, although the second hits on,
		-- to 8 stacks at 40 s, where it renews: counted once the next removal is overdue, 0.9 s later.
		fake:add("flamer_assault", 30, 15)
		poll(30)

		local last

		for k = 1, 130 do
			local now = 30 + k / 10

			if k >= 70 and k <= 100 and k % 5 == 0 then
				lose("flamer_assault")
			end

			engine:note(st, FLAME, now - 0.05)
			poll(now)

			local time = -st.time[index.burn]

			if k == 69 then
				expect("two flamers before the first removal", time, 3.95 + 7.5)
			elseif k >= 70 and k <= 108 then
				expect("two flamers at " .. now .. ": no longer than before", time <= last, true)
				expect("two flamers at " .. now, time, (15 - math.floor(math.min(k, 100) / 5 - 13)) * 0.5)
			elseif k >= 110 then
				expect("two flamers at " .. now .. ", renewed at 8", time, 3.95 + 4)
			end

			last = time
		end

		again()

		-- A stack gained ends the wait: the applier is below its maximum, so its window is new.
		fake:add("flamer_assault", 50, 12)
		poll(50.1)
		engine:note(st, FLAME, 51)
		time_at(51.1, "burn", -(3.9 + 6), "hit at 51")
		lose("flamer_assault")
		time_at(55, "burn", -5.5, "a removal at 55")
		engine:note(st, FLAME, 55.1)
		time_at(55.2, "burn", -5.5, "a hit in the wait")
		fake:add("flamer_assault", 55.3, 1)
		time_at(55.4, "burn", -(3.9 + 6), "a stack gained")
		engine:note(st, FLAME, 55.5)
		time_at(55.6, "burn", -(3.9 + 6), "a hit after it")

		-- An effect that ends in the wait and comes again, with fewer stacks than it once had, several polls
		-- later: its hits count at once.
		lose("flamer_assault")
		time_at(59.5, "burn", -5.5, "a removal at 59.5")
		fake:clear()

		for k = 1, 3 do
			poll(59.5 + k / 10)
		end

		fake:add("flamer_assault", 60, 9)
		engine:note(st, FLAME, 60.05)
		time_at(60.1, "burn", -(3.95 + 4.5), "again, hit before the first poll")
		engine:note(st, FLAME, 60.1)
		time_at(60.2, "burn", -(3.9 + 4.5), "again")
		lose("flamer_assault")
		poll(64.2)

		-- Another enemy in the same state in the wait, its copy as old: its hits count at once.
		Status.reset_state(st, engine.BREEDS.executor, 0)
		poll(64.3)
		engine:note(st, FLAME, 64.35)
		time_at(64.4, "burn", -(3.95 + 4), "a reused state")
		again()

		-- One source's removal is its own: Warpfire's hits go on, and so does the longest Toxin.
		fake:add("flamer_assault", 70, 12)
		fake:add("warp_fire", 70, 12)
		fake:add("neurotoxin_interval_buff", 70, 10)
		fake:add("neurotoxin_interval_buff3", 70, 10)
		poll(70.1)
		engine:note(st, report("default_warpfire_assault", "ranged"), 77)
		lose("flamer_assault")
		time_at(77.1, "warpfire", -(7.9 + 9), "beside a removal of Burn")
		time_at(77.1, "burn", -5.5, "beside Warpfire")
		lose("neurotoxin_interval_buff")
		time_at(77.2, "toxin", -4.5, "9 and 10 stacks")
		lose("neurotoxin_interval_buff3")
		time_at(77.3, "toxin", -4.5, "9 and 9 stacks")
		again()

		-- A hot join: unknown until a hit, a removal alone tells nothing; with a hit heard, a removal ends
		-- its window and the stacks still need theirs, until a hit counts again.
		Status.set_join_anchor(79.5)
		fake:add("flamer_assault", 80, 12)
		time_at(82, "burn", true, "from a join")
		lose("flamer_assault")
		time_at(82.5, "burn", true, "from a join, a removal")
		engine:note(st, FLAME, 83)
		time_at(83.2, "burn", -5.5, "from a join, a hit in the wait")
		time_at(83.5, "burn", -(3.5 + 5.5), "from a join, the hit counts")
		engine:note(st, FLAME, 86.9)
		lose("flamer_assault")
		time_at(87, "burn", -5, "from a join, a removal after the hits")
		time_at(88.5, "burn", -5, "from a join, no removal since: the hit before it did not renew")
		engine:note(st, FLAME, 88.6)
		time_at(88.7, "burn", -(3.9 + 5), "from a join, hit again")
		Status.set_join_anchor(false)
		again()

		-- Below its silent point a drain's hit is a stack gained, whose message moved the copy's start: a report
		-- that comes 0.1 s after it makes the window no longer.
		fake:add("bleed_long", 80, 6)
		poll(80.1)
		engine:note(st, report("chordclaw_stab_bleed", "melee"), 80.1)
		time_at(89.4, "chordclaw_bleed", -(0.1 + 2.25), "a stab with 6 stacks, 0.1 s before its window's end")
		time_at(89.55, "chordclaw_bleed", -2.25, "a stab with 6 stacks, 0.05 s after its window's end")
		again()

		-- A window holds its hits over a stack less: it loses its stacks at its end alone.
		fake:add("psyker_force_staff_quick_attack_debuff", 90, 5)
		poll(90.1)
		engine:note(st, report("force_staff_ball", "ranged", 60, nil, PSYKER), 95)
		poll(95.1)
		lose("psyker_force_staff_quick_attack_debuff")
		poll(95.2)
		expect("a window's hits after a stack less", st.hits[engine.Renewals.SLOT.psyker_force_staff_quick_attack_debuff], 95)
		again()

		-- One hit in the wait and none after it: held until the next removal is overdue, then counted from
		-- that hit. The wait is the source's own interval and 0.4 s: 0.9 s for Burn, 1.15 s for Warpfire.
		fake:add("flamer_assault", 100, 12)
		poll(100.1)
		lose("flamer_assault")
		time_at(104, "burn", -5.5, "a removal at 104")
		engine:note(st, FLAME, 104.2)
		time_at(104.8, "burn", -5.5, "one hit in the wait")
		time_at(105, "burn", -(3.2 + 5.5), "one hit in the wait, now over")
		again()
		fake:add("warp_fire", 110, 12)
		poll(110.1)
		lose("warp_fire")
		time_at(118, "warpfire", -8.25, "a removal at 118")
		engine:note(st, report("default_warpfire_assault", "ranged"), 118.1)
		time_at(119, "warpfire", -8.25, "a hit in Warpfire's wait")
		time_at(119.2, "warpfire", -(6.9 + 8.25), "a hit in Warpfire's wait, now over")
	end)
end

function Checks.records(t, sources)
	local World = dofile(t.root .. "tests/Healthbars/support/records_world.lua")
	local DT = 1 / 60

	local function world(is_server, settings)
		local w = World.new(t, { logic = "stand_in", is_server = is_server, buffs = true, polls_status = true,
			sources = sources, features = { show_dots = true, show_debuffs = true }, settings = settings or
				{ phosphor_burn = true, phosphor_burn_display = "time", skullcrusher = true, skullcrusher_display = "time" } })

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

		-- An error while the reports are read does not bring them again in the next frame.
		local note = Renewals.note

		Renewals.note = function()
			error("planted")
		end

		w:report(unit, { profile = BLAST })
		expect("an error in the ring poll", pcall(w.frame, w), false)
		Renewals.note = note
		before = st.hits[1]
		w:frame()
		expect("the report is not read again", st.hits[1], before)
		w:report(unit, { profile = BLAST })
		w:frame()
		expect("the hit after it", st.hits[1], 1000 + w.t - DT / 2)

		-- The game's traits, items and buffs reach the rules: a player's hit with Skullcrusher on the weapon.
		local skull = Renewals.SLOT.increase_damage_received_while_staggered

		w:buff_ext(unit):add("increase_damage_received_while_staggered", 1000 + w.t, 8)
		w.env.units.player = {
			unit_data_system = { read_component = function()
				return { wielded_slot = "slot_primary" }
			end },
			visual_loadout_system = { item_from_slot = function(_, slot_name)
				return { traits = { { id = slot_name == "slot_primary" and "skullcrusher", rarity = 4 } } }
			end },
		}
		w:run(0.2)
		w:report(unit, { profile = "light_combatsword" })
		w:frame()
		expect("a hit without the blessing", st.hits[skull], false)
		w:report(unit, { profile = "light_combatsword", attacker = "player" })
		w:frame()

		for _, call in ipairs(w.env.calls) do
			if call.kind == "warning" then
				expect("the core's log", call.args[2], nil)
			end
		end

		expect("a hit with the blessing", st.hits[skull], 1000 + w.t - DT / 2)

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
			phosphor_burn_display = "time", burn = true, burn_display = "time" } })
		local _, _, Renewals = world:status()
		local unit, fake = world:add_boss(BossWorld.BREEDS.plague_ogryn, { expire = false })
		local entry = { damage_profile = world.G.require("scripts/settings/damage/damage_profile_templates")[BLAST],
			damage = 0, attack_result = "damaged" }

		local function text(id)
			local content = world:indicator(world:mapping()[1].group).content

			for slot = 1, 16 do
				if content["boss_status_icon_" .. slot] == world.mod.textures[id or "phosphor_burn"] then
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

		-- The attacker's talent, asked of the game's own extension.
		local asked = {}

		world.env.units.zealot = { talent_system = { buff_template_tier = function(_, name)
			asked[#asked + 1] = name

			return 1
		end } }
		fake:add("flamer_assault", world.now, 12)
		world:frames(150)
		expect("Burn from its start", text("burn"), "~8")
		Renewals.note(Renewals.BOSS_STATES[unit], { damage_profile =
			world.G.require("scripts/settings/damage/damage_profile_templates").light_combatsword, damage = 60,
			attack_result = "damaged", attack_type = "melee", attacking_unit = "zealot" }, world.now)
		world:frames(12)
		expect("the talent asked for", table.concat(asked, " "), "dauntless_passive_burn_on_melee_hit")
		expect("a hit with the talent", text("burn"), "~10")
	end)
end

-- Planted defects -------------------------------------------------------------------------------------

local RENEWALS, STATUS = MOD_DIR .. "HealthbarsRenewals.lua", MOD_DIR .. "HealthbarsStatus.lua"
local RECORDS, CORE = MOD_DIR .. "HealthbarsRecords.lua", MOD_DIR .. "HealthbarsCore.lua"

Checks.MUTANTS = {
	{ name = "the backblast needs damage", check = Checks.engine, path = RENEWALS,
		edits = { { "phosphor_pistol_backblast_explosion = { ANY_HIT }",
			"phosphor_pistol_backblast_explosion = { DAMAGING_HIT }" } } },
	{ name = "a shot on a shield renews", check = Checks.engine, path = RENEWALS,
		edits = { { "(when == DAMAGE or result == \"damaged\") and", "true and" } } },
	{ name = "a shot without damage renews", check = Checks.engine, path = RENEWALS,
		edits = { { "renews = damage > 0 and (when", "renews = (when" } } },
	{ name = "the backblast renews the pistol's Brittleness", check = Checks.engine, path = RENEWALS,
		edits = { { "{ \"phosphor_rending_debuff\", { phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT } } }",
			"{ \"phosphor_rending_debuff\", { phosphor_pistol_m1_m1_dmg = { DAMAGING_HIT }, " ..
				"phosphor_pistol_backblast_explosion = { ANY_HIT } } }" } } },
	{ name = "a burn's tick renews it", check = Checks.engine, path = RENEWALS,
		edits = { { "\t\tphosphor_pistol_backblast_explosion = { ANY_HIT },\n",
			"\t\tphosphor_pistol_backblast_explosion = { ANY_HIT },\n\t\tphosphor_burning = { ANY_HIT },\n" } } },
	{ name = "reset keeps the units", check = Checks.records, path = RENEWALS,
		edits = { { "\ttable_clear(BOSS_STATES)\n", "" } } },

	{ name = "a hit is not read", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\thit = st.hits[slot]\n", "\t\t\t\thit = false\n" } } },
	{ name = "a hit counts although the copy started later", check = Checks.engine, path = STATUS,
		edits = { { "if not now or not (joined or start and hit > start) then", "if not now then" } } },
	{ name = "a hit counts below the silent point", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\tif slot and (silent or joined or window <= 0 and kind == 1) then\n", "\t\t\tif slot then\n" } } },
	{ name = "the template's duration instead of the copy's own", check = Checks.engine, path = STATUS,
		edits = { { "window = hit + duration - now", "window = hit + S_DURATION[s] - now" } } },
	{ name = "a joined copy stays unknown after a hit", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tif not hit then\n\t\t\t\t\tS_Q[s] = 3\n",
			"\t\t\t\tif true then\n\t\t\t\t\tS_Q[s] = 3\n" } } },
	{ name = "a joined copy is counted from its arrival", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tif not hit then\n\t\t\t\t\tS_Q[s] = 3\n",
			"\t\t\t\tif false then\n\t\t\t\t\tS_Q[s] = 3\n" } } },
	{ name = "a joined copy is said to last its own window", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\tleast = 0\n", "" } } },
	{ name = "a window at its silent point stays unknown", check = Checks.engine, path = STATUS,
		edits = { { "S_Q[s], S_LEFT[s], S_FLOOR[s] = 2, window, least", "S_Q[s], S_LEFT[s], S_FLOOR[s] = 3, window, least" } } },
	{ name = "an estimated window without its ~", check = Checks.engine, path = STATUS,
		edits = { { "S_Q[s], S_LEFT[s], S_FLOOR[s] = 2, window, least", "S_Q[s], S_LEFT[s], S_FLOOR[s] = 1, window, least" } } },
	{ name = "one stack run out holds its last interval", check = Checks.engine, path = STATUS,
		edits = { { "kind == 2 and cap == 1 and interval + REMOVAL_SLACK", "false" } } },
	{ name = "several stacks turn unknown instead of holding", check = Checks.engine, path = STATUS,
		edits = { { "kind == 2 and cap == 1 and interval + REMOVAL_SLACK", "kind == 2 and interval + REMOVAL_SLACK" } } },
	{ name = "a hit's window run out is about to end for good", check = Checks.engine, path = STATUS,
		edits = { { "local ago = hit and -window or", "local ago = hit and 0 or" } } },
	{ name = "a hit's window run out is unknown at once", check = Checks.engine, path = STATUS,
		edits = { { "local ago = hit and -window or", "local ago = hit and math_huge or" } } },
	{ name = "a window run out below its silent point is an estimate", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\telseif silent or joined or hit and", "\t\t\telseif silent or joined or window == 0.001 or hit and" } } },
	{ name = "a stack's own late report makes its end an estimate", check = Checks.engine, path = STATUS,
		edits = { { "or hit and hit - start > REMOVAL_SLACK then", "or hit then" } } },
	{ name = "a window whose removals come one by one ends exactly", check = Checks.engine, path = STATUS,
		edits = { { "or hit and hit - start > REMOVAL_SLACK then", "then" } } },
	{ name = "an exact source hides that an estimated one may end first", check = Checks.engine, path = STATUS,
		edits = { { "best ~= math_huge and best <= least then", "best ~= math_huge then" } } },
	{ name = "an estimate hides that an unknown source may end first", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\t\telseif q == 3 then\n\t\t\t\t\treturn true\n", "" } } },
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
	{ name = "only the phosphor sources ask for the reports", check = Checks.engine, path = STATUS,
		edits = { { "if want and S_SLOT[s] and", "if want and S_SLOT[s] and S_SLOT[s] <= 2 and" } } },
	{ name = "a source no hit renews asks for the reports", check = Checks.engine, path = STATUS,
		edits = { { "if want and S_SLOT[s] and", "if want and" } } },
	{ name = "a hit counts for a copy without a start", check = Checks.engine, path = STATUS,
		edits = { { "if not now or not (joined or start and hit > start) then",
			"if not now or not (joined or not start or hit > start) then" } } },
	{ name = "a hit before a joined copy came is left out", check = Checks.engine, path = STATUS,
		edits = { { "if not now or not (joined or start and hit > start) then",
			"if not now or not (start and hit > start) then" } } },
	{ name = "a joined copy's hit is read only at its silent point", check = Checks.engine, path = STATUS,
		edits = { { "if slot and (silent or joined or", "if slot and (silent or" } } },
	{ name = "a window whose removals come one by one forgets its hit", check = Checks.engine, path = STATUS,
		edits = { { "(silent or joined or window <= 0 and kind == 1)", "(silent or joined)" } } },
	{ name = "a joined copy hit below its silent point is exact", check = Checks.engine, path = STATUS,
		edits = { { "\t\t\telseif silent or joined or hit and", "\t\t\telseif silent or not joined and hit and" } } },
	{ name = "a joined copy run out is timed from its arrival", check = Checks.engine, path = STATUS,
		edits = { { "local now = not hit and start and poll_time()", "local now = (joined or not hit) and start and poll_time()" },
			{ "local ago = hit and -window or", "local ago = hit and not joined and -window or" } } },
	{ name = "a window without a hit run out is unknown at once", check = Checks.engine, path = STATUS,
		edits = { { "local now = not hit and start and poll_time()", "local now = not hit and not silent and start and poll_time()" } } },
	{ name = "the last estimated source's least instead of the smallest", check = Checks.engine, path = STATUS,
		edits = { { "if own < least then",
			"if true then" } } },

	-- The other sources' rules.
	{ name = "a DoT's tick counts as a hit", check = Checks.rules, path = RENEWALS,
		edits = { { "\tif attack_type == \"buff\" and not BUFF_HITS[profile] then\n", "\tif false then\n" } } },
	{ name = "the stacks are not asked", check = Checks.rules, path = RENEWALS,
		edits = { { "if n >= rule.from and n <= rule.to and (", "if (" } } },
	{ name = "a flamer renews from 7", check = Checks.rules, path = RENEWALS,
		edits = { { "local FLAME = { ANY_HIT, from = 8,", "local FLAME = { ANY_HIT, from = 7," } } },
	{ name = "a flamer renews from 9", check = Checks.rules, path = RENEWALS,
		edits = { { "local FLAME = { ANY_HIT, from = 8,", "local FLAME = { ANY_HIT, from = 9," } } },
	{ name = "a flamer and Purgatus renew at 17", check = Checks.rules, path = RENEWALS,
		edits = { { "local FLAME = { ANY_HIT, from = 8, to = 16 }", "local FLAME = { ANY_HIT, from = 8, to = 17 }" } } },
	{ name = "the servo skull's flamer renews like a player's", check = Checks.rules, path = RENEWALS,
		edits = { { "companion_servo_skull_flamer = { ANY_HIT, from = 12, to = 12 }", "companion_servo_skull_flamer = FLAME" } } },
	{ name = "the servo skull's shots renew outside its order", check = Checks.rules, path = RENEWALS,
		edits = { { "local SKULL_SHOT = { ANY_HIT, from = 8, talent = \"cryptic_servo_skull_order\",\n" ..
			"\tcompanion = \"cryptic_servo_skull_temporary_buff\" }", "local SKULL_SHOT = { ANY_HIT, from = 8 }" } } },
	{ name = "the servo skull's order is not seen", check = Checks.rules, path = RENEWALS,
		edits = { { "return companion and companion_has(unit, companion)", "return false" } } },
	{ name = "the servo skull's talent is not seen", check = Checks.rules, path = RENEWALS,
		edits = { { "if tier_of and tier_of(extension, talent) ~= nil then", "if false then" } } },
	{ name = "any companion will do", check = Checks.rules, path = RENEWALS,
		edits = { { "if buffs and buffs:current_stacks(name) > 0 then", "if buffs then" } } },
	{ name = "a companion that is gone is asked", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "if buffs and buffs:current_stacks(name) > 0 then", "if buffs:current_stacks(name) > 0 then" } } },
	{ name = "an attacker without companions is asked for them", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "\tif spawner then\n", "\tif true then\n" } } },
	{ name = "a profile's rules hide the talents", check = Checks.rules, path = RENEWALS,
		edits = { { "\trules = BY_TYPE[attack_type]\n", "\trules = not rules and BY_TYPE[attack_type]\n" } } },
	{ name = "a shell renews another source too", check = Checks.rules, path = RENEWALS,
		edits = { { "\t\tphosphor_pistol_backblast_explosion = { ANY_HIT },\n",
			"\t\tphosphor_pistol_backblast_explosion = { ANY_HIT },\n\t\tshotgun_p4_m2 = { ANY_HIT },\n" } } },
	{ name = "the maul's swing renews Chordclaw Bleed", check = Checks.rules, path = RENEWALS,
		edits = { { "\t{ \"bleed_long\", {", "\t{ \"bleed_long\", { maul_2h_heavy_tank = { ANY_HIT }," } } },
	{ name = "the Zealot's talent counts a push", check = Checks.rules, path = RENEWALS,
		edits = { { "\t}, types = {\n", "\t}, types = {\n\t\tpush = { DAMAGE, from = 12, to = 12, " ..
			"talent = \"dauntless_passive_burn_on_melee_hit\" },\n" } } },
	{ name = "the Ogryn's talent does not count on a shield", check = Checks.rules, path = RENEWALS,
		edits = { { "explosion = { DAMAGE,", "explosion = { DAMAGING_HIT," } } },
	{ name = "the lower bound off by one", check = Checks.rules, path = RENEWALS,
		edits = { { "if n >= rule.from and", "if n > rule.from and" } } },
	{ name = "the upper bound off by one", check = Checks.rules, path = RENEWALS,
		edits = { { "and n <= rule.to and", "and n < rule.to and" } } },
	{ name = "incendiary shells renew above 10", check = Checks.rules, path = RENEWALS,
		edits = { { "{ ANY_HIT, from = 10, to = 10 }", "{ ANY_HIT, from = 10 }" } } },
	{ name = "the maul's hits need no charges", check = Checks.rules, path = RENEWALS,
		edits = { { "{ DAMAGING_HIT, from = 12, to = 12, charges = 40 }", "{ DAMAGING_HIT, from = 12, to = 12 }" } } },
	{ name = "39 charges are enough", check = Checks.rules, path = RENEWALS,
		edits = { { "(weapon.num_special_charges or 0) >= charges", "(weapon.num_special_charges or 0) >= charges - 1" } } },
	{ name = "41 charges are asked", check = Checks.rules, path = RENEWALS,
		edits = { { "(weapon.num_special_charges or 0) >= charges", "(weapon.num_special_charges or 0) > charges" } } },
	{ name = "the maul's hit on a shield renews", check = Checks.rules, path = RENEWALS,
		edits = { { "local MAUL_HIT = { DAMAGING_HIT,", "local MAUL_HIT = { DAMAGE," } } },
	{ name = "the maul's shout needs damage", check = Checks.rules, path = RENEWALS,
		edits = { { "maul_2h_p1_m1_special_shout = { ANY_HIT,", "maul_2h_p1_m1_special_shout = { DAMAGE," } } },
	{ name = "the Zealot's talent renews above 12", check = Checks.rules, path = RENEWALS,
		edits = { { "melee = { DAMAGE, from = 12, to = 12, talent", "melee = { DAMAGE, from = 12, talent" } } },
	{ name = "the Zealot's talent needs no damage", check = Checks.rules, path = RENEWALS,
		edits = { { "melee = { DAMAGE,", "melee = { ANY_HIT," } } },
	{ name = "the Zealot's talent is every player's", check = Checks.rules, path = RENEWALS,
		edits = { { "to = 12, talent = \"dauntless_passive_burn_on_melee_hit\" }", "to = 12 }" } } },
	{ name = "the Ogryn's talent renews at 8 alone", check = Checks.rules, path = RENEWALS,
		edits = { { "explosion = { DAMAGE, from = 8, talent", "explosion = { DAMAGE, from = 8, to = 8, talent" } } },
	{ name = "the power maul's explosion counts for the Ogryn's talent", check = Checks.rules, path = RENEWALS,
		edits = { { ", except = \"powermaul_explosion\" }", " }" } } },
	{ name = "a profile without on_hit procs fires the talents", check = Checks.rules, path = RENEWALS,
		edits = { { "if rules and not NO_PROC[profile] then", "if rules then" } } },
	{ name = "any talent will do", check = Checks.rules, path = RENEWALS,
		edits = { { "if tier_of and tier_of(extension, talent) ~= nil then", "if tier_of then" } } },
	{ name = "a talent is asked of whoever left", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "local tier_of = extension and extension.buff_template_tier", "local tier_of = extension.buff_template_tier" } } },
	{ name = "an enemy is asked for components", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "\tif not read_component then\n", "\tif not extension then\n" } } },
	{ name = "a weapon the attacker does not have is read", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "return weapon ~= nil and (", "return (" } } },
	{ name = "an action the attacker does not have is read", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "return action ~= nil and action", "return action" } } },
	{ name = "the attacker is not asked", check = Checks.rules, path = RENEWALS,
		edits = { { "if renews and (not rule.attacker or attacker_fits(rule, entry, n)) then", "if renews then" } } },
	{ name = "the Chordclaw's stab needs no damage", check = Checks.rules, path = RENEWALS,
		edits = { { "chordclaw_stab_bleed = { DAMAGE }", "chordclaw_stab_bleed = { ANY_HIT }" } } },
	{ name = "the Chordclaw's stab does not count on a shield", check = Checks.rules, path = RENEWALS,
		edits = { { "chordclaw_stab_bleed = { DAMAGE }", "chordclaw_stab_bleed = { DAMAGING_HIT }" } } },
	{ name = "Empyric Shock for a Psyker without the talent", check = Checks.rules, path = RENEWALS,
		edits = { { "force_staff_primary = { ANY_HIT, talent = \"psyker_force_staff_quick_attack_bonus\" }",
			"force_staff_primary = { ANY_HIT }" } } },
	{ name = "a flag's rule reaches one profile only", check = Checks.rules, path = RENEWALS,
		edits = { { "\t\t\t\t\tif profile[flag] then\n", "\t\t\t\t\tif profile[flag] and not found then\n" } } },
	{ name = "the saw's hit on a shield renews", check = Checks.rules, path = RENEWALS,
		edits = { { "local SAW_HIT = { UNSHIELDED_HIT }", "local SAW_HIT = { ANY_HIT }" } } },
	{ name = "the saw's hit needs damage", check = Checks.rules, path = RENEWALS,
		edits = { { "local SAW_HIT = { UNSHIELDED_HIT }", "local SAW_HIT = { DAMAGING_HIT }" } } },
	{ name = "the saw's hit counts when its shield took it in", check = Checks.rules, path = RENEWALS,
		edits = { { "result ~= \"shield_blocked\" and result ~= \"shield_absorbed\"", "result ~= \"shield_blocked\"" } } },
	{ name = "the rip needs no damage", check = Checks.rules, path = RENEWALS,
		edits = { { "saw_heavy_sticky_ap_rip = { DAMAGE }", "saw_heavy_sticky_ap_rip = SAW_HIT" } } },
	{ name = "the combat sword renews at 2", check = Checks.rules, path = RENEWALS,
		edits = { { "{ ANY_HIT, from = 1, to = 1 }", "{ ANY_HIT, from = 1, to = 2 }" } } },
	{ name = "every shell is a special one", check = Checks.rules, path = RENEWALS,
		edits = { { "action.special_active_at_start == true", "action.special_active_at_start ~= nil" } } },
	{ name = "a new state starts with stacks", check = Checks.rules, path = STATUS,
		edits = { { "seen_n = filled(TIMER.slots, 0)", "seen_n = filled(TIMER.slots, 10)" } } },
	{ name = "a reused state keeps its stacks", check = Checks.rules, path = STATUS,
		edits = { { "hits[slot], seen_n[slot], seen_start[slot], hit_wait[slot] = false, 0, false, false",
			"hits[slot], seen_start[slot], hit_wait[slot] = false, false, false" } } },

	-- The blessings.
	{ name = "a blessing renews one below its maximum", check = Checks.rules, path = RENEWALS,
		edits = { { "if not blessing or blessing.n ~= n then", "if not blessing or blessing.n ~= n + 1 then" } } },
	{ name = "Skullcrusher needs damage", check = Checks.rules, path = RENEWALS,
		edits = { { "local STAGGERED = { ANY_HIT,", "local STAGGERED = { DAMAGE," } } },
	{ name = "Skullcrusher and Thunderstrike change places", check = Checks.rules, path = RENEWALS,
		edits = { { "\t{ \"increase_damage_received_while_staggered\", {},", "\t{ \"a_swap\", {}," },
			{ "\t{ \"increase_impact_received_while_staggered\", {},", "\t{ \"increase_damage_received_while_staggered\", {}," },
			{ "\t{ \"a_swap\", {},", "\t{ \"increase_impact_received_while_staggered\", {}," },
			{ "local slot = source and SLOT[source]\n", "local slot = source and SLOT[source]\n\n" ..
				"\t\t\tslot = slot == 10 and 11 or slot == 11 and 10 or slot\n" } } },
	{ name = "a push is no hit of the weapon", check = Checks.rules, path = RENEWALS,
		edits = { { "types = { melee = REND, push = REND, ranged = REND }", "types = { melee = REND, ranged = REND }" } } },
	{ name = "the weapon's waves are no hits of it", check = Checks.rules, path = RENEWALS,
		edits = { { "\t\tif source.own then\n", "\t\tif false then\n" } } },
	{ name = "a dash's impact is a hit of the weapon", check = Checks.rules, path = RENEWALS,
		edits = { { "\tif OTHER[entry.damage_profile] then\n", "\tif false then\n" } } },
	{ name = "every explosion is a hit of the weapon", check = Checks.rules, path = RENEWALS,
		edits = { { "types = { melee = REND, push = REND, ranged = REND }",
			"types = { melee = REND, push = REND, ranged = REND, explosion = REND }" } } },
	{ name = "every weapon carries every blessing", check = Checks.rules, path = RENEWALS,
		edits = { { "if not blessing or blessing.n ~= n then", "if not blessing then\n\t\treturn true\n\telseif blessing.n ~= n then" } } },
	{ name = "the blessing's own maximum is not asked", check = Checks.rules, path = RENEWALS,
		edits = { { "if not blessing or blessing.n ~= n then", "if not blessing then" } } },
	{ name = "a blessing renews from its maximum on", check = Checks.rules, path = RENEWALS,
		edits = { { "if not blessing or blessing.n ~= n then", "if not blessing or blessing.n > n then" } } },
	{ name = "the source's stack cap is not asked", check = Checks.rules, path = RENEWALS,
		edits = { { "target.max_stacks_cap or target.max_stacks or math_huge", "math_huge" } } },
	{ name = "what a tier changes is not read", check = Checks.rules, path = RENEWALS,
		edits = { { "\t\t\town = own or NOTHING\n", "\t\t\town = NOTHING\n" } } },
	{ name = "the lowest tier's maximum", check = Checks.rules, path = RENEWALS,
		edits = { { "for tier = trait.rarity or 1, 1, -1 do", "for tier = 1, trait.rarity or 1 do" } } },
	{ name = "the melee weapon instead of the one in hand", check = Checks.rules, path = RENEWALS,
		edits = { { "local slot_name = inventory and inventory.wielded_slot\n",
			"local slot_name = inventory and \"slot_primary\"\n" } } },
	{ name = "an enemy is asked for its weapon", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "unit_data and unit_data.read_component and HAS_EXTENSION(unit, \"visual_loadout_system\")",
			"{ item_from_slot = true }" } } },
	{ name = "a player without a loadout is asked for it", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "\tif not loadout then\n", "\tif not unit_data or not unit_data.read_component then\n" } } },
	{ name = "an empty hand is read", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "\tif not item then\n\t\treturn false\n\tend\n", "" } } },
	{ name = "a critical hit is not asked for", check = Checks.rules, path = RENEWALS,
		edits = { { "(not rule.crit or entry.is_critical_strike)", "true" } } },
	{ name = "a critical shot needs no damage", check = Checks.rules, path = RENEWALS,
		edits = { { "ranged = { DAMAGE, from = 3,", "ranged = { ANY_HIT, from = 3," } } },
	{ name = "the lowest tier of the critical shots is left out", check = Checks.rules, path = RENEWALS,
		edits = { { "ranged = { DAMAGE, from = 3,", "ranged = { DAMAGE, from = 4," } } },
	{ name = "a force sword's critical hit needs no damage", check = Checks.rules, path = RENEWALS,
		edits = { { ".warp_slice == true) and (entry.damage or 0) > 0", ".warp_slice == true)" } } },
	{ name = "a force sword's slash does not count", check = Checks.rules, path = RENEWALS,
		edits = { { "(entry.attack_type == \"melee\" or entry.damage_profile.warp_slice == true) and",
			"entry.attack_type == \"melee\" and" } } },
	{ name = "a staff's bash counts for its shots' blessing", check = Checks.rules, path = RENEWALS,
		edits = { { "weapon_trait_bespoke_forcestaff_p1_warp_burninating_on_crits = ranged_or_explosion_hit,", "" } } },
	{ name = "the bolter's bash counts for its shots' blessing", check = Checks.rules, path = RENEWALS,
		edits = { { "\tweapon_trait_bespoke_bolter_p1_targets_receive_rending_debuff = ranged_hit,\n", "" } } },
	{ name = "a flamer's bash counts for its flames' blessing", check = Checks.rules, path = RENEWALS,
		edits = { { "\tweapon_trait_bespoke_flamer_p1_burned_targets_receive_rending_debuff = ranged_hit,\n", "" } } },
	{ name = "the gauntlet's explosion is no shot", check = Checks.rules, path = RENEWALS,
		edits = { { "return entry.attack_type == \"ranged\" or entry.damage_profile.count_as_ranged_attack == true",
			"return entry.attack_type == \"ranged\"" } } },
	{ name = "a hit off the weakspot counts", check = Checks.rules, path = RENEWALS,
		edits = { { "return entry.hit_weakspot == true", "return true" } } },
	{ name = "a hit without the special counts", check = Checks.rules, path = RENEWALS,
		edits = { { "return entry.damage_profile.weapon_special == true", "return true" } } },
	{ name = "the crowbar's hits with its special off count", check = Checks.rules, path = RENEWALS,
		edits = { { "unit_data:read_component(slot_name).special_active == true", "true" } } },
	{ name = "a flamer's Brittleness renews at 19", check = Checks.rules, path = RENEWALS,
		edits = { { "local REND_BURN = { ANY_HIT, from = 20, blessing = true }", "local REND_BURN = { ANY_HIT, from = 19 }" } } },
	{ name = "Brittleness renews below its cap", check = Checks.rules, path = RENEWALS,
		edits = { { "arc_grenade_chain_jump_damage = { ANY_HIT, from = 16,", "arc_grenade_chain_jump_damage = { ANY_HIT, from = 15," } } },
	{ name = "every arc grenade makes brittle", check = Checks.rules, path = RENEWALS,
		edits = { { "from = 16, special_rule = \"cryptic_arc_grenade_gives_brittleness\" }", "from = 16 }" } } },
	{ name = "a talent's special rule is not read", check = Checks.rules, path = RENEWALS,
		edits = { { "return has_special_rule and has_special_rule(extension, special_rule) == true", "return false" } } },
	{ name = "the drone's pulse is a DoT's tick", check = Checks.rules, path = RENEWALS,
		edits = { { "elite = true,\n\t\t\tbuff = true },", "elite = true }," } } },
	{ name = "a bleed's ticks are never the weapon's", check = Checks.rules, path = RENEWALS,
		edits = { { "bleeding = { ANY_HIT, from = 16, blessing = true, buff = true }", "bleeding = REND" } } },
	{ name = "every bleed is the weapon's", check = Checks.rules, path = RENEWALS,
		edits = { { "if entry.attack_type == \"buff\" and not blessings.bleeds then", "if false then" } } },
	{ name = "the crowbar's push follow-up counts", check = Checks.rules, path = RENEWALS,
		edits = { { "entry.damage_profile.name ~= \"light_crowbar_tank\" and\n", "\n" } } },
	{ name = "the drone makes everyone brittle", check = Checks.rules, path = RENEWALS,
		edits = { { " and (not rule.elite or is_elite(entry.attacked_unit))\n", "\n" } } },
	{ name = "every dog's pounce makes brittle", check = Checks.rules, path = RENEWALS,
		edits = { { "from = 16, talent = \"adamant_dog_applies_brittleness\" }", "from = 16 }" } } },
	{ name = "an item is read at every hit", check = Checks.blessings, path = RENEWALS,
		edits = { { "\tITEMS[item] = blessings\n", "" } } },
	{ name = "a player's first weapon is kept", check = Checks.blessings, path = RENEWALS,
		edits = { { "\tlocal blessings = ITEMS[item] or read_item(item)\n",
			"\tlocal blessings = ITEMS[unit] or read_item(item)\n\n\tITEMS[unit] = blessings\n" } } },
	{ name = "an item without a matching blessing is read at every hit", check = Checks.blessings, path = RENEWALS,
		edits = { { "\tITEMS[item] = blessings\n", "\tITEMS[item] = blessings ~= NOTHING and blessings or nil\n" } } },
	{ name = "the items outlive the session", check = Checks.blessings, path = RENEWALS,
		edits = { { "\ttable_clear(BOSS_STATES)\n\ttable_clear(ITEMS)\n", "\ttable_clear(BOSS_STATES)\n" } } },
	{ name = "the game's data is loaded for every item", check = Checks.blessings, path = RENEWALS,
		edits = { { "\tif not TRAIT_TEMPLATES then\n", "\tif true then\n" } } },
	{ name = "a weapon is read for a hit that is none of it", check = Checks.blessings, path = RENEWALS,
		edits = { { "\tif OTHER[entry.damage_profile] then\n\t\treturn false\n\tend\n", "" },
			{ "\tlocal takes = blessing.takes\n", "\tlocal takes = blessing.takes\n\n\tif OTHER[entry.damage_profile] then\n\t\treturn false\n\tend\n" } } },
	{ name = "an item without traits is an error", check = Checks.blessings, path = RENEWALS, raises = true,
		edits = { { "local traits = item.traits or NOTHING", "local traits = item.traits" } } },
	{ name = "a tier the trait does not have falls back to the template", check = Checks.blessings, path = RENEWALS,
		edits = { { "for tier = trait.rarity or 1, 1, -1 do", "for tier = trait.rarity or 1, trait.rarity or 1, -1 do" } } },
	{ name = "master items that are not there are read", check = Checks.blessings, path = RENEWALS, raises = true,
		edits = { { "MASTER_ITEMS.get_cached() or NOTHING", "MASTER_ITEMS.get_cached()" } } },
	{ name = "a trait the game no longer has is read", check = Checks.rules, path = RENEWALS, raises = true,
		edits = { { "trait_item and rawget(TRAIT_TEMPLATES, trait_item.trait)", "rawget(TRAIT_TEMPLATES, trait_item.trait)" } } },

	-- Errors.
	{ name = "an error in a question about an attacker reaches the HUD", check = Checks.errors, path = RENEWALS, raises = true,
		edits = { { "local ok, fits = pcall(asked, rule, entry, n)", "local ok, fits = true, asked(rule, entry, n)" } } },
	{ name = "the questions go on after an error", check = Checks.errors, path = RENEWALS,
		edits = { { "\tATTACKERS_OFF = true\n", "" } } },
	{ name = "an error in a question turns every rule off", check = Checks.errors, path = RENEWALS,
		edits = { { "\tATTACKERS_OFF = true\n", "\tATTACKERS_OFF, BY_PROFILE = true, {}\n" } } },
	{ name = "damage profiles that cannot be loaded are an error", check = Checks.errors, path = RENEWALS, raises = true,
		edits = { { "local ok, profiles = pcall(DAMAGE_PROFILES)", "local ok, profiles = true, DAMAGE_PROFILES()" } } },
	{ name = "the reports of a frame with an error are read again", check = Checks.records, path = RECORDS,
		edits = { { "\tst.ring_idx = write_index\n\n\tfor _ = 1, count do\n", "\tfor _ = 1, count do\n" },
			{ "\t\tidx = idx % RING_SIZE + 1\n\tend\n", "\t\tidx = idx % RING_SIZE + 1\n\tend\n\n\tst.ring_idx = write_index\n" } } },

	-- A removal.
	{ name = "a removal keeps the hits", check = Checks.drains, path = STATUS,
		edits = { { "hits[slot] = hits[slot] and now and now - duration or false\n", "" } } },
	{ name = "a hit after a removal counts at once", check = Checks.drains, path = STATUS,
		edits = { { "hit_wait[slot] = now and now + S_INTERVAL[s] + REMOVAL_SLACK or false", "hit_wait[slot] = false" } } },
	{ name = "the wait is as short as an interval", check = Checks.drains, path = STATUS,
		edits = { { "now + S_INTERVAL[s] + REMOVAL_SLACK or false", "now + S_INTERVAL[s] - 0.05 or false" } } },
	{ name = "every source waits for Burn's interval", check = Checks.drains, path = STATUS,
		edits = { { "now + S_INTERVAL[s] + REMOVAL_SLACK or false", "now + 0.5 + REMOVAL_SLACK or false" } } },
	{ name = "a hit in the wait is forgotten", check = Checks.drains, path = STATUS,
		edits = { { "\t\t\t\t\t\twindow = 0\n\t\t\t\t\telse\n\t\t\t\t\t\thit = false\n",
			"\t\t\t\t\t\twindow = 0\n\t\t\t\t\telse\n\t\t\t\t\t\thit, st.hits[slot] = false, false\n" } } },
	{ name = "the wait never ends", check = Checks.drains, path = STATUS,
		edits = { { "elseif not wait or now >= wait then", "elseif not wait then" } } },
	{ name = "a stack gained leaves the wait", check = Checks.drains, path = STATUS,
		edits = { { "seen_start[slot], hit_wait[slot] = start or false, false\n", "seen_start[slot] = start or false\n" } } },
	{ name = "a new copy with fewer stacks is a removal", check = Checks.drains, path = STATUS,
		edits = { { "\t\t\t\tif start ~= seen_start[slot] then\n",
			"\t\t\t\tif start ~= seen_start[slot] and stacks >= seen_n[slot] then\n" } } },
	{ name = "a reused state keeps its wait", check = Checks.drains, path = STATUS,
		edits = { { "hits[slot], seen_n[slot], seen_start[slot], hit_wait[slot] = false, 0, false, false",
			"hits[slot], seen_n[slot] = false, 0" } } },
	{ name = "the removals are not counted from poll to poll", check = Checks.drains, path = STATUS,
		edits = { { "seen_n[slot], wait = stacks, hit_wait[slot]",
			"seen_n[slot], wait = math.max(stacks, seen_n[slot]), hit_wait[slot]" } } },
	{ name = "a late report of a stack gained makes a drain's window longer", check = Checks.drains, path = STATUS,
		edits = { { "window <= 0 and kind == 1)", "window <= 0)" } } },
	{ name = "a window's stack less is a removal", check = Checks.drains, path = STATUS,
		edits = { { "elseif stacks < seen_n[slot] and kind == 2 then", "elseif stacks < seen_n[slot] then" },
			{ "now + S_INTERVAL[s] + REMOVAL_SLACK or false", "now + (S_INTERVAL[s] or 0) + REMOVAL_SLACK or false" } } },
	{ name = "a removal makes a joined copy known", check = Checks.drains, path = STATUS,
		edits = { { "hits[slot] = hits[slot] and now and now - duration or false", "hits[slot] = now and now - duration or false" } } },
	{ name = "a removal makes a joined copy unknown again", check = Checks.drains, path = STATUS,
		edits = { { "hits[slot] = hits[slot] and now and now - duration or false", "hits[slot] = false" } } },
	{ name = "a joined copy in the wait is unknown", check = Checks.drains, path = STATUS,
		edits = { { "\t\t\t\t\telseif joined then\n\t\t\t\t\t\twindow = 0\n", "" } } },
	{ name = "a joined copy in the wait counts from its arrival", check = Checks.drains, path = STATUS,
		edits = { { "\t\t\t\t\telseif joined then\n\t\t\t\t\t\twindow = 0\n", "\t\t\t\t\telseif joined then\n" } } },
	{ name = "a held drain turns to ?", check = Checks.drains, path = STATUS,
		edits = { { "kind == 2 and cap == 1 and interval + REMOVAL_SLACK", "kind == 2 and interval + REMOVAL_SLACK" } } },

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
	{ name = "the game's traits and items do not reach the rules", check = Checks.records, path = CORE, raises = true,
		edits = { { "\t\t\trequire(\"scripts/backend/master_items\"), BuffTemplates\n",
			"\t\t\trequire(\"scripts/backend/master_items\")\n" } } },
	{ name = "a wipe keeps the session's boss bars", check = Checks.records, path = RECORDS,
		edits = { { "\tst.Renewals.reset()\n\n\tst.bound = false\n", "\n\tst.bound = false\n" } } },

	{ name = "a boss bar's state is never entered", check = Checks.boss, path = CORE,
		edits = { { "\t\t\tBOSS_STATES[unit] = state\n", "" } } },
	{ name = "a unit keeps its first target's state", check = Checks.boss, path = CORE,
		edits = { { "BOSS_STATES[unit] = state\n",
			"BOSS_STATES[unit] = BOSS_STATES[unit] or state\n" } } },
	{ name = "the attacker's extensions are not found", check = Checks.boss, path = CORE,
		edits = { { "\thas_extension = ScriptUnit_has_extension,\n",
			"\thas_extension = function()\n\t\treturn nil\n\tend,\n" } } },
	{ name = "a boss bar's state is entered once", check = Checks.boss, path = CORE,
		edits = { { "\t\t\tBOSS_STATES[unit] = state\n", "\t\t\tBOSS_STATES[unit] = state.polls == 1 and state or nil\n" } } },
}

return Checks
