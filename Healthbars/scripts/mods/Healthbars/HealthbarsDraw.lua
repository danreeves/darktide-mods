-- Draws the bars of Path R's healthbar HUD element: where each record's bar is on screen, and its
-- rects and end cap, straight into the HUD's gui. The result is meant to be the world-marker
-- element's, call for call, for a marker with the same bar.
--
-- Where (the world-marker element's update [src hud_element_world_markers.lua:246-494]). Per frame,
-- the camera's local position and forward axis. Per record with something to show: the anchor is
-- the head node's position plus the template's position offset (0.4 up); a bar is drawn when the
-- anchor is no further than the template's max distance (25 m), not behind the camera, and
-- Camera.inside_frustum says it is in view; Camera.world_to_screen gives its pixel. The template
-- has no screen clamp, pixel offset or check_widget_visible, so nothing else decides
-- [src HealthbarMarker.lua:110-114; hud_element_world_markers.lua:339-431]. These are the same
-- engine calls, so the result is the same by construction; only the distance and the behind test
-- are computed here from the elements, in doubles where the element uses the engine's Vector3
-- [inferred: a difference only within float precision at the 25 m edge, where the bar is at 0.1
-- alpha, and at 90 degrees off the view, where the frustum test fails anyway].
--
-- What (UIWidget.draw of the marker's widget [src ui_widget.lua:324-709, 712-745], its rect and
-- texture passes [src ui_passes.lua:83-150, 558-588] and UIRenderer.draw_rect and
-- script_draw_bitmap [src ui_renderer.lua:195-247, 832-890]). The marker widget's bar passes, in
-- their order: background, ghost, fill (the max-health pass is always 0 wide and drawn by nobody),
-- shield line, end cap. Positions follow UIWidget's float order: the pivot (0) plus the pixel times
-- the inverse HUD scale, plus the alignment, plus the style offset, then times the HUD scale with
-- Gui.scale_vector3's 1-px floor (x and y above 0 become at least 1; z is not scaled) [runtime: the
-- B0 call-cost probe]. The layer is start_layer + 3 (screen 2 + pivot 1) + 10 per bar drawn before
-- it, at most 300, + the pass's own layer [src hud_element_world_markers.lua:603-606;
-- hud_element_world_markers_definitions.lua:4-20; ui_workspace_settings.lua:4-15]. The
-- colour is the pass colour with its alpha times the HUD and renderer alpha, the record's alpha and
-- the distance fade, in UIWidget's order, and its RGB times the colour intensity. The options table
-- has UIRenderer's keys: color, snap_pixel_positions (only at a scale of 1 or more) and
-- render_pass (a base render pass, "_hdr" when the render settings ask for it); the end cap's
-- material flags are the render settings' plus GUI_RENDER_PASS_LAYER with a render pass flag.
--
-- Left out, as they cannot put a pixel on screen: rects 0 wide (the marker draws its background,
-- ghost and max-health passes 0 wide most of the time), and bars whose alpha is 0. The marker
-- counts every marker in view for its layers, also transparent ones and other marker types; here
-- only bars drawn count, so the layers are the marker's in a scene of visible healthbars only
-- [inferred hud_element_world_markers.lua:536-616].
--
-- Per frame, Vector3 sizes and Color values that many bars share (the end cap's size, a full
-- fill or shield line, the colours at the frame's own alpha) are made once [inferred: the engine
-- reads them during the call, as it does a Vector3 the world-marker element passes to every ray of
-- a frame, hud_element_world_markers.lua:812-822]. Engine calls per bar: 6 to place it, 3 for a
-- full fill and 3 for the end cap (2 each with a shared colour), 1 more for a fill that is not full
-- (its size), and 4 for a background, ghost or shield line (3 with a shared colour, the shield's 2
-- when full). A bar in view at alpha 0 costs 4 (placed, no pixel). The head node's lookup (1 or 2)
-- runs once per record, and in every frame of a dying one.
--
-- The records in view with something to show are listed, in spawn order, with their anchor and
-- squared distance, for HealthbarsSight.lua's rays.
--
-- Nothing here requires a file or reads a global except ALIVE, once per frame (the game makes a new
-- one per game session [src position_lookup_manager.lua:40, 44]). No table, closure or string is
-- created per frame.
--
-- Labels in comments: [src F:n] confirmed in the source, [runtime] confirmed in the game,
-- [inferred] follows from the cited code but was not observed.

