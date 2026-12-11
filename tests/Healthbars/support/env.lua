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

	-- scripts/foundation/utilities/table.lua; table.clear and table.new are LuaJIT's.
	G.table = copy(table)
	G.table.clear = require("table.clear")
	G.table.new = require("table.new")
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

	function mod:localize(text_id, ...)
		local entry = self._localization and self._localization[text_id]
		local text = entry and (entry[env.language] or entry.en)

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

	G.Color = setmetatable({}, {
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
	}, {
		__call = function(_, x, y, z)
			return { x or 0, y or 0, z or 0 }
		end,
	})

	G.RESOLUTION_LOOKUP = { scale = 1, width = 1920, height = 1080 }
	G.ALIVE = {}
	G.HEALTH_ALIVE = {}

	G.Managers = {
		time = {
			time = function(_, timer_name)
				return env.t
			end,
		},
		state = {},
		package = env.package_manager,
	}

	G.Application = {
		can_get_resource = function(resource_type, name)
			return env.missing_resources[name] == nil
		end,
	}

	G.GameSession = {
		game_object_field = function(game_session, game_object_id, field)
			local object = env.game_objects[game_object_id]

			return object and object[field]
		end,
	}

	G.ScriptUnit = {
		has_extension = function(unit, system)
			local extensions = env.units[unit]

			return extensions and extensions[system] or nil
		end,
		extension = function(unit, system)
			local extensions = env.units[unit]
			local extension = extensions and extensions[system]

			if not extension then
				error("ScriptUnit.extension: unit has no " .. tostring(system), 2)
			end

			return extension
		end,
	}

	G.Unit = {
		alive = function(unit)
			return env.units[unit] ~= nil
		end,
	}
end

-- Creates an environment. Options:
--   settings   = { setting_id = value }  -- what mod:get returns
--   modules    = { path = value }        -- extra or replacement `require` results
--   localize   = { key = text }          -- what Localize returns
--   persistent = table                   -- mod:persistent_table store, to simulate a reload
--   package_manager = table              -- Managers.package; a fresh FakePackageManager by default
--   missing_resources = { name = true }  -- what Application.can_get_resource reports missing
function Env.new(options)
	options = options or {}

	local env = setmetatable({
		root = options.root or Env.root,
		settings = options.settings or {},
		localize = options.localize or {},
		persistent = options.persistent or {},
		missing_resources = options.missing_resources or {},
		language = options.language or "en",
		colors = {},
		units = {},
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

-- Registers another mod (for example an optional dependency) and returns it.
function Env:add_mod(name)
	local mod = new_mod(self, name)

	self.mods[name] = mod

	return mod
end

-- Loads a file relative to the repository root in this environment and returns its results.
function Env:load(path, ...)
	local chunk, err = loadfile(self.root .. path)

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
