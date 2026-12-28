-- Compares two recordings that record.lua wrote with --compare, frame by frame: for example the world
-- markers against Path R on the same scenario and config.
--
-- Within a frame the order of the calls does not count, and neither does a bar's layer: each
-- rect's, bitmap's and text's z becomes the pass's place in the bar's layers, (z - start - 3) % 10
-- below start + 303 and z - start - 303 from there on, where start is the element's draw layer from
-- the file's header; a bitmap's and a text's place is then taken modulo 10. The world markers count
-- every marker in view for the layers, Path R counts only the bars it draws
-- (hud_element_world_markers.lua:603-606; HealthbarsDraw.lua), so one of them can be at the cap
-- where the other is not. Numbers compare within the tolerance.
--
-- A bitmap pairs by its material, flags, options without the colour, and place: the bar's end cap,
-- or a status icon, which is drawn 10 layers above its bar's first pass (HealthbarsLayout.lua's
-- ICON_Z) and so lands on place 10 at the cap and on 0 below it, until taken modulo 10. A text
-- (Gui2.slug_text) pairs by its text, font, box, options without the colour, and place (a damage
-- number's order can pass the 10 places; a status text is drawn 11 layers above, TEXT_Z); its
-- position, font size and colour compare within the tolerance, its font size where a rect's size
-- does. A number text and the same digits as a string do not pair: record.lua writes the number with
-- five decimals. A status text's box (25 x 25) and options (its alignments, line spacing and shadow)
-- keep it apart from a damage number, a DPS report or a label (600 x 6, none of those options).
--
-- A call without an equal one on the other side is paired with the closest kind of difference:
-- - LOS transition: the same rect, bitmap or text at the same place with only the colour's alpha
--   different. In the configs without walls or status displays that is the line of sight still
--   fading on one side; anything else that changes only a bar's alpha (its window's fade) counts
--   here too;
-- - size, colour: at the same place, with another size (a text's font size), or another colour;
-- - position: the same size and colour within POSITION_RADIUS pixels;
-- - presence: no partner at all ("only_a", "only_b").
-- Other calls (bitmap_uv, and lines that do not parse) count as equal only when their lines are the
-- same.
--
-- Usage: luajit compare.lua <a> <b> [--bars-only] [--tol 1e-3] [--show 10]
--   --bars-only  keeps only the rects and the bars' end-cap bitmap
--   --tol        the tolerance for every number (default 1e-3)
--   --show       how many differences other than LOS transitions to print (default 10)
-- The last line is "compare: ..." with the counts. The exit code is 1 when the files differ in more
-- than LOS transitions, or do not have the same frames.
local paths = {}
local BARS_ONLY = false
local TOL = 1e-3
local SHOW = 10

do
	local i = 1

	while i <= #arg do
		local a = arg[i]

		if a == "--bars-only" then
			BARS_ONLY = true
		elseif a == "--tol" then
			i = i + 1
			TOL = tonumber(arg[i])
		elseif a == "--show" then
			i = i + 1
			SHOW = tonumber(arg[i])
		else
			paths[#paths + 1] = a
		end

		i = i + 1
	end
end

if #paths ~= 2 or not TOL or not SHOW then
	io.stderr:write("usage: luajit compare.lua <a> <b> [--bars-only] [--tol 1e-3] [--show 10]\n")
	os.exit(2)
end

local CAP_MATERIAL = "content/ui/materials/bars/simple/end"
-- A rect or bitmap moved by more than this is not paired as the same one moved: two bars that only
-- look alike would be.
local POSITION_RADIUS = 20
local abs, floor = math.abs, math.floor

-- Reads a recording one frame at a time.
local function open_recording(path)
	local file = assert(io.open(path, "rb"))
	local line = file:read("*l")
	local header = {}

	line = line and line:gsub("\r$", "")

	if not line or not line:match("^# bench ") then
		io.stderr:write(path .. ": not a file of record.lua --compare (no \"# bench\" header)\n")
		os.exit(2)
	end

	for key, value in line:gmatch("([%w_]+)=(%S+)") do
		header[key] = value
	end

	line = file:read("*l")

	local recording = { path = path, header = header }

	-- Returns the next frame's number and its call lines, or nil at the end.
	function recording.next_frame()
		if not line then
			return nil
		end

		line = line:gsub("\r$", "")

		local number = tonumber(line:match("^# frame (%d+)$"))

		if not number then
			io.stderr:write(path .. ": expected a \"# frame\" line, got " .. line .. "\n")
			os.exit(2)
		end

		local lines = {}

		line = file:read("*l")

		while line and not line:match("^# frame ") do
			lines[#lines + 1] = line:gsub("\r$", "")
			line = file:read("*l")
		end

		return number, lines
	end

	return recording
end

local function vector(token)
	if not token then
		return nil
	end

	local x, y, z = token:match("^{1=([^,]+),2=([^,]+),3=([^}]+)}$")

	return tonumber(x), tonumber(y), tonumber(z)
end

-- A rect, bitmap or text as fields; anything else as its line. A text's line is record.lua's
-- "slug_text <text> <font> <font size> <position> <box> <options>", whose text may hold spaces ("123
-- DPS", a label), so it is read from the end. Its font size stands where a rect's width does.
local function parse(line, start_layer)
	local name = line:match("^(%S+)")
	local position, options, extra, w, h
	local cap = false

	if name == "slug_text" then
		local text, font, font_size, box

		text, font, font_size, position, box, options = line:match("^slug_text (.*) (%S+) (%S+) (%S+) (%S+) (%S+)$")
		w, h = tonumber(font_size), 0
		extra = text and text .. " " .. font .. " " .. box
	else
		local tokens = {}
		local size

		for token in line:gmatch("%S+") do
			tokens[#tokens + 1] = token
		end

		if name == "rect" and #tokens == 4 then
			position, size, options, extra = tokens[2], tokens[3], tokens[4], ""
		elseif name == "bitmap" and #tokens == 6 then
			position, size, options, extra = tokens[4], tokens[5], tokens[6], tokens[2] .. " " .. tokens[3]
			cap = tokens[2] == CAP_MATERIAL
		end

		w, h = vector(size)
	end

	if not extra then
		return { name = name, line = line, generic = true, cap = false }
	end

	local x, y, z = vector(position)
	local a, r, g, b = options:match("color={1=([^,]+),2=([^,]+),3=([^,]+),4=([^}]+)}")
	local rest = options:gsub("color={[^}]*},?", "")

	if not (x and w and a) then
		return { name = name, line = line, generic = true, cap = false }
	end

	z = floor(z + 0.5) - start_layer

	local pass = z >= 303 and z - 303 or (z - 3) % 10

	-- A damage number's pass is 2 plus its order (998ccc2's HealthbarMarker.lua:553, 694, frozen in
	-- tests/Healthbars/fixtures/legacy/), which can pass the 10 places of a bar's layers: from the 9th
	-- number on, it is 10 or more at the layer cap and wraps below it, and the two renderers count
	-- layers differently. A status slot's icon and text are 10 and 11 places above the bar's first
	-- (HealthbarsLayout.lua's ICON_Z and TEXT_Z) and do the same. So a text's and a bitmap's pass is
	-- taken modulo 10.
	if name == "slug_text" or name == "bitmap" then
		pass = pass % 10
	end

	return {
		name = name,
		line = line,
		generic = false,
		cap = cap,
		key = name .. " " .. extra .. " " .. rest .. " pass=" .. pass,
		x = x,
		y = y,
		w = w,
		h = h,
		a = tonumber(a),
		r = tonumber(r),
		g = tonumber(g),
		b = tonumber(b),
	}
end

local function near(u, v)
	return abs(u - v) <= TOL
end

local function same_place(p, q)
	return near(p.x, q.x) and near(p.y, q.y)
end

local function same_size(p, q)
	return near(p.w, q.w) and near(p.h, q.h)
end

local function same_rgb(p, q)
	return near(p.r, q.r) and near(p.g, q.g) and near(p.b, q.b)
end

local function by_x(p, q)
	if p.x ~= q.x then
		return p.x < q.x
	end

	return p.y < q.y
end

local counts = {
	frames = 0,
	lines_a = 0,
	lines_b = 0,
	equal = 0,
	los_transition = 0,
	position = 0,
	size = 0,
	colour = 0,
	only_a = 0,
	only_b = 0,
	frames_differing = 0,
	frames_with_los_transitions = 0,
}
local shown = 0

local function report(frame, kind, p, q)
	if shown < SHOW then
		shown = shown + 1
		print(string.format("frame %d %s:\n  a: %s\n  b: %s", frame, kind, p and p.line or "-", q and q.line or "-"))
	end
end

-- Pairs the calls of one bucket (same call, material, options and pass). Returns the number of
-- differences other than LOS transitions, and the number of LOS transitions.
local function compare_bucket(frame, A, B)
	table.sort(A, by_x)
	table.sort(B, by_x)

	local used_a, used_b = {}, {}
	local n_b = #B
	local lo = 1

	-- Equal within the tolerance. B is sorted by x, so the search starts at the first x in reach.
	for i = 1, #A do
		local p = A[i]

		while lo <= n_b and B[lo].x < p.x - TOL do
			lo = lo + 1
		end

		local j = lo

		while j <= n_b and B[j].x <= p.x + TOL do
			local q = B[j]

			if not used_b[j] and near(p.y, q.y) and same_size(p, q) and same_rgb(p, q) and near(p.a, q.a) then
				used_a[i], used_b[j] = true, true
				counts.equal = counts.equal + 1

				break
			end

			j = j + 1
		end
	end

	local differences, transitions = 0, 0

	-- At the same place: size, colour or only the alpha.
	for i = 1, #A do
		if not used_a[i] then
			local p = A[i]

			for j = 1, n_b do
				local q = B[j]

				if not used_b[j] and same_place(p, q) then
					used_a[i], used_b[j] = true, true

					local kind = not same_size(p, q) and "size" or not same_rgb(p, q) and "colour" or "los_transition"

					counts[kind] = counts[kind] + 1

					if kind == "los_transition" then
						transitions = transitions + 1
					else
						differences = differences + 1
						report(frame, kind, p, q)
					end

					break
				end
			end
		end
	end

	-- The same size and colour nearby: the nearest one.
	for i = 1, #A do
		if not used_a[i] then
			local p = A[i]
			local best, best_d2 = nil, POSITION_RADIUS * POSITION_RADIUS

			for j = 1, n_b do
				local q = B[j]

				if not used_b[j] and same_size(p, q) and same_rgb(p, q) and near(p.a, q.a) then
					local dx, dy = q.x - p.x, q.y - p.y
					local d2 = dx * dx + dy * dy

					if d2 <= best_d2 then
						best, best_d2 = j, d2
					end
				end
			end

			if best then
				used_a[i], used_b[best] = true, true
				counts.position = counts.position + 1
				differences = differences + 1
				report(frame, "position", p, B[best])
			end
		end
	end

	for i = 1, #A do
		if not used_a[i] then
			counts.only_a = counts.only_a + 1
			differences = differences + 1
			report(frame, "only in a", A[i], nil)
		end
	end

	for j = 1, n_b do
		if not used_b[j] then
			counts.only_b = counts.only_b + 1
			differences = differences + 1
			report(frame, "only in b", nil, B[j])
		end
	end

	return differences, transitions
end

local a = open_recording(paths[1])
local b = open_recording(paths[2])
local start_a = tonumber(a.header.draw_layer) or 0
local start_b = tonumber(b.header.draw_layer) or 0
local frame_mismatch = false

while true do
	local frame_a, lines_a = a.next_frame()
	local frame_b, lines_b = b.next_frame()

	if not frame_a or not frame_b then
		frame_mismatch = frame_a ~= frame_b

		break
	end

	if frame_a ~= frame_b then
		frame_mismatch = true

		break
	end

	counts.frames = counts.frames + 1

	local buckets, keys = {}, {}
	local generic = {}

	local function add(lines, side, start_layer)
		for i = 1, #lines do
			local call = parse(lines[i], start_layer)

			if not BARS_ONLY or call.name == "rect" or call.cap then
				counts["lines_" .. side] = counts["lines_" .. side] + 1

				if call.generic then
					local entry = generic[call.line] or { a = 0, b = 0 }

					generic[call.line] = entry
					entry[side] = entry[side] + 1
				else
					local bucket = buckets[call.key]

					if not bucket then
						bucket = { a = {}, b = {} }
						buckets[call.key] = bucket
						keys[#keys + 1] = call.key
					end

					local list = bucket[side]

					list[#list + 1] = call
				end
			end
		end
	end

	add(lines_a, "a", start_a)
	add(lines_b, "b", start_b)

	local differences, transitions = 0, 0

	for i = 1, #keys do
		local bucket = buckets[keys[i]]
		local d, l = compare_bucket(frame_a, bucket.a, bucket.b)

		differences = differences + d
		transitions = transitions + l
	end

	for line, entry in pairs(generic) do
		local n = math.min(entry.a, entry.b)

		counts.equal = counts.equal + n

		if entry.a > n then
			counts.only_a = counts.only_a + entry.a - n
			differences = differences + entry.a - n
			report(frame_a, "only in a", { line = line }, nil)
		elseif entry.b > n then
			counts.only_b = counts.only_b + entry.b - n
			differences = differences + entry.b - n
			report(frame_a, "only in b", nil, { line = line })
		end
	end

	if differences > 0 then
		counts.frames_differing = counts.frames_differing + 1
	end

	if transitions > 0 then
		counts.frames_with_los_transitions = counts.frames_with_los_transitions + 1
	end
end

if frame_mismatch then
	print("the files do not have the same frames")
end

print(string.format(
	"compare: frames=%d lines_a=%d lines_b=%d equal=%d los_transition=%d position=%d size=%d colour=%d only_a=%d only_b=%d frames_differing=%d frames_with_los_transitions=%d a=%s/%s b=%s/%s",
	counts.frames, counts.lines_a, counts.lines_b, counts.equal, counts.los_transition, counts.position, counts.size,
	counts.colour, counts.only_a, counts.only_b, counts.frames_differing, counts.frames_with_los_transitions,
	tostring(a.header.renderer), tostring(a.header.config), tostring(b.header.renderer), tostring(b.header.config)))

local different = frame_mismatch or counts.position + counts.size + counts.colour + counts.only_a + counts.only_b > 0

os.exit(different and 1 or 0)
