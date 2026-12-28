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
-- Element part, moving: the same fight with every enemy on the walk, so that the healthbars, of which the
-- nearest lies on top, change places in every frame and are in and out of view.
--
-- Element part, covered: 80 records and 40 candidates before the camera with Fade healthbars behind other enemies on
-- (#192): the looks, five a second, and the fades, with tags and the player's own hits; the walk is slow enough for
-- three looks in a row.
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
-- with the element, a camera that looks away for 5 s in every 20, so numbers count down and run out unseen, and none at
-- all for another 7.5 s, in which nothing is drawn and no number counts down: records go back to the
-- candidates with their numbers, and those numbered candidates are hit (and come back) or die,
-- and once the camera is back their numbers count down and run out. A number the pool makes is event-rate; the
-- element's pool must make none after the warm-up, as numbers there run out. The records alone
-- never draw, so their numbers never run out and the pool grows with every hit: those bytes are
-- counted apart.
--
-- The element's records make a DPS report's text at each death (the runtime's draws_dps), and so do
-- the records alone in the churn with numbers: a string per death, at event rate, also counted
-- apart; the deaths in the measured frames must have made some.
--
-- The churn with the indicators runs once more with the setting Warn before effects end on (#160), so that the
-- polls also start and end the warnings of Skullcrusher and Phosphor Burn, and the element's icons pulse.

local FRAMES = 1000

local function world(t, options)
	local World = dofile(t.root .. "tests/Healthbars/support/records_world.lua")

	return World.new(t, options)
end

-- The same reports every frame: a 0-damage hit on each of a few records and candidates (a shield
-- block or a staggered hit), written into the ring without a table per call.
local REPORT = { attacker = "player", attack_type = "melee" }
local TEAMMATE_REPORT = { attacker = "teammate", attack_type = "melee" }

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

-- `moving`: every enemy walks on an ellipse of its own around a point that goes to and fro in front of the camera,
-- many of them past its reach or its side, so that the records drawn change their order, their number and with it
-- their share of the layers (HealthbarsDraw.lua's draw_nearest) from frame to frame.
-- `covered`: the setting Fade healthbars behind other enemies on, in a fight of its own (covered_frames).
local function measure_element(t, is_server, moving, covered)
	local RWorld = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua")
	local w = RWorld.new(t, {
		is_server = is_server,
		natives = "reusing",
		settings = { show_bar = true, show_dps = true, post_kill_display_duration = 2, dps_report_duration = 3,
			fade_covered_healthbars = covered == true, covered_healthbar_opacity = 40 },
	})
	local units = {}

	for i = 1, 120 do
		units[i] = w:spawn({ shield = i % 10 == 0 and { 100, 100 } or nil })

		-- Every enemy has a list of tag ids, every twelfth a tag in it.
		if covered then
			w:tag(units[i], i % 12 == 0)
		end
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

	-- Changes of place: over the frames, the drawn records that lie on another number of records than in the
	-- frame before.
	local drawing, n_changes, fewest, most = w.runtime.drawing, 0, math.huge, 0
	local places = {}

	for i = 1, #w.st.recs do
		places[w.st.recs[i]] = -1
	end

	-- The healthbars that turned towards faded or full over the frames, and the frames with one between the two.
	local n_turns, n_between = 0, 0
	local turned = {}

	for i = 1, #w.st.recs do
		turned[w.st.recs[i]] = false
	end

	-- The covered fight's frames: a slow walk, a teammate's hits, and one of the player's own every 50 frames.
	local function covered_frames(frames)
		for frame = 1, frames do
			local now = w.t * 0.25

			for i = 1, #units do
				local p = w.positions[units[i]]
				local angle = now * (1 + i % 5 * 0.3) * (i % 2 == 0 and 1 or -1) + i

				p[1] = (1 + i % 5) * math.cos(angle)
				p[2] = 12 + (3 + i % 8) * math.sin(angle)
			end

			w:report(units[frame * 7 % 120 + 1], TEAMMATE_REPORT)

			if frame % 50 == 0 then
				w:report(units[frame * 13 % 120 + 1], REPORT)
			end

			w:frame(1 / 144)

			local between = false

			for i = 1, w.st.n_recs do
				local e = w.st.recs[i]

				between = between or e.cov_p > 0 and e.cov_p < 1

				if e.cov ~= turned[e] then
					turned[e] = e.cov
					n_turns = n_turns + 1
				end
			end

			n_between = n_between + (between and 1 or 0)
		end
	end

	-- The steady fight's frames, one by one, each after a step of every enemy.
	local function moving_frames(frames)
		for _ = 1, frames do
			local now = w.t
			local centre = 15 + 13 * math.sin(2 * now)

			for i = 1, #units do
				local p = w.positions[units[i]]
				local angle = now * (1 + i % 7 * 0.4) * (i % 2 == 0 and 1 or -1) + i

				p[1] = (2 + i % 9) * math.cos(angle)
				p[2] = centre + (3 + i % 11) * math.sin(angle)
			end

			steady_frames(w, units, 1)

			for i = 1, w.st.n_recs do
				local e = w.st.recs[i]

				if e.in_view and e.place ~= places[e] then
					places[e] = e.place
					n_changes = n_changes + 1
				end
			end

			fewest, most = math.min(fewest, drawing.n_drawn), math.max(most, drawing.n_drawn)
		end
	end

	local run = covered and covered_frames or moving and moving_frames or function(frames)
		steady_frames(w, units, frames)
	end

	run(2500)
	t.eq(w.st.n_recs, 80)
	t.eq(w.st.n_cands, 40)

	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	run(10)
	n_changes, fewest, most = 0, math.huge, 0
	n_turns, n_between = 0, 0

	local before = heap_bytes()
	local gui_calls = w.n_gui
	local looks = w.runtime.cover.look
	local results = w.runtime.sight.n_results
	local reports = w.st.n_reports

	run(FRAMES)

	local after = heap_bytes()

	collectgarbage("restart")

	t.eq(w.st.n_recs, 80)
	t.eq(drawing.nearest, true, "the nearest on top")

	-- 6.9 s: a look every 29 frames, or none.
	t.eq(w.runtime.cover.look - looks >= 34, covered == true, "looks: " .. w.runtime.cover.look - looks)

	if covered then
		t.ok(n_turns >= 40 and n_between >= FRAMES / 2, n_turns .. " turns, " .. n_between .. " frames with a fade")
	end

	if moving then
		t.ok(n_changes >= 5 * FRAMES, "healthbars that changed places over the frames: " .. n_changes)
		-- From the largest share of the layers, with up to 16 bars, to the smallest, from 28 on.
		t.ok(fewest <= 16 and most > 29, string.format("%d to %d bars drawn a frame", fewest, most))
	elseif covered then
		fewest = 40
	else
		t.eq(w.runtime.n_drawn, 80 - 27, "the bars without a wall in front are drawn")
	end

	t.ok(w.n_gui - gui_calls >= FRAMES * 2 * ((moving or covered) and fewest or 80 - 27), "the frames drew")
	t.ok(w.runtime.sight.n_results - results >= FRAMES, "the frames cast rays and took their results")
	t.eq(w.st.n_reports - reports, covered and FRAMES + FRAMES / 50 or 4 * FRAMES, "the frames read reports")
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
-- With `look_away`, of every 600 frames the camera looks away from every enemy for 150 and is gone for the 225 after them,
-- and a second hit two frames after each hit merges into its number.
--
-- With `status`, every enemy carries Bleed at its cap, Skullcrusher counting down in Time (s), Focus
-- Target, 5 stacks of Sanctification, 6 of Chordclaw Bleed and Phosphor Burn, those three in Time (s)
-- as drains (support/fake_buff_extension.lua): Bleed refreshed at its cap
-- every 30 frames, before it runs out, Sanctification's 1 s started again every 15, and
-- Skullcrusher's, Chordclaw Bleed's and Phosphor Burn's time left started again every 120 (the same
-- texts come back; Phosphor Burn at 8 of its 20 s). On a client the buff extensions follow a client's
-- rules (their _is_server), its copies stay when they run out, as a client's do until the server's
-- removal arrives, and every other enemy's Chordclaw Bleed and Phosphor Burn are started again only
-- every 600 frames, so they outlast their windows: Chordclaw Bleed holds what its stacks still need,
-- and Phosphor Burn's time turns to "?". The records poll them (R3): due polls, slot
-- writes at every countdown step, corpses polled through the post-kill time, the post-kill hide, and
-- released entries' states and slot caches reused by the next spawn; every 500th frame a settings
-- revision rewrites every lane member's slots, and every 150th one enemy is staggered for 1 s. The
-- indicators keep records visible (draws_status): every third enemy loses its buffs for 400
-- frames in every 600, so its record shows for its window, fades and goes back to the candidates between its
-- hits, and a poll promotes it when they come back. The buff extension makes new buff instances then,
-- as the game's does at an add; churn.buff_bytes counts their bytes.
local STATUS_REFRESH = { "bleed", "increase_damage_received_while_staggered", "veteran_improved_tag_debuff", "holy",
	"bleed_long", "phosphor_burn" }
local STATUS_STACKS = { 16, 2, 1, 5, 6, 1 }

local function new_churn(w, units, shielded, revive, look_away, status)
	local churn = {
		w = w,
		units = units,
		shielded = shielded,
		revive = revive,
		look_away = look_away,
		camera = w.camera,
		status = status == true,
		-- With `status` on a client: windows outlasted (above).
		tails = status == true and not w.is_server,
		frame = 0,
		dead_at = {},
		-- Frames in which some record was fading, dying or animating its bar.
		fading = 0,
		dying = 0,
		animating = 0,
		-- Bars, texts and status slots drawn, over the frames; then, over the frames with a camera, numbered candidates and
		-- records out of view with numbers, which only count down.
		bars = 0,
		texts = 0,
		slots = 0,
		members = 0,
		unseen = 0,
		-- With `status`: the enemies whose buffs are taken away now, and the bytes of the buff
		-- instances made when they come back.
		off = {},
		buff_bytes = 0,
		-- With the warnings: the records with one over the frames, and how often one's first or last came.
		warned = 0,
		warnings = 0,
		was_warned = {},
	}

	for i = 1, #units do
		churn.dead_at[i] = false
		churn.off[i] = false
		churn.was_warned[units[i]] = false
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

	if churn.look_away and f % 75 == 0 then
		local phase = f % 600

		churn.camera.pos[2] = (phase == 150 or phase == 225) and 100 or 0
		w.camera = (phase < 300 or phase >= 525) and churn.camera
	end

	if churn.status then
		local off = churn.off

		for i = 3, n, 3 do
			local phase = (f + i * 37) % 600

			if phase == 0 or phase == 400 then
				local ext = w:buff_ext(units[i])

				if phase == 0 then
					for k = 1, #STATUS_REFRESH do
						ext:remove(STATUS_REFRESH[k], STATUS_STACKS[k])
					end
				else
					local before = collectgarbage("count")

					for k = 1, #STATUS_REFRESH do
						ext:add(STATUS_REFRESH[k], w.t, STATUS_STACKS[k])
					end

					churn.buff_bytes = churn.buff_bytes + (collectgarbage("count") - before) * 1024
				end

				off[i] = phase == 0
			end
		end

		-- Bleed (1.5 s, at its cap: a renewal), Sanctification (1 s) and the two long DoTs are
		-- refreshed before they run out, so no buff instance is made in the frames.
		if f % 15 == 0 then
			local t = w.t

			for i = 1, n do
				if not off[i] then
					local ext = w:buff_ext(units[i])

					ext:set_progress(STATUS_REFRESH[4], 1, t)

					if f % 30 == 0 then
						ext:add(STATUS_REFRESH[1], t, 1)
					end

					if f % 120 == 0 then
						ext:set_progress(STATUS_REFRESH[2], 1, t)

						if not churn.tails or i % 2 == 1 or f % 600 == 0 then
							ext:set_progress(STATUS_REFRESH[5], 1, t)
							ext:set_progress(STATUS_REFRESH[6], 0.4, t)
						end
					end
				end
			end
		end

		if f % 500 == 0 then
			churn.revise(f)
		end

		if f % 150 == 0 then
			w.env.mod._stagger_end_times[units[(f / 150 * 13) % n + 1]] = w.t + 1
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
	local unseen = 0

	for i = 1, st.n_recs do
		local e = st.recs[i]

		if e.n_num > 0 and not e.in_view then
			unseen = unseen + 1
		end

		fading = fading or e.fade >= 0
		dying = dying or e.dying
		animating = animating or not e.settled

		if e.status then
			local warned = e.status.warned

			churn.warned = churn.warned + (warned and 1 or 0)

			if warned ~= churn.was_warned[e.unit] then
				churn.was_warned[e.unit] = warned
				churn.warnings = churn.warnings + 1
			end
		end
	end

	churn.fading = churn.fading + (fading and 1 or 0)
	churn.dying = churn.dying + (dying and 1 or 0)
	churn.animating = churn.animating + (animating and 1 or 0)

	local runtime = w.runtime

	if runtime then
		churn.bars = churn.bars + runtime.n_drawn
		churn.texts = churn.texts + runtime.n_texts
		churn.slots = churn.slots + runtime.n_grid_icons + runtime.n_grid_texts

		if w.camera then
			churn.members = churn.members + st.n_numc
			churn.unseen = churn.unseen + unseen
		end
	end
end

local function churn_frames(churn, frames)
	for _ = 1, frames do
		churn_frame(churn)
	end
end

-- Spawns 60 enemies (every 10th with a shield) and builds the churn. `element` runs the whole
-- element through a HUD (support/runtime_world.lua) instead of the records alone; `numbers` turns
-- the damage numbers on; `status` the DoT and debuff indicators (new_churn); `warn` the warnings before
-- their effects end, 3 s before; `text_settings` the texts' settings (increment 18b).
local function churn_world(t, is_server, element, numbers, status, warn, text_settings)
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
		polls_status = status == true,
		draws_status = status == true,
		buffs = status == true,
	}

	if status then
		for _, kind in ipairs({ "bleed", "skullcrusher", "damage_taken", "stagger", "sanctification", "chordclaw_bleed",
			"phosphor_burn" }) do
			options.settings[kind] = true
		end

		options.settings.skullcrusher_display = "time"
		options.settings.sanctification_display = "time"
		options.settings.chordclaw_bleed_display = "time"
		options.settings.phosphor_burn_display = "time"
		options.settings.expiry_warning = warn == true
		options.settings.expiry_warning_seconds = 3
		options.features = { show_dots = true, show_debuffs = true }
	end

	for id, value in pairs(text_settings or {}) do
		options.settings[id] = value
	end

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

	local churn = new_churn(w, units, shielded, revive, look_away, status)

	w.width_units = units

	if status then
		for i = 1, #units do
			-- A client's: its rules, and copies that stay at progress 0 (see new_churn).
			if not is_server then
				local ext = w:buff_ext(units[i])

				ext._is_server, ext._expire = false, false
			end

			w:add_buff(units[i], "bleed", 16)
			w:add_buff(units[i], "increase_damage_received_while_staggered", 2)
			w:add_buff(units[i], "veteran_improved_tag_debuff", 1)
			w:add_buff(units[i], "holy", 5)
			w:add_buff(units[i], "bleed_long", 6)
			w:add_buff(units[i], "phosphor_burn", 1)
		end

		-- A settings revision as Healthbars.lua's on_setting_changed makes it, one that changes no
		-- value: the core's cache and revision, then the snapshot.
		churn.revise = function()
			w.template.on_settings_changed()

			if element then
				w.runtime.refresh_cfg()
			else
				w.Records.read_settings(w.cfg, w.env.mod)
			end
		end

	end

	return w, churn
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

-- A slot cache makes a slot record the first time a write places that many slots (Layout's
-- write_overhead), at event rate: here when an enemy is staggered, a slot more than before. This
-- wrapper counts the bytes of the writes that made one. Returns the counter and a function that puts
-- the original back.
local function count_slot_record_bytes(Layout)
	local counter = { bytes = 0, writes = 0 }
	local write_overhead = Layout.write_overhead

	Layout.write_overhead = function(cache, state, grid, label_row, revision)
		local before, made = collectgarbage("count"), cache and cache.made or 0
		local n = write_overhead(cache, state, grid, label_row, revision)

		if cache and cache.made > made then
			counter.bytes = counter.bytes + (collectgarbage("count") - before) * 1024
			counter.writes = counter.writes + 1
		end

		return n
	end

	return counter, function()
		Layout.write_overhead = write_overhead
	end
end

-- A drag of the healthbars' width slider at its worst: another width in every frame, each saved as
-- Healthbars.lua's on_setting_changed does, with bars, numbers, labels and slots in view (in the game the
-- options hide the healthbars, so only the last one is applied). The first pass over the slider's 21 steps
-- makes one slot grid each; after it nothing is made. The same frames run first at one width, so that the
-- text of every number the indicators count down to is made already (a string is made once).
local function measure_width_drag(t, is_server)
	local where = is_server and "host" or "client"

	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)

	local function run(dragged)
		local w = churn_world(t, is_server, true, true, true)
		local st, settings = w.st, w.env.settings

		for i = 1, 20 do
			w:hit(w.width_units[i], 100)
		end

		w:run(1)

		local step = 0

		local function frames(n, drag)
			for _ = 1, n do
				step = step % 21 + 1
				settings.healthbar_width_scale = drag and 45 + 5 * step or 100
				w.template.on_settings_changed()
				w.runtime.refresh_cfg()
				w:frame()
			end
		end

		frames(50, false)

		local start = heap_bytes()

		frames(21, dragged)

		local first_pass, repacks = heap_bytes() - start, st.n_repacks

		start = heap_bytes()
		frames(210, dragged)

		return heap_bytes() - start, first_pass, st.n_repacks - repacks, w.runtime.n_drawn
	end

	run(false)

	local later, first_pass, repacks, drawn = run(true)

	collectgarbage("restart")
	t.ok(drawn >= 20, where .. ": bars drawn")
	t.ok(repacks >= 210 * 20, where .. ": the slots of every bar written at every width")
	t.eq(later, 0, where .. ": bytes in 210 frames of a drag")
	t.ok(first_pass > 0 and first_pass < 32 * 1024, where .. ": the first pass made " .. first_pass .. " bytes")
