-- Loads the mod's files outside the game. Each environment is a fresh global table with Lua's
-- standard library, the game's additions the mod uses, a DMF-like `mod` object that records
-- hooks and log lines, and small stand-ins for engine globals and game modules.
--
-- Reading a global or requiring a path that has no stand-in raises an error, so a new
-- dependency shows up in the tests instead of passing silently.

local Env = {}
Env.__index = Env

Env.root = ""

local function copy(source)
	local result = {}

	for k, v in pairs(source) do
		result[k] = v
	end

	return result
end

local function deep_clone(value, seen)
	if type(value) ~= "table" then
		return value
	end

	seen = seen or {}

	if seen[value] then
		return seen[value]
	end

	local result = {}

	seen[value] = result

	for k, v in pairs(value) do
		result[deep_clone(k, seen)] = deep_clone(v, seen)
	end

	return setmetatable(result, getmetatable(value))
end

Env.deep_clone = deep_clone

-- Like the game's table.enum (scripts/foundation/utilities/table.lua:1110): each name maps to
-- itself and an unknown name is an error.
local function enum(...)
	local result = {}

	for i = 1, select("#", ...) do
		local name = select(i, ...)

		result[name] = name
	end

	return setmetatable(result, {
		__index = function(_, key)
			error("Don't know `" .. tostring(key) .. "` for enum.", 2)
		end,
	})
end

Env.enum = enum

local LUA_GLOBALS = {
	"assert", "error", "getfenv", "getmetatable", "ipairs", "load", "loadstring", "next", "pairs", "pcall", "print",
	"rawequal", "rawget", "rawset", "select", "setfenv", "setmetatable", "tonumber", "tostring", "type", "unpack",
	"xpcall",
}

local function new_globals(env)
	local G = {}

	for i = 1, #LUA_GLOBALS do
		G[LUA_GLOBALS[i]] = _G[LUA_GLOBALS[i]]
	end

	G.string = copy(string)
	G.bit = copy(bit)
	G.coroutine = copy(coroutine)
	G.os = { clock = os.clock, time = os.time, date = os.date }

	-- scripts/foundation/utilities/math.lua
	G.math = copy(math)
	G.math.clamp = function(value, min, max)
		if max < value then
			return max
		elseif value < min then
			return min
		end

		return value
	end
	G.math.ease_out_quad = function(t)
		return -1 * t * (t - 2)
	end
	-- math.lua:45-66, for the game files the tests run (hud_health_bar_logic.lua).
	G.math.clamp01 = function(value)
		if value > 1 then
			return 1
		elseif value < 0 then
			return 0
		end

		return value
	end
	G.math.ilerp = function(from, to, value)
		value = G.math.clamp(value, math.min(from, to), math.max(from, to))

		return (value - from) / (to - from)
	end

	-- scripts/foundation/utilities/table.lua; table.clear and table.new are LuaJIT's.
	G.table = copy(table)
	G.table.clear = require("table.clear")
	G.table.new = require("table.new")
	-- The game's (scripts/foundation/utilities/table.lua:504-512).
	G.table.index_of = function(t, element)
		for i = 1, #t do
			if t[i] == element then
				return i
			end
		end

		return -1
	end
	G.table.clone = deep_clone
	G.table.shallow_copy = copy
	G.table.enum = enum

	G._G = G

	return G
end

