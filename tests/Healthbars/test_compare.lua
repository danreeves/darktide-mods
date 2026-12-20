-- The offline bench's compare.lua, which compares two recordings of record.lua --compare frame by
-- frame (scripts/bench/healthbars/README.md): on small recordings written here, and on the bench's
-- own fight drawn by the world markers and by Path R (needs the game source), each run naming its
-- renderer. Then the renderer the bench resolves from the tree it runs (record.lua --compare's
-- header and the result line), on the stand-in trees of fixtures/bench_trees/. Last, the bench's
-- natives.lua and its count mode.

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

-- A status slot's calls as record.lua writes the world markers' (HealthbarMarker.lua's status passes,
-- drawn through UIPasses): the icon, Gui2.bitmap of an icon material in the 25 x 25 box, and the
-- text, Gui2.slug_text in the same box with the text pass's options: the alignments (right and
-- bottom, or centred), line spacing 1.2 and the shadow (options.shadow = false leaves it out,
-- options.alignment = false both alignment keys), in the status yellow.
local BLEED = "content/ui/materials/icons/presets/preset_13"
local BRITTLENESS = "content/ui/materials/icons/presets/preset_04"

local function status_icon(material, x, y, z, a)
	return string.format(
		"bitmap %s 0.00000 {1=%.5f,2=%.5f,3=%.5f} {1=25.00000,2=25.00000,3=0.00000} {color={1=%.5f,2=255.00000,3=255.00000,4=255.00000},snap_pixel_positions=false}",
		material, x, y, z, a or 255)
end

