-- The texts' settings (increment 18b): sizes and colours for damage numbers of normal hits, weakspot hits and critical
-- hits, the DPS report and the info label, the animation of a new damage number and how many damage numbers an enemy
-- shows. What HealthbarsDraw.lua, HealthbarsNumbers.lua and HealthbarsRecords.lua make of the saved settings against
-- support/text_reference.lua, which computes the same from the design's rules a second way: every size at several
-- resolutions and HUD scales, the animation frame by frame, colours with their opacity, the limit, and settings that
-- change in the middle of a fight. At the defaults, unset or broken, every call is bit for bit the one of a draw that
-- never got a setting, which parity.lua and test_r_parity.lua compare with the world markers. Then the same through
-- HealthbarsRuntime.lua in support/runtime_world.lua's small game. The options page is test_settings.lua's.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local FONT_DATA = { path = { "content/ui/fonts/proxima_nova_bold" }, render_flags = 3 }
local ICON = "content/ui/materials/icons/presets/preset_13"
local SOFT = "content/ui/materials/masks/gradient_radial"

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

local function reference(t)
	return dofile(t.root .. "tests/Healthbars/support/text_reference.lua")
end

-- A generator of its own: random(n) is 1 to n, random() 0 to 1.
local function new_random(seed)
	return function(n)
		seed = (seed * 16807) % 2147483647

		return n and seed % n + 1 or seed / 2147483647
	end
end

local function merged(...)
	local out = {}

	for i = 1, select("#", ...) do
		for k, v in pairs((select(i, ...)) or {}) do
			out[k] = v
		end
	end

	return out
end

-- The resolution scale and the HUD scale of a screen: 720p, 1080p, 1440p and 4K, with the game's HUD scale of 100, 83,
-- 75 and 50 % (scripts/settings/options/interface_settings.lua: 50 to 100).
local SCREENS = {}

