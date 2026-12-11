-- Drives the in-game benchmark harness (bench/hb_bench.lua) through simulated frames, with a
-- fake clock, a fake world-marker element and a fake Healthbars that adds and removes its
-- markers when DMF toggles it. Checks the install/remove identity rules, the block logic, and the
-- probe's engine call costs against engine stand-ins that spend known times.

local HB_TYPE = "custom_healthbar"

local function new_game(t)
	local game = { now = 0, persistent = {}, toggles = 0 }

	local function spend(ms)
		game.now = game.now + ms
	end

	local function new_marker(template)
		local clone = {}

		for k, v in pairs(template) do
			clone[k] = v
		end

		return { template = clone, update = true, draw = true, widget = { content = {}, alpha_multiplier = 0 } }
	end

	local master = {
		max_distance = 25,
		update_function = function(parent, ui_renderer, widget, marker, template, dt, t)
			spend(0.01)
		end,
	}

	local element = { _markers_by_type = { [HB_TYPE] = {} }, _marker_templates = { [HB_TYPE] = master } }

	game.element, game.master = element, master

	local healthbars = { enabled = true }

	function healthbars:is_enabled()
		return self.enabled
	end

	local function sync_markers()
		local markers = element._markers_by_type[HB_TYPE]

		for i = #markers, 1, -1 do
			markers[i] = nil
		end

		if healthbars.enabled then
			for _ = 1, game.unit_count or 4 do
				markers[#markers + 1] = new_marker(master)
			end
		end
	end

	game.sync_markers = sync_markers

	local WM = {}

	function WM.update(self, dt, t, ui_renderer, render_settings, input_service)
		spend(0.005)
		self:_calculate_markers(dt, t, input_service, ui_renderer, render_settings)
	end

	function WM._calculate_markers(self, dt, t, input_service, ui_renderer, render_settings)
		spend(0.02)

		local markers = self._markers_by_type[HB_TYPE]

		for i = 1, #markers do
			local marker = markers[i]

			marker.draw = (marker.template.max_distance or math.huge) >= 0
			marker.template.update_function(self, ui_renderer, marker.widget, marker, marker.template, dt, t)
		end
	end

	function WM._draw_markers(self, dt, t, input_service, ui_renderer, render_settings)
		spend(0.003 * #self._markers_by_type[HB_TYPE])
	end

	setmetatable(element, { __index = WM })

	local Boss, Attack = {}, {}

	function Boss.update() end

	function Boss.draw() end

	function Attack.add_attack_result()
		game.attack_calls = (game.attack_calls or 0) + 1
	end

	game.Attack = Attack
	game.attack_report = setmetatable({}, { __index = Attack })

	local cjson = {
		encode = function(value)
			return value
		end,
	}

	local G = setmetatable({
		CLASS = { HudElementWorldMarkers = WM, HudElementBossHealth = Boss, AttackReportManager = Attack },
		Application = {
			-- clock_overhead (ms, default 0) is spent after the read, so it lands in the interval
			-- the handle measures, as a real mark-and-read does.
			query_performance_counter = function()
				local now = game.now

				game.now = now + (game.clock_overhead or 0)

				return now
			end,
			time_since_query = function(handle)
				return game.now - handle
			end,
		},
		Managers = {
			ui = {
				get_hud = function()
					return {
						element = function(_, name)
							return name == "HudElementWorldMarkers" and element or nil
						end,
					}
				end,
			},
			state = { attack_report = game.attack_report },
		},
		cjson = cjson,
	}, { __index = _G })

	G.get_mod = function(name)
		if name == "LuaExec" then
			return {
				persistent_table = function(_, table_name)
					game.persistent[table_name] = game.persistent[table_name] or {}

					return game.persistent[table_name]
				end,
			}
		elseif name == "Healthbars" then
			return healthbars
		elseif name == "DMF" then
			return {
				mod_state_changed = function(mod_name, enabled)
					healthbars.enabled = enabled
					game.toggles = game.toggles + 1
					sync_markers()
				end,
			}
		end
	end

	G._G = G
	game.globals = G

	local chunk = assert(loadfile(t.root .. "tests/Healthbars/bench/hb_bench.lua"))

	setfenv(chunk, G)

	function game.exec(command)
		return chunk(command)
	end

	-- One game frame: the HUD updates, then draws.
	function game.frame()
		element:update(0.016, 0, nil, nil, nil)
		element:_draw_markers(0.016, 0, nil, nil, nil)
		spend(1)
	end

	game.WM, game.healthbars, game.spend = WM, healthbars, spend
	sync_markers()

	return game
end

-- What each engine stand-in spends on the fake clock, in ms. Most are the in-game B0 values, so the
-- expected probe results read like real ones; inside_frustum and the split of world_position and
-- to_elements are made up.
local COST_MS = {
	vector3 = 0.00003,
	color_create = 0.00003,
	rect_on = 0.00033,
	rect_off_alpha0 = 0.0002,
	bitmap_on = 0.00039,
	bitmap_off_alpha0 = 0.0002,
	world_position = 0.00002,
	to_elements = 0.00002,
	has_extension = 0.000016,
	game_object_field = 0.00021,
	world_to_screen = 0.000136,
	inside_frustum = 0.0001,
	local_rotation = 0.00003,
	quaternion_to_elements = 0.00003,
	hhbl_update = 0.000175,
}

-- Engine stand-ins for the call-cost probe: a HUD with a renderer and a camera, units, a game
-- session and the bar logic. options.units maps unit → breed_type; options.own_units is the
-- harness's spawned list; options.camera = false and options.game_object = false remove those.
local function add_engine(game, options)
	options = options or {}

	local G, spend = game.globals, game.spend
	local calls = {}

	game.calls = calls

	local function count(kind, args)
		local list = calls[kind] or {}

		calls[kind] = list
		list[#list + 1] = args or true
	end

	-- Engine temporaries: every vector or quaternion takes 16 bytes of the frame's temporary
	-- memory until Script.set_temp_byte_count frees it. temp_peak is the most held at once.
	game.temp_bytes, game.temp_peak = 0, 0

	local function temporary(value)
		game.temp_bytes = game.temp_bytes + 16
		game.temp_peak = math.max(game.temp_peak, game.temp_bytes)

		return value
	end

	G.Script = {
		temp_byte_count = function()
			return game.temp_bytes
		end,
		set_temp_byte_count = function(bytes)
			game.temp_bytes = bytes
		end,
	}

	local function vector(x, y, z)
		return temporary({ x, y, z })
	end

	G.Vector3 = setmetatable({
		to_elements = function(v)
			spend(COST_MS.to_elements)

			return v[1], v[2], v[3]
		end,
	}, {
		__call = function(_, x, y, z)
			spend(COST_MS.vector3)

			return vector(x, y, z)
		end,
	})
	G.Color = {
		create = function(a, r, g, b)
			spend(COST_MS.color_create)

			return { a, r, g, b }
		end,
	}

	local gui = {}

	-- The first round's on-screen rects are slow, as a GC step would make them: the median of
	-- three rounds ignores it.
	local slow_rects = 2000

	G.Gui2 = {
		rect = function(gui_arg, position, size, gui_options)
			local on = gui_options.color[1] > 0

			count(on and "rect_on" or "rect_off", {
				gui = gui_arg,
				position = position,
				size = size,
				options = gui_options,
			})
			spend(on and COST_MS.rect_on or COST_MS.rect_off_alpha0)

			if on and slow_rects > 0 then
				slow_rects = slow_rects - 1
				spend(0.01)
			end
		end,
		bitmap = function(gui_arg, material, flags, position, size, gui_options)
			local on = gui_options.color[1] > 0

			count(on and "bitmap_on" or "bitmap_off", {
				gui = gui_arg,
				material = material,
				flags = flags,
				position = position,
			})
			spend(on and COST_MS.bitmap_on or COST_MS.bitmap_off_alpha0)
		end,
	}
	-- The engine's floor: positive x and y become at least 1, z keeps its value
	-- (scripts/managers/ui/ui_resolution.lua:52-62 for x and y; z as B0 found it in game).
	G.Gui = {
		scale_vector3 = function(v, scale)
			local x, y = v[1] * scale, v[2] * scale

			return vector(v[1] > 0 and math.max(x, 1) or x, v[2] > 0 and math.max(y, 1) or y, v[3])
		end,
	}

	local breed_types = options.units or {}
	local alive = {}

	for unit in pairs(breed_types) do
		alive[unit] = true
	end

	G.ALIVE, G.HEALTH_ALIVE = alive, alive
	G.ScriptUnit = {
		has_extension = function(unit, system)
			spend(COST_MS.has_extension)

			if system == "unit_data_system" and breed_types[unit] then
				return {
					breed = function()
						return { breed_type = breed_types[unit] }
					end,
				}
			end

			return nil
		end,
	}
	G.Unit = {
		has_node = function(_, name)
			return name == "j_head"
		end,
		node = function()
			return 7
		end,
		world_position = function(unit, node)
			count("world_position", { unit = unit, node = node })
			spend(COST_MS.world_position)

			return vector(1, 2, 3)
		end,
	}
	G.GameSession = {
		game_object_field = function(session, id, field)
			count("game_object_field", { session = session, id = id, field = field })
			spend(COST_MS.game_object_field)

			return 0
		end,
	}

	local camera = options.camera ~= false and {} or nil

	G.Camera = {
		world_to_screen = function(camera_arg, position)
			count("world_to_screen", { camera = camera_arg, position = position })
			spend(COST_MS.world_to_screen)

			return vector(100, 200, 0)
		end,
		inside_frustum = function()
			spend(COST_MS.inside_frustum)

			return 1
		end,
		local_rotation = function()
			spend(COST_MS.local_rotation)

			return temporary({ 0, 0, 0, 1 })
		end,
	}
	G.Quaternion = {
		to_elements = function(q)
			spend(COST_MS.quaternion_to_elements)

			return q[1], q[2], q[3], q[4]
		end,
	}

	local HudHealthBarLogic = {}

	HudHealthBarLogic.__index = HudHealthBarLogic

	function HudHealthBarLogic:new(settings)
		game.bar_logic_settings = settings

		return setmetatable({}, HudHealthBarLogic)
	end

	function HudHealthBarLogic:update(dt, t, bar_progress)
		spend(COST_MS.hhbl_update)
	end

	local modules = {
		["scripts/ui/hud/elements/hud_health_bar_logic"] = HudHealthBarLogic,
		["scripts/utilities/ui/hud"] = {
			hud_scale = function()
				return 1.3333
			end,
		},
	}

	G.require = function(path)
		return modules[path] or require(path)
	end

	local ui_renderer = { gui = gui }
	local hud = {
		element = function(_, name)
			return name == "HudElementWorldMarkers" and game.element or nil
		end,
		ui_renderer = function()
			return ui_renderer
		end,
		player_camera = function()
			return camera
		end,
	}

	G.Managers.ui.get_hud = function()
		return hud
	end
	G.Managers.time = {
		time = function()
			return 100
		end,
	}
	G.Managers.state.unit_spawner = {
		game_object_id = function(_, unit)
			return options.game_object ~= false and 42 or nil
		end,
	}
	G.Managers.state.game_session = {
		game_session = function()
			return "session"
		end,
		is_server = function()
			return true
		end,
	}

	-- The probe reads the harness state, which the first exec creates.
	game.exec({ op = "status" })
	game.persistent.healthbars_bench.state.units = options.own_units or {}
	game.gui, game.camera = gui, camera
end

return {
	{ "install swaps six functions and remove restores the originals", function(t)
		local game = new_game(t)
		local original_update = game.WM.update

		local report = game.exec({ op = "install" })

		t.eq(#report, 6)
		t.ok(game.WM.update ~= original_update, "update is wrapped")
		t.eq(#game.exec({ op = "status" }).swaps, 6)

		game.exec({ op = "remove" })

		t.eq(game.WM.update, original_update)
		t.eq(#game.exec({ op = "status" }).swaps, 0)
	end },

	{ "attack reports are timed on the manager instance, so DMF can still toggle the class field", function(t)
		local game = new_game(t)
		local class_function = game.Attack.add_attack_result

		game.exec({ op = "install" })
		t.eq(game.Attack.add_attack_result, class_function, "the class field stays as it was")
		t.ok(rawget(game.attack_report, "add_attack_result"), "the instance has the wrapper")

		-- A DMF hook added later replaces the class field; the wrapper calls it.
		local hooked_calls = 0

		game.Attack.add_attack_result = function()
			hooked_calls = hooked_calls + 1
		end
		game.attack_report:add_attack_result()
		t.eq(hooked_calls, 1)

		game.exec({ op = "remove" })
		t.eq(rawget(game.attack_report, "add_attack_result"), nil)
	end },

	{ "remove leaves a function that someone replaced after the install", function(t)
		local game = new_game(t)

		game.exec({ op = "install" })

		local foreign = function() end

		game.WM._draw_markers = foreign

		local report = game.exec({ op = "remove" })
		local found = false

		for i = 1, #report do
			if report[i]:find("_draw_markers: NOT restored", 1, true) then
				found = true
			end
		end

		t.ok(found, "remove reports the replaced function")
		t.eq(game.WM._draw_markers, foreign)
	end },

	{ "an ABBA run records every block and turns Healthbars back on", function(t)
		local game = new_game(t)

		game.exec({ op = "install" })
		t.eq(game.exec({ op = "start", repeats = 1, frames = 5, drop = 2 }).started, 4)

		for _ = 1, 40 do
			game.frame()
		end

		local results = game.exec({ op = "results" })

		t.eq(#results.blocks, 4)
		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.eq(results.blocks[1].label, "on")
		t.eq(results.blocks[2].label, "off")
		t.eq(results.blocks[1].frames, 5)
		t.eq(results.blocks[1].markers_at_end, 4)
		t.eq(results.blocks[2].markers_at_end, 0)
		t.eq(game.healthbars.enabled, true)

		-- With 4 markers the fake update costs 0.005 + 0.02 + 4 * 0.01 ms and drawing 4 * 0.003 ms.
		t.near(results.conditions.on.total_us_mean, (0.005 + 0.02 + 0.04 + 0.012) * 1000, 1e-6)
		t.near(results.conditions.off.total_us_mean, (0.005 + 0.02) * 1000, 1e-6)
		-- Frame time comes from the dt the fake HUD passes (0.016 s).
		t.near(results.blocks[1].stats.frame_ms.median, 16, 1e-6)

		game.exec({ op = "remove" })
	end },

	{ "the sleep knob puts markers out of reach and the next condition restores them", function(t)
		local game = new_game(t)

		game.exec({ op = "install" })
		game.exec({
			op = "start",
			pattern = { "sleep", "on" },
			conditions = { sleep = { sleep = true }, on = {} },
			frames = 3,
			drop = 1,
		})

		for _ = 1, 3 do
			game.frame()
		end

		local markers = game.element._markers_by_type[HB_TYPE]

		t.eq(markers[1].template.max_distance, -1)

		for _ = 1, 20 do
			game.frame()
		end

		t.eq(markers[1].template.max_distance, 25)
		t.eq(game.exec({ op = "results" }).blocks[1].drawn_at_end, 0)

		game.exec({ op = "remove" })
	end },

	{ "boss bars start in the Psykhanium only for the call, and end again", function(t)
		local game = new_game(t)
		local started, ended = {}, {}
		local game_mode = {}

		function game_mode.game_mode_name()
			return "shooting_range"
		end

		local boss_element = {
			event_boss_encounter_start = function(_, unit, extension)
				started[#started + 1] = { unit = unit, mode = game_mode:game_mode_name() }
			end,
			event_boss_encounter_end = function(_, unit)
				ended[#ended + 1] = unit
			end,
		}

		local mode_class = { game_mode_name = game_mode.game_mode_name }

		game_mode = setmetatable({}, { __index = mode_class })
		game.globals.Managers.state.game_mode = game_mode
		game.globals.Managers.ui.get_hud = function()
			return {
				element = function(_, name)
					return name == "HudElementBossHealth" and boss_element or nil
				end,
			}
		end
		game.globals.HEALTH_ALIVE = { boss_unit = true, plain_unit = true }
		game.globals.ScriptUnit = {
			has_extension = function(unit, system)
				return unit == "boss_unit" and system == "boss_system" and {} or nil
			end,
		}
		game.exec({ op = "status" })
		game.persistent.healthbars_bench.state.units = { "boss_unit", "plain_unit" }

		t.eq(game.exec({ op = "show_boss_bars" }).shown, 1)
		t.eq(started[1].unit, "boss_unit")
		t.eq(started[1].mode, "healthbars_bench")
		t.eq(game_mode:game_mode_name(), "shooting_range")
		t.eq(rawget(game_mode, "game_mode_name"), nil)

		t.eq(game.exec({ op = "hide_boss_bars" }).hidden, 1)
		t.eq(ended[1], "boss_unit")
	end },

	{ "the marker probe times every Healthbars update and unwraps on remove", function(t)
		local game = new_game(t)
		local original = game.master.update_function

		game.exec({ op = "install" })
		t.eq(game.exec({ op = "wrap_fn" }).wrapped, 5)
		game.exec({ op = "start", pattern = { "on" }, conditions = { on = {} }, frames = 4, drop = 1 })

		for _ = 1, 10 do
			game.frame()
		end

		local stats = game.exec({ op = "results" }).blocks[1].stats

		t.eq(stats.fn_calls.median, 4)
		t.near(stats.fn.median, 40, 1e-6)
		t.near(stats.calc_excl_us.median, 20, 1e-6)

		game.exec({ op = "remove" })
		t.eq(game.master.update_function, original)
		t.eq(game.element._markers_by_type[HB_TYPE][1].template.update_function, original)
	end },

	{ "the probe times each engine call net of an empty loop, as the median of three rounds", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion", player = "player", other = "minion" }, own_units = { "own" } })
		-- Every timed loop, the empty one too, carries 0.002 ms of clock overhead.
		game.clock_overhead = 0.002

		local costs = game.exec({ op = "probe" }).call_costs

		t.eq(costs.error, nil)
		t.eq(costs.calls, 2000)
		t.eq(costs.rounds, 3)
		t.near(costs.empty_us, 0.001, 1e-12)

		-- µs per call: the stand-ins' costs, the clock overhead gone, the slow first round of
		-- on-screen rects ignored.
		local expected = {
			vector3 = 0.03,
			color_create = 0.03,
			rect_on = 0.33,
			rect_off_alpha0 = 0.2,
			bitmap_on = 0.39,
			bitmap_off_alpha0 = 0.2,
			world_position_to_elements = 0.04,
			has_extension = 0.016,
			game_object_field = 0.21,
			world_to_screen = 0.136,
			world_to_screen_to_elements = 0.156,
			inside_frustum = 0.1,
			rotation_to_elements = 0.06,
			hhbl_update_idle = 0.175,
		}

		for name, us in pairs(expected) do
			t.near(costs.us[name], us, 1e-9, name)
		end

		for name in pairs(costs.us) do
			t.ok(expected[name], "unexpected value " .. name)
		end

		t.eq(costs.hhbl_update_idle_bytes, 0)
		t.same(costs.skipped, {})
	end },

	{ "the probe's calls have UIRenderer's arguments and use the harness's own minion", function(t)
		local game = new_game(t)

		add_engine(game, { units = { player = "player", other = "minion", own = "minion" }, own_units = { "own" } })
		game.exec({ op = "probe" })

		local calls = game.calls

		t.eq(#calls.rect_on, 6000)
		t.eq(#calls.rect_off, 6000)
		t.eq(#calls.bitmap_on, 6000)
		t.eq(#calls.bitmap_off, 6000)
		t.eq(#calls.game_object_field, 6000)
		-- Each round times world_to_screen twice (with and without to_elements).
		t.eq(#calls.world_to_screen, 12000)

		local rect = calls.rect_on[1]

		t.eq(rect.gui, game.gui)
		t.same(rect.options, { color = { 255, 255, 0, 255 }, snap_pixel_positions = false })
		t.same(calls.rect_off[1].options, { color = { 0, 0, 0, 0 }, snap_pixel_positions = false })
		t.eq(calls.bitmap_on[1].material, "content/ui/materials/bars/simple/end")
		t.eq(calls.bitmap_on[1].flags, 0)

		for i = 1, #calls.world_position do
			t.eq(calls.world_position[i].unit, "own")
			t.eq(calls.world_position[i].node, 7)
		end

		t.same(calls.game_object_field[1], { session = "session", id = 42, field = "damage" })
		t.eq(calls.world_to_screen[1].camera, game.camera)
		t.same(calls.world_to_screen[1].position, { 1, 2, 3 }, "the minion's head position")

		-- The bar logic runs with the marker template's own settings.
		local env = t.Env.new({ settings = {} })

		env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

		local template = env:load("Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua")

		t.same(game.bar_logic_settings, template.bar_settings)
	end },

	{ "the probe frees each loop's temporaries, so it never holds more than one loop's worth", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion" }, own_units = { "own" } })
		game.exec({ op = "probe" })

		-- One loop makes 2,000 temporaries; the setup keeps four (two positions, the size and the
		-- minion's head position). Without the frees the rounds would hold 30,000.
		t.eq(game.temp_peak, (2000 + 4) * 16)
	end },

	{ "the probe skips the calls whose unit, game object or camera is missing", function(t)
		local game = new_game(t)

		add_engine(game, { units = { player = "player" }, camera = false })

		local costs = game.exec({ op = "probe" }).call_costs

		t.same(costs.skipped, {
			world_position_to_elements = "no live minion",
			has_extension = "no live minion",
			game_object_field = "no live minion",
			world_to_screen = "no player camera",
			world_to_screen_to_elements = "no player camera",
			inside_frustum = "no player camera",
			rotation_to_elements = "no player camera",
		})
		t.eq(game.calls.world_position, nil)
		t.ok(costs.us.rect_on, "the Gui2 calls still run")
		t.ok(costs.us.hhbl_update_idle, "the bar logic still runs")

		game = new_game(t)
		add_engine(game, { units = { other = "minion" }, game_object = false })
		costs = game.exec({ op = "probe" }).call_costs

		t.same(costs.skipped, { game_object_field = "no game object or game session" })
		t.ok(costs.us.world_position_to_elements, "found a minion that isn't the harness's")
	end },

	{ "the probe leaves the call costs out while a run is in progress", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion" }, own_units = { "own" } })
		game.exec({ op = "install" })
		game.exec({ op = "start", repeats = 1, frames = 5, drop = 2 })

		local reply = game.exec({ op = "probe" })

		t.ok(reply.call_costs.error:find("a run is in progress", 1, true))
		t.eq(game.calls.rect_on, nil)

		game.exec({ op = "remove" })
	end },

	{ "the probe reports the 1-px floor at the HUD scale and at 1, and the HUD render pass", function(t)
		local game = new_game(t)

		add_engine(game, {})

		local reply = game.exec({ op = "probe" })

		t.same(reply.scale_floor, {
			input = { 0.3, 0.3, 7 },
			hud_scale = 1.3333,
			at_hud_scale = { 1, 1, 7 },
			at_1 = { 1, 1, 7 },
		})
		t.same(reply.hud_render_pass, { render_pass_flag = "nil", base_render_pass = "nil" })
	end },
}