local function status_text(value, x, y, z, font_size, centred, options)
	options = options or {}

	local alignment = options.alignment == false and "" or centred and "horizontal_alignment=5.00000," or
		"horizontal_alignment=6.00000,"
	local vertical = options.alignment == false and "" or centred and ",vertical_alignment=1.00000" or
		",vertical_alignment=3.00000"

	return string.format(
		"slug_text %s content/ui/fonts/proxima_nova_bold %.5f {1=%.5f,2=%.5f,3=%.5f} {1=25.00000,2=25.00000,3=0.00000} {color={1=%.5f,2=255.00000,3=255.00000,4=0.00000},flags=0.00000,%sline_spacing=1.20000,material_flags=0.00000,%ssnap_pixel_positions=false%s}",
		value, font_size, x, y, z, options.a or 255, alignment, options.shadow == false and "" or "shadow=true,", vertical)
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

	{ "a status slot's icon and text pair across renderers, on other layers, below and at the layer cap", function(t)
		-- A slot's icon and text, 10 and 11 layers above the bar's first pass, in another order, both on
		-- start layer 7: a marker past the cap (start + 303) against the third drawn record (start + 3 +
		-- 20), where the icon lands on place 10 and on place 0 before the modulo; both below the cap at
		-- other places in the count; both at the cap.
		local function slot(base, x)
			return { status_icon(BLEED, x, 640.5, base + 10), status_text("16", x, 640.5, base + 11, 14) }
		end

		for _, case in ipairs({ { 7 + 303, 7 + 23 }, { 7 + 53, 7 + 13 }, { 7 + 303, 7 + 303 } }) do
			local a_calls, b_calls = slot(case[1], 696.5), slot(case[2], 696.5)

			b_calls[1], b_calls[2] = b_calls[2], b_calls[1]

			local counts, output, ok = compare(t, recording(7, { a_calls }), recording(7, { b_calls }))

			t.ok(ok, output)
			t.eq(counts.equal, 2, case[1] .. " against " .. case[2])
			t.eq(counts.lines_a, 2)
		end

		-- Two rows of a grid and a percent centred at 11 px, with the bar's end cap beside them: each
		-- pairs with its own.
		local function grid(base)
			return {
				cap(700, 650, base + 4),
				status_icon(BLEED, 680, 610, base + 10),
				status_text("3", 680, 610, base + 11, 14),
				status_icon(BRITTLENESS, 680, 581, base + 10),
				status_text("35%", 680, 581, base + 11, 11, true),
			}
		end

		local counts, output, ok = compare(t, recording(0, { grid(303) }), recording(0, { grid(3) }))

		t.ok(ok, output)
		t.eq(counts.equal, 5)
	end },

	{ "a status text's shadow, alignment and box are part of its key, and an icon's material", function(t)
		local base = status_text("16", 40, 80, 14, 14)
		local cases = {
			{ "no shadow", status_text("16", 40, 80, 14, 14, false, { shadow = false }) },
			{ "no alignment", status_text("16", 40, 80, 14, 14, false, { alignment = false }) },
			{ "centred", status_text("16", 40, 80, 14, 14, true) },
			{ "another box", (base:gsub("{1=25%.00000,2=25%.00000", "{1=30.00000,2=30.00000")) },
		}

		for _, case in ipairs(cases) do
			t.ok(case[2] ~= base, case[1] .. ": the line changed")

			local counts, output, ok = compare(t, recording(0, { { base } }), recording(0, { { case[2] } }))

			t.ok(not ok, case[1] .. ":\n" .. output)
			t.eq(counts.equal, 0, case[1])
			t.eq(counts.only_a, 1, case[1])
			t.eq(counts.only_b, 1, case[1])
		end

		local counts, output, ok = compare(t, recording(0, { { status_icon(BLEED, 40, 80, 13) } }),
			recording(0, { { status_icon(BRITTLENESS, 40, 80, 13) } }))

		t.ok(not ok, "another icon:\n" .. output)
		t.eq(counts.only_a, 1)
		t.eq(counts.only_b, 1)
	end },

	{ "a status text's font size compares within the tolerance, and beyond it is a size difference", function(t)
		local a = recording(0, { { status_text("40%", 40, 80, 14, 14.6663, true) } })
		local counts, output, ok = compare(t, a, recording(0, { { status_text("40%", 40, 80, 14, 14.6667, true) } }))

		t.ok(ok, output)
		t.eq(counts.equal, 1)

		-- The same text at the same place at 11.9997 instead of 14.6663: paired as a size difference.
		counts, output, ok = compare(t, a, recording(0, { { status_text("40%", 40, 80, 14, 11.9997, true) } }))
		t.ok(not ok, "the font size differs")
		t.eq(counts.size, 1)
		t.eq(counts.only_a, 0)
		t.eq(counts.only_b, 0)
	end },

	{ "a status \"16\" never pairs with a damage number 16 or a text \"16\" of the logic pass", function(t)
		-- At the same place and on the same place of the layers: a slot's text (11 above the bar's
		-- first pass) and the 10th damage number (2 + 9, the same place modulo 10), and a text "16" in
		-- the logic pass's box and options.
		local status = status_text("16", 40, 80, 3 + 11, 14)

		for _, other in ipairs({ text(16, 40, 80, 3 + 11, 14), text("16", 40, 80, 3 + 11, 14) }) do
			local counts, output, ok = compare(t, recording(0, { { status } }), recording(0, { { other } }))

			t.ok(not ok, output)
			t.eq(counts.equal, 0)
			t.eq(counts.size, 0)
			t.eq(counts.only_a, 1)
			t.eq(counts.only_b, 1)
		end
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
			t.root .. "Healthbars", "heavy", "bars", "60", "renderer=markers", "los=assume_clear")

		t.ok(ok, "record.lua, markers:\n" .. output)
		output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", r, source, t.root .. "Healthbars",
			"heavy", "bars", "60", "renderer=r", "los=assume_clear")
		t.ok(ok, "record.lua, Path R:\n" .. output)

		-- Each header names the renderer that drew.
		for path, renderer in pairs({ [markers] = "markers", [r] = "r" }) do
			local file = assert(io.open(path, "rb"))

			t.eq(file:read("*l"), "# bench renderer=" .. renderer .. " config=bars draw_layer=0")
			file:close()
		end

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
			t.root .. "Healthbars", "heavy", "text", "60", "renderer=markers", "los=assume_clear")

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
				t.root .. "Healthbars", "heavy", config, "60", "renderer=markers", unpack(options))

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

	{ "the bench's status configs drawn by the world markers pair with themselves, every grid call parsed", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")

		for _, config in ipairs({ "status", "status_alt" }) do
			local markers, moved = temp_path(config .. ".txt"), temp_path(config .. "_moved.txt")
			local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
				t.root .. "Healthbars", "heavy", config, "60", "renderer=markers", "los=assume_clear")

			t.ok(ok, config .. ": record.lua, markers:\n" .. output)

			-- Tags in the run, and the markers of tagged enemies never hit that show, with the tag's
			-- indicator active and after the tag ended, when nothing else keeps them (bench.lua,
			-- tag_step): a tag that never ends leaves the second at 0.
			local tags = tonumber(output:match("\ttags=(%d+)"))
			local active = tonumber(output:match("\ttag_active_frames=(%d+)"))
			local window = tonumber(output:match("\ttag_window_frames=(%d+)"))

			t.ok(tags and tags > 0, config .. ": tags " .. tostring(tags))
			t.ok(active and active > 0, config .. ": tag_active_frames " .. tostring(active))
			t.ok(window and window > 0, config .. ": tag_window_frames " .. tostring(window))

			-- A copy with every text and bitmap moved 0.0004 px right, within the tolerance: only a call
			-- that compare.lua parses still pairs; one it compared as a line would not.
			local file = assert(io.open(markers, "rb"))
			local lines = {}
			local icons, status_texts, armour_labels, name_labels = 0, 0, 0, 0

			for line in file:lines() do
				local head, x, tail

				if line:find("^slug_text loc_weapon_stats_display_") then
					armour_labels = armour_labels + 1
				elseif line:find("^slug_text loc_breed_display_name_") then
					name_labels = name_labels + 1
				end

				if line:sub(1, 10) == "slug_text " then
					head, x, tail = line:match("^(slug_text .+ %S+ %S+ ){1=([^,]+),([^ ]+ %S+ %S+)$")
				elseif line:sub(1, 7) == "bitmap " then
					head, x, tail = line:match("^(bitmap %S+ %S+ ){1=([^,]+),([^ ]+ %S+ %S+)$")
				end

				if line:find(" {1=25.00000,2=25.00000,3=0.00000} ", 1, true) then
					if line:sub(1, 7) == "bitmap " then
						icons = icons + 1
					else
						status_texts = status_texts + 1
					end
				end

				if line:sub(1, 10) == "slug_text " or line:sub(1, 7) == "bitmap " then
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

			t.ok(line, config .. ": compare.lua printed no result:\n" .. compared)
			t.ok(ok, compared)
			t.eq(tonumber(line:match(" equal=(%d+)")), tonumber(line:match("lines_a=(%d+)")), line)
			t.ok(icons > 100 and status_texts > 100, config .. ": " .. icons .. " icons, " .. status_texts .. " status texts")
			t.eq(lines[1]:match("config=(%S+)"), config)

			-- full's labels (the armour type) and full_alt's (the enemy's name).
			if config == "status" then
				t.ok(armour_labels > 100 and name_labels == 0, armour_labels .. " " .. name_labels)
			else
				t.ok(name_labels > 100 and armour_labels == 0, armour_labels .. " " .. name_labels)
			end

			-- As in full and full_alt, the breeds have no weak spot and the critical flag is cleared before
			-- the HUD reads it, so the numbers stay white and no label shows super armour
			-- (scripts/bench/healthbars/README.md).
			local kinds = count_kinds(lines)

			t.ok(kinds.numbers > 100, config .. ": " .. kinds.numbers .. " numbers")
			t.eq(kinds.yellow + kinds.orange + kinds.super_armour, 0, config)
		end
	end },

	{ "the bench's status configs have no walls: Path R's bars pair with the world markers'", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")

		for _, config in ipairs({ "status", "status_alt" }) do
			local markers, r = temp_path(config .. "_markers.txt"), temp_path(config .. "_r.txt")
			local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
				t.root .. "Healthbars", "heavy", config, "60", "renderer=markers", "los=assume_clear")

			t.ok(ok, config .. ": record.lua, markers:\n" .. output)
			output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", r, source, t.root .. "Healthbars",
				"heavy", config, "60", "renderer=r", "los=assume_clear")
			t.ok(ok, config .. ": record.lua, Path R:\n" .. output)

			local compared = run(t, "scripts/bench/healthbars/compare.lua", markers, r, "--bars-only")

			os.remove(markers)
			os.remove(r)

			local line = compared:match("compare: [^\n]*")

			t.ok(line, config .. ": compare.lua printed no result:\n" .. compared)

			local function count(name)
				return tonumber(line:match(" " .. name .. "=(%d+)"))
			end

			-- Walls would block a different third of the bars for each renderer (bench.lua, world_step),
			-- which leaves thousands of bars on Path R's side alone in 660 frames. Without them a bar of Path
			-- R's pairs with the world markers' but for a few in the 0.35 s the world markers fade a bar when
			-- its last indicator ends, which Path R does not do before R3. The world markers' side also
			-- has the bars that indicators keep visible.
			t.ok(count("equal") > 10000, line)
			t.ok(count("only_b") * 100 < count("lines_b"), line)
			t.eq(count("position") + count("size") + count("colour"), 0, line)
		end
	end },

	-- polls.lua's files of the two renderers: every enemy with a status state on both sides has the
	-- same poll timer, due ticks, indicators and signature before every frame, so Path R polls in its
	-- markers' frames; an enemy with a state on the world markers' side alone is one Path R let go at
	-- its death (the one-shot kill, I2), counted apart; and the engine's polls per frame are equal
	-- but for those enemies' polls.
	{ "the bench's fight: Path R polls the indicators in the world markers' frames, at both schedules", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")

		local function load(path)
			local frames, current = {}, nil

			for line in io.lines(path) do
				local polls = line:match("^# frame %d+ polls=(%-?%d+)")

				if polls then
					current = { polls = tonumber(polls), units = {} }
					frames[#frames + 1] = current
				else
					local unit, rest = line:match("^(%d+) (.*)$")

					t.ok(unit and current, "a state line: " .. line)
					current.units[unit] = { rest, tonumber(rest:match("^%S+ (%d+)")) }
				end
			end

			return frames
		end

		local states, apart_frames, ticks = 0, 0, 0

		for _, config in ipairs({ "debuffs", "status" }) do
			for _, schedule in ipairs({ "staggered", "legacy" }) do
				local where = config .. ", " .. schedule
				local files = {}

				for _, renderer in ipairs({ "markers", "r" }) do
					local path = temp_path("polls_" .. renderer .. ".txt")
					local output, ok = run(t, "scripts/bench/healthbars/polls.lua", path, source, t.root .. "Healthbars",
						"heavy", config, "120", "renderer=" .. renderer, "schedule=" .. schedule, "los=assume_clear")

					t.ok(ok, "polls.lua, " .. renderer .. ", " .. where .. ":\n" .. output)
					files[renderer] = load(path)
					os.remove(path)
				end

				local m, r = files.markers, files.r

				-- 600 warm-up frames and 120 more.
				t.eq(#m, 720, where)
				t.eq(#r, 720, where)

				for f = 1, #m do
					local mu, ru = m[f].units, r[f].units
					local apart = 0

					for unit, state in pairs(mu) do
						if ru[unit] then
							t.eq(ru[unit][1], state[1], where .. ", frame " .. f .. ", enemy " .. unit)
							states = states + 1
						else
							apart_frames = apart_frames + 1

							local before = f > 1 and m[f - 1].units[unit]

							apart = apart + state[2] - (before and before[2] or 0)
						end
					end

					for unit in pairs(ru) do
						t.ok(mu[unit], where .. ", frame " .. f .. ": a state of Path R alone, enemy " .. unit)
					end

					if f > 1 then
						local dm, dr = m[f].polls - m[f - 1].polls, r[f].polls - r[f - 1].polls

						t.eq(dm - dr, apart, where .. ", frame " .. f .. ": the engine's polls")
						ticks = ticks + dr
					end
				end
			end
		end

		t.ok(states > 20000 and ticks > 10000, "states compared: " .. states .. ", Path R's polls: " .. ticks)
		t.ok(apart_frames <= 8, "frames of an enemy's state on the world markers' side alone: " .. apart_frames)
	end },

	{ "the bench's text config as a client with reports=full colours the numbers from the reports", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local markers = temp_path("text_client.txt")
		local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
			t.root .. "Healthbars", "heavy", "text", "60", "renderer=markers", "los=assume_clear", "peer=client",
			"reports=full")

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

	{ "the bench's status config has full's head and critical hits: as a client with reports=full they colour numbers", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local markers = temp_path("status_client.txt")
		local output, ok = run(t, "scripts/bench/healthbars/record.lua", "--compare", markers, source,
			t.root .. "Healthbars", "heavy", "status", "60", "renderer=markers", "los=assume_clear", "peer=client",
			"reports=full")

		t.ok(ok, "record.lua, markers:\n" .. output)

		local file = assert(io.open(markers, "rb"))
		local lines = {}

		for line in file:lines() do
			lines[#lines + 1] = line
		end

		file:close()
		os.remove(markers)

		local kinds = count_kinds(lines)

		t.eq(lines[1]:match("config=(%S+)"), "status")
		t.ok(kinds.yellow > 0 and kinds.orange > 0, kinds.yellow .. " " .. kinds.orange)
	end },

	-- The bench resolves the renderer that draws once the mod has loaded (bench.lua, "Load the mod"):
	-- the tree's switch (mod._renderer) where it has one, else Path R where it has Path R's runtime,
	-- else the world markers; a named renderer the tree does not draw with is refused. The stand-in
	-- trees (fixtures/bench_trees/) hold only what decides it and draw nothing: path_r_only is a
	-- Healthbars from R4 on, switch_r one whose switch defaults to Path R, markers_only one before
	-- Path R, and switch_fixed one whose switch ignores the session flag and chooses the world
	-- markers, so that renderer=r has Path R's runtime and still is not what draws.
	-- record.lua --compare's header and the result line both name the renderer that drew.
	{ "the bench draws with the tree's own renderer unless one is named, and the header names it", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")
		local trees = t.root .. "tests/Healthbars/fixtures/bench_trees/"
		local cases = {
			{ "path_r_only", nil, "r" },
			{ "path_r_only", "r", "r" },
			{ "path_r_only", "markers", false, "renderer=markers: this Healthbars has no world-marker renderer" },
			{ "switch_r", nil, "r" },
			{ "switch_r", "markers", "markers" },
			{ "markers_only", nil, "markers" },
			{ "markers_only", "markers", "markers" },
			{ "markers_only", "r", false, "renderer=r: this Healthbars has no Path R runtime" },
			{ "switch_fixed", nil, "markers" },
			{ "switch_fixed", "r", false, "renderer=r: this Healthbars draws with markers" },
		}

		for _, case in ipairs(cases) do
			local tree, named, drawn, refusal = case[1], case[2], case[3], case[4]
			local where = tree .. (named and " renderer=" .. named or "")
			local path = temp_path("renderer.txt")
			local args = { "--compare", path, source, trees .. tree, "light", "bars", "1" }

			if named then
				args[#args + 1] = "renderer=" .. named
			end

			local output, ok = run(t, "scripts/bench/healthbars/record.lua", unpack(args))
			local file = io.open(path, "rb")
			local header = file and file:read("*l")

			if file then
				file:close()
				os.remove(path)
			end

			if drawn then
				t.ok(ok, where .. ":\n" .. output)
				t.eq(header, "# bench renderer=" .. drawn .. " config=bars draw_layer=0", where)
				t.ok(output:find("\trenderer=" .. drawn .. "\t", 1, true), where .. ":\n" .. output)
			else
				t.ok(not ok, where .. ": refused")
				t.ok(output:find(refusal, 1, true), where .. ":\n" .. output)
				t.ok(not output:find("mod=Healthbars", 1, true), where .. ": no result line")
			end
		end
	end },

	-- natives.lua's globals go into an environment of their own, so the tests' stand-ins stay.
	{ "the bench's natives count a Vector3Box made without a value, and no store of the constructor's own", function(t)
		local env = setmetatable({}, { __index = _G })
		local chunk = assert(loadfile(t.root .. "scripts/bench/healthbars/natives.lua"))

		setfenv(chunk, env)

		local N = chunk()
		local counts = N.counts

		N.counting = true

		local empty = env.Vector3Box()

		t.eq(counts["Vector3Box()"], 1)
		t.eq(counts["Vector3Box.store"], nil, "nothing stored")
		t.eq(empty[1] + empty[2] + empty[3], 0)

		local box = env.Vector3Box(1, 2, 3)

		t.eq(counts["Vector3Box()"], 2)
		t.eq(counts["Vector3Box.store"], 0, "the constructor's store is part of its call")
		t.eq(box[1] .. " " .. box[2] .. " " .. box[3], "1 2 3")
		box:store(4, 5, 6)
		t.eq(counts["Vector3Box.store"], 1)
		N.counting = false
		env.Vector3Box()
		t.eq(counts["Vector3Box()"], 2, "nothing counted with counting off")
	end },

	-- The world markers' element makes a Vector3Box without a value for every unit marker it adds
	-- (hud_element_world_markers.lua:113), which the status configs' fight does in the measured frames.
	-- Both renderers draw the same end caps, status icons and status texts there.
	{ "the bench's count mode runs the status configs with either renderer: the same draw calls per frame", function(t)
		t.need_game_source()

		local source = t.Env.game_source():gsub("[/\\]+$", "")

		for _, config in ipairs({ "status", "status_alt" }) do
			local results = {}

			for _, renderer in ipairs({ "markers", "r" }) do
				local output, ok = run(t, "scripts/bench/healthbars/bench.lua", source, t.root .. "Healthbars", "heavy",
					config, "60", "count", "renderer=" .. renderer, "los=assume_clear")
				local line = output:match("mod=Healthbars[^\n]*")

				t.ok(ok and line, "bench.lua, " .. config .. ", " .. renderer .. ":\n" .. output)
				t.ok(tonumber(line:match("natives_per_frame=([%d%.]+)")) > 100, line)
				results[renderer] = line
			end

			for _, key in ipairs({ "bars_shown", "Gui2%.bitmap", "Gui2%.slug_text", "status_polls" }) do
				local markers = results.markers:match("[\t ]" .. key .. "=([%d%.]+)")

				t.ok(tonumber(markers) > 0, config .. ", " .. key)
				t.eq(results.r:match("[\t ]" .. key .. "=([%d%.]+)"), markers, config .. ", " .. key)
			end
		end
	end },
}
