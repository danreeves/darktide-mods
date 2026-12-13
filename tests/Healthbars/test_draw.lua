-- HealthbarsDraw.lua: where each record's bar goes on screen and the calls that draw it. These tests
-- drive it with small engine stand-ins and check the rules one by one. The last test runs the
-- bench's parity.lua, which draws the same bars through the game's own world-marker element and
-- compares every call; it needs a copy of the game's source (HB_GAME_SOURCE, see README.md).

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local CAP = "content/ui/materials/bars/simple/end"
local RENDER_PASS_LAYER = 64

local tests = {}

local function test(name, fn)
	tests[#tests + 1] = { name, fn }
end

-- Engine stand-ins. A pinhole camera at `camera.pos` looking along +y, 1920 x 1080 with a 90 degree
-- horizontal view and its near plane at `camera.near`, screen y growing upwards as world markers
-- read it; units are tables with a position and a head node (index 7) 1.6 m up, or only their root
-- (index 1) when `head` is false; an index the unit has no node for is an error. Every call is
-- counted by name, and the draw calls are kept with copies of their arguments.
local function engine(env)
	local G = env.G
	local e = { counts = {}, draws = {} }
	local counts = e.counts

	local function count(name)
		counts[name] = (counts[name] or 0) + 1
	end

	local function copy(v)
		return { v[1], v[2], v[3], v[4] }
	end

	e.camera = { pos = { 0, 0, 2 }, near = 0.1 }

	local function project(camera, p)
		local dx, dy, dz = p[1] - camera.pos[1], p[2] - camera.pos[2], p[3] - camera.pos[3]

		return 960 + 960 * dx / dy, 540 + 960 * dz / dy, dy
	end

	e.deps = {
		Gui2_rect = function(gui, position, size, options)
			count("Gui2.rect")
			e.draws[#e.draws + 1] = { kind = "rect", gui = gui, pos = copy(position), size = copy(size),
				color = copy(options.color), snap = options.snap_pixel_positions, render_pass = options.render_pass,
				options = options }
		end,
		Gui2_bitmap = function(gui, material, flags, position, size, options)
			count("Gui2.bitmap")
			e.draws[#e.draws + 1] = { kind = "bitmap", gui = gui, material = material, flags = flags,
				pos = copy(position), size = copy(size), color = copy(options.color),
				snap = options.snap_pixel_positions, render_pass = options.render_pass, options = options }
		end,
		Color_create = function(a, r, g, b)
			count("Color.create")

			return { a, r, g, b }
		end,
		Vector3 = function(x, y, z)
			count("Vector3")

			return { x, y, z }
		end,
		Vector3_to_elements = function(v)
			count("Vector3.to_elements")

			return v[1], v[2], v[3]
		end,
		Unit_world_position = function(unit, node)
			count("Unit.world_position")
			assert(G.ALIVE[unit], "Unit.world_position on a unit that is not ALIVE")
			assert(node == 1 or node == 7 and unit.head, "Unit.world_position with a node the unit has not")

			return { unit.x, unit.y, unit.z + (node == 7 and 1.6 or 0) }
		end,
		Unit_has_node = function(unit, name)
			count("Unit.has_node")
			assert(G.ALIVE[unit], "Unit.has_node on a unit that is not ALIVE")

			return unit.head and name == "j_head"
		end,
		Unit_node = function(unit, name)
			count("Unit.node")
			assert(name == "j_head")

			return 7
		end,
		Camera_local_position = function(camera)
			count("Camera.local_position")

			return { camera.pos[1], camera.pos[2], camera.pos[3] }
		end,
		Camera_local_rotation = function(camera)
			count("Camera.local_rotation")

			return "rotation"
		end,
		Quaternion_forward = function(rotation)
			count("Quaternion.forward")

			return { 0, 1, 0 }
		end,
		Camera_inside_frustum = function(camera, p)
			count("Camera.inside_frustum")

			local x, y, depth = project(camera, p)

			return (depth > camera.near and x >= 0 and x <= 1920 and y >= 0 and y <= 1080) and 1 or -1
		end,
		Camera_near_range = function(camera)
			count("Camera.near_range")

			return camera.near
		end,
		Camera_world_to_screen = function(camera, p)
			count("Camera.world_to_screen")

			local x, y = project(camera, p)

			return { x, y, 0 }
		end,
		RENDER_PASS_LAYER = RENDER_PASS_LAYER,
		bor = G.bit.bor,
		resolution = { scale = 1, inverse_scale = 1, width = 1920, height = 1080 },
		new_array = function(n)
			return G.table.new(n, 0)
		end,
	}

	return e
end

local function new_draw(t)
	-- The game's background colour (ui_hud_settings.lua:70-75).
	local env = t.Env.new({ modules = { ["scripts/settings/ui/ui_hud_settings"] = { color_tint_0 = { 150, 0, 0, 0 } } } })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	local template = env:load(MOD_DIR .. "HealthbarMarker.lua")
	local Draw = env:load(MOD_DIR .. "HealthbarsDraw.lua")
	local e = engine(env)

	e.deps.template = template

	local st = Draw.new(e.deps)

	return Draw, st, e, env, template
end

-- HM's bar geometry for health fraction fh and ghost fraction fg (HealthbarMarker.lua, update
-- function), as HealthbarsRecords.lua keeps it on a record.
local function geometry(rec, fh, fg)
	local w_h = 120 * fh
	local w_g = math.max(120 * fg - w_h, 0)
	local w_b = math.max(math.max(120 - w_g - w_h, 0) - 2, 0)

	rec.w_h, rec.w_g, rec.off_g, rec.w_b, rec.off_b = w_h, w_g, -60 + w_h, w_b, -60 + 120 - w_b
	rec.off_cap = -(120 - 120 * fh) + 6 + math.abs(-60)

	return rec
