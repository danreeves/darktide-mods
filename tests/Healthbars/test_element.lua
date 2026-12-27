-- Path R's HUD element (HudElementHealthbarsOverhead.lua) and its runtime (HealthbarsRuntime.lua):
-- the registration, in which HUDs the element exists, attach and detach, a client's hot-join mark
-- (increment 14), the warning before effects end (#160) from the poll to the drawn icon, the forwarding of
-- the element's update, draw and unit_died, the intake, the settings snapshot, the development knobs and the
-- HUD-created check. They run in support/runtime_world.lua's small game with the stand-in of
-- HudHealthBarLogic, so they need no copy of the game's source.

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

local function world(t, options)
	options = options or {}
	options.logic = options.logic or "stand_in"

	local RWorld = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua")

	return RWorld.new(t, options)
end

local function calls_of(w, kind)
	local n = 0

	for i = 1, #w.env.calls do
		if w.env.calls[i].kind == kind then
			n = n + 1
		end
	end

	return n
end

-- ---------------------------------------------------------------------------
-- Registration and validation
-- ---------------------------------------------------------------------------

test("the registration: the class, its file, the HUD scale and the world-marker element's groups", function(t)
	local w = world(t)
	local settings = w.runtime.element_settings
	local fields = {}

	for k, v in pairs(settings) do
		fields[k] = v
	end

	t.eq(type(fields.validation_function), "function")
	fields.validation_function = nil
	t.same(fields, {
		class_name = "HudElementHealthbarsOverhead",
		filename = "Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead",
		use_hud_scale = true,
		-- hud_elements_player.lua:275-285
		visibility_groups = { "alive", "communication_wheel", "player_in_danger_zone" },
	})
	t.eq(w.natives_calls, 0, "no engine function is read before the first HUD")
	t.eq(w.runtime.records, false, "no state is built before the first HUD")
end)

test("validation: missions and the Psykhanium get the element; hubs, the spectator HUD and a disabled mod don't", function(t)
	local w = world(t)
	local validate = w.runtime.element_settings.validation_function
	local player_params = { peer_id = "me", local_player_id = 1, enable_world_bloom = true }
	local expected = {
		coop_complete_objective = true,
		survival = true,
		expedition = true,
		default = true,
		prologue = true,
		training_grounds = true,
		shooting_range = true,
		hub = false,
		hub_singleplay = false,
		prologue_hub = false,
	}

	for name, created in pairs(expected) do
		w.game_mode_name = name
		t.eq(validate(player_params), created, name)
	end

	w.game_mode_name = "coop_complete_objective"
	-- ui_manager.lua:479-494
	t.eq(validate({ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 }), false,
		"spectator HUD")

	w.env.mod._enabled = false
	t.eq(validate(player_params), false, "disabled mod")
	w.env.mod._enabled = true

	w.G.Managers.state.game_mode = nil
	t.eq(validate(player_params), false, "no game mode yet counts as a hub")
end)

-- ---------------------------------------------------------------------------
-- The element class
-- ---------------------------------------------------------------------------

test("the element class is exempt from UIThrottle and has no begin_update or end_update, also after DMF loads it again", function(t)
	local w = world(t)
	local G = w.G
	local path = "Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua"
	local first = w.env:load(path)
	local second = w.env:load(path)

	t.eq(first, second, "class() keeps one table per name")
	t.eq(G.CLASSES.HudElementHealthbarsOverhead, second)
	t.eq(second._ui_throttle_exempt, true)
	t.eq(second.begin_update, nil)
	t.eq(second.end_update, nil)
	t.eq(type(G.CLASSES.HudElementBase.begin_update), "function", "the base class keeps its own")
	t.eq(second.super, G.CLASSES.HudElementBase)
end)

test("UIHud runs no begin_update, end_update or base draw for the element", function(t)
	local w = world(t)

	w:spawn()
	w:create_hud()
	w:frames(5)

	t.eq(calls_of(w, "HudElementBase.begin_update"), 0)
	t.eq(calls_of(w, "HudElementBase.end_update"), 0)
	t.eq(calls_of(w, "HudElementBase.update"), 0)
	t.eq(calls_of(w, "HudElementBase.draw"), 0)
end)

-- ---------------------------------------------------------------------------
-- Attach and detach
-- ---------------------------------------------------------------------------

test("a HUD creates the element: it attaches, scans the live enemies and gets a raycast object", function(t)
	local w = world(t)
	local a = w:spawn()
	local b = w:spawn()
	local disabled = w:spawn({ features = { enabled = false, show_healthbar = true, show_dps = true } })
	local dying = w:spawn()

	-- Spawned before any HUD: nothing is tracked yet.
	t.eq(w.runtime.has(a), false)
	w.G.HEALTH_ALIVE[dying] = nil

	local hud, element = w:create_hud()
	local runtime = w.runtime

	t.ok(element, "the element was created")
	t.eq(runtime.attached, element)
	t.eq(runtime.parent, hud)
	t.eq(element._draw_layer, 0)
	t.eq(w.natives_calls, 1)
	t.eq(runtime.has(a), true)
	t.eq(runtime.has(b), true)
	t.eq(runtime.has(disabled), false, "a disabled breed")
	t.eq(runtime.has(dying), false, "a unit whose health is gone")
	t.eq(w.st.n_cands, 2)
	t.eq(w.st.is_server, true)
	t.eq(w.game_mode.objects, 1)
	t.eq(runtime.sight.enabled, true)
	t.ok(w.behavior_refreshes >= 1, "the Psykhanium flags were brought up to date")

	-- The scan read them at once, as the resync's markers read their units when created.
	t.eq(w:entry(a).seeded, true)
	t.eq(w:entry(b).seeded, true)
	t.eq(w.st.n_seed, 0)
	w:frames(2)
	w:check_invariants(t)
end)

test("a hit on a scanned enemy before the HUD's first update opens its window, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { is_server = is_server })
		local hit, other = w:spawn(), w:spawn()

		-- Damage from before the HUD is the baseline.
		w:hit(other, 300, { no_report = true })
		w:create_hud()
		t.eq(w:entry(other).damage, 300)

		-- A teammate's hit, reported, before the element's first update.
		w:hit(hit, 100)
		w:frame()

		local where = is_server and "host" or "client"

		t.eq(w:entry(hit).state, w.Records.REC, where)
		t.ok(w:entry(hit).window > 4.9, where .. ": the window is open")
		t.eq(w:entry(other).state, w.Records.CAND, where .. ": damage before the HUD is no hit")

		-- An enemy that ensure adds is read at once too.
		local late = w:spawn({ no_hook = true })

		t.eq(w.runtime.ensure(late), true)
		t.eq(w:entry(late).seeded, true, where .. ": ensure")
	end
end)

test("destroying the HUD detaches: every entry goes, rays still on their way are ignored, no manager is kept", function(t)
	local w = world(t)
	local units = {}

	for i = 1, 4 do
		units[i] = w:spawn()
	end

	w:create_hud()
	w:frames(2)

	for i = 1, 4 do
		w:hit(units[i], 100)
	end

	-- The records are drawn and their first rays queued.
	w:frames(1)
	t.ok(w.game_mode.queued > 0, "rays were queued")

	local ctx = w.runtime.sight.ctx
	local pool_before = w.st.n_pool
	local drawing = w.runtime.drawing

	t.eq(w.st.session_manager, w.session_manager)
	t.eq(w.st.unit_spawner, w.unit_spawner)
	t.eq(drawing.gui, "hud gui")
	t.ok(drawing.camera_position, "the draw keeps the camera position for the rays")

	w:destroy_hud()
	t.eq(w.runtime.attached, false)
	t.eq(w.st.n_recs, 0)
	t.eq(w.st.n_cands, 0)
	t.eq(next(w.st.by_unit), nil)
	t.eq(w.st.n_pool, pool_before + 4)
	t.eq(ctx.destroyed, true)
	t.eq(w.event_manager:count("unit_died"), 0, "HudElementBase.destroy unregistered unit_died")

	-- Nothing of the finished game session or of the HUD's renderer is kept until the next HUD.
	t.eq(w.st.session_manager, false)
	t.eq(w.st.unit_spawner, false)
	t.eq(drawing.gui, false)
	t.eq(drawing.camera_position, false)

	-- The old rays come back: nothing changes.
	local ignored = w.runtime.sight.n_ignored

	w.game_mode:resolve_rays()
	t.eq(w.runtime.sight.n_ignored - ignored, 4)

	-- A new HUD starts again from the scan.
	w:create_hud()
	t.eq(w.st.n_cands, 4)
	t.eq(w.st.session_manager, w.session_manager)
	t.eq(w.st.unit_spawner, w.unit_spawner)
	t.eq(w.game_mode.objects, 2, "a new raycast object per HUD")
	t.eq(w.natives_calls, 1, "the engine functions are read once")
end)

test("a stale element does nothing, and its destroy leaves the new one attached", function(t)
	local w = world(t)
	local unit = w:spawn()
	local _, old = w:create_hud()
	local old_hud = w.hud

	-- A second HUD whose element attaches while the first was never destroyed.
	local _, new = w:create_hud()

	t.eq(w.runtime.attached, new)
	t.eq(#w.warnings, 1, "one warning about the replaced element")
	t.eq(w.runtime.has(unit), true, "the new element scanned again")

	local last_t = w.st.last_t

	old:update(1 / 60, 99)
	old:draw(1 / 60, 99, w.ui_renderer, w.render_settings)
	old:_on_unit_died(unit)
	t.eq(w.st.last_t, last_t, "the stale element's update did not run the records")
	t.eq(w:entry(unit).died_seen, false, "the stale element's unit_died did nothing")

	old_hud:destroy()
	t.eq(w.runtime.attached, new)
	t.eq(w.runtime.has(unit), true)

	-- A third HUD replaces the second: still one warning.
	w:create_hud()
	t.eq(#w.warnings, 1)
end)

test("without a physics world, the bars in view count as in clear view", function(t)
	local w = world(t, { physics = false })
	local unit = w:spawn()

	w:create_hud()
	t.eq(w.runtime.sight.enabled, false)
	t.eq(#w.warnings, 1)

	w:frames(2)
	w:hit(unit, 100)
	w:frames(2)
	t.eq(w:entry(unit).los, 1)
	t.ok(w.runtime.n_drawn == 1, "the bar is drawn")
end)

-- ---------------------------------------------------------------------------
-- Intake
-- ---------------------------------------------------------------------------

test("unit_died reaches the records through the element's registration", function(t)
	local w = world(t, { settings = { post_kill_display_duration = 2, show_dps = true, dps_report_duration = 3 } })
	local unit = w:spawn()

	w:create_hud()
	t.eq(w.event_manager:count("unit_died"), 1)
	w:frames(2)

	w:kill(unit)
	t.eq(w:entry(unit).died_seen, true)
	t.eq(w:entry(unit).watch_due, w.st.last_t, "read at the next update")

	w:frames(1)
	t.eq(w:entry(unit).state, w.Records.REC, "the death opened the post-kill bar")
	t.eq(w:entry(unit).dying, true)
end)

test("the init hook tracks a new enemy while a HUD is attached; ensure and drop; a reused handle starts over", function(t)
	local w = world(t)
	local runtime = w.runtime
	local before_hud = w:spawn()

	-- No HUD: the hook does nothing.
	t.eq(runtime.has(before_hud), false)

	w:create_hud()

	local unit = w:spawn()

	t.eq(runtime.has(unit), true)
	t.eq(runtime.ensure(unit), false, "already tracked")

	runtime.drop(unit)
	t.eq(runtime.has(unit), false)
	t.eq(runtime.ensure(unit), true)
	t.eq(runtime.has(unit), true)

	-- The handle comes back for a unit of a disabled breed: the old entry goes, nothing new comes.
	local entry = w:entry(unit)
	local gen = entry.gen

	w.unit_features[unit] = { enabled = false }
	runtime.on_health_extension(unit, w.units[unit].extension)
	t.eq(runtime.has(unit), false)
	t.eq(entry.gen, gen + 1, "the old entry was released")
	w:check_invariants(t)

	-- After the HUD is gone, ensure does nothing.
	w:destroy_hud()
	t.eq(runtime.ensure(before_hud), false)
	t.eq(runtime.has(before_hud), false)
end)

test("a client runtime binds as a client", function(t)
	local w = world(t, { is_server = false })

	w:spawn()
	w:create_hud()
	t.eq(w.st.is_server, false)
	t.eq(w.st.ring_ok, true)
end)

-- Increment 14 (#157, D8): a client's first bind in a game session marks the status engine's hot-join
-- mark (HealthbarsStatus.lua's timer model) with the gameplay time; a host's bind clears it.

-- Records every mark the runtime hands the status engine (false or a time) in `marks`.
local function spy_marks(w, marks)
	local Status = w.runtime.get_status()
	local set_join_anchor = Status.set_join_anchor

	Status.set_join_anchor = function(anchor)
		marks[#marks + 1] = anchor
		set_join_anchor(anchor)
	end

	return Status
end

-- Entry `id`'s text on `unit`'s status state, or nil while the entry is not active there.
local function status_text(w, Status, unit, id)
	local e = w.st.by_unit[unit]
	local st = e and e.status

	for i = 1, Status.COUNT do
		if Status.IDS[i] == id then
			return st and st.on[i] and Status.present(st, i).text or nil
		end
	end
end

test("a client's bind marks the effects a hot join brought: ? from the gameplay time of the bind until a stack add after the mark", function(t)
	local w = world(t, { is_server = false, buffs = true, buffs_on_gameplay_time = true,
		settings = { skullcrusher = true, skullcrusher_display = "time", chordclaw_bleed = true,
			chordclaw_bleed_display = "time" },
		features = { show_dots = true, show_debuffs = true } })
	local env = w.env
	local marks = {}
	local Status = spy_marks(w, marks)

	-- A client's gameplay clock runs on its server's time base, far from its main clock.
	env:set_gameplay_clock({ offset = 100 })

	local joined, later = w:spawn(), w:spawn()

	-- A client's buff extensions (minion_buff_extension.lua:393-441).
	w:buff_ext(joined)._is_server = false
	w:buff_ext(later)._is_server = false

	-- The join's buffs arrive before the HUD exists, each copy starting at its arrival.
	w:frames(3)
	w:add_buff(joined, "increase_damage_received_while_staggered", 3)
	w:add_buff(joined, "bleed_long", 5)
	w:frames(6)
	w:create_hud()

	local bind_t = env:gameplay_time()

	t.same(marks, { false, bind_t }, "cleared, then the gameplay time of the bind")
	t.ok(bind_t > 100 and w.t < 1, "the gameplay time " .. bind_t .. ", not the main time " .. w.t)
	w:frames(12)
	t.eq(status_text(w, Status, joined, "skullcrusher"), "?", "Skullcrusher from the join")
	t.eq(status_text(w, Status, joined, "chordclaw_bleed"), "?", "Chordclaw Bleed from the join")

	-- Past the mark's 2 s: a stack add moves Skullcrusher's start, a new enemy's buff is a new copy.
	w:run(2.2)
	w:add_buff(joined, "increase_damage_received_while_staggered", 1)
	w:add_buff(later, "increase_damage_received_while_staggered", 2)
	w:frames(12)
	t.eq(status_text(w, Status, joined, "skullcrusher"), "5", "renewed after the mark")
	t.eq(status_text(w, Status, later, "skullcrusher"), "5", "applied after the mark")
	t.eq(status_text(w, Status, joined, "chordclaw_bleed"), "?", "never renewed")
	t.same(marks, { false, bind_t }, "no bind since")
end)

test("the hot-join mark: once per game session and kept for its later binds, tried again without the gameplay timer, cleared by a host's bind, no ended session kept", function(t)
	local w = world(t, { is_server = false })
	local env, G = w.env, w.env.G
	local marks, reads = {}, 0

	spy_marks(w, marks)

	local time_manager = G.Managers.time
	local time = time_manager.time

	time_manager.time = function(self, name)
		if name == "gameplay" then
			reads = reads + 1
		end

		return time(self, name)
	end

	-- A session whose bind finds no gameplay timer (a client registers it at its clock sync,
	-- adaptive_clock_handler_client.lua:59-73): no mark, nothing read.
	env:set_gameplay_clock(false)
	w:create_hud()
	t.same(marks, { false }, "no gameplay timer: no mark")
	t.eq(reads, 0)

	-- The next bind of that session tries again.
	env:set_gameplay_clock({ offset = 50 })
	w:frames(3)
	w:destroy_hud()
	w:create_hud()

	local anchor = 50 + w.t

	t.same(marks, { false, false, anchor }, "the second bind marks the session")
	t.eq(reads, 1)

	-- A player HUD made again later in the session (after a respawn): the session's mark again, not a
	-- new reading.
	w:frames(30)
	w:destroy_hud()
	w:create_hud()
	t.same(marks, { false, false, anchor, false, anchor }, "the session's mark at a rebuild")
	t.eq(reads, 1, "no new reading")

	-- The next session is a host's: the mark cleared, nothing read.
	local probe = setmetatable({ w.session_manager }, { __mode = "v" })

	local function new_session(is_server)
		w.is_server = is_server
		w.session_manager = {
			game_session = function()
				return "game_session"
			end,
			is_server = function()
				return w.is_server
			end,
		}
		G.Managers.state.game_session = w.session_manager
		w:destroy_hud()
		w:frames(3)
		w:create_hud()
	end

	new_session(true)
	t.same(marks, { false, false, anchor, false, anchor, false }, "a host's bind clears the mark")
	t.eq(reads, 1)

	-- Then a client's session: its own reading.
	new_session(false)
	t.same(marks, { false, false, anchor, false, anchor, false, false, 50 + w.t }, "a new client session's mark")
	t.eq(reads, 2)

	-- The first session's manager is held by nothing but the runtime's weak table.
	collectgarbage("collect")
	collectgarbage("collect")
	t.eq(probe[1], nil, "the ended session's manager collected")
end)

-- A client that joins dead, hogtied or knocked down spawns without a unit
-- (player_unit_spawn_manager.lua:169-175; game_mode_coop_complete_objective.lua:524-538) and gets no
-- HUD until a respawn beacon spawns it hogtied (camera_handler.lua:443-460;
-- respawn_beacon_extension.lua:120). Its first HUD is then the spectator HUD of its own hogtied unit
-- (camera_handler.lua:108-113; human_gameplay.lua:451-518): no element, so no bind, but the boss
-- bars (hud_elements_spectator.lua:44-55). UIManager triggers the HUD-created event for both kinds
-- (ui_manager.lua:464-494), and Healthbars.lua keeps the listener registered while the mod is on.
test("a client that joins dead: its spectator HUD marks the game session, and the bind at its respawn keeps the mark", function(t)
	local w = world(t, { is_server = false, buffs = true, buffs_on_gameplay_time = true,
		settings = { skullcrusher = true, skullcrusher_display = "time" },
		features = { show_dots = true, show_debuffs = true } })
	local env, G = w.env, w.env.G
	local marks = {}
	local Status = spy_marks(w, marks)

	local function marks_from(first)
		local list = {}

		for i = first, #marks do
			list[#list + 1] = marks[i]
		end

		return list
	end

	local function new_session(is_server)
		w.session_manager = {
			game_session = function()
				return "game_session"
			end,
			is_server = function()
				return is_server
			end,
		}
		G.Managers.state.game_session = w.session_manager
	end

	-- An earlier session as a client, its gameplay clock far ahead: the mod's enable marks it, then
	-- the bind and the listener with the same mark.
	env:set_gameplay_clock({ offset = 1500 })
	w.runtime.listen_hud(true)

	local earlier = env:gameplay_time()

	w:create_hud()
	t.same(marks, { false, earlier, false, earlier, false, earlier },
		"the enable's mark, then the bind's and the listener's")
	w:frames(3)
	w:destroy_hud()

	-- The next session: the join's buffs arrive before the HUD, then the spectator HUD.
	new_session(false)
	env:set_gameplay_clock({ offset = 600 - w.t })

	local joined = w:spawn()

	w:buff_ext(joined)._is_server = false
	w:add_buff(joined, "increase_damage_received_while_staggered", 3)
	w:frames(3)

	local first = #marks + 1
	local _, element = w:create_hud({ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 })
	local mark = env:gameplay_time()

	t.eq(element, nil, "the spectator HUD has no element")
	t.ok(mark < earlier, "the new session's gameplay time " .. mark .. " is below the earlier mark " .. earlier)
	t.same(marks_from(first), { false, mark }, "the spectator HUD: the earlier mark cleared, the new session's taken")

	-- Past the mark's 2 s, still spectating: a new enemy's buff is a new copy.
	w:run(2.2)

	local later = w:spawn()

	w:buff_ext(later)._is_server = false
	w:add_buff(later, "increase_damage_received_while_staggered", 3)
	w:run(0.5)

	-- The respawn: the player HUD's bind and the listener keep the session's mark.
	first = #marks + 1
	w:destroy_hud()
	w:create_hud()
	t.same(marks_from(first), { false, mark, false, mark }, "the session's mark, no new reading")
	w:frames(12)
	t.eq(status_text(w, Status, joined, "skullcrusher"), "?", "Skullcrusher from the join")
	t.eq(status_text(w, Status, later, "skullcrusher"), "5", "Skullcrusher applied while spectating, after the mark")

	-- A host's spectator HUD clears the mark.
	w:destroy_hud()
	new_session(true)
	first = #marks + 1
	w:create_hud({ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 })
	t.same(marks_from(first), { false }, "a host's spectator HUD")
end)

-- Turned on while spectating, in a session whose HUDs all came while it was off, the mod gets neither
-- a bind nor a HUD's creation, so its enable (R.listen_hud) marks the session; without that the
-- earlier session's mark would stay until the next HUD.
test("turned on while spectating: the enable marks the game session in place of an earlier session's mark", function(t)
	local w = world(t, { is_server = false, buffs = true, buffs_on_gameplay_time = true,
		settings = { skullcrusher = true, skullcrusher_display = "time" },
		features = { show_dots = true, show_debuffs = true } })
	local env, G = w.env, w.env.G
	local marks = {}
	local Status = spy_marks(w, marks)

	local function marks_from(first)
		local list = {}

		for i = first, #marks do
			list[#list + 1] = marks[i]
		end

		return list
	end

	-- An earlier session as a client, marked far ahead; then the mod is turned off.
	env:set_gameplay_clock({ offset = 1500 })
	w.runtime.listen_hud(true)

	local earlier = env:gameplay_time()

	w:create_hud()
	t.eq(marks[#marks], earlier, "the earlier session's mark")
	w:frames(3)
	w:destroy_hud()
	w.runtime.listen_hud(false)

	-- The next session with the mod off: the join's buffs, then a spectator HUD, which nothing marks.
	w.session_manager = {
		game_session = function()
			return "game_session"
		end,
		is_server = function()
			return false
		end,
	}
	G.Managers.state.game_session = w.session_manager
	env:set_gameplay_clock({ offset = 600 - w.t })

	local joined = w:spawn()

	w:buff_ext(joined)._is_server = false
	w:add_buff(joined, "increase_damage_received_while_staggered", 3)
	w:frames(3)

	local first = #marks + 1
	local _, element = w:create_hud({ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 })

	t.eq(element, nil, "the spectator HUD has no element")
	t.same(marks_from(first), {}, "the mod off: no mark")

	-- The mod turned on while spectating: the earlier mark cleared, this session's taken.
	w:run(1)

	local mark = env:gameplay_time()

	t.ok(mark < earlier, "the new session's gameplay time " .. mark .. " is below the earlier mark " .. earlier)
	w.runtime.listen_hud(true)
	t.same(marks_from(first), { false, mark }, "the enable's mark")

	-- Past the mark's 2 s, a new enemy's buff is a new copy. The respawn's player HUD keeps the mark.
	w:run(2.2)

	local later = w:spawn()

	w:buff_ext(later)._is_server = false
	w:add_buff(later, "increase_damage_received_while_staggered", 3)
	w:run(0.5)
	first = #marks + 1
	w:destroy_hud()
	w:create_hud()
	t.same(marks_from(first), { false, mark, false, mark }, "the session's mark at the respawn, no new reading")
	w:frames(12)
	t.eq(status_text(w, Status, joined, "skullcrusher"), "?", "Skullcrusher from the join")
	t.eq(status_text(w, Status, later, "skullcrusher"), "5", "Skullcrusher applied after the enable's mark")
end)

-- The reports are read by the element's update, and the spectator HUD has no element but the boss bars. So a
-- client that spectates counts a boss's effects from their last stack alone, however often a teammate's hit
-- renews them (the timer model's "Not while the player spectates", HealthbarsStatus.lua).
test("a spectator's boss bar gets no hits: too low, then ?, never too high; the next player HUD's hits count", function(t)
	local w = world(t, { is_server = false, buffs = true, buffs_on_gameplay_time = true,
		settings = { phosphor_burn = true, phosphor_burn_display = "time", burn = true, burn_display = "time" } })
	local Status, _, Renewals = w.runtime.get_status()
	local boss = w:spawn({ features = {}, buff_options = { expire = false, is_server = false } })
	local state = Status.new_state(w:breed(boss), 0)
	local id_index = {}

	for i = 1, Status.COUNT do
		id_index[Status.IDS[i]] = i
	end

	-- `seconds` more, a teammate's backblast and flame on the boss once a second, and the boss bar polled every
	-- 0.1 s, as HealthbarsCore.lua does.
	local function fight(seconds)
		for frame = 1, seconds * 60 do
			if frame % 60 == 30 then
				w:report(boss, { profile = "phosphor_pistol_backblast_explosion", attack_type = "explosion" })
				w:report(boss, { profile = "default_flamer_assault", attack_type = "ranged" })
			end

			w:frame()

			if frame % 6 == 0 then
				w.template.refresh_boss_status()
				Renewals.BOSS_STATES[boss] = state
				Status.poll(state, w:buff_ext(boss), boss, 3)
			end
		end

		return Status.present(state, id_index.phosphor_burn).text, Status.present(state, id_index.burn).text
	end

	local _, element = w:create_hud({ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 })

	t.eq(element, nil, "the spectator HUD has no element")
	w:add_buff(boss, "phosphor_burn")
	w:add_buff(boss, "flamer_assault", 12)
	t.same({ fight(2.5) }, { "~19", "~8" }, "2.5 s after the last stack")
	t.same({ fight(8) }, { "~11", "~6" }, "10.5 s: Burn holds what its 12 stacks need")
	t.same({ fight(12) }, { "?", "~6" }, "22.5 s: Phosphor Burn ran out")
	t.eq(state.hits[Renewals.SLOT.phosphor_burn], false, "no hit noted")

	-- Respawned: the player HUD's element reads the reports from its first frame on.
	w:destroy_hud()
	w:create_hud()
	t.same({ fight(2.5) }, { "~21", "~10" }, "hit again")
end)

-- The setting show_time_estimate_symbol on healthbars, as they are drawn; test_boss.lua has the boss bars.
test("an estimate's ~ turned off and on changes a healthbar's texts in the next frame, with one write a bar; ? and exact times stay", function(t)
	for _, numbers_only in ipairs({ false, true }) do
		local w = world(t, { is_server = false, buffs = true, buffs_on_gameplay_time = true,
			settings = { phosphor_burn = true, phosphor_burn_display = "time", burn = true, burn_display = "time",
				skullcrusher = true, skullcrusher_display = "time", thunderstrike = true, thunderstrike_display = "time",
				dot_numbers_only = numbers_only },
			features = { show_dots = true, show_debuffs = true } })
		local units, out = {}, {}

		for i = 1, 2 do
			units[i] = w:spawn({ buff_options = { expire = false, is_server = false } })
		end

		-- Past the 2 s in which a client takes an effect for one from before its HUD (a hot join).
		w:create_hud()
		w:run(2.2)

		-- Estimates of both kinds on each, an exact time on the first, and on the second a Phosphor Burn that
		-- ran out.
		for i = 1, 2 do
			w:add_buff(units[i], "flamer_assault", 12)
			w:add_buff(units[i], "increase_damage_received_while_staggered", 8)
		end

		w:add_buff(units[1], "increase_impact_received_while_staggered", 3)
		w:add_buff(units[2], "phosphor_burn")
		w:run(0.5)
		w:buff_ext(units[2]):set_progress("phosphor_burn", 0, w.env:gameplay_time() - 1)
		w:run(0.6)

		-- The texts drawn in the next frame, sorted, and the slot writes in it.
		local function drawn()
			w.runtime.dev_snapshot(out)

			local writes = out.status_repacks

			w:clear_counts()
			w:frame()
			w.runtime.dev_snapshot(out)

			local texts = {}

			for _, d in ipairs(w.draws) do
				if d.kind == "text" then
					texts[#texts + 1] = d.text
				end
			end

			table.sort(texts)

			return texts, out.status_repacks - writes
		end

		-- As Healthbars.lua's on_setting_changed.
		local function set(value)
			w.env.settings.show_time_estimate_symbol = value
			w.template.on_settings_changed()
			w.runtime.refresh_cfg()
		end

		-- 1.1 s after the hits: Burn 4 + 12 x 0.5 s, Skullcrusher and Thunderstrike 5 s. Before a value is
		-- saved the "~" shows.
		local ON, OFF = { "4", "?", "~4", "~4", "~9", "~9" }, { "4", "4", "4", "9", "9", "?" }
		local where = numbers_only and "numbers only" or "icons"

		t.same({ drawn() }, { ON, 0 }, where)

		for k, value in ipairs({ false, true, false }) do
			set(value)
			t.same({ drawn() }, { value and ON or OFF, 2 }, where .. ", change " .. k)
			t.same({ drawn() }, { value and ON or OFF, 0 }, where .. ", the frame after change " .. k)
		end
	end
end)

-- The setting Warn before effects end (#160) on healthbars, as they are drawn: from the poll that finds at
-- most the slider's seconds left, the effect's icon pulses (0.725 + 0.275 cos of a turn per second), until a
-- hit renews the effect, the effect ends or the enemy dies. test_boss.lua has the boss bars.
local SKULLCRUSHER, THUNDERSTRIKE = "increase_damage_received_while_staggered", "increase_impact_received_while_staggered"
-- Flak, so Brittleness applies.
local FLAK_BREED = { name = "renegade_berzerker", armor_type = "armored", hit_zone_weakspot_types = {} }

-- A small game with one enemy, hit once, whose Skullcrusher and Thunderstrike a test adds. options: settings
-- over these; is_server; dt = the frames'. On the host its buffs keep the game's time and maxima; a client's
-- are the host's copies, which it adds as they come. The gameplay clock the buffs run on is far from the HUD's
-- time, which the pulse runs on.
local function warn_world(t, options)
	options = options or {}

	local settings = { skullcrusher = true, thunderstrike = true, post_kill_display_duration = 0,
		expiry_warning = true, expiry_warning_seconds = 2 }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	local client = options.is_server == false
	local w = world(t, { is_server = not client, buffs = true, buffs_on_gameplay_time = true, settings = settings,
		features = { show_dots = true, show_debuffs = true } })

	w.env:set_gameplay_clock({ offset = 100.37 })

	local unit = w:spawn({ breed = FLAK_BREED,
		buff_options = client and { is_server = false } or { timing = "game" } })

	w:create_hud()
	-- Past the 2 s in which a client takes an effect for one from before its HUD (a hot join).
	w:run(2.2, options.dt)
	w:hit(unit, 100)

	return w, unit
end

-- The brightness of the icon of effect `id` in the last frame: its RGB over `base` (its colour without a
-- warning; nil for one of the ladder's colours, which all have a channel at 255), nil when it was not drawn. A
-- black copy is Sanctification's dark edge.
local function icon_light(t, w, id, base)
	local material, light = w.env.mod.textures[id], nil

	for _, d in ipairs(w.draws) do
		if d.kind == "bitmap" and d.material == material and d.color[2] + d.color[3] + d.color[4] > 0 then
			t.eq(light, nil, id .. " is drawn once")

			if not base then
				light = math.max(d.color[2], d.color[3], d.color[4]) / 255
			end

			for c = 2, 4 do
				if base and base[c] > 0 then
					light = light or d.color[c] / base[c]
					t.near(d.color[c], base[c] * light, 1e-9, id .. ": its colour, only darker")
				end
			end

			t.eq(d.color[1], 255, id .. ": its alpha")
		end
	end

	return light
end

-- The brightness `age` seconds after an icon began to pulse.
local function pulse_at(age)
	return 0.725 + 0.275 * math.cos(2 * math.pi * age)
end

-- The text drawn right after an effect's icon (its slot's number).
local function icon_number(w, id)
	for i, d in ipairs(w.draws) do
		if d.kind == "bitmap" and d.material == w.env.mod.textures[id] then
			local text = w.draws[i + 1]

			return text and text.kind == "text" and text.text or nil
		end
	end
end

-- Runs frames of `dt` until time `stop`, checking Skullcrusher's icon in each. `from`: the time from which it
-- may pulse, by which it must a poll and a frame later (nil: never); its first frame must be as bright as
-- without a warning, and every later one at the brightness of its age. Returns when it began to pulse.
local function check_pulse(t, w, dt, stop, from, where)
	local start

	while w.t < stop - 1e-9 do
		w:clear_counts()
		w:frame(dt)

		local light = icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 })

		t.ok(light, where .. ": the icon is drawn at " .. w.t)
		t.eq(icon_number(w, "skullcrusher"), "8", where .. ": its stacks")
		t.eq(icon_light(t, w, "thunderstrike", { 255, 255, 255, 255 }), 1, where .. ": Thunderstrike's icon")

		if not start and light < 1 - 1e-7 then
			-- The frame before was its first, at full brightness.
			start = w.t - dt
			t.ok(from and start >= from - 1e-6 and start <= from + 0.1 + dt + 1e-6, string.format(
				"%s: pulses from %.4f, expected from %s, a poll and a frame later at most", where, start, tostring(from)))
		end

		t.near(light, start and pulse_at(w.t - start) or 1, 1e-6, where .. ": brightness at " .. w.t)
	end

	t.eq(start ~= nil, from ~= nil, where .. ": whether it pulsed")

	return start
end

test("Skullcrusher shown as stacks: 2 s before its end the icon starts to pulse, the next hit stops it at the next poll, and it goes with the effect (#160)",
	function(t)
	for _, case in ipairs({ { 30, true }, { 60, true }, { 144, true }, { 60, false } }) do
		local fps, host = case[1], case[2]
		local dt = 1 / fps
		local where = (host and "host" or "client") .. " at " .. fps .. " fps"
		local w, unit = warn_world(t, { is_server = host, dt = dt })
		local out = {}

		-- 8 stacks, the most: on the host no later hit changes the number. A client counts its Skullcrusher at 8
		-- from the hits it sees (an estimate) and is told of every stack below.
		w:add_buff(unit, SKULLCRUSHER, 8)
		w:add_buff(unit, THUNDERSTRIKE, 2)

		local added = w.t

		-- The first poll finds them.
		w:run(0.1 + dt, dt)
		w.runtime.dev_snapshot(out)

		local windows, repacks = out.status_windows, out.status_repacks

		-- Thunderstrike is renewed all along, so its icon never pulses.
		local function renew_other()
			w:buff_ext(unit):refresh(THUNDERSTRIKE, w.env:gameplay_time())
		end

		check_pulse(t, w, dt, added + 1.5, nil, where .. ", early")
		renew_other()

		local start = check_pulse(t, w, dt, added + 4.4, added + 3, where .. ", 2 s before the end")

		-- The warning's start alone was written into the slots, and it opened no visibility window.
		w.runtime.dev_snapshot(out)
		t.eq(out.status_repacks - repacks, 1, where .. ": slot writes")
		t.eq(out.status_windows, windows, where .. ": the bar's windows")

		-- A new hit renews it: from the next poll on the icon is as bright as before, the number the same.
		local renewed = w.t

		w:buff_ext(unit):refresh(SKULLCRUSHER, w.env:gameplay_time())
		renew_other()

		repeat
			w:clear_counts()
			w:frame(dt)

			local light = icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 })

			t.ok(light == 1 or math.abs(light - pulse_at(w.t - start)) < 1e-6, where .. ": still pulsing or over")
			t.ok(w.t <= renewed + 0.1 + dt + 1e-6, where .. ": still pulsing a poll and a frame after the hit")
		until light == 1

		check_pulse(t, w, dt, renewed + 2.9, nil, where .. ", after the hit")
		renew_other()
		check_pulse(t, w, dt, renewed + 5 - dt, renewed + 3, where .. ", 2 s before the new end")

		-- Its end takes it away, at the next poll.
		repeat
			w:clear_counts()
			w:frame(dt)

			local light = icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 })

			t.ok(w.t <= renewed + 5 + 0.1 + 2 * dt + 1e-6, where .. ": the icon outlives the effect")
		until not light

		-- A new one starts without a warning.
		w:run(0.3, dt)
		added = w.t
		w:add_buff(unit, SKULLCRUSHER, 8)
		renew_other()
		w:run(0.1 + dt, dt)
		check_pulse(t, w, dt, added + 2.9, nil, where .. ", applied anew")
	end
end)

test("an enemy killed while an icon pulses: at full brightness from that frame on, as long as its bar is shown (#160)", function(t)
	-- The host's event names the death; without it the records find it.
	for _, options in ipairs({ {}, { no_event = true } }) do
		local where = options.no_event and "without unit_died" or "unit_died"
		local w, unit = warn_world(t, { settings = { post_kill_display_duration = 3 } })

		w:add_buff(unit, SKULLCRUSHER, 8)
		w:add_buff(unit, THUNDERSTRIKE, 2)
		w:run(3.5)
		w:clear_counts()
		w:frame()
		t.ok(icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 }) < 0.8, where .. ": pulsing")
		w:kill(unit, options)

		local shown = 0

		for frame = 1, 80 do
			w:clear_counts()
			w:frame()

			local light = icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 })

			if light then
				t.eq(light, 1, where .. ", frame " .. frame .. " after the death")
				shown = shown + 1
			end
		end

		-- The buffs run on after the death, the 1.5 s they had left.
		t.ok(shown > 75, where .. ": frames with the icon " .. shown)
	end
end)

test("Warn before effects end turned off, on, or to other seconds while an effect runs: the icon follows at the next poll (#160)", function(t)
	local w, unit = warn_world(t)
	local base = { 255, 255, 0, 0 }
	local dt = 1 / 60

	-- As Healthbars.lua's on_setting_changed.
	local function set(id, value)
		w.env.settings[id] = value
		w.template.on_settings_changed()
		w.runtime.refresh_cfg()
	end

	-- The icon's brightness after the poll that follows, which it keeps for `seconds` (false: it pulses, from
	-- full brightness at that poll on).
	local function follows(steady, seconds, where)
		local changed, start = w.t, nil
		local dimmest = 1

		w:run(0.1, dt)

		while w.t < changed + seconds do
			w:clear_counts()
			w:frame(dt)

			local light = icon_light(t, w, "skullcrusher", base)

			dimmest = math.min(dimmest, light)

			if not steady then
				start = start or w.t - math.acos(math.min((light - 0.725) / 0.275, 1)) / (2 * math.pi)
				t.near(light, pulse_at(w.t - start), 1e-6, where .. " at " .. w.t)
			end
		end

		if steady then
			t.eq(dimmest, 1, where .. ": full brightness")
		else
			t.ok(start >= changed - 1e-6 and start <= changed + 0.1 + dt + 1e-6, where .. ": from the next poll on, " ..
				start - changed)
			t.near(dimmest, 0.45, 0.01, where .. ": its darkest")
		end
	end

	w:add_buff(unit, SKULLCRUSHER, 8)
	w:run(1.2)
	-- 3.8 s left: within 4, not within 3 or 2.
	set("expiry_warning_seconds", 4)
	follows(false, 0.7, "4 s")
	set("expiry_warning_seconds", 2)
	follows(true, 0.4, "2 s")
	w:run(1.1)
	w:clear_counts()
	w:frame()
	-- 1.6 s left.
	t.ok(icon_light(t, w, "skullcrusher", base) < 0.8, "2 s before its end")
	set("expiry_warning", false)
	follows(true, 0.3, "off")
	set("expiry_warning", true)
	follows(false, 0.7, "on again")
end)

test("each display option of the five effects warns at the same time, and no other effect does (#160)", function(t)
	-- Each effect's buff, the stacks given (Brittleness: 25 %) and its colour with them.
	local EFFECTS = {
		brittleness = { "rending_debuff", 10, { 255, 255, 255, 0 } },
		skullcrusher = { SKULLCRUSHER, 8, { 255, 255, 0, 0 } },
		thunderstrike = { THUNDERSTRIKE, 2, { 255, 255, 255, 255 } },
		empyric_shock = { "psyker_force_staff_quick_attack_debuff", 3, { 255, 255, 255, 0 } },
		phosphor_burn = { "phosphor_burn", 1, { 255, 255, 130, 20 } },
	}
	local OTHERS = { bleed = "bleed", chordclaw_bleed = "bleed_long", burn = "flamer_assault", warpfire = "warp_fire",
		toxin = "neurotoxin_interval_buff", sanctification = "holy", damage_taken = "increase_damage_taken",
		electrocuted = "shock_effect" }
	local dt = 1 / 30

	for _, display in ipairs({ "stacks", "percent", "icon_only", "time" }) do
		-- An effect without that option shows its default; Brittleness's setting has a name of its own.
		local settings = { brittleness_indicator = true, brittleness_indicator_display = display == "percent" and
			"icon_text" or display, phosphor_burn = true, empyric_shock = true }

		for id in pairs(EFFECTS) do
			settings[id .. "_display"] = display
		end

		for id in pairs(OTHERS) do
			settings[id] = true
			settings[id .. "_display"] = display
		end

		local w, unit = warn_world(t, { settings = settings, dt = dt })
		local colors, starts, ends, others = w.env.mod.colors, {}, {}, {}

		for _, effect in pairs(EFFECTS) do
			w:add_buff(unit, effect[1], effect[2])
		end

		for _, name in pairs(OTHERS) do
			w:add_buff(unit, name, 4)
		end

		local added = w.t

		w:run(0.1 + dt, dt)

		while w.t < added + 21 do
			w:clear_counts()
			w:frame(dt)

			for id, effect in pairs(EFFECTS) do
				local light = icon_light(t, w, id, effect[3])

				if light then
					ends[id] = w.t - added

					if light < 1 - 1e-7 then
						starts[id] = starts[id] or w.t - dt - added
					end
				end
			end

			for id in pairs(OTHERS) do
				local light = icon_light(t, w, id, colors[id])

				if light then
					t.near(light, 1, 1e-9, display .. ": " .. id .. " at " .. w.t - added)
					others[id] = true
				end
			end
		end

		-- Two seconds, give or take a poll and a frame at each end.
		for id in pairs(EFFECTS) do
			t.near(starts[id] and ends[id] - starts[id], 2, 0.1 + 2 * dt, display .. ", " .. id .. ": how long it pulsed")
		end

		t.ok(ends.skullcrusher > 4.9 and ends.phosphor_burn > 20 and ends.phosphor_burn < 20.8, "the ends seen")

		for id in pairs(OTHERS) do
			t.ok(others[id], display .. ": " .. id .. " was drawn")
		end
	end
end)

test("with Warn before effects end off nothing of it runs: no step, no pulse; on, one step per poll (#160)", function(t)
	for _, on in ipairs({ false, true }) do
		local w, unit = warn_world(t, { settings = { expiry_warning = on } })
		local Status, Layout = w.runtime.get_status()
		local warn_step, pulse = Status.warn_step, Layout.pulse
		local steps, pulses = 0, 0

		Status.warn_step = function(st, now)
			steps = steps + 1
			t.eq(now, w.t, "the HUD's time")

			return warn_step(st, now)
		end
		Layout.pulse = function(age)
			pulses = pulses + 1

			return pulse(age)
		end
		w:add_buff(unit, SKULLCRUSHER, 8)

		local polls = Status.counters.polls
		local dimmest = 1

		for _ = 1, 60 * 6 do
			w:clear_counts()
			w:frame()

			local light = icon_light(t, w, "skullcrusher", { 255, 255, 0, 0 })

			if light then
				dimmest = math.min(dimmest, light)
				t.eq(w.runtime.drawing.now, w.t, "the draw has the HUD's time")
			end
		end

		polls = Status.counters.polls - polls

		local st = w.st.by_unit[unit].status

		t.ok(polls > 40, "polls: " .. polls)
		t.eq(st.warned, false, "over after the effect's end")

		if on then
			t.eq(steps, polls, "a step per poll")
			-- The last 2 s of the effect, a frame at a time.
			t.ok(pulses > 110 and pulses < 130, "frames with a pulsing icon: " .. pulses)
			t.near(dimmest, 0.45, 0.01, "the darkest")
		else
			t.eq(steps, 0, "steps")
			t.eq(pulses, 0, "pulses")
			t.eq(dimmest, 1, "full brightness")
		end
	end
end)

-- The healthbars' width (#191), through the whole element. The numbers are test_r_parity.lua's.
local WIDTH_BREED = { name = "renegade_berzerker", armor_type = "armored", hit_zone_weakspot_types = {} }

-- The world's features with an own width in percent (false: none), a table per enemy.
local function features_with(w, width_percent)
	local features = {}

	for k, v in pairs(w.features) do
		features[k] = v
	end

	features.width_percent = width_percent

	return features
end

-- options: settings; own (each enemy's own width, or false).
local function width_world(t, percent, options)
	options = options or {}

	local settings = { show_bar = true, show_damage_numbers = true, show_armour_type = true, bleed = true,
		skullcrusher = true, healthbar_width_scale = percent }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	local w = world(t, { is_server = true, buffs = true, settings = settings,
		localize = { loc_weapon_stats_display_armored = "Flak Armour" },
		features = { show_dots = true, show_debuffs = true, show_damage_numbers = true, show_info_label = true } })
	local units = {}

	for i = 1, 3 do
		units[i] = w:spawn({ x = i - 2, shield = i == 2 and { 100, 100 } or nil, breed = WIDTH_BREED,
			features = options.own and features_with(w, options.own[i]) or nil })
	end

	w:create_hud()

	for i = 1, 3 do
		w:hit(units[i], 200 * i)
		w:add_buff(units[i], "bleed", i)
		w:add_buff(units[i], "increase_damage_received_while_staggered", 2)
	end

	w:run(1)

	return w, units
end

-- As Healthbars.lua's on_setting_changed.
local function save(w, id, value)
	w.env.settings[id] = value
	w.template.on_settings_changed()
	w.runtime.refresh_cfg()
end

-- The calls the next frame draws, and the slot writes in it.
local function drawn_next(w)
	local out = {}

	w.runtime.dev_snapshot(out)

	local writes = out.status_repacks

	w:clear_counts()
	w:frame()
	w.runtime.dev_snapshot(out)

	local draws = {}

	for i = 1, #w.draws do
		draws[i] = w.draws[i]
	end

	return draws, out.status_repacks - writes
end

test("a new width shows in the next frame on every healthbar in view, whole, with one slot write a bar and nothing after it", function(t)
	-- What a game with that width from the start draws in the same frame.
	local function expected(percent, frames)
		local w = width_world(t, percent)

		for _ = 2, frames do
			w:frame()
		end

		return (drawn_next(w))
	end

	local w = width_world(t, nil)
	local at_100 = drawn_next(w)
	local kinds = {}

	for _, d in ipairs(at_100) do
		kinds[d.kind] = (kinds[d.kind] or 0) + 1
	end

	-- Three bars with a background, a fill and an end cap each and one shield line; on each two icons with
	-- their texts, a damage number and the label.
	t.ok(kinds.rect >= 7 and kinds.bitmap == 9 and kinds.text == 12, string.format("every part is drawn: %d rects, %d bitmaps, %d texts", kinds.rect, kinds.bitmap, kinds.text))
	t.same(at_100, expected(nil, 1), "the two games draw alike")

	local frames = 1

	for _, percent in ipairs({ 50, 150, 83, 100 }) do
		save(w, "healthbar_width_scale", percent)
		frames = frames + 1

		local draws, writes = drawn_next(w)

		t.eq(writes, 3, percent .. " %: one slot write a bar")
		t.same(draws, expected(percent, frames), percent .. " %: the frame after the change")
		-- Both games would share a renderer that never heard of the width.
		t.eq(w.runtime.drawing.span, w.st.span, "the renderer reads the records' width")
		t.eq(w.st.span.W, 120 * percent / 100)
		frames = frames + 1
		draws, writes = drawn_next(w)
		t.eq(writes, 0, percent .. " %: none in the next")
		t.same(draws, expected(percent, frames), percent .. " %: and the next")
	end
end)

test("own widths: each healthbar with everything on it is drawn as in a game where every bar is that wide", function(t)
	local w, units = width_world(t, 75, { own = { 50, false, 150 } })

	-- Which enemy each draw belongs to: a record draws its number, its label, its bar and its slots, one
	-- record after the other, so its first draw is the one before its label.
	local function owners(draws)
		local owner, r = {}, 0

		for k = 1, #draws do
			local after = draws[k + 1]

			if after and after.text == "Flak Armour" then
				r = r + 1
			end

			for i = 1, #units do
				if w.st.recs[r].unit == units[i] then
					owner[k] = i
				end
			end
		end

		t.eq(r, 3, "three records")

		return owner
	end

	-- The frame drawn next with `own`, against the same enemy's draws where its width is every bar's.
	local function check(draws, widths, frames, where)
		local owner, by_width = owners(draws), {}

		for _, percent in ipairs(widths) do
			if not by_width[percent] then
				local uniform = width_world(t, percent)

				for _ = 2, frames do
					uniform:frame()
				end

				by_width[percent] = drawn_next(uniform)
			end
		end

		local seen = {}

		for k, d in ipairs(draws) do
			local i = owner[k]

			seen[i] = true
			t.same(d, by_width[widths[i]][k], where .. ": enemy " .. i .. ", draw " .. k)
		end

		t.ok(#draws > 20 and seen[1] and seen[2] and seen[3], where .. ": all three drawn")
		t.eq(#draws, #by_width[widths[1]], where)
	end

	-- From the start: the first at 50 %, the second as set for all (75 %), the third at 150 %.
	check(drawn_next(w), { 50, 75, 150 }, 1, "from the start")

	-- A change of one enemy's own width, of the width for all, and own widths gone: with each every bar's
	-- slots are written once, as the settings revision moved, and none in the next frame.
	local function changed(widths, frames, where)
		local draws, writes = drawn_next(w)

		t.eq(writes, 3, where .. ": slot writes")
		check(draws, widths, frames, where)
	end

	local function own(i, width_percent)
		w.unit_features[units[i]].width_percent = width_percent
		w.st.by_unit[units[i]].features.width_percent = width_percent
		w.template.on_settings_changed()
		w.runtime.refresh_cfg()
	end

	own(1, 125)
	changed({ 125, 75, 150 }, 2, "another own width")
	save(w, "healthbar_width_scale", 50)
	changed({ 125, 50, 150 }, 3, "another width for all")
	own(1, false)
	own(3, false)
	changed({ 50, 50, 50 }, 4, "own widths off")

	local _, writes = drawn_next(w)

	t.eq(writes, 0)

	-- Bars off for all: own widths count as little as the one for all.
	own(1, 150)
	save(w, "show_bar", false)
	w:frame()

	for i = 1, 3 do
		t.eq(w.st.by_unit[units[i]].W, 120, "bars off, enemy " .. i)
	end
end)

test("a width saved between the update and the draw waits for the next update: no frame mixes two widths", function(t)
	local w, other = width_world(t, nil), width_world(t, nil)

	w.game_mode:resolve_rays()
	other.game_mode:resolve_rays()
	w:clear_counts()
	other:clear_counts()

	for _, x in ipairs({ w, other }) do
		x.t = x.t + 1 / 60
		x.env.t = x.t
		x.hud:update(1 / 60, x.t)
	end

	save(w, "healthbar_width_scale", 50)
	w.hud:draw(1 / 60, w.t)
	other.hud:draw(1 / 60, other.t)
	t.ok(#w.draws > 20)
	t.same(w.draws, other.draws, "the frame is drawn in the old width")
	w:frame()
	t.eq(w.st.span.W, 60)
	t.eq(w.st.recs[1].W, 60)
end)

test("the width without bars, back with them, over a HUD rebuild, and a game that starts with it", function(t)
	local w = width_world(t, 50)

	t.eq(w.st.span.W, 60)

	local with_bars = drawn_next(w)

	-- Without bars the slider is hidden: numbers, labels and slots are where they are at 100 %.
	local no_bars = width_world(t, nil, { settings = { show_bar = false } })

	no_bars:frame()
	save(w, "show_bar", false)
	t.same(drawn_next(w), drawn_next(no_bars), "bars off at 50 %")
	t.eq(w.st.span.W, 120)

	-- The Psykhanium's full debug display shows the bars all the same, at their width. The flag may flip
	-- without a saved setting, so without a new settings revision: the slots follow the bars still.
	local e = w.st.recs[1]

	t.eq(e.grid.slots[1].x, -47.5)
	w.env.mod._psykhanium_full_debug_display = true
	w.runtime.refresh_cfg()
	w:frame()
	t.eq(w.st.span.W, 60)
	t.eq(e.grid.slots[1].x, -17.5, "the slots with the bar")
	w.env.mod._psykhanium_full_debug_display = false
	w.runtime.refresh_cfg()
	w:frame()
	t.eq(e.grid.slots[1].x, -47.5, "and back")
	save(w, "show_bar", true)
	w:frame()
	t.eq(w.st.span.W, 60)

	-- The records and the renderer outlive the HUD (they are built once per load).
	local st = w.st

	w:destroy_hud()
	w.env.settings.healthbar_width_scale = 150
	w.template.on_settings_changed()
	w:create_hud()
	t.eq(w.st, st, "the same records")
	w:frame()
	t.eq(w.st.span.W, 180)
	t.eq(w.st.recs[1].fill_x, -90)
	t.ok(#with_bars > 20)
end)

-- ---------------------------------------------------------------------------
-- The nearest on top (HealthbarsDraw.lua's st.nearest, which the runtime turns on)
-- ---------------------------------------------------------------------------

-- The next frame's records drawn, each with its calls and its squared distance from the camera (from where its
-- unit stands; support/stacking.lua), and their entries.
local function drawn_records(t, w, Stacking)
	local st, camera = w.st, w.camera.pos
	local _, Layout = w.template.get_status()
	local records, entries = {}, {}
	-- The damage numbers that have run out (3 s): this frame draws them once more and lets them go.
	local run_out = {}

	for i = 1, st.n_recs do
		local e = st.recs[i]
		local node = e.num_head

		run_out[e] = 0

		while node do
			run_out[e] = run_out[e] + (node.time >= 3 and 1 or 0)
			node = node.next
		end
	end

	w:clear_counts()
	w:frame()

	local options = { text = w.runtime.cfg.text, grid = st.draws_grid and st.n_gdraw > 0, outline = Layout.OUTLINE }

	for i = 1, st.n_recs do
		local e = st.recs[i]

		if e.in_view and Stacking.shows(e, options, 1) then
			local p = w.positions[e.unit]
			local x, y, z = p[1] - camera[1], p[2] - camera[2], p[3] + (w.headless[e.unit] and 0 or 1.6) + 0.4 - camera[3]

			records[#records + 1] = { parts = Stacking.parts_of(e, options, e.n_num + (run_out[e] or 0)), d2 = x * x + y * y + z * z }
			entries[#entries + 1] = e
		end
	end

	return records, entries
end

test("the runtime draws the nearest on top; dev.spawn_order puts them in the order in which they appeared, and back, each in the very next frame", function(t)
	local Stacking = dofile(t.root .. "tests/Healthbars/support/stacking.lua")
	local w = world(t, { is_server = true, buffs = true,
		settings = { show_damage_numbers = true, show_armour_type = true, bleed = true, skullcrusher = true },
		localize = { loc_weapon_stats_display_armored = "Flak Armour" },
		features = { show_dots = true, show_debuffs = true, show_damage_numbers = true, show_info_label = true } })
	local units = {}

	w:create_hud()

	-- The farthest appears first, the nearest second.
	for i, y in ipairs({ 14, 6, 10, 8 }) do
		units[i] = w:spawn({ position = { 0.1 * i, y, 0 }, shield = i == 3 and { 100, 100 } or nil, breed = WIDTH_BREED })
	end

	t.eq(w.runtime.dev.spawn_order, false, "off by default")
	w:frame()

	-- Everything a healthbar can show, on each of them, a second later.
	local function fight()
		for i = 1, 4 do
			w:hit(units[i], 50 * i)
			w:add_buff(units[i], "bleed", i)
			w:add_buff(units[i], "increase_damage_received_while_staggered", 2)
		end

		w:run(1)
	end

	fight()

	-- The layers of the four end caps, by the order in which the enemies appeared.
	local function caps()
		local layers = {}

		for _, d in ipairs(w.draws) do
			if d.material == "content/ui/materials/bars/simple/end" then
				layers[#layers + 1] = d.pos[3]
			end
		end

		return layers
	end

	-- `scanned`: a HUD that found the enemies already there, in no order of their own.
	local function check(spawn_order, where, scanned)
		local records, entries = drawn_records(t, w, Stacking)

		t.eq(#records, 4, where)
		t.ok(#w.draws >= 4 * 9, where .. ": every part is drawn, " .. #w.draws .. " calls")

		if spawn_order then
			Stacking.check_spawn_order(t, w.draws, records, 0, where)
			t.same(caps(), { 7, 17, 27, 37 }, where)
		else
			Stacking.check(t, w.draws, records, 0, where)
			Stacking.check_list(t, w.runtime.drawing, entries, 4, where)

			if not scanned then
				t.same(caps(), { 7, 25, 13, 19 }, where)
			end
		end

		t.eq(w.runtime.n_drawn, 4, where .. ": the counter")
	end

	check(false, "from the start")
	w.runtime.dev.spawn_order = true
	check(true, "turned off")
	check(true, "the frame after")
	w.runtime.dev.spawn_order = false
	check(false, "on again")

	-- The knob outlives the HUD, as the others do, and so does its default.
	for _, spawn_order in ipairs({ true, false }) do
		w.runtime.dev.spawn_order = spawn_order
		w:destroy_hud()
		w:create_hud()
		fight()
		check(spawn_order, "after a HUD rebuild, spawn_order " .. tostring(spawn_order), true)
	end
end)

-- The damage numbers an ordinary fight makes, by the mod's own rules: hits less than 0.2 s apart in one number, but
-- for critical ones, and 3 s each. A DoT that ticks every 0.5 s alone keeps 6 on an enemy, one with melee on top up
-- to 12. Only an autogun's critical hits, each a number and the next hit another, make more for a moment.
test("the nearest on top in an ordinary fight with up to 16 healthbars: no farther enemy's damage number lies at or over a nearer one's label, icon or stack number, but for an autogun's 13th and later ones", function(t)
	local Stacking = dofile(t.root .. "tests/Healthbars/support/stacking.lua")
	-- By what hits an enemy, over the frames looked at: those with 5 numbers or more, the numbers in all, the most in
	-- a frame, those with a number at or over a nearer enemy's label, icon or stack number, and those with a critical
	-- hit's as the newest.
	local seen = {}

	for _, kind in ipairs({ "DoT", "DoT and melee", "DoT and autogun" }) do
		seen[kind] = { frames = 0, five = 0, numbers = 0, most = 0, over = 0, crits = 0 }
	end

	for case, count in ipairs({ 2, 5, 10, 16 }) do
		local w = world(t, { is_server = case % 2 == 0, buffs = true,
			settings = { show_damage_numbers = true, show_armour_type = true, bleed = true, skullcrusher = true },
			localize = { loc_weapon_stats_display_armored = "Flak Armour" },
			features = { show_dots = true, show_debuffs = true, show_damage_numbers = true, show_info_label = true } })
		local rng, enemies, kind_of = count * 7331, {}, {}

		local function random(n)
			rng = rng * 16807 % 2147483647

			return rng % n + 1
		end

		w:create_hud()
		w.runtime.dev.los_assume_clear = true

		for i = 1, count do
			local unit = w:spawn({ position = { 0.4 * (i % 5) - 0.8, 5 + i, 0 }, breed = WIDTH_BREED, max = 1e6 })
			-- Two in three are hit in melee, 1.5 times a second, or by an autogun, 10 times, a tenth of the hits critical.
			local kind = i % 3 == 0 and "DoT" or i % 3 == 1 and "DoT and melee" or "DoT and autogun"
			local enemy = { unit = unit, hits = { { every = 0.5, crit = 0 } } }

			if kind ~= "DoT" then
				enemy.hits[2] = { every = kind == "DoT and melee" and 0.67 or 0.1, crit = 10 }
			end

			for _, hit in ipairs(enemy.hits) do
				hit.due = w.t + hit.every * random(100) / 100
			end

			enemies[i], kind_of[unit] = enemy, kind
			w:add_buff(unit, "bleed", 1 + i % 9)
			w:add_buff(unit, "increase_damage_received_while_staggered", 2)
		end

		for frame = 1, 40 * 60 do
			for i, enemy in ipairs(enemies) do
				-- To and fro past each other.
				w.positions[enemy.unit][2] = 5 + i + 2 * math.sin(frame / 60 * (0.3 + 0.05 * i) + i)

				for _, hit in ipairs(enemy.hits) do
					if w.t >= hit.due then
						hit.due = hit.due + hit.every
						w:hit(enemy.unit, 5 + random(60), { critical = random(100) <= hit.crit })
					end
				end

				-- The effects behind the icons last on.
				if frame % 60 == 0 then
					w:add_buff(enemy.unit, "bleed", 1)
					w:add_buff(enemy.unit, "increase_damage_received_while_staggered", 1)
				end
			end

			-- After 4 s, every third frame.
			if frame > 240 and frame % 3 == 0 then
				local where = string.format("%d enemies, frame %d", count, frame)
				local records, entries = drawn_records(t, w, Stacking)
				local ranks, calls = Stacking.check(t, w.draws, records, 0, where)
				local first = Stacking.first_over(ranks, calls)

				t.eq(#records, count, where .. ": every enemy's healthbar is drawn")

				for k, e in ipairs(entries) do
					local s = seen[kind_of[e.unit]]
					local n, groups = 0, {}

					for _, part in ipairs(records[k].parts) do
						n = n + (part.age and 1 or 0)
						groups[part.group] = (groups[part.group] or 0) + (part.age and 0 or 1)
					end

					t.ok(groups.texts >= 1 and groups.slots >= 4, where .. ": a label, two icons and their numbers")

					if first[k] and first[k] <= 12 then
						t.fail(string.format("%s: number %d of %d of an enemy with a %s lies at or over a nearer one's label, icon or stack number",
							where, first[k], n, kind_of[e.unit]))
					end

					s.frames, s.five, s.numbers = s.frames + 1, s.five + (n >= 5 and 1 or 0), s.numbers + n
					s.most, s.over = math.max(s.most, n), s.over + (first[k] and 1 or 0)
					s.crits = s.crits + (e.num_head and e.num_head.crit and 1 or 0)
				end
			else
				w:frame()
			end
		end
	end

	for kind, s in pairs(seen) do
		local what = string.format("%s: %d frames, %.1f numbers on average, most %d, 5 or more in %.0f %%, over a nearer enemy's in %.2f %%, the newest critical in %.0f %%",
			kind, s.frames, s.numbers / s.frames, s.most, 100 * s.five / s.frames, 100 * s.over / s.frames, 100 * s.crits / s.frames)
		local autogun = kind == "DoT and autogun"

		-- The fight is as crowded as it should be: 5 numbers and more nearly all the time.
		t.ok(s.frames > 5000 and s.numbers / s.frames > 6 and s.five / s.frames > (autogun and 0.7 or 0.99), what)
		t.ok(kind == "DoT" and s.crits == 0 or s.crits / s.frames > 0.03, what)
		t.ok(autogun and s.over / s.frames < 0.03 or s.over == 0 and s.most <= 12, what)
	end
end)

test("the nearest on top through a random fight: enemies that come, walk, hide, die and vanish, entries reused in the same frame, the HUD rebuilt", function(t)
	local Stacking = dofile(t.root .. "tests/Healthbars/support/stacking.lua")
	local reused, frames, empty, most, shared, rebuilt = 0, 0, 0, 0, 0, 0

	for seed = 1, 8 do
		local w = world(t, { is_server = seed % 2 == 0, settings = { post_kill_display_duration = seed % 3, show_armour_type = true },
			localize = { loc_weapon_stats_display_armored = "Flak Armour" }, features = { show_info_label = seed % 4 < 2 } })
		local rng, units = seed * 6271, {}
		local peak = 0
		-- The enemy each entry stood for when it was last drawn, and in which frame.
		local enemy_of, drawn_in = {}, {}

		local function random(n)
			rng = rng * 16807 % 2147483647

			return rng % n + 1
		end

		local function place()
			return { (random(120) - 60) / 10, 3 + random(200) / 10, 0 }
		end

		local function check_detached(where)
			local drawing = w.runtime.drawing

			t.eq(drawing.n_order, 0, where)
			Stacking.check_rest(t, drawing, 0, peak, where)
		end

		w:create_hud()
		-- Every enemy a record in clear view, from its first frame on.
		w.runtime.dev.force_visible, w.runtime.dev.los_assume_clear = true, true

		for i = 1, 10 + 5 * seed do
			units[i] = w:spawn({ position = place(), breed = WIDTH_BREED })
		end

		for frame = 1, 150 do
			local where = string.format("fight %d, frame %d", seed, frame)

			for _, unit in ipairs(units) do
				local p = w.positions[unit]

				p[1], p[2] = p[1] + (random(9) - 5) / 20, math.max(1, p[2] + (random(9) - 5) / 15)
			end

			local index = random(#units)
			local unit = units[index]
			local op = random(14)

			if op <= 2 then
				units[#units + 1] = w:spawn({ position = place(), breed = WIDTH_BREED })
			elseif op == 3 and w.G.HEALTH_ALIVE[unit] then
				w:kill(unit)
			elseif op == 4 and #units > 1 then
				-- The body goes, dead or alive.
				w:delete(unit)
				table.remove(units, index)
			elseif op <= 7 then
				-- Another enemy under the same handle: its entry is released and taken again before the frame.
				w:spawn({ unit = unit, position = place(), breed = WIDTH_BREED })
			elseif op == 8 then
				w.runtime.drop(unit)
				units[#units + 1] = w:spawn({ position = place(), breed = WIDTH_BREED })
			elseif op == 9 then
				w.blocked[unit] = not w.blocked[unit] or nil
			elseif op == 10 then
				w.camera.pos[2] = w.camera.pos[2] == 0 and 60 or 0
			elseif op == 11 then
				w.camera.pos[1] = (random(40) - 20) / 10
			elseif op == 12 and random(3) == 1 then
				-- The other order for a frame.
				w.runtime.dev.spawn_order = true
				w:frame()
				w.runtime.dev.spawn_order = false
			elseif op == 13 and random(3) == 1 then
				w:destroy_hud()
				check_detached(where .. ": the HUD destroyed")
				w:create_hud()
				check_detached(where .. ": the next HUD")
				rebuilt = rebuilt + 1
			end

			local records, entries = drawn_records(t, w, Stacking)

			peak = math.max(peak, #entries, w.runtime.drawing.n_drawn)
			Stacking.check(t, w.draws, records, 0, where)

			if entries[1] then
				Stacking.check_list(t, w.runtime.drawing, entries, peak, where)
			else
				t.eq(#w.draws, 0, where)
				empty = empty + 1
			end

			for _, e in ipairs(entries) do
				if enemy_of[e] and enemy_of[e] ~= e.seq and drawn_in[e] == frame - 1 then
					reused = reused + 1
				end

				enemy_of[e], drawn_in[e] = e.seq, frame
			end

			frames, most, shared = frames + 1, math.max(most, #entries), shared + (#entries > 29 and 1 or 0)
		end
	end

	-- What the fights reach: entries drawn as one enemy and in the next frame as another among them.
	t.ok(reused >= 30, "entries drawn as another enemy in the next frame: " .. reused)
	t.ok(empty >= 50 and most > 31 and shared >= 20 and rebuilt >= 5, string.format("%d of %d frames with nothing drawn, up to %d records, %d frames past the places, %d HUDs",
		empty, frames, most, shared, rebuilt))
end)

-- ---------------------------------------------------------------------------
-- Update and draw
-- ---------------------------------------------------------------------------

test("a hit bar is drawn after its first ray; nothing to show costs no camera call", function(t)
	local w = world(t)
	local a = w:spawn()
	local b = w:spawn()

	w:create_hud()
	w:frames(3)

	-- Only candidates: the draw stops before the camera.
	w:clear_counts()
	w:frames(5)
	t.eq(w.counts["Camera.local_position"], nil)
	t.eq(w.runtime.n_drawn, 0)

	w:hit(a, 100)
	w:frame()
	-- "Settle": in view and wanted, but without a result it shows nothing yet; its first ray is out.
	t.eq(w.st.n_want, 1)
	t.eq(w.runtime.n_drawn, 0)
	t.eq(w.game_mode.queued, 1)

	w:frame()
	w:frame()
	t.eq(w:entry(a).los, 1)
	t.eq(w.runtime.n_drawn, 1)

	-- The bar's own calls went through the engine functions with the HUD's layer.
	w:clear_counts()
	w:frame()
	t.eq(w.counts["Gui2.bitmap"], 1)
	t.ok(w.counts["Gui2.rect"] >= 1)
	t.eq(w.draws[#w.draws].material, "content/ui/materials/bars/simple/end")
	t.eq(w.render_settings.start_layer, 0, "UIHud restored the start layer")
	t.eq(w.runtime.has(b), true)
end)

test("a bar that dies while the HUD is hidden is placed by the unit its handle names when the HUD is back", function(t)
	local w = world(t, { settings = { post_kill_display_duration = 2 } })
	local unit = w:spawn()
	local natives = w.natives
	local world_position = natives.Unit_world_position
	local heads = { [unit] = true }

	-- Node lookups by unit: the enemy has its head (7), any other unit only its root (1); an index
	-- the unit has no node for is an error, as an engine call with it is.
	natives.Unit_has_node = function(u, name)
		return name == "j_head" and heads[u] == true
	end
	natives.Unit_world_position = function(u, node)
		assert(node == 1 or node == 7 and heads[u], "Unit.world_position with a node the unit has not")

		return world_position(u, node)
	end

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)
	t.eq(w.runtime.n_drawn, 1)
	t.eq(w:entry(unit).node, 7)

	-- The HUD is hidden (the tactical overlay): no update and no draw, while unit_died still comes.
	-- The enemy dies, its body is deleted, and its handle comes back for a unit without health or a
	-- head node.
	w:kill(unit)
	w:delete(unit)
	w.G.ALIVE[unit] = 1
	w.env.units[unit] = {}
	heads[unit] = nil

	-- The HUD is back: the death is taken, and the dead bar is placed at that unit's root.
	w:frames(2)

	local e = w:entry(unit)

	t.eq(e.dying, true)
	t.eq(w.runtime.n_drawn, 1)
	t.eq(e.node, 1)
end)

test("sleep: the draw returns before any camera work; the records still update", function(t)
	local w = world(t)
	local unit = w:spawn()

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)
	t.eq(w.runtime.n_drawn, 1)

	w.runtime.dev.sleep = true
	w:clear_counts()
	w:frames(3)
	t.eq(w.counts["Camera.local_position"], nil)
	t.eq(w.counts["Gui2.rect"], nil)
	t.eq(w.runtime.n_drawn, 0)
	t.eq(w.st.n_want, 1)

	w.runtime.dev.sleep = false
	w:frame()
	t.eq(w.runtime.n_drawn, 1)
end)

test("force_visible makes every seeded candidate a visible record", function(t)
	local w = world(t)

	for _ = 1, 5 do
		w:spawn()
	end

	w:create_hud()
	w.runtime.dev.force_visible = true
	w:frames(4)
	t.eq(w.st.n_recs, 5)
	t.eq(w.st.n_want, 5)
	t.eq(w.runtime.n_drawn, 5)
end)

test("los_clear: bars behind walls are drawn while it is set, and their rays still go out", function(t)
	local w = world(t)
	local units = {}

	for i = 1, 4 do
		units[i] = w:spawn()
	end

	w.blocked[units[1]] = true
	w.blocked[units[2]] = true
	w:create_hud()
	w.runtime.dev.force_visible = true
	w:frames(6)
	t.eq(w.runtime.n_drawn, 2, "the two behind walls are hidden")

	-- los_assume_clear only sets a new record's start value: a record behind a wall still fades out.
	w.runtime.dev.los_assume_clear = true
	w:run(1)
	t.eq(w.runtime.n_drawn, 2)

	-- los_clear: the next result of each counts as clear.
	local sight = w.runtime.sight
	local rays = sight.n_first_rays + sight.n_refresh_rays

	w.runtime.dev.los_clear = true
	w:run(1)
	t.eq(w.runtime.n_drawn, 4)
	t.eq(w:entry(units[1]).los, 1)
	t.ok(sight.n_first_rays + sight.n_refresh_rays - rays >= 30, "the rays go on")

	w.runtime.dev.los_clear = false
	w:run(1)
	t.eq(w.runtime.n_drawn, 2, "the walls count again")
end)

test("an inactive snapshot drops every entry and the frames return at once; ensure brings them back", function(t)
	local w = world(t)
	local units = {}

	for i = 1, 3 do
		units[i] = w:spawn()
	end

	w:create_hud()
	w:frames(2)
	w:hit(units[1], 100)
	w:frames(2)
	t.eq(w.st.n_recs, 1)

	-- Outside the Psykhanium with "only active in the Psykhanium" (Healthbars.lua sets the flag).
	w.env.mod._inactive_outside_psykhanium = true
	w.runtime.refresh_cfg()
	t.eq(w.runtime.cfg.active, false)
	t.eq(w.st.n_recs + w.st.n_cands, 0)
	t.eq(w.st.bound, true, "still attached")

	local last_t = w.st.last_t

	w:clear_counts()
	w:frames(3)
	t.eq(w.st.last_t, last_t, "the update returned")
	t.eq(w.counts["Camera.local_position"], nil, "the draw returned")

	-- The init hook adds nothing while inactive.
	local late = w:spawn()

	t.eq(w.runtime.has(late), false)

	w.env.mod._inactive_outside_psykhanium = false
	w.runtime.refresh_cfg()

	for i = 1, 3 do
		t.eq(w.runtime.ensure(units[i]), true)
	end

	t.eq(w.runtime.ensure(late), true)
	t.eq(w.st.n_cands, 4)
end)

test("the settings snapshot follows the settings", function(t)
	local w = world(t, { settings = { show_bar = true, post_kill_display_duration = 4 } })

	w:create_hud()
	t.eq(w.runtime.cfg.show_bar, true)
	t.eq(w.runtime.cfg.post_kill, 4)

	w.env.settings.show_bar = false
	w.env.settings.post_kill_display_duration = 30
	w.runtime.refresh_cfg()
	t.eq(w.runtime.cfg.show_bar, false)
	t.eq(w.runtime.cfg.post_kill, 10, "clamped as the marker clamps it")
end)

-- ---------------------------------------------------------------------------
-- Damage numbers
-- ---------------------------------------------------------------------------

-- The stand-in bar logic gives fractions after every update, so its records never settle and never
-- go back to the candidates. Here it gives them at its first update and when the health changed, as
-- the game's settles once its animations end (hud_health_bar_logic.lua:32, 41-88).
local function settling(w)
	local Logic = w.deps.HudHealthBarLogic

	function Logic:new(bar_settings)
		return setmetatable({ settings = bar_settings, fraction = 1, first = true, changed = true }, Logic)
	end

	function Logic:update(dt, t, fraction)
		self.changed = self.first or fraction ~= self.fraction
		self.first = false
		self.fraction = fraction
	end

	function Logic:animated_health_fractions()
		if self.changed then
			return self.fraction, self.fraction, 1
		end
	end

	return w
end

-- A world with the damage numbers on (the setting and every breed's switch).
local function numbers_world(t, options)
	options = options or {}

	local settings = { show_damage_numbers = true }
	local features = { enabled = true, show_healthbar = true, show_damage_numbers = true }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	options.settings = settings
	options.features = features

	return settling(world(t, options))
end

local function texts_of(w)
	local list = {}

	for i = 1, #w.draws do
		if w.draws[i].kind == "text" then
			list[#list + 1] = w.draws[i]
		end
	end

	return list
end

test("the runtime's records make damage numbers and its draw draws them, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local unit = w:spawn()

		w:create_hud()
		w:frames(2)
		w:hit(unit, 100)
		w:frames(3)

		local records = w.runtime.records
		local e = w:entry(unit)

		t.eq(records.draws_numbers, true, where)
		t.eq(e.nums_on, true, where)
		t.eq(e.n_num, 1, where)

		w:clear_counts()
		w:frame()

		local texts = texts_of(w)

		t.eq(#texts, 1, where)
		t.eq(texts[1].text, 100, where)
		t.eq(w.runtime.n_texts, 1, where)
		-- The text before the bar's calls.
		t.eq(w.draws[1].kind, "text", where)
		w:check_invariants(t)
	end
end)

test("a record that shows only its numbers (its bar off) is wanted and drawn while it has them", function(t)
	local w = numbers_world(t, { features = { show_healthbar = false } })
	local unit = w:spawn()

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)
	t.eq(w.st.n_want, 1)
	t.eq(w:entry(unit).bar_on, false)
	w:clear_counts()
	w:frame()
	t.eq(#texts_of(w), 1)
	t.eq(w.counts["Gui2.rect"], nil)
	t.eq(w.counts["Gui2.bitmap"], nil)
	t.eq(w.runtime.n_drawn, 0, "no bar")
	t.eq(w.runtime.drawing.n_drawn, 1, "one record drawn")

	-- The number runs out after 3 s in view: the record is not wanted any more.
	w:run(3)
	t.eq(w:entry(unit).n_num, 0)
	t.eq(w.st.n_want, 0)
	w:clear_counts()
	w:frame()
	t.eq(w.counts["Camera.local_position"], nil, "nothing to show, no camera call")
end)

test("the runtime's records keep a candidate killed for its DPS report alone, and its draw draws the report", function(t)
	local w = settling(world(t, { settings = { show_dps = true, dps_report_duration = 3, post_kill_display_duration = 0 } }))
	local unit = w:spawn()

	w:create_hud()
	w:frames(2)
	t.eq(w.runtime.records.draws_dps, true)

	-- A one-shot kill: the candidate is kept for its report, with its bar hidden.
	w:kill(unit)
	w:frame()

	local e = w:entry(unit)

	t.eq(e.state, w.Records.REC)
	t.eq(e.bar_on, false)
	t.eq(e.dps_text, "1000 DPS")
	t.eq(w.st.n_want, 1)
	w:clear_counts()
	w:frame()

	local texts = texts_of(w)

	t.eq(#texts, 1)
	t.eq(texts[1].text, "1000 DPS")
	t.eq(w.counts["Gui2.rect"], nil)
	t.eq(w.runtime.n_dps, 1)
	t.eq(w.runtime.drawing.n_drawn, 1, "a record drawn for its report")

	local out = w.runtime.dev_snapshot({})

	t.eq(out.dps_reports, 1)

	-- 3 s later the report is gone, and so is the record.
	w:run(3.1)
	t.eq(w:entry(unit), nil)
	w:clear_counts()
	w:frame()
	t.eq(w.runtime.n_dps, 0)
	t.eq(w.counts["Camera.local_position"], nil, "nothing to show, no camera call")
end)

test("the runtime's records keep the info label, localized once per HUD, and its draw draws it", function(t)
	local breed = { name = "renegade_berzerker", display_name = "loc_breed_display_name_renegade_berzerker",
		hit_zone_weakspot_types = {}, armor_type = "armored" }
	local w = settling(world(t, {
		settings = { show_armour_type = true },
		features = { enabled = true, show_healthbar = true, show_info_label = true, info_label_content = "armour_type" },
	}))

	w.env.localize.loc_weapon_stats_display_armored = "Flak Armour"

	local a, b = w:spawn({ breed = breed }), w:spawn({ breed = breed })

	w:create_hud()
	w:frames(2)
	t.eq(w.runtime.records.draws_labels, true)
	w:hit(a, 100)
	w:hit(b, 100)
	w:frames(3)
	t.eq(w:entry(a).label, "Flak Armour")
	t.eq(w.n_localize, 1, "one key, localized once")
	w:clear_counts()
	w:frame()

	local texts = texts_of(w)

	t.eq(#texts, 2)
	t.eq(texts[1].text, "Flak Armour")
	t.eq(w.runtime.n_texts, 2)

	-- A new HUD localizes again.
	w:destroy_hud()
	w:create_hud()
	w:frames(2)
	w:hit(a, 100)
	w:frames(2)
	t.eq(w:entry(a).label, "Flak Armour")
	t.eq(w.n_localize, 2)
end)

-- The camera looks away from every enemy (they are all behind it), or back.
local function look_away(w, away)
	w.camera.pos[2] = away and 100 or 0
end

-- `seconds` in which the HUD has no camera: the records are updated and nothing is drawn, so no number counts down. Only so
-- does one outlive its record's window, fade and quiet second.
local function without_camera(w, seconds)
	local camera = w.camera

	w.camera = nil
	w:run(seconds)
	w.camera = camera
end

test("numbers of an enemy out of view run out in their 3 s: back earlier the rest of its time is drawn, back later nothing", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = numbers_world(t, { is_server = is_server })
		local unit, other = w:spawn({ position = { 0, 8, 0 } }), w:spawn({ position = { 1, 8, 0 } })
		local out = {}

		w:create_hud()
		w:frames(2)
		w:hit(unit, 100)
		w:frames(3)

		local e = w:entry(unit)
		local number = e.num_head
		local time, now = number.time, w.t

		-- 2 s behind the camera, and in the first of them a critical hit on another enemy that is there.
		look_away(w, true)
		w:run(0.5)
		w:hit(other, 80, { critical = true })
		w:run(1.5)
		t.eq(w.runtime.n_texts, 0, where)
		t.eq(e.num_head, number, where)
		t.near(number.time, time + (w.t - now), 1e-9, where .. ": as old as in view")
		look_away(w, false)
		w:clear_counts()
		w:frame()

		local texts = texts_of(w)

		t.eq(#texts, 1, where .. ": drawn again at once")
		t.eq(texts[1].text, 100, where)
		t.near(texts[1].font_size, 14.4 * 1.2 * (1 - (number.time - 2)), 1e-9, where .. ": as far into its shrinking")

		-- The other enemy's first ray goes out now, as it was not in view before.
		w:frames(9)
		w:clear_counts()
		w:frame()
		texts = texts_of(w)
		t.eq(#texts, 2, where)

		-- The scan at the HUD's creation gives the enemies their order, which is any.
		local critical = texts[1].text == 80 and texts[1] or texts[2]

		t.eq(critical.text, 80, where)
		t.near(critical.font_size, 17 * 1.5, 1e-9, where .. ": a critical one, long done with popping in")
		w:run(0.8)
		t.eq(e.n_num, 0, where .. ": 3 s after its hit")
		t.eq(w:entry(other).n_num, 1, where)

		-- Four hits, then away for longer than their time, but not than the window: nothing pops up with the healthbar.
		for _ = 1, 4 do
			w:hit(unit, 50)
			w:run(0.25)
		end

		t.ok(e.n_num >= 3, where .. ": " .. e.n_num .. " numbers")
		look_away(w, true)
		w:run(3.1)
		t.eq(e.n_num, 0, where)
		t.eq(w.st.num_pool.n_live, 0, where .. ": all back in the pool")
		t.eq(w.st.num_pool.n_free, w.st.num_pool.n_created, where)
		look_away(w, false)
		w:clear_counts()
		w:frame()
		t.eq(e.state, w.Records.REC, where)
		t.ok(w.counts["Gui2.rect"], where .. ": its healthbar")
		t.eq(#texts_of(w), 0, where .. ": and no number")

		-- So a record out of view goes back to the candidates without numbers.
		w:hit(unit, 50)
		w:frames(3)
		look_away(w, true)
		w:run(7)
		t.eq(e.state, w.Records.CAND, where)
		t.eq(e.ni, 0, where)
		w.runtime.dev_snapshot(out)
		t.eq(out.numbered_demotions, 0, where)
		w:check_invariants(t)
	end
end)

test("the limit of numbers holds out of view too, and the numbers that are left run out there", function(t)
	local w = numbers_world(t, { settings = { damage_number_limit = 2 } })
	local unit = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(2)
	w:hit(unit, 5)
	w:frames(12)
	look_away(w, true)

	for i = 1, 5 do
		w:hit(unit, 10 * i)
		w:run(0.3)
		t.ok(w:entry(unit).n_num <= 2, "hit " .. i)
	end

	local e = w:entry(unit)

	t.eq(w.st.num_pool.n_live, 2, "the older ones are back in the pool")
	look_away(w, false)
	w:clear_counts()
	w:frame()

	local texts = texts_of(w)

	t.eq(#texts, 2)
	t.same({ texts[1].text, texts[2].text }, { 50, 40 }, "the two newest")
	look_away(w, true)
	w:run(2.75)
	t.eq(e.n_num, 0)
	t.eq(w.st.num_pool.n_live, 0)
	w:check_invariants(t)
end)

test("a hidden HUD's numbers stand still, in view and out of it", function(t)
	for _, away in ipairs({ false, true }) do
		local w = numbers_world(t)
		local unit = w:spawn({ position = { 0, 8, 0 } })

		w:create_hud()
		w:frames(2)
		w:hit(unit, 100)
		w:frames(3)
		look_away(w, away)
		w:frames(3)

		local number = w:entry(unit).num_head
		local time = number.time

		-- UIHud updates and draws no element meanwhile (the tactical overlay), while the time goes on.
		local hud = w.hud

		w.hud = nil
		w:run(4)
		w.hud = hud
		t.eq(number.time, time)
		look_away(w, false)
		w:clear_counts()
		w:frame()
		t.near(number.time, time + 1 / 60, 1e-12, "one frame more")
		t.eq(#texts_of(w), 1, "drawn for the rest of its time")
	end
end)

test("a record that goes back to the candidates keeps its numbers, which count down once a frame wherever it is, with no engine call", function(t)
	local w = numbers_world(t)
	local unit = w:spawn({ position = { 0, 8, 0 } })
	local out = {}

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)

	local e = w:entry(unit)
	local number = e.num_head
	local time = number.time

	t.ok(time > 0, "the number counted down while in view")

	-- After the window and the fade the camera is back within the quiet second, so the frame of the demotion is drawn.
	without_camera(w, 6)
	t.eq(e.state, w.Records.REC)
	t.eq(number.time, time, "nothing drawn, nothing counted down")

	local frames = 0

	while e.state == w.Records.REC do
		w:frame()
		frames = frames + 1
		t.near(number.time, time + frames / 60, 1e-9, "frame " .. frames)
		t.ok(frames < 60, "within the quiet second")
	end

	t.ok(frames > 1)
	t.ok(e.ni > 0, "numbered")
	w.runtime.dev_snapshot(out)
	t.eq(out.numbered_candidates, 1)
	t.eq(out.numbered_demotions, 1)
	w:check_invariants(t)

	-- Nothing is wanted, but the draw runs for the candidate: the camera is read, the enemy is not placed and nothing drawn.
	for _, away in ipairs({ false, true }) do
		look_away(w, away)
		w:clear_counts()

		local queued = w.game_mode.queued

		w:frame()
		frames = frames + 1
		t.near(number.time, time + frames / 60, 1e-9, "a candidate's")
		t.eq(w.st.n_want, 0)
		t.eq(w.counts["Camera.local_position"], 1)
		t.eq(w.counts["Unit.world_position"], nil)
		t.eq(w.counts["Camera.world_to_screen"], nil)
		t.eq(w.counts["Gui2.slug_text"], nil)
		t.eq(w.counts["Gui2.rect"], nil)
		t.eq(w.game_mode.queued, queued, "no ray for it")
	end

	-- A hit makes it a record again, and both numbers are drawn once its ray is back: the old one for the rest of its time.
	look_away(w, false)
	w:hit(unit, 30)

	repeat
		w:clear_counts()
		w:frame()
		frames = frames + 1
		t.near(number.time, time + frames / 60, 1e-9, "over the promotion and the first texts")
		t.ok(frames < 120, "drawn")
	until #texts_of(w) > 0

	t.eq(e.state, w.Records.REC)
	t.eq(e.n_num, 2)
	t.eq(#texts_of(w), 2)

	-- A candidate again, behind the camera it runs out within 3 s; the next update takes it off the list.
	without_camera(w, 6.6)
	t.ok(e.ni > 0)
	look_away(w, true)
	w:run(3.05)
	t.eq(e.n_num, 0)
	t.eq(e.ni, 0)
	t.eq(e.state, w.Records.CAND)
	t.eq(w.st.num_pool.n_live, 0)
	w:check_invariants(t)

	-- No record and no numbered candidate: no camera call.
	w:clear_counts()
	w:frames(3)
	t.eq(w.counts["Camera.local_position"], nil)
end)

-- The quiet second after the window and the fade, before the demotion: the record shows nothing, and
-- with no other record and no numbered candidate only its numbers keep the runtime's draw running
-- (HealthbarsRuntime.lua R.draw's n_want gate).
test("a record in its quiet second with numbers is wanted, so they count down with nothing else to draw", function(t)
	local w = numbers_world(t)
	local unit = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)

	local e = w:entry(unit)

	for _ = 1, 900 do
		if e.vis == 0 then
			break
		end

		without_camera(w, 1 / 60)
	end

	t.eq(e.vis, 0, "the window and the fade ran out")
	without_camera(w, 0.1)
	t.eq(e.state, w.Records.REC, "not demoted yet")
	t.eq(e.n_num, 1)
	t.eq(w.st.n_numc, 0)

	for _, away in ipairs({ false, true }) do
		local time = e.num_head.time

		look_away(w, away)
		w:clear_counts()
		w:frame()
		t.eq(w.st.n_want, 1)
		t.near(e.num_head.time, time + 1 / 60, 1e-12, away and "out of view" or "in view")
		t.eq(w.counts["Unit.world_position"], nil, "not placed for them")
	end
end)

-- R2's fields of an entry, as test_records.lua counts them.
local TEXT_FIELDS = {
	breed = true, damage0 = true, ni = true, hit_ws = true, hit_crit = true, hit_t = true, nums_on = true,
	num_head = true, n_num = true, num_next = true, label = true, label_zoned = true, zone = true, trev = true,
	dps_text = true,
}

test("with every text off, the runtime's update and draw read no text field of a record in its quiet frames", function(t)
	local w = settling(world(t, {
		settings = { show_damage_numbers = false, show_armour_type = false, show_dps = false },
	}))
	local unit = w:spawn()

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)
	t.eq(w.runtime.cfg.text, false)

	-- The entry's fields move into a shadow table behind a metatable that counts the reads of R2's.
	local e = w:entry(unit)
	local shadow, reads = {}, 0

	for k, v in pairs(e) do
		shadow[k] = v
	end

	for k in pairs(shadow) do
		e[k] = nil
	end

	setmetatable(e, {
		__index = function(_, key)
			if TEXT_FIELDS[key] then
				reads = reads + 1
			end

			return shadow[key]
		end,
		__newindex = function(_, key, value)
			shadow[key] = value
		end,
	})

	w:clear_counts()
	w:frames(60)
	t.eq(shadow.state, w.Records.REC, "still a record")
	t.ok(w.counts["Gui2.rect"], "its bar drawn")
	t.eq(reads, 0, "no text field read")
end)

test("the knob sleep holds the records' numbers and the numbered candidates'", function(t)
	local w = numbers_world(t)
	local unit = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frame()

	local e = w:entry(unit)
	local number = e.num_head
	local time = number.time

	w.runtime.dev.sleep = true
	w:frames(5)
	t.eq(e.state, w.Records.REC)
	t.eq(number.time, time, "a record's")
	w:run(7)
	t.ok(e.ni > 0)
	t.eq(number.time, time, "a candidate's")
	w.runtime.dev.sleep = false
	w:frame()
	t.near(number.time, time + 1 / 60, 1e-12)
end)

test("detach, a HUD rebuild and a second element each let go of the numbered candidates and their numbers", function(t)
	local w = numbers_world(t)
	local units = { w:spawn({ position = { -1, 8, 0 } }), w:spawn({ position = { 1, 8, 0 } }) }

	local function make_members()
		w:frames(2)

		for i = 1, 2 do
			w:hit(units[i], 100)
		end

		w:frame()
		without_camera(w, 7)
		t.eq(w.st.n_numc, 2)
		t.eq(w.st.num_pool.n_live, 2)
	end

	-- Detach (the HUD is destroyed).
	w:create_hud()
	make_members()

	local st = w.st

	w:destroy_hud()
	t.eq(st.n_numc, 0)
	t.eq(st.numc[1], nil)
	t.eq(st.num_pool.n_live, 0)
	t.eq(st.num_pool.n_free, st.num_pool.n_created)

	-- A new HUD while the old one is still attached.
	w:create_hud()
	make_members()
	w:create_hud()
	t.eq(st.n_numc, 0)
	t.eq(st.num_pool.n_live, 0)
	w:check_invariants(t)
end)

test("a numbered candidate whose handle comes back as a unit without health or head is let go before the draw", function(t)
	local w = numbers_world(t)
	local unit = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frame()
	without_camera(w, 7)

	local e = w:entry(unit)

	t.ok(e.ni > 0)
	t.eq(e.node, 7, "the head node cached while it was a record")

	-- The unit is deleted and its handle comes back as a unit without health and without a head node
	-- (the stand-in's Unit.world_position errors on node 7 for it).
	w:delete(unit)
	w.G.ALIVE[unit] = 1
	w.env.units[unit] = {}
	w.headless[unit] = true
	w:clear_counts()
	w:frame()
	t.eq(w:entry(unit), nil, "released by the update")
	t.eq(w.st.n_numc, 0)
	t.eq(w.counts["Unit.world_position"], nil)
	t.eq(w.st.num_pool.n_live, 0)
	w:check_invariants(t)
end)

-- ---------------------------------------------------------------------------
-- The HUD-created check and the counters
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- An error in the update or the draw
-- ---------------------------------------------------------------------------

-- A fight with a bar in view and a ray on its way.
local function failing(t, options)
	local logged = {}

	options = options or {}
	options.log_error = function(text, callstack)
		logged[#logged + 1] = { text = text, callstack = callstack }
	end

	local w = world(t, options)

	w.G.Script = w.G.Script or {}
	w.G.Script.callstack = function()
		return "the engine's call stack"
	end

	local a, b = w:spawn(), w:spawn()

	w:create_hud()
	w:frames(3)
	w:hit(a, 100)
	w:frames(4)
	t.eq(w.runtime.n_drawn, 1)
	w:hit(b, 100)
	w:frame()
	t.ok(w.game_mode.queued > 0, "a ray is on its way")

	return w, logged, a, b
end

-- Each breaks something the next frame's update or draw reads, and returns the repair.
local BREAKS = {
	update = function(w, a)
		local extension = w.G.ScriptUnit.has_extension(a, "health_system")
		local damage_taken = extension.damage_taken

		extension.damage_taken = function()
			error("a changed health extension")
		end

		return function()
			extension.damage_taken = damage_taken
		end
	end,
	draw = function(w)
		local camera = w.hud.player_camera

		w.hud.player_camera = function()
			error("a changed camera")
		end

		return function()
			w.hud.player_camera = camera
		end
	end,
}

for _, where in ipairs({ "update", "draw" }) do
	test("an error in the element's " .. where .. ": the frame goes on, one message, no healthbars until the next HUD, which has them again",
		function(t)
			for _, is_server in ipairs({ true, false }) do
				local w, logged, a, b = failing(t, { is_server = is_server })
				local runtime = w.runtime
				local old_records = runtime.records
				local repair = BREAKS[where](w, a)

				w:hit(a, 10)
				-- No error reaches UIHud (w:frame would raise it), and the later frames don't try again.
				w:frame()
				t.eq(#logged, 1)
				t.ok(logged[1].text:find("a changed " .. (where == "draw" and "camera" or "health extension"), 1, true),
					logged[1].text)
				t.eq(logged[1].callstack, "the engine's call stack")
				t.eq(runtime.n_failures, 1)
				t.eq(runtime.attached, false)
				t.eq(runtime.records, false)
				t.eq(w.element._runtime, false)
				w:clear_counts()
				w:frames(10)
				t.eq(#logged, 1, "one message")
				t.eq(w.counts["Gui2.rect"], nil)
				t.eq(w.counts["Gui2.bitmap"], nil)

				-- Every other way into the runtime is quiet meanwhile.
				local c = w:spawn()

				runtime.on_health_extension(c, w.G.ScriptUnit.has_extension(c, "health_system"))
				t.eq(runtime.has(a), false)
				t.eq(runtime.ensure(a), false)
				runtime.drop(a)
				runtime.on_unit_died(w.element, b)
				runtime.refresh_cfg()
				runtime.detach(runtime.attached)
				runtime.dev_snapshot({})

				-- What broke works again, as after a hot fix or for an error of one moment: the next HUD
				-- builds new states and has its healthbars.
				repair()
				w:destroy_hud()
				w:create_hud()
				t.ok(runtime.records and runtime.records ~= old_records, "new states")
				w:frames(3)
				w:hit(a, 100)
				w:frames(4)
				t.ok(runtime.n_drawn >= 1)
				t.eq(#logged, 1)
			end
		end)
end

-- What a failure must not leave behind for the next HUD.
local BLEED_AND_SKULLCRUSHER = { bleed = true, skullcrusher = true, burn = true }

local function icons_of(w, frames, step)
	local textures, shown = w.env.mod.textures, {}

	for frame = 1, frames do
		if step then
			step(frame)
		end

		w:clear_counts()
		w:frame()

		for _, draw in ipairs(w.draws) do
			for id, material in pairs(textures) do
				if draw.material == material then
					shown[id] = (shown[id] or 0) + 1
				end
			end
		end
	end

	return shown
end

test("an error while a row of icons is written: the next HUD shows no icon of it on another enemy", function(t)
	local w = world(t, { buffs = true, settings = BLEED_AND_SKULLCRUSHER, log_error = function() end,
		features = { show_dots = true, show_debuffs = true } })
	local a = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(3)

	local textures, broken = w.env.mod.textures, true

	w.env.mod.textures = setmetatable({}, { __index = function(_, id)
		if id == "skullcrusher" and broken then
			broken = false
			error("a changed texture")
		end

		return textures[id]
	end })
	w:add_buff(a, "bleed", 3)
	w:add_buff(a, "increase_damage_received_while_staggered", 2)
	w:frames(12)
	t.eq(w.runtime.n_failures, 1)
	w.env.mod.textures = textures
	w:destroy_hud()
	w:kill(a)
	w:delete(a)

	local b = w:spawn({ position = { 0, 8, 0 } })

	w:create_hud()
	w:frames(2)

	local shown = icons_of(w, 120, function(frame)
		if frame % 30 == 1 then
			w:add_buff(b, "flamer_assault", 1)
		end
	end)

	t.ok((shown.burn or 0) > 100, "its own icon")
	t.eq(shown.bleed, nil)
	t.eq(shown.skullcrusher, nil)
end)

test("an error while the settings are resolved: the next HUD resolves them again and shows every icon", function(t)
	local w = world(t, { buffs = true, settings = BLEED_AND_SKULLCRUSHER, log_error = function() end,
		features = { show_dots = true, show_debuffs = true } })
	local a = w:spawn({ position = { 0, 8, 0 } })
	local get, broken = w.env.mod.get, true

	w.env.mod.get = function(self, id)
		if id == "skullcrusher" and broken then
			broken = false
			error("a failed read")
		end

		return get(self, id)
	end
	w:create_hud()
	w:frames(3)
	t.eq(w.runtime.n_failures, 1)
	w:destroy_hud()
	w:create_hud()
	w:frames(3)
	w:add_buff(a, "bleed", 3)
	w:add_buff(a, "increase_damage_received_while_staggered", 2)

	local shown = icons_of(w, 60)

	t.eq(w.runtime.n_failures, 1)
	t.ok((shown.bleed or 0) > 30 and (shown.skullcrusher or 0) > 30)
end)

test("what broke is still broken when the next HUD comes: its init is protected, nothing piles up, a later HUD works again", function(t)
	local messages = 0
	local w = world(t, { log_error = function()
		messages = messages + 1
	end })
	local runtime = w.runtime
	local a = w:spawn({ position = { 0, 8, 0 } })

	runtime.listen_hud(true)
	w:create_hud()
	w:frames(3)

	local extension = w.G.ScriptUnit.has_extension(a, "health_system")
	local damage_taken = extension.damage_taken

	extension.damage_taken = function()
		error("a changed health extension")
	end
	w:hit(a, 100)
	w:frames(30)
	t.eq(messages, 1)

	w:destroy_hud()
	w:create_hud()
	t.ok(w.element, "DMF keeps the element, as its init raised nothing")
	t.eq(messages, 2, "one for each HUD")
	t.eq(runtime.attached, false)
	t.eq(#w.warnings, 0, "no second message about a missing element")

	for _ = 1, 20 do
		local unit = w:spawn()

		w:frame()
		w:kill(unit)
		w:delete(unit)
	end

	t.eq(runtime.records, false, "no enemy is collected")

	extension.damage_taken = damage_taken
	w:destroy_hud()
	w:create_hud()
	w:frames(3)
	w:hit(a, 100)
	w:frames(4)
	t.eq(w.runtime.n_drawn, 1)
	t.eq(messages, 2)
end)

test("after an error the hits noted for the boss bars go, and the drawing holds nothing of the HUD", function(t)
	local w = world(t, { is_server = false, buffs = true, log_error = function() end })
	local _, _, Renewals = w.template.get_status()
	local detached = 0
	local detach = w.Draw.detach

	w.Draw.detach = function(...)
		detached = detached + 1

		return detach(...)
	end
	w:spawn()
	w:create_hud()
	w:frames(3)
	Renewals.BOSS_STATES.boss = {}
	w.runtime.dev.force_visible = true
	w:frames(3)
	w.hud.player_camera = function()
		error("a changed camera")
	end
	w:frames(2)
	t.eq(w.runtime.n_failures, 1)
	t.eq(next(Renewals.BOSS_STATES), nil)
	t.eq(detached, 1)
end)

test("the protected calls use the built-in xpcall the game keeps, not the one it replaced it with", function(t)
	local RWorld = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua")
	local w = RWorld.new(t, { logic = "stand_in" })
	local built_in, wrapped = 0, 0
	local xpcall = xpcall

	w.G._xpcall = function(...)
		built_in = built_in + 1

		return xpcall(...)
	end
	w.G.xpcall = function(...)
		wrapped = wrapped + 1

		return xpcall(...)
	end
	w:create_hud()
	w:frames(5)
	t.eq(wrapped, 0)
	t.eq(built_in, 11, "one for the init, one for the update and one for the draw of each frame")
end)

test("an error in the logging itself, for example in another mod's hook on the notification feed, does not reach the game", function(t)
	local w = world(t, { log_error = function()
		error("a broken notification feed")
	end })

	w:create_hud()
	w:frames(2)
	w.runtime.dev.force_visible = true
	w:spawn()
	w.hud.player_camera = function()
		error("a changed camera")
	end
	w:frames(5)
	t.eq(w.runtime.n_failures, 1)
	t.eq(w.element._runtime, false)
end)

test("a test that expects no error sees the frame fail", function(t)
	local w = world(t)

	w:create_hud()
	w:frames(2)
	w.runtime.dev.force_visible = true
	w:spawn()
	w.hud.player_camera = function()
		error("a changed camera")
	end
	t.eq(pcall(w.frames, w, 5), false)
end)

test("an error with DMF's own log functions: the text as an error, the call stack as info, no format taken from it", function(t)
	local w = world(t, { log_error = false })

	w:create_hud()
	w:frames(2)
	w.hud.player_camera = function()
		error("100 % of a %s changed")
	end
	w.runtime.dev.force_visible = true
	w:spawn()
	w:frames(5)

	local errors, infos = {}, {}

	for i = 1, #w.env.calls do
		local call = w.env.calls[i]

		if call.kind == "error" then
			errors[#errors + 1] = call
		elseif call.kind == "info" then
			infos[#infos + 1] = call
		end
	end

	t.eq(#errors, 1)
	t.eq(errors[1].args[1], "%s")
	t.ok(errors[1].args[2]:find("100 % of a %s changed", 1, true), errors[1].args[2])
	t.eq(#infos, 1)
	t.eq(infos[1].args[1], "%s")
end)

test("the HUD-created check warns once when a player HUD has no element, and never registers again", function(t)
	local w = world(t)
	local runtime = w.runtime

	runtime.listen_hud(true)
	runtime.listen_hud(true)
	t.eq(w.event_manager:count("event_player_hud_created"), 1)

	-- A HUD with the element: nothing to say.
	w:create_hud()
	t.eq(#w.warnings, 0)

	-- DMF dropped the registration after a failed creation: the next HUD comes without the element.
	w:destroy_hud()
	w:create_hud(nil, { class_name = "None", filename = "none", validation_function = function()
		return false
	end })
	t.eq(w.element, nil)
	t.eq(#w.warnings, 1)
	t.ok(w.warnings[1]:find("no overhead healthbar element", 1, true), w.warnings[1])

	w:destroy_hud()
	w:create_hud(nil, { class_name = "None", filename = "none", validation_function = function()
		return false
	end })
	t.eq(#w.warnings, 1, "once")
	t.eq(calls_of(w, "register_hud_element"), 0, "no new registration")

	-- A spectator HUD or a hub would not have the element anyway.
	local fresh = world(t)

	fresh.runtime.listen_hud(true)
	fresh:create_hud({ renderer_name = "spectator_hud_ui_renderer" })
	fresh.game_mode_name = "hub"
	fresh:create_hud()
	t.eq(#fresh.warnings, 0)

	fresh.runtime.listen_hud(false)
	t.eq(fresh.event_manager:count("event_player_hud_created"), 0)
end)

test("dev_snapshot copies the counters into the caller's table", function(t)
	local w = settling(world(t))
	local out = {}

	t.eq(w.runtime.dev_snapshot(out), out)
	t.eq(out.attached, false)
	t.eq(out.candidates, 0)

	local unit = w:spawn()

	w:create_hud()
	w:frames(2)
	w:hit(unit, 100)
	w:frames(3)
	w.runtime.dev_snapshot(out)
	t.eq(out.attached, true)
	t.eq(out.attaches, 1)
	t.eq(out.records, 1)
	t.eq(out.wanted, 1)
	t.eq(out.bars_drawn, 1)
	t.eq(out.promotions, 1)
	-- Damage numbers are off by default, and nothing died.
	t.eq(out.texts_drawn, 0)
	t.eq(out.dps_reports, 0)
	t.eq(out.numbers_live, 0)
	t.eq(out.numbers_created, 64, "the pool's own")
	t.eq(out.numbers_free, 64)
	t.eq(out.numbered_candidates, 0)
	t.eq(out.numbered_demotions, 0)
	-- R3: no indicator enabled, no state.
	t.eq(out.status_states, 0)
	t.eq(out.status_lane, 0)
	t.eq(out.status_ticks, 0)
	t.eq(out.status_burns, 0)
	t.eq(out.status_repacks, 0)
	t.eq(out.status_promotions, 0)
	t.eq(out.status_windows, 0)
	t.eq(out.status_only, 0)
	t.eq(type(out.status_polls), "number")
	t.eq(type(out.status_buffs), "number")
	t.eq(out.grid_records, 0)
	t.eq(out.grid_icons, 0)
	t.eq(out.grid_texts, 0)
	t.eq(out.grid_glyphs, 0)

	-- The first ray in the first frame, a refresh ray in each frame after its result.
	t.eq(out.first_rays, 1)
	t.eq(out.refresh_rays, 2)
	t.eq(out.ray_results, 2)
	t.eq(out.line_of_sight, true)
	t.eq(out.ring_ok, true)
	t.ok(out.reports >= 1)

	-- With them on: a number drawn, then the record goes back with it.
	w.env.settings.show_damage_numbers = true
	w.unit_features[unit].show_damage_numbers = true
	w.runtime.refresh_cfg()
	w:hit(unit, 50)
	w:frame()
	w.runtime.dev_snapshot(out)
	t.eq(out.texts_drawn, 1)
	t.eq(out.numbers_live, 1)
	t.eq(out.numbers_free, 63)
	without_camera(w, 7)
	w.runtime.dev_snapshot(out)
	t.eq(out.numbered_candidates, 1)
	t.eq(out.numbered_demotions, 1)
	t.eq(out.numbers_live, 1)

	-- Behind the camera its number runs out as well.
	look_away(w, true)
	w:run(3.1)
	w.runtime.dev_snapshot(out)
	t.eq(out.numbered_candidates, 0)
	t.eq(out.numbers_live, 0)
	t.eq(out.numbers_free, 64)
end)

-- R3: the element's records poll the DoT and debuff indicators (polls_status), the indicators keep
-- records visible (draws_status) and their slots are drawn (draws_grid): an enemy never hit with an
-- active indicator becomes a record and its bar and slots are drawn through the element, as its
-- marker's widget shows. With the indicators off only the enemy hit has a bar, no slot is drawn and
-- the draw is not given the grid.
test("an enemy never hit with an active indicator becomes a record and draws its bar and slots through the element", function(t)
	local results = {}

	for _, on in ipairs({ false, true }) do
		local w = world(t, { buffs = true, settings = { bleed = on, skullcrusher = on },
			features = { show_dots = true, show_debuffs = true } })
		local units = {}
		local out = {}

		for i = 1, 6 do
			units[i] = w:spawn()
		end

		w:create_hud()
		w:frames(2)

		for i = 1, 6 do
			w:add_buff(units[i], "bleed", i)
			w:add_buff(units[i], i % 2 == 0 and "increase_damage_received_while_staggered" or "bleed", 1)
		end

		w:hit(units[1], 100)

		local polls = w.runtime.get_status().counters.polls
		local drawn = 0

		for _ = 1, 60 do
			w:frame()
			drawn = drawn + w.runtime.n_drawn
		end

		-- The last frame's calls: the status icons (bitmaps other than the end cap) and texts. With
		-- every indicator off the draw is not given the grid, so the frame's keys of its text options
		-- (Draw.begin_frame) are left alone.
		local g_opts = w.runtime.drawing.g_opts_rb

		g_opts.flags = "untouched"
		w:clear_counts()
		w:frame()
		t.eq(g_opts.flags == "untouched", not on, "the grid's per-frame keys left alone only with the indicators off")

		local icons, texts = 0, 0

		for _, d in ipairs(w.draws) do
			if d.kind == "bitmap" and d.material ~= w.template.get_bar_style().cap_material then
				icons = icons + 1
			elseif d.kind == "text" then
				texts = texts + 1
			end
		end

		w.runtime.dev_snapshot(out)
		results[on] = drawn

		if on then
			t.eq(out.status_states, 6)
			t.eq(out.status_lane, 6)
			t.ok(out.status_ticks >= 6 * 9, "due ticks: " .. out.status_ticks)
			t.ok(out.status_repacks >= 6, "slot writes")
			t.ok(out.status_polls - polls >= 6 * 9, "the engine's polls")
			t.eq(out.records, 6, "every enemy with an indicator is a record")
			t.ok(out.status_promotions >= 5, "the enemies never hit promoted by a poll: " .. out.status_promotions)
			t.ok(out.status_windows >= 6, "windows opened by a poll: " .. out.status_windows)
			t.eq(out.status_only, 5, "visible through an indicator alone")
			t.eq(w.runtime.n_drawn, 6, "every bar drawn")
			-- Bleed's stacks and Skullcrusher's (or a second Bleed's) on each: an icon and a text per slot.
			t.eq(out.grid_records, 6, "every record's slots drawn")
			t.eq(out.grid_icons, icons)
			t.eq(out.grid_texts, texts)
			t.ok(icons >= 9 and texts >= 9, "slots drawn: " .. icons .. " icons, " .. texts .. " texts")
			t.ok(out.grid_glyphs >= out.grid_texts, "the texts' characters")
		else
			t.eq(out.status_states, 0)
			t.eq(out.status_polls - polls, 0, "no poll")
			t.eq(out.records, 1, "the enemy hit")
			t.eq(out.status_only + out.status_promotions + out.status_windows, 0, "nothing kept visible")
			t.eq(w.runtime.n_drawn, 1, "its bar drawn")
			t.eq(out.grid_records + out.grid_icons + out.grid_texts, 0, "no slot drawn")
			t.eq(icons + texts, 0)
		end
	end

	t.ok(results[true] >= 6 * 55 and results[false] <= 60, "bars drawn in the 60 frames: " .. results[true] ..
		" with the indicators, " .. results[false] .. " without")
end)

-- R3: an enemy whose breed shows no bar but its indicators is a record while they are active, wanted
-- by the draw for its slots alone, which are drawn with no bar, as its marker's widget draws them.
-- Bleed's slot has an icon and a text, Phosphor Burn's (icon_only by default) an icon alone, so the
-- grid's counters tell icons from texts; a frame that draws nothing sets them back to 0.
test("an enemy that shows only its slots is a record wanted and drawn for them", function(t)
	local w = world(t, { buffs = true, settings = { bleed = true, phosphor_burn = true },
		features = { show_healthbar = false, show_dots = true, show_debuffs = true } })
	local unit = w:spawn()
	local out = {}

	w:create_hud()
	w:frames(2)
	t.eq(w.st.n_want, 0, "nothing to show yet")
	w:add_buff(unit, "bleed", 3)
	w:add_buff(unit, "phosphor_burn", 1)
	w:frames(10)
	w:clear_counts()
	w:frame()
	w.runtime.dev_snapshot(out)

	local cap = w.template.get_bar_style().cap_material
	local icons, texts, others = 0, 0, 0

	for _, d in ipairs(w.draws) do
		if d.kind == "bitmap" and d.material ~= cap then
			icons = icons + 1
		elseif d.kind == "text" then
			texts = texts + 1
		else
			others = others + 1
		end
	end

	t.eq(out.records, 1)
	t.eq(out.wanted, 1, "wanted for its slots")
	t.eq(out.bars_drawn, 0, "no bar")
	t.eq(out.grid_records, 1)
	t.same({ icons, texts, others }, { 2, 1, 0 }, "Bleed's icon and stacks, Phosphor Burn's icon, nothing else")
	t.eq(w.draws[2].text, "3")
	t.same({ out.grid_icons, out.grid_texts, out.grid_glyphs }, { 2, 1, 1 })

	-- Without the grid drawn (the runtime's records not drawing it), the record shows nothing.
	w.st.draws_grid = false
	w:clear_counts()
	w:frame()
	t.eq(w.st.n_want, 0, "not wanted without the grid")
	t.eq(#w.draws, 0)
	w.runtime.dev_snapshot(out)
	t.same({ out.grid_records, out.grid_icons, out.grid_texts, out.grid_glyphs }, { 0, 0, 0, 0 }, "nothing drawn")
	w.st.draws_grid = true
end)

return tests
