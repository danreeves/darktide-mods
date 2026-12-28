-- Runs one Healthbars marker outside the game: a world-marker template's on_enter and
-- update_function, on a widget built from the template's own definition, for one enemy whose
-- health the test controls. Frames are driven by hand with driver:update(dt). The template is
-- 998ccc2's HealthbarMarker.lua, frozen (fixtures/legacy/HealthbarMarker_998ccc2.lua), unless the
-- test names another marker file; it runs the mod's status engine and layout, which it loads.
--
-- The status indicator tests (support/status_parity.lua) also give it a buff extension, change
-- settings, per-enemy features and the Psykhanium's full-debug flag the way Healthbars.lua does,
-- drive the Stagger sources, and run boss bar indicators: the mod's own (its HealthbarsCore.lua),
-- or those of another marker file the test names (boss_path); the poll schedule tests add more
-- markers of the same template (add_marker).
--
-- Driver:update, Driver:update_marker and Driver:update_boss allocate nothing themselves (one
-- ui_renderer table per driver; update_boss once the boss bars' module is loaded, which
-- boss_widget does), so a test can measure what the marker file allocates.
--
-- The twin of test_r_parity.lua also runs the widget's logic pass (Driver:draw_logic), which draws
-- the damage numbers, the DPS report and the info label through UIRenderer.draw_text; the driver's
-- stand-in of it records a copy of every call as the HUD renderer would make it (driver.texts), and
-- the host's hit information comes from the health extension (Driver:set_last_hit).

local Driver = {}
Driver.__index = Driver

local BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = {},
}

-- The marker's template by default: 998ccc2's marker file, the last with the world-marker template.
local TEMPLATE_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
-- The boss bar indicators' by default: the mod's own.
local BOSS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua"

-- The unit's game object, for its shield fields.
local GAME_OBJECT_ID = 7

local DEFAULT_FEATURES = {
	enabled = true,
	show_healthbar = true,
	show_damage_numbers = false,
	show_dps = false,
	show_info_label = false,
	info_label_content = "armour_type",
	show_dots = false,
	show_debuffs = false,
}

-- The per-unit caches Healthbars.lua creates at load (new_marker_cache, Healthbars.lua:89-105).
local function new_marker_cache()
	return setmetatable({}, { __mode = "k" })
end

-- 998ccc2's marker file, or `text` made of it, with bars `width` UI units wide, as a text: everything it
-- derives from the bar's width (the bar's passes, the texts' left end, the slots' grid) follows its one
-- constant.
function Driver.wider(root, width, text)
	if not text then
		local file = assert(io.open(root .. TEMPLATE_PATH, "rb"))

		text = file:read("*a"):gsub("\r\n", "\n")
		file:close()
	end

	local wide, n = text:gsub("\nlocal BAR_WIDTH = 120\n", string.format("\nlocal BAR_WIDTH = %.17g\n", width))

	assert(n == 1, "the frozen marker file's BAR_WIDTH")

	return wide
end

