-- The boss numbers (issue #370, HealthbarsBossNumbers.lua): a number or letter in front of a boss's name
-- on its bar, and the same one on its enemy tag.
--
-- The game's own boss element runs in support/boss_world.lua, its world marker element with the three
-- enemy tag templates in support/tag_world.lua, both with Healthbars started as DMF starts it. After
-- every frame, check compares each bar and each tag with what the boss's number should show there. The
-- game's names and icons are compared as strings, so a skull that is only almost restored fails.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local BOSS_NUMBERS = MOD_DIR .. "HealthbarsBossNumbers"
-- The game's skull and space (hud_element_boss_health.lua:174).
local SKULL_LETTER = "\238\128\158"
local SKULL = SKULL_LETTER .. " "
local PRESET = "content/ui/materials/icons/presets/preset_"
local DIGIT = "content/ui/materials/backgrounds/scanner/scanner_map_"
local SCANNER = DIGIT .. "greek_"
local TAG = "content/ui/materials/hud/tagging/"
local GREEK = { "Α", "Β", "Γ", "Δ", "Ε", "Ζ", "Η", "Θ", "Ι", "Κ", "Λ", "Μ", "Ν", "Ξ", "Ο", "Π", "Ρ", "Σ", "Τ", "Υ", "Φ", "Χ",
	"Ψ", "Ω" }
-- The styles, and what they are changed between.
local STYLES = { digits = true, roman = true, greek = true }
local CHANGES = { "greek", "off", "digits", "roman", "digits", "greek", "roman", "off" }
-- What the game draws on an enemy tag that has been there for a frame, by the tag's template.
local GAME_ICONS = {
	enemy_over_here = TAG .. "tag_enemy",
	enemy_over_here_veteran = TAG .. "tag_enemy_debuff",
	enemy_companion_target = TAG .. "tag_enemy_mastiff",
	servo_skull_enemy_companion_target = TAG .. "tag_enemy_debuff",
	dauntless_enemy_companion_target = TAG .. "tag_enemy_debuff",
}

-- What a style shows for a number: the text before the name and the tag's icon, or nil for the skull.
local function symbol(style, number)
	if style == "roman" then
		local text = ({ "I", "II", "III", "IV", "V" })[number]

		return text, text and PRESET .. 20 + number
	elseif style == "greek" then
		return GREEK[number], GREEK[number] and SCANNER .. ("%02d"):format(number)
	elseif style == "digits" and number and number <= 8 then
		-- The skull stays in front of a digit on the bar, but not on the tag.
		return SKULL_LETTER .. number, DIGIT .. number
	end
end

local FONTS = "content/ui/fonts/"
local GREEK_FONT = FONTS .. "proxima_nova_bold"

-- The game's own font manager with its own definitions, for a language. The fonts of an East Asian one
-- load with a package, whose callback is kept in world.fonts_loaded.
local function add_font_manager(world, language)
	local G = world.G

	G.Gui = setmetatable({ MultiLine = 1, FormatDirectives = 2, Masked = 4, WriteMask = 8 }, { __index = G.Gui })
	G.callback = function(object, method, ...)
		local arguments = { ... }

		return function()
			object[method](object, unpack(arguments))
		end
	end
	world.env.modules["scripts/managers/ui/ui_fonts_definitions"] = function(env)
		return env:load_game("scripts/managers/ui/ui_fonts_definitions")
	end

	local managers = G.Managers
	local packages, localization = managers.package, managers.localization

	managers.localization = { language = function()
		return language
	end }
	managers.package = { load = function(_, _, _, loaded)
		world.fonts_loaded = loaded

		return 1
	end }
	managers.font = world.env:load_game("scripts/managers/ui/ui_font_manager"):new()
	managers.package, managers.localization = packages, localization
end

-- The fonts that the names on the bars are drawn with, in the order the engine looks for a letter.
local function name_fonts(w)
	return table.concat(w.G.Managers.font:data_by_type("machine_medium").path, " "):gsub(FONTS, "")
end

-- A mission with the mod on and a boss element, and with `tags` an element for tags. Options: as
-- boss_world.lua's, and style (default "roman") and language (default "en").
local function new_world(t, options)
	options = options or {}
	t.need_game_source()

	local BossWorld = dofile(t.root .. "tests/Healthbars/support/boss_world.lua")
	local settings = { boss_healthbar_numbering = options.style or "roman" }

	for id, value in pairs(options.settings or {}) do
		settings[id] = value
	end

	options.settings, options.enabled = settings, true
	options.before_load = options.before_load or function(world)
		add_font_manager(world, options.language or "en")
	end

	local w = BossWorld.new(t, options)

	w.names = {}

	if options.tags ~= false then
		dofile(t.root .. "tests/Healthbars/support/tag_world.lua").attach(w)
	end

	-- A boss of its own breed and name, without a bar yet.
	function w:boss(name, priority)
		local breed = { name = "chaos_plague_ogryn", display_name = "loc_" .. name, tags = { minion = true, monster = true },
			hit_zone_weakspot_types = {}, boss_health_bar_priority = priority }

		self.env.localize["loc_" .. name] = name
		self.names[name] = name

		return (self:add_boss(breed, { name = name }))
	end

	-- A boss whose bar starts.
	function w:started(name, priority)
		local unit = self:boss(name, priority)

		self:start(unit)

		return unit
	end

	-- The boss is dead and its body stays: first the death animation, then its extensions go.
	function w:remove(unit)
		self:remove_extensions(unit)
		self.G.ALIVE[unit] = 1
	end

	function w:number(unit)
		local extension = self.env.units[unit] and self.env.units[unit].boss_system
		local tables = self.env.persistent.Healthbars

		return extension and tables.boss_number_owners[unit] == extension and tables.boss_numbers[unit] or nil
	end

	-- What each bar of an element shows: { unit = text }, and in order.
	function w:bars(element)
		element = element or self.element

		local targets = element._active_targets_array
		local list = {}

		for i = 1, #targets do
			local group = element._widget_groups[#targets > 1 and i + 1 or i]

			list[i] = group.health.content.text
			list[targets[i].unit] = list[i]
		end

		return list
	end

	function w:step(dt)
		self:frame(dt)

		if self.tags then
			self.tags:frame(dt)
		end
	end

	return w
end

-- After a frame, every bar and tag shows its own boss's number in the style, or the game's skull or
-- icon. `missing` has the numbers whose icon is missing. With the numbers off, a dying boss's bar can
-- show another boss's name, as in the game, but no number.
local function check(t, w, style, label, missing)
	-- The font of the names has only two of the Greek capitals.
	t.eq(name_fonts(w), style == "greek" and "machine_medium proxima_nova_bold darktide_custom_regular" or
		"machine_medium darktide_custom_regular", label .. ": the fonts of the names")

	for _, element in ipairs(w:elements()) do
		local bars = w:bars(element)
		local seen = {}

		for _, target in ipairs(element._active_targets_array) do
			local unit = target.unit
			local number = w:number(unit)
			local text = symbol(style, number)

			if missing and missing[number] then
				text = nil
			end

			if number and text then
				t.ok(not seen[number], label .. ": two bars have number " .. number)
				seen[number] = true
			end

			if style ~= "off" or w.G.HEALTH_ALIVE[unit] then
				t.eq(bars[unit], (text and text .. " " or SKULL) .. w.names[unit], label .. ": the bar of " .. unit)
			else
				t.ok(not bars[unit]:find("^[IV]+ ") and not bars[unit]:find("^\206[\145-\169] ") and
					not bars[unit]:find("^" .. SKULL_LETTER .. "%d"),
					label .. ": the bar of " .. unit .. " shows " .. bars[unit])
			end
		end
	end

	for unit, list in pairs(w.tags and w.tags.on_unit or {}) do
		for i, tag in ipairs(list) do
			local number = w:number(unit)
			local _, icon = symbol(style, number)

			if missing and missing[number] or i > 1 then
				icon = nil
			end

			if tag.shown then
				local game_icon = GAME_ICONS[tag.data.tag_template.name]

				for pass = 1, 2 do
					t.eq(tag.shown[pass].value, icon or game_icon,
						label .. ": tag " .. i .. " of " .. unit .. (pass == 1 and "" or ", the growing copy"))
				end
			end
		end
	end
end

-- Everything of a tag's widget that a frame does not change, to compare it with an untouched one. Each
-- widget has functions of its own, so of a function only that it is there.
local function widget_shape(widget)
	local shape = { passes = {}, style = {}, content = {} }

	for i, pass in ipairs(widget.passes) do
		local fields = {}

		for key, value in pairs(pass) do
			if key ~= "data" then
				fields[key] = type(value) == "function" and "function" or value
			end
		end

		shape.passes[i] = fields
	end

	for key in pairs(widget.style) do
		shape.style[key] = true
	end

	for key in pairs(widget.content) do
		shape.content[key] = true
	end

	return shape
end

-- No sign of the numbers on any target or tag.
local function check_clean(t, w, label)
	t.eq(name_fonts(w), "machine_medium darktide_custom_regular", label .. ": the fonts of the names")

	for _, element in ipairs(w:elements()) do
		for _, target in ipairs(element._active_targets_array) do
			t.eq(target.localized_display_name, SKULL .. w.names[target.unit], label .. ": the target's name")
			t.eq(rawget(target, "healthbars_game_name"), nil, label)
			t.eq(rawget(target, "healthbars_numbered_name"), nil, label)
		end

		for unit, text in pairs(w:bars(element)) do
			if type(unit) == "string" then
				t.eq(text, SKULL .. w.names[unit], label .. ": the bar of " .. unit)
			end
		end
	end

	for tag in pairs(w.tags and w.tags.all or {}) do
		for _, part in ipairs({ "passes", "style", "content" }) do
			for key, value in pairs(tag.marker.widget[part]) do
				t.ok(not tostring(key):find("healthbars", 1, true), label .. ": " .. part .. "." .. tostring(key))

				if part == "passes" then
					for field, v in pairs(value) do
						t.ok(not tostring(field):find("healthbars", 1, true), label .. ": a pass's " .. field)
						t.ok(not tostring(v):find("healthbars", 1, true), label .. ": a pass's " .. field)
					end
				end
			end
		end
	end
end

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

test("a lone boss is I; three of a kind are I, II and III, and a new one takes the number of the one that died", function(t)
	local w = new_world(t, { tags = false })
	local a = w:started("a")

	w:step()
	t.same(w:bars(), { "I a", a = "I a" })

	local b, c = w:started("b"), w:started("c")

	w:step()
	t.same({ w:number(a), w:number(b), w:number(c) }, { 1, 2, 3 })
	check(t, w, "roman", "three")
	w:kill(b)
	w:step()
	t.eq(w:number(b), 2, "its bar is still there while it dies")

	-- One that comes during the death doesn't get its number.
	local d = w:started("d")

	w:step()
	t.eq(w:number(d), 4)
	w:remove(b)

	local e = w:started("e")

	w:step()
	t.same({ w:number(a), w:number(c), w:number(d), w:number(e) }, { 1, 3, 4, 2 })
	check(t, w, "roman", "after the death")
end)

test("the symbols: 1 to 8 with the skull on the bar and the scanner's digits, Roman I to V with the presets 21 to 25, all 24 Greek capitals with their scanner icons; the skull after the last", function(t)
	for style, count in pairs({ digits = 8, roman = 5, greek = 24 }) do
		local w = new_world(t, { style = style, max_bars = 26 })
		local tags = {}

		for i = 1, 26 do
			tags[i] = w.tags:tag(w:started("boss" .. i))
		end

		w:step()
		check(t, w, style, style)

		local bars = w:bars()

		for i = 1, 26 do
			local text, icon = symbol(style, i)

			t.eq(text ~= nil, i <= count, style .. " " .. i)
			t.eq(bars["boss" .. i], (text and text .. " " or SKULL) .. "boss" .. i)
			t.eq(tags[i].shown[1].value, icon or TAG .. "tag_enemy")
		end
	end

	-- Real Greek letters, not the Latin ones that look alike.
	for i, letter in ipairs(GREEK) do
		local code = 0x390 + (i <= 17 and i or i + 1)

		t.eq(letter, string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64), "letter " .. i)
	end
end)

test("tagged first, bar later: the tag changes from the game's icon to the number when the bar comes, on all enemy tags", function(t)
	for name, game_icon in pairs(GAME_ICONS) do
		for style in pairs(STYLES) do
			local w = new_world(t, { style = style })
			local other = w:started("other")
			local boss = w:boss("boss")
			local tag = w.tags:tag(boss, name)

			for _ = 1, 30 do
				w:step()
				t.eq(tag.shown[1].value, game_icon, name)
			end

			w:start(boss)
			w:step()

			local _, icon = symbol(style, 2)

			t.eq(tag.shown[1].value, icon, name .. ": at its first damage")
			t.eq(tag.shown[2].value, icon)
			check(t, w, style, name)

			-- And a tag that comes when the number is there has it from its first frame on.
			local late = w.tags:tag(other, name)

			w:step()
			t.eq(late.shown[1].value, (select(2, symbol(style, 1))), name .. ": a new tag")
		end
	end
end)

test("apart from its icon a numbered tag is drawn as the game draws one: place, size, color, fade, entry, arrow and distance text", function(t)
	for name in pairs(GAME_ICONS) do
		local w = new_world(t)
		local boss, enemy = w:started("boss"), w:boss("enemy")
		local places = { { 10, 0, 0 }, { 40, 3, 1 }, { 150, 0, 0 }, { 5, 0, 0 }, { 3, 20, 0 }, { -10, 1, 0 } }
		local numbered, plain = w.tags:tag(boss, name), w.tags:tag(enemy, name)
		local arrows, texts = 0, 0

		for i = 1, 240 do
			local place = places[math.ceil(i / 40)]

			w.tags.place[boss], w.tags.place[enemy] = place, place
			w:step()
			t.eq(numbered.shown == nil, plain.shown == nil, name .. ": frame " .. i)
			t.ok(plain.shown, "drawn")
			t.eq(#numbered.shown, #plain.shown)

			for pass, drawn in ipairs(plain.shown) do
				if pass <= 2 then
					t.eq(numbered.shown[pass].value, PRESET .. "21")
					numbered.shown[pass].value = drawn.value
				end

				arrows = arrows + (drawn.kind == "arrow" and 1 or 0)
				texts = texts + (drawn.kind == "text" and 1 or 0)
			end

			t.same(numbered.shown, plain.shown, name .. ": frame " .. i)
		end

		t.ok(arrows > 0 and texts > 0, "arrows " .. arrows .. ", texts " .. texts)
	end
end)

test("only a boss's first tag has the number; when it ends, the next one takes it over", function(t)
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style })
		local boss = w:started("boss")
		local names = { "enemy_over_here_veteran", "enemy_companion_target", "servo_skull_enemy_companion_target",
			"enemy_over_here" }
		local tags = {}
		local _, icon = symbol(style, 1)

		for i = 1, 4 do
			tags[i] = w.tags:tag(boss, names[i])
			w:step()
			check(t, w, style, i .. " tags")
		end

		for i = 1, 4 do
			for k = i, 4 do
				t.eq(tags[k].shown[1].value, k == i and icon or GAME_ICONS[names[k]], "tag " .. k .. " with the first " .. i)
			end

			w.tags:untag(tags[i])
			w:step()
			check(t, w, style, "tag " .. i .. " ended")
		end
	end
end)

