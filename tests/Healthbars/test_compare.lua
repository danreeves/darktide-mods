-- The offline bench's compare.lua, which compares two recordings of record.lua --compare frame by
-- frame (scripts/bench/healthbars/README.md): on small recordings written here, and on the bench's
-- own fight drawn by the world markers and by Path R (needs the game source).

local function quote(text)
	return '"' .. text:gsub('"', '\\"') .. '"'
end

-- Runs a Lua script with the interpreter that runs the tests; returns its output and whether it
-- exited with 0.
local function run(t, script, ...)
	local parts = { quote(t.interpreter), "-joff", quote(t.root .. script) }

	for i = 1, select("#", ...) do
		parts[#parts + 1] = quote((select(i, ...)))
	end

	-- The marker after the script says it exited with 0: io.popen's close gives no exit code here.
	local command = table.concat(parts, " ") .. " 2>&1 && echo EXIT_OK"

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	local ok = output:find("EXIT_OK", 1, true) ~= nil

	return output:gsub("EXIT_OK%s*$", ""), ok
end

local function temp_folder()
	return (os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"):gsub("[/\\]+$", "")
end

local counter = 0

local function temp_path(name)
	counter = counter + 1

	return string.format("%s/hb_compare_%d_%d_%s", temp_folder(), os.time(), counter, name)
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))

	file:write(text)
	file:close()
end