end

local function measure_churn(t, is_server, element, numbers, status, warn, text_settings)
	local w, churn = churn_world(t, is_server, element, numbers, status, warn, text_settings)
	local st = w.st
	local bar_logic, restore = count_bar_logic_bytes(st.HudHealthBarLogic)
	local number_bytes, restore_numbers = count_number_bytes(st.Numbers)
	local dps, restore_dps = count_dps_bytes(st)
	local slot_records, restore_slots = count_slot_record_bytes(st.Layout)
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
	local slots_before = slot_records.bytes
	local localized = w.n_localize
	local promotions, demotions, releases = st.n_promotions, st.n_demotions, st.n_releases
	local fading, dying, animating = churn.fading, churn.dying, churn.animating
	local added, merged, created = pool.n_added, pool.n_merged, pool.n_created
	local numbered, bars, texts, slots = st.n_numbered, churn.bars, churn.texts, churn.slots
	local members, unseen = churn.members, churn.unseen
	local polls, repacks, states, created_entries = st.n_sticks, st.n_repacks, st.n_states, st.n_created
	local poll_promotions, poll_windows, buff_bytes = st.n_spromotions, st.n_swindows, churn.buff_bytes
	local warned, warnings = churn.warned, churn.warnings

	churn_frames(churn, FRAMES)

	local after = heap_bytes()
	local logic_bytes = bar_logic.bytes - logic_before
	local made_bytes = number_bytes.bytes - numbers_before
	local dps_bytes = dps.bytes - dps_before
	local slot_bytes = slot_records.bytes - slots_before
	local instance_bytes = churn.buff_bytes - buff_bytes

	collectgarbage("restart")
	restore()
	restore_numbers()
	restore_dps()
	restore_slots()

	local where = (element and "element, " or "records, ") .. (is_server and "host" or "client") ..
		(numbers and ", numbers" or "") .. (warn and ", warnings" or "") .. (text_settings and ", the texts' settings" or "")

	if text_settings then
		-- The settings reached the draw and the numbers.
		t.eq(w.runtime.cfg.texts.limit, text_settings.damage_number_limit, where)
		t.eq(w.runtime.drawing.texts.sizes[1], text_settings.damage_number_normal_size / 100, where)

		for i = 1, st.n_recs do
			t.ok(st.recs[i].n_num <= text_settings.damage_number_limit, where .. ": " .. st.recs[i].n_num .. " numbers on an enemy")
		end
	end

	if warn then
		t.ok(churn.warned - warned >= FRAMES, where .. ": records with a warning over the frames: " .. churn.warned - warned)
		t.ok(churn.warnings - warnings >= 200, where .. ": warnings that began or ended: " .. churn.warnings - warnings)
	else
		t.eq(churn.warned, 0, where .. ": no warning")
	end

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
			t.ok(churn.members - members >= 100, where .. ": numbered candidates that counted down: " .. churn.members - members)
			t.ok(churn.unseen - unseen >= 1000, where .. ": records out of view that counted down: " .. churn.unseen - unseen)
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

	if status then
		t.ok(st.n_sticks - polls >= 60 * FRAMES * CHURN_DT * 10 * 0.8, where .. ": due polls")
		t.ok(st.n_repacks - repacks >= 1000, where .. ": slot writes")
		t.ok(st.n_states - states >= 5, where .. ": states made again, from the spares")
		t.eq(st.n_created, created_entries, where .. ": no entry made")
		t.ok(st.n_spromotions - poll_promotions >= 5, where .. ": promotions by a poll")
		t.ok(st.n_swindows - poll_windows >= 10, where .. ": windows opened by a poll")

		if element then
			t.ok(churn.slots - slots >= FRAMES, where .. ": status slots drawn in the measured frames")
		end

		-- Skullcrusher counts down in Time (s) on the live enemies, and the drains of Sanctification and
		-- Chordclaw Bleed show their times (the timer model): exact on the host, estimates on a client,
		-- where some Chordclaw Bleeds hold their 6 x 0.375 s and some Phosphor Burns that ran out show "?".
		local counting, sanctified, bleeding, held, unknown = 0, 0, 0, 0, 0
		local sign = is_server and 1 or -1

		for i = 1, #churn.units do
			local e = st.by_unit[churn.units[i]]
			local state = e and e.status

			for k = 1, state and state.n or 0 do
				local entry = state.list[k]
				local id = st.Status.IDS[entry]
				local time = state.time[entry]

				if id == "skullcrusher" and time then
					counting = counting + 1
				elseif id == "sanctification" and type(time) == "number" and time * sign > 0 then
					sanctified = sanctified + 1
				elseif id == "chordclaw_bleed" and type(time) == "number" and time * sign > 0 then
					bleeding = bleeding + 1
					held = held + (time == -2.25 and 1 or 0)
				elseif id == "phosphor_burn" and time == true then
					unknown = unknown + 1
				end
			end
		end

		t.ok(counting >= 40, where .. ": Skullcrusher counting down on " .. counting .. " enemies")
		t.ok(sanctified >= 40, where .. ": Sanctification in Time (s) on " .. sanctified .. " enemies")
		t.ok(bleeding >= 40, where .. ": Chordclaw Bleed in Time (s) on " .. bleeding .. " enemies")

		if not is_server then
			t.ok(held >= 5, where .. ": Chordclaw Bleed held on " .. held .. " enemies")
			t.ok(unknown >= 5, where .. ": Phosphor Burn unknown on " .. unknown .. " enemies")
		end
	else
		t.eq(st.n_states, 0, where .. ": no status state")
	end

	-- The runtime's records make the DPS reports; the records alone with the numbers' churn only.
	if element or numbers then
		t.ok(dps.calls - dps_calls >= 5, where .. ": DPS reports made")
	else
		t.eq(dps.calls, 0, where .. ": no DPS report made without the renderer's draws_dps")
	end

	t.eq(after - before - logic_bytes - made_bytes - dps_bytes - slot_bytes - instance_bytes, 0, where ..
		": bytes allocated in " .. FRAMES .. " frames outside HudHealthBarLogic (" .. logic_bytes .. " inside it), " ..
		"the numbers the pool made (" .. made_bytes .. "), the DPS reports' texts (" .. dps_bytes .. "), the slot " ..
		"records made (" .. slot_bytes .. ") and the buff instances of the test's buff extensions (" ..
		instance_bytes .. ")")