test("a passive Daemonhost's tag: the game's eye without a bar, the number with one", function(t)
	local w = new_world(t)
	local host = w:boss("host")
	local tag = w.tags:tag(host)

	tag.instance:set_target_unit_outline("smart_tagged_enemy_passive")
	w:step()
	t.eq(tag.shown[1].value, "content/ui/materials/hud/interactions/icons/attention")

	local color = tag.shown[1].color

	w:start(host)
	w:step()
	t.eq(tag.shown[1].value, PRESET .. "21")
	t.same({ tag.shown[1].color[2], tag.shown[1].color[3], tag.shown[1].color[4] }, { color[2], color[3], color[4] },
		"the game's color for a passive one")
end)

test("digits and Greek letters are equally tall and where the game's icon was at every distance, while they appear and beside other tags", function(t)
	-- Where a symbol's middle is from that of its square, and its height, in shares of the square: the mean
	-- of the digits 1 to 8 and of all letters, measured in a picture of the icons side by side. In the game
	-- a letter was 49 of 98 units tall.
	local ICONS = {
		-- `middle` is how far that is from the middle of the game's icon then, in units.
		digits = { x = 0.189, y = 0.119, height = 0.438, size = 112, middle = 0, first = DIGIT .. "1" },
		greek = { x = -0.149, y = -0.116, height = 0.5, size = 98, middle = -1.5, first = SCANNER .. "01" },
	}

	for style, icon in pairs(ICONS) do
		local w = new_world(t, { style = style })
		local boss, enemy = w:started("boss"), w:boss("enemy")
		local pairs_of_tags = { { w.tags:tag(boss), w.tags:tag(enemy) } }

		local function compare(label)
			label = style .. ", " .. label

			for _, pair in ipairs(pairs_of_tags) do
				for pass = 1, 2 do
					local symbol_icon, game_icon = pair[1].shown[pass], pair[2].shown[pass]

					if symbol_icon.value ~= game_icon.value then
						local unit = game_icon.w / 64

						t.near(symbol_icon.w, icon.size * unit, 1e-9, label)
						t.near(symbol_icon.h, icon.size * unit, 1e-9, label)
						t.near(symbol_icon.h * icon.height, 49 * unit, 0.5 * unit, label .. ": height, pass " .. pass)
						t.near(symbol_icon.x + symbol_icon.w * icon.x, game_icon.x + icon.middle * unit, 0.5 * unit,
							label .. ": x, pass " .. pass)
						-- Both a little above the middle, so the distance below stays free.
						t.near(symbol_icon.y + symbol_icon.h * icon.y, game_icon.y - 4.5 * unit, 0.5 * unit,
							label .. ": y, pass " .. pass)
						t.eq(symbol_icon.z, game_icon.z, label .. ": layer")
					else
						t.same(symbol_icon, game_icon, label .. ": a further tag")
					end
				end
			end
		end

		for i, distance in ipairs({ 5, 10, 60, 25 }) do
			w.tags.place[boss], w.tags.place[enemy] = { distance, 0, 0 }, { distance, 0, 0 }

			if i == 3 then
				pairs_of_tags[2] = { w.tags:tag(boss, "enemy_companion_target"), w.tags:tag(enemy, "enemy_companion_target") }
			elseif i == 4 then
				-- A mod that puts the icon on another layer.
				for _, tag in ipairs(pairs_of_tags[1]) do
					tag.marker.widget.style.icon.offset[3] = 4
				end
			end

			for frame = 1, 90 do
				w:step()
				compare(distance .. " m, frame " .. frame)
			end
		end

		-- The first tag ends, so the second, at its own size so far, gets the symbol.
		w.tags:untag(pairs_of_tags[1][1])
		w.tags:untag(pairs_of_tags[1][2])
		table.remove(pairs_of_tags, 1)
		w:step()
		t.eq(pairs_of_tags[1][1].shown[1].value, icon.first)
		compare("the second alone")

		-- From one style to the other the size changes with the icon.
		local other = style == "digits" and "greek" or "digits"

		w:set("boss_healthbar_numbering", other)
		w:step()
		t.eq(pairs_of_tags[1][1].shown[1].value, ICONS[other].first)
		style, icon = other, ICONS[other]
		compare("changed")
	end
end)

