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

-- Engine stand-ins (support/draw_stubs.lua), with each unit's place on the unit table itself: units
-- are tables with x, y, z and head.
local UNITS = setmetatable({}, {
	__index = function(_, unit)
		return unit
	end,
})

-- The font manager's data for the texts' font: a path array and render flags that are not 0, so a
-- flags value from the wrong source shows.
local FONT_DATA = { path = { "content/ui/fonts/proxima_nova_bold" }, render_flags = 3 }

-- sources: Env.new's, text that runs instead of a mod file (none by default).
local function new_draw(t, sources)
	-- The game's background colour (ui_hud_settings.lua:70-75).
	local env = t.Env.new({ modules = { ["scripts/settings/ui/ui_hud_settings"] = { color_tint_0 = { 150, 0, 0, 0 } } },
		sources = sources })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	-- The damage numbers' named colours, as the game's Color has them (color.lua).
	env.colors.yellow = { 255, 255, 0 }
	env.colors.orange = { 255, 165, 0 }

	local template = env:load(MOD_DIR .. "HealthbarsCore.lua")
	local Draw = env:load(MOD_DIR .. "HealthbarsDraw.lua")
	local Numbers = env:load(MOD_DIR .. "HealthbarsNumbers.lua")
	local e = dofile(t.root .. "tests/Healthbars/support/draw_stubs.lua").new(env.G, UNITS)

	Numbers.configure(template.damage_number_settings)
	e.Numbers = Numbers
	e.pool = Numbers.new_pool(8)
	e.deps.template = template
	e.deps.Numbers = Numbers
	e.deps.num_pool = e.pool

	local st = Draw.new(e.deps)

	Draw.attach_text(st, FONT_DATA)

	return Draw, st, e, env, template
end

-- HM's bar geometry for health fraction fh and ghost fraction fg (998ccc2's HealthbarMarker.lua,
-- update function, frozen in fixtures/legacy/), as HealthbarsRecords.lua keeps it on a record.
local function geometry(rec, fh, fg)
	local w_h = 120 * fh
	local w_g = math.max(120 * fg - w_h, 0)
	local w_b = math.max(math.max(120 - w_g - w_h, 0) - 2, 0)

	rec.fill_x = -60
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
		d2 = 0, num_head = false, n_num = 0, num_next = false, grid = false, g_n = 0,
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

test("full bars and shield lines of different widths in one frame: each has its own size and left end", function(t)
	local Draw, st, e, env = new_draw(t)
	local WIDTHS = { 60, 120, 99.6, 180, 120, 60 }
	local recs = {}

	for i, W in ipairs(WIDTHS) do
		-- A full bar's end cap: the bar's half width and half the cap right of the anchor.
		recs[i] = record(env, 0, 10, 2, { fill_x = -W / 2, w_h = W, w_s = W, off_cap = 6 + W / 2 })
	end

	-- st.span: the width of the bars without their own, whose full size the frame shares.
	for _, span in ipairs({ 120, 60, 150 }) do
		st.span.W = span
		t.eq(draw(Draw, st, e, recs), #WIDTHS)
		t.eq(#e.draws, 3 * #WIDTHS)

		for i, W in ipairs(WIDTHS) do
			local fill, shield, cap = e.draws[3 * i - 2], e.draws[3 * i - 1], e.draws[3 * i]
			local where = span .. " for all, bar " .. i

			t.same({ fill.pos[1], fill.size }, { 960 - W / 2, { W, 6, 0 } }, where)
			t.same({ shield.pos[1], shield.size }, { 960 - W / 2, { W, 2, 0 } }, where .. ", shield line")
			near(t, { cap.pos[1], cap.size[1] }, { 960 + W / 2 - 6, 12 }, where .. ", end cap")
		end
	end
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

	-- Fill 0.48 wide, at x = xb - 60 = 0.5 and y = yb - 3 = 0.25; Draw.draw gives the bar its pivot
	-- in UI units (the pixel times the inverse HUD scale), its layer (3 as the first) and its alpha.
	e.draws = {}
	Draw.bar(st, rec, 60.5 * P * (1 / P), 3.25 * P * (1 / P), 3, 1)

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
	Draw.bar(st, geometry(rec, 1, 1), 960 * 10, 540 * 10, 3, 1)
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

	-- hud_element_world_markers.lua:620-643 with HealthbarsCore.lua's fade settings.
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
-- Texts: the damage numbers
-- ---------------------------------------------------------------------------

-- Gives `rec` the damage numbers `specs`, oldest first, through the records' pool: each spec's
-- value, time, etime, expanding, shrink (whether its shrink start is set), ws and crit, by name. A
-- critical hit always makes a new number; its state is then set as given.
local function give(e, rec, specs)
	local Numbers = e.Numbers

	Numbers.clear(e.pool, rec)

	for i = 1, #specs do
		local s = specs[i]

		Numbers.add(e.pool, rec, s.value or 10, 0, false, true, 1e9)

		local node = rec.num_head

		node.time = s.time or 0.5
		node.etime = s.etime or 0.3
		node.expanding = s.expanding == true
		node.shrink = s.shrink and Numbers.SHRINK_START or -1
		node.ws = s.ws == true
		node.crit = s.crit == true
	end

	rec.num_next = false

	return rec
end

-- One frame with texts allowed, the numbered candidates `numc` (none by default).
local function draw_texts(Draw, st, e, recs, dt, numc, ui_renderer, render_settings)
	e.draws = {}
	numc = numc or {}

	return Draw.draw(st, recs, #recs, e.camera, ui_renderer or renderer(), render_settings or settings(), dt or 0.01,
		true, numc, #numc)
end

-- The last frame's calls of one kind.
local function calls_of(e, kind)
	local list = {}

	for i = 1, #e.draws do
		if e.draws[i].kind == kind then
			list[#list + 1] = e.draws[i]
		end
	end

	return list
end

-- The numbers of `rec`, newest first.
local function numbers_of(rec)
	local list = {}
	local node = rec.num_head

	while node do
		list[#list + 1] = node
		node = node.next
	end

	return list
end

local WHITE, YELLOW, ORANGE = { 255, 255, 255 }, { 255, 255, 0 }, { 255, 165, 0 }

local function color(alpha, rgb)
	return { alpha, rgb[1], rgb[2], rgb[3] }
end

test("damage numbers: newest first, before the bar, where the logic pass puts them, with UIRenderer's options", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), {
		{ value = 12, time = 1 }, { value = 150, time = 0.5 }, { value = 7, time = 0.25 },
	})

	t.eq(draw_texts(Draw, st, e, { rec }, 0.01), 1, "one bar")

	local d = e.draws

	t.eq(#d, 5)
	t.same({ d[1].kind, d[2].kind, d[3].kind, d[4].kind, d[5].kind }, { "text", "text", "text", "rect", "bitmap" })
	-- Pixel (960, 540): the pass at 960 - 60, centred on the pivot ((0 - 6) / 2) and moved by -6,
	-- layer 3 + 2; a number 1 right and 15 down, each older one 38 right and a layer up.
	t.same({ d[1].text, d[2].text, d[3].text }, { 7, 150, 12 })
	t.eq(type(d[1].text), "number", "a number is handed over as a number")
	t.same(d[1].pos, { 901, 546, 5 })
	t.same(d[2].pos, { 939, 546, 6 })
	t.same(d[3].pos, { 977, 546, 7 })
	-- 17 px, 14.4 from 100 on; the newest 1.2 times.
	t.near(d[1].font_size, 17 * 1.2, 1e-12)
	t.eq(d[2].font_size, 14.4)
	t.eq(d[3].font_size, 17)

	for i = 1, 3 do
		t.same(d[i].color, color(255, WHITE), "text " .. i)
		t.same(d[i].size, { 600, 6, 0 }, "the pass's box")
		t.eq(d[i].font, FONT_DATA.path, "the font manager's path array")
		t.eq(d[i].gui, "hud gui")
		-- Exactly script_draw_text's keys (ui_renderer.lua:427-431), without render_pass on the HUD.
		t.same(d[i].options, { material_flags = 0, flags = 3, color = color(255, WHITE), snap_pixel_positions = false })
	end

	-- The bar after the texts, at its own layers.
	t.same(d[4].pos, { 900, 537, 6 })
	t.eq(st.n_texts, 3)
	t.eq(st.n_drawn, 1)

	-- Each time advanced by dt before the draw.
	local list = numbers_of(rec)

	t.same({ list[1].time, list[2].time, list[3].time }, { 0.25 + 0.01, 0.5 + 0.01, 1 + 0.01 })
end)

test("a number is drawn once more in the frame its time runs out, then taken back into the pool", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), { { value = 30, time = 3 }, { value = 20, time = 2.995 } })
	local free = e.pool.n_free

	draw_texts(Draw, st, e, { rec }, 0.01)

	local texts = calls_of(e, "text")

	t.eq(#texts, 2, "both drawn")
	t.eq(rec.n_num, 1, "the one at 3 s left the list")
	t.eq(e.pool.n_free, free + 1, "back in the pool")
	t.eq(numbers_of(rec)[1].value, 20)
	t.near(numbers_of(rec)[1].time, 3.005, 1e-12, "the other one's time grew")
	-- Its time stayed: it was not advanced in its last frame.
	t.eq(texts[2].text, 30)

	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(#calls_of(e, "text"), 1, "the second one's last frame")
	t.eq(rec.n_num, 0)
	t.eq(rec.num_head, false)
	t.eq(e.pool.n_live, 0)

	-- A record whose last number went still draws its bar.
	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(#calls_of(e, "text"), 0)
	t.eq(#calls_of(e, "bitmap"), 1)
end)

test("the expand and the shrink: the bonus of 30 over 0.2 s, then 1 - (t - 2) on the size and the alpha, carried on", function(t)
	local Draw, st, e, env = new_draw(t)
	-- Oldest first: an older number that does not shrink, then a shrinking one, then an expanding one
	-- halfway through its expand.
	local rec = give(e, record(env, 0, 10, 2), {
		{ value = 5, time = 1.5, shrink = true },
		{ value = 6, time = 2.5, shrink = true },
		{ value = 8, time = 0.1, etime = 0.1, expanding = true },
	})

	draw_texts(Draw, st, e, { rec }, 0.1)

	local texts = calls_of(e, "text")
	local list = numbers_of(rec)

	-- Expanding: 17 + 30 * (1 - 0.5), newest 1.2 times; then its expand time grows.
	t.near(texts[1].font_size, (17 + 30 * (1 - 0.1 / 0.2)) * 1.2, 1e-12)
	t.near(list[1].etime, 0.2, 1e-12)
	t.eq(list[1].expanding, true)
	-- Shrinking at 2.6 s: s = 1 - 0.6, on its size and its alpha.
	local s = 1 - (2.6 - 2) / 1

	t.near(texts[2].font_size, 17 * s, 1e-12)
	t.near(texts[2].color[1], 255 * s, 1e-9)
	-- The older one does not shrink (1.6 s), but its alpha is the one before it left it.
	t.eq(texts[3].font_size, 17)
	t.near(texts[3].color[1], 255 * s, 1e-9, "the alpha carries on to older numbers")

	-- The expand ends: 0.2 / 0.2 gives the plain size, and the shrink start is set.
	draw_texts(Draw, st, e, { rec }, 0.1)
	texts = calls_of(e, "text")
	list = numbers_of(rec)
	t.near(texts[1].font_size, 17 * 1.2, 1e-12)
	t.eq(list[1].expanding, false)
	t.eq(list[1].shrink, 2)
	t.near(list[1].etime, 0.2, 1e-12, "not advanced past the end")
end)

test("a critical number: orange, 1.5 times as the newest, its expand re-armed in every frame so it never shrinks", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), {
		{ value = 9, time = 2.5, ws = true, shrink = true },
		{ value = 40, time = 2.5, etime = 0.25, crit = true, shrink = true },
	})

	draw_texts(Draw, st, e, { rec }, 0.01)

	local texts = calls_of(e, "text")
	local list = numbers_of(rec)

	t.eq(texts[1].font_size, 17 * 1.5, "no bonus left, no shrink")
	t.same(texts[1].color, color(255, ORANGE))
	t.eq(list[1].expanding, false, "the re-armed expand ended at once")
	t.eq(list[1].shrink, 2)
	-- The older weak spot number shrinks (2.51 s); yellow.
	t.near(texts[2].font_size, 17 * (1 - 0.51), 1e-12)
	t.near(texts[2].color[1], 255 * (1 - 0.51), 1e-9)
	t.same({ texts[2].color[2], texts[2].color[3], texts[2].color[4] }, { 255, 255, 0 })

	-- A critical number in its expand grows by the bonus, as any.
	give(e, rec, { { value = 40, time = 0.05, etime = 0.05, crit = true, expanding = true } })
	draw_texts(Draw, st, e, { rec }, 0.01)
	t.near(calls_of(e, "text")[1].font_size, (17 + 30 * (1 - 0.05 / 0.2)) * 1.5, 1e-12)
end)

test("a number's last frames: a size and alpha at or below 0 are drawn, as the world markers draw them", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), { { value = 9, time = 2.995, shrink = true } })

	draw_texts(Draw, st, e, { rec }, 1 / 60)

	local text = calls_of(e, "text")[1]
	local s = 1 - (2.995 + 1 / 60 - 2)

	t.ok(s < 0)
	t.near(text.font_size, 17 * s * 1.2, 1e-12)
	t.near(text.color[1], 255 * s, 1e-9)

	-- Removed: drawn with the time it had, its shrink below 0 too.
	draw_texts(Draw, st, e, { rec }, 1 / 60)
	t.eq(#calls_of(e, "text"), 1)
	t.eq(rec.n_num, 0)
end)

test("the font size and the step between numbers follow RESOLUTION_LOOKUP.scale and the position the HUD scale; the bonus is not scaled", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), {
		{ value = 100, time = 1 }, { value = 99, time = 0.05, etime = 0, expanding = true },
	})
	local P = 0.75

	st.resolution.scale = 1.5
	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer(), settings({ scale = P, inverse_scale = 1 / P }))
	st.resolution.scale = 1

	local texts = calls_of(e, "text")

	-- 17 at 1.5 plus the whole bonus, newest 1.2 times; 14.4 at 1.5.
	t.near(texts[1].font_size, (17 * 1.5 + 30) * 1.2, 1e-12)
	t.near(texts[2].font_size, 14.4 * 1.5, 1e-12)
	-- UIWidget's order at P: (960 / P - 60) + 1, then times P; y in its three steps.
	t.eq(texts[1].pos[1], ((960 * (1 / P) + -60) + 1) * P)
	t.eq(texts[1].pos[2], (((540 * (1 / P) + -3) + -6) + 15) * P)
	-- 38 at 1.5 is 76 at P.
	t.eq(texts[2].pos[1], (((960 * (1 / P) + -60) + 1) + 76) * P)
	t.same(texts[1].size, { 600 * P, 6 * P, 0 })
end)

test("a text's position and box floor at 1 px above 0, as UIResolution.scale_vector does", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), { { value = 5 } })
	local P = 0.1

	Draw.begin_frame(st, renderer(), settings({ scale = P, inverse_scale = 1 / P }), true)
	e.draws = {}
	-- Pixel (6, 0): in UI units x = 60 - 60 + 1 and y = 0 - 3 - 6 + 15, both above 0 and below 10.
	-- Draw.draw gives the texts their pivot in UI units, their layer (3 as the first) and their alpha.
	Draw.texts(rec, 6 * (1 / P), 0 * (1 / P), 3, 1, 0.01)

	local text = e.draws[1]

	t.near(text.pos[1], 1, 1e-12, "(60 - 60 + 1) * 0.1 is below 1 px")
	t.near(text.pos[2], 1, 1e-12, "(0 - 3 - 6 + 15) * 0.1 is below 1 px")
	t.same(text.size, { 60, 1, 0 }, "6 * 0.1 is below 1 px")

	-- Below 0 there is no floor.
	e.draws = {}
	Draw.texts(rec, 2 * (1 / P), -10 * (1 / P), 3, 1, 0.01)
	t.near(e.draws[1].pos[1], (20 - 60 + 1) * P, 1e-12)
	t.near(e.draws[1].pos[2], (-100 - 3 - 6 + 15) * P, 1e-12)
end)

test("Draw.new refuses a template whose text settings are not the literals texts() has", function(t)
	local Draw, _, e, _, template = new_draw(t)
	local dns = template.damage_number_settings
	local offset = template.get_text_style().offset

	dns.x_offset_between_numbers = 39
	t.ok(not pcall(Draw.new, e.deps), "x_offset_between_numbers 39")
	dns.x_offset_between_numbers = 38
	offset[1] = -61
	t.ok(not pcall(Draw.new, e.deps), "the pass's x offset -61")
	offset[1] = -60
	e.Numbers.EXPAND = 0.25
	t.ok(not pcall(Draw.new, e.deps), "expand_duration 0.25")
	e.Numbers.EXPAND = 0.2
	t.ok(pcall(Draw.new, e.deps), "the template's own values")
end)

test("text options: the render pass flag adds GUI_RENDER_PASS_LAYER and Gui.RenderPass with +, no _hdr, snap at 1 or more", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), { { value = 5 } })
	local GUI_RENDER_PASS = 0x10000

	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer({ base_render_pass = "rp", render_pass_flag = "render_pass" }),
		settings({ hdr = true, material_flags = 4, snap_pixel_positions = true, start_layer = 7 }))

	local text = calls_of(e, "text")[1]

	t.same(text.options, {
		material_flags = 4 + RENDER_PASS_LAYER,
		flags = 3 + GUI_RENDER_PASS,
		color = text.color,
		render_pass = "rp",
		snap_pixel_positions = true,
	})
	t.eq(text.pos[3], 7 + 5, "the start layer")
	t.eq(calls_of(e, "rect")[1].render_pass, "rp_hdr", "the bar keeps its _hdr")

	-- No render pass: the key goes; at a HUD scale below 1 no snap.
	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer(),
		settings({ scale = 0.75, inverse_scale = 1 / 0.75, snap_pixel_positions = true, material_flags = 4 }))
	text = calls_of(e, "text")[1]
	t.same(text.options, { material_flags = 4, flags = 3, color = text.color, snap_pixel_positions = false })

	-- A font without render flags counts as 0.
	Draw.attach_text(st, { path = FONT_DATA.path })
	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(calls_of(e, "text")[1].options.flags, 0)

	-- Without the font's data no text is drawn, and the numbers stay as they are.
	local time = rec.num_head.time

	Draw.attach_text(st, nil)
	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(#calls_of(e, "text"), 0)
	t.eq(rec.num_head.time, time)
end)

test("alpha: the colour's alpha times the HUD, renderer, record alpha and distance fade; intensity on RGB", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 18.75, 2, { alpha = 0.4 }), { { value = 5, ws = true } })

	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer({ alpha_multiplier = 0.8, color_intensity_multiplier = 0.5 }),
		settings({ alpha_multiplier = 0.5, color_intensity_multiplier = 0.8 }))

	local fade = 0.1 + env.G.math.ease_out_quad(1 - (18.75 - 12.5) / (25 - 12.5)) * (1 - 0.1)
	local A = 0.5 * 0.8 * (0.4 * fade)
	local I = 0.8 * 0.5

	t.same(calls_of(e, "text")[1].color, { 255 * A, 255 * I, 255 * I, 0 * I })
