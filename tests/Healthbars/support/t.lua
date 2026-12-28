-- Assertions for the Healthbars tests. A failed assertion raises an error that the runner
-- reports with the test's name.

local t = {}

local function describe(value)
	if type(value) == "string" then
		return string.format("%q", value)
	end

	return tostring(value)
end

local function fail(message, level)
	error(message, (level or 1) + 2)
end

function t.fail(message)
	fail(message or "failed")
end

function t.ok(value, message)
	if not value then
		fail(message or "expected a true value, got " .. describe(value))
	end

	return value
end

function t.eq(actual, expected, message)
	if actual ~= expected then
		fail(string.format("%sexpected %s, got %s", message and message .. ": " or "", describe(expected),
			describe(actual)))
	end
end

function t.near(actual, expected, epsilon, message)
	if type(actual) ~= "number" or math.abs(actual - expected) > (epsilon or 1e-9) then
		fail(string.format("%sexpected %s (±%s), got %s", message and message .. ": " or "", describe(expected),
			describe(epsilon or 1e-9), describe(actual)))
	end
end

local function same(a, b, path, seen)
	if a == b then
		return true
	end

	if type(a) ~= "table" or type(b) ~= "table" then
		return false, string.format("%s: expected %s, got %s", path, describe(b), describe(a))
	end

	seen = seen or {}

	if seen[a] == b then
		return true
	end

	seen[a] = b

	for k, v in pairs(b) do
		local ok, why = same(a[k], v, path .. "." .. tostring(k), seen)

		if not ok then
			return false, why
		end
	end

	for k in pairs(a) do
		if b[k] == nil then
			return false, string.format("%s.%s: unexpected value %s", path, tostring(k), describe(a[k]))
		end
	end

	return true
end

-- Deep comparison of two values.
function t.same(actual, expected, message)
	local ok, why = same(actual, expected, "value")

	if not ok then
		fail((message and message .. ": " or "") .. why)
	end
end

-- Ends the test as skipped; the runner counts it apart from passes and failures.
local SKIP = {}

t.SKIP = SKIP

function t.skip(reason)
	error(setmetatable({ reason = reason }, SKIP), 0)
end

-- Skips the test when there is no copy of the game's source (support/env.lua, Env.game_source).
function t.need_game_source()
	if not t.Env.game_source() then
		t.skip("no copy of the game's source; set HB_GAME_SOURCE to the folder that holds its `scripts` folder")
	end
end

-- Calls `fn` and expects it to raise an error whose message contains `pattern` (plain text).
function t.raises(fn, pattern, message)
	local ok, err = pcall(fn)

	if ok then
		fail(message or "expected an error")
	end

	if pattern and not tostring(err):find(pattern, 1, true) then
		fail(string.format("%serror %s does not contain %s", message and message .. ": " or "", describe(err),
			describe(pattern)))
	end

	return err
end

return t