test("NumericUI's hidden tag skull hides the number too", function(t)
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style })
		local template = w.tags.element._marker_templates.unit_threat
		local create = template.create_widget_defintion

		-- NumericUI's PingMarkers.lua:7-24.
		template.create_widget_defintion = function(...)
			local definition = create(...)

			for _, id in ipairs({ "icon", "entry_icon_1", "entry_icon_2" }) do
				definition.style[id].size, definition.style[id].default_size = { 0, 0 }, { 0, 0 }
			end

			return definition
		end

		local tag = w.tags:tag(w:started("boss"))

		for _ = 1, 90 do
			w:step()

			for pass = 1, 2 do
				t.eq(tag.shown[pass].w, 0, style)
				t.eq(tag.shown[pass].h, 0, style)
			end
		end

		-- A mod that hides the two icons by their style instead: only the ring around them is left.
		template.create_widget_defintion = create
		tag = w.tags:tag(w:started("another"))
		tag.marker.widget.style.icon.visible = false
		tag.marker.widget.style.entry_icon_1.visible = false
		w:step()
		t.eq(#tag.shown, 1)
		t.eq(tag.shown[1].value, "content/ui/materials/hud/interactions/frames/pulse_effect")
	end
end)

test("a Twin that takes a bar away: the boss keeps its number, on its tag as well, and has it again with the next bar", function(t)
	local w = new_world(t, { style = "greek" })
	local units = {}

	for i = 1, 6 do
		units[i] = w:started("boss" .. i)
	end

	local tag = w.tags:tag(units[1])
	local twin = w:started("twin", 5)

	w:step()
	t.eq(w:bars()[units[1]], nil, "it lost its bar")
	t.eq(w:number(twin), 7)
	t.eq(w:number(units[1]), 1)
	t.eq(tag.shown[1].value, SCANNER .. "01")
	check(t, w, "greek", "the Twin is there")
	w:kill(units[3])
	w:remove(units[3])
	w:step()
	t.eq(w:bars()[units[1]], "Α boss1", "back")
	check(t, w, "greek", "it is back")
end)

test("a boss that waits for a bar has no number; the one that dies to make room leaves it its own", function(t)
	local w = new_world(t)
	local units = {}

	for i = 1, 6 do
		units[i] = w:started("boss" .. i)
	end

	local waiting = w:started("waiting")
	local tag = w.tags:tag(waiting)

	w:step()
	t.eq(w:number(waiting), nil)
	t.eq(tag.shown[1].value, TAG .. "tag_enemy")
	w:kill(units[2])
	w:step()

	-- The game starts the waiting boss inside the end of the dead one.
	w:remove(units[2])
	w:step()
	t.eq(w:number(waiting), 2)
	t.eq(tag.shown[1].value, PRESET .. "22")
	check(t, w, "roman", "the waiting one has its bar")
end)

test("more bars than numbers: skull on bar and tag from the sixth Roman boss on, with the numbers unique and stable", function(t)
	local w = new_world(t, { recolor = { lines = 3, columns = 4 } })
	local units = {}

	for i = 1, 12 do
		units[i] = w:started("boss" .. i)
		w.tags:tag(units[i])
	end

	w:step()
	check(t, w, "roman", "twelve")
	t.eq(w:number(units[12]), 12)

	for _, i in ipairs({ 2, 7, 5 }) do
		w:kill(units[i])
		w:remove(units[i])
	end

	local new = { w:started("new1"), w:started("new2"), w:started("new3") }

	w:step()
	t.same({ w:number(new[1]), w:number(new[2]), w:number(new[3]) }, { 2, 5, 7 })
	check(t, w, "roman", "three new ones")
end)

test("a dying boss's bar never shows another boss's number, though the game leaves it another's name", function(t)
	-- One boss dies and a second comes: the first moves from the large bar to the left one. Then the same
	-- with a boss of a higher priority, which moves every bar.
	local function run(style)
		local w = new_world(t, { style = style, tags = false })
		local wrong = 0
		local a = w:started("a")

		w:step()
		w:kill(a)

		local b = w:started("b")

		for _ = 1, 10 do
			w:step()

			local text = w:bars()[a]

			wrong = wrong + (text:sub(-2) == " a" and 0 or 1)

			if style ~= "off" then
				check(t, w, style, "a dies, b comes")
			end
		end

		local c = w:started("c")

		w:step()
		w:kill(c)
		w:started("twin", 5)

		for _ = 1, 10 do
			w:step()

			local bars = w:bars()

			wrong = wrong + (bars[c]:sub(-2) == " c" and 0 or 1)

			if style ~= "off" then
				check(t, w, style, "c dies, a Twin comes")
			end
		end

		return wrong
	end

	t.eq(run("digits"), 0)
	t.eq(run("roman"), 0)
	t.eq(run("greek"), 0)
	t.ok(run("off") > 0, "the game's own flaw, without the numbers")
end)

