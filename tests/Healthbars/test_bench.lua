-- Drives the in-game benchmark harness (bench/hb_bench.lua) through simulated frames, with a
-- fake clock, a fake world-marker element and a fake Healthbars that adds and removes its
-- markers when DMF toggles it. Checks the install/remove identity rules, the block logic, and the
-- probe's engine call costs against engine stand-ins that spend known times. With
-- options.path_r the fake Healthbars has Path R too: a runtime table whose update and draw the
-- frame calls through the table, as the element does, a dev table of knobs, dev_snapshot, and a
-- dev_set_renderer that moves the bars between the renderers; with options.no_switch as well it has
-- no renderer switch (no _renderer, no dev_set_renderer) and draws with Path R alone, as Healthbars
-- does from R4 on. With options.status the marker
-- template hands out a status engine (get_status) whose counters each marker update raises, and
-- with options.layout_counters also the layout's counters (boss_writes). With options.boss the HUD
-- has a boss health element after the world markers (new_boss_element). The HUD's objective
-- progress bar element is game.progress, which a test sets (new_progress_element). add_psykhanium
-- gives the numbers condition its Psykhanium: units with health, Attack.execute and the host.
-- add_timer_world gives increment 14's timer session its Psykhanium: buff extensions with the game's
-- timing (support/fake_buff_extension.lua), the status engine itself, polled as Path R polls it, and
-- a gameplay clock apart from main time; tools/timer_check.lua checks what the recorder dumped.

local HB_TYPE = "custom_healthbar"

-- HudElementObjectiveProgressBar as the game has it, for what the harness reaches: its open and
-- close events, which keep the objectives shown by objective and set _is_active
-- (hud_element_objective_progress_bar.lua:76-113), and an update that calls what the element calls
-- on each shown objective (:115-162): progression() and ui_state(), after header() at the open.
-- The update keeps what they returned, by objective.
local ProgressElement = {}

ProgressElement.__index = ProgressElement

function ProgressElement.event_objective_progress_bar_open(self, objective)
	local active = self._active_objective_array

	if active[objective] then
		return
	end

	local name = objective:header()

	self._is_active = true
	self._active_objective_size = self._active_objective_size + 1
	active[objective] = { objective = objective, localized_display_name = name }
end

function ProgressElement.event_objective_progress_bar_close(self, objective)
	local active = self._active_objective_array

	if active[objective] then
		active[objective] = nil
		self._active_objective_size = self._active_objective_size - 1

		if self._active_objective_size == 0 then
			self._is_active = false
		end
	end
end

function ProgressElement.update(self)
	if not self._is_active then
		return
	end

	for objective, target in pairs(self._active_objective_array) do
		self.shown[objective] = { title = target.localized_display_name, progression = objective:progression(),
			ui_state = objective:ui_state() }
	end
end

local function new_progress_element()
	return setmetatable({ _active_objective_array = {}, _active_objective_size = 0, _is_active = false, shown = {} },
		ProgressElement)
end

-- The objectives a progress bar element shows, as a list.
local function shown_objectives(progress)
	local list = {}

	for objective in pairs(progress._active_objective_array) do
		list[#list + 1] = objective
	end

	return list
end

-- A boss health element (an instance of the fake class `Boss`) as the game's has it after three
-- encounters: targets boss_1-3 on groups 2, 3 and 4 (hud_element_boss_health.lua:266-273); groups
-- 1-3 with Healthbars' indicator widget of 16 slots, group 4 an on-demand group without one. Each
-- indicator widget shows its target's Bleed (icon and stack count) in slot 1 and, on group 2, a
-- debuff in slot 9. Its slots 1-8 have a font size and no icon box, slots 9-16 an icon box (22.5, as in
-- a shrunk row) and no font size. A write of false to an indicator widget's content costs 0.5 ms on
-- the fake clock, so a boss_force_writes inside the timed update would show in boss_upd.
local function new_boss_element(game, Boss)
	local function indicators(name, stacks, debuff)
		local backing = {
			healthbars_indicator_active = true,
			boss_status_icon_1 = "icon_bleed",
			boss_status_stacks_1 = tostring(stacks),
			boss_status_icon_9 = debuff and "icon_brittleness" or nil,
			boss_status_stacks_9 = debuff and "5" or "",
		}
		local content = setmetatable({}, {
			__index = backing,
			__newindex = function(_, key, value)
				if value == false then
					game.spend(0.5)
				end

				backing[key] = value
			end,
		})
		local style = {}

		for slot = 1, 16 do
			style["boss_status_icon_" .. slot] = { offset = { -307.5 + (slot - 1) % 8 * 29, slot > 8 and -32 or -61, 100 },
				size = slot > 8 and { 22.5, 22.5 } or nil }
			style["boss_status_stacks_" .. slot] = { offset = { 0, 0, 101 }, font_size = slot <= 8 and 14 or nil }
		end

		return { name = name, visible = true, content = content, style = style, offset = { 0, 0, 0 },
			scenegraph_id = "health_bar" }
	end

	local function health(text, scenegraph_id, font_size)
		return {
			scenegraph_id = scenegraph_id,
			content = { text = text },
			style = { text = { font_type = "machine_medium", font_size = font_size, text_horizontal_alignment = "center",
				text_vertical_alignment = "center", offset = { 0, -48, 2 } } },
		}
	end

	local groups = {
		{ health = health("", "health_bar", 22), toughness = {}, healthbars_indicators = indicators("healthbars_indicators_1", 1) },
		{ health = health(" Plague Ogryn", "health_bar", 22), toughness = {},
			healthbars_indicators = indicators("healthbars_indicators_2", 1, true) },
		{ health = health(" Beast of Nurgle", "health_bar", 22), toughness = {},
			healthbars_indicators = indicators("healthbars_indicators_3", 2) },
		{ health = health(" Chaos Spawn", "extra_anchor_center", 16), toughness = {} },
	}
	local targets = {}

	for k = 1, 3 do
		targets[k] = { unit = "boss_" .. k, breed = { name = "breed_" .. k }, encounter_id = k,
			healthbars_vanilla_boss_indicator_state = { n = k } }
	end

	return setmetatable({
		_is_active = true,
		_max_health_bars = 6,
		_active_targets_array = targets,
		_queued_targets = {},
		_widget_groups = groups,
		_ui_scenegraph = { health_bar = { size = { 640, 8 } }, extra_anchor_center = { size = { 228, 6 } } },
	}, { __index = Boss })
end

local function new_game(t, options)
	options = options or {}

	-- tester: the test's t, for what a stand-in needs of it (add_engine's UIFonts).
	local game = { now = 0, persistent = {}, toggles = 0, switches = 0, t = 0, frames = 0, tester = t }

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

	-- The status engine of HealthbarsStatus.lua, handed out by a function field of the template as
	-- the core does (HealthbarsCore.lua): each marker update is one poll that reads three buffs.
	if options.status then
		local status = { counters = { polls = 0, buffs_scanned = 0, fallbacks = 0, resolves = 1, percent_formats = 0 } }
		local update = master.update_function

		function status.get_schedule()
			return "staggered"
		end

		local layout = options.layout_counters and { counters = { boss_writes = 0 } } or {}

		master.get_status = function()
			return status, layout
		end
		game.layout = options.layout_counters and layout or nil
		master.update_function = function(parent, ui_renderer, widget, marker, template, dt, t)
			status.counters.polls = status.counters.polls + 1
			status.counters.buffs_scanned = status.counters.buffs_scanned + 3

			return update(parent, ui_renderer, widget, marker, template, dt, t)
		end
		game.status = status
	end

	local element = { _markers_by_type = { [HB_TYPE] = {} }, _marker_templates = { [HB_TYPE] = master } }

	game.element, game.master = element, master

	-- options.no_switch: no _renderer (see the header).
	local healthbars = { enabled = true, _renderer = not options.no_switch and "markers" or nil }

	function healthbars:is_enabled()
		return self.enabled
	end

	-- Path R: the runtime that HudElementHealthbarsOverhead forwards to. Its update costs 4 µs; its
	-- draw costs 0.2 µs with nothing to show and 1 + 0.5 per bar µs otherwise, and draws a bar per
	-- unit while force_visible is on and sleep is off. A test that sets game.on_r_draw(runtime) sets
	-- the text counters in every draw of the attached element, as the real draw does at its end.
	local runtime

	if options.path_r then
		runtime = {
			dev = { force_visible = false, sleep = false, los_assume_clear = false, los_clear = false, frustum_check = false },
			attached = false,
			n_drawn = 0,
			n_attaches = 0,
		}

		function runtime.update(r_element, dt, t)
			if r_element ~= runtime.attached then
				return
			end

			spend(0.004)
		end

		function runtime.draw(r_element, dt, t, ui_renderer, render_settings)
			if r_element ~= runtime.attached then
				return
			end

			if game.on_r_draw then
				game.on_r_draw(runtime)
			end

			local dev = runtime.dev

			if dev.sleep or not dev.force_visible then
				runtime.n_drawn = 0
				spend(0.0002)

				return
			end

			local n = game.unit_count or 4

			runtime.n_drawn = n
			spend(0.001 + 0.0005 * n)
		end

		function runtime.dev_snapshot(out)
			out = out or {}
			out.attached = runtime.attached ~= false
			out.attaches = runtime.n_attaches
			out.records = runtime.attached and runtime.dev.force_visible and (game.unit_count or 4) or 0
			out.bars_drawn = runtime.n_drawn

			return out
		end

		healthbars._hb_runtime = runtime
		game.runtime = runtime

		-- HudElementHealthbarsOverhead: it forwards to the runtime table's functions, read at every
		-- call.
		local RElement = { __class_name = "HudElementHealthbarsOverhead" }

		RElement.__index = RElement

		function RElement.update(self, dt, t)
			runtime.update(self, dt, t)
		end

		function RElement.draw(self, dt, t, ui_renderer, render_settings)
			runtime.draw(self, dt, t, ui_renderer, render_settings)
		end

		game.r_element = setmetatable({ _ui_throttle_mode = "exempt", _ui_throttle_reason = "flag" }, RElement)
	end

	-- The player HUD's element array, which UIHud walks (game.frame). DMF appends a mod's element
	-- when it injects it and takes it out with table.remove when it removes it
	-- (dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:54-57, 104-108).
	local elements_array = { element }

	game.elements_array = elements_array

	local function hud_remove(hud_element)
		for i = #elements_array, 1, -1 do
			if elements_array[i] == hud_element then
				table.remove(elements_array, i)
			end
		end
	end

	-- The bars of the renderer in use: markers in the world-marker element, or Path R's element
	-- attached to the runtime (always Path R's without the switch).
	local function sync_markers()
		local markers = element._markers_by_type[HB_TYPE]
		local drawing = healthbars._renderer or (runtime and "r")

		for i = #markers, 1, -1 do
			markers[i] = nil
		end

		if healthbars.enabled and drawing == "markers" then
			for _ = 1, game.unit_count or 4 do
				markers[#markers + 1] = new_marker(master)
			end
		end

		if runtime then
			local attach = healthbars.enabled and drawing == "r"

			if attach and not runtime.attached then
				runtime.attached = game.r_element
				runtime.n_attaches = runtime.n_attaches + 1
				elements_array[#elements_array + 1] = game.r_element
			elseif not attach then
				runtime.attached = false
				runtime.n_drawn = 0
				hud_remove(game.r_element)
			end
		end
	end

	game.sync_markers = sync_markers

	if runtime and not options.no_switch then
		function healthbars.dev_set_renderer(name)
			if name ~= "markers" and name ~= "r" or name == healthbars._renderer then
				return false
			end

			healthbars._renderer = name
			game.switches = game.switches + 1
			sync_markers()

			return true
		end
	end

	local WM = { __class_name = "HudElementWorldMarkers" }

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

	-- HudElementBase.draw draws the widgets, and the world-marker element's _draw_widgets its markers
	-- (hud_element_world_markers.lua:241-244).
	function WM.draw(self, dt, t, ui_renderer, render_settings, input_service)
		self:_draw_markers(dt, t, input_service, ui_renderer, render_settings)
	end

	setmetatable(element, { __index = WM })

	local Boss, Attack = {}, {}

	-- The boss health element's class (see new_boss_element): its update records the indicator
	-- widgets' active flags it finds (boss_force_writes sets them false before it), marks them
	-- written again, allocates a table (boss_kb), counts two boss writes in the layout's counters
	-- (options.layout_counters) and spends 20 µs; its draw spends 10 µs.
	function Boss.update(self)
		local seen = {}
		local groups = self._widget_groups

		for i = 1, #groups do
			local widget = groups[i].healthbars_indicators

			if widget then
				seen[#seen + 1] = widget.content.healthbars_indicator_active
				widget.content.healthbars_indicator_active = true
			end
		end

		game.boss_seen = seen

		if game.layout then
			game.layout.counters.boss_writes = game.layout.counters.boss_writes + 2
		end

		spend(0.02)
	end

	function Boss.draw(self)
		spend(0.01)
	end

	game.Boss = Boss

	-- game.attack_ms: what each call costs on the fake clock.
	function Attack.add_attack_result()
		game.attack_calls = (game.attack_calls or 0) + 1
		spend(game.attack_ms or 0)
	end

	game.Attack = Attack
	-- The attack report manager's write index runs from 1 to 2048 (attack_report_manager.lua:58, 143).
	game.attack_report = setmetatable({ _write_index = 1 }, { __index = Attack })

	local cjson = {
		encode = function(value)
			return value
		end,
	}

	-- UIManager: the game calls its update every frame before post_update, which updates the HUD
	-- (scripts/game_states/state_game.lua:431, 513; scripts/managers/ui/ui_manager.lua:1050, 1147-1156).
	local UIManager = {}

	function UIManager.update(self, dt, t)
		game.ui_updates = (game.ui_updates or 0) + 1
	end

	game.UIManager = UIManager

	local G = setmetatable({
		CLASS = {
			HudElementWorldMarkers = WM,
			HudElementBossHealth = Boss,
			AttackReportManager = Attack,
			UIManager = UIManager,
		},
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
			-- An instance of the class above: its methods are read through the class table, as
			-- class() instances read them (scripts/foundation/utilities/class.lua:58-80).
			ui = setmetatable({
				get_hud = function()
					return {
						element = function(_, name)
							if name == "HudElementBossHealth" then
								return game.boss
							elseif name == "HudElementObjectiveProgressBar" then
								return game.progress
							end

							return name == "HudElementWorldMarkers" and element or nil
						end,
					}
				end,
			}, { __index = UIManager }),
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

	-- One game frame: attack reports arrive (game.reports_per_frame), UIManager.update runs with the
	-- main time (game.t, 0.016 s further each frame), then the HUD updates and draws its elements in
	-- order, Path R's after the world markers'. Path R's element reads the runtime's functions at
	-- every call. game.walking is true during the HUD's walks.
	--
	-- UIHud.update and UIHud.draw walk the element array with a limit fixed when the loop starts and
	-- index every element (scripts/managers/ui/ui_hud.lua:373-375, 427-429). The loops below do the
	-- same, so an element taken out of the array during the walk fails here as it crashes the game.
	local function hud_walk(method)
		local array = elements_array

		game.walking = true

		for i = 1, #array do
			local hud_element = array[i]
			local _ = hud_element.__class_name

			hud_element[method](hud_element, 0.016, 0, game.ui_renderer, {}, nil)
		end

		game.walking = false
	end

	function game.frame()
		local reports = game.reports_per_frame or 0

		game.frames = game.frames + 1
		game.t = game.t + 0.016
		game.attack_report._write_index = (game.attack_report._write_index - 1 + reports) % 2048 + 1
		G.Managers.ui:update(0.016, game.t)
		hud_walk("update")
		hud_walk("draw")
		spend(1)
	end

	game.WM, game.healthbars, game.spend = WM, healthbars, spend
	sync_markers()

	if options.boss then
		game.boss = new_boss_element(game, Boss)
		elements_array[#elements_array + 1] = game.boss
		healthbars._boss_health_element = game.boss
		G.ALIVE = { boss_1 = 1, boss_2 = 1, boss_3 = 1 }
		game.ui_renderer = { scale = 1, gui = "hud gui" }
	end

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
	-- Gui2.slug_text: the call, plus each character of the text as a string, plus a number's
	-- conversion, plus each px of the font size (its absolute value), plus a shadow and the
	-- alignment keys when its options have them, so every text of the probe has a cost of its own.
	slug_text = 0.0008,
	slug_text_char = 0.00001,
	slug_text_number = 0.0001,
	slug_text_px = 0.000001,
	slug_text_shadow = 0.0002,
	slug_text_aligned = 0.0001,
	localize = 0.00005,
	vector2 = 0.000031,
	scale_vector3 = 0.00007,
}

-- The font type the stand-in UIFontSettings gives the nameplates, the font manager's data for it,
-- and the texts' expected costs in µs (COST_MS, rounded to 0.001 µs as the probe rounds them).
local NAMEPLATES_FONT = "nameplates_font"
local TEXT_COSTS_US = {
	text_number_17 = 0.937,
	text_number_56 = 0.976,
	text_string_17 = 0.837,
	text_string_56 = 0.876,
	text_label = 0.914,
	text_dps = 0.884,
	text_empty = 0.814,
	text_negative = 0.92,
}

-- The HUD scale of the stand-ins, the status texts' expected costs in µs (with a shadow and the
-- alignment keys unless left out; font sizes 14, 11 and 9 times the HUD scale) and the status icons'
-- materials, Healthbars' own (Healthbars.lua's mod.textures).
local HUD_SCALE = 1.3333
local STATUS_TEXT_COSTS_US = {
	status_text_3 = 1.129,
	status_text_16 = 1.139,
	status_text_35 = 1.145,
	status_text_100 = 1.152,
	status_text_16_no_shadow = 0.939,
	status_text_16_no_alignment = 1.039,
}
local STATUS_TEXTURES = {
	bleed = "content/ui/materials/icons/presets/preset_13",
	brittleness = "content/ui/materials/icons/presets/preset_04",
}

-- The alignment constants of the bench's natives (scripts/bench/healthbars/natives.lua).
local ALIGN = { left = 4, center = 5, right = 6, top = 2, middle = 1, bottom = 3 }

-- UIFonts for the probe's status texts: the game's own ui_fonts.lua where a copy of the game's
-- source is at hand (support/env.lua, Env.game_source), run with the natives' alignment constants;
-- otherwise a copy of its get_font_options_by_style into a destination
-- (scripts/managers/ui/ui_fonts.lua:45-63).
local function ui_fonts_module(t)
	local source = t.Env.game_source()

	if source then
		local chunk = assert(loadfile(source .. "scripts/managers/ui/ui_fonts.lua"))

		setfenv(chunk, {
			math = math,
			Gui = {
				HorizontalAlignLeft = ALIGN.left,
				HorizontalAlignCenter = ALIGN.center,
				HorizontalAlignRight = ALIGN.right,
				VerticalAlignTop = ALIGN.top,
				VerticalAlignCenter = ALIGN.middle,
				VerticalAlignBottom = ALIGN.bottom,
			},
			Script = {
				new_map = function()
					return {}
				end,
			},
		})

		return chunk()
	end

	local horizontal = { left = ALIGN.left, center = ALIGN.center, right = ALIGN.right }
	local vertical = { top = ALIGN.top, center = ALIGN.middle, bottom = ALIGN.bottom }

	return {
		get_font_options_by_style = function(style, destination)
			destination.line_spacing = style.line_spacing
			destination.character_spacing = style.character_spacing
			destination.horizontal_alignment = horizontal[style.text_horizontal_alignment]
			destination.vertical_alignment = vertical[style.text_vertical_alignment]
			destination.shadow = style.drop_shadow

			return destination
		end,
	}
end

-- Engine stand-ins for the call-cost probe: a HUD with a renderer and a camera, units, a game
-- session, the bar logic, the font manager, UIFonts, DefaultPassStyles, Localize and Healthbars'
-- textures. options.units maps unit → breed_type; options.own_units is the harness's spawned list;
-- options.camera = false, options.game_object = false, options.font = false, options.localize =
-- false and options.textures = false remove those.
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
	G.Vector2 = function(x, y)
		spend(COST_MS.vector2)

		return vector(x, y, 0)
	end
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
				size = size,
				options = gui_options,
			})
			spend(on and COST_MS.bitmap_on or COST_MS.bitmap_off_alpha0)
		end,
		slug_text = function(gui_arg, text, font, font_size, position, size, gui_options)
			count("slug_text", {
				gui = gui_arg,
				text = text,
				font = font,
				font_size = font_size,
				position = position,
				size = size,
				options = gui_options,
			})
			spend(COST_MS.slug_text + COST_MS.slug_text_char * #tostring(text) +
				(type(text) == "number" and COST_MS.slug_text_number or 0) + COST_MS.slug_text_px * math.abs(font_size) +
				(gui_options.shadow and COST_MS.slug_text_shadow or 0) +
				(gui_options.horizontal_alignment ~= nil and COST_MS.slug_text_aligned or 0))
		end,
	}
	-- The engine's floor: positive x and y become at least 1, z keeps its value
	-- (scripts/managers/ui/ui_resolution.lua:52-62 for x and y; z as B0 found it in game).
	G.Gui = {
		scale_vector3 = function(v, scale)
			spend(COST_MS.scale_vector3)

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
				return HUD_SCALE
			end,
		},
		["scripts/managers/ui/ui_font_settings"] = {
			nameplates = { font_type = NAMEPLATES_FONT },
		},
		["scripts/managers/ui/ui_fonts"] = ui_fonts_module(game.tester),
		-- The text style's font options: UIFontSettings.body's line spacing, a shadow, left and top, and no
		-- character spacing (scripts/ui/default_pass_styles.lua:237-243; ui_font_settings.lua:131-137).
		["scripts/ui/default_pass_styles"] = {
			text = { font_size = 24, line_spacing = 1.2, drop_shadow = true, text_horizontal_alignment = "left",
				text_vertical_alignment = "top" },
		},
	}

	if options.textures ~= false then
		game.healthbars.textures = STATUS_TEXTURES
	end

	-- The font manager's data: a path array and render flags, as UIFontManager builds them
	-- (scripts/managers/ui/ui_font_manager.lua:74-101); data only for the nameplates' font.
	game.font_data = { path = { "content/ui/fonts/" .. NAMEPLATES_FONT, "content/ui/fonts/darktide_custom_regular" },
		render_flags = 3 }

	if options.font ~= false then
		G.Managers.font = {
			data_by_type = function(_, font_type)
				return font_type == NAMEPLATES_FONT and game.font_data or nil
			end,
		}
	end

	if options.localize ~= false then
		G.Localize = function(key)
			count("localize", key)
			spend(COST_MS.localize)

			return key
		end
	end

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