end

local next_unit = 0

-- A record whose anchor (head + 0.4) is at (x, y, z), full health unless fields say otherwise.
local function record(env, x, y, z, fields)
	next_unit = next_unit + 1

	local unit = { name = "enemy_" .. next_unit, x = x, y = y, z = z - 2, head = true }

	env.G.ALIVE[unit] = true

	local rec = geometry({
		unit = unit, node = 0, vis = 1, alpha = 1, bar_on = true, w_s = 0, in_view = false, ax = 0, ay = 0, az = 0,
		d2 = 0,
	}, 1, 1)

	for k, v in pairs(fields or {}) do
		rec[k] = v
	end

	return rec
end

local function renderer(fields)
	local ui_renderer = { gui = "hud gui", alpha_multiplier = 1, color_intensity_multiplier = 1 }

	for k, v in pairs(fields or {}) do
		ui_renderer[k] = v
	end

	return ui_renderer
end

local function settings(fields)
	local render_settings = { scale = 1, inverse_scale = 1, start_layer = 0 }

	for k, v in pairs(fields or {}) do
		render_settings[k] = v
	end

	return render_settings
end

local function draw(Draw, st, e, recs, ui_renderer, render_settings)
	e.draws = {}

	return Draw.draw(st, recs, #recs, e.camera, ui_renderer or renderer(), render_settings or settings())
end

local function near(t, actual, expected, what)
	for i = 1, #expected do
		t.near(actual[i], expected[i], 1e-9, what .. "[" .. i .. "]")
	end
end

-- ---------------------------------------------------------------------------
-- The bar
-- ---------------------------------------------------------------------------

test("a full bar: the fill and the end cap, where the marker widget puts them", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)

	t.eq(draw(Draw, st, e, { rec }), 1)
	t.eq(#e.draws, 2, "no background or ghost 0 px wide")

	local fill, cap = e.draws[1], e.draws[2]

	-- Pixel (960, 540); fill at -60, -3 (centred 6 high), layer 3 + 3; cap right-aligned at
	-- -12 + 66, -9 (centred 18 high), layer 3 + 4.
	t.eq(fill.kind, "rect")
	t.eq(fill.gui, "hud gui")
	t.same(fill.pos, { 900, 537, 6 })
	t.same(fill.size, { 120, 6, 0 })
	t.same(fill.color, { 255, 220, 20, 20 })
	t.eq(fill.snap, false)
	t.eq(fill.render_pass, nil)
	t.eq(cap.kind, "bitmap")
	t.eq(cap.material, CAP)
	t.eq(cap.flags, 0)
	t.same(cap.pos, { 1014, 531, 7 })
	t.same(cap.size, { 12, 18, 0 })
	t.same(cap.color, { 255, 255, 255, 255 })
	t.eq(rec.in_view, true)
end)

test("a damaged bar with a ghost and a shield: background, ghost, fill, shield line and end cap", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = geometry(record(env, 0, 10, 2, { w_s = 60 }), 0.6, 0.8)

	draw(Draw, st, e, { rec })

	local d = e.draws

	t.eq(#d, 5)
	-- w_h 72, ghost 24 at 12, background 22 at 38, cap at -(120 - 72) + 66 = 18.
	t.same({ d[1].kind, d[1].pos, d[1].size, d[1].color }, { "rect", { 998, 537, 3 }, { 22, 6, 0 }, { 150, 0, 0, 0 } })
	t.same({ d[2].kind, d[2].pos, d[2].size, d[2].color }, { "rect", { 972, 537, 5 }, { 24, 6, 0 }, { 255, 220, 100, 100 } })
	t.same({ d[3].kind, d[3].pos, d[3].size, d[3].color }, { "rect", { 900, 537, 6 }, { 72, 6, 0 }, { 255, 220, 20, 20 } })
	-- The shield line 2 high, 2 above the fill's centre: (540 - 1) - 2.
	t.same({ d[4].kind, d[4].pos, d[4].size, d[4].color }, { "rect", { 900, 537, 8 }, { 60, 2, 0 }, { 255, 255, 255, 255 } })
	t.same({ d[5].kind, d[5].pos, d[5].size }, { "bitmap", { 966, 531, 7 }, { 12, 18, 0 } })
end)

test("HUD scale 1.3333: the bar scales with the HUD, its anchor stays on the projected pixel", function(t)
	local Draw, st, e, env = new_draw(t)
	local P = 1440 / 1080
	local rec = geometry(record(env, 0, 10, 2, { w_s = 120 }), 0.5, 0.5)

	draw(Draw, st, e, { rec }, renderer(), settings({ scale = P, inverse_scale = 1 / P }))

	local d = e.draws

	t.eq(#d, 4)
	-- Background: 58 wide at -60 + 120 - 58 = 2 from the anchor.
	near(t, d[1].pos, { (960 / P + 2) * P, (540 / P - 3) * P, 3 }, "background position")
	near(t, d[1].size, { 58 * P, 8, 0 }, "background size")
	near(t, d[2].pos, { (960 / P - 60) * P, (540 / P - 3) * P, 6 }, "fill position")
	near(t, d[2].size, { 60 * P, 8, 0 }, "fill size")
	near(t, d[3].size, { 160, 2 * P, 0 }, "a full shield line, 2.67 px high")
	near(t, d[4].size, { 16, 24, 0 }, "end cap")
	near(t, d[4].pos, { (960 / P - 12 + 6) * P, (540 / P - 9) * P, 7 }, "end cap position")
	t.near(d[2].pos[1], 960 - 80, 1e-9)
end)

test("the 1-px floor: a position or size above 0 and below a pixel draws at 1 px, below 0 it is not floored", function(t)
	local Draw, st, e, env = new_draw(t)
	local P = 0.75
	local rec = geometry(record(env, 0, 10, 2), 0.004, 0.004)

	Draw.begin_frame(st, renderer(), settings({ scale = P, inverse_scale = 1 / P }))

	-- Fill 0.48 wide, at x = xb - 60 = 0.5 and y = yb - 3 = 0.25.
	e.draws = {}
	Draw.bar(st, rec, 60.5 * P, 3.25 * P, 1, 0)

	local background, fill, cap = e.draws[1], e.draws[2], e.draws[3]

	t.eq(fill.kind, "rect")
	near(t, fill.pos, { 1, 1, 6 }, "fill position")
	near(t, fill.size, { 1, 4.5, 0 }, "fill size")
	-- The end cap starts at xb - 12 + off_cap = 60.5 - 12 - 119.52 + 66 < 0 and yb - 9 < 0.
	near(t, cap.pos, { (60.5 - 12 + rec.off_cap) * P, (3.25 - 9) * P, 7 }, "end cap position")
	t.ok(cap.pos[1] < 0 and cap.pos[2] < 0)
	near(t, background.size, { 117.52 * P, 4.5, 0 }, "background size")

	-- A HUD scale small enough that the heights fall below a pixel.
	Draw.begin_frame(st, renderer(), settings({ scale = 0.1, inverse_scale = 10 }))
	e.draws = {}
	Draw.bar(st, geometry(rec, 1, 1), 960, 540, 1, 0)
	near(t, e.draws[1].size, { 12, 1, 0 }, "fill")
	near(t, e.draws[2].size, { 1.2000000000000002, 1.8, 0 }, "end cap")
end)

test("alpha: HUD alpha x renderer alpha x (the record's alpha x distance fade); intensity scales RGB", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 18.75, 2, { alpha = 0.4 })

	draw(Draw, st, e, { rec }, renderer({ alpha_multiplier = 0.8, color_intensity_multiplier = 0.5 }),
		settings({ alpha_multiplier = 0.5, color_intensity_multiplier = 0.8 }))

	local fade = 0.1 + env.G.math.ease_out_quad(1 - (18.75 - 12.5) / (25 - 12.5)) * (1 - 0.1)
	local A = 0.5 * 0.8 * (0.4 * fade)
	local I = 0.8 * 0.5

	t.same(e.draws[1].color, { 255 * A, 220 * I, 20 * I, 20 * I })
	t.same(e.draws[2].color, { 255 * A, 255 * I, 255 * I, 255 * I })

	-- No alpha or intensity in the render settings counts as 1; the renderer's default is 1
	-- (ui_renderer.lua:83-86).
	draw(Draw, st, e, { record(env, 0, 10, 2) }, renderer({ alpha_multiplier = false, color_intensity_multiplier = false }),
		settings())
	t.same(e.draws[1].color, { 255, 220, 20, 20 })
end)

test("the distance fade: 1 up to 12.5 m, then the world-marker element's ease-out to 0.1 at 25 m", function(t)
	local Draw, st, e, env = new_draw(t)
	local ease = env.G.math.ease_out_quad

	-- hud_element_world_markers.lua:620-643 with HealthbarMarker.lua's fade settings.
	local function expected(distance)
		if distance > 25 then
			return 0.1
		elseif distance < 12.5 then
			return 1
		end

		return 0.1 + ease(1 - (distance - 12.5) / (25 - 12.5)) * (1 - 0.1)
	end

	for _, distance in ipairs({ 3, 12.4, 12.5, 15, 18.75, 22, 24.99, 25 }) do
		draw(Draw, st, e, { record(env, 0, distance, 2) })
		t.eq(#e.draws, 2, distance .. " m")
		t.eq(e.draws[2].color[1], 255 * expected(distance), distance .. " m")
	end
end)

-- ---------------------------------------------------------------------------
-- Where
-- ---------------------------------------------------------------------------

test("only bars in reach, ahead of the camera and inside the frustum are drawn", function(t)
	local Draw, st, e, env = new_draw(t)
	local ahead = record(env, 3, 25, 2)
	local recs = {
		record(env, 0, 25, 2), -- 25 m: in reach
		record(env, 0, 25.0001, 2), -- beyond reach
		record(env, 0, -5, 2), -- behind
		record(env, 15, 10, 2), -- in reach (18 m) but outside the view
		record(env, 0, 10, 2, { bar_on = false }), -- nothing to show
		record(env, 0, 10, 2, { vis = 0 }),
		ahead,
	}

	t.eq(draw(Draw, st, e, recs), 1, "the 3 m off-centre one is beyond 25 m")
	t.eq(recs[1].in_view, true)
	t.eq(recs[2].in_view, false)
	t.eq(recs[3].in_view, false)
	t.eq(recs[4].in_view, false)
	t.eq(recs[5].in_view, false)
	t.eq(recs[6].in_view, false)
	t.eq(ahead.in_view, false)
	-- The pixel is asked only in reach and ahead of the camera; it also decides the frustum, so
	-- Camera.inside_frustum is never asked.
	t.eq(e.counts["Camera.inside_frustum"], nil)
	t.eq(e.counts["Camera.world_to_screen"], 2)
	t.eq(e.counts["Unit.world_position"], 5, "a bar with nothing to show is not placed")
end)

test("the near plane: an anchor not in front of the camera's near range is not drawn", function(t)
	local Draw, st, e, env = new_draw(t)
	-- Straight ahead, so the pixel is the screen's centre: 0.05 m lies between the camera and its
	-- near plane at 0.1 m, where Camera.inside_frustum and the world-marker element say outside.
	local recs = { record(env, 0, 0.05, 2), record(env, 0, 0.15, 2) }

	t.eq(draw(Draw, st, e, recs), 1)
	t.eq(recs[1].in_view, false, "0.05 m")
	t.eq(recs[2].in_view, true, "0.15 m")
	t.eq(e.counts["Camera.world_to_screen"], 1, "the pixel is asked only past the near plane")

	-- The near plane is the camera's (Camera.near_range), not a constant.
	e.camera.near = 0.5
	recs = { record(env, 0, 0.3, 2), record(env, 0, 0.6, 2) }
	t.eq(draw(Draw, st, e, recs), 1)
	t.eq(recs[1].in_view, false, "0.3 m with the near plane at 0.5 m")
	t.eq(recs[2].in_view, true, "0.6 m")
end)

test("frustum_check: the draw also asks Camera.inside_frustum for every record in reach and counts where it disagrees", function(t)
	local Draw, st, e, env = new_draw(t)
	local recs = {
		record(env, 0, 10, 2), -- in view
		record(env, 15, 10, 2), -- in reach, off the screen
		record(env, 1, 12, 2), -- in view
		record(env, 0, -5, 2), -- in reach, behind the camera
		record(env, 0, 0.05, 2), -- in reach, before the near plane
		record(env, 0, 30, 2), -- beyond reach
	}

	t.eq(draw(Draw, st, e, recs), 2)
	t.eq(e.counts["Camera.inside_frustum"], nil, "without the knob the engine's frustum is not asked")
	t.eq(st.n_frustum_checks, 0)

	st.dev = { frustum_check = true }
	t.eq(draw(Draw, st, e, recs), 2)
	t.eq(e.counts["Camera.inside_frustum"], 5, "every record in reach, behind the camera and before the near plane too")
	t.eq(st.n_frustum_checks, 5)
	t.eq(st.n_frustum_mismatches, 0, "the stand-in's frustum is the screen and the near plane")

	-- An engine that says no to everything disagrees on the two records in view; the draw still
	-- follows its own test.
	st.Camera_inside_frustum = function()
		return -1
	end
	t.eq(draw(Draw, st, e, recs), 2)
	t.eq(st.n_frustum_checks, 10)
	t.eq(st.n_frustum_mismatches, 2)
	t.eq(st.n_frustum_draw_only, 2)

	-- One that says yes to everything disagrees on the record off the screen and on the two the
	-- depth test turned away, each counted by the half of the draw's test that said no.
	st.Camera_inside_frustum = function()
		return 1
	end
	t.eq(draw(Draw, st, e, recs), 2)
	t.eq(st.n_frustum_checks, 15)
	t.eq(st.n_frustum_mismatches, 5)
	t.eq(st.n_frustum_draw_only, 2)
	t.eq(st.n_frustum_engine_only_screen, 1)
	t.eq(st.n_frustum_engine_only_near, 2)
end)

test("frustum_check against a frustum made of planes: the same answer, and each disagreement where it arises", function(t)
	local Draw, st, e, env = new_draw(t)
	local camera = e.camera

	-- The engine's frustum here is made of its planes, not of the draw's pixel: past the near plane
	-- at `near` and on the inner side of the four side planes through the camera, for a view along
	-- +y of 90 degrees across and h / w as high. Camera.world_to_screen projects into a w x h pixel
	-- space; RESOLUTION_LOOKUP says `screen_w` x `screen_h`, and Camera.near_range `near_range`.
	local function engine_frustum(w, h, near, screen_w, screen_h, near_range)
		local half_w, aspect = w / 2, h / w

		st.Camera_inside_frustum = function(_, p)
			local dx, dy, dz = p[1] - camera.pos[1], p[2] - camera.pos[2], p[3] - camera.pos[3]
			local inside = dy > near and dy + dx >= 0 and dy - dx >= 0 and aspect * dy + dz >= 0
				and aspect * dy - dz >= 0

			return inside and 1 or 0
		end
		st.Camera_world_to_screen = function(_, p)
			local dx, dy, dz = p[1] - camera.pos[1], p[2] - camera.pos[2], p[3] - camera.pos[3]

			return { half_w + half_w * dx / dy, h / 2 + half_w * dz / dy, 0 }
		end
		st.resolution = { scale = 1, inverse_scale = 1, width = screen_w, height = screen_h }
		camera.near = near_range
		st.n_frustum_checks, st.n_frustum_mismatches, st.n_frustum_draw_only = 0, 0, 0
		st.n_frustum_engine_only_screen, st.n_frustum_engine_only_near = 0, 0
	end

	-- Anchors around every side plane, behind the camera, near it and up to the edge of reach.
	local recs = {}

	for _, dy in ipairs({ -3, 0.05, 0.15, 1, 4, 12, 20 }) do
		local depth = math.abs(dy)

		for _, kx in ipairs({ -1.5, -1.01, -0.99, -0.5, 0, 0.5, 0.99, 1.01, 1.5 }) do
			for _, kz in ipairs({ -0.7, -0.57, -0.55, 0, 0.55, 0.57, 0.7 }) do
				recs[#recs + 1] = record(env, kx * depth, dy, 2 + kz * depth)
			end
		end
	end

	st.dev = { frustum_check = true }

	-- One pixel space, one near plane: on every anchor in reach the draw's test gives the planes'
	-- answer.
	engine_frustum(1920, 1080, 0.1, 1920, 1080, 0.1)
	draw(Draw, st, e, recs)

	local reach, inside = 0, 0

	for i = 1, #recs do
		local r = recs[i]
		-- The anchor, 2 m above the unit's root (record), seen from the camera at (0, 0, 2).
		local anchor = { r.unit.x, r.unit.y, r.unit.z + 2 }
		local expected = false

		if anchor[1] ^ 2 + anchor[2] ^ 2 + (anchor[3] - 2) ^ 2 <= 25 ^ 2 then
			reach = reach + 1
			expected = st.Camera_inside_frustum(camera, anchor) > 0
		end

		t.eq(r.in_view, expected, "anchor " .. i)
		inside = inside + (expected and 1 or 0)
	end

	t.ok(inside >= 60, "anchors in view: " .. inside)
	t.eq(st.n_frustum_checks, reach)
	t.eq(st.n_frustum_mismatches, 0)

	-- The engine projects into a larger pixel space than RESOLUTION_LOOKUP says: bars it would draw
	-- near the right and top edges are dropped, and the knob names the screen half.
	engine_frustum(2560, 1440, 0.1, 1920, 1080, 0.1)
	draw(Draw, st, e, recs)
	t.ok(st.n_frustum_engine_only_screen > 0, "engine only, off the screen: " .. st.n_frustum_engine_only_screen)
	t.eq(st.n_frustum_mismatches, st.n_frustum_engine_only_screen)

	-- A smaller one: bars beyond the frustum's side planes are drawn.
	engine_frustum(1920, 1080, 0.1, 2560, 1440, 0.1)
	draw(Draw, st, e, recs)
	t.ok(st.n_frustum_draw_only > 0, "drawn, the engine says outside: " .. st.n_frustum_draw_only)
	t.eq(st.n_frustum_mismatches, st.n_frustum_draw_only)

	-- Camera.near_range beyond the frustum's near plane: anchors between the two are dropped, and the
	-- knob names the near half.
	engine_frustum(1920, 1080, 0.1, 1920, 1080, 0.2)
	draw(Draw, st, e, recs)
	t.ok(st.n_frustum_engine_only_near > 0, "engine only, before the near range: " .. st.n_frustum_engine_only_near)
	t.eq(st.n_frustum_mismatches, st.n_frustum_engine_only_near)
end)

test("the anchor is the head node plus 0.4 up; a live record looks it up once, the root without a head", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)
	local headless = record(env, 0, 10, 2)

	headless.unit.head = false
	draw(Draw, st, e, { rec, headless })
	draw(Draw, st, e, { rec, headless })
	t.eq(rec.node, 7)
	t.eq(headless.node, 1)
	t.eq(e.counts["Unit.has_node"], 2, "once per record")
	t.eq(e.counts["Unit.node"], 1)
	-- head 1.6 + 0.4: the anchor is at the camera's height.
	t.same({ rec.ax, rec.ay, rec.az, rec.d2 }, { 0, 10, 2, 100 })
	t.near(headless.az, 0.4, 1e-12)
end)

test("a dying record looks its node up in every frame: its handle may name another unit by then", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)

	draw(Draw, st, e, { rec })
	t.eq(rec.node, 7)

	-- The enemy died. While its bar still shows, the body is deleted and the handle names a new unit
	-- that has only its root node: the head's index 7 is past its nodes.
	rec.dying = true
	rec.unit.head = false
	t.eq(draw(Draw, st, e, { rec }), 1)
	t.eq(rec.node, 1)
	t.near(rec.az, 0.4, 1e-12, "the new unit's root plus 0.4 up")
	draw(Draw, st, e, { rec })
	t.eq(e.counts["Unit.has_node"], 3, "once for the live record, then in every frame")

	-- A dying record whose body is still there keeps its head.
	local ragdoll = record(env, 0, 10, 2, { dying = true })

	draw(Draw, st, e, { ragdoll })
	t.eq(ragdoll.node, 7)
	t.same({ ragdoll.ax, ragdoll.ay, ragdoll.az }, { 0, 10, 2 })
end)

test("a unit that is no longer ALIVE is not touched", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)

	env.G.ALIVE[rec.unit] = nil
	t.eq(draw(Draw, st, e, { rec }), 0)
	t.eq(e.counts["Unit.world_position"], nil)
	t.eq(e.counts["Unit.has_node"], nil)
	t.eq(rec.in_view, false)
end)

test("the records in view with something to show are listed for the line of sight, transparent ones too", function(t)
	local Draw, st, e, env = new_draw(t)
	local recs = {
		record(env, 1, 10, 2),
		record(env, 0, -10, 2),
		record(env, 2, 12, 3, { alpha = 0 }),
		record(env, -1, 8, 2),
	}

	t.eq(draw(Draw, st, e, recs), 2)
	t.eq(st.n_seen, 3)
	t.eq(st.seen[1], recs[1])
	t.eq(st.seen[2], recs[3])
	t.eq(st.seen[3], recs[4])
	t.same({ recs[3].ax, recs[3].ay, recs[3].az, recs[3].d2 }, { 2, 12, 3, 4 + 144 + 1 })
	t.same(st.camera_position, { 0, 0, 2 })
	t.same({ st.cx, st.cy, st.cz }, { 0, 0, 2 })
	t.eq(e.counts["Camera.world_to_screen"], 3, "the pixel decides the frustum, also for a transparent bar")
end)

-- ---------------------------------------------------------------------------
-- Render settings
-- ---------------------------------------------------------------------------

test("layers: start layer + 3 + 10 per bar drawn before it, at most 300, + the pass's layer", function(t)
	local Draw, st, e, env = new_draw(t)
	local recs = {}

	for i = 1, 36 do
		recs[i] = record(env, (i - 18) * 0.2, 10, 2, i == 3 and { alpha = 0 } or nil)
	end

	recs[5] = record(env, 0, -10, 2)
	t.eq(draw(Draw, st, e, recs, renderer(), settings({ start_layer = 7 })), 34)

	for k = 0, 33 do
		local fill, cap = e.draws[k * 2 + 1], e.draws[k * 2 + 2]

		t.eq(fill.pos[3], 7 + 3 + math.min(10 * k, 300) + 3, "fill of bar " .. k)
		t.eq(cap.pos[3], 7 + 3 + math.min(10 * k, 300) + 4, "end cap of bar " .. k)
	end

	-- Without a start layer.
	draw(Draw, st, e, { recs[1] }, renderer(), settings({ start_layer = false }))
	t.eq(e.draws[1].pos[3], 6)
end)

test("pixel snap: passed on at a HUD scale of 1 or more only; none counts as off", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)
	local cases = {
		{ true, 1, true },
		{ true, 1440 / 1080, true },
		{ true, 0.75, false },
		{ false, 1, false },
		{ nil, 1, false },
	}

	for i = 1, #cases do
		local snap, P, expected = cases[i][1], cases[i][2], cases[i][3]

		draw(Draw, st, e, { rec }, renderer(), settings({ scale = P, inverse_scale = 1 / P, snap_pixel_positions = snap }))
		t.eq(e.draws[1].snap, expected, "case " .. i)
		t.eq(e.draws[2].snap, expected, "case " .. i)
	end
end)