test("the ghost bar of a boss that was removed alive while it waited holds no number", function(t)
	for _, prune in ipairs({ false, true }) do
		local w = new_world(t, { style = "greek" })
		local units = {}

		for i = 1, 6 do
			units[i] = w:started("boss" .. i)
		end

		-- Two wait; the first of them dies there, so the next free bar goes to nobody, and the second
		-- gets it from its own removal (hud_element_boss_health.lua:219-224).
		local dead, ghost = w:started("dead"), w:started("ghost")

		w:kill(dead)
		w:kill(units[1])
		w:remove(units[1])
		w:step()
		t.eq(#w.element._active_targets_array, 5)
		w:remove_extensions(ghost)
		w.G.ALIVE[ghost] = 1
		w:step()
		t.eq(w:number(ghost), nil)
		t.eq(w:bars()[ghost], SKULL .. "ghost", "the ghost bar")

		if prune then
			-- BossHealthFix takes it away.
			w:prune(ghost)
		end

		-- The next boss gets the number that the ghost was given in its last moment.
		local new = w:started("new", 5)

		w:step()
		t.eq(w:number(new), 1)
		t.eq(w:bars()[new], "Α new")
		check(t, w, "greek", prune and "pruned" or "with the ghost")

		if not prune then
			t.eq(w:bars()[ghost], SKULL .. "ghost")
		end
	end
end)

test("a unit handle that is used again: an ordinary enemy's tag has no number, and a new boss doesn't inherit one", function(t)
	local w = new_world(t)
	local a, b = w:started("a"), w:started("b")

	w:step()
	w:kill(a)
	w:remove(a)
	w:kill(b)
	w:remove(b)

	-- The engine gives the handle to an ordinary enemy.
	local unit_data = w.units[b].extensions.unit_data_system

	w.env.units[b] = { unit_data_system = unit_data }
	w.G.ALIVE[b], w.G.HEALTH_ALIVE[b] = 1, true

	local tag = w.tags:tag(b)

	w:step()
	t.eq(tag.shown[1].value, TAG .. "tag_enemy")
	w.tags:untag(tag)

	-- And then to a boss, which is the only one now.
	w.names.b = nil
	w.order[2] = nil
	w:boss("b")
	tag = w.tags:tag("b")
	w:step()
	t.eq(tag.shown[1].value, TAG .. "tag_enemy", "no bar yet")
	w:start("b")
	w:step()
	t.eq(w:number("b"), 1)
	t.eq(tag.shown[1].value, PRESET .. "21")
	check(t, w, "roman", "the new boss")
end)

test("a HUD made again and the spectator's: the same numbers, whatever order the bosses start again in", function(t)
	local w = new_world(t, { style = "greek", spectator = true })
	local a, b, c = w:started("a"), w:started("b"), w:started("c")

	w:kill(a)
	w:remove(a)

	local d = w:started("d")
	local before = { [b] = w:number(b), [c] = w:number(c), [d] = w:number(d) }

	w:step()
	check(t, w, "greek", "both HUDs")
	w.order = { d, c, b }
	w:rebuild()
	w:step()
	t.same({ [b] = w:number(b), [c] = w:number(c), [d] = w:number(d) }, before)
	t.eq(w:bars()[d], "Α d")
	check(t, w, "greek", "both HUDs again")

	-- The own HUD alone, with new tags.
	w.tags:tag(b)
	w:new_own_hud()
	w.tags:new_element()

	local tag = w.tags:tag(b)

	w:step()
	t.eq(tag.shown[1].value, SCANNER .. "02")
	check(t, w, "greek", "after a rescue")

	-- A new boss in both.
	t.eq(w:number(w:started("e")), 4)
	w:step()
	check(t, w, "greek", "a new boss")
end)

test("the setting changes live bars and tags at once and renumbers nobody; off gives the game's names and icons back", function(t)
	local w = new_world(t, { spectator = true })
	local units = {}

	for i = 1, 6 do
		units[i] = w:started("boss" .. i)
		w.tags:tag(units[i], w.tags.ENEMY_TAGS[(i - 1) % 5 + 1])
	end

	w.tags:tag(units[2], "enemy_companion_target")
	w:kill(units[4])
	w:remove(units[4])
	w:kill(units[5])
	w:step()

	local numbers = {}

	for _, unit in ipairs(units) do
		numbers[unit] = w:number(unit)
	end

	local untouched = widget_shape(w.tags:tag(w:boss("nobody")).marker.widget)

	for _, style in ipairs(CHANGES) do
		w:set("boss_healthbar_numbering", style)

		if style == "off" then
			-- At once, the dying boss's bar included.
			check_clean(t, w, "off")

			for tag in pairs(w.tags.all) do
				if tag.data.tag_template.name == "enemy_over_here" then
					local shape = widget_shape(tag.marker.widget)

					for part, value in pairs(untouched) do
						for key, v in pairs(value) do
							if part == "passes" then
								t.same(shape.passes[key], v, "pass " .. key)
							else
								t.eq(shape[part][key], v, part .. "." .. key)
							end
						end
					end
				end
			end
		end

		-- The bars change at once too: their next update can be a while away with UIThrottle.
		for _, element in ipairs(w:elements()) do
			local bars = w:bars(element)

			for _, target in ipairs(element._active_targets_array) do
				local text = symbol(style, numbers[target.unit])

				t.eq(bars[target.unit], (text and text .. " " or SKULL) .. w.names[target.unit], style .. ": at once")
			end
		end

		w:step()
		check(t, w, style, style)

		for _, unit in ipairs(units) do
			t.eq(w:number(unit), numbers[unit], style .. ": " .. unit)
		end
	end

	-- Bosses that came while it was off get the free numbers in the order of their bars.
	w:kill(units[1])
	w:remove(units[1])

	local late = w:started("late")
	local late_tag = w.tags:tag(late)

	w:step()
	t.eq(w:number(late), nil, "nothing counts while it is off")
	w:set("boss_healthbar_numbering", "roman")
	w:step()
	t.eq(w:number(late), 1)
	t.eq(late_tag.shown[1].value, PRESET .. "21")
	check(t, w, "roman", "on again")
end)

test("Healthbars off and on, and a mods reload: the game's names and icons in between, the same numbers after", function(t)
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style, spectator = true })
		local a, b, c = w:started("a"), w:started("b"), w:started("c")

		w.tags:tag(b, "enemy_over_here_veteran")
		w.tags:tag(b)
		w:kill(a)
		w:step()

		local tag = w.tags:tag(c, "enemy_companion_target")

		w:step()
		check(t, w, style, "before")

		w:disable()
		check_clean(t, w, "disabled")

		-- New bars and tags stay the game's meanwhile.
		w:kill(a)
		w:remove(a)

		local d = w:started("d")
		local plain = w.tags:tag(d)

		w:step()
		check(t, w, "off", "disabled")
		t.eq(plain.shown[1].value, TAG .. "tag_enemy")
		w:enable()
		w:step()
		t.same({ w:number(b), w:number(c), w:number(d) }, { 2, 3, 1 })
		check(t, w, style, "enabled")

		local unload = w.mod.on_unload

		w.mod.on_unload = function(...)
			unload(...)
			check_clean(t, w, "unloaded")
		end

		w:reload()
		w:step()
		t.same({ w:number(b), w:number(c), w:number(d) }, { 2, 3, 1 })
		check(t, w, style, "reloaded")
		t.eq(tag.shown[1].value, (select(2, symbol(style, 3))))

		-- The new load's hooks do the work.
		t.eq(w:number(w:started("e")), 4)
		w:step()
		check(t, w, style, "a boss after the reload")
	end
end)

test("the numbers follow both Psykhanium settings, as the indicators do", function(t)
	local w = new_world(t, { settings = { only_active_in_psykhanium = true } })
	local a = w:started("a")

	w.tags:tag(a)
	w:step()
	check(t, w, "off", "only in the Psykhanium")
	t.eq(w:number(a), nil)
	w:set("only_active_in_psykhanium", false)
	w:step()
	t.eq(w:bars()[a], "I a")
	check(t, w, "roman", "everywhere")
	w:set("only_active_in_psykhanium", true)
	check_clean(t, w, "only in the Psykhanium again")

	-- In the Psykhanium the game shows no boss bars, so its element is reached another way there.
	w.env.settings.only_active_in_psykhanium = false
	w.mode = "shooting_range"
	w:set("psykhanium_healthbar_behavior", "normal")
	w:step()
	check(t, w, "roman", "the Psykhanium")
	w:set("psykhanium_healthbar_behavior", "vanilla_only")
	check_clean(t, w, "the game's healthbars only")
	w:set("psykhanium_healthbar_behavior", "full_debug")
	w:step()
	check(t, w, "roman", "full debug")
end)

test("an icon the game doesn't have: skull on bar and tag for that number alone; each icon is asked for once, not at load", function(t)
	local asked = {}
	local w = new_world(t)
	local can_get = w.G.Application.can_get_resource

	w.G.Application.can_get_resource = function(kind, name)
		if name:find("preset_2%d") or name:find("scanner_map_", 1, true) then
			t.eq(kind, "material")
			asked[name] = (asked[name] or 0) + 1
			asked.n = (asked.n or 0) + 1
		end

		return can_get(kind, name)
	end
	w.env.missing_resources[PRESET .. "22"] = true
	w.env.missing_resources[SCANNER .. "03"] = true
	w.env.missing_resources[DIGIT .. "4"] = true

	-- A mods reload loads the files again; nothing is asked for until a boss has a bar.
	w:reload()
	w:step()
	t.eq(asked.n, nil)

	for i = 1, 4 do
		w.tags:tag(w:started("boss" .. i))
		w:step()
		check(t, w, "roman", i .. " bosses", { [2] = true })
	end

	t.eq(w:bars().boss2, SKULL .. "boss2")
	t.eq(w:bars().boss3, "III boss3", "the others keep their numbers")
	t.eq(asked.n, 5)
	w:set("boss_healthbar_numbering", "greek")
	w:step()
	check(t, w, "greek", "Greek", { [3] = true })
	w:set("boss_healthbar_numbering", "roman")
	w:step()
	check(t, w, "roman", "Roman again", { [2] = true })
	w:set("boss_healthbar_numbering", "digits")
	w:step()
	check(t, w, "digits", "digits", { [4] = true })
	t.eq(asked.n, 5 + 24 + 8)
	asked.n = nil

	-- And each is in a package that Healthbars holds (test_packages.lua).
	local packages = dofile(t.root .. "tests/Healthbars/fixtures/icon_packages.lua")

	for name, n in pairs(asked) do
		t.eq(n, 1, name)
		t.ok(packages[name], name .. " is in no known package")
	end
end)

test("Greek adds the game's bold font to the fonts of the names, in every language, and gives the game's list back", function(t)
	-- What the game itself has for each language (ui_fonts_definitions.lua).
	local lists = {
		en = "machine_medium%s darktide_custom_regular",
		de = "machine_medium%s darktide_custom_regular",
		ja = "machine_medium noto_sans_jp_black%s darktide_custom_regular",
		ko = "machine_medium noto_sans_kr_black%s darktide_custom_regular",
		["zh-cn"] = "machine_medium noto_sans_sc_black%s darktide_custom_regular",
		["zh-tw"] = "machine_medium noto_sans_tc_black%s darktide_custom_regular",
	}

	for language, list in pairs(lists) do
		local w = new_world(t, { language = language, tags = false, style = "greek" })
		local game, greek = list:format(""), list:format(" proxima_nova_bold")
		local without = {}

		-- The fonts of the language are there only later, and the game fills its lists anew.
		if w.fonts_loaded then
			t.eq(name_fonts(w), "machine_medium proxima_nova_bold darktide_custom_regular", language)
			w.fonts_loaded()
			t.eq(name_fonts(w), game, language)
		end

		for font, data in pairs(w.G.Managers.font._font_definitions) do
			without[font] = not font:find("^machine_medium") and table.concat(data.path, " ") or nil
		end

		for i = 1, 3 do
			w:started("boss" .. i)
			t.eq(name_fonts(w), greek, language .. ": boss " .. i)
		end

		-- The game's variants of the font have the same list.
		for _, variant in ipairs({ "_masked", "_write_mask", "_no_render_flags" }) do
			t.eq(table.concat(w.G.Managers.font:data_by_type("machine_medium" .. variant).path, " "):gsub(FONTS, ""), greek,
				language .. ": " .. variant)
		end

		-- A mod that adds fonts has the lists filled anew while bars are there: any changed setting brings ours back.
		w.G.Managers.font:_setup_font_definitions(w.G.require("scripts/managers/ui/ui_fonts_definitions").locale_specific_fonts[language])
		t.eq(name_fonts(w), game, language .. ": filled anew")
		w:set("show_vanilla_boss_bar_indicators", false)
		t.eq(name_fonts(w), greek, language .. ": filled anew, a setting changed")

		w:set("boss_healthbar_numbering", "roman")
		t.eq(name_fonts(w), game, language .. ": Roman")
		w:set("boss_healthbar_numbering", "greek")
		t.eq(name_fonts(w), greek, language .. ": Greek again")
		w:reload()
		t.eq(name_fonts(w), greek, language .. ": reloaded")
		w:set("boss_healthbar_numbering", "off")
		t.eq(name_fonts(w), game, language .. ": off")
		w:set("boss_healthbar_numbering", "greek")
		w:disable()
		t.eq(name_fonts(w), game, language .. ": disabled")

		for font, fonts in pairs(without) do
			t.eq(table.concat(w.G.Managers.font:data_by_type(font).path, " "), fonts, language .. ": " .. font)
		end
	end
end)