end)

-- A Draw state whose text style has a colour of its own, so the DPS report's colour shows where it
-- comes from (the numbers' are named colours).
local function new_text_draw(t)
	local Draw, st, e, env, template = new_draw(t)

	template.get_text_style().text_color = { 200, 10, 20, 30 }
	st = Draw.new(e.deps)
	Draw.attach_text(st, FONT_DATA)

	return Draw, st, e, env, template
end

test("the DPS report: after the numbers, dps_y_offset above them, the DPS font size, the text style's colour", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local rec = give(e, record(env, 0, 10, 2, { dps_text = "123 DPS" }), { { value = 12, time = 1 } })
	local P = 0.75

	t.eq(draw_texts(Draw, st, e, { rec }, 0.01), 1)

	local d = e.draws

	t.same({ d[1].kind, d[2].kind, d[3].kind, d[4].kind }, { "text", "text", "rect", "bitmap" })
	t.eq(d[2].text, "123 DPS")
	-- At the newest number's x and layer, 24 above it: y0 - (-24).
	t.same(d[2].pos, { 901, 546 + 24, 5 })
	t.eq(d[2].font_size, 14.4)
	t.same(d[2].color, { 200, 10, 20, 30 })
	t.same(d[2].size, { 600, 6, 0 })
	t.eq(d[2].font, FONT_DATA.path)
	t.same(d[2].options, { material_flags = 0, flags = 3, color = { 200, 10, 20, 30 }, snap_pixel_positions = false })
	t.eq(st.n_texts, 2)
	t.eq(st.n_dps, 1)

	-- The font size at RESOLUTION_LOOKUP.scale, the place at the HUD scale, in UIWidget's order; the
	-- alpha and intensity as the numbers'.
	st.resolution.scale = 1.5
	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer({ alpha_multiplier = 0.5 }),
		settings({ scale = P, inverse_scale = 1 / P, color_intensity_multiplier = 0.8 }))
	st.resolution.scale = 1

	local dps = calls_of(e, "text")[2]

	t.near(dps.font_size, 14.4 * 1.5, 1e-12)
	t.eq(dps.pos[1], ((960 * (1 / P) + -60) + 1) * P)
	t.eq(dps.pos[2], ((((540 * (1 / P) + -3) + -6) + 15) - -24) * P)
	t.same(dps.color, { 200 * 0.5, 10 * 0.8, 20 * 0.8, 30 * 0.8 })
end)