test("render pass and material flags: none on the HUD, the renderer's base pass, _hdr, the pass flag", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = record(env, 0, 10, 2)

	draw(Draw, st, e, { rec }, renderer(), settings({ material_flags = 4 }))
	t.eq(e.draws[1].render_pass, nil)
	t.eq(e.draws[2].flags, 4)

	local has_key = false

	for key in pairs(e.draws[1].options) do
		has_key = has_key or key == "render_pass"
	end

	t.eq(has_key, false, "the options have UIRenderer's keys: no render_pass without a pass")

	draw(Draw, st, e, { rec }, renderer({ base_render_pass = "rp", render_pass_flag = "render_pass" }), settings())
	t.eq(e.draws[1].render_pass, "rp")
	t.eq(e.draws[2].render_pass, "rp")
	t.eq(e.draws[2].flags, RENDER_PASS_LAYER)

	draw(Draw, st, e, { rec }, renderer({ base_render_pass = "rp" }), settings({ hdr = true, material_flags = 4 }))
	t.eq(e.draws[1].render_pass, "rp_hdr")
	t.eq(e.draws[2].flags, 4)

	draw(Draw, st, e, { rec }, renderer({ base_render_pass = "other" }), settings({ hdr = true }))
	t.eq(e.draws[1].render_pass, "other_hdr")
end)