-- A recording with record.lua --compare's layout: the header, then each frame's mark and calls.
local function recording(draw_layer, frames)
	local lines = { string.format("# bench renderer=test config=bars draw_layer=%d", draw_layer) }

	for f = 1, #frames do
		lines[#lines + 1] = "# frame " .. f

		for i = 1, #frames[f] do
			lines[#lines + 1] = frames[f][i]
		end
	end

	return table.concat(lines, "\n") .. "\n"
end

local function rect(x, y, z, w, h, a, r, g, b)
	return string.format(
		"rect {1=%.5f,2=%.5f,3=%.5f} {1=%.5f,2=%.5f,3=0.00000} {color={1=%.5f,2=%.5f,3=%.5f,4=%.5f},snap_pixel_positions=false}",
		x, y, z, w, h, a, r or 220, g or 20, b or 20)
end

local function cap(x, y, z, a)
	return string.format(
		"bitmap content/ui/materials/bars/simple/end 0.00000 {1=%.5f,2=%.5f,3=%.5f} {1=12.00000,2=18.00000,3=0.00000} {color={1=%.5f,2=255.00000,3=255.00000,4=255.00000},snap_pixel_positions=false}",
		x, y, z, a or 255)
end

-- Compares two recordings; returns the counts of the "compare:" line, the output and the exit.
local function compare(t, a, b, ...)
	local path_a, path_b = temp_path("a.txt"), temp_path("b.txt")

	write(path_a, a)
	write(path_b, b)

	local output, ok = run(t, "scripts/bench/healthbars/compare.lua", path_a, path_b, ...)

	os.remove(path_a)
	os.remove(path_b)

	local line = output:match("compare: [^\n]*")

	t.ok(line, "compare.lua printed no result:\n" .. output)

	local counts = {}

	for key, value in line:gmatch("([%w_]+)=(%d+)") do
		counts[key] = tonumber(value)
	end

	return counts, output, ok
end

return {
	{ "the same bars in another order and on other layers are equal", function(t)
		-- Side a counts 31 bars before this one (k = 31, past the cap: start + 303 + pass), side b
		-- only 2 (start + 3 + 20 + pass), both on start layer 7.
		local a = recording(7, {
			{ cap(100, 50, 7 + 303 + 4), rect(40, 56, 7 + 303 + 3, 120, 6, 255) },
			{ rect(41, 56, 7 + 303 + 3, 119.5, 6, 255), rect(160.5, 56, 7 + 303 + 0, 0.5, 6, 150, 0, 0, 0) },
		})
		local b = recording(7, {
			{ rect(40.0004, 56, 7 + 23 + 3, 120, 6, 255), cap(100, 50, 7 + 23 + 4) },
			{ rect(160.5, 56, 7 + 23 + 0, 0.5, 6, 150, 0, 0, 0), rect(41, 56, 7 + 23 + 3, 119.5, 6, 255) },
		})
		local counts, output, ok = compare(t, a, b)

		t.ok(ok, output)
		t.eq(counts.frames, 2)
		t.eq(counts.equal, 4)
		t.eq(counts.frames_differing, 0)
	end },

	{ "an alpha-only difference is a LOS transition and does not fail", function(t)
		local a = recording(0, { { rect(40, 56, 3 + 3, 120, 6, 255), cap(100, 50, 3 + 4, 255) } })
		local b = recording(0, { { rect(40, 56, 3 + 3, 120, 6, 127.5), cap(100, 50, 3 + 4, 127.5) } })
		local counts, output, ok = compare(t, a, b)

		t.ok(ok, output)
		t.eq(counts.los_transition, 2)
		t.eq(counts.equal, 0)
		t.eq(counts.frames_with_los_transitions, 1)
	end },

	{ "size, colour, position and presence differences fail and are told apart", function(t)
		local a = recording(0, {
			{
				rect(40, 56, 3, 100, 6, 255),
				rect(40, 70, 3, 120, 6, 255),
				rect(300, 56, 3, 120, 6, 255, 0, 0, 0),
				cap(500, 50, 7),
				rect(800, 56, 3, 120, 6, 255),
			},
		})
		local b = recording(0, {
			{
				rect(40, 56, 3, 90, 6, 255),
				rect(40, 70, 3, 120, 6, 255, 255, 255, 255),
				rect(306, 56, 3, 120, 6, 255, 0, 0, 0),
				cap(500, 50, 7),
				cap(900, 50, 7),
			},
		})
		local counts, output, ok = compare(t, a, b)

		t.ok(not ok, "the exit code says the files differ")
		t.eq(counts.equal, 1)
		t.eq(counts.size, 1)
		t.eq(counts.colour, 1)
		t.eq(counts.position, 1)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
		t.eq(counts.frames_differing, 1)
		t.ok(output:find("frame 1 size", 1, true), output)
	end },

	{ "a bar moved further than the radius is a presence difference, not a position one", function(t)
		local a = recording(0, { { cap(100, 50, 7) } })
		local b = recording(0, { { cap(400, 50, 7) } })
		local counts = compare(t, a, b)

		t.eq(counts.position, 0)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "numbers compare within the tolerance", function(t)
		local a = recording(0, { { rect(40, 56, 3, 120, 6, 255) } })
		local b = recording(0, { { rect(40.002, 56, 3, 120, 6, 255) } })

		t.eq(compare(t, a, b).equal, 0)
		t.eq(compare(t, a, b, "--tol", "0.01").equal, 1)
	end },

	{ "--bars-only leaves out text and other bitmaps; without it a text must match", function(t)
		local text = "slug_text hello content/ui/fonts/x 20.00000 {1=1.00000,2=2.00000,3=3.00000}"
		local icon = "bitmap content/ui/materials/icons/x 0.00000 {1=1.00000,2=2.00000,3=3.00000} {1=12.00000,2=18.00000,3=0.00000} {color={1=255.00000,2=255.00000,3=255.00000,4=255.00000},snap_pixel_positions=false}"
		local a = recording(0, { { rect(40, 56, 3, 120, 6, 255), text, icon } })
		local b = recording(0, { { rect(40, 56, 3, 120, 6, 255) } })
		local counts, output, ok = compare(t, a, b, "--bars-only")

		t.ok(ok, output)
		t.eq(counts.lines_a, 1)

		counts, output, ok = compare(t, a, b)
		t.ok(not ok, "the text and the icon are only in a")
		t.eq(counts.only_a, 2)

		counts, output, ok = compare(t, a, a)
		t.ok(ok, output)
		t.eq(counts.equal, 3)
	end },

	{ "files with other frames fail", function(t)
		local a = recording(0, { { cap(100, 50, 7) }, { cap(100, 50, 7) } })
		local b = recording(0, { { cap(100, 50, 7) } })
		local _, output, ok = compare(t, a, b)

		t.ok(not ok, "the exit code says the files differ")
		t.ok(output:find("do not have the same frames", 1, true), output)
	end },

	{ "the bench's fight: the world markers and Path R draw the same bars", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local markers, r = temp_path("markers.txt"), temp_path("r.txt")
		local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
			t.root .. "Healthbars", "heavy", "bars", "60", "los=assume_clear")

		t.ok(ok, "record.lua, markers:\n" .. output)
		output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", r, source, t.root .. "Healthbars",
			"heavy", "bars", "60", "renderer=r", "los=assume_clear")
		t.ok(ok, "record.lua, Path R:\n" .. output)

		local compared

		compared, ok = run(t, "scripts/bench/healthbars/compare.lua", markers, r, "--bars-only")
		os.remove(markers)
		os.remove(r)

		local line = compared:match("compare: [^\n]*")

		t.ok(line, "compare.lua printed no result:\n" .. compared)
		t.ok(ok, compared)
		-- 600 warm-up frames and 60 more, with bars on screen.
		t.eq(tonumber(line:match("frames=(%d+)")), 660)
		t.ok(tonumber(line:match("equal=(%d+)")) > 10000, line)
		t.eq(tonumber(line:match("los_transition=(%d+)")), 0, line)
	end },
}