test("a record showing only its DPS report takes a layer and its rays; none without the text or the setting", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local report = record(env, -1, 10, 2, { bar_on = false, dps_text = "40 DPS" })
	local bar = record(env, 1, 10, 2)
	local hidden = record(env, 0, 10, 2, { bar_on = false, vis = 0, alpha = 0, dps_text = "7 DPS" })

	t.eq(draw_texts(Draw, st, e, { report, hidden, bar }, 0.01), 1)

	local texts = calls_of(e, "text")

	t.eq(#texts, 1)
	t.eq(texts[1].text, "40 DPS")
	t.eq(texts[1].pos[3], 5, "the first record's layer")
	t.eq(calls_of(e, "rect")[1].pos[3], 3 + 10 + 3, "the bar's, one record later")
	t.eq(st.n_drawn, 2)
	t.eq(st.n_seen, 2)
	t.eq(st.seen[1], report)
	t.eq(hidden.in_view, false, "a closed window is not projected")

	-- No report text, nothing; without texts nothing either, and the bar is the first again.
	report.dps_text = false
	draw_texts(Draw, st, e, { report, bar }, 0.01)
	t.eq(#calls_of(e, "text"), 0)
	t.eq(st.n_drawn, 1)
	report.dps_text = "40 DPS"
	e.draws = {}
	Draw.draw(st, { report, bar }, 2, e.camera, renderer(), settings())
	t.eq(#calls_of(e, "text"), 0)
	t.eq(e.draws[1].pos[3], 6)
	t.eq(st.n_dps, 0)
end)

test("the info label: after the DPS report, has_taken_damage_timer_y_offset above the numbers, as the report", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local rec = give(e, record(env, 0, 10, 2, { dps_text = "123 DPS", label = "Flak Armour" }), { { value = 12, time = 1 } })
	local P = 0.75

	draw_texts(Draw, st, e, { rec }, 0.01)

	local d = e.draws

	t.same({ d[1].kind, d[2].kind, d[3].kind, d[4].kind, d[5].kind }, { "text", "text", "text", "rect", "bitmap" })
	t.eq(d[3].text, "Flak Armour")
	-- At the newest number's x and layer, 34 above it.
	t.same(d[3].pos, { 901, 546 - 34, 5 })
	t.eq(d[3].font_size, 14.4)
	t.same(d[3].color, { 200, 10, 20, 30 })
	t.same(d[3].size, { 600, 6, 0 })
	t.same(d[3].options, { material_flags = 0, flags = 3, color = { 200, 10, 20, 30 }, snap_pixel_positions = false })
	t.eq(st.n_texts, 3)

	-- RESOLUTION_LOOKUP.scale, the HUD scale, alpha and intensity, as the report. The letters are twice as large against the
	-- places, so the label goes up by its height (13.5).
	st.resolution.scale = 1.5
	draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer({ alpha_multiplier = 0.5 }),
		settings({ scale = P, inverse_scale = 1 / P, color_intensity_multiplier = 0.8 }))
	st.resolution.scale = 1

	local label = calls_of(e, "text")[3]

	t.near(label.font_size, 14.4 * 1.5, 1e-12)
	t.eq(label.pos[1], ((960 * (1 / P) + -60) + 1) * P)
	t.eq(label.pos[2], ((((540 * (1 / P) + -3) + -6) + 15) - 47.5) * P)
	t.same(label.color, { 200 * 0.5, 10 * 0.8, 20 * 0.8, 30 * 0.8 })
end)

test("a record showing only its label takes a layer and its rays; none without the text or the label", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local labelled = record(env, -1, 10, 2, { bar_on = false, label = "Carapace" })
	local bar = record(env, 1, 10, 2)
	local closed = record(env, 0, 10, 2, { bar_on = false, vis = 0, alpha = 0, label = "Carapace" })

	t.eq(draw_texts(Draw, st, e, { labelled, closed, bar }, 0.01), 1)

	local texts = calls_of(e, "text")

	t.eq(#texts, 1)
	t.eq(texts[1].text, "Carapace")
	t.eq(texts[1].pos[3], 5, "the first record's layer")
	t.eq(calls_of(e, "rect")[1].pos[3], 3 + 10 + 3, "the bar's, one record later")
	t.eq(st.n_drawn, 2)
	t.eq(st.n_seen, 2)
	t.eq(st.seen[1], labelled)
	t.eq(closed.in_view, false)

	labelled.label = false
	draw_texts(Draw, st, e, { labelled, bar }, 0.01)
	t.eq(#calls_of(e, "text"), 0)
	t.eq(st.n_drawn, 1)
	labelled.label = "Carapace"
	e.draws = {}
	Draw.draw(st, { labelled, bar }, 2, e.camera, renderer(), settings())
	t.eq(#calls_of(e, "text"), 0)
	t.eq(e.draws[1].pos[3], 6)
end)

test("engine calls: 2 per label with the frame's shared colour and box, 3 at another alpha; a DPS report has a colour of its own", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local counts = e.counts
	local recs = {}

	for i = 1, 3 do
		recs[i] = record(env, i - 2, 10, 2, { bar_on = false, label = "Flak Armour", dps_text = i == 2 and "9 DPS" or false })
	end

	local function frame()
		for name in pairs(counts) do
			counts[name] = nil
		end

		draw_texts(Draw, st, e, recs, 0)

		local total = 0

		for _, n in pairs(counts) do
			total = total + n
		end

		return total
	end

	frame()
	-- 6 for the camera, 5 per record to place it; per text (3 labels, 1 report) a position and the
	-- call; once per frame the box, the labels' colour and the report's.
	t.eq(frame(), 6 + 3 * 5 + 4 * 2 + 1 + 2)
	t.eq(counts["Color.create"], 2)

	for i = 1, 3 do
		recs[i].alpha = 0.5
	end

	t.eq(frame(), 6 + 3 * 5 + 4 * 3 + 1)
end)

test("engine calls: 2 per DPS report with the frame's shared colour and box, 3 at another alpha", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local counts = e.counts
	local recs = {}

	for i = 1, 3 do
		recs[i] = record(env, i - 2, 10, 2, { bar_on = false, dps_text = i .. " DPS" })
	end

	local function frame()
		for name in pairs(counts) do
			counts[name] = nil
		end

		draw_texts(Draw, st, e, recs, 0)

		local total = 0

		for _, n in pairs(counts) do
			total = total + n
		end

		return total
	end

	frame()
	-- 6 for the camera, 5 per record to place it; per report a position and the call; once per frame
	-- the box and the colour.
	t.eq(frame(), 6 + 3 * 5 + 3 * 2 + 1 + 1)
	t.eq(counts["Color.create"], 1)

	for i = 1, 3 do
		recs[i].alpha = 0.5
	end

	t.eq(frame(), 6 + 3 * 5 + 3 * 3 + 1)
end)

test("a record with numbers and its bar off takes a layer; the records' layers count both kinds", function(t)
	local Draw, st, e, env = new_draw(t)
	local text_only = give(e, record(env, -1, 10, 2, { bar_on = false }), { { value = 5 } })
	local bar = record(env, 1, 10, 2)
	local quiet = record(env, 0, 10, 2, { bar_on = false })

	t.eq(draw_texts(Draw, st, e, { text_only, quiet, bar }, 0.01), 1, "one bar")
	t.eq(st.n_drawn, 2, "two records drawn")
	t.eq(calls_of(e, "text")[1].pos[3], 5, "the text-only record's layer")
	t.eq(calls_of(e, "rect")[1].pos[3], 3 + 10 + 3, "the bar's, one record later")
	t.eq(st.n_seen, 2, "both are listed for their rays; the one with nothing is not")
	t.eq(st.seen[1], text_only)
	t.eq(st.seen[2], bar)

	-- Without texts the bar-off record is skipped: the bar is the first again.
	e.draws = {}
	Draw.draw(st, { text_only, quiet, bar }, 3, e.camera, renderer(), settings())
	t.eq(e.draws[1].pos[3], 6)
	t.eq(st.n_seen, 1)
end)

-- Where an enemy at (0, 10, 2) can go: `place` moves its unit, the others change the record. In all of them its bar and
-- its numbers are not drawn. `calls`: the engine calls to place it, with or without numbers.
local NOT_DRAWN = {
	{ name = "behind the camera", place = { 0, -5 }, calls = 2 },
	{ name = "beyond 25 m", place = { 0, 30 }, calls = 2 },
	{ name = "at the camera", place = { 0, 0.05 }, calls = 2 },
	{ name = "off the screen", place = { 15, 10 }, calls = 5 },
	{ name = "behind a wall", fields = { alpha = 0 }, calls = 5, in_view = true },
	{ name = "with its window over", fields = { vis = 0, alpha = 0 }, calls = 0 },
	{ name = "with its window over and its bar off", fields = { vis = 0, alpha = 0, bar_on = false }, calls = 0 },
	{ name = "no longer ALIVE", gone = true, calls = 0 },
}

local function not_drawn(env, case)
	local place = case.place or { 0, 10 }
	local rec = record(env, place[1], place[2], 2, case.fields)

	if case.gone then
		env.G.ALIVE[rec.unit] = nil
	end

	return rec
end

test("a record is in view only while it has something to show there, whatever it was before", function(t)
	local Draw, st, e, env = new_draw(t)
	local rec = give(e, record(env, 0, 10, 2), { { value = 5, time = 1 } })

	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(rec.in_view, true)
	rec.vis, rec.alpha = 0, 0
	draw_texts(Draw, st, e, { rec }, 0.01)
	t.eq(rec.in_view, false, "its window over, its numbers still counting down")
	t.eq(rec.num_head.time, 1.02)
end)

test("numbers count down once a frame while their record is not drawn, in view or not", function(t)
	for _, nearest in ipairs({ false, true }) do
		local Draw, st, e, env = new_draw(t)
		local recs = {}

		st.nearest = nearest

		for i, case in ipairs(NOT_DRAWN) do
			recs[i] = give(e, not_drawn(env, case), { { value = 5, time = 1 }, { value = 6, time = 0.5, etime = 0.1, expanding = true } })
		end

		for frame = 1, 3 do
			draw_texts(Draw, st, e, recs, 0.01)
			t.eq(#e.draws, 0, "nothing drawn")
			t.eq(st.n_drawn, 0)

			for i, case in ipairs(NOT_DRAWN) do
				local newest, older = numbers_of(recs[i])[1], numbers_of(recs[i])[2]

				t.near(newest.time, 0.5 + 0.01 * frame, 1e-12, case.name)
				t.near(newest.etime, 0.1 + 0.01 * frame, 1e-12, case.name .. ": its expand")
				t.near(older.time, 1 + 0.01 * frame, 1e-12, case.name .. ": the older one")
				t.eq(recs[i].in_view, case.in_view == true, case.name .. ": in view")
			end

			-- Listed for rays only with something to show: the one behind a wall.
			t.eq(st.n_seen, 1)
			t.eq(st.seen[1].alpha, 0)
			t.eq(st.seen[1].vis, 1)
		end

		-- Under a HUD alpha of 0 too.
		local rec = give(e, record(env, 0, 10, 2), { { value = 5, time = 1 } })

		draw_texts(Draw, st, e, { rec }, 0.01, nil, renderer(), settings({ alpha_multiplier = 0 }))
		t.eq(#e.draws, 0)
		t.eq(rec.num_head.time, 1.01)
	end
end)

test("engine calls: 2 per text with the frame's shared colours and box, 3 at another alpha", function(t)
	local Draw, st, e, env = new_draw(t)
	local counts = e.counts
	local recs = {}

	for i = 1, 3 do
		recs[i] = give(e, record(env, i - 2, 10, 2, { bar_on = false }), {
			{ value = 5, time = 1 }, { value = 6, time = 1, ws = true },
		})
	end

	local function frame(fields)
		for name in pairs(counts) do
			counts[name] = nil
		end

		draw_texts(Draw, st, e, recs, 0, nil, renderer(), settings(fields))

		local total = 0

		for _, n in pairs(counts) do
			total = total + n
		end

		return total
	end

	frame()

	-- 6 for the camera, 5 per record to place it; per text a position and the call; once per frame
	-- the box and the white and yellow colours.
	t.eq(frame(), 6 + 3 * 5 + 6 * 2 + 1 + 2)
	t.eq(counts["Gui2.slug_text"], 6)
	t.eq(counts["Color.create"], 2)

	-- At another alpha each text makes its colour.
	for i = 1, 3 do
		recs[i].alpha = 0.5
	end

	t.eq(frame(), 6 + 3 * 5 + 6 * 3 + 1)
end)

test("with texts off nothing reads a record's numbers, and the calls are R1's", function(t)
	local Draw, st, e, env = new_draw(t)
	local TEXT_FIELDS = { n_num = true, num_head = true, num_next = true, nums_on = true, label = true,
		label_zoned = true, dps_text = true, dps_t = true }
	local reads = 0

	-- A record behind a proxy that counts reads of R2's fields.
	local function proxy(rec)
		return setmetatable({}, {
			__index = function(_, key)
				if TEXT_FIELDS[key] then
					reads = reads + 1
				end

				return rec[key]
			end,
			__newindex = function(_, key, value)
				rec[key] = value
			end,
		})
	end

	local plain = { record(env, -1, 10, 2), record(env, 0, 10, 2, { vis = 0 }), record(env, 1, 10, 2, { bar_on = false }) }
	local numbered = {}

	for i = 1, 3 do
		local rec = record(env, i - 2, 10, 2)

		for k, v in pairs(plain[i]) do
			rec[k] = v
		end

		numbered[i] = proxy(give(e, rec, { { value = 5, time = 1 } }))
	end

	draw(Draw, st, e, plain)

	local expected = e.draws

	for _, text in ipairs({ false, nil }) do
		e.draws = {}
		Draw.draw(st, numbered, 3, e.camera, renderer(), settings(), 0.01, text, numbered, 3)
		t.same(e.draws, expected, "the same calls as records without numbers")
	end

	t.eq(reads, 0, "no text field read")

	for i = 1, 3 do
		t.eq(numbered[i].num_head.time, 1, "and no number older")
	end
end)

-- ---------------------------------------------------------------------------
-- Numbered candidates
-- ---------------------------------------------------------------------------

-- A numbered candidate: a candidate's fields (no window, transparent) with numbers.
local function member(e, env, x, y, z, specs)
	return give(e, record(env, x, y, z, { vis = 0, alpha = 0, bar_on = false, state = 1 }), specs or { { value = 5, time = 1 } })
end

-- The engine calls of one frame.
local function engine_calls(Draw, st, e, recs, numc)
	local total = 0

	for name in pairs(e.counts) do
		e.counts[name] = nil
	end

	draw_texts(Draw, st, e, recs, 0, numc)

	for _, n in pairs(e.counts) do
		total = total + n
	end

	return total
end

test("a numbered candidate counts its numbers down wherever it is, draws nothing, takes no layer and gets no ray", function(t)
	for _, nearest in ipairs({ false, true }) do
		local Draw, st, e, env = new_draw(t)
		local bar = record(env, 1, 10, 2)
		local candidates = { member(e, env, 0, 10, 2, { { value = 5, time = 1 }, { value = 6, time = 0.5 } }) }

		for i, case in ipairs(NOT_DRAWN) do
			local place = case.place or { 0, 10 }

			candidates[i + 1] = member(e, env, place[1], place[2], 2, { { value = 5, time = 1 }, { value = 6, time = 0.5 } })
			env.G.ALIVE[candidates[i + 1].unit] = not case.gone or nil
		end

		st.nearest = nearest

		for frame = 1, 3 do
			t.eq(draw_texts(Draw, st, e, { bar }, 0.01, candidates), 1)
			t.eq(#calls_of(e, "text"), 0)
			t.eq(#e.draws, 2, "the bar's fill and end cap only")
			t.eq(e.draws[1].pos[3], 6, "the bar's layer is the first")
			t.eq(st.n_drawn, 1)
			t.eq(st.n_seen, 1)
			t.eq(st.seen[1], bar)

			for i = 1, #candidates do
				t.near(numbers_of(candidates[i])[1].time, 0.5 + 0.01 * frame, 1e-12, "candidate " .. i)
				t.near(numbers_of(candidates[i])[2].time, 1 + 0.01 * frame, 1e-12, "candidate " .. i .. ": the older one")
				t.eq(candidates[i].in_view, false, "candidate " .. i)
			end
		end
	end
end)

-- What an enemy costs while its numbers only count down: nothing as a candidate, and as a record what it costs
-- without numbers. Used by the planted defects below as well.
local function check_engine_calls(t, sources)
	local Draw, st, e, env = new_draw(t, sources)

	-- 6 for the camera.
	t.eq(engine_calls(Draw, st, e, {}, {}), 6)

	for _, case in ipairs(NOT_DRAWN) do
		local place = case.place or { 0, 10 }
		local with, without = give(e, not_drawn(env, case), { { value = 5 }, { value = 6 } }), not_drawn(env, case)
		local candidate = member(e, env, place[1], place[2], 2)

		-- The first frame of a record that is placed also looks its head node up.
		engine_calls(Draw, st, e, { with, without }, {})
		t.eq(engine_calls(Draw, st, e, { without }, {}), 6 + case.calls, case.name)
		t.eq(engine_calls(Draw, st, e, { with }, {}), 6 + case.calls, case.name .. ", with numbers")
		t.eq(engine_calls(Draw, st, e, {}, { candidate }), 6, case.name .. ", a candidate")
		t.eq(candidate.node, 0, "its head node is not looked up")
	end
end

test("engine calls: none for a numbered candidate, and none for the numbers of a record that is not drawn", function(t)
	check_engine_calls(t)
end)

test("over the culling grid numbers count down once a frame, in view or not, and only the records are placed", function(t)
	local Draw, st, e, env = new_draw(t)
	local recs, candidates = {}, {}

	for _, dy in ipairs({ -3, 0.05, 0.15, 1, 4, 12, 20, 24.9, 25.1 }) do
		local depth = math.abs(dy)

		for _, kx in ipairs({ -1.5, -1.01, -0.99, -0.5, 0, 0.5, 0.99, 1.01, 1.5 }) do
			for _, kz in ipairs({ -0.7, -0.57, -0.55, 0, 0.55, 0.57, 0.7 }) do
				recs[#recs + 1] = give(e, record(env, kx * depth, dy, 2 + kz * depth), { { value = 5, time = 1 } })
				candidates[#candidates + 1] = member(e, env, kx * depth, dy, 2 + kz * depth)
			end
		end
	end

	-- The frustum knob's checks of the records alone, then with the candidates.
	st.dev = { frustum_check = true }
	draw_texts(Draw, st, e, recs, 0.01, {})

	local record_checks = st.n_frustum_checks

	st.n_frustum_checks = 0
	draw_texts(Draw, st, e, recs, 0.01, candidates)

	local in_view = 0

	for i = 1, #recs do
		t.near(recs[i].num_head.time, 1.02, 1e-12, "record " .. i)
		t.near(candidates[i].num_head.time, 1.01, 1e-12, "candidate " .. i)
		t.eq(candidates[i].in_view, false, "candidate " .. i)
		in_view = in_view + (recs[i].in_view and 1 or 0)
	end

	t.ok(in_view >= 60 and in_view <= #recs - 60, "records in view: " .. in_view)
	t.eq(#calls_of(e, "text"), in_view, "a number drawn for each record in view")
	t.ok(record_checks > 0)
	t.eq(st.n_frustum_checks, record_checks, "no check for a candidate")
	t.eq(st.n_frustum_mismatches, 0)
end)

-- Two enemies with the same random numbers: one stays in view and is drawn in every frame, the other is in and out of it,
-- transparent, no longer ALIVE or a numbered candidate for random stretches. After every frame their lists are the same,
-- field by field, so the other's count down once a frame, no more and no less, also in the frames in which it changes; and
-- when both are drawn, so are their texts, but for the place. The pool gets every number back. Used by the planted
-- defects below as well.
local function check_countdown(t, sources)
	local rng = 20261227

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local ways = #NOT_DRAWN + 1
	local reached, returns, crits, gone_away = {}, 0, 0, 0

	for fight = 1, 60 do
		local Draw, st, e, env = new_draw(t, sources)
		local specs = {}

		st.nearest = fight % 2 == 0

		for i = 1, random(5) do
			local crit = random(4) == 1

			specs[i] = { value = random(300), time = (random(301) - 1) / 100, etime = (random(26) - 1) / 100, expanding = crit or random(2) == 1,
				shrink = random(2) == 1, ws = random(3) == 1, crit = crit }
			crits = crits + (crit and 1 or 0)
		end

		local stays, other = give(e, record(env, -2, 10, 2), specs), give(e, record(env, 2, 10, 2), specs)
		local unit = other.unit
		local way, left = false, 10

		for frame = 1, 200 do
			local where = "fight " .. fight .. ", frame " .. frame

			if left == 0 then
				-- Every other stretch it is in view.
				way = not way and random(ways) or false
				left = random(40)
				returns = returns + (not way and other.n_num > 0 and 1 or 0)
			end

			left = left - 1

			local case = way and NOT_DRAWN[way] or {}
			local candidate = way == ways

			unit.x, unit.y = case.place and case.place[1] or 2, case.place and case.place[2] or 10
			env.G.ALIVE[unit] = not case.gone or nil
			other.vis, other.alpha, other.bar_on = 1, 1, true

			for name, value in pairs(case.fields or candidate and { vis = 0, alpha = 0, bar_on = false } or {}) do
				other[name] = value
			end

			local before = other.n_num
			local dt = (random(28) + 4) / 1000

			draw_texts(Draw, st, e, candidate and { stays } or { stays, other }, dt, candidate and { other } or {})
			t.eq(other.n_num, stays.n_num, where)
			reached[way or 0] = true
			gone_away = gone_away + (way and before - other.n_num or 0)

			local a, b = numbers_of(stays), numbers_of(other)

			for i = 1, #a do
				t.same({ b[i].value, b[i].time, b[i].etime, b[i].expanding, b[i].shrink, b[i].ws, b[i].crit },
					{ a[i].value, a[i].time, a[i].etime, a[i].expanding, a[i].shrink, a[i].ws, a[i].crit }, where .. ": number " .. i)
			end

			local texts = calls_of(e, "text")

			t.eq(#texts, way and before or 2 * before, where .. ": texts")

			for i = 1, way and 0 or before do
				local first, second = texts[i], texts[before + i]

				t.same({ second.text, second.font_size, second.color }, { first.text, first.font_size, first.color }, where)
			end
		end

		t.eq(stays.n_num, 0, "all ran out")
		t.eq(e.pool.n_live, 0)
		t.eq(e.pool.n_free, e.pool.n_created, "every number is back in the pool")
	end

	for way = 0, ways do
		t.ok(reached[way], "reached: " .. way)
	end

	t.ok(returns > 20 and crits > 20 and gone_away > 20, "drawn again " .. returns .. ", critical " .. crits ..
		", run out unseen " .. gone_away)
end

test("numbers out of view are as old as in view, in every frame, and drawn again as if never away", function(t)
	check_countdown(t)
end)

test("back in view after more than 3 s nothing is left of the numbers, back earlier each has the rest of its time, at its plain size", function(t)
	for _, nearest in ipairs({ false, true }) do
		local Draw, st, e, env = new_draw(t)
		-- A hit in the frame in which the enemy leaves the view: its number has not popped in yet.
		local new = { value = 50, time = 0, etime = 0, expanding = true }
		local rec = give(e, record(env, 0, 10, 2), { new })
		local crit = give(e, record(env, 1, 10, 2), { { value = 70, time = 0, etime = 0, expanding = true, crit = true } })

		st.nearest = nearest

		-- 64 frames a second, so 3 s are exact: 192 frames.
		local function frames(count, y)
			rec.unit.y, crit.unit.y = y, y

			for _ = 1, count do
				draw_texts(Draw, st, e, { rec, crit }, 1 / 64)
			end
		end

		frames(96, -5)
		t.eq(#calls_of(e, "text"), 0)
		frames(1, 10)

		local texts = calls_of(e, "text")

		t.eq(#texts, 2)
		t.near(texts[1].font_size, 17 * 1.2, 1e-12, "no bonus: it does not pop in when it comes back")
		t.near(texts[2].font_size, 17 * 1.5, 1e-12, "nor does a critical one")
		-- The other half of its time: drawn once more in the frame in which it is over, then gone.
		frames(95, 10)
		t.eq(rec.n_num + crit.n_num, 2)
		frames(1, 10)
		t.eq(#calls_of(e, "text"), 2)
		t.eq(rec.n_num + crit.n_num, 0)
		frames(1, 10)
		t.eq(#calls_of(e, "text"), 0)

		-- Away for longer than its time.
		give(e, rec, { new, new })
		frames(193, 30)
		t.eq(rec.n_num, 0, "run out beyond 25 m")
		t.eq(e.pool.n_live, 0)
		frames(1, 10)
		t.eq(#calls_of(e, "text"), 0, "no old number")
	end
end)

-- Each { name, text, planted text, check }: HealthbarsDraw.lua with it must fail the check.
test("planted defects of the numbers' countdown each fail the checks", function(t)
	local path = MOD_DIR .. "HealthbarsDraw.lua"
	local file = assert(io.open(t.root .. path, "rb"))
	local text = file:read("*a"):gsub("\r\n", "\n")

	file:close()

	local shows = "\t\tif e.vis > 0 and (e.bar_on or n_num > 0 or text and (e.dps_text or e.label) or grid and e.g_n > 0) then\n"
	local count = "\t\tif n_num > 0 and not (A > 0) then\n"
	local member_count = "\t\t\tnumbers(numc[i], dt)\n"
	local DEFECTS = {
		{ "a record placed for its numbers alone", shows, "\t\tif n_num > 0 or" .. shows:sub(5), check_engine_calls },
		{ "a candidate placed", member_count, "\t\t\tst.Unit_world_position(numc[i].unit, 1)\n" .. member_count, check_engine_calls },
		{ "numbers that stand still out of view", count, "\t\tif n_num > 0 and in_view and not (A > 0) then\n", check_countdown },
		{ "numbers that stand still in view when not drawn", count, "\t\tif n_num > 0 and not in_view then\n", check_countdown },
		{ "numbers that stand still for a record without a window", count,
			"\t\tif n_num > 0 and e.vis > 0 and not (A > 0) then\n", check_countdown },
		{ "numbers that stand still once the unit is no longer ALIVE", count,
			"\t\tif n_num > 0 and alive[e.unit] and not (A > 0) then\n", check_countdown },
		{ "drawn numbers counted down twice", count, "\t\tif n_num > 0 then\n", check_countdown },
		{ "candidates' numbers that stand still", member_count, "", check_countdown },
		{ "candidates' numbers counted down twice", member_count, member_count .. member_count, check_countdown },
	}

	for i = 1, #DEFECTS do
		local name, old, new, check = DEFECTS[i][1], DEFECTS[i][2], DEFECTS[i][3], DEFECTS[i][4]
		local first = text:find(old, 1, true)

		t.ok(first and not text:find(old, first + 1, true), name .. ": the defect's text is in the file once")

		local ok, err = pcall(check, t, { [path] = text:sub(1, first - 1) .. new .. text:sub(first + #old) })

		t.ok(not ok and tostring(err):find("expected") ~= nil, name .. ": a check fails: " .. tostring(err))
	end
end)

test("a numbered candidate's last number goes back to the pool in the frame it runs out; nothing without texts", function(t)
	local Draw, st, e, env = new_draw(t)
	local candidate = member(e, env, 0, 10, 2, { { value = 5, time = 3 } })

	-- Without texts, or with an empty list, the candidates are not looked at.
	e.draws = {}
	Draw.draw(st, {}, 0, e.camera, renderer(), settings(), 0.01, nil, { candidate }, 1)
	Draw.draw(st, {}, 0, e.camera, renderer(), settings(), 0.01, true, { candidate }, 0)
	t.eq(candidate.n_num, 1)

	draw_texts(Draw, st, e, {}, 0.01, { candidate })
	t.eq(candidate.n_num, 0)
	t.eq(candidate.num_head, false)
	t.eq(e.pool.n_live, 0)
	t.eq(e.pool.n_free + e.pool.n_live, e.pool.n_created)

	-- A list member with no numbers left changes nothing.
	draw_texts(Draw, st, e, {}, 0.01, { candidate })
	t.eq(candidate.n_num, 0)
	t.eq(e.pool.n_free, e.pool.n_created)
end)

-- ---------------------------------------------------------------------------
-- The status grid
-- ---------------------------------------------------------------------------

local ICON = "content/ui/materials/icons/presets/preset_13"
local ICON_2 = "content/ui/materials/icons/presets/preset_04"

-- A slot cache as HealthbarsLayout.lua's Layout.write_overhead fills it, at the overhead grid's
-- places (row 1 from slot 1, row 2 from slot 9; `label` for the label's row): each spec's slot,
-- icon (mat) and colour (ia, ir, ig, ib), text (txt), font size (fs), alignment (cen) and text
-- colour (ta, tr, tg, tb), a dark edge (edge), and since when its icon pulses (warn), by name.
local function grid_cache(template, specs, label)
	local _, Layout = template.get_status()
	local geom = Layout.overhead_grid(template.size[1], template.size[2])
	local ys = label and geom.y_label or geom.y
	local slots, ni, nt, gl, edge = {}, 0, 0, 0, false

	for i = 1, #specs do
		local s = specs[i]
		local slot = s.slot or i

		slots[i] = {
			slot = slot, x = geom.x[slot], y = ys[slot], mat = s.mat or false, ia = s.ia or 255, ir = s.ir or 255,
			ig = s.ig or 255, ib = s.ib or 255, txt = s.txt or false, fs = s.fs or 14, cen = s.cen == true,
			wx = s.wide and (s.cen and geom.x[slot] or geom.x[slot] - 2) or false, ty = false, ta = s.ta or 255, tr = s.tr or 255, tg = s.tg or 255, tb = s.tb or 0,
			warn = s.warn or false,
		}
		edge = s.edge and i or edge
		ni = ni + (s.mat and 1 or 0)
		nt = nt + (s.txt and 1 or 0)
		gl = gl + (s.txt and #s.txt or 0)
	end

	return { slots = slots, made = #specs, n = #specs, ni = ni, nt = nt, gl = gl, edge = edge }
end

-- `rec` with the slot cache of `specs`.
local function give_grid(template, rec, specs, label)
	rec.grid = grid_cache(template, specs, label)
	rec.g_n = #specs

	return rec
end

-- One frame with the grid (and the texts when `text`).
local function draw_grid(Draw, st, e, recs, ui_renderer, render_settings, text)
	e.draws = {}

	return Draw.draw(st, recs, #recs, e.camera, ui_renderer or renderer(), render_settings or settings(), 0.01, text,
		nil, 0, true)
end

-- A status slot's text options as the draw hands them over: the native's four keys (draw_stubs.lua)
-- and script_draw_text's five, render_pass only with a base render pass.
local function slot_options(centred, color_, fields)
	local o = {
		line_spacing = 1.2,
		horizontal_alignment = centred and "h_center" or "h_right",
		vertical_alignment = centred and "v_center" or "v_bottom",
		shadow = true,
		material_flags = 0,
		flags = FONT_DATA.render_flags,
		color = color_,
		snap_pixel_positions = false,
	}

	for k, v in pairs(fields or {}) do
		o[k] = v
	end

	return o
end

test("the grid: after the bar, each slot's icon then its text, in slot order, where the marker widget's passes put them", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2), {
		{ slot = 1, mat = ICON, ia = 255, ir = 255, ig = 0, ib = 0, txt = "16", fs = 14 },
		{ slot = 2, mat = ICON_2, txt = "35%", fs = 11, cen = true },
		{ slot = 9, mat = ICON, ir = 255, ig = 102, ib = 0 },
		{ slot = 10, txt = "3", fs = 10, cen = true, ta = 255, tr = 0, tg = 255, tb = 0 },
	})

	t.eq(draw_grid(Draw, st, e, { rec }), 1, "one bar")

	local d = e.draws
	local kinds = {}

	for i = 1, #d do
		kinds[i] = d[i].kind
	end

	t.same(kinds, { "rect", "bitmap", "bitmap", "text", "bitmap", "text", "bitmap", "text" })
	-- Pixel (960, 540), layer 3. A slot's pass: the 25 x 25 box centred on the pivot (-12.5), moved
	-- by the slot's offset: x -60 + 12.5 + 29 per column, y -(3 + 5 + 12.5) and 29 up per row.
	t.eq(d[3].material, ICON)
	t.same(d[3].pos, { 900, 507, 13 })
	t.same(d[3].size, { 25, 25, 0 })
	t.same(d[3].color, { 255, 255, 0, 0 })
	t.eq(d[3].flags, 0, "the bars' material flags")
	t.eq(d[4].text, "16")
	t.same(d[4].pos, { 900, 507, 14 })
	t.same(d[4].size, { 25, 25, 0 })
	t.eq(d[4].font_size, 14)
	t.eq(d[4].font, FONT_DATA.path, "the logic pass's font, nameplates")
	t.same(d[4].options, slot_options(false, { 255, 255, 255, 0 }))
	t.same(d[5].pos, { 929, 507, 13 })
	t.eq(d[6].text, "35%")
	t.eq(d[6].font_size, 11)
	t.same(d[6].options, slot_options(true, { 255, 255, 255, 0 }))
	t.same(d[7].pos, { 900, 478, 13 }, "slot 9: the second row")
	t.same(d[7].color, { 255, 255, 102, 0 })
	t.same(d[8].pos, { 929, 478, 14 }, "slot 10, a text without an icon")
	t.same(d[8].color, { 255, 0, 255, 0 })
	t.eq(st.n_grid_records, 1)
	t.eq(st.n_grid_icons, 3)
	t.eq(st.n_grid_texts, 3)
	t.eq(st.n_grid_glyphs, 2 + 3 + 1)

	-- The label's row: the cache's places, 20 lower.
	give_grid(template, rec, { { slot = 1, mat = ICON } }, true)
	draw_grid(Draw, st, e, { rec })
	t.same(calls_of(e, "bitmap")[2].pos, { 900, 487, 13 })
end)

test("the grid after a record's texts and bar; a record with only slots takes a layer and its rays", function(t)
	local Draw, st, e, env, template = new_text_draw(t)
	local labelled = give_grid(template, record(env, -1, 10, 2, { label = "Flak Armour" }), { { mat = ICON, txt = "2" } })
	local slots_only = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), { { mat = ICON } })
	local closed = give_grid(template, record(env, 0.5, 10, 2, { bar_on = false, vis = 0, alpha = 0 }), { { mat = ICON } })
	local bar = record(env, 1, 10, 2)

	t.eq(draw_grid(Draw, st, e, { labelled, slots_only, closed, bar }, nil, nil, true), 2)

	local kinds = {}

	for i = 1, #e.draws do
		kinds[i] = e.draws[i].kind .. ":" .. e.draws[i].pos[3]
	end

	-- The label (layer 3 + 2), the bar, the slot; the slots-only record one layer later; the bar
	-- two later.
	t.same(kinds, { "text:5", "rect:6", "bitmap:7", "bitmap:13", "text:14", "bitmap:23", "rect:26", "bitmap:27" })
	t.eq(st.n_drawn, 3)
	t.eq(st.n_seen, 3)
	t.eq(st.seen[2], slots_only)
	t.eq(closed.in_view, false, "a closed window is not projected")
	t.eq(st.n_grid_records, 2)

	-- Without the grid nothing of it: the slots-only record is skipped, the bar is the second.
	e.draws = {}
	Draw.draw(st, { labelled, slots_only, closed, bar }, 4, e.camera, renderer(), settings(), 0.01, true, nil, 0)
	t.eq(#calls_of(e, "bitmap"), 2, "the end caps")
	t.eq(st.n_drawn, 2)
	t.eq(st.n_grid_records, 0)
	t.eq(slots_only.in_view, false)

	-- A record with an empty cache shows nothing through it.
	slots_only.g_n = 0
	draw_grid(Draw, st, e, { slots_only, bar })
	t.eq(st.n_drawn, 1)
end)

test("the grid at the HUD scale: places and the 25 x 25 size scaled with the 1-px floor, the font size too", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "16", fs = 14 }, { slot = 2, txt = "100%", fs = 9, cen = true },
	})

	for _, P in ipairs({ 1, 1.3333, 0.75 }) do
		-- RESOLUTION_LOOKUP's scale is not the font's: the text pass takes the renderer's.
		st.resolution.scale = 1.5
		draw_grid(Draw, st, e, { rec }, nil, settings({ scale = P, inverse_scale = 1 / P }))
		st.resolution.scale = 1

		local icon, text, text2 = e.draws[1], e.draws[2], e.draws[3]
		local xb, yb = 960 * (1 / P), 540 * (1 / P)

		t.eq(icon.pos[1], ((xb + -12.5) + -47.5) * P, "x at " .. P)
		t.eq(icon.pos[2], ((yb + -12.5) + -20.5) * P, "y at " .. P)
		t.eq(icon.pos[3], 13)
		t.same(icon.size, { 25 * P, 25 * P, 0 })
		t.same(text.pos, { icon.pos[1], icon.pos[2], 14 })
		t.same(text.size, icon.size)
		t.eq(text.font_size, 14 * P)
		t.eq(text2.font_size, 9 * P)
		t.eq(text2.pos[1], ((xb + -12.5) + -18.5) * P)
		-- One icon, two texts, "16" and "100%".
		t.same({ st.n_grid_records, st.n_grid_icons, st.n_grid_texts, st.n_grid_glyphs }, { 1, 1, 2, 6 })
	end

	-- At 0.05: the font sizes below 1 become 1, the size 1.25 stays; a place less than a pixel into
	-- the screen becomes 1.
	draw_grid(Draw, st, e, { rec }, nil, settings({ scale = 0.05, inverse_scale = 20 }))
	t.eq(e.draws[2].font_size, 1)
	t.eq(e.draws[3].font_size, 1)
	t.same(e.draws[1].size, { 1.25, 1.25, 0 })

	-- A pixel that puts slot 1's box 0.5 units into the screen at scale 1: x and y become 1.
	local corner = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), { { slot = 1, mat = ICON, txt = "1" } })
	local X, Y = 60.5, 33.5

	-- The pinhole camera's pixel for an anchor at depth 10: 960 + 96 * x, 540 + 96 * (z - 2).
	corner.unit.x = (X - 960) / 96
	corner.unit.z = (Y - 540) / 96 + 2 - 2

	draw_grid(Draw, st, e, { corner })
	t.eq(e.draws[1].pos[1], 1, "x on the floor")
	t.eq(e.draws[1].pos[2], 1, "y on the floor")
	t.eq(e.draws[2].pos[1], 1)
	t.eq(e.draws[2].pos[2], 1)

	-- At a scale below 0.04 the size is 1 x 1.
	draw_grid(Draw, st, e, { rec }, nil, settings({ scale = 0.02, inverse_scale = 50 }))
	t.same(e.draws[1].size, { 1, 1, 0 })
end)

-- A slot's text that needs more than 25 units (Status.present's wide): its box is 29 wide.
test("the grid: a wide text's box keeps the slot's right edge, a centred one's its middle; made once per frame that has one", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "~88", fs = 16, wide = true }, { slot = 2, mat = ICON, txt = "8", fs = 24 },
		{ slot = 3, txt = "88", fs = 23, cen = true, wide = true }, { slot = 4, mat = ICON, txt = "88", fs = 14 },
	})

	for _, P in ipairs({ 1, 1.3333, 0.75 }) do
		draw_grid(Draw, st, e, { rec }, nil, settings({ scale = P, inverse_scale = 1 / P }))

		local d = e.draws
		local icon, wide, centred, plain = d[1], d[2], d[5], d[7]
		local xb = 960 * (1 / P)

		-- The icon and the texts in the slot's own box as ever.
		t.same(icon.size, { 25 * P, 25 * P, 0 })
		t.eq(icon.pos[1], ((xb + -12.5) + -47.5) * P)
		t.same(plain.size, icon.size, "the next text in the slot's own box again")
		t.eq(plain.pos[1], ((xb + -12.5) + 39.5) * P)
		t.same(d[4].size, icon.size)
		-- 29 wide, 25 high.
		t.same(wide.size, { 29 * P, 25 * P, 0 })
		t.same(centred.size, wide.size)
		t.eq(wide.pos[1], ((xb + -14.5) + -49.5) * P)
		t.near(wide.pos[1] + wide.size[1], icon.pos[1] + icon.size[1], 1e-9, "right edge")
		t.eq(wide.pos[2], icon.pos[2])
		-- Slot 3's middle: x 10.5 from the bar's.
		t.near(centred.pos[1] + centred.size[1] * 0.5, (xb + 10.5) * P, 1e-9, "middle")
	end

	-- The frame's other HUD scale gives another size: none is kept.
	draw_grid(Draw, st, e, { rec }, nil, settings({ scale = 2, inverse_scale = 0.5 }))
	t.same(e.draws[2].size, { 58, 50, 0 })

	-- A box that starts less than a pixel into the screen starts at 1; one left of it stays there.
	local corner = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "88", fs = 23, wide = true } })

	for _, case in ipairs({ { 64.5, 1 }, { 61, -3 } }) do
		corner.unit.x = (case[1] - 960) / 96
		draw_grid(Draw, st, e, { corner })
		t.near(e.draws[2].pos[1], case[2], 1e-9, "x at " .. case[1])
	end

	-- One Vector3 more per frame with a wide text, whatever their number; none without.
	local function vectors(specs)
		local recs = {}

		for i = 1, 3 do
			recs[i] = give_grid(template, record(env, i - 2, 10, 2, { bar_on = false }), specs)
		end

		draw_grid(Draw, st, e, recs)
		e.counts["Vector3"] = 0
		draw_grid(Draw, st, e, recs)

		return e.counts["Vector3"]
	end

	local plain = vectors({ { mat = ICON, txt = "88" }, { slot = 2, txt = "88" } })

	t.eq(vectors({ { mat = ICON, txt = "88", wide = true }, { slot = 2, txt = "88", wide = true } }), plain + 1)
end)

test("the grid's colours: alpha times the record's, the HUD's and the distance fade's, RGB times the intensity, per call", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false, alpha = 0.4 }), {
		{ mat = ICON, ia = 200, ir = 100, ig = 50, ib = 25, txt = "3", ta = 255, tr = 255, tg = 255, tb = 0 },
	})

	draw_grid(Draw, st, e, { rec }, renderer({ alpha_multiplier = 0.5, color_intensity_multiplier = 0.5 }),
		settings({ alpha_multiplier = 0.8, color_intensity_multiplier = 0.8 }))

	-- 10 m: inside the fade's near distance, so its value is 1.
	local A = 0.5 * 0.8 * 0.4
	local I = 0.8 * 0.5

	t.same(e.draws[1].color, { 200 * A, 100 * I, 50 * I, 25 * I })
	t.same(e.draws[2].color, { 255 * A, 255 * I, 255 * I, 0 * I })

	-- Alpha 0: nothing, as for bars and texts.
	rec.alpha = 0
	draw_grid(Draw, st, e, { rec })
	t.eq(#e.draws, 0)
	t.eq(st.n_grid_records, 0)
end)

test("the dark edge: four black copies one layer under the marked icon alone, 0.75 units and at least 0.75 px", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON }, { slot = 2, mat = ICON_2, txt = "6", ia = 200, edge = true }, { slot = 3, mat = ICON_2 },
	})

	for _, case in ipairs({ { 1, 0.75 }, { 2, 1.5 }, { 0.75, 0.75 }, { 0.04, 0.75 } }) do
		local P, d = case[1], case[2]

		draw_grid(Draw, st, e, { rec }, renderer({ color_intensity_multiplier = 0.5 }),
			settings({ scale = P, inverse_scale = 1 / P, start_layer = 7 }))

		local at = "scale " .. P
		local icon, text = e.draws[6], e.draws[7]

		t.eq(#e.draws, 3 + 1 + 4, at)
		t.eq(e.draws[1].material, ICON, at)
		t.same({ icon.material, icon.pos[3], text.text, text.pos[3] }, { ICON_2, 7 + 13, "6", 7 + 14 }, at)

		for k, corner in ipairs({ { -d, -d }, { d, -d }, { -d, d }, { d, d } }) do
			local copy = e.draws[1 + k]

			t.eq(copy.material, ICON_2, at)
			t.same(copy.pos, { icon.pos[1] + corner[1], icon.pos[2] + corner[2], 7 + 12 }, at .. ", copy " .. k)
			t.same(copy.size, icon.size, at)
			t.same(copy.color, { 200 * 200 / 255, 0, 0, 0 }, at)
			t.eq(copy.flags, icon.flags, at)
			t.eq(copy.options, st.options, "the bars' options table")
		end

		-- The icon's own colour after its edge's.
		t.same(icon.color, { 200, 127.5, 127.5, 127.5 }, at)
		t.same({ st.n_grid_icons, st.n_grid_texts }, { 3, 1 }, "the copies are not counted as icons")
	end

	-- Fading, the copies take the square of the icon's alpha; at alpha 0 nothing is drawn.
	rec.alpha = 0.5
	draw_grid(Draw, st, e, { rec })
	t.eq(e.draws[6].color[1], 100)
	t.eq(e.draws[2].color[1], 100 * 100 / 255)
	rec.alpha = 0
	draw_grid(Draw, st, e, { rec })
	t.eq(#e.draws, 0)

	-- 9 engine calls more per edge: a colour, four positions and four bitmaps.
	rec.alpha = 1

	local function calls(edge)
		rec.grid.edge = edge

		for name in pairs(e.counts) do
			e.counts[name] = nil
		end

		draw_grid(Draw, st, e, { rec })

		local total = 0

		for _, n in pairs(e.counts) do
			total = total + n
		end

		return total
	end

	t.eq(calls(2) - calls(false), 9)
end)

test("the grid's options: the bars' for an icon, 8 keys for a text, 9 with a render pass, with the per-frame values", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ mat = ICON, txt = "16" }, { slot = 2, txt = "35%", cen = true },
	})
	local white = { 255, 255, 255, 0 }

	draw_grid(Draw, st, e, { rec })
	t.same(e.draws[2].options, slot_options(false, white))
	t.same(e.draws[3].options, slot_options(true, white))

	local count = 0

	for _ in pairs(e.draws[2].options) do
		count = count + 1
	end

	t.eq(count, 8, "without a render pass")

	-- A render pass with hdr, its flag, the render settings' flags and snap: the icon takes the bars'
	-- options ("_hdr", the render pass layer), a text the base pass, the flags and Gui.RenderPass.
	draw_grid(Draw, st, e, { rec }, renderer({ base_render_pass = "rp", render_pass_flag = "flag" }),
		settings({ hdr = true, material_flags = 4, snap_pixel_positions = true }))

	local icon, text, centred = e.draws[1], e.draws[2], e.draws[3]

	t.eq(icon.render_pass, "rp_hdr")
	t.eq(icon.flags, 4 + RENDER_PASS_LAYER)
	t.eq(icon.snap, true)
	t.eq(icon.options, st.options, "the bars' options table")
	t.same(text.options, slot_options(false, white, {
		render_pass = "rp", material_flags = 4 + RENDER_PASS_LAYER, flags = FONT_DATA.render_flags + 0x10000,
		snap_pixel_positions = true,
	}))
	t.eq(centred.options.render_pass, "rp")
	count = 0

	for _ in pairs(text.options) do
		count = count + 1
	end

	t.eq(count, 9, "with a render pass")

	-- Snap needs a scale of 1 or more; the next frame without a render pass has none.
	draw_grid(Draw, st, e, { rec }, renderer(), settings({ snap_pixel_positions = true, scale = 0.75, inverse_scale = 4 / 3 }))
	t.eq(e.draws[2].options.snap_pixel_positions, false)
	t.eq(e.draws[2].options.render_pass, nil)
end)

-- The setting Outlined numbers (Layout.OUTLINE, issue 158).
local SOFT = "content/ui/materials/masks/gradient_radial"

test("Outlined numbers: a soft shadow over the digits, or four copies around them, between the icon and the number; off, nothing", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	-- Slot 1's box spans -60 to -35 from the bar's middle, slot 2's -31 to -6.
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "16", fs = 14 }, { slot = 2, mat = ICON_2, txt = "35%", fs = 11, cen = true },
		{ slot = 3, txt = "~88", fs = 16, wide = true },
	})

	local function draws(outline, render_settings, alpha)
		Layout.OUTLINE = outline
		rec.alpha = alpha or 1
		draw_grid(Draw, st, e, { rec }, nil, render_settings)

		return e.draws
	end

	local off = draws(0)
	local places = {}

	t.eq(#off, 5, "two icons and three numbers")

	for i, d in ipairs(off) do
		places[i] = { d.pos[1], d.pos[2], d.pos[3] }
	end

	for _, P in ipairs({ 1, 4 / 3, 0.75 }) do
		local scale = settings({ scale = P, inverse_scale = 1 / P })
		local plain = draws(0, scale)
		local base = {}

		for i, d in ipairs(plain) do
			base[i] = { x = d.pos[1], y = d.pos[2], z = d.pos[3], w = d.size[1], h = d.size[2], fs = d.font_size }
		end

		-- The soft shadow: icon, shadow, number, per slot.
		local soft = draws(1, scale)

		t.eq(#soft, 8)

		for i, case in ipairs({ { 1, 2, 3, 2, 14, "right" }, { 4, 5, 6, 3, 11, "centre" }, { false, 7, 8, 3, 16, "right" } }) do
			local icon, shadow, text = case[1] and soft[case[1]], soft[case[2]], soft[case[3]]
			local was = base[({ 2, 4, 5 })[i]]
			local fs = case[5] * P
			local text_w = 0.6 * fs * case[4]

			t.eq(shadow.kind, "bitmap")
			t.eq(shadow.material, SOFT)
			t.same(shadow.color, { 255, 0, 0, 0 })
			t.near(shadow.size[1], 1.4 * (text_w + 14 * P), 1e-9)
			t.near(shadow.size[2], 1.4 * (0.72 * fs + 14 * P), 1e-9)

			local x, y = shadow.pos[1] + shadow.size[1] / 2, shadow.pos[2] + shadow.size[2] / 2

			-- Over the middle of the digits: at the box's right edge, or in its middle.
			t.near(x, case[6] == "right" and was.x + was.w - text_w / 2 or was.x + was.w / 2, 1e-9, "across")
			t.near(y, case[6] == "right" and was.y + was.h - 0.66 * fs or was.y + was.h / 2, 1e-9, "down")
			-- The number where it was, with its own shadow; the icon a layer lower.
			t.same({ text.pos[1], text.pos[2], text.pos[3] }, { was.x, was.y, was.z })
			t.eq(text.options.shadow, true)
			t.eq(shadow.pos[3], was.z - 1)

			if icon then
				t.eq(icon.pos[3], was.z - 2)
			end
		end

		-- The dark edge: four copies without a shadow, at least 0.75 px away.
		local full = draws(2, scale)
		local d = math.max(0.75 * P, 0.75)

		t.eq(#full, 2 + 3 * 5)

		local at = 0

		for i = 1, 3 do
			local was = base[({ 2, 4, 5 })[i]]

			if i < 3 then
				at = at + 1
				t.eq(full[at].pos[3], was.z - 2, "the icon")
			end

			for corner = 1, 4 do
				local copy = full[at + corner]

				t.eq(copy.kind, "text")
				t.eq(copy.text, ({ "16", "35%", "~88" })[i])
				t.near(copy.pos[1], was.x + (corner % 2 == 0 and d or -d), 1e-9)
				t.near(copy.pos[2], was.y + (corner > 2 and d or -d), 1e-9)
				t.eq(copy.pos[3], was.z - 1)
				t.eq(copy.font_size, was.fs)
				t.same(copy.size, { was.w, was.h, 0 })
				t.same(copy.options, slot_options(i == 2, { 255, 0, 0, 0 }, { shadow = false }))
			end

			at = at + 5
			t.same({ full[at].pos[1], full[at].pos[2], full[at].pos[3] }, { was.x, was.y, was.z }, "the number")
			t.same(full[at].options, slot_options(i == 2, { 255, 255, 255, 0 }, { shadow = false }))
		end
	end

	-- Fading: the shadow with the number, the overlapping copies with the square.
	t.near(draws(1, nil, 0.5)[2].color[1], 127.5, 1e-9)
	t.near(draws(2, nil, 0.5)[2].options.color[1], 255 * 0.25, 1e-9)

	-- Off again: as if it had never been on.
	for i, d in ipairs(draws(0)) do
		t.same({ d.pos[1], d.pos[2], d.pos[3] }, places[i], "off again")
	end

	t.eq(e.draws[2].options.shadow, true)
end)

test("Outlined numbers: the wreath's edge stays under its icon; without the texture no soft shadow and today's layers", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "6", fs = 14, edge = true },
	})

	draw_grid(Draw, st, e, { rec })

	local z = e.draws[5].pos[3]

	Layout.OUTLINE = 2
	draw_grid(Draw, st, e, { rec })
	t.eq(#e.draws, 4 + 1 + 4 + 1)
	t.eq(e.draws[1].pos[3], z - 2, "the edge")
	t.eq(e.draws[5].pos[3], z - 1, "the icon")
	t.eq(e.draws[6].pos[3], z, "the number's edge")
	t.eq(e.draws[10].pos[3], z + 1, "the number")

	-- The texture not loaded yet: as off, and with it from the frame it is there.
	local loaded = false

	Layout.OUTLINE = 1
	st.soft_shadow_material = function()
		return loaded and SOFT
	end
	draw_grid(Draw, st, e, { rec })
	t.eq(#e.draws, 6)
	t.eq(e.draws[5].pos[3], z)
	loaded = true
	draw_grid(Draw, st, e, { rec })
	t.eq(#e.draws, 7)
	t.eq(e.draws[6].material, SOFT)
end)

test("Outlined numbers: the soft shadow of a centred number with the wide box (1000%) is over that box's middle", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 2, txt = "1000%", fs = 9, cen = true, wide = true },
	})

	Layout.OUTLINE = 1

	for _, P in ipairs({ 1, 4 / 3, 0.75 }) do
		draw_grid(Draw, st, e, { rec }, nil, settings({ scale = P, inverse_scale = 1 / P }))

		local shadow, text = e.draws[1], e.draws[2]

		t.eq(text.size[1], 29 * P)
		t.near(shadow.pos[1] + shadow.size[1] / 2, text.pos[1] + text.size[1] / 2, 1e-9, "across at " .. P)
		t.near(shadow.pos[2] + shadow.size[2] / 2, text.pos[2] + text.size[2] / 2, 1e-9, "down at " .. P)
	end
end)

test("Outlined numbers: 3 engine calls more per number for the shadow, 8 for the edge, and one colour per record", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, mat = ICON, txt = "16" }, { slot = 2, txt = "35%", cen = true }, { slot = 3, txt = "~88", wide = true },
	})

	local function calls(outline)
		Layout.OUTLINE = outline
		draw_grid(Draw, st, e, { rec })

		for name in pairs(e.counts) do
			e.counts[name] = nil
		end

		draw_grid(Draw, st, e, { rec })

		local total = 0

		for _, n in pairs(e.counts) do
			total = total + n
		end

		return total
	end

	local off = calls(0)

	-- The shadow: its position, size and bitmap; the edge: four positions and four texts.
	t.eq(calls(1) - off, 3 * 3 + 1, "soft shadow")
	t.eq(calls(2) - off, 3 * 8 + 1, "full edge")
	t.eq(calls(0), off, "off again")