test("nothing for a bar that is off, transparent or under a HUD alpha of 0", function(t)
	local Draw, st, e, env = new_draw(t)

	t.eq(draw(Draw, st, e, { record(env, 0, 10, 2, { bar_on = false }) }), 0)
	t.eq(#e.draws, 0)
	t.eq(draw(Draw, st, e, { record(env, 0, 10, 2, { alpha = 0 }) }), 0)
	t.eq(#e.draws, 0)
	t.eq(draw(Draw, st, e, { record(env, 0, 10, 2) }, renderer(), settings({ alpha_multiplier = 0 })), 0)
	t.eq(#e.draws, 0)

	-- An empty bar: no fill, the background across the rest.
	draw(Draw, st, e, { geometry(record(env, 0, 10, 2), 0, 0) })
	t.eq(#e.draws, 2)
	t.same(e.draws[1].size, { 118, 6, 0 })
	t.eq(e.draws[2].kind, "bitmap")
end)

-- ---------------------------------------------------------------------------
-- Engine calls and allocation
-- ---------------------------------------------------------------------------

test("engine calls: 6 per frame, 11 per full bar, 9 with the frame's shared values", function(t)
	local Draw, st, e, env = new_draw(t)
	local counts = e.counts
	local recs = { record(env, -1, 10, 2), record(env, 0, 10, 2), record(env, 1, 10, 2) }

	local function frame()
		for name in pairs(counts) do
			counts[name] = nil
		end

		draw(Draw, st, e, recs)

		local total = 0

		for _, n in pairs(counts) do
			total = total + n
		end

		return total
	end

	-- The first frame also looks up the head nodes.
	frame()
	t.eq(counts["Unit.has_node"], 3)

	-- 6 for the camera (position and its elements, rotation, forward and its elements, the near
	-- plane). Per bar, 5 to place it (world position and its elements, the anchor, the pixel and its
	-- elements) and 2 each for the fill and the end cap (position, rect or bitmap). Once per frame:
	-- the full fill's size, the end cap's size, and the fill's and end cap's colours.
	t.eq(frame(), 6 + 3 * 9 + 4)
	t.eq(counts["Color.create"], 2)
	t.eq(counts["Vector3"], 3 * 3 + 2)
	t.eq(counts["Vector3.to_elements"], 2 + 3 * 2)
	t.eq(counts["Gui2.rect"], 3)
	t.eq(counts["Gui2.bitmap"], 3)
	t.eq(counts["Unit.has_node"], nil)

	-- At an alpha other than the frame's (line of sight, distance fade) each bar makes its colours.
	for i = 1, 3 do
		recs[i].alpha = 0.5
	end

	t.eq(frame(), 6 + 3 * 11 + 2)

	-- A damaged bar: the fill's own size, and a background with its position, size, colour and rect.
	recs[1].alpha = 1
	recs[2].alpha = 1
	recs[3].alpha = 1
	geometry(recs[2], 0.5, 0.5)
	t.eq(frame(), 6 + 2 * 9 + (9 + 1 + 3) + 4 + 1)
end)

-- Grows the Lua stack well past what the measured frames use (as test_alloc.lua does). The full
-- collection before a measured window halves a Lua stack much larger than its use, and the window's
-- frames run one slot higher than the warm-up's (the call sits above the `before` local), so a
-- collection that left the stack just large enough for the warm-up made the window's first frame
-- grow it: 1,520-1,528 bytes in about 2 % of runs of this file, which no frame allocates. With the
-- collector stopped nothing shrinks the stack again before the window ends.
local function grow_stack(depth)
	local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8

	if depth > 0 then
		grow_stack(depth - 1)
	end

	return a + b + c + d + e + f + g + h
end

test("drawing allocates nothing per frame", function(t)
	local Draw, st, e, env = new_draw(t)

	-- Stand-ins that reuse their tables.
	local ring = {}

	for i = 1, 64 do
		ring[i] = { 0, 0, 0, 0 }
	end

	local next_slot = 0

	local function slot(a, b, c, d)
		next_slot = next_slot % 64 + 1

		local v = ring[next_slot]

		v[1], v[2], v[3], v[4] = a, b, c, d

		return v
	end

	local deps = e.deps
	local draws = 0

	deps.Vector3 = slot
	deps.Color_create = slot
	deps.Gui2_rect = function()
		draws = draws + 1
	end
	deps.Gui2_bitmap = function()
		draws = draws + 1
	end
	deps.Vector3_to_elements = function(v)
		return v[1], v[2], v[3]
	end
	deps.Unit_world_position = function(unit, node)
		return slot(unit.x, unit.y, unit.z + 1.6)
	end
	deps.Camera_local_position = function(camera)
		return slot(camera.pos[1], camera.pos[2], camera.pos[3])
	end
	deps.Quaternion_forward = function()
		return slot(0, 1, 0)
	end
	deps.Camera_inside_frustum = function()
		return 1
	end
	deps.Camera_near_range = function()
		return 0.1
	end
	deps.Camera_world_to_screen = function(camera, p)
		return slot(960 + 960 * p[1] / p[2], 540 + 960 * (p[3] - 2) / p[2], 0)
	end
	deps.Unit_has_node = function()
		return true
	end
	deps.Unit_node = function()
		return 7
	end
	deps.Camera_local_rotation = function()
		return "rotation"
	end

	st = Draw.new(deps)

	local recs = {}

	for i = 1, 80 do
		local rec = record(env, (i - 40) * 0.1, 8 + i * 0.2, 2, { alpha = i % 3 == 0 and 0.5 or 1, w_s = i % 4 == 0 and 60 or 0 })

		recs[i] = i % 2 == 0 and geometry(rec, 0.6, 0.8) or rec
	end

	local ui_renderer = renderer({ base_render_pass = "rp" })
	local render_settings = settings({ hdr = true, scale = 1440 / 1080, inverse_scale = 1080 / 1440 })

	local function frames(count)
		for _ = 1, count do
			Draw.draw(st, recs, 80, e.camera, ui_renderer, render_settings)
		end
	end

	frames(10)
	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	frames(10)

	local before = collectgarbage("count")

	frames(1000)

	local after = collectgarbage("count")

	collectgarbage("restart")
	t.ok(st.n_bars > 60, "bars were drawn: " .. st.n_bars)
	t.ok(draws > 1000 * 120, "draw calls were made")
	t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 frames")
end)

-- ---------------------------------------------------------------------------
-- Parity with the world-marker element (needs the game source)
-- ---------------------------------------------------------------------------

local function quote(text)
	return '"' .. text:gsub('"', '\\"') .. '"'
end

test("parity.lua: the bars are the world-marker element's, call for call, over the render settings", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")
	local command = string.format("%s -joff %s %s %s 2>&1", quote(t.interpreter), quote(t.root ..
		"scripts/bench/healthbars/parity.lua"), quote(source), quote(t.root .. "Healthbars"))

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	local line = output:match("parity: [^\n]*")

	t.ok(line, "parity.lua printed no result:\n" .. output)

	local frames = tonumber(line:match("frames=(%d+)"))
	local bars = tonumber(line:match(" bars=(%d+)"))
	local capped = tonumber(line:match("capped_frames=(%d+)"))
	local differences = tonumber(line:match(" differences=(%d+)"))
	local view_differences = tonumber(line:match("view_differences=(%d+)"))

	t.eq(differences, 0, output)
	t.eq(view_differences, 0, output)
	t.eq(frames, 1152, "every render settings cell")
	t.ok(bars > frames * 10, "bars were drawn: " .. line)
	t.ok(capped > 0, "frames past the last layer: " .. line)
end)

return tests
