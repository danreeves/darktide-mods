-- Compiles every Healthbars Lua file and lists the globals it reads and writes, from the
-- bytecode (`GGET` / `GSET`), like `luajit -bl` does. A read of a name that is not in the
-- allowlist below is most likely a typo or a missing `local`, and any global write is a leak.
--
-- Run from the repository root:
--   luajit tests/Healthbars/check_globals.lua            -- check, exit code 1 on a finding
--   luajit tests/Healthbars/check_globals.lua --list     -- print every global per file

local bc = require("jit.bc")

local ROOT = (arg and arg[0] or ""):gsub("[/\\]?tests[/\\]Healthbars[/\\]check_globals%.lua$", "")
ROOT = ROOT == "" and "" or ROOT .. "/"

local files = dofile(ROOT .. "tests/Healthbars/support/files.lua")

-- Lua and LuaJIT built-ins.
local LUA = {
	"_G", "arg", "assert", "bit", "coroutine", "debug", "error", "getfenv", "getmetatable", "ipairs", "jit",
	"load", "loadstring", "math", "next", "os", "pairs", "pcall", "print", "rawequal", "rawget", "rawset",
	"require", "select", "setfenv", "setmetatable", "string", "table", "tonumber", "tostring", "type", "unpack",
	"xpcall",
}

-- Globals the game, the mod loader and DMF define. Add a name here only after checking that one of
-- them really provides it.
local GAME = {
	"ALIVE", "Actor", "Application", "CLASS", "Camera", "Color", "GameSession", "Gui", "Gui2", "GuiMaterialFlag",
	"HEALTH_ALIVE", "Localize", "Managers", "Quaternion", "RESOLUTION_LOOKUP", "Script", "ScriptUnit", "Unit",
	"Vector3", "class", "fassert", "get_mod", "new_mod",
}

local allowed = {}

for _, list in ipairs({ LUA, GAME }) do
	for i = 1, #list do
		allowed[list[i]] = true
	end
end

local function globals_of(path)
	local chunk, err = loadfile(path)

	if not chunk then
		return nil, err
	end

	local lines = {}
	local out = {
		write = function(_, ...)
			local parts = { ... }

			for i = 1, #parts do
				lines[#lines + 1] = parts[i]
			end
		end,
		flush = function() end,
	}

	bc.dump(chunk, out, true)

	local reads, writes = {}, {}

	for line in table.concat(lines):gmatch("[^\n]+") do
		local op, name = line:match("(G[GS]ET)%s.-;%s*\"([^\"]+)\"")

		if op == "GGET" then
			reads[name] = (reads[name] or 0) + 1
		elseif op == "GSET" then
			writes[name] = (writes[name] or 0) + 1
		end
	end

	return reads, writes
end

local function sorted_keys(t)
	local keys = {}

	for k in pairs(t) do
		keys[#keys + 1] = k
	end

	table.sort(keys)

	return keys
end

local list_mode = arg and arg[1] == "--list"
local findings = 0

for i = 1, #files.mod_files do
	local path = files.mod_files[i]
	local reads, writes = globals_of(ROOT .. path)

	if not reads then
		print("COMPILE ERROR " .. tostring(writes))
		findings = findings + 1
	elseif list_mode then
		print(path)
		print("  reads:  " .. table.concat(sorted_keys(reads), ", "))
		print("  writes: " .. table.concat(sorted_keys(writes), ", "))
	else
		for _, name in ipairs(sorted_keys(reads)) do
			if not allowed[name] then
				print(string.format("%s: reads unknown global '%s'", path, name))
				findings = findings + 1
			end
		end

		for _, name in ipairs(sorted_keys(writes)) do
			print(string.format("%s: writes global '%s'", path, name))
			findings = findings + 1
		end
	end
end

if not list_mode then
	print(findings == 0 and "check_globals: ok" or string.format("check_globals: %d finding(s)", findings))
	os.exit(findings == 0 and 0 or 1)
end