test("in Russian the game has the bold font there itself, and it stays", function(t)
	local w = new_world(t, { language = "ru", tags = false, style = "greek" })
	local game = "machine_medium proxima_nova_bold darktide_custom_regular"

	w:started("a")
	t.eq(name_fonts(w), game)

	for _, style in ipairs({ "roman", "greek", "digits", "off" }) do
		w:set("boss_healthbar_numbering", style)
		t.eq(name_fonts(w), game, style)
	end

	w:enable()
	w:disable()
	t.eq(name_fonts(w), game, "disabled")
end)

test("a game without the fonts' manager, the font or its list, or with another mod's list, stops nothing", function(t)
	local cases = {
		none = function() end,
		no_font = function(world)
			world.G.Managers.font = { data_by_type = function() end }
		end,
		no_list = function(world)
			world.G.Managers.font = { data_by_type = function()
				return { path = FONTS .. "machine_medium" }
			end }
		end,
		empty = function(world)
			local data = { path = {} }

			world.G.Managers.font = { data_by_type = function()
				return data
			end }
		end,
		one = function(world)
			local data = { path = { FONTS .. "machine_medium" } }

			world.G.Managers.font = { data_by_type = function()
				return data
			end }
		end,
	}

	for name, before_load in pairs(cases) do
		local w = new_world(t, { tags = false, style = "greek", before_load = function(world)
			world.G.Managers.font = nil
			before_load(world)
		end })

		w:started("a")
		w:step()
		t.eq(w:bars().a, "Α a", name)

		if name == "empty" then
			t.eq(name_fonts(w), "proxima_nova_bold")
		elseif name == "one" then
			t.eq(name_fonts(w), "machine_medium proxima_nova_bold")
		end

		w:set("boss_healthbar_numbering", "off")
		w:step()
		t.eq(w:bars().a, SKULL .. "a", name)

		if name == "empty" then
			t.eq(name_fonts(w), "")
		elseif name == "one" then
			t.eq(name_fonts(w), "machine_medium")
		end
	end

	-- A game that no longer has the bold font.
	local without = new_world(t, { tags = false, style = "greek", before_load = function(world)
		add_font_manager(world, "en")
		world.env.missing_resources[GREEK_FONT] = true
	end })

	without:started("a")
	t.eq(name_fonts(without), "machine_medium darktide_custom_regular")
	without:set("boss_healthbar_numbering", "off")
	t.eq(name_fonts(without), "machine_medium darktide_custom_regular")

	-- A list that another mod filled anew without our font.
	local w = new_world(t, { tags = false, style = "greek" })
	local fonts = w.G.Managers.font:data_by_type("machine_medium").path

	table.remove(fonts, 2)
	w:set("boss_healthbar_numbering", "off")
	t.eq(name_fonts(w), "machine_medium darktide_custom_regular")
	table.insert(fonts, 2, GREEK_FONT)
	w:set("boss_healthbar_numbering", "greek")
	w:set("boss_healthbar_numbering", "off")
	t.eq(name_fonts(w), "machine_medium proxima_nova_bold darktide_custom_regular", "another mod's own entry stays")
end)

test("another mod's change function on an icon pass: the pass is left alone", function(t)
	for _, both in ipairs({ true, false }) do
		local w = new_world(t, { style = "greek" })
		local template = w.tags.element._marker_templates.unit_threat
		local create = template.create_widget_defintion
		local calls = 0

		local function foreign()
			calls = calls + 1
		end

		template.create_widget_defintion = function(...)
			local definition = create(...)

			definition.passes[1].change_function = foreign
			definition.passes[2].change_function = both and foreign or nil

			return definition
		end

		local boss = w:started("boss")
		local tag = w.tags:tag(boss)

		w:step()
		t.eq(tag.shown[1].value, TAG .. "tag_enemy", "its pass draws the game's icon")
		t.eq(tag.shown[2].value, both and TAG .. "tag_enemy" or SCANNER .. "01")
		t.eq(calls, both and 2 or 1)
		t.eq(tag.marker.widget.passes[1].change_function, foreign)
		w:set("boss_healthbar_numbering", "off")
		w:step()
		t.eq(tag.marker.widget.passes[1].change_function, foreign, "off leaves it")
		t.eq(tag.shown[2].value, TAG .. "tag_enemy")
		check_clean(t, w, "off")
	end
end)

test("a mod that puts its function over ours on a tag can call it after every change of the setting", function(t)
	-- The game's draw has no protection, so ours must not fail there with the style that the pass has by then.
	local changes = {
		off = function(w)
			w:set("boss_healthbar_numbering", "off")
		end,
		["the other style"] = function(w, style)
			w:set("boss_healthbar_numbering", style == "roman" and "greek" or "roman")
		end,
		disabled = function(w)
			w:disable()
		end,
		reloaded = function(w)
			w:reload()
		end,
	}

	for name, change in pairs(changes) do
		for style in pairs(STYLES) do
			for _, passes_style in ipairs({ true, false }) do
				local label = name .. ", " .. style .. (passes_style and "" or ", without the pass's style")
				local w = new_world(t, { style = style })
				local tag = w.tags:tag(w:started("boss"))
				local wrappers = {}

				w:step()

				for pass = 1, 2 do
					local info = tag.marker.widget.passes[pass]
					local ours = info.change_function

					wrappers[pass] = function(content, pass_style, ...)
						return ours(content, passes_style and pass_style or nil, ...)
					end
					info.change_function = wrappers[pass]
				end

				w:step()
				t.eq(tag.shown[1].value, (select(2, symbol(style, 1))), label .. ": before")
				change(w, style)

				for _ = 1, 3 do
					w:step()

					for pass = 1, 2 do
						t.eq(tag.marker.widget.passes[pass].change_function, wrappers[pass], label)
						t.eq(tag.shown[pass].value, TAG .. "tag_enemy", label .. ": the game's icon")
					end

					t.eq(tag.shown[1].w, tag.marker.widget.style.icon.size[1], label .. ": at the game's size")
				end

				if name == "off" then
					w:set("boss_healthbar_numbering", style)
					w:step()
					t.eq(tag.shown[1].value, TAG .. "tag_enemy", label .. ": another mod's function is left alone")
				end
			end
		end
	end
end)

test("a tag whose functions another mod replaced before the first frame looks as the game draws it", function(t)
	-- The engine stops the game over a pass without a material.
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style })
		local tag, plain = w.tags:tag(w:started("boss")), w.tags:tag(w:boss("enemy"))

		for pass = 1, 2 do
			tag.marker.widget.passes[pass].change_function = function() end
		end

		for i = 1, 120 do
			if i == 61 then
				w:set("boss_healthbar_numbering", "off")
			end

			w:step()
			t.same(tag.shown[1], plain.shown[1], style .. ", frame " .. i)
			t.eq(tag.shown[2].value, TAG .. "tag_enemy", style .. ": the growing copy")
		end
	end
end)

