-- Runs bench.lua and writes every draw call that can put a pixel on screen to a file: Gui2.rect,
-- Gui2.bitmap, Gui2.bitmap_uv and Gui2.slug_text, each with all its arguments (position with layer,
-- size, colour, text, font size, options). Calls that cannot show anything are left out: a colour
-- with alpha 0, and a text draw of the empty string.
-- Two versions of the mod that write the same file for the same scenario and config draw the same.
-- Usage: luajit -joff record.lua <out file> <game source> <Healthbars folder> [scenario] [config] [frames]
local out_path = arg[1]
local bench_dir = arg[0]:match("^(.*)[/\\]") or "."

if not out_path or not arg[3] then
	io.stderr:write("usage: luajit -joff record.lua <out file> <game source> <Healthbars folder> [scenario] [config] [frames]\n")
	os.exit(1)
end

local bench_path = bench_dir .. "/bench.lua"
local bench_args = { [0] = bench_path }

for i = 2, #arg do
	bench_args[i - 1] = arg[i]
end

arg = bench_args
package.path = bench_dir .. "/?.lua;" .. package.path

-- Loads the stand-ins first, so the draw functions are wrapped before the game's renderer keeps them.
require("natives")

local out = assert(io.open(out_path, "wb"))
local format, concat, sort, tostring, type = string.format, table.concat, table.sort, tostring, type
local recorded, left_out = 0, 0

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
		else
			local parts = { name }

			-- Argument 1 is the gui.
			for i = 2, select("#", ...) do
				parts[#parts + 1] = serialize((select(i, ...)), 0)
			end

			recorded = recorded + 1
			out:write(concat(parts, " "), "\n")
		end

		return original(...)
	end)
end

dofile(bench_path)
out:close()
io.stderr:write(format("recorded=%d left_out=%d\n", recorded, left_out))