end)

-- The setting Warn before effects end (#160): a slot record's `warn` is the HUD's time from which its icon
-- pulses (Status.warn_step), and drawing.now the HUD's time of the frame (test_element.lua has the way both
-- take through the mod).

-- Two healthbars with slots, the first of them at half alpha: icons with and without a number, one with the
-- dark edge, and a number alone. The second's are the first's again.
local function warned_records(env, template)
	local recs = {}

	for i = 1, 2 do
		recs[i] = give_grid(template, record(env, i - 1, 10, 2, { alpha = i == 1 and 0.5 or 1 }), {
			{ slot = 1, mat = ICON, ia = 200, ir = 100, ig = 50, ib = 25, txt = "16", fs = 14 },
			{ slot = 2, mat = ICON_2, ir = 255, ig = 165, ib = 0, txt = "35%", fs = 11, cen = true, edge = true },
			{ slot = 9, mat = ICON, ir = 80, ig = 160, ib = 240 },
			{ slot = 10, txt = "~88", fs = 16, wide = true },
		})
	end

	return recs
end

-- One frame at the HUD's time `now`, at another HUD scale and with colour intensities: the calls it drew, and
-- how many engine calls of each kind it made.
local function warned_frame(Draw, st, e, recs, now)
	for name in pairs(e.counts) do
		e.counts[name] = nil
	end

	st.now = now
	draw_grid(Draw, st, e, recs, renderer({ color_intensity_multiplier = 0.5 }),
		settings({ scale = 4 / 3, inverse_scale = 3 / 4, color_intensity_multiplier = 0.8 }))

	local counts = {}

	for name, n in pairs(e.counts) do
		counts[name] = n
	end

	return e.draws, counts
