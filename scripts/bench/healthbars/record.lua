-- Runs bench.lua and writes every draw call that can put a pixel on screen to a file: Gui2.rect,
-- Gui2.bitmap, Gui2.bitmap_uv and Gui2.slug_text, each with all its arguments (position with layer,
-- size, colour, text, font size, options). Calls that cannot show anything are left out: a colour
-- with alpha 0, and a text draw of the empty string.
-- Two versions of the mod that write the same file for the same scenario and config draw the same.
--
-- With --compare the file is for compare.lua instead, which compares two files frame by frame with
-- a tolerance, for example the world markers against Path R: a header line and a "# frame N" line
-- before each frame's calls, and a rect or bitmap 0 wide or high is left out too (it cannot put a
-- pixel on screen; the world markers draw such rects every frame, Path R never does). Without
-- --compare the file is as it always was.
-- Usage: luajit -joff record.lua [--compare] <out file> <game source> <Healthbars folder> [scenario] [config] [frames] [options]
-- The options are bench.lua's (renderer=, los=, peer=, schedule=, boss=, occupant=, marks=) and go to it
-- as they are; with boss=N the boss health element's draws are recorded with the rest, sorted (see
-- boss_lines).
local COMPARE = false
local args = {}

for i = 1, #arg do
	if arg[i] == "--compare" then
		COMPARE = true
	else
		args[#args + 1] = arg[i]
	end
end

local out_path = args[1]
local bench_dir = arg[0]:match("^(.*)[/\\]") or "."

if not out_path or not args[3] then
	io.stderr:write("usage: luajit -joff record.lua [--compare] <out file> <game source> <Healthbars folder> [scenario] [config] [frames] [options]\n")
	os.exit(1)
end

local bench_path = bench_dir .. "/bench.lua"
local bench_args = { [0] = bench_path }

for i = 2, #args do
	bench_args[i - 1] = args[i]
end

arg = bench_args
package.path = bench_dir .. "/?.lua;" .. package.path

-- Loads the stand-ins first, so the draw functions are wrapped before the game's renderer keeps them.
local N = require("natives")

local out = assert(io.open(out_path, "wb"))
local format, concat, sort, tostring, type = string.format, table.concat, table.sort, tostring, type
local recorded, left_out, zero_area = 0, 0, 0

-- The boss health element (boss=N) draws each bar's widgets in `pairs` order
-- (hud_element_boss_health.lua:401-405), and current LuaJIT 2.1 builds seed their string hashes in
-- every process, so that order can change from one run to the next. bench.lua marks the element's
-- draw; its lines are kept and written sorted at its end, so that a recording with boss=N is the
-- same in every run. Without boss=N nothing changes.
local boss_lines

N.boss_draw_hook = function(starting)
	if starting then
		boss_lines = {}

		return
	end

	local lines = boss_lines

	boss_lines = nil

	if lines then
		sort(lines)

		for i = 1, #lines do
			out:write(lines[i], "\n")
		end
	end
end

if COMPARE then
	-- bench.lua calls it at the start of every frame, and has set bench_info by then, with the
	-- renderer that draws: the one renderer= names, else the tree's own (bench.lua, "Load the mod").
	N.frame_hook = function(frame)
		if frame == 1 then
			local info = N.bench_info or {}

			out:write(format("# bench renderer=%s config=%s draw_layer=%s\n", tostring(info.renderer),
				tostring(info.config), tostring(info.draw_layer)))
		end

		out:write("# frame ", frame, "\n")
	end
end

-- The size argument of a rect or bitmap call.
local SIZE_ARGUMENT = { rect = 3, bitmap = 5 }

local function no_area(name, ...)
	local index = SIZE_ARGUMENT[name]
	local size = index and select(index, ...)

	return type(size) == "table" and (size[1] == 0 or size[2] == 0)
end

local function serialize(value, depth)
	local kind = type(value)

	if kind == "number" then
		return format("%.5f", value)
	elseif kind == "table" then
		if depth > 3 then
			return "{...}"
		end

		local keys = {}

		for key in pairs(value) do
			keys[#keys + 1] = key
		end

		sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)

		local parts = {}

		for i = 1, #keys do
			local key = keys[i]

			parts[i] = tostring(key) .. "=" .. serialize(rawget(value, key), depth + 1)
		end

		return "{" .. concat(parts, ",") .. "}"
	end

	return tostring(value)
end

local function invisible(name, ...)
	for i = 1, select("#", ...) do
		local argument = select(i, ...)

		if type(argument) == "table" then
			local color = rawget(argument, "color")

			if type(color) == "table" and color[1] == 0 then
				return true
			end
		end
	end

	if name == "slug_text" then
		local text = select(2, ...)

		return text == nil or text == ""
	end

	return false
end

for _, name in ipairs({ "rect", "bitmap", "bitmap_uv", "slug_text" }) do
	local original = Gui2[name]

	rawset(Gui2, name, function(...)
		if invisible(name, ...) then
			left_out = left_out + 1
		elseif COMPARE and no_area(name, ...) then
			left_out = left_out + 1
			zero_area = zero_area + 1
		else
			local parts = { name }

			-- Argument 1 is the gui.
			for i = 2, select("#", ...) do
				parts[#parts + 1] = serialize((select(i, ...)), 0)
			end

			recorded = recorded + 1

			if boss_lines then
				boss_lines[#boss_lines + 1] = concat(parts, " ")
			else
				out:write(concat(parts, " "), "\n")
			end
		end

		return original(...)
	end)
end

dofile(bench_path)
out:close()
if COMPARE then
	io.stderr:write(format("recorded=%d left_out=%d (0 wide or high: %d)\n", recorded, left_out, zero_area))
else
	io.stderr:write(format("recorded=%d left_out=%d\n", recorded, left_out))
end