test("a tag's icon without a size or a place, and a pass of another kind with the icon's name, are left alone", function(t)
	local w = new_world(t, { style = "greek" })
	local template = w.tags.element._marker_templates.unit_threat
	local create = template.create_widget_defintion

	template.create_widget_defintion = function(...)
		local definition = create(...)

		definition.passes[#definition.passes + 1] = { pass_type = "rotated_texture", style_id = "arrow", value_id = "icon",
			data = {} }

		return definition
	end

	for style in pairs(STYLES) do
		w:set("boss_healthbar_numbering", style)

		local tag = w.tags:tag(w:started(style))
		local passes = tag.marker.widget.passes
		local last = passes[#passes]

		w:step()
		t.eq(tag.shown[1].value, (select(2, symbol(style, w:number(style)))))
		t.eq(last.value_id, "icon", style)
		t.eq(last.style_id, "arrow", style)
		t.eq(last.change_function, nil, style)
	end

	-- The function is called itself here: the template needs the size too.
	w:set("boss_healthbar_numbering", "greek")

	for _, field in ipairs({ "size", "offset" }) do
		local widget = w.tags:tag(w:started(field)).marker.widget
		local pass = widget.passes[1]
		local own_style = widget.style[pass.style_id]

		t.ok(own_style ~= widget.style.icon, "a style of its own")
		widget.style.icon[field] = nil
		pass.change_function(widget.content, own_style)
	end
end)

test("markers that other mods add at the same moment: the number goes to the tag, found by its unit and its data", function(t)
	local w = new_world(t)
	local boss, enemy = w:started("boss"), w:boss("enemy")
	local element = w.tags.element
	local extra = {}

	local function add_marker(self, kind, unit, callback, data)
		w.tags.game_add_marker(self, kind, unit, callback, data)
		-- Of the same boss with other data, of another unit with the same data, and one without data.
		w.tags.game_add_marker(self, "unit_threat", boss, nil, { tag_instance = data.tag_instance })
		w.tags.game_add_marker(self, "unit_threat", enemy, nil, data)
		w.tags.game_add_marker(self, "unit_threat", boss, nil, nil)
	end

	w.tags.add_marker = add_marker

	local tag = w.tags:tag(boss)

	w.tags.add_marker = nil

	for i = 2, 4 do
		extra[i] = element._markers[i]
		t.eq(extra[i].widget.passes[1].value_id, "icon", "marker " .. i)
	end

	t.eq(element._markers[1], tag.marker)
	t.eq(tag.marker.widget.passes[1].value_id, "healthbars_icon")

	-- A tag whose marker another mod kept back changes nothing.
	w.tags.add_marker = function() end
	w.G.Managers.event:trigger("add_world_marker_unit", "unit_threat", boss, nil, { tag_instance = tag.instance })
	t.eq(#element._markers, 4)
end)

test("markers of every other kind keep the game's widget, and a deleted object as a marker's data is never read", function(t)
	local w = new_world(t)
	local boss, enemy = w:started("boss"), w:boss("enemy")
	local element = w.tags.element
	local deleted = setmetatable({ __deleted = true }, {
		__index = function(_, key)
			error("Cannot access property " .. tostring(key) .. " on destroyed object")
		end,
	})
	local plain = widget_shape(w.tags:tag(enemy).marker.widget)
	local event = w.G.Managers.event

	-- An interaction's extension, a nameplate's player, no data, and no unit.
	event:trigger("add_world_marker_unit", "unit_threat", boss, nil, deleted)
	event:trigger("add_world_marker_unit", "unit_threat", boss, nil, "player")
	event:trigger("add_world_marker_unit", "unit_threat", boss)
	event:trigger("add_world_marker_unit", "unit_threat", nil, nil, { tag_instance = {} })

	-- A new number and a new style look through all of them.
	w:started("second")
	w:set("boss_healthbar_numbering", "greek")
	w:set("boss_healthbar_numbering", "roman")

	for i = 1, #element._markers do
		t.same(widget_shape(element._markers[i].widget).passes, plain.passes, "marker " .. i)
	end

	-- A widget without passes, content or styles, as a patch could leave it.
	for _, part in ipairs({ "passes", "content", "style" }) do
		local tag = w.tags:tag(boss)
		local widget = tag.marker.widget

		tag.marker.widget = { passes = widget.passes, content = widget.content, style = widget.style, [part] = false }
		w:set("boss_healthbar_numbering", "off")
		w:set("boss_healthbar_numbering", "greek")
		tag.marker.widget = nil
		w:set("boss_healthbar_numbering", "off")
		w:set("boss_healthbar_numbering", "roman")
		table.remove(element._markers)
	end

	-- No list of markers at all.
	local markers = element._markers

	element._markers = nil
	w:set("boss_healthbar_numbering", "off")
	w:set("boss_healthbar_numbering", "roman")
	w.tags.add_marker = function() end
	event:trigger("add_world_marker_unit", "unit_threat", boss, nil, { tag_instance = {} })
	element._markers = markers
end)

test("no tag leaves a material behind, and an ended tag leaves nothing", function(t)
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style })
		local boss = w:started("boss")

		for i = 1, 50 do
			local tag = w.tags:tag(boss, w.tags.ENEMY_TAGS[i % 5 + 1])

			for _ = 1, 3 do
				w:step()
			end

			for pass = 1, 2 do
				t.eq(tag.marker.widget.style[tag.marker.widget.passes[pass].style_id].material_values, nil)
			end

			w.tags:untag(tag)
		end

		t.eq(w.tags.materials, 0, style)
		t.eq(#w.tags.element._markers, 0)
	end
end)

test("a name without the skull, or one that another mod changed, is left as it is", function(t)
	local w = new_world(t, { tags = false })
	local a = w:started("a")
	local target = w.element._active_targets_by_unit[a]

	w:step()
	t.eq(target.localized_display_name, "I a")

	-- BossNameFix, for example, could write its own name with the skull or without.
	target.localized_display_name = "The Twin"
	w:started("b")
	w:step()
	t.eq(w:bars()[a], "The Twin")
	w:set("boss_healthbar_numbering", "off")
	w:step()
	t.eq(w:bars()[a], "The Twin", "not the old name")
	target.localized_display_name = SKULL .. "The Twin"
	w:set("boss_healthbar_numbering", "roman")
	w:step()
	t.eq(w:bars()[a], "I The Twin")
	w:set("boss_healthbar_numbering", "off")
	w:step()
	t.eq(w:bars()[a], SKULL .. "The Twin")

	-- A patch that changes what stands in front of the name.
	target.localized_display_name = "* The Twin"
	w:set("boss_healthbar_numbering", "roman")
	w:step()
	t.eq(w:bars()[a], "* The Twin")

	-- The skull without its space is not the game's either, as in front of a digit.
	for _, name in ipairs({ SKULL_LETTER .. "The Twin", SKULL_LETTER .. "3 The Twin" }) do
		target.localized_display_name = name

		for _, style in ipairs({ "digits", "roman" }) do
			w:set("boss_healthbar_numbering", style)
			w:step()
			t.eq(w:bars()[a], name, style)
		end
	end

	target.localized_display_name = 5
	w:set("boss_healthbar_numbering", "greek")
	w:step()
	t.eq(w:bars()[a], 5)
end)

test("a value of the setting that this version doesn't know turns the numbers off", function(t)
	local w = new_world(t, { style = "digits" })

	w.tags:tag(w:started("a"))
	w:step()
	check(t, w, "digits", "before")
	w:set("boss_healthbar_numbering", "a later style")
	check_clean(t, w, "unknown")
	w:step()
	check(t, w, "off", "unknown")
end)

test("only the bar's own string changes: not the breed, the boss extension or what Localize gives", function(t)
	local w = new_world(t, { tags = false })
	local a = w:started("a")
	local extension = w.units[a].extensions.boss_system
	local breed = w.units[a].breed
	local before = { breed = w.env.deep_clone(breed), n = 0 }

	for _ in pairs(extension) do
		before.n = before.n + 1
	end

	w:step()
	t.eq(w:bars()[a], "I a")
	t.same(breed, before.breed)
	t.eq(w.G.Localize(extension:display_name()), "a")

	local n = 0

	for _ in pairs(extension) do
		n = n + 1
	end

	t.eq(n, before.n)
end)

test("the hook on a boss's start comes with the first mission's HUD, once, and only while the numbers are on", function(t)
	local function calls(w, kind)
		local n = 0

		for _, call in ipairs(w.env:calls_of(kind)) do
			if call.args[2] == "event_boss_encounter_start" then
				t.eq(call.args[1], "HudElementBossHealth")
				n = n + 1
			end
		end

		return n
	end

	local w = new_world(t, { style = "off", tags = false })

	w:started("a")
	w:step()
	w:rebuild()
	t.eq(calls(w, "hook_safe"), 0, "off")
	w:set("boss_healthbar_numbering", "greek")
	w:set("boss_healthbar_numbering", "roman")
	t.eq(calls(w, "hook_safe"), 1)
	w:rebuild()
	t.eq(calls(w, "hook_safe"), 1)
	w:set("boss_healthbar_numbering", "off")
	t.eq(calls(w, "hook_disable"), 1)
	w:set("boss_healthbar_numbering", "roman")
	t.eq(calls(w, "hook_enable"), 1)
	w:set("only_active_in_psykhanium", true)
	t.eq(calls(w, "hook_disable"), 2)
	t.eq(calls(w, "hook_safe"), 1)

	-- No other hook than before, and none that runs in every frame.
	local methods = {}

	for _, kind in ipairs({ "hook", "hook_safe", "hook_origin", "hook_require" }) do
		for _, call in ipairs(w.env:calls_of(kind)) do
			if tostring(call.args[1]):find("[Bb]oss") or tostring(call.args[1]):find("[Mm]arker") then
				methods[#methods + 1] = tostring(call.args[1]):match("[^/]+$") .. (type(call.args[2]) == "string" and
					"." .. call.args[2] or "")
			end
		end
	end

	table.sort(methods)
	t.same(methods, { "HudElementBossHealth.destroy", "HudElementBossHealth.event_boss_encounter_start",
		"HudElementBossHealth.event_boss_hud_update_dynamic_bar_anchors", "HudElementBossHealth.update",
		"HudElementWorldMarkers.destroy", "HudElementWorldMarkers.event_add_world_marker_unit",
		"HudElementWorldMarkers.init", "hud_element_boss_health_definitions" })

	-- On from the start: DMF would keep a hook on a class that is not loaded yet, so it waits for the HUD.
	w = new_world(t, { tags = false })

	local first, class_loaded

	for i, call in ipairs(w.env.calls) do
		if call.kind == "hook_safe" and call.args[2] == "event_boss_encounter_start" then
			first = i
		elseif call.kind == "hook_safe" and call.args[2] == "event_boss_hud_update_dynamic_bar_anchors" then
			class_loaded = i
		end
	end

	t.eq(calls(w, "hook_safe"), 1)
	t.ok(first > class_loaded)

	local env = t.Env.new({ settings = { boss_healthbar_numbering = "roman" } })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")
	env.mod.on_enabled()
	env.mod.on_setting_changed("boss_healthbar_numbering")

	for _, call in ipairs(env.calls) do
		t.ok(call.args[2] ~= "event_boss_encounter_start", "the class is not loaded yet: " .. call.kind)
	end
end)

test("off, a boss, a tag and their frames never reach the numbers' code", function(t)
	local w = new_world(t, { style = "off" })
	local BossNumbers = w.io_dofile_results[BOSS_NUMBERS]

	for name, fn in pairs(BossNumbers) do
		if type(fn) == "function" and name ~= "set_style" then
			BossNumbers[name] = function()
				error(name .. " called")
			end
		end
	end

	local a = w:started("a")
	local tag = w.tags:tag(a)

	w:kill(a)
	w:started("b")

	for _ = 1, 30 do
		w:step()
	end

	t.eq(tag.shown[1].value, TAG .. "tag_enemy")
	check_clean(t, new_world(t, { style = "off" }), "off")
	t.eq(next(w.env.persistent.Healthbars.boss_numbers), nil)
end)

test("a frame with numbered bars and tags, one boss dying, makes no table and no string", function(t)
	for style in pairs(STYLES) do
		local w = new_world(t, { style = style })
		local a, b = w:started("a"), w:started("b")
		local tags = { w.tags:tag(a), w.tags:tag(a, "enemy_companion_target"), w.tags:tag(b) }

		w:step()
		w:kill(b)

		for _ = 1, 20 do
			w:step()
		end

		local update = w:handler("update")
		local element, renderer, settings = w.element, w.ui_renderer, w.render_settings
		local passes = {}

		for _, tag in ipairs(tags) do
			local widget = tag.marker.widget

			for i = 1, 2 do
				passes[#passes + 1] = { widget.passes[i].change_function, widget.content,
					widget.style[widget.passes[i].style_id] }
			end
		end

		t.eq(#passes, 6)

		local function frames(n)
			for i = 1, n do
				-- Below the poll of the indicators, which test_boss.lua covers.
				update(element, 0, w.now, renderer, settings)

				for k = 1, 6 do
					passes[k][1](passes[k][2], passes[k][3])
				end
			end
		end

		collectgarbage("collect")
		collectgarbage("stop")
		frames(50)

		local before = collectgarbage("count")

		frames(1000)

		local bytes = (collectgarbage("count") - before) * 1024

		collectgarbage("restart")
		t.eq(bytes, 0, style)
	end
end)

test("with the indicators on, a name with a number is measured once and the rows keep clear of it", function(t)
	local w = new_world(t, { tags = false, mark_mover = false, name_width = function(text)
		return #text * 10
	end })
	local a = w:started("a")

	w:add_buff(a, "bleed", 4)

	for _ = 1, 30 do
		w:step()
	end

	t.eq(#w.measures, 1)
	t.eq(w.measures[1].text, "I a")
	w:set("boss_healthbar_numbering", "greek")

	for _ = 1, 30 do
		w:step()
	end

	t.eq(#w.measures, 2)
	t.eq(w.measures[2].text, "Α a")
end)

test("off, disabled, or reloaded with it off: the bar of a dying boss that moves then shows no number", function(t)
	-- The game never writes the name of a dead boss, so its bar shows what the widget that it moves to had
	-- last (hud_element_boss_health.lua:277-284).
	local ways = {
		off = function(w)
			w:set("boss_healthbar_numbering", "off")
		end,
		disabled = function(w)
			w:disable()
		end,
		reloaded = function(w)
			w.env.settings.boss_healthbar_numbering = "off"
			w:reload()
		end,
	}

	for way, turn_off in pairs(ways) do
		for style in pairs(STYLES) do
			local label = way .. ", " .. style
			local w = new_world(t, { style = style, spectator = true, tags = false })
			local a = w:started("a")

			-- The large bar of a boss alone keeps this name while there are two.
			w:step()

			local b = w:started("b")

			w:step()
			turn_off(w)
			w:step()
			w:kill(a)
			w:kill(b)
			w:remove(b)
			w:step()

			for i, element in ipairs(w:elements()) do
				t.same(w:bars(element), { SKULL .. "a", a = SKULL .. "a" }, label .. ", HUD " .. i)
			end

			-- The same for every bar, those below the first two rows included, also in an element that no HUD
			-- lists.
			for _, listed in ipairs({ true, false }) do
				local units = {}

				w = new_world(t, { style = style, tags = false })

				for i = 1, 6 do
					units[i] = w:started("boss" .. i)
					w:step()
				end

				for i = 6, 2, -1 do
					w:kill(units[i])
					w:remove(units[i])
				end

				w:step()

				if not listed then
					w.hud._elements.HudElementBossHealth = nil
				end

				turn_off(w)

				local groups = w.element._widget_groups

				t.eq(#groups, 7)

				for i = 1, 7 do
					t.eq(groups[i].health.content.text:sub(1, #SKULL), SKULL, label .. ": bar " .. i)
				end
			end
		end
	end
end)

test("a boss element that no HUD lists gets the game's names back too", function(t)
	for _, way in ipairs({ "off", "disabled" }) do
		local w = new_world(t, { tags = false })

		w:started("a")
		w:step()
		w.hud._elements.HudElementBossHealth = nil

		if way == "off" then
			w:set("boss_healthbar_numbering", "off")
		else
			w:disable()
		end

		check_clean(t, w, way)
	end
end)

test("a name that is no text, a bar without one, and an element without the game's fields stop nothing", function(t)
	local w = new_world(t)
	local a = w:started("a")
	local element = w.element
	local target = element._active_targets_by_unit[a]
	local tag = w.tags:tag(a)

	for _, name in ipairs({ false, true, 5, {} }) do
		target.localized_display_name = name

		for _, style in ipairs({ "greek", "off", "digits", "roman" }) do
			w:set("boss_healthbar_numbering", style)
			t.eq(target.localized_display_name, name, style)
		end
	end

	-- A patch that renames a field: the tags keep working.
	for _, field in ipairs({ "_widget_groups", "_active_targets_array" }) do
		local value = element[field]

		element[field] = nil

		for _, style in ipairs({ "greek", "off", "digits", "roman" }) do
			w:set("boss_healthbar_numbering", style)
			w.tags:frame()
			t.eq(tag.shown[1].value, (select(2, symbol(style, 1))) or TAG .. "tag_enemy", field .. ", " .. style)
		end

		element[field] = value
	end

	-- Bars without a widget or a text.
	local groups = element._widget_groups

	element._widget_groups = { false, {}, { health = {} }, { health = { content = {} } } }

	for _, style in ipairs({ "greek", "off", "digits", "roman" }) do
		w:set("boss_healthbar_numbering", style)
	end

	element._widget_groups = groups
end)

test("a number keeps neither a gone boss's unit nor its boss extension in memory", function(t)
	local w = new_world(t, { tags = false })
	local tables = w.env.persistent.Healthbars
	local unit = {}

	tables.boss_numbers[{}] = 7
	tables.boss_number_owners[unit] = {}
	collectgarbage()
	collectgarbage()
	t.eq(next(tables.boss_numbers), nil, "the unit")
	t.eq(tables.boss_number_owners[unit], nil, "the boss extension")
end)

test("a new marker's result from the game or another mod is passed on", function(t)
	local w = new_world(t)
	local boss = w:started("boss")
	local results = {}

	for _, call in ipairs(w.env.calls) do
		if call.kind == "hook" and call.args[2] == "event_add_world_marker_unit" then
			results[#results + 1] = call.args[3](function(...)
				w.tags.game_add_marker(...)

				return "the marker"
			end, w.tags.element, "unit_threat", boss, nil, { tag_instance = false })
		end
	end

	t.same(results, { "the marker" })
end)

test("from the Psykhanium to a mission and back, the new HUD turns the numbers on and off by both settings", function(t)
	-- Setting, its value, and whether the numbers are on in the Psykhanium and in a mission.
	local cases = {
		{ "only_active_in_psykhanium", true, true, false },
		{ "psykhanium_healthbar_behavior", "vanilla_only", false, true },
	}

	for _, case in ipairs(cases) do
		local w = new_world(t, { settings = { [case[1]] = case[2] } })

		local function new_place(mode)
			w.mode = mode
			w.tags:new_element()
			w:new_own_hud()
			t.eq(w.io_dofile_results[BOSS_NUMBERS].shown, case[mode == "shooting_range" and 3 or 4],
				case[1] .. ": " .. mode)
		end

		for i = 1, 2 do
			new_place("shooting_range")
			new_place("coop_complete_objective")

			local unit = w:started("boss" .. i)

			w:step()
			check(t, w, case[4] and "roman" or "off", case[1])
			t.eq(w:number(unit), case[4] and i or nil, case[1])
		end
	end
end)

test("a start that comes while the numbers are off gives no number", function(t)
	-- DMF can still run a hook in the call in which it is turned off.
	local w = new_world(t, { style = "off", tags = false })

	w.io_dofile_results[BOSS_NUMBERS].on_encounter_start(w.element, w:started("a"))
	t.eq(next(w.env.persistent.Healthbars.boss_numbers), nil)
end)

-- Random fights with up to 14 bosses on 6 or 12 bars, against a model: a boss with a new bar gets the
-- lowest number that no other holds, and a living boss never changes it. A number is held by a boss
-- that is there and either lives or has a bar. A dying one that gets a bar in a new HUD can have its old
-- number again, if nobody took it meanwhile.
local function fuzz(t, seed, steps)
	local random = math.random
	local styles = { "digits", "roman", "greek", "off" }

	math.randomseed(seed)

	local w = new_world(t, { style = "greek", spectator = seed % 2 == 0, max_bars = seed % 3 == 0 and 12 or nil })
	local style = "greek"
	local units, dying, model, last = {}, {}, {}, {}
	local count = { given = 0, bars = 0, tags = 0, over = 0, ghosts = 0 }
	local n = 0

	local function has_bar(unit)
		for _, element in ipairs(w:elements()) do
			if element._active_targets_by_unit[unit] then
				return true
			end
		end

		return false
	end

	local function there(unit)
		return w.env.units[unit] ~= nil and w.env.units[unit].boss_system ~= nil
	end

	-- The numbers after an event. `leaving`: the number of a boss that was removed alive. It holds the
	-- number until the end of its own last event, in which a waiting boss can get a bar.
	local function follow(label, leaving)
		local new = {}

		for _, unit in ipairs(w.order) do
			if there(unit) and has_bar(unit) and not model[unit] and style ~= "off" then
				new[#new + 1] = unit
			end
		end

		for unit in pairs(model) do
			if not there(unit) or not w.G.HEALTH_ALIVE[unit] and not has_bar(unit) then
				model[unit] = nil
			end
		end

		if #new == 1 then
			local held = {}

			local function lowest()
				local number = 1

				while held[number] do
					number = number + 1
				end

				return number
			end

			for _, number in pairs(model) do
				held[number] = true
			end

			if leaving then
				held[leaving] = true
			end

			local unit = new[1]
			local number = w:number(unit)
			local right = lowest()

			if not w.G.HEALTH_ALIVE[unit] and number == last[unit] and not held[number] then
				right = number
			elseif w.spectator and number ~= right then
				-- A dying boss can have a bar in one HUD and none in the other, and only the bars of the HUD
				-- that got the event first count. So its number is free or not.
				for i = 1, #dying do
					local other = model[dying[i]]

					if other and number == other then
						held[other] = nil
						model[dying[i]] = nil
					end
				end

				right = lowest()
			end

			t.eq(number, right, label .. ": the number of " .. unit)
			count.given = count.given + 1
		else
			for _, unit in ipairs(new) do
				t.ok(w:number(unit), label .. ": no number for " .. unit)
			end
		end

		local seen = {}

		for _, unit in ipairs(new) do
			model[unit] = w:number(unit)
			last[unit] = model[unit]
		end

		for unit, number in pairs(model) do
			if w.G.HEALTH_ALIVE[unit] or has_bar(unit) then
				t.eq(w:number(unit), number, label .. ": " .. unit .. " changed its number")
				t.ok(not seen[number], label .. ": two bosses with " .. number)
				seen[number] = true
				count.over = count.over + (number > 6 and 1 or 0)
			end
		end
	end

	local function restart()
		for _, element in ipairs(w:elements()) do
			element:destroy(w.ui_renderer)
		end

		w.element = w:new_element(w.hud)
		w.spectator = w.spectator and w:new_element(w.spectator_hud)
		w:hud_created()

		-- Every boss that had started, in any order (extension_system_base.lua walks them with pairs).
		local all = {}

		for _, list in ipairs({ units, dying }) do
			for _, unit in ipairs(list) do
				if w.started_once[unit] then
					table.insert(all, random(#all + 1), unit)
				end
			end
		end

		for _, unit in ipairs(all) do
			w:start(unit)
			follow("restart")
		end
	end

	w.started_once = {}

	for step = 1, steps do
		local r = random()
		local label = "seed " .. seed .. ", step " .. step

		if r < 0.25 and #units + #dying < 14 then
			n = n + 1
			units[#units + 1] = w:boss("b" .. n, random() < 0.2 and 5 or nil)

			if random() < 0.3 then
				w.tags:tag(units[#units])
			end
		elseif r < 0.45 and #units > 0 then
			local unit = units[random(#units)]

			w.started_once[unit] = true
			w:start(unit)
			follow(label .. ": start")
		elseif r < 0.58 and #units > 0 then
			local unit = table.remove(units, random(#units))

			w:kill(unit)

			-- The server ends a dead enemy's tags.
			for _ = 1, #(w.tags.on_unit[unit] or {}) do
				w.tags:untag(w.tags.on_unit[unit][1])
			end

			dying[#dying + 1] = unit
			follow(label .. ": death")
		elseif r < 0.74 and #dying > 0 then
			w:remove(table.remove(dying, random(#dying)))
			follow(label .. ": removed")
		elseif r < 0.80 and #units > 0 then
			local unit = table.remove(units, random(#units))

			for _ = 1, #(w.tags.on_unit[unit] or {}) do
				w.tags:untag(w.tags.on_unit[unit][1])
			end

			local number = model[unit]

			w:remove(unit)
			follow(label .. ": removed alive", number)
		elseif r < 0.90 and #units > 0 then
			local unit = units[random(#units)]
			local list = w.tags.on_unit[unit]

			if list and (#list == 4 or #list > 0 and random() < 0.4) then
				w.tags:untag(list[random(#list)])
			else
				w.tags:tag(unit, w.tags.ENEMY_TAGS[random(5)])
			end
		elseif r < 0.93 then
			style = styles[random(4)]
			w:set("boss_healthbar_numbering", style)
			follow(label .. ": " .. style)
		elseif r < 0.95 then
			restart()
		elseif r < 0.965 then
			w:disable()
			w:step()
			check(t, w, "off", label .. ": disabled")
			w:enable()
			follow(label .. ": enabled")
		elseif r < 0.98 then
			w:reload()
			follow(label .. ": reloaded")
		end

		w:step()
		check(t, w, style, label)

		for _, target in ipairs(w.element._active_targets_array) do
			count.bars = count.bars + 1
			count.ghosts = count.ghosts + (there(target.unit) and 0 or 1)
		end

		for tag in pairs(w.tags.all) do
			count.tags = count.tags + (tag.shown and 1 or 0)
		end
	end

	return count
end

test("random fights against a model: every bar and tag shows its own boss's number after every step", function(t)
	local seeds = tonumber(os.getenv("HB_BOSS_NUMBER_SEEDS")) or 8
	local total = { given = 0, bars = 0, tags = 0, over = 0, ghosts = 0 }

	for seed = 1, seeds do
		for key, value in pairs(fuzz(t, seed, 700)) do
			total[key] = total[key] + value
		end
	end

	-- The run reached what it is for: numbers above six, tags, and ghost bars.
	t.ok(total.given > 40 * seeds and total.bars > 1000 * seeds and total.tags > 500 * seeds, "given " .. total.given ..
		", bars " .. total.bars .. ", tags " .. total.tags)
	t.ok(total.over > 0 and total.ghosts > 0, "over six " .. total.over .. ", ghosts " .. total.ghosts)
end)

test("the setting: digits by default, below the boss bars' indicators and not under them, with its texts in 12 languages", function(t)
	local env = t.Env.new()
	local localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	local data = env:load(MOD_DIR .. "Healthbars_data.lua")
	local languages = { "en", "de", "it", "es", "pl", "pt-br", "ja", "ko", "zh-cn", "zh-tw", "ru", "fr" }
	local found

	local function walk(widgets)
		for i, widget in ipairs(widgets or {}) do
			if widget.setting_id == "boss_healthbar_numbering" then
				found = widget
				t.eq(widgets[i - 1].setting_id, "show_vanilla_boss_bar_indicators")
			end

			walk(widget.sub_widgets)
		end
	end

	walk(data.options.widgets)
	t.eq(found.type, "dropdown")
	t.eq(found.default_value, "digits")
	t.same({ found.options[1].value, found.options[2].value, found.options[3].value, found.options[4].value,
		found.options[5] }, { "digits", "roman", "greek", "off" })

	for _, id in ipairs({ found.setting_id, found.tooltip, found.options[1].text, found.options[2].text,
		found.options[3].text, found.options[4].text }) do
		for _, language in ipairs(languages) do
			local text = localization[id] and localization[id][language]

			t.ok(type(text) == "string" and text ~= "", id .. ": " .. language)
			t.ok(not text:find("%", 1, true), id .. ": " .. language .. ": DMF formats it")
		end
	end

	for _, language in ipairs(languages) do
		-- The numbers in the tooltip are the last digit and the last Roman numeral.
		local tooltip = localization[found.tooltip][language]

		t.ok(tooltip:find("8%D+5"), language)

		for i = 1, 3 do
			for option, symbol_text in ipairs({ tostring(i), ("I"):rep(i), GREEK[i] }) do
				t.ok(localization[found.options[option].text][language]:find(symbol_text, 1, true),
					language .. ": " .. symbol_text)
			end
		end
	end
end)

return tests
