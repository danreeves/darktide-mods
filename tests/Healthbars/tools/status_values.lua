-- What the status engine (HealthbarsStatus.lua) reads from the game's own BuffTemplates and
-- BuffSettings: each source's value, stack cap and duration, and why a source does not count
-- (regression test UT-30). Run it after a game patch: a source the patch broke is in `logs`, and its
-- record has `off` set to the reason.
--
-- From the repository root, against a copy of the game's Lua source (the folder that holds
-- `scripts`; default: the HB_GAME_SOURCE environment variable):
--
--   luajit tests/Healthbars/tools/status_values.lua ../Darktide-Source-Code
--
-- It prints a Lua chunk, `return { templates = n, sources = { ... }, timing = { ... }, logs = { ... },
-- failures = { ... } }`: the number of templates in BuffTemplates, Status.source_values() (numbers as
-- %.17g, so every double reads back the same), the timing fields of the game's template of every
-- template in fixtures/buff_templates.lua that is not synthetic (TIMING_FIELDS; a function as true),
-- the engine's log lines, and the game files that failed to load offline. test_status.lua compares
-- `sources` with fixtures/status_values.lua and `timing` with the fixture's templates (about 1 s).
--
-- It loads the game's files with its own `require`, the game's table, class and settings
-- utilities, and stand-ins for every engine global it does not know (proxies that answer any
-- index, call or arithmetic with another proxy), so templates built by functions, loops and clones
-- come out as the game builds them. Those stand-ins go into this process's globals, so it runs as a
-- process of its own (test_status.lua starts it through io.popen); the engine itself runs in an
-- environment with Lua's built-ins only.

if jit then
	jit.off()
end

local root = (arg and arg[0] or ""):gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]status_values%.lua$", "")

root = root == "" and "" or root .. "/"

local source_root = arg and arg[1] or os.getenv("HB_GAME_SOURCE")

if not source_root or source_root == "" then
	io.stderr:write("usage: luajit tests/Healthbars/tools/status_values.lua <game source> (or set HB_GAME_SOURCE)\n")
	os.exit(2)
end

source_root = source_root:gsub("[/\\]+$", "") .. "/"

local real_require = require
local real_print = print
local table_concat, table_sort, string_format = table.concat, table.sort, string.format

-- The engine's environment: Lua's built-ins, before the game's utilities extend them.
local ENGINE_GLOBALS = {
	math = { ceil = math.ceil, floor = math.floor, huge = math.huge, min = math.min, pow = math.pow },
	string = { format = string.format },
	table = { clear = real_require("table.clear"), new = real_require("table.new"), sort = table.sort,
		concat = table.concat },
	bit = bit,
	error = error,
	next = next,
	pairs = pairs,
	rawget = rawget,
	tostring = tostring,
	type = type,
}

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

	local file = io.open(source_root .. path .. ".lua", "rb")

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

require = game_require
print = function() end

setmetatable(_G, { __index = function(globals, key)
	local proxy = new_proxy(key)

	rawset(globals, key, proxy)

	return proxy
end })

rawset(_G, "DEDICATED_SERVER", false)
rawset(_G, "IS_WINDOWS", true)
rawset(_G, "BUILD", "release")
rawset(_G, "PLATFORM", "win32")

real_require("table.clear")
real_require("table.new")
require("scripts/foundation/utilities/table")
require("scripts/foundation/utilities/class")
require("scripts/foundation/utilities/settings")
require("scripts/foundation/utilities/string")
require("scripts/foundation/utilities/math")

local BuffSettings = require("scripts/settings/buff/buff_settings")
local BuffTemplates = require("scripts/settings/buff/buff_templates")

require = real_require
print = real_print

-- The engine ----------------------------------------------------------------------------------------

local chunk = assert(loadfile(root .. "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"))

setfenv(chunk, setmetatable(ENGINE_GLOBALS, { __index = function(_, key)
	error("the status engine read the global " .. tostring(key), 2)
end }))

local Status = chunk()
local logs = {}

Status.init({
	setting = function()
		return nil
	end,
	mod = {},
	buff_settings = BuffSettings,
	buff_templates = BuffTemplates,
	providers = {
		stagger = function()
			return false
		end,
	},
	log = function(message)
		logs[#logs + 1] = message
	end,
})

-- The fields of a template that decide how its buff keeps time (buff.lua, interval_buff.lua) and how
-- an extension stacks and renews it (buff_extension_base.lua:484-657).
local TIMING_FIELDS = { "class_name", "duration", "duration_per_stack", "interval", "interval_stack_removal",
	"max_stacks", "max_stacks_cap", "refresh_duration_on_stack", "refresh_start_time_on_stack",
	"refresh_duration_on_stacks_increased", "refresh_duration_on_remove_stack", "start_interval_on_apply",
	"start_with_frame_offset", "conditional_infinite_duration_func" }

local timing = {}

do
	local fixture = dofile(root .. "tests/Healthbars/fixtures/buff_templates.lua")
	local names = {}

	for name, template in pairs(fixture.templates) do
		if not template.synthetic then
			names[#names + 1] = name
		end
	end

	table_sort(names)

	for i = 1, #names do
		local template = type(BuffTemplates) == "table" and not is_proxy(BuffTemplates) and BuffTemplates[names[i]]
		local record = { name = names[i] }

		if type(template) == "table" and not is_proxy(template) then
			for _, field in ipairs(TIMING_FIELDS) do
				local value = template[field]

				if type(value) == "function" then
					value = true
				elseif is_proxy(value) then
					value = "<proxy>"
				end

				record[field] = value
			end
		else
			record.missing = true
		end

		timing[i] = record
	end
end

-- Output --------------------------------------------------------------------------------------------

local function literal(value)
	if type(value) == "number" then
		return string_format("%.17g", value)
	elseif type(value) == "string" then
		return string_format("%q", value)
	elseif type(value) == "table" then
		local parts = {}

		for i = 1, #value do
			parts[i] = literal(value[i])
		end

		return #parts > 0 and "{ " .. table_concat(parts, ", ") .. " }" or "{}"
	end

	return tostring(value)
end

local function record_literal(record)
	local keys = {}

	for key in pairs(record) do
		keys[#keys + 1] = key
	end

	table_sort(keys)

	local parts = {}

	for i = 1, #keys do
		parts[i] = keys[i] .. " = " .. literal(record[keys[i]])
	end

	return "{ " .. table_concat(parts, ", ") .. " }"
end

local count = 0

if type(BuffTemplates) == "table" and not is_proxy(BuffTemplates) then
	for _, template in pairs(BuffTemplates) do
		if type(template) == "table" and not is_proxy(template) then
			count = count + 1
		end
	end
end

table_sort(failures)

local lines = { "return {", "\ttemplates = " .. count .. ",", "\tsources = {" }

for _, record in ipairs(Status.source_values()) do
	lines[#lines + 1] = "\t\t" .. record_literal(record) .. ","
end

lines[#lines + 1] = "\t},"
lines[#lines + 1] = "\ttiming = {"

for _, record in ipairs(timing) do
	lines[#lines + 1] = "\t\t" .. record_literal(record) .. ","
end

lines[#lines + 1] = "\t},"
lines[#lines + 1] = "\tlogs = " .. literal(logs) .. ","
lines[#lines + 1] = "\tfailures = " .. literal(failures) .. ","
lines[#lines + 1] = "}"
io.write(table_concat(lines, "\n"), "\n")