local Draw = {}

local math_sqrt = math.sqrt

-- The world-marker element's layers [src hud_element_world_markers_settings.lua:4-5] and its pivot's
-- layer: screen 2 + pivot 1 [src hud_element_world_markers_definitions.lua:4-20].
local LAYER_STEP = 10
local MAX_LAYER = 300
local PIVOT_LAYER = 3

-- The marker widget's pass layers [src HealthbarMarker.lua:714-786].
local LAYER_BACKGROUND = 0
local LAYER_GHOST = 2
local LAYER_FILL = 3
local LAYER_SHIELD = 5
local LAYER_CAP = 4

-- Slots of the pass colours and of the colours shared per frame.
local BACKGROUND = 1
local GHOST = 2
local FILL = 3
local SHIELD = 4
local CAP = 5

-- deps:
--   template            HealthbarMarker.lua's template: get_bar_style, fade_settings, max_distance,
--                       position_offset, unit_node
--   Gui2_rect, Gui2_bitmap, Color_create (Color.create), Vector3, Vector3_to_elements,
--   Unit_world_position, Unit_has_node, Unit_node, Camera_local_position, Camera_local_rotation,
--   Quaternion_forward, Camera_inside_frustum, Camera_world_to_screen
--                       the engine's functions
--   RENDER_PASS_LAYER   GuiMaterialFlag.GUI_RENDER_PASS_LAYER
--   bor                 bit.bor
--   resolution          RESOLUTION_LOOKUP, for render settings without a scale
--   new_array           Script.new_array
function Draw.new(deps)
	local template = deps.template
	local style = template.get_bar_style()
	local colors = style.colors
	local fade = template.fade_settings
	local position_offset = template.position_offset
	local W = style.width
	local H = style.height
	local shield_height = style.shield_height
	local cap_size = style.cap_size
	-- The pass options, shaped once with UIRenderer's keys [src ui_renderer.lua:221-247, 860-881].
	local options = {
		color = false,
		snap_pixel_positions = false,
		render_pass = false,
	}

	options.render_pass = nil

	return {
		Gui2_rect = deps.Gui2_rect,
		Gui2_bitmap = deps.Gui2_bitmap,
		Color_create = deps.Color_create,
		Vector3 = deps.Vector3,
		Vector3_to_elements = deps.Vector3_to_elements,
		Unit_world_position = deps.Unit_world_position,
		Unit_has_node = deps.Unit_has_node,
		Unit_node = deps.Unit_node,
		Camera_local_position = deps.Camera_local_position,
		Camera_local_rotation = deps.Camera_local_rotation,
		Quaternion_forward = deps.Quaternion_forward,
		Camera_inside_frustum = deps.Camera_inside_frustum,
		Camera_world_to_screen = deps.Camera_world_to_screen,
		RENDER_PASS_LAYER = deps.RENDER_PASS_LAYER,
		bor = deps.bor,
		resolution = deps.resolution,
		-- Where [src HealthbarMarker.lua:110-113, 175-182].
		unit_node = template.unit_node,
		offset_x = position_offset[1],
		offset_y = position_offset[2],
		offset_z = position_offset[3],
		max_distance = template.max_distance,
		fade_min = fade.distance_min,
		fade_max = fade.distance_max,
		fade_from = fade.fade_from,
		fade_to = fade.fade_to,
		fade_span = fade.distance_max - fade.distance_min,
		fade_delta = fade.fade_to - fade.fade_from,
		ease = fade.easing_function,
		-- The bar passes in UI units, as create_widget_defintion builds them: vertically centred on a
		-- pivot of size 0, (0 - height) / 2 [src ui_widget.lua:240-256], the fill and shield line at
		-- -width / 2, the shield line 2 above the fill's centre, the end cap right-aligned
		-- [src HealthbarMarker.lua:690-786].
		W = W,
		fill_x = -W * 0.5,
		bar_y = (0 - H) / 2,
		H = H,
		shield_y = (0 - shield_height) / 2,
		shield_offset_y = 0 - (H - shield_height) * 0.5,
		shield_height = shield_height,
		cap_w = cap_size[1],
		cap_h = cap_size[2],
		cap_y = (0 - cap_size[2]) / 2,
		cap_material = style.cap_material,
		colors = { colors.background, colors.ghost, colors.bar, colors.shield, colors.cap },
		-- This frame's constants (Draw.begin_frame).
		gui = false,
		P = 1,
		inv = 1,
		A0 = 1,
		I = 1,
		flags = 0,
		start_layer = false,
		options = options,
		render_pass = false,
		render_pass_hdr = false,
		full_w = 0,
		bar_h = 0,
		shield_h = 0,
		-- Shared per frame, made on first use.
		size_full = false,
		size_shield_full = false,
		size_cap = false,
		shared = { false, false, false, false, false },
		-- This frame's camera, and the records in view with something to show, for HealthbarsSight.
		camera_position = false,
		cx = 0,
		cy = 0,
		cz = 0,
		seen = deps.new_array(128),
		n_seen = 0,
		-- Bars drawn in the last frame.
		n_bars = 0,
	}