for _, RS in ipairs({ 2 / 3, 1, 4 / 3, 2 }) do
	for _, hud in ipairs({ 1, 0.83, 0.75, 0.5 }) do
		SCREENS[#SCREENS + 1] = { RS = RS, P = RS * hud, hud = hud }
	end
end

-- ---------------------------------------------------------------------------
-- The draw on its own, with the settings read as the runtime reads them
-- ---------------------------------------------------------------------------

local UNITS = setmetatable({}, {
	__index = function(_, unit)
		return unit
	end,
})

local Screen = {}

Screen.__index = Screen

-- HealthbarsDraw.lua over engine stand-ins (support/draw_stubs.lua), without any setting so far.
local function new_screen(t)
	local env = t.Env.new({ modules = { ["scripts/settings/ui/ui_hud_settings"] = { color_tint_0 = { 150, 0, 0, 0 } } } })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env.colors.yellow = { 255, 255, 0 }
	env.colors.orange = { 255, 165, 0 }

	local template = env:load(MOD_DIR .. "HealthbarsCore.lua")
	local Draw = env:load(MOD_DIR .. "HealthbarsDraw.lua")
	local Numbers = env:load(MOD_DIR .. "HealthbarsNumbers.lua")
	local e = dofile(t.root .. "tests/Healthbars/support/draw_stubs.lua").new(env.G, UNITS)

	Numbers.configure(template.damage_number_settings)

	local pool = Numbers.new_pool(8)

	e.deps.template, e.deps.Numbers, e.deps.num_pool = template, Numbers, pool

	local st = Draw.new(e.deps)

	Draw.attach_text(st, FONT_DATA)

	return setmetatable({ t = t, env = env, template = template, Draw = Draw, Numbers = Numbers,
		Records = env:load(MOD_DIR .. "HealthbarsRecords.lua"), e = e, st = st, pool = pool, cfg = {}, enemies = {}, recs = {},
		settings = {}, reference = reference(t), time = 0 }, Screen)
end

-- Every text on, and damage numbers above the report.
local ALL_ON = { show_bar = true, show_damage_numbers = true, show_dps = true, show_armour_type = true,
	post_kill_display_duration = 2 }

-- The saved settings, on top of every text on, read and handed on as HealthbarsRuntime.lua's refresh_cfg does.
function Screen:set(settings)
	self.settings = merged(ALL_ON, settings)
	self.env.settings = self.settings
	self.Records.read_settings(self.cfg, self.env.mod)
	self.Numbers.set_rules(self.cfg.texts)
	self.Draw.set_texts(self.st, self.cfg.texts)
end

-- An enemy whose healthbar is at (x, 10, z): the pixel 960 + 96 * x, 540 + 96 * (z - 2). fields: the record's.
function Screen:enemy(x, z, fields)
	local unit = { x = x, y = 10, z = z - 2, head = true }

	self.env.G.ALIVE[unit] = true

	local rec = merged({ unit = unit, node = 0, vis = 1, alpha = 1, bar_on = false, w_s = 0, in_view = false, ax = 0, ay = 0,
		az = 0, d2 = 0, num_head = false, n_num = 0, num_next = false, grid = false, g_n = 0, g_row = false, fill_x = -60,
		w_h = 120, w_g = 0, off_g = 60, w_b = 0, off_b = 60, off_cap = 66 }, fields)
	local enemy = { rec = rec, numbers = self.reference.new_numbers(), X = 960 + 96 * x, Y = 540 + 96 * (z - 2) }

	self.enemies[#self.enemies + 1] = enemy
	self.recs[#self.recs + 1] = rec

	return enemy
end

-- A hit on the enemy now: in the mod and in the reference.
function Screen:hit(enemy, value, weakspot, critical, max_health)
	self.Numbers.add(self.pool, enemy.rec, value, self.time, weakspot == true, critical == true, max_health or 1e9)
	enemy.numbers:hit(self.settings, self.time, value, weakspot == true, critical == true, max_health or 1e9)
end

-- One frame. o: RS and P (1), I (the colour intensity, 1), alpha (the HUD's, 1), grid.
function Screen:draw(dt, o)
	o = o or {}

	local P, RS = o.P or 1, o.RS or 1

	self.time = self.time + dt
	self.st.resolution.scale = RS
	self.e.draws = {}
	self.Draw.draw(self.st, self.recs, #self.recs, self.e.camera,
		{ gui = "hud gui", alpha_multiplier = 1, color_intensity_multiplier = 1 },
		{ scale = P, inverse_scale = 1 / P, start_layer = 0, alpha_multiplier = o.alpha or 1,
			color_intensity_multiplier = o.I or 1 }, dt, not o.no_text, {}, 0, o.grid)

	return self.e.draws
end

-- One frame, in the mod and in the reference, whose texts are not looked at.
function Screen:step(dt)
	self:draw(dt)

	for _, enemy in ipairs(self.enemies) do
		enemy.numbers:frame(self.settings, dt, 1, 1)
	end
end

function Screen:texts()
	local out = {}

	for _, d in ipairs(self.e.draws) do
		if d.kind == "text" then
			out[#out + 1] = d
		end
	end

	return out
end

-- One frame whose texts must be the reference's: each text, its font size, place, colour and box.
function Screen:compare(dt, o, where)
	local t, Reference = self.t, self.reference
	local P, RS, I, alpha = o.P or 1, o.RS or 1, o.I or 1, o.alpha or 1

	self:draw(dt, o)

	local calls, at = self:texts(), 0
	-- Each healthbar with something to show takes ten layers.
	local drawn = 0

	for k, enemy in ipairs(self.enemies) do
		local rec = enemy.rec
		local expected, places = Reference.texts(self.settings, enemy.numbers, rec.dps_text, rec.label, dt, P, RS,
			self.settings.post_kill_display_duration > 0 and self.cfg.show_numbers)
		local A = alpha * rec.alpha
		local layer = 3 + math.min(10 * drawn, 300) + 2

		drawn = drawn + (#expected > 0 and 1 or 0)

		for i, want in ipairs(expected) do
			at = at + 1

			local d = calls[at]

			if not d then
				t.fail(string.format("%s: enemy %d has %d texts, text %d is missing", where, k, #expected, i))
			end

			local x, y = enemy.X + (rec.fill_x + 1) * P + want.dx, enemy.Y + 6 * P + want.dy

			-- A message only for a difference: this runs for a hundred thousand texts.
			if d.text ~= want.text or math.abs(d.font_size - want.font) > 1e-7 or math.abs(d.pos[1] - x) > 1e-7 or
				math.abs(d.pos[2] - y) > 1e-7 or d.pos[3] ~= layer + want.layer or
				math.abs(d.color[1] - want.color[1] * A) > 1e-7 or math.abs(d.color[2] - want.color[2] * I) > 1e-7 or
				math.abs(d.color[3] - want.color[3] * I) > 1e-7 or math.abs(d.color[4] - want.color[4] * I) > 1e-7 or
				math.abs(d.size[1] - places.box) > 1e-7 or math.abs(d.size[2] - 6 * P) > 1e-7 then
				local describe = "text %s, font %.6f, place %.6f %.6f %g, colour %.4f %.4f %.4f %.4f, box %.4f %.4f"

				t.fail(string.format("%s, enemy %d, text %d (P %.4f, RS %.4f, I %g, alpha %g):\nexpected " .. describe ..
					"\ngot      " .. describe, where, k, i, P, RS, I, A, tostring(want.text), want.font, x, y,
					layer + want.layer, want.color[1] * A, want.color[2] * I, want.color[3] * I,
					want.color[4] * I, places.box, 6 * P, tostring(d.text), d.font_size, d.pos[1], d.pos[2], d.pos[3], d.color[1],
					d.color[2], d.color[3], d.color[4], d.size[1], d.size[2]))
			end
		end

		if rec.n_num ~= #enemy.numbers.list then
			t.fail(string.format("%s: enemy %d keeps %d numbers, not %d", where, k, rec.n_num, #enemy.numbers.list))
		end
	end

	t.eq(#calls, at, where .. ": texts drawn")

	return at
end

-- Random settings; each kind's colour is visible unless `hidden` allows a transparent one.
local function random_settings(Reference, random, hidden)
	local settings = {}

	for _, id in ipairs(Reference.KINDS) do
		if random(4) > 1 then
			settings[id .. "_size"] = 49 + random(151)
		end

		if random(3) > 1 then
			settings[id .. "_color"] = { hidden and random(3) == 1 and 0 or random(255), random(256) - 1, random(256) - 1,
				random(256) - 1 }
		end
	end

	settings.damage_number_animation = ({ "full", "small", "off", nil })[random(4)]
	settings.damage_number_limit = ({ "all", 1, 2, 3, 4, 5, 6, 8, 10, nil })[random(10)]

	return settings
end

-- ---------------------------------------------------------------------------
-- The defaults
-- ---------------------------------------------------------------------------

-- Saved values DMF would not write, for every setting; none of them is a size, a colour, an animation or a limit.
local BROKEN = {
	{ size = "60", color = "white", animation = 1, limit = "7" },
	{ size = true, color = {}, animation = {}, limit = true },
	{ size = {}, color = { 255, 200, 10 }, animation = "huge", limit = {} },
	{ size = false, color = { 90, "200", 10, 20 }, animation = false, limit = false },
	{ size = "small", color = { [1] = 10, [3] = 20, [4] = 30 }, animation = "FULL", limit = 0 },
	{ size = "50 %", color = 5, animation = true, limit = -3 },
	{ size = "", color = { 1, 2, 3, {} }, animation = "", limit = "all " },
	{ size = {}, color = { a = 1, r = 2, g = 3, b = 4 }, animation = 0, limit = 0.5 },
	{ size = "x", color = { false, false, false, false }, animation = { "off" }, limit = "" },
}

local function broken_settings(Reference, values)
	local settings = { damage_number_animation = values.animation, damage_number_limit = values.limit }

	for _, id in ipairs(Reference.KINDS) do
		settings[id .. "_size"], settings[id .. "_color"] = values.size, values.color
	end

	return settings
end

-- The settings as the options page has them at their defaults.
local function page_defaults(t)
	local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
	local data = Settings.load(t.Env)
	local defaults = {}

	for _, entry in ipairs(Settings.describe(data)) do
		defaults[entry.id] = entry.default
	end

	return defaults
end

-- A random fight of six enemies, each frame's calls through `see(frame, draws)`: hits of every kind, reports and labels,
-- slots with and without the label's row, other screens, intensities and alphas, and frames of other lengths.
local function default_fight(screen, seed, frames, see)
	local random = new_random(seed)
	local _, Layout = screen.template.get_status()
	local places = Layout.overhead_grid(120, 6)

	for i = 1, 6 do
		local label = i % 2 == 0

		screen:enemy((i - 3) * 1.5, 1 + i * 0.3, { bar_on = i % 3 ~= 0, dps_text = i % 3 == 0 and i .. "00 DPS",
			label = label and "Flak Armour", g_row = label, g_n = 2, grid = { edge = i == 2 and 1, ni = 2, nt = 1, gl = 1, slots = {
				{ x = places.x[1], y = (label and places.y_label or places.y)[1], mat = ICON, ia = 255, ir = 255, ig = 0, ib = 0, txt = "8",
					fs = 14, cen = false, wx = false, ta = 255, tr = 255, tg = 255, tb = 0, warn = false },
				{ x = places.x[9], y = (label and places.y_label or places.y)[9], mat = ICON, ia = 255, ir = 255, ig = 9, ib = 9, txt = false,
					fs = 14, cen = false, wx = false, ta = 255, tr = 255, tg = 255, tb = 0, warn = false },
			} } })
	end

	for f = 1, frames do
		for _, enemy in ipairs(screen.enemies) do
			if random(12) == 1 then
				screen.Numbers.add(screen.pool, enemy.rec, random(260), screen.time, random(3) == 1, random(4) == 1, 900)
			end

			if random(20) == 1 then
				enemy.rec.alpha = random(2) == 1 and 1 or random()
			end
		end

		local s = SCREENS[random(3) == 1 and random(#SCREENS) or 5]

		see(f, screen:draw(1 / (29 + random(120)), { RS = s.RS, P = s.P, I = random(5) == 1 and 0.8 or 1, alpha = random(9) == 1 and 0.6 or 1,
			grid = true, no_text = random(40) == 1 }))
	end
end

-- One line for each call, every number of it in full.
local function written(draws)
	local lines = {}

	for i, d in ipairs(draws) do
		-- support/runtime_world.lua keeps no size of a text's box.
		local p, s, c = d.pos, d.size or { 0, 0, 0 }, d.color

		lines[i] = string.format("%s %s %.17g|%.17g %.17g %.17g|%.17g %.17g %.17g|%.17g %.17g %.17g %.17g", d.kind,
			tostring(d.text or d.material), d.font_size or 0, p[1], p[2], p[3], s[1], s[2], s[3], c[1], c[2], c[3], c[4])
	end

	return table.concat(lines, "\n")
end

test("at the defaults, unset or broken, every call of a fight is bit for bit the one of a draw that never got a setting", function(t)
	local FRAMES = 500
	local today, below, n_texts, lower = {}, {}, 0, 0
	local bare = new_screen(t)

	default_fight(bare, 11, FRAMES, function(f, draws)
		today[f] = written(draws)
		n_texts = n_texts + #bare:texts()
	end)
	t.ok(n_texts > 4000, n_texts .. " texts")

	-- With the post-kill display a report makes room for the numbers above it. At a HUD scale of 100 % that is today's
	-- place, at a smaller one it is lower.
	bare = new_screen(t)
	bare.st.texts.report_below = true
	default_fight(bare, 11, FRAMES, function(f, draws)
		below[f] = written(draws)

		if below[f] ~= today[f] then
			lower = lower + 1
			t.ok(bare.st.P < bare.st.resolution.scale, "frame " .. f .. ": the report moved at a HUD scale of 100 %")
		end
	end)
	t.ok(lower > 50, lower .. " frames with a lower report")

	local cases = { { "unset", {} }, { "the page's defaults", page_defaults(t) } }

	for i, values in ipairs(BROKEN) do
		cases[#cases + 1] = { "broken " .. i, broken_settings(bare.reference, values) }
	end

	for _, case in ipairs(cases) do
		for _, post_kill in ipairs({ 0, 2 }) do
			local screen = new_screen(t)

			screen:set(merged(case[2], { post_kill_display_duration = post_kill, show_damage_numbers = true, show_dps = true,
				show_armour_type = true }))
			t.eq(screen.cfg.show_numbers and screen.cfg.show_dps and screen.cfg.show_label, true, case[1])
			default_fight(screen, 11, FRAMES, function(f, draws)
				local now = written(draws)

				local want = (post_kill > 0 and below or today)[f]

				if now ~= want then
					t.fail(case[1] .. ", frame " .. f .. ":\n" .. now .. "\ninstead of\n" .. want)
				end
			end)
		end
	end

	-- And after other settings, back at the defaults: nothing of them stays.
	local screen = new_screen(t)

	screen:set(random_settings(screen.reference, new_random(3)))
	screen:draw(0.01, { RS = 2, P = 1 })
	screen:set({})
	default_fight(screen, 11, FRAMES, function(f, draws)
		t.eq(written(draws), below[f], "back at the defaults, frame " .. f)
	end)
end)

-- ---------------------------------------------------------------------------
-- Sizes
-- ---------------------------------------------------------------------------

-- An enemy with everything: five numbers of the three kinds below and above 100, the newest of the kind `newest`, a
-- report and a label.
local function busy_enemy(screen, newest, x, z)
	local enemy = screen:enemy(x or 0, z or 2, { dps_text = "315 DPS", label = "Flak Armour" })

	for i = 1, 4 do
		screen:hit(enemy, i % 2 == 0 and 40 + i or 140 + i, i == 2 or i == 3, i == 1 or i == 4)
		screen:step(0.25)
	end

	screen:hit(enemy, 99, newest == 2, newest == 3)

	return enemy
end

test("every size from 50 to 200 % of each kind alone: fonts, enlargements, steps, the report's and the label's place, the box, at every resolution and HUD scale",
	function(t)
	local compared = 0

	for kind = 1, 5 do
		for newest = 1, 3 do
			local screen = new_screen(t)

			screen:set({})
			busy_enemy(screen, newest)

			for size = 50, 200 do
				local id = screen.reference.KINDS[kind]

				-- A frame of no length: the numbers stay as they are.
				screen:set({ [id .. "_size"] = size, damage_number_animation = ({ "full", "small", "off" })[size % 3 + 1] })

				-- Every whole percent on one screen, and every step of the slider on all.
				if size % 5 == 0 then
					for _, s in ipairs(SCREENS) do
						compared = compared + screen:compare(0, s, id .. " " .. size .. " %")
					end
				else
					compared = compared + screen:compare(0, SCREENS[size % #SCREENS + 1], id .. " " .. size .. " %")
				end
			end
		end
	end

	t.ok(compared > 50000, compared .. " texts")
end)

test("the five sizes mixed, with and without damage numbers above the report", function(t)
	local screen = new_screen(t)
	local random = new_random(77)
	local compared = 0

	screen:set({})
	busy_enemy(screen, 1, -2, 2)
	busy_enemy(screen, 2, 0, 3)
	busy_enemy(screen, 3, 2, 1)

	for i = 1, 3000 do
		local settings = random_settings(screen.reference, random)

		settings.damage_number_limit = nil
		settings.post_kill_display_duration = random(2) * 2 - 2
		screen:set(settings)
		compared = compared + screen:compare(0, SCREENS[random(#SCREENS)], "settings " .. i)
	end

	t.ok(compared > 60000, compared .. " texts")
end)

test("the sizes in numbers: 1080p and 4K at a HUD scale of 100 %, and 1080p at 50 %", function(t)
	local screen = new_screen(t)

	screen:set({})

	local enemy = screen:enemy(0, 2, { dps_text = "315 DPS", label = "Flak Armour" })

	screen:hit(enemy, 12, false, false)
	screen:draw(0.5)
	screen:hit(enemy, 150, false, false)
	screen:draw(0.5)
	screen:hit(enemy, 30, false, true)
	screen:draw(0.25)

	-- Each case: the settings, RS, P, then the font size and place (units from the bar's left end and its middle) of the
	-- critical 30, the 150, the 12, the report and the label, and the box's width in pixels.
	local CASES = {
		{ {}, 1, 1, { 25.5, 1, 6 }, { 14.4, 39, 6 }, { 17, 77, 6 }, { 14.4, 1, 30 }, { 14.4, 1, -28 }, 600 },
		{ { damage_number_critical_size = 200 }, 1, 1, { 51, 1, 6 }, { 14.4, 77, 6 }, { 17, 115, 6 }, { 14.4, 1, 54 },
			{ 14.4, 1, -28 }, 1200 },
		{ { damage_number_critical_size = 50 }, 1, 1, { 12.75, 1, 6 }, { 14.4, 20, 6 }, { 17, 58, 6 }, { 14.4, 1, 25.2 },
			{ 14.4, 1, -28 }, 600 },
		{ { damage_number_normal_size = 50 }, 1, 1, { 25.5, 1, 6 }, { 7.2, 39, 6 }, { 8.5, 77, 6 }, { 14.4, 1, 30 },
			{ 14.4, 1, -28 }, 600 },
		{ { damage_number_normal_size = 50, damage_number_weakspot_size = 50 }, 1, 1, { 25.5, 1, 6 }, { 7.2, 39, 6 },
			{ 8.5, 58, 6 }, { 14.4, 1, 30 }, { 14.4, 1, -28 }, 600 },
		{ { damage_number_weakspot_size = 150 }, 1, 1, { 25.5, 1, 6 }, { 14.4, 39, 6 }, { 17, 96, 6 }, { 14.4, 1, 34.8 },
			{ 14.4, 1, -28 }, 900 },
		{ { dps_report_size = 200, info_label_size = 200 }, 1, 1, { 25.5, 1, 6 }, { 14.4, 39, 6 }, { 17, 77, 6 }, { 28.8, 1, 30 },
			{ 28.8, 1, -41.5 }, 1200 },
		{ { info_label_size = 50 }, 1, 1, { 25.5, 1, 6 }, { 14.4, 39, 6 }, { 17, 77, 6 }, { 14.4, 1, 30 }, { 7.2, 1, -21.25 },
			600 },
		{ { info_label_size = 200, damage_number_critical_size = 200 }, 2, 2, { 102, 1, 6 }, { 28.8, 77, 6 }, { 34, 115, 6 },
			{ 28.8, 1, 54 }, { 57.6, 1, -41.5 }, 2400 },
		-- At half the HUD scale the letters are twice as large against the places, so they need twice as many units.
		{ {}, 1, 0.5, { 25.5, 1, 6 }, { 14.4, 77, 6 }, { 17, 153, 6 }, { 14.4, 1, 54 }, { 14.4, 1, -41.5 }, 300 },
		{ { info_label_size = 200, damage_number_critical_size = 200 }, 1, 0.5, { 51, 1, 6 }, { 14.4, 153, 6 },
			{ 17, 229, 6 }, { 14.4, 1, 102 }, { 28.8, 1, -68.5 }, 600 },
		{ { info_label_size = 50, damage_number_critical_size = 50 }, 1, 0.5, { 12.75, 1, 6 }, { 14.4, 39, 6 }, { 17, 115, 6 },
			{ 14.4, 1, 44.4 }, { 7.2, 1, -28 }, 300 },
		-- Sizes as small as the HUD scale: the first case at half its size.
		{ { damage_number_normal_size = 50, damage_number_weakspot_size = 50, damage_number_critical_size = 50,
			dps_report_size = 50, info_label_size = 50 }, 1, 0.5, { 12.75, 1, 6 }, { 7.2, 39, 6 }, { 8.5, 77, 6 }, { 7.2, 1, 30 },
			{ 7.2, 1, -28 }, 300 },
	}

	for i, case in ipairs(CASES) do
		local RS, P = case[2], case[3]

		screen:set(case[1])
		screen:draw(0, { RS = RS, P = P })

		local texts = screen:texts()

		t.eq(#texts, 5)

		for k = 1, 5 do
			local want, d = case[3 + k], texts[k]
			local where = "case " .. i .. ", text " .. k

			t.near(d.font_size, want[1], 1e-9, where .. ": font")
			t.near((d.pos[1] - 960) / P + 60, want[2], 1e-9, where .. ": x")
			t.near((d.pos[2] - 540) / P, want[3], 1e-9, where .. ": y")
			t.near(d.size[1], case[9], 1e-9, where .. ": box")
		end
	end
end)

test("the report stands as far below the numbers as they can be large, and at today's place while none can stand above it", function(t)
	local screen = new_screen(t)
	local enemy = screen:enemy(0, 2, { dps_text = "9 DPS" })
	local LARGE = { damage_number_normal_size = 200, damage_number_weakspot_size = 60, damage_number_critical_size = 120 }

	local function report_at(settings)
		screen:set(merged(LARGE, settings))
		screen:draw(0)
		t.eq(#screen:texts(), 1)

		return screen:texts()[1].pos[2] - 540 - 6
	end

	t.eq(enemy.rec.n_num, 0)
	t.near(report_at({}), 24 * 1.6, 1e-9, "a normal number is 1.2 times its size at most, a critical one 1.5 times")
	t.near(report_at({ damage_number_critical_size = 170 }), 24 * 1.7, 1e-9)
	t.near(report_at({ damage_number_normal_size = 60, damage_number_weakspot_size = 200 }), 24 * 1.6, 1e-9, "weakspot hits too")
	t.near(report_at({ damage_number_normal_size = 50, damage_number_critical_size = 50 }), 24 * 0.5, 1e-9)
	t.eq(report_at({ post_kill_display_duration = 0 }), 24, "without the post-kill display the numbers go with the enemy")
	t.eq(report_at({ show_damage_numbers = false }), 24, "without damage numbers")

	local gone = {}

	for k = 1, 3 do
		gone[screen.reference.KINDS[k] .. "_color"] = { 0, 255, 255, 255 }
	end

	t.eq(report_at(gone), 24, "with all three kinds at opacity 0")
end)

-- ---------------------------------------------------------------------------
-- The indicator rows
-- ---------------------------------------------------------------------------

-- An enemy with a label and slots in both rows, all kinds of them: with a dark edge, a wide text, a centred one.
local function slot_enemy(screen, row, x)
	local _, Layout = screen.template.get_status()
	local places = Layout.overhead_grid(120, 6)
	local ys = row and places.y_label or places.y
	local slots = {}

	for i, spec in ipairs({ { 1, "8" }, { 2, "35%", true }, { 3, "~88", false, true }, { 9, "12" }, { 10, false } }) do
		local slot = spec[1]

		slots[i] = { x = places.x[slot], y = ys[slot], mat = ICON, ia = 255, ir = 255, ig = 255, ib = 255, txt = spec[2], fs = 14,
			cen = spec[3] == true, wx = spec[4] and places.x[slot] - 2 or false, ta = 255, tr = 255, tg = 255, tb = 0, warn = false }
	end

	return screen:enemy(x, 3, { label = row and "Flak Armour", g_row = row, g_n = 5,
		grid = { slots = slots, edge = 1, ni = 5, nt = 4, gl = 8 } })
end

test("the indicator rows above the info label go up and down with it, icons, numbers, dark edges and shadows, and no other row", function(t)
	local screen = new_screen(t)
	local _, Layout = screen.template.get_status()

	screen.st.soft_shadow_material = function()
		return SOFT
	end
	slot_enemy(screen, true, -2)
	slot_enemy(screen, false, 2)

	-- The slots' calls: every bitmap, and the texts that are strings but the label.
	local function slots_of(draws)
		local out = {}

		for _, d in ipairs(draws) do
			if d.kind == "bitmap" or d.kind == "text" and d.text ~= "Flak Armour" then
				out[#out + 1] = d
			end
		end

		return out
	end

	for _, outline in ipairs({ 0, 1, 2 }) do
		Layout.OUTLINE = outline

		for _, s in ipairs(SCREENS) do
			local o = { RS = s.RS, P = s.P, grid = true }

			screen:set({})

			local today = slots_of(screen:draw(0, o))
			-- At a smaller HUD scale the rows are higher at the label's default size already.
			local rise_today = screen.reference.places({}, s.P, s.RS).rise

			t.eq(#today, 2 * (5 + 4 + 4 + ({ 0, 4, 16 })[outline + 1]), "slot calls with Outlined numbers " .. outline)

			for size = 50, 200, 5 do
				-- The other sizes move no row.
				screen:set({ info_label_size = size, damage_number_critical_size = 250 - size, dps_report_size = 250 - size })

				local now = slots_of(screen:draw(0, o))
				local rise = screen.reference.places(screen.settings, s.P, s.RS).rise - rise_today

				t.eq(#now, #today)

				for i = 1, #now do
					local a, b = today[i], now[i]
					local up = i <= #now / 2 and rise or 0

					if size == 100 or up == 0 then
						t.same(b.pos, a.pos, "a slot that must not move")
					else
						t.near(b.pos[2], a.pos[2] - up, 1e-7, size .. " %: slot call " .. i)
						t.eq(b.pos[1], a.pos[1])
						t.eq(b.pos[3], a.pos[3])
					end

					t.same({ b.size, b.color, b.font_size, b.text }, { a.size, a.color, a.font_size, a.text })
				end
			end
		end
	end

	-- A frame without texts (every text off): the rows are where the cache has them, whatever the last frame's label.
	Layout.OUTLINE = 0
	screen:set({ info_label_size = 200 })
	screen:draw(0, { grid = true })

	local raised = slots_of(screen.e.draws)

	screen:draw(0, { grid = true, no_text = true })

	local plain = slots_of(screen.e.draws)

	t.near(plain[1].pos[2] - raised[1].pos[2], 13.5, 1e-9)
	screen:set({})
	screen:draw(0, { grid = true })
	t.same(plain[1].pos, slots_of(screen.e.draws)[1].pos)
end)

-- ---------------------------------------------------------------------------
-- What the design promises, with the letters as measured in the game
-- ---------------------------------------------------------------------------

test("the info label's foot stays above the bar where it is, and the rows never touch its capitals", function(t)
	local screen = new_screen(t)
	local TOP, FOOT = screen.reference.CAPS_TOP, screen.reference.FOOT

	slot_enemy(screen, true, 0)

	for _, s in ipairs(SCREENS) do
		-- In units of a HUD scale of 100 %: pixels by the resolution scale.
		local function measure(size)
			screen:set({ info_label_size = size })
			screen:draw(0, { RS = s.RS, P = s.P, grid = true })

			local label, slots_end

			for _, d in ipairs(screen.e.draws) do
				if d.text == "Flak Armour" then
					label = d
				elseif d.kind == "bitmap" then
					-- The dark edge's copies too.
					slots_end = math.max(slots_end or -1e9, d.pos[2] + d.size[2])
				end
			end

			local Y = 540 + 96

			return (label.pos[2] + TOP * label.font_size - Y) / s.RS, (label.pos[2] + FOOT * label.font_size - Y) / s.RS,
				(slots_end - Y) / s.RS
		end

		local _, foot_today = measure(100)

		for size = 50, 200, 5 do
			local top, foot, slots_end = measure(size)
			local where = size .. " % at 1080p x " .. s.RS .. ", HUD " .. s.hud

			t.ok(slots_end < top - 0.2, where .. ": the slots end at " .. slots_end .. ", the capitals begin at " .. top)

			t.near(foot, foot_today, 0.2, where .. ": the label's foot")
			-- The bar's upper edge is 3 units above its middle; the gap shrinks with the HUD only.
			t.near(-3 * s.hud - foot, 11.4 * s.hud, 0.2, where .. ": the label's distance to the bar")
		end
	end
end)

test("a number that merged hits turn from normal to weakspot and back moves no other number, whatever the two sizes", function(t)
	local screen = new_screen(t)
	local random = new_random(5)

	for round = 1, 60 do
		local settings = random_settings(screen.reference, random)
		local s = SCREENS[random(#SCREENS)]
		local places = {}

		settings.damage_number_limit = nil
		screen.enemies, screen.recs = {}, {}
		screen:set(settings)

		local enemy = screen:enemy(0, 2)

		for i = 1, 3 do
			screen:hit(enemy, 100 * i, i == 2, i == 1)
			screen:compare(0.25, s, "before")
		end

		-- The newest number of the row takes hits of both kinds.
		screen:hit(enemy, 10, round % 2 == 0, false)
		screen:compare(0.01, s, "a new number")

		for i, d in ipairs(screen:texts()) do
			places[i] = { d.pos[1], d.pos[2] }
		end

		for i = 1, 6 do
			screen:hit(enemy, 10, i % 2 == 0, false)
			screen:compare(0.05, s, "merged")

			local texts = screen:texts()

			t.eq(#texts, 4, "merged, no new number")

			for k, d in ipairs(texts) do
				t.eq(d.pos[1], places[k][1], "round " .. round .. ", hit " .. i .. ", number " .. k)
				t.eq(d.pos[2], places[k][2])
			end
		end
	end
end)

test("nothing runs into its neighbour or into the report more than at 100 %: settled numbers up to 999 stand free at every HUD scale, whatever the sizes",
	function(t)
	local Reference = reference(t)
	local TOP, FOOT, DIGIT = Reference.CAPS_TOP, Reference.FOOT, Reference.DIGIT
	local SIZES = { 50, 80, 100, 145, 200 }
	local screen = new_screen(t)
	local checked = 0

	-- The largest overlaps at a HUD scale of 100 %, a critical number's, in pixels by the resolution scale: over its
	-- neighbour and into the report. `grown`: how far its animation is.
	local function today(digits, grown, s)
		local font = ((digits > 2 and 14.4 or 17) * s.RS + 30 * (1 - grown / 0.2)) * 1.5

		return digits * DIGIT * font / s.RS - 38, FOOT * font / s.RS - 24 - TOP * 14.4
	end

	-- The same in the frame the screen draws: over the neighbour by the size of the number that runs over it.
	local function overlaps(kinds, digits, s)
		local texts, sizes = screen:texts(), Reference.read(screen.settings, s.RS).sizes
		local report = texts[#texts]
		local side, down = -1e9, -1e9

		for i = 1, #kinds do
			local d = texts[i]

			if i < #kinds then
				side = math.max(side, (d.pos[1] + DIGIT * digits * d.font_size - texts[i + 1].pos[1]) / s.RS / sizes[kinds[i]])
			end

			down = math.max(down, (d.pos[2] + FOOT * d.font_size - report.pos[2] - TOP * report.font_size) / s.RS)
		end

		return side, down
	end

	for _, kinds in ipairs({ { 1, 1, 1 }, { 3, 1, 2 }, { 1, 3, 2 }, { 3, 3, 3 }, { 2, 1, 3 } }) do
		for digits = 2, 4 do
			screen.enemies, screen.recs = {}, {}
			screen:set({})

			local enemy = screen:enemy(0, 2, { dps_text = "315 DPS" })

			-- The older numbers settled.
			for i = #kinds, 1, -1 do
				screen:hit(enemy, 10 ^ digits - 1, kinds[i] == 2, kinds[i] == 3)
				screen:step(0.25)
				screen:step(0)
			end

			t.eq(enemy.rec.n_num, #kinds)

			for case = 1, 3 * #SIZES * #SIZES do
				local i, j, report = case % #SIZES + 1, math.floor(case / #SIZES) % #SIZES + 1, case % 3 * 75 + 50

				-- As the page can have it: a report of 50, 125 and 200 %.
				screen:set({ damage_number_normal_size = SIZES[i], damage_number_weakspot_size = SIZES[#SIZES + 1 - i],
					damage_number_critical_size = SIZES[j], dps_report_size = report,
					damage_number_animation = ({ "full", "small", "off" })[case % 4 + 1] })

				for k, s in ipairs(SCREENS) do
					-- The newest number at the start of its animation, in the middle of it, or settled.
					local grown = (case + k) % 3 / 10

					enemy.rec.num_head.etime, enemy.rec.num_head.expanding = grown, true
					screen:draw(0, s)

					local side, down = overlaps(kinds, digits, s)
					local side_today, down_today = today(digits, grown, s)
					-- A smaller report's letters begin nearer to its place.
					local letters = report < 100 and TOP * 14.4 * (1 - report / 100) or 0

					checked = checked + 1

					if side > math.max(side_today, 0) + 0.01 or down > math.max(down_today + letters, 0) + 0.1 or
						grown == 0.2 and (down >= 0 or digits < 4 and side >= 0) then
						t.fail(string.format("%d digits, kinds %s, grown %g, sizes %d %d %d, report %d, 1080p x %g, HUD %g: %.2f sideways, " ..
							"today %.2f; %.2f into the report, today %.2f", digits, table.concat(kinds, " "), grown, SIZES[i],
							SIZES[#SIZES + 1 - i], SIZES[j], report, s.RS, s.hud, side, side_today, down, down_today))
					end
				end
			end
		end
	end

	t.ok(checked > 15000, checked .. " rows")
end)

-- ---------------------------------------------------------------------------
-- The animation
-- ---------------------------------------------------------------------------

test("a new number's animation frame by frame: full, small and off, for every kind and size, new and merged, until the number is gone", function(t)
	local compared = 0

	for _, animation in ipairs({ "full", "small", "off" }) do
		for kind = 1, 3 do
			for i, size in ipairs({ 50, 100, 170 }) do
				local screen = new_screen(t)
				local s = SCREENS[(kind * 5 + i * 3) % #SCREENS + 1]

				screen:set({ damage_number_animation = animation, [screen.reference.KINDS[kind] .. "_size"] = size })

				local enemy = screen:enemy(0, 2)

				screen:hit(enemy, 87, kind == 2, kind == 3)

				-- 3.2 s at 60 frames a second; two more hits go into it in its first 0.2 s, or become numbers of their own.
				for f = 1, 192 do
					if f == 4 or f == 10 then
						screen:hit(enemy, 20, kind == 2, kind == 3)
					end

					compared = compared + screen:compare(1 / 60, s, animation .. ", kind " .. kind .. ", " .. size .. " %, frame " .. f)
				end

				t.ok(enemy.rec.n_num <= (kind == 3 and 2 or 0), "gone after 3 s")
			end
		end
	end

	t.ok(compared > 5000, compared .. " texts")
end)

test("the animation in numbers: 30 px whatever the resolution, 10 px at 1080p that follow it, or none; the newest stays larger and the end is today's",
	function(t)
	-- { animation, resolution scale, kind, size, what the first frame adds to the font, the settled font }
	local CASES = {
		{ "full", 1, 1, 100, 30, 17 }, { "full", 2, 1, 100, 30, 34 }, { "full", 1, 3, 100, 30, 17 }, { "full", 1, 2, 50, 15, 8.5 },
		{ "full", 1, 3, 200, 30, 34 }, { "small", 1, 1, 100, 10, 17 }, { "small", 2, 1, 100, 20, 34 },
		{ "small", 4 / 3, 3, 100, 40 / 3, 17 * 4 / 3 }, { "small", 1, 1, 60, 6, 10.2 }, { "small", 2, 2, 200, 20, 68 },
		{ "off", 1, 1, 100, 0, 17 }, { "off", 2, 3, 150, 0, 51 },
	}

	for i, case in ipairs(CASES) do
		local animation, RS, kind, size, bonus, font = unpack(case)
		local screen = new_screen(t)
		local newest = kind == 3 and 1.5 or 1.2

		screen:set({ damage_number_animation = animation, [screen.reference.KINDS[kind] .. "_size"] = size })

		local enemy = screen:enemy(0, 2)

		screen:hit(enemy, 50, kind == 2, kind == 3)

		for f = 0, 180 do
			screen:draw(1 / 60, { RS = RS, P = RS })

			local texts = screen:texts()

			if #texts == 0 then
				t.ok(f >= 180, "case " .. i .. ": gone at frame " .. f)

				break
			end

			local grown, want = f / 60, font

			if grown < 0.2 - 1e-9 then
				want = font + bonus * (1 - grown / 0.2)
			elseif kind ~= 3 and grown + 1 / 60 > 2 then
				-- The last second.
				want = font * (3 - grown - 1 / 60)
			end

			t.near(texts[1].font_size, want * newest, 1e-6, "case " .. i .. ", frame " .. f)
			t.near(texts[1].color[1], 255 * (grown < 1.9 and 1 or want / font), 1e-6, "case " .. i .. ", frame " .. f .. ": alpha")
		end
	end
end)

-- ---------------------------------------------------------------------------
-- Colours
-- ---------------------------------------------------------------------------

test("a long fight with settings that change in the middle of it, at every resolution and HUD scale: every text is the reference's", function(t)
	local compared, limited, hidden, faded = 0, 0, 0, 0

	for seed = 1, 6 do
		local screen = new_screen(t)
		local random = new_random(seed * 1000 + 7)

		screen:set({})

		for i = 1, 5 do
			screen:enemy((i - 3) * 1.5, 1 + i * 0.3, { dps_text = i % 2 == 0 and i .. "0 DPS", label = i % 3 ~= 0 and "Flak Armour" })
		end

		local s, I, alpha = SCREENS[5], 1, 1

		for f = 1, 1500 do
			if random(25) == 1 then
				local settings = random_settings(screen.reference, random, true)

				settings.post_kill_display_duration = random(3) - 1
				settings.show_damage_numbers = true
				screen:set(settings)

				-- The runtime clears the numbers of an enemy that may show none.
				if not screen.cfg.show_numbers then
					for _, enemy in ipairs(screen.enemies) do
						screen.Numbers.clear(screen.pool, enemy.rec)
						enemy.numbers.list = {}
					end
				end
			end

			if random(60) == 1 then
				s, I, alpha = SCREENS[random(#SCREENS)], random(3) == 1 and 0.7 or 1, random(4) == 1 and 0.5 or 1
			end

			for _, enemy in ipairs(screen.enemies) do
				if random(9) == 1 then
					screen:hit(enemy, random(300), random(3) == 1, random(4) == 1, 1200)
				end

				if random(30) == 1 then
					enemy.rec.alpha = random(2) == 1 and 1 or 0.05 + 0.9 * random()
				end

				limited = limited + (enemy.rec.n_num == tonumber(screen.settings.damage_number_limit) and 1 or 0)
				faded = faded + (enemy.rec.alpha < 1 and enemy.rec.n_num or 0)
			end

			for k = 1, 3 do
				local c = screen.settings[screen.reference.KINDS[k] .. "_color"]

				hidden = hidden + (c and c[1] == 0 and 1 or 0)
			end

			compared = compared + screen:compare(1 / (30 + random(114)), { RS = s.RS, P = s.P, I = I, alpha = alpha },
				"seed " .. seed .. ", frame " .. f)
		end

		t.eq(screen.pool.n_free + screen.pool.n_live, screen.pool.n_created)
	end

	t.ok(compared > 60000 and limited > 2000 and hidden > 500 and faded > 10000, string.format("%d texts, %d full rows, %d hidden, %d faded",
		compared, limited, hidden, faded))
end)

test("each kind has its own colour and opacity, which its fade at the end lowers for it and every older one, but whose opacity goes to no other number",
	function(t)
	local screen = new_screen(t)
	local NORMAL, WEAK, CRIT = { 200, 10, 20, 30 }, { 100, 40, 50, 60 }, { 50, 70, 80, 90 }

	screen:set({ damage_number_normal_color = NORMAL, damage_number_weakspot_color = WEAK, damage_number_critical_color = CRIT,
		dps_report_color = { 25, 1, 2, 3 }, info_label_color = { 75, 4, 5, 6 } })

	local enemy = screen:enemy(0, 2, { dps_text = "1 DPS", label = "Flak Armour" })

	screen:hit(enemy, 1, false, false)
	screen:step(0.3)
	screen:hit(enemy, 2, true, false)
	screen:step(0.3)
	screen:hit(enemy, 3, false, true)
	screen:step(0.3)
	screen:hit(enemy, 4, true, false)
	screen:step(0.3)
	screen:step(0)

	local function alphas(rec_alpha, o)
		enemy.rec.alpha = rec_alpha
		screen:draw(0, o)

		local out = {}

		for i, d in ipairs(screen:texts()) do
			out[i] = d.color[1]
		end

		return out
	end

	t.same(alphas(1), { 100, 50, 100, 200, 25, 75 }, "the newest first: weakspot, critical, weakspot, normal, then report and label")
	t.same({ screen:texts()[1].color, screen:texts()[2].color, screen:texts()[4].color, screen:texts()[5].color, screen:texts()[6].color },
		{ WEAK, CRIT, NORMAL, { 25, 1, 2, 3 }, { 75, 4, 5, 6 } })
	t.same(alphas(0.5), { 50, 25, 50, 100, 12.5, 37.5 }, "the healthbar's own alpha")
	t.same(alphas(0.5, { alpha = 0.5, I = 0.5 }), { 25, 12.5, 25, 50, 6.25, 18.75 }, "and the HUD's")
	t.same(screen:texts()[1].color, { 25, 20, 25, 30 }, "the intensity is the RGB's")

	-- The newest shrinks: at 2.75 s a quarter is left, of its own opacity and of each older one's.
	local number = enemy.rec.num_head

	number.time = 2.75
	enemy.rec.alpha = 1
	screen:draw(0)

	local texts = screen:texts()

	for i, want in ipairs({ 25, 12.5, 25, 50, 25, 75 }) do
		t.near(texts[i].color[1], want, 1e-9, "text " .. i)
	end
end)

test("one colour a frame for each kind at the healthbar's full strength, of all healthbars together; another strength makes its own", function(t)
	local screen = new_screen(t)
	local counts = screen.e.counts

	screen:set({ damage_number_weakspot_color = { 90, 1, 2, 3 }, info_label_size = 70 })

	for i = 1, 4 do
		local enemy = screen:enemy(i - 2, 2, { dps_text = "1 DPS", label = "Flak Armour" })

		screen:hit(enemy, 5, false, false)
		screen:step(0.25)
		screen:hit(enemy, 6, true, false)
		screen:step(0.25)
		screen:hit(enemy, 7, false, true)
	end

	local function made(alpha)
		for _, rec in ipairs(screen.recs) do
			rec.alpha = alpha
		end

		counts["Color.create"], counts.Vector3 = 0, 0
		screen:draw(0)
		t.eq(#screen:texts(), 20)

		return counts["Color.create"], counts.Vector3
	end

	local colors, vectors = made(1)

	t.eq(colors, 5, "a colour for each kind")
	-- An anchor for each healthbar, a place for each text and one box.
	t.eq(vectors, 4 + 20 + 1)

	-- The same texts share a table, which no other kind has.
	local by_kind = {}

	for i, d in ipairs(screen:texts()) do
		by_kind[(i - 1) % 5 + 1] = by_kind[(i - 1) % 5 + 1] or d.color
		t.same(d.color, by_kind[(i - 1) % 5 + 1])
	end

	t.eq((made(0.5)), 20, "at half the strength each text its own")

	-- What the settings make of a kind is worked out when a setting, the screen or the intensity changed, not in every
	-- frame: until then the sizes are not read again.
	local texts = screen.st.texts
	local sizes = texts.sizes
	local reads = 0

	texts.sizes = setmetatable({}, { __index = function(_, k)
		reads = reads + 1

		return sizes[k]
	end })
	made(1)
	made(0.5)
	t.eq(reads, 0, "sizes read in a frame like the last one")

	for i, o in ipairs({ { P = 0.5 }, { RS = 2, P = 0.5 }, { RS = 2, P = 0.5, I = 0.7 } }) do
		reads = 0
		screen:draw(0, o)
		t.ok(reads > 0, "change " .. i)
		reads = 0
		screen:draw(0, o)
		t.eq(reads, 0, "after change " .. i)
	end

	texts.sizes = sizes

	-- The next frame has colours of its own: a setting changed in between shows at once.
	screen:set({ damage_number_weakspot_color = { 90, 200, 2, 3 } })
	t.eq((made(1)), 5)
	t.same(screen:texts()[2].color, { 90, 200, 2, 3 })
end)

-- ---------------------------------------------------------------------------
-- The limit
-- ---------------------------------------------------------------------------

-- An enemy's numbers, newest first.
local function values_of(rec)
	local out = {}
	local number = rec.num_head

	while number do
		out[#out + 1] = number.value
		number = number.next
	end

	return out
end

test("the limit, 1 to 10 and all: the newest numbers stay and the oldest goes, merged hits add none, and a lower one holds from the next number on",
	function(t)
	for _, limit in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, "all" }) do
		local screen = new_screen(t)
		local most = limit == "all" and 15 or limit

		screen:set({ damage_number_limit = limit })

		local enemy, other = screen:enemy(0, 2), screen:enemy(1, 2)
		local want = {}

		-- 13 numbers in 2.8 s, before the first one runs out.
		for i = 1, 13 do
			-- Many DoTs: a number every 0.21 s, of any kind; one in between goes into it, unless it was critical.
			local critical = i % 5 == 0

			screen:hit(enemy, i, i % 3 == 0, critical)
			screen:hit(other, 7, false, i % 4 == 0)
			table.insert(want, 1, i)
			want[most + 1] = nil
			t.same(values_of(enemy.rec), want, "limit " .. limit .. ", number " .. i)
			screen:compare(0.01, {}, "limit " .. limit)

			if not critical then
				screen:hit(enemy, 100, false, false)
				want[1] = want[1] + 100
				t.same(values_of(enemy.rec), want, "limit " .. limit .. ", a hit into number " .. i)
			end

			screen:compare(0.2001, {}, "limit " .. limit)
		end

	end

	-- Lowered in the middle: the numbers stay until the next new one, which a merged hit is not.
	local screen = new_screen(t)

	screen:set({})

	local enemy = screen:enemy(0, 2)

	for i = 1, 8 do
		screen:hit(enemy, i, false, false)
		screen:compare(0.21, {}, "all")
	end

	screen:hit(enemy, 9, false, false)
	screen:set({ damage_number_limit = 3 })
	screen:compare(0.1, {}, "lowered")
	t.eq(enemy.rec.n_num, 9)
	screen:hit(enemy, 1, false, false)
	t.same(values_of(enemy.rec), { 10, 8, 7, 6, 5, 4, 3, 2, 1 }, "a hit into the newest")
	screen:compare(0.21, {}, "merged")
	screen:hit(enemy, 11, false, false)
	t.same(values_of(enemy.rec), { 11, 10, 8 }, "the next number")
	screen:compare(0.21, {}, "lowered, one more")
	t.eq(screen.pool.n_live, 3)
	t.eq(screen.pool.n_free + screen.pool.n_live, screen.pool.n_created)

	-- Raised again.
	screen:set({ damage_number_limit = 5 })

	for i = 12, 16 do
		screen:hit(enemy, i, false, true)
		screen:compare(0.02, {}, "raised")
	end

	t.same(values_of(enemy.rec), { 16, 15, 14, 13, 12 })
end)

test("hits of every kind on many enemies with every limit and hidden kinds: the lists are the reference's, no number is lost or in two lists", function(t)
	local screen = new_screen(t)
	local random = new_random(99)
	local full = 0

	screen:set({})

	for i = 1, 8 do
		screen:enemy((i - 4) * 1.2, 2)
	end

	for i = 1, 20000 do
		if random(400) == 1 then
			screen:set(random_settings(screen.reference, random, true))

			-- With every kind hidden the runtime clears the lists.
			if not screen.cfg.show_numbers then
				for _, enemy in ipairs(screen.enemies) do
					screen.Numbers.clear(screen.pool, enemy.rec)
					enemy.numbers.list = {}
				end
			end
		end

		local enemy = screen.enemies[random(8)]
		local before = enemy.rec.n_num

		screen:hit(enemy, random(400), random(3) == 1, random(5) == 1, 1000)
		full = full + (before == enemy.rec.n_num and before == tonumber(screen.settings.damage_number_limit) and 1 or 0)

		local list, number = enemy.numbers.list, enemy.rec.num_head

		for k = #list, 1, -1 do
			if not number or number.value ~= list[k].value or number.start_t ~= list[k].start or number.crit ~= (list[k].kind == 3) then
				t.fail("hit " .. i .. ": number " .. k .. " of " .. #list)
			end

			number = number.next
		end

		t.eq(number, false, "hit " .. i .. ": more numbers than the reference has")
		screen.time = screen.time + random() * 0.12

		if random(30) == 1 then
			screen:compare(1 / 60, {}, "hit " .. i)
		end
	end

	-- Every number is in one list or free.
	local seen, live, free = {}, 0, 0

	for _, enemy in ipairs(screen.enemies) do
		local number = enemy.rec.num_head

		while number do
			t.ok(not seen[number])
			seen[number], live, number = true, live + 1, number.next
		end
	end

	local number = screen.pool.head

	while number do
		t.ok(not seen[number])
		seen[number], free, number = true, free + 1, number.next
	end

	t.same({ screen.pool.n_live, screen.pool.n_free, screen.pool.n_created }, { live, free, live + free })
	t.ok(full > 1000, full .. " hits on a full row")
end)

test("a full row makes no number and no garbage: the oldest one's table is the next new one's", function(t)
	local screen = new_screen(t)

	screen:set({ damage_number_limit = 4, damage_number_normal_color = { 0, 1, 1, 1 } })

	local rec = screen:enemy(0, 2).rec
	local pool, add = screen.pool, screen.Numbers.add

	for i = 1, 6 do
		add(pool, rec, i, i, true, false, 1e9)
	end

	local created = pool.n_created

	collectgarbage("collect")
	collectgarbage("stop")

	local before = collectgarbage("count")

	for i = 7, 5000 do
		add(pool, rec, i, i, i % 3 ~= 0, i % 5 == 0, 1e9)
	end

	local after = collectgarbage("count")

	collectgarbage("restart")
	t.eq((after - before) * 1024, 0, "bytes")
	t.eq(rec.n_num, 4)
	t.same({ pool.n_created, pool.n_live, pool.n_free }, { created, 4, created - 4 })
end)

-- ---------------------------------------------------------------------------
-- The saved values
-- ---------------------------------------------------------------------------

test("saved values: sizes rounded and held in 50 to 200, colours in 0 to 255, a limit from 1 up, an unknown animation is full; nothing is written back",
	function(t)
	local screen = new_screen(t)
	local Reference = screen.reference

	local function read(settings)
		local saved = t.Env.deep_clone(settings)

		screen:set(settings)

		for k, v in pairs(saved) do
			t.same(screen.env.settings[k], v, k .. " as it was saved")
		end

		return screen.cfg.texts
	end

	local enemy = screen:enemy(0, 2, { dps_text = "1 DPS", label = "Flak Armour" })

	for _, case in ipairs({ { 50, 0.5 }, { 200, 2 }, { 100, 1 }, { 83, 0.83 }, { 99.5, 1 }, { 99.4, 0.99 }, { 49, 0.5 }, { 0, 0.5 },
		{ -70, 0.5 }, { 201, 2 }, { 9999, 2 }, { math.huge, 2 }, { -math.huge, 0.5 } }) do
		for k = 1, 5 do
			local texts = read({ [Reference.KINDS[k] .. "_size"] = case[1] })

			for i = 1, 5 do
				t.near(texts.sizes[i], i == k and case[2] or 1, 1e-12, Reference.KINDS[k] .. " " .. case[1] .. ", size " .. i)
			end
		end

		screen:draw(0)
		t.near(screen:texts()[2].font_size, 14.4 * case[2], 1e-12)
	end

	for _, case in ipairs({ { { 0.4, 127.5, 300, -5 }, { 0, 128, 255, 0 } }, { { 255.4, 254.6, 1, 0 }, { 255, 255, 1, 0 } },
		{ { 12, 34, 56, 78 }, { 12, 34, 56, 78 } }, { { 12, 34, 56, 78, 90 }, { 12, 34, 56, 78 } } }) do
		for k = 1, 5 do
			local texts = read({ [Reference.KINDS[k] .. "_color"] = case[1] })

			for i = 1, 5 do
				local color = texts.colors[i]

				-- The four channels; what a saved colour has beyond them is not looked at.
				t.same(color and { color[1], color[2], color[3], color[4] }, i == k and case[2] or false,
					Reference.KINDS[k] .. ", colour " .. i)
			end
		end
	end

	-- A size that is text is none, even if it reads like one.
	for k = 1, 5 do
		t.same(read({ [Reference.KINDS[k] .. "_size"] = "150" }).sizes, { 1, 1, 1, 1, 1 })
	end

	-- A broken colour after a good one is today's again, not the good one with a hole.
	read({ dps_report_color = { 10, 20, 30, 40 } })
	screen:draw(0)
	t.same(screen:texts()[1].color, { 10, 20, 30, 40 })
	read({ dps_report_color = { 9, 9, "9", 9 } })
	screen:draw(0)
	t.same(screen:texts()[1].color, { 255, 255, 255, 255 })
	-- Nor does a table that the reader keeps for the next read reach the draw of today's colour.
	read({ dps_report_color = { 1, 2, 3, 4 } })
	read({})
	screen:draw(0)
	t.same(screen:texts()[1].color, { 255, 255, 255, 255 })

	for _, case in ipairs({ { 1, 1 }, { 10, 10 }, { 7, 7 }, { 2.9, 2 }, { 1000, 1000 }, { 0.99, 15 }, { 0, 15 }, { -4, 15 }, { "all", 15 },
		{ "3", 15 } }) do
		read({ damage_number_limit = case[1] })
		screen.Numbers.clear(screen.pool, enemy.rec)

		for i = 1, 15 do
			screen.Numbers.add(screen.pool, enemy.rec, i, i, false, false, 1e9)
		end

		t.eq(enemy.rec.n_num, math.min(case[2], 15), "limit " .. tostring(case[1]))
	end
end)

-- ---------------------------------------------------------------------------
-- The whole element in the small game (support/runtime_world.lua)
-- ---------------------------------------------------------------------------

local FLAK = { loc_weapon_stats_display_armored = "Flak Armour" }
-- An enemy with a weak spot, and an armour type its label names.
local BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = { head = "headshot" },
	armor_type = "armored",
}

local function game(t, settings, options)
	options = options or {}

	local w = dofile(t.root .. "tests/Healthbars/support/runtime_world.lua").new(t, merged({
		logic = "stand_in", buffs = true, localize = FLAK,
		settings = merged(ALL_ON, { bleed = true, dps_report_duration = 3 }, settings),
		features = { show_damage_numbers = true, show_info_label = true, show_dps = true, show_dots = true },
	}, options))

	function w:enemy(x, y)
		return self:spawn({ position = { x, y, 0 }, breed = BREED, max = 10000 })
	end

	return w
end

-- As Healthbars.lua's on_setting_changed.
local function save(w, settings)
	for id, value in pairs(settings) do
		w.env.settings[id] = value
		w.template.on_settings_changed()
		w.runtime.refresh_cfg()
	end
end

-- The next frame's texts but the slots' (which are strings of digits), and its icons.
local function next_frame(w, dt)
	w:clear_counts()
	w:frame(dt or 1 / 60)

	local numbers, reports, labels, icons = {}, {}, {}, {}

	for _, d in ipairs(w.draws) do
		if d.kind == "text" and type(d.text) == "number" then
			numbers[#numbers + 1] = d
		elseif d.kind == "text" and d.text:find("DPS") then
			reports[#reports + 1] = d
		elseif d.kind == "text" and d.text == "Flak Armour" then
			labels[#labels + 1] = d
		elseif d.kind == "bitmap" and d.material ~= "content/ui/materials/bars/simple/end" then
			icons[#icons + 1] = d
		end
	end

	return numbers, reports, labels, icons
end

local function sizes_and_colors(random)
	local settings = {}

	for i, id in ipairs({ "damage_number_normal", "damage_number_weakspot", "damage_number_critical", "dps_report", "info_label" }) do
		settings[id .. "_size"] = 45 + random(31) * 5
		settings[id .. "_color"] = { 40 + 30 * i, random(255), random(255), random(255) }
	end

	return settings
end

-- One fight in two games: hits of every kind, an indicator, a kill with its report.
local function twin_fight(a, b, seconds, before_frame, see)
	local units = {}

	for i, w in ipairs({ a, b }) do
		units[i] = { w:enemy(-2, 8), w:enemy(0, 17), w:enemy(2, 11) }
		w:create_hud()
		w:frames(2)
	end

	for f = 1, seconds * 60 do
		for i, w in ipairs({ a, b }) do
			for k, unit in ipairs(units[i]) do
				if f % (17 + 9 * k) == 0 and not (k == 3 and f > 90) then
					w:hit(unit, 20 + f % 100, { zone = f % 2 == 0 and "head" or "torso", critical = f % 3 == 0 })
				end
			end

			if f == 40 then
				w:add_buff(units[i][1], "bleed", 5)
			elseif f == 100 then
				w:kill(units[i][3])
			end
		end

		before_frame(f)

		local draws = {}

		for i, w in ipairs({ a, b }) do
			w:clear_counts()
			w:frame()
			draws[i] = w.draws
		end

		see(f, draws[1], draws[2])
	end
end

test("the runtime takes the settings at the first HUD, at a change, at a reset and at a new HUD: from the next frame on as in a game that started with them",
	function(t)
	for round = 1, 4 do
		local random = new_random(round * 31)
		local S = merged(sizes_and_colors(random), { damage_number_animation = ({ "small", "off" })[round % 2 + 1] })
		local a, b = game(t, S), game(t)
		local same, other = 0, 0

		twin_fight(a, b, 4, function(f)
			if f == 60 then
				-- One after another, as a player changes them.
				save(b, S)
			elseif f == 150 then
				-- The page's reset writes every default, then says so.
				for _, w in ipairs({ a, b }) do
					for id in pairs(S) do
						w.env.settings[id] = nil
					end

					w.template.on_settings_changed()
					w.runtime.refresh_cfg()
				end
			elseif f == 170 then
				-- Without a word, as a value changed by another mod: taken by the next HUD.
				for _, w in ipairs({ a, b }) do
					for id, value in pairs(S) do
						w.env.settings[id] = value
					end
				end
			elseif f == 200 then
				for _, w in ipairs({ a, b }) do
					w:destroy_hud()
					w:create_hud()
				end
			end
		end, function(f, draws_a, draws_b)
			local a_text, b_text = written(draws_a), written(draws_b)

			if f < 60 then
				other = other + (a_text ~= b_text and 1 or 0)
			else
				if a_text ~= b_text then
					t.fail("round " .. round .. ", frame " .. f .. ":\n" .. b_text .. "\ninstead of\n" .. a_text)
				end

				same = same + #draws_a
			end
		end)

		t.ok(other > 20 and same > 1000, other .. " frames that differ before the change, " .. same .. " calls after it")
		t.near(b.runtime.cfg.texts.sizes[4], S.dps_report_size / 100, 1e-12, "the last HUD's")
	end
end)

test("a text is as strong as its colour's opacity times its healthbar, by the distance, behind a wall and behind other enemies", function(t)
	local OPACITY = { damage_number_normal_color = { 200, 255, 255, 255 }, damage_number_weakspot_color = { 90, 255, 255, 0 },
		damage_number_critical_color = { 140, 255, 165, 0 }, dps_report_color = { 60, 9, 9, 9 }, info_label_color = { 30, 8, 8, 8 },
		fade_covered_healthbars = true }
	local w = game(t, OPACITY)
	local random = new_random(3)
	local units, checked, weak = {}, 0, 0

	-- Three in a file, one far away, one a wall comes in front of.
	for i, at in ipairs({ { 0, 6 }, { 0.1, 9 }, { 0, 12 }, { -6, 20 }, { 5, 10 } }) do
		units[i] = w:enemy(at[1], at[2])
	end

	w:create_hud()
	w:frames(2)

	for f = 1, 400 do
		for i, unit in ipairs(units) do
			if f % (23 + 4 * i) == 0 then
				w:hit(unit, 10 + random(80), { zone = random(2) == 1 and "head" or "torso", critical = random(3) == 1 })
			end
		end

		w.blocked[units[5]] = f % 150 > 75
		w:clear_counts()
		w:frame()

		-- Each healthbar's texts come right before its bar, whose fill has the alpha 255 at full strength.
		local texts = {}

		for _, d in ipairs(w.draws) do
			if d.kind == "text" and (type(d.text) == "number" or d.text == "Flak Armour") then
				texts[#texts + 1] = d
			elseif d.kind == "bitmap" and d.material == "content/ui/materials/bars/simple/end" then
				local A = d.color[1] / 255
				-- No number is old enough to fade here but the ones past 2 s, left out below.
				for _, text in ipairs(texts) do
					local c = text.color
					local opacity = text.text == "Flak Armour" and 30 or c[3] == 165 and 140 or c[4] == 0 and 90 or 200

					if text.text == "Flak Armour" or c[1] / opacity / A > 0.999 then
						t.near(c[1], opacity * A, 1e-9, "frame " .. f)
						checked = checked + 1
						weak = weak + (A < 0.9 and 1 or 0)
					else
						t.ok(c[1] < opacity * A, "frame " .. f .. ": stronger than its healthbar")
					end
				end

				texts = {}
			end
		end
	end

	t.ok(checked > 2000 and weak > 400, checked .. " texts, " .. weak .. " on weaker healthbars")
end)

-- ---------------------------------------------------------------------------
-- Opacity 0
-- ---------------------------------------------------------------------------

test("a kind of hit at opacity 0 makes no number: no gap in the row, and the limit counts only those that can be seen", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = game(t, { damage_number_normal_color = { 0, 255, 255, 255 }, damage_number_limit = 2 }, { is_server = is_server })
		local unit = w:enemy(0, 8)

		w:create_hud()
		w:frames(2)

		-- As the damage is seen: a client reads the hit's kind from its report.
		local function hit(damage, weakspot, critical)
			w:hit(unit, damage, { zone = weakspot and "head" or "torso", weakspot = weakspot, critical = critical })
			w:frames(16)
		end

		local e = w:entry(unit)

		hit(11, false, false)
		t.eq(e.n_num, 0, "a normal hit")
		hit(12, true, false)
		hit(13, false, false)
		hit(14, false, true)
		hit(15, false, false)
		t.same(values_of(e), { 14, 12 }, "two that can be seen")

		local numbers = next_frame(w)

		t.eq(#numbers, 2)
		t.near(numbers[2].pos[1] - numbers[1].pos[1], 38, 1e-9, "side by side")
		hit(16, true, false)
		t.same(values_of(e), { 16, 14 }, "the oldest one that could be seen went")
		-- A hit that would have gone into the newest number is not in it either.
		w:hit(unit, 20, { zone = "head", weakspot = true })
		w:frames(2)
		w:hit(unit, 100, { zone = "torso" })
		w:frames(2)
		t.same(values_of(e), { 20, 16 })

		-- Seen again from the next hit on.
		save(w, { damage_number_normal_color = { 1, 255, 255, 255 } })
		w:frames(12)
		hit(17, false, false)
		t.same(values_of(e), { 17, 20 })
		w:check_invariants(t)
	end
end)

test("everything at opacity 0: no number, no report, no label, nothing kept or drawn for them, and the indicators take the label's place; full debug too",
	function(t)
	local NONE = { damage_number_normal_color = { 0, 1, 1, 1 }, damage_number_weakspot_color = { 0, 1, 1, 1 },
		damage_number_critical_color = { 0, 1, 1, 1 }, dps_report_color = { 0, 1, 1, 1 }, info_label_color = { 0, 1, 1, 1 } }

	for _, debug in ipairs({ false, true }) do
		local where = debug and "full debug: " or ""
		-- The same game with the three switches off instead: nothing else may differ, but in full debug, which shows the texts
		-- whatever their switches.
		local w = game(t, merged(NONE, { post_kill_display_duration = 0 }))
		local off = game(t, { show_damage_numbers = false, show_dps = false, show_armour_type = false, post_kill_display_duration = 0 })
		local units = {}

		for i, world in ipairs({ w, off }) do
			world.env.mod._psykhanium_full_debug_display = debug
			units[i] = world:enemy(0, 8)
			world:create_hud()
			world:frames(2)
			world:hit(units[i], 200, { zone = "head", critical = true })
			world:add_buff(units[i], "bleed", 5)
			world:frames(20)
		end

		local numbers, reports, labels, icons = next_frame(w)

		t.eq(#numbers, 0, where .. "numbers")
		t.eq(#labels, 0, where .. "labels")
		t.eq(#icons, 1, where .. "the bleed's icon")
		-- The row nearest to the bar: 25 high, centred 20.5 above the bar's middle, which is 0.4 m over the head at 8 m.
		t.near(icons[1].pos[2] + 25, 540 - 8, 1e-6, where .. "the icon stands on the bar's edge")
		t.eq(w:entry(units[1]).n_num, 0)
		t.eq(w:entry(units[1]).nums_on, false, where .. "no hit's colour is looked up")

		if not debug then
			local _, _, _, icons_off = next_frame(off)

			t.same(icons[1].pos, icons_off[1].pos)
		end

		-- The kill: without a report to show the entry goes as without the setting, not 3 s later.
		for i, world in ipairs({ w, off }) do
			world:kill(units[i])
			world:frames(3)
		end

		t.eq(off.runtime.records.n_recs, debug and 1 or 0, where .. "without the switches full debug shows a report")
		t.eq(w.runtime.records.n_recs, 0, where .. "an enemy is kept for a report nobody can see")

		-- Back at a visible colour: the next hit, kill and label.
		save(w, { damage_number_normal_color = { 255, 1, 1, 1 }, damage_number_weakspot_color = { 255, 1, 1, 1 },
			damage_number_critical_color = { 255, 1, 1, 1 }, dps_report_color = { 255, 1, 1, 1 }, info_label_color = { 255, 1, 1, 1 } })

		local unit = w:enemy(0, 8)

		w:frames(2)
		w:hit(unit, 200)
		w:frames(20)
		numbers, reports, labels = next_frame(w)
		t.same({ #numbers, #reports, #labels }, { 1, 0, 1 }, where .. "visible again")
		w:kill(unit)
		w:frame()
		numbers, reports, labels = next_frame(w)
		t.same({ #numbers, #reports, #labels }, { 0, 1, 0 }, where .. "the report again")
	end
end)

test("the report alone at opacity 0: it is never drawn, whether the bar stays after the kill or not, in full debug too", function(t)
	for _, debug in ipairs({ false, true }) do
		for _, post_kill in ipairs({ 0, 1 }) do
			local where = (debug and "full debug, " or "") .. "post-kill display " .. post_kill .. " s"
			local w = game(t, { dps_report_color = { 0, 255, 255, 255 }, post_kill_display_duration = post_kill })

			w.env.mod._psykhanium_full_debug_display = debug

			local unit, one_shot = w:enemy(0, 8), w:enemy(2, 8)

			w:create_hud()
			w:frames(2)
			w:hit(unit, 200)
			w:frames(20)
			w:kill(unit)
			w:kill(one_shot)

			local reports, texts = 0, 0

			for f = 1, 300 do
				local numbers, r, labels = next_frame(w)

				-- Without the display a dead enemy's bar and texts are there for two frames more, as today without a report.
				reports, texts = reports + #r, texts + (f > 2 and #numbers + #labels or 0)

				if f == 1 then
					t.eq(w:entry(one_shot) == nil, post_kill == 0, where .. ": an enemy whose first hit killed it has nothing to show")
				end
			end

			t.eq(reports, 0, where .. ": reports drawn")
			t.eq(texts > 0, post_kill > 0, where .. ": the other texts")
			t.eq(w.runtime.records.n_recs, 0)
		end
	end
end)

test("the label at opacity 0 gives its row to the indicators, at 1 it keeps it, live and at every size", function(t)
	local w = game(t)
	local unit = w:enemy(0, 8)

	w:create_hud()
	w:add_buff(unit, "bleed", 5)
	w:hit(unit, 100)
	w:frames(20)

	local function icon_at(settings)
		save(w, settings)

		local _, _, labels, icons = next_frame(w)

		t.eq(#icons, 1)

		-- Units above the bar's middle where the icon ends, and the labels drawn.
		return 540 - icons[1].pos[2] - 25, #labels
	end

	for _, case in ipairs({ { 100, 28 }, { 200, 41.5 }, { 50, 21.25 } }) do
		local up, labels = icon_at({ info_label_size = case[1], info_label_color = { 1, 255, 255, 255 } })

		t.near(up, case[2], 1e-6, case[1] .. " %")
		t.eq(labels, 1)
		up, labels = icon_at({ info_label_color = { 0, 255, 255, 255 } })
		t.near(up, 8, 1e-6, case[1] .. " %, opacity 0")
		t.eq(labels, 0)
	end

	-- The switch does the same.
	save(w, { info_label_color = { 255, 255, 255, 255 }, show_armour_type = false })
	t.near((icon_at({})), 8, 1e-6)
end)

test("many DoTs on many enemies with a limit: no row is longer and the pool makes no number, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = game(t, { damage_number_limit = 3 }, { natives = "reusing", buffs = false, is_server = is_server })
		local units = {}

		for i = 1, 40 do
			units[i] = w:spawn({ max = 1e9, breed = BREED })
		end

		w:create_hud()

		-- The longest row of `n` frames in which every enemy takes a hit every 0.23 s.
		local function longest(n)
			local most = 0

			for f = 1, n do
				for i = 1, 40 do
					if (f + i) % 14 == 0 then
						w:hit(units[i], 5 + i, { zone = i % 2 == 0 and "head" or "torso", weakspot = i % 2 == 0, critical = i % 5 == 0 })
					end
				end

				w:frame(1 / 60)

				for i = 1, 40 do
					most = math.max(most, w:entry(units[i]).n_num)
				end
			end

			return most
		end

		longest(60)

		local pool = w.runtime.records.num_pool
		local created, added = pool.n_created, pool.n_added

		t.eq(longest(300), 3)
		t.eq(pool.n_created, created, "no number made")
		t.ok(pool.n_added - added > 700, pool.n_added - added .. " numbers came")
		t.ok(pool.n_live <= 120)
		-- Without a limit such a fight keeps a dozen numbers on each enemy; back at 1 the next number is alone.
		save(w, { damage_number_limit = "all" })
		t.ok(longest(300) >= 10)
		save(w, { damage_number_limit = 1 })
		longest(20)
		t.eq(longest(5), 1)
		w:check_invariants(t)
	end
end)

test("a hidden kind takes no room, whatever its size: the numbers, the DPS report and the limit are as if it had none", function(t)
	local Reference = reference(t)
	-- Normal and critical numbers at half their size, weakspot hits hidden with their size left at 200.
	local hidden = { damage_number_normal_size = 50, damage_number_critical_size = 50, damage_number_weakspot_size = 200,
		damage_number_weakspot_color = { 0, 255, 255, 0 } }
	local small = { damage_number_normal_size = 50, damage_number_critical_size = 50, damage_number_weakspot_size = 50 }

	for _, below in ipairs({ false, true }) do
		t.same(Reference.places(hidden, 1, 1, below), Reference.places(small, 1, 1, below))
	end

	local env = t.Env.new()
	local Records = env:load("Healthbars/scripts/mods/Healthbars/HealthbarsRecords.lua")

	local function sizes(settings)
		local cfg = {}

		Records.read_settings(cfg, { get = function(_, id)
			return settings[id]
		end })

		return cfg.texts.sizes
	end

	t.same(sizes(hidden), { 0.5, 0.5, 0.5, 1, 1 }, "normal, weakspot, critical, report, label")
	hidden.damage_number_weakspot_color = { 1, 255, 255, 0 }
	t.same(sizes(hidden), { 0.5, 2, 0.5, 1, 1 }, "barely visible")
end)

return tests
