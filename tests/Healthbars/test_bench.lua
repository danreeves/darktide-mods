-- Drives the in-game benchmark harness (bench/hb_bench.lua) through simulated frames, with a
-- fake clock, a fake world-marker element and a fake Healthbars that adds and removes its
-- markers when DMF toggles it. Checks the install/remove identity rules and the block logic.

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
			query_performance_counter = function()
				return game.now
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

	game.WM, game.healthbars = WM, healthbars
	sync_markers()

	return game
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
}