end

-- The frame's constants from the renderer and the render settings, as UIRenderer.begin_pass,
-- UIWidget.draw and UIRenderer's draw functions read them [src ui_renderer.lua:33-43, 195-247,
-- 544-559, 832-890; ui_widget.lua:336-367].
function Draw.begin_frame(st, ui_renderer, render_settings)
	local resolution = st.resolution
	local P = render_settings.scale or resolution.scale
	local options = st.options
	local snap = render_settings.snap_pixel_positions
	local flags = render_settings.material_flags or 0

	st.gui = ui_renderer.gui
	st.P = P
	st.inv = render_settings.inverse_scale or resolution.inverse_scale
	st.A0 = (render_settings.alpha_multiplier or 1) * (ui_renderer.alpha_multiplier or 1)
	st.I = (render_settings.color_intensity_multiplier or 1) * (ui_renderer.color_intensity_multiplier or 1)
	st.start_layer = render_settings.start_layer or false

	if ui_renderer.render_pass_flag then
		flags = st.bor(flags, st.RENDER_PASS_LAYER)
	end

	st.flags = flags

	-- UIRenderer's default is off [src ui_renderer.lua:17].
	if snap == nil then
		snap = false
	end

	options.snap_pixel_positions = snap and P >= 1

	local render_pass = ui_renderer.base_render_pass

	if render_pass then
		-- The "_hdr" name is made when the pass changes, not per frame.
		if render_pass ~= st.render_pass then
			st.render_pass = render_pass
			st.render_pass_hdr = render_pass .. "_hdr"
		end

		options.render_pass = render_settings.hdr and st.render_pass_hdr or render_pass
	else
		options.render_pass = nil
	end

	-- Sizes in pixels, with the 1-px floor.
	local full_w = st.W * P
	local bar_h = st.H * P
	local shield_h = st.shield_height * P

	st.full_w = full_w < 1 and 1 or full_w
	st.bar_h = bar_h < 1 and 1 or bar_h
	st.shield_h = shield_h < 1 and 1 or shield_h
	st.size_full = false
	st.size_shield_full = false
	st.size_cap = false

	local shared = st.shared

	for i = 1, CAP do
		shared[i] = false
	end
end

-- The HUD is destroyed: its renderer's gui and the last frame's camera position are let go. The
-- next draw sets both again (Draw.begin_frame, Draw.draw).
function Draw.detach(st)
	st.gui = false
	st.camera_position = false
end