-- A DMF-like mod object. Only what Healthbars uses is there; each call that DMF would act on
-- is recorded in `env.calls` instead.
local function new_mod(env, name)
	local mod = {
		_name = name,
		_enabled = true,
	}

	local function record(kind, ...)
		env.calls[#env.calls + 1] = { kind = kind, mod = name, args = { ... } }
	end

	function mod:get_name()
		return self._name
	end

	-- dmf/scripts/mods/dmf/modules/core/settings.lua:82: tables are returned as copies.
	function mod:get(setting_id)
		return deep_clone(env.settings[setting_id])
	end

	function mod:set(setting_id, value, notify)
		env.settings[setting_id] = deep_clone(value)

		if notify and self.on_setting_changed then
			self.on_setting_changed(setting_id)
		end
	end

	-- DMF shows the entry of the saved language_id, else the English one (DMF localization.lua:15,
	-- 39-60).
	function mod:localize(text_id, ...)
		local entry = self._localization and self._localization[text_id]
		local text = entry and (env.language and entry[env.language] or entry.en)

		if not text then
			return "<" .. tostring(text_id) .. ">"
		end

		if select("#", ...) > 0 then
			return string.format(text, ...)
		end

		return text
	end

	function mod:io_dofile(path)
		return env:load(path .. ".lua")
	end

	function mod:persistent_table(table_name, default)
		local store = env.persistent[name] or {}

		env.persistent[name] = store
		store[table_name] = store[table_name] or default or {}

		return store[table_name]
	end

	function mod:is_enabled()
		return self._enabled
	end

	function mod:pcall(fn, ...)
		return pcall(fn, ...)
	end

	for _, kind in ipairs({ "hook", "hook_safe", "hook_origin", "hook_require", "hook_enable", "hook_disable",
		"hook_enable_all", "hook_disable_all", "hook_file", "register_hud_element", "register_view", "command",
		"add_require_path", "echo", "info", "warning", "error", "notify", "debug", "dump" }) do
		mod[kind] = function(_, ...)
			record(kind, ...)
		end
	end

	return mod
end

-- Stand-ins for the engine globals the mod reads (see tests/Healthbars/check_globals.lua).
local function add_engine_globals(env, G)
	G.get_mod = function(name)
		return env.mods[name]
	end

	G.new_mod = function(name, spec)
		env.calls[#env.calls + 1] = { kind = "new_mod", mod = name, args = { spec } }
	end

	G.fassert = function(condition, message, ...)
		if not condition then
			error(string.format(message or "assertion failed", ...), 2)
		end
	end

	G.Localize = function(key)
		return env.localize[key] or ("<unlocalized " .. tostring(key) .. ">")
	end

	-- scripts/foundation/utilities/class.lua:58-104, for the game files the tests run: a class
	-- table is its instances' metatable, `new` creates an instance and calls `init`, and a
	-- subclass gets copies of its base class's methods. The guard against using a deleted object
	-- is left out.
	local CLASS_SPECIAL = { __class_name = true, __index = true, __interfaces = true, delete = true, new = true,
		super = true }

	G.CLASSES = {}
	-- The mod loader's: a class that is not loaded reads as its name.
	G.CLASS = setmetatable({}, {
		__index = function(_, class_name)
			return class_name
		end,
	})
	G.class = function(class_name, super_name)
		local classes = G.CLASSES
		local class_table = classes[class_name]
		local super = super_name and classes[super_name]

		if not class_table then
			class_table = { super = super, __class_name = class_name, __interfaces = {} }
			class_table.__index = class_table
			class_table.new = function(_, ...)
				local object = setmetatable({}, class_table)

				if object.init then
					return object, object:init(...)
				end

				return object
			end
			class_table.delete = function(self, ...)
				if self.destroy then
					self:destroy(...)
				end
			end
			classes[class_name] = class_table
			G.CLASS[class_name] = class_table
		end

		if super then
			for k, v in pairs(super) do
				if not CLASS_SPECIAL[k] then
					class_table[k] = v
				end
			end
		end

		return class_table
	end

	-- Named colours return { alpha, r, g, b } from env.colors; create is the engine's constructor
	-- that Color(...) forwards to (scripts/foundation/utilities/color.lua:5-21).
	G.Color = setmetatable({
		create = function(a, r, g, b)
			return { a, r, g, b }
		end,
	}, {
		__index = function(_, name)
			return function(alpha, as_table)
				local rgb = env.colors[name] or { 255, 255, 255 }

				return { alpha or 255, rgb[1], rgb[2], rgb[3] }
			end
		end,
	})

	G.Vector3 = setmetatable({
		zero = function()
			return { 0, 0, 0 }
		end,
		to_elements = function(v)
			return v[1], v[2], v[3]
		end,
	}, {
		__call = function(_, x, y, z)
			return { x or 0, y or 0, z or 0 }
		end,
	})

	G.RESOLUTION_LOOKUP = { scale = 1, width = 1920, height = 1080 }
	G.ALIVE = {}
	G.HEALTH_ALIVE = {}

	-- The font manager's data for a font: one table per font type, as the game keeps them
	-- (scripts/managers/ui/ui_font_manager.lua:73-95).
	local font_data = {}

	-- TimeManager (scripts/foundation/managers/time/time_manager.lua:40-42, 82-84): every timer reads
	-- env.t, unless Env:set_gameplay_clock gave the gameplay timer a clock of its own.
	G.Managers = {
		time = {
			time = function(_, timer_name)
				if timer_name == "gameplay" and env.gameplay_clock ~= nil then
					return env:gameplay_time()
				end

				return env.t
			end,
			has_timer = function(_, timer_name)
				return timer_name ~= "gameplay" or env.gameplay_clock ~= false
			end,
		},
		state = {},
		package = env.package_manager,
		font = {
			data_by_type = function(_, font_type)
				local data = font_data[font_type]

				if not data then
					data = { path = { "content/ui/fonts/" .. tostring(font_type) }, render_flags = 3 }
					font_data[font_type] = data
				end

				return data
			end,
		},
	}

	G.Application = {
		can_get_resource = function(resource_type, name)
			return env.missing_resources[name] == nil
		end,
		-- The saved language_id is env.language, nil (the game then follows Steam's language) unless
		-- the test sets one. No other user setting has a stand-in.
		user_setting = function(name)
			if name ~= "language_id" then
				error("tests: no stand-in for Application.user_setting(\"" .. tostring(name) .. "\")", 2)
			end

			return env.language
		end,
	}

	G.GameSession = {
		game_object_field = function(game_session, game_object_id, field)
			local object = env.game_objects[game_object_id]

			return object and object[field]
		end,
	}

	-- Both return nil for a unit without the extension, as the game's do
	-- (scripts/foundation/utilities/script_unit.lua:37-41, 49-54, 61).
	G.ScriptUnit = {
		has_extension = function(unit, system)
			local extensions = env.units[unit]

			return extensions and extensions[system] or nil
		end,
		extension = function(unit, system)
			local extensions = env.units[unit]

			return extensions and extensions[system] or nil
		end,
	}

	-- Units stand at env.unit_positions[unit] (their feet; (0, 10, 0) by default), their head node 7
	-- is 1.6 m up. Engine calls of Path R's draw are counted in env.engine_calls.
	local function count(name)
		env.engine_calls[name] = (env.engine_calls[name] or 0) + 1
	end

	G.Unit = {
		alive = function(unit)
			return env.units[unit] ~= nil
		end,
		world_position = function(unit, node)
			count("Unit.world_position")

			local p = env.unit_positions[unit] or { 0, 10, 0 }

			return { p[1], p[2], p[3] + (node == 7 and 1.6 or 0) }
		end,
		has_node = function(unit, name)
			return name == "j_head"
		end,
		node = function(unit, name)
			return 7
		end,
	}

	-- A pinhole camera at camera.pos looking along +y, 1920 x 1080, 90 degrees across (as
	-- test_draw.lua's), for what Path R reads when its element is first created (Healthbars.lua).
	local function project(camera, p)
		local dx, dy, dz = p[1] - camera.pos[1], p[2] - camera.pos[2], p[3] - camera.pos[3]

		return 960 + 960 * dx / dy, 540 + 960 * dz / dy, dy
	end

	G.Camera = {
		local_position = function(camera)
			return { camera.pos[1], camera.pos[2], camera.pos[3] }
		end,
		local_rotation = function()
			return "rotation"
		end,
		vertical_fov = function()
			return 2 * math.atan(540 / 960)
		end,
		near_range = function()
			return 0.1
		end,
		inside_frustum = function(camera, p)
			local x, y, depth = project(camera, p)

			return (depth > 0.1 and x >= 0 and x <= 1920 and y >= 0 and y <= 1080) and 1 or -1
		end,
		world_to_screen = function(camera, p)
			local x, y = project(camera, p)

			return { x, y, 0 }
		end,
	}
	G.Quaternion = {
		forward = function()
			return { 0, 1, 0 }
		end,
		right = function()
			return { 1, 0, 0 }
		end,
		up = function()
			return { 0, 0, 1 }
		end,
	}
	G.Gui2 = {
		rect = function()
			count("Gui2.rect")
		end,
		bitmap = function()
			count("Gui2.bitmap")
		end,
		slug_text = function()
			count("Gui2.slug_text")
		end,
	}
	-- The flag UIRenderer adds to a text's font flags with a render pass flag
	-- (scripts/managers/ui/ui_renderer.lua:423-425); its value is the engine's, any number here.
	G.Gui = { RenderPass = 0x10000 }
	G.Actor = {
		unit = function(actor)
			return actor.unit
		end,
	}
	G.GuiMaterialFlag = { GUI_RENDER_PASS_LAYER = 64 }
	G.Script = {
		new_array = function(n)
			return G.table.new(n, 0)
		end,
		new_map = function(n)
			return G.table.new(0, n)
		end,
	}
end

-- Creates an environment. Options:
--   settings   = { setting_id = value }  -- what mod:get returns
--   modules    = { path = value }        -- extra or replacement `require` results
--   localize   = { key = text }          -- what Localize returns
--   language   = "de"                    -- the saved language_id: what Application.user_setting
--                                           returns and the entry mod:localize shows; unset by
--                                           default (then the English entry)
--   persistent = table                   -- mod:persistent_table store, to simulate a reload
--   package_manager = table              -- Managers.package; a fresh FakePackageManager by default
--   missing_resources = { name = true }  -- what Application.can_get_resource reports missing
--   game_modules = { path, ... }         -- require these from the game's own files (Env.game_source)
--                                           instead of their stand-ins
--   sources    = { path = text }         -- Env:load (and so mod:io_dofile) runs this text instead
--                                           of the file at path (relative to the repository root,
--                                           with ".lua"), for mutants of a file
function Env.new(options)
	options = options or {}

	local env = setmetatable({
		root = options.root or Env.root,
		sources = options.sources or {},
		settings = options.settings or {},
		localize = options.localize or {},
		persistent = options.persistent or {},
		missing_resources = options.missing_resources or {},
		language = options.language,
		colors = {},
		units = {},
		unit_positions = {},
		engine_calls = {},
		game_objects = {},
		calls = {},
		mods = {},
		modules = {},
		loaded = {},
		t = 0,
	}, Env)

	env.package_manager = options.package_manager or
		dofile(env.root .. "tests/Healthbars/support/fake_package_manager.lua").new()

	local G = new_globals(env)

	add_engine_globals(env, G)

	local stubs = dofile(env.root .. "tests/Healthbars/support/game_modules.lua")

	for path, factory in pairs(stubs) do
		env.modules[path] = factory
	end

	for path, value in pairs(options.modules or {}) do
		env.modules[path] = function()
			return value
		end
	end

	for _, path in ipairs(options.game_modules or {}) do
		env.modules[path] = function()
			return env:load_game(path)
		end
	end

	G.require = function(path)
		local loaded = env.loaded[path]

		if loaded == nil then
			local factory = env.modules[path]

			if not factory then
				error("tests: no stand-in for require(\"" .. tostring(path) .. "\")", 2)
			end

			loaded = factory(env)

			if loaded == nil then
				loaded = true
			end

			env.loaded[path] = loaded
		end

		return loaded
	end

	setmetatable(G, {
		__index = function(_, key)
			error("tests: read of undefined global '" .. tostring(key) .. "'", 2)
		end,
	})

	env.G = G
	env.mod = new_mod(env, "Healthbars")
	env.mods.Healthbars = env.mod

	return env
end

-- Where the game's own Lua files are, for the tests that run them instead of a stand-in: the folder
-- that holds the game's `scripts` folder, named by the HB_GAME_SOURCE environment variable, or else
-- the ../Darktide-Source-Code checkout next to this repository that .luarc.json and the offline
-- bench mention. No file of the game is in this repository. Returns nil without a copy; the tests
-- that need one are then skipped (t.need_game_source).
local PROBE_FILE = "scripts/ui/hud/elements/hud_health_bar_logic.lua"

function Env.game_source()
	if Env._game_source == nil then
		local named = os.getenv("HB_GAME_SOURCE")
		local folder = named and named ~= "" and named or Env.root .. "../Darktide-Source-Code"

		folder = folder:gsub("[/\\]+$", "") .. "/"

		local file = io.open(folder .. PROBE_FILE, "rb")

		if file then
			file:close()
		elseif named and named ~= "" then
			error("tests: HB_GAME_SOURCE does not hold " .. PROBE_FILE, 2)
		else
			folder = false
		end

		Env._game_source = folder
	end

	return Env._game_source or nil
end

-- Runs one of the game's own files (a require path) in this environment and returns its result.
function Env:load_game(path)
	local source = Env.game_source()

	if not source then
		error("tests: no copy of the game's source for " .. path .. " (set HB_GAME_SOURCE)", 2)
	end

	local chunk, err = loadfile(source .. path .. ".lua")

	if not chunk then
		error(err, 2)
	end

	setfenv(chunk, self.G)

	return chunk()
end

-- Gives the gameplay timer a clock apart from the main one, for the tests that must tell them apart
-- (the game's buffs run on gameplay time and the HUD gets main time, state_game.lua:383, 426-431):
-- clock = { offset = s, pause_from = t1, pause_to = t2 } makes gameplay time env.t + offset, held
-- while env.t is in [pause_from, pause_to) and behind by that stretch after it (a game paused, as the
-- gameplay timer can be while the main one runs). clock = false: there is no gameplay timer
-- (has_timer("gameplay") is false and reading it errors, as on a client before rpc_sync_clock
-- registers it, gameplay_init_step_timer.lua:28-40). nil: one clock again, env.t.
function Env:set_gameplay_clock(clock)
	if clock then
		assert(type(clock.offset or 0) == "number", "set_gameplay_clock: offset")
		assert((clock.pause_from == nil) == (clock.pause_to == nil), "set_gameplay_clock: pause_from with pause_to")
	end

	self.gameplay_clock = clock
end

-- The gameplay timer's time now (env.t without a clock of its own).
function Env:gameplay_time()
	local clock = self.gameplay_clock

	if clock == false then
		error("tests: no gameplay timer (Env:set_gameplay_clock(false))", 2)
	elseif not clock then
		return self.t
	end

	local t = self.t
	local from, to = clock.pause_from, clock.pause_to

	if from and t > from then
		t = t - (math.min(t, to) - from)
	end

	return t + (clock.offset or 0)
end

-- Registers another mod (for example an optional dependency) and returns it.
function Env:add_mod(name)
	local mod = new_mod(self, name)

	self.mods[name] = mod

	return mod
end

-- Loads a file relative to the repository root in this environment and returns its results. A text
-- in env.sources[path] runs instead of the file.
function Env:load(path, ...)
	local text = self.sources[path]
	local chunk, err

	if text then
		chunk, err = loadstring(text, "@" .. path)
	else
		chunk, err = loadfile(self.root .. path)
	end

	if not chunk then
		error(err, 2)
	end

	setfenv(chunk, self.G)

	return chunk(...)
end

-- The calls of one kind that the mod made, in order.
function Env:calls_of(kind)
	local result = {}

	for i = 1, #self.calls do
		if self.calls[i].kind == kind then
			result[#result + 1] = self.calls[i]
		end
	end

	return result
end

return Env
