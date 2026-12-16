-- Path R's HUD element (HudElementHealthbarsOverhead.lua) and its runtime (HealthbarsRuntime.lua):
-- the registration, in which HUDs the element exists, attach and detach, the forwarding of the
-- element's update, draw and unit_died, the intake, the settings snapshot, the development knobs and
-- the HUD-created check. They run in support/runtime_world.lua's small game with the stand-in of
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

test("validation: missions and the Psykhanium get the element; hubs, the spectator HUD, markers and a disabled mod don't", function(t)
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

	w.env.mod._renderer = "markers"
	t.eq(validate(player_params), false, "world-marker renderer")
	w.env.mod._renderer = "r"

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

test("until the draw draws damage numbers, the runtime's records make none", function(t)
	for _, is_server in ipairs({ true, false }) do
		local where = is_server and "host" or "client"
		local w = world(t, {
			is_server = is_server,
			settings = { show_damage_numbers = true },
			features = { show_damage_numbers = true },
		})
		local unit = w:spawn()

		w:create_hud()
		w:hit(unit, 100)
		w:frame()

		local records = w.runtime.records
		local e = w:entry(unit)

		t.eq(e.state, w.Records.REC, where)
		t.eq(w.runtime.cfg.show_numbers, true, where .. ": the setting is on")
		t.eq(e.features.show_damage_numbers, true, where .. ": and the breed's")
		t.eq(records.draws_numbers, false, where)
		t.eq(e.nums_on, false, where)
		t.eq(e.n_num, 0, where)
		t.eq(records.num_pool.n_added, 0, where)
	end
end)

-- ---------------------------------------------------------------------------
-- The HUD-created check and the counters
-- ---------------------------------------------------------------------------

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

	-- A spectator HUD, the world-marker renderer or a hub would not have the element anyway.
	local fresh = world(t)

	fresh.runtime.listen_hud(true)
	fresh:create_hud({ renderer_name = "spectator_hud_ui_renderer" })
	fresh.env.mod._renderer = "markers"
	fresh:create_hud()
	fresh.env.mod._renderer = "r"
	fresh.game_mode_name = "hub"
	fresh:create_hud()
	t.eq(#fresh.warnings, 0)

	fresh.runtime.listen_hud(false)
	t.eq(fresh.event_manager:count("event_player_hud_created"), 0)
end)

test("dev_snapshot copies the counters into the caller's table", function(t)
	local w = world(t)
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
	-- The first ray in the first frame, a refresh ray in each frame after its result.
	t.eq(out.first_rays, 1)
	t.eq(out.refresh_rays, 2)
	t.eq(out.ray_results, 2)
	t.eq(out.line_of_sight, true)
	t.eq(out.ring_ok, true)
	t.ok(out.reports >= 1)
end)

return tests