-- Pass colour `i` at alpha A: a new Color, or at the frame's own alpha one made once per frame.
local function color_of(st, i, A)
	local c = st.colors[i]
	local I = st.I

	if A == st.A0 then
		local shared = st.shared
		local color = shared[i]

		if not color then
			color = st.Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)
			shared[i] = color
		end

		return color
	end

	return st.Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)
end

-- The layer of a pass: the render settings' start layer + the bar's layer + the pass's own
-- [src ui_widget.lua:621; ui_renderer.lua:852-854].
local function layer_of(st, z, pass_layer)
	local start_layer = st.start_layer

	z = z + pass_layer

	if start_layer then
		return start_layer + z
	end

	return z
end

-- One rect: position and width in UI units, height in pixels; `size` when shared.
local function rect(st, x, y, z, w, h_px, color, size)
	local P = st.P
	local px = x * P
	local py = y * P

	if px < 1 and x > 0 then
		px = 1
	end

	if py < 1 and y > 0 then
		py = 1
	end

	if not size then
		local pw = w * P

		if pw < 1 then
			pw = 1
		end

		size = st.Vector3(pw, h_px, 0)
	end

	local options = st.options

	options.color = color

	st.Gui2_rect(st.gui, st.Vector3(px, py, z), size, options)
end

-- The bar of record `e` at pixel (X, Y), with alpha `a` (the record's alpha times the distance
-- fade), as the k-th bar of the frame (from 0). Returns whether it drew anything.
local function bar(st, e, X, Y, a, k)
	local A = st.A0 * a

	if not (A > 0) or not e.bar_on then
		return false
	end

	local P = st.P
	local inv = st.inv
	local xb = X * inv
	local yb = Y * inv
	local layer = k * LAYER_STEP

	if layer > MAX_LAYER then
		layer = MAX_LAYER
	end

	local z = PIVOT_LAYER + layer
	-- Widths are 0 or more; anything above 0 draws at least 1 px.
	local bar_y = yb + st.bar_y
	local w_b = e.w_b

	if w_b > 0 then
		rect(st, xb + e.off_b, bar_y, layer_of(st, z, LAYER_BACKGROUND), w_b, st.bar_h, color_of(st, BACKGROUND, A),
			false)
	end

	local w_g = e.w_g

	if w_g > 0 then
		rect(st, xb + e.off_g, bar_y, layer_of(st, z, LAYER_GHOST), w_g, st.bar_h, color_of(st, GHOST, A), false)
	end

	local fill_x = xb + st.fill_x
	local w_h = e.w_h

	if w_h > 0 then
		local size = false

		if w_h == st.W then
			size = st.size_full

			if not size then
				size = st.Vector3(st.full_w, st.bar_h, 0)
				st.size_full = size
			end
		end

		rect(st, fill_x, bar_y, layer_of(st, z, LAYER_FILL), w_h, st.bar_h, color_of(st, FILL, A), size)
	end

	local w_s = e.w_s

	if w_s > 0 then
		local size = false

		if w_s == st.W then
			size = st.size_shield_full

			if not size then
				size = st.Vector3(st.full_w, st.shield_h, 0)
				st.size_shield_full = size
			end
		end

		rect(st, fill_x, yb + st.shield_y + st.shield_offset_y, layer_of(st, z, LAYER_SHIELD), w_s, st.shield_h,
			color_of(st, SHIELD, A), size)
	end

	-- The end cap: right-aligned on the pivot, then moved by the fill's width.
	local x = xb - st.cap_w + e.off_cap
	local y = yb + st.cap_y
	local px = x * P
	local py = y * P

	if px < 1 and x > 0 then
		px = 1
	end

	if py < 1 and y > 0 then
		py = 1
	end

	local size_cap = st.size_cap

	if not size_cap then
		local cw = st.cap_w * P
		local ch = st.cap_h * P

		size_cap = st.Vector3(cw < 1 and 1 or cw, ch < 1 and 1 or ch, 0)
		st.size_cap = size_cap
	end

	local options = st.options

	options.color = color_of(st, CAP, A)
	st.Gui2_bitmap(st.gui, st.cap_material, st.flags, st.Vector3(px, py, layer_of(st, z, LAYER_CAP)), size_cap,
		options)

	return true
