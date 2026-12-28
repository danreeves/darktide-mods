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
-- It loads the game's files with tools/game_loader.lua, which puts stand-ins into this process's
-- globals, so it runs as a process of its own (test_status.lua starts it through io.popen); the engine
-- itself runs in an environment with Lua's built-ins only.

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

local table_concat, table_sort, string_format = table.concat, table.sort, string.format

-- The engine's environment: Lua's built-ins, before the game's utilities extend them.
local ENGINE_GLOBALS = {
	math = { ceil = math.ceil, floor = math.floor, huge = math.huge, min = math.min, pow = math.pow },
	string = { format = string.format },
	table = { clear = require("table.clear"), new = require("table.new"), sort = table.sort,
		concat = table.concat },
	bit = bit,
	error = error,
	next = next,
	pairs = pairs,
	rawget = rawget,
	tostring = tostring,
	type = type,
}

local Game = dofile(root .. "tests/Healthbars/tools/game_loader.lua")(source_root)
local is_proxy, failures = Game.is_proxy, Game.failures
local BuffSettings = Game.load("scripts/settings/buff/buff_settings")
local BuffTemplates = Game.load("scripts/settings/buff/buff_templates")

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
