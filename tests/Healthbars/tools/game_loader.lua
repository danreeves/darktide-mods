-- Loads the game's Lua files outside the game, from a copy of its source: with a `require` of its own,
-- the game's table, class and settings utilities, and stand-ins for every engine global it does not
-- know (proxies that answer any index, call or arithmetic with another proxy), so templates built by
-- functions, loops and clones come out as the game builds them. The stand-ins go into this process's
-- globals: only for a tool that runs as a process of its own.
--
--   local Game = dofile("tests/Healthbars/tools/game_loader.lua")(source_root)
--   source_root      the folder that holds `scripts`, with a slash at its end
--   Game.load(path)  what the game's require(path) returns
--   Game.is_proxy(value)   whether a value is a stand-in
--   Game.failures    the files that did not load, with the reason

local real_require = require
local real_print = print

-- Proxies -------------------------------------------------------------------------------------------

local proxy_names = setmetatable({}, { __mode = "k" })
local proxy_mt = {}

local function new_proxy(name)
	local proxy = setmetatable({}, proxy_mt)

	proxy_names[proxy] = name

	return proxy
end

local function is_proxy(value)
	return type(value) == "table" and proxy_names[value] ~= nil
end

proxy_mt.__index = function(proxy, key)
	local child = new_proxy(proxy_names[proxy] .. "." .. tostring(key))

	rawset(proxy, key, child)

	return child
end
proxy_mt.__call = function(proxy)
	return new_proxy(proxy_names[proxy] .. "()")
end

for _, operator in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm" }) do
	proxy_mt[operator] = function()
		return new_proxy("(" .. operator .. ")")
	end
end

proxy_mt.__concat = function(a, b)
	return tostring(is_proxy(a) and proxy_names[a] or a) .. tostring(is_proxy(b) and proxy_names[b] or b)
end
proxy_mt.__tostring = function(proxy)
	return "<proxy " .. proxy_names[proxy] .. ">"
end

-- The game's require over its files -------------------------------------------------------------------

local SOURCE_ROOT
local loaded, failures = {}, {}
local REAL_MODULES = { ["table.new"] = true, ["table.clear"] = true, bit = true, jit = true, ffi = true }

local function game_require(path)
	if path == "table.fatshark" then
		error("no table.fatshark")
	elseif REAL_MODULES[path] then
		return real_require(path)
	end

	local cached = loaded[path]

	if cached ~= nil then
		return cached
	end

	local file = io.open(SOURCE_ROOT .. path .. ".lua", "rb")

	if not file then
		failures[#failures + 1] = path .. ": no file"
		loaded[path] = new_proxy("require:" .. path)

		return loaded[path]
	end

	local text = file:read("*a")

	file:close()

	if text:sub(1, 3) == "\239\187\191" then
		text = text:sub(4)
	end

	local chunk, problem = loadstring(text, "@" .. path .. ".lua")

	if not chunk then
		failures[#failures + 1] = path .. ": " .. tostring(problem)
		loaded[path] = new_proxy("require:" .. path)

		return loaded[path]
	end

	loaded[path] = new_proxy("cycle:" .. path)

	local ok, result = pcall(chunk)

	if not ok then
		failures[#failures + 1] = path .. ": " .. tostring(result)
		loaded[path] = new_proxy("require:" .. path)
	else
		loaded[path] = result == nil and true or result
	end

	return loaded[path]
end

-- What the game's require(path) returns.
local function load(path)
	require = game_require
	print = function() end

	local result = game_require(path)

	require = real_require
	print = real_print

	return result
end

return function(source_root)
	SOURCE_ROOT = source_root

	setmetatable(_G, { __index = function(globals, key)
		local proxy = new_proxy(key)

		rawset(globals, key, proxy)

		return proxy
	end })

	rawset(_G, "DEDICATED_SERVER", false)
	rawset(_G, "IS_WINDOWS", true)
	rawset(_G, "BUILD", "release")
	rawset(_G, "PLATFORM", "win32")

	-- LuaJIT's own, which the game's table utilities take.
	real_require("table.clear")
	real_require("table.new")
	load("scripts/foundation/utilities/table")
	load("scripts/foundation/utilities/class")
	load("scripts/foundation/utilities/settings")
	load("scripts/foundation/utilities/string")
	load("scripts/foundation/utilities/math")

	return { load = load, is_proxy = is_proxy, failures = failures }
end