end

Draw.bar = bar

-- Draws every record in `recs[1..n]` (spawn order) that is in view and visible, from `camera`.
-- Returns the number of bars drawn. Also lists the records in view with something to show
-- (st.seen[1..st.n_seen]) and keeps the camera position (st.camera_position, st.cx, st.cy, st.cz)
-- for HealthbarsSight.dispatch.
function Draw.draw(st, recs, n, camera, ui_renderer, render_settings)
	Draw.begin_frame(st, ui_renderer, render_settings)

	local to_elements = st.Vector3_to_elements
	local Vector3 = st.Vector3
	local Unit_world_position = st.Unit_world_position
	local Camera_inside_frustum = st.Camera_inside_frustum
	local Camera_world_to_screen = st.Camera_world_to_screen
	local camera_position = st.Camera_local_position(camera)
	local cx, cy, cz = to_elements(camera_position)
	local fx, fy, fz = to_elements(st.Quaternion_forward(st.Camera_local_rotation(camera)))
	local offset_x, offset_y, offset_z = st.offset_x, st.offset_y, st.offset_z
	local max_distance = st.max_distance
	local fade_min, fade_max = st.fade_min, st.fade_max
	local alive = ALIVE
	local seen = st.seen
	local n_seen = 0
	local k = 0

	st.camera_position = camera_position
	st.cx, st.cy, st.cz = cx, cy, cz

	for i = 1, n do
		local e = recs[i]
		local in_view = false

		if e.vis > 0 and e.bar_on then
			local unit = e.unit

			if alive[unit] then
				local node = e.node

				-- The head node is looked up once while the unit lives: HealthbarsRecords.lua lets go
				-- of a live record before its handle can name another unit. A dying record's is looked
				-- up in every frame, as the world-marker element does for every marker [src
				-- hud_element_world_markers.lua:300-304]: the body can be deleted while the bar still
				-- shows (a ragdoll past the cap [src minion_ragdoll.lua:166-179, 236]), also while
				-- the HUD is hidden, and the handle can then name a unit without health [hypothesis
				-- that handles are reused], whose nodes the old index may be past.
				if node == 0 or e.dying then
					local unit_node = st.unit_node

					node = st.Unit_has_node(unit, unit_node) and st.Unit_node(unit, unit_node) or 1
					e.node = node
				end

				local x, y, z = to_elements(Unit_world_position(unit, node))

				x = x + offset_x
				y = y + offset_y
				z = z + offset_z

				local dx, dy, dz = x - cx, y - cy, z - cz
				local d2 = dx * dx + dy * dy + dz * dz
				local distance = math_sqrt(d2)

				if distance <= max_distance and fx * dx + fy * dy + fz * dz >= 0 then
					local anchor = Vector3(x, y, z)

					if Camera_inside_frustum(camera, anchor) > 0 then
						in_view = true
						e.ax, e.ay, e.az, e.d2 = x, y, z, d2
						n_seen = n_seen + 1
						seen[n_seen] = e

						local alpha = e.alpha

						if alpha > 0 then
							local X, Y = to_elements(Camera_world_to_screen(camera, anchor))
							-- The world-marker element's distance fade [src hud_element_world_markers.lua:
							-- 596-599, 622-643].
							local fade

							if distance > fade_max then
								fade = st.fade_from
							elseif distance < fade_min then
								fade = st.fade_to
							else
								fade = st.fade_from + st.ease(1 - (distance - fade_min) / st.fade_span) * st.fade_delta
							end

							if bar(st, e, X, Y, alpha * fade, k) then
								k = k + 1
							end
						end
					end
				end
			end
		end

		e.in_view = in_view
	end

	st.n_seen = n_seen
	st.n_bars = k

	return k
end

return Draw
