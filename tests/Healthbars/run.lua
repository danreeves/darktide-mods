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
	"test_hooks",
	"test_stagger",
	"test_bench",
	"test_compare",
	"test_numbers",
	"test_records",
	"test_r_parity",
	"test_sight",
	"test_cover",
	"test_draw",
	"test_texts",
	"test_element",
	"test_alloc",
	"test_layout",
	"test_boss",
	"test_boss_numbers",
	"test_status",
	"test_status_parity",
	"test_renewals",
	"test_audit",
}

local Env = dofile(ROOT .. "tests/Healthbars/support/env.lua")
local t = dofile(ROOT .. "tests/Healthbars/support/t.lua")

Env.root = ROOT
t.Env = Env
t.root = ROOT

-- The interpreter running the tests (the first word of the command line), for a test that runs a
-- script of its own, such as the bench's parity.lua.
do
	local first = -1

	while arg and arg[first - 1] do
		first = first - 1
	end

	t.interpreter = arg and arg[first] or "luajit"
end

local filter = arg and arg[1]
local passed, failed, skipped = 0, 0, 0

-- A skipped test (t.skip) ends with the SKIP marker, which keeps its reason; anything else gets
-- the traceback.
local function on_error(err)
	if getmetatable(err) == t.SKIP then
		return err
	end

	return debug.traceback(err)
end

for _, file_name in ipairs(TEST_FILES) do
	if not filter or file_name:find(filter, 1, true) then
		local tests = dofile(ROOT .. "tests/Healthbars/" .. file_name .. ".lua")

		for i = 1, #tests do
			local name, fn = tests[i][1], tests[i][2]
			local ok, err = xpcall(function()
				fn(t)
			end, on_error)

			if ok then
				passed = passed + 1
				print("ok   " .. file_name .. ": " .. name)
			elseif getmetatable(err) == t.SKIP then
				skipped = skipped + 1
				print("skip " .. file_name .. ": " .. name .. " (" .. tostring(err.reason) .. ")")
			else
				failed = failed + 1
				print("FAIL " .. file_name .. ": " .. name)
				print("     " .. tostring(err):gsub("\n", "\n     "))
			end
		end
	end
end

if skipped > 0 then
	print(string.format("%d passed, %d failed, %d skipped", passed, failed, skipped))
else
	print(string.format("%d passed, %d failed", passed, failed))
end
os.exit(failed == 0 and 0 or 1)
