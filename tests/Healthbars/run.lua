-- Runs the Healthbars unit tests outside the game.
--
-- From the repository root:
--   luajit tests/Healthbars/run.lua            -- every test file
--   luajit tests/Healthbars/run.lua settings   -- only test files whose name contains "settings"
--
-- The game runs Lua with the JIT compiler off, so the tests do too.

if jit then
	jit.off()
end

local ROOT = (arg and arg[0] or ""):gsub("[/\\]?tests[/\\]Healthbars[/\\]run%.lua$", "")
ROOT = ROOT == "" and "" or ROOT .. "/"

-- Test files, in the order they run. Each returns an array of { name, function(t) }.
local TEST_FILES = {
	"test_load",
	"test_settings",
	"test_packages",
	"test_lifecycle",
	"test_marker",
	"test_hooks",
	"test_bench",
}

local Env = dofile(ROOT .. "tests/Healthbars/support/env.lua")
local t = dofile(ROOT .. "tests/Healthbars/support/t.lua")

Env.root = ROOT
t.Env = Env
t.root = ROOT

local filter = arg and arg[1]
local passed, failed = 0, 0

for _, file_name in ipairs(TEST_FILES) do
	if not filter or file_name:find(filter, 1, true) then
		local tests = dofile(ROOT .. "tests/Healthbars/" .. file_name .. ".lua")

		for i = 1, #tests do
			local name, fn = tests[i][1], tests[i][2]
			local ok, err = xpcall(function()
				fn(t)
			end, debug.traceback)

			if ok then
				passed = passed + 1
				print("ok   " .. file_name .. ": " .. name)
			else
				failed = failed + 1
				print("FAIL " .. file_name .. ": " .. name)
				print("     " .. tostring(err):gsub("\n", "\n     "))
			end
		end
	end
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