end

-- The texts' settings of the churn that has them: sizes, colours, the small animation and two damage numbers for an
-- enemy at most.
local TEXTS = {
	damage_number_animation = "small", damage_number_limit = 2, damage_number_normal_size = 70,
	damage_number_critical_size = 150, damage_number_weakspot_color = { 120, 255, 255, 0 }, info_label_size = 60,
	dps_report_color = { 200, 180, 180, 180 },
}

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

	{ "element: 1,000 frames in which the enemies walk and their healthbars change places allocate nothing on the host", function(t)
		measure_element(t, true, true)
	end },

	{ "element: 1,000 frames in which the enemies walk and their healthbars change places allocate nothing on a client", function(t)
		measure_element(t, false, true)
	end },

	{ "element: 1,000 frames with Fade healthbars behind other enemies on and 120 enemies in each other's way allocate nothing on the host (#192)", function(t)
		measure_element(t, true, false, true)
	end },

	{ "element: 1,000 frames with Fade healthbars behind other enemies on and 120 enemies in each other's way allocate nothing on a client (#192)", function(t)
		measure_element(t, false, false, true)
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

	{ "element: the churn with damage numbers, their sizes, colours and a limit of two allocates nothing (host, increment 18b)", function(t)
		measure_churn(t, true, true, true, nil, nil, TEXTS)
	end },

	{ "element: the churn with damage numbers, their sizes, colours and a limit of two allocates nothing (client, increment 18b)", function(t)
		measure_churn(t, false, true, true, nil, nil, TEXTS)
	end },

	{ "records: the churn with R3's polls, slot writes, countdowns, hides and reused states allocates nothing (host)", function(t)
		measure_churn(t, true, false, false, true)
	end },

	{ "records: the churn with R3's polls, slot writes, countdowns, hides and reused states allocates nothing (client)", function(t)
		measure_churn(t, false, false, false, true)
	end },

	{ "element: the churn with R3's polls and drawn slots allocates nothing of its own (host)", function(t)
		measure_churn(t, true, true, false, true)
	end },

	{ "element: the churn with R3's polls and drawn slots allocates nothing of its own (client)", function(t)
		measure_churn(t, false, true, false, true)
	end },

	{ "records: the churn with R3's polls and the warnings before effects end allocates nothing (host, #160)", function(t)
		measure_churn(t, true, false, false, true, true)
	end },

	{ "records: the churn with R3's polls and the warnings before effects end allocates nothing (client, #160)", function(t)
		measure_churn(t, false, false, false, true, true)
	end },

	{ "element: the churn with R3's polls and pulsing icons allocates nothing of its own (host, #160)", function(t)
		measure_churn(t, true, true, false, true, true)
	end },

	{ "element: the churn with R3's polls and pulsing icons allocates nothing of its own (client, #160)", function(t)
		measure_churn(t, false, true, false, true, true)
	end },

	{ "element: a drag of the width slider makes one slot grid a step and then nothing (host)", function(t)
		measure_width_drag(t, true)
	end },

	{ "element: a drag of the width slider makes one slot grid a step and then nothing (client)", function(t)
		measure_width_drag(t, false)
	end },
}
