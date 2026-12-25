-- Fade healthbars behind other enemies (#192): HealthbarsCover.lua, on its own and in the runtime of
-- support/runtime_world.lua. How much of an enemy the nearer ones cover, against a brute-force reference written
-- another way (support/cover_reference.lua) and against two truths: what all the nearer ones cover of the same columns
-- on level ground, slopes, stairs and ledges, and what they hide of the body as it stands in the world, sampled across
-- it, which shows what the columns make of narrow bodies; when a healthbar fades and comes back, and how fast; what
-- keeps it at full strength; healthbars that appear, die, or whose entry is used again; missing managers; the setting
-- off, on, and moved while playing; the displays on it; and random fights against a second writing of the rules. Most
-- use the stand-in of HudHealthBarLogic and need no copy of the game's source. Its bar never comes to rest, so a record
-- never goes back to the candidates; the two tests in which one must use the game's own (logic = "game") and are skipped
-- without a copy, as is the one that reads the breed files; the random fights use it where there is one.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

local function reference(t)
	return dofile(t.root .. "tests/Healthbars/support/cover_reference.lua")
end

local function generator(seed)
	local rng = seed

	-- A number from a to b.
	return function(a, b)
		rng = rng * 16807 % 2147483647

		return a + (b - a) * rng / 2147483647
	end
end

local function upvalue(fn, name)
	for i = 1, 255 do
		local key, value = debug.getupvalue(fn, i)

		if key == name then
			return value, i
		elseif not key then
			error("no upvalue " .. name, 2)
		end
	end
end

-- Enemies as the game's breed files size them (1.14.3), one without a height and one without tags among them. The last
-- two are Expeditions' fly swarm (the sand twister is as large), which can't be targeted and so doesn't count, and the
-- Valkyrie, whose file says that it can.
local BREEDS = {
	{ base_height = 1.7, size_variation_range = { 0.93, 1.1 }, tags = { horde = true } },
	{ base_height = 1.9, size_variation_range = { 0.95, 1.05 }, tags = { roamer = true } },
	{ base_height = 1.9, tags = { elite = true } },
	{ base_height = 1.5, size_variation_range = { 1.11, 1.15 }, tags = { special = true } },
	{ base_height = 2.5, tags = { ogryn = true, elite = true } },
	{ base_height = 2.9, size_variation_range = { 1, 1.1 }, tags = { ogryn = true, special = true } },
	{ base_height = 3.6, tags = { monster = true }, is_boss = true },
	{ base_height = 1.7, size_variation_range = { 1.2, 1.25 }, tags = { witch = true, monster = true }, is_boss = true },
	{ tags = {} },
	{ base_height = 2 },
	{ base_height = 3.6, size_variation_range = { 1.04, 1.04 }, tags = { minion = true }, is_untargetable = true },
	{ base_height = 3.6, tags = { minion = true }, is_untargetable = false },
}

-- ---------------------------------------------------------------------------
-- The cover, on the module alone
-- ---------------------------------------------------------------------------

-- HealthbarsCover.lua with the least it needs: the crowd's units with their positions and breeds, an entry for each
-- (`entries`) on the screen, and a camera of a crowd's view. look(crowd, view) takes one look and returns what
-- the module worked out for each unit it judged.
local function bare(t)
	local env = t.Env.new()
	local G = env.G
	local Cover = env:load(MOD_DIR .. "HealthbarsCover.lua")
	local place, view, enemies, resolution = {}, nil, {}, { width = 1920, height = 1080 }
	local st = Cover.new({
		Vector3_to_elements = function(v)
			return v[1], v[2], v[3]
		end,
		Unit_world_position = function(unit, node)
			t.eq(node, 1, "the feet")

			return place[unit]
		end,
		Camera_local_position = function()
			return { view.x, view.y, view.z }
		end,
		Camera_local_rotation = function()
			return view
		end,
		Camera_vertical_fov = function()
			return view.fov
		end,
		Quaternion_right = function(q)
			return { math.cos(q.yaw), math.sin(q.yaw), 0 }
		end,
		Quaternion_up = function(q)
			return { math.sin(q.yaw) * math.sin(q.pitch), -math.cos(q.yaw) * math.sin(q.pitch), math.cos(q.pitch) }
		end,
		Quaternion_forward = function(q)
			return { -math.sin(q.yaw) * math.cos(q.pitch), math.cos(q.yaw) * math.cos(q.pitch), math.sin(q.pitch) }
		end,
		has_extension = G.ScriptUnit.has_extension,
		resolution = resolution,
		new_array = G.Script.new_array,
	})
	local records = { by_unit = {}, recs = {}, n_recs = 0, cands = {}, n_cands = 0, last_t = 0 }
	local side = {
		relation_units = function()
			return enemies
		end,
	}
	local systems = { side_system = {
		get_side_from_name = function()
			return side
		end,
	} }

	G.Managers.state.extension = {
		system = function(_, name)
			return systems[name]
		end,
	}

	local parent = {
		player_camera = function()
			return "camera"
		end,
	}
	-- judge(e, cover, ...): what the module worked out, for the numbers the outside does not show.
	local take_look = upvalue(upvalue(Cover.update, "look_around"), "take_look")
	local judge, at = upvalue(take_look, "judge")
	local covers = {}

	debug.setupvalue(take_look, at, function(e, cover, ...)
		covers[e.unit] = cover

		return judge(e, cover, ...)
	end)

	local self = { Cover = Cover, st = st, records = records }

	-- Makes the unit's entry a record, a healthbar that shows something, instead of a candidate.
	function self.show(unit)
		for i = 1, records.n_cands do
			if records.cands[i] == records.by_unit[unit] then
				records.cands[i] = records.cands[records.n_cands]
				records.cands[records.n_cands] = nil
				records.n_cands = records.n_cands - 1

				break
			end
		end

		records.n_recs = records.n_recs + 1
		records.recs[records.n_recs] = records.by_unit[unit]
	end

	-- An entry as HealthbarsRecords.lua's, on the screen in full strength.
	function self.entry(unit, breed)
		local e = { unit = unit, breed = breed, dying = false, vis = 1, in_view = true, alpha = 1, own_t = -1000,
			cov = false, cov_p = 0, cov_run = 0, cov_look = -1 }

		records.by_unit[unit] = e
		records.n_cands = records.n_cands + 1
		records.cands[records.n_cands] = e

		return e
	end

	function self.look(crowd, crowd_view)
		view = crowd_view
		resolution.width, resolution.height = view.width, view.height

		for i = #enemies, 1, -1 do
			enemies[i] = nil
		end

		for i, body in ipairs(crowd) do
			enemies[i] = body.unit
			place[body.unit] = { body.x, body.y, body.z }
			G.ALIVE[body.unit], G.HEALTH_ALIVE[body.unit] = 1, true

			if not records.by_unit[body.unit] then
				self.entry(body.unit, body.breed)
			end

			records.by_unit[body.unit].breed = body.breed
		end

		for unit in pairs(covers) do
			covers[unit] = nil
		end

		-- The next look is due 0.2 s after the last.
		records.last_t = records.last_t + 0.21
		Cover.update(st, records, 0, records.last_t, parent, 0.4)

		return covers
	end

	return self
end

-- Screens: 4:3, 16:10, 16:9, 1366 x 768 (its width no whole number of columns), 21:9, 32:9, and three screens side
-- by side, of which the middle 3840 units count.
local SCREENS = { { 1024, 768 }, { 1920, 1200 }, { 1920, 1080 }, { 1366, 768 }, { 3440, 1440 }, { 5120, 1440 },
	{ 5760, 1080 }, { 7680, 1080 } }

-- A random crowd of n enemies before a random camera: most of them in front of it within 28 m, some beside, behind and
-- very near, on uneven ground, in clumps, so that many cover each other.
local function random_crowd(random, n, screen)
	local view = { x = random(-50, 50), y = random(-50, 50), z = random(1, 6), yaw = random(-3.1, 3.1),
		pitch = random(-1, 1) ^ 3, fov = math.rad(random(35, 100)), width = screen[1], height = screen[2] }
	local crowd = {}
	local clump_x, clump_y = 0, 10

	for i = 1, n do
		if i % 9 == 1 then
			clump_x, clump_y = random(-12, 12), random(0, 24)
		end

		local across, ahead = clump_x + random(-1.5, 1.5), clump_y + random(-3, 3)

		if i % 13 == 0 then
			across, ahead = random(-1, 1), random(-1, 1.5)
		end

		crowd[i] = { unit = "unit " .. i, breed = BREEDS[math.floor(random(1, #BREEDS + 1))],
			x = view.x + across * math.cos(view.yaw) - ahead * math.sin(view.yaw),
			y = view.y + across * math.sin(view.yaw) + ahead * math.cos(view.yaw),
			z = view.z - random(1.2, 2.2) + ahead * math.tan(view.pitch) * random(0, 1) }
	end

	return crowd, view
end

test("the cover of an enemy is what a brute-force reference gives, for random crowds, breeds, views and screens from 4:3 to beyond 32:9, and never more than the nearer ones cover of its columns",
	function(t)
	local Ref = reference(t)
	local random = generator(4711)
	local n_bodies, free, part, whole, cut, near, off, sampled, less = 0, 0, 0, 0, 0, 0, 0, 0, 0

	for round = 1, 400 do
		local module = bare(t)
		local screen = SCREENS[round % #SCREENS + 1]
		local crowd, view = random_crowd(random, round % 10 == 0 and 150 or 5 + round % 60, screen)
		local where = string.format("crowd %d, %dx%d", round, screen[1], screen[2])
		local covers = module.look(crowd, view)
		local expected, bodies = Ref.covers(crowd, view)
		local truth = Ref.covers(crowd, view, Ref.union)
		local width = Ref.width(view)

		t.eq(module.st.look, 1, where)

		for _, body in ipairs(crowd) do
			local cover = covers[body.unit]

			if expected[body.unit] then
				t.near(cover, expected[body.unit], 1e-9, where .. ", " .. body.unit)
			else
				off = off + 1
				t.eq(cover, nil, where .. ", " .. body.unit .. ": not on the screen or between two middles")
			end
		end

		for i, b in ipairs(bodies) do
			local cover = expected[b.unit]

			n_bodies = n_bodies + 1
			free = free + (cover == 0 and 1 or 0)
			whole = whole + (cover > 0.9999 and 1 or 0)
			part = part + (cover > 0 and cover < 0.9999 and 1 or 0)
			cut = cut + ((b.left < 0 or b.right > width) and 1 or 0)
			near = near + (b.depth < 1.5 and 1 or 0)

			t.ok(covers[b.unit] <= truth[b.unit] + 1e-9, where .. ", " .. b.unit .. ": more than the truth")
			less = less + (covers[b.unit] < truth[b.unit] - 1e-9 and 1 or 0)

			-- 500 samples in each column: within one for every end of a part.
			if round % 8 == 0 and i % 7 == 0 and b.right - b.left < 400 then
				sampled = sampled + 1
				t.near(truth[b.unit], Ref.sampled(bodies, b, 500), 2 / 500, where .. ", sampled, " .. b.unit)
			end
		end
	end

	t.ok(n_bodies > 6000 and free > 1000 and part > 1000 and whole > 300 and cut > 100 and near > 100 and off > 1000 and
		sampled > 100 and less > 100, string.format("%d bodies: %d free, %d partly and %d wholly covered, %d cut by the screen's side, %d very near, %d not on it, %d sampled, %d less than the truth",
		n_bodies, free, part, whole, cut, near, off, sampled, less))
end)

-- A camera at the origin whose screen has 1024 units for a tangent of 1, to the last bit; `screen` as in SCREENS,
-- 1920 x 1080 without one.
local function exact_view(t, screen)
	local fov = 2 * math.atan(540 / 1024)

	for i = -50, 50 do
		if 540 / math.tan(fov * (1 + i * 2 ^ -53) * 0.5) == 1024 then
			return { x = 0, y = 0, z = 0, yaw = 0, pitch = 0, fov = fov * (1 + i * 2 ^ -53), width = screen and screen[1] or 1920,
				height = screen and screen[2] or 1080 }
		end
	end

	t.fail("no such angle")
end

-- The covers of a picture of the screen, and its crowd: an array of { depth, top, foot, left, right }, its bodies' edges
-- in units of the screen (y downwards), from 883.2 to 1036.8 without the last two. With depths of 4, 8, 16 and so on
-- the module's numbers are these but for the last bits. module: one of `bare`, a new one without it.
local function picture(t, bodies, screen, module)
	local crowd = {}
	local view = exact_view(t, screen)
	local width = 1080 * view.width / view.height

	for i, b in ipairs(bodies) do
		local depth, top, foot, left, right = b[1], b[2], b[3], b[4] or 883.2, b[5] or 1036.8
		local meters = depth / 1024
		-- The breed's height that gives the width, and the variation of it that gives the height.
		local base = (right - left) / 2 / 0.15
		local size = (foot - top) / base

		crowd[i] = { unit = i, x = ((left + right) / 2 - math.min(width, 3840) / 2) * meters, y = depth, z = (540 - foot) * meters,
			breed = { base_height = base * meters, size_variation_range = { size, size } } }
	end

	local covers = {}

	for unit, cover in pairs((module or bare(t)).look(crowd, view)) do
		covers[unit] = cover
	end

	return covers, crowd, view
end

test("one stretch of each column is covered: a body that touches it makes it longer, one that does not takes its place",
	function(t)
	local Ref = reference(t)

	-- The cover of the last body of each picture, and what the nearer ones cover of its columns in all.
	for _, case in ipairs({
		{ "nobody in front", 0, 0, { 16, 300, 900 } },
		{ "one", 0.5, 0.5, { 4, 600, 1000 }, { 16, 400, 800 } },
		{ "one that hides it all", 1, 1, { 4, 300, 1000 }, { 16, 400, 800 } },
		{ "one above it", 0, 0, { 4, 300, 700 }, { 16, 700, 1000 } },
		{ "one below it", 0, 0, { 4, 700, 1000 }, { 16, 300, 700 } },
		{ "one in its middle", 0.25, 0.25, { 4, 500, 600 }, { 16, 300, 700 } },
		{ "a second one makes it longer upwards", 1, 1, { 4, 500, 900 }, { 8, 300, 600 }, { 16, 300, 900 } },
		{ "downwards", 1, 1, { 4, 300, 600 }, { 8, 500, 900 }, { 16, 300, 900 } },
		{ "on both ends", 1, 1, { 4, 500, 600 }, { 8, 300, 900 }, { 16, 300, 900 } },
		{ "a second one inside it changes nothing", 1, 1, { 4, 300, 900 }, { 8, 500, 600 }, { 16, 300, 900 } },
		{ "only their ends touch", 1, 1, { 4, 540, 900 }, { 8, 300, 540 }, { 16, 300, 900 } },
		{ "the other way round", 1, 1, { 4, 300, 540 }, { 8, 540, 900 }, { 16, 300, 900 } },
		{ "apart and shorter: it takes the place, seen on that one", 1, 1, { 4, 600, 1000 }, { 8, 200, 500 }, { 16, 200, 500 } },
		{ "and on the first one", 0, 1, { 4, 600, 1000 }, { 8, 200, 500 }, { 16, 600, 1000 } },
		{ "apart and taller", 1, 1, { 4, 700, 1000 }, { 8, 200, 600 }, { 16, 200, 600 } },
		{ "and on the first one", 0, 1, { 4, 700, 1000 }, { 8, 200, 600 }, { 16, 700, 1000 } },
		{ "apart, below and shorter", 1, 1, { 4, 200, 600 }, { 8, 700, 1000 }, { 16, 700, 1000 } },
		{ "and on the first one", 0, 1, { 4, 200, 600 }, { 8, 700, 1000 }, { 16, 200, 600 } },
		{ "apart, below and taller", 1, 1, { 4, 200, 500 }, { 8, 600, 1000 }, { 16, 600, 1000 } },
		{ "apart and as tall", 1, 1, { 4, 700, 1000 }, { 8, 300, 600 }, { 16, 300, 600 } },
		{ "a third one takes the place of the two together", 1, 1, { 4, 600, 800 }, { 8, 500, 650 }, { 12, 110, 390 }, { 16, 110, 390 } },
		{ "of which nothing is left", 0, 1, { 4, 600, 800 }, { 8, 500, 650 }, { 12, 110, 390 }, { 16, 500, 800 } },
		{ "one that took the place grows as the first did", 1, 1, { 4, 700, 900 }, { 8, 100, 400 }, { 12, 350, 550 }, { 16, 100, 550 } },
		{ "and what the first one covered does not come back", 1 / 3, 2 / 3, { 4, 700, 900 }, { 8, 100, 400 }, { 12, 350, 500 }, { 16, 300, 900 } },
		{ "a gap in what is covered in truth", 0.25, 0.75, { 4, 600, 1000 }, { 8, 200, 400 }, { 16, 200, 1000 } },
		{ "above the screen's upper edge", 1, 1, { 4, -600, -100 }, { 16, -500, -200 } },
		{ "below its lower edge", 1, 1, { 4, 1200, 1900 }, { 16, 1300, 1600 } },
		{ "across the upper edge", 0.5, 0.5, { 4, -300, 0 }, { 16, -100, 100 } },
	}) do
		local what, expected, truth = case[1], case[2], case[3]
		local bodies = {}

		for i = 4, #case do
			bodies[#bodies + 1] = case[i]
		end

		local covers, crowd, view = picture(t, bodies)

		t.near(covers[#bodies], expected, 1e-12, what)
		t.near(Ref.covers(crowd, view, Ref.union)[#bodies], truth, 1e-9, what .. ", in truth")

		-- The nearest one is free.
		t.eq(covers[1], 0, what .. ": the nearest")
	end

	-- Every column has a stretch of its own: a body in front of the left part is apart from the one over the right. Each
	-- covers 18 of the 38 columns of those behind.
	local covers = picture(t, { { 4, 600, 1000, 803.2, 956.8 }, { 8, 200, 500, 963.2, 1116.8 }, { 16, 200, 500 }, { 16, 600, 1000 } })

	t.near(covers[3], 18 / 38, 1e-12, "the upper one")
	t.near(covers[4], 18 / 38, 1e-12, "the lower one")
end)

test("a body has the columns of 4 units whose middle it stands over, in front and behind; one between two middles is left out", function(t)
	-- The middles are at 2, 6, 10 and so on, here at 950, 954, 958, 962, 966 and 970. Each case: the cover of the first
	-- body, false for one that is left out, its left and right edge, and those of the ones in front of it.
	for _, case in ipairs({
		{ "over two middles, both covered", 1, { 955, 965 }, { 940, 962.1 } },
		{ "the left one", 0.5, { 955, 965 }, { 940, 958.1 } },
		{ "the front one ends just before it", 0, { 955, 965 }, { 940, 957.9 } },
		{ "the right one", 0.5, { 955, 965 }, { 961.9, 990 } },
		{ "the front one begins just behind it", 0, { 955, 965 }, { 962.1, 990 } },
		{ "a front one over nothing but the left middle", 0.5, { 955, 965 }, { 957.9, 958.1 } },
		{ "one over nothing but the right one", 0.5, { 955, 965 }, { 961.9, 962.1 } },
		{ "a front one between the two", 0, { 955, 965 }, { 958.1, 961.9 } },
		{ "nobody in front", 0, { 955, 965 } },
		{ "narrower than a column, over a middle, covered", 1, { 956.5, 959.5 }, { 940, 958.1 } },
		{ "and not covered, though a third of it is", 0, { 956.5, 959.5 }, { 940, 957.5 } },
		{ "narrower than a column, between two middles", false, { 958.5, 961.5 }, { 940, 990 } },
		{ "and with nobody in front", false, { 958.1, 961.9 } },
		{ "two narrow ones before two middles", 1, { 955, 965 }, { 957, 959 }, { 961, 963 } },
		{ "two narrow ones beside them", 0, { 955, 965 }, { 954.5, 957.5 }, { 958.5, 961.5 } },
		{ "just not over the next middle on the left", 1, { 954.1, 965 }, { 957, 963 } },
		{ "just over it", 2 / 3, { 953.9, 965 }, { 957, 963 } },
		{ "just not over the next one on the right", 1, { 955, 965.9 }, { 957, 963 } },
		{ "just over that", 2 / 3, { 955, 966.1 }, { 957, 963 } },
		{ "six columns, the first two covered", 2 / 6, { 949, 971 }, { 900, 956 } },
		{ "the last one", 1 / 6, { 949, 971 }, { 969, 1000 } },
		{ "all but the third", 5 / 6, { 949, 971 }, { 900, 957.9 }, { 958.1, 1000 } },
	}) do
		local bodies = { { 16, 300, 900, case[3][1], case[3][2] } }

		for i = 4, #case do
			bodies[#bodies + 1] = { 2 ^ (6 - i), 300, 900, case[i][1], case[i][2] }
		end

		local module = bare(t)
		local covers, crowd, view = picture(t, bodies, nil, module)

		if case[2] then
			t.near(covers[1], case[2], 1e-12, case[1])
		else
			t.eq(covers[1], nil, case[1])
		end

		t.near(reference(t).covers(crowd, view)[1] or -1, case[2] or -1, 1e-12, case[1] .. ", by the reference")
		-- One that is left out was not seen; it is no covered enemy.
		t.eq(module.records.by_unit[1].cov_look, case[2] and 1 or -1, case[1])
		t.eq(module.records.by_unit[1].cov, (case[2] or 0) >= 0.75, case[1])
	end
end)

test("at the screen's edges a body has the columns that are on the screen, whatever the screen; on one wider than 32:9 the middle 3840 units count", function(t)
	local Ref = reference(t)

	for _, screen in ipairs(SCREENS) do
		-- The width that counts, and where the columns end: one that the edge cuts is whole.
		local width = math.min(1080 * screen[1] / screen[2], 3840)
		local ends = math.ceil(width / 4) * 4
		local module = bare(t)

		for _, case in ipairs({
			{ "over the last middle", 1, { ends - 3, ends + 40 }, { ends - 30, ends + 90 } },
			{ "just not over it", false, { ends - 1.9, ends + 40 }, { ends - 30, ends + 90 } },
			{ "over the last two, one covered", 0.5, { ends - 7, ends + 40 }, { ends - 30, ends - 5 } },
			{ "the other one", 0.5, { ends - 7, ends + 40 }, { ends - 3, ends + 500 } },
			{ "the front one just not over the last", 0, { ends - 3, ends + 40 }, { ends - 1.9, ends + 90 } },
			{ "beside the screen on the right", false, { ends + 1, ends + 50 }, { ends - 30, ends + 90 } },
			{ "far beside it", false, { ends + 900, ends + 950 }, { ends - 30, ends + 990 } },
			{ "over the first middle", 1, { -40, 3 }, { -90, 30 } },
			{ "just not over it", false, { -40, 1.9 }, { -90, 30 } },
			{ "over the first two, one covered", 0.5, { -40, 7 }, { 5, 30 } },
			{ "the other one", 0.5, { -40, 7 }, { -500, 5 } },
			{ "the front one just not over the first", 0, { -40, 3 }, { -90, 1.9 } },
			{ "beside the screen on the left", false, { -50, -1 }, { -90, 30 } },
			{ "far beside it", false, { -950, -900 }, { -990, 30 } },
			{ "as wide as the screen", 1, { 0, ends }, { -10, ends + 10 } },
			{ "much wider", 1, { -500, ends + 500 }, { -900, ends + 900 } },
			{ "much wider, its first and last column free", (ends / 4 - 2) / (ends / 4), { -500, ends + 500 }, { 3, ends - 3 } },
		}) do
			local where = screen[1] .. "x" .. screen[2] .. ", " .. case[1]
			local covers, crowd, view = picture(t, { { 16, 300, 900, case[3][1], case[3][2] }, { 4, 300, 900, case[4][1], case[4][2] } },
				screen, module)

			t.near(covers[1] or -1, case[2] or -1, 1e-9, where)
			t.near(Ref.covers(crowd, view)[1] or -1, case[2] or -1, 1e-9, where .. ", by the reference")
		end
	end

	-- The same module on a wide screen and then on a narrow one: nothing of the columns beyond the new edge is left.
	local module = bare(t)
	local crowd = { { 4, 300, 900, 1000, 2600 }, { 16, 300, 900, 1870, 1960 } }

	t.near(picture(t, crowd, { 3440, 1440 }, module)[2], 1, 1e-12)
	t.near(picture(t, crowd, nil, module)[2], 1, 1e-12, "cut by the narrower screen's edge")
	t.near(picture(t, { { 16, 300, 900, 1870, 1960 } }, nil, module)[1], 0, 1e-12, "with nobody in front")
end)

-- The player's eyes above the ground, in metres: 1.65 for a human, 1.8 for a Skitarius, 2.2 for an Ogryn
-- (human_breed.lua, cryptic_breed.lua, ogryn_breed.lua and breed_settings.lua:37-40), 1 for a crouching human.
local EYES = { 1, 1.65, 1.8, 2.2 }

-- The ground in metres, by the distance to the right and ahead of the player, who stands at 0.
local GROUNDS = {
	level = function()
		return function()
			return 0
		end
	end,
	-- Up to 31 degrees up or down, and a little across.
	slope = function(random)
		local ahead_by, across_by = random(-0.6, 0.6), random(-0.2, 0.2)

		return function(across, ahead)
			return ahead * ahead_by + across * across_by
		end
	end,
	-- A flight of stairs, up or down, with a landing behind it.
	stairs = function(random)
		local from, run, step = random(3, 8), random(4, 9), random(0, 1) < 0.5 and 0.18 or -0.18

		return function(_, ahead)
			return step * math.floor(math.max(0, math.min(ahead - from, run)) / 0.3)
		end
	end,
	-- A walkway across the view, or across a part of it, with the ground going on behind it.
	ledge = function(random)
		local from, depth, height, side = random(3, 12), random(1.5, 5), random(1.5, 4), random(-3, 3)

		return function(across, ahead)
			return ahead > from and ahead < from + depth and across > side and height or 0
		end
	end,
	-- Blocks and pits of 3 by 4 m.
	broken = function(random)
		local height, blocks = random(2, 4), {}

		return function(across, ahead)
			local key = math.floor(across / 3) * 100 + math.floor(ahead / 4)

			blocks[key] = blocks[key] or (random(0, 1) < 0.35 and height or random(0, 1) < 0.2 and -height or 0)

			return blocks[key]
		end
	end,
	-- The player stands on a ledge, everybody else below.
	below = function(random)
		local height = random(2, 10)

		return function(_, ahead)
			return ahead > 1 and -height or 0
		end
	end,
}

-- A crowd on a ground, and the view of it: up to three attackers close by, the others in one to four groups.
local function crowd_on(random, ground, eye, pitch)
	local view = { x = 0, y = 0, z = eye, yaw = 0, pitch = pitch, fov = math.rad(random(45, 80)), width = 1920, height = 1080 }
	local crowd, groups = {}, {}
	local attackers = math.floor(random(0, 4))

	for i = 1, math.floor(random(1, 5)) do
		groups[i] = { random(-5, 5), random(4, 20) }
	end

	for i = 1, math.floor(random(8, 45)) do
		local group = groups[i % #groups + 1]
		local across, ahead = group[1] + random(-2, 2), group[2] + random(-3, 3)

		if i <= attackers or ahead < 1.5 then
			across, ahead = random(-1.2, 1.2), random(1.5, 3)
		end

		crowd[i] = { unit = "unit " .. i, breed = BREEDS[math.floor(random(1, #BREEDS + 1))], x = across, y = ahead,
			z = ground(across, ahead) }
	end

	return crowd, view
end

test("on level ground, even slopes and from above one stretch is all that the nearer ones cover, whatever the height of the eyes; on stairs, ledges and broken ground it is never more, column by column",
	function(t)
	local Ref = reference(t)

	for _, name in ipairs({ "level", "slope", "below", "stairs", "ledge", "broken" }) do
		local random = generator(192)
		-- Bodies, those covered in part and wholly, and those whose cover is less than the truth.
		local n, part, whole, less = 0, 0, 0, 0

		for round = 1, 80 do
			local crowd, view = crowd_on(random, GROUNDS[name](random), EYES[round % #EYES + 1],
				name == "below" and random(-0.7, -0.2) or random(-0.3, 0.3))
			local covers = bare(t).look(crowd, view)
			local union = Ref.covers(crowd, view, Ref.union)
			local expected = Ref.covers(crowd, view)

			for _, body in ipairs(crowd) do
				local unit = body.unit
				local where = string.format("%s, crowd %d, %s", name, round, unit)
				local truth = union[unit]

				if truth then
					n = n + 1
					part = part + (truth > 0 and truth < 0.9999 and 1 or 0)
					whole = whole + (truth >= 0.9999 and 1 or 0)
					t.near(covers[unit], expected[unit], 1e-9, where)
					t.ok(covers[unit] <= truth + 1e-9, where .. ": more than the truth")
					less = less + (covers[unit] < truth - 1e-9 and 1 or 0)
				else
					t.eq(covers[unit], nil, where)
				end
			end
		end

		-- Where the ground has no steps it is the truth, on stairs all but always. With a ledge or blocks it is less, for
		-- at most one body in ten.
		local most = (name == "ledge" or name == "broken") and n / 10 or name == "stairs" and n / 500 or 0

		t.ok(n > 1000 and part > 300 and whole > 100 and less <= most and (less > 0 or most < n / 10),
			string.format("%s: %d bodies, %d partly and %d wholly covered, %d less than the truth", name, n, part, whole, less))
	end
end)

-- The breeds that stand in a crowd, without what can't be targeted and the Valkyrie.
local CROWD_BREEDS = { BREEDS[1], BREEDS[2], BREEDS[3], BREEDS[4], BREEDS[5] }

-- 30 enemies on level ground at least 0.8 m apart, up to 3 m before and behind `distance` metres and 3.5 m to the
-- sides, and a human's view of them.
local function dense_crowd(random, distance, breeds, fov)
	local crowd = {}

	for i = 1, 30 do
		local x, y, free

		repeat
			x, y, free = random(-3.5, 3.5), distance + random(-3, 3), true

			for _, other in ipairs(crowd) do
				free = free and (other.x - x) ^ 2 + (other.y - y) ^ 2 >= 0.64
			end
		until free

		crowd[i] = { unit = "unit " .. i, breed = breeds[math.floor(random(1, #breeds + 1))], x = x, y = y, z = 0 }
	end

	return crowd, { x = 0, y = 0, z = 1.65, yaw = random(-0.3, 0.3), pitch = random(-0.1, 0.1), fov = math.rad(fov), width = 1920,
		height = 1080 }
end

test("in random crowds at 6 to 24 m no healthbar fades of an enemy of whom less than half is hidden in truth, sampled across the body too; few of those hidden to three quarters stay visible",
	function(t)
	local Ref = reference(t)

	-- Vertical angles of view in degrees: a usual one, a wide one, and one wider still. The truth knows no columns and
	-- no quarters of a metre, so a few of those hidden to three quarters stay visible.
	-- In a larger sample of such crowds at 65 and 75 degrees (246,840 bodies) 116,266 were covered to three quarters or
	-- more: none of them hidden to less than half, 3.6 percent to less than three quarters. Of the 115,906 hidden to three
	-- quarters or more 3.3 percent were not. At 90 degrees 7 of 57,173 were hidden to less than half, the least to 45
	-- percent: a body less than 16 units wide can have 4 columns, of which the one that is left free stands for nearly
	-- 8 units. A common enemy (1.7 m) is that narrow beyond 27 m at 65 degrees, 22 m at 75 and 17 m at 90.
	for _, fov in ipairs({ 65, 75, 90 }) do
		local random = generator(65)
		local module = bare(t)
		local n, faded, wrong, less, hidden, missed, least = 0, 0, 0, 0, 0, 0, 1
		-- The version the maintainer watched, in the same crowds.
		local watched_faded, watched_wrong = 0, 0

		for distance = 6, 24, 3 do
			for round = 1, 12 do
				local crowd, view = dense_crowd(random, distance, round % 2 == 0 and CROWD_BREEDS or { BREEDS[1] }, fov)
				local covers = module.look(crowd, view)
				local watched = Ref.watched(crowd, view)

				for i, body in ipairs(crowd) do
					local cover = covers[body.unit]
					local truth = cover and Ref.hidden(crowd, view, i, 60)

					if truth then
						n = n + 1

						if cover >= Ref.ENTER then
							faded = faded + 1
							least = math.min(least, truth)
							less = less + (truth < Ref.ENTER and 1 or 0)
							wrong = wrong + (truth < 0.5 and 1 or 0)
							t.ok(truth >= 0.5 or fov == 90, string.format("%d degrees, %d m, round %d, %s: covered to %.2f, in truth to %.2f",
								fov, distance, round, body.unit, cover, truth))
						end

						if truth >= Ref.ENTER then
							hidden = hidden + 1
							missed = missed + (cover < Ref.ENTER and 1 or 0)
						end

						if watched[body.unit] and watched[body.unit] >= Ref.ENTER then
							watched_faded = watched_faded + 1
							watched_wrong = watched_wrong + (truth < 0.5 and 1 or 0)
						end
					end
				end
			end
		end

		local reached = string.format("%d degrees: %d bodies, %d faded, %d of them hidden to less than half (the least %.2f), %d to less than three quarters; %d hidden to three quarters, %d of them not faded; as watched %d faded, %d of them hidden to less than half",
			fov, n, faded, wrong, least, less, hidden, missed, watched_faded, watched_wrong)

		t.ok(n > 2000 and faded > 900 and wrong <= 1 and least > 0.4, reached)
		t.ok(less < faded * 0.05 and missed < hidden * 0.12, reached)
		-- There a body also covered the columns that it only touched, and those of the one behind counted whole.
		t.ok(watched_wrong > watched_faded * 0.01, reached)
	end
end)

test("an enemy in the open between two nearer ones stays visible, wherever the three stand on the screen's columns", function(t)
	local Ref = reference(t)
	local breed = BREEDS[1]
	local module = bare(t)
	local most, least, n_faded, watched = 0, 1, 0, 0

	-- One at `distance` between two that stand 1.5 m nearer and `gap` to its left and right, all three `aside` metres
	-- to the right of the camera.
	local function three(distance, gap, fov, aside)
		return { { unit = "middle", breed = breed, x = aside, y = distance, z = 0 },
			{ unit = "left", breed = breed, x = aside - gap, y = distance - 1.5, z = 0 },
			{ unit = "right", breed = breed, x = aside + gap, y = distance - 1.5, z = 0 } },
			{ x = 0, y = 0, z = 1.7, yaw = 0, pitch = 0, fov = math.rad(fov), width = 1920, height = 1080 }
	end

	for _, fov in ipairs({ 65, 75 }) do
		-- At 17 m with 0.49 m to each side, where a column is 8 to 10 cm wide: hidden to less than a tenth.
		for aside = -0.3, 0.3, 0.005 do
			local crowd, view = three(17, 0.49, fov, aside)
			local where = string.format("%d degrees, %.3f m aside", fov, aside)

			t.ok(Ref.hidden(crowd, view, 1, 200) < 0.08, where .. ": in plain sight")
			most = math.max(most, module.look(crowd, view).middle)
			watched = watched + (Ref.watched(crowd, view).middle >= Ref.ENTER and 1 or 0)
		end

		-- Closer together, up to where they do hide it, from 14 to 24 m.
		for distance = 14, 24, 2 do
			for gap = 0.26, 0.5, 0.02 do
				for aside = -0.4, 0.4, 0.05 do
					local crowd, view = three(distance, gap, fov, aside)

					if module.look(crowd, view).middle >= Ref.ENTER then
						local truth = Ref.hidden(crowd, view, 1, 100)

						n_faded, least = n_faded + 1, math.min(least, truth)
						t.ok(truth >= 0.5, string.format("%d degrees, %d m, %.2f m, %.2f m aside: %.2f", fov, distance, gap, aside, truth))
					end
				end
			end
		end
	end

	t.ok(n_faded > 300 and least < 0.6 and most < 0.21 and watched > 5, string.format("%d faded, the least hidden to %.2f; in plain sight at most %.2f, as watched %d times three quarters or more",
		n_faded, least, most, watched))
end)

test("on level ground the version the maintainer watched and this one mostly agree on who is faded", function(t)
	local Ref = reference(t)
	local random = generator(1912)
	-- Looks at an enemy: all, those in which both say faded, both say not, and only one says faded.
	local n, both, neither, here, there = 0, 0, 0, 0, 0

	-- They differ by design, so this is no comparison of numbers. There a body had every column of 8 units it touched,
	-- in front as well as behind; here it has those of 4 whose middle it stands over. So there small gaps between far
	-- enemies closed (faded there only), and a strip at the edge of the one behind counted as a whole free column (faded
	-- here only). There every fade took three looks, here one for an enemy that the look before did not see. There also
	-- everything below the highest nearer body was covered, which on level ground is the same, and what can't be targeted
	-- covered, which is not in these crowds. This compares the verdicts, without own hits, tags and bosses: 90 percent
	-- are the same.
	for crowd_nr = 1, 20 do
		local module = bare(t)
		local crowd, view = dense_crowd(random, random(7, 21), CROWD_BREEDS, crowd_nr % 2 == 0 and 65 or 75)
		local speed, state = {}, {}

		for i in ipairs(crowd) do
			speed[i] = { random(-0.2, 0.2), random(-0.3, 0.1) }
			state[i] = { faded = false, run = 0 }
		end

		for _ = 1, 25 do
			for i, body in ipairs(crowd) do
				body.x, body.y = body.x + speed[i][1], math.max(body.y + speed[i][2], 1.5)
			end

			local covers = module.look(crowd, view)
			local watched = Ref.watched(crowd, view)

			for i, body in ipairs(crowd) do
				local s, cover = state[i], watched[body.unit] or 0

				if cover < (s.faded and Ref.LEAVE or Ref.ENTER) then
					s.faded, s.run = false, 0
				else
					s.run = s.run + 1
					s.faded = s.faded or s.run >= Ref.LOOKS
				end

				if covers[body.unit] then
					local faded = module.records.by_unit[body.unit].cov

					n = n + 1
					both = both + (faded and s.faded and 1 or 0)
					neither = neither + (not faded and not s.faded and 1 or 0)
					here = here + (faded and not s.faded and 1 or 0)
					there = there + (s.faded and not faded and 1 or 0)
				end
			end
		end
	end

	local reached = string.format("%d looks: %d both faded, %d both not, %d faded here only, %d there only: %.1f %% agree", n, both, neither,
		here, there, 100 * (both + neither) / n)

	t.ok(n > 10000 and both > 2000 and neither > 2000 and both + neither > 0.87 * n and here > 0 and there > 0, reached)
end)

test("an enemy on a ledge in front and above does not cover one in plain sight below; a crowd in front of that one does, unless the ledge is behind it all", function(t)
	local Ref = reference(t)
	local breed = { base_height = 1.9 }
	local view = { x = 0, y = 0, z = 1.65, yaw = 0, pitch = 0, fov = 1.1, width = 1920, height = 1080 }
	local lower = { unit = "lower", breed = breed, x = 0, y = 12, z = 0 }

	local function at(name, ahead, height)
		return { unit = name, breed = breed, x = 0, y = ahead, z = height }
	end

	local function cover_of(...)
		local crowd = { lower, ... }
		local cover = bare(t).look(crowd, view).lower

		t.ok(cover <= Ref.covers(crowd, view, Ref.union).lower + 1e-9)

		return cover, Ref.watched(crowd, view).lower, Ref.hidden(crowd, view, 1, 50)
	end

	-- 3 m up and 5 m away. The watched version had everything below it covered.
	local cover, watched = cover_of(at("ledge", 5, 3))

	t.eq(cover, 0, "in plain sight")
	t.near(watched, 1, 1e-9, "as watched")

	-- Three more on the ledge change nothing.
	t.eq(cover_of(at("ledge", 5, 3), at("ledge 2", 5.7, 3), at("ledge 3", 6.4, 3), at("ledge 4", 7.1, 3)), 0)

	-- A crowd on the ground, from before the ledge to behind it, one wholly behind the first enemy on the ledge, and one
	-- that begins before it.
	cover = cover_of(at("ledge", 5, 3), at("a", 4, 0), at("b", 6, 0), at("c", 8, 0), at("d", 10, 0))
	t.ok(cover > 0.9, "from before the ledge to behind it: " .. cover)
	t.ok(cover_of(at("ledge", 5, 3), at("b", 6, 0), at("c", 8, 0)) > 0.9, "behind the ledge's edge")
	t.ok(cover_of(at("ledge", 7, 3), at("b", 6, 0), at("c", 8, 0)) > 0.9, "from before it")

	-- With the ledge behind the whole crowd its enemy takes the place of the crowd, and the healthbar stays visible,
	-- though the enemy is hidden.
	local hidden

	cover, watched, hidden = cover_of(at("ledge", 10, 3), at("b", 6, 0), at("c", 8, 0))
	t.eq(cover, 0, "the ledge behind the crowd")
	t.ok(hidden > 0.9)

	-- Down in a pit in front of the player it is the same: an enemy far below covers nobody who stands level with him.
	cover, watched = cover_of(at("pit", 5, -4))
	t.eq(cover, 0, "one in a pit")
	t.eq(watched, 0)
end)

test("a file of enemies on an even slope: each covers the one behind it, up and down", function(t)
	local breed = { base_height = 1.9 }

	for _, slope in ipairs({ -0.5, -0.2, 0, 0.2, 0.5 }) do
		local view = { x = 0, y = 0, z = 1.65, yaw = 0, pitch = math.atan(slope), fov = 1.1, width = 1920, height = 1080 }
		local crowd = {}

		for i = 1, 8 do
			crowd[i] = { unit = i, breed = breed, x = 0, y = 2 + 2 * i, z = slope * (2 + 2 * i) }
		end

		local covers = bare(t).look(crowd, view)

		t.eq(covers[1], 0, "slope " .. slope .. ": the first")

		for i = 2, 8 do
			t.ok(covers[i] > 0.9, string.format("slope %s: the %d. is covered to %s", slope, i, covers[i]))
		end
	end
end)

test("enemies far below the player: what one covers of the next is what the angle leaves", function(t)
	local breed = { base_height = 1.9 }
	local height = 1.9

	for _, up in ipairs({ 5, 8, 12 }) do
		local view = { x = 0, y = 0, z = up, yaw = 0, pitch = 0, fov = 1.4, width = 1920, height = 1080 }
		local faded = 0

		for apart = 0.6, 6, 0.2 do
			local near, far = 12, 12 + apart
			local covers = bare(t).look({ { unit = "near", breed = breed, x = 0, y = near, z = 0 },
				{ unit = "far", breed = breed, x = 0, y = far, z = 0 } }, view)
			-- From the farther one's feet up to where the line over the nearer one's head meets it.
			local expected = math.max(0, up - (up - height) * far / near) / height

			t.eq(covers.near, 0)
			t.near(covers.far, math.min(expected, 1), 1e-9, string.format("%d m up, %.1f m apart", up, apart))
			faded = faded + (covers.far >= 0.75 and 1 or 0)
		end

		-- The higher the player, the closer they must stand.
		t.eq(faded, ({ [5] = 7, [8] = 2, [12] = 0 })[up], up .. " m up")
	end
end)

test("the reach: from 0.4 to 25.9 m deep; beyond it an enemy neither covers nor is judged", function(t)
	local breed = { base_height = 1.9 }
	local view = { x = 0, y = 0, z = 1.9, yaw = 0, pitch = 0, fov = 1, width = 1920, height = 1080 }

	local function cover_of(front, back)
		local module = bare(t)

		return module.look({ { unit = "front", breed = breed, x = 0, y = front, z = 0 },
			{ unit = "back", breed = breed, x = 0, y = back, z = 0 } }, view).back
	end

	t.near(cover_of(5, 25.89), 1, 1e-9, "just within the reach")
	t.eq(cover_of(5, 25.91), nil, "just beyond it")
	t.near(cover_of(0.41, 10), 1, 1e-9, "a very near one covers")
	t.eq(cover_of(0.39, 10), 0, "one at the camera does not")
	t.eq(cover_of(-5, 10), 0, "one behind the camera does not")

	-- One whole quarter of a metre must lie between two: those less than 0.25 m apart never cover each other, those
	-- 0.5 m apart always do, and in between it goes by where the quarters end.
	t.eq(cover_of(9.99, 10.24), 0, "0.25 m apart, in neighbouring quarters")
	t.near(cover_of(9.99, 10.26), 1, 1e-9, "0.27 m apart, with one quarter between")
	t.eq(cover_of(10.01, 10.49), 0, "0.48 m apart, in neighbouring quarters")
	t.near(cover_of(10.01, 10.51), 1, 1e-9, "0.5 m apart")
end)

test("every enemy of a large crowd counts, whatever their order in the side's list", function(t)
	local breed = { base_height = 1.9 }
	local view = { x = 0, y = 0, z = 1.9, yaw = 0, pitch = 0, fov = 1, width = 1920, height = 1080 }
	local crowd = {}

	-- 300 enemies in a file, more than the lists are made for: all but the first two are covered.
	for i = 1, 300 do
		crowd[i] = { unit = "unit " .. i, breed = breed, x = 0, y = 2 + ((i * 7) % 300) * 0.078, z = 0 }
	end

	local module = bare(t)
	local covers = module.look(crowd, view)
	local expected = reference(t).covers(crowd, view)
	local whole = 0

	for _, body in ipairs(crowd) do
		t.near(covers[body.unit], expected[body.unit], 1e-9, body.unit)
		whole = whole + (covers[body.unit] > 0.999 and 1 or 0)
	end

	t.ok(whole > 290, whole .. " covered")

	-- The next look starts from nothing: alone, each of them is free.
	t.eq(module.look({ crowd[2] }, view)[crowd[2].unit], 0)
end)

test("the two thresholds: three quarters covered or more to fade, less than 40 percent to come back", function(t)
	local Ref = reference(t)
	local breed = { base_height = 2 }
	local view = { x = 0, y = 0, z = 1.6, yaw = 0, pitch = 0, fov = 1, width = 1920, height = 1080 }

	-- An enemy at 10 m behind one at 5 m that stands so much lower that `share` of it is covered.
	local function crowd_for(share)
		local low, high = -3, 1
		local crowd

		for _ = 1, 60 do
			local z = (low + high) / 2

			crowd = { { unit = "front", breed = breed, x = 0, y = 5, z = z }, { unit = "back", breed = breed, x = 0, y = 10, z = 0 } }

			if Ref.covers(crowd, view).back < share then
				low = z
			else
				high = z
			end
		end

		t.near(Ref.covers(crowd, view).back, share, 1e-9)

		return crowd
	end

	local function look(module, share, times)
		for _ = 1, times do
			t.near(module.look(crowd_for(share), view).back, share, 1e-8)
		end

		return module.records.by_unit.back.cov
	end

	local module = bare(t)

	t.eq(look(module, 0.75 - 1e-6, 10), false, "just under three quarters")
	t.eq(look(module, 0.75 + 1e-6, 2), false, "two looks")
	t.eq(look(module, 0.75 + 1e-6, 1), true, "the third")
	t.eq(look(module, 0.4 + 1e-6, 10), true, "just over 40 percent")
	t.eq(look(module, 0.4 - 1e-6, 1), false, "just under it, at once")
	t.eq(look(module, 0.74, 10), false, "and does not fade again below three quarters")

	-- Exactly on them, handed to the judge: 75 percent fades, 40 percent does not bring back.
	local judge = select(1, upvalue(upvalue(upvalue(bare(t).Cover.update, "look_around"), "take_look"), "judge"))
	local e = { unit = "e", breed = breed, vis = 1, in_view = true, own_t = -1000, cov = false, cov_p = 0, cov_run = 0,
		cov_look = 0 }

	-- `bare` replaced that judge by one that calls the module's own.
	judge = select(1, upvalue(judge, "judge"))

	for i = 1, 3 do
		judge(e, 0.75, i, i, nil)
	end

	t.eq(e.cov, true, "75 percent")
	judge(e, 0.4, 4, 4, nil)
	t.eq(e.cov, true, "40 percent")
end)

test("three looks in a row fade an enemy that the look before saw; one is enough for a new one, one that comes back into view and the first look after a gap", function(t)
	local breed = { base_height = 2 }
	local view = { x = 0, y = 0, z = 1.6, yaw = 0, pitch = 0, fov = 1, width = 1920, height = 1080 }
	-- What a look finds of the enemy at 10 m, by the height of the one at 5 m: wholly covered, to a half, free.
	local HEIGHTS = { C = 0, H = -0.7, F = -3, O = 0 }

	-- Each letter a look: C, H, F as above, O covered and hit by the player just then, - not in view. A G is a gap of 1.5 s
	-- without an update. Below them whether the enemy is to be faded after each.
	for _, case in ipairs({
		{ "a new one", "CCC",
		               "111" },
		{ "new and half covered", "HCCC",
		                          "0001" },
		{ "new and free", "FCCC",
		                  "0001" },
		{ "two covered looks and a half", "FCCHCCC",
		                                  "0000001" },
		{ "half covered it stays faded, free it does not", "CHHFHCCC",
		                                                   "11100001" },
		{ "back after one look", "C-C",
		                         "101" },
		{ "back after three", "C---CC",
		                      "100011" },
		{ "back and free, then covered", "C-FCCC",
		                                 "100001" },
		{ "back and half covered", "C-HCCC",
		                           "100001" },
		{ "free before and covered after", "F-C",
		                                   "001" },
		{ "on the way to three when it left", "FCC-C",
		                                      "00001" },
		{ "back and half covered, on the way to three when it left", "FCC-HC",
		                                                            "000000" },
		{ "out of view from the start", "--C",
		                                "001" },
		{ "back and hit by the player", "C-OCCC",
		                                "100001" },
		{ "new and hit by the player", "OCCC",
		                               "0001" },
		{ "faded and hit by the player", "COCCC",
		                                 "10001" },
		{ "covered before and after a gap", "CGC",
		                                    "1 1" },
		{ "free before a gap", "FGC",
		                       "0 1" },
		{ "one of three before a gap", "FCGC",
		                               "00 1" },
		{ "free after a gap", "CGFCCC",
		                      "1 0001" },
		{ "half covered after a gap", "CGHCCC",
		                              "1 0001" },
		{ "out of view after a gap", "CG-C",
		                             "1 01" },
		{ "out of view before and after a gap", "C-G-C",
		                                        "10 01" },
	}) do
		for _, shown in ipairs({ true, false }) do
			local module = bare(t)
			local e = module.entry("back", breed)

			-- A look at nobody, so that the first one is not the one after a gap.
			module.look({}, view)

			if shown then
				module.show("back")
			end

			for i = 1, #case[2] do
				local letter, expected = case[2]:sub(i, i), case[3]:sub(i, i) == "1"
				local where = string.format("%s (%s), look %d, a %s", case[1], case[2], i, shown and "record" or "candidate")

				if letter == "G" then
					module.records.last_t = module.records.last_t + 1.5
				elseif letter == "-" then
					module.look({}, view)
					t.eq(e.cov_look, shown and -1 or e.cov_look, where)
				else
					e.own_t = letter == "O" and module.records.last_t or -1000

					local covers = module.look({ { unit = "front", breed = breed, x = 0, y = 5, z = HEIGHTS[letter] },
						{ unit = "back", breed = breed, x = 0, y = 10, z = 0 } }, view)

					t.eq((covers.back >= 0.75 and 2 or 0) + (covers.back < 0.4 and 1 or 0), ({ C = 2, H = 0, F = 1, O = 2 })[letter], where)
				end

				-- A candidate has no fade to take back: its state waits for the next look that sees it, or for its healthbar.
				if letter ~= "G" and (letter ~= "-" or shown) then
					t.eq(e.cov, expected, where)
				end
			end
		end
	end
end)

test("what can't be targeted covers nobody and does not fade itself; an enemy whose breed says that it can counts", function(t)
	local view = { x = 0, y = 0, z = 1.65, yaw = 0, pitch = 0, fov = 1.1, width = 1920, height = 1080 }
	local front = { unit = "front", x = 0, y = 5, z = 0 }
	local back = { unit = "back", breed = BREEDS[3], x = 0, y = 12, z = 0 }

	for _, case in ipairs({ { nil, 1 }, { false, 1 }, { true, 0 } }) do
		local module = bare(t)

		front.breed = { base_height = 3.6, size_variation_range = { 1.04, 1.04 }, tags = { minion = true }, is_untargetable = case[1] }

		local covers = module.look({ front, back }, view)
		local where = "is_untargetable = " .. tostring(case[1])

		t.near(covers.back, case[2], 1e-12, where)
		t.eq(covers.front, case[2] == 1 and 0 or nil, where)
	end

	-- Behind others it is not looked at either.
	front.y = 20

	local module = bare(t)

	module.entry("front", front.breed)
	module.show("front")

	for _ = 1, 5 do
		module.look({ front, back }, view)
		t.eq(module.records.by_unit.front.cov_look, -1, "seen by no look")
		t.eq(module.records.by_unit.front.cov, false)
	end
end)

test("the game's fly swarm and sand twister are marked as untargetable (is_untargetable), the Valkyrie is not", function(t)
	t.need_game_source()

	for name, marked in pairs({ nurgle_flies_breed = true, sand_vortex_breed = true, ["valkyrie/attack_valkyrie_breed"] = false }) do
		local file = t.ok(io.open(t.Env.game_source() .. "scripts/settings/breed/breeds/" .. name .. ".lua"), name)
		local text = file:read("*a")

		file:close()
		t.eq(text:match("\n\tis_untargetable = (%a+),"), tostring(marked), name)
	end
end)

-- ---------------------------------------------------------------------------
-- In the runtime
-- ---------------------------------------------------------------------------

local OPACITY = 0.4

-- An enemy the mod shows nothing on.
local NO_BAR = { enabled = false }

-- A world with the setting on and nobody in it; options as support/runtime_world.lua's.
local function world(t, options)
	options = options or {}
	options.logic = options.logic or "stand_in"

	local settings = { fade_covered_healthbars = true, covered_healthbar_opacity = OPACITY * 100 }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	options.settings = settings

	return dofile(t.root .. "tests/Healthbars/support/runtime_world.lua").new(t, options)
end

-- Places before the camera, which stands at the origin 2 m up and looks along +y: BACK is covered to 95 percent by an
-- enemy at FRONT; SIDE is free.
local FRONT, BACK, SIDE = { 0, 5, 0 }, { 0, 10, 0 }, { 4, 10, 0 }

local function put(w, unit, place)
	local p = w.positions[unit]

	p[1], p[2], p[3] = place[1], place[2], place[3]
end

local function copy(place)
	return { place[1], place[2], place[3] }
end

-- What is left of a healthbar's strength: its alpha without the line of sight and the window's fade.
local function strength(w, unit)
	local e = w:entry(unit)

	return e.alpha / (e.los * e.vis)
end

-- A healthbar that stays: a teammate's hit, its first ray's result, and a window that does not run out. The first
-- frame reads a new enemy's health, before which a hit is none.
local function show(w, unit)
	w:frame()
	w:hit(unit, 100)
	w:frame()
	w:frame()
	w:entry(unit).window = 1e9
end

-- A world with an enemy without a healthbar at FRONT and one with a healthbar at `place`, shown for a second.
local function pair(t, place, options)
	local w = world(t, options)
	local front = w:spawn({ position = copy(FRONT), features = NO_BAR })
	local unit = w:spawn({ position = copy(place), breed = options and options.breed })

	w:create_hud()
	show(w, unit)
	w:run(1)

	return w, unit, front
end

-- One frame; whether a look was taken in it. Only the looks ask for the camera's angle of view.
local function looked(w, dt)
	local before = w.counts["Camera.vertical_fov"] or 0

	w:frame(dt)

	return (w.counts["Camera.vertical_fov"] or 0) > before
end

-- Frames until `n` looks were taken, the last frame with the n-th of them.
local function looks(w, n, dt)
	local stop = w.t + 0.5 * n + 1

	while n > 0 do
		if looked(w, dt) then
			n = n - 1
		end

		assert(w.t < stop, "no look")
	end
end

-- As Healthbars.lua's on_setting_changed.
local function save(w, id, value)
	w.env.settings[id] = value
	w.template.on_settings_changed()
	w.runtime.refresh_cfg()
end

test("a look every 0.2 s whatever the frame rate; the fade at the third look in a row, the way back at the next one, 0.3 s each, linear", function(t)
	for _, fps in ipairs({ 30, 60, 144 }) do
		local dt, where = 1 / fps, fps .. " fps"
		local w, unit = pair(t, SIDE)
		local step = dt / 0.3 * (1 - OPACITY)

		-- The looks: one every 0.2 s, late by less than a frame.
		local last, n = nil, 0

		for _ = 1, 10 * fps do
			if looked(w, dt) then
				if last then
					t.ok(w.t - last > 0.2 - 1e-9 and w.t - last < 0.2 + dt + 1e-9, where .. ": " .. w.t - last .. " s between two looks")
				end

				last, n = w.t, n + 1
			end
		end

		t.ok(n >= 10 / (0.2 + dt) - 1 and n <= 50, where .. ": " .. n .. " looks in 10 s")
		t.eq(strength(w, unit), 1, where .. ": free")

		-- Covered: full through two looks and until the third.
		put(w, unit, BACK)

		local seen = 0

		for _ = 1, fps do
			seen = seen + (looked(w, dt) and 1 or 0)

			if seen == 3 then
				break
			end

			t.eq(strength(w, unit), 1, where .. ": after look " .. seen)
		end

		t.eq(seen, 3, where .. ": three looks within a second")

		-- Down from the look's own frame on, by the same step in every frame.
		local left = 1

		for frame = 1, math.ceil(0.3 * fps) + 20 do
			left = math.max(left - step, OPACITY)
			t.near(strength(w, unit), left, 1e-6, where .. ": fading, frame " .. frame)
			w:frame(dt)
		end

		t.near(strength(w, unit), OPACITY, 1e-12, where .. ": faded")

		-- Free: faded until the next look, then up at the same pace.
		looks(w, 1, dt)
		put(w, unit, SIDE)

		for frame = 1, fps do
			if looked(w, dt) then
				break
			end

			t.ok(frame < fps, where .. ": a look")
			t.near(strength(w, unit), OPACITY, 1e-12, where .. ": until the next look")
		end

		for frame = 1, math.ceil(0.3 * fps) + 20 do
			left = math.min(left + step, 1)
			t.near(strength(w, unit), left, 1e-6, where .. ": coming back, frame " .. frame)
			w:frame(dt)
		end

		t.eq(strength(w, unit), 1, where .. ": back")
	end
end)

-- A place at 10 m, to the side of BACK, where `low` to `high` of the enemy is covered.
local function place_between(t, w, unit, low, high)
	local Ref = reference(t)

	for i = 1, 100 do
		put(w, unit, { i * 0.01, 10, 0 })

		local cover = Ref.covers(Ref.of_world(w))[unit]

		if cover > low and cover < high then
			return { i * 0.01, 10, 0 }
		end
	end

	t.fail("no such place")
end

test("between 40 and 75 percent nothing changes: a full healthbar stays full, a faded one faded; and only looks in a row count", function(t)
	local w, unit = pair(t, SIDE)
	local half = place_between(t, w, unit, 0.45, 0.7)

	w:run(3)
	t.eq(strength(w, unit), 1, "full")

	-- Two looks covered, one half covered, two covered.
	for _, place in ipairs({ BACK, BACK, half, BACK, BACK, half, BACK, SIDE, BACK, BACK }) do
		put(w, unit, place)
		looks(w, 1)
		t.eq(strength(w, unit), 1)
	end

	looks(w, 1)
	w:run(0.5)
	t.near(strength(w, unit), OPACITY, 1e-12, "three in a row")
	put(w, unit, half)
	w:run(3)
	t.near(strength(w, unit), OPACITY, 1e-12, "faded")

	-- One free look brings it back; then it takes three again.
	put(w, unit, SIDE)
	looks(w, 1)
	put(w, unit, BACK)
	looks(w, 2)
	w:frame()
	t.ok(strength(w, unit) > OPACITY + 0.3, "on its way back")
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)

	-- A turn halfway goes on from where the fade is.
	put(w, unit, SIDE)
	looks(w, 1)
	w:run(0.1)

	local half_way = strength(w, unit)

	t.ok(half_way > 0.5 and half_way < 0.75)
	put(w, unit, BACK)
	looks(w, 1)
	t.eq(w:entry(unit).cov, false, "one look")
end)

test("a hitch of 0.5 s takes one look and no more, and what the healthbars had stays", function(t)
	local w, unit = pair(t, SIDE)

	put(w, unit, BACK)
	looks(w, 2)
	t.eq(looked(w, 0.5), true, "the look that is due")
	t.near(strength(w, unit), OPACITY, 1e-12, "the third in a row, and the frame is longer than the fade")
	t.eq(looked(w, 1 / 60), false, "no second one for the time that is gone")
	looks(w, 1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	t.eq(looked(w, 0.5), true)
	t.near(strength(w, unit), OPACITY, 1e-12, "faded before, faded after")

	-- A second look after half a second is the second, not the first of a new row and not the last.
	put(w, unit, SIDE)
	w:run(1)
	put(w, unit, BACK)
	looks(w, 1)
	w:frame(0.5)
	t.eq(strength(w, unit), 1, "two looks")
	w:frame(0.5)
	t.near(strength(w, unit), OPACITY, 1e-12, "three")

	-- A frame in which no time passes, as in a pause: nothing is taken off twice.
	for _ = 1, 5 do
		t.eq(looked(w, 0), false)
		t.near(strength(w, unit), OPACITY, 1e-12)
	end

	-- Uncovered during the hitch: the look after it brings the healthbar back.
	put(w, unit, SIDE)
	w:frame(0.5)
	t.eq(strength(w, unit), 1)
end)

test("after a hitch of 2 s or a hidden HUD a healthbar whose enemy is covered comes back faded, without a flash, and a free one in full within half a second", function(t)
	for _, hidden in ipairs({ false, true }) do
		for _, place in ipairs({ BACK, SIDE }) do
			local where = (hidden and "hidden" or "hitch") .. (place == BACK and ", covered" or ", free")
			local w, unit = pair(t, BACK)

			w:run(1)
			t.near(strength(w, unit), OPACITY, 1e-12, where)

			if hidden then
				-- The tactical overlay hides the element: neither update nor draw.
				local hud = w.hud

				w.hud = nil
				w:run(2)
				w.hud = hud
				put(w, unit, place)
				w:frame()
			else
				put(w, unit, place)
				w:frame(2)
			end

			if place == BACK then
				for frame = 1, 90 do
					t.near(strength(w, unit), OPACITY, 1e-12, where .. ", frame " .. frame)
					w:frame()
				end
			else
				w:run(0.55)
				t.eq(strength(w, unit), 1, where)
			end
		end
	end
end)

test("a healthbar below a ledge with an enemy on it stays in full, fades while others stand in front of it, and comes back when they have gone", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w, unit = pair(t, BACK, { is_server = is_server })

		-- The one in front goes up the ledge.
		put(w, w.enemies[1], { 0, 6, 3 })
		w:run(2)
		t.eq(strength(w, unit), 1, "under the ledge")

		local others = { w:spawn({ position = { 0, 4, 0 }, features = NO_BAR }), w:spawn({ position = { 0, 7, 0 } }) }

		w:run(1.5)
		t.near(strength(w, unit), OPACITY, 1e-12, "behind the others")
		w:delete(others[1])
		w:delete(others[2])
		w:run(1)
		t.eq(strength(w, unit), 1, "under the ledge again")
	end
end)

-- ---------------------------------------------------------------------------
-- What keeps a healthbar at full strength
-- ---------------------------------------------------------------------------

test("the player's own melee or ranged hit brings a faded healthbar back at once and keeps it for 3 s, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		for _, attack_type in ipairs({ "melee", "ranged" }) do
			local where = (is_server and "host, " or "client, ") .. attack_type
			local w, unit = pair(t, BACK, { is_server = is_server })

			w:run(1)
			t.near(strength(w, unit), OPACITY, 1e-12, where)
			looks(w, 1)

			-- From the hit's own frame on, not from the next look.
			w:hit(unit, 5, { attacker = "player", attack_type = attack_type })
			w:frame()

			local hit_t = w.t

			t.near(strength(w, unit), OPACITY + (1 - OPACITY) / 18, 1e-9, where .. ": the hit's frame")
			w:run(0.3)
			t.eq(strength(w, unit), 1, where .. ": back in 0.3 s")

			while w.t < hit_t + 3 - 1 / 60 do
				w:frame()
				t.eq(strength(w, unit), 1, where .. ": " .. w.t - hit_t .. " s after the hit")
			end

			-- The looks in the 3 s do not count: three more, so it fades 0.4 to 0.6 s later.
			local since

			repeat
				w:frame()
				since = w.t - hit_t
			until strength(w, unit) < 1 or since > 5

			t.ok(since > 3.4 - 1e-6 and since < 3.6 + 0.05, where .. ": fades again after " .. since .. " s")

			-- Hit again and again: full all along.
			w:run(1)

			for _ = 1, 4 do
				w:hit(unit, 5, { attacker = "player", attack_type = attack_type })
				w:run(2.9)
				t.eq(strength(w, unit), 1, where)
			end
		end
	end
end)

test("an own hit before the enemy is covered keeps the healthbar just as well; one that does no damage too", function(t)
	local w, unit = pair(t, SIDE)

	w:report(unit, { attacker = "player", attack_type = "melee", damage = 0 })
	w:frame()

	local hit_t = w.t

	put(w, unit, BACK)

	while w.t < hit_t + 3.35 do
		w:frame()
		t.eq(strength(w, unit), 1)
	end

	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
end)

test("teammates' hits, damage over time, companions, explosions and hits on the enemy in front don't bring a healthbar back", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w, unit, front = pair(t, BACK, { is_server = is_server })

		w:run(1)

		for _, hit in ipairs({ { attacker = "teammate", attack_type = "melee" }, { attacker = "teammate", attack_type = "ranged" },
			{ attacker = "player", attack_type = "buff" }, { attacker = "player", attack_type = "explosion" },
			{ attacker = "companion", attack_type = "companion_dog" }, { attacker = "player", attack_type = "companion_dog" },
			{ attacker = "companion", attack_type = "melee" } }) do
			w:hit(unit, 5, hit)
			w:frame()
			t.near(strength(w, unit), OPACITY, 1e-12, hit.attacker .. ", " .. hit.attack_type)
			w:run(0.5)
			t.near(strength(w, unit), OPACITY, 1e-12, hit.attacker .. ", " .. hit.attack_type)
		end

		w:hit(front, 5, { attacker = "player", attack_type = "melee" })
		w:run(0.5)
		t.near(strength(w, unit), OPACITY, 1e-12, "the enemy in front")
	end
end)

test("a tagged enemy's healthbar never fades; a tag on a faded one brings it back at the next look, and once it is gone it takes three again", function(t)
	local w, unit = pair(t, BACK)

	w:run(1)
	looks(w, 1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	w:tag(unit, true)
	looks(w, 1)
	t.near(strength(w, unit), OPACITY + (1 - OPACITY) / 18, 1e-9, "from the look on")
	w:run(5)
	t.eq(strength(w, unit), 1, "for as long as it is tagged")
	looks(w, 1)
	w:tag(unit, false)
	looks(w, 2)
	t.eq(strength(w, unit), 1, "two looks without it")
	looks(w, 1)
	w:run(0.4)
	t.near(strength(w, unit), OPACITY, 1e-12)

	-- A tag on the enemy in front is that one's alone.
	w, unit = pair(t, BACK)
	w:tag(w.enemies[1], true)
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
end)

test("a monster's or captain's healthbar never fades (is_boss), but it covers others'", function(t)
	local boss = { name = "chaos_plague_ogryn", base_height = 3.6, tags = { monster = true }, is_boss = true,
		hit_zone_weakspot_types = {} }
	local w, unit = pair(t, BACK, { breed = boss })

	put(w, unit, { 0, 20, 0 })

	local wall = w:spawn({ position = { 0, 6, 0 }, breed = boss, features = NO_BAR })

	w:run(3)
	t.eq(strength(w, unit), 1)

	-- The same enemy without the mark does.
	boss.is_boss = nil
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	boss.is_boss = true

	local other = w:spawn({ position = { 0, 12, 0 } })

	show(w, other)
	put(w, w.enemies[1], SIDE)
	w:run(1)
	t.near(strength(w, other), OPACITY, 1e-12, "behind the boss alone")
	w:delete(wall)
	w:run(1)
	t.eq(strength(w, other), 1)
end)

-- ---------------------------------------------------------------------------
-- Healthbars that appear, leave the view, die or belong to another enemy
-- ---------------------------------------------------------------------------

-- The strengths of a healthbar in the first `n` frames in which it shows anything, the first of them after a hit.
local function first_strengths(w, unit, hit, n)
	local out = {}

	w:hit(unit, 100, hit)

	for _ = 1, 30 do
		w:frame()

		local e = w:entry(unit)

		if e.los * e.vis > 0 then
			out[#out + 1] = strength(w, unit)

			if #out == n then
				return out
			end
		end
	end

	error("no healthbar")
end

test("a healthbar that appears on a covered enemy starts faded and one on a free enemy in full, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { is_server = is_server, logic = "game" })

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local covered = w:spawn({ position = copy(BACK) })
		local free = w:spawn({ position = copy(SIDE) })

		w:create_hud()
		w:run(1)

		for i, value in ipairs(first_strengths(w, covered, nil, 20)) do
			t.near(value, OPACITY, 1e-12, "covered, frame " .. i)
		end

		for i, value in ipairs(first_strengths(w, free, nil, 20)) do
			t.eq(value, 1, "free, frame " .. i)
		end

		-- Its window over, the covered one goes; a hit after it was free for a while brings it in full.
		w:run(8)
		t.eq(w:entry(covered).ri, 0, "no healthbar")
		put(w, covered, { -4, 10, 0 })
		w:run(0.5)
		t.eq(first_strengths(w, covered, nil, 1)[1], 1)
	end
end)

test("a healthbar that the player's own hit brings up on a covered enemy is there in full from its first frame, also one that was up before", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { is_server = is_server, logic = "game" })

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local unit = w:spawn({ position = copy(BACK) })

		w:create_hud()
		w:run(1)

		local own = { attacker = "player", attack_type = "ranged" }

		for round = 1, 3 do
			local where = (is_server and "host" or "client") .. ", round " .. round

			for i, value in ipairs(first_strengths(w, unit, own, 20)) do
				t.eq(value, 1, where .. ", frame " .. i)
			end

			-- Gone again: a candidate in the second round, a record in its quiet second in the third.
			for _ = 1, 400 do
				if w:entry(unit).vis > 0 then
					w:frame()
				end
			end

			t.eq(w:entry(unit).vis, 0, where .. ": its window is over")

			-- Covered for long enough to fade, had the hit not been 5 s ago.
			w:run(round == 1 and 2 or 0.8)
			t.eq(w:entry(unit).ri > 0, round ~= 1, where)
			t.eq(w:entry(unit).cov, true, where)
		end
	end
end)

test("an enemy that leaves the view and comes back covered fades from the first look on, not the third, and is faded at once if that look falls on its return; out of view nothing is left of the fade", function(t)
	local at_once, later = 0, 0

	-- The camera turns away for one look at least, at each frame between two looks, and back.
	for phase = 0, 12 do
		for _, away in ipairs({ 0.25, 1 }) do
			local where = string.format("%d frames after a look, away for %s s", phase, away)
			local w, unit = pair(t, BACK)

			w:run(1)
			looks(w, 1)
			w:frames(phase)
			t.near(strength(w, unit), OPACITY, 1e-12, where)
			w:look(2.5, 0)
			w:run(away)
			t.eq(w:entry(unit).in_view, false)
			t.eq(strength(w, unit), 1, where)
			w:look(0, 0)

			if looked(w) then
				at_once = at_once + 1
				t.near(strength(w, unit), OPACITY, 1e-12, where .. ": the look sees it before it is drawn")
			else
				local frames = 1

				later = later + 1
				t.eq(strength(w, unit), 1, where)

				while not looked(w) do
					frames = frames + 1
					t.eq(strength(w, unit), 1, where .. ": frame " .. frames)
				end

				t.ok(frames <= 12, where .. ": " .. frames .. " frames until the look")
				t.near(strength(w, unit), 1 - (1 - OPACITY) / 18, 1e-9, where .. ": the look's frame")
				w:run(0.3)
			end

			for _ = 1, 60 do
				t.near(strength(w, unit), OPACITY, 1e-12, where)
				w:frame()
			end
		end
	end

	t.ok(at_once >= 2 and later >= 20, at_once .. " at once, " .. later .. " later")

	-- Away between two looks: the healthbar comes back as it was.
	local w, unit = pair(t, BACK)

	w:run(1)
	looks(w, 1)
	w:look(2.5, 0)
	w:frames(5)
	w:look(0, 0)

	for _ = 1, 60 do
		w:frame()
		t.near(strength(w, unit), OPACITY, 1e-12, "a glance aside")
	end

	-- Free by the time the camera is back; covered then, it takes the three looks again.
	w:look(2.5, 0)
	w:run(1)
	put(w, unit, SIDE)
	w:look(0, 0)

	for _ = 1, 60 do
		w:frame()
		t.eq(strength(w, unit), 1)
	end

	looks(w, 1)
	put(w, unit, BACK)
	looks(w, 2)
	t.eq(strength(w, unit), 1, "two looks")
	looks(w, 1)
	t.ok(strength(w, unit) < 1, "three")
end)

test("a new enemy, and one that comes within 26 m, is faded after its first look if it is covered then, on the host and a client", function(t)
	for _, is_server in ipairs({ true, false }) do
		for _, case in ipairs({ "new", "far" }) do
			for phase = 0, 12, 3 do
				for _, place in ipairs({ { 0, 19, 0 }, { 4, 19, 0 } }) do
					local where = string.format("%s, %s, %d frames, %s m aside", is_server and "host" or "client", case, phase, place[1])
					local w = world(t, { is_server = is_server })
					local unit

					w:spawn({ position = { 0, 17, 0 }, features = NO_BAR })

					if case == "far" then
						unit = w:spawn({ position = { 0, 27, 0 } })
					end

					w:create_hud()
					w:run(1)
					looks(w, 1)
					w:frames(phase)

					if case == "far" then
						t.eq(w:entry(unit).cov, false, where)
						put(w, unit, place)
					else
						unit = w:spawn({ position = place })
					end

					-- A teammate hits it at once, so that its healthbar comes up before the look or after it.
					w:hit(unit, 100)
					looks(w, 1)
					t.eq(w:entry(unit).cov, place[1] == 0, where)
					w:run(0.35)
					t.near(strength(w, unit), place[1] == 0 and OPACITY or 1, 1e-12, where)
				end
			end
		end
	end
end)

test("nine healthbars side by side stay in full with the fly swarm before them, and would not if it were a body", function(t)
	for _, distance in ipairs({ 5, 3, 2, 1.5 }) do
		local swarm = { name = "nurgle_flies", base_height = 3.6, size_variation_range = { 1.04, 1.04 }, tags = { minion = true },
			is_untargetable = true, hit_zone_weakspot_types = {} }
		local w = world(t)
		local units = {}

		local function faded()
			local n = 0

			for i = 1, 9 do
				n = n + (strength(w, units[i]) < 1 and 1 or 0)
			end

			return n
		end

		w:spawn({ position = { 0, distance, 0 }, breed = swarm, features = distance ~= 3 and NO_BAR or nil })

		for i = 1, 9 do
			units[i] = w:spawn({ position = { (i - 5) * 0.8, 12, 0 } })
		end

		w:create_hud()

		for i = 1, 9 do
			show(w, units[i])
		end

		w:run(3)
		t.eq(faded(), 0, distance .. " m away")
		swarm.is_untargetable = nil
		w:run(1.5)
		t.ok(faded() >= 3, distance .. " m away, as a body")
	end
end)

test("a candidate that was covered, out of view for a while and comes back free shows its healthbar in full, also when the HUD was hidden meanwhile", function(t)
	for _, hidden in ipairs({ false, true }) do
		local w = world(t)

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local unit = w:spawn({ position = copy(BACK) })

		w:create_hud()
		w:run(1)
		t.eq(w:entry(unit).ri, 0, "a candidate")
		t.eq(w:entry(unit).cov, true, "covered")
		w:look(2.5, 0)
		put(w, unit, SIDE)

		if hidden then
			-- The one look after it does not see the enemy.
			local hud = w.hud

			w.hud = nil
			w:run(1.5)
			w.hud = hud
			t.eq(looked(w), true)
		else
			w:run(1)
			looks(w, 1)
		end

		-- Back between two looks, with a teammate's hit in the same frame.
		w:look(0, 0)

		for i, value in ipairs(first_strengths(w, unit, nil, 20)) do
			t.eq(value, 1, (hidden and "hidden" or "shown") .. ", frame " .. i)
		end
	end
end)

test("a dying enemy's healthbar keeps what it had, covered or not; the player's killing blow brings it back", function(t)
	local function killed(place, hit, options)
		local w, unit = pair(t, place, { settings = { post_kill_display_duration = 3 }, is_server = options and options.is_server })

		w:run(1)

		if hit then
			w:report(unit, hit)
		end

		w:kill(unit)
		-- The other place: whatever happens around the body.
		put(w, unit, place == BACK and SIDE or BACK)

		return w, unit
	end

	for _, is_server in ipairs({ true, false }) do
		local options = { is_server = is_server }

		for _, case in ipairs({ { BACK, OPACITY }, { SIDE, 1 }, { BACK, OPACITY, { attacker = "teammate" } } }) do
			local w, unit = killed(case[1], case[3], options)

			for frame = 1, 150 do
				w:frame()
				t.eq(w:entry(unit).dying, true)
				t.near(strength(w, unit), case[2], 1e-12, "frame " .. frame)
			end
		end

		local w, unit = killed(BACK, { attacker = "player", attack_type = "melee", result = "died" }, options)

		w:frame()
		t.near(strength(w, unit), OPACITY + (1 - OPACITY) / 18, 1e-9, "the killing blow's frame")
		w:run(0.3)
		t.eq(strength(w, unit), 1)
		w:run(2)
		t.eq(strength(w, unit), 1)
	end

	-- Halfway through a fade it goes on to its end.
	local w, unit = pair(t, SIDE, { settings = { post_kill_display_duration = 3 } })

	put(w, unit, BACK)
	looks(w, 3)
	w:run(0.1)
	w:kill(unit)
	t.ok(strength(w, unit) > OPACITY + 0.1)
	w:run(0.5)
	t.near(strength(w, unit), OPACITY, 1e-12)

	-- One no longer stands in the way of others from its death on.
	local w, unit, front = pair(t, BACK)

	w:run(1)
	w:kill(front)
	looks(w, 1)
	w:run(0.4)
	t.eq(strength(w, unit), 1)
end)

test("a candidate that was covered and is killed by a teammate long after, in the open and out of view, shows its healthbar in full", function(t)
	for _, is_server in ipairs({ true, false }) do
		local w = world(t, { is_server = is_server, settings = { post_kill_display_duration = 3 } })

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local unit = w:spawn({ position = copy(BACK) })

		w:create_hud()
		w:run(1)
		t.eq(w:entry(unit).ri, 0, "a candidate")
		t.eq(w:entry(unit).cov, true, "covered")
		-- The player turns away; later it stands in the open and dies there.
		w:look(2.5, 0)
		put(w, unit, SIDE)
		w:run(5)
		w:report(unit, { attacker = "teammate", attack_type = "ranged", result = "died" })
		w:kill(unit)
		w:frame()
		w:look(0, 0)

		local n = 0

		for _ = 1, 60 do
			w:frame()

			local e = w:entry(unit)

			if e.los * e.vis > 0 then
				n = n + 1
				t.eq(strength(w, unit), 1, "frame " .. n)
			end
		end

		t.ok(n > 40, n .. " frames")
	end
end)

test("a covered enemy killed before its healthbar showed: faded, but in full if the player killed it", function(t)
	for _, is_server in ipairs({ true, false }) do
		for _, own in ipairs({ false, true }) do
			local w = world(t, { is_server = is_server, settings = { post_kill_display_duration = 3 } })

			w:spawn({ position = copy(FRONT), features = NO_BAR })

			local unit = w:spawn({ position = copy(BACK) })

			w:create_hud()
			w:run(1)
			w:report(unit, { attacker = own and "player" or "teammate", attack_type = "ranged", result = "died" })
			w:kill(unit)

			local n = 0

			for _ = 1, 30 do
				w:frame()

				local e = w:entry(unit)

				if e.los * e.vis > 0 then
					n = n + 1
					t.near(strength(w, unit), own and 1 or OPACITY, 1e-12, "frame " .. n)
				end
			end

			t.ok(n > 20, n .. " frames")
		end
	end
end)

test("an entry that is used again for another enemy starts afresh, also under the same handle and between two looks", function(t)
	local w, unit, front = pair(t, BACK)

	w:run(1)
	w:hit(unit, 5, { attacker = "player", attack_type = "melee" })
	w:run(0.1)

	local e = w:entry(unit)
	local gen = e.gen

	-- The unit goes; the next enemy gets its entry, faded or hit as it was.
	w:delete(unit)
	w:frame()
	t.eq(e.gen, gen + 1, "released")
	t.same({ e.cov, e.cov_p, e.cov_run, e.cov_look, e.own_t < -100 }, { false, 0, 0, -1, true })

	local other = w:spawn({ position = copy(SIDE) })

	t.eq(w:entry(other), e, "the same entry")
	show(w, other)
	t.eq(strength(w, other), 1, "in full")
	looks(w, 1)
	put(w, other, BACK)
	looks(w, 3)
	w:run(0.3)
	t.near(strength(w, other), OPACITY, 1e-12, "faded in the usual time: the hit was on the one before")

	-- The same handle names another enemy, which is free.
	w:spawn({ unit = other, position = copy(SIDE) })
	show(w, other)
	t.eq(strength(w, other), 1)
	t.ok(front)
end)

test("enemies deleted or turned into others between two looks, in the look's own frame and by the hundred, raise nothing and leave no unit behind", function(t)
	local w = world(t)
	local random = generator(99)
	local units = {}

	w:create_hud()

	for i = 1, 40 do
		units[i] = w:spawn({ position = { random(-3, 3), random(3, 20), 0 } })
	end

	for _ = 1, 600 do
		local i = math.floor(random(1, #units + 1))

		if random(0, 1) < 0.5 then
			w:delete(units[i])
			units[i] = w:spawn({ position = { random(-3, 3), random(3, 20), 0 }, unit = random(0, 1) < 0.3 and units[i] or nil })
		else
			w:hit(units[i], 5)
		end

		w:frame()
	end

	-- The look's own lists: no entry stays in them.
	local st = w.runtime.cover

	for i, e in ipairs(st.entry) do
		t.eq(e, false, "entry " .. i)
	end

	t.ok(st.look > 40)
end)

test("a HUD rebuild and a new game session, whose clock starts over: everything starts afresh and the looks go on", function(t)
	local w, unit = pair(t, BACK)

	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	w:destroy_hud()
	w:frame()
	w:create_hud()
	show(w, unit)
	t.eq(strength(w, unit), 1, "a new entry")
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12, "faded in the new HUD")

	-- Another session: the clock is back at 0.
	w:hit(unit, 5, { attacker = "player", attack_type = "melee" })
	w:frame()
	w:destroy_hud()
	w.t = 0
	w:create_hud()
	show(w, unit)

	local n = 0

	for _ = 1, 60 do
		n = n + (looked(w) and 1 or 0)
	end

	t.ok(n >= 4, n .. " looks in a second")
	t.near(strength(w, unit), OPACITY, 1e-12)
end)

-- ---------------------------------------------------------------------------
-- What may be missing
-- ---------------------------------------------------------------------------

test("without a camera, the extension manager, the side system, the side or its list nothing fades and nothing is raised; one warning, and none for the camera",
	function(t)
	local function without(take, warnings, where)
		local w = world(t)

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local unit = w:spawn({ position = copy(BACK) })

		w:create_hud()

		local give_back = take(w)

		w:hit(unit, 100)
		w:run(2)
		t.eq(w:entry(unit).cov, false, where)
		t.eq(w:entry(unit).cov_p, 0, where)
		t.eq(w:entry(unit).alpha, w:entry(unit).los * w:entry(unit).vis, where)
		t.eq(#w.warnings, warnings, where)
		give_back()
		w:hit(unit, 100)
		w:run(2)
		t.near(strength(w, unit), OPACITY, 1e-12, where .. ": back")
		t.eq(#w.warnings, warnings, where)

		return w
	end

	without(function(w)
		local camera = w.camera

		w.camera = nil

		return function()
			w.camera = camera
		end
	end, 0, "no camera")

	without(function(w)
		local state = w.G.Managers.state
		local extension = state.extension

		state.extension = nil

		return function()
			state.extension = extension
		end
	end, 1, "no extension manager")

	local w = without(function(w)
		local side_system = w.systems.side_system

		w.systems.side_system = nil

		return function()
			w.systems.side_system = side_system
		end
	end, 1, "no side system")

	t.ok(w.warnings[1]:find("Healthbars", 1, true) and w.warnings[1]:find("fade", 1, true), w.warnings[1])

	for _, name in ipairs({ "side", "list" }) do
		without(function(w)
			local side_system = w.systems.side_system

			w.systems.side_system = {
				get_side_from_name = function()
					return name == "list" and {
						relation_units = function() end,
					} or nil
				end,
			}

			return function()
				w.systems.side_system = side_system
			end
		end, 1, "no " .. name)
	end
end)

test("with the camera or the enemies' list gone for half a second no look is taken: faded healthbars stay as they are, full ones too, and looks in a row go on", function(t)
	for _, what in ipairs({ "camera", "side_system" }) do
		local w = world(t)
		local holder = what == "camera" and w or w.systems

		w:spawn({ position = copy(FRONT), features = NO_BAR })

		local faded = w:spawn({ position = copy(BACK) })
		local other = w:spawn({ position = copy(SIDE) })

		w:create_hud()
		show(w, faded)
		show(w, other)
		w:run(1)

		-- The second one has two covered looks, then the thing is gone.
		put(w, other, { 0, 12, 0 })
		looks(w, 2)

		local kept, look = holder[what], w.runtime.cover.look

		holder[what] = nil

		for _ = 1, 30 do
			w:frame()
			t.near(strength(w, faded), OPACITY, 1e-12, what)
			t.eq(strength(w, other), 1, what)
		end

		t.eq(w.runtime.cover.look, look, what)
		holder[what] = kept
		looks(w, 1)
		t.eq(w:entry(other).cov, true, what .. ": the third in a row")
		t.near(strength(w, faded), OPACITY, 1e-12, what)
	end
end)

test("without the smart tag system, or the tag extension on an enemy, covered enemies fade as untagged ones", function(t)
	local w, unit = pair(t, SIDE)

	w.systems.smart_tag_system = nil
	put(w, unit, BACK)
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)

	w, unit = pair(t, SIDE)
	t.eq(w.tag_ids[unit], nil)
	put(w, unit, BACK)
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	w:tag(unit, false)
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12, "an empty list")
end)

test("an enemy in the side's list without unit data, not alive or without health covers nobody and raises nothing", function(t)
	for _, case in ipairs({ "unit data", "breed", "alive", "health" }) do
		local w, unit, front = pair(t, BACK)

		w:run(1)
		t.near(strength(w, unit), OPACITY, 1e-12, case)

		if case == "unit data" then
			w.env.units[front].unit_data_system = nil
		elseif case == "breed" then
			w.units[front].unit_data.breed = function() end
		elseif case == "alive" then
			w.G.ALIVE[front] = nil
		else
			w.G.HEALTH_ALIVE[front] = nil
		end

		w:run(1)
		t.eq(strength(w, unit), 1, case)
	end

	-- One with a healthbar has its breed from the entry.
	local w, unit = pair(t, BACK)

	w.env.units[unit].unit_data_system = nil
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
end)

test("enemies without a healthbar, candidates and enemies with one all cover the ones behind them", function(t)
	for _, case in ipairs({ "none", "candidate", "healthbar" }) do
		local w = world(t)
		local front = w:spawn({ position = copy(FRONT), features = case == "none" and NO_BAR or nil })
		local unit = w:spawn({ position = copy(BACK) })

		w:create_hud()

		if case == "healthbar" then
			show(w, front)
		end

		t.eq(w:entry(front) ~= nil, case ~= "none")
		show(w, unit)
		w:run(1)
		t.near(strength(w, unit), OPACITY, 1e-12, case)

		if case == "healthbar" then
			t.eq(strength(w, front), 1, "the one in front")
		end
	end
end)

-- ---------------------------------------------------------------------------
-- The setting
-- ---------------------------------------------------------------------------

-- A crowd in a file and beside it, hit now and then, in a world with `settings`; frame(i) runs its i-th frame.
local function small_fight(t, settings, options)
	options = options or {}
	options.settings = settings

	local w = world(t, options)
	local units = {}

	for i = 1, 12 do
		units[i] = w:spawn({ position = { (i % 3 - 1) * 0.3, 4 + i * 1.3, 0 }, breed = options.breed })
	end

	w:create_hud()

	return w, units, function(i)
		if i % 7 == 0 then
			w:hit(units[i / 7 % 12 + 1], 30, { attacker = i % 5 == 0 and "player" or "teammate", attack_type = "ranged" })
		end

		w:frame()
	end
end

test("with the setting off, unset or anything but true, no function of the module runs in a frame, no engine call or system lookup is added, and each alpha is los * vis",
	function(t)
	local function run(value, absent)
		local settings = { fade_covered_healthbars = value }
		local w, _, frame = small_fight(t, settings)

		if absent then
			w.env.settings.fade_covered_healthbars = nil
			save(w, "covered_healthbar_opacity", nil)
		end

		t.eq(w.runtime.cfg.cover_opacity, false, tostring(value))

		local ran = 0

		debug.sethook(function()
			if debug.getinfo(2, "S").source:find("HealthbarsCover.lua", 1, true) then
				ran = ran + 1
			end
		end, "c")

		local ok, message = pcall(function()
			for i = 1, 300 do
				frame(i)
			end
		end)

		debug.sethook()

		if not ok then
			error(message, 0)
		end

		return w, ran
	end

	for _, value in ipairs({ false, "true", 1 }) do
		local w, ran = run(value)

		t.eq(ran, 0, "functions of the module")
		t.ok(w.st.n_recs > 5)

		for i = 1, w.st.n_recs do
			local e = w.st.recs[i]

			t.eq(e.alpha, e.los * e.vis)
		end

		for _, name in ipairs({ "Camera.vertical_fov", "Quaternion.right", "Quaternion.up" }) do
			t.eq(w.counts[name], nil, name)
		end

		t.eq(w.system_calls.side_system, nil)
		t.eq(w.system_calls.smart_tag_system, nil)
	end

	local _, ran = run(false, true)

	t.eq(ran, 0, "unset")

	-- The hook does see them with it on.
	local w, _, frame = small_fight(t, {})
	local seen = 0

	debug.sethook(function()
		if debug.getinfo(2, "S").source:find("HealthbarsCover.lua", 1, true) then
			seen = seen + 1
		end
	end, "c")
	frame(1)
	debug.sethook()
	t.ok(seen > 0 and w.counts["Camera.vertical_fov"] == 1 and w.system_calls.side_system == 1 and
		w.system_calls.smart_tag_system == 1, "with it on")
end)

test("turned off while healthbars are faded: all in full in the next frame; turned on again they fade by the usual rules", function(t)
	local w, unit = pair(t, BACK)

	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)
	save(w, "fade_covered_healthbars", false)

	for _ = 1, 100 do
		w:frame()
		t.eq(w:entry(unit).alpha, w:entry(unit).los * w:entry(unit).vis)
	end

	save(w, "fade_covered_healthbars", true)
	w:run(1)
	t.near(strength(w, unit), OPACITY, 1e-12)

	-- An own hit from the time it was off counts.
	save(w, "fade_covered_healthbars", false)
	w:run(1.5)
	w:hit(unit, 5, { attacker = "player", attack_type = "melee" })
	w:run(1)
	save(w, "fade_covered_healthbars", true)
	w:run(1.9)
	t.eq(strength(w, unit), 1)
	w:run(1.1)
	t.near(strength(w, unit), OPACITY, 1e-12)

	-- A free enemy's stays full through it all.
	w, unit = pair(t, SIDE)

	for _, on in ipairs({ false, true, false, true }) do
		save(w, "fade_covered_healthbars", on)

		for _ = 1, 30 do
			w:frame()
			t.eq(strength(w, unit), 1)
		end
	end
end)

test("the opacity while healthbars are faded: the next frame has it; 0 draws nothing of the enemy, 90 most; values out of range or of another type give the nearest or 40",
	function(t)
	local w, unit = pair(t, BACK)

	w:run(1)

	for _, case in ipairs({ { 0, 0 }, { 90, 0.9 }, { 5, 0.05 }, { 62.5, 0.625 }, { -20, 0 }, { 100, 0.9 }, { 1e9, 0.9 }, { "50", 0.4 },
		{ true, 0.4 }, { {}, 0.4 }, { false, 0.4 }, { 40, 0.4 }, { nil, 0.4 } }) do
		save(w, "covered_healthbar_opacity", case[1])
		w:clear_counts()
		w:frame()
		t.near(strength(w, unit), case[2], 1e-12, tostring(case[1]))
		t.eq(#w.draws > 0, case[2] > 0, tostring(case[1]) .. ": drawn")
	end

	-- At 0 the enemy stays in the draw's list, so its line of sight goes on, and it comes back as any other.
	save(w, "covered_healthbar_opacity", 0)
	w:run(1)
	t.eq(w:entry(unit).in_view, true)
	t.eq(w.runtime.drawing.n_seen, 1)
	put(w, unit, SIDE)
	looks(w, 1)
	w:run(0.4)
	t.eq(strength(w, unit), 1)
	w:clear_counts()
	w:frame()
	t.ok(#w.draws > 0)
end)

-- ---------------------------------------------------------------------------
-- Everything of an enemy fades together
-- ---------------------------------------------------------------------------

local LABEL_BREED = { name = "renegade_berzerker", base_height = 1.9, tags = { elite = true }, armor_type = "armored",
	hit_zone_weakspot_types = {} }

test("bar, end cap, shield, numbers, DPS report, label and indicators fade together, by the same share, in every display; nothing else of the drawing changes",
	function(t)
	local ALL = { show_bar = true, show_damage_numbers = true, show_armour_type = true, show_dps = true, bleed = true,
		skullcrusher = true, post_kill_display_duration = 3, dps_report_duration = 3, outlined_numbers = "full_edge" }
	local kinds = {}

	-- Two worlds, the setting on in one, with the same enemies, hits and frames.
	local function twins(settings, options, where)
		local worlds, units = {}, {}

		for k = 1, 2 do
			local own = { fade_covered_healthbars = k == 1 }

			for id, value in pairs(ALL) do
				own[id] = value
			end

			for id, value in pairs(settings) do
				own[id] = value
			end

			local w = world(t, { is_server = options.is_server ~= false, settings = own, buffs = true,
				game_mode = options.full_debug and "shooting_range" or nil,
				localize = { loc_weapon_stats_display_armored = "Flak Armour" },
				features = { show_dots = true, show_debuffs = true, show_damage_numbers = true, show_info_label = true } })
			local list = {}

			w.env.mod._psykhanium_full_debug_display = options.full_debug or nil
			list[1] = w:spawn({ position = copy(FRONT), breed = LABEL_BREED })
			list[2] = w:spawn({ position = copy(BACK), breed = LABEL_BREED, shield = { 100, 100 } })
			list[3] = w:spawn({ position = copy(SIDE), breed = LABEL_BREED })

			if options.own_width then
				w.unit_features[list[2]].width_percent = options.own_width
			end

			w:create_hud()

			for i = 1, 3 do
				w:hit(list[i], 100 * i)
				w:add_buff(list[i], "bleed", i)
				w:add_buff(list[i], "increase_damage_received_while_staggered", 2)
			end

			worlds[k], units[k] = w, list
		end

		local on, off = worlds[1], worlds[2]
		local covered = units[1][2]
		local faded, drawn = 0, 0

		for frame = 1, 200 do
			for k = 1, 2 do
				local w = worlds[k]

				w:clear_counts()

				if frame % 40 == 0 then
					w:hit(units[k][2], 30)
					w:add_buff(units[k][2], "bleed", 1)
				end

				if frame == 120 then
					w:kill(units[k][2])
				end

				w:frame()
			end

			t.eq(#on.draws, #off.draws, where .. ", frame " .. frame)

			local share = on:entry(covered) and on:entry(covered).los * on:entry(covered).vis > 0 and strength(on, covered) or 1

			faded = faded + (share == OPACITY and 1 or 0)

			for i, d in ipairs(on.draws) do
				local other = off.draws[i]
				local what = string.format("%s, frame %d, draw %d (%s)", where, frame, i, d.kind)

				t.same(d.pos, other.pos, what)
				t.same(d.size, other.size, what)
				t.eq(d.text, other.text, what)
				t.eq(d.material, other.material, what)
				t.same({ d.color[2], d.color[3], d.color[4] }, { other.color[2], other.color[3], other.color[4] }, what)

				-- The black copies behind an outlined number have the square of its alpha.
				local alpha = d.color[1] / other.color[1]
				local copies = d.kind == "text" and d.color[2] + d.color[3] + d.color[4] == 0

				if math.abs(alpha - 1) > 1e-9 then
					t.near(alpha, copies and share * share or share, 1e-6, what)
					drawn = drawn + 1

					local kind = d.kind == "bitmap" and d.material or d.kind

					kinds[kind] = (kinds[kind] or 0) + 1
				end
			end
		end

		t.ok(faded > 50, where .. ": " .. faded .. " frames faded")
		t.ok(drawn > (options.least or 200), where .. ": " .. drawn .. " draws faded")
	end

	twins({}, {}, "all on, host")
	twins({}, { is_server = false }, "all on, client")
	twins({ show_bar = false }, {}, "no bars")
	twins({ show_damage_numbers = false, show_armour_type = false, show_dps = false }, {}, "bars and indicators")
	twins({ show_bar = false, show_damage_numbers = false, show_armour_type = false, show_dps = false }, { least = 100 },
		"indicators alone")
	twins({ bleed = false, skullcrusher = false }, {}, "no indicators")
	twins({}, { own_width = 60 }, "an own width")
	twins({ healthbar_width_scale = 150 }, {}, "wide bars")
	twins({}, { full_debug = true }, "full debug")
	twins({ outlined_numbers = "soft_shadow" }, {}, "soft shadow")

	local n = 0

	for _ in pairs(kinds) do
		n = n + 1
	end

	-- Rects (the bar, the shield), texts, the end cap, two icons and the edge's or shadow's material.
	t.ok(kinds.rect and kinds.text and n >= 5, n .. " kinds of draws")
end)

-- ---------------------------------------------------------------------------
-- Random fights against the reference
-- ---------------------------------------------------------------------------

test("random fights: after every frame each healthbar's alpha is what a second writing of the rules gives", function(t)
	local Ref = reference(t)
	local tally = { frames = 0, compared = 0, faded = 0, between = 0, gaps = 0, own = 0, dying = 0, rebuilt = 0, looks = 0,
		even = 0, alone = 0, untargetable = 0 }
	local ops = { "own", "own", "other", "other", "other", "dot", "tag", "kill", "own_kill", "delete", "spawn", "spawn", "handle",
		"wall", "bigger", "screen", "hud", "off", "opacity", "none", "none", "none" }

	for seed = 1, 12 do
		local random = generator(seed * 7919)
		local w = world(t, { is_server = seed % 2 == 0, settings = { post_kill_display_duration = seed % 3 },
			logic = t.Env.game_source() and "game" or nil })
		local model = Ref.model(w)
		local units, speed = {}, {}
		local opacity, off_until = OPACITY, 0

		local function pick(list)
			return list[math.floor(random(1, #list + 1))]
		end

		local function spawn(unit)
			local breed = pick(BREEDS)

			unit = w:spawn({ unit = unit, breed = breed, position = { random(-4, 4), random(2, 27), random(-0.3, 0.3) },
				features = random(0, 1) < 0.25 and NO_BAR or nil })
			speed[unit] = { random(-1, 1), random(-1.5, 1.5) }

			return unit
		end

		w:create_hud()

		for i = 1, 15 + 3 * seed do
			units[i] = spawn()
		end

		for frame = 1, 900 do
			local dt = frame % 211 == 0 and 0.7 or frame % 397 == 0 and 2 or 1 / pick({ 30, 60, 60, 144 })
			local where = string.format("fight %d, frame %d", seed, frame)
			local index = math.floor(random(1, #units + 1))
			local unit = units[index]
			local op = pick(ops)
			local alive = w.G.HEALTH_ALIVE[unit]

			for _, u in ipairs(units) do
				local p, v = w.positions[u], speed[u]

				p[1], p[2] = p[1] + v[1] * dt, p[2] + v[2] * dt

				if math.abs(p[1]) > 5 then
					v[1] = -v[1]
				end

				if p[2] < 1 or p[2] > 27 then
					v[2] = -v[2]
				end
			end

			-- The camera sweeps; now and then it turns away.
			w:look(math.sin(w.t * 0.5) * 0.4 + (frame % 300 > 280 and 2.5 or 0), math.sin(w.t * 0.3) * 0.2, 1.1 + 0.2 * math.sin(w.t))

			if op == "own" and alive then
				w:hit(unit, 5, { attacker = "player", attack_type = pick({ "melee", "ranged" }) })
				model:hit(unit)
				tally.own = tally.own + 1
			elseif op == "other" and alive then
				w:hit(unit, 5, { attacker = pick({ "teammate", "companion" }), attack_type = pick({ "melee", "ranged", "explosion" }) })
			elseif op == "dot" and alive then
				w:hit(unit, 5, { attacker = "player", attack_type = "buff" })
			elseif op == "tag" then
				w:tag(unit, not (w.tag_ids[unit] and w.tag_ids[unit][1]))
			elseif op == "kill" and alive then
				w:kill(unit)
			elseif op == "own_kill" and alive then
				w:report(unit, { attacker = "player", attack_type = "melee", result = "died" })
				model:hit(unit)
				w:kill(unit)
			elseif op == "delete" and #units > 8 then
				w:delete(unit)
				table.remove(units, index)
			elseif op == "spawn" and #units < 60 then
				units[#units + 1] = spawn()
			elseif op == "handle" and #model.hits == 0 then
				spawn(unit)
			elseif op == "wall" then
				w.blocked[unit] = not w.blocked[unit] or nil
			elseif op == "screen" and random(0, 1) < 0.2 then
				local screen = pick(SCREENS)

				w:set_resolution(screen[1], screen[2])
			elseif op == "hud" and random(0, 1) < 0.1 then
				w:destroy_hud()
				w:create_hud()
				model.hits = {}
				tally.rebuilt = tally.rebuilt + 1
			elseif op == "off" and random(0, 1) < 0.2 and w.t > off_until then
				off_until = w.t + pick({ 0.1, 0.5, 1.5 })
				save(w, "fade_covered_healthbars", false)
			elseif op == "opacity" then
				opacity = pick({ 0, 0.05, 0.4, 0.9 })
				save(w, "covered_healthbar_opacity", opacity * 100)
			end

			if not w.runtime.cfg.cover_opacity and w.t >= off_until then
				save(w, "fade_covered_healthbars", true)
			end

			local before = w.runtime.cover.look

			model:before_frame()
			w:frame(dt)

			local on = w.runtime.cfg.cover_opacity and opacity
			local looks_before = model.looks
			local expected = model:after_frame(dt, on)

			t.eq(w.runtime.cover.look - before, model.looks - looks_before, where .. ": the look")

			for e, alpha in pairs(expected) do
				t.near(e.alpha, alpha, 1e-9, where .. ", " .. e.unit)
				tally.compared = tally.compared + 1

				local s = model.state[e]

				if on and s then
					tally.untargetable = tally.untargetable + (w.units[e.unit].breed.is_untargetable and 1 or 0)
					tally.faded = tally.faded + (s.p == 1 and 1 or 0)
					tally.between = tally.between + (s.p > 0 and s.p < 1 and 1 or 0)
					tally.dying = tally.dying + (e.dying and s.p > 0 and 1 or 0)
				end
			end

			tally.frames = tally.frames + 1
		end

		tally.looks, tally.even = tally.looks + model.looks, tally.even + model.even
		tally.gaps, tally.alone = tally.gaps + model.gaps, tally.alone + model.alone
	end

	local reached = {}

	for name, n in pairs(tally) do
		reached[#reached + 1] = n .. " " .. name
	end

	table.sort(reached)
	reached = table.concat(reached, ", ")

	t.ok(tally.compared > 50000 and tally.faded > 3000 and tally.between > 2000 and tally.dying > 200 and tally.own > 500 and
		tally.rebuilt > 5 and tally.looks > 700 and tally.gaps > 20 and tally.alone > 200 and
		tally.untargetable > 1000 and tally.even < tally.compared / 100, reached)
end)

return tests