-- options:
--   settings      = { setting_id = value }      -- mod:get values
--   features      = { show_dps = true, ... }     -- the breed's per-enemy features
--   max_health    = number                      -- the unit's own max health (default 1500)
--   breed_health  = number                      -- the difficulty manager's base value (default 1000)
--   damage        = number                      -- damage taken before the marker exists
--   shield        = { health, max }             -- the unit has a shield, read from its game object
--   game_modules  = { path, ... }               -- game files to run instead of their stand-ins
--                                                  (Env.new's game_modules), e.g. the real
--                                                  HudHealthBarLogic
--   template_path = path                        -- the marker file to run, relative to the repository
--                                                  root (default: 998ccc2's, frozen)
--   boss_path     = path                        -- the file whose boss bar indicators
--                                                  boss_widget, update_boss and boss_module run
--                                                  (default: the mod's HealthbarsCore.lua), loaded
--                                                  in the same environment at its first use; the
--                                                  template_path file runs both as one module
--   sources       = { path = text }             -- Env.new's sources: text that runs instead of a file
--   bar_width     = number                      -- 998ccc2's marker with bars this wide instead of its
--                                                  120, in UI units (Driver.wider): what the mod's
--                                                  healthbar_width_scale has to look like
--   breed         = table                       -- the unit's breed (default: a Scab Rager without
--                                                  an armour type)
--   buff_extension = table                      -- the unit's buff_system extension (default: none)
--   full_debug    = true                        -- the Psykhanium's full-debug flag
--   localize      = { key = text }              -- what Localize returns (Env.new's localize)
function Driver.new(t, options)
	options = options or {}

	local Env = t.Env
	-- UIRenderer.draw_text as the HUD renderer runs it at a scale of 1 with no start layer
	-- (scripts/managers/ui/ui_renderer.lua:387-443, 1064-1073): UIResolution.scale_vector floors x
	-- and y above 0 at 1 and leaves z alone (ui_resolution.lua:23-39), and the colour's alpha is
	-- multiplied by the render settings' alpha, its RGB by the intensity. The marker reuses its
	-- position and colour tables between calls, so the values are copied.
	local texts = {}
	local modules = {
		["scripts/managers/ui/ui_renderer"] = {
			draw_text = function(ui_renderer, text, font_size, font_type, position, size, color)
				local render_settings = ui_renderer.render_settings
				local A = render_settings.alpha_multiplier
				local I = render_settings.color_intensity_multiplier
				local x, y = position[1], position[2]

				texts[#texts + 1] = {
					text = text,
					font_size = font_size,
					x = x > 0 and math.max(x, 1) or x,
					y = y > 0 and math.max(y, 1) or y,
					z = position[3],
					color = { color[1] * A, color[2] * I, color[3] * I, color[4] * I },
				}
			end,
		},
	}
	local sources = options.sources

	if options.bar_width then
		sources = {}

		for path, text in pairs(options.sources or {}) do
			sources[path] = text
		end

		sources[TEMPLATE_PATH] = Driver.wider(t.root, options.bar_width, sources[TEMPLATE_PATH])
	end

	local env = Env.new({ settings = options.settings or {}, game_modules = options.game_modules,
		sources = sources, modules = modules, localize = options.localize })
	local G = env.G
	local breed = options.breed or BREED
	local template_path = options.template_path or TEMPLATE_PATH
	local colors = dofile(env.root .. "tests/Healthbars/fixtures/status_colors.lua")

	env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

	local template = env:load(template_path)
	local features = {}

	for k, v in pairs(DEFAULT_FEATURES) do
		features[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	env.mod._healthbar_breed_features = { [breed.name] = features }

	-- The per-unit caches Healthbars.lua creates at load.
	for _, name in ipairs({ "_custom_marker_units", "_last_hit_time", "_last_hit_weakspot", "_last_hit_was_critical",
		"_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
		env.mod[name] = new_marker_cache()
	end

	-- What Healthbars.lua sets at load: the icons, the colours (refresh_colors) and the Psykhanium's
	-- full-debug flag (current_psykhanium_behavior).
	env.mod.textures = colors.textures
	env.mod.colors = colors.colors(env.settings.warpfire_color_option, env.settings.sanctification_color_option)
	env.mod._psykhanium_full_debug_display = options.full_debug == true

	local health = {
		alive = true,
		max = options.max_health or 1500,
		damage = options.damage or 0,
		max_reads = 0,
		-- Calls per getter. On a client each of these reads game-session fields.
		reads = { damage_taken = 0, total_damage_taken = 0, current_health_percent = 0 },
	}
	local health_extension = {
		is_alive = function()
			return health.alive
		end,
		current_health_percent = function()
			health.reads.current_health_percent = health.reads.current_health_percent + 1

			return math.max(0, 1 - health.damage / health.max)
		end,
		-- Both health extensions cap the total at the unit's health
		-- (health_extension.lua:98-100, husk_health_extension.lua:75-79).
		total_damage_taken = function()
			health.reads.total_damage_taken = health.reads.total_damage_taken + 1

			return math.min(health.max, health.damage)
		end,
		-- The host's own damage counter is not capped (health_extension.lua:94-96).
		damage_taken = function()
			health.reads.damage_taken = health.reads.damage_taken + 1

			return health.damage
		end,
		max_health = function()
			health.max_reads = health.max_reads + 1

			return health.max
		end,
		-- The host's hit information (Driver:set_last_hit), as health_extension.lua:173-186 keeps it.
		last_damaging_unit = function()
			return health.last_unit
		end,
		last_hit_zone_name = function()
			return health.last_zone
		end,
		was_hit_by_critical_hit_this_render_frame = function()
			return health.critical
		end,
	}

	G.Managers.state.difficulty = {
		get_minion_max_health = function()
			return options.breed_health or 1000
		end,
	}

	local unit = "enemy"

	env.units[unit] = {
		unit_data_system = {
			breed = function()
				return breed
			end,
		},
		buff_system = options.buff_extension,
	}
	G.ALIVE[unit] = 1
	G.HEALTH_ALIVE[unit] = true

	-- A shield is read from the unit's game object, as get_minion_shield_health in
	-- 998ccc2's HealthbarMarker.lua does.
	if options.shield then
		env.units[unit].shield_system = {}
		env.game_objects[GAME_OBJECT_ID] = {
			shield_health = options.shield[1],
			shield_max_health = options.shield[2],
		}
		G.Managers.state.game_session = {
			game_session = function()
				return "game_session"
			end,
		}
		G.Managers.state.unit_spawner = {
			game_object_id = function(_, some_unit)
				return some_unit == unit and GAME_OBJECT_ID or nil
			end,
		}
	end

	local definition = template.create_widget_defintion(template, "pivot")
	local widget = {
		visible = true,
		alpha_multiplier = 0,
		content = Env.deep_clone(definition.content),
		style = Env.deep_clone(definition.style),
		passes = definition.passes,
	}
	local marker_template = Env.deep_clone(template)
	local marker = { id = 1, type = template.name, unit = unit, widget = widget, template = marker_template, draw = true,
		update = true }
	local boss_path = options.boss_path or BOSS_PATH
	local driver = setmetatable({
		env = env,
		G = G,
		module = template,
		template_path = template_path,
		boss_path = boss_path,
		-- The boss bars' module: the marker's own when both are one file, else loaded at its first use
		-- (Driver:boss_module).
		boss = boss_path == template_path and template or false,
		status_colors = colors,
		full_debug = options.full_debug == true,
		template = marker_template,
		widget = widget,
		content = widget.content,
		marker = marker,
		health = health,
		health_extension = health_extension,
		features = features,
		breed = breed,
		unit = unit,
		t = 0,
		-- The update function's renderer, with the fields a stand-in needs; dt is set on every update.
		ui_renderer = { dt = 0, scale = 1, inverse_scale = 1 },
		-- Draw_logic's renderer and the calls of its draw_text stand-in.
		draw_renderer = { dt = 0, scale = 1, render_settings = { alpha_multiplier = 1, color_intensity_multiplier = 1 } },
		texts = texts,
	}, Driver)

	health.last_unit = nil
	health.last_zone = nil
	health.critical = false

	-- During its own init the health extension isn't registered yet, so a fresh enemy's marker
	-- sees none; one created later (a resync) sees it.
	if options.damage then
		env.units[unit].health_system = health_extension
	end

	marker_template.on_enter(widget, marker, marker_template)
	env.units[unit].health_system = health_extension

	return driver
end

function Driver:update(dt)
	self.t = self.t + dt
	-- Managers.time:time("gameplay"), which the Stagger source reads.
	self.env.t = self.t

	local ui_renderer = self.ui_renderer

	ui_renderer.dt = dt
	self.template.update_function(nil, ui_renderer, self.widget, self.marker, self.template, dt, self.t)
end

function Driver:frames(count, dt)
	for _ = 1, count do
		self:update(dt)
	end
end

-- The widget's logic pass, as the world-marker element's draw runs it after the update: for a
-- visible widget of a marker in view (UIWidget.draw skips an invisible one, the element a marker
-- not drawn; scripts/managers/ui/ui_widget.lua:482-484; hud_element_world_markers.lua:596-614).
-- The marker sits on pixel (X, Y) as the k-th marker drawn (from 0), at a HUD scale of 1 and a
-- distance fade of 1, so the pass is placed in UIWidget's order: left-aligned on the pivot,
-- vertically centred on it, then moved by the style's offset (ui_widget.lua:240-256, 600-620); its
-- layer is the pivot's (3) plus 10 per marker before it (hud_element_world_markers.lua:603-606).
-- The calls go to driver.texts, which is emptied first. Returns whether the pass ran.
function Driver:draw_logic(dt, X, Y, k)
	local texts = self.texts

	for i = #texts, 1, -1 do
		texts[i] = nil
	end

	local widget = self.widget

	if not (widget.visible and self.marker.draw) then
		return false
	end

	-- The logic pass, its style and its function as the widget holds them (UIWidget.create_definition
	-- gives a pass with a style and a value their ids; ui_widget.lua:203-224).
	local pass = widget.passes[1]
	local style = widget.style[pass.style_id]
	local offset = style.offset
	local ui_renderer = self.draw_renderer

	ui_renderer.dt = dt
	ui_renderer.render_settings.alpha_multiplier = 1 * widget.alpha_multiplier

	local layer = math.min(k * 10, 300)
	local position = { X + offset[1], (Y + (0 - style.size[2]) / 2) + offset[2], (3 + layer) + offset[3] }

	widget.content[pass.value_id](pass, ui_renderer, style, widget.content, position, style.size)

	return true
end

-- The host's hit information on the health extension: the last damaging unit (false clears it),
-- its hit zone and whether the hit was critical, as damage.lua:238-240 and
-- health_extension.lua:173-186 set them. The critical flag holds for the render frame.
function Driver:set_last_hit(unit, zone, critical)
	local health = self.health

	health.last_unit = unit or nil
	health.last_zone = zone
	health.critical = critical == true
end

-- Another marker of the same template in this environment, for a unit `unit` of the same breed
-- with the same health and buff extension, as the world-marker element adds one (a copy of the
-- template, a widget from its definition, on_enter). Driver:update runs only the first marker;
-- Driver:update_marker runs this one.
function Driver:add_marker(unit)
	local env, G, module = self.env, self.G, self.module
	local first = env.units[self.unit]
	local definition = module.create_widget_defintion(module, "pivot")
	local widget = {
		visible = true,
		alpha_multiplier = 0,
		content = env.deep_clone(definition.content),
		style = env.deep_clone(definition.style),
		passes = definition.passes,
	}
	local marker_template = env.deep_clone(module)
	local marker = { id = unit, type = module.name, unit = unit, widget = widget, template = marker_template, draw = true,
		update = true }

	env.units[unit] = {
		unit_data_system = first.unit_data_system,
		buff_system = first.buff_system,
		health_system = self.health_extension,
	}
	G.ALIVE[unit] = 1
	G.HEALTH_ALIVE[unit] = true
	marker_template.on_enter(widget, marker, marker_template)

	return marker
end

-- The unit gets a new marker of the same template, as 998ccc2's resync gave it one after its last
-- was removed (its Healthbars.lua's add_custom_healthbar_marker): a copy of the template, a widget
-- from its definition, and on_enter with the unit's health extension in place, so the damage so far
-- is its baseline (998ccc2's HealthbarMarker.lua:866-888). Driver:update, draw_logic and the twin
-- read the new one from then on. Returns it.
function Driver:renew()
	local env, module, old = self.env, self.module, self.marker
	local definition = module.create_widget_defintion(module, "pivot")
	local widget = {
		visible = true,
		alpha_multiplier = 0,
		content = env.deep_clone(definition.content),
		style = env.deep_clone(definition.style),
		passes = definition.passes,
	}
	local marker_template = env.deep_clone(module)
	local marker = { id = old.id + 1, type = module.name, unit = self.unit, widget = widget, template = marker_template,
		draw = old.draw, update = true }

	marker_template.on_enter(widget, marker, marker_template)
	self.widget = widget
	self.content = widget.content
	self.marker = marker
	self.template = marker_template

	return marker
end

-- One update of a marker from add_marker, at the time of the last Driver:update.
function Driver:update_marker(marker, dt)
	local ui_renderer = self.ui_renderer

	ui_renderer.dt = dt
	marker.template.update_function(nil, ui_renderer, marker.widget, marker, marker.template, dt, self.t)
end

-- Time passes without updates, as while the HUD hides the world markers.
function Driver:skip(seconds)
	self.t = self.t + seconds
end

function Driver:damage(amount)
	self.health.damage = self.health.damage + amount
end

-- Health comes back (Havoc heals, the daemonhost mutator); damage does not go below 0.
function Driver:heal(amount)
	self.health.damage = math.max(0, self.health.damage - amount)
end

-- The shield's current health; nil makes the read invalid (no game object field).
function Driver:set_shield(health)
	self.env.game_objects[GAME_OBJECT_ID].shield_health = health
end

-- The enemy dies: its health reaches 0 and it leaves HEALTH_ALIVE.
function Driver:kill()
	self.health.damage = self.health.max
	self.health.alive = false
	self.G.HEALTH_ALIVE[self.unit] = nil
end

-- A settings revision without a setting change (Healthbars.lua's on_settings_reset and
-- on_game_state_changed): the settings cache and revision of the marker's module and, when it is
-- another, of the boss bars' module.
function Driver:revision()
	self.module.on_settings_changed()

	local boss = self.boss

	if boss and boss ~= self.module then
		boss.on_settings_changed()
	end
end

-- A setting changes, in the order of Healthbars.lua's on_setting_changed (1212-1234): the value
-- (mod:set without notify), the marker template's cache and revision (and the boss bars' module's,
-- Driver:revision), the colours (refresh_colors), the Psykhanium flags (here the driver's own
-- full-debug flag), and for "stagger" fresh Stagger caches. The per-enemy features are the
-- driver's own (set_feature), so cache_breed_features does not run.
function Driver:set(setting_id, value)
	local env = self.env
	local mod = env.mod

	env.settings[setting_id] = env.deep_clone(value)
	self:revision()
	mod.colors = self.status_colors.colors(env.settings.warpfire_color_option,
		env.settings.sanctification_color_option)
	mod._psykhanium_full_debug_display = self.full_debug

	if setting_id == "stagger" then
		mod._stagger_end_times = new_marker_cache()
		mod._estimated_stagger_start_times = new_marker_cache()
		mod._estimated_stagger_states = new_marker_cache()
	end
end

-- A per-enemy feature of the unit's breed (show_dots, show_debuffs, show_info_label, ...).
function Driver:set_feature(name, value)
	self.features[name] = value
end

-- The Psykhanium's full-debug flag, without a settings revision (the world markers' init hook,
-- Healthbars.lua:1316-1328).
function Driver:set_full_debug(on)
	self.full_debug = on == true
	self.env.mod._psykhanium_full_debug_display = self.full_debug
end

-- The unit's buff extension, or none (nil).
function Driver:set_buff_extension(extension)
	self.env.units[self.unit].buff_system = extension
end

-- The Stagger sources the template reads:
--   "end", seconds    -- the host's stagger end time, `seconds` from now (mod._stagger_end_times)
--   "blackboard", n   -- BLACKBOARDS[unit].stagger.num_triggered_staggers = n; false removes it
--   "estimate", state -- a client's estimate starts now, with the base layer in `state` (the start
--                        time, the state, and mod._animation_events_available for 998ccc2's file)
--   "anim_state", state -- the base layer's state changes
function Driver:stagger(kind, value)
	local env, G, mod, unit = self.env, self.G, self.env.mod, self.unit

	if kind == "end" then
		mod._stagger_end_times[unit] = self.t + value
	elseif kind == "blackboard" then
		G.BLACKBOARDS = value and { [unit] = { stagger = { num_triggered_staggers = value } } } or nil
	elseif kind == "estimate" then
		local driver = self

		mod._animation_events_available = true
		mod._estimated_stagger_start_times[unit] = self.t
		mod._estimated_stagger_states[unit] = nil
		self.anim_state = value
		G.Unit.has_animation_state_machine = function()
			return true
		end
		G.Unit.animation_get_state = function()
			return { driver.anim_state }, 1
		end
	elseif kind == "anim_state" then
		self.anim_state = value
	else
		error("Driver:stagger: unknown kind " .. tostring(kind), 2)
	end

	return env
end

-- Another unit of `breed` with the buff extension `extension`, alive, for a boss target of its own
-- (support/status_parity.lua's boss_units). It has no marker.
function Driver:add_unit(unit, breed, extension)
	self.env.units[unit] = {
		unit_data_system = {
			breed = function()
				return breed
			end,
		},
		buff_system = extension,
	}
	self.G.ALIVE[unit] = 1
	self.G.HEALTH_ALIVE[unit] = true
end

-- An add_unit unit dies ("kill": HEALTH_ALIVE cleared), leaves the game ("despawn": ALIVE too) or
-- gets the buff extension `extension` or none ("buff_extension").
function Driver:unit_event(unit, kind, extension)
	if kind == "kill" then
		self.G.HEALTH_ALIVE[unit] = nil
	elseif kind == "despawn" then
		self.G.HEALTH_ALIVE[unit] = nil
		self.G.ALIVE[unit] = nil
	elseif kind == "buff_extension" then
		self.env.units[unit].buff_system = extension
	else
		error("Driver:unit_event: unknown kind " .. tostring(kind), 2)
	end
end

-- The unit leaves the game: it is no longer ALIVE (kill only ends its health).
function Driver:despawn()
	self.G.ALIVE[self.unit] = nil
	self.G.HEALTH_ALIVE[self.unit] = nil
end

-- The module whose boss bar indicators the driver runs (boss_path's), loaded in this environment at
-- the first call when it is not the marker's own. It loads the status engine and the layout again,
-- so it has an engine of its own (its get_status), which its boss states use.
function Driver:boss_module()
	local boss = self.boss

	if not boss then
		boss = self.env:load(self.boss_path)
		self.boss = boss
	end

	return boss
end

-- A boss bar indicator widget built from the boss bars' module's definition for a bar `bar_width`
-- wide whose centre is at `center_x`. options: offset = the widget's offset (another mod's rows),
-- styles = false for a widget without styles (the lifecycle stubs), scenegraph = the definition's
-- node (the current file's third argument, which the oracle's has not: Darktide 1.14's on-demand
-- bars).
function Driver:boss_widget(bar_width, center_x, options)
	options = options or {}

	local definition = self:boss_module().create_vanilla_boss_indicator_definition(bar_width, center_x,
		options.scenegraph)

	return {
		visible = true,
		content = self.env.deep_clone(definition.content),
		style = options.styles == false and {} or self.env.deep_clone(definition.style),
		passes = definition.passes,
		offset = options.offset,
		scenegraph_id = definition.scenegraph_id,
	}
end

function Driver:update_boss(widget, target, dt)
	self:boss_module().update_vanilla_boss_indicator(widget, target, dt)
end

-- The marker file and the boss bars' run again in the same environment, as DMF's reload does; the
-- boss bar indicators then run the new module's functions (the marker keeps its own template copy).
-- One file runs again once.
function Driver:reload_module()
	local module = self.env:load(self.template_path)

	self.module = module

	if self.boss_path == self.template_path then
		self.boss = module
	elseif self.boss then
		self.boss = self.env:load(self.boss_path)
	end
end

return Driver