-- The Psykhanium for the numbers condition: the game mode (options.mode, "shooting_range" unless
-- given), the host's game session (options.server, true unless false), the local player's unit
-- "player", and minions with a health extension (options.health, 1000) and a perception extension
-- that is off unless the unit is in options.aware. The harness spawned options.units ("u1" to "u4"
-- unless given); options.strangers are live minions it did not spawn. Attack.execute counts its
-- calls in game.execute_calls and raises an error from the one after the first options.fail_after;
-- otherwise it records each call in game.hits (unit, damage profile, arguments, frame, and whether
-- the HUD was walking), allocates some tables (game.junk), takes game.damage (14) off the unit's
-- health and writes an attack report through the manager instance, as the game's does on the host
-- (scripts/utilities/attack/attack.lua:396). game.health[unit] is { cur, max }; game.lowest is the
-- lowest share of health after a hit. The minion spawn manager's despawns take a unit out of
-- ALIVE and HEALTH_ALIVE.
local function add_psykhanium(game, options)
	options = options or {}

	local G = game.globals
	local units = options.units or { "u1", "u2", "u3", "u4" }
	local minions = {}
	local aware = {}

	for i = 1, #units do
		minions[#minions + 1] = units[i]
	end

	for _, unit in ipairs(options.strangers or {}) do
		minions[#minions + 1] = unit
	end

	for _, unit in ipairs(options.aware or {}) do
		aware[unit] = true
	end

	-- The player's unit is alive with health too, so only its breed keeps it out.
	local player_health = { cur = 150, max = 150 }
	local alive, health_alive = { player = 1 }, { player = true }
	local extensions = {
		player = {
			health_system = {
				current_health = function()
					return player_health.cur
				end,
				max_health = function()
					return player_health.max
				end,
			},
			unit_data_system = {
				breed = function()
					return { breed_type = "player" }
				end,
			},
		},
	}

	game.health, game.hits, game.damage, game.lowest, game.execute_calls = { player = player_health }, {}, 14, 1, 0

	for i = 1, #minions do
		local unit = minions[i]
		local health = { cur = options.health or 1000, max = options.health or 1000 }

		alive[unit], health_alive[unit] = i + 1, true
		game.health[unit] = health
		extensions[unit] = {
			health_system = {
				current_health = function()
					return health.cur
				end,
				max_health = function()
					return health.max
				end,
			},
			perception_system = {
				is_perception_disabled = function()
					return not aware[unit]
				end,
			},
			unit_data_system = {
				breed = function()
					return { breed_type = "minion" }
				end,
			},
		}
	end

	G.ALIVE, G.HEALTH_ALIVE = alive, health_alive
	G.ScriptUnit = {
		has_extension = function(unit, system)
			return extensions[unit] and extensions[unit][system] or nil
		end,
	}

	local mode = options.mode or "shooting_range"

	G.Managers.state.game_mode = {
		game_mode_name = function()
			return mode
		end,
	}
	G.Managers.state.game_session = {
		is_server = function()
			return options.server ~= false
		end,
	}
	G.Managers.player = {
		local_player = function()
			return { player_unit = "player" }
		end,
	}
	G.Managers.state.minion_spawn = {
		despawn_minion = function(_, unit)
			alive[unit], health_alive[unit] = nil, nil
		end,
		despawn_all_minions = function()
			for i = 1, #minions do
				alive[minions[i]], health_alive[minions[i]] = nil, nil
			end
		end,
	}

	local profiles = { knocked_down_tick = { name = "knocked_down_tick" } }
	local Attack = {
		execute = function(unit, profile, ...)
			game.execute_calls = game.execute_calls + 1

			if options.fail_after and game.execute_calls > options.fail_after then
				error("boom")
			end

			game.junk = { {}, {}, {}, {} }

			local args = {}

			for i = 1, select("#", ...), 2 do
				local key, value = select(i, ...)

				args[key] = value
			end

			game.hits[#game.hits + 1] = { unit = unit, profile = profile, args = args, frame = game.frames,
				walking = game.walking == true }

			local health = game.health[unit]

			health.cur = health.cur - game.damage
			game.lowest = math.min(game.lowest, health.cur / health.max)
			game.attack_report:add_attack_result(profile, unit, args.attacking_unit, nil, nil, false, game.damage,
				"damaged", args.attack_type, "full", false)
			game.attack_report._write_index = game.attack_report._write_index % 2048 + 1
		end,
	}
	local previous = G.require or require

	G.require = function(path)
		if path == "scripts/utilities/attack/attack" then
			return Attack
		elseif path == "scripts/settings/damage/damage_profile_templates" then
			return profiles
		end

		return previous(path)
	end

	game.profiles = profiles
	game.exec({ op = "status" })
	game.persistent.healthbars_bench.state.units = units
end

-- The status condition's buff templates, with the game's stack counts and durations
-- (scripts/settings/buff/weapon_buff_templates.lua:65-96, 119-252, 253-332, 343-367, 384-394,
-- 1467-1492, 2482-2514, 3120-3144; archetype_buff_templates/ogryn_buff_templates.lua:3180-3189,
-- psyker_buff_templates.lua:3566-3575, veteran_buff_templates.lua:3460-3467;
-- scripts/settings/talent/talent_settings_ogryn.lua:124-127). dot marks a DoT.
local STATUS_TEMPLATES = {
	rending_debuff = { max_stacks = 16, max_stacks_cap = 16, duration = 5 },
	ogryn_staggering_damage_taken_increase = { max_stacks = 1, duration = 5 },
	increase_damage_received_while_staggered = { max_stacks = 8, duration = 5 },
	increase_impact_received_while_staggered = { max_stacks = 8, duration = 5 },
	psyker_force_staff_quick_attack_debuff = { max_stacks = 5, duration = 10 },
	veteran_improved_tag_debuff = { max_stacks = 6 },
	bleed = { max_stacks = 16, max_stacks_cap = 16, duration = 1.5, dot = true },
	bleed_long = { max_stacks = 18, max_stacks_cap = 18, duration = 9.5, dot = true },
	flamer_assault = { max_stacks = 31, max_stacks_cap = 31, duration = 4, dot = true },
	phosphor_burn = { max_stacks = 1, max_stacks_cap = 1, duration = 20, dot = true },
	warp_fire = { max_stacks = 31, max_stacks_cap = 31, duration = 8, dot = true },
	neurotoxin_interval_buff = { max_stacks = 30, max_stacks_cap = 30, duration = 4, dot = true },
	holy = { max_stacks = 20, max_stacks_cap = 20, duration = 1, dot = true },
}

-- A minion's buff extension for the status condition: stacks and start times by template, the
-- local indexes of externally controlled buffs, and every call (op, template, extra arguments,
-- frame, whether the HUD was walking, whether the unit was alive). An add at max_stacks_cap only
-- moves the start time, below it adds a stack; a template without a cap stacks on, as the game's
-- (scripts/extension_systems/buff/buff_extension_base.lua:484-512, 614-645). A removal is recorded
-- before its index is checked. The Focus Target calls on a unit outside ALIVE (deleted) raise and
-- are listed in game.outside_alive.
local function new_buff_extension(game, unit)
	local ext = { unit = unit, stacks = {}, start = {}, external = {}, n_index = 0, calls = {} }

	local function record(op, name, n_args)
		ext.calls[#ext.calls + 1] = { op = op, name = name, n_args = n_args, frame = game.frames,
			walking = game.walking == true, alive = game.globals.ALIVE[unit] ~= nil }
	end

	local function check_alive(op)
		if not game.globals.ALIVE[unit] then
			game.outside_alive[#game.outside_alive + 1] = { unit = unit, op = op, frame = game.frames }
			error(op .. " on " .. unit .. ", a unit outside ALIVE", 2)
		end
	end

	function ext:current_stacks(name)
		return self.stacks[name] or 0
	end

	function ext:add_internally_controlled_buff(name, t, ...)
		record("add", name, select("#", ...))

		local template = assert(STATUS_TEMPLATES[name], name)
		local stacks = self.stacks[name] or 0

		if not (template.max_stacks_cap and stacks >= template.max_stacks_cap) then
			self.stacks[name] = stacks + 1
		end

		self.start[name] = t
	end

	function ext:refresh_duration_of_stacking_buff(name, t)
		assert((self.stacks[name] or 0) > 0, "no stacking buff " .. name)
		record("refresh", name, 0)
		self.start[name] = t
	end

	function ext:add_externally_controlled_buff(name, t, ...)
		record("add_external", name, select("#", ...))
		self.n_index = self.n_index + 1
		self.external[self.n_index] = name
		self.stacks[name] = (self.stacks[name] or 0) + 1
		self.start[name] = t

		return false, self.n_index
	end

	function ext:has_running_buff_with_index(index)
		check_alive("has_running_buff_with_index")

		return self.external[index] ~= nil
	end

	function ext:remove_externally_controlled_buff(index)
		check_alive("remove_externally_controlled_buff")
		record("remove_external", self.external[index] or false, 0)

		local name = assert(self.external[index], "no buff at that index")

		self.external[index] = nil
		self.stacks[name] = self.stacks[name] - 1
	end

	function ext:has_buff_using_buff_template(name)
		return (self.stacks[name] or 0) > 0
	end

	return ext
end

-- The status condition's stand-ins, after add_psykhanium: BuffTemplates, FixedFrame's time (the
-- frame's), a buff extension for every unit (game.buff_ext; the player's too, so that a call on it
-- shows) and set_unkillable on every health extension (game.unkillable[unit], game.unkillable_calls).
-- game.status_step() ends each buff past its duration, every stack at once (game.expired), and
-- has each unit with a DoT lose 20 health a frame: down to 0 while unkillable, else it counts as
-- killed (game.killed).
local function add_status_world(game)
	local G = game.globals
	local units = { "player" }

	for unit in pairs(game.health) do
		if unit ~= "player" then
			units[#units + 1] = unit
		end
	end

	local exts = {}

	game.buff_ext, game.unkillable, game.unkillable_calls, game.expired, game.killed = exts, {}, {}, {}, {}
	game.outside_alive = {}

	for i = 1, #units do
		local unit = units[i]

		exts[unit] = new_buff_extension(game, unit)
	end

	local inner = G.ScriptUnit.has_extension

	G.ScriptUnit.has_extension = function(unit, system)
		local extension = inner(unit, system)

		if system == "buff_system" then
			return exts[unit]
		elseif system == "health_system" and extension and not extension.set_unkillable then
			function extension.set_unkillable(_, unkillable)
				game.unkillable[unit] = unkillable
				local dots = 0

				for name, stacks in pairs(exts[unit].stacks) do
					if STATUS_TEMPLATES[name].dot then
						dots = dots + stacks
					end
				end

				game.unkillable_calls[#game.unkillable_calls + 1] = { unit = unit, unkillable = unkillable,
					frame = game.frames, dots = dots }
			end
		end

		return extension
	end

	local templates = {}

	for name, template in pairs(STATUS_TEMPLATES) do
		templates[name] = { name = name, max_stacks = template.max_stacks, max_stacks_cap = template.max_stacks_cap,
			duration = template.duration }
	end

	game.buff_templates = templates

	local previous = G.require

	G.require = function(path)
		if path == "scripts/settings/buff/buff_templates" then
			return templates
		elseif path == "scripts/utilities/fixed_frame" then
			return {
				get_latest_fixed_time = function()
					return game.t
				end,
			}
		end

		return previous(path)
	end

	function game.status_step()
		for unit, ext in pairs(exts) do
			local dot = false

			for name, stacks in pairs(ext.stacks) do
				local template = STATUS_TEMPLATES[name]

				if stacks > 0 and template.duration and game.t > ext.start[name] + template.duration then
					ext.stacks[name] = 0
					game.expired[#game.expired + 1] = { unit = unit, name = name, frame = game.frames }
				elseif stacks > 0 and template.dot then
					dot = true
				end
			end

			local health = game.health[unit]

			if dot and health then
				health.cur = health.cur - 20

				if health.cur <= 0 then
					if game.unkillable[unit] then
						health.cur = 0
					else
						game.killed[unit] = true
					end
				end
			end
		end
	end

	function game.status_frames(n)
		for _ = 1, n do
			game.frame()
			game.status_step()
		end
	end
end

-- Increment 14's timer session --------------------------------------------------------------------

-- The DoT templates of the indicators (HealthbarsStatus.lua's registry): an enemy that has one and is
-- not unkillable dies (add_timer_world).
local TIMER_DOTS = { "bleed", "bleed_long", "flamer_assault", "phosphor_burn", "holy", "warp_fire",
	"neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3", "exploding_toxin_interval_buff" }

-- The gameplay frame lengths of a timer world in turn: 60, 144, 30, 60 and 90 fps.
local TIMER_DTS = { 1 / 60, 1 / 144, 1 / 30, 1 / 60, 1 / 90 }

-- A server's minion buff extension for the census (MinionBuffExtension's methods the census swaps,
-- minion_buff_extension.lua:266-283, 403-452; buff_extension_base.lua:614-657): stacking buffs by
-- template with their stacks, start and extra duration; an add checks the cap
-- (_check_max_stacks_cap: at the cap the start moves with a refresh flag and nothing is sent), then
-- sends (_add_rpc_synced_buff: a stack, the start with a refresh flag, an index per stack); its
-- update drains a finished drain template one stack per interval after its window, every tick at an
-- interval from its start, each removal through _remove_rpc_synced_buff, and removes a finished
-- window whole. Each instance has the game's _unit, _stacking_buffs and _buffs_by_index fields.
local function census_class(templates)
	local Class = {}

	Class.__index = Class

	local Instance = {}

	Instance.__index = Instance

	function Instance:template_name()
		return self.template.name
	end

	function Instance:stack_count()
		return self.stacks
	end

	function Class.new(unit)
		return setmetatable({ _unit = unit, _stacking_buffs = {}, _buffs_by_index = {}, n_index = 0 }, Class)
	end

	function Class:current_stacks(name)
		local instance = self._stacking_buffs[name]

		return instance and instance.stacks or 0
	end

	function Class:_check_max_stacks_cap(template, t)
		local instance = self._stacking_buffs[template.name]

		if instance and instance.stacks == (template.max_stacks_cap or template.max_stacks) then
			if template.refresh_duration_on_stack then
				instance.start = t
			end

			return false
		end

		return true
	end

	function Class:_add_rpc_synced_buff(template, t)
		local instance = self._stacking_buffs[template.name]

		if instance then
			instance.stacks = instance.stacks + 1

			if template.refresh_duration_on_stack then
				instance.start = t
			end
		else
			instance = setmetatable({ template = template, stacks = 1, start = t, extra = 0, indexes = {},
				next_tick = t + (template.interval or 0) }, Instance)
			self._stacking_buffs[template.name] = instance
		end

		self.n_index = self.n_index + 1
		self._buffs_by_index[self.n_index] = instance
		instance.indexes[#instance.indexes + 1] = self.n_index

		return self.n_index
	end

	function Class:add_internally_controlled_buff(name, t)
		local template = templates[name]

		if self:_check_max_stacks_cap(template, t) then
			self:_add_rpc_synced_buff(template, t)
		end
	end

	function Class:refresh_duration_of_stacking_buff(name, t)
		self._stacking_buffs[name].start = t
	end

	function Class:add_duration_of_stacking_buff(name, amount)
		local instance = self._stacking_buffs[name]

		instance.extra = instance.extra + amount
	end

	function Class:_remove_rpc_synced_buff(index)
		local instance = self._buffs_by_index[index]

		self._buffs_by_index[index] = nil
		instance.stacks = instance.stacks - 1

		if instance.stacks == 0 then
			self._stacking_buffs[instance.template.name] = nil
		end
	end

	function Class:update(t)
		for name, instance in pairs(self._stacking_buffs) do
			local template = instance.template
			-- Without a duration it stays.
			local window_end = template.duration and instance.start + template.duration + instance.extra

			if window_end and template.interval_stack_removal then
				while instance.next_tick < t and self._stacking_buffs[name] do
					if instance.next_tick > window_end then
						self:_remove_rpc_synced_buff(table.remove(instance.indexes))
					end

					instance.next_tick = instance.next_tick + template.interval
				end
			elseif window_end and t > window_end then
				while self._stacking_buffs[name] do
					self:_remove_rpc_synced_buff(table.remove(instance.indexes))
				end
			end
		end
	end

	return Class
end

-- A Psykhanium for increment 14's timer session (on a game from new_game with path_r and no_switch;
-- options.boss also with a boss element): add_psykhanium's four enemies u1-u4, whose buff extensions
-- are the game-timing fake (support/fake_buff_extension.lua, timing = "game": durations, drifting
-- ticks, the server's removals, the infinite-duration pause), with the game's methods the harness
-- calls (game.buff_calls lists them); a gameplay clock of their own (game.gt, 100 s ahead of the HUD's
-- main time); the status engine (support/status_engine.lua, HealthbarsStatus.lua itself) on that
-- clock, with every timed indicator in Time (s) unless options.settings says otherwise, handed out
-- through Path R's runtime as the core does (game.engine); the runtime's update polls each enemy's
-- state every 0.1 s of main time and writes its slot when it is dirty (Status.mark_shown), as
-- HealthbarsRecords.lua's poll_due and write_grid do (game.state[unit]); with options.boss, boss bar
-- 1 shows u4 with a state of its own, which the boss element's update polls (game.boss_state).
-- options.census: the buff extensions are instances of census_class, CLASS.MinionBuffExtension,
-- and nothing polls. Every enemy under a DoT writes a death into the attack reports in every frame,
-- as an unkillable unit under a DoT does, and dies (game.killed) unless it is unkillable.
-- game.burning_duration[unit] is an owner's stat for a hold's owner. game.timer_frames(n, dts) runs n
-- frames: the buffs' update at the frame's gameplay time (the lengths of dts in turn, TIMER_DTS unless
-- given; main time goes on by 0.016 s a frame), then the frame (UIManager.update, the HUD's update and
-- draw).
local function add_timer_world(game, options)
	options = options or {}

	local t = game.tester
	local G = game.globals
	local units = { "u1", "u2", "u3", "u4" }

	add_psykhanium(game, { units = units })

	local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
	local timed = dofile(t.root .. "tests/Healthbars/support/timed_registry.lua")
	local engine = Engine.new(t, { settings = options.settings or timed.SETTINGS, clock = function()
		return game.gt
	end })
	local Status = engine.Status
	local extensions = {}

	game.gt, game.engine, game.buff_calls, game.burning_duration = 100, engine, {}, {}
	game.unkillable, game.unkillable_calls, game.killed, game.death_reports = {}, {}, {}, 0

	local Census = options.census and census_class(engine.fixture.templates)

	if Census then
		G.CLASS.MinionBuffExtension = Census
		game.Census = Census
	end

	for _, unit in ipairs(units) do
		local extension

		if Census then
			extension = Census.new(unit)
		else
			extension = engine:fake({ timing = "game" })

			local function record(op, name, value)
				game.buff_calls[#game.buff_calls + 1] = { unit = unit, op = op, name = name, value = value, t = game.gt,
					frame = game.frames, walking = game.walking == true, unkillable = game.unkillable[unit] == true }
			end

			function extension:add_internally_controlled_buff(name, at, key, owner)
				record("add", name, key == "owner_unit" and owner or nil)
				self:add(name, at, 1, key == "owner_unit" and game.burning_duration[owner] or nil)
			end

			function extension:refresh_duration_of_stacking_buff(name, at)
				record("refresh", name)
				self:refresh(name, at)
			end

			function extension:add_duration_of_stacking_buff(name, amount)
				record("add_duration", name, amount)
				self:add_duration(name, amount)
			end
		end

		extensions[unit] = extension
	end

	game.extensions = extensions

	local inner = G.ScriptUnit.has_extension

	G.ScriptUnit.has_extension = function(unit, system)
		if system == "buff_system" then
			return extensions[unit]
		end

		local extension = inner(unit, system)

		if system == "health_system" and extension and not extension.set_unkillable then
			function extension.set_unkillable(_, unkillable)
				game.unkillable[unit] = unkillable
				game.unkillable_calls[#game.unkillable_calls + 1] = { unit = unit, unkillable = unkillable,
					frame = game.frames }
			end
		end

		return extension
	end

	local previous = G.require

	G.require = function(path)
		if path == "scripts/settings/buff/buff_templates" then
			return engine.fixture.templates
		elseif path == "scripts/utilities/fixed_frame" then
			return {
				get_latest_fixed_time = function()
					return game.gt
				end,
			}
		elseif path == "scripts/settings/buff/buff_settings" then
			return engine.env.G.require(path)
		end

		return previous(path)
	end
	G.Managers.time = {
		time = function(_, name)
			return name == "gameplay" and game.gt or game.t
		end,
		has_timer = function(_, name)
			return name ~= "gameplay" or game.no_gameplay_timer ~= true
		end,
	}
	game.healthbars.get = function(_, id)
		return engine.mod:get(id)
	end

	-- One HUD, as the game's UIManager keeps it (new_game's makes one per call).
	local hud = G.Managers.ui.get_hud()

	G.Managers.ui.get_hud = function()
		return hud
	end

	-- Path R: the runtime hands out the engine, and its update polls each enemy's state.
	local runtime = game.runtime
	local by_unit = {}

	game.state = {}
	runtime.records = { by_unit = by_unit }
	runtime.get_status = function()
		return Status, {}
	end

	local function poll(st, unit)
		Status.step(st, G.HEALTH_ALIVE[unit] and extensions[unit] or nil, unit, 3)
		st.polls = st.polls + 1

		if st.dirty then
			Status.mark_shown(st)
		end
	end

	if not Census then
		for i, unit in ipairs(units) do
			local st = engine:state(nil, 0)

			by_unit[unit] = { status = st, due = (i - 1) * 0.025 }
			game.state[unit] = st
		end
	end

	function runtime.update(r_element, dt)
		if r_element ~= runtime.attached then
			return
		end

		game.spend(0.004)
		engine:refresh()

		for _, unit in ipairs(units) do
			local entry = by_unit[unit]

			if entry then
				entry.due = entry.due - dt

				if entry.due <= 0 then
					entry.due = entry.due + 0.1
					poll(entry.status, unit)
				end
			end
		end
	end

	if options.boss then
		local st = engine:state(nil, 0)
		local target = game.boss._active_targets_array[1]

		target.unit, target.healthbars_vanilla_boss_indicator_state, target.due = "u4", st, 0.05
		game.boss_state = st

		function game.Boss.update(_, dt)
			engine:refresh()
			target.due = target.due - dt

			if target.due <= 0 then
				target.due = target.due + 0.1
				poll(st, "u4")
			end
		end
	end

	function game.timer_frames(n, dts)
		dts = dts or TIMER_DTS

		for _ = 1, n do
			local dt = dts[game.frames % #dts + 1]

			game.gt = game.gt + dt

			for _, unit in ipairs(units) do
				local extension = extensions[unit]

				if G.HEALTH_ALIVE[unit] then
					extension:update(game.gt, dt)

					local dot = false

					for _, name in ipairs(TIMER_DOTS) do
						local instance = extension._stacking_buffs[name]

						dot = dot or instance ~= nil and (instance.__d and instance.__d.stacks or instance.stacks) > 0
					end

					if dot then
						game.death_reports = game.death_reports + 1
						game.attack_report:add_attack_result(nil, unit, nil, nil, nil, false, 0, "died", "buff", "full", false)

						if not game.unkillable[unit] then
							game.killed[unit] = true
						end
					end
				end
			end

			game.frame()
		end
	end

	game.exec({ op = "status" })
end

-- Runs t's timer world through a scenario of holds, a re-add, add_duration and a pause, recorded by
-- timer_rec on u1-u3 and boss bar 1 (u4), with a flood of death reports (300 a frame on top of the
-- DoTs' own); returns the game, timer_rec's start and stop replies, the frames run in the section,
-- and per watch and indicator the frames in which the state's slot showed a text (the test's own
-- count of what the rows must hold).
local function timer_section(t)
	local game = new_game(t, { path_r = true, no_switch = true, boss = true })

	add_timer_world(game, { boss = true })
	game.exec({ op = "install" })
	game.reports_per_frame = 300

	local started = game.exec({ op = "timer_rec", start = true, units = { 1, 2, 3 }, boss = 1, frames = 3000 })
	local shown, ids = {}, {}

	for e, entry in ipairs(started.entries or {}) do
		ids[e] = entry.id
	end

	local watched = { game.state.u1, game.state.u2, game.state.u3, game.boss_state }
	local frames = 0

	local function run(n)
		for _ = 1, n do
			game.timer_frames(1)
			frames = frames + 1

			for w, st in ipairs(watched) do
				shown[w] = shown[w] or {}

				for e, id in ipairs(ids) do
					local i = game.engine.index[id]

					if st.shown_on[i] and game.engine.mod:get(game.engine.Status.REGISTRY[i].mode[1]) == "time" then
						shown[w][e] = (shown[w][e] or 0) + 1
					end
				end
			end
		end
	end

	local function exec(command)
		local reply = game.exec(command)

		t.eq(reply.error, nil, command.op)

		return reply
	end

	-- u1: Chordclaw Bleed held at 12 for 1 s, then its drain, a re-add of 3 mid-drain and 3 s more.
	exec({ op = "hold", unit = 1, name = "bleed_long", count = 12, seconds = 1 })
	-- u2: Brittleness from two templates for 1 s, and the Mortis grenade's (no duration).
	exec({ op = "hold", unit = 2, name = "rending_debuff", count = 16, seconds = 1 })
	exec({ op = "hold", unit = 2, name = "rending_debuff_medium", count = 1, seconds = 0.5 })
	exec({ op = "hold", unit = 2, name = "hordes_buff_grenade_explosion_applies_rending_debuff_effect", add = 1 })
	-- u3: Sanctification at 5 for 0.5 s; u4 (the boss): Burn at 6, and Toxin from two templates (4 and 3
	-- stacks, the second's ending first) for 0.5 s.
	exec({ op = "hold", unit = 3, name = "holy", count = 5, seconds = 0.5 })
	exec({ op = "hold", unit = 4, name = "flamer_assault", count = 6, seconds = 0.5 })
	exec({ op = "hold", unit = 4, name = "neurotoxin_interval_buff", count = 4, seconds = 0.5 })
	exec({ op = "hold", unit = 4, name = "neurotoxin_interval_buff2", count = 3, seconds = 0.5 })
	run(240)
	-- Sanctification paused for 1 s mid-drain; 3 s more on Chordclaw Bleed.
	exec({ op = "pause_kw", unit = 3, keyword = "infinite_holy_debuff", seconds = 1 })
	exec({ op = "hold", unit = 1, name = "bleed_long", add_duration = 3 })
	run(360)
	exec({ op = "hold", unit = 1, name = "bleed_long", add = 3 })
	run(1500)

	local stopped = exec({ op = "timer_rec", stop = true })

	return game, started, stopped, frames, shown
end

-- The chunks timer_dump hands out for the last section (its header, then its rows `count` frames a
-- chunk), each loaded as timer_check.lua loads a dumped file.
local function dumped_chunks(game, count)
	local chunks, from = {}, 1

	local function load(reply)
		local fn = assert(loadstring(reply.lua))

		setfenv(fn, { math = math })

		return fn()
	end

	chunks[1] = load(game.exec({ op = "timer_dump", part = "header" }))

	repeat
		local reply = game.exec({ op = "timer_dump", from = from, count = count })

		chunks[#chunks + 1] = load(reply)
		from = reply.to + 1
	until not reply.more

	return chunks
end

return {
	{ "install swaps seven functions and remove restores the originals", function(t)
		local game = new_game(t)
		local original_update = game.WM.update
		local original_ui_update = game.UIManager.update

		local report = game.exec({ op = "install" })

		-- Six timing swaps, a line for the Path R runtime this Healthbars doesn't have, and the
		-- UIManager.update swap that applies the conditions.
		t.eq(#report, 8)
		t.eq(report[7], "Path R runtime: not found")
		t.eq(report[8], "UIManager.update: installed")
		t.ok(game.WM.update ~= original_update, "update is wrapped")
		t.ok(game.UIManager.update ~= original_ui_update, "UIManager.update is wrapped")
		t.eq(#game.exec({ op = "status" }).swaps, 7)

		-- The wrapper calls the original.
		game.frame()
		t.eq(game.ui_updates, 1)

		game.exec({ op = "remove" })

		t.eq(game.WM.update, original_update)
		t.eq(game.UIManager.update, original_ui_update)
		t.eq(#game.exec({ op = "status" }).swaps, 0)
	end },

	{ "a run needs the UIManager.update swap, where its conditions are applied", function(t)
		local game = new_game(t)

		game.globals.CLASS.UIManager = nil

		local report = game.exec({ op = "install" })

		t.eq(report[8], "UIManager.update: not found")

		local reply = game.exec({ op = "start", repeats = 1 })

		t.ok(reply.error and reply.error:find("UIManager.update is not swapped", 1, true), tostring(reply.error))
		game.exec({ op = "remove" })
	end },

	{ "a block's condition is applied at the next UIManager.update, outside the HUD's element walk", function(t)
		local game = new_game(t)

		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "off" }, conditions = { off = { enabled = false } }, frames = 2, drop = 1 })

		-- The frame boundary in the world-marker update queues the condition and changes nothing.
		local toggles_in_hud = 0
		local WM_update = game.WM.update

		game.WM.update = function(...)
			local before = game.toggles

			WM_update(...)
			toggles_in_hud = toggles_in_hud + game.toggles - before
		end

		game.frame()
		t.eq(game.healthbars.enabled, true, "queued, not applied")

		-- UIManager.update applies it, before the HUD's update.
		game.frame()
		t.eq(game.healthbars.enabled, false)
		t.eq(toggles_in_hud, 0, "no DMF state change inside the HUD's update")

		for _ = 1, 10 do
			game.frame()
		end

		local results = game.exec({ op = "results" })

		t.eq(results.run.done, true)
		t.eq(results.blocks[1].frames, 2)
		t.eq(results.blocks[1].markers_at_start, 0, "the dropped frame ran under the condition")
		t.eq(game.healthbars.enabled, true, "the final condition, applied the same way")
		t.eq(toggles_in_hud, 0)
		game.WM.update = WM_update
		game.exec({ op = "remove" })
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

	{ "status and the block results show the status engine's schedule and counters", function(t)
		local game = new_game(t, { status = true })

		t.same(game.exec({ op = "status" }).status_engine, { schedule = "staggered", counters = { polls = 0,
			buffs_scanned = 0, fallbacks = 0, resolves = 1, percent_formats = 0 } })
		game.exec({ op = "install" })
		game.exec({ op = "start", repeats = 1, frames = 5, drop = 2 })

		for _ = 1, 40 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local on, off = results.blocks[1], results.blocks[2]

		-- 4 markers, one poll of 3 buffs each per frame, while Healthbars is on.
		t.eq(on.label, "on")
		t.same(on.status_per_frame, { polls = 4, buffs_scanned = 12, fallbacks = 0 })
		t.eq(on.status_at_end.polls - on.status_at_start.polls, 20)
		t.same(off.status_per_frame, { polls = 0, buffs_scanned = 0, fallbacks = 0 })
		game.exec({ op = "remove" })

		-- A Healthbars without the engine: none of it.
		local plain = new_game(t)

		t.eq(plain.exec({ op = "status" }).status_engine, nil)
		plain.exec({ op = "install" })
		plain.exec({ op = "start", repeats = 1, frames = 5, drop = 2 })

		for _ = 1, 40 do
			plain.frame()
		end

		results = plain.exec({ op = "results" })
		t.eq(results.blocks[1].status_per_frame, nil)
		t.eq(results.blocks[1].status_at_start, nil)
		plain.exec({ op = "remove" })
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

	{ "the probe times each engine call net of an empty loop of its length, as the median of three rounds", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion", player = "player", other = "minion" }, own_units = { "own" } })
		-- Every timed loop, the empty one too, carries 0.002 ms of clock overhead.
		game.clock_overhead = 0.002

		local costs = game.exec({ op = "probe" }).call_costs

		t.eq(costs.error, nil)
		t.eq(costs.calls, 2000)
		t.eq(costs.text_calls, 125)
		t.eq(costs.rounds, 3)
		t.near(costs.empty_us, 0.001, 1e-12)

		-- µs per call: the stand-ins' costs, the clock overhead gone (the text and status icon loops'
		-- through an empty loop of their own length), the slow first round of on-screen rects ignored.
		local expected = {
			vector3 = 0.03,
			color_create = 0.03,
			vector2 = 0.031,
			scale_vector3 = 0.07,
			rect_on = 0.33,
			rect_off_alpha0 = 0.2,
			bitmap_on = 0.39,
			bitmap_off_alpha0 = 0.2,
			status_icon_bleed = 0.39,
			status_icon_brittleness = 0.39,
			world_position_to_elements = 0.04,
			has_extension = 0.016,
			game_object_field = 0.21,
			world_to_screen = 0.136,
			world_to_screen_to_elements = 0.156,
			inside_frustum = 0.1,
			rotation_to_elements = 0.06,
			hhbl_update_idle = 0.175,
			localize = 0.05,
		}

		for name, us in pairs(TEXT_COSTS_US) do
			expected[name] = us
		end

		for name, us in pairs(STATUS_TEXT_COSTS_US) do
			expected[name] = us
		end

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

		-- The on-screen bitmaps by material: the end caps, then each round's status icons, Bleed's
		-- 125 then Brittleness's.
		local caps, icons = {}, {}

		for i = 1, #calls.bitmap_on do
			local call = calls.bitmap_on[i]
			local list = call.material == "content/ui/materials/bars/simple/end" and caps or icons

			list[#list + 1] = call
		end

		t.eq(#calls.rect_on, 6000)
		t.eq(#calls.rect_off, 6000)
		t.eq(#caps, 6000)
		t.eq(#calls.bitmap_off, 6000)
		t.eq(#calls.game_object_field, 6000)
		-- Each round times world_to_screen twice (with and without to_elements).
		t.eq(#calls.world_to_screen, 12000)

		local rect = calls.rect_on[1]

		t.eq(rect.gui, game.gui)
		t.same(rect.options, { color = { 255, 255, 0, 255 }, snap_pixel_positions = false })
		t.same(calls.rect_off[1].options, { color = { 0, 0, 0, 0 }, snap_pixel_positions = false })
		t.eq(caps[1].flags, 0)

		-- The status icons: Healthbars' own Bleed and Brittleness materials, 125 calls a loop, three
		-- rounds, at the slot's place and in its box of 25 x the HUD scale, white, with the options of
		-- UIRenderer.script_draw_bitmap on the HUD (no render pass key).
		local slot_size = { 25 * 1.3333, 25 * 1.3333, 0 }

		t.eq(#icons, 3 * 2 * 125)

		for round = 1, 3 do
			for i, name in ipairs({ "bleed", "brittleness" }) do
				local first = (round - 1) * 2 * 125 + (i - 1) * 125

				for _, call in ipairs({ icons[first + 1], icons[first + 125] }) do
					t.eq(call.gui, game.gui)
					t.eq(call.material, STATUS_TEXTURES[name], name)
					t.eq(call.flags, 0)
					t.same(call.position, { 20, 140, 999 })
					t.same(call.size, slot_size)
					t.same(call.options, { color = { 255, 255, 255, 255 }, snap_pixel_positions = false })
				end
			end
		end

		for i = 1, #calls.world_position do
			t.eq(calls.world_position[i].unit, "own")
			t.eq(calls.world_position[i].node, 7)
		end

		t.same(calls.game_object_field[1], { session = "session", id = 42, field = "damage" })
		t.eq(calls.world_to_screen[1].camera, game.camera)
		t.same(calls.world_to_screen[1].position, { 1, 2, 3 }, "the minion's head position")

		-- The texts, as the logic pass draws them on the HUD renderer: eight loops of 125 calls,
		-- three rounds, the nameplates' font data, the pass's box and UIRenderer.script_draw_text's
		-- option keys with the HUD's values (no render pass key). Each round's six status text loops
		-- follow its eight.
		local texts = {
			{ 42, 17, 255 },
			{ 42, 56.4, 255 },
			{ "42", 17, 255 },
			{ "42", 56.4, 255 },
			{ "Unyielding", 14.4, 255 },
			{ "123 DPS", 14.4, 255 },
			{ "", 14.4, 255 },
			{ 42, -17 / 60, -4.25 },
		}

		t.eq(#calls.slug_text, 3 * 14 * 125)
		t.eq(#calls.slug_text + #icons, 6000, "the probe frame's texts and status icons: R2's 6,000 texts at most")

		for i = 1, #texts do
			local text, font_size, alpha = texts[i][1], texts[i][2], texts[i][3]

			for round = 1, 3 do
				local first = (round - 1) * 14 * 125 + (i - 1) * 125

				for _, call in ipairs({ calls.slug_text[first + 1], calls.slug_text[first + 125] }) do
					t.eq(call.gui, game.gui)
					t.eq(call.text, text, "text " .. i)
					t.eq(type(call.text), type(text), "a number stays a number, a string a string")
					t.eq(call.font, game.font_data.path, "the font manager's path array")
					t.eq(call.font_size, font_size)
					t.same(call.position, { 20, 100, 999 })
					t.same(call.size, { 600, 6, 0 })
					t.same(call.options, {
						material_flags = 0,
						flags = 3,
						color = { alpha, 255, 255, 255 },
						snap_pixel_positions = false,
					})
				end
			end
		end

		-- The status texts, as the world markers' text pass draws a slot's: the same font, the font
		-- size in UI units times the HUD scale, the slot's place and box, and the pass style's options
		-- through UIFonts (line spacing 1.2, the alignments, the shadow; no character spacing) with
		-- UIRenderer.script_draw_text's keys, in the status yellow; "16" once without the shadow and
		-- once without both alignment keys.
		local right_bottom = { horizontal_alignment = ALIGN.right, vertical_alignment = ALIGN.bottom }
		local centred = { horizontal_alignment = ALIGN.center, vertical_alignment = ALIGN.middle }
		local no_alignment = {}
		local status_texts = {
			{ "3", 14, right_bottom, true },
			{ "16", 14, right_bottom, true },
			{ "35%", 11, centred, true },
			{ "100%", 9, centred, true },
			{ "16", 14, right_bottom, nil },
			{ "16", 14, no_alignment, true },
		}

		for i = 1, #status_texts do
			local text, size, alignment, shadow = status_texts[i][1], status_texts[i][2], status_texts[i][3],
				status_texts[i][4]

			for round = 1, 3 do
				local first = (round - 1) * 14 * 125 + (8 + i - 1) * 125

				for _, call in ipairs({ calls.slug_text[first + 1], calls.slug_text[first + 125] }) do
					t.eq(call.gui, game.gui)
					t.eq(call.text, text, "status text " .. i)
					t.eq(call.font, game.font_data.path, "the nameplates' font")
					t.eq(call.font_size, size * 1.3333)
					t.same(call.position, { 20, 140, 999 })
					t.same(call.size, slot_size)
					t.same(call.options, {
						line_spacing = 1.2,
						horizontal_alignment = alignment.horizontal_alignment,
						vertical_alignment = alignment.vertical_alignment,
						shadow = shadow,
						material_flags = 0,
						flags = 3,
						color = { 255, 255, 255, 0 },
						snap_pixel_positions = false,
					}, "status text " .. i)
				end
			end
		end

		t.eq(#calls.localize, 6000)
		t.eq(calls.localize[1], "loc_glossary_armour_type_resistant")

		-- The bar logic runs with the core's own settings.
		local env = t.Env.new({ settings = {} })

		env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

		local template = env:load("Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua")

		t.same(game.bar_logic_settings, template.bar_settings)
	end },

	{ "the probe frees each loop's temporaries, so it never holds more than one loop's worth", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion" }, own_units = { "own" } })
		game.exec({ op = "probe" })

		-- One loop makes 2,000 temporaries; the setup keeps eight (the rects' two positions and size,
		-- the status slot's place and box, the texts' position and box, and the minion's head
		-- position). Without the frees the rounds would hold 42,000.
		t.eq(game.temp_peak, (2000 + 8) * 16)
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

	{ "the probe skips the texts without the font's data, and Localize before it exists", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion" }, own_units = { "own" }, font = false, localize = false })

		local costs = game.exec({ op = "probe" }).call_costs
		local skipped = { localize = "no Localize" }

		for name in pairs(TEXT_COSTS_US) do
			skipped[name] = "no font data"
			t.eq(costs.us[name], nil, name)
		end

		for name in pairs(STATUS_TEXT_COSTS_US) do
			skipped[name] = "no font data"
			t.eq(costs.us[name], nil, name)
		end

		t.same(costs.skipped, skipped)
		t.eq(costs.us.localize, nil)
		t.eq(game.calls.slug_text, nil)
		t.ok(costs.us.rect_on and costs.us.world_position_to_elements, "the other calls still run")

		-- The font manager without data for the nameplates' font.
		game = new_game(t)
		add_engine(game, { units = { own = "minion" }, own_units = { "own" } })
		game.font_data = nil
		costs = game.exec({ op = "probe" }).call_costs
		t.eq(costs.skipped.text_label, "no font data")
		t.eq(costs.skipped.status_text_35, "no font data")
		t.eq(game.calls.slug_text, nil)
		t.ok(costs.us.localize, "Localize still runs")
		t.ok(costs.us.status_icon_bleed, "the status icons still run")
	end },

	{ "the probe skips the status icons without Healthbars' textures", function(t)
		local game = new_game(t)

		add_engine(game, { units = { own = "minion" }, own_units = { "own" }, textures = false })

		local costs = game.exec({ op = "probe" }).call_costs

		t.same(costs.skipped, {
			status_icon_bleed = "no Healthbars texture",
			status_icon_brittleness = "no Healthbars texture",
		})
		t.eq(costs.us.status_icon_bleed, nil)
		t.eq(#game.calls.bitmap_on, 6000, "only the end caps")
		t.ok(costs.us.status_text_16 and costs.us.bitmap_on, "the other calls still run")

		-- A textures table without one of the two: only that one is skipped.
		game = new_game(t)
		add_engine(game, { units = { own = "minion" }, own_units = { "own" }, textures = false })
		game.healthbars.textures = { bleed = STATUS_TEXTURES.bleed }
		costs = game.exec({ op = "probe" }).call_costs
		t.same(costs.skipped, { status_icon_brittleness = "no Healthbars texture" })
		t.near(costs.us.status_icon_bleed, 0.39, 1e-9)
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

	{ "install also swaps Path R's update and draw on its runtime table, and remove restores them", function(t)
		local game = new_game(t, { path_r = true })
		local runtime = game.runtime
		local update, draw = runtime.update, runtime.draw
		local report = game.exec({ op = "install" })

		t.eq(#report, 9)
		t.eq(report[7], "Path R runtime.update: installed")
		t.eq(report[8], "Path R runtime.draw: installed")
		t.eq(report[9], "UIManager.update: installed")
		t.ok(runtime.update ~= update and runtime.draw ~= draw, "both are wrapped")
		t.eq(#game.exec({ op = "status" }).swaps, 9)

		game.exec({ op = "remove" })

		t.eq(runtime.update, update)
		t.eq(runtime.draw, draw)
	end },

	{ "an ABBA run of Path R forced visible against off: renderer switch, knobs, times, bars and counters", function(t)
		local game = new_game(t, { path_r = true })
		local runtime = game.runtime

		game.exec({ op = "install" })

		local started = game.exec({
			op = "start",
			conditions = { vis = { renderer = "r", visible = true }, off = { enabled = false } },
			a = "vis",
			repeats = 1,
			frames = 5,
			drop = 2,
		})

		t.eq(started.started, 4)

		-- Every field of the counters exists before a game frame fills them.
		local plan = game.persistent.healthbars_bench.state.run.plan

		t.eq(plan[1].r_at_start.attached, false)
		t.eq(plan[1].r_at_end.bars_drawn, 0)

		game.frame()
		t.eq(game.healthbars._renderer, "markers", "the first frame queues the block's condition")
		game.frame()
		t.eq(game.healthbars._renderer, "r", "the next frame's UIManager.update switched the renderer")
		t.eq(runtime.dev.force_visible, true)
		t.eq(#game.element._markers_by_type[HB_TYPE], 0, "no markers with Path R")
		t.eq(game.elements_array[2], game.r_element, "Path R's element after the world markers")

		-- The off blocks take Path R's element out of the HUD's element array; the fake HUD's walk
		-- fails if that happens during the walk, as the game's does.
		for _ = 1, 40 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local vis, off = results.blocks[1], results.blocks[2]

		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.eq(vis.label, "vis")
		t.eq(off.label, "off")
		-- One switch: the other vis blocks find the renderer already "r". Healthbars went off for
		-- the two off blocks in the middle and on again for the last vis block.
		t.eq(game.switches, 1)
		t.eq(game.toggles, 2)

		-- Path R's update costs 4 µs and its draw 1 + 0.5 per bar for 4 bars; the world-marker
		-- element without markers costs 25 µs.
		t.near(vis.stats.r_upd.mean, 4, 1e-6)
		t.near(vis.stats.r_drw.mean, 3, 1e-6)
		t.eq(vis.stats.r_drawn.median, 4)
		t.eq(vis.stats.r_drawn.min, 4)
		t.near(vis.r_us_per_drawn_bar, 7 / 4, 1e-6)
		t.near(results.conditions.vis.total_us_mean, 25 + 4 + 3, 1e-6)
		t.near(results.conditions.off.total_us_mean, 25, 1e-6)
		t.eq(results.conditions.vis.r_drawn_mean, 4)
		t.eq(results.conditions.vis.r_drawn_min, 4)
		t.eq(results.conditions.off.r_drawn_mean, 0)
		t.eq(off.r_us_per_drawn_bar, nil)

		-- The counters when the block's recording started and ended.
		t.eq(vis.r_at_start.attached, true)
		t.eq(vis.r_at_start.records, 4)
		t.eq(vis.r_at_end.bars_drawn, 4)
		t.eq(off.r_at_end.attached, false)

		-- The final condition turns Healthbars on and the knobs off; the renderer stays.
		t.eq(game.healthbars.enabled, true)
		t.eq(runtime.dev.force_visible, false)
		t.eq(game.healthbars._renderer, "r")

		local report = game.exec({ op = "remove" })
		local back = false

		for i = 1, #report do
			if report[i] == "Healthbars renderer: back to markers" then
				back = true
			end
		end

		t.ok(back, "remove reports the renderer back")
		t.eq(game.healthbars._renderer, "markers")
		t.eq(game.switches, 2)
		t.eq(#game.element._markers_by_type[HB_TYPE], 4, "the markers are back")
	end },

	{ "sleep, los_assume_clear and los_clear set Path R's knobs, the next condition clears them, remove too", function(t)
		local game = new_game(t, { path_r = true })
		local dev = game.runtime.dev

		game.exec({ op = "install" })
		game.exec({
			op = "start",
			pattern = { "sleep", "on" },
			conditions = {
				sleep = { renderer = "r", sleep = true, los_assume_clear = true, los_clear = true, frustum_check = true },
				on = {},
			},
			frames = 3,
			drop = 1,
		})
		game.frame()
		game.frame()

		t.eq(dev.sleep, true)
		t.eq(dev.los_assume_clear, true)
		t.eq(dev.los_clear, true)
		t.eq(dev.frustum_check, true)
		t.eq(dev.force_visible, false)
		t.eq(game.exec({ op = "status" }).path_r.knobs.los_clear, true)
		t.eq(game.exec({ op = "status" }).path_r.knobs.frustum_check, true)

		-- 1 + 1 dropped frames and 3 recorded ones; the on block's condition comes in the frame after.
		for _ = 1, 4 do
			game.frame()
		end

		t.eq(dev.sleep, true, "the sleep block is still recording")
		game.frame()
		t.eq(dev.sleep, false, "the on block clears sleep")
		t.eq(dev.los_assume_clear, false)
		t.eq(dev.los_clear, false)
		t.eq(dev.frustum_check, false)

		local results = game.exec({ op = "results" })

		t.near(results.blocks[1].stats.r_drw.mean, 0.2, 1e-6, "the sleeping draw returns at once")
		t.eq(results.blocks[1].stats.r_drawn.max, 0)

		-- Knobs a console set are cleared by remove once the harness has set them.
		dev.force_visible = true
		dev.los_clear = true
		game.persistent.healthbars_bench.state.path_r_knobs_set = true
		game.exec({ op = "remove" })
		t.eq(dev.force_visible, false)
		t.eq(dev.los_clear, false)
	end },

	{ "the attack reports written per frame, across the ring's wrap", function(t)
		local game = new_game(t, { path_r = true })

		game.attack_report._write_index = 2040
		game.reports_per_frame = 3
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "on" }, conditions = { on = {} }, frames = 6, drop = 1 })

		for _ = 1, 12 do
			game.frame()
		end

		local stats = game.exec({ op = "results" }).blocks[1].stats

		t.eq(stats.ring.min, 3)
		t.eq(stats.ring.max, 3)
		t.ok(game.attack_report._write_index < 2040, "the index wrapped")
		game.exec({ op = "remove" })
	end },

	{ "status and probe show the renderer and Path R: knobs, UIThrottle mode and counters", function(t)
		local game = new_game(t, { path_r = true })

		game.healthbars.dev_set_renderer("r")
		game.runtime.dev.los_assume_clear = true

		local status = game.exec({ op = "status" })

		t.eq(status.renderer, "r")
		t.same(status.path_r.knobs, {
			force_visible = false, sleep = false, los_assume_clear = true, los_clear = false, frustum_check = false,
		})
		t.eq(status.path_r.ui_throttle_mode, "exempt")
		t.eq(status.path_r.ui_throttle_reason, "flag")
		t.eq(status.path_r.counters.attached, true)
		t.eq(status.path_r.counters.attaches, 1)

		add_engine(game, {})

		local reply = game.exec({ op = "probe" })

		t.eq(reply.path_r, true)
		t.eq(reply.healthbars_renderer, "r")

		-- Without Path R.
		game = new_game(t)
		t.eq(game.exec({ op = "status" }).path_r, nil)
	end },

	{ "a renderer other than markers or r is refused, and Healthbars off switches nothing", function(t)
		local game = new_game(t, { path_r = true })

		game.exec({ op = "install" })

		local reply = game.exec({ op = "start", conditions = { x = { renderer = "R" } }, pattern = { "x" } })

		t.ok(reply.error and reply.error:find("renderer must be", 1, true), tostring(reply.error))

		-- A condition that turns Healthbars off leaves the renderer alone.
		game.exec({
			op = "start",
			pattern = { "off" },
			conditions = { off = { enabled = false, renderer = "r" } },
			frames = 2,
			drop = 1,
		})
		game.frame()
		game.frame()
		t.eq(game.healthbars.enabled, false, "the condition was applied")
		t.eq(game.healthbars._renderer, "markers")
		t.eq(game.switches, 0)
		game.exec({ op = "remove" })
	end },

	{ "a markers block after a Path R block switches back without touching the HUD's element walk", function(t)
		local game = new_game(t, { path_r = true })

		game.exec({ op = "install" })
		game.exec({
			op = "start",
			pattern = { "r", "m", "r" },
			conditions = { r = { renderer = "r", visible = true }, m = { renderer = "markers", visible = true } },
			frames = 3,
			drop = 2,
		})

		-- dev_set_renderer("markers") takes Path R's element out of the HUD's element array, as
		-- DMF's remove_injected_hud_elements does; the fake HUD's walk fails if that happens in it.
		for _ = 1, 40 do
			game.frame()
		end

		local results = game.exec({ op = "results" })

		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.eq(#results.blocks, 3)
		t.eq(game.switches, 3)
		t.eq(results.blocks[1].stats.r_drawn.min, 4)
		t.eq(results.blocks[2].stats.r_drawn.max, 0)
		t.eq(results.blocks[2].markers_at_end, 4)
		t.eq(results.blocks[3].stats.r_drawn.min, 4)
		game.exec({ op = "remove" })
		t.eq(game.healthbars._renderer, "markers")
		t.eq(#game.elements_array, 1)
	end },

	-- From R4 on Healthbars has Path R's runtime and no renderer switch: the harness counts it as Path
	-- R (hb_bench.lua's healthbars_renderer), so the conditions that name "r" run as written and
	-- nothing is switched, also not back at remove; "markers" is refused at start.
	{ "a Healthbars with Path R and no renderer switch counts as Path R: r holds, markers is refused", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })
		local runtime = game.runtime

		t.eq(rawget(game.healthbars, "_renderer"), nil)
		t.eq(game.healthbars.dev_set_renderer, nil)
		t.eq(runtime.attached, game.r_element, "Path R draws from the start")
		t.eq(#game.element._markers_by_type[HB_TYPE], 0, "no markers")

		game.exec({ op = "install" })
		t.eq(game.exec({ op = "status" }).renderer, "r")
		add_engine(game, {})
		t.eq(game.exec({ op = "probe" }).healthbars_renderer, "r")

		local reply = game.exec({ op = "start", pattern = { "m" },
			conditions = { m = { renderer = "markers", visible = true } } })

		t.ok(reply.error and reply.error:find("condition m: this Healthbars has no world-marker renderer", 1, true),
			tostring(reply.error))
		t.eq(game.persistent.healthbars_bench.state.run, nil, "nothing started")

		local started = game.exec({
			op = "start",
			conditions = { vis = { renderer = "r", visible = true }, off = { enabled = false } },
			a = "vis",
			repeats = 1,
			frames = 5,
			drop = 2,
		})

		t.eq(started.started, 4)

		for _ = 1, 40 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local vis, off = results.blocks[1], results.blocks[2]

		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.eq(vis.label, "vis")
		t.eq(vis.stats.r_drawn.min, 4, "Path R drew in every vis frame")
		t.eq(off.stats.r_drawn.max, 0)
		t.eq(game.switches, 0, "nothing to switch")
		t.eq(game.toggles, 2)

		local report = game.exec({ op = "remove" })

		for i = 1, #report do
			t.ok(not report[i]:find("Healthbars renderer", 1, true), report[i])
		end

		t.eq(rawget(game.healthbars, "_renderer"), nil)
		t.eq(runtime.attached, game.r_element, "Path R still draws after remove")
	end },

	{ "the boss element: update and draw timed apart, their sum as boss, its memory and its writes", function(t)
		local game = new_game(t, { boss = true, status = true, layout_counters = true })

		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "on" }, conditions = { on = {} }, frames = 5, drop = 2 })

		-- The collector stopped: a cycle that ends inside a timed update would lower the count there,
		-- and boss_kb would be negative in that frame.
		collectgarbage("stop")

		for _ = 1, 20 do
			game.frame()
		end

		collectgarbage("restart")

		local block = game.exec({ op = "results" }).blocks[1]
		local stats = block.stats

		t.near(stats.boss_upd.median, 20, 1e-6)
		t.near(stats.boss_drw.median, 10, 1e-6)
		t.near(stats.boss.median, 30, 1e-6)
		t.ok(stats.boss_kb.min > 0, "the update's table is counted: " .. stats.boss_kb.min)
		-- total_us still holds the boss element's time once.
		t.near(stats.total_us.median, stats.upd.median + stats.drw.median + 30, 1e-6)
		t.eq(block.boss_writes_per_frame, 2)
		t.eq(block.boss_at_end.boss_writes - block.boss_at_start.boss_writes, 10)
		t.eq(game.exec({ op = "status" }).boss.writes, game.layout.counters.boss_writes)
		game.exec({ op = "remove" })

		-- Without the layout's counters: no writes, the times as before.
		local plain = new_game(t, { boss = true, status = true })

		plain.exec({ op = "install" })
		plain.exec({ op = "start", pattern = { "on" }, conditions = { on = {} }, frames = 5, drop = 2 })

		for _ = 1, 20 do
			plain.frame()
		end

		block = plain.exec({ op = "results" }).blocks[1]
		t.eq(block.boss_writes_per_frame, nil)
		t.eq(block.boss_at_start, nil)
		t.near(block.stats.boss_upd.median, 20, 1e-6)
		t.eq(plain.exec({ op = "status" }).boss.writes, nil)
		plain.exec({ op = "remove" })
	end },

	{ "boss_force_writes marks every shown indicator widget unwritten before the timed update; remove ends it", function(t)
		local game = new_game(t, { boss = true })
		local original_update = game.Boss.update

		-- Group 3's widget is hidden (the writer before increment 8 skipped a bar with nothing to show).
		game.boss._widget_groups[3].healthbars_indicators.visible = false

		t.eq(game.exec({ op = "boss_force_writes", on = true }).applied, false, "not installed yet")
		game.exec({ op = "boss_force_writes", on = false })
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "forced", "plain" }, conditions = { forced = {}, plain = {} },
			frames = 4, drop = 1 })
		game.frame()
		t.same(game.boss_seen, { true, true, true })

		local reply = game.exec({ op = "boss_force_writes", on = true })

		t.eq(reply.boss_force_writes, true)
		t.eq(reply.applied, true)
		game.frame()
		-- Every shown indicator widget, also group 1's, which no bar shows; not the hidden one.
		t.same(game.boss_seen, { false, false, true })
		t.eq(game.exec({ op = "status" }).boss.force_writes, true)

		for _ = 1, 5 do
			game.frame()
		end

		game.exec({ op = "boss_force_writes", on = false })

		for _ = 1, 10 do
			game.frame()
		end

		t.same(game.boss_seen, { true, true, true })

		local blocks = game.exec({ op = "results" }).blocks

		-- The two writes of false cost 1 ms on the fake clock, outside the timed update.
		t.near(blocks[1].stats.boss_upd.max, 20, 1e-6)
		t.near(blocks[2].stats.boss_upd.max, 20, 1e-6)

		game.exec({ op = "boss_force_writes", on = true })

		local report = game.exec({ op = "remove" })
		local off = false

		for i = 1, #report do
			off = off or report[i] == "boss_force_writes: off"
		end

		t.ok(off, "remove reports it")
		t.eq(game.Boss.update, original_update, "the update swap is restored")
		t.eq(game.exec({ op = "status" }).boss.force_writes, false)
		game.frame()
		t.same(game.boss_seen, { true, true, true })
	end },

	{ "boss_dump describes every bar and group of the boss elements, and changes nothing", function(t)
		local game = new_game(t, { boss = true })
		local before = game.boss._widget_groups[2].healthbars_indicators.content.healthbars_indicator_active
		local unwritten = game.boss._widget_groups[1].healthbars_indicators.content

		-- Group 1's widget as UIWidget.init leaves it before any write: no active flag, and the engine's
		-- placeholder material in every icon.
		unwritten.healthbars_indicator_active = nil

		for slot = 1, 16 do
			unwritten["boss_status_icon_" .. slot] = "content/ui/materials/base/ui_default_base"
		end

		-- The first boss's name as Healthbars measured it for a top bar (HealthbarsCore.lua).
		game.boss._active_targets_array[1].healthbars_name_width = 137

		local dump = game.exec({ op = "boss_dump" })
		local own = dump.own

		t.eq(dump.tracked, "own")
		t.eq(dump.spectator, nil)
		t.eq(own.targets, 3)
		t.eq(own.max_bars, 6)
		t.same(own.bars[1], { group = 2, unit = "boss_1", breed = "breed_1", encounter_id = 1, alive = true, indicators = 1,
			name_width = 137 })
		t.eq(own.bars[2].name_width, nil, "a name not measured")
		t.eq(own.bars[3].group, 4)
		t.same(own.groups[4].widgets, { "health", "toughness" })
		t.eq(own.groups[4].indicators, nil, "an on-demand group without an indicator widget")

		local indicators = own.groups[2].indicators

		t.eq(indicators.name, "healthbars_indicators_2")
		t.eq(indicators.visible, true)
		t.eq(indicators.active, true)
		t.eq(indicators.slot_count, 16)
		t.same(indicators.offset, { 0, 0, 0 })
		-- The icon's box size and the text's font size pass through; nil without them.
		t.same(indicators.placed, {
			{ slot = 1, icon = "icon_bleed", text = "1", x = -307.5, y = -61, font = 14 },
			{ slot = 9, icon = "icon_brittleness", text = "5", x = -307.5, y = -32, size = 22.5 },
		})
		t.eq(game.boss._widget_groups[2].healthbars_indicators.content.healthbars_indicator_active, before)
		t.eq(game.boss._widget_groups[2].healthbars_indicators.visible, true)
		t.eq(own.groups[1].indicators.active, nil)
		t.same(own.groups[1].indicators.placed, {}, "a widget never written places nothing")
		t.eq(own.groups[2].parked, nil, "a widget in its group")

		-- A widget Healthbars parked out of its group while it shows nothing (Healthbars.lua,
		-- parked_boss_indicators): listed as parked.
		local group3 = game.boss._widget_groups[3]
		local widget3 = group3.healthbars_indicators

		group3.healthbars_indicators = nil
		widget3.visible = false
		game.healthbars._boss_parked_indicators = setmetatable({ [group3] = widget3 }, { __mode = "k" })

		local parked = game.exec({ op = "boss_dump" }).own

		t.eq(parked.groups[3].parked, true)
		t.eq(parked.groups[3].indicators.name, "healthbars_indicators_3")
		t.eq(parked.groups[3].indicators.visible, false)
		t.eq(parked.groups[2].parked, nil)
		t.eq(parked.groups[4].parked, nil)
		t.eq(parked.groups[4].indicators, nil)
	end },

	{ "boss_names: the drawn names' sizes in the name style's font and options, in the node's box", function(t)
		local game = new_game(t, { boss = true })
		local calls = {}
		local modules = {
			["scripts/managers/ui/ui_renderer"] = {
				-- ui_renderer.lua:1118-1149: the width, the height and the extents' min, a vector (the third
				-- of the four values).
				text_size = function(renderer, text, font_type, font_size, box, options)
					local width = #text * font_size * 0.5

					calls[#calls + 1] = { renderer = renderer, box = box, options = options }

					return width, font_size, { box and (box[1] - width) * 0.5 or 0, -font_size * 0.5, 0 }
				end,
			},
			["scripts/managers/ui/ui_fonts"] = {
				-- ui_fonts.lua:55-63, into the destination given.
				get_font_options_by_style = function(style, destination)
					destination.horizontal_alignment = style.text_horizontal_alignment

					return destination
				end,
			},
		}

		game.globals.require = function(path)
			return modules[path] or require(path)
		end
		game.globals.Vector3 = {
			to_elements = function(v)
				return v[1], v[2], v[3]
			end,
		}

		t.ok(game.exec({ op = "boss_names" }).error, "no renderer before an install and a frame")
		game.exec({ op = "install" })
		game.frame()

		local reply = game.exec({ op = "boss_names" })
		local names = reply.names

		t.eq(reply.renderer_scale, 1)
		t.eq(#names, 3)
		t.eq(names[1].text, " Plague Ogryn", "the drawn string, with vanilla's leading space")
		t.eq(names[1].width, #" Plague Ogryn" * 22 * 0.5)
		t.eq(names[1].min_x, (640 - names[1].width) * 0.5, "where the drawn text starts in its box")
		t.eq(names[1].font_type, "machine_medium")
		t.same(names[1].box, { 640, 8 })
		t.same(names[1].offset, { 0, -48 })
		t.eq(names[3].font_size, 16)
		t.same(names[3].box, { 228, 6 })
		t.eq(names[3].height, 16)
		t.eq(calls[1].renderer, game.ui_renderer, "the renderer the update was given")
		t.eq(calls[1].options.horizontal_alignment, "center")
		t.eq(game.boss._widget_groups[2].health.content.text, " Plague Ogryn", "reads only")

		-- A text_size that gives no min (only the width and the height): no min_x, and no error.
		local renderer_module = modules["scripts/managers/ui/ui_renderer"]
		local text_size = renderer_module.text_size

		renderer_module.text_size = function(...)
			local width, height = text_size(...)

			return width, height
		end

		local plain = game.exec({ op = "boss_names" }).names[1]

		renderer_module.text_size = text_size
		t.eq(plain.width, names[1].width)
		t.eq(plain.min_x, nil)
		t.eq(plain.error, nil)
		game.exec({ op = "remove" })
		t.ok(game.exec({ op = "boss_names" }).error, "remove forgets the renderer")
	end },

	{ "boss_grudge adds the first base grudge marks in use through the boss's buff extension, once each", function(t)
		local game = new_game(t, { boss = true })
		local added = {}
		local buff_extension = {
			add_internally_controlled_buff = function(_, name, t_)
				added[#added + 1] = { name = name, t = t_ }
			end,
			has_buff_using_buff_template = function(_, name)
				for i = 1, #added do
					if added[i].name == name then
						return true
					end
				end

				return false
			end,
		}
		local modules = {
			["scripts/settings/boss/grudge_marks/base_grudge_marks_templates"] = {
				{ buff_name = "mark_a", set = "default" },
				{ buff_name = "mark_b", set = "not_in_use" },
				{ buff_name = "mark_c", set = "default" },
				{ buff_name = "mark_d", set = "default" },
				{ buff_name = "mark_e", set = "default" },
			},
			-- mark_d has no buff template.
			["scripts/settings/buff/buff_templates"] = { mark_a = {}, mark_b = {}, mark_c = {}, mark_e = {} },
		}
		local G = game.globals

		G.require = function(path)
			return modules[path] or require(path)
		end
		G.ScriptUnit = {
			has_extension = function(unit, system)
				return unit == "boss_2" and system == "buff_system" and buff_extension or nil
			end,
		}
		G.Managers.time = {
			time = function(_, name)
				return name == "gameplay" and 12 or nil
			end,
		}

		local reply = game.exec({ op = "boss_grudge", bar = 2, count = 2 })

		t.same(reply, { bar = 2, marks = { "mark_a", "mark_c" }, added = { "mark_a", "mark_c" } })
		t.same(added[1], { name = "mark_a", t = 12 })

		reply = game.exec({ op = "boss_grudge", bar = 2, count = 5 })
		t.same(reply.marks, { "mark_a", "mark_c", "mark_e" }, "at most 3")
		t.same(reply.added, { "mark_e" }, "the boss had the first two")
		t.eq(#added, 3)
		t.ok(game.exec({ op = "boss_grudge", bar = 4 }).error, "no fourth bar")
		t.ok(game.exec({ op = "boss_grudge", bar = 1 }).error, "a boss without a buff extension")
		t.eq(#added, 3)
	end },

	{ "boss_dump: each top-line group's name and marks, bars 3 to 6's push and the element's move, from Healthbars' record", function(t)
		local game = new_game(t, { boss = true })
		local healthbars, groups = game.healthbars, game.boss._widget_groups
		local G = game.globals

		-- Group 2 in the layout with the name below the bar (8i): the name at 8, its first label moved 23
		-- (the y Healthbars wrote recorded), its second label not moved and empty.
		local left = groups[2].health

		left.style.text.offset[2] = 8
		left.content.healthbars_marks_under = true
		left.content.grudge_mark_1, left.content.grudge_mark_2 = "Mark A", ""
		left.style.grudge_mark_1 = { offset = { 0, 34, 3 }, healthbars_dy = 23, healthbars_y = 34 }
		left.style.grudge_mark_2 = { offset = { 0, 50.5, 3 } }

		-- Group 3 with Literal Blight Marks' first line: its label and its icon moved 30, and the lines'
		-- bottom the mover recorded; its name where vanilla puts it.
		local right = groups[3].health

		right.content.grudge_mark_1, right.content.lbm_icon_1_on = "Mark B", true
		right.content.healthbars_marks_bottom = 53.8
		right.style.grudge_mark_1 = { offset = { 0, 41, 3 }, size = { 120, 29.6 }, healthbars_dy = 30, healthbars_y = 41 }
		right.style.lbm_icon_1 = { offset = { -40, 41, 3 }, size = { 25.6, 25.6 }, healthbars_dy = 30, healthbars_y = 41 }

		-- Bars 3 to 6's push (8h), in Healthbars' persistent table of pushed groups: group 4 by 32.
		local tables = { boss_pushed_groups = setmetatable({ [groups[4]] = 32 }, { __mode = "k" }) }
		local asked = {}

		function healthbars:persistent_table(name)
			asked[#asked + 1] = name

			return tables[name]
		end

		-- The move's record of the HUD's element (Healthbars.lua, boss_push_record), mid-ease below a shown
		-- compass, and Healthbars' occupant reader, which gives the compass's bottom while it shows.
		local compass = { __class_name = "HudElementPlayerCompass", _show_compass = true }
		local record = { version = 1, applied = 40, target = 58, from = 0, ease = 0.1, fall = 0, blocked = false,
			top_rel = -73.5, under = true, center = 101, compass = compass, progress = { _is_active = false },
			banner = false, visible = { HudElementBossHealth = true, HudElementPlayerCompass = true } }
		local reads = {}

		healthbars._boss_push_records = setmetatable({ [game.boss] = record }, { __mode = "k" })
		healthbars._boss_occupant_bottom = function(r, render_settings)
			reads[#reads + 1] = { record = r, scale = render_settings and render_settings.scale }

			return r.compass and r.compass._show_compass and 81 or 0
		end

		-- The HUD scale the harness passes the reader: Hud.hud_scale() (scripts/utilities/ui/hud.lua:5-13).
		local modules = { ["scripts/utilities/ui/hud"] = { hud_scale = function()
			return 0.75
		end } }

		G.require = function(path)
			return modules[path] or require(path)
		end

		local own = game.exec({ op = "boss_dump" }).own

		t.same(own.push, {
			recorded = true,
			applied = 40,
			target = 58,
			blocked = false,
			top_rel = -73.5,
			under = true,
			occupants = { compass = { show = true, visible = true }, progress = { active = false }, banner = false },
			bottom = 81,
			render_scale = 0.75,
		})
		t.eq(#reads, 1)
		t.eq(reads[1].record, record, "the reader gets the element's record")
		t.eq(reads[1].scale, 0.75, "at the HUD scale")

		local top_left, top_right, single, bar3 = own.groups[2], own.groups[3], own.groups[1], own.groups[4]

		t.eq(top_left.node, "health_bar")
		t.eq(top_left.name_y, 8)
		t.eq(top_left.under, true)
		t.same(top_left.marks, {
			{ id = "grudge_mark_1", y = 34, dy = 23, written = 34, text = "Mark A" },
			{ id = "grudge_mark_2", y = 50.5, text = "" },
		})
		t.eq(top_left.marks_bottom, nil)
		t.eq(top_left.push, nil, "a top-line group has no 8h push")
		t.eq(top_right.name_y, -48)
		t.eq(top_right.under, nil)
		t.same(top_right.marks, {
			{ id = "grudge_mark_1", y = 41, dy = 30, written = 41, text = "Mark B" },
			{ id = "lbm_icon_1", y = 41, dy = 30, written = 41, shown = true },
		})
		t.eq(top_right.marks_bottom, 53.8)
		t.eq(single.name_y, -48, "group 1, the single bar, is on the top line too")
		t.same(single.marks, {})
		t.eq(bar3.node, "extra_anchor_center")
		t.eq(bar3.push, 32)
		t.eq(bar3.name_y, nil, "bars 3 to 6 have no top-line fields")
		t.eq(bar3.marks, nil)
		t.same(asked, { "boss_pushed_groups" })

		-- Reads only.
		t.eq(left.style.text.offset[2], 8)
		t.eq(left.style.grudge_mark_1.offset[2], 34)
		t.eq(right.style.lbm_icon_1.healthbars_dy, 30)
		t.eq(record.applied, 40)
		t.eq(compass._show_compass, true)

		-- A group without a push recorded: 0.
		tables.boss_pushed_groups[groups[4]] = nil
		t.eq(game.exec({ op = "boss_dump" }).own.groups[4].push, 0)

		-- The compass hidden; the occupant gone from the record (collected: its references are weak).
		compass._show_compass = false
		record.visible.HudElementPlayerCompass = false

		local hidden = game.exec({ op = "boss_dump" }).own.push

		t.same(hidden.occupants.compass, { show = false, visible = false })
		t.eq(hidden.bottom, 0)
		record.compass = nil
		t.eq(game.exec({ op = "boss_dump" }).own.push.occupants.compass, false)

		-- A reader that throws: no bottom, the error instead; the rest is there.
		healthbars._boss_occupant_bottom = function()
			error("reader failed")
		end

		local failed = game.exec({ op = "boss_dump" }).own.push

		t.eq(failed.bottom, nil)
		t.ok(tostring(failed.bottom_error):find("reader failed", 1, true), "the reader's error")
		t.eq(failed.applied, 40)

		-- No reader and no HUD scale: the record without B.
		healthbars._boss_occupant_bottom = nil
		modules["scripts/utilities/ui/hud"] = nil

		local plain = game.exec({ op = "boss_dump" }).own.push

		t.eq(plain.bottom, nil)
		t.eq(plain.bottom_error, nil)
		t.eq(plain.render_scale, nil)
		t.eq(plain.target, 58)

		-- An element without a record yet (it has not updated since Healthbars loaded).
		healthbars._boss_push_records[game.boss] = nil
		t.same(game.exec({ op = "boss_dump" }).own.push, { recorded = false })
	end },

	{ "boss_dump with a Healthbars before the move's records: no record, no 8h push read, names and marks described", function(t)
		local game = new_game(t, { boss = true })
		local asked = 0

		-- A DMF mod object has persistent_table; the harness must not make a table in an older Healthbars.
		function game.healthbars:persistent_table()
			asked = asked + 1

			return {}
		end

		local own = game.exec({ op = "boss_dump" }).own

		t.eq(own.push, nil, "no record")
		t.eq(asked, 0, "no persistent table asked for")
		t.eq(own.groups[4].push, nil)
		t.eq(own.groups[4].node, "extra_anchor_center")
		t.eq(own.groups[2].name_y, -48)
		t.eq(own.groups[2].under, nil)
		t.same(own.groups[2].marks, {})
		t.eq(own.groups[2].marks_bottom, nil)
		-- What boss_dump gave before stays as it was.
		t.eq(own.groups[2].indicators.name, "healthbars_indicators_2")
		t.eq(own.targets, 3)
	end },

	{ "progress_bar opens the HUD's objective progress bar with a stand-in objective, one at a time, and closes it", function(t)
		local game = new_game(t, { boss = true })

		t.eq(game.exec({ op = "progress_bar", open = true }).error, "no objective progress bar HUD element")
		t.eq(game.persistent.healthbars_bench.state.progress_bar, nil)

		local progress = new_progress_element()

		game.progress = progress

		local reply = game.exec({ op = "progress_bar", open = true })

		t.same(reply, { progress_bar = "open", progress = 0.5, active = true })

		local objectives = shown_objectives(progress)

		t.eq(#objectives, 1)
		t.eq(game.exec({ op = "status" }).boss.progress_bar_open, true)

		-- The element's update calls the stand-in as it calls a mission objective.
		progress:update()
		t.same(progress.shown[objectives[1]], { title = "Healthbars bench", progression = 0.5, ui_state = "default" })

		-- A second open is refused while the first is shown.
		t.ok(game.exec({ op = "progress_bar", open = true }).error, "a second stand-in")
		t.eq(#shown_objectives(progress), 1)

		t.same(game.exec({ op = "progress_bar", open = false }), { progress_bar = "closed", active = false })
		t.eq(#shown_objectives(progress), 0)
		t.eq(progress._is_active, false)
		t.eq(game.exec({ op = "status" }).boss.progress_bar_open, false)
		t.same(game.exec({ op = "progress_bar", open = false }), { progress_bar = "none open", active = false })

		-- Open again, at a given progress (clamped to 0-1).
		t.eq(game.exec({ op = "progress_bar", open = true, progress = 0.25 }).progress, 0.25)
		game.exec({ op = "progress_bar", open = false })
		t.eq(game.exec({ op = "progress_bar", open = true, progress = 3 }).progress, 1)
		progress:update()
		t.eq(progress.shown[shown_objectives(progress)[1]].progression, 1)

		-- remove (the harness's unload) closes it, and says so.
		local report = game.exec({ op = "remove" })
		local closed = false

		for i = 1, #report do
			closed = closed or report[i] == "progress bar stand-in: closed"
		end

		t.ok(closed, "remove reports the stand-in closed")
		t.eq(#shown_objectives(progress), 0)
		t.eq(progress._is_active, false)

		-- Nothing open: remove reports nothing about it.
		report = game.exec({ op = "remove" })

		for i = 1, #report do
			t.ok(not report[i]:find("progress bar", 1, true), "nothing to close: " .. report[i])
		end
	end },

	{ "progress_bar: a stand-in left in a destroyed element dies with it, and a new HUD's element can show one", function(t)
		local game = new_game(t, { boss = true })

		game.progress = new_progress_element()
		t.eq(game.exec({ op = "progress_bar", open = true }).progress_bar, "open")

		-- A new HUD: the old element is destroyed with the stand-in in it. The next open goes to the new
		-- element, and nothing is called on the old one.
		local old = game.progress

		game.progress = new_progress_element()
		old.event_objective_progress_bar_close = function()
			error("called on a destroyed element")
		end
		t.eq(game.exec({ op = "progress_bar", open = true }).progress_bar, "open")
		t.eq(#shown_objectives(game.progress), 1)
		t.eq(#shown_objectives(old), 1, "the old element is left as it was")
		t.eq(game.exec({ op = "progress_bar", open = false }).progress_bar, "closed")
		t.eq(#shown_objectives(game.progress), 0)

		-- Open in an element that the HUD then drops: close leaves it alone and forgets the stand-in.
		game.exec({ op = "progress_bar", open = true })
		old = game.progress
		game.progress = new_progress_element()
		old.event_objective_progress_bar_close = function()
			error("called on a destroyed element")
		end
		t.eq(game.exec({ op = "progress_bar", open = false }).progress_bar, "gone with its element")
		t.eq(game.exec({ op = "status" }).boss.progress_bar_open, false)

		-- The harness holds the element and the stand-in weakly: once the destroyed element is collected,
		-- nothing is open any more.
		game.exec({ op = "progress_bar", open = true })
		game.progress = nil
		old = nil

		local state = game.persistent.healthbars_bench.state

		t.ok(state.progress_bar.objective ~= nil, "open before the collection")
		collectgarbage("collect")
		collectgarbage("collect")
		t.eq(state.progress_bar.objective, nil, "the stand-in died with its element")
		t.eq(state.progress_bar.element, nil)
		t.eq(game.exec({ op = "status" }).boss.progress_bar_open, false)
		t.same(game.exec({ op = "progress_bar", open = false }), { progress_bar = "none open" })
	end },
	{ "Path R's text counters: read after its timed draw in each recorded frame and no other, summarized per block", function(t)
		local game = new_game(t, { path_r = true })
		local runtime = game.runtime
		local reads = 0

		-- texts_drawn is the square of the frame's number, so the series shows which frames were read
		-- and its median and mean differ, and its reads are counted. The other counters, in the
		-- runtime's own fields, follow the frame's number too, each with its own min, median, max
		-- and mean, one of them falling. The draw costs (frame % 3) µs more, so Path R's time per
		-- frame has a median apart from its mean.
		game.on_r_draw = function(r)
			local frame = game.frames

			game.texts_value = frame * frame
			game.now = game.now + 0.001 * (frame % 3)
			rawset(r, "n_dps", frame % 4)
			rawset(r, "n_nc_view", (10 - frame) * (10 - frame))
			rawset(r, "records", { n_numc = frame * frame % 7, num_pool = { n_live = 3 * frame % 11 } })
		end
		setmetatable(runtime, {
			__index = function(_, key)
				if key == "n_texts" then
					reads = reads + 1

					return game.texts_value
				end
			end,
		})
		game.exec({ op = "install" })
		game.exec({
			op = "start",
			pattern = { "vis", "off" },
			conditions = { vis = { renderer = "r", visible = true }, off = { enabled = false } },
			frames = 5,
			drop = 2,
		})

		for _ = 1, 30 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local vis, off = results.blocks[1], results.blocks[2]

		t.eq(results.run.done, true)
		-- Frame 1 queues the vis block's condition, frame 2 applies it, frames 2 and 3 are dropped and
		-- frames 4 to 8 recorded; the off block has no Path R element.
		t.eq(reads, 5, "read in the recorded frames only")
		t.same(game.exec({ op = "raw", block = 1 }).series.r_texts, { 16, 25, 36, 49, 64 })
		-- Frames 4 to 8: numbers_live 1, 4, 7, 10, 2; numbered_candidates 2, 4, 1, 0, 1; numbered_in_view
		-- 36, 25, 16, 9, 4; dps_reports 0, 1, 2, 3, 0.
		t.same(vis.r_text_counters, {
			texts_drawn = { min = 16, median = 36, max = 64, mean = 38 },
			numbers_live = { min = 1, median = 4, max = 10 },
			numbered_candidates = { min = 0, median = 1, max = 4 },
			numbered_in_view = { min = 4, median = 16, max = 36 },
			dps_reports = { min = 0, median = 1, max = 3 },
		})
		-- Path R's 4 µs update and 3 µs draw (4 bars), plus 1, 2, 0, 1 and 2 µs: 8, 9, 7, 8 and 9 µs a
		-- frame, median 8 over the median of 36 texts; the time per bar from the means, 8.2 over 4.
		t.near(vis.stats.r_us.median, 8, 1e-6)
		t.near(vis.stats.r_us.mean, 8.2, 1e-6)
		t.near(vis.r_us_per_text, 8 / 36, 1e-6)
		t.near(vis.r_us_per_drawn_bar, 8.2 / 4, 1e-6)
		t.eq(results.conditions.vis.r_texts_mean, 38)
		t.eq(off.r_text_counters.texts_drawn.max, 0)
		t.eq(off.r_us_per_text, nil)
		t.eq(results.conditions.off.r_texts_mean, 0)

		-- The read allocates nothing.
		local state = game.persistent.healthbars_bench.state
		local run = state.run

		state.run = { phase = "record", done = false }
		collectgarbage("stop")

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			state.impl.sample_r_texts(runtime)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		state.run = run
		t.eq(after - before, 0, "no allocation")
		t.eq(reads, 1005)
		game.exec({ op = "remove" })

		-- A Path R without the counters (R1) records zeros; a Healthbars without Path R has none.
		local plain = new_game(t, { path_r = true })

		plain.exec({ op = "install" })
		plain.exec({ op = "start", pattern = { "vis" }, conditions = { vis = { renderer = "r", visible = true } },
			frames = 5, drop = 2 })

		for _ = 1, 20 do
			plain.frame()
		end

		local block = plain.exec({ op = "results" }).blocks[1]

		t.eq(block.r_text_counters.texts_drawn.max, 0)
		t.eq(block.r_text_counters.numbers_live.max, 0)
		t.eq(block.r_us_per_text, nil)
		plain.exec({ op = "remove" })

		local without = new_game(t)

		without.exec({ op = "install" })
		without.exec({ op = "start", pattern = { "on" }, conditions = { on = {} }, frames = 5, drop = 2 })

		for _ = 1, 20 do
			without.frame()
		end

		t.eq(without.exec({ op = "results" }).blocks[1].r_text_counters, nil)
		without.exec({ op = "remove" })
	end },

	{ "numbers: refused outside the Psykhanium, as a client, without the harness's own minions, and with an older harness's swaps", function(t)
		local conditions = { num = { renderer = "r", visible = true, numbers = true } }

		local function start(options, units)
			local game = new_game(t, { path_r = true })

			add_psykhanium(game, options)

			if units then
				game.persistent.healthbars_bench.state.units = units
			end

			game.exec({ op = "install" })

			return game, game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 5, drop = 1 })
		end

		local function refused(reply, text)
			t.ok(reply.error and reply.error:find(text, 1, true), tostring(reply.error))
		end

		local game, reply = start({ mode = "coop_complete_objective" })

		refused(reply, "condition num: numbers: only in the Psykhanium (game mode coop_complete_objective)")
		game, reply = start({ server = false })
		refused(reply, "numbers: only as host")
		-- Live minions that the harness did not spawn; the player's unit in its list.
		game, reply = start({ units = {}, strangers = { "s1", "s2" } })
		refused(reply, "numbers: no live enemy the harness spawned")
		game, reply = start({ units = {}, strangers = { "s1" } }, { "player" })
		refused(reply, "numbers: no live enemy the harness spawned")

		for _ = 1, 10 do
			game.frame()
		end

		t.eq(#game.hits, 0)

		-- Allowed at the start, out of the Psykhanium when the block's condition is applied: the run
		-- ends with the refusal and nothing is hit.
		game, reply = start({})
		t.eq(reply.started, 1)
		game.globals.Managers.state.game_mode = {
			game_mode_name = function()
				return "hub"
			end,
		}

		for _ = 1, 10 do
			game.frame()
		end

		local results = game.exec({ op = "results" })

		t.eq(results.run.done, true)
		t.eq(results.run.error, "applying block 1: numbers: only in the Psykhanium (game mode hub)")
		t.eq(#game.hits, 0)
		t.eq(game.exec({ op = "status" }).numbers.on, false)
		game.exec({ op = "remove" })

		-- A later block that fails to apply ends the run, and the hits with it.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, {})
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "m", "r" },
			conditions = { m = { numbers = true }, r = { renderer = "r", numbers = true } }, frames = 50, drop = 1 })

		for _ = 1, 20 do
			game.frame()
		end

		t.ok(#game.hits > 0, "hits in the first block")
		game.healthbars.dev_set_renderer = nil

		for _ = 1, 100 do
			game.frame()
		end

		local count = #game.hits

		results = game.exec({ op = "results" })
		refused({ error = results.run.error }, "applying block 2:")
		refused({ error = results.run.error }, "this Healthbars has no dev_set_renderer")

		for _ = 1, 200 do
			game.frame()
		end

		t.eq(#game.hits, count)
		t.eq(game.exec({ op = "status" }).numbers.on, false)
		game.exec({ op = "remove" })

		-- Swaps an older harness installed (1: before R2; 2: hits that raise the character's procs):
		-- refused until remove and install.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, {})
		game.exec({ op = "install" })

		for version = 1, 2 do
			game.persistent.healthbars_bench.state.swaps[1].version = version
			refused(game.exec({ op = "start", pattern = { "num" }, conditions = conditions }), "an older harness's")
		end

		game.exec({ op = "remove" })
		game.exec({ op = "install" })
		t.eq(game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 5, drop = 1 }).started, 1)
		game.exec({ op = "remove" })
	end },

	{ "numbers: the harness's minions in turn, each every 2.5 s, one hit a frame at most, both renderers, outside the timed sections", function(t)
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { strangers = { "s1" } })
		-- The player's unit in the harness's list is never a target, nor the stranger s1.
		game.persistent.healthbars_bench.state.units = { "u1", "u2", "player", "u3", "u4" }
		-- Each attack report costs 50 µs on the fake clock, inside the atk timing wrapper.
		game.attack_ms = 0.05
		game.exec({ op = "install" })

		local started = game.exec({
			op = "start",
			pattern = { "r", "m" },
			conditions = {
				r = { renderer = "r", visible = true, numbers = true },
				m = { renderer = "markers", visible = true, numbers = true },
			},
			frames = 400,
			drop = 10,
		})

		t.eq(started.started, 2)

		-- Without the collector, the KB inside the hits is what they allocated.
		collectgarbage("stop")

		for _ = 1, 900 do
			game.frame()
		end

		collectgarbage("restart")

		local results = game.exec({ op = "results" })
		local hits = game.hits

		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.ok(#hits >= 20, "hits: " .. #hits)

		-- u1 to u4 in turn across both blocks, 2.5 / 4 s apart (a frame is 0.016 s), so each every
		-- 2.5 s; never during the HUD's walk; the knocked-down tick's call with the player as attacker,
		-- every proc event of the attacker passed as triggered.
		local order = { "u1", "u2", "u3", "u4" }

		for i = 1, #hits do
			local hit = hits[i]

			t.eq(hit.unit, order[(i - 1) % 4 + 1], "hit " .. i)
			t.eq(hit.walking, false, "outside the HUD's walk")
			t.eq(hit.profile, game.profiles.knocked_down_tick)
			t.same(hit.args, {
				target_index = 1,
				target_number = 1,
				power_level = 100,
				hit_zone_name = "torso",
				attacking_unit = "player",
				attack_type = "melee",
				is_critical_strike = false,
				instakill = false,
				triggered_proc_events = {
					on_hit = true,
					on_damage_dealt = true,
					on_kill = true,
					on_bleed_on_activated_hit_trait_hit = true,
				},
			})

			if i > 1 then
				local gap = (hit.frame - hits[i - 1].frame) * 0.016

				t.ok(math.abs(gap - 0.625) <= 0.016 + 1e-9, "gap " .. gap)
			end

			if i > 4 then
				local period = (hit.frame - hits[i - 4].frame) * 0.016

				t.ok(math.abs(period - 2.5) <= 0.016 + 1e-9, "period " .. period)
			end
		end

		-- Each block: 6.4 s recorded, 10 or 11 hits; their attack reports went through the atk timing
		-- wrapper, which kept none of their time, and counted in ring in the same frames.
		for b = 1, 2 do
			local block = results.blocks[b]
			local numbers = block.numbers

			t.ok(numbers.hits == 10 or numbers.hits == 11, "hits " .. numbers.hits)
			t.near(numbers.hits_per_s, numbers.hits / 6.4, 1e-6)
			t.eq(numbers.late, 0)
			t.eq(numbers.skipped_guard + numbers.skipped_gone + numbers.skipped_aware, 0)
			t.ok(numbers.kb > 0, "KB " .. numbers.kb)
			t.ok(numbers.kb_per_hit > 0, "KB per hit")
			t.near(numbers.kb_per_hit, numbers.kb / numbers.hits, 1e-9)
			t.eq(block.stats.atk.max, 0)
			t.near(block.stats.ring.mean * 400, numbers.hits, 1e-9)
		end

		t.ok(game.attack_calls >= #hits, "the reports went through the wrapper")
		t.eq(results.blocks[1].stats.r_drawn.min, 4, "Path R drew the bars in the first block")
		t.eq(results.blocks[2].markers_at_end, 4, "the world markers in the second")
		t.eq(game.health.s1.cur, 1000)
		t.eq(game.health.player.cur, 150)

		-- The run's final condition turned it off.
		local count = #hits

		for _ = 1, 100 do
			game.frame()
		end

		t.eq(#game.hits, count)
		t.eq(game.exec({ op = "status" }).numbers.on, false)

		-- A frame without a hit due allocates nothing; remove turns the condition off.
		game.exec({ op = "start", pattern = { "r" }, conditions = { r = { renderer = "r", visible = true, numbers = true } },
			frames = 400, drop = 10 })

		for _ = 1, 50 do
			game.frame()
		end

		local state = game.persistent.healthbars_bench.state
		local nb = state.numbers

		t.eq(nb.on, true)
		t.ok(#game.hits > count, "hit again")
		count = #game.hits

		local due = nb.next_t

		collectgarbage("stop")

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			state.impl.frame_start(due - 0.001)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "no allocation")
		t.eq(#game.hits, count)

		-- A 5 s hitch: one hit, no burst of the turns it missed, counted as late; the next turn an
		-- interval later.
		local late, hitch = nb.late, due + 5

		state.impl.frame_start(hitch)
		t.eq(#game.hits, count + 1)
		state.impl.frame_start(hitch + 0.001)
		state.impl.frame_start(hitch + 0.002)
		t.eq(#game.hits, count + 1, "no burst")
		t.eq(nb.late, late + 1)
		t.near(nb.next_t, hitch + 0.625, 1e-9)

		local report = game.exec({ op = "remove" })
		local off = false

		for i = 1, #report do
			off = off or report[i] == "numbers: off"
		end

		t.ok(off, "remove reports it")
		t.eq(nb.on, false)
		t.eq(nb.targets, false)
	end },

	{ "numbers: never below half an enemy's health; a turn that could go below is skipped, a pass of them stops the run", function(t)
		local game = new_game(t, { path_r = true })

		-- 100 health and hits of 10: the first may take 10 % (the bound before a hit was measured),
		-- the next ones twice the largest so far, 20, so each enemy is hit down to 60.
		add_psykhanium(game, { units = { "u1", "u2" }, health = 100 })
		game.damage = 10
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "num", "num" },
			conditions = { num = { renderer = "r", visible = true, numbers = true } }, frames = 1000, drop = 1 })

		for _ = 1, 800 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local numbers = game.exec({ op = "status" }).numbers

		t.eq(#game.hits, 8)
		t.eq(game.health.u1.cur, 60)
		t.eq(game.health.u2.cur, 60)
		t.ok(game.lowest >= 0.5, "lowest share " .. game.lowest)
		t.eq(results.run.done, true)
		t.eq(results.run.error, "numbers: every enemy was skipped in turn (skips so far: 2 at the 50 % floor, 0 gone, " ..
			"0 not passive, 0 hurt by something else): despawn and spawn new ones; stopped")
		t.eq(#results.blocks, 0, "the block that was recording is dropped")
		t.eq(numbers.on, false)
		t.eq(numbers.stopped, results.run.error)
		t.eq(numbers.hits, 8)
		t.eq(numbers.skipped_guard, 2)
		t.eq(numbers.max_hit, 10)
		t.eq(numbers.live_units, 2)
		t.eq(numbers.max_health, 100)
		t.near(numbers.lowest_health_share, 0.6, 1e-9)
		-- The run's final condition at the next frame: Healthbars on, the knobs off.
		t.eq(game.runtime.dev.force_visible, false)
		t.eq(game.healthbars.enabled, true)
		game.exec({ op = "remove" })
	end },

	{ "numbers: a hit beyond the guard's bound stops the run; an enemy hurt by something else or aware is skipped", function(t)
		local conditions = { num = { renderer = "r", visible = true, numbers = true } }

		local function run(options, damage)
			local game = new_game(t, { path_r = true })

			add_psykhanium(game, options)
			game.damage = damage
			game.exec({ op = "install" })
			game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 1000, drop = 1 })

			return game
		end

		-- 15 of 100 health where the first hit may take 10: stopped after that hit.
		local game = run({ units = { "u1", "u2" }, health = 100 }, 15)

		for _ = 1, 300 do
			game.frame()
		end

		t.eq(#game.hits, 1)
		t.eq(game.health.u1.cur, 85)
		t.eq(game.exec({ op = "results" }).run.error, "numbers: a hit took 15.0 health, more than the 10.0 the guard " ..
			"allowed (the character's damage buffs?); stopped")
		t.eq(game.exec({ op = "status" }).numbers.on, false)

		-- The bound starts again whenever the condition goes on: after hits of 10, a character that
		-- hits 25 on fresh enemies keeps hitting, instead of being stopped at its first hit.
		game = run({ units = { "u1", "u2" } }, 10)

		for _ = 1, 200 do
			game.frame()
		end

		t.eq(game.exec({ op = "status" }).numbers.max_hit, 10)
		game.exec({ op = "remove" })
		game.damage = 25
		game.health.u1.cur, game.health.u2.cur = 1000, 1000
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 1000, drop = 1 })

		local before = #game.hits

		for _ = 1, 400 do
			game.frame()
		end

		t.ok(#game.hits - before >= 5, "hits of 25: " .. #game.hits - before)
		t.eq(game.exec({ op = "results" }).run.error, nil)
		t.eq(game.exec({ op = "status" }).numbers.max_hit, 25)
		game.exec({ op = "remove" })

		-- 3 health gone from u1 between two of its hits (the tester's hit): u1 leaves the rotation
		-- and its turns stay empty, the others are still hit; once they are hurt too, a pass of empty
		-- turns stops the run.
		game = run({ units = { "u1", "u2", "u3" } }, 14)

		for _ = 1, 300 do
			if #game.hits == 3 then
				break
			end

			game.frame()
		end

		game.health.u1.cur = game.health.u1.cur - 3

		for _ = 1, 500 do
			game.frame()
		end

		local count = #game.hits

		t.ok(count >= 7, "hits: " .. count)

		for i = 4, count do
			t.ok(game.hits[i].unit ~= "u1", "u1 is out of the rotation")
		end

		t.eq(game.exec({ op = "results" }).run.error, nil)
		t.ok(game.exec({ op = "status" }).numbers.skipped_foreign >= 2, "u1's turns")
		game.health.u2.cur = game.health.u2.cur - 1
		game.health.u3.cur = game.health.u3.cur - 1

		for _ = 1, 300 do
			game.frame()
		end

		t.eq(#game.hits, count)
		t.ok(game.health.u1.cur > 500 and game.health.u2.cur > 500 and game.health.u3.cur > 500)

		local error_text = game.exec({ op = "results" }).run.error

		t.ok(error_text and error_text:find("^numbers: every enemy was skipped in turn %(skips so far: 0 at the 50 %% " ..
			"floor, 0 gone, 0 not passive, %d+ hurt by something else%)"), tostring(error_text))

		-- u2's perception is on: its turns stay empty, and u1 is still hit every 2.5 s.
		game = run({ units = { "u1", "u2" }, aware = { "u2" } }, 14)

		for _ = 1, 700 do
			game.frame()
		end

		local hits = game.hits
		local skipped = game.exec({ op = "status" }).numbers.skipped_aware

		t.ok(#hits >= 4, "hits: " .. #hits)

		for i = 1, #hits do
			t.eq(hits[i].unit, "u1")

			if i > 1 then
				t.ok(math.abs((hits[i].frame - hits[i - 1].frame) * 0.016 - 2.5) <= 0.016 + 1e-9, "every 2.5 s")
			end
		end

		t.ok(skipped == #hits or skipped == #hits - 1, "skipped " .. skipped)
		t.eq(game.exec({ op = "results" }).run.error, nil)
		game.exec({ op = "remove" })
	end },

	{ "numbers: an error in Attack.execute stops the condition and the run and never leaves the frame", function(t)
		local game = new_game(t, { path_r = true })

		-- The first two hits land, the third raises.
		add_psykhanium(game, { fail_after = 2 })
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "num", "num" },
			conditions = { num = { renderer = "r", visible = true, numbers = true } }, frames = 1000, drop = 1 })

		for i = 1, 300 do
			local ok, err = pcall(game.frame)

			t.ok(ok, "frame " .. i .. ": " .. tostring(err))
		end

		local results = game.exec({ op = "results" })
		local numbers = game.exec({ op = "status" }).numbers
		local error_text = results.run.error

		t.eq(game.execute_calls, 3)
		t.eq(#game.hits, 2)
		t.eq(results.run.done, true)
		t.ok(error_text and error_text:find("numbers: Attack.execute failed:", 1, true) == 1 and
			error_text:find("boom", 1, true) ~= nil, tostring(error_text))
		t.eq(numbers.on, false)
		t.eq(numbers.stopped, error_text)

		-- No call after it, and the run's final condition: Healthbars on, the knobs off.
		for _ = 1, 200 do
			game.frame()
		end

		t.eq(game.execute_calls, 3)
		t.eq(game.healthbars.enabled, true)
		t.eq(game.runtime.dev.force_visible, false)
		game.exec({ op = "remove" })
	end },

	{ "numbers: a target that died leaves its turn empty and the others keep theirs; no live target or player stops it", function(t)
		local conditions = { num = { renderer = "r", visible = true, numbers = true } }
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { units = { "u1", "u2", "u3" } })
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 2000, drop = 1 })

		for _ = 1, 300 do
			if #game.hits == 3 then
				break
			end

			game.frame()
		end

		t.eq(#game.hits, 3)

		-- u2 dies: out of HEALTH_ALIVE, with its extensions still there, as a dead minion keeps them
		-- until its despawn.
		game.globals.HEALTH_ALIVE.u2 = nil

		for _ = 1, 700 do
			game.frame()
		end

		local hits = game.hits
		local last = {}

		t.ok(#hits >= 11, "hits: " .. #hits)

		for i = 4, #hits do
			local unit = hits[i].unit

			t.ok(unit ~= "u2", "u2 is not hit again")

			if last[unit] then
				t.ok(math.abs((hits[i].frame - last[unit]) * 0.016 - 2.5) <= 0.016 + 1e-9, unit .. " every 2.5 s")
			end

			last[unit] = hits[i].frame
		end

		t.ok(last.u1 and last.u3, "u1 and u3 still hit")
		t.eq(game.health.u2.cur, 986)

		local gone = game.exec({ op = "status" }).numbers.skipped_gone

		t.ok(gone >= 4, "skipped_gone " .. gone)
		t.eq(game.exec({ op = "results" }).run.error, nil)

		-- u1 and u3 die too: a pass of empty turns stops the run.
		local count = #hits

		game.globals.HEALTH_ALIVE.u1 = nil
		game.globals.HEALTH_ALIVE.u3 = nil

		for _ = 1, 300 do
			game.frame()
		end

		t.eq(#game.hits, count)

		local error_text = game.exec({ op = "results" }).run.error

		t.ok(error_text and error_text:find("^numbers: every enemy was skipped in turn %(skips so far: 0 at the 50 %% " ..
			"floor, %d+ gone, 0 not passive, 0 hurt by something else%)"), tostring(error_text))
		t.eq(game.exec({ op = "status" }).numbers.on, false)
		game.exec({ op = "remove" })

		-- No live local player unit when the block's condition is applied: the run ends, nothing is
		-- hit.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, {})
		game.exec({ op = "install" })
		t.eq(game.exec({ op = "start", pattern = { "num" }, conditions = conditions, frames = 50,
			drop = 1 }).started, 1)
		game.globals.ALIVE.player = nil

		for _ = 1, 100 do
			game.frame()
		end

		t.eq(game.exec({ op = "results" }).run.error, "applying block 1: numbers: no live local player unit")
		t.eq(game.execute_calls, 0)
		t.eq(game.exec({ op = "status" }).numbers.on, false)
		game.exec({ op = "remove" })
	end },

	{ "numbers: despawn and despawn_all stop it and the run with it; a run without it goes on", function(t)
		local text = "numbers: the harness's enemies were despawned; stopped"

		for _, op in ipairs({ "despawn", "despawn_all" }) do
			local game = new_game(t, { path_r = true })

			add_psykhanium(game, {})
			game.exec({ op = "install" })
			game.exec({ op = "start", pattern = { "num" },
				conditions = { num = { renderer = "r", visible = true, numbers = true } }, frames = 2000, drop = 1 })

			for _ = 1, 100 do
				game.frame()
			end

			t.ok(#game.hits > 0, op .. ": hits before")
			game.exec({ op = op })

			local numbers = game.exec({ op = "status" }).numbers

			t.eq(numbers.on, false, op)
			t.eq(numbers.stopped, text, op)
			t.eq(game.exec({ op = "results" }).run.error, text, op)

			local count = game.execute_calls

			for _ = 1, 300 do
				game.frame()
			end

			t.eq(game.execute_calls, count, op .. ": no hit after")
			t.eq(game.runtime.dev.force_visible, false, op .. ": the run's final condition")

			-- A run without the condition: the despawn leaves it running.
			add_psykhanium(game, {})
			game.exec({ op = "start", pattern = { "vis" }, conditions = { vis = { renderer = "r", visible = true } },
				frames = 2000, drop = 1 })

			for _ = 1, 10 do
				game.frame()
			end

			game.exec({ op = op })

			local results = game.exec({ op = "results" })

			t.ok(not results.run.done, op .. ": still running")
			t.eq(results.run.error, nil, op)
			t.eq(game.exec({ op = "status" }).numbers.stopped, text, op)
			game.exec({ op = "remove" })
		end
	end },

	{ "numbers: the hits pass as triggered every proc event the game's attack path raises for the attacker (game source)", function(t)
		t.need_game_source()

		local file = assert(io.open(t.Env.game_source() .. "scripts/utilities/attack/attack.lua", "rb"))
		local source = file:read("*a")

		file:close()

		-- The proc events raised on the attacker's buff extension, and those triggered_proc_events
		-- gates (scripts/utilities/attack/attack.lua:561-567, 600-767).
		local raised, gated = {}, {}

		for name in source:gmatch("attacker_owner_buff_extension_or_nil:add_proc_event%(proc_events%.([%w_]+)") do
			raised[name] = true
		end

		for name in source:gmatch("_already_procced%(triggered_proc_events_or_nil, proc_events%.([%w_]+)%)") do
			gated[name] = true
		end

		t.ok(raised.on_hit and raised.on_damage_dealt, "found the attacker's proc events")

		for name in pairs(raised) do
			t.ok(gated[name], name .. " is gated by triggered_proc_events")
		end

		local game = new_game(t, { path_r = true })

		add_psykhanium(game, {})
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "num" }, conditions = { num = { numbers = true } }, frames = 50,
			drop = 1 })

		for _ = 1, 10 do
			game.frame()
		end

		t.ok(#game.hits > 0, "a hit")
		t.same(game.hits[1].args.triggered_proc_events, raised)
		game.exec({ op = "remove" })
	end },
	{ "status: refused outside the Psykhanium, as a client, without the harness's own minions, for another load, two loads or dots with numbers", function(t)
		local function start(options, conditions, pattern)
			local game = new_game(t, { path_r = true })

			add_psykhanium(game, options)
			add_status_world(game)
			game.exec({ op = "install" })

			return game, game.exec({ op = "start", pattern = pattern or { "s" },
				conditions = conditions or { s = { renderer = "r", status = "free2" } }, frames = 5, drop = 1 })
		end

		local function refused(reply, text)
			t.ok(reply.error and reply.error:find(text, 1, true), tostring(reply.error))
		end

		local game, reply = start({ mode = "coop_complete_objective" })

		refused(reply, "condition s: status: only in the Psykhanium (game mode coop_complete_objective)")
		game, reply = start({ server = false })
		refused(reply, "condition s: status: only as host")
		game, reply = start({ units = {}, strangers = { "s1" } })
		refused(reply, "condition s: status: no live enemy the harness spawned")
		game, reply = start({}, { s = { status = "free3" } })
		refused(reply, "condition s: status must be \"free2\", \"free4\", \"free6\", \"dots\" or \"dots7\"")
		game, reply = start({}, { a = { status = "free2" }, b = { status = "free4" } }, { "a", "b" })
		refused(reply, "status: one load per run, not free2 and free4")

		for _, pattern in ipairs({ { "d", "n" }, { "n", "d" }, { "dn" } }) do
			game, reply = start({}, { d = { status = "dots" }, n = { numbers = true }, dn = { status = "dots", numbers = true } },
				pattern)
			refused(reply, "status: the dots load's damage would stop a numbers condition's hits")
		end

		for _ = 1, 10 do
			game.status_frames(1)
		end

		for _, ext in pairs(game.buff_ext) do
			t.eq(#ext.calls, 0, "no buff call")
		end

		-- Allowed at the start, out of the Psykhanium when the block's condition is applied: the run
		-- ends with the refusal and no buff is added.
		game, reply = start({})
		t.eq(reply.started, 1)
		game.globals.Managers.state.game_mode = {
			game_mode_name = function()
				return "hub"
			end,
		}
		game.status_frames(10)

		local results = game.exec({ op = "results" })

		t.eq(results.run.error, "applying block 1: status: only in the Psykhanium (game mode hub)")
		t.eq(game.exec({ op = "status" }).status_load.on, false)

		for _, ext in pairs(game.buff_ext) do
			t.eq(#ext.calls, 0, "no buff call")
		end

		game.exec({ op = "remove" })

		-- A game update that shortens a debuff below a visit's period, or lets one stack no further
		-- than the load's count, or gives Focus Target a duration: the run ends, nothing is added.
		local changes = {
			{ "rending_debuff", "duration", 1.5, "status: rending_debuff does not last longer than a visit's period of 2 s" },
			{ "increase_damage_received_while_staggered", "max_stacks", 6,
				"status: increase_damage_received_while_staggered does not stack to 8" },
			{ "veteran_improved_tag_debuff", "duration", 10, "status: veteran_improved_tag_debuff is missing or has a duration" },
		}

		for _, change in ipairs(changes) do
			game, reply = start({}, { s = { status = "free6" } })
			game.buff_templates[change[1]][change[2]] = change[3]
			game.status_frames(10)
			t.eq(game.exec({ op = "results" }).run.error, "applying block 1: " .. change[4])

			for _, ext in pairs(game.buff_ext) do
				t.eq(#ext.calls, 0, "no buff call")
			end

			game.exec({ op = "remove" })
		end

		-- Swaps of the harness before R3, which count no status slots: refused until remove and install.
		game, reply = start({})
		game.exec({ op = "remove" })
		game.exec({ op = "install" })
		game.persistent.healthbars_bench.state.swaps[1].version = 3
		refused(game.exec({ op = "start", pattern = { "s" }, conditions = { s = { status = "free2" } } }), "an older harness's")
		game.exec({ op = "remove" })
	end },

	{ "status: free6 builds each enemy's stacks, then refreshes them before they end, spread out, outside the timed sections, with no owner", function(t)
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { strangers = { "s1" } })
		add_status_world(game)
		-- The player's unit in the harness's list is never a target, nor the stranger s1.
		game.persistent.healthbars_bench.state.units = { "u1", "u2", "player", "u3", "u4" }
		game.exec({ op = "install" })

		local started = game.exec({
			op = "start",
			pattern = { "r", "m" },
			conditions = {
				r = { renderer = "r", visible = true, status = "free6" },
				m = { renderer = "markers", visible = true, status = "free6" },
			},
			frames = 400,
			drop = 10,
		})

		t.eq(started.started, 2)
		collectgarbage("stop")
		game.status_frames(830)
		collectgarbage("restart")

		local results = game.exec({ op = "results" })

		t.eq(results.run.done, true)
		t.eq(results.run.error, nil)
		t.eq(#game.expired, 0, "nothing ran out while the load was on")
		t.eq(#game.buff_ext.player.calls, 0, "nothing on the player")
		t.eq(#game.buff_ext.s1.calls, 0, "nothing on an enemy the harness did not spawn")

		local wanted = {
			rending_debuff = 16,
			ogryn_staggering_damage_taken_increase = 1,
			increase_damage_received_while_staggered = 8,
			increase_impact_received_while_staggered = 8,
			psyker_force_staff_quick_attack_debuff = 5,
		}
		local per_frame = {}

		for _, unit in ipairs({ "u1", "u2", "u3", "u4" }) do
			local ext = game.buff_ext[unit]
			local seen, visits, external = {}, {}, 0

			for i = 1, #ext.calls do
				local call = ext.calls[i]

				t.eq(call.walking, false, "outside the HUD's walk")
				t.eq(call.n_args, 0, "no owner unit")

				if call.op == "add" then
					-- Only below the count, never at it.
					seen[call.name] = (seen[call.name] or 0) + 1
					t.ok(seen[call.name] <= wanted[call.name], unit .. " " .. call.name .. " added past its count")
				elseif call.op == "refresh" then
					t.eq(seen[call.name], wanted[call.name], unit .. " " .. call.name .. " refreshed below its count")
				elseif call.op == "add_external" then
					t.eq(call.name, "veteran_improved_tag_debuff")
					external = external + 1
				end

				if visits[#visits] ~= call.frame and call.op ~= "remove_external" then
					visits[#visits + 1] = call.frame
					per_frame[call.frame] = (per_frame[call.frame] or 0) + 1
				end
			end

			t.eq(external, 1, unit .. ": Focus Target once")

			-- Each enemy every 2 s (125 frames of 0.016 s), within a frame: 6 or 7 visits in the run's
			-- 13 s.
			t.ok(#visits >= 6, unit .. " visits " .. #visits)

			for i = 2, #visits do
				t.ok(math.abs((visits[i] - visits[i - 1]) * 0.016 - 2) <= 0.016 + 1e-9, unit .. " gap " .. visits[i] - visits[i - 1])
			end

			-- The stacks held, and Focus Target removed by its index at the run's end, the enemy alive.
			for name, stacks in pairs(wanted) do
				t.eq(ext.stacks[name], stacks, unit .. " " .. name)
			end

			local last = ext.calls[#ext.calls]

			t.eq(last.op, "remove_external")
			t.eq(last.name, "veteran_improved_tag_debuff")
			t.eq(last.alive, true)
			t.eq(ext.stacks.veteran_improved_tag_debuff, 0)
			t.eq(next(ext.external), nil)
		end

		-- One enemy every 0.5 s: never two in a frame.
		for frame, count in pairs(per_frame) do
			t.eq(count, 1, "frame " .. frame)
		end

		-- Each block: 6.4 s recorded, 12 to 14 visits; the 4 x 38 stacks built and the 4 Focus
		-- Targets added in the first 2 s, the first block's; refreshes after that, 5 a visit.
		local adds, refreshes = 0, 0

		for b = 1, 2 do
			local load = results.blocks[b].status_load

			t.eq(load.load, "free6")
			t.ok(load.visits >= 12 and load.visits <= 14, "visits " .. load.visits)
			t.eq(load.late, 0)
			t.eq(load.skipped_gone, 0)
			t.eq(load.health_changes, 0)
			t.ok(load.kb > 0 and load.kb_per_visit > 0, "KB inside the visits")
			adds, refreshes = adds + load.adds, refreshes + load.refreshes
		end

		-- u1's stacks are built in the first block's dropped frames, the others' in its recording.
		t.eq(results.blocks[1].status_load.adds, 3 * 38)
		t.eq(results.blocks[2].status_load.adds, 0)
		t.eq(results.blocks[2].status_load.refreshes, 5 * results.blocks[2].status_load.visits)

		local load = game.exec({ op = "status" }).status_load

		t.eq(load.on, false, "the run's final condition turned it off")
		t.eq(load.focus_added, 4)
		t.eq(load.focus_removed, 4)
		t.eq(load.adds, adds + 38)
		t.eq(load.unkillable, 0)

		-- Off: no more visits; the debuffs run out within their durations (Empyric Shock's 10 s).
		local calls = #game.buff_ext.u1.calls

		game.status_frames(640)
		t.eq(#game.buff_ext.u1.calls, calls)

		for _, unit in ipairs({ "u1", "u2", "u3", "u4" }) do
			for name in pairs(wanted) do
				t.eq(game.buff_ext[unit].stacks[name], 0, unit .. " " .. name)
			end
		end

		game.exec({ op = "remove" })
	end },

	{ "status: a frame without a visit allocates nothing; a hitch restarts the schedule, a backlog takes at most 4 a frame", function(t)
		local units = {}

		for i = 1, 40 do
			units[i] = "u" .. i
		end

		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { units = units })
		add_status_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "s" }, conditions = { s = { renderer = "r", status = "free2" } }, frames = 2000,
			drop = 1 })
		game.status_frames(300)

		local state = game.persistent.healthbars_bench.state
		local sl = state.status_load

		t.eq(sl.on, true)
		t.near(sl.interval, 2 / 40, 1e-12)

		-- Frames before the next visit allocate nothing.
		local due, visits = sl.next_t, sl.visits

		collectgarbage("stop")

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			state.impl.frame_start(due - 0.001)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after - before, 0, "no allocation")
		t.eq(sl.visits, visits)

		-- 0.5 s behind (less than the period): 4 visits in the frame, the rest in the next frames.
		state.impl.frame_start(due + 0.5)
		t.eq(sl.visits, visits + 4)
		t.near(sl.next_t, due + 4 * 0.05, 1e-9)
		t.eq(sl.late, 0)
		state.impl.frame_start(due + 0.5)
		t.eq(sl.visits, visits + 8)

		-- More than a period behind: the schedule starts again from the frame, which counts as late.
		visits = sl.visits

		local hitch = sl.next_t + 5

		state.impl.frame_start(hitch)
		t.eq(sl.late, 1)
		t.eq(sl.visits, visits + 1)
		t.near(sl.next_t, hitch + 0.05, 1e-9)

		local report = game.exec({ op = "remove" })
		local off = false

		for i = 1, #report do
			off = off or report[i] == "status: off"
		end

		t.ok(off, "remove reports it")
		t.eq(sl.on, false)
		t.eq(sl.targets, false)
	end },

	{ "status: dots makes its enemies unkillable first and keeps 8 stacks; after it goes off each becomes killable once its DoTs ran out", function(t)
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { units = { "u1", "u2", "u3" }, health = 1000 })
		add_status_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "d", "d" }, conditions = { d = { renderer = "r", visible = true, status = "dots" } },
			frames = 300, drop = 1 })

		local state = game.persistent.healthbars_bench.state

		while not state.run.done do
			game.status_frames(1)
		end

		local results = game.exec({ op = "results" })
		local wanted = { bleed = 8, bleed_long = 8, flamer_assault = 8, phosphor_burn = 1, warp_fire = 8,
			neurotoxin_interval_buff = 8 }

		t.eq(results.run.error, nil)
		t.eq(#game.expired, 0, "nothing ran out while the load was on")
		t.eq(next(game.killed), nil, "nothing killed")

		for _, unit in ipairs({ "u1", "u2", "u3" }) do
			local ext = game.buff_ext[unit]

			-- Unkillable before its first DoT.
			t.eq(game.unkillable_calls[1].unkillable, true)

			for name, stacks in pairs(wanted) do
				t.eq(ext.stacks[name], stacks, unit .. " " .. name)
			end

			for i = 1, #ext.calls do
				t.eq(ext.calls[i].n_args, 0, "no owner unit")
				t.ok(ext.calls[i].op == "add" or ext.calls[i].op == "refresh", ext.calls[i].op)
			end

			t.eq(game.health[unit].cur, 0, "down to 0 health, alive")
		end

		for i = 1, 3 do
			t.eq(game.unkillable_calls[i].unkillable, true)
			t.eq(game.unkillable_calls[i].dots, 0, "made unkillable before its first DoT")
		end

		-- The visits saw the health fall, then stay: the second block none.
		t.ok(results.blocks[1].status_load.health_changes > 0, "health changes in the first block")
		t.eq(results.blocks[2].status_load.health_changes, 0)
		t.ok(game.exec({ op = "status" }).status_load.health_quiet_s > 2, "quiet for more than 2 s")

		-- Off (the run's final condition, at the next frame's start): no more visits; unkillable while
		-- any DoT runs, Phosphor Burn the longest (20 s), then killable again, one at a time.
		game.status_frames(1)

		local status = game.exec({ op = "status" }).status_load

		t.eq(status.on, false)
		t.eq(status.unkillable, 3)
		game.status_frames(1000)

		for _, unit in ipairs({ "u1", "u2", "u3" }) do
			t.eq(game.unkillable[unit], true, unit .. " while Phosphor Burn runs")
		end

		game.status_frames(400)

		for _, unit in ipairs({ "u1", "u2", "u3" }) do
			t.eq(game.unkillable[unit], false, unit .. " killable again")

			for name in pairs(wanted) do
				t.eq(game.buff_ext[unit].stacks[name], 0)
			end
		end

		for i = 4, #game.unkillable_calls do
			local call = game.unkillable_calls[i]

			t.eq(call.unkillable, false)
			t.eq(call.dots, 0, call.unit .. " killable only without a DoT")
		end

		t.eq(#game.unkillable_calls, 6)
		t.eq(next(game.killed), nil, "nothing killed")
		status = game.exec({ op = "status" }).status_load
		t.eq(status.unkillable, 0)
		t.eq(status.made_killable, 3)
		game.exec({ op = "remove" })
	end },

	{ "status: remove leaves the enemies with DoTs unkillable and says so; despawn stops it and the run, Focus Target removed first", function(t)
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { units = { "u1", "u2" } })
		add_status_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "d" }, conditions = { d = { renderer = "r", status = "dots" } }, frames = 2000,
			drop = 1 })
		game.status_frames(200)

		-- u2's DoTs have run out (taken off here); u1's run on.
		for name in pairs(game.buff_ext.u2.stacks) do
			game.buff_ext.u2.stacks[name] = 0
		end

		local report = game.exec({ op = "remove" })
		local said = {}

		for i = 1, #report do
			said[report[i]] = true
		end

		t.ok(said["status: off"], "off")
		t.ok(said["status: enemies left unkillable while their DoTs run (despawn them): 1"], "unkillable")
		t.eq(game.unkillable.u1, true)
		t.eq(game.unkillable.u2, false, "killable again at remove")
		t.eq(game.exec({ op = "results" }).run.error, "stopped by remove")

		-- A later install's frames make u1 killable once its DoTs ran out.
		game.exec({ op = "install" })
		game.status_frames(1400)
		t.eq(game.unkillable.u1, false)
		t.eq(game.exec({ op = "status" }).status_load.unkillable, 0)
		game.exec({ op = "remove" })

		-- despawn and despawn_all: Focus Target removed while the enemy is there, then the run stops.
		for _, op in ipairs({ "despawn", "despawn_all" }) do
			game = new_game(t, { path_r = true })
			add_psykhanium(game, { units = { "u1", "u2" } })
			add_status_world(game)
			game.exec({ op = "install" })
			game.exec({ op = "start", pattern = { "s" }, conditions = { s = { renderer = "r", status = "free6" } }, frames = 2000,
				drop = 1 })
			game.status_frames(100)
			game.exec({ op = op })

			local text = "status: the harness's enemies were despawned; stopped"
			local status = game.exec({ op = "status" }).status_load

			t.eq(status.on, false, op)
			t.eq(status.stopped, text, op)
			t.eq(status.focus_removed, 2, op)
			t.eq(game.exec({ op = "results" }).run.error, text, op)

			for _, unit in ipairs({ "u1", "u2" }) do
				local last = game.buff_ext[unit].calls[#game.buff_ext[unit].calls]

				t.eq(last.op, "remove_external", op)
				t.eq(last.alive, true, op .. ": removed before the despawn")
			end

			local calls = #game.buff_ext.u1.calls

			game.status_frames(300)
			t.eq(#game.buff_ext.u1.calls, calls, op .. ": no visit after")
			game.exec({ op = "remove" })
		end

		-- The dots load's despawned enemies leave the unkillable list without a call.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, { units = { "u1", "u2" } })
		add_status_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "d" }, conditions = { d = { renderer = "r", status = "dots" } }, frames = 2000,
			drop = 1 })
		game.status_frames(100)
		game.exec({ op = "despawn" })
		game.status_frames(5)
		t.eq(game.exec({ op = "status" }).status_load.unkillable, 0)
		t.eq(#game.unkillable_calls, 2, "only the two made unkillable")
		game.exec({ op = "remove" })
	end },

	{ "status: a dead enemy gets no visit, and no Focus Target removal as a corpse or once deleted; a block that fails to apply turns the load off", function(t)
		local game = new_game(t, { path_r = true })
		local G = game.globals

		add_psykhanium(game, {})
		add_status_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "start", pattern = { "s" }, conditions = { s = { renderer = "r", status = "free6" } }, frames = 600,
			drop = 1 })
		game.status_frames(200)
		t.eq(game.exec({ op = "status" }).status_load.focus_added, 4)

		-- u2 and u3 die while the load is on: out of HEALTH_ALIVE, each keeping its buff extension with
		-- its buffs removed, as a minion's death does (scripts/managers/minion/minion_death_manager.lua:
		-- 151-159, 231-243; scripts/extension_systems/buff/buff_extension_base.lua:165-190).
		local dead, calls = { "u2", "u3" }, {}

		for _, unit in ipairs(dead) do
			local ext = game.buff_ext[unit]

			G.HEALTH_ALIVE[unit] = nil
			ext.stacks, ext.external = {}, {}
			calls[unit] = #ext.calls
		end

		-- 4.8 s: each dead enemy's turn comes at least twice, and is skipped.
		game.status_frames(300)

		for _, unit in ipairs(dead) do
			t.eq(#game.buff_ext[unit].calls, calls[unit], unit .. ": no visit after its death")
		end

		local gone = game.exec({ op = "status" }).status_load.skipped_gone

		t.ok(gone >= 4, "skipped_gone " .. gone)

		-- u3's unit is deleted, u2's corpse stays; the run ends. Focus Target is removed from u1 and u4
		-- alone: no call on the deleted unit, and no removal of the Focus Target u2's death took off.
		G.ALIVE.u3 = nil

		local state = game.persistent.healthbars_bench.state

		while not state.run.done do
			game.status_frames(1)
		end

		game.status_frames(1)

		local load = game.exec({ op = "status" }).status_load

		t.eq(game.exec({ op = "results" }).run.error, nil)
		t.eq(load.on, false)
		t.eq(load.stopped, nil)
		t.eq(load.focus_removed, 2)
		t.eq(#game.outside_alive, 0, "no call on a deleted unit")

		for _, unit in ipairs(dead) do
			t.eq(#game.buff_ext[unit].calls, calls[unit], unit .. ": no removal")
		end

		for _, unit in ipairs({ "u1", "u4" }) do
			local ext = game.buff_ext[unit]

			t.eq(ext.calls[#ext.calls].op, "remove_external", unit)
			t.eq(next(ext.external), nil, unit)
		end

		game.exec({ op = "remove" })

		-- Block x fails to apply while block s's load is on: its numbers find no live local player unit
		-- before its status is applied. The run ends without a final condition, and the load goes off
		-- with it.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, {})
		add_status_world(game)
		game.exec({ op = "install" })
		t.eq(game.exec({
			op = "start",
			pattern = { "s", "x" },
			conditions = { s = { renderer = "r", status = "free2" }, x = { renderer = "r", status = "free2", numbers = true } },
			frames = 50,
			drop = 1,
		}).started, 2)
		game.globals.ALIVE.player = nil
		game.status_frames(150)
		t.eq(game.exec({ op = "results" }).run.error, "applying block 2: numbers: no live local player unit")

		load = game.exec({ op = "status" }).status_load
		t.eq(load.on, false)
		t.ok(load.visits > 0, "visits under block s")

		local function count_calls()
			local n = 0

			for _, ext in pairs(game.buff_ext) do
				n = n + #ext.calls
			end

			return n
		end

		local before = count_calls()

		game.status_frames(300)
		t.eq(count_calls(), before, "no visit after the run ended")
		t.eq(game.exec({ op = "status" }).status_load.visits, load.visits)
		game.exec({ op = "remove" })
	end },

	{ "status counters: Path R's and the world markers' slots after their timed draws in recorded frames, the engine through Path R's runtime", function(t)
		local game = new_game(t, { path_r = true })
		local runtime = game.runtime
		local records = { n_lane = 0, n_gonly = 0 }
		local snapshots = 0

		-- Path R's counters follow the frame's number; its status events grow by the frame.
		rawset(runtime, "records", records)
		game.on_r_draw = function(r)
			local frame = game.frames

			rawset(r, "n_grid_records", frame % 3)
			rawset(r, "n_grid_icons", frame % 5)
			rawset(r, "n_grid_texts", frame % 4)
			rawset(r, "n_grid_glyphs", 2 * (frame % 4))
			records.n_lane = 10 + frame % 2
			records.n_gonly = frame % 2
		end

		local snapshot = runtime.dev_snapshot

		runtime.dev_snapshot = function(out)
			snapshots = snapshots + 1
			out = snapshot(out)
			out.status_states, out.status_ticks, out.status_burns = game.frames, 3 * game.frames, 0
			out.status_repacks, out.status_promotions, out.status_windows = game.frames, 0, 2 * game.frames
			out.reports = 4 * game.frames

			return out
		end

		-- The world markers: marker 1 visible with two icons and the texts "16" and "40%"; marker 2
		-- transparent (alpha 0), marker 3 hidden and marker 5 not drawn (beyond its template's distance,
		-- so its draw flag is false from the next frame's _calculate_markers), each with slots, which
		-- draw nothing; marker 4 visible with a text alone in slot 16.
		local function fill_markers()
			local markers = game.element._markers_by_type.custom_healthbar

			t.eq(#markers, 5)
			markers[5].template.max_distance = -1

			for i = 1, #markers do
				local widget = markers[i].widget

				widget.alpha_multiplier = i == 2 and 0 or 1
				widget.visible = i ~= 3
				widget.content.status_icon_1 = "icon_a"
				widget.content.status_stacks_1 = "16"
				widget.content.status_icon_2 = "icon_b"
				widget.content.status_stacks_2 = "40%"

				for slot = 3, 16 do
					widget.content["status_stacks_" .. slot] = ""
				end

				if i == 4 then
					widget.content.status_icon_1 = nil
					widget.content.status_icon_2 = nil
					widget.content.status_stacks_1 = ""
					widget.content.status_stacks_2 = ""
					widget.content.status_stacks_16 = "5"
				end
			end
		end

		game.exec({ op = "install" })
		game.exec({
			op = "start",
			pattern = { "r", "m" },
			conditions = { r = { renderer = "r", visible = true }, m = { renderer = "markers", visible = true } },
			frames = 5,
			drop = 2,
		})

		for _ = 1, 9 do
			game.frame()
		end

		-- The markers block's condition is applied at frame 10's start; its markers are new, five of
		-- them.
		game.unit_count = 5
		game.frame()
		fill_markers()

		for _ = 1, 10 do
			game.frame()
		end

		local results = game.exec({ op = "results" })
		local r, m = results.blocks[1], results.blocks[2]

		t.eq(results.run.done, true)
		-- Frames 4 to 8 recorded for Path R (see the text counters' test).
		t.same(game.exec({ op = "raw", block = 1 }).series.r_grid_icons, { 4, 0, 1, 2, 3 })
		t.same(game.exec({ op = "raw", block = 1 }).series.r_lane, { 10, 11, 10, 11, 10 })
		t.same(r.grid_counters.r_grid_texts, { min = 0, median = 1, max = 3, mean = 1.2 })
		t.same(r.grid_counters.r_grid_glyphs, { min = 0, median = 2, max = 6, mean = 2.4 })
		t.same(r.grid_counters.r_grid_records, { min = 0, median = 1, max = 2, mean = 1.2 })
		t.same(r.grid_counters.r_status_only, { min = 0, median = 0, max = 1, mean = 0.4 })
		t.eq(r.grid_counters.m_grid_icons.max, 0, "no world markers in Path R's block")
		-- Path R's status events: the counters grew by 5 frames' worth.
		t.same(r.r_status_per_frame, { status_states = 1, status_ticks = 3, status_burns = 0, status_repacks = 1,
			status_promotions = 0, status_windows = 2, reports = 4 })
		-- The markers' block: markers 1 and 4 draw, 2 icons, 3 texts, 6 characters a frame.
		t.same(m.grid_counters.m_grid_records, { min = 2, median = 2, max = 2, mean = 2 })
		t.same(m.grid_counters.m_grid_icons, { min = 2, median = 2, max = 2, mean = 2 })
		t.same(m.grid_counters.m_grid_texts, { min = 3, median = 3, max = 3, mean = 3 })
		t.same(m.grid_counters.m_grid_glyphs, { min = 6, median = 6, max = 6, mean = 6 })
		t.eq(m.grid_counters.r_grid_icons.max, 0, "no Path R draw in the markers' block")
		t.eq(m.status_load, nil)

		-- The reads allocate nothing.
		local state = game.persistent.healthbars_bench.state
		local run = state.run

		state.run = { phase = "record", done = false }
		collectgarbage("stop")

		local before = collectgarbage("count")

		for _ = 1, 1000 do
			state.impl.sample_r_grid(runtime)
			state.impl.sample_marker_slots(game.element)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		state.run = run
		t.eq(after - before, 0, "no allocation")
		game.exec({ op = "remove" })

		-- The engine through Path R's runtime while no marker template is registered.
		local engine = { counters = { polls = 7, buffs_scanned = 21, fallbacks = 0, resolves = 2, percent_formats = 1 } }
		local plain = new_game(t, { path_r = true })

		plain.element._marker_templates.custom_healthbar = nil
		plain.runtime.get_status = function()
			return engine, {}
		end
		t.same(plain.exec({ op = "status" }).status_engine, { counters = engine.counters })
		plain.on_r_draw = function()
			engine.counters.polls = engine.counters.polls + 2
		end
		plain.exec({ op = "install" })
		plain.exec({ op = "start", pattern = { "r" }, conditions = { r = { renderer = "r", visible = true } }, frames = 5,
			drop = 2 })

		for _ = 1, 20 do
			plain.frame()
		end

		t.same(plain.exec({ op = "results" }).blocks[1].status_per_frame, { polls = 2, buffs_scanned = 0, fallbacks = 0 })
		plain.exec({ op = "remove" })
	end },

	{ "timer_rec: every frame's texts, each poll's fields and the removals on harness enemies and a boss bar, through a flood of death reports, which timer_check passes", function(t)
		local game, started, stopped, frames, shown = timer_section(t)
		local Check = dofile(t.root .. "tests/Healthbars/tools/timer_check.lua")

		-- Three harness enemies and the boss bar's target, every timed indicator (Time (s) for all), each
		-- enemy made unkillable when the section started.
		t.eq(started.started, 1)
		t.eq(#started.watch, 4)
		t.same(started.watch[4], { unit = 4, bar = 1, breed = false })
		t.eq(#started.entries, 11)

		for i = 1, 4 do
			t.eq(game.unkillable_calls[i].unkillable, true)
			t.eq(game.unkillable_calls[i].frame, 0, "made unkillable at the start")
		end

		-- Every frame recorded, through 300 death reports a frame and one per DoT'd enemy: the rows of
		-- each watched indicator hold every frame its slot showed a text in Time (s).
		t.eq(stopped.frames, frames)
		t.eq(stopped.stop_reason, "stop")
		t.ok(game.death_reports > 1000, "death reports " .. game.death_reports)
		t.eq(next(game.killed), nil, "nobody killed")

		local counted = 0

		for w, watch in ipairs(stopped.watch) do
			for e, entry in ipairs(watch.entries) do
				t.eq(entry.frames, shown[w] and shown[w][e] or 0, watch.unit .. " " .. entry.id)
				t.eq(entry.zero, 0, entry.id)
				counted = counted + entry.frames
			end
		end

		local by_id = {}

		for _, entry in ipairs(stopped.watch[1].entries) do
			by_id[entry.id] = entry
		end

		t.ok(by_id.chordclaw_bleed.frames > 1000, "Chordclaw Bleed's rows: " .. by_id.chordclaw_bleed.frames)
		t.ok(counted > 3000, "rows " .. counted)

		-- The section's dump passes timer_check's model and truth checks, read back in chunks.
		local report = Check.run(Check.load(dumped_chunks(game, 700)))
		local checked = { model = 0, truth = 0 }

		for _, watch in ipairs(report.watches) do
			for _, entry in ipairs(watch.entries) do
				checked.model = checked.model + entry.model
				checked.truth = checked.truth + entry.truth
			end
		end

		t.eq(report.n_failures, 0, table.concat(Check.lines(report, 10), "\n"))
		t.eq(report.frames, frames)
		t.ok(checked.model > 3000 and checked.truth > 1000, "model " .. checked.model .. ", truth " .. checked.truth)

		-- Sanctification's pause shows "?" while it lasts, on u3.
		local sanctification

		for _, entry in ipairs(report.watches[3].entries) do
			if entry.id == "sanctification" then
				sanctification = entry
			end
		end

		t.ok(sanctification.truth > 0 and sanctification.unsettled > 0, "judged, and paused frames left out")

		for _, entry in ipairs(stopped.watch[3].entries) do
			if entry.id == "sanctification" then
				t.ok(entry.unknown > 30, "\"?\" frames " .. entry.unknown)
			end
		end

		-- The enemies stayed unkillable through the section (status_ending waits while it records).
		for _, call in ipairs(game.unkillable_calls) do
			t.eq(call.unkillable, true, call.unit .. " at frame " .. call.frame)
		end

		-- A second section starts afresh. A recorded frame allocates nothing; a full column ends it.
		game.exec({ op = "hold", unit = 1, name = "bleed_long", count = 4, seconds = 1 })
		started = game.exec({ op = "timer_rec", start = true, units = { 1 }, boss = 1, frames = 2000 })
		t.eq(started.started, 2)
		game.timer_frames(5)

		local state = game.persistent.healthbars_bench.state

		collectgarbage("stop")

		local kb = collectgarbage("count")

		for _ = 1, 1000 do
			state.impl.timer_frame(game.runtime)
		end

		kb = collectgarbage("count") - kb
		collectgarbage("restart")
		t.eq(kb, 0, "no allocation")
		game.timer_frames(1200)

		local summary = game.exec({ op = "timer_rec" })

		t.eq(summary.on, false)
		t.eq(summary.frames, 2000)
		t.eq(summary.stop_reason, "full: frames")
		game.exec({ op = "remove" })
	end },

	{ "timer_check: a section's rows pass; a wrong text or one more than a poll late, a 0, a blank or a ? without a reason, a wrong engine value, a removal moved and a changed display mode each fail", function(t)
		local game = timer_section(t)
		local Check = dofile(t.root .. "tests/Healthbars/tools/timer_check.lua")
		local chunks = dumped_chunks(game, 2000)
		local header = chunks[1]
		local index = {}

		for e, entry in ipairs(header.entries) do
			index[entry.id] = e
		end

		local function copy(value)
			if type(value) ~= "table" then
				return value
			end

			local result = {}

			for k, v in pairs(value) do
				result[k] = copy(v)
			end

			return result
		end

		-- Runs the check on a copy of the chunks that `change` edited; the failures by kind.
		local function failures(change)
			local edited = copy(chunks)

			if change then
				change(edited)
			end

			local report = Check.run(Check.load(edited))
			local kinds = {}

			for _, failure in ipairs(report.failures) do
				kinds[failure.kind] = (kinds[failure.kind] or 0) + 1
			end

			return kinds, report
		end

		-- The rows' text changes of watch w's indicator `id` that show a number, in the order dumped.
		local function numbers(edited, w, id)
			local list = {}

			for c = 2, #edited do
				for _, x in ipairs(edited[c].texts) do
					if x[2] == w and x[3] == index[id] and tostring(x[4]):match("^%d+$") then
						list[#list + 1] = x
					end
				end
			end

			return list
		end

		local kinds, report = failures()

		t.eq(next(kinds), nil, table.concat(Check.lines(report, 10), "\n"))

		-- A text one higher for a while: the model check.
		kinds = failures(function(edited)
			local x = numbers(edited, 1, "chordclaw_bleed")[5]

			x[4] = tostring(tonumber(x[4]) + 1)
		end)
		t.ok((kinds.model or 0) > 0, "a wrong text")

		-- A text may lag its poll by at most a poll interval (0.1 s): a recording of its own, Skullcrusher
		-- at 2 stacks on a host polled every 0.14 s of gameplay time (frames of 0.02 s), its text "5" and
		-- from the second poll "4". Shown at the second poll it passes; shown at the third, the frames
		-- 0.1 s and more after the second poll fail.
		local function lagging(change_frame)
			local t_of, dt, polls = {}, {}, {}

			for k = 1, 20 do
				t_of[k], dt[k] = 0.02 * k, 0.02
			end

			for _, frame in ipairs({ 1, 8, 15 }) do
				local left = 4.05 - (t_of[frame] - 0.02)

				polls[#polls + 1] = { frame = frame, w = 1, peer = "host", on = { true }, time = { left },
					rows = { { 1, 2, left / 5, 5, 0, false, false, false } } }
			end

			return Check.run(Check.load({
				{ part = "header", section = 1, frames = 20, poll_interval = 0.1, settings_changed = false,
					watch = { { unit = 1, bar = false, breed = false } },
					entries = { { id = "skullcrusher", kind = "min", time_mode = true, mode = "time", sources = { 1 } } },
					sources = { { name = "increase_damage_received_while_staggered", duration = 5, interval = false,
						interval_stack_removal = false, max_stacks = 8, max_stacks_cap = false, pause = false } } },
				{ part = "rows", section = 1, from = 1, to = 20, t = t_of, dt = dt, transitions = { { 1, 1, 1, true } },
					polls = polls, texts = { { 1, 1, 1, "5" }, { change_frame, 1, 1, "4" } } },
			}))
		end

		t.eq(lagging(8).n_failures, 0)
		t.eq(lagging(12).n_failures, 0, "within 0.1 s of its poll")

		local late = lagging(15)

		t.eq(late.n_failures, 2, "frames 13 and 14, 0.1 s and more after the poll")
		t.eq(late.failures[1].kind, "model")
		t.eq(late.failures[1].frame, 13)

		-- A "0", a blank and a "?" where Burn shows a number on the boss's host: each its own failure.
		for text, kind in pairs({ ["0"] = "zero", [""] = "blank", ["?"] = "unknown" }) do
			kinds = failures(function(edited)
				numbers(edited, 4, "burn")[3][4] = text
			end)
			t.ok((kinds[kind] or 0) > 0, kind)
		end

		-- The engine's own value at a poll, one second off.
		kinds = failures(function(edited)
			for c = 2, #edited do
				for _, poll in ipairs(edited[c].polls) do
					local e = index.chordclaw_bleed

					if poll.w == 1 and type(poll.time[e]) == "number" then
						poll.time[e] = poll.time[e] + 1

						return
					end
				end
			end
		end)
		t.eq(kinds.engine, 1, "a wrong engine value")

		-- Chordclaw Bleed's last removal 30 frames (about 0.5 s) earlier, or later: the truth check.
		for _, shift in ipairs({ -30, 30 }) do
			kinds = failures(function(edited)
				local s = header.entries[index.chordclaw_bleed].sources[1]
				local last

				for c = 2, #edited do
					for _, transition in ipairs(edited[c].transitions) do
						if transition[2] == 1 and transition[3] == s and not transition[4] then
							last = transition
						end
					end
				end

				last[1] = last[1] + shift
			end)
			t.ok((kinds.truth or 0) > 0, "the removal moved by " .. shift .. " frames")
		end

		-- A display mode changed during the section.
		kinds = failures(function(edited)
			edited[1].settings_changed = true
		end)
		t.eq(kinds.settings, 1)

		-- Missing frames are refused.
		local partial = copy(chunks)

		table.remove(partial, 2)
		t.ok(not pcall(Check.load, partial), "frames missing")
		game.exec({ op = "remove" })
	end },

	{ "hold: up to its count, then a refresh every 0.3 s once its instance is there, outside the HUD's walk, until released; one-off adds and add_duration; an owner's multiplier; refusals", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })

		add_timer_world(game)
		game.exec({ op = "install" })

		-- The gameplay clock runs at half the HUD's main time (120 fps of it, 0.016 s of main time a frame):
		-- a hold keeps gameplay time, as the buffs do.
		local dts = { 1 / 120 }
		local reply = game.exec({ op = "hold", unit = 1, name = "bleed_long", count = 6, seconds = 2 })

		t.eq(reply.hold, "bleed_long")
		t.eq(reply.holds, 1)
		game.timer_frames(1, dts)

		-- The first frame: unkillable first, then six adds at the frame's gameplay time, with no owner.
		local calls = game.buff_calls

		t.eq(#calls, 6)
		t.eq(game.unkillable_calls[1].unit, "u1")
		t.eq(game.unkillable_calls[1].frame, 1)

		for _, call in ipairs(calls) do
			t.eq(call.op, "add")
			t.eq(call.unit, "u1")
			t.eq(call.walking, false, "outside the HUD's walk")
			t.eq(call.unkillable, true, "unkillable before the DoT")
			t.eq(call.value, nil, "no owner")
			t.eq(call.t, game.gt)
		end

		-- Held: a refresh every 0.3 s of gameplay time, no add, the stacks at 6, no stack lost.
		local first_frame = game.frames

		for _ = 1, 230 do
			game.timer_frames(1, dts)
			t.eq(game.extensions.u1:current_stacks("bleed_long"), 6)
		end

		local refreshes = {}

		for i = 7, #calls do
			t.eq(calls[i].op, "refresh")
			refreshes[#refreshes + 1] = calls[i].t
		end

		t.ok(#refreshes >= 6, "refreshes " .. #refreshes)

		for i = 2, #refreshes do
			local gap = refreshes[i] - refreshes[i - 1]

			t.ok(gap >= 0.3 - 1e-9 and gap < 0.3 + 1 / 120 + 1e-9, "gap " .. gap)
		end

		-- Released after its 2 s of gameplay time: nothing more, its start where the last refresh left it;
		-- it drains once its 9.5 s window is over.
		game.timer_frames(10, dts)

		local count = #calls

		game.timer_frames(200)
		t.eq(#calls, count, "released")
		t.eq(game.exec({ op = "status" }).timer.holds, 0)
		t.eq(game.extensions.u1:instance("bleed_long")._start_time, calls[count].t)
		game.timer_frames(600)
		t.ok(game.extensions.u1:current_stacks("bleed_long") < 6, "draining")
		t.ok(game.frames > first_frame)

		-- A refresh needs the instance: a stack count that says 6 without one gets no refresh, and no
		-- error.
		local fake = game.extensions.u2
		local current_stacks = fake.current_stacks

		game.exec({ op = "hold", unit = 2, name = "rending_debuff", count = 2 })
		game.timer_frames(1)
		fake.current_stacks = function()
			return 2
		end
		fake._stacking_buffs.rending_debuff = nil
		count = #calls
		game.timer_frames(40)
		t.eq(#calls, count, "no refresh without the instance")
		t.eq(game.exec({ op = "status" }).timer.hold_error, nil)
		fake.current_stacks = current_stacks
		game.exec({ op = "hold", stop = true, unit = 2 })

		-- One-off: three stacks once; add_duration once, which duration() shows.
		count = #calls
		t.eq(game.exec({ op = "hold", unit = 3, name = "bleed_long", add = 3 }).add, "bleed_long")
		game.timer_frames(30)
		t.eq(#calls, count + 3)
		t.eq(game.extensions.u3:current_stacks("bleed_long"), 3)
		game.exec({ op = "hold", unit = 3, name = "bleed_long", add_duration = 3 })
		game.timer_frames(2)
		t.eq(calls[#calls].op, "add_duration")
		t.eq(calls[#calls].value, 3)
		t.eq(game.extensions.u3:instance("bleed_long"):duration(), 12.5)
		t.eq(game.exec({ op = "status" }).timer.holds, 0, "one-offs leave")

		-- A hold that starts below its count adds only what is missing.
		count = #calls
		game.exec({ op = "hold", unit = 3, name = "bleed_long", count = 5, seconds = 0.1 })
		game.timer_frames(1)
		t.eq(#calls, count + 2)
		t.eq(game.extensions.u3:current_stacks("bleed_long"), 5)
		game.timer_frames(10)

		-- An owner: another harness enemy, whose burning_duration a new burn takes (x2.6).
		game.burning_duration.u2 = 2.6
		game.exec({ op = "hold", unit = 4, name = "flamer_assault", count = 2, owner = 2, seconds = 0.1 })
		game.timer_frames(12)
		t.eq(calls[#calls].value, "u2")
		t.near(game.extensions.u4:instance("flamer_assault"):duration(), 4 * 2.6, 1e-9)

		-- A dead enemy: the hold ends with the reason kept; a new hold replaces the old one.
		game.exec({ op = "hold", unit = 1, name = "rending_debuff", count = 3 })
		t.eq(game.exec({ op = "hold", unit = 1, name = "rending_debuff", count = 4 }).replaced, true)
		t.eq(game.exec({ op = "status" }).timer.holds, 1)
		game.globals.HEALTH_ALIVE.u1 = nil
		game.timer_frames(2)
		t.eq(game.exec({ op = "status" }).timer.holds, 0)
		t.ok(game.exec({ op = "status" }).timer.hold_error:find("rending_debuff on enemy 1: the enemy is gone", 1, true))

		-- Refusals.
		local function refused(command, text)
			local answer = game.exec(command)

			t.ok(answer.error and answer.error:find(text, 1, true), tostring(answer.error))
		end

		refused({ op = "hold", unit = 1, name = "bleed", count = 1 }, "no live harness enemy 1")
		refused({ op = "hold", unit = 2, name = "taunted", count = 1 }, "does not stack")
		refused({ op = "hold", unit = 2, name = "no_such_buff", count = 1 }, "no buff template")
		refused({ op = "hold", unit = 2, name = "bleed", count = 17 }, "a count from 1 to bleed's 16")
		refused({ op = "hold", unit = 2, name = "bleed", count = 1, owner = 2 }, "another live harness enemy")
		game.globals.Managers.state.game_session.is_server = function()
			return false
		end
		refused({ op = "hold", unit = 2, name = "bleed", count = 1 }, "only as host")

		-- remove releases every hold.
		game.globals.Managers.state.game_session.is_server = function()
			return true
		end
		game.exec({ op = "hold", unit = 2, name = "bleed", count = 2 })
		t.eq(game.exec({ op = "hold", stop = true }).released, 1)
		game.exec({ op = "hold", unit = 2, name = "bleed", count = 2 })

		local said = {}

		for _, line in ipairs(game.exec({ op = "remove" })) do
			said[line] = true
		end

		t.ok(said["hold: released 1"], "remove releases it")
		count = #calls
		game.timer_frames(60)
		t.eq(#calls, count)
	end },

	{ "pause_kw: the keyword after each buff update for its span pauses the buff, Time (s) shows ? and then counts on; refused without the keyword; remove ends it", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })

		add_timer_world(game)
		game.exec({ op = "install" })
		game.exec({ op = "hold", unit = 3, name = "holy", count = 5, seconds = 0.3 })
		game.timer_frames(60)

		local fake, st = game.extensions.u3, game.state.u3
		local i = game.engine.index.sanctification
		local buff = fake:instance("holy")
		local before = buff._start_time

		t.ok(st.shown_text[i]:match("^%d+$"), "a number before: " .. tostring(st.shown_text[i]))
		t.eq(game.exec({ op = "pause_kw", unit = 3, keyword = "infinite_holy_debuff", seconds = 1 }).pauses, 1)

		-- Each frame of its span: the keyword after the buffs' update, read by the next update, whose
		-- rebuild takes it off again; the start moves with the frames and the engine shows "?".
		local paused, unknown = 0, 0

		for _ = 1, 50 do
			game.timer_frames(1)
			t.eq(fake._keywords.infinite_holy_debuff, true, "written after the update")

			if buff._infinite_duration_enabled then
				paused = paused + 1
			end

			if st.shown_text[i] == "?" then
				unknown = unknown + 1
			end
		end

		t.ok(paused >= 49, "paused " .. paused)
		t.ok(unknown > 40, "\"?\" " .. unknown)
		t.ok(buff._start_time > before + 0.5, "its start moved")

		-- After the span: the next update takes the keyword off, the buff counts on, a number again.
		game.timer_frames(30)
		t.eq(fake._keywords.infinite_holy_debuff, nil)
		t.eq(buff._infinite_duration_enabled, false)
		t.ok(st.shown_text[i]:match("^%d+$"), "a number after: " .. tostring(st.shown_text[i]))
		t.eq(game.exec({ op = "status" }).timer.pauses, 0)

		-- Refused: a keyword the game does not have, an enemy the harness did not spawn.
		local answer = game.exec({ op = "pause_kw", unit = 3, keyword = "infinite_bleed" })

		t.ok(answer.error:find("no keyword infinite_bleed", 1, true), answer.error)
		answer = game.exec({ op = "pause_kw", unit = 9, keyword = "infinite_holy_debuff" })
		t.ok(answer.error:find("no live harness enemy 9", 1, true), answer.error)

		-- remove ends a pause.
		game.exec({ op = "pause_kw", unit = 3, keyword = "infinite_holy_debuff", seconds = 5 })

		local said = {}

		for _, line in ipairs(game.exec({ op = "remove" })) do
			said[line] = true
		end

		t.ok(said["pause_kw: ended 1"], "remove ends it")
		game.timer_frames(2)
		t.eq(fake._keywords.infinite_holy_debuff, nil)
	end },

	{ "peer: Status.set_peer through the engine Path R hands out, so the host's buffs show a client's ~N and ?; none goes back to the extensions' own; remove resets it", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })

		add_timer_world(game)
		game.exec({ op = "install" })

		local Status = game.engine.Status
		local set_peer = Status.set_peer
		local peers = {}

		Status.set_peer = function(name)
			peers[#peers + 1] = name or "nil"

			return set_peer(name)
		end

		-- Chordclaw Bleed and Skullcrusher at their caps (18 and 8, a client's silent points) and Bleed at 4
		-- on u1, held.
		game.exec({ op = "hold", unit = 1, name = "bleed_long", count = 18 })
		game.exec({ op = "hold", unit = 1, name = "bleed", count = 4 })
		game.exec({ op = "hold", unit = 1, name = "increase_damage_received_while_staggered", count = 8 })
		game.timer_frames(30)

		local st = game.state.u1
		local chordclaw, bleed = game.engine.index.chordclaw_bleed, game.engine.index.bleed
		local skullcrusher = game.engine.index.skullcrusher

		t.ok(st.shown_text[chordclaw]:match("^%d+$"), "a host's number")
		t.ok(st.shown_text[bleed]:match("^%d+$"), "a host's number")
		t.ok(st.shown_text[skullcrusher]:match("^%d+$"), "a host's number")
		t.eq(game.exec({ op = "peer", peer = "client" }).peer, "client")
		game.timer_frames(12)
		t.ok(st.shown_text[skullcrusher]:match("^~%d+$"), "a client's window at its silent point: " ..
			st.shown_text[skullcrusher])
		t.ok(st.shown_text[chordclaw]:match("^~%d+$"), "a client's estimate: " .. st.shown_text[chordclaw])
		t.ok(st.shown_text[bleed]:match("^~%d+$"), "a client's estimate: " .. st.shown_text[bleed])
		t.eq(game.exec({ op = "status" }).timer.peer, "client")

		-- A section under client rules: released, both drain to their ends; timer_check follows the peer
		-- the engine followed (a client's model, its stall counter, its bounds at no latency).
		local Check = dofile(t.root .. "tests/Healthbars/tools/timer_check.lua")

		game.exec({ op = "timer_rec", start = true, units = { 1 }, entries = { "bleed", "chordclaw_bleed" } })
		game.timer_frames(30)
		game.exec({ op = "hold", stop = true })
		game.timer_frames(1500)
		game.exec({ op = "timer_rec", stop = true })

		local report = Check.run(Check.load(dumped_chunks(game, 2000)))
		local judged, estimates = 0, 0

		for _, entry in ipairs(report.watches[1].entries) do
			judged = judged + entry.truth
		end

		for _, poll in ipairs(Check.load(dumped_chunks(game, 2000)).polls) do
			t.eq(poll.peer, "client")

			for _, value in ipairs(poll.time) do
				if type(value) == "number" and value < 0 then
					estimates = estimates + 1
				end
			end
		end

		t.eq(report.n_failures, 0, table.concat(Check.lines(report, 10), "\n"))
		t.ok(judged > 300 and estimates > 50, "judged " .. judged .. ", estimates " .. estimates)

		-- None: the buff extensions' own (_is_server, the host's).
		game.exec({ op = "hold", unit = 1, name = "bleed_long", count = 18 })
		game.timer_frames(30)
		t.ok(st.shown_text[chordclaw]:match("^~%d+$"), st.shown_text[chordclaw])
		t.eq(game.exec({ op = "peer" }).peer, "the buff extensions' own")
		game.timer_frames(12)
		t.ok(st.shown_text[chordclaw]:match("^%d+$"), "a host's number again")

		-- An unknown name is refused and changes nothing.
		t.ok(game.exec({ op = "peer", peer = "server" }).error, "refused")

		-- remove resets it.
		game.exec({ op = "peer", peer = "client" })

		local said = {}

		for _, line in ipairs(game.exec({ op = "remove" })) do
			said[line] = true
		end

		t.ok(said["peer: back to the buff extensions' own"], "remove says so")
		t.same(peers, { "client", "nil", "client", "nil" })
		t.eq(game.exec({ op = "status" }).timer.peer, nil)

		-- Without the engine's switch: refused.
		Status.set_peer = nil
		t.ok(game.exec({ op = "peer", peer = "client" }).error:find("no Status.set_peer", 1, true))
		Status.set_peer = set_peer
	end },

	{ "glyphs: each time text at sizes 10 to 24 through UIRenderer.text_size in the nameplates' font at the HUD scale, in the slot's box and on one line; reads only", function(t)
		local game = new_game(t)
		local calls = {}

		add_engine(game)

		local G = game.globals
		local require_engine = G.require
		local renderer = {
			text_size = function(ui_renderer, text, font_type, font_size, box, options)
				calls[#calls + 1] = { ui_renderer = ui_renderer, text = text, font_type = font_type, font_size = font_size,
					box = box, options = options }

				-- About half an em a glyph; wrapped to one glyph a line in a box narrower than the text. As
				-- the engine's extents, right-aligned without a box no width.
				local width = #text * font_size * 0.55

				if not box and options.horizontal_alignment == ALIGN.right then
					return 0, font_size * 1.2, nil
				end

				if box and width > box[1] then
					return box[1], font_size * 1.2 * #text, nil
				end

				return width, font_size * 1.2, nil
			end,
		}

		G.require = function(path)
			if path == "scripts/managers/ui/ui_renderer" then
				return renderer
			end

			return require_engine(path)
		end

		local reply = game.exec({ op = "glyphs" })

		t.eq(reply.font, "proxima_nova_bold")
		t.eq(reply.hud_scale, HUD_SCALE)
		t.near(reply.box, 25 * HUD_SCALE, 1e-9)
		t.eq(#reply.rows, 5 * 15)
		t.eq(#calls, 2 * 5 * 15, "in the box, and on one line")

		local seen = {}

		for _, row in ipairs(reply.rows) do
			seen[row.text] = (seen[row.text] or 0) + 1
		end

		t.same(seen, { ["8"] = 15, ["88"] = 15, ["~8"] = 15, ["~88"] = 15, ["?"] = 15 })

		local first, last = reply.rows[1], reply.rows[15]

		t.eq(first.text, "8")
		t.eq(first.size, 10)
		t.eq(last.size, 24)
		t.eq(calls[1].font_type, "proxima_nova_bold")
		t.near(calls[1].font_size, 10 * HUD_SCALE, 1e-9)
		t.same(calls[1].box, { 25 * HUD_SCALE, 25 * HUD_SCALE })
		t.same(calls[2].box, { 4096, 4096 }, "one line, in a box far wider than the text")
		t.eq(calls[1].options.horizontal_alignment, ALIGN.right)
		t.eq(calls[1].options.vertical_alignment, ALIGN.bottom)
		t.eq(calls[2].options.horizontal_alignment, ALIGN.left)
		t.eq(calls[2].options.vertical_alignment, ALIGN.top)
		t.near(first.width, 1 * 10 * HUD_SCALE * 0.55, 1e-9, "a width on one line")
		t.eq(calls[1].ui_renderer, game.globals.Managers.ui.get_hud():ui_renderer())

		-- "~88" at 24 is wider than the box: it does not fit, and wraps.
		local wide

		for _, row in ipairs(reply.rows) do
			if row.text == "~88" and row.size == 24 then
				wide = row
			end
		end

		t.eq(wide.fits, false)
		t.eq(wide.wraps, true)
		t.eq(first.fits, true)
		t.eq(first.wraps, false)

		-- Sizes and texts given.
		reply = game.exec({ op = "glyphs", from = 14, to = 14, texts = { "~16" } })
		t.eq(#reply.rows, 1)
		t.eq(reply.rows[1].text, "~16")

		-- Without a HUD renderer: an error.
		G.Managers.ui.get_hud = function()
			return nil
		end
		t.ok(game.exec({ op = "glyphs" }).error)
	end },

	{ "status: dots7 keeps dots's DoTs and Sanctification at 8 stacks on unkillable enemies, each visited every 0.5 s; refused with a numbers condition", function(t)
		local game = new_game(t, { path_r = true })

		add_psykhanium(game, { units = { "u1", "u2" } })
		add_status_world(game)
		game.exec({ op = "install" })

		local reply = game.exec({ op = "start", pattern = { "d" }, conditions = { d = { renderer = "r", status = "dots7" } },
			frames = 300, drop = 1 })

		t.eq(reply.error, nil)

		local state = game.persistent.healthbars_bench.state

		while not state.run.done do
			game.status_frames(1)
		end

		local wanted = { bleed = 8, bleed_long = 8, flamer_assault = 8, phosphor_burn = 1, warp_fire = 8,
			neurotoxin_interval_buff = 8, holy = 8 }

		t.eq(game.exec({ op = "results" }).run.error, nil)
		t.eq(#game.expired, 0, "nothing ran out, Sanctification's 1 s included")
		t.eq(next(game.killed), nil)

		for _, unit in ipairs({ "u1", "u2" }) do
			local visits = {}

			for name, stacks in pairs(wanted) do
				t.eq(game.buff_ext[unit].stacks[name], stacks, unit .. " " .. name)
			end

			for _, call in ipairs(game.buff_ext[unit].calls) do
				if visits[#visits] ~= call.frame then
					visits[#visits + 1] = call.frame
				end
			end

			for i = 2, #visits do
				t.ok(math.abs((visits[i] - visits[i - 1]) * 0.016 - 0.5) <= 0.016 + 1e-9, unit .. " gap " ..
					visits[i] - visits[i - 1])
			end

			t.eq(game.unkillable[unit], true)
		end

		t.eq(game.unkillable_calls[1].dots, 0, "unkillable before its first DoT")

		-- Its enemies stay unkillable until Sanctification ran out too.
		game.status_frames(1)
		t.eq(game.exec({ op = "status" }).status_load.unkillable, 2)
		game.exec({ op = "remove" })

		-- With a numbers condition: refused, as dots is.
		game = new_game(t, { path_r = true })
		add_psykhanium(game, {})
		add_status_world(game)
		game.exec({ op = "install" })
		reply = game.exec({ op = "start", pattern = { "d", "n" }, conditions = { d = { status = "dots7" }, n = { numbers = true } } })
		t.eq(reply.error, "status: the dots7 load's damage would stop a numbers condition's hits: not in one run")
		game.exec({ op = "remove" })
	end },

	{ "census: swaps on MinionBuffExtension count the server's silent renewals and log its buff RPCs, whose shadow timer_check passes; remove restores every swap and the peer", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })

		add_timer_world(game, { census = true })

		local Census, G = game.Census, game.globals
		local originals = {}

		for _, key in ipairs({ "_check_max_stacks_cap", "refresh_duration_of_stacking_buff", "add_duration_of_stacking_buff",
			"_add_rpc_synced_buff", "_remove_rpc_synced_buff" }) do
			originals[key] = Census[key]
		end

		local before = { WM = G.CLASS.HudElementWorldMarkers.update, UIManager = G.CLASS.UIManager.update,
			r_update = game.runtime.update, r_draw = game.runtime.draw }

		game.exec({ op = "install" })

		-- On: five swaps on the class (class() copies a base class's methods, so the subclass's).
		local reply = game.exec({ op = "census", on = true })

		t.eq(#reply.swaps, 5)

		for _, line in ipairs(reply.swaps) do
			t.ok(line:find(": installed$"), line)
		end

		for key, original in pairs(originals) do
			t.ok(Census[key] ~= original, key .. " swapped")
		end

		-- Chordclaw Bleed held at its cap of 18 on u1 (refreshes at 18), then a re-add at the cap (no
		-- RPC) and an add_duration, then its drain; Bleed at 4 on u2 for 0.3 s, then its drain; a buff no
		-- indicator times, and an enemy the harness did not spawn, are not logged.
		game.exec({ op = "hold", unit = 1, name = "bleed_long", count = 18, seconds = 1 })
		game.exec({ op = "hold", unit = 2, name = "bleed", count = 4, seconds = 0.3 })
		-- Skullcrusher at its cap of 8, whose renewals no client sees.
		game.exec({ op = "hold", unit = 2, name = "increase_damage_received_while_staggered", count = 8, seconds = 1 })
		game.timer_frames(30)
		game.exec({ op = "hold", unit = 1, name = "bleed_long", add = 1 })
		game.exec({ op = "hold", unit = 1, name = "bleed_long", add_duration = 1 })
		game.timer_frames(10)
		game.extensions.u3:add_internally_controlled_buff("taunted", game.gt)

		local stranger = Census.new("stranger")

		stranger:add_internally_controlled_buff("bleed", game.gt)
		game.timer_frames(1500)

		local answer = game.exec({ op = "census", on = false })
		local long, short = answer.templates.bleed_long, answer.templates.bleed

		t.eq(long.rpc_adds, 18)
		t.eq(long.rpc_removes, 18)
		t.eq(long.cap_refreshes, 1, "the re-add at the cap")
		t.same(long.refreshed_at, { ["18"] = long.applier_refreshes + 1 }, "every renewal at 18")
		t.ok(long.applier_refreshes >= 2, "the hold's refreshes")
		t.eq(long.add_durations, 1)
		t.eq(short.rpc_adds, 4)
		t.eq(short.rpc_removes, 4)
		t.eq(answer.templates.taunted, nil, "not a timed indicator's")
		t.ok(answer.longest_dt > 1 / 30 - 1e-9 and answer.longest_dt < 1 / 30 + 1e-9, "the longest frame")
		t.eq(answer.error, nil)

		-- Off: the census's swaps restored, the others kept.
		for key, original in pairs(originals) do
			t.eq(Census[key], original, key .. " restored")
		end

		t.ok(G.CLASS.UIManager.update ~= before.UIManager, "install's swaps stay")

		-- The dump: the events in order, and the shadow passes: a client at no latency counts within its
		-- bounds, a miss only after a renewal it was not told of.
		local Check = dofile(t.root .. "tests/Healthbars/tools/timer_check.lua")
		local chunks, from = {}, 1

		repeat
			local dump = game.exec({ op = "timer_dump", part = "census", from = from, count = 20 })
			local fn = assert(loadstring(dump.lua))

			setfenv(fn, { math = math })
			chunks[#chunks + 1] = fn()
			from = dump.to + 1
		until not dump.more

		t.ok(#chunks > 1, "in chunks")

		local census = Check.load(chunks).census

		t.eq(#census.events, answer.events)

		for i = 2, #census.events do
			t.ok(census.events[i].t >= census.events[i - 1].t, "in order")
		end

		local report = Check.run(Check.load(chunks))
		local shadow = report.shadow

		t.eq(report.n_failures, 0, table.concat(Check.lines(report, 10), "\n"))
		t.ok(shadow.checked > 50, "checked " .. shadow.checked)
		t.ok(shadow.unknown > 0, "Skullcrusher at its silent point: unknown")

		-- A server whose removals come 0.5 s later than its stream says fails the shadow.
		for _, chunk in ipairs(chunks) do
			for _, event in ipairs(chunk.events) do
				if event[5] == 2 then
					event[1] = event[1] + 0.5
				end
			end
		end

		t.ok(Check.run(Check.load(chunks)).shadow.failed > 0, "late removals")

		-- remove restores every swap and the peer, the census's included when it is on.
		game.exec({ op = "census", on = true })
		game.exec({ op = "peer", peer = "client" })

		local said = {}

		for _, line in ipairs(game.exec({ op = "remove" })) do
			said[line] = true
		end

		t.ok(said["census: off"], "census off")
		t.ok(said["peer: back to the buff extensions' own"], "peer reset")
		t.ok(said["MinionBuffExtension._check_max_stacks_cap: restored"], "census swaps")

		for key, original in pairs(originals) do
			t.eq(Census[key], original, key)
		end

		t.eq(G.CLASS.HudElementWorldMarkers.update, before.WM)
		t.eq(G.CLASS.UIManager.update, before.UIManager)
		t.eq(game.runtime.update, before.r_update)
		t.eq(game.runtime.draw, before.r_draw)
		t.eq(#game.exec({ op = "status" }).swaps, 0)
		t.eq(game.exec({ op = "status" }).timer.peer, nil)

		-- Refused as a client.
		G.Managers.state.game_session.is_server = function()
			return false
		end
		t.ok(game.exec({ op = "census", on = true }).error:find("only as host", 1, true))
	end },

	{ "census shadow: an add that comes later moves the end, so a number is judged only from the last add or renewal before the removal on", function(t)
		local game = new_game(t, { path_r = true, no_switch = true })

		add_timer_world(game, { census = true })
		game.exec({ op = "install" })
		game.exec({ op = "census", on = true })

		-- Empyric Shock (a 10 s window, 5 at most) added below its cap at 0, 1 s and 8 s, as the timer
		-- session's census saw a tester's hits do: each add is an RPC and moves the window's start
		-- (refresh_duration_on_stack), so the debuff ends 10 s after the last. The first add's "10" is
		-- right for what a client was told then; the removal 18 s later is not its error.
		local name = "psyker_force_staff_quick_attack_debuff"

		local function add()
			local reply = game.exec({ op = "hold", unit = 1, name = name, add = 1 })

			t.eq(reply.error, nil, "the add")
		end

		-- 60 and 415 frames of TIMER_DTS (about 0.017 s on average): about 1 s and 8 s; then past the end.
		local first = game.gt

		add()
		game.timer_frames(60)
		add()
		game.timer_frames(415)

		local last = game.gt

		add()
		game.timer_frames(720)

		local answer = game.exec({ op = "census", on = false })

		t.eq(answer.templates[name].rpc_adds, 3)
		t.eq(answer.templates[name].rpc_removes, 3)

		local Check = dofile(t.root .. "tests/Healthbars/tools/timer_check.lua")
		local chunks, from = {}, 1

		repeat
			local dump = game.exec({ op = "timer_dump", part = "census", from = from })
			local fn = assert(loadstring(dump.lua))

			setfenv(fn, { math = math })
			chunks[#chunks + 1] = fn()
			from = dump.to + 1
		until not dump.more

		local report = Check.run(Check.load(chunks))
		local shadow = report.shadow

		t.eq(report.n_failures, 0, table.concat(Check.lines(report, 10), "\n"))
		-- The intervals before the last add (every 0.1 s) are not judged; the 10 s window after it is.
		local before = (last - first) / 0.1

		t.ok(last - first > 7 and last - first < 9, "the last add " .. (last - first) .. " s after the first")
		t.ok(math.abs(shadow.later - before) <= 2, "renewed later " .. shadow.later .. ", about " .. before)
		t.ok(shadow.checked >= 95 and shadow.checked <= 102, "checked " .. shadow.checked)
		t.eq(shadow.after_silent, 0)
		t.ok(table.concat(Check.lines(report), "\n"):find("renewed later " .. shadow.entries[1].later, 1, true),
			"the per-entry line")

		-- Removals 0.5 s later than the stream says still fail it.
		for _, chunk in ipairs(chunks) do
			for _, event in ipairs(chunk.events) do
				if event[5] == 2 then
					event[1] = event[1] + 0.5
				end
			end
		end

		t.ok(Check.run(Check.load(chunks)).shadow.failed > 0, "late removals")
	end },
}
