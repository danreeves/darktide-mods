-- A boss HUD for the tests: the game's own HudElementBossHealth
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua with its definitions and settings,
-- and the game's HudHealthBarLogic, UIWidget (its definitions and widgets), EventManager and table
-- utilities), run from a copy of the game's source through Env.new's game_modules, with Healthbars
-- loaded into the same environment and its hooks on the element dispatched as DMF does. No file of
-- the game is in this repository: without a copy the tests that use this world are skipped
-- (t.need_game_source).
--
-- What the element finds here are stand-ins, each for what the element or the mod calls on it
-- (found by running the element, each citing the game line that calls it):
--   * HudElementBase: the repository's stand-in (support/game_modules.lua) plus _create_widget
--     (hud_element_base.lua:46-54), draw through _draw_widgets (:229-248), as the boss element's own
--     draw reaches its groups through them (hud_element_boss_health.lua:76-84, 388-407), and an
--     update that records nothing (:211-223). Like the shared stand-in, these are a few lines of
--     trivial behaviour written for the world, not the game's file, whose init and draw would need
--     stand-ins of the renderer, the scenegraph and the sequence animator instead.
--   * UIWidget: the game's file, with a draw that records the widget instead of drawing it
--     (ui_widget.lua:712-749), and stand-ins for what only its draw and its passes read (UIPasses,
--     whose init keeps no data, UIScenegraph, UIAnimation, InputDevice).
--   * Grudge mark templates: three of the game's names (grudge_marks_templates.lua builds 35 from
--     base_grudge_marks_templates.lua and live_event_saints_grudge_grudge_marks_templates.lua);
--     the element scans them per bar per frame (hud_element_boss_health.lua:595-604).
--   * Managers.state.game_mode: game_mode_name() (hud_element_boss_health.lua:89; Healthbars.lua's
--     Psykhanium check) and game_mode():extension(name), nil: no Havoc (:516).
--   * Managers.state.difficulty:get_minion_max_health(breed_name) (:144): the unit's own max health,
--     so no name gets the "weakened" prefix (:146-149).
--   * Each boss unit's extensions: unit_data_system:breed() (:99); boss_system: display_name()
--     (:137), is_empowered() false (:146, 150), boss_is_depleted_interrupter() false (:325);
--     health_system: max_health() (:140), current_health_percent() (:291); buff_system: a fake buff
--     extension (support/fake_buff_extension.lua) of its own, which also answers
--     has_buff_using_buff_template (:596); toughness_system only when asked for (:171, 326).
--   * Managers.ui:get_hud() and its spectator HUD, for Healthbars' teardown (Healthbars.lua's
--     hud_elements).
--
-- DMF's hooks: Healthbars' hook_safe handlers on HudElementBossHealth run after the method, in the
-- order the mod registered them, while the mod is enabled (dmf/scripts/mods/dmf/modules/core/
-- hooks.lua:164-206), with errors raised (DMF would log them) so a test fails on one; with the
-- `protect` option they run protected, as DMF runs them (hooks.lua:181-186, safe_calls.lua:66-72),
-- and their errors go to world.errors. Its
-- hook_require on the definitions runs when the element's file requires them and, for a mod loaded
-- later (a reload), at once on the loaded table, as DMF's does.
--
-- BossWorld.new(t, options) needs the game source (it skips the test otherwise). Options:
--   settings  = settings over the mod's defaults
--   mode      = the game mode's name (default "coop_complete_objective")
--   spectator = true: a spectator HUD with its own element as well
--   recolor   = { lines = r, columns = c }: groups appended to every element as Recolor Boss Health
--               Bars has them (deep copies of the double bar's left and right definitions; bar b,
--               counted from 0 in rows of c, at x -/+335 per column pair and y 55 per row, groups 2
--               and 3 being vanilla's own), and _max_health_bars raised to r * c
--   max_bars  = the element's _max_health_bars (another mod's setting; default the game's)
--   throttle  = k: elements update every k-th frame with the frames' summed dt (UIThrottle), and
--               draw every frame (world.updated: whether the last frame updated them)
--   protect   = true: the hooks run protected (see above)
--   size_extra = false: Healthbars loads while the boss health settings have no size_extra (the
--               on-demand bars' size, new in Darktide 1.14), which vanilla's own definitions of
--               1.14.2 read, so it is taken away for Healthbars' load only
--   name_width = function(text, style): the drawn width of a boss name, through
--               UIRenderer.styled_text_size, which the stand-in renderer module of the marker file
--               then has (ui_renderer.lua:1152-1179 returns the width first); it may throw or return
--               anything. Without it the module has no styled_text_size, so the top bars keep their
--               two rows, as before Healthbars measured the names
--
-- world.created[name] counts the widgets every element made under that name; world.measures lists
-- the mod's name measurements ({ text =, font_size =, renderer = }) in order.

local BossWorld = {}

BossWorld.__index = BossWorld

local BOSS_DIR = "scripts/ui/hud/elements/boss_health/"

BossWorld.ELEMENT_PATH = BOSS_DIR .. "hud_element_boss_health"
BossWorld.DEFINITIONS_PATH = BOSS_DIR .. "hud_element_boss_health_definitions"
BossWorld.SETTINGS_PATH = BOSS_DIR .. "hud_element_boss_health_settings"

-- The game's files the world runs.
BossWorld.GAME_MODULES = {
	BossWorld.ELEMENT_PATH,
	BossWorld.DEFINITIONS_PATH,
	BossWorld.SETTINGS_PATH,
	BOSS_DIR .. "hud_element_boss_toughness_settings",
	BOSS_DIR .. "hud_element_boss_name_settings",
	"scripts/ui/hud/elements/hud_health_bar_logic",
	"scripts/ui/default_pass_values",
	"scripts/ui/default_pass_styles",
}

-- Three of the game's grudge mark templates (names only; base_grudge_marks_templates.lua).
BossWorld.GRUDGE_TEMPLATES = {
	{ name = "grudge_mark_life_steal", buff_name = "grudge_mark_life_steal",
		loc_string = "loc_grudge_marks_life_steal" },
	{ name = "grudge_mark_stagger_immunity", buff_name = "grudge_mark_stagger_immunity",
		loc_string = "loc_grudge_marks_stagger_immunity" },
	{ name = "grudge_mark_health_regeneration", buff_name = "grudge_mark_health_regeneration",
		loc_string = "loc_grudge_marks_health_regeneration" },
}

-- Breeds with what the element and Healthbars read (scripts/settings/breed/breeds/, game 1.14.2).
-- boss_health_bar_priority: only the twins (5) and the ritual daemonhost (10) set it; the captains
-- and twins set ignore_weakened_boss_name.
local function breed(name, tags, extra)
	local result = { name = name, display_name = "loc_breed_display_name_" .. name, tags = tags,
		hit_zone_weakspot_types = {} }

	for k, v in pairs(extra or {}) do
		result[k] = v
	end

	return result
end

BossWorld.BREEDS = {
	-- chaos_plague_ogryn_breed.lua, chaos_beast_of_nurgle_breed.lua, chaos_spawn_breed.lua
	plague_ogryn = breed("chaos_plague_ogryn", { minion = true, monster = true }),
	beast_of_nurgle = breed("chaos_beast_of_nurgle", { minion = true, monster = true }),
	chaos_spawn = breed("chaos_spawn", { minion = true, monster = true }),
	-- renegade_captain_breed.lua:46
	captain = breed("renegade_captain", { minion = true, captain = true }, { ignore_weakened_boss_name = true }),
	-- renegade_twin_captain_breed.lua:30, 44
	twin = breed("renegade_twin_captain", { minion = true, captain = true },
		{ boss_health_bar_priority = 5, ignore_weakened_boss_name = true }),
	-- An elite: no boss bar indicators (HealthbarMarker.lua's boss breed check).
	executor = breed("renegade_executor", { minion = true, elite = true }),
	-- A stand-in for an elite with a boss bar: Flak, so Brittleness applies, and a Weapon Malfunction
	-- breed (HealthbarsStatus.lua:261-277). No boss of 1.14.2 can show Weapon Malfunction, so this is
	-- the only way to the registry's 15 indicators on one bar.
	jammed_gunner = breed("renegade_gunner", { minion = true, elite = true },
		{ armor_type = "armored", trigger_boss_health_bar_on_aggro = true }),
}

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

-- Recolor Boss Health Bars' spacing (x per column pair, y per row).
local RECOLOR_X, RECOLOR_Y = 335, 55

local function merge(base, over)
	local result = {}

	for k, v in pairs(base or {}) do
		result[k] = v
	end

	for k, v in pairs(over or {}) do
		result[k] = v
	end

	return result
end

-- The boss world's UIWidget (the game's own, with a draw that records) and HudElementBase (the
-- repository's stand-in with what the boss element also calls).
local function install_ui_stand_ins(world, env)
	local shared = dofile(env.root .. "tests/Healthbars/support/game_modules.lua")

	-- What the game's ui_widget.lua requires, for the parts the world runs (create_definition,
	-- add_definition_pass, init): the pass defaults are the game's; a pass's init (ui_widget.lua:19)
	-- keeps no data; the scenegraph, animations and input device are read only by draw.
	env.modules["scripts/managers/ui/ui_passes"] = function()
		local pass = {
			init = function()
				return nil
			end,
		}

		return setmetatable({}, {
			__index = function()
				return pass
			end,
		})
	end

	for _, path in ipairs({ "scripts/managers/ui/ui_scenegraph", "scripts/managers/ui/ui_animation",
		"scripts/managers/input/input_device" }) do
		env.modules[path] = function()
			return {}
		end
	end

	env.modules["scripts/managers/ui/ui_widget"] = function(e)
		local UIWidget = e:load_game("scripts/managers/ui/ui_widget")

		-- Records the widget in world.drawn; BossWorld.drawn_passes tells which of its passes draw
		-- (ui_widget.lua:712-749 draws them).
		UIWidget.draw = function(widget, ui_renderer)
			local drawn = world.drawn

			drawn[#drawn + 1] = widget
		end

		return UIWidget
	end

	env.modules["scripts/ui/hud/elements/hud_element_base"] = function(e)
		local HudElementBase = shared["scripts/ui/hud/elements/hud_element_base"](e)
		local UIWidget = e.G.require("scripts/managers/ui/ui_widget")

		-- hud_element_base.lua:46-54. The world remembers each widget's definition, for a fresh write,
		-- and counts the widgets made per name.
		HudElementBase._create_widget = function(self, name, definition)
			local widget = UIWidget.init(name, definition)

			self._widgets_by_name[name] = widget
			widget.dirty = true
			world.definition_of[widget] = definition
			world.created[name] = (world.created[name] or 0) + 1

			return widget
		end

		-- hud_element_base.lua:211-223 updates the element's animations and scenegraph, which the world
		-- does not run. Unlike the shared stand-in it records no call: a record would keep the element,
		-- and with it its widgets, for the rest of the test.
		HudElementBase.update = function(self, dt, t, ui_renderer, render_settings, input_service)
		end

		-- hud_element_base.lua:229-237 (the renderer's begin and end pass left out).
		HudElementBase.draw = function(self, dt, t, ui_renderer, render_settings, input_service)
			render_settings.start_layer = self._draw_layer
			self:_draw_widgets(dt, t, input_service, ui_renderer, render_settings)
		end

		-- hud_element_base.lua:239-248.
		HudElementBase._draw_widgets = function(self, dt, t, input_service, ui_renderer, render_settings)
			local widgets = self._widgets

			for i = 1, #widgets do
				UIWidget.draw(widgets[i], ui_renderer)
			end
		end

		-- hud_element_base.lua:262-277 (no widget of the base list to destroy).
		HudElementBase.destroy = function(self, ui_renderer)
			self:_unregister_events()
			self.destroyed = true
		end

		return HudElementBase
	end
end

-- The units' extensions, the managers and the globals the element reads.
local function install_game(world, env)
	local G = env.G

	-- scripts/foundation/utilities/settings.lua:7-9 returns the table as it is; the settings files
	-- call it.
	G.settings = function(_, data)
		return data
	end
	-- Read by the game's table utilities (table.lua:1252).
	G.StrictNil = {}
	env:load_game("scripts/foundation/utilities/table")

	env.modules["scripts/settings/boss/grudge_marks/grudge_marks_templates"] = function()
		return BossWorld.GRUDGE_TEMPLATES
	end
	-- Required by hud_element_boss_health.lua:9; the file reads nothing of it.
	env.modules["scripts/settings/ui/ui_settings"] = function()
		return {}
	end

	local EventManager = env:load_game("scripts/managers/event/event_manager")

	G.Managers.event = EventManager:new()
	G.Managers.state.game_mode = {
		game_mode_name = function()
			return world.mode
		end,
		game_mode = function()
			return world.game_mode
		end,
	}
	world.game_mode = {
		extension = function()
			return nil
		end,
	}
	G.Managers.state.difficulty = {
		get_minion_max_health = function(_, breed_name)
			return world.max_health[breed_name] or 1000
		end,
	}
	G.Managers.ui = {
		get_hud = function()
			return world.hud
		end,
	}
end

-- A HUD that holds an element by name, as UIHud.element does (ui_hud.lua:271).
local function new_hud(elements)
	return {
		_elements = elements,
		element = function(self, name)
			return self._elements[name]
		end,
	}
end

-- DMF's dispatch of the mod's hook_safe handlers on the element's class: after the method, in the
-- order registered, while the hook and the mod are enabled.
local function dispatch(world, method)
	local Element = world.Element

	if world.originals[method] then
		return
	end

	local original = Element[method]
	local hooks = {}

	world.originals[method] = original
	world.hooks[method] = hooks
	Element[method] = function(self, ...)
		original(self, ...)

		for i = 1, #hooks do
			local hook = hooks[i]

			if hook.active and hook.mod._enabled ~= false then
				if world.options.protect then
					local ok, err = pcall(hook.fn, self, ...)

					if not ok then
						world.errors[#world.errors + 1] = err
					end
				else
					hook.fn(self, ...)
				end
			end
		end
	end
end

local function install_hooks(world, env, mod)
	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.mod == mod._name and call.kind == "hook_safe" and call.args[1] == "HudElementBossHealth" and
			not world.installed[call] then
			world.installed[call] = true
			dispatch(world, call.args[2])

			local hooks = world.hooks[call.args[2]]

			hooks[#hooks + 1] = { mod = mod, fn = call.args[3], active = true, call = call }
		elseif call.kind == "hook" and call.args[1] == "HudElementBossHealth" then
			error("boss_world: a normal hook on HudElementBossHealth, which the world does not dispatch")
		end
	end
end

-- The mod's hook_require callbacks on the definitions, in the order registered.
local function definitions_hooks(world, env, mod)
	local list = {}

	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == "hook_require" and call.args[1] == BossWorld.DEFINITIONS_PATH and
			call.mod == mod._name then
			list[#list + 1] = call.args[2]
		end
	end

	return list
end

-- Loads Healthbars.lua with env.mod, keeping the marker file it loads (world.MarkerTemplate).
local function load_mod(world, env)
	local mod = env.mod
	local io_dofile = mod.io_dofile

	mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	mod.io_dofile = function(self, path)
		local result = io_dofile(self, path)

		if path == MOD_DIR .. "HealthbarMarker" then
			world.MarkerTemplate = result
		end

		return result
	end
	env:load(MOD_DIR .. "Healthbars.lua")

	return mod
end

function BossWorld.new(t, options)
	t.need_game_source()
	options = options or {}

	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local settings = merge(Parity.defaults(t), options.settings)
	local world = setmetatable({
		t = t,
		mode = options.mode or "coop_complete_objective",
		options = options,
		units = {},
		order = {},
		max_health = {},
		drawn = {},
		definition_of = setmetatable({}, { __mode = "k" }),
		created = {},
		measures = {},
		updated = false,
		errors = {},
		originals = {},
		hooks = {},
		installed = {},
		frame_index = 0,
		update_dt = 0,
		now = 0,
		ui_renderer = { dt = 0, scale = 1, inverse_scale = 1 },
		render_settings = { scale = 1, inverse_scale = 1, start_layer = 0 },
		Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua"),
		buff_templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates,
	}, BossWorld)
	local env = t.Env.new({ settings = settings, game_modules = BossWorld.GAME_MODULES })

	-- The grudge marks' buffs (set_grudge_marks): no duration, no stacks, nothing Healthbars tracks.
	for _, mark in ipairs(BossWorld.GRUDGE_TEMPLATES) do
		world.buff_templates[mark.buff_name] = { name = mark.buff_name }
	end

	world.env, world.G = env, env.G
	install_ui_stand_ins(world, env)
	install_game(world, env)

	-- Healthbars first, so its hook_require runs when the element's file requires the definitions.
	local definitions_factory = env.modules[BossWorld.DEFINITIONS_PATH]

	env.modules[BossWorld.DEFINITIONS_PATH] = function(e)
		local definitions = definitions_factory(e)

		for _, hook in ipairs(definitions_hooks(world, e, e.mod)) do
			hook(definitions)
		end

		return definitions
	end

	local Settings, size_extra

	if options.size_extra == false then
		Settings = env.G.require(BossWorld.SETTINGS_PATH)
		size_extra, Settings.size_extra = Settings.size_extra, nil
	end

	world.mod = load_mod(world, env)

	if Settings then
		Settings.size_extra = size_extra
	end

	if options.name_width then
		-- The marker file's UIRenderer: the stand-in of support/game_modules.lua, loaded by its require,
		-- which every later load (a reload) gets again.
		local UIRenderer = env.loaded["scripts/managers/ui/ui_renderer"]

		assert(type(UIRenderer) == "table" and UIRenderer.draw_text, "boss_world: the marker file's renderer module")

		UIRenderer.styled_text_size = function(renderer, text, style)
			local measures = world.measures

			measures[#measures + 1] = { text = text, font_size = style.font_size, renderer = renderer }

			return options.name_width(text, style), style.font_size
		end
	end

	env.G.require("scripts/ui/hud/elements/hud_element_base")
	world.Element = env.G.require(BossWorld.ELEMENT_PATH)
	world.definitions = env.G.require(BossWorld.DEFINITIONS_PATH)
	world.Settings = env.G.require(BossWorld.SETTINGS_PATH)
	install_hooks(world, env, world.mod)

	world.element = world:new_element()
	world.hud = new_hud({ HudElementBossHealth = world.element })

	if options.spectator then
		world.spectator = world:new_element()
		env.G.Managers.ui._spectator_hud = new_hud({ HudElementBossHealth = world.spectator })
	end

	return world
end

-- A new element, as UIHud creates it (ui_hud.lua: class:new(parent, draw_layer, start_scale)), with
-- the world's Recolor-like groups and bar count.
function BossWorld:new_element()
	local element = self.Element:new(self, 0, 1)
	local options = self.options

	if options.recolor then
		self:add_recolor_groups(element, options.recolor.lines, options.recolor.columns)
	end

	if options.max_bars then
		element._max_health_bars = options.max_bars
	end

	return element
end

function BossWorld:add_recolor_groups(element, lines, columns)
	local definitions = self.definitions
	local groups = element._widget_groups

	for b = 2, lines * columns - 1 do
		local row, column = math.floor(b / columns), b % columns
		local left = column % 2 == 0
		local source = left and definitions.left_double_target_widget_definitions or
			definitions.right_double_target_widget_definitions
		local x = (left and -1 or 1) * RECOLOR_X * math.floor(column / 2)
		local group = {}

		for name, definition in pairs(source) do
			local widget = element:_create_widget(name .. "_recolor_" .. b, self.env.deep_clone(definition))

			widget.offset[1], widget.offset[2] = x, RECOLOR_Y * row
			group[name] = widget
		end

		groups[b + 2] = group
	end

	element._max_health_bars = lines * columns
end

-- A boss unit with its extensions (see the header). options: max_health (default 10000), health
-- (fraction, default 1), toughness (true: a toughness extension at full), name (the unit's id),
-- expire and variant (the fake buff extension's options).
function BossWorld:add_boss(boss_breed, options)
	options = options or {}

	local index = #self.order + 1
	local unit = options.name or ("boss_" .. index)
	local max_health = options.max_health or 10000
	local health = { fraction = options.health or 1 }
	local fake = self.Fake.new({ templates = self.buff_templates, expire = options.expire, variant = options.variant })
	local extensions = {
		unit_data_system = {
			breed = function()
				return boss_breed
			end,
		},
		boss_system = {
			display_name = function()
				return boss_breed.display_name
			end,
			is_empowered = function()
				return false
			end,
			boss_is_depleted_interrupter = function()
				return false
			end,
		},
		health_system = {
			max_health = function()
				return max_health
			end,
			current_health_percent = function()
				return health.fraction
			end,
		},
		buff_system = fake,
		toughness_system = options.toughness and {
			current_toughness_percent = function()
				return 1
			end,
		} or nil,
	}

	self.max_health[boss_breed.name] = max_health
	self.env.units[unit] = extensions
	self.G.ALIVE[unit] = 1
	self.G.HEALTH_ALIVE[unit] = true
	self.units[unit] = { unit = unit, breed = boss_breed, fake = fake, health = health, extensions = extensions }
	self.order[index] = unit

	return unit, fake
end

-- The fake buff extension of a unit.
function BossWorld:fake(unit)
	return self.units[unit].fake
end

-- Adds `stacks` stacks of a buff template (fixtures/buff_templates.lua) to a unit.
function BossWorld:add_buff(unit, name, stacks)
	self.units[unit].fake:add(name, self.now, stacks or 1)
end

-- Gives a unit the first n of the world's grudge marks (GRUDGE_TEMPLATES, as buffs) and takes the
-- others away. The element counts them per bar in its next update, while the unit's health is alive
-- (hud_element_boss_health.lua:280-283, 584-624), into the target's num_grudge_marks.
function BossWorld:set_grudge_marks(unit, n)
	local fake = self.units[unit].fake

	for i, mark in ipairs(BossWorld.GRUDGE_TEMPLATES) do
		local name = mark.buff_name
		local held = fake:instance(name) ~= nil

		if i <= n and not held then
			fake:add(name, self.now, 1)
		elseif i > n and held then
			fake:remove(name)
		end
	end
end

-- The boss extension's encounter start and end events (boss_extension.lua triggers them through
-- the event manager, which reaches every boss element).
function BossWorld:start(unit)
	self.G.Managers.event:trigger("boss_encounter_start", unit, self.units[unit].extensions.boss_system)
end

function BossWorld:finish(unit)
	self.G.Managers.event:trigger("boss_encounter_end", unit, self.units[unit].extensions.boss_system)
end

-- BossHealthFix's removal of a target without events (its normal hook on the element's update
-- removes it from the active array before vanilla's update): the element's own entries.
function BossWorld:prune(unit, element)
	element = element or self.element

	local array = element._active_targets_array

	for i = 1, #array do
		if array[i].unit == unit then
			table.remove(array, i)
			element._active_targets_by_unit[unit] = nil

			return true
		end
	end

	return false
end

-- A target table the element had, put back into its active array at `index` without events (as a
-- mod that pruned it could), keeping every table it already had.
function BossWorld:insert(target, index, element)
	element = element or self.element

	table.insert(element._active_targets_array, index, target)
	element._active_targets_by_unit[target.unit] = target
end

-- Healthbars' handler of an element method (its hook_safe), to call without the element's own
-- method and DMF's dispatch.
function BossWorld:handler(method)
	local hooks = self.hooks[method]

	for i = 1, #hooks do
		if hooks[i].mod == self.mod then
			return hooks[i].fn
		end
	end

	return nil
end

-- The status engine and the layout of the current load (the marker file's get_status).
function BossWorld:status()
	return self.MarkerTemplate.get_status()
end

-- The unit dies (HEALTH_ALIVE cleared) or leaves the game (ALIVE cleared too).
function BossWorld:kill(unit)
	self.G.HEALTH_ALIVE[unit] = nil
	self.units[unit].health.fraction = 0
end

function BossWorld:despawn(unit)
	self.G.HEALTH_ALIVE[unit] = nil
	self.G.ALIVE[unit] = nil
end

-- The live elements: the HUD's and the spectator HUD's.
function BossWorld:elements()
	local list = { self.element }

	if self.spectator then
		list[2] = self.spectator
	end

	return list
end

-- One frame: the buff extensions update, then every element updates (unless throttled) and draws,
-- as UIHud does. Returns the widgets drawn this frame (in draw order).
function BossWorld:frame(dt)
	dt = dt or 1 / 60
	self.now = self.now + dt
	self.env.t = self.now
	self.frame_index = self.frame_index + 1

	for _, unit in ipairs(self.order) do
		self.units[unit].fake:update(self.now)
	end

	local drawn = self.drawn

	for i = #drawn, 1, -1 do
		drawn[i] = nil
	end

	local throttle = self.options.throttle
	local update_dt = self.update_dt + dt
	local due = not throttle or self.frame_index % throttle == 0
	local elements = self:elements()

	self.ui_renderer.dt = dt
	self.updated = due

	if due then
		self.update_dt = 0

		for i = 1, #elements do
			elements[i]:update(update_dt, self.now, self.ui_renderer, self.render_settings, nil)
		end
	else
		self.update_dt = update_dt
	end

	for i = 1, #elements do
		elements[i]:draw(dt, self.now, self.ui_renderer, self.render_settings, nil)
	end

	return drawn
end

function BossWorld:frames(count, dt)
	for _ = 1, count do
		self:frame(dt)
	end
end

-- Vanilla's anchor event, as another caller sends it (event_manager.lua:60-66 calls the method by
-- name on every element registered for it): the on-demand bars laid out again.
function BossWorld:update_anchors(value)
	self.G.Managers.event:trigger("event_boss_hud_update_dynamic_bar_anchors", value)
end

-- The mapping of the element's update and draw (hud_element_boss_health.lua:266-273, 391-398): bar
-- i shows target i in group (n > 1 and i + 1 or i). Returns { { index =, group =, target = } }.
function BossWorld:mapping(element)
	element = element or self.element

	local targets = element._active_targets_array
	local n = #targets
	local list = {}

	for i = 1, math.min(n, element._max_health_bars) do
		local index = n > 1 and i + 1 or i

		list[i] = { index = index, group = element._widget_groups[index], target = targets[i] }
	end

	return list
end

-- A group's Healthbars indicator widget: in the group while it shows something, otherwise parked
-- in the mod's persistent table (Healthbars.lua's parked_boss_indicators, the same table across
-- reloads); nil without one.
function BossWorld:indicator(group)
	local parked = rawget(self.mod, "_boss_parked_indicators")

	return group.healthbars_indicators or (parked ~= nil and parked[group] or nil)
end

-- Takes a group's indicator widget away, from the group and from the parked ones, and returns it.
function BossWorld:remove_indicator(group)
	local widget = self:indicator(group)
	local parked = rawget(self.mod, "_boss_parked_indicators")

	group.healthbars_indicators = nil

	if parked then
		parked[group] = nil
	end

	return widget
end

-- The group (index) a drawn widget belongs to, of the element; nil for none.
function BossWorld:group_of(widget, element)
	element = element or self.element

	for index, group in pairs(element._widget_groups) do
		for _, w in pairs(group) do
			if w == widget then
				return index
			end
		end
	end

	return nil
end

-- Whether the widget was drawn in the last frame.
function BossWorld:was_drawn(widget)
	for i = 1, #self.drawn do
		if self.drawn[i] == widget then
			return true
		end
	end

	return false
end

-- The indexes of the passes of a widget that draw: the widget visible, then per pass content and
-- style not hidden and its visibility function true (ui_widget.lua:419-446).
function BossWorld.drawn_passes(widget)
	local list = {}

	if not widget.visible then
		return list
	end

	local content, style = widget.content, widget.style

	for i, pass in ipairs(widget.passes) do
		local pass_content = pass.content_id and content[pass.content_id] or content
		local style_data = pass.style_id and style[pass.style_id] or style
		local visible = content.visible ~= false and pass_content.visible ~= false and style_data.visible ~= false

		if visible and pass.visibility_function then
			visible = pass.visibility_function(pass_content, style_data)
		end

		if visible then
			list[#list + 1] = i
		end
	end

	return list
end

-- The row key a top bar's indicator widget is written with, from vanilla's data and the name_width
-- option alone (HealthbarMarker.lua's boss_name_left): false without the option, without a name, on
-- another node than its health widget's, with the name elsewhere than 48 above the widget's centre,
-- or when the width is no number from 0 to under 640 (the name box's width, where it wraps); else
-- the name's left edge in the widget's frame, and the width. The option is called directly
-- (protected), so world.measures holds only the mod's calls.
function BossWorld:name_left(group, widget, target)
	local name_width = self.options.name_width
	local health = group.health
	local style = health and health.style and health.style.text
	local text = target.localized_display_name

	if not name_width or not style or text == nil or health.scenegraph_id ~= widget.scenegraph_id then
		return false
	end

	local name_offset, bar_offset, offset = style.offset, health.offset, widget.offset

	if (bar_offset[2] - offset[2]) + name_offset[2] ~= -48 then
		return false
	end

	local ok, width = pcall(name_width, text, style)

	if not ok or type(width) ~= "number" or not (width >= 0 and width < 640) then
		return false
	end

	local left = (bar_offset[1] - offset[1]) + name_offset[1] - width * 0.5

	if left ~= left then
		return false
	end

	return left, width
end

-- What a fresh write of `state` gives for a widget built from `definition`: a new widget from the
-- definition, written by the current load's Layout.apply_boss (template.get_status of the marker
-- file it loaded) with a copy of the state, so the state's own records are not touched; visible as
-- the writer sets it. `row` is the row key; extra arguments go to apply_boss. The write counts in the
-- layout's boss_writes (count around a frame, not around a check). Returns the widget and what
-- apply_boss returned (the placed indicators).
function BossWorld:fresh_write(definition, state, row, ...)
	local UIWidget = self.G.require("scripts/managers/ui/ui_widget")
	local _, Layout = self.MarkerTemplate.get_status()
	local widget = UIWidget.init("fresh", definition)
	local placed = Layout.apply_boss(widget, self.env.deep_clone(state), row, ...)

	widget.visible = placed ~= false and placed > 0

	return widget, placed
end

-- Settings: a setting changes as DMF changes it (mod:set, then on_setting_changed).
function BossWorld:set(setting_id, value)
	self.env.settings[setting_id] = value
	self.mod.on_setting_changed(setting_id)
end

-- DMF disables the mod's hooks, then calls on_disabled (toggling.lua:19-21); enabling calls
-- on_enabled with the hooks back on.
function BossWorld:disable()
	self.mod._enabled = false
	self.mod.on_disabled()
end

function BossWorld:enable()
	self.mod._enabled = true
	self.mod.on_enabled()
end

-- A mod reload: the old load's on_unload(false) tears down, its hooks go, and Healthbars.lua runs
-- again with a new mod object; its hook_require runs at once on the loaded definitions, and its
-- hooks are installed. The elements and their widgets stay.
function BossWorld:reload()
	local env = self.env
	local old = self.mod

	old.on_unload(false)

	for _, hooks in pairs(self.hooks) do
		for i = #hooks, 1, -1 do
			if hooks[i].mod == old then
				table.remove(hooks, i)
			end
		end
	end

	old._enabled = false
	env.mods.Healthbars = nil
	env.mod = env:add_mod("Healthbars")
	self.mod = load_mod(self, env)

	for _, hook in ipairs(definitions_hooks(self, env, self.mod)) do
		hook(self.definitions)
	end

	install_hooks(self, env, self.mod)
end

-- A HUD rebuild: the element (and the spectator's) is destroyed and a new one made, and every
-- encounter that is still on is started again for it, as the boss extensions do for a new boss
-- element (boss_extension.lua re-sends its start).
function BossWorld:rebuild()
	local G = self.G
	local active = {}

	for _, element in ipairs(self:elements()) do
		for i = 1, #element._active_targets_array do
			active[element._active_targets_array[i].unit] = true
		end

		element:destroy(self.ui_renderer)
	end

	self.element = self:new_element()
	self.hud._elements.HudElementBossHealth = self.element

	if self.spectator then
		self.spectator = self:new_element()
		G.Managers.ui._spectator_hud._elements.HudElementBossHealth = self.spectator
	end

	for _, unit in ipairs(self.order) do
		if active[unit] then
			self:start(unit)
		end
	end
end

-- Destroys the spectator HUD's element (the spectator HUD goes).
function BossWorld:destroy_spectator()
	self.spectator:destroy(self.ui_renderer)
	self.spectator = nil
	self.G.Managers.ui._spectator_hud = nil
end

return BossWorld
