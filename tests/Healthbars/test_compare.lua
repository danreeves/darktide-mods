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

-- A Gui2.slug_text line as record.lua writes it: the text (a number with five decimals), the font,
-- the font size, the position, the box and the options, as the world markers' logic pass draws a
-- damage number, DPS report or label in the bench (flags and material flags 0).
local function text(value, x, y, z, font_size, a)
	return string.format(
		"slug_text %s content/ui/fonts/proxima_nova_bold %.5f {1=%.5f,2=%.5f,3=%.5f} {1=600.00000,2=6.00000,3=0.00000} {color={1=%.5f,2=255.00000,3=255.00000,4=255.00000},flags=0.00000,material_flags=0.00000,snap_pixel_positions=false}",
		type(value) == "number" and string.format("%.5f", value) or value, font_size, x, y, z, a or 255)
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

local CAP_LINE = "bitmap content/ui/materials/bars/simple/end "

-- Counts the calls of a text config's recording by kind: its texts, and among them the damage
-- numbers (number texts, written with five decimals), DPS reports and labels (loc keys in the
-- bench), the numbers drawn yellow (a weakspot hit) or orange (a critical hit), the labels that show
-- super armour; and the calls that are neither a bar's rect or end cap nor a text.
local function count_kinds(lines)
	local kinds = { texts = 0, numbers = 0, dps = 0, labels = 0, yellow = 0, orange = 0, super_armour = 0, others = 0 }

	for i = 1, #lines do
		local line = lines[i]

		if line:sub(1, 10) == "slug_text " then
			kinds.texts = kinds.texts + 1

			if line:match("^slug_text %-?%d+%.%d%d%d%d%d ") then
				kinds.numbers = kinds.numbers + 1

				if line:find(",2=255.00000,3=255.00000,4=0.00000}", 1, true) then
					kinds.yellow = kinds.yellow + 1
				elseif line:find(",2=255.00000,3=165.00000,4=0.00000}", 1, true) then
					kinds.orange = kinds.orange + 1
				end
			elseif line:match("^slug_text %d+ DPS ") then
				kinds.dps = kinds.dps + 1
			elseif line:match("^slug_text loc_") then
				kinds.labels = kinds.labels + 1

				if line:find("^slug_text loc_weapon_stats_display_super_armor ") then
					kinds.super_armour = kinds.super_armour + 1
				end
			end
		elseif line:sub(1, 1) ~= "#" and line:sub(1, 5) ~= "rect " and line:sub(1, #CAP_LINE) ~= CAP_LINE then
			kinds.others = kinds.others + 1
		end
	end

	return kinds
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

	{ "--bars-only leaves out text and other bitmaps; without it a text must pair", function(t)
		local label = text("Flak Armour", 41, 22, 3 + 2, 14.4)
		local icon = "bitmap content/ui/materials/icons/x 0.00000 {1=1.00000,2=2.00000,3=3.00000} {1=12.00000,2=18.00000,3=0.00000} {color={1=255.00000,2=255.00000,3=255.00000,4=255.00000},snap_pixel_positions=false}"
		local a = recording(0, { { rect(40, 56, 3, 120, 6, 255), label, icon } })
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

	{ "texts pair by text, font, box, options and pass, in another order and on other layers", function(t)
		-- A dead marker's damage numbers (order 0 and 1: passes 2 and 3), DPS report and label (pass
		-- 2), drawn by a marker past the layer cap on side a (start + 303 + pass) and by the third
		-- drawn record on side b (start + 3 + 20 + pass), both on start layer 7, in another order.
		local function marker(base)
			return {
				text(70, 696.5, 640.5, base + 2, 56.4),
				text(9, 734.5, 640.5, base + 3, 17),
				text("98 DPS", 696.5, 664.5, base + 2, 14.4),
				text("Flak Armour", 696.5, 606.5, base + 2, 14.4),
			}
		end

		local a_calls, b_calls = marker(7 + 303), marker(7 + 23)

		b_calls[1], b_calls[4] = b_calls[4], b_calls[1]

		local counts, output, ok = compare(t, recording(7, { a_calls }), recording(7, { b_calls }))

		t.ok(ok, output)
		t.eq(counts.equal, 4)
		t.eq(counts.lines_a, 4)

		-- An older number one slot further (pass 3 against 2) is another pass, so it does not pair
		-- with the newest one even at its place.
		counts, output, ok = compare(t, recording(0, { { text(70, 696.5, 640.5, 3 + 2, 17) } }),
			recording(0, { { text(70, 696.5, 640.5, 3 + 3, 17) } }))
		t.ok(not ok, "another pass")
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "a text's font and box are part of its key", function(t)
		local a = recording(0, { { text(70, 40, 80, 5, 17) } })
		local other_font = text(70, 40, 80, 5, 17):gsub("proxima_nova_bold", "other_font")
		local other_box = text(70, 40, 80, 5, 17):gsub("{1=600%.00000,2=6%.00000", "{1=800.00000,2=6.00000")

		t.ok(other_font ~= text(70, 40, 80, 5, 17) and other_box ~= text(70, 40, 80, 5, 17), "the lines changed")

		local counts, output, ok = compare(t, a, recording(0, { { other_font } }))

		t.ok(not ok, "another font:\n" .. output)
		t.eq(counts.equal, 0)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)

		counts, output, ok = compare(t, a, recording(0, { { other_box } }))
		t.ok(not ok, "another box:\n" .. output)
		t.eq(counts.equal, 0)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "a damage number past the 10 places of a layer pairs at the layer cap and below it", function(t)
		-- The 9th number (order 8, pass 2 + 8): at the cap z = start + 303 + 10, on the third drawn
		-- record z = start + 3 + 20 + 10, which wraps to place 0.
		local counts, output, ok = compare(t, recording(0, { { text(9, 1000, 640.5, 303 + 10, 17) } }),
			recording(0, { { text(9, 1000, 640.5, 23 + 10, 17) } }))

		t.ok(ok, output)
		t.eq(counts.equal, 1)
	end },

	{ "a text with spaces is read from the end, and pairs only with the same text", function(t)
		local a = recording(0, { { text("123 DPS", 40, 80, 5, 14.4), text("Flak Armour", 40, 46, 5, 14.4) } })
		local same = recording(0, { { text("Flak Armour", 40.0004, 46, 5, 14.4), text("123 DPS", 40, 80, 5, 14.4) } })
		local counts, output, ok = compare(t, a, same)

		-- The position compares within the tolerance, so the text was parsed, not compared as a line.
		t.ok(ok, output)
		t.eq(counts.equal, 2)

		counts, output, ok = compare(t, a, recording(0, { { text("123 DPS", 40, 80, 5, 14.4),
			text("Flak  Armour", 40, 46, 5, 14.4) } }))
		t.ok(not ok, "another text")
		t.eq(counts.equal, 1)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "a number text and the same digits as a string do not pair", function(t)
		local counts, output, ok = compare(t, recording(0, { { text(70, 40, 80, 5, 17) } }),
			recording(0, { { text("70", 40, 80, 5, 17) } }))

		t.ok(not ok, output)
		t.eq(counts.equal, 0)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "a text's font size compares within the tolerance, and beyond it is a size difference", function(t)
		local a = recording(0, { { text(70, 40, 80, 5, 56.4) } })
		local counts, output, ok = compare(t, a, recording(0, { { text(70, 40, 80, 5, 56.4004) } }))

		t.ok(ok, output)
		t.eq(counts.equal, 1)

		-- One frame of the expand apart: the same number at the same place, paired as a size difference.
		counts, output, ok = compare(t, a, recording(0, { { text(70, 40, 80, 5, 53.4) } }))
		t.ok(not ok, "the font size differs")
		t.eq(counts.size, 1)
		t.eq(counts.only_a, 0)
		t.eq(counts.only_b, 0)
		t.ok(output:find("frame 1 size", 1, true), output)
	end },

	{ "a text's alpha-only difference is a LOS transition; another colour is a colour difference", function(t)
		local a = recording(0, { { text(70, 40, 80, 5, 17, 255), text("Flak Armour", 40, 46, 5, 14.4, 255) } })
		local b = recording(0, { { text(70, 40, 80, 5, 17, 127.5), text("Flak Armour", 40, 46, 5, 14.4, 51) } })
		local counts, output, ok = compare(t, a, b)

		t.ok(ok, output)
		t.eq(counts.los_transition, 2)
		t.eq(counts.frames_with_los_transitions, 1)

		local yellow = text(70, 40, 80, 5, 17):gsub("4=255%.00000}", "4=0.00000}")

		counts, output, ok = compare(t, recording(0, { { text(70, 40, 80, 5, 17) } }), recording(0, { { yellow } }))
		t.ok(not ok, "white against yellow")
		t.eq(counts.colour, 1)
	end },

	{ "a line that does not parse counts as equal only when it is the same", function(t)
		local odd = "slug_text hello content/ui/fonts/x 20.00000 {1=1.00000,2=2.00000,3=3.00000}"
		local counts, output, ok = compare(t, recording(0, { { odd } }), recording(0, { { odd } }))

		t.ok(ok, output)
		t.eq(counts.equal, 1)

		counts = compare(t, recording(0, { { odd } }), recording(0, { { (odd:gsub("1=1%.00000", "1=1.00010")) } }))
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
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

	{ "the bench's text config drawn by the world markers pairs with itself, every text parsed", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local markers, moved = temp_path("text.txt"), temp_path("text_moved.txt")
		local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
			t.root .. "Healthbars", "heavy", "text", "60", "los=assume_clear")

		t.ok(ok, "record.lua, markers:\n" .. output)

		-- A copy with every text moved 0.0004 px right, within the tolerance: only a text that
		-- compare.lua parses still pairs; one it compared as a line would not.
		local file = assert(io.open(markers, "rb"))
		local lines = {}

		for line in file:lines() do
			if line:sub(1, 10) == "slug_text " then
				local head, x, tail = line:match("^(slug_text .+ %S+ %S+ ){1=([^,]+),([^ ]+ %S+ %S+)$")

				t.ok(head, line)
				line = head .. string.format("{1=%.5f,", tonumber(x) + 0.0004) .. tail
			end

			lines[#lines + 1] = line
		end

		file:close()
		write(moved, table.concat(lines, "\n") .. "\n")

		local compared

		compared, ok = run(t, "scripts/bench/healthbars/compare.lua", markers, moved)
		os.remove(markers)
		os.remove(moved)

		local line = compared:match("compare: [^\n]*")

		t.ok(line, "compare.lua printed no result:\n" .. compared)
		t.ok(ok, compared)
		t.eq(tonumber(line:match(" equal=(%d+)")), tonumber(line:match("lines_a=(%d+)")), line)

		-- Damage numbers, DPS reports and labels, and no DoT or debuff indicator (those are off): every
		-- call is a bar's rect or end cap or one of those texts.
		local kinds = count_kinds(lines)

		t.ok(kinds.texts > 1000 and kinds.numbers > 0 and kinds.dps > 0 and kinds.labels > 0,
			kinds.texts .. " " .. kinds.numbers .. " " .. kinds.dps .. " " .. kinds.labels)
		t.eq(kinds.others, 0, "calls that are neither a bar nor a damage number, DPS report or label")
		t.eq(kinds.texts, kinds.numbers + kinds.dps + kinds.labels, "texts that are none of the three")
		-- On the host's way, which the default peer takes, the text configs' head hits and critical hits
		-- reach the numbers and the labels (scripts/bench/healthbars/README.md).
		t.ok(kinds.yellow > 0 and kinds.orange > 0 and kinds.super_armour > 0,
			kinds.yellow .. " " .. kinds.orange .. " " .. kinds.super_armour)
		t.eq(lines[1]:match("config=(%S+)"), "text")
	end },

	{ "the bench's text configs have no walls: every bar and text of the world markers pairs with Path R's", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")

		-- text, text_alt (enemy names), and text as a client whose reports carry the colours.
		for _, case in ipairs({ { "text" }, { "text_alt" }, { "text", "peer=client", "reports=full" } }) do
			local config, where = case[1], table.concat(case, " ")
			local markers, r = temp_path("text_markers.txt"), temp_path("text_r.txt")
			local options = { "los=assume_clear", unpack(case, 2) }
			local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
				t.root .. "Healthbars", "heavy", config, "60", unpack(options))

			t.ok(ok, where .. ": record.lua, markers:\n" .. output)
			output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", r, source, t.root .. "Healthbars",
				"heavy", config, "60", "renderer=r", unpack(options))
			t.ok(ok, where .. ": record.lua, Path R:\n" .. output)

			local file = assert(io.open(markers, "rb"))
			local lines = {}

			for line in file:lines() do
				lines[#lines + 1] = line
			end

			file:close()

			local compared = run(t, "scripts/bench/healthbars/compare.lua", markers, r)

			os.remove(markers)
			os.remove(r)

			local line = compared:match("compare: [^\n]*")
			local kinds = count_kinds(lines)

			t.ok(line, where .. ": compare.lua printed no result:\n" .. compared)

			local function count(name)
				return tonumber(line:match(" " .. name .. "=(%d+)"))
			end

			-- Walls would block a different third of the bars for each renderer (bench.lua, world_step):
			-- without them every bar pairs, with no LOS transition, and so does every damage number, DPS
			-- report and label.
			t.eq(count("frames"), 660, where)
			t.ok(count("equal") > 1000, line)
			t.eq(count("equal"), count("lines_a"), line)
			t.eq(count("equal"), count("lines_b"), line)
			t.eq(count("los_transition"), 0, line)
			t.eq(count("position") + count("size") + count("colour") + count("only_a") + count("only_b"), 0, line)
			t.ok(kinds.numbers > 1000 and kinds.dps > 0 and kinds.labels > 0, where .. ": " .. kinds.numbers .. " " ..
				kinds.dps .. " " .. kinds.labels)
		end
	end },

	{ "the bench's text config as a client with reports=full colours the numbers from the reports", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local markers = temp_path("text_client.txt")
		local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
			t.root .. "Healthbars", "heavy", "text", "60", "los=assume_clear", "peer=client", "reports=full")

		t.ok(ok, "record.lua, markers:\n" .. output)

		local file = assert(io.open(markers, "rb"))
		local lines = {}

		for line in file:lines() do
			lines[#lines + 1] = line
		end

		file:close()
		os.remove(markers)

		local kinds = count_kinds(lines)

		t.eq(lines[1]:match("config=(%S+)"), "text")
		t.ok(kinds.numbers > 1000, kinds.numbers)
		-- With peer=client a hit leaves no last damaging unit on the husk, which only the host sets
		-- (bench.lua, hit(); husk_health_extension.lua:105-118). So the world markers colour the
		-- numbers from the attack reports through the mod's hook (Healthbars.lua:2337-2348), and the
		-- label keeps the body armour, as no hit zone is read (HealthbarMarker.lua:288-295).
		t.ok(kinds.yellow > 0 and kinds.orange > 0, kinds.yellow .. " " .. kinds.orange)
		t.eq(kinds.super_armour, 0)
	end },
}