end

-- The slots' icons among a frame's calls, by their place in it, record after record: neither the bars' end
-- caps nor the dark edge's copies nor a shadow.
local function icon_calls(draws)
	local at = {}

	for i, d in ipairs(draws) do
		if (d.material == ICON or d.material == ICON_2) and d.color[2] + d.color[3] + d.color[4] > 0 then
			at[#at + 1] = i
		end
	end

	return at
end

test("an effect about to end: its icon's RGB is its pulse times what it was, and nothing else of the frame changes (#160)", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local recs = warned_records(env, template)
	local slots = recs[1].grid.slots
	local NOW = 50

	-- The records look their head nodes up in their first frame.
	warned_frame(Draw, st, e, recs, NOW)

	-- Each value of Outlined numbers: none, the soft shadow, the dark edge.
	for outline = 0, 2 do
		Layout.OUTLINE = outline

		local plain, plain_counts = warned_frame(Draw, st, e, recs, NOW)
		local icons = icon_calls(plain)

		t.eq(#icons, 6, "three icons a bar")

		-- An icon with a number, one with the dark edge too, an icon alone, and all three, each with its own start.
		for _, warned in ipairs({ { 1 }, { 2 }, { 3 }, { 1, 2, 3 } }) do
			for _, age in ipairs({ 0, 0.25, 0.5, 0.8, 1, 12.6 }) do
				local where = string.format("outline %d, %d warned from slot %d on, %.2f s", outline, #warned, warned[1], age)
				local light = {}

				for k, j in ipairs(warned) do
					local own = age + 0.15 * (k - 1)

					slots[j].warn = NOW - own
					light[icons[j]] = 0.725 + 0.275 * math.cos(2 * math.pi * own)
				end

				local draws, counts = warned_frame(Draw, st, e, recs, NOW)

				t.same(counts, plain_counts, where .. ": the engine calls")
				t.eq(#draws, #plain, where)

				for i, d in ipairs(draws) do
					local was = plain[i]

					if light[i] then
						for c = 2, 4 do
							t.near(d.color[c], was.color[c] * light[i], 1e-9, where .. ", colour " .. c)
						end

						-- The rest of that call: alpha, place, layer, size, material, flags, options.
						d.color = { d.color[1], was.color[2], was.color[3], was.color[4] }
					end

					t.same(d, was, where .. ", call " .. i)
				end

				for _, j in ipairs(warned) do
					slots[j].warn = false
				end
			end
		end

		-- Over: as before.
		t.same(warned_frame(Draw, st, e, recs, NOW), plain, "outline " .. outline .. ", no warning any more")
	end

	-- In numbers, at the darkest: the bar's alpha and the intensities 0.5 and 0.8 on it as on every icon.
	Layout.OUTLINE = 0
	slots[1].warn = NOW - 0.5

	local draws = warned_frame(Draw, st, e, recs, NOW)
	local color = draws[icon_calls(draws)[1]].color

	near(t, color, { 200 * 0.5, 100 * 0.4 * 0.45, 50 * 0.4 * 0.45, 25 * 0.4 * 0.45 }, "the colour")

	-- Faded out, or the healthbar hidden: nothing is drawn of it.
	recs[1].alpha = 0
	draws = warned_frame(Draw, st, e, recs, NOW)
	t.eq(#icon_calls(draws), 3, "the other bar's icons alone")
end)

test("an icon's pulse starts at full brightness at its own start, whatever the clock says, and has no jump from there (#160)", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local recs = warned_records(env, template)
	local plain = warned_frame(Draw, st, e, recs, 0)
	local at = icon_calls(plain)[1]
	local base = plain[at].color[2]

	for _, start in ipairs({ 0, 0.5, 1234.37, 99999.75 }) do
		local before = 1
		local darkest = 1

		recs[1].grid.slots[1].warn = start

		for frame = 0, 90 do
			local light = warned_frame(Draw, st, e, recs, start + frame / 60)[at].color[2] / base

			if frame == 0 then
				t.near(light, 1, 1e-12, "at its start " .. start)
			end

			t.ok(math.abs(light - before) < 0.03, "a jump from " .. before .. " to " .. light)
			before, darkest = light, math.min(darkest, light)
		end

		t.near(darkest, 0.45, 1e-6, "the darkest, half a second on")
		t.near(before, 0.45, 1e-6, "again at 1.5 s")
	end
end)

test("a dying enemy's icons don't pulse: full brightness from its first dying frame on (#160)", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local recs = warned_records(env, template)

	for outline = 0, 2 do
		Layout.OUTLINE = outline

		for _, rec in ipairs(recs) do
			rec.dying = false

			for j = 1, 3 do
				rec.grid.slots[j].warn = false
			end
		end

		local plain = warned_frame(Draw, st, e, recs, 7)
		local icons = icon_calls(plain)

		for _, rec in ipairs(recs) do
			for j = 1, 3 do
				rec.grid.slots[j].warn = 6.5
			end
		end

		recs[1].dying = true

		local draws = warned_frame(Draw, st, e, recs, 7)

		for k, at in ipairs(icons) do
			t.near(draws[at].color[3], plain[at].color[3] * (k <= 3 and 1 or 0.45), 1e-9,
				"icon " .. k .. (k <= 3 and " of the dying enemy" or " of the other"))
		end

		recs[2].dying = true
		t.same(warned_frame(Draw, st, e, recs, 7), plain, "both dying: as without a warning")
	end
end)

test("a detach lets go of the last frame's colours in every text option table of the slots", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()
	local rec = give_grid(template, record(env, 0, 10, 2, { bar_on = false }), {
		{ slot = 1, txt = "16" }, { slot = 2, txt = "35%", cen = true },
	})
	local tables = { "g_opts_rb", "g_opts_cc", "g_edge_rb", "g_edge_cc" }

	for _, outline in ipairs({ 0, 2 }) do
		Layout.OUTLINE = outline
		draw_grid(Draw, st, e, { rec })
	end

	for _, name in ipairs(tables) do
		t.ok(st[name].color, name .. ": used")
	end

	Draw.detach(st)

	for _, name in ipairs(tables) do
		t.eq(st[name].color, false, name)
	end
end)

test("the grid's layers: the start layer once, 10 per record drawn before, the cap at 300", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local recs = {}

	for i = 1, 34 do
		recs[i] = give_grid(template, record(env, (i - 17) * 0.1, 10, 2, { bar_on = i % 2 == 0 }), {
			{ mat = ICON, txt = "1" },
		})
	end

	draw_grid(Draw, st, e, recs, nil, settings({ start_layer = 7 }))

	local icons, texts = {}, {}

	for i = 1, #e.draws do
		local d = e.draws[i]

		if d.kind == "bitmap" and d.material == ICON then
			icons[#icons + 1] = d.pos[3]
		elseif d.kind == "text" then
			texts[#texts + 1] = d.pos[3]
		end
	end

	t.eq(#icons, 34)
	t.eq(icons[1], 7 + 3 + 10)
	t.eq(texts[1], 7 + 3 + 11)
	t.eq(icons[2], 7 + 13 + 10)
	t.eq(icons[31], 7 + 303 + 10, "the 31st: 300")
	t.eq(icons[34], 7 + 303 + 10, "the cap")
	t.eq(texts[34], 7 + 303 + 11)
	t.eq(st.n_drawn, 34)

	-- Without a start layer.
	recs[1].bar_on = false
	draw_grid(Draw, st, e, { recs[1] }, nil, { scale = 1, inverse_scale = 1 })
	t.same({ e.draws[1].pos[3], e.draws[2].pos[3] }, { 13, 14 })
end)

test("the grid: 3 engine calls per icon and per text, the size once per frame; without a font only the icons", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local counts = e.counts
	local recs = {}

	for i = 1, 3 do
		recs[i] = give_grid(template, record(env, i - 2, 10, 2, { bar_on = false }), {
			{ mat = ICON, txt = "4" }, { slot = 2, mat = ICON_2 }, { slot = 3, txt = "40%", cen = true },
		})
	end

	local function frame()
		for name in pairs(counts) do
			counts[name] = nil
		end

		draw_grid(Draw, st, e, recs)

		local total = 0

		for _, n in pairs(counts) do
			total = total + n
		end

		return total
	end

	frame()
	-- 6 for the camera, 5 per record to place it; per icon and per text a position, a colour and the
	-- call; once per frame the slots' size.
	t.eq(frame(), 6 + 3 * 5 + 3 * (2 + 2) * 3 + 1)
	t.eq(counts["Color.create"], 12)
	t.eq(counts["Gui2.bitmap"], 6)
	t.eq(counts["Gui2.slug_text"], 6)

	-- Without the font's data: the icons, not the texts.
	Draw.attach_text(st, nil)
	t.eq(frame(), 6 + 3 * 5 + 3 * 2 * 3 + 1)
	t.eq(counts["Gui2.slug_text"], nil)
	Draw.attach_text(st, FONT_DATA)

	-- Without the native's options no grid at all.
	local deps = {}

	for k, v in pairs(e.deps) do
		deps[k] = v
	end

	deps.status_text_options = nil
	st = Draw.new(deps)
	Draw.attach_text(st, FONT_DATA)
	draw_grid(Draw, st, e, recs)
	t.eq(#e.draws, 0)
	t.eq(st.n_drawn, 0)
end)

test("without the grid nothing reads a record's slots, and the calls are R2's", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local GRID_FIELDS = { grid = true, g_n = true, g_act = true, had = true, status = true, combo = true, g_row = true }
	local reads = 0

	local function proxy(rec)
		return setmetatable({}, {
			__index = function(_, key)
				if GRID_FIELDS[key] then
					reads = reads + 1
				end

				return rec[key]
			end,
			__newindex = function(_, key, value)
				rec[key] = value
			end,
		})
	end

	local plain = { record(env, -1, 10, 2), record(env, 0, 10, 2, { vis = 0 }), record(env, 1, 10, 2, { bar_on = false }) }
	local gridded = {}

	for i = 1, 3 do
		local rec = record(env, i - 2, 10, 2)

		for k, v in pairs(plain[i]) do
			rec[k] = v
		end

		gridded[i] = proxy(give_grid(template, rec, { { mat = ICON, txt = "1" } }))
	end

	draw(Draw, st, e, plain)

	local expected = e.draws

	for _, grid in ipairs({ false, nil }) do
		e.draws = {}
		Draw.draw(st, gridded, 3, e.camera, renderer(), settings(), 0.01, nil, nil, 0, grid)
		t.same(e.draws, expected, "the same calls as records without slots")
	end

	t.eq(reads, 0, "no grid field read")
	t.eq(st.n_grid_records, 0)
end)

test("Draw.new checks the slots' literals and the text style; the template's slot passes are what grid_slots draws", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local _, Layout = template.get_status()

	-- A changed layer or size.
	for _, case in ipairs({ { "ICON_Z", 9 }, { "TEXT_Z", 12 }, { "ICON_SIZE", 24 }, { "TEXT_WIDE", 30 }, { "EDGE_Z", 8 },
		{ "EDGE_SHARE", 0.04 }, { "SOFT_ALPHA", 200 }, { "SOFT_CHAR", 0.5 }, { "SOFT_HEIGHT", 0.7 }, { "SOFT_PAD", 12 },
		{ "SOFT_SIZE", 1.2 }, { "SOFT_RISE", 0.6 } }) do
		local old = Layout[case[1]]

		Layout[case[1]] = case[2]
		t.raises(function()
			Draw.new(e.deps)
		end, "status slots' size or layers", case[1])
		Layout[case[1]] = old
	end

	-- A text style that takes one of the text pass's optional branches.
	for _, case in ipairs({ { "material", "m" }, { "text_fit_with", true }, { "box_color", { 1, 2, 3, 4 } },
		{ "debug_draw_box", true } }) do
		local deps = {}

		for k, v in pairs(e.deps) do
			deps[k] = v
		end

		deps.status_text_options = function(h, v)
			local options, style = e.deps.status_text_options(h, v)

			style[case[1]] = case[2]

			return options, style
		end

		t.raises(function()
			Draw.new(deps)
		end, "optional branch", case[1])
	end

	-- The marker widget's slot passes: 25 x 25, centred on the pivot, the icons at z 10, the texts
	-- at 11 with the logic pass's font, right and bottom by default (HealthbarMarker.lua's
	-- create_widget_defintion; 998ccc2's, frozen, the last with the widget).
	local frozen = env:load("tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua")
	local definition = frozen.create_widget_defintion(frozen, "pivot")
	local style = definition.style
	local font_type = template.get_text_style().font_type
	local passes = 0

	for i = 1, Layout.SLOTS do
		local icon, text = style[Layout.ICON_IDS[i]], style[Layout.TEXT_IDS[i]]

		t.same(icon.size, { 25, 25 })
		t.eq(icon.offset[3], 10)
		t.same({ icon.horizontal_alignment, icon.vertical_alignment }, { "center", "center" })
		t.same(text.size, { 25, 25 })
		t.eq(text.offset[3], 11)
		t.same({ text.horizontal_alignment, text.vertical_alignment }, { "center", "center" })
		t.same({ text.text_horizontal_alignment, text.text_vertical_alignment }, { "right", "bottom" })
		t.eq(text.font_type, font_type, "the logic pass's font")
		passes = passes + 2
	end

	t.eq(passes, 32)
end)

-- ---------------------------------------------------------------------------
-- The nearest on top (st.nearest, draw_nearest)
-- ---------------------------------------------------------------------------

local Stacking

local function stacking(t)
	Stacking = Stacking or dofile(t.root .. "tests/Healthbars/support/stacking.lua")

	return Stacking
end

-- The squared distance from the camera to a record's anchor, from where its unit stands.
local function distance_sq(e, template, rec)
	local unit, camera, offset = rec.unit, e.camera.pos, template.position_offset
	local x = unit.x + offset[1] - camera[1]
	local y = unit.y + offset[2] - camera[2]
	local z = unit.z + (unit.head and 1.6 or 0) + offset[3] - camera[3]

	return x * x + y * y + z * z
end

local SCENE_COUNTERS = { "n_drawn", "n_bars", "n_texts", "n_dps", "n_seen", "n_grid_records", "n_grid_icons",
	"n_grid_texts", "n_grid_glyphs", "n_frustum_checks", "n_frustum_mismatches" }

-- A fight of random healthbars in a draw state of its own, with the nearest on top or not: the same seed gives
-- the same enemies, which do the same in every frame. Between two frames each may move, turn transparent or back, get a
-- damage number, die, lose its body, leave the list, or give its entry to another enemy; others come, back or
-- new; and the camera moves, now and then to where nothing is in view. The seed also chooses the settings: texts
-- and slots on or off, a font or none, Outlined numbers, the HUD's scale, alpha (0 too), intensity, render pass
-- and start layer.
local function new_scene(t, seed, nearest, most)
	local Draw, st, e, env, template = new_text_draw(t)
	local _, Layout = template.get_status()
	local rng = seed * 7919 + 1
	local scene = { st = st, e = e, env = env, template = template, recs = {}, numc = {}, gone = {}, frame = 0, peak = 0 }
	local recs = scene.recs

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local function chance(percent)
		return random(100) <= percent
	end

	local function between(low, high)
		return low + (high - low) * random(100000) / 100000
	end

	for _ = 1, 5 do
		random(2)
	end

	local function numbers(rec, count)
		local specs = {}

		for i = 1, count do
			specs[i] = { value = random(300), time = between(0, 3), etime = between(0, 0.25), expanding = chance(40), shrink = chance(50),
				ws = chance(30), crit = chance(20) }
		end

		return give(e, rec, specs)
	end

	local function slots(rec)
		local specs = {}

		for i = 1, random(7) - 1 do
			specs[i] = { slot = i, mat = chance(80) and (chance(50) and ICON or ICON_2), txt = chance(80) and tostring(random(200)), fs = 8 + random(8),
				cen = chance(40), wide = chance(20), edge = chance(20), ir = random(255), warn = chance(30) and between(0, 5) }
		end

		return give_grid(template, rec, specs, chance(20))
	end

	-- In six of ten fights most enemies carry 5 to 14 damage numbers, as in an ordinary fight; in the others few.
	local crowded = chance(60)

	-- Another enemy in the entry `rec`, or in a new one.
	local function enemy(rec)
		local made = record(env, between(-9, 9), between(-2, 27), between(1, 3))
		local health = chance(30) and 1 or between(0, 1)

		made.unit.head = chance(90)
		geometry(made, health, chance(50) and 1 or math.min(1, health + between(0, 0.3)))
		made.fill_x = chance(20) and -30 or -60
		made.w_s = chance(25) and (chance(30) and 120 or between(0.5, 119)) or 0
		made.bar_on = chance(80)
		made.vis = chance(93) and 1 or 0
		made.alpha = made.vis > 0 and (chance(50) and 1 or chance(15) and 0 or between(0.02, 1)) or 0
		made.dying = chance(10)
		made.dps_text = chance(15) and "123 DPS" or false
		made.label = chance(30) and "Flak Armour" or false
		made.unlisted = false
		numbers(made, crowded and chance(80) and 4 + random(10) or ({ 0, 0, 0, 1, 1, 2, 3, 4, 4, 5, 7, 13 })[random(12)])
		slots(made)

		if rec then
			e.Numbers.clear(e.pool, rec)

			for k in pairs(rec) do
				rec[k] = nil
			end

			for k, v in pairs(made) do
				rec[k] = v
			end

			made = rec
		end

		return made
	end

	for i = 1, random(most or 45) do
		recs[i] = enemy()
	end

	for i = 1, random(4) - 1 do
		scene.numc[i] = numbers(record(env, between(-9, 9), between(-2, 27), 2, { vis = 0, alpha = 0, bar_on = false }), random(4))
	end

	local P = ({ 1, 1, 4 / 3, 0.75, 2 })[random(5)]
	local options = { text = chance(85), grid = chance(85), no_font = chance(10) }
	local outline = random(3) - 1
	local soft = chance(70)
	local ui_renderer = renderer({ alpha_multiplier = chance(80) and 1 or chance(30) and 0 or 0.5, color_intensity_multiplier = chance(80) and 1 or 0.6,
		base_render_pass = chance(20) and "rp" or nil, render_pass_flag = chance(20) and "flag" or nil })
	local render_settings = settings({ scale = P, inverse_scale = 1 / P, snap_pixel_positions = chance(50), hdr = chance(50),
		material_flags = chance(20) and 4 or nil })
	local start_layer = ({ 0, 0, 7, 250, false })[random(5)]

	-- false: render settings without a start layer.
	render_settings.start_layer = start_layer

	if options.no_font then
		Draw.attach_text(st, nil)
	end

	Layout.OUTLINE = outline
	st.nearest = nearest
	st.dev = { frustum_check = chance(30) }
	st.soft_shadow_material = function()
		return soft and "soft"
	end
	options.outline = (outline == 1 and not soft) and 0 or outline
	scene.options, scene.start_layer = options, start_layer or 0

	-- The order in which the frame places its records.
	local placed = {}
	local world_position, to_screen = st.Unit_world_position, st.Camera_world_to_screen

	st.Unit_world_position = function(unit, node)
		placed[#placed + 1] = { unit.x, unit.y, node }

		return world_position(unit, node)
	end
	st.Camera_world_to_screen = function(camera, anchor)
		placed[#placed + 1] = { anchor[1], anchor[2], anchor[3] }

		return to_screen(camera, anchor)
	end

	-- What happens between two frames.
	local function change()
		local i = 1

		while recs[i] do
			local rec = recs[i]
			local unit = rec.unit

			unit.x = unit.x + between(-0.4, 0.4)
			unit.y = unit.y + between(-0.6, 0.6)

			if chance(6) then
				rec.alpha = chance(40) and 0 or rec.vis > 0 and between(0.02, 1) or 0
			elseif chance(5) then
				numbers(rec, random(crowded and 14 or 5))
			elseif chance(4) then
				rec.dying = true
			elseif chance(3) then
				env.G.ALIVE[unit] = nil
			elseif chance(3) then
				slots(rec)
			end

			if chance(3) then
				table.remove(recs, i)
				scene.gone[#scene.gone + 1] = rec
			elseif chance(4) then
				-- Released and taken again before the next frame: the entry of another enemy, the last to appear.
				table.remove(recs, i)
				recs[#recs + 1] = enemy(rec)
				i = i + 1
			else
				i = i + 1
			end
		end

		if chance(30) and scene.gone[1] then
			recs[#recs + 1] = table.remove(scene.gone, random(#scene.gone))
		elseif chance(30) then
			recs[#recs + 1] = enemy(chance(50) and table.remove(scene.gone) or nil)
		end

		local camera = e.camera.pos

		camera[1], camera[2] = between(-1, 1), chance(6) and 300 or between(-2, 2)
	end

	-- One frame. Its records' parts are taken before it; those drawn are found after it, from where they are.
	function scene:draw()
		if self.frame > 0 then
			change()
		end

		self.frame = self.frame + 1

		local parts, shown = {}, {}
		local hud_alpha = ui_renderer.alpha_multiplier

		for i = 1, #recs do
			parts[i] = stacking(t).parts_of(recs[i], options)
			shown[i] = stacking(t).shows(recs[i], options, hud_alpha)
		end

		for name in pairs(e.counts) do
			e.counts[name] = nil
		end

		for i = #placed, 1, -1 do
			placed[i] = nil
		end

		e.draws = {}
		st.now = self.frame / 30
		st.n_frustum_checks, st.n_frustum_mismatches = 0, 0

		local bars = Draw.draw(st, recs, #recs, e.camera, ui_renderer, render_settings, 1 / 30, options.text, self.numc, #self.numc,
			options.grid)

		self.bars, self.placed = bars, placed
		self.records, self.entries = {}, {}

		for i = 1, #recs do
			local rec = recs[i]

			if rec.in_view and shown[i] then
				self.records[#self.records + 1] = { parts = parts[i], d2 = distance_sq(e, template, rec) }
				self.entries[#self.entries + 1] = rec
			end
		end

		self.peak = math.max(self.peak, #self.entries)
	end

	-- What the frame left behind on the records, the numbered candidates, the pool and the state, without the
	-- fields that only the order keeps.
	function scene:left_behind()
		local out = { pool = { e.pool.n_live, e.pool.n_free, e.pool.n_created }, bars = self.bars, seen = {} }
		local index = {}

		for _, list in ipairs({ recs, self.numc }) do
			for _, rec in ipairs(list) do
				local nodes = {}

				for i, node in ipairs(numbers_of(rec)) do
					nodes[i] = { node.value, node.time, node.etime, node.expanding, node.shrink, node.ws, node.crit }
				end

				out[#out + 1] = { rec.in_view, rec.node, rec.ax, rec.ay, rec.az, rec.d2, rec.n_num, nodes }
				index[rec] = #out
			end
		end

		for i = 1, st.n_seen do
			out.seen[i] = index[st.seen[i]]
		end

		for _, name in ipairs(SCENE_COUNTERS) do
			out[name] = st[name]
		end

		out.camera = { st.cx, st.cy, st.cz }

		return out
	end

	return scene
end

-- The calls of a frame without their layers, which are taken out.
local function without_layers(draws)
	for i = 1, #draws do
		draws[i].pos[3] = 0
	end

	return draws
end

test("the nearest on top: random fights make the same calls in the same order as in the records' order, but for the layers, and leave everything as it does", function(t)
	local calls, drawn, most = 0, 0, 0
	local reached = {}

	-- Counts what a frame that drew something had in it.
	local function reach(scene)
		local options, first = scene.options, {}

		first["outline " .. options.outline] = true
		first["scale " .. string.format("%.2f", scene.st.P)] = true
		first["start layer " .. scene.start_layer] = true
		first[options.text and "texts" or "no texts"] = true
		first[options.grid and "slots" or "no slots"] = true
		first["no font"] = options.no_font

		for i, rec in ipairs(scene.entries) do
			local groups = {}

			for _, part in ipairs(scene.records[i].parts) do
				groups[part.group] = true
				first["shield"] = first["shield"] or part.layer == 5 and part.group == "bar"
				first["ghost"] = first["ghost"] or part.layer == 2 and part.group == "bar"
			end

			first["text only"] = first["text only"] or groups.texts and not groups.bar and not groups.slots
			first["slots only"] = first["slots only"] or groups.slots and not groups.bar and not groups.texts
			first["dying"] = first["dying"] or rec.dying
			first["fading"] = first["fading"] or rec.alpha < 1
			first["more than four numbers"] = first["more than four numbers"] or groups.texts and rec.n_num > 4

			if options.grid and groups.slots then
				first["the dark edge"] = first["the dark edge"] or rec.grid.edge ~= false

				for j = 1, rec.g_n do
					first["a pulsing icon"] = first["a pulsing icon"] or rec.grid.slots[j].warn and rec.grid.slots[j].mat and not rec.dying
				end
			end
		end

		for name, yes in pairs(first) do
			reached[name] = (reached[name] or 0) + (yes and 1 or 0)
		end
	end

	for seed = 1, 60 do
		local records = seed % 3 == 0 and 90 or nil
		local plain, nearest = new_scene(t, seed, false, records), new_scene(t, seed, true, records)

		for frame = 1, 8 do
			local where = string.format("fight %d, frame %d", seed, frame)

			plain:draw()
			nearest:draw()

			-- The records' order, call by call: it also shows which record each call belongs to.
			stacking(t).check_spawn_order(t, plain.e.draws, plain.records, plain.start_layer, where)
			t.same(nearest.e.counts, plain.e.counts, where .. ": the engine calls")
			t.same(nearest.placed, plain.placed, where .. ": the records placed, in their order")
			t.same(without_layers(nearest.e.draws), without_layers(plain.e.draws), where)
			t.same(nearest:left_behind(), plain:left_behind(), where .. ": after the frame")
			t.eq(nearest.st.n_drawn, #nearest.entries, where .. ": records drawn")

			if plain.entries[1] then
				reach(plain)
			end

			calls, drawn, most = calls + #plain.e.draws, drawn + #plain.entries, math.max(most, #plain.entries)
		end
	end

	t.ok(drawn > 5000 and calls > 40000 and most > 31, string.format("%d records and %d calls drawn, up to %d a frame", drawn, calls, most))

	-- What the fights must reach, each in 15 frames or more.
	for _, name in ipairs({ "outline 0", "outline 1", "outline 2", "scale 0.75", "scale 1.00", "scale 1.33", "scale 2.00", "start layer 0",
		"start layer 7", "start layer 250", "texts", "no texts", "slots", "no slots", "no font", "shield", "ghost", "text only", "slots only", "dying", "fading",
		"more than four numbers", "the dark edge", "a pulsing icon" }) do
		t.ok((reached[name] or 0) >= 15, name .. ": in " .. tostring(reached[name]) .. " frames")
	end
end)

test("the nearest on top: in random fights a farther record's bar, texts and slots lie below the nearer ones', and every bar below every text and slot", function(t)
	local shared, alone, empty = 0, 0, 0
	-- Next to each other, the farther one with this many damage numbers and the nearer one with a text or slot to
	-- cover: such pairs by the farther one's numbers, those where it has all that fit its share or more by the
	-- share, and those in which both have 5 to 14.
	local by_numbers, by_share, both = {}, {}, 0

	local function look_at_neighbours(scene, ranks)
		local m = #ranks
		local share = stacking(t).share(m)

		for rank = 2, m < 30 and m or 28 do
			local covers = false
			local counts = { 0, 0 }

			for i = 0, 1 do
				for _, part in ipairs(scene.records[ranks[rank - i]].parts) do
					counts[i + 1] = counts[i + 1] + (part.age and 1 or 0)
					covers = covers or i == 1 and part.group ~= "bar"
				end
			end

			local n, nearer = counts[1], counts[2]

			if covers and n > 0 then
				by_numbers[n] = (by_numbers[n] or 0) + 1
				both = both + (n >= 5 and n <= 14 and nearer >= 5 and nearer <= 14 and 1 or 0)

				if n >= share then
					by_share[share] = (by_share[share] or 0) + 1
				end
			end
		end
	end

	for seed = 1, 90 do
		local scene = new_scene(t, 1000 + seed, true, seed % 3 == 0 and 90 or nil)

		for frame = 1, 10 do
			local where = string.format("fight %d, frame %d", seed, frame)
			local before = scene.st.n_order

			scene:draw()
			look_at_neighbours(scene, (stacking(t).check(t, scene.e.draws, scene.records, scene.start_layer, where)))

			if scene.entries[1] then
				stacking(t).check_list(t, scene.st, scene.entries, scene.peak, where)
			else
				-- Nothing drawn: the last list may wait for the next frame, but holds nothing more.
				t.eq(#scene.e.draws, 0, where)
				t.ok(scene.st.n_order <= before, where)
				stacking(t).check_rest(t, scene.st, before, scene.peak, where)
				empty = empty + 1
			end

			shared = shared + (#scene.entries > 29 and 1 or 0)
			alone = alone + (#scene.entries == 1 and 1 or 0)
		end
	end

	t.ok(shared > 50 and alone > 0 and empty > 20, string.format("%d frames past the places, %d with one record, %d with none", shared, alone, empty))
	t.ok(both > 1000, "neighbours with 5 to 14 damage numbers each: " .. both)

	for n = 5, 14 do
		t.ok((by_numbers[n] or 0) >= 100, string.format("neighbours, the farther one with %d damage numbers: %s", n, tostring(by_numbers[n])))
	end

	for share = 4, 12 do
		t.ok((by_share[share] or 0) >= 20, string.format("neighbours, the farther one filling a share of %d: %s", share, tostring(by_share[share])))
	end
end)

-- A record with a part of every kind: `count` damage numbers, a DPS report, a label, a bar with a background, a
-- ghost and a shield line, and two slots, the second with the dark edge.
local function full_record(e, env, template, x, y, count)
	local rec = geometry(record(env, x, y, 2, { w_s = 40, dps_text = "5 DPS", label = "Flak Armour" }), 0.5, 0.7)
	local specs = {}

	for i = 1, count or 1 do
		specs[i] = { value = i }
	end

	give(e, rec, specs)

	return give_grid(template, rec, { { mat = ICON, txt = "2" }, { mat = ICON_2, txt = "9", edge = true } })
end

-- The layers of a frame's calls, per record of `records`.
local function layers_of(t, e, records, options, start_layer)
	local list = {}

	for i, rec in ipairs(records) do
		list[i] = { parts = stacking(t).parts_of(rec, options) }
	end

	local calls, out = stacking(t).split(t, e.draws, list, start_layer or 0, "layers"), {}

	for i = 1, #list do
		out[i] = {}

		for k, call in ipairs(calls[i]) do
			out[i][k] = call.z
		end
	end

	return out
end

test("the nearest on top: the layers of two overlapping healthbars, whichever appeared first; one alone, and Outlined numbers", function(t)
	local Draw, st, e, env, template = new_text_draw(t)
	local _, Layout = template.get_status()
	local near_one, far_one = full_record(e, env, template, 0, 8), full_record(e, env, template, 0.1, 12)
	local options = { text = true, grid = true }

	st.nearest = true

	-- Two records: bars from layer 3 on, 6 each, up to 14, then from 15 on texts and slots, 12 each. The number,
	-- the DPS report and the label; background, ghost, fill, shield line and end cap; an icon and its number, the
	-- dark edge, its icon and its number.
	local far_layers = { 15, 15, 15, 3, 5, 6, 8, 7, 17, 18, 16, 16, 16, 16, 17, 18 }
	local near_layers = { 27, 27, 27, 9, 11, 12, 14, 13, 29, 30, 28, 28, 28, 28, 29, 30 }

	draw_grid(Draw, st, e, { near_one, far_one }, nil, nil, true)
	t.same(layers_of(t, e, { near_one, far_one }, options), { near_layers, far_layers }, "the nearer one appeared first")
	draw_grid(Draw, st, e, { far_one, near_one }, nil, settings({ start_layer = 7 }), true)
	t.same(layers_of(t, e, { far_one, near_one }, options, 7), { far_layers, near_layers }, "the farther one first, the start layer once")
	draw_grid(Draw, st, e, { far_one, near_one }, nil, { scale = 1, inverse_scale = 1 }, true)
	t.same(layers_of(t, e, { far_one, near_one }, options), { far_layers, near_layers }, "no start layer")

	-- They change places: in that very frame.
	near_one.unit.y, far_one.unit.y = 12, 8
	draw_grid(Draw, st, e, { near_one, far_one }, nil, nil, true)
	t.same(layers_of(t, e, { near_one, far_one }, options), { far_layers, near_layers }, "the other way round now")
	near_one.unit.y, far_one.unit.y = 8, 12

	-- Outlined numbers: the icons a layer lower, the dark edge below them, and between icon and number the shadow
	-- or the four copies.
	Layout.OUTLINE = 1
	st.soft_shadow_material = function()
		return "soft"
	end
	options.outline = 1
	draw_grid(Draw, st, e, { far_one, near_one }, nil, nil, true)
	t.same(layers_of(t, e, { far_one, near_one }, options), {
		{ 15, 15, 15, 3, 5, 6, 8, 7, 16, 17, 18, 15, 15, 15, 15, 16, 17, 18 },
		{ 27, 27, 27, 9, 11, 12, 14, 13, 28, 29, 30, 27, 27, 27, 27, 28, 29, 30 },
	}, "a soft shadow")
	Layout.OUTLINE = 2
	options.outline = 2
	draw_grid(Draw, st, e, { far_one }, nil, nil, true)
	t.same(layers_of(t, e, { far_one }, options), {
		{ 9, 9, 9, 3, 5, 6, 8, 7, 10, 11, 11, 11, 11, 12, 9, 9, 9, 9, 10, 11, 11, 11, 11, 12 },
	}, "a full edge")
	Layout.OUTLINE = 0
	options.outline = 0

	-- One alone: its bar where it is without the setting, its texts and slots right above.
	draw_grid(Draw, st, e, { near_one }, nil, nil, true)
	t.same(layers_of(t, e, { near_one }, options), { { 9, 9, 9, 3, 5, 6, 8, 7, 11, 12, 10, 10, 10, 10, 11, 12 } }, "one alone")

	-- Off again: the records' order.
	st.nearest = false
	draw_grid(Draw, st, e, { near_one, far_one }, nil, nil, true)
	t.same(layers_of(t, e, { near_one, far_one }, options), {
		{ 5, 5, 5, 3, 5, 6, 8, 7, 13, 14, 12, 12, 12, 12, 13, 14 },
		{ 15, 15, 15, 13, 15, 16, 18, 17, 23, 24, 22, 22, 22, 22, 23, 24 },
	}, "in the records' order")
end)

-- The layers of a record's texts and slots by the number of records drawn: the 301 the HUD's panels leave, less 3
-- and 6 a bar, divided among them, at most 12 each. From 29 records on, their number of places, always 4.
local SHARES = { 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 11, 10, 9, 8, 8, 7, 6, 6, 5, 5, 5, 4, 4 }

test("the nearest on top: 1 to 160 records: 29 have places of their own, beyond that the farthest share the lowest; each gets the layers the bars leave, 12 at most, and with as many damage numbers nothing reaches the HUD's panels", function(t)
	local Draw, st, e, env, template = new_text_draw(t)
	local options = { text = true, grid = true }
	local all, highest = {}, 0
	local counts, n_numbers = {}, 0

	-- From the farthest to the nearest and back, so that the list has to turn round; every bar on the screen's
	-- middle.
	for i = 1, 160 do
		all[i] = full_record(e, env, template, 0, 24.5 - i * 0.14)
		counts[i] = i
	end

	-- And fewer again.
	for _, count in ipairs({ 129, 30, 29, 28, 17, 16, 3, 1 }) do
		counts[#counts + 1] = count
	end

	st.nearest = true

	for _, count in ipairs(counts) do
		local where = count .. " records"
		local share = SHARES[math.min(count, 29)]
		local recs, records = {}, {}

		t.eq(stacking(t).share(count), share, where .. ": the support file's share")

		-- As many damage numbers each as fit its layers.
		if share ~= n_numbers then
			local specs = {}

			for i = 1, share do
				specs[i] = { value = i }
			end

			for i = 1, 160 do
				give(e, all[i], specs)
			end

			n_numbers = share
		end

		for i = 1, count do
			-- The farthest first for an even count, the nearest first for an odd one.
			recs[i] = all[count % 2 == 0 and i or count + 1 - i]
			records[i] = { parts = stacking(t).parts_of(recs[i], options), d2 = distance_sq(e, template, recs[i]) }
		end

		draw_grid(Draw, st, e, recs, nil, nil, true)

		local ranks, calls = stacking(t).check(t, e.draws, records, 0, where)
		local own = math.min(count, 29)

		stacking(t).check_list(t, st, recs, 160, where)

		-- Each record's calls: its numbers from the 1st on, the DPS report, the label, the background, the ghost and
		-- the fill, and the last number of its slots the last.
		local function first_number(rank)
			return calls[ranks[rank]][1].z
		end

		local function fill(rank)
			return calls[ranks[rank]][share + 5].z
		end

		local function last(rank)
			local own_calls = calls[ranks[rank]]

			return own_calls[#own_calls].z
		end

		local top = 3 + 6 * own

		t.eq(fill(1), 6 + 6 * (own - 1), where .. ": the nearest one's fill")
		t.eq(fill(count), 6, where .. ": the farthest one's fill")
		t.eq(first_number(1), top + share * (own - 1), where .. ": the nearest one's number")
		t.eq(first_number(count), top, where .. ": the farthest one's number")
		t.eq(last(1), top + share * (own - 1) + 3, where .. ": the nearest one's stack number")

		-- One layer per place: the 29th and all beyond it share the lowest.
		for rank = 2, count do
			local step = rank <= own and 1 or 0

			t.eq(fill(rank - 1) - fill(rank), 6 * step, where .. ": the bar of the " .. rank .. ". nearest")
			t.eq(first_number(rank - 1) - first_number(rank), share * step, where .. ": the numbers of the " .. rank .. ". nearest")
		end

		for i = 1, #e.draws do
			highest = math.max(highest, e.draws[i].pos[3])
		end

		t.eq(calls[ranks[1]][share].z, top + share * own - 1, where .. ": the nearest one's oldest number, the highest layer")
	end

	-- 27 records of 6 + 5 layers from layer 3 on.
	t.eq(highest, 299, "as high as it gets")
end)

test("the nearest on top: damage numbers beyond a record's share reach into the next nearer one's layers, those within it don't", function(t)
	local Draw, st, e, env, template = new_text_draw(t)
	local options = { text = true, grid = true }
	local specs = {}

	st.nearest = true

	for i = 1, 16 do
		specs[i] = { value = i }
	end

	-- Two: the farther one's texts and slots from 15 on, the nearer one's from 27 on (its number, DPS report and
	-- label), its icons at 29 and its stack numbers at 30. The farther one's 13th number shares the label's layer, the
	-- 14th lies over it and shares the dark edge's, the 15th shares the icons', and the 16th the stack numbers'.
	local near_one, far_one = full_record(e, env, template, 0, 8), full_record(e, env, template, 0.1, 12)

	give(e, far_one, specs)

	local parts = { { parts = stacking(t).parts_of(near_one, options), d2 = 1 }, { parts = stacking(t).parts_of(far_one, options), d2 = 2 } }

	draw_grid(Draw, st, e, { near_one, far_one }, nil, nil, true)

	local layers = layers_of(t, e, { near_one, far_one }, options)

	t.same({ unpack(layers[1], 1, 3) }, { 27, 27, 27 }, "the nearer one's number, DPS report and label")
	t.same({ unpack(layers[1], 9) }, { 29, 30, 28, 28, 28, 28, 29, 30 }, "its slots")
	t.same({ unpack(layers[2], 1, 16) }, { 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30 }, "the farther one's numbers, the newest first")

	-- As the support file finds it, whatever the share.
	t.same(stacking(t).first_over(stacking(t).check(t, e.draws, parts, 0, "two")), { [2] = 13 }, "the first over the nearer one's label")

	-- One number fewer than reaches it.
	give(e, far_one, { unpack(specs, 1, 12) })
	parts[2].parts = stacking(t).parts_of(far_one, options)
	draw_grid(Draw, st, e, { near_one, far_one }, nil, nil, true)
	t.same(stacking(t).first_over(stacking(t).check(t, e.draws, parts, 0, "12 numbers")), { [2] = false })

	-- 29 and more: shares of 4, so a fifth number does it, and the nearest one's 13th reaches the HUD's panels.
	for _, count in ipairs({ 29, 40 }) do
		local recs, records = {}, {}

		for i = 1, count do
			recs[i] = full_record(e, env, template, 0, 6 + 0.4 * i)
			give(e, recs[i], { unpack(specs, 1, i == 1 and 13 or i % 2 == 0 and 4 or 5) })
			records[i] = { parts = stacking(t).parts_of(recs[i], options), d2 = distance_sq(e, template, recs[i]) }
		end

		draw_grid(Draw, st, e, recs, nil, nil, true)

		local ranks, calls = stacking(t).check(t, e.draws, records, 0, count .. " records")
		local first = stacking(t).first_over(ranks, calls)

		for i = 2, count == 29 and 29 or 28 do
			t.eq(first[i], i % 2 == 1 and 5 or false, count .. " records, the " .. i .. ". nearest")
		end

		t.same({ calls[1][4].z, calls[1][12].z, calls[1][13].z }, { 292, 300, 301 }, count .. " records: the nearest one's numbers")
	end
end)

-- A healthbar with a background, a ghost and one slot, for scenes of many frames: 6 calls, the fill the third.
local function walker(env, template, x, y)
	return give_grid(template, geometry(record(env, x, y, 2), 0.5, 0.6), { { mat = ICON, txt = "3" } })
end

-- One frame of `recs` with the nearest on top, checked: the order of the very frame, and the list. Returns the
-- layer of each record's fill, by record.
local function walk_frame(t, Draw, st, e, template, recs, where)
	local options, records, entries = { grid = true }, {}, {}

	for i = 1, #recs do
		records[i] = { parts = stacking(t).parts_of(recs[i], options), d2 = distance_sq(e, template, recs[i]) }
	end

	draw_grid(Draw, st, e, recs)

	for i = 1, #recs do
		t.ok(recs[i].in_view, where .. ": in view")
		entries[i] = recs[i]
	end

	stacking(t).check(t, e.draws, records, 0, where)
	stacking(t).check_list(t, st, entries, math.huge, where)

	local fills = {}

	for i = 1, #recs do
		fills[recs[i]] = e.draws[(i - 1) * 6 + 3].pos[3]
	end

	return fills
end

test("the nearest on top: enemies that walk past each other are in the right order in every frame", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local recs, changes = {}, 0
	local before = {}

	st.nearest = true

	-- 24 enemies on ellipses of their own around a point in front of the camera, at speeds of their own (up to
	-- 7.5 m/s), and a camera that walks among them.
	for i = 1, 24 do
		recs[i] = walker(env, template, 0, 12)
	end

	for frame = 1, 900 do
		local now = frame / 60

		for i = 1, 24 do
			local angle = now * (0.3 + 0.05 * i) * (i % 2 == 0 and 1 or -1) + i

			recs[i].unit.x = (1 + i % 5) * math.cos(angle)
			recs[i].unit.y = 13 + (2 + i % 4) * math.sin(angle)
		end

		e.camera.pos[1], e.camera.pos[2] = math.sin(now), 1.5 * math.cos(now * 0.7)

		local fills = walk_frame(t, Draw, st, e, template, recs, "frame " .. frame)

		for _, rec in ipairs(recs) do
			changes = changes + (before[rec] and before[rec] ~= fills[rec] and 1 or 0)
		end

		before = fills
	end

	t.ok(changes > 1000, "healthbars that changed their layer: " .. changes)
end)

test("the nearest on top: equally near enemies keep their order, whoever passes between them, and a tie changes nothing", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local left, right = walker(env, template, -1.5, 10), walker(env, template, 1.5, 10)
	local others = {}

	st.nearest = true

	for i = 1, 6 do
		others[i] = walker(env, template, 0, 10)
	end

	-- Two enemies in one place each, mirrored, so their distances are the same number in every frame, while six
	-- others walk through between them and in front of and behind them, the camera walks to and fro, and the pair
	-- stands anywhere among the records.
	local fills, on_top

	for frame = 1, 600 do
		local recs = {}

		for i = 1, 6 do
			others[i].unit.x = 0.4 * i - 1.4
			others[i].unit.y = 10 + 3 * math.sin(frame * 0.02 * i)
		end

		e.camera.pos[2] = math.sin(frame * 0.05)

		for i = 1, 3 do
			recs[i] = others[i]
		end

		recs[4], recs[5] = left, right

		-- The others come and go.
		for i = 4, 6 do
			if (frame + 40 * i) % 120 > 30 then
				recs[#recs + 1] = others[i]
			end
		end

		fills = walk_frame(t, Draw, st, e, template, recs, "frame " .. frame)
		t.eq(left.d2, right.d2, "frame " .. frame .. ": equally near")
		on_top = on_top or fills[left] > fills[right] and left or right
		t.ok(fills[on_top] > fills[on_top == left and right or left], "frame " .. frame .. ": the same one on top")
	end

	-- Two that are new in the same frame: the one that appeared first.
	t.eq(on_top, left)

	-- One comes nearer, gets on top and stays there when the other is as near again, and the same the other way,
	-- whichever appeared first (seq, as the records number their enemies).
	local pair = { left, right }

	left.seq, right.seq = 1, 2

	for _, case in ipairs({ { right, 9.5, right, "nearer" }, { right, 10, right, "a tie again" }, { left, 9.999, left, "a millimetre nearer" },
		{ left, 10, left, "and a tie again" }, { left, 10.001, right, "a millimetre farther" } }) do
		case[1].unit.y = case[2]
		fills = walk_frame(t, Draw, st, e, template, pair, case[4])
		t.ok(fills[case[3]] > fills[case[3] == left and right or left], case[4])
	end
end)

test("the nearest on top: standing enemies keep every layer from frame to frame, and their order while others come, go and walk", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local standing, walking, all = {}, {}, {}

	st.nearest = true

	-- Some of them equally near: the pairs to the left and right.
	for i = 1, 14 do
		standing[i] = walker(env, template, (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * 0.4, 9 + math.ceil(i / 2) % 4)
		all[#all + 1] = standing[i]

		if i <= 8 then
			walking[i] = walker(env, template, 0.3 * i - 1, 8 + i * 0.7)
			all[#all + 1] = walking[i]
		end
	end

	local first = walk_frame(t, Draw, st, e, template, all, "first frame")

	for frame = 1, 60 do
		t.same(walk_frame(t, Draw, st, e, template, all, "standing, frame " .. frame), first, "nobody moves, frame " .. frame)
	end

	for frame = 1, 400 do
		local recs = {}

		for i, rec in ipairs(all) do
			local walks = false

			for k = 1, 8 do
				walks = walks or rec == walking[k] and k
			end

			if walks then
				rec.unit.y = 11 + 3 * math.cos(frame * 0.03 + walks)
			end

			-- A walker is gone for a while now and then.
			if not walks or (frame + 31 * walks) % 150 > 40 then
				recs[#recs + 1] = rec
			end
		end

		local fills = walk_frame(t, Draw, st, e, template, recs, "frame " .. frame)

		for a = 1, 13 do
			for b = a + 1, 14 do
				if (fills[standing[a]] > fills[standing[b]]) ~= (first[standing[a]] > first[standing[b]]) then
					t.fail(string.format("frame %d: the standing enemies %d and %d changed places", frame, a, b))
				end
			end
		end
	end
end)

test("the nearest on top: the list holds the records drawn, each once, as they appear, vanish, die, leave the view and come back, over a detach", function(t)
	local Draw, st, e, env, template = new_draw(t)
	local a, b, c, d = walker(env, template, 0, 10), walker(env, template, 0.2, 12), walker(env, template, -0.2, 14), walker(env, template, 0.4, 16)
	local peak = 0

	st.nearest = true

	local function frame(recs, drawn, where)
		peak = math.max(peak, #drawn)
		draw_grid(Draw, st, e, recs)
		t.eq(st.n_drawn, #drawn, where)
		t.eq(#e.draws, 6 * #drawn, where .. ": the calls")

		if drawn[1] then
			stacking(t).check_list(t, st, drawn, peak, where)
		else
			stacking(t).check_rest(t, st, peak, peak, where)
		end

		local fills = {}

		for i = 1, #drawn do
			fills[i] = e.draws[(i - 1) * 6 + 3].pos[3]
		end

		return fills
	end

	-- Layers: the fill of the farthest at 6, each nearer one's 6 higher.
	t.same(frame({ a, b, c }, { a, b, c }, "three"), { 18, 12, 6 })
	t.same(frame({ a, b, c, d }, { a, b, c, d }, "a fourth, behind"), { 24, 18, 12, 6 })
	b.alpha = 0
	t.same(frame({ a, b, c, d }, { a, c, d }, "one transparent"), { 18, 12, 6 })
	b.alpha = 0.1
	t.same(frame({ a, b, c, d }, { a, b, c, d }, "back in sight"), { 24, 18, 12, 6 })
	a.unit.y = -5
	t.same(frame({ a, b, c, d }, { b, c, d }, "behind the camera"), { 18, 12, 6 })
	a.unit.y = 13
	t.same(frame({ a, b, c, d }, { a, b, c, d }, "in view again, elsewhere"), { 18, 24, 12, 6 })
	c.dying = true
	env.G.ALIVE[c.unit] = nil
	t.same(frame({ a, b, c, d }, { a, b, d }, "a dead one's body gone"), { 12, 18, 6 })
	t.same(frame({ a, b, d }, { a, b, d }, "and its record"), { 12, 18, 6 })

	-- Released and taken for another enemy between two frames, at the end of the records: the same table.
	local reused = walker(env, template, 0, 9)

	for k, v in pairs(reused) do
		d[k] = v
	end

	t.same(frame({ a, b, d }, { a, b, d }, "an entry reused for another enemy"), { 6, 12, 18 })

	-- Nobody in view, nobody at all: the list holds nothing twice when they are back.
	e.camera.pos[2] = 200
	t.same(frame({ a, b, d }, {}, "looking away"), {})
	t.same(frame({}, {}, "no records"), {})
	e.camera.pos[2] = 0
	t.same(frame({ b, d }, { b, d }, "two are back"), { 6, 12 })
	t.same(frame({ b }, { b }, "one"), { 6 })

	-- In the records' order for a frame, in which one comes and one goes: the list is left alone, and right in
	-- the first frame after it.
	t.same(frame({ a, b, d }, { a, b, d }, "three again"), { 6, 12, 18 })
	st.nearest = false
	draw_grid(Draw, st, e, { c, a, d })
	t.same({ e.draws[3].pos[3], e.draws[9].pos[3] }, { 6, 16 }, "in the records' order: 10 layers each, the dead one none")
	st.nearest = true
	t.same(frame({ a, d }, { a, d }, "the nearest on top again"), { 6, 12 })

	-- A detach (the HUD is destroyed) lets go of every entry; the next HUD's first frame starts afresh, with other
	-- records and with the same.
	Draw.detach(st)
	t.eq(st.n_order, 0)
	stacking(t).check_rest(t, st, 0, peak, "detached")
	t.same(frame({ b, d, a }, { b, d, a }, "the next HUD"), { 12, 18, 6 })
	Draw.detach(st)
	Draw.detach(st)
	stacking(t).check_rest(t, st, 0, peak, "detached twice")
	t.same(frame({ b }, { b }, "and the one after"), { 6 })
end)

test("the nearest on top: every record's numbers count down once a frame, drawn, transparent, out of view or a candidate's", function(t)
	local Draw, st, e, env = new_text_draw(t)
	local specs = { { value = 5, time = 0.4 }, { value = 6, time = 0.1, etime = 0.02, expanding = true } }
	local drawn = give(e, record(env, 0, 10, 2), specs)
	local text_only = give(e, record(env, 0.5, 11, 2, { bar_on = false }), specs)
	local transparent = give(e, record(env, 1, 12, 2, { alpha = 0 }), specs)
	local away = give(e, record(env, 0, -10, 2), specs)
	local candidate = member(e, env, -1, 9, 2, specs)

	st.nearest = true

	for frame = 1, 5 do
		draw_texts(Draw, st, e, { away, drawn, transparent, text_only }, 0.01, { candidate })
		t.eq(st.n_texts, 4)

		for name, rec in pairs({ drawn = drawn, text_only = text_only, transparent = transparent, away = away, candidate = candidate }) do
			local newest, older = numbers_of(rec)[1], numbers_of(rec)[2]

			t.near(newest.time, 0.1 + 0.01 * frame, 1e-12, name .. ", frame " .. frame)
			t.near(newest.etime, 0.02 + 0.01 * frame, 1e-12, name .. ": its growth, frame " .. frame)
			t.near(older.time, 0.4 + 0.01 * frame, 1e-12, name .. ": the older one, frame " .. frame)
		end
	end

	-- Run out: drawn once more, then gone.
	numbers_of(drawn)[2].time = 3
	draw_texts(Draw, st, e, { drawn }, 0.01)
	t.eq(#calls_of(e, "text"), 2)
	draw_texts(Draw, st, e, { drawn }, 0.01)
	t.eq(#calls_of(e, "text"), 1)
	t.eq(drawn.n_num, 1)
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

	-- With texts: every record has damage numbers in every state (expanding, shrinking, critical,
	-- weak spot, running out), a third of them with the bar off, a quarter a DPS report, four in five
	-- a label; and of the records with numbers every tenth goes behind the camera and every tenth has its window over, whose
	-- numbers only count down, as those of 40 numbered candidates do. A list that ran out gets new numbers from the pool.
	deps.Gui2_slug_text = function()
		draws = draws + 1
	end
	st = Draw.new(deps)
	Draw.attach_text(st, FONT_DATA)

	local specs = {
		{ value = 5, time = 0, etime = 0, expanding = true },
		{ value = 150, time = 1.5, shrink = true, ws = true },
		{ value = 40, time = 0.7, crit = true },
	}
	local numc = {}

	for i = 1, 80 do
		recs[i].bar_on = i % 3 ~= 0
		recs[i].dps_text = i % 4 == 0 and i .. " DPS" or false
		recs[i].label = i % 5 ~= 0 and "Flak Armour" or false
		give(e, recs[i], specs)

		if i % 10 == 0 then
			recs[i].unit.y = -9
		elseif i % 10 == 5 then
			recs[i].vis, recs[i].alpha = 0, 0
		end
	end

	for i = 1, 40 do
		numc[i] = member(e, env, (i - 20) * 0.1, i % 2 == 0 and 9 or -9, 2, specs)
	end

	-- How often the numbers ran out of a record that is not drawn, and of a candidate.
	local unseen_out, member_out = 0, 0

	local function text_frames(count)
		for _ = 1, count do
			for i = 1, 80 do
				if recs[i].n_num == 0 then
					give(e, recs[i], specs)
					unseen_out = unseen_out + (i % 5 == 0 and 1 or 0)
				end
			end

			for i = 1, 40 do
				if numc[i].n_num == 0 then
					give(e, numc[i], specs)
					member_out = member_out + 1
				end
			end

			Draw.draw(st, recs, 80, e.camera, ui_renderer, render_settings, 1 / 60, true, numc, 40)
		end
	end

	text_frames(400)
	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	text_frames(10)

	local created = e.pool.n_created

	before = collectgarbage("count")
	unseen_out, member_out = 0, 0
	text_frames(1000)
	after = collectgarbage("count")
	collectgarbage("restart")
	t.ok(st.n_texts > 100, "texts were drawn: " .. st.n_texts)
	t.ok(st.n_dps > 10, "DPS reports were drawn: " .. st.n_dps)
	-- 3 s a list, over 16.7 s of frames.
	t.ok(unseen_out >= 16 * 5 and member_out >= 40 * 5, "lists run out unseen: " .. unseen_out .. ", candidates' " .. member_out)
	t.eq(e.pool.n_created, created, "no number made in the measured frames")
	t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 frames with texts")

	-- With the grid too: every second record has slots, 1 to 12 of them, icons and texts, centred
	-- and not, a third of those records at another alpha.
	local template = deps.template

	for i = 1, 80 do
		if i % 2 == 0 then
			local specs = {}

			for k = 1, (i % 12) + 1 do
				specs[k] = { slot = k, mat = k % 3 ~= 0 and ICON or false,
					txt = k % 4 ~= 0 and tostring(k) or false, cen = k % 2 == 0 }
			end

			give_grid(template, recs[i], specs)
		else
			recs[i].g_n = 0
		end
	end

	local function grid_frames(count)
		for _ = 1, count do
			for i = 1, 80 do
				if recs[i].n_num == 0 then
					give(e, recs[i], specs)
				end
			end

			Draw.draw(st, recs, 80, e.camera, ui_renderer, render_settings, 1 / 60, true, numc, 40, true)
		end
	end

	grid_frames(400)
	collectgarbage("collect")
	collectgarbage("stop")
	grow_stack(200)
	grid_frames(10)
	before = collectgarbage("count")
	grid_frames(1000)
	after = collectgarbage("count")
	collectgarbage("restart")
	t.ok(st.n_grid_records > 20, "records with slots drawn: " .. st.n_grid_records)
	t.ok(st.n_grid_icons > 100 and st.n_grid_texts > 100, "slots drawn")
	t.eq((after - before) * 1024, 0, "bytes allocated in 1,000 frames with the grid")

	-- With the wreath's dark edge and a pulsing icon (#160) on every record with slots, and each value of
	-- Outlined numbers (#158).
	local _, Layout = template.get_status()
	local pulses, pulse = 0, Layout.pulse

	for i = 2, 80, 2 do
		recs[i].grid.edge = 1
		recs[i].grid.slots[1].warn = i / 80
	end

	Layout.pulse = function(age)
		pulses = pulses + 1

		return pulse(age)
	end

	for outline = 0, 2 do
		Layout.OUTLINE = outline
		st.now = 10 + outline / 7
		grid_frames(50)
		collectgarbage("collect")
		collectgarbage("stop")
		grow_stack(200)
		grid_frames(10)
		draws = 0
		before = collectgarbage("count")
		grid_frames(300)
		after = collectgarbage("count")
		collectgarbage("restart")
		-- The bars and texts, 4 copies per edge, and per number nothing, 1 shadow or 4 copies.
		t.ok(draws >= 300 * (4 * st.n_grid_records + ({ 0, 1, 4 })[outline + 1] * st.n_grid_texts), "drawn: " .. draws)
		t.eq(pulses, (outline + 1) * 360 * st.n_grid_records, "a pulsing icon per record with slots and frame")
		t.eq((after - before) * 1024, 0, "bytes allocated in 300 frames with Outlined numbers " .. outline)
	end
end)

-- ---------------------------------------------------------------------------
-- Parity with the world-marker element (needs the game source)
-- ---------------------------------------------------------------------------

local function quote(text)
	return '"' .. text:gsub('"', '\\"') .. '"'
end

-- The marker file parity.lua runs as the world-marker oracle (its --oracle), named explicitly:
-- 998ccc2's, frozen, the last with the world-marker template.
local function oracle(t)
	return t.root .. "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
end

test("parity.lua: the bars are the world-marker element's, call for call, over the render settings", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")
	local command = string.format("%s -joff %s %s %s --oracle %s 2>&1", quote(t.interpreter), quote(t.root ..
		"scripts/bench/healthbars/parity.lua"), quote(source), quote(t.root .. "Healthbars"), quote(oracle(t)))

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

-- parity.lua with `arguments`: its last line, a function that reads a count from it, and the whole output.
local function run_parity(t, arguments, kind)
	local source = t.Env.game_source():gsub("[/\\]+$", "")
	local command = string.format("%s -joff %s %s %s %s --oracle %s 2>&1", quote(t.interpreter), quote(t.root ..
		"scripts/bench/healthbars/parity.lua"), quote(source), quote(t.root .. "Healthbars"), arguments, quote(oracle(t)))

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	local line = output:match("parity%-" .. kind .. ": [^\n]*")

	t.ok(line, "parity.lua printed no result:\n" .. output)

	return line, function(name)
		return tonumber(line:match(" " .. name .. "=(%d+)"))
	end, output
end

test("parity.lua --grid: the DoT and debuff slots are the world-marker element's, call for call, but for the wreath's edge and Outlined numbers", function(t)
	t.need_game_source()

	-- The grid is the same every run, so its counts are pinned: they include Sanctification's slots,
	-- from holy among its DoTs (without holy: 34451 icons, 30142 texts and 93401 calls). Increment 14
	-- (the timer model): in the third settings group's Time (s), Chordclaw Bleed and Phosphor Burn at
	-- progress 0 with stacks left count their drain where they showed nothing, 172 more texts and calls
	-- (32225 and 97023 before): in the grid's schedule 258 such slots, 104 Chordclaw Bleed and 68
	-- Phosphor Burn of them on a marker that draws. Every other change is a slot's number, not
	-- whether it draws. parity.lua's engine (998ccc2's frozen marker file's) has no clock, so they
	-- show the drain's estimate ("~6").
	-- Since issue 158 the oracle's calls get Sanctification's dark edge (four copies per wreath, 2198 of
	-- them, 8792 more calls than the 97195 before) and what Outlined numbers draw from parity.lua itself
	-- (its `additions`), worked out from the oracle's own icon and text.
	for _, case in ipairs({ { "", 0 }, { " --outline soft_shadow", 1 }, { " --outline full_edge", 4 } }) do
		local line, count, output = run_parity(t, "--grid" .. case[1], "grid")

		t.eq(count("differences"), 0, output)
		t.eq(count("view_differences"), 0, output)
		t.eq(tonumber(line:match("frames=(%d+)")), 300, "every cell and the floor's frames")
		t.eq(count("icons"), 35990, "icons drawn: " .. line)
		t.eq(count("edges"), 8792, "edge copies drawn: " .. line)
		t.eq(count("texts"), 32397, "texts drawn: " .. line)
		t.eq(count("outlines"), 32397 * case[2], "shadows or edges behind the numbers: " .. line)
		t.eq(count("calls"), 105987 + 32397 * case[2], "draw calls: " .. line)

		-- Every counted state was reached.
		for _, name in ipairs({ "icons", "texts", "centred", "numbers_only", "label_row", "labels", "two_rows", "ninth",
			"grid_only", "dead", "transparent", "floor", "font_floor", "capped_frames" }) do
			t.ok(count(name) > 0, name .. ": " .. line)
		end
	end
end)

-- Both widgets are filled by the mod's own writer; what that puts into the slots is compared with the older
-- file in test_status_parity.lua.
test("parity.lua --boss: a boss bar's indicator widget is drawn as 998ccc2's definition, call for call, but for the wreath's edge and Outlined numbers", function(t)
	t.need_game_source()

	for _, case in ipairs({ { "", 0 }, { " --outline soft_shadow", 1 }, { " --outline full_edge", 4 } }) do
		local line, count, output = run_parity(t, "--boss" .. case[1], "boss")

		t.eq(count("differences"), 0, output)
		t.eq(tonumber(line:match("frames=(%d+)")), 1152, "every render settings cell")
		t.eq(count("outlines"), count("texts") * case[2], "shadows or edges behind the numbers: " .. line)

		for _, name in ipairs({ "icons", "edges", "texts", "centred", "shrunk", "lower" }) do
			t.ok(count(name) > 0, name .. ": " .. line)
		end
	end
end)

test("parity.lua --texts: the damage numbers, DPS reports and labels are the world-marker element's, call for call", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")
	local command = string.format("%s -joff %s %s %s --texts --oracle %s 2>&1", quote(t.interpreter), quote(t.root ..
		"scripts/bench/healthbars/parity.lua"), quote(source), quote(t.root .. "Healthbars"), quote(oracle(t)))

	-- cmd.exe drops the outer quotes of a command line that starts with one.
	if package.config:sub(1, 1) == "\\" then
		command = '"' .. command .. '"'
	end

	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")

	pipe:close()

	local line = output:match("parity%-texts: [^\n]*")

	t.ok(line, "parity.lua printed no result:\n" .. output)

	local function count(name)
		return tonumber(line:match(" " .. name .. "=(%d+)")) or tonumber(line:match("^parity%-texts: " .. name .. "=(%d+)"))
	end

	t.eq(count("differences"), 0, output)
	t.eq(count("view_differences"), 0, output)
	t.eq(count("list_differences"), 0, output)
	t.eq(count("frames"), 432, "every cell")

	-- Every counted state was reached.
	for _, name in ipairs({ "numbers", "crit", "weakspot", "expand", "shrink", "below_zero", "removal", "order8",
		"text_only", "transparent_in_view", "out_of_view", "numbered", "numbered_out_of_view", "capped_frames", "dps", "dps_total",
		"dps_alone", "dps_ended", "post_kill_bars", "labels", "labels_armour", "labels_name", "labels_super_armour",
		"labels_spaced", "labels_none", "labels_only" }) do
		t.ok(count(name) > 0, name .. ": " .. line)
	end

	t.ok(count("numbered") > count("numbered_out_of_view"), "numbered candidates in view too: " .. line)
end)

-- The healthbars' width (healthbar_width_scale): the marker file built that wide against Path R's draw with
-- the width of its records (span) and the released bar's template. Fewer render settings than above:
-- what they do does not depend on the width.
test("parity.lua --width: narrower and wider bars, slots and texts are the world-marker element's built that wide", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")

	for _, case in ipairs({ { "50", "parity", "300" }, { "150", "parity", "300" }, { "50", "parity-grid", "100", "--grid" },
		{ "150", "parity-texts", "144", "--texts" }, { "83", "parity-texts", "144", "--texts" } }) do
		local width, title, frames, mode = case[1], case[2], case[3], case[4] or ""
		local command = string.format("%s -joff %s %s %s %s %s --width %s --oracle %s 2>&1", quote(t.interpreter),
			quote(t.root .. "scripts/bench/healthbars/parity.lua"), quote(source), quote(t.root .. "Healthbars"), frames, mode,
			width, quote(oracle(t)))

		-- cmd.exe drops the outer quotes of a command line that starts with one.
		if package.config:sub(1, 1) == "\\" then
			command = '"' .. command .. '"'
		end

		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")

		pipe:close()

		local line = output:match(title:gsub("%-", "%%-") .. ": [^\n]*")
		local where = title .. " at " .. width .. " %"

		t.ok(line, where .. " printed no result:\n" .. output)
		t.eq(line:match("frames=(%d+)"), frames, where)
		t.eq(line:match(" differences=(%d+)"), "0", where .. ": " .. output)
		t.eq(line:match("view_differences=(%d+)"), "0", where)
		t.ok(tonumber(line:match(" calls=(%d+)")) > 10000, where .. ": draw calls")
	end
end)

-- Without --oracle parity.lua runs the folder's own HealthbarMarker.lua while it holds the
-- world-marker template. The mod's folder has none since its core became HealthbarsCore.lua, so it
-- is refused as a folder without that file is (the bench's stand-in tree), and so is an --oracle
-- file without the template.
-- The offline bench draws as the game does, the nearest on top; its option order=spawn is the runtime's
-- development knob, for recordings that are compared with a tree or the world markers from before (compare.lua
-- and the bench's README).
test("the offline bench: order=spawn records the layers in the order in which the enemies appeared, the default the same calls with the nearest on top", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")
	local folder = (os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"):gsub("[/\\]+$", "")
	-- A name of its own, also when two runs of the tests start in the same second.
	local path = string.format("%s/hb_order_%d_%s.txt", folder, os.time(), tostring({}):match("%x+$"))

	local function bench(script, arguments)
		local command = string.format("%s -joff %s %s 2>&1", quote(t.interpreter), quote(t.root .. "scripts/bench/healthbars/" .. script), arguments)

		-- cmd.exe drops the outer quotes of a command line that starts with one.
		if package.config:sub(1, 1) == "\\" then
			command = '"' .. command .. '"'
		end

		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")

		pipe:close()

		return output
	end

	-- 60 frames after the bench's warm-up, each a list of calls: { the call without its layer, its layer }.
	local function record_frames(order)
		local output = bench("record.lua", string.format("--compare %s %s %s heavy status 60 renderer=r los=assume_clear %s", quote(path), quote(source),
			quote(t.root .. "Healthbars"), order))
		local file = t.ok(io.open(path, "rb"), "record.lua wrote nothing:\n" .. output)
		local frames = {}

		for line in file:lines() do
			if line:find("^# frame") then
				frames[#frames + 1] = {}
			elseif frames[1] then
				local head, layer, tail = line:match("^(.-{1=[^,}]+,2=[^,}]+,3=)([^}]+)(}.*)$")

				t.ok(head, "a call without a position: " .. line)

				local calls = frames[#frames]

				calls[#calls + 1] = { head .. tail, tonumber(layer) }
			end
		end

		file:close()
		os.remove(path)

		return frames
	end

	local spawn, nearest = record_frames("order=spawn"), record_frames("")
	local calls, moved = 0, 0
	local capped = 0

	t.eq(#nearest, #spawn)

	for f = 1, #spawn do
		t.eq(#nearest[f], #spawn[f], "frame " .. f)

		local bar = 0

		for i = 1, #spawn[f] do
			local was, now = spawn[f][i], nearest[f][i]

			t.eq(now[1], was[1], "frame " .. f .. ", call " .. i)
			calls = calls + 1
			moved = moved + (now[2] ~= was[2] and 1 or 0)
			t.ok(now[2] >= 3 and now[2] < 301, "frame " .. f .. ": layer " .. now[2])

			-- The end caps, one a bar: with order=spawn 10 layers further for each, or more after a record without
			-- one.
			if was[1]:find("^bitmap content/ui/materials/bars/simple/end ") then
				t.ok(was[2] % 10 == 7 and was[2] >= bar + 10 or bar == 307 and was[2] == 307 or bar == 0 and was[2] == 7,
					"frame " .. f .. ": an end cap at layer " .. was[2] .. " after one at " .. bar)
				bar = was[2]
				capped = capped + 1
			end
		end
	end

	t.ok(#spawn >= 60 and capped > 300 and moved > calls / 2, string.format("%d frames, %d end caps, %d of %d calls at another layer", #spawn, capped, moved, calls))

	local refused = bench("bench.lua", string.format("%s %s heavy bars 5 count order=nearest", quote(source), quote(t.root .. "Healthbars")))

	t.ok(refused:find("order=default|spawn", 1, true) and not refused:find("mean_us", 1, true), "an unknown order is refused:\n" .. refused)
end)

test("parity.lua refuses the mod's folder (its core is HealthbarsCore.lua, no marker file), a folder without one and --oracle without a template", function(t)
	t.need_game_source()

	local source = t.Env.game_source():gsub("[/\\]+$", "")

	local function parity(folder, ...)
		local parts = { quote(t.interpreter), "-joff", quote(t.root .. "scripts/bench/healthbars/parity.lua"), quote(source),
			quote(folder) }

		for i = 1, select("#", ...) do
			parts[#parts + 1] = quote((select(i, ...)))
		end

		local command = table.concat(parts, " ") .. " 2>&1"

		-- cmd.exe drops the outer quotes of a command line that starts with one.
		if package.config:sub(1, 1) == "\\" then
			command = '"' .. command .. '"'
		end

		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")

		pipe:close()

		return output
	end

	-- The mod's folder: no HealthbarMarker.lua, parity.lua's default oracle, so no world-marker template.
	local output = parity(t.root .. "Healthbars", "4")

	t.ok(not output:find("parity: ", 1, true), output)
	t.ok(output:find("HealthbarMarker.lua holds no world-marker template; name the marker file to run as the oracle " ..
		"with --oracle <file>", 1, true), output)

	local tree = t.root .. "tests/Healthbars/fixtures/bench_trees/path_r_only"

	output = parity(tree, "4")
	t.ok(not output:find("parity: ", 1, true), output)
	t.ok(output:find("HealthbarMarker.lua holds no world-marker template; name the marker file to run as the oracle " ..
		"with --oracle <file>", 1, true), output)

	output = parity(tree, "4", "--oracle", tree .. "/scripts/mods/Healthbars/Healthbars.lua")
	t.ok(not output:find("parity: ", 1, true), output)
	t.ok(output:find("Healthbars.lua holds no world-marker template\n", 1, true), output)
end)

return tests
